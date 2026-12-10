extends CanvasLayer
## Startskärmen i samma stil som podfish.app: mörk bakgrund, limegrön
## fiskkontur, val av bana och en START-knapp som en pill.

signal start_pressed(map_index: int)
signal profile_pressed
signal join_pressed(address: String)

const BG := Color("#272727")
const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const DIM := Color("#A7A7A4")
const LINE := Color("#3C3C3A")
const MAPS := ["Aim", "Testbana"]

var selected := 0
var _map_buttons: Array[Button] = []
var _start: Button
var _name_label: Label
var blocked := false            # profilen är öppen: tangenterna går till den
var _addr: LineEdit
var _join_btn: Button
var _status: Label


func _ready() -> void:
	layer = 10
	var names := PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"])
	var regular := SystemFont.new()
	regular.font_names = names
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	var spaced := FontVariation.new()      # versaler med luft, som knappen på podfish.app
	spaced.base_font = bold
	spaced.spacing_glyph = 2
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Roboto Mono", "monospace"])

	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 44)
	center.add_child(box)

	box.add_child(FishLogo.new(LIME))

	# val av bana: två pills, den valda har limegrön kant och text
	var pick := VBoxContainer.new()
	pick.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.text = "BANA"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", spaced)
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", DIM)
	pick.add_child(label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	for i in MAPS.size():
		var b := Button.new()
		b.text = MAPS[i]
		b.custom_minimum_size = Vector2(112, 36)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", bold)
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_select.bind(i))
		row.add_child(b)
		_map_buttons.append(b)
	pick.add_child(row)
	box.add_child(pick)

	_start = Button.new()
	_start.text = "START"
	_start.custom_minimum_size = Vector2(236, 44)
	_start.add_theme_font_override("font", spaced)
	_start.add_theme_font_size_override("font_size", 15)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_start.add_theme_color_override(state, BG)
	_start.add_theme_stylebox_override("normal", _pill(LIME, LIME, 0))
	_start.add_theme_stylebox_override("hover", _pill(LIME.lightened(0.12), LIME, 0))
	_start.add_theme_stylebox_override("pressed", _pill(LIME.darkened(0.1), LIME, 0))
	_start.add_theme_stylebox_override("focus", StyleBoxEmpty.new())   # Enter fungerar ändå
	_start.pressed.connect(func() -> void: start_pressed.emit(selected))
	var start_row := CenterContainer.new()
	start_row.add_child(_start)
	box.add_child(start_row)

	# spela mot andra: serverns adress och ANSLUT
	var online := VBoxContainer.new()
	online.add_theme_constant_override("separation", 10)
	var olabel := Label.new()
	olabel.text = "ONLINE"
	olabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	olabel.add_theme_font_override("font", spaced)
	olabel.add_theme_font_size_override("font_size", 13)
	olabel.add_theme_color_override("font_color", DIM)
	online.add_child(olabel)
	var orow := HBoxContainer.new()
	orow.alignment = BoxContainer.ALIGNMENT_CENTER
	orow.add_theme_constant_override("separation", 12)
	_addr = LineEdit.new()
	_addr.placeholder_text = "serverns adress"
	_addr.custom_minimum_size = Vector2(236, 36)
	_addr.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_addr.add_theme_font_override("font", regular)
	_addr.add_theme_font_size_override("font_size", 14)
	_addr.add_theme_color_override("font_color", TEXT)
	_addr.add_theme_color_override("font_placeholder_color", DIM.darkened(0.3))
	_addr.add_theme_color_override("caret_color", LIME)
	_addr.add_theme_stylebox_override("normal", _pill(Color(0, 0, 0, 0), LINE, 2))
	_addr.add_theme_stylebox_override("focus", _pill(Color(0, 0, 0, 0), LIME, 2))
	_addr.text_submitted.connect(func(_t: String) -> void: _join())
	orow.add_child(_addr)
	_join_btn = Button.new()
	_join_btn.text = "Anslut"
	_join_btn.custom_minimum_size = Vector2(112, 36)
	_join_btn.focus_mode = Control.FOCUS_NONE
	_join_btn.add_theme_font_override("font", bold)
	_join_btn.add_theme_font_size_override("font_size", 14)
	for state in ["font_color", "font_pressed_color"]:
		_join_btn.add_theme_color_override(state, LIME)
	_join_btn.add_theme_color_override("font_hover_color", TEXT)
	_join_btn.add_theme_stylebox_override("normal", _pill(Color(0, 0, 0, 0), LIME, 2))
	_join_btn.add_theme_stylebox_override("hover", _pill(Color(0, 0, 0, 0), LIME, 2))
	_join_btn.add_theme_stylebox_override("pressed", _pill(Color(0, 0, 0, 0), LIME, 2))
	_join_btn.add_theme_stylebox_override("disabled", _pill(Color(0, 0, 0, 0), LINE, 2))
	_join_btn.pressed.connect(_join)
	orow.add_child(_join_btn)
	online.add_child(orow)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_override("font", regular)
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", DIM)
	_status.custom_minimum_size = Vector2(0, 18)
	online.add_child(_status)
	box.add_child(online)


	# profil uppe till höger: namnet och en rund ikon man klickar på
	var corner := HBoxContainer.new()
	corner.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	corner.offset_left = -420
	corner.offset_right = -28
	corner.offset_top = 24
	corner.offset_bottom = 68
	corner.add_theme_constant_override("separation", 12)
	corner.alignment = BoxContainer.ALIGNMENT_END
	_name_label = Label.new()
	_name_label.add_theme_font_override("font", bold)
	_name_label.add_theme_font_size_override("font_size", 14)
	_name_label.add_theme_color_override("font_color", DIM)
	_name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	corner.add_child(_name_label)
	var icon := ProfileIcon.new()
	icon.pressed.connect(func() -> void: profile_pressed.emit())
	corner.add_child(icon)
	add_child(corner)

	_select(0)


func _join() -> void:
	if _start.disabled or _addr.text.strip_edges() == "":
		return
	_addr.release_focus()
	join_pressed.emit(_addr.text.strip_edges())


func set_address(a: String) -> void:
	_addr.text = a


func get_address() -> String:
	return _addr.text.strip_edges()


## Text under adressfältet. Röd vid fel.
func set_status(text: String, error := false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", Color("#E36E6E") if error else DIM)


func set_joining(on: bool) -> void:
	_join_btn.disabled = on
	_start.disabled = on


## Medan webbläsaren förbereder grafiken går det inte att starta.
func set_loading(on: bool) -> void:
	_start.disabled = on
	_start.text = "LADDAR …" if on else "START"
	_start.add_theme_stylebox_override("disabled", _pill(LINE, LINE, 0))
	_start.add_theme_color_override("font_disabled_color", TEXT)


func open(map_index: int) -> void:
	_select(map_index)
	show()
	_start.grab_focus()


func _select(i: int) -> void:
	selected = clampi(i, 0, MAPS.size() - 1)
	for k in _map_buttons.size():
		var b := _map_buttons[k]
		var on := k == selected
		var col := LIME if on else DIM
		for state in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(state, col if state != "font_hover_color" or on else TEXT)
		b.add_theme_stylebox_override("normal", _pill(Color(0, 0, 0, 0), LIME if on else LINE, 2))
		b.add_theme_stylebox_override("hover", _pill(Color(0, 0, 0, 0), LIME, 2))
		b.add_theme_stylebox_override("pressed", _pill(Color(0, 0, 0, 0), LIME, 2))


func _pill(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(999)
	s.anti_aliasing = true
	s.content_margin_left = 18
	s.content_margin_right = 18
	return s


func _input(event: InputEvent) -> void:
	if not visible or blocked:
		return
	if _addr.has_focus():
		return                     # man skriver en adress
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_LEFT, KEY_A:
				_select(selected - 1)
				get_viewport().set_input_as_handled()
			KEY_RIGHT, KEY_D:
				_select(selected + 1)
				get_viewport().set_input_as_handled()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if _start.disabled:
					return
				start_pressed.emit(selected)
				get_viewport().set_input_as_handled()


class FishLogo extends Control:
	## Loggan ritad i kod (samma kurvor som logo.svg), så den blir skarp i
	## alla storlekar och inte behöver importeras som bild.
	var color: Color
	var pts := PackedVector2Array()

	func _init(c: Color) -> void:
		color = c
		custom_minimum_size = Vector2(330, 326)
		# Mjuk kontur runt prickfisken (podfish/flashfish), samma kurvor som
		# logo.svg: rund droppkropp, midja och rak stjärt.
		var V := func(x: float, y: float) -> Vector2: return Vector2(x, y)
		_cubic(V.call(73, 256), V.call(73, 150), V.call(140, 75), V.call(196, 75))
		_cubic(V.call(196, 75), V.call(262, 75), V.call(318, 186), V.call(357, 224))
		_line(V.call(357, 224), V.call(439, 87))
		_line(V.call(439, 87), V.call(439, 425))
		_line(V.call(439, 425), V.call(357, 288))
		_cubic(V.call(357, 288), V.call(318, 326), V.call(262, 437), V.call(196, 437))
		_cubic(V.call(196, 437), V.call(140, 437), V.call(73, 362), V.call(73, 256))

	func _line(a: Vector2, b: Vector2) -> void:
		for i in 12:
			pts.append(a.lerp(b, i / 12.0))

	func _cubic(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> void:
		for i in 24:
			var t := i / 24.0
			var u := 1.0 - t
			pts.append(a * u * u * u + b * 3.0 * u * u * t + c * 3.0 * u * t * t + d * t * t * t)

	func _draw() -> void:
		# fisken inklusive streck är 378 x 374 i loggans koordinater
		var s := minf(size.x / 378.0, size.y / 374.0)
		var off := size * 0.5 - Vector2(256, 256) * s
		var tp := PackedVector2Array()
		for p in pts:
			tp.append(off + p * s)
		var w := 12.0 * s
		# Få ritanrop (viktigt i webbläsaren): den mjuka kroppen är en enda
		# polyline, stjärten tre raka streck, och de fyra hörnen får runda
		# leder som stroke-linejoin="round" i SVG:n.
		# pts: kurva 0..47, streck 48..83, kurva 84..131 (se _init).
		var body := PackedVector2Array()
		for i in range(84, 132):
			body.append(tp[i])
		for i in range(0, 48):
			body.append(tp[i])
		body.append(tp[48])
		draw_polyline(body, color, w, true)
		var corners := [tp[48], tp[60], tp[72], tp[84]]
		for i in 3:
			draw_line(corners[i], corners[i + 1], color, w, true)
		for c in corners:
			draw_circle(c, w * 0.5, color, true, -1.0, true)


func set_player_name(n: String) -> void:
	_name_label.text = n


class ProfileIcon extends Button:
	## Rund knapp med en enkel figur (huvud och axlar), lime när man pekar.
	func _init() -> void:
		custom_minimum_size = Vector2(44, 44)
		focus_mode = Control.FOCUS_NONE
		flat = true
		tooltip_text = "Profil: namn, känslighet och sikte"
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var c := Color("#D2E36E") if is_hovered() else Color("#A7A7A4")
		var m := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 1.5
		draw_arc(m, r, 0.0, TAU, 64, c, 2.0, true)
		draw_arc(m + Vector2(0, -5), 5.5, 0.0, TAU, 32, c, 2.0, true)
		# axlarna: en båge som klipps av cirkeln nedtill
		draw_arc(m + Vector2(0, 15), 11.0, PI * 1.12, PI * 1.88, 24, c, 2.0, true)
