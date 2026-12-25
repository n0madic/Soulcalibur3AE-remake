class_name ShadowVolumes
extends RefCounted
## The fighters' shadows: modifier volumes ("MdfV", docs/05 3 "Shadows"; B03 code).  ShadowRS builds each side's volume objects
## `Sdw<side + 1>` from the fighter's and its weapon's records (FUN_001fc448, the tables of `extras.sc3_shadow_volumes`,
## tools/shadow_volumes.py), each one a prism on a matrix-array slot (FUN_001fb3a8: a box or a stadium outline extruded along y
## 0 .. 1, FUN_001f8d90 / FUN_001f9110).  Every frame the side's ChkLand task (FUN_001fbd18) takes the floor under the slots
## (StagePush's floor, FUN_001c28b0) and a copy of the side's shadow direction (the evaluator's +0x710 + 0x10 ch), and each
## volume's draw callback (FUN_001f9eb0, `volume`) stretches its prism from the bone along that direction down past the floor.
## The pass (MdfV-Stt / C2S / End) darkens every pixel of the scene whose count of the drawn volumes holding it is not 0 modulo
## 16 to the shadow colour (`colour`, FUN_001f9200: (Cs - Cd) As + Cd); a volume of a negative bone record counts - 1 (its
## instance type 0x42 swaps the two ALPHAs, `mask_level`; Tira's ring, resource 0x23).  `ShadowPass` draws it.
## Engine matrices are Transform3D here (basis columns = the rows, origin = row 3; the engine's points are row vectors).
## Not ported: FUN_001fbc80's path without a ChkLand task and FUN_001fc758's volumes (the demo scene's and the event objects'
## lists, docs/05 3 "Shadows"), the link of a negative
## bone record to a creating Sdw (FUN_001fb3a8's kind 0x8012 parent; the fighters' volumes are made under ShadowRS, never an
## Sdw), resource 0x4a's anchor slots (FUN_001fb8f0: no roster resource), fighter ids from 0x50 (FUN_001fc1a8's info byte 6:
## no roster id reaches them).

const PATH := "res://assets/shadow_volumes.glb"
const FIGHTER_ROWS := 4                   # 0x42d358: 4 strings per fighter id
const FIGHTER_IDS := 0x50
const WEAPON_ROWS := 9                    # 0x42d858: 9 strings per weapon / resource id
const WEAPON_IDS := 0x28
const WEAPON_LIST_FROM := 0x2f            # FUN_001fc240: ids above take the list 0x42ddf8
const WEAPON_ID_MAX := 0x55               # FUN_001fc178: a resource id from this takes 0x1a
const WEAPON_ID_ELSE := 0x1a
const NT_ID := 0x27                       # FUN_001fc448: fighter 0x27 (Night Terror) takes weapon 0x27
const NO_FIGHTER_ROWS := [0x2b, 0x2c, 0x13]   # FUN_001fc448: no fighter records (0x13 Inferno)
const ROW_COSTUME_B := 8                  # the weapon row of k = 1
const SIZE_SCALE := 0.625                 # FUN_001fb3a8
const OFFSET_X := 0.39999998              # FUN_001fb3a8: the offset's x + 0.4 size x
const REACH := 4.0                        # FUN_001fb3a8 +0xcc: 4 x the largest size
const WEAPON_SLOTS := Vector2i(0x17, 0x1f)   # FUN_001fb3a8: these slots follow the weapon model's draw flag
const LIMB_SLOTS := [0x10, 0x11, 0x14, 0x15] # FUN_001fb3a8 +0xb6 (bone bytes 0xe, 0xf, 0x12, 0x13)
const SLOT_BASE := 2                      # the model's matrix pointer +0x5c is the array's slot 2: bone byte b = slot b + 2
const FLOOR_SLOTS := 0x332214             # FUN_001fbd18: the slots (bits) with a floor query of their own
const FLOORS := 30                        # ChkLand +0x50 .. +0xc4
const FLOOR_QUERIES := 21                 # the slots 2 .. 22
const FLOOR_MIN := -5.0
const FLOOR_SNAP := 0.005999999           # below this the new floor, up to FLOOR_EASE_MAX eased, above it the new floor
const FLOOR_EASE_MAX := 0.19999999
const FLOOR_KEEP := 0.84999996
const FLOOR_TAKE := 0.14999999
const FLOOR_LOW := -4.0                   # FUN_001fbbf0: a floor at or below this is not taken as the lower
const DIR_SCALE := 0.75                   # FUN_001fbd18: the probe moves by the direction x 0.75 of the slot's height
const EPS := 1.5258789e-05                # FUN_001f9eb0: a slot whose row 0 is below this is not drawn
const DROP := -0.14999999                 # the slot this far below its floor drops the volume
const HIGH := 0.29999998                  # above this the volume starts its own size away from the slot
const NEAR := 0.125                       # + the reach: the camera depth the volume must keep
const SIDE_BITS := 0x3fe00ee4             # FUN_001f9eb0 branch A: the bone bytes that measure to their +0x6b slot
const FLIP := 0.5                         # FUN_001013e8(0.5): the half turn that mirrors a slot whose row 0 points up
const EDGE := 0.027999997                 # the margin over the floor
const EDGE_SIZE := 0.049999997            # + 0.05 size y for a volume not on a limb slot
const ROW0_EASE := 0.75                   # FUN_00103050(0.75): the long axis eases to its new value
const C := Vector3(1, 0, 0)               # DAT_004c7600
const REMAP_MODES := [10, 0x10]           # FUN_001fc448: in these modes (DAT_0041971e) or phase 0x17 kinds 2 / 1 take 3 / 4
const REMAP_PHASE := 0x17                  # (mode 10, the demonstration, is the one the port runs)
const MIX_LOW := -1.0                     # FUN_001f9200: a fighter below this height takes the other's colour (+0x4454)
const MIX_FAINT := 0.0078125              # (DAT_00398f60 >= 2) a colour this faint gives way to the other
const VIDEO_MODE := 1                     # DAT_00398f60: every writer stores 1 (B03 0x19a140 / 0x13cab8 / 0x13cbc0)
const NEAR_W := 0.08                      # FUN_001fabc0: a vertex nearer than this (its clip w) drops the whole volume
const MASK_LEVELS := 16                   # the mask's levels: 248 + 16 n modulo 256, 5 bits a channel
const GS_CENTRE := 2048.0                 # the projection's x' = -fx x + 2048 z: the frame's centre in GS coordinates
const GS_GUARD := 4096.0                  # FUN_001fabc0: a vertex whose ftoi4 x / y leaves 16 bits (0 .. 4095.9) drops it too
const FTOI4 := 16.0
const BOX_SLACK := 1e-3                    # `box_kept`: the share of each bound kept free for the rounding
const FRAME_HALF_H := 224.0               # the frame's 448 lines about its centre: fy = this / tan(fov / 2)
const PIXEL_ASPECT := GsDepth.CONTEXT_ASPECT.x / GsDepth.CONTEXT_ASPECT.y   # the x focal over the y focal (fx / fy)

## The meshes (FUN_001f9110): kind -> [the stadium's end radius r, its half-turn segments n]; kind 0 is the box (r 0).
const MESHES := [[0.0, 0], [0.5, 2], [0.69999999, 3], [0.75, 6], [0.19999999, 6]]

static var _tables: Dictionary

## One volume object (task +0x50 = the instance, inst offsets in the comments).
class Sdw:
	var side := 0
	var slot := 2                        # +0x64 + 2: the matrix-array slot
	var size := Vector3.ZERO             # +0x30: the record's sizes x 0.625
	var offset := Vector3.ZERO           # +0x40
	var kind := 0                        # the mesh
	var sign := 1                        # +0x0: 0x48 adds, 0x42 (a negative bone) subtracts (`mask_level`)
	var weapon := false                  # +0x58: drawn with the weapon model
	var limb := false                    # +0x66
	var far := false                     # +0x6f: the bone code above 0xff
	var ref_b := 0                       # +0x6b / +0x6c / +0x6d: slots of the length probes (0: none)
	var ref_c := 0
	var ref_d := 0
	var f70 := 0.0                       # +0x70 / +0x74 / +0x78
	var f74 := 0.0
	var f78 := 0.0
	var reach := 0.0                     # +0x7c
	var fade := 0.0                      # +0x90 (the task is zeroed at creation)
	var s := 0.0                         # +0x60: the eased start along the direction
	var row0 := Vector3.ZERO             # +0xa0: the eased long axis
	var flipped := false                 # +0x6a
	var drawn := false                   # +0x1e at the frame's end
	var dropped := false                 # +0x2c < 0: FUN_001fabc0 dropped it when it was drawn last (`gs_kept`)
	var owner: Sdw                       # +0x88: a subtracting volume's: the one made before it, with which it goes
	var matrix := Transform3D()          # +0xf0 .. +0x12c


var objs := [[], []]                      # per side: Sdw
var floors := [PackedFloat32Array(), PackedFloat32Array()]   # ChkLand +0x50 ..
var dirs := [Vector4(0, -1, 0, 1), Vector4(0, -1, 0, 1)]     # DAT_0042e0c0 + 0x10 side: (direction, 1 / -y)
var anchors := [{}, {}]                   # slots ChkLand writes (FUN_001fba00: Setsuka's slot 26)
var res_ids := [0, 0]


## The tables of shadow_volumes.glb, loaded once ({} without the file).
static func tables() -> Dictionary:
	if _tables.is_empty() and ResourceLoader.exists(PATH):
		var scene := load(PATH) as PackedScene
		if scene:
			var n := scene.instantiate()
			for c in [n] + n.find_children("*", "", true, false):
				var e = c.get_meta("extras") if c.has_meta("extras") else null
				if e is Dictionary and e.has("sc3_shadow_volumes"):
					_tables = e.sc3_shadow_volumes
					break
			n.free()
	return _tables


## FUN_001fc2f8: a string's records as rows [sx, sy, sz, kind, ox, oy, oz, bone] (sizes and offsets x 0.01 x the letter's scale
## 1 + (c - 'A') / 4; a bone code of magnitude 0x40 or more moves by 0xc0 away from 0).
static func rows(s: Dictionary) -> Array:
	var scale := (int(s.c) - 0x41) * 0.25 + 1.0
	var out := []
	for r in s.r:
		var b := int(r[7])
		if absi(b) >= 0x40:
			b = b + 0xc0 if b >= 0 else -(absi(b) + 0xc0)
		out.append([r[0] * 0.01 * scale, r[1] * 0.01 * scale, r[2] * 0.01 * scale, float(r[3]),
				r[4] * 0.01 * scale, r[5] * 0.01 * scale, r[6] * 0.01 * scale, float(b)])
	return out


static func _string(t: Dictionary, i: int) -> Dictionary:
	return t.strings[i]


static func _letter_ok(s: Dictionary) -> bool:
	return int(s.c) >= 0x41 and int(s.c) <= 0x5a


## FUN_001fc1a8: the fighter's string (id, k & 1); a string not starting with a capital falls back to the table's first.
static func fighter_string(t: Dictionary, id: int, k: int) -> Dictionary:
	if id >= FIGHTER_IDS:
		id = 0                           # [not ported: info byte 6 picks id 10] no roster id reaches it
		k = 0
	if k > 7:
		k -= 8
	if k > 3 or k < 0:
		k = 0
	var s := _string(t, int(t.fighters[id * FIGHTER_ROWS + k]))
	return s if _letter_ok(s) else _string(t, int(t.fighters[0]))


## FUN_001fc240: the weapon's string (resource id w, row); ids above 0x2f take the list (row above 6 -> 0), 0x28 .. 0x2f and the
## ids the list does not hold take 0.
static func weapon_string(t: Dictionary, w: int, row: int) -> Dictionary:
	if w > WEAPON_IDS - 1:
		if w > WEAPON_LIST_FROM:
			for l in t.weapon_list:
				if int(l[0]) == w:
					var s := _string(t, int(l[(row if row <= 6 else 0) + 1]))
					return s if _letter_ok(s) else _string(t, int(t.weapons[0]))
		w = 0
		row = 0
	if row > 8:
		row = 0
	var s := _string(t, int(t.weapons[w * WEAPON_ROWS + row]))
	return s if _letter_ok(s) else _string(t, int(t.weapons[0]))


## FUN_001fc448's records of a fighter: its own (fighter id +0x2320, k = +0x232e) then its weapon's (FUN_001fc178 of the resource
## id +0x2322; 0x27 for fighter 0x27; row 8 for k = 1).
static func records(t: Dictionary, char_id: int, res_id: int, k: int) -> Array:
	var w := res_id if res_id >= 0 and res_id < WEAPON_ID_MAX else WEAPON_ID_ELSE
	if char_id == NT_ID:
		w = NT_ID
	var out := []
	if not char_id in NO_FIGHTER_ROWS:
		out += rows(fighter_string(t, char_id, k & 1))
	out += rows(weapon_string(t, w, ROW_COSTUME_B if k == 1 else 0))
	return out


## Whether the volumes built in game mode `mode`, battle phase `phase` take the finer meshes (`mesh_kind`'s `remap`).
static func remaps(mode: int, phase: int) -> bool:
	return mode in REMAP_MODES or phase == REMAP_PHASE


## FUN_001fc448's mesh of a record kind (kinds outside 0 .. 4 take the box).
static func mesh_kind(kind: int, remap: bool) -> int:
	if remap:
		kind = {2: 3, 1: 4}.get(kind, kind)
	return kind if kind >= 0 and kind < 5 else 0


## FUN_001fb3a8: one record's volume.
static func make(rec: Array, side: int, remap := false) -> Sdw:
	var o := Sdw.new()
	o.side = side
	o.kind = mesh_kind(int(rec[3]), remap)
	var b := int(rec[7])
	if b > 0xff:
		b &= 0xff
		o.far = true
	if b < 0:
		o.sign = -1
		b = -b
	if b > 0xff:
		b &= 0xff
		o.far = true
	o.slot = b
	var bb := (b - SLOT_BASE) & 0xff
	o.weapon = b >= WEAPON_SLOTS.x and b <= WEAPON_SLOTS.y
	o.limb = b in LIMB_SLOTS
	o.size = Vector3(absf(rec[0] * SIZE_SCALE), rec[1] * SIZE_SCALE, rec[2] * SIZE_SCALE)
	o.offset = Vector3(rec[4] + o.size.x * OFFSET_X, rec[5], rec[6])
	o.reach = maxf(o.size.x, maxf(o.size.y, o.size.z)) * REACH
	match bb:                                         # +0xbb / +0xc0
		5, 6, 7:
			o.f70 = 0.25
			o.ref_b = 0x12
		9, 10, 11:
			o.f70 = 0.25
			o.ref_b = 0xe
		0x15, 0x16:
			o.f70 = 0.45
			o.ref_b = 0xe
		_:
			o.f70 = 0.45
	match bb:                                         # +0xbc
		0, 1, 2, 0xc, 0xd:
			o.ref_c = 0x12
		0x11:
			o.ref_c = 0xe
	match bb:                                         # +0xbd / +0xc4 / +0xc8
		0, 1, 2, 0xc:
			o.ref_d = 0x12
			o.f74 = 0.29999998
			o.f78 = -1.0
		5, 6, 7:
			o.ref_d = 0x12
			o.f74 = 0.125
			o.f78 = -0.5
		9, 10, 11:
			o.ref_d = 0xe
			o.f74 = 0.125
			o.f78 = -0.5
	return o


## The volumes of a side's records in their order.  FUN_001fb3a8 links a subtracting one to the task made before it when that is
## a volume too.
static func volumes_of(recs: Array, side: int, remap := false) -> Array:
	var out := []
	for r in recs:
		var o := make(r, side, remap)
		if o.sign < 0 and not out.is_empty():
			o.owner = out[-1]
		out.append(o)
	return out


## ShadowRS's build of a side (FUN_001fc9a0 -> FUN_001fc448): ChkLand's floors and every record's volume.  `remap`: `remaps` of the
## running mode and phase.
func build(side: int, char_id: int, res_id: int, k: int, remap := false) -> void:
	var t := tables()
	objs[side] = []
	floors[side] = PackedFloat32Array()
	floors[side].resize(FLOORS)
	anchors[side] = {}
	res_ids[side] = res_id
	if t.is_empty():
		return
	objs[side] = volumes_of(records(t, char_id, res_id, k), side, remap)


## FUN_001fbbf0: the lower of two floors unless it is at or below -4 (then the other).
static func lower(a: float, b: float) -> float:
	if a < b:
		return a if a > FLOOR_LOW else b
	return a if b <= FLOOR_LOW else b


## ChkLand's update (FUN_001fbd18): `slot` (int -> Transform3D) the side's matrix array, `raw_dir` the evaluator's +0x710 + 0x10 ch
## as stored (last frame's evaluation), `floor` (x, z) -> the stage's floor (FUN_001c28b0, StagePush.floor_at).
func chk_land(side: int, slot: Callable, raw_dir: Vector4, floor: Callable) -> void:
	if res_ids[side] == 0x22:
		_anchor_setsuka(side, slot)
	var fl: PackedFloat32Array = floors[side]
	var first := 0.0
	var got := false
	for j in FLOOR_QUERIES:
		if FLOOR_SLOTS & (4 << j) == 0:
			fl[j] = first
			continue
		var m: Transform3D = slot.call(j + SLOT_BASE)
		var h := m.origin.y * DIR_SCALE
		var f: float = floor.call(m.origin.x + raw_dir.x * h, m.origin.z + raw_dir.z * h)
		if f < FLOOR_MIN:
			f = FLOOR_MIN
		if not got:
			got = true
			first = f
		var d := absf(fl[j] - f)
		fl[j] = fl[j] * FLOOR_KEEP + f * FLOOR_TAKE if d >= FLOOR_SNAP and d <= FLOOR_EASE_MAX else f
	fl[21] = fl[7]
	for j in range(22, FLOORS):
		fl[j] = first
	fl[12] = fl[0]
	fl[1] = lower(fl[0], fl[2])
	fl[5] = fl[2]
	fl[9] = fl[2]
	fl[6] = lower(fl[7], fl[2])
	fl[10] = lower(fl[11], fl[9])
	fl[13] = lower(fl[14], fl[12])
	fl[17] = lower(fl[18], fl[12])
	floors[side] = fl
	var d3 := Vector3(raw_dir.x, raw_dir.y, raw_dir.z).normalized()
	dirs[side] = Vector4(d3.x, d3.y, d3.z, 1.0 / -d3.y if d3.y != 0.0 else 0.0)


## FUN_001fba00 (ChkLand, resource 0x22): slot 26 from slot 24 (the umbrella's tip) squashed along slot 25's axis.
func _anchor_setsuka(side: int, slot: Callable) -> void:
	var a: Transform3D = slot.call(24)
	var b: Transform3D = slot.call(25)
	var f := clampf(1.0 - absf(a.basis.x.dot(b.basis.x)), 0.0, 1.0)
	var g := f * 8.0 + 1.0
	var p := a * Vector3(f * 0.65, 0, 0)
	anchors[side][26] = Transform3D(Basis(a.basis.x * (1.0 - f * 0.875), a.basis.y * g, a.basis.z * g), p)


## The world matrix of slot `i` (ChkLand's anchors over the array).
func _slot(side: int, slot: Callable, i: int) -> Transform3D:
	return anchors[side].get(i, slot.call(i))


## `volume`'s `depth` that leaves every volume whole: every point far from the camera, so none is shortened or hidden for it.  The
## remake's own: the arcade cuts a volume near the camera and drops it with a vertex off the GS's guard band (`gs_dropped`), and
## a leg's shadow then breaks off at the foot under a low, near camera.
const WHOLE := Vector4(0, 0, 0, 1e6)


## FUN_001f9eb0 (the ChkLand path): one frame of `o`; `e_view` the channel's +0x16ac + 0x20 ch, `depth` the column of the world
## -> screen matrix whose product is the camera depth (render context +0x448's w), or WHOLE.  Sets o.matrix and o.drawn.
func volume(o: Sdw, slot: Callable, e_view: float, depth: Vector4, shown: bool) -> void:
	o.drawn = shown
	if o.owner and (not o.owner.drawn or o.owner.dropped):   # the owner's step ran before it this frame, its draw the frame before
		o.drawn = false
		return
	var m := _slot(o.side, slot, o.slot)
	if absf(m.basis.x.x) < EPS and absf(m.basis.x.y) < EPS and absf(m.basis.x.z) < EPS:
		o.drawn = false                          # computed on, not drawn
	var flip := m.basis.x.y > 0.0
	var p := m * o.offset
	var w := Transform3D(Basis(-m.basis.x, -m.basis.y, m.basis.z) if flip else m.basis, p)
	var dv: Vector4 = dirs[o.side]
	var d := Vector3(dv.x, dv.y, dv.z)
	var fl: PackedFloat32Array = floors[o.side]
	var fi := o.slot - SLOT_BASE
	var floor_y := fl[fi] if fi >= 0 and fi < FLOORS else fl[0]
	var h := m.origin.y - floor_y
	if h < DROP:
		o.drawn = false
		return
	var low := true                              # iStack_b0
	var f19 := 0.0
	if h > HIGH:
		f19 = maxf(o.size.y, o.size.z)
		low = false
	var f18 := o.reach + NEAR
	w.basis = Basis(w.basis.x * o.size.x, w.basis.y * o.size.y, w.basis.z * o.size.z)
	var f15 := 0.0
	var b3 := false
	var b4 := false
	if e_view > 0.0:
		if o.far:
			var t := o.fade * 0.5
			f19 *= t
			o.fade = t
			f18 *= t
		b4 = true
		b3 = not o.limb
		if f19 > 0.0:
			if (SIDE_BITS >> ((o.slot - SLOT_BASE) & 31)) & 1 == 0:
				if o.ref_c != 0:
					f15 = (_slot(o.side, slot, o.ref_c + SLOT_BASE).origin - m.origin).length() + 0.25
			else:
				var v := _slot(o.side, slot, o.ref_b + SLOT_BASE).origin - m.origin
				f15 = o.f70 + v.length() * 1.25 if v.dot(d) > 0.0 else v.length()
			f19 *= 1.3299999
	else:
		var f17 := 0.75
		if f19 > 0.0:
			f17 = clampf(((e_view + 1.0) - 0.14999999) * 1.4285713, 0.0, 1.0)
			f19 *= f17 * 0.30000007 + 1.0999999
			if o.ref_d != 0:
				var f16 := d.y * o.f78 * 1.125
				var v := _slot(o.side, slot, o.ref_d + SLOT_BASE).origin - m.origin
				var f14 := v.dot(d)
				f15 = (o.f74 + v.length() * f14 if f14 > 0.0 else v.length() * f16) * f17
			var f20 := o.fade + (1.0 - o.fade) * 0.5      # the fade steps only for a volume that starts away from its slot
			f17 = f20 * 0.75
			o.fade = f20
		if o.far:
			f15 *= f17
			f18 *= f17
			f19 *= f17
	var s_old := o.s
	if not b3 and o.far:
		f15 = s_old
	else:
		f19 += (0.7 if b3 else 0.45) * h * -d.y
		if f15 > 0.0:
			f19 += f15 * (1.0 + d.y)
		f15 = s_old
	if f19 < f15:
		f19 = f19 * 0.5 + f15 * 0.5
	o.s = f19
	var f21 := h * dv.w + 0.25
	if not b3:
		f21 += 0.75
	var length := f21 - f19
	var clip := false
	if b4:
		var wf := _depth(p + d * f21, depth)
		if wf < f18:
			var wn := _depth(p + d * f19, depth)
			if f18 <= wn:
				var t := (wn - f18) / (wn - wf)
				if t > 0.0:
					length *= t
					clip = true
	else:
		var wn := _depth(p + d * f19, depth)
		if wn < f18:
			f19 += f18 - wn
			if length < f19:
				o.drawn = false
				return
	if w.basis.determinant() == 0.0:
		# a collapsed slot (row 0 below EPS: already not drawn): the EE inverts it anyway and its saturated floats reach the
		# long axis's easing; the port keeps the last axis [L]
		o.drawn = false
		return
	var dl := w.basis.inverse() * d
	var n := C.cross(dl).normalized()
	var a := C.cross(n)
	n = w.basis * n
	a = w.basis * a
	var end := w * C
	end = end - a if dl.x < 0.0 else end + a
	var row2 := n
	var base := d * f19
	end += base
	base += p
	var margin := EDGE
	var top := floor_y
	if not o.limb:
		margin = o.size.y * EDGE_SIZE + EDGE
		top += margin
	else:
		top += EDGE
	if end.y < top:
		end += d * ((end.y - top) * dv.w)
	if low or base.y < top:
		base += d * ((base.y - top) * dv.w)
		if row2.y < 0.0:
			row2 += d * (row2.y - margin)
		elif base.y - row2.y < top:
			row2 -= d * ((base.y - row2.y) - top)
	var d0 := end - base
	if o.flipped == flip:
		o.row0 = o.row0 * (1.0 - ROW0_EASE) + d0 * ROW0_EASE
	else:
		o.row0 = d0
		o.flipped = flip
	if not clip:
		length += maxf(absf(o.row0.y), absf(row2.y)) * dv.w
	o.matrix = Transform3D(Basis(o.row0, d * length, row2), base)


static func _depth(p: Vector3, c: Vector4) -> float:
	return p.x * c.x + p.y * c.y + p.z * c.z + c.w


## One frame of a side: ChkLand, then every volume.  `body_on` / `weapon_on` the model's and the weapon model's draw flags
## (+0x69).  Returns the drawn volumes [{matrix, kind, sign, obj}].
func step(side: int, slot: Callable, raw_dir: Vector4, floor: Callable, e_view: float, depth: Vector4, body_on := true,
		weapon_on := true) -> Array:
	chk_land(side, slot, raw_dir, floor)
	var out := []
	for o: Sdw in objs[side]:
		volume(o, slot, e_view, depth, weapon_on if o.weapon else body_on)
		if o.drawn:
			out.append({matrix = o.matrix, kind = o.kind, sign = o.sign, obj = o})
	return out


## FUN_001f9200: the pass's colour (rgb, alpha) of the channels' shadow colours `c1` / `c2` (+0x1510 + 0x10 ch, ch 1 / 2):
## `copy` 2 / 3 (DAT_0042b243 & 3: one side hidden, +0x233c) copies channel 1's to 2 / 2's to 1, a fighter below MIX_LOW
## (+0x4454) takes the other's; then the mix 3 : 1 toward the fainter (video mode < 2), else toward the stronger.
static func colour(c1: Vector4, c2: Vector4, copy := 0, low1 := false, low2 := false, video := VIDEO_MODE) -> Vector4:
	if copy == 2:
		c2 = c1
	elif copy == 3:
		c1 = c2
	if low1 and not low2:
		c1 = c2
	elif low2 and not low1:
		c2 = c1
	if video < 2:
		return c1.lerp(c2, 0.75 if c2.w < c1.w else 0.25)
	if c1.w < MIX_FAINT:
		return c2
	if c2.w < MIX_FAINT:
		return c1
	return c1.lerp(c2, 0.25 if c2.w <= c1.w else 0.75)


## FUN_001fabc0's drop [C code]: the volume is not drawn at all (its +0x2c -1) when one of its strip's vertices (the outline at
## y 0 and 1) lies nearer than NEAR_W or outside the GS's guard band; `view` the engine view matrix (engine_view's 16 floats,
## row vectors), `fy` the projection's y focal in pixels (fx = fy PIXEL_ASPECT).
static func gs_dropped(m: Transform3D, kind: int, view: PackedFloat32Array, fy: float) -> bool:
	var fx := fy * PIXEL_ASPECT
	if box_kept(m, view, fx, fy):
		return false
	for q in outline(kind):
		for y in 2:
			var p := m * Vector3(q.x, y, q.y)
			var vx := p.x * view[0] + p.y * view[4] + p.z * view[8] + view[12]
			var vy := p.x * view[1] + p.y * view[5] + p.z * view[9] + view[13]
			var w := p.x * view[2] + p.y * view[6] + p.z * view[10] + view[14]
			if not w >= NEAR_W:
				return true
			var gx := GS_CENTRE - fx * vx / w
			var gy := GS_CENTRE - fy * vy / w
			if not (gx * FTOI4 > -1.0 and gx * FTOI4 < GS_GUARD * FTOI4 and gy * FTOI4 > -1.0 and gy * FTOI4 < GS_GUARD * FTOI4):
				return true                      # ftoi4 truncates toward 0: down to -1 / 16 stays in
	return false


## Whether the box around the volume (x, z in -1 .. 1, y in 0 .. 1) lies inside every bound of `gs_dropped`, by BOX_SLACK at
## least: each bound is linear in the point once multiplied by w, so its least value over the box is the middle's less the three
## half edges'.  Then no vertex can drop the volume, the common case; false says nothing.
static func box_kept(m: Transform3D, view: PackedFloat32Array, fx: float, fy: float) -> bool:
	var c := m * Vector3(0, 0.5, 0)
	var x := m.basis.x
	var y := m.basis.y * 0.5
	var z := m.basis.z
	var w := Vector3(view[2], view[6], view[10])
	var cw := w.dot(c) + view[14]
	if not cw - absf(w.dot(x)) - absf(w.dot(y)) - absf(w.dot(z)) > NEAR_W * (1.0 + BOX_SLACK):
		return false
	var band := (GS_GUARD - GS_CENTRE) * (1.0 - BOX_SLACK)
	for k in 2:
		var row := Vector3(view[k], view[4 + k], view[8 + k]) * (fy if k else fx)
		var cr := row.dot(c) + view[12 + k] * (fy if k else fx)
		for n: Vector4 in [Vector4(w.x * band - row.x, w.y * band - row.y, w.z * band - row.z, cw * band - cr),
				Vector4(w.x * band + row.x, w.y * band + row.y, w.z * band + row.z, cw * band + cr)]:
			var v := Vector3(n.x, n.y, n.z)
			if not n.w - absf(v.dot(x)) - absf(v.dot(y)) - absf(v.dot(z)) > 0.0:
				return false
	return true


## The projection's y focal in pixels of a vertical field of view `fov_deg` (the Camera3D's fov, KEEP_HEIGHT).
static func focal_y(fov_deg: float) -> float:
	return FRAME_HALF_H / tan(deg_to_rad(fov_deg) * 0.5)


## The volumes ([{matrix, kind, sign}], `step`) the GS draws under the camera (`gs_dropped`); the volume objects of `step`
## (`obj`) keep whether they were dropped, for the ones that go with them on the next frame (`Sdw.owner`).
static func gs_kept(vols: Array, view: PackedFloat32Array, fy: float) -> Array:
	var out := []
	for v: Dictionary in vols:
		var d := gs_dropped(v.matrix, int(v.kind), view, fy)
		if v.has("obj"):
			(v.obj as Sdw).dropped = d
		if not d:
			out.append(v)
	return out


## Those of `vols` (`step`) that another volume goes with: the ones whose drop a tick without a picture has to know.
func owners(vols: Array) -> Array:
	var own := []
	for side in objs:
		for o: Sdw in side:
			if o.owner:
				own.append(o.owner)
	return vols.filter(func(v: Dictionary) -> bool: return v.obj in own) if own else []


## The mask's level at the world point `p` under the kept volumes `vols` ([{matrix, kind, sign}], `gs_kept`) [C code: FUN_001fabc0,
## MdfV-Stt / C2S / End]: of each volume the faces in front of the point (z test GEQUAL on the scene's depth) draw, the
## front-facing ones adding 16 and the back-facing ones subtracting 16 on the mask's 5-bit channels (swapped for a subtracting
## volume), which wrap (COLCLAMP off).  A kept volume never holds the camera (it would have a vertex nearer than NEAR_W), so
## it changes the level by its sign where it holds the point and leaves it elsewhere.  MdfV-End darkens where the mask is not
## white: the level (modulo MASK_LEVELS) not 0.
static func mask_level(vols: Array, p: Vector3) -> int:
	var n := 0
	for v in vols:
		if inside(int(v.kind), (v.matrix as Transform3D).affine_inverse() * p):
			n += int(v.sign)
	return posmod(n, MASK_LEVELS)


## The volume's cross-section (y 0 .. 1): FUN_001f8d90's stadium outline in x / z (ends of x radius r, z radius 1, n half-turn
## segments each), kind 0 the box's square (FUN_001f9110).  In order around the outline.
static func outline(kind: int) -> PackedVector2Array:
	if not _outlines.has(kind):
		_outlines[kind] = _make_outline(kind)
	return _outlines[kind]


static var _outlines := {}               # kind -> outline: made once (gs_dropped asks for it per volume and frame); read only


static func _make_outline(kind: int) -> PackedVector2Array:
	var r: float = MESHES[kind][0]
	var n: int = MESHES[kind][1]
	if n == 0:
		return PackedVector2Array([Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1)])
	var step := float(180 / n) / 360.0
	var out := PackedVector2Array()
	for i in n + 1:
		var a := i * step * TAU
		out.append(Vector2(-(1.0 - r) - sin(a) * r, cos(a)))
	for i in n + 1:
		var a := (0.5 + i * step) * TAU
		out.append(Vector2((1.0 - r) - sin(a) * r, cos(a)))
	return out


## Whether the volume's local point q lies inside its prism (y 0 .. 1, inside the convex outline).
static func inside(kind: int, q: Vector3) -> bool:
	if q.y < 0.0 or q.y > 1.0:
		return false
	var o := outline(kind)
	var p := Vector2(q.x, q.z)
	var sgn := 0.0
	for i in o.size():
		var a := o[i]
		var b := o[(i + 1) % o.size()]
		var c := (b - a).cross(p - a)
		if absf(c) < 1e-9:
			continue
		if sgn == 0.0:
			sgn = signf(c)
		elif signf(c) != sgn:
			return false
	return true
