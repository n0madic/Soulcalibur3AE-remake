extends "res://tests/test_live_bout.gd"
## Tests of the Legend mode's battles in the arcade (docs/05 4.6 "BATTLE RESULT", docs/04 2.2.2 "The Legend mode's cell"), stepped by
## hand as test_live_bout.gd's: BATTLE RESULT over the live victory scene, a challenger over it, a run of player 2, a lost battle,
## the last one.
##
##   godot --headless --path remake --script res://tests/test_live_legend.gd
##
## Regression: BATTLE RESULT opened after the victory scene over its last picture, where the game makes it with the scene
## (sc3_phase5_handler); a run that player 2 started was fought on player 1's side and pad.

const RESULT_TICKS := 5000                 # ticks at most to BATTLE RESULT's end
const LEGEND_SAVE := "user://test_live_legend.bin"
const RESULT_ROWS := 49                    # BATTLE RESULT's timer after its first update (legend_screens2.json)


func _rules() -> void:
	pass


func _runs() -> Array[Callable]:
	return [_legend, _legend_challenge, _legend_side2, _legend_lost, _legend_last]


func _result() -> void:
	LegendFlow.run = null
	LegendFlow.out = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LEGEND_SAVE))
	super()


## A Legend battle won: BATTLE RESULT from phase 5's frame 0 over the winner in motion, the battle scored once; its end takes the
## run to the next battle under the held picture.
func _legend() -> void:
	var v := await _legend_result()
	var f: GameFlow = arc.flow
	var run := LegendFlow.run
	var r := v.bout.round
	var time := func() -> int: return v.bout.vm.gs32(RoundFlow.G_PHASE_TIME)
	var screens := v.legend_screens
	check(r.phase() == 5 and time.call() == 0 and int(screens.result.timer) == RESULT_ROWS,
			"with phase 5's frame 0 (time %d, timer %.0f)" % [time.call(), screens.result.timer])
	check(run.results == [true] and run.battle_sum(1) > 0 and screens.result.left == run.battle_sum(1) and r.winner == -1,
			"the battle won and scored (%d points) before the match's end" % run.battle_sum(1))
	check(viewer() == v and f.launch.is_empty() and screens.is_visible_in_tree(), "over the bout on the screen")
	var clip := v.rigs[0].fm.frame(0)
	var moved := false
	for _k in SPIN_TICKS:
		await _tick()
		moved = moved or v.rigs[0].fm.frame(0) != clip
	check(moved and time.call() == SPIN_TICKS and screens.result.state == LegendResult.EXP_IN, "the winner moves under it (state %d)" % screens.result.state)
	for _k in RoundFlow.NEXT_WINNER:                        # past the phase's own length
		await _tick()
	check(r.phase() == 5 and not r.match_over and r.result_task == screens, "the phase waits for it")
	var n := 0
	var old := v.get_instance_id()
	_grab(true)
	v = null
	screens = null
	while viewer() != null and viewer().get_instance_id() == old and n < MATCH_TICKS:
		_key(KEY_ENTER, n % 2 == 0)
		await _tick()
		n += 1
	_key(KEY_ENTER, false)
	check(run.battle >= 1 and run.results == [true], "scored once")
	var held := 0
	n = 0
	while viewer() == null and n < LOAD_FRAMES:
		held += int(arc._held.visible)
		if f.screen.hold and f.screen.brightness < 1.0:   # (from the arcade's first frame of the dim)
			check(arc._held.visible and arc._fade.color.a == 0.0 and is_equal_approx(arc._dim.color.a, f.screen.black()),
					"the held picture dims (brightness %.2f)" % f.screen.brightness)
		await _tick()
		n += 1
	check(viewer() != null and run.battle == 2 and run.results == [true] and held >= GameFlow.FADE - 2 and grabs == 1,
			"the next battle after the dim over one held picture (%d frames held, %d taken)" % [held, grabs])
	check(not arc._held.visible, "no picture is held over the next battle's load")
	_grab(false)


## A Legend run of player 2 (regression: P1's keys drove its fighter, which the bout put on side 1, and the select picked on P1's
## pad): its fighter on side 2 with its own pad, levels and stats, its win its own; BATTLE RESULT on its keys.
func _legend_side2() -> void:
	var v := await _legend_result(1)
	var run := LegendFlow.run
	var b := v.bout
	check(v.humans == [false, true] and b.vm.gs8(RoundFlow.G_HUMAN_SIDE) == 1 and b.vm.gs8(Bout.G_COMPUTER_SIDE) == 0,
			"the player on side 2 (%s)" % [v.humans])
	check(b.m.s16(P2 + MotionVM.F_ID) == 1 and b.m.s16(P1 + MotionVM.F_ID) == run.entries[1] & 0x7f, "with the picked fighter")
	check(b.karma.fighter == P2 and run.results == [true] and run.battle_sum(1) > 0, "the bonuses and the win are player 2's")
	check(v.legend_screens.won and v.legend_screens.result.left == run.battle_sum(1), "BATTLE RESULT counts them")
	v = null
	await _leave_result([KEY_2, KEY_Y])                     # P2's keys
	check(await _until(func() -> bool: return viewer() != null, LOAD_FRAMES), "the next battle")
	var next := viewer()
	check(run.battle == 2 and next.humans == [false, true], "again on side 2")
	_key(KEY_V, true)                                       # P1's G
	await _fight(next)
	var pad := func() -> int: return next.bout.m.u32(P2 + AiVm.F_PAD)
	check(pad.call() & Pad.G == 0, "player 1's pad does not drive it (%x)" % pad.call())
	_key(KEY_V, false)
	_key(KEY_P, true)                                       # P2's G
	await _tick()
	await _tick()
	check(pad.call() & Pad.G != 0, "player 2's does (%x)" % pad.call())
	_key(KEY_P, false)


## A lost battle counts as lost and the run goes on.
func _legend_lost() -> void:
	var v := await _legend_result(0, 1, false)
	var run := LegendFlow.run
	check(not v.legend_screens.won and run.results == [false] and v.bout.round.match_winner() == 1, "the battle lost (%s)" % [run.results])
	v = null
	await _leave_result()
	check(await _until(func() -> bool: return run.battle == 2 and viewer() != null, LOAD_FRAMES) and run.results == [false],
			"the next battle, the lost one counted once")


## Battle 8's result task ends in the results scene 0x36 with the run's summary.
func _legend_last() -> void:
	var v := await _legend_result(0, LegendRun.BATTLES)
	var run := LegendFlow.run
	var f: GameFlow = arc.flow
	check(run.battle == LegendRun.BATTLES and v.legend_screens.won, "battle 8 won (%d)" % run.battle)
	v = null
	await _leave_result()
	check(await _until(func() -> bool: return f.scene == GameFlow.RESULTS, LOAD_FRAMES) and f.summary is LegendSummary
			and f.summary.run == run and run.results.size() == LegendRun.BATTLES, "the summary of the run (scene %x)" % f.scene)


## The player's Start and A in turn on BATTLE RESULT until its bout has left (Start deals the strengthening's points, A takes them).
func _leave_result(keys := [KEY_ENTER, KEY_Z]) -> void:
	var old := viewer().get_instance_id()
	var n := 0
	while viewer() != null and viewer().get_instance_id() == old and n < RESULT_TICKS:
		_key(keys[n / 2 % 2], n % 2 == 0)
		await _tick()
		n += 1
	for k: Key in keys:
		_key(k, false)
	check(n < RESULT_TICKS, "BATTLE RESULT ends (%d ticks)" % n)


## Battle `battle` of a Legend run of player `player` fought in the arcade, `won` or lost, to the tick its BATTLE RESULT opens; its
## viewer.
func _legend_result(player := 0, battle := 1, won := true) -> BoutViewer:
	LegendFlow.save_path = LEGEND_SAVE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LEGEND_SAVE))
	var f: GameFlow = arc.flow
	while f.key_on > 0:                                # the boot's sound reset, long over when a player joins
		f.step(PackedInt32Array([0, 0]))
	f.player = player
	f.in_game = true
	f.start_mode(GameFlow.MODE_LEGEND)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 1:
		f.step(PackedInt32Array([0, 0]))
	f.take_launch()
	LegendFlow.begin(self, 1, 0, 36)
	if battle > 1:                                         # the run at that battle, as after a challenge (LegendFlow.resume)
		for b in battle:
			LegendFlow.run.next_battle()
			if b > 0:
				LegendFlow.run.results.append(true)
		f.legend_resume = true
	check(await _until(func() -> bool: return viewer() != null, LOAD_FRAMES), "a Legend battle loads")
	var v := viewer()
	await _fight(v)
	_win(v, player if won else 1 - player)
	check(await _until(func() -> bool: return v.legend_screens != null, MATCH_TICKS), "BATTLE RESULT opens")
	return v

## A challenger over BATTLE RESULT: the screen stands (its own test of the window), the winner goes on under it and the phase waits;
## then the versus select, the Legend game kept for its resumption.
func _legend_challenge() -> void:
	var v := await _legend_result()
	var f: GameFlow = arc.flow
	for _k in SPIN_TICKS:
		await _tick()
	var timer: float = v.legend_screens.result.timer
	var clip := v.rigs[0].fm.frame(0)
	f.challenge(1)
	var ticks := 0
	var moved := false
	var stood := true
	while f.challenger >= 0 and ticks < 2 * GameFlow.CHALLENGE_FRAMES:
		await _tick()
		ticks += 1
		moved = moved or v.rigs[0].fm.frame(0) != clip
		stood = stood and v.legend_screens.result.timer == timer
	check(stood and moved and v.bout.round.phase() == 5 and not v.bout.round.match_over,
			"the result stands under a challenger's window, the winner goes on (%d ticks)" % ticks)
	check(f.next_scene == GameFlow.LOAD and f.saved.legend_run != null and f.saved.legend_battle == 1, "the versus select next, battle 1 kept")
