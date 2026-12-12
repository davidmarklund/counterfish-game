extends CanvasLayer
## Menyn som Esc öppnar i spelet, i samma stil som startskärmen:
## muskänslighet och vägen tillbaka till huvudmenyn. Spelet fortsätter
## bakom (som i 1.6), men spelaren står still medan menyn är öppen.

signal resume_pressed
signal main_menu_pressed
signal sensitivity_changed(value: float)

const BG := Color("#272727")
const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const DIM := Color("#A7A7A4")
const LINE := Color("#3C3C3A")

var _slider: HSlider
var _value: Label
var _sens_label: Label
var _resume: Button


func _ready() -> void:
	layer = 9
	var names := PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"])
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	var spaced := FontVariation.new()
	spaced.base_font = bold
	spaced.spacing_glyph = 2
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Roboto Mono", "monospace"])

	var dim_bg := ColorRect.new()
	dim_bg.color = Color(0, 0, 0, 0.45)
	dim_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim_bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(BG, 0.97)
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
	title.text = "MENY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", spaced)
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", TEXT)
	box.add_child(title)

	# muskänslighet: etikett, reglage och värdet
	var sens := VBoxContainer.new()
	sens.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	var lab := Label.new()
	lab.text = "MUSKÄNSLIGHET"
	_sens_label = lab
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.add_theme_font_override("font", spaced)
	lab.add_theme_font_size_override("font_size", 12)
	lab.add_theme_color_override("font_color", DIM)
	head.add_child(lab)
	_value = Label.new()
	_value.add_theme_font_override("font", mono)
	_value.add_theme_font_size_override("font_size", 15)
	_value.add_theme_color_override("font_color", LIME)
	head.add_child(_value)
	sens.add_child(head)

	_slider = HSlider.new()
	_slider.min_value = 0.25
	_slider.max_value = 10.0
	_slider.step = 0.05
	_slider.custom_minimum_size = Vector2(320, 24)
	var track := StyleBoxFlat.new()
	track.bg_color = LINE
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var filled := StyleBoxFlat.new()
	filled.bg_color = LIME
	filled.set_corner_radius_all(3)
	filled.content_margin_top = 3
	filled.content_margin_bottom = 3
	_slider.add_theme_stylebox_override("slider", track)
	_slider.add_theme_stylebox_override("grabber_area", filled)
	_slider.add_theme_stylebox_override("grabber_area_highlight", filled)
	var knob := _circle(18, LIME)
	_slider.add_theme_icon_override("grabber", knob)
	_slider.add_theme_icon_override("grabber_highlight", _circle(18, LIME.lightened(0.2)))
	_slider.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_slider.value_changed.connect(_on_slider)
	sens.add_child(_slider)
	box.add_child(sens)

	# knappar
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	_resume = _button("FORTSÄTT", spaced, true)
	_resume.pressed.connect(func() -> void: resume_pressed.emit())
	buttons.add_child(_resume)
	var quit := _button("HUVUDMENY", spaced, false)
	quit.pressed.connect(func() -> void: main_menu_pressed.emit())
	buttons.add_child(quit)
	# i webbläsaren stänger man fliken i stället
	if not OS.has_feature("web"):
		var exit := _button("AVSLUTA", spaced, false)
		exit.pressed.connect(func() -> void: get_tree().quit())
		buttons.add_child(exit)
	box.add_child(buttons)
	hide()


## touch: pekskärmen, där reglaget styr hur fort man tittar runt när man drar med fingret
func open(sensitivity: float, touch := false) -> void:
	_sens_label.text = "KÄNSLIGHET" if touch else "MUSKÄNSLIGHET"
	_slider.set_value_no_signal(sensitivity)
	_value.text = "%.2f" % sensitivity
	show()


func _on_slider(v: float) -> void:
	_value.text = "%.2f" % v
	sensitivity_changed.emit(v)


func _button(text: String, font: Font, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 44)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 14)
	if primary:
		for state in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(state, BG)
		b.add_theme_stylebox_override("normal", _pill(LIME, LIME, 0))
		b.add_theme_stylebox_override("hover", _pill(LIME.lightened(0.12), LIME, 0))
		b.add_theme_stylebox_override("pressed", _pill(LIME.darkened(0.1), LIME, 0))
	else:
		b.add_theme_color_override("font_color", DIM)
		b.add_theme_color_override("font_hover_color", TEXT)
		b.add_theme_color_override("font_pressed_color", TEXT)
		b.add_theme_stylebox_override("normal", _pill(Color(0, 0, 0, 0), LINE, 2))
		b.add_theme_stylebox_override("hover", _pill(Color(0, 0, 0, 0), LIME, 2))
		b.add_theme_stylebox_override("pressed", _pill(Color(0, 0, 0, 0), LIME, 2))
	return b


func _pill(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(999)
	s.anti_aliasing = true
	return s


func _circle(d: int, col: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - dist, 0.0, 1.0)
			img.set_pixel(x, y, Color(col, a))
	return ImageTexture.create_from_image(img)
