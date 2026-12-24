extends SceneTree
## Tests of the pause menu (game/pause_menu.gd, PauseMenu) and the arcade's Esc (game/arcade.gd open_pause, quit_to_title):
## the pause while open, the cursor and its sounds, no choice before the windows stand, the choice's close, the dim to black of a
## return to the title, the wait for the buttons' release, Esc as CONTINUE, GAME OPTIONS (the options in the menu and back, F2);
## a joypad's Back as Esc in both menus, no EXIT GAME where an app is not quit by its menu (iOS); under the arcade the phones'
## ways in and out (the app's leaving the screen on a phone only, Android's Back, a joypad's Back), ScreenFit's place among
## its layers and the screen kept on; a return to the title from a
## player's game (a fresh flow on the same settings and credits, the title faded in from black, its attract bout after
## TITLE_FRAMES) and, with the viewer assets (make import), from a running bout (CONTINUE leaves it running; RETURN TO TITLE drops
## the viewer and its result).  The arcade's flows save the Legend table to the test's own file (the mode select's sort writes
## it), not to the player's user://legend_table.bin.
##
##   godot --headless --path remake --script res://tests/test_pause_menu.gd

const ENTRY := "res://game/arcade.tscn"
const SAVE := "user://test_pause_menu_legend.bin"
const WAIT := 900                          # frames for the attract bout's viewer (its load included)
const STEPS := 120                         # game frames a menu gets to finish

var failures := 0
var frames := 0
var stage := 0
var assets := false
var bout_wait := 0


func _initialize() -> void:
	LegendFlow.save_path = SAVE                            # read by Arcade.start's flow and quit_to_title's
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	assets = not SelectModel.new().bout_files(1, 0).is_empty()
	change_scene_to_file(ENTRY)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _process(_delta: float) -> bool:
	if stage < 0:                                          # draining the sounds before the quit
		return false
	frames += 1
	var arc := root.get_node_or_null("Arcade")
	match stage:
		0:
			_menu()
			_escape()
			_options()
			_back_button()
			stage = 1
		1:                                                 # the arcade's start, then a player's game at the mode select
			if arc and arc.flow:
				stage = 4                                  # the device's events take frames (`_from_device`)
				_from_device.call(arc)
		2:                                                 # the attract bout after the title: its viewer running
			bout_wait += 1
			if current_scene is BoutViewer and (current_scene as BoutViewer).bout and bout_wait > 30:
				_from_bout(arc)
				stage = 3
			elif bout_wait > WAIT:
				check(false, "the attract bout's viewer ran after the title (flow scene 0x%x)" % arc.flow.scene)
				stage = 3
		3:
			stage = -1
			_finish()
	return false


func _esc() -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = PauseMenu.OPEN_KEY
	e.pressed = true
	return e


## A menu on its own: the pause, the cursor, the choice and its end.
func _menu() -> void:
	var m := PauseMenu.new()
	var sounds := []
	var got := []
	m.play_sound = func(n: int) -> void: sounds.append(n)
	m.chosen.connect(func(i: int) -> void: got.append([i, paused, m.dim]))
	root.add_child(m)
	m.open(self)
	check(paused, "open: the tree paused")
	m.step(Pad.A)                                          # the windows still open: no choice yet
	check(m.phase == PauseMenu.Phase.OPEN and m.choice < 0, "no choice before the windows stand")
	m.step(0)
	for _i in GameWindow.OPEN_FRAMES + 2:
		m.step(0)
	check(m.list_win.state() == GameWindow.STANDING and m.title_win.state() == GameWindow.STANDING, "the windows stand")
	check(is_equal_approx(m.dim, PauseMenu.DIM), "the picture dimmed to %s (%s)" % [PauseMenu.DIM, m.dim])
	check(m.cursor() == PauseMenu.CONTINUE, "the cursor on CONTINUE")
	m.step(Pad.UP)
	check(m.cursor() == PauseMenu.QUIT, "Up from the first item wraps to the last")
	m.step(0)
	m.step(Pad.DOWN)
	check(m.cursor() == PauseMenu.CONTINUE, "Down from the last wraps to the first")
	check(not m.list_win.selectable(PauseMenu.OPTIONS), "no settings: GAME OPTIONS dark, the cursor passes it")
	m.step(0)
	m.step(Pad.DOWN)
	check(m.cursor() == PauseMenu.TITLE, "Down moves the cursor (past GAME OPTIONS)")
	check(sounds.count(GameWindow.SOUND_CURSOR) == 3, "each move sounds sub-bank 0's entry 1 (%s)" % [sounds])
	m.step(0)
	m.step(Pad.A)
	check(m.phase == PauseMenu.Phase.CLOSING and m.choice == PauseMenu.TITLE, "A chooses the cursor's item")
	check(sounds.back() == PauseMenu.SOUND_DECIDE, "the choice sounds entry 8")
	for _i in STEPS:                                       # A held: the windows shut, the picture black, no end yet
		m.step(Pad.A)
	check(m.list_win.state() == GameWindow.HIDDEN and m.title_win.state() == GameWindow.HIDDEN, "the windows closed")
	check(is_equal_approx(m.dim, 1.0), "a return to the title darkens to black (%s)" % m.dim)
	check(got.is_empty() and m.phase == PauseMenu.Phase.RELEASE, "no end while a button is held")
	m.step(0)
	check(got.size() == 1 and got[0][0] == PauseMenu.TITLE, "the end emits the choice once (%s)" % [got])
	check(not got.is_empty() and got[0][1], "the choice is emitted with the tree still paused")
	check(not got.is_empty() and is_equal_approx(got[0][2], 1.0), "the title's choice comes on a black picture")
	check(not paused and m.is_queued_for_deletion(), "then the tree runs and the menu goes")


## Esc in an open menu: CONTINUE, no dim to black.
func _escape() -> void:
	var m := PauseMenu.new()
	var got := []
	m.chosen.connect(func(i: int) -> void: got.append(i))
	root.add_child(m)
	m.open(self)
	m.step(0)
	m._input(_esc())
	check(m.choice == PauseMenu.CONTINUE, "Esc chooses CONTINUE")
	for _i in STEPS:
		if not got.is_empty():
			break
		m.step(0)
	check(got == [PauseMenu.CONTINUE], "CONTINUE is emitted (%s)" % [got])
	check(m.dim <= PauseMenu.DIM, "CONTINUE does not darken to black")
	check(not paused, "the tree runs again")


## GAME OPTIONS: the windows close, the game options open in the menu with the tree still paused and the picture dimmed, their
## leaving opens the windows again on the item; F2 takes the item too; then Esc continues.
func _options() -> void:
	var m := PauseMenu.new()
	var sounds := []
	var got := []
	m.settings = OperatorSettings.new()
	m.options_path = ""
	m.play_sound = func(n: int) -> void: sounds.append(n)
	m.chosen.connect(func(i: int) -> void: got.append(i))
	root.add_child(m)
	m.open(self)
	for _i in GameWindow.OPEN_FRAMES + 3:
		m.step(0)
	check(m.list_win.selectable(PauseMenu.OPTIONS), "with settings: GAME OPTIONS takes the cursor")
	m.step(Pad.DOWN)
	m.step(0)
	check(m.cursor() == PauseMenu.OPTIONS, "Down onto GAME OPTIONS")
	m.step(Pad.A)
	check(m.phase == PauseMenu.Phase.CLOSING and m.choice == PauseMenu.OPTIONS, "A takes GAME OPTIONS")
	var low := m.dim
	for _i in STEPS:                                       # A still held: the options open anyway (they take no held press)
		if m.options:
			break
		m.step(Pad.A)
		low = minf(low, m.dim)
	var o := m.options
	check(o != null and o.get_parent() == m and m.phase == PauseMenu.Phase.OPTIONS, "the game options open in the menu")
	check(paused and got.is_empty(), "the tree stays paused, nothing chosen")
	check(is_equal_approx(low, PauseMenu.DIM), "the picture stays dimmed through the hand-over (%s)" % low)
	if o == null:
		return
	check(o.settings == m.settings and o.save_path == "" and o.play_sound == m.play_sound, "on the menu's settings and sounds")
	for _i in GameWindow.OPEN_FRAMES + 3:
		o.step(Pad.A)
		m.step(Pad.A)
	check(o.standing() and m.settings.difficulty == 1, "the held A is no press in the options")
	m.step(Pad.DOWN)
	check(m.cursor() == PauseMenu.OPTIONS, "the pause takes no pad while the options are open")
	o.leave()
	for _i in STEPS:
		if m.phase != PauseMenu.Phase.OPTIONS:
			break
		o.step(0)
	check(m.phase == PauseMenu.Phase.OPEN and m.options == null and m.choice < 0, "their leaving: the pause menu again")
	check(paused, "the tree still paused")
	for _i in GameWindow.OPEN_FRAMES + 3:
		m.step(0)
	check(m.list_win.state() == GameWindow.STANDING and m.cursor() == PauseMenu.OPTIONS, "its windows open on GAME OPTIONS")
	var f2 := InputEventKey.new()
	f2.physical_keycode = SettingsMenu.OPEN_KEY
	f2.pressed = true
	m._input(f2)
	check(m.choice == PauseMenu.OPTIONS, "F2 in the pause: GAME OPTIONS")
	for _i in STEPS:
		if m.options:
			break
		m.step(0)
	if m.options:
		m.options.close()
	m._input(_esc())
	for _i in STEPS:
		if not got.is_empty():
			break
		m.step(0)
	check(got == [PauseMenu.CONTINUE] and not paused, "then Esc continues and the tree runs (%s)" % [got])


func _joy_back() -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = JOY_BUTTON_BACK
	e.pressed = true
	return e


## A joypad's Back: CONTINUE in the pause menu, the leaving of the options; EXIT GAME left out where `can_quit` is off.
func _back_button() -> void:
	var m := PauseMenu.new()
	root.add_child(m)
	m.open(self)
	_stand(m)
	m._input(_joy_back())
	check(m.choice == PauseMenu.CONTINUE, "a joypad's Back in the pause menu: CONTINUE")
	_end(m)
	check(not paused, "the tree runs again")
	var o := SettingsMenu.new(OperatorSettings.new(), "")
	root.add_child(o)
	o.open(self)
	for _i in GameWindow.OPEN_FRAMES + 3:
		o.step(0)
	o._input(_joy_back())
	check(o.phase != SettingsMenu.Phase.OPEN, "a joypad's Back in the options: they leave")
	o.close()
	o.free()
	paused = false
	var could_quit := PauseMenu.can_quit
	PauseMenu.can_quit = false
	var q := PauseMenu.new()
	check(PauseMenu.QUIT not in q.ids and q.ids.back() == PauseMenu.TITLE, "no EXIT GAME on iOS (%s)" % [q.ids])
	q.free()
	PauseMenu.can_quit = true
	q = PauseMenu.new()
	check(q.ids.back() == PauseMenu.QUIT, "EXIT GAME last elsewhere")
	q.free()
	PauseMenu.can_quit = could_quit


func _stand(m: PauseMenu) -> void:
	for _i in GameWindow.OPEN_FRAMES + 2:
		m.step(0)


## The steps until the menu has ended.
func _end(m: PauseMenu) -> void:
	for _i in STEPS:
		if m.phase == PauseMenu.Phase.DONE:
			break
		m.step(0)


## The device's events (`_device_events`, over frames), then a player's game (`_from_game`).
func _from_device(arc: Node) -> void:
	await _device_events(arc)
	_from_game(arc)
	stage = 2 if assets else 3
	if not assets:
		print("pause menu: bout checks skipped (run make import)")


## `what` sent down the tree as the engine sends the application's notifications (SceneTree: propagate_notification, every
## node busy with its children while it runs), then the frames for what the handlers deferred (a deferred call runs after the
## frame's process_frame).
func _notify(what: int) -> void:
	root.propagate_notification(what)
	for _i in 2:
		await process_frame


## The phones' ways into and out of the pause menu under the arcade: the app's leaving the screen pauses on a phone only (a
## desktop's window loses the focus all the time), once; Android's Back and a joypad's Back are Esc (the menu, then CONTINUE).
## ScreenFit's mask over the arcade's screens and fades, under the menus; the screen kept on.
func _device_events(arc: Node) -> void:
	var fit: ScreenFit = arc.screen_fit
	check(fit != null and fit.get_parent() == arc and fit.get_index() > arc._dim.get_index(), "ScreenFit over the arcade's fades")
	check(ProjectSettings.get_setting("display/window/energy_saving/keep_screen_on") == true, "the screen kept on")
	if fit:                                                # regression: without DEVICE OPTIONS the saved FRAME and 3D SCALE drawn
		arc.device.frame = DeviceSettings.FRAME_4_3
		arc.device.scale_3d = 60
		fit.step()
		check(not DeviceSettings.touch_screen and not fit.visible and is_equal_approx(root.scaling_3d_scale, 1.0),
				"no touch screen: the device's FRAME 4:3 and 3D SCALE left out")
		arc.device.frame = DeviceSettings.FRAME_WIDE
		arc.device.scale_3d = 100
	arc.pause_on_focus_out = false
	await _notify(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(arc._pause == null and not paused, "a desktop's focus loss: no pause")
	arc.pause_on_focus_out = true
	for what in [Node.NOTIFICATION_APPLICATION_FOCUS_OUT, Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			Node.NOTIFICATION_APPLICATION_PAUSED]:
		await _notify(what)
		var p: PauseMenu = arc._pause
		# regression: open_pause ran inside the engine's propagate_notification, the arcade busy: add_child failed and the
		# tree stood paused under a menu outside it
		check(p != null and p.is_inside_tree() and paused, "a phone's leaving (%d): the pause menu" % what)
		if p:
			_stand(p)
			p.choose(PauseMenu.CONTINUE)
			_end(p)
	await _notify(Node.NOTIFICATION_APPLICATION_PAUSED)
	var m: PauseMenu = arc._pause
	check(m != null and m.is_inside_tree() and paused, "the app's leaving the screen on a phone: the pause menu")
	if m == null:
		return
	check(fit == null or m.get_index() > fit.get_index(), "the menu over ScreenFit's mask")
	await _notify(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(arc._pause == m, "a second leaving: no second menu")
	_stand(m)
	await _notify(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(m.choice == PauseMenu.CONTINUE, "Android's Back in the menu: CONTINUE")
	_end(m)
	check(arc._pause == null and not paused, "the game runs again")
	arc.pause_on_focus_out = false
	await _notify(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	m = arc._pause
	check(m != null and m.is_inside_tree() and paused, "Android's Back in the game: the pause menu")
	if m == null:
		return
	_stand(m)
	root.push_input(_joy_back())                           # paused: the menu's own input, not the arcade's
	check(m.choice == PauseMenu.CONTINUE and arc._pause == m, "a joypad's Back in the menu: CONTINUE, no second menu")
	_end(m)
	root.push_input(_joy_back())                           # regression: the ended menu (freed at the frame's end) took it
	m = arc._pause
	check(m != null and paused, "a joypad's Back in the game: the pause menu")
	if m:
		_stand(m)
		m.choose(PauseMenu.CONTINUE)
		_end(m)
	check(arc._pause == null and not paused, "the game runs again after it")


## The menu's end under the arcade, its choice `item`.
func _choose(arc: Node, item: int) -> void:
	arc._input(_esc())
	var m: PauseMenu = arc._pause
	check(m != null and paused, "Esc: the pause menu, the tree paused")
	check(m == null or m.settings == arc.flow.settings, "the pause menu's game options on the flow's settings")
	if m == null:
		return
	arc._input(_esc())                                     # paused, the arcade takes no key: only one menu
	check(arc._pause == m and arc.get_children().filter(func(c: Node) -> bool: return c is PauseMenu and not c.is_queued_for_deletion()).size() == 1,
			"a second Esc opens no second menu")
	for _i in GameWindow.OPEN_FRAMES + 2:
		m.step(0)
	m.choose(item)
	for _i in STEPS:
		if m.phase == PauseMenu.Phase.DONE:
			break
		m.step(0)
	check(m.phase == PauseMenu.Phase.DONE and arc._pause == null, "the menu ends (choice %d)" % item)
	check(not paused, "the tree runs after the menu (choice %d)" % item)


## RETURN TO TITLE from a player's game at the mode select: a fresh flow at the title on the same settings and credits.
func _from_game(arc: Node) -> void:
	var old: GameFlow = arc.flow
	old.credits = PackedInt32Array([2, 1])
	old.player = 0
	old.in_game = true
	old.goto(GameFlow.MODE_SELECT, 0)
	old.step(PackedInt32Array([0, 0]))
	check(old.scene == GameFlow.MODE_SELECT, "set-up: the mode select")
	# regression: the arcade's flow saved the mode select's sorted table to the player's user://legend_table.bin
	check(old.legend_save_path == SAVE and FileAccess.file_exists(SAVE), "the mode select's table saved to the test's file")
	old.challenger = 1
	old.curtain.start(0)
	_choose(arc, PauseMenu.TITLE)
	var f: GameFlow = arc.flow
	check(f != old and GameFlow.current == f, "a fresh flow, the current one")
	check(f.scene == GameFlow.TITLE and f.next_scene < 0, "the title scene (0x%x)" % f.scene)
	check(not f.in_game and f.player < 0 and f.mode == GameFlow.MODE_NONE and f.challenger < 0, "no game in hand")
	check(f.curtain.state() == Curtain.State.NONE, "no curtain")
	check(f.settings == old.settings and f.credits == PackedInt32Array([2, 1]), "the same settings and credits")
	check(f.legend_save_path == SAVE, "the fresh flow saves the table to the test's file too")
	check(f.screen.mode == ScreenFade.FROM_COLOR and f.screen.color == Color(0, 0, 0) and f.screen.shown == 1.0,
			"the title fades in from black, black from its first frame")
	check(arc._curtain.curtain == f.curtain and arc._xfade.fade == f.xfade, "the views draw the fresh flow's curtain and fade")
	for _i in GameFlow.TITLE_FRAMES - GameFlow.TITLE_DIM + 2:
		f.step(PackedInt32Array([0, 0]))
	check(f.next_scene == GameFlow.BATTLE and f.mode in GameFlow.ATTRACT_MODES, "after TITLE_FRAMES the attract bout (mode %d)"
			% f.mode)


## CONTINUE, then RETURN TO TITLE, from the attract bout's running viewer.
func _from_bout(arc: Node) -> void:
	var viewer := current_scene as BoutViewer
	var f: GameFlow = arc.flow
	f.hold_pads(PackedInt32Array([Pad.START, Pad.A]))      # stale held bits: the menu's end takes them anew
	_choose(arc, PauseMenu.CONTINUE)
	check(arc.flow == f and current_scene == viewer and viewer.is_inside_tree(), "CONTINUE: the same flow and bout")
	check(f._held == PackedInt32Array([Pad.held(0), Pad.held(1)]), "CONTINUE: the flow's held bits taken anew")
	BoutViewer.flow_result = {"won": true}                 # a result the bout would leave behind
	_choose(arc, PauseMenu.TITLE)
	check(arc.flow != f and arc.flow.scene == GameFlow.TITLE, "RETURN TO TITLE from a bout: the title")
	check(not viewer.is_inside_tree(), "the bout's viewer left the tree")
	# regression: that frame kept the bout's covers (the arcade paused), so it showed the engine's grey clear colour
	check(arc._fade.visible and arc._fade.color == Color(0, 0, 0, 1) and arc._bg.visible,
			"the frame the viewer left is covered black, not the engine's clear colour (fade %s, background %s)"
			% [arc._fade.color, arc._bg.visible])
	check(BoutViewer.flow_result.is_empty() and BoutViewer.next_bout == null, "no bout result left behind")


func _finish() -> void:
	var arc := root.get_node_or_null("Arcade")
	check(await BoutHarness.drain_sounds(self, root), "the sounds let go")
	if arc:
		arc.flow = null
		GameFlow.current = null                             # Arcade._exit_tree clears its own flow's alone, this one aborted the exit
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
