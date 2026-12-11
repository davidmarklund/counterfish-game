extends SceneTree
## Skapar nyckelparet som uppdateringarna av exe:n signeras med. Körs en gång:
##
##   godot --headless --path . -s tools/update_key.gd
##
## Den hemliga nyckeln sparas utanför projektet, i
## %USERPROFILE%\.counterfish\counterfish_update.key (eller där miljövariabeln
## COUNTERFISH_UPDATE_KEY pekar). Den får aldrig hamna i git, R2 eller en
## molnmapp. Ta en säkerhetskopia, t.ex. i en lösenordshanterare.
## Den offentliga nyckeln skrivs ut och ska in i UPDATE_PUBLIC_KEY i update.gd.
##
## Skriptet skriver aldrig över en befintlig nyckel: med en ny nyckel godtar de
## som redan har spelet inga fler uppdateringar och måste ladda ner nästa
## version för hand.


static func path() -> String:
	var custom := OS.get_environment("COUNTERFISH_UPDATE_KEY")
	if custom != "":
		return custom
	return OS.get_environment("USERPROFILE").path_join(".counterfish").path_join("counterfish_update.key")


func _init() -> void:
	var file := path()
	if FileAccess.file_exists(file):
		printerr("Nyckeln finns redan och skrivs inte över: ", file)
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	var key := Crypto.new().generate_rsa(4096)
	if key == null or key.save(file) != OK:
		printerr("Kunde inte spara nyckeln i ", file)
		quit(1)
		return
	print("Hemlig nyckel sparad i ", file)
	print("Offentlig nyckel, till UPDATE_PUBLIC_KEY i update.gd:")
	print(key.save_to_string(true))
	quit()
