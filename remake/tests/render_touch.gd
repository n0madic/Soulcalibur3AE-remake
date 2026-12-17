extends SceneTree
## The touch controls on the arcade's screens, driven by touches (run with a display, not headless):
##   SC3_TOUCH_SHOTS=<absolute dir> godot --path remake --resolution 2520x1080 --fixed-fps 60 --script res://tests/render_touch.gd -- --touch --title
## The arcade (game/arcade.gd) runs from the title with --touch (TouchView on the mouse's touches); this script taps its controls
## as a player would (Input.parse_input_event of InputEventScreenTouch at a control's centre): START at the title, A on the mode
## select; on the select the stick right (the cursor moves), R (the weapon steps), L (the variant steps back) and A (P1
## confirms, well before the select's timer); in the bout it holds the stick right and G (P1's fighter holds both in its pad
## word +0x22d8), taps the pause button, plays the menus by the controls (the stick down to DEVICE OPTIONS and A, the stick on
## SIZE and back, on FRAME to 4:3 and on 3D SCALE down a step, the pause button back) and touches CONTINUE: the bout again under
## FRAME 4:3's mask and at the lower 3D scale; the device's settings are put back as they were at the end.  Each step's screen
## is written as <dir>/touch_<name>.png for the eye: the window's picture (--resolution); on a window narrower than 4:3 its
## letterboxed 4:3 viewport (ScreenFit) between black bars and the touch controls' bar viewports on them, as the window shows
## them (`_window_picture`; the touches go in at the window's points, the bars' offset added: the pause button's in the top
## bar, START's in the bottom one).  The script fails (exit 1) when a step does not come within its time.

const ARCADE := preload("res://game/arcade.gd")
const STEP_FRAMES := 3600                 # a step's time at most (frames)
var out := "."
var arc: Node
var failed := false
var device_was := {}                       # the device's settings at the start (put back at the end)


func _initialize() -> void:
	out = OS.get_environment("SC3_TOUCH_SHOTS") if OS.has_environment("SC3_TOUCH_SHOTS") else out
	change_scene_to_file("res://game/arcade.tscn")
	_run.call_deferred()


func _run() -> void:
	arc = root.get_node("Arcade")
	await _until(func() -> bool: return arc.touch != null and arc.touch.is_inside_tree() and arc.flow.scene == GameFlow.TITLE, "the title")
	# regression: taken before Arcade.start had loaded user://device.cfg, the defaults were saved over the device's settings
	for it in DeviceSettings.ITEMS:
		device_was[it[0]] = arc.device.get(it[0])
	await _frames(120)
	_shot("title")
	await _tap_kind(TouchPad.Kind.START)
	await _until(func() -> bool: return arc.flow.scene == GameFlow.MODE_SELECT, "the mode select")
	await _frames(90)
	_shot("modes")
	await _tap_bits(Pad.A)
	await _until(func() -> bool: return current_scene != null and current_scene.scene_file_path == ARCADE.SELECT, "the select")
	await _frames(150)
	_shot("select")
	var sel: Node = current_scene
	var model: SelectModel = sel.model
	var cell: int = model.cursor[0]
	var o0: Vector2 = arc.touch.pad.stick_rest()
	_touch(5, o0, true)
	await _frames(2)
	_drag(5, o0 + Vector2(arc.touch.pad.unit, 0))
	await _frames(3)
	_touch(5, o0 + Vector2(arc.touch.pad.unit, 0), false)
	await _until(func() -> bool: return model.cursor[0] != cell, "the select's cursor moved by the stick", 30)
	await _frames(10)
	var weapon := model.weapon_of(0)
	await _tap_bits(Pad.WEAPON)
	await _until(func() -> bool: return model.weapon_of(0) != weapon, "R stepping the weapon", 30)
	var k: int = model.k[0]
	await _tap_bits(Pad.PREV)
	await _until(func() -> bool: return model.k[0] != k, "L stepping the variant", 30)
	_shot("select_picked")
	await _tap_bits(Pad.A)
	await _until(func() -> bool: return model.confirmed[0], "A confirming P1", 30)
	await _until(_fighting, "the fight")
	await _frames(30)
	_shot("bout")
	var pad: TouchPad = arc.touch.pad
	var o := pad.stick_rest()
	_touch(5, o, true)
	await _frames(2)
	_drag(5, o + Vector2(pad.unit, 0))
	_touch(6, _centre(Pad.G), true)
	await _frames(20)
	var v := current_scene as BoutViewer
	var held: int = v.bout.m.u32(v.rigs[v.side].fm.f + 0x22d8)
	if held & (Pad.RIGHT | Pad.G) != Pad.RIGHT | Pad.G:
		print("FAIL: the stick right and G held: P1's fighter holds 0x%x" % held)
		failed = true
	_shot("bout_held")
	_touch(5, o + Vector2(pad.unit, 0), false)
	_touch(6, _centre(Pad.G), false)
	await _frames(10)
	await _tap_kind(TouchPad.Kind.PAUSE)
	await _until(_paused, "the pause menu")
	var m: PauseMenu = arc._pause
	await _until(func() -> bool: return m.list_win.state() == GameWindow.STANDING, "the pause menu's windows")
	_shot("pause")
	for i in m.ids.find(PauseMenu.DEVICE):            # the stick down to DEVICE OPTIONS, a push an item
		await _push_stick(Vector2(0.3, 1.0))
	if m.cursor() != PauseMenu.DEVICE:
		print("FAIL: the stick down: the cursor on %d, not DEVICE OPTIONS" % m.cursor())
		failed = true
	await _tap_bits(Pad.A)
	await _until(func() -> bool: return m.options != null and m.options.standing(), "DEVICE OPTIONS")
	var o2: SettingsMenu = m.options
	var size_was: int = arc.device.touch_size
	await _push_stick(Vector2(0, 1))                  # TOUCH CONTROLS, MACROS, SIZE: the stick down twice, right once
	await _push_stick(Vector2(0, 1))
	await _push_stick(Vector2(1, -0.3))
	if arc.device.touch_size == size_was:
		print("FAIL: the stick right on SIZE: %d" % arc.device.touch_size)
		failed = true
	_shot("device")
	await _push_stick(Vector2(-1, 0))                  # the size back
	await _push_stick(Vector2(0, 1))                   # VIBRATION, then FRAME (past the SCREEN heading)
	await _push_stick(Vector2(0, 1))
	await _push_stick(Vector2(1, 0))
	await _push_stick(Vector2(0, 1))                   # 3D SCALE: a step round from 100 % to 50 %, then one up
	await _push_stick(Vector2(1, 0))
	await _push_stick(Vector2(1, 0))
	if arc.device.frame != DeviceSettings.FRAME_4_3 or arc.device.scale_3d != 60:
		print("FAIL: FRAME %d, 3D SCALE %d after the stick (4:3, 60 %%)" % [arc.device.frame, arc.device.scale_3d])
		failed = true
	await _frames(4)
	_shot("device_frame")
	await _tap_kind(TouchPad.Kind.PAUSE)              # Esc's step back
	await _until(func() -> bool: return m.options == null and m.list_win.state() == GameWindow.STANDING, "back in the pause menu")
	await _tap(m.item_rect(m.ids.find(PauseMenu.CONTINUE)).get_center())   # a touch on an item
	await _until(func() -> bool: return arc._pause == null and not paused, "the game again")
	await _frames(30)
	_shot("again")
	_end()


## The device's settings as they were at the start, saved (none taken: nothing changed); the end.
func _end() -> void:
	for k in device_was:
		arc.device.set(k, device_was[k])
	if not device_was.is_empty():
		arc.device.save_to()
	print("FAILED" if failed else "OK")
	quit(1 if failed else 0)


func _fighting() -> bool:
	var v := current_scene as BoutViewer
	return v != null and v.bout != null and v.bout.round.phase() == 2


func _paused() -> bool:
	var m: PauseMenu = arc._pause
	return m != null and m.phase == PauseMenu.Phase.OPEN and m.list_win.state() == GameWindow.STANDING


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, what: String, frames := STEP_FRAMES) -> void:
	for i in frames:
		if cond.call():
			return
		await process_frame
	var cur := current_scene
	print("FAIL: no %s (flow scene 0x%x, player %d, scene %s, phase %s)" % [what, arc.flow.scene, arc.flow.player,
			cur.scene_file_path if cur else "-", str((cur as BoutViewer).bout.round.phase()) if cur is BoutViewer and cur.bout else "-"])
	_shot("fail")
	failed = true
	_end()


func _centre(bits: int) -> Vector2:
	for c in arc.touch.pad.controls:
		if c.bits == bits:
			return c.centre if c.round() else c.rect.get_center()
	return Vector2.ZERO


func _tap_kind(kind: TouchPad.Kind) -> void:
	var c: TouchPad.Control2 = arc.touch.pad.of_kind(kind)[0]
	await _tap(c.centre if c.round() else c.rect.get_center())


func _tap_bits(bits: int) -> void:
	await _tap(_centre(bits))


func _tap(at: Vector2) -> void:
	_touch(9, at, true)
	await _frames(4)
	_touch(9, at, false)
	await _frames(2)


## The stick pushed toward `dir` from its rest and let go (one step of a menu's cursor or value), a fresh touch: the centre the
## last push left is kept STICK_KEEP_MS of the clock's time (a slow frame stretches it past a few frames), and a touch down
## off it would push the stick at once (the rest moves with SIZE).
func _push_stick(dir: Vector2) -> void:
	var pad: TouchPad = arc.touch.pad
	var since := Time.get_ticks_msec()
	while Time.get_ticks_msec() - since <= TouchPad.STICK_KEEP_MS:
		await process_frame
	var o := pad.stick_rest()
	_touch(7, o, true)
	await _frames(2)
	_drag(7, o + dir.normalized() * pad.unit * 1.5)
	await _frames(4)
	_touch(7, o + dir.normalized() * pad.unit * 1.5, false)
	await _frames(4)


## A touch at the viewport's point `at`, sent in at the window's (a letterbox's bar above it).
func _touch(index: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = root.get_screen_transform() * at
	e.pressed = down
	Input.parse_input_event(e)


func _drag(index: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = root.get_screen_transform() * at
	Input.parse_input_event(e)


func _shot(name: String) -> void:
	var path := out.path_join("touch_%s.png" % name)
	_window_picture().save_png(path)
	print("shot ", path)


## The window's picture as the screen shows it: the root's viewport at its place (a letterbox's bars black, the content scale
## 1:1) and the touch controls' bar viewports (TouchView) on the bars, as RenderingServer puts them on the window.
func _window_picture() -> Image:
	var img := root.get_texture().get_image()
	var at := Vector2i(root.get_screen_transform().origin)
	if at == Vector2i.ZERO:
		return img
	var win := Image.create_empty(root.size.x, root.size.y, false, img.get_format())
	win.fill(Color.BLACK)
	win.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), at)
	var t: TouchView = arc.touch if arc else null
	for side in [TouchView.BAR_TOP, TouchView.BAR_BOTTOM]:
		if t and t.bar_attached[side]:
			var bar := t._bars[side].get_texture().get_image()
			bar.convert(img.get_format())
			win.blit_rect(bar, Rect2i(Vector2i.ZERO, bar.get_size()), t.bar_rect(side).position)
	return win
