class_name LegIK
extends RefCounted
## The legs at the end of the ground pass (docs/06-combat-logic.md 8.0.6; A10 addresses) on the fighter's current matrix array
## in the MotionVM memory model: FUN_001de258 plants the feet (the leg chains 6 / 7 of the pose object, fighter +0x1180 +
## 0xc30 + 0x30 ch: their targets follow the ankles, or stay where the foot touched while the plant weight +0x461c / +0x462c
## holds), then the leg part of FUN_001c76a8: the body rises by a positive height correction, the targets' heights come from
## the floor under the feet (or a drop toward the root's floor), the chains are solved (FUN_001c5900, knees bending forward),
## the upper body leans over a drop before the head, the ankles and toes pitch to the floor under their soles; the weapon slots
## ride the pass in their parents' frames (_weapons_local / _weapons_world).  The evaluator's hand chains 0 / 1 are FighterPose's;
## the pass's own hand chains 4 / 5 hold the hands of a fighter knocked off the ground where the hit found them (HitReact's
## FUN_001de628), their weight decaying by 0.82 a frame.  The pose blend that ends FUN_001c76a8 (FUN_001c73a8 [B03 0x1c7380]) is
## PoseBlend, run by GroundPass after `solve`.

const POSE := 0x1180
const CHAINS := 0xc30                     # pose object: 8 chain records of 0x30 {end, mid, root, flip bytes, l_end, l_mid, -, target, -, weight}
const CHAIN := 0x30
const L_END := 4                          # a chain's lengths (HandIK.length of the end's and the mid's bind translations), the model's:
const L_MID := 8                          # set_lengths
const LEGS := [[17, 16, 15, 18], [21, 20, 19, 22]]   # chains 6 / 7: ankle, knee, hip; the toe
const HANDS := [[9, 8, 7], [13, 12, 11]]  # chains 4 / 5: hand, elbow, shoulder (B03 0x4c2e00, as chains 0 / 1), unflipped
const CB := 0x1f30                        # the contact block of FUN_001c8f68 (GroundPass)
const WEAPON := 23                        # the weapon slots 23 .. 31, parents in WeaponTable (fighter +0x1d64)
const SOLE := Vector2(0.12899998, -0.13199998)   # the sole point under the ankle (x the hip scale +0x3c4)
const TOE := Vector2(0.09599999, -0.13199998)
const TOE_TIP := 0.12999998
const ANKLE_REST := 0.12682928            # the ankle's rest pitch (turns)
const DROP := 0.39999998
const EPS := 9.999999e-13

var vm: MotionVM
var m: EeMem
var floors: StagePush


func _init(machine: MotionVM, floor_src: StagePush) -> void:
	vm = machine
	m = machine.m
	floors = floor_src


func _arr(f: int) -> int:
	return f + WorldStep.ARRAYS + m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE


## The chains' lengths of the fighter at `f` (FUN_001c4a48 at the model's load): `l` = [+4, +8] of the chains 0 .. 3, the
## evaluator's (FighterPose.chain_lengths); the chains 4 .. 7, this pass's, are the same limbs.
static func set_lengths(mem: EeMem, f: int, l: PackedFloat32Array) -> void:
	for ch in 8:
		var c := f + POSE + CHAINS + CHAIN * ch
		mem.wf(c + L_END, l[2 * (ch & 3)])
		mem.wf(c + L_MID, l[2 * (ch & 3) + 1])


func get_slot(f: int, s: int) -> Transform3D:
	return m.xf(_arr(f) + WorldStep.SLOT * s)


func set_slot(f: int, s: int, t: Transform3D) -> void:
	m.put_xf(_arr(f) + WorldStep.SLOT * s, t, true)


func _w(i: int) -> int:                   # contact block word i
	return 4 * i


func _floor(x: float, z: float) -> Array:
	return floors.floor_at(x, z, 0)


static func rot(a: float, b: float, c: float) -> Basis:
	return Basis(Vector3.RIGHT, a * TAU) * Basis(Vector3.UP, b * TAU) * Basis(Vector3.BACK, c * TAU)


## FUN_00101fa8: [x, y, z] turns of rot(x, y, z).
static func euler(bs: Basis) -> Array:
	if absf(bs[2].y) >= 1e-6 or absf(bs[2].z) >= 1e-6:
		var c := atan2(-bs[1].x, bs[0].x) / TAU
		var a := atan2(-bs[2].y, bs[2].z) / TAU
		var h := bs[0].x / cos(c * TAU) if absf(bs[1].x) < absf(bs[0].x) else -bs[1].x / sin(c * TAU)
		return [a, atan2(bs[2].x, h) / TAU, c]
	return [atan2(bs[1].z, bs[1].y) / TAU, -0.25 if bs[2].x < 0.0 else 0.25, 0.0]


## FUN_001cc6e8: p moves along `dir` to where |p - c| = sqrt(r2), when it can.
static func _onto(p: Vector3, c: Vector3, dir: Vector3, r2: float) -> Array:
	var d := p - c
	var t := dir.dot(d)
	var k := t * t - d.length_squared() + r2
	if k < 0.0:
		return [p, false]
	return [p + dir * (sqrt(k) - t), true]


## FUN_001c89a0: the lower of two sole points of the ankle over the floor (+ the slope offset): [height over the floor, over
## slot 0].
func toe_height(f: int, ankle: int) -> Array:
	var s := m.f32(f + POSE + 0x3c4)
	var t := get_slot(f, ankle)
	var add := m.f32(f + CB + _w(0x37))
	var p1 := t * Vector3(SOLE.x * s, SOLE.y * s, 0.0)
	var p2 := t * Vector3(SOLE.x * s, 0.08999999 * s, 0.0)
	var h1: float = _floor(p1.x, p1.z)[0] + add
	var h2: float = _floor(p2.x, p2.z)[0] + add
	var y := p2.y
	var fl := h2
	if p1.y - h1 <= p2.y - h2:
		y = p1.y
		fl = h1
	return [y - fl, y - get_slot(f, 0).origin.y]


func _chain(f: int, ch: int) -> int:
	return f + POSE + CHAINS + CHAIN * ch


## FUN_001de258: the feet's plant (a model loaded, +0x3d90).
func plant(f: int) -> void:
	if m.u32(f + 0x3d90) == 0:
		return
	if m.u8(f + 0x2382) != 0:
		var v := m.f32(_chain(f, 4) + 0x1c)
		if v > 0.00099999993:
			for ch in range(4, 8):
				m.wf(_chain(f, ch) + 0x20, v * 0.81999999)
				m.wf(_chain(f, ch) + 0x1c, v * 0.81999999)
				if ch < 7:
					v = m.f32(_chain(f, ch + 1) + 0x1c)
		else:
			m.wf(_chain(f, 4) + 0x1c, 0.0)
			for k in 2:
				var a := get_slot(f, LEGS[k][0]).origin
				m.wf(f + 0x4590 + 0x10 * k, a.x)
				m.wf(f + 0x4598 + 0x10 * k, a.z)
				m.wf(_chain(f, 6 + k) + 0x10, a.x)
				m.wf(_chain(f, 6 + k) + 0x18, a.z)
		return
	var dr := Vector2(get_slot(f, 17).origin.x - m.f32(f + 0x4590), get_slot(f, 17).origin.z - m.f32(f + 0x4598)).length()
	var dl := Vector2(get_slot(f, 21).origin.x - m.f32(f + 0x45a0), get_slot(f, 21).origin.z - m.f32(f + 0x45a8)).length()
	var moving := 6 if dr > dl else 7
	m.wf(_chain(f, 4) + 0x20, 0.0)
	m.wf(_chain(f, 5) + 0x20, 0.0)
	for k in 2:
		var ch := 6 + k
		var c := _chain(f, ch)
		var st := f + 0x10 * ch
		var h: float = toe_height(f, LEGS[k][0])[0]
		m.wf(c + 0x20, 1.0)
		if m.u8(f + 0x2376) == 0:
			m.wf(st + 0x45bc, 0.0)
		else:
			var w := m.f32(st + 0x45bc)
			if -h >= 0.0 and moving != ch:
				m.wf(st + 0x45bc, 0.99000001)
			else:
				w -= 0.19 if w > 0.0 else 0.079999998
				m.wf(st + 0x45bc, maxf(EeMem.f(w), -1.0))
		var t := get_slot(f, LEGS[k][0])
		m.wf(st + 0x45b0, t.origin.x)
		m.wf(st + 0x45b8, t.origin.z)
		m.wf(c + 0x14, t.origin.y)
		m.wf(st + 0x45b4, t.origin.y)
		var w := m.f32(st + 0x45bc)
		if w >= 0.0:
			m.wf(c + 0x10, m.f32(c + 0x10) + (t.origin.x - m.f32(c + 0x10)) * (1.0 - w))
			m.wf(c + 0x18, m.f32(c + 0x18) + (t.origin.z - m.f32(c + 0x18)) * (1.0 - w))
		else:
			t.origin.x += m.f32(f + 0x44a0) * 0.5 * -w
			t.origin.z += m.f32(f + 0x44a8) * 0.5 * -w
			set_slot(f, LEGS[k][0], t)
			m.wf(c + 0x10, t.origin.x)
			m.wf(c + 0x18, t.origin.z)
		var a := get_slot(f, LEGS[k][0]).origin
		m.wf(f + 0x4530 + 0x10 * ch, a.x)
		m.wf(f + 0x4538 + 0x10 * ch, a.z)
		m.wf(f + 0x4534 + 0x10 * ch, a.y)
	if m.u8(f + 0x23a2) != 0:
		for i in [0x30, 0x31, 0x32, 0x37, 0x34, 0x33, 0x36, 0x35]:   # FUN_001c9748
			m.w32(f + CB + _w(i), 0)
		for ch in range(4, 8):
			m.wf(_chain(f, ch) + 0x20, 0.0)


## FUN_001c76a8 [B03 0x1c7680] on the current array (B03's FUN_001de678 skips it for a rung-out fighter, flag 0x33: GroundPass):
## the weapon slots go into their parents' frames, a positive height correction (contact block words 0x30 / 0x31) lifts all 32
## slots, the legs' part, then the weapons back on their parents.  A weapon on a parent so rises twice: with the parent, and by
## the same height along the parent's y axis (its local's translation y) [C code; C capture: motion_pads1.json's Cassandra, the
## weapon in its parent's frame off by the captured +0x1ff4], and it follows the lean and the legs of this pass.
func solve(f: int) -> void:
	var rows := _weapons_local(f)
	var cb := f + CB
	if m.s32(cb + _w(0x30)) != 0:
		var h := m.f32(cb + _w(0x31))
		if h >= 0.0:
			for s in WorldStep.SLOTS:
				var t := get_slot(f, s)
				t.origin.y += h
				set_slot(f, s, t)
		_targets(f)
		_lean(f)
	for ch in range(0, 4):
		m.wf(_chain(f, ch) + 0x20, 0.0)
	for k in 2:
		_solve_chain(f, 4 + k, HANDS[k], false)
	for k in 2:
		_solve_chain(f, 6 + k, LEGS[k], true)
	_ankles(f)
	_toes(f)
	_weapons_world(f, rows)


## FUN_001c5900 [B03 0x1c58d8] for chain `ch` of the slots `ids` = [end, mid, root, ..] on its world target, weight +0x20.
func _solve_chain(f: int, ch: int, ids: Array, flip: bool) -> void:
	var c := _chain(f, ch)
	var w := m.f32(c + 0x20)
	if w <= 1e-6:
		return
	var top := get_slot(f, ids[2])
	var mid := get_slot(f, ids[1])
	var end := get_slot(f, ids[0])
	var target := Vector3(m.f32(c + 0x10), m.f32(c + 0x14), m.f32(c + 0x18))
	var out: Array = HandIK.solve(top, mid, end, target, w, m.f32(c + L_END), m.f32(c + L_MID), flip)
	set_slot(f, ids[2], out[0])
	set_slot(f, ids[1], out[1])
	set_slot(f, ids[0], out[2])


## FUN_001c76a8's start: the weapon slots' rows normalised (FUN_001023a8: the evaluator's FUN_001c73a8 scaled them by +0x3c4 x
## the weapon's scale vector), then each, slot 31 first, into its table parent's frame (the slot x the parent's inverse,
## FUN_00100ff0; a parent of -1 leaves the slot in the world).  Returns the rows' lengths.
func _weapons_local(f: int) -> Array[Vector3]:
	var rows: Array[Vector3] = []
	for k in WeaponTable.COUNT:
		var t := get_slot(f, WEAPON + k)
		rows.append(Vector3(t.basis.x.length(), t.basis.y.length(), t.basis.z.length()))
		set_slot(f, WEAPON + k, Transform3D(Basis(t.basis.x.normalized(), t.basis.y.normalized(), t.basis.z.normalized()), t.origin))
	for k in range(WeaponTable.COUNT - 1, -1, -1):
		var p := m.s8(f + WeaponTable.F_TABLE + k)
		if p >= 0:
			set_slot(f, WEAPON + k, inverse_rt(get_slot(f, p)) * get_slot(f, WEAPON + k))
	return rows


## FUN_001c76a8's end: each weapon slot, 23 first, back on its table parent (the local x the parent as this pass left it; a
## weapon parent still without its scale), then FUN_001c73a8's end scales every weapon slot's rows again by the lengths `rows`
## (+0x3c4 x the weapon's scale vector); the blend between them blends the rows without that scale (PoseBlend takes it out
## and puts it back).
func _weapons_world(f: int, rows: Array[Vector3]) -> void:
	for k in WeaponTable.COUNT:
		var p := m.s8(f + WeaponTable.F_TABLE + k)
		if p >= 0:
			set_slot(f, WEAPON + k, get_slot(f, p) * get_slot(f, WEAPON + k))
	for k in WeaponTable.COUNT:
		var t := get_slot(f, WEAPON + k)
		var r := rows[k]
		set_slot(f, WEAPON + k, Transform3D(Basis(t.basis.x * r.x, t.basis.y * r.y, t.basis.z * r.z), t.origin))


## FUN_00100ff0: the inverse of a rotation and translation (the rows' transpose; no scale).
static func inverse_rt(t: Transform3D) -> Transform3D:
	var bt := t.basis.transposed()
	return Transform3D(bt, -(bt * t.origin))


## The targets' heights: a smoothed floor under each foot (entries 1 / 2 of the contact block), or toward the root's floor
## (word 0x13) less a share of the leg when the foot stands over a drop of 0.4 m.
func _targets(f: int) -> void:
	var cb := f + CB
	var root_fl := m.f32(cb + _w(0x13))
	for k in 2:
		var e := cb + 0x18 * (1 + k)
		var v := m.f32(e + 4)
		if m.s32(cb + _w(0x32)) != 0 and m.f32(e + 4) <= m.f32(e):
			continue
		v = v * 0.25 + m.f32(e + 20) * 0.75
		if v - root_fl < -DROP:
			var knee_fl := m.f32(cb + 0x18 * (5 + k) + 4)
			if knee_fl - root_fl < -DROP:
				var d := get_slot(f, 15 + 4 * k).origin.distance_to(get_slot(f, LEGS[k][0]).origin)
				d = -d * (0.34292912 if get_slot(f, 2).basis.y.y >= 0.0 else 0.98480773)
				v = d + root_fl
			else:
				v = root_fl
			v = v * 0.25 + m.f32(e + 20) * 0.75
		var c := _chain(f, 6 + k)
		m.wf(c + 0x14, m.f32(e + 16) + v)
		m.wf(e + 20, v)
		m.wf(c + 0x20, 1.0)


## The lean over a drop before the head (entry 4 = the point 0.15 m before the head): slots 2 .. 13 turn about the root
## toward the lowered head height, at most 45 degrees (35 against the body's tilt; the quaternion's half turns 22.5 / 17.5).
func _lean(f: int) -> void:
	var cb := f + CB
	var e4 := cb + 0x18 * 4
	var e7 := cb + 0x18 * 7
	var root_fl := m.f32(cb + _w(0x13))
	if m.f32(e4 + 4) - root_fl < -DROP and m.s32(cb + 0x18 * 3 + 8) != 0:
		if m.f32(e7 + 4) - root_fl < -DROP:
			m.wf(e4 + 4, root_fl - DROP)
		else:
			m.wf(e4 + 4, (root_fl - DROP) * 0.25 + m.f32(e7 + 4) * 0.75)
			m.wf(e4 + 20, m.f32(e4 + 20) * 0.25 + m.f32(e7 + 20) * 0.75)
		var p := get_slot(f, 5) * Vector3(0.0, 0.0, 0.19999999)
		var q := get_slot(f, 1).origin
		var d := p - q
		var v := m.f32(e4 + 4) * 0.25 + m.f32(e4 + 20) * 0.75
		m.wf(e4 + 20, v)
		var t := Vector3(d.x, m.f32(e4 + 16) + v - q.y, d.z)
		var quat := Quaternion(d.normalized(), t.normalized()) if d.length() > 0.0 and t.length() > 0.0 else Quaternion.IDENTITY
		var up := get_slot(f, 2).basis.y.y
		var same := (up >= 0.0 and t.y - d.y >= 0.0) or (up < 0.0 and t.y - d.y < 0.0)
		var lim_w := 0.9238795 if same else 0.95371693
		var lim_s := 0.38268343 if same else 0.3007058
		if quat.w < lim_w:
			var axis := d.cross(t)
			if axis.length() > 0.0:
				axis = axis.normalized() * lim_s
				quat = Quaternion(axis.x, axis.y, axis.z, lim_w)
		var r := Transform3D(Basis(quat), Vector3.ZERO)
		r.origin = q - r.basis * q
		for s in range(2, 14):
			set_slot(f, s, r * get_slot(f, s))
		return
	m.wf(e4 + 20, root_fl * 0.25 + m.f32(e4 + 20) * 0.75)
	m.wf(e7 + 20, root_fl * 0.25 + m.f32(e7 + 20) * 0.75)


## The ankles pitch to the floor under their sole points: free (the floor under the sole) keeps the pose's pitch, pressed
## turns the foot onto the floor within -0.21 .. -0.0435 turns of the rest; smoothed by 1/4 (pose +0xe84 / +0xe88).
func _ankles(f: int) -> void:
	var s := m.f32(f + POSE + 0x3c4)
	var add := m.f32(f + CB + _w(0x37))
	for k in 2:
		var ankle := get_slot(f, LEGS[k][0])
		var knee := get_slot(f, LEGS[k][1])
		var p := ankle * Vector3(SOLE.x * s, SOLE.y * s, 0.0)
		var q := _floor(p.x, p.z)
		var fl: float = q[0] + add
		var e := []
		if fl <= p.y or absf(p.y - fl) <= 0.0049999999:
			e = euler(knee.basis.inverse() * ankle.basis)
			e[2] -= ANKLE_REST
		else:
			p.y = maxf(p.y, fl)
			var n := _normal(q)
			var side := ankle.basis.z.cross(n)
			side = side.normalized() if side.length_squared() >= EPS else -ankle.basis.y
			var r: Array = _onto(p, ankle.origin, side, s * 0.03406499 * s)
			var dir: Vector3 = ((r[0] as Vector3) - ankle.origin).normalized()
			var z := ankle.basis.z
			e = euler(knee.basis.inverse() * Basis(dir, z.cross(dir), z))
			e[2] = clampf(e[2], -0.21016261, -0.043495953) if r[1] else -0.043495953
		var at := f + POSE + 0xe84 + 4 * k
		e[2] = e[2] * 0.25 + m.f32(at) * 0.75
		m.wf(at, e[2])
		ankle.basis = knee.basis * rot(e[0], e[1], e[2] + ANKLE_REST)
		set_slot(f, LEGS[k][0], ankle)


## The toes: placed again under the ankle (a quarter turn, the toe offset), then pitched up by the floor under their tip
## within -0.44 .. -0.25 turns (smoothed, pose +0xe7c / +0xe80).
func _toes(f: int) -> void:
	var s := m.f32(f + POSE + 0x3c4)
	var place := Transform3D(Basis(Vector3.BACK, -0.25 * TAU), Vector3(TOE.x * s, TOE.y * s, 0.0))
	for k in 2:
		set_slot(f, LEGS[k][3], get_slot(f, LEGS[k][0]) * place)
	for k in 2:
		var ankle := get_slot(f, LEGS[k][0])
		var toe := get_slot(f, LEGS[k][3])
		var p := toe * Vector3(TOE_TIP * s, 0.0, 0.0)
		var q := _floor(p.x, p.z)
		var e := [0.0, 0.0, -0.25]
		if p.y < q[0]:
			p.y = q[0]
			var side := toe.basis.z.cross(_normal(q))
			var r: Array = _onto(p, toe.origin, side, TOE_TIP * s * TOE_TIP * s)
			var dir: Vector3 = ((r[0] as Vector3) - toe.origin).normalized()
			var z := toe.basis.z
			e = euler(ankle.basis.inverse() * Basis(dir, z.cross(dir), z))
			e[2] = clampf(e[2], -0.44444442, -0.25)
		var at := f + POSE + 0xe7c + 4 * k
		e[2] = e[2] * 0.25 + m.f32(at) * 0.75
		m.wf(at, e[2])
		toe.basis = ankle.basis * rot(e[0], e[1], e[2])
		set_slot(f, LEGS[k][3], toe)


## The floor polygon's normal (up without one).
func _normal(q: Array) -> Vector3:
	var p: int = q[1]
	return Vector3(m.f32(p + 0x30), m.f32(p + 0x34), m.f32(p + 0x38)) if p != 0 else Vector3.UP
