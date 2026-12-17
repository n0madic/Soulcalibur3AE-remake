extends SceneTree
## Tests of remake/engine/now_loading.gd (NowLoading: FUN_00191e70's NOW LOADING, docs/05 4.1 "NOW LOADING").
##
##   godot --headless --path remake --script res://tests/test_now_loading.gd
##
## Without assets: the pulse's frame counter and its restart after a gap of 21 frames, the pulse in turns (regression: the port
## took the angle in radians, a period of 314 frames where the game's is 50), the colour word, the two alphas, and on a synthetic
## font the runs of both modes: the shadow first, 2 px lower, in the colour code 12 and black, the text in code 0, scaled
## (0.7, 0.84375), centred on the point or right-aligned on it; the confirmed RANDOM box's point (SelectView2D.loading_at).

var failures := 0


func _initialize() -> void:
	_frames()
	_pulse()
	_runs()
	_box()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _frames() -> void:
	var n := NowLoading.new()
	check(n.frames(100) == 0, "the first draw starts the pulse")
	check(n.frames(101) == 1 and n.frames(121) == 21, "a gap below 21 frames keeps it (t = now - start)")
	check(n.frames(142) == 0, "a gap of 21 frames starts it over (sltiu 0x15)")
	check(n.frames(142) == 0 and n.frames(150) == 8, "a second draw in a frame reads the same t")
	check(n.frames(149) == 0, "a frame before the last draw starts it over")


func _pulse() -> void:
	check(is_equal_approx(NowLoading.pulse(0), 0.5), "p(0) = 0.5")
	check(NowLoading.pulse(12) > 0.99 and NowLoading.pulse(37) < 0.01, "p peaks a quarter period in and bottoms at three quarters")
	check(absf(NowLoading.pulse(25) - 0.5) < 1e-5 and absf(NowLoading.pulse(50) - 0.5) < 1e-5,
			"regression: the angle is 0.02 turns a frame (FUN_00100ae0), a period of 50 frames: p(25) %f" % NowLoading.pulse(25))
	check(NowLoading.colour_word(1.0) == 0xffffffdf, "the word at p 1: g 255 in alpha, blue, green, int(0.875 g) in red")
	check(NowLoading.colour_word(0.5) == 0x7f7f7f6f, "the word at p 0.5: g = int(127.5), red int(111.125)")
	check(NowLoading.colour_word(0.0) == 0, "the word at p 0")
	var a := NowLoading.alphas(0.25)
	check(is_equal_approx(a.x, 0.5) and is_equal_approx(a.y, pow(0.25, 1.25) * 0.5), "the alphas sqrt p and p^1.25 / 2")
	check(NowLoading.alphas(0.0) == Vector2.ZERO, "p 0: both alphas 0 (the code skips the logarithm)")
	var c := SysFont.word_colour(NowLoading.colour_word(1.0))
	check(c.g == 1.0 and c.b == 1.0 and is_equal_approx(c.r, 223.0 / 255.0), "the text is a little cyan (red the low byte)")


## A font of 10 x 12 cells (the medium one too), 'A' (offset 1, width 8) and 'B' (0, 11) at the proportional pitch.
static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	rects[0x41 * 4 + 2] = 12
	widths[0x41 * 2] = 1
	widths[0x41 * 2 + 1] = 8
	widths[0x42 * 2 + 1] = 11
	var f := {cell = [10, 12], rects = rects, widths = widths}
	var sf := SysFont.new()
	sf.set_data([], [f, f, f])
	return sf


func _runs() -> void:
	var sf := _font()
	var w := 19.0 * NowLoading.SCALE.x                 # 'A' 8 + 'B' 11 at the proportional pitch
	var h := 12.0 * NowLoading.SCALE.y
	var r := NowLoading.runs(sf, "AB", Vector2(160, 232), NowLoading.CENTRED, 0)
	check(r.size() == 2, "two runs: the shadow, then the text (%d)" % r.size())
	if r.size() != 2:
		return
	var shadow: Dictionary = r[0]
	var text: Dictionary = r[1]
	check(shadow.palette == 12 and text.palette == 0, "the shadow in colour code 12, the text in 0 (%d, %d)" % [shadow.palette, text.palette])
	var q0: Rect2 = text.quads[0][0]
	var s0: Rect2 = shadow.quads[0][0]
	check(is_equal_approx(q0.position.y, 232.0 - h * 0.5) and is_equal_approx(s0.position.y, q0.position.y + 2.0)
			and is_equal_approx(s0.position.x, q0.position.x), "centred on the point, the shadow 2 px lower (%s, %s)" % [q0, s0])
	check(is_equal_approx(q0.position.x, 160.0 - w * 0.5 - NowLoading.SCALE.x), "centred on x, 'A' shifted by its offset (%s)" % q0)
	check(is_equal_approx(q0.size.y, 13.0 * NowLoading.SCALE.y), "scaled by (0.7, 0.84375): the cell + 1 high (%s)" % q0)
	var m: Color = text.modulate                       # p 0.5: g 127, red 111, the alpha sqrt(0.5); the GS's x 128
	check(m.is_equal_approx(Color(55.0 / 128.0, 63.0 / 128.0, 63.0 / 128.0, 90.0 / 128.0)), "the text's RGBAQ at p 0.5 (%s)" % m)
	var sm: Color = shadow.modulate
	check(sm.r == 0.0 and sm.g == 0.0 and sm.b == 0.0 and is_equal_approx(sm.a, int(pow(0.5, 1.25) * 0.5 * 128.0) / 128.0),
			"the shadow black at p^1.25 / 2 (%s)" % sm)
	var rr := NowLoading.runs(sf, "AB", Vector2(608, 400), NowLoading.RIGHT, 0)
	var rq: Rect2 = (rr[1] as Dictionary).quads[0][0]
	check(is_equal_approx(rq.position.x, 608.0 - w - NowLoading.SCALE.x) and is_equal_approx(rq.position.y, 400.0),
			"right-aligned on (608, 400) from its top (%s)" % rq)
	check(NowLoading.runs(SysFont.new(), "AB", Vector2.ZERO, NowLoading.CENTRED, 0).is_empty(), "no runs without the font")


func _box() -> void:
	var done := {done = true, rect = Rect2(70, 52, 180, 160)}
	check(SelectView2D.loading_at(done, false) == Vector2(160, 232), "the confirmed box: 100 px below its centre")
	check(SelectView2D.loading_at(done, true).x < 0.0, "none once the roll is in (sc3_fighter_ready)")
	check(SelectView2D.loading_at({done = false, rect = Rect2(70, 72, 180, 160)}, false).x < 0.0, "none under the open box")
	check(SelectView2D.loading_at({}, false).x < 0.0, "none without a box")
