extends RefCounted
## Vapenmodellerna: Quaternius "Ultimate Gun Pack" (CC0), se models/README.md.
##
## fitted() ger en nod med vapnet längs +x (pipan åt +x, uppåt +y), mitt i
## origo och skalat till rätt längd. Modellernas egna material använder
## vertexfärger, vilket blir en egen shader som tar flera sekunder att bygga
## i webbläsaren. De byts därför mot vanliga material med samma färger.

const FILES := {1: "ak47", 4: "m4a1", 2: "glock", 5: "usp", 3: "knife"}
const SILENCERS := {4: "silencer_m4", 5: "silencer_usp"}
## verklig längd i meter
const LENGTH := {1: 0.88, 4: 0.84, 2: 0.186, 5: 0.194, 3: 0.3}

static var _scenes := {}
static var _mats := {}
static var _mesh_mats := {}          # modellens mesh -> ett material per yta


static func _scene(file: String) -> PackedScene:
	if not _scenes.has(file):
		_scenes[file] = load("res://models/weapons/%s.fbx" % file)
	return _scenes[file]


## Ett vanligt material per färg (delas av alla vapen). Färgen är
## materialets gånger ytans vertexfärg (medelvärdet), som i originalet.
static func _mat(src: Material, mesh: Mesh, surf: int) -> StandardMaterial3D:
	var b := src as BaseMaterial3D
	var col := b.albedo_color if b else Color(0.15, 0.15, 0.15)
	var vc = mesh.surface_get_arrays(surf)[Mesh.ARRAY_COLOR]
	if b and b.vertex_color_use_as_albedo and vc is PackedColorArray and vc.size() > 0:
		var sum := Color(0, 0, 0, 0)
		for c in vc:
			sum += c
		sum /= float(vc.size())
		col = Color(col.r * sum.r, col.g * sum.g, col.b * sum.b)
	# Träet är gråbrunt i filen (varmare i Blenders ljus): ge det träfärg
	if b and b.resource_name == "Wood":
		col = Color(0.46, 0.27, 0.13)
	elif b and b.resource_name == "DarkWood":
		col = Color(0.32, 0.18, 0.09)
	var metal := b != null and "Metal" in b.resource_name
	var key := "%s%d" % [col.to_html(false), int(metal)]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = 0.45 if metal else 0.7
		m.metallic = 0.6 if metal else 0.0
		_mats[key] = m
	return _mats[key]


## Alla material vapnen använder (för webbens förvärmning).
static func all_materials() -> Array:
	for k in FILES:
		fitted(FILES[k], 1.0).free()
	for k in SILENCERS:
		fitted(SILENCERS[k], 1.0).free()
	return _mats.values()


## Modellens yta i dess egen rymd (noden behöver inte vara i scenträdet).
static func _bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var t := mi.transform
		var p := mi.get_parent()
		while p != root and p is Node3D:
			t = (p as Node3D).transform * t
			p = p.get_parent()
		var a := t * mi.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out


## Vapnet längs +x, mitt i origo, length meter långt. size-meta = storleken.
static func fitted(file: String, length: float, shadow := false) -> Node3D:
	var model: Node3D = _scene(file).instantiate()
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		# Färgerna räknas ur modellens hörnpunkter. Att läsa dem tvingar
		# webbläsaren att vänta in grafikkortet (upp till 150 ms när någon
		# annan byter vapen), så det görs en gång per modell, i förvärmningen.
		var mats: Array = _mesh_mats.get(mi.mesh, [])
		if mats.is_empty():
			for i in mi.mesh.get_surface_count():
				mats.append(_mat(mi.mesh.surface_get_material(i), mi.mesh, i))
			_mesh_mats[mi.mesh] = mats
		for i in mats.size():
			mi.set_surface_override_material(i, mats[i])
		if not shadow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var a := _bounds(model)
	var s := length / maxf(a.size.x, 0.0001)
	model.scale = Vector3.ONE * s
	model.position = -a.get_center() * s
	var root := Node3D.new()
	root.add_child(model)
	root.set_meta("size", a.size * s)
	return root


## Vapen sort kind (weapon.gd:s nummer) i verklig storlek.
static func gun(kind: int, shadow := false) -> Node3D:
	return fitted(FILES.get(kind, "ak47"), LENGTH.get(kind, 0.88), shadow)
