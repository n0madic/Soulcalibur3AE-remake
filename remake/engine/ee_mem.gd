class_name EeMem
extends RefCounted
## A sparse model of the EE address space for code ported from the engine as it is written (remake/engine/motion_vm.gd):
## byte regions at their EE addresses, little-endian accessors.  The fighters, the globals and the KH11 motion tables live at
## the addresses the game uses (build B03: data = A10 data - 0x600, docs/10-b03-differences.md), so a pointer stored in one
## region (fighter +0x4254 the running channel, +0x22cc the opponent, +0x4274 the motion table) is followed as it is, and a
## state captured from the emulator (tools/motion_capture.py) loads byte for byte.  Floats are stored as float32, so every
## store rounds like the EE's single-precision registers do.

var bases := PackedInt64Array()
var datas: Array[PackedByteArray] = []
var _last := -1                           # the region the accessors try first, held in _lo / _d: set the three together (_hold)
var _lo := 0                              # the last region's base and bytes (the same array as its `datas` entry): a hit costs
var _d := PackedByteArray()               # no lookup in `bases` / `datas` (a word read 0.11 -> 0.07 us on the release template)
var _pages := {}                          # 4 KB page -> the regions over it (PackedInt32Array, in the order they were added)
var _flat := PackedInt32Array()           # page -> its one region, FLAT_NONE / FLAT_MANY: the misses' lookup below FLAT_PAGES
var _absent := PackedInt64Array()         # [lo, hi) pairs: unmapped on purpose, read without the miss report (absent())
var version := 0                          # counts `add`s: a reader's cached layout of mapped data holds while it stays
const PAGE := 12
const FLAT_PAGES := 0x2000000 >> PAGE     # the EE's 32 MB of main memory, where the ported objects live
const FLAT_NONE := -1                     # no region over the page
const FLAT_MANY := -2                     # more than one: the page's list decides
# The EE FPU's div.s by zero: the largest float 0x7f7fffff = (2^24 - 1) x 2^104, signed by the operands (+0 / +0 too); built
# from exact factors, since the parser's 3.4028234663852886e38 can miss it by a double's ulp.
const FMAX := 16777215.0 * 1048576.0 * 1048576.0 * 1048576.0 * 1048576.0 * 1048576.0 * 16.0


## Map `data` at EE address `base` (replacing a region with the same base).
func add(base: int, data: PackedByteArray) -> void:
	version += 1
	var i := bases.find(base)
	if i >= 0:
		_unindex(i)
		datas[i] = data
		_index(i)
		if i == _last:
			_hold(i)                                # the held bytes are the new region's
		return
	bases.append(base)
	datas.append(data)
	_index(bases.size() - 1)


func _index(i: int) -> void:
	for p in range(bases[i] >> PAGE, ((bases[i] + maxi(datas[i].size(), 1) - 1) >> PAGE) + 1):
		var l: PackedInt32Array = _pages.get(p, PackedInt32Array())
		var k := l.bsearch(i)
		l.insert(k, i)
		_pages[p] = l
		_flat_page(p, l)


func _unindex(i: int) -> void:
	for p in range(bases[i] >> PAGE, ((bases[i] + maxi(datas[i].size(), 1) - 1) >> PAGE) + 1):
		var l: PackedInt32Array = _pages.get(p, PackedInt32Array())
		var k := l.find(i)
		if k >= 0:
			l.remove_at(k)
			_pages[p] = l
			_flat_page(p, l)


## Page p's entry of the flat table from its list `l`: the one region, else FLAT_NONE / FLAT_MANY.
func _flat_page(p: int, l: PackedInt32Array) -> void:
	if p < 0 or p >= FLAT_PAGES:
		return
	if _flat.is_empty():
		_flat.resize(FLAT_PAGES)
		_flat.fill(FLAT_NONE)
	_flat[p] = l[0] if l.size() == 1 else (FLAT_NONE if l.is_empty() else FLAT_MANY)


## Map `data` at `base` only where no region is mapped yet (static data under the live state): the uncovered pieces.
func add_under(base: int, data: PackedByteArray) -> void:
	var cuts := [[base, base + data.size()]]
	for i in bases.size():
		var lo := bases[i]
		var hi := lo + datas[i].size()
		var next := []
		for c in cuts:
			if hi <= c[0] or lo >= c[1]:
				next.append(c)
			else:
				if c[0] < lo:
					next.append([c[0], lo])
				if hi < c[1]:
					next.append([hi, c[1]])
		cuts = next
	for c in cuts:
		add(c[0], data.slice(c[0] - base, c[1] - base))


## `base` .. `base + size` is unmapped on purpose: its reads still give 0 and `has` false, but they are not reported or counted
## in `missing` (data an object was made without: FighterMotion's fighter spawned without its KH11 table, the tests' model-less
## fighters; the game spawns none such).  A region mapped there later is read as usual.
func absent(base: int, size: int) -> void:
	_absent.append(base)
	_absent.append(base + size)


func _is_absent(a: int, n: int) -> bool:
	for k in range(0, _absent.size(), 2):
		if a >= _absent[k] and a + n <= _absent[k + 1]:
			return true
	return false


## A zero-filled region of `size` bytes at `base`.
func alloc(base: int, size: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(size)
	add(base, b)
	return b


## Pairs of regions that overlap ([base a, base b]): a later region over an earlier one hides it (a block mapped over loaded
## data, as FootSteps once did over the stage push's).  The capture loaders overlap on purpose; a bout's memory must not.
func overlaps() -> Array:
	var out := []
	for i in bases.size():
		for j in range(i + 1, bases.size()):
			if bases[i] < bases[j] + datas[j].size() and bases[j] < bases[i] + datas[i].size():
				out.append([bases[i], bases[j]])
	return out


func region(base: int) -> PackedByteArray:
	var i := bases.find(base)
	return datas[i] if i >= 0 else PackedByteArray()


func has(a: int, n: int = 1) -> bool:
	return _find(a, n) >= 0


func _find(a: int, n: int) -> int:
	var lo := a - _lo
	if _last >= 0 and lo >= 0 and lo + n <= _d.size():
		return _last
	for i in _pages.get(a >> PAGE, PackedInt32Array()):    # the first region (in the order added) that holds a .. a + n
		var o := a - bases[i]
		if o >= 0 and o + n <= datas[i].size():
			_last = i                                    # _hold, inline
			_lo = bases[i]
			_d = datas[i]
			return i
	return -1


## Region `i` (-1: none) as the last one used, its base and bytes held for the accessors.
func _hold(i: int) -> void:
	_last = i
	_lo = bases[i] if i >= 0 else 0
	_d = datas[i] if i >= 0 else PackedByteArray()


## The index of the region holding a .. a + n (as the accessors find it: the last region used, else the first added that holds
## it), -1 for none, without the miss report: for a reader that decodes many words of one region from `datas` / `bases`.
func region_of(a: int, n: int = 1) -> int:
	return _find(a, n)


static var missing := {}                  # address page -> reads outside every region (printed once per page)


func _at(a: int, n: int) -> int:
	var p := a >> PAGE                      # a page under one region: that region or none (the accessors' misses, inline)
	if p >= 0 and p < _flat.size():
		var j := _flat[p]
		if j >= 0:
			var o := a - bases[j]
			if o >= 0 and o + n <= datas[j].size():
				_last = j                                # _hold, inline
				_lo = bases[j]
				_d = datas[j]
				return j
	var i := _find(a, n)
	if i < 0 and not _is_absent(a, n):
		var page := a & ~0xfff
		if not missing.has(page):
			print("EeMem: no region at 0x%x (+%d)" % [a, n])
		missing[page] = missing.get(page, 0) + 1
	return i


# The word accessors: the last region's bytes first (inline: they are the VM's hot path, ~15K a bout's tick), else `_at`, which
# takes the region holding the word as the last one (`_d`) or finds none (0 read, nothing written).
func u8(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o < _d.size():
		return _d[o]
	return _d[a - _lo] if _at(a, 1) >= 0 else 0


func s8(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o < _d.size():
		return _d.decode_s8(o)
	return _d.decode_s8(a - _lo) if _at(a, 1) >= 0 else 0


func u16(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o + 2 <= _d.size():
		return _d.decode_u16(o)
	return _d.decode_u16(a - _lo) if _at(a, 2) >= 0 else 0


func s16(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o + 2 <= _d.size():
		return _d.decode_s16(o)
	return _d.decode_s16(a - _lo) if _at(a, 2) >= 0 else 0


func u32(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o + 4 <= _d.size():
		return _d.decode_u32(o)
	return _d.decode_u32(a - _lo) if _at(a, 4) >= 0 else 0


func s32(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o + 4 <= _d.size():
		return _d.decode_s32(o)
	return _d.decode_s32(a - _lo) if _at(a, 4) >= 0 else 0


func u64(a: int) -> int:
	var o := a - _lo
	if o >= 0 and o + 8 <= _d.size():
		return _d.decode_s64(o)
	return _d.decode_s64(a - _lo) if _at(a, 8) >= 0 else 0


func f32(a: int) -> float:
	var o := a - _lo
	if o >= 0 and o + 4 <= _d.size():
		return _d.decode_float(o)
	return _d.decode_float(a - _lo) if _at(a, 4) >= 0 else 0.0


func w8(a: int, v: int) -> void:
	var o := a - _lo
	if o >= 0 and o < _d.size():
		_d[o] = v & 0xff
	elif _at(a, 1) >= 0:
		_d[a - _lo] = v & 0xff


func w16(a: int, v: int) -> void:
	var o := a - _lo
	if o >= 0 and o + 2 <= _d.size():
		_d.encode_u16(o, v & 0xffff)
	elif _at(a, 2) >= 0:
		_d.encode_u16(a - _lo, v & 0xffff)


func w32(a: int, v: int) -> void:
	var o := a - _lo
	if o >= 0 and o + 4 <= _d.size():
		_d.encode_u32(o, v & 0xffffffff)
	elif _at(a, 4) >= 0:
		_d.encode_u32(a - _lo, v & 0xffffffff)


func w64(a: int, v: int) -> void:
	var o := a - _lo
	if o >= 0 and o + 8 <= _d.size():
		_d.encode_s64(o, v)
	elif _at(a, 8) >= 0:
		_d.encode_s64(a - _lo, v)


func wf(a: int, v: float) -> void:
	var o := a - _lo
	if o >= 0 and o + 4 <= _d.size():
		_d.encode_float(o, v)
	elif _at(a, 4) >= 0:
		_d.encode_float(a - _lo, v)


## The region the accessors read every word of a .. a + n from, one at a time, when one region gives them all at once: the last
## region used, else the one region over a's page (any region holding `a` is that one, so the word reads would take it too);
## -1: read word by word (overlapping regions, a span over a region's end, a miss).  Sets `_last` as the word reads would.
func _bulk(a: int, n: int) -> int:
	var o := a - _lo
	if _last >= 0 and o >= 0 and o + n <= _d.size():
		return _last
	var p := a >> PAGE
	if p >= 0 and p < _flat.size():
		var i := _flat[p]
		if i >= 0 and a >= bases[i] and a + n <= bases[i] + datas[i].size():
			_last = i                                    # _hold, inline
			_lo = bases[i]
			_d = datas[i]
			return i
	return -1


## The floats at a, a + 4, a + 8: three f32 reads.
func v3(a: int) -> Vector3:
	var i := _bulk(a, 12)
	if i < 0:
		return Vector3(f32(a), f32(a + 4), f32(a + 8))
	var d := datas[i]
	var o := a - bases[i]
	return Vector3(d.decode_float(o), d.decode_float(o + 4), d.decode_float(o + 8))


## The row matrix at `a` (rows x, y, z, origin of 16 bytes, their w words left) as a Transform3D: engine rows = basis columns.
func xf(a: int) -> Transform3D:
	var i := _bulk(a, 60)
	if i < 0:
		return Transform3D(v3(a), v3(a + 16), v3(a + 32), v3(a + 48))
	var d := datas[i]
	var o := a - bases[i]
	return Transform3D(Vector3(d.decode_float(o), d.decode_float(o + 4), d.decode_float(o + 8)),
			Vector3(d.decode_float(o + 16), d.decode_float(o + 20), d.decode_float(o + 24)),
			Vector3(d.decode_float(o + 32), d.decode_float(o + 36), d.decode_float(o + 40)),
			Vector3(d.decode_float(o + 48), d.decode_float(o + 52), d.decode_float(o + 56)))


## Three wf at a, a + 4, a + 8.
func put_v3(a: int, v: Vector3) -> void:
	var i := _bulk(a, 12)
	if i < 0:
		wf(a, v.x)
		wf(a + 4, v.y)
		wf(a + 8, v.z)
		return
	var o := a - bases[i]
	datas[i].encode_float(o, v.x)
	datas[i].encode_float(o + 4, v.y)
	datas[i].encode_float(o + 8, v.z)


## `t` into the row matrix at `a` (xf's layout) and its origin's w 1.0; `zero_w` also writes the rows' w words 0.0.
func put_xf(a: int, t: Transform3D, zero_w: bool) -> void:
	var i := _bulk(a, 64)
	if i < 0:
		for r in 3:
			put_v3(a + 16 * r, t.basis[r])
			if zero_w:
				wf(a + 16 * r + 12, 0.0)
		put_v3(a + 48, t.origin)
		wf(a + 60, 1.0)
		return
	var o := a - bases[i]
	for r in 3:
		var v := t.basis[r]
		datas[i].encode_float(o + 16 * r, v.x)
		datas[i].encode_float(o + 16 * r + 4, v.y)
		datas[i].encode_float(o + 16 * r + 8, v.z)
		if zero_w:
			datas[i].encode_float(o + 16 * r + 12, 0.0)
	datas[i].encode_float(o + 48, t.origin.x)
	datas[i].encode_float(o + 52, t.origin.y)
	datas[i].encode_float(o + 56, t.origin.z)
	datas[i].encode_float(o + 60, 1.0)


## n f32 reads from `a` on.
func f32s(a: int, n: int) -> PackedFloat32Array:
	var i := _bulk(a, 4 * n)
	if i < 0:
		var out := PackedFloat32Array()
		out.resize(n)
		for k in n:
			out[k] = f32(a + 4 * k)
		return out
	var d := datas[i]
	var o := a - bases[i]
	var out := PackedFloat32Array()                      # word by word, as f32 gives them (not to_float32_array: a signalling
	out.resize(n)                                        # NaN comes out quiet, as through the double)
	for k in n:
		out[k] = d.decode_float(o + 4 * k)
	return out


## Copy n bytes from src to dst (FUN_0012ff20 / memcpy), byte by byte forward: dst inside src .. src + n repeats bytes.
func copy(dst: int, src: int, n: int) -> void:
	if n <= 0:
		return
	# one region holding both (the reads and the writes alternate, each taking the last region used), and the forward copy
	# reading every byte before it writes it
	if dst <= src or src + n <= dst:
		var i := _bulk(src, n)
		if i >= 0 and dst >= bases[i] and dst + n <= bases[i] + datas[i].size():
			var o := src - bases[i]
			var bytes := datas[i].slice(o, o + n)
			o = dst - bases[i]
			for k in n:
				datas[i][o + k] = bytes[k]
			return
	for k in n:
		w8(dst + k, u8(src + k))


## Float32 rounding of a value computed in double precision (the EE computes in single precision).
static func f(v: float) -> float:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_float(0, v)
	return b.decode_float(0)


## a / b on the EE's FPU (div.s): the quotient to the nearest float32, x / 0 the largest float FMAX signed by both operands'
## signs (+0 / +0 too) where Godot would give an infinity or a NaN.
static func div(a: float, b: float) -> float:
	if b != 0.0:
		return f(a / b)
	return -FMAX if _sign_bit(a) != _sign_bit(b) else FMAX


static func _sign_bit(v: float) -> bool:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_double(0, v)
	return b[7] & 0x80 != 0


## s16 / u16 views of an int.
static func s16v(v: int) -> int:
	v &= 0xffff
	return v - 0x10000 if v & 0x8000 else v


static func s32v(v: int) -> int:
	v &= 0xffffffff
	return v - 0x100000000 if v & 0x80000000 else v


## The script's half-float argument (motion-commands.md 1.1): sign, 5-bit exponent re-biased by 0x70, 10-bit mantissa.
static func half(v: int) -> float:
	v = s16v(v)
	if v == 0:
		return 0.0
	var neg := v < 0
	var m := -v if neg else v
	var bits := (((m >> 10) & 0x1f) + 0x70) << 23 | (m & 0x3ff) << 13
	if neg:
		bits |= 0x80000000
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, bits)
	return b.decode_float(0)
