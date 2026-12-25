extends SceneTree
## Tests of the character select scene (select/select.gd on engine/select_model.gd) and its hand-over to the viewer's bout.
##
##   godot --headless --path remake --script res://tests/test_select.gd
##
## The scene builds one cell per grid cell, the pads (keys and joypads) move the cursors and step the variants, A / B / K (and
## Space / Enter) confirm from the 30th frame and 121 frames after both the stage select opens (P1's pad moves its cursor,
## Backspace goes back), the timer's run-out confirms the sides still choosing, and a confirm there (from its 30th frame) starts
## the bout: the viewer loads the chosen stage, both fighters
## (P2 included, with its pack) and runs; Backspace there returns to the select.  A flow's bout (the Legend run) returns to the
## flow's scene once the match is over, ending the frame there.  Needs the viewer assets (make import).

const SELECT := "res://select/select.tscn"
const SELECT_SCRIPT := "res://select/select.gd"
const DONE := 5                            # _finish: past the last phase

var failures := 0
var phase := 0
var frames := 0
var first: Node
var chosen := {}                           # the files the select's choice must lead to


func _initialize() -> void:
	_shot_guard()
	_steps_once()
	_flow_guards()
	_legend_player2()
	_training_flag()
	_backgrounds()
	var probe := SelectModel.new()
	if probe.available_cells().size() < 3 or probe.available_stage_cells().size() < 3:
		print("select scene checks skipped (run make import)" if failures == 0 else "FAILED (%d)" % failures)
		quit(1 if failures else 0)
		return
	change_scene_to_file(SELECT)


## Regression (no assets): start() and LegendFlow.begin change the scene inside the frame's ticks; with --screenshot= the frame's
## last block then asked a select out of the tree for its viewport (null).
func _shot_guard() -> void:
	var sc: Control = load(SELECT).instantiate()          # out of the tree, as after that scene change
	sc.shot_path = "user://unused_shot.png"
	sc.shot_frames = 1
	sc._process(0.0)
	check(sc._shot_wait == 0, "out of the tree the frame ends before the screenshot")
	sc.free()


## Regression (no assets): the select took the training's side from --training=SIDE, which the viewer on the same command line
## reads as the training bout's seconds: the viewer's --training=300 put the select in training with side 1 the player, and the
## select's --training=1 made the viewer's bout a training bout with side 0 the human.  The select's flag is --training-side.
func _training_flag() -> void:
	var sc: Control = load(SELECT).instantiate()
	sc._args(PackedStringArray(["--training=300"]))
	check(sc.model.second == -1, "the viewer's --training=300 leaves the select as it is")
	sc._args(PackedStringArray(["--training-side=1"]))
	check(sc.model.second == 0, "--training-side=1: side 1 the player, side 0 the computer's pick (second %d)" % sc.model.second)
	sc.free()


## Regression (no assets): the select drew the Standard background 0038 in every mode; the game loads the mode's
## (sc3_scene0b_init_battle_load's slot 0x26 + FUN_0026a650): 0039 in the Legend mode, 0040 in training.  The flow's mode, or on
## its own the Legend mode and training's picks, choose it.
func _backgrounds() -> void:
	var modes := {GameFlow.MODE_STANDARD: 38, GameFlow.MODE_VERSUS: 38, GameFlow.MODE_ATTRACT: 38, GameFlow.MODE_LEGEND: 39,
			GameFlow.MODE_TRAINING: 40, 3: 40, 0xb: 40, 0x15: 39, 0x19: 39, 0x18: 41, 0x16: 42, 7: 43, 8: 43}
	for m: int in modes:
		check(SelectView3D.background_of(m) == modes[m], "mode 0x%x: background %d (%d)" % [m, modes[m], SelectView3D.background_of(m)])
	for sub: Array in [[0, 38], [1, 42], [2, 39], [3, 39], [4, 38]]:
		check(SelectView3D.background_of(0x14, sub[0]) == sub[1], "mode 0x14 sub-mode %d: background %d" % sub)
	var sc: Control = load(SELECT).instantiate()
	check(sc._mode() == GameFlow.MODE_VERSUS, "on its own both sides pick: versus")
	sc.model.training_mode(0)
	check(sc._mode() == GameFlow.MODE_TRAINING, "on its own training's picks: training")
	sc.model.legend_mode(LegendFlow.load_table())
	check(sc._mode() == GameFlow.MODE_LEGEND, "on its own the Legend mode")
	var gf := GameFlow.new()
	gf.scene = GameFlow.LOAD
	gf.mode = GameFlow.MODE_TRAINING
	GameFlow.current = gf
	check(sc._mode() == GameFlow.MODE_TRAINING, "under the flow its mode")
	GameFlow.current = null
	sc.free()


## Regression (no assets): the select's timed steps run once.  A stage select or a run-out start without files returned at once
## and the next frame tried (and warned) again, 60 times a second.  A subclass counts the calls.
func _steps_once() -> void:
	var s := GDScript.new()
	s.source_code = "extends \"%s\"\nvar opened := 0\nvar started := 0\nfunc stage_select() -> void:\n\topened += 1\nfunc start() -> void:\n\tstarted += 1\n" \
			% SELECT_SCRIPT
	if s.reload() != OK:
		check(false, "the counting subclass of select.gd compiles")
		return
	var sc: Control = s.new()
	sc.model.confirmed = [true, true]
	for _i in SelectModel.STAGE_WAIT + 30:
		sc._tick()
	check(sc.opened == 1, "both fighters chosen: the wait opens the stage select once (%d)" % sc.opened)
	sc.phase = 1                                          # Phase.STAGE
	sc.model.seconds = -1                                 # the stage select's timer has run out
	for _i in 30:
		sc._tick()
	check(sc.started == 1, "the stage select's run-out starts the bout once (%d)" % sc.started)
	sc.model.stage_cell = Roster.GRID_START              # RANDOM: a confirm needs no files
	if sc.model.stage_confirmable() and sc.model.stage_available(sc.model.stage_cell):
		sc._input(_event(KEY_ENTER))
		sc._input(_event(KEY_ENTER))
		check(sc.started == 1, "a press that takes the stage waits for the frame's step (regression: the exit a frame early)")
		sc._tick()
		sc._tick()
		check(sc.started == 2, "... which starts the bout, once (%d)" % sc.started)
	else:
		print("stage press check skipped (run make import)")
	sc.free()


## Regression (no assets): the Legend mode's select took player 1's pad for the picks of a run that player 2 started; the game's
## human is the side that joined (DAT_00419716) [capture select_legend2.json].
func _legend_player2() -> void:
	var s := GDScript.new()
	s.source_code = "extends \"%s\"\nfunc _refresh() -> void:\n\tpass\nfunc _set_view() -> void:\n\tpass\n" % SELECT_SCRIPT
	if s.reload() != OK:
		check(false, "the quiet subclass of select.gd compiles")
		return
	var sc: Control = s.new()
	var gf := GameFlow.new()
	gf.scene = GameFlow.LOAD
	gf.mode = GameFlow.MODE_LEGEND
	gf.player = 1
	GameFlow.current = gf
	sc._take_flow(gf)
	check(sc.model.second == 0 and sc.model.waiting(0) and not sc.model.waiting(1), "player 2's run: side 0 is the second pick")
	if not sc.model.available_cells().is_empty():
		var at: Array = sc.model.cursor.duplicate()
		sc._input(_button(0, JOY_BUTTON_DPAD_RIGHT))
		check(sc.model.cursor == at, "player 1's pad does nothing")
		sc._input(_button(1, JOY_BUTTON_DPAD_LEFT))
		check(sc.model.cursor[1] != at[1] and sc.model.cursor[0] == at[0], "player 2's moves its own pick")
	GameFlow.current = null
	sc.free()


## Regression (no assets): under the arcade's flow L still switched the select to the Legend mode (in training, Standard or
## versus), and once the choices had gone to the flow (its next scene set) the select no longer saw the flow, so a second confirm
## started a bout of its own.
func _flow_guards() -> void:
	var s := GDScript.new()
	s.source_code = "extends \"%s\"\nfunc _refresh() -> void:\n\tpass\n" % SELECT_SCRIPT
	if s.reload() != OK:
		check(false, "the quiet subclass of select.gd compiles")
		return
	var sc: Control = s.new()
	var gf := GameFlow.new()
	gf.scene = GameFlow.LOAD
	gf.mode = GameFlow.MODE_TRAINING
	gf.player = 0
	GameFlow.current = gf
	sc.model.training_mode(0)
	var e := InputEventKey.new()
	e.keycode = KEY_M
	e.pressed = true
	sc._input(e)
	check(sc.model.legend.is_empty() and sc.model.second == 1, "under the flow M keeps the training's picks")
	if not sc.model.available_cells().is_empty():
		var at: Array = sc.model.cursor.duplicate()
		sc._input(_button(1, JOY_BUTTON_DPAD_LEFT))
		sc._input(_event(KEY_J))
		check(sc.model.cursor == at, "training: the other side's pad does nothing")
		sc._input(_button(0, JOY_BUTTON_DPAD_LEFT))
		check(sc.model.cursor[0] != at[0] and sc.model.cursor[1] == at[1], "the player's pad moves its own pick")
	check(sc._flow() == gf and not sc._handed_off(gf), "the flow's select, not handed off")
	_exit_stands(sc, gf)
	gf.goto(GameFlow.BATTLE, 0)                           # select_done's hand-off
	check(sc._flow() == gf and sc._handed_off(gf), "after the hand-off the select still belongs to the flow and starts nothing")
	GameFlow.current = null
	sc.model.normal_mode()
	sc._input(_event(KEY_L))
	check(sc.model.legend.is_empty(), "L (P2's right) leaves the mode")
	sc._input(e)
	check(not sc.model.legend.is_empty(), "on its own M switches to the Legend mode")
	_stage_side_checks(sc, gf)
	sc.free()


## Regression: the stage cursor always read P1's keys outside training; in versus the challenger (the side other than the
## incumbent, GameFlow.player) picks the stage, in training the one human (select_b03.c 1094 .. 1098).
## The select under its exit (FUN_00264ac8): it stands on the picture of the last choice's frame, no step and no input.
## Regression: the timer, the cursors, the windows and the previews went on under the closing curtain.
func _exit_stands(sc: Node, gf: GameFlow) -> void:
	sc.model.timer_running = true
	var first: int = sc.model.timer_frames
	sc._tick()
	check(sc.model.timer_frames != first, "the select runs before its exit")
	gf.select_done({"p1": 1, "k1": 0, "p2": 2, "k2": 0, "stage": 6})
	var was := [sc.model.timer_frames, sc.model.cursor.duplicate(), sc._wait]
	for _i in 10:
		sc._input(_button(0, JOY_BUTTON_DPAD_LEFT))
		sc._input(_event(KEY_RIGHT))
		sc._tick()
	check([sc.model.timer_frames, sc.model.cursor, sc._wait] == was,
			"under its exit the select stands still")
	gf.select_exit = {}


func _stage_side_checks(sc: Control, gf: GameFlow) -> void:
	gf.scene = GameFlow.LOAD
	gf.next_scene = -1
	GameFlow.current = gf
	for t in [[GameFlow.MODE_VERSUS, 0, 1], [GameFlow.MODE_VERSUS, 1, 0], [GameFlow.MODE_TRAINING, 1, 1], [GameFlow.MODE_TRAINING, 0, 0]]:
		gf.mode = t[0]
		gf.player = t[1]
		check(sc._stage_side() == t[2], "mode 0x%x, player %d: side %d picks the stage (%d)" % [t[0], t[1], t[2], sc._stage_side()])
	if not sc.model.available_cells().is_empty() and not sc.model.available_stage_cells().is_empty():
		gf.bgm.set_volume(GameFlow.MUSIC_LEVEL)
		sc.stage_select()                                 # sc3_charselect_main's state 5: the music down to 0.35 in 180 frames
		check(is_equal_approx(gf.bgm.target, sc.STAGE_MUSIC_LEVEL) and not gf.bgm.stop_at_end
				and is_equal_approx(gf.bgm.step_size, (sc.STAGE_MUSIC_LEVEL - GameFlow.MUSIC_LEVEL) / sc.STAGE_MUSIC_FRAMES),
				"the stage select fades the flow's music to 0.35")
	GameFlow.current = null
	check(sc._stage_side() == sc.STAGE_SIDE, "on its own the stage side is STAGE_SIDE")


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _event(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func _key(code: Key) -> void:
	root.push_input(_event(code))


func _button(device: int, button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = button
	e.pressed = true
	return e


func _joy(device: int, button: JoyButton) -> void:
	root.push_input(_button(device, button))


func _stick(device: int, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = JOY_AXIS_LEFT_X
	e.axis_value = value
	root.push_input(e)


## Regression: the cursor stepped once for a held direction.  The game's repeats after 20 frames, then every 12 (the select's
## FUN_0012fc00(20, 12); capture select_versus1.json).
func _held_cursor(sc: Node) -> void:
	var at: Array = sc.model.cursor.duplicate()
	var k: Array = sc.model.k.duplicate()
	var w: Array = sc.model.w.duplicate()
	var e := _event(KEY_RIGHT)
	e.physical_keycode = KEY_RIGHT                     # (Pad.held reads the physical key)
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var was: int = sc.model.cursor[0]
	check(was != at[0], "the press moves at once")
	var moves := []
	for i in 46:
		sc._tick()
		if sc.model.cursor[0] != was:
			was = sc.model.cursor[0]
			moves.append(i)
	check(moves == [20, 32, 44], "Right held: the cursor steps on at 20, 32, 44 (%s)" % [moves])
	e = _event(KEY_RIGHT)
	e.physical_keycode = KEY_RIGHT
	e.pressed = false
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	for i in 30:
		sc._tick()
	check(sc.model.cursor[0] == was, "released: it stays")
	sc.model.cursor = at
	sc.model.k = k
	sc.model.w = w


## The joypads in the fighters' phase, both sides still choosing: the D-pad and the stick move the cursors, Cross steps the
## variant without confirming, Square / Triangle confirm.  Leaves both sides choosing again where they stood.
func _joypads(sc: Node) -> void:
	var at: Array = sc.model.cursor.duplicate()
	var k: Array = sc.model.k.duplicate()
	var w: Array = sc.model.w.duplicate()                   # a variant step puts the costume's weapon back
	_joy(0, JOY_BUTTON_DPAD_RIGHT)
	check(sc.model.cursor[0] != at[0] and sc.model.cursor[1] == at[1], "joypad 1's D-pad moves P1")
	sc.model.cursor[0] = at[0]
	_stick(1, -1.0)
	var moved: int = sc.model.cursor[1]
	_stick(1, -0.9)                                         # held: no second step
	check(moved != at[1] and sc.model.cursor[1] == moved and sc.model.cursor[0] == at[0], "joypad 2's stick moves P2 one cell")
	_stick(1, 0.0)
	sc.model.cursor = at.duplicate()
	var variants: int = sc.model.variants_of(sc.model.fighter_id(0)).size()
	_joy(0, JOY_BUTTON_A)                                   # Cross: G
	check(not sc.model.confirmed.has(true) and (sc.model.k[0] != k[0] or variants < 2), "Cross steps the variant, no confirm")
	_joy(0, JOY_BUTTON_LEFT_SHOULDER)                       # L1: the variant back
	check(sc.model.k[0] == k[0], "L1 steps it back")
	_joy(0, JOY_BUTTON_X)                                   # Square: A
	_joy(1, JOY_BUTTON_Y)                                   # Triangle: B
	check(sc.model.confirmed == [true, true], "Square and Triangle confirm (%s)" % [sc.model.confirmed])
	sc.model.unconfirm()
	sc.model.cursor = at
	sc.model.k = k
	sc.model.w = w


## Both sides confirm (Space, Enter), the select runs the wait of its state 4 into the stage select and then the frames in which the
## stage select takes no confirm.
func _choose(sc: Node) -> void:
	for _i in SelectModel.CONFIRM_FROM:
		sc._tick()
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	_stand(sc)
	for _i in SelectModel.STAGE_WAIT:
		sc._tick()
	for _i in SelectModel.STAGE_CONFIRM_FROM:
		sc._tick()


## Ticks the select, its 3D half too, until both chosen sides stand (SelectModel._place): the frame after the last confirm, once
## their files are in and the smoke has gathered on them (SelectView3D._ready_side counts in the 3D half's frames).
func _stand(sc: Node) -> void:
	for _i in 2000:
		if sc.view:
			sc.view.tick()
		sc._tick()
		if sc.model.both_stand():
			return
		if _i > 2:
			OS.delay_msec(5)
	check(false, "both sides stand")


func _process(_d: float) -> bool:
	if current_scene == null:
		return false
	frames += 1
	if phase == 0 and frames > 3:
		first = current_scene
		check(first.cells.size() == Roster.GRID.size(), "a cell per grid cell (the 30 of the game's grid)")
		check(first.help.visible == DeviceSettings.keyboard, "the key help shows where there is a keyboard only")
		if first.view:                                          # the mode's background; M switches it with the mode
			check(first.view.background_id == 38 and first.get_child(0) == first.view, "versus: background 0038 behind the rest")
			var cur: Array = first.model.cursor.duplicate()
			var ks: Array = first.model.k.duplicate()
			first.model.cursor[0] = Roster.cell_of(1)       # a fighter's cell: its preview's requests (none on RANDOM)
			first._refresh()
			var want: Dictionary = (first.view.sides[0].want as Dictionary).duplicate()
			_key(KEY_M)
			check(first.view != null and first.view.background_id == 39 and first.get_child(0) == first.view,
					"M (the Legend mode): background 0039 behind the rest")
			check(first.view != null and not want.is_empty() and first.view.sides[0].want == want,
					"the new view previews side 0's fighter as the old one did (%s)" % [want])
			_key(KEY_M)
			check(first.view != null and first.view.background_id == 38, "M again: background 0038")
			first.model.cursor = cur
			first.model.k = ks
			first._refresh()
			var gf := GameFlow.new()                             # the select's exit ends the previews' tasks
			gf.scene = GameFlow.LOAD
			gf.select_exit = {"p1": 1}
			var was := GameFlow.current
			GameFlow.current = gf
			first._tick()
			check(not first.view.is_processing(), "the previews stand still under the select's exit")
			GameFlow.current = was
			first.view.set_process(true)
		# regression: a hidden hole let the GridContainer close the gap, so every later cell of the first row moved two columns left
		check(first.cells[4].visible and first.stage_cells[4].visible and first.cells[4].modulate.a == 0.0, "the holes keep their place, unseen")
		check(is_equal_approx(first.cells[Roster.GRID_COLUMNS].position.x, first.cells[0].position.x), "cell 10 starts the second row (x %.0f / %.0f)" % [first.cells[Roster.GRID_COLUMNS].position.x, first.cells[0].position.x])
		# the mode select's A reaches the select no earlier than its 30th frame (select_b03.c masks the confirm buttons)
		first.model.fighter_frames = 0
		_key(KEY_Z)
		_key(KEY_SPACE)
		_joy(1, JOY_BUTTON_X)
		check(not first.model.confirmed.has(true), "no confirm in the first 30 frames")
		var before: Array = first.model.cursor.duplicate()
		_key(KEY_RIGHT)                                         # P1 right
		_key(KEY_J)                                             # P2 left
		check(first.model.cursor[0] != before[0] and first.model.cursor[1] != before[1], "the pads' keys move the cursors")
		var k: int = first.model.k[0]
		_key(KEY_V)                                             # P1 G: next variant
		check(first.model.k[0] != k or first.model.variants_of(first.model.fighter_id(0)).size() < 2, "V (G) steps the variant")
		check(not first.model.confirmed.has(true), "G confirms nothing")
		first.model.cursor = [Roster.cell_of(1), Roster.cell_of(2)]       # Mitsurugi against Mina on Mina's home stage
		first.model.k = [0, 0]
		first._refresh()
		_key(KEY_R)                                             # P1 weapon: the group's second (j = 1)
		check(first.model.weapon_of(0) == 1, "R steps P1's weapon")
		chosen = {"p1": first.model.fighter_path(1, first.model.k[0]), "p2": first.model.fighter_path(2, first.model.k[1]), "k": first.model.k.duplicate()}
		check(chosen.p1 != "" and chosen.p2 != "", "the choice has files: %s / %s" % [chosen.p1, chosen.p2])
		var plain: bool = first.view2d == null                 # the Control grid only without the 2D half's files
		check(plain or first.view2d.ok, "the 2D half is up")
		for _i in SelectModel.CONFIRM_FROM:
			first._tick()
		_key(KEY_Z)                                             # P1 confirms
		check(first.model.confirmed == [true, false] and first.phase == first.Phase.FIGHTERS, "Z (A) confirms P1 only")
		var held: int = first.model.cursor[0]
		_key(KEY_LEFT)
		check(first.model.cursor[0] == held, "a confirmed side's cursor stays")
		_key(KEY_ENTER)                                         # P2 confirms
		check(first.model.both_confirmed() and first.model.timer_running, "Enter confirms P2, the timer runs on")
		_stand(first)
		check(not first.model.timer_running, "it stops once both stand, their files in")
		for _i in SelectModel.STAGE_WAIT - 1:
			first._tick()
		check(first.phase == first.Phase.FIGHTERS, "no stage select before 121 frames")
		first._tick()
		check(first.phase == first.Phase.STAGE and first.stage_grid.visible == plain and not first.fighter_grid.visible, "121 frames later the stage select opens")
		check(first.model.timer_running and first.model.seconds == SelectModel.TIMER_SECONDS, "the stage select's own 40 seconds")
		check(first.stage_cells.size() == Roster.STAGE_GRID.size() and first.model.stage_cell == Roster.GRID_START, "a cell per stage-grid cell, the cursor on RANDOM")
		_key(KEY_RIGHT)                                         # P1 right: the RANDOM cell's right neighbour
		check(first.model.stage_cell == Roster.grid_step(Roster.GRID_START, Roster.DIR_RIGHT), "Right moves the stage cursor (%d)" % first.model.stage_cell)
		_key(KEY_J)                                             # P2's pad does not pick the stage
		_joy(1, JOY_BUTTON_DPAD_LEFT)
		check(first.model.stage_cell == Roster.grid_step(Roster.GRID_START, Roster.DIR_RIGHT) and first.model.cursor[1] == Roster.cell_of(2), "P2's pad moves nothing in the stage select")
		_joy(0, JOY_BUTTON_DPAD_LEFT)
		check(first.model.stage_cell == Roster.GRID_START, "joypad 1's D-pad moves the stage cursor back")
		_key(KEY_ENTER)
		check(first.phase == first.Phase.STAGE, "the stage select takes no confirm in its first 30 frames")
		_key(KEY_BACKSPACE)
		check(first.phase == first.Phase.FIGHTERS and first.fighter_grid.visible == plain and not first.model.confirmed.has(true), "Backspace goes back to the fighters, both choosing")
		_joypads(first)
		_held_cursor(first)
		# the timer's run-out confirms both sides on their cells
		first.model.seconds = 0
		first.model.timer_frames = SelectModel.TIMER_FRAMES - 1
		first._tick()
		check(first.model.both_confirmed() and first.model.cursor == [Roster.cell_of(1), Roster.cell_of(2)], "the run-out confirms both sides where they stand")
		_stand(first)
		for _i in SelectModel.STAGE_WAIT + SelectModel.STAGE_CONFIRM_FROM:
			first._tick()
		# regression: the stage select opened again on the last cell; state 5 starts on the RANDOM cell
		check(first.phase == first.Phase.STAGE and first.model.stage_cell == Roster.GRID_START, "the stage select opens again on RANDOM (%d)" % first.model.stage_cell)
		first.model.stage_cell = Roster.STAGE_GRID.find(Roster.home_stage(2))
		chosen.stage = first.model.stage_path(Vector2i(Roster.home_stage(2), 0))
		_key(KEY_ENTER)                                         # fight
		phase = 1
		frames = 0
	elif phase == 1 and frames > 6:
		var v := current_scene
		check(v != first and v is BoutViewer, "Enter loads the viewer")
		check(v.fighter_path == chosen.p1, "P1 is the chosen fighter: %s" % v.fighter_path)
		check(v.p2_path == chosen.p2 and v.rigs.size() == 2, "P2 is loaded from the select: %s" % v.p2_path)
		check(v.weapon_path.ends_with("weapon_0369.glb") and v.p2_weapon.ends_with("weapon_0376.glb"), "the weapons: %s / %s" % [v.weapon_path, v.p2_weapon])
		check(v.rigs[1].fm.m.s16(v.rigs[1].fm.f + MotionVM.F_ID) == 2 and v.rigs[0].fm.m.s16(v.rigs[0].fm.f + MotionVM.F_ID) == 1, "the fighter ids of the bout are Mitsurugi's and Mina's")
		# regression: the bout's fighters carry the chosen variant and weapon index (the scripts' SUBSTATE_IS / WEAPON_IS read them)
		var f1: FighterMotion = v.rigs[0].fm
		var f2: FighterMotion = v.rigs[1].fm
		check(f1.m.s16(f1.f + 0x232e) == chosen.k[0] and f1.m.s16(f1.f + 0x235a) == 1, "P1 carries its variant %d and weapon index 1 (%d / %d)" % [chosen.k[0], f1.m.s16(f1.f + 0x232e), f1.m.s16(f1.f + 0x235a)])
		check(f2.m.s16(f2.f + 0x232e) == chosen.k[1] and f2.m.s16(f2.f + 0x235a) == 0, "P2 carries its variant %d and weapon index 0 (%d / %d)" % [chosen.k[1], f2.m.s16(f2.f + 0x232e), f2.m.s16(f2.f + 0x235a)])
		check(v.stage_path == chosen.stage and chosen.stage != "", "the stage is the stage select's (Mina's home stage): %s" % v.stage_path)
		check(v.motions_path.ends_with("motions_0608.glb") and v.p2_motions.ends_with("motions_0610.glb"), "the packs are Mitsurugi's and Mina's: %s / %s" % [v.motions_path, v.p2_motions])
		# regression: P2's env passes drew the env map on the model's UVs (black metal): both fighters' run their shader
		var unbound := FighterRig.env_unbound(v.rigs[0].node, v.rigs[0].extras) + FighterRig.env_unbound(v.rigs[1].node, v.rigs[1].extras)
		check(v.rigs[0].env != null and v.rigs[1].env != null and unbound.is_empty(), "both fighters' env passes run their shader (unbound: %s)" % [unbound])
		_key(KEY_BACKSPACE)
		phase = 2
		frames = 0
	elif phase == 2 and frames > 6:
		check(current_scene is Control and current_scene.has_method("start"), "Backspace returns to the select")
		var model: SelectModel = current_scene.model
		if model.variants_of(Roster.RANDOM_ID).is_empty():
			print("Olcadan bout checks skipped (no fighter_0164 .. 0169; run make import)")
			_finish()
			return false
		model.cursor = [Roster.cell_of(Roster.RANDOM_ID), Roster.cell_of(1)]       # Olcadan (costume B) against Mitsurugi
		model.k = [1, 0]
		_choose(current_scene)                                  # the stage select, its RANDOM cell
		_joy(0, JOY_BUTTON_B)                                   # Circle (K): fight
		phase = 3
		frames = 0
	elif phase == 3 and frames > 6:
		# Olcadan's bout: his own body, the random pick's pack and weapon 7 (the captured words of reload_standard1.json: id 0x25,
		# resource id the pick, 7 in both weapon words; regression: the select's k & 1 in +0x235a)
		var v := current_scene
		check(v is BoutViewer and v.fighter_path.ends_with("fighter_0165.glb"), "P1 wears Olcadan's body, costume B: %s" % v.fighter_path)
		var f1: FighterMotion = v.rigs[0].fm
		var pick := f1.m.s16(f1.f + MotionVM.F_RES_ID)
		check(Roster.RANDOM_POOL.has(pick) and f1.m.s16(f1.f + MotionVM.F_ID) == Roster.RANDOM_ID, "P1's id is Olcadan's, its resource id a pool fighter (%d)" % pick)
		check(f1.m.s16(f1.f + 0x232c) == Roster.RANDOM_ID and f1.m.s16(f1.f + 0x2326) == pick, "the CHAR source is his own, the alias the pick's")
		check(f1.m.s16(f1.f + 0x232e) == 1 and f1.m.s16(f1.f + 0x235a) == 7 and f1.m.s16(f1.f + 0x235c) == 7,
				"his variant 1, weapon index 7 in both words (%d / %d / %d)" % [f1.m.s16(f1.f + 0x232e), f1.m.s16(f1.f + 0x235a), f1.m.s16(f1.f + 0x235c)])
		check(v.motions_path.ends_with("motions_%04d.glb" % Roster.pack_of(Roster.row_of(pick))), "the pack is the pick's: %s" % v.motions_path)
		check(v.weapon_path == WeaponAttach.path_of(pick, Roster.RANDOM_WEAPON), "the weapon is the pick's weapon 7: %s" % v.weapon_path)
		check(v.p2_path == chosen.p2.replace("fighter_0009", "fighter_0008") or v.rigs[1].fm.m.s16(v.rigs[1].fm.f + MotionVM.F_ID) == 1, "P2 is Mitsurugi")
		# regression: a flow's return (the Legend run, BoutViewer._flow_return) changes the scene inside the tick loop, which
		# removes the viewer from the tree at once; it went on ticking and drawing outside the tree (460 "!is_inside_tree()"
		# errors in one run, a null viewport on the grass stages).  Now the tick that ends the match is the frame's last.
		v.flow_scene = SELECT
		v.bout.round.match_over = true
		v.shot_path = "user://unused_shot.png"            # the frame's last block counts its frames: a probe of the frame's rest
		v.shot_frames = 1 << 30
		var ticks: int = v.pad_tick
		var shots: int = v.shot_wait
		v._process(4.0 / 59.94)
		check(not v.is_inside_tree() and v.pad_tick == ticks + 1 and v.shot_wait == shots,
				"the flow's return ends the frame (%d tick(s), the rest of the frame %s)" % [v.pad_tick - ticks, "skipped" if v.shot_wait == shots else "run"])
		check(BoutViewer.flow_result.has("won") and BoutViewer.next_bout == null, "the bout's result is left for the flow, the picks cleared")
		BoutViewer.flow_result = {}
		phase = 4
		frames = 0
	elif phase == 4 and frames > 6:
		check(current_scene is Control and current_scene.has_method("start"), "the flow's return lands in the flow's scene (here the select)")
		_finish()
	return false


## Regression: the select on its own plays its music (track 0x62 on Select._own_sound's player under the root), and the quit with
## it playing left its AudioStreamWAV / AudioStreamPlaybackWAV alive at the exit; the sounds are let go first.  The phase past the
## last one keeps _process from starting anything while it waits.
func _finish() -> void:
	phase = DONE
	check(await BoutHarness.drain_sounds(self, root), "the sounds let go before the quit")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
