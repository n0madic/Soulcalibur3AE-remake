extends SceneTree
## Tests of the versus game in the flow (GameFlow: a challenger's stop, the versus select and match, the champion, the
## interrupted game's resumption, VERSUS CONTINUE?, the VS name entry; docs/03 2.4.1 "The versus match end", "A challenger") and of
## remake/engine/versus_record.gd (VersusRecord, the record +0x51e8, docs/05 4.4).
##
##   godot --headless --path remake --script res://tests/test_versus.gd

const IDLE := [0, 0]

var failures := 0


func _initialize() -> void:
	_record()
	_challenge()
	_select_join()
	_select_model_join()
	_select_scene_join()
	_champion_resumes()
	_challenger_wins()
	_vs_continue()
	_vs_entry()
	_texts()
	_event_end()
	_champion_keep_rule()
	_cursors()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _step(f: GameFlow, pads := IDLE, n := 1) -> void:
	for _i in n:
		f.step(PackedInt32Array(pads))


func _record() -> void:
	var r := VersusRecord.new()
	r.add_win(3)
	r.add_win(VersusRecord.INFERNO, 9)
	check(r.wins == 2 and r.streak == 2 and r.beaten[0] == 9 and r.beaten[1] == 3 and r.beaten.size() == 32, "wins, streak, newest first")
	for i in 40:
		r.add_win(100 + i)
	check(r.beaten.size() == 32 and r.beaten[0] == 139 and r.beaten[31] == 108, "the last 32")
	r.clear(true)
	check(r.wins == 42 and r.streak == 0 and r.beaten[0] == 0, "an interrupted champion's clear keeps the wins")
	r.clear()
	check(r.wins == 0, "the loser's clears them")


## A Standard run of side 0 in its battle 3's bout, free play.
func _standard() -> GameFlow:
	var r := GameRng.new()
	r.seed_all(0x55)
	var f := GameFlow.new(r)
	f.player = 0
	f.in_game = true
	f.start_mode(GameFlow.MODE_STANDARD)
	_step(f, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	f.select_done({"human": {"id": 1, "k": 0, "w": 0}})
	_step(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)   # the select's exit closes the curtain
	f.run.battle = 3
	f.take_launch()
	return f


## `f` challenged by side 1 and through the stop into the versus select, the picks made.
func _into_versus(f: GameFlow) -> void:
	_step(f, [0, GameFlow.PAD_START])
	_step(f, IDLE, GameFlow.CHALLENGE_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL + 3)
	f.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	_step(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)   # the select's exit closes the curtain


func _challenge() -> void:
	var f := _standard()
	check(f.can_challenge(1) and not f.can_challenge(0), "the other side may challenge a Standard bout")
	_step(f, [GameFlow.PAD_START, 0])
	check(f.challenger == -1, "the player's own start does not")
	_step(f, [0, GameFlow.PAD_START])
	check(f.challenger == 1 and f.scene == GameFlow.BATTLE, "side 1's start stops the bout")
	# The overlay's challenge (FUN_0019e5e8 in the scene manager) runs before sc3_scene08_update_battle, whose window
	# (FUN_001a88d8) takes its first frame in the start's frame.
	var banners := f.text.tasks.filter(func(t): return t is BattleText.ChallengerBanner)
	check(banners.size() == 1 and banners[0].side == 1 and banners[0].counter == BattleText.ChallengerBanner.LIFE - 1,
			"the window's first frame: NEW CHALLENGER!! from the challenger's side, 1200 visits")
	var before: PackedInt32Array = f.run.clock.duplicate()
	var clock := StandardRun.new_clock()
	clock[StandardRun.C_SECONDS] = 44
	f.bout_done({"winner": -1, "run": {"clock": clock, "score": 2.0}, "image": null})
	check(f.scene == GameFlow.BATTLE and f.phase == GameFlow.PHASE_BOUT and f.run.battle == 3, "the stopped bout's end changes nothing")
	# FUN_0019e7f8 sets mode 0xd without sc3_set_game_mode (the clock not cleared); the resumed battle's match reset
	# FUN_001b1060 restores the copy of the last match decision, so the stopped bout's time is dropped
	check(f.run.clock == before and f.run.clock[StandardRun.C_SECONDS] != 44, "the run's clock stays the battle's start")
	_step(f, IDLE, GameFlow.CHALLENGE_FRAMES - 1)
	check(f.next_scene < 0 and f.challenger == 1, "the stop lasts 0x14a frames after its first (regression: 0x149)")
	_step(f)
	check(f.next_scene == GameFlow.LOAD and f.mode == GameFlow.MODE_VERSUS and f.champion == 0, "then the versus select")
	check(f.saved.mode == GameFlow.MODE_STANDARD and f.saved.run.battle == 3 and f.challenger == -1, "the run is kept")
	_step(f, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	var l := f.take_launch()
	check(l.kind == "select" and l.mode == GameFlow.MODE_VERSUS, "the select of mode 0xd")
	f.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	_step(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)   # the select's exit closes the curtain
	l = f.take_launch()
	check(l.kind == "bout" and l.mode == GameFlow.MODE_VERSUS and l.humans == [true, true], "both humans fight")
	check(f.picks[1].id == 6, "the picks kept")
	var g := _standard()
	g.free_play = false
	_step(g, [0, GameFlow.PAD_START])
	check(g.challenger == -1, "no credit: no challenge")
	_step(g)
	g.step(PackedInt32Array(IDLE), PackedInt32Array([0, 1]))
	_step(g, [0, GameFlow.PAD_START])
	check(g.challenger == 1 and g.credits[1] == 0, "a coin, then the challenge takes it")


## A Standard game of side 0 in its select (scene 0x0b), free play.
func _standard_select() -> GameFlow:
	var r := GameRng.new()
	r.seed_all(0x55)
	var f := GameFlow.new(r)
	f.player = 0
	f.in_game = true
	f.start_mode(GameFlow.MODE_STANDARD)
	_step(f, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	f.take_launch()
	return f


## A challenger in the select (FUN_0019ea20 -> FUN_0019e7f8(0, 0), then sc3_charselect_main's FUN_00261418): the versus at once
## in the running select under the banner; a Standard game at its first pick is not kept (DAT_0041984c 0xd), a continue's re-pick
## is (+0x3de8); no start once the select's exit runs; training's select only with CHALLENGER AT TRAINING.
func _select_join() -> void:
	var f := _standard_select()
	check(f.scene == GameFlow.LOAD and f.can_challenge(1) and not f.can_challenge(0), "the other side may challenge the select")
	_step(f, [0, GameFlow.PAD_START])
	check(f.scene == GameFlow.LOAD and f.next_scene < 0 and f.mode == GameFlow.MODE_VERSUS, "the select's join: mode 0xd, no reload")
	check(f.champion == 0 and f.player == 0 and f.challenger == -1 and f.select_join == 1, "the incumbent the champion, no window")
	check(f.saved.is_empty() and f.run == null, "a Standard game at its first pick is not kept")
	var banners := f.text.tasks.filter(func(t): return t is BattleText.ChallengerBanner)
	check(banners.size() == 1 and banners[0].side == 1 and banners[0].life == BattleText.ChallengerBanner.LIFE_SELECT,
			"NEW CHALLENGER!! from the challenger's side, 180 visits on the select")
	check(not f.can_challenge(1) and CreditPrompts.rule(f, 1) == CreditPrompts.Rule.PLAYS, "both sides play now")
	f.select_join = -1
	f.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	_step(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)
	var l := f.take_launch()
	check(l.kind == "bout" and l.mode == GameFlow.MODE_VERSUS and l.humans == [true, true], "the select's picks: a versus bout")
	# a continue's select (CHARACTER CHANGE AT CONTINUE): the run has begun and is kept
	var g := _standard()
	g.character_change = true
	g.bout_done({"winner": 1, "run": {}})
	_step(g, IDLE, CreditPrompts.CONTINUE_PLAYS + 2)
	_step(g, [GameFlow.PAD_START, 0])
	_step(g, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	check(g.scene == GameFlow.LOAD and g.mode == GameFlow.MODE_STANDARD, "the continue's select")
	_step(g, [0, GameFlow.PAD_START])
	check(g.mode == GameFlow.MODE_VERSUS and g.saved.get("mode", -1) == GameFlow.MODE_STANDARD and g.saved.run.battle == 3,
			"a challenge at the continue's select keeps the run")
	# the select's exit takes no start
	var h := _standard_select()
	h.select_done({"human": {"id": 1, "k": 0, "w": 0}})
	check(not h.can_challenge(1), "no challenge once the select's exit closes the curtain")
	_step(h, [0, GameFlow.PAD_START])
	check(h.mode == GameFlow.MODE_STANDARD and h.select_join < 0, "the start does nothing")
	# training's select: CHALLENGER AT TRAINING
	for on in [false, true]:
		var t := _standard_select()
		t.challenge_training = on
		t.start_mode(GameFlow.MODE_TRAINING)
		_step(t, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
		t.take_launch()
		check(t.scene == GameFlow.LOAD and t.can_challenge(1) == on, "training's select: a join only with the setting (%s)" % on)
		_step(t, [0, GameFlow.PAD_START])
		check((t.mode == GameFlow.MODE_VERSUS) == on and t.saved.is_empty(), "training's game ends at its select (%s)" % on)


## SelectModel.versus_join (FUN_00261418): both sides choose again on their own pads with a fresh 40 seconds.
func _select_model_join() -> void:
	var m := SelectModel.new()
	m.solo(0)
	m.confirmed[0] = true
	m.seconds = 3
	m.versus_join()
	check(m.confirmed == [false, false] and m.no_pick == [false, false] and m.second == -1, "the Standard select: both sides choose")
	check(m.seconds == SelectModel.TIMER_SECONDS and m.timer_running, "a fresh 40 seconds")
	check(m.picks(1) and m.preview_id(1) == Roster.SIDE_START[1] and m.k[1] == 1, "the challenger's cursor and preview: Tira in costume B")
	m = SelectModel.new()
	m.legend_mode(LegendTable.new())
	m.confirmed[0] = true
	m.versus_join()
	check(m.legend.is_empty() and m.legend_table == null and m.second == -1 and not m.follow and not m.waiting(1),
			"the Legend mode's select: a versus pick")
	m = SelectModel.new()
	m.training_mode(1)
	m.versus_join()
	check(m.second == -1 and m.driven(1) == 1 and m.driven(0) == 0, "training's: each side its own pad")
	# FUN_00261418's control 2: the second pick had begun, so its side goes back to its new start; the player's cursor stays
	m = SelectModel.new()
	m.training_mode(0)
	var rand := func() -> float: return 0.0
	var rand_int := func() -> int: return 0
	m.cursor = [Roster.cell_of(1), Roster.cell_of(2)]
	m.k = [2, 3]
	m.confirm(0, rand, rand_int)
	for _i in 2:
		m.step(rand, rand_int)
	m.versus_join()
	check(m.new_cursor == [false, true] and [m.seconds, m.timer_frames] == [40, 1], "its cursor made anew, the timer's first step")
	check(m.cursor == [Roster.cell_of(1), Roster.cell_of(0x23)] and m.k == [2, 1],
			"the computer's side, its pick begun, back on Tira (%s, %s)" % [m.cursor, m.k])
	m.cursor[1] = m.cursor[0]                          # both cursors on one cell: full size in the join's frame, a pulse after it
	var v := SelectView2D.new(m)
	v.cell_state[Roster.cell_of(5)] = SelectView2D.FULL
	v._cells_step()
	check(v.cell_state == {m.cursor[0]: SelectView2D.FULL} and v.cursor_t[1] == SelectView2D.CURSOR_PHASE, "the cells anew (%s)" % v.cell_state)
	v._cells_step()
	check(v.pulsing_cell() == m.cursor[0], "the shared cell pulses from the next frame on")
	v.free()
	m = SelectModel.new()                              # player 1 joins player 2's Legend select: the same with side 0
	m.legend_mode(LegendTable.new(), 1)
	m.cursor[1] = Roster.cell_of(2)
	m.k[1] = 3
	m.confirm(1, rand, rand_int)
	for _i in 2:
		m.step(rand, rand_int)
	check(m.cursor[0] == Roster.cell_of(2), "the second pick on player 2's cell")
	m.versus_join()
	check(m.legend.is_empty() and m.second == -1 and not m.waiting(0) and m.driven(1) == 1 and m.confirmed == [false, false],
			"player 2's Legend select: a versus pick")
	check(m.cursor == [Roster.cell_of(Roster.SIDE_START[0]), Roster.cell_of(2)] and m.k == [0, 3],
			"side 0 back on its start in its own variant (%s, %s)" % [m.cursor, m.k])


## select.gd takes the flow's join (no assets): the stage select ends, the training's second pick goes, state 4's wait starts over.
func _select_scene_join() -> void:
	load("res://select/select.gd")                        # the base loaded first, as the subclass resolves it by path
	var s := GDScript.new()
	s.source_code = "extends \"res://select/select.gd\"\nfunc _refresh() -> void:\n\tpass\n"
	if s.reload() != OK:
		check(false, "the quiet subclass of select.gd compiles")
		return
	var sc: Control = s.new()
	var gf := GameFlow.new()
	gf.scene = GameFlow.LOAD
	gf.player = 0
	gf.in_game = true
	gf.mode = GameFlow.MODE_TRAINING
	GameFlow.current = gf
	sc.model.training_mode(0)
	sc.model.confirmed = [true, true]
	sc.phase = 1                                          # Phase.STAGE
	sc._wait = SelectModel.STAGE_WAIT
	gf.bgm.set_volume(sc.STAGE_MUSIC_LEVEL)               # the stage select's music, its loops on (state 5)
	gf.bgm.buses.set_slider(1.0, SoundBus.SLIDERS - 1, 1)
	gf.mode = GameFlow.MODE_VERSUS
	gf.select_join = 1
	sc._tick()
	check(gf.select_join == -1 and sc.phase == 0 and sc._wait == 0, "the join taken: back to the fighters, the wait from 0")
	check(sc.model.second == -1 and sc.model.confirmed == [false, false] and sc.model.timer_running, "both choose again")
	check(sc.model.fighter_frames == 0 and sc.model.timer_frames == 1, "of the join's frame only the timer runs (%d, %d)"
			% [sc.model.fighter_frames, sc.model.timer_frames])
	check(sc._stage_side() == 1, "the challenger picks the stage")
	check(is_equal_approx(gf.bgm.target, 0.56) and is_equal_approx(gf.bgm.step_size, (0.56 - 0.35) / 60.0) and not gf.bgm.stop_at_end
			and gf.bgm.buses.target[SoundBus.SLIDERS - 1] == 0.0,
			"FUN_002609f0: the music back up in 60 frames (%s by %s), the stage's loops off" % [gf.bgm.target, gf.bgm.step_size])
	gf.bgm.fade(-1.0, 0.25, 10, false)                    # a join in the fighters' select leaves the music alone
	gf.select_join = 1
	sc._versus_join(gf)
	check(is_equal_approx(gf.bgm.target, 0.25), "no stage select, no fade (%s)" % gf.bgm.target)
	GameFlow.current = null
	sc.free()


func _champion_resumes() -> void:
	var f := _standard()
	_into_versus(f)
	f.take_launch()
	f.bout_done({"winner": 0})
	check(f.versus[0].wins == 1 and f.versus[0].beaten[0] == 6 and f.versus[1].wins == 0, "the champion's win counted")
	check(f.vs_offer[1] != null and f.vs_offer[0] == null, "the loser's VERSUS CONTINUE?")
	check(f.mode == GameFlow.MODE_STANDARD and f.player == 0 and f.saved.is_empty() and f.run.battle == 3, "the run resumes")
	var l := f.take_launch()
	check(l.kind == "bout" and l.battle == 3 and l.human.id == 1 and l.opponent == f.run.opponents[3], "its battle 3 again")


func _challenger_wins() -> void:
	var f := _standard()
	_into_versus(f)
	f.take_launch()
	f.bout_done({"winner": 1})
	check(f.champion == 1 and f.player == 1 and f.saved.is_empty() and f.versus[1].wins == 1, "the challenger is the champion")
	check(f.next_scene == GameFlow.MODE_SELECT and f.vs_offer[0] != null, "its mode select, the loser's offer")
	_step(f, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	check(f.scene == GameFlow.MODE_SELECT and f.can_challenge(0) and not f.can_challenge(1), "the loser may come back")
	_step(f, [GameFlow.PAD_START, 0])
	check(f.next_scene < 0 and f.challenger == 0 and f.vs_offer[0] == null, "at the mode select the join waits")
	# the mode select's update (sc3_modeselect_versus_join) runs after the overlay's challenge: its frame 0 is the start's
	var b := f.text.tasks.filter(func(t): return t is BattleText.ChallengerBanner)
	check(b.size() == 1 and b[0].side == 0, "... with its banner from the challenger's side")
	var menu := f.menu
	_step(f, [0, GameFlow.PAD_RIGHT], GameFlow.JOIN_FRAMES)                 # its count past 0x77 at the 121st frame
	check(f.next_scene < 0 and f.menu == menu, "its menu stands for 0x78 frames")
	_step(f)
	check(f.next_scene == GameFlow.LOAD and f.mode == GameFlow.MODE_VERSUS and f.champion == 1,
		"then the versus (sc3_modeselect_versus_join)")
	check(f.saved.is_empty(), "nothing interrupted")


## What the selects keep of the cursors (+0x235e / +0x2360, GameFlow.cursors).  Regression: every select opened on the RANDOM cell.
func _cursors() -> void:
	var fresh := [Roster.new_start(0), Roster.new_start(1)]
	var r := GameRng.new()
	r.seed_all(0x55)
	var f := GameFlow.new(r)
	f.cursors = [{"code": 5, "k": 2}, {"code": 6, "k": 3}]
	f.join(0)
	check(f.cursors == fresh, "a join outside a game: both sides' new starts (%s)" % [f.cursors])
	f = _standard()
	f.cursors = [{"code": 1, "k": 4}, {"code": 7, "k": 2}]
	_step(f, [0, GameFlow.PAD_START])
	check(f.cursors == [{"code": 1, "k": 4}, Roster.new_start(1)], "a challenger's own new start, the player's cell kept (%s)" % [f.cursors])
	_step(f, IDLE, GameFlow.CHALLENGE_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL + 3)
	var left := [{"code": 1, "k": 4}, {"code": 6, "k": 2}]
	f.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "starts": left,
			"sides": [{"id": 1, "k": 4}, {"id": 6, "k": 2}]})
	_step(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)
	check(f.cursors == left, "the select's cells kept (%s)" % [f.cursors])
	f.take_launch()
	f.bout_done({"winner": 1})
	_step(f, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	_step(f, [GameFlow.PAD_START, 0])
	check(f.challenger == 0 and f.cursors == left, "the loser on its VERSUS CONTINUE? offer keeps its cell (%s)" % [f.cursors])
	# select.gd starts there, the champion kept on its cell with CHARACTER CHANGE AT VS GAME off
	_step(f, IDLE, GameFlow.JOIN_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL + 3)
	check(f.scene == GameFlow.LOAD and f.mode == GameFlow.MODE_VERSUS, "the versus select")
	f.character_change_vs = false
	load("res://select/select.gd")
	var s := GDScript.new()
	s.source_code = "extends \"res://select/select.gd\"\nfunc _refresh() -> void:\n\tpass\n"
	if s.reload() != OK:
		check(false, "the quiet subclass of select.gd compiles")
		return
	var sc: Control = s.new()
	if sc.model.available_cells().size() > 3:
		sc._take_flow(f)
		check(sc.model.cursor == [Roster.cell_of(1), Roster.cell_of(6)] and sc.model.k == [4, 2] and sc.model.confirmed == [false, true],
				"the select starts on the kept cells, the champion's chosen (%s, %s, %s)" % [sc.model.cursor, sc.model.k, sc.model.confirmed])
		check(sc.model.starts() == left, "and hands them on (%s)" % [sc.model.starts()])
	else:
		print("the select scene's start skipped (run make import)")
	sc.free()


func _vs_continue() -> void:
	var f := _standard()
	_into_versus(f)
	f.take_launch()
	f.bout_done({"winner": 1})
	var c: GameFlow.Count = f.vs_offer[0]
	_step(f)
	check(c.count == 9, "the count shows 9 on its first frame")
	var n := 1
	while f.vs_offer[0] != null and n < 2000:
		_step(f)
		n += 1
	check(n == 911, "and runs out after 911 frames (%d)" % n)


func _vs_entry() -> void:
	var f := _standard()
	_into_versus(f)
	f.take_launch()
	f.bout_done({"winner": 0})
	var e := f.entry
	check(e != null and e.mask == NameEntry.MASK_VS and e.place == 7 and f.entry_side == 0, "1 win: the VS list's 8th")
	while e.state == NameEntry.INTRO:
		_step(f)
	_step(f, [0x200, 0])
	_step(f)
	_step(f, [GameFlow.PAD_START, 0])
	var r: Dictionary = f.rankings.vs[7]
	check(r.name == "A         " and r.wins == 1 and r.id == 1 and f.rankings.vs[8].name == Rankings.default_name(7), "written at END %s" % [r])
	# the Standard results rank a champion's wins too
	f.run.battle = StandardRun.BATTLES
	f.take_launch()
	f.bout_done({"winner": 0, "run": {}})
	f.screen.end_dim()                                 # (the staff roll's goto left)
	f.goto(GameFlow.RESULTS, 0)
	_step(f)
	while f.rank_state < GameFlow.RANK_ENTRY:
		_step(f)
	check(f.entry.mask == NameEntry.MASK_MODE | NameEntry.MASK_VS and f.entry_record.wins == 1, "both lists in the results")
	# scene 0x10 arms the VS list for the human of a lost run alone (FUN_0019bf88: not with its code 5, a cleared run's picture).
	# Regression: a cleared run's human entered the name twice
	f.entry = null
	f.goto(GameFlow.PASSWORD, 0)
	_step(f)
	check(f.scene == GameFlow.PASSWORD and f.password_kind == 1 and f.entry == null, "a cleared run's scene 0x10: no second name entry")
	var lost := _standard()
	lost.take_launch()
	lost.human_pick = {"id": 1, "k": 0}
	lost.versus[lost.player].wins = 3
	lost.goto(GameFlow.PASSWORD, 0)
	_step(lost)
	check(lost.password_kind == 0 and lost.entry != null and lost.entry.mask == NameEntry.MASK_VS and lost.entry_record.wins == 3,
			"a lost run's: the VS list")
	var g := _standard()
	g.versus[0].wins = 3
	g.cont.arm()
	g.phase = GameFlow.PHASE_CONTINUE
	g.phase_frame = CreditPrompts.CONTINUE_PLAYS + 2
	_step(g, [GameFlow.PAD_START, 0])
	check(g.versus[0].wins == 0, "a continue clears the record")


## The texts of a versus game: no screen text under the banner, the credit overlay's CHAMPION / CHALLENGER lines (CreditPrompts,
## by the records: blank before the champion's first win) and the loser's VERSUS CONTINUE? count.
## A versus under EVENT MODE ends with the result code 5 (RoundFlow.match_code): the win counted and the VS name entry armed as
## for result 1, then phase 9's game over (FUN_001ad488 case 5): no VERSUS CONTINUE?, no resumption, no mode select.
func _event_end() -> void:
	var f := _standard()
	_into_versus(f)
	f.take_launch()
	f.event_mode = true
	f.bout_done({"winner": 1, "code": RoundFlow.MATCH_CLEARED})
	check(f.versus[1].wins == 1 and f.versus[0].wins == 0 and f.entry != null and f.entry_side == 1, "EVENT MODE: the win counted, the VS entry")
	check(f.vs_offer[0] == null and f.vs_offer[1] == null and f.phase == GameFlow.PHASE_GAME_OVER and f.next_scene < 0,
			"... no offer, phase 9")
	_step(f, IDLE, GameFlow.GAME_OVER_FADE + 2)
	check(f.next_scene == GameFlow.PASSWORD, "then scene 0x10 (%d)" % f.next_scene)
	var g := _standard()
	_into_versus(g)
	g.take_launch()
	g.bout_done({"winner": 1, "code": RoundFlow.MATCH_VERSUS})
	check(g.next_scene == GameFlow.MODE_SELECT and g.vs_offer[0] != null, "result 1: the champion's mode select")


## sc3_charselect_main's champion keep: mode 0xd, a champion, CHARACTER CHANGE AT VS GAME and EVENT MODE off, and not after the
## mode select with no versus win.
func _champion_keep_rule() -> void:
	var sel: GDScript = load("res://select/select.gd")
	var gf := GameFlow.new()
	gf.mode = GameFlow.MODE_VERSUS
	gf.champion = 0
	gf.versus[0].add_win(4)
	gf.previous = GameFlow.MODE_SELECT
	check(sel.keeps_champion(gf), "a champion with a win keeps its fighter")
	gf.event_mode = true
	check(not sel.keeps_champion(gf), "not under EVENT MODE")
	gf.event_mode = false
	gf.character_change_vs = true
	check(not sel.keeps_champion(gf), "not with CHARACTER CHANGE AT VS GAME")
	gf.character_change_vs = false
	gf.versus[0].clear()
	check(not sel.keeps_champion(gf), "not after the mode select without a win")
	gf.previous = GameFlow.BATTLE
	check(sel.keeps_champion(gf), "after a stopped bout it does")


func _texts() -> void:
	var arc: GDScript = load("res://game/arcade.gd")
	var f := _standard()
	_step(f, [0, GameFlow.PAD_START])
	check(arc.screen_text(f) == "", "the stop has no screen text: the flow's banner")
	_step(f, IDLE, GameFlow.CHALLENGE_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL + 3)
	f.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	_step(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)   # the select's exit closes the curtain
	f.battle_words = {"phase": 2, "result": 0, "hud": true}
	f.versus[0].wins = 2
	_step(f)
	var t := f.prompts.items.map(func(it): return it.text)
	check("CHAMPION 2 WINS" in t and "CHALLENGER" in t, "CHAMPION / CHALLENGER: %s" % [t])
	f.take_launch()
	f.bout_done({"winner": 1})
	_step(f)
	t = f.prompts.items.map(func(it): return it.text)
	check("VERSUS CONTINUE? 9" in t, "the loser's count: %s" % [t])
