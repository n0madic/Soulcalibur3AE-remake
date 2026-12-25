extends SceneTree
## Tests of remake/engine/legend_result.gd (LegendResult: Legend's BATTLE RESULT, RankKaBa, docs/05 4.6), its children (DispSkil,
## EffeStUp), the seconds timer (engine/sec_timer.gd) and EffeLeve's LEVEL UP (BattleText.level_up).
##
##   godot --headless --path remake --script res://tests/test_legend_result.gd
##
## Without assets: the states' timers and locks, the rows' lines at their marks, Start's cut after the lock; the count (exp_chunk
## a frame, line 0x2b every fifth frame from the first, LEVEL UP on each level, Start taking the rest) and the level-up line
## (the music down, line 0x102 on the sixth update, back up once the count reaches 200); the guide in battle 1 only; the points by hand (RIGHT / LEFT,
## the pool, the floors, the cursor, sparks and line 0x2c), Start's allocation, the ends (a button with no points left, the
## timer at 0, no points given, every stat at 100); the branch of state 7 by the run; states 9 .. 0xc's skip and windows, the
## change screen's kinds and end; a challenger's freeze; the draws (the rows' columns and slides, "No Bonus", the total, the
## status, the list's codes and slide, the help box's lines); DispSkil's grades, sparks and slide; the spark's look and life;
## the timer's seconds and digits.

var failures := 0


## The result screen with its lines logged.
class Probe:
	extends LegendResult
	var lines: Array[int] = []

	func _sub0_sound(n: int) -> void:
		lines.append(n)


## A change screen stand-in (FUN_002bf650's task).
class FakeChange:
	extends RefCounted
	var kind := 0
	var finished := false
	var steps := 0

	func _init(k: int) -> void:
		kind = k

	func step(_p: int, _rep: int) -> void:
		steps += 1

	func done() -> bool:
		return finished

	func draws(_f: SysFont) -> Array:
		return []

	func sprites() -> Array:
		return []

	func windows() -> Array[GameWindow]:
		return []


func _initialize() -> void:
	_rows()
	_count()
	_music()
	_jingle_wait()
	_guide()
	_points()
	_repeats()
	_ends()
	_branch()
	_closing()
	_change()
	_challenger()
	_draws()
	_help()
	_skills()
	_spark()
	_timer()
	_level_up()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A run of Mitsurugi after battle `battle` (won when `won`) against a generated opponent or Zasalamel's record (`record`), with
## the EXP `exp` and the battle's rows `words` ({row: value}).
static func _run(battle := 1, words := {10: 10000, 0: 900, 1: 500}, exp := 0, record := false, won := true) -> LegendRun:
	var r := LegendRun.new(LegendTable.new(), GameRng.new())
	r.start(1, 0, 36)
	r.battle = battle
	r.results = []
	for b in battle:
		r.results.append(won)
	r.entries[battle] = (36 | LegendRun.RECORD_BIT) if record else 5
	r.record.exp = exp
	for k in words:
		r.rows[battle - 1][k] = words[k]
	return r


## `m` stepped with the pads until it leaves the state `s` (at most `limit` frames): the frames taken.
static func _until_not(m: LegendResult, s: int, p := 0, limit := 3000) -> int:
	var n := 0
	while m.state == s and n < limit:
		m.step(p)
		n += 1
	return n


## `m` stepped with no pad until it reaches the state `s`.
static func _until(m: LegendResult, s: int, limit := 3000) -> int:
	var n := 0
	while m.state != s and n < limit:
		m.step(0)
		n += 1
	return n


## A synthetic font (tests/test_sys_font.gd's) so the draws run without the assets.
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


func _rows() -> void:
	var r := _run(2, {10: 10000, 0: 900, 1: 500, 7: 300, 3: 200})
	var m := Probe.new(r)
	check(m.state == LegendResult.ROWS and m.timer == 50.0 and m.lock == 20.0 and m.left == 11900 and m.tick == 0.0,
			"state 0: timer 50, lock 20, the battle's sum to count, the tick 0 (%d %f)" % [m.left, m.tick])
	check(m.title != null and m.title.style == GameWindow.STYLE_TITLE and m.title.text == LegendResult._text(LegendResult.TITLE),
			"the title window says BATTLE RESULT")
	var n := _until_not(m, LegendResult.ROWS)
	var rows := m.lines.count(LegendSummary.LINE_IN)
	check(n == 51 and m.state == LegendResult.EXP_IN and rows == 5 and m.lines.count(LegendSummary.LINE_DOWN) == 5,
			"51 frames, a 0x29 and a 0x2a for each marked row above 0 (10, 0, 1, 3, 7) (%d %d %s)" % [n, rows, m.lines])
	n = _until_not(m, LegendResult.EXP_IN)
	check(n == 11 and m.state == LegendResult.COUNT and m.lock == 20.0, "state 1: 11 frames, then the count")
	m = Probe.new(_run())
	for _i in 19:
		m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.ROWS, "Start does nothing while the lock runs (19 frames)")
	m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.ROWS and m.lock == 0.0, "the lock runs out on frame 20")
	m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.EXP_IN, "then Start cuts the state's timer")


func _count() -> void:
	var r := _run(1, {10: 10000, 0: 900, 1: 500})
	var m := Probe.new(r, null, BattleText.new(null))
	_until(m, LegendResult.COUNT)
	m.lines.clear()
	var chunk := LegendRun.exp_chunk(11400, 11400)
	m.step(0)
	check(chunk == 100 and r.record.exp == 100 and m.left == 11300 and m.lines == [LegendSummary.LINE_COUNT],
			"a frame counts exp_chunk (int(sqrt(sum)) in tens: 100), line 0x2b at once (%d %d %s)" % [chunk, r.record.exp, m.lines])
	for _i in 5:
		m.step(0)
	check(m.lines.count(LegendSummary.LINE_COUNT) == 2, "then every fifth frame")
	var levels := m.shown_level - m.start_level
	var congs := 0
	var ups := 0
	for t in m.text.tasks:                         # (an `is BattleText.CongTask` here leaks the scripts at exit)
		if "text_id" in t:
			congs += 1
			if t.text_id == 0x26 and t.y == 322.0:
				ups += 1
	m.text.clear()
	check(levels == Legend.level(600) - 1 and congs == levels and ups == levels,
			"a LEVEL UP (0x26 at y 322) for each level gained (%d %d)" % [levels, congs])
	var n := _until_not(m, LegendResult.COUNT)
	check(m.state == LegendResult.LEVEL and r.record.exp == 11400 and m.left == 0 and n == 108 and m.pool0 == r.pool
			and m.pool == r.pool and m.timer == 90.0,
			"the count ends on the sum; state 3 with the pool of the levels gained, the screen's copy too (%d %d)" % [n, r.pool])
	r = _run(1, {10: 10000, 0: 900, 1: 500})
	m = Probe.new(r)
	_until(m, LegendResult.COUNT)
	for _i in 19:
		m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.COUNT and r.record.exp == 1900, "Start counts a step a frame while the lock (20) runs")
	m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.LEVEL and r.record.exp == 11400, "then Start takes the rest at once")
	for _i in 30:
		m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.LEVEL, "Start does not cut state 3")


func _music() -> void:
	var gf := GameFlow.new(GameRng.new())
	var r := _run(1, {10: 10000, 0: 900, 1: 500})
	var m := LegendResult.new(r, gf)
	_until(m, LegendResult.LEVEL)
	check(m.music != null and m.music.frame == 1 and gf.bgm.target == 0.0,
			"a level gained: the level-up line starts (its first update in the same frame), the music down to 0 (%f)" % gf.bgm.target)
	gf.sounds.clear()
	var line := Vector3i(BattleText.SOUND_MUSIC, LegendResult.MUSIC_LINE, 0)   # FUN_00276e48's stream
	for _i in 4:
		m.step(0)
	check(not gf.sounds.has(line), "no line on the fifth update")
	m.step(0)
	check(gf.sounds.has(line), "line 0x102 on the sixth (the count at 5: %s)" % [gf.sounds])
	for _i in 194:
		m.step(0)
	check(m.music != null and m.music.frame == 200, "it runs until its count reaches the line's length 200")
	m.step(0)
	check(m.music == null and is_equal_approx(gf.bgm.target, LegendResult.MusicLine.BACK), "then the music back to 0.343 (%f)" % gf.bgm.target)
	check(LegendResult.MusicLine.LENGTHS == {0x100: 200, 0x101: 240, 0x102: 200}, "the lines' lengths (DAT_00422b50)")
	m = LegendResult.new(_run(1, {10: 20}), GameFlow.new(GameRng.new()))
	_until(m, LegendResult.LEVEL)
	check(m.music == null, "no level gained: no line")


## Regression (work/captures/legend_screens1.json, battle 3): the count's end waits for the BGM's stream (phase 5's victory
## jingle) to have been idle once (+0x78), not only for the sum; the port took the stream as always idle.
func _jingle_wait() -> void:
	var gf := GameFlow.new(GameRng.new())
	var r := _run(1, {10: 100})
	gf.bgm.start_file(RoundFlow.JINGLE_WIN)
	var m := LegendResult.new(r, gf)
	_until(m, LegendResult.COUNT)
	for _i in 10:                                  # exp_chunk(100) = 10 a frame
		m.step(0)
	check(m.left == 0 and m.state == LegendResult.COUNT and not m.voice_idle, "the sum counted, the jingle still busy: state 2")
	for _i in 10:
		m.step(0)
	check(m.state == LegendResult.COUNT, "it waits while the stream is busy")
	gf.bgm.finished()
	m.step(0)
	check(m.voice_idle and m.state == LegendResult.LEVEL, "the stream idle: +0x78 set, state 3 in the same update")
	r = _run(1, {10: 100})
	gf = GameFlow.new(GameRng.new())
	gf.bgm.start_file(RoundFlow.JINGLE_WIN)
	m = LegendResult.new(r, gf)
	_until(m, LegendResult.COUNT)
	var n := _until_not(m, LegendResult.COUNT)
	check(m.state == LegendResult.LEVEL and n == 301, "a stream busy throughout: the timer's end (300) ends the wait (%d)" % n)


func _guide() -> void:
	var m := Probe.new(_run(1))
	_until(m, LegendResult.GUIDE)
	check(m.timer == 600.0 and m.lock == 30.0 and m.message != null
			and m.message.text == LegendResult._text(LegendResult.GUIDE_TEXT), "battle 1: the guide window, 600 frames")
	m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.GUIDE, "Start waits for the lock (30)")
	for _i in 30:
		m.step(GameFlow.PAD_START)
	check(m.state == LegendResult.STATUS_IN and m.message == null and m.list != null and m.skills != null,
			"then Start ends it: the window killed, the list and DispSkil made")
	m = Probe.new(_run(2))
	_until(m, LegendResult.LEVEL)
	_until_not(m, LegendResult.LEVEL)
	check(m.state == LegendResult.STATUS_IN, "battle 2: no guide")
	m.lines.clear()
	_until_not(m, LegendResult.STATUS_IN)
	check(m.lines.slice(0, 1) == [LegendSummary.LINE_IN] and m.lines.has(LegendSummary.LINE_DOWN) and m.state == LegendResult.POINTS,
			"state 5: 0x29 on its first frame, 0x2a as it ends (%s)" % [m.lines])
	check(m.clock != null and m.clock.seconds == 20 and m.frame_shown and m.crowns.size() == 4
			and m.list.state() == GameWindow.STANDING, "state 6: the timer at 20 s, its frame, the crowns; the list stands")


## A result screen in state 6 with `pool` points to give (`stats` before).
static func _at_points(pool := 5, stats := PackedByteArray([10, 10, 10, 10])) -> Probe:
	var r := _run(2)
	r.record.stats = stats
	var m := Probe.new(r)
	_until(m, LegendResult.POINTS)
	r.pool = pool
	m.pool0 = pool
	m.pool = pool
	m.lines.clear()
	return m


func _points() -> void:
	var m := _at_points()
	var r := m.run
	m.step(GameFlow.PAD_RIGHT)
	check(r.record.stats[0] == 11 and m.pool == 4 and r.pool == 5 and m.added[0] == 1 and m.lines == [LegendResult.LINE_POINT]
			and m.sparks.size() == 1 and m.sparks[0].up and m.sparks[0].at == Vector2(236, 225),
			"RIGHT: the cursor's stat up, a point off the screen's pool (the run's word kept), line 0x2c and a spark up at (236, 225)")
	m.step(GameFlow.PAD_LEFT)
	m.step(GameFlow.PAD_LEFT)
	check(r.record.stats[0] == 10 and m.pool == 5 and m.added[0] == 0 and m.lines.count(LegendResult.LINE_POINT) == 2
			and not m.sparks.back().up, "LEFT: back down to the floor once, not below it")
	m.lines.clear()
	m.step(GameFlow.PAD_DOWN)
	check(m.list.cursor == 1 and m.lines == [LegendResult.LINE_CURSOR], "DOWN: the list's cursor, its sound")
	m.step(GameFlow.PAD_RIGHT)
	check(r.record.stats[1] == 11 and m.sparks.back().at == Vector2(236, 265), "the stat under the cursor, its row's spark")
	r.record.stats[2] = 100
	m.step(GameFlow.PAD_DOWN)
	m.step(GameFlow.PAD_RIGHT)
	check(r.record.stats[2] == 100 and m.pool == 4 and m.crowns[2] == 1 and m.crowns[0] == 0,
			"a stat at 100 takes no more, its crown shows")
	m.lines.clear()
	m.step(GameFlow.PAD_START)
	check(m.pool == 0 and r.pool == 5 and m.state == LegendResult.POINTS and m.lines.count(LegendResult.LINE_POINT) >= 1
			and r.record.stats[0] + r.record.stats[1] + r.record.stats[3] == 10 + 11 + 10 + 4,
			"Start: the rest to the lowest stats, a line and a spark per stat raised, still in state 6")
	m.step(GameFlow.PAD_A)
	check(m.state == LegendResult.POINTS_END and m.lines.back() == LegendResult.LINE_DONE and not m.list.active and m.clock.paused,
			"a button with no points left: line 0, state 7, the list and the timer stopped")


## Regression (FUN_002c0660 / FUN_002bfbc8 read the pad's new bits +4, the directions its repeat word +0xc): the port took the
## held bits for Start and the buttons and the new ones alone for the directions, so a held RIGHT gave one point.
func _repeats() -> void:
	var m := _at_points()
	m.step(GameFlow.PAD_RIGHT, GameFlow.PAD_RIGHT)
	m.step(0, 0)
	m.step(0, GameFlow.PAD_RIGHT)
	check(m.run.record.stats[0] == 12 and m.pool == 3, "a held RIGHT gives a point on each repeat")
	m.step(0, GameFlow.PAD_START | GameFlow.PAD_A)
	check(m.pool == 3 and m.state == LegendResult.POINTS, "a held Start allocates nothing")
	m.step(0, GameFlow.PAD_DOWN)
	check(m.list.cursor == 1, "the list's cursor repeats too")
	m = _at_points(1)
	m.step(GameFlow.PAD_RIGHT)
	m.step(0, GameFlow.PAD_A)
	check(m.pool == 0 and m.state == LegendResult.POINTS, "a button held since the points ran out does not end the state")
	m.step(GameFlow.PAD_A)
	check(m.state == LegendResult.POINTS_END, "a new one does")


func _ends() -> void:
	var m := _at_points()
	m.step(GameFlow.PAD_A)
	check(m.state == LegendResult.POINTS, "a button with points left does nothing")
	m.clock.seconds = 0
	m.step(0)
	check(m.state == LegendResult.POINTS_END and m.pool == 0, "the timer at 0: the rest allocated, state 7")
	m = _at_points(0)
	m.step(0)
	check(m.state == LegendResult.POINTS_END, "no points given: state 7 at once")
	m = _at_points(3, PackedByteArray([100, 100, 100, 100]))
	m.step(0)
	check(m.state == LegendResult.POINTS_END and m.pool == 3, "every stat at 100: state 7, the pool kept")
	m = _at_points()
	for _i in 61 * 20 + 1:
		m.step(0)
	check(m.state == LegendResult.POINTS_END, "the 20 seconds run out")


func _branch() -> void:
	var cases := [[_run(3), LegendResult.NEXT], [_run(3, {10: 100}, 0, true, false), LegendResult.NOTICE_OUT],
		[_run(3, {10: 100}, 0, true), LegendResult.CHANGE_OUT], [_run(8, {10: 100}, 0, true, false), LegendResult.POWER_UP_OUT],
		[_run(8, {10: 100}, 9999999, true), LegendResult.REGISTER_OUT], [_run(8, {10: 100}, 0, false), LegendResult.POWER_UP_OUT],
		[_run(8, {10: 100}, 0, true), LegendResult.CHANGE_OUT]]
	for c in cases:
		var r: LegendRun = c[0]
		r.table.record_of(36).exp = 1000
		var m := Probe.new(r)
		_until(m, LegendResult.POINTS_END)
		r.answer = LegendRun.ANSWER_UP
		_until_not(m, LegendResult.POINTS_END)
		check(m.state == c[1] and r.answer == LegendRun.ANSWER_NONE, "state 7 -> %d by the run (%d, %s)" % [c[1], m.state, r.change_kind()])


func _closing() -> void:
	var r := _run(8, {10: 100}, 9999999, true)
	r.table.record_of(36).exp = 1000
	var m := Probe.new(r)
	_until(m, LegendResult.REGISTER_OUT)
	check(m.skills == null and m.clock == null and not m.frame_shown and m.crowns == PackedByteArray([0, 0, 0, 0]) and m.list != null
			and m.timer == 50.0 and m.lock == 50.0, "state 9: DispSkil, the timer and its frame gone, the crowns hidden, the list kept")
	var n := _until_not(m, LegendResult.REGISTER_OUT)
	check(n == 51 and m.state == LegendResult.REGISTER and m.message != null
			and m.message.text == LegendResult._text(LegendResult.REGISTERED), "state 10: the registration's window")
	for _i in 89:
		m.step(GameFlow.PAD_B)
	check(m.state == LegendResult.REGISTER, "a button waits for the lock (90)")
	m.step(GameFlow.PAD_B)
	m.step(GameFlow.PAD_B)
	check(m.state == LegendResult.DONE and m.done(), "then it skips to state 0xf")
	var p := Probe.new(_run(3, {10: 100}, 0, true, false))
	_until(p, LegendResult.NOTICE)
	check(p.message.text == LegendResult._text(LegendResult.NOTICED) and not p.done(), "state 0xc: the notice's window")
	_until(p, LegendResult.DONE)
	check(p.done(), "done in state 0xf")
	var q := Probe.new(_run(3))
	_until(q, LegendResult.NEXT)
	check(q.done(), "done in state 8")


func _change() -> void:
	var made := []
	var maker := func(k: int) -> FakeChange:
		var c := FakeChange.new(k)
		made.append(c)
		return c
	var m := Probe.new(_run(3, {10: 100}, 0, true))
	m.make_change = maker
	_until(m, LegendResult.CHANGE)
	m.step(0)
	check(made.size() == 1 and made[0].kind == 0 and m.change == made[0] and made[0].steps >= 1 and m.state == LegendResult.CHANGE,
			"state 0xe: the change screen of kind 0, stepped as a child")
	made[0].finished = true
	m.step(0)
	check(m.state == LegendResult.DONE, "its state 0xe ends the screen")
	m = Probe.new(_run(8, {10: 100}, 0, true, false))
	m.make_change = maker
	_until(m, LegendResult.POWER_UP)
	check(made.size() == 2 and made[1].kind == 1, "state 0x11: kind 1")
	m = Probe.new(_run(3, {10: 100}, 0, true))
	_until(m, LegendResult.CHANGE)
	for _i in 100:
		m.step(0)
	check(m.state == LegendResult.CHANGE and m.change == null, "no change screen: state 0xe waits")


func _challenger() -> void:
	var gf := GameFlow.new(GameRng.new())
	var m := LegendResult.new(_run(2), gf)
	_until(m, LegendResult.POINTS)
	gf.challenger = 1
	var t := m.timer
	var s := m.clock.seconds
	for _i in 200:
		m.step(GameFlow.PAD_RIGHT | GameFlow.PAD_START)
	check(m.timer == t and m.state == LegendResult.POINTS and not m.list.active and m.clock.paused and m.clock.seconds == s,
			"a challenger's window: no update, the list without its pad, the timer stopped")


func _draws() -> void:
	var f := _font()
	var m := Probe.new(_run(2, {10: 10000, 0: 900, 1: 500}))
	_until(m, LegendResult.COUNT)
	var d := m.draws(f)
	var firsts := _text_starts(d)
	check(firsts.has(Vector2(170, 93)) and firsts.has(Vector2(170, 115)) and firsts.has(Vector2(170, 137)),
			"one column: the rows at x 170 from y 93, 22 apart (%s)" % [firsts.slice(0, 6)])
	check(d.any(func(e: Dictionary) -> bool: return e.has("tri")), "the bars and bands as triangles")
	var words := {}
	for k in LegendRun.ROWS:
		words[k] = 100
	m = Probe.new(_run(2, words))
	_until(m, LegendResult.COUNT)
	firsts = _text_starts(m.draws(f))
	check(firsts.has(Vector2(16, 93)) and firsts.has(Vector2(336, 93)), "nine rows and more: two columns from x 16, 320 apart")
	m = Probe.new(_run(2, {}))
	m.step(0)
	firsts = _text_starts(m.draws(f))
	check(m.left == 0 and firsts.any(func(v: Vector2) -> bool: return v.y > 190.0 and v.y < 210.0), "no bonus: the centred line")
	m = Probe.new(_run(2))
	_until(m, LegendResult.POINTS)
	m.run.record.lv = 1                                  # regression: the panel drew Legend.level(EXP) and left the Lv as it was,
	m.draws(f)                                           # so the next battle's pool counted the same levels again
	check(m.run.record.lv == Legend.level(int(m.run.record.exp)) and m.run.record.lv > 1,
			"the status panel refreshes the run's Lv from its EXP (FUN_003004d8(0)): %d" % m.run.record.lv)
	m.run.record.stats[1] = 100
	m.draws(f)
	check(m.list.codes[0] == GameWindow.CODE_ACTIVE and m.list.codes[1] == GameWindow.CODE_DARK_ACTIVE,
			"the draw sets the list's codes: 7 on the cursor's stat, 8 at 100 (%s)" % [m.list.codes])
	var r := _run(8, {10: 100}, 9999999, true)
	r.table.record_of(36).exp = 1000
	m = Probe.new(r)
	_until(m, LegendResult.REGISTER_OUT)
	for _i in 25:
		m.step(0)
	m.draws(f)
	check(is_equal_approx(m.list.rect.position.x, 48.0 - 640.0 * 0.5), "the list slides out with the status (%f)" % m.list.rect.position.x)


## The pens of the text runs' first quads.
static func _text_starts(d: Array) -> Array:
	var out := []
	for e in d:
		if e.has("text") and not e.text.quads.is_empty():
			out.append(e.text.quads[0][0].position)
	return out


func _help() -> void:
	var f := _font()
	var top := func(d: Array) -> float:
		var y := 1e9
		for e in d:
			if e.has("tri"):
				for p in e.tri.points:
					y = minf(y, p.y)
		return y
	check(top.call(LegendResult.help_box(f, ["A", "B", null], 7)) == 388.0, "two texts, one line each: 2 lines, the strip from 388")
	check(top.call(LegendResult.help_box(f, ["A", null, null], 7)) == 408.0, "one text, kind 7: 1 line, from 408")
	check(top.call(LegendResult.help_box(f, ["A", null, null], 1)) == 388.0, "kind 1's minimum of 2 lines")
	check(top.call(LegendResult.help_box(f, ["A", null, null], 0xb)) == 368.0, "kind 0xb's minimum of 3 lines")
	check(top.call(LegendResult.help_box(f, ["A\nB", "C", null], 8)) == 368.0, "a line feed: 3 lines, from 368")
	check(LegendResult.help_box(f, [null, null, null], 0).is_empty(), "nothing to show")
	# FUN_00252ed0's legend switch: text id 0 (" ") for every kind but 7 / 8
	var confirm := LegendResult._text(LegendResult.HELP_TEXT_CONFIRM)
	check(LegendResult.help_legends(7) == [[[22.0, confirm]]], "kind 7: the confirm text one line down")
	check(LegendResult.help_legends(8) == [[[22.0, LegendResult._text(LegendResult.HELP_TEXT_AUTO)]]], "kind 8: the Start text")
	for k in [1, 4, 6]:
		check(LegendResult.help_legends(k) == [[[0.0, "$Q18$Q20  "], [22.0, "$Q19$Q21  "]]], "kind %d: two key lines, one x" % k)
	check(LegendResult.help_legends(2) == [[[0.0, "$Q19$Q21  "]]] and LegendResult.help_legends(3) == [[[0.0, "$Q18$Q20  "]]],
		"kinds 2 / 3: one key line on the texts' y")
	check(LegendResult.help_legends(5) == [[[0.0, "$Q18$Q20   $Q19$Q21  "]]], "kind 5: both keys on one line")
	check(LegendResult.help_legends(9) == [[[22.0, "   "]]] and LegendResult.help_legends(10) == [[[22.0, "     "]]],
		"kinds 9 / 10: blanks one line down")
	check(LegendResult.help_legends(0xb) == [[[0.0, "     "]], [[22.0, " "]], [[44.0, " "]]], "kind 0xb: three lines, each its own x")
	check(LegendResult.help_legends(0xc) == [[[0.0, " "]]] and LegendResult.help_legends(0xd) == [[[0.0, "     "]]]
		and LegendResult.help_legends(0xe) == LegendResult.help_legends(0xd), "kinds 0xc .. 0xe")
	check(LegendResult.help_legends(0).is_empty() and LegendResult.help_legends(0xf).is_empty(), "no legend outside 1 .. 0xe")


func _skills() -> void:
	var r := _run(2)
	r.record.stats = PackedByteArray([1, 1, 1, 1])
	var s := LegendResult.Skills.new(r)
	check(s.grades == PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) and s.t == 20.0, "all stats 1: no grade; the slide's 20 frames")
	check(LegendResult.Skills.base(Legend.AUTO_COUNTER, PackedByteArray([10, 31, 0, 0])) == 20
			and LegendResult.Skills.base(Legend.RING_OUT_PREVENTION, PackedByteArray([0, 0, 50, 31])) == 40
			and LegendResult.Skills.base(Legend.LIFE, PackedByteArray([0, 0, 7, 0])) == 7, "FUN_002fe890's bases")
	var bad := []
	for d in [[1, 0], [19, 1], [20, 2], [39, 2], [40, 3], [60, 4], [80, 5], [99, 5], [100, 6]]:
		var st := PackedByteArray([1, d[0], 1, 1])
		var want: int = d[1] if Legend.skill_value(Legend.GUARD_DAMAGE, st) != 0 else 0
		if LegendResult.Skills.grade(Legend.GUARD_DAMAGE, st) != want:
			bad.append(d)
	check(bad.is_empty(), "FUN_002fe2f0's steps 2, 20, 40, 60, 80, 100 (%s)" % [bad])
	r.record.stats = PackedByteArray([1, 39, 1, 1])
	s = LegendResult.Skills.new(r)
	var shown := []
	for i in s.grades.size():
		if s.grades[i] != 0:
			shown.append(i)
	r.record.stats[1] = 40
	var lines := s.step()
	var risen := []
	var k := 0
	for i in s.grades.size():
		if s.grades[i] != 0:
			k += 1
	check(lines == [LegendResult.LINE_GRADE] and not s.sparks.is_empty() and s.sparks.all(func(p: LegendResult.Spark) -> bool: return p.up)
			and s.sparks[0].at.x == 392.0 + 198.0, "a grade up: line 0x2f once, a spark up on its row at x 590 (%s %d)" % [lines, s.sparks.size()])
	r.record.stats[1] = 39
	lines = s.step()
	check(lines == [LegendResult.LINE_GRADE] and not s.sparks.back().up, "a grade down: line 0x2f, a spark down")
	for _i in 30:
		s.step()
	check(s.t == 0.0, "the slide ends at 0")
	var d := s.draws(_font())
	check(_text_starts(d).has(Vector2(392 + 4, 72 + 26 + 4)), "the first shown row's name at (396, 102) (%s)" % [_text_starts(d).slice(0, 4)])


func _spark() -> void:
	var s := LegendResult.Spark.new(Vector2(100, 200), true)
	check(s.step() and s.look.size() == 2 and s.look[0][1].a == 0.0 and s.look[0][0] == 200.0 + fmod(30 * 0.75, 16.0),
			"frame 1: alpha 0 (the fade in), y = y0 + (0.75 t) mod 16 (%s)" % [s.look])
	for _i in 10:
		s.step()
	var c: Color = s.look[1][1]
	check(c == Color(1, 1, 1, sin(fmod(20.0 * 0.75 + 8.0, 16.0) / 64.0 * TAU)), "full alpha x sin(f / 64 turns) (%s)" % [c])
	var down := LegendResult.Spark.new(Vector2(100, 200), false)
	down.step()
	var sp: Array = down.sprites()
	check(sp.size() == 2 and sp[0].flip == 2 and sp[0].colour.r == 0.0 and sp[0].at.y == 200.0 - fmod(22.5, 16.0) + 16.0
			and sp[0].index == 1 and sp[0].half == Vector2(8, 8), "down: upside down, cyan, above its start")
	var n := 1
	while down.step():
		n += 1
	check(n == 30, "drawn after 30 updates, gone on the 31st (%d)" % n)


func _timer() -> void:
	var t := SecTimer.new(Vector2(320, 104), 20)
	for _i in 60:
		t.step()
	check(t.seconds == 20, "60 frames: still 20")
	t.step()
	check(t.seconds == 19 and t.tick == SecTimer.TICKS, "the 61st: 19")
	t.paused = true
	for _i in 200:
		t.step()
	check(t.seconds == 19, "paused: no count")
	t.set_seconds(-1)
	var a := t.seconds
	t.set_seconds(150)
	check(a == 99 and t.seconds == 99, "set: below 0 and above 99 are 99")
	t.set_seconds(0)
	t.paused = false
	for _i in 200:
		t.step()
	check(t.seconds == 0, "it stays at 0")
	t.set_seconds(42)
	var starts := _text_starts(t.draws(_font()))
	check(starts.size() == 2 and starts[1] == Vector2(316, 104 - 16.875), "the ones digit from x - 4, 16.875 above (%s)" % [starts])


func _level_up() -> void:
	var bt := BattleText.new(null)
	var c := bt.level_up()
	check(c.text_id == 0x26 and c.y == 322.0 and c.life == 54.0, "EffeLeve: text 0x26 at y 322 for 54 frames")
	var cong := bt.congratulations()
	check(cong.text_id == BattleText.CongTask.TEXT_ID, "EffeCong keeps its own text")
	bt.clear()
