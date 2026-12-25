extends SceneTree
## Tests of remake/engine/game_window.gd (GameWindow: the game's generic window class, style 3; docs/05 4.2).
##
##   godot --headless --path remake --script res://tests/test_game_window.gd
##
## The state machine of the frame, panel and text tasks (FUN_002d0698 and its handlers): a window left alone opens on its first
## step, grows from 104 x 12 over 6 frames and shows its text one frame after; a window closed at its creation shrinks away from
## full size in 6 frames and hides; close with kill ends it.  The draw rectangle of each anim kind (FUN_002d0a18), the panel's
## geometry (FUN_002d7868: the fan and the strip, the concave corners, the colours and the pulse whose blue stays), the text's
## lines (FUN_002d5068: 12 px from the top, centred down with the text + 24) and the block's clamps and default colours.  The
## styles 1 and 6 (the gold frame and the title banner): their default colours, fills (FUN_002d0cf8 / FUN_002d4bb8) and sprite
## layouts (WinFrame's four tasks, FUN_002d4818 with its 288 x 24 clamp, the left flourishes mirrored), the text scale's lines;
## with SC3_B03_IMAGE their UV cells against the tables 0x47fea0 / 0x480220.  The list windows (block types 2 .. 4): the items
## bottom-aligned (FUN_00388470), the bar's rectangle, the cursor on the pad's new UP / DOWN skipping the codes 2 / 4 and wrapping
## with the cursor sound, the bar timer, the codes' colours and bars (FUN_002d54a0), FUN_002d0328's heights, the auto size
## (FUN_002c74b0 cases 2 .. 4, its widths through the text codes) and the cursor bar's fan and ring (FUN_002d8848).

var failures := 0


func _initialize() -> void:
	_states()
	_rects()
	_geometry()
	_text()
	_styles()
	_lists()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _states() -> void:
	var w := GameWindow.new(Rect2(28, 136, 256, 36))
	w.set_text("A", SysFont.MEDIUM, true, true, true)
	w.step()
	check(w.state() == 1 and w.panel.state == 1 and w.panel.f == 0.0 and w.panel_shown() and not w.text_shown(),
			"left alone: the first step opens (state 1, the fraction 0)")
	for i in 5:
		w.step()
	check(w.state() == 1 and is_equal_approx(w.panel.f, 5.0 / 6.0), "five frames later: 5 / 6 open")
	w.step()
	check(w.state() == 2 and w.panel.f == 1.0 and w.drawn_width() == 256.0 and not w.text_shown(),
			"the sixth: full size, the text not yet (%d)" % w.state())
	w.step()
	check(w.state() == 3 and w.text_shown(), "the next frame the frame stands and opens the text")
	var p0: float = w.pulse_t
	w.step()
	check(w.pulse_t == p0 - 1.0, "the panel's pulse runs down in state 3")
	w.pulse_t = 0.5
	w.step()
	check(w.pulse_t == GameWindow.PULSE_FRAMES, "and starts again at 600 below 0")

	var c := GameWindow.new(Rect2(28, 136, 256, 36))
	c.close()
	var fr := []
	for i in 8:
		c.step()
		fr.append(c.panel.f if c.panel_shown() else -1.0)
	check(fr[0] == 1.0 and is_equal_approx(fr[1], 5.0 / 6.0) and is_equal_approx(fr[5], 1.0 / 6.0) and fr[6] == -1.0
			and c.state() == GameWindow.HIDDEN and not c.dead, "closed at once: full size, shrinking for 6 frames, then hidden (%s)" % [fr])
	c.open()
	c.step()
	check(c.state() == 1 and c.panel_shown(), "a hidden window opens again")

	var k := GameWindow.new(Rect2(0, 0, 200, 50))
	for i in 8:
		k.step()
	k.close_kill()
	for i in 6:
		k.step()
	check(not k.dead and k.panel_shown(), "close with kill: shrinking")
	k.step()
	check(k.dead and not k.panel_shown() and not k.text_shown(), "then dead")


func _rects() -> void:
	var r := Rect2(100, 50, 200, 40)
	check(GameWindow.draw_rect_of(r, GameWindow.ANIM_GROW, 0.0) == Rect2(148, 64, 104, 12), "the grow starts at 104 x 12, centred")
	check(GameWindow.draw_rect_of(r, GameWindow.ANIM_GROW, 0.5) == Rect2(124, 57, 152, 26), "half open")
	check(GameWindow.draw_rect_of(r, GameWindow.ANIM_HEIGHT, 0.0) == Rect2(100, 50, 200, 12), "kind 2: the height from the top")
	check(GameWindow.draw_rect_of(r, GameWindow.ANIM_WIDTH, 0.0) == Rect2(100, 50, 104, 40), "kind 3: the width from the left")
	check(GameWindow.draw_rect_of(r, GameWindow.ANIM_FULL, 0.0) == r and GameWindow.draw_alpha(GameWindow.ANIM_FADE, 0.25) == 0.25
			and GameWindow.draw_alpha(GameWindow.ANIM_GROW, 0.25) == 1.0, "kind 0 full, kind 4 fades")
	var small := GameWindow.new(Rect2(0, 0, 50, 5), [Color(1, 0, 0, -1), Color(0.2, 0.2, 0.2, 0.85)])
	check(small.rect.size == Vector2(104, 12), "the base clamps w >= 104, h >= 12")
	check(small.colour_a == GameWindow.STYLE3_COLOUR and small.colour_b == Color(0.2, 0.2, 0.2, 0.85),
			"a colour left at -1 takes style 3's (0, 0, 0, 0.67249995)")


func _geometry() -> void:
	var r := Rect2(100, 50, 200, 40)
	var a := Color(0.1, 0.1, 0.1, 0.8)
	var b := Color(0.2, 0.2, 0.2, 0.4)
	var g := GameWindow.panel_geometry(r, 0.5, a, b, GameWindow.PULSE_FRAMES)
	var fill: Array = g.fill
	var ring: Array = g.ring
	check(fill[0].size() == 18 and fill[2].size() == 16 * 3 and ring[0].size() == 34 and ring[2].size() == 32 * 3,
			"a fan of 18 vertices, a strip of 34")
	var p: PackedVector2Array = ring[0]
	check(p[0] == Vector2(90, 46) and p[1] == Vector2(94, 50) and p[6] == Vector2(96, 40) and p[7] == Vector2(100, 44),
			"the top left corner: the outlines 10 and 6 px out, its arc ends 6 px from the corner (%s)" % [p.slice(0, 8)])
	check(p[14] == Vector2(310, 46) and p[16] == Vector2(310, 94) and p[22] == Vector2(304, 100) and p[30] == Vector2(90, 94)
			and p[32] == p[0] and p[33] == p[1], "round clockwise, the first pair again at the end")
	var mid := p[2]
	check(is_equal_approx(mid.distance_to(Vector2(90, 40)), 6.0) and mid.x > 90.0 and mid.y > 40.0,
			"the corner is concave: its arc about the outline's own corner (%s)" % mid)
	var fc: PackedColorArray = fill[1]
	check(fill[0][0] == Vector2(200, 70) and fc[0].is_equal_approx(Color(0.15, 0.15, 0.15, 0.3)), "the fan's centre: the mean, x the alpha")
	check(fill[0][1] == p[1] and fc[1].is_equal_approx(Color(0.1, 0.1, 0.1, 0.4)) and fill[0][9] == p[17]
			and fc[9].is_equal_approx(Color(0.2, 0.2, 0.2, 0.2)) and fill[0][17] == p[1], "A along the top half, B the bottom, A closing")
	var rc: PackedColorArray = ring[1]
	var grey := 0xe0 / 255.0
	check(rc[0] == Color(0, 0, 0, 0.5) and rc[1].is_equal_approx(Color(grey * 0.875, grey * 0.875, grey, 0.5)),
			"the ring: black outside, the grey inside (sin 0: x 0.875, blue unscaled)")
	var g2 := GameWindow.panel_geometry(r, 1.0, a, b, 450.0)
	check(g2.ring[1][1].is_equal_approx(Color(grey * 0.75, grey * 0.75, grey, 1.0)), "at 450 of 600 the pulse is at its low, 0.75")
	check(fill[2].slice(0, 6) == PackedInt32Array([0, 1, 2, 0, 2, 3]) and ring[2].slice(0, 6) == PackedInt32Array([0, 1, 2, 1, 2, 3]),
			"fan and strip triangles (FUN_00125128 / FUN_00124d88)")


## A font of 10 x 12 cells, every code 10 wide (test_sys_font.gd's layout).
static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 11, 13])
		widths.append_array([0, 10])
	var f := SysFont.new()
	var font := {cell = [10, 12], rects = rects, widths = widths}
	f.set_data([], [font, font, font])
	return f


func _text() -> void:
	var sf := _font()
	var w := GameWindow.new(Rect2(28, 136, 256, 36)).set_text("AB", SysFont.MEDIUM, true, true, true)
	var l := w.text_lines(sf)
	check(l.size() == 1 and l[0][1] == Vector2(156, 148) and l[0][2] == 12.0, "one line: 12 + (36 - (12 + 24)) / 2 below the top (%s)" % [l])
	w.text = "A\nB"
	l = w.text_lines(sf)
	check(l.size() == 2 and l[0][1] == Vector2(156, 140) and l[1][1] == Vector2(156, 156), "two lines: 28 tall, the second 16 lower (%s)" % [l])
	w.centre_x = false
	w.centre_y = false
	l = w.text_lines(sf)
	check(l[0][1] == Vector2(36, 148), "not centred: 8 px in, 12 px down")
	var real := SysFont.shared()
	if real.ok:
		var m := GameWindow.new(Rect2(356, 80, 256, 36)).set_text("LEGEND MODE", SysFont.MEDIUM, true, true, true)
		check(m.text_lines(real)[0][1] == Vector2(484, 86), "the medium font's 24 px line: 6 px below the top + 12 (%s)" % [m.text_lines(real)])
	var kf := KanjiFont.shared()
	if kf.ok:                                  # a Japanese line (two-byte codes): the second text engine's size
		var ja := char(TextBank.CODE_BASE + 0x810f) + char(TextBank.CODE_BASE + 0x8117)
		var ks := kf.line_size(ja, Vector2.ONE, true)
		check(GameWindow.second_engine(ja) and GameWindow.second_engine("Caf\u00e9") and not GameWindow.second_engine("RANDOM"),
			"FUN_002d0508: a character above 0x7f turns the second engine on")
		check(GameWindow.line_size(ja, sf, SysFont.MEDIUM, true, true) == ks and ks.y == 20.0, "a wide line measures by KanjiFont (%s)" % ks)
		check(GameWindow.text_size(ja, sf, SysFont.MEDIUM, true) == Vector2(maxf(ks.x + 16.0, GameWindow.MIN_SIZE.x), 20.0 + 24.0),
			"its window: the line + 16 (at least 104) by 20 + 24")
		var both := GameWindow.text_size("AB\n" + ja, sf, SysFont.MEDIUM, true)
		check(both.y == 20.0 + 4.0 + 20.0 + 24.0, "the whole text goes to the second engine: its ASCII line is 20 tall too (%s)" % both)


func _styles() -> void:
	var r := Rect2(100, 50, 200, 40)
	var u := [GameWindow.UNSET, GameWindow.UNSET]
	var fr := GameWindow.new(r, u, GameWindow.ANIM_GROW, GameWindow.STYLE_FRAMED)
	var ti := GameWindow.new(r, u, GameWindow.ANIM_GROW, GameWindow.STYLE_TITLE)
	check(fr.style == GameWindow.STYLE_FRAMED and fr.colour_a == Color(0, 0, 0, 0.67249995) and fr.colour_b == Color(0, 0, 0.5, 0.67249995)
			and ti.colour_a == Color(0, 0, 0, 0.67249995) and ti.colour_b == Color(0, 0, 0, 0)
			and GameWindow.new(r).colour_b == GameWindow.STYLE3_COLOUR, "each style's colours for a block colour of -1")
	var a := Color(0.1, 0.2, 0.3, 0.8)
	var b := Color(0.4, 0.5, 0.6, 0.4)
	var f := GameWindow.framed_fill(r, 0.5, a, b)
	check(f[0] == PackedVector2Array([Vector2(89, 50), Vector2(89, 90), Vector2(311, 50), Vector2(311, 90)])
			and f[1][0].is_equal_approx(Color(0.1, 0.2, 0.3, 0.4)) and f[1][3].is_equal_approx(Color(0.4, 0.5, 0.6, 0.2)),
			"style 1's fill: 11 px out at either side, A at the top, B at the bottom, x the alpha (%s)" % [f])
	var t := GameWindow.title_fill(Rect2(90, 28, 460, 47.5), 1.0, a, b)
	check(t[0] == PackedVector2Array([Vector2(37, 30), Vector2(72, 73.5), Vector2(320, 30), Vector2(320, 73.5), Vector2(603, 30),
			Vector2(568, 73.5)]) and t[1][0] == b and t[1][2] == a and t[1][3] == a and t[1][5] == b,
			"style 6's fill: the trapezoid 53 / 18 px out, 2 px in, B at the ends and A down the middle (%s)" % [t])
	var fp := GameWindow.framed_pieces(Rect2(240, 148, 320, 160))
	var cells := fp.map(func(p: Dictionary) -> int: return p.cell)
	check(fp.size() == 12 and cells == [6, 7, 7, 6, 6, 6, 3, 4, 5, 0, 1, 2], "style 1: twelve sprites, the corners last (%s)" % [cells])
	check(fp[1].centre == Vector2(229, 228) and fp[1].half == Vector2(5, 80) and fp[2].turn == 0.5
			and fp[3].centre == Vector2(312, 148) and fp[3].half == Vector2(60, 5) and fp[5].half == Vector2(69, 5)
			and fp[10].centre == Vector2(400, 146) and fp[10].half == Vector2(34, 6) and fp[11].centre == Vector2(560, 148),
			"style 1's layout: the side bars 11 px out, the top bars (w - 104) / 4 + 6 half wide, the ornament 2 px up")
	var tp := GameWindow.title_pieces(Rect2(90, 28, 460, 47.5))
	check(tp.size() == 9 and tp[0].centre == Vector2(320, 32) and tp[0].half == Vector2(151, 5) and tp[1].centre == Vector2(237, 77.5)
			and tp[2].centre == Vector2(403, 77.5) and tp[3].centre == Vector2(122, 29) and tp[3].mirror and tp[5].centre == Vector2(134, 73.5)
			and tp[6].centre == Vector2(518, 29) and not tp[6].mirror and tp[8].centre == Vector2(506, 73.5),
			"style 6's layout: the bars, the left flourishes mirrored, the right ones (%s)" % [tp.map(func(p): return p.centre)])
	var small := GameWindow.title_pieces(Rect2(0, 0, 104, 12))
	check(small[0].centre == Vector2(144, 4) and small[0].half == Vector2(65, 5) and small[7].centre == Vector2(166, 24),
			"FUN_002d4818 clamps the layout to 288 x 24")
	var im := Image.create(3, 1, false, Image.FORMAT_RGBA8)
	for i in 3:
		im.set_pixel(i, 0, [Color(1, 1, 1, 0), Color(0.5, 0.2, 0.1, 1.0 / 255.0), Color(1, 1, 1, 1)][i])
	var sil := GameWindow.silhouette_of(im)
	check(sil.get_pixel(0, 0).a == 0.0 and sil.get_pixel(1, 0) == Color.BLACK and sil.get_pixel(2, 0) == Color.BLACK,
			"a window over black: every texel not wholly transparent hides what lies under it")
	var sf := _font()
	var w := GameWindow.new(Rect2(90, 28, 460, 47.5), u, GameWindow.ANIM_GROW, GameWindow.STYLE_TITLE)
	w.set_text("MODE SELECT", SysFont.LARGE, true, true, true)
	w.text_scale = Vector2(0.7, 0.7)
	var l := w.text_lines(sf)
	check(is_equal_approx(l[0][2], 8.4) and is_equal_approx(l[0][1].y, 28 + 12 + (47.5 - (8.4 + 24)) * 0.5),
			"the text scale scales the lines' heights (FUN_002d0218) (%s)" % [l])
	var img_path := OS.get_environment("SC3_B03_IMAGE")
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := FileAccess.get_file_as_bytes(img_path)
		var bad := []
		for st in [[GameWindow.STYLE_FRAMED, 0x47fea0], [GameWindow.STYLE_TITLE, 0x480220]]:
			var table: Array = GameWindow.PIECE_CELLS[st[0]]
			for i in table.size():
				for k in 4:                    # four corners of (s, t, 1, 0), s / t of the 256 x 32 page
					var o: int = st[1] - 0x100000 + i * 64 + k * 16
					if Vector2(img.decode_float(o) * 256.0, img.decode_float(o + 4) * 32.0) != table[i][k]:
						bad.append([st[0], i, k])
		check(bad.is_empty(), "PIECE_CELLS = the B03 tables 0x47fea0 / 0x480220 (%s)" % [bad])


func _lists() -> void:
	var sf := _font()
	var w := GameWindow.new(Rect2(48, 220, 224, 148)).set_text("", SysFont.MEDIUM, true, false, false).set_list(["STR", "DEX", "VIT", "LUC"])
	w.top = 0.0
	var ys := []
	for i in 4:
		ys.append(w.item_y(i, sf))
	check(ys == [272.0, 300.0, 328.0, 356.0], "the items bottom-aligned: 220 + 148 + 16 less 16 + 12 a row (%s)" % [ys])
	check(w.bar_rect(1, sf) == Rect2(48, 296, 224, 18), "the bar: the item's top - 4, the window's width, the tallest + 6 (%s)" % w.bar_rect(1, sf))
	var real := SysFont.shared()
	if real.ok:
		ys = []
		for i in 4:
			ys.append(w.item_y(i, real))
		check(ys == [224.0, 264.0, 304.0, 344.0], "the medium font: RankKaBa's rows 224 + 40 i (%s)" % [ys])
	# the panel's sounds (+0xa8 & 1; regression: the port played none): the opening's twice in its first frame, the close's once
	for on in [false, true]:
		for kind in [GameWindow.ANIM_HEIGHT, GameWindow.ANIM_FULL]:
			var s := GameWindow.new(Rect2(0, 0, 200, 60), [GameWindow.UNSET, GameWindow.UNSET], kind)
			s.panel_sound = on
			var heard: bool = on and kind != GameWindow.ANIM_FULL
			s.step()
			check(Array(s.take_sounds()) == ([GameWindow.SOUND_OPEN, GameWindow.SOUND_OPEN] if heard else []), "the opening's sounds (flag %s, anim %d)" % [on, kind])
			for i in 9:
				s.step()
			check(s.take_sounds().is_empty(), "none while it stands")
			s.close_kill()
			s.step()
			check(Array(s.take_sounds()) == ([GameWindow.SOUND_CLOSE] if heard else []), "the close's (flag %s, anim %d)" % [on, kind])
	# the cursor
	w.cursor_sound = true
	for i in 9:
		w.step()
	check(w.content_shown() and w.cursor == 0, "the list stands")
	var t0 := w.bar_t
	check(w.step(GameFlow.PAD_DOWN) == -1 and w.cursor == 0 and w.bar_t == t0 - 1.0, "without a pad nothing moves; the bar timer runs")
	w.active = true
	w.codes[1] = GameWindow.CODE_BAR
	check(w.step(GameFlow.PAD_DOWN) == GameWindow.SOUND_CURSOR and w.cursor == 2, "DOWN skips a code 2 item, with the sound")
	check(w.step(GameFlow.PAD_UP) == GameWindow.SOUND_CURSOR and w.cursor == 0, "UP skips it too")
	w.step(GameFlow.PAD_UP)
	check(w.cursor == 3, "UP from the first wraps to the last")
	w.step(GameFlow.PAD_DOWN | GameFlow.PAD_UP)
	check(w.cursor == 2, "UP before DOWN")
	w.cursor_sound = false
	check(w.step(GameFlow.PAD_DOWN) == -1 and w.cursor == 3, "no sound without the flag")
	w.cursor_sound = true
	check(w.set_code(3, GameWindow.CODE_DARK_OFF) == GameWindow.SOUND_CURSOR and w.cursor == 0, "a code 4 on the cursor moves it down")
	check(w.set_code(2, GameWindow.CODE_DARK) == -1 and w.cursor == 0, "a code elsewhere leaves it")
	w.set_cursor(9)
	check(w.cursor == 0, "a cursor past the items: 0")
	w.bar_t = 0.0
	w.step()
	check(w.bar_t == GameWindow.BAR_FRAMES, "the bar timer below 0: 120 again")
	# the colours
	var grey := SysFont.TEXT_GREY
	var looks := []
	w.set_list(["A", "B"], GameWindow.CODE_BLINK)
	looks.append([w.item_look(0, 2), w.item_look(0, 1), w.item_look(1, 2)])
	check(looks[0][0] == {colour = SysFont.HIGHLIGHTS[2], bar = true} and looks[0][1] == {colour = grey, bar = false}
			and looks[0][2] == {colour = grey, bar = false}, "code 1: the highlight and the bar while the count has 2 (%s)" % [looks])
	w.codes = PackedInt32Array([GameWindow.CODE_ACTIVE, GameWindow.CODE_DARK_ACTIVE])
	w.active = false
	check(w.item_look(0, 0) == {colour = grey, bar = false}, "code 7 off when not active")
	w.active = true
	check(w.item_look(0, 1) == {colour = Color(1, 1, 0), bar = true} and w.item_look(1, 0) == {colour = SysFont.TEXT_DARK, bar = false},
			"code 7 on when active (yellow at count 1), code 8 off the cursor dark")
	w.codes = PackedInt32Array([GameWindow.CODE_LIGHT, GameWindow.CODE_GREY])
	check(w.item_look(0, 0) == {colour = Color(1, 1, 1), bar = false} and w.item_look(1, 0) == {colour = grey, bar = false},
			"code 5: the highlight without a bar; code 6 grey")
	# the sizes
	check(GameWindow.text_height("", sf, SysFont.MEDIUM, true) == -4.0 and GameWindow.text_height("A\n", sf, SysFont.MEDIUM, true) == 12.0
			and GameWindow.text_height("A\nB", sf, SysFont.MEDIUM, true) == 28.0, "FUN_002d0328: -4 empty, a trailing line feed's gap off")
	var sz := GameWindow.list_size("AB", ["A", "B", "C"], sf, SysFont.MEDIUM, true)
	check(sz == Vector2(104, 28 + 32 + 18 + 36), "type 3: 104 wide, 28 + 2 gaps + the header + 6 + the items (%s)" % sz)
	sz = GameWindow.list_size("", ["A", "B", "C"], sf, SysFont.MEDIUM, true)
	check(sz.y == 28 + 32 - 4 + 36, "no header: its -4 stays (%s)" % sz)
	sz = GameWindow.list_size("$I6/AAAAAAAAAAAA", ["$Q58/AAAAAAAAAA"], sf, SysFont.MEDIUM, true)
	check(sz.x == 22 + 100 + 16 and GameWindow.text_size("$I6/AAAAAAAAAAAA", sf, SysFont.MEDIUM, true).x == 136,
			"the widths through the codes: an icon 22, a colour nothing (%s)" % sz)
	# the cursor bar
	var g := GameWindow.cursor_bar(Rect2(100, 50, 200, 30), 0.0)
	var fan: PackedVector2Array = g.fan[0]
	var fc: PackedColorArray = g.fan[1]
	check(fan.size() == 10 and fan[0] == Vector2(200, 65) and fan[1] == Vector2(104, 54) and fan[2] == Vector2(200, 54)
			and fan[3] == Vector2(296, 54) and fan[4] == Vector2(296, 65) and fan[7] == Vector2(104, 76) and fan[8] == Vector2(104, 65)
			and fan[9] == fan[1], "the fan: the centre, the inner corners 4 px in and the middles round from the top left (%s)" % fan)
	var q := GameWindow.cursor_bar(Rect2(100, 50, 200, 30), 30.0)
	check(is_equal_approx(q.fan[0][0].x, 270.0) and is_equal_approx(q.fan[0][2].x, 270.0 * 0.765 + 200.0 * 0.235)
			and is_equal_approx(q.fan[0][6].x, q.fan[0][2].x) and q.fan[0][4].x == 296.0,
			"a quarter of the swing: the centre at 0.85 of the width, the top and bottom middles pulled to it")
	var dim := Color(0.5, 1, 0.5, 0.75) * 0.333
	dim.a *= 0.875
	check(fc[1].is_equal_approx(dim) and fc[2] == GameWindow.BAR_COLOUR and fc[0].is_equal_approx(Color(1 - 0.5 * 0.66, 1, 1 - 0.5 * 0.66, 0.75))
			and is_equal_approx(fc[4].s, dim.s * 0.33) and is_equal_approx(fc[4].a, dim.a) and fc[9] == fc[1],
			"the colours: D at the corners, the colour at the top / bottom middles, the centre and sides less saturated (%s)" % fc)
	var ring: PackedVector2Array = g.ring[0]
	check(ring.size() == 10 and ring[0] == fan[1] and ring[1] == Vector2(100, 50) and ring[5] == Vector2(300, 80) and ring[9] == ring[1]
			and g.ring[1][0].is_equal_approx(dim) and g.ring[1][1].a == 0.0, "the ring: inner corners D, the rectangle's at alpha 0")
