extends SceneTree
## Tests of remake/engine/ai_think.gd (the computer players' think part: FUN_00231650's step, sc3_ai_think, the tactic start
## FUN_00243a90 and their helpers; docs/07-fighter-state-and-move-system.md 1.8) on hand-made brains, from the B03 code: the pad
## words of the requests, the mood timers, the idle count, the event table's scan and the weighted choice with its fallbacks, the
## special keys, the guard counters, the start's overrides and table, the attack range and the situation words; the situation
## keys of engine/ai_events.gd (sc3_ai_event_query's recognisers, the distance band, the frames left, the fight tick's timers and
## move memory; docs/07 1.9) on the same brains; the stage's area polygon (engine/ai_area.gd: its build, edges, sides and
## distances, think's area words).  The tactics are a later stage: the tests stand them in (`Stub`, which also stands in think's
## keys and the area words), and the sensors too (`QueryVm`).
##
##   godot --headless --path remake --script res://tests/test_ai_think.gd

const CMD_AT := 0x1e00000
const RECORDS := 0x1f00000                # the attack records the tests build
const P1 := MotionVM.P1
const P2 := MotionVM.P2
const SEED := 0x5a7
const TACTICS := 0xf                     # section 5's tactics (sc3_ai_set_tactic takes 1 .. 0xf)
const KH11 := 0x1f10000                   # a KH11 table for P2's pending motion (its record 3)
const PENDING := 3

var failures := 0


## The sensors as the test sets them ("fighter:index" -> answer); the command step counted.
class QueryVm extends AiVm:
	var answers := {}
	var steps := 0

	func query(_b: int, f: int, idx: int) -> int:
		return int(answers.get("%x:%x" % [f, idx], 0))

	func step(_b: int) -> int:
		steps += 1
		return 0


## Think with the later stages' hooks stood in: the keys' answers, the tactics' starts recorded, the update counted (it writes
## `request` into +0x15f0 and returns `update_ret`; with `update_end` it ends the action as the port's stand-in does).
class Stub extends AiThink:
	var answers := {}
	var asked := PackedInt32Array()
	var started := PackedInt32Array()
	var updates := 0
	var update_ret := 0
	var update_end := false
	var request := 0

	func event(_b: int, key: int) -> int:
		asked.append(key)
		return int(answers.get(key, 0))

	func area(_b: int) -> void:
		pass

	func tactic_start(_b: int, action: int) -> void:
		started.append(action)

	func tactic_update(b: int, _action: int) -> int:
		updates += 1
		m.w32(b + B_REQUEST, request)
		if update_end:
			end_action(b)
		return update_ret


func _init() -> void:
	_pad()
	_gate_and_idle()
	_mood()
	_choice()
	_fallbacks()
	_special_keys()
	_guard()
	_start()
	_start_table()
	_in_range()
	_helpers()
	_situation()
	_keys_plain()
	_keys_attack()
	_keys_area()
	_band_and_frames()
	_keys_exchange()
	_keys_gap()
	_keys_timers()
	_event_tick()
	_area_build()
	_area_distance()
	_area_think()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The event table of section 2: `entries` = [[key, [[action, weight], ...]], ...], `pairs` pairs a key.
static func _events(entries: Array, pairs: int) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(AiThink.KEY_FIRST + entries.size() * AiThink.ENTRY)
	t.encode_u16(8, entries.size())
	t.encode_u16(10, pairs)
	for i in entries.size():
		var at := AiThink.KEY_FIRST + i * AiThink.ENTRY
		t.encode_s16(at, int(entries[i][0]))
		var ps: Array = entries[i][1]
		for k in ps.size():
			t[at + 2 + 2 * k] = int(ps[k][0])
			t[at + 3 + 2 * k] = int(ps[k][1])
	return t


## A command file (one END command) whose section 2 is `events`; section 5 holds it as every tactic 1 .. 0xf (the moods' tactics
## switch the table to them).
static func _file(events: PackedByteArray) -> PackedByteArray:
	var s0 := PackedByteArray()
	s0.resize(4)
	var s1 := PackedByteArray()
	s1.resize(8 + 0x30)
	s1.encode_u32(0, 1)
	var empty := PackedByteArray()
	empty.resize(16)
	var s5 := PackedByteArray()
	var head := 4 + 4 * (TACTICS + 1)
	s5.resize(head)
	s5.encode_u32(0, TACTICS)
	for i in TACTICS:
		s5.encode_u32(4 + 4 * i, head)
	s5.encode_u32(4 + 4 * TACTICS, head + events.size())
	s5.append_array(events)
	var sections := [s0, s1, events, empty, empty, s5, empty]
	var file := PackedByteArray()
	file.resize(0x30)
	file.encode_u32(0, 7)
	var off := 0x30
	for i in sections.size():
		file.encode_u32(4 + 4 * i, off)
		file.append_array(sections[i])
		off += (sections[i] as PackedByteArray).size()
	file.encode_u32(4 + 4 * 7, off)
	return file


## A bout's memory with P1 an AI fighter whose command file has `entries` (2 pairs a key) and P2 its opponent, in the fight phase
## of a versus bout (no mood), the generators seeded, both channels without a motion.
func _machine(entries: Array = [], pairs := 2) -> Stub:
	var m := EeMem.new()
	m.alloc(P1, MotionVM.FIGHTER_SIZE)
	m.alloc(P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.wf(MotionVM.g(MotionVM.G_TICK), 1.0)
	m.w8(MotionVM.g(BattleRules.G_RATE), 60)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.alloc(MotionVM.g(MotionVM.G_REGS), 0x400)
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	m.alloc(RECORDS, 0x100)
	var ai := AiBrain.new(MotionVM.new(m))
	ai.map_globals()
	ai.set_fighters(P1, P2)
	for k in 2:
		var f: int = [P1, P2][k]
		m.w8(f + AiThink.F_SIDE, k)
		m.w32(f + AiThink.F_OPP, [P2, P1][k])
		m.w16(f + AiThink.F_RESOURCE, 1)
		m.w32(f + AiBrain.F_TYPE, 2)
		m.w16(f + AiThink.F_CH1_MOTION, 0xffff)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 3)
	m.w32(MotionVM.g(MotionVM.G_PHASE), AiThink.FIGHT)
	var t := Stub.new(QueryVm.new(ai))
	t.map_globals()
	ai.load(P1, CMD_AT, _file(_events(entries, pairs)))
	t.vm.rng.seed_all(SEED)
	return t


## An independent copy of a generator set (the expected draws).
static func _twin(r: GameRng) -> GameRng:
	var c := GameRng.new()
	c.libc = r.libc
	c.mt = r.mt.duplicate()
	c.mti = r.mti
	c.pm = r.pm
	c.tt = r.tt.duplicate()
	c.tti = r.tti
	c.taus = r.taus.duplicate()
	c.mrg = r.mrg.duplicate()
	c.ai_turn = r.ai_turn
	c.ai_float_turn = r.ai_float_turn
	return c


## FUN_00230090 and the step's presses: the move requests set the word and drop the directions and the second word's switch, the
## directions add, the plain requests set it, two only when alone, 0x10 / 0x800000 last; the second word from 0x100 .. 0x800.
func _pad() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	var cases := [[0x2000, 2, 0x440], [0, 2 | 4, 0x1400], [0x40, 1, 0x40], [0x200000, 0, 0x200], [0x200040, 0, 0x40],
			[0x800040, 8, 0x2440], [0x10, 0, 0x2040], [0x10000, 1, 0x1840], [0x400000, 2, 0x100]]
	for c in cases:
		t.m.w32(b + AiThink.B_REQUEST, c[0])
		t.m.w32(b + AiThink.B_DIRS, c[1])
		check(t.pad(b)[0] == c[2], "pad: requests %x dirs %x -> %x, not %x" % [c[0], c[1], c[2], t.pad(b)[0]])
	t.m.w32(b + AiThink.B_SECOND, 1)
	t.m.w32(b + AiThink.B_REQUEST, 0x900)
	check(t.pad(b)[1] == 9, "pad: the second word of 0x900 while +0x1654 is set is 9")
	t.m.w32(b + AiThink.B_REQUEST, 0x4900)
	var w := t.pad(b)
	check(w[0] == 0x1440 and w[1] == 0 and t.m.u32(b + AiThink.B_SECOND) == 0, "pad: a move request clears +0x1654 first")
	# the step: think returns the update's 0, the pad of its request, the presses against the last word
	t = _machine()
	t.m.w32(b + AiThink.B_ACTION, 7)
	t.m.w32(b + AiThink.B_STATE, 0)
	t.request = 0x80
	t.m.w32(P1 + AiThink.F_PAD, 0x40)
	t.step(P1)
	check(t.m.u32(P1 + AiThink.F_PAD) == 0x1040 and t.m.u32(P1 + AiThink.F_PRESS) == 0x1000,
		"step: the pad 0x1040 and its press 0x1000 after 0x40")
	t.update_ret = 1
	t.m.w32(P1 + AiThink.F_PAD, 0x40)
	t.step(P1)
	check(t.m.u32(P1 + AiThink.F_PAD) == 0x40, "step: think returning 1 leaves the pad")
	t.m.w32(P1 + AiThink.F_READY, 0)
	var n := t.updates
	t.step(P1)
	check(t.updates == n, "step: no think without the ready flag")


## Outside the fight phase think only clears the requests; the idle count ends the action past 0xf0; the frame's clear.
func _gate_and_idle() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	t.m.w32(MotionVM.g(MotionVM.G_PHASE), 1)
	t.m.w32(b + AiThink.B_DIRS, 3)
	t.m.w32(b + AiThink.B_REQUEST, 0x40)
	t.m.w32(b + AiThink.B_IDLE, 7)
	check(t.think(b) == 0 and t.m.u32(b + AiThink.B_DIRS) == 0 and t.m.u32(b + AiThink.B_REQUEST) == 0
		and t.m.u32(b + AiThink.B_IDLE) == 7 and t.asked.is_empty(), "think: outside the fight it only clears the requests")
	t.m.w32(MotionVM.g(MotionVM.G_PHASE), AiThink.FIGHT)
	t.m.w32(b + AiThink.B_ACTION, 7)
	t.m.w32(b + AiThink.B_STATE, 0)
	t.m.w32(b + AiThink.B_IDLE, 0xef)
	t.think(b)
	check(t.m.u32(b + AiThink.B_IDLE) == 0xf0 and t.updates == 1, "think: the idle count runs, the update with it")
	t.think(b)
	check(t.m.u32(b + AiThink.B_IDLE) == 0 and t.m.s32(b + AiThink.B_STATE) == 2, "think: past 0xf0 it ends the action")
	for o in AiThink.CLEARED:
		t.m.w32(b + o, 5)
	t.m.w16(b + AiThink.B_KEY16, 5)
	t.clear(b)
	var all := t.m.u16(b + AiThink.B_KEY16) == 0
	for o in AiThink.CLEARED:
		all = all and t.m.u32(b + o) == 0
	check(all, "clear: FUN_0022d868's words")


## The mood timers in the Standard mode: the mean and deviation of the life difference, the moods by the ratios and the clock,
## their frames and tactics drawn, two moods in one frame, the renewal, the rounds won and the other modes.
func _mood() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	var m := t.m
	m.w16(MotionVM.g(HitReact.G_MODE_ID), AiThink.MODE_STANDARD)
	for f in [P1, P2]:
		m.wf(f + AiThink.F_LIFE_SCALE, 1.0)
	m.wf(P1 + AiThink.F_LIFE, 240.0)
	m.wf(P2 + AiThink.F_LIFE, 48.0)
	m.wf(b + AiThink.B_MOOD_LOW, 0.42)
	m.wf(b + AiThink.B_MOOD_HIGH, 0.65)
	m.w32(b + AiThink.B_MOOD_SOON, 12)
	m.w32(b + AiThink.B_MOOD_LATE, 18)
	m.w32(b + AiThink.B_MOOD_LIMIT, 300)
	m.w32(MotionVM.g(AiThink.G_SECONDS), 30)
	var want := _twin(t.vm.rng)
	t.mood(b)
	var limit := want.ai_rand(300) + 300
	var tactic: int = [3, 1, 9][want.ai_rand(3)]
	var avg := m.f32(b + AiThink.B_LIFE_AVG)
	# regression: the quotient 1 / 300 chopped as the products are made the mean 1 .. 2 ulp low on most frames of
	# ai_standard1.json; div.s rounds to the nearest
	var inv := EeMem.f(1.0 / 300.0)
	check(inv != StageAnim.chop(1.0 / 300.0) and avg == StageAnim.chop(192.0 * inv)
		and m.f32(b + AiThink.B_LIFE_DEV) == StageAnim.fpu_add(192.0, -avg),
		"mood: the life difference's mean over 300 frames, the quotient to the nearest (%f)" % avg)
	check(m.s32(b + AiThink.B_MOOD) == 2 and m.s32(b + AiThink.B_MOOD_LIMIT) == limit
		and m.s32(b + AiBrain.B_TACTIC) == tactic and m.s32(b + AiThink.B_MOOD_COUNT) == 0,
		"mood: ahead early -> mood 2, frames %d, tactic %d (have %d, %d, %d)" % [limit, tactic, m.s32(b + AiThink.B_MOOD),
		m.s32(b + AiThink.B_MOOD_LIMIT), m.s32(b + AiBrain.B_TACTIC)])
	var turn := t.vm.rng.ai_turn
	t.mood(b)
	check(m.s32(b + AiThink.B_MOOD) == 2 and m.s32(b + AiThink.B_MOOD_COUNT) == 1 and t.vm.rng.ai_turn == turn,
		"mood: the same mood draws nothing and counts")
	# regression: x / 0 gave an infinity, and 0 times it a NaN; div.s gives the largest float
	check(AiThink._div(1.0, 0.0) == EeMem.FMAX and AiThink._div(-1.0, 0.0) == -EeMem.FMAX and AiThink._mul(0.0, AiThink._div(1.0, 0.0)) == 0.0,
		"div.s by zero: the largest float")
	# the clock both soon and early: moods 2 then 3 in the frame, two draws each
	m.w32(b + AiThink.B_MOOD, 0)
	m.w32(b + AiThink.B_MOOD_SOON, 40)
	want = _twin(t.vm.rng)
	t.mood(b)
	for k in 2:
		want.ai_rand(300)
		want.ai_rand(3)
	check(m.s32(b + AiThink.B_MOOD) == 3 and t.vm.rng.ai_turn == want.ai_turn, "mood: moods 2 and 3 in one frame")
	# behind and the round ending soon: mood 7, rand(4)
	m.wf(P1 + AiThink.F_LIFE, 48.0)
	m.wf(P2 + AiThink.F_LIFE, 48.0)
	m.w32(b + AiThink.B_MOOD_LATE, 50)
	want = _twin(t.vm.rng)
	t.mood(b)
	want.ai_rand(300)
	var t7: int = [5, 6, 8, 0xb][want.ai_rand(4)]
	check(m.s32(b + AiThink.B_MOOD) == 7 and m.s32(b + AiBrain.B_TACTIC) == t7, "mood: both low, soon -> 7, tactic %d" % t7)
	# the renewal: count past the limit -> mood 0, 300 frames, tactic 0, then the moods again
	m.w32(b + AiThink.B_MOOD_COUNT, 999)
	m.wf(P1 + AiThink.F_LIFE, 120.0)
	m.wf(P2 + AiThink.F_LIFE, 120.0)
	t.mood(b)
	check(m.s32(b + AiThink.B_MOOD) == 0 and m.s32(b + AiThink.B_MOOD_LIMIT) == 300 and m.s32(b + AiThink.B_MOOD_COUNT) == 0
		and m.s32(b + AiBrain.B_TACTIC) == 0, "mood: renewed after its frames")
	# two rounds ahead: the ratios move by 0.5 (0.5 -> 1.0 and 0.0): ahead, early -> mood 2
	m.w16(P1 + AiThink.F_WINS, 2)
	m.w32(b + AiThink.B_MOOD_SOON, 12)
	m.w32(b + AiThink.B_MOOD_LATE, 18)
	t.mood(b)
	check(m.s32(b + AiThink.B_MOOD) == 2, "mood: the rounds won shift the ratios")
	# the other modes keep the mood untouched
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 3)
	m.w32(b + AiThink.B_MOOD_COUNT, 4)
	t.think(b)
	check(m.s32(b + AiThink.B_MOOD_COUNT) == 4, "think: no mood outside the Standard and Legend modes")


## The scan takes the first entry whose key holds; the choice draws over its weights; the start and the update follow.
func _choice() -> void:
	var t := _machine([[0x10, [[5, 10], [6, 10]]], [0x11, [[7, 20], [8, 30]]]])
	var b := AiBrain.brain(0)
	t.m.w32(b + AiBrain.B_LEVEL, 6)
	t.answers = {0x11: 1}
	var want := _twin(t.vm.rng)
	t.think(b)
	var a := 7 if want.ai_rand(50) < 20 else 8
	check(t.asked.slice(0, 2) == PackedInt32Array([0x10, 0x11]), "think: the scan asks the keys in order")
	check(t.m.u16(b + AiThink.B_ACTION) == a and t.m.u16(b + AiBrain.B_KEY) == 0x11 and t.updates == 1
		and t.m.u32(b + AiThink.B_IDLE) == 0, "think: key 0x11 -> action %d (have %d)" % [a, t.m.u16(b + AiThink.B_ACTION)])
	check(t.m.u32(b + AiThink.B_TACTIC_BIT) == 1 << (a - 1) and t.m.s16(b + AiThink.B_TACTIC_ID) == a
		and t.m.s16(b + AiThink.B_TACTIC_ARG) == -1, "start: action %d's tactic words" % a)
	# a running action holds the choice; an ended one (state 2) lets it run again, the history shifts
	t.answers = {0x10: 1}
	t.m.w32(b + AiThink.B_STATE, 0)
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == a, "think: no choice while the action runs")
	t.m.w32(b + AiThink.B_STATE, 2)
	want = _twin(t.vm.rng)
	t.think(b)
	var a2 := 5 if want.ai_rand(20) < 10 else 6
	check(t.m.u16(b + AiThink.B_ACTION) == a2 and t.m.u16(b + AiThink.B_HISTORY) == a, "think: the next choice %d, %d in the history"
		% [a2, a])
	# own value 0x2c 7 / 10 holds the choice but for the keys 0x3c / 0x3d / 0x83
	t.m.w16(P1 + AiThink.F_VALUES + 2 * AiThink.V_2C, 7)
	t.m.w32(b + AiThink.B_STATE, 2)
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == a2 and t.m.s32(b + AiThink.B_STATE) == 2, "think: value 0x2c 7 holds the choice")
	# a running command holds it too, and with state 2 think steps it and returns 1
	t.m.w16(P1 + AiThink.F_VALUES + 2 * AiThink.V_2C, 0)
	t.m.w32(b + AiVm.B_RUN, 1)
	var steps := (t.cmd as QueryVm).steps
	check(t.think(b) == 1 and (t.cmd as QueryVm).steps == steps + 1 and t.m.u16(b + AiThink.B_ACTION) == a2,
		"think: an ended action's running command is stepped")
	# the actions 0x1e .. 0x36 / 0x39 .. 0x41 end when own sensor 0x2a holds and no command runs
	t.m.w32(b + AiVm.B_RUN, 0)
	t.answers = {}
	t.m.w32(b + AiThink.B_ACTION, 0x20)
	t.m.w32(b + AiThink.B_STATE, 0)
	(t.cmd as QueryVm).answers = {"%x:2a" % P1: 1}
	t.think(b)
	check(t.m.s32(b + AiThink.B_STATE) == 2, "think: sensor 0x2a ends action 0x20")
	t.m.w32(b + AiThink.B_ACTION, 0x37)
	t.m.w32(b + AiThink.B_STATE, 0)
	t.think(b)
	check(t.m.s32(b + AiThink.B_STATE) == 0, "think: it keeps action 0x37")


## The fallback weights 0x44 / 0x45 / 0x25 by the level: a table without weight falls to them on a second draw.
func _fallbacks() -> void:
	var t := _machine([[0x12, [[5, 0], [6, 0]]]])
	var b := AiBrain.brain(0)
	t.m.w32(b + AiBrain.B_LEVEL, 0)
	check(t.fallback_a(b, 0x12) == 80 and t.fallback_b(b, 0x12) == 10 and t.fallback_a(b, 0x20) == 0
		and t.fallback_b(b, 0x26) == 0, "fallbacks: level 0 80 / 10, none for the keys 0x1f .. 0x26")
	t.m.w32(b + AiBrain.B_LEVEL, 3)
	check(t.fallback_a(b, 0x12) == 10 and t.fallback_b(b, 0x12) == 0, "fallbacks: level 3 10 / 0")
	t.m.w32(b + AiBrain.B_LEVEL, 0)
	t.answers = {0x12: 1}
	var want := _twin(t.vm.rng)
	t.think(b)
	want.ai_rand(90)
	var r2 := want.ai_rand(90)
	var a := 0x44 if r2 < 80 else 0x45
	check(t.m.u16(b + AiThink.B_ACTION) == a and t.started == PackedInt32Array([a]), "think: weightless -> fallback 0x%x" % a)
	# 0x25: the opponent's live motion in range and seen often enough
	t = _machine([[0x13, [[5, 0], [6, 0]]]])
	t.m.w32(b + AiBrain.B_LEVEL, 4)
	_attack(t, -2, 3, -1, 1, 4000)
	t.m.wf(P1 + AiThink.F_DIST, 1.2)
	t.m.w16(P2 + AiThink.F_CH1_MOTION, 0x123)
	t.m.w16(AiBrain.MOVE_MEMORY + 5 * 0xc + 4, 0x123)
	t.m.w16(AiBrain.MOVE_MEMORY + 5 * 0xc + 6, 0xf - 4)
	check(t.fallback_seen(b, 0x13) == 100, "fallback 0x25: level 4 100 when seen 11 times")
	t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 0xd)
	check(t.fallback_seen(b, 0x13) == 300 and t.fallback_seen(b, 0x12) == 0, "fallback 0x25: x 3 against 0xd, 0 for key 0x12")
	t.m.w16(AiBrain.MOVE_MEMORY + 5 * 0xc + 6, 0xf - 5)
	check(t.fallback_seen(b, 0x13) == 0, "fallback 0x25: not seen enough")
	t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 0x11)
	check(t.fallback_seen(b, 0x13) == 0, "fallback 0x25: none against value 0x16 0x11")
	t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 0)
	t.m.w16(AiBrain.MOVE_MEMORY + 5 * 0xc + 6, 0xf)
	t.answers = {0x13: 1}
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == 0x25 and t.m.u32(b + AiThink.B_FALLBACK) == 1,
		"think: only 0x25's weight -> 0x25, +0x1a30 set")


## Keys 3 / 4 / 0x72 start their actions; key 1 against a young motion 0x34, key 2 0x3d; keys 0x3c / 0x3d with own flag 3 0x30 /
## 0x32; key 0x83 the entry of key 0x3c.
func _special_keys() -> void:
	var b := AiBrain.brain(0)
	var cases := [[{3: 1}, 0x3f, 3], [{3: 4}, 0x40, 3], [{4: 2}, 0x41, 4], [{4: 3}, 0x42, 4], [{0x72: 1}, 0x43, 0x72],
			[{2: 1}, 0x3d, 2], [{1: 1}, 0x34, 1]]
	for c in cases:
		var t := _machine()
		t.answers = c[0]
		t.think(b)
		check(t.m.u16(b + AiThink.B_ACTION) == c[1] and t.m.u16(b + AiBrain.B_KEY) == c[2],
			"keys %s -> action 0x%x key %d (have 0x%x)" % [c[0], c[1], c[2], t.m.u16(b + AiThink.B_ACTION)])
	var t := _machine()
	t.answers = {1: 1}
	t.m.wf(P2 + AiThink.F_CH1_CLOCK, 14.0)
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == 0, "key 1: not against a motion of 14 frames")
	t = _machine()
	t.m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_YOSHIMITSU)
	t.m.w16(P2 + AiThink.F_CH1_MOTION, 0x161)
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == 0x3e, "key 3: Yoshimitsu's motion 0x161 counts as answer 2 -> 0x3e")
	t = _machine()
	t.answers = {3: 1}
	t.m.w32(b + AiVm.B_RUN, 1)
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == 0, "key 3: not while the command runs")
	t = _machine()
	t.answers = {3: 1}
	t.m.w32(b + AiThink.B_ACTION, 0x31)
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == 0x31, "key 3: not in action 0x31")
	t = _machine([[0x10, [[5, 10], [6, 10]]], [0x3c, [[9, 10], [0xa, 10]]]])
	t.answers = {0x3d: 1}
	t.m.w8(P1 + AiThink.F_FLAGS + AiThink.FL_3, 1)
	var want := _twin(t.vm.rng)
	t.think(b)
	var a := 0x30 if want.ai_rand(3) == 1 else 0x32
	check(t.m.u16(b + AiThink.B_ACTION) == a and t.m.u16(b + AiBrain.B_KEY) == 0x3d, "key 0x3d with flag 3 -> 0x%x" % a)
	t = _machine([[0x10, [[5, 10], [6, 10]]], [0x3c, [[9, 10], [0xa, 0]]]])
	t.m.w32(b + AiBrain.B_LEVEL, 6)
	t.answers = {0x83: 1}
	t.think(b)
	check(t.m.u16(b + AiThink.B_ACTION) == 9 and t.m.u16(b + AiBrain.B_KEY) == 0x3c, "key 0x83 -> the entry of key 0x3c")


## The guard block on own flag 0xe's rise: sensor 0x18 adds level / 2 + rand(2) to +0x1508, sensor 0x15 sets +0x1504 to 3 past 5
## frames, the opponent's value 0x2a 0xe adds 2 to +0x150c; +0x1568 keeps the flag.
func _guard() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	var q := t.cmd as QueryVm
	t.m.w8(P1 + AiThink.F_FLAGS + AiThink.FL_E, 1)
	t.m.w16(P1 + AiThink.F_VALUES + 2 * AiThink.V_9, 1)
	t.m.wf(b + AiThink.B_TIME, 6.0)
	t.m.w32(b + AiBrain.B_LEVEL, 5)
	q.answers = {"%x:18" % P2: 1, "%x:15" % P2: 1}
	t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_2A, 0xe)
	var want := _twin(t.vm.rng)
	t.think(b)
	check(t.m.s32(b + AiThink.B_COUNT_B) == 2 + want.ai_rand(2) and t.m.s32(b + AiThink.B_COUNT_A) == 0
		and t.m.s32(b + AiThink.B_COUNT_C) == 2 and t.m.u32(b + AiThink.B_GUARD_SEEN) == 1, "guard: sensor 0x18's count")
	t.think(b)
	check(t.m.s32(b + AiThink.B_COUNT_C) == 2, "guard: once per rise of flag 0xe")
	t.m.w32(b + AiThink.B_GUARD_SEEN, 0)
	t.m.w8(P1 + AiThink.F_FLAGS + AiThink.FL_F, 1)
	t.think(b)
	check(t.m.s32(b + AiThink.B_COUNT_A) == 0 and t.m.s32(b + AiThink.B_COUNT_C) == 4, "guard: own flag 0xf blocks both counts")
	t.m.w32(b + AiThink.B_GUARD_SEEN, 0)
	t.m.w8(P1 + AiThink.F_FLAGS + AiThink.FL_F, 0)
	q.answers = {"%x:15" % P2: 1}
	t.think(b)
	check(t.m.s32(b + AiThink.B_COUNT_A) == 3, "guard: sensor 0x15 past 5 frames sets +0x1504")
	t.m.w8(P1 + AiThink.F_FLAGS + AiThink.FL_E, 0)
	t.think(b)
	check(t.m.u32(b + AiThink.B_GUARD_SEEN) == 0, "guard: +0x1568 follows the flag")


## FUN_00243a90's overrides against an opponent in value 0x16 0xd: one draw to 0x24, two to 0x37 / 0x38; case 2 (Yoshimitsu)
## never 0x38; Ivy's motions with key 0x71 one draw to 0x20.
func _start() -> void:
	var b := AiBrain.brain(0)
	for k in 6:
		var t := _machine()
		t.vm.rng.seed_all(SEED + k)
		t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 0xd)
		t.m.wf(P1 + AiThink.F_DIST, 1.5)
		t.m.wf(P1 + AiThink.F_PLACE, 1.0)
		t.m.wf(P1 + AiThink.F_PLACE + 8, 1.5)
		var want := _twin(t.vm.rng)
		t.start(b, 5, 0x20)
		var a := 0x24
		if 0.5 < want.ai_float():
			var g := AiThink._bits(0x3fe6c15a)              # sqrt(1 + 2.25) chopped
			var h := want.ai_float()
			a = 0x37 if g < StageAnim.fpu_add(StageAnim.fpu_add(h, h), 1.5) else 0x38
		check(t.m.u16(b + AiThink.B_ACTION) == a and t.m.u16(b + AiBrain.B_KEY) == 0x20,
			"start: action 5 near an opponent in 0xd -> 0x%x (have 0x%x)" % [a, t.m.u16(b + AiThink.B_ACTION)])
	var t := _machine()
	t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_STATE, 0x4d)
	t.m.wf(P1 + AiThink.F_DIST, 2.5)
	var turn := t.vm.rng.ai_float_turn
	t.start(b, 5, 0x20)
	check(t.m.u16(b + AiThink.B_ACTION) == 5 and t.vm.rng.ai_float_turn == turn, "start: no override from 2.0 away")
	t = _machine()
	t.m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 0xf)
	t.m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_YOSHIMITSU)
	t.m.w16(P2 + AiThink.F_CH1_MOTION, 0x26f)
	t.m.wf(P1 + AiThink.F_DIST, 3.0)
	t.m.wf(P1 + AiThink.F_PLACE, 9.0)
	var want := _twin(t.vm.rng)
	t.start(b, 0x24, 9)
	var a := 0x37 if 0.5 < want.ai_float() else 0x24
	check(t.m.u16(b + AiThink.B_ACTION) == a, "start: Yoshimitsu's case 2 never 0x38 (0x%x)" % a)
	t = _machine()
	t.m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_IVY)
	t.m.w16(P2 + AiThink.F_CH1_MOTION, 0x204)
	want = _twin(t.vm.rng)
	t.start(b, 3, 0x71)
	check(t.m.u16(b + AiThink.B_ACTION) == (0x20 if want.ai_float() < 0.5 else 3), "start: Ivy's 0x204 with key 0x71")
	turn = t.vm.rng.ai_float_turn
	t.start(b, 3, 0x70)
	check(t.m.u16(b + AiThink.B_ACTION) == 3 and t.vm.rng.ai_float_turn == turn, "start: not with key 0x70")


## The start table: 1 .. 0x1d whole (0x1d's bit rewritten to 1, 0x10's count by the level), the others the history and their
## tactic (none for 0x1f / 0x2c), nothing past 0x45.
func _start_table() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	for o in [AiThink.B_START_A, AiThink.B_SECOND, AiThink.B_START_B, AiThink.B_START_B + 4, AiThink.B_START_B + 8]:
		t.m.w32(b + o, 9)
	t.m.w32(b + AiThink.B_ACTION, 0x22)
	t.m.wf(b + AiThink.B_TIME, 3.0)
	t.m.w32(b + AiThink.B_STATE, 1)
	t.start(b, 0x1d, 4)
	var cleared := true
	for o in [AiThink.B_START_A, AiThink.B_SECOND, AiThink.B_START_B, AiThink.B_START_B + 4, AiThink.B_START_B + 8,
			AiThink.B_STATE, AiThink.B_TIME]:
		cleared = cleared and t.m.u32(b + o) == 0
	check(cleared and t.m.u32(b + AiThink.B_TACTIC_BIT) == 1 and t.m.u16(b + AiThink.B_ACTION) == 0x1d
		and t.m.u32(b + AiThink.B_HISTORY) == 0x22 and t.m.f32(b + AiThink.B_HISTORY + 4) == 3.0
		and t.m.u32(b + AiThink.B_HISTORY + 8) == 1, "start 0x1d: bit 1, the history shifted, the words cleared")
	for lv in 7:
		t.m.w32(b + AiBrain.B_LEVEL, lv)
		var want := _twin(t.vm.rng)
		t.start(b, 0x10, 4)
		var n := 0
		if lv < 5:
			n = maxi(AiThink.COUNT_10[lv][0] - want.ai_rand(AiThink.COUNT_10[lv][1]), 0)
		check(t.m.s32(b + AiThink.B_COUNT_10) == n and t.m.s16(b + AiThink.B_TACTIC_ARG) == 9999
			and t.m.u32(b + AiThink.B_TACTIC_BIT) == 0x8000 and t.vm.rng.ai_turn == want.ai_turn,
			"start 0x10 at level %d: count %d" % [lv, n])
	t.start(b, 0x1f, 4)
	t.start(b, 0x2c, 4)
	t.start(b, 0x22, 4)
	check(t.started == PackedInt32Array([0x22]) and t.m.u16(b + AiThink.B_ACTION) == 0x22
		and t.m.u16(b + AiThink.B_HISTORY) == 0x2c, "start: 0x1f / 0x2c have no tactic of their own")
	t.start(b, 0x46, 4)
	check(t.m.u16(b + AiThink.B_ACTION) == 0x22 and t.m.u16(b + AiBrain.B_KEY) == 4, "start: past 0x45 only the key")


## An attack record for P2 (P1's opponent) with the bearing windows near / far, the reach x 1000 and the last frame 30; P2's motion
## live at clock 5.
func _attack(t: Stub, n0: int, n1: int, f0: int, f1: int, reach: int) -> int:
	var rec := RECORDS
	t.m.w8(rec + AiThink.A_RANGE, n0)
	t.m.w8(rec + AiThink.A_RANGE + 1, n1)
	t.m.w8(rec + AiThink.A_RANGE + 2, f0)
	t.m.w8(rec + AiThink.A_RANGE + 3, f1)
	t.m.w16(rec + AiThink.A_REACH, reach)
	t.m.w16(rec + AiThink.A_LAST, 30)
	t.m.w32(P2 + AiThink.F_ATTACK, rec)
	t.m.w16(P2 + AiThink.F_CH1_MOTION, 0x40)
	t.m.wf(P2 + AiThink.F_CH1_CLOCK, 5.0)
	return rec


## FUN_002509a0: its copies, -1 / -2 / 0, the near and far windows with their leads, the record's missing window copied.
func _in_range() -> void:
	var t := _machine()
	var m := t.m
	m.wf(P2 + AiThink.F_BEARING, 0.25)
	check(t.in_range(P1) == -1 and m.f32(AiThink.OPP_BEARING) == 0.25 and m.u16(AiThink.OPP_MOTION) == 0xffff,
		"in_range: -1 without a record, the bearing and motion copied")
	var rec := _attack(t, -2, 3, -1, 1, 1500)
	m.wf(P1 + AiThink.F_DIST, 1.2)
	for c in [[0.0, 1], [0.03, 1], [0.04, -3], [-0.03, -3]]:
		m.wf(P2 + AiThink.F_BEARING, c[0])
		check(t.in_range(P1) == c[1], "in_range: near, bearing %f -> %d" % [c[0], c[1]])
	m.w16(P1 + AiThink.F_VALUES + 2 * AiThink.V_A, 5)
	m.wf(P2 + AiThink.F_BEARING, 0.03)
	check(t.in_range(P1) == -3, "in_range: no lead while own value 0xa is 4 .. 7")
	m.w16(P1 + AiThink.F_VALUES + 2 * AiThink.V_A, 0)
	m.w16(rec + AiThink.A_REACH, 4000)
	m.wf(P1 + AiThink.F_DIST, 3.0)
	for c in [[0.014, 1], [0.016, -3], [-0.014, 1]]:
		m.wf(P2 + AiThink.F_BEARING, c[0])
		check(t.in_range(P1) == c[1], "in_range: far (2500), bearing %f -> %d" % [c[0], c[1]])
	m.w16(rec + AiThink.A_ID, 0x15)
	m.wf(P2 + AiThink.F_BEARING, 0.014)
	check(t.in_range(P1) == -3, "in_range: no far lead against an attack id 0x10 .. 0x1f")
	m.w16(rec + AiThink.A_ID, 0)
	m.wf(P1 + AiThink.F_DIST, 5.0)
	check(t.in_range(P1) == 0, "in_range: 0 out of reach")
	m.wf(P2 + AiThink.F_CH1_CLOCK, 31.0)
	check(t.in_range(P1) == -1, "in_range: -1 past the record's last frame")
	m.wf(P2 + AiThink.F_CH1_CLOCK, 5.0)
	m.w16(rec + AiThink.A_REACH, 0)
	check(t.in_range(P1) == -2, "in_range: -2 without a reach")
	m.w16(rec + AiThink.A_REACH, 4000)
	m.w8(rec + AiThink.A_RANGE, 0)
	m.w8(rec + AiThink.A_RANGE + 1, 0)
	m.wf(P1 + AiThink.F_DIST, 1.2)
	t.in_range(P1)
	check(m.s8(rec + AiThink.A_RANGE) == -1 and m.s8(rec + AiThink.A_RANGE + 1) == 1, "in_range: the near window copied from far")
	m.w16(rec + AiThink.A_RANGE, 0x8181)
	check(t.in_range(P1) == -2, "in_range: -2 for the window 0x8181")
	m.w16(rec + AiThink.A_RANGE, 0x0101)
	m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 9)
	m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_STATE, 8)
	check(t.in_range(P1) == 0, "in_range: 0 against value 0x16 9 with value 3 8")
	var out := RECORDS + 0x80
	m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 0)
	t.in_range(P1, out)
	check(m.u16(out) == 0x40, "in_range: the motion into `out`")


## The level, the reach table, FUN_00250958, the move memory, the value fixups, FUN_002433c0.
func _helpers() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	var m := t.m
	m.w32(b + AiBrain.B_LEVEL, 6)
	m.w32(b + AiBrain.B_TACTIC, 6)
	m.wf(P1 + AiThink.F_LIFE_SHOWN, 100.0)
	check(t.level(b) == 6, "level: clamped to 6")
	m.w32(b + AiBrain.B_TACTIC, 7)
	check(t.level(b) == 5, "level: tactic 7 with the life bar below half -> -1")
	m.wf(P1 + AiThink.F_LIFE_SHOWN, 120.0)
	check(t.level(b) == 6, "level: not at half")
	check(AiThink.reach(0x27) == AiThink._bits(0x3f4ccccc) and AiThink.reach(0x10) == 0.5 and AiThink.reach(0x55) == 0.5
		and AiThink.reach(0) == 0.5, "reach: the table and its default")
	check(AiThink.spread(3, -2) == 1 and AiThink.spread(-3, -2) == 1 and AiThink.spread(0, 4) == 0 and AiThink.spread(4, 0) == 0
		and AiThink.spread(4, 7) == 3, "spread: FUN_00250958")
	m.w16(AiBrain.MOVE_MEMORY + AiThink.MOVES_PER_SIDE + 31 * 0xc + 4, 0x77)
	m.w16(AiBrain.MOVE_MEMORY + AiThink.MOVES_PER_SIDE + 31 * 0xc + 6, 9)
	check(t.seen(P2, 0x77, 9) and not t.seen(P2, 0x77, 10) and not t.seen(P1, 0x77, 1), "seen: the side's last entry")
	m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_CASSANDRA)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x15c)
	m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16, 8)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 40.0)
	t.fixups(P2)
	check(m.u16(P2 + AiThink.F_VALUES + 2 * AiThink.V_16) == 0x23, "fixups: Cassandra's 8 -> 0x23 from clock 38")
	m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_SIEGFRIED)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0xf1)
	m.w16(P2 + AiThink.F_VALUES + 2 * AiThink.V_2A, 0x10)
	t.fixups(P2)
	check(m.u16(P2 + AiThink.F_VALUES + 2 * AiThink.V_2A) == 0x12, "fixups: Siegfried's 0x10 -> 0x12")
	m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_VOLDO)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x11f)
	t.fixups(P2)
	check(m.u16(P2 + AiThink.F_VALUES + 2 * AiThink.V_2A) == 0, "fixups: Voldo's 0x12 -> 0")
	m.w16(P1 + AiThink.F_VALUES + 2 * AiThink.V_9, 1)
	m.wf(b + AiThink.B_TIME, 1.5)
	check(t.timed(b, -1) == 1 and t.timed(b, 2) == 0, "timed: past n, n < 0 counts as 1")
	m.w8(P1 + AiThink.F_FLAGS + AiThink.FL_F, 1)
	check(t.timed(b, -1) == 0, "timed: not under flag 0xf")


## FUN_00230ee0's bits, FUN_00231300's motion words, FUN_00242110's copy and +0x16c4.
func _situation() -> void:
	var t := _machine()
	var b := AiBrain.brain(0)
	var m := t.m
	var q := t.cmd as QueryVm
	q.answers = {"%x:15" % P2: 1, "%x:d" % P2: 1, "%x:2a" % P1: 1, "%x:5" % P1: 1, "%x:2a" % P2: 1}
	m.wf(P2 + AiThink.F_LIFE, 100.0)
	m.wf(P2 + AiThink.F_LIFE_TOP, 100.0)
	t.clear(b)
	t.situation(b)
	check(m.u32(b + AiThink.B_SIT_OPP) == 0x80600 and m.u32(b + AiThink.B_SIT_OWN) == 0x100014,
		"situation: the opponent's 0x%x, own 0x%x" % [m.u32(b + AiThink.B_SIT_OPP), m.u32(b + AiThink.B_SIT_OWN)])
	m.wf(P2 + AiThink.F_LIFE_TOP, 120.0)
	t.situation(b)
	check(m.u32(b + AiThink.B_SIT_OPP) == 0x480600, "situation: 0x400000 below the life top")
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x50)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 3.0)
	t.opponent_motion(b)
	check(m.u32(b + AiThink.B_OPP_NEW) == 1 and m.s32(b + AiThink.B_OPP_MOTION) == 0x50 and m.f32(b + AiThink.B_LAST_CLOCK) == 3.0,
		"opponent_motion: a new motion")
	m.w32(b + AiThink.B_OPP_NEW, 0)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 4.0)
	t.opponent_motion(b)
	check(m.u32(b + AiThink.B_OPP_NEW) == 0, "opponent_motion: the same motion running on")
	m.wf(P2 + AiThink.F_CH1_CLOCK, 1.0)
	t.opponent_motion(b)
	check(m.u32(b + AiThink.B_OPP_NEW) == 1, "opponent_motion: its clock back counts as new")
	for k in 4:
		m.w32(b + AiThink.B_AREA + 4 * k, 0x100 + k)
	t.copy_area(b)
	check(m.u32(AiBrain.SIDE_FIGHTERS + 4) == 0x100 and m.u32(AiBrain.SIDE_FIGHTERS + 0x10) == 0x103, "copy_area: FUN_00242110")
	m.w8(P2 + AiThink.F_FLAGS + AiThink.FL_39, 1)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x50)
	m.wf(P2 + AiThink.F_CH1_CLOCK, 2.0)
	m.w32(b + AiThink.B_LAST_MOTION, 0x50)
	m.wf(b + AiThink.B_LAST_CLOCK, 1.0)
	t.clear(b)
	t.think(b)
	check(m.u32(b + AiThink.B_OPP_DOWN) == 1, "think: the opponent's flag 0x39 without a new motion sets +0x16c4")


## ================================================================================================ the situation keys (AiEvents)

static func _flag(t: Stub, f: int, n: int, v := 1) -> void:
	t.m.w8(f + MotionVM.F_FLAGS + n, v)


static func _value(t: Stub, f: int, n: int, v: int) -> void:
	t.m.w16(f + MotionVM.F_VALUES + 2 * n, v)


## Key `key` of P1 (sc3_ai_event_query on P1's side words).
static func _key(t: Stub, key: int) -> int:
	return AiEvents.query(t, AiBrain.SIDE_FIGHTERS, P1, key)


## Fighter f's channel 1 live with `left` frames left (its frames, start 0, script register 5 0).
static func _left(t: Stub, f: int, left: float) -> void:
	t.m.w16(f + AiThink.F_CH1_MOTION, 0x20)
	t.m.wf(f + AiThink.F_CH1 + AiEvents.CH_FRAMES, left)
	t.m.wf(f + AiThink.F_CH1 + AiEvents.CH_START, 0.0)


## The dispatcher and the keys on flags and values alone (1, 2, 9 .. 0xe, 0x12, 0x27 .. 0x2c, 0x39 .. 0x3b, 0x73 .. 0x83); think's
## `event` is AiEvents.query on the side's words.
func _keys_plain() -> void:
	var t := _machine()
	var m := t.m
	check(_key(t, 0) == 0 and _key(t, 0x84) == 0, "query: 0 out of 1 .. 0x83")
	_flag(t, P2, 0x1c)
	check(_key(t, 1) == 0, "key 1: needs own flag 0x14 too")
	_flag(t, P1, 0x14)
	check(_key(t, 1) == 1, "key 1: the opponent's flag 0x1c and own 0x14")
	_flag(t, P1, 0x4e)
	check(_key(t, 2) == 1 and AiThink.new(t.cmd).event(AiBrain.brain(0), 2) == 1, "key 2: own flag 0x4e, through think's event")
	_value(t, P2, AiEvents.V_10, 5)
	_value(t, P1, AiEvents.V_10, 0x35)
	check(_key(t, 9) == 1 and _key(t, 0xa) == 0 and _key(t, 0xc) == 0 and _key(t, 0xd) == 1,
		"keys 9 .. 0xe: value 0x10's pairs, the opponent's then own")
	_value(t, P1, AiEvents.V_10, 0)
	(t.cmd as QueryVm).answers = {"%x:2a" % P1: 1}
	check(_key(t, 0x12) == 1, "key 0x12: own sensor 0x2a")
	_value(t, P1, AiEvents.V_1, 0x10)
	_value(t, P2, AiEvents.V_1, 0x11)
	check(_key(t, 0x28) == 1 and _key(t, 0x27) == 0 and _key(t, 0x2c) == 1 and _key(t, 0x2b) == 0,
		"keys 0x27 .. 0x2c: value 1 0xf .. 0x11, own then the opponent's")
	_value(t, P2, AiEvents.V_D, 2)
	m.wf(P2 + AiEvents.F_HEIGHT, 1.5)
	check(_key(t, 0x39) == 0, "key 0x39: not without the rise")
	m.wf(P2 + AiEvents.F_RISE, 0.1)
	check(_key(t, 0x39) == 1, "key 0x39: the opponent's value 0xd 1 .. 3, height above 1, rising")
	_value(t, P1, AiEvents.V_D, 2)
	check(_key(t, 0x3a) == 0 and _key(t, 0x3b) == 1, "keys 0x3a / 0x3b: the area word +4 zero")
	m.wf(AiBrain.SIDE_FIGHTERS + 4, 0.0005)
	check(_key(t, 0x3a) == 1 and _key(t, 0x3b) == 1, "keys 0x3a / 0x3b: both below 0.001")
	m.w32(P2 + AiEvents.F_CLASS, 8)
	_flag(t, P2, 0x11)
	check(_key(t, 0x75) == 1 and _key(t, 0x76) == 1 and _key(t, 0x73) == 0, "keys 0x75 / 0x76: both class 8")
	_flag(t, P1, 0xe)
	check(_key(t, 0x75) == 0, "keys 0x73 .. 0x76: not with own flag 0xe")
	m.w32(P1 + AiEvents.F_CLASS, 1)
	_flag(t, P1, 0x11)
	check(_key(t, 0x7c) == 1 and _key(t, 0x7b) == 0, "key 0x7c: own class 1 and flag 0x11, the opponent's flag 0xe clear")
	_flag(t, P1, 0xf)
	check(_key(t, 0x7d) == 1 and _key(t, 0x7e) == 0, "keys 0x7d / 0x7e: flag 0xf")
	_value(t, P1, AiEvents.V_9, 0x16)
	check(_key(t, 0x80) == 1 and _key(t, 0x7f) == 0, "keys 0x7f / 0x80: flag 0xe with value 9 0x16")
	_value(t, P2, AiEvents.V_POSE, 4)
	check(_key(t, 0x82) == 1 and _key(t, 0x81) == 0, "keys 0x81 / 0x82: value 0 2 / 4")
	_flag(t, P1, 0x4d)
	_value(t, P1, AiEvents.V_2C, 10)
	check(_key(t, 0x83) == 1, "key 0x83: flag 0x4d with value 0x2c 10")


## The keys on the opponent's attack: 3 / 4 (its reach and sensors), 0x72, 0xf .. 0x11 and 5 .. 8 (the frames to its first
## active frame).
func _keys_attack() -> void:
	var t := _machine()
	var m := t.m
	var q := t.cmd as QueryVm
	var rec := _attack(t, -2, 3, -1, 1, 1500)
	m.wf(P1 + AiThink.F_DIST, 1.2)
	m.w16(rec + AiEvents.A_FIRST, 20)
	check(_key(t, 3) == 0, "key 3: 0 without the opponent's sensor 0x1f")
	q.answers = {"%x:1f" % P2: 1, "%x:15" % P2: 1, "%x:10" % P2: 1}
	check(_key(t, 3) == 1, "key 3: sensors 0x15 and 0x10 -> 1")
	q.answers.erase("%x:10" % P2)
	check(_key(t, 3) == 3, "key 3: 0x15 alone -> 3")
	q.answers.erase("%x:15" % P2)
	check(_key(t, 3) == 4 and _key(t, 4) == 0, "key 3: neither -> 4; key 4 wants 0x20")
	q.answers["%x:20" % P2] = 1
	q.answers["%x:10" % P2] = 1
	check(_key(t, 4) == 2, "key 4: 0x10 alone -> 2")
	_flag(t, P2, 0x23)
	check(_key(t, 4) == 0, "key 4: not under the opponent's flag 0x23")
	_flag(t, P2, 0x23, 0)
	m.wf(P2 + AiThink.F_BEARING, 0.04)
	check(_key(t, 3) == 0, "key 3: out of the bearing window")
	m.wf(P2 + AiThink.F_BEARING, 0.0)
	_value(t, P2, AiEvents.V_3, 8)
	_value(t, P2, AiEvents.V_16, 9)
	check(_key(t, 3) == 4 and t.in_range(P1) == 0, "key 3: the opponent's resource 1 in value 3 8 / 0x16 9 -> 4 (out of range)")
	_value(t, P2, AiEvents.V_3, 0)
	_value(t, P2, AiEvents.V_16, 8)
	check(_key(t, 0x72) == 1, "key 0x72: in reach with the opponent's value 0x16 8")
	_value(t, P2, AiEvents.V_16, 0)
	for c in [[20, 0xf], [30, 0x10], [40, 0x11]]:       # the clock 5: 15, 25, 35 frames ahead
		m.w16(rec + AiEvents.A_FIRST, c[0])
		check(_key(t, c[1]) == 1 and _key(t, 0xf + (c[1] - 0xe) % 3) == 0, "keys 0xf .. 0x11: first frame %d" % c[0])
	m.wf(P2 + AiThink.F_BEARING, 0.04)
	check(_key(t, 0x11) == 0, "keys 0xf .. 0x11: in reach only")
	_value(t, P2, AiEvents.V_16, 0x2c)
	check(_key(t, 0x10) == 1, "keys 0xf .. 0x11: all on against value 0x16 0x2c within 2.5")
	_value(t, P2, AiEvents.V_16, 0)
	m.wf(P2 + AiThink.F_BEARING, 0.0)
	check(_key(t, 5) == 0, "keys 5 .. 8: own flag 0xe")
	_flag(t, P1, 0xe)
	m.w16(rec + AiEvents.A_FIRST, 30)
	check(_key(t, 5) == 0 and _key(t, 6) == 1 and _key(t, 7) == 0, "keys 5 / 6: 25 frames ahead")
	m.w16(rec + AiEvents.A_FIRST, 50)
	m.w16(rec + AiThink.A_ID, 0x12)
	check(_key(t, 7) == 1 and _key(t, 8) == 0, "keys 7 / 8: 45 ahead against an attack id 0x10 .. 0x18 (FUN_002304d0 2)")
	m.w16(P2 + AiEvents.F_CH1_52, 0xffff)
	check(_key(t, 7) == 0, "keys 5 .. 8: shut with the channel's +0x52 clear, value 0x16 not 6 / 0x21, no attack within 16")
	m.w8(P2 + AiEvents.F_VALUES_PREV + AiEvents.V_16, 0x21)
	check(_key(t, 7) == 1, "keys 5 .. 8: last frame's value 0x16 0x21 opens them")
	m.w8(P2 + AiEvents.F_VALUES_PREV + AiEvents.V_16, 0)
	m.w16(rec + AiEvents.A_FIRST, 21)
	check(_key(t, 5) == 1, "keys 5 .. 8: an attack 16 frames ahead opens them")
	m.w32(P2 + AiThink.F_ATTACK, 0)
	m.w16(P2 + AiEvents.F_CH1_52, 0)
	check(_key(t, 8) == 1, "keys 5 .. 8: 1 without an attack record")


## The keys on the area words (0x13 .. 0x16; FUN_00251210's are stage 6.4c's).
func _keys_area() -> void:
	var t := _machine()
	var m := t.m
	var h := AiBrain.SIDE_FIGHTERS
	m.wf(P1 + AiThink.F_DIST, 2.0)
	check(_key(t, 0x13) == 0 and _key(t, 0x15) == 0, "keys 0x13 ..: 0 with the area words zero")
	m.wf(h + 8, 1.0)
	m.wf(h + 0xc, 1.0)
	check(_key(t, 0x13) == 1 and _key(t, 0x14) == 0, "key 0x13: +4 zero, +8 positive, |+0xc| below 2.3")
	check(_key(t, 0x15) == 0, "key 0x15: not on +8, its major word is +4")
	m.wf(h + 0xc, 2.5)
	check(_key(t, 0x13) == 0, "key 0x13: not from 2.3 on +0xc")
	m.wf(h + 4, -0.5)
	check(_key(t, 0x13) == 1 and _key(t, 0x16) == 0, "key 0x13: |+8| - |+4| past 0.3 (0x16 wants |+4| the larger)")
	m.wf(h + 4, 0.8)
	check(_key(t, 0x13) == 0, "key 0x13: not within 0.3")
	m.wf(h + 4, 1.0)
	m.wf(h + 8, 0.0)
	m.wf(h + 0x10, 1.0)
	check(_key(t, 0x15) == 1 and _key(t, 0x13) == 0 and _key(t, 0x16) == 0, "key 0x15: +8 zero, +4 positive, |+0x10| below 2.3")
	m.wf(h + 0x10, 2.5)
	check(_key(t, 0x15) == 0, "key 0x15: not from 2.3 on +0x10")
	m.wf(h + 8, -0.5)
	check(_key(t, 0x15) == 1, "key 0x15: |+4| - |+8| past 0.3")
	m.wf(h + 8, -0.8)
	check(_key(t, 0x15) == 0, "key 0x15: not within 0.3")
	m.wf(h + 4, -1.0)
	m.wf(h + 8, 0.0)
	m.wf(h + 0x10, 1.0)
	check(_key(t, 0x16) == 1 and _key(t, 0x15) == 0, "key 0x16: +4 negative")
	_flag(t, P2, 3)
	check(_key(t, 0x16) == 0, "keys 0x15 / 0x16: shut by the opponent's flag 3")
	m.wf(h + 4, 0.0)
	m.wf(h + 8, -1.0)
	m.wf(h + 0xc, 1.0)
	check(_key(t, 0x14) == 1, "keys 0x13 / 0x14: shut by the own flag 3 alone")
	_flag(t, P1, 3)
	check(_key(t, 0x14) == 0, "key 0x14: shut by the own flag 3")
	var u := _machine()
	u.m.wf(P1 + AiThink.F_DIST, 3.3)
	u.m.wf(h + 8, -1.0)
	u.m.wf(h + 0xc, 1.0)
	check(_key(u, 0x14) == 0, "keys 0x13 ..: not beyond 3.2")


## FUN_00251120's bands with FUN_00251008's lead, FUN_00250df0's frames left.
func _band_and_frames() -> void:
	var t := _machine()
	var m := t.m
	for c in [[1.5, 0], [1.6, 1], [2.5, 1], [3.5, 2], [3.6, 3]]:
		m.wf(P1 + AiThink.F_DIST, c[0])
		check(AiEvents.band(t, 0.0, P1) == c[1], "band: %f -> %d" % c)
	check(AiEvents.band(t, 2.6, P1) == 2, "band: a distance given")
	m.w16(P2 + AiThink.F_CHAR, AiThink.CHAR_SIEGFRIED)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x111)
	check(AiEvents.band(t, 2.0, P1) == 2, "band: 0.75 farther against Siegfried's 0x111 (FUN_00251008)")
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x112)
	check(AiEvents.band(t, 2.0, P1) == 1, "band: not in his other motions")
	_value(t, P2, AiEvents.V_2A, 0x10)
	check(AiEvents.band(t, 1.0, P1) == 1, "band: 0.75 farther against value 0x2a 0x10")
	var ch := P1 + AiThink.F_CH1
	check(AiEvents.frames(t, P1, ch) == -1, "frames: -1 without a motion")
	m.w16(P1 + AiThink.F_CH1_MOTION, 0x20)
	m.wf(ch + AiEvents.CH_FRAMES, 30.9)
	m.wf(ch + AiEvents.CH_START, 3.7)
	m.w16(MotionVM.g(MotionVM.G_REGS) + AiVm.REG_FRAME * 2, 2)
	check(AiEvents.frames(t, P1, ch) == 25, "frames: int(30.9) - register 5 (2) - int(3.7)")


## The pair tests of 0x17 .. 0x26 (FUN_0023fba0 / fcf8 / fe50 / fe80 / ff98) with their bands, the holds 0x3c / 0x3d, the throws
## 0x3e .. 0x49.
func _keys_exchange() -> void:
	var t := _machine()
	var m := t.m
	m.wf(P1 + AiThink.F_DIST, 1.0)
	_flag(t, P1, 3)
	_flag(t, P2, 0xe)
	check(_key(t, 0x1f) == 1 and _key(t, 0x21) == 0 and _key(t, 0x20) == 0, "key 0x1f: own flag 3, the opponent's 0xe, band 0")
	m.wf(P1 + AiThink.F_DIST, 2.0)
	check(_key(t, 0x21) == 1 and _key(t, 0x1f) == 0, "key 0x21: the same in band 1")
	m.wf(P1 + AiThink.F_DIST, 3.0)
	check(_key(t, 0x21) == 0 and _key(t, 0x1f) == 0, "keys 0x1f / 0x21: none in band 2")
	m.wf(P1 + AiThink.F_DIST, 1.0)
	_flag(t, P2, 0xe, 0)
	_flag(t, P1, 0xe)
	check(_key(t, 0x20) == 1 and _key(t, 0x1f) == 0, "key 0x20: own flags 3 / 0xe, the opponent's 0xe clear")
	_flag(t, P1, 0xe, 0)
	_flag(t, P2, 0xe)
	_left(t, P1, 30.0)
	_value(t, P1, AiEvents.V_2, 3)
	m.wf(P2 + AiEvents.F_STUN, 40.0)
	check(_key(t, 0x1f) == 0 and _key(t, 0x20) == 1, "keys 0x1f / 0x20: the stun 40 against 31 frames left (n 9)")
	m.wf(P2 + AiEvents.F_STUN, 20.0)
	check(_key(t, 0x1f) == 1 and _key(t, 0x20) == 0, "keys 0x1f / 0x20: n -11")
	check(_key(t, 0x23) == 1 and _key(t, 0x24) == 0 and _key(t, 0x1b) == 0, "key 0x23: own flag 3 without 0xe, band 0")
	_flag(t, P1, 3, 0)
	_flag(t, P2, 3)
	check(_key(t, 0x17) == 0, "key 0x17: own value 1 not 1")
	_value(t, P1, AiEvents.V_1, 1)
	check(_key(t, 0x17) == 1 and _key(t, 0x19) == 0, "key 0x17: the opponent's flags 3 / 0xe, own value 1 1, band 0")
	_flag(t, P2, 0xe, 0)
	check(_key(t, 0x1b) == 1 and _key(t, 0x1c) == 0, "key 0x1b: the opponent's flag 3 without 0xe, band 0")
	_value(t, P1, AiEvents.V_1, 2)
	_left(t, P1, 8.0)
	_left(t, P2, 0.0)
	check(_key(t, 0x17) == 1, "key 0x17: both channels live, the opponent's frames left 0, own 9, own value 1 2")
	_left(t, P1, 30.0)
	check(_key(t, 0x17) == 0 and _key(t, 0x18) == 0 and _key(t, 0x1a) == 0,
		"keys 0x18 / 0x1a never hold (FUN_0023ff98 wants the opponent's frames left 0 after it left on them)")
	# the holds: own flag 0x4c / 0x4d, the bands
	_flag(t, P1, 0x4c)
	check(_key(t, 0x3c) == 1 and _key(t, 0x3d) == 0, "key 0x3c: flag 0x4c in band 0")
	m.wf(P1 + AiThink.F_DIST, 3.0)
	check(_key(t, 0x3d) == 1 and _key(t, 0x3c) == 0, "key 0x3d: in band 2")
	_flag(t, P1, 0x4c, 0)
	_flag(t, P1, 0x4d)
	check(_key(t, 0x3d) == 0, "key 0x3d: flag 0x4d below level 3")
	m.w32(AiBrain.brain(0) + AiBrain.B_LEVEL, 3)
	check(_key(t, 0x3d) == 1, "key 0x3d: flag 0x4d from level 3")
	_value(t, P1, AiEvents.V_2C, 10)
	check(_key(t, 0x3d) == 0, "keys 0x3c / 0x3d: not in value 0x2c 10")
	# the throws: own value 0 5 with value 0xa in the set
	m.wf(P1 + AiThink.F_DIST, 1.0)
	check(_key(t, 0x3e) == 0, "key 0x3e: own flag 5 or value 0xa")
	_value(t, P1, AiEvents.V_A, 3)
	check(_key(t, 0x3e) == 1 and _key(t, 0x42) == 0, "key 0x3e: own value 0xa 3, the opponent's flag 5 clear; 0x42 wants value 0 5")
	_value(t, P1, AiEvents.V_POSE, 5)
	_value(t, P2, AiEvents.V_POSE, 5)
	_value(t, P2, AiEvents.V_A, 8)
	check(_key(t, 0x42) == 1 and _key(t, 0x46) == 0, "key 0x42: both standing; 0x46 wants the opponent's value 2 1")
	_value(t, P2, AiEvents.V_2, 1)
	check(_key(t, 0x46) == 1, "key 0x46: the opponent's value 2 1")
	_flag(t, P2, 5)
	check(_key(t, 0x3e) == 0 and _key(t, 0x42) == 1, "key 0x3e: shut by the opponent's flag 5 with value 0xa set")
	_value(t, P1, AiEvents.V_29, 1)
	check(_key(t, 0x42) == 0 and _key(t, 0x46) == 0, "keys 0x3e .. 0x49: own value 0x29 0")


## FUN_00241648 / FUN_00241a28 (0x4a .. 0x69): the frame advantage with the level's draws, the windows by band.
func _keys_gap() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	m.w32(b + AiBrain.B_LEVEL, 4)
	m.wf(P1 + AiThink.F_DIST, 1.0)
	_value(t, P1, AiEvents.V_2, 3)
	_flag(t, P1, 0xe)
	_left(t, P2, 7.0)
	m.wf(P1 + AiEvents.F_STUN, 2.6)                     # n = (7 + 1) - int(3.1) = 5
	var twin := _twin(t.vm.rng)
	check(_key(t, 0x4d) == 1, "key 0x4d: n 5 in [2, 7], band 0")
	twin.ai_rand(1)
	check(t.vm.rng.ai_turn == twin.ai_turn and t.vm.rng.pm == twin.pm, "keys 0x4a ..: level 4 draws sc3_ai_rand(1)")
	check(_key(t, 0x56) == 0 and _key(t, 0x4c) == 0, "keys 0x56 / 0x4c: [2, 7] in band 1, [8, 0xc]")
	m.wf(P1 + AiEvents.F_STUN, 9.0)                     # 8 frames left against the stun 9: the smaller is not below 6
	check(_key(t, 0x4f) == 0, "keys 0x4a ..: 0 while neither side's count is below 6")
	m.wf(P1 + AiEvents.F_STUN, 2.6)
	m.w32(b + AiBrain.B_LEVEL, 0)
	_flag(t, P1, 2)
	for i in 4:
		twin = _twin(t.vm.rng)
		var n := 5 + twin.ai_rand(11) - 5
		if n >= -12 and n <= 12:
			n -= 5 * twin.ai_rand(2)
		if n == 0:
			n -= 3
		var key := 0x4a
		var want := 0
		for k in 9:
			if AiEvents.GAP_WINDOWS[k][0] <= n and n <= AiEvents.GAP_WINDOWS[k][1]:
				key = 0x4a + k
				want = 1
		check(_key(t, key) == want and t.vm.rng.ai_turn == twin.ai_turn,
			"keys 0x4a ..: level 0's spread 5 and own flag 2's 0 / -5 (n %d, key 0x%x)" % [n, key])
	# outside an exchange: own flag 0xa (n = -3), or the opponent's pending attack in value 0x2a 0x1a
	_value(t, P1, AiEvents.V_2, 0)
	_flag(t, P1, 0xe, 0)
	_flag(t, P1, 0xa)
	twin = _twin(t.vm.rng)
	check(_key(t, 0x4f) == 1 and _key(t, 0x58) == 0 and t.vm.rng.ai_turn == twin.ai_turn,
		"key 0x4f: own flag 0xa -> n -3 in [-6, -1], no draw")
	m.w16(P1 + AiThink.F_RESOURCE, AiEvents.GAP_RESOURCE)
	check(_key(t, 0x4f) == 0, "key 0x4f: not for resource 5")
	m.alloc(KH11, 0x200)
	m.w32(P2 + MotionVM.F_KH11, KH11)
	m.w16(P2 + AiEvents.F_PENDING, PENDING)
	_value(t, P2, AiEvents.V_2A, 0x1a)
	check(_key(t, 0x4f) == 1, "key 0x4f: the opponent's pending attack in value 0x2a 0x1a")
	m.w32(KH11 + AiEvents.R_ATTACK + MotionVM.KH11_RECORDS + PENDING * MotionVM.RECORD_SIZE, 0xffffffff)
	check(_key(t, 0x4f) == 0, "key 0x4f: its record without an attack")
	_flag(t, P1, 0xa, 0)
	_flag(t, P2, 0x20)
	m.w32(KH11 + AiEvents.R_ATTACK + MotionVM.KH11_RECORDS + PENDING * MotionVM.RECORD_SIZE, 0)
	check(_key(t, 0x4f) == 0, "keys 0x4a ..: not under a flag 0x20")


## The keys on the flag timers: 0x2d .. 0x38 (flag 0x23), 0x6a .. 0x6d (flag 4), and 0x6e .. 0x71.
func _keys_timers() -> void:
	var t := _machine()
	var m := t.m
	var b := AiBrain.brain(0)
	m.w32(b + AiBrain.B_LEVEL, 6)                          # (6 - 6) x 2 + 1 = 1 frame
	m.wf(AiEvents.TIMERS + AiEvents.TIMER_SIZE, 1.0)
	_flag(t, P1, 2)
	check(_key(t, 0x2d) == 0, "key 0x2d: the timer counts only under the opponent's flag 0x23")
	_flag(t, P2, 0x23)
	check(_key(t, 0x2d) == 1, "key 0x2d: the opponent's flag 0x23 for 1 frame at level 6, own flag 2, own flag 0xe clear")
	m.w32(b + AiBrain.B_LEVEL, 5)
	check(_key(t, 0x2d) == 0, "key 0x2d: level 5 wants 3 frames")
	m.wf(AiEvents.TIMERS + AiEvents.TIMER_SIZE, 3.0)
	_flag(t, P1, 0xe)
	check(_key(t, 0x2d) == 0, "key 0x2d: own flag 0xe with own channel 1 not live")
	_value(t, P2, AiEvents.V_16, 0x23)
	check(_key(t, 0x2d) == 1 and _key(t, 0x2e) == 0, "key 0x2d: the opponent's value 0x16 0x23; 0x2e wants own flag 4")
	_flag(t, P1, 4)
	check(_key(t, 0x2e) == 1, "key 0x2e: own flag 4")
	_value(t, P1, AiEvents.V_POSE, 5)
	_value(t, P1, AiEvents.V_A, 8)
	check(_key(t, 0x30) == 1 and _key(t, 0x31) == 0 and _key(t, 0x2f) == 0, "key 0x30: own value 0 5 with value 0xa 8")
	_value(t, P1, AiEvents.V_A, 3)
	check(_key(t, 0x2f) == 1, "key 0x2f: own value 0xa 3")
	_value(t, P1, AiEvents.V_POSE, 1)
	_value(t, P1, AiEvents.V_1, 1)
	_flag(t, P1, 0xe, 0)
	check(_key(t, 0x32) == 0, "key 0x32: not with own flag 4")
	_flag(t, P1, 4, 0)
	check(_key(t, 0x32) == 1, "key 0x32: own value 0 1, value 1 1, flags 0xe and 4 clear")
	m.wf(AiEvents.TIMERS, 3.0)                            # own timer (side 0)
	_flag(t, P1, 0x23)
	_flag(t, P2, 2)
	check(_key(t, 0x33) == 1 and _key(t, 0x34) == 0, "key 0x33: own flag 0x23 timer, the opponent's flag 2 without 0xe")
	_flag(t, P2, 0xe)
	_left(t, P2, -1.0)
	check(_key(t, 0x33) == 1, "key 0x33: the opponent's channel with no frame left")
	_left(t, P2, 3.0)
	check(_key(t, 0x33) == 0, "key 0x33: not while it has frames left")
	_value(t, P2, AiEvents.V_POSE, 5)
	_value(t, P2, AiEvents.V_A, 1)
	check(_key(t, 0x37) == 1 and _key(t, 0x36) == 0, "key 0x37: the opponent's value 0 5 with value 0xa 1")
	check(_key(t, 0x35) == 0, "key 0x35: own channel 1 live")
	_left(t, P1, 5.0)
	m.wf(AiEvents.TIMERS, 15.0)
	_value(t, P2, AiEvents.V_A, 6)
	check(_key(t, 0x35) == 1, "key 0x35: own timer 15, the opponent standing (value 0xa 6)")
	m.wf(AiEvents.TIMERS_4 + AiEvents.TIMER_SIZE, 25.0)
	m.wf(P2 + AiThink.F_DIST, 2.0)
	check(_key(t, 0x6b) == 0, "key 0x6b: the flag 4 timer only under the flag")
	_flag(t, P2, 4)
	check(_key(t, 0x6b) == 1 and _key(t, 0x6a) == 0, "key 0x6b: the opponent's flag 4 for 25 frames, its own distance's band 1")
	_value(t, P2, AiEvents.V_2A, 0x11)
	check(_key(t, 0x6b) == 0, "keys 0x6a ..: not in the opponent's value 0x2a 0x11")
	m.wf(P1 + AiThink.F_DIST, 4.0)
	check(_key(t, 0x71) == 1 and _key(t, 0x6e) == 0, "key 0x71: no stun, value 9 0 on both sides, band 3")
	m.wf(P2 + AiEvents.F_STUN, 1.0)
	check(_key(t, 0x71) == 0, "keys 0x6e ..: not while the opponent is stunned")


## FUN_00242978's timers and move memory, FUN_00242940's reset.
func _event_tick() -> void:
	var t := _machine()
	var m := t.m
	var ai := t.ai
	var tm := AiEvents.TIMERS
	var mm := AiBrain.MOVE_MEMORY
	m.w32(MotionVM.g(AiVm.VSYNC), 100)
	m.wf(MotionVM.g(MotionVM.G_TICK), 1.0)
	m.w32(P1 + AiThink.F_ATTACK, RECORDS)
	m.w16(P1 + AiThink.F_CH1_MOTION, 0x30)
	_flag(t, P1, 0x23)
	AiEvents.tick(ai)
	check(m.f32(tm) == 1.0 and m.s16(tm + 6) == 0x30 and m.u16(tm + 4) == 0, "tick: P1's flag 0x23 frames and its motion")
	AiEvents.tick(ai)
	check(m.f32(tm) == 2.0, "tick: + the step")
	m.w16(P1 + AiThink.F_CH1_MOTION, 0x31)
	AiEvents.tick(ai)
	check(m.f32(tm) == 1.0 and m.s16(tm + 4) == 0x30 and m.s16(tm + 6) == 0x31, "tick: restarted on a new motion")
	m.w32(P1 + AiThink.F_ATTACK, 0)
	AiEvents.tick(ai)
	check(m.f32(tm) == 0.0 and m.s16(tm + 6) == 0x31, "tick: 0 without an attack record, the motion words kept")
	_flag(t, P2, 4)
	AiEvents.tick(ai)
	check(m.f32(AiEvents.TIMERS_4 + 8) == 1.0 and m.f32(AiEvents.TIMERS_4) == 0.0, "tick: the flag 4 frames by side")
	check(m.s16(mm + AiThink.MOVES_PER_SIDE + 4) == 0x30 and m.u16(mm + AiThink.MOVES_PER_SIDE + 6) == 1,
		"tick: P2's side remembered P1's motion 0x30 (flag 0x23 rising)")
	m.w32(P2 + AiThink.F_ATTACK, RECORDS)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x44)
	_value(t, P2, AiEvents.V_16, 7)
	_flag(t, P2, 0x22)
	AiEvents.tick(ai)
	check(m.u32(mm) == 100 and m.s16(mm + 4) == 0x44 and m.u16(mm + 6) == 1 and m.u32(mm + 8) == 7
		and m.u32(mm + AiEvents.MOVES_LAST) == 1, "tick: a new move at count 1 in the oldest entry")
	AiEvents.tick(ai)
	check(m.u16(mm + 6) == 1, "tick: no count while the flag stays")
	_flag(t, P2, 0x22, 0)
	AiEvents.tick(ai)
	_flag(t, P2, 0x22)
	_flag(t, P2, 0x39)
	m.w32(MotionVM.g(AiVm.VSYNC), 101)
	AiEvents.tick(ai)
	check(m.u16(mm + 6) == 3 and m.u32(mm) == 101, "tick: flags 0x22 and 0x39 rising: 0x39's 2")
	m.w32(mm + 0xc, 50)
	m.w16(P2 + AiThink.F_CH1_MOTION, 0x45)
	_flag(t, P2, 0x23)
	AiEvents.tick(ai)
	check(m.s16(mm + 0xc * 2 + 4) == 0x45 and m.u16(mm + 0xc * 2 + 6) == 1, "tick: a new motion takes the first oldest stamp (0)")
	AiEvents.reset(ai)
	check(m.f32(AiEvents.TIMERS_4 + 8) == 0.0 and m.u32(mm) == 0 and m.s16(tm + 6) == 0 and m.u32(mm + AiEvents.MOVES_LAST) == 0,
		"reset: FUN_00242940")
	# regression: a memory without the frames-per-tick word steps 1.0 (MotionVM.tick, as the command VM's pad); before, the timers
	# read 0.0 there and never ran
	var m2 := EeMem.new()
	m2.alloc(P1, MotionVM.FIGHTER_SIZE)
	m2.alloc(P2, MotionVM.FIGHTER_SIZE)
	m2.alloc(MotionVM.g(AiVm.VSYNC), 4)
	var ai2 := AiBrain.new(MotionVM.new(m2))
	ai2.map_globals()
	ai2.set_fighters(P1, P2)
	for k in 2:
		var f: int = [P1, P2][k]
		m2.w8(f + AiThink.F_SIDE, k)
		m2.w32(f + AiThink.F_OPP, [P2, P1][k])
		m2.w16(f + AiThink.F_CH1_MOTION, 0xffff)
	m2.w32(P1 + AiThink.F_ATTACK, RECORDS)
	m2.w8(P1 + MotionVM.F_FLAGS + 0x23, 1)
	AiEvents.tick(ai2)
	check(not m2.has(MotionVM.g(MotionVM.G_TICK), 4) and m2.f32(tm) == 1.0, "tick: the step 1.0 without the tick word")


## A polygon of `key` in a bare memory with a position word at PLACE_AT.
const PLACE_AT := 0x1f20000


func _area(key: int) -> EeMem:
	var m := EeMem.new()
	m.alloc(PLACE_AT, 0x10)
	AiArea.build(m, key)
	return m


func _place(m: EeMem, x: float, y: float, z: float) -> void:
	m.wf(PLACE_AT, x)
	m.wf(PLACE_AT + 4, y)
	m.wf(PLACE_AT + 8, z)


## FUN_001fcc28 on stage 1's table (the square of half side 7, flags 0) and others: points, edges, angles, the default table.
func _area_build() -> void:
	var m := _area(1)
	var e1 := AiArea.AT + AiArea.EDGES + AiArea.EDGE_SIZE
	var e5 := AiArea.AT + AiArea.EDGES + 5 * AiArea.EDGE_SIZE
	check(m.u16(AiArea.AT + AiArea.COUNT) == 6 and m.s16(AiArea.AT + AiArea.KEY) == 1 and m.u32(AiArea.AT + AiArea.CENTRE) == 0,
		"area build: count, key, no centre")
	check(m.f32(AiArea.AT + AiArea.POINTS + 0x10) == 7.0 and m.f32(AiArea.AT + AiArea.POINTS + 0x18) == 7.0
		and m.f32(AiArea.AT + AiArea.POINTS + 0x1c) == 1.0 and m.f32(AiArea.AT + 0xc) == 1.0, "area build: point 1 (7, 0, 7, 1)")
	check(m.s16(e1 + AiArea.E_PREV) == 0 and m.s16(e1 + AiArea.E_POINT) == 1 and m.s16(e1 + AiArea.E_INDEX) == 1
		and m.u8(e1 + AiArea.E_FLAG) == 0 and m.u8(e1 + AiArea.E_PAST) == 0, "area build: edge 1's indices, flag and past")
	# the angles are the VU arc tangent's (FUN_00100c28, rounding toward zero): atan(7, 7) is one step under 1 / 8 turn
	# and atan(-7, 7) + 1 one step over 7 / 8
	check(m.f32(e1 + AiArea.E_START) == 0.0 and m.u32(e1 + AiArea.E_END) == 0x3dffffff and m.f32(e1 + AiArea.E_DIR + 8) == 7.0
		and m.f32(e1 + AiArea.E_INV) == EeMem.f(1.0 / 7.0), "area build: edge 1's span, direction and inverse length")
	check(m.u32(e5 + AiArea.E_START) == 0x3f600001 and m.f32(e5 + AiArea.E_END) == 1.0 and m.s16(AiArea.AT + AiArea.EDGES) == -1,
		"area build: the closing edge ends at 1 (an angle 0 past point 0), edge 0's previous point -1")
	check(_area(0x201).u8(e1 + AiArea.E_FLAG) == 1, "area build: stage 1's layout 2 has edges of flag 1")
	check(_area(0x1a).u16(AiArea.AT + AiArea.COUNT) == 19 and _area(0).u16(AiArea.AT + AiArea.COUNT) == 19,
		"area build: a key the switch does not list takes the default table (19 points)")
	check(_area(0x103).u16(AiArea.AT + AiArea.COUNT) == 16 and _area(0x109).u8(e1 + AiArea.E_FLAG) == 0
		and _area(9).u8(e1 + AiArea.E_FLAG) == 1, "area build: layouts 0x103 = stage 3's table, 0x109 its own")
	var d := _area(0xd)
	check(d.u8(e1 + AiArea.E_PAST) == 1 and d.u8(e1 + 4 * AiArea.EDGE_SIZE + AiArea.E_PAST) == 0,
		"area build: the centre's foot falls off stage 0xd's edge 1 (past 1), on its edge 5")
	var t := _machine()
	t.vm.m.w32(MotionVM.g(AiArea.G_STAGE), 9)
	t.vm.m.w32(MotionVM.g(AiArea.G_LAYOUT), 1)
	check(AiArea.key_of(t.vm) == 0x109, "area key: layout x 0x100 + stage id")


## FUN_001fd208 / FUN_001fd2d0 / FUN_001fd378 on stage 1 (flags 0), 1's layout 2 (flags 1) and stage 0xd (a past edge).
func _area_distance() -> void:
	var m := _area(1)
	var at := AiArea.AT + AiArea.EDGES
	m.wf(PLACE_AT + 0xc, 9.0)
	_place(m, 6.0, 0.0, 1.0)
	check(AiArea.edge_of(m, AiArea.angle(m, PLACE_AT)) == at + AiArea.EDGE_SIZE and AiArea.side(m, PLACE_AT) == 0,
		"area edge: a small positive angle takes edge 1, inside")
	check(AiArea.distance(m, PLACE_AT, PLACE_AT + 0xc) == StageAnim.chop(2.0 * -AiArea.THIRD) and m.f32(PLACE_AT + 0xc) == 1.0,
		"area distance: 1 from an edge of flag 0: (3 - 1) / -3, the distance written")
	_place(m, 6.0, 0.0, -1.0)
	check(AiArea.edge_of(m, AiArea.angle(m, PLACE_AT)) == at + 5 * AiArea.EDGE_SIZE,
		"area edge: a negative angle wraps to the last edge")
	_place(m, -6.0, 0.0, -1.0)
	check(AiArea.edge_of(m, AiArea.angle(m, PLACE_AT)) == at + 3 * AiArea.EDGE_SIZE,
		"area edge: from the last edge down to the one starting before the angle")
	_place(m, 0.0, 0.0, 0.0)
	check(AiArea.distance(m, PLACE_AT, PLACE_AT + 0xc) == 0.0 and m.f32(PLACE_AT + 0xc) == 7.0,
		"area distance: 0 from 3 m on, the distance still written")
	_place(m, 8.0, 0.0, 1.0)
	m.wf(PLACE_AT + 0xc, 9.0)
	check(AiArea.distance(m, PLACE_AT, PLACE_AT + 0xc) == -1.0 and m.f32(PLACE_AT + 0xc) == 9.0 and AiArea.side(m, PLACE_AT) == -1,
		"area distance: outside an edge of flag 0: -1, the distance left; side -1")
	var w := _area(0x201)
	w.wf(PLACE_AT + 0xc, 9.0)
	_place(w, 4.0, 0.0, 1.0)
	check(AiArea.distance(w, PLACE_AT, 0) == StageAnim.chop(2.0 * AiArea.THIRD),
		"area distance: 1 from an edge of flag 1 (half side 5): (3 - 1) / 3, positive")
	_place(w, 6.0, 0.0, 1.0)
	check(AiArea.distance(w, PLACE_AT, PLACE_AT + 0xc) == -2.0 and w.f32(PLACE_AT + 0xc) == 9.0 and AiArea.side(w, PLACE_AT) == 1,
		"area distance: outside an edge of flag 1: -2; side 1")
	var d := _area(0xd)
	_place(d, 10.0, 1.0, 0.0)
	var q := Vector3(10.0 - EeMem.f(10.714999), 1.0, 0.0)
	var v := AiArea.distance(d, PLACE_AT, PLACE_AT + 0xc)
	check(is_equal_approx(d.f32(PLACE_AT + 0xc), q.length()) and is_equal_approx(v, (3.0 - q.length()) * -AiArea.THIRD),
		"area distance: before a past edge's start, the 3D distance to its first point (height included)")
	_place(d, 10.0, 0.0, 0.3)
	AiArea.distance(d, PLACE_AT, PLACE_AT + 0xc)
	var p0 := Vector2(EeMem.f(10.714999), 0.0)
	var dir := Vector2(EeMem.f(12.193), EeMem.f(4.0909996)) - p0
	var line := absf(dir.cross(Vector2(10.0, 0.3) - p0)) / dir.length()
	check(is_equal_approx(d.f32(PLACE_AT + 0xc), line), "area distance: a past edge over its span: the distance to its line")


## FUN_00251210 (AiThink.area): the own and the opponent's values and distances; without a polygon a gap and the words kept.
func _area_think() -> void:
	var bare := AiThink.new(AiVm.new(AiBrain.new(MotionVM.new(EeMem.new()))))
	bare.area(AiBrain.brain(0))
	check(bare.ai.unknown.get("area polygon not built", 0) == 1, "area words: without the polygon a gap")
	var t := _machine()
	var real := AiThink.new(t.cmd)
	var m := t.m
	var b := AiBrain.brain(0)
	check(m.has(AiArea.AT, AiArea.SIZE) and m.u16(AiArea.AT + AiArea.COUNT) == 19,
		"area words: the set-up's full reset built the stage's polygon (stage 0: the default table)")
	m.w32(b + AiThink.B_AREA + 0xc, 0x12345678)
	AiArea.build(m, 1)
	m.wf(P1 + AiThink.F_PLACE, 6.0)
	m.wf(P1 + AiThink.F_PLACE + 8, 1.0)
	m.wf(P2 + AiThink.F_PLACE, 8.0)
	m.wf(P2 + AiThink.F_PLACE + 8, 1.0)
	real.area(b)
	check(m.f32(b + AiThink.B_AREA) == StageAnim.chop(2.0 * -AiArea.THIRD) and m.f32(b + AiThink.B_AREA + 8) == 1.0
		and m.f32(b + AiThink.B_AREA + 4) == -1.0 and m.u32(b + AiThink.B_AREA + 0xc) == 0x12345678,
		"area words: +0x18 / +0x20 the own fighter's, +0x1c the opponent's outside (-1), +0x24 kept")
