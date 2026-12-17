class_name HitShapes
extends RefCounted
## The collision shape lists of a fighter's collision owner (fighter +0x3df0, docs/formats/model.md 7.1): FUN_001b8600 (A10)
## builds shape objects from a table of records into a list and is called for two lists:
##   +0x210 (count +0x20c, size +0x214): the hit detection's set (HitTest), from the weapon's hit shape table = WEAP chunk 1
##          (the weapon loader FUN_001dffb0; fighter glb extras.sc3_hit_shapes, the nested weapon's chunk 1);
##   +0x200 (count +0x208, size +0x204): the body push's set (WorldStep), from a table in the executable (BODY, the same for
##          every fighter; A10 0x4c47e0, B03 0x4c41e0).
## Records until a negative kind: kind 0 sphere (0x20 bytes -> a 0x60-byte object, FUN_001b98e8), kind 1 two points (0x28 ->
## 0x90, FUN_001b9ab8), kind 2 triangle (0x30 -> 0x90, FUN_001b9dc0).  The objects follow one another from `dest`; +0x10 links
## the next one and +0x14 holds the distance to it.  Equal to the captured lists of motion_world2.json byte for byte but for
## the words the hit test writes every frame and the words the constructors leave as they find them (+0x1c, +0x88, +0x8c).

const OWNER := 0x3df0
const HIT := 0x210                         # the hit detection's list (owner +): head, count -4, size +4
const BODY_LIST := 0x200                   # the body push's list: head, count +8, size +4
const REC_SIZE := {0: 0x20, 1: 0x28, 2: 0x30}
const OBJ_SIZE := {0: 0x60, 1: 0x90, 2: 0x90}
const VTABLE := {0: 0x4b2718, 1: 0x4b26e0, 2: 0x4b26a8}   # B03 (A10 0x4b2d18 / 0x4b2ce0 / 0x4b2ca8)
## The executable's body table (B03 0x4c41e0): 17 spheres [id, centre x, y, z (in the slot's frame), radius, weight, matrix-array
## slot]; the record word +4 is 0 in all of them.
const BODY := [
	[0, 0.0399999991, 0.0, 0.119999997, 0.135000005, 1.0, 5],
	[2, 0.101999998, 0.0, 0.0, 0.182999998, 1.0, 3],
	[3, 0.159999996, -0.0299999993, 0.0, 0.180000007, 0.300000012, 14],
	[4, 0.100000001, 0.0, 0.0, 0.108000003, 0.200000003, 9],
	[5, 0.100000001, 0.0, 0.0, 0.108000003, 0.200000003, 13],
	[6, 0.0949999988, -0.0799999982, -0.00999999978, 0.142000005, 0.200000003, 17],
	[7, 0.0949999988, -0.0799999982, 0.00999999978, 0.142000005, 0.200000003, 21],
	[8, 0.075000003, 0.0149999997, 0.0799999982, 0.142000005, 0.300000012, 7],
	[9, 0.075000003, 0.0149999997, -0.0799999982, 0.142000005, 0.300000012, 11],
	[10, 0.0599999987, 0.0199999996, 0.0199999996, 0.112000003, 0.200000003, 8],
	[11, 0.0599999987, 0.0199999996, -0.0199999996, 0.112000003, 0.200000003, 12],
	[12, 0.275000006, 0.0350000001, 0.0399999991, 0.172000006, 0.200000003, 15],
	[13, 0.275000006, 0.0350000001, -0.0399999991, 0.172000006, 0.200000003, 19],
	[14, 0.0399999991, -0.0199999996, 0.0, 0.137999997, 0.200000003, 16],
	[14, 0.284999996, -0.0149999997, 0.0, 0.123000003, 0.200000003, 16],
	[15, 0.0399999991, -0.0199999996, 0.0, 0.137999997, 0.200000003, 20],
	[15, 0.284999996, -0.0149999997, 0.0, 0.123000003, 0.200000003, 20]]


## FUN_001b8600: build the objects of `records` at `dest` (mapped here) into the list at `head`, the layer count at `count` and
## the 16-aligned size at `size`.  The count is one more than the largest id the loop reads after each record, i.e. that of the
## next record and of the terminator, as the code does.  Returns the size.
static func build(m: EeMem, records: PackedByteArray, dest: int, head: int, count: int, size: int) -> int:
	var total := 0
	var o := 0
	while o + 4 <= records.size() and records.decode_s16(o) >= 0:
		var k := records.decode_s16(o)
		if not REC_SIZE.has(k) or o + REC_SIZE[k] > records.size():
			break
		total += OBJ_SIZE[k]
		o += REC_SIZE[k]
	m.alloc(dest, (total + 0xf) & ~0xf)
	m.w32(count, 0)
	m.w32(head, dest)
	var at := dest
	var prev := 0
	var n := 0
	o = 0
	while o + 4 <= records.size() and records.decode_s16(o) >= 0:
		var k := records.decode_s16(o)
		if not REC_SIZE.has(k) or o + REC_SIZE[k] > records.size():
			break
		n += 1
		if prev != 0:
			m.w32(prev + 0x10, at)
			m.w32(prev + 0x14, at - prev)
		_construct(m, at, k, records.slice(o, o + REC_SIZE[k]))
		prev = at
		at += OBJ_SIZE[k]
		o += REC_SIZE[k]
		var id := records.decode_u16(o + 2) if o + 4 <= records.size() else 0
		if m.s32(count) < id + 1:
			m.w32(count, id + 1)
	if n < 1:
		m.w32(head, 0)
	var aligned := ((at + 0xf) & ~0xf) - dest
	m.w32(size, aligned)
	return aligned


## FUN_001b98e8 / FUN_001b9ab8 / FUN_001b9dc0: the object header (+0 the id bit, +8 the record word, +0xc active, +0xe kind, +0xf
## the id's low byte = layer, +0x18 vtable) and the shape: point 1 at +0x20 (w 1), sphere radius +0x50 / +0x54 (current, base),
## weight +0x58, slot +0x5c; two points: point 2 at +0x30 (w 1), slots +0x80 / +0x84; triangle: points 2 / 3 at +0x30 / +0x40,
## slot +0x80.
static func _construct(m: EeMem, a: int, k: int, r: PackedByteArray) -> void:
	var id := r.decode_u16(2)
	m.w64(a, 1 << id)
	m.w32(a + 8, r.decode_u32(4))
	m.w16(a + 0xc, 1)
	m.w8(a + 0xe, k)
	m.w8(a + 0xf, id & 0xff)
	m.w32(a + 0x10, 0)
	m.w32(a + 0x14, 0)
	m.w32(a + 0x18, VTABLE[k])
	_copy(m, a + 0x20, r, 8, 12)
	m.wf(a + 0x2c, 1.0)
	match k:
		0:
			_copy(m, a + 0x50, r, 0x14, 4)
			_copy(m, a + 0x54, r, 0x14, 12)
		1:
			_copy(m, a + 0x30, r, 0x18, 12)
			m.wf(a + 0x3c, 1.0)
			_copy(m, a + 0x80, r, 0x14, 4)
			_copy(m, a + 0x84, r, 0x24, 4)
		2:
			_copy(m, a + 0x30, r, 0x14, 12)
			m.wf(a + 0x3c, 1.0)
			_copy(m, a + 0x40, r, 0x20, 12)
			m.wf(a + 0x4c, 1.0)
			_copy(m, a + 0x80, r, 0x2c, 4)


static func _copy(m: EeMem, a: int, r: PackedByteArray, o: int, n: int) -> void:
	for i in range(0, n, 4):
		m.w32(a + i, r.decode_u32(o + i))


## BODY as the executable's record bytes (kind 0, terminated by kind -1).
static func body_records() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(0x20 * BODY.size() + 4)
	for i in BODY.size():
		var e: Array = BODY[i]
		var o := 0x20 * i
		b.encode_s16(o, 0)
		b.encode_u16(o + 2, e[0])
		for c in 5:
			b.encode_float(o + 8 + 4 * c, e[1 + c])
		b.encode_u32(o + 0x1c, e[6])
	b.encode_s16(0x20 * BODY.size(), -1)
	return b


## Build fighter `f`'s two lists: the body set at `dest` and the weapon's hit shapes (`weapon`: WEAP chunk 1) after it.
static func setup(m: EeMem, f: int, weapon: PackedByteArray, dest: int) -> void:
	var o := f + OWNER
	var used := build(m, body_records(), dest, o + BODY_LIST, o + BODY_LIST + 8, o + BODY_LIST + 4)
	build(m, weapon, dest + used, o + HIT, o + HIT - 4, o + HIT + 4)


## The body push's spheres (WorldStep.bodies) of BODY.
static func body_spheres() -> Array:
	var out := []
	for e in BODY:
		out.append({center = Vector3(EeMem.f(e[1]), EeMem.f(e[2]), EeMem.f(e[3])), radius = EeMem.f(e[4]),
				weight = EeMem.f(e[5]), slot = int(e[6])})
	return out
