extends Node3D
## En annan spelare, som den syns hos oss. Läget kommer från servern ungefär
## 30 gånger i sekunden. Figuren visas INTERP sekunder bakåt i tiden och
## glider mellan två mottagna lägen, så att den rör sig mjukt även när
## paket kommer ojämnt.
##
## Själva figuren (modell, kläder, animationer och träffzoner) finns i
## soldier.gd. Träffzonerna har meta hitgroup och target som tavlorna, så
## att vapnets kod träffar den på samma sätt. Träffen skickas till servern.

const INTERP := 0.1

var pname := "Spelare"
var team := 1
var peer_id := 0
var net                              # net.gd, för att skicka träffar
var my_team := 0                     # vårt eget lag: lagkamrater går inte att skada
var shot_streams: Array = []         # [AK, Glock] från vårt eget vapen
var _snaps: Array = []               # [tid, pos, yaw, pitch, ducked]
var _body                           # soldier.gd
var _label: Label3D
var _duck := 0.0
var _sound: AudioStreamPlayer3D
var _last_pos := Vector3.ZERO
var _vel := Vector3.ZERO             # utjämnad fart, styr benens animation
var _hidden_until := 0.0             # efter en död: vänta in nya lägen


func _ready() -> void:
	_body = preload("res://soldier.gd").new()
	_body.team = team
	_body.target = self
	add_child(_body)
	_body.set_hitboxes(false)        # på när första läget kommit
	_sound = AudioStreamPlayer3D.new()
	_sound.max_polyphony = 4
	_sound.unit_size = 8.0
	_body.gun.add_child(_sound)
	_label = Label3D.new()
	_label.text = pname
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 48
	_label.outline_size = 10
	_label.pixel_size = 0.004
	_label.modulate = Color(1, 1, 1, 0.9)
	_label.position = Vector3(0, 2.1, 0)
	add_child(_label)
	visible = false                  # tills första läget kommit


## Vapnet träffade oss (samma anrop som tavlorna får).
func take_hit(group: String, dmg: float, at: Vector3) -> void:
	if team == my_team:
		return
	_popup(str(int(dmg)), at, group == "head")
	_body.set_flash(Color(1.0, 0.25, 0.15))
	get_tree().create_timer(0.07).timeout.connect(func() -> void:
		if is_instance_valid(_body):
			_body.set_flash(Color.BLACK))
	if net:
		net.send_hit(peer_id, int(dmg), group)


## Åt vilket håll figuren tittar (plant), för knivens stick i ryggen
func facing() -> Vector3:
	var f: Vector3 = -_body.global_basis.z
	return Vector3(f.x, 0, f.z).normalized()


## Spelaren sköt: ljudet kommer från figuren. kind enligt weapon.gd:s
## signal fired (0 = AK, 1 = Glock, 2/3 = M4A1 utan/med ljuddämpare, 4/5 = USP).
func shoot(kind: int) -> void:
	if kind < shot_streams.size() and shot_streams[kind]:
		_sound.stream = shot_streams[kind]
		_sound.pitch_scale = randf_range(0.94, 1.09)
		_sound.play()
	_body.fire()


## Spelaren dog: en död kropp blir liggande där figuren stod, och figuren
## själv göms tills den dykt upp igen vid sin startpunkt.
func died() -> void:
	if not visible:
		return
	var corpse = preload("res://soldier.gd").new()
	corpse.team = team
	corpse.hitboxes = false
	corpse.gun_kind = _body.gun_kind
	corpse.add_to_group("corpse")
	get_parent().add_child(corpse)
	corpse.global_transform = _body.global_transform
	corpse.die()
	get_tree().create_timer(8.0).timeout.connect(corpse.queue_free)
	visible = false
	_body.set_hitboxes(false)
	_snaps.clear()
	_hidden_until = Time.get_ticks_msec() / 1000.0 + 0.3


func _popup(text: String, at: Vector3, head: bool) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011 if head else 0.0008
	l.font_size = 48
	l.outline_size = 10
	l.modulate = Color(1.0, 0.3, 0.2) if head else Color(1.0, 0.85, 0.3)
	get_tree().current_scene.add_child(l)
	l.global_position = at + Vector3(0, 0.15, 0)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", l.global_position + Vector3(0, 0.7, 0), 0.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


func push_state(pos: Vector3, yaw: float, pitch: float, ducked: bool, kind: int) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _hidden_until:          # lägen från före döden kan komma sent
		return
	_body.set_gun(kind)              # vapnet den andra har framme
	_snaps.append([now, pos, yaw, pitch, ducked])
	while _snaps.size() > 30:
		_snaps.pop_front()


func _process(dt: float) -> void:
	if _snaps.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0 - INTERP
	var a: Array = _snaps[0]
	var b: Array = _snaps[0]
	for i in range(_snaps.size() - 1, -1, -1):
		if _snaps[i][0] <= t:
			a = _snaps[i]
			b = _snaps[mini(i + 1, _snaps.size() - 1)]
			break
	var f := 0.0
	if b[0] > a[0]:
		f = clampf((t - a[0]) / (b[0] - a[0]), 0.0, 1.0)
	var pos := (a[1] as Vector3).lerp(b[1], f)
	if not visible:
		_last_pos = pos
		_vel = Vector3.ZERO
	global_position = pos
	if dt > 0.0:
		var v := (pos - _last_pos) / dt
		if v.length() > 20.0:        # teleport (t.ex. ny runda): ingen fart
			v = Vector3.ZERO
		_vel = _vel.lerp(v, 1.0 - exp(-12.0 * dt))
	_last_pos = pos
	var yaw := lerp_angle(deg_to_rad(a[2]), deg_to_rad(b[2]), f)
	var pitch := lerpf(a[3], b[3], f)
	_body.rotation.y = yaw
	_duck = move_toward(_duck, 1.0 if b[4] else 0.0, dt * 6.0)
	_body.animate(dt, _vel, yaw, pitch, _duck, absf(_vel.y) > 1.2)
	_label.position.y = lerpf(2.1, 1.5, _duck)
	if not visible:
		visible = true
		_body.set_hitboxes(true)
