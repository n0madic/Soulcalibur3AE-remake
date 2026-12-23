extends SceneTree
## Tests of the picture's shape on the screen (game/screen_fit.gd, ScreenFit): the content size of a window narrower than 4:3
## (a 4:3 viewport at its width, never narrower than 4:3) and none for the wider ones; the root window letterboxed by it (the
## visible rect, the bars' offset, the touches in the bars outside the viewport) and back to the window's own size, nothing
## set again for the same size; the 3D scale, the 3D views' SubViewports' too; FRAME 4:3's mask beside the frame; the node's work
## while the tree is paused (a change in DEVICE OPTIONS shows at once); and the touch controls' safe area through the letterbox
## (TouchView.safe_in_view).
##
##   godot --headless --path remake --script res://tests/test_screen_fit.gd

const NARROW := Vector2i(2184, 1968)       # a Galaxy Z Fold7's inner screen
const WIDE := Vector2i(2520, 1080)         # .. its outer one

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	_content_size()
	await _letterbox()
	_mask()
	await _node()
	_safe_area()
	root.size = Vector2i(64, 64)
	ScreenFit.fit(root)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func _content_size() -> void:
	var cases := [
		[WIDE, Vector2i.ZERO], [Vector2i(1920, 1080), Vector2i.ZERO], [Vector2i(2048, 1536), Vector2i.ZERO],
		[NARROW, Vector2i(2184, 1638)], [Vector2i(1080, 2520), Vector2i(1080, 810)], [Vector2i(64, 64), Vector2i(64, 48)],
		[Vector2i(2185, 1968), Vector2i(2185, 1638)], [Vector2i(2047, 1536), Vector2i(2047, 1535)], [Vector2i.ZERO, Vector2i.ZERO],
	]
	for c in cases:
		var got := ScreenFit.content_size(c[0])
		check(got == c[1], "content size of %s: %s (%s)" % [c[0], c[1], got])
		if got != Vector2i.ZERO:
			check(got.x * 3 >= got.y * 4, "%s: never narrower than 4:3 (%s)" % [c[0], got])


## The root letterboxed on a narrow window, the window's own size on a wide one.
func _letterbox() -> void:
	root.size = NARROW
	ScreenFit.fit(root)
	await process_frame
	check(root.get_visible_rect().size == Vector2(2184, 1638), "narrow: a 4:3 viewport (%s)" % root.get_visible_rect().size)
	check(root.get_screen_transform().origin == Vector2(0, 165) and root.get_screen_transform().get_scale() == Vector2.ONE,
			"narrow: at 1:1 between bars of 165 px (%s)" % root.get_screen_transform())
	var c := _Catch.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(c)
	await process_frame
	check(c.size == Vector2(2184, 1638), "a full-rect control spans the viewport, not the bars (%s)" % c.size)
	for at in [Vector2(100, 1900), Vector2(100, 1000)]:
		var e := InputEventScreenTouch.new()
		e.pressed = true
		e.position = at
		root.push_input(e)
	check(Array(c.got) == [Vector2(100, 1735), Vector2(100, 835)], "a touch in the bottom bar comes below the viewport (%s)" % [c.got])
	c.free()
	var changes := [0]
	var count := func() -> void: changes[0] += 1
	root.size_changed.connect(count)
	ScreenFit.fit(root)
	check(changes[0] == 0, "the same size: nothing set again (%d size changes)" % changes[0])
	root.size_changed.disconnect(count)
	root.size = WIDE
	ScreenFit.fit(root)
	await process_frame
	check(root.content_scale_mode == Window.CONTENT_SCALE_MODE_DISABLED and root.get_visible_rect().size == Vector2(WIDE),
			"wide: the window's own size (%s)" % root.get_visible_rect().size)
	ScreenFit.fit(root, 0.5)
	check(is_equal_approx(root.scaling_3d_scale, 0.5), "the 3D at half the width and height (%s)" % root.scaling_3d_scale)
	ScreenFit.fit(root)
	check(is_equal_approx(root.scaling_3d_scale, 1.0), "and back at all of them")


## FRAME 4:3: black beside the game's frame, nothing where the viewport is 4:3 already.
func _mask() -> void:
	check(Array(ScreenFit.mask_rects(Vector2(WIDE))) == [Rect2(0, 0, 540, 1080), Rect2(1980, 0, 540, 1080)],
			"2520 x 1080: 540 px either side (%s)" % [ScreenFit.mask_rects(Vector2(WIDE))])
	check(Array(ScreenFit.mask_rects(Vector2(1920, 1080))) == [Rect2(0, 0, 240, 1080), Rect2(1680, 0, 240, 1080)],
			"1920 x 1080: 240 px either side")
	check(ScreenFit.mask_rects(Vector2(2184, 1638)).is_empty(), "a letterboxed 4:3 viewport: no mask")


## The node: the settings and the window into the root, also while the tree is paused (DEVICE OPTIONS open).
func _node() -> void:
	var s := DeviceSettings.new()
	var fit := ScreenFit.new(s)
	root.add_child(fit)
	var view := SubViewport.new()                          # a 3D view's own viewport (TitleView, SelectView3D)
	view.add_to_group(ScreenFit.VIEWS_3D)
	root.add_child(view)
	root.size = WIDE
	await process_frame
	check(not fit.visible, "WIDE: no mask")
	paused = true
	s.frame = DeviceSettings.FRAME_4_3
	s.scale_3d = 70
	await process_frame
	await process_frame
	check(fit.visible and fit.size == Vector2(WIDE), "FRAME 4:3 while paused: the mask over the viewport")
	check(is_equal_approx(root.scaling_3d_scale, 0.7), "3D SCALE while paused: at once (%s)" % root.scaling_3d_scale)
	# regression: the title's, the mode select's, the ranking's and the character select's 3D (their own SubViewports) stayed
	# at all the pixels
	check(is_equal_approx(view.scaling_3d_scale, 0.7), "3D SCALE on a 3D view's SubViewport (%s)" % view.scaling_3d_scale)
	var title := TitleView.new("res://no_such_stage.glb")
	var select := SelectView3D.new(0)
	check(title.viewport.is_in_group(ScreenFit.VIEWS_3D) and select.viewport.is_in_group(ScreenFit.VIEWS_3D),
			"the title's and the select's 3D views under 3D SCALE")
	title.free()
	select.free()
	root.size = NARROW
	await process_frame
	await process_frame
	check(root.get_visible_rect().size == Vector2(2184, 1638), "a fold while paused: letterboxed")
	paused = false
	s.frame = DeviceSettings.FRAME_WIDE
	s.scale_3d = 100
	root.size = WIDE
	await process_frame
	await process_frame
	check(not fit.visible and is_equal_approx(root.scaling_3d_scale, 1.0) and root.get_visible_rect().size == Vector2(WIDE),
			"back to WIDE, all the pixels and the wide window")
	check(is_equal_approx(view.scaling_3d_scale, 1.0), "and the 3D view's too")
	view.free()
	fit.free()
	var d := DeviceSettings.new()
	d.frame = DeviceSettings.FRAME_4_3
	d.scale_3d = 60
	var path := "user://test_screen_fit_device.cfg"
	check(d.save_to(path) == OK, "the device's settings saved")
	var e := DeviceSettings.new()
	check(e.load_from(path) == OK and e.frame == DeviceSettings.FRAME_4_3 and e.scale_3d == 60, "FRAME and 3D SCALE kept")
	var c := ConfigFile.new()
	c.set_value(DeviceSettings.SECTION, "scale_3d", 55)
	c.set_value(DeviceSettings.SECTION, "frame", 7)
	c.save(path)
	var f := DeviceSettings.new()
	f.load_from(path)
	check(f.scale_3d == 100 and f.frame == DeviceSettings.FRAME_WIDE, "values off their lists: the defaults")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## The display's safe area on the viewport: the window's share of the screen, then the letterbox's offset.
func _safe_area() -> void:
	check(TouchView.safe_in_view(Rect2i(96, 0, 2424, 1080), WIDE, WIDE, Transform2D()) == Rect2(96, 0, 2424, 1080),
			"full screen, no letterbox: the safe area as it is")
	var lb := Transform2D(0, Vector2(0, 165))
	check(TouchView.safe_in_view(Rect2i(0, 120, 2184, 1848), NARROW, NARROW, lb) == Rect2(0, -45, 2184, 1848),
			"letterboxed: moved up by the top bar (%s)" % TouchView.safe_in_view(Rect2i(0, 120, 2184, 1848), NARROW, NARROW, lb))
	check(TouchView.safe_in_view(Rect2i(96, 0, 2424, 1080), WIDE, WIDE / 2, Transform2D()) == Rect2(48, 0, 1212, 540),
			"a window of half the screen's pixels: scaled")
	var half := Vector2i(WIDE.x / 2, WIDE.y)           # split screen: the engine's screen is the window, the cutout on its left alone
	check(TouchView.safe_in_view(Rect2i(96, 0, half.x - 96, half.y), half, half, Transform2D()) == Rect2(96, 0, half.x - 96, half.y),
			"a window beside another: its own safe area as it is")
	check(TouchView.safe_in_view(Rect2i(), WIDE, WIDE, Transform2D()) == Rect2(), "unknown: none")


class _Catch extends Control:
	var got: Array[Vector2] = []

	func _input(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			got.append(e.position)
