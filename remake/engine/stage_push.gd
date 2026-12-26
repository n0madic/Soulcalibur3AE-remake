class_name StagePush
extends RefCounted
## The stage push of the world step (docs/06-combat-logic.md 8.0.2; A10 addresses) on the MotionVM memory model: the fighters'
## probe points against the stage's collision table (formats/stage-geometry.md 6), as the game reads it through DAT_00426a10
## (FUN_001bbb48: header, column rows, cells, polygons).  FUN_001bfaa0 runs FUN_001c0128 per fighter after the body push: the
## body extents (FUN_001bc238), the probe pairs and probes against the walls (FUN_001c0b30: the segment from last frame's point
## to this frame's through the grid columns, FUN_001bb780 / FUN_001bb4c8; the slide or push-out moves the whole matrix array,
## FUN_001bf868), the points kept for the next frame with their ring-out flags (FUN_001beae0), the floor under the root
## (FUN_001bf060), the wall slam turn (FUN_001bf8b8 / FUN_001bf988), the ground heights +0x4374 / +0x4378 (FUN_001bed58 ->
## sc3_stage_ground_query) and the ring-out nudge.  Sounds, wall-hit effects, breakable walls and water splashes go to
## `on_effect` (kind, fighter, args).  point_on_ground is the point query FUN_00283540 (probes 0x21 / 0x23 and the scripts' query 0x7d2).

const GRID := 0x426a10                    # [header, rows, cells, polygons] (+0x10 / +0x14 cleared by the ground query)
const LOADED_TABLE := 0x425b59            # FUN_001be820: the table is loaded (floor queries, pushes)
const LOADED_FLOOR := 0x425b5a
const LOADED_PUSH := 0x425b5b
const FLOOR_ORIGIN := 0x426a58            # the floor under the origin - 1
const FRAME := 0x399590                   # the frame counter
const PREV := 0x425df0                    # last frame's probe points: + (side * SIDE_POINTS + id) * 0x10 (FUN_001bbe68 struct)
const SIDE_POINTS := 0x31
static var TENTH := EeMem.f(0.099999994)        # the image's float32 words (0x3dcccccc ...), not GDScript's doubles
static var CLEAR := EeMem.f(0.00099999993)      # how far before a wall's plane a point is put
static var EDGE_NUDGE := EeMem.f(0.024999999)
static var TINY := EeMem.f(1e-6)
const WALL := 0x426410                    # + side * 0x10: the wall's normal (+ plane d), FUN_001bc818
const WALL_PLANE := 0x426430              # + side * 0x10: the same plane through the root
const SLAM_NORMAL := 0x426450             # + side * 0x10: the wall normal of the last slam (FUN_001bf8b8)
const GROUND_POINT := 0x426470            # + side * 0x10: the root over the last floor that is not ring-out
const FORWARD := 0x4264b0                 # + side * 0x10: the body's forward (FUN_001bc8e8), turned by FUN_001beae0
const PUSH_FRAMES := 0x426510             # + side * 4: frames the push ran (the first only records the points)
const CONTACTS := 0x426518                # + (side * SIDE_POINTS + i) * 4: probe i touched a wall
const OUTSIDE := 0x4266a0                 # + (side * SIDE_POINTS + id) * 4: the point stands over ring-out on three sides
const IDS := 0x426828                     # probe ids (FUN_001be708), their count at IDS_COUNT
const IDS_COUNT := 0x4268ec
const PAIRS := 0x4268f0                   # + (side * 8 + k) * 8: probe pairs (FUN_001bc1e0), counts at PAIR_COUNTS + side * 4
const PAIR_COUNTS := 0x426970
const WALL_ANGLE := 0x426978              # + side * 4: the move's bearing against the wall normal, degrees - 180
const WALL_TURN := 0x426988               # + side * 4: the wall normal's bearing off the facing, degrees (FUN_001bc9b8)
const SLAM_KIND := 0x426990               # + side * 4: 2 / 3 = slammed with the back / the chest to the wall (FUN_001bf988)
const SLAM_POLY := 0x426998
const ROOT_FLOOR := 0x4269a0              # + side * 4: the floor under the root probe (FUN_001bf060)
const WALL_POLY := 0x4269a8               # + side * 4: the wall polygon (index), MotionQuery.wall_word
const SLAM_FRAME := 0x4269d0
const TURN_FRAME := 0x4269d8
const SLAM_COUNT := 0x4269e0              # + side * 4: the slam's push-off counter
const WALL_SURF := 0x4269f0               # + side * 4: the wall's surface class
const BREAK_FRAME := 0x4269f8
const SLIDE_KNEE := 0x426a00              # 0.1: the slide's angle breakpoint (FUN_001bbe68)
const EXTENT_COUNTS := [0x426a28, 0x426a30, 0x426a38, 0x426a40]   # + side * 4, ids 45 .. 48
const SPLASHED := 0x426a48                # + side * 4 (s32): the water splash ran (FUN_001bab58), `splash_word`
const ANGLE_FRAME := 0x425bd0             # + side * 4
const LAST_FACING := 0x425b88             # + side * 4 (FUN_001bc238)
const EDGE_NEAR := 1e-5                   # relative: products this near are compared as the FPU rounds them (_beside)
const PLANE_NEAR := 2e-6                  # the same of a sum's terms (_segment_hit, _inside)
const EXTENT_HOLD := 0x28                 # frames an end holds without growth
const EXTENT_PROBES := 0x425b60           # the probes FUN_001bc238 measures the body with (-1 ends)
const PROBE_TABLE := 0x424a90             # ids 0x20 .. 0x2c: {offset vec4, slot, scale index} 0x20 bytes
const EXTENTS := 0x424cb0                 # ids 0x2d .. 0x30: 3 vec4 each (side 0, side 1, the default); id 0x31 reads TIPS
const SURFACES := 0x425d20                # s32 [side]: the surface class under each fighter's root
const TIPS := 0x424d70                    # {hand, fighter id}: 2 x 0x31 vec4, the weapon tip in its slot's frame (FUN_00281c98)
const PAIR_SCALES := 0x4c2f08             # the push of pair k is scaled by these
const MUSIC_LEVELS := 0x425be0            # FUN_001bcbf0's struct (the ring-edge levels, `stage-geometry.md` 6)
const GLOBALS_AT := 0x425b40               # the push's and the music manager's globals (`map_globals`)
const GLOBALS_END := 0x426a60
const FEET := 0x10c                       # probe id: the middle of slots 21 and 17
const OUT := 0xc                          # surface class of ring-out ground
const EDGE := 0xd
const WATER := 4
const BOUNCE_SKIP := 0xf                  # FUN_001bfda8's cast skips surface class 15
const BOUNCE_NONE := 0xe                  # ... and a hit on class 14 (or ring-out) does not bounce
const NONE := -40.0
const RING_KEEP := 15                     # a polygon's ring-edge level that keeps the fighter's last one (FUN_001bcbf0)
const BREAK_NONE := 0                     # a polygon's word +0x2e: no breakable group (FUN_001c2ad0 / FUN_00170e38)
const CODE_CLASS := 0x1f                 # a breakable group's code (break_code_at): the surface class of its sound (FUN_00170b48)
const BREAK_ANY := 0xffff                 # ... the group of its surface class alone
const SIN60 := 0.8660254                  # FUN_001c2980's probe offsets
## FUN_001beae0's turn between its three points: the rows of a third of a turn about y as the engine makes them (its angles' rows
## FUN_00101638, their quaternion FUN_001004a0, that one's rows FUN_00101dd0).
const TURN_THIRD := Basis(Vector3(-0.4999996424, 0.0, -0.8660255075), Vector3(0.0, 1.0, 0.0), Vector3(0.8660255075, 0.0, -0.4999996424))
const SPLASH_EFFECT := "splash"           # FUN_002ed958
## Static data the viewer writes (the game's image; the capture holds the same at these addresses).
const PROBE_OFFSETS := [[0.0, 0.0, 0.24, 5, 0], [0.074999996, -0.25, 0.0, 17, 1], [0.074999996, 0.06999999, 0.0, 17, 1],
	[0.074999996, -0.25, 0.0, 21, 1], [0.074999996, 0.06999999, 0.0, 21, 1], [0.0, 0.099999994, 0.0, 2, 0],
	[0.0, -0.099999994, 0.0, 2, 0], [0.099999994, 0.0, -0.099999994, 17, 1], [0.099999994, 0.0, 0.099999994, 17, 1],
	[0.099999994, 0.0, 0.099999994, 21, 1], [0.099999994, 0.0, -0.099999994, 21, 1], [0.11799999, 0.0, 0.038, 5, 0],
	[0.0, 0.0, 0.22999999, 5, 0]]
## The non-zero entries of TIPS: [hand, fighter id (+0x2324), x, y, z] (x the weapon's reach: 0.96 for fighter 1).
const TIPS_SET := [[0, 1, 0.96, 0., 0.08], [0, 2, 1., 0., 0.], [0, 3, 0.53999996, 0., 0.], [0, 4, 0.45, 0., 0.],
	[0, 5, 0.54999995, 0., 0.], [0, 6, 0.67999995, 0., 0.], [0, 11, 0.67999995, 0., 0.], [0, 12, 1., 0., 0.],
	[0, 13, 0.85999995, 0., 0.], [0, 15, 0.95, 0., 0.06999999], [0, 17, 1.54, 0., 0.04], [0, 18, 0.78, 0., 0.],
	[0, 20, 1.01, 0., 0.], [0, 21, 1.06, 0., 0.], [0, 22, 0.5, -0.08, 0.], [0, 23, 0.67999995, 0., 0.],
	[0, 26, 0.88, 0., 0.06], [0, 27, 1.0999999, 0., 0.], [0, 28, 0.099999994, 0., 0.], [0, 29, 0.54999995, 0., 0.],
	[0, 30, 0.67999995, 0., 0.], [0, 31, 0.88, 0., 0.06], [0, 32, 0.91999996, 0., 0.], [0, 33, 0.9, 0., 0.],
	[0, 34, 0.9, 0., 0.], [0, 35, 0.9, 0., 0.], [0, 36, 0.9, 0., 0.], [0, 37, 0.9, 0., 0.], [0, 38, 0.9, 0., 0.],
	[0, 39, 0.9, 0., 0.], [1, 0, 0.97999996, 0., 0.06999999], [1, 3, 0.54999995, 0., 0.], [1, 4, 0.45, 0., 0.],
	[1, 5, 0.54999995, 0., 0.], [1, 6, 0.11, 0., 0.], [1, 11, 0.099999994, 0., 0.], [1, 20, 0.7, 0., 0.03],
	[1, 22, 0.5, -0.08, 0.], [1, 23, 0.11, 0., 0.], [1, 30, 0.11, 0., 0.]]
const EXTENT_DEFAULTS := [Vector3(0, 0, -0.024999999), Vector3(0.099999994, 0, 0), Vector3(-0.099999994, 0, 0), Vector3(0, 0, 0.049999997)]
const EXTENT_LIST := [34, 36, 33, 35, 39, 40, 41, 42]
## FUN_001bbf20's per-side words (+ side * 4): WALL_ANGLE, 0x426980, WALL_TURN, SLAM_KIND, SLAM_POLY, SLAM_COUNT, 0x4269e8,
## TURN_FRAME, BREAK_FRAME and SPLASHED; and the blocks it clears for both sides whatever the slot ([address, bytes]).
const RESET_WORDS := [WALL_ANGLE, 0x426980, WALL_TURN, SLAM_KIND, SLAM_POLY, SLAM_COUNT, 0x4269e8, TURN_FRAME, BREAK_FRAME, SPLASHED]
const RESET_SHARED := [[0x4264d0, 0x40], [0x4269b0, 0x20]]
const PROBE_IDS := [32, 3, 38, 37, 20, 16, 35, 36, 33, 34, 45, 48, 47, 46, 1]     # FUN_001be708
const PROBE_PAIRS := [[0x20, FEET], [0x15, 0x11], [3, 0xf]]
const PAIR_SCALE := [0.125, 0.049999997, 1.0]
const SLIDE := [0.099999994, 0.29999998]

var vm: MotionVM
var m: EeMem
var on_effect := Callable()               # (kind: String, fighter, args: Array)
var on_replay := Callable()               # (record): the walls' records of the K.O. replay's stream (KoReplay.event)
## The collision table as the queries read it (`_table`): its layout from GRID for EeMem.version `_t_ver` and header `_t_h`
## (column rows, cells and polygons; lowest address and end), and the bytes of one query, `_td` with its first byte at `_tb`.
var _t_ver := -1
var _t_h := 0
var _t_rows := 0
var _t_cells := 0
var _t_polys := 0
var _t_lo := 0
var _t_end := 0                           # 0: no table
var _td := PackedByteArray()
var _tb := 0
var _copy := PackedByteArray()            # the table read word by word, when no one region holds it (at `_t_lo`)
const GRID_AT := GRID + MotionVM.SHIFT    # g(GRID)
const EE_BYTES := 0x2000000               # a table spanning more is no table


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m


static func g(a10: int) -> int:
	return MotionVM.g(a10)


## FUN_001be820: the table at `base` (its grid pointers, FUN_001bbb48), the loaded flags, the floor under the origin; with
## the static data and the probe lists of FUN_001be708 / FUN_001bbe68 (`statics`).
func load_table(table: PackedByteArray, base: int) -> void:
	m.add(base, table)
	var ncol := table.decode_s16(0x1c)
	var ncell := table.decode_s16(0x20)
	m.add_under(g(GRID), PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
	m.w32(g(GRID), base)
	m.w32(g(GRID) + 4, base + 0x30)
	m.w32(g(GRID) + 8, base + 0x30 + 0x10 * ncol)
	m.w32(g(GRID) + 0xc, base + ((0x40 * ncell + 0x10 * ncol + 0x3f) >> 4) * 0x10)
	statics(true)
	m.wf(g(FLOOR_ORIGIN), floor_query(0.0, 0.0, 0)[0] - 1.0)


## The static data (the image's: the probe offsets, the extents' defaults, FUN_001bc238's list, the pair scales) and the
## loaded flags; with `lists` also the probe ids and pairs of FUN_001be708 and the slide breakpoints of FUN_001bbe68 (a
## capture holds those).
func statics(lists: bool) -> void:
	map_globals(m)
	var z := PackedByteArray()
	z.resize(g(0x424e00) - g(PROBE_TABLE))
	m.add_under(g(PROBE_TABLE), z)
	z.resize(g(TIPS) + 2 * 0x31 * 0x10 - g(0x424e00))
	m.add_under(g(0x424e00), z)
	z.resize(0x10)
	m.add_under(g(PAIR_SCALES), z)
	for a in [LOADED_TABLE, LOADED_FLOOR, LOADED_PUSH]:
		m.w8(g(a), 1)
	for k in EXTENT_LIST.size():
		m.w32(g(EXTENT_PROBES) + 4 * k, EXTENT_LIST[k])
	m.w32(g(EXTENT_PROBES) + 4 * EXTENT_LIST.size(), -1)
	for k in PROBE_OFFSETS.size():
		var e := g(PROBE_TABLE) + 0x20 * k
		var r: Array = PROBE_OFFSETS[k]
		for c in 3:
			m.wf(e + 4 * c, r[c])
		m.wf(e + 12, 1.0)
		m.w32(e + 0x10, r[3])
		m.w32(e + 0x14, r[4])
	for k in 3:
		m.wf(g(PAIR_SCALES) + 4 * k, PAIR_SCALE[k])
	for e in TIPS_SET:
		for c in 3:
			m.wf(g(TIPS) + (e[0] * 0x31 + e[1]) * 0x10 + 4 * c, e[2 + c])
	if not lists:
		return
	for k in EXTENT_DEFAULTS.size():
		for side in 3:
			var e := g(EXTENTS) + 0x10 * (3 * k + side)
			var v: Vector3 = EXTENT_DEFAULTS[k]
			for c in 3:
				m.wf(e + 4 * c, v[c])
			m.wf(e + 12, 1.0)
	m.w32(g(IDS_COUNT), PROBE_IDS.size())
	for k in PROBE_IDS.size():
		m.w32(g(IDS) + 4 * k, PROBE_IDS[k])
	for side in 2:
		m.w32(g(PAIR_COUNTS) + 4 * side, PROBE_PAIRS.size())
		for k in PROBE_PAIRS.size():
			m.w32(g(PAIRS) + (side * 8 + k) * 8, PROBE_PAIRS[k][0])
			m.w32(g(PAIRS) + (side * 8 + k) * 8 + 4, PROBE_PAIRS[k][1])
	m.wf(g(SLIDE_KNEE), SLIDE[0])
	m.wf(g(SLIDE_KNEE) + 4, SLIDE[1])


func loaded(flag: int) -> bool:
	return m.has(g(flag)) and m.u8(g(flag)) != 0 and m.u8(g(LOADED_TABLE)) != 0


## FUN_001be8a0 (fighter) -> FUN_001bbf20 (0x425df0, slot) [C code]: for a slot below 2 the side's probe state is cleared, its
## last points PREV (0x31 vec4, w included), contacts CONTACTS, ring-out marks OUTSIDE, wall plane WALL and RESET_WORDS; and
## both sides' RESET_SHARED blocks whatever the slot.  The push count PUSH_FRAMES stays, so the next push casts each probe from
## the zeroed point, the origin (FUN_001c0b30 mode 0).  Called by the fighter's put (FUN_001e3670, FighterMotion.put) and by
## the K.O. replay's frame 0 (FUN_001ac340, RoundFlow.ko_replay).  Words outside the mapped memory (no stage) are skipped.
static func reset_side(mem: EeMem, f: int) -> void:
	var s := mem.u8(f + MotionVM.F_SLOT)
	if s < 2:
		_zero(mem, g(PREV) + 0x10 * SIDE_POINTS * s, 0x10 * SIDE_POINTS)
		_zero(mem, g(CONTACTS) + 4 * SIDE_POINTS * s, 4 * SIDE_POINTS)
		_zero(mem, g(OUTSIDE) + 4 * SIDE_POINTS * s, 4 * SIDE_POINTS)
		_zero(mem, g(WALL) + 0x10 * s, 0x10)
		for a in RESET_WORDS:
			_zero(mem, g(a) + 4 * s, 4)
	for b in RESET_SHARED:
		_zero(mem, g(b[0]), b[1])


## FUN_001be8f0 [B03 0x1be8c8]'s part of the push (RoundFlow.stage_setup): FUN_001bc068 (0x425df0) zeroes both sides' last points
## PREV, contacts CONTACTS, ring-out marks OUTSIDE and push counts PUSH_FRAMES; FUN_001bbbb0 (DAT_00426a10) clears the query bits
## 8 .. 11 of every polygon's +0x1c (the breakable groups' marks, `_mark_group`); both splash words.  Words outside the mapped
## memory are skipped.  [C code]
static func stage_setup(mem: EeMem) -> void:
	for s in 2:
		_zero(mem, g(PREV) + 0x10 * SIDE_POINTS * s, 0x10 * SIDE_POINTS)
		_zero(mem, g(CONTACTS) + 4 * SIDE_POINTS * s, 4 * SIDE_POINTS)
		_zero(mem, g(OUTSIDE) + 4 * SIDE_POINTS * s, 4 * SIDE_POINTS)
		_zero(mem, g(PUSH_FRAMES) + 4 * s, 4)
		_zero(mem, splash_word(s), 4)
	if not mem.has(g(GRID), 16):
		return
	var head := mem.u32(g(GRID))
	var polys := mem.u32(g(GRID) + 12)
	if head == 0 or not mem.has(head + 0x1e, 2):
		return
	for k in mem.s16(head + 0x1e):
		var w := polys + 0x40 * k + 0x1c
		if mem.has(w, 4):
			mem.w32(w, mem.u32(w) & 0xfffff0ff)


## The globals of the push and the music manager (0x425b40 .. 0x426a60) where nothing maps them yet (a loaded table's grid and
## flags stay): FootSteps and the stage set-up write them.  The light zones' levels stand at 1, as the stage set-up puts them:
## a bout that starts past it (the viewer's bare one, a capture without these words) has them too (regression: 0, black fighters).
static func map_globals(mem: EeMem) -> void:
	var z := PackedByteArray()
	z.resize(GLOBALS_END - GLOBALS_AT)
	for side in 2:
		z.encode_float(MUSIC_LEVELS - GLOBALS_AT + LightZones.LEVEL + 4 * side, 1.0)
	mem.add_under(g(GLOBALS_AT), z)


static func _zero(mem: EeMem, a: int, n: int) -> void:
	for o in range(0, n, 4):
		if mem.has(a + o, 4):
			mem.w32(a + o, 0)


## The water splash's word of side `side` (FUN_001bab58 tests and sets a s32 per side; FUN_001bbf20 and the stage set-up
## FUN_001be8f0 clear it).
static func splash_word(side: int) -> int:
	return g(SPLASHED) + 4 * side


func _grid(k: int) -> int:
	return m.u32(g(GRID) + 4 * k)


func _ntri() -> int:
	return m.s16(_grid(0) + 0x1e)


func _poly(i: int) -> int:
	return _grid(3) + 0x40 * i if i >= 0 and i < _ntri() else 0


func _surface(p: int) -> int:
	return m.u8(p + 0xc) >> 3


## The collision table for one query: true with its bytes in `_td` (first byte at EE address `_tb`): the region holding all
## of it (header, column rows, cells, polygons), the one the accessors read it from, else `_copy`, the table read word by
## word (the bytes between its parts that no region maps left 0, not reported as misses); false without a table.  The
## queries decode its words straight from `_td`: the region's own array, shared (a write shows at once), fetched again by
## each query since EeMem.add may replace it; `_copy` is read again after `_mark_group`.
func _table() -> bool:
	var h := m.u32(GRID_AT)
	if h != _t_h or m.version != _t_ver:
		_layout(h)
	if _t_end == 0:
		_td = PackedByteArray()
		return false
	var ri := m.region_of(h, 0x30)
	if ri >= 0 and _t_lo >= m.bases[ri] and _t_end <= m.bases[ri] + m.datas[ri].size():
		_td = m.datas[ri]
		_tb = m.bases[ri]
		return true
	if _copy.is_empty():
		_copy.resize(_t_end - _t_lo)
		for k in _copy.size():
			if m.has(_t_lo + k):
				_copy[k] = m.u8(_t_lo + k)
	_td = _copy
	_tb = _t_lo
	return true


## `_table`'s layout of the table at header `h` from GRID's words; none (`_t_end` 0) without a header there.
func _layout(h: int) -> void:
	_t_h = h
	_t_ver = m.version
	_t_end = 0
	_copy = PackedByteArray()
	if not m.has(h, 0x30):
		return
	_t_rows = m.u32(GRID_AT + 4)
	_t_cells = m.u32(GRID_AT + 8)
	_t_polys = m.u32(GRID_AT + 0xc)
	_t_lo = mini(mini(h, _t_rows), mini(_t_cells, _t_polys))
	var end := maxi(maxi(h + 0x30, _t_rows + 0x10 * m.s16(h + 0x1c)),
			maxi(_t_cells + 0x40 * m.s16(h + 0x20), _t_polys + 0x40 * m.s16(h + 0x1e)))
	if end - _t_lo <= EE_BYTES:
		_t_end = end


## FUN_00100c28: atan2(y, x) in turns, rounded as the EE does (a wall square to an axis turns the fighter by 0.24999999).
static func _turns(y: float, x: float) -> float:
	return VuTrig.atan_t(EeMem.f(y), EeMem.f(x))


## The address of fighter f's matrix-array slot s (its current array, +0xb90).
func _slot(f: int, s: int) -> int:
	return f + WorldStep.ARRAYS + m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE + WorldStep.SLOT * s


## A matrix-array slot of fighter f as a Transform3D (engine rows = basis columns).
func xf(f: int, s: int) -> Transform3D:
	return m.xf(_slot(f, s))


## The slot's origin (`xf(f, s).origin`, its row 3).
func origin(f: int, s: int) -> Vector3:
	return m.v3(_slot(f, s) + 0x30)


## The point of probe `id`: FEET the middle of slots 21 and 17, ids under 0x20 a slot, 0x20 .. 0x2c PROBE_TABLE's offset x the
## fighter's scale (pose object +0x3c0 + 4 x index) in the slot's frame, 0x2d .. 0x31 the body extents in the placement's frame.
func point(f: int, id: int) -> Vector3:
	if id == FEET:
		var a := origin(f, 21)
		return _along(a, origin(f, 17), 0.5)
	if id > 0x31:
		id = 0
	if id < 0x20:
		return origin(f, id)
	if id < 0x2d:
		var e := g(PROBE_TABLE) + 0x20 * (id - 0x20)
		return StageAnim.vu_point(xf(f, m.s32(e + 0x10)), StageAnim._chop_scale3(m.v3(e), m.f32(f + 0x1540 + 4 * m.s32(e + 0x14))))
	return StageAnim.vu_point(xf(f, 0), m.v3(g(EXTENTS) + 0x10 * ((id - 0x2d) * 3 + m.s8(f + 0x22c0))))


## FUN_00281c98 (B03 FUN_002816e0), the points 0x103 / 0x104: the tip of the fighter's weapon in hand `k` - TIPS[k][fighter id
## +0x2324, at most 0x30] in the frame of the weapon slot 23 + k (fighter 0xb: 23 + 8 k).
func weapon_tip(f: int, k: int) -> Vector3:
	var tip := tip_of(f, k)
	return StageAnim.vu_point(xf(f, tip[0]), tip[1])


## The weapon slot of that tip and its point in the slot's frame.
func tip_of(f: int, k: int) -> Array:
	var hand := k & 1
	var id := m.s16(f + WeaponTable.F_LAYER_ID)
	return [23 + (hand << 3 if id == 0xb else hand), m.v3(g(TIPS) + (hand * 0x31 + mini(id, 0x30)) * 0x10)]


## The surface class under the root of side `s`'s fighter (SURFACES); without a stage push the game's zeroed word, 0.
static func surface_under(mem: EeMem, s: int) -> int:
	var at := MotionVM.g(SURFACES) + 4 * s
	return maxi(0, mem.s32(at)) if mem.has(at, 4) else 0


## FUN_00283540 (B03 FUN_00282f88): whether the fighter's point `id` (the probe points, FEET, 0x103 / 0x104 the weapon tips) is
## over ground: the surface class under it (any polygon, FUN_001c28d8 mode 2) is not ring-out.  No table loaded, or no polygon, is ground.
func point_on_ground(f: int, id: int) -> bool:
	var p := weapon_tip(f, id - 0x103) if id == 0x103 or id == 0x104 else point(f, id)
	var q := floor_at(p.x, p.z, 2)
	return q[1] == 0 or _surface(q[1]) != OUT


## FUN_001baa38: the grid column of x, -1 outside.
func column(x: float) -> int:
	return _col(_td, _t_h - _tb, x) if _table() else -1


## `column` on the table bytes `d`, the grid header at offset `h`.
static func _col(d: PackedByteArray, h: int, x: float) -> int:
	var x0 := d.decode_float(h + 4)
	if x0 <= x and x <= d.decode_float(h + 0xc):
		return int((x - x0) / d.decode_float(h))
	return -1


## The cell of column record `rec` (cell range at +0 / +2) holding z (FUN_001bb0f0's search: lo <= z < hi), -1 when none;
## `cells` is the cell array (GRID's word 2); offsets in the table bytes `d`.
static func _cell(d: PackedByteArray, rec: int, cells: int, z: float) -> int:
	var count := d.decode_u16(rec + 2)
	var base := cells + 0x40 * d.decode_u16(rec)
	var lo := 0
	var hi := count
	var cur := count >> 1
	if z < d.decode_float(base + 0x40 * cur):
		var n := cur >> 1
		hi = cur
		if cur == n:
			return -1
		cur = n
		while z < d.decode_float(base + 0x40 * cur):
			n = (lo + cur) / 2
			hi = cur
			if cur == n:
				return -1
			cur = n
	while d.decode_float(base + 0x40 * cur + 4) <= z:
		var n := (cur + hi) / 2
		if cur == n:
			return -1
		lo = cur
		cur = n
		while z < d.decode_float(base + 0x40 * cur):
			n = (lo + cur) / 2
			hi = cur
			if cur == n:
				return -1
			cur = n
	return base + 0x40 * cur


## The (x, z) in the triangle (x0, z0) .. (x2, z2) (FUN_001bb0f0's edge signs).
static func _holds(x0: float, z0: float, x1: float, z1: float, x2: float, z2: float, x: float, z: float) -> bool:
	var b3 := _beside(x1, z1, x2, z2, x, z)
	return _beside(x0, z0, x1, z1, x, z) == b3 and b3 == _beside(x2, z2, x0, z0, x, z)


## (bz - az) (x - ax) < (bx - ax) (z - az), sub.s and mul.s.  A double decides it but where the products are nearer than their rounding.
static func _beside(ax: float, az: float, bx: float, bz: float, x: float, z: float) -> bool:
	var p := (bz - az) * (x - ax)
	var q := (bx - ax) * (z - az)
	if absf(p - q) > EDGE_NEAR * (absf(p) + absf(q)):
		return p < q
	return StageAnim.chop(StageAnim.fpu_add(bz, -az) * StageAnim.fpu_add(x, -ax)) < StageAnim.chop(StageAnim.fpu_add(bx, -ax) * StageAnim.fpu_add(z, -az))


## sc3_plane_height / FUN_001ba748 / FUN_001bb4c8: how far along a-b (0 .. 1) the plane (normal n, d = w) is crossed; -1 when parallel or
## outside the segment.
static func _plane_t(n: Vector3, w: float, a: Vector3, b: Vector3) -> float:
	var da := StageAnim.fpu_dot(n, a)
	var den := StageAnim.fpu_add(da, -StageAnim.fpu_dot(n, b))
	if absf(den) < TINY:
		return -1.0
	var t := EeMem.f(StageAnim.fpu_add(da, w) / den)
	return t if t >= 0.0 and t <= 1.0 else -1.0


## FUN_00103050's sum (vmulaw, vmsubax, vmaddx) of one coordinate: (a - a t) + b t.
static func _between(a: float, b: float, t: float) -> float:
	return StageAnim.chop_add(StageAnim.chop_add(a, -StageAnim.chop(a * t)), StageAnim.chop(b * t))


static func _along(a: Vector3, b: Vector3, t: float) -> Vector3:
	return Vector3(_between(a.x, b.x, t), _between(a.y, b.y, t), _between(a.z, b.z, t))


## The normal (+0x30; the plane's d follows at +0x3c) of the polygon at offset o of the table bytes `d`.
static func _normal(d: PackedByteArray, o: int) -> Vector3:
	return Vector3(d.decode_float(o + 0x30), d.decode_float(o + 0x34), d.decode_float(o + 0x38))


## The polygon's height at (x, z) (offset o of the table bytes `d`): its plane under a vertical line (+-100 m), or its first
## vertex's y when +0x1c & 0xf.
static func _height(d: PackedByteArray, o: int, x: float, z: float) -> float:
	if d.decode_u32(o + 0x1c) & 0xf != 0:
		return d.decode_float(o + 4)
	var t := _plane_t(_normal(d, o), d.decode_float(o + 0x3c), Vector3(x, 100.0, z), Vector3(x, -100.0, z))
	return _between(100.0, -100.0, t) if t >= 0.0 else NONE


## The polygons of the (x, z) cell's list whose triangle holds (x, z), in the list's order (none outside the grid or the cells):
## the search of FUN_001bb0f0 and sc3_stage_ground_query.  Their EE addresses; `_td` / `_tb` stay the table's for the caller.
func _under(x: float, z: float) -> Array[int]:
	var out: Array[int] = []
	if not _table():
		return out
	var d := _td
	var b := _tb
	var h := _t_h - b
	var col := _col(d, h, x)
	if col < 0 or col >= d.decode_s16(h + 0x1c):
		return out
	var cell := _cell(d, _t_rows - b + 0x10 * col, _t_cells - b, z)
	if cell < 0:
		return out
	var polys := _t_polys - b
	var k := cell + 8
	var i := d.decode_u16(k)
	while i != 0xffff:
		var o := polys + 0x40 * i
		if _holds(d.decode_float(o), d.decode_float(o + 8), d.decode_float(o + 0x10), d.decode_float(o + 0x18),
				d.decode_float(o + 0x20), d.decode_float(o + 0x28), x, z):
			out.append(b + o)
		k += 2
		i = d.decode_u16(k)
	return out


## FUN_001bb0f0: the floor polygon under (x, z) of the column's first cell range: mode 0 skips ring-out (12) and water (4),
## 1 skips ring-out, 2 takes ring-out but still skips water (B03 FUN_001bb0c8); kind-3 polygons (word +0xc & 7) answer only modes 3 .. 5 (height 0).  [height, polygon].
func floor_query(x: float, z: float, mode: int) -> Array:
	var at := Vector2(x, z)                # float32
	x = at.x
	z = at.y
	for p in _under(x, z):
		var o := p - _tb
		var w := _td.decode_u32(o + 0xc)
		if w & 7 != 3:
			var h := _height(_td, o, x, z)
			var s := _td[o + 0xc] >> 3
			if mode == 2 or s != OUT:
				if mode == 1 or s != WATER:
					return [h, p]
			continue
		if mode < 3 or mode > 5:
			continue
		if mode == 3 and (w >> 12) & 0xf != 0xf:
			return [0.0, p]
		if mode != 5 and _td[o + 0xf] & 0xf != 0xf:
			return [0.0, p]
		if w >> 28 != 0xf:
			return [0.0, p]
	return [NONE, 0]


## FUN_001c28d8: the floor height under (x, z) (FUN_001bea68 without a table: 0 inside +-15 m, else -40).
func floor_at(x: float, z: float, mode := 0) -> Array:
	if not loaded(LOADED_FLOOR):
		return [0.0 if absf(x) <= 15.0 and absf(z) <= 15.0 else NONE, 0]
	return floor_query(x, z, mode)


## floor_at's height alone in mode 0, as FUN_001b6858 asks it (MotionVM.floor_height).
func height_at(x: float, z: float) -> float:
	return floor_at(x, z)[0]


## FUN_001c2980 (B03 FUN_001c2958): the highest floor_at (`mode`) of the three probe_points r around (x, z); NONE when none of
## them has a floor.
func floor3(x: float, z: float, r: float, mode := 0) -> float:
	var best := -INF                       # the first probe's height, even below NONE (a floor under -40 m)
	for q in probe_points(x, z, r):
		best = maxf(best, floor_at(q.x, q.y, mode)[0])
	return best


## FUN_001c2980's probes in its order: (x + r, z), (x - r / 2, z - r sin 60), (x - r / 2, z + r sin 60), every operand and step
## float32 like the EE (r = 0.1 and sin 60 are the image's float constants, not GDScript's doubles).
static func probe_points(x: float, z: float, r: float) -> Array[Vector2]:
	var fx := EeMem.f(x)
	var fz := EeMem.f(z)
	var fr := EeMem.f(r)
	var x2 := EeMem.f(fx + EeMem.f(fr * -0.5))
	var dz := EeMem.f(fr * EeMem.f(SIN60))
	return [Vector2(EeMem.f(fx + fr), fz), Vector2(x2, EeMem.f(fz - dz)), Vector2(x2, EeMem.f(fz + dz))]


## FUN_001bf720 (B03 FUN_001bf6f8): the floor under (x, z) (mode 0) and its polygon's surface class (byte +0xc >> 3), -1
## without a polygon; without a table FUN_001bea68's height and class 0.  Vector2(height, class).
func ground_at(x: float, z: float) -> Vector2:
	if not loaded(LOADED_FLOOR):
		return Vector2(floor_at(x, z)[0], 0)
	var q := floor_query(x, z, 0)
	return Vector2(q[0], _surface(q[1]) if q[1] != 0 else -1)


## FUN_001c2ad0 (B03 FUN_001c2aa8, mode 0) and the code FUN_00170e38 posts: the breakable group a hit on the floor polygon
## under (x, z) reaches, its surface class when its word +0x2e is BREAK_ANY, else surface + 32 x the word; -1 for BREAK_NONE,
## no polygon or no table.  Without a polygon the game posts class 15 with a stale stack word, a code whose low five bits are 15,
## which no stage's breakable group matches (stage-geometry.md 6), so posting nothing is the same.
func break_code_at(x: float, z: float) -> int:
	if not loaded(LOADED_FLOOR):
		return -1
	var p: int = floor_query(x, z, 0)[1]
	if p == 0 or m.u16(p + 0x2e) == BREAK_NONE:
		return -1
	var b := m.u16(p + 0x2e)
	return _surface(p) if b == BREAK_ANY else _surface(p) + 32 * b


## FUN_001bb4c8: segment a-b against the polygon at offset o of the table bytes `d`: the plane crossing t in 0..1 and inside
## the triangle (edge cross products of one sign).  Returns t or -1.
static func _segment_hit(d: PackedByteArray, o: int, a: Vector3, b: Vector3) -> float:
	var n := _normal(d, o)
	var w := d.decode_float(o + 0x3c)
	# most polygons are missed by more than the rounding: no need for the game's sums
	var ax := n.x * a.x
	var ay := n.y * a.y
	var az := n.z * a.z
	var bx := n.x * b.x
	var by := n.y * b.y
	var bz := n.z * b.z
	var num := ax + ay + az + w
	var span := ax - bx + ay - by + az - bz
	var noise := PLANE_NEAR * (absf(ax) + absf(ay) + absf(az) + absf(bx) + absf(by) + absf(bz) + absf(w))
	if absf(num) > absf(span) + 2.0 * noise or (absf(num) > noise and absf(span) > noise and (num < 0.0) != (span < 0.0)):
		return -1.0
	var t := _plane_t(n, w, a, b)
	if t < 0.0:
		return -1.0
	var v0 := Vector3(d.decode_float(o), d.decode_float(o + 4), d.decode_float(o + 8))
	var v1 := Vector3(d.decode_float(o + 0x10), d.decode_float(o + 0x14), d.decode_float(o + 0x18))
	var v2 := Vector3(d.decode_float(o + 0x20), d.decode_float(o + 0x24), d.decode_float(o + 0x28))
	var in_it := _inside(v0, v1, v2, a.lerp(b, t))
	if in_it == 0:
		in_it = 1 if _inside_cut(v0, v1, v2, _along(a, b, t)) else -1
	return t if in_it > 0 else -1.0


## The point q of the triangle's plane inside it: 1, outside: -1, nearer to an edge's line than the rounding: 0.
static func _inside(v0: Vector3, v1: Vector3, v2: Vector3, q: Vector3) -> int:
	var e := [v1 - v0, v2 - v1, v0 - v2]
	var r := [q - v0, q - v1, q - v2]
	var c := [e[0].cross(r[0]), e[1].cross(r[1]), e[2].cross(r[2])]
	var off := q.length() + v0.length() + v1.length() + v2.length()
	var res := 1
	for k in 3:
		var j := (k + 1) % 3
		var near_k: float = PLANE_NEAR * e[k].length() * off
		var near_j: float = PLANE_NEAR * e[j].length() * off
		var dot: float = c[k].dot(c[j])
		if absf(dot) <= near_k * c[j].length() + near_j * c[k].length() + near_k * near_j:
			res = mini(res, 0)
		elif dot < 0.0:
			return -1
	return res


## The same as FUN_001bb4c8 sums it (vsub, vopmula / vopmsub, the FPU's accumulator).
static func _inside_cut(v0: Vector3, v1: Vector3, v2: Vector3, q: Vector3) -> bool:
	var c0 := StageAnim._chop_cross(StageAnim._chop_sub3(v1, v0), StageAnim._chop_sub3(q, v0))
	var c1 := StageAnim._chop_cross(StageAnim._chop_sub3(v2, v1), StageAnim._chop_sub3(q, v1))
	if StageAnim.fpu_dot(c0, c1) < 0.0:
		return false
	var c2 := StageAnim._chop_cross(StageAnim._chop_sub3(v0, v2), StageAnim._chop_sub3(q, v2))
	return StageAnim.fpu_dot(c1, c2) >= 0.0 and StageAnim.fpu_dot(c2, c0) >= 0.0


## FUN_001bb780: segment a-b through grid column `col` (its second cell range; with `both` the first range too, before it):
## the cells between a.z and b.z in the move's direction, the nearest polygon not of the surface classes skip1 / skip2.
## Returns [polygon index or -1, the hit point, t].
func cast(col: int, a: Vector3, b: Vector3, both: bool, skip1: int, skip2: int) -> Array:
	if not _table():
		return [-1, Vector3.ZERO, 1.0]
	var d := _td
	var tb := _tb
	if col < 0 or col >= d.decode_s16(_t_h - tb + 0x1c):
		return [-1, Vector3.ZERO, 1.0]
	var zmin := minf(a.z, b.z)
	var zmax := maxf(a.z, b.z)
	var dir := 1 if a.z < b.z else -1
	var rec := _t_rows - tb + 0x10 * col
	var cells := _t_cells - tb
	var polys := _t_polys - tb
	var best := 1.0
	var hit := -1
	for r in (2 if both else 1):
		var at := rec if both and r == 0 else rec + 4          # the first cell range, then the second
		var base := cells + 0x40 * d.decode_u16(at)
		var count := d.decode_u16(at + 2)
		var first := _cell_index(d, base, count, zmin)
		var last := _cell_index(d, base, count, zmax)
		if dir == -1:
			var t := first
			first = last
			last = t
		var c := first
		while c * dir <= last * dir:
			var k := base + 0x40 * c + 8
			var i := d.decode_u16(k)
			while i != 0xffff:
				var o := polys + 0x40 * i
				var s := d[o + 0xc] >> 3
				if s != skip1 and s != skip2:
					var t := _segment_hit(d, o, a, b)
					if t >= 0.0 and t < best:
						best = t
						hit = i
				k += 2
				i = d.decode_u16(k)
			if hit >= 0:
				return [hit, _along(a, b, best), best]
			c += dir
	return [-1, Vector3.ZERO, 1.0]


## FUN_001bfda8 (B03 FUN_001bfd80; the sprite particles' floor bounce, FighterSprites): the step old -> new cast through the
## columns from old's to new's (both cell ranges, surface 15 skipped).  [-1] without the push table (LOADED_PUSH), [0] for no
## hit or a hit on a ring-out (12) or class-14 polygon, else [1, the hit point, the step new - old reflected about the
## polygon's normal (+0x30, FUN_001ba690)].  [C code]
func bounce(old: Vector3, new: Vector3) -> Array:
	if not loaded(LOADED_PUSH):
		return [-1]
	var ca := column(old.x)
	var cb := column(new.x)
	var hit := [-1, Vector3.ZERO, 1.0]
	var r := ca
	var dir := -1 if cb < ca else 1
	while r * dir <= cb * dir:
		hit = cast(r, old, new, true, BOUNCE_SKIP, BOUNCE_SKIP)
		if hit[0] >= 0:
			break
		r += dir
	var pi: int = hit[0]
	if pi < 0:
		return [0]
	var s := _surface(_grid(3) + 0x40 * pi) if pi < _ntri() else 0
	if s == OUT or s == BOUNCE_NONE:
		return [0]
	var n := m.v3(_grid(3) + 0x40 * pi + 0x30)
	return [1, hit[1] as Vector3, _reflected(StageAnim._chop_sub3(new, old), n)]


## FUN_001ba690: v reflected about the normal n: n (2 (n . -v)) - -v.
static func _reflected(v: Vector3, n: Vector3) -> Vector3:
	var back := StageAnim._chop_scale3(v, -1.0)
	var k := StageAnim.fpu_dot(n, back)
	return StageAnim._chop_sub3(StageAnim._chop_scale3(n, StageAnim.fpu_add(k, k)), back)


## FUN_001bb780's clamping search: the cell index of z among `count` cells at offset `base` of the table bytes `d` (no miss:
## the nearest end).
static func _cell_index(d: PackedByteArray, base: int, count: int, z: float) -> int:
	var lo := 0
	var hi := count
	var cur := count >> 1
	var res := cur
	if z < d.decode_float(base + 0x40 * cur):
		res = cur >> 1
		hi = cur
		if cur == res:
			return res
		cur = res
		while z < d.decode_float(base + 0x40 * cur):
			res = (lo + cur) / 2
			hi = cur
			if cur == res:
				return res
			cur = res
	res = cur
	while d.decode_float(base + 0x40 * cur + 4) < z:
		res = (cur + hi) / 2
		if cur == res:
			return res
		lo = cur
		cur = res
		while z < d.decode_float(base + 0x40 * cur):
			res = (lo + cur) / 2
			hi = cur
			if cur == res:
				return res
			cur = res
		res = cur
	return res


## FUN_001bf868: move fighter f's 32 slots by (d.x, d.z).
func shift(f: int, d: Vector3) -> void:
	WorldStep.shift_array(m, _slot(f, 0), d.x, d.z)


## The ends of the body's extents, ids 45 (back, min z), 46 (max x), 47 (min x), 48 (front, max z): the word of each and its sign.
const EXTENT_ENDS := [[EXTENTS + 8, -1], [EXTENTS + 0x30, 1], [EXTENTS + 0x60, -1], [EXTENTS + 0x98, 1]]


## FUN_001bc238: the body's extents in the placement's frame over EXTENT_PROBES (and 0).  A turn over 0.11 since last frame sets
## them; otherwise they only grow, and relax toward +-0.1 by 1/60 a frame once 40 frames passed without growth.
func extents(f: int) -> bool:
	var side := m.s8(f + 0x22c0)
	var face := m.f32(f + 0x43d4)
	var turned := absf(StageAnim.fpu_add(m.f32(g(LAST_FACING) + 4 * side), -face)) > EeMem.f(0.11)
	m.wf(g(LAST_FACING) + 4 * side, face)
	var ends := reach(f)
	for i in 4:
		var a := g(EXTENT_ENDS[i][0]) + 0x10 * side
		if turned:
			m.wf(a, ends[i])
		else:
			move_end(i, side, ends[i], (ends[i] - m.f32(a)) * EXTENT_ENDS[i][1] > 0.0)
	return turned


## The four ends of fighter `f`'s pose, in the order of EXTENT_ENDS.
func reach(f: int) -> Vector4:
	var inv := StageAnim.vu_inverse(xf(f, 0))
	var lo := Vector2.ZERO
	var hi := Vector2.ZERO
	var k := g(EXTENT_PROBES)
	while m.s32(k) != -1:
		var p := StageAnim.vu_point(inv, point(f, m.s32(k)))
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
		k += 4
	return Vector4(lo.y, hi.x, lo.x, hi.y)


## A frame of end `i` of `side` without a turn: grown to `v`, or its count goes on.
func move_end(i: int, side: int, v: float, grown: bool) -> void:
	var a := g(EXTENT_ENDS[i][0]) + 0x10 * side
	var c := g(EXTENT_COUNTS[i]) + 4 * side
	if grown:
		m.wf(a, v)
		m.w32(c, 0)
		return
	var n := m.s32(c)
	m.w32(c, n + 1)
	if n > EXTENT_HOLD:
		var cur := m.f32(a)
		m.wf(a, StageAnim.fpu_add(cur, EeMem.f(StageAnim.fpu_add(TENTH * EXTENT_ENDS[i][1], -cur) / 60.0)))


## FUN_001bfaa0: the stage push of both fighters after the body push (`pushed`: the bodies touched, the wall's push then
## moves the other too).  Returns the contacts [P1, P2] (flag 0x26 / value 0x11 of the world step).
func push_both(f1: int, f2: int, pushed: bool) -> Array:
	var a := f1
	var b := f2
	if m.u8(a + 0x238c) == 0 and m.u8(b + 0x238c) == 0 and pushed:
		if m.u8(b + 0x2373) != 0 and _any_outside(1):
			var r2 := fighter(b, pushed)
			return [fighter(a, false), r2]
		if m.u8(a + 0x2373) != 0 and _any_outside(0):
			var r1 := fighter(a, pushed)
			return [fighter(b, false), r1]
	var c1 := fighter(a, pushed)
	return [c1, fighter(b, pushed)]


func _any_outside(side: int) -> bool:
	for k in SIDE_POINTS:
		if m.s32(g(OUTSIDE) + 4 * (side * SIDE_POINTS + k)) != 0:
			return true
	return false


## FUN_001c0128: one fighter's stage push; returns its first wall contact.
func fighter(f: int, pushed: bool) -> int:
	var contact := 0
	var side := m.s8(f + 0x22c0)
	var o := m.u32(f + MotionVM.F_OPP)
	var thrown := m.u8(f + 0x238c) != 0 or m.u8(o + 0x238c) != 0
	if side & ~1 != 0:
		return 0
	m.w32(g(BREAK_FRAME) + 4 * side, 0)
	if not loaded(LOADED_PUSH):
		return 0
	extents(f)
	var count := m.s32(g(IDS_COUNT))
	var ids := g(IDS)
	if m.u8(f + 0x23a1) == 0 and m.u8(o + 0x23a1) == 0:
		if not thrown and m.u8(o + 0x23a2) != 0:
			pushed = false
	elif m.u8(o + 0x23a2) == 0:
		if (m.u8(o + 0x2390) != 0 or m.u8(o + 0x2374) != 0) and m.u8(o + 0x23a1) != 0:
			pushed = false
	else:
		pushed = false
	if m.u16(f + MotionVM.F_VALUES) == 0xc:
		for i in 4:
			m.copy(g(EXTENTS) + 0x30 * i + 0x10 * side, g(EXTENTS) + 0x30 * i + 0x20, 0x10)
			m.w32(g(EXTENT_COUNTS[i]) + 4 * side, 0)
	var runs := m.s32(g(PUSH_FRAMES) + 4 * side)
	m.w32(g(PUSH_FRAMES) + 4 * side, runs + 1)
	if runs >= 1:
		var v2 := m.u16(f + MotionVM.F_VALUES + 4)
		if m.s16(f + 0x25fa) != 0 and m.s16(f + 0x2598) == 0:
			probe(f, 1, 1, pushed)
		elif v2 > 2 or _within(m.u16(f + MotionVM.F_VALUES), 1, 4):
			probe(f, 1, 1, pushed)
		for i in count:
			var id := m.s32(ids + 4 * i)
			if id == 1 and (m.u8(f + 0x2373) != 0 or m.u8(f + 0x2390) != 0 or m.u8(f + 0x2374) != 0):
				probe(f, 0, 1, pushed)
			var c := m.u8(f + 0x2397)
			if c != 0 and id >= 0x21 and id <= 0x24:
				continue
			if id >= 0x2d:
				if m.u8(f + 0x2373) != 0 or m.u8(f + 0x23af) != 0 or m.u8(f + 0x2374) != 0 or m.u8(f + 0x2390) != 0:
					continue
				var v := m.s16(f + MotionVM.F_VALUES + 2 * 0xa)
				if not pushed and ((id == 0x30 and v == 8) or (id == 0x2e and v == 5) or (id == 0x2f and v == 4)):
					continue
			var r := probe(f, i, 0, pushed)
			if contact == 0:
				contact = r
	var prev := g(PREV) + 0x10 * side * SIDE_POINTS
	var outside := g(OUTSIDE) + 4 * side * SIDE_POINTS
	var fwd := g(FORWARD) + 0x10 * side
	for i in count:
		var id := m.s32(ids + 4 * i)
		var p := point(f, id)
		var at := prev + 0x10 * id
		m.put_v3(at, p)
		m.wf(at + 12, 1.0)
		m.w32(outside + 4 * id, int(_outside(p, fwd)))
	m.wf(g(ROOT_FLOOR) + 4 * side, root_floor(f, 1))
	var slam := _within(m.u16(f + 0x2586), 0x11, 2)
	if slam:
		slam_turn(f)
	var sc := g(SLAM_COUNT) + 4 * side
	var n := m.s32(sc)
	if n == 0:
		if slam:
			m.w32(sc, 1)
	elif n < 1:
		if -n > 0x1f:
			m.w32(sc, 0)
	elif not slam:
		m.w32(sc, -1)
	n = m.s32(sc)
	if n != 0:
		var k := 0.0
		if n < 1:
			m.w32(sc, n - 1)
			k = StageAnim.fpu_add(n * 0.03125, 1.0)
		else:
			m.w32(sc, n + 1)
			k = n * 0.125
		var kk := 0.0 if m.u8(f + 0x2382) != 0 else (clampf(k, 0.0, 0.79999995) if k >= 0.0 else 0.0)
		var poly := _poly(m.s32(g(SLAM_POLY) + 4 * side))
		if poly != 0:
			var kind := m.s32(g(SLAM_KIND) + 4 * side)
			if kind != 2 and kind != 3:
				return contact
			var q := point(f, 0x26 if kind == 2 else 0x25)
			var nn := m.v3(poly + 0x30)
			var d := StageAnim._chop_scale3(nn, StageAnim.chop(-StageAnim.fpu_dot(StageAnim._chop_sub3(q, m.v3(poly)), nn) * EeMem.f(kk)))
			shift(f, d)
			if pushed:
				shift(o, d)
	var measured := ground(f)
	if not thrown:
		var b1 := m.u8(f + 0x23ab) != 0 and m.u8(f + 0x23a2) != 0 and m.u8(f + 0x2373) == 0
		var b5 := measured and m.u8(f + 0x2373) != 0
		if m.f32(f + MotionVM.F_POS + 4) < m.f32(g(FLOOR_ORIGIN)) and m.u8(f + 0x2390) == 0:
			b5 = false
		if b1 or b5:
			var w := m.v3(g(WALL) + 0x10 * side)
			shift(f, StageAnim._chop_scale3(w, EDGE_NUDGE if m.s32(g(WALL_SURF) + 4 * side) == EDGE else -EDGE_NUDGE))
	return contact


## FUN_001beae0: the point stands over ring-out ground (class 12) at 0.1 m in three directions 120 degrees apart, starting
## along the stored forward (which the call leaves turned by two thirds of a turn, flat and 0.1 long).
func _outside(p: Vector3, dir_at: int) -> bool:
	var d := m.v3(dir_at)
	d.y = 0.0
	d = StageAnim._chop_scale3(StageAnim._chop_normalized(d), TENTH) if d != Vector3.ZERO else Vector3.ZERO
	var d1 := StageAnim.vu_turn(TURN_THIRD, d)
	var d2 := StageAnim.vu_turn(TURN_THIRD, d1)
	m.put_v3(dir_at, d2)
	return _over_out(StageAnim._chop_add3(d, p)) and _over_out(StageAnim._chop_add3(d1, p)) and _over_out(StageAnim._chop_add3(d2, p))


## The floor polygon under q (FUN_001c28d8 mode 2) is ring-out ground.
func _over_out(q: Vector3) -> bool:
	var h := floor_query(q.x, q.z, 2)
	return h[1] != 0 and _td[h[1] - _tb + 0xc] >> 3 == OUT


## FUN_001bf060: the floor under probe `id` (-40 below -39 or without a polygon); for the root (1) the floor's surface and
## its words +0x2c / +0x2e go to the sound tables (0x425d20 / 0x425d28 / 0x425d30), 0x11 / 0x15 to 0x425d00.
func root_floor(f: int, id: int) -> float:
	if not loaded(LOADED_FLOOR):
		var r := origin(f, id)                                    # FUN_001be9d8: the probe's slot
		return 0.0 if absf(r.x) <= 15.0 and absf(r.z) <= 15.0 else NONE
	var p := point(f, id)
	var q := floor_query(p.x, p.z, 0)
	var h: float = q[0]
	if h <= -39.0:
		return NONE
	if q[1] != 0:
		var side := m.s8(f + 0x22c0)
		var s := (m.u32(q[1] + 0xc) >> 3) & 0xf
		if id == 0x11:
			m.w32(g(0x425d00) + ((side & 1) * 2 + 1) * 4, s)
		elif id == 1:
			m.w32(g(SURFACES) + (side & 1) * 4, s)
			m.w32(g(0x425d28) + side * 4, m.u16(q[1] + 0x2c))
			m.w32(g(0x425d30) + (side & 1) * 4, m.u16(q[1] + 0x2e))
		elif id == 0x15:
			m.w32(g(0x425d00) + (side & 1) * 8, s)
	return h


## FUN_001bf8b8: in the slam states the fighter turns to the slam's wall normal (half a turn more with its chest to it), and
## the anchor +0x4210 tilts about x by the normal's elevation.
func slam_turn(f: int) -> void:
	var side := m.s8(f + 0x22c0)
	var nrm := m.v3(g(SLAM_NORMAL) + 0x10 * side)
	vm.turn(f, StageAnim.fpu_add(_turns(nrm.x, nrm.z), -m.f32(f + 0x43d4)))
	var kind := m.s32(g(SLAM_KIND) + 4 * side)
	if kind == 3:
		vm.turn(f, 0.5)
	_tilt(f, nrm, kind)


## The anchor +0x4210 of a slam against the normal `nrm`: about x by the normal's elevation, back for a slam on the back (2).
func _tilt(f: int, nrm: Vector3, kind: int) -> void:
	var e := _turns(nrm.y, EeMem.f(sqrt(absf(StageAnim.fpu_add(1.0, -StageAnim.chop(nrm.y * nrm.y))))))   # sqrt.s of |x|
	vm.put_matrix(f + 0x4210, Transform3D(VuTrig.pitch_rows(-e if kind == 2 else e), Vector3.ZERO))


## FUN_001bf988: a slam: the fighter turns along the wall's normal (into the arena); 2 = its back to the wall, 3 = its chest (the
## body's forward against the normal: half a turn more, so it faces the wall); the anchor +0x4210 tilts by the normal's elevation, +0x4250 = 1.
func slam(f: int) -> int:
	var side := m.s8(f + 0x22c0)
	var nrm := m.v3(g(WALL) + 0x10 * side)
	var kind := 2
	vm.turn(f, StageAnim.fpu_add(_turns(nrm.x, nrm.z), -m.f32(f + 0x43d4)))
	if StageAnim.fpu_dot(m.v3(g(FORWARD) + 0x10 * side), nrm) < 0.0:
		kind = 3
		vm.turn(f, 0.5)
	_tilt(f, nrm, kind)
	m.w32(f + 0x4250, 1)
	m.w32(g(SLAM_KIND) + 4 * side, kind)
	return kind


## FUN_001bc8e8: the body's forward: probe 0x25 (0.1 m up mune1) from the root, normalised.
func forward(f: int) -> void:
	var side := m.s8(f + 0x22c0)
	var v := StageAnim._chop_sub3(point(f, 0x25), origin(f, 1))
	m.put_v3(g(FORWARD) + 0x10 * side, StageAnim._chop_normalized(v) if v != Vector3.ZERO else v)


## FUN_001c0b30: probe i (mode 0: id IDS[i], last frame's point -> this frame's; mode 1: pair i, from the point nearer the
## origin to the farther) against the walls; the slide / push-out moves the fighter (and with `pushed` the other).  Two
## passes.  Returns the contact flag (also CONTACTS).
func probe(f: int, i: int, mode: int, pushed: bool) -> int:
	var side := m.s8(f + 0x22c0)
	var id := m.s32(g(IDS) + 4 * i)
	var held := m.u8(f + 0x23a2) != 0
	var contact := 0
	var normal_at := 0
	var angle := 0.0
	var passes := 0
	while true:
		var skip1 := 0xf
		var skip2 := 0xf if held else EDGE
		var a := Vector3.ZERO
		var b := Vector3.ZERO
		if mode == 1:
			var pr := g(PAIRS) + (side * 8 + i) * 8
			a = point(f, m.s32(pr))
			b = point(f, m.s32(pr + 4))
			if i == 0:
				skip1 = OUT
			if WorldStep.flat(b.x, b.z) < WorldStep.flat(a.x, a.z):
				var t := a
				a = b
				b = t
		elif mode == 0 or mode == 2:
			if i == 0 and m.u8(f + 0x23a1) != 0 and m.u8(f + 0x23c5) == 0:
				skip1 = OUT
			b = point(f, id)
			a = m.v3(g(PREV) + 0x10 * (side * SIDE_POINTS + id))
			if id == 1 and not held and m.u8(f + 0x23a3) == 0:
				a = Vector3(0.0, a.y, 0.0)
		else:
			break
		a.y = StageAnim.fpu_add(a.y, CLEAR)
		b.y = StageAnim.fpu_add(b.y, CLEAR)
		var hit := [-1, Vector3.ZERO, 1.0]
		var ra := column(a.x)
		var rb := column(b.x)
		if rb < ra:
			var r := ra
			while r >= rb:
				hit = cast(r, a, b, false, skip1, skip2)
				r -= 1
				if hit[0] >= 0:
					break
		else:
			var r := ra
			while r <= rb:
				hit = cast(r, a, b, false, skip1, skip2)
				r += 1
				if hit[0] >= 0:
					break
		if id == 1:
			forward(f)
		var pi: int = hit[0]
		if pi < 0:
			break
		var poly := _poly(pi)
		if m.u32(g(TURN_FRAME) + 4 * side) < m.u32(g(FRAME)):
			_wall_turn(f, m.v3(poly + 0x30))
			m.w32(g(TURN_FRAME) + 4 * side, m.u32(g(FRAME)))
		normal_at = poly + 0x30
		var nrm := m.v3(normal_at)
		var surf := _surface(poly) if poly != 0 else 0
		var cls := OUT if (m.u32(poly + 0x1c) >> 8) & 0xf == 1 else surf
		var out_pt: Vector3 = hit[1]
		if cls == OUT:
			var c5 := m.u8(f + 0x23c5)
			var opt := vm.rule_on(f, 2)                    # battle rule 2
			var ph := vm.gs32(MotionVM.G_PHASE)
			if (opt and m.u8(f + 0x238c) == 0 and m.u8(f + 0x2384) == 0 and ph != 5 and ph != 0x20 and ph != 0x1e) \
					or (mode == 1 and i == 0) or (c5 == 0 and m.u8(f + 0x23a1) != 0) or held or m.u8(f + 0x23a3) != 0:
				break
			if c5 != 0 and m.u8(f + 0x23a1) != 0:
				if c5 == 1:
					WeaponEffects.event(m, f, 0xe)
				m.w8(f + 0x23c5, 2)
		elif cls == EDGE:
			if m.u8(f + 0x23a3) == 0:
				var dh := StageAnim.fpu_add(m.f32(f + 0x4378), -b.y)
				if dh <= 0.29999998 and (dh <= 0.099999994 or m.u8(f + 0x2382) == 0) and not held:
					break
		elif mode == 1:
			var q := StageAnim._chop_add3(out_pt, nrm)
			var fq := floor_at(q.x, q.z, 2)
			if fq[1] != 0 and _surface(fq[1]) == OUT:
				break
		_wall(f, nrm, m.f32(normal_at + 0xc), pi, cls)
		if mode == 0 and cls == OUT:
			var go := _ringout_probe(f, id, b, nrm)
			if go < 0:
				break
		contact = 1
		if mode == 0 and m.u32(g(ANGLE_FRAME) + 4 * side) < m.u32(g(FRAME)):
			var r := StageAnim._chop_sub3(origin(f, 1), m.v3(g(PREV) + 0x10 * (side * SIDE_POINTS + 1)))
			m.w32(g(ANGLE_FRAME) + 4 * side, m.u32(g(FRAME)))
			m.wf(g(WALL_ANGLE) + 4 * side, StageAnim.fpu_add(
					StageAnim.chop(absf(StageAnim.fpu_add(_turns(r.x, r.z), -_turns(nrm.x, nrm.z))) * 360.0), -180.0))
		angle = m.f32(g(WALL_ANGLE) + 4 * side)
		if mode == 0:
			if m.u8(f + 0x2397) != 0 and cls < OUT and i < 6:
				contact = _wall_hit(f, side, id, pi, poly, cls, out_pt, contact)
			if StageAnim.fpu_dot(StageAnim._chop_sub3(b, a), nrm) >= 0.0:
				break
			if m.u32(poly + 0xc) & 7 == 5 and held:
				break
		elif mode == 1:
			if StageAnim.fpu_dot(StageAnim._chop_sub3(b, a), nrm) >= 0.0:
				var t := a
				a = b
				b = t
			if m.u32(poly + 0xc) & 7 == 5 and (held or m.u8(f + 0x23a3) != 0):
				var t := a
				a = b
				b = t
		var d = null
		if absf(nrm.y) < TINY:
			d = _line_plane(nrm, m.f32(normal_at + 0xc), Vector3(a.x, b.y, a.z), b)
		else:
			d = _line_plane(nrm, m.f32(normal_at + 0xc), Vector3(out_pt.x, b.y, out_pt.z), StageAnim._chop_add3(StageAnim._chop_scale3(Vector3(nrm.x, 0.0, nrm.z), 100.0), b))
		if d == null:
			break
		var mv := StageAnim._chop_sub3(d, b)
		var len := EeMem.f(sqrt(StageAnim.fpu_dot(mv, mv)))                 # FUN_001030b0
		if len < TINY:                                                    # no deeper than that: twice next to nothing, no push-out
			len = CLEAR
		mv = StageAnim._chop_scale3(mv, EeMem.f(StageAnim.fpu_add(len, CLEAR) / len))
		if mode == 0:
			if passes == 0:
				var c := Vector3.ZERO
				if nrm.y < TINY:
					var w := StageAnim.fpu_dot(StageAnim._chop_sub3(b, m.v3(poly)), m.v3(poly + 0x30)) if poly != 0 else 0.0
					c = StageAnim._chop_scale3(nrm, StageAnim.fpu_add(-w, CLEAR))
				else:
					var n2 := StageAnim._chop_normalized(Vector3(m.f32(poly + 0x30), 0.0, m.f32(poly + 0x38)))
					c = StageAnim._chop_scale3(n2, StageAnim.fpu_add(-StageAnim.fpu_dot(StageAnim._chop_sub3(b, out_pt), n2), CLEAR))
				if EeMem.f(sqrt(StageAnim.fpu_dot(c, c))) < 0.5:
					var k := 1.0
					if m.u8(f + 0x23b1) == 0:
						k = _slide(clampf(EeMem.f(absf(angle) / 90.0), 0.0, 1.0))
					mv = _along(mv, c, k)
		elif mode == 1:
			mv = StageAnim._chop_scale3(mv, m.f32(g(PAIR_SCALES) + 4 * i))
			if not held and m.u8(f + 0x23a3) == 0:
				var s := StageAnim.fpu_add(StageAnim.chop(nrm.x * mv.x), StageAnim.chop(nrm.z * mv.z))
				mv = Vector3(StageAnim.chop(s * nrm.x), mv.y, StageAnim.chop(s * nrm.z))
		shift(f, mv)
		if pushed:
			shift(m.u32(f + MotionVM.F_OPP), mv)
		passes += 1
		if passes > 1:
			break
	m.w32(g(CONTACTS) + 4 * (side * SIDE_POINTS + i), contact)
	return contact


## The piecewise map of the move's angle against the wall (|angle| / 90) to the share of the push-out in the slide.
func _slide(x: float) -> float:
	var knee := m.f32(g(SLIDE_KNEE))
	if x < knee:
		return StageAnim.chop(x * EeMem.f(TENTH / knee))
	if x < StageAnim.fpu_add(knee, TENTH):
		return StageAnim.fpu_add(x, StageAnim.fpu_add(TENTH, -knee))
	if x < StageAnim.fpu_add(knee, 0.19999999):
		return StageAnim.chop(StageAnim.fpu_add(StageAnim.fpu_add(x, -knee), -0.06666666) * 6.0)
	if x < StageAnim.fpu_add(knee, 0.29999998):
		return StageAnim.fpu_add(x, StageAnim.fpu_add(0.59999996, -knee))
	return StageAnim.chop(EeMem.f(1.0 / StageAnim.fpu_add(0.7, -knee))
			* StageAnim.fpu_add(StageAnim.fpu_add(StageAnim.chop(x * TENTH), 0.59999996), -knee))


## FUN_001ba070: where the line c-e meets the plane (n, d), null when parallel.
static func _line_plane(n: Vector3, d: float, c: Vector3, e: Vector3):
	var dc := StageAnim.fpu_dot(n, c)
	var den := StageAnim.fpu_add(dc, -StageAnim.fpu_dot(n, e))
	if absf(den) < TINY:
		return null
	return _along(c, e, EeMem.f(StageAnim.fpu_add(dc, d) / den))


## FUN_001bc9b8: the wall normal's bearing off the facing in degrees (-180 .. 180).
func _wall_turn(f: int, n: Vector3) -> void:
	var a := StageAnim.chop(StageAnim.fpu_add(_turns(n.x, n.z), -m.f32(f + 0x43d4)) * 360.0)
	if a > 180.0:
		a = StageAnim.fpu_add(a, -360.0)
	elif a < -180.0:
		a = StageAnim.fpu_add(a, 360.0)
	m.wf(g(WALL_TURN) + 4 * m.s8(f + 0x22c0), a)


## FUN_001bc818: the wall touched: its normal (and plane through the root), polygon and surface class.
func _wall(f: int, n: Vector3, d: float, pi: int, surf: int) -> void:
	var side := m.s8(f + 0x22c0)
	for at in [WALL, WALL_PLANE]:
		m.put_v3(g(at) + 0x10 * side, n)
		m.wf(g(at) + 0x10 * side + 12, d)
	m.wf(g(WALL_PLANE) + 0x10 * side + 12, -StageAnim.fpu_dot(n, origin(f, 1)))
	m.w32(g(WALL_POLY) + 4 * side, pi)
	m.w32(g(WALL_SURF) + 4 * side, surf)


## FUN_001c0b30's ring-out case of mode 0 (the wall is class 12): by probe id, whether the push goes on (0) or the probe is
## done (-1).  Feet probes on the ground (flags 0x2390 / 0x2379 / 0x2374) over ring-out ground slide back toward the ring.
func _ringout_probe(f: int, id: int, b: Vector3, nrm: Vector3) -> int:
	var dh := StageAnim.fpu_add(b.y, -m.f32(f + 0x4378))
	var v0 := m.u16(f + MotionVM.F_VALUES)
	match id:
		1, 2, 3:
			return _ringout_feet(f, b, nrm, dh)
		0x10, 0x14:
			if m.u8(f + 0x238b) == 0 or dh <= 0.25:
				return _ringout_feet(f, b, nrm, dh)
			return -1
		0x21, 0x23:
			if m.u8(f + 0x2373) == 0 and not point_on_ground(f, 0x23 if id == 0x21 else 0x21):
				return 0                            # standing: the other foot's toe over ring-out ground
	if v0 != 0xc and dh > 0.25:
		return -1
	return 0


func _ringout_feet(f: int, b: Vector3, nrm: Vector3, dh: float) -> int:
	if m.u8(f + 0x2390) == 0 and m.u8(f + 0x2379) == 0 and m.u8(f + 0x2374) == 0:
		return 0
	var q := floor_query(b.x, b.z, 2)
	if q[1] == 0 or _surface(q[1]) != OUT:
		return 0
	if dh > 0.0:
		var k := StageAnim.fpu_add(0.005, -StageAnim.chop(dh * EeMem.f(0.005))) if dh <= 1.0 else 0.0
		shift(f, StageAnim._chop_scale3(nrm, k))
		return 0
	return -1 if dh < -0.19999999 else 0


## FUN_001c0b30's wall hit (the fighter flies into a wall: flag 0x2397, a solid wall, one of the first six probes, mune1
## 0.5 .. 3 m over its floor and the move within 60 degrees of the normal): the hit effect at most once a second, the wall
## sound, the slam (FUN_001bf988), breakable walls (+0x1c bits 4..7: 2 = breaks, 1 = cracks) for the whole group +0x2e.
func _wall_hit(f: int, side: int, id: int, pi: int, poly: int, cls: int, at: Vector3, contact: int) -> int:
	var h := origin(f, 2).y - m.f32(f + 0x4378)
	if absf(m.f32(g(WALL_ANGLE) + 4 * side)) >= 60.0 or h >= 3.0 or h <= 0.5:
		return contact
	var frame := m.u32(g(FRAME))
	var late := frame - m.u32(g(SLAM_FRAME) + 4 * side) > 0x3c
	if late:
		_effect("wall_hit", f, [0x110a, 0xf064, 0x32, Vector3(m.f32(poly + 0x30), m.f32(poly + 0x34), m.f32(poly + 0x38)),
				origin(f, 1)])                                            # FUN_002806c0: + the wall's normal, the root
	_effect("sound", f, [SoundSE.SOUND_WALL, cls])                       # FUN_0027c338
	if late:
		m.w32(g(SLAM_POLY) + 4 * side, pi)
		m.w32(g(SLAM_FRAME) + 4 * side, frame)
		m.copy(g(SLAM_NORMAL) + 0x10 * side, poly + 0x30, 0x10)
	m.w32(g(SLAM_KIND) + 4 * side, contact)
	var kind := slam(f)
	var w := m.u32(poly + 0x1c)
	var group := m.s16(poly + 0x2e)
	if (w >> 4) & 0xf == 2:
		_effect("wall_break", f, [group, at])                                # FUN_0016f460
		_mark_group(group, 0x200)
		if on_replay.is_valid():                                            # FUN_00284518 (while recording)
			on_replay.call(KoReplay.break_record(group, at))
	elif (w >> 4) & 0xf == 1 and (w >> 8) & 0xf == 0:
		_effect("wall_crack", f, [group])                                    # FUN_0016f3f0
		_mark_group(group, 0x100)
		_effect("sound", f, [SoundSE.SOUND_CRACK, cls])
		if on_replay.is_valid():                                            # FUN_00284460 (while recording)
			on_replay.call(KoReplay.crack_record(group, 1.0, cls))
		m.w32(g(BREAK_FRAME) + 4 * side, frame)
	return kind


func _mark_group(group: int, bits: int) -> void:
	for k in _ntri():
		var p := _grid(3) + 0x40 * k
		if m.s16(p + 0x2e) == group:
			m.w32(p + 0x1c, (m.u32(p + 0x1c) & 0xfffff0ff) | bits)
	_copy = PackedByteArray()                       # `_table` reads it again (when no one region holds the table)


## v in lo .. lo + n - 1 (the code's unsigned `v - lo < n`).
static func _within(v: int, lo: int, n: int) -> bool:
	return v >= lo and v < lo + n


func _effect(kind: String, f: int, args: Array) -> void:
	if on_effect.is_valid():
		on_effect.call(kind, f, args)


## FUN_001bed58: the ground under the fighter: sc3_stage_ground_query at the root, and with flag 0x23a2 three points 0.1 m
## around it (from the root's x axis, 120 degrees apart) of which those over ring-out ground do not count; +0x4374 = the
## highest, +0x4378 too unless all three stand over ring-out (flag 0x32).  Returns whether the three points were measured.
func ground(f: int) -> bool:
	if not loaded(LOADED_TABLE):
		return false
	var q := ground_query(f)
	var root := origin(f, 1)
	_ground_words(f, q[1], root)
	var h3 := [NONE, NONE, NONE]
	var all_out := false
	var measured := false
	if m.u8(f + 0x23a2) != 0:
		measured = true
		var x := xf(f, 1).basis.x
		var d := StageAnim._chop_scale3(StageAnim._chop_normalized(Vector3(x.x, 0.0, x.z)), TENTH)
		var half := Vector3(d.x * -0.5, 0.0, d.z * -0.5)
		var side := StageAnim._chop_scale3(d, EeMem.f(SIN60))
		var pts := [Vector2(StageAnim.fpu_add(root.x, d.x), StageAnim.fpu_add(root.z, d.z)),
				Vector2(StageAnim.fpu_add(StageAnim.fpu_add(root.x, half.x), side.z), StageAnim.fpu_add(StageAnim.fpu_add(root.z, -side.x), half.z)),
				Vector2(StageAnim.fpu_add(StageAnim.fpu_add(root.x, half.x), -side.z), StageAnim.fpu_add(StageAnim.fpu_add(root.z, side.x), half.z))]
		for k in 3:
			var r := floor_query(pts[k].x, pts[k].y, 2)
			if r[1] == 0 or _surface(r[1]) != OUT:
				h3[k] = r[0]
				break
			if k == 2:
				all_out = true
	var h := maxf(maxf(q[0], h3[0]), maxf(h3[1], h3[2]))
	m.wf(f + 0x4374, h)
	if not all_out:
		m.wf(f + 0x4378, h)
	vm.set_flag(f, 0x32, int(all_out), 8)
	return measured


## sc3_stage_ground_query: the floor under the root slot: the ring-edge levels of every polygon under it (FUN_001bcbf0),
## ring-out ground sets flag 0x32 (and 0x33 when the root is below it), water (4) above the root sets flag 0x34 and splashes
## once (FUN_002ed958); the first other polygon is the floor.  Flag 0x33 also below -3 m in phase 3.  [height, polygon].
## The ground polygon `poly`'s surface and words +0x2c / +0x2e into the sound tables (0x425d20 / 0x425d28 / 0x425d30) and,
## but over ring-out, `root` as the side's ground point.
func _ground_words(f: int, poly: int, root: Vector3) -> void:
	if poly == 0:
		return
	var side := m.s8(f + 0x22c0)
	var s := (m.u32(poly + 0xc) >> 3) & 0xf
	m.w32(g(SURFACES) + (side & 1) * 4, s)
	m.w32(g(0x425d28) + side * 4, m.u16(poly + 0x2c))
	m.w32(g(0x425d30) + (side & 1) * 4, m.u16(poly + 0x2e))
	if s != OUT:
		m.put_v3(g(GROUND_POINT) + 0x10 * side, root)


## FUN_001bec48 (the K.O. replay on the restored matrices): with a stage table, the ground under the root's words, as
## FUN_001bed58's start (the game skips a side byte above 1).
func ground_words(f: int) -> void:
	if loaded(LOADED_TABLE) and m.u8(f + 0x22c0) < 2:
		_ground_words(f, ground_query(f)[1], origin(f, 1))


func ground_query(f: int) -> Array:
	var root := origin(f, 1)
	var side := m.s8(f + 0x22c0)
	var col := column(root.x)
	if col < 0 or col >= _td.decode_s16(_t_h - _tb + 0x1c):
		m.w32(g(GRID) + 0x10, 0)
		m.w32(g(GRID) + 0x14, 0)
		return [NONE, 0]
	var out_flag := 0
	var water := 0
	var res := [NONE, 0]
	for p in _under(root.x, root.z):
		_ring_levels(side, p)
		var o := p - _tb
		if _td.decode_u32(o + 0xc) & 7 == 3:
			continue
		var h := _height(_td, o, root.x, root.z)
		var s := _td[o + 0xc] >> 3
		if s == OUT:
			out_flag = 1
			if root.y < h:
				vm.set_flag(f, 0x33, 1, 8)
		elif s != WATER:
			res = [h, p]
			break
		elif root.y < h:
			water = 1
			if m.u8(f + 0x23a4) == 0 and m.u32(splash_word(side)) == 0:
				_effect(SPLASH_EFFECT, f, [])
				m.w32(splash_word(side), 1)
	m.w32(g(GRID) + 0x10, 0)
	m.w32(g(GRID) + 0x14, 0)
	vm.set_flag(f, 0x32, out_flag, 8)
	vm.set_flag(f, 0x34, water, 8)
	if m.u8(f + 0x23a3) == 0 and root.y < -3.0 and vm.gs32(MotionVM.G_PHASE) == 3:
		vm.set_flag(f, 0x33, 1, 8)
	return res


## The ring-edge level FUN_001bcbf0 gives a fighter whose root stands over (x, z) (DAT_00425d98[side], nibble 24..27), as
## ground_query reads the polygons: the first under (x, z), up to and including the floor one (not kind 3, ring-out or water),
## whose level is not RING_KEEP; RING_KEEP (keep the last level) when none, or without a table.
func ring_level_at(x: float, z: float) -> int:
	if not loaded(LOADED_FLOOR):
		return RING_KEEP
	for p in _under(x, z):
		var w := _td.decode_u32(p - _tb + 0xc)
		if w >> 24 & 0xf != RING_KEEP:
			return w >> 24 & 0xf
		var s := _td[p - _tb + 0xc] >> 3
		if w & 7 != 3 and s != OUT and s != WATER:
			break
	return RING_KEEP


## FUN_001bcbf0: the polygon's level nibbles (+0xc bits 24..27 / 28..31 / 12..15 / 16..19, 15 = keep) once a frame per side.
func _ring_levels(side: int, p: int) -> void:
	var w := m.u32(p + 0xc)
	var frame := m.u32(g(FRAME))
	var base := g(MUSIC_LEVELS)
	for e in [[8 + 0x1d0, 8 + 0x1b0, w >> 24 & 0xf], [0x1e0, 0x1c0, w >> 28], [8 + 0x1e0, 8 + 0x1c0, w >> 12 & 0xf],
			[0x1f0, 0x1d0, w >> 16 & 0xf]]:
		var stamp: int = base + e[0] + 4 * side
		if m.u32(stamp) != frame and e[2] != 0xf:
			m.w32(base + e[1] + 4 * side, e[2])
			m.w32(stamp, frame)
