extends SceneTree
## Tests of remake/engine/ai_tactics.gd, ai_tactics_guard.gd, ai_tactics_moves.gd, ai_pick.gd and vu_trig.gd (the computer
## players' command tactics, actions 1 .. 0x1d, the command picker FUN_00243740 with its filters, the actions 0x44 / 0x45, the
## guard tactics' helpers and draws, the movement and attack-wait tactics 0x1e .. 0x3d, the area probes and the engine's VU
## trigonometry; docs/07-fighter-state-and-move-system.md 1.10 .. 1.12) on hand-made brains, from the B03 code: the timing
## gate (its delay counts only while the fighter's `+0x3a9c` bit 0 is clear: a regression), the timing between the attack and
## the stun, when a command may be picked, the update's delay, wait and end, the filters by weight, state and stance, tactic
## mask, range, frames and rank with the weighted draw, the guard update that ends when its command 0xc starts (a regression),
## 0x20's phases past 3 that write no direction, 0x20 / 0x21 / 0x23 that pick nothing once ended and 0x27's draw of a slow
## motion without an attack record (regressions); the attack tactics 0x3e .. 0x43 (ai_tactics_attacks.gd, 1.13), which no
## capture runs.  The captures check the whole step (tests/test_ai_vm.gd).
##
##   godot --headless --path remake --script res://tests/test_ai_tactics.gd

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const COMMANDS := 0x1e00000               # the tests' command entries and section 4 rows
const WEIGHTS := 0x1e10000
const NCMD := 8
const BLOCKS := 8
const SEED := 0x5a7
const RECORD := 0x1e20000                 # the attack tests' attack record
const SEEDS := 24                         # the attack tests' draws: seeds apart enough to differ in the first draws
const SEED_STEP := 0x1235
const ThinkTest := preload("res://tests/test_ai_think.gd")     # its generator copy

var failures := 0


## The sensors as a test sets them ("fighter:index" -> answer); the command's steps counted, nothing run.
class QueryVm extends AiVm:
	var answers := {}
	var steps := 0

	func query(_b: int, f: int, idx: int) -> int:
		return int(answers.get("%x:%x" % [f, idx], 0))

	func step(_b: int) -> int:
		steps += 1
		return 0


func _init() -> void:
	_gate()
	_timing()
	_may_pick()
	_update()
	_stances_and_states()
	_filters()
	_range()
	_rank_time_draw()
	_pick_and_select()
	_vu_trig()
	_actions_44_45()
	_guard_helpers()
	_probes()
	_guard_start()
	_guard_command()
	_moves_starts()
	_moves_helpers()
	_moves_picks()
	_moves_answers()
	_moves_seek()
	_moves_walks()
	_moves_requests()
	_attacks_starts()
	_attacks_waits()
	_attacks_branches()
	_attacks_43()
	_all_ported()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## P1 with brain 0 against P2: both channels without a motion, the command list of NCMD entries and BLOCKS weight blocks (all
## zero), level 0, no mood tactic.
func _machine() -> AiThink:
	var m := EeMem.new()
	m.alloc(P1, MotionVM.FIGHTER_SIZE)
	m.alloc(P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.wf(MotionVM.g(MotionVM.G_TICK), 1.0)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.alloc(MotionVM.g(MotionVM.G_REGS), 0x400)
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	m.alloc(COMMANDS, NCMD * AiPick.ENTRY)
	m.alloc(WEIGHTS, BLOCKS * AiPick.BLOCK * AiPick.ROW)
	var ai := AiBrain.new(MotionVM.new(m))
	ai.map_globals()
	ai.set_fighters(P1, P2)
	for k in 2:
		var f: int = [P1, P2][k]
		m.w8(f + AiThink.F_SIDE, k)
		m.w32(f + AiThink.F_OPP, [P2, P1][k])
		m.w16(f + AiThink.F_RESOURCE, 1)
		m.w16(f + AiThink.F_CH1_MOTION, 0xffff)
	var t := AiThink.new(QueryVm.new(ai))
	t.map_globals()
	var b := AiBrain.brain(0)
	m.w32(b + AiThink.B_FIGHTER, P1)
	m.w32(b + AiThink.B_OPPONENT, P2)
	m.w32(b + AiBrain.B_COMMANDS, COMMANDS)
	m.w32(b + AiBrain.B_SECT4, WEIGHTS)
	m.w32(b + AiBrain.B_NCMD, NCMD)
	m.w32(b + AiPick.B_LOADED, 1)
	t.vm.rng.seed_all(SEED)
	return t


func _answers(t: AiThink) -> Dictionary:
	return (t.cmd as QueryVm).answers


static func _value(t: AiThink, f: int, n: int, v: int) -> void:
	t.m.w16(f + MotionVM.F_VALUES + 2 * n, v)


static func _flag(t: AiThink, f: int, n: int, v := 1) -> void:
	t.m.w8(f + MotionVM.F_FLAGS + n, v)


## Fighter `f`'s channel 1 with a motion that has `left` frames to go.
static func _left(t: AiThink, f: int, left: int) -> void:
	var ch := f + AiThink.F_CH1
	t.m.w16(f + AiThink.F_CH1_MOTION, 0x20)
	t.m.wf(ch + AiEvents.CH_FRAMES, float(left))
	t.m.wf(ch + AiEvents.CH_START, 0.0)


## Command `c`: its record's start, range (mm), state mask, stance, rank and frames; `weight` and tactic mask in block `block`.
static func _command(t: AiThink, c: int, fields: Dictionary) -> void:
	var at := COMMANDS + c * AiPick.ENTRY
	t.m.w16(at + 2, fields.get("start", 0))
	t.m.w16(at + AiPick.E_RANGE, fields.get("range", 0))
	t.m.w16(at + AiPick.E_STATE, fields.get("state", 0))
	t.m.w16(at + AiPick.E_STANCE, fields.get("stance", 0))
	t.m.w8(at + AiPick.E_RANK, fields.get("rank", 0))
	t.m.w8(at + AiPick.E_TIME, fields.get("time", 0))


static func _weigh(t: AiThink, block: int, c: int, weight: int, mask := 0) -> void:
	var at := WEIGHTS + (block * AiPick.BLOCK + c) * AiPick.ROW
	t.m.w16(at, weight)
	t.m.w32(at + 4, mask)


static func _set_list(t: AiThink, b: int, ids: Array) -> void:
	for i in ids.size():
		t.m.w16(b + AiPick.B_LIST + 2 * i, ids[i])
	t.m.w16(b + AiPick.B_COUNT, ids.size())


static func _list(t: AiThink, b: int) -> Array:
	return Array(AiPick.list(t.m, b))


## FUN_00243640: the first call reads the timing; while it counts, a delay left and the fighter's `+0x3a9c` bit 0 clear take one
## frame off, a set bit or no delay open the gate.
func _gate() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	m.w32(b + AiTactics.B_DELAY, 7)
	check(AiTactics.gate(t, b) == 0 and m.s32(b + AiTactics.B_GATE) == 1 and m.s32(b + AiTactics.B_DELAY) == 0,
		"gate: without a motion the first call reads the timing (0 frames) and waits a frame")
	m.w32(b + AiTactics.B_DELAY, 2)
	check(AiTactics.gate(t, b) == 0 and m.s32(b + AiTactics.B_DELAY) == 1, "gate: bit 0 clear counts the delay down")
	check(AiTactics.gate(t, b) == 0 and m.s32(b + AiTactics.B_DELAY) == 0, "gate: and again")
	check(AiTactics.gate(t, b) == 1 and m.s32(b + AiTactics.B_GATE) == 2, "gate: no delay left opens it")
	check(AiTactics.gate(t, b) == 1, "gate: open stays open")
	m.w32(b + AiTactics.B_GATE, 1)
	m.w32(b + AiTactics.B_DELAY, 5)
	m.w32(P1 + AiTactics.F_EVEN, 3)
	check(AiTactics.gate(t, b) == 1 and m.s32(b + AiTactics.B_DELAY) == 5, "gate: bit 0 set opens it at once, the delay kept")


## FUN_00243428: the gap between the attack's end and the other fighter's stun.
func _timing() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	var out := b + AiTactics.B_GATE_OUT
	m.w32(out, 9)
	m.w32(b + AiTactics.B_DELAY, 9)
	check(AiTactics.timing(t, b, out) == 1 and m.s32(out) == 0 and m.s32(b + AiTactics.B_DELAY) == 0,
		"timing: no channel at all is 0 frames, known")
	# own attack with 10 frames left (11 to its end): [stun, the result, the gap written]
	for c in [[7.0, 0, null], [3.0, 1, 8]]:
		_left(t, P1, 10)
		m.wf(P2 + AiPick.F_STUN, c[0])
		m.w32(out, 77)
		var r := AiTactics.timing(t, b, out)
		check(r == c[1] and m.s32(out) == (77 if c[2] == null else c[2]), "timing: 11 frames against the stun %.0f -> %d" % [c[0], c[1]])
	_left(t, P1, 2)
	m.wf(P2 + AiPick.F_STUN, 10.0)
	check(AiTactics.timing(t, b, out) == 1 and m.s32(out) == -7 and m.s32(b + AiTactics.B_DELAY) == -7,
		"timing: 3 frames against the stun 10 -> -7")
	# the own channel does not count with value 9: the opponent's attack (4 left, 5 to its end) against the own stun
	_value(t, P1, 9, 1)
	_left(t, P2, 4)
	m.wf(P1 + AiPick.F_STUN, 2.0)
	check(AiTactics.timing(t, b, out) == 1 and m.s32(out) == -3, "timing: the opponent's attack, the stun 2 -> -3")


## FUN_00244c18.
func _may_pick() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	check(AiTactics.may_pick(t, b), "may pick: nothing against it")
	for v in [7, 10]:
		_value(t, P1, 0x2c, v)
		check(not AiTactics.may_pick(t, b), "may pick: not in value 0x2c %d" % v)
	_value(t, P1, 0x2c, 0)
	m.wf(P1 + AiPick.F_STUN, 9.0)
	check(AiTactics.may_pick(t, b), "may pick: a long stun alone")
	m.w32(P2 + AiPick.F_OPP_ATTACKS, 1)
	check(not AiTactics.may_pick(t, b), "may pick: the opponent's attack with more than 8 frames of stun")
	m.wf(P1 + AiPick.F_STUN, 8.0)
	check(AiTactics.may_pick(t, b), "may pick: 8 frames of stun are fine")


## FUN_00244c70: the delay of the actions 13 .. 15 and of the stances, action 0x10's count, the command's run and the end.
func _update() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	m.w32(b + AiThink.B_TACTIC_BIT, 0x1000)
	m.wf(P1 + AiThink.F_CH1_CLOCK, 4.0)
	_value(t, P2, 0x10, 5)
	check(AiTactics.command(t, b, 13) == 0 and m.s32(b + AiTactics.B_GATE) == 1, "update: the gate's first frame")
	check(m.s32(b + AiTactics.B_DELAY) == 0, "update: the timing without motions drops the delay")
	m.w32(P1 + AiTactics.F_EVEN, 0)
	AiTactics.command(t, b, 13)
	check(m.s32(b + AiTactics.B_DELAY) == 0xf - 4 - 1, "update: bit 0x1000 sets 15 frames less the clock, one counted")
	_value(t, P1, 3, 6)
	m.w32(b + AiPick.B_LOADED, 0)
	AiTactics.command(t, b, 13)
	check(m.s32(b + AiTactics.B_DELAY) == 0 and m.s32(b + AiTactics.B_GATE) == 2, "update: a stance drops the delay and opens")
	# no command: the action ends (select's state 2) and the update waits for one
	check(m.s32(b + AiThink.B_STATE) == 2 and m.u32(b + AiTactics.B_COMMAND) == 0, "update: no candidate ends the action")
	# a command picked: action 0x10's count first, then the VM runs it
	t = _machine()
	b = AiBrain.brain(0)
	m = t.m
	m.w32(b + AiTactics.B_GATE, 2)
	m.w32(b + AiTactics.B_COMMAND, 1)
	m.w32(b + AiThink.B_COUNT_10, 2)
	m.w32(b + AiVm.B_RUN, 1)
	check(AiTactics.command(t, b, 0x10) == 0 and m.s32(b + AiThink.B_COUNT_10) == 1 and (t.cmd as QueryVm).steps == 0,
		"update: action 0x10's count holds the command")
	AiTactics.command(t, b, 0x10)
	m.w32(b + AiTactics.B_GATE_OUT, 5)
	check(AiTactics.command(t, b, 0x10) == 1 and (t.cmd as QueryVm).steps == 1 and m.s32(b + AiTactics.B_GATE_OUT) == 0
		and m.f32(b + AiThink.B_TIME) == 1.0, "update: the running command steps, its time and the still count")
	# stopped: the 8th still frame may end it, once the end is allowed and the motion has run out
	m.w32(b + AiVm.B_RUN, 0)
	m.w32(b + AiThink.B_END_A, 1)
	for i in AiTactics.STILL_FRAMES - 1:
		AiTactics.command(t, b, 0x10)
	check(m.s32(b + AiThink.B_STATE) != 2, "update: not before 8 still frames")
	AiTactics.command(t, b, 0x10)
	check(m.s32(b + AiThink.B_STATE) == 2 and m.u32(b + AiThink.B_END_A) == 0, "update: the 8th ends it")
	# with frames of motion left and no sensor 0x2a it goes on, past 240 frames it ends even without the end allowed
	m.w32(b + AiThink.B_STATE, 0)
	_left(t, P1, 30)
	m.w32(b + AiTactics.B_GATE_OUT, 20)
	m.w32(b + AiThink.B_END_A, 1)
	AiTactics.command(t, b, 0x10)
	check(m.s32(b + AiThink.B_STATE) != 2, "update: a motion under way holds the end")
	m.w32(b + AiThink.B_END_A, 0)
	m.wf(b + AiThink.B_TIME, AiTactics.TIME_OUT)
	AiTactics.command(t, b, 0x10)
	check(m.s32(b + AiThink.B_STATE) == 2, "update: past 240 frames it ends")
	# the own value 9 without flag 0xf ends it before the command
	m.w32(b + AiThink.B_STATE, 0)
	m.w32(b + AiVm.B_RUN, 1)
	_value(t, P1, 9, 1)
	AiTactics.command(t, b, 0x10)
	check(m.s32(b + AiThink.B_STATE) == 2 and m.u32(b + AiVm.B_RUN) == 0, "update: own value 9 ends it and stops the command")
	check(AiTactics.update(t, b, 0x46) == AiTactics.NOT_PORTED and not AiTactics.start(t, b, 0x46),
		"there is no action 0x46")


## FUN_00233f38 and FUN_0022d0a8.
func _stances_and_states() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	for c in [[6, 6], [0x78, 0x78], [0x30, 0], [5, 0]]:
		_value(t, P1, 3, c[0])
		check(AiPick.stance(m, P1) == c[1], "stance: value %x -> %x" % c)
	_value(t, P1, 3, 0x30)
	check(AiPick.states(t, b) == PackedInt32Array([0, 0]), "states: 0x30 is no listed stance, so the sensors decide")
	_value(t, P1, 3, 8)
	check(AiPick.states(t, b) == PackedInt32Array([0, 8]), "states: a stance")
	_value(t, P1, 3, 0)
	for c in [[[], 0], [[6], 1], [[0x24], 0xc], [[6, 0x24], 0xc], [[9], 2], [[0x25], 0x41], [[0x25, 0x24], 0xc], [[0x26], 0x81],
			[[7], 1]]:
		_answers(t).clear()
		for i in c[0]:
			_answers(t)["%x:%x" % [P1, i]] = 1
		check(AiPick.states(t, b)[0] == c[1], "states: sensors %s -> %x" % [c[0], c[1]])


## FUN_00233f80, FUN_00234350 / FUN_00233ff8 and FUN_00243140.
func _filters() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	for c in range(1, 5):
		_weigh(t, 2, c, 10, 1 << c)
	m.w32(b + AiBrain.B_LEVEL2_COPY, 2)
	AiPick.all_weighted(t, b)
	check(_list(t, b) == [1, 2, 3, 4], "weighted: the commands with a weight in the block +0x884")
	_command(t, 2, {"state": 1})
	_command(t, 3, {"state": 4})
	_command(t, 4, {"stance": 8})
	AiPick.by_state(t, b, 0, 0)
	check(_list(t, b) == [1], "state 0: the commands that need none, no stance")
	_set_list(t, b, [1, 2, 3, 4])
	AiPick.by_state(t, b, 1, 0)
	check(_list(t, b) == [2], "state 1: the commands sharing a bit")
	_value(t, P1, 3, 8)
	_set_list(t, b, [1, 2, 3, 4])
	AiPick.by_state(t, b, 1, 8)
	check(_list(t, b) == [4], "a stance keeps every state, then only its commands")
	_value(t, P1, 3, 0)
	m.w32(AiBrain.brain(0) + AiBrain.B_LEVEL2, 2)
	m.w32(b + AiThink.B_TACTIC_BIT, 1 << 3)
	_set_list(t, b, [1, 2, 3, 4])
	AiPick.by_tactic(t, b)
	check(_list(t, b) == [3] and m.u16(b + AiPick.B_BACKUP + 6) == 4, "tactic: the mask's bit, the list kept in the backup")


## FUN_00234590: the first pass's windows, the opponent's state, the widening in a stance.
func _range() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	var ranges := [1000, 2000, 2400, 3500, 4500, 6000]
	for i in ranges.size():
		_command(t, i + 1, {"range": ranges[i]})
	_set_list(t, b, [1, 2, 3, 4, 5, 6])
	AiPick.by_range(t, b, 5.0, 0)
	check(_list(t, b) == [5, 6], "range: from 4.0 on, within 1.0")
	_set_list(t, b, [1, 2, 3, 4, 5, 6])
	AiPick.by_range(t, b, 2.2, 0x20)
	check(_list(t, b) == [3, 4, 5, 6], "range: against state 0x20 the longer ones")
	_set_list(t, b, [1, 2, 3, 4, 5, 6])
	AiPick.by_range(t, b, 2.2, 0)
	check(_list(t, b) == [2, 3], "range: below 4.0, within 0.5 above 1.5, none longer than 3.0 beyond it")
	_set_list(t, b, [1, 2, 3, 4, 5, 6])
	AiPick.by_range(t, b, 1.2, 0)
	check(_list(t, b) == [2, 3], "range: below 4.0 the longer ones up to 3.0")
	_set_list(t, b, [4, 5])
	AiPick.by_range(t, b, 1.0, 0x20)
	check(_list(t, b) == [4, 5], "range: reach 1.0 below both")
	_set_list(t, b, [1])
	AiPick.by_range(t, b, 3.9, 0x20)
	check(_list(t, b) == [], "range: nothing, no stance: one pass")
	_value(t, P1, 3, 8)
	_set_list(t, b, [1])
	AiPick.by_range(t, b, 3.9, 0x20)
	check(_list(t, b) == [1], "range: in a stance the passes widen to +- 3 (1000 at 3.9 on the pass 1 + 2 x 1)")
	_value(t, P1, 3, 0)
	_value(t, P2, 0xa, 8)
	_set_list(t, b, [1, 2, 3, 4, 5, 6])
	AiPick.by_range(t, b, 3.0, 0)
	check(_list(t, b) == [5, 6], "range: the opponent's value 0xa 8 adds 2.0 (the distance 5.0)")


## FUN_00234080, FUN_00234190 and FUN_00234b80.
func _rank_time_draw() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	var cmds := [{"time": 0, "rank": 0}, {"time": 5, "rank": 3}, {"time": 9, "rank": 7}, {"time": 20, "rank": 3},
			{"time": 4, "rank": 9}]
	for i in cmds.size():
		_command(t, i + 1, cmds[i])
	_set_list(t, b, [1, 2, 3, 4, 5])
	AiPick.by_time(t, b, 9)
	check(_list(t, b) == [2, 3, 5], "time: a count at all and at most the limit")
	_set_list(t, b, [1, 2, 3, 4, 5])
	AiPick.best(t, b, 3)
	check(_list(t, b) == [5, 3, 2], "rank: the 3 best, best first, the earlier of equals")
	_set_list(t, b, [1, 2])
	AiPick.best(t, b, 6)
	check(_list(t, b) == [2], "rank: the rank 0 drops out")
	m.w32(b + AiBrain.B_LEVEL2_COPY, 0)
	_weigh(t, 0, 2, 30)
	_weigh(t, 0, 4, 70)
	_set_list(t, b, [2, 4])
	var counts := {2: 0, 4: 0}
	for i in 40:
		counts[AiPick.draw(t, b)] += 1
	check(counts[2] > 0 and counts[4] > counts[2], "draw: by the weights (%s)" % [counts])
	_set_list(t, b, [])
	check(AiPick.draw(t, b) == -1, "draw: -1 without candidates")


## FUN_00243740 / FUN_00244b80: the filters in order, the frame's cache, a command started in the VM.
func _pick_and_select() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	_command(t, 2, {"start": 0x31, "range": 2000})
	_weigh(t, 0, 2, 5, 1)
	m.w32(b + AiThink.B_ACTION, 1)
	m.w32(b + AiThink.B_TACTIC_BIT, 1)
	m.w32(b + AiThink.B_TACTIC_ARG, 0xffff)
	m.wf(P1 + AiThink.F_DIST, 2.0)
	m.w32(b + AiBrain.B_LEVEL, 6)
	check(AiPick.select(t, b, 1) == 1, "select: the one command that passes")
	check(m.s32(b + AiVm.B_CMD) == 2 and m.u32(b + AiVm.B_PC) == 0x31 and m.u32(b + AiVm.B_RUN) == 1
		and m.u32(b + AiThink.B_SECOND) == 1 and m.u32(b + AiThink.B_END_A) == 1, "select: started at its record, the words on")
	check(m.u32(b + AiPick.B_CACHE_ON) == 1 and m.u32(b + AiPick.B_CACHE_CMD) == 2, "pick: kept for the frame")
	_weigh(t, 0, 2, 0)
	check(AiPick.pick(t, b, 1) == 2, "pick: the cached command for the same argument")
	check(AiPick.pick(t, b, AiPick.KEY_ONLY) == -1, "pick: another argument filters again")
	m.w32(b + AiPick.B_CACHE_ON, 0)
	check(AiPick.select(t, b, 1) == 0 and m.s32(b + AiThink.B_STATE) == 2 and m.u32(b + AiThink.B_END_A) == 0,
		"select: no command ends the action")
	m.w32(b + AiPick.B_LOADED, 0)
	check(AiPick.pick(t, b, 1) == -1, "pick: nothing without the command file")


static func _bits(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


## VuTrig: the VU programs' own results (FUN_001009b8, FUN_00100aa8, FUN_00100ae0, FUN_001012b0, FUN_00100c28).
func _vu_trig() -> void:
	for c in [[0.0, 0.0, 0], [7.0, 7.0, 0x3dffffff], [-7.0, 7.0, 0xbdffffff], [7.0, -7.0, 0x3ec00001], [0.0, -7.0, 0x3f000000],
			[7.0, 0.0, 0x3e7fffff], [0.0, 7.0, 0]]:
		check(_bits(VuTrig.atan_t(c[0], c[1])) == c[2], "atan_t(%s, %s) = %08x" % [c[0], c[1], _bits(VuTrig.atan_t(c[0], c[1]))])
	# a quarter turn's sine is one step over 1, odd in the angle; half a turn is a negative zero
	check(_bits(VuTrig.sin_t(0.25)) == 0x3f800001 and _bits(VuTrig.sin_t(-0.25)) == 0xbf800001
			and _bits(VuTrig.sin_t(0.5)) == 0x80000000 and _bits(VuTrig.cos_t(0.0)) == 0x3f800001
			and _bits(VuTrig.sin_t(0.125)) == 0x3f3504f3, "sin_t / cos_t")
	var sc := VuTrig.sincos(0.1)
	check(_bits(sc.x) == 0x3f167917 and _bits(sc.y) == 0x3f4f1bbf, "sincos(0.1): the cosine's own phase")
	var r := VuTrig.yaw_rows(0.1)
	check(_bits(r[0].x) == 0x3f4f1bbd and _bits(r[0].z) == 0xbf167918 and _bits(r[2].x) == 0x3f167918
			and _bits(r[2].z) == 0x3f4f1bbd and r[1] == Vector3(0, 1, 0), "yaw_rows(0.1): rows (c, 0, -s), (0, 1, 0), (s, 0, c)")


## FUN_0024a7a8 / FUN_0024a860 / FUN_0024a8b8.
func _actions_44_45() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	for c in [[0, 45.0], [1, 25.0], [2, 23.0], [3, 20.0], [4, 0.0], [6, 0.0]]:
		m.w32(b + AiBrain.B_LEVEL, c[0])
		m.w32(b + AiThink.B_SECOND, 1)
		check(AiTactics.start(t, b, 0x44) and m.f32(b + AiTactics.B_DEADLINE) == c[1] and m.u32(b + AiThink.B_SECOND) == 0,
			"0x44: level %d waits %.0f frames" % [c[0], c[1]])
	m.wf(b + AiTactics.B_DEADLINE, 2.0)
	m.wf(b + AiThink.B_TIME, 0.0)
	m.w32(b + AiThink.B_DIRS, 3)
	m.w32(b + AiThink.B_REQUEST, 0x40)
	m.w32(b + AiThink.B_END_A, 4)
	for k in 2:
		check(AiTactics.update(t, b, 0x44) == 0 and m.s32(b + AiThink.B_STATE) != 2, "0x44: frame %d still waits" % (k + 1))
	AiTactics.update(t, b, 0x44)
	check(m.s32(b + AiThink.B_STATE) == 2 and m.u32(b + AiThink.B_DIRS) == 0 and m.u32(b + AiThink.B_REQUEST) == 0
			and m.u32(b + AiThink.B_END_A) == 0, "0x44: past the wait the action ends, the words cleared")
	m.w32(b + AiThink.B_SECOND, 1)
	m.w32(b + AiTactics.B_COMMAND, 1)
	check(AiTactics.start(t, b, 0x45) and m.f32(b + AiTactics.B_DEADLINE) == 30.0 and m.u32(b + AiThink.B_SECOND) == 0
			and m.u32(b + AiTactics.B_COMMAND) == 0, "0x45: its start's words")
	AiTactics.update(t, b, 0x45)
	check(m.s32(b + AiTactics.B_GATE) == 1, "0x45: updated as a command tactic")


## FUN_00243040 / ..90 / ..108, FUN_00250e90, FUN_00242e20, FUN_00242f30.
func _guard_helpers() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	for c in [[AiThink.B_COUNT_A, 2, 1], [AiThink.B_COUNT_A, 0, 0], [AiThink.B_COUNT_B, 0, -1], [AiThink.B_COUNT_B, -1, -1],
			[AiThink.B_COUNT_C, 1, 0], [AiThink.B_COUNT_C, 0, 0]]:
		m.w32(b + c[0], c[1])
		AiTactics.count_down(t, b, c[0])
		check(m.s32(b + c[0]) == c[2], "count down +0x%x from %d -> %d" % [c[0], c[1], c[2]])
	# the stun gap
	check(AiTactics.stun_gap(t, P1) == 0, "stun gap: 0 without value 2 = 3")
	_value(t, P1, 2, 3)
	check(AiTactics.stun_gap(t, P1) == 0, "stun gap: 0 without a flag 0xe")
	_flag(t, P1, 0xe)
	_left(t, P2, 4)                                  # the attack under way is the opponent's: 5 frames to its end
	for c in [[2.0, 3], [9.0, -4]]:
		m.wf(P1 + AiPick.F_STUN, c[0])
		check(AiTactics.stun_gap(t, P1) == c[1], "stun gap: own stun %.0f against 5 frames -> %d" % [c[0], c[1]])
	_left(t, P2, 19)
	m.wf(P1 + AiPick.F_STUN, 10.0)
	check(AiTactics.stun_gap(t, P1) == -999, "stun gap: neither within 5 frames")
	_flag(t, P1, 0xe, 0)
	_flag(t, P2, 0xe)
	_left(t, P1, 4)                                  # the own attack against the opponent's stun
	m.wf(P2 + AiPick.F_STUN, 2.0)
	check(AiTactics.stun_gap(t, P1) == -3, "stun gap: the own attack, the other's stun 2 -> -3")
	m.w16(P1 + AiThink.F_CH1_MOTION, 0xffff)
	check(AiTactics.stun_gap(t, P1) == -999, "stun gap: -999 without that channel")
	# reeling
	t = _machine()
	m = t.m
	b = AiBrain.brain(0)
	check(not AiTactics.reels(t, P2), "reels: nothing")
	for v in [6, 0x21]:
		m.w16(P2 + AiTactics.F_STANCE25, v)
		check(AiTactics.reels(t, P2), "reels: value 0x16 %x" % v)
	m.w16(P2 + AiTactics.F_STANCE25, 0)
	for c in [[0xb, 0x184, true], [0x11, 0x15b, true], [0xb, 0x15b, false]]:
		m.w16(P2 + AiThink.F_CHAR, c[0])
		m.w16(P2 + AiThink.F_CH1_MOTION, c[1])
		check(AiTactics.reels(t, P2) == c[2], "reels: character %x motion %x" % [c[0], c[1]])
	m.w16(P2 + AiThink.F_CHAR, 0)
	_value(t, P2, 0x2a, 0x1c)
	var word := AiTactics.G_REELING + 4
	for v in [1, 0]:
		m.w32(word, v)
		var twin := t.vm.rng.libc
		check(AiTactics.reels(t, P2) == (v == 1) and t.vm.rng.libc == twin, "reels: in value 0x2a 0x1c the side's word %d" % v)
	m.w32(word, 7)
	_flag(t, P2, 0x21)
	AiTactics.reels(t, P2)
	check(m.u32(word) <= 1, "reels: flag 0x21 draws the word again")
	# the guard's request
	var cases := [[[], 0, 0x40], [[0x15], 1, 0x80], [[0x15], 0, 0x40], [[0x17], 1, 0x40], [[0x18], 0, 0x80],
			[[0x15, 0x18], 0, 0x80], [[0x17, 0x18], 0, 0x40]]
	for c in cases:
		_answers(t).clear()
		for i in c[0]:
			_answers(t)["%x:%x" % [P2, i]] = 1
		_flag(t, P1, 2, c[1])
		AiTactics.guard_request(t, b, P1)
		check(m.u32(b + AiThink.B_REQUEST) == c[2], "guard request: sensors %s, flag 2 %d -> %x" % [c[0], c[1], c[2]])
	_answers(t).clear()
	_answers(t)["%x:%x" % [P2, 0x18]] = 1
	_answers(t)["%x:%x" % [P2, 0x1d]] = 1
	var seen := {}
	for i in 60:
		AiTactics.guard_request(t, b, P1)
		seen[m.u32(b + AiThink.B_REQUEST)] = seen.get(m.u32(b + AiThink.B_REQUEST), 0) + 1
	check(seen.keys().size() == 2 and seen.get(0x40, 0) > seen.get(0x80, 0), "guard request: 0x18 with 0x1d draws, 0x40 the more often (%s)" % [seen])


## FUN_00230768, FUN_002309a0 and FUN_00250898 on stage 1's square (half side 7): P1 at x = 6.8 facing +z.
func _probes() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	m.wf(P1 + AiThink.F_PLACE, 6.8)
	m.wf(P2 + AiThink.F_PLACE, 6.8)
	m.wf(P2 + AiThink.F_PLACE + 8, 1.0)
	AiTactics.probe_edges(t, b)
	check(t.ai.unknown.get("area polygon not built", 0) == 1 and m.u32(b + AiTactics.B_PROBED) == 1, "probes: a gap without the polygon")
	m.w32(b + AiTactics.B_PROBED, 0)
	AiArea.build(m, 1)
	m.wf(b + AiTactics.B_PROBE_LOW, 3.0)
	AiTactics.probe_edges(t, b)
	var p: Array = range(8).map(func(i: int) -> float: return m.f32(b + AiTactics.B_PROBES + 4 * i))
	check(m.u32(b + AiTactics.B_SAFE) == 0x1f and p[0] == p[4] and p[1] == p[3] and p[2] < p[1] and p[1] < p[0]
			and p[5] == 1.0 and p[7] == 1.0 and m.f32(b + AiTactics.B_PROBE_LOW) == 0.0,
		"probes: the five outward ones are inside the margin (%s, safe %x)" % [p, m.u32(b + AiTactics.B_SAFE)])
	m.w32(b + AiTactics.B_SAFE, 0x2a)
	AiTactics.probe_edges(t, b)
	check(m.u32(b + AiTactics.B_SAFE) == 0x2a, "probes: once a frame")
	check(AiTactics.side_step(t, b) == 2, "side step: the probes of this frame are read (0x2a: weight 2 against 1)")
	for c in [[0x20, 1], [0x2, 2], [0x42, 1], [0x24, 2], [0x1f, 2], [0xe0, 1]]:
		m.w32(b + AiTactics.B_SAFE, c[0])
		check(AiTactics.side_step(t, b) == c[1], "side step: safe %x -> %d" % [c[0], c[1]])
	# a tie (both or neither with equal weights) goes by the opponent's body
	for c in [[1, 0, 1], [3, 0, 2], [1, 0x22, 1], [3, 0x22, 2], [0, 0, 1]]:
		m.w16(P2 + AiThink.F_RESOURCE, c[0])
		m.w32(b + AiTactics.B_SAFE, c[1])
		check(AiTactics.side_step(t, b) == c[2], "side step: resource %d, safe %x -> %d" % [c[0], c[1], c[2]])


## FUN_00247fd0.
func _guard_start() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	_flag(t, P1, 3)
	for w in [AiTacticsGuard.B_ARG, AiTacticsGuard.B_THROWN, AiTacticsGuard.B_AIM, AiThink.B_SECOND, AiThink.B_END_A]:
		m.w32(b + w, 9)
	var twin := ThinkTest._twin(t.vm.rng)
	check(AiTactics.start(t, b, 0x22), "0x22 starts")
	var d := twin.ai_float()
	check(m.f32(b + AiTactics.B_DEADLINE) == AiThink._add(AiThink._mul(VuTrig.cos_t(d), AiThink._bits(0x411fffff)), 50.0),
		"guard start: the deadline 50 + 10 cos(a draw of a turn)")
	check(m.u32(b + AiThink.B_REQUEST) == 0x40 and m.s32(b + AiTacticsGuard.S_STATE) == 0 and m.s8(b + AiTacticsGuard.B_WAIT) == 3
			and [AiTacticsGuard.B_ARG, AiTacticsGuard.B_THROWN, AiTacticsGuard.B_AIM, AiThink.B_SECOND, AiThink.B_END_A].all(
					func(w: int) -> bool: return m.u32(b + w) == 0), "guard start: flag 3 guards, the words cleared")
	_flag(t, P1, 0xe)
	AiTactics.start(t, b, 0x3a)
	check(m.s32(b + AiTacticsGuard.S_STATE) == 7, "guard start: with flag 0xe in state 7")
	_flag(t, P1, 0xe, 0)
	_flag(t, P1, 3, 0)
	var states := {}
	for i in 60:
		AiTactics.start(t, b, 0x24)
		states[[m.s32(b + AiTacticsGuard.S_STATE), m.u32(b + AiThink.B_REQUEST)]] = true
	check(states.size() == 2 and states.has([0, 0x40]) and states.has([9, 0]),
		"guard start: without flag 3 a draw guards or does nothing (%s)" % [states.keys()])


## 0x2483f0's first draw of command 0xc: the update ends when the command starts (a regression: it went on and wrote the
## opponent's value 0xa word); a draw that misses moves the deadline and goes on.
func _guard_command() -> void:
	var drawn := 0
	var missed := 0
	for k in 40:
		var t := _machine()
		var m := t.m
		var b := AiBrain.brain(0)
		t.vm.rng.seed_all(SEED + k)
		_command(t, 2, {"start": 0x31, "range": 2000})
		_weigh(t, 0, 2, 5, 1 << 11)
		m.w32(b + AiBrain.B_LEVEL, 5)
		m.wf(P1 + AiThink.F_DIST, 2.0)
		m.w16(P2 + AiTactics.F_STANCE25, 3)
		_value(t, P2, 0xa, 1)
		m.wf(b + AiTactics.B_DEADLINE, 100.0)
		var r := AiTactics.update(t, b, 0x22)
		check(r == 0 and m.s8(b + AiTacticsGuard.B_DRAWN) == 1, "guard command: seed %d draws" % k)
		if m.u16(b + AiTacticsGuard.B_ARG) == 0xc:
			drawn += 1
			check(m.u32(b + AiTacticsGuard.B_THROWN) == 0 and m.s32(b + AiThink.B_END_A) >= 2 and m.s32(b + AiThink.B_END_A) <= 4
					and m.u32(b + AiPick.B_CACHE_ON) == 1 and m.u32(b + AiPick.B_CACHE_CMD) == 2
					and m.f32(b + AiTactics.B_DEADLINE) == 100.0, "guard command: seed %d starts command 0xc and ends the update" % k)
			# the countdown: the command runs when one frame is left
			var left := m.s32(b + AiThink.B_END_A)
			for i in left - 1:
				AiTactics.update(t, b, 0x22)
			check(m.s32(b + AiThink.B_END_A) == 1 and m.s32(b + AiTactics.B_GATE) == 1, "guard command: seed %d runs it after %d frames" % [k, left - 1])
		else:
			missed += 1
			check(m.u32(b + AiTacticsGuard.B_THROWN) == 1 and m.f32(b + AiTactics.B_DEADLINE) == 130.0,
					"guard command: seed %d misses, the deadline 30 frames on" % k)
	check(drawn > 5 and missed > 5, "guard command: level 5 draws it half the time (%d / %d)" % [drawn, missed])


## A machine for the tactics 0x1e .. 0x3d: level 6, the gate open, this frame's probes read (safe 0x4: side 2), P1 3 m from
## the centre and 2 m from P2, command 2 weighted for the tactic masks of the commands 0x10 and 0x1b.
func _walker() -> AiThink:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	m.alloc(AiTacticsMoves.G_GRAB, 4)
	m.w32(b + AiBrain.B_LEVEL, 6)
	m.w32(b + AiTactics.B_GATE, 2)
	m.w32(b + AiTactics.B_PROBED, 1)
	m.w32(b + AiTactics.B_SAFE, 0x4)
	m.wf(b + AiTactics.B_DEADLINE, 1000.0)
	m.wf(P1 + AiThink.F_PLACE, 3.0)
	m.wf(P1 + AiThink.F_DIST, 2.0)
	_command(t, 2, {"start": 0x31, "range": 2000})
	_weigh(t, 0, 2, 5, 1 << 15 | 1 << 26)
	return t


## The words `values` of the brain.
static func _words(t: AiThink, values: Dictionary) -> void:
	for at in values:
		t.m.w32(AiBrain.brain(0) + int(at), int(values[at]))


static func _word(t: AiThink, at: int) -> int:
	return t.m.u32(AiBrain.brain(0) + at)


static func _ended(t: AiThink) -> bool:
	return t.m.s32(AiBrain.brain(0) + AiThink.B_STATE) == 2


## The key 0x2f: the opponent's value 0x16 0x23, the own value 0 5 with value 0xa 5.
static func _key_2f(t: AiThink) -> void:
	_value(t, P2, 0x16, 0x23)
	_value(t, P1, 0, 5)
	_value(t, P1, 0xa, 5)


## The opponent's flag 0x23 for a frame (the level 6's bound of the keys 0x2d .. 0x38).
static func _timer_on(t: AiThink) -> void:
	_flag(t, P2, 0x23)
	t.m.wf(AiEvents.TIMERS + AiEvents.TIMER_SIZE, 1.0)


## The starts of the table 0x4d0be0 for 0x1e .. 0x3d: the wait cos(first draw) x span + base, which of them clear the gate
## words (FUN_00243630) and the second word, and each tactic's own words.
func _moves_starts() -> void:
	var waits := {0x1e: [0x418c0000, 35.0], 0x20: [0x4157ffff, 45.0], 0x23: [0x410fffff, 30.0], 0x25: [0x413fffff, 60.0],
			0x26: [0x412fffff, 55.0], 0x27: [0x410fffff, 30.0], 0x28: [0x410fffff, 30.0], 0x29: [0x410fffff, 30.0],
			0x2d: [0x410fffff, 30.0], 0x35: [0x413fffff, 40.0], 0x36: [0x413fffff, 40.0], 0x37: [0x40bfffff, 30.0],
			0x38: [0x40bfffff, 30.0], 0x39: [0x410fffff, 30.0], 0x3b: [0x40dfffff, 35.0], 0x3c: [0x410fffff, 30.0],
			0x3d: [0x40bfffff, 20.0]}
	var fixed := {0x21: 30.0, 0x34: 15.0}
	for a in range(0x1e, 0x3e):
		if a in [0x1f, 0x22, 0x24, 0x2c, 0x3a]:
			continue
		var t := _walker()
		var m := t.m
		var b := AiBrain.brain(0)
		_words(t, {AiTactics.B_GATE: 9, AiTactics.B_GATE_OUT: 9, AiTactics.B_DELAY: 9, AiThink.B_SECOND: 9})
		var twin := ThinkTest._twin(t.vm.rng)
		check(AiTactics.start(t, b, a), "0x%x starts" % a)
		if waits.has(a):
			var w: Array = waits[a]
			var c := VuTrig.cos_t(twin.ai_float())
			var want := AiThink._add(AiThink._mul(c, AiThink._bits(int(w[0]))), float(w[1]))
			check(m.f32(b + AiTactics.B_DEADLINE) == want, "0x%x waits cos(draw) x span + %.0f" % [a, w[1]])
		elif fixed.has(a):
			check(m.f32(b + AiTactics.B_DEADLINE) == fixed[a], "0x%x waits %.0f frames" % [a, fixed[a]])
		var gate := [m.s32(b + AiTactics.B_GATE), m.s32(b + AiTactics.B_GATE_OUT), m.s32(b + AiTactics.B_DELAY)]
		if a in [0x23, 0x2a, 0x2b, 0x2d, 0x2e, 0x2f]:
			check(gate == [9, 9, 9], "0x%x keeps the gate (%s)" % [a, gate])
		elif a == 0x34:
			check(gate == [1, 0, 1], "0x34 opens the gate after its delay (%s)" % [gate])
		elif a == 0x3d:
			check(gate == [0, 0, 2], "0x3d clears the gate, the delay its period 2 at level 6 (%s)" % [gate])
		else:
			check(gate == [0, 0, 0], "0x%x clears the gate (%s)" % [a, gate])
		check(m.u32(b + AiThink.B_SECOND) == (9 if a >= 0x30 and a <= 0x34 else 0), "0x%x: the second word" % a)
	_starts_walkers()
	_starts_answers()
	_starts_requests()


func _starts_walkers() -> void:
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	_words(t, {AiTacticsMoves.B_TICKS: 9, AiTacticsMoves.B_PHASE: 9, AiTacticsMoves.B_ARG: 9})
	AiTactics.start(t, b, 0x20)
	check(_word(t, AiTacticsMoves.B_WORD) == 2 and _word(t, AiTacticsMoves.B_S) == 4
			and _word(t, AiTacticsMoves.B_TICKS) == 0 and _word(t, AiTacticsMoves.B_PHASE) == 0 and _word(t, AiTacticsMoves.B_ARG) == 0,
		"0x20: the open side, level 6 the state 4")
	var seen := {}
	for k in 40:
		t.vm.rng.seed_all(SEED + k)
		m.w32(b + AiBrain.B_LEVEL, 2)
		var twin := ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x20)
		twin.ai_float()                                   # the wait
		twin.ai_float()                                   # side_open's flip below level 4
		var want := 4 if twin.ai_float() < AiThink._bits(0x3f333333) else 0
		check(_word(t, AiTacticsMoves.B_S) == want, "0x20: level 2 draws the state 4 below 0.7 (seed %d)" % k)
		seen[want] = true
	check(seen.size() == 2, "0x20: both states at level 2")
	m.w32(b + AiBrain.B_LEVEL, 0)
	AiTactics.start(t, b, 0x20)
	check(_word(t, AiTacticsMoves.B_S) == 0, "0x20: level 0 never the state 4")
	# 0x27 / 0x28: from level 6 the state 4 and one draw more for FUN_0022f240's weight (0 without the opponent's motion)
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	for c in [[6, 4], [0, 0]]:
		m.w32(b + AiBrain.B_LEVEL, c[0])
		var twin := ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x27)
		twin.ai_float()
		if c[1] == 4:
			twin.ai_float()
		check(_word(t, AiTacticsMoves.B_S) == c[1] and t.vm.rng.ai_float_turn == twin.ai_float_turn
				and _word(t, AiTacticsMoves.B_WORD) == 2, "0x27: level %d the state %d" % [c[0], c[1]])
	m.wf(b + AiThink.B_AREA + 8, -2.5)
	AiTactics.start(t, b, 0x29)
	check(_word(t, AiTacticsMoves.B_WORD) == 8 and m.f32(b + AiTacticsMoves.B_OFFSET) == -2.5, "0x29: forward, the area word kept")
	AiTactics.start(t, b, 0x2b)
	check(_word(t, AiThink.B_DIRS) == 2, "0x2b: the side step's direction at once")
	# 0x2e / 0x2f: the second direction from a draw of 5 and the side, the first from a draw of 20
	var firsts := {}
	for k in 80:
		t.vm.rng.seed_all(SEED + k)
		var a := 0x2e + (k & 1)
		var side: int = 1 + ((k >> 1) & 1)
		m.w32(b + AiTactics.B_SAFE, 0x20 if side == 1 else 0x2)
		var twin := ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, a)
		var r := twin.ai_rand(5)
		var second := (5 if side == 1 else 6) if a == 0x2f or r != 0 else side
		var i := twin.ai_rand(20)
		var first: int = [4, 0, 0, 0, 8, 8, 8, 8][i] if i < 8 else side
		check(_word(t, AiTacticsMoves.B_SIDE_WORD) == second and _word(t, AiTacticsMoves.B_WORD) == first
				and m.f32(b + AiTacticsMoves.B_SUB) == 0.0, "0x%x side %d seed %d: %d then %d" % [a, side, k, first, second])
		firsts[first] = true
	check(firsts.size() >= 5, "0x2e: the first directions drawn (%s)" % [firsts.keys()])
	# 0x35: back and / or the open side by a draw of 6; back alone against character 0x12 in motion 0x1a8 or value 0x2a 0x16
	m.w32(b + AiTactics.B_SAFE, 0x2)
	var words := {}
	for k in 60:
		t.vm.rng.seed_all(SEED + k)
		var twin := ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x35)
		twin.ai_float()
		var r := twin.ai_rand(6)
		var want := 4 if r >= 3 else (6 if r < 2 else 2)
		check(_word(t, AiTacticsMoves.B_WORD) == want, "0x35 seed %d: draw %d -> %d" % [k, r, want])
		words[want] = true
	check(words.size() == 3, "0x35: all three words")
	for c in [[0x12, 0x1a8, 0], [0, 0, 0x16]]:
		for k in 8:
			t.vm.rng.seed_all(SEED + k)
			m.w16(P2 + AiThink.F_CHAR, c[0])
			m.w16(P2 + AiThink.F_CH1_MOTION, c[1])
			_value(t, P2, 0x2a, c[2])
			AiTactics.start(t, b, 0x35)
			check(_word(t, AiTacticsMoves.B_WORD) == 4, "0x35: back alone against %s" % [c])
	# 0x38: the direction of the centre against the fighters' line (A10 DAT_00419dd8, half a turn on for side 1)
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	for c in [[0, 0.5, 4], [0, 0.25, 2], [0, 0.75, 1], [0, 0.0, 8], [1, 0.25, 1]]:
		m.w8(P1 + AiThink.F_SIDE, c[0])
		m.wf(MotionVM.g(AiTacticsMoves.G_YAW), c[1])
		AiTactics.start(t, b, 0x38)
		check(_word(t, AiTacticsMoves.B_WORD) == c[2] and _word(t, AiTacticsMoves.B_S) == 0xb,
				"0x38: side %d, bearing %.2f -> %d, not %d" % [c[0], c[1], c[2], _word(t, AiTacticsMoves.B_WORD)])
	m.w8(P1 + AiThink.F_SIDE, 0)
	m.wf(P1 + AiThink.F_PLACE, 1.0)
	AiTactics.start(t, b, 0x38)
	check(_word(t, AiTacticsMoves.B_WORD) == 0 and m.f32(b + AiTactics.B_DEADLINE) == 1.0,
			"0x38: within 1.5 m of the centre a frame's wait and no direction")


func _starts_answers() -> void:
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	for c in [[0, 0, 0, 0.0], [1, 0, 4, 0.0], [1, 0x14, 0, 0.0], [0, 0, 0, 20.0]]:
		t.vm.rng.seed_all(SEED)
		_flag(t, P1, 0xe, c[0])
		_value(t, P1, 0x2c, c[1])
		_value(t, P2, 0x16, 0xf if c[3] != 0.0 else 0)
		var twin := ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x25)
		var w := AiThink._add(AiThink._mul(VuTrig.cos_t(twin.ai_float()), AiThink._bits(0x413fffff)), 60.0)
		check(_word(t, AiTacticsMoves.B_S) == c[2] and m.s8(b + AiTacticsMoves.B_ANSWER) == 1
				and m.s8(b + AiTacticsMoves.B_LEAD) == 2 and m.s8(b + AiTacticsMoves.B_TIMER) == 0
				and m.f32(b + AiTactics.B_DEADLINE) == AiThink._add(w, c[3]),
				"0x25: flag 0xe %d, value 0x2c %x -> state %d, %.0f more against value 0x16 0xf" % c)
	for w in [AiTacticsMoves.B_S, AiTacticsMoves.B_COUNT]:
		m.w32(b + w, 9)
	for w in [AiTacticsMoves.B_TIMER, AiTacticsMoves.B_EARLY, AiTacticsMoves.B_HELD_ON, AiTacticsMoves.B_HOLD]:
		m.w8(b + w, 9)
	_value(t, P1, 0x10, 0x32)
	AiTactics.start(t, b, 0x26)
	check(_word(t, AiTacticsMoves.B_S) == 0 and _word(t, AiTacticsMoves.B_COUNT) == 0 and m.u8(b + AiTacticsMoves.B_BASE) == 0x27
			and m.s8(b + AiTacticsMoves.B_LEAD) == 2 and m.s8(b + AiTacticsMoves.B_ANSWER) == 1
			and [AiTacticsMoves.B_TIMER, AiTacticsMoves.B_EARLY, AiTacticsMoves.B_HELD_ON, AiTacticsMoves.B_HOLD].all(
					func(w: int) -> bool: return m.u8(b + w) == 0), "0x26: its words, the frames of value 0x10 0x32")
	_value(t, P1, 0x10, 1)
	AiTactics.start(t, b, 0x26)
	check(m.u8(b + AiTacticsMoves.B_BASE) == 0x27, "0x26: another value 0x10 keeps them")


func _starts_requests() -> void:
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	for c in [[0x30, 0x20000, 0x12], [0x31, 0x100000, 0x13], [0x33, 0, 0x15]]:
		_words(t, {AiThink.B_DIRS: 9})
		AiTactics.start(t, b, c[0])
		check(_word(t, AiTacticsMoves.B_REQ_WORD) == c[1] and _word(t, AiTacticsMoves.B_S) == c[2]
				and _word(t, AiThink.B_DIRS) == (0 if c[0] == 0x33 else 9), "0x%x: request %x, state %x" % c)
	var requests := {}
	for k in 20:
		t.vm.rng.seed_all(SEED + k)
		var twin := ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x32)
		var want := 0x40000 if twin.ai_float() < 0.5 else 0x80000
		check(_word(t, AiTacticsMoves.B_REQ_WORD) == want and _word(t, AiTacticsMoves.B_S) == 0x14, "0x32 seed %d" % k)
		requests[want] = true
	check(requests.size() == 2, "0x32: both requests")
	# 0x34: level 6 always takes a grab's state (0xf against value 0xf 1 90 % of the time) and 1 frame of delay, level 0
	# neither and 9; 9 more against the characters' resources 0xc / 2 while DAT_0041adec is 1
	for c in [[6, 0, 0, 1], [0, 0, 0, 9], [6, 0xc, 1, 10], [0, 2, 1, 18], [6, 0xc, 0, 1]]:
		m.w32(b + AiBrain.B_LEVEL, c[0])
		m.w16(P2 + AiThink.F_RESOURCE, c[1])
		m.w32(AiTacticsMoves.G_GRAB, c[2])
		AiTactics.start(t, b, 0x34)
		var s := _word(t, AiTacticsMoves.B_S)
		check(m.s32(b + AiTactics.B_DELAY) == c[3] and (s in [0xf, 0x10] if c[0] == 6 else s == 0),
				"0x34: level %d, resource %d, word %d -> delay %d, state %x" % [c[0], c[1], c[2], c[3], s])
	m.w32(b + AiBrain.B_LEVEL, 6)
	for v in [1, 0]:
		_value(t, P2, 0xf, v)
		var count := 0
		for k in 60:
			t.vm.rng.seed_all(SEED + k)
			AiTactics.start(t, b, 0x34)
			count += int(_word(t, AiTacticsMoves.B_S) == 0xf)
		check(count > 45 if v == 1 else count < 15, "0x34: against value 0xf %d the state 0xf %d of 60" % [v, count])
	# 0x3d: the period of the level
	for c in [[0, 0x3d, 0x3d], [1, 0x3d, 0x3d], [2, 6, 8], [3, 3, 6], [4, 3, 5], [5, 2, 3], [6, 2, 2]]:
		m.w32(b + AiBrain.B_LEVEL, c[0])
		var seen := {}
		for k in 30:
			t.vm.rng.seed_all(SEED + k)
			AiTactics.start(t, b, 0x3d)
			var p := m.s32(b + AiTacticsMoves.B_REPEAT)
			check(p == m.s32(b + AiTactics.B_DELAY) and _word(t, AiTacticsMoves.B_SIDE_WORD) == 1, "0x3d: delay and side word")
			seen[p] = true
		check(seen.keys().min() == c[1] and seen.keys().max() == c[2], "0x3d: level %d periods %d .. %d (%s)" % [c[0], c[1], c[2], seen.keys()])


## FUN_00230a90, FUN_002508d0, FUN_00240488.
func _moves_helpers() -> void:
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	# the probes of one side 2 apart decide, else the opponent's body (resource 1 -> 1, 3 -> 2)
	for c in [[0x4, 1, 2], [0x40, 1, 1], [0x2, 1, 1], [0x2, 3, 2], [0x0, 3, 2], [0x4, 3, 2], [0x40, 3, 1], [0x44, 3, 2]]:
		m.w32(b + AiTactics.B_SAFE, c[0])
		m.w16(P2 + AiThink.F_RESOURCE, c[1])
		var before := t.vm.rng.ai_float_turn
		check(AiTacticsMoves.side_open(t, b) == c[2] and t.vm.rng.ai_float_turn == before,
				"open side: safe %x, resource %d -> %d without a draw at level 6" % c)
	m.w32(b + AiTactics.B_SAFE, 0x40)
	var flipped := {}
	for k in 40:
		t.vm.rng.seed_all(SEED + k)
		m.w32(b + AiBrain.B_LEVEL, 1)
		var twin := ThinkTest._twin(t.vm.rng)
		var side := AiTacticsMoves.side_open(t, b)
		var want := 2 if twin.ai_float() < AiThink._add(0.5, -AiThink._bits(0x3dcccccc)) else 1
		check(side == want, "open side: level 1 flips below 0.4 (seed %d)" % k)
		flipped[side] = true
	check(flipped.size() == 2, "open side: flipped and kept")
	m.w32(b + AiBrain.B_LEVEL, 6)
	for c in [[0, 25], [1, 23], [2, 27], [39, 40], [200, 25]]:
		m.w16(P1 + AiThink.F_RESOURCE, c[0])
		check(AiTacticsMoves.reach(t, P1) == AiThink._div(float(c[1]), 10.0), "reach: resource %d" % c[0])
	# free to step: the opponent's flag 0x23 for 15 frames, own flag 3, and own flag 0xe clear or the channel out of frames
	m.w16(P1 + AiThink.F_RESOURCE, 1)
	check(not AiTacticsMoves.free_to_step(t, P1) and not AiTacticsMoves.free_to_step(t, 0), "free to step: nothing")
	_flag(t, P2, 0x23)
	m.wf(AiEvents.TIMERS + AiEvents.TIMER_SIZE, 14.0)
	_flag(t, P1, 3)
	check(not AiTacticsMoves.free_to_step(t, P1), "free to step: 14 frames are not enough")
	m.wf(AiEvents.TIMERS + AiEvents.TIMER_SIZE, 15.0)
	check(AiTacticsMoves.free_to_step(t, P1), "free to step: 15 are")
	_flag(t, P1, 0xe)
	_left(t, P1, 3)
	check(not AiTacticsMoves.free_to_step(t, P1), "free to step: flag 0xe with frames left")
	_left(t, P1, -1)
	check(AiTacticsMoves.free_to_step(t, P1), "free to step: flag 0xe out of frames")
	_flag(t, P1, 3, 0)
	check(not AiTacticsMoves.free_to_step(t, P1), "free to step: not without flag 3")


## 0x1e, 0x1f, 0x20, 0x21, 0x23 and 0x39: the walks that wait for a key to run a command.
func _moves_picks() -> void:
	# 0x1e: the request 0x80 until the key 0x2d picks the command 0x10 and runs it
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	check(AiTactics.update(t, b, 0x1e) == 0 and _word(t, AiThink.B_REQUEST) == 0x80 and not _ended(t), "0x1e: guards on")
	_timer_on(t)
	_flag(t, P1, 2)
	check(AiTactics.update(t, b, 0x1e) == 1 and _word(t, AiTacticsMoves.B_ARG) == 0x10 and _word(t, AiThink.B_END_A) == 1
			and m.u16(b + AiThink.B_TACTIC_ID) == 0x10 and (t.cmd as QueryVm).steps == 1,
			"0x1e: the key 0x2d runs the command 0x10")
	m.wf(b + AiTactics.B_DEADLINE, 0.0)
	check(AiTactics.update(t, b, 0x1e) == 1 and not _ended(t), "0x1e: the wait does not end a running command")
	_value(t, P1, 9, 1)
	AiTactics.update(t, b, 0x1e)
	check(_ended(t) and _word(t, AiThink.B_END_A) == 0 and _word(t, AiThink.B_REQUEST) == 0, "0x1e: held it ends")
	# 0x1f: ends past 30 frames, the words kept
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	_words(t, {AiThink.B_DIRS: 3, AiThink.B_END_A: 5})
	m.wf(b + AiThink.B_TIME, 29.0)
	AiTactics.update(t, b, 0x1f)
	check(not _ended(t), "0x1f: 30 frames go on")
	AiTactics.update(t, b, 0x1f)
	check(_ended(t) and _word(t, AiThink.B_DIRS) == 3 and _word(t, AiThink.B_END_A) == 5, "0x1f: past 30 it ends, no word cleared")
	# 0x20: still 3 frames, the step 4, still 4, then the step; a phase past 3 writes no direction (a regression)
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	_words(t, {AiTacticsMoves.B_WORD: 2})
	var dirs := []
	for k in 16:
		AiTactics.update(t, b, 0x20)
		dirs.append(_word(t, AiThink.B_DIRS))
	check(dirs == [0, 0, 0, 2, 2, 2, 2, 0, 0, 0, 0, 2, 2, 2, 2, 2], "0x20: the step's frames (%s)" % [dirs])
	_words(t, {AiTacticsMoves.B_PHASE: 4, AiThink.B_DIRS: 7})
	AiTactics.update(t, b, 0x20)
	check(_word(t, AiThink.B_DIRS) == 7, "0x20: past the phase 3 the direction stays")
	_words(t, {AiTacticsMoves.B_PHASE: 3, AiTacticsMoves.B_S: 4})
	_value(t, P2, 0x2a, 0x12)
	AiTactics.update(t, b, 0x20)
	check(_word(t, AiThink.B_DIRS) == 0 and _word(t, AiThink.B_REQUEST) == 0x40, "0x20: the state 4 guards value 0x2a 0x12")
	_words(t, {AiThink.B_REQUEST: 0})
	_answers(t)["%x:%x" % [P2, 0x18]] = 1
	AiTactics.update(t, b, 0x20)
	check(_word(t, AiThink.B_DIRS) == 2 and _word(t, AiThink.B_REQUEST) == 0, "0x20: not with the sensor 0x18")
	# the key 0x2f from 11.9 frames on: the command 0x1b after a count of 1 .. 5 frames at level 6
	_value(t, P2, 0x2a, 0)
	var counts := {}
	for k in 40:
		t = _walker()
		b = AiBrain.brain(0)
		m = t.m
		t.vm.rng.seed_all(SEED + k)
		_key_2f(t)
		m.wf(b + AiThink.B_TIME, 9.0)
		AiTactics.update(t, b, 0x20)
		check(_word(t, AiThink.B_END_A) == 0, "0x20: no pick before 11.9 frames")
		m.wf(b + AiThink.B_TIME, 11.0)
		AiTactics.update(t, b, 0x20)
		var n := m.s32(b + AiThink.B_END_A)
		counts[n] = true
		check(n >= 1 and n <= 5 and m.u16(b + AiThink.B_TACTIC_ID) == 0x1b, "0x20: the command 0x1b in %d frames" % n)
		var ran := 0
		for i in 8:
			ran = AiTactics.update(t, b, 0x20)
		check(ran == 1 and m.s32(b + AiThink.B_END_A) == 1, "0x20: it runs when the count is out")
	check(counts.size() >= 4, "0x20: the counts drawn (%s)" % [counts.keys()])
	# 0x20, 0x21 and 0x23 return at once after ending: nothing is picked or run (regressions)
	for a in [0x20, 0x21, 0x23]:
		t = _walker()
		b = AiBrain.brain(0)
		m = t.m
		_key_2f(t)
		_timer_on(t)
		if a == 0x21:
			_value(t, P1, 0xa, 8)                             # the key 0x30 for 0x21's pick
		check(a == 0x23 or t.event(b, AiTacticsMoves.KEY_GRAB_WAIT if a == 0x20 else 0x30) == 1, "0x%x: its key holds" % a)
		m.wf(b + AiThink.B_TIME, 20.0)
		m.wf(b + AiTactics.B_DEADLINE, 1.0)
		check(AiTactics.update(t, b, a) == 0 and _ended(t) and _word(t, AiThink.B_END_A) == 0
				and _word(t, AiTactics.B_COMMAND) == 0, "0x%x: past the wait it ends and picks nothing" % a)
	# 0x21: walks forward and runs 0x1b on the key 0x30
	t = _walker()
	b = AiBrain.brain(0)
	_words(t, {AiTacticsMoves.B_WORD: 8})
	check(AiTactics.update(t, b, 0x21) == 0 and _word(t, AiThink.B_DIRS) == 8 and _word(t, AiThink.B_END_A) == 0, "0x21: walks")
	_timer_on(t)
	_value(t, P1, 0, 5)
	_value(t, P1, 0xa, 8)
	check(AiTactics.update(t, b, 0x21) == 1 and t.m.u16(b + AiThink.B_TACTIC_ID) == 0x1b and _word(t, AiThink.B_END_A) == 1,
			"0x21: the key 0x30 runs the command 0x1b")
	# 0x23: guards until the opponent's flag 0x39 without a new motion, or flag 0x23, then the command 0x10 (no gate)
	for c in [[0x39, 1, false], [0x39, 0, true], [0x23, 1, true]]:
		t = _walker()
		b = AiBrain.brain(0)
		_words(t, {AiTactics.B_GATE: 2, AiThink.B_OPP_NEW: c[1], AiThink.B_OPP_DOWN: 0})
		_flag(t, P2, c[0])
		var r := AiTactics.update(t, b, 0x23)
		if c[2]:
			check(r == 1 and _word(t, AiThink.B_OPP_DOWN) == 1 and t.m.u16(b + AiThink.B_TACTIC_ID) == 0x10,
					"0x23: flag 0x%x runs the command 0x10" % c[0])
		else:
			check(r == 0 and _word(t, AiThink.B_REQUEST) == 0x80 and _word(t, AiThink.B_OPP_DOWN) == 0,
					"0x23: flag 0x39 with a new motion keeps guarding")
	t = _walker()
	b = AiBrain.brain(0)
	_words(t, {AiTactics.B_GATE: 0})
	AiTactics.update(t, b, 0x23)
	check(_word(t, AiThink.B_REQUEST) == 0x80, "0x23: guards with the gate shut")
	# 0x39: a still frame, the step, the key 0x2f runs 0x1b
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	_words(t, {AiTacticsMoves.B_WORD: 1, AiTacticsMoves.B_PHASE: 0})
	AiTactics.update(t, b, 0x39)
	check(_word(t, AiThink.B_DIRS) == 0, "0x39: a still frame first")
	AiTactics.update(t, b, 0x39)
	check(_word(t, AiThink.B_DIRS) == 1, "0x39: then the step")
	_key_2f(t)
	check(AiTactics.update(t, b, 0x39) == 1 and m.u16(b + AiThink.B_TACTIC_ID) == 0x1b, "0x39: the key 0x2f runs 0x1b")
	_value(t, P1, 9, 1)
	m.wf(b + AiThink.B_TIME, 3.0)
	AiTactics.update(t, b, 0x39)
	check(_ended(t) and _word(t, AiThink.B_DIRS) == 0, "0x39: held past 2 frames it ends")


## 0x25 and 0x26: the answer to an attack.
func _moves_answers() -> void:
	const ATTACK := 0x1e20000
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	m.alloc(ATTACK, 0x40)
	# 0x25 in the state 4: guards until the opponent's flag 0x39 (no gate)
	_words(t, {AiTacticsMoves.B_S: 4, AiTactics.B_GATE: 0})
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiThink.B_REQUEST) == 0x40 and not _ended(t), "0x25: the state 4 guards")
	_flag(t, P2, 0x39)
	AiTactics.update(t, b, 0x25)
	check(_ended(t), "0x25: flag 0x39 ends it")
	# level 6, no attack record: draws nothing early, the request 0x40 after 10 frames
	_flag(t, P2, 0x39, 0)
	_words(t, {AiThink.B_STATE: 0, AiTacticsMoves.B_S: 0, AiTactics.B_GATE: 2, AiThink.B_FALLBACK: 0})
	m.wf(b + AiThink.B_TIME, 0.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiTacticsMoves.B_S) == 0xd and m.s8(b + AiTacticsMoves.B_ANSWER) == 1 and m.s8(b + AiTacticsMoves.B_LEAD) == 2
			and m.s8(b + AiTacticsMoves.B_TIMER) == 0 and _word(t, AiThink.B_REQUEST) == 0, "0x25: aimed, waits")
	m.wf(b + AiThink.B_TIME, 10.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiThink.B_REQUEST) == 0x40, "0x25: past 10 frames it guards")
	# the attack's frame 20 less 2: the answer from the sensors, then the state 0xe
	m.w32(P2 + AiPick.F_OPP_ATTACKS, ATTACK)
	m.w16(ATTACK + AiTacticsMoves.REC_ACTIVE, 20)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 11.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiThink.B_REQUEST) == 0x40 and _word(t, AiTacticsMoves.B_S) == 0xd, "0x25: 7 frames ahead it guards")
	m.wf(P2 + AiThink.F_CH1_CLOCK, 12.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiThink.B_REQUEST) == 0, "0x25: 6 frames ahead nothing")
	_answers(t)["%x:%x" % [P2, 0x1a]] = 1
	_answers(t)["%x:%x" % [P2, 0x1b]] = 1
	m.wf(P2 + AiThink.F_CH1_CLOCK, 18.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiThink.B_REQUEST) == 0x2000 and _word(t, AiTacticsMoves.B_S) == 0xe and m.f32(b + AiTacticsMoves.B_COUNT) == 0.0,
			"0x25: the answer 0x2000 by the sensors 0x1a / 0x1b")
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiThink.B_REQUEST) == 0 and not _ended(t), "0x25: the first frame of the state 0xe waits")
	AiTactics.update(t, b, 0x25)
	check(_ended(t), "0x25: the second without value 0x16 ends it")
	# against value 0x16 0xf the attack's end is the own character's (here 0x41), and the draw of the lead stays
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	m.alloc(ATTACK, 0x40)
	m.w32(P2 + AiPick.F_OPP_ATTACKS, ATTACK)
	m.w16(ATTACK + AiTacticsMoves.REC_ACTIVE, 20)
	_value(t, P2, 0x16, 0xf)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 60.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiTacticsMoves.B_S) == 0xd and m.s8(b + AiTacticsMoves.B_LEAD) == 2, "0x25: 0x41 - 2 not reached at 60")
	m.wf(P2 + AiThink.F_CH1_CLOCK, 63.0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiTacticsMoves.B_S) == 0xe, "0x25: reached at 63")
	# level 0 answers at once with one of the four
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	m.w32(b + AiBrain.B_LEVEL, 0)
	AiTactics.update(t, b, 0x25)
	check(_word(t, AiTacticsMoves.B_S) == 0xe and m.s8(b + AiTacticsMoves.B_ANSWER) == 0
			and _word(t, AiThink.B_REQUEST) in AiTacticsMoves.ANSWERS, "0x25: level 0 answers at once")
	# the answer's sensors: 0x17 with 0x16 any, without it 0x8000 / 0x2000; 0x18: 0x10000 / 0x4000; 0x19 any; none keeps it
	t = _walker()
	b = AiBrain.brain(0)
	for c in [[[0x1a], [0x4000]], [[0x17, 0x16], [0x2000, 0x4000, 0x8000, 0x10000]], [[0x17], [0x2000, 0x8000]],
			[[0x18], [0x4000, 0x10000]], [[0x19], [0x2000, 0x4000, 0x8000, 0x10000]], [[], [7]]]:
		_answers(t).clear()
		for i in c[0]:
			_answers(t)["%x:%x" % [P2, i]] = 1
		var seen := {}
		for k in 60:
			_words(t, {AiThink.B_REQUEST: 7})
			AiTacticsMoves._answer(t, b)
			seen[_word(t, AiThink.B_REQUEST)] = true
		var got := seen.keys()
		got.sort()
		check(got == c[1], "answer: sensors %s -> %s, not %s" % [c[0], c[1], got])
	# 0x26 at level 6: aims 2 frames ahead, counts the timer down while the record is far
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	m.alloc(ATTACK, 0x40)
	m.w32(P2 + AiPick.F_OPP_ATTACKS, ATTACK)
	m.w16(ATTACK + AiTacticsMoves.REC_ACTIVE, 20)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 17.0)
	AiTactics.update(t, b, 0x26)
	check(_word(t, AiTacticsMoves.B_S) == 0xd and m.s8(b + AiTacticsMoves.B_EARLY) == 0 and m.s8(b + AiTacticsMoves.B_ANSWER) == 1
			and m.s8(b + AiTacticsMoves.B_LEAD) == 2 and m.s8(b + AiTacticsMoves.B_TIMER) == -1 and _word(t, AiThink.B_REQUEST) == 0,
			"0x26: aimed, the timer counted")
	_answers(t)["%x:%x" % [P2, 0x17]] = 1
	m.wf(P2 + AiThink.F_CH1_CLOCK, 18.0)
	AiTactics.update(t, b, 0x26)
	var request := _word(t, AiThink.B_REQUEST)
	check(_word(t, AiTacticsMoves.B_S) == 0xe and request in [0x2000, 0x8000]
			and m.u8(b + AiTacticsMoves.B_HOLD) == (0x14 if request == 0x2000 else 0x20), "0x26: the answer %x and its frames" % request)
	# the state 0xe: with value 0x16 it waits; the opponent's value 0x10 stretches the wait once
	_value(t, P1, 0x16, 1)
	_value(t, P1, 0x10, 1)
	_value(t, P2, 0x10, 1)
	AiTactics.update(t, b, 0x26)
	AiTactics.update(t, b, 0x26)
	var held := AiThink._add(m.f32(b + AiThink.B_TIME), float(m.u8(b + AiTacticsMoves.B_HOLD)))
	check(not _ended(t) and m.s8(b + AiTacticsMoves.B_HELD_ON) == 1 and m.f32(b + AiTactics.B_DEADLINE) == held,
			"0x26: the opponent's value 0x10 moves the wait")
	AiTactics.update(t, b, 0x26)
	check(m.f32(b + AiTactics.B_DEADLINE) == held, "0x26: only once")
	_value(t, P1, 0x10, 0)
	m.wf(b + AiThink.B_TIME, held)
	AiTactics.update(t, b, 0x26)
	check(_ended(t), "0x26: past it, without the own value 0x10, the end")
	# level 0 never reads the record: its timer runs down from 0
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	m.w32(b + AiBrain.B_LEVEL, 0)
	AiTactics.update(t, b, 0x26)
	check(m.s8(b + AiTacticsMoves.B_EARLY) == 1 and m.s8(b + AiTacticsMoves.B_TIMER) == -1, "0x26: level 0")
	# a drawn count: the timer is the count + the base - the own clock, the wait one frame past it
	var drawn := 0
	for k in 80:
		t = _walker()
		b = AiBrain.brain(0)
		m = t.m
		t.vm.rng.seed_all(SEED + k)
		m.w32(b + AiBrain.B_LEVEL, 1)
		m.w8(b + AiTacticsMoves.B_BASE, 0x1b)
		m.wf(P1 + AiThink.F_CH1_CLOCK, 4.0)
		AiTactics.update(t, b, 0x26)
		var timer := m.s8(b + AiTacticsMoves.B_TIMER)
		if m.s8(b + AiTacticsMoves.B_EARLY) == 0:
			drawn += 1
			check(timer + 1 >= 3 + 0x1b - 4 and timer + 1 <= 8 + 0x1b - 4
					and m.f32(b + AiTactics.B_DEADLINE) == float(timer + 1) + 2.0,
					"0x26: seed %d, timer %d, wait %.0f" % [k, timer, m.f32(b + AiTactics.B_DEADLINE)])
	check(drawn > 3, "0x26: level 1 draws a count at times (%d)" % drawn)


## 0x27 / 0x28.
func _moves_seek() -> void:
	const ATTACK := 0x1e20000
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	m.alloc(ATTACK, 0x40)
	_words(t, {AiTacticsMoves.B_WORD: 2, AiTacticsMoves.B_S: 0})
	m.wf(b + AiThink.B_AREA, 3.0)
	m.wf(b + AiThink.B_AREA + 4, 3.0)
	AiTactics.update(t, b, 0x27)
	check(_word(t, AiThink.B_DIRS) == 0 and not _ended(t), "0x27: no step without the own sensor 3")
	_answers(t)["%x:%x" % [P1, 3]] = 1
	AiTactics.update(t, b, 0x28)
	check(_word(t, AiThink.B_DIRS) == 2, "0x28: the step")
	_words(t, {AiTacticsMoves.B_S: 4})
	_value(t, P2, 0x2a, 0x12)
	AiTactics.update(t, b, 0x27)
	check(_word(t, AiThink.B_DIRS) == 0 and _word(t, AiThink.B_REQUEST) == 0x40, "0x27: the state 4 guards value 0x2a 0x12")
	# the state 0xe: the later sensor wins within 4 frames; 6 or more guard
	_words(t, {AiTacticsMoves.B_S: 0xe, AiThink.B_REQUEST: 0})
	m.w32(P2 + AiPick.F_OPP_ATTACKS, ATTACK)
	m.w16(ATTACK + AiTacticsMoves.REC_ACTIVE, 20)
	m.wf(P2 + AiTacticsMoves.F_CH1_RATE, 1.0)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 16.0)
	for c in [[[0x15], 0x2000], [[0x15, 0x16], 0x4000], [[0x15, 0x19], 0x2000], [[0x18], 0x4000]]:
		_answers(t).clear()
		_answers(t)["%x:%x" % [P1, 3]] = 1
		for i in c[0]:
			_answers(t)["%x:%x" % [P2, i]] = 1
		_words(t, {AiThink.B_REQUEST: 0})
		AiTactics.update(t, b, 0x27)
		check(_word(t, AiThink.B_REQUEST) == c[1], "0x27: sensors %s at 4 frames -> %x" % c)
	for c in [[15.0, 0], [14.0, 0x40], [21.0, 0]]:
		m.wf(P2 + AiThink.F_CH1_CLOCK, c[0])
		_words(t, {AiThink.B_REQUEST: 0})
		AiTactics.update(t, b, 0x27)
		check(_word(t, AiThink.B_REQUEST) == c[1], "0x27: %.0f of 20 -> %x" % c)
	# a slow motion stretches the frames with a draw, even without an attack record (a regression)
	m.wf(P2 + AiTacticsMoves.F_CH1_RATE, 0.5)
	m.w32(P2 + AiPick.F_OPP_ATTACKS, 0)
	var turn := t.vm.rng.ai_float_turn
	_words(t, {AiThink.B_REQUEST: 0})
	AiTactics.update(t, b, 0x27)
	check(t.vm.rng.ai_float_turn == (turn + 1) & 3 and _word(t, AiThink.B_REQUEST) == 0x40,
			"0x27: a rate below 1 draws without a record")
	# the ring's edge: at most 0.01 away, or less than the opponent's and within 0.3 of it; held; past the wait
	for c in [[0.005, 3.0, true], [-0.01, 3.0, true], [0.02, 3.0, false], [1.0, 1.2, true], [1.0, 1.4, false], [1.2, 1.0, false]]:
		_words(t, {AiThink.B_STATE: 0, AiTacticsMoves.B_S: 0})
		m.wf(b + AiThink.B_AREA, c[0])
		m.wf(b + AiThink.B_AREA + 4, c[1])
		AiTactics.update(t, b, 0x27)
		check(_ended(t) == c[2], "0x27: edge %.3f against %.1f -> %s" % c)
	m.wf(b + AiThink.B_AREA, 3.0)
	_words(t, {AiThink.B_STATE: 0})
	_value(t, P1, 9, 1)
	m.wf(b + AiThink.B_TIME, 2.0)
	AiTactics.update(t, b, 0x28)
	check(_ended(t), "0x28: held it ends")


## 0x29 .. 0x2f, 0x35 .. 0x38, 0x3b, 0x3c.
func _moves_walks() -> void:
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	_words(t, {AiTacticsMoves.B_WORD: 8})
	m.wf(b + AiTacticsMoves.B_OFFSET, 1.0)
	for c in [[1.0, 2.0, false], [-2.4, 2.0, false], [-2.6, 2.0, true], [-0.4, 3.1, true], [3.7, 2.0, true]]:
		_words(t, {AiThink.B_STATE: 0})
		m.wf(b + AiTacticsMoves.B_OFFSET, 1.0 if c[0] > 0.0 else -1.0)
		m.wf(b + AiThink.B_AREA + 8, c[0])
		m.wf(P1 + AiThink.F_DIST, c[1])
		AiTactics.update(t, b, 0x29)
		check(_ended(t) == c[2] and _word(t, AiThink.B_DIRS) == (0 if c[2] else 8), "0x29: area %.1f, distance %.1f -> %s" % c)
	m.wf(P1 + AiThink.F_DIST, 2.0)
	# 0x2a: with flag 3 the request 0x80 / 0x2000 by the sensor 0x18, none in value 1 0xb / 0xc; the end sets the second 0x40
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	_flag(t, P1, 3)
	for c in [[0, 0, 0x2000], [1, 0, 0x80], [1, 0xb, 0], [0, 0xc, 0]]:
		_answers(t)["%x:%x" % [P2, 0x18]] = c[0]
		_value(t, P1, 1, c[1])
		_words(t, {AiThink.B_REQUEST: 0})
		AiTactics.update(t, b, 0x2a)
		check(_word(t, AiThink.B_REQUEST) == c[2] and not _ended(t), "0x2a: sensor %d, value 1 %x -> %x" % c)
	m.wf(b + AiThink.B_TIME, 30.0)
	AiTactics.update(t, b, 0x2a)
	check(_ended(t) and _word(t, AiThink.B_SECOND) == 0x40, "0x2a: past 30 frames")
	_words(t, {AiThink.B_STATE: 0, AiThink.B_SECOND: 0})
	m.wf(b + AiThink.B_TIME, 0.0)
	_flag(t, P1, 3, 0)
	AiTactics.update(t, b, 0x2a)
	check(_ended(t) and _word(t, AiThink.B_SECOND) == 0x40, "0x2a: without flag 3")
	# 0x2b / 0x2c: until 300 / 120 frames, without flag 3 or held; the request stays
	for c in [[0x2b, 300.0], [0x2c, 120.0]]:
		for how in [0, 1, 2]:
			t = _walker()
			b = AiBrain.brain(0)
			m = t.m
			_flag(t, P1, 3)
			_words(t, {AiThink.B_DIRS: 2, AiThink.B_REQUEST: 5, AiThink.B_SECOND: 6})
			m.wf(b + AiThink.B_TIME, c[1] - 1.0)
			AiTactics.update(t, b, c[0])
			check(not _ended(t) and _word(t, AiThink.B_DIRS) == (8 if c[0] == 0x2c else 2) and _word(t, AiThink.B_SECOND) == 0,
					"0x%x: goes on" % c[0])
			if how == 0:
				pass
			elif how == 1:
				_flag(t, P1, 3, 0)
				m.wf(b + AiThink.B_TIME, 0.0)
			else:
				_value(t, P1, 9, 1)
				m.wf(b + AiThink.B_TIME, 1.0)
			AiTactics.update(t, b, c[0])
			check(_ended(t) and _word(t, AiThink.B_DIRS) == 0 and _word(t, AiThink.B_REQUEST) == 5, "0x%x: ends (%d)" % [c[0], how])
	# 0x2d: free to step guards a frame, then the end
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	_words(t, {AiTacticsMoves.B_S: 0})
	_flag(t, P1, 3)
	AiTactics.update(t, b, 0x2d)
	check(not _ended(t) and _word(t, AiTacticsMoves.B_S) == 0, "0x2d: waits")
	_flag(t, P2, 0x23)
	m.wf(AiEvents.TIMERS + AiEvents.TIMER_SIZE, 15.0)
	AiTactics.update(t, b, 0x2d)
	check(not _ended(t) and _word(t, AiTacticsMoves.B_S) == 4 and _word(t, AiThink.B_REQUEST) == 0x40, "0x2d: guards")
	AiTactics.update(t, b, 0x2d)
	check(_ended(t) and _word(t, AiThink.B_REQUEST) == 0 and _word(t, AiTacticsMoves.B_S) == 0, "0x2d: then ends")
	# 0x2e: the second direction while the combo counter +0x3a5c is positive; from 8 frames on it goes on only in value 0x2c 0xe / 7 without flag 3
	for c in [[0xe, 0, false], [7, 0, false], [7, 1, true], [3, 0, true]]:
		t = _walker()
		b = AiBrain.brain(0)
		m = t.m
		_words(t, {AiTacticsMoves.B_WORD: 4, AiTacticsMoves.B_SIDE_WORD: 5})
		_value(t, P1, 0x2c, c[0])
		_flag(t, P1, 3, c[1])
		for i in 7:
			AiTactics.update(t, b, 0x2e)
		check(not _ended(t) and _word(t, AiThink.B_DIRS) == 4, "0x2e: 7 frames in the first direction")
		m.w32(P1 + AiTacticsMoves.F_COMBO, 1)
		AiTactics.update(t, b, 0x2f)
		check(_ended(t) == c[2] and _word(t, AiThink.B_DIRS) == (0 if c[2] else 5), "0x2e: value 0x2c %x, flag 3 %d -> %s" % c)
		if not c[2]:
			m.wf(b + AiThink.B_TIME, 180.0)
			AiTactics.update(t, b, 0x2e)
			check(_ended(t), "0x2e: past 180 frames")
	# 0x35 .. 0x37: the bands (0 near .. 3 far) against the start's and the reach (2.3 m)
	for c in [[0x35, 1, 2.0, 1, false], [0x35, 0, 0.5, 1, true], [0x35, 1, 2.0, 2, true], [0x35, 2, 2.9, 1, false],
			[0x36, 1, 2.0, 1, false], [0x36, 3, 6.0, 1, true], [0x36, 2, 2.9, 1, true], [0x36, 1, 2.0, 0, false],
			[0x37, 2, 2.9, 0, false], [0x37, 3, 6.0, 0, true]]:
		t = _walker()
		b = AiBrain.brain(0)
		m = t.m
		m.wf(P1 + AiThink.F_DIST, c[2])
		check(AiEvents.band(t, 0.0, P1) == c[1], "band %d at %.1f" % [c[1], c[2]])
		_words(t, {AiTacticsMoves.B_WORD: 4, AiTacticsMoves.B_BAND: c[3]})
		AiTactics.update(t, b, c[0])
		check(_ended(t) == c[4], "0x%x: band %d at %.1f from %d -> %s" % c)
	t = _walker()
	b = AiBrain.brain(0)
	_words(t, {AiTacticsMoves.B_WORD: 6, AiTacticsMoves.B_BAND: AiEvents.band(t, 0.0, P1)})
	_flag(t, P1, 2)
	AiTactics.update(t, b, 0x35)
	check(_word(t, AiThink.B_DIRS) == 0, "0x35: no side step back under flag 2")
	# 0x38: the walk until past the wait
	_words(t, {AiTacticsMoves.B_WORD: 1, AiTacticsMoves.B_S: 0xb})
	AiTactics.update(t, b, 0x38)
	check(not _ended(t) and _word(t, AiThink.B_DIRS) == 1, "0x38: walks")
	_words(t, {AiTacticsMoves.B_S: 0})
	AiTactics.update(t, b, 0x38)
	check(_ended(t), "0x38: the state 0 ends it")
	# 0x3b: the step; the opponent's flag 0x39 marks him down; the key 0xf ends it
	t = _walker()
	b = AiBrain.brain(0)
	_words(t, {AiTacticsMoves.B_WORD: 1, AiThink.B_OPP_NEW: 0, AiThink.B_OPP_DOWN: 0})
	_flag(t, P2, 0x39)
	AiTactics.update(t, b, 0x3b)
	check(not _ended(t) and _word(t, AiThink.B_DIRS) == 1 and _word(t, AiThink.B_OPP_DOWN) == 1, "0x3b: steps")
	_value(t, P2, 0x16, 0x2c)
	AiTactics.update(t, b, 0x3b)
	check(_ended(t), "0x3b: the key 0xf")
	# 0x3c: until the key of +0x1a24
	t = _walker()
	b = AiBrain.brain(0)
	t.m.w16(b + AiTacticsMoves.B_WAIT_KEY, 1)
	AiTactics.update(t, b, 0x3c)
	check(not _ended(t), "0x3c: waits")
	_flag(t, P2, 0x1c)
	_flag(t, P1, 0x14)
	AiTactics.update(t, b, 0x3c)
	check(_ended(t), "0x3c: its key 1")


## 0x30 .. 0x34, 0x3d.
func _moves_requests() -> void:
	var t := _walker()
	var m := t.m
	var b := AiBrain.brain(0)
	AiTactics.start(t, b, 0x30)
	AiTactics.update(t, b, 0x30)
	check(_word(t, AiThink.B_REQUEST) == 0x20000 and _word(t, AiTacticsMoves.B_S) == 0x16, "0x30: the request once")
	_flag(t, P1, 0x4c)
	m.wf(b + AiThink.B_TIME, 40.0)
	AiTactics.update(t, b, 0x30)
	check(_word(t, AiThink.B_REQUEST) == 0 and _word(t, AiTacticsMoves.B_S) == 0x16, "0x30: busy past 30 frames it waits")
	_flag(t, P1, 0x4c, 0)
	AiTactics.update(t, b, 0x30)
	check(_word(t, AiTacticsMoves.B_S) == 0x17, "0x30: free past 30 frames")
	_value(t, P1, 1, 0xb)
	_words(t, {AiTactics.B_GATE: 0})
	AiTactics.update(t, b, 0x30)
	check(not _ended(t), "0x30: in value 1 0xb it waits for the gate")
	_words(t, {AiTactics.B_GATE: 2})
	AiTactics.update(t, b, 0x30)
	check(_ended(t), "0x30: then ends")
	t = _walker()
	b = AiBrain.brain(0)
	AiTactics.start(t, b, 0x33)
	_flag(t, P1, 0x4d)
	AiTactics.update(t, b, 0x33)
	check(not _ended(t), "0x33: waits while busy")
	_flag(t, P1, 0x4d, 0)
	AiTactics.update(t, b, 0x33)
	check(_ended(t), "0x33: then ends")
	# 0x34: without the key 1 the end; with it the state's request, then a frame of the pad cleared
	for c in [[0xf, 0x200000], [0x10, 0x400000]]:
		t = _walker()
		b = AiBrain.brain(0)
		m = t.m
		_words(t, {AiTacticsMoves.B_S: c[0]})
		_flag(t, P2, 0x1c)
		_flag(t, P1, 0x14)
		AiTactics.update(t, b, 0x34)
		check(_word(t, AiThink.B_REQUEST) == c[1] and _word(t, AiTacticsMoves.B_S) == 0x11, "0x34: state %x -> %x" % c)
		m.w32(P1 + AiVm.F_PAD, 5)
		AiTactics.update(t, b, 0x34)
		check(_word(t, AiThink.B_REQUEST) == 0 and _word(t, AiThink.B_SECOND) == 1 and _word(t, AiTacticsMoves.B_S) == 0
				and m.u32(P1 + AiVm.F_PAD) == 0, "0x34: the pad cleared")
		_flag(t, P2, 0x1c, 0)
		AiTactics.update(t, b, 0x34)
		check(_ended(t), "0x34: without the key the end")
	# 0x3d: under flag 0x4e a tap every period; after it the wait again, and the request 0x40 without the flags 0x4c / 0x4d
	t = _walker()
	b = AiBrain.brain(0)
	m = t.m
	AiTactics.start(t, b, 0x3d)
	m.wf(b + AiTactics.B_DEADLINE, 1000.0)
	_flag(t, P1, 0x4e)
	var taps := []
	for i in 4:
		AiTactics.update(t, b, 0x3d)
		taps.append(_word(t, AiThink.B_DIRS))
	check(taps == [0, 1, 0, 1], "0x3d: a tap every 2 frames at level 6 (%s)" % [taps])
	_words(t, {AiTacticsMoves.B_SIDE_WORD: 0, AiTactics.B_DELAY: 1})
	AiTactics.update(t, b, 0x3d)
	check(_word(t, AiThink.B_DIRS) == 2 and _word(t, AiTacticsMoves.B_SIDE_WORD) == 2, "0x3d: another side word taps 2")
	_flag(t, P1, 0x4e, 0)
	m.w8(P1 + AiTacticsMoves.F_FLAG_4E_PREV, 1)
	var twin := ThinkTest._twin(t.vm.rng)
	AiTactics.update(t, b, 0x3d)
	var at := AiThink._add(AiThink._add(m.f32(b + AiThink.B_TIME), 10.0), float(twin.ai_rand(6)))
	check(m.f32(b + AiTactics.B_DEADLINE) == AiThink._add(at, -12.0) and _word(t, AiThink.B_REQUEST) == 0x40
			and _word(t, AiTacticsMoves.B_S) == 4 and not _ended(t), "0x3d: after the flag the wait and the guard")
	_flag(t, P1, 0x4c)
	AiTactics.update(t, b, 0x3d)
	check(_ended(t), "0x3d: flag 0x4c ends it")


## A machine for the tactics 0x3e .. 0x43: `_walker` with command 2 weighted for the masks of the commands 0xc, 0x10, 0x11 and
## 0x1b, and the opponent's channel at a rate of 1.
func _attacker() -> AiThink:
	var t := _walker()
	_weigh(t, 0, 2, 5, 1 << 11 | 1 << 15 | 1 << 16 | 1 << 26)
	t.m.alloc(RECORD, 0x100)
	t.m.wf(P2 + AiTacticsAttacks.F_CH1_RATE, 1.0)
	return t


## The opponent's attack: its record ending at frame `end`, the clock at `clock`.
static func _attack(t: AiThink, end: int, clock: float) -> void:
	t.m.w32(P2 + AiTacticsAttacks.F_ATTACK, RECORD)
	t.m.w16(RECORD + AiTacticsAttacks.REC_ACTIVE, end)
	t.m.w16(P2 + AiThink.F_CH1_MOTION, 0x20)
	t.m.wf(P2 + AiThink.F_CH1_CLOCK, clock)


func _sensor(t: AiThink, f: int, idx: int, on := 1) -> void:
	_answers(t)["%x:%x" % [f, idx]] = on


static func _half(t: AiThink, at: int) -> int:
	return t.m.u16(AiBrain.brain(0) + at)


## The wait cos(draw) x span + base of the next draw of `twin`.
static func _cos_wait(twin: GameRng, span: int, base: float) -> float:
	return AiThink._add(AiThink._mul(VuTrig.cos_t(twin.ai_float()), AiThink._bits(span)), base)


## The starts of 0x3e .. 0x43.
func _attacks_starts() -> void:
	var t := _attacker()
	var m := t.m
	var b := AiBrain.brain(0)
	_value(t, P2, 0x16, 0x24)
	_flag(t, P1, 0xe)
	_flag(t, P1, 4)
	var twin := ThinkTest._twin(t.vm.rng)
	AiTactics.start(t, b, 0x3e)
	var w := _cos_wait(twin, 0x413fffff, 40.0)
	check(m.f32(b + AiTactics.B_DEADLINE) == AiThink._add(w, w), "0x3e: twice cos(draw) x 12 + 40")
	check(_half(t, AiTacticsAttacks.B_LEFT) == (twin.ai_rand(3) + 4 - 9) & 0xffff, "0x3e: the count less 3 and 6, a u16")
	check(_half(t, AiTacticsAttacks.B_MODE) == 1, "0x3e: from level 4 the answer without a draw")
	check(_half(t, AiTacticsAttacks.B_BRANCH) == (10 if twin.ai_float() < 0.5 else 0), "0x3e: the late command below 0.5")
	check(t.vm.rng.ai_float() == twin.ai_float(), "0x3e: no further draw")
	_value(t, P2, 0x2a, 0x1b)
	AiTactics.start(t, b, 0x3e)
	check(_half(t, AiTacticsAttacks.B_BRANCH) == 0, "0x3e: none against value 0x2a 0x1b")
	# 0x3f: state 0x18 against a record with the bits 0x41 and sensor 0x10
	for c in [[0x41, 1, 0x18], [0x40, 1, 0], [0x41, 0, 0]]:
		t = _attacker()
		m = t.m
		_attack(t, 40, 0.0)
		m.w16(RECORD + 0x32, c[0])
		_sensor(t, P2, 0x10, c[1])
		twin = ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x3f)
		check(m.f32(b + AiTactics.B_DEADLINE) == _cos_wait(twin, 0x410fffff, 30.0), "0x3f: cos(draw) x 9 + 30")
		check(_word(t, AiTacticsMoves.B_S) == c[2] and _word(t, AiThink.B_REQUEST) == 0x80, "0x3f: the state of %s" % [c])
		check(_half(t, AiTacticsAttacks.B_LEFT) == twin.ai_rand(3) + 4, "0x3f: its count")
	# 0x40: at level 0 below 0.1 the side 8, else none and 30 frames less; against value 3 8 always 120; level 6 walks
	for seed in SEEDS:
		t = _attacker()
		m = t.m
		m.w32(b + AiBrain.B_LEVEL, 0)
		t.vm.rng.seed_all(SEED + seed * SEED_STEP)
		_words(t, {AiTacticsMoves.B_WORD: 7})
		twin = ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x40)
		w = _cos_wait(twin, 0x4157ffff, 45.0)
		var walks := twin.ai_float() < AiThink._bits(0x3dcccccc)
		check(_word(t, AiTacticsMoves.B_WORD) == (8 if walks else 0)
				and m.f32(b + AiTactics.B_DEADLINE) == (w if walks else AiThink._add(w, -30.0)), "0x40: level 0, seed %d" % seed)
	t = _attacker()
	m = t.m
	_value(t, P2, 3, 8)
	_words(t, {AiTacticsMoves.B_WORD: 7})
	AiTactics.start(t, b, 0x40)
	check(m.f32(b + AiTactics.B_DEADLINE) == 120.0 and _word(t, AiTacticsMoves.B_WORD) == 7
			and _word(t, AiTacticsMoves.B_S) == 0xb, "0x40: level 6 walks, 120 frames against value 3 8")
	# 0x41 / 0x42 at level 0: the period T2 = rand(15) + 15, the count 2 x T2 x draw + 11, the branch below 0.1
	for a in [0x41, 0x42]:
		for seed in SEEDS:
			t = _attacker()
			m = t.m
			m.w32(b + AiBrain.B_LEVEL, 0)
			t.vm.rng.seed_all(SEED + seed * SEED_STEP)
			twin = ThinkTest._twin(t.vm.rng)
			AiTactics.start(t, b, a)
			check(m.f32(b + AiTactics.B_DEADLINE) == _cos_wait(twin, 0x428fffff, 360.0), "0x%x: cos(draw) x 72 + 360" % a)
			if a == 0x41:
				twin.ai_float()                          # side_open below level 4
			var every := twin.ai_rand(0xf) + 0xf
			var x := AiThink._mul(float(every), twin.ai_float())
			check(_half(t, AiTacticsAttacks.B_EVERY) == every
					and _half(t, AiTacticsAttacks.B_LEFT) == AiThink._cvt_w(AiThink._add(x, x)) + 0xb, "0x%x: the period" % a)
			twin.ai_rand(100)
			var mode := 0
			var branch := 0
			if twin.ai_float() < AiThink._bits(0x3dcccccc):
				mode = 3
				branch = 6 if twin.ai_rand(3) == 2 else 3
			check(_half(t, AiTacticsAttacks.B_MODE) == mode and _half(t, AiTacticsAttacks.B_BRANCH) == branch,
					"0x%x: level 0's branch, seed %d" % [a, seed])
	# from level 6 the period is 1 without a draw; the pad bit 0x40 holds the state 4 into 0x41
	t = _attacker()
	m = t.m
	AiTactics.start(t, b, 0x42)
	check(_half(t, AiTacticsAttacks.B_EVERY) == 1 and _half(t, AiTacticsAttacks.B_LEFT) == 1
			and _half(t, AiTacticsAttacks.B_MODE) == 3, "0x42: level 6")
	_words(t, {AiTacticsMoves.B_S: 4, AiThink.B_REQUEST: 0})
	AiTactics.start(t, b, 0x42)
	check(_word(t, AiThink.B_REQUEST) == 0x40, "0x42: after the state 4 the request 0x40")
	# 0x41 under flag 0xe within 10 frames of the own +0x3a48, early in the attack: it ends at once
	for c in [[2.0, 15.0, 2], [6.0, 15.0, 0], [2.0, 1.0, 0]]:
		t = _attacker()
		m = t.m
		m.w32(b + AiBrain.B_LEVEL, 0)
		_flag(t, P1, 0xe)
		_attack(t, 20, c[0])
		m.wf(P1 + AiTacticsAttacks.F_STUN_E, c[1])
		AiTactics.start(t, b, 0x41)
		check(m.s32(b + AiThink.B_STATE) == c[2], "0x41: at once for %s" % [c])
		check(_word(t, AiThink.B_REQUEST) == 0x40 and _word(t, AiTacticsMoves.B_S) in [4, 0x2000, 0xb],
				"0x41: flag 0xe holds")
	# 0x43: from level 3 a branch of [5, 3, 2, 1, 0]; none at level 0
	for seed in SEEDS:
		t = _attacker()
		t.vm.rng.seed_all(SEED + seed * SEED_STEP)
		twin = ThinkTest._twin(t.vm.rng)
		AiTactics.start(t, b, 0x43)
		check(t.m.f32(b + AiTactics.B_DEADLINE) == _cos_wait(twin, 0x410fffff, 30.0), "0x43: cos(draw) x 9 + 30")
		check(_half(t, AiTacticsAttacks.B_MODE) == 2
				and _half(t, AiTacticsAttacks.B_BRANCH) == [5, 3, 2, 1, 0][twin.ai_rand(5)], "0x43: seed %d" % seed)
	t = _attacker()
	t.m.w32(b + AiBrain.B_LEVEL, 0)
	AiTactics.start(t, b, 0x43)
	check(_half(t, AiTacticsAttacks.B_MODE) == 0 and _half(t, AiTacticsAttacks.B_BRANCH) == 0, "0x43: none at level 0")


## The gate the start cleared, open again.
static func _open(t: AiThink) -> void:
	_words(t, {AiTactics.B_GATE: 2})


## 0x3e .. 0x40: the wait for the count, the commands 0xc / 0x1b and the ends.
func _attacks_waits() -> void:
	var t := _attacker()
	var m := t.m
	var b := AiBrain.brain(0)
	AiTactics.start(t, b, 0x3e)
	_open(t)
	AiTactics.update(t, b, 0x3e)
	check(_ended(t), "0x3e: without sensor 0x1f it ends")
	# level 0: the count, then the held side from the second step; on the key 0x2f the command 0x1b
	t = _attacker()
	m = t.m
	m.w32(b + AiBrain.B_LEVEL, 0)
	_sensor(t, P2, 0x1f)
	AiTactics.start(t, b, 0x3e)
	_open(t)
	m.w16(b + AiTacticsAttacks.B_LEFT, 2)
	_words(t, {AiTacticsMoves.B_WORD: 2, AiThink.B_DIRS: 7})
	AiTactics.update(t, b, 0x3e)
	check(_word(t, AiThink.B_DIRS) == 7, "0x3e: it waits out the count")
	AiTactics.update(t, b, 0x3e)
	check(_word(t, AiThink.B_DIRS) == 0, "0x3e: the first step stands")
	AiTactics.update(t, b, 0x3e)
	check(_word(t, AiThink.B_DIRS) == 2 and _word(t, AiThink.B_END_A) == 0, "0x3e: then the held side")
	m.w32(b + AiBrain.B_LEVEL, 6)
	_key_2f(t)
	_timer_on(t)
	check(AiTactics.update(t, b, 0x3e) == 1 and _word(t, AiThink.B_END_A) == 1
			and _half(t, AiThink.B_TACTIC_ID) == 0x1b, "0x3e: the key 0x2f picks 0x1b")
	# level 6, the opponent off the line: the command 0xc with at least 14 frames as its argument
	t = _attacker()
	m = t.m
	_sensor(t, P2, 0x1f)
	AiTactics.start(t, b, 0x3e)
	_open(t)
	m.w16(b + AiTacticsAttacks.B_MODE, 0)
	m.w16(b + AiTacticsAttacks.B_LEFT, 0)
	_attack(t, 8, 0.0)
	m.wf(P2 + AiTactics.F_STUN, 0.0)
	m.wf(P2 + AiThink.F_BEARING, 0.2)
	check(AiTactics.update(t, b, 0x3e) == 1 and _half(t, AiThink.B_TACTIC_ID) == 0xc
			and _half(t, AiThink.B_TACTIC_ARG) == 14, "0x3e: the bearing starts 0xc")
	# the answer far from the attack's end: back (the side step 4) in the state 0xb
	t = _attacker()
	m = t.m
	_sensor(t, P2, 0x1f)
	_value(t, P2, 0x16, 0x24)
	AiTactics.start(t, b, 0x3e)
	_open(t)
	m.w16(b + AiTacticsAttacks.B_LEFT, 0)
	_attack(t, 100, 0.0)
	_words(t, {AiThink.B_REQUEST: 9, AiThink.B_SECOND: 9})
	AiTactics.update(t, b, 0x3e)
	check(_word(t, AiThink.B_DIRS) == 4 and _word(t, AiTacticsMoves.B_S) == 0xb and _word(t, AiThink.B_REQUEST) == 0
			and _word(t, AiThink.B_SECOND) == 0, "0x3e: the far answer")
	# 0x3f: the state 0x18 walks until 20 frames before the attack's end, then guards in the state 1; flag 0x23 ends it
	t = _attacker()
	m = t.m
	_sensor(t, P2, 0x1f)
	AiTactics.start(t, b, 0x3f)
	m.w16(b + AiTacticsAttacks.B_LEFT, 0)
	_attack(t, 40, 10.0)
	_words(t, {AiTacticsMoves.B_S: 0x18, AiTacticsMoves.B_WORD: 2})
	AiTactics.update(t, b, 0x3f)
	check(_word(t, AiThink.B_REQUEST) == 0 and _word(t, AiThink.B_DIRS) == 2, "0x3f: 30 frames left it walks")
	m.wf(P2 + AiThink.F_CH1_CLOCK, 21.0)
	AiTactics.update(t, b, 0x3f)
	check(_word(t, AiThink.B_REQUEST) == 0x80 and _word(t, AiTacticsMoves.B_S) == 1, "0x3f: 19 left it guards")
	_flag(t, P2, 0x23)
	AiTactics.update(t, b, 0x3f)
	check(_ended(t), "0x3f: flag 0x23 ends it")
	# 0x40: lasts with Sophitia's motion 0x172 only; the state 0xa picks 0xc; band 3 drops the held side
	t = _attacker()
	AiTactics.start(t, b, 0x40)
	_open(t)
	AiTactics.update(t, b, 0x40)
	check(_ended(t), "0x40: without the key 3 it ends")
	t = _attacker()
	m = t.m
	m.w16(P2 + AiThink.F_CHAR, 1)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x172)
	AiTactics.start(t, b, 0x40)
	_open(t)
	m.w16(b + AiTacticsAttacks.B_LEFT, 0)
	_words(t, {AiTacticsMoves.B_S: 0xb, AiTacticsMoves.B_WORD: 8})
	AiTactics.update(t, b, 0x40)
	check(_word(t, AiThink.B_DIRS) == 8 and not _ended(t), "0x40: the state 0xb walks")
	m.wf(P1 + AiThink.F_DIST, 30.0)
	AiTactics.update(t, b, 0x40)
	check(_word(t, AiThink.B_DIRS) == 0 and _word(t, AiTacticsMoves.B_WORD) == 0, "0x40: band 3 stands")
	m.wf(P1 + AiThink.F_DIST, 2.0)
	_words(t, {AiTacticsMoves.B_S: 0xa})
	AiTactics.update(t, b, 0x40)
	check(_word(t, AiThink.B_END_A) == 1 and _half(t, AiThink.B_TACTIC_ID) == 0xc, "0x40: the state 0xa picks 0xc")


## 0x41 / 0x42: the count's branches, their requests and their end.
func _attacks_branches() -> void:
	var b := AiBrain.brain(0)
	# the branch 4 from the state 4: a draw for the state 1 (below chance^3), and a second one when it fails
	var twice := 0
	for seed in SEEDS:
		for a in [0x41, 0x42]:
			var t := _attacker()
			t.m.w32(b + AiBrain.B_LEVEL, 0)
			_sensor(t, P2, 0x20)
			_attack(t, 100, 0.0)
			t.vm.rng.seed_all(SEED + seed * SEED_STEP)
			_words(t, {AiTacticsMoves.B_S: 4})
			t.m.w16(b + AiTacticsAttacks.B_MODE, 3)
			t.m.w16(b + AiTacticsAttacks.B_BRANCH, 4)
			t.m.w16(b + AiTacticsAttacks.B_LEFT, 1)
			t.m.w16(b + AiTacticsAttacks.B_EVERY, 9)
			var twin := ThinkTest._twin(t.vm.rng)
			var turned := twin.ai_float() < 0.125
			if not turned:
				twin.ai_float()
				twice += 1
			AiTactics.update(t, b, a)
			check(_word(t, AiTacticsMoves.B_S) == (1 if turned else 4)
					and _word(t, AiThink.B_REQUEST) == (0x80 if turned else 0x40), "0x%x: branch 4, seed %d" % [a, seed])
			check(t.vm.rng.ai_float() == twin.ai_float(), "0x%x: branch 4's draws, seed %d" % [a, seed])
			check(_half(t, AiTacticsAttacks.B_LEFT) == 9, "0x%x: the count reloads" % a)
	check(twice > 4, "branch 4: the two draws tried (%d)" % twice)
	# the walking branches in the state 0xb: the held side, 6 the side 8, 0x41's 0xa with 4; flag 2 guards (0x41) or stands
	for c in [[0x42, 1, 2, 0, 2, 0], [0x42, 6, 8, 0, 2, 0], [0x42, 1, 0, 1, 2, 0], [0x41, 2, 2, 0, 2, 0],
			[0x41, 0xa, 6, 0, 2, 0], [0x41, 6, 8, 0, 2, 0], [0x41, 8, 2, 1, 2, 0x40]]:
		var t := _attacker()
		_sensor(t, P2, 0x20)
		_attack(t, 100, 0.0)
		_words(t, {AiTacticsMoves.B_S: 0xb, AiTacticsMoves.B_WORD: c[4], AiThink.B_REQUEST: 9})
		_flag(t, P1, 2, c[3])
		t.m.w16(b + AiTacticsAttacks.B_MODE, 3)
		t.m.w16(b + AiTacticsAttacks.B_BRANCH, c[1])
		t.m.w16(b + AiTacticsAttacks.B_LEFT, 5)
		AiTactics.update(t, b, c[0])
		check(_word(t, AiThink.B_DIRS) == c[2] and _word(t, AiThink.B_REQUEST) == c[5], "walk %s" % [c])
	# the branch 0 in the state 0xa picks 0xc; 0x41 keeps the request 0x40 with it
	for c in [[0x41, 0x40], [0x42, 9]]:
		var t := _attacker()
		_sensor(t, P2, 0x20)
		_words(t, {AiTacticsMoves.B_S: 0xa, AiThink.B_REQUEST: 9})
		t.m.w16(b + AiTacticsAttacks.B_MODE, 3)
		t.m.w16(b + AiTacticsAttacks.B_LEFT, 5)
		AiTactics.update(t, b, c[0])
		check(_word(t, AiThink.B_END_A) == 1 and _word(t, AiThink.B_REQUEST) == c[1]
				and _half(t, AiThink.B_TACTIC_ID) == 0xc, "0x%x: the state 0xa" % c[0])
	# the branch 7: within the attack's last 4 frames the answer by the sensors, the last that holds
	for a in [0x41, 0x42]:
		for c in [[3.0, 0x4000], [30.0, 9]]:
			var t := _attacker()
			_sensor(t, P2, 0x20)
			_sensor(t, P2, 0x15)
			_sensor(t, P2, 0x16)
			_attack(t, int(c[0]), 0.0)
			_words(t, {AiTacticsMoves.B_S: 0x2000, AiThink.B_REQUEST: 9})
			t.m.w16(b + AiTacticsAttacks.B_MODE, 3)
			t.m.w16(b + AiTacticsAttacks.B_BRANCH, 7)
			t.m.w16(b + AiTacticsAttacks.B_LEFT, 5)
			AiTactics.update(t, b, a)
			check(_word(t, AiThink.B_REQUEST) == c[1], "0x%x: branch 7 at %.0f frames" % [a, c[0]])
	# the end: gathered without sensor 0x20 (0x41: only on a gone attack), taken once `+0x1550` is set
	for c in [[0x42, 100, 1], [0x41, 100, 0], [0x41, 0, 1]]:
		var t := _attacker()
		_attack(t, c[1], 0.0)
		AiTactics.update(t, b, c[0])
		check(_half(t, AiTacticsAttacks.B_ENDING) == c[2], "0x%x: ending at %d frames" % [c[0], c[1]])
	for a in [0x41, 0x42]:
		var t := _attacker()
		t.m.w16(b + AiTacticsAttacks.B_ENDING, 1)
		t.m.w16(b + AiTacticsAttacks.B_LEFT, 5)
		_sensor(t, P2, 0x20)
		AiTactics.update(t, b, a)
		check(not _ended(t), "0x%x: it stays until the count's end" % a)
		_words(t, {AiTacticsMoves.B_PHASE: 1})
		AiTactics.update(t, b, a)
		check(_ended(t), "0x%x: then ends" % a)
		t = _attacker()
		t.m.w16(b + AiTacticsAttacks.B_ENDING, 1)
		t.m.w16(b + AiTacticsAttacks.B_LEFT, 5)
		_words(t, {AiTacticsMoves.B_PHASE: 1})
		_sensor(t, P2, 0x20)
		_flag(t, P2, 0x23)
		AiTactics.update(t, b, a)
		check(not _ended(t) and _word(t, AiThink.B_OPP_DOWN) == 1 and _half(t, AiThink.B_TACTIC_ID) == 0x11,
				"0x%x: on flag 0x23 the command 0x11 instead" % a)


## 0x43's branches and its end.
func _attacks_43() -> void:
	var b := AiBrain.brain(0)
	var t := _attacker()
	AiTactics.update(t, b, 0x43)
	check(_ended(t), "0x43: only against value 0x16 8")
	# [branch, frames left, bearing, time -> branch, state, request, directions]
	for c in [[0, 30, 0.0, 10.0, 0, 0xb, 0, 2], [0, 10, 0.0, 10.0, 5, 9, 0, 0], [1, 10, 0.0, 10.0, 7, 9, 0, 0],
			[2, 30, 0.2, 10.0, 3, 9, 0, 0], [4, 30, 0.0, 10.0, 4, 0xb, 0, 4], [4, 10, 0.0, 10.0, 8, 4, 0, 0],
			[5, 30, 0.0, 10.0, 5, 0xb, 0, 8], [5, 10, 0.0, 10.0, 9, 1, 0, 0], [7, 10, 0.0, 10.0, 7, 4, 0x10, 0],
			[7, 5, 0.0, 10.0, 9, 9, 0, 0], [7, 30, 0.0, 10.0, 7, 0, 0, 0], [8, 10, 0.2, 10.0, 9, 1, 0x80, 0],
			[8, 10, 0.0, 10.0, 8, 4, 0x40, 0], [9, 10, 0.0, 10.0, 8, 4, 0x40, 0], [9, 10, 0.8, 10.0, 9, 1, 0x80, 0],
			[8, 10, 0.2, 2.0, 8, 9, 0, 0]]:
		t = _attacker()
		var m := t.m
		_value(t, P2, 0x16, 8)
		_attack(t, c[1], 0.0)
		m.wf(P1 + AiThink.F_DIST, 1.0)
		m.wf(P2 + AiThink.F_DIST, 1.0)
		m.wf(P2 + AiThink.F_BEARING, c[2])
		m.wf(b + AiThink.B_TIME, float(c[3]) - 1.0)
		_words(t, {AiTacticsMoves.B_S: 9, AiTacticsMoves.B_WORD: 2, AiThink.B_REQUEST: 9, AiThink.B_DIRS: 9})
		m.w16(b + AiTacticsAttacks.B_MODE, 2)
		m.w16(b + AiTacticsAttacks.B_BRANCH, c[0])
		AiTactics.update(t, b, 0x43)
		check(_half(t, AiTacticsAttacks.B_BRANCH) == c[4] and _word(t, AiTacticsMoves.B_S) == c[5]
				and _word(t, AiThink.B_REQUEST) == c[6] and _word(t, AiThink.B_DIRS) == c[7], "0x43: branch %s" % [c])
	# branch 3 with more than 16 frames starts 0xc with them as its argument; the opponent's flag 0x39 the command 0x11
	t = _attacker()
	_value(t, P2, 0x16, 8)
	_attack(t, 20, 0.0)
	t.m.w16(b + AiTacticsAttacks.B_MODE, 2)
	t.m.w16(b + AiTacticsAttacks.B_BRANCH, 3)
	AiTactics.update(t, b, 0x43)
	check(_word(t, AiTacticsMoves.B_S) == 0xa and _word(t, AiThink.B_END_A) == 1 and _half(t, AiThink.B_TACTIC_ARG) == 20,
			"0x43: branch 3")
	t = _attacker()
	_value(t, P2, 0x16, 8)
	_flag(t, P2, 0x39)
	AiTactics.update(t, b, 0x43)
	check(_word(t, AiThink.B_OPP_DOWN) == 1 and _half(t, AiThink.B_TACTIC_ID) == 0x11, "0x43: flag 0x39")


## Every action 1 .. 0x45 starts and updates through ported code (stage 6.6: no tactic left in `Ai.unknown`).
func _all_ported() -> void:
	for a in range(1, AiThink.ACTION_LAST + 1):
		var t := _walker()
		var b := AiBrain.brain(0)
		t.start(b, a, 0)
		check(_half(t, AiThink.B_ACTION) == a, "action 0x%x starts" % a)
		for i in 3:
			t.update(b)
		var gaps := (t.cmd as AiVm).ai.unknown.keys().filter(func(k: String) -> bool: return k.begins_with("tactic "))
		check(gaps.is_empty(), "action 0x%x is ported (%s)" % [a, gaps])
