extends SceneTree
## Förhandsbilden som visas när någon delar länken till webbversionen
## (og:image i html/head_include i exportinställningarna): loggan på
## startskärmens bakgrund, 1200 × 630. Körs av export_web.sh:
##
##   godot --headless --path . -s tools/web_preview.gd -- release/web/preview.png

const W := 1200
const H := 630
const BG := Color("#272727")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "release/web/preview.png"
	var logo := Image.new()
	if logo.load_svg_from_buffer(FileAccess.get_file_as_bytes("res://logo.svg"), 1.15) != OK:
		printerr("Kunde inte läsa logo.svg")
		quit(1)
		return
	logo.convert(Image.FORMAT_RGBA8)
	var img := Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	img.fill(BG)
	img.blend_rect(logo, Rect2i(Vector2i.ZERO, logo.get_size()), (Vector2i(W, H) - logo.get_size()) / 2)
	img.convert(Image.FORMAT_RGB8)
	if img.save_png(out) != OK:
		printerr("Kunde inte spara ", out)
		quit(1)
		return
	print("Förhandsbild: ", out)
	quit()
