extends CanvasLayer
## Chatten nere till vänster, ovanför hälsan: meddelanden från spelarna och
## rader som "Anna gick med". Y öppnar en rad att skriva på, Enter skickar
## och Esc stänger. Raderna tonar bort efter en stund men syns igen medan
## man skriver.

signal sent(text: String)
signal closed

const BG := Color("#272727")
const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const DIM := Color("#A7A7A4")
const LINE := Color("#3C3C3A")
const TEAM_COLORS := {1: Color("#E8A85A"), 2: Color("#7FB6E8")}   # T och CT
const SHOW := 10.0       # så länge en rad syns
const FADE := 1.0        # sedan tonar den bort
const MAX_LINES := 8

var _box: VBoxContainer
var _edit: LineEdit
var _lines: Array = []   # [RichTextLabel, tid]
var top := false         # pekskärmen: raderna under hälsan uppe till vänster (main sätter det)
var _font: Font
var _bold: Font


func _ready() -> void:
	layer = 5
	var names := PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"])
	var regular := SystemFont.new()
	regular.font_names = names
	_font = regular
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	_bold = bold
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", 2)
	_box.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(_box)
	_edit = LineEdit.new()
	_edit.max_length = 100
	_edit.placeholder_text = "Skriv till alla …"
	_edit.add_theme_font_override("font", regular)
	_edit.add_theme_color_override("font_color", TEXT)
	_edit.add_theme_color_override("font_placeholder_color", DIM)
	_edit.add_theme_color_override("caret_color", LIME)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(BG, 0.85)
	st.border_color = LINE
	st.set_border_width_all(1)
	st.set_corner_radius_all(999)
	st.content_margin_left = 14
	st.content_margin_right = 14
	_edit.add_theme_stylebox_override("normal", st)
	_edit.add_theme_stylebox_override("focus", st)
	_edit.text_submitted.connect(_submit)
	_edit.hide()
	root.add_child(_edit)


func is_open() -> bool:
	return _edit.visible


func open() -> void:
	_edit.text = ""
	_edit.show()
	_edit.grab_focus()


func close() -> void:
	_edit.release_focus()
	_edit.hide()
	closed.emit()


func _submit(text: String) -> void:
	text = text.strip_edges()
	if text != "":
		sent.emit(text)
	close()


func _input(event: InputEvent) -> void:
	if _edit.visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


## Ett meddelande från en spelare: namnet i lagets färg, texten vit.
func add_chat(pname: String, team: int, text: String) -> void:
	var c: Color = TEAM_COLORS.get(team, DIM)
	_add("[b][color=#%s]%s[/color][/b]  %s" % [c.to_html(false), _esc(pname), _esc(text)])


## En händelse, som att någon gick med: nedtonad kursiv text.
func add_notice(text: String) -> void:
	_add("[i][color=#%s]%s[/color][/i]" % [DIM.to_html(false), _esc(text)])


func clear() -> void:
	for l in _lines:
		l[0].queue_free()
	_lines.clear()


static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _add(bb: String) -> void:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_override("normal_font", _font)
	r.add_theme_font_override("bold_font", _bold)
	r.add_theme_font_override("italics_font", _font)
	r.add_theme_color_override("default_color", TEXT)
	r.add_theme_constant_override("outline_size", 4)
	r.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	r.text = bb
	_box.add_child(r)
	_lines.append([r, Time.get_ticks_msec() / 1000.0])
	while _lines.size() > MAX_LINES:
		_lines.pop_front()[0].queue_free()


func _process(_dt: float) -> void:
	# samma skala som HUD:en: allt räknas mot 900 punkters höjd
	var vs := get_viewport().get_visible_rect().size
	var s := vs.y / 900.0
	var fs := int(maxf(14.0, 19.0 * s))
	var w := minf(560.0 * s, vs.x - 52.0 * s)
	var bottom := vs.y - 26.0 * s - 60.0 * s - 18.0 * s    # ovanför hälsan
	_edit.position = Vector2(26.0 * s, bottom - 36.0 * s)
	_edit.size = Vector2(w, 36.0 * s)
	_edit.add_theme_font_size_override("font_size", fs)
	var box_bottom := bottom - (46.0 * s if _edit.visible else 0.0)
	var h := _box.get_combined_minimum_size().y
	_box.size = Vector2(w, h)
	_box.position = Vector2(26.0 * s, box_bottom - h)
	if top:
		# pekläget: HUD:en ligger uppe, och nederkanten behövs för tummarna
		_box.position.y = 26.0 * s + 60.0 * s + 18.0 * s
	var now := Time.get_ticks_msec() / 1000.0
	for l in _lines:
		var r: RichTextLabel = l[0]
		for k in ["normal_font_size", "bold_font_size", "italics_font_size"]:
			r.add_theme_font_size_override(k, fs)
		var age: float = now - l[1]
		r.modulate.a = 1.0 if _edit.visible else clampf((SHOW + FADE - age) / FADE, 0.0, 1.0)
