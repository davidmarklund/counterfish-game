extends SkeletonModifier3D
## Hur en figur håller sitt vapen, som andra spelare ser det. Körs efter
## animationen och ryggens vridning (soldier_twist.gd) och lägger om armarna:
## vapnet riktas dit spelaren siktar, höger hand håller greppet och vänster
## hand bär gevärens handskydd. Pistoler och kniv hålls med bara höger hand,
## och vänster arm följer då benens animation (se soldier.gd).
##
## Händernas grepp och fingrarnas böjning är förstapersonsvyns
## (weapon_grips.gd), omräknade till figurens vapen. Vapnet ligger kvar i
## siktets riktning; händerna får flytta sig lite på greppen så att
## handlederna inte bryts mer än nödvändigt.

const WG := preload("res://weapon_grips.gd")

## Hur vapnen hålls, i siktets koordinater (x höger, y upp, z bakåt; pipan
## pekar mot -z):
##   "at": var vapnets origo ligger, räknat från höger axelled
##   "pivot": punkten vapnet lutas kring när spelaren tittar upp eller ner,
##       också räknat från axelleden. Gevären lutas kring kolven, som
##       ligger kvar mot axeln; annars är det axelleden själv.
##   "rot": vapnets vridning från siktet (grader runt x, y, z), valfri
##   "elbow_r", "elbow_l": åt vilket håll armbågarna pekar
##   "pitch": hur mycket av blickens lutning vapnet följer
##   "chest": bröstets vinkel mot siktet (rad, plus = vridet åt vänster).
##       Gevären hålls med vänster axel fram, annars når inte vänster hand
##       handskyddet; med pistol är höger axel lite fram.
##   "kick": rekylen, [bakåt (m), uppåt (grader)]
##   "head": huvudet lutas mot siktet, [framåt, åt höger] (grader), valfri
const HOLDS := {
	WG.AK: {"at": Vector3(-0.05, 0.07, -0.44), "pivot": Vector3(-0.05, 0.04, -0.06), "elbow_r": Vector3(0.3, -0.95, 0.0), "elbow_l": Vector3(-0.8, -0.5, 0.1),
		"pitch": 1.0, "chest": -0.74, "kick": [0.02, 1.5], "head": [10.0, 8.0]},
	WG.M4: {"at": Vector3(-0.05, 0.07, -0.42), "pivot": Vector3(-0.05, 0.04, -0.06), "elbow_r": Vector3(0.3, -0.95, 0.0), "elbow_l": Vector3(-0.8, -0.5, 0.1),
		"pitch": 1.0, "chest": -0.74, "kick": [0.02, 1.5], "head": [10.0, 8.0]},
	WG.GLOCK: {"at": Vector3(-0.06, 0.16, -0.54), "elbow_r": Vector3(0.2, -1.0, 0.0),
		"pitch": 1.0, "chest": 0.31, "kick": [0.015, 6.0]},
	WG.USP: {"at": Vector3(-0.06, 0.16, -0.54), "elbow_r": Vector3(0.2, -1.0, 0.0),
		"pitch": 1.0, "chest": 0.31, "kick": [0.015, 6.0]},
	WG.KNIFE: {"at": Vector3(0.0, -0.2, -0.34), "rot": Vector3(-20, 0, 0), "elbow_r": Vector3(0.5, -0.6, 0.6),
		"pitch": 0.6, "chest": 0.0, "kick": [0.0, 0.0]},
}
## Knivens attacker, som rörelser från hållet. Varje nyckel är [tid 0–1,
## flytt x, y, z (m, siktets koordinater), vridning runt x, y, z (grader,
## vapnets koordinater), bröstets vridning (rad), övergång in i nyckeln:
## 0 mjuk, 1 snabb först, 2 snabb sist].
const KNIFE_MOVES := {
	# stick: handen skjuts rakt fram med bladet före och dras tillbaka
	false: [
		[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0],
		[0.3, -0.08, 0.04, -0.22, -38.0, 0.0, 0.0, 0.35, 1],
		[0.45, -0.08, 0.04, -0.21, -38.0, 0.0, 0.0, 0.35, 0],
		[1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0],
	],
	# hugg: kniven lyfts upp vid höger axel och svingas snett ner åt vänster
	true: [
		[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0],
		[0.22, 0.08, 0.42, 0.06, 35.0, 0.0, 0.0, -0.3, 1],
		[0.42, -0.26, -0.1, -0.22, -50.0, 15.0, 0.0, 0.5, 2],
		[0.55, -0.27, -0.13, -0.2, -52.0, 15.0, 0.0, 0.5, 0],
		[1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0],
	],
}
const TO_AIM := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))   # figuren tittar mot +Z, med +X åt vänster
const GUN_SCALE := 1.1              # vapnen är lite större än i verkligheten, som figuren själv
const HAND_SCALE := 0.9             # figurens händer är stora: lite mindre når de bättre runt greppen
const MAX_REACH := 0.985            # så rak blir armen som mest (1 = helt rak)
const MIN_REACH := 0.25
const FOREARM_TWIST := 0.5          # hur mycket av handens vridning underarmen tar; resten tar handleden
const RELIEF := 0.6                 # så stor del av handledens böjning tar handen genom att flytta sig på greppet
const RELIEF_MAX := [0.44, 0.3]     # som mest (rad): i handflatans plan, och runt greppet
const SPINE := ["spine_01", "spine_02", "spine_03"]
const CLIP_CHEST := -0.29           # bröstets vinkel i siktets animation, där huvudet tittar rakt fram
const TURN_SPEED := 5.0             # rad/s: så fort vrids bröstet om vid vapenbyte
const SLIDE_MAX := 0.1              # så långt bakåt på vapnet får vänster hand ta tag när den inte når fram (m)
const PULL_MAX := 0.15              # och så långt dras vapnet sedan bakåt längs pipan

var kind := 0                       # vapnet (weapon.gd:s nummer), 0 = inget
var hold := {}                      # det aktuella hållet, ur HOLDS
var gun_node: Node3D                # vapnet: barn till en BoneAttachment3D på höger hand
var yaw := 0.0                      # siktets riktning i skelettets rymd (rad)
var pitch := 0.0                    # siktets lutning (rad, plus = uppåt)
var kick := 0.0                     # rekylen, 1 -> 0
var limp := false                   # död: armarna följer animationen, bara greppet om vapnet hålls kvar

var _hand := {}                     # sida -> handens ben i vapnets koordinater
var _axes := {}                     # sida -> handflatans mitt och handens riktningar, i benets koordinater
var _fingers := {}                  # sida -> {ben: vridning}
var _ids := {}                      # benens nummer
var _chest := INF                   # bröstets vinkel mot siktet just nu
var _attack := -1.0                 # tid in i knivens attack (s), under noll = ingen
var _attack_time := 0.35
var _attack_heavy := false
var _short := Vector3.ZERO          # så långt från målet handen hamnade i senaste _reach


## Byter vapen: räknar ut hur händerna sitter på det och lägger vapnet i
## höger hand.
func set_kind(sk: Skeleton3D, k: int) -> void:
	kind = k
	hold = HOLDS[k]
	_attack = -1.0
	if _chest == INF:
		_chest = hold.chest
	_hand.clear()
	_axes.clear()
	_fingers.clear()
	var s := GUN_SCALE / WG.view_scale(k)
	for side in ["r", "l"]:
		if not WG.GRIPS[k].has(side):
			continue
		var g: Dictionary = WG.GRIPS[k][side]
		var rest := sk.get_bone_global_rest(sk.find_bone("hand_" + side))
		var knuckle := sk.get_bone_global_rest(sk.find_bone("middle_01_" + side)).origin - rest.origin
		# handen i viloläget (T-pose) har fingrarna utåt och handflatan nedåt
		var rot := WG.frame(g.fingers, g.palm) * WG.frame(knuckle, Vector3.DOWN).inverse()
		var palm := knuckle * (WG.PALM * HAND_SCALE)        # handflatans mitt räknat från handleden
		_hand[side] = Transform3D(rot * rest.basis, (g.at as Vector3) * s - rot * palm)
		_fingers[side] = WG.finger_pose(sk, side, g.pose, (_hand[side] as Transform3D).basis)
		var to_bone := rest.basis.inverse()
		# handens riktningar: längs fingrarna, ut ur handflatan och mot tummen
		var f := to_bone * knuckle.normalized()
		var p := to_bone * Vector3.DOWN
		p = (p - f * p.dot(f)).normalized()
		_axes[side] = [to_bone * palm, f, p, f.cross(p) if side == "r" else p.cross(f)]
	_place_gun(_hand["r"], Transform3D.IDENTITY)


## Knivens attack: ett stick, eller ett hugg (heavy), som tar time sekunder.
func attack(heavy: bool, time: float) -> void:
	if kind != WG.KNIFE:
		return
	_attack = 0.0
	_attack_time = maxf(time, 0.05)
	_attack_heavy = heavy


## Attackens läge vid t (0–1): nyckeln mellan de två närmaste, utan tiden.
func _knife_move(t: float, heavy: bool) -> Array:
	var keys: Array = KNIFE_MOVES[heavy]
	for i in range(1, keys.size()):
		var b: Array = keys[i]
		if t > b[0]:
			continue
		var a: Array = keys[i - 1]
		var f := clampf((t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001), 0.0, 1.0)
		match int(b[8]):
			1: f = 1.0 - (1.0 - f) * (1.0 - f)
			2: f = f * f
			_: f = f * f * (3.0 - 2.0 * f)
		var out := []
		for j in range(1, 8):
			out.append(lerpf(a[j], b[j], f))
		return out
	return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]


## Lägger vapnets nod rätt i förhållande till handens ben (båda i samma
## koordinater). Benet är förminskat, så vapnet förstoras tillbaka.
func _place_gun(hand: Transform3D, gun: Transform3D) -> void:
	if gun_node:
		gun_node.transform = Transform3D(Basis.from_scale(Vector3.ONE / HAND_SCALE)) * hand.affine_inverse() * gun


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or kind == 0:
		return
	if _ids.is_empty():
		for b in SPINE + ["neck_01", "Head", "upperarm_r", "lowerarm_r", "hand_r", "upperarm_l", "lowerarm_l", "hand_l"]:
			_ids[b] = sk.find_bone(b)
	for side in ["r", "l"]:
		sk.set_bone_pose_scale(_ids["hand_" + side], Vector3.ONE * HAND_SCALE)
	if limp:
		_grip_fingers(sk, "r")
		return
	# knivens attack: vapnet rör sig från hållet, och följer då blicken helt
	var follow := float(hold.pitch)
	var move := Vector3.ZERO
	var swing := Basis.IDENTITY
	var chest_turn := 0.0
	if _attack >= 0.0:
		_attack += delta
		var t := _attack / _attack_time
		if t >= 1.0:
			_attack = -1.0
		else:
			var m := _knife_move(t, _attack_heavy)
			move = Vector3(m[0], m[1], m[2])
			swing = Basis.from_euler(Vector3(deg_to_rad(m[3]), deg_to_rad(m[4]), deg_to_rad(m[5])))
			chest_turn = m[6]
			follow = lerpf(follow, 1.0, clampf(minf(t / 0.15, (1.0 - t) / 0.3), 0.0, 1.0))
	var aim := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch * follow) * TO_AIM
	# Bröstet ställs i en fast vinkel mot siktet, hur höften än rör sig i
	# löpsteget: överkroppen hålls stadig och händerna når vapnet.
	_chest = move_toward(_chest, float(hold.chest), TURN_SPEED * delta)
	var across := sk.get_bone_global_pose(_ids["upperarm_l"]).origin - sk.get_bone_global_pose(_ids["upperarm_r"]).origin
	var fix := wrapf(yaw + _chest + chest_turn - atan2(-across.z, across.x), -PI, PI)
	_turn(sk, SPINE, Quaternion(Vector3.UP, fix / 3.0))
	# Huvudet tittar dit spelaren tittar även när bröstet är vridet, och
	# lutas mot siktet. Halsen och huvudet tar hälften var.
	var head := Quaternion(Vector3.UP, (CLIP_CHEST - _chest - chest_turn) * 0.5)
	if hold.has("head"):
		var lean: Array = hold.head
		head = Quaternion(aim.x, -deg_to_rad(lean[0]) * 0.5) * Quaternion(aim.z, -deg_to_rad(lean[1]) * 0.5) * head
	_turn(sk, ["neck_01", "Head"], head)
	var gun_basis := aim
	if hold.has("rot"):
		var r: Vector3 = hold.rot
		gun_basis = aim * Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)))
	var shoulder := sk.get_bone_global_pose(_ids["upperarm_r"]).origin
	var pivot: Vector3 = hold.get("pivot", Vector3.ZERO)
	var level := Basis(Vector3.UP, yaw) * TO_AIM
	var gun := Transform3D(gun_basis * swing, shoulder + level * pivot + aim * ((hold.at as Vector3) - pivot + move))
	if kick > 0.0:
		var k: Array = hold.kick
		gun = gun * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(k[1]) * kick), Vector3(0, 0, k[0] * kick))
	# Vid brant sikte når inte vänster hand handskyddet: då tar den tag
	# längre bak på vapnet, och räcker inte det dras vapnet bakåt längs pipan
	# (kolven glider upp över axeln, eller ner under den).
	var slide := 0.0
	if _hand.has("l"):
		var back := gun.basis.z.normalized()
		var need := _back_to_reach(sk, "l", (gun * (_hand["l"] as Transform3D)).origin, back)
		slide = minf(need, SLIDE_MAX)
		gun.origin += back * clampf(need - slide, 0.0, PULL_MAX)
	var hand_r := _reach(sk, "r", gun * (_hand["r"] as Transform3D), aim * (hold.elbow_r as Vector3))
	# når höger arm inte fram följer vapnet med handen
	gun.origin += _short
	_place_gun(hand_r, gun)
	_grip_fingers(sk, "r")
	if _hand.has("l"):
		var hand_l := gun * (_hand["l"] as Transform3D)
		hand_l.origin += gun.basis.z.normalized() * slide
		_reach(sk, "l", hand_l, aim * (hold.elbow_l as Vector3))
		_grip_fingers(sk, "l")


## Hur långt handleden måste flyttas från wrist åt hållet back för att armen
## ska nå den (0 om den redan når).
func _back_to_reach(sk: Skeleton3D, side: String, wrist: Vector3, back: Vector3) -> float:
	var reach := (sk.get_bone_pose_position(_ids["lowerarm_" + side]).length() \
		+ sk.get_bone_pose_position(_ids["hand_" + side]).length()) * MAX_REACH
	var d := wrist - sk.get_bone_global_pose(_ids["upperarm_" + side]).origin
	var over := d.length_squared() - reach * reach
	if over <= 0.0:
		return 0.0
	var nearest := -d.dot(back)         # där är handleden som närmast axeln
	if nearest <= 0.0:
		return 0.0
	return nearest - sqrt(maxf(nearest * nearest - over, 0.0))


## Vrider vart och ett av benen q, räknat i skelettets rymd.
func _turn(sk: Skeleton3D, bones: Array, q: Quaternion) -> void:
	for b in bones:
		var i: int = _ids[b]
		var pq := sk.get_bone_global_pose(sk.get_bone_parent(i)).basis.get_rotation_quaternion()
		sk.set_bone_pose_rotation(i, (pq.inverse() * q * pq * sk.get_bone_pose_rotation(i)).normalized())


func _grip_fingers(sk: Skeleton3D, side: String) -> void:
	var f: Dictionary = _fingers.get(side, {})
	for b in f:
		sk.set_bone_pose_rotation(b, f[b])


## Lägger armen så att handens ben hamnar i hand (skelettets rymd), med
## armbågen åt pole. Handen får vrida sig lite kring handflatans mitt, mot
## underarmens riktning, så att handleden inte bryts så mycket. Når armen
## inte fram förs handen närmare axeln (_short). Ger handens läge som det blev.
func _reach(sk: Skeleton3D, side: String, hand: Transform3D, pole: Vector3) -> Transform3D:
	var up: int = _ids["upperarm_" + side]
	var lo: int = _ids["lowerarm_" + side]
	var ha: int = _ids["hand_" + side]
	var lo_at := sk.get_bone_pose_position(lo)
	var ha_at := sk.get_bone_pose_position(ha)
	var la := lo_at.length()
	var lb := ha_at.length()
	var s := sk.get_bone_global_pose(up).origin
	var axes: Array = _axes[side]
	var grip := hand
	var center := grip * (axes[0] as Vector3)
	var f: Vector3 = grip.basis * (axes[1] as Vector3)
	var p: Vector3 = grip.basis * (axes[2] as Vector3)
	var t: Vector3 = grip.basis * (axes[3] as Vector3)
	for i in 2:
		var bend := _bend(s, hand.origin, la, lb, pole)
		var u: Vector3 = ((bend[1] as Vector3) - (bend[0] as Vector3)).normalized()
		var along := maxf(u.dot(f), 0.2)
		var ease_t := clampf(atan2(u.dot(t), along) * RELIEF, -RELIEF_MAX[0], RELIEF_MAX[0])
		var ease_p := clampf(atan2(u.dot(p), along) * RELIEF, -RELIEF_MAX[1], RELIEF_MAX[1])
		var r := Basis(f.cross(t).normalized(), ease_t) * Basis(f.cross(p).normalized(), ease_p)
		hand = Transform3D(r * grip.basis, center + r * (grip.origin - center))
	var arm := _bend(s, hand.origin, la, lb, pole)
	var elbow: Vector3 = arm[0]
	var wrist: Vector3 = arm[1]
	_short = wrist - hand.origin
	# Armens ben har böjaxeln längs x och sin längd längs y. Böjaxeln är
	# vinkelrät mot planet som axel, armbåge och handled ligger i.
	var hinge: Vector3 = arm[2]
	var up_b := _along(hinge, elbow - s, lo_at)
	var lo_b := _along(hinge, wrist - elbow, ha_at)
	# Underarmen vrids med handen runt sin egen axel, som en riktig underarm.
	# Annars hamnar hela vridningen i handleden och huden där snor sig.
	var ax := (wrist - elbow).normalized()
	var straight := lo_b * Basis(sk.get_bone_rest(ha).basis.get_rotation_quaternion())      # handen utan handledsrörelse
	var q := (hand.basis * straight.inverse()).get_rotation_quaternion()
	var twist := 2.0 * atan2(Vector3(q.x, q.y, q.z).dot(ax), q.w)
	lo_b = Basis(ax, wrapf(twist, -PI, PI) * FOREARM_TWIST) * lo_b
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(up)).basis.orthonormalized()
	sk.set_bone_pose_rotation(up, (parent.inverse() * up_b).get_rotation_quaternion())
	sk.set_bone_pose_rotation(lo, (up_b.inverse() * lo_b).get_rotation_quaternion())
	sk.set_bone_pose_rotation(ha, (lo_b.inverse() * hand.basis).get_rotation_quaternion())
	return Transform3D(hand.basis, wrist)


## Tvåleds-IK från axeln s mot target: [armbågen, handleden, böjaxeln].
## Handleden hamnar i target om armen når dit.
static func _bend(s: Vector3, target: Vector3, la: float, lb: float, pole: Vector3) -> Array:
	var to := target - s
	var d := to.length()
	var dir := to / d if d > 1e-5 else Vector3.DOWN
	d = clampf(d, (la + lb) * MIN_REACH, (la + lb) * MAX_REACH)
	var cos_a := clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
	pole -= dir * pole.dot(dir)
	if pole.length() < 1e-4:
		pole = Vector3.DOWN - dir * Vector3.DOWN.dot(dir)
	pole = pole.normalized()
	return [s + dir * (la * cos_a) + pole * (la * sqrt(1.0 - cos_a * cos_a)), s + dir * d, pole.cross(dir)]


## Ett bens riktning: böjaxeln (x) längs hinge och nästa led, som sitter i
## child räknat från benet, åt dir.
static func _along(hinge: Vector3, dir: Vector3, child: Vector3) -> Basis:
	var y := dir.normalized()
	var x := (hinge - y * hinge.dot(y)).normalized()
	var b := Basis(x, y, x.cross(y))
	return Basis(Quaternion((b * child).normalized(), y)) * b
