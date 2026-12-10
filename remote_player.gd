extends Node3D
## En annan spelare, som den syns hos oss. Läget kommer från servern ungefär
## 30 gånger i sekunden. Figuren visas INTERP sekunder bakåt i tiden och
## glider mellan två mottagna lägen, så att den rör sig mjukt även när
## paket kommer ojämnt.
##
## Figuren har träffzoner som tavlorna (meta hitgroup och target), så att
## vapnets kod träffar den på samma sätt. Träffen skickas till servern.

const INTERP := 0.1
const TEAM_COLORS := [Color(0.5, 0.5, 0.5), Color(0.55, 0.4, 0.22), Color(0.2, 0.3, 0.5)]

var pname := "Spelare"
var team := 1
var peer_id := 0
var net                              # net.gd, för att skicka träffar
var my_team := 0                     # vårt eget lag: lagkamrater går inte att skada
var shot_streams: Array = []         # [AK, Glock] från vårt eget vapen
var _snaps: Array = []               # [tid, pos, yaw, pitch, ducked]
var _body: Node3D
var _head: Node3D
var _gun: Node3D
var _label: Label3D
var _duck := 0.0
var _parts: Array = []               # [nod, höjd stående], trycks ihop vid duck
var _mats: Array = []
var _sound: AudioStreamPlayer3D


func _ready() -> void:
	var col: Color = TEAM_COLORS[team]
	_body = Node3D.new()
	add_child(_body)
	_parts.append([_part(_body, Vector3(0.36, 0.82, 0.24), Vector3(0, 0.41, 0), col.darkened(0.3), "legs"), 0.41])
	_parts.append([_part(_body, Vector3(0.4, 0.3, 0.25), Vector3(0, 0.97, 0), col, "stomach"), 0.97])
	_parts.append([_part(_body, Vector3(0.46, 0.36, 0.27), Vector3(0, 1.3, 0), col.lightened(0.1), "chest"), 1.3])
	_head = Node3D.new()
	_head.position = Vector3(0, 1.55, 0)
	_body.add_child(_head)
	_parts.append([_head, 1.55])
	_part(_head, Vector3(0.22, 0.24, 0.22), Vector3(0, 0.08, 0), Color(0.78, 0.6, 0.47), "head")
	# vapnet visar åt vilket håll spelaren tittar
	_gun = Node3D.new()
	_gun.position = Vector3(0.14, 1.3, -0.1)
	_body.add_child(_gun)
	_parts.append([_gun, 1.3])
	_part(_gun, Vector3(0.06, 0.08, 0.55), Vector3(0, 0, -0.2), Color(0.08, 0.08, 0.09), "")
	_sound = AudioStreamPlayer3D.new()
	_sound.max_polyphony = 4
	_sound.unit_size = 8.0
	_gun.add_child(_sound)
	_label = Label3D.new()
	_label.text = pname
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 48
	_label.outline_size = 10
	_label.pixel_size = 0.004
	_label.modulate = Color(1, 1, 1, 0.9)
	_label.position = Vector3(0, 2.05, 0)
	add_child(_label)
	visible = false                  # tills första läget kommit


## Samma sorts material som tavlorna (emission på, svart), så att webbens
## förvärmda shader används och ingen ny behöver byggas mitt i spelet.
static func make_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.7
	m.emission_enabled = true
	m.emission = Color.BLACK
	m.emission_energy_multiplier = 1.5
	return m


## En del av figuren. Med group blir den en träffzon som kulor stannar i.
func _part(parent: Node3D, size: Vector3, pos: Vector3, c: Color, group: String) -> Node3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := make_material(c)
	_mats.append(m)
	mi.material_override = m
	if group == "":
		mi.position = pos
		parent.add_child(mi)
		return mi
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	body.position = pos
	body.set_meta("hitgroup", group)
	body.set_meta("target", self)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	body.add_child(mi)
	parent.add_child(body)
	return body


## Vapnet träffade oss (samma anrop som tavlorna får).
func take_hit(group: String, dmg: float, at: Vector3) -> void:
	if team == my_team:
		return
	_popup(str(int(dmg)), at, group == "head")
	for m in _mats:
		m.emission = Color(1.0, 0.25, 0.15)
	get_tree().create_timer(0.07).timeout.connect(func() -> void:
		for m in _mats:
			m.emission = Color.BLACK)
	if net:
		net.send_hit(peer_id, int(dmg), group)


## Spelaren sköt: ljudet kommer från figuren. kind 0 = AK, 1 = Glock.
func shoot(kind: int) -> void:
	if kind < shot_streams.size() and shot_streams[kind]:
		_sound.stream = shot_streams[kind]
		_sound.pitch_scale = randf_range(0.94, 1.09)
		_sound.play()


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


func push_state(pos: Vector3, yaw: float, pitch: float, ducked: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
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
	global_position = (a[1] as Vector3).lerp(b[1], f)
	var yaw := lerp_angle(deg_to_rad(a[2]), deg_to_rad(b[2]), f)
	var pitch := lerpf(a[3], b[3], f)
	_body.rotation.y = yaw
	_head.rotation.x = deg_to_rad(pitch) * 0.6
	_gun.rotation.x = deg_to_rad(pitch)
	# duckning: kroppen trycks ihop mot golvet
	_duck = move_toward(_duck, 1.0 if b[4] else 0.0, dt * 6.0)
	# (inte med scale: träffzonernas former ska inte skalas)
	var squash := lerpf(1.0, 0.62, _duck)
	for p: Array in _parts:
		p[0].position.y = p[1] * squash
	_label.position.y = lerpf(2.05, 1.4, _duck)
	visible = true
