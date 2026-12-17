class_name FacePose
extends RefCounted
## The face bones: a port of the objects the spring context gives the kind-3 bones (docs/formats/model.md 5.7; A10 addresses,
## identical in B03).  Every face bone (FUN_001d1fd8, update FUN_001d20b0, vtable 0x4b2ee8) is put at its bone-table rest pose
## (Euler +0x20 x Euler +0x00, translation +0x10) scaled by +0x30 every frame; the face pose FUN_001cbb98 then blends the
## expression layers (context +0x2a0 = fighter +0xef0, FaceCtl: per layer the components its pose stores (glb
## extras.sc3_face_poses, CHAR chunk 4) into the slots of its mask by their weights: rotation slerp, translation and scale lerp),
## eases every slot toward last frame's local pose by the smoothing weight (context +0x208 = fighter +0xe58; the game reads last
## frame's matrix array, context +0x520) and composes the slots under their parents.  The
## eyes (bones 62 / 70; init FUN_001d1bc8, update FUN_001d1cb0, vtable 0x4b2ec8) also look: sc3_collision_pass first takes the look vector
## `target - the mean of the eyes' positions` (spring context +0x310; the target +0x320 = fighter +0xee0, MotionVM.look_flags'
## eased +0x44c0), then every eye object writes its slot: the rest local pose (Euler +0x20 x Euler +0x00, translation +0x10);
## while on (+0x34 = flag 0x18) it turns by Euler(pitch, yaw, 0): the look's heading and elevation less those of the parent's
## x axis, wrapped to half a turn and clamped to +-0.07 / -0.04 .. 0.02 turns; command 61 (+0x36, fighter +0x3dbc) mirrors it
## (rows 0 and 2 negated); last the bone table's scale +0x30.  Source: the fighter glb's `extras.sc3_face`.

const YAW_MAX := 0.06999999
const PITCH_MIN := -0.04
const PITCH_MAX := 0.02
const EPS := 9.999999e-13
const FACE_FIRST := 60                  # face bone 60 + k = face slot k (matrix slot 62 + k)
const WEIGHT_EPS := 1e-06

var eyes: Array = []                    # [{bone, parent, local: Transform3D, scale: Vector3, slot}]
var bones: Array = []                   # the other face bones, same fields
var poses: Array = []                   # the expression poses: [26 records {t, r, s} (the components stored)]
var prev := {}                          # bone -> [Quaternion, Vector3, Vector3]: last frame's local pose


func _init(skeleton: Skeleton3D, records: Array) -> void:
	for r in records:
		var b := skeleton.find_bone(String(r.bone))
		var p := skeleton.find_bone(String(r.parent)) if r.parent != null else -1
		if b < 0:
			continue
		var q := Quaternion(r.rot[0], r.rot[1], r.rot[2], r.rot[3])
		var e := {bone = b, parent = p, local = Transform3D(Basis(q), Vector3(r.t[0], r.t[1], r.t[2])),
				scale = Vector3(r.scale[0], r.scale[1], r.scale[2]), slot = int(r.get("index", -1)) - FACE_FIRST}
		if r.get("eye", true):
			eyes.append(e)
		else:
			bones.append(e)


## The look vector of sc3_collision_pass: target - the mean of the eyes' world positions (`place` = the skeleton's world
## transform); zero without eyes.
func look_vector(skeleton: Skeleton3D, place: Transform3D, target: Vector3) -> Vector3:
	if eyes.is_empty():
		return Vector3.ZERO
	var c := Vector3.ZERO
	for e in eyes:
		c += place * skeleton.get_bone_global_pose(e.bone).origin
	return target - c / float(eyes.size())


## One frame: the look vector from this pose, FUN_001d20b0 on the face bones, FUN_001d1cb0 on every eye, then
## FUN_001cbb98's layers (FaceCtl.layers: [{pose, mask, weights}]) and smoothing (FaceCtl.smoothing: 26 weights) (local poses).
func apply(skeleton: Skeleton3D, place: Transform3D, target: Vector3, on: bool, mirror: bool, layers: Array = [],
		smooth := PackedFloat32Array()) -> void:
	var v := look_vector(skeleton, place, target)
	for e in bones:
		_blend_slot(skeleton, e, e.local.basis.get_rotation_quaternion(), e.local.origin, e.scale, layers, smooth)
	for e in eyes:
		var local: Transform3D = e.local
		if on and e.parent >= 0:
			var parent := place * skeleton.get_bone_global_pose(e.parent)
			if v.length_squared() > EPS:
				var x := parent.basis.x
				var yaw := clampf(wrap_turn(atan2(v.z, v.x) / TAU - atan2(x.z, x.x) / TAU), -YAW_MAX, YAW_MAX)
				var pitch := clampf(wrap_turn(atan2(v.y, Vector2(v.x, v.z).length()) / TAU
						- atan2(x.y, Vector2(x.x, x.z).length()) / TAU), PITCH_MIN, PITCH_MAX)
				local = local * Transform3D(StageAnim.euler(pitch, yaw, 0.0), Vector3.ZERO)
		var basis := local.basis
		if mirror:
			basis.x = -basis.x
			basis.z = -basis.z
		_blend_slot(skeleton, e, basis.get_rotation_quaternion(), local.origin, e.scale, layers, smooth)


## FUN_001cbb98 on one face slot: the layers whose mask holds it blend the components their pose stores (the others stay the
## slot's own, the sampler's scratch), then the slot eases toward last frame's local pose.
func _blend_slot(skeleton: Skeleton3D, e: Dictionary, q: Quaternion, t: Vector3, sc: Vector3, layers: Array,
		smooth: PackedFloat32Array) -> void:
	var k: int = e.slot
	var q0 := q
	var t0 := t
	var s0 := sc
	if k >= 0:
		for L in layers:
			if int(L.mask) & (1 << k) == 0 or int(L.pose) < 0 or int(L.pose) >= poses.size():
				continue
			var w: float = (L.weights as PackedFloat32Array)[k]
			var rec: Dictionary = (poses[int(L.pose)] as Array)[k]
			var pq := q0
			if rec.has("r"):
				pq = Quaternion(rec.r[0], rec.r[1], rec.r[2], rec.r[3]).normalized()
			var pt: Vector3 = Vector3(rec.t[0], rec.t[1], rec.t[2]) if rec.has("t") else t0
			var ps: Vector3 = Vector3(rec.s[0], rec.s[1], rec.s[2]) if rec.has("s") else s0
			q = q.slerp(pq, w)
			t = t.lerp(pt, w)
			sc = sc.lerp(ps, w)
		if k < smooth.size() and smooth[k] > WEIGHT_EPS and prev.has(e.bone):
			var p: Array = prev[e.bone]
			q = q.slerp(p[0], smooth[k])
			t = t.lerp(p[1], smooth[k])
			sc = sc.lerp(p[2], smooth[k])
	prev[e.bone] = [q, t, sc]
	skeleton.set_bone_pose_position(e.bone, t)
	skeleton.set_bone_pose_rotation(e.bone, q)
	skeleton.set_bone_pose_scale(e.bone, sc)


## x - (int)(x +- 0.5): the difference of two headings in -0.5 .. 0.5 turns (truncation toward zero, as the EE).
static func wrap_turn(x: float) -> float:
	return x - float(int(x + 0.5 if x > 0.0 else x - 0.5))
