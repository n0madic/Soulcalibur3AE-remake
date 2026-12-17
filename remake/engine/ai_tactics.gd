class_name AiTactics
extends RefCounted
## The tactics of the computer players (docs/07-fighter-state-and-move-system.md 1.10, 1.11; B03): the per-action start
## functions FUN_00243a90 runs (AiThink._start_table) and the updates FUN_0024f1e0 calls each frame, with the helpers they
## share.  Ported: the actions 1 .. 0x1d, the command tactics (FUN_00244c70: wait for the timing, pick a command (AiPick), run
## it in the VM, end it); 0x22, 0x24 and 0x3a, the guard tactics (AiTacticsGuard); 0x44 and 0x45; the rest of 0x1e .. 0x3d
## (AiTacticsMoves, docs/07 1.12); 0x3e .. 0x43, the attack tactics (AiTacticsAttacks, docs/07 1.13).

const NOT_PORTED := -1

const B_COMMAND := 0x156c                 # FUN_00244c70: a command was picked
const B_GATE := 0x1574                    # FUN_00243640: 0 not timed, 1 counting `+0x157c`, 2 open
const B_GATE_OUT := 0x1578                # FUN_00243428's word, then the frames the command has stood still
const B_DELAY := 0x157c                   # frames to wait before the command

const F_VALUES := MotionVM.F_VALUES
const F_FLAGS := MotionVM.F_FLAGS
const F_STANCE := F_VALUES + 2 * 3        # status values and flags the timing reads
const F_V9 := F_VALUES + 2 * 9
const F_V10 := F_VALUES + 2 * 0x10
const F_V2C := F_VALUES + 2 * 0x2c
const F_FLAG_E := F_FLAGS + 0xe
const F_FLAG_F := F_FLAGS + 0xf
const F_EVEN := 0x3a9c                    # u32: its low bit holds the delay's count
const F_OPP_ATTACKS := AiPick.F_OPP_ATTACKS
const F_STUN := AiPick.F_STUN
const F_V2 := F_VALUES + 2 * 2
const F_V2A := F_VALUES + 2 * 0x2a
const F_STANCE25 := 0x25a0                # u16: status value 0x16
const F_FLAG_2 := F_FLAGS + 2
const F_REELS := 0x2391                   # u8: flag 0x21

const B_DEADLINE := 0x14f4                # float: the action's time at which 0x22 / 0x24 / 0x3a / 0x44 / 0x45 turn
const B_PROBES := 0x16f4                  # FUN_00230768: 8 floats, the area values at the probes
const B_PROBE_LOW := 0x1714
const B_PROBED := 0x1718                  # the frame's probes are done (cleared by think)
const B_SAFE := 0x1a40                    # a bit a probe whose area value is at most SAFE_AREA in size

# the globals, a word a side
const G_REELING := 0x452c48               # FUN_00242e20's draw of the other fighter's side
const G_FEINT := 0x452c50                 # the guard tactics' draw of the other fighter's side

const PROBE_REACH := 2.5                  # FUN_00230768: the probes' distance from the fighter (m)
const PROBE_STEP := -0.125                # turns between two probes, the first 4 steps before half a turn
const SAFE_AREA := 0x3f7d70a3             # 0.99
# FUN_002309a0: the probe bits of a direction and their weights
const SIDE_1 := [[0x20, 1], [0x40, 2], [0x80, 1]]
const SIDE_2 := [[2, 1], [4, 2], [8, 1]]
# FUN_00250898: byte 0x452c7a + 3 x resource (1: FUN_002309a0's tie goes to direction 1), index 0 for the others
const BODY_SIDE := [1, 1, 1, -1, -1, -1, -1, 1, -1, 1, 1, -1, -1, -1, 1, 1, 1, -1, -1, 1, 1, 1, 1, -1, 1, 1, 1, 1, 1, 1, 1, 1,
		1, 1, 1, -1, -1, 1, -1, -1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1,
		-1, -1, 1, 1, 1, -1, -1, 1, -1, 1, 1, -1, 1, 1]

## The actions whose bit in `+0x14ec` makes FUN_00244c70 time the delay from the opponent's value 0x10 (13 .. 15).
const TIMED_BITS := [0x1000, 0x2000, 0x4000]
## The opponent's value 0x10 -> the frames the delay counts to, less the own channel 1's clock.
const TIMED_VALUES := {2: 0xf, 5: 0xf, 0x32: 0x1b, 0x35: 0x1b, 0x1d: 0xf, 0x22: 0xf}
## The stances that drop the delay (the jump table 0x4d0d20).
const NO_DELAY := [6, 8, 9, 0xa, 0xb, 0x10, 0x11, 0x12, 0x13, 0x14, 0x18, 0x20, 0x22, 0x24, 0x25, 0x28, 0x31, 0x33, 0x34, 0x38,
		0x39, 0x3a, 0x3c, 0x3d, 0x40, 0x41, 0x48, 0x49, 0x4c, 0x4d, 0x58, 0x62, 0x63, 0x64, 0x65, 0x66, 0x70, 0x71, 0x72, 0x73,
		0x74, 0x75, 0x76, 0x77, 0x78]
const STILL_FRAMES := 8                   # frames without a running command before the action may end
const TIME_OUT := 240.0                   # the action's time past which it always ends
const FRAME_STEP := 1.0                   # DAT_00398f70, the frame's time (1.0 at 59.94 Hz)


## The start function of an action 0x1e .. 0x45 (the actions below need none past the start table); false for any other.
static func start(t: AiThink, b: int, action: int) -> bool:
	match action:
		0x22, 0x24, 0x3a:
			AiTacticsGuard.start(t, b)
		0x44:
			_start_44(t, b)
		0x45:
			_start_45(t, b)
		_:
			return AiTacticsAttacks.start(t, b, action) or AiTacticsMoves.start(t, b, action)
	return true


## The update of `action` (FUN_0024f1e0's case): its return, or NOT_PORTED.
static func update(t: AiThink, b: int, action: int) -> int:
	if (action >= 1 and action <= 0x1d) or action == 0x45:
		return command(t, b, action)
	match action:
		0x22, 0x24, 0x3a:
			return AiTacticsGuard.update(t, b)
		0x44:
			return _update_44(t, b)
		0x3e, 0x3f, 0x40, 0x41, 0x42, 0x43:
			return AiTacticsAttacks.update(t, b, action)
	return AiTacticsMoves.update(t, b, action)


## FUN_0024a7a8: action 0x44 waits 45 / 25 / 23 / 20 frames at the levels 0 .. 3, none above.
static func _start_44(t: AiThink, b: int) -> void:
	var lv := t.level(b)
	t.m.wf(b + B_DEADLINE, [45.0, 25.0, 23.0, 20.0][lv] if lv < 4 else 0.0)
	t.m.w32(b + AiThink.B_SECOND, 0)


## FUN_0024a860: past the wait the requests are cleared and the action ends.
static func _update_44(t: AiThink, b: int) -> int:
	add_time(t, b)
	if t.m.f32(b + B_DEADLINE) < t.m.f32(b + AiThink.B_TIME):
		finish(t, b)
	return 0


## FUN_0024a8b8: action 0x45 (a command tactic) starts with a wait of 30 frames its update does not read.
static func _start_45(t: AiThink, b: int) -> void:
	t.level(b)
	t.m.wf(b + B_DEADLINE, 30.0)
	t.m.w32(b + AiThink.B_SECOND, 0)
	t.m.w32(b + B_COMMAND, 0)


## ================================================================================================ the shared helpers

## FUN_002433a0: the action's time runs a frame.
static func add_time(t: AiThink, b: int) -> void:
	t.m.wf(b + AiThink.B_TIME, AiThink._add(t.m.f32(b + AiThink.B_TIME), FRAME_STEP))


## The tactics' common ending: the directions, the requests, the second word and the end count cleared, then the action ended
## (FUN_00243380, which itself only sets the state 2).
static func finish(t: AiThink, b: int) -> void:
	var m := t.m
	m.w32(b + AiThink.B_DIRS, 0)
	m.w32(b + AiThink.B_REQUEST, 0)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + AiThink.B_END_A, 0)
	m.w32(b + AiThink.B_STATE, 2)


## FUN_002436d8: the action `a`'s command picked ahead and kept for the frame (`+0x1a34 .. +0x1a3c`); false when it has none.
static func pick_command(t: AiThink, b: int, a: int) -> bool:
	t.tactic_id(b, a, -1)
	var r := AiPick.pick(t, b, a)
	if r <= 0:
		return false
	t.m.w16(b + AiPick.B_CACHE_KEY, a)
	t.m.w32(b + AiPick.B_CACHE_ON, 1)
	t.m.w32(b + AiPick.B_CACHE_ON + 4, r)
	return true


## FUN_00243040 / FUN_00243090 / FUN_00243108: one off the guard counters (B while not negative, A and C while positive).
static func count_down(t: AiThink, b: int, field: int) -> void:
	var v := t.m.s32(b + field)
	if v > 0 or (v == 0 and field == AiThink.B_COUNT_B):
		t.m.w32(b + field, v - 1)


## FUN_00250e90: with a fighter in status value 2 = 3, the frames between the end of the attack under way (the opponent's while
## the own flag 0xe is set, the own while the opponent's is) and the struck side's stun; -999 unless the earlier of the two is
## within 5 frames or without that channel, 0 without such a fighter or flag.
static func stun_gap(t: AiThink, f: int) -> int:
	var m := t.m
	var o := m.u32(f + AiThink.F_OPP)
	if m.u16(f + F_V2) != 3 and m.u16(o + F_V2) != 3:
		return 0
	var end := 0
	var stun := 0
	var gap := 0
	var ch := o + AiThink.F_CH1
	if m.u8(f + F_FLAG_E) != 0:
		end = AiEvents.frames(t, o, ch) + 1
		stun = AiThink._cvt_w(AiThink._add(m.f32(f + F_STUN), 0.5))
		gap = end - stun
	elif m.u8(o + F_FLAG_E) != 0:
		ch = f + AiThink.F_CH1
		end = AiEvents.frames(t, f, ch) + 1
		stun = AiThink._cvt_w(AiThink._add(m.f32(o + F_STUN), 0.5))
		gap = stun - end
	else:
		return 0
	if not AiEvents._live(m, ch):
		return -999
	var near := stun < 6 if stun < end else end < 6
	return gap if near else -999


## FUN_00242e20: whether the fighter `o` is reeling: value 0x16 6 or 0x21, character 0xb in motion 0x184 or 0x11 in 0x15b, or in
## value 0x2a 0x1c the side's word, drawn (sc3_ai_rand 2) while its flag 0x21 is set.
static func reels(t: AiThink, o: int) -> bool:
	var m := t.m
	var v := m.u16(o + F_STANCE25)
	if v == 6 or v == 0x21:
		return true
	var who := m.s16(o + AiThink.F_CHAR)
	var motion := m.s16(o + AiThink.F_CH1_MOTION)
	if (who == 0xb and motion == 0x184) or (who == 0x11 and motion == 0x15b):
		return true
	if m.u16(o + F_V2A) != 0x1c:
		return false
	var at := G_REELING + 4 * m.s8(o + AiThink.F_SIDE)
	if m.u8(o + F_REELS) != 0:
		m.w32(at, int(t.vm.rng.ai_rand(2) != 0))
	return m.u32(at) != 0


## FUN_00242f30: the guard's request `+0x15f0` (0x80 / 0x40) from the sensors 0x15, 0x17, 0x18, 0x1d and 0x1e on the opponent.
static func guard_request(t: AiThink, b: int, own: int) -> void:
	var o := t.m.u32(own + AiThink.F_OPP)
	var request := 0x40
	if t.cmd.query(b, o, 0x15) != 0 and t.m.u8(own + F_FLAG_2) != 0:
		request = 0x80
	elif t.cmd.query(b, o, 0x17) != 0:
		request = 0x40
	elif t.cmd.query(b, o, 0x18) != 0:
		if t.cmd.query(b, o, 0x1d) != 0 or t.cmd.query(b, o, 0x1e) != 0:
			request = 0x40 if t.vm.rng.ai_float() < AiThink._bits(0x3f4ccccc) else 0x80
		else:
			request = 0x80
	t.m.w32(b + AiThink.B_REQUEST, request)


## FUN_00230768, once a frame (`+0x1718`): 8 points 2.5 m from the own fighter, 1/8 turn apart around the direction to the
## opponent; their area values (FUN_001fd378, sizes) into `+0x16f4` and a bit each in `+0x1a40` for one at most 0.99.  The
## word `+0x1714` takes the smallest below 0, so it stays 0.
static func probe_edges(t: AiThink, b: int) -> void:
	var m := t.m
	if m.u32(b + B_PROBED) != 0:
		return
	m.w32(b + B_PROBED, 1)
	var own := m.u32(b + AiThink.B_FIGHTER)
	if own == 0:
		return
	if not m.has(AiArea.AT, AiArea.SIZE):
		t._gap("area polygon not built")
		return
	var o := m.u32(own + AiThink.F_OPP)
	var place := own + AiThink.F_PLACE
	var yaw := VuTrig.atan_t(StageAnim.fpu_add(m.f32(o + AiThink.F_PLACE), -m.f32(place)),
			StageAnim.fpu_add(m.f32(o + AiThink.F_PLACE + 8), -m.f32(place + 8)))
	var rows := VuTrig.yaw_rows(yaw)
	var origin := Vector3(m.f32(place), m.f32(place + 4), m.f32(place + 8))
	m.w32(b + B_SAFE, 0)
	for i in 8:
		var sc := VuTrig.sincos(StageAnim.fpu_add(StageAnim.chop(float(i - 4) * PROBE_STEP), 0.5))
		var x := StageAnim.chop(sc.x * PROBE_REACH)
		var z := StageAnim.chop(sc.y * PROBE_REACH)
		var p := Vector3.ZERO                                   # FUN_00102f28: rows x (x, 0, z, 1)
		for k in 3:
			p[k] = StageAnim.chop_add(StageAnim.chop_add(StageAnim.chop(rows[0][k] * x), StageAnim.chop(rows[2][k] * z)), origin[k])
		var v := absf(AiArea.distance_of(m, p, 0))
		m.wf(b + B_PROBES + 4 * i, v)
		if v <= AiThink._bits(SAFE_AREA):
			m.w32(b + B_SAFE, m.u32(b + B_SAFE) | (1 << i))
	m.wf(b + B_PROBE_LOW, 0.0)


## FUN_002309a0: the side (1 or 2) to step to: the one whose probes are safe, of two safe sides the one of the greater weight,
## else by the opponent's body (FUN_00250898).
static func side_step(t: AiThink, b: int) -> int:
	probe_edges(t, b)
	var safe := t.m.u32(b + B_SAFE)
	var sides := 0
	var weight_1 := 0
	var weight_2 := 0
	for e in SIDE_2:
		if safe & e[0]:
			sides |= 2
			weight_2 += e[1]
	for e in SIDE_1:
		if safe & e[0]:
			sides |= 1
			weight_1 += e[1]
	if sides != 3 and sides != 0:
		return sides
	if weight_1 == weight_2:
		return 1 if body_side(t, t.m.u32(b + AiThink.B_OPPONENT)) == 1 else 2
	return 1 if weight_2 < weight_1 else 2


## FUN_00250898.
static func body_side(t: AiThink, f: int) -> int:
	var id := t.m.u16(f + AiThink.F_RESOURCE)
	return BODY_SIDE[id if id >= 1 and id < BODY_SIDE.size() else 0]


## FUN_00244c70, the update of the actions 1 .. 0x1d: the delay (for the actions 13 .. 15 from the opponent's value 0x10, none
## in a stance), the timing gate FUN_00243640, a command picked while the state allows (FUN_00244c18), action 0x10's count of
## frames, then once the own fighter may act the command runs in the VM (1 while it does).  8 frames after it stops the action
## ends (state 2) once the fighter's motion has run out or sensor 0x2a is set, at once past 240 frames.
static func command(t: AiThink, b: int, action: int) -> int:
	var m := t.m
	var own := m.u32(b + AiThink.B_FIGHTER)
	if m.u32(b + AiThink.B_TACTIC_BIT) in TIMED_BITS:
		var clock := AiThink._cvt_w(m.f32(own + AiThink.F_CH1_CLOCK))
		var v := m.u16(m.u32(b + AiThink.B_OPPONENT) + F_V10)
		if TIMED_VALUES.has(v):
			m.w32(b + B_DELAY, TIMED_VALUES[v] - clock)
	if m.u16(own + F_STANCE) in NO_DELAY:
		m.w32(b + B_DELAY, 0)
	if gate(t, b) == 0:
		return 0
	if may_pick(t, b) and m.u32(b + B_COMMAND) == 0:
		m.w32(b + B_COMMAND, AiPick.select(t, b, action))
	var wait := m.s32(b + AiThink.B_COUNT_10)
	if wait > 0:
		m.w32(b + AiThink.B_COUNT_10, wait - 1)
		return 0
	if m.u16(own + F_V9) != 0 and m.u8(own + F_FLAG_F) == 0:
		_end(t, b)
		return 0
	if m.u32(b + B_COMMAND) == 0:
		return 0
	add_time(t, b)
	if t.running(b):
		t.cmd.step(b)
		m.w32(b + B_GATE_OUT, 0)
		return 1
	var still := m.s32(b + B_GATE_OUT) + 1
	m.w32(b + B_GATE_OUT, still)
	if still < STILL_FRAMES:
		return 0
	var done := 1
	var ch := own + AiThink.F_CH1
	if AiEvents._live(m, ch):
		var left := AiEvents.frames(t, own, ch) + 1
		done = int(last_frame(t, own))
		if left < 2:
			done = 1
	if t.cmd.query(AiBrain.brain(m.s8(own + AiThink.F_SIDE)), own, 0x2a) != 0:
		done = 1
	if TIME_OUT < m.f32(b + AiThink.B_TIME):
		done = 2
	if (m.u32(b + AiThink.B_END_A) != 0 and done != 0) or done == 2:
		_end(t, b)
	return 0


## FUN_00244c70's end: the command stopped, the requests cleared, the action ended.
static func _end(t: AiThink, b: int) -> void:
	var m := t.m
	m.w32(b + AiVm.B_RUN, 0)
	m.w32(b + AiThink.B_DIRS, 0)
	m.w32(b + AiThink.B_REQUEST, 0)
	m.w32(b + AiThink.B_STATE, 2)
	m.w32(b + AiThink.B_SECOND, 0)
	m.w32(b + AiThink.B_END_A, 0)


## FUN_00243640: 1 once the gate is open.  The first call reads FUN_00243428 into `+0x1574` (and its frames into `+0x1578` /
## `+0x157c`); while it counts, each frame with the fighter's `+0x3a9c` bit 0 clear takes one off `+0x157c`, and a set bit or
## no frames left open it.
static func gate(t: AiThink, b: int) -> int:
	var m := t.m
	var state := m.s32(b + B_GATE)
	if state == 0:
		m.w32(b + B_GATE, timing(t, b, b + B_GATE_OUT))
		return 0
	if state == 1:
		var delay := m.s32(b + B_DELAY)
		if delay >= 1 and m.u32(m.u32(b + AiThink.B_FIGHTER) + F_EVEN) & 1 == 0:
			m.w32(b + B_DELAY, delay - 1)
			return 0
		m.w32(b + B_GATE, 2)
	return 1


## FUN_00243428: the frames between the end of the attack under way and the other fighter's stun, written to `out` and `+0x157c`;
## 1 when they are known (an attack ending within 5 frames of the stun, or no channel at all: 0 frames), else 0.
static func timing(t: AiThink, b: int, out: int) -> int:
	var m := t.m
	var own := m.u32(b + AiThink.B_FIGHTER)
	var opp := m.u32(own + AiThink.F_OPP)
	var mine := own + AiThink.F_CH1
	var theirs := opp + AiThink.F_CH1
	if not AiEvents._live(m, mine) and not AiEvents._live(m, theirs):
		m.w32(out, 0)
		m.w32(b + B_DELAY, 0)
		return 1
	var attacker := own
	var channel := 0
	var end := 100
	var stun := 0
	var gap := 0
	var chosen := false
	if m.u16(own + F_V9) == 0 and m.u8(own + F_FLAG_F) == 0 and AiEvents._live(m, mine):
		channel = mine
		end = AiEvents.frames(t, own, mine) + 1
		stun = AiThink._cvt_w(AiThink._add(m.f32(opp + F_STUN), 0.5))
		gap = end - stun
		chosen = true
	if not chosen and m.u16(opp + F_V9) == 0 and m.u8(opp + F_FLAG_F) == 0 and AiEvents._live(m, theirs):
		channel = theirs
		attacker = opp
		end = AiEvents.frames(t, opp, theirs) + 1
		stun = AiThink._cvt_w(AiThink._add(m.f32(own + F_STUN), 0.5))
		gap = stun - end
	var r := 0
	if AiEvents._live(m, channel):
		if stun < end:
			if attacker == opp:
				r = 2 if stun == 0 else 0
			if stun < 6:
				r = 1
		else:
			if attacker == own:
				r = 2 if end == 0 else 0
			if end < 6:
				r = 1
	if r == 1:
		m.w32(out, gap)
		m.w32(b + B_DELAY, gap)
	if r == 2:
		r = 1
		m.w32(out, 0)
		m.w32(b + B_DELAY, 0)
	return r


## FUN_00244c18: a command may be picked: not in value 0x2c 7 or 10, nor while the opponent's `+0x3b5c` is set with more than 8
## frames of own stun.
static func may_pick(t: AiThink, b: int) -> bool:
	var m := t.m
	var own := m.u32(b + AiThink.B_FIGHTER)
	var v := m.u16(own + F_V2C)
	if v == 7 or v == 10:
		return false
	return m.u32(m.u32(b + AiThink.B_OPPONENT) + F_OPP_ATTACKS) == 0 or m.f32(own + F_STUN) <= 8.0


## FUN_0023f410: the attack under way (the own, else with own flag 0xe or no own motion the opponent's) meets the other's stun on
## its last frame.
static func last_frame(t: AiThink, f: int) -> bool:
	var m := t.m
	var opp := m.u32(f + AiThink.F_OPP)
	var channel := f + AiThink.F_CH1
	var end := 0
	var stun := 0.0
	if m.u8(f + F_FLAG_E) == 0 and AiEvents._live(m, channel):
		end = AiEvents.frames(t, f, channel)
		stun = m.f32(opp + F_STUN)
	else:
		channel = opp + AiThink.F_CH1
		if not AiEvents._live(m, channel):
			return false
		end = AiEvents.frames(t, opp, channel)
		stun = m.f32(f + F_STUN)
	var s := AiThink._cvt_w(AiThink._add(stun, 0.5))
	if s < end + 1:
		return s == 1
	return end + 1 == 1
