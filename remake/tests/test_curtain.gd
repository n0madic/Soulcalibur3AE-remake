extends SceneTree
## Tests of remake/engine/curtain.gd (Curtain: the class 0x4b2ff0 [B03], FUN_001f1b20 / FUN_001f1230 / FUN_001f1410 / FUN_001f1678,
## docs/05 3.3 "The curtain").
##
##   godot --headless --path remake --script res://tests/test_curtain.gd
##
## The closing (band 0's phase 0 moves it exactly 30 a frame: closed at the 29th step, the word -1), the wait (NOW LOADING past
## 180 frames, past 30 with the copy word), the word's hold and the opening (the word -2), a stop (no words written), the ends
## (the title scene, the word -999), the narrator's line 13 and the bands' geometry.

var failures := 0


func _initialize() -> void:
	_close_open()
	_stop()
	_ends()
	_geometry()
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
