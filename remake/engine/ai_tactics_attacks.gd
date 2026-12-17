class_name AiTacticsAttacks
extends RefCounted
## The attack tactics, actions 0x3e .. 0x43 (docs/07-fighter-state-and-move-system.md 1.13; B03): the start functions of the
## table 0x4d0be0 and the updates of FUN_0024f1e0.  0x3e .. 0x40 count `+0x1594` frames before they act; 0x41 .. 0x43 keep a
## branch `+0x1592` under `+0x1590`, and 0x41 / 0x42 redraw their moves every `+0x1596` frames of the count `+0x1594`.
##
## A command picked inside a tactic (FUN_002436d8) runs from the next step on: `+0x1658` = 1 and the update returns
## FUN_00244c70 of `+0x166c`.

const B_S := AiTacticsMoves.B_S                  # +0x1548: the tactic's state (a request bit in 0x41 / 0x42)
const B_SUB := AiTacticsMoves.B_SUB              # +0x154c
const B_PHASE := AiTacticsMoves.B_PHASE          # +0x1550
const B_WORD := AiTacticsMoves.B_WORD            # +0x1554: the directions the tactic holds
const B_ARG := AiTacticsMoves.B_ARG              # +0x166c: the command to run
const B_ENDING := 0x1588                         # u16: 0x41 / 0x42 end at the next step that may
const B_MODE := 0x1590                           # u16: 0x3e 1 answer; 0x41 / 0x42 3, 0x43 2 once a branch is drawn
const B_BRANCH := 0x1592                         # u16: the branch (0x3e / 0x3f: 10 = the command 0xc late)
const B_LEFT := 0x1594                           # u16: the frames to act (0x3e .. 0x40) / to the next redraw
const B_EVERY := 0x1596                          # u16: the redraw period

const F_VALUES := AiTactics.F_VALUES
const F_FLAGS := AiTactics.F_FLAGS
const F_V0 := F_VALUES
const F_V1 := F_VALUES + 2 * 1
const F_V3 := F_VALUES + 2 * 3
const F_V16 := AiTactics.F_STANCE25
const F_V2A := AiTactics.F_V2A
const F_V2C := AiTactics.F_V2C
const F_FLAG_2 := AiTactics.F_FLAG_2
const F_FLAG_3 := F_FLAGS + 3
const F_FLAG_4 := F_FLAGS + 4
const F_FLAG_E := AiTactics.F_FLAG_E
const F_FLAG_20 := F_FLAGS + 0x20
const F_FLAG_21 := F_FLAGS + 0x21
const F_FLAG_22 := F_FLAGS + 0x22
const F_FLAG_23 := F_FLAGS + 0x23
const F_FLAG_39 := F_FLAGS + 0x39
const F_FLAG_1_PREV := AiTacticsMoves.F_FLAG_1_PREV
const F_PAD := 0x22d8                            # u32: the fighter's pad word
const F_CLOCK := 0x28                            # f32: channel 0's clock
const F_STUN_E := 0x3a48                         # f32: 0x41's start times the attack against it while flag 0xe is set
const F_ATTACK := AiTacticsMoves.F_ATTACK
const F_CH1 := AiThink.F_CH1
const F_CH1_MOTION := AiThink.F_CH1_MOTION
const F_CH1_CLOCK := AiThink.F_CH1_CLOCK
const F_CH1_RATE := AiTacticsMoves.F_CH1_RATE
const F_CHAR := AiThink.F_CHAR
const F_RESOURCE := AiThink.F_RESOURCE
const F_DIST := AiThink.F_DIST
const F_BEARING := AiThink.F_BEARING
const REC_ACTIVE := AiTacticsMoves.REC_ACTIVE

const COMMAND_CLOSE := 0xc                       # the command the tactics close in with
const COMMAND_STRIKE := AiTacticsMoves.COMMAND_STRIKE   # 0x1b, on the key 0x2f
const COMMAND_PUNISH := 0x11                     # on the opponent's flag 0x23 / 0x39
const ACTION_SEEN := 0x25                        # 0x43's branch 6 starts it ...
const KEY_SEEN := 0x72                           # ... as on the key 0x72

# [span bits, base]: the deadline is cos(draw) x span + base (0x3e doubles it; 0x40 takes it off at the low levels)
const WAIT := {0x3e: [0x413fffff, 40.0], 0x3f: [0x410fffff, 30.0], 0x40: [0x4157ffff, 45.0], 0x41: [0x428fffff, 360.0],
		0x42: [0x428fffff, 360.0], 0x43: [0x410fffff, 30.0]}
# the count `+0x1594` by the level: [draw's range, plus] (0x4d1240 / 0x4d12a0; 0x3f's 0x4d1260)
const COUNT := [[0x41, 0x23], [0x3a, 0x19], [0x14, 10], [10, 8], [7, 7], [6, 6], [3, 4]]
const COUNT_3F := [[0x23, 0x19], [0x26, 0x16], [0x14, 10], [10, 8], [7, 7], [6, 6], [3, 4]]
# 0x3e against the opponent's value 0x16 0x24 .. 0x28: below this draw it answers, by the level (from level 4 always)
const ANSWER_3E := [0x3ca3d70a, 0x3d4ccccc, 0x3ecccccc, 0x3f333333]
# 0x41 / 0x42's period and first count by the level: [draw's range, plus, the first count's scale bits, plus]
const PERIOD := [[0xf, 0xf, 0x40000000, 0xb], [5, 9, 0x3fc00000, 8], [4, 8, 0x3f999999, 7], [4, 7, 0x3f800000, 7],
		[4, 6, 0x3f800000, 6], [3, 4, 0x3f800000, 6]]
# 0x41 / 0x42's chance of a change by the level (0x4d1390 / 0x4d1460)
const CHANCE := [0x3f000000, 0x3f199999, 0x3f333333, 0x3f399999, 0x3f400000, 0x3f4ccccc, 0x3f7ae147]
# 0x41 with the pad bit 0x40 held at the start: below this draw it holds on, by the level (from level 5 always)
const HOLD_41 := [0x3dcccccc, 0x3e999999, 0x3f000000, 0x3f333333, 0x3f666666]
const PAD_HELD := 0x40
# the branches drawn at the effective levels 1 and 2 (0x41: 0x4d1420 / 0x4d1440, 0x42: 0x4d1350 / 0x4d1370)
const BRANCH_LOW_1 := [3, 3, 4, 6, 2]
const BRANCH_41_2 := [3, 3, 4, 2]
const BRANCH_42_2 := [3, 3, 4, 6]
# 0x43's branches at the levels 1 and 2 (0x4d12c0) and from 3 (0x4d12e0)
const BRANCH_43_1 := [9, 8, 7]
const BRANCH_43_2 := [9, 8, 7, 7, 9, 3, 2]
const BRANCH_43_3 := [5, 3, 2, 1, 0]
# the sensors on the opponent that pick the branch, in their order: [sensor, branch]
const SENSED := [[0x15, 4], [0x16, 3], [0x18, 4], [0x19, 3]]
# 0x41 / 0x42's answers (branch 7) by the sensors: [sensor, request]
const ANSWERED := [[0x15, 0x2000], [0x16, 0x4000], [0x18, 0x4000], [0x19, 0x2000]]


## The start function of `action`; false when it is none of these.
static func start(t: AiThink, b: int, action: int) -> bool:
	match action:
		0x3e:
			_start_3e(t, b)
		0x3f:
			_start_3f(t, b)
		0x40:
			_start_40(t, b)
		0x41:
			_start_41(t, b)
		0x42:
			_start_42(t, b)
		0x43:
			_start_43(t, b)
		_:
			return false
	return true


## The update of `action`: its return, or AiTactics.NOT_PORTED.
static func update(t: AiThink, b: int, action: int) -> int:
	match action:
		0x3e:
			return _update_3e(t, b)
		0x3f:
			return _update_3f(t, b)
		0x40:
			return _update_40(t, b)
		0x41:
			return _update_41(t, b)
		0x42:
			return _update_42(t, b)
		0x43:
			return _update_43(t, b)
	return AiTactics.NOT_PORTED


## ================================================================================================ the shared steps

static func _own(t: AiThink, b: int) -> int:
	return t.m.u32(b + AiThink.B_FIGHTER)


static func _opp(t: AiThink, b: int) -> int:
	return t.m.u32(b + AiThink.B_OPPONENT)


static func _draw(t: AiThink) -> float:
	return t.vm.rng.ai_float()


## A draw below the float `bits`.
static func _below(t: AiThink, bits: int) -> bool:
	return t.vm.rng.ai_float() < AiThink._bits(bits)


static func _deadline(t: AiThink, action: int) -> float:
	var w: Array = WAIT[action]
	var c := VuTrig.cos_t(_draw(t))
	return AiThink._add(AiThink._mul(c, AiThink._bits(w[0])), w[1])


## The level's count of `table`: sc3_ai_rand(range) + plus.
static func _count(t: AiThink, b: int, table: Array) -> int:
	var lv := t.level(b)
	var e: Array = table[lv if lv >= 0 and lv < table.size() else table.size() - 1]
	return t.vm.rng.ai_rand(e[0]) + e[1]


## min(top, (level - base) x 0.1 + plus), the level read here.
static func _ramp(t: AiThink, b: int, base: int, plus: int, top: int) -> float:
	var x := AiThink._mul(float(t.level(b) - base), AiThink._bits(0x3dcccccc))
	return minf(AiThink._bits(top), AiThink._add(x, AiThink._bits(plus)))


## Whether sensor `idx` holds for the fighter `f`.
static func _sense(t: AiThink, b: int, f: int, idx: int) -> bool:
	return t.cmd.query(b, f, idx) != 0


## The branch by the opponent's sensors 0x15 / 0x16 / 0x18 / 0x19, each in turn.
static func _sensed(t: AiThink, b: int) -> void:
	for s in SENSED:
		if _sense(t, b, _opp(t, b), s[0]):
			t.m.w16(b + B_BRANCH, s[1])


## The frames to the end of the fighter's attack: the record's frame `+0x36` less its clock, 0 without a record.
static func _left_of(t: AiThink, o: int) -> float:
	var rec := t.m.u32(o + F_ATTACK)
	if rec == 0:
		return 0.0
	return float(t.m.s16(rec + REC_ACTIVE) - AiThink._cvt_w(t.m.f32(o + F_CH1_CLOCK)))


## `ahead` stretched by a draw while the channel runs slower than 1: ahead + ahead / rate x 0.5 x draw.
static func _slowed(t: AiThink, o: int, ahead: float) -> float:
	if not (t.m.f32(o + F_CH1_RATE) < 1.0):
		return ahead
	var r := _draw(t)
	var x := AiThink._mul(ahead, AiThink._div(1.0, t.m.f32(o + F_CH1_RATE)))
	return AiThink._add(ahead, AiThink._mul(AiThink._mul(x, 0.5), r))


## 0x41's test of a fighter free to close in: flags 3, 4 and 0x20 clear, value 0 not 0xc, value 1 not 0xb / 0xc.
static func _calm(t: AiThink, f: int) -> bool:
	var m := t.m
	if m.u8(f + F_FLAG_3) == 1 or m.u8(f + F_FLAG_4) == 1 or m.u8(f + F_FLAG_20) == 1:
		return false
	return m.u16(f + F_V0) != 0xc and m.u16(f + F_V1) != 0xc and m.u16(f + F_V1) != 0xb


## The command `a` picked, started with the argument `arg` (FUN_002436d8, FUN_00243320, `+0x1658` = 1, FUN_00244b70).
static func _commit(t: AiThink, b: int, a: int, arg := -1) -> bool:
	if not AiTacticsMoves._pick(t, b, a, 1):
		return false
	t.tactic_id(b, a, arg)
	return true


static func _hold(t: AiThink, b: int, dirs: int, request: int) -> void:
	t.m.w32(b + AiThink.B_DIRS, dirs)
	t.m.w32(b + AiThink.B_REQUEST, request)


## ================================================================================================ 0x3e, 0x3f, 0x40

## FUN_0024a950: the gate, the deadline, the side; against value 0x16 0x24 .. 0x28 whether to answer (`+0x1590`); the count
## (3 less with flag 0xe, 6 less with flag 4), and from level 2 whether the command 0xc comes late (`+0x1592` 10).
static func _start_3e(t: AiThink, b: int) -> void:
	var m := t.m
	AiTacticsMoves._clear_gate(t, b)
	var wait := _deadline(t, 0x3e)
	m.wf(b + AiTactics.B_DEADLINE, AiThink._add(wait, wait))
	m.w32(b + B_WORD, AiTacticsMoves._step_word(AiTacticsMoves.side_open(t, b)))
	m.w32(b + B_PHASE, 0)
	var lv := t.level(b)
	m.w16(b + B_MODE, 0)
	var o := _opp(t, b)
	var v := m.u16(o + F_V16)
	if v >= 0x24 and v < 0x29:
		if lv < 0 or lv >= ANSWER_3E.size() or _below(t, ANSWER_3E[lv]):
			m.w16(b + B_MODE, 1)
	var own := _own(t, b)
	var count := _count(t, b, COUNT)
	if m.u8(own + F_FLAG_E) != 0:
		count -= 3
	if m.u8(own + F_FLAG_4) != 0:
		count -= 6
	m.w16(b + B_LEFT, count & 0xffff)
	m.w16(b + B_BRANCH, 0)
	if lv >= 2:
		var r := _draw(t)
		var x := AiThink._add(AiThink._mul(float(lv - 2), AiThink._bits(0x3dcccccc)), AiThink._bits(0x3e4ccccc))
		if r < minf(0.5, x):
			m.w16(b + B_BRANCH, 10)
	if m.u16(o + F_V16) == 0x20 or m.u16(o + F_V2A) == 0x1b:
		m.w16(b + B_BRANCH, 0)
	m.w32(b + B_ARG, 0)
	m.w32(b + AiThink.B_SECOND, 0)


## FUN_0024b068: waits the count out (it ends without sensor 0x1f on the opponent but for Yoshimitsu's motions 0x161 / 0x15b
## and Ivy's 0x177 / 0x192 / 0x18e); an answer (`+0x1590` 1) runs against value 0x16 0x24 / 0x27, else the held side with
## the command 0xc from level 1 and 0x1b on the key 0x2f.
static func _update_3e(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, m.u16(b + B_ARG))
	var o := _opp(t, b)
	var mo := m.s16(o + F_CH1_MOTION)
	var long_move: bool = m.s16(o + F_CHAR) == 0xf and (mo == 0x161 or mo == 0x15b)
	var no_strike: bool = m.s16(o + F_CHAR) == 0xb and (mo == 0x177 or mo == 0x192 or mo == 0x18e)
	if not _sense(t, b, o, 0x1f) and not long_move and not no_strike:
		AiTactics.finish(t, b)
		return 0
	AiTactics.add_time(t, b)
	if AiTacticsMoves._time(t, b) < float(m.u16(b + B_LEFT)):
		return 0
	var v := m.u16(o + F_V16)
	if m.u16(b + B_MODE) == 1 and (v == 0x24 or v == 0x27):
		if _answer_3e(t, b):
			return 1
	elif _close_3e(t, b, no_strike):
		return 1
	if (AiTacticsMoves._past(t, b) and m.u32(b + AiThink.B_END_A) == 0) or t.timed(b, 2) != 0:
		AiTactics.finish(t, b)
	return 0


## 0x3e's answer: far from the attack's end the side step 4, else by the distance and the clock; the command 0xc timed to the
## frames left.  True when the command was picked.
static func _answer_3e(t: AiThink, b: int) -> bool:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	m.w32(b + B_S, 0)
	var ahead := _left_of(t, o)
	if 32.0 < ahead:
		if m.u8(own + F_FLAG_3) == 0 and m.u8(own + F_FLAG_20) == 0 and m.u8(own + F_FLAG_4) == 0:
			m.w32(b + B_S, 0xb)
			_hold(t, b, 4, 0)
			m.w32(b + AiThink.B_SECOND, 0)
	else:
		var r := _draw(t)
		var x := AiThink._mul(AiThink._mul(r, AiThink._add(6.0, -float(t.level(b)))), 5.0)
		ahead = AiThink._add(ahead, maxf(0.0, x))
		if 4.5 < m.f32(own + F_DIST):
			m.w32(b + B_S, 0xb)
			_hold(t, b, 4, 0)
			m.w32(b + AiThink.B_SECOND, 0)
		if m.f32(own + F_DIST) < 4.0 and ahead < 28.0 and m.f32(o + F_CLOCK) < 64.0:
			m.w32(b + B_S, 0xb)
			_hold(t, b, 0, 0x10)
			m.w32(b + AiThink.B_SECOND, 1)
		if m.u8(own + F_FLAG_3) != 0:
			m.w32(b + B_S, 0)
			_hold(t, b, 0, 0)
			m.w32(b + AiThink.B_SECOND, 0)
	if m.u32(b + AiThink.B_DIRS) == 4:
		if AiThink._add(m.f32(b + AiTactics.B_DEADLINE), -4.0) < AiTacticsMoves._time(t, b):
			m.w32(b + AiThink.B_DIRS, 0)
	if AiEvents.band(t, 0.0, own) < 2 and m.u8(own + F_FLAG_4) != 0 and m.u8(own + F_FLAG_E) == 0:
		var r := _draw(t)
		var x := AiThink._mul(float(t.level(b) - 3), AiThink._bits(0x3c23d70a))
		if r < AiThink._add(x, AiThink._bits(0x3c23d70a)):
			m.w32(b + B_S, 0xa)
	if m.u32(b + B_S) == 0xa:
		m.w32(b + B_ARG, COMMAND_CLOSE)
		if _commit(t, b, COMMAND_CLOSE, AiThink._cvt_w(ahead)):
			_hold(t, b, 0, 0)
			return true
	return false


## 0x3e without an answer: the held side (from the second step on); from level 1 the command 0xc, run once the opponent's
## bearing is past 0.15 turns or, late (`+0x1592` 10), with more than 16 frames left; else on the key 0x2f the command 0x1b.
static func _close_3e(t: AiThink, b: int, no_strike: bool) -> bool:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	if m.u32(b + B_PHASE) == 0:
		m.w32(b + AiThink.B_DIRS, 0)
		m.w32(b + B_PHASE, 1)
	else:
		m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	if t.level(b) > 0:
		m.w32(b + B_ARG, COMMAND_CLOSE)
		if (AiTactics.pick_command(t, b, COMMAND_CLOSE) and m.u32(o + F_ATTACK) != 0
				and AiEvents._live(m, o + F_CH1)):
			var ahead := _slowed(t, o, _left_of(t, o))
			if 30.0 < ahead and AiTacticsMoves._time(t, b) == float(m.u16(b + B_LEFT) + 0x32) and t.level(b) >= 4:
				var r := _draw(t)
				if r < _ramp(t, b, 4, 0x3dcccccc, 0x3e4ccccc):
					m.w16(b + B_BRANCH, 10)
			if (AiThink._bits(0x3e199999) < absf(m.f32(o + F_BEARING))
					or (16.0 < ahead and m.u16(b + B_BRANCH) == 10)):
				t.tactic_id(b, COMMAND_CLOSE, AiThink._cvt_w(maxf(ahead, 14.0)))
				m.w32(b + AiThink.B_END_A, 1)
				m.w32(b + AiThink.B_DIRS, 0)
				m.w32(b + AiThink.B_START_A, 0)
				m.w32(b + AiThink.B_SECOND, 0)
				return true
	if t.event(b, AiTacticsMoves.KEY_GRAB_WAIT) != 0 and m.u32(b + AiThink.B_END_A) == 0 and not no_strike:
		m.w32(b + B_ARG, COMMAND_STRIKE)
		return _commit(t, b, COMMAND_STRIKE)
	return false


## FUN_0024ac48: the deadline, the state 0x18 against a record with the bits 0x41 and sensor 0x10, the side away
## (FUN_002309a0), the request 0x80; the count (3 less with flag 0xe), and from level 2 whether `+0x1592` is 10.
static func _start_3f(t: AiThink, b: int) -> void:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	m.wf(b + AiTactics.B_DEADLINE, _deadline(t, 0x3f))
	m.w32(b + B_S, 0)
	var rec := m.u32(o + F_ATTACK)
	if rec != 0 and m.u16(rec + 0x32) & 0x41 == 0x41 and _sense(t, b, o, 0x10):
		m.w32(b + B_S, 0x18)
	m.w32(b + B_WORD, AiTacticsMoves._step_word(AiTactics.side_step(t, b)))
	m.w32(b + B_SUB, 0)
	m.w32(b + AiThink.B_REQUEST, 0x80)
	m.w32(b + AiThink.B_SECOND, 0)
	var count := _count(t, b, COUNT_3F)
	if m.u8(own + F_FLAG_E) != 0:
		count -= 3
	m.w16(b + B_LEFT, count & 0xffff)
	m.w16(b + B_BRANCH, 0)
	if t.level(b) >= 2:
		var r := _draw(t)
		if r < _ramp(t, b, 2, 0x3e4ccccc, 0x3f000000):
			m.w16(b + B_BRANCH, 10)


## FUN_0024ae48: ends without sensor 0x1f, past the deadline, held or on the opponent's flag 0x23.  Past the count: the
## state 1 holds the request 0x80, 0 runs a picked command first, 0x18 waits for the attack's last 20 frames, walking the
## held side meanwhile.  (Its command 0x10 on the flags 0x39 and 0x23 together cannot happen: 0x23 has ended it.)
static func _update_3f(t: AiThink, b: int) -> int:
	var m := t.m
	var o := _opp(t, b)
	if not _sense(t, b, o, 0x1f):
		AiTactics.finish(t, b)
		return 0
	AiTactics.add_time(t, b)
	if AiTacticsMoves._past(t, b) or t.timed(b, -1) != 0 or m.u8(o + F_FLAG_23) == 1:
		AiTactics.finish(t, b)
		return 0
	if AiTacticsMoves._time(t, b) < float(m.u16(b + B_LEFT)):
		return 0
	var s := m.s32(b + B_S)
	if s == 1:
		m.w32(b + AiThink.B_REQUEST, 0x80)
	elif s == 0:
		if m.u32(b + AiThink.B_END_A) != 0:
			return AiTactics.command(t, b, m.u16(b + B_ARG))
		m.w32(b + AiThink.B_REQUEST, 0x80)
	elif s == 0x18:
		var rec := m.u32(o + F_ATTACK)
		if (rec != 0 and AiEvents._live(m, o + F_CH1)
				and m.s16(rec + REC_ACTIVE) - AiThink._cvt_w(m.f32(o + F_CH1_CLOCK)) < 0x14):
			m.w32(b + B_S, 1)
			m.w32(b + AiThink.B_REQUEST, 0x80)
		else:
			m.w32(b + AiThink.B_REQUEST, 0)
			m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	return 0


## FUN_0024b758: the gate; by the level whether to run the command 0xc at once (state 0xa) or to walk (0xb, the side 8, at
## the low levels often none with a deadline 30 shorter); the count (3 less with flag 0xe, 6 less with flag 4); against value
## 3 8 the deadline 120.
static func _start_40(t: AiThink, b: int) -> void:
	var m := t.m
	AiTacticsMoves._clear_gate(t, b)
	var wait := _deadline(t, 0x40)
	var lv := t.level(b)
	var own := _own(t, b)
	var dist := m.f32(own + F_DIST)
	var low := t.event(b, 0x15) != 0 or t.event(b, 0x16) != 0
	var strike := false
	var side := -1                                     # the word to write, none below 0
	var still := false
	match lv:
		0:
			if _below(t, 0x3dcccccc):
				side = 8
			else:
				still = true
		1:
			var v := t.vm.rng.ai_rand(10)
			if v == 1:
				strike = true
			elif v > 0 and v < 5:
				side = 8
			else:
				still = true
		2, 3, 4:
			var near := true
			if lv == 2:
				near = t.vm.rng.ai_rand(4) == 1
				if not near:
					strike = low
					side = -1 if low else 8
			elif lv == 3:
				near = t.vm.rng.ai_rand(2) == 1
				if not near:
					side = 8
			if near:
				if dist < AiThink._bits(0x402ccccc) or low:
					strike = true
				else:
					side = 8
	if still:
		m.w32(b + B_WORD, 0)
		wait = AiThink._add(wait, -30.0)
	elif side >= 0:
		m.w32(b + B_WORD, side)
	m.w32(b + B_S, 0xa if strike else 0xb)
	var count := _count(t, b, COUNT)
	if m.u8(own + F_FLAG_E) != 0:
		count -= 3
	if m.u8(own + F_FLAG_4) != 0:
		count -= 6
	m.w16(b + B_LEFT, count & 0xffff)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_ARG, 0)
	m.w32(b + AiTacticsMoves.B_BAND, AiEvents.band(t, 0.0, own))
	if m.u16(_opp(t, b) + F_V3) == 8:
		wait = 120.0
	m.wf(b + AiTactics.B_DEADLINE, wait)


## FUN_0024ba60: lasts while the key 3 answers 4 (or Mitsurugi's motion 0x172 runs).  Past the count the command 0xc in the
## state 0xa (else the side step 4 past 1.8 metres) or the held side in 0xb, but not with flag 3; it ends past the deadline,
## held, or on the opponent's flag 0x23.  In the band 3 the held side is dropped.
static func _update_40(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	t.event(b, 3)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, m.u16(b + B_ARG))
	var o := _opp(t, b)
	var own := _own(t, b)
	var stays := m.s16(o + F_CHAR) == 1 and m.s16(o + F_CH1_MOTION) == 0x172
	if t.event(b, 3) != 4 and not stays:
		AiTactics.finish(t, b)
		return 0
	AiTactics.add_time(t, b)
	if AiTacticsMoves._time(t, b) < float(m.u16(b + B_LEFT)):
		return 0
	var busy := m.u8(own + F_FLAG_3) != 0
	var dist := m.f32(own + F_DIST)
	if m.u32(b + B_S) == 0xa and not busy:
		m.w32(b + AiThink.B_DIRS, 0)
		m.w32(b + B_ARG, COMMAND_CLOSE)
		if _commit(t, b, COMMAND_CLOSE):
			return 0
		if AiThink._bits(0x3fe66666) < dist:
			m.w32(b + AiThink.B_DIRS, 4)
	if not busy and m.u32(b + B_S) == 0xb:
		m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	var band := AiEvents.band(t, 0.0, own)
	var over := t.timed(b, -1) != 0
	if m.u8(o + F_FLAG_23) == 1 and t.in_range(own) != 1:
		over = true
	if (AiTacticsMoves._past(t, b) or over or m.u8(o + F_FLAG_23) == 1) and not stays:
		AiTactics.finish(t, b)
		return 0
	if band == 3:
		m.w32(b + B_WORD, 0)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	return 0


## ================================================================================================ 0x41, 0x42: the parts

## 0x41's and 0x42's period `+0x1596` by the level and the first count `+0x1594`: a draw's share of it, scaled, plus.  From
## level 6 both are 1.
static func _start_period(t: AiThink, b: int) -> void:
	var m := t.m
	var lv := t.level(b)
	if lv < 0 or lv >= PERIOD.size():
		m.w16(b + B_LEFT, 1)
		m.w16(b + B_EVERY, 1)
		return
	var e: Array = PERIOD[lv]
	var every: int = (t.vm.rng.ai_rand(e[0]) + e[1]) & 0xffff
	m.w16(b + B_EVERY, every)
	var r := _draw(t)
	var share := AiThink._mul(AiThink._mul(float(every), r), AiThink._bits(e[2]))
	m.w16(b + B_LEFT, (AiThink._cvt_w(share) + int(e[3])) & 0xffff)


## The effective level of the branch draw: the level, one up on a draw of 100 below FUN_0022f240's weight; `+0x1590` and
## `+0x1592` cleared.
static func _start_level(t: AiThink, b: int) -> int:
	var lv := t.level(b)
	var w := t.fallback_seen(b, 0)
	if t.vm.rng.ai_rand(100) < w:
		lv += 1
	t.m.w16(b + B_MODE, 0)
	t.m.w16(b + B_BRANCH, 0)
	return lv


## The branch at the effective levels 0 .. 2: below the level's chance (0.1, 0.5, 0.7) `+0x1590` = 3 and a drawn branch.
## False when the chance failed.
static func _low_branch(t: AiThink, b: int, lv: int, table_2: Array) -> bool:
	var m := t.m
	if not _below(t, 0x3dcccccc if lv == 0 else (0x3f000000 if lv == 1 else 0x3f333333)):
		return false
	m.w16(b + B_MODE, 3)
	if lv == 0:
		var v := t.vm.rng.ai_rand(3)
		m.w16(b + B_BRANCH, 6 if v == 2 else 3)
		return true
	var table: Array = BRANCH_LOW_1 if lv == 1 else table_2
	m.w16(b + B_BRANCH, table[t.vm.rng.ai_rand(table.size())])
	return true


## `r` x 100 below FUN_0022f240's weight / 4: the answer (branch 7) instead.
static func _seen_enough(t: AiThink, b: int) -> bool:
	var r := AiThink._mul(_draw(t), 100.0)
	return r < AiThink._mul(float(t.fallback_seen(b, 0)), 0.25)


## FUN_0024d928: the deadline; whether to hold on (the state 4, request 0x40: after the states 4 / 1, with flag 0xe, or on
## the pad bit 0x40 by the level); the frames left of the attack (stretched while it runs slow) against the own `+0x3a48`
## under flag 0xe (within 10 frames the tactic only reacts, and ends at once inside the attack's first 5); the side; the
## period; the branch by the effective level.
static func _start_41(t: AiThink, b: int) -> void:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	m.wf(b + AiTactics.B_DEADLINE, _deadline(t, 0x41))
	var on := m.u32(b + B_S) == 4 or m.u32(b + B_S) == 1 or m.u8(own + F_FLAG_E) != 0
	if m.u32(own + F_PAD) & PAD_HELD != 0:
		var lv := t.level(b)
		if lv < 0 or lv >= HOLD_41.size() or _below(t, HOLD_41[lv]):
			on = true
	if on:
		m.w32(b + B_S, 4)
		m.w32(b + AiThink.B_REQUEST, 0x40)
	else:
		m.w32(b + B_S, 0)
	m.w32(b + B_SUB, 0)
	m.w32(b + AiThink.B_END_A, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_ARG, 0)
	var clock := AiThink._cvt_w(m.f32(o + F_CH1_CLOCK))
	var ahead := _slowed(t, o, _left_of(t, o))
	var free := true
	var margin := 0.0
	if m.u8(own + F_FLAG_E) == 1:
		margin = AiThink._add(ahead, -m.f32(own + F_STUN_E))
		if margin <= 10.0:
			free = false
			if clock < 5 and 10.0 < ahead:
				m.w32(b + AiThink.B_STATE, 2)
	var low := t.event(b, 0x15) != 0 or t.event(b, 0x16) != 0
	m.w32(b + B_WORD, AiTacticsMoves._step_word(AiTacticsMoves.side_open(t, b)))
	if m.u8(own + F_FLAG_2) == 1:
		m.w32(b + B_WORD, 1)
	_start_period(t, b)
	var lv := _start_level(t, b)
	if lv < 2:
		_low_branch(t, b, lv, BRANCH_41_2)
	elif lv == 2:
		if _low_branch(t, b, lv, BRANCH_41_2):
			if m.u16(b + B_BRANCH) == 4 and _sense(t, b, o, 0x16):
				m.w16(b + B_BRANCH, 3)
	else:
		_high_41(t, b, lv, ahead, free, margin, low)
	if _seen_enough(t, b):
		var calm := _calm(t, own) and free
		m.w16(b + B_MODE, 3)
		if _below(t, 0x3ecccccc) and calm and 6.0 < margin:
			m.w16(b + B_BRANCH, 8)
			m.w32(b + B_S, 0xb)
		else:
			m.w16(b + B_BRANCH, 7)
			m.w32(b + B_S, 0x2000)
	m.w32(b + B_ARG, 0)
	m.w32(b + B_PHASE, 0)
	m.w16(b + B_ENDING, 0)


## 0x41's branch from level 3: the sensors, then the rarer ones by draws.
static func _high_41(t: AiThink, b: int, lv: int, ahead: float, free: bool, margin: float, low: bool) -> void:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	m.w16(b + B_MODE, 3)
	_sensed(t, b)
	var mo := m.s16(o + F_CH1_MOTION)
	if m.s16(o + F_CHAR) == 0xb and (mo == 0x219 or mo == 0x216):
		m.w16(b + B_BRANCH, 3)
	if AiThink._add(float(m.u16(b + B_LEFT)), 10.0) < ahead and _below(t, 0x3f000000) and free:
		if (_below(t, 0x3e999999) and m.f32(o + F_DIST) < 2.5) or low:
			m.w16(b + B_BRANCH, 0)
		else:
			m.w16(b + B_BRANCH, 2 if _below(t, 0x3f000000) else 1)
	var calm := _calm(t, own) and free
	if _below(t, 0x3dcccccc) and calm:
		m.w16(b + B_BRANCH, 9)
		if m.u32(b + B_S) == 4:
			m.w32(b + B_S, 0xa)
	if _below(t, 0x3e199999) and calm:
		m.w16(b + B_BRANCH, 8)
		if m.u32(b + B_S) == 4 or m.u16(o + F_V3) == 0x18:
			m.w32(b + B_S, 0xb)
	if _below(t, 0x3c23d70a) and m.u16(o + F_V16) != 0x10:
		m.w16(b + B_BRANCH, 7)
	if m.u16(o + F_V16) == 0x10:
		if _below(t, 0x3dcccccc):
			m.w16(b + B_BRANCH, 0xa)
		var r := _draw(t)
		if r < AiThink._mul(AiThink._add(m.f32(o + F_DIST), -1.5), 0.25) and calm:
			m.w16(b + B_BRANCH, 8)
			m.w32(b + B_S, 0xb)
			if lv >= 4:
				m.w32(b + B_WORD, m.u32(b + B_WORD) | 4)
	if m.u16(o + F_V3) == 0x18 and _below(t, 0x3e199999) and calm:
		m.w16(b + B_BRANCH, 8)
		m.w32(b + B_S, 0xb)
	if _below(t, 0x3e000000) and 1.0 <= margin and margin <= 6.0:
		m.w16(b + B_BRANCH, 7)
		if lv >= 4:
			m.w32(b + B_S, 0x2000)


## FUN_0024c578: the deadline; the state 4 (request 0x40) after the states 4 / 1 or with flag 0xe; the period; the branch by
## the effective level; the answer instead on a draw below the weight; the side.
static func _start_42(t: AiThink, b: int) -> void:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	m.wf(b + AiTactics.B_DEADLINE, _deadline(t, 0x42))
	if m.u32(b + B_S) == 4 or m.u32(b + B_S) == 1 or m.u8(own + F_FLAG_E) != 0:
		m.w32(b + B_S, 4)
		m.w32(b + AiThink.B_REQUEST, 0x40)
	else:
		m.w32(b + B_S, 0)
	m.w32(b + B_SUB, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + AiThink.B_END_A, 0)
	var ahead := _left_of(t, o)
	var low := t.event(b, 0x15) != 0 or t.event(b, 0x16) != 0
	_start_period(t, b)
	var guards := maxi(m.s32(b + AiThink.B_COUNT_B), 0)
	var lv := _start_level(t, b)
	if lv < 2:
		_low_branch(t, b, lv, BRANCH_42_2)
	elif lv == 2:
		if _low_branch(t, b, lv, BRANCH_42_2):
			if _sense(t, b, o, 0x18) and guards >= 3:
				m.w16(b + B_BRANCH, 4)
			if m.u16(b + B_BRANCH) == 4 and _sense(t, b, o, 0x16):
				m.w16(b + B_BRANCH, 3)
	else:
		m.w16(b + B_MODE, 3)
		_sensed(t, b)
		if AiThink._add(float(m.u16(b + B_LEFT)), 16.0) < ahead and _below(t, 0x3f333333):
			m.w16(b + B_BRANCH, 0 if _below(t, 0x3f000000) or low else 6)
		if _below(t, 0x3d4ccccc):
			m.w16(b + B_BRANCH, 9)
			if m.u32(b + B_S) == 4:
				m.w32(b + B_S, 0xa)
		if _below(t, 0x3c23d70a):
			m.w16(b + B_BRANCH, 7)
	if _seen_enough(t, b):
		m.w16(b + B_MODE, 3)
		m.w16(b + B_BRANCH, 7)
		m.w32(b + B_S, 0x2000)
	m.w32(b + B_WORD, AiTacticsMoves._step_word(AiTacticsMoves.side_open(t, b)))
	m.w32(b + B_ARG, 0)
	m.w32(b + B_PHASE, 0)
	m.w16(b + B_ENDING, 0)


## 0x41 / 0x42's count: one off `+0x1594`; true when the update goes on to the branch (`+0x1590` 3, and not the state 0 at
## the count's end, where only the level's chance turns it to 4).
static func _tick(t: AiThink, b: int, chance: float) -> bool:
	var m := t.m
	var left := (m.u16(b + B_LEFT) - 1) & 0xffff
	m.w16(b + B_LEFT, left)
	if m.u16(b + B_MODE) != 3:
		return false
	if m.u32(b + B_S) == 0 and left == 0:
		if _draw(t) < chance:
			m.w32(b + B_S, 4)
		return false
	return true


## At the count's end, a state other than `want` turns to it on the chance.  True when the state is `want` after that.
static func _turn(t: AiThink, b: int, want: int, chance: float) -> bool:
	var m := t.m
	if m.u32(b + B_S) != want and _draw(t) < chance:
		m.w32(b + B_S, want)
	return m.u32(b + B_S) == want


## The state 4's words: the request 0x40.
static func _hold_4(t: AiThink, b: int) -> void:
	if t.m.u32(b + B_S) == 4:
		_hold(t, b, 0, 0x40)


## The branch 3: from time to time the state 4.
static func _branch_3(t: AiThink, b: int, chance: float) -> void:
	if t.m.u16(b + B_LEFT) == 0:
		_turn(t, b, 4, chance)
	_hold_4(t, b)


## The branch 4: the states 4 and 1 (request 0x80) by turns; with `sidle` (0x42) a turn into 1 on sensor 0x18 may leave for
## the branch 5.
static func _branch_4(t: AiThink, b: int, chance: float, sidle: bool) -> void:
	var m := t.m
	if m.u16(b + B_LEFT) == 0 and m.u32(b + B_S) != 1:
		# from the state 4 a draw below chance^3 turns to 1; else (and from any other state) one below the chance to 4
		if m.u32(b + B_S) == 4 and _draw(t) < AiThink._mul(AiThink._mul(chance, chance), chance):
			m.w32(b + B_S, 1)
			if sidle and _sense(t, b, _opp(t, b), 0x18):
				if _draw(t) < AiThink._mul(chance, AiThink._bits(0x3eb33333)):
					m.w16(b + B_BRANCH, 5)
		elif _draw(t) < chance:
			m.w32(b + B_S, 4)
	_hold_4(t, b)
	if m.u32(b + B_S) == 1:
		_hold(t, b, 0, 0x80)


## The branch 5: the state 1; in it the request 0x40, near the attack's end 0x10 (then 0x800000 or 0x10 by `+0x1550`), or
## within 6 frames 0x80 and the branch 4.
static func _branch_5(t: AiThink, b: int, chance: float, ahead: float) -> void:
	var m := t.m
	if m.u16(b + B_LEFT) == 0:
		_turn(t, b, 1, chance)
	if m.u32(b + B_S) != 1:
		return
	var phase := m.u32(b + B_PHASE)
	if phase != 0:
		_hold(t, b, 0, 0x800000 if phase == 1 else 0x10)
		return
	_hold(t, b, 0, 0x40)
	if ahead <= 14.0 and _draw(t) < chance:
		_hold(t, b, 0, 0x10)
		m.w32(b + B_PHASE, 1 if _below(t, 0x3f000000) else 2)
	if ahead <= 6.0 and _draw(t) < chance:
		_hold(t, b, 0, 0x80)
		m.w16(b + B_BRANCH, 4)


## The branch 7: the state 0x2000; in it, within the attack's last 4 frames and with flag 1 clear the frame before, the
## answer by the sensors.
static func _branch_7(t: AiThink, b: int, chance: float, ahead: float) -> void:
	var m := t.m
	if m.u16(b + B_LEFT) == 0:
		_turn(t, b, 0x2000, chance)
	if m.u32(b + B_S) != 0x2000:
		return
	if ahead <= 4.0 and 0.0 <= ahead and m.u8(_own(t, b) + F_FLAG_1_PREV) == 0:
		m.w32(b + AiThink.B_DIRS, 0)
		for s in ANSWERED:
			if _sense(t, b, _opp(t, b), s[0]):
				m.w32(b + AiThink.B_REQUEST, s[1])


## 0x41 / 0x42's end: once `+0x1588` is set, at the count's end below chance x chance, or at once with `+0x1550` set, the
## command 0x11 on the opponent's flag 0x23, else the tactic ends (false).
static func _may_stay(t: AiThink, b: int, chance: float) -> bool:
	var m := t.m
	if m.u16(b + B_ENDING) == 0:
		return true
	var now: bool = m.u16(b + B_LEFT) == 0 and _draw(t) < AiThink._mul(chance, chance)
	if not (now or m.u32(b + B_PHASE) != 0):
		return true
	m.w32(b + B_ARG, COMMAND_PUNISH)
	if m.u8(_opp(t, b) + F_FLAG_23) == 1 and _commit(t, b, COMMAND_PUNISH):
		m.w32(b + AiThink.B_OPP_DOWN, 1)
		return true
	AiTactics.finish(t, b)
	return false


## The conditions both ends gather into `+0x1588`: the opponent's flags 0x22, 0x39 or 0x23, the deadline, the opponent's
## value 0x2c 0x14, value 0x16 7 or flag 0xe, the own flag 4.
static func _ending(t: AiThink, b: int) -> bool:
	var m := t.m
	var o := _opp(t, b)
	return (m.u8(o + F_FLAG_22) == 1 or m.u8(o + F_FLAG_39) == 1 or m.u8(o + F_FLAG_23) == 1
			or AiTacticsMoves._past(t, b) or m.u16(o + F_V2C) == 0x14 or m.u16(o + F_V16) == 7
			or m.u8(o + F_FLAG_E) == 1 or m.u8(_own(t, b) + F_FLAG_4) == 1)


## The count reloaded at its end.
static func _reload(t: AiThink, b: int) -> void:
	if t.m.u16(b + B_LEFT) == 0:
		t.m.w16(b + B_LEFT, t.m.u16(b + B_EVERY))


static func _chance(t: AiThink, b: int) -> float:
	var lv := t.level(b)
	return AiThink._bits(CHANCE[lv if lv >= 0 and lv < CHANCE.size() else CHANCE.size() - 1])


## ================================================================================================ 0x41

## FUN_0024e4c8: a picked command runs; else the frames left of the attack (stretched while slow; 8 a metre past 1.5 more
## against the resource id 0x4c out of value 0x16 0x10), the count and the branch.  It ends as `_may_stay` says, and
## gathers its end also on a gone attack without sensor 0x20 or flag 0x21.
static func _update_41(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, m.u16(b + B_ARG))
	var o := _opp(t, b)
	var ahead := _slowed(t, o, _left_of(t, o))
	if m.u16(o + F_V16) != 0x10 and m.s16(o + F_RESOURCE) == 0x4c:
		ahead = AiThink._add(ahead, AiThink._mul(AiThink._add(m.f32(o + F_DIST), -1.5), 8.0))
	var chance := _chance(t, b)
	if _tick(t, b, chance):
		match m.u16(b + B_BRANCH):
			0, 9:
				_close_41(t, b, chance, ahead)
			1, 2, 6, 8, 0xa:
				_walk_41(t, b, chance, ahead)
			3:
				_branch_3(t, b, chance)
			4:
				_branch_4(t, b, chance, false)
			5:
				_branch_5(t, b, chance, ahead)
			7:
				_branch_7(t, b, chance, ahead)
	if not _may_stay(t, b, chance):
		return 0
	var over := m.u16(b + B_ENDING) != 0 or _ending(t, b)
	if not _sense(t, b, o, 0x20) and ahead <= 0.0 and m.u8(o + F_FLAG_21) == 0:
		over = true
	m.w16(b + B_ENDING, int(over))
	_reload(t, b)
	return 0


## 0x41's branches 0 and 9: the state 0xa on the chance, there the command 0xc; 0 may turn to 4 near the attack's end.
static func _close_41(t: AiThink, b: int, chance: float, ahead: float) -> void:
	var m := t.m
	if m.u16(b + B_LEFT) == 0 and _turn(t, b, 0xa, chance):
		if (m.u16(b + B_BRANCH) != 9 and _draw(t) < chance and ahead <= 14.0 and _draw(t) < chance):
			m.w32(b + B_S, 4)
			_sensed(t, b)
	_hold_4(t, b)
	if m.u32(b + B_S) == 0xa:
		m.w32(b + B_ARG, COMMAND_CLOSE)
		_commit(t, b, COMMAND_CLOSE)
		_hold(t, b, 0, 0x40)


## 0x41's branches 1, 2, 6, 8 and 0xa: the state 0xb on the chance; there the command 0xc (1 and 8 past 0.15 turns of
## bearing), 0xa's turn to 4 inside 1.7 metres, and but for 8 the turns to 4 near the attack's end.  In 0xb the held side
## (6: the side 8, 0xa: with 4), with flag 2 the request 0x40.
static func _walk_41(t: AiThink, b: int, chance: float, ahead: float) -> void:
	var m := t.m
	var o := _opp(t, b)
	if m.u16(b + B_LEFT) == 0 and _turn(t, b, 0xb, chance):
		m.w32(b + B_ARG, COMMAND_CLOSE)
		var branch := m.u16(b + B_BRANCH)
		if ((branch == 1 or branch == 8) and AiThink._bits(0x3e199999) < absf(m.f32(o + F_BEARING))
				and _draw(t) < chance):
			if _commit(t, b, COMMAND_CLOSE):
				_hold(t, b, 0, 0x40)
		if m.u16(b + B_BRANCH) == 0xa and _draw(t) < chance and m.f32(o + F_DIST) < AiThink._bits(0x3fd99999):
			m.w32(b + B_S, 4)
			_sensed(t, b)
		if m.u16(b + B_BRANCH) != 8:
			var every := float(m.u16(b + B_EVERY))
			if ahead <= AiThink._add(AiThink._add(every, every), 3.0) and _draw(t) < chance:
				if _sense(t, b, o, 0x18):
					m.w16(b + B_BRANCH, 4)
					m.w32(b + B_S, 4)
			if ahead <= AiThink._add(float(m.u16(b + B_EVERY)), 3.0) and _draw(t) < chance:
				m.w32(b + B_S, 4)
				_sensed(t, b)
	_hold_4(t, b)
	if m.u32(b + B_S) == 0xb:
		var branch := m.u16(b + B_BRANCH)
		var dirs := m.u32(b + B_WORD)
		if branch == 6:
			dirs = 8
		elif branch == 0xa:
			dirs |= 4
		_hold(t, b, dirs, 0)
		if m.u8(_own(t, b) + F_FLAG_2) == 1:
			m.w32(b + AiThink.B_REQUEST, 0x40)


## ================================================================================================ 0x42

## FUN_0024cca0: a picked command runs; else the frames left of the attack, the count and the branch.  It ends as
## `_may_stay` says, and gathers its end also without sensor 0x20.
static func _update_42(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, m.u16(b + B_ARG))
	var o := _opp(t, b)
	var ahead := _left_of(t, o)
	var chance := _chance(t, b)
	if _tick(t, b, chance):
		match m.u16(b + B_BRANCH):
			0, 9:
				_close_42(t, b, chance, ahead)
			1, 2, 6, 8:
				_walk_42(t, b, chance, ahead)
			3:
				_branch_3(t, b, chance)
			4:
				_branch_4(t, b, chance, true)
			5:
				_branch_5(t, b, chance, ahead)
			7:
				_branch_7(t, b, chance, ahead)
	if not _may_stay(t, b, chance):
		return 0
	var over := m.u16(b + B_ENDING) != 0 or _ending(t, b)
	if not _sense(t, b, o, 0x20):
		over = true
	m.w16(b + B_ENDING, int(over))
	_reload(t, b)
	return 0


## 0x42's branches 0 and 9: 0x41's, but the command 0xc keeps the request.
static func _close_42(t: AiThink, b: int, chance: float, ahead: float) -> void:
	var m := t.m
	if m.u16(b + B_LEFT) == 0 and _turn(t, b, 0xa, chance):
		if (m.u16(b + B_BRANCH) != 9 and _draw(t) < chance and ahead <= 14.0 and _draw(t) < chance):
			m.w32(b + B_S, 4)
			_sensed(t, b)
	_hold_4(t, b)
	if m.u32(b + B_S) == 0xa:
		m.w32(b + AiThink.B_DIRS, 0)
		m.w32(b + B_ARG, COMMAND_CLOSE)
		if not _commit(t, b, COMMAND_CLOSE):
			_hold(t, b, 0, 0x40)


## 0x42's branches 1, 2, 6 and 8: the state 0xb on the chance; there the command 0xc (1 between 16 and 28 frames left), and
## but for 8 the turns to 4.  In 0xb the held side (6: the side 8), nothing with flag 2.
static func _walk_42(t: AiThink, b: int, chance: float, ahead: float) -> void:
	var m := t.m
	var o := _opp(t, b)
	if m.u16(b + B_LEFT) == 0 and _turn(t, b, 0xb, chance):
		m.w32(b + B_ARG, COMMAND_CLOSE)
		if m.u16(b + B_BRANCH) == 1 and 16.0 < ahead and ahead < 28.0 and _draw(t) < chance:
			if _commit(t, b, COMMAND_CLOSE):
				m.w32(b + B_S, 0xa)
				m.w32(b + AiThink.B_DIRS, 0)
		if m.u16(b + B_BRANCH) != 8 and _draw(t) < chance:
			if ahead <= 24.0 and not (_draw(t) < chance):
				m.w32(b + B_S, 4)
				_sensed(t, b)
			var every := float(m.u16(b + B_EVERY))
			if ahead <= AiThink._add(AiThink._mul(every, 3.0), 8.0) and _draw(t) < chance:
				if _sense(t, b, o, 0x18):
					m.w16(b + B_BRANCH, 4)
					m.w32(b + B_S, 4)
			if ahead <= AiThink._add(float(m.u16(b + B_EVERY)), 3.0) and _draw(t) < chance:
				m.w32(b + B_S, 4)
				_sensed(t, b)
	_hold_4(t, b)
	if m.u32(b + B_S) == 0xb:
		_hold(t, b, 8 if m.u16(b + B_BRANCH) == 6 else m.u32(b + B_WORD), 0)
		if m.u8(_own(t, b) + F_FLAG_2) != 0:
			m.w32(b + AiThink.B_DIRS, 0)


## ================================================================================================ 0x43

## FUN_0024bd08 (no gate clear): the deadline; from level 1 a branch (`+0x1590` 2), the branch 5 turned to 1 on the keys 4
## or 3; the side.
static func _start_43(t: AiThink, b: int) -> void:
	var m := t.m
	m.wf(b + AiTactics.B_DEADLINE, _deadline(t, 0x43))
	m.w32(b + B_S, 0)
	m.w32(b + B_SUB, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + AiThink.B_END_A, 0)
	var lv := t.level(b)
	m.w16(b + B_MODE, 0)
	m.w16(b + B_BRANCH, 0)
	if lv == 1 or lv == 2:
		if _below(t, 0x3f000000 if lv == 1 else 0x3f333333):
			m.w16(b + B_MODE, 2)
			var table: Array = BRANCH_43_1 if lv == 1 else BRANCH_43_2
			m.w16(b + B_BRANCH, table[t.vm.rng.ai_rand(table.size())])
	elif lv != 0:
		m.w16(b + B_MODE, 2)
		m.w16(b + B_BRANCH, BRANCH_43_3[t.vm.rng.ai_rand(BRANCH_43_3.size())])
		if (t.event(b, 4) != 0 or t.event(b, 3) != 0) and m.u16(b + B_BRANCH) == 5:
			m.w16(b + B_BRANCH, 1)
	m.w32(b + B_WORD, AiTacticsMoves._step_word(AiTacticsMoves.side_open(t, b)))


## FUN_0024bfa8: lasts against the opponent's value 0x16 8; the frames left of the attack (x 3 against the resource id
## 0x14) steer the branch.  It ends past the deadline or held with more than 6 frames or none left; on the opponent's flag
## 0x39 without a new motion the command 0x11.
static func _update_43(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	var o := _opp(t, b)
	if m.u16(o + F_V16) != 8:
		AiTactics.finish(t, b)
		return 0
	var ahead := _left_of(t, o)
	if m.s16(o + F_RESOURCE) == 0x14:
		ahead = AiThink._mul(ahead, 3.0)
	var lv := t.level(b)
	var on_4 := t.event(b, 4) != 0
	var on_3 := t.event(b, 3) != 0
	if m.u16(b + B_MODE) == 2:
		m.w32(b + B_PHASE, 0)
		_hold(t, b, 0, 0)
		_branch_43(t, b, lv, on_4 or on_3, ahead)
	if AiTacticsMoves._past(t, b) or (t.timed(b, -1) != 0 and (6.0 < ahead or ahead <= 0.0)):
		AiTactics.finish(t, b)
		return 0
	o = _opp(t, b)
	if m.u8(o + F_FLAG_39) == 1 and m.u32(b + AiThink.B_OPP_NEW) == 0:
		m.w32(b + B_ARG, COMMAND_PUNISH)
		if _commit(t, b, COMMAND_PUNISH):
			m.w32(b + AiThink.B_OPP_DOWN, 1)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, m.u16(b + B_ARG))
	return 0


## 0x43's branches (0x4d1300): 0 .. 2 walk while far from the attack's end (state 0xb), 3 the command 0xc, 4 / 5 the sides
## 4 / 8, 6 the tactic 0x25, 7 .. 9 the requests 0x10, 0x40 and 0x80 by the clock, the bearing and the distance.
static func _branch_43(t: AiThink, b: int, lv: int, keyed: bool, ahead: float) -> void:
	var m := t.m
	var o := _opp(t, b)
	var branch := m.u16(b + B_BRANCH)
	match branch:
		0, 1:
			if 20.0 < ahead:
				_go_43(t, b, m.u32(b + B_WORD))
			else:
				m.w16(b + B_BRANCH, 5 if branch == 0 else 7)
		2:
			if 20.0 < ahead and absf(m.f32(o + F_BEARING)) < 0.125:
				_go_43(t, b, m.u32(b + B_WORD))
			else:
				m.w16(b + B_BRANCH, 3)
		3:
			m.w32(b + B_ARG, COMMAND_CLOSE)
			if 16.0 < ahead and _commit(t, b, COMMAND_CLOSE, AiThink._cvt_w(ahead)):
				m.w32(b + B_S, 0xa)
			else:
				_turn_43(t, b, 8, 4, 0x40)
		4, 5:
			if keyed and lv >= 3:
				m.w16(b + B_BRANCH, 1)
			if 20.0 < ahead:
				_go_43(t, b, 4 if branch == 4 else 8)
			elif ahead < 16.0:
				m.w32(b + B_S, 4 if branch == 4 else 1)
				m.w16(b + B_BRANCH, 8 if branch == 4 else 9)
		6:
			t.end_action(b)
			t.start(b, ACTION_SEEN, KEY_SEEN)
		7:
			if ahead < 20.0 and (4.0 <= AiTacticsMoves._time(t, b) or ahead < 4.0):
				if ahead <= 6.0:
					m.w16(b + B_BRANCH, 9)
				else:
					m.w32(b + AiThink.B_REQUEST, 0x10)
					m.w32(b + B_S, 4)
			else:
				m.w32(b + B_S, 0)
		8, 9:
			if keyed and lv >= 2:
				m.w16(b + B_BRANCH, 1)
			if not (4.0 <= AiTacticsMoves._time(t, b) or ahead < 4.0):
				return
			var bearing := absf(m.f32(o + F_BEARING))
			var dist := m.f32(o + F_DIST)
			if branch == 8:
				if AiThink._bits(0x3dcccccc) < bearing or AiThink._bits(0x40133333) < dist:
					_turn_43(t, b, 9, 1, 0x80)
				else:
					m.w32(b + B_S, 4)
					m.w32(b + AiThink.B_REQUEST, 0x40)
			elif 0.75 <= bearing or 1.5 <= dist:
				m.w32(b + B_S, 1)
				m.w32(b + AiThink.B_REQUEST, 0x80)
			else:
				_turn_43(t, b, 8, 4, 0x40)


## 0x43's walk: the directions `dirs` in the state 0xb, `+0x1550` set.
static func _go_43(t: AiThink, b: int, dirs: int) -> void:
	t.m.w32(b + B_PHASE, 1)
	t.m.w32(b + AiThink.B_DIRS, dirs)
	t.m.w32(b + B_S, 0xb)


static func _turn_43(t: AiThink, b: int, branch: int, state: int, request: int) -> void:
	t.m.w16(b + B_BRANCH, branch)
	t.m.w32(b + B_S, state)
	t.m.w32(b + AiThink.B_REQUEST, request)
