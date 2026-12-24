extends SceneTree
## StagePush's table queries (column, _under, floor_query, cast, bounce, ring_level_at) against their word-by-word forms (`Ref`:
## the queries as they read the collision table through the EeMem accessors before they decoded it straight from the table's
## region, StagePush._table).  Regression: the direct reads must give the same polygons, heights, hits and points bit for bit,
## on the region holding the table, on a table split over two regions (read through StagePush._copy) and after a reload.

const STAGES := ["stage_0102.glb", "stage_0216.glb", "stage_0310.glb", "stage_0428.glb"]
const SAMPLES := 3000
const AT := FighterMotion.STAGE_TABLE_AT

var failures := 0
var reported := 0


func _init() -> void:
	var tables := []
	for name in STAGES:
		var t := BoutHarness.stage_table(name)
		if not t.is_empty():
			tables.append([name, t])
	tables.append(["synthetic", _table_of_walls()])
	for e in tables:
		_compare(e[0], e[1], false)
	_compare("%s split" % tables[0][0], tables[0][1], true)
	_reload()
	_mark_group()
	_gap()
	_vu_forms()
	_reflection()
	_third_turn()
	_wall_depth()
	if tables.size() == 1:
		print("note: no stage glb under %s (make import): the synthetic table only" % BoutHarness.ASSETS)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		if reported < 20:
			reported += 1
			print("FAIL: ", what)


## A StagePush on `table` at AT; with `split` the table's bytes are two regions (cut in its polygons), so no one region holds it.
static func _push(table: PackedByteArray, split: bool) -> StagePush:
	var vm := MotionVM.new()
	var sp := StagePush.new(vm)
	sp.load_table(table, AT)
	if split:
		var cut := (table.size() / 2) & ~0x3f
		vm.m.add(AT, table.slice(0, cut))
		vm.m.add(AT + cut, table.slice(cut))
	return sp


## Same bits (NaN and -0 included): the values as bytes.
static func _same(a, b) -> bool:
	return var_to_bytes(a) == var_to_bytes(b)


func _compare(name: String, table: PackedByteArray, split: bool) -> void:
	var sp := _push(table, split)
	var ref := Ref.new(sp.m)
	var h := sp.m.u32(StagePush.g(StagePush.GRID))
	var x0 := sp.m.f32(h + 4) - 2.0
	var x1 := sp.m.f32(h + 0xc) + 2.0
	var z0 := sp.m.f32(h + 8) - 2.0
	var z1 := sp.m.f32(h + 0x10) + 2.0
	var xs := PackedFloat32Array()                # the columns' and cells' edges: the searches' ties (lo <= z < hi)
	for k in sp.m.s16(h + 0x1c) + 1:
		xs.append(sp.m.f32(h + 4) + k * sp.m.f32(h))
	var zs := PackedFloat32Array()
	for c in sp.m.s16(h + 0x20):
		zs.append(sp.m.f32(sp._grid(2) + 0x40 * c))
		zs.append(sp.m.f32(sp._grid(2) + 0x40 * c + 4))
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5c3
	var hits := 0
	var floors := 0
	for k in SAMPLES:
		var x := rng.randf_range(x0, x1) if rng.randf() < 0.8 else xs[rng.randi_range(0, xs.size() - 1)]
		var z := rng.randf_range(z0, z1) if rng.randf() < 0.7 else zs[rng.randi_range(0, zs.size() - 1)]
		check(sp.column(x) == ref.column(x), "%s column(%f)" % [name, x])
		var u := sp._under(x, z)
		check(_same(u, ref.under(x, z)), "%s _under(%f, %f): %s vs %s" % [name, x, z, u, ref.under(x, z)])
		for mode in 6:
			var q := sp.floor_query(x, z, mode)
			check(_same(q, ref.floor_query(x, z, mode)), "%s floor_query(%f, %f, %d): %s vs %s" % [name, x, z, mode, q,
					ref.floor_query(x, z, mode)])
			floors += int(q[1] != 0)
		check(sp.ring_level_at(x, z) == ref.ring_level_at(sp, x, z), "%s ring_level_at(%f, %f)" % [name, x, z])
		var a := Vector3(x, rng.randf_range(-1.0, 3.0), z)
		var b := a + Vector3(rng.randf_range(-1.5, 1.5), rng.randf_range(-0.5, 0.5), rng.randf_range(-1.5, 1.5))
		if rng.randf() < 0.3:
			b.z = zs[rng.randi_range(0, zs.size() - 1)]
		var col := sp.column(a.x) + rng.randi_range(-1, 1)
		for both in [false, true]:
			var skip := [rng.randi_range(0, 15), 0xf] if rng.randf() < 0.5 else [0xf, StagePush.EDGE]
			var c := sp.cast(col, a, b, both, skip[0], skip[1])
			check(_same(c, ref.cast(col, a, b, both, skip[0], skip[1])), "%s cast(%d, %s, %s, %s, %s): %s vs %s" % [name, col, a,
					b, both, skip, c, ref.cast(col, a, b, both, skip[0], skip[1])])
			hits += int(c[0] >= 0)
		var bo := sp.bounce(a, b)
		check(_same(bo, ref.bounce(sp, a, b)), "%s bounce(%s, %s): %s vs %s" % [name, a, b, bo, ref.bounce(sp, a, b)])
	_edges(name, sp, ref, rng)
	check(sp._td == sp._copy if split else sp._copy.is_empty(), "%s: the queries read %s" % [name,
			"the copy" if split else "the region"])
	check(floors > SAMPLES and hits > 20, "%s: the samples reach floors (%d) and walls (%d)" % [name, floors, hits])
	print("%s: %d samples, %d floors, %d wall hits" % [name, SAMPLES, floors, hits])


## Points on the polygons' edges and segments through them or ending on their planes, moved by a few steps of a float32: there the
## queries' filters in doubles must hand over to the game's own sums (StagePush._beside, _segment_hit).
func _edges(name: String, sp: StagePush, ref: Ref, rng: RandomNumberGenerator) -> void:
	var m := sp.m
	var h := m.u32(StagePush.g(StagePush.GRID))
	var polys := m.s16(h + 0x1e)
	var near := func(v: float) -> float:          # a zero stays: the EE has no denormals beside it
		if v == 0.0:
			return v
		var b := PackedByteArray([0, 0, 0, 0])
		b.encode_float(0, v)
		b.encode_u32(0, maxi(b.decode_u32(0) + rng.randi_range(-3, 3), 0))
		return b.decode_float(0)
	var sides := [0, 0]
	var hits := [0, 0]
	for k in SAMPLES:
		var p := sp._grid(3) + 0x40 * rng.randi_range(0, polys - 1)
		var e := rng.randi_range(0, 2)
		var q: Vector3 = m.v3(p + 0x10 * e).lerp(m.v3(p + 0x10 * ((e + 1) % 3)), rng.randf())
		q = Vector3(near.call(q.x), near.call(q.y), near.call(q.z))
		var o := p - sp._tb
		var d := sp._td
		var v := range(3).map(func(c: int) -> Vector3: return m.v3(p + 0x10 * c))
		var holds := StagePush._holds(v[0].x, v[0].z, v[1].x, v[1].z, v[2].x, v[2].z, q.x, q.z)
		check(holds == ref._inside(p, q.x, q.z), "%s edge: _holds(polygon %d, %s) %s" % [name, (p - sp._grid(3)) / 0x40, q, holds])
		sides[int(holds)] += 1
		check(_same(sp._under(q.x, q.z), ref.under(q.x, q.z)), "%s edge: _under(%f, %f)" % [name, q.x, q.z])
		var by := Vector3(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
		for seg in [[q - by, q + by], [q, q + by], [q - by, q]]:
			var t := StagePush._segment_hit(d, o, seg[0], seg[1])
			var w := ref._segment_hit(p, seg[0], seg[1])
			check(_same(t, w), "%s edge: _segment_hit(polygon %d, %s) %.9f vs %.9f" % [name, (p - sp._grid(3)) / 0x40, seg, t, w])
			hits[int(t >= 0.0)] += 1
	check(mini(sides[0], sides[1]) > SAMPLES / 20 and mini(hits[0], hits[1]) > SAMPLES / 20,
			"%s: the edge samples fall on both sides (%s, segments %s)" % [name, sides, hits])


## A table replaced at the same address (a new stage) is read anew: EeMem.version moved, StagePush._layout again.
func _reload() -> void:
	var sp := _push(_table_of_walls(), false)
	check(sp.floor_query(0.5, 0.3, 0)[0] == 0.0, "the synthetic floor at y 0")
	var t := _table_of_walls(1.5)
	sp.load_table(t, AT)
	check(sp.floor_query(0.5, 0.3, 0)[0] == 1.5, "the reloaded table's floor at y 1.5")


## _mark_group writes polygon words +0x1c; read through the copy (the table split), the queries see them.
func _mark_group() -> void:
	var sp := _push(_table_of_walls(), true)
	sp.floor_query(0.0, 0.0, 0)
	var p := sp._grid(3) + 0x40 * 2
	sp._mark_group(sp.m.s16(p + 0x2e), 0x200)
	sp.floor_query(0.0, 0.0, 0)
	check(sp._td.decode_u32(p - sp._tb + 0x1c) == sp.m.u32(p + 0x1c) and sp.m.u32(p + 0x1c) & 0xf00 == 0x200,
			"the copy holds _mark_group's word")


## Regression: with no one region holding the table, `_table`'s copy read every byte between its parts through the accessors,
## so memory between them that no region maps was reported as misses (EeMem.missing).  The polygons mapped GAP bytes past the
## cells: the queries give the whole table's heights, polygons and hits, and no miss.
const GAP := 0x3000


func _gap() -> void:
	var t := _table_of_walls()
	var whole := _push(t, false)
	var sp := _push(t, false)
	var m := sp.m
	var word := StagePush.g(StagePush.GRID) + 0xc
	var polys := m.u32(word) - AT
	m.add(AT, t.slice(0, polys))
	m.add(AT + polys + GAP, t.slice(polys))
	m.w32(word, AT + polys + GAP)
	EeMem.missing.clear()
	var h := m.u32(StagePush.g(StagePush.GRID))
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x6a9
	var index := func(q: Array, base: int) -> int: return (int(q[1]) - base) / 0x40 if q[1] != 0 else -1
	for k in 400:
		var a := Vector3(rng.randf_range(m.f32(h + 4) - 1.0, m.f32(h + 0xc) + 1.0), rng.randf_range(-1.0, 3.0),
				rng.randf_range(m.f32(h + 8) - 1.0, m.f32(h + 0x10) + 1.0))
		for mode in 6:
			var w: Array = whole.floor_query(a.x, a.z, mode)
			var g: Array = sp.floor_query(a.x, a.z, mode)
			check(_same(w[0], g[0]) and index.call(w, AT + polys) == index.call(g, AT + polys + GAP),
					"gap: floor_query(%f, %f, %d): %s vs %s" % [a.x, a.z, mode, g, w])
		var b := a + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))
		var col := sp.column(a.x)
		check(_same(sp.cast(col, a, b, true, 0xf, 0xf), whole.cast(col, a, b, true, 0xf, 0xf)), "gap: cast(%d, %s, %s)" % [col, a, b])
	check(sp._td == sp._copy, "gap: the table is read through the copy")
	check(EeMem.missing.is_empty(), "gap: no miss between the table's parts (%s)" % [EeMem.missing.keys().map(func(x): return "0x%x" % x)])


## The VU's forms the push runs on against their steps one coordinate at a time (chop, chop_add): StageAnim._sum3, vu_point
## (FUN_00102f28) and vu_inverse (FUN_00100ff0), on numbers of a stage's size and on sums that nearly cancel.
func _vu_forms() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x102f28
	var off := [0, 0, 0]
	for i in 20000:
		var a := _random3(rng, 10.0)
		var b := _random3(rng, 10.0 * pow(2.0, rng.randi_range(-30, 2)))
		if i % 4 == 0:
			b = -a + b * 1e-6
		off[0] += int(not _same(StageAnim._sum3(a, b), StageAnim._chop_add3(a, b)))
		var t := Transform3D(Basis.from_euler(_random3(rng, 3.0)), a)
		var p := _random3(rng, 0.3)
		off[1] += int(not _same(StageAnim.vu_point(t, p), _point_steps(t, p)))
		var inv := StageAnim.vu_inverse(t)
		var back := Vector3.ZERO
		for k in 3:
			var row := t.basis[k]
			back[k] = StageAnim.chop_add(StageAnim.chop_add(StageAnim.chop(row.x * a.x), StageAnim.chop(row.y * a.y)), StageAnim.chop(row.z * a.z))
		off[2] += int(inv.origin != -back or inv.basis != t.basis.transposed())
	check(off == [0, 0, 0], "the VU's sums, points and inverse step by step: %s of 20000 off" % [off])


static func _random3(rng: RandomNumberGenerator, size: float) -> Vector3:
	return Vector3(rng.randf_range(-size, size), rng.randf_range(-size, size), rng.randf_range(-size, size))


static func _point_steps(t: Transform3D, p: Vector3) -> Vector3:
	var out := Vector3.ZERO
	for k in 3:
		var v := StageAnim.chop_add(StageAnim.chop(t.basis.x[k] * p.x), StageAnim.chop(t.basis.y[k] * p.y))
		out[k] = StageAnim.chop_add(StageAnim.chop_add(v, StageAnim.chop(t.basis.z[k] * p.z)), t.origin[k])
	return out


## FUN_001ba690: a fall off a floor and a wall turns that part alone.
func _reflection() -> void:
	check(StagePush._reflected(Vector3(0.25, -0.5, 0.125), Vector3.UP) == Vector3(0.25, 0.5, 0.125), "off the floor")
	check(StagePush._reflected(Vector3(0.25, -0.5, 0.125), Vector3.LEFT) == Vector3(-0.25, -0.5, 0.125), "off a wall")


## StagePush.TURN_THIRD by the engine's steps: the rows of (0, 1/3, 0) turns (FUN_00101638), their quaternion's y and w (FUN_001004a0,
## the trace >= 0: 0.25 / sqrt(0.25 + trace 0.25)), its rows (FUN_00101dd0: 1 - 2 y y, 2 y w).  And the slam's tilt (FUN_00101178).
func _third_turn() -> void:
	var rows := VuTrig.euler_rows(Vector3(0.0, EeMem.f(0.33333331), 0.0))
	var trace := StageAnim.fpu_add(StageAnim.fpu_add(rows[0].x, rows[1].y), rows[2].z)
	check(trace >= 0.0, "the first case of the quaternion (trace %.9f)" % trace)
	var k := EeMem.f(0.25 / EeMem.f(sqrt(StageAnim.fpu_add(0.25, StageAnim.chop(trace * 0.25)))))
	var w := EeMem.f(0.25 / k)
	var y := StageAnim.chop(StageAnim.fpu_add(rows[2].x, -rows[0].z) * k)
	var c := StageAnim.chop_add(1.0, -StageAnim.chop(StageAnim.chop(y * y) * 2.0))
	var s := StageAnim.chop(StageAnim.chop(y * w) * 2.0)
	check(StagePush.TURN_THIRD == Basis(Vector3(c, 0.0, -s), Vector3(0.0, 1.0, 0.0), Vector3(s, 0.0, c)), "a third of a turn: %s" % StagePush.TURN_THIRD)
	for a in [0.0, 0.05, -0.2, 0.25, 0.3]:
		check(VuTrig.pitch_rows(a).is_equal_approx(Basis(Vector3.RIGHT, a * TAU)), "about x by %.2f turns: %s" % [a, VuTrig.pitch_rows(a)])


## Regression: the wall pushes a point out to 1 mm before its plane only when it stands at least 1e-6 m past the
## crossing (FUN_001c0b30: |len| < 1e-6 -> len = 0.001, so the move is twice next to nothing), measured in the EE's
## arithmetic; the port's floats took a depth of 0.95 um for no push-out.  The wall x = 2 of the synthetic table.
func _wall_depth() -> void:
	var ulp := pow(2.0, -22.0)                                # of a float32 between 2 and 4: 0.24 um
	for steps in [1, 2, 3, 4, 5, 40]:                         # 0.95 um (4) counts as 1.07: the crossing itself is cut to 1.9999999
		var depth: float = steps * ulp
		var vm := MotionVM.new()
		var f := MotionVM.P1
		for at in [MotionVM.P1, MotionVM.P2]:
			vm.m.alloc(at, 0x1e200)
		vm.m.alloc(MotionVM.g(0x423980), 0x1200)
		vm.m.alloc(MotionVM.g(0x425500), 0x1600)
		vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		vm.m.w32(f + MotionVM.F_OPP, MotionVM.P2)
		var sp := StagePush.new(vm)
		sp.load_table(_table_of_walls(), AT)
		for s in WorldStep.SLOTS:
			vm.put_matrix(sp._slot(f, s), Transform3D(Basis.IDENTITY, Vector3(2.0 + depth, 1.0, -5.0)))
		vm.m.put_v3(StagePush.g(StagePush.PREV) + 0x10 * StagePush.PROBE_IDS[1], Vector3(1.5, 1.0, -5.0))
		sp.probe(f, 1, 0, false)                              # id 3, matrix slot 3
		var x := sp.origin(f, 1).x
		if steps < 4:
			check(absf(x - 2.0) < 1e-6, "%.2f um past the wall: no push-out (x %.7f)" % [depth * 1e6, x])
		else:
			check(absf(x - 1.999) < 1e-6, "%.2f um past the wall: 1 mm before it (x %.7f)" % [depth * 1e6, x])


## One 20 m column of two cells: a floor at y `y` (class 7), walls of classes 14, 13 (edge), 12 (ring-out) and 4 (water) at
## x = 2, -2, z = 3 and a raised water floor, so the queries meet every branch.
static func _table_of_walls(y := 0.0) -> PackedByteArray:
	var tris := [[Vector3(-10, y, -10), Vector3(10, y, -10), Vector3(10, y, 10), 7, Vector3.UP, -y],
			[Vector3(-10, y, -10), Vector3(10, y, 10), Vector3(-10, y, 10), 7, Vector3.UP, -y],
			[Vector3(2, -1, -10), Vector3(2, 3, -10), Vector3(2, 3, 10), 14, Vector3.LEFT, 2.0],
			[Vector3(-2, -1, -10), Vector3(-2, 3, 10), Vector3(-2, 3, -10), 13, Vector3.RIGHT, 2.0],
			[Vector3(-10, -1, 3), Vector3(10, 3, 3), Vector3(10, -1, 3), StagePush.OUT, Vector3.BACK, -3.0],
			[Vector3(-10, y + 0.5, 4), Vector3(10, y + 0.5, 4), Vector3(10, y + 0.5, 9), StagePush.WATER, Vector3.UP, -y - 0.5]]
	var t := PackedByteArray()
	t.resize(0x30 + 0x10 + 2 * 0x40 + tris.size() * 0x40)
	for k in 7:
		t.encode_float(4 * k, [20.0, -10.0, -10.0, 10.0, 10.0, 20.0, 20.0][k])
	t.encode_u16(0x1c, 1)
	t.encode_u16(0x1e, tris.size())
	t.encode_u16(0x20, 2)
	t.encode_u16(0x22, 0x0301)
	t.encode_u32(0x24, t.size())
	for k in 4:
		t.encode_u16(0x30 + 2 * k, [0, 2, 0, 2][k])
	for c in 2:
		var o := 0x40 + 0x40 * c
		t.encode_float(o, -10.0 if c == 0 else 0.0)
		t.encode_float(o + 4, 0.0 if c == 0 else 10.0)
		for i in tris.size():
			t.encode_u16(o + 8 + 2 * i, i)
		t.encode_u16(o + 8 + 2 * tris.size(), 0xffff)
	for i in tris.size():
		var o := 0xc0 + 0x40 * i
		for v in 3:
			for c in 3:
				t.encode_float(o + 0x10 * v + 4 * c, tris[i][v][c])
		var floor: bool = tris[i][4] == Vector3.UP
		t.encode_u32(o + 0xc, (0x0a000000 * int(i == 5)) | int(tris[i][3]) << 3 | (0 if floor else 1))
		t.encode_u32(o + 0x1c, 1 if i == 5 else 0)
		t.encode_u16(o + 0x2e, 3 if i == 2 else 0)
		for c in 3:
			t.encode_float(o + 0x30 + 4 * c, tris[i][4][c])
		t.encode_float(o + 0x3c, tris[i][5])
	return t


## The queries as StagePush read the table through the accessors, word by word (before StagePush._table).
class Ref:
	var m: EeMem

	func _init(mem: EeMem) -> void:
		m = mem

	func _grid(k: int) -> int:
		return m.u32(StagePush.g(StagePush.GRID) + 4 * k)

	func _surface(p: int) -> int:
		return m.u8(p + 0xc) >> 3

	func column(x: float) -> int:
		var h := _grid(0)
		if m.f32(h + 4) <= x and x <= m.f32(h + 0xc):
			return int((x - m.f32(h + 4)) / m.f32(h))
		return -1

	func _cell(rec: int, cells: int, z: float) -> int:
		var count := m.u16(rec + 2)
		var base := cells + 0x40 * m.u16(rec)
		var lo := 0
		var hi := count
		var cur := count >> 1
		if z < m.f32(base + 0x40 * cur):
			var n := cur >> 1
			hi = cur
			if cur == n:
				return -1
			cur = n
			while z < m.f32(base + 0x40 * cur):
				n = (lo + cur) / 2
				hi = cur
				if cur == n:
					return -1
				cur = n
		while m.f32(base + 0x40 * cur + 4) <= z:
			var n := (cur + hi) / 2
			if cur == n:
				return -1
			lo = cur
			cur = n
			while z < m.f32(base + 0x40 * cur):
				n = (lo + cur) / 2
				hi = cur
				if cur == n:
					return -1
				cur = n
		return base + 0x40 * cur

	func _inside(p: int, x: float, z: float) -> bool:
		var on := range(3).map(func(k: int) -> bool:
			var a := p + 0x10 * k
			var b := p + 0x10 * ((k + 1) % 3)
			var lhs := StageAnim.chop(StageAnim.fpu_add(m.f32(b + 8), -m.f32(a + 8)) * StageAnim.fpu_add(x, -m.f32(a)))
			return lhs < StageAnim.chop(StageAnim.fpu_add(m.f32(b), -m.f32(a)) * StageAnim.fpu_add(z, -m.f32(a + 8))))
		return on[0] == on[1] and on[1] == on[2]

	## The plane's crossing step by step, no early miss.
	func plane_t(p: int, a: Vector3, b: Vector3) -> float:
		var n := m.v3(p + 0x30)
		var da := _dot(n, a)
		var den := StageAnim.fpu_add(da, -_dot(n, b))
		if absf(den) < EeMem.f(1e-6):
			return -1.0
		var t := EeMem.f(StageAnim.fpu_add(da, m.f32(p + 0x3c)) / den)
		return t if t >= 0.0 and t <= 1.0 else -1.0

	static func _dot(a: Vector3, b: Vector3) -> float:
		return StageAnim.fpu_add(StageAnim.fpu_add(StageAnim.chop(a.x * b.x), StageAnim.chop(a.y * b.y)), StageAnim.chop(a.z * b.z))

	static func along(a: Vector3, b: Vector3, t: float) -> Vector3:
		var q := Vector3.ZERO
		for c in 3:
			q[c] = StageAnim.chop_add(StageAnim.chop_add(a[c], -StageAnim.chop(a[c] * t)), StageAnim.chop(b[c] * t))
		return q

	func _height(p: int, x: float, z: float) -> float:
		if m.u32(p + 0x1c) & 0xf != 0:
			return m.f32(p + 4)
		var t := plane_t(p, Vector3(x, 100.0, z), Vector3(x, -100.0, z))
		return along(Vector3(x, 100.0, z), Vector3(x, -100.0, z), t).y if t >= 0.0 else StagePush.NONE

	func under(x: float, z: float) -> Array[int]:
		var out: Array[int] = []
		var h := _grid(0)
		var col := column(x)
		if col < 0 or col >= m.s16(h + 0x1c):
			return out
		var cell := _cell(_grid(1) + 0x10 * col, _grid(2), z)
		if cell < 0:
			return out
		var k := cell + 8
		while m.u16(k) != 0xffff:
			var p := _grid(3) + 0x40 * m.u16(k)
			if _inside(p, x, z):
				out.append(p)
			k += 2
		return out

	func floor_query(x: float, z: float, mode: int) -> Array:
		for p in under(x, z):
			var w := m.u32(p + 0xc)
			if w & 7 != 3:
				var h := _height(p, x, z)
				var s := _surface(p)
				if mode == 2 or s != StagePush.OUT:
					if mode == 1 or s != StagePush.WATER:
						return [h, p]
				continue
			if mode < 3 or mode > 5:
				continue
			if mode == 3 and (w >> 12) & 0xf != 0xf:
				return [0.0, p]
			if mode != 5 and m.u8(p + 0xf) & 0xf != 0xf:
				return [0.0, p]
			if w >> 28 != 0xf:
				return [0.0, p]
		return [StagePush.NONE, 0]

	func ring_level_at(sp: StagePush, x: float, z: float) -> int:
		if not sp.loaded(StagePush.LOADED_FLOOR):
			return StagePush.RING_KEEP
		for p in under(x, z):
			var w := m.u32(p + 0xc)
			if w >> 24 & 0xf != StagePush.RING_KEEP:
				return w >> 24 & 0xf
			if w & 7 != 3 and _surface(p) != StagePush.OUT and _surface(p) != StagePush.WATER:
				break
		return StagePush.RING_KEEP

	func _segment_hit(p: int, a: Vector3, b: Vector3) -> float:
		var t := plane_t(p, a, b)
		if t < 0.0:
			return -1.0
		var q := along(a, b, t)
		var v := [m.v3(p), m.v3(p + 0x10), m.v3(p + 0x20)]
		var c := range(3).map(func(k: int) -> Vector3: return _cross(_sub(v[(k + 1) % 3], v[k]), _sub(q, v[k])))
		return t if _dot(c[0], c[1]) >= 0.0 and _dot(c[1], c[2]) >= 0.0 and _dot(c[2], c[0]) >= 0.0 else -1.0

	static func _sub(a: Vector3, b: Vector3) -> Vector3:
		return Vector3(StageAnim.chop_add(a.x, -b.x), StageAnim.chop_add(a.y, -b.y), StageAnim.chop_add(a.z, -b.z))

	static func _cross(a: Vector3, b: Vector3) -> Vector3:
		return _sub(Vector3(StageAnim.chop(a.y * b.z), StageAnim.chop(a.z * b.x), StageAnim.chop(a.x * b.y)),
				Vector3(StageAnim.chop(a.z * b.y), StageAnim.chop(a.x * b.z), StageAnim.chop(a.y * b.x)))

	func _cell_index(base: int, count: int, z: float) -> int:
		var lo := 0
		var hi := count
		var cur := count >> 1
		var res := cur
		if z < m.f32(base + 0x40 * cur):
			res = cur >> 1
			hi = cur
			if cur == res:
				return res
			cur = res
			while z < m.f32(base + 0x40 * cur):
				res = (lo + cur) / 2
				hi = cur
				if cur == res:
					return res
				cur = res
		res = cur
		while m.f32(base + 0x40 * cur + 4) < z:
			res = (cur + hi) / 2
			if cur == res:
				return res
			lo = cur
			cur = res
			while z < m.f32(base + 0x40 * cur):
				res = (lo + cur) / 2
				hi = cur
				if cur == res:
					return res
				cur = res
			res = cur
		return res

	func cast(col: int, a: Vector3, b: Vector3, both: bool, skip1: int, skip2: int) -> Array:
		if col < 0 or col >= m.s16(_grid(0) + 0x1c):
			return [-1, Vector3.ZERO, 1.0]
		var zmin := minf(a.z, b.z)
		var zmax := maxf(a.z, b.z)
		var dir := 1 if a.z < b.z else -1
		var rec := _grid(1) + 0x10 * col
		var ranges := [[m.u16(rec), m.u16(rec + 2)], [m.u16(rec + 4), m.u16(rec + 6)]] if both else [[m.u16(rec + 4), m.u16(rec + 6)]]
		var best := 1.0
		var hit := -1
		var cells := _grid(2)
		var polys := _grid(3)
		for r in ranges:
			var base := cells + 0x40 * int(r[0])
			var count: int = r[1]
			var first := _cell_index(base, count, zmin)
			var last := _cell_index(base, count, zmax)
			if dir == -1:
				var t := first
				first = last
				last = t
			var c := first
			while c * dir <= last * dir:
				var k := base + 0x40 * c + 8
				while m.u16(k) != 0xffff:
					var i := m.u16(k)
					var p := polys + 0x40 * i
					var s := _surface(p)
					if s != skip1 and s != skip2:
						var t := _segment_hit(p, a, b)
						if t >= 0.0 and t < best:
							best = t
							hit = i
					k += 2
				if hit >= 0:
					return [hit, along(a, b, best), best]
				c += dir
		return [-1, Vector3.ZERO, 1.0]

	func bounce(sp: StagePush, old: Vector3, new: Vector3) -> Array:
		if not sp.loaded(StagePush.LOADED_PUSH):
			return [-1]
		var ca := column(old.x)
		var cb := column(new.x)
		var hit := [-1, Vector3.ZERO, 1.0]
		var r := ca
		var dir := -1 if cb < ca else 1
		while r * dir <= cb * dir:
			hit = cast(r, old, new, true, StagePush.BOUNCE_SKIP, StagePush.BOUNCE_SKIP)
			if hit[0] >= 0:
				break
			r += dir
		var pi: int = hit[0]
		if pi < 0:
			return [0]
		var s := _surface(_grid(3) + 0x40 * pi) if pi < m.s16(_grid(0) + 0x1e) else 0
		if s == StagePush.OUT or s == StagePush.BOUNCE_NONE:
			return [0]
		var n := m.v3(_grid(3) + 0x40 * pi + 0x30)
		var back := Vector3.ZERO                               # FUN_001ba690, one coordinate at a time: -(new - old), n (2 n . back) - back
		for k in 3:
			back[k] = -StageAnim.chop_add(new[k], -old[k])
		var twice := StageAnim.fpu_add(StageAnim.fpu_add(StageAnim.chop(n.x * back.x), StageAnim.chop(n.y * back.y)), StageAnim.chop(n.z * back.z)) * 2.0
		var v := Vector3.ZERO
		for k in 3:
			v[k] = StageAnim.chop_add(StageAnim.chop(n[k] * twice), -back[k])
		return [1, hit[1] as Vector3, v]
