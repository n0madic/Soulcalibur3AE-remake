extends SceneTree
## EeMem's region lookup: the flat page table (one region a page, below 32 MB) finds what the page lists find.  Regression: the
## table was added to speed up the accessors' misses (a bout's ~50K reads a tick); a stale or wrong entry would read another
## region's bytes or zeros.

var failures := 0


func _init() -> void:
	_first_added()
	_replaced()
	_straddle()
	_high()
	_random()
	_bulk()
	_last_region()
	_oracle()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _filled(size: int, v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(size)
	b.fill(v)
	return b


## The same regions twice: `fast` reads through the flat table, `slow` without it (the page lists alone, as before the table).
static func _pair(regions: Array) -> Array:
	var fast := EeMem.new()
	var slow := EeMem.new()
	for m in [fast, slow]:
		m.absent(0, 0x100000000)                  # the misses read 0 here; no report
		for r in regions:
			m.add(r[0], r[1].duplicate())
	slow._flat = PackedInt32Array()
	return [fast, slow]


## Two overlapping regions: on a fresh memory the first added holds the overlap; the page is FLAT_MANY, the lists decide.
func _first_added() -> void:
	var p := _pair([[0x10000, _filled(0x100, 0xaa)], [0x10080, _filled(0x100, 0xbb)]])
	var fast: EeMem = p[0]
	check(fast._flat[0x10] == EeMem.FLAT_MANY, "two regions on a page: the lists decide")
	check(fast.u8(0x10090) == 0xaa, "the overlap: the first region added")
	check(fast.u8(0x10150) == 0xbb and fast.u8(0x10090) == 0xbb, "then the last region used, as the page lists give it")
	var slow: EeMem = p[1]
	check(slow.u8(0x10090) == 0xaa and slow.u8(0x10150) == 0xbb and slow.u8(0x10090) == 0xbb, "the lists alone give the same")


## A region replaced at its base by a shorter one, then a longer one: the pages it leaves go to the region left there, or none.
func _replaced() -> void:
	var m := EeMem.new()
	m.absent(0, 0x100000000)
	m.add(0x1000, _filled(0x3000, 1))               # pages 1 .. 3
	m.add(0x3800, _filled(0x100, 2))                # page 3 too
	check(m._flat[1] == 0 and m._flat[2] == 0 and m._flat[3] == EeMem.FLAT_MANY, "pages 1, 2 the first region's, 3 both")
	m.add(0x1000, _filled(0x800, 3))                # page 1 alone
	check(m._flat[1] == 0 and m._flat[2] == EeMem.FLAT_NONE and m._flat[3] == 1, "page 2 freed, page 3 the second region's")
	check(m.u8(0x1100) == 3 and m.u8(0x2000) == 0 and m.u8(0x3810) == 2 and m.u8(0x3000) == 0, "the reads follow the new size")
	m.add(0x1000, _filled(0x4000, 4))               # pages 1 .. 4
	check(m._flat[2] == 0 and m._flat[3] == EeMem.FLAT_MANY and m._flat[4] == 0, "the longer region takes the pages back")
	check(m.u8(0x2000) == 4 and m.u8(0x4800) == 4 and m.u8(0x3810) == 4, "the first added holds the overlap again: %d"
			% m.u8(0x3810))


## A read over a region's end is a miss (0), not the region's tail; on a page the region holds alone too.
func _straddle() -> void:
	var p := _pair([[0x20000, _filled(0x10, 0x11)]])
	var fast: EeMem = p[0]
	fast._hold(-1)
	check(fast.u32(0x2000c) == 0x11111111 and fast.u32(0x2000e) == 0 and fast.u16(0x2000f) == 0 and fast.u8(0x2000f) == 0x11,
			"a word over the end reads 0")
	fast._hold(-1)
	check(fast.u32(0x2000e) == 0 and fast.region_of(0x2000e, 4) == -1, "a word over the end from a cold start")


## Above the 32 MB the table covers (the scratchpad 0x70000000, a region over the edge) the page lists alone answer.
func _high() -> void:
	var p := _pair([[0x70000000, _filled(0x4000, 0x55)], [0x1fff000, _filled(0x2000, 0x66)]])
	var fast: EeMem = p[0]
	check(fast._flat.size() == EeMem.FLAT_PAGES, "the table covers the 32 MB alone")
	check(fast.u32(0x70001000) == 0x55555555 and fast.u8(0x70003fff) == 0x55 and fast.u8(0x70004000) == 0, "the scratchpad")
	check(fast.u8(0x1fff800) == 0x66 and fast.u8(0x2000800) == 0x66 and fast.u32(0x1fffffe) == 0x66666666, "over the 32 MB edge")


## Random reads and writes around the edges of overlapping, adjacent and replaced regions: both memories read the same.
func _random() -> void:
	var regions := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 246
	var bases := [0x100000, 0x100800, 0x100ff0, 0x101000, 0x102400, 0x1ffff00, 0x70000000, 0x105000]
	for b in bases:
		var d := PackedByteArray()
		d.resize(rng.randi_range(0x10, 0x1800))
		for k in d.size():
			d[k] = rng.randi() & 0xff
		regions.append([b, d])
	var p := _pair(regions)
	var fast: EeMem = p[0]
	var slow: EeMem = p[1]
	var near := []
	for r in regions:
		near.append(r[0])
		near.append(r[0] + r[1].size())
	var bad := 0
	for step in 20000:
		var a: int = near[rng.randi() % near.size()] + rng.randi_range(-8, 8)
		if step == 10000:                             # a region replaced mid-way by a shorter one
			var d := PackedByteArray(regions[2][1].slice(0, 0x20))
			fast.add(regions[2][0], d.duplicate())
			slow.add(regions[2][0], d.duplicate())
			near.append(regions[2][0] + 0x20)
		match rng.randi() % 7:
			0: bad += int(fast.u8(a) != slow.u8(a))
			1: bad += int(fast.u16(a) != slow.u16(a))
			2: bad += int(fast.u32(a) != slow.u32(a))
			3: bad += int(fast.s16(a) != slow.s16(a))
			4:
				var x := fast.f32(a)
				var y := slow.f32(a)
				bad += int(x != y and not (is_nan(x) and is_nan(y)))
			5:
				var v := rng.randi()
				fast.w32(a, v)
				slow.w32(a, v)
			6: bad += int(fast.region_of(a, 4) != slow.region_of(a, 4))
	check(bad == 0, "the flat table reads as the page lists: %d of 20000 differ" % bad)
	for r in fast.bases.size():
		check(fast.datas[r] == slow.datas[r], "the same writes land in region %d" % r)


## The bulk reads and writes (v3, xf, f32s, put_v3, put_xf, copy) against the word accessors on twin memories: the same values,
## the same bytes written and the same region taken next, over overlapping, adjacent and short regions and their edges.
## Regression: they read a whole matrix from one region where the word reads take the last region used.
func _bulk() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var regions := []
	for b in [0x200000, 0x200040, 0x200ff8, 0x201000, 0x201030, 0x205000, 0x1fffff0]:
		var d := PackedByteArray()
		d.resize(rng.randi_range(0x20, 0x400))
		for k in d.size():
			d[k] = rng.randi() & 0xff
		regions.append([b, d])
	var p := _pair(regions)
	var fast: EeMem = p[0]
	var slow: EeMem = p[1]
	slow._flat = fast._flat.duplicate()                  # the same lookups; `slow` reads word by word below
	var near := []
	for r in regions:
		near.append(r[0])
		near.append(r[0] + r[1].size())
	var bad := PackedStringArray()
	for step in 20000:
		var a: int = near[rng.randi() % near.size()] + rng.randi_range(-72, 8)
		var last := rng.randi_range(-1, regions.size() - 1)  # any region taken last
		fast._hold(last)
		slow._hold(last)
		match rng.randi() % 6:
			0:
				var want := Vector3(slow.f32(a), slow.f32(a + 4), slow.f32(a + 8))
				if not _same([fast.v3(a)], [want]):
					bad.append("v3 0x%x" % a)
			1:
				var r := func(i: int) -> Vector3: return Vector3(slow.f32(a + 16 * i), slow.f32(a + 16 * i + 4), slow.f32(a + 16 * i + 8))
				var want := Transform3D(Basis(r.call(0), r.call(1), r.call(2)), r.call(3))
				if not _same([fast.xf(a)], [want]):
					bad.append("xf 0x%x" % a)
			2:
				var n := rng.randi_range(1, 31)
				var want := PackedFloat32Array()
				for k in n:
					want.append(slow.f32(a + 4 * k))
				if fast.f32s(a, n).to_byte_array() != want.to_byte_array():
					bad.append("f32s 0x%x %d" % [a, n])
			3:
				var v := Vector3(rng.randf(), rng.randf(), rng.randf()) * 100.0
				fast.put_v3(a, v)
				for k in 3:
					slow.wf(a + 4 * k, v[k])
			4:
				var t := Transform3D(Basis(Vector3(rng.randf(), 1, 2).normalized(), rng.randf()), Vector3(rng.randf(), 3, 4))
				var zero := rng.randi() % 2 == 0
				fast.put_xf(a, t, zero)
				for i in 3:
					for k in 3:
						slow.wf(a + 16 * i + 4 * k, t.basis[i][k])
					if zero:
						slow.wf(a + 16 * i + 12, 0.0)
				for k in 3:
					slow.wf(a + 48 + 4 * k, t.origin[k])
				slow.wf(a + 60, 1.0)
			5:
				var n := rng.randi_range(1, 0x60)
				var src: int = a + rng.randi_range(-0x40, 0x40)
				fast.copy(a, src, n)
				for k in n:
					slow.w8(a + k, slow.u8(src + k))
		if fast._last != slow._last:
			bad.append("the region taken last at 0x%x: %d / %d" % [a, fast._last, slow._last])
	for r in fast.bases.size():
		if fast.datas[r] != slow.datas[r]:
			bad.append("region %d's bytes" % r)
	check(bad.is_empty(), "the bulk accessors read and write as the word accessors: %d differ %s" % [bad.size(), bad.slice(0, 6)])


## The accessors hold the last region's bytes for their next access: a region replaced at its base while it is the last one
## used is read and written as its new bytes, the bytes `alloc` returned see the accessors' writes and the accessors see writes
## made through them, and `_hold` from outside (the tests above) moves the held bytes with it.  Regression: the held array
## would keep the replaced region's bytes.
func _last_region() -> void:
	var m := EeMem.new()
	m.absent(0, 0x100000000)
	var b := m.alloc(0x30000, 0x40)
	m.w32(0x30010, 0x12345678)
	check(b.decode_u32(0x10) == 0x12345678, "an accessor's write lands in the bytes alloc returned")
	b.encode_u32(0x20, 0x9abcdef0)
	check(m.u32(0x30020) == 0x9abcdef0, "a write through alloc's bytes reads back through the accessors")
	m.add(0x30000, _filled(0x10, 0x77))                # the last region used, replaced by a shorter one
	check(m.u8(0x30004) == 0x77 and m.u32(0x30010) == 0 and m.s8(0x30004) == 0x77, "the replaced region's new bytes and size")
	m.wf(0x30008, 1.5)
	check(m.region(0x30000).decode_float(8) == 1.5 and b.decode_float(8) != 1.5, "a write after the replace goes to the new bytes")
	m.add(0x30100, _filled(0x10, 0x22))
	check(m.u8(0x30104) == 0x22 and m.s8(0x30004) == 0x77 and m.s16(0x30104) == 0x2222, "back and forth between two regions")
	m._hold(-1)
	check(m.u16(0x30104) == 0x2222 and m._last == 1, "a cold start finds the region again")
	m._hold(0)
	check(m.u8(0x30104) == 0x22 and m._last == 1 and m.f32(0x30008) == 1.5 and m._last == 0, "`_hold` from outside")


## Every word accessor against a plain model of the lookup they document (the last region used when it holds the whole word,
## else the first added that does, which becomes the last; else a miss: 0 read, nothing written), with regions replaced at
## their base and `_hold` from outside, over overlapping, adjacent and short regions and their edges.  The accessors hold
## the last region's bytes (`_d`); the model holds none.
func _oracle() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var m := EeMem.new()
	m.absent(0, 0x100000000)
	var model := []                                      # [base, bytes], in the order added
	for b in [0x300000, 0x300040, 0x300ff8, 0x301000, 0x301010, 0x1fffff0]:
		var d := _random_bytes(rng, rng.randi_range(0x10, 0x200))
		m.add(b, d.duplicate())
		model.append([b, d])
	var near := []
	for r in model:
		near.append(r[0])
		near.append(r[0] + r[1].size())
	var last := -1
	var bad := PackedStringArray()
	const SIZES := [1, 1, 2, 2, 4, 4, 8, 4, 1, 2, 4, 8, 4]
	for step in 40000:
		var a: int = near[rng.randi() % near.size()] + rng.randi_range(-10, 10)
		var op := rng.randi() % 15
		if op == 13:                                     # a region replaced at its base, shorter or longer
			var k := rng.randi() % model.size()
			var d := _random_bytes(rng, rng.randi_range(0x8, 0x200))
			m.add(model[k][0], d.duplicate())
			model[k][1] = d
			near.append(model[k][0] + d.size())
			continue
		if op == 14:                                     # the last region held from outside
			last = rng.randi_range(-1, model.size() - 1)
			m._hold(last)
			continue
		var n: int = SIZES[op]
		var i := -1
		if last >= 0 and _holds(model[last], a, n):
			i = last
		else:
			for k in model.size():
				if _holds(model[k], a, n):
					i = k
					break
		if i >= 0:
			last = i
		var d: PackedByteArray = model[i][1] if i >= 0 else PackedByteArray()
		var o: int = a - model[i][0] if i >= 0 else 0
		var v := rng.randi() << 32 | rng.randi()
		var got: Variant = null
		var want: Variant = null
		match op:
			0:
				got = m.u8(a)
				want = d[o] if i >= 0 else 0
			1:
				got = m.s8(a)
				want = d.decode_s8(o) if i >= 0 else 0
			2:
				got = m.u16(a)
				want = d.decode_u16(o) if i >= 0 else 0
			3:
				got = m.s16(a)
				want = d.decode_s16(o) if i >= 0 else 0
			4:
				got = m.u32(a)
				want = d.decode_u32(o) if i >= 0 else 0
			5:
				got = m.s32(a)
				want = d.decode_s32(o) if i >= 0 else 0
			6:
				got = m.u64(a)
				want = d.decode_s64(o) if i >= 0 else 0
			7:
				var x := m.f32(a)
				var y := d.decode_float(o) if i >= 0 else 0.0
				var both_nan := is_nan(x) and is_nan(y)  # NaN != NaN as Variants too
				got = 0.0 if both_nan else x
				want = 0.0 if both_nan else y
			8:
				m.w8(a, v)
				if i >= 0:
					d[o] = v & 0xff
			9:
				m.w16(a, v)
				if i >= 0:
					d.encode_u16(o, v & 0xffff)
			10:
				m.w32(a, v)
				if i >= 0:
					d.encode_u32(o, v & 0xffffffff)
			11:
				m.w64(a, v)
				if i >= 0:
					d.encode_s64(o, v)
			12:
				var x := rng.randf_range(-1e6, 1e6)
				m.wf(a, x)
				if i >= 0:
					d.encode_float(o, x)
		if got != want:
			bad.append("op %d at 0x%x: %s, the model %s" % [op, a, got, want])
		if m._last != last:
			bad.append("op %d at 0x%x: the last region %d, the model %d" % [op, a, m._last, last])
	for k in model.size():
		if m.region(model[k][0]) != model[k][1]:
			bad.append("region %d's bytes" % k)
	check(bad.is_empty(), "the accessors read and write as the model: %d differ %s" % [bad.size(), bad.slice(0, 6)])


static func _holds(r: Array, a: int, n: int) -> bool:
	return a >= r[0] and a + n <= r[0] + (r[1] as PackedByteArray).size()


static func _random_bytes(rng: RandomNumberGenerator, n: int) -> PackedByteArray:
	var d := PackedByteArray()
	d.resize(n)
	for k in n:
		d[k] = rng.randi() & 0xff
	return d


## Bit for bit (the random bytes hold NaNs): the float32 words of Vector3s and Transform3Ds.
static func _same(x: Array, y: Array) -> bool:
	return _words(x) == _words(y)


static func _words(xs: Array) -> PackedByteArray:
	var f := PackedFloat32Array()
	for x in xs:
		var vs: Array = [x] if x is Vector3 else [x.basis.x, x.basis.y, x.basis.z, x.origin]
		for v in vs:
			f.append_array([v.x, v.y, v.z])
	return f.to_byte_array()
