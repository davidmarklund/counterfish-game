extends CanvasLayer
## Profilen från startskärmen (ikonen uppe till höger): namn, muskänslighet
## och siktets färg. Samma stil som startskärmen. Färgerna är de fem som
## cl_crosshair_color erbjuder i 1.6.

signal changed(player_name: String, sensitivity: float, crosshair: int)
signal closed

const BG := Color("#272727")
const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const DIM := Color("#A7A7A4")
const LINE := Color("#3C3C3A")
const CROSSHAIRS := [
	["Grön", Color(0.2, 1.0, 0.2)],
	["Röd", Color(1.0, 0.2, 0.2)],
	["Blå", Color(0.25, 0.35, 1.0)],
	["Gul", Color(1.0, 1.0, 0.2)],
	["Ljusblå", Color(0.2, 1.0, 1.0)],
]
const MAX_NAME := 20

var crosshair := 0
var _name: LineEdit
var _slider: HSlider
var _value: Label
var _sens_label: Label
var _swatches: Array[Button] = []
var _preview: Control
var _color_label: Label


func _ready() -> void:
	layer = 11
	var names := PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"])
	var regular := SystemFont.new()
	regular.font_names = names
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	var spaced := FontVariation.new()
	spaced.base_font = bold
	spaced.spacing_glyph = 2
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Roboto Mono", "monospace"])

	var dim_bg := ColorRect.new()
	dim_bg.color = Color(0, 0, 0, 0.55)
	dim_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim_bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	var ps := StyleBoxFlat.new()
	ps.bg_color = BG
	ps.border_color = LINE
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(22)
	ps.anti_aliasing = true
	ps.content_margin_left = 40
	ps.content_margin_right = 40
	ps.content_margin_top = 34
	ps.content_margin_bottom = 36
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 26)
	panel.add_child(box)

	var title := Label.new()
	title.text = "PROFIL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", spaced)
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", TEXT)
	box.add_child(title)

	# namn
	var nbox := VBoxContainer.new()
	nbox.add_theme_constant_override("separation", 10)
	nbox.add_child(_label("NAMN", spaced))
	_name = LineEdit.new()
	_name.max_length = MAX_NAME
	_name.placeholder_text = "Skriv ditt namn"
	_name.custom_minimum_size = Vector2(340, 44)
	_name.add_theme_font_override("font", bold)
	_name.add_theme_font_size_override("font_size", 16)
	_name.add_theme_color_override("font_color", TEXT)
	_name.add_theme_color_override("font_placeholder_color", Color(DIM, 0.6))
	_name.add_theme_color_override("caret_color", LIME)
	_name.add_theme_color_override("selection_color", Color(LIME, 0.35))
	_name.add_theme_stylebox_override("normal", _pill(Color(0, 0, 0, 0), LINE, 2, 20))
	_name.add_theme_stylebox_override("focus", _pill(Color(0, 0, 0, 0), LIME, 2, 20))
	_name.text_changed.connect(func(_t: String) -> void: _emit())
	_name.text_submitted.connect(func(_t: String) -> void: _close())
	nbox.add_child(_name)
	box.add_child(nbox)

	# muskänslighet
	var sbox := VBoxContainer.new()
	sbox.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	var sl := _label("MUSKÄNSLIGHET", spaced)
	_sens_label = sl
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sl)
	_value = Label.new()
	_value.add_theme_font_override("font", mono)
	_value.add_theme_font_size_override("font_size", 15)
	_value.add_theme_color_override("font_color", LIME)
	head.add_child(_value)
	sbox.add_child(head)
	_slider = HSlider.new()
	_slider.min_value = 0.25
	_slider.max_value = 10.0
	_slider.step = 0.05
	_slider.custom_minimum_size = Vector2(340, 24)
	_slider.focus_mode = Control.FOCUS_NONE
	var track := StyleBoxFlat.new()
	track.bg_color = LINE
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var filled := track.duplicate()
	filled.bg_color = LIME
	_slider.add_theme_stylebox_override("slider", track)
	_slider.add_theme_stylebox_override("grabber_area", filled)
	_slider.add_theme_stylebox_override("grabber_area_highlight", filled)
	_slider.add_theme_icon_override("grabber", _circle(18, LIME))
	_slider.add_theme_icon_override("grabber_highlight", _circle(18, LIME.lightened(0.2)))
	_slider.value_changed.connect(func(v: float) -> void:
		_value.text = "%.2f" % v
		_emit())
	sbox.add_child(_slider)
	box.add_child(sbox)

	# siktets färg: fem runda knappar och en förhandsvisning av siktet
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 12)
	var chead := HBoxContainer.new()
	var cl := _label("SIKTE", spaced)
	cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chead.add_child(cl)
	_color_label = Label.new()
	_color_label.add_theme_font_override("font", mono)
	_color_label.add_theme_font_size_override("font_size", 15)
	_color_label.add_theme_color_override("font_color", LIME)
	chead.add_child(_color_label)
	cbox.add_child(chead)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 14)
	for i in CROSSHAIRS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(36, 36)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = CROSSHAIRS[i][0]
		b.pressed.connect(func() -> void:
			_pick(i)
			_emit())
		crow.add_child(b)
		_swatches.append(b)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crow.add_child(spacer)
	_preview = Control.new()
	_preview.custom_minimum_size = Vector2(52, 36)
	_preview.draw.connect(_draw_preview)
	crow.add_child(_preview)
	cbox.add_child(crow)
	box.add_child(cbox)

	var done := Button.new()
	done.text = "KLAR"
	done.custom_minimum_size = Vector2(340, 44)
	done.focus_mode = Control.FOCUS_NONE
	done.add_theme_font_override("font", spaced)
	done.add_theme_font_size_override("font_size", 14)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		done.add_theme_color_override(state, BG)
	done.add_theme_stylebox_override("normal", _pill(LIME, LIME, 0))
	done.add_theme_stylebox_override("hover", _pill(LIME.lightened(0.12), LIME, 0))
	done.add_theme_stylebox_override("pressed", _pill(LIME.darkened(0.1), LIME, 0))
	done.pressed.connect(_close)
	box.add_child(done)
	hide()


## touch: pekskärmen, där reglaget styr hur fort man tittar runt när man drar med fingret
func open(player_name: String, sensitivity: float, xhair: int, touch := false) -> void:
	_sens_label.text = "KÄNSLIGHET" if touch else "MUSKÄNSLIGHET"
	_name.text = player_name
	_slider.set_value_no_signal(sensitivity)
	_value.text = "%.2f" % sensitivity
	_pick(xhair)
	show()
	_name.grab_focus()
	_name.caret_column = _name.text.length()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	_name.release_focus()
	hide()
	closed.emit()


func _emit() -> void:
	changed.emit(_name.text.strip_edges(), _slider.value, crosshair)


func _pick(i: int) -> void:
	crosshair = clampi(i, 0, CROSSHAIRS.size() - 1)
	for k in _swatches.size():
		var c: Color = CROSSHAIRS[k][1]
		var on := k == crosshair
		var sb := _pill(c, TEXT if on else BG, 3 if on else 0)
		_swatches[k].add_theme_stylebox_override("normal", sb)
		_swatches[k].add_theme_stylebox_override("hover", _pill(c.lightened(0.15), TEXT if on else LINE, 3 if on else 2))
		_swatches[k].add_theme_stylebox_override("pressed", sb)
	_color_label.text = CROSSHAIRS[crosshair][0]
	_preview.queue_redraw()


func _draw_preview() -> void:
	# ett litet sikte i vald färg, på samma sätt som i spelet
	var c: Color = CROSSHAIRS[crosshair][1]
	var m := _preview.size * 0.5
	var gap := 5.0
	var ln := 9.0
	_preview.draw_rect(Rect2(m.x - gap - ln, m.y - 1, ln, 2), c)
	_preview.draw_rect(Rect2(m.x + gap, m.y - 1, ln, 2), c)
	_preview.draw_rect(Rect2(m.x - 1, m.y - gap - ln, 2, ln), c)
	_preview.draw_rect(Rect2(m.x - 1, m.y + gap, 2, ln), c)


func _label(text: String, font: Font) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", DIM)
	return l


func _pill(fill: Color, border: Color, width: int, margin := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(999)
	s.anti_aliasing = true
	s.content_margin_left = margin
	s.content_margin_right = margin
	return s


func _circle(d: int, col: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(col, clampf(r - dist, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
