extends Node3D
## Figuren för en annan spelare: Quaternius Universal Base Character med
## animationer ur Universal Animation Library (båda CC0, se models/README.md).
##
## Lagen får egna kläder och egen utrustning, så att de syns isär även på
## långt håll: terroristerna har luva, jordfärgade kläder och en enkel
## bröstsele, antiterroristerna mörkblå uniform, hjälm, skyddsglasögon,
## skyddsväst och knäskydd.
##
## Benen följer rörelsen (stå, gå, springa, ducka, hoppa) och överkroppen
## följer siktet. När benen springer åt sidan vrids överkroppen tillbaka så
## att vapnet alltid pekar dit spelaren tittar. Armarna läggs sedan efter
## vapnet (soldier_hold.gd): gevär mot axeln med båda händerna, pistol och
## kniv i höger hand.
##
## Träffzonerna sitter fast i skelettet, så att det man ser är det man träffar.

const MODEL := preload("res://models/soldier.glb")
const SHADER := preload("res://soldier.gdshader")
const WG := preload("res://weapon_grips.gd")
const HOLD := preload("res://soldier_hold.gd")

# Kläder per lag: byxor, tröja, handskar/kängor, luva
const LOOKS := {
	0: [Color(0.3, 0.3, 0.3), Color(0.4, 0.4, 0.4), Color(0.1, 0.1, 0.1), Color(0.1, 0.1, 0.1)],
	1: [Color(0.46, 0.40, 0.29), Color(0.25, 0.27, 0.18), Color(0.13, 0.1, 0.07), Color(0.07, 0.07, 0.07)],
	2: [Color(0.10, 0.12, 0.17), Color(0.13, 0.16, 0.23), Color(0.05, 0.05, 0.06), Color(0.06, 0.06, 0.07)],
}

# Benen som siktets animation styr. Vänster arm är bara med när vapnet hålls
# med båda händerna; annars följer den benens animation.
const UPPER := ["spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]
const LEFT_ARM := ["clavicle_l", "upperarm_l", "lowerarm_l", "hand_l"]
const FINGER_BONES := ["index", "middle", "pinky", "ring", "thumb"]
const KICK_TIME := 0.16              # så länge syns rekylen efter ett skott

# Animationernas hastighet i spelets enheter (m/s): där ska de spelas i 1x
const WALK_SPEED := 2.9
const RUN_SPEED := 5.6
const DUCK_SPEED := 1.9

var team := 1
var hitboxes := true                 # false: bara utseende (t.ex. en död kropp)
var target: Object                   # får take_hit() när en träffzon träffas
var gun: Node3D                      # sitter i högra handen
var gun_kind := 0                    # vapnet som visas (0: lagets gevär)
var _shown_gun := -1

var skeleton: Skeleton3D
var anim: AnimationPlayer
var tree: AnimationTree
var _model: Node3D
var _body_mat: ShaderMaterial
var _eye_mat: ShaderMaterial
var _gear_mats: Array = []
var _attach := {}
var _twist: Node
var _hold: HOLD                      # soldier_hold.gd: armarna och händerna på vapnet
var _upper: AnimationNodeBlend2
var _kick := 0.0                     # rekyl, 1 -> 0
var _leg := 0.0                      # hur mycket benen är vridna från blicken
var _air := 0.0
var _anim_acc := randf() * 0.05      # tid sedan skelettet räknades om (spritt mellan figurer)


func _ready() -> void:
	_model = MODEL.instantiate()
	_model.rotation.y = PI           # modellen tittar mot +Z, spelet mot -Z
	add_child(_model)
	skeleton = _model.find_child("Skeleton3D", true, false)
	anim = _model.find_child("AnimationPlayer", true, false)
	var eyebrows := _model.find_child("Eyebrows", true, false)
	if eyebrows:
		eyebrows.queue_free()
	# hår, skägg och ögonbryn: bara terroristen visar dem (de andra har luva)
	var hair_mat := _mat(Color(0.09, 0.06, 0.04), 0.9)
	for n in ["Hair_Buzzed", "Hair_Beard", "Eyebrows_Regular"]:
		var h := _model.get_node_or_null(n) as MeshInstance3D
		if h == null:
			continue
		_model.remove_child(h)
		if team == 1:
			h.material_override = hair_mat
			_place("Head", h, Transform3D.IDENTITY)
		else:
			h.queue_free()
	_dress()
	_build_gear()
	_build_tree()
	# efter animationen: först ryggens vridning, sedan armarna på vapnet
	_twist = preload("res://soldier_twist.gd").new()
	skeleton.add_child(_twist)
	_hold = HOLD.new()
	skeleton.add_child(_hold)
	_build_gun()
	if hitboxes:
		_build_hitboxes()


func _dress() -> void:
	var body: MeshInstance3D = skeleton.get_node("SuperHero_Male")
	var src := body.mesh.surface_get_material(0) as BaseMaterial3D
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = SHADER
	_body_mat.set_shader_parameter("tex_body", src.albedo_texture)
	_body_mat.set_shader_parameter("tex_normal", src.normal_texture)
	var look: Array = LOOKS.get(team, LOOKS[0])
	_body_mat.set_shader_parameter("c_pants", look[0])
	_body_mat.set_shader_parameter("c_shirt", look[1])
	_body_mat.set_shader_parameter("c_gear", look[2])
	_body_mat.set_shader_parameter("c_head", look[3])
	# båda lagen har svart väst; terroristens är tunnare
	_body_mat.set_shader_parameter("vest", 1.0 if team != 0 else 0.0)
	_body_mat.set_shader_parameter("c_vest", Color(0.045, 0.05, 0.055))
	_body_mat.set_shader_parameter("puff_vest", 0.02 if team == 1 else 0.03)
	_body_mat.set_shader_parameter("straps", 0.0)
	# T: kamouflagebyxor, bara armar och bar skalle med hår, skägg och bandana
	var t := 1.0 if team == 1 else 0.0
	_body_mat.set_shader_parameter("camo", t)
	_body_mat.set_shader_parameter("bare_head", t)
	_body_mat.set_shader_parameter("bare_arms", t)
	body.material_override = _body_mat
	# ögonen: samma shader som kroppen, med ögontexturen
	for n in skeleton.get_children():
		var mi := n as MeshInstance3D
		if mi == null or mi == body or mi.mesh == null:
			continue
		var em := mi.mesh.surface_get_material(0) as BaseMaterial3D
		if em == null:
			continue
		_eye_mat = ShaderMaterial.new()
		_eye_mat.shader = SHADER
		_eye_mat.set_shader_parameter("tex_body", em.albedo_texture)
		_eye_mat.set_shader_parameter("tex_normal", src.normal_texture)
		_eye_mat.set_shader_parameter("eyes", 1.0)
		mi.material_override = _eye_mat


## En nod som följer benet. Det som läggs i den anges i modellens viloläge
## (T-pose, meter, +Y upp, ansiktet mot +Z) och räknas om till benets läge.
func _bone(bone: String) -> BoneAttachment3D:
	if not _attach.has(bone):
		var a := BoneAttachment3D.new()
		a.bone_name = bone
		skeleton.add_child(a)
		_attach[bone] = a
	return _attach[bone]


func _place(bone: String, node: Node3D, at: Transform3D) -> void:
	var rest := skeleton.get_bone_global_rest(skeleton.find_bone(bone))
	node.transform = rest.affine_inverse() * at
	# småsakerna kastar ingen skugga: det sparar ritanrop på webben
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bone(bone).add_child(node)


func _mat(c: Color, rough := 0.8) -> StandardMaterial3D:
	# samma sorts material som tavlorna (emission på), så att webbens
	# förvärmda shader räcker
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.emission_enabled = true
	m.emission = Color.BLACK
	m.emission_energy_multiplier = 1.5
	_gear_mats.append(m)
	return m


func _box(bone: String, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	_place(bone, mi, Transform3D(Basis.from_euler(rot), pos))


func _build_gear() -> void:
	if team == 2:
		var dark := _mat(Color(0.12, 0.14, 0.18))
		var black := _mat(Color(0.04, 0.04, 0.045), 0.3)
		# hjälm: en kupol som sluter tätt kring huvudet, och en kant
		var helmet := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.118
		sm.height = 0.118
		sm.is_hemisphere = true
		sm.radial_segments = 16
		sm.rings = 6
		helmet.mesh = sm
		helmet.material_override = dark
		_place("Head", helmet, Transform3D(Basis.from_scale(Vector3(1.0, 0.92, 1.08)), Vector3(0, 1.716, -0.006)))
		var rim := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.119
		cm.bottom_radius = 0.121
		cm.height = 0.028
		cm.radial_segments = 16
		rim.mesh = cm
		rim.material_override = dark
		_place("Head", rim, Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 1.08)), Vector3(0, 1.726, -0.006)))
		_box("Head", Vector3(0.17, 0.042, 0.03), Vector3(0, 1.703, 0.103), black)   # glasögon
		# västen är en del av kroppen (se soldier.gdshader), här bara fickorna
		for x in [-0.1, 0.0, 0.1]:
			_box("spine_02", Vector3(0.085, 0.1, 0.045), Vector3(x, 1.14, 0.15), black)
		# knäskydd
		for s in [1, -1]:
			_box("calf_l" if s == 1 else "calf_r", Vector3(0.1, 0.1, 0.04), Vector3(0.114 * s, 0.53, 0.06), black)
		_boots(black)
	elif team == 1:
		# röd bandana runt huvudet, knuten i nacken
		var red := _mat(Color(0.62, 0.08, 0.06))
		var band := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.094
		cm.bottom_radius = 0.1
		cm.height = 0.05
		cm.radial_segments = 16
		band.mesh = cm
		band.material_override = red
		_place("Head", band, Transform3D(Basis(Vector3.RIGHT, -0.18).scaled(Vector3(1.0, 1.0, 1.12)), Vector3(0, 1.755, -0.004)))
		_box("Head", Vector3(0.05, 0.11, 0.015), Vector3(0.02, 1.7, -0.115), red, Vector3(0.3, 0, 0.25))
		_box("Head", Vector3(0.045, 0.09, 0.015), Vector3(-0.02, 1.71, -0.115), red, Vector3(0.3, 0, -0.3))
		# remmarna är en del av kroppen, här bara magasinsfickorna
		var webbing := _mat(Color(0.2, 0.13, 0.07))
		for x in [-0.1, 0.0, 0.1]:
			_box("spine_02", Vector3(0.085, 0.12, 0.05), Vector3(x, 1.14, 0.135), webbing)
		_boots(_mat(Color(0.13, 0.1, 0.07)))


## Kängor: en rundad form över foten, så att tårna inte syns. Skaften är
## smalbenet i handskarnas färg (se tools/build_soldier.js).
func _boots(m: Material) -> void:
	var shape := CapsuleMesh.new()
	shape.radius = 0.06
	shape.height = 0.3
	shape.radial_segments = 12
	shape.rings = 4
	var b := Basis.from_scale(Vector3(1.0, 0.78, 1.0)) * Basis(Vector3.RIGHT, PI / 2)
	for s in ["l", "r"]:
		var mi := MeshInstance3D.new()
		mi.mesh = shape
		mi.material_override = m
		_place("foot_" + s, mi, Transform3D(b, Vector3(0.131 if s == "l" else -0.131, 0.045, -0.005)))


func _build_gun() -> void:
	gun = Node3D.new()
	_bone("hand_r").add_child(gun)
	_hold.gun_node = gun
	set_gun(gun_kind if gun_kind != 0 else (4 if team == 2 else 1))


## Vapnet i handen (weapon.gd:s nummer: 1 AK, 2 Glock, 3 kniv, 4 M4A1, 5 USP).
## Det sitter i höger hand med samma grepp som i förstapersonsvyn, och
## armarna läggs efter det (soldier_hold.gd).
func set_gun(kind: int) -> void:
	if kind == _shown_gun or gun == null or not WG.GRIPS.has(kind):
		return
	_shown_gun = kind
	gun_kind = kind
	for c in gun.get_children():
		if c.has_meta("model"):
			c.queue_free()
	# noden gun är vapnets koordinater (pipan mot -z); _hold lägger den i handen
	var g := WG.model(kind, WG.WM.LENGTH[kind] * HOLD.GUN_SCALE)
	g.set_meta("model", true)
	gun.add_child(g)
	_hold.set_kind(skeleton, kind)
	_aim_left_arm(WG.GRIPS[kind].has("l"))


func _hitbox(bone: String, group: String, size: Vector3, pos: Vector3) -> void:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	body.set_meta("hitgroup", group)
	body.set_meta("target", target)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	_place(bone, body, Transform3D(Basis(), pos))


func _build_hitboxes() -> void:
	_hitbox("Head", "head", Vector3(0.22, 0.25, 0.25), Vector3(0, 1.70, 0.0))
	_hitbox("spine_03", "chest", Vector3(0.42, 0.3, 0.3), Vector3(0, 1.33, -0.015))
	_hitbox("spine_01", "stomach", Vector3(0.36, 0.26, 0.26), Vector3(0, 1.08, -0.01))
	for s in ["l", "r"]:
		var x := 0.11 if s == "l" else -0.11
		_hitbox("thigh_" + s, "legs", Vector3(0.17, 0.46, 0.2), Vector3(x, 0.74, -0.02))
		_hitbox("calf_" + s, "legs", Vector3(0.14, 0.5, 0.17), Vector3(x, 0.3, -0.05))
		var ax := 0.33 if s == "l" else -0.33
		_hitbox("upperarm_" + s, "arms", Vector3(0.25, 0.12, 0.12), Vector3(ax, 1.455, -0.065))
		_hitbox("lowerarm_" + s, "arms", Vector3(0.25, 0.1, 0.1), Vector3(ax * 1.75, 1.455, -0.07))


func _build_tree() -> void:
	var bt := AnimationNodeBlendTree.new()
	var stand := AnimationNodeBlendSpace1D.new()
	stand.add_blend_point(_clip("Idle"), 0.0, -1, "Idle")
	stand.add_blend_point(_clip("Walk"), WALK_SPEED, -1, "Walk")
	stand.add_blend_point(_clip("Jog_Fwd"), RUN_SPEED, -1, "Jog_Fwd")
	stand.max_space = RUN_SPEED
	bt.add_node("stand", stand)
	var crouch := AnimationNodeBlendSpace1D.new()
	crouch.add_blend_point(_clip("Crouch_Idle"), 0.0, -1, "Crouch_Idle")
	crouch.add_blend_point(_clip("Crouch_Fwd"), DUCK_SPEED, -1, "Crouch_Fwd")
	crouch.max_space = DUCK_SPEED
	bt.add_node("crouch", crouch)
	bt.add_node("duck", AnimationNodeBlend2.new())
	bt.connect_node("duck", 0, "stand")
	bt.connect_node("duck", 1, "crouch")
	bt.add_node("rate", AnimationNodeTimeScale.new())
	bt.connect_node("rate", 0, "duck")
	bt.add_node("jump", _clip("Jump"))
	bt.add_node("air", AnimationNodeBlend2.new())
	bt.connect_node("air", 0, "rate")
	bt.connect_node("air", 1, "jump")
	var aim := AnimationNodeBlend3.new()
	bt.add_node("aim", aim)
	bt.add_node("aim_down", _clip("Pistol_Aim_Down"))
	bt.add_node("aim_mid", _clip("Pistol_Aim_Neutral"))
	bt.add_node("aim_up", _clip("Pistol_Aim_Up"))
	bt.connect_node("aim", 0, "aim_down")
	bt.connect_node("aim", 1, "aim_mid")
	bt.connect_node("aim", 2, "aim_up")
	_upper = AnimationNodeBlend2.new()
	_upper.filter_enabled = true
	for b in UPPER:
		_upper.set_filter_path(_bone_path(b), true)
	for b in _finger_bones("r"):
		_upper.set_filter_path(_bone_path(b), true)
	bt.add_node("upper", _upper)
	bt.connect_node("upper", 0, "air")
	bt.connect_node("upper", 1, "aim")
	bt.connect_node("output", 0, "upper")
	tree = AnimationTree.new()
	tree.tree_root = bt
	_model.add_child(tree)
	tree.anim_player = tree.get_path_to(anim)
	tree.set("parameters/upper/blend_amount", 1.0)
	tree.set("parameters/rate/scale", 1.0)
	tree.active = true
	# Träd, spelare och skelett stegas för hand i _process (se där).
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL


## På webben kostar varje omräkning av en skinnad kropp mycket (Chrome
## emulerar Godots transform feedback). Figurer långt bort eller utanför
## bilden räknas därför om mer sällan. Läget (positionen) följer ändå med
## varje bild; det är bara poserna som uppdateras glesare.
func _process(dt: float) -> void:
	_anim_acc += dt
	if _anim_acc < _anim_interval():
		return
	if tree.active:
		tree.advance(_anim_acc)
	else:
		anim.advance(_anim_acc)
	skeleton.advance(_anim_acc)
	_anim_acc = 0.0


func _anim_interval() -> float:
	if not OS.has_feature("web"):
		return 0.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return 0.0
	var at := global_position + Vector3(0, 1.0, 0)
	if not cam.is_position_in_frustum(at):
		return 0.25
	var d := cam.global_position.distance_to(at)
	return 0.0 if d < 8.0 else (1.0 / 30.0 if d < 20.0 else 1.0 / 15.0)


func _clip(name: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = name
	return n


func _bone_path(bone: String) -> NodePath:
	return NodePath("Armature/Skeleton3D:" + bone)


func _finger_bones(side: String) -> Array:
	var out := []
	for f in FINGER_BONES:
		for i in range(1, 4):
			out.append("%s_0%d_%s" % [f, i, side])
	return out


## Vänster arm: med i siktets animation (och läggs sedan på vapnet), eller
## fri att följa benens animation när vapnet hålls med bara höger hand.
func _aim_left_arm(on: bool) -> void:
	for b in LEFT_ARM + _finger_bones("l"):
		_upper.set_filter_path(_bone_path(b), on)


## Anropas varje bildruta. vel är farten i världen (m/s), yaw blickens
## riktning (radianer, som rotation.y), pitch i grader (positivt = upp),
## duck 0..1 och air om figuren är i luften.
func animate(dt: float, vel: Vector3, yaw: float, pitch: float, duck: float, air: bool) -> void:
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var flat := Vector3(vel.x, 0, vel.z)
	var speed := flat.length()
	var leg := 0.0
	var dir := 1.0
	if speed > 0.4:
		leg = atan2(-flat.dot(right), flat.dot(fwd))
		if absf(leg) > PI * 0.6:     # bakåt: benen springer baklänges
			leg = wrapf(leg + PI, -PI, PI)
			dir = -1.0
		leg = clampf(leg, -1.2, 1.2)
	_leg = lerp_angle(_leg, leg, 1.0 - exp(-12.0 * dt))
	_model.rotation.y = PI + _leg
	_twist.yaw = -_leg
	_hold.yaw = -_leg
	_hold.pitch = deg_to_rad(pitch)
	_kick = maxf(_kick - dt / KICK_TIME, 0.0)
	_hold.kick = _kick * _kick       # slår till direkt och ebbar ut
	# duckad lutar höften framåt: rätta upp överkroppen igen
	_twist.pitch = duck * 0.35
	tree.set("parameters/stand/blend_position", speed)
	tree.set("parameters/crouch/blend_position", speed)
	tree.set("parameters/duck/blend_amount", duck)
	var native := lerpf(RUN_SPEED if speed > WALK_SPEED else WALK_SPEED, DUCK_SPEED, duck)
	var rate := clampf(speed / native, 0.7, 1.3) if speed > 0.4 else 1.0
	tree.set("parameters/rate/scale", rate * dir)
	_air = move_toward(_air, 1.0 if air else 0.0, dt * 6.0)
	tree.set("parameters/air/blend_amount", _air)
	tree.set("parameters/aim/blend_amount", clampf(pitch / 110.0, -1.0, 1.0))


## Ett skott: vapnet rycker till i händerna.
func fire() -> void:
	_kick = 1.0


## Knivens attack: ett stick, eller ett hugg (heavy), som tar time sekunder.
func attack(heavy: bool, time: float) -> void:
	_hold.attack(heavy, time)


func set_flash(c: Color) -> void:
	_body_mat.set_shader_parameter("flash", Vector3(c.r, c.g, c.b))
	if _eye_mat:
		_eye_mat.set_shader_parameter("flash", Vector3(c.r, c.g, c.b))
	for m in _gear_mats:
		m.emission = c


## Spelaren dog: dödsanimationen, utan träd och vridning. Armarna följer
## animationen, men handen håller kvar greppet om vapnet.
func die() -> void:
	tree.active = false
	_twist.yaw = 0.0
	_twist.pitch = 0.0
	_hold.limp = true
	anim.play("Death01")


## Upp igen efter die() (övningsbotarna)
func revive() -> void:
	anim.stop()
	_hold.limp = false
	tree.active = true


## Träffzonerna på eller av (av när figuren inte syns)
func set_hitboxes(on: bool) -> void:
	for b in find_children("*", "AnimatableBody3D", true, false):
		(b as CollisionObject3D).collision_layer = 1 if on else 0


## Alla material som figuren använder (för webbens förvärmning).
func set_layers(mask: int) -> void:
	for n in find_children("*", "VisualInstance3D", true, false):
		(n as VisualInstance3D).layers = mask
