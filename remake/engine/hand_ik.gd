class_name HandIK
extends RefCounted
## The fighter's two-bone IK (docs/formats/animation.md 4, A10 FUN_001c5900 with the targets of FUN_001c5f00): while the motion's
## IK flag is on (pose object +0xbe0 = fighter +0x1d60, whatever the weapon: FighterPose.hand_ik), the clips' slots 23 / 24
## (positions of `te_r` / `te_l` in the frame of `sakotsu_r` / `sakotsu_l`, x the fighter size +0x3c0 = x of `mune2`'s translation
## / 0.13) become the targets of the chains (end, mid, root) = (`te_r`, `ude_r`, `kata_r`) and (`te_l`, `ude_l`, `kata_l`) with
## weight 1 (else 0); the look's ankles take chains 2 / 3 (FighterPose.LOOK_LEGS). Matrices are the bones' world (model-space)
## transforms; bones point along their local +x.

const CHAINS := [["te_r", "ude_r", "kata_r", "sakotsu_r"], ["te_l", "ude_l", "kata_l", "sakotsu_l"]]   # DAT_004c3400 entries 0, 1
const SIZE_REF := 0.12999998            # FUN_001c4a48: +0x3c0 = x of the slot-1 translation / 0.13
const EPS := 9.999999e-13


## IK target `k` (0: te_r, 1: te_l; the clip's slot 23 / 24) of a clip's targets `tg` (motions glb extras.sc3_ik: step, r, l) at
## `frames` into the clip: the samples stored every `step` frames, lerped, in the frame of sakotsu and not x the fighter size.
## The decoded arrays are kept in `tg`.
static func target(tg: Dictionary, k: int, frames: float) -> Vector3:
	var key: String = ["r", "l"][k]
	var v: PackedFloat32Array = tg.get("_" + key, PackedFloat32Array())
	if v.is_empty():
		v = Marshalls.base64_to_raw(str(tg.get(key, ""))).to_float32_array()
		tg["_" + key] = v
	var n := v.size() / 3
	if n == 0:
		return Vector3.ZERO
	var t := frames / float(tg.step)
	var i := clampi(int(t), 0, n - 1)
	var j := mini(i + 1, n - 1)
	var f := clampf(t - float(i), 0.0, 1.0)
	return Vector3(v[3 * i], v[3 * i + 1], v[3 * i + 2]).lerp(Vector3(v[3 * j], v[3 * j + 1], v[3 * j + 2]), f)


## A chain's length +4 / +8: FUN_001030b0 of a bone's bind translation (FUN_001c4a48 at every model load).
static func length(bind: Vector3) -> float:
	return StageAnim.f32(sqrt(StageAnim.fpu_dot(bind, bind)))


## The mid joint in the chain's plane (x along the root -> end line, y off it) at the distance `dist` = sqrt(d2), step by step as
## the FPU takes it: x = ((d2 + l_mid^2) - l_end^2) / (dist + dist), y = sqrt(|l_mid^2 - x^2|).
static func bend_at(d2: float, dist: float, l_end: float, l_mid: float) -> Vector2:
	var m2 := StageAnim.chop(l_mid * l_mid)
	var e2 := StageAnim.chop(l_end * l_end)
	var x := StageAnim.f32(StageAnim.fpu_add(StageAnim.fpu_add(d2, m2), -e2) / StageAnim.fpu_add(dist, dist))
	return Vector2(x, sqrt(absf(StageAnim.fpu_add(m2, -StageAnim.chop(x * x)))))


## FUN_001c5900 for one chain: -> [root, mid, end] world transforms. `l_end` = length of the end bone's translation (+4: the
## forearm), `l_mid` = the mid bone's (+8: the upper arm), as `length` gives them; `flip` (byte 3; the legs) keeps the end's rotation
## relative to the mid.  The bend (d2, dist, x, y) runs in the EE's arithmetic: near a straight limb y is the root of a difference
## that the rounding fills, so a leg out of reach still bends by 0.17 / 0.24 mm there (docs/formats/animation.md 4); the turns,
## whose errors do not grow, stay in the engine's floats.
static func solve(root: Transform3D, mid: Transform3D, end: Transform3D, target: Vector3, weight: float, l_end: float,
		l_mid: float, flip := false) -> Array:
	var keep := mid.affine_inverse() * end                 # FUN_00100fa8 / FUN_00101110: the end under the mid
	var t := target                                        # FUN_00103050: end - end w + target w, the target itself at 1
	if weight != 1.0:
		t = StageAnim._sum3(StageAnim._sum3(end.origin, -StageAnim._chop_scale3(end.origin, weight)), StageAnim._chop_scale3(target, weight))
	var s := root.origin
	var pole := mid.basis.z * (-1.0 if flip else 1.0)
	var d := StageAnim._sum3(t, -s)
	var d2 := StageAnim.fpu_dot(d, d)                      # FUN_001030d8
	if d2 < EPS:
		return [root, mid, end]
	var n := pole.cross(d)
	if n.length_squared() < EPS:
		return [root, mid, end]
	var dist := StageAnim.f32(sqrt(d2))                    # sqrt.s
	var dn := d / dist
	var nn := n.normalized()
	var p := dn.cross(nn)
	var frame := Transform3D(Basis(dn, nn, p), s)
	var reach := StageAnim.fpu_add(l_end, l_mid)
	if reach < dist:
		t = frame * Vector3(reach, 0, 0)
		d2 = StageAnim.chop(reach * reach)
		dist = reach
	var bend := bend_at(d2, dist, l_end, l_mid)
	var x := bend.x
	var y := bend.y
	var elbow := frame * Vector3(x, y, 0)
	var u := (elbow - s).normalized()
	var pp := p * (-1.0 if flip else 1.0)
	var root2 := Transform3D(Basis(u, pp.cross(u), pp), s)
	var v := (t - elbow).normalized()
	var mid2 := Transform3D(Basis(v, pp.cross(v), pp), elbow)
	var end2 := end
	if flip:
		end2 = mid2 * keep
	end2.origin = mid2 * Vector3(l_end, 0, 0)
	return [root2, mid2, end2]
