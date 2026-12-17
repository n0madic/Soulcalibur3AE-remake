class_name AiArea
extends RefCounted
## The stage's area polygon (docs/07-fighter-state-and-move-system.md 1.6 and 1.8), the ring-edge half of the computer players'
## senses: the AI's full reset FUN_0022d6d0 builds it with FUN_001fd588(layout x 0x100 + stage id) -> FUN_001fcc28 at 0x527470
## from the executable's table of that key (`TABLES`, B03 0x42e150 .. 0x42ef08), and the AI measures positions against it:
## * `angle(m, pos)` FUN_001fd1b8: the position's angle about the polygon's centre (every table has none: the origin);
## * `edge_of(m, a)` FUN_001fd208: the edge whose angle span holds `a`;
## * `side(m, pos)` FUN_001fd2d0: 0 inside, outside -1 past an edge of flag 0 or 1 past an edge of flag 1;
## * `distance(m, pos, out)` FUN_001fd378: inside, the distance to the edge (to its nearer end where the centre's foot falls
##   off it, the edge's `past` byte), written to `out`, and the area value (3 - distance) / 3 within 3 m, positive at an edge of
##   flag 1 and negative at one of flag 0, else 0; outside -1 (flag 0) or -2 (flag 1) with `out` left as it was.
## Ported on the EeMem at the game's B03 address; the vector work rounds as VU0 and the FPU do (products and sums toward zero:
## StageAnim.chop / chop_add / fpu_add; sqrt.s and div.s to the nearest: the emulator's divide rounding mode).  The angles are
## the engine's atan2 FUN_00100c28 (VuTrig.atan_t).

const AT := 0x527470
const SIZE := 0x618
const POINTS := 0x10                      # point i: vec4 (x, 0, z, 1)
const EDGES := 0x210                      # edge i (from point i - 1 to point i), EDGE_SIZE bytes:
const EDGE_SIZE := 0x20
const E_PREV := 0                         #   s16 i - 1
const E_POINT := 2                        #   s16 i
const E_FLAG := 4                         #   u8 the table's byte i (1: the distance's area value positive)
const E_PAST := 5                         #   u8 1 when the centre's foot on the edge's line falls off the edge
const E_INDEX := 6                        #   s16 i
const E_START := 8                        #   f32 point i - 1's angle (turns 0 .. 1; edge 0: 0)
const E_END := 0xc                        #   f32 point i's angle (1 for an angle 0 past point 0)
const E_DIR := 0x10                       #   vec4 point i - point i - 1, its w the inverse length (+0x1c)
const E_INV := 0x1c
const COUNT := 0x610                      # u16 the points
const KEY := 0x612                        # s16 FUN_001fd588's key
const CENTRE := 0x614                     # the table's centre pointer (0: the origin)
const NEAR := 3.0                         # FUN_001fd378: the area value's reach
const THIRD := 0.3333333134651184         # the word 0x3eaaaaaa
const G_STAGE := RoundFlow.G_STAGE        # DAT_00419c8c [B03 0x41968c]: the stage id
const G_LAYOUT := Bout.G_LAYOUT           # DAT_00419c90 [B03 0x419690]: its layout
const DEFAULT := 0x42e328                 # FUN_001fcc28's table for a key it does not list (stage 0, the stages from 0x1a)
# FUN_001fcc28's switch: key (layout x 0x100 + stage id) -> its table
const KEYS := {1: 0x42e150, 0x101: 0x42e198, 0x201: 0x42e1e0, 2: 0x42e268, 3: 0x42e3c8, 0x103: 0x42e3c8, 4: 0x42e410,
		5: 0x42e468, 6: 0x42e4e8, 7: 0x42e558, 8: 0x42e5d0, 0x108: 0x42e5d0, 9: 0x42e618, 0x109: 0x42e660, 0xa: 0x42e6f8,
		0x10a: 0x42e6f8, 0xb: 0x42e740, 0xc: 0x42e7b0, 0x10c: 0x42e7b0, 0xd: 0x42e838, 0xe: 0x42e8a0, 0x10e: 0x42e8a0,
		0xf: 0x42e950, 0x10: 0x42ee08, 0x110: 0x42ee50, 0x210: 0x42eec0, 0x11: 0x42e9e8, 0x12: 0x42ea60, 0x13: 0x42eaf8,
		0x14: 0x42ef08, 0x15: 0x42eb78, 0x16: 0x42ebd0, 0x17: 0x42ec70, 0x18: 0x42ed10, 0x19: 0x42edc0}
# the tables (B03 address -> [the edges' flag bytes, the points' x / z]): each closes on its first point, its angles rise
const TABLES := {
	0x42e150: ["000000", [7.0, 0.0, 7.0, 7.0, -7.0, 7.0, -7.0, -7.0, 7.0, -7.0, 7.0, 0.0]],
	0x42e198: ["000000", [5.0, 0.0, 5.0, 5.0, -5.0, 5.0, -5.0, -5.0, 5.0, -5.0, 5.0, 0.0]],
	0x42e1e0: ["111111", [5.0, 0.0, 5.0, 5.0, -5.0, 5.0, -5.0, -5.0, 5.0, -5.0, 5.0, 0.0]],
	0x42e268: ["0000000000000", [8.25, 0.0, 7.1446996, 4.125, 4.125, 7.1446996, 0.0, 8.25, -4.125, 7.1446996, -7.1446996, 4.125,
			-8.25, 0.0, -7.1446996, -4.125, -4.125, -7.1446996, -0.0, -8.25, 4.125, -7.1446996, 7.1446996, -4.125, 8.25, 0.0]],
	0x42e328: ["0000000000000000000", [8.559999, 0.0, 8.363, 5.238, 4.8679996, 9.388, 0.866, 10.603999, -0.424, 10.693,
			-2.2329998, 8.934999, -7.824, 5.041, -9.9939995, 2.955, -10.268999, -1.6919999, -7.5369997, -4.829, -5.4269996, -7.126,
			-4.823, -8.438999, -1.6159999, -9.059999, 0.0, -9.5, 1.346, -9.4539995, 4.6019998, -6.5899997, 7.3589997, -5.027, 8.485999,
			-2.9259999, 8.559999, 0.0]],
	0x42e3c8: ["0000000000000010", [9.0, 0.0, 9.0, 3.0, 8.804, 4.2359996, 8.235999, 5.351, 7.351, 6.2359996, 6.2359996, 6.804,
			5.0, 7.0, -5.0, 7.0, -6.2359996, 6.804, -7.351, 6.2359996, -8.235999, 5.351, -8.804, 4.2359996, -9.0, 3.0, -9.0, -7.0, 9.0,
			-7.0, 9.0, 0.0]],
	0x42e410: ["000000", [7.0, 0.0, 7.0, 8.5, -7.0, 8.5, -7.0, -8.5, 7.0, -8.5, 7.0, 0.0]],
	0x42e468: ["00000010", [8.0, 0.0, 8.0, 4.495, 3.4819999, 9.0, -3.4819999, 9.0, -8.0, 4.495, -8.0, -6.85, 8.0, -6.85, 8.0, 0.0]],
	0x42e4e8: ["111100011111", [7.3399997, 0.0, 6.2549996, 6.975, 4.0, 15.702, 1.117, 15.702, 0.168, 15.702, -2.27, 12.054999,
			-7.1429996, 2.0029998, -8.018999, -4.8939996, -8.195999, -7.8659997, 8.195999, -7.8659997, 8.018999, -4.8939996, 7.3399997,
			0.0]],
	0x42e558: ["1100011111", [6.6379995, 0.0, 6.6379995, 6.547, 2.461, 9.9869995, -2.461, 9.9869995, -6.6379995, 6.547,
			-6.6379995, -5.1959996, -3.7979999, -8.2439995, 3.7979999, -8.2439995, 6.6379995, -5.1959996, 6.6379995, 0.0]],
	0x42e5d0: ["00011011000", [7.9779997, 0.0, 8.037999, 3.5319998, 7.7669997, 7.442, -7.141, 7.442, -7.141, 4.2359996, -7.141,
			-4.2419996, -7.141, -7.1499996, 4.0959997, -7.1499996, 6.476, -3.7399998, 7.9779997, -0.838, 7.9779997, 0.0]],
	0x42e618: ["111111", [7.0, 0.0, 7.0, 7.0, -7.0, 7.0, -7.0, -7.0, 7.0, -7.0, 7.0, 0.0]],
	0x42e660: ["000000", [7.0, 0.0, 7.0, 7.0, -7.0, 7.0, -7.0, -7.0, 7.0, -7.0, 7.0, 0.0]],
	0x42e6f8: ["010000100000000", [9.261999, 0.0, 7.2219996, 5.1549997, 6.549, 6.8599997, -0.0, 9.5, -3.665, 8.0, -7.147,
			5.5429997, -9.546, -0.718, -10.188, -3.4789999, -8.613999, -7.6749997, -3.9799998, -9.382999, 0.7, -10.08, 7.417, -8.867999,
			9.735999, -4.52, 9.815, -1.3879999, 9.261999, 0.0]],
	0x42e740: ["000000", [8.7, 0.0, 8.7, 9.0, -8.7, 9.0, -8.7, -9.0, 8.7, -9.0, 8.7, 0.0]],
	0x42e7b0: ["0001001110", [8.0, 0.0, 8.0, 5.0, 3.0, 10.0, -3.0, 10.0, -8.0, 5.0, -8.0, -8.459999, -7.0, -9.957999, 7.0,
			-9.957999, 8.0, -8.459999, 8.0, 0.0]],
	0x42e838: ["0000000000000", [10.714999, 0.0, 12.193, 4.0909996, 9.132999, 5.4119997, 6.127, 6.218, 3.086, 6.7019997, 0.0,
			6.864, -3.086, 6.7019997, -6.127, 6.218, -9.132999, 5.4119997, -12.193, 4.0909996, -8.28, -6.746, 8.28, -6.746, 10.714999,
			0.0]],
	0x42e8a0: ["000000000", [10.823999, 0.0, 7.654, 7.654, 0.0, 10.823999, -7.654, 7.654, -10.823999, 0.0, -7.654, -7.654, 0.0,
			-10.823999, 7.654, -7.654, 10.823999, -0.0]],
	0x42e950: ["00000000000000000", [12.0, 0.0, 11.591, 2.9069998, 8.485, 7.943, 3.106, 10.084, 0.0, 9.726, -3.106, 10.084,
			-8.485, 7.943, -11.591, 2.9069998, -12.0, 0.0, -11.591, -2.9069998, -8.485, -7.943, -3.106, -10.084, 0.0, -9.726, 3.106,
			-10.084, 8.485, -7.943, 11.589999, -2.9069998, 12.0, 0.0]],
	0x42e9e8: ["000000000000000", [6.77, 0.0, 6.851, 0.75899994, 5.4599996, 7.745, 4.3459997, 10.518999, 3.827, 11.179, 1.8909999,
			11.8689995, -1.89, 11.197, -7.259, 3.5029998, -5.4339995, -5.6809998, 1.1939999, -10.566999, 1.7709999, -10.676, 2.9529998,
			-10.186, 5.4399996, -6.9709997, 6.6549997, -1.2909999, 6.77, 0.0]],
	0x42ea60: ["00010011000", [8.0, 0.0, 8.0, 5.0, 3.0, 9.957999, -3.0, 9.957999, -8.0, 5.0, -8.0, -8.650999, -6.935, -9.957999,
			-2.465, -10.5, 3.7319999, -10.5, 8.0, -6.2999997, 8.0, 0.0]],
	0x42eaf8: ["110000000001111", [8.799999, 0.0, 8.95, 5.3999996, 9.099999, 9.349999, 6.319, 10.469, 4.1819997, 10.115,
			1.0669999, 10.851999, -1.5109999, 10.846999, -4.5909996, 11.382, -6.507, 10.66, -9.099999, 9.5, -8.95, 5.3999996, -8.799999,
			0.0, -8.625, -10.275, 8.625, -10.275, 8.799999, 0.0]],
	0x42eb78: ["001000000000", [7.7999997, 0.0, 8.0, 6.7, -8.0, 6.7, -7.7999997, 0.0, -5.858, -4.3519998, -3.8609998, -8.558999,
			-2.0159998, -11.018999, 1.122, -11.912, 2.03, -10.997999, 3.8779998, -8.516, 5.928, -4.4259996, 7.7999997, 0.0]],
	0x42ebd0: ["00000000", [8.66, 0.0, 8.66, 5.0, 0.0, 10.0, -8.66, 5.0, -8.66, -5.0, 0.0, -10.0, 8.66, -5.0, 8.66, 0.0]],
	0x42ec70: ["1100000010000001", [6.0, 0.0, 6.0, 8.099, 5.4519997, 8.573, 2.9989998, 8.261999, 1.5, 8.572, 0.0, 9.408999, -5.5,
			9.268, -6.0, 8.749, -6.0, -8.523, -5.5, -9.04, -3.0, -9.143, 0.99399996, -8.933999, 3.3579998, -9.801, 5.5, -9.832, 6.0,
			-9.349999, 6.0, 0.0]],
	0x42ed10: ["0000010000000000", [7.9669995, 0.0, 8.745, 1.964, 8.747999, 4.7139997, 7.3459997, 7.082, 6.2669997, 7.944,
			-6.2669997, 7.944, -7.3459997, 7.082, -8.747999, 4.7139997, -8.745, 1.964, -7.9669995, 0.0, -6.889, -1.752, -5.023,
			-3.8209999, 0.0, -7.936, 5.023, -3.8209999, 6.889, -1.752, 7.9669995, 0.0]],
	0x42edc0: ["00000000000000000", [8.0, 0.0, 7.391, 3.0609999, 5.6569996, 5.6569996, 3.0609999, 7.391, 0.0, 8.0, -3.0609999,
			7.391, -5.6569996, 5.6569996, -7.391, 3.0609999, -8.0, 0.0, -7.391, -3.0609999, -5.6569996, -5.6569996, -3.0609999, -7.391,
			0.0, -8.0, 3.0609999, -7.391, 5.6569996, -5.6569996, 7.391, -3.0609999, 8.0, 0.0]],
	0x42ee08: ["000000", [8.0, 0.0, 8.0, 7.0, -8.0, 7.0, -8.0, -7.0, 8.0, -7.0, 8.0, 0.0]],
	0x42ee50: ["000000", [8.0, 0.0, 8.0, 8.0, -8.0, 8.0, -8.0, -8.0, 8.0, -8.0, 8.0, 0.0]],
	0x42eec0: ["0010101010", [4.0, 0.0, 4.0, 5.0, 4.0, 7.0, -4.0, 7.0, -4.0, 5.0, -4.0, -5.0, -4.0, -7.0, 4.0, -7.0, 4.0, -5.0,
			4.0, 0.0]],
	0x42ef08: ["000000", [11.5, 0.0, 11.5, 8.5, -11.5, 8.5, -11.5, -8.5, 11.5, -8.5, 11.5, 0.0]],
}


## FUN_001fd588's key: DAT_00419c90 x 0x100 + DAT_00419c8c.
static func key_of(vm: MotionVM) -> int:
	return (vm.gs32(G_LAYOUT) * 0x100 + vm.gs32(G_STAGE)) & 0xffffffff


## FUN_001fcc28(0x527470, key): the polygon of the key's table (DEFAULT for a key the switch does not list).  The edges past the
## table's last and edge 0's direction and `past` byte keep what they held, as in the game.
static func build(m: EeMem, key: int) -> void:
	if not m.has(AT, SIZE):
		m.alloc(AT, SIZE)
	var t: Array = TABLES[KEYS.get(EeMem.s32v(key), DEFAULT)]
	var flags: String = t[0]
	var xz: Array = t[1]
	m.w16(AT + KEY, key)
	m.w32(AT + CENTRE, 0)
	for o in [0, 4, 8]:
		m.wf(AT + o, 0.0)
	m.wf(AT + 0xc, 1.0)
	m.w16(AT + COUNT, flags.length())
	var angle := 0.0
	for i in flags.length():
		var p := AT + POINTS + i * 0x10
		var e := AT + EDGES + i * EDGE_SIZE
		m.wf(p, EeMem.f(xz[2 * i]))
		m.wf(p + 4, 0.0)
		m.wf(p + 8, EeMem.f(xz[2 * i + 1]))
		m.wf(p + 0xc, 1.0)
		m.w16(e + E_INDEX, i)
		var start := angle
		if i != 0:
			var dir := _sub(_vec(m, p), _vec(m, p - 0x10))
			_put(m, e + E_DIR, dir)                         # its w (1 - 1) is the inverse length's word
			m.wf(e + E_INV, EeMem.f(1.0 / _length(dir)))
			var to_centre := _sub(_vec(m, AT), _vec(m, p - 0x10))
			var from_centre := _sub(_vec(m, p), _vec(m, AT))
			m.w8(e + E_PAST, 1 if _dot(dir, to_centre) < 0.0 or _dot(dir, from_centre) < 0.0 else 0)
		angle = VuTrig.atan_t(StageAnim.fpu_add(m.f32(p + 8), -m.f32(AT + 8)), StageAnim.fpu_add(m.f32(p), -m.f32(AT)))
		if angle < 0.0:
			angle = StageAnim.fpu_add(angle, 1.0)
		if i != 0 and angle == 0.0:
			angle = 1.0
		m.w16(e + E_POINT, i)
		m.w16(e + E_PREV, i - 1)
		m.wf(e + E_START, start)
		m.w8(e + E_FLAG, int(flags[i]))
		m.wf(e + E_END, angle)


## FUN_001fd1b8: the angle (turns -0.5 .. 0.5) of the position at `pos` about the centre (the table's +0x614, else the origin).
static func angle(m: EeMem, pos: int) -> float:
	return _angle_of(m, _vec(m, pos))


static func _angle_of(m: EeMem, p: Vector3) -> float:
	var c := m.u32(AT + CENTRE)
	var d := p if c == 0 else _sub(p, _vec(m, c))
	return VuTrig.atan_t(d.z, d.x)


## FUN_001fd208: the edge (its address) whose span holds the angle `a` taken modulo 1 (FUN_0012f688): from edge 1 up while the
## edge ends before it, or for a negative `a` from the last edge down while it starts after it.
static func edge_of(m: EeMem, a: float) -> int:
	var n := m.u16(AT + COUNT)
	var r := _wrap(a)
	if not (a < 0.0):
		var e := AT + EDGES + EDGE_SIZE
		for i in range(1, n - 1):
			if not (m.f32(e + E_END) < r):
				break
			e += EDGE_SIZE
		return e
	var e := AT + EDGES + (n - 1) * EDGE_SIZE
	for i in range(n - 1, 0, -1):
		if not (r < m.f32(e + E_START)):
			break
		e -= EDGE_SIZE
	return e


## FUN_001fd2d0: 0 when the position at `pos` lies inside its edge, else 1 past an edge of flag 1, -1 past one of flag 0.
static func side(m: EeMem, pos: int) -> int:
	var e := edge_of(m, angle(m, pos))
	var d := _sub(_vec(m, pos), _point(m, m.s16(e + E_POINT)))
	if not (StageAnim._chop_cross(d, _vec(m, e + E_DIR)).y < 0.0):
		return 0
	return 1 if m.u8(e + E_FLAG) != 0 else -1


## FUN_001fd378: the area value of the position at `pos` (see the header); `out` (0: none) takes the distance when inside.
static func distance(m: EeMem, pos: int, out: int) -> float:
	return distance_of(m, _vec(m, pos), out)


## `distance` of a position the game keeps on its stack (FUN_00230768's probes).
static func distance_of(m: EeMem, p: Vector3, out: int) -> float:
	var e := edge_of(m, _angle_of(m, p))
	var dir := _vec(m, e + E_DIR)
	var d := _sub(p, _point(m, m.s16(e + E_POINT)))
	var cross := StageAnim._chop_cross(d, dir).y
	if cross < 0.0:
		return -2.0 if m.u8(e + E_FLAG) != 0 else -1.0
	var where := 2                                        # on the edge's span: the distance to its line
	var q := Vector3.ZERO
	if m.u8(e + E_PAST) == 1:
		where = 0                                         # past the edge's end
		if _dot(d, dir) < 0.0:
			where = -1                                    # before its start
			q = _sub(p, _point(m, m.s16(e + E_PREV)))
			if 0.0 < _dot(q, dir):
				where = 1
	var v: float
	if where > 0:
		v = StageAnim.chop(cross * m.f32(e + E_INV))
	else:
		if where == 0:
			q = _sub(p, _point(m, m.s16(e + E_PREV)))
		var to_start := _length(q)
		var to_end := _length(d)
		v = to_start if to_start < to_end else to_end
	if out != 0:
		m.wf(out, v)
	if not (v < NEAR):
		return 0.0
	return StageAnim.chop(StageAnim.fpu_add(NEAR, -v) * (THIRD if m.u8(e + E_FLAG) == 1 else -THIRD))


## FUN_0012f688(a, 1.0): a modulo 1 into 0 .. 1.
static func _wrap(a: float) -> float:
	if 0.0 <= a:
		return StageAnim.fpu_add(a, -float(int(a))) if 1.0 <= a else a
	var b := -a
	if 1.0 <= b:
		return StageAnim.fpu_add(1.0, -StageAnim.fpu_add(b, -float(int(b))))
	return StageAnim.fpu_add(1.0, -b)


static func _vec(m: EeMem, a: int) -> Vector3:
	return Vector3(m.f32(a), m.f32(a + 4), m.f32(a + 8))


static func _point(m: EeMem, i: int) -> Vector3:
	return _vec(m, AT + POINTS + i * 0x10)


static func _put(m: EeMem, a: int, v: Vector3) -> void:
	m.wf(a, v.x)
	m.wf(a + 4, v.y)
	m.wf(a + 8, v.z)


## FUN_00102e38 / FUN_00102e18 (vsub on VU0): a - b, each rounded toward zero.
static func _sub(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(StageAnim.chop_add(a.x, -b.x), StageAnim.chop_add(a.y, -b.y), StageAnim.chop_add(a.z, -b.z))


## FUN_00102e60 (mula.s / madda.s / madd.s).
static func _dot(a: Vector3, b: Vector3) -> float:
	return StageAnim.chop_add(StageAnim.chop_add(StageAnim.chop(a.x * b.x), StageAnim.chop(a.y * b.y)), StageAnim.chop(a.z * b.z))


## FUN_001030b0 (the same accumulator, sqrt.s: to the nearest, as the emulator's div.s; the distances equal the game's only so).
static func _length(a: Vector3) -> float:
	return EeMem.f(sqrt(_dot(a, a)))
