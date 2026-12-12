extends CanvasLayer
## Pekstyrning för mobil och platta i webbläsaren (det finns ingen app), i samma stil som
## startskärmen (menu.gd):
##
## - Vänster del av skärmen: en spak som dyker upp där tummen sätts ner. Dras den långt springer
##   man, en kort bit går man saktare, som med en analog spak.
## - Resten av skärmen: dra för att titta. Skjutknappen går också att dra med, så att man kan
##   sikta medan man skjuter.
## - Knappar: skjut, hoppa, ducka (växlar), ladda om och byt vapen, och uppe i mitten paus och
##   poängtavlan (hålls in).
##
## Allt mäts i CSS-pixlar (main.gd skalar gränssnittet), så knapparna blir lika stora för tummen på
## alla skärmar. player._read_input() läser av spaken och knapparna varje fysiksteg.

signal pause_pressed

const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const BG := Color("#272727")

const STICK_R := 60.0          # hur långt spaken kan dras
const STICK_FULL := 0.7        # så här långt ut (andel av STICK_R) springer man fullt
const STICK_DEAD := 0.12
const STICK_ZONE := 0.45       # spaken tar fingrar som sätts ner i den vänstra delen av skärmen
const LOOK_DEG := 0.22         # grader per CSS-pixel vid känslighet 3 (1.6:s standard)
const SLOP := 10.0             # knapparna tar emot lite utanför ringen

var active := false            # pekläge: mobil eller platta, eller när någon rört vid skärmen
var shown := false             # main: knapparna syns och tar emot fingrar medan man spelar
var player

# det spelaren läser av
var move := Vector2.ZERO       # x höger, y framåt, längd 0..1
var fire := false
var duck := false              # växlar vid varje tryck
var scores := false            # poängtavlan medan knappen hålls in
var _fire_tap := false
var _jump_tap := false
var _reload_held := false
var _reload_tap := false
var _switch_tap := false

var _fingers := {}             # fingrets index -> {"role": String, "pos": Vector2}
var _stick_base := Vector2.ZERO
var _stick_tip := Vector2.ZERO
var _c: Control


func _ready() -> void:
	layer = 4                  # över HUD:en, under chatten och menyerna
	_c = Control.new()
	_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_c)
	_c.draw.connect(_draw_controls)
	# testverktyg: --touch slår på pekläget även på datorn
	active = is_touch_device() or "--touch" in OS.get_cmdline_user_args()


## Mobil eller platta i webbläsaren (det finns ingen app). iPad-Safari säger att den är en Mac,
## så där räknas en Mac med pekskärm.
static func is_touch_device() -> bool:
	if OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return true
	return OS.has_feature("web_macos") and DisplayServer.is_touchscreen_available()


func _process(_dt: float) -> void:
	if not shown and not _fingers.is_empty():
		_release_all()
	_c.visible = shown
	if shown:
		_c.queue_redraw()


func _input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) and OS.has_feature("web"):
		active = true          # t.ex. en dator med pekskärm i webbläsaren
	elif event is InputEventKey and event.pressed and shown \
			and event.physical_keycode in [KEY_W, KEY_A, KEY_S, KEY_D]:
		active = false         # ett riktigt tangentbord: tillbaka till mus och tangenter
		_release_all()
		return
	if not shown:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
		get_viewport().set_input_as_handled()


# --- det player._read_input() hämtar: ett tryck räknas även om fingret hann släppa före fysiksteget ---

func take_fire() -> bool:
	var f := fire or _fire_tap
	_fire_tap = false
	return f


func take_jump() -> bool:
	var j := _jump_tap
	_jump_tap = false
	return j


func take_reload() -> bool:
	var r := _reload_held or _reload_tap
	_reload_tap = false
	return r


func take_switch() -> bool:
	var s := _switch_tap
	_switch_tap = false
	return s


# --- fingrarna ---

func _press(i: int, p: Vector2) -> void:
	var hit := _button_at(p)
	if hit != "":
		_fingers[i] = {"role": hit, "pos": p}
		match hit:
			"fire":
				fire = true
				_fire_tap = true
			"jump":
				_jump_tap = true
			"duck":
				duck = not duck
			"reload":
				_reload_held = true
				_reload_tap = true
			"switch":
				_switch_tap = true
			"pause":
				pause_pressed.emit()
			"scores":
				scores = true
	elif p.x < _c.size.x * STICK_ZONE and not _has_role("stick"):
		_fingers[i] = {"role": "stick", "pos": p}
		_stick_base = p
		_stick_tip = p
		_update_move()
	else:
		_fingers[i] = {"role": "look", "pos": p}


## event.relative går inte att lita på i webbläsaren: Godot jämför fingret med platsen som senast
## låg på samma plats i webbläsarens lista över fingrar som rört sig, och när två fingrar rör sig
## om vartannat (skjuta och titta, gå och titta) är det det andra fingret. Då blev det ett hopp på
## hundratals pixlar. Därför räknas förflyttningen här från fingrets egen förra plats.
func _drag(i: int, p: Vector2) -> void:
	if not _fingers.has(i):
		return
	var f: Dictionary = _fingers[i]
	var rel: Vector2 = p - f.pos
	f.pos = p
	match f.role:
		"stick":
			_stick_tip = p
			var d := p - _stick_base
			if d.length() > STICK_R:     # basen följer med, så att man kan vända direkt
				_stick_base = p - d.normalized() * STICK_R
			_update_move()
		"look", "fire":
			_look(rel)


func _release(i: int) -> void:
	if not _fingers.has(i):
		return
	var role: String = _fingers[i].role
	_fingers.erase(i)
	match role:
		"stick":
			move = Vector2.ZERO
		"fire":
			fire = false
		"reload":
			_reload_held = false
		"scores":
			scores = false


func _release_all() -> void:
	for i in _fingers.keys():
		_release(i)


func _has_role(role: String) -> bool:
	for f in _fingers.values():
		if f.role == role:
			return true
	return false


func _update_move() -> void:
	var d := (_stick_tip - _stick_base) / STICK_R
	var l := d.length()
	if l < STICK_DEAD:
		move = Vector2.ZERO
	else:
		move = Vector2(d.x, -d.y).normalized() * minf(1.0, l / STICK_FULL)


func _look(rel: Vector2) -> void:
	if player == null:
		return
	var k: float = LOOK_DEG * player.sensitivity / 3.0
	player.yaw -= rel.x * k
	player.pitch = clampf(player.pitch - rel.y * k, -89.0, 89.0)


# --- knapparna: namn -> [mitt, radie], räknat från hörnet nere till höger där tummen vilar ---

func _buttons() -> Dictionary:
	var vs := _c.size
	var m := 22.0
	var f := Vector2(vs.x - m - 58.0, vs.y - m - 58.0)
	return {
		"fire": [f, 46.0],
		"jump": [f + Vector2(4.0, -112.0), 30.0],
		"duck": [f + Vector2(-112.0, 8.0), 30.0],
		"reload": [f + Vector2(-90.0, -86.0), 26.0],
		"switch": [f + Vector2(6.0, -188.0), 26.0],
		"pause": [Vector2(vs.x * 0.5 - 28.0, 38.0), 22.0],
		"scores": [Vector2(vs.x * 0.5 + 28.0, 38.0), 22.0],
	}


func _button_at(p: Vector2) -> String:
	var b := _buttons()
	for name: String in b:
		if p.distance_to(b[name][0]) <= b[name][1] + SLOP:
			return name
	return ""


# --- ritningen ---

func _draw_controls() -> void:
	var held := {}
	for f in _fingers.values():
		held[f.role] = true
	# spaken: där tummen är, annars en svag ring där den brukar vara
	if held.has("stick"):
		_c.draw_circle(_stick_base, STICK_R, Color(BG, 0.35), true, -1.0, true)
		_c.draw_arc(_stick_base, STICK_R, 0.0, TAU, 64, Color(TEXT, 0.35), 1.5, true)
		var tip := _stick_base + (_stick_tip - _stick_base).limit_length(STICK_R)
		_c.draw_circle(tip, 26.0, Color(LIME, 0.55), true, -1.0, true)
	else:
		var home := Vector2(22.0 + STICK_R + 14.0, _c.size.y - 22.0 - STICK_R - 14.0)
		_c.draw_arc(home, STICK_R, 0.0, TAU, 64, Color(TEXT, 0.18), 1.5, true)
		_c.draw_circle(home, 26.0, Color(TEXT, 0.12), true, -1.0, true)

	var b := _buttons()
	for name: String in b:
		var c: Vector2 = b[name][0]
		var r: float = b[name][1]
		var on: bool = held.has(name) or (name == "duck" and duck)
		var primary := name == "fire"
		_c.draw_circle(c, r, Color(LIME, 0.28) if on else Color(BG, 0.45), true, -1.0, true)
		_c.draw_arc(c, r, 0.0, TAU, 64, LIME if (on or primary) else Color(TEXT, 0.4),
			2.0 if primary else 1.5, true)
		_icon(name, c, r, LIME if (on or primary) else TEXT)


func _icon(name: String, c: Vector2, r: float, col: Color) -> void:
	var w := 2.0
	var u := r * 0.42                  # symbolens halva storlek
	match name:
		"fire":                        # sikte: en ring och fyra streck
			_c.draw_arc(c, u * 0.62, 0.0, TAU, 32, col, w, true)
			for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				_c.draw_line(c + d * u * 0.62, c + d * u * 1.15, col, w, true)
		"jump":                        # pil upp
			_c.draw_polyline(PackedVector2Array([c + Vector2(-u, u * 0.35), c + Vector2(0, -u * 0.55),
				c + Vector2(u, u * 0.35)]), col, w, true)
		"duck":                        # pil ner
			_c.draw_polyline(PackedVector2Array([c + Vector2(-u, -u * 0.35), c + Vector2(0, u * 0.55),
				c + Vector2(u, -u * 0.35)]), col, w, true)
		"reload":                      # en cirkelpil
			_c.draw_arc(c, u * 0.8, -PI * 0.35, PI * 1.25, 24, col, w, true)
			var tip := c + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * u * 0.8
			_c.draw_polyline(PackedVector2Array([tip + Vector2(-u * 0.55, -u * 0.1), tip,
				tip + Vector2(-u * 0.05, u * 0.55)]), col, w, true)
		"switch":                      # två pilar åt var sitt håll
			_c.draw_line(c + Vector2(-u, -u * 0.35), c + Vector2(u, -u * 0.35), col, w, true)
			_c.draw_polyline(PackedVector2Array([c + Vector2(u * 0.45, -u * 0.8), c + Vector2(u, -u * 0.35),
				c + Vector2(u * 0.45, u * 0.1)]), col, w, true)
			_c.draw_line(c + Vector2(u, u * 0.45), c + Vector2(-u, u * 0.45), col, w, true)
			_c.draw_polyline(PackedVector2Array([c + Vector2(-u * 0.45, 0.0), c + Vector2(-u, u * 0.45),
				c + Vector2(-u * 0.45, u * 0.9)]), col, w, true)
		"pause":                       # två streck
			_c.draw_line(c + Vector2(-u * 0.35, -u * 0.6), c + Vector2(-u * 0.35, u * 0.6), col, w, true)
			_c.draw_line(c + Vector2(u * 0.35, -u * 0.6), c + Vector2(u * 0.35, u * 0.6), col, w, true)
		"scores":                      # en lista
			for k in 3:
				var y := (k - 1) * u * 0.55
				_c.draw_line(c + Vector2(-u * 0.7, y), c + Vector2(u * 0.7, y), col, w, true)
