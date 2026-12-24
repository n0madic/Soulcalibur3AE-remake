extends SceneTree
## Tests of the touch controls' view (game/touch_view.gd, TouchView) and the touch screens' menus: the controls' bits reach the
## pads as P1's (Pad.touch) and the screens as joypad buttons of Pad.TOUCH_DEVICE (the select's L / R as the shoulders, events
## only), the pause button, AUTO giving way to a joypad (not to the touch controls' own events, not to a stick's drift) and
## coming back at a touch, ON displacing joypad 0 to P2, OFF, the controls in a menu (the tree paused: no START, the items
## under no control's drawing the menu's, `_menu_items`) and the release at a focus loss;
## the menus' touches (SettingsMenu.tap: a row's halves, its buttons; PauseMenu.item_at and its DEVICE OPTIONS page); the notes
## under the options (the keyboard's Esc on a keyboard only); the arcade's cut scenes for the controls (ARCADE.touch_playback);
## and the arcade on a touch screen without a keyboard: no F2 hint, the touch controls on their layer, the pause menu with
## DEVICE OPTIONS, played by the controls (`_arcade_menus`), and the pause button in a letterbox's top bar, START in its bottom
## one (`_arcade_bar`).
##
##   godot --headless --path remake --script res://tests/test_touch_view.gd

const ENTRY := "res://game/arcade.tscn"
const ARCADE := preload("res://game/arcade.gd")
const SIZE := Vector2(1920, 1080)

var failures := 0


func _initialize() -> void:
	DeviceSettings.keyboard = false                        # a phone: no keys, a touch screen
	DeviceSettings.touch_screen = true
	_run.call_deferred()


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	await _view()
	_sent_bounded()
	_relayout_lets_go()
	_safe_turn()
	_auto()
	await _paused()
	_settings_tap()
	_pause_menu()
	_menu_items()
	_notes()
	_playback()
	_over_old()
	await _select_help()
	change_scene_to_file(ENTRY)
	var arc: Node
	for i in 300:
		await process_frame
		arc = root.get_node_or_null("Arcade")
		if arc and arc.flow and arc.touch and arc.touch.is_inside_tree():
			break
	if arc and arc.touch and arc.touch.is_inside_tree():
		await _arcade(arc)
		await _arcade_bar(arc)
	else:
		check(false, "the arcade started with its touch controls")
	# regression: the menus' sounds still played at the quit now and then (their playbacks leaked at the exit)
	check(await BoutHarness.drain_sounds(self, root), "the sounds let go")
	if arc:
		arc.flow = null
		GameFlow.current = null                             # Arcade._exit_tree clears its own flow's alone, this one aborted the exit
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func _new_view(s := DeviceSettings.new()) -> TouchView:
	var v := TouchView.new(s)
	root.add_child(v)
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.size = SIZE
	v._layout()
	v.step()
	return v


## Regression: every event sent was kept in `sent` for the whole session: a phone's memory grew with each press.
func _sent_bounded() -> void:
	var v := _new_view()
	for i in 50:
		_touch(v, 1, _centre(v, Pad.G), true)
		_touch(v, 1, _centre(v, Pad.G), false)
		v._flush()
	check(v.sent.size() <= 2, "sent holds the last batch only (%d)" % v.sent.size())
	v.free()
	Pad.touch.reset()


## Regression: a layout that dropped a finger (its control gone: a macro at a bout's end) left the finger's bits in the pads
## until the next touch.
func _relayout_lets_go() -> void:
	Pad.touch.reset()
	var v := _new_view()
	v.fight = true
	v.step()
	var macro: TouchPad.Control2 = v.pad.of_kind(TouchPad.Kind.MACRO)[0]
	_touch(v, 1, macro.centre, true)
	check(Pad.touch.bits == macro.bits, "a macro held (0x%x)" % Pad.touch.bits)
	v.fight = false
	v.step()
	check(v.pad.bits == 0 and Pad.touch.bits == 0, "the bout over: the macro's finger let go, its bits too (0x%x)" % Pad.touch.bits)
	v.free()
	Pad.touch.reset()


## Regression: the layout's key held the window's size and the settings, not the safe area, so a phone turned by 180 degrees
## (sensor landscape: the size the same, the cutout on the other side) kept its controls under the cutout.
func _safe_turn() -> void:
	var s := GDScript.new()
	s.source_code = "extends TouchView\nvar fake := Rect2()\nfunc safe_area() -> Rect2:\n\treturn fake\n"
	if s.reload() != OK:
		check(false, "the safe-area subclass of TouchView compiles")
		return
	var v: TouchView = s.new(DeviceSettings.new())
	v.fake = Rect2(Vector2(102, 0), SIZE - Vector2(102, 0))     # the cutout on the left
	root.add_child(v)
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.size = SIZE
	v._layout()
	v.step()
	var before := _right_edge(v)
	v.fake = Rect2(Vector2.ZERO, SIZE - Vector2(102, 0))         # turned: the cutout on the right
	for i in TouchView.SAFE_POLL:
		v.step()
	var after := _right_edge(v)
	check(after <= SIZE.x - 102 + 0.5 and after < before, "turned by 180 degrees: every control left of the cutout (%.0f -> %.0f)" % [before, after])
	v.free()


## The right edge of the controls' reach.
func _right_edge(v: TouchView) -> float:
	var x := -INF
	for c in v.pad.controls:
		x = maxf(x, (c.centre.x + c.radius) if c.round() else c.rect.end.x)
	return x


func _touch(v: TouchView, index: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = down
	v._input(e)


func _centre(v: TouchView, bits: int) -> Vector2:
	for c in v.pad.controls:
		if c.bits == bits:
			return c.centre if c.round() else c.rect.get_center()
	return Vector2.INF


func _sent(v: TouchView, button: JoyButton, pressed: bool) -> bool:
	for e in v.sent:
		if e.device == Pad.TOUCH_DEVICE and e.button_index == button and e.pressed == pressed:
			return true
	return false


## The bits to the pads, the events to the screens, the pause button.
func _view() -> void:
	Pad.touch.reset()
	var v := _new_view()
	check(v.pad.mode == TouchPad.Mode.FULL and v.visible, "a touch screen: the full controls")
	_touch(v, 1, _centre(v, Pad.G), true)
	check(Pad.touch.bits == Pad.G and Pad.held(0, &"tv") & Pad.G, "G down: P1's pad holds G")
	check(v.sent.is_empty(), "the screens' events wait for the frame's end")
	await process_frame
	check(_sent(v, JOY_BUTTON_A, true), "G down: the screens get joypad A of the touch device")
	_touch(v, 1, _centre(v, Pad.G), false)
	await process_frame
	check(Pad.touch.bits == 0 and _sent(v, JOY_BUTTON_A, false), "G up: released for both")
	v.sent.clear()
	v.select = true
	v.step()
	check(_centre(v, Pad.PREV) != Vector2.INF, "the select: L / R shown")
	_touch(v, 2, _centre(v, Pad.PREV), true)
	check(Pad.touch.bits == 0 and v.pad.bits == Pad.PREV, "L: not in the pads' words")
	await process_frame
	check(_sent(v, JOY_BUTTON_LEFT_SHOULDER, true), "L: the select's left shoulder")
	_touch(v, 2, _centre(v, Pad.PREV), false)
	var pauses := [0]
	v.pause_pressed.connect(func() -> void: pauses[0] += 1)
	_touch(v, 3, _centre(v, 0), true)                      # the pause button's bits are 0
	_touch(v, 3, _centre(v, 0), false)
	check(pauses[0] == 1 and v.pad.bits == 0, "the pause button: pause_pressed once, no bit")
	_touch(v, 4, Vector2(300, 700), true)                  # the stick
	v._input(_drag(4, Vector2(300 + v.pad.unit, 700)))
	check(Pad.touch.bits == Pad.RIGHT, "the stick pushed right: RIGHT")
	_touch(v, 4, Vector2(300 + v.pad.unit, 700), false)
	await process_frame
	check(_sent(v, JOY_BUTTON_DPAD_RIGHT, true) and _sent(v, JOY_BUTTON_DPAD_RIGHT, false), "the stick: the D-pad's right")
	v.free()


func _drag(index: int, at: Vector2) -> InputEventScreenDrag:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = at
	return e


func _joy(device: int, pressed := true) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = JOY_BUTTON_A
	e.pressed = pressed
	return e


func _axis(device: int, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = JOY_AXIS_LEFT_X
	e.axis_value = value
	return e


## AUTO gives way to a joypad, ON displaces it, OFF leaves the pause button.
func _auto() -> void:
	var s := DeviceSettings.new()
	var v := _new_view(s)
	v._input(_joy(Pad.TOUCH_DEVICE))
	v._input(_axis(0, Pad.STICK_THRESHOLD * 0.5))
	v._input(_joy(0, false))
	check(not v.gamepad and v.pad.mode == TouchPad.Mode.FULL, "AUTO: the touch's own events, a drift, a release: no change")
	v._input(_axis(0, 1.0))
	check(v.gamepad and v.pad.mode == TouchPad.Mode.PAUSE_ONLY and v.pad.controls.size() == 1,
			"AUTO: a joypad's stick: the pause button only")
	_touch(v, 1, _centre(v, 0) + Vector2(-SIZE.x * 0.5, SIZE.y * 0.5), true)
	check(not v.gamepad and v.pad.mode == TouchPad.Mode.FULL, "AUTO: a touch brings the controls back")
	_touch(v, 1, Vector2.ZERO, false)
	v._input(_joy(1))
	check(v.gamepad, "AUTO: joypad 1 too")
	s.touch_controls = DeviceSettings.TOUCH_ON
	v.gamepad = false
	v.step()
	v._input(_joy(0))
	check(Pad.displaced and not v.gamepad and v.pad.mode == TouchPad.Mode.FULL and Pad.side_of(0) == 1,
			"ON: joypad 0 plays P2, the controls stay")
	s.touch_controls = DeviceSettings.TOUCH_OFF
	v.step()
	check(not Pad.displaced and v.pad.mode == TouchPad.Mode.PAUSE_ONLY, "OFF: the pause button only, joypad 0 is P1")
	s.touch_controls = DeviceSettings.TOUCH_AUTO
	s.touch_macros = 2
	s.touch_size = 130
	var u := v.pad.unit
	v.step()
	check(v.pad.of_kind(TouchPad.Kind.MACRO).is_empty() and v.pad.unit > u, "the settings' size lays out anew; no bout: no macro")
	v.fight = true
	v.step()
	check(v.pad.of_kind(TouchPad.Kind.MACRO).size() == 4, "a bout: the settings' macros")
	v.playback = true
	v.step()
	check(v.pad.mode == TouchPad.Mode.PLAYBACK and v.pad.shown().size() == 2, "a cut scene: START and the pause button")
	v.free()


## A menu open (the tree paused): the controls stay, the full ones even over a cut scene, without the macros and L / R, the
## stick on four ways; a finger held stays held; a touch the menu claims (`menu_hit`: an item, a row) is the menu's, a control's
## stays the control's; OFF leaves the pause button.  A focus loss lets every finger go.
func _paused() -> void:
	Pad.touch.reset()
	var s := DeviceSettings.new()
	var v := _new_view(s)
	v.fight = true
	v.select = true
	v.step()
	check(not v.pad.of_kind(TouchPad.Kind.MACRO).is_empty() and not v.pad.of_kind(TouchPad.Kind.SHOULDER).is_empty(),
			"a bout on the select's pads: macros, L / R")
	_touch(v, 1, _centre(v, Pad.K), true)
	check(Pad.touch.bits == Pad.K, "K held")
	v.playback = true
	paused = true
	v.step()
	check(v.visible and v.pad.mode == TouchPad.Mode.FULL and v.pad.four_way, "a menu over a cut scene: the full controls, four ways")
	check(v.pad.of_kind(TouchPad.Kind.MACRO).is_empty() and v.pad.of_kind(TouchPad.Kind.SHOULDER).is_empty()
			and v.pad.of_kind(TouchPad.Kind.START).is_empty() and v.pad.of_kind(TouchPad.Kind.PAUSE).size() == 1,
			"a menu: no macros, no L / R, no START, the pause button")
	check(Pad.touch.bits == Pad.K, "a menu: K still held")
	var rest := v.pad.stick_rest()
	v.menu_hit = func(at: Vector2) -> bool: return true
	_touch(v, 2, rest, true)
	check(v.pad.stick_origin == Vector2.INF and not v.pad.holds(2), "a touch the menu claims: not the stick's")
	_touch(v, 2, rest, false)
	_touch(v, 3, _centre(v, Pad.A), true)
	check(Pad.touch.bits == Pad.A | Pad.K, "a control drawn over a menu's row: the control's")
	_touch(v, 3, _centre(v, Pad.A), false)
	var a: TouchPad.Control2 = v.pad.drawn_at(_centre(v, Pad.A))
	var slack := a.centre + Vector2(-a.radius * (1.0 + TouchPad.HIT_SLACK) * 0.5, 0)
	_touch(v, 3, slack, true)
	check(not v.pad.holds(3) and Pad.touch.bits == Pad.K, "a menu's row under a control's slack, not its drawing: the row's")
	_touch(v, 3, slack, false)
	v.menu_hit = func(at: Vector2) -> bool: return false
	_touch(v, 2, rest, true)
	check(v.pad.stick_origin == rest, "a touch off the menu's items in the stick's zone: the stick")
	_touch(v, 2, rest, false)
	s.touch_controls = DeviceSettings.TOUCH_OFF
	v.step()
	check(v.pad.mode == TouchPad.Mode.PAUSE_ONLY and v.pad.shown().size() == 1, "OFF in a menu: the pause button")
	s.touch_controls = DeviceSettings.TOUCH_AUTO
	paused = false
	v.playback = false
	v.step()
	check(not v.pad.four_way and not v.pad.of_kind(TouchPad.Kind.MACRO).is_empty() and v.pad.of_kind(TouchPad.Kind.START).size() == 1,
			"the menu gone: the macros and START back, eight ways")
	_touch(v, 4, _centre(v, Pad.A), true)
	v._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(Pad.touch.bits == 0 and v.pad.bits == 0, "a focus loss: every finger let go")
	await process_frame
	check(_sent(v, JOY_BUTTON_X, false), "a focus loss: the screens' A released")
	v.free()


## The options' touches: a row's left half a value back, its right half on; EXIT leaves.
func _settings_tap() -> void:
	var s := DeviceSettings.new()
	var m := SettingsMenu.new(s, "", SettingsMenu.DEVICE_LAYOUT, SettingsMenu.DEVICE_TITLE)
	root.add_child(m)
	m.set_anchors_preset(Control.PRESET_TOP_LEFT)
	m.size = SIZE
	check(m.title == SettingsMenu.DEVICE_TITLE and m.layout == SettingsMenu.DEVICE_LAYOUT, "the device page")
	for name in SettingsMenu.DEVICE_LAYOUT[0]:
		check(SettingsMenu.kind_of(name) != "row" or not SettingsMenu.values_of(name).is_empty(), name + ": values")
	m.focus("touch_size")
	var r := m.row_rect(0, SettingsMenu.DEVICE_LAYOUT[0].find("touch_size"))
	m.tap(r.get_center() - Vector2(r.size.x * 0.25, 0))
	check(s.touch_size == 100, "SIZE: a touch on its name changes nothing (%d)" % s.touch_size)
	m.tap(r.get_center() + Vector2(r.size.x * 0.4, 0))
	check(s.touch_size == 110, "SIZE: its value's right half steps on (%d)" % s.touch_size)
	m.tap(r.get_center() + Vector2(r.size.x * 0.1, 0))
	m.tap(r.get_center() + Vector2(r.size.x * 0.1, 0))
	check(s.touch_size == 90, "SIZE: its value's left half steps back (%d)" % s.touch_size)
	s.vibration = false
	m.reset_defaults()
	check(s.touch_size == 100 and s.vibration, "DEFAULT SETTINGS: the device's defaults")
	m.focus(SettingsMenu.EXIT)
	m.tap(Vector2.ZERO)
	check(m.phase == SettingsMenu.Phase.CLOSING, "EXIT tapped: the menu leaves")
	m.free()


## The pause menu's DEVICE OPTIONS (a touch screen's) and its items under the touches.
func _pause_menu() -> void:
	var plain := PauseMenu.new()
	check(not plain.ids.has(PauseMenu.DEVICE), "no device settings: no DEVICE OPTIONS")
	plain.free()
	var m := PauseMenu.new(DeviceSettings.new())
	m.device_path = ""
	root.add_child(m)
	m.set_anchors_preset(Control.PRESET_TOP_LEFT)
	m.size = SIZE
	check(m.ids == [PauseMenu.CONTINUE, PauseMenu.OPTIONS, PauseMenu.DEVICE, PauseMenu.TITLE, PauseMenu.QUIT],
			"DEVICE OPTIONS after GAME OPTIONS")
	var sf := SysFont.shared()
	for i in m.ids.size():
		var bar := m.list_win.bar_rect(i, sf) if sf.ok else Rect2()
		if sf.ok:
			check(m.item_at(m.frame_xform() * bar.get_center()) == i, "a touch on item %d takes it" % i)
	check(m.item_at(Vector2(2, 2)) == -1, "a touch off the list: none")
	m.free()


## Regression: on a 4:3 screen (a foldable's inner one, letterboxed) START lay over the pause menu's DEVICE OPTIONS and a
## control's whole touch area beat the menu's items, so a touch on the item's right end pressed START (the menu chose CONTINUE,
## the cursor's).  Every item on the 4:3 and 16:9 screens at every SIZE: no START in the menu, and a touch on the item that no
## control is drawn under is the menu's (not the stick's, nor a button's slack).
func _menu_items() -> void:
	paused = true
	var drawn := 0
	for view in [Vector2(2184, 1638), Vector2(2048, 1536), Vector2(1092, 819), SIZE]:
		var m := PauseMenu.new(DeviceSettings.new())
		m.device_path = ""
		root.add_child(m)
		m.set_anchors_preset(Control.PRESET_TOP_LEFT)
		m.size = view
		for size in DeviceSettings.SIZES:
			var s := DeviceSettings.new()
			s.touch_size = size
			var v := TouchView.new(s)
			root.add_child(v)
			v.set_anchors_preset(Control.PRESET_TOP_LEFT)
			v.size = view
			v.menu_hit = m.claims
			v.step()
			check(v.menu and v.pad.of_kind(TouchPad.Kind.START).is_empty(), "%v SIZE %d: the menu without START" % [view, size])
			for i in m.ids.size():
				var r := m.item_rect(i)
				for k in 12:
					var at := Vector2(lerpf(r.position.x, r.end.x, (k + 0.5) / 12.0), r.get_center().y)
					if v.pad.drawn_at(at) != null:
						drawn += 1
						continue
					_touch(v, 1, at, true)
					check(not v.pad.holds(1) and v.pad.bits == 0, "%v SIZE %d: %s at %v the item's" % [view, size,
							PauseMenu.ITEMS[m.ids[i]], at])
					_touch(v, 1, at, false)
			v.free()
		m.free()
	paused = false
	Pad.touch.reset()
	print("the items' points under a drawn control: %d" % drawn)


func _notes() -> void:
	var phone := SettingsMenu.notes_of(true, false, true)
	check(not " ".join(phone).contains("ESC") and phone.has(SettingsMenu.TOUCH_NOTE) and phone.has(SettingsMenu.GAME_NOTE),
			"a phone's notes: no Esc, the touches' line")
	var desk := SettingsMenu.notes_of(false, true, false)
	check(desk[0].contains("ESC") and not desk.has(SettingsMenu.TOUCH_NOTE) and not desk.has(SettingsMenu.GAME_NOTE),
			"a desktop's device page: Esc, no touch line, no game note")


## The select names keys in its help line: hidden without a keyboard (with the viewer assets: make import).
func _select_help() -> void:
	if SelectModel.new().available_cells().size() < 3:
		print("touch view: the select's help check skipped (run make import)")
		return
	var sc: Control = load(ARCADE.SELECT).instantiate()
	root.add_child(sc)
	await process_frame
	check(not sc.help.visible, "no keyboard: the select's key help hidden")
	sc.queue_free()
	await process_frame


func _playback() -> void:
	var f := GameFlow.new(GameRng.new())
	f.player = -1
	check(ARCADE.touch_playback(f), "nobody plays: playback")
	f.player = 0
	check(not ARCADE.touch_playback(f), "a player in the game: the full controls")
	for phase in [6, 7, 0x19]:
		check(ARCADE.touch_playback(f, phase), "a bout's phase 0x%x (Start skips it): playback" % phase)
	for phase in [1, 2, 3, 4, 5, 10]:
		check(not ARCADE.touch_playback(f, phase), "a bout's phase 0x%x: the full controls (4: K turns the replay's camera)" % phase)
	f.scene = GameFlow.STAFF
	check(ARCADE.touch_playback(f), "the staff roll: playback")


## Regression: over a held or cross-fading picture of the screen, which has the controls in it, they were drawn once more at full
## strength.  A control's own colour keeps its share ALPHA of the pixel at every share of the old picture.
func _over_old() -> void:
	for k in 11:
		var share := k / 10.0
		var live := TouchView.ALPHA * TouchView.over_old(share)
		check(is_equal_approx(TouchView.ALPHA * share * (1.0 - live) + live, TouchView.ALPHA), "the controls over an old picture's share %.1f" % share)
	var v := _new_view()
	v.old_share = 1.0
	check(v.self_modulate.a == 0.0, "an old picture alone: its own controls")
	v.menu = true
	v.old_share = 1.0
	check(v.self_modulate.a == 1.0, "a menu: the controls that play it")
	v.menu = false
	v.old_share = 0.0
	check(v.self_modulate.a == 1.0, "no old picture")
	v.free()
	var x := CrossFadeView.new()
	var f := CrossFade.new()
	x.fade = f
	check(x.share() == 0.0, "no copy taken: no old picture")
	x._tex = ImageTexture.create_from_image(Image.create_empty(2, 2, false, Image.FORMAT_RGB8))
	f.hold = true
	check(x.share() == 1.0, "the hold: the copy alone")
	f.hold = false
	check(x.share() == 0.0, "no sprite: the new picture")
	x.fade = null
	x.free()


## The arcade on a phone: no F2 hint, the controls on their layer, the pause menu with DEVICE OPTIONS from the pause button.
func _arcade(arc: Node) -> void:
	check(arc._hint == null, "no keyboard: no F2 hint")
	var layer := arc.touch.get_parent() as CanvasLayer
	check(layer != null and layer.layer == TouchView.LAYER and layer.get_parent() == root, "the controls on their own layer")
	arc.touch.pause_pressed.emit()
	check(arc._pause != null and arc._pause.ids.has(PauseMenu.DEVICE), "the pause button: the pause menu, DEVICE OPTIONS in it")
	root.size = Vector2i(SIZE)                             # a phone's screen (headless: 64 x 64)
	await process_frame
	_arcade_menus(arc)


func _push_touch(index: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = down
	root.push_input(e, true)


## The pause menu's windows stand (they take input).
func _stand(m: PauseMenu) -> void:
	for i in 30:
		if m.list_win.state() == GameWindow.STANDING:
			return
		m.step(m._pads())


## The pause menu's frames until it ends (its choice given to the arcade).
func _finish_menu(arc: Node, m: PauseMenu) -> void:
	for i in 80:
		if arc._pause == null:
			return
		m.step(m._pads())


## The menus on the touch controls in the arcade, the touches dispatched as the phone's (root.push_input: the controls' layer
## before the menus): the pause button in a menu leaves it (Esc's CONTINUE); over the attract's playback the full controls, the
## stick moving the cursor and A choosing; a touch on an item's left part (in the stick's zone) the item's; OFF the pause button
## and the items.  Regression: the presses made in the menu (the stick's DOWN and UP, the A that chose CONTINUE) reached the
## game's readers after it, each of which had polled last before the pause (TouchLatch.restart at the menus' start and end).
func _arcade_menus(arc: Node) -> void:
	var t: TouchView = arc.touch
	var m: PauseMenu = arc._pause
	_stand(m)
	var pause_at: Vector2 = t.pad.of_kind(TouchPad.Kind.PAUSE)[0].centre
	_push_touch(9, pause_at, true)
	_push_touch(9, pause_at, false)
	check(m.choice == PauseMenu.CONTINUE, "the pause button in the pause menu: CONTINUE (%d)" % m.choice)
	_finish_menu(arc, m)
	check(arc._pause == null and not paused, "the pause menu left")

	Pad.touch.reset()
	Pad.held(0, &"bout")                                   # the game's readers polled before the pause
	Pad.held(0, &"flow")
	t.playback = true
	arc.touch.pause_pressed.emit()
	m = arc._pause
	t.step()
	check(t.pad.mode == TouchPad.Mode.FULL and t.pad.four_way, "the pause menu over the attract: the full controls")
	_stand(m)
	var rest := t.pad.stick_rest()
	var u := t.pad.unit
	_push_touch(1, rest, true)
	root.push_input(_drag(1, rest + Vector2(0.3 * u, 2.0 * u)), true)
	m.step(m._pads())
	check(m.cursor() == m.ids[1], "the stick down (a little right): the cursor on the second item (%d)" % m.cursor())
	root.push_input(_drag(1, rest + Vector2(0.3 * u, -2.0 * u)), true)
	m.step(m._pads())
	check(m.cursor() == PauseMenu.CONTINUE, "the stick up: CONTINUE")
	_push_touch(1, rest, false)
	m.step(m._pads())
	_push_touch(2, _centre(t, Pad.A), true)
	m.step(m._pads())
	check(m.choice == PauseMenu.CONTINUE, "A: CONTINUE chosen (%d)" % m.choice)
	_push_touch(2, _centre(t, Pad.A), false)
	_finish_menu(arc, m)
	check(arc._pause == null, "CONTINUE: the menu gone")
	var seen := 0
	for i in 3:
		seen |= Pad.held(0, &"bout") | Pad.held(0, &"flow")
	check(seen & (Pad.A | Pad.UP | Pad.DOWN) == 0, "after the menu its presses reach none of the game's readers (0x%x)" % seen)

	arc.touch.pause_pressed.emit()
	m = arc._pause
	t.step()
	_stand(m)
	var item: Rect2 = m.item_rect(0)
	var at: Vector2 = item.position + item.size * Vector2(0.25, 0.5)
	check(t.pad.stick_zone.has_point(at), "CONTINUE's left part lies in the stick's zone")
	_push_touch(3, at, true)
	check(m.choice == PauseMenu.CONTINUE and t.pad.stick_origin == Vector2.INF, "a touch on CONTINUE: the item's, not the stick's")
	_push_touch(3, at, false)
	_finish_menu(arc, m)

	t.settings.touch_controls = DeviceSettings.TOUCH_OFF
	arc.touch.pause_pressed.emit()
	m = arc._pause
	t.step()
	check(t.pad.mode == TouchPad.Mode.PAUSE_ONLY and t.pad.shown().size() == 1, "OFF: the pause button in the menu")
	_stand(m)
	_push_touch(4, at, true)
	check(m.choice == PauseMenu.CONTINUE, "OFF: a touch on an item takes it")
	_push_touch(4, at, false)
	_finish_menu(arc, m)
	t.settings.touch_controls = DeviceSettings.TOUCH_AUTO


## The pause button in the screen's top right corner: on a window narrower than 4:3 (Galaxy Z Fold7 inside, 2184 x 1968; the
## arcade's ScreenFit letterboxes a 4:3 viewport) in the top bar, drawn there by the bar's viewport on the window, and a
## touch there (the window's point, outside the viewport) opens the pause menu; START in the bottom bar's middle (drawn by the
## bottom bar's viewport, not in a menu: no START there, the bar off), a touch there START; a 16:9 window: in the viewport,
## no bars.
func _arcade_bar(arc: Node) -> void:
	var t: TouchView = arc.touch
	root.size = Vector2i(2184, 1968)
	for i in 3:
		await process_frame
	t.step()
	var screen := t.screen_rect()
	check(root.get_visible_rect().size == Vector2(2184, 1638) and screen.position.is_equal_approx(Vector2(0, -165))
			and screen.size.is_equal_approx(Vector2(2184, 1968)), "the letterbox: the window past the viewport (%s)" % screen)
	var p: TouchPad.Control2 = t.pad.of_kind(TouchPad.Kind.PAUSE)[0]
	check(p.centre.y + p.radius <= 0.001 and p.centre.y - p.radius >= -165.0, "the pause button drawn in the top bar (%v)" % p.centre)
	check(t.bar_rect(TouchView.BAR_TOP) == Rect2i(0, 0, 2184, 165) and t.bar_attached[TouchView.BAR_TOP]
			and t._bars[TouchView.BAR_TOP].size == Vector2i(2184, 165)
			and t._bars[TouchView.BAR_TOP].render_target_update_mode == SubViewport.UPDATE_ALWAYS,
			"the top bar's viewport on the window (%s)" % t.bar_rect(TouchView.BAR_TOP))
	var st: TouchPad.Control2 = t.pad.of_kind(TouchPad.Kind.START)[0]
	check(st.rect.position.y >= 1638.0 and st.rect.end.y <= 1638.0 + 165.0 and is_equal_approx(st.rect.get_center().x, 1092.0),
			"START in the bottom bar's middle (%s)" % st.rect)
	check(t.bar_rect(TouchView.BAR_BOTTOM) == Rect2i(0, 1803, 2184, 165) and t.bar_attached[TouchView.BAR_BOTTOM]
			and t._bars[TouchView.BAR_BOTTOM].size == Vector2i(2184, 165), "the bottom bar's viewport on the window (%s)" %
			t.bar_rect(TouchView.BAR_BOTTOM))
	var s0 := InputEventScreenTouch.new()
	s0.index = 7
	s0.position = root.get_screen_transform() * st.rect.get_center()
	s0.pressed = true
	root.push_input(s0)
	check(t.pad.bits & Pad.START != 0 and s0.position.y > 1803.0, "a touch on START in the bottom bar: START (0x%x)" % t.pad.bits)
	s0.pressed = false
	root.push_input(s0)
	var e := InputEventScreenTouch.new()
	e.index = 8
	e.position = root.get_screen_transform() * p.centre
	e.pressed = true
	check(e.position.y > 0.0 and e.position.y < 165.0, "the pause button's point in the window's bar (%v)" % e.position)
	root.push_input(e)                                     # the window's point, made the viewport's by the root
	check(arc._pause != null, "a touch on the pause button in the bar: the pause menu")
	e.pressed = false
	root.push_input(e)
	t.step()
	check(t.pad.of_kind(TouchPad.Kind.START).is_empty() and not t.bar_attached[TouchView.BAR_BOTTOM]
			and t.bar_attached[TouchView.BAR_TOP], "the menu: no START, the bottom bar off, the top one on")
	if arc._pause:
		var m: PauseMenu = arc._pause
		_stand(m)
		m.back()
		_finish_menu(arc, m)
	root.size = Vector2i(SIZE)
	for i in 3:
		await process_frame
	t.step()
	check(not t.bar_rect(TouchView.BAR_TOP).has_area() and not t.bar_rect(TouchView.BAR_BOTTOM).has_area()
			and t.bar_attached == [false, false] and t._bars.all(func(b: SubViewport) -> bool:
				return b.render_target_update_mode == SubViewport.UPDATE_DISABLED), "16:9: no bars")
	check(t.pad.reach(t.pad.of_kind(TouchPad.Kind.PAUSE)[0]).position.y >= 0.0, "16:9: the pause button in the viewport")
