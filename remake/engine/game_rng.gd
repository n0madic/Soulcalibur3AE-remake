class_name GameRng
extends RefCounted
## The game's random generators (A10 0x154008..0x155a00, B03 the same; docs/03-engine-and-game-flow.md "Random numbers"),
## ported with the engine's integer arithmetic (C int32 / uint32, truncating division):
## * libc `rand` (newlib, FUN_0036f8c0): 64-bit LCG `s = s x 0x5851f42d4c957f2d + 1`, result `(s >> 32) & 0x7fffffff`;
##   `srand` FUN_0036f8a8 sets s; float FUN_00154d30 = `(rand & 0x7fff) / 32768`.
## * MT19937 (FUN_00154758 int / FUN_00154d68 float, state 0x522618, index 0x3db670): the 1998 version, seeded by
##   FUN_001543d8 (Knuth's 69069 LCG); with the index at 0x271 the first draw seeds it with the first odd `rand` >= 624.
## * Park-Miller minimal standard (FUN_00154940 int / FUN_00154f98 float, state 0x522fd8): two Schrage steps a draw,
##   int = `x1 << 1 | x2 & 1`, float = `((x1 & 0x3fffff) << 1 | x2 & 1) / 2^23`.
## * TT800 (FUN_001549d8 int / FUN_00155078 float, state 0x522fe0, index 0x523044), seeded by FUN_001544a0: word i = seed^(i+1).
## * taus88 (FUN_00154ad8 int / FUN_001551c0 float, state 0x3db690): four steps a draw; seeded by FUN_00154568 with
##   (seed^2, seed^3, seed^4).
## * L'Ecuyer's combined MRG (FUN_00154b68 int / FUN_00155298 float, state 0x3db6a0..0x3db6b4; moduli 2^31 - 1 and
##   2145483479): four steps a draw; seeded by FUN_00154610 with seed^2 .. seed^7.
## FUN_00155838 (boot, seed = (PCR0 + PCR1 + RCNT3) & 0xfff) seeds them in a chain: srand(seed >> 4), seed x (rand, MT
## draw), then each next generator from the first prime in 99..1023 of the previous one's draws `& 0x3ff` (FUN_001554a8).
## Floats are `(int & 0x7fffff) x 2^-23` unless stated.

const M32 := 0xffffffff
const LIBC_MUL := 0x5851f42d4c957f2d
const MT_N := 624
const MT_M := 397
const MT_UNSEEDED := 0x271
const MT_MAG := 0x9908b0df              # 0x3db680 + 4
const TT_N := 25
const TT_M := 7
const TT_MAG := 0x8ebfd028              # 0x3db678 + 4
const PM_M := 0x7fffffff
const MRG_M2 := 0x7fe17ad7
const F23 := 1.1920929e-07              # 2^-23
const SEED_MIN := 99
const SEED_MASK := 0x3ff

var libc := 0
var mt := PackedInt64Array()
var mti := MT_UNSEEDED
var pm := 0
var tt := PackedInt64Array()
var tti := TT_N
var taus := PackedInt64Array([0, 0, 0])
var mrg := PackedInt64Array([0, 0, 0, 0, 0, 0])
var ai_turn := 0                        # DAT_0044bd04: sc3_ai_rand's generator, (n + 1) & 3 a draw
var ai_float_turn := 0                  # DAT_0044bd00: FUN_0022c1c8's generator, the same rotation

# where the states live (A10 data addresses, MotionVM.g; the AI's indices are B03 ones, as AiBrain's): read_state
const AT_LIBC := 0x4b0b90               # the newlib reent's 64-bit seed (B03 0x4b0590, docs/07 1.6)
const AT_MT := 0x522618
const AT_MTI := 0x3db670
const AT_PM := 0x522fd8
const AT_TT := 0x522fe0
const AT_TTI := 0x523044
const AT_TAUS := 0x3db690
const AT_MRG := 0x3db6a0
const AT_AI_TURNS := 0x44bd00           # B03: FUN_0022c1c8's index, sc3_ai_rand's at + 4


func _init() -> void:
	mt.resize(MT_N)
	tt.resize(TT_N)


## Every state the bout's memory `m` holds (a capture's globals): the libc seed, MT and its index, Park-Miller, TT800 and its
## index, taus88, the MRG and the AI's two indices; the states it does not hold stay as they are.
func read_state(m: EeMem) -> void:
	if m.has(MotionVM.g(AT_LIBC), 8):
		libc = m.u64(MotionVM.g(AT_LIBC))
	if m.has(MotionVM.g(AT_MT), MT_N * 4) and m.has(MotionVM.g(AT_MTI), 4):
		for k in MT_N:
			mt[k] = m.u32(MotionVM.g(AT_MT) + 4 * k)
		mti = m.s32(MotionVM.g(AT_MTI))
	if m.has(MotionVM.g(AT_PM), 4):
		pm = m.u32(MotionVM.g(AT_PM))
	if m.has(MotionVM.g(AT_TT), TT_N * 4) and m.has(MotionVM.g(AT_TTI), 4):
		for k in TT_N:
			tt[k] = m.u32(MotionVM.g(AT_TT) + 4 * k)
		tti = m.s32(MotionVM.g(AT_TTI))
	if m.has(MotionVM.g(AT_TAUS), 12):
		taus = PackedInt64Array([m.u32(MotionVM.g(AT_TAUS)), m.u32(MotionVM.g(AT_TAUS) + 4), m.u32(MotionVM.g(AT_TAUS) + 8)])
	if m.has(MotionVM.g(AT_MRG), 24):
		for k in 6:
			mrg[k] = m.u32(MotionVM.g(AT_MRG) + 4 * k)
	if m.has(AT_AI_TURNS, 8):
		ai_float_turn = m.u32(AT_AI_TURNS)
		ai_turn = m.u32(AT_AI_TURNS + 4)


## Signed 32-bit wrap of an integer.
static func w32(x: int) -> int:
	x &= M32
	return x - 0x100000000 if x >= 0x80000000 else x


## C division / remainder (truncating toward zero) of int32 values.
static func tdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return q if (a < 0) == (b < 0) else -q


static func tmod(a: int, b: int) -> int:
	return a - tdiv(a, b) * b


## Whether `o` holds the same state of every generator (the AI's counters aside).
func same_state(o: GameRng) -> bool:
	return libc == o.libc and mt == o.mt and mti == o.mti and pm == o.pm and tt == o.tt and tti == o.tti and taus == o.taus \
			and mrg == o.mrg


## A generator in the same state, drawing on its own.
func copy() -> GameRng:
	var g := GameRng.new()
	g.libc = libc
	g.mt = mt.duplicate()
	g.mti = mti
	g.pm = pm
	g.tt = tt.duplicate()
	g.tti = tti
	g.taus = taus.duplicate()
	g.mrg = mrg.duplicate()
	g.ai_turn = ai_turn
	g.ai_float_turn = ai_float_turn
	return g


## A generator seeded by the boot chain (`seed_all`): an object's own draws until it shares the host's (the game's one state).
static func seeded(seed: int) -> GameRng:
	var g := GameRng.new()
	g.seed_all(seed)
	return g


## FUN_00155838: the boot seeding chain.
func seed_all(seed: int) -> void:
	srand(seed >> 4)
	for i in seed & 0xfff:
		rand()
		mt_int()
	pm = _prime_draw(mt_int)
	var v := _prime_draw(pm_int)
	for i in TT_N:                      # FUN_001544a0
		tt[i] = _pow32(v, i + 1)
	tti = TT_N
	v = _prime_draw(tt_int)
	taus = PackedInt64Array([_pow32(v, 2), _pow32(v, 3), _pow32(v, 4)])   # FUN_00154568
	v = _prime_draw(taus_int)
	for i in 6:                         # FUN_00154610: seed^2 .. seed^7
		mrg[i] = w32(_pow32(v, i + 2))


func _prime_draw(draw: Callable) -> int:
	while true:
		var v: int = int(draw.call()) & SEED_MASK
		if v >= SEED_MIN and is_prime(v):
			return v
	return 0


static func _pow32(v: int, k: int) -> int:
	var r := 1
	for i in k:
		r = (r * v) & M32
	return r


## FUN_001554a8: trial division by 3, 5, 7, ... (2 and 3 are prime, other even numbers are not).
static func is_prime(n: int) -> bool:
	if n < 2:
		return false
	if n - 2 <= 1:
		return true
	if n & 1 == 0:
		return false
	var d := 3
	var r := n % 3
	while true:
		d += 2
		if r == 0:
			return false
		if n <= d:
			return true
		r = n % d
	return true


## newlib srand / rand (FUN_0036f8a8 / FUN_0036f8c0).
func srand(s: int) -> void:
	libc = s & M32


func rand() -> int:
	libc = libc * LIBC_MUL + 1
	return (libc >> 32) & 0x7fffffff


## FUN_00154d30.
func libc_float() -> float:
	return float(rand() & 0x7fff) * 3.0517578e-05


## FUN_001543d8 (sgenrand).
func mt_seed(s: int) -> void:
	for i in MT_N:
		var n := (s * 69069 + 1) & M32
		mt[i] = (s & 0xffff0000) | ((n >> 16) & 0xffff)
		s = (n * 69069 + 1) & M32
	mti = MT_N


## FUN_00154758: one MT19937 word.
func mt_int() -> int:
	if mti >= MT_N:
		if mti == MT_UNSEEDED:
			var v := rand()
			while v < MT_N or v & 1 == 0:
				v = rand()
			mt_seed(v)
		for kk in MT_N:
			var y: int = (mt[kk] & 0x80000000) | (mt[(kk + 1) % MT_N] & 0x7fffffff)
			mt[kk] = mt[(kk + MT_M) % MT_N] ^ (y >> 1) ^ (MT_MAG if mt[(kk + 1) % MT_N] & 1 else 0)
		mti = 0
	var y: int = mt[mti]
	mti += 1
	y ^= y >> 11
	y ^= (y & 0x13a58ad) << 7
	y ^= (y & 0x1df8c) << 15
	y &= M32
	return y ^ (y >> 18)


## FUN_00154d68.
func mt_float() -> float:
	return float(mt_int() & 0x7fffff) * F23


static func pm_step(x: int) -> int:
	x = w32(tmod(x, 0x1f31d) * 0x41a7 + tdiv(x, 0x1f31d) * -0xb14)
	return x + PM_M if x < 1 else x


## FUN_00154940.
func pm_int() -> int:
	var x1 := pm_step(pm)
	pm = pm_step(x1)
	return ((x1 << 1) | (pm & 1)) & M32


## FUN_00154f98.
func pm_float() -> float:
	var x1 := pm_step(pm)
	pm = pm_step(x1)
	return float(((x1 & 0x3fffff) << 1) | (pm & 1)) * F23


## FUN_001549d8: one TT800 word.
func tt_int() -> int:
	if tti == TT_N:
		for kk in TT_N:
			var s: int = tt[kk]
			tt[kk] = tt[(kk + TT_M) % TT_N] ^ (s >> 1) ^ (TT_MAG if s & 1 else 0)
		tti = 0
	var y: int = tt[tti]
	tti += 1
	y = (y ^ ((y & 0x56b64a) << 7)) & M32
	y = (y ^ ((y & 0x1b716) << 15)) & M32
	return y ^ (y >> 16)


## FUN_00155078.
func tt_float() -> float:
	return float(tt_int() & 0x7fffff) * F23


## FUN_00154ad8: four taus88 steps, the xor of the three components.
func taus_int() -> int:
	for i in 4:
		var s1 := taus[0]
		var s2 := taus[1]
		var s3 := taus[2]
		taus[0] = (((s1 & 0xfffffffe) << 12) ^ ((((s1 << 13) ^ s1) & M32) >> 19)) & M32
		taus[1] = (((s2 & 0xfffffff8) << 4) ^ ((((s2 << 2) ^ s2) & M32) >> 25)) & M32
		taus[2] = (((s3 & 0xfffffff0) << 17) ^ ((((s3 << 3) ^ s3) & M32) >> 11)) & M32
	return taus[0] ^ taus[1] ^ taus[2]


## FUN_001551c0.
func taus_float() -> float:
	return float(taus_int() & 0x7fffff) * F23


## FUN_00154b68: four steps of both MRG components (int32 Schrage arithmetic as in the code).
func mrg_int() -> int:
	var x0 := mrg[0]
	for k in 4:
		var a4 := mrg[1]
		var c0 := mrg[3]
		mrg[0] = mrg[1]
		mrg[1] = mrg[2]
		var p := w32(tmod(x0, 0x2dc2) * 0x2cc1e + tdiv(x0, 0x2dc2) * -0xb43)
		var q := w32(tmod(a4, 0x8481) * 0xf74c + tdiv(a4, 0x8481) * -0x32b3)
		var n := w32(w32((PM_M if q < 0 else 0) + q) - w32((PM_M if p < 0 else 0) + p))
		mrg[2] = n + PM_M if n < 0 else n
		var b4 := mrg[5]
		var d := tdiv(c0, 0xf88)
		mrg[3] = mrg[4]
		mrg[4] = mrg[5]
		var e := w32(c0 * 0x83bd8 + d * -MRG_M2)
		var f := w32(tmod(b4, 0x6157) * 0x15052 + tdiv(b4, 0x6157) * -0x1cf9)
		var m := w32(w32((MRG_M2 if f < 0 else 0) + f) - w32((MRG_M2 if e < 0 else 0) + e))
		mrg[5] = m + MRG_M2 if m < 0 else m
		x0 = a4
	var diff := w32(mrg[2] - mrg[5])
	return ((diff * 2 - 2) if mrg[2] < mrg[5] else ((diff * 2) | 1)) & M32


## FUN_00155298.
func mrg_float() -> float:
	return float(mrg_int() & 0x7fffff) * F23


## sc3_ai_rand (B03 0x22c240): trunc(f x n) with f from Park-Miller, TT800, taus88 and MT in turn (the counter 0x44bd04 steps
## first: 1, 2, 3, 0); the product rounds toward zero (mul.s).
func ai_rand(n: int) -> int:
	ai_turn = (ai_turn + 1) & 3
	return int(StageAnim.chop(_turn_float(ai_turn) * float(n)))


## FUN_0022c1c8 (B03): a float in [0, 1) from the same rotation on its own counter 0x44bd00 (docs/07 1.6).
func ai_float() -> float:
	ai_float_turn = (ai_float_turn + 1) & 3
	return _turn_float(ai_float_turn)


## The rotation's generator `k`: 1 Park-Miller, 2 TT800, 3 taus88, 0 MT.
func _turn_float(k: int) -> float:
	match k:
		1:
			return pm_float()
		2:
			return tt_float()
		3:
			return taus_float()
	return mt_float()
