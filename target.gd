extends Node3D
## Övningsbot: samma figur som spelarna (terroristens utseende) med samma
## träffzoner. Visar skadan, faller med dödsanimationen och reser sig efter 2 s.

var hp := 100.0
var patrol := Vector3.ZERO      # rörelse fram och tillbaka (halv sträcka)
var total_damage := 0.0
var _origin := Vector3.ZERO
var _t := 0.0
var _dead := false
var _body: Node3D               # soldier.gd

# statistik för scoreboarden (Tab), gemensam för alla tavlor
static var kills := 0
static var headshots := 0
static var hits := 0


func _ready() -> void:
	_origin = position
	_spawn_body()


func _spawn_body() -> void:
	_body = preload("res://soldier.gd").new()
	_body.team = 1
	_body.target = self
	_body.rotation.y = PI        # vänd mot tavlans +Z, dit spelaren står
	add_child(_body)


## Var boten tittar (för knivens rygghugg)
func facing() -> Vector3:
	var f := -_body.global_basis.z
	f.y = 0.0
	return f.normalized()


func _physics_process(dt: float) -> void:
	if _dead:
		return
	var vel := Vector3.ZERO
	if patrol != Vector3.ZERO:
		_t += dt
		var before := position
		position = _origin + patrol * sin(_t * 0.9)
		vel = (position - before) / dt
		vel = get_parent().global_basis * vel if get_parent() is Node3D else vel
	_body.animate(dt, vel, _body.global_rotation.y, 0.0, 0.0, false)


func take_hit(group: String, dmg: float, at: Vector3) -> void:
	if _dead:
		return
	hp -= dmg
	total_damage += dmg
	_popup(str(int(round(dmg))), at, group == "head")
	_body.set_flash(Color(1.0, 0.25, 0.15))
	get_tree().create_timer(0.07).timeout.connect(_unflash)
	hits += 1
	if hp <= 0.0:
		kills += 1
		if group == "head":
			headshots += 1
		_die()


func _unflash() -> void:
	if is_instance_valid(_body):
		_body.set_flash(Color.BLACK)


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
	_body.set_hitboxes(false)
	_body.die()
	get_tree().create_timer(2.3).timeout.connect(_respawn)


func _respawn() -> void:
	hp = 100.0
	_dead = false
	_body.revive()
	_body.set_hitboxes(visible)


## Av: osynlig, utan träffzoner och utan att räkna animationer.
func set_active(on: bool) -> void:
	visible = on
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if on and _dead:
		return                   # reser sig av sig själv
	_body.set_hitboxes(on)
