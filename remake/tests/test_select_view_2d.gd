extends SceneTree
## Tests of remake/select/select_view_2d.gd (SelectView2D: the character select's 2D half, docs/04 2.2.2).
##
##   godot --headless --path remake --script res://tests/test_select_view_2d.gd
##
## Without assets: the cells' entry slide (29 constant steps from (320, 340), the 30th frame the place of B03 0x455498), the face frame with
## the costume-B step on fighter cells only, the shadow's offset, the pulse clocks (cos of turns, back to 0 past 100) and the title's
## state machine (60 frames hidden, the shrink to its fit scale with the alpha rising by 2, the stretch from frame 151, gone from
## 167), the title's alpha byte / 255, the names' fit and place (FUN_0025e5a8), the mirror pick's state 4 / 3 with its SUBFACE
## copy half a period on and the pulse colour; the Legend mode's windows (made closed, the mode window opened when the title is done,
## swapped for the prompt at the first pick) and the RANDOM help box's window (the box waits for its grow, then the "?" fades in
## by 1/12 a frame before its clock runs); STGNAME (none on the RANDOM cell, the map table's targets, the start off screen on the
## picking side, halfway a frame, the corner once the stage is in); the Legend panel (made closed with the windows, opened with the
## mode window, kept through the second pick; the record's level, name and face of the choosing side's cell, the "?" texts on
## RANDOM); the frame's records widened about the middle of a 4:3 screen, their texels 1:1 and the mirrored source; the choosing
## sides' "COSTUME n", the Standard mode's window, the versus stage select's texts and the key guide, and the remake's own key help
## under them.  With select_ui.glb (make import): the textures load and the frame and label sheets have the sizes the sprites
## cut; with SC3_B03_IMAGE the Legend face table DAT_004686e0 equals the grid cells' frames.

var failures := 0


func _initialize() -> void:
	_cells()
	_pulse()
	_title()
	_names()
	_subface()
	_windows()
	_training_windows()
	_standard_window()
	_bg_order()
	_bg_places()
	_costume()
	_costume_text()
	_stage_text()
	_guide()
	_key_help()
	_help_box()
	_stage_name()
	_stage_box()
	_map_dots()
	_legend_panel()
	_assets()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _cells() -> void:
	check(SelectView2D.CELL_POS.size() == Roster.GRID.size() and SelectView2D.FACES.size() == Roster.GRID.size()
			and SelectView2D.THUMBS.size() == Roster.STAGE_GRID.size(), "a position, face and thumbnail per grid cell")
	for c in Roster.GRID.size():
		var hole: bool = Roster.GRID[c] == Roster.GRID_EMPTY
		check(hole == (SelectView2D.FACES[c] == SelectView2D.NO_FRAME) and (Roster.STAGE_GRID[c] == Roster.STAGE_EMPTY) == (SelectView2D.THUMBS[c] == SelectView2D.NO_FRAME),
				"cell %d: the holes have no face and no thumbnail" % c)
	check(SelectView2D.CELL_POS[0] == Vector2(59, 303) and SelectView2D.CELL_POS[29] == Vector2(581, 395), "the corners: x = 59 + 58 column, y 303 .. 395")
	var step := (Vector2(59, 303) - SelectView2D.CELL_START) / 30.0
	check(SelectView2D.cell_position(0, 0) == SelectView2D.CELL_START and SelectView2D.cell_position(0, 1).is_equal_approx(SelectView2D.CELL_START + step), "the first frame takes one step")
	check(SelectView2D.cell_position(0, 29).is_equal_approx(SelectView2D.CELL_START + step * 29), "the steps are constant")
	check(SelectView2D.cell_position(0, 30) == Vector2(59, 303) and SelectView2D.cell_position(0, 100) == Vector2(59, 303), "the 30th frame puts the cell on its place")
	check(SelectView2D.face(0, 0) == 0x3e and SelectView2D.face(0, 1) == 0x3f and SelectView2D.face(0, 3) == 0x3f, "a fighter cell: + k & 1")
	check(SelectView2D.face(Roster.GRID_START, 1) == 0, "the RANDOM cell keeps its frame")
	check(SelectView2D.shadow_offset(320, Vector2.ONE) == Vector2(0, 4) and SelectView2D.shadow_offset(0, Vector2.ONE) == Vector2(-10, 4)
			and SelectView2D.shadow_offset(640, Vector2(0.5, 0.5)) == Vector2(5, 2), "the shadow moves out from the centre, with the cell's scale")


func _pulse() -> void:
	check(is_equal_approx(SelectView2D.pulse(0), 1.0) and is_equal_approx(SelectView2D.pulse(50), -1.0) and absf(SelectView2D.pulse(25)) < 1e-6, "cos of t / 100 turns")
	check(SelectView2D._pulse_step(99.0) == 100.0 and SelectView2D._pulse_step(100.0) == 0.0, "the clock goes back to 0 once past 100")


func _title() -> void:
	var v := SelectView2D.new(null)
	var states := []
	var scales := []
	var alphas := []
	for _i in 170:
		v._title_step()
		states.append(v.title.state)
		scales.append(v.title.scale)
		alphas.append(v.title.alpha)
	check(states[58] == 0 and states[59] == 2, "60 frames hidden (state 2 from the 60th)")
	check(is_equal_approx(scales[60], 10.0 - 0.4) and is_equal_approx(alphas[60], 34.0), "the first shrink step: 0.4, the alpha + 2")
	check(is_equal_approx(scales[149], v.title.fit), "the shrink stops at the fit scale (%f)" % scales[149])
	check(states[149] == 2 and states[150] == 4, "the stretch starts at frame 151")
	check(is_equal_approx(alphas[151], alphas[150] - 10.0) and is_equal_approx(scales[151], v.title.fit + 0.39999998), "the stretch: + 0.4, the alpha - 10")
	check(states[165] == 4 and states[166] == 5, "gone from frame 167")
	v.free()


func _names() -> void:
	check(is_equal_approx(SelectView2D.title_alpha(255.0), 1.0) and is_equal_approx(SelectView2D.title_alpha(128.0), 128.0 / 255.0)
			and SelectView2D.title_alpha(300.0) == 1.0, "the title's alpha byte is / 255 (FUN_0011ae08), not / 128")
	check(SelectView2D.name_scale(200.0) == 0.75 and is_equal_approx(SelectView2D.name_scale(500.0), 250.0 / 500.0 * 0.75),
			"a name wider than 250 px at 0.75 is fitted on x")
	check(SelectView2D.name_x(0, 100.0) == 102.0 and SelectView2D.name_x(1, 100.0) == 438.0,
			"centred in its half, 8 px off the centre line")


## The fighter cells' states.  Regression: a shared cell pulsed only once both sides had confirmed it (the game's does while they
## choose), on a clock of its own (P1's cursor's); a cell a cursor left went back to costume A's face.
func _subface() -> void:
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	var zero := func() -> float: return 0.0
	var zero_int := func() -> int: return 0
	m.cursor = [3, 6]
	m.k = [1, 0]
	v.cursor_t[0] = 69.0
	v.step()
	check(v.cell_state == {3: SelectView2D.FULL, 6: SelectView2D.FULL} and v.cell_face == {3: 1, 6: 0} and v.pulsing_cell() == -1,
			"each cursor's cell full size in its variant's face (%s, %s)" % [v.cell_state, v.cell_face])
	m.cursor[1] = 3
	v.step()
	check(v.cell_state == {3: SelectView2D.COPYING, 6: SelectView2D.SMALL} and v.cell_t == 70.0 and v.subface_t == 21.0,
			"both on one cell: state 4 on P1's cursor's clock, the copy a step past (t + 50) mod 100 (%s, %f, %f)" % [v.cell_state, v.cell_t, v.subface_t])
	v.step()
	check(v.cell_state[3] == SelectView2D.PULSING and v.cell_t == 71.0 and v.subface_t == 22.0, "state 3: both clocks step")
	for _i in 30:
		v.step()
	check(v.cell_t == 0.0 and v.subface_t == 52.0, "the cell's clock wraps past 100 (%f, %f)" % [v.cell_t, v.subface_t])
	m.confirm(0, zero, zero_int)
	v.step()
	check(v.cell_state[3] == SelectView2D.PULSING and v.cell_face[3] == 1, "a confirm changes nothing, the face P1's")
	m.cursor[1] = 6
	m.k[1] = 3
	v.step()
	check(v.cell_state == {3: SelectView2D.SMALL, 6: SelectView2D.FULL} and v.cell_face == {3: 1, 6: 3},
			"P2 leaves: the cell small under P1's confirmed cursor, its face kept (%s, %s)" % [v.cell_state, v.cell_face])
	m.cursor[1] = 3
	m.confirm(1, zero, zero_int)
	v.step()
	v.step()
	check(v.cell_state[3] == SelectView2D.PULSING, "moved back and confirmed in one frame: the mirror pick pulses on")
	v.show_stage(true)
	check(v.cell_state.is_empty(), "the stage select puts every cell back")
	v.free()
	m = SelectModel.new()                              # Standard: the computer's side has no cursor on the grid
	m.solo(0)
	m.cursor = [3, 6]
	v = SelectView2D.new(m)
	v.step()
	check(v.cell_state == {3: SelectView2D.FULL}, "a side without a pick marks no cell (%s)" % [v.cell_state])
	var c := SelectView2D.pulse_colour(0.0, false)
	var c1 := SelectView2D.pulse_colour(0.0, true)
	var c2 := SelectView2D.pulse_colour(50.0, false)
	check(c == Color(1, 1, 1, 1) and c1 == Color(1.5, 1.5, 1.5, 1) and c2.is_equal_approx(Color(0, 0, 0, 0)),
			"the pulse: alpha cos x 0.5 + 0.5, the colour 1.5 times on a single-variant cell")
	v.free()


func _legend_panel() -> void:
	var r0 := SelectView2D.legend_panel_rect()
	check(r0 == Rect2(346, 152, 276, 82) and SelectView2D.legend_panel_window(r0) == Rect2(356, 162, 256, 62),
			"FUN_002698f8(346, 152, 276, 82), its window 10 px in")
	var m := SelectModel.new()
	var t := LegendTable.new()
	m.legend_mode(t)
	var v := SelectView2D.new(m)
	var zero := func() -> float: return 0.0
	var zero_int := func(_n: int) -> int: return 0
	v.step()
	check(v.legend_panel != null and v.legend_panel.state() == 6 and v.legend_panel.rect == Rect2(356, 162, 256, 62)
			and v.legend_panel.colour_a == Color(0, 0, 0, 0.59999996) and v.legend_panel.colour_b == v.legend_panel.colour_a,
			"made with the mode windows, (0, 0, 0, 0.6) both, closed at once")
	while v.title.state != 5:
		v.step()
	check(v.legend_panel.state() == 1, "opened with the mode window when the title is done")
	for i in 7:
		v.step()
	check(v.legend_panel.state() == GameWindow.STANDING and not v.legend_panel.text_shown(), "it stands, without a text of its own")
	m.cursor[0] = 3
	var r := t.record_of(0x01)
	var p := v.legend_panel_content(m.legend_code())
	check(m.legend_code() == 0x01 and p.lv == "Lv.%3d" % r.lv and p.lv.length() == 6 and p.name == r.name
			and p.face == SelectView2D.FACES[3] + (int(r.k) & 1), "side 0's cell: its fighter's record, level, name and face (%s)" % [p])
	m.cursor[0] = 24
	check(v.legend_panel_content(m.legend_code()) == {lv = "Lv.???", name = "??????????", face = 0}, "RANDOM: the question marks, frame 0")
	m.cursor[0] = 3
	m.confirm(0, zero, zero_int)
	m.cursor[1] = 0
	v.step()
	var r2 := t.record_of(0x24)
	check(m.legend_code() == 0x24 and v.legend_panel_content(0x24).name == r2.name and v.legend_panel.state() == GameWindow.STANDING,
			"the second pick: side 1's cell, the panel stays")
	m.normal_mode()
	v.step()
	check(v.legend_panel == null and m.legend_code() == -1 and m.legend_record(1).is_empty(), "out of the Legend mode: no panel")
	# regression: for player 2 the windows stood on its own half (FUN_0025fdd8: side 0's half without a player there)
	check(SelectView2D.legend_panel_rect(0) == Rect2(18, 152, 276, 82), "player 2's panel: x = 18")
	var m2 := SelectModel.new()
	m2.legend_mode(t, 1)
	var v2 := SelectView2D.new(m2)
	v2.step()
	check(v2.legend_panel.rect == Rect2(28, 162, 256, 62) and v2.mode_win.rect.position.x == SelectView2D.MODE_X[0],
			"player 2's windows on the left half (%s)" % [v2.mode_win.rect])
	# side 1's confirm opens side 0's pick after side 0's turn: the shared cell pulses from the frame after [capture select_legend2.json]
	m2.cursor[1] = 3
	v2.step()
	m2.confirm(1, zero, zero_int)
	var shown := []
	for _i in 3:
		m2.step(zero, zero_int)
		v2.step()
		shown.append([m2.cursor[0] == 3, v2.cell_state.get(3)])
	check(shown == [[false, SelectView2D.FULL], [true, SelectView2D.FULL], [true, SelectView2D.COPYING]], "the second pick's cell (%s)" % [shown])
	v2.free()
	var img_path := OS.get_environment("SC3_B03_IMAGE")
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := FileAccess.get_file_as_bytes(img_path)
		var bad := []
		for c in Roster.GRID.size():
			var id: int = Roster.GRID[c]
			if id < Roster.GRID_RANDOM and img.decode_u16(0x4686e0 - 0x100000 + 2 * id) != SelectView2D.FACES[c]:
				bad.append(c)
		check(bad.is_empty(), "DAT_004686e0[id] = the grid cell's frame (%s)" % [bad])
	v.free()


func _windows() -> void:
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	var zero := func() -> float: return 0.0
	var zero_int := func(_n: int) -> int: return 0
	v.step()
	check(v.mode_win == null and v.prompt_win == null, "the versus select has no mode window")
	m.legend = {1: 0}
	m.second = 1
	m.cursor[0] = 3
	v.step()
	check(v.mode_win != null and v.prompt_win != null and v.mode_win.state() == 6 and v.mode_win.panel_shown()
			and v.mode_win.rect == Rect2(356, 80, 256, 36) and v.prompt_win.rect == Rect2(356, 80, 256, 62),
			"the Legend mode: both windows made in the second half at y 80 and closed (shrinking at once)")
	while v.title.state != 5:
		v.step()
	check(v.mode_win.state() == 1 and v.prompt_win.state() == GameWindow.HIDDEN, "the end of the title opens the mode window")
	for i in 7:
		v.step()
	check(v.mode_win.text_shown() and v.mode_win.text == "LEGEND MODE", "it stands with its text")
	m.confirm(0, zero, zero_int)
	m._open_second()                                   # (two model steps on)
	v.step()
	check(v.mode_win.killed() and v.prompt_win.state() == 1, "the first pick: the mode window closes for good, the prompt opens")
	for i in 7:
		v.step()
	check(v.mode_win == null and v.prompt_win.text_shown() and v.prompt_win.font == SysFont.SMALL, "the mode window is gone, the prompt stands")
	m.legend = {}
	m.second = -1
	v.step()
	check(v.legend_panel == null and v.prompt_win != null and v.prompt_win.killed(),
			"out of the Legend mode (a joining player, FUN_00261418): the panel ends, the prompt closes for good")
	for i in 7:
		v.step()
	check(v.mode_win == null and v.prompt_win == null, "then no windows")
	v.free()
	# the first pick confirmed in the last frames of the title: the end of the title must not open the killed window again
	var probe := SelectView2D.new(SelectModel.new())
	while probe.title.state != 5:
		probe.step()
	var f5 := probe.frame
	probe.free()
	var m2 := SelectModel.new()
	var v2 := SelectView2D.new(m2)
	m2.legend = {1: 0}
	m2.second = 1
	m2.cursor[0] = 3
	while v2.frame < f5 - 3:
		v2.step()
	m2.confirm(0, zero, zero_int)
	m2._open_second()                                  # (two model steps on)
	for i in 12:
		v2.step()
	check(v2.title.state == 5 and v2.mode_win == null and v2.prompt_win.text_shown(),
			"a pick just before the title's end: the mode window still goes for good, the prompt stands")
	v2.free()



## Training's windows: the mode window over the computer's half (P2 the player: x 28), killed at the player's pick, which starts
## the prompt task: text 0x6000044 centred on (320, 192), sized from the text, gone after 240 frames or once both have chosen.
func _training_windows() -> void:
	var zero := func() -> float: return 0.0
	var zero_int := func() -> int: return 0
	var m := SelectModel.new()
	m.training_mode(1)
	var v := SelectView2D.new(m)
	v.step()
	check(v.mode_win != null and v.prompt_win == null and v.mode_win.rect == Rect2(28, 136, 256, 36) and v.mode_win.state() == 6,
			"the mode window on side 0's half at y 136, closed at once")
	while v.title.state != 5:
		v.step()
	for i in 8:
		v.step()
	check(v.mode_win.text_shown() and v.mode_win.text == "TRAINING MODE", "it opens with the title's end")
	m.confirm(1, zero, zero_int)
	m.step(zero, zero_int)
	v.step()
	check(not v.mode_win.killed(), "the confirm's own frame leaves the mode window")
	m.step(zero, zero_int)
	m.step(zero, zero_int)
	v.step()
	check(v.mode_win.killed() and v.prompt_win != null and v.prompt_win.text == "Please select your opponent."
			and v.prompt_win.font == SysFont.MEDIUM, "the player's pick: the mode window goes, the prompt opens")
	var r := v.prompt_win.rect
	check(r.get_center().is_equal_approx(Vector2(320, 192)) and r.size.x >= GameWindow.MIN_SIZE.x, "centred on (320, 192): %s" % r)
	if v.sf.ok:
		var size := GameWindow.text_size(v.prompt_win.text, v.sf, SysFont.MEDIUM, true)
		check(r.size == size and size.y == v.sf.measure("A", SysFont.MEDIUM, true, Vector2.ONE).y + GameWindow.TEXT_PAD,
				"sized from its one line: %s" % size)
	for i in SelectView2D.TRAINING_PROMPT_FRAMES - 1:
		v.step()
	check(v.prompt_win != null and not v.prompt_win.killed(), "it stands 240 frames")
	v.step()
	check(v.prompt_win.killed(), "then closes")
	for i in 8:
		v.step()
	check(v.prompt_win == null and v.mode_win == null, "and goes")
	v.free()
	var m2 := SelectModel.new()
	m2.training_mode(0)
	var v2 := SelectView2D.new(m2)
	v2.step()
	check(v2.mode_win.rect.position == Vector2(356, 136), "P1 the player: the mode window at x 356")
	m2.confirm(0, zero, zero_int)
	m2.step(zero, zero_int)
	m2.step(zero, zero_int)
	v2.step()
	m2.confirm(1, zero, zero_int)
	v2.step()
	check(v2.prompt_win.killed(), "both chosen: the prompt closes")
	v2.free()

## BG00 .. BG05 share one depth bucket, drawn LIFO: the frame with the timer's oval over the marble wall.
func _bg_order() -> void:
	var order := SelectView2D.bg_draw_order()
	var frame_at := order.find(SelectView2D.BG[0])
	check(order.size() == SelectView2D.BG.size() and frame_at == order.size() - 1
			and order.find(SelectView2D.BG[4]) < frame_at and order.find(SelectView2D.BG[5]) < frame_at,
			"the reverse of the record order: the marble halves first, the frame (2D 1) last")


## Art for a 16:9 screen (the records' 0xc0, the task's +0x6f bit 0x80): 1.2444 times as wide about x 320 on a 4:3 one.
## Regressions: drawn at its own width the marble showed a second pillar at each side, and with the whole 192-row sheet squeezed
## into 176 lines it ended above the screen's bottom.
func _bg_places() -> void:
	var wall := SelectView2D.bg_rect(SelectView2D.BG[4])
	check(is_equal_approx(wall.position.x, 320.0 - 320.0 * SelectView2D.BG_WIDEN) and is_equal_approx(wall.end.x, 320.0)
			and wall.position.y == 274.0 and wall.end.y == 450.0, "the left marble half: 78 px off the screen, to the middle (%s)" % wall)
	var right := SelectView2D.bg_rect(SelectView2D.BG[5])
	check(is_equal_approx(right.size.x, wall.size.x) and is_equal_approx(right.position.x, 320.0 - SelectView2D.BG_WIDEN),
			"the right one overlaps it by a widened pixel (%s)" % right)
	var frame := SelectView2D.bg_rect(SelectView2D.BG[0])
	check(is_equal_approx(frame.position.x, 320.0 - 256.0 * SelectView2D.BG_WIDEN) and frame.position.y == 218.0
			and frame.size.y == 129.0, "the frame about its centre, a pixel more (%s)" % frame)
	var blades := [SelectView2D.bg_rect(SelectView2D.BG[2]), SelectView2D.bg_rect(SelectView2D.BG[3])]
	check(is_equal_approx(blades[0].position.x - 320.0, 320.0 - blades[1].end.x) and blades[0].end.x > 640.0,
			"the blades mirror each other and leave the screen (%s)" % [blades])
	check(SelectView2D.bg_source(SelectView2D.BG[4]) == Rect2(0, 0, 320, 176) and SelectView2D.bg_source(SelectView2D.BG[2]) == Rect2(0, 0, 296, 48)
			and SelectView2D.bg_source(SelectView2D.BG[0]) == Rect2(0, 0, 512, 128), "the sheets' texels up to the sprite's size")
	check(SelectView2D.screens_wide(Vector2(640, 480)) == 1.0 and SelectView2D.screens_wide(Vector2(480, 800)) == 1.0
			and is_equal_approx(SelectView2D.screens_wide(Vector2(1280, 720)), 4.0 / 3.0), "a 16:9 window is 4 / 3 of a 4:3 one")
	for window: Vector2 in [Vector2(640, 480), Vector2(1280, 800), Vector2(1280, 720), Vector2(2400, 1080)]:
		var wide := SelectView2D.screens_wide(window)
		var k := BoutHud.fit_rect(window).size.x / 640.0
		var halves := [SelectView2D.bg_rect(SelectView2D.BG[4], wide), SelectView2D.bg_rect(SelectView2D.BG[5], wide)]
		check((320.0 - halves[0].position.x) * k >= window.x * 0.5 - 0.01 and (halves[1].end.x - 320.0) * k >= window.x * 0.5 - 0.01,
				"the wall reaches both sides of a %s window (%s)" % [window, halves])
	check(SelectView2D.bg_rect(SelectView2D.BG[4], 1.0) == wall, "no narrower than on a 4:3 screen")
	for i in 4:
		check(SelectView2D.bg_rect(SelectView2D.BG[i], 2.0) == SelectView2D.bg_rect(SelectView2D.BG[i]), "the frame, the emblem and the blades keep their width (%d)" % i)
	check(SelectView2D.mirrored(Rect2(16, 8, 32, 24)) == Rect2(Vector2(16, 8), Vector2(-32, 24)),
			"a mirrored source keeps its left edge, its width negative")


## The Standard mode's window on the computer's half: it stands through the pick and goes with a challenger's join.
func _standard_window() -> void:
	var zero := func() -> float: return 0.0
	var zero_int := func() -> int: return 0
	for s in 2:
		var m := SelectModel.new()
		m.solo(s)
		var v := SelectView2D.new(m)
		v.step()
		check(v.mode_win != null and v.prompt_win == null and v.mode_win.rect == Rect2(SelectView2D.MODE_X[1 - s], 136, 256, 36)
				and v.mode_win.state() == 6, "P%d alone: the window on the other half, closed at once" % (s + 1))
		while v.title.state != 5:
			v.step()
		for i in 8:
			v.step()
		check(v.mode_win.text_shown() and v.mode_win.text == "STANDARD MODE", "it opens with the title's end")
		m.confirm(s, zero, zero_int)
		m.step(zero, zero_int)
		v.step()
		check(not v.mode_win.killed() and v.mode_win.text_shown(), "the pick leaves it")
		m.versus_join()
		v.step()
		check(v.mode_win == null or v.mode_win.killed(), "a challenger's join closes it")
		for i in 8:
			v.step()
		check(v.mode_win == null and v.versus(), "versus has none")
		v.free()


## "COSTUME n": per choosing side, its variant; none on the RANDOM cell, of a side that has chosen or has no pick.
func _costume() -> void:
	var zero := func() -> float: return 0.0
	var zero_int := func(_n := 0) -> int: return 0
	var m := SelectModel.new()
	m.cursor = [3, 6]
	m.k = [1, 0]
	var v := SelectView2D.new(m)
	v.step()
	check(v.costume == [1, 0], "both sides choose (%s)" % [v.costume])
	m.cursor[1] = Roster.GRID_START
	v.step()
	check(v.costume == [1, -1], "none on the RANDOM cell (%s)" % [v.costume])
	m.confirm(0, zero, zero_int)
	v.step()
	check(v.costume[0] == 1, "the confirm's own frame still shows it")
	v.step()
	check(v.costume == [-1, -1], "gone from the next (%s)" % [v.costume])
	v.free()
	m = SelectModel.new()
	m.solo(1)
	m.cursor = [3, 6]
	v = SelectView2D.new(m)
	v.step()
	check(v.costume[0] == -1 and v.costume[1] == m.k[1], "the computer's side has none (%s)" % [v.costume])
	v.free()
	m = SelectModel.new()
	m.legend_mode(LegendTable.new())
	v = SelectView2D.new(m)
	m.cursor = [3, 6]
	v.step()
	check(v.costume == [m.k[0], -1], "the Legend mode: the own fighter's (%s)" % [v.costume])
	m.confirm(0, zero, zero_int)
	while m.waiting(1):
		m.step(zero, zero_int)
	m.cursor[1] = 6
	v.step()
	v.step()
	check(v.costume == [-1, -1], "not the Legend character's (%s)" % [v.costume])
	v.free()


## `runs` of one palette.
func _of_palette(runs: Array, code: int) -> Array:
	return runs.filter(func(r): return r.palette == code)


## The bounds of `runs`' glyphs.
func _bounds(runs: Array) -> Rect2:
	var out := Rect2()
	for r in runs:
		for q in r.quads:
			out = q[0] if out.size == Vector2.ZERO else out.merge(q[0])
	return out


func _costume_text() -> void:
	var v := SelectView2D.new(null)
	if not v.sf.ok:
		print("system font checks skipped (run make import)")
		v.free()
		return
	check(SelectView2D.costume_runs(v.sf, 0, -1, "COSTUME %d").is_empty(), "no variant, no label")
	var label := func(s: int, k: int) -> Rect2:
		return _bounds(_of_palette(SelectView2D.costume_runs(v.sf, s, k, "COSTUME %d"), SelectView2D.SIDE_CODES[s]))
	for s in 2:
		var runs := SelectView2D.costume_runs(v.sf, s, 1, "COSTUME %d")
		var under := _of_palette(runs, SelectView2D.SHADOW_CODE)
		var over := _of_palette(runs, SelectView2D.SIDE_CODES[s])
		check(under.size() > 0 and under.size() == over.size() and runs == under + over, "P%d: the shadow first, then the side's colour (%s)"
				% [s + 1, runs.map(func(r): return r.palette)])
		check(over.reduce(func(n, r): return n + r.quads.size(), 0) == 8, "COSTUME 2: eight glyphs")
		var a := _bounds(under)
		var b := _bounds(over)
		check(is_equal_approx(a.position.y - b.position.y, 2.0) and is_equal_approx(a.position.x - b.position.x, 1.0 if s == 0 else -1.0),
				"the shadow 2 px down, a pixel to the right of P1's, to the left of P2's (%s, %s)" % [a, b])
		check(under[0].modulate.a < over[0].modulate.a, "the shadow is see-through")
	check(absf(label.call(1, 0).end.x - 616.0) < 8.0 and absf(label.call(1, 1).end.x - 616.0) < 8.0,
			"P2's ends at x 616 (%s, %s)" % [label.call(1, 0), label.call(1, 1)])
	check(absf(label.call(0, 0).position.x - 24.0) < 8.0, "P1's starts at x 24 (%s)" % label.call(0, 0))
	v.free()


## The versus stage select: the picking side's line 12 frames of 16, PLEASE WAIT on the other half all the time.
func _stage_text() -> void:
	var v := SelectView2D.new(null)
	if not v.sf.ok:
		v.free()
		return
	for s in 2:
		var shown := []
		for t in 32:
			shown.append(SelectView2D.stage_text_runs(v.sf, s, "%s SELECT STAGE", "P1", t).size())
		check(shown.count(3) == 24 and shown.count(1) == 8 and shown[11] == 3 and shown[12] == 1 and shown[16] == 3,
				"P%d picks: 12 frames on, 4 off (%s)" % [s + 1, shown])
		var runs := SelectView2D.stage_text_runs(v.sf, s, "%s SELECT STAGE", ["P1", "P2"][s], 0)
		check(runs[0].palette == SelectView2D.SHADOW_CODE and runs[1].palette == SelectView2D.SIDE_CODES[s], "the shadow under the side's colour")
		var line := _bounds([runs[1]])
		check(absf(line.get_center().x - SelectView2D.STAGE_TEXT_X[s]) < 4.0 and line.size.x < SelectView2D.STAGE_TEXT_FIT + 8.0,
				"centred on the picking half, its advance 200 px at most (%s)" % line)
		var wait := _bounds([runs[2]])
		check(absf(wait.get_center().x - SelectView2D.STAGE_TEXT_X[1 - s]) < 4.0, "PLEASE WAIT on the other (%s)" % wait)
	v.free()


## The key guide: the costume's key until the stage select, in the Legend mode while the own fighter is picked; the confirm's always,
## 18 px short of the right edge.
func _guide() -> void:
	var zero := func() -> float: return 0.0
	var zero_int := func(_n := 0) -> int: return 0
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	check(v.versus() and v.guide_costume(), "versus: both keys")
	if v.kf.ok:
		var both := v.guide_pieces()
		check(both.filter(func(p): return p.has("icon")).size() == 4, "one key's icon and three")
		v.show_stage(true)
		check(not v.guide_costume(), "the stage select: no costume")
		var one := v.guide_pieces()
		check(one.filter(func(p): return p.has("icon")).size() == 3, "the confirm's three keys")
		var end := 0.0
		for p in one:
			for q in p.get("quads", []):
				end = maxf(end, q.rect.end.x)
		check(end > 600.0 and end <= 640.0 - SelectView2D.GUIDE_GAP, "it ends short of the right edge (%f)" % end)
	else:
		v.show_stage(true)
		check(not v.guide_costume(), "the stage select: no costume")
	v.free()
	m = SelectModel.new()
	m.legend_mode(LegendTable.new())
	v = SelectView2D.new(m)
	m.cursor = [3, 6]
	check(v.guide_costume() and not v.versus(), "the Legend mode's own fighter")
	m.confirm(0, zero, zero_int)
	while m.waiting(1):
		m.step(zero, zero_int)
	check(not v.guide_costume(), "its Legend character has no costume to change")
	v.free()
	m = SelectModel.new()
	m.solo(0)
	v = SelectView2D.new(m)
	check(v.guide_costume() and not v.versus(), "Standard: both keys, not versus")
	v.free()


## The remake's own key help stands under the game's texts at the top, whatever the window's size.
func _key_help() -> void:
	if not ResourceLoader.exists(SelectView2D.SELECT_UI):
		return
	var select: GDScript = load("res://select/select.gd")
	for size: Vector2 in [Vector2(640, 480), Vector2(1280, 720), Vector2(480, 800)]:
		var place: Rect2 = select.help_rect(size)
		var r := BoutHud.fit_rect(size)
		var line := (place.position.y - r.position.y) / r.size.y * SelectView2D.SCREEN.y
		var right := (place.end.x - r.position.x) / r.size.x * SelectView2D.SCREEN.x
		check(line > SelectView2D.STAGE_TEXT_SHADOW_Y + 9.0 and right < SelectView2D.legend_panel_rect().position.x and place.size.x > 0.0,
				"under the texts at the top, left of the second half's windows in a %s window: line %f, right %f" % [size, line, right])
		var left := SelectView2D.SCREEN.x - right            # player 2's, mirrored
		check(left > SelectView2D.legend_panel_rect(0).end.x, "mirrored right of the first half's windows (%f)" % left)


func _help_box() -> void:
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	m.cursor[0] = Roster.GRID_START
	m.cursor[1] = 3
	for i in SelectView2D.ENTRY_FRAMES - 1:
		v.step()
	check(v.help_box[0].is_empty(), "no box during the entry")
	v.step()
	var b: Dictionary = v.help_box[0]
	check(not b.is_empty() and v.help_box[1].is_empty() and b.win.state() == 1 and b.win.colour_a == Color(0.099999994, 0.099999994, 0.099999994, 0.79999995)
			and b.win.colour_b == Color(0.19999999, 0.19999999, 0.19999999, 0.84999996), "the RANDOM cell's box: its window opens with it")
	check(b.w >= 180.0 and b.w <= 256.0 and is_equal_approx(b.win.rect.get_center().x, 160.0)
			and is_equal_approx(b.win.rect.size.y, 160.0), "180 .. 256 wide, 160 tall, centred at x 160 (%s)" % b.win.rect)
	for i in 5:
		v.step()
	check(b.fade == 0.0, "the box waits while the window grows")
	v.step()
	check(is_equal_approx(b.fade, 1.0 / 12.0) and b.t == 0.0, "grown: the icon fades in by 1/12")
	for i in 11:
		v.step()
	check(b.fade < 1.0, "twelve float32 steps of 1/12 stay below 1 (%.9f)" % b.fade)
	v.step()
	check(b.fade == 1.0 and b.t == 0.0, "the thirteenth reaches 1")
	v.step()
	check(b.t == SelectView2D.HELP_ICON_RATE, "then its clock runs (%f)" % b.t)
	var lay := v.help_body(b, SelectView2D.TEXT_RANDOM_FIGHTER)
	if lay.lines.is_empty():
		print("help body checks skipped (no kanji_font.glb: make import)")
	else:
		# FUN_00268e38 measures the body at 20 px a line (40, not above 42.5: the box stays 160 tall), FUN_00269388 fits it to
		# 256 - 6 and centres its lines from 132 px: every glyph inside the panel's fill (the window's rectangle + 6 px)
		var fill := (b.win as GameWindow).rect.grow(GameWindow.INNER)
		var inside: bool = lay.lines.size() == 2
		for quads in lay.lines:
			for q in quads:
				inside = inside and fill.encloses(q.rect)
		check(inside and lay.scale.x < 1.0, "the body's two lines fitted inside the box (%s, %s)" % [fill, lay.scale])
	m.cursor[0] = 3
	v.step()
	check(v.help_box[0].is_empty(), "the cursor leaves: the box and its window go")
	# the confirm: FUN_00268728 swaps the box for the confirmed one (FUN_00268560 -> +0xa8 = 1, FUN_00268e38 / FUN_00269388)
	m.cursor[0] = Roster.GRID_START
	v.step()
	var open_box: Dictionary = v.help_box[0]
	m.confirm(0, func(): return 0.0, func(): return 0)
	v.step()
	var d: Dictionary = v.help_box[0]
	check(not open_box.done and d.done and d.win == null and is_equal_approx(d.rect.get_center().y, 132.0)
			and is_equal_approx(d.rect.size.y, 160.0) and is_equal_approx(d.rect.get_center().x, 160.0),
			"confirmed: a new box without a window, centred 20 px higher (%s)" % d.rect)
	check(is_equal_approx(d.title_a, 1.0 / 12.0) and is_equal_approx(d.fade, 1.0 / 12.0) and d.t == 0.0,
			"its title and its \"?\" fade in from the first frame (%f, %f)" % [d.title_a, d.fade])
	for i in 12:
		v.step()
	check(d.title_a == 1.0 and d.fade == 1.0 and d.t == 0.0, "both reach 1 on the thirteenth frame")
	v.stage_phase = true
	v.step()
	check(v.help_box[0].is_empty(), "the stage select ends it (the select's state above 4)")
	v.free()


func _stage_name() -> void:
	check(SelectView2D.stage_name_target(2, 100) == Vector2(466, 181), "a point right of the centre: the name ends 16 px right of it, 14 px below")
	check(SelectView2D.stage_name_target(0, 100) == Vector2(147, 120), "left of it: the name starts 16 px left of it")
	check(SelectView2D.stage_name_target(12, 100) == Vector2(300, 199), "from y 200 on: 32 px above")
	check(SelectView2D.stage_name_target(14, 100) == Vector2(270, 160), "a cell off the map: centred on (320, 160)")
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	v.show_stage(true, 0)
	m.stage_cell = Roster.STAGE_GRID.find(Roster.GRID_RANDOM)
	v.step()
	check(v.stage_name.is_empty(), "the RANDOM cell has no record: no name")
	m.stage_cell = 0
	v.step()
	var n := v.stage_name
	var w: float = n.size.x
	check(n.cell == 0 and n.text == Roster.stage_name(2, 0) and n.target == SelectView2D.stage_name_target(0, w),
			"a stage cell: its name aimed at its point (%s)" % [n])
	check(n.pos == Vector2((-640.0 + n.target.x) * 0.5, n.target.y), "it starts at x -640 on the target's y and moves halfway")
	v.stage_loaded = true
	for i in 30:
		v.step()
	check(n.target == Vector2(32, 200) and n.pos.distance_to(n.target) < 0.01, "the stage in: on to the first side's corner (%s)" % n.pos)
	v.stage_loaded = false
	v.show_stage(true, 1)
	m.stage_cell = 3
	v.step()
	n = v.stage_name
	check(n.cell == 3 and n.pos.x == (1280.0 + n.target.x) * 0.5, "the second side picking: from x 1280")
	v.stage_loaded = true
	v.step()
	check(n.target == Vector2(608.0 - n.size.x, 200), "its corner: x 608 - the width")
	v.show_stage(false)
	v.step()
	check(v.stage_name.is_empty(), "back to the fighters: no name")
	v.free()


## Regression: the stage select's RANDOM box had no "?" and took its fit width from the icon; FUN_00268e38 makes the icon task
## for every box code below 8 (the stage box's is 0) and sets +0x98 from the box's widest (400 - 6, a side's 256 - 6).
func _stage_box() -> void:
	check(SelectView2D.help_fit(0) == 250.0 and SelectView2D.help_fit(1) == 250.0 and SelectView2D.help_fit(2) == 394.0,
			"the fit widths: 256 - 6 for a side's box, 400 - 6 for the stage select's")
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	v.show_stage(true, 0)
	m.stage_cell = Roster.STAGE_GRID.find(Roster.GRID_RANDOM)
	for i in SelectView2D.ENTRY_FRAMES:
		v.step()
	var b: Dictionary = v.help_box[2]
	check(not b.is_empty() and b.fit == 394.0 and is_equal_approx((b.rect as Rect2).get_center().x, 320.0)
			and b.w >= 180.0 and b.w <= 400.0, "the stage RANDOM cell's box: centred at x 320, 180 .. 400 wide, fitted to 394")
	for i in 5:
		v.step()
	check(b.fade == 0.0, "the box waits while the window grows")
	v.step()
	check(is_equal_approx(b.fade, 1.0 / 12.0), "then its \"?\" fades in, like a side's (%f)" % b.fade)
	v.free()


## The curtain's dots (FUN_0025e910): a glyph 0xa5 per stage cell on the map, the cursor's larger at priority 2 and pulsing.
func _map_dots() -> void:
	check(SelectView2D.dot_pulse(0) == 1.0 and SelectView2D.dot_pulse(8) == 2.0 and absf(SelectView2D.dot_pulse(24)) < 1e-6
			and SelectView2D.dot_pulse(32) == 1.0, "the pulse: sin((tick & 0x1f) / 32 turns) + 1")
	var dots := 0
	for c in SelectView2D.STAGE_MAP:
		if Roster.stage_of_cell(c).x >= 0:
			dots += 1
	var sf := SysFont.shared()
	if not sf.ok:
		print("map dot run checks skipped (no sys_font.glb: make import)")
		return
	var none := SelectView2D.map_dots(sf, -1, 0.5, 0)
	var quads := 0
	var ok := true
	for r in none:
		quads += (r.quads as Array).size()
		ok = ok and r.palette == SelectView2D.DOT_PALETTE and r.priority == 1 and r.modulate.is_equal_approx(Color(0.375, 0.375, 0.375, 0.5))
	check(ok and quads == dots, "no cursor dot: %d grey glyphs in colour code 7 at the curtain's alpha (%d)" % [dots, quads])
	var cell := 0
	var at: Vector2 = SelectView2D.STAGE_NAME_ORIGIN + SelectView2D.STAGE_MAP[cell]
	var runs := SelectView2D.map_dots(sf, cell, 1.0, 8)
	var last: Dictionary = runs[-1]
	var q: Rect2 = last.quads[0][0]
	var grey_q: Rect2 = none[0].quads[0][0]
	# FUN_0011f6c8 centres the pen's advance (the cell width x the scale), the quad is a texel wider: within a pixel
	check(last.priority == 2 and last.quads.size() == 1 and q.get_center().distance_to(at) < 1.0
			and is_equal_approx(q.size.x, grey_q.size.x * 1.25) and is_equal_approx(last.modulate.r, 255.0 / 128.0),
			"the cursor's dot: centred on its point, 1.25 x, at the pulse's top (2 -> 255 / 128), drawn last (%s)" % [q])
	var rest := 0
	for r in runs:
		if r.priority == 1:
			rest += (r.quads as Array).size()
			ok = ok and is_equal_approx((r.quads[0][0] as Rect2).size.x, grey_q.size.x)
	check(ok and rest == dots - 1, "the others stay grey at 1 x after it (`$l` resets the scale)")


func _assets() -> void:
	if not ResourceLoader.exists(SelectView2D.SELECT_UI):
		print("select_ui checks skipped (run make import)")
		return
	var v := SelectView2D.new(SelectModel.new())
	check(v.ok and v.chrface.size() == 74 and v.two_d.size() == 5 and v.stgthum.size() >= 35, "select_ui.glb's textures load")
	if v.ok:
		check(v.chrface[SelectView2D.LABEL_FRAME].get_size() == Vector2(64, 64) and v.chrface[4].get_size() == Vector2(58, 50)
				and v.chrface[0x3e].get_size() == Vector2(58, 46), "the label sheet 64 x 64, the cursor 58 x 50, a face 58 x 46")
		check(v.two_d[1].get_size() == Vector2(512, 128) and v.two_d[2].get_size() == Vector2(128, 128),
				"the centred sprites' textures are twice their half sizes (1:1 texels)")
		check(v.two_d[SelectView2D.MAP_FRAME].get_size() == SelectView2D.MAP_HALF * 2.0, "the curtain's map: 560 x 240 texels")
		for c in SelectView2D.THUMBS.size():
			if SelectView2D.THUMBS[c] != SelectView2D.NO_FRAME:
				check(v.stgthum[SelectView2D.THUMBS[c]] != null, "stage cell %d has its thumbnail" % c)
	v.free()
