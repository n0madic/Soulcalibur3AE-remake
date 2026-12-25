extends SceneTree
## Tests of remake/engine/ko_replay.gd (KoReplay) and its phases in RoundFlow (docs/06 2 "The K.O. replay", B03 addresses).
##
##   godot --headless --path remake --script res://tests/test_ko_replay.gd
##
## Without assets: who records (FUN_001b1c48), the ring's lengths and wrap (FUN_001b1ef8 / FUN_001b2198 / FUN_001b2250), the
## state word (FUN_001b1d70), the matrix blend (FUN_001c9d90), the command stream (sc3_cmd_exec's mirror), the playback's frames,
## commands, draw flags and speed (FUN_001b2540), phase 3 -> 4 -> 5 under the freeze, the training's round end (phase 10 / the
## draw).  With the viewer's Mitsurugi (make import) a versus K.O. replays through the whole bout.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const ASSETS := "res://assets/"

var failures := 0
var holder: Node3D


func _initialize() -> void:
	_decide()
	_ring()
	_words()
	_lerp()
	_mirror()
	_stream()
	_lines()
	_playback()
	_phases()
	_replay_frame0()
	_standing()
	_replay_voice()
	_replay_end_stop()
	_result_voice()
	_probe_reset()
	_ring_return()
	_kept_midpoint()
	_training()
	if not ResourceLoader.exists(ASSETS + "fighter_0008.glb") or not ResourceLoader.exists(ASSETS + "motions_0608.glb"):
		print("K.O. replay bout skipped (no fighter_0008.glb / motions_0608.glb; run make import)")
		_done()
		return
	holder = Node3D.new()
	root.add_child(holder)
	process_frame.connect(_run, CONNECT_ONE_SHOT)       # the rigs' transforms need the scene tree running


func _run() -> void:
	_bout()
	_ring_return_bout()
	_done()


func _done() -> void:
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Two model-less fighters in a bout of `mode`.
func _pair(mode: int) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode)
	b.legs_on = false                                   # no skeleton for the leg IK
	return b


## Phase 4's presentation (FUN_001ac340, regression: not ported before 2026-11-23): the letterbox on every frame; frame 0's
## narrator line 0x10 + (rand & 1) only on the match's last replay (DAT_00419d0e set), without the result lock and without rule
## 0x5a on a side; frame 0 kills the effect tasks of the shared groups and both sides (FUN_00210690 with 0 / P1 / P2); frames
## 0 .. 3 set both faces up (FUN_001d3210).
func _replay_frame0() -> void:
	for c in [[1, false, false, RoundFlow.REPLAY_NARRATOR + 1], [0, false, false, -1], [1, true, false, -1], [1, false, true, -1]]:
		var b := _pair(0xd)
		var r := b.round
		var m := b.m
		var faces := []
		var cleared := []
		r.on_face_setup = func(f: int) -> void: faces.append(f)
		r.on_effects_clear = func(f: int) -> void: cleared.append(f)
		r.rand_int = func(_n: int) -> int: return 0x1235
		m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), c[0])
		if c[1]:                                         # rule 0x5a on P2's side
			BattleRules.add(b.vm, 1.0, 0, RoundFlow.RULE_NO_NARRATOR, 2)
			BattleRules.rebuild(b.vm)
		if c[2]:
			m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
		r.set_phase(4)
		r.step()
		var what := "match code %d, rule 0x5a %s, lock %s" % c.slice(0, 3)
		check(r.narrator == c[3], "%s: the narrator's line %d (%d)" % [what, c[3], r.narrator])
		check(r.letterbox and cleared == [0, P1, P2] and faces == [P1, P2], "%s: letterbox, effects of 0 / P1 / P2, faces" % what)
		if r.phase() == 4:
			for k in 4:
				r.step()
		check(faces.size() <= 2 * RoundFlow.REPLAY_FACE_FRAMES and cleared.size() == 3, "%s: faces on frames 0 .. 3 only" % what)
		b.dispose()
	var q := _pair(0xd)
	q.round.set_phase(5)
	q.round.step()
	check(not q.round.letterbox, "no letterbox outside phase 4")
	q.dispose()



## FUN_00211588 [B03] and its callers (regression: not ported before 2026-11-24): the aura's colour code of the Legend
## opponent's rank DAT_0041a1f0 on the computer's fighter alone; FUN_001e38a0 (`fighter_reset`) clears the side's effect groups,
## then restarts its standing effects; phase 4's frame 0, phase 0x1d's frame 0 and phase 5's draw (after its frame 0's own clears) clear and restart both; the
## replay's reset (KoReplay.find) is the round's.
func _standing() -> void:
	var b := _pair(0xd)
	var r := b.round
	var m := b.m
	m.w32(MotionVM.g(MotionVM.G_COMPUTER), P2)
	for c in [[0, -1], [1, 2], [2, 0x70], [3, 0x48], [4, 0x88], [5, -1]]:
		m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), c[0])
		check(r.aura_of(P2) == c[1] and r.aura_of(P1) == -1 and r.aura_of(0) == -1, "rank %d: the computer's aura %d" % c)
	var calls := []
	r.on_effects_clear = func(f: int) -> void: calls.append(["clear", f])
	r.on_standing = func(f: int) -> void: calls.append(["standing", f])
	check(r.replay.on_reset == Callable(r, &"fighter_reset"), "the replay resets through the round's fighter_reset")
	r.fighter_reset(P1)
	check(calls == [["clear", P1], ["standing", P1]], "fighter_reset: the side's clear, then its standing effects")
	calls.clear()
	r.standing(0)
	check(calls.is_empty(), "standing(0): nothing")
	var both := [["clear", 0], ["clear", P1], ["clear", P2], ["standing", P1], ["standing", P2]]
	r.set_phase(4)
	r.step()
	check(calls == both, "phase 4's frame 0: the three clears, then both standing: %s" % [calls])
	calls.clear()
	r.set_phase(RoundFlow.RING_RESTART)
	r.step()
	var restart := [["clear", P1], ["standing", P1], ["clear", P2], ["standing", P2]]
	check(calls == restart + both, "phase 0x1d's frame 0: each fighter's reset, then the clears and both standing: %s" % [calls])
	calls.clear()
	m.w8(MotionVM.g(RoundFlow.G_WINNER), 0xff)
	r.set_phase(5)
	r.step()
	check(calls == [["clear", 0]] + [["clear", P1], ["clear", P2]] + [["clear", P1], ["clear", P2], ["standing", P1], ["standing", P2]],
			"phase 5's draw: the frame 0's three clears, then each side's clear and both standing: %s" % [calls])
	b.dispose()


## A versus bout (mode 0xd) played to the frame before phase 4's frame 0, with a recorded replay and P1 knocked out (P2 wins), the
## match code DAT_00419d0e `code`.
func _to_replay(code: int) -> Bout:
	var b := _pair(0xd)
	var r := b.round
	b.set_humans([true, true])
	r.set_phase(1)
	var n := 0
	while r.phase() == 1 and n < 200:
		b.step(PackedInt32Array([0, 0]), [])
		_pose(b, n)
		b.world_step()
		n += 1
	for k in 30:
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
	b.m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), code)       # (phase 1's round set-up clears it)
	b.m.w32(P1 + RoundFlow.RESULT, 1)
	b.m.wf(P1 + RoundFlow.LIFE, 0.0)
	n = 0
	while r.phase() != 4 and n < 400:
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
		n += 1
	return b


## The replay's narrator task after its line (FUN_001b29f0; regression: its second sound was not ported before 2026-11-23): once
## the narrator's channel is free in phase 4 it asks entry 1 of the winner's own bank (CHAR chunk 2, the winner's slot) once,
## at the first frame after the channel's last busy one; with no channel hook one frame after the start; never when the
## narrator task was not started (match code 0) or when the phase ends first.
func _replay_voice() -> void:
	for c in [[1, 3, 4, "busy for 3 frames"], [1, 0, 1, "free at once"], [0, 3, -1, "no match code: no task"]]:
		var b := _to_replay(c[0])
		var r := b.round
		var left := [c[1]]
		r.narrator_busy = func() -> bool:
			left[0] -= 1
			return left[0] >= 0
		var seen := []
		for k in 12:
			b.step(PackedInt32Array([0, 0]), [])
			b.world_step()
			if r.own_sound.x >= 0:
				seen.append([b.vm.gs32(RoundFlow.G_PHASE_TIME), r.own_sound.x, r.own_sound.y])
		check(r.phase() == 4, "%s: still in phase 4 (%d)" % [c[3], r.phase()])
		check(seen == ([[c[2], 1, RoundFlow.REPLAY_VOICE_ENTRY]] if c[2] > 0 else []),
				"%s: the winner's (P2, slot 1) entry 1 sounds once at the frame %d (%s)" % [c[3], c[2], seen])
		check(not r.replay_task, "%s: the task has ended or never ran" % c[3])
		b.dispose()
	var q := _to_replay(1)                                # no channel hook (no audio): one frame after the start
	var heard := []
	for k in 4:
		q.step(PackedInt32Array([0, 0]), [])
		q.world_step()
		heard.append(q.round.own_sound.x)
	check(heard == [-1, 1, -1, -1], "no channel hook: frame 1 (%s)" % [heard])
	q.dispose()
	var e := _to_replay(1)                                # the phase ends while the channel still plays: silent end
	e.round.narrator_busy = func() -> bool: return true
	for k in 3:
		e.step(PackedInt32Array([0, 0]), [])
		e.world_step()
	e.round.set_phase(5)
	var late := false
	for k in 4:
		e.step(PackedInt32Array([0, 0]), [])
		e.world_step()
		late = late or e.round.own_sound.x >= 0
	check(not late and not e.round.replay_task, "the phase ends first: the task ends without its sound")
	e.dispose()


## The replay's end (regression: the sounds played on past it): the frame that leaves phase 4 for phase 5 asks the host to stop
## its sounds (FUN_0027ce18, FUN_0027cd98 for both sides) and keys on the system sound 0x35 (FUN_0027ce18 -> FUN_0027ca38; regression:
## not keyed before 2026-11-23), and that frame only.
func _replay_end_stop() -> void:
	var b := _to_replay(1)
	var r := b.round
	var stops := []
	var n := [0]
	r.on_system_sounds = func() -> void: stops.append([n[0], "system"])
	r.on_side_sounds = func(f: int) -> void: stops.append([n[0], r.fighters.find(f)])
	while r.phase() == 4 and n[0] < 2000:
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
		n[0] += 1
	var last: int = n[0] - 1
	check(r.phase() == 5 and stops == [[last, "system"], [last, 0], [last, 1]] and r.keyons.is_empty(),
			"the replay's last frame (%d) stops the system's and both sides' sounds, its own dummy 0x35 with them, then phase 5 (%s)" % [last, stops])
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()
	check(stops.size() == 3 and not r.system_ids().has(RoundFlow.REPLAY_END_SOUND),
			"the next frame does not (phase 5's frame 0: the result task's own sound only, %s)" % [r.system_ids()])
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)     # FUN_0027ca38's own gate: the result lock DAT_00419d4c
	r.keyons.clear()
	r.key_system(RoundFlow.REPLAY_END_SOUND)
	check(r.keyons.is_empty(), "no system sound under the result lock")
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 0)
	r.key_system(RoundFlow.REPLAY_END_SOUND, 3)
	r.key_system(SoundSE.SYSTEM_IDS)
	check(r.keyons == [Vector3i(RoundFlow.KEY_SYSTEM, RoundFlow.REPLAY_END_SOUND, 3)],
			"... one with its delay without it, none from id 0x36 (%s)" % [r.keyons])
	b.dispose()


## Phase 5's result task (FUN_001f6d10 -> FUN_001f8260 -> FUN_001f67f8; regression: not ported before 2026-11-23): entry 0
## of the winner's own bank once, at phase 5's frame 0, with DAT_00419d13 set (the battle start's copy of DAT_00419d12: two
## players or none, or a mode of Bout.NO_HUMAN_MODES); nothing in an attract bout, under the result lock, in Legend (0x1b) or
## mode 0x15, without the copy, or after a draw code (10 .. 12) unless the match code 0xe / 0x13 / 0x14 names a winner (the
## DRAW letters' system sound 0x1a instead).
func _result_voice() -> void:
	var none := RoundFlow.NO_OWN_SOUND
	var win := RoundFlow.RESULT_WIN_SOUND
	var lose := RoundFlow.RESULT_LOSE_SOUND
	var draw := BattleText.DRAW_SOUND                  # the DRAW letters' (FUN_001f78b8; regression: not keyed before 2026-11-24)
	var two := [true, true]
	var p1 := [true, false]
	var cases := [   # [mode, DAT_00419d13, DAT_00419d1c, DAT_00419d4c, result, match code, winner side, the request, what,
		# the system sound (FUN_0027ca38 from the init; regression: 0x16 / 0x17 were not keyed before 2026-11-23), the sides]
		[0xd, 1, 0, 0, 1, 0, 1, Vector2i(1, 0), "versus, P2 won", -1, two],
		[0xd, 1, 0, 0, 3, 1, 0, Vector2i(0, 0), "versus, P1 won the match by a ring out", -1, two],
		[1, 1, 0, 0, 1, 0, 1, Vector2i(1, 0), "mode 1 with the copy set", -1, two],
		[0xd, 0, 0, 0, 1, 0, 1, none, "one player at the battle's start, no human pointer: YOU LOSE", lose, two],
		[1, 0, 0, 0, 1, 0, 0, none, "mode 1, the human P1 won: YOU WIN", win, p1],
		[1, 0, 0, 0, 1, 0, 1, none, "mode 1, the computer won: YOU LOSE", lose, p1],
		[RoundFlow.MODE_RESULT_SIDES, 1, 0, 0, 1, 0, 1, none, "mode 0x15, a player's side won: YOU WIN", win, two],
		[RoundFlow.MODE_RESULT_SIDES, 1, 0, 0, 1, 0, 1, none, "mode 0x15, the computer's side won: YOU LOSE", lose, p1],
		[0xd, 1, 1, 0, 1, 0, 1, none, "an attract bout", -1, two],
		[0xd, 1, 0, 1, 1, 0, 1, none, "the result lock", -1, two],
		[RoundFlow.MODE_LEGEND, 1, 0, 0, 1, 0, 1, none, "Legend", -1, two],
		[0xd, 1, 0, 0, 0xa, 0, 1, none, "a double K.O.: the draw text", draw, two],
		[0xd, 1, 0, 0, 0xc, 0, -1, none, "a draw", draw, two],
		[0xd, 1, 0, 0, 0xb, 0xe, 0, Vector2i(0, 0), "a draw code with match code 0xe and a winner", -1, two],
		[0xd, 1, 0, 0, 0xc, 0x14, -1, none, "match code 0x14 without a winner", draw, two],
		[0xd, 1, 0, 0, 1, 0, -1, none, "no winner side", -1, two],
	]
	for c in cases:
		var b := _pair(c[0])
		var r := b.round
		var m := b.m
		b.set_humans(c[10])
		m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN_START), c[1])
		m.w8(MotionVM.g(RoundFlow.G_SPECIAL), c[2])
		m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), c[3])
		m.w16(MotionVM.g(RoundFlow.G_RESULT), c[4])
		m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), c[5])
		m.w8(MotionVM.g(RoundFlow.G_WINNER), c[6] & 0xff)
		r.set_phase(5)
		var seen := []
		var sys := []
		for k in 4:
			b.step(PackedInt32Array([0, 0]), [])
			b.world_step()
			if r.own_sound != none:
				seen.append([b.vm.gs32(RoundFlow.G_PHASE_TIME), r.own_sound])
			for id in r.system_ids():
				sys.append([b.vm.gs32(RoundFlow.G_PHASE_TIME), id])
		check(seen == ([[0, c[7]]] if c[7] != none else []), "%s: %s at phase 5's frame 0 (%s)" % [c[8], c[7], seen])
		check(sys == ([[0, c[9]]] if c[9] >= 0 else []), "%s: system sound %d at phase 5's frame 0 (%s)" % [c[8], c[9], sys])
		b.dispose()
	# The battle start copies DAT_00419d12 as the sides left it (mode 1: 0 with one player; in 0xd, one of Bout.NO_HUMAN_MODES,
	# it is 1 with one player too).
	var s := _pair(1)
	for h in [[true, false], [true, true], [false, false]]:
		s.set_humans(h)
		s.battle_start()
		var copy := s.vm.gs8(RoundFlow.G_NO_HUMAN_START)
		check(copy == s.vm.gs8(RoundFlow.G_NO_HUMAN) and copy == int(h[0] == h[1]), "the battle start copies DAT_00419d12 (%s: %d)" % [h, copy])
	s.set_humans([true, false])                           # the sides change after the start (the versus match end): the copy stays
	check(s.vm.gs8(RoundFlow.G_NO_HUMAN_START) == 1, "the copy keeps the battle's start")
	s.dispose()


## FUN_001be8a0 -> FUN_001bbf20 (regression: neither the fighter's put FUN_001e3670 nor the K.O. replay's frame 0 cleared the
## stage push's probe state, and the water splash flag was a byte at + side that nothing cleared, so a fighter splashed once a
## bout; the game keeps a s32 at + 4 side): the words the A10 code zeroes for slot 1 (absolute addresses from its listing), and
## no other word of the block; the replay's frame 0 clears both sides.
func _probe_reset() -> void:
	const LO := 0x425df0
	const HI := 0x426a50
	const MARK := 0x5a5a5a5a
	var side1 := PackedInt32Array()                       # FUN_001bbf20(0x425df0, 1)
	for a in range(LO + 0x310, LO + 0x620, 4):            # the last points, 0x31 vec4
		side1.append(a)
	for a in range(0x426518 + 0xc4, 0x426518 + 0x188, 4): # contacts
		side1.append(a)
	for a in range(0x4266a0 + 0xc4, 0x4266a0 + 0x188, 4): # ring-out marks
		side1.append(a)
	for a in [0x426420, 0x426424, 0x426428, 0x42642c, 0x42697c, 0x426984, 0x42698c, 0x426994, 0x42699c, 0x4269e4, 0x4269ec,
			0x4269dc, 0x4269fc, 0x426a4c]:
		side1.append(a)
	var shared := PackedInt32Array(range(0x4264d0, 0x426510, 4) + range(0x4269b0, 0x4269d0, 4))
	var fill := func(m: EeMem) -> void:
		for a in range(LO, HI, 4):
			m.w32(MotionVM.g(a), MARK)
	var cleared := func(m: EeMem) -> PackedInt32Array:
		var out := PackedInt32Array()
		for a in range(LO, HI, 4):
			if m.u32(MotionVM.g(a)) != MARK:
				out.append(a)
		return out
	var b := _pair(0xd)
	var m := b.m
	StagePush.new(b.vm).statics(true)
	fill.call(m)
	FighterMotion.put(m, P2, Vector3(0.5, 0.0, 0.5), 0.0)
	var want := side1 + shared
	want.sort()
	var got: PackedInt32Array = cleared.call(m)
	check(got == want, "put (P2): slot 1's probe words and the shared blocks cleared, nothing else (%d of %d words)"
			% [got.size(), want.size()])
	check(StagePush.splash_word(1) == MotionVM.g(0x426a4c) and m.u32(StagePush.splash_word(0)) == MARK,
			"the splash flag: a word at + 4 side, side 0's kept")
	fill.call(m)
	b.round.set_phase(4)
	b.round.step()
	got = cleared.call(m)
	check(got.size() == 2 * side1.size() + shared.size() and m.u32(MotionVM.g(LO)) == 0 and m.u32(MotionVM.g(0x426510)) == MARK,
			"the replay's frame 0 clears both sides (%d words), the push counts stay" % got.size())
	# Regression: a slot of 2 or more skipped the shared blocks too; FUN_001bbf20 clears them whatever the slot.
	m.w8(P2 + MotionVM.F_SLOT, 0xff)
	fill.call(m)
	FighterMotion.put(m, P2, Vector3(0.5, 0.0, 0.5), 0.0)
	got = cleared.call(m)
	check(got == shared, "put with slot 0xff: the shared blocks alone (%d of %d words)" % [got.size(), shared.size()])
	b.dispose()


## Phases 0x1c / 0x1d (regression: a rung-out Night Terror's result 8 was logged and the round hung in the fight phase):
## Night Terror (P2, id 0x27) placed 6 m out along his direction facing the centre, the opponent 5 m on the other side (on every
## frame of the phase), his motion 0x1000, the opponent's stance, no result, the HUD off; his value 0x28 = 1 ends the return (cleared, HUD on, phase
## 0x1d), which shows both and gives the fight back at its frame 50.  The round stays undecided.
func _ring_return() -> void:
	var b := _pair(1)
	var r := b.round
	var m := b.m
	var placed := []
	var stops := []
	r.on_system_sounds = func() -> void: stops.append("system")
	r.on_side_sounds = func(f: int) -> void: stops.append(r.fighters.find(f))
	r.place = func(n: int, mid: Vector2) -> void: placed.append([n, mid])
	m.wf(MotionVM.g(WorldStep.G_MID), 0.5)               # the world step's midpoint of the ring-out
	m.wf(MotionVM.g(WorldStep.G_MID) + 8, 0.25)
	m.w16(P2 + 0x2320, RoundFlow.RING_FIGHTER)
	FighterMotion.put(m, P2, Vector3(3.0, -2.0, 4.0), 0.0)      # outside the ring, 5 m out
	m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	m.w32(MotionVM.g(RoundFlow.G_ROUND), 1)
	r.set_phase(2)
	m.w32(P2 + RoundFlow.RESULT, RoundFlow.RING_RESULT)
	r.step()
	check(r.phase() == RoundFlow.RING_RETURN and b.vm.gs16(RoundFlow.G_RESULT) == 0, "result 8: phase 0x1c, no round result")
	r.step()
	var p2 := Vector3(m.f32(P2 + MotionVM.F_POS), m.f32(P2 + MotionVM.F_POS + 4), m.f32(P2 + MotionVM.F_POS + 8))
	var p1 := Vector3(m.f32(P1 + MotionVM.F_POS), m.f32(P1 + MotionVM.F_POS + 4), m.f32(P1 + MotionVM.F_POS + 8))
	check(p2.is_equal_approx(Vector3(3.6, 0.0, 4.8)) and p1.is_equal_approx(Vector3(-3.0, 0.0, -4.0)),
			"frame 0: Night Terror 6 m out on his side, the opponent 5 m on the other (%s, %s)" % [p2, p1])
	var face := FightStart.atan2_turns(-3.0, -4.0)
	check(is_equal_approx(m.f32(P2 + MotionVM.F_FACING), MotionQuery.wrap_turn(face))
			and is_equal_approx(m.f32(P1 + MotionVM.F_FACING), MotionQuery.wrap_turn(face + 0.5)), "each faces the other")
	check(m.s16(MotionVM.ch(P2, 0) + 2) & 0xffff == 0x1000 and m.s16(MotionVM.ch(P1, 0) + 2) == 0
			and m.s32(P2 + RoundFlow.RESULT) == 0 and m.s16(MotionVM.g(RoundFlow.G_HUD)) == 0 and r.ring_fighter == P2,
			"his motion 0x1000, the opponent's stance, the results cleared, the HUD off")
	# regression: FUN_001aa100 places both on every frame of the phase, not on frame 0 alone (the port let his clip 0x102f,
	# which starts 2.2 m under the floor, carry him into the void)
	FighterMotion.put(m, P2, Vector3(1.0, -2.2, 2.0), 0.1)
	FighterMotion.put(m, P1, Vector3(1.0, 0.0, 1.0), 0.3)
	r.step()
	p2 = Vector3(m.f32(P2 + MotionVM.F_POS), m.f32(P2 + MotionVM.F_POS + 4), m.f32(P2 + MotionVM.F_POS + 8))
	p1 = Vector3(m.f32(P1 + MotionVM.F_POS), m.f32(P1 + MotionVM.F_POS + 4), m.f32(P1 + MotionVM.F_POS + 8))
	face = FightStart.atan2_turns(-1.0, -2.0)
	var ray := Vector3(1.0, 0.0, 2.0).normalized()
	check(p2.is_equal_approx(ray * 6.0) and p1.is_equal_approx(ray * -5.0)
			and is_equal_approx(m.f32(P2 + MotionVM.F_FACING), MotionQuery.wrap_turn(face))
			and is_equal_approx(m.f32(P1 + MotionVM.F_FACING), MotionQuery.wrap_turn(face + 0.5)),
			"every frame: back on his ray 6 m out at y 0, the opponent 5 m opposite, facing each other (%s, %s)" % [p2, p1])
	for k in 4:
		r.step()
	check(r.phase() == RoundFlow.RING_RETURN and stops.is_empty(), "waits for his value 0x28 (%s)" % [stops])
	m.w16(P2 + RoundFlow.RETURN_DONE, 1)
	r.step()
	check(stops == [0, 1], "its last frame stops both sides' sounds (%s)" % [stops])
	check(r.phase() == RoundFlow.RING_RESTART and m.u16(P2 + RoundFlow.RETURN_DONE) == 0
			and m.s16(MotionVM.g(RoundFlow.G_HUD)) == 1 and placed == [[1, Vector2(0.5, 0.25)]],
			"value 0x28 = 1: placed for round 1, the value cleared, the HUD on, phase 0x1d")
	for show in [RoundFlow.F_SHOWN, RoundFlow.F_WEAPON_SHOWN]:
		m.w32(P1 + show, 0)
	r.keyons.clear()
	r.step()
	check(r.system_ids() == [RoundFlow.RESTART_SOUND], "phase 0x1d's frame 0 asks the system sound 0xe (%s)" % [r.system_ids()])
	check(m.s32(P1 + RoundFlow.F_SHOWN) == 1 and placed.size() == 2 and placed[1] == [RoundFlow.RESTART_ROUND, Vector2(0.5, 0.25)],
			"phase 0x1d's frame 0: shown, placed as round 2 around the midpoint phase 0x1c kept")
	var n := 0
	while r.phase() == RoundFlow.RING_RESTART and n < 100:
		r.step()
		n += 1
	check(r.phase() == 2 and n == RoundFlow.RESTART_HOLD and r.ring_fighter == 0, "the fight again at frame 50 (%d)" % n)
	check(not b.vm.unknown.has("ring out in state 0x27 (phase 0x1c)"), "no port gap logged")
	b.dispose()


## The midpoint every placement after round 1 stands around is the one phase 3's frame 0 keeps (sc3_phase3_round_end, DAT_0041a640 /
## 0x41a648 -> 0x41a650 / 0x41a658 [A10]; phase 0x1c's frame 0 too).  Regression: the port took the fighters' places at the
## moment of the placement: after the victory scene (which had moved them), at the end of Night Terror's return (6 and 5 m out),
## and in the victory scene itself.  The decision has counted the round by then, so the scene stands as the next round does, after
## round 1 too (C capture ai_standard2.json: phase 5's and round 2's frame 0 have the same places).
func _kept_midpoint() -> void:
	for won in [1, 2]:                                   # the round that was fought
		var b := _pair(0xd)
		var r := b.round
		var m := b.m
		var placed := []
		r.place = func(n: int, mid: Vector2) -> void: placed.append([n, mid])
		m.w32(MotionVM.g(RoundFlow.G_ROUND), won)
		m.w16(MotionVM.g(MotionVM.G_MODE), BattleLoad.PROFILE_RUN)
		for k in 3:
			m.wf(MotionVM.g(WorldStep.G_MID) + 4 * k, [1.5, 0.9, -2.5][k])
		b.set_match(40, 9)
		r.set_phase(2)
		m.w32(P2 + RoundFlow.RESULT, 1)
		r.decide()
		check(r.phase() == 3 and b.vm.gs32(RoundFlow.G_ROUND) == won + 1, "the decision counts the round")
		m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
		r.round_end()
		check(Vector2(m.f32(MotionVM.g(RoundFlow.G_KEPT_MID)), m.f32(MotionVM.g(RoundFlow.G_KEPT_MID) + 8)) == Vector2(1.5, -2.5),
				"phase 3's frame 0 keeps the midpoint")
		for k in 3:                                       # the world runs on: the fighters go elsewhere
			m.wf(MotionVM.g(WorldStep.G_MID) + 4 * k, 7.0)
		m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 1)
		r.round_end()
		r.victory_scene(0, 0)
		check(placed == [[won + 1, Vector2(1.5, -2.5)]], "the victory scene stands as round %d around it (%s)" % [won + 1, placed])
		FighterMotion.put(m, P1, Vector3(4.0, 0.0, 4.0), 0.0)
		r.set_phase(RoundFlow.NEXT_ROUND)
		r.step()
		check(placed.size() == 2 and placed[1] == [won + 1, Vector2(1.5, -2.5)], "the next round too (%s)" % [placed])
		b.dispose()


## Each side's next matrix array written with slot s at x = side + s / 100 and its frame number `n` in y (Bout.step's pose
## step and pose write).
func _pose(b: Bout, n: int) -> void:
	for k in 2:
		var x0 := float(k)
		b.vm.next_array(b.sides[k].f)                    # the pose step's turn of the arrays (FUN_001df400)
		b.sides[k].write_arrays(func(s: int) -> Transform3D: return Transform3D(Basis(), Vector3(x0 + s / 100.0, n, 0.0)))


func _decide() -> void:
	var b := _pair(0xd)
	var r := b.round.replay
	check(r.decide(), "versus records")
	for mode in [2, 3, 0x19]:
		b.set_mode(mode)
		check(r.decide(), "mode 0x%x records" % mode)
	for mode in [9, 0x1a, 0x1b]:
		b.set_mode(mode)
		check(not r.decide(), "mode 0x%x records nothing" % mode)
	b.set_mode(0xd, 2)
	check(not r.decide(), "an attract bout (kind 2) records nothing")
	b.set_mode(1)
	check(r.decide(), "Standard records")
	for boss in KoReplay.BOSSES:
		b.m.w16(P2 + 0x2320, boss)
		check(not r.decide(), "but not against 0x%x" % boss)
	b.m.w16(P2 + 0x2320, 1)
	b.m.w8(MotionVM.g(KoReplay.G_DEMO), 1)
	check(not r.decide(), "nor in the attract's Standard demo")
	b.m.w8(MotionVM.g(KoReplay.G_DEMO), 0)
	b.set_mode(8)
	b.round.set_phase(3)
	check(not r.decide(), "mode 8 not in phase 3")
	b.round.set_phase(2)
	check(r.decide(), "mode 8 elsewhere")
	b.dispose()


func _ring() -> void:
	var b := _pair(0xd)
	var r := b.round.replay
	check(r.find() == 0, "nothing recorded, nothing to play")
	check(r.start() and r.state() == KoReplay.RECORDING, "start: state 1")
	for n in 10:
		_pose(b, n)
		r.record()
	check(r.count == 10 and r.head == 10, "ten frames (%d, %d)" % [r.count, r.head])
	b.m.w16(MotionVM.g(RoundFlow.G_PAUSED), 1)
	check(not r.record() and r.count == 10, "the paused clock records nothing")
	b.m.w16(MotionVM.g(RoundFlow.G_PAUSED), 0)
	_pose(b, 10)
	check(r.stop() and r.state() == KoReplay.STOPPED and r.count == 10 and r.head == 10, "stop: frame 10 in place, state 2")
	check(not r.record(), "no recording once stopped")
	check(r.find() == 9 and int(r.index) == 1 and r.state() == KoReplay.PLAYING, "find: 9 frames from frame 1 (%d)" % int(r.index))
	check(r.ring[10].poses[0][10] == 10.0, "the stopped frame is the last one played (y %f)" % r.ring[10].poses[0][10])
	r.start()
	for n in 600:
		r.record()
	r.stop()
	check(r.head == 600 % KoReplay.FRAMES and r.count == 600, "the ring wraps (%d)" % r.head)
	check(r.find() == KoReplay.FRAMES - 1 and int(r.index) == 121, "at most 479 frames, from the oldest kept (%d)" % int(r.index))
	b.set_mode(9)
	r.start()
	check(r.state() == KoReplay.OFF and r.find() == 0, "a battle that records nothing starts nothing")
	b.dispose()


func _words() -> void:
	var b := _pair(0xd)
	var r := b.round.replay
	var vm := b.vm
	var m := b.m
	m.w16(P1 + KoReplay.STATE_WORD, 0x80f3)              # 0xe0 of it is not kept
	m.w32(P1 + KoReplay.STATE_LEVEL, 0xb)
	vm.set_flag(P1, 0x16, 1, 0xf)
	vm.set_value(P1, 0x13, 5, 0xf)
	vm.set_flag(P1, 0x32, 1, 0xf)
	vm.set_value(P1, 4, 2, 0xf)
	var w := r.state_word(P1)
	check(w == 0x13 | 0x20 | (0xb << 9) | (1 << 13) | (5 << 6) | (1 << 14) | 0x8000, "the packed word 0x%x" % w)
	r.restore_word(P2, w)
	check(m.u16(P2 + KoReplay.STATE_WORD) == 0x8013 and m.s32(P2 + KoReplay.STATE_LEVEL) == 0xb, "+0x3b80 and the level back")
	check(m.u8(P2 + MotionVM.F_FLAGS + 0x16) == 1 and m.u8(P2 + MotionVM.F_FLAGS + 0x32) == 1, "the flags 0x16 / 0x32 back")
	check(m.s16(P2 + MotionVM.F_VALUES + 2 * 0x13) == 5 and m.s16(P2 + MotionVM.F_VALUES + 2 * 4) == 2, "the values 0x13 / 4 back")
	vm.set_value(P1, 4, 3, 0xf)
	r.restore_word(P2, r.state_word(P1))
	check(m.s16(P2 + MotionVM.F_VALUES + 2 * 4) == 0, "value 4 is only 2 or 0")
	b.dispose()


func _lerp() -> void:
	var a := Transform3D(Basis(), Vector3(0, 0, 0))
	var c := Transform3D(Basis(Vector3.UP, TAU / 4).scaled(Vector3(2, 2, 2)), Vector3(2, 4, 6))
	check(KoReplay.lerp_matrix(a, c, 0.0) == a, "t 0 is a")
	check(KoReplay.lerp_matrix(a, c, 1.0).is_equal_approx(c), "t 1 is b")
	var h := KoReplay.lerp_matrix(a, c, 0.5)
	check(h.origin.is_equal_approx(Vector3(1, 2, 3)), "the origin linear")
	check(is_equal_approx(h.basis.x.length(), 1.5) and is_equal_approx(h.basis.get_rotation_quaternion().get_angle(), TAU / 8),
			"the scale linear, the rotation half way (%f, %f)" % [h.basis.x.length(), h.basis.get_rotation_quaternion().get_angle()])
	var flat := Transform3D(Basis(Vector3.ZERO, Vector3.UP, Vector3.BACK), Vector3.ZERO)
	var d := KoReplay.lerp_matrix(flat, Transform3D(), 0.5)
	check(d.basis.x.is_equal_approx(Vector3(0.5, 0, 0)), "a degenerate row lerps the rows (%s)" % d.basis.x)


## sc3_cmd_exec mirrors the listed commands while recording (state 1) alone.
func _mirror() -> void:
	check(KoReplay.MIRRORED.has(2000) and KoReplay.MIRRORED.has(1000) and not KoReplay.MIRRORED.has(2002)
			and not KoReplay.MIRRORED.has(36), "the mirrored ids")
	var b := _pair(0xd)
	var r := b.round.replay
	var args := PackedInt32Array([1000, 3, 4])
	MotionCmd.exec(b.vm, P1, 3, args)
	check(r.pending.is_empty(), "nothing while idle")
	r.start()
	MotionCmd.exec(b.vm, P2, 3, args)
	MotionCmd.exec(b.vm, P2, 1, PackedInt32Array([36]))
	check(r.pending.size() == 1 and r.pending[0][0] == KoReplay.EV_COMMAND and r.pending[0][1] == 1 and r.pending[0][2] == args,
			"a mirrored command of side 1 (%s)" % [r.pending])
	r.record()
	check(r.pending.is_empty() and r.ring[0].events.size() == 1, "the frame takes the stream")
	b.dispose()


## The replay's event stream (FUN_00218d48 / FUN_00218ed0, docs/06 2 "The replay's event stream"; [C code]): command 2000's
## sound state (type 2) and 2018's flag 0x33 / value 9 (type 4) before their mirrored commands, the quantized records of a
## crack, a break and a voice line, the host's late record into the frame recorded last, and the playback of a frame's
## stream in order on reaching it: types 2 / 3 / 4 restored here, 1 / 5 / 6 / 7 to on_event; on_restored each frame and
## FUN_001b2518's weapon word after the stream.
func _stream() -> void:
	var b := _pair(0xd)
	var r := b.round.replay
	var vm := b.vm
	var m := b.m
	r.start()
	r.late_event([KoReplay.EV_DUST, 0, 0, 0])
	check(r.pending.size() == 1 and r.ring[0] == null, "a late record before a frame waits for it")
	r.pending.clear()
	for f in [P1, P2]:
		m.w16(f + MotionVM.F_VALUES + 2 * 4, 2 if f == P1 else 0)
	for n in 10:
		_pose(b, n)
		if n == 5:
			m.w32(P1 + HitSparks.F_HIT_CLASS, 3)
			m.w8(P2 + MotionVM.F_FLAGS + 0x1c, 1)
			m.w32(P2 + 0x3b6c, 0x25)
			m.w32(P2 + 0x3b68, 7)
			MotionCmd.exec(vm, P1, 2, PackedInt32Array([2000, 0x30]))
			m.w8(P2 + MotionVM.F_FLAGS + 0x33, 1)
			m.w16(P2 + MotionVM.F_VALUES + 2 * 9, 0x45)
			MotionCmd.exec(vm, P2, 5, PackedInt32Array([2018, 1, 2, 3, 4]))
			r.event(KoReplay.crack_record(7, 1.0, 0x11))
			r.event(KoReplay.break_record(3, Vector3(1.5, -0.25, 40.0)))
			r.event([KoReplay.EV_DUST, 1, 1, 10])
			r.event([KoReplay.EV_SPARKS, 2, 0, 5, 0x31])
			var pd := r.pending
			check(pd.size() == 8 and pd[0] == [KoReplay.EV_SOUND_STATE, 0, 1, 1, 5, 7] and pd[1][0] == KoReplay.EV_COMMAND
					and pd[2] == [KoReplay.EV_FLAGS, 1, 1, 5] and pd[3][0] == KoReplay.EV_COMMAND, "2000 / 2018: their state, then the command (%s)" % [pd.slice(0, 4)])
			check(pd[4] == [KoReplay.EV_CRACK, 7, 1000, 0x11] and pd[5][2] == Vector3i(1534, -255, 40920 - 0x10000),
					"the crack's value x 1000, the break's point x 1023 as s16 (%s)" % [pd[5]])
		r.record()
		if n == 5:
			r.voice(1, 0x13, 0x105, 1.0436)
			check(r.ring[5].events.size() == 9 and r.ring[5].events[8] == [KoReplay.EV_VOICE, 1, 3, 5, 1043]
					and r.voices[1] == [0x13, 0x105, 1.0436], "the voice line: into frame 5, sub-bank nibble, entry byte, pitch x 1000")
	r.stop()
	r.find()
	m.w32(P1 + HitSparks.F_HIT_CLASS, 1)
	m.w8(P2 + MotionVM.F_FLAGS + 0x1c, 0)
	m.w32(P2 + 0x3b6c, 0)
	m.w32(P2 + 0x3b68, 0)
	m.w8(P2 + MotionVM.F_FLAGS + 0x33, 0)
	m.w16(P2 + MotionVM.F_VALUES + 2 * 9, 0)
	r.voices = [[-1, -1, 1.0], [-1, -1, 1.0]]
	var host := []
	var restored := [0]
	var cmds := []
	r.on_event = func(e: Array) -> void: host.append(e)
	r.on_restored = func() -> void: restored[0] += 1
	vm.on_effect = func(_f: int, id: int, _a: PackedInt32Array) -> void: cmds.append(id)
	var steps := 0
	while r.index < 5.0 and steps < 20:
		check(host.is_empty() or r.index >= 4.0, "nothing before frame 5's stream")
		r.play_step(false, Vector3(100, 0, 100))
		steps += 1
	check(restored[0] == steps, "on_restored every frame (%d of %d)" % [restored[0], steps])
	check(m.s32(P1 + HitSparks.F_HIT_CLASS) == 2 and m.u8(P2 + MotionVM.F_FLAGS + 0x1c) == 1 and m.s32(P2 + 0x3b6c) == 5
			and m.s32(P2 + 0x3b68) == 7, "type 2: the class 2, the opponent's flag 0x1c and nibbles")
	check(m.u8(P2 + MotionVM.F_FLAGS + 0x33) == 1 and m.s16(P2 + MotionVM.F_VALUES + 2 * 9) == 5, "type 4: flag 0x33 and value 9 & 0x3f")
	check(r.voices[1] == [3, 5, 1.043] and r.voices[0] == [-1, -1, 1.0], "type 3: the side's voice state, quantized (%s)" % [r.voices])
	check(cmds.has(2000) and cmds.has(2018), "the mirrored commands again (%s)" % [cmds])
	check(host.size() == 4 and host[0][0] == KoReplay.EV_CRACK and host[1][0] == KoReplay.EV_BREAK and host[2][0] == KoReplay.EV_DUST
			and host[3][0] == KoReplay.EV_SPARKS, "types 6, 7, 5, 1 to the host in order (%s)" % [host])
	check(is_equal_approx(KoReplay.crack_value(host[0]), 1.0) and KoReplay.break_point(host[1]).is_equal_approx(
			Vector3(1534.0 / 1023.0, -255.0 / 1023.0, -24616.0 / 1023.0)), "the crack's value and the break's point (%s)"
			% KoReplay.break_point(host[1]))
	var w1 := m.u32(P1 + KoReplay.WEAPON_OBJECT)
	var w2 := m.u32(P2 + KoReplay.WEAPON_OBJECT)
	check(m.u16(w1 + 0x6a) == KoReplay.WEAPON_HELD and m.u16(w2 + 0x6a) == 0, "FUN_001b2518: +0x6a 0x10 while value 4 is 2")
	var n := host.size()
	r.play_step(false, Vector3(100, 0, 100))
	check(host.size() == n or int(r.index) != 4, "a frame's stream once")
	b.dispose()
	var c := _pair(0xd)                                   # the bout's own hooks: the walls, the dust, the restored matrices
	c.world_step()
	check(c.round.replay.on_restored.is_valid() and c.world.feet.on_replay.is_valid() and c.world.feet.push.on_replay.is_valid(),
			"the bout wires the stream's writers and FUN_001b8d58 / FUN_001bec48")
	var tg := MotionVM.g(HitTest.TOGGLE)
	var t0 := c.m.u32(tg)
	c.round.replay.on_restored.call()
	check(c.m.u32(tg) == t0 ^ 1, "the restored matrices' hit detection runs (the toggle)")
	c.dispose()


## Two voice lines of one side in a frame (regression: both played the last one's pick, and a line under a stopped clock joined the frame
## before): each pick is recorded before its own command, as sc3_cmd_exec's case comes before its mirror, and played back with it.
func _lines() -> void:
	var b := _pair(0xd)
	var r := b.round.replay
	var said := []
	r.start()
	for n in 6:
		_pose(b, n)
		if n == 3:
			for f in [P1, P2, P1]:
				MotionCmd.exec(b.vm, f, 3, PackedInt32Array([2001, 5, 0]))
		r.record()
		if n == 3:
			r.voice(0, 2, 7, 1.0, 0)
			r.voice(0, 2, 9, 1.05, 1)
			r.voice(1, 3, 4, 1.0, 0)
			var ev: Array = r.ring[3].events
			check(ev.map(func(e: Array) -> int: return e[0]) == [3, 0, 3, 0, 3, 0] and ev[0][3] == 7 and ev[2][1] == 1 and ev[4][3] == 9,
					"each pick before its command (%s)" % [ev])
	b.m.w16(MotionVM.g(RoundFlow.G_PAUSED), 1)
	check(not r.record(), "no frame while the clock stands")
	r.voice(1, 3, 6, 1.0)
	check(r.pending.size() == 1 and r.pending[0][3] == 6 and r.ring[5].events.is_empty(), "a line then waits for the next frame's stream")
	b.m.w16(MotionVM.g(RoundFlow.G_PAUSED), 0)
	r.stop()
	r.find()
	var on := true
	while on:
		on = r.play_step(false, Vector3(100, 0, 100))
		if not (r.said[0] as Array).is_empty():
			said.append(r.said.duplicate(true))
	check(said.size() == 1 and said[0] == [[[2, 7, 1.0], [2, 9, 1.05]], [[3, 4, 1.0]]], "played back one by one (%s)" % [said])
	b.dispose()


func _playback() -> void:
	var b := _pair(0xd)
	var r := b.round.replay
	var vm := b.vm
	var m := b.m
	r.start()
	var seen := []
	# The mirrored commands alone: the hit logic's hook -3 (an attack window opening) fires too once find's fighter reset has
	# cleared flag 0x21, as the game's FUN_001e38a0 does, and the playback's motion starts open the bare fighters' windows again.
	vm.on_effect = func(fi: int, id: int, _args: PackedInt32Array) -> void:
		if id >= 0:
			seen.append([fi, id])
	for n in 40:
		_pose(b, n)
		if n == 20:
			MotionCmd.exec(vm, P1, 1, PackedInt32Array([1000]))
		r.record()
	seen.clear()
	r.stop()
	var len := r.find()
	check(len == 39 and int(r.index) == 1, "39 frames from frame 1")
	var first := r.index
	check(r.play_step(false, Vector3(100, 0, 100)), "the first frame")
	check(is_equal_approx(m.f32(P1 + KoReplay.F_POINT + 4), 1.0) and is_equal_approx(m.f32(P2 + KoReplay.F_BODY), 1.02),
			"frame 1's slots 1 / 2 as the points (y %f, x %f)" % [m.f32(P1 + KoReplay.F_POINT + 4), m.f32(P2 + KoReplay.F_BODY)])
	check(is_equal_approx(r.speed, KoReplay.SPEED) and is_equal_approx(r.index, first + KoReplay.SPEED), "0.8 frames a frame")
	var steps := 1
	while r.index < 20.0 and steps < 100:
		r.play_step(false, Vector3(100, 0, 100))
		steps += 1
	check(seen.size() == 1 and seen[0] == [P1, 1000], "frame 20's command again on reaching it (%s)" % [seen])
	var y := m.f32(P1 + KoReplay.F_POINT + 4)
	check(y > float(int(r.index - KoReplay.SPEED)) and y < 21.0, "the points between the frames (y %f, index %f)" % [y, r.index])
	r.play_step(false, Vector3(m.f32(P1 + KoReplay.F_BODY), 0, m.f32(P1 + KoReplay.F_BODY + 8)))
	check(m.s32(P1 + RoundFlow.F_SHOWN) == 0 and m.s32(P2 + RoundFlow.F_SHOWN) == 1, "the fighter at the camera hidden")
	var s0 := r.speed
	r.play_step(true, Vector3(100, 0, 100))
	check(is_equal_approx(r.speed, s0 + (KoReplay.SPEED_SLOW - s0) * KoReplay.SPEED_RATE), "G eases it toward 0.5 (%f)" % r.speed)
	var more := true
	while more and steps < 200:
		more = r.play_step(false, Vector3(100, 0, 100))
		steps += 1
	check(not more and r.played >= float(len) - KoReplay.END_MARGIN, "it ends 2 frames short (%f of %d)" % [r.played, len])
	b.dispose()


## Phase 3 -> 4 -> 5 in a versus bout of model-less fighters: the recording from phase 1's frame 1, the stop at phase 3's frame
## 90, the replay under the freeze, its skip and its end.
func _phases() -> void:
	var b := _pair(0xd)
	var r := b.round
	var m := b.m
	b.set_humans([true, true])
	r.set_phase(1)
	var n := 0
	while r.phase() == 1 and n < 200:
		b.step(PackedInt32Array([0, 0]), [])
		_pose(b, n)
		b.world_step()
		n += 1
	check(r.replay.state() == KoReplay.RECORDING and r.replay.count == RoundFlow.INTRO, "recording since phase 1's frame 1 (%d)" % r.replay.count)
	for k in 30:
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
	m.w32(P2 + RoundFlow.RESULT, 1)                     # P2 knocked out
	m.wf(P2 + RoundFlow.LIFE, 0.0)
	var stops := []
	var at_frame := [0]
	r.on_system_sounds = func() -> void: stops.append([at_frame[0], "system"])
	r.on_side_sounds = func(f: int) -> void: stops.append([at_frame[0], r.fighters.find(f)])
	n = 0
	while r.phase() != 4 and n < 400:
		at_frame[0] = n
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
		n += 1
		if r.phase() == 3 and b.vm.gs32(RoundFlow.G_PHASE_TIME) == 0x5a:
			check(r.replay.state() == KoReplay.STOPPED, "stopped at phase 3's frame 90")
	check(r.phase() == 4 and r.replay.state() == KoReplay.PLAYING, "a K.O. with frames: phase 4 (%d)" % r.phase())
	check(stops == [[n - 1, "system"], [n - 1, 0], [n - 1, 1]], "phase 3's last frame stops the system's and both sides' sounds (%s of %d)" % [stops, n])
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()
	check(r.frozen() and m.s16(MotionVM.g(RoundFlow.G_HUD)) == 0 and r.replay_target == 0, "the freeze, the HUD off, P1's side")
	check(r.skip_prompt_y() == RoundFlow.SKIP_PROMPT_Y_FROZEN, "the skip prompt lower")
	var texts := 0
	var weight := r.replay_weight
	var bits := PackedInt64Array()
	for k in 20:
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
		texts += int(r.replay_text)
		bits.append(PackedFloat32Array([r.replay_weight]).to_byte_array().decode_u32(0))
	# the game's words at its frames 5 .. 8 (camera_replay1.json; regression: rounded to the nearest, a last bit off)
	var at := bits.find(0x3f1f7320)
	check(at >= 0 and bits.slice(at, at + 4) == PackedInt64Array([0x3f1f7320, 0x3f2deea7, 0x3f3a3e0d, 0x3f44b4be]),
			"the weight eases in the EE's arithmetic (%s)" % [Array(bits).slice(0, 8).map(func(x: int) -> String: return "%x" % x)])
	check(texts > 0 and texts < 20, "REPLAY blinks (%d)" % texts)
	check(r.replay_weight > weight and r.replay_weight < 1.0, "the replay camera eases in (%f)" % r.replay_weight)
	b.step(PackedInt32Array([FighterMotion.PAD_K, 0]), [])
	b.world_step()
	check(r.replay_target == 1, "the winner's K turns the camera to P2")
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()
	check(r.phase() == 4 and r.skip_prompt, "the skip prompt from frame 10")
	b.step(PackedInt32Array([RoundFlow.PAD_START, 0]), [])
	b.world_step()
	check(r.phase() == 5 and not r.frozen() and r.replay.state() == KoReplay.OFF, "Start skips it: phase 5 at once, no freeze, idle")
	check(m.s32(P1 + RoundFlow.F_SHOWN) == 1 and m.s32(P2 + RoundFlow.F_SHOWN) == 1, "both shown")
	b.dispose()
	# no frames (the attract): phase 5 at once
	var o := _pair(9)
	o.round.set_phase(2)
	o.m.w32(P2 + RoundFlow.RESULT, 1)
	n = 0
	while o.round.phase() < 4 and n < 400:
		o.round.step()
		o.round.replay.record()
		n += 1
	check(o.round.phase() == 5, "no replay in the attract: phase 5")
	o.dispose()


## Training (sc3_phase3_round_end): a won round goes to the next round at once (phase 10), the time-up draw ends the match.
func _training() -> void:
	var b := _pair(0x1a)
	var r := b.round
	b.set_match(300, Training.ROUNDS)
	r.set_phase(2)
	b.m.w32(P2 + RoundFlow.RESULT, 1)
	var n := 0
	while r.phase() != 1 and n < 400:
		r.step()
		n += 1
	check(r.phase() == 1 and b.vm.gs32(RoundFlow.G_ROUND) == 2 and n == 1 + RoundFlow.HOLD_WINNER + 3,
			"a training K.O.: round 2 after phase 3's hold and phase 10's tick, no phase 5 (%d)" % n)
	b.dispose()


## A versus K.O. with the viewer's Mitsurugi: recorded in the fight, replayed with the fighters' motions, phase 5 after it.
func _bout() -> void:
	var harness := BoutHarness.new(holder)
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := harness.bout(mitsu, mitsu, 1.2)
	var bout: Bout = t[0]
	var r := bout.round
	var m := bout.m
	bout.set_mode(0xd)
	bout.set_humans([true, true])
	r.set_phase(1)
	for k in RoundFlow.INTRO + 31:
		BoutHarness.tick(t, 0, 0)
	m.wf(P2 + RoundFlow.LIFE, 5.0)
	m.wf(P2 + 0x3a18, 5.0)
	var n := 0
	while r.phase() != 4 and n < 600:
		BoutHarness.tick(t, FighterMotion.PAD_A if n < 3 else 0, 0)
		n += 1
	check(r.phase() == 4, "the K.O. replays (phase %d, result %d)" % [r.phase(), m.s16(MotionVM.g(RoundFlow.G_RESULT))])
	var ids := {}
	var xs := []
	n = 0
	while r.phase() == 4 and n < 2000:
		BoutHarness.tick(t, 0, 0)
		ids[m.s16(MotionVM.ch(P1, 0) + 2)] = true
		xs.append(m.f32(P1 + KoReplay.F_POINT))
		n += 1
	check(r.phase() == 5, "then phase 5 (%d frames)" % n)
	var expect := int(ceil((r.replay.length - KoReplay.END_MARGIN) / KoReplay.SPEED))
	check(absi(n - expect) <= 3, "about (length - 2) / 0.8 frames (%d, %d)" % [n, expect])
	check(ids.size() > 1, "P1's motions replayed (%s)" % [ids.keys()])
	var moved := false
	for k in range(1, xs.size()):
		moved = moved or absf(xs[k] - xs[0]) > 0.05
	check(moved, "P1's point follows the recording")
	BoutHarness.free_bout(t)


## Phase 0x1c on the real packs against `nt_ring_vm2.json` (an attract bout forced to Mitsurugi against Night Terror before its
## load, P2 = Night Terror at (-1.358, 0, -0.003), his ring-out flag 0x33 written at fight frame 120, docs/06 2): his motion 0x102f
## and value 8 = 3, 266 frames of the phase (frame 265 reads his script's value 0x28: the clip ends at frame 264), and his body
## point (the current array's slot 1) along the game's path.  The game's phase step runs before the fighters' tasks, the port's
## after them, so the port's slot 1 after phase frame t + 1 is the game's after frame t.  His ray turns 0.019 turns by frame 194
## (his hips' z -0.85): the world step's leash (FUN_001e6210, 8 m) pulls the far-apart fighters together along their line, which
## the opponent's own drift tilts off his ray (regression: the port ran no leash and his ray stayed).
const RING_FRAMES := 266                   # nt_ring_vm2.json: phase 0x1c's frames 0 .. 265
## The body point's x z against the game's: the leash (WorldStep.leash) turns his ray 0.019 turns by frame 194 (83 cm of z
## there); what is left is the harness's own start, 4 mm off the game's ray at frame 0.
const RING_HIPS_XZ := 0.01
const RING_HIPS := {0: Vector3(-6.0, -2.2218, -0.0177), 3: Vector3(-8.89, -2.11, -0.0262), 30: Vector3(-8.8707, -1.7848, -0.0785),
	60: Vector3(-8.8544, 0.3438, -0.2531), 194: Vector3(-7.0317, 4.1495, -0.8507), 250: Vector3(-5.9512, 1.1696, -0.8602),
	263: Vector3(-5.9339, 1.1859, -0.8883)}


func _ring_return_bout() -> void:
	var pack := ViewerCatalog.motions_of(ASSETS + "fighter_0176.glb", ASSETS.trim_suffix("/"))   # his copy of Nightmare's pack
	if not ResourceLoader.exists(ASSETS + "fighter_0176.glb") or pack == "":
		print("Night Terror's return skipped (no fighter_0176.glb / his pack; run make import)")
		return
	var harness := BoutHarness.new(holder)
	var t := harness.bout_at(["fighter_0008.glb", "motions_0608.glb"], ["fighter_0176.glb", pack.get_file()],
			Vector3(1.36, 0, 0), TAU * 0.75, Vector3(-1.36, 0, 0), TAU * 0.25)
	var bout: Bout = t[0]
	var r := bout.round
	var m := bout.m
	check(m.s16(P2 + 0x2320) == RoundFlow.RING_FIGHTER, "P2 is Night Terror (0x%x)" % m.s16(P2 + 0x2320))
	bout.set_mode(0xd)
	bout.set_humans([true, true])
	r.set_phase(1)
	var n := 0
	while r.phase() != 2 and n < 400:
		BoutHarness.tick(t, 0, 0)
		n += 1
	for k in 120:
		BoutHarness.tick(t, 0, 0)
	m.wf(P2 + MotionVM.F_POS, -1.358)                  # the capture's position at the poke (his ray out of the centre)
	m.wf(P2 + MotionVM.F_POS + 8, -0.003)
	m.w8(P2 + 0x23a3, 1)                               # nt_forced's poke
	n = 0
	while r.phase() != RoundFlow.RING_RETURN and n < 10:
		BoutHarness.tick(t, 0, 0)
		n += 1
	check(r.phase() == RoundFlow.RING_RETURN, "the ring-out flag: phase 0x1c (%d frames)" % n)
	var motions := {}
	var v8 := {}
	var hips := {}
	n = 0
	while r.phase() == RoundFlow.RING_RETURN and n < 400:
		BoutHarness.tick(t, 0, 0)
		var a := P2 + WorldStep.ARRAYS + m.s32(P2 + 0xb90) * WorldStep.ARRAY_STRIDE + WorldStep.SLOT + 0x30
		hips[n] = Vector3(m.f32(a), m.f32(a + 4), m.f32(a + 8))
		if r.phase() == RoundFlow.RING_RETURN:
			motions[m.s16(MotionVM.ch(P2, 0) + 2) & 0xffff] = true
			v8[m.s16(P2 + 0x2574 + 16)] = true
		n += 1
	check(r.phase() == RoundFlow.RING_RESTART, "then phase 0x1d (phase 0x%x)" % r.phase())
	check(motions.has(0x102f) and v8.has(3), "his motion 0x102f, value 8 = 3")
	check(n == RING_FRAMES, "266 frames of the phase as the game (%d)" % n)
	var off := 0
	for at in RING_HIPS:
		var want: Vector3 = RING_HIPS[at]
		var got: Vector3 = hips.get(at + 1, Vector3.INF)
		if absf(got.x - want.x) > RING_HIPS_XZ or absf(got.y - want.y) > 0.001 or absf(got.z - want.z) > RING_HIPS_XZ:
			off += 1
			print("  hips at phase frame %d: port %s, game %s" % [at, got, want])
	check(off == 0, "his body point follows the game's, the ray's turn included (%d of %d off)" % [off, RING_HIPS.size()])
	BoutHarness.free_bout(t)

