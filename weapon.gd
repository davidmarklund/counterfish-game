extends Node3D
## Vapnen: 1 = gevär (AK-47 eller M4A1), 2 = pistol (Glock-18 eller USP),
## 3 = kniv (Q byter till förra). Terroristerna börjar med AK och Glock,
## antiterroristerna med M4A1 och USP. Skotten är strålar (hitscan).
## Spridning, rekyl, skada och tider är modellerade efter 1.6: sämre
## träffsäkerhet i rörelse och i luften, en rekyl som växer under en salva
## och pistoler som måste tryckas av för varje skott. M4A1 och USP får
## ljuddämpare med högerklick (tystare, ingen mynningsflamma, annan skada).

const U := 0.0254
const AK := 1
const GLOCK := 2
const KNIFE := 3
const M4 := 4
const USP := 5
const PRIMARY := [AK, M4]
const SECONDARY := [GLOCK, USP]
# Värden per vapen. speed = högsta fart med vapnet i handen (u/s).
const DEFS := {
	AK: {"name": "AK-47", "clip": 30, "reserve": 90, "cycle": 0.0955, "reload": 2.45,
		"damage": 36, "range_mod": 0.98, "pen": 2, "power": 39, "pen_dist": 5000.0,
		"speed": 221.0, "auto": true, "xhair": [4.0, 4.0]},
	GLOCK: {"name": "Glock", "clip": 20, "reserve": 120, "cycle": 0.15, "reload": 2.2,
		"damage": 25, "range_mod": 0.75, "pen": 1, "power": 21, "pen_dist": 800.0,
		"speed": 250.0, "auto": false, "xhair": [8.0, 3.0]},
	KNIFE: {"name": "Kniv", "speed": 250.0, "xhair": [7.0, 3.0]},
	# wpn_m4a1.cpp och wpn_usp.cpp. _sil = med ljuddämpare; silencer = hur
	# länge det tar att skruva på eller av den (s).
	M4: {"name": "M4A1", "clip": 30, "reserve": 90, "cycle": 0.0875, "reload": 3.05,
		"damage": 32, "damage_sil": 33, "range_mod": 0.97, "range_mod_sil": 0.95,
		"pen": 2, "power": 35, "pen_dist": 4000.0, "speed": 230.0, "auto": true,
		"xhair": [4.0, 3.0], "silencer": 2.0},
	USP: {"name": "USP", "clip": 12, "reserve": 100, "cycle": 0.15, "reload": 2.7,
		"damage": 34, "damage_sil": 30, "range_mod": 0.79, "range_mod_sil": 0.79,
		"pen": 1, "power": 15, "pen_dist": 500.0, "speed": 250.0, "auto": false,
		"xhair": [8.0, 3.0], "silencer": 3.0},
}
# AK:ns värden under sina gamla namn (används av självtestet)
const CLIP_SIZE := 30
const RELOAD_TIME := 2.45
const DISTANCE := 8192.0        # enheter
const HIT_SCALE := {"head": 4.0, "chest": 1.0, "stomach": 1.25, "arms": 1.0, "legs": 0.75}
# Material: [faktor på genomslagskraften, skadefaktor efter ytan] (UTIL_TextureHit)
const MATERIALS := {
	"metal": [0.15, 0.2], "concrete": [0.25, -1.0], "grate": [0.5, 0.4],
	"vent": [0.5, 0.45], "tile": [0.65, 0.3], "computer": [0.4, 0.45], "wood": [1.0, 0.6],
}
# Kniven: vänster = hugg (15 skada, 48 enheter), höger = stick (65, 32 enheter).
# Ett stick i ryggen gör tre gånger så mycket (KNIFE_BACKSTAB_MULTIPLIER).
const KNIFE_SLASH := {"damage": 15, "range": 48.0, "hit": 0.4, "miss": 0.35}
const KNIFE_STAB := {"damage": 65, "range": 32.0, "hit": 1.1, "miss": 1.0}
const BACKSTAB := 3.0
const MAX_HOLES := 120
const MAX_SHELLS := 40

var player
var slot := AK
var owned := {AK: true, GLOCK: true, KNIFE: true, M4: false, USP: false}
var silenced := {M4: false, USP: false}
var _sil_left := 0.0            # ljuddämparen skruvas på eller av
var _sil_total := 1.0
var _fire2_held := false
var _store := {}                # ammo och träffsäkerhet för vapnet som inte är framme
var _last_slot := KNIFE
var clip := CLIP_SIZE
var reserve := 90
var shots_fired := 0
var accuracy := 0.2
var reload_left := 0.0
var shots_total := 0            # HUD:ens hårkors läser den (g_iShotsFired)
var _delay_fire := false
var _trigger_held := false
var _last_fire := 0.0           # Glockens träffsäkerhet beror på tiden mellan skotten
var _shells: Array = []
var _shell_mesh: CylinderMesh
var _shell_mat: StandardMaterial3D

var _next_fire := 0.0
var _time := 0.0
var _kick_dir := 1.0
var _decay_timer := 0.0
var _rng := RandomNumberGenerator.new()
var _vm: Node3D
var _vms := {}
var _vm_rest := Vector3(0.085, -0.088, -0.2)
var _vm_kick := 0.0
var _flash: MeshInstance3D
var _flash_light: OmniLight3D
var _flash_left := 0.0
var _shot_player: AudioStreamPlayer
var _pistol_player: AudioStreamPlayer
var _m4_player: AudioStreamPlayer
var _m4_sil_player: AudioStreamPlayer
var _usp_player: AudioStreamPlayer
var _usp_sil_player: AudioStreamPlayer
var _click_player: AudioStreamPlayer
var _swish_player: AudioStreamPlayer
var _thud_player: AudioStreamPlayer
var _holes_mmi: MultiMeshInstance3D
var _hole_next := 0
var _hole_mat: StandardMaterial3D
var _hole_mesh: QuadMesh
var _vm_anim := 0
var _knife_anim := 0.0          # 1 -> 0 under ett hugg eller stick
var _knife_stab := false

# Släng (G) och plocka upp. Kastas en kort bit framåt.
signal dropped(xform: Transform3D, vel: Vector3, clip: int, reserve: int, kind: int)
# online: de andra ska höra skottet. 0 = AK, 1 = Glock, 2 = M4A1,
# 3 = M4A1 med ljuddämpare, 4 = USP, 5 = USP med ljuddämpare (se shot_streams)
signal fired(kind: int)
const DEPLOY_TIME := 0.75       # DefaultDeploy: nästa skott tidigast efter 0,75 s
const DROP_TIME := 0.42
const DROP_RELEASE := 0.6       # andel av DROP_TIME då vapnet lämnar handen
const THROW_SPEED := 30.0       # enheter/s: knappt framåt, faller rakt ner
# ljud under omladdningen (i AK:ns tid, skalas för andra vapen):
# magasin ut, magasin in, mekanismen dras
const RELOAD_SOUNDS := [0.42, 1.38, 1.9]
var deploy_left := 0.0
var drop_left := 0.0
var _drop_held := false
var _slot_held := 0
var _mag: Node3D
var _mag_rest := Vector3.ZERO

## Ett gevär i handen eller i ryggen (det som släpps och plockas upp)
var has_gun: bool:
	get:
		return owned[AK] or owned[M4]


var _web := OS.has_feature("web")


## Webbläsaren kompilerar en shader första gången något ritas, och det kan
## frysa spelet en stund. Det som annars syns först när man skjuter
## (flamma, hylsa, kulhål) ritas därför pyttelitet framför kameran under
## de första bildrutorna efter START.
func prewarm() -> void:
	var cam: Camera3D = player.camera
	var shell := MeshInstance3D.new()
	shell.mesh = _shell_mesh
	shell.material_override = _shell_mat
	get_tree().current_scene.add_child(shell)
	_add_hole(Vector3.ZERO, Vector3.UP)
	var hole_mm := _holes_mmi.multimesh
	var flash_scale := _flash.scale
	_flash.scale = Vector3.ONE * 0.001
	_flash.visible = true
	# kameran flyttas till banan först efter en bildruta, så platsen
	# framför den räknas om varje gång
	for i in 4:
		var at := Transform3D(Basis().scaled(Vector3.ONE * 0.001), cam.global_position - cam.global_basis.z * 0.3)
		shell.global_transform = at
		hole_mm.set_instance_transform(0, at)
		await get_tree().process_frame
	_flash.visible = false
	_flash.scale = flash_scale
	shell.queue_free()
	hole_mm.visible_instance_count = 0
	_hole_next = 0


func _ready() -> void:
	_rng.randomize()
	_build_viewmodels()
	_build_audio()
	_shell_mesh = CylinderMesh.new()
	_shell_mesh.top_radius = 0.006
	_shell_mesh.bottom_radius = 0.006
	_shell_mesh.height = 0.04
	_shell_mesh.radial_segments = 8
	_shell_mat = StandardMaterial3D.new()
	_shell_mat.albedo_color = Color(0.78, 0.6, 0.25)
	_shell_mat.metallic = 0.9
	_shell_mat.roughness = 0.3
	_hole_mesh = QuadMesh.new()
	_hole_mesh.size = Vector2(0.09, 0.09)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.02, 0.02, 0.95))
	grad.set_color(1, Color(0.05, 0.05, 0.05, 0.0))
	grad.add_point(0.35, Color(0.03, 0.03, 0.03, 0.85))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	_hole_mat = StandardMaterial3D.new()
	_hole_mat.albedo_texture = tex
	_hole_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hole_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_store = {
		GLOCK: {"clip": 20, "reserve": 120, "accuracy": 0.9, "shots": 0},
	}
	_show_slot(AK)


func def() -> Dictionary:
	return DEFS[slot]


func reload_time() -> float:
	return DEFS[slot].get("reload", RELOAD_TIME)


func is_gun() -> bool:
	return slot != KNIFE


func is_rifle(kind: int) -> bool:
	return kind in PRIMARY


## Vapnet på plats 1 (gevär), 2 (pistol) eller 3 (kniv). Har man inget
## på platsen blir det lagets vanliga vapen (för HUD:en).
func kind_in_slot(n: int) -> int:
	if n == 3:
		return KNIFE
	var kinds: Array = PRIMARY if n == 1 else SECONDARY
	for k in kinds:
		if owned[k]:
			return k
	return _default_kinds[n - 1]


## Har man redan ett vapen av samma sort (gevär eller pistol)?
func has_slot_for(kind: int) -> bool:
	return owned[kind_in_slot(1 if is_rifle(kind) else 2)]


static func base_accuracy(kind: int) -> float:
	if kind == USP:
		return 0.92
	if kind == GLOCK:
		return 0.9
	return 0.2


## Skottljuden i samma ordning som numren i signalen fired
func shot_streams() -> Array:
	return [_shot_player.stream, _pistol_player.stream, _m4_player.stream,
		_m4_sil_player.stream, _usp_player.stream, _usp_sil_player.stream]


var _default_kinds := [AK, GLOCK]


# Aktuell spridning (ungefär tangens av halva konvinkeln)
func current_spread() -> float:
	if slot == GLOCK:
		# GLOCK18_PrimaryAttack: luft, rörelse, duck, stående
		if not player.on_ground:
			return 1.0 * (1.0 - accuracy)
		if player.speed_units() > 0.0:
			return 0.165 * (1.0 - accuracy)
		if player.ducked:
			return 0.075 * (1.0 - accuracy)
		return 0.1 * (1.0 - accuracy)
	if slot == USP:
		# USP::PrimaryAttack: luft, rörelse, duck, stående
		var sil: bool = silenced[USP]
		if not player.on_ground:
			return (1.3 if sil else 1.2) * (1.0 - accuracy)
		if player.speed_units() > 0.0:
			return (0.25 if sil else 0.225) * (1.0 - accuracy)
		if player.ducked:
			return (0.125 if sil else 0.08) * (1.0 - accuracy)
		return (0.15 if sil else 0.1) * (1.0 - accuracy)
	if slot == M4:
		# M4A1::PrimaryAttack: ingen duck-gren, och ljuddämparen ger lite
		# större spridning stående
		if not player.on_ground:
			return 0.035 + 0.4 * accuracy
		if player.speed_units() > 140.0:
			return 0.035 + 0.07 * accuracy
		return (0.025 if silenced[M4] else 0.02) * accuracy
	if not player.on_ground:
		return 0.04 + 0.4 * accuracy
	if player.speed_units() > 140.0:
		return 0.04 + 0.07 * accuracy
	return 0.0275 * accuracy


func _physics_process(dt: float) -> void:
	_time += dt
	if player.dead:
		return
	deploy_left = maxf(deploy_left - dt, 0.0)
	_knife_anim = maxf(_knife_anim - dt / 0.35, 0.0)

	# 1/2/3 och Q: byt vapen
	var want: int = player.cmd_slot
	if want != 0 and want != _slot_held and drop_left <= 0.0:
		var target := _last_slot if want == -1 else kind_in_slot(want)
		if target != slot and owned.get(target, false):
			switch_to(target)
	_slot_held = want

	# G: släng vapnet (en gång per tryck). Kniven går inte att släppa.
	var drop_pressed: bool = player.cmd_drop and not _drop_held
	_drop_held = player.cmd_drop
	if drop_left > 0.0:
		var before := drop_left
		drop_left -= dt
		var release := DROP_TIME * (1.0 - DROP_RELEASE)
		if before > release and drop_left <= release:
			_release_gun()
		if drop_left <= 0.0:
			drop_left = 0.0
	elif drop_pressed and is_gun():
		drop_left = DROP_TIME
		reload_left = 0.0      # en pågående omladdning avbryts
		_mag.position = _mag_rest
		_mag.visible = true

	var ready: bool = owned[slot] and drop_left <= 0.0 and deploy_left <= 0.0
	if slot == KNIFE:
		if ready and _time >= _next_fire:
			if player.cmd_fire:
				_knife_attack(false)
			elif player.cmd_fire2:
				_knife_attack(true)
		return

	# högerklick: ljuddämparen på eller av (M4A1 och USP). Läget byts
	# direkt som i originalet, men man kan inte skjuta förrän det är klart.
	var fire2_pressed: bool = player.cmd_fire2 and not _fire2_held
	_fire2_held = player.cmd_fire2
	var d := def()
	if _sil_left > 0.0:
		_sil_left = maxf(_sil_left - dt, 0.0)
		ready = false
	elif fire2_pressed and ready and reload_left <= 0.0 and d.has("silencer"):
		silenced[slot] = not silenced[slot]
		_sil_total = d.silencer
		_sil_left = _sil_total
		_next_fire = _time + _sil_total
		_click_player.pitch_scale = 1.3
		_click_player.play()
		ready = false
	var rt: float = d.reload
	if reload_left > 0.0:
		# ljuden ligger på samma andel av omladdningen som för AK:n
		var e0 := (rt - reload_left) * RELOAD_TIME / rt
		reload_left -= dt
		var e1 := (rt - reload_left) * RELOAD_TIME / rt
		for t: float in RELOAD_SOUNDS:
			if e0 < t and e1 >= t:
				_click_player.pitch_scale = 1.0 if t != RELOAD_SOUNDS[2] else 0.8
				_click_player.play()
		if reload_left <= 0.0:
			var need: int = min(d.clip - clip, reserve)
			clip += need
			reserve -= need
	elif ready and player.cmd_reload and clip < d.clip and reserve > 0:
		_start_reload()

	# Glocken skjuter ett skott per tryck (m_iShotsFired > 1 -> inget skott)
	var trigger: bool = player.cmd_fire and (d.auto or not _trigger_held)
	if ready and trigger and reload_left <= 0.0 and _time >= _next_fire:
		if clip > 0:
			_fire()
		elif reserve > 0:
			_start_reload()
		else:
			_click_player.play()
			_next_fire = _time + 0.2
	_trigger_held = player.cmd_fire

	# ItemPostFrame: när avtryckaren släpps begränsas räknaren till 15, och
	# efter 0,4 s minskar den med ett skott var 0,0225 s. I originalet
	# nollställs INTE accuracy när räknaren nått noll, så första skottet
	# efter en lång salva har fortfarande salvans spridning.
	if not player.cmd_fire and is_rifle(slot):
		if _delay_fire:
			_delay_fire = false
			shots_fired = mini(shots_fired, 15)
			_decay_timer = -0.4
		if shots_fired > 0:
			_decay_timer += dt
			# ett steg per tick som mest, och timern startar om från noll:
			# vid 100 tick/s blir det i praktiken ett skott var 0,03 s
			if _decay_timer > 0.0:
				_decay_timer = -0.0225
				shots_fired -= 1


func refill() -> void:
	clip = def().get("clip", 0)
	reserve = def().get("reserve", 0)
	reload_left = 0.0
	_click_player.play()


func _start_reload() -> void:
	reload_left = def().reload
	shots_fired = 0
	accuracy = base_accuracy(slot)
	_delay_fire = false


# --- byta, släppa och plocka upp ---

func switch_to(target: int, animate := true) -> void:
	if slot != target:
		_last_slot = slot
	if slot != KNIFE:
		_store[slot] = {"clip": clip, "reserve": reserve, "accuracy": accuracy, "shots": shots_fired}
	slot = target
	if target != KNIFE:
		var s: Dictionary = _store.get(target, {})
		clip = s.get("clip", DEFS[target].clip)
		reserve = s.get("reserve", DEFS[target].reserve)
		accuracy = s.get("accuracy", base_accuracy(target))
		shots_fired = s.get("shots", 0)
	reload_left = 0.0
	drop_left = 0.0
	_sil_left = 0.0
	_delay_fire = false
	_last_fire = 0.0
	_show_slot(target)
	deploy_left = DEPLOY_TIME if animate else 0.0
	_next_fire = _time + deploy_left
	player.max_speed = DEFS[target].speed * U
	_click_player.pitch_scale = 1.15
	_click_player.play()


func give(kind: int, new_clip: int, new_reserve: int, take_out := true, animate := true) -> void:
	owned[kind] = true
	_store[kind] = {"clip": new_clip, "reserve": new_reserve,
		"accuracy": base_accuracy(kind), "shots": 0}
	if take_out:
		if slot == kind:
			slot = KNIFE        # så att switch_to läser in det nya vapnets ammo
		switch_to(kind, animate)


func equip(new_clip: int, new_reserve: int, animate := true) -> void:
	# Plocka upp en AK och ta fram den (DefaultDeploy) med dess ammunition.
	give(AK, new_clip, new_reserve, true, animate)


func reset_loadout(team := 1, with_rifle := false) -> void:
	# Ny start med lagets vapen, alla fulla: T får Glock och kniv, CT USP och
	# kniv, som i CS. Geväret (AK eller M4A1) plockas upp från marken; med
	# with_rifle har man det redan (självtestet och testbanan).
	# Ljuddämparna är av.
	var rifle := M4 if team == 2 else AK
	var pistol := USP if team == 2 else GLOCK
	_default_kinds = [rifle, pistol]
	set_team_look(team)
	owned = {AK: false, GLOCK: false, KNIFE: true, M4: false, USP: false}
	owned[pistol] = true
	silenced = {M4: false, USP: false}
	_store = {pistol: {"clip": DEFS[pistol].clip, "reserve": DEFS[pistol].reserve,
		"accuracy": base_accuracy(pistol), "shots": 0}}
	_last_slot = pistol
	if with_rifle:
		give(rifle, DEFS[rifle].clip, DEFS[rifle].reserve)
	else:
		_last_slot = KNIFE
		slot = KNIFE           # så att switch_to läser in pistolens ammo
		switch_to(pistol, false)


## Vi dog: det bästa vapnet (geväret, annars pistolen) faller till marken,
## som i CS. Ger {kind, clip, reserve}, eller tomt om man bara hade kniven.
func take_best() -> Dictionary:
	for k: int in [kind_in_slot(1), kind_in_slot(2)]:
		if not owned[k]:
			continue
		var c := clip if slot == k else int(_store.get(k, {}).get("clip", 0))
		var r := reserve if slot == k else int(_store.get(k, {}).get("reserve", 0))
		owned[k] = false
		_store.erase(k)
		return {"kind": k, "clip": c, "reserve": r}
	return {}


func _show_slot(kind: int) -> void:
	for k in _vms:
		_vms[k].visible = k == kind
	_vm = _vms[kind]
	_vm_rest = _vm.get_meta("rest")
	_mag = _vm.get_meta("mag") if _vm.has_meta("mag") else null
	if _mag:
		_mag_rest = _mag.get_meta("rest")
		_mag.position = _mag_rest
		_mag.visible = true
	if _vm.has_meta("muzzle"):
		_flash.reparent(_vm, false)
		_flash.position = _vm.get_meta("muzzle")
	_flash.visible = false


func _release_gun() -> void:
	# Vapnet lämnar handen: det skapas som ett föremål i världen (main.gd)
	# och tar med sig sin ammunition. Sedan tas det bästa som finns kvar fram.
	var kind := slot
	owned[kind] = false
	_store.erase(kind)
	_vm.visible = false
	var cam: Transform3D = get_parent().global_transform
	var fwd := -cam.basis.z
	# släpps rakt ner strax framför fötterna, liggande plant
	var flat := Vector3(fwd.x, 0, fwd.z).normalized()
	var xform := Transform3D(Basis.looking_at(flat), cam.origin + flat * 0.6 + Vector3.DOWN * 0.6)
	dropped.emit(xform, flat * THROW_SPEED * U, clip, reserve, kind)
	clip = 0
	reserve = 0
	_click_player.pitch_scale = 0.7
	_click_player.play()
	var next := kind_in_slot(2) if owned[kind_in_slot(2)] else KNIFE
	if owned[kind_in_slot(1)]:
		next = kind_in_slot(1)
	slot = KNIFE if next != KNIFE else slot   # inget att spara undan
	switch_to(next)
	_last_slot = next


# --- kniven ---

func _knife_attack(stab: bool) -> void:
	var k: Dictionary = KNIFE_STAB if stab else KNIFE_SLASH
	_knife_anim = 1.0
	_knife_stab = stab
	var b: Basis = player.aim_basis()
	var src: Vector3 = player.eye_position()
	var q := PhysicsRayQueryParameters3D.create(src, src - b.z * k.range * U)
	q.exclude = [player.get_rid()]
	q.collision_mask = 1
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		_next_fire = _time + k.miss
		_swish_player.pitch_scale = 0.85 if stab else 1.0
		_swish_player.play()
		return
	_next_fire = _time + k.hit
	var col = hit["collider"]
	if col != null and col.has_meta("hitgroup"):
		var group: String = col.get_meta("hitgroup")
		var target = col.get_meta("target")
		var dmg := float(k.damage)
		# stick i ryggen: man tittar åt samma håll som den man sticker
		if stab and target.has_method("facing"):
			var mine := Vector3(-b.z.x, 0, -b.z.z).normalized()
			if mine.dot(target.facing()) > 0.8:
				dmg *= BACKSTAB
		target.take_hit(group, dmg * HIT_SCALE[group], hit["position"])
		_thud_player.play()
	else:
		_click_player.pitch_scale = 0.55
		_click_player.play()
		if hit["normal"] != Vector3.ZERO:
			_add_hole(hit["position"], hit["normal"])


func _fire() -> void:
	var d := def()
	if slot == GLOCK:
		# GLOCK18Fire: träffsäkerheten blir sämre ju tätare man skjuter,
		# mellan 0,6 och 0,9. Spridningen räknas på värdet före skottet.
		if _last_fire != 0.0:
			accuracy -= (0.325 - (_time - _last_fire)) * 0.275
			accuracy = clampf(accuracy, 0.6, 0.9)
		_last_fire = _time
	elif slot == USP:
		# USPFire: samma sak, mellan 0,6 och 0,92 och med 0,3 s
		if _last_fire != 0.0:
			accuracy -= (0.3 - (_time - _last_fire)) * 0.275
			accuracy = clampf(accuracy, 0.6, 0.92)
		_last_fire = _time
	var spread := current_spread()
	clip -= 1
	_next_fire = _time + d.cycle
	_delay_fire = true
	shots_fired += 1
	shots_total += 1
	if slot == AK:
		# Heltalsdivision som i originalet: 0,35 för skott 1–5, sedan direkt taket.
		@warning_ignore("integer_division")
		var steps: int = (shots_fired * shots_fired * shots_fired) / 200
		accuracy = minf(float(steps) + 0.35, 1.25)
	elif slot == M4:
		# M4A1Fire: skott³ / 220 (heltal) + 0,3, högst 1
		@warning_ignore("integer_division")
		var steps: int = (shots_fired * shots_fired * shots_fired) / 220
		accuracy = minf(float(steps) + 0.3, 1.0)

	# Kulan går i siktriktningen PLUS rekylen (v_angle + punchangle).
	var b: Basis = player.aim_basis()
	var x := _rng.randf_range(-0.5, 0.5) + _rng.randf_range(-0.5, 0.5)
	var y := _rng.randf_range(-0.5, 0.5) + _rng.randf_range(-0.5, 0.5)
	var dir := (-b.z + b.x * x * spread + b.y * y * spread).normalized()
	_fire_bullet(player.eye_position(), dir)

	# Rekyl (KickBack). Ordningen är originalets: all fart i sidled räknas
	# som rörelse, även i luften. Duckens mildare rekyl gäller bara när man
	# står helt still – det är därför man sätter sig och sprejar.
	if slot == GLOCK or slot == USP:
		player.punch.x += 2.0          # punchangle.x -= 2: en fast knyck uppåt
	elif slot == M4:
		if player.speed_units() > 0.0:
			_kick(1.0, 0.45, 0.28, 0.045, 3.75, 3.0, 7)
		elif not player.on_ground:
			_kick(1.2, 0.5, 0.23, 0.15, 5.5, 3.5, 6)
		elif player.ducked:
			_kick(0.6, 0.3, 0.2, 0.0125, 3.25, 2.0, 7)
		else:
			_kick(0.65, 0.35, 0.25, 0.015, 3.5, 2.25, 7)
	elif player.speed_units() > 0.0:
		_kick(1.5, 0.45, 0.225, 0.05, 6.5, 2.5, 7)
	elif not player.on_ground:
		_kick(2.0, 1.0, 0.5, 0.35, 9.0, 6.0, 5)
	elif player.ducked:
		_kick(0.9, 0.35, 0.15, 0.025, 5.5, 1.5, 9)
	else:
		_kick(1.0, 0.375, 0.175, 0.0375, 5.75, 1.75, 8)

	_eject_shell()
	_vm_anim = _rng.randi_range(0, 2)   # tre olika skjutanimationer
	_vm_kick = 1.0
	var sil: bool = silenced.get(slot, false)
	if not sil:                    # ljuddämparen tar bort mynningsflamman
		_flash_left = 0.045
		_flash.visible = true
		_flash.rotation.z = _rng.randf() * TAU
		# I WebGL ritas allt i lampans närhet en extra gång medan den lyser, och
		# första gången kompileras nya shaders, så där får flamman ingen lampa.
		_flash_light.visible = not _web
	var code: int = {AK: 0, GLOCK: 1, M4: 2, USP: 4}[slot] + (1 if sil else 0)
	var snd: AudioStreamPlayer = [_shot_player, _pistol_player, _m4_player,
		_m4_sil_player, _usp_player, _usp_sil_player][code]
	snd.pitch_scale = float(94 + _rng.randi_range(0, 15)) / 100.0   # som PLAY_EVENT_SOUND
	snd.play()
	fired.emit(code)


func _fire_bullet(src: Vector3, dir: Vector3) -> void:
	# FireBullets3. Skadan är ett heltal och avrundas nedåt i varje steg.
	var space := get_world_3d().direct_space_state
	var distance := DISTANCE
	var d := def()
	var penetration: int = d.pen
	var power: int = d.power
	var sil: bool = silenced.get(slot, false)
	var damage: int = d.damage_sil if sil else d.damage
	var range_mod: float = d.range_mod_sil if sil else d.range_mod
	var dmg_mod := 0.5
	while penetration > 0:
		var q := PhysicsRayQueryParameters3D.create(src, src + dir * distance * U)
		q.exclude = [player.get_rid()]
		q.collision_mask = 1
		q.hit_from_inside = true      # startar kulan inne i en tjock vägg tar det stopp
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var col = hit["collider"]
		var surface: String = col.get_meta("material", "") if col != null else ""
		if MATERIALS.has(surface):
			power = int(power * MATERIALS[surface][0])
			if MATERIALS[surface][1] >= 0.0:
				dmg_mod = MATERIALS[surface][1]
		penetration -= 1
		var cur_dist: float = src.distance_to(hit["position"]) / U
		damage = int(damage * pow(range_mod, cur_dist / 500.0))
		if cur_dist > d.pen_dist:
			penetration = 0
		var dist_mod := 0.5
		# bara banan räknas som vägg (SOLID_BSP); tavlor och spelare gör det inte
		var is_world: bool = col is StaticBody3D and not col.has_meta("target")
		if not is_world or penetration == 0:
			power = 42
			dmg_mod = 0.75
			dist_mod = 0.75
		if col != null and col.has_meta("hitgroup"):
			var group: String = col.get_meta("hitgroup")
			col.get_meta("target").take_hit(group, float(damage) * HIT_SCALE[group], hit["position"])
		elif hit["normal"] != Vector3.ZERO:
			_add_hole(hit["position"], hit["normal"])
		src = hit["position"] + dir * power * U
		distance = (distance - cur_dist) * dist_mod
		damage = int(damage * dmg_mod)


func _eject_shell() -> void:
	# EV_EjectBrass: hylsan kastas åt höger, uppåt och lite framåt och
	# studsar i 2,5 s.
	var b: Basis = player.camera.global_basis
	var fwd := -b.z
	var right := b.x
	var up := b.y
	var origin: Vector3 = player.eye_position() + player.velocity * 0.1 \
		+ (fwd * 20.0 - up * 8.0 + right * 10.0) * U
	var vel: Vector3 = player.velocity * 0.5 + (right * _rng.randf_range(50.0, 70.0) \
		+ up * _rng.randf_range(75.0, 175.0) + fwd * _rng.randf_range(25.0, 250.0)) * U
	var s := RigidBody3D.new()
	s.collision_layer = 2         # varken spelaren eller kulor krockar med hylsor
	s.collision_mask = 1
	s.mass = 0.01
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.006
	shape.height = 0.04
	cs.shape = shape
	s.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = _shell_mesh
	mi.material_override = _shell_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.add_child(mi)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.4
	s.physics_material_override = pm
	get_tree().current_scene.add_child(s)
	s.global_transform = Transform3D(b * Basis(Vector3.FORWARD, PI * 0.5), origin)
	s.linear_velocity = vel
	s.angular_velocity = Vector3(_rng.randf_range(-20, 20), _rng.randf_range(-20, 20), _rng.randf_range(-20, 20))
	get_tree().create_timer(2.5).timeout.connect(s.queue_free)
	_shells.append(s)
	if _shells.size() > MAX_SHELLS:
		var old = _shells.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _kick(up_base: float, lat_base: float, up_mod: float, lat_mod: float, up_max: float, lat_max: float, change: int) -> void:
	# KickBack, originalets version: taket gäller bara åt det håll man sparkas.
	var up := up_base
	var lat := lat_base
	if shots_fired > 1:
		up += shots_fired * up_mod
		lat += shots_fired * lat_mod
	player.punch.x = minf(player.punch.x + up, up_max)
	if _kick_dir > 0.0:
		player.punch.y = minf(player.punch.y + lat, lat_max)
	else:
		player.punch.y = maxf(player.punch.y - lat, -lat_max)
	if _rng.randi_range(0, change) == 0:
		_kick_dir = -_kick_dir


func _add_hole(pos: Vector3, normal: Vector3) -> void:
	# Alla kulhål ritas med ett enda anrop (MultiMesh). De äldsta skrivs över
	# när MAX_HOLES är nått.
	if _holes_mmi == null or not is_instance_valid(_holes_mmi):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _hole_mesh
		mm.instance_count = MAX_HOLES
		mm.visible_instance_count = 0
		_holes_mmi = MultiMeshInstance3D.new()
		_holes_mmi.multimesh = mm
		_holes_mmi.material_override = _hole_mat
		_holes_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holes_mmi.custom_aabb = AABB(Vector3(-1000, -1000, -1000), Vector3(2000, 2000, 2000))
		get_tree().current_scene.add_child(_holes_mmi)
		_hole_next = 0
	var up := Vector3.UP if abs(normal.y) < 0.99 else Vector3.RIGHT
	var mm2 := _holes_mmi.multimesh
	mm2.set_instance_transform(_hole_next, Transform3D(Basis.looking_at(-normal, up), pos + normal * 0.004))
	_hole_next = (_hole_next + 1) % MAX_HOLES
	mm2.visible_instance_count = mini(mm2.visible_instance_count + 1, MAX_HOLES)


func _process(dt: float) -> void:
	_vm_kick = max(_vm_kick - dt * 9.0, 0.0)
	# Gungning som i V_CalcRefdef: vapnet följer vyns gungning och får
	# dessutom bob*0,4 framåt, bob uppåt och lite vridning. Förflyttningen
	# skalas som vapenmodellen (0,38).
	var bob: float = player.bob
	var bob_pos := Vector3(0, bob, -bob * 0.4) * U * _vm.scale.x
	var bob_rot := Vector3(-bob * 0.3, -bob * 0.5, -bob)
	# tre skjutanimationer: samma rekyl bakåt, olika vridning åt sidan
	var anim_roll: float = [0.0, 1.5, -1.5][_vm_anim] * _vm_kick
	var anim_yaw: float = [0.0, -0.8, 0.8][_vm_anim] * _vm_kick
	var off := Vector3(0, 0, 0.018 * _vm_kick)       # förflyttning (m)
	var rot := Vector3(2.5 * _vm_kick, anim_yaw, anim_roll)   # vridning (grader)

	if reload_left > 0.0 and _mag:
		var rt := reload_time()
		var a := _reload_anim((rt - reload_left) * RELOAD_TIME / rt)
		off += a[0]
		rot += a[1]
	elif _mag:
		_mag.position = _mag_rest
		_mag.visible = true
	if slot == KNIFE and _knife_anim > 0.0:
		var t := 1.0 - _knife_anim
		# Kniven hålls upprätt, så bladet fälls framåt i båda attackerna.
		if _knife_stab:
			# stick: lite tillbaka och upp, sedan bladet framåt och en stöt
			# in mot mitten, och tillbaka
			var pull := sin(clampf(t / 0.3, 0.0, 1.0) * PI)
			var th := sin(clampf((t - 0.12) / 0.88, 0.0, 1.0) * PI)
			off += Vector3(0.0, 0.015, 0.035) * pull + Vector3(-0.015, -0.01, -0.07) * th
			rot += Vector3(12.0 * pull - 78.0 * th, 4.0 * th, 0.0)
		else:
			# hugg: bladet fälls framåt och sveper från höger till vänster
			var j := sin(t * PI)
			var s := smoothstep(0.0, 1.0, t)
			off += Vector3(0.03 - 0.09 * s, 0.02 * j, -0.035 * j)
			rot += Vector3(-50.0 * j, 35.0 * s - 10.0, -25.0 + 85.0 * s)
	if _sil_left > 0.0:
		# ljuddämparen skruvas: vapnet vrids in mot mitten och tillbaka
		var j := sin((1.0 - _sil_left / _sil_total) * PI)
		off += Vector3(-0.035, -0.025, 0.02) * j
		rot += Vector3(12.0, 28.0, 14.0) * j
	if _vm.has_meta("silencer"):
		# halvvägs genom animationen sitter den på (eller är av)
		var on: bool = silenced.get(slot, false)
		if _sil_left > _sil_total * 0.5:
			on = not on
		_vm.get_meta("silencer").visible = on
	if deploy_left > 0.0:
		# dras upp underifrån med pipan nedåt
		var k := deploy_left / DEPLOY_TIME
		k = k * k * (3.0 - 2.0 * k)
		off += Vector3(0.01, -0.11, 0.03) * k
		rot += Vector3(-55.0, 8.0, 20.0) * k
	if drop_left > 0.0:
		# vapnet sänks rakt ner ur bild och släpps
		var d := clampf((1.0 - drop_left / DROP_TIME) / DROP_RELEASE, 0.0, 1.0)
		d = d * d
		off += Vector3(0, -0.16, -0.02) * d
		rot += Vector3(-30.0, 0, 0) * d

	_vm.position = _vm_rest + bob_pos + off
	_vm.rotation = Vector3(
		deg_to_rad(rot.x + bob_rot.x),
		deg_to_rad(rot.y + bob_rot.y),
		deg_to_rad(rot.z + bob_rot.z))
	if _vm.has_meta("arms"):
		_vm.get_meta("arms").update()
	if _flash_left > 0.0:
		_flash_left -= dt
		if _flash_left <= 0.0:
			_flash.visible = false
			_flash_light.visible = false


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _reload_anim(e: float) -> Array:
	# Omladdning i fem delar över 2,45 s (samma längd som originalets):
	# luta geväret, magasinet ut, nytt magasin in, dra mekanismen, tillbaka.
	var tilt := _ease(e / 0.3) * (1.0 - _ease((e - 2.05) / 0.4))
	var off := Vector3(-0.02, -0.035, 0.01) * tilt
	var rot := Vector3(10.0, 12.0, 32.0) * tilt
	# magasinet (i vapenmodellens egna koordinater, före skalningen 0,38)
	var mag_y := 0.0
	if e < 0.3:
		mag_y = 0.0
	elif e < 0.62:
		mag_y = -0.5 * _ease((e - 0.3) / 0.32)
	elif e < 1.0:
		mag_y = -0.5
	elif e < 1.38:
		mag_y = -0.4 * (1.0 - _ease((e - 1.0) / 0.38))
	_mag.position = _mag_rest + Vector3(0, mag_y, 0.06 * mag_y)
	_mag.visible = mag_y > -0.45
	# magasinet slår i: liten stöt uppåt
	if e >= 1.38 and e < 1.52:
		var j := sin((e - 1.38) / 0.14 * PI)
		off += Vector3(0, 0.008, 0) * j
		rot += Vector3(4.0, 0, 0) * j
	# mekanismen dras: snabbt ryck bakåt och fram
	if e >= 1.75 and e < 2.0:
		var j := sin((e - 1.75) / 0.25 * PI)
		off += Vector3(0.006, 0.004, 0.03) * j
		rot += Vector3(7.0, -4.0, -6.0) * j
	return [off, rot]


func _box(size: Vector3, pos: Vector3, mat: Material, rot_x_deg := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = mat
	m.position = pos
	m.rotation.x = deg_to_rad(rot_x_deg)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vm.add_child(m)
	return m


func _build_viewmodels() -> void:
	_vm = Node3D.new()
	_vm.scale = Vector3.ONE * 0.38
	_vm.position = _vm_rest
	add_child(_vm)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.07, 0.07, 0.08)
	metal.metallic = 0.85
	metal.roughness = 0.42

	_vm_model(AK, 0.38, -0.6, 0.06)
	_mag = _vm.get_meta("mag")

	_flash = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.22, 0.22)
	_flash.mesh = qm
	var fgrad := Gradient.new()
	fgrad.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	fgrad.set_color(1, Color(1.0, 0.5, 0.1, 0.0))
	var ftex := GradientTexture2D.new()
	ftex.gradient = fgrad
	ftex.fill = GradientTexture2D.FILL_RADIAL
	ftex.fill_from = Vector2(0.5, 0.5)
	ftex.fill_to = Vector2(1.0, 0.5)
	ftex.width = 64
	ftex.height = 64
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = ftex
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(2.5, 2.0, 1.2)
	_flash.material_override = fm
	_flash.position = Vector3(0, 0.005, -0.6)
	_flash.visible = false
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vm.add_child(_flash)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.75, 0.4)
	_flash_light.light_energy = 2.5
	_flash_light.omni_range = 7.0
	_flash_light.position = Vector3(0, 0, -0.9)
	_flash_light.visible = false
	add_child(_flash_light)
	_vm.set_meta("rest", _vm_rest)
	_vm.set_meta("muzzle", _flash.position)
	_vms[AK] = _vm
	_hands(Vector3(0, -0.08, 0.095), Vector3(0, -0.006, -0.235), -18.0)
	_build_glock(metal)
	_build_knife(metal)
	_build_m4(metal)
	_build_usp(metal)


func _new_vm(rest: Vector3) -> void:
	_vm = Node3D.new()
	_vm.scale = Vector3.ONE * 0.38
	_vm.position = rest
	_vm.set_meta("rest", rest)
	_vm.visible = false
	add_child(_vm)


func _build_glock(metal: StandardMaterial3D) -> void:
	# Glock: mörk slide, ram och grepp i plast, magasin i greppet.
	_new_vm(Vector3(0.07, -0.072, -0.19))
	_vm_model(GLOCK, 0.045, -0.155, 0.047)
	_vm.set_meta("muzzle", Vector3(0, 0.02, -0.2))
	_vms[GLOCK] = _vm
	_pistol_hands(Vector3(0, -0.04, 0.005), -14.0)


# --- vapenmodellerna i förstapersonsvyn ---
const WM := preload("res://weapon_models.gd")


## Modellen med pipan framåt (-z) mellan z_back och z_front och överkanten
## på top (vapnets koordinater, samma yta som de gamla blockvapnen).
func _vm_model(kind: int, z_back: float, z_front: float, top: float) -> void:
	var g := WM.fitted(WM.FILES[kind], z_back - z_front)
	g.rotation.y = PI / 2
	var size: Vector3 = g.get_meta("size")
	g.position = Vector3(0, top - size.y * 0.5, (z_back + z_front) * 0.5)
	_vm.add_child(g)
	# Omladdningen flyttar ett magasin. Modellen är i ett stycke, så här
	# är magasinet tomt och syns inte.
	var mag := MeshInstance3D.new()
	_vm.add_child(mag)
	mag.set_meta("rest", mag.position)
	_vm.set_meta("mag", mag)


func _vm_silencer(kind: int, center: Vector3, length: float) -> void:
	var sil := WM.fitted(WM.SILENCERS[kind], length)
	sil.rotation.y = PI / 2
	sil.position = center
	sil.visible = false
	_vm.add_child(sil)
	_vm.set_meta("silencer", sil)


# --- händerna i förstapersonsvyn ---
# Figurmodellens underarmar och händer (fp_arms.gd), i lagets kläder. Varje
# vapen har egna armar som sträcks ut till dess grepp.
const FP_ARMS := preload("res://fp_arms.gd")


func set_team_look(team: int) -> void:
	FP_ARMS.set_team(team)


func _new_arms() -> Node3D:
	var arms := FP_ARMS.new()
	_vm.set_meta("arms", arms)
	_vm.add_child(arms)
	var rest: Vector3 = _vm.get_meta("rest") if _vm.has_meta("rest") else _vm.position
	arms.setup(-rest / _vm.scale.x, _vm.scale.x)
	return arms


## Höger hand runt greppet (handflatan mot greppets högra sida)
func _right_hand(grip: Vector3, _tilt: float) -> Node3D:
	var arms := _new_arms()
	arms.grip("r", grip, Vector3(-0.25, 0.0, -1.0), Vector3(-1.0, 0.0, -0.25), Vector3(0.6, -1.0, 0.3))
	return arms


## Gevärsgreppen: [förskjutning, fingrar, handflata, armbåge, böjning]
const RIFLE_R := [Vector3(0.015, 0.01, 0.0), Vector3(-0.1, -0.45, -1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.6, -1.0, 0.3), 1.2]
const RIFLE_L := [Vector3(0, -0.018, -0.03), Vector3(0.6, 0.1, -0.8), Vector3(0, 1, 0), Vector3(-0.5, -1.0, 0.2), 1.0]


## Gevär: höger hand på greppet, vänster under handskyddet
func _hands(grip: Vector3, fore: Vector3, _tilt: float) -> void:
	var arms := _new_arms()
	arms.grip("r", grip + RIFLE_R[0], RIFLE_R[1], RIFLE_R[2], RIFLE_R[3], RIFLE_R[4])
	arms.grip("l", fore + RIFLE_L[0], RIFLE_L[1], RIFLE_L[2], RIFLE_L[3], RIFLE_L[4])


## Pistol: grip = greppets mitt. Höger handflata mot greppets högra sida med
## fingrarna runt framsidan, vänster hand runt de högra fingrarna.
func _pistol_hands(grip: Vector3, _tilt: float) -> void:
	var arms := _new_arms()
	arms.grip("r", grip + Vector3(0.02, 0.0, 0.01), Vector3(-0.1, -0.3, -1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.6, -1.0, 0.3), 1.3)
	arms.grip("l", grip + Vector3(-0.024, -0.01, 0.015), Vector3(0.25, -0.3, -1.0), Vector3(1.0, 0.0, 0.1), Vector3(-0.6, -1.0, 0.3), 1.45)


## Kniven hålls upprätt i näven: handtaget lodrätt i handen, bladet uppåt
## och lite framåt. grip = handtagets mitt.
const KNIFE_TILT := 70.0
func _knife_hand(grip: Vector3) -> void:
	# modellen ligger längs -z med bladet framåt: tippa upp den runt handtaget
	var g: Node3D = _vm.get_child(0)
	var size: Vector3 = g.get_meta("size")
	g.basis = Basis(Vector3.RIGHT, deg_to_rad(KNIFE_TILT)) * Basis(Vector3.UP, PI / 2)
	# handtaget är bakersta tredjedelen: dess mitt ligger 1/3 bakom modellens mitt
	g.position = grip + g.basis * Vector3(size.x / 3.0, 0, 0)
	var arms := _new_arms()
	var up := Basis(Vector3.RIGHT, deg_to_rad(KNIFE_TILT - 90.0))
	arms.grip("r", grip + Vector3(0.018, 0.0, 0.012), up * Vector3(-0.15, 0.0, -1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.6, -1.0, 0.3), 1.45, Vector2(-0.5, 0.6))
	arms.hide_arm("l")


## En cylinder längs pipan (z), t.ex. pipa och ljuddämpare
func _cyl(radius: float, length: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = 12
	m.mesh = c
	m.material_override = mat
	m.rotation.x = deg_to_rad(90)
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vm.add_child(m)
	return m


func _build_m4(metal: StandardMaterial3D) -> void:
	# M4A1: svart låda med bärhandtag, rundat handskydd, rakt magasin,
	# kolv i plast och en lång ljuddämpare som kan skruvas på pipan.
	_new_vm(Vector3(0.085, -0.088, -0.2))
	_vm_model(M4, 0.36, -0.575, 0.075)
	_vm_silencer(M4, Vector3(0, 0.0, -0.7), 0.27)
	_vm.set_meta("muzzle", Vector3(0, 0.0, -0.62))
	_vms[M4] = _vm
	_hands(Vector3(0, -0.08, 0.09), Vector3(0, -0.004, -0.23), -18.0)


func _build_usp(metal: StandardMaterial3D) -> void:
	# USP: längre och kantigare än Glocken, ljuddämpare på pipan.
	_new_vm(Vector3(0.07, -0.072, -0.19))
	_vm_model(USP, 0.045, -0.165, 0.05)
	_vm_silencer(USP, Vector3(0, 0.021, -0.25), 0.17)
	_vm.set_meta("muzzle", Vector3(0, 0.02, -0.2))
	_vms[USP] = _vm
	_pistol_hands(Vector3(0, -0.04, 0.005), -12.0)


func _build_knife(metal: StandardMaterial3D) -> void:
	# Kniv: svart handtag, liten parerstång och ett ljust blad framåt.
	_new_vm(Vector3(0.1, -0.1, -0.2))
	_vm_model(KNIFE, 0.11, -0.225, 0.01)
	_vms[KNIFE] = _vm
	_knife_hand(Vector3(0, -0.035, 0.02))


func _make_wave(length: float, kind: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + kind
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf_range(-1.0, 1.0)
		var s := 0.0
		if kind == 0:   # skott: skarp smäll + dov kropp + lågt tryck
			lp = lerp(lp, noise, 0.22)
			s = noise * exp(-t * 55.0) * 0.55 + lp * exp(-t * 13.0) * 1.1 + sin(TAU * 85.0 * t) * exp(-t * 22.0) * 0.7
		elif kind == 3: # pistol: kortare och ljusare smäll
			lp = lerp(lp, noise, 0.35)
			s = noise * exp(-t * 70.0) * 0.6 + lp * exp(-t * 20.0) * 0.9 + sin(TAU * 140.0 * t) * exp(-t * 30.0) * 0.5
		elif kind == 2: # kniv genom luften: brus som sveper upp och ner
			lp = lerp(lp, noise, 0.12 + 0.3 * sin(PI * t / length))
			s = lp * sin(PI * t / length) * 1.4
		elif kind == 5: # M4A1: skarpare och ljusare än AK:n, kortare eko
			lp = lerp(lp, noise, 0.3)
			s = noise * exp(-t * 70.0) * 0.6 + lp * exp(-t * 17.0) * 0.95 + sin(TAU * 115.0 * t) * exp(-t * 26.0) * 0.55
		elif kind == 6 or kind == 8: # ljuddämpat: ett dovt "pfft" och mekanikens klick
			lp = lerp(lp, noise, 0.12 if kind == 6 else 0.16)
			s = lp * exp(-t * 38.0) * 1.3 + noise * exp(-t * 260.0) * 0.35 				+ sin(TAU * (60.0 if kind == 6 else 80.0) * t) * exp(-t * 40.0) * 0.3
		elif kind == 7: # USP: tyngre och dovare än Glocken
			lp = lerp(lp, noise, 0.28)
			s = noise * exp(-t * 60.0) * 0.55 + lp * exp(-t * 15.0) * 1.0 + sin(TAU * 95.0 * t) * exp(-t * 24.0) * 0.6
		elif kind == 4: # kniv i en tavla: dov duns
			lp = lerp(lp, noise, 0.1)
			s = lp * exp(-t * 25.0) * 1.6 + sin(TAU * 110.0 * t) * exp(-t * 30.0) * 0.6
		else:           # mekaniskt klick
			lp = lerp(lp, noise, 0.6)
			s = lp * exp(-t * 90.0) * 0.8
		data.encode_s16(i * 2, int(clamp(s, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


func _build_audio() -> void:
	_shot_player = AudioStreamPlayer.new()
	_shot_player.stream = _make_wave(0.4, 0)
	_shot_player.max_polyphony = 6
	_shot_player.volume_db = -6.0
	add_child(_shot_player)
	_click_player = AudioStreamPlayer.new()
	_click_player.stream = _make_wave(0.08, 1)
	_click_player.volume_db = -8.0
	add_child(_click_player)
	_pistol_player = AudioStreamPlayer.new()
	_pistol_player.stream = _make_wave(0.3, 3)
	_pistol_player.max_polyphony = 4
	_pistol_player.volume_db = -8.0
	add_child(_pistol_player)
	_m4_player = _shot_audio(_make_wave(0.35, 5), -6.0, 6)
	_m4_sil_player = _shot_audio(_make_wave(0.18, 6), -10.0, 6)
	_usp_player = _shot_audio(_make_wave(0.32, 7), -7.0, 4)
	_usp_sil_player = _shot_audio(_make_wave(0.16, 8), -11.0, 4)
	_swish_player = AudioStreamPlayer.new()
	_swish_player.stream = _make_wave(0.25, 2)
	_swish_player.volume_db = -12.0
	add_child(_swish_player)
	_thud_player = AudioStreamPlayer.new()
	_thud_player.stream = _make_wave(0.15, 4)
	_thud_player.volume_db = -6.0
	add_child(_thud_player)


func _shot_audio(w: AudioStreamWAV, db: float, poly: int) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = w
	p.volume_db = db
	p.max_polyphony = poly
	add_child(p)
	return p
