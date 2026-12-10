extends Node3D
## En annan spelare, som den syns hos oss. Läget kommer från servern ungefär
## 30 gånger i sekunden. Figuren visas INTERP sekunder bakåt i tiden och
## glider mellan två mottagna lägen, så att den rör sig mjukt även när
## paket kommer ojämnt.

const INTERP := 0.1
const TEAM_COLORS := [Color(0.5, 0.5, 0.5), Color(0.55, 0.4, 0.22), Color(0.2, 0.3, 0.5)]

var pname := "Spelare"
var team := 1
var _snaps: Array = []               # [tid, pos, yaw, pitch, ducked]
var _body: Node3D
var _head: Node3D
var _gun: Node3D
var _label: Label3D
var _duck := 0.0


func _ready() -> void:
	var col: Color = TEAM_COLORS[team]
	_body = Node3D.new()
	add_child(_body)
	_part(_body, Vector3(0.36, 0.82, 0.24), Vector3(0, 0.41, 0), col.darkened(0.3))
	_part(_body, Vector3(0.4, 0.3, 0.25), Vector3(0, 0.97, 0), col)
	_part(_body, Vector3(0.46, 0.36, 0.27), Vector3(0, 1.3, 0), col.lightened(0.1))
	_head = Node3D.new()
	_head.position = Vector3(0, 1.55, 0)
	_body.add_child(_head)
	_part(_head, Vector3(0.22, 0.24, 0.22), Vector3(0, 0.08, 0), Color(0.78, 0.6, 0.47))
	# vapnet visar åt vilket håll spelaren tittar
	_gun = Node3D.new()
	_gun.position = Vector3(0.14, 1.3, -0.1)
	_body.add_child(_gun)
	_part(_gun, Vector3(0.06, 0.08, 0.55), Vector3(0, 0, -0.2), Color(0.08, 0.08, 0.09))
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


func _part(parent: Node3D, size: Vector3, pos: Vector3, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = make_material(c)
	mi.position = pos
	parent.add_child(mi)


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
	_body.scale.y = lerpf(1.0, 0.62, _duck)
	_label.position.y = lerpf(2.05, 1.4, _duck)
	visible = true
