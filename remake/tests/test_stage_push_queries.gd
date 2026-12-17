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
	check(sp._td == sp._copy if split else sp._copy.is_empty(), "%s: the queries read %s" % [name,
			"the copy" if split else "the region"])
	check(floors > SAMPLES and hits > 20, "%s: the samples reach floors (%d) and walls (%d)" % [name, floors, hits])
	print("%s: %d samples, %d floors, %d wall hits" % [name, SAMPLES, floors, hits])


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
		return StagePush._holds(m.f32(p), m.f32(p + 8), m.f32(p + 0x10), m.f32(p + 0x18), m.f32(p + 0x20), m.f32(p + 0x28), x, z)

	func plane_cross(p: int, a: Vector3, b: Vector3):
		var n := m.v3(p + 0x30)
		var da := n.dot(a)
		var den := da - n.dot(b)
		if absf(den) < 1e-6:
			return null
		var t := (da + m.f32(p + 0x3c)) / den
		if t < 0.0 or t > 1.0:
			return null
		return a + (b - a) * t

	func _height(p: int, x: float, z: float) -> float:
		if m.u32(p + 0x1c) & 0xf != 0:
			return m.f32(p + 4)
		var c = plane_cross(p, Vector3(x, 100.0, z), Vector3(x, -100.0, z))
		return (c as Vector3).y if c != null else StagePush.NONE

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
		var n := m.v3(p + 0x30)
		var da := n.dot(a)
		var den := da - n.dot(b)
		if absf(den) < 1e-6:
			return -1.0
		var t := (da + m.f32(p + 0x3c)) / den
		if t < 0.0 or t > 1.0:
			return -1.0
		var q := a + (b - a) * t
		var v0 := m.v3(p)
		var v1 := m.v3(p + 0x10)
		var v2 := m.v3(p + 0x20)
		var c0 := (v1 - v0).cross(q - v0)
		var c1 := (v2 - v1).cross(q - v1)
		if c0.dot(c1) < 0.0:
			return -1.0
		var c2 := (v0 - v2).cross(q - v2)
		if c1.dot(c2) < 0.0 or c0.dot(c2) < 0.0:
			return -1.0
		return t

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
					return [hit, a + (b - a) * best, best]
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
		var step := new - old
		var v := step - n * (2.0 * n.dot(step))
		return [1, hit[1] as Vector3, v]
