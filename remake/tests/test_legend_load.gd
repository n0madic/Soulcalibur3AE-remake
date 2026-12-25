extends SceneTree
## Tests of remake/engine/legend_load.gd (LegendLoad: the Legend bout's load screen, FUN_001a6b20 / class 0x4d74a8) and
## remake/engine/load_help.gd (LoadHelp: the battle load's help windows of the modes 0x1a / 0x1b, FUN_002f99c0 / FUN_002fc588).
##
##   godot --headless --path remake --script res://tests/test_legend_load.gd
##
## Without assets: the Legend help's text by the battle and the EXP still needed (FUN_00301c10 on the table), its window closed
## at once, opened at phase 6's frame 0 only with a text, closed past 300 frames of phase 6, by a challenger, outside mode 0x1b
## or in phase 7, the task's death once hidden; the training's window open at once with the time left, closed past 300 frames or
## in phase 1; the intro's life on the profile 2, its Lv texts and levels at their places with the black copies, the Diagrams'
## labels at the scale 0.75 and the diagram's scaled corners.

var failures := 0


func _initialize() -> void:
	_legend_texts()
	_legend_window()
	_training_window()
	_intro()
	_diagram_scale()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	var d := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [d, d, d])
	return f


static func _text(t: Array) -> String:
	return TextBank.shared().text(t[0], t[1])


## FUN_002fc588's text by the run's battle DAT_0041a0dc and FUN_00301c10.
func _legend_texts() -> void:
	check(LoadHelp.legend_text(1, 0) == _text(LoadHelp.LEGEND_FIRST), "battle 1: the mode's goal")
	check(LoadHelp.legend_text(5, 0) == _text(LoadHelp.LEGEND_VERSUS), "battle 5: VS LEGEND!!")
	check(LoadHelp.legend_text(8, 0) == _text(LoadHelp.LEGEND_WIN) and LoadHelp.legend_text(8, -5) == _text(LoadHelp.LEGEND_WIN),
			"battle 8 with nothing needed: win to become one")
	check(LoadHelp.legend_text(8, 1234) == _text(LoadHelp.LEGEND_EARN) % 1234 and LoadHelp.legend_text(8, 1234).contains("1234"),
			"battle 8 below 100000: the soul points named")
	check(LoadHelp.legend_text(8, 100000) == _text(LoadHelp.LEGEND_CLOSER), "battle 8 from 100000: one step closer")
	for b in [0, 2, 3, 4, 6, 7, 9]:
		check(LoadHelp.legend_text(b, 0) == "", "battle %d: no text" % b)
	var r := LegendRun.new(LegendTable.new(), GameRng.new())
	r.start(1, 0, 36)
	r.table.record_of(int(r.record.id)).exp = 9000
	r.record.exp = 2500
	check(LoadHelp.need_of(r) == 6500, "FUN_00301c10: the table's record of the run's fighter less the run's EXP (%d)" % LoadHelp.need_of(r))


## `h` stepped `n` frames in `phase` (its frame counting from `t`), mode 0x1b.
static func _steps(h: LoadHelp, n: int, phase: int, t := 0, mode := 0x1b, locked := false) -> void:
	for i in n:
		h.step(phase, t + i, mode, locked)


## FUN_002fc780: closed at once, open at phase 6's frame 0 with a text, closed past 300 frames of phase 6 or on the other tests.
func _legend_window() -> void:
	var h := LoadHelp.legend(1, 0)
	check(h.window.state() == GameWindow.CLOSING and h.text != "", "made and closed at once (vtable +0x34)")
	_steps(h, 10, 0)
	check(h.window.state() == GameWindow.HIDDEN and not h.dead and not h.closing, "it shrinks away; the task waits")
	h.step(6, -1, 0x1b, false)
	check(h.window.state() == GameWindow.HIDDEN, "phase 6's frame -1 opens nothing")
	h.step(6, 0, 0x1b, false)
	check(h.count == 0 and h.window.state() != GameWindow.HIDDEN, "phase 6's frame 0 opens it, the count from 0")
	_steps(h, 299, 6, 1)
	check(h.count == 299 and not h.closing, "it stands through phase 6's frames")
	_steps(h, 2, 6, 300)
	check(h.count == 301 and h.closing and h.window.state() > GameWindow.STANDING and h.window.state() < GameWindow.HIDDEN,
			"past 300 frames it closes")
	_steps(h, 6, 6, 302)
	check(not h.dead and h.window.state() == GameWindow.HIDDEN, "hidden after its closing")
	h.step(6, 308, 0x1b, false)
	check(h.dead and h.shown() == null, "the task dies once its window is hidden (vtable +0x4c)")
	var none := LoadHelp.legend(3, 0)
	_steps(none, 10, 0)
	none.step(6, 0, 0x1b, false)
	check(none.text == "" and none.window.state() == GameWindow.HIDDEN and none.count == 0, "without a text phase 6 opens nothing")
	none.step(7, 0, 0x1b, false)
	check(none.closing, "phase 7 closes it")
	for c in [["a challenger", 6, 0x1b, true], ["another mode", 6, 0x1a, false], ["phase 7", 7, 0x1b, false]]:
		var k := LoadHelp.legend(5, 0)
		_steps(k, 3, 0)
		k.step(6, 0, 0x1b, false)
		k.step(int(c[1]), 1, int(c[2]), bool(c[3]))
		check(k.closing, "closed by %s" % c[0])


## FUN_002f9ab8: open at once with the time left, closed past 300 frames, by phase 1.
func _training_window() -> void:
	var h := LoadHelp.training(240)
	check(h.text.contains("240") and h.text == _text(LoadHelp.TRAINING_TEXT) % 240, "the time left in its text")
	check(h.window.state() == GameWindow.OPENING, "not closed: it opens on its first step")
	_steps(h, 300, 0, 0, 0x1a)
	check(h.count == 300 and not h.closing and h.window.state() == GameWindow.STANDING, "it stands 300 frames")
	h.step(6, 0, 0x1a, false)
	check(h.closing, "past 300 frames it closes, whatever the phase")
	var p := LoadHelp.training(60)
	_steps(p, 5, 6, 0, 0x1a)
	p.step(1, 0, 0x1a, false)
	check(p.closing, "phase 1 closes it")
	var q := LoadHelp.training(60)
	q.step(6, 0, 0x1a, true)
	check(q.closing, "a challenger closes it")


## FUN_002bc998 / FUN_002bca18: alive on the profile 2, the Lv texts and the levels, then the Diagrams' labels.
func _intro() -> void:
	var f := _font()
	var l := LegendLoad.new([12, 7], [PackedByteArray([10, 20, 30, 40]), PackedByteArray([100, 5, 5, 5])])
	check(not l.diagrams_shown() and l.state == 1, "before its first update no Diagrams")
	l.step(BattleLoad.PROFILE_LOAD)
	check(l.diagrams_shown() and not l.dead, "the first update makes the Diagrams")
	var d := l.draws(f).filter(func(e: Dictionary) -> bool: return e.has("text") and not e.text.quads.is_empty())
	var at := d.map(func(e: Dictionary) -> Vector2: return e.text.quads[0][0].position)
	check(at.slice(0, 8) == [Vector2(50, 324), Vector2(53, 327), Vector2(370, 324), Vector2(373, 327), Vector2(96, 324),
			Vector2(99, 327), Vector2(416, 324), Vector2(419, 327)], "Lv. at (50, 324) / (370, 324), the levels at x 96 / 416, each with its copy at + 3 (%s)" % [at.slice(0, 8)])
	check(d[4].text.quads.size() == 2 and d[6].text.quads.size() == 1, "the levels' digits: 12 and 7")
	var labels := ResultsScreen.diagram_texts(f, LegendLoad.DIAGRAM_AT[0], l.stats[0], LegendLoad.DIAGRAM_SCALE) \
			+ ResultsScreen.diagram_texts(f, LegendLoad.DIAGRAM_AT[1], l.stats[1], LegendLoad.DIAGRAM_SCALE)
	var all := l.draws(f)
	check(all.slice(all.size() - labels.size()) == labels, "then both Diagrams' labels at the scale 0.75")
	l.step(BattleLoad.PROFILE_RUN)
	check(l.dead and not l.diagrams_shown() and l.draws(f).is_empty(), "the profile 1 ends it (the load's end)")
	var short := LegendLoad.new([3], [])
	var st := [PackedByteArray([1, 2, 3, 4]), PackedByteArray([5, 6, 7, 8])]
	var two := [LegendLoad.of_human(0, [18, 13], st), LegendLoad.of_human(1, [18, 13], st)]
	check(two[0].levels == [18, 13] and two[0].stats == st and two[1].levels == [13, 18] and two[1].stats == [st[1], st[0]],
			"the run's level and stats on the human's side (legend_player2.json)")
	check(short.levels == [3, 1] and short.stats[1] == PackedByteArray([0, 0, 0, 0]), "missing sides: level 1, stats 0")


## The Diagram at the scale 0.75 (FUN_002c2ab8): its centre 6 up-left of the place, a full stat's corner 63 out.
func _diagram_scale() -> void:
	var at: Vector2 = LegendLoad.DIAGRAM_AT[0]
	var p := ResultsScreen.diagram_points(at, PackedByteArray([100, 0, 0, 0]), LegendLoad.DIAGRAM_SCALE)
	check(p[0] == at - Vector2(6, 6) and p[1].is_equal_approx(p[0] + Vector2(0, -63)) and p[4].is_equal_approx(p[0] + Vector2(6, 0)),
			"the centre, STR's corner (100: 84 x 0.75 up) and LUC's (0: 8 x 0.75 right) at 0.75 (%s)" % [p])
	var tri := ResultsView.diagram_triangles(at, PackedByteArray([100, 100, 100, 100]), LegendLoad.DIAGRAM_SCALE)
	var far := 0.0
	for t in tri:
		for q in t[0]:
			far = maxf(far, (q - p[0]).length())
	check(is_equal_approx(far, 63.0), "the polygon reaches 84 x 0.75 (%f)" % far)
