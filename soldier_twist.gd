extends SkeletonModifier3D
## Vrider ryggen efter animationen: yaw tar tillbaka benens vridning så att
## bröstet och vapnet pekar dit spelaren tittar, pitch lutar överkroppen
## lite upp eller ner utöver siktanimationen. Fördelas på de tre ryggbenen.

const SPINE := ["spine_01", "spine_02", "spine_03"]

var yaw := 0.0
var pitch := 0.0
var _ids: Array = []


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or (absf(yaw) < 0.001 and absf(pitch) < 0.001):
		return
	if _ids.is_empty():
		for b in SPINE:
			_ids.append(sk.find_bone(b))
	var n := float(_ids.size())
	# figuren tittar mot +Z i skelettets rum; upp är +Y, åt sidan X
	var turn := Quaternion(Vector3.UP, yaw / n) * Quaternion(Vector3.RIGHT, -pitch / n)
	for i in _ids:
		var parent := sk.get_bone_parent(i)
		var pq := sk.get_bone_global_pose(parent).basis.get_rotation_quaternion()
		var local := sk.get_bone_pose_rotation(i)
		sk.set_bone_pose_rotation(i, (pq.inverse() * turn * pq * local).normalized())
