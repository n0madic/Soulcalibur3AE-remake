class_name AiEvents
extends RefCounted
## The computer players' situation keys (docs/07-fighter-state-and-move-system.md 1.9), ported from B03:
## * `query(t, h, f, key)` sc3_ai_event_query (0x242428): whether situation `key` 1 .. 0x83 holds for fighter `f`, `h` being its
##   side's word block 0x4528e8 + side x 0x14 (+4 .. +0x10: the brain's area words, FUN_00242110); the recognisers 0x23f538 ..
##   0x2423f8 behind its jump table 0x4d09d0, all of them; keys 3 / 4 answer 0 .. 4, the others 0 / 1; the keys 0x4a .. 0x69
##   draw sc3_ai_rand once or twice, the keys 3 / 4 / 0xf .. 0x11 / 0x72 run FUN_002509a0 (AiThink.in_range), which writes its
##   copies of the opponent's bearing and motion;
## * `band(t, d, f)` FUN_00251120: the distance band 0 .. 3 (1.5 / 2.5 / 3.5, 0.75 farther against the opponent's motions of
##   FUN_00251008 or its value 0x2a 0x10); `frames(t, f, ch)` FUN_00250df0: the frames channel `ch` has left;
## * `reset(ai)` FUN_00242940 and `tick(ai)` FUN_00242978, which sc3_phase2_fight runs on the fight phase's first tick (reset) and
##   on every tick, the first included, while the pause controller's word is 0 (always in the arcade), before the fighters' tasks
##   (TIMERS: the frames each fighter spent in flag 0x23 within one motion and in flag 4; the move memory AiBrain.MOVE_MEMORY).
## Static on the think part `t` (AiThink: its memory, level, range and draws), so that the think keeps no cycle with it.  Float
## work rounds as the EE's FPU does (sums fpu_add, cvt.w.s toward zero).

const KEY_LAST := 0x83
const TIMERS := 0x452910                  # per side 8 bytes: f32 frames in flag 0x23, s16 the last motion +4, s16 the motion +6
const TIMERS_4 := 0x452920                # per side 8 bytes: f32 frames in flag 4
const TIMER_SIZE := 8

const MOVES_LAST := 0x300                 # the move memory's words after the entries: the opponent's last flags 0x22 / 0x39 / 0x23
const MOVES_LAST_39 := 0x308
const MOVES_LAST_23 := 0x310

# fighter fields (MotionVM: flags +0x2370 + n, values +0x2574 + 2n)
const F_OPP := AiThink.F_OPP
const F_SIDE := AiThink.F_SIDE
const F_CHAR := AiThink.F_CHAR             # s16
const F_RESOURCE := AiThink.F_RESOURCE     # s16
const F_CH1 := AiThink.F_CH1               # channel 1: its motion +2 (+0x412), its clock +0x20 (+0x430)
const F_CH1_MOTION := AiThink.F_CH1_MOTION
const F_CH1_CLOCK := AiThink.F_CH1_CLOCK
const F_CH1_52 := 0x462                   # channel 1's s16 +0x52 (-1: none)
const F_PENDING := AiVm.F_PENDING         # s16: the pending motion (-1 none)
const F_VALUES_PREV := 0x25ce             # the status values' low bytes of the last frame
const F_STUN := 0x3a48                    # float: the stun clock (hit_react.gd)
const F_CLASS := AiVm.F_CLASS             # the hit class (docs/09 4)
const F_DIST := AiThink.F_DIST
const F_ATTACK := AiThink.F_ATTACK
const F_HEIGHT := 0x4454                  # the position's y (+0x4450 x, y, z)
const F_RISE := 0x4474                    # the inertia's y (+0x4470)
const CH_FRAMES := 0x10                   # float: the motion's frames
const CH_START := 8                       # float
const A_FIRST := AiVm.A_FIRST             # the attack record's first active frame (s16)
const R_ATTACK := AiVm.R_ATTACK           # the motion record's attack word (-1: none)

const V_POSE := 0                         # status values the keys read
const V_1 := 1
const V_2 := 2
const V_3 := 3
const V_9 := 9
const V_A := 0xa
const V_D := 0xd
const V_10 := 0x10
const V_16 := 0x16
const V_29 := 0x29
const V_2A := 0x2a
const V_2C := 0x2c

const BAND_NEAR := 1.5                    # FUN_00251120's bounds and its lead
const BAND_MID := 2.5
const BAND_FAR := 3.5
const BAND_LEAD := 0.75
const SPECIAL_MOTIONS := {7: [0x111], 0xb: [0x183, 0x1a5], 0xc: [0x156, 0xf0, 0xed, 0xee], 0x11: [0x10f],
		0x15: [0x171, 0x110, 0x139, 0xf2, 0xfa], 0x17: [0x180, 0x181, 0x175, 0x162, 0x14d, 0x14c], 0x23: [0x10f]}   # FUN_00251008
const EPS := AiVm.IF_SCALE                # 0.001 (the word): the area keys' zero
const AREA_NEAR := 0x404ccccc             # 3.2 chopped: the area keys' distance
const AREA_SLACK := 0x3e999999            # 0.3
const AREA_SIDE := 0x40133333             # 2.3
const CLOSING := [20.0, 35.0, 40.0]       # keys 5 .. 8: the frames to the opponent's attack
const CLOSING_SOON := 16.0
const RANGE_BANDS := [16.0, 30.0]         # keys 0xf .. 0x11
const RANGE_CLOSE := 2.5
const STAND := [5, 3, 7, 4, 2, 6]         # value 0xa's set the keys 0x2f / 0x35 / 0x3e .. 0x49 test (with 1 and 8 at times)
const FRAMES_FAR := 0x10                  # keys 0x17 / 0x19: own frames left at most
const FRAMES_LATE := 0xf                  # keys 0x18 / 0x1a: own frames left above
const FLAG_FRAMES := 15.0                 # keys 0x35 / 0x6a .. (25): the flag timers' bound
const FLAG4_FRAMES := 25.0
const GAP_NEAR := 6                       # FUN_00241648
const GAP_SPREAD := [5, 5, 2, 1, 0, 0]    # by the level, 0 from 6
const GAP_WIDE := 12
const GAP_KICK := 5
const GAP_PENDING := -3
const GAP_RESOURCE := 5
# FUN_00241a28: the frame windows of the keys 0x4a .. 0x69 (by key - 0x4a), each with its band (the key's nine / seven)
const GAP_WINDOWS := [[0x18, 1000], [0xd, 0x17], [8, 0xc], [2, 7], [0, 0], [-6, -1], [-11, -7], [-22, -12], [-1000, -23]]
const GAP_WINDOWS_FAR := [0, 1, 2, 4, 6, 7, 8]   # the windows of the bands 2 / 3 (no [2, 7] nor [-6, -1])
const CLASSES := {0x73: 6, 0x74: 3, 0x75: 8, 0x76: 8, 0x77: 6, 0x78: 3, 0x79: 8, 0x7a: 8, 0x7b: 1, 0x7c: 1}
const V10_PAIRS := [[2, 5], [0x32, 0x35], [0x1d, 0x22]]   # keys 9 .. 0xe: value 0x10's pair by (key - 9) % 3
const STANCE_A := [8, 1]                  # the keys 0x30 / 0x31 (0x36 / 0x37): value 0xa with value 0 5


static func _fl(m: EeMem, f: int, n: int) -> int:
	return m.u8(f + MotionVM.F_FLAGS + n)


static func _v(m: EeMem, f: int, n: int) -> int:
	return m.u16(f + MotionVM.F_VALUES + 2 * n)


static func _brain(m: EeMem, f: int) -> int:
	return AiBrain.brain(m.s8(f + F_SIDE))


## FUN_001b5480: a channel with a motion.
static func _live(m: EeMem, ch: int) -> bool:
	return ch != 0 and m.s16(ch + 2) != -1


## ================================================================================================ the dispatcher

## sc3_ai_event_query (0x242428): the recogniser of `key` (docs/07 1.9's table), 0 out of 1 .. 0x83.
static func query(t: AiThink, h: int, f: int, key: int) -> int:
	var m := t.m
	key &= 0xffff
	if key < 1 or key > KEY_LAST or f == 0:
		return 0
	var o := m.u32(f + F_OPP)
	if key >= 0x4a and key <= 0x69:
		return _gap_key(t, f, key)
	match key:
		1:                                                    # FUN_0023f5c8
			return int(_fl(m, o, 0x1c) == 1 and _fl(m, f, 0x14) == 1)
		2:                                                    # FUN_0023f638
			return int(_fl(m, f, 0x4e) == 1)
		3:                                                    # FUN_00242170
			if m.s16(o + F_RESOURCE) == 1 and _v(m, o, V_3) == 8 and _v(m, o, V_16) == 9:
				return 4
			return _incoming(t, f, 0x1f)
		4:                                                    # FUN_00242298
			return _incoming(t, f, 0x20)
		5, 6, 7, 8:
			return _closing(t, f, key)
		9, 0xa, 0xb, 0xc, 0xd, 0xe:                          # FUN_0023faa0
			var x := o if key < 0xc else f
			var pair: Array = V10_PAIRS[(key - 9) % 3]
			return int(pair.has(_v(m, x, V_10)))
		0xf, 0x10, 0x11:
			return _in_reach(t, f, key)
		0x12:                                                 # FUN_0023f600
			return int(t.cmd.query(_brain(m, f), f, 0x2a) != 0)
		0x13, 0x14:                                         # FUN_00240ed0
			return _area_side(t, h, key, f, _fl(m, f, 3), 8, 4, 0xc)
		0x15, 0x16:                                         # FUN_00240d20: the two area words' roles the other way round
			return _area_side(t, h, key, f, _fl(m, o, 3), 4, 8, 0x10)
		0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e:
			return _band_key(t, f, key, 0x17)
		0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26:
			return _band_key(t, f, key, 0x1f)
		0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c:                  # FUN_00241fb0 .. FUN_00242010
			return int(_v(m, f if key < 0x2a else o, V_1) == 0xf + (key - 0x27) % 3)
		0x2d:                                                 # FUN_002403a0
			return _after(t, f, f, 2)
		0x2e:                                                 # FUN_00240520
			return _after(t, f, f, 4)
		0x2f:                                                 # FUN_00240608
			if _timer(m, o) < 1.0 and _v(m, o, V_16) != 0x23:
				return 0
			return int(_v(m, f, V_POSE) == 5 and STAND.has(_v(m, f, V_A)))
		0x30, 0x31, 0x32:                                     # FUN_002406c8 / FUN_00240768 / FUN_00240800
			return int(_timer(m, o) >= _threshold(t, f) and _stance(m, f, key - 0x30))
		0x33:                                                 # FUN_002408b0
			return _after(t, f, o, 2)
		0x34:                                                 # FUN_00240978
			return _after(t, f, o, 4)
		0x35:                                                 # FUN_00240a40
			if not _live(m, f + F_CH1):
				return 0
			return int(_timer(m, f) >= FLAG_FRAMES and _v(m, o, V_POSE) == 5 and STAND.has(_v(m, o, V_A)))
		0x36, 0x37, 0x38:                                     # FUN_00240b18 / FUN_00240bc0 / FUN_00240c68
			return int(_timer(m, f) >= _threshold(t, f) and _stance(m, o, key - 0x36))
		0x39:                                                 # FUN_002410f8
			var vd := _v(m, o, V_D)
			return int(vd >= 1 and vd <= 3 and 1.0 < m.f32(o + F_HEIGHT) and not (m.f32(o + F_RISE) <= 0.0))
		0x3a:                                                 # FUN_00241078
			return int(_v(m, f, V_D) == 2 and not (absf(m.f32(h + 4)) <= 0.0))
		0x3b:
			return int(_v(m, f, V_D) == 2 and absf(m.f32(h + 4)) < AiThink._bits(EPS))
		0x3c, 0x3d:
			return _hold(t, f, key)
		0x3e, 0x3f, 0x40, 0x41:
			return _thrown(t, f, key)
		0x42, 0x43, 0x44, 0x45:
			return _thrown_low(t, f, key)
		0x46, 0x47, 0x48, 0x49:
			return _crouch(t, f, key)
		0x6a, 0x6b, 0x6c, 0x6d:                              # FUN_00241eb0
			if _v(m, o, V_2A) == 0x11 or _timer4(m, o) < FLAG4_FRAMES:
				return 0
			return int(band(t, 0.0, o) == key - 0x6a)
		0x6e, 0x6f, 0x70, 0x71:                              # FUN_00242028
			if _v(m, f, V_9) != 0 or _v(m, o, V_9) != 0 or 0.0 < m.f32(f + F_STUN) or 0.0 < m.f32(o + F_STUN):
				return 0
			return int(band(t, 0.0, f) == key - 0x6e)
		0x72:                                                 # FUN_00242390
			return int(t.in_range(f) == 1 and _fl(m, o, 0x23) != 1 and m.u32(o + F_ATTACK) != 0 and _v(m, o, V_16) == 8)
		0x73, 0x74, 0x75, 0x76, 0x7b:                        # FUN_00241ba8 .. FUN_00241c50, FUN_00241d68: the opponent hit
			return int(m.u32(o + F_CLASS) == CLASSES[key] and _fl(m, o, 0x11) == 1 and _fl(m, f, 0xe) == 0)
		0x77, 0x78, 0x79, 0x7a, 0x7c:                        # FUN_00241c88 .. FUN_00241d30, FUN_00241da0: own hit
			return int(m.u32(f + F_CLASS) == CLASSES[key] and _fl(m, f, 0x11) == 1 and _fl(m, o, 0xe) == 0)
		0x7d:                                                 # FUN_00241dd8
			return int(_fl(m, f, 0xf) == 1)
		0x7e:                                                 # FUN_00241de8
			return int(_fl(m, o, 0xf) == 1)
		0x7f:                                                 # FUN_00241e00
			return int(_fl(m, o, 0xe) == 1 and _v(m, o, V_9) == 0x16)
		0x80:                                                 # FUN_00241e30
			return int(_fl(m, f, 0xe) == 1 and _v(m, f, V_9) == 0x16)
		0x81:                                                 # FUN_00241e60
			return int(_v(m, f, V_POSE) == 2 or _v(m, f, V_POSE) == 4)
		0x82:                                                 # FUN_00241e88
			return int(_v(m, o, V_POSE) == 2 or _v(m, o, V_POSE) == 4)
		0x83:                                                 # FUN_002423f8
			return int((_fl(m, f, 0x4c) == 1 or _fl(m, f, 0x4d) == 1) and _v(m, f, V_2C) == 10)
	return 0


## ================================================================================================ the helpers

## FUN_00251120(d, f): the band of distance `d` (f's own +0x3b30 when d is 0): 0 up to 1.5, 1 to 2.5, 2 to 3.5, 3 farther;
## 0.75 farther against an opponent in a motion of FUN_00251008 or with value 0x2a 0x10.
static func band(t: AiThink, d: float, f: int) -> int:
	var m := t.m
	if d == 0.0:
		d = m.f32(f + F_DIST)
	var o := m.u32(f + F_OPP)
	if _special(m, o) or _v(m, o, V_2A) == 0x10:
		d = AiThink._add(d, BAND_LEAD)
	if BAND_FAR < d:
		return 3
	if BAND_MID < d:
		return 2
	if BAND_NEAR < d:
		return 1
	return 0


## FUN_00251008: Siegfried's, Ivy's and four others' motions (SPECIAL_MOTIONS by character id) that count as farther.
static func _special(m: EeMem, o: int) -> bool:
	if o == 0:
		return false
	var list: Array = SPECIAL_MOTIONS.get(m.s16(o + F_CHAR), [])
	return list.has(m.s16(o + F_CH1_MOTION))


## FUN_00250df0(x, ch): the frames channel `ch` has left: int(its frames) - x's script register 5 - int(its start); -1 without a
## motion.
static func frames(t: AiThink, x: int, ch: int) -> int:
	var m := t.m
	if not _live(m, ch):
		return -1
	var reg := m.s16(MotionVM.g(MotionVM.G_REGS) + (m.s8(x + MotionVM.F_SLOT) * 0x100 + AiVm.REG_FRAME) * 2)
	return GameRng.w32(AiThink._cvt_w(m.f32(ch + CH_FRAMES)) - reg - AiThink._cvt_w(m.f32(ch + CH_START)))


## int(x's stun clock + 0.5) (add.s, cvt.w.s).
static func _stun(m: EeMem, x: int) -> int:
	return AiThink._cvt_w(AiThink._add(m.f32(x + F_STUN), 0.5))


## FUN_0023f538: x's frames in flag 0x23 (TIMERS), 0 while the flag is clear.
static func _timer(m: EeMem, x: int) -> float:
	if x == 0 or _fl(m, x, 0x23) == 0:
		return 0.0
	return m.f32(TIMERS + m.s8(x + F_SIDE) * TIMER_SIZE)


## FUN_0023f500: x's frames in flag 4 (TIMERS_4).
static func _timer4(m: EeMem, x: int) -> float:
	if x == 0 or _fl(m, x, 4) == 0:
		return 0.0
	return m.f32(TIMERS_4 + m.s8(x + F_SIDE) * TIMER_SIZE)


## The keys 0x2d .. 0x38's bound: (6 - level) x 2 + 1 frames.
static func _threshold(t: AiThink, f: int) -> float:
	return float((6 - t.level(_brain(t.m, f))) * 2 + 1)


## The keys 0x30 .. 0x32 / 0x36 .. 0x38 on x: value 0 5 with value 0xa 8 (`which` 0), 5 with 1 (1), else value 0 1 or 3 with
## value 1 1, flag 0xe and flag 4 clear (2).
static func _stance(m: EeMem, x: int, which: int) -> bool:
	if which < 2:
		return _v(m, x, V_POSE) == 5 and _v(m, x, V_A) == STANCE_A[which]
	var pose := _v(m, x, V_POSE)
	return (pose == 1 or pose == 3) and _v(m, x, V_1) == 1 and _fl(m, x, 0xe) == 0 and _fl(m, x, 4) == 0


## FUN_002403a0 / FUN_00240520 (x = f, the timer the opponent's) and FUN_002408b0 / FUN_00240978 (x = the opponent, the timer
## f's): the flag 0x23 timer at the level's bound, then x's flag `flag` set and either the opponent's value 0x16 0x23 (only for
## x = f), x's flag 0xe clear, or x's channel 1 with no frame left.
static func _after(t: AiThink, f: int, x: int, flag: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if not (_threshold(t, f) <= _timer(m, o if x == f else f)):
		return 0
	if _fl(m, x, flag) != 1:
		return 0
	if x == f and _v(m, o, V_16) == 0x23:
		return 1
	if _fl(m, x, 0xe) == 0:
		return 1
	return int(_live(m, x + F_CH1) and frames(t, x, x + F_CH1) + 1 < 1)


## FUN_00242170 / FUN_00242298 (keys 3 / 4, after key 3's own case): the opponent's attack reaches f (FUN_002509a0 1), its flag
## 0x23 clear, its sensor `sensor` (0x1f / 0x20) on: 1 .. 4 by its sensors 0x15 and 0x10.
static func _incoming(t: AiThink, f: int, sensor: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if t.in_range(f) != 1 or _fl(m, o, 0x23) == 1:
		return 0
	var b := _brain(m, f)
	if t.cmd.query(b, o, sensor) == 0:
		return 0
	if t.cmd.query(b, o, 0x15) != 0:
		return 1 if t.cmd.query(b, o, 0x10) != 0 else 3
	return 2 if t.cmd.query(b, o, 0x10) != 0 else 4


## FUN_0023f658 (keys 5 .. 8): own flag 0xe; the opponent's channel 1 with +0x52 set, value 0x16 6 / 0x21 (or last frame's), or
## its attack record's first frame at most 16 ahead; then by the frames d to that first frame: 5 d <= 20, 6 20 < d <= 35, 7 / 8
## 40 < d and FUN_002304d0 not 1 / 2.  1 without an attack record.
static func _closing(t: AiThink, f: int, key: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	var rec := m.u32(o + F_ATTACK)
	var soon := false
	if rec != 0:
		var first := float(m.s16(rec + A_FIRST))
		var clock := m.f32(o + F_CH1_CLOCK)
		if not (first <= clock) and AiThink._add(first, -clock) <= CLOSING_SOON:
			soon = true
	if _fl(m, f, 0xe) != 1:
		return 0
	if m.s16(o + F_CH1_52) == -1:
		var v16 := _v(m, o, V_16)
		var p16 := m.u8(o + F_VALUES_PREV + V_16)
		if v16 != 6 and p16 != 6 and v16 != 0x21 and p16 != 0x21 and not soon:
			return 0
	var height := _height(m, o)
	if rec == 0:
		return 1
	var d := AiThink._add(float(m.s16(rec + A_FIRST)), -m.f32(o + F_CH1_CLOCK))
	match key:
		5:
			return int(d <= CLOSING[0])
		6:
			return int(CLOSING[0] < d and d <= CLOSING[1])
		7:
			return int(CLOSING[2] < d and height != 1)
		8:
			return int(CLOSING[2] < d and height != 2)
	return 0


## FUN_002304d0 (on the opponent x): its attack id & 0xfff: 1 up to 8, 2 for 0x10 .. 0x18, else 0 (0 without a record).
static func _height(m: EeMem, x: int) -> int:
	var rec := m.u32(x + F_ATTACK)
	if rec == 0:
		return 0
	var id := m.u16(rec + AiThink.A_ID) & 0xfff
	if id < 9:
		return 1
	if id >= 0x10 and id < 0x19:
		return 2
	return 0


## FUN_0023f848 (keys 0xf .. 0x11): 1 against an opponent's value 0x16 0x2c within 2.5; else, the opponent's value 0x16 not
## 0x23 and own flag 0xf clear, its attack's first frame d ahead (0xf: d <= 16, 0x10: 16 < d <= 30, 0x11: 30 < d) and in reach
## (FUN_002509a0 1, run before the band's test).
static func _in_reach(t: AiThink, f: int, key: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _v(m, o, V_16) == 0x2c and m.f32(f + F_DIST) < RANGE_CLOSE:
		return 1
	if _v(m, o, V_16) == 0x23 or _fl(m, f, 0xf) != 0:
		return 0
	var rec := m.u32(o + F_ATTACK)
	if rec == 0:
		return 0
	var first := float(m.s16(rec + A_FIRST))
	var clock := m.f32(o + F_CH1_CLOCK)
	if first <= clock:
		return 0
	var d := AiThink._add(first, -clock)
	var hit := false
	match key:
		0xf:
			hit = d <= RANGE_BANDS[0]
		0x10:
			hit = RANGE_BANDS[0] < d and d <= RANGE_BANDS[1]
		0x11:
			hit = RANGE_BANDS[1] < d
	if t.in_range(f) != 1:
		return 0
	return int(hit)


## FUN_00240ed0 (0x13 / 0x14; the own flag 3 clear) and FUN_00240d20 (0x15 / 0x16; the opponent's): the area words +4 and +8 of
## the side object (FUN_00251210's, AiThink.area: positive near an edge of flag 1, negative near one of flag 0) not both below
## 0.001, the distance within 3.2.  The word `major` (+8 for 0x13 / 0x14, +4 for 0x15 / 0x16) is above the other, `minor`, in size
## and positive (0x13 / 0x15) or negative (0x14 / 0x16); with `minor` below 0.001 the word `side_word` below 2.3 in size, else the
## two sizes differ by more than 0.3.
static func _area_side(t: AiThink, h: int, key: int, f: int, flag3: int, major: int, minor: int, side_word: int) -> int:
	var m := t.m
	var a := m.f32(h + major)
	var b := m.f32(h + minor)
	var eps := AiThink._bits(EPS)
	if absf(a) < eps and absf(b) < eps:
		return 0
	if flag3 == 1 or AiThink._bits(AREA_NEAR) < m.f32(f + F_DIST):
		return 0
	if not (absf(b) < absf(a)):
		return 0
	var plus := key == 0x13 or key == 0x15
	var sign_ok := 0.0 < a if plus else a < 0.0
	if absf(b) < eps:
		return int(sign_ok and absf(m.f32(h + side_word)) < AiThink._bits(AREA_SIDE))
	return int(sign_ok and AiThink._bits(AREA_SLACK) < absf(AiThink._add(absf(a), -absf(b))))


## FUN_00240090 (0x17 .. 0x1e, `base` 0x17) and FUN_00240218 (0x1f .. 0x26, 0x1f): a test of the pair, then the band: band 0
## the first key, 1 the third; the keys base + 4 .. base + 7 (FUN_0023fe50 on the opponent / on f) any band, by 0, 1, 2, 3.
static func _band_key(t: AiThink, f: int, key: int, base: int) -> int:
	var m := t.m
	var i := key - base
	var on: bool
	if i >= 4:
		var x := m.u32(f + F_OPP) if base == 0x17 else f
		on = _fl(m, x, 3) == 1 and _fl(m, x, 0xe) == 0                    # FUN_0023fe50
	elif i % 2 == 0:
		on = _recover_far(t, f) if base == 0x17 else _beaten(t, f, false)  # FUN_0023fe80 / FUN_0023fba0
	else:
		on = _recover_late(t, f) if base == 0x17 else _beaten(t, f, true)  # FUN_0023ff98 / FUN_0023fcf8
	if not on:
		return 0
	var b := band(t, 0.0, f)
	if i >= 4:
		return int(b == i - 4)
	if b > 1:
		return 0
	return int(i == i % 2 + 2 * b)


## FUN_0023fba0 (`late` false) / FUN_0023fcf8 (true): own flag 3; the frames ahead n (own flag 0xe clear: the opponent's stun
## less own frames left + 1; else the opponent's frames left + 1 less own stun); fcf8 counts own frames left on the opponent's
## script register (FUN_00250df0(opponent, own channel)), as the game does.  fba0: 1 when n < 0, fcf8: n > 0; and before that 1
## (fba0) with own flag 0xe and frames left clear and the opponent's flag 0xe set, (fcf8) with own flag 0xe set, no frames left
## and the opponent's flag 0xe clear.
static func _beaten(t: AiThink, f: int, late: bool) -> bool:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _fl(m, f, 3) != 1:
		return false
	var left := false
	if _live(m, f + F_CH1):
		left = 0 < frames(t, o if late else f, f + F_CH1) + 1
	var own_e := _fl(m, f, 0xe)
	if own_e == (1 if late else 0) and not left:
		if _fl(m, o, 0xe) == (0 if late else 1):
			return true
	if _v(m, f, V_2) != 3 and _v(m, o, V_2) != 3:
		return false
	if own_e == 0 and _fl(m, o, 0xe) == 0:
		return false
	var n: int
	if own_e == 0:
		n = _stun(m, o) - (frames(t, f, f + F_CH1) + 1)
	else:
		n = (frames(t, o, o + F_CH1) + 1) - _stun(m, f)
	return n > 0 if late else n < 0


## FUN_0023fe80: the opponent's flag 3; with its flag 0xe or frames left, own value 1 1 and own flag 0xe clear; else both channels
## live, the opponent's frames left 0, own frames left + 1 at most 0x10 and own value 1 2.
static func _recover_far(t: AiThink, f: int) -> bool:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _fl(m, o, 3) != 1:
		return false
	var left := _live(m, o + F_CH1) and 0 < frames(t, o, o + F_CH1) + 1
	if (_fl(m, o, 0xe) == 1 or left) and _v(m, f, V_1) == 1 and _fl(m, f, 0xe) == 0:
		return true
	if not _live(m, f + F_CH1) or not _live(m, o + F_CH1):
		return false
	var own := frames(t, f, f + F_CH1) + 1
	if frames(t, o, o + F_CH1) != 0 or own > FRAMES_FAR:
		return false
	return _v(m, f, V_1) == 2


## FUN_0023ff98: the opponent's flag 3 with its flag 0xe clear and no frames left; both channels live, the opponent's frames left
## 0 and own frames left + 1 above 0xf.
static func _recover_late(t: AiThink, f: int) -> bool:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _fl(m, o, 3) != 1:
		return false
	var left := _live(m, o + F_CH1) and 0 < frames(t, o, o + F_CH1) + 1
	if _fl(m, o, 0xe) != 0 or left:
		return false
	if not _live(m, f + F_CH1) or not _live(m, o + F_CH1):
		return false
	var own := frames(t, f, f + F_CH1) + 1
	if frames(t, o, o + F_CH1) != 0:
		return false
	return FRAMES_LATE < own


## FUN_0023f9a8 (0x3c / 0x3d): own flag 0x4c or 0x4d (0x4d below level 3: 0), own value 0x2c not 10: 0x3d in the bands 2 / 3,
## 0x3c in 0 / 1.
static func _hold(t: AiThink, f: int, key: int) -> int:
	var m := t.m
	if _fl(m, f, 0x4c) != 1 and _fl(m, f, 0x4d) != 1:
		return 0
	var lv := t.level(_brain(m, f))
	if _fl(m, f, 0x4d) == 1 and lv < 3:
		return 0
	if _v(m, f, V_2C) == 10:
		return 0
	var b := band(t, 0.0, f)
	return int(key == (0x3d if b >= 2 and b <= 3 else 0x3c))


## FUN_00241160 (0x3e .. 0x41): own value 0x29 0; own flag 5, or own value 0xa 1, 8 or in STAND; the opponent's flag 5 clear or
## its value 0xa 0 (own 8 skips own flag 5's test); then the band: 0x3e + band.
static func _thrown(t: AiThink, f: int, key: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _v(m, f, V_29) != 0:
		return 0
	if _fl(m, f, 5) != 1:
		var va := _v(m, f, V_A)
		if va != 1 and va != 8 and not STAND.has(va):
			return 0
	if _fl(m, o, 5) != 0 and _v(m, o, V_A) != 0:
		return 0
	return int(band(t, 0.0, f) == key - 0x3e)


## FUN_00241290 (0x42 .. 0x45): own value 0x29 0; own flag 5, or own value 0 5 with value 0xa 1, 8 or in STAND; the opponent's
## flag 5, or its value 0 5 with value 0xa 1, 8 or in STAND; then 0x42 + band.
static func _thrown_low(t: AiThink, f: int, key: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _v(m, f, V_29) != 0:
		return 0
	if _fl(m, f, 5) != 1 and not _standing(m, f):
		return 0
	if _fl(m, o, 5) != 1 and not _standing(m, o):
		return 0
	return int(band(t, 0.0, f) == key - 0x42)


## FUN_00241400 (0x46 .. 0x49): own value 0x29 0; own flag 5 or standing (as 0x42's), the opponent's value 2 1; then 0x46 + band.
static func _crouch(t: AiThink, f: int, key: int) -> int:
	var m := t.m
	var o := m.u32(f + F_OPP)
	if _v(m, f, V_29) != 0:
		return 0
	if _fl(m, f, 5) != 1 and not _standing(m, f):
		return 0
	if _v(m, o, V_2) != 1:
		return 0
	return int(band(t, 0.0, f) == key - 0x46)


## Value 0 5 with value 0xa 1, 8 or in STAND.
static func _standing(m: EeMem, x: int) -> bool:
	var va := _v(m, x, V_A)
	return _v(m, x, V_POSE) == 5 and (va == 1 or va == 8 or STAND.has(va))


## FUN_00241a28 (0x4a .. 0x69): FUN_00241648 with the key's frame window, then the band (the four groups of nine / nine / seven /
## seven keys: bands 0, 1, 2, 3); the band is read whatever the window says.
static func _gap_key(t: AiThink, f: int, key: int) -> int:
	var i := key - 0x4a
	var group := 0 if i < 9 else (1 if i < 0x12 else (2 if i < 0x19 else 3))
	var w: Array
	if group < 2:
		w = GAP_WINDOWS[i - 9 * group]
	else:
		w = GAP_WINDOWS[GAP_WINDOWS_FAR[i - 0x12 - 7 * (group - 2)]]
	var hit := _gap(t, f, w[0], w[1])
	var b := band(t, 0.0, f)
	return int(hit and b == group)


## FUN_00241648(f, lo, hi): the frame advantage n in [lo, hi].  In a hit exchange (own or the opponent's value 2 3, flag 0x22 or
## 0x39, and own or the opponent's flag 0xe): n = the opponent's stun less own frames left + 1 (own flag 0xe clear) or the
## opponent's frames left + 1 less own stun, only while the nearer of the two is below 6 and the counted channel is live; then a
## draw sc3_ai_rand(2s + 1) - s by the level (GAP_SPREAD), with own flag 2 and |n| <= 12 a draw of 0 / -5, and -3 more against an
## opponent's value 0x2a 0x1a with an attack pending, or when n is 0 and own value 9 0.  Otherwise n = -3 with own flag 0xa (not
## resource 5) or that pending attack.  Then neither flag 3, neither flag 0x20 and own value 0x10 0.
static func _gap(t: AiThink, f: int, lo: int, hi: int) -> bool:
	var m := t.m
	var o := m.u32(f + F_OPP)
	var exchange := true
	if not (_v(m, f, V_2) == 3 or _fl(m, f, 0x22) != 0 or _fl(m, f, 0x39) != 0 or _v(m, o, V_2) == 3
			or _fl(m, o, 0x22) != 0):
		exchange = _fl(m, o, 0x39) != 0
	var own_e := _fl(m, f, 0xe)
	if own_e == 0 and _fl(m, o, 0xe) == 0:
		exchange = false
	var n := 0
	if exchange:
		var ch := f + F_CH1
		var mine: int
		var theirs: int
		if own_e == 0:
			mine = frames(t, f, f + F_CH1) + 1
			theirs = _stun(m, o)
			n = theirs - mine
		else:
			mine = frames(t, o, o + F_CH1) + 1
			theirs = _stun(m, f)
			n = mine - theirs
			ch = o + F_CH1
		var near := false
		if _live(m, ch):
			near = theirs < GAP_NEAR if theirs < mine else mine < GAP_NEAR
		if not near:
			return false
		var lv := t.level(_brain(m, f))
		var s: int = GAP_SPREAD[lv] if lv < GAP_SPREAD.size() else 0
		n += t.vm.rng.ai_rand(s * 2 + 1) - s
		if _fl(m, f, 2) == 1 and n >= -GAP_WIDE and n <= GAP_WIDE:
			n -= GAP_KICK * t.vm.rng.ai_rand(2)
		if _v(m, o, V_2A) == 0x1a and _pending_attack(t, o):
			n += GAP_PENDING
		elif n == 0 and _v(m, f, V_9) == 0:
			n += GAP_PENDING
	else:
		if _fl(m, f, 0xa) != 0 and m.s16(f + F_RESOURCE) != GAP_RESOURCE:
			n = GAP_PENDING
			exchange = true
		if _v(m, o, V_2A) == 0x1a and _pending_attack(t, o):
			n = GAP_PENDING
			exchange = true
		if not exchange:
			return false
	if _fl(m, f, 3) != 0 or _fl(m, o, 3) != 0 or _fl(m, f, 0x20) != 0 or _fl(m, o, 0x20) != 0:
		return false
	return _v(m, f, V_10) == 0 and lo <= n and n <= hi


## x's pending motion (+0x474) has an attack (its motion record's word +0x3c not -1).
static func _pending_attack(t: AiThink, x: int) -> bool:
	var id := t.m.s16(x + F_PENDING)
	if id == -1:
		return false
	var rec := t.vm.record(x, id)
	return rec != 0 and t.m.s32(rec + R_ATTACK) != -1


## ================================================================================================ the fight tick's words

## FUN_00242940(0x452910) (sc3_phase2_fight's first tick): both sides' flag 0x23 timers and their motion words, the flag 4 timers
## and the move memory (FUN_00242b70) cleared.
static func reset(ai: AiBrain) -> void:
	var m := ai.m
	for s in 2:
		m.w32(TIMERS + s * TIMER_SIZE, 0)
		m.w16(TIMERS + s * TIMER_SIZE + 4, 0)
		m.w16(TIMERS + s * TIMER_SIZE + 6, 0)
		m.w32(TIMERS_4 + s * TIMER_SIZE, 0)
	ai.clear_move_memory()


## FUN_00242978(0x452910), each fight tick while FUN_001997d0(0x419754) is 0 (always in the arcade): FUN_00242840 (each fighter's flag 0x23 frames within one
## motion: 0 without an attack record, restarted on a new channel-1 motion, + the step while the flag is set), FUN_002428e8 (the
## flag 4 frames) and FUN_00242bd8 (the move memory: each side remembers its opponent's motions that raised its flag 0x22 (+5),
## 0x39 (+2) or 0x23 (+1) with an attack record and a live channel 1: the stamp, the count, value 0x16; a new motion replaces the
## entry with the oldest stamp, at count 1).
static func tick(ai: AiBrain) -> void:
	var m := ai.m
	var step := ai.vm.tick()
	for s in 2:
		var f := m.u32(AiBrain.FIGHTERS + 4 * s)
		var p := TIMERS + m.s8(f + F_SIDE) * TIMER_SIZE
		if m.u32(f + F_ATTACK) == 0:
			m.wf(p, 0.0)
			continue
		var mo := m.s16(f + F_CH1_MOTION)
		if m.s16(p + 6) != mo:
			m.w16(p + 4, m.u16(p + 6))
			m.w16(p + 6, mo)
			m.wf(p, 0.0)
		if _fl(m, f, 0x23) == 1:
			m.wf(p, AiThink._add(m.f32(p), step))
	for s in 2:
		var f := m.u32(AiBrain.FIGHTERS + 4 * s)
		var q := TIMERS_4 + s * TIMER_SIZE
		m.wf(q, AiThink._add(m.f32(q), step) if _fl(m, f, 4) == 1 else 0.0)
	_moves(ai)


## FUN_00242bd8(0x452930).
static func _moves(ai: AiBrain) -> void:
	var m := ai.m
	var mm := AiBrain.MOVE_MEMORY
	var stamp := m.u32(MotionVM.g(AiVm.VSYNC))
	for s in 2:
		var o := m.u32(m.u32(AiBrain.FIGHTERS + 4 * s) + F_OPP)
		var base := mm + s * AiThink.MOVES_PER_SIDE
		if m.u32(o + F_ATTACK) != 0 and _live(m, o + F_CH1):
			var add := 0
			if _fl(m, o, 0x22) == 1 and m.u32(mm + MOVES_LAST + 4 * s) == 0:
				add = 5
			if _fl(m, o, 0x39) == 1 and m.u32(mm + MOVES_LAST_39 + 4 * s) == 0:
				add = 2
			if _fl(m, o, 0x23) == 1 and m.u32(mm + MOVES_LAST_23 + 4 * s) == 0:
				add = 1
			if add != 0:
				var mo := m.s16(o + F_CH1_MOTION)
				var found := false
				for i in AiThink.MOVES:
					var e := base + i * 0xc
					if m.s16(e + 4) == mo:
						m.w32(e, stamp)
						m.w16(e + 6, m.u16(e + 6) + add)
						m.w32(e + 8, _v(m, o, V_16))
						found = true
						break
				if not found:
					var oldest := 0
					var least := 0xffffffff
					for i in AiThink.MOVES:
						var w := m.u32(base + i * 0xc)
						if w < least:
							least = w
							oldest = i
					var e := base + oldest * 0xc
					m.w32(e, stamp)
					m.w16(e + 6, 1)
					m.w16(e + 4, mo)
					m.w32(e + 8, _v(m, o, V_16))
		m.w32(mm + MOVES_LAST + 4 * s, _fl(m, o, 0x22))
		m.w32(mm + MOVES_LAST_39 + 4 * s, _fl(m, o, 0x39))
		m.w32(mm + MOVES_LAST_23 + 4 * s, _fl(m, o, 0x23))
