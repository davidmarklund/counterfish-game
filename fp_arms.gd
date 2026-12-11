extends Node3D
## Händerna i förstapersonsvyn: figurmodellens underarmar och händer (med
## fingrar), i lagets kläder och handskar. Resten av kroppen ritas inte.
##
## Noden läggs i ett vapens viewmodel (weapon.gd). Händerna sitter fast på
## vapnet och följer det. Armarna sträcks ut till dem med en tvåleds-IK som
## räknas om varje bildruta (update), och fingrarna böjs en gång per vapen
## efter greppet (grip).
##
## Axeln syns aldrig, så den ligger fritt bakom handen i en fast riktning mot
## kameran: armen följer med när vapnet flyttas men svänger inte in i bild
## när det vrids. Ska hela armen röra sig (knivens attacker) styrs axel och
## armbåge i stället utifrån med move_anchor.

const MODEL := preload("res://models/soldier.glb")
const SHADER := preload("res://soldier.gdshader")
const LOOKS := preload("res://soldier.gd").LOOKS

# delas av alla vapen: ett material, och armarna utplockade ur kroppen en gång
const ARM_SCALE := 0.95             # armarnas storlek (lång nog att gå ut ur bild)
const HAND_SCALE := 0.8             # händernas storlek: som en verklig hand mot vapnen, så att fingrarna når runt greppen
const REST_REACH := 0.92            # hur utsträckt armen är (1 = rak)
const MAX_REACH := 0.98             # styrd arm: längre bort än så följer axeln med handen
const MIN_REACH := 0.45             # styrd arm: närmare än så trycks axeln undan
const FOREARM_TWIST := 1.0          # hur mycket av handens vridning underarmen tar
static var material: ShaderMaterial
static var _meshes := {}

var skeleton: Skeleton3D
var _model: Node3D
var _arm := {}                   # "l"/"r" -> MeshInstance3D


## cam = kamerans läge i vapnets koordinater, scale = vapnets skala (0,38)
func setup(cam: Vector3, vm_scale: float) -> void:
	if material == null:
		material = ShaderMaterial.new()
		material.shader = SHADER
		set_team(1)
	# Vapnet är i verklig storlek i viewmodelns rymd. Figuren har stora
	# händer (hjältemodell): armarna krymps lite och händerna mer, så att
	# händerna får en vanlig storlek och armarna ändå räcker ut ur bild.
	scale = Vector3.ONE * ARM_SCALE
	position = cam
	_model = MODEL.instantiate()
	# Modellen tittar mot +Z: vänd den och sätt ögonen i kameran, med axlarna
	# en bit bakom så att armarna når fram till vapnet.
	_model.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, -1.72, 0.22))
	add_child(_model)
	skeleton = _model.find_child("Skeleton3D", true, false)
	var body: MeshInstance3D = skeleton.get_node("SuperHero_Male")
	material.set_shader_parameter("tex_body", (body.mesh.surface_get_material(0) as BaseMaterial3D).albedo_texture)
	material.set_shader_parameter("tex_normal", (body.mesh.surface_get_material(0) as BaseMaterial3D).normal_texture)
	for side in ["l", "r"]:
		var mi := MeshInstance3D.new()
		mi.name = "Arm_" + side
		mi.mesh = _arm_mesh(body, side)
		mi.skin = body.skin
		mi.skeleton = NodePath("..")
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		skeleton.add_child(mi)
		_arm[side] = mi
		skeleton.set_bone_pose_scale(skeleton.find_bone("hand_" + side), Vector3.ONE * HAND_SCALE / ARM_SCALE)
	# resten av figuren behövs inte
	for c in _model.find_children("*", "MeshInstance3D", true, false):
		if not c.name.begins_with("Arm_"):
			c.queue_free()
	for c in _model.find_children("*", "AnimationPlayer", true, false):
		c.queue_free()


## Lagets färger: ärmarna i tröjans färg, handskarna i utrustningens.
static func set_team(team: int) -> void:
	if material == null:
		return
	var look: Array = LOOKS.get(team, LOOKS[0])
	material.set_shader_parameter("c_shirt", look[1])
	material.set_shader_parameter("c_gear", look[2])
	material.set_shader_parameter("c_pants", look[0])
	material.set_shader_parameter("c_head", look[3])
	material.set_shader_parameter("vest", 0.0)
	material.set_shader_parameter("straps", 0.0)
	material.set_shader_parameter("camo", 0.0)
	material.set_shader_parameter("bare_arms", 0.0)
	material.set_shader_parameter("puff_vest", 0.0)


## Underarm, hand och fingrar på ena sidan, utplockade ur kroppens mesh: de
## trianglar där alla hörn mest följer de benen.
static func _arm_mesh(body: MeshInstance3D, side: String) -> ArrayMesh:
	if _meshes.has(side):
		return _meshes[side]
	var keep := {}
	var skin := body.skin
	for i in skin.get_bind_count():
		var n := String(skin.get_bind_name(i))
		if n.ends_with("_" + side) and (n.begins_with("lowerarm") or n.begins_with("upperarm") or n.begins_with("hand") \
				or n.begins_with("index") or n.begins_with("middle") or n.begins_with("ring") \
				or n.begins_with("pinky") or n.begins_with("thumb")):
			keep[i] = true
	var arr := body.mesh.surface_get_arrays(0)
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var main_bone := PackedInt32Array()
	main_bone.resize(bones.size() / per)
	for v in main_bone.size():
		var best := 0
		for k in per:
			if weights[v * per + k] > weights[v * per + best]:
				best = k
		main_bone[v] = bones[v * per + best]
	# Ben som armarna flyttar (nyckelbenet följer axeln). Hörn som till en
	# del sitter fast i bålen töjs när vapnet vrids, så de tas inte med.
	var moving := keep.duplicate()
	for i in skin.get_bind_count():
		if String(skin.get_bind_name(i)) == "clavicle_" + side:
			moving[i] = true
			keep[i] = true
	for v in main_bone.size():
		var stuck := 0.0
		for k in per:
			if not moving.has(bones[v * per + k]):
				stuck += weights[v * per + k]
		if stuck > 0.05:
			main_bone[v] = -1
	# behåll trianglarna och numrera om hörnen
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var remap := {}
	var order := PackedInt32Array()
	var new_idx := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		if keep.has(main_bone[idx[t]]) and keep.has(main_bone[idx[t + 1]]) and keep.has(main_bone[idx[t + 2]]):
			for k in 3:
				var v := idx[t + k]
				if not remap.has(v):
					remap[v] = order.size()
					order.append(v)
				new_idx.append(remap[v])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in Mesh.ARRAY_MAX:
		var src = arr[a]
		if src == null or a == Mesh.ARRAY_INDEX:
			continue
		var n: int = (src as Variant).size() / main_bone.size() if a in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_TANGENT] else 1
		var dst = src.duplicate()
		dst.resize(order.size() * n)
		for i in order.size():
			for k in n:
				dst[i * n + k] = src[order[i] * n + k]
		out[a] = dst
	out[Mesh.ARRAY_INDEX] = new_idx
	# Bara händer: färgkanal b (handskar och kängor) nollas, så att händerna
	# får hudens textur och inte blåses upp som tyg.
	if out[Mesh.ARRAY_COLOR] != null:
		var col: PackedColorArray = out[Mesh.ARRAY_COLOR]
		for i in col.size():
			col[i].b = 0.0
		out[Mesh.ARRAY_COLOR] = col
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	_meshes[side] = mesh
	return mesh


## Göm ena armen (kniven hålls bara med höger hand).
func hide_arm(side: String) -> void:
	_arm[side].visible = false


## Sträck armen så att handflatans mitt hamnar i target (vapnets koordinater).
## fingers = riktningen från handled till knogar, palm = dit handflatan
## vetter (båda i vapnets koordinater, så handen följer vapnet), elbow = åt
## vilket håll armbågen pekar (i kamerans koordinater).
##
## Anropas med vapnet i viloläget: axelns, armbågens och handledens lägen
## därifrån sparas (anchor) och är de som move_anchor utgår från.
##
## pose beskriver fingrarna (allt är valfritt):
##   "curl": böjning i radianer. Ett tal för alla leder, tre tal (knoge,
##       mellanled, ytterled) för alla fingrar, eller fyra värden (pek-,
##       lång-, ring- och lillfinger) som vart och ett är ett tal eller tre.
##   "spread": fyra vinklar, fingrets riktning i sidled (plus = mot tummen).
##   "thumb": tre riktningar i vapnets koordinater, en per led från
##       tumroten och ut. Tummen läggs alltså dit vapnet har plats för den.
##   "back": åt vilket håll axeln ligger från handen (kamerans koordinater).
func grip(side: String, target: Vector3, fingers: Vector3, palm: Vector3, elbow: Vector3, pose := {}) -> void:
	_grips[side] = [target, fingers, palm, elbow, pose.get("back")]
	_anchors.erase(side)       # viloläget sparas om från det här greppet
	_anchor_moves.erase(side)
	_solve(side)
	# Fingrarnas ben har samma axlar på båda händerna: x är böjaxeln (plus
	# böjer mot handflatan), y pekar längs fingret och z mot handflatan.
	var curl = pose.get("curl", 1.1)
	var spread: Array = pose.get("spread", [0.0, 0.0, 0.0, 0.0])
	var toward_thumb := -1.0 if side == "r" else 1.0
	for i in 4:
		var c = curl[i] if curl is Array and curl.size() == 4 else curl
		for j in 3:
			var b := skeleton.find_bone("%s_0%d_%s" % [FINGERS[i], j + 1, side])
			var q := Quaternion(Vector3.RIGHT, c[j] if c is Array else c)
			if j == 0:
				q = Quaternion(Vector3.BACK, float(spread[i]) * toward_thumb) * q
			skeleton.set_bone_pose_rotation(b, skeleton.get_bone_rest(b).basis.get_rotation_quaternion() * q)
	# Tummen: varje led riktas dit den ska peka, från tumroten och ut.
	var dirs: Array = pose.get("thumb", [])
	var to_skel := _to_skel().basis
	for j in 3:
		var b := skeleton.find_bone("thumb_0%d_%s" % [j + 1, side])
		var rest := skeleton.get_bone_rest(b).basis.get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(b, rest)
		if j >= dirs.size():
			if j > 0:        # ingen riktning given: lätt böjd, som en vilande tumme
				skeleton.set_bone_pose_rotation(b, rest * Quaternion(Vector3.RIGHT, 0.25))
			continue
		var g := _global_of(b)
		var want := (to_skel * (dirs[j] as Vector3)).normalized()
		var turned := Basis(Quaternion(g.basis.y.normalized(), want)) * g.basis
		var parent := _global_of(skeleton.get_bone_parent(b))
		skeleton.set_bone_pose_rotation(b, (parent.basis.inverse() * turned).get_rotation_quaternion())


const FINGERS := ["index", "middle", "ring", "pinky"]


var _grips := {}
var _anchors := {}               # sida -> [axel, armbåge, handled] i kamerans koordinater, från viloläget
var _anchor_moves := {}          # sida -> hur axel och armbåge flyttats därifrån (move_anchor)


## Axelns, armbågens och handledens lägen i viloläget, i kamerans koordinater.
func anchor(side: String) -> Array:
	return _anchors.get(side, [])


## Styr armen utifrån: axeln och armbågen läggs där xf ställer dem, räknat
## från viloläget i kamerans koordinater. Flyttas vapnet med samma rörelse
## rör sig armen som en stel kropp, och med en vridning runt armbågen svänger
## bara underarmen. Gäller tills release_anchor anropas.
func move_anchor(side: String, xf: Transform3D) -> void:
	_anchor_moves[side] = xf


## Släpper armen igen: axeln följer handen som vanligt.
func release_anchor(side: String) -> void:
	_anchor_moves.erase(side)


## Lägger om armarna efter vapnets nya läge: händerna följer vapnet, medan
## axelns och armbågens håll ligger fast i förhållande till kameran. Armen
## svänger alltså inte in i bild när vapnet vrids (uppdragning, omladdning).
func update() -> void:
	for side in _grips:
		if _arm[side].visible:
			_solve(side)


## Från vapnets koordinater till skelettets (skelettet kan ligga i en mellannod)
func _to_skel() -> Transform3D:
	var chain := skeleton.transform
	var p := skeleton.get_parent()
	while p != self:
		chain = (p as Node3D).transform * chain
		p = p.get_parent()
	return (transform * chain).affine_inverse()


func _solve(side: String) -> void:
	var target: Vector3 = _grips[side][0]
	var fingers: Vector3 = _grips[side][1]
	var palm: Vector3 = _grips[side][2]
	var elbow: Vector3 = _grips[side][3]
	var to_skel := _to_skel()
	# kamerans riktningar i vapnets rymd (vapnet är barn till kameran)
	var from_cam: Basis = (get_parent() as Node3D).basis.inverse()
	# riktningar och punkter i skelettets rymd
	var t := to_skel * target
	var f := (to_skel.basis * fingers).normalized()
	var pv := (to_skel.basis * palm).normalized()
	var e := (to_skel.basis * (from_cam * elbow)).normalized()
	var up := skeleton.find_bone("upperarm_" + side)
	var lo := skeleton.find_bone("lowerarm_" + side)
	var ha := skeleton.find_bone("hand_" + side)
	var mid := skeleton.find_bone("middle_01_" + side)
	var r_up := skeleton.get_bone_global_rest(up)
	var r_lo := skeleton.get_bone_global_rest(lo)
	var r_ha := skeleton.get_bone_global_rest(ha)
	var r_mid := skeleton.get_bone_global_rest(mid)
	# handens riktningar i viloläget (T-pose): fingrarna ut, handflatan ner
	var f0 := (r_mid.origin - r_ha.origin).normalized()
	var p0 := Vector3.DOWN
	var rot := _frame(f, pv) * _frame(f0, p0).inverse()
	var hand_basis := rot * r_ha.basis
	# handleden så att handflatans mitt (halvvägs till fingrarna) blir target
	var palm_off := (r_mid.origin - r_ha.origin) * 0.55 * HAND_SCALE / ARM_SCALE
	var wrist := t - rot * palm_off
	# tvåleds-IK: överarm och underarm
	var la := r_up.origin.distance_to(r_lo.origin)
	var lb := r_lo.origin.distance_to(r_ha.origin)
	var reach := la + lb
	var cam_to_skel := to_skel * (get_parent() as Node3D).transform.affine_inverse()
	var a: Vector3
	var pole: Vector3
	if _anchor_moves.has(side) and _anchors.has(side):
		# Styrd arm: axeln och armbågen ligger där move_anchor ställt dem.
		# Når armen inte fram (eller blir för hopvikt) flyttas den i sin
		# helhet längs linjen mellan axel och hand.
		var moved: Transform3D = _anchor_moves[side]
		a = cam_to_skel * (moved * (_anchors[side][0] as Vector3))
		var elbow_at: Vector3 = cam_to_skel * (moved * (_anchors[side][1] as Vector3))
		var to_wrist := wrist - a
		var dist := to_wrist.length()
		var want := clampf(dist, reach * MIN_REACH, reach * MAX_REACH)
		if dist > 1e-5 and not is_equal_approx(dist, want):
			var shift := to_wrist / dist * (dist - want)
			a += shift
			elbow_at += shift
		pole = elbow_at - a
	else:
		# Axeln läggs bakom handen (bakåt, nedåt, utåt) och armen böjs lagom.
		# Då når handen alltid greppet.
		var back_cam: Vector3 = _grips[side][4] if _grips[side][4] != null else Vector3(0.35 if side == "r" else -0.35, -0.55, 1.0)
		a = wrist + (to_skel.basis * (from_cam * back_cam)).normalized() * reach * REST_REACH
		pole = e
	var d := a.distance_to(wrist)
	var dir := (wrist - a).normalized()
	var cos_a := clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
	pole -= dir * pole.dot(dir)
	if pole.length() < 1e-5:
		pole = e - dir * e.dot(dir)
	pole = pole.normalized()
	var elbow_pos := a + dir * la * cos_a + pole * la * sqrt(1.0 - cos_a * cos_a)
	if not _anchors.has(side):
		var skel_to_cam := cam_to_skel.affine_inverse()
		_anchors[side] = [skel_to_cam * a, skel_to_cam * elbow_pos, skel_to_cam * wrist]
	var up_b := Basis(Quaternion((r_lo.origin - r_up.origin).normalized(), (elbow_pos - a).normalized())) * r_up.basis
	var up_g := Transform3D(up_b, a)
	var lo_g := up_g * (r_up.affine_inverse() * r_lo)
	var lo_b := Basis(Quaternion((lo_g.basis * (r_lo.basis.inverse() * (r_ha.origin - r_lo.origin))).normalized(),
		(wrist - elbow_pos).normalized())) * lo_g.basis
	# Underarmen vrids med handen runt sin egen axel, som en riktig underarm.
	# Annars hamnar hela vridningen i handleden och huden där snor sig.
	var ax := (wrist - elbow_pos).normalized()
	var straight := lo_b * (r_lo.basis.inverse() * r_ha.basis)      # handen utan handledsrörelse
	var q := (hand_basis * straight.inverse()).get_rotation_quaternion()
	var twist := 2.0 * atan2(Vector3(q.x, q.y, q.z).dot(ax), q.w)
	lo_b = Basis(ax, wrapf(twist, -PI, PI) * FOREARM_TWIST) * lo_b
	lo_g = Transform3D(lo_b, elbow_pos)
	# nyckelbenet följer med axeln, annars dras axelns hud mot kroppen
	var cl := skeleton.get_bone_parent(up)
	var r_cl := skeleton.get_bone_global_rest(cl)
	_set_global(cl, Transform3D(r_cl.basis, r_cl.origin + (a - r_up.origin)))
	_set_global(up, up_g)
	_set_global(lo, lo_g)
	_set_global(ha, Transform3D(hand_basis, wrist))


static func _frame(f: Vector3, p: Vector3) -> Basis:
	var x := f.normalized()
	var y := (p - x * p.dot(x)).normalized()
	return Basis(x, y, x.cross(y))


var _globals := {}


## Sätter benets läge i skelettets rymd (föräldern måste vara satt först).
func _set_global(b: int, g: Transform3D) -> void:
	_globals[b] = g
	var parent := skeleton.get_bone_parent(b)
	var pg := _global_of(parent)
	var local := pg.affine_inverse() * g
	skeleton.set_bone_pose_position(b, local.origin)
	skeleton.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())


func _global_of(b: int) -> Transform3D:
	if _globals.has(b):
		return _globals[b]
	if b < 0:
		return Transform3D.IDENTITY
	var parent := skeleton.get_bone_parent(b)
	var local := Transform3D(Basis(skeleton.get_bone_pose_rotation(b)), skeleton.get_bone_pose_position(b))
	return _global_of(parent) * local
