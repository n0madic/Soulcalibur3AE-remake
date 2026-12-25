extends SceneTree
## Tests of remake/engine/standard_run.gd (StandardRun: the Standard mode's run, docs/04 2.2.3), the run clock and score in the bout
## (RoundFlow.run_clock / clock_add, Bout.set_humans / set_run / run_state, the statistics block's score) and the run in the
## game flow (GameFlow:
## the next battle, phase 8's continue count, phase 9, the ending, the results' RankStan and ranking name entry, docs/03 2.4.1).
##
## With SC3_RESULTS_CAPTURE=<tools/results_capture.py json> RankStan's states, timers, tick and count-up frame by frame against
## a captured cleared run.
##
##   godot --headless --path remake --script res://tests/test_standard_run.gd

var failures := 0


func _initialize() -> void:
	_start()
	_opponents()
	_final()
	_costumes()
	_finish()
	_clock()
	_humans()
	_stats()
	_flow_ladder()
	_flow_continue()
	_flow_ending()
	_flow_results()
	_flow_count_up()
	_level_adjust()
	BoutHarness.dispose_all()
	var cap := OS.get_environment("SC3_RESULTS_CAPTURE")
	if cap != "":
		_results_capture(cap)
	cap = OS.get_environment("SC3_LADDER_CAPTURE")
	if cap != "":
		_ladder_capture(cap)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The run's words of the game's save states (tools/credit_capture.py ladder): the opponents it met are the course's by the port's
## rule, the ninth by the clock and the score of its fight (the state holds both as they stand, so only one of battle 9's fight
## phase tells it), and the costumes none of the human's.
func _ladder_capture(path: String) -> void:
	var states: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(states is Array and not states.is_empty(), "the ladder capture %s reads" % path)
	var met := 0
	for st in (states if states is Array else []):
		var run := _run([0.0])
		run.human = int(st.human)
		run.human_k = int(st.human_k)
		run.course = int(st.course)
		run.fight_count = int(st.fight_count)
		run.clock = PackedInt32Array(st.clock)
		run.score = float(st.score)
		for n in range(1, int(st.battle) + 1):
			run.battle = n
			var want := int(st.opponents[n - 1])
			check(run.opponent() == want & 0x7f and run.boss == (want & 0x80 != 0),
					"course %d battle %d: the game 0x%02x, the port 0x%02x" % [run.course, n, want, run.opponent()])
			var k := int(st.costumes[n - 1])
			check(k == 0 if n >= StandardRun.BATTLES - 1 else k < StandardRun.COSTUMES and k != run.human_k,
					"course %d battle %d: costume %d" % [run.course, n, k])
			met += 1
		if int(st.battle) == StandardRun.BATTLES:
			check(run.final_id == int(st.final), "the final opponent 0x%02x" % int(st.final))
	print("ladder capture: %d battles of %d states" % [met, states.size()])


## A run whose draws come from `draws` in turn.
func _run(draws: Array) -> StandardRun:
	var i := [0]
	var r := func() -> float:
		var v: float = draws[i[0] % draws.size()]
		i[0] += 1
		return v
	return StandardRun.new(r)


func _start() -> void:
	var run := _run([0.5, 0.2])
	run.begin(1, 0)
	check(run.course == 7, "course floor(0.5 x 15) = 7, got %d" % run.course)
	check(run.final_id == StandardRun.ABYSS, "the final opponent starts as Abyss")
	check(run.battle == 1 and run.opponents[1] == -1, "battle 1, caches clear")
	run = _run([0.99999])
	run.begin(1, 0)
	check(run.course == 14, "the course is at most 14")
	# A continue keeps the course and the caches (the lost battle against the same opponent).
	run = _run([0.1, 0.9])
	run.begin(1, 0)
	var first := run.opponent()
	run.continue_run()
	run.begin(1, 0)
	check(run.course == 1 and run.opponent() == first and run.continues == 1, "a continue keeps the course and the opponent")


func _opponents() -> void:
	var run := _run([0.0])
	run.begin(0x30, 2)                                      # Amy: course 0 has no Amy
	for n in range(1, 8):
		run.battle = n
		check(run.opponent() == StandardRun.COURSES[0][n - 1], "course 0 battle %d" % n)
	run.battle = 8
	check(run.opponent() == StandardRun.INFERNO, "battle 8 is Inferno")
	check(run.stage() == Roster.home_stage(StandardRun.INFERNO), "Inferno on his home stage")
	# The human's own fighter on the course becomes Olcadan.
	run = _run([0.0])
	run.begin(0x1e, 0)                                      # Li Long: course 0, battle 4
	run.battle = 4
	check(run.opponent() == StandardRun.OLCADAN, "the mirror entry is Olcadan")
	run.battle = 3
	check(run.opponent() == 3, "the other entries stay")
	# Every course fighter is a roster fighter with a home stage.
	for c in StandardRun.COURSES:
		for id in c:
			check(Roster.home_stage(id) >= 0, "course fighter %d has a home stage" % id)


func _final() -> void:
	var cases := [
		# minutes, seconds, ticks, overflow, score, expected
		[7, 59, 59, 0, 0.0, StandardRun.ABYSS],             # 479.98 s < 480: fast
		[7, 59, 59, 0, 640.0, StandardRun.NIGHT_TERROR],    # score at FIGHT COUNT x 320: Night Terror
		[7, 59, 59, 0, 639.9, StandardRun.ABYSS],
		[8, 0, 0, 0, 0.0, -1],                               # 480 s: a Legend character
		[99, 59, 99, 1, 0.0, -1],                            # overflow
	]
	for c in cases:
		var run := _run([0.0])
		run.legend_table = LegendTable.new()
		run.begin(1, 0)
		run.battle = StandardRun.BATTLES
		run.clock[StandardRun.C_MINUTES] = c[0]
		run.clock[StandardRun.C_SECONDS] = c[1]
		run.clock[StandardRun.C_TICKS] = c[2]
		run.clock[StandardRun.C_OVER] = c[3]
		run.score = c[4]
		var o := run.opponent()
		if c[5] >= 0:
			check(o == c[5] and not run.boss, "final %s -> %d, got %d" % [str(c), c[5], o])
			check(run.stage() == Roster.home_stage(o), "the final opponent's home stage")
		else:
			var rec: Dictionary = run.legend_table.records[0]
			check(run.boss and o == rec.id, "slow run -> the Legend table's rank 1 (%d), got %d" % [rec.id, o])
			check(run.stage() == StandardRun.CHAOS, "a Legend character on Chaos")
			check(run.costume() == rec.k, "the Legend character's variant")
			check(run.opponents[9] & 0x80 != 0, "the cache marks the Legend boss")
		check(run.final_id == o, "DAT_0041a1ef holds the pick")
	# Night Terror and Abyss's home stage is Chaos (docs/04 2.2.3).
	check(Roster.home_stage(StandardRun.NIGHT_TERROR) == StandardRun.CHAOS, "Night Terror in Chaos")
	check(Roster.home_stage(StandardRun.ABYSS) == StandardRun.CHAOS, "Abyss in Chaos")


func _costumes() -> void:
	var run := _run([0.5, 0.0])
	run.begin(1, 3)                                         # the course takes the first draw
	run.battle = 1
	check(run.costume() == 0, "the costume takes the next draw: floor(0 x 6) = 0")
	run = _run([0.0, 0.5, 0.0])
	run.begin(1, 3)
	run.battle = 1
	check(run.costume() == 2, "the costume floor(0.5 x 6) = 3 equals the human's 3 -> 2")
	check(run.costume() == 2, "cached")
	run.battle = 2
	check(run.costume() == 0, "floor(0 x 6) = 0")
	run.battle = 8
	check(run.costume() == 0, "Inferno's costume 0")


func _finish() -> void:
	var run := _run([0.0])
	run.begin(1, 0)
	check(run.finish(true, {"stats": _block(10.0)}) == StandardRun.WIN and run.battle == 2, "a win: battle 2")
	check(is_equal_approx(run.score, 10.0) and run.stats == _block(10.0), "the bout's block and its score")
	check(run.finish(false, {"stats": _block(13.0)}) == StandardRun.LOSS and run.battle == 2, "a loss keeps battle 2")
	run.continue_run()
	check(run.continues == 1 and run.stats == _block(13.0), "a continue keeps the block (round 1 drops the lost battle)")
	check(run.finish(true, {"stats": _block(15.0)}) == StandardRun.WIN and is_equal_approx(run.score, 15.0), "the score goes on")
	run.battle = StandardRun.BATTLES
	check(run.finish(true, {}) == StandardRun.CLEARED and run.battle == StandardRun.BATTLES, "the last win clears")
	run.clock = PackedInt32Array([60, 0, 3, 7, 30, 0, 0])
	check(run.time_cs() == 3 * 6000 + 7 * 100 + 50 and run.time_text() == " 3'07\"50", "time  3'07\"50 (%2d minutes)")
	run.clock[StandardRun.C_OVER] = 1
	check(run.time_text() == "99'59\"99", "an overflowed clock: 99'59\"99 (FUN_001ea228)")


func _clock() -> void:
	var m := EeMem.new()
	m.alloc(0x1000, 0x40)
	m.w32(0x1000, 60)
	m.w32(0x1000 + 12, 59)
	m.w32(0x1000 + 16, 59)
	check(not RoundFlow.clock_add(m, 0x1000, 1), "no overflow")
	check(m.s32(0x1008) == 1 and m.s32(0x100c) == 0 and m.s32(0x1010) == 0, "59:59 ticks -> 1 minute")
	m.w32(0x1008, 99)
	m.w32(0x100c, 59)
	m.w32(0x1010, 59)
	check(RoundFlow.clock_add(m, 0x1000, 1), "overflow at 100 minutes")
	check(m.s32(0x1008) == 99 and m.s32(0x100c) == 59 and m.s32(0x1010) == 99 and m.s32(0x1014) == 1, "99:59 99, overflow set")


func _humans() -> void:
	var b := BoutHarness.new_bout()
	b.set_mode(GameFlow.MODE_STANDARD)
	b.set_humans([false, true])
	var vm := b.vm
	check(vm.gs32(MotionVM.G_HUMAN) == MotionVM.P2 and vm.gs32(MotionVM.G_COMPUTER) == MotionVM.P1, "one player: the pointers")
	check(vm.gs8(RoundFlow.G_NO_HUMAN) == 0 and b.m.u8(MotionVM.P1 + 0x22c6) == 1 and b.m.u8(MotionVM.P2 + 0x22c6) == 0,
		"+0x22c6 and DAT_00419d12")
	# The fight phase ticks the human's clock while the round clock runs.
	b.set_run(StandardRun.new_clock(), PackedByteArray(), 1)
	b.round.set_phase(2)
	for _i in 61:
		b.round.fight()
	var st := b.run_state()
	check(st.clock[StandardRun.C_SECONDS] == 1 and st.clock[StandardRun.C_TICKS] == 1, "61 fight frames: 1 s 1 tick")
	# A paused clock or a set round result stops it.
	b.m.w16(MotionVM.g(RoundFlow.G_PAUSED), 1)
	b.round.fight()
	check(b.run_state().clock[StandardRun.C_TICKS] == 1, "paused: no tick")
	b.m.w16(MotionVM.g(RoundFlow.G_PAUSED), 0)
	# Two players (or a versus game): no human pointer, no tick.
	b.set_humans([true, true])
	check(vm.gs32(MotionVM.G_HUMAN) == 0 and vm.gs8(RoundFlow.G_NO_HUMAN) == 1, "two players: no pointer")
	check(b.run_state().is_empty(), "no run state without one player")
	b.set_mode(GameFlow.MODE_VERSUS)
	b.set_humans([true, false])
	check(vm.gs32(MotionVM.G_HUMAN) == 0, "versus mode: no pointer (FUN_001af6c8's mode list)")


## The run's score in the bout: the total record's overkill of the human's statistics block (BattleStats; test_battle_stats.gd
## covers the statistics themselves), which a damage pool after the decision feeds once a frame.
func _stats() -> void:
	var b := BoutHarness.new_bout()
	var m := b.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var score := p1 + BattleStats.TOTAL + BattleStats.R_OVERKILL
	m.w32(p1 + MotionVM.F_OPP, p2)
	m.w32(p2 + MotionVM.F_OPP, p1)
	b.set_mode(GameFlow.MODE_STANDARD)
	b.set_humans([true, false])
	b.set_run(StandardRun.new_clock(), _block(5.0), 3)
	check(m.f32(score) == 5.0, "the run's block goes in")
	check(is_equal_approx(BattleStats.score_of(b.run_state().stats), 5.0), "run_state's block")
	b.round.set_phase(3)
	var hr := HitReact.new(b.vm)
	m.w16(MotionVM.g(RoundFlow.G_RESULT), 1)
	m.w32(p2 + 0x39d8, 1)
	m.wf(p2 + 0x3a20, 100.0)
	m.wf(p2 + 0x3a24, 10.0)
	BattleStats.frame_start(b.vm, p1, p2)
	hr.damage_pool(p2, 100)
	hr.damage_pool(p2, 100)
	BattleStats.frame_end(b.vm, p1, p2)
	check(is_equal_approx(m.f32(score), 5.0 + 10.0 / HitReact.DECAY[0]), "one overkill a frame (%f)" % m.f32(score))
	BattleStats.frame_start(b.vm, p1, p2)
	hr.damage_pool(p2, 100)
	BattleStats.frame_end(b.vm, p1, p2)
	check(is_equal_approx(m.f32(score), 5.0 + 20.0 / HitReact.DECAY[0]), "the next frame's counts")


## A statistics block whose total overkill (the score) is `score`.
func _block(score: float) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(BattleStats.END - BattleStats.BASE)
	b.encode_float(BattleStats.TOTAL + BattleStats.R_OVERKILL - BattleStats.BASE, score)
	return b


## The flow at the select's end: the player's pick.
func _standard_flow() -> GameFlow:
	var r := GameRng.new()
	r.seed_all(0x77)
	var f := GameFlow.new(r)
	f.player = 0
	f.in_game = true
	f.start_mode(GameFlow.MODE_STANDARD)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 1:
		f.step(PackedInt32Array([0, 0]))
	f.select_done({"human": {"id": 1, "k": 0, "w": 0}})
	for _i in GameFlow.SELECT_EXIT_FRAMES + 1:                  # the select's exit closes the curtain
		f.step(PackedInt32Array([0, 0]))
	return f


func _flow_ladder() -> void:
	var f := _standard_flow()
	check(f.scene == GameFlow.BATTLE and f.run != null, "the select starts the run in scene 8")
	var l := f.take_launch()
	check(l.mode == GameFlow.MODE_STANDARD and l.battle == 1 and l.human.id == 1, "battle 1's bout")
	check(l.opponent == f.run.opponents[1] and l.stage == Roster.home_stage(l.opponent), "the course opponent on its home stage")
	check(l.humans == [true, false] and l.run.battle == 1 and l.run.stats.is_empty(), "the run state goes in")
	var clock := StandardRun.new_clock()
	clock[StandardRun.C_SECONDS] = 30
	f.bout_done({"winner": 0, "run": {"clock": clock, "stats": _block(4.0)}})
	l = f.take_launch()
	check(l.battle == 2 and f.phase == GameFlow.PHASE_BOUT, "a win: battle 2 at once")
	check(l.run.clock[StandardRun.C_SECONDS] == 30 and l.run.stats == _block(4.0), "the clock and statistics go on")
	f.bout_done({"winner": 1, "run": {"clock": clock, "stats": _block(4.0)}})
	check(f.phase == GameFlow.PHASE_CONTINUE and f.count == GameFlow.CONTINUE_COUNT, "a loss: phase 8, the count at 10")


func _flow_continue() -> void:
	var f := _standard_flow()
	f.take_launch()
	f.bout_done({"winner": 1, "run": {}})
	f.step(PackedInt32Array([0, 0]))
	check(f.count == 9, "the first frame steps the count to 9, got %d" % f.count)
	for _i in GameFlow.CONTINUE_STEP:
		f.step(PackedInt32Array([0, 0]))
	check(f.count == 9, "91 frames a count")
	f.step(PackedInt32Array([0, 0]))
	check(f.count == 8, "then 8")
	# A button at 8 does nothing; below 8 (after the lock) it steps at once.
	f.step(PackedInt32Array([GameFlow.PAD_A, 0]))
	f.step(PackedInt32Array([0, 0]))
	check(f.count == 8, "no speed-up at 8")
	for _i in GameFlow.CONTINUE_STEP:
		f.step(PackedInt32Array([0, 0]))
	check(f.count == 7, "7")
	f.step(PackedInt32Array([GameFlow.PAD_A, 0]))
	check(f.count == 7, "the lock: no speed-up in the 10 frames after a step")
	for _i in GameFlow.CONTINUE_LOCK:
		f.step(PackedInt32Array([0, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_A, 0]))
	check(f.count == 6, "a button below 8 steps the count")
	f.step(PackedInt32Array([0, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_A, 0]))
	check(f.count == 6, "not within the 10-frame lock")
	# A coin re-arms the count.
	f.step(PackedInt32Array([0, 0]), PackedInt32Array([1, 0]))
	check(f.count == 9, "a coin: back to 10 (and at once 9), got %d" % f.count)
	# Start with a credit: the same battle again.
	var opp: int = f.run.opponents[1]
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	var l := f.take_launch()
	check(f.phase == GameFlow.PHASE_BOUT and f.run.continues == 1, "continued")
	check(l.battle == 1 and l.opponent == opp & 0x7f, "the same opponent")
	# Count out: game over, then scene 0x10.
	f.bout_done({"winner": 1, "run": {}})
	var n := 0
	while f.phase == GameFlow.PHASE_CONTINUE and n < 2000:
		f.step(PackedInt32Array([0, 0]))
		n += 1
	check(f.phase == GameFlow.PHASE_GAME_OVER and n == 10 * (GameFlow.CONTINUE_STEP + 1) + 1, "count out after 911 frames, %d" % n)
	for _i in GameFlow.GAME_OVER_FADE:
		f.step(PackedInt32Array([0, 0]))
	check(f.next_scene < 0, "phase 9 runs its frames 0 .. 0x1e")
	f.step(PackedInt32Array([0, 0]))
	check(f.next_scene == GameFlow.PASSWORD, "phase 9 -> scene 0x10")
	# Without free play and without a credit, start does not continue.
	f = _standard_flow()
	f.free_play = false
	f.take_launch()
	f.bout_done({"winner": 1, "run": {}})
	_past_status(f)
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.phase == GameFlow.PHASE_CONTINUE, "no credit: no continue")
	f.step(PackedInt32Array([0, 0]), PackedInt32Array([1, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.phase == GameFlow.PHASE_BOUT and f.credits[0] == 0, "a coin, then start: continued, the credit taken")
	# Regression: the continue took the Start cost; it takes the operator's Continue cost.
	f = _standard_flow()
	f.free_play = false
	f.coins_per_credit = 2
	f.continue_cost = 1
	f.take_launch()
	f.bout_done({"winner": 1, "run": {}})
	_past_status(f)
	f.step(PackedInt32Array([0, 0]), PackedInt32Array([1, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.phase == GameFlow.PHASE_BOUT and f.credits[0] == 0, "start cost 2, continue cost 1: one coin continues and is taken")
	f = _standard_flow()
	f.free_play = false
	f.coins_per_credit = 1
	f.continue_cost = 2
	f.take_launch()
	f.bout_done({"winner": 1, "run": {}})
	_past_status(f)
	f.step(PackedInt32Array([0, 0]), PackedInt32Array([1, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.phase == GameFlow.PHASE_CONTINUE and f.credits[0] == 1, "continue cost 2: one coin does not continue")
	# CHARACTER CHANGE AT CONTINUE: the select again.  FUN_00192768: the overlay takes the start before the scene, so the change
	# begins in its frame, and its goto ends the task of a number called just before with the scene's (regressions: a frame late; a
	# wait for the number's task; C capture music_continue1.json, test_music_scenes.gd's `_continues`).
	for late in [0, 1, GameFlow.KEY_ON_FRAMES - 1, GameFlow.KEY_ON_FRAMES]:
		f = _standard_flow()
		f.character_change = true
		f.take_launch()
		f.bout_done({"winner": 1, "run": {}})
		var count := GameFlow.CONTINUE_COUNT
		for _i in GameFlow.CONTINUE_STEP + 2:
			f.step(PackedInt32Array([0, 0]))
		count = f.cont.count
		check(count == GameFlow.CONTINUE_COUNT - 2, "the second number is called (%d)" % count)
		for _i in late:
			f.step(PackedInt32Array([0, 0]))
		f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
		check(f.next_scene == GameFlow.LOAD and f.launch.kind == "select" and f.cont.count == count, "character change: the select")
		check(f.fade_frame == 1 and f.screen.brightness < 1.0, "a start %d frames after the number: the change begins in its frame" % (late + 1))
	# sc3_hud_credit_prompts: up to the phase's frame 10 the side still plays, its start does nothing (regression: it continued)
	f = _standard_flow()
	f.take_launch()
	f.bout_done({"winner": 1, "run": {}})
	for k in CreditPrompts.CONTINUE_PLAYS + 2:             # the overlay before the updates of the frames 0 .. 11 sees -1 .. 10
		f._held[0] = 0
		f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
		check(f.phase == GameFlow.PHASE_CONTINUE and f.run.continues == 0, "a start before phase 8's frame %d does nothing" % k)
	f._held[0] = 0
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.phase == GameFlow.PHASE_BOUT and f.run.continues == 1, "past frame 10 it continues")


## Phase 8's first frames, in which the player's side still plays and takes no start.
func _past_status(f: GameFlow) -> void:
	while f.phase_frame < CreditPrompts.CONTINUE_PLAYS + 2:
		f.step(PackedInt32Array([0, 0]))


func _flow_ending() -> void:
	var f := _standard_flow()
	f.take_launch()
	check(f.standard_bout().ending == 0, "a battle before the last: no ending scene")
	f.run.battle = StandardRun.BATTLES
	check(f.standard_bout().ending == EndingScene.SCENE_ABYSS, "the last battle: Abyss's ending, a3 0x4b")
	f.run.final_id = StandardRun.NIGHT_TERROR
	check(f.standard_bout().ending == EndingScene.SCENE_NIGHT_TERROR, "the last battle against Night Terror: a3 0x4c")
	f.run.final_id = StandardRun.ABYSS
	f.bout_done({"winner": 0, "run": {}, "ending": true})   # the bout played the scene (phase 0x19, RoundFlow.ending_step)
	check(f.phase == GameFlow.PHASE_ENDING and f.next_scene == GameFlow.STAFF and f.fade == GameFlow.FADE and f.ending == 1,
			"the last win: the bout's ending is over, the staff roll follows in 30 frames (sc3_scene_goto(0x2f, 0x1e))")
	check(f.xfade.tasks.is_empty(), "the flow starts no cross-fade of its own for the ending (the bout's)")
	f.staff_records = [{kind = StaffRoll.KIND_LENGTH, size = 6, value = 5, svalue = 5, text = "", text2 = ""}]   # no start: Start counts at once
	check(_until(f, GameFlow.STAFF) >= 0, "staff roll")
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	for _i in GameFlow.STAFF_OUT + 1:                  # FUN_00200338: the fade out, then the results
		f.step(PackedInt32Array([0, 0]))
	check(f.next_scene == GameFlow.RESULTS, "start skips the staff roll: the results")


## A cleared run at the results (scene 0x36) with the clear time `minutes`.
func _results_flow(minutes: int) -> GameFlow:
	var f := _standard_flow()
	f.take_launch()
	f.run.battle = StandardRun.BATTLES
	var clock := StandardRun.new_clock()
	clock[StandardRun.C_MINUTES] = minutes
	clock[StandardRun.C_SECONDS] = 7
	clock[StandardRun.C_TICKS] = 30
	f.bout_done({"winner": 0, "run": {"clock": clock, "score": 1.0}})
	f.screen.end_dim()                                 # (the staff roll's goto left)
	f.goto(GameFlow.RESULTS, 0)
	f.step(PackedInt32Array([0, 0]))
	return f


func _flow_results() -> void:
	var f := _results_flow(21)
	check(f.scene == GameFlow.RESULTS and f.ranked_results() and f.rank_state == 0 and f.entry == null, "RankStan's state 0")
	for _i in GameFlow.RANK_TIMERS[0][0]:
		f.step(PackedInt32Array([0, 0]))
	check(f.rank_state == 0, "state 0: 50 frames")
	f.step(PackedInt32Array([0, 0]))
	check(f.rank_state == 1, "then state 1")
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.rank_state == 1, "Start is locked for 60 frames")
	for _i in GameFlow.RANK_TIMERS[1][1]:
		f.step(PackedInt32Array([0, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.rank_state == GameFlow.RANK_ENTRY and f.entry != null, "then cuts it: state 2 arms the name entry")
	check(f.entry.mask == NameEntry.MASK_MODE and f.entry.place == 2 and f.entry.fighter == 1, "STANDARD 3rd for 21'07\"50")
	while f.entry.state == NameEntry.INTRO:
		f.step(PackedInt32Array([0, 0]))
	for b in [GameFlow.PAD_DOWN, GameFlow.PAD_A, 0, GameFlow.PAD_DOWN, 0, GameFlow.PAD_DOWN, GameFlow.PAD_B, 0]:
		f.step(PackedInt32Array([b, 0]))                 # A -> B, take; A -> B -> C, take
	check(f.entry.name == "BC", "the pad types the name (%s)" % f.entry.name)
	check(f.rankings.standard[2].name == Rankings.default_name(2), "the rows wait for END")
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	var r: Dictionary = f.rankings.standard[2]
	check(r.name == "BC        " and r.id == 1 and r.m == 21 and r.s == 7 and r.cs == 50, "END writes the row %s" % [r])
	check(f.rankings.standard[1].name == Rankings.default_name(1) and f.rankings.standard[3].name == Rankings.default_name(2) and f.rankings.vs[0].name == Rankings.default_name(0),
		"the rest shifted, VS untouched")
	var n := 0
	while f.scene == GameFlow.RESULTS and f.next_scene < 0 and n < 2000:
		f.step(PackedInt32Array([0, 0]))
		n += 1
	check(f.next_scene == GameFlow.PASSWORD and not f.entry.active(), "the scene ends once the entry is done")
	check(f.rank_state == GameFlow.RANK_DONE and n > NameEntry.SHOWN_LAST - 2, "after the name shows (%d frames)" % n)
	var slow := _results_flow(40)
	var frames := 0
	while slow.scene == GameFlow.RESULTS and slow.next_scene < 0 and frames < 3000:
		slow.step(PackedInt32Array([0, 0]))
		frames += 1
	check(slow.entry == null and slow.next_scene == GameFlow.PASSWORD, "no place: no entry")
	var total := 40 * 6000 + 7 * 100 + 50
	var step := int(sqrt(float(total)))
	check(slow.rank_total == total and frames == 51 + ceili(float(total) / step) + 901,
		"the three states: 51 frames, the count-up by int(sqrt(total)) a frame, 901 frames (%d)" % frames)


## The sub-bank 0 entries (FUN_0027c8c8) of a frame by entry.
static func _lines(f: GameFlow, into: Dictionary) -> void:
	for v in f.take_sounds():
		if v.x == BattleText.SOUND_SUB0:
			into[v.y] = into.get(v.y, 0) + 1


## RankStan's parchment (ResuMana), battle 9's record, state 0's lines (FUN_002bd000 / 0a8: each row's start 0x29 and landing
## 0x2a), state 1's count-up (FUN_002bd150: int(sqrt(total)) a frame, 0x2b every 5 frames, all of it on Start once the lock ran
## out) and its draws (ResultsScreen: the rule's eight triangles).
func _flow_count_up() -> void:
	var f := _results_flow(21)
	var total := 21 * 6000 + 7 * 100 + 50
	check(f.picture() == 0x15c and f.picture() == ResultsScreen.parchment(1), "Mitsurugi's parchment: a2 0x15c")
	check(f.results_title != null and f.results_kind() == ResultsScreen.KIND_STANDARD
			and f.results_title.text == ResultsScreen.title_window(ResultsScreen.KIND_STANDARD).text, "RankStan's title window")
	check(f.run.lap(StandardRun.BATTLES) == Vector3i(21, 7, 50) and f.run.lap_cs(StandardRun.BATTLES) == total
			and f.rank_total == total and f.rank_left == total and f.rank_shown == 0, "the count-up from battle 9's record")
	f.take_sounds()
	var lines := {}
	for _i in GameFlow.RANK_TIMERS[0][0] + 1:
		f.step(PackedInt32Array([0, 0]))
		_lines(f, lines)
	check(f.rank_state == GameFlow.RANK_COUNT and lines == {0x29: 11, 0x2a: 11}, "state 0: 11 rows start and land (%s)" % [lines])
	check(f.results_title.state() == GameWindow.STANDING, "the title window stands by state 1")
	lines = {}
	var step := int(sqrt(float(total)))
	for _i in 10:
		f.step(PackedInt32Array([0, 0]))
		_lines(f, lines)
	check(f.rank_shown == 10 * step and f.rank_left == total - 10 * step and lines == {0x2b: 2},
		"state 1: %d a frame, line 0x2b every 5 frames (%d, %s)" % [step, f.rank_shown, lines])
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.rank_shown == 11 * step, "Start is locked")
	for _i in GameFlow.RANK_TIMERS[1][1] - 12:
		f.step(PackedInt32Array([0, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.rank_shown == total and f.rank_left == 0 and f.rank_state == GameFlow.RANK_ENTRY, "on frame 60 Start counts it all: state 2")
	check(f.scene_draws.filter(func(d: Dictionary) -> bool: return d.has("tri")).size() == 8, "the frame draws the rule")
	var training := GameFlow.new(GameRng.new())
	training.goto(GameFlow.RESULTS, 0)
	training.step(PackedInt32Array([0, 0]))
	check(training.scene == GameFlow.RESULTS and training.picture() == 0x15c + ResultsScreen.NO_PARCHMENT, "no fighter: parchment 10")
	check(training.results_title == null, "no ranked results: no title window")


func _until(f: GameFlow, scene: int, limit := 5000) -> int:
	for n in limit:
		if f.scene == scene and f.next_scene < 0:
			return n
		f.step(PackedInt32Array([0, 0]))
	return -1


## The computer brain's level adjustment `+0x1a10` over a run (AiBrain.ADJUST_MAX): each continue one more up to 2
## (FUN_00231378), a won battle 0 again (FUN_001ad488's match code 3); the bout's request carries it with the final opponent
## (Bout.set_cpu_run), and a challenge clears it (sc3_set_game_mode(0xd)).
func _level_adjust() -> void:
	var run := _run([0.1])
	run.begin(1, 0)
	check(run.adjust == 0, "a new run starts unadjusted")
	for want in [1, 2, 2]:
		run.continue_run()
		check(run.adjust == want, "continue: +0x1a10 = %d, got %d" % [want, run.adjust])
	check(run.finish(false, {}) == StandardRun.LOSS and run.adjust == 2, "a loss keeps it")
	check(run.finish(true, {}) == StandardRun.WIN and run.adjust == 0, "a win clears it")
	var f := _standard_flow()
	f.run.adjust = 2
	f.run.final_id = StandardRun.NIGHT_TERROR
	var b := f.standard_bout()
	check(b.run.adjust == 2 and b.run.final == StandardRun.NIGHT_TERROR, "the bout's request: %s" % [b.run])
	f.challenger = 1 - f.player
	f._start_versus()
	check(f.saved.run.adjust == 0, "a challenge clears the interrupted run's adjustment")


## RankStan against a capture (tools/results_capture.py: a cleared Standard run's scene 0x36): the run's records from the capture
## (DAT_0041a6a0 + 4 n: +1 minutes, +2 seconds, +3 hundredths), the results started, the port aligned on the first captured
## frame's state and timer, then each captured frame (the port stepped by the frames between) with [state +0x58, timer +0x2c,
## +0x50, lock +0x54, tick +0x70, shown +0x74, rest +0x78, total +0x7c] (tools/results_capture.decode_rankstan) against the
## port's rank_state, rank_timer, rank_lock, rank_tick, rank_shown, rank_left and rank_total, until state 3.
func _results_capture(path: String) -> void:
	var frames: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(frames is Array and not frames.is_empty(), "the results capture %s reads" % path)
	if not frames is Array:
		return
	var rs := (frames as Array).filter(func(fr: Dictionary) -> bool: return fr.rankstan != null)
	check(rs.size() > 100, "the capture holds RankStan (%d frames)" % rs.size())
	if rs.is_empty():
		return
	check(rs.all(func(fr: Dictionary) -> bool: return is_equal_approx(float(fr.dt), 1.0)),
			"the frame time DAT_00398f70 is 1.0 in every frame (NTSC)")
	var f := _standard_flow()
	f.take_launch()
	f.run.battle = StandardRun.BATTLES
	var rec: Array = rs[0].records
	for n in StandardRun.BATTLES + 1:
		for i in 3:
			f.run.laps[n * 3 + i] = int(rec[4 * n + 1 + i])
	f.goto(GameFlow.RESULTS, 0)
	f.step(PackedInt32Array([0, 0]))                       # the scene's start: RankStan's init and state 0
	var start := _rank_port(f)
	# RankStan's update (FUN_002bce88) does nothing while the goto's dim runs (FUN_001a60c8): the game's dim ends in the new scene
	# (its tasks wait it out), the port's before the scene's start (GameFlow.step); the frames up to it hold the init's values.
	var held := 0
	while held < rs.size() and _rank_game(rs[held]) == start:
		held += 1
	check(held > 0 and held < rs.size(), "the game's RankStan holds its init (%s) while the screen dims (%d frames)" % [start, held])
	if held == 0 or held >= rs.size():
		return
	var frame := int(rs[held].frame) - 1
	var compared := 0
	var bad := 0
	var late := 0
	var last := start
	var was_late := false
	for k in range(held, rs.size()):
		var fr: Dictionary = rs[k]
		for _i in int(fr.frame) - frame:
			last = _rank_port(f)
			f.step(PackedInt32Array([0, 0]))
		frame = int(fr.frame)
		var game := _rank_game(fr)
		var port := _rank_port(f)
		compared += 1
		# A poll that landed in the frame before its update shows the frame before: once, the next frame being equal again.
		var now_late := port != game and not was_late and game == last
		was_late = now_late
		if now_late:
			late += 1
		elif port != game:
			bad += 1
			if bad <= 10:
				print("  frame %d: game %s port %s" % [frame, game, port])
		if int(fr.rankstan[0]) >= GameFlow.RANK_DONE:
			break
	print("RankStan: %d frames compared from the dim's end (%d held), %d differ, %d polls before their frame's update" % [
		compared, held, bad, late])
	check(compared > 100 and bad == 0, "RankStan equals the game frame by frame (%d of %d differ)" % [bad, compared])
	check(late * 20 < compared, "few polls before their frame's update (%d of %d)" % [late, compared])
	check(f.rank_total == f.run.lap_cs(StandardRun.BATTLES) and f.rank_total > 0, "its total is battle 9's record")


## The port's RankStan: state, timer, Start lock, tick, shown, rest, total.
func _rank_port(f: GameFlow) -> Array:
	return [f.rank_state, float(f.rank_timer), float(f.rank_lock), f.rank_tick, f.rank_shown, f.rank_left, f.rank_total]


## A captured RankStan (tools/results_capture.py decode_rankstan) in `_rank_port`'s order (the timer's copy +0x50 left out).
func _rank_game(fr: Dictionary) -> Array:
	var d: Array = fr.rankstan
	return [int(d[0]), float(d[1]), float(d[3]), float(d[4]), int(d[5]), int(d[6]), int(d[7])]
