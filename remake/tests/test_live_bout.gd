extends SceneTree
## Tests of the bout that runs on under scene 8's own screens (docs/03 2.4.1): the continue's count and the game over (the phases 8
## and 9, FUN_001ae378 / FUN_001ae680 [B03]) and a challenger's window (FUN_001a88d8), from the game's code.
##
##   godot --headless --path remake --script res://tests/test_live_bout.gd
##
## Regression: the arcade closed the viewer at the match's end and at a challenger's start and showed the bout's darkened last
## picture under those screens, where the game's fighters stay in motion and the director's camera circles the loser (mode 6) or
## watches the player that held the cabinet (mode 8).  The fighters went on under a scene's dim, where the game holds the picture and
## stops them (dim_attract1.json).  The rules run on a bare Bout; the arcade's own run needs the viewer assets (make import): the
## arcade and its viewer are stepped by hand, one tick a frame.  The Legend mode's battles: test_live_legend.gd.

const ENTRY := "res://game/arcade.tscn"
const P1 := MotionVM.P1
const P2 := MotionVM.P2
const LOAD_FRAMES := 400                   # frames at most to a new scene of the arcade
const MATCH_TICKS := 2500                  # ticks at most from a K.O. to the phase after the match
const SPIN_TICKS := 60                     # ticks the camera circles before the checks
const SPIN := 11                           # slot 3's types: the circle and the watch
const WATCH := 7
const WATCH_OUT := 0x50                  # its object's eye: the distance to the fighter, from 10 m in (ThrowCamera.watch_step)
const WATCH_FIRST := 9.9673              # ... after the first step

var failures := 0
var arc: Node
var grabs := 0                             # pictures the arcade took (its `grab`)


func _initialize() -> void:
	_rules()
	BoutHarness.dispose_all()
	if SelectModel.new().bout_files(1, 0).is_empty():
		print("the arcade's run skipped (run make import)")
		_result()
		return
	change_scene_to_file(ENTRY)
	_arcade()


## The checks on a bare bout.
func _rules() -> void:
	_locked_victory()
	_result_task()
	_continue_stand()
	_stop()
	_event_mode()


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)


func _result() -> void:
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


# ---- the rules on a bare bout --------------------------------------------------------------------------------------

func _bare(mode := GameFlow.MODE_STANDARD, humans := [true, false]) -> Bout:
	var b := BoutHarness.new_bout()
	b.set_mode(mode)
	b.set_humans(humans)
	b.set_incumbent(0)
	b.match_setup()
	return b


## sc3_phase5_handler under the result lock: its frame 0 runs, then neither a button nor its end counts until the lock is off.
## Regression: a match won in the frame of a challenge would have gone on to the next round or battle under the window.
func _locked_victory() -> void:
	var b := _bare()
	var r := b.round
	var ended := [0]
	r.on_match_end = func() -> bool:
		ended[0] += 1
		return false
	b.m.w16(P2 + RoundFlow.WINS, b.m.s32(P2 + RoundFlow.NEEDED))
	b.m.w8(MotionVM.g(RoundFlow.G_WINNER), -1)         # (no victory scene: a bare bout has no motion files)
	r.set_phase(5)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
	for k in RoundFlow.NEXT_DRAW + 60:
		r.skip_pressed = k > 20
		r.step()
	check(r.phase() == 5 and not r.match_over and ended[0] == 0, "phase 5 does not end under a challenger's lock")
	check(b.vm.gs16(RoundFlow.G_HUD) == 0, "its frame 0 has run (the HUD off)")
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 0)
	r.step()
	check(r.match_over and r.winner == 1 and ended[0] == 1, "without the lock it ends the match, the host asked once")


class Task:
	extends RefCounted
	var over := false
	var ended := 0

	func done() -> bool:
		return over

	func end() -> void:
		ended += 1


## Phase 5's result task (sc3_phase5_handler): made at the frame 0 of a Legend match's end alone, the phase waits for it whatever
## the time or the pad, then ends in the frame that finds it done.
func _result_task() -> void:
	# [mode, match code, DAT_0041971c, lock] -> made
	for c in [[GameFlow.MODE_LEGEND, RoundFlow.MATCH_WIN, 0, 0, true], [GameFlow.MODE_LEGEND, RoundFlow.MATCH_LOSS, 0, 0, true],
			[GameFlow.MODE_LEGEND, RoundFlow.MATCH_CLEARED, 0, 0, true], [GameFlow.MODE_LEGEND, 0, 0, 0, false],
			[GameFlow.MODE_LEGEND, RoundFlow.MATCH_WIN, 1, 0, false], [GameFlow.MODE_LEGEND, RoundFlow.MATCH_WIN, 0, 1, false],
			[GameFlow.MODE_STANDARD, RoundFlow.MATCH_WIN, 0, 0, false]]:
		var b := _bare(c[0])
		var r := b.round
		var made := []
		r.on_result_task = func() -> Object:
			made.append(r.match_winner())
			return Task.new()
		b.m.w16(P1 + RoundFlow.WINS, b.m.s32(P1 + RoundFlow.NEEDED))
		b.m.w8(MotionVM.g(RoundFlow.G_WINNER), -1)     # (no victory scene: a bare bout has no motion files)
		b.m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), c[1])
		b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), c[2])
		r.set_phase(5)
		b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), c[3])
		r.step()
		check(made == ([0] if c[4] else []) and (r.result_task != null) == c[4], "the result task of %s (%s)" % [c, made])
		if not c[4]:
			continue
		var t: Task = r.result_task
		for k in RoundFlow.NEXT_WINNER + 60:
			r.skip_pressed = k > 20
			r.step()
		check(made.size() == 1 and r.phase() == 5 and not r.match_over and t.ended == 0, "the phase waits for it")
		t.over = true
		r.step()
		check(t.ended == 1 and r.result_task == null and r.match_over and r.winner == 0, "it ends with the phase")


## Phase 8's frame 0 (FUN_001ae378) and phase 9's set-up (FUN_001ae370 for both sides).
func _continue_stand() -> void:
	for over_void in [false, true]:
		var b := _bare()
		var r := b.round
		var placed := [0]
		r.place = func(_round: int, _mid: Vector2) -> void: placed[0] += 1
		r.winner = 1
		b.m.w8(P1 + RoundFlow.F_OVER_VOID, int(over_void))
		b.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
		r.show(P1, false)
		r.set_phase(RoundFlow.CONTINUE)
		check(r.xfade.tasks.size() == 1, "phase 8 starts one cross-fade (%d)" % r.xfade.tasks.size())
		r.step()
		check(r.circled == P1, "the camera circles the loser")
		check(placed[0] == int(over_void), "both are placed again only when the loser hangs over a void (%d)" % placed[0])
		check(b.m.s32(P1 + RoundFlow.F_OFFER) == 1 and b.m.s32(P2 + RoundFlow.F_OFFER) == 0, "the offer is the loser's")
		check(b.m.s32(P1 + RoundFlow.F_SHOWN) == 1 and b.m.s32(P2 + RoundFlow.F_SHOWN) == 1, "both are drawn")
		check(b.vm.gs16(RoundFlow.G_HUD) == 0, "the HUD is off")
		r.step()
		check(placed[0] == int(over_void) and r.phase() == RoundFlow.CONTINUE, "its frame 0 alone does it")
		r.set_phase(RoundFlow.GAME_OVER)
		check(b.m.s32(P1 + RoundFlow.F_OFFER) == 0, "phase 9 ends the offer")
		r.step()
		check(r.phase() == RoundFlow.GAME_OVER, "phase 9 stays the flow's")


## A challenger's join, the window's first frame and its end on the bout (FUN_0019ea20, FUN_001a88d8), and the scene's end.
func _stop() -> void:
	for ph in [1, 2, 3]:
		for void_flag in [0, 1]:
			var b := _bare()
			var r := b.round
			var m := b.m
			var stops := []
			r.on_all_sounds = func(streams: bool) -> void: stops.append(streams)
			r.set_phase(ph)
			for f in [P1, P2]:
				m.w8(f + MotionVM.F_FLAGS + 0x1e, 1)
			m.w8(P1 + RoundFlow.F_OVER_VOID, void_flag)
			m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
			b.challenged(1)
			check(b.vm.gs32(RoundFlow.G_RESULT_LOCK) == 1 and b.vm.gs16(HitReact.G_MODE_ID) == GameFlow.MODE_VERSUS, "the lock, mode 0xd")
			check(m.u8(P2 + RoundFlow.F_SIDE_KIND) == 0 and m.s32(P2 + RoundFlow.F_ENTER) == 1, "the joining side is a player's")
			check(b.vm.gs32(MotionVM.G_INCUMBENT) == P1, "the cabinet's holder stays")
			r.challenge_stop()
			check(r.watched == (P1 if ph != 1 and void_flag == 0 else 0),
					"phase %d, void %d: the camera watches the holder in the fight and its hold (0x%x)" % [ph, void_flag, r.watched])
			check(m.u8(P1 + MotionVM.F_FLAGS + 0x1e) == 0 and m.u8(P2 + MotionVM.F_FLAGS + 0x1e) == 0, "no side takes input")
			check(b.vm.gs16(RoundFlow.G_HUD) == 0 and stops == [false], "the HUD off, the voice groups stopped, the streams not")
			b.challenge_over()
			check(b.vm.gs32(RoundFlow.G_RESULT_LOCK) == 0, "the window's end takes the lock off")
			r.leave()
			var t := b.vm.gs32(RoundFlow.G_PHASE_TIME)
			r.step()
			check(b.vm.gs32(RoundFlow.G_PHASE_TIME) == t and r.phase() == ph, "no phase runs once the scene's task is gone")


## A versus match under EVENT MODE ends in phase 9 over its bout; the other matches' ends leave it.
func _event_mode() -> void:
	var f := GameFlow.new(GameRng.new())
	f.in_game = true
	f.player = 0
	f.scene = GameFlow.BATTLE
	f.next_scene = -1
	f.mode = GameFlow.MODE_VERSUS
	f.picks = [{"id": 1, "k": 0}, {"id": 2, "k": 0}]
	var res := {"winner": 0, "code": RoundFlow.MATCH_CLEARED}
	check(not f.runs_on(res), "no bout on the screen: nothing runs on")
	var b := _bare(GameFlow.MODE_VERSUS, [true, true])
	f.live_bout = b
	check(f.runs_on(res) and not f.runs_on({"winner": 0, "code": RoundFlow.MATCH_VERSUS}), "the event's match alone goes on")
	f.bout_done(res)
	check(f.phase == GameFlow.PHASE_GAME_OVER and b.round.phase() == RoundFlow.GAME_OVER, "phase 9 on the flow and on the bout")
	f.live_bout = null


# ---- the arcade ----------------------------------------------------------------------------------------------------

## One tick of the arcade and of its viewer, then the engine's frame.
func _tick() -> void:
	arc._process(arc.TICK)
	var v := viewer()
	if v:
		v._process(arc.TICK)
	await process_frame
	var cur := current_scene
	if cur is BoutViewer:
		cur.set_process(false)


func viewer() -> BoutViewer:
	var v := current_scene as BoutViewer
	return v if v != null and v.is_inside_tree() and v.bout != null else null


## The arcade takes made-up pictures from now on (a headless run has none), counted from 0; or none again.
func _grab(on: bool) -> void:
	grabs = 0
	arc.grab = Callable()
	if on:
		arc.grab = func() -> Image:
			grabs += 1
			return Image.create_empty(4, 4, false, Image.FORMAT_RGB8)


## Ticks until `done`, at most `limit`; whether it came.
func _until(done: Callable, limit: int) -> bool:
	for _k in limit:
		if done.call():
			return true
		await _tick()
	return done.call()


## A fresh game's Standard battle from the select's pick to its viewer.
func _battle() -> BoutViewer:
	var f: GameFlow = arc.flow
	f.player = 0
	while f.key_on > 0:                                # the boot's sound reset, long over when a player joins
		f.step(PackedInt32Array([0, 0]))
	f.in_game = true
	f.start_mode(GameFlow.MODE_STANDARD)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 1:
		f.step(PackedInt32Array([0, 0]))
	f.take_launch()
	var h := SelectModel.new().bout_files(1, 0)
	h.id = 1
	h.k = 0
	h.w = 0
	f.select_done({"human": h})
	check(await _until(func() -> bool: return viewer() != null, LOAD_FRAMES), "a Standard battle loads")
	return viewer()


## The viewer's bout at once in the fight, past the load and the entrances.
func _fight(v: BoutViewer) -> void:
	await _tick()
	var r := v.bout.round
	r.load = null
	v.bout.m.w16(MotionVM.g(MotionVM.G_MODE), BattleLoad.PROFILE_RUN)
	v.loading.clear_tasks()
	r.timer_reset()
	r.set_phase(2)
	for _k in 5:
		await _tick()
	check(r.phase() == 2, "the fight runs (phase %d)" % r.phase())


## Player 1 loses the match by a K.O.
func _lose(v: BoutViewer) -> void:
	var m := v.bout.m
	m.w32(P2 + RoundFlow.NEEDED, 1)
	m.wf(P1 + RoundFlow.LIFE, 0.0)
	m.w32(P1 + RoundFlow.RESULT, 1)


## A phase's camera is on the phase's step: the game's slot counts time + 1 updates in the frame of the phase's time [C captures
## camera_scenes1.json, camera_director3.json, camera_director4.json: the phases 1, 2, 5 and 8].  At rest the port's words are the
## next frame's already, so its slot counts the time itself.  Regression: the port's cameras were one ahead.
func _on_step(v: BoutViewer, slot: int, what: String) -> void:
	var t := v.bout.vm.gs32(RoundFlow.G_PHASE_TIME)
	check(t > 0 and v.bout.m.s32(slot) == t, "%s's camera on the phase's step (%d updates before frame %d)" % [what, v.bout.m.s32(slot), t])


func _slot_type(v: BoutViewer) -> int:
	return v.bout.m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT)


## The arcade's runs, each from the title.
func _runs() -> Array[Callable]:
	return [_window, _window_in_load, _continues, _late_challenge]


func _arcade() -> void:
	await process_frame
	arc = root.get_node("Arcade")
	arc.set_process(false)
	check(await _until(func() -> bool: return arc.flow != null and viewer() == null, LOAD_FRAMES), "the arcade starts")
	for run: Callable in _runs():
		await run.call()
		var held := BoutHarness.playbacks(root)            # (the freed view's: the quit's own drain no longer sees them)
		arc.quit_to_title()
		check(await BoutHarness.released(self, held), "the left view's sounds let go")
	check(await BoutHarness.drain_sounds(self, root), "the sounds let go")
	_result()


## A challenger in the fight: the viewer stays for the window and the dim after it, then the versus select.
func _window() -> void:
	var v := await _battle()
	await _fight(v)
	var f: GameFlow = arc.flow
	var bout := v.bout
	check(f.live_bout == bout, "the flow has the bout on the screen")
	var last := bout.vm.gs32(RoundFlow.G_PHASE_TIME) - 1   # the fight's last frame before the window (the phase machine ran at its end)
	var time := last + 1                                    # the phase time of the tick just run
	f.challenge(1)
	await _tick()
	check(viewer() == v, "a challenger's start leaves the viewer")
	check(_slot_type(v) == WATCH, "the watch camera has slot 3 (type %d)" % _slot_type(v))
	check(not arc._still.visible and not arc._bg.visible and not arc._held.visible, "no picture or background covers the bout")
	var frame := bout.vm.gs32(ThrowCamera.FRAME_COUNT)
	var eye := v.cameras.still_eye
	var ticks := 1
	var behind := {}                                   # [the window's frames, the bout's since the fight] less its camera's updates -> ticks
	var first := [f.challenge_frame, bout.m.s32(v.cameras.stop_slot), snappedf(bout.m.f32(v.cameras.stop_slot + WATCH_OUT), 0.0001)]
	check(first == [1, 1, WATCH_FIRST], "the start's tick is the window's frame 1, its camera one step in [C capture camera_window1.json] (%s)" % [first])
	while f.challenger >= 0 and ticks < 2 * GameFlow.CHALLENGE_FRAMES:
		var updates := bout.m.s32(v.cameras.stop_slot)
		var late := [f.challenge_frame - updates, time - last - updates]
		behind[late] = int(behind.get(late, 0)) + 1
		time = bout.vm.gs32(RoundFlow.G_PHASE_TIME)
		await _tick()
		ticks += 1
	# regression: its camera stood a frame, as those the phase machine starts; the game's counts are equal on every frame read, and its
	# fighters' step is the fight's last one plus the count (test_camera_director.gd `_entrance_clock`)
	check(behind == {[0, 0]: ticks - 1}, "the window's camera on the window's and the bout's frame [C capture camera_window1.json] (%s)" % behind)
	check(ticks == GameFlow.CHALLENGE_FRAMES + 1, "the window's length: its frames 0 .. 0x14a, the last the versus' start (%d ticks)" % ticks)
	var stood := bout.vm.gs32(ThrowCamera.FRAME_COUNT)
	check(viewer() == v and stood == frame + ticks - 2, "the bout ran under all of it, to the scene's end (%d of %d)" % [stood - frame, ticks])
	check(bout.round.phase() == 2, "the fight does not end under it (phase %d)" % bout.round.phase())
	check(v.cameras.still_eye.distance_to(eye) > 1.0, "the camera closed in (%.2f m)" % v.cameras.still_eye.distance_to(eye))
	check(f.saved.get("mode", -1) == GameFlow.MODE_STANDARD and f.saved.run.stats.size() > 0,
			"the run is kept with the player's statistics")
	check(bout.round.left and f.next_scene == GameFlow.LOAD, "the scene's task ends with the dim to the select")
	var dimmed := 0
	v = null                                           # (a freed viewer equals null)
	_grab(true)
	var buses := f.bgm.buses
	buses.set_slider(0.0, SoundBus.SLIDERS - 1, 1)
	await _tick()
	buses.set_slider(1.0, SoundBus.SLIDERS - 1, 4 * GameFlow.FADE)
	dimmed += 1
	while viewer() != null and dimmed < 100:
		check(bout.vm.gs32(ThrowCamera.FRAME_COUNT) == stood, "the fighters stand under the dim (dim_attract1.json)")
		var level := buses.current[SoundBus.SLIDERS - 1]
		await _tick()
		dimmed += 1
		check(f.scene != GameFlow.BATTLE or is_equal_approx(buses.current[SoundBus.SLIDERS - 1] - level, 1.0 / (4 * GameFlow.FADE)),
				"the sound engine's frame goes on under the dim, once a tick (tick %d: %f)" % [dimmed,
				buses.current[SoundBus.SLIDERS - 1] - level])
		check(arc._held.visible == f.screen.hold, "the picture is held as long as the dim runs (tick %d)" % dimmed)
	check(grabs == 1, "one picture taken (%d)" % grabs)
	_grab(false)
	check(dimmed >= GameFlow.FADE - 1 and dimmed <= GameFlow.FADE + 2, "the bout is there until the dim's end (%d ticks)" % dimmed)
	check(f.live_bout == null and not f.bgm.vm, "the leaving viewer gives the flow its bout and its music back")
	check(await _until(func() -> bool: return current_scene != null and current_scene.scene_file_path == arc.SELECT, LOAD_FRAMES),
			"the versus select comes next")


## A challenger in the battle load: the load goes on or waits under the lock, the viewer stays.
func _window_in_load() -> void:
	var v := await _battle()
	for _k in 10:
		await _tick()
	var f: GameFlow = arc.flow
	check(v.bout.round.load != null, "the battle loads")
	f.challenge(1)
	for _k in GameFlow.CHALLENGE_FRAMES - 10:
		await _tick()
	check(viewer() == v and f.challenger == 1 and v.bout.round.watched == 0, "the viewer stays, no watch camera in a load")
	check(await _until(func() -> bool: return current_scene != null and current_scene.scene_file_path == arc.SELECT, LOAD_FRAMES),
			"the versus select comes next")


## A lost match: CONTINUE? over the bout, a start's new battle, the count run out: the game over's fade over the bout.
func _continues() -> void:
	var v := await _battle()
	var f: GameFlow = arc.flow
	for again in 2:
		await _fight(v)
		_lose(v)
		check(await _until(func() -> bool: return f.phase == GameFlow.PHASE_CONTINUE, MATCH_TICKS), "the lost match's phase 8")
		check(viewer() == v and v.bout.round.phase() == RoundFlow.CONTINUE and not v.bout.round.match_over, "over the same bout")
		var finished := f.last_result
		await _tick()
		await _tick()
		var bout := v.bout
		check(_slot_type(v) == SPIN and bout.round.circled == P1, "the camera circles the loser (type %d)" % _slot_type(v))
		check(not arc._still.visible and not arc._bg.visible, "no picture covers the bout")
		check(bout.vm.gs16(RoundFlow.G_HUD) == 0 and v.rigs[0].node.is_visible_in_tree() and v.rigs[1].node.is_visible_in_tree(),
				"both fighters stand there without the HUD")
		var clip := v.rigs[1].fm.frame(0)
		var eye := v.cameras.still_eye
		var moved := false
		for _k in SPIN_TICKS:
			await _tick()
			moved = moved or v.rigs[1].fm.frame(0) != clip
		check(moved and v.cameras.still_eye.distance_to(eye) > 0.05, "the winner moves, the camera turns")
		_on_step(v, v.cameras.stop_slot, "CONTINUE?")
		check(f.cont.count < 10 or f.phase_frame >= SPIN_TICKS, "the count runs")
		check(is_same(f.last_result, finished) and BoutViewer.flow_result.is_empty(), "the flow had the result once")
		if again == 0:                                     # a start with a credit
			var old := v.get_instance_id()
			v = null
			_key(KEY_1, true)
			await _tick()
			_key(KEY_1, false)
			check(await _until(func() -> bool: return viewer() != null and viewer().get_instance_id() != old, LOAD_FRAMES),
					"the start's battle loads")
			check(f.phase == GameFlow.PHASE_BOUT and viewer().continuing == 0, "a continue's, the player alone enters")
			v = viewer()
	while f.phase == GameFlow.PHASE_CONTINUE and f.cont.count > 0:
		f.cont.count -= 1                                  # (the count's own pace: test_standard_run.gd)
	check(await _until(func() -> bool: return f.phase == GameFlow.PHASE_GAME_OVER, 200), "the count runs out")
	await _tick()
	check(viewer() == v and v.bout.round.phase() == RoundFlow.GAME_OVER and _slot_type(v) == SPIN, "the game over fades the same view")
	print("game over: the camera's updates %d, the phase's time %d" % [v.bout.m.s32(v.cameras.stop_slot), v.bout.vm.gs32(RoundFlow.G_PHASE_TIME)])
	check(await _until(func() -> bool: return f.scene == GameFlow.PASSWORD and viewer() == null, 200), "scene 0x10 without the bout")
	check(f.live_bout == null, "the flow has no bout")


## A challenger in the frame a won match's phase 5 starts: its victory scene runs under the lock and the window, the match does not
## end; then the select.
func _late_challenge() -> void:
	var v := await _battle()
	await _fight(v)
	var f: GameFlow = arc.flow
	var r := v.bout.round
	_win(v)
	check(await _until(func() -> bool: return r.phase() == 5 and v.bout.vm.gs32(RoundFlow.G_PHASE_TIME) < 0, MATCH_TICKS), "a won match's phase 5")
	f.challenge(1)
	var ticks := 0
	while f.challenger >= 0 and ticks < 2 * GameFlow.CHALLENGE_FRAMES:
		await _tick()
		ticks += 1
	check(viewer() == v and r.phase() == 5 and r.victory_view == RoundFlow.VIEW_VICTORY and v.bout.vm.gs32(RoundFlow.G_PHASE_TIME) >= ticks - 3,
			"the victory scene runs under the window (time %d of %d)" % [v.bout.vm.gs32(RoundFlow.G_PHASE_TIME), ticks])
	_on_step(v, v.cameras.victory_slot, "the victory scene")
	check(not r.match_over and f.saved.run.battle == 1 and f.next_scene == GameFlow.LOAD, "the match does not end, the versus select comes next")


## Side `s` wins the match by a K.O.
func _win(v: BoutViewer, s := 0) -> void:
	var m := v.bout.m
	var f := [P1, P2]
	m.w32(f[s] + RoundFlow.NEEDED, 1)
	m.wf(f[1 - s] + RoundFlow.LIFE, 0.0)
	m.w32(f[1 - s] + RoundFlow.RESULT, 1)


func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
