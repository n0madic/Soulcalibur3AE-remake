extends SceneTree
## Tests of remake/engine/legend_summary.gd (LegendSummary: the Legend mode's results task RankKarm, docs/03 2.4 "The Legend
## summary") and its congratulations (BattleText.CongTask, EffeCong).
##
##   godot --headless --path remake --script res://tests/test_legend_summary.gd
##
## Without assets: the slide's 50 frames and the rows' lines 0x29 / 0x2a at their marks, the Start lock and the cut; the count's
## steps (int(sqrt(EXP x 10)) in tens, at least 10), its line 0x2b every fifth frame, Start taking the rest; the way on by the
## change screen's answer (the registration: CONGRATULATIONS with music 0x178, the fade, the name entry on the pad, the fade back
## and the registration; else the hint at once); the hint's text by battle 8's record and the answer; the end (the table sorted and
## saved); the slide P of each state; EffeCong's banner after 36 frames and its end 264 frames later.

const SAVE := "user://test_legend_summary.bin"

var failures := 0


## The summary with its lines and music logged.
class Probe:
	extends LegendSummary
	var lines: Array[int] = []
	var music: Array[int] = []

	func _sub0_sound(n: int) -> void:
		lines.append(n)

	func _music(id: int) -> void:
		music.append(id)


func _initialize() -> void:
	_slide()
	_count()
	_registration()
	_hints()
	_end()
	_slide_of()
	_congratulations()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A run of Mitsurugi after battle 8 against Zasalamel's record (won when `won`) with the EXP `exp` and the change screen's
## answer `answer`.
static func _run(exp: int, answer := LegendRun.ANSWER_NONE, won := true) -> LegendRun:
	var r := LegendRun.new(LegendTable.new(), GameRng.new())
	r.start(1, 0, 36)
	r.battle = LegendRun.BATTLES
	r.results = []
	for b in LegendRun.BATTLES:
		r.results.append(won)
	r.entries[r.battle] = 36 | LegendRun.RECORD_BIT
	r.record.exp = exp
	r.answer = answer
	return r


## `m` stepped with the pad `p` until it leaves the state `s` (at most `limit` frames): the frames taken.
static func _until_not(m: LegendSummary, s: int, p := 0, limit := 2000) -> int:
	var n := 0
	while m.state == s and n < limit:
		m.step(p)
		n += 1
	return n


func _slide() -> void:
	var m := Probe.new(_run(5000))
	check(m.state == LegendSummary.SLIDE and m.timer == 50.0 and m.lock == 20.0 and m.left == 5000 and m.shown == 0,
			"state 0: the timer 50, the lock 20, the EXP to count")
	var n := _until_not(m, LegendSummary.SLIDE)
	var want: Array[int] = []
	for i in LegendSummary.MARKS:
		want.append(LegendSummary.LINE_IN)
	for i in LegendSummary.MARKS:
		want.append(LegendSummary.LINE_DOWN)
	check(n == 51 and m.state == LegendSummary.COUNT and m.lines == want,
			"51 frames, seven lines 0x29 then seven 0x2a at the marks (%d, %s)" % [n, m.lines])
	var c := Probe.new(_run(5000))
	n = _until_not(c, LegendSummary.SLIDE, GameFlow.PAD_START)
	check(n == 21 and c.lines.count(LegendSummary.LINE_IN) == 7 and c.lines.count(LegendSummary.LINE_DOWN) == 1,
			"Start cuts once the lock ran out (frame 21); the cut skips the marks between but the last (%d, %s)" % [n, c.lines])


func _count() -> void:
	var m := Probe.new(_run(5000))
	_until_not(m, LegendSummary.SLIDE)
	m.lines.clear()
	m.step(0)
	check(m.shown == 220 and m.left == 4780, "the step int(sqrt(50000)) = 223 in tens: 220 (%d)" % m.shown)
	var n := 1 + _until_not(m, LegendSummary.COUNT)
	check(n == 23 and m.shown == 5000 and m.left == 0, "22 steps of 220 and the rest 160 (%d frames)" % n)
	check(m.lines == [LegendSummary.LINE_COUNT, LegendSummary.LINE_COUNT, LegendSummary.LINE_COUNT, LegendSummary.LINE_COUNT],
			"the line 0x2b every fifth frame (%s)" % [m.lines])
	check(m.state == LegendSummary.CONGRATULATIONS and m.music == [LegendSummary.MUSIC_CONGRATULATIONS] and m.timer == 300.0,
			"nothing asked: CONGRATULATIONS, music 0x178, 300 frames")
	var small := Probe.new(_run(30))
	_until_not(small, LegendSummary.SLIDE)
	small.step(0)
	check(small.shown == 10, "at least 10 a step (sqrt(300) = 17: 10)")
	var s := Probe.new(_run(5000))
	_until_not(s, LegendSummary.SLIDE)
	n = _until_not(s, LegendSummary.COUNT, GameFlow.PAD_START)
	check(n == 20 and s.shown == 5000, "Start takes the rest once the lock ran out (the count tests it after the frame's decrement: frame 20, %d)" % n)
	var up := Probe.new(_run(5000, LegendRun.ANSWER_UP))
	_until_not(up, LegendSummary.SLIDE)
	_until_not(up, LegendSummary.COUNT)
	check(up.state == LegendSummary.HINT and up.hint != null and up.music.is_empty() and up.timer == 600.0 and up.lock == 60.0,
			"an answered change: the hint at once (state 6, 600 frames, lock 60)")


func _registration() -> void:
	var r := _run(250000)
	var m := Probe.new(r)
	m.clock = func() -> int: return 1234
	_until_not(m, LegendSummary.SLIDE)
	_until_not(m, LegendSummary.COUNT, GameFlow.PAD_START)
	var n := _until_not(m, LegendSummary.CONGRATULATIONS, GameFlow.PAD_START)
	check(n == 301 and m.state == LegendSummary.FADE_OUT and m.music == [LegendSummary.MUSIC_CONGRATULATIONS, LegendSummary.MUSIC_RESULTS],
			"Start does not cut CONGRATULATIONS (301 frames: %d); its end plays 0x65" % n)
	n = 0
	while m.state == LegendSummary.FADE_OUT and n < 100:
		m.step(0)
		m.draws(SysFont.shared())
		n += 1
	check(n == 61 and m.state == LegendSummary.NAME_ENTRY and m.entry != null and m.slide_of() == -1.0,
			"the fade's 60 frames, then the name entry, no rows drawn")
	m.draws(SysFont.shared())
	check(not m.drawn and m.diagram_at().x >= ResultsScreen.LEGEND_DIAGRAM.x + 900.0, "the diagram stays out where the fade left it (%s)" % m.diagram_at())
	for _i in 41:
		m.step(0)
	check(m.entry.state == LegendNameEntry.INPUT, "the entry made and stepped in the same frame: its input from its 43rd")
	for p in [GameFlow.PAD_DOWN, GameFlow.PAD_DOWN, GameFlow.PAD_RIGHT, GameFlow.PAD_B, GameFlow.PAD_RIGHT, GameFlow.PAD_B]:
		m.step(p)                                       # the repeat word is the pressed bits: W, X typed, Y typed
	m.step(GameFlow.PAD_START)
	var said: Array[int] = [LegendNameEntry.LINE_TYPE, LegendNameEntry.LINE_TYPE, LegendNameEntry.LINE_TAKE]
	check(m.state == LegendSummary.NAME_ENTRY and m.entry.state == LegendNameEntry.CLOSING and m.entry.name() == "XY"
			and m.lines.slice(-3) == said, "Start presses END: the narrator's lines 7, 7 and 0 through the summary (%s)" % [m.lines.slice(-3)])
	n = _until_not(m, LegendSummary.NAME_ENTRY)
	check(n == 62 and m.state == LegendSummary.FADE_IN and r.entry_name == "XY" and m.entry == null,
			"FUN_002b46f0: DONE 60 frames on, the name copied the frame after, the fade back (%d)" % n)
	var slot := r.table.index_of(1)
	n = _until_not(m, LegendSummary.FADE_IN)
	var rec: Dictionary = r.table.records[m.registered] if m.registered >= 0 else {}
	check(n == 61 and m.registered == slot and rec.get("name") == "XY" and rec.get("exp") == 250000 and rec.get("time") == 1234,
			"the fade's end registers the run in its fighter's slot (FUN_00300890)")
	check(m.state == LegendSummary.HINT and m.hint_text() == LegendSummary.HINT_REGISTERED and m.hint != null
			and m.hint.text == TextBank.shared().text(LegendSummary.HINT_REGISTERED[0], LegendSummary.HINT_REGISTERED[1]),
			"then the hint of a registration (0x600009a)")
	check(m.hint.over_black, "the hint's panel lies over black, not over the parchment (its draw mode 0)")


func _hints() -> void:
	var cases := [[_run(5000, LegendRun.ANSWER_UP, false), LegendSummary.HINT_UP, "lost, powered up"],
		[_run(5000, LegendRun.ANSWER_NO_UP, false), LegendSummary.HINT_WEAKEN, "lost, not powered up"],
		[_run(5000, LegendRun.ANSWER_UP), LegendSummary.HINT_UP, "won short of the record's EXP, strengthened"],
		[_run(5000, LegendRun.ANSWER_WEAKEN), LegendSummary.HINT_WEAKENED, "won short of the record's EXP, weakened"],
		[_run(250000), LegendSummary.HINT_REGISTERED, "won past the record's EXP: registered"]]
	for c in cases:
		check(LegendSummary.new(c[0]).hint_text() == c[1], "the hint: %s" % c[2])


func _end() -> void:
	var r := _run(250000, LegendRun.ANSWER_UP)
	r.table.records[0].exp = 1                          # out of order: the end sorts
	var m := Probe.new(r)
	m.save_path = SAVE
	_until_not(m, LegendSummary.SLIDE)
	_until_not(m, LegendSummary.COUNT)
	var n := _until_not(m, LegendSummary.HINT)
	check(n == 601 and m.done(), "the hint's 600 frames, then state 7 (%d)" % n)
	var sorted := true
	for i in r.table.records.size() - 1:
		sorted = sorted and r.table.records[i].exp >= r.table.records[i + 1].exp
	var saved := LegendTable.new()
	check(sorted and saved.load_from(SAVE) and saved.records[0].exp == r.table.records[0].exp, "FUN_003013d8: the table sorted and saved")
	var c := Probe.new(_run(5000, LegendRun.ANSWER_UP))
	_until_not(c, LegendSummary.SLIDE)
	_until_not(c, LegendSummary.COUNT)
	n = _until_not(c, LegendSummary.HINT, GameFlow.PAD_START)
	check(n == 61, "Start cuts the hint once its lock of 60 ran out (%d)" % n)


func _slide_of() -> void:
	var m := LegendSummary.new(_run(5000))
	var cases := [[LegendSummary.SLIDE, 50.0, 920.0], [LegendSummary.SLIDE, 25.0, 460.0], [LegendSummary.COUNT, 10.0, 0.0],
		[LegendSummary.FADE_OUT, 60.0, 0.0], [LegendSummary.FADE_OUT, 0.0, 920.0], [LegendSummary.NAME_ENTRY, 10.0, -1.0],
		[LegendSummary.FADE_IN, 60.0, 920.0], [LegendSummary.FADE_IN, 30.0, 460.0], [LegendSummary.HINT, 300.0, 0.0]]
	for c in cases:
		m.state = c[0]
		m.timer = c[1]
		check(m.slide_of() == c[2], "state %d at the timer %d: P %d (%s)" % [c[0], c[1], c[2], m.slide_of()])
	m.state = LegendSummary.SLIDE
	m.timer = 25.0
	m.draws(SysFont.shared())
	check(m.drawn and m.diagram_at() == ResultsScreen.LEGEND_DIAGRAM + Vector2(460, 0), "the diagram follows the drawn slide")


## EffeCong (BattleText.congratulations): the letters at once without a sound, its own banner 36 frames on, the end 264 frames
## later.
func _congratulations() -> void:
	var bt := BattleText.new(null)
	var c := bt.congratulations()
	var banner := func() -> bool:
		return bt.tasks.any(func(t: BattleText.Task) -> bool: return t is BattleText.Banner and t.parent == c and not t.dead)
	for _i in 35:
		bt.step()
	check(not banner.call() and c.letters != null and not c.letters.dead, "the letters first, no banner for 35 frames")
	bt.step()
	check(banner.call(), "the banner on frame 36")
	check(bt.take_sounds().filter(func(s: Vector3i) -> bool: return s.x == BattleText.SOUND_NARRATOR).is_empty(),
			"the letters say nothing (kind -1)")
	for _i in 264:
		bt.step()
	check(not c.dead and c.letters.owner.v == 1, "it stands 264 frames past the banner")
	for _i in 3:
		bt.step()
	check(c.dead, "then it ends")
	bt.clear()
