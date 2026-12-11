extends CanvasLayer
## Startskärmen i samma stil som podfish.app: mörk bakgrund, limegrön
## fiskkontur och en SPELA ONLINE-knapp som en pill. Spelet finns bara online,
## på banan Aim, och det finns en server som alla hamnar på.

signal profile_pressed
signal join_pressed

const BG := Color("#272727")
const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const DIM := Color("#A7A7A4")
const LINE := Color("#3C3C3A")
const DOWNLOAD_URL := "https://pub-8419274469414b4a86e97ea758fc9c9b.r2.dev/counterfish.zip"
const VERSION_URL := "https://pub-8419274469414b4a86e97ea758fc9c9b.r2.dev/version.json"

var _start: Button
var _name_label: Label
var blocked := false            # profilen är öppen: tangenterna går till den
var _status: Label
var _regular: Font
var _bold: Font
var _spaced: Font
var _dialog: Control              # nedladdningsrutan (bara på webben)
var _dl_info: Label
var _dl_url := DOWNLOAD_URL
var _http: HTTPRequest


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
	_regular = regular
	_bold = bold
	_spaced = spaced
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

	_start = Button.new()
	_start.text = "SPELA"
	_start.custom_minimum_size = Vector2(236, 44)
	_start.add_theme_font_override("font", spaced)
	_start.add_theme_font_size_override("font_size", 15)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_start.add_theme_color_override(state, BG)
	_start.add_theme_stylebox_override("normal", _pill(LIME, LIME, 0))
	_start.add_theme_stylebox_override("hover", _pill(LIME.lightened(0.12), LIME, 0))
	_start.add_theme_stylebox_override("pressed", _pill(LIME.darkened(0.1), LIME, 0))
	_start.add_theme_stylebox_override("focus", StyleBoxEmpty.new())   # Enter fungerar ändå
	_start.add_theme_stylebox_override("disabled", _pill(LINE, LINE, 0))
	_start.add_theme_color_override("font_disabled_color", TEXT)
	_start.pressed.connect(_join)
	# under knappen: om servern är igång, eller vad som gick fel
	var online := VBoxContainer.new()
	online.add_theme_constant_override("separation", 14)
	var start_row := CenterContainer.new()
	start_row.add_child(_start)
	online.add_child(start_row)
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
	# på webben: en ikon som laddar ner exe-versionen (zip-filen)
	if OS.has_feature("web"):
		var dl := DownloadIcon.new()
		dl.pressed.connect(_open_download)
		corner.add_child(dl)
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


func _join() -> void:
	if _start.disabled:
		return
	join_pressed.emit()


## Text under SPELA ONLINE. Röd vid fel.
func set_status(text: String, error := false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", Color("#E36E6E") if error else DIM)


func set_joining(on: bool) -> void:
	_start.disabled = on
	_start.text = "ANSLUTER …" if on else "SPELA"


## Medan webbläsaren förbereder grafiken går det inte att ansluta.
func set_loading(on: bool) -> void:
	_start.disabled = on
	_start.text = "LADDAR …" if on else "SPELA"


func open() -> void:
	show()
	_start.grab_focus()


## Rutan som öppnas av nedladdningsikonen: filnamn, storlek och version
## (från version.json, som ligger bredvid zip-filen) och en LADDA NER-knapp.
func _open_download() -> void:
	if _dialog == null:
		_build_download()
	_dialog.show()
	_dl_info.text = "%s\nVersion %s" % [_dl_url.get_file(), _version()]
	_http.cancel_request()
	_http.request(VERSION_URL + "?t=%d" % Time.get_unix_time_from_system())


static func _version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


func _on_version(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return
	_dl_url = str(data.get("url", DOWNLOAD_URL))
	var lines := PackedStringArray([_dl_url.get_file()])
	if data.has("size"):
		lines.append(("%.1f MB" % (float(data["size"]) / 1000000.0)).replace(".", ","))
	lines.append("Version %s" % str(data.get("version", _version())))
	_dl_info.text = "\n".join(lines)


func _build_download() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 6.0
	add_child(_http)
	_http.request_completed.connect(_on_version)
	# mörk slöja över startskärmen; ett klick utanför rutan stänger den
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.55)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			veil.hide())
	add_child(veil)
	_dialog = veil
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)
	var panel := PanelContainer.new()
	var ps := StyleBoxFlat.new()
	ps.bg_color = BG
	ps.border_color = LINE
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(14)
	ps.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Ladda ner för Windows"
	title.add_theme_font_override("font", _bold)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", TEXT)
	box.add_child(title)
	_dl_info = Label.new()
	_dl_info.add_theme_font_override("font", _regular)
	_dl_info.add_theme_font_size_override("font_size", 14)
	_dl_info.add_theme_color_override("font_color", DIM)
	_dl_info.add_theme_constant_override("line_spacing", 4)
	box.add_child(_dl_info)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var dl_btn := _button("LADDA NER", true)
	# i samma fönster: zip-filen laddas ner utan att sidan lämnas, och
	# webbläsaren stoppar det inte som en popup
	dl_btn.pressed.connect(func() -> void:
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.location.href = '%s'" % _dl_url)
		else:
			OS.shell_open(_dl_url)
		veil.hide())
	row.add_child(dl_btn)
	var close := _button("STÄNG", false)
	close.pressed.connect(veil.hide)
	row.add_child(close)


func _button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _spaced)
	b.add_theme_font_size_override("font_size", 13)
	var fg := BG if primary else TEXT
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(state, fg)
	if primary:
		b.add_theme_stylebox_override("normal", _pill(LIME, LIME, 0))
		b.add_theme_stylebox_override("hover", _pill(LIME.lightened(0.12), LIME, 0))
		b.add_theme_stylebox_override("pressed", _pill(LIME.darkened(0.1), LIME, 0))
	else:
		b.add_theme_stylebox_override("normal", _pill(BG, LINE, 1))
		b.add_theme_stylebox_override("hover", _pill(BG, DIM, 1))
		b.add_theme_stylebox_override("pressed", _pill(LINE, DIM, 1))
	return b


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
	if _dialog and _dialog.visible:
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			_dialog.hide()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_join()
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



class DownloadIcon extends Button:
	## Rund knapp med en pil ner mot ett streck, lime när man pekar.
	func _init() -> void:
		custom_minimum_size = Vector2(44, 44)
		focus_mode = Control.FOCUS_NONE
		flat = true
		tooltip_text = "Ladda ner spelet för Windows (zip)"
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var c := Color("#D2E36E") if is_hovered() else Color("#A7A7A4")
		var m := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 1.5
		draw_arc(m, r, 0.0, TAU, 64, c, 2.0, true)
		draw_line(m + Vector2(0, -10), m + Vector2(0, 5), c, 2.0, true)
		draw_polyline(PackedVector2Array([m + Vector2(-6, -1), m + Vector2(0, 5), m + Vector2(6, -1)]), c, 2.0, true)
		draw_line(m + Vector2(-9, 10), m + Vector2(9, 10), c, 2.0, true)
