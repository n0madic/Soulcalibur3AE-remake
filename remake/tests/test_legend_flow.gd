extends SceneTree
## Tests of remake/game/legend_flow.gd (LegendFlow: the Legend mode's run screen by screen, docs/04 2.2.2 "The run's rules").
##
##   godot --headless --path remake --script res://tests/test_legend_flow.gd
##
## A run of Mitsurugi against Zasalamel's record with made-up bout results (won on even battles, LegendFlow.skip_bouts) through
## all 8 battles: the intro of each battle, the result screen (LegendResult on the screen's letters: the soul points counted into
## the EXP on Start, LEVEL UP, the pool and Start's distribution), the notice after the lost battle 5, the change screen after the
## won battle 8 (LegendChange: a record with more EXP than the run, Start takes the strengthening), the summary on its title
## window and the table saved.  Then, with the viewer's launcher replaced, the bout a battle hands to the viewer (both sides'
## files, a stage, both stats, the flow scene), when the viewer assets exist.

const SAVE := "user://test_legend_flow.bin"

var failures := 0


func _initialize() -> void:
	LegendFlow.save_path = SAVE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))   # an aborted run's table would change the counts below
	_run_arg()
	_shot_guard()
	_run()
	_launch()
	_arcade()
	_challenge()
	_resume()
	_pad_keys()
	_keys_redraw_only()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _flow() -> LegendFlow:
	var f: LegendFlow = load(LegendFlow.SCENE).instantiate()
	root.add_child(f)
	f.setup()                                                 # _ready comes only with the next frame
	return f


## `_until` with the arcade's flow stepped too (the next battle's dim, the load).
func _until_flow(gf: GameFlow, f: LegendFlow, s: LegendFlow.State, frames := 2000) -> bool:
	for _i in frames:
		if f.state == s:
			return true
		gf.step(_pads())
		f.step()
	return f.state == s


func _until(f: LegendFlow, s: LegendFlow.State, frames := 2000) -> bool:
	for _i in frames:
		if f.state == s:
			return true
		f.step()
	return f.state == s


## Start (Enter) and the A button (Space) each frame until the result screens end: the count at once, the automatic distribution,
## the timers cut once their locks ran out, the change screen's power-up; the frames it took.
func _finish(f: LegendFlow, gf: GameFlow = null, frames := 5000) -> int:
	var n := 0
	while f.state == LegendFlow.State.RESULT and n < frames:
		f.key(KEY_ENTER)
		f.key(KEY_SPACE)
		if gf:
			gf.step(_pads())
		f.step()
		n += 1
	return n


## Start (Enter) each frame until the result screen reaches state `s`.
func _until_result(f: LegendFlow, s: int, gf: GameFlow = null, frames := 3000) -> bool:
	for _i in frames:
		if f.state != LegendFlow.State.RESULT or f.result.state == s:
			break
		f.key(KEY_ENTER)
		if gf:
			gf.step(_pads())
		f.step()
	return f.state == LegendFlow.State.RESULT and f.result.state == s


func _pads() -> PackedInt32Array:
	return PackedInt32Array([0, 0])


## A flow at the Legend mode's select (scene 0x0b) with P1 playing, made the arcade's (GameFlow.current).
func _legend_game() -> GameFlow:
	var gf := GameFlow.new(GameRng.new())
	gf.in_game = true
	gf.player = 0
	gf.mode = GameFlow.MODE_LEGEND
	gf.goto(GameFlow.LOAD, 0)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 2:
		gf.step(_pads())
	GameFlow.current = gf
	return gf


## Under the arcade the run is scene 8's (docs/03 2.4.1 "The Legend run"; the class 0x4bc590 ARENASEL that the port took for a
## course screen has no caller in B03): the select's exit (the curtain closed) starts scene 8 at once; the intro is the battle
## load's (the bout's words cleared, the picture dark until the viewer's BattleLoad opens the curtain and fades it in); a bout goes through the arcade with the overlay's
## words (BATTLE n, VS LEGEND!! in a record battle); its result comes back through GameFlow.bout_done for the result screens; their
## end dims the picture for the next battle, whose intro waits for the dark; battle 8's leads to scene 0x36, which the summary
## ends (scene 0x10).
func _arcade() -> void:
	var gf := _legend_game()
	gf.select_done({"legend": true})
	var n := 0
	while not gf.select_closed() and n < 100:
		gf.step(_pads())
		n += 1
	check(gf.select_closed() and gf.scene == GameFlow.LOAD, "the select's exit closed the curtain (%d frames)" % n)
	LegendFlow.begin(null, 1, 0, 36)
	gf.step(_pads())
	check(n + 1 == GameFlow.SELECT_EXIT_FRAMES, "the exit as long as the other modes' (%d frames)" % (n + 1))
	check(gf.scene == GameFlow.BATTLE and gf.select_exit.is_empty() and gf.screen.brightness > 0.0,
			"the run starts scene 8 at once, without a dim")
	gf.battle_words = {"phase": 5, "result": 3, "hud": true}
	var f := _flow()
	check(f.state == LegendFlow.State.INTRO and f.loading, "the bout waits for its load")
	var got := []
	f.launcher = func(p: BoutSetup) -> void: got.append(p)
	f.step()
	check(not f.loading and not gf.curtain.stopped and gf.battle_words.is_empty(),
			"no bout words; the curtain stays closed until the viewer's battle load")
	check(got.size() == 1 or f.state == LegendFlow.State.DONE, "the bout launches at once (its load draws the Legend intro)")
	var lb := BoutSetup.files("s", "", "")
	lb.humans = [true, false]
	lb.run = {"battle": 1}
	f._launch_viewer(lb)
	var l := gf.launch
	check(l.get("kind") == "bout" and l.get("mode") == GameFlow.MODE_LEGEND and (l.get("picked") as BoutSetup).stage == "s"
			and l.get("humans") == [true, false] and l.get("run") == {"battle": 1}, "under the arcade the bout is the arcade's launch")
	var cp := CreditPrompts.new()
	check(cp._status(gf, 0, GameFlow.MODE_LEGEND, true, 0, "") == "BATTLE 1", "the load's words: BATTLE 1 (%s)" % gf.legend_words)
	gf.launch = {}
	gf.bout_done({"won": true, "winner": 0, "time": 30, "life_scale": 1.0, "life": 200.0, "end": 2})
	check(gf.launch == {"kind": "legend"} and not gf.legend_result.is_empty(), "the bout's end: the result screens")
	gf.launch = {}
	f.free()
	var g := _flow()
	check(g.state == LegendFlow.State.RESULT and g.won and gf.legend_result.is_empty() and g.result.flow == gf and g.result.text == gf.text,
			"the result screens take the arcade's result; the result task is the flow's (its LEVEL UP on the flow's letters)")
	g.result = null
	LegendFlow.run.battle = LegendRun.RECORD_BATTLE - 1
	g._next()
	check(gf.screen.dimming and g.state == LegendFlow.State.INTRO and g.loading and LegendFlow.run.battle == LegendRun.RECORD_BATTLE,
			"the next battle dims the picture, its intro waits")
	n = 0
	while g.loading and n < 200:
		gf.step(_pads())
		g.step()
		n += 1
	check(not g.loading and gf.screen.brightness == 0.0 and gf.screen.mode == 0 and n == GameFlow.FADE + ScreenFade.DIM_TAIL,
			"... to the black, which stays for the viewer's battle load (%d frames)" % n)
	check(LegendFlow.run.rank != 0 and cp._status(gf, 0, GameFlow.MODE_LEGEND, true, 0, "") == CreditPrompts.VS_LEGEND,
			"a record battle's load: VS LEGEND!!")
	LegendFlow.run.battle = LegendRun.BATTLES - 1
	LegendFlow.run.next_battle()
	check(g.words().final and g.words().battle == LegendRun.BATTLES, "battle 8: the final round's word")
	LegendFlow.run.record.exp = 5000                    # between the default rows 6000 and 5000: place 5
	var run := LegendFlow.run
	g.message = "stale"
	g._next()
	check(gf.next_scene == GameFlow.RESULTS and g.state == LegendFlow.State.DONE and LegendFlow.run == null and g.message == "",
			"after battle 8: scene 0x36, the run handed to the arcade's summary (no old message on the way)")
	g.key(KEY_ENTER)                                    # regression: DONE's Enter during the dim ended the game (scene 0x10)
	check(gf.next_scene == GameFlow.RESULTS and gf.ending == 1, "a key during the dim keeps the way to the results (%d)" % gf.next_scene)
	g.free()
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 2:
		gf.step(_pads())
	var m := gf.summary
	check(gf.scene == GameFlow.RESULTS and m != null and m.run == run and m.state == LegendSummary.SLIDE and gf.results_title != null,
			"scene 0x36: the flow's summary (RankKarm) under the LEGEND MODE title")
	n = 0                                               # the change screen asked nothing: the registration's way
	while m.state != LegendSummary.NAME_ENTRY and n < 1000:
		gf.step(PackedInt32Array([GameFlow.PAD_START if n % 2 else 0, 0]))
		n += 1
	check(m.state == LegendSummary.NAME_ENTRY and m.shown == 5000 and m.entry != null,
			"the count, CONGRATULATIONS and the fade lead to the name entry (%d frames)" % n)
	n = 0
	while m.entry.state != LegendNameEntry.INPUT and n < 100:
		gf.step(_pads())
		n += 1
	for p in [GameFlow.PAD_B, 0, GameFlow.PAD_RIGHT, 0, GameFlow.PAD_B, 0]:
		gf.step(PackedInt32Array([p, 0]))               # the flow's pressed and repeat words: A, right, B
	var typed := m.entry._buffer()
	var heard := gf.take_sounds().filter(func(s: Vector3i) -> bool: return s.x == BattleText.SOUND_GLOBAL)
	check(typed == "AB" and heard.has(Vector3i(BattleText.SOUND_GLOBAL, 2, 10)) and heard.has(Vector3i(BattleText.SOUND_GLOBAL, 0, 17)),
			"the name entry on the first pad: AB typed with the global bank's sounds (%s, %s)" % [typed, heard])
	n = 0
	while m.state != LegendSummary.HINT and n < 400:
		gf.step(PackedInt32Array([GameFlow.PAD_START if n % 2 else 0, 0]))
		n += 1
	check(m.state == LegendSummary.HINT and m.registered >= 0 and run.table.records[m.registered].name == "AB"
			and run.table.records[m.registered].id == 1 and run.entry_name == "AB", "the name taken, the run registered (%d frames)" % n)
	var exp: int = run.record.exp
	var place := gf.rankings.legend_place(exp)
	check(m.hint != null and gf.entry_pending() and gf.entry.mask & NameEntry.MASK_MODE and place != Rankings.NOT_RANKED
			and gf.entry_record.exp == exp, "state 6: the hint and FUN_001a25a8, the ranking name entry armed (%d at %d)" % [exp, place])
	n = 0
	while gf.entry_pending() and n < 600:
		gf.step(PackedInt32Array([GameFlow.PAD_START if n % 2 else 0, 0]))
		n += 1
	check(not gf.entry_pending() and gf.rankings.legend[place].value == exp and gf.rankings.legend[place].id == 1
			and gf.rankings.legend[place].name == NameEntry._pad(Roster.name_of(1).to_upper()),
			"Start ends it: the row in LEGEND MODE, the empty name blocked (FUN_002053b8): the fighter's (%d frames)" % n)
	n = 0
	while gf.next_scene != GameFlow.PASSWORD and n < 700:
		gf.step(PackedInt32Array([GameFlow.PAD_START if n % 2 else 0, 0]))
		n += 1
	check(gf.next_scene == GameFlow.PASSWORD and m.done() and run.table.records[0].exp >= run.table.records[1].exp,
			"state 7: the table sorted, scene 0x10 (%d frames)" % n)
	LegendFlow.out = false
	GameFlow.current = null


## The challenge (CHALLENGER AT LEGEND, DAT_0055b768): off, the overlay's CANNOT JOIN and no start; on, a start with a credit
## stops scene 8 for the challenger's window, under which the Legend screens stand (phase 5 waits while DAT_0041974c is set).
func _challenge() -> void:
	var gf := _legend_game()
	gf.free_play = true
	LegendFlow.skip_bouts = true
	LegendFlow.begin(null, 1, 0, 36)
	gf.step(_pads())
	var f := _flow()
	gf.settings.challenger_legend = false
	check(CreditPrompts.rule(gf, 1) == CreditPrompts.Rule.CANNOT and not gf.can_challenge(1), "CHALLENGER AT LEGEND off: CANNOT JOIN")
	gf.settings.challenger_legend = true
	check(CreditPrompts.rule(gf, 1) == CreditPrompts.Rule.OPEN and gf.can_challenge(1), "on: the start joins")
	gf.step(_pads())                                       # scene 8's init: the credit overlay's gate is on after it (GameFlow.gate)
	gf.step(PackedInt32Array([0, GameFlow.PAD_START]))
	check(gf.challenger == 1 and gf.scene == GameFlow.BATTLE, "a challenger stops scene 8")
	var fr := f.frame
	f.step()
	check(f.frame == fr and f.state == LegendFlow.State.INTRO and f.loading, "the next bout waits under the window")
	f.free()
	LegendFlow.skip_bouts = false
	LegendFlow.run = null
	GameFlow.current = null


## The resumption (FUN_001a22e0 -> FUN_003011e8, FUN_001acce8): a challenge in battle 2's result screens keeps the Legend game
## (DAT_00419854 the loaded battle), the champion keeps its Legend fighter in the versus select; its win brings the run back to
## battle 2's start (the EXP of the stopped battle gone, its rows cleared, the human's entrance again) and the same battle's load
## after the dim; the challenger's win ends the Legend game.
func _resume() -> void:
	var gf := _legend_game()
	LegendFlow.skip_bouts = true
	LegendFlow.begin(null, 1, 0, 36)
	gf.step(_pads())
	var f := _flow()
	var run := LegendFlow.run
	check(_until_flow(gf, f, LegendFlow.State.RESULT), "battle 1's bout")   # lost (LegendFlow.skip_bouts)
	var n := _finish(f, gf)
	check(run.battle == 2 and f.state == LegendFlow.State.INTRO, "battle 2's load (the result screens took %d frames)" % n)
	var exp_start: int = run.record.exp
	_until_flow(gf, f, LegendFlow.State.RESULT)
	check(_until_result(f, LegendResult.LEVEL, gf), "battle 2's count")
	check(run.record.exp > exp_start and run.enter[0] == 0 and run.rows[1][0] > 0, "battle 2 won: its EXP counted")
	gf.step(PackedInt32Array([0, GameFlow.PAD_START]))
	check(gf.challenger == 1, "a challenge in its result screens")
	var t := f.result.timer
	var st := f.result.state
	f.key(KEY_ENTER)
	f.step()
	check(f.result.timer == t and f.result.state == st, "the result screen freezes under the challenger's window (DAT_0041974c)")
	for _i in GameFlow.CHALLENGE_FRAMES + 1:
		gf.step(_pads())
	check(gf.mode == GameFlow.MODE_VERSUS and gf.saved.get("mode") == GameFlow.MODE_LEGEND and gf.saved.get("legend_battle") == 2
			and gf.picks[0] == {"id": 1, "k": 0}, "the Legend game kept, its fighter the champion's (%s)" % [gf.picks[0]])
	f.free()
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 2:
		gf.step(_pads())
	gf.take_launch()
	gf.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	for _i in GameFlow.SELECT_EXIT_FRAMES + 1:
		gf.step(_pads())
	gf.take_launch()
	gf.bout_done({"winner": 0})
	check(gf.mode == GameFlow.MODE_LEGEND and gf.legend_run == run and gf.launch == {"kind": "legend"} and gf.screen.dimming,
			"the champion's win resumes the Legend game after the dim")
	check(run.battle == 2 and run.record.exp == exp_start and run.rows[1][0] == 0 and run.results.size() == 1 and run.enter[0] == 1,
			"from battle 2's start, the entrance again")
	gf.launch = {}
	var g := _flow()
	check(g.state == LegendFlow.State.INTRO and g.loading and run.battle == 2 and not LegendFlow.out, "battle 2's load again")
	g.free()
	var h := _legend_game()
	LegendFlow.begin(null, 1, 0, 36)
	h.step(_pads())
	h.step(PackedInt32Array([0, GameFlow.PAD_START]))
	for _i in GameFlow.CHALLENGE_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL + 3:
		h.step(_pads())
	h.take_launch()
	h.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	for _i in GameFlow.SELECT_EXIT_FRAMES + 1:
		h.step(_pads())
	h.take_launch()
	h.bout_done({"winner": 1})
	check(h.mode == GameFlow.MODE_VERSUS and h.saved.is_empty() and h.legend_run == null and h.next_scene == GameFlow.MODE_SELECT,
			"the challenger's win ends the Legend game")
	LegendFlow.skip_bouts = false
	LegendFlow.run = null
	GameFlow.current = null


## Regression: --run= took any fighter id; one outside the table took record 0's place at the registration, and the saved table
## then held an id the next load refused, so every record went back to the default.
func _run_arg() -> void:
	LegendFlow.run = null
	for bad in ["10,0,36", "1,6,36", "1,-1,36", "1,0,10", "1,0", "x,0,36"]:
		check(not LegendFlow.run_arg(bad) and LegendFlow.run == null, "--run=%s refused" % bad)
	check(LegendFlow.run_arg("1,0,-1") and LegendFlow.run != null and LegendFlow.run.record.id == 1 and LegendTable.known(LegendFlow.run.target),
			"--run=1,0,-1: a run with a drawn target")
	LegendFlow.run = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


## Regression: a launch changes the scene inside the frame's ticks; with --screenshot= the frame's last block then asked a flow out
## of the tree for its viewport (null).
func _shot_guard() -> void:
	var f: LegendFlow = load(LegendFlow.SCENE).instantiate()   # out of the tree, as after the launch's scene change
	f.shot_path = "user://unused_shot.png"
	f.shot_frames = 1
	f._process(0.0)
	check(f.shot_frames == 1, "out of the tree the frame ends before the screenshot")
	f.free()


## Regression: a held RIGHT on the status points gave one point (the pad's repeat word +0xc was not made): the press's, then after 18
## frames one every 2.5.
func _held_right(f: LegendFlow) -> void:
	var pool: int = f.result.pool
	var e := InputEventKey.new()
	e.keycode = KEY_RIGHT
	e.physical_keycode = KEY_RIGHT                     # (Pad.held reads the physical key)
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	f.key(KEY_RIGHT)
	var at := []
	for i in 24:
		var was: int = f.result.pool
		f.step()
		if f.result.pool != was:
			at.append(i)
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	check(at == [0, 18, 21, 23], "a held RIGHT repeats: points on the frames %s" % [at])
	for i in at.size():
		f.key(KEY_LEFT)
		f.step()
	check(f.result.pool == pool, "and LEFT takes them back")


func _run() -> void:
	LegendFlow.skip_bouts = true
	LegendFlow.start_run(1, 0, 36)
	var run := LegendFlow.run
	var f := _flow()
	check(f.state == LegendFlow.State.INTRO and run.battle == 1 and not run.is_record_battle(), "the first battle's intro")
	var exp_before := 0
	var level_letters := false
	for b in range(1, LegendRun.BATTLES + 1):
		check(run.battle == b and f.state == LegendFlow.State.INTRO and f.label.text == "", "battle %d: its bout next" % b)
		check(_until(f, LegendFlow.State.RESULT, 1), "battle %d: the bout launches at once" % b)
		var won := b % 2 == 0
		var sum := run.battle_sum(b)
		check(f.won == won and run.results.size() == b and f.result.left == sum and f.result.state == LegendResult.ROWS
				and f.result.flow == null and f.result.text == f.letters, "battle %d: the result and its soul points" % b)
		check(not f.letters.draws.is_empty() and f.label.text == "" and f.result.windows().size() == 1,
				"battle %d: the screen's texts on its letters, the title window" % b)
		var lv_before := Legend.level(exp_before)
		for _i in 3000:
			if f.result.state == LegendResult.POINTS:
				break
			f.key(KEY_ENTER)
			f.step()
			level_letters = level_letters or not f.letters.tasks.is_empty()
		if b == 2:
			_held_right(f)
		check(f.result.state == LegendResult.POINTS and run.record.exp == exp_before + sum, "battle %d: Start counts the %d points at once" % [b, sum])
		exp_before = run.record.exp
		check(run.pool == Legend.level_points(run.record.exp, lv_before) and run.record.lv == Legend.level(run.record.exp)
				and f.result.list != null and f.result.clock != null, "battle %d: the status points of the levels gained (Lv %d -> %d: %d)"
				% [b, lv_before, run.record.lv, run.pool])
		var pool := run.pool
		var sum_before := 0
		for v in run.record.stats:
			sum_before += v
		if b == LegendRun.RECORD_BATTLE:
			check(_until_result(f, LegendResult.NOTICE) and LegendFlow.table.record_of(36).wins == 5,
					"battle 5 lost: the notice, the record's win counted")
		var r := LegendFlow.table.record_of(1)
		var before: int = r.exp
		if b == LegendRun.BATTLES:
			check(_until_result(f, LegendResult.CHANGE) and f.result.change is LegendChange and f.result.change.kind == LegendChange.KIND_CHOICE,
					"battle 8 won short of the record's EXP: the change screen's choice")
		var n := _finish(f)
		var sum_after := 0
		for v in run.record.stats:
			sum_after += v
		check(sum_after == sum_before + pool and run.pool == pool,
				"battle %d: Start distributes the %d points, the run's word kept (%d frames)" % [b, pool, n])
		if b == LegendRun.BATTLES:
			check(r.exp > before and run.answer == LegendRun.ANSWER_UP, "Start takes the strengthening: the record's EXP %d -> %d" % [before, r.exp])
	check(level_letters, "LEVEL UP on the screen's letters")
	check(f.state == LegendFlow.State.SUMMARY and f.summary != null and f.results_title != null and f.results != null
			and f.summary.text == f.letters, "after battle 8 the summary on its title window")
	var saved := LegendTable.new()
	check(saved.load_from(SAVE) and saved.record_of(36).wins == 5 and saved.record_of(1).exp == LegendFlow.table.record_of(1).exp, "the table saved")
	var n := 0
	while f.summary.state != LegendSummary.HINT and n < 400:
		f.key(KEY_ENTER)
		f.step()
		n += 1
	check(f.summary.state == LegendSummary.HINT and f.summary.shown == run.record.exp and f.summary.hint_text() == LegendSummary.HINT_UP
			and not f.letters.draws.is_empty() and f.results.windows().size() == 2, "the count, then the hint of a strengthened record (%d)" % n)
	root.remove_child(f)                                     # the summary's end goes to the select only in the tree
	n = 0
	while f.state != LegendFlow.State.DONE and n < 700:
		f.step()
		n += 1
	check(f.state == LegendFlow.State.DONE and LegendFlow.run == null, "the summary's end (%d frames)" % n)
	f.free()
	LegendFlow.skip_bouts = false


## The pads by physical keys (regression: the logical keycode was looked up in game/arcade.gd's physical table, so another
## layout's keys missed it), a key event without a physical key by its code, Enter as Start and Space as A; P2's keys when the
## arcade's player is on side 2; ResultsView on the flow's own summary.
func _pad_keys() -> void:
	LegendFlow.start_run(1, 0, 36)
	var f := _flow()
	f.summary = LegendSummary.new(LegendFlow.run)
	f.summary.set_state(LegendSummary.NAME_ENTRY)
	f.state = LegendFlow.State.SUMMARY
	f.key(KEY_W, "", KEY_Z)                                  # an AZERTY's physical Z (its label W): the arcade's A button
	var a := f._pad
	f._pad = 0
	f.key(KEY_Z, "", KEY_W)                                  # its label Z sits on the physical W: no button
	var none := f._pad
	f._pad = 0
	f.key(KEY_X)
	check(a == GameFlow.PAD_A and none == 0 and f._pad == GameFlow.PAD_B, "the pad by physical keys (%d %d %d)" % [a, none, f._pad])
	f._pad = 0
	f.key(KEY_ENTER)
	f.key(KEY_SPACE)
	check(f._pad == GameFlow.PAD_START | GameFlow.PAD_A, "Enter is Start, Space A (%x)" % f._pad)
	var gf := _legend_game()
	gf.goto(GameFlow.BATTLE, 0)
	gf.step(_pads())
	gf.player = 1
	check(f.pad_bits(KEY_I) == GameFlow.PAD_UP and f.pad_bits(KEY_UP) == 0, "the player on side 2: P2's keys")
	f._pad = 0
	f._input(_joy(0, JOY_BUTTON_X))                          # joypad 1 is not the player's
	var other := f._pad
	f._input(_joy(1, JOY_BUTTON_Y))
	check(other == 0 and f._pad == GameFlow.PAD_B, "the player on side 2: joypad 2 (%x %x)" % [other, f._pad])
	GameFlow.current = null
	f.results_title = ResultsScreen.title_window(ResultsScreen.KIND_LEGEND)
	var v := ResultsView.new(f)
	check(v.windows().size() == 1 and v.windows()[0] == f.results_title, "ResultsView on the flow's own summary and title")
	v.free()
	f.free()
	LegendFlow.run = null


func _joy(device: int, button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = button
	e.pressed = true
	return e


## A task of the screen's letters counting its steps.
class CountTask:
	extends BattleText.Task
	var steps := 0

	func step(_bt: BattleText) -> void:
		steps += 1


## Regression: `key()` ran the screen's letters one frame more on each key event (the banners sped up under key presses); only a
## step() runs them, once a frame.
func _keys_redraw_only() -> void:
	LegendFlow.start_run(1, 0, 36)
	var f := _flow()
	f.summary = LegendSummary.new(LegendFlow.run)
	f.summary.set_state(LegendSummary.NAME_ENTRY)
	f.state = LegendFlow.State.SUMMARY
	var t := CountTask.new()
	f.letters.spawn(t)
	f.step()
	var after_step := t.steps
	for k in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		f.key(k)
	check(after_step == 1 and t.steps == after_step, "keys do not run the letters (step %d, after the keys %d)" % [after_step, t.steps])
	f.step()
	check(t.steps == 2, "the next step runs them once (%d)" % t.steps)
	f.free()
	LegendFlow.run = null


func _launch() -> void:
	if not SelectModel.new().variants_of(1).size():
		print("launch checks skipped (run make import)")
		return
	LegendFlow.start_run(1, 0, 36)
	var got := []
	var f: LegendFlow = load(LegendFlow.SCENE).instantiate()
	f.launcher = func(p: BoutSetup) -> void: got.append(p)
	root.add_child(f)
	f.setup()
	f.step()
	check(got.size() == 1 and LegendFlow.out, "the first frame hands a bout to the launcher")
	if got.size() == 1:
		var p: BoutSetup = got[0]
		var files_ok: bool = ResourceLoader.exists(p.fighter) and ResourceLoader.exists(p.p2) and ResourceLoader.exists(p.stage) and p.motions != ""
		check(files_ok and p.flow == LegendFlow.SCENE, "both sides' files, a stage and the flow scene")
		check(p.legend.size() == 2 and p.legend[0] == PackedByteArray([1, 1, 1, 1]) and p.legend[1] == LegendFlow.run.opponent_record().stats, "both sides' stats")
		check(p.run.get("battle", -1) == LegendFlow.run.battle and LegendFlow.run.battle >= 1,
				"the run's battle n goes to the bout (%s)" % p.run)
		check(p.legend_need == LoadHelp.need_of(LegendFlow.run) and p.legend_hud.get("levels", []).size() == 2,
				"the load's help and intro data: the EXP still needed, both levels")
		BoutViewer.flow_result = {"won": true, "time": 30, "life_scale": 1.0, "life": 200.0, "end": 2,
				"image": Image.create(4, 4, false, Image.FORMAT_RGBA8)}
	f.free()
	var g := _flow()
	check(g.state == LegendFlow.State.RESULT and g.won and g.result.left == LegendFlow.run.battle_sum(1) and BoutViewer.flow_result.is_empty()
			and g.still.texture != null and g.still.visible, "back from the viewer: the result screen over the bout's last frame")
	check(LegendFlow.run.rows[0][0] == 9000 and LegendFlow.run.rows[0][2] == 10000, "the viewer's clock and round result in the rows")
	g.free()
