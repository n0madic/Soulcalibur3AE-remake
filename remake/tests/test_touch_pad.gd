extends SceneTree
## Tests of the touch controls' logic (engine/touch_pad.gd): the layouts of the phones' and tablets' screens (inside the safe
## area, no two controls' touch areas over each other, off the game's 4:3 frame where the sides leave room, START off the
## credit lines, the pause button off the life bars and in the screen's corner, a letterbox's bar too), the stick (its sectors,
## dead zone, one finger, the centre kept for a double tap), the diamond (its buttons, the pairs between neighbours, a finger
## sliding), the macros, the multi-touch, the modes (PLAYBACK masks the bits and keeps the fingers, PAUSE_ONLY lets them go), a
## menu's layout (no START), the controls' drawings against their touch areas and the pause button.
##
##   godot --headless --path remake --script res://tests/test_touch_pad.gd

var failures := 0

## [size, safe area (Rect2() the whole screen), dpi, the sides wide enough for the controls]
const SCREENS := [
	[Vector2(2520, 1080), Rect2(), 422, true],                       # Galaxy Z Fold7 outside, 21:9
	[Vector2(2340, 1080), Rect2(), 400, true],                       # a 19.5:9 phone
	[Vector2(2340, 1080), Rect2(110, 0, 2230, 1080), 400, false],    # .. its punch hole on the left
	[Vector2(1920, 1080), Rect2(), 400, false],                      # 16:9
	[Vector2(2184, 1968), Rect2(), 368, false],                      # Galaxy Z Fold7 inside, about 1.1:1
	[Vector2(2048, 1536), Rect2(0, 0, 2048, 1516), 326, false],      # iPad mini, 4:3, its home indicator
	[Vector2(2184, 1634), Rect2(), 368, false],                      # 4:3 without a safe area
]
const LIFE_BARS := Rect2(8, 0, 624, 72)          # the battle HUD's top on the 640 x 448 frame: the bars' wings, names, timer
const CREDIT_LINES := Vector2(326, 432)          # the credit overlay's lines on the 640 x 448 frame (CreditPrompts: y 334 .. 424)


func _initialize() -> void:
	_layouts()
	_stick()
	_face()
	_macros_and_start()
	_modes()
	_menu_start()
	_drawn()
	_letterbox()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _pad(size := Vector2(2520, 1080), macros := 1) -> TouchPad:
	var t := TouchPad.new()
	t.macros = macros
	t.layout(size, Rect2(), 1.0, TouchPad.unit_cap(422))
	return t


func _layouts() -> void:
	for sc in SCREENS:
		for macros in TouchPad.MACRO_SETS.size():
			for shoulders in [false, true]:
				var t := TouchPad.new()
				t.macros = macros
				t.shoulders = shoulders
				t.layout(sc[0], sc[1], 1.0, TouchPad.unit_cap(sc[2]))
				_layout_checks(t, sc, "%v macros %d%s" % [sc[0], macros, " L/R" if shoulders else ""])
		for size in [70, 130]:
			var t := TouchPad.new()
			t.macros = 2
			t.layout(sc[0], sc[1], size / 100.0, TouchPad.unit_cap(sc[2]))
			_layout_checks(t, [sc[0], sc[1], sc[2], sc[3] and size < 100], "%v size %d%%" % [sc[0], size])
		var lone := TouchPad.new()
		lone.set_mode(TouchPad.Mode.PAUSE_ONLY)
		lone.layout(sc[0], sc[1], 1.0, TouchPad.unit_cap(sc[2]))
		var places := []
		for macros in TouchPad.MACRO_SETS.size():
			var t := TouchPad.new()
			t.macros = macros
			t.layout(sc[0], sc[1], 1.0, TouchPad.unit_cap(sc[2]))
			places.append(t.of_kind(TouchPad.Kind.PAUSE)[0].centre)
		places.append(lone.controls[0].centre)
		check(places.all(func(p: Vector2) -> bool: return p.is_equal_approx(places[0])),
				"%v the pause button's place the same with any macros and alone (%s)" % [sc[0], places])
		check(not lone.reach(lone.controls[0]).intersects(lone.frame_rect(LIFE_BARS)) and sc[1].grow(0.01).encloses(
				lone.reach(lone.controls[0])) if sc[1].has_area() else true, "%v the lone pause button off the life bars" % sc[0])
	var t := TouchPad.new()
	t.layout(Vector2(2520, 1080), Rect2(), 1.3, TouchPad.unit_cap(422))
	var big := t.unit
	t.layout(Vector2(2520, 1080), Rect2(), 0.7, TouchPad.unit_cap(422))
	check(is_equal_approx(t.unit / big, 0.7 / 1.3), "the size setting scales the unit (%.1f %.1f)" % [t.unit, big])
	t.layout(Vector2(2184, 1968), Rect2(), 1.0, TouchPad.unit_cap(368))
	check(t.unit < 0.085 * 1968 and is_equal_approx(t.unit, TouchPad.UNIT_MM * 368 / 25.4),
			"a large screen: the unit at its physical cap (%.1f)" % t.unit)


func _layout_checks(t: TouchPad, sc: Array, what: String) -> void:
	var area := t.area
	var cs := t.controls
	check(cs.size() == 4 + 1 + 1 + TouchPad.MACRO_SETS[t.macros].size() + (2 if t.shoulders else 0), what + ": every control")
	for c in cs:
		var inside := t.corner if c.kind == TouchPad.Kind.PAUSE else area   # the pause button: the screen's corner
		check(inside.encloses(t.reach(c)), what + ": %s %d inside the safe area %s (%s)" % [TouchPad.Kind.keys()[c.kind], c.bits,
				inside, t.reach(c)])
	for i in cs.size():
		for j in range(i + 1, cs.size()):
			if cs[i].kind == TouchPad.Kind.BUTTON and cs[j].kind == TouchPad.Kind.BUTTON:
				continue                               # the diamond's neighbours share their pairs' touches
			check(not t.reach(cs[i]).intersects(t.reach(cs[j])), what + ": %s %d and %s %d apart" % [
					TouchPad.Kind.keys()[cs[i].kind], cs[i].bits, TouchPad.Kind.keys()[cs[j].kind], cs[j].bits])
	check(t.stick_zone.has_area() and area.encloses(t.stick_zone) and t.stick_zone.end.x <= area.get_center().x + 0.5,
			what + ": the stick's zone is the left half")
	for c in cs:
		check(not t.stick_zone.intersects(t.reach(c)) or c.kind == TouchPad.Kind.MACRO and c.centre.x > area.get_center().x,
				what + ": %s %d off the stick's zone" % [TouchPad.Kind.keys()[c.kind], c.bits])
	var lines := t.frame_rect(Rect2(0, CREDIT_LINES.x, BoutHud.SCREEN.x, CREDIT_LINES.y - CREDIT_LINES.x))
	for c in t.of_kind(TouchPad.Kind.START):
		check(not t.reach(c).intersects(lines), what + ": START off the credit lines")
	var bars := t.frame_rect(LIFE_BARS)
	for c in t.of_kind(TouchPad.Kind.PAUSE) + t.of_kind(TouchPad.Kind.MACRO):
		check(not t.reach(c).intersects(bars), what + ": %s %d off the life bars" % [TouchPad.Kind.keys()[c.kind], c.bits])
	if sc[3]:                                      # the sides wide enough: nothing of the controls on the game's frame
		for c in cs:
			check(not t.reach(c).intersects(t.frame), what + ": %s %d off the 4:3 frame" % [TouchPad.Kind.keys()[c.kind], c.bits])
		check(not t.frame.has_point(t.stick_rest()), what + ": the stick's rest off the 4:3 frame")


func _stick() -> void:
	var t := _pad()
	var u := t.unit
	var o := Vector2(400, 700)
	check(t.press(0, o, 0) == TouchPad.Hit.TAKEN and t.bits == 0, "a finger down in the stick's zone: no direction yet")
	var cases := [[Vector2(1, 0), Pad.RIGHT], [Vector2(1, 1), Pad.RIGHT | Pad.DOWN], [Vector2(0, 1), Pad.DOWN],
		[Vector2(-1, 1), Pad.DOWN | Pad.LEFT], [Vector2(-1, 0), Pad.LEFT], [Vector2(-1, -1), Pad.LEFT | Pad.UP],
		[Vector2(0, -1), Pad.UP], [Vector2(1, -1), Pad.UP | Pad.RIGHT], [Vector2(1, 0.35), Pad.RIGHT], [Vector2(1, 0.45), Pad.RIGHT | Pad.DOWN]]
	for c in cases:
		t.move(0, o + (c[0] as Vector2).normalized() * u)
		check(t.bits == c[1], "the stick toward %v: 0x%x (0x%x)" % [c[0], c[1], t.bits])
	t.move(0, o + Vector2(TouchPad.DEAD_ZONE * u * 0.9, 0))
	check(t.bits == 0, "inside the dead zone: nothing")
	t.move(0, o + Vector2(u, 0))
	check(t.press(1, Vector2(600, 500), 10) == TouchPad.Hit.TAKEN and t.bits == Pad.RIGHT and t.stick_origin == o,
			"a second finger in the stick's zone (a palm) is taken and does nothing")
	t.release(1, 20)
	t.release(0, 100)
	check(t.bits == 0 and t.stick_origin == Vector2.INF, "the stick let go")
	# the double tap 6 6: the second tap lands right of the kept centre and is RIGHT at once
	t.press(0, o + Vector2(0.6 * u, 0), 100 + TouchPad.STICK_KEEP_MS - 1)
	check(t.bits == Pad.RIGHT and t.stick_origin == o, "a tap soon after: the kept centre, RIGHT at once (0x%x)" % t.bits)
	t.release(0, 400)
	t.press(0, o + Vector2(0.6 * u, 0), 400 + TouchPad.STICK_KEEP_MS + 1)
	check(t.bits == 0 and t.stick_origin == o + Vector2(0.6 * u, 0), "a tap later: the stick centres anew")
	t.release(0, 800)
	t.press(0, o + Vector2(2.0 * u, 0), 801)
	check(t.stick_origin == o + Vector2(2.0 * u, 0), "a tap far from the kept centre centres anew")
	t.release(0, 900)
	var hits := []                                     # the double tap's bits poll by poll through the latch, all in one frame
	var l := TouchLatch.new()
	l.read(&"bout", 1990)
	var start := o + Vector2(0, -2.0 * u)
	t.press(2, start, 2000)                            # down, a flick right, up
	l.set_bits(t.bits, 2000)
	t.move(2, start + Vector2(u, 0))
	l.set_bits(t.bits, 2010)
	t.release(2, 2020)
	l.set_bits(t.bits, 2020)
	t.press(2, start + Vector2(0.7 * u, 0), 2030)      # a tap right of the kept centre
	l.set_bits(t.bits, 2030)
	t.release(2, 2040)
	l.set_bits(t.bits, 2040)
	for k in 5:
		hits.append(l.read(&"bout", 2050 + k * 16))
	check(hits == [Pad.RIGHT, 0, Pad.RIGHT, 0, 0], "a flick then a tap right: two RIGHT presses (%s)" % [hits])
	_four_way()


## A menu's stick (four_way): the nearer axis only, so a thumb pushed right a little high steps the value, not the cursor.
func _four_way() -> void:
	var t := _pad()
	t.four_way = true
	var u := t.unit
	var o := Vector2(400, 700)
	t.press(0, o, 0)
	var cases := [[Vector2(1, -0.6), Pad.RIGHT], [Vector2(0.6, -1), Pad.UP], [Vector2(-1, 0.9), Pad.LEFT],
		[Vector2(0.9, 1), Pad.DOWN], [Vector2(0, -1), Pad.UP]]
	for c in cases:
		t.move(0, o + (c[0] as Vector2).normalized() * u)
		check(t.bits == c[1], "four ways: the stick toward %v is 0x%x (0x%x)" % [c[0], c[1], t.bits])
	t.move(0, o + Vector2(TouchPad.DEAD_ZONE * u * 0.9, 0))
	check(t.bits == 0, "four ways: the dead zone the same")


func _face() -> void:
	var t := _pad()
	var u := t.unit
	var c := t.face_centre
	var s := TouchPad.BUTTON_SPREAD * u
	var cases := [[Vector2(-s, 0), Pad.A], [Vector2(0, -s), Pad.B], [Vector2(s, 0), Pad.K], [Vector2(0, s), Pad.G],
		[Vector2(-s, -s) * 0.5, Pad.A | Pad.B], [Vector2(s, -s) * 0.5, Pad.B | Pad.K], [Vector2(s, s) * 0.5, Pad.K | Pad.G],
		[Vector2(-s, s) * 0.5, Pad.G | Pad.A], [Vector2(-s - 0.3 * u, 0.2 * u), Pad.A], [Vector2(-s, -0.25 * u), Pad.A]]
	for k in cases.size():
		t.press(k, c + cases[k][0], 0)
		check(t.bits == cases[k][1], "the diamond at %v: 0x%x (0x%x)" % [cases[k][0], cases[k][1], t.bits])
		t.release(k, 0)
	check(t.press(0, c, 0) == TouchPad.Hit.NONE and t.bits == 0, "the diamond's middle: nothing")
	t.press(0, c + Vector2(-s, 0), 0)
	t.move(0, c + Vector2(0, -s))
	check(t.bits == Pad.B, "a finger slides from A to B")
	t.move(0, c + Vector2(0, -s - 3.0 * u))
	check(t.bits == Pad.B, "off the diamond: the last button stays")
	t.press(1, c + Vector2(s, 0), 0)
	t.press(2, Vector2(400, 700), 0)
	t.move(2, Vector2(400, 700) + Vector2(0, -u))
	check(t.bits == Pad.B | Pad.K | Pad.UP, "three fingers: B, K and the stick up (0x%x)" % t.bits)
	t.release(1, 0)
	check(t.bits == Pad.B | Pad.UP, "one lifted")
	t.reset()
	check(t.bits == 0 and t.stick_origin == Vector2.INF, "the reset lets every finger go")


func _macros_and_start() -> void:
	for m in TouchPad.MACRO_SETS.size():
		var t := _pad(Vector2(2520, 1080), m)
		var got := []
		for c in t.of_kind(TouchPad.Kind.MACRO):
			t.press(0, c.centre, 0)
			got.append(t.bits)
			t.release(0, 0)
		check(got == TouchPad.MACRO_SETS[m], "macro set %d: %s" % [m, got])
	check(TouchPad.macro_label(Pad.A | Pad.B | Pad.K) == "A+B+K", "a macro's text")
	var t := _pad()
	var st := t.of_kind(TouchPad.Kind.START)[0]
	t.press(0, st.rect.get_center(), 0)
	check(t.bits == Pad.START, "START")
	t.release(0, 0)
	check(t.of_kind(TouchPad.Kind.SHOULDER).is_empty(), "no L / R but on the select")
	t.set_shoulders(true)
	var sh := t.of_kind(TouchPad.Kind.SHOULDER)
	t.press(0, sh[0].rect.get_center(), 0)
	t.press(1, sh[1].rect.get_center(), 0)
	check(sh.size() == 2 and t.bits == Pad.PREV | Pad.WEAPON, "the select's L / R: PREV and WEAPON")
	t.reset()
	var p := t.of_kind(TouchPad.Kind.PAUSE)[0]
	check(t.press(0, p.centre, 0) == TouchPad.Hit.PAUSE and t.bits == 0, "the pause button: no bit, PAUSE")
	check(t.press(1, Vector2(2400, 40), 0) != TouchPad.Hit.TAKEN or t.bits == 0, "the top right corner holds no bit")


func _modes() -> void:
	var t := _pad()
	var g := t.face_centre + Vector2(0, TouchPad.BUTTON_SPREAD * t.unit)
	t.press(0, g, 0)
	t.set_mode(TouchPad.Mode.PLAYBACK)
	check(t.bits == 0, "PLAYBACK masks G")
	var kinds := t.shown().map(func(c: TouchPad.Control2) -> TouchPad.Kind: return c.kind)
	check(kinds.size() == 2 and TouchPad.Kind.START in kinds and TouchPad.Kind.PAUSE in kinds, "PLAYBACK shows START and the pause button")
	var st := t.of_kind(TouchPad.Kind.START)[0]
	t.press(1, st.rect.get_center(), 0)
	check(t.bits == Pad.START, "PLAYBACK: START works")
	t.release(1, 0)
	t.set_mode(TouchPad.Mode.FULL)
	check(t.bits == Pad.G, "back to FULL: G held through the cut scene is still held")
	t.set_mode(TouchPad.Mode.PAUSE_ONLY)
	check(t.bits == 0 and t.controls.size() == 1 and t.controls[0].kind == TouchPad.Kind.PAUSE and not t.stick_zone.has_area(),
			"PAUSE_ONLY: only the pause button, every finger let go")
	check(t.press(0, Vector2(400, 700), 0) == TouchPad.Hit.NONE, "PAUSE_ONLY: the stick's zone takes nothing")
	t.set_mode(TouchPad.Mode.FULL)
	check(t.bits == 0 and t.controls.size() > 1, "FULL again: the controls back, nothing held")


## A menu's layout (`start` off): no START (the menus' A, B and K choose; over the diamond it lay on the pause menu's items on a
## 4:3 screen); a finger on it when the menu opens lets go, and it is not held again when the menu closes.
func _menu_start() -> void:
	var t := _pad(Vector2(2184, 1638))
	var st := t.of_kind(TouchPad.Kind.START)[0]
	var at := st.rect.get_center()
	t.press(0, at, 0)
	check(t.bits == Pad.START, "START held")
	t.set_start(false)
	check(t.of_kind(TouchPad.Kind.START).is_empty() and t.bits == 0 and not t.holds(0), "a menu: no START, its finger let go")
	check(t.control_at(at) == null and not t.shown().any(func(c: TouchPad.Control2) -> bool: return c.kind == TouchPad.Kind.START),
			"a menu: nothing at START's place")
	var others := t.controls.map(func(c: TouchPad.Control2) -> Vector2: return c.centre)
	t.set_start(true)
	check(t.of_kind(TouchPad.Kind.START).size() == 1 and t.bits == 0, "the menu closed: START back, not held")
	check(t.controls.filter(func(c: TouchPad.Control2) -> bool: return c.kind != TouchPad.Kind.START)
			.map(func(c: TouchPad.Control2) -> Vector2: return c.centre) == others, "the other controls in their places")


## `drawn_at`: a control's circle or rectangle, not the slack of its touch area around it (a menu's item under the slack is the
## menu's, TouchView).
func _drawn() -> void:
	var t := _pad()
	for c in t.controls:
		var name := "%s %d" % [TouchPad.Kind.keys()[c.kind], c.bits]
		if c.round():
			check(t.drawn_at(c.centre) == c, name + ": drawn at its centre")
			var ring := c.centre + Vector2(0, c.radius * (1.0 + TouchPad.HIT_SLACK) * 0.5)
			check(t.control_at(ring) == c and t.drawn_at(ring) == null, name + ": its slack takes touches, not drawn there")
		else:
			check(t.drawn_at(c.rect.get_center()) == c, name + ": drawn in its rectangle")
			var edge := Vector2(c.rect.get_center().x, c.rect.end.y + TouchPad.RECT_SLACK * t.unit * 0.5)
			check(t.control_at(edge) == c and t.drawn_at(edge) == null, name + ": its slack takes touches, not drawn there")


## The pause button in the screen's top right corner (the window's, `corner`): under a letterbox (a window narrower than 4:3:
## its 4:3 viewport, the bars past its top and bottom) in the top bar, off the game's picture, the same with any macros and
## alone; START in the bottom bar's middle (the select's L / R too); a larger SIZE: drawn inside the bars still, on the
## picture's edges where the bars leave no room for EDGE; a bar too thin for the pause button: in the corner still, at the screen's top edge (never under the life
## bars: no binding to the game's frame), too thin for START: START over the diamond as without bars; the other controls in
## the viewport.
func _letterbox() -> void:
	var view := Vector2(2184, 1638)
	var bar := 165.0
	var screen := Rect2(0, -bar, 2184, 1968)            # Galaxy Z Fold7 inside: 2184 x 1968, its 4:3 viewport letterboxed
	var places := []
	for macros in TouchPad.MACRO_SETS.size():
		for mode in [TouchPad.Mode.FULL, TouchPad.Mode.PAUSE_ONLY]:
			var t := TouchPad.new()
			t.macros = macros
			t.set_mode(mode)
			t.layout(view, screen, 1.0, TouchPad.unit_cap(420), screen)
			var p := t.of_kind(TouchPad.Kind.PAUSE)[0]
			var what := "letterbox macros %d mode %d" % [macros, mode]
			check(t.corner == screen and t.area == Rect2(Vector2.ZERO, view), what + ": the corner the window's, the area the viewport's")
			check(t.reach(p).end.y <= 0.0 and screen.encloses(t.reach(p)), what + ": the pause button in the top bar (%s)" % t.reach(p))
			check(is_equal_approx(p.centre.x, screen.end.x - (TouchPad.EDGE + TouchPad.PAUSE_RADIUS) * t.unit),
					what + ": in the screen's right corner")
			for c in t.controls:
				if c.kind not in [TouchPad.Kind.PAUSE, TouchPad.Kind.START]:
					check(t.area.encloses(t.reach(c)), what + ": %s %d in the viewport" % [TouchPad.Kind.keys()[c.kind], c.bits])
			for st in t.of_kind(TouchPad.Kind.START):
				check(st.rect.position.y >= view.y and st.rect.end.y <= view.y + bar and is_equal_approx(st.rect.get_center().x,
						screen.get_center().x), what + ": START in the bottom bar's middle (%s)" % st.rect)
				check(t.press(1, st.rect.get_center(), 0) == TouchPad.Hit.TAKEN and t.bits & Pad.START, what + ": START pressed there")
				t.release(1, 0)
			check(t.press(0, p.centre, 0) == TouchPad.Hit.PAUSE, what + ": a touch in the bar on it: PAUSE")
			places.append(p.centre)
	check(places.all(func(p: Vector2) -> bool: return p.is_equal_approx(places[0])), "letterbox: the pause button's place the same (%s)" % [places])
	var t := TouchPad.new()
	t.set_shoulders(true)
	t.layout(view, screen, 1.3, TouchPad.unit_cap(420), screen)
	var p := t.of_kind(TouchPad.Kind.PAUSE)[0]
	check(is_equal_approx(p.centre.y + p.radius, 0.0) and p.centre.y - p.radius > -bar,
			"SIZE 130 %%: drawn inside the bar, on the picture's top (%.1f .. %.1f)" % [p.centre.y - p.radius, p.centre.y + p.radius])
	var st := t.of_kind(TouchPad.Kind.START)[0]
	check(st.rect.position.y >= view.y and st.rect.end.y <= view.y + bar,
			"SIZE 130 %%, L / R: START drawn inside the bottom bar (%s)" % st.rect)
	t.layout(view, screen, 1.3, TouchPad.unit_cap(500), screen)    # a larger unit: START on the picture's bottom
	st = t.of_kind(TouchPad.Kind.START)[0]
	check(is_equal_approx(st.rect.position.y, view.y) and st.rect.end.y <= view.y + bar,
			"a larger unit: START inside the bottom bar, on the picture's bottom (%s)" % st.rect)
	var low := Rect2(0, -bar, 2184, view.y + bar + 40)    # a bottom bar thinner than START
	t.layout(view, Rect2(), 1.0, TouchPad.unit_cap(420), low)
	st = t.of_kind(TouchPad.Kind.START)[0]
	check(st.rect.end.y < t.face_centre.y and t.area.encloses(t.reach(st)), "a thin bottom bar: START over the diamond (%s)" % st.rect)
	t.set_shoulders(false)
	var thin := Rect2(0, -20, 2184, 1678)
	t.layout(view, Rect2(), 1.0, TouchPad.unit_cap(420), thin)
	p = t.of_kind(TouchPad.Kind.PAUSE)[0]
	check(is_equal_approx(p.centre.y - p.radius, -20.0) and is_equal_approx(p.centre.x, thin.end.x - (TouchPad.EDGE + TouchPad.PAUSE_RADIUS) * t.unit),
			"a thin bar: the pause button in the corner at the screen's top edge (%v)" % p.centre)
	t.layout(view, Rect2(), 1.0, TouchPad.unit_cap(420))
	p = t.of_kind(TouchPad.Kind.PAUSE)[0]
	check(t.corner == t.area and not t.reach(p).intersects(t.frame_rect(LIFE_BARS)) and p.centre.y > 0.0,
			"no letterbox, the frame filling the screen: under the life bars")
