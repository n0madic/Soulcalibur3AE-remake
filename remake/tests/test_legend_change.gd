extends SceneTree
## Tests of remake/engine/legend_change.gd (LegendChange: Legend's change screen for a Legend record, KaSUpDo, docs/05 4.6).
##
##   godot --headless --path remake --script res://tests/test_legend_change.gd
##
## Without assets: the question window (its question by kind and battle, the record's name, the items, the cursor on the icons
## with code 2), the timers and locks; a button ignored on the icons or before the lock ran out, taken on an answer (line 8,
## the answer blinking); the clock's end taking the power-up; the answers (1 / 2 / 3, the record strengthened or weakened,
## lines 0x2e / 0x2d, the music lines 0x101 / 0x100 and their lengths); the count (a chunk a frame, line 0x2b every fifth
## frame, Start's cut, the end a frame later, the level's line and sparks); the points by hand up and down (the floors, the caps,
## the pool, sparks, line 0x2c), Start's allocations, the ends (a button with none left, the clock, no points); "Do nothing";
## a challenger's freeze; the draws (nothing under the question, the slide, the values, the added points, the arrows, the help
## box's legend) and the windows' and sprites' lists.

var failures := 0


## The change screen with its lines logged.
class Probe:
	extends LegendChange
	var lines: Array[int] = []
	var panels: Array[int] = []                         # the windows' open and close sounds (GameWindow.panel_sound)

	func _sub0_sound(n: int) -> void:
		if n == GameWindow.SOUND_OPEN or n == GameWindow.SOUND_CLOSE:
			panels.append(n)
		else:
			lines.append(n)


func _initialize() -> void:
	_question()
	_choose()
	_clock()
	_answers()
	_count()
	_points_up()
	_repeats()
	_points_down()
	_keep()
	_challenger()
	_draws()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A run of Mitsurugi (EXP `exp`) after battle `battle` against Zasalamel's Legend record (id 36), won when `won`.
static func _run(battle := 3, exp := 300000, won := true) -> LegendRun:
	var r := LegendRun.new(LegendTable.new(), GameRng.new())
	r.start(1, 0, 36)
	r.battle = battle
	r.results = []
	for b in battle:
		r.results.append(won)
	r.entries[battle] = 36 | LegendRun.RECORD_BIT
	r.record.exp = exp
	return r


## `c` stepped with the pads until it leaves the state `s` (at most `limit` frames): the frames taken.
static func _until_not(c: LegendChange, s: int, p := 0, limit := 5000) -> int:
	var n := 0
	while c.state == s and n < limit:
		c.step(p)
		n += 1
	return n


## `c` stepped with no pad until it reaches the state `s`.
static func _until(c: LegendChange, s: int, limit := 5000) -> int:
	var n := 0
	while c.state != s and n < limit:
		c.step(0)
		n += 1
	return n


## `c` past its lock with the answer on `row` (UP / DOWN on the question's list) and a button: the answer taken.
static func _answer(c: LegendChange, row: int) -> void:
	while c.lock > 0.0:
		c.step(0)
	if row != LegendChange.NEUTRAL:
		c.step(GameFlow.PAD_UP if row == LegendChange.UP_ROW else GameFlow.PAD_DOWN)
	c.step(0x20)


## A synthetic font (tests/test_sys_font.gd's, each glyph's source x its code) so the draws run without the assets.
static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([c, 0, 1, 1])
		widths.append_array([0, 10])
	var d := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [d, d, d])
	return f


func _question() -> void:
	var r := _run()
	var rec := r.table.record_of(36)
	var c := LegendChange.new(r, LegendChange.KIND_CHOICE)
	check(c.record == rec and c.start_exp == int(rec.exp) and c.old_lv == int(rec.lv) and c.floors == rec.stats,
			"the battle's record, its EXP, level and stats at the start (FUN_002c4e60)")
	check(c.state == LegendChange.CHOOSE and c.t == 3600.0 and c.lock == 60.0, "kind 0: state 0, its timer 3600 and lock 60")
	var m := c.main
	var name := String(rec.name)
	check(m != null and m.items.size() == 3 and m.text.contains(name) and not m.text.contains("%s")
			and m.items[0].contains(name) and m.items[2].contains(name) and m.items[1] == LegendResult._text(LegendChange.ICONS),
			"the question and the power-up / icons / power-down items, the record's name in them (%s)" % [m.items])
	check(m.text == LegendResult._text(LegendChange.QUESTION).replace("%s", name), "battles 1 .. 7: the question 0x94")
	check(m.cursor == LegendChange.NEUTRAL and m.codes[1] == GameWindow.CODE_BAR and m.active and m.cursor_sound
			and m.style == GameWindow.STYLE_FRAMED and m.colour_a == LegendChange.MAIN_COLOUR,
			"the cursor on the icons (code 2), the pad set, the gold frame in colour 0.6725")
	check(m.rect.get_center().is_equal_approx(LegendChange.MAIN_AT), "the window centred on (320, 256) (%s)" % m.rect)
	check(c.clock != null and c.clock.seconds == 15 and c.clock.at == LegendChange.TIMER_AT and c.frame_shown,
			"the 15-second timer at (320, 104) and its frame")
	c = LegendChange.new(_run(8), LegendChange.KIND_CHOICE)
	check(c.main.text == LegendResult._text(LegendChange.QUESTION_LAST).replace("%s", name), "battle 8: the question 0x97")
	c = LegendChange.new(_run(8, 300000, false), LegendChange.KIND_POWER_UP)
	check(c.state == LegendChange.CHOOSE_UP and c.t == 3600.0 and c.lock == 60.0
			and c.main.text == LegendResult._text(LegendChange.QUESTION_POWER_UP).replace("%s", name)
			and c.main.items[2] == LegendResult._text(LegendChange.NOTHING), "kind 1: state 2, the power-up question, \"Do nothing\"")


func _choose() -> void:
	var c := Probe.new(_run(), LegendChange.KIND_CHOICE)
	c.step(GameFlow.PAD_DOWN)
	check(c.main.cursor == LegendChange.NEUTRAL, "the list moves only once its text stands")
	while int(c.main.label.state) != GameWindow.STANDING:
		c.step(0)
	c.step(GameFlow.PAD_DOWN | 0x20)
	check(c.main.cursor == LegendChange.DOWN_ROW and c.lines == [GameWindow.SOUND_CURSOR] and c.state == LegendChange.CHOOSE,
			"DOWN moves the cursor to the power-down with sound 1; a button before the lock ran out does nothing")
	c.step(GameFlow.PAD_UP)
	check(c.main.cursor == LegendChange.UP_ROW, "UP from the power-down skips the icons (code 2)")
	c = Probe.new(_run(), LegendChange.KIND_CHOICE)
	while c.lock > 0.0:
		c.step(0)
	c.step(0x20)
	check(c.state == LegendChange.CHOOSE and not c.clock.paused, "a button on the icons does nothing")
	c.step(GameFlow.PAD_DOWN)
	c.lines.clear()
	c.step(0x20)
	check(c.state == LegendChange.CHOSEN and c.lines == [LegendChange.LINE_DECIDE] and c.clock.paused
			and c.main.cursor == LegendChange.DOWN_ROW and c.main.codes[LegendChange.DOWN_ROW] == GameWindow.CODE_BLINK
			and not c.main.active and c.t == 120.0 and c.lock == 120.0,
			"a button on an answer: the same frame line 8, the timer stopped, the answer blinking, state 1 (120 / 120)")
	var n := _until_not(c, LegendChange.CHOSEN)
	check(n == 121 and c.state == LegendChange.DOWN_IN, "state 1 waits 120 frames (%d)" % n)


func _clock() -> void:
	var c := Probe.new(_run(), LegendChange.KIND_CHOICE)
	var n := _until_not(c, LegendChange.CHOOSE)
	check(c.state == LegendChange.CHOSEN and c.main.cursor == LegendChange.UP_ROW and c.lines[0] == LegendChange.LINE_DECIDE
			and n == 15 * 61 + 1, "the clock's end (read a frame later: the timer runs after the screen) takes the power-up when the cursor stands on the icons (%d frames)" % n)
	_until_not(c, LegendChange.CHOSEN)
	check(c.state == LegendChange.UP_IN and c.run.answer == LegendRun.ANSWER_UP, "and powers the record up")


func _answers() -> void:
	var gf := GameFlow.new(GameRng.new())
	var r := _run()
	var rec := r.table.record_of(36)
	var exp0 := int(rec.exp)
	var lv0 := int(rec.lv)
	var c := Probe.new(r, LegendChange.KIND_CHOICE, gf)
	_answer(c, LegendChange.UP_ROW)
	c.lines.clear()
	_until_not(c, LegendChange.CHOSEN)
	check(c.state == LegendChange.UP_IN and r.answer == LegendRun.ANSWER_UP and int(rec.exp) > exp0 and int(rec.lv) > lv0
			and c.points == absi(LegendTable._points(int(rec.lv)) - LegendTable._points(lv0)) and c.shown == exp0
			and c.lines == [LegendChange.LINE_UP], "power-up: answer 1, state 4, the record strengthened, the count from its old EXP, line 0x2e")
	check(c.t == 50.0 and c.lock == 20.0 and c.main == null and c.list != null and not c.list.active and c.list.rect == LegendChange.LIST_RECT,
			"state 4 (50 / 20): the question closed, the stat list at (380, 220) without the pad")
	check(c.windows().size() == 2 and c.windows()[0].state() in [GameWindow.CLOSING, GameWindow.CLOSING + 1],
			"the question still closing before the list (%d)" % c.windows()[0].state())
	check(c.music != null and c.music.id == LegendChange.MUSIC_UP and gf.bgm.target == 0.0, "the music line 0x101, the music down")
	for _i in 10:
		c.step(0)
	check(c.windows().size() == 1, "then gone")
	var line := Vector3i(BattleText.SOUND_MUSIC, LegendChange.MUSIC_UP, 0)   # FUN_00276e48's stream
	check(gf.sounds.has(line), "line 0x101 on the line's sixth update")
	for _i in 229:
		c.step(0)
	check(c.music != null and c.music.frame == 240, "line 0x101 runs until its count reaches 240")
	c.step(0)
	check(c.music == null and is_equal_approx(gf.bgm.target, LegendResult.MusicLine.BACK), "then the music back")
	r = _run()
	rec = r.table.record_of(36)
	exp0 = int(rec.exp)
	c = Probe.new(r, LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.DOWN_ROW)
	c.lines.clear()
	_until_not(c, LegendChange.CHOSEN)
	check(c.state == LegendChange.DOWN_IN and r.answer == LegendRun.ANSWER_WEAKEN and int(rec.exp) < exp0 and c.shown == exp0
			and c.lines == [LegendChange.LINE_DOWN] and c.music.id == LegendChange.MUSIC_DOWN,
			"power-down: answer 2, state 8, the record weakened, line 0x2d, music 0x100")


func _count() -> void:
	var r := _run()
	var rec := r.table.record_of(36)
	var c := Probe.new(r, LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_COUNT)
	c.lines.clear()
	var target := int(rec.exp)
	var steps := []
	while c.state == LegendChange.UP_COUNT and steps.size() < 2000:
		var before := c.shown
		c.step(0)
		steps.append(c.shown - before)
	var chunk := LegendRun.exp_chunk(target - c.start_exp, target - c.start_exp)
	check(steps[0] == chunk and c.shown == target and steps[-1] == 0, "a chunk a frame (%d), the end a frame after the target" % chunk)
	var counts := c.lines.filter(func(n: int) -> bool: return n == LegendChange.LINE_COUNT).size()
	check(counts == (steps.size() - 1 + 4) / 5, "line 0x2b on the first count frame and every fifth (%d of %d)" % [counts, steps.size()])
	check(c.state == LegendChange.UP_POINTS and c.new_lv == int(rec.lv) and c.pool == c.points and c.lines[-1] == LegendChange.LINE_POINT
			and c.sparks.size() == 2 and c.sparks[0].up, "a level gained: state 6, the new level, the pool, line 0x2c, two sparks up")
	check(c.help != null and c.help.text.contains(String(rec.name)) and c.list.active and c.clock.seconds == 20 and not c.clock.paused
			and c.t == 60.0 and c.lock == 20.0, "state 6: the help window, the list on the pad, 20 seconds")
	c = Probe.new(_run(), LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_COUNT)
	c.step(GameFlow.PAD_START)
	check(c.shown == int(c.record.exp), "Start once the lock ran out: the rest at once")
	r = _run()
	rec = r.table.record_of(36)
	c = Probe.new(r, LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.DOWN_ROW)
	_until(c, LegendChange.DOWN_COUNT)
	c.lines.clear()
	_until_not(c, LegendChange.DOWN_COUNT)
	check(c.shown == int(rec.exp) and c.state == LegendChange.DOWN_POINTS and c.new_lv == int(rec.lv) and c.pool == c.points,
			"the count down to the weakened EXP, state 10")
	var down := c.new_lv < c.old_lv
	check(down == (c.sparks.size() == 2) and (not down or not c.sparks[0].up), "a level lost: two sparks down")


func _points_up() -> void:
	var r := _run()
	var rec := r.table.record_of(36)
	var c := Probe.new(r, LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_POINTS)
	var s0 := PackedByteArray(rec.stats)
	var pool := c.pool
	c.lines.clear()
	c.step(GameFlow.PAD_RIGHT)
	check(rec.stats[0] == s0[0] + 1 and c.pool == pool - 1 and c.added[0] == 1 and c.lines == [LegendChange.LINE_POINT]
			and c.sparks.back().at == LegendChange.SPARK_AT, "RIGHT: the cursor's stat + 1, the pool - 1, line 0x2c, a spark")
	c.step(GameFlow.PAD_LEFT)
	c.step(GameFlow.PAD_LEFT)
	check(rec.stats[0] == s0[0] and c.pool == pool and c.added[0] == 0, "LEFT: back down, not below the start")
	c.step(GameFlow.PAD_DOWN)
	c.step(GameFlow.PAD_RIGHT)
	check(c.list.cursor == 1 and rec.stats[1] == s0[1] + 1 and c.sparks.back().at == LegendChange.SPARK_AT + Vector2(0, 40),
			"DOWN moves the list's cursor; RIGHT on its stat, the spark on its row")
	c.lines.clear()
	c.step(GameFlow.PAD_START)
	var sum := 0
	for i in 4:
		sum += rec.stats[i] - s0[i]
	check(c.pool == 0 and sum == c.points and c.state == LegendChange.UP_POINTS and not c.lines.is_empty()
			and c.lines.all(func(n: int) -> bool: return n == LegendChange.LINE_POINT),
			"Start: the rest to the lowest stats, line 0x2c on each, the screen still up")
	c.lines.clear()
	c.step(0x20)
	check(c.state == LegendChange.END and c.lines == [LegendChange.LINE_DONE] and c.t == 180.0 and not c.list.active
			and c.clock.paused, "then a button: state 0xd (180 / 180), line 0, the list without its pad, the timer stopped")
	check(_until_not(c, LegendChange.END) == 181 and c.done(), "state 0xd waits 180 frames, then 0xe: done")
	c = Probe.new(_run(), LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_POINTS)
	for _i in c.pool:
		c.step(GameFlow.PAD_RIGHT)
	check(c.pool == 0 and c.state == LegendChange.UP_POINTS, "no points left: the screen waits for a button")
	c.step(0x20)
	check(c.state == LegendChange.END, "a button with none left ends it")
	c = Probe.new(_run(), LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_POINTS)
	var pts := c.points
	var n := _until_not(c, LegendChange.UP_POINTS)
	sum = 0
	for i in 4:
		sum += c.added[i]
	check(n == 20 * 61 and c.pool == 0 and sum == pts, "the clock's end allocates the rest (%d frames)" % n)
	c = Probe.new(_run(), LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_POINTS)
	for i in 4:
		c.record.stats[i] = LegendChange.STAT_MAX
	c.step(0)
	check(c.state == LegendChange.END, "every stat at 200 ends it")


## Regression (FUN_002c4540 reads +4 for Start and the buttons, +0xc for the directions): see test_legend_result.gd `_repeats`.
func _repeats() -> void:
	var c := Probe.new(_run(), LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_POINTS)
	var pool := c.pool
	c.step(GameFlow.PAD_RIGHT, GameFlow.PAD_RIGHT)
	c.step(0, 0)
	c.step(0, GameFlow.PAD_RIGHT)
	check(c.added[0] == 2 and c.pool == pool - 2, "a held RIGHT gives a point on each repeat")
	c.step(0, GameFlow.PAD_START | 0x20)
	check(c.pool == pool - 2 and c.state == LegendChange.UP_POINTS, "a held Start allocates nothing")


func _points_down() -> void:
	var r := _run(3, 500000)
	var rec := r.table.record_of(36)
	var c := Probe.new(r, LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.DOWN_ROW)
	_until(c, LegendChange.DOWN_POINTS)
	check(c.points > 1 and c.pool == c.points, "a big run: the weakened record loses %d points" % c.points)
	var s0 := PackedByteArray(rec.stats)
	var pool := c.pool
	c.lines.clear()
	c.step(GameFlow.PAD_RIGHT)
	check(rec.stats[0] == s0[0] and c.pool == pool and c.lines.is_empty(), "RIGHT at the start: nothing")
	c.step(GameFlow.PAD_LEFT)
	check(rec.stats[0] == s0[0] - 1 and c.pool == pool - 1 and c.added[0] == -1 and not c.sparks.back().up,
			"LEFT: the cursor's stat - 1, one point fewer to take, a spark down")
	c.step(GameFlow.PAD_RIGHT)
	check(rec.stats[0] == s0[0] and c.pool == pool and c.added[0] == 0 and c.sparks.back().up, "RIGHT: back up to its start")
	c.step(GameFlow.PAD_START)
	var sum := 0
	for i in 4:
		sum += s0[i] - rec.stats[i]
	check(c.pool == 0 and sum == c.points and c.state == LegendChange.DOWN_POINTS, "Start: the rest taken from the highest stats")
	c.step(0x20)
	check(c.state == LegendChange.END, "a button with none left: state 0xd")
	c = Probe.new(_run(3, 2000000), LegendChange.KIND_CHOICE)
	_answer(c, LegendChange.DOWN_ROW)
	_until(c, LegendChange.DOWN_POINTS)
	for i in 4:
		c.record.stats[i] = LegendChange.STAT_MIN
	c.step(0)
	check(c.state == LegendChange.END, "every stat at 1 ends it")


func _keep() -> void:
	var gf := GameFlow.new(GameRng.new())
	var r := _run(8, 300000, false)
	var rec := r.table.record_of(36)
	var exp0 := int(rec.exp)
	var c := Probe.new(r, LegendChange.KIND_POWER_UP, gf)
	_answer(c, LegendChange.DOWN_ROW)
	c.lines.clear()
	_until_not(c, LegendChange.CHOSEN_UP)
	check(c.state == LegendChange.KEEP and r.answer == LegendRun.ANSWER_NO_UP and c.pool == 0 and int(rec.exp) == exp0
			and c.clock.seconds == 0 and c.lines == [LegendChange.LINE_DOWN] and c.music.id == LegendChange.MUSIC_DOWN,
			"\"Do nothing\": answer 3, state 0xc, the record as it was, the clock at 0, line 0x2d, music 0x100")
	var n := _until_not(c, LegendChange.KEEP)
	check(n == 51 and c.state == LegendChange.END, "state 0xc slides in over 50 frames, then 0xd")
	c = Probe.new(_run(8, 300000, false), LegendChange.KIND_POWER_UP)
	_answer(c, LegendChange.UP_ROW)
	_until_not(c, LegendChange.CHOSEN_UP)
	check(c.state == LegendChange.UP_IN and c.run.answer == LegendRun.ANSWER_UP, "kind 1's power-up: answer 1, state 4")


func _challenger() -> void:
	var gf := GameFlow.new(GameRng.new())
	var c := Probe.new(_run(), LegendChange.KIND_CHOICE, gf)
	gf.challenger = 1
	var t := c.t
	c.step(GameFlow.PAD_START)
	check(c.main == null and c.windows().size() == 1 and c.windows()[0].killed() and c.clock.paused and c.t == t,
			"a challenger's window: the question killed, the timer stopped, no update")
	gf.challenger = -1
	c = Probe.new(_run(), LegendChange.KIND_CHOICE, gf)
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_POINTS)
	gf.challenger = 1
	var stats := PackedByteArray(c.record.stats)
	c.step(GameFlow.PAD_RIGHT)
	check(not c.list.active and c.clock.paused and c.record.stats == stats, "in the points: the list without its pad")


func _draws() -> void:
	var f := _font()
	var c := Probe.new(_run(), LegendChange.KIND_CHOICE)
	c.step(0)
	var d := c.draws(f)
	check(d == c.clock.draws(f), "under the question: only the timer")
	check(c.sprites().size() == 1 and c.sprites()[0].index == LegendResult.FRAME_SPRITE, "the timer's frame")
	_answer(c, LegendChange.UP_ROW)
	_until(c, LegendChange.UP_IN)
	c.step(0)
	c.draws(f)
	var p := EeMem.f(c.t / 50.0)
	check(is_equal_approx(c.list.rect.position.x, maxf(EeMem.f(EeMem.f(p * 880.0) - 240.0), 0.0) + 380.0),
			"state 4: the list slides in (%f)" % c.list.rect.position.x)
	_until(c, LegendChange.UP_POINTS)
	for _i in 10:
		c.step(0)
	c.step(GameFlow.PAD_RIGHT)
	c.step(0)
	d = c.draws(f)
	var texts := _texts(d)
	check(c.list.rect.position == Vector2(380, 220) and c.help.rect.position == LegendChange.HELP_AT,
			"standing: the list at (380, 220), the help window's top left at (48, 248)")
	check(texts.has("+1") and texts.has(char(0x10)) and texts.has("%d" % c.new_lv) and texts.has("%d" % c.old_lv)
			and texts.has("%d" % c.shown), "the added point, the level's arrow, both levels, the soul points (%s)" % [texts])
	check(c.list.codes[0] == GameWindow.CODE_ACTIVE, "the cursor's row takes code 7")
	var kanji := d.filter(func(e: Dictionary) -> bool: return e.has("kanji")).size()
	check(kanji == 0 or kanji >= 2, "the help box's texts on the second engine")
	var tris := d.filter(func(e: Dictionary) -> bool: return e.has("tri")).size()
	check(tris > 0, "the rule, the band and the help strip")


## The texts of a draw list's runs (the synthetic font's glyph codes), one per run.
static func _texts(d: Array) -> Array:
	var out := []
	for e in d:
		if e.has("text"):
			var t := ""
			for q in e.text.quads:
				t += char(int(q[1].position.x))
			out.append(t)
	return out
