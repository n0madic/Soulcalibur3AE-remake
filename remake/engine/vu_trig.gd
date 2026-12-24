class_name VuTrig
extends RefCounted
## The engine's VU0 trigonometry, step for step (B03, the micro memory's programs 0, 7 and 0x1e; angles in turns):
## * `sin_t(x)` FUN_001009b8 and `cos_t(x)` FUN_00100aa8: program 0, the angle folded into a quarter turn on the FPU;
## * `sincos(a)` FUN_00100ae0: program 7 on both phases at once;
## * `yaw_rows(a)` FUN_001012b0, `pitch_rows(a)` FUN_00101178: the rows of the rotation about y, about x (program 7);
## * `euler_rows(v)` FUN_00101638: the rows of Rz(z) Ry(y) Rx(x) (program 0), `rows_mul(rows, v)` FUN_00102f60;
## * `turn_y(a, v)` FUN_00100438 + FUN_00102fb0: v turned about y by the half-angle quaternion (program 7);
## * `atan_t(y, x)` FUN_00100c28: program 0x1e on (|y|, |x|) and the EE's quadrant step.
## VU and FPU products and sums round toward zero (StageAnim.chop / chop_add; fpu_add for the FPU's add.s / sub.s); the arc
## tangent's quotient (VU DIV) is taken toward zero [L].  The other users of these functions in the port keep the native
## approximations (StageAnim.sin_t, BoutCamera.atan_t).

const HALF_PI := 0x3fc90fdb               # program 0's scale (quarter turns -> radians)
const TWO_PI := 0x40c90fdb                # program 7's (turns -> radians)
const SIN_C := [0x3c0bd0f0, 0xb9526c8f, 0x362e9bf5, 0xbe3367b3]
# program 0x1e: the polynomial's words, its offset pi / 4, the first term's factor and 1 / 2 pi
const AT_Y0 := 0xbddca708
const AT_X2 := 0xbeaaa61c
const AT_Y2 := 0x3cf58245
const AT_X4 := 0x3e9d4a15
const AT_Y4 := 0xbb84d7e7
const AT_X6 := 0x3d3e2971
const AT_X8 := 0x3e831493
const AT_QUARTER_PI := 0x3f490fdb
const AT_FIRST := 0x3f7ffff5
const AT_TURNS := 0x3e22f983


## FUN_001009b8.
static func sin_t(x: float) -> float:
	var q := StageAnim.chop(4.0 * absf(x))
	var n := int(q)
	var f := StageAnim.fpu_add(q, -float(n))
	if n & 1:
		f = StageAnim.fpu_add(1.0, -f)
	var r := _poly(StageAnim.chop(f * word(HALF_PI)))
	var sign := (_to_word(x) & 0x80000000) ^ (((n & 2) << 30) & 0x80000000)
	return word(_to_word(r) ^ sign)


## FUN_00100aa8: the cosine, sin_t(x + 1/4).
static func cos_t(x: float) -> float:
	return sin_t(StageAnim.fpu_add(x, 0.25))


## FUN_00100ae0: (sine, cosine).
static func sincos(a: float) -> Vector2:
	return Vector2(_half(StageAnim.chop_add(a, 0.25)), _half(StageAnim.chop_add(a, 0.5)))


## FUN_00100ae0's output for a phase v: program 7 of 0.75 - fr past half a turn of v's fraction fr, else of fr - 0.25.
static func _half(v: float) -> float:
	var fr := absf(StageAnim.chop_add(v, -float(int(v))))
	var u := StageAnim.chop_add(0.75, -fr) if fr > 0.5 else StageAnim.chop_add(fr, -0.25)
	return _poly(StageAnim.chop(u * word(TWO_PI)))


## FUN_001012b0: the rows x, y, z of the rotation about y by `a`: (cos, 0, -sin), (0, 1, 0), (sin, 0, cos).
static func yaw_rows(a: float) -> Array[Vector3]:
	var v := _axis_sincos(a)
	return [Vector3(v.y, 0.0, -v.x), Vector3(0.0, 1.0, 0.0), Vector3(v.x, 0.0, v.y)]


## FUN_00101178: the rows of the rotation about x by `a`: (1, 0, 0), (0, cos, sin), (0, -sin, cos).
static func pitch_rows(a: float) -> Basis:
	var v := _axis_sincos(a)
	return Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, v.y, v.x), Vector3(0.0, -v.x, v.y))


## The (sine, cosine) of the two.
static func _axis_sincos(a: float) -> Vector2:
	var half := 0.5 if _to_word(a) & 0x80000000 == 0 else -0.5
	var b := StageAnim.fpu_add(a, 0.25)
	return Vector2(_folded(StageAnim.fpu_add(a, -float(int(StageAnim.fpu_add(a, half))))),
			_folded(StageAnim.fpu_add(b, -float(int(StageAnim.fpu_add(b, half))))))


## FUN_00101638: the rows of Rz(z) Ry(y) Rx(x), angles in turns.  The last three triples are kept (0 and the two fighters' facings, asked
## for once per clip player).
static func euler_rows(v: Vector3) -> Array[Vector3]:
	for e in _euler_kept:
		if e[0] == v:
			return e[1]
	var sx := sin_t(v.x)
	var cx := cos_t(v.x)
	var sy := sin_t(v.y)
	var cy := cos_t(v.y)
	var sz := sin_t(v.z)
	var cz := cos_t(v.z)
	var p := Vector3(-sz, cz, 0.0)
	var q := Vector3(StageAnim.chop(cz * sy), StageAnim.chop(sz * sy), cy)
	var r1 := Vector3.ZERO
	var r2 := Vector3.ZERO
	for c in 3:
		r1[c] = StageAnim.chop_add(StageAnim.chop(p[c] * cx), StageAnim.chop(q[c] * sx))
		r2[c] = StageAnim.chop_add(StageAnim.chop(q[c] * cx), -StageAnim.chop(p[c] * sx))
	var rows: Array[Vector3] = [Vector3(StageAnim.chop(cz * cy), StageAnim.chop(sz * cy), -sy), r1, r2]
	if _euler_kept.size() > 2:
		_euler_kept.pop_front()
	_euler_kept.append([v, rows])
	return rows


static var _euler_kept := []


## FUN_00102f60: v x the rows (vmulax / vmadday / vmaddz).
static func rows_mul(rows: Array[Vector3], v: Vector3) -> Vector3:
	var out := Vector3.ZERO
	for c in 3:
		var acc := StageAnim.chop_add(StageAnim.chop(rows[0][c] * v.x), StageAnim.chop(rows[1][c] * v.y))
		out[c] = StageAnim.chop_add(acc, StageAnim.chop(rows[2][c] * v.z))
	return out


## FUN_00100438 on the axis (0, 1, 0), q = (0, sin a/2, 0, cos a/2), then FUN_00102fb0: v c^2 + q (q . v) + 2 c (q x v) -
## (q x v) x q, term by term as the VU sums them (the terms of the axis' zeros left out: they add +-0).
## A turn by 0 is not the identity: the programs' cosine of 0 is 0x3f800001.
static func turn_y(a: float, v: Vector3) -> Vector3:
	var sc := sincos(StageAnim.chop(a * 0.5))
	var s := sc.x
	var c := sc.y
	var cc := StageAnim.chop(c * c)
	var x := StageAnim.chop(s * v.z)               # q x v = (x, 0, z)
	var z := -StageAnim.chop(v.x * s)
	var out := Vector3(StageAnim.chop(v.x * cc), StageAnim.chop(v.y * cc), StageAnim.chop(v.z * cc))
	out.y = StageAnim.chop_add(out.y, StageAnim.chop(s * StageAnim.chop(s * v.y)))
	for k in 2:
		out.x = StageAnim.chop_add(out.x, StageAnim.chop(x * c))
		out.z = StageAnim.chop_add(out.z, StageAnim.chop(z * c))
	out.x = StageAnim.chop_add(out.x, StageAnim.chop(s * z))
	out.z = StageAnim.chop_add(out.z, -StageAnim.chop(x * s))
	return out


## FUN_001012b0's fold of a phase into [-1/4, 1/4], then program 7.
static func _folded(v: float) -> float:
	if 0.25 < v:
		v = StageAnim.fpu_add(0.5, -v)
	elif v < -0.25:
		v = StageAnim.fpu_add(-0.5, -v)
	return _poly(StageAnim.chop(v * word(TWO_PI)))


## FUN_00100c28(y, x): atan2(y, x) in turns (-0.5 .. 0.5), 0 for two zeros.
static func atan_t(y: float, x: float) -> float:
	var ay := absf(y)
	var ax := absf(x)
	if ay == 0.0 and ax == 0.0:
		return 0.0
	var q := StageAnim.chop(StageAnim.chop_add(ay, -ax) / StageAnim.chop_add(ay, ax))
	var q2 := StageAnim.chop(q * q)
	var q4 := StageAnim.chop(q2 * q2)
	var acc := StageAnim.chop(q2 * word(AT_X2))
	var low := StageAnim.chop_add(word(AT_Y0), StageAnim.chop(q2 * word(AT_Y2)))
	var q6 := StageAnim.chop(q4 * q2)
	var s2 := StageAnim.chop_add(q4, q2)
	acc = StageAnim.chop_add(acc, StageAnim.chop(q4 * word(AT_X4)))
	low = StageAnim.chop_add(low, StageAnim.chop(q4 * word(AT_Y4)))
	var q8 := StageAnim.chop(q6 * q2)
	var s3 := StageAnim.chop_add(s2, q6)
	acc = StageAnim.chop_add(acc, StageAnim.chop(q6 * word(AT_X6)))
	low = StageAnim.chop(low * s2)
	acc = StageAnim.chop_add(acc, StageAnim.chop(q8 * word(AT_X8)))
	var rest := StageAnim.chop_add(acc, StageAnim.chop(s3 * low))
	var r := StageAnim.chop_add(word(AT_QUARTER_PI), StageAnim.chop(q * word(AT_FIRST)))
	r = StageAnim.chop_add(r, StageAnim.chop(rest * q))
	var turns := StageAnim.chop(r * word(AT_TURNS))
	var ys := _to_word(y) & 0x80000000 != 0
	var xs := _to_word(x) & 0x80000000 != 0
	if ys:
		return StageAnim.fpu_add(turns, -0.5) if xs else -turns
	return StageAnim.fpu_add(0.5, -turns) if xs else turns


## The sine's polynomial of programs 0 and 7: x + t x with t = x^2 c4 + (x^4 + x^2) (c1 + x^2 c2 + x^4 c3).
static func _poly(x: float) -> float:
	var x2 := StageAnim.chop(x * x)
	var x4 := StageAnim.chop(x2 * x2)
	var p := StageAnim.chop_add(word(SIN_C[0]), StageAnim.chop(x2 * word(SIN_C[1])))
	p = StageAnim.chop_add(p, StageAnim.chop(x4 * word(SIN_C[2])))
	var s := StageAnim.chop_add(x4, x2)
	var t := StageAnim.chop_add(StageAnim.chop(x2 * word(SIN_C[3])), StageAnim.chop(s * p))
	return StageAnim.chop_add(x, StageAnim.chop(t * x))


## The float of a word.
static func word(u: int) -> float:
	return PackedInt32Array([u]).to_byte_array().decode_float(0)


static func _to_word(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)
