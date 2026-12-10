extends Node3D
## Måltavla med träffzoner. Visar skadan och reser sig igen efter 2 s.

var hp := 100.0
var patrol := Vector3.ZERO      # rörelse fram och tillbaka (halv sträcka)
var total_damage := 0.0
var _origin := Vector3.ZERO
var _t := 0.0
var _dead := false

# statistik för scoreboarden (Tab), gemensam för alla tavlor
static var kills := 0
static var headshots := 0
static var hits := 0
var _bodies: Array = []
var _mats: Array = []


func _ready() -> void:
	_origin = position
	var body_col := Color(0.16, 0.2, 0.26)
	var head_col := Color(0.78, 0.6, 0.47)
	_part("legs", Vector3(0.36, 0.82, 0.24), Vector3(0, 0.41, 0), body_col.darkened(0.25), false)
	_part("stomach", Vector3(0.4, 0.3, 0.25), Vector3(0, 0.97, 0), body_col, false)
	_part("chest", Vector3(0.46, 0.36, 0.27), Vector3(0, 1.3, 0), body_col.lightened(0.08), false)
	_part("head", Vector3(0.2, 0.24, 0.2), Vector3(0, 1.62, 0), head_col, true)


func _part(group: String, size: Vector3, pos: Vector3, color: Color, round_shape: bool) -> void:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	body.position = pos
	body.set_meta("hitgroup", group)
	body.set_meta("target", self)
	var cs := CollisionShape3D.new()
	var mi := MeshInstance3D.new()
	if round_shape:
		var s := SphereShape3D.new()
		s.radius = size.x * 0.6
		cs.shape = s
		var sm := SphereMesh.new()
		sm.radius = size.x * 0.6
		sm.height = size.x * 1.2
		mi.mesh = sm
	else:
		var b := BoxShape3D.new()
		b.size = size
		cs.shape = b
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.7
	# Emission är alltid på (svart) och bara färgen ändras när tavlan blinkar.
	# Att slå av och på den byter shader, och i webbläsaren tar en ny shader
	# flera sekunder att bygga första gången.
	mat.emission_enabled = true
	mat.emission = Color.BLACK
	mat.emission_energy_multiplier = 1.5
	mi.material_override = mat
	body.add_child(cs)
	body.add_child(mi)
	add_child(body)
	_bodies.append(body)
	_mats.append(mat)


func _physics_process(dt: float) -> void:
	if _dead or patrol == Vector3.ZERO:
		return
	_t += dt
	position = _origin + patrol * sin(_t * 0.9)


func take_hit(group: String, dmg: float, at: Vector3) -> void:
	if _dead:
		return
	hp -= dmg
	total_damage += dmg
	_popup(str(int(round(dmg))), at, group == "head")
	for m in _mats:
		m.emission = Color(1.0, 0.25, 0.15)
	get_tree().create_timer(0.07).timeout.connect(_unflash)
	hits += 1
	if hp <= 0.0:
		kills += 1
		if group == "head":
			headshots += 1
		_die()


func _unflash() -> void:
	for m in _mats:
		m.emission = Color.BLACK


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


func _die() -> void:
	_dead = true
	for b in _bodies:
		b.collision_layer = 0
	var tw := create_tween()
	tw.tween_property(self, "rotation:x", deg_to_rad(-88.0), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(2.0)
	tw.tween_callback(_respawn)


func _respawn() -> void:
	rotation.x = 0.0
	hp = 100.0
	_dead = false
	for b in _bodies:
		b.collision_layer = 1
