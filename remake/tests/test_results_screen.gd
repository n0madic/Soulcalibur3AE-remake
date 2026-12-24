extends SceneTree
## Tests of remake/engine/results_screen.gd (ResultsScreen: the results scene's parchment and RankStan / RankTrai's draws,
## docs/03 "The results").
##
##   godot --headless --path remake --script res://tests/test_results_screen.gd
##
## Without assets: the parchment index (FUN_001b1ac0 on the roster), the rows' lines' timer marks, the slide, the layout on a
## synthetic font (each text, its black copy 3 lower right, the grey after it; the values right-aligned on 548; the rule and
## its outline and shadow), the total's format.  With SC3_B03_IMAGE the format strings against the image.

var failures := 0


func _initialize() -> void:
	_parchment()
	_marks()
	_standard()
	_training()
	_legend()
	_diagram()
	_title()
	_panels()
	_image()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The Legend screens' panels: FUN_002d8498's band (a fan of 5 triangles 4 px in, a ring of 8 out to 32 px beyond the sides), the
## colours x 255 / 128 (0.6725 -> 1.34); FUN_002c6f88's bar and its two stubs; a plain text has no black copy; BattleTextView
## splits a triangle at alpha 1.
func _panels() -> void:
	var w := ResultsScreen._Writer.new(SysFont.new())
	w.band(Rect2(-4, 348, 648, 48), ResultsScreen.PANEL_COLOUR, Color(0, 0, 0, 0))
	var tris: Array = w.out.map(func(d: Dictionary) -> Dictionary: return d.tri)
	check(tris.size() == 4 + 8 and tris[0].points[0] == Vector2(320, 372) and tris[0].points[1] == Vector2(0, 352)
			and tris[0].points[2] == Vector2(640, 352) and tris[4].points[0] == Vector2(-36, 348) and tris[4].points[1] == Vector2(0, 352)
			and is_equal_approx(tris[0].colors[0].a, 0.6725 * 255.0 / 128.0) and tris[4].colors[0].a == 0.0,
			"the band: the fan from (320, 372) over (0, 352) .. (640, 392), the ring from (-36, 348) (%s)" % [tris.slice(0, 5)])
	w.out = []
	w.band(Rect2(0, 0, 100, 20), Color.BLACK, Color(0, 0, 0, 0), 1.0, 0.0)
	check(w.out[4].tri.points[0] == Vector2(0, 0), "the box: the ring's outer corners on the rectangle")
	w.out = []
	w.slant(Rect2(10, 100, 50, 16), Color.BLACK, 0.75, 0)
	var q: Array = w.out.map(func(d: Dictionary) -> PackedVector2Array: return d.tri.points)
	check(w.out.size() == 6 and q[0][0] == Vector2(14, 100) and q[0][1] == Vector2(6, 116) and q[0][2] == Vector2(64, 100)
			and q[2][0] == Vector2(63 + 4, 100) and q[2][2] == Vector2(71 + 4, 100) and q[4][0] == Vector2(74 + 4, 100) and q[4][2] == Vector2(78 + 4, 100)
			and is_equal_approx(w.out[2].tri.colors[0].a, 0.75 * 0.75 * 255.0 / 128.0),
			"the bar over 10 .. 60 leaning 4, its stubs 63 .. 71 and 74 .. 78 at 0.75 and 0.5 of k (%s)" % [q])
	w.out = []
	w.slant(Rect2(10, 100, 50, 16), Color.BLACK, 1.0, 3)
	q = w.out.map(func(d: Dictionary) -> PackedVector2Array: return d.tri.points)
	check(q[0][0] == Vector2(14, 100) and q[2][0] == Vector2(-1 + 4, 100), "flags 3: the stubs to the left, the same lean (%s)" % [q])
	var parts := BattleTextView.split_tri(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(0, 10)]),
			PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 2), Color(0, 0, 0, 0)]))
	check(parts.size() == 2 and parts[0][0].size() == 4 and parts[1][0].size() == 3 and parts[1][1][0].a == 1.0
			and parts[0][0].has(Vector2(5, 0)), "split at alpha 1: a quad below, a triangle above cut to 1 (%s)" % [parts])
	check(BattleTextView.split_tri(PackedVector2Array([Vector2.ZERO, Vector2.ONE, Vector2.UP]),
			PackedColorArray([Color.BLACK, Color.BLACK, Color.BLACK])).size() == 1, "no vertex above 1: as it is")


func _parchment() -> void:
	var cases := [[1, 0x15c], [2, 0x15d], [10, 0x15c + 8], [11, 0x15c + 9], [0x30, 0x15c + 26], [0, 0x15c + 10], [-1, 0x15c + 10]]
	var bad := cases.filter(func(c: Array) -> bool: return ResultsScreen.parchment(c[0]) != c[1])
	check(bad.is_empty(), "the parchment: 0x15c + the ids <= id in the roster less 1, 10 below 0 (%s)" % [bad])
	var all := {}
	for id in Rankings.ROSTER:
		all[ResultsScreen.parchment(id)] = true
	check(all.size() == 27 and all.has(0x15c) and all.has(0x176), "the 27 fighters take the 27 parchments a2 0348 .. 0374")


func _marks() -> void:
	var s := ResultsScreen.starts(false)
	var l := ResultsScreen.lands(false)
	check(s.size() == 11 and l.size() == 11 and s[0] < 50.0 and s[0] > 49.99 and l[10] == 0.0
			and l[0] == StageAnim.chop(400.0 * EeMem.f(0.04807692)), "RankStan: 11 marks from just under 50 (1040 x 0.04807692 in f32) down to 0 (%s %s)" % [s, l])
	var ts := ResultsScreen.starts(true)
	check(ts.size() == 6 and ts[0] < 50.0 and ts[0] > 49.99 and ResultsScreen.lands(true)[5] == 0.0,
		"RankTrai: 6 marks, the first just under 50 (840 x 0.059523806 in f32: %s)" % [ts])
	check(ResultsScreen.slide(0, 50, false) == 1040.0 and ResultsScreen.slide(0, 25, true) == 420.0
			and ResultsScreen.slide(1, 50, false) == 0.0, "the slide: timer / 50 x the span in state 0, else 0")
	check(ResultsScreen.total_text(21 * 6000 + 7 * 100 + 50) == "21'07'$P1/'$P0/50", "the total's format 0x4d75e8")


## A font of 10 x 12 cells, every code at (0, 0) .. (1, 1), advance 10.
static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	var font := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [font, font, font])
	return f


static func _texts(draws: Array) -> Array:
	return draws.filter(func(d: Dictionary) -> bool: return d.has("text"))


static func _at(d: Dictionary) -> Vector2:
	return d.text.quads[0][0].position


func _standard() -> void:
	var f := _font()
	var run := StandardRun.new()
	run.clock = PackedInt32Array([60, 0, 1, 2, 30, 0, 0])
	run.battle = 1
	run._lap()
	var d := ResultsScreen.standard(f, 0.0, run, 0)
	var t := _texts(d)
	var grey := SysFont.rgbaq(SysFont.word_colour(ResultsScreen.GREY), 0)
	var black := SysFont.rgbaq(SysFont.word_colour(ResultsScreen.BLACK), 0)
	check(_at(t[0]) == Vector2(192, 96) and t[0].text.modulate == grey and _at(t[1]) == Vector2(195, 99)
			and t[1].text.modulate == black and t[0].text.priority == 1, "CLEAR TIME at (192, 96) grey, its black copy at + 3")
	check(t[0].text.quads.size() == 9 and t[0].text.palette == 15 and t[2].text.palette == 0, "its nine letters on palette 15, then 0")
	check(_at(t[2]) == Vector2(208, 128) and _at(t[4]) == Vector2(280, 128) and t[4].text.quads.size() == 1
			and _at(t[6]) == Vector2(316, 128) and t[6].text.quads.size() == 8 and t[6].text.modulate == grey,
		"STAGE 1's word, number and record 01'02\"50 at 208 / 280 / 316 on y 128")
	check(_at(t[2 + 6 * 7]) == Vector2(208, 128 + 24 * 7), "STAGE 8 at y 296")
	var final: Dictionary = t[2 + 6 * 8]
	check(_at(final) == Vector2(96, 336) and final.text.quads[0][0].size == Vector2(5.5, 6.5) and _at(t[-6]) == Vector2(320, 336)
			and t[-6].text.quads.size() == 6 and t[-5].text.quads.size() == 1 and t[-4].text.quads.size() == 2,
		"FINAL STAGE at (96, 336) at half scale, the total at 320 in three runs: 00'00' / ' / 00 (its codes split them)")
	var tris := d.filter(func(x: Dictionary) -> bool: return x.has("tri"))
	check(tris.size() == 8 and tris[6].tri.points[0] == Vector2(88, 324) and tris[6].tri.points[2] == Vector2(536, 325)
			and tris[6].tri.colors[0] == ResultsScreen.LINE_COLOUR and tris[4].tri.points[0] == Vector2(87, 323)
			and tris[0].tri.points[0] == Vector2(90, 326) and tris[0].tri.colors[0] == ResultsScreen.LINE_SHADOW,
		"the rule 448 x 1 at (88, 324) last, its outline under it, the shadow's at + 3 first")
	var slid := _texts(ResultsScreen.standard(f, 1040.0, run, 0))
	check(_at(slid[0]).x == 192 + 640 and _at(slid[2]).x == 208 + 1040 - 360 and _at(slid[2 + 6 * 8]).x == 96 + 1040,
		"the slide: each row at its x + P - its offset")


func _training() -> void:
	var f := _font()
	var rows := [["Total Damage", "1234"], ["Damage Received", "5"], ["Max Combo Damage", "0"], ["Just Impact Success", "1(2)"],
		["Quickest K.O. Time", "--'--\"--"], ["Win/Lose/Draw", "3/0/0"]]
	var t := _texts(ResultsScreen.training(f, 0.0, rows))
	check(t.size() == 24 and _at(t[0]) == Vector2(64, 128) and _at(t[2]) == Vector2(548 - 40, 128) and _at(t[3]) == Vector2(551 - 40, 131),
		"row 1: the label at (64, 128), the value right-aligned on 548, both with their copies")
	check(_at(t[20]) == Vector2(64, 308) and _at(t[22]) == Vector2(548 - 50, 308), "row 6 at y 308")
	var slid := _texts(ResultsScreen.training(f, 420.0, rows))
	check(_at(slid[0]).x == 64 + 220 and _at(slid[20]).x == 64 + 420, "the slide: P - (200 - 40 k)")


## RankKarm's rows (FUN_002beb40): the run's name at (64, 96) at half scale on palette 14 with its black copy at + 3, Lv. at
## (64, 128) and the level at 104, the rule (56, 152, 120, 1), STR .. LUC on y 162 .. 222 with their values right-aligned on 176,
## SOUL POINTS at (64, 264) with the count right-aligned on 382; the slide P less each row's offset, never below 0.
func _legend() -> void:
	var f := _font()
	var d := ResultsScreen.legend(f, 0.0, "AB", 21, PackedByteArray([12, 34, 56, 100]), 5000)
	var t := _texts(d)
	check(t.size() == 26, "the name and its copy, then six texts with their copies (%d)" % t.size())
	if t.size() != 26:
		return
	check(_at(t[0]) == Vector2(64, 96) and _at(t[1]) == Vector2(67, 99) and t[0].text.palette == 14
			and (t[0].text.quads[0][0].size as Vector2).is_equal_approx(Vector2(5.5, 6.5)), "the name at (64, 96) on palette 14 at half scale, its copy at + 3")
	check(_at(t[2]) == Vector2(64, 128) and _at(t[4]) == Vector2(104, 128) and t[4].text.quads.size() == 2, "Lv. and 21 on y 128")
	check(_at(t[6]) == Vector2(64, 162) and _at(t[8]) == Vector2(176 - 20, 162) and _at(t[18]) == Vector2(64, 222)
			and _at(t[20]) == Vector2(176 - 30, 222), "STR .. LUC, their values right-aligned on 176")
	check(_at(t[22]) == Vector2(64, 264) and _at(t[24]) == Vector2(382 - 40, 264), "SOUL POINTS, the count right-aligned on 382")
	var tris := d.filter(func(x: Dictionary) -> bool: return x.has("tri"))
	check(tris.size() == 8 and tris[6].tri.points[0] == Vector2(56, 152) and tris[6].tri.points[2] == Vector2(176, 153),
			"the rule 120 x 1 at (56, 152)")
	var slid := _texts(ResultsScreen.legend(f, 300.0, "AB", 21, PackedByteArray([12, 34, 56, 100]), 5000))
	check(_at(slid[0]).x == 64 + 20 and _at(slid[2]).x == 64 + 60 and _at(slid[6]).x == 64 + 100 and _at(slid[18]).x == 64 + 220
			and _at(slid[22]).x == 64 + 300, "the slide: P - 280 / 240 / 200 .. 80 / 0")
	check(_texts(ResultsScreen.legend(f, 100.0, "AB", 1, PackedByteArray([1, 1, 1, 1]), 0))[0].text.quads[0][0].position.x == 64,
			"an offset past the slide: the row stands")


## The Diagram (FUN_002c2da0 / FUN_002c2f18) at (496, 212): the centre 8 up and left, STR up, DEX left, VIT down, LUC right; a
## corner v x 76 / 100 + 8 out, 84 from 100 on; the crowns 88 out and 8 lower on the stats from 100; the labels 88 out, 8 higher;
## the values from 100 on 16 under the crowns' spots.
func _diagram() -> void:
	var at := ResultsScreen.LEGEND_DIAGRAM
	var v := PackedByteArray([0, 50, 100, 255])
	var p := ResultsScreen.diagram_points(at, v)
	var want := [Vector2(488, 204), Vector2(488, 196), Vector2(442, 204), Vector2(488, 288), Vector2(572, 204)]
	var near := func(a: Vector2, b: Vector2) -> bool: return a.distance_to(b) < 1e-3
	var bad := range(5).filter(func(i: int) -> bool: return not near.call(p[i], want[i]))
	check(p.size() == 5 and bad.is_empty(), "the centre and the corners 8 / 46 / 84 / 84 out (%s)" % [p])
	check(not ResultsScreen.crowned(v, 0) and not ResultsScreen.crowned(v, 1) and ResultsScreen.crowned(v, 2)
			and ResultsScreen.crowned(v, 3) and near.call(ResultsScreen.crown_at(at, 2), Vector2(488, 300))
			and near.call(ResultsScreen.crown_at(at, 3), Vector2(576, 212)), "the crowns of VIT and LUC at their spots + 8")
	var t := _texts(ResultsScreen.diagram_texts(_font(), at, v))
	check(t.size() == 6, "four labels and two values (%d)" % t.size())
	if t.size() == 6:
		var first := func(k: int) -> Vector2: return t[k].text.quads[0][0].position
		check(first.call(0) == Vector2(488 - 15, 108 - 6) and first.call(1) == Vector2(400 - 15, 196 - 6)
				and first.call(3) == Vector2(576 - 15, 196 - 6), "the labels centred 88 out, 8 higher (STR, DEX, LUC)")
		check(first.call(4) == Vector2(488 - 15, 308 - 6) and first.call(5) == Vector2(576 - 15, 220 - 6),
				"the values 100 and 255 centred 16 under their spots")
	var pieces := ResultsView.diagram_triangles(at, v)
	check(pieces.size() == 8 and pieces[0][1][0].a == 0.0 and pieces[0][1][1].a == 1.0 and pieces[1][1][1] == ResultsScreen.DIAGRAM_COLOURS[0]
			and near.call(pieces[0][0][1], Vector2(488, 200)), "the fan: alpha 0 at the centre, opaque halfway out [L], the corners' colours")


## Each kind's title window (FUN_002bcb90): the block (82, 30, 478, 48), style 6 grown by its height, the large font at 0.75,
## proportional, centred both ways; its text the kind's (the bank's 0x6000001 .. 3, else the English fallback); it stands after its
## opening frames.
func _title() -> void:
	var texts := []
	for kind in [ResultsScreen.KIND_STANDARD, ResultsScreen.KIND_TRAINING, ResultsScreen.KIND_LEGEND]:
		var w := ResultsScreen.title_window(kind)
		check(w.rect == Rect2(82, 30, 478, 48) and w.style == GameWindow.STYLE_TITLE and w.anim == GameWindow.ANIM_HEIGHT
				and w.font == SysFont.LARGE and w.prop and w.centre_x and w.centre_y and w.text_scale == Vector2(0.75, 0.75),
			"kind %d: the title block, style 6, the large font at 0.75" % kind)
		texts.append(w.text)
		check(w.state() == GameWindow.OPENING, "kind %d opens" % kind)
		for _i in int(GameWindow.OPEN_FRAMES) + 2:
			w.step()
		check(w.state() == GameWindow.STANDING, "kind %d stands after its opening" % kind)
	var want := ResultsScreen.TITLES.map(func(t: Array) -> String: return TextBank.shared().text(t[0], t[1]))
	check(texts == want, "the bank's texts 0x6000001 .. 3, else the English copies (%s)" % [texts])
	if TextBank.shared().ok:
		check(texts == ResultsScreen.TITLES.map(func(t: Array) -> String: return t[1]), "the English copies equal the bank (%s)" % [texts])
	check(texts[0] != texts[1] and texts[1] != texts[2], "three titles")


func _image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "" or not FileAccess.file_exists(path):
		print("image checks skipped (SC3_B03_IMAGE)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	var str_at := func(a: int) -> String:
		var o := a - 0x100000
		return img.slice(o, img.find(0, o)).get_string_from_ascii()
	var strings := [[0x4d7598, ResultsScreen.SETUP], [0x4d75b0, ResultsScreen.STAN_TITLE_CODE], [0x4d75c8, ResultsScreen.PITCH],
		[0x4d75d0, ResultsScreen.STAN_TIME], [0x4d75e0, ResultsScreen.STAN_FINAL_CODE], [0x4d75e8, ResultsScreen.STAN_TOTAL],
		[0x4d7588, "%d"], [0x4c0598, "#C"], [0x4c05a8, "#X#Y"], [0x4d76a0, ResultsScreen.LEGEND_NAME_CODE], [0x4d76b8, "#X#Y%s"],
		[0x4d76c0, "$c0#C"], [0x4d76c8, ResultsScreen.LEGEND_AFTER_NAME], [0x4d7890, ResultsScreen.DIAGRAM_SETUP],
		[0x4d78a8, ResultsScreen.DIAGRAM_VALUE]]
	var bad := strings.filter(func(c: Array) -> bool: return str_at.call(c[0]) != c[1])
	check(bad.is_empty(), "the format strings equal the image's (%s)" % [bad])
	check(is_equal_approx(img.decode_double(0x4d75a8 - 0x100000), ResultsScreen.SETUP_ARGS[1])
			and is_equal_approx(img.decode_double(0x4d7600 - 0x100000), ResultsScreen.SETUP_ARGS[1]), "the depth 0.081 of both draws")
	var bits := func(v: float) -> int: return PackedFloat32Array([v]).to_byte_array().decode_u32(0)
	var imm := func(a: int) -> int: return (img.decode_u16(a - 0x100000) << 16) | img.decode_u16(a + 4 - 0x100000)
	check(imm.call(0x2bd01c) == bits.call(ResultsScreen.STAN_STEP) and imm.call(0x2bd0bc) == bits.call(ResultsScreen.STAN_STEP)
			and imm.call(0x2bd9ec) == bits.call(ResultsScreen.TRAIN_STEP) and imm.call(0x2bda8c) == bits.call(ResultsScreen.TRAIN_STEP),
		"the marks' factors: the lui / ori pairs of FUN_002bd000 / 0a8 / 9d0 / a78 (0x3d44ec4e, 0x3d73cf3c)")
	var roster := []
	for i in 27:
		roster.append(img.decode_s8(0x4c26a0 - 0x100000 + i))
	check(roster == Rankings.ROSTER, "FUN_001b1a78's byte table 0x4c26a0 is Rankings.ROSTER (%s)" % [roster])
