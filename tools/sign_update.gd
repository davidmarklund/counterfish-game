extends SceneTree
## Skriver release/version.json med signatur. Körs vid varje release, efter
## att release/counterfish.zip har byggts:
##
##   godot --headless --path . -s tools/sign_update.gd -- "Vad som är nytt."
##
## Signerar versionen (från project.godot), adressen, storleken, zipens
## kontrollsumma och texten med den hemliga nyckeln (se tools/update_key.gd).
## Innan filen skrivs kontrolleras signaturen mot den offentliga nyckeln i
## update.gd, så att en fel nyckel märks här och inte hos spelarna.
## För test: --zip=, --out=, --url= och --version=.

const UPDATE := preload("res://update.gd")
const KEY := preload("res://tools/update_key.gd")


func _init() -> void:
	var zip := ProjectSettings.globalize_path("res://release/counterfish.zip")
	var out := ProjectSettings.globalize_path("res://release/version.json")
	var base := UPDATE.VERSION_URL.substr(0, UPDATE.VERSION_URL.rfind("/") + 1)
	var url := base + "counterfish.zip"
	var version := UPDATE.current_version()
	var notes := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--zip="):
			zip = a.substr(6)
		elif a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--url="):
			url = a.substr(6)
		elif a.begins_with("--version="):
			version = a.substr(10)
		elif not a.begins_with("--"):
			notes = a
	if notes == "":
		_stop("Skriv vad som är nytt: godot --headless --path . -s tools/sign_update.gd -- \"Text.\"")
		return
	var f := FileAccess.open(zip, FileAccess.READ)
	if f == null:
		_stop("Hittar inte " + zip)
		return
	var size := f.get_length()
	f.close()
	var data := {"version": version, "url": url, "size": size, "sha256": FileAccess.get_sha256(zip), "notes": notes}
	var key := CryptoKey.new()
	if key.load(KEY.path()) != OK:
		_stop("Hittar inte den hemliga nyckeln i " + KEY.path())
		return
	var sig := Crypto.new().sign(HashingContext.HASH_SHA256, UPDATE.signed_message(data).sha256_buffer(), key)
	data["sig"] = Marshalls.raw_to_base64(sig)
	if not UPDATE.verify(data):
		_stop("Signaturen går inte igenom med den offentliga nyckeln i update.gd. Är det rätt hemlig nyckel?")
		return
	var w := FileAccess.open(out, FileAccess.WRITE)
	if w == null:
		_stop("Kunde inte skriva " + out)
		return
	w.store_string(JSON.stringify(data, "", false))
	w.close()
	print("Signerade version.json för %s (%d byte, sha256 %s): %s" % [version, size, data["sha256"], out])
	quit()


func _stop(msg: String) -> void:
	printerr(msg)
	quit(1)
