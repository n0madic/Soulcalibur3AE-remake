class_name RootKeys
extends RefCounted
## The root slot's stored keys of a clip (channel type 0x13, FUN_001c39c8 [B03 0x1c39a0]; docs/formats/animation.md 2): per
## stored frame three translation shorts and the yaw short.  The clip's import (FighterPose.load_glb, the editor's) holds them
## resampled to every frame; the shorts come back exactly by rounding (all 1890894 translation and 630298 yaw shorts of the
## shipped packs), so the root's motion and yaw run in the game's own arithmetic: the VU's and FPU's sums and products,
## rounded toward zero.

const FINE := 6.25e-5                     # metres per step of a clip with header flag 0x4000
const FINE_WORD := 0x3883126e             # ... as the game multiplies
const COARSE := 16                        # a clip without the flag steps 1 mm = 16 fine steps
const COARSE_WORD := 0x3a83126e
const OFF_STEP := 0.02                    # a key further than this from a multiple of 16 fine steps is a fine one
const META := &"sc3_root_keys"

var step := 1                             # frames per stored frame (header flags 4 / 8: 2 / 4)
var unit := 0.0                           # the game's factor, short -> metres
var pos := PackedVector3Array()           # the shorts
var yaw := PackedFloat32Array()           # turns (short x 2^-16)


## The keys of animation `a`, whose record in the motions glb's extras.sc3_ik is `ik` (its `step`; the IK targets share the
## clip's unit); null when the clip does not store the root slot.  Kept on the animation.
static func of(a: Animation, ik: Dictionary) -> RootKeys:
	if a == null:
		return null
	if a.has_meta(META):
		return a.get_meta(META)
	var tp := -1
	var tr := -1
	for i in a.get_track_count():
		if str(a.track_get_path(i)).ends_with("root_motion"):
			if a.track_get_type(i) == Animation.TYPE_POSITION_3D:
				tp = i
			elif a.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				tr = i
	var out: RootKeys = null
	if tp >= 0 and tr >= 0:
		out = RootKeys.new()
		out._read(a, tp, tr, ik)
	a.set_meta(META, out)
	return out


## Keys given as they are stored (tests): translation shorts, yaws in turns.
static func made(shorts: PackedVector3Array, turns: PackedFloat32Array, fine := false, every := 1) -> RootKeys:
	var k := RootKeys.new()
	k.pos = shorts
	k.yaw = turns
	k.step = every
	k.unit = VuTrig.word(FINE_WORD if fine else COARSE_WORD)
	return k


func _read(a: Animation, tp: int, tr: int, ik: Dictionary) -> void:
	step = int(ik.get("step", 1))
	var n := (a.track_get_key_count(tp) - 1) / step + 1
	var fine := false
	pos.resize(n)
	yaw.resize(n)
	for k in n:
		var v: Vector3 = (a.track_get_key_value(tp, k * step) as Vector3) / FINE
		pos[k] = v
		fine = fine or _off(v.x) or _off(v.y) or _off(v.z)
		var q: Quaternion = a.track_get_key_value(tr, k * step)
		yaw[k] = wrapi(roundi(2.0 * atan2(q.y, q.w) / TAU * 65536.0), -0x8000, 0x8000) / 65536.0
	for h in ["r", "l"]:
		if not fine and ik.has(h):
			for v in Marshalls.base64_to_raw(ik[h]).to_float32_array():
				if _off(v / FINE):
					fine = true
					break
	unit = VuTrig.word(FINE_WORD if fine else COARSE_WORD)
	for k in n:
		pos[k] = (pos[k] if fine else pos[k] / COARSE).round()


static func _off(v: float) -> bool:
	return absf(v / COARSE - roundf(v / COARSE)) > OFF_STEP


## FUN_001c3790: (the key at or before `frames`, the next one, the weight of the next); the last key has no next one and
## weighs itself.
func at(frames: float) -> Vector3:
	var last := yaw.size() - 1
	var t := clampf(StageAnim.chop(EeMem.f(frames) / step), 0.0, last)
	var k := int(t)
	return Vector3(k, k, 0.0) if last < k + 1 else Vector3(k, k + 1, StageAnim.fpu_add(t, -float(k)))


## The clip's yaw a at `frames` (B03 0x1c41ec): the base turn + the two keys (the one before moved by a turn when they lie
## more than half a turn apart) by the weight, wrapped, on the EE's FPU.
func yaw_at(frames: float, base: float) -> float:
	var w := at(frames)
	var now := yaw[int(w.x)]
	var next := yaw[int(w.y)]
	var d := StageAnim.fpu_add(now, -next)
	if d > 0.5:
		now = StageAnim.fpu_add(now, -1.0)
	elif d < -0.5:
		now = StageAnim.fpu_add(now, 1.0)
	var s := StageAnim.fpu_add(base, StageAnim.chop(next * w.z))
	return wrap_round(StageAnim.fpu_add(s, StageAnim.chop(now * StageAnim.fpu_add(1.0, -w.z))))


## The translation at `frames` in metres, turned about y by `turn` turns (base turn + the layer's +0x98): the keys' lerp
## FUN_00103050 on the shorts, x the unit (FUN_00102ed0), turned by FUN_00100438's quaternion (FUN_00102fb0), on the VU.
func pos_at(frames: float, turn: float) -> Vector3:
	var w := at(frames)
	var a := pos[int(w.x)]
	var b := pos[int(w.y)]
	var out := Vector3.ZERO
	for c in 3:
		var v := StageAnim.chop_add(a[c], -StageAnim.chop(a[c] * w.z))
		out[c] = StageAnim.chop(StageAnim.chop_add(v, StageAnim.chop(b[c] * w.z)) * unit)
	return VuTrig.turn_y(turn, out)


## The evaluator's wrap: v - int(v +- 0.5) (toward zero), then -1/2 goes to +1/2.
static func wrap_round(v: float) -> float:
	var r := StageAnim.fpu_add(v, -float(int(StageAnim.fpu_add(v, 0.5 if v > 0.0 else -0.5))))
	return StageAnim.fpu_add(r, 1.0) if r <= -0.5 else r
