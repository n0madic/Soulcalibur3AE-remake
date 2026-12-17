class_name AiTacticsMoves
extends RefCounted
## The movement, attack-wait and special tactics, actions 0x1e .. 0x3d but the guards 0x22 / 0x24 / 0x3a
## (docs/07-fighter-state-and-move-system.md 1.12; B03): the start functions of the table 0x4d0be0 and the updates of
## FUN_0024f1e0.  0x1f and 0x2c have no start function; 0x2e / 0x2f and 0x30 .. 0x33 share theirs.
##
## Most starts draw the action's wait, cos(draw) x span + base frames, into `+0x14f4`; an update first adds the frame to the
## action's time `+0x1520` (FUN_002433a0) and ends the action once the time passes the wait, or on the fighter's being held
## past n frames (FUN_002433c0), or on its own condition.

const B_S := 0x1548                       # the tactic's state
const B_SUB := 0x154c                     # f32 (0x2e / 0x2f: frames)
const B_PHASE := 0x1550
const B_WORD := 0x1554                    # the directions the tactic holds
const B_REQ_WORD := 0x1558                # 0x30 .. 0x32's request
const B_BAND := 0x155c                    # FUN_00251120 at the start
const B_SIDE_WORD := 0x1570               # 0x2e / 0x2f's second direction, 0x3d's side
const B_REPEAT := 0x1580                  # 0x3d's period
const B_OFFSET := 0x1584                  # f32: 0x29's copy of the area word +0x20
const B_COUNT := 0x14f8                   # f32: frames in a state
const B_LEAD := 0x14fd                    # s8: frames the attack is met early
const B_TIMER := 0x14fe                   # s8
const B_EARLY := 0x14ff                   # s8: 0x26 answers by its own count
const B_ANSWER := 0x1500                  # s8: the answer is read from the sensors
const B_BASE := 0x1598                    # u8: 0x26's frames by the own value 0x10
const B_HOLD := 0x1599                    # s8: 0x26's frames past the opponent's value 0x10
const B_HELD_ON := 0x159a                 # s8: they were added
const B_TICKS := 0x15a0                   # 0x20's frames in a phase
const B_ARG := 0x166c                     # the command to run
const B_WAIT_KEY := AiBrain.B_KEY         # u16 +0x1a24: the key 0x3c waits on

const F_VALUES := AiTactics.F_VALUES
const F_FLAGS := AiTactics.F_FLAGS
const F_V1 := F_VALUES + 2 * 1
const F_V0C := F_VALUES + 2 * 0xc
const F_V0F := F_VALUES + 2 * 0xf
const F_V10 := AiTactics.F_V10
const F_V16 := AiTactics.F_STANCE25
const F_V2A := AiTactics.F_V2A
const F_V2C := AiTactics.F_V2C
const F_FLAG_1_PREV := 0x241d             # u8: flag 1 of the previous frame
const F_FLAG_2 := AiTactics.F_FLAG_2
const F_FLAG_3 := F_FLAGS + 3
const F_FLAG_E := AiTactics.F_FLAG_E
const F_FLAG_23 := F_FLAGS + 0x23
const F_FLAG_39 := F_FLAGS + 0x39
const F_FLAG_4C := F_FLAGS + 0x4c
const F_FLAG_4D := F_FLAGS + 0x4d
const F_FLAG_4E := F_FLAGS + 0x4e
const F_FLAG_4E_PREV := 0x246a            # u8: flag 0x4e of the previous frame
const F_ATTACK := AiPick.F_OPP_ATTACKS    # u32 +0x3b5c: the attack record under way
const F_COMBO := 0x3a5c                   # s32: the combo counter; 0x2e / 0x2f turn to `+0x1570` while positive
const F_PLACE := AiThink.F_PLACE
const F_SIDE := AiThink.F_SIDE
const F_CH1 := AiThink.F_CH1
const F_CH1_MOTION := AiThink.F_CH1_MOTION
const F_CH1_CLOCK := AiThink.F_CH1_CLOCK
const F_CH1_RATE := 0x440                 # f32
const F_CHAR := AiThink.F_CHAR
const F_RESOURCE := AiThink.F_RESOURCE
const F_DIST := AiThink.F_DIST
const REC_ACTIVE := 0x36                     # s16: the attack record's first active frame

const G_YAW := 0x419dd8                   # f32 (A10): the bearing side 1 -> side 2 in turns (WorldStep.G_YAW_RAW)
const G_GRAB := 0x41adec                  # u32 (B03): 0x34's start reads it for the characters 0xc and 2 of the opponent

# [span, base] of the starts' wait cos(draw) x span + base (the spans as float bits)
const WAIT := {
	0x1e: [0x418c0000, 35.0], 0x20: [0x4157ffff, 45.0], 0x23: [0x410fffff, 30.0], 0x25: [0x413fffff, 60.0],
	0x26: [0x412fffff, 55.0], 0x27: [0x410fffff, 30.0], 0x28: [0x410fffff, 30.0], 0x29: [0x410fffff, 30.0],
	0x2d: [0x410fffff, 30.0], 0x35: [0x413fffff, 40.0], 0x36: [0x413fffff, 40.0], 0x37: [0x40bfffff, 30.0],
	0x38: [0x40bfffff, 30.0], 0x39: [0x410fffff, 30.0], 0x3b: [0x40dfffff, 35.0], 0x3c: [0x410fffff, 30.0],
	0x3d: [0x40bfffff, 20.0],
}
const KEY_GRAB_WAIT := 0x2f               # the keys on which 0x20 / 0x39 and 0x1e / 0x21 / 0x3b pick a command
const COMMAND_STRIKE := 0x1b              # the command 0x20 / 0x21 / 0x39 run
const COMMAND_NEAR := 0x10                # 0x1e / 0x23's
const S_STEP_AIM := 0xe                   # 0x25 .. 0x28: answering / aiming
const S_AIMED := 0xd
const FAR_FRAMES := 999.0
# FUN_0022daf8's level -> [draw's threshold x 100 for +0x1500, for +0x14fd / +0x14fe, +0x14fd's span] (0x25, 0x4d0f50)
const ANSWER_25 := [[0.0, 0.0, 6], [0.0, 0.0, 6], [0.0, 30.0, 6], [60.0, 50.0, 4], [70.0, 70.0, 2], [100.0, 90.0, 0],
		[100.0, 100.0, 0]]
# 0x25 against an opponent in value 0x16 0xf: the attack's end by the own character - 8 (0x4d0f70), else 0x41
const END_25 := {8: 0x3f, 11: 0x3f, 18: 0x3d, 19: 0x40, 21: 0x40, 34: 0x40, 36: 0x3e, 37: 0x3f, 38: 0x3c}
const END_25_ELSE := 0x41
# 0x26 (0x4d0ff0): [early, answer, +0x14fd's span 4, +0x14fd = 2] thresholds of a draw x 100
const ANSWER_26 := [[0.0, 0.0, 0.0, 0.0], [20.0, 0.0, 0.0, 0.0], [40.0, 40.0, 20.0, 0.0], [50.0, 50.0, 40.0, 0.0],
		[60.0, 70.0, 70.0, 0.0], [80.0, 80.0, 100.0, 0.0], [100.0, 100.0, 100.0, 100.0]]
const BASE_26 := {2: 0x1b, 5: 0x1b, 0x1d: 0x1b, 0x22: 0x1b, 0x32: 0x27, 0x35: 0x27}   # by the own value 0x10
const HOLD_LOW := 0x14                    # +0x1599 after the answers 0x2000 / 0x4000
const HOLD_HIGH := 0x20                   # after 0x8000 / 0x10000
const ANSWERS := [0x2000, 0x4000, 0x8000, 0x10000]
# 0x27 / 0x28 (0x4d1010 / 0x4d1030): below the level's threshold of a draw the state 4; none at level 0, always from 6
const SEEK_27 := [-1.0, 0x3e4ccccc, 0x3f333333, 0x3f666666, 0x3f733333, 0x3f7ae147]
# 0x34 (0x4d0f10): thresholds of a draw x 100 by the level: [the grab's, its share, the gate 1, the gate 4]
const GRAB_34 := [[0.0, 0.0, 0.0, 0.0], [25.0, 50.0, 0.0, 0.0], [50.0, 50.0, 0.0, 40.0], [80.0, 37.0, 2.0, 60.0],
		[90.0, 40.0, 5.0, 80.0], [100.0, 50.0, 10.0, 90.0], [100.0, 90.0, 100.0, 100.0]]
# 0x2e / 0x2f (0x4d11c0): the first direction by a draw of 20: 4, 0, 0, 0, 8, 8, 8, 8, else by the side
const FIRST_2E := [4, 0, 0, 0, 8, 8, 8, 8]
# 0x3d (0x4d11e0): the period by the level: [draw's range (0 none), plus]
const PERIOD_3D := [[0, 0x3d], [0, 0x3d], [3, 6], [4, 3], [3, 3], [2, 2], [0, 2]]
# FUN_002508d0: byte 0x452c79 + 3 x resource, tenths of a metre; index 0 for the others
const REACH := [25, 23, 27, 18, 21, 27, 23, 28, 31, 25, 25, 32, 26, 20, 23, 22, 25, 28, 30, 25, 26, 27, 22, 21, 25, 25, 25,
		25, 25, 25, 25, 25, 25, 25, 25, 21, 26, 25, 27, 40, 25, 25, 25, 25, 25, 25, 25, 25, 22, 26, 25, 25, 25, 25, 25, 25, 25,
		25, 25, 25, 25, 25, 25, 25, 25, 23, 20, 25, 21, 26, 20, 27, 30, 25, 22, 31, 20, 25, 21, 22, 25, 22, 25, 25]


## The start function of `action`; false when it is none of these.
static func start(t: AiThink, b: int, action: int) -> bool:
	match action:
		0x1e:
			_start_wait(t, b, action)
			t.m.w32(b + B_ARG, 0)
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x20:
			_start_20(t, b)
		0x21:
			_start_21(t, b)
		0x23:
			_start_23(t, b)
		0x25:
			_start_25(t, b)
		0x26:
			_start_26(t, b)
		0x27, 0x28:
			_start_seek(t, b, action)
		0x29:
			_start_29(t, b)
		0x2a:
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x2b:
			t.m.w32(b + AiThink.B_DIRS, _step_word(AiTactics.side_step(t, b)))
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x2d:
			t.m.wf(b + AiTactics.B_DEADLINE, _wait(t, action))
			t.m.w32(b + B_S, 0)
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x2e, 0x2f:
			_start_2e(t, b, action)
		0x30, 0x31, 0x32, 0x33:
			_start_30(t, b, action)
		0x34:
			_start_34(t, b)
		0x35:
			_start_35(t, b)
		0x36, 0x37:
			_start_wait(t, b, action)
			t.m.w32(b + B_WORD, 8)
			t.m.w32(b + AiThink.B_SECOND, 0)
			t.m.w32(b + B_ARG, 0)
			t.m.w32(b + B_BAND, AiEvents.band(t, 0.0, _own(t, b)))
		0x38:
			_start_38(t, b)
		0x39:
			_start_wait(t, b, action)
			t.m.w32(b + B_WORD, _step_word(side_open(t, b)))
			t.m.w32(b + B_ARG, 0)
			t.m.w32(b + B_PHASE, 0)
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x3b:
			_start_wait(t, b, action)
			t.m.w32(b + B_WORD, _step_word(AiTactics.side_step(t, b)))
			t.m.w32(b + B_ARG, 0)
			t.m.w32(b + B_S, 0)
			t.m.w32(b + B_SUB, 0)
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x3c:
			_start_wait(t, b, action)
			t.m.w32(b + AiThink.B_SECOND, 0)
		0x3d:
			_start_3d(t, b)
		_:
			return false
	return true


## The update of `action`: its return, or AiTactics.NOT_PORTED.
static func update(t: AiThink, b: int, action: int) -> int:
	match action:
		0x1e:
			return _update_1e(t, b)
		0x1f:
			return _update_1f(t, b)
		0x20:
			return _update_20(t, b)
		0x21:
			return _update_21(t, b)
		0x23:
			return _update_23(t, b)
		0x25:
			return _update_25(t, b)
		0x26:
			return _update_26(t, b)
		0x27, 0x28:
			return _update_seek(t, b)
		0x29:
			return _update_29(t, b)
		0x2a:
			return _update_2a(t, b)
		0x2b:
			return _update_2b(t, b)
		0x2c:
			return _update_2c(t, b)
		0x2d:
			return _update_2d(t, b)
		0x2e, 0x2f:
			return _update_2e(t, b)
		0x30, 0x31, 0x32, 0x33:
			return _update_30(t, b)
		0x34:
			return _update_34(t, b)
		0x35:
			return _update_35(t, b)
		0x36:
			return _update_36(t, b)
		0x37:
			return _update_37(t, b)
		0x38:
			return _update_38(t, b)
		0x39:
			return _update_39(t, b)
		0x3b:
			return _update_3b(t, b)
		0x3c:
			return _update_3c(t, b)
		0x3d:
			return _update_3d(t, b)
	return AiTactics.NOT_PORTED


## ================================================================================================ the shared steps

static func _own(t: AiThink, b: int) -> int:
	return t.m.u32(b + AiThink.B_FIGHTER)


static func _opp(t: AiThink, b: int) -> int:
	return t.m.u32(b + AiThink.B_OPPONENT)


static func _time(t: AiThink, b: int) -> float:
	return t.m.f32(b + AiThink.B_TIME)


## The action's time is past its wait.
static func _past(t: AiThink, b: int) -> bool:
	return t.m.f32(b + AiTactics.B_DEADLINE) < _time(t, b)


static func _draw100(t: AiThink) -> float:
	return AiThink._mul(t.vm.rng.ai_float(), 100.0)


## cos(draw) x span + base.
static func _wait(t: AiThink, action: int) -> float:
	var w: Array = WAIT[action]
	var c := VuTrig.cos_t(t.vm.rng.ai_float())
	return AiThink._add(AiThink._mul(c, AiThink._bits(w[0])), w[1])


## FUN_00243630 and the action's wait.
static func _start_wait(t: AiThink, b: int, action: int) -> void:
	_clear_gate(t, b)
	t.m.wf(b + AiTactics.B_DEADLINE, _wait(t, action))


## FUN_00243630.
static func _clear_gate(t: AiThink, b: int) -> void:
	for k in 3:
		t.m.w32(b + AiTactics.B_GATE + 4 * k, 0)


## FUN_00243380: the action has ended; the words stay.
static func _end(t: AiThink, b: int) -> void:
	t.m.w32(b + AiThink.B_STATE, 2)


## The directions, the requests and the second word cleared, the action ended (END_A stays).
static func _stop(t: AiThink, b: int) -> void:
	t.m.w32(b + AiThink.B_DIRS, 0)
	t.m.w32(b + AiThink.B_REQUEST, 0)
	t.m.w32(b + AiThink.B_SECOND, 0)
	_end(t, b)


## The directions and the second word cleared, the action ended.
static func _stop_walk(t: AiThink, b: int) -> void:
	t.m.w32(b + AiThink.B_DIRS, 0)
	t.m.w32(b + AiThink.B_SECOND, 0)
	_end(t, b)


## 1 / 2 as the direction word of a side.
static func _step_word(side: int) -> int:
	return 1 if side == 1 else 2


## The command `a` picked (FUN_002436d8) and started: its id and END_A, FUN_00244b70.
static func _pick(t: AiThink, b: int, a: int, count: int) -> bool:
	if not AiTactics.pick_command(t, b, a):
		return false
	t.tactic_id(b, a, -1)
	t.m.w32(b + AiThink.B_END_A, count)
	t.m.w32(b + AiThink.B_START_A, 0)
	t.m.w32(b + AiThink.B_SECOND, 0)
	return true


## A request of the answer `R` drawn by ai_rand(4): 0x2000, 0x4000, 0x8000 or 0x10000.
static func _any_answer(t: AiThink, b: int) -> void:
	t.m.w32(b + AiThink.B_REQUEST, ANSWERS[t.vm.rng.ai_rand(4)])


## 0x25's and 0x26's answer read from the sensors 0x1a / 0x1b and 0x16 .. 0x19 on the opponent; the request stays when none
## holds (and on the draw 3 of ai_rand(4) it is 0x10000).
static func _answer(t: AiThink, b: int) -> void:
	var o := _opp(t, b)
	var m := t.m
	var request := b + AiThink.B_REQUEST
	if t.cmd.query(b, o, 0x1a) != 0:
		m.w32(request, 0x2000 if t.cmd.query(b, o, 0x1b) != 0 else 0x4000)
	elif t.cmd.query(b, o, 0x17) != 0:
		if t.cmd.query(b, o, 0x16) != 0:
			_any_answer(t, b)
		else:
			m.w32(request, 0x8000 if t.vm.rng.ai_rand(2) == 0 else 0x2000)
	elif t.cmd.query(b, o, 0x18) != 0:
		m.w32(request, 0x10000 if t.vm.rng.ai_rand(2) == 0 else 0x4000)
	elif t.cmd.query(b, o, 0x19) != 0:
		_any_answer(t, b)


## FUN_00230a90: the side (1 or 2) whose probes are the more open, by two or more of their weights, else the side opposite
## the opponent's body (FUN_00250898); below level 4 a draw below 0.5 - 0.1 x level flips it.
static func side_open(t: AiThink, b: int) -> int:
	var side := 1 if AiTactics.body_side(t, _opp(t, b)) == 1 else 2
	AiTactics.probe_edges(t, b)
	var safe := t.m.u32(b + AiTactics.B_SAFE)
	var one := 0
	var two := 0
	for e in AiTactics.SIDE_2:
		if safe & e[0]:
			one += e[1]
	for e in AiTactics.SIDE_1:
		if safe & e[0]:
			two += e[1]
	if absi(two - one) >= 2:
		side = 1 if one < two else 2
	var lv := t.level(b)
	if lv < 4:
		var limit := AiThink._add(0.5, -AiThink._mul(float(lv), AiThink._bits(0x3dcccccc)))
		if t.vm.rng.ai_float() < limit:
			side = 2 if side == 1 else 1
	return side


## FUN_002508d0: the fighter's reach in metres.
static func reach(t: AiThink, f: int) -> float:
	var i := t.m.u16(f + F_RESOURCE)
	return AiThink._div(float(REACH[i if i >= 1 and i < REACH.size() else 0]), 10.0)


## FUN_00240488: the opponent's flag 0x23 timer at 15 frames or more, own flag 3 and either own flag 0xe clear or the own
## channel 1 out of frames.
static func free_to_step(t: AiThink, own: int) -> bool:
	if own == 0:
		return false
	var m := t.m
	if not (15.0 <= AiEvents._timer(m, m.u32(own + AiThink.F_OPP))):
		return false
	if m.u8(own + F_FLAG_3) != 1:
		return false
	if m.u8(own + F_FLAG_E) == 0:
		return true
	return AiEvents._live(m, own + F_CH1) and AiEvents.frames(t, own, own + F_CH1) + 1 < 1


## ================================================================================================ 0x1e, 0x1f, 0x20, 0x21, 0x23

## FUN_00249da0: past the wait (while no command runs) or held it ends; on the key 0x2d the command 0x10 is picked and run;
## with none the request 0x80.
static func _update_1e(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	AiTactics.add_time(t, b)
	if (_past(t, b) and m.u32(b + AiThink.B_END_A) == 0) or t.timed(b, -1) != 0:
		AiTactics.finish(t, b)
		return 0
	if t.event(b, 0x2d) != 0 and m.u32(b + AiThink.B_END_A) == 0:
		m.w32(b + B_ARG, COMMAND_NEAR)
		_pick(t, b, COMMAND_NEAR, 1)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, COMMAND_NEAR)
	m.w32(b + AiThink.B_REQUEST, 0x80)
	return 0


## FUN_00244f00: 0x1f ends past 30 frames or held.
static func _update_1f(t: AiThink, b: int) -> int:
	AiTactics.add_time(t, b)
	if 30.0 < _time(t, b) or t.held(_own(t, b)) != 0:
		_end(t, b)
	return 0


## FUN_00245538.
static func _start_20(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x20)
	var m := t.m
	m.w32(b + B_WORD, _step_word(side_open(t, b)))
	m.w32(b + B_TICKS, 0)
	m.w32(b + B_PHASE, 0)
	var lv := t.level(AiBrain.brain(m.s8(_own(t, b) + F_SIDE)))
	var s := 0
	if lv >= 3:
		s = 4
	elif lv == 1 or lv == 2:
		if t.vm.rng.ai_float() < AiThink._bits(0x3e4ccccc if lv == 1 else 0x3f333333):
			s = 4
	m.w32(b + B_S, s)
	m.w32(b + B_ARG, 0)
	m.w32(b + AiThink.B_SECOND, 0)


## FUN_00245668: the step: 4 frames still, 4 moving, 4 still, then moving; with the state 4 the request 0x40 against value
## 0x2a 0x12 and no sensor 0x18; on the key 0x2f past 11.9 frames the command 0x1b, run after a count drawn by the level.
static func _update_20(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	var word := m.u32(b + B_WORD)
	var phase := m.u32(b + B_PHASE)
	var c := (m.u32(b + B_TICKS) + 1) & GameRng.M32
	match phase:
		0, 2:
			if c < 4:
				m.w32(b + B_TICKS, c)
				m.w32(b + AiThink.B_DIRS, 0)
			else:
				m.w32(b + AiThink.B_DIRS, word)
				m.w32(b + B_PHASE, phase + 1)
				m.w32(b + B_TICKS, 0)
		1:
			if c < 4:
				m.w32(b + B_TICKS, c)
				m.w32(b + AiThink.B_DIRS, word)
			else:
				m.w32(b + B_TICKS, 0)
				m.w32(b + B_PHASE, 2)
				m.w32(b + AiThink.B_DIRS, 0)
		3:
			m.w32(b + AiThink.B_DIRS, word)
	AiTactics.add_time(t, b)
	var o := _opp(t, b)
	if m.u32(b + B_S) == 4 and m.u16(o + F_V2A) == 0x12:
		if t.cmd.query(AiBrain.brain(m.s8(_own(t, b) + F_SIDE)), o, 0x18) == 0:
			m.w32(b + AiThink.B_DIRS, 0)
			m.w32(b + AiThink.B_REQUEST, 0x40)
	if (_past(t, b) and m.u32(b + AiThink.B_END_A) == 0) or t.timed(b, 2) != 0:
		AiTactics.finish(t, b)
		return 0
	if t.event(b, KEY_GRAB_WAIT) != 0 and m.u32(b + AiThink.B_END_A) == 0 and AiThink._bits(0x413e6666) <= _time(t, b):
		var lv := t.level(b)
		if AiTactics.pick_command(t, b, COMMAND_STRIKE):
			t.tactic_id(b, COMMAND_STRIKE, -1)
			m.w32(b + AiThink.B_END_A, t.vm.rng.ai_rand(0xc - lv) - mini(lv, 4) + 5)
			m.w32(b + AiThink.B_START_A, 0)
			m.w32(b + AiThink.B_SECOND, 0)
	var n := m.s32(b + AiThink.B_END_A)
	if n != 0:
		n = maxi(1, n - 1)
		m.w32(b + AiThink.B_END_A, n)
		if n == 1:
			return AiTactics.command(t, b, COMMAND_STRIKE)
	return 0


## FUN_00245908.
static func _start_21(t: AiThink, b: int) -> void:
	_clear_gate(t, b)
	var m := t.m
	m.w32(b + B_WORD, 8)
	m.wf(b + AiTactics.B_DEADLINE, 30.0)
	m.w32(b + B_ARG, 0)
	m.w32(b + AiThink.B_DIRS, 0)
	m.w32(b + AiThink.B_SECOND, 0)


## FUN_00245950: walks until past the wait or held; on the key 0x30 the command 0x1b.
static func _update_21(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	AiTactics.add_time(t, b)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	if (_past(t, b) and m.u32(b + AiThink.B_END_A) == 0) or t.timed(b, -1) != 0:
		AiTactics.finish(t, b)
		return 0
	if t.event(b, 0x30) != 0 and m.u32(b + AiThink.B_END_A) == 0:
		_pick(t, b, COMMAND_STRIKE, 1)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, COMMAND_STRIKE)
	return 0


## FUN_00247e58 (no gate clear).
static func _start_23(t: AiThink, b: int) -> void:
	var m := t.m
	m.wf(b + AiTactics.B_DEADLINE, _wait(t, 0x23))
	m.w32(b + B_ARG, 0)
	m.w32(b + B_S, 0)
	m.w32(b + B_SUB, 0)
	m.w32(b + AiThink.B_SECOND, 0)


## FUN_00247eb8: the request 0x80 until the opponent's flag 0x39 (without a new motion) or flag 0x23, then the command 0x10.
static func _update_23(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	if (_past(t, b) and m.u32(b + AiThink.B_END_A) == 0) or t.timed(b, -1) != 0:
		AiTactics.finish(t, b)
		return 0
	var o := _opp(t, b)
	if (m.u8(o + F_FLAG_39) == 1 and m.u32(b + AiThink.B_OPP_NEW) == 0) or m.u8(o + F_FLAG_23) == 1:
		m.w32(b + AiThink.B_OPP_DOWN, 1)
		_pick(t, b, COMMAND_NEAR, 1)
	if m.u32(b + AiThink.B_END_A) == 0:
		m.w32(b + AiThink.B_REQUEST, 0x80)
		return 0
	return AiTactics.command(t, b, COMMAND_NEAR)


## ================================================================================================ 0x25, 0x26

## FUN_00245a68.
static func _start_25(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x25)
	var m := t.m
	if m.u16(_opp(t, b) + F_V16) == 0xf:
		m.wf(b + AiTactics.B_DEADLINE, AiThink._add(m.f32(b + AiTactics.B_DEADLINE), 20.0))
	var own := _own(t, b)
	m.w32(b + B_S, 4 if m.u8(own + F_FLAG_E) == 1 and m.u16(own + F_V2C) != 0x14 else 0)
	m.w8(b + B_ANSWER, 1)
	m.w8(b + B_LEAD, 2)
	m.w8(b + B_TIMER, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_ARG, 0)


## FUN_00245b28: in the state 4 the guard's request until the opponent's flag 0x39; else the state 0xd times the frames to
## the attack's end less `+0x14fd` and answers (0xe), the request 0x40 more than 6 frames ahead.
static func _update_25(t: AiThink, b: int) -> int:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	if m.u32(b + B_S) == 4:
		AiTactics.add_time(t, b)
		if _past(t, b) or m.u8(o + F_FLAG_39) == 1:
			AiTactics.finish(t, b)
		else:
			AiTactics.guard_request(t, b, own)
		return 0
	if AiTactics.gate(t, b) == 0:
		return 0
	var over := 1 if m.u16(o + F_V10) != 0 else 0
	if m.u8(own + F_FLAG_E) == 1:
		over = 3
	if m.u32(b + B_S) == S_STEP_AIM:
		var n := AiThink._add(m.f32(b + B_COUNT), 1.0)
		m.wf(b + B_COUNT, n)
		if 1.0 < n and m.u16(own + F_V16) == 0:
			over = 2
		if 90.0 < n:
			over = 1
		if over == 0:
			m.w32(b + AiThink.B_REQUEST, 0)
			return 0
	AiTactics.add_time(t, b)
	if _past(t, b) or over != 0:
		AiTactics.finish(t, b)
		return 0
	if m.u32(b + B_S) == S_STEP_AIM:
		return 0
	if m.u32(b + B_S) != S_AIMED:
		_aim_25(t, b)
	if 1.0 < AiTactics.FRAME_STEP and m.s8(b + B_LEAD) == 2:
		m.w8(b + B_LEAD, 3)
	var left := 999
	var rec := m.u32(o + F_ATTACK)
	if rec != 0:
		var clock := AiThink._cvt_w(m.f32(o + F_CH1_CLOCK))
		var end := m.s16(rec + REC_ACTIVE)
		if m.u16(o + F_V16) == 0xf:
			end = END_25.get(m.s16(own + F_CHAR), END_25_ELSE)
		var lead := m.s8(b + B_LEAD)
		left = end - clock - lead
		if not (clock < end - lead):
			m.w8(b + B_TIMER, 1)
	if m.s8(b + B_TIMER) != 0:
		if m.s8(b + B_ANSWER) == 1:
			_answer(t, b)
		else:
			_any_answer(t, b)
		m.w32(b + B_COUNT, 0)
		m.w32(b + B_S, S_STEP_AIM)
		return 0
	if not (10.0 < _time(t, b)) and m.u8(own + F_FLAG_1_PREV) == 0:
		m.w32(b + AiThink.B_REQUEST, 0)
	else:
		m.w32(b + AiThink.B_REQUEST, 0x40 if 6.0 < float(left) else 0)
	return 0


## 0x25's draws by FUN_0022daf8's level, three more a step of think's second draw `+0x1a30`.
static func _aim_25(t: AiThink, b: int) -> void:
	var m := t.m
	m.w8(b + B_ANSWER, 1)
	m.w8(b + B_LEAD, 2)
	m.w8(b + B_TIMER, 0)
	var lv := t.level(b)
	var i := (m.s32(b + AiThink.B_FALLBACK) * 3 + lv) & GameRng.M32
	var row: Array = ANSWER_25[i] if i < ANSWER_25.size() else [100.0, 100.0, 0]
	m.w8(b + B_ANSWER, 1 if _draw100(t) < row[0] else 0)
	if _draw100(t) < row[1]:
		m.w8(b + B_LEAD, t.vm.rng.ai_rand(row[2]) + 2)
	else:
		m.w8(b + B_TIMER, 1)
	var v := m.u16(_opp(t, b) + F_V16)
	if v == 0xf or v == 0xd:
		var n := t.vm.rng.ai_rand(row[2])
		m.w8(b + B_TIMER, 0)
		m.w8(b + B_LEAD, n + 2)
	m.w32(b + B_S, S_AIMED)


## FUN_002460f8.
static func _start_26(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x26)
	var m := t.m
	m.w8(b + B_LEAD, 2)
	m.w8(b + B_ANSWER, 1)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_ARG, 0)
	m.w32(b + B_S, 0)
	m.w8(b + B_TIMER, 0)
	m.w8(b + B_EARLY, 0)
	m.w32(b + B_COUNT, 0)
	var v := m.u16(_own(t, b) + F_V10)
	if BASE_26.has(v):
		m.w8(b + B_BASE, BASE_26[v])
	m.w8(b + B_HELD_ON, 0)
	m.w8(b + B_HOLD, 0)


## FUN_002461d0: the state 0xd counts down to the answer (its own count `+0x14fe`, or the attack's end less `+0x14fd`),
## the state 0xe waits for the answer to land.
static func _update_26(t: AiThink, b: int) -> int:
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	var over := 0
	AiTactics.add_time(t, b)
	if m.u32(b + B_S) == S_STEP_AIM:
		var n := AiThink._add(m.f32(b + B_COUNT), 1.0)
		m.wf(b + B_COUNT, n)
		if 1.0 < n:
			over = 2
			if m.u16(own + F_V16) != 0:
				over = 0
			if m.u16(own + F_V10) == 0:
				over = 2
			if m.u16(o + F_V10) != 0 and m.s8(b + B_HELD_ON) == 0:
				m.w8(b + B_HELD_ON, 1)
				m.wf(b + AiTactics.B_DEADLINE, AiThink._add(_time(t, b), float(m.s8(b + B_HOLD))))
		if _past(t, b) and m.s8(b + B_TIMER) < 0 and m.u16(own + F_V10) == 0:
			over = 1
		if 90.0 < m.f32(b + B_COUNT):
			over = 1
		if over == 0:
			m.w32(b + AiThink.B_REQUEST, 0)
			return 0
	if _past(t, b) and m.u32(b + B_S) == S_AIMED and m.u16(own + F_V10) == 0:
		over = 1
	if 1.0 < _time(t, b) and m.u16(own + F_V0C) != 0:
		over = 1
	if 0.0 < _time(t, b) and m.u8(own + F_FLAG_E) == 1 and m.u16(own + F_V2C) != 0x14:
		over = 3
	if _past(t, b) and over != 0:
		AiTactics.finish(t, b)
		return 0
	if m.u32(b + B_S) == S_STEP_AIM:
		return 0
	if m.u32(b + B_S) != S_AIMED:
		_aim_26(t, b)
	if m.s8(b + B_EARLY) == 0:
		var rec := m.u32(o + F_ATTACK)
		if rec != 0 and not (AiThink._cvt_w(m.f32(o + F_CH1_CLOCK)) < m.s16(rec + REC_ACTIVE) - m.s8(b + B_LEAD)):
			m.w8(b + B_TIMER, 1)
	if m.s8(b + B_TIMER) != 1:
		m.w32(b + AiThink.B_REQUEST, 0)
		m.w8(b + B_TIMER, (m.u8(b + B_TIMER) - 1) & 0xff)
		return 0
	if m.s8(b + B_ANSWER) == 1:
		_answer(t, b)
	else:
		_any_answer(t, b)
	var request := m.u32(b + AiThink.B_REQUEST)
	m.w32(b + B_S, S_STEP_AIM)
	m.w32(b + B_COUNT, 0)
	if request == 0x2000 or request == 0x4000:
		m.w8(b + B_HOLD, HOLD_LOW)
	elif request == 0x8000 or request == 0x10000:
		m.w8(b + B_HOLD, HOLD_HIGH)
	return 0


## 0x26's draws by the level.
static func _aim_26(t: AiThink, b: int) -> void:
	var m := t.m
	var clock := AiThink._cvt_w(m.f32(_own(t, b) + F_CH1_CLOCK))
	m.w8(b + B_LEAD, 2)
	m.w8(b + B_ANSWER, 1)
	m.w8(b + B_EARLY, 1)
	m.w8(b + B_TIMER, 0)
	var lv := t.level(b)
	var row: Array = ANSWER_26[lv] if lv < ANSWER_26.size() else [100.0, 100.0, 100.0, 100.0]
	if _draw100(t) < row[0]:
		m.w8(b + B_EARLY, 0)
		m.w8(b + B_ANSWER, 1 if _draw100(t) < row[1] else 0)
		if _draw100(t) < row[3]:
			m.w8(b + B_LEAD, 2)
		elif _draw100(t) < row[2]:
			m.w8(b + B_LEAD, t.vm.rng.ai_rand(4) + 2)
		else:
			m.w8(b + B_TIMER, t.vm.rng.ai_rand(6) + 3)
	if m.s8(b + B_TIMER) > 0:
		m.w8(b + B_TIMER, (m.u8(b + B_TIMER) + m.u8(b + B_BASE) - clock) & 0xff)
		var at := AiThink._add(_time(t, b), float(m.s8(b + B_TIMER)))
		m.wf(b + AiTactics.B_DEADLINE, AiThink._add(at, 1.0))
	m.w32(b + B_S, S_AIMED)


## ================================================================================================ 0x27 .. 0x2d

## FUN_00246878 / FUN_00246d60: a step to the open side; by the level the state 4, and 0xe with FUN_0022f240's weight.
static func _start_seek(t: AiThink, b: int, action: int) -> void:
	_start_wait(t, b, action)
	var m := t.m
	m.w32(b + B_WORD, _step_word(AiTactics.side_step(t, b)))
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_ARG, 0)
	var lv := t.level(AiBrain.brain(m.s8(_own(t, b) + F_SIDE)))
	m.w32(b + B_S, 0)
	var four := lv >= SEEK_27.size()
	if lv >= 1 and lv < SEEK_27.size():
		four = t.vm.rng.ai_float() < AiThink._bits(SEEK_27[lv])
	if four:
		m.w32(b + B_S, 4)
		var weight := AiThink._mul(float(t.fallback_seen(b, 0)), 0.25)
		if t.vm.rng.ai_float() < weight:
			m.w32(b + B_S, S_STEP_AIM)


## FUN_00246a48 / FUN_00246f30: the step, the state 4's request 0x40 and the state 0xe's answer to an attack of value 0x2a
## 0x12; it ends past the wait, near the ring's edge (area word +0x18 at most 0.01, or within 0.3 below +0x1c) or held.
static func _update_seek(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	var own := _own(t, b)
	var o := _opp(t, b)
	AiTactics.add_time(t, b)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	if t.cmd.query(b, own, 3) == 0:
		m.w32(b + AiThink.B_DIRS, 0)
	var side_brain := AiBrain.brain(m.s8(own + F_SIDE))
	if m.u32(b + B_S) == 4 and m.u16(o + F_V2A) == 0x12:
		if t.cmd.query(side_brain, o, 0x18) == 0:
			m.w32(b + AiThink.B_DIRS, 0)
			m.w32(b + AiThink.B_REQUEST, 0x40)
	if m.u32(b + B_S) == S_STEP_AIM and m.u16(o + F_V2A) == 0x12:
		var ahead := FAR_FRAMES
		var rec := m.u32(o + F_ATTACK)
		if rec != 0:
			ahead = float(m.s16(rec + REC_ACTIVE) - AiThink._cvt_w(m.f32(o + F_CH1_CLOCK)))
		var rate := m.f32(o + F_CH1_RATE)
		if rate < 1.0:
			var r := t.vm.rng.ai_float()
			var extra := AiThink._mul(AiThink._mul(AiThink._mul(ahead, AiThink._div(1.0, rate)), 0.5), r)
			ahead = AiThink._add(ahead, extra)
		if ahead <= 4.0 and 0.0 <= ahead:
			for e in [[0x15, 0x2000], [0x16, 0x4000], [0x18, 0x4000], [0x19, 0x2000]]:
				if t.cmd.query(side_brain, o, e[0]) != 0:
					m.w32(b + AiThink.B_REQUEST, e[1])
		elif 6.0 <= ahead:
			m.w32(b + AiThink.B_REQUEST, 0x40)
	var near := absf(m.f32(b + AiThink.B_AREA))
	var over := 0
	if near <= AiThink._bits(0x3c23d70a):
		over = 1
	else:
		var other := absf(m.f32(b + AiThink.B_AREA + 4))
		if near < other and absf(AiThink._add(other, -near)) < AiThink._bits(0x3e999999):
			over = 1
	if t.timed(b, -1) != 0:
		over = 2
	if _past(t, b) or over != 0:
		AiTactics.finish(t, b)
	return 0


## FUN_00247240.
static func _start_29(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x29)
	var m := t.m
	m.w32(b + B_WORD, 8)
	m.wf(b + B_OFFSET, m.f32(b + AiThink.B_AREA + 8))
	m.w32(b + B_ARG, 0)
	m.w32(b + AiThink.B_SECOND, 0)


## FUN_002472b0: walks until the area word +0x20 passes 3.6 or moved 1.5 from its start, the fighters part beyond 3.0 or the
## fighter is held.
static func _update_29(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	AiTactics.add_time(t, b)
	var edge := m.f32(b + AiThink.B_AREA + 8)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	var over := 0
	if AiThink._bits(0x40666666) < absf(edge) or 1.5 < absf(AiThink._add(m.f32(b + B_OFFSET), -edge)) \
			or 3.0 < m.f32(_own(t, b) + F_DIST):
		over = 1
	if t.timed(b, -1) != 0:
		over = 2
	if _past(t, b) or over != 0:
		AiTactics.finish(t, b)
	return 0


## FUN_00249ed0: with own flag 3 (but in value 1 0xb / 0xc) the request 0x80 or 0x2000 by the sensor 0x18; past 30 frames or
## without the flag the second word 0x40 and the end.
static func _update_2a(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	var own := _own(t, b)
	if m.u8(own + F_FLAG_3) != 0:
		var v := m.u16(own + F_V1)
		if v != 0xc and v != 0xb:
			m.w32(b + AiThink.B_REQUEST, 0x80 if t.cmd.query(b, _opp(t, b), 0x18) != 0 else 0x2000)
	if 30.0 < _time(t, b) or m.u8(_own(t, b) + F_FLAG_3) == 0:
		m.w32(b + AiThink.B_SECOND, 0x40)
		_end(t, b)
	return 0


## FUN_0024a040: the step held until 300 frames, the fighter's flag 3 gone or held.
static func _update_2b(t: AiThink, b: int) -> int:
	AiTactics.add_time(t, b)
	if 300.0 < _time(t, b) or t.m.u8(_own(t, b) + F_FLAG_3) == 0 or t.timed(b, -1) != 0:
		_stop_walk(t, b)
	else:
		t.m.w32(b + AiThink.B_SECOND, 0)
	return 0


## FUN_00249f70: the direction 8 until 120 frames, flag 3 gone or held.
static func _update_2c(t: AiThink, b: int) -> int:
	AiTactics.add_time(t, b)
	if 120.0 < _time(t, b) or t.m.u8(_own(t, b) + F_FLAG_3) == 0 or t.timed(b, -1) != 0:
		_stop_walk(t, b)
	else:
		t.m.w32(b + AiThink.B_SECOND, 0)
		t.m.w32(b + AiThink.B_DIRS, 8)
	return 0


## FUN_0024a118: once FUN_00240488 holds the request 0x40 (state 4), and the next frame the end.
static func _update_2d(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	if m.u32(b + B_S) == 4:
		m.w32(b + B_S, 0)
		_stop(t, b)
		return 0
	if free_to_step(t, _own(t, b)) and m.u32(b + B_S) == 0:
		m.w32(b + B_S, 4)
		m.w32(b + AiThink.B_REQUEST, 0x40)
	var over := m.u8(_own(t, b) + F_FLAG_3) == 0 or t.timed(b, -1) != 0
	if _past(t, b) or over:
		_stop(t, b)
	return 0


## ================================================================================================ 0x2e, 0x2f

## FUN_0024a220: the second direction `+0x1570` by the open side and a draw of 5, the first by a draw of 20.
static func _start_2e(t: AiThink, b: int, action: int) -> void:
	var m := t.m
	var r := t.vm.rng.ai_rand(5)
	var side := AiTactics.side_step(t, b)
	var second := 0
	if action == 0x2f:
		second = 5 if side == 1 else 6
	elif side == 1:
		second = 5 if r != 0 else 1
	else:
		second = 6 if r != 0 else 2
	m.w32(b + B_SIDE_WORD, second)
	var k := t.vm.rng.ai_rand(0x14)
	var first := 0
	if k < FIRST_2E.size():
		first = FIRST_2E[k]
	else:
		first = _step_word(AiTactics.side_step(t, b))
	m.w32(b + B_WORD, first)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_SUB, 0)


## FUN_0024a340: the first direction, the second while the fighter's combo counter `+0x3a5c` is positive; from 8 frames it goes on only while
## the own value 0x2c is 0xe or 7 and flag 3 is clear, and ends past 180 frames.
static func _update_2e(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	var own := _own(t, b)
	m.wf(b + B_SUB, AiThink._add(m.f32(b + B_SUB), AiTactics.FRAME_STEP))
	m.w32(b + AiThink.B_DIRS, m.u32(b + (B_SIDE_WORD if m.s32(own + F_COMBO) > 0 else B_WORD)))
	if m.f32(b + B_SUB) < 8.0:
		return 0
	var v := m.u16(own + F_V2C)
	if (v == 0xe or v == 7) and m.u8(own + F_FLAG_3) == 0:
		if 180.0 < _time(t, b):
			_stop_walk(t, b)
		else:
			m.w32(b + AiThink.B_SECOND, 0)
	else:
		_stop_walk(t, b)
	return 0


## ================================================================================================ 0x30 .. 0x34

## FUN_00244f60: 0x30 .. 0x32 the request of `+0x1558` (0x32 drawn of two), 0x33 the state 0x15.
static func _start_30(t: AiThink, b: int, action: int) -> void:
	_clear_gate(t, b)
	var m := t.m
	match action:
		0x30:
			m.w32(b + B_REQ_WORD, 0x20000)
			m.w32(b + B_S, 0x12)
		0x31:
			m.w32(b + B_REQ_WORD, 0x100000)
			m.w32(b + B_S, 0x13)
		0x32:
			m.w32(b + B_S, 0x14)
			m.w32(b + B_REQ_WORD, 0x40000 if t.vm.rng.ai_float() < 0.5 else 0x80000)
		_:
			m.w32(b + AiThink.B_DIRS, 0)
			m.w32(b + B_S, 0x15)
			m.w32(b + B_REQ_WORD, 0)


## FUN_00245038: the request once (state 0x16), then the wait for value 1 0xb / 0xc (0x17) and the gate.
static func _update_30(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	var own := _own(t, b)
	var busy := m.u8(own + F_FLAG_4C) != 0 or m.u8(own + F_FLAG_4D) != 0
	var v := m.u16(own + F_V1)
	match m.s32(b + B_S):
		0x15:
			if busy:
				m.w32(b + AiThink.B_REQUEST, 0)
			else:
				m.w32(b + AiThink.B_DIRS, 0)
				AiTactics.finish(t, b)
		0x16:
			if v == 0xc or v == 0xb or (not busy and 30.0 < _time(t, b)):
				m.w32(b + B_S, 0x17)
			m.w32(b + AiThink.B_REQUEST, 0)
		0x17:
			if (v == 0xc or v == 0xb) and AiTactics.gate(t, b) == 0:
				return 0
			m.w32(b + AiThink.B_DIRS, 0)
			AiTactics.finish(t, b)
		_:
			m.w32(b + B_S, 0x16)
			m.w32(b + AiThink.B_REQUEST, m.u32(b + B_REQ_WORD))
			m.w32(b + AiThink.B_SECOND, 0)
	return 0


## FUN_00245170: 0xf or 0x10 by the opponent's value 0xf and a draw x 100 against `share`.
static func _grab_state(t: AiThink, o: int, share: float) -> int:
	var low := _draw100(t) < share
	if t.m.u16(o + F_V0F) == 1:
		return 0xf if low else 0x10
	return 0x10 if low else 0xf


## FUN_002451f0.
static func _start_34(t: AiThink, b: int) -> void:
	_clear_gate(t, b)
	var m := t.m
	m.wf(b + AiTactics.B_DEADLINE, 15.0)
	var o := _opp(t, b)
	var res := m.s16(o + F_RESOURCE)
	var late := (res == 0xc or res == 2) and m.u32(G_GRAB) == 1
	var lv := t.level(b)
	var row: Array = GRAB_34[lv] if lv < GRAB_34.size() else [100.0, 90.0, 100.0, 100.0]
	m.w32(b + B_S, _grab_state(t, o, row[1]) if _draw100(t) < row[0] else 0)
	var delay := 1
	if not (_draw100(t) < row[2]):
		delay = 4 if _draw100(t) < row[3] else 9
	m.w32(b + AiTactics.B_DELAY, delay + 9 if late else delay)
	m.w32(b + AiTactics.B_GATE, 1)


## FUN_00245410: with the key 1 the grab's request 0x200000 / 0x400000 (states 0xf / 0x10), then a frame of the pad cleared.
static func _update_34(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	var own := _own(t, b)
	AiTactics.add_time(t, b)
	if t.event(b, 1) == 0:
		m.w32(b + AiThink.B_DIRS, 0)
		AiTactics.finish(t, b)
		return 0
	match m.s32(b + B_S):
		0x11:
			m.w32(b + B_S, 0)
			m.w32(b + AiThink.B_SECOND, 1)
			t.cmd.set_fighter_pad(b, own, 0)
			m.w32(b + AiThink.B_REQUEST, 0)
		0:
			if _past(t, b):
				m.w32(b + AiThink.B_DIRS, 0)
				AiTactics.finish(t, b)
		0xf:
			m.w32(b + AiThink.B_REQUEST, 0x200000)
			m.w32(b + B_S, 0x11)
			m.w32(b + AiThink.B_SECOND, 0)
		0x10:
			m.w32(b + B_S, 0x11)
			m.w32(b + AiThink.B_REQUEST, 0x400000)
			m.w32(b + AiThink.B_SECOND, 0)
	return 0


## ================================================================================================ 0x35 .. 0x39

## FUN_00247560: back (4) and / or the open side by a draw of 6; back alone against character 0x12 in motion 0x1a8 or value
## 0x2a 0x16.
static func _start_35(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x35)
	var m := t.m
	m.w32(b + B_WORD, 0)
	var r := t.vm.rng.ai_rand(6)
	if r >= 3:
		m.w32(b + B_WORD, 4)
	else:
		if r < 2:
			m.w32(b + B_WORD, 4)
		var side := AiTactics.side_step(t, b)
		m.w32(b + B_WORD, m.u32(b + B_WORD) | _step_word(side))
	var o := _opp(t, b)
	if (m.s16(o + F_CHAR) == 0x12 and m.s16(o + F_CH1_MOTION) == 0x1a8) or m.u16(o + F_V2A) == 0x16:
		m.w32(b + B_WORD, 4)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_ARG, 0)
	m.w32(b + B_BAND, AiEvents.band(t, 0.0, _own(t, b)))


## The walkers' end: past the wait, held, or the tactic's own `over`.
static func _walk_end(t: AiThink, b: int, over: bool) -> int:
	if t.timed(b, -1) != 0:
		over = true
	if _past(t, b) or over:
		AiTactics.finish(t, b)
	return 0


## FUN_00247678: until the band leaves the start's inside the reach, or the near band.
static func _update_35(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	var own := _own(t, b)
	AiTactics.add_time(t, b)
	var word := m.u32(b + B_WORD)
	m.w32(b + AiThink.B_DIRS, word)
	if word & 2 and m.u8(own + F_FLAG_2) == 1:
		m.w32(b + AiThink.B_DIRS, 0)
	var band := AiEvents.band(t, 0.0, own)
	var over := band == 0
	if band != m.s32(b + B_BAND) and m.f32(own + F_DIST) < reach(t, own):
		over = true
	return _walk_end(t, b, over)


## FUN_002477f8: until the band leaves the start's outside the reach, or the farthest band.
static func _update_36(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	var own := _own(t, b)
	AiTactics.add_time(t, b)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	var band := AiEvents.band(t, 0.0, own)
	var over := band == 3
	if band != m.s32(b + B_BAND) and reach(t, own) < m.f32(own + F_DIST):
		over = true
	return _walk_end(t, b, over)


## FUN_00247950: until the farthest band.
static func _update_37(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	AiTactics.add_time(t, b)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	return _walk_end(t, b, AiEvents.band(t, 0.0, _own(t, b)) == 3)


## FUN_002479f8: towards the centre of the stage, relative to the fighters' line; within 1.5 m of it a frame's wait.
static func _start_38(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x38)
	var m := t.m
	var own := _own(t, b)
	if t.flat_length(own + F_PLACE) < 1.5:
		m.w32(b + B_WORD, 0)
		m.wf(b + AiTactics.B_DEADLINE, 1.0)
	else:
		var a := m.f32(MotionVM.g(G_YAW))
		if m.s8(own + F_SIDE) == 1:
			a = AiThink._add(a, 0.5)
			if 0.5 < a:
				a = AiThink._add(a, -1.0)
		var d := AiThink._add(VuTrig.atan_t(-m.f32(own + F_PLACE + 8), -m.f32(own + F_PLACE)), -a)
		if 0.5 < d:
			d = AiThink._add(d, -1.0)
		if d < -0.5:
			d = AiThink._add(d, 1.0)
		var word := 8
		if -0.125 <= d and d < 0.125:
			word = 4
		elif -0.375 <= d and d < -0.125:
			word = 1
		elif 0.125 <= d and d < 0.375:
			word = 2
		m.w32(b + B_WORD, word)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + B_S, 0xb)
	m.w32(b + B_ARG, 0)
	m.w32(b + B_BAND, AiEvents.band(t, 0.0, own))


## FUN_00247bd0.
static func _update_38(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	AiTactics.add_time(t, b)
	m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	return _walk_end(t, b, m.u32(b + B_S) == 0)


## FUN_00247428: the step (a still frame first); on the key 0x2f the command 0x1b.
static func _update_39(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	if m.u32(b + B_PHASE) == 0:
		m.w32(b + AiThink.B_DIRS, 0)
		m.w32(b + B_PHASE, 1)
	else:
		m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	AiTactics.add_time(t, b)
	if (_past(t, b) and m.u32(b + AiThink.B_END_A) == 0) or t.timed(b, 2) != 0:
		m.w32(b + AiThink.B_DIRS, 0)
		AiTactics.finish(t, b)
		return 0
	if t.event(b, KEY_GRAB_WAIT) != 0 and m.u32(b + AiThink.B_END_A) == 0:
		_pick(t, b, COMMAND_STRIKE, 1)
	if m.u32(b + AiThink.B_END_A) != 0:
		return AiTactics.command(t, b, COMMAND_STRIKE)
	return 0


## ================================================================================================ 0x3b .. 0x3d

## FUN_00249c68: the step until past the wait, held or the key 0xf; the opponent's flag 0x39 sets `+0x16c4`.
static func _update_3b(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	var m := t.m
	AiTactics.add_time(t, b)
	if t.timed(b, -1) != 0 or _past(t, b):
		AiTactics.finish(t, b)
		return 0
	if m.u8(_opp(t, b) + F_FLAG_39) == 1 and m.u32(b + AiThink.B_OPP_NEW) == 0:
		m.w32(b + AiThink.B_OPP_DOWN, 1)
	if t.event(b, 0xf) != 0:
		AiTactics.finish(t, b)
	else:
		m.w32(b + AiThink.B_DIRS, m.u32(b + B_WORD))
	return 0


## FUN_0024a460: waits for the key of `+0x1a24`.
static func _update_3c(t: AiThink, b: int) -> int:
	if AiTactics.gate(t, b) == 0:
		return 0
	AiTactics.add_time(t, b)
	var over := t.event(b, t.m.u16(b + B_WAIT_KEY)) != 0
	if t.timed(b, -1) != 0:
		over = true
	if _past(t, b) or over:
		AiTactics.finish(t, b)
	return 0


## FUN_0024a518.
static func _start_3d(t: AiThink, b: int) -> void:
	_start_wait(t, b, 0x3d)
	var m := t.m
	m.w32(b + AiThink.B_SECOND, 0)
	var lv := t.level(AiBrain.brain(m.s8(_own(t, b) + F_SIDE)))
	var row: Array = PERIOD_3D[lv] if lv < PERIOD_3D.size() else [0, 2]
	var period: int = row[1]
	if row[0] != 0:
		period += t.vm.rng.ai_rand(row[0])
	m.w32(b + B_REPEAT, period)
	m.w32(b + B_SIDE_WORD, 1)
	m.w32(b + AiTactics.B_DELAY, period)


## FUN_0024a628: while the own flag 0x4e a tap of `+0x1570` every `+0x1580` frames; its end sets the wait again, and without
## the flags 0x4c / 0x4d the request 0x40.
static func _update_3d(t: AiThink, b: int) -> int:
	var m := t.m
	AiTactics.add_time(t, b)
	var lv := t.level(AiBrain.brain(m.s8(_own(t, b) + F_SIDE)))
	var own := _own(t, b)
	var over := false
	if m.u8(own + F_FLAG_4E) == 1:
		var n := m.s32(b + AiTactics.B_DELAY) - 1
		m.w32(b + AiTactics.B_DELAY, n)
		if n <= 0:
			if m.u32(b + B_SIDE_WORD) == 1:
				m.w32(b + AiThink.B_DIRS, 1)
			else:
				m.w32(b + B_SIDE_WORD, 2)
				m.w32(b + AiThink.B_DIRS, 2)
			m.w32(b + AiTactics.B_DELAY, m.u32(b + B_REPEAT))
		else:
			m.w32(b + AiThink.B_DIRS, 0)
	else:
		if m.u8(own + F_FLAG_4E_PREV) != 0:
			var at := AiThink._add(_time(t, b), 10.0)
			at = AiThink._add(at, float(t.vm.rng.ai_rand(6)))
			m.wf(b + AiTactics.B_DEADLINE, AiThink._add(at, -float(lv * 2)))
		if m.u8(own + F_FLAG_4C) == 0 and m.u8(own + F_FLAG_4D) == 0:
			m.w32(b + AiThink.B_REQUEST, 0x40)
			m.w32(b + B_S, 4)
			m.w32(b + AiThink.B_DIRS, 0)
			m.w32(b + B_SIDE_WORD, 0)
		else:
			over = true
	if _past(t, b) or over:
		AiTactics.finish(t, b)
	return 0
