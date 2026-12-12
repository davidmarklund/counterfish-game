extends CharacterBody3D
## Spelaren. Rörelsen är en översättning av pm_shared (GoldSrc/CS 1.6):
## egna svep (traces), PM_FlyMove och ClipVelocity i stället för Godots
## move_and_slide. Värdena anges i enheter (1 u = 1 tum = 0,0254 m) så att
## de går att jämföra direkt med originalets cvars och konstanter.

const U := 0.0254

const MAX_SPEED := 221.0 * U        # AK-47 i handen (Glock och kniv = 250)
var _web := OS.has_feature("web")
var max_speed := MAX_SPEED          # sätts av vapnet som är framme (pev->maxspeed)
const ACCELERATE := 5.0             # sv_accelerate
const AIR_ACCELERATE := 10.0        # sv_airaccelerate
const AIR_WISH_CAP := 30.0 * U      # taket som ger air-strafing
const FRICTION := 4.0               # sv_friction
const EDGE_FRICTION := 2.0          # sv_edgefriction
const STOP_SPEED := 75.0 * U        # sv_stopspeed
const GRAVITY := 800.0 * U          # sv_gravity
const MAX_VELOCITY := 2000.0 * U    # sv_maxvelocity
const JUMP_SPEED := 268.33 * U      # sqrt(2 * 800 * 45)
const STEP_HEIGHT := 18.0 * U       # sv_stepsize
const DUCK_SCALE := 0.333
const WALK_SCALE := 0.52
const TIME_TO_DUCK := 0.4
const MAX_CLIMB_SPEED := 200.0 * U
const LADDER_JUMP_SPEED := 270.0 * U
const HULL_WIDTH := 32.0 * U
const STAND_HEIGHT := 72.0 * U
const DUCK_HEIGHT := 36.0 * U
const STAND_VIEW := 17.0 * U        # ögat över skrovets mitt (PM_VEC_VIEW i CS, 28 i HL)
const DUCK_VIEW := 12.0 * U         # PM_VEC_DUCK_VIEW
const BHOP_CAP_FACTOR := 1.2        # 1.6:s spärr mot för snabb bunnyhop
const JUMP_FATIGUE_MS := 1315.789   # 1.6:s "tröghet" efter landning
const STOP_EPSILON := 0.1 * U
const MAX_CLIP_PLANES := 5
const SAFE_FALL_SPEED := 500.0      # u/s, under detta ingen fallskada
const FATAL_FALL_SPEED := 1100.0
const FALL_DAMAGE_SCALE := 1.25
const SPAWN := Vector3(-9, 0.02, 6)

# Går att slå av för att jämföra känslan
var bhop_cap_enabled := true
var jump_fatigue_enabled := true
var auto_bhop := false

var sensitivity := 3.0              # 1.6:s standardvärde (m_yaw 0.022)
var yaw := 0.0                      # grader
var pitch := 0.0
var punch := Vector2.ZERO           # rekyl i grader (x = uppåt, y = åt vänster)
var fatigue := 0.0                  # fuser2 i ms
var health := 100
var deaths := 0
# Död som i 1.6 (CBasePlayer::Killed och PlayerDeathThink): ögat sjunker till
# 8 enheter under kroppens mitt, vyn lutar 80 grader (V_CalcRefdef) och man
# ligger kvar i 3 s innan man börjar om.
const DEAD_TIME := 3.0
const DEAD_VIEW := -8.0 * U
const DEAD_ROLL := 80.0
var dead := false
var _dead_left := 0.0
var _dead_t := 0.0                   # 0 -> 1 medan vyn faller
var spawn_pos := SPAWN               # main ändrar den när man byter bana
var spawn_yaw := -60.0
var pick_spawn := Callable()        # main: väljer ny spawn_pos/spawn_yaw inför varje start
var last_damage := 0.0

signal died(attacker: int, head: bool)   # attacker 0 = fallet
signal fell(amount: float)               # fallskada (online räknar servern hälsan)
signal respawned                         # uppe igen efter en död

# Tillstånd som i pmove
var on_ground := false
var on_ladder := false
var ducked := false                 # FL_DUCKING: duckskrovet används
var in_duck := false                # bInDuck: håller på att ducka
var duck_time := 0.0                # flDuckTime i ms
var view_ofs := STAND_VIEW          # ögat relativt skrovets mitt
var fall_velocity := 0.0            # flFallVelocity i u/s

# Kommandon för denna tick. En testbot kan sätta dem direkt (bot = true).
var bot := false
var input_enabled := true
var touch = null                    # touch.gd: pekstyrningen på mobil och platta (main sätter den)
var cmd_forward := 0.0
var cmd_side := 0.0
var cmd_jump := false
var cmd_duck := false
var cmd_walk := false
var cmd_fire := false
var bot_fire := false               # testverktyg (--gunner): skjuter utan mus
var cmd_fire2 := false             # höger musknapp (knivens stick)
var cmd_slot := 0                  # 1/2/3 = vapen, -1 = förra (Q)
var cmd_reload := false
var cmd_drop := false

var camera: Camera3D
var weapon: Node3D

var _shape: BoxShape3D
var _col: CollisionShape3D
var _jump_queued := false
var _old_jump := false              # oldbuttons & IN_JUMP
var _old_duck := false
var _prev_center := Vector3.ZERO
var _cur_center := Vector3.ZERO
var _prev_view := STAND_VIEW
var _cur_view := STAND_VIEW
var _old_z := 0.0                   # kamerans trappglidning (V_CalcRefdef)
var bob := 0.0                      # vyns gungning i enheter (vapnet läser den)
var _bob_time := 0.0

const FOOTSTEPS := preload("res://footsteps.gd")
var _step_player: AudioStreamPlayer
var _step_ms := 0.0                  # flTimeStepSound: ms till nästa steg
var steps_played := 0                # för självtestet


class Trace:
	var end := Vector3.ZERO
	var fraction := 1.0
	var normal := Vector3.ZERO
	var hit := false


func _ready() -> void:
	safe_margin = 0.001
	_shape = BoxShape3D.new()
	_shape.margin = 0.0
	_col = CollisionShape3D.new()
	_col.shape = _shape
	add_child(_col)
	_set_hull(STAND_HEIGHT)

	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = 74.0        # motsvarar fov 90 i 4:3
	camera.near = 0.03
	camera.far = 300.0
	add_child(camera)
	camera.make_current()

	weapon = preload("res://weapon.gd").new()
	weapon.player = self
	camera.add_child(weapon)
	_step_player = AudioStreamPlayer.new()
	_step_player.max_polyphony = 3
	add_child(_step_player)
	FOOTSTEPS.prepare()
	reset_state()


func reset_state() -> void:
	dead = false
	_dead_left = 0.0
	if weapon:
		weapon.visible = true
	velocity = Vector3.ZERO
	ducked = false
	in_duck = false
	duck_time = 0.0
	_set_hull(STAND_HEIGHT)
	view_ofs = STAND_VIEW
	fatigue = 0.0
	punch = Vector2.ZERO
	fall_velocity = 0.0
	health = 100
	on_ground = false
	on_ladder = false
	_old_jump = false
	_old_duck = false
	_cur_center = _center()
	_prev_center = _cur_center
	_cur_view = view_ofs
	_prev_view = view_ofs
	_old_z = _cur_center.y


func _set_hull(h: float) -> void:
	_shape.size = Vector3(HULL_WIDTH, h, HULL_WIDTH)
	_col.position = Vector3(0, h * 0.5, 0)


func _center() -> Vector3:
	return global_position + Vector3(0, _shape.size.y * 0.5, 0)


func _unhandled_input(event: InputEvent) -> void:
	if bot:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# screen_relative: i skärmpixlar, så känsligheten inte ändras av gränssnittets skala (main.gd)
		yaw -= event.screen_relative.x * 0.022 * sensitivity
		pitch = clamp(pitch - event.screen_relative.y * 0.022 * sensitivity, -89.0, 89.0)
	elif event is InputEventMouseButton and event.pressed:
		# rullhjulet som hopp, som många binder det i 1.6
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN or event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_jump_queued = true
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_SPACE:
				_jump_queued = true


func _read_input() -> void:
	if bot:
		return
	if not input_enabled:          # startskärmen är öppen
		cmd_forward = 0.0
		cmd_side = 0.0
		cmd_jump = false
		cmd_duck = false
		cmd_walk = false
		cmd_fire = false
		cmd_fire2 = false
		cmd_slot = 0
		cmd_reload = false
		cmd_drop = false
		_jump_queued = false
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	cmd_forward = float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	cmd_side = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	# I webbläsaren stänger Ctrl+W fliken, så där duckar man med C.
	cmd_duck = Input.is_physical_key_pressed(KEY_C if _web else KEY_CTRL)
	cmd_walk = Input.is_physical_key_pressed(KEY_SHIFT)
	cmd_fire = bot_fire or (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	cmd_fire2 = captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	cmd_slot = 0
	for k: int in [KEY_1, KEY_2, KEY_3]:
		if Input.is_physical_key_pressed(k):
			cmd_slot = k - KEY_0
	if Input.is_physical_key_pressed(KEY_Q):
		cmd_slot = -1
	cmd_reload = Input.is_physical_key_pressed(KEY_R)
	cmd_drop = Input.is_physical_key_pressed(KEY_G)
	# Hoppknappen räknas som nedtryckt; som i 1.6 måste den släppas mellan
	# hoppen. Rullhjulet ger ett tryck på en tick.
	cmd_jump = _jump_queued or Input.is_physical_key_pressed(KEY_SPACE)
	_jump_queued = false
	if touch and touch.active:
		# pekskärmen (touch.gd): spaken går analogt, ducka växlar, bytknappen tar nästa vapen
		var mv: Vector2 = touch.move
		cmd_forward = clampf(cmd_forward + mv.y, -1.0, 1.0)
		cmd_side = clampf(cmd_side + mv.x, -1.0, 1.0)
		cmd_fire = cmd_fire or touch.take_fire()
		cmd_duck = cmd_duck or touch.duck
		cmd_reload = cmd_reload or touch.take_reload()
		cmd_jump = touch.take_jump() or cmd_jump
		if touch.take_switch():
			cmd_slot = _next_slot()


## Nästa vapen man har efter det som är framme: 1 gevär, 2 pistol, 3 kniv och runt igen.
func _next_slot() -> int:
	var cur := 1
	for n in [1, 2, 3]:
		if weapon.kind_in_slot(n) == weapon.slot:
			cur = n
	for k in range(1, 4):
		var n := (cur - 1 + k) % 3 + 1
		if weapon.owned.get(weapon.kind_in_slot(n), false):
			return n
	return 0


# ---------------------------------------------------------------------------
# PM_PlayerMove
# ---------------------------------------------------------------------------

func _physics_process(dt: float) -> void:
	_prev_center = _cur_center
	_prev_view = _cur_view
	_read_input()
	if dead:
		_dead_left -= dt
		if _dead_left <= 0.0:
			_respawn()
		return
	var msec := dt * 1000.0
	fatigue = maxf(fatigue - msec, 0.0)
	duck_time = maxf(duck_time - msec, 0.0)
	_decay_punch(dt)

	_categorize()
	if not on_ground:
		fall_velocity = -velocity.y / U
	var ladder := _find_ladder()
	# PM_Duck sänker farten så fort duck hålls in eller pågår, inte först
	# när duckningen är klar.
	var duck_slow := cmd_duck or in_duck or ducked
	_duck()

	var wish := Vector3(cmd_side, 0, -cmd_forward)
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	var wishdir := Basis(Vector3.UP, deg_to_rad(yaw)) * wish
	var wishspeed := max_speed * wishdir.length()
	if wishspeed > 0.0:
		wishdir = wishdir.normalized()
	if cmd_walk:
		wishspeed *= WALK_SCALE
	if duck_slow:
		wishspeed *= DUCK_SCALE

	on_ladder = ladder != null and _ladder_move(ladder)
	if on_ladder:
		# MOVETYPE_FLY: ingen gravitation, ingen friktion
		if not cmd_jump:
			_old_jump = false
		_fly_move(dt, false)
	else:
		velocity.y -= GRAVITY * dt * 0.5          # PM_AddCorrectGravity
		if cmd_jump:
			if ladder == null:
				_jump(dt)
		else:
			_old_jump = false
		if on_ground:
			velocity.y = 0.0
			_friction(dt)
		_check_velocity()
		if on_ground:
			_walk_move(wishdir, wishspeed, dt)
		else:
			_air_accelerate(wishdir, wishspeed, dt)
			_fly_move(dt, true)
		_categorize()
		_check_velocity()
		if not on_ground:
			velocity.y -= GRAVITY * dt * 0.5      # PM_FixupGravityVelocity
		else:
			velocity.y = 0.0
		_check_falling()

	_update_steps(dt)
	if global_position.y < -20.0:     # ramlat ur banan
		_respawn()
	_cur_center = _center()
	_cur_view = view_ofs


func _check_velocity() -> void:
	for a in 3:
		velocity[a] = clampf(velocity[a], -MAX_VELOCITY, MAX_VELOCITY)


# --- svep och kollision --------------------------------------------------

func _trace(from: Vector3, motion: Vector3) -> Trace:
	# Svep skrovet från "from" (fötterna) längs "motion".
	var tr := Trace.new()
	var ml := motion.length()
	if ml <= 0.0:
		tr.end = from
		return tr
	var col := KinematicCollision3D.new()
	if test_move(Transform3D(Basis(), from), motion, col, safe_margin, false, 4):
		tr.hit = true
		tr.end = from + col.get_travel()
		tr.fraction = clampf(1.0 - col.get_remainder().length() / ml, 0.0, 1.0)
		# Vid flera kontakter: ta den yta som står mest emot rörelsen.
		# Det ger golvets normal i stället för en kantnormal.
		var md := motion / ml
		var best := col.get_normal(0)
		for i in range(1, col.get_collision_count()):
			var n := col.get_normal(i)
			if n.dot(md) < best.dot(md):
				best = n
		tr.normal = best
	else:
		tr.end = from + motion
	return tr


func _clip_velocity(v: Vector3, n: Vector3, overbounce: float) -> Vector3:
	var out := v - n * (v.dot(n) * overbounce)
	for a in 3:
		if absf(out[a]) < STOP_EPSILON:
			out[a] = 0.0
	return out


func _fly_move(dt: float, air: bool) -> void:
	# PM_FlyMove: flytta, och glid längs de ytor man träffar.
	var time_left := dt
	var planes: Array[Vector3] = []
	var primal := velocity
	var original := velocity
	var all_fraction := 0.0
	for bump in 4:
		if velocity.length_squared() == 0.0:
			break
		var tr := _trace(global_position, velocity * time_left)
		all_fraction += tr.fraction
		if tr.fraction > 0.0 and tr.end.distance_squared_to(global_position) > 1e-8:
			global_position = tr.end
			original = velocity
			planes.clear()
		if not tr.hit:
			break
		time_left -= time_left * tr.fraction
		if planes.size() >= MAX_CLIP_PLANES:
			velocity = Vector3.ZERO
			break
		planes.append(tr.normal)
		if air:
			var nv := original
			for p in planes:
				nv = _clip_velocity(original, p, 1.0)
				if p.y > 0.7:
					original = nv
			velocity = nv
			original = nv
		else:
			var i := 0
			while i < planes.size():
				velocity = _clip_velocity(original, planes[i], 1.0)
				var j := 0
				while j < planes.size():
					if j != i and velocity.dot(planes[j]) < 0.0:
						break
					j += 1
				if j == planes.size():
					break
				i += 1
			if i == planes.size():
				# fast i en skåra mellan två ytor: följ skärningslinjen
				if planes.size() != 2:
					velocity = Vector3.ZERO
					break
				var dir := planes[0].cross(planes[1])
				velocity = dir * dir.dot(velocity)
		# vänd aldrig tillbaka mot startriktningen (förhindrar skakningar i hörn)
		if velocity.dot(primal) <= 0.0:
			velocity = Vector3.ZERO
			break
	if all_fraction == 0.0:
		velocity = Vector3.ZERO


func _categorize() -> void:
	# PM_CatagorizePosition: står vi på något inom 2 u under fötterna?
	if velocity.y > 180.0 * U:
		on_ground = false
		return
	var tr := _trace(global_position, Vector3(0, -2.0 * U, 0))
	on_ground = tr.hit and tr.normal.y >= 0.7
	if on_ground:
		global_position = tr.end


# --- marken ------------------------------------------------------------------

func _friction(dt: float) -> void:
	var speed := velocity.length()
	if speed < 0.1 * U:
		return
	var fr := FRICTION
	# Om framkanten är över ett stup (minst 34 u ner) blir friktionen dubbel.
	var ahead := Vector3(velocity.x, 0, velocity.z) / speed * 16.0 * U
	var start := global_position + ahead - Vector3(0, _shape.size.y * 0.5, 0)
	if _hull_drop_clear(start, 34.0 * U):
		fr *= EDGE_FRICTION
	var control := maxf(speed, STOP_SPEED)
	var newspeed := maxf(speed - control * fr * dt, 0.0) / speed
	velocity *= newspeed


func _hull_drop_clear(feet: Vector3, drop: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.transform = Transform3D(Basis(), feet + Vector3(0, _shape.size.y * 0.5, 0))
	q.motion = Vector3(0, -drop, 0)
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(q, 1).is_empty():
		return false              # startar i något fast: inget stup
	var r := space.cast_motion(q)
	return r[0] >= 1.0 and r[1] >= 1.0


func _accelerate(wishdir: Vector3, wishspeed: float, accel: float, dt: float) -> void:
	var add := wishspeed - velocity.dot(wishdir)
	if add <= 0.0:
		return
	velocity += wishdir * minf(accel * dt * wishspeed, add)


func _air_accelerate(wishdir: Vector3, wishspeed: float, dt: float) -> void:
	# Farten man får LÄGGA TILL i styrriktningen är begränsad till 30 enheter,
	# men totalfarten är det inte. Det är det som ger air-strafing och surf.
	var add := minf(wishspeed, AIR_WISH_CAP) - velocity.dot(wishdir)
	if add <= 0.0:
		return
	velocity += wishdir * minf(AIR_ACCELERATE * wishspeed * dt, add)


func _walk_move(wishdir: Vector3, wishspeed: float, dt: float) -> void:
	if jump_fatigue_enabled and fatigue > 0.0:
		var ratio := (100.0 - fatigue * 0.001 * 19.0) * 0.01
		velocity.x *= ratio
		velocity.z *= ratio
	_accelerate(wishdir, wishspeed, ACCELERATE, dt)
	velocity.y = 0.0
	if velocity.length() < 1.0 * U:
		velocity = Vector3.ZERO
		return
	var tr := _trace(global_position, velocity * dt)
	if not tr.hit:
		global_position = tr.end
		return
	# Prova både att glida längs hindret och att kliva upp 18 u; ta det
	# som kommer längst.
	var original := global_position
	var original_vel := velocity
	_fly_move(dt, false)
	var down := global_position
	var down_vel := velocity
	global_position = original
	velocity = original_vel
	global_position = _trace(global_position, Vector3(0, STEP_HEIGHT, 0)).end
	_fly_move(dt, false)
	tr = _trace(global_position, Vector3(0, -STEP_HEIGHT, 0))
	if not tr.hit or tr.normal.y < 0.7:
		global_position = down
		velocity = down_vel
		return
	global_position = tr.end
	var up := global_position
	var downdist := Vector2(down.x - original.x, down.z - original.z).length_squared()
	var updist := Vector2(up.x - original.x, up.z - original.z).length_squared()
	if downdist > updist:
		global_position = down
		velocity = down_vel
	else:
		velocity.y = down_vel.y


# --- hopp, fall och duck -----------------------------------------------------

func _jump(dt: float) -> void:
	if not on_ground:
		_old_jump = true          # trycket i luften förbrukas
		return
	if _old_jump and not auto_bhop:
		return                    # knappen måste släppas mellan hoppen
	if in_duck and ducked:
		return
	on_ground = false
	if bhop_cap_enabled:
		_prevent_mega_bhop()
	velocity.y = JUMP_SPEED
	if jump_fatigue_enabled:
		if fatigue > 0.0:
			velocity.y *= (100.0 - fatigue * 0.001 * 19.0) * 0.01
		fatigue = JUMP_FATIGUE_MS
	velocity.y -= GRAVITY * dt * 0.5   # PM_Jump avslutar med PM_FixupGravityVelocity
	_old_jump = true
	_play_step(1.0)                    # hoppet hörs


## PM_UpdateStepSound: steg när man springer, tyst när man smyger eller duckar
## (under 150 u/s), se footsteps.gd.
func _update_steps(dt: float) -> void:
	_step_ms = maxf(_step_ms - dt * 1000.0, 0.0)
	if _step_ms > 0.0 or not (on_ground or on_ladder):
		return
	var r: Array = FOOTSTEPS.step_rule(velocity.length() / U, on_ladder)
	if r[1] <= 0.0:
		return
	_step_ms = r[0] + (100.0 if ducked and not on_ladder else 0.0)
	_play_step(r[1], "ladder" if on_ladder else "")


func _play_step(vol: float, surface := "") -> void:
	if surface == "":
		surface = FOOTSTEPS.surface_at(get_world_3d().direct_space_state, global_position, [get_rid()])
	_step_player.stream = FOOTSTEPS.stream(surface)
	_step_player.volume_db = FOOTSTEPS.volume_db(vol)
	_step_player.pitch_scale = randf_range(0.95, 1.05)
	_step_player.play()
	steps_played += 1


func _prevent_mega_bhop() -> void:
	var cap := BHOP_CAP_FACTOR * max_speed
	var spd := velocity.length()
	if spd > cap:
		velocity *= (cap / spd) * 0.8


func _check_falling() -> void:
	# PM_CheckFalling: en hård landning hörs (PLAYER_FALL_PUNCH_THRESHOLD 350 u/s)
	if on_ground and fall_velocity >= 350.0:
		_play_step(1.0 if fall_velocity > SAFE_FALL_SPEED else 0.85)
	if on_ground and fall_velocity > SAFE_FALL_SPEED:
		var dmg := (fall_velocity - SAFE_FALL_SPEED) * (100.0 / (FATAL_FALL_SPEED - SAFE_FALL_SPEED)) * FALL_DAMAGE_SCALE
		take_damage(dmg)
		fell.emit(dmg)
	if on_ground:
		fall_velocity = 0.0


## attacker är spelarens id online (0 för fall), head om det var ett huvudskott.
func take_damage(amount: float, attacker := 0, head := false) -> void:
	if dead:
		return
	last_damage = amount
	health -= int(amount)
	if attacker != 0:
		punch.x -= minf(amount * 0.05, 3.0)   # knycken när man blir träffad
	if health <= 0:
		health = 0
		deaths += 1
		dead = true
		_dead_left = DEAD_TIME
		_dead_t = 0.0
		velocity = Vector3.ZERO
		weapon.visible = false
		died.emit(attacker, head)


func _respawn() -> void:
	var was_dead := dead
	if pick_spawn.is_valid():
		pick_spawn.call()
	global_position = spawn_pos
	yaw = spawn_yaw
	pitch = 0.0
	reset_state()
	if was_dead:
		respawned.emit()


func _spline(v: float) -> float:
	v = clampf(v, 0.0, 1.0)
	return 3.0 * v * v - 2.0 * v * v * v


func _duck() -> void:
	# PM_Duck. På marken tar det 0,4 s att gå ner; i luften sker det direkt
	# och fötterna dras upp (duck-jump).
	var pressed := cmd_duck and not _old_duck
	_old_duck = cmd_duck
	if not (cmd_duck or in_duck or ducked):
		return
	if cmd_duck:
		if pressed and not ducked:
			duck_time = 1000.0
			in_duck = true
		if in_duck:
			if duck_time / 1000.0 <= 1.0 - TIME_TO_DUCK or not on_ground:
				_finish_duck()
			else:
				var f := _spline((1.0 - duck_time / 1000.0) / TIME_TO_DUCK)
				var more := (STAND_HEIGHT - DUCK_HEIGHT) * 0.5
				view_ofs = (DUCK_VIEW - more) * f + STAND_VIEW * (1.0 - f)
	else:
		_unduck()


func _finish_duck() -> void:
	in_duck = false
	ducked = true
	view_ofs = DUCK_VIEW
	_set_hull(DUCK_HEIGHT)
	if on_ground:
		_categorize()             # fötterna står kvar
	else:
		# mitten står kvar, alltså åker fötterna upp 18 u
		global_position.y += (STAND_HEIGHT - DUCK_HEIGHT) * 0.5


func _unduck() -> void:
	# PM_UnDuck. Mitten flyttas 18 u upp om man står på marken. Släpper man
	# innan duckningen hunnit klart står skrovet fortfarande upprätt, så då
	# lyfts hela spelaren 18 u: det är ducktap.
	var new_center := _center().y
	if on_ground:
		new_center += (STAND_HEIGHT - DUCK_HEIGHT) * 0.5
	var feet := Vector3(global_position.x, new_center - STAND_HEIGHT * 0.5, global_position.z)
	if not _has_room(feet, STAND_HEIGHT):
		return
	ducked = false
	in_duck = false
	duck_time = 0.0
	view_ofs = STAND_VIEW
	_set_hull(STAND_HEIGHT)
	global_position = feet
	_categorize()


func _has_room(feet: Vector3, h: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(HULL_WIDTH - 0.02, h - 0.04, HULL_WIDTH - 0.02)
	q.shape = b
	q.transform = Transform3D(Basis(), feet + Vector3(0, h * 0.5 + 0.01, 0))
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


# --- stegar -----------------------------------------------------------------

func _find_ladder() -> Area3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.transform = Transform3D(Basis(), _center())
	q.collide_with_areas = true
	q.collide_with_bodies = false
	for r in get_world_3d().direct_space_state.intersect_shape(q, 4):
		var c = r["collider"]
		if c is Area3D and c.has_meta("ladder_normal"):
			return c
	return null


func _ladder_move(ladder: Area3D) -> bool:
	# PM_LadderMove. Returnerar false om man hoppar av.
	var n: Vector3 = ladder.get_meta("ladder_normal")
	var q := PhysicsPointQueryParameters3D.new()
	q.position = global_position - Vector3(0, U, 0)
	q.exclude = [get_rid()]
	var on_floor := not get_world_3d().direct_space_state.intersect_point(q, 1).is_empty()
	var speed := MAX_CLIMB_SPEED
	if ducked:
		speed *= DUCK_SCALE
	if cmd_jump:
		velocity = n * LADDER_JUMP_SPEED
		return false
	var fwd := signf(cmd_forward) * speed
	var right := signf(cmd_side) * speed
	if fwd == 0.0 and right == 0.0:
		velocity = Vector3.ZERO
		return true
	var b := Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0))
	var v := -b.z * fwd + b.x * right
	var perp := Vector3.UP.cross(n).normalized()
	var into := v.dot(n)
	var lateral := v - n * into
	velocity = lateral - n.cross(perp) * into
	if on_floor and into > 0.0:
		velocity += n * MAX_CLIMB_SPEED
	return true


# --- vy ----------------------------------------------------------------------

func _decay_punch(dt: float) -> void:
	var l := punch.length()
	if l <= 0.0:
		return
	var nl: float = max(l - (10.0 + l * 0.5) * dt, 0.0)
	punch *= nl / l


func _process(dt: float) -> void:
	var f := Engine.get_physics_interpolation_fraction()
	var c := _prev_center.lerp(_cur_center, f)
	# Trappsteg: kameran glider upp med högst 150 u/s (som V_CalcRefdef).
	if on_ground and c.y - _old_z > 0.0:
		_old_z = minf(_old_z + dt * 150.0 * U, c.y)
		if c.y - _old_z > STEP_HEIGHT:
			_old_z = c.y - STEP_HEIGHT
		c.y = _old_z
	else:
		_old_z = c.y
	if dead:
		# vyn faller snabbt ner mot golvet och lutar åt sidan
		_dead_t = minf(_dead_t + dt / 0.3, 1.0)
		var e := _dead_t * _dead_t
		camera.global_position = c + Vector3(0, lerpf(_cur_view, DEAD_VIEW, e), 0)
		camera.rotation = Vector3(deg_to_rad(pitch), deg_to_rad(yaw), deg_to_rad(DEAD_ROLL * e))
		return
	_calc_bob(dt)
	camera.global_position = c + Vector3(0, lerpf(_prev_view, _cur_view, f) + bob * U, 0)
	camera.rotation = Vector3(deg_to_rad(pitch + punch.x), deg_to_rad(yaw + punch.y), 0)


func _calc_bob(dt: float) -> void:
	# V_CalcBob med standardvärdena cl_bob 0.01, cl_bobcycle 0.8, cl_bobup 0.5.
	# Gungningen står still i luften.
	if not on_ground:
		return
	_bob_time += dt
	var cycle := fmod(_bob_time, 0.8) / 0.8
	if cycle < 0.5:
		cycle = PI * cycle / 0.5
	else:
		cycle = PI + PI * (cycle - 0.5) / 0.5
	var b := speed_units() * 0.01
	bob = clampf(b * 0.3 + b * 0.7 * sin(cycle), -7.0, 4.0)


# --- hjälpfunktioner för vapen och HUD ---

func eye_position() -> Vector3:
	return _center() + Vector3(0, view_ofs, 0)


func aim_basis() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(pitch + punch.x), deg_to_rad(yaw + punch.y), 0))


func speed_units() -> float:
	return Vector2(velocity.x, velocity.z).length() / U
