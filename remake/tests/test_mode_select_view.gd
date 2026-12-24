extends SceneTree
## Tests of remake/game/mode_select_view.gd (ModeSelectView: the mode select's 2D half, docs/03 2.4 "The mode select").
##
##   godot --headless --path remake --script res://tests/test_mode_select_view.gd
##
## Without assets: the set-up's state (the start item's level 1, the pulse at 0.7 falling, the glow red), the float32 pulse (16
## frames down to 0x3ecccccc, 26 up to 0x3f666666), a move (the glow nearer in the item's colour, its scale from the level before
## the ramp, the levels ramping by 0.1, the panel opening on LEGEND and closing off it, the description), nothing moving once the
## timer has run out, the sprites' order (far to near, one depth LIFO), the panel's face, shadow and lines once its window
## stands, the timer rule SelectModel.shown_seconds.  With SC3_B03_IMAGE: the face table 0x4686e0, the panel's formats, the
## title and the description ids 0x4686d0.

var failures := 0


func _initialize() -> void:
	_setup()
	_pulse()
	_moves()
	_order()
	_panel()
	_timer()
	_image()
	await process_frame                                 # the arcade's nodes need the tree
	_stage()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _view(rec := {}) -> ModeSelectView:
	var v := ModeSelectView.new(GameFlow.MENU_START, rec, 300)
	root.add_child(v)
	return v


func _setup() -> void:
	var v := _view()
	check(v.levels == [0.0, 1.0, 0.0] and v.pulse == ModeSelectView.PULSE_START and v.falling and v.glow_colour == ModeSelectView.GLOW_START
			and v.glow_depth == 2.0 and is_equal_approx(v.glow_scale, 1.0), "the set-up: STANDARD lit, the pulse 0.7 falling, the glow red")
	check(v.panel_win.state() == GameWindow.CLOSING and v.title_win.style == GameWindow.STYLE_TITLE
			and v.desc_win.style == GameWindow.STYLE_FRAMED and v.title_win.anim == GameWindow.ANIM_HEIGHT
			and v.title_win.text_scale == Vector2(0.7, 0.7) and v.desc_win.text == v.description(1),
			"the windows: the banner and the frame (anim kind 2), the panel closed at once")
	v.free()


func _pulse() -> void:
	var v := _view()
	var down := 0
	while v.falling and down < 100:
		v.tick(1, 20, 20)
		down += 1
	var up := 0
	while not v.falling and up < 100:
		v.tick(1, 20, 20)
		up += 1
	check(down == 16 and up == 26 and v.pulse == ModeSelectView.PULSE_TOP,
			"float32: the pulse falls 16 frames from 0.7 to 0x3ecccccc and rises 26 to 0x3f666666 (%d, %d)" % [down, up])
	check(is_equal_approx(v.glow_alpha, v.pulse + 0.1), "the glow's alpha: the pulse + 0.1")
	v.free()


## The arcade's mode select frames (Arcade._title_frame) against save states of the scene, taken 13, 63, 173 and 373 updates of its
## task after the set-up (its +0xf0): the glow's pulse and way, and the stage's age, by the UVs of its first block with an op 8 (0.025 a second).
## Regression (2026-12-22): the stage was one step younger than the game's.
func _stage() -> void:
	if TitleView.stage_path(ModeSelectView.STAGE) == "":
		print("mode select stage check skipped (no stage_0764.glb: make import)")
		return
	var arc: Node = (load("res://game/arcade.gd") as GDScript).new()
	root.add_child(arc)
	arc.start()
	arc.flow.scene = GameFlow.MODE_SELECT
	arc._title_frame()                                  # the set-up
	var n := 0
	for want: Array in [[13, 0.44000017642974854, true, 0.006256254855543375], [63, 0.480000376701355, true, 0.027110429480671883],
			[173, 0.41999995708465576, false, 0.07298961281776428], [373, 0.5200003385543823, true, 0.15640631318092346]]:
		while n < want[0]:
			arc._title_frame()
			n += 1
		check(is_equal_approx(arc._modes.pulse, want[1]) and arc._modes.falling == want[2], "update %d: the pulse %f" % [n, arc._modes.pulse])
		var uv: Array = (arc._title.stage.tex as StageTex).uv[0].v
		check(absf(uv[0] - want[3]) < 1e-5 and absf(uv[1] - want[3]) < 1e-5, "update %d: the stage's UVs %f, the game's %f" % [n, uv[0], want[3]])
	arc.flow.scene = GameFlow.NAMCO
	arc._title_frame()
	root.remove_child(arc)
	arc.free()


func _moves() -> void:
	var v := _view()
	v.tick(0, 20, 20)
	check(v.menu == 0 and v.glow_colour == ModeSelectView.GLOW_COLOURS[0] and v.glow_depth == 1.0 and is_equal_approx(v.glow_scale, 0.95)
			and v.panel_win.frame.state == 1 and v.desc_win.text == v.description(0),
			"LEGEND: the glow green and nearer, its scale from the level before the ramp, the panel opens, the description")
	check(is_equal_approx(v.levels[0], 0.1) and is_equal_approx(v.levels[1], 0.9) and v.levels[2] == 0.0, "the levels ramp by 0.1 (%s)" % [v.levels])
	for i in 12:
		v.tick(0, 20, 20)
	check(v.levels == [1.0, 0.0, 0.0] and is_equal_approx(v.glow_scale, 1.0), "clamped at 1 and 0")
	v.tick(2, 20, 20)
	check(v.glow_colour == ModeSelectView.GLOW_COLOURS[2] and v.panel_win.frame.state == 6
			and v.desc_win.text == v.description(2) and v.description(2).contains("300"), "TRAINING: blue, the panel closes, the time")
	var before: Array = v.levels.duplicate()
	v.tick(1, -1, 0)
	check(v.menu == 2 and v.levels == before, "the timer run out: no move, no ramp")
	v.free()


func _order() -> void:
	var v := _view()
	var tex := v.sprites().map(func(s: Dictionary) -> int: return s.tex)
	check(tex == [8, 6, 4, 7, 5, 3, 2, 9, 1, 0], "far to near, one depth LIFO: the dark emblems, then the bright ones, the glow, the frame, the pillars (%s)" % [tex])
	v.tick(0, 20, 20)
	tex = v.sprites().map(func(s: Dictionary) -> int: return s.tex)
	check(tex == [8, 6, 4, 7, 5, 3, 9, 1, 0, 2] and v.sprites()[9].centre == Vector2(156, 228), "after a move the glow is nearest, on LEGEND (%s)" % [tex])
	var s: Array = v.sprites()
	check(s[0].half == Vector2(128, 128) * 0.949999988079071 and s[9].colour.a == v.glow_alpha and s[8].half == Vector2(64, 224),
			"halves: the emblems 128 x their scale, the pillars 64 x 224")
	v.free()


func _panel() -> void:
	var rec := {id = 1, k = 3, lv = 42, stats = PackedByteArray([10, 20, 30, 40]), name = "PLAYER"}
	var v := _view(rec)
	v.tick(0, 20, 20)
	for i in 7:
		v.tick(0, 20, 20)
	check(v.face_shown() and v.face_frame() == 15, "the window stands: the face shows, frame DAT_004686e0[1] + (3 & 1)")
	var s: Array = v.sprites()
	check(s[0].tex == -1 and s[0].centre == Vector2(526, 216) and s[0].colour == Color(0, 0, 0, ModeSelectView.SHADOW_ALPHA) and s[-1].tex == -2
			and s[-1].centre == Vector2(518, 208) and s[-1].half == Vector2(28, 24), "the shadow farthest (depth 30) 8 px off, the face nearest")
	var l := v.panel_lines()
	check(l.size() == 7 and l[0][0] == Vector2(240, 158) and l[1][0] == Vector2(248, 192) and l[1][2] == "PLAYER" and l[2][2] == 42
			and l[3][0] == Vector2(264, 244) and l[3][2] == 10 and l[6][0] == Vector2(420, 270) and l[6][2] == 40,
			"the lines: the title at (x, y + 10), the name, Lv., STR / DEX / VIT / LUC (%s)" % [l])
	v.tick(1, 20, 20)
	check(not v.face_shown(), "closing: the face hides")
	var none := _view()
	none.tick(0, 20, 20)
	for i in 7:
		none.tick(0, 20, 20)
	check(not none.face_shown(), "no champion record: no face")
	v.free()
	none.free()


func _timer() -> void:
	check(SelectModel.shown_seconds(20, 0x10, true) == 20 and SelectModel.shown_seconds(9, 0x10, true) == -1
			and SelectModel.shown_seconds(9, 0x0f, true) == 9 and SelectModel.shown_seconds(9, 0x10, false) == 9
			and SelectModel.shown_seconds(-1, 0x10, true) == 0, "FUN_002925f8: 1 .. 9 seconds blink on frame bit 0x10, 0 below")


func _image() -> void:
	var img_path := OS.get_environment("SC3_B03_IMAGE")
	if img_path == "" or not FileAccess.file_exists(img_path):
		return
	var img := FileAccess.get_file_as_bytes(img_path)
	var at := func(a: int) -> int: return a - 0x100000
	var cstr := func(a: int) -> String:
		var o: int = at.call(a)
		var e := o
		while img[e] != 0:
			e += 1
		return img.slice(o, e).get_string_from_ascii()
	var bad := []
	for id in ModeSelectView.FACE_BY_ID.size():
		if img.decode_u16(at.call(0x4686e0) + 2 * id) != ModeSelectView.FACE_BY_ID[id]:
			bad.append(id)
	check(bad.is_empty() and img.decode_u16(at.call(0x4686e0) + 2 * ModeSelectView.FACE_BY_ID.size()) == 0,
			"FACE_BY_ID = DAT_004686e0 (%s)" % [bad])
	var fmts := [cstr.call(0x4d5fb8)]
	for a in [0x4d5fe0, 0x4d5fe8, 0x4d5ff8, 0x4d6008, 0x4d6018, 0x4d6028]:
		fmts.append(cstr.call(a))
	var mine := [ModeSelectView.PANEL_TITLE] + ModeSelectView.PANEL_FIELDS.map(func(f: Array) -> String: return f[1])
	check(fmts == mine and cstr.call(0x4686b0) == ModeSelectView.TITLE_TEXT, "the panel's formats and the title (%s)" % [fmts])
	var ids := []
	for i in 3:
		ids.append(img.decode_u32(at.call(0x4686d0) + 4 * i))
	check(ids == GameFlow.MENU_TEXTS, "the descriptions' ids DAT_004686d0 (%s)" % [ids])
