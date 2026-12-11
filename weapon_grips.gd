extends RefCounted
## Hur vapnen hålls: greppen per vapen och var modellen sitter i vapnets
## koordinater (x höger, y upp, z bakåt mot den som håller vapnet, pipan mot
## -z). Delas av förstapersonsvyn (weapon.gd, fp_arms.gd) och av figurerna
## som andra spelare ser (soldier.gd, soldier_hold.gd).

const WM := preload("res://weapon_models.gd")

# weapon.gd:s nummer
const AK := 1
const GLOCK := 2
const KNIFE := 3
const M4 := 4
const USP := 5

## Modellens plats i förstapersonsvyn: [bakände z, mynning z, överkant y].
## Måtten är förstapersonsvyns (se view_scale).
const PLACE := {
	AK: [0.38, -0.6, 0.06],
	GLOCK: [0.045, -0.155, 0.047],
	KNIFE: [0.11, -0.225, 0.01],
	M4: [0.36, -0.575, 0.075],
	USP: [0.045, -0.165, 0.05],
}
## Kniven hålls upprätt i näven: handtaget lodrätt i handen, bladet uppåt
## och lite framåt. KNIFE_GRIP är handtagets mitt.
const KNIFE_TILT := 70.0
const KNIFE_GRIP := Vector3(0, -0.035, 0.02)


## Greppen per vapen. "at" är handflatans mitt, "fingers" riktningen från
## handled till knogar och "palm" dit handflatan vetter, allt i vapnets
## koordinater (x höger, y upp, z bakåt mot spelaren). "elbow" är armbågens
## håll sett från kameran, och "pose" fingrarna (se finger_pose) och axelns
## håll, "back" (se fp_arms.grip).
##
## Måtten följer vapenmodellerna. Höger hand sitter högt på greppet med
## tumvecket mot greppets bakkant och pekfingret på avtryckaren, och den är
## vriden tolv grader utåt så att handleden hamnar rakt bakom vapnet. Vänster
## hand bär gevärens handskydd underifrån; pistoler och kniv hålls med bara
## höger hand. Fingrarnas böjning är uträknad mot modellens yta, finger för
## finger, så att de ligger an mot vapnet utan att gå in i det. Flyttas en
## hand eller ändras en modell måste böjningen alltså räknas om.
const ELBOW_R := Vector3(0.5, -0.85, 0.15)
const BACK_R := Vector3(0.15, -0.2, 1.0)
const ELBOW_L := Vector3(-0.5, -1.0, 0.2)
const BACK_L := Vector3(-0.35, -0.5, 1.0)     # brantare, annars syns överarmen i bildens nederkant
const GRIPS := {
	AK: {
		"r": {"at": Vector3(0.0133, -0.0854, 0.0958), "fingers": Vector3(0.207, 0.105, -0.973), "palm": Vector3(-0.978, 0, -0.208),
			"elbow": ELBOW_R,
			"pose": {"back": BACK_R,
				"curl": [[0.0, 0.9, 0.8], [1.52, 0.86, 1.28], [1.6, 1.0, 0.9], [1.58, 0.88, 1.28]],
				"spread": [0.5, 0.0, 0.0, 0.0],
				"thumb": [Vector3(-0.25, -0.05, -0.97), Vector3(0.0, -0.2, -0.98), Vector3(0.2, -0.55, -0.81)]}},
		"l": {"at": Vector3(-0.0093, -0.034, -0.262), "fingers": Vector3(0.807, 0.174, -0.565), "palm": Vector3(0.01, 0.95, 0.31),
			"elbow": ELBOW_L,
			"pose": {"back": BACK_L,
				"curl": [[0.28, 1.74, 0.22], [1.58, 0.02, 0.04], [1.6, 0.28, 0.0], [1.58, 0.36, 0.0]],
				"thumb": [Vector3(0.57, 0.27, -0.77), Vector3(0.0, 0.1, -0.995), Vector3(0.06, 0.07, -0.995)]}},
	},
	M4: {
		"r": {"at": Vector3(0.0173, -0.101, 0.075), "fingers": Vector3(0.208, 0, -0.978), "palm": Vector3(-0.978, 0, -0.208),
			"elbow": ELBOW_R,
			"pose": {"back": BACK_R,
				"curl": [[0.1, 1.2, 0.9], [1.32, 0.86, 0.46], [1.6, 0.52, 0.78], [1.6, 0.44, 1.08]],
				"spread": [0.5, 0.0, 0.0, 0.0],
				"thumb": [Vector3(-0.72, 0.28, -0.63), Vector3(0.0, 0.28, -0.96), Vector3(0.06, 0.22, -0.97)]}},
		"l": {"at": Vector3(-0.012, -0.0485, -0.225), "fingers": Vector3(0.807, 0.174, -0.565), "palm": Vector3(-0.14, 0.985, 0.1),
			"elbow": ELBOW_L,
			"pose": {"back": BACK_L,
				"curl": [[0.32, 0.84, 0.48], [0.82, 0.34, 0.98], [1.08, 0.22, 0.76], [1.2, 0.02, 0.68]],
				"thumb": [Vector3(0.25, 0.56, -0.79), Vector3(0.0, 0.14, -0.99), Vector3(0.06, 0.14, -0.99)]}},
	},
	GLOCK: {
		"r": {"at": Vector3(0.0163, -0.0387, 0.0149), "fingers": Vector3(0.207, 0.087, -0.974), "palm": Vector3(-0.978, 0, -0.208),
			"elbow": ELBOW_R,
			"pose": {"back": BACK_R,
				"curl": [[0.1, 1.5, 0.8], [1.6, 0.58, 1.3], [1.58, 0.62, 1.26], [1.4, 0.78, 1.28]],
				"spread": [0.3, 0.0, 0.0, 0.0],
				"thumb": [Vector3(-0.39, 0.21, -0.9), Vector3(-0.02, 0.07, -1.0), Vector3(0.08, 0.0, -1.0)]}},
	},
	USP: {
		"r": {"at": Vector3(0.0127, -0.0197, 0.0289), "fingers": Vector3(0.207, 0.087, -0.974), "palm": Vector3(-0.978, 0, -0.208),
			"elbow": ELBOW_R,
			"pose": {"back": BACK_R,
				# lillfingret viker in under det korta greppet
				"curl": [[0.1, 1.8, 0.8], [1.56, 1.18, 0.64], [1.6, 1.08, 0.76], [1.6, 1.8, 1.3]],
				"thumb": [Vector3(-0.3, 0.08, -0.95), Vector3(-0.02, 0.0, -1.0), Vector3(0.08, 0.0, -1.0)]}},
	},
	KNIFE: {
		"r": {"at": Vector3(0.0147, -0.0008, 0.0263), "fingers": Vector3(0.207, 0.105, -0.973), "palm": Vector3(-0.978, 0, -0.208),
			"elbow": ELBOW_R,
			"pose": {"back": BACK_R,
				"curl": [[1.28, 0.84, 1.12], [1.6, 0.82, 1.02], [1.6, 1.04, 0.62], [1.6, 0.92, 0.84]],
				"thumb": [Vector3(-0.45, -0.1, -0.89), Vector3(-0.05, -0.45, -0.89), Vector3(0.2, -0.6, -0.77)]}},
	},
}

const FINGERS := ["index", "middle", "ring", "pinky"]
## Handflatans mitt ("at" i greppen) ligger så här långt från handleden,
## räknat i avståndet till långfingrets knoge
const PALM := 0.55


## En ram ur två riktningar: x längs f, y längs den del av p som är vinkelrät
## mot f. Med f = fingrarnas riktning och p = handflatans är det handens ram.
static func frame(f: Vector3, p: Vector3) -> Basis:
	var x := f.normalized()
	var y := (p - x * p.dot(x)).normalized()
	return Basis(x, y, x.cross(y))


## Fingrarnas vridningar för ett grepp: {ben: Quaternion}, att sätta som
## benens pose i skelettet sk. hand är handens ben uttryckt i vapnets
## koordinater. pose beskriver fingrarna (allt är valfritt):
##   "curl": böjning i radianer. Ett tal för alla leder, tre tal (knoge,
##       mellanled, ytterled) för alla fingrar, eller fyra värden (pek-,
##       lång-, ring- och lillfinger) som vart och ett är ett tal eller tre.
##   "spread": fyra vinklar, fingrets riktning i sidled (plus = mot tummen).
##   "thumb": tre riktningar i vapnets koordinater, en per led från
##       tumroten och ut. Tummen läggs alltså dit vapnet har plats för den.
static func finger_pose(sk: Skeleton3D, side: String, pose: Dictionary, hand: Basis) -> Dictionary:
	var out := {}
	# Fingrarnas ben har samma axlar på båda händerna: x är böjaxeln (plus
	# böjer mot handflatan), y pekar längs fingret och z mot handflatan.
	var curl = pose.get("curl", 1.1)
	var spread: Array = pose.get("spread", [0.0, 0.0, 0.0, 0.0])
	var toward_thumb := -1.0 if side == "r" else 1.0
	for i in 4:
		var c = curl[i] if curl is Array and curl.size() == 4 else curl
		for j in 3:
			var b := sk.find_bone("%s_0%d_%s" % [FINGERS[i], j + 1, side])
			var q := Quaternion(Vector3.RIGHT, c[j] if c is Array else c)
			if j == 0:
				q = Quaternion(Vector3.BACK, float(spread[i]) * toward_thumb) * q
			out[b] = sk.get_bone_rest(b).basis.get_rotation_quaternion() * q
	# Tummen: varje led riktas dit den ska peka, från tumroten och ut.
	var dirs: Array = pose.get("thumb", [])
	var parent := hand.orthonormalized()
	for j in 3:
		var b := sk.find_bone("thumb_0%d_%s" % [j + 1, side])
		var g := parent * Basis(sk.get_bone_rest(b).basis.get_rotation_quaternion())
		if j < dirs.size():
			g = Basis(Quaternion(g.y.normalized(), (dirs[j] as Vector3).normalized())) * g
		elif j > 0:        # ingen riktning given: lätt böjd, som en vilande tumme
			g = g * Basis(Vector3.RIGHT, 0.25)
		out[b] = (parent.inverse() * g).get_rotation_quaternion()
		parent = g
	return out



## Hur mycket större vapnet är i förstapersonsvyn än i verkligheten. Greppens
## mått gånger 1 / view_scale ger måtten på figurernas vapen.
static func view_scale(kind: int) -> float:
	var p: Array = PLACE[kind]
	return (p[0] - p[1]) / WM.LENGTH[kind]


## Vapenmodellen ställd i vapnets koordinater: pipan mot -z, length lång
## (0 = verklig storlek). Greppen i GRIPS passar den, omräknade till samma
## storlek.
static func model(kind: int, length := 0.0, shadow := false) -> Node3D:
	var p: Array = PLACE[kind]
	if length <= 0.0:
		length = WM.LENGTH[kind]
	var k: float = length / (p[0] - p[1])
	var g := WM.fitted(WM.FILES[kind], length, shadow)
	var size: Vector3 = g.get_meta("size")
	if kind == KNIFE:
		# modellen ligger längs -z med bladet framåt: tippa upp den runt
		# handtaget, som är bakersta tredjedelen
		g.basis = Basis(Vector3.RIGHT, deg_to_rad(KNIFE_TILT)) * Basis(Vector3.UP, PI / 2)
		g.position = KNIFE_GRIP * k + g.basis * Vector3(size.x / 3.0, 0, 0)
	else:
		g.rotation.y = PI / 2
		g.position = Vector3(0, p[2] * k - size.y * 0.5, (p[0] + p[1]) * 0.5 * k)
	return g
