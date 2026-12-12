extends Node3D
## Bygger banan, ljuset, spelaren och måltavlorna i kod.
## Mått: 1 enhet (u) i 1.6 = 0,0254 m. Lådorna är märkta med sin höjd i u.

const U := 0.0254
const QUALITY_NAMES := ["låg", "medel", "hög"]

var player
var hud
var env: Environment
var sun: DirectionalLight3D
var lamp: OmniLight3D
var targets: Array = []
var wood_target: Node3D
var wall_target: Node3D
var aim_targets: Array = []
var ground_guns: Array = []       # vapen på marken: {node, clip, reserve}
var map_gun_spots: Array = []     # [plats, vridning] för banans vapen
var on_aim := true
var menu
var pause
var chat                          # chatten och händelser som att någon gick med
var profile

const AIM := Vector3(0, 0, 100)    # aim-banans mitt
# Låga lådor vid kanten på bakre avsatsen, [x, bredd] på lag 1:s sida. Man
# startar bakom en av dem, se aim_spawns().
const AIM_LEDGE_H := 96.0          # bakre avsatsens höjd i u
const AIM_LEDGE_CRATES := [[-8.6, 1.2], [-6.2, 1.0], [-2.0, 1.4], [2.4, 1.0], [6.2, 1.2]]
const TEST_SPAWN := Vector3(-9, 0.02, 6)
var quality := 1
var _quality_manual := false
var _fps_time := 0.0
var _fps_frames := 0
var _warmup := 2.0
var _grid: Shader = preload("res://grid.gdshader")
var _warehouse: Shader = preload("res://warehouse.gdshader")
var net                            # nätverket (net.gd), finns både på servern och hos klienterna
var remotes := {}                  # andra spelare: id -> remote_player.gd
var _deaths := {}                  # antal dödsfall per spelare, för döda kroppar
var _server := false
var _want_join := false          # SPELA ONLINE väntar på svar från workern
var _bot := false                  # testverktyg: --bot springer i cirkel
var _gunner := false               # testverktyg: --gunner ställer sig nära en annan spelare och skjuter
var _gun_t := 0.0


func _ready() -> void:
	net = preload("res://net.gd").new()
	net.name = "Net"
	add_child(net)
	var uargs := OS.get_cmdline_user_args()
	if "--server" in uargs:
		_start_server(uargs)
		return
	_update_ui_scale()
	get_tree().root.size_changed.connect(_update_ui_scale)
	_build_environment()
	# Spelarna har bara Aim. Testrummet och testhallen byggs bara för
	# självtestet (--selftest, --shot), som mäter rörelse och skott där.
	var dev := "--selftest" in uargs or "--shot" in uargs
	if dev:
		_build_level()

	player = preload("res://player.gd").new()
	player.name = "Player"
	add_child(player)

	if dev:
		_spawn_target(Vector3(8, 0, 6.5), 200.0)
		_spawn_target(Vector3(3.5, 0, 3.5), 120.0, Vector3(0, 0, 3))
		_spawn_target(Vector3(9, 0, -6.5), 180.0)
		_spawn_target(Vector3(8.5, 2.7, -7), 180.0)
		_spawn_target(Vector3(-9.5, 0, -3), 90.0)
		# testhallen: tavlor bakom träskivan och betongväggen
		wood_target = _spawn_target(Vector3(-21, 0, 0), 90.0)
		wall_target = _spawn_target(Vector3(-21, 0, 4), 90.0)
	_build_aim_map()
	_bake_static()
	player.weapon.dropped.connect(_on_gun_dropped)
	_go_to_map(true)

	hud = preload("res://hud.gd").new()
	add_child(hud)
	hud.setup(player, self)

	# mobil och platta: lägsta grafiknivån och lägre 3D-upplösning (se _apply_quality)
	_mobile = preload("res://touch.gd").is_touch_device()
	if _mobile:
		quality = 0
	_apply_quality()

	menu = preload("res://menu.gd").new()
	add_child(menu)
	chat = preload("res://chat.gd").new()
	add_child(chat)
	chat.sent.connect(func(t: String) -> void: net.send_chat(t))
	chat.closed.connect(func() -> void:
		if not menu.visible and not pause.visible:
			player.input_enabled = true)
	net.chat.connect(func(_id: int, pname: String, team: int, text: String) -> void: chat.add_chat(pname, team, text))
	net.notice.connect(func(text: String) -> void: chat.add_notice(text))
	pause = preload("res://pause.gd").new()
	add_child(pause)
	pause.resume_pressed.connect(_resume)
	pause.main_menu_pressed.connect(func() -> void: pause.hide(); _open_menu())
	pause.sensitivity_changed.connect(_set_sensitivity)
	profile = preload("res://profile.gd").new()
	add_child(profile)
	profile.changed.connect(_on_profile_changed)
	profile.closed.connect(_on_profile_closed)
	touch = preload("res://touch.gd").new()
	touch.player = player
	add_child(touch)
	touch.pause_pressed.connect(_open_pause)
	player.touch = touch
	menu.profile_pressed.connect(_open_profile)
	menu.join_pressed.connect(_play_online)
	net.server_found.connect(_on_server_found)
	net.server_missing.connect(_on_server_missing)
	net.connected.connect(_on_net_connected)
	net.connect_failed.connect(_on_net_failed)
	net.disconnected.connect(_on_net_lost)
	net.player_joined.connect(_on_remote_joined)
	net.player_left.connect(_on_remote_left)
	net.player_state.connect(_on_remote_state)
	net.score_changed.connect(_on_score_changed)
	net.team_changed.connect(_on_team_changed)
	net.hurt.connect(_on_hurt)
	player.fell.connect(func(dmg: float) -> void:
		net.send_fall(dmg))
	player.respawned.connect(func() -> void:
		net.send_spawned())
	net.remote_shot.connect(func(id: int, kind: int) -> void:
		if remotes.has(id):
			remotes[id].shoot(kind))
	player.died.connect(func(attacker: int, head: bool) -> void:
		_drop_on_death()
		net.send_death(attacker, head))
	net.gun_added.connect(_on_net_gun_added)
	net.gun_moved.connect(_on_net_gun_moved)
	net.gun_removed.connect(_on_net_gun_removed)
	net.gun_given.connect(_on_net_gun_given)
	player.weapon.fired.connect(func(kind: int) -> void:
		net.send_shot(kind))
	_load_settings()

	var args := OS.get_cmdline_user_args()
	if "--selftest" in args or "--shot" in args:
		menu.hide()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var st = load("res://selftest.gd").new()
		st.main = self
		st.shot_only = "--shot" in args
		add_child(st)
	elif "--menushot" in args:
		_open_menu()
		_menu_shot.call_deferred()
	else:
		_open_menu()
		# testverktyg: --join=adress (och --bot) ansluter direkt, på webben ?join=adress
		var auto_join := ""
		for a in args:
			if a.begins_with("--join="):
				auto_join = a.substr(7)
		_bot = "--bot" in args
		_gunner = "--gunner" in args
		if "--tab" in args:          # testverktyg: bild av poängtavlan efter 12 s
			hud.force_scoreboard = true
			get_tree().create_timer(12.0).timeout.connect(func() -> void:
				var out := OS.get_user_data_dir()
				for a in args:
					if a.begins_with("--out="):
						out = a.substr(6)
				get_viewport().get_texture().get_image().save_png(out + "/tab.png"))
		for a in args:                 # testverktyg: --switch=sekunder byter lag då
			if a.begins_with("--switch="):
				get_tree().create_timer(float(a.substr(9))).timeout.connect(net.change_team)
		for a in args:                 # testverktyg: --snap=sekunder sparar en bild då
			if a.begins_with("--snap="):
				for s in a.substr(7).split(","):
					get_tree().create_timer(float(s)).timeout.connect(func() -> void:
						var out := OS.get_user_data_dir()
						for b in args:
							if b.begins_with("--out="):
								out = b.substr(6)
						get_viewport().get_texture().get_image().save_png(out + "/snap_%s.png" % s))
		if OS.has_feature("web"):
			var q :=str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('join') || ''", true))
			if q != "" and q != "null":
				auto_join = q
		if OS.has_feature("web"):
			await _warm_shaders()
		elif auto_join == "":      # på webben får man alltid senaste versionen
			var upd = preload("res://update.gd").new()
			upd.menu = menu
			add_child(upd)
		if auto_join != "":
			_join(auto_join)


## Webbläsaren (Chrome på Windows) behöver flera sekunder för att bygga
## shadern för varje nytt material första gången det syns, och spelet står
## still under tiden. Därför ritas alla material en gång, pyttesmå bakom
## startskärmen, innan man kan trycka START. Webbläsaren sparar resultatet,
## så nästa gång går det fort.
func _warm_shaders() -> void:
	menu.set_loading(true)
	# Visa startskärmen först. Godots laddningsbild ligger annars kvar ovanpå
	# tills förvärmningen är klar, så den tas bort här direkt.
	JavaScriptBridge.eval("var s = document.getElementById('status'); if (s) s.remove();", true)
	# låt webbläsaren hinna rita menyn innan det börjar hacka
	await get_tree().create_timer(0.5).timeout
	var mats := {}
	_collect_materials(self, mats)
	var w = player.weapon
	mats[w._shell_mat] = true
	mats[w._hole_mat] = true
	if _spray == null:
		_build_spray()
		_spray.visible = false
	mats[_spray_mat] = true
	# vapenmodellernas material (alla vapen finns inte ute när förvärmningen körs)
	for m in preload("res://weapon_models.gd").all_materials():
		mats[m] = true
	# Ett material per bildruta, så att sidan hinner uppdateras mellan varje.
	# Kameran ser bara ett eget lager under tiden; annars ritas hela banan
	# och alla dess material byggs i en och samma bildruta.
	const WARM_LAYER := 1 << 19
	var cam: Camera3D = player.camera
	var old_mask := cam.cull_mask
	cam.cull_mask = WARM_LAYER
	# solen måste synas för kameran, annars byggs varianter utan sol
	sun.layers |= WARM_LAYER
	get_viewport().disable_3d = false
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.01
	for m in mats:
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = m
		mi.layers = WARM_LAYER
		add_child(mi)
		for i in 2:
			mi.global_transform = Transform3D(Basis(), cam.global_position - cam.global_basis.z * 0.5)
			await get_tree().process_frame
		mi.queue_free()
	# texter: skadesiffran som flyger upp vid träff, lådornas etiketter och
	# namnen över andra spelare online
	for kind in ["popup", "låda", "namn"]:
		var popup: bool = kind == "popup"
		var l := Label3D.new()
		l.text = "26u"
		l.font_size = 48 if popup else 64
		l.outline_size = 10 if popup else 8
		if popup:
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.fixed_size = true
			l.pixel_size = 0.0008
		elif kind == "namn":
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.pixel_size = 0.004
		else:
			l.pixel_size = 0.004
		l.layers = WARM_LAYER
		add_child(l)
		for i in 2:
			l.global_transform = Transform3D(cam.global_basis, cam.global_position - cam.global_basis.z * 0.5)
			await get_tree().process_frame
		l.queue_free()
	# andra spelares figur: den animerade kroppen har en egen shader
	var fig = preload("res://soldier.gd").new()
	fig.hitboxes = false
	add_child(fig)
	fig.set_layers(WARM_LAYER)
	fig.global_transform = Transform3D(Basis(Vector3.UP, PI), cam.global_position - cam.global_basis.z * 3.0 - Vector3(0, 1.0, 0))
	for i in 3:
		await get_tree().process_frame
	fig.queue_free()
	cam.cull_mask = old_mask
	sun.layers &= ~WARM_LAYER
	get_viewport().disable_3d = menu.visible
	menu.set_loading(false)


func _collect_materials(n: Node, out: Dictionary) -> void:
	if n is GeometryInstance3D and n.material_override:
		out[n.material_override] = true
	if n is MeshInstance3D and n.mesh:
		for i in n.mesh.get_surface_count():
			var m: Material = n.mesh.surface_get_material(i)
			if m:
				out[m] = true
	for c in n.get_children():
		_collect_materials(c, out)


func _open_menu(lookup := true) -> void:
	if chat.is_open():
		chat.close()
	if net.online():
		net.leave()
		_clear_remotes()
		menu.set_status("")
	menu.open()
	if lookup:
		_want_join = false
		net.find_server()             # visa om servern är igång
	# startskärmen täcker hela bilden, så 3D-världen behöver inte ritas
	get_viewport().disable_3d = true
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Gränssnittet räknas i samma enheter som CSS-pixlar. På webben skalas det med webbläsarens
## devicePixelRatio, som följer zoomen och mobilens pixeltäthet, och i exe:n med Windows skalning.
## Då blir startskärmen lika stor som podfish.app i samma webbläsare. 3D-bilden påverkas inte.
## Testverktyg: --ui-scale=3 gör som en skärm med tre pixlar per CSS-pixel.
func _update_ui_scale() -> void:
	var s := 0.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ui-scale="):
			s = float(a.substr(11))
	if s <= 0.0:
		if OS.get_name() == "Windows":
			s = DisplayServer.screen_get_dpi() / 96.0
		else:
			s = DisplayServer.screen_get_scale()
	s = clampf(s, 0.5, 4.0)
	if not is_equal_approx(get_tree().root.content_scale_factor, s):
		get_tree().root.content_scale_factor = s


func _menu_shot() -> void:
	# Utvecklarverktyg: spara en bild av startskärmen (--menushot --out=mapp).
	var out := OS.get_user_data_dir()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	await get_tree().create_timer(2.5).timeout   # svaret om servern hinner komma
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/menu.png")
	get_tree().quit()


func quality_name() -> String:
	return QUALITY_NAMES[quality]


func _go_to_map(aim: bool) -> void:
	on_aim = aim
	if aim:
		player.pick_spawn = _pick_spawn    # ny plats varje gång man börjar om
		_pick_spawn()
	else:
		player.pick_spawn = Callable()
		player.spawn_pos = TEST_SPAWN
		player.spawn_yaw = -60.0
	player.global_position = player.spawn_pos
	player.yaw = player.spawn_yaw
	player.pitch = 0.0
	player.reset_state()
	# Ny start: vapnen ligger på sina platser igen och man har lagets vapen.
	# Online skickar servern vapnen på marken; geväret plockas upp där.
	var team: int = net.my_team if net.online() else 1
	if net.online():
		_clear_ground_guns()
	else:
		_reset_map_guns(team)
	player.weapon.reset_loadout(team, not net.online())


func _clear_ground_guns() -> void:
	for g: Dictionary in ground_guns:
		g.node.queue_free()
	ground_guns.clear()


## Utan server (testbanan, självtestet): banans vapen läggs ut på nytt och
## det som kastats tas bort. T ser AK, CT M4A1.
func _reset_map_guns(team: int) -> void:
	_clear_ground_guns()
	var kind: int = player.weapon.M4 if team == 2 else player.weapon.AK
	for s: Array in map_gun_spots:
		_spawn_map_gun(s[0], s[1], kind)


func _physics_process(dt: float) -> void:
	if _server:
		return
	# död: inga lägen skickas, så att figuren hos de andra är borta tills
	# man börjat om
	if net.online() and not menu.visible and not player.dead:
		net.send_state(dt, player.global_position, player.yaw, player.pitch, player.ducked, player.weapon.slot)
	if _bot:
		player.cmd_forward = 1.0
		player.yaw += 1.2
	if _gunner and net.online() and not remotes.is_empty():
		var r: Node3D = remotes.values()[0]
		if r.visible:
			if _gun_t == 0.0:
				player.global_position = r.global_position + Vector3(0, 0.05, 4.0)
				player.velocity = Vector3.ZERO
			_gun_t += dt
			var d: Vector3 = r.global_position + Vector3(0, 1.3, 0) - player.eye_position()
			player.yaw = rad_to_deg(atan2(-d.x, -d.z))
			player.pitch = rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length()))
			player.bot_fire = fmod(_gun_t, 0.6) < 0.05 and _gun_t > 1.0
	# Gå över ett vapen som ligger still för att plocka upp det. Som i CS går
	# det bara när man inte redan har ett sådant (gevär eller pistol), och ett
	# kastat vapen måste ha landat.
	if net.online():
		_report_landed_guns()
	var w = player.weapon
	if w.drop_left > 0.0 or player.dead:
		return
	for g: Dictionary in ground_guns:
		var n: Node3D = g.node
		if w.has_slot_for(g.kind) or w._time < g.get("ready_at", 0.0) \
				or (n is RigidBody3D and n.linear_velocity.length() > 0.3):
			continue
		var d: Vector3 = player.global_position - n.global_position
		if Vector2(d.x, d.z).length() < 0.9 and absf(d.y) < 1.1:
			if g.has("id"):
				# online: fråga servern, den som hinner först får vapnet
				if _time_now() > _take_asked_at + 0.5:
					_take_asked_at = _time_now()
					net.take_gun(g.id)
				return
			ground_guns.erase(g)
			n.queue_free()
			w.give(g.kind, g.clip, g.reserve)
			return


func _on_gun_dropped(xform: Transform3D, vel: Vector3, clip: int, reserve: int, kind: int) -> void:
	if net.online():
		# servern lägger ut det hos alla, oss själva också
		net.drop_gun(kind, clip, reserve, xform.origin, xform.basis.get_rotation_quaternion(), vel)
		return
	var rb := _thrown_body(kind, xform, vel)
	# kan plockas upp först när det har landat, och tidigast efter 0,6 s
	ground_guns.append({"node": rb, "clip": clip, "reserve": reserve, "kind": kind,
		"ready_at": player.weapon._time + 0.6})
	# högst 12 kastade vapen ligger kvar
	var thrown := ground_guns.filter(func(g: Dictionary) -> bool: return g.node is RigidBody3D)
	if thrown.size() > 12:
		thrown[0].node.queue_free()
		ground_guns.erase(thrown[0])


## Ett vapen i luften: faller och studsar. Modellen ligger längs x inuti,
## så kroppens -z är pipans riktning.
func _thrown_body(kind: int, xform: Transform3D, vel: Vector3) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.collision_layer = 2        # som hylsorna: varken spelaren eller kulor krockar
	rb.collision_mask = 1
	rb.mass = 3.5
	rb.continuous_cd = true
	rb.angular_damp = 1.5
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.15
	rb.physics_material_override = pm
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var rifle: bool = player.weapon.is_rifle(kind)
	box.size = Vector3(0.82, 0.07, 0.09) if rifle else Vector3(0.2, 0.04, 0.05)
	shape.shape = box
	shape.position = Vector3(0, 0, 0)
	shape.rotation.y = deg_to_rad(90)   # geväret ligger längs x; pipan framåt (-z)
	rb.add_child(shape)
	var vis := _ground_model(kind)
	vis.rotation.y = deg_to_rad(90)
	rb.add_child(vis)
	add_child(rb)
	rb.global_transform = xform
	rb.linear_velocity = vel
	rb.angular_velocity = Vector3.UP * randf_range(-1.0, 1.0)
	return rb


# --- vapen på marken online (servern håller listan, se net.gd) ---
var _take_asked_at := -10.0


func _on_net_gun_added(id: int, kind: int, pos: Vector3, rot: Quaternion, vel: Vector3, thrower: int) -> void:
	var xform := Transform3D(Basis(rot), pos)
	var g := {"id": id, "kind": kind, "mine": thrower == net.my_id() and thrower != 0}
	if vel == Vector3.ZERO and thrower == 0:
		# ligger redan still: ingen fysik
		var root := Node3D.new()
		var vis := _ground_model(kind)
		vis.rotation.y = deg_to_rad(90)
		root.add_child(vis)
		add_child(root)
		root.global_transform = xform
		g.node = root
	else:
		g.node = _thrown_body(kind, xform, vel)
		g.ready_at = player.weapon._time + 0.6
		g.thrown_at = _time_now()
	ground_guns.append(g)


func _on_net_gun_moved(id: int, pos: Vector3, rot: Quaternion) -> void:
	for g: Dictionary in ground_guns:
		if g.get("id", -1) == id:
			var n: Node3D = g.node
			if n is RigidBody3D:
				n.freeze = true
			n.global_transform = Transform3D(Basis(rot), pos)
			return


func _on_net_gun_removed(id: int) -> void:
	for g: Dictionary in ground_guns:
		if g.get("id", -1) == id:
			g.node.queue_free()
			ground_guns.erase(g)
			return


func _on_net_gun_given(kind: int, clip: int, reserve: int) -> void:
	var w = player.weapon
	if player.dead or w.has_slot_for(kind):
		# hann ta något annat under tiden: lägg tillbaka det vid fötterna
		var at: Vector3 = player.global_position + Vector3(0, 0.3, 0)
		net.drop_gun(kind, clip, reserve, at, Quaternion.IDENTITY, Vector3.ZERO)
		return
	w.give(kind, clip, reserve)


## Vårt kastade vapen har landat: berätta var, så att alla ser det på samma
## ställe (allas fysik blir inte exakt likadan).
func _report_landed_guns() -> void:
	for g: Dictionary in ground_guns:
		if not g.get("mine", false) or g.get("landed", false):
			continue
		var n: Node3D = g.node
		if n is RigidBody3D and (n.sleeping or (_time_now() - g.get("thrown_at", 0.0) > 1.0 \
				and n.linear_velocity.length() < 0.05)):
			g.landed = true
			net.gun_landed(g.id, n.global_position, n.global_basis.get_rotation_quaternion())


## Vi dog online: geväret (annars pistolen) faller till marken, som i CS.
func _drop_on_death() -> void:
	if not net.online():
		return
	var best: Dictionary = player.weapon.take_best()
	if best.is_empty():
		return
	var fwd: Vector3 = Vector3(-sin(deg_to_rad(player.yaw)), 0, -cos(deg_to_rad(player.yaw)))
	var at: Vector3 = player.global_position + Vector3(0, 0.6, 0) + fwd * 0.3
	net.drop_gun(best.kind, best.clip, best.reserve, at,
		Basis.looking_at(fwd).get_rotation_quaternion(), fwd * 1.5 + Vector3(0, 1.0, 0))


func _unhandled_input(event: InputEvent) -> void:
	if _server:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				# på webben släpper Esc alltid musen, så där stänger man menyn med FORTSÄTT
				if pause.visible and not OS.has_feature("web"):
					_resume()
				elif not menu.visible:
					_open_pause()
			KEY_Y:                   # chatta med alla
				if not menu.visible and player.input_enabled and net.online():
					player.input_enabled = false
					chat.open()
					get_viewport().set_input_as_handled()
			KEY_T:
				if not menu.visible and player.input_enabled:
					spray()
			KEY_M:                   # byt lag
				if not menu.visible and net.online() and _time_now() > _team_switch_at:
					_team_switch_at = _time_now() + 2.0
					net.change_team()
			KEY_F3:
				quality = (quality + 1) % 3
				_quality_manual = true
				_apply_quality()
			KEY_F11:
				var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not menu.visible and not pause.visible \
			and not touch_active():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(dt: float) -> void:
	if _server:
		return
	_web_pointer_lock()
	_update_touch()
	# Om datorn inte orkar hålla flytet sänks grafiknivån automatiskt ett steg.
	# På webben byter vi aldrig nivå av oss själva: bytet bygger om shaders
	# och buffertar, vilket fryser spelet en lång stund i webbläsaren.
	if _quality_manual or quality == 0 or OS.has_feature("web"):
		return
	if menu.visible or pause.visible:
		# mät bara när man spelar
		_warmup = 2.0
		return
	if _warmup > 0.0:
		_warmup -= dt
		return
	_fps_time += dt
	_fps_frames += 1
	if _fps_time >= 3.0:
		var fps := _fps_frames / _fps_time
		_fps_time = 0.0
		_fps_frames = 0
		if fps < 55.0:
			quality -= 1
			_warmup = 2.0
			_apply_quality()


func _apply_quality() -> void:
	var vp := get_viewport()
	var high := quality == 2
	var low := quality == 0
	vp.msaa_3d = Viewport.MSAA_4X if high else (Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X)
	vp.scaling_3d_scale = 0.75 if low else 1.0
	env.ssao_enabled = not low
	env.glow_enabled = not low
	env.ssil_enabled = high
	env.sdfgi_enabled = high
	env.volumetric_fog_enabled = high
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if low else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.light_angular_distance = 0.0 if low else 0.8
	lamp.shadow_enabled = not low
	if OS.has_feature("web"):
		# webbens renderare (WebGL 2) har inte de här effekterna
		env.sdfgi_enabled = false
		env.ssil_enabled = false
		env.ssao_enabled = false
		env.volumetric_fog_enabled = false
		# Solens skuggor halverar bildfrekvensen i WebGL oavsett upplösning,
		# så i webbläsaren finns de bara på nivå HÖG (F3). Då räcker ett
		# skuggsteg (banan är liten), och lampan får inga skuggor alls.
		sun.shadow_enabled = high
		# lägre 3D-upplösning kräver en extra bildbuffert och uppskalning,
		# vilket i WebGL kostar mer än det sparar
		vp.scaling_3d_scale = 1.0
		if _mobile:
			# ... utom på mobilen: där är det två till tre pixlar per CSS-pixel och en liten
			# grafikprocessor. 3D-bilden ritas i ungefär CSS-upplösning och skalas upp, medan
			# menyerna och HUD:en ritas skarpt ändå.
			vp.scaling_3d_scale = clampf(1.25 / get_tree().root.content_scale_factor, 0.35, 1.0)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 40.0
		lamp.shadow_enabled = false
		# Punktljus (OmniLight) kräver egna shadervarianter som tar runt fem
		# sekunder per material att länka i Chrome på Windows, och spelet står
		# still under tiden. Därför finns inga punktljus alls på webben.
		lamp.visible = false


func _build_environment() -> void:
	env = Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.42, 0.75)
	sky_mat.sky_horizon_color = Color(0.72, 0.78, 0.84)
	sky_mat.ground_bottom_color = Color(0.2, 0.18, 0.16)
	sky_mat.ground_horizon_color = Color(0.72, 0.78, 0.84)
	sky_mat.sun_angle_max = 25.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.62, 0.6, 0.58)
	env.ambient_light_sky_contribution = 0.35
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_density = 0.0035
	env.fog_light_color = Color(0.75, 0.8, 0.86)
	env.fog_sun_scatter = 0.25
	env.volumetric_fog_density = 0.012
	env.sdfgi_use_occlusion = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -140.0, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_bias = 0.04
	add_child(sun)

	# varm lampa under plattformen
	lamp = OmniLight3D.new()
	lamp.position = Vector3(8.6, 2.05, -6.6)
	lamp.light_color = Color(1.0, 0.72, 0.42)
	lamp.light_energy = 2.2
	lamp.omni_range = 8.0
	lamp.shadow_enabled = true
	add_child(lamp)


func _mat(base: Color, cell := 1.0, rough := 0.85, metal := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _grid
	m.set_shader_parameter("base_color", base)
	m.set_shader_parameter("line_color", base.darkened(0.45))
	m.set_shader_parameter("cell", cell)
	m.set_shader_parameter("roughness_v", rough)
	m.set_shader_parameter("metallic_v", metal)
	return m


## Material för lagerlokalen (Aim), se warehouse.gdshader.
## kind: 0 vägg, 1 golv, 2 trägolv, 3 trälåda, 4 container.
func _wh_mat(kind: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _warehouse
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("center_z", AIM.z)
	return m


## radius: rundade kanter i meter (bara lagerlokalens material).
## variant: lådans utseende, t.ex. mörk trälåda eller grön container.
func _box(center: Vector3, size: Vector3, mat: Material, rot_z_deg := 0.0, surface := "", rot_y_deg := 0.0,
		radius := 0.0, variant := 0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	body.rotation.z = deg_to_rad(rot_z_deg)
	body.rotation.y = deg_to_rad(rot_y_deg)
	if surface != "":
		body.set_meta("material", surface)   # för genomslag: wood, metal, concrete ...
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape.margin = 0.0
	cs.shape = shape
	body.add_child(cs)
	if _baked:
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		mi.mesh = mesh
		mi.material_override = mat
		body.add_child(mi)
	else:
		# ritas ihop med alla andra block med samma material, se _bake_static()
		if not _static_batches.has(mat):
			_static_batches[mat] = []
		_static_batches[mat].append([body.transform, size, radius, variant])
	add_child(body)
	return body


# Banan byggs av ett hundratal block. Var och ett som egen mesh blir ett
# ritanrop per block och skuggsteg, vilket i webbläsaren kostar mest av allt.
# Blocken står still, så de slås ihop till en mesh per material. Rutmönstret
# räknas i världskoordinater och ser därför likadant ut.
var _static_batches := {}
var _baked := false


func _bake_static() -> void:
	for mat in _static_batches:
		var st := SurfaceTool.new()
		var wh: bool = mat is ShaderMaterial and mat.shader == _warehouse
		if wh:
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for e in _static_batches[mat]:
			if wh:
				_append_box(st, e[0], e[1], e[2], e[3])
			else:
				var bm := BoxMesh.new()
				bm.size = e[1]
				st.append_from(bm, 0, e[0])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = mat
		add_child(mi)
	_static_batches.clear()
	_baked = true


## Lägger till ett block med rundade kanter. Varje sida är ett rutnät som är
## tätt närmast kanterna, och punkterna där skjuts in till en kvartscirkel med
## radien r. UV får sidans koordinater i meter (0..bredd, 0..höjd, där höjden
## går uppåt på sidorna) och UV2 sidans storlek plus variant * 100, så att
## lådmönstret i warehouse.gdshader vet var kanterna är.
func _append_box(st: SurfaceTool, xf: Transform3D, size: Vector3, r: float, variant: int) -> void:
	var h := size * 0.5
	r = minf(r, minf(h.x, minf(h.y, h.z)) * 0.5)
	var seg := 3 if r > 0.0 else 0
	var inner := h - Vector3(r, r, r)
	for a in 3:
		# sidans två andra axlar: (u, v), v uppåt på stående sidor
		var ax_u: int = 2 if a == 0 else 0
		var ax_v: int = 2 if a == 1 else 1
		for s: float in [-1.0, 1.0]:
			var tu := _bands(h[ax_u], r, seg)
			var tv := _bands(h[ax_v], r, seg)
			var uv2 := Vector2(size[ax_u] + variant * 100.0, size[ax_v])
			var grid := []
			for i in tu.size():
				var row := []
				for j in tv.size():
					var p := Vector3()
					p[a] = s * h[a]
					p[ax_u] = tu[i]
					p[ax_v] = tv[j]
					var n := Vector3()
					n[a] = s
					var q := p
					if r > 0.0:
						q = p.clamp(-inner, inner)
						n = (p - q).normalized()
						q += n * r
					row.append([xf * q, (xf.basis * n).normalized(), Vector2(tu[i] + h[ax_u], tv[j] + h[ax_v])])
				grid.append(row)
			for i in tu.size() - 1:
				for j in tv.size() - 1:
					_box_tri(st, grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], uv2)
					_box_tri(st, grid[i][j], grid[i + 1][j + 1], grid[i][j + 1], uv2)


func _bands(half: float, r: float, seg: int) -> Array:
	if seg == 0:
		return [-half, half]
	var t := []
	for k in seg + 1:
		t.append(-half + r * k / seg)
	for k in seg + 1:
		t.append(half - r + r * k / seg)
	return t


func _box_tri(st: SurfaceTool, v0: Array, v1: Array, v2: Array, uv2: Vector2) -> void:
	var n: Vector3 = v0[1] + v1[1] + v2[1]
	var order := [v0, v1, v2]
	# framsidan ska vara medurs sedd utifrån
	if (v1[0] - v0[0]).cross(v2[0] - v0[0]).dot(n) > 0.0:
		order = [v0, v2, v1]
	for v in order:
		st.set_normal(v[1])
		st.set_uv(v[2])
		st.set_uv2(uv2)
		st.add_vertex(v[0])


func _crate(pos_xz: Vector2, units: float, mat: Material) -> void:
	var h := units * U
	var b := _box(Vector3(pos_xz.x, h * 0.5, pos_xz.y), Vector3(h, h, h) if units >= 40.0 else Vector3(1.0, h, 1.0), mat, 0.0, "wood")
	var half_depth: float = (h if units >= 40.0 else 1.0) * 0.5
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = "%du" % int(units)
		l.font_size = 64
		l.pixel_size = 0.004
		l.modulate = Color(1, 1, 1, 0.85)
		l.outline_size = 8
		l.position = Vector3(0, 0, side * (half_depth + 0.006))
		l.rotation.y = 0.0 if side > 0.0 else PI
		b.add_child(l)


func _build_level() -> void:
	var floor_m := _mat(Color(0.47, 0.46, 0.44), 1.0, 0.9)
	var wall_m := _mat(Color(0.74, 0.61, 0.43), 2.0, 0.92)
	var concrete := _mat(Color(0.5, 0.52, 0.55), 1.0, 0.8)
	var crate_m := _mat(Color(0.6, 0.39, 0.17), 0.4064, 0.7)
	var accent := _mat(Color(0.8, 0.36, 0.1), 0.5, 0.6)
	var metal := _mat(Color(0.36, 0.4, 0.44), 0.5, 0.35, 0.7)

	# golv 24 x 18 m och ytterväggar
	_box(Vector3(0, -0.5, 0), Vector3(26, 1, 20), floor_m)
	_box(Vector3(0, 3, -9.5), Vector3(26, 6, 1), wall_m)
	_box(Vector3(0, 3, 9.5), Vector3(26, 6, 1), wall_m)
	_box(Vector3(12.5, 3, 0), Vector3(1, 6, 20), wall_m)
	# västra väggen har en dörr (z 0..2) till testhallen
	_box(Vector3(-12.5, 3, -5), Vector3(1, 6, 10), wall_m)
	_box(Vector3(-12.5, 3, 6), Vector3(1, 6, 8), wall_m)
	_box(Vector3(-12.5, 4.1, 1), Vector3(1, 3.8, 2), wall_m)

	# plattform i nordöstra hörnet, 2,7 m upp, med utrymme under
	_box(Vector3(9, 2.55, -6.5), Vector3(6, 0.3, 5), concrete)
	_box(Vector3(6.2, 1.2, -4.2), Vector3(0.4, 2.4, 0.4), concrete)
	_box(Vector3(6.2, 1.2, -6.8), Vector3(0.4, 2.4, 0.4), concrete)

	# ramp upp till plattformen (24 graders lutning)
	var ang := rad_to_deg(atan2(2.7, 6.0))
	var n := Vector2(-sin(deg_to_rad(ang)), cos(deg_to_rad(ang)))
	_box(Vector3(3.0 - n.x * 0.15, 1.35 - n.y * 0.15, -8.0), Vector3(sqrt(36.0 + 7.29), 0.3, 2.0), metal, ang)

	# trappa upp till plattformen: 9 steg om 0,3 m (ca 12 u)
	for k in range(1, 10):
		var top := 0.3 * k
		_box(Vector3(10.5, top * 0.5, -0.6 - 0.4 * k), Vector3(2.0, top, 0.4), concrete)

	# låg mur att ta skydd bakom
	_box(Vector3(0, 0.5, 2), Vector3(4, 1.0, 0.4), accent)

	# lådor: 32u och 44u går att hoppa upp på, 56u kräver duck-jump, 64u går inte
	_crate(Vector2(-4.5, -1.5), 32.0, crate_m)
	_crate(Vector2(-2.6, -1.5), 44.0, crate_m)
	_crate(Vector2(-0.6, -1.5), 56.0, crate_m)
	_crate(Vector2(1.6, -1.5), 64.0, crate_m)
	_crate(Vector2(6.5, 5.0), 64.0, crate_m)
	_crate(Vector2(5.2, 6.2), 32.0, crate_m)

	# ducktunnel: 1,0 m fri höjd (39 u), man måste ducka
	_box(Vector3(-6.8, 0.5, -6), Vector3(0.4, 1.0, 2.5), metal)
	_box(Vector3(-5.2, 0.5, -6), Vector3(0.4, 1.0, 2.5), metal)
	_box(Vector3(-6.0, 1.2, -6), Vector3(2.0, 0.4, 2.5), metal)

	_build_test_hall(floor_m, wall_m, concrete, metal, crate_m)


func _build_test_hall(floor_m: Material, wall_m: Material, concrete: Material, metal: Material, wood: Material) -> void:
	# Testhallen väster om rummet: x -37..-13, z -9..9.
	_box(Vector3(-25, -0.5, 0), Vector3(24, 1, 20), floor_m)
	_box(Vector3(-25, 3, -9.5), Vector3(24, 6, 1), wall_m, 0.0, "concrete")
	_box(Vector3(-25, 3, 9.5), Vector3(24, 6, 1), wall_m, 0.0, "concrete")
	_box(Vector3(-37.5, 3, 0), Vector3(1, 6, 20), wall_m, 0.0, "concrete")

	# surframp: 55 grader, för brant att stå på, man glider längs den
	_box(Vector3(-34, 1.6, 0), Vector3(4.0, 0.4, 16.0), metal, -55.0, "metal")

	# torn med stege på sydsidan, 4 m högt
	_box(Vector3(-26.5, 2.0, -7.5), Vector3(3, 4, 3), concrete, 0.0, "concrete")
	_ladder(Vector3(-26.5, 2.15, -5.875), Vector3(1.0, 4.3, 0.25), Vector3(0, 0, 1), metal)

	# spetsigt hörn (30 grader) med spetsen mot norr, för att testa att man inte fastnar
	var apex := Vector3(-22, 1.0, 8.0)
	for s: float in [1.0, -1.0]:
		var a: float = deg_to_rad(15.0) * s
		var dir := Vector3(sin(a), 0, -cos(a))
		_box(apex + dir * 1.6, Vector3(0.3, 2.0, 3.2), concrete, 0.0, "concrete", rad_to_deg(-a))

	# skjutbana: tunn träskiva (10 cm) och tjock betongvägg (50 cm) med tavlor bakom
	_box(Vector3(-19, 1.0, 0), Vector3(0.1, 2.0, 2.0), wood, 0.0, "wood")
	_box(Vector3(-19, 1.0, 4), Vector3(0.5, 2.0, 2.0), concrete, 0.0, "concrete")


# ---------------------------------------------------------------------------
# Aim-banan (ritad av David): 24 x 24 m, punktsymmetrisk. Lag 1 startar på
# +z-sidan, lag 2 på -z-sidan. Allt för lag 2 är lag 1 spegelvänt genom mitten.
# ---------------------------------------------------------------------------

func _build_aim_map() -> void:
	var o := AIM
	# Gammal lagerlokal i hamnen, se warehouse.gdshader
	var floor_m := _wh_mat(1)
	var wall_m := _wh_mat(0)
	var step_m := _wh_mat(2)
	var wood := _wh_mat(3)
	var green := _wh_mat(4)

	_box(o + Vector3(0, -0.5, 0), Vector3(26, 1, 26), floor_m)
	for s: float in [1.0, -1.0]:
		_box(o + Vector3(0, 2.5, s * 12.6), Vector3(26, 5, 1), wall_m, 0.0, "concrete")
		_box(o + Vector3(s * 12.6, 2.5, 0), Vector3(1, 5, 26), wall_m, 0.0, "concrete")

	for s: float in [1.0, -1.0]:
		var m := func(x: float, y: float, z: float) -> Vector3: return o + Vector3(x * s, y, z * s)
		# bakre avsatsen (AIM_LEDGE_H) längs hela kortsidan, 2 m bakom lådraden:
		# en betongvägg med trädäck. Man spawnar där uppe.
		var lh := AIM_LEDGE_H * U
		_box(m.call(0, (lh - 4.0 * U) * 0.5, 10.675), Vector3(24.2, lh - 4.0 * U, 2.85), wall_m, 0.0, "concrete")
		_box(m.call(0, lh - 2.0 * U, 10.65), Vector3(24.2, 4.0 * U, 2.9), step_m, 0.0, "wood", 0.0, 0.02)
		# låga lådor (40 u) vid kanten: skydd när man hukar, inte när man står
		for c in AIM_LEDGE_CRATES:
			_aim_crate(m.call(c[0], lh, 9.85), Vector2(c[1], 1.0), 40.0, wood)
		# låg hörnavsats, 32 u, med trappsteg (16 u) mot mitten och mot lådraden
		_box(m.call(10.2, 16.0 * U, 7.0), Vector3(3.8, 32.0 * U, 4.5), step_m, 0.0, "wood", 0.0, 0.02)
		_box(m.call(10.2, 8.0 * U, 4.55), Vector3(3.8, 16.0 * U, 0.4), step_m, 0.0, "wood", 0.0, 0.02)
		_box(m.call(8.1, 8.0 * U, 7.0), Vector3(0.4, 16.0 * U, 4.5), step_m, 0.0, "wood", 0.0, 0.02)
		# två lådor på hörnavsatsen
		_aim_crate(m.call(11.08, 32.0 * U, 8.13), Vector2(1.33, 1.33), 44.0, wood)
		# trappan upp till bakre avsatsen i andra hörnet, bakom lådraden:
		# 16 u per steg (50 cm djupa) så att sista steget når avsatsen vid z 9.25
		var steps := int(AIM_LEDGE_H / 16.0) - 1
		for i in steps:
			var hs := 16.0 * (i + 1)
			var zs := 9.25 - 0.5 * (steps - i)
			_box(m.call(-11.0, hs * 0.5 * U, zs + 0.25), Vector3(2.2, hs * U, 0.5), step_m, 0.0, "wood", 0.0, 0.02)
		_aim_crate(m.call(9.83, 32.0 * U, 6.17), Vector2(1.5, 1.5), 44.0, wood)
		# lådraden: [x, z, bredd, djup, höjd i u, grön dubbelhög?]
		for c in [
			[-8.54, 5.71, 2.1, 2.1, 64.0, true],
			[-6.5, 6.33, 2.0, 1.83, 64.0, false],
			[-5.0, 6.75, 1.0, 1.0, 32.0, false],
			[-1.75, 6.33, 2.0, 1.83, 64.0, false],
			[0.25, 5.71, 2.0, 2.1, 64.0, true],
			[1.75, 6.75, 1.0, 1.0, 32.0, false],
			[4.63, 6.08, 2.08, 2.0, 64.0, false],
			[6.54, 6.38, 1.75, 1.6, 64.0, false],
		]:
			var base: Vector3 = m.call(c[0], 0.0, c[1])
			if c[5]:
				# containrar: ytterstapeln i lagets färg, den mittre grön
				var v := 1 if c[0] > 0.0 else 0
				_aim_crate(base, Vector2(c[2], c[3]), c[4], green, "metal", v)
				_aim_crate(base + Vector3(0, c[4] * U, 0), Vector2(c[2], c[3]) * 0.94, c[4], green, "metal", v)
			else:
				_aim_crate(base, Vector2(c[2], c[3]), c[4], wood)

	map_gun_spots = aim_gun_spots()

	# tavlor på lag 2:s sida att öva på
	aim_targets.append(_spawn_target(o + Vector3(4.0, 0, -4.2), 0.0))
	aim_targets.append(_spawn_target(o + Vector3(-3.2, 0, -7.6), 0.0))
	aim_targets.append(_spawn_target(o + Vector3(-10.2, 32.0 * U, -7.0), 0.0))
	aim_targets.append(_spawn_target(o + Vector3(0, 0, -1.5), 0.0, Vector3(6, 0, 0)))


## Låda eller container. Kanternas rundning blandas mellan lådorna (trä 2-5 cm,
## containrar 5-7 cm) och ungefär var fjärde trälåda blir mörk med järnband.
## Det räknas fram ur platsen, så alla spelare ser samma bana.
func _aim_crate(bottom: Vector3, size: Vector2, units: float, mat: Material, surface := "wood", variant := -1) -> void:
	var h := units * U
	var k := fposmod(sin(bottom.x * 12.9898 + bottom.z * 78.233 + bottom.y * 3.7) * 43758.5453, 1.0)
	var r := 0.05 + 0.02 * k if surface == "metal" else 0.02 + 0.03 * k
	if variant < 0:
		variant = 1 if k > 0.72 else 0
	_box(bottom + Vector3(0, h * 0.5, 0), Vector3(size.x, h, size.y), mat, 0.0, surface, 0.0, r, variant)


## Lagets startplatser: [plats, yaw]. En bakom varje låg låda på bakre
## avsatsen, mellan lådan och väggen. Lag 2 står spegelvänt på andra sidan.
static func aim_spawns(team: int) -> Array:
	var s := -1.0 if team == 2 else 1.0
	var out := []
	for c: Array in AIM_LEDGE_CRATES:
		out.append([AIM + Vector3(c[0] * s, AIM_LEDGE_H * U + 0.03, 11.25 * s), 180.0 if team == 2 else 0.0])
	return out


## Vapnen på marken framför startsidorna: [plats, vridning i grader]. T:s
## sida (+z, där T börjar) får AK, CT:s sida M4A1. Servern använder samma
## lista för att lägga ut vapnen online.
static func aim_gun_spots() -> Array:
	var out := []
	for s: float in [1.0, -1.0]:
		for x: float in [-8.8, -6.2, -3.5, -0.75, 2.0, 4.67, 7.33]:
			out.append([AIM + Vector3(x * s, 0.0, 8.75 * s), 70.0 if s > 0.0 else 250.0])
	return out


func _spawn_map_gun(pos: Vector3, yaw_deg: float, kind: int) -> void:
	var root := _ground_model(kind)
	root.position = pos + Vector3(0, 0.03, 0)
	root.rotation.y = deg_to_rad(yaw_deg)
	add_child(root)
	var d: Dictionary = player.weapon.DEFS[kind]
	ground_guns.append({"node": root, "clip": d.clip, "reserve": d.reserve, "kind": kind})


## Vapnet som det ser ut på marken, längs x-axeln med pipan åt +x.
func _ground_model(kind: int) -> Node3D:
	# Modellen (weapon_models.gd) liggande på sidan.
	var root := Node3D.new()
	var g := preload("res://weapon_models.gd").gun(kind, true)
	g.rotation.x = PI / 2
	var size: Vector3 = g.get_meta("size")
	g.position.y = size.z * 0.5
	root.add_child(g)
	return root


func _ladder(center: Vector3, size: Vector3, normal: Vector3, mat: Material) -> void:
	# Stegen är en volym man kan klättra i (som func_ladder), plus pinnar att se.
	var area := Area3D.new()
	area.position = center
	area.set_meta("ladder_normal", normal)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	area.add_child(cs)
	add_child(area)
	var rung := BoxMesh.new()
	rung.size = Vector3(size.x, 0.04, 0.04)
	var y := -size.y * 0.5 + 0.2
	while y < size.y * 0.5 - 0.3:
		var mi := MeshInstance3D.new()
		mi.mesh = rung
		mi.material_override = mat
		mi.position = Vector3(0, y, 0)
		area.add_child(mi)
		y += 0.3
	for sx in [-0.5, 0.5]:
		var rail := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(0.05, size.y, 0.05)
		rail.mesh = rm
		rail.material_override = mat
		rail.position = Vector3(sx * size.x, 0, 0)
		area.add_child(rail)


func _spawn_target(pos: Vector3, yaw_deg: float, patrol := Vector3.ZERO) -> Node3D:
	var t = preload("res://target.gd").new()
	t.position = pos
	t.rotation.y = deg_to_rad(yaw_deg)
	t.patrol = patrol
	add_child(t)
	targets.append(t)
	return t


# --- spray (T): fisklogon på väggen, som spraylogos i 1.6 ---
const SPRAY_RANGE := 128.0 * 0.0254   # samma räckvidd som originalet (128 enheter)
const SPRAY_SIZE := 0.95              # meter
var _spray: MeshInstance3D            # bara en spray åt gången, den gamla flyttas
var _spray_mat: StandardMaterial3D
var _spray_sound: AudioStreamPlayer
var _spray_next := 0.0


func spray() -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _spray_next:
		return false
	var eye: Vector3 = player.eye_position()
	var fwd: Vector3 = -player.camera.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(eye, eye + fwd * SPRAY_RANGE, 1)
	q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	# bara på banan (väggar, golv, lådor), inte på tavlorna som rör sig
	if hit.is_empty() or not (hit.collider is StaticBody3D) or hit.collider.has_meta("target"):
		return false
	if _spray == null:
		_build_spray()
	var n: Vector3 = hit.normal
	# på väggar står loggan upprätt; på golv och tak pekar den bort från spelaren
	var up := Vector3.UP
	if absf(n.dot(Vector3.UP)) > 0.7:
		up = Vector3(fwd.x, 0, fwd.z).normalized()
		if up.length() < 0.1:
			up = Vector3.FORWARD
	_spray.global_transform = Transform3D(Basis.looking_at(-n, up), hit.position + n * 0.006)
	_spray.visible = true
	_spray_sound.play()
	_spray_next = now + 1.0
	return true


func _build_spray() -> void:
	var img := Image.new()
	# samma kontur som logo_icon.svg (inbäddad så att den följer med i exporten)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="61 63 390 386"><path d="M73 256C73 150 140 75 196 75C262 75 318 186 357 224L439 87L439 425L357 288C318 326 262 437 196 437C140 437 73 362 73 256Z" fill="none" stroke="#D2E36E" stroke-width="14" stroke-linejoin="round" stroke-linecap="round"/></svg>'
	img.load_svg_from_string(svg, 256.0 / 390.0)
	_spray_mat = StandardMaterial3D.new()
	_spray_mat.albedo_texture = ImageTexture.create_from_image(img)
	_spray_mat.albedo_color = Color(1, 1, 1, 0.9)
	_spray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spray_mat.roughness = 0.9
	_spray_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if OS.has_feature("web"):
		# en belyst dubbelsidig yta blir en egen shader som tar sekunder att
		# bygga i webbläsaren; obelyst och enkelsidig går på ett ögonblick
		# (loggan pekar alltid ut från ytan, så baksidan syns aldrig)
		_spray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spray_mat.cull_mode = BaseMaterial3D.CULL_BACK
	_spray = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(SPRAY_SIZE, SPRAY_SIZE * float(img.get_height()) / img.get_width())
	_spray.mesh = qm
	_spray.material_override = _spray_mat
	_spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_spray)
	# sprayljud: brus som klingar av
	var rate := 22050
	var count := int(rate * 0.45)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var hp := 0.0
	var last := 0.0
	for i in count:
		var t := float(i) / rate
		var nz := rng.randf_range(-1.0, 1.0)
		hp = 0.7 * (hp + nz - last)      # högpass: väsande
		last = nz
		var env := minf(t / 0.03, 1.0) * exp(-t * 4.0)
		data.encode_s16(i * 2, int(clampf(hp * env * 0.5, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	_spray_sound = AudioStreamPlayer.new()
	_spray_sound.stream = w
	_spray_sound.volume_db = -10.0
	add_child(_spray_sound)


# --- Esc-menyn och inställningar ---
const SETTINGS := "user://settings.cfg"


func _open_pause() -> void:
	pause.open(player.sensitivity, touch_active())
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _resume() -> void:
	pause.hide()
	player.input_enabled = true
	if not touch_active():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _set_sensitivity(v: float) -> void:
	player.sensitivity = v
	_save_settings()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		player.sensitivity = clampf(cfg.get_value("mus", "sensitivity", player.sensitivity), 0.25, 10.0)
		crosshair = clampi(cfg.get_value("sikte", "farg", 0), 0, profile.CROSSHAIRS.size() - 1)
		player_name = str(cfg.get_value("profil", "namn", player_name))
	_apply_profile()


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("mus", "sensitivity", player.sensitivity)
	cfg.set_value("sikte", "farg", crosshair)
	cfg.set_value("profil", "namn", player_name)
	cfg.save(SETTINGS)


# --- online ---

func _start_server(uargs: PackedStringArray) -> void:
	# Servern är samma program utan grafik: counterfish.exe --headless -- --server
	_server = true
	Engine.max_fps = 120             # snurra inte för fullt i onödan
	var port: int = net.DEFAULT_PORT
	for a in uargs:
		if a.begins_with("--port="):
			port = int(a.substr(7))
		elif a.begins_with("--max-peers="):
			net.max_peers = maxi(1, int(a.substr(12)))
	if net.host(port) != OK:
		push_error("Kunde inte öppna port %d" % port)
		get_tree().quit(1)
		return
	# banans vapen: AK på T:s sida, M4A1 på CT:s. Modellen ligger längs x
	# i en nod som vrids 90 grader (som ett kastat vapen), därav - PI/2.
	var w := preload("res://weapon.gd")
	var spots := []
	for s: Array in aim_gun_spots():
		var kind: int = w.AK if s[0].z > AIM.z else w.M4
		var d: Dictionary = w.DEFS[kind]
		spots.append([s[0] + Vector3(0, 0.03, 0), Quaternion(Vector3.UP, deg_to_rad(s[1]) - PI / 2.0),
			kind, d.clip, d.reserve])
	net.start_guns(spots)


## SPELA ONLINE: fråga workern var servern finns och anslut dit.
func _play_online() -> void:
	if touch_active() and OS.has_feature("web"):
		# Mobil och platta: helskärm och liggande läge. Det måste ske direkt efter trycket. iPhone
		# kan inte låsa skärmen, och där vänder man mobilen själv (texten under knappen).
		JavaScriptBridge.eval("""(async () => {
			const e = document.documentElement;
			try {
				if (!document.fullscreenElement && !document.webkitFullscreenElement) {
					if (e.requestFullscreen) await e.requestFullscreen({ navigationUI: 'hide' });
					else if (e.webkitRequestFullscreen) e.webkitRequestFullscreen();
				}
				await screen.orientation.lock('landscape');
			} catch (err) {}
		})()""", true)
	_want_join = true
	menu.set_status("Letar efter servern …")
	menu.set_joining(true)
	net.find_server()


func _on_server_found(address: String, players: int) -> void:
	if _want_join:
		_want_join = false
		_join(address)
	elif not net.online():
		var who := "ingen spelar just nu" if players == 0 \
			else ("1 spelare" if players == 1 else "%d spelare" % players)
		menu.set_status("Servern är igång · " + who)


func _on_server_missing(reason: String) -> void:
	if _want_join:
		_want_join = false
		menu.set_joining(false)
		menu.set_status(reason, true)
	elif not net.online():
		menu.set_status(reason)


func _join(address: String) -> void:
	net.set_my_name(player_name)
	menu.set_status("Ansluter …")
	menu.set_joining(true)
	_save_settings()
	if net.join(address) != OK:
		menu.set_joining(false)


func _on_net_connected() -> void:
	chat.clear()
	menu.set_joining(false)
	menu.set_status("")
	menu.hide()
	get_viewport().disable_3d = false
	_go_to_map(true)
	_spawn_online()
	player.weapon.prewarm()
	player.input_enabled = true


var _team_switch_at := 0.0


func _time_now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Slumpar en av lagets startplatser på aim-banan till nästa start (när man
## kommer in, byter lag eller börjar om efter en död). Platser där någon
## redan står väljs bort, så att två inte börjar på samma ställe.
func _pick_spawn() -> void:
	var spots := aim_spawns(net.my_team if net.online() else 1)
	var free := []
	for s: Array in spots:
		var taken := false
		for r in remotes.values():
			var d: Vector3 = r.global_position - s[0]
			if r.visible and Vector2(d.x, d.z).length() < 1.0:
				taken = true
		if not taken:
			free.append(s)
	var pick: Array = (spots if free.is_empty() else free).pick_random()
	player.spawn_pos = pick[0]
	player.spawn_yaw = pick[1]


## Startplats och vapen efter laget: lag 1 på ena kortsidan, lag 2
## spegelvänt på andra.
func _spawn_online() -> void:
	_pick_spawn()
	player.global_position = player.spawn_pos
	player.yaw = player.spawn_yaw
	player.pitch = 0.0
	player.reset_state()
	player.weapon.reset_loadout(net.my_team)


## Någon bytte lag. Vi själva börjar om på andra sidan med lagets vapen; en
## annan spelare får sitt nya lags figur.
func _on_team_changed(id: int, team: int) -> void:
	if id == net.my_id():
		_spawn_online()
		for r in remotes.values():
			r.my_team = team
		return
	if remotes.has(id):
		var pname: String = remotes[id].pname
		remotes[id].queue_free()
		remotes.erase(id)
		_on_remote_joined(id, pname, team)
	if not touch_active():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_net_failed(reason: String) -> void:
	menu.set_joining(false)
	menu.set_status(reason, true)


func _on_net_lost(reason: String) -> void:
	_clear_remotes()
	pause.hide()
	_open_menu(false)
	menu.set_status(reason, true)


func _on_remote_joined(id: int, pname: String, team: int) -> void:
	if remotes.has(id):
		return
	var r = preload("res://remote_player.gd").new()
	r.pname = pname
	r.team = team
	r.peer_id = id
	r.net = net
	r.my_team = net.my_team
	r.shot_streams = player.weapon.shot_streams()
	add_child(r)
	remotes[id] = r
	_deaths[id] = int(net.roster.get(id, {}).get("d", 0))
	_update_bots()


## Vi blev träffade. Servern räknar hälsan: vi tar skadan (för knycken och
## dödsfallet) och följer sedan serverns siffra, så att vi dör när den säger det.
func _on_hurt(attacker: int, dmg: int, group: String, hp: int) -> void:
	var head := group == "head"
	player.take_damage(dmg, attacker, head)
	if player.dead:
		return
	if hp <= 0:
		player.take_damage(player.health, attacker, head)
	else:
		player.health = hp


## Någon annans dödsfall ökade: den spelaren dog och lämnar en kropp efter sig.
func _on_score_changed() -> void:
	for id in remotes:
		var d := int(net.roster.get(id, {}).get("d", 0))
		if d > int(_deaths.get(id, d)):
			remotes[id].died()
		_deaths[id] = d


func _on_remote_left(id: int) -> void:
	if remotes.has(id):
		remotes[id].queue_free()
		remotes.erase(id)
	_update_bots()


func _on_remote_state(id: int, pos: Vector3, yaw: float, pitch: float, ducked: bool, kind: int) -> void:
	if remotes.has(id):
		remotes[id].push_state(pos, yaw, pitch, ducked, kind)


func _clear_remotes() -> void:
	for r in remotes.values():
		r.queue_free()
	remotes.clear()
	_deaths.clear()
	get_tree().call_group("corpse", "queue_free")
	_update_bots()


## Övningsbotarna syns bara när man är ensam på banan. Så fort någon
## annan spelare är inne försvinner de (och kommer tillbaka när den går).
func _update_bots() -> void:
	var on := remotes.is_empty()
	for t in aim_targets:
		t.set_active(on)


# --- profilen (ikonen på startskärmen) ---
var player_name := "Spelare"
var crosshair := 0


func _open_profile() -> void:
	menu.blocked = true
	profile.open(player_name, player.sensitivity, crosshair, touch_active())


func _on_profile_changed(n: String, sens: float, xhair: int) -> void:
	player_name = n if n != "" else "Spelare"
	player.sensitivity = sens
	crosshair = xhair
	_apply_profile()
	_save_settings()


func _on_profile_closed() -> void:
	menu.blocked = false


func _apply_profile() -> void:
	hud.player_name = player_name
	hud.cross_color = profile.CROSSHAIRS[crosshair][1]
	menu.set_player_name(player_name)


# --- pekskärmen (touch.gd) ---
var touch: CanvasLayer
var _mobile := false                 # mobil eller platta enligt webbläsaren (touch.is_touch_device)


func touch_active() -> bool:
	return touch != null and touch.active


## Pekstyrningen syns bara medan man spelar. I pekläget flyttar HUD:en och chatten upp, så att
## nederkanten är fri för tummarna, och startskärmen säger att spelet spelas liggande.
func _update_touch() -> void:
	var on: bool = touch.active
	touch.shown = on and not menu.visible and not pause.visible and not profile.visible \
		and player.input_enabled and not chat.is_open()
	if player.dead:
		touch.duck = false     # man står upp igen när man kommer tillbaka
	chat.top = on
	menu.set_touch_hint(on)


# --- webbläsaren ---
var _had_capture := false


func _web_pointer_lock() -> void:
	# I webbläsaren tar Esc alltid tillbaka musen (pointer lock) utan att
	# spelet får säga nej. När det händer mitt i spelet öppnas Esc-menyn.
	# Med pekskärm fångas musen aldrig.
	if not OS.has_feature("web") or menu.visible or pause.visible or not player.input_enabled or touch_active():
		_had_capture = false
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_had_capture = true
	elif _had_capture:
		_had_capture = false
		_open_pause()

