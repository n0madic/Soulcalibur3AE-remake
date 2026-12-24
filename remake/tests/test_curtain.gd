extends SceneTree
## Tests of remake/engine/curtain.gd (Curtain: the class 0x4b2ff0 [B03], FUN_001f1b20 / FUN_001f1230 / FUN_001f1410 / FUN_001f1678,
## docs/05 3.3 "The curtain").
##
##   godot --headless --path remake --script res://tests/test_curtain.gd
##
## The closing (band 0's phase 0 moves it exactly 30 a frame: closed at the 29th step, the word -1), the wait (NOW LOADING past
## 180 frames, past 30 with the copy word), the word's hold and the opening (the word -2), a stop (no words written), the ends
## (the title scene, the word -999), the narrator's line 13, the bands' geometry and their drawing (CurtainView.quads) on a 4:3
## and a 16:9 viewport.

const THIN_SEEDS := [6, 74, 75]            # curtains with rows the engine's triangulation refused

var failures := 0


func _initialize() -> void:
	_close_open()
	_stop()
	_ends()
	_geometry()
	_view()
	_thin_rows()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _curtain() -> Curtain:
	var r := GameRng.new()
	r.seed_all(0x123)
	return Curtain.new(r)


## Steps in scene `scene` until `done` holds (at most `limit`); the steps taken.
func _until(c: Curtain, done: Callable, scene := 8, limit := 400) -> int:
	var n := 0
	while not done.call() and n < limit:
		c.step(scene)
		n += 1
	return n


func _close_open() -> void:
	var c := _curtain()
	c.start()
	check(c.alive and c.state() == Curtain.State.CLOSING and c.take_lines() == [Curtain.LINE], "it starts closing with line 13")
	check(c.waves[0] >= 0.001 and c.waves[0] < 0.021 and c.waves[1] >= 0.003 and c.waves[1] < 0.143 and c.waves[2] >= 0.1
			and c.waves[2] < 0.2, "the edge's phase steps in their ranges (%s)" % [c.waves])
	c.step(8)
	check(c.pos[0] == 30.0, "band 0 (phase 0): 30 a frame")
	var ok := true
	for i in range(1, Curtain.BANDS):
		ok = ok and c.pos[i] >= 30.0 and c.pos[i] <= 70.0
	check(ok, "the others between 30 and 70 a frame")
	var n := 1 + _until(c, func() -> bool: return c.state() != Curtain.State.CLOSING)
	check(n == Curtain.CLOSE_STEPS and c.state() == Curtain.State.CLOSED and c.word == Curtain.CLOSED_WORD, "closed at the 29th step, the word -1 (%d)" % n)
	check(c.pos == PackedFloat32Array(Array(range(Curtain.BANDS)).map(func(_i): return 0.0)), "the bands back at 0")
	for _i in 31:
		c.step(8)
	check(c.state() == Curtain.State.CLOSED and c.waited == 31.0 and not c.loading(), "it waits; no NOW LOADING at 31 frames")
	c.copy_armed = true
	check(c.loading(), "... but with the copy word armed (phase 0xa)")
	c.copy_armed = false
	for _i in 150:
		c.step(8)
	check(c.loading(), "past 180 frames NOW LOADING anyway")
	c.word = 2                                        # phase 0xa's word n > 0: the opening after n frames
	c.step(8)
	check(c.state() == Curtain.State.HOLD and c.sleep == 2 and not c.copy_armed, "the word: the hold of 2 frames")
	c.step(8)
	check(c.state() == Curtain.State.HOLD, "... held")
	c.step(8)
	check(c.state() == Curtain.State.OPENING and c.take_lines() == [Curtain.LINE] and c.waited == 0.0,
			"then the opening, line 13 again after a long wait")
	n = 1 + _until(c, func() -> bool: return not c.alive)
	check(n >= 28 and n <= 29 and c.word == Curtain.OPEN_WORD, "open after %d steps, the word -2" % n)
	check(c.bands().is_empty(), "nothing drawn once it ended")


func _stop() -> void:
	var c := _curtain()
	c.start()
	c.stop()
	_until(c, func() -> bool: return c.state() != Curtain.State.CLOSING)
	check(c.word == 0, "stopped: no -1 at the close")
	c.step(8)
	check(c.state() == Curtain.State.HOLD and c.sleep == 0, "stopped: the hold at once, no frames")
	c.step(8)
	check(c.state() == Curtain.State.OPENING and c.take_lines() == [Curtain.LINE], "then the opening (line 13 only at the start)")
	_until(c, func() -> bool: return not c.alive)
	check(c.word == 0, "stopped: no -2 at the end")
	var d := _curtain()
	d.start()
	d.step(8)
	d.word = 5                                        # the word changed while it closes
	_until(d, func() -> bool: return d.state() != Curtain.State.CLOSING)
	check(d.changed and d.word == 5, "a word changed while closing is kept")


func _ends() -> void:
	var c := _curtain()
	c.start()
	c.step(6)
	check(not c.alive and c.state() == Curtain.State.NONE, "the title scene ends it")
	var d := _curtain()
	d.start()
	_until(d, func() -> bool: return d.state() == Curtain.State.CLOSED)
	d.word = Curtain.CANCEL
	d.step(8)
	check(not d.alive, "the word -999 ends it")
	var e := _curtain()
	e.start()
	e.kill()
	check(not e.alive, "FUN_001f1c18 ends it")


func _geometry() -> void:
	var c := _curtain()
	c.start()
	c.step(8)
	var b := c.bands()
	check(b.size() == Curtain.BANDS, "20 bands")
	var tops := []
	for band in b:
		tops.append(int((band[0] as Rect2).position.y))
	check(tops.slice(0, 5) == [0, 22, 44, 67, 89] and int((b[19][0] as Rect2).end.y) == 448, "the bands' rows: 448 x i / 20 (%s)" % [tops.slice(0, 5)])
	var r0: Rect2 = b[0][0]
	check(r0 == Rect2(-200, 0, 30, 22), "closing: band 0 covers -200 .. -170 (%s)" % r0)
	var rows: Array = b[0][1]
	check(rows.size() == 21 and rows[0][0] == Vector2(-171, 0), "its edge: 21 rows from x -171 (%s)" % [rows[0]])
	var in_reach := true
	for band in b:
		var r: Rect2 = band[0]
		for row in band[1]:
			var reach: float = row[1] - r.end.x
			in_reach = in_reach and reach >= 0.0 and reach <= Curtain.EDGE
	check(in_reach, "the edge reaches 0 .. 200 to the right of the rectangle")
	check(str(c.bands()) == str(b), "the edge is the same every frame (the phases start over)")
	_until(c, func() -> bool: return c.state() == Curtain.State.CLOSED)
	var closed := c.bands()
	check(closed[0][0] == Rect2(0, 0, Curtain.FAR, 22) and closed[0][1][0][0] == Vector2(1, 0), "closed: 0 .. 840 covered, the edge from x 1 to the left")
	var left := true
	for row in closed[3][1]:
		left = left and row[1] <= 0.0 and row[1] >= -Curtain.EDGE
	check(left, "... reaching left of it")


## The frame's quads as the game draws them (the view before the regression's fix): every band's rectangle and edge rows
## clipped to the 640 x 448 frame on the viewport's 4:3 fit, nothing beside it.
static func _frame_quads(bands: Array, size: Vector2) -> Array:
	var r := BoutHud.fit_rect(size)
	var k := r.size / Curtain.SCREEN
	var solid := Curtain.COLOR
	var clear := Color(solid, 0.0)
	var out := []
	for band in bands:
		var rect: Rect2 = band[0]
		var x0 := maxf(rect.position.x, 0.0)
		var x1 := minf(rect.end.x, Curtain.SCREEN.x)
		if x1 > x0:
			out.append([Rect2(r.position + Vector2(x0, rect.position.y) * k, Vector2(x1 - x0, rect.size.y) * k), solid, solid])
		for row in band[1]:
			var a: Vector2 = row[0]
			var bx: float = row[1]
			var lo := clampf(minf(a.x, bx), 0.0, Curtain.SCREEN.x)
			var hi := clampf(maxf(a.x, bx), 0.0, Curtain.SCREEN.x)
			if hi <= lo or bx == a.x:
				continue
			out.append([Rect2(r.position + Vector2(lo, a.y) * k, Vector2(hi - lo, 1.0) * k),
					solid.lerp(clear, (lo - a.x) / (bx - a.x)), solid.lerp(clear, (hi - a.x) / (bx - a.x))])
	return out


## `quads` clipped to `frame` (the ones with nothing inside dropped; the clipped ones are the flat rectangles).
static func _clip(quads: Array, frame: Rect2) -> Array:
	var out := []
	for q in quads:
		var r := (q[0] as Rect2).intersection(frame)
		if r.has_area():
			out.append([r, q[1], q[2]])
	return out


## The same quads within a thousandth of a pixel (the clip's float32 sums at y 500 are off by 3e-5).
static func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		var ra: Rect2 = a[i][0]
		var rb: Rect2 = b[i][0]
		var p := (ra.position - rb.position).abs()
		var e := (ra.end - rb.end).abs()
		if maxf(maxf(p.x, p.y), maxf(e.x, e.y)) > 1e-3 or not (a[i][1] as Color).is_equal_approx(b[i][1]) or not (a[i][2] as Color).is_equal_approx(b[i][2]):
			return false
	return true


## `quads` by the frame's rows each one covers (the frame `fr`'s 448 rows, `ky` pixels each): the quads to look at for a row.
static func _by_row(quads: Array, fr: Rect2, ky: float) -> Array:
	var out := []
	for _y in int(Curtain.SCREEN.y):
		out.append([])
	for q in quads:
		var r: Rect2 = q[0]
		for y in range(clampi(roundi((r.position.y - fr.position.y) / ky), 0, out.size()),
				clampi(roundi((r.end.y - fr.position.y) / ky), 0, out.size())):
			out[y].append(q)
	return out


## The cover at viewport point `p`: the quads' alphas composited, each one's colour interpolated across its width (half-open
## rectangles).
static func _cover(quads: Array, p: Vector2) -> float:
	var through := 1.0
	for q in quads:
		var r: Rect2 = q[0]
		if p.x < r.position.x or p.x >= r.end.x or p.y < r.position.y or p.y >= r.end.y:
			continue
		through *= 1.0 - lerpf((q[1] as Color).a, (q[2] as Color).a, (p.x - r.position.x) / r.size.x)
	return 1.0 - through


## CurtainView.quads over a curtain's whole run (closing, closed, the hold, opening): on a 4:3 viewport the game's frame alone;
## on a 16:9 one the same inside the frame, and beside it each row covered as the frame's column on its side, so the closed
## curtain covers the whole picture.  Regression: the curtain covered the 4:3 frame alone; at the select's exit the select's 3D
## showed on both sides of it while it closed and stood closed.
func _view() -> void:
	var square := Vector2(1024, 768)
	var wide := Vector2(1280, 720)
	var fr := BoutHud.fit_rect(wide)
	var k := fr.size / Curtain.SCREEN
	var c := _curtain()
	c.start()
	var frames := 0
	var square_same := 0
	var frame_same := 0
	var sides_off := []
	var closed := 0
	var closed_open := []
	while c.alive and frames < 200:
		c.step(8)
		frames += 1
		if c.state() == Curtain.State.CLOSED and c.waited == 3.0:
			c.word = 2                                 # the opening after a hold of 2 frames
		var b := c.bands()
		if _same(CurtainView.quads(b, square), _frame_quads(b, square)):
			square_same += 1
		var q := CurtainView.quads(b, wide)
		if _same(_clip(q, fr), _frame_quads(b, wide)):
			frame_same += 1
		var rows := _by_row(q, fr, k.y)
		var is_closed := c.state() in [Curtain.State.CLOSED, Curtain.State.HOLD]
		if is_closed:
			closed += 1
		for y in int(Curtain.SCREEN.y):
			var row: Array = rows[y]
			var py := fr.position.y + (y + 0.5) * k.y
			var at_left := _cover(row, Vector2(fr.position.x, py))
			var at_right := _cover(row, Vector2(fr.end.x - 0.01, py))
			if absf(_cover(row, Vector2(0.5, py)) - at_left) > 1e-4 or absf(_cover(row, Vector2(fr.position.x - 0.5, py)) - at_left) > 1e-4 \
					or absf(_cover(row, Vector2(wide.x - 0.5, py)) - at_right) > 0.02 \
					or absf(_cover(row, Vector2(fr.end.x + 0.5, py)) - at_right) > 0.02:
				sides_off.append([frames, y])
			if is_closed:
				for x in range(0, int(wide.x), 5):
					if _cover(row, Vector2(x + 0.5, py)) < 0.999:
						closed_open.append([frames, x, y])
	check(not c.alive and frames > 60, "the curtain ran to its end (%d frames)" % frames)
	check(square_same == frames, "4:3: the frame's quads alone, as the game draws them (%d of %d frames)" % [square_same, frames])
	check(frame_same == frames, "16:9: the game's quads inside the frame (%d of %d frames)" % [frame_same, frames])
	check(sides_off.is_empty(), "16:9: beside the frame each row covered as the frame's column on its side (%d rows off, first %s)"
			% [sides_off.size(), sides_off.slice(0, 3)])
	check(closed >= 5 and closed_open.is_empty(), "16:9: the closed curtain covers the whole picture (%d frames; %d points open, first %s)"
			% [closed, closed_open.size(), closed_open.slice(0, 3)])


## A row whose ramp just enters the frame, next to nothing wide, draws without an engine error (which fails the test's run,
## tools/godot_tests.py).  Regression: draw_polygon's triangulation refused such rows (39 of 6.6 million over 300 curtains).
func _thin_rows() -> void:
	var ci := RenderingServer.canvas_item_create()
	var n := 0
	for sd in THIN_SEEDS:
		var r := GameRng.new()
		r.seed_all(sd)
		var c := Curtain.new(r)
		c.start()
		for frame in 60:
			c.step(8)
			if c.state() == Curtain.State.CLOSED and c.waited == 3.0:
				c.word = 2                                 # (as in `_view`)
			for q in CurtainView.quads(c.bands(), Vector2(1280, 720)):
				var rect: Rect2 = q[0]
				if q[1] != q[2] and rect.size.x < 0.02:
					CurtainView.ramp(ci, rect, q[1], q[2])
					n += 1
	RenderingServer.free_rid(ci)
	check(n > 0, "thin rows were drawn (%d)" % n)
