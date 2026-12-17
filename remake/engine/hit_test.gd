class_name HitTest
extends RefCounted
## The hit detection of the world step (FUN_001b8d80, docs/06-combat-logic.md 8.0.5; B03 shape methods, A10 data addresses)
## on the MotionVM memory model: the hit shapes of both fighters (owner +0x210, a list through +0x10 built by FUN_001b8600 from
## the KH11 package) are moved to the matrix arrays (spheres FUN_001b9980; capsules FUN_001b9b38: the two end points into
## alternating pairs +0x40 / +0x50 and +0x60 / +0x70, so a capsule sweeps the quad between last frame's segment and this one's),
## the weapon / hand spheres of layers 6 / 7 grow 5 cm and drop 10 cm near the floor while a low attack runs, then every
## active shape of P1 tests every active shape of P2 (sphere: overlapping spheres; capsule: its quad's two triangles against
## a sphere, FUN_001b8378, or against the other quad's triangles, FUN_001b8070) and every capsule of P2 tests P1's shapes.  A
## hit sets the other shape's id bit in the hit mask of the shape's layer: owner +0x000 + 8 x layer (64 layers per fighter).

const LIST := 0x210                       # owner +0x210: the hit shapes, +0x20c the layer count (FUN_001b93f0)
const TOGGLE := 0x424a84                  # DAT_00424a84: the capsules' end point pair of this frame
const LAYERS := 64
const SPHERE := 0
const CAPSULE := 1
const TRAIL_LOW := 0.19999999             # the floor reach of the layer 6 / 7 spheres
const TRAIL_GROW := 0.049999997
const TRAIL_DROP := 0.099999994
const EPS := 9.999999e-13

var vm: MotionVM
var m: EeMem
var floors: StagePush


func _init(machine: MotionVM, floor_src: StagePush) -> void:
	vm = machine
	m = machine.m
	floors = floor_src


## The shapes of an owner's hit list, in order.
func shapes(owner: int) -> Array:
	var out := []
	var s := m.u32(owner + LIST)
	while s != 0 and m.has(s, 0x90) and out.size() < 0x100:
		out.append(s)
		s = m.u32(s + 0x10)
	return out


func _slot(arr: int, slot: int) -> Transform3D:
	var a := arr + 0x40 * slot
	return Transform3D(Basis(m.v3(a), m.v3(a + 16), m.v3(a + 32)), m.v3(a + 48))


## The shape's vtable +0x14 against matrix array `arr` (the fighter's current one).
func update(s: int, arr: int) -> void:
	if m.u8(s + 0xe) == SPHERE:                 # FUN_001b9980
		m.copy(s + 0x40, s + 0x30, 0x10)
		m.put_v3(s + 0x30, _slot(arr, m.s32(s + 0x5c)) * m.v3(s + 0x20))
	elif m.u8(s + 0xe) == CAPSULE:              # FUN_001b9b38
		var o := 0x20 * (m.u32(MotionVM.g(TOGGLE)) & 1)
		m.put_v3(s + 0x40 + o, _slot(arr, m.s32(s + 0x80)) * m.v3(s + 0x20))
		m.put_v3(s + 0x50 + o, _slot(arr, m.s32(s + 0x84)) * m.v3(s + 0x30))


## FUN_001b8d80's layer 6 / 7 rule: the sphere keeps its base radius (+0x54), 5 cm more and 10 cm lower within 0.2 m of the floor.
func _low(s: int) -> void:
	var c := m.v3(s + 0x30)
	var r := m.f32(s + 0x54)
	if c.y - floors.floor_at(c.x, c.z, 0)[0] < TRAIL_LOW:
		r += TRAIL_GROW
		m.wf(s + 0x34, c.y - TRAIL_DROP)
	m.wf(s + 0x50, r)


## FUN_001dcbd0: the layer-6 / 7 rule applies (mask 6 / 7) while the running attack's hit zones (+0x3b5c record +0, u64) miss
## those bits and the fighter is on its feet (flags 0x2390 / 0x2374 / 0x2373 off).
func low_attack(f: int, bits: int) -> bool:
	var a := m.u32(f + 0x3b5c)
	var mask := m.u64(a) if a != 0 and m.has(a, 8) else 0
	return mask & bits == 0 and m.u8(f + 0x2390) == 0 and m.u8(f + 0x2374) == 0 and m.u8(f + 0x2373) == 0


## FUN_001b8d80: owner o1 / o2 (fighter + 0x3df0), their current arrays, the four layer 6 / 7 rules (P1 6, P1 7, P2 6, P2 7).
## Writes the 64 hit masks of each owner.
func run(o1: int, arr1: int, o2: int, arr2: int, lows: Array) -> void:
	var m1 := PackedInt64Array()
	var m2 := PackedInt64Array()
	m1.resize(LAYERS)
	m2.resize(LAYERS)
	m.w32(MotionVM.g(TOGGLE), m.u32(MotionVM.g(TOGGLE)) ^ 1)
	var l1 := shapes(o1)
	var l2 := shapes(o2)
	for s in l1:
		update(s, arr1)
		if (m.u8(s + 0xf) == 6 and lows[0]) or (m.u8(s + 0xf) == 7 and lows[1]):
			_low(s)
	for s in l2:
		update(s, arr2)
		if (m.u8(s + 0xf) == 6 and lows[2]) or (m.u8(s + 0xf) == 7 and lows[3]):
			_low(s)
	var c1 := _snapshot(l1)                     # the shapes as the pairs read them (nothing writes them during the tests)
	var c2 := _snapshot(l2)
	for a in c1:
		if not a.on:
			continue
		for b in c2:
			if not b.on or m1[a.layer] & b.bit != 0:
				continue
			if _test(a, b):
				m1[a.layer] |= b.bit
				m2[b.layer] |= a.bit
	for b in c2:
		if not b.on or b.kind == SPHERE:
			continue
		for a in c1:
			if not a.on or m2[b.layer] & a.bit != 0:
				continue
			if _test(b, a):
				m2[b.layer] |= a.bit
				m1[a.layer] |= b.bit
	for k in LAYERS:
		m.w64(o1 + 8 * k, m1[k])
		m.w64(o2 + 8 * k, m2[k])


## Each shape's words for the pair tests: activity, kind, layer, id bit, centre and radius (spheres), the quad's corners and
## its two triangles (capsules: the vtable +0x2c, FUN_001b9d28 -> FUN_001b7c00; none for a sphere, FUN_001b9a80).
func _snapshot(l: Array) -> Array:
	var out := []
	for s in l:
		var k := m.u8(s + 0xe)
		var e := {on = m.u16(s + 0xc) != 0, kind = k, layer = m.u8(s + 0xf), bit = m.u64(s), c = m.v3(s + 0x30), r = m.f32(s + 0x50)}
		if k == CAPSULE:
			e.q = [m.v3(s + 0x40), m.v3(s + 0x50), m.v3(s + 0x60), m.v3(s + 0x70)]
			e.tris = quad_tris(e.on, e.q)
		out.append(e)
	return out


## A capsule's two triangles; none for an inactive shape: no pair test reads them, and its words may be stale (a captured
## state's inactive shape held non-finite corners).
static func quad_tris(on: bool, q: Array) -> Array:
	return [triangle(q[0], q[1], q[3]), triangle(q[2], q[3], q[0])] if on else []


## The vtable +0x1c of shape `a` against shape `b` (snapshots).
static func _test(a: Dictionary, b: Dictionary) -> bool:
	var tb: int = b.kind
	if a.kind == SPHERE:                        # B03 0x1b9998: spheres only
		if tb == 1 or tb == 2:
			return false
		var r: float = a.r + b.r
		return (a.c as Vector3).distance_squared_to(b.c) < r * r
	if a.kind != CAPSULE:
		return false
	if tb == CAPSULE:                           # B03 0x1b9bc0
		for t in a.tris:
			if tri_tri(t, b.q[0], b.q[1], b.q[2]) or tri_tri(t, b.q[1], b.q[2], b.q[3]):
				return true
		return false
	if tb == SPHERE:
		for t in a.tris:
			if sphere_tri(b.r, t, b.c):
				return true
	return false


## FUN_001b7c00: the triangle's frame (x along p0 -> p1, z its normal) and its corners there.
static func triangle(p0: Vector3, p1: Vector3, p2: Vector3) -> Dictionary:
	if p0.distance_squared_to(p1) < EPS and p0.distance_squared_to(p2) < EPS and p1.distance_squared_to(p2) < EPS:
		return {valid = false}
	var x := p1 - p0
	x = Vector3(1, 0, 0) if x.length_squared() < EPS else x.normalized()
	var e2 := p2 - p0
	if e2.length_squared() < EPS:
		e2 = Vector3(x.z, -x.x, x.y)
	var n := x.cross(e2)
	if n.length_squared() < EPS:
		e2 = Vector3(x.z, -x.x, x.y)
		n = x.cross(e2)
	n = n.normalized()
	var y := n.cross(x)
	var to_local := func(v: Vector3) -> Vector3:
		var d := v - p0
		return Vector3(d.dot(x), d.dot(y), d.dot(n))
	var a: Vector3 = to_local.call(p1)
	var b: Vector3 = to_local.call(p2)
	var e := b - a
	return {valid = true, p0 = p0, x = x, y = y, n = n, p1 = a, p2 = b, e = e, l2 = b.length_squared(), le = e.length_squared(),
			nondeg = absf(_cross3(a, b, Vector3.ZERO)) > 1e-6}


## FUN_001b7bc8: the 2D cross product of (b - a) and (c - a).
static func _cross3(a: Vector3, b: Vector3, c: Vector3) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


## The float's sign bit (the code compares them with integer XOR; -0 counts as negative).
static func _neg(v: float) -> bool:
	return v < 0.0 or (v == 0.0 and 1.0 / v < 0.0)


static func _local(t: Dictionary, v: Vector3) -> Vector3:
	var d: Vector3 = v - t.p0
	return Vector3(d.dot(t.x), d.dot(t.y), d.dot(t.n))


## The triangle's 2D inside test on a point of its plane (the corner signs against p2 and p1, then the far edge).
static func _inside(t: Dictionary, q: Vector3) -> bool:
	var p1: Vector3 = t.p1
	var p2: Vector3 = t.p2
	var f := p2.x * q.y - q.x * p2.y
	if _neg(-p1.x * q.y + q.x * p1.y) != _neg(f):
		return false
	return _neg(_cross3(p2, p1, q)) == _neg(f)


## FUN_001b8070: triangle t (prepared) against the triangle a b c: one of its edges crosses t's plane inside t.
static func tri_tri(t: Dictionary, a: Vector3, b: Vector3, c: Vector3) -> bool:
	if not t.valid or not t.nondeg:
		return false
	var la := _local(t, a)
	var lb := _local(t, b)
	var lc := _local(t, c)
	for e in [[la, lb], [lb, lc], [lc, la]]:
		var p: Vector3 = e[0]
		var q: Vector3 = e[1]
		if _neg(p.z) == _neg(q.z) or absf(p.z - q.z) < 1e-6:
			continue
		if _inside(t, p + (q - p) * (p.z / (p.z - q.z))):
			return true
	return false


## FUN_001b8378: a sphere (radius r, centre c) against triangle t: within r of its plane and inside it, or within reach of
## one of its corners or edges.
static func sphere_tri(r: float, t: Dictionary, c: Vector3) -> bool:
	if not t.valid:
		return false
	var q := _local(t, c)
	if absf(q.z) > r:
		return false
	var p1: Vector3 = t.p1
	var p2: Vector3 = t.p2
	if t.nondeg:
		var f := p2.x * q.y - q.x * p2.y
		if _neg(-p1.x * q.y + q.x * p1.y) == _neg(f) and _neg(_cross3(p2, p1, q)) == _neg(f):
			return true
	var yy := q.y * q.y
	var r2 := r * r - q.z * q.z
	if not (r2 < q.x * q.x + yy and r2 <= (q.x - p1.x) * (q.x - p1.x) + yy
			and r2 <= (q.x - p2.x) * (q.x - p2.x) + (q.y - p2.y) * (q.y - p2.y)):
		return true
	if yy < r2 and q.x >= 0.0 and q.x <= p1.x:
		return true
	var l2: float = t.l2
	if l2 > EPS:
		var d := absf(p2.x * q.y - q.x * p2.y)
		if d * d <= r2 * l2:
			var s := p2.x * q.x + p2.y * q.y
			if s >= 0.0 and s <= l2:
				return true
	var le: float = t.le
	var e: Vector3 = t.e
	if le > EPS:
		var d := absf(e.x * q.y - (q.x - p1.x) * e.y)
		if d * d <= r2 * le:
			var s := e.x * (q.x - p1.x) + e.y * q.y
			if s < 0.0:
				return false
			if s <= le:
				return true
	return false
