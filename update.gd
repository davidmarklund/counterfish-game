extends CanvasLayer
## Kollar vid start om det finns en nyare version (version.json i samma
## bucket som zip-filen) och visar i så fall en ruta i startskärmens stil.
## Går det inte att nå filen händer ingenting.

const VERSION_URL := "https://pub-8419274469414b4a86e97ea758fc9c9b.r2.dev/version.json"

const BG := Color("#272727")
const LIME := Color("#D2E36E")
const TEXT := Color("#EFEEEA")
const DIM := Color("#A7A7A4")
const LINE := Color("#3C3C3A")

var _http: HTTPRequest
var _url := ""
var menu                         # startskärmen: tangenterna går hit medan rutan visas
var _buttons: Control
var _progress: ProgressBar
var _status: Label
var _dl: HTTPRequest
const ZIP_PATH := "user://update.zip"


func _ready() -> void:
	layer = 12
	_cleanup_old()
	hide()
	_http = HTTPRequest.new()
	_http.timeout = 6.0
	add_child(_http)
	_http.request_completed.connect(_on_done)
	# frågeparametern gör att vi inte får en gammal cachad kopia
	var url := VERSION_URL
	for a in OS.get_cmdline_user_args():     # för test: --update-url=http://...
		if a.begins_with("--update-url="):
			url = a.substr(13)
	_http.request(url + "?t=%d" % Time.get_unix_time_from_system())


static func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


static func is_newer(remote: String, local: String) -> bool:
	var a := remote.split(".")
	var b := local.split(".")
	for i in maxi(a.size(), b.size()):
		var x := int(a[i]) if i < a.size() else 0
		var y := int(b[i]) if i < b.size() else 0
		if x != y:
			return x > y
	return false


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY or not data.has("version"):
		return
	var remote := str(data["version"])
	if not is_newer(remote, current_version()):
		return
	_url = str(data.get("url", ""))
	_build(remote, str(data.get("notes", "")))
	show()
	if menu:
		menu.blocked = true
	if "--update-auto" in OS.get_cmdline_user_args():   # för test
		_start_download()


func _build(remote: String, notes: String) -> void:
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
	box.add_theme_constant_override("separation", 18)
	panel.add_child(box)

	var title := Label.new()
	title.text = "NY VERSION"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", spaced)
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", TEXT)
	box.add_child(title)

	var ver := Label.new()
	ver.text = "%s  →  %s" % [current_version(), remote]
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ver.add_theme_font_override("font", mono)
	ver.add_theme_font_size_override("font_size", 16)
	ver.add_theme_color_override("font_color", LIME)
	box.add_child(ver)

	if notes != "":
		var n := Label.new()
		n.text = notes
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		n.custom_minimum_size = Vector2(340, 0)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.add_theme_font_override("font", regular)
		n.add_theme_font_size_override("font_size", 15)
		n.add_theme_color_override("font_color", DIM)
		box.add_child(n)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	box.add_child(gap)
	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 12)
	var get_it := _button("UPPDATERA", spaced, true)
	get_it.pressed.connect(_start_download)
	_buttons.add_child(get_it)
	var later := _button("SENARE", spaced, false)
	later.pressed.connect(_close)
	_buttons.add_child(later)
	box.add_child(_buttons)

	# förloppsindikatorn visas när nedladdningen har börjat
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(340, 10)
	_progress.show_percentage = false
	var track := StyleBoxFlat.new()
	track.bg_color = LINE
	track.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = LIME
	fill.set_corner_radius_all(5)
	_progress.add_theme_stylebox_override("background", track)
	_progress.add_theme_stylebox_override("fill", fill)
	_progress.visible = false
	box.add_child(_progress)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_override("font", mono)
	_status.add_theme_font_size_override("font_size", 14)
	_status.add_theme_color_override("font_color", DIM)
	_status.visible = false
	box.add_child(_status)


func _unhandled_input(event: InputEvent) -> void:
	if visible and _buttons and _buttons.visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _button(text: String, font: Font, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(340, 44)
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


func _close() -> void:
	hide()
	if menu:
		menu.blocked = false


# --- nedladdning och installation ---

func _can_self_update() -> bool:
	# bara den exporterade exe:n kan byta ut sig själv (inte från editorn)
	return OS.has_feature("template") and OS.get_name() == "Windows"


func _start_download() -> void:
	if not _can_self_update():
		OS.shell_open(_url)
		_close()
		return
	_buttons.visible = false
	_progress.visible = true
	_status.visible = true
	_status.text = "Laddar ner …"
	_dl = HTTPRequest.new()
	_dl.use_threads = true
	_dl.download_file = ZIP_PATH
	add_child(_dl)
	_dl.request_completed.connect(_on_downloaded)
	if _dl.request(_url) != OK:
		_fail("Kunde inte starta nedladdningen.")


func _process(_dt: float) -> void:
	if _dl == null or not _progress.visible:
		return
	var got := _dl.get_downloaded_bytes()
	var total := _dl.get_body_size()
	if total > 0:
		_progress.value = 100.0 * got / total
		_status.text = "%.1f / %.1f MB" % [got / 1048576.0, total / 1048576.0]
	else:
		_status.text = "%.1f MB" % (got / 1048576.0)


func _on_downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("Nedladdningen misslyckades (%d)." % code)
		return
	_progress.value = 100.0
	_status.text = "Installerar …"
	await get_tree().process_frame
	await get_tree().process_frame
	var err := _install()
	if err != "":
		_fail(err)
		return
	_status.text = "Startar om …"
	await get_tree().create_timer(0.4).timeout
	var args := Array(OS.get_cmdline_args()).filter(func(a: String) -> bool: return a != "--update-auto")
	OS.create_process(OS.get_executable_path(), PackedStringArray(args))
	get_tree().quit()


func _install() -> String:
	# Packa upp bredvid exe:n. Windows låter en inte skriva över en exe som
	# körs, men den går att döpa om: den gamla blir .old och tas bort nästa
	# gång spelet startar.
	var dir := OS.get_executable_path().get_base_dir()
	var zip := ZIPReader.new()
	if zip.open(ZIP_PATH) != OK:
		return "Kunde inte öppna den nedladdade filen."
	var files := zip.get_files()
	if files.is_empty():
		return "Den nedladdade filen var tom."
	for f in files:
		if f.ends_with("/"):
			continue
		var target := dir.path_join(f.get_file())
		var data := zip.read_file(f)
		if FileAccess.file_exists(target):
			var old := target + ".old"
			if FileAccess.file_exists(old):
				DirAccess.remove_absolute(old)
			if DirAccess.rename_absolute(target, old) != OK:
				zip.close()
				return "Kunde inte byta ut %s. Ligger spelet i en skrivskyddad mapp?" % f.get_file()
		var out := FileAccess.open(target, FileAccess.WRITE)
		if out == null:
			zip.close()
			return "Kunde inte skriva %s." % f.get_file()
		out.store_buffer(data)
		out.close()
	zip.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ZIP_PATH))
	return ""


func _fail(msg: String) -> void:
	# visa felet och låt spelaren ladda ner i webbläsaren i stället
	_progress.visible = false
	_status.text = msg
	_status.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
	_buttons.visible = true
	var first := _buttons.get_child(0) as Button
	first.text = "ÖPPNA I WEBBLÄSAREN"
	for c in first.pressed.get_connections():
		first.pressed.disconnect(c.callable)
	first.pressed.connect(func() -> void:
		OS.shell_open(_url)
		_close())


func _cleanup_old() -> void:
	if not _can_self_update():
		return
	var dir := OS.get_executable_path().get_base_dir()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".old"):
			DirAccess.remove_absolute(dir.path_join(f))
