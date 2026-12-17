class_name AiTacticsGuard
extends RefCounted
## The guard tactics, actions 0x22, 0x24 and 0x3a (docs/07-fighter-state-and-move-system.md 1.11; B03): the start
## FUN_00247fd0 and the update 0x2483f0.  The update walks the state `+0x1548` (0 watch, 1 wait then block, 2 .. 6 and 10 hold
## 0x40, 7 and 8 answer the sensors, 9 nothing, 0xb step aside, 0xc) and may hand the frame to a command (0xc or 0x10,
## `+0x166c`, run by FUN_00244c70) while `+0x1658` counts down.

const S_STATE := 0x1548
const B_AIM := 0x154c                     # float: the frames before the block, state 0xb's count
const B_SIDE := 0x1554                    # state 0xb's direction (1 / 2)
const B_PHASE := 0x1588                   # u16: state 0xb's phase
const B_THROWN := 0x158c                  # the opponent's value 0xa was 1
const B_DRAWN := 0x159b                   # s8: a command was drawn; no more draws of command 0xc
const B_WAIT := 0x159c                    # s8: counts down from 3; below 0 command 0xc is drawn
const B_ANSWERED := 0x159d                # s8: command 0x10 was drawn
const B_ASKED := 0x159e                   # s8: state 8 was drawn once
const B_TRIES := 0x15a0                   # state 1's frames with sensor 0x16
const B_ARG := 0x166c                     # the command to run

const F_FLAG_3 := AiTactics.F_FLAGS + 3
const F_V1 := AiTactics.F_VALUES + 2 * 1
const F_V3 := AiTactics.F_VALUES + 2 * 3
const F_V10 := AiTactics.F_VALUES + 2 * 0xa
const F_V2A := AiTactics.F_V2A
const F_STANCE25 := AiTactics.F_STANCE25
const F_FLAG_E := AiTactics.F_FLAG_E
const F_FLAG_F := AiTactics.F_FLAG_F
const F_FLAG_20 := AiTactics.F_FLAGS + 0x20
const F_FLAG_21 := AiTactics.F_REELS
const F_FLAG_22 := AiTactics.F_FLAGS + 0x22
const F_FLAG_23 := AiTactics.F_FLAGS + 0x23
const F_FLAG_39 := AiTactics.F_FLAGS + 0x39
const F_V2A_BYTE := 0x25f8                # u8: value 0x2a's low byte of the previous frame
const F_V3_BYTE := 0x25d1                 # u8: value 3's
const F_V25_BYTE := 0x25e4                # u8: value 0x16's
const F_V2C := AiTactics.F_V2C
const REC_PLAIN := 0x3c                   # the motion record's word -1 test
const REC_ACTIVE := 0x36                     # s16: the attack record's first active frame

# the keys the answer waits for
const KEYS := [0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x32]
# the motions of character 0xc the update reacts to by the bearing
const SPIN_MOTIONS := [0x162, 0x177, 0x179, 0x17a, 0x17b]
const BEARING_HIGH := 0x3d4ccccc          # 0.05 turns
const BEARING_LOW := 0xbf199999           # -0.6
const SPECIAL_REACH := 0x3fe66666         # 1.8 m
const BLOCK_LEAD := 0x40c33333            # 6.1 frames
const FAR_FRAMES := 200.0
const SHARE_CAP := 0x3f333333             # 0.7
const SHARE_STEP := 0x3e4ccccc            # 0.2

# the start's limits by the level: [times the count C, plus]; the last for 6 and more
const START_OPEN := [[0.0, 25.0], [2.0, 35.0], [5.0, 55.0], [5.0, 68.0], [5.0, 80.0], [5.0, 95.0], [0.0, 105.0]]
const START_LOW := [[0.0, 1.0], [15.0, 5.0], [30.0, 15.0], [45.0, 25.0], [40.0, 40.0], [50.0, 50.0]]
# the update's thresholds of a draw x 100 by the level (the last for the higher ones)
const DRAW_C := [5.0, 10.0, 20.0, 30.0, 50.0]                               # command 0xc
const DRAW_8 := [10.0, 50.0, 65.0, 75.0, 90.0, 100.0]                       # state 8
const DRAW_10 := [20.0, 40.0, 50.0, 70.0, 80.0, 95.0]                       # command 0x10
# [the draw's factor, the base]: base - factor x draw - weight against the frames (the last for 6 and more)
const BLOCK_15 := [[30.0, 50.0], [20.0, 40.0], [10.0, 35.0], [5.0, 30.0], [5.0, 30.0], [5.0, 25.0], [10.0, 20.0]]
const BLOCK_18 := [[20.0, 45.0], [10.0, 38.0], [10.0, 33.0], [5.0, 28.0], [5.0, 25.0], [5.0, 20.0], [10.0, 20.0]]
const STEP_AT := [[6.0, 40.0], [5.0, 40.0], [4.0, 35.0], [3.0, 30.0], [2.0, 30.0], [2.0, 27.0], [0.0, 25.0]]
const THROWN_AT := [0.0, 0.0, 5.0, 20.0, 30.0, 50.0]                        # sensor 0x14's draw x 100


## FUN_00247fd0.
static func start(t: AiThink, b: int) -> void:
	var m := t.m
	var d := t.vm.rng.ai_float()
	m.wf(b + AiTactics.B_DEADLINE, AiThink._add(AiThink._mul(VuTrig.cos_t(d), AiThink._bits(0x411fffff)), 50.0))
	var own := m.u32(b + AiThink.B_FIGHTER)
	m.w32(b + S_STATE, 7 if m.u8(own + F_FLAG_E) == 1 else 0)
	var lv := _own_level(t, own)
	var draw := AiThink._mul(t.vm.rng.ai_float(), 100.0)
	var o := m.u32(b + AiThink.B_OPPONENT)
	var thrown := float(m.s32(b + AiThink.B_COUNT_C)) if m.u16(o + F_V2A) == 0xe else 0.0
	var open := m.u8(own + F_FLAG_3) != 0
	var stance := m.u16(o + F_STANCE25)
	if stance == 0xf or stance == 0xd:
		lv += 2
	var limit: Array = START_OPEN[mini(lv, START_OPEN.size() - 1)]
	if draw <= AiThink._add(AiThink._mul(thrown, limit[0]), limit[1]):
		open = true
	if not open:
		m.w32(b + AiThink.B_REQUEST, 0)
		m.w32(b + S_STATE, 9)
		_start_end(m, b)
		return
	var request := 0x40
	if m.u16(o + F_V2A) == 0xe and lv >= 2:
		var d2 := AiThink._mul(t.vm.rng.ai_float(), 100.0)
		var low: Array = START_LOW[mini(lv, START_LOW.size() - 1)]
		if d2 <= AiThink._add(AiThink._mul(thrown, low[0]), low[1]):
			request = 0x80
	m.w32(b + AiThink.B_REQUEST, request)
	var cap := 0.5
	var share := m.s32(b + AiThink.B_COUNT_B)
	var special := _special(m, o)
	if m.u16(o + F_V2A) == 0x16 or special:
		cap = AiThink._bits(SHARE_CAP)
		share += 2 * lv
	if m.u16(o + F_V2A) == 0x19:
		share += lv
	if share >= 4:
		var d3 := t.vm.rng.ai_float()
		if d3 < minf(AiThink._mul(float(share - 3), AiThink._bits(SHARE_STEP)), cap):
			m.w32(b + AiThink.B_REQUEST, 0x40)
			m.w32(b + S_STATE, 1)
	_start_end(m, b)


static func _start_end(m: EeMem, b: int) -> void:
	m.w32(b + B_ARG, 0)
	m.w8(b + B_WAIT, 3)
	m.w32(b + B_THROWN, 0)
	m.w32(b + B_AIM, 0)
	m.w8(b + B_DRAWN, 0)
	m.w8(b + B_ANSWERED, 0)
	m.w8(b + B_ASKED, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + AiThink.B_END_A, 0)


## The update 0x2483f0.
static func update(t: AiThink, b: int) -> int:
	var m := t.m
	var left := m.s32(b + AiThink.B_END_A)
	if left != 0:
		left = maxi(left - 1, 1)
		m.w32(b + AiThink.B_END_A, left)
		if left == 1:
			return AiTactics.command(t, b, m.u16(b + B_ARG))
	var own := m.u32(b + AiThink.B_FIGHTER)
	var o := m.u32(b + AiThink.B_OPPONENT)
	if m.u8(own + F_FLAG_3) != 0 and not m.u16(own + F_V1) in [0xc, 0xb] and m.s32(b + S_STATE) != 9:
		m.w32(b + AiThink.B_REQUEST, 0x80 if t.cmd.query(b, o, 0x18) != 0 else 0x2000)
		if t.level(b) >= 3:
			m.w32(b + S_STATE, 7)
		return 0
	AiTactics.add_time(t, b)
	if _open_command(t, b, own, o):
		return 0
	if m.u16(o + F_V10) == 1 and m.u32(b + B_THROWN) != 1:
		m.w32(b + B_THROWN, 1)
	var turn := _turn(t, b, own, o)
	turn = _answer(t, b, own, o, turn)
	if turn != 0:
		var n := m.s32(b + AiThink.B_END_A)
		if n == 0:
			AiTactics.finish(t, b)
			return 0
		return AiTactics.command(t, b, m.u16(b + B_ARG)) if n < 2 else 0
	return _guard(t, b, own, o)


## The first draw of command 0xc: against value 0x16 3 (or character 0x12 in motion 0x144 within 1.8 m) the count `+0x159c`
## runs down; below 0 the level draws it, and unless the command starts the deadline moves 30 frames.  True when it started.
static func _open_command(t: AiThink, b: int, own: int, o: int) -> bool:
	var m := t.m
	var near := (m.s16(o + AiThink.F_CHAR) == 0x12 and m.s16(o + AiThink.F_CH1_MOTION) == 0x144
			and m.f32(own + AiThink.F_DIST) < AiThink._bits(SPECIAL_REACH))
	if m.s8(b + B_DRAWN) != 0 or (m.u16(o + F_STANCE25) != 3 and not near) or m.s32(b + S_STATE) == 9:
		return false
	m.w8(b + B_WAIT, (m.u8(b + B_WAIT) - 1) & 0xff)
	var lv := t.level(b)
	var drawn := false
	if m.s8(b + B_WAIT) < 0:
		m.w8(b + B_DRAWN, 1)
		drawn = AiThink._mul(t.vm.rng.ai_float(), 100.0) <= DRAW_C[mini(lv, DRAW_C.size() - 1)]
	if drawn:
		m.w32(b + B_ARG, 0xc)
		if AiTactics.pick_command(t, b, 0xc):
			t.tactic_id(b, 0xc, -1)
			m.w32(b + AiThink.B_END_A, t.vm.rng.ai_rand(8 - lv) + 2)
			m.w32(b + AiTactics.B_COMMAND, 0)
			m.w32(b + AiThink.B_SECOND, 0)
			return true
	m.wf(b + AiTactics.B_DEADLINE, AiThink._add(m.f32(b + AiTactics.B_DEADLINE), 30.0))
	return false


## The states' turn: past the deadline (or by the opponent's flags) a reeling opponent makes the frame's turn 4 (state 8),
## 2 (state 7) or 1 (the others); one not reeling may draw state 8 and 60 frames more.
static func _turn(t: AiThink, b: int, own: int, o: int) -> int:
	var m := t.m
	var state := m.s32(b + S_STATE)
	var past := m.f32(b + AiTactics.B_DEADLINE) < m.f32(b + AiThink.B_TIME)
	var flagged := m.u8(o + F_FLAG_39) != 0
	if state == 7:
		if not past:
			if not (10.0 < m.f32(b + AiThink.B_TIME)) or (not flagged and m.u8(o + F_FLAG_23) == 0):
				return 0
		if not AiTactics.reels(t, o) or m.u16(o + F_STANCE25) == 7:
			return 2
		_draw_state_8(t, b, own)
		return 0
	if state == 8:
		if past or m.u8(o + F_FLAG_22) != 0 or flagged or m.u8(o + F_FLAG_23) != 0:
			if not AiTactics.reels(t, o) or m.u16(o + F_STANCE25) == 7:
				return 4
		return 0
	if not past:
		var held := t.timed(b, 3) != 0
		if not (held and m.u16(own + F_V2C) != 0x14) and not flagged:
			return 0
	if not AiTactics.reels(t, o) or m.u16(o + F_STANCE25) == 7:
		return 1
	if m.s8(b + B_ASKED) == 0 and state != 9:
		_draw_state_8(t, b, own)
		m.w8(b + B_ASKED, 1)
	return 0


static func _draw_state_8(t: AiThink, b: int, own: int) -> void:
	var m := t.m
	var lv := _own_level(t, own)
	if AiThink._mul(t.vm.rng.ai_float(), 100.0) <= DRAW_8[mini(lv, DRAW_8.size() - 1)]:
		m.w32(b + S_STATE, 8)
		m.wf(b + AiTactics.B_DEADLINE, AiThink._add(m.f32(b + AiThink.B_TIME), 60.0))


## The opponent's status draws and, on one of them or the keys 0x2d .. 0x32, the draw of command 0x10: -> the turn (3 with
## the command running, 1 when it has none).
static func _answer(t: AiThink, b: int, own: int, o: int, turn: int) -> int:
	var m := t.m
	var react := false
	if m.u16(o + F_V2A) == 0x1e and m.u8(o + F_V2A_BYTE) != 0x1e:
		react = t.vm.rng.ai_float() < 0.5
	if m.u16(o + F_V2A) == 0x14 and m.u8(o + F_V2A_BYTE) != 0x14:
		react = t.vm.rng.ai_float() < 0.5 or react
	if m.u16(o + F_V3) == 0x14 and m.u8(o + F_V3_BYTE) != 0x14:
		var motion := m.s16(o + AiThink.F_CH1_MOTION)
		var record := 0 if motion == -1 else t.vm.record(o, motion & 0xffff)
		if not (record != 0 and m.s32(record + REC_PLAIN) != -1):
			react = t.vm.rng.ai_float() < 0.5 or react
	var who := m.s16(o + AiThink.F_CHAR)
	if who == 0x11:
		if m.u16(o + F_V3) == 0x13 and m.u8(o + F_V3_BYTE) != 0x13:
			react = t.vm.rng.ai_float() < 0.5 or react
		if m.s16(o + AiThink.F_CH1_MOTION) == 0x15b and 35.0 < m.f32(o + AiThink.F_CH1_CLOCK):
			react = true
	if who == 7 and m.u16(o + F_V3) == 0x12 and m.u8(o + F_V3_BYTE) != 0x12:
		react = t.vm.rng.ai_float() < 0.5 or react
	if who == 0xc and m.s16(o + AiThink.F_CH1_MOTION) in SPIN_MOTIONS:
		var bearing := m.f32(o + AiThink.F_BEARING)
		if AiThink._bits(BEARING_HIGH) < bearing or bearing < AiThink._bits(BEARING_LOW):
			m.w8(b + B_ANSWERED, 0)
			react = true
			if m.u16(o + F_STANCE25) == 6:
				m.w16(o + F_STANCE25, 0)
	if m.s16(o + AiThink.F_CHAR) == 1 and m.s16(o + AiThink.F_CH1_MOTION) == 0x152:
		react = true
	if not (m.u16(o + F_STANCE25) == 0x23 and m.u8(o + F_V25_BYTE) != 0x23):
		var seen := false
		for key in KEYS:
			if t.event(b, key) != 0:
				seen = true
				break
		if not seen and not react:
			return turn
	if (m.s32(b + AiThink.B_END_A) != 0 or m.s8(b + B_ANSWERED) != 0 or m.u16(o + F_STANCE25) == 6
			or (m.u8(own + F_FLAG_E) != 0 and m.u8(own + F_FLAG_F) != 1)):
		return turn
	m.w8(b + B_DRAWN, 1)
	m.w8(b + B_ANSWERED, 1)
	var lv := _own_level(t, own)
	var scale := 33.0 if AiTactics.stun_gap(t, own) < 0 else 100.0
	if not (AiThink._mul(t.vm.rng.ai_float(), scale) <= DRAW_10[mini(lv, DRAW_10.size() - 1)]):
		return turn
	m.w32(b + B_ARG, 0x10)
	if not AiTactics.pick_command(t, b, 0x10):
		return 1
	t.tactic_id(b, 0x10, -1)
	m.w32(b + AiThink.B_END_A, t.vm.rng.ai_rand(0xc - lv) - mini(lv, 4) + 5)
	m.w32(b + AiTactics.B_COMMAND, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	return 3


## The frame without a turn: the states 0 and 7 time a block (sensor 0x15 or 0x18) and sensor 0x14's, state 0 sensor 0x10's
## step aside, then the state's own work.
static func _guard(t: AiThink, b: int, own: int, o: int) -> int:
	var m := t.m
	if m.u8(o + F_FLAG_39) != 0 and m.u32(b + AiThink.B_OPP_NEW) == 0:
		m.w32(b + AiThink.B_OPP_DOWN, 1)
	var lv := _own_level(t, own)
	var state := m.s32(b + S_STATE)
	if (state == 0 or state == 7) and m.u8(o + F_FLAG_39) == 0:
		var timed := 0
		if t.cmd.query(b, o, 0x15) != 0:
			timed = 0x15
		elif t.cmd.query(b, o, 0x18) != 0:
			timed = 0x18
		if timed != 0:
			var record := m.u32(o + AiThink.F_ATTACK)
			if record == 0 or not AiEvents._live(m, o + AiThink.F_CH1):
				m.w32(b + B_AIM, 0)
				m.w32(b + S_STATE, 1)
				m.w32(b + B_TRIES, 0)
				return 0
			if timed == 0x15:
				_block_high(t, b, own, o, record, lv)
			else:
				_block_low(t, b, o, record, lv)
		if t.cmd.query(b, o, 0x14) != 0:
			_block_thrown(t, b, lv)
	if t.cmd.query(b, o, 0x10) != 0 and m.s32(b + S_STATE) == 0:
		_step_aside(t, b, own, o, lv)
	return _state(t, b, own, o)


## Sensor 0x15's block: when the attack's frames to `+0x36` pass the level's draw (or 0x80 is held) the block waits for them
## less 6.1 .. 15.1 frames (state 1), else state 2.
static func _block_high(t: AiThink, b: int, own: int, o: int, record: int, lv: int) -> void:
	var m := t.m
	var clock := m.f32(o + AiThink.F_CH1_CLOCK)
	var end := float(m.s16(record + REC_ACTIVE))
	var frames := StageAnim.fpu_add(end, -clock)
	if FAR_FRAMES < frames:
		frames = AiThink._add(AiThink._mul(t.vm.rng.ai_float(), 10.0), 13.0)
		end = AiThink._add(frames, m.f32(o + AiThink.F_CH1_CLOCK))
	var hits := maxi(m.s32(b + AiThink.B_COUNT_A), 0)
	var feints := maxi(m.s32(b + AiThink.B_COUNT_C), 0)
	var weight := AiThink._mul(float(hits), float(maxi(lv, 3)))
	if m.u16(o + F_V2A) == 0xe:
		weight = AiThink._add(weight, AiThink._mul(float(feints), 10.0))
	if m.u16(o + F_V2A) == 0xf:
		weight = -100.0
	var late := _beats(t, BLOCK_15[mini(lv, BLOCK_15.size() - 1)], weight, end)
	if not late and m.u32(b + AiThink.B_REQUEST) != 0x80:
		m.w32(b + S_STATE, 2)
		return
	frames = _lead(t, frames)
	if m.u16(o + F_V2A) == 0xe:
		if feints != 0:
			frames = StageAnim.fpu_add(frames, -AiThink._add(AiThink._mul(t.vm.rng.ai_float(), 4.0), 5.0))
		if t.held(own) == 0 and late:
			AiTactics.count_down(t, b, AiThink.B_COUNT_C)
	AiTactics.count_down(t, b, AiThink.B_COUNT_A)
	m.w32(b + S_STATE, 1)
	m.wf(b + B_AIM, frames)
	m.w32(b + B_TRIES, 0)


## Sensor 0x18's block.
static func _block_low(t: AiThink, b: int, o: int, record: int, lv: int) -> void:
	var m := t.m
	var end := float(m.s16(record + REC_ACTIVE))
	var frames := StageAnim.fpu_add(end, -m.f32(o + AiThink.F_CH1_CLOCK))
	var share := maxi(m.s32(b + AiThink.B_COUNT_B), 0)
	var v := m.u16(o + F_V2A)
	if v == 0x19 or v == 0x16 or _special(m, o):
		share += lv
	var weight := AiThink._mul(float(mini(share, 3)), float(maxi(lv, 2)))
	if not _beats(t, BLOCK_18[mini(lv, BLOCK_18.size() - 1)], weight, end):
		m.w32(b + S_STATE, 2)
		return
	frames = _lead(t, frames)
	AiTactics.count_down(t, b, AiThink.B_COUNT_B)
	m.w32(b + S_STATE, 1)
	m.w32(b + B_TRIES, 0)
	m.wf(b + B_AIM, frames)


## base - factor x draw - weight < end.
static func _beats(t: AiThink, row: Array, weight: float, end: float) -> bool:
	var r := StageAnim.fpu_add(row[1], -AiThink._mul(t.vm.rng.ai_float(), row[0]))
	return StageAnim.fpu_add(r, -weight) < end


## The frames less a draw of clamp(frames - 9, 2, 9), less 6.1 (FUN_0012f658).
static func _lead(t: AiThink, frames: float) -> float:
	var span := clampf(StageAnim.fpu_add(frames, -9.0), 2.0, 9.0)
	var lead := AiThink._add(AiThink._mul(span, t.vm.rng.ai_float()), AiThink._bits(BLOCK_LEAD))
	return StageAnim.fpu_add(frames, -lead)


## Sensor 0x14: by the level a draw (below 4 only after the opponent's value 0xa was 1, at 4 and 5 or after it, always from
## 6) takes state 1 with up to 5 frames' wait, else state 2.
static func _block_thrown(t: AiThink, b: int, lv: int) -> void:
	var m := t.m
	var after := m.u32(b + B_THROWN) == 1
	var d := AiThink._mul(t.vm.rng.ai_float(), 100.0)
	var yes := false
	if lv < 4:
		yes = d < THROWN_AT[lv] and after
	elif lv < 6:
		yes = d < THROWN_AT[lv] or after
	else:
		yes = t.vm.rng.ai_float() < 50.0
	if not yes:
		m.w32(b + S_STATE, 2)
		return
	m.w32(b + S_STATE, 1)
	m.w32(b + B_TRIES, 0)
	m.wf(b + B_AIM, AiThink._mul(t.vm.rng.ai_float(), 5.0))


## Sensor 0x10 (not in value 0x2a 0x12 nor with sensor 0x18): near enough the attack's frame the fighter steps to a safe side
## (state 0xb), else state 0xc.
static func _step_aside(t: AiThink, b: int, own: int, o: int, lv: int) -> void:
	var m := t.m
	if m.u16(o + F_V2A) == 0x12 or t.cmd.query(AiBrain.brain(m.s8(own + AiThink.F_SIDE)), o, 0x18) != 0:
		return
	var record := m.u32(o + AiThink.F_ATTACK)
	if record == 0 or not AiEvents._live(m, o + AiThink.F_CH1):
		return
	var frames := StageAnim.fpu_add(float(m.s16(record + REC_ACTIVE)), -m.f32(o + AiThink.F_CH1_CLOCK))
	if FAR_FRAMES < frames:
		frames = AiThink._add(AiThink._mul(t.vm.rng.ai_float(), 20.0), 13.0)
	var row: Array = STEP_AT[mini(lv, STEP_AT.size() - 1)]
	var d := t.vm.rng.ai_float()
	var scaled := AiThink._add(d, d) if lv == 4 or lv == 5 else AiThink._mul(d, row[0])
	if not (StageAnim.fpu_add(row[1], -scaled) < frames):
		m.w32(b + S_STATE, 0xc)
		return
	m.w32(b + B_SIDE, 1 if AiTactics.side_step(t, b) == 1 else 2)
	m.w32(b + B_AIM, 0)
	m.w32(b + S_STATE, 0xb)
	m.w16(b + B_PHASE, 0)


## The state's work: the request or the directions of the frame.
static func _state(t: AiThink, b: int, own: int, o: int) -> int:
	var m := t.m
	var answer := m.u16(o + F_V2A) == 0x19
	if m.s16(o + AiThink.F_CHAR) == 0xb and m.s16(o + AiThink.F_CH1_MOTION) == 0x185:
		answer = true
	var feint := AiTactics.G_FEINT + 4 * m.s8(o + AiThink.F_SIDE)
	if m.u8(o + F_FLAG_21) != 0:
		m.w32(feint, t.vm.rng.ai_rand(2))
	match m.s32(b + S_STATE):
		1:
			var n := StageAnim.fpu_add(m.f32(b + B_AIM), -1.0)
			m.wf(b + B_AIM, n)
			if 0.0 < n:
				return 0
			m.w32(b + AiThink.B_REQUEST, 0x80)
			var lv := _own_level(t, own)
			if t.cmd.query(b, o, 0x16) != 0:
				m.w32(b + B_TRIES, m.s32(b + B_TRIES) + 1)
				if m.s32(b + B_TRIES) >= 6 and lv >= 3:
					m.w32(b + AiThink.B_REQUEST, 0x40)
		7, 8:
			AiTactics.guard_request(t, b, own)
			if answer and m.u32(feint) != 0:
				m.w32(b + AiThink.B_REQUEST, 0x80)
				m.w32(b + S_STATE, 1)
		9:
			m.w32(b + AiThink.B_REQUEST, 0)
		0xb:
			var n := StageAnim.fpu_add(m.f32(b + B_AIM), 1.0)
			m.wf(b + B_AIM, n)
			var side := m.u32(b + B_SIDE)
			match m.u16(b + B_PHASE):
				0:
					m.w32(b + AiThink.B_DIRS, side)
					if 2.0 <= n:
						m.w32(b + AiThink.B_DIRS, 0)
						m.w16(b + B_PHASE, 1)
						m.w32(b + B_AIM, 0)
				1:
					m.w32(b + AiThink.B_DIRS, 0)
					if 2.0 <= n:
						m.w32(b + AiThink.B_DIRS, side)
						m.w32(b + B_AIM, 0)
				_:
					m.w32(b + AiThink.B_DIRS, side)
		_:
			m.w32(b + AiThink.B_REQUEST, 0x40)
	return 0


## The level of the own fighter's brain (FUN_0022daf8 on 0x44bd28 + side x 0x1ad8).
static func _own_level(t: AiThink, own: int) -> int:
	return t.level(AiBrain.brain(t.m.s8(own + AiThink.F_SIDE)))


## Character 0x12 in motion 0x1a8 or 7 in 0x198.
static func _special(m: EeMem, o: int) -> bool:
	var who := m.s16(o + AiThink.F_CHAR)
	var motion := m.s16(o + AiThink.F_CH1_MOTION)
	return (who == 0x12 and motion == 0x1a8) or (who == 7 and motion == 0x198)
