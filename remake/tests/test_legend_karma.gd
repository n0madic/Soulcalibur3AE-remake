extends SceneTree
## Tests of remake/engine/legend_karma.gd (KARMANBO, the Legend bout's bonus texts and combo bonus, docs/06 section 12).
##
##   godot --headless --path remake --script res://tests/test_legend_karma.gd
##   SC3_KARMA_CAPTURE=<absolute path of work/captures/legend_karma2.json> godot ... (tools/legend_capture.py capture --karma)
##
## Without data: the combo bonus, the queue and its rows, a text's place, side and value, its easing, fade and end, the lock and
## the round's reset.  With the capture, KARMANBO steps every frame on the captured globals and the previous frame's statistics
## words (the task runs at the head of the tick) and its MsgMan words, text tasks and row-9 counter must equal the game's: the
## sides come from the capture (the camera's eye is not captured), and so do the Japanese names' widths (the captured board's
## second engine measures them proportionally, which the port, English only, does not): a new text's width from its start,
## so the places compare within POSITION_SLACK.  The texts compare in the order of their words (the capture lists the tasks
## by address).  A poll can come before the feet task's update, which shows the last frame's edge words again: a bit newly set
## two frames running (it cannot be) is read as none the second time.  Two updates can also fall between two polls (the first
## poll before its frame's update, the next after its own): the event word then changes with no edge words, and the update that
## changed it, the one this frame's task read, is rebuilt from the two event words (`_unseen_update`).

const P1 := MotionVM.P1
const G_PHASE := 4                        # the capture's globals (tools/legend_capture.py decode_g)
const G_TIME := 5
const G_LOCK := 6
const G_HUMAN := 7
const G_WINNER := 8
const G_BATTLE := 3
const RUN_ROW9 := 0x98                    # the run block 0x540998: battle n's row 9 at RUN_ROW9 + 0x48 n (DAT_00540a30 + 0x48 n)
const RUN_ENTRIES := 0x90                 # ... the battles' entries (0x540a28 + n)
const RUN_ROWS := 0xbc                    # ... battle n's 18 soul-point rows at RUN_ROWS + 0x48 (n - 1) (0x540a54)
const ROW_BYTES := 0x48
const UNCAPTURED_ROWS := [0, 1, 2, 13]    # from the time, the life and the round's end: not in a capture without `score`
const TEXTS_LEAST := {"legend_karma2.json": 11, "legend_ends1.json": 6, "legend_player2.json": 14}   # bonus texts a capture shows at least
const FIGHTERS := [0x3dd380, 0x3fb500]    # tools/legend_capture.py FIGHTERS: the score's human fighter is one of them
const POSITION_SLACK := 0.001             # px: the Japanese width read back from a start's single-precision place
const FIGHT_PHASES := [2, 3]
const MAX_UPDATES := 4                    # a longer step of the phase time is a cut, not a lag
const SHOW := 4                           # differences printed per kind

var failures := 0
var want_ordered := 0                     # the capture run's eye: FUN_0022c5b0's result for the next new text
var wide_width := 0.0                     # ... and the width of its name


func _initialize() -> void:
	_combo()
	_queue()
	_texts()
	_unseen()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


func _combo() -> void:
	for c in [[30, 2, 16], [100, 4, 71], [100, 12, 77], [3, 3, 6], [200, 2, 101]]:
		var p := LegendKarma.combo_points(c[0], c[1])
		check(p == c[2], "combo %d damage, %d hits: %d (got %d)" % [c[0], c[1], c[2], p])


## A bare bout's memory with the task watching side `human`'s fighter.
func _setup(human := 0) -> Array:
	var b := BoutHarness.new_bout()
	var k := LegendKarma.new(MotionVM.P2 if human == 1 else P1)
	k.eye = func() -> Vector3: return Vector3(0, 0, 1.0 if want_ordered else -1.0)
	b.m.wf(P1 + BoutCamera.F_BODY, 1.0)        # P1 at (1, 0), P2 at (0, 0): ordered when the eye's z is above 0
	b.m.wf(P1 + BoutCamera.F_BODY + 8, 0.0)
	b.m.wf(MotionVM.P2 + BoutCamera.F_BODY, 0.0)
	b.m.wf(MotionVM.P2 + BoutCamera.F_BODY + 8, 0.0)
	b.m.w8(MotionVM.g(RoundFlow.G_HUMAN_SIDE), human)
	return [b, k]


func _phase(b: Bout, phase: int, time: int) -> void:
	b.m.w32(MotionVM.g(MotionVM.G_PHASE), phase)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), time)


func _queue() -> void:
	var s := _setup()
	var k: LegendKarma = s[1]
	for n in 10:
		k._enqueue(1)
	check(k.count == 8 and k.row == 1, "eight messages kept, the row moving on past them (%d, row %d)" % [k.count, k.row])
	check(k.queue[0].y == 154.0 and k.queue[1].y == 198.0 and k.queue[2].y == 242.0 and k.queue[3].y == 154.0,
			"the rows 154 / 198 / 242 in turn")
	(s[0] as Bout).dispose()


func _texts() -> void:
	var s := _setup()
	var b: Bout = s[0]
	var k: LegendKarma = s[1]
	k.measure = func(t: String, sc: Vector2) -> float: return LegendKarma.pitch_width(t.length(), 14.0, sc.x)
	_phase(b, 2, 5)
	b.m.w32(P1 + BattleStats.EVENTS_ON, 0x80)     # first attack
	want_ordered = 0                          # the human's side 0, P2 first: the same side
	k.step(b.vm)
	b.m.w32(P1 + BattleStats.EVENTS_ON, 0)
	var t: Dictionary = k.texts[0]
	check(k.texts.size() == 1 and t.kind == 7 and t.value == 3000 and t.side == 0 and t.timer == 59 and t.messages == 1,
			"First Attack out the same tick (%s)" % t)
	# "First Attack Bonus" 18 x 9.8 = 176.4, "3000" 39.2: the start 460 - 88.2, the targets 60 right, one ease step
	check(absf(t.x - (371.8 * 4 + 431.8) * 0.2) < 0.001 and absf(t.value_x - (371.8 * 6 + 569.0) / 7.0) < 0.001
			and t.y == 144.0, "its place (%f %f %f)" % [t.x, t.value_x, t.y])
	b.m.w32(P1 + BattleStats.EVENTS_ON, 0x800)    # ukemi: the other side
	k.step(b.vm)
	b.m.w32(P1 + BattleStats.EVENTS_ON, 0)
	for n in LegendKarma.GAP:
		k.step(b.vm)
	check(k.texts.size() == 2 and k.texts[1].kind == 8 and k.texts[1].side == 1 and k.texts[1].y == 188.0
			and k.texts[1].value == 200, "the second text after the gap, on the other side")
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 0xc)
	var held: Dictionary = k.texts[1].duplicate()
	k.step(b.vm)
	check(k.texts[1] == held, "the lock holds the texts")
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 0)
	# an ended combo (its bit newly cleared), and the rising Counter Hit value from the battle's record
	b.set_battle(3)
	b.m.w32(P1 + BattleStats.RECORDS + BattleStats.RECORD_SIZE * 3 + 0x44, 3)
	b.m.w32(P1 + BattleStats.EVENTS_ON, 0x10)
	b.m.w32(P1 + BattleStats.EVENTS_OFF, BattleStats.E_COMBO)
	b.m.w32(P1 + BattleStats.COMBO_HITS, 4)
	b.m.wf(P1 + BattleStats.COMBO_DAMAGE, 100.0)
	k.step(b.vm)
	b.m.w32(P1 + BattleStats.EVENTS_ON, 0)
	b.m.w32(P1 + BattleStats.EVENTS_OFF, 0)
	check(k.counter == 7100, "the combo bonus 71 hundred on the counter (%d)" % k.counter)
	for n in 2 * LegendKarma.GAP:
		k.step(b.vm)
	check(k.texts.size() >= 1 and k.texts.any(func(d: Dictionary) -> bool: return d.kind == 1 and d.value == 500),
			"Counter Hit's third event: 500")
	check(k.texts.any(func(d: Dictionary) -> bool: return d.kind == LegendKarma.COMBO and d.value == 7100),
			"the combo's text with its value")
	var first: Array = k.texts.filter(func(d: Dictionary) -> bool: return d.kind == 7)
	check(first.is_empty() or first[0].fading, "the first text fades once two newer ones' messages came")
	for n in 100:
		k.step(b.vm)
	check(k.texts.is_empty(), "the faded texts' tasks go")
	_phase(b, 1, 0)
	k.step(b.vm)
	check(k.counter == 0 and k.row == 0, "a round's phase-1 frame 0 clears the counter and the row")
	# regression: a combo value past 0x7fff shows as the message's signed halfword, the counter keeps the whole value
	_phase(b, 3, 4)
	b.m.w32(P1 + BattleStats.EVENTS_ON, BattleStats.E_RESTART)
	b.m.w32(P1 + BattleStats.PREV_HITS, 3)
	b.m.wf(P1 + BattleStats.PREV_DAMAGE, 600.0)
	k.delay = 0
	k.step(b.vm)
	check(k.counter == 40400 and k.texts[-1].value == 40400 - 0x10000, "the s16 value (%d, %s)" % [k.counter, k.texts])
	b.dispose()


## Regression (legend_karma2.json battle 5): a combo's end between two polls, the event word 0x280 -> 0x80 with no edge words,
## is rebuilt as the edge 0x200 cleared; words whose edges explain the change, or whose own edges are set, are left alone.
func _unseen() -> void:
	var head := BattleStats.RECORDS - BattleStats.BASE
	var at := BattleStats.EVENTS - BattleStats.BASE
	var last := PackedByteArray()
	last.resize(head)
	last.encode_u32(at, 0x280)
	var next := last.duplicate()
	next.encode_u32(at, 0x80)
	var got := _unseen_update(last, next)
	check(got.size() == head and got.decode_u32(at + 4) == 0 and got.decode_u32(at + 8) == BattleStats.E_COMBO,
			"an unseen combo end rebuilt as the bit 0x200 cleared")
	next.encode_u32(at + 8, BattleStats.E_COMBO)
	check(_unseen_update(last, next).is_empty(), "the captured edge explains the change")
	next.encode_u32(at + 8, 0)
	next.encode_u32(at + 4, 0x100)
	check(_unseen_update(last, next).is_empty(), "edges that contradict the event word leave the update between unknown")
	next.encode_u32(at + 4, 0)
	# battle 3 of the capture of 2026-12-23: 0x80, then 0x280 with 0x110 newly cleared: a counter hit came and went unseen
	last.encode_u32(at, 0x80)
	next.encode_u32(at, 0x280)
	next.encode_u32(at + 8, 0x110)
	got = _unseen_update(last, next)
	check(got.size() == head and got.decode_u32(at) == 0x390 and got.decode_u32(at + 4) == 0x310 and got.decode_u32(at + 8) == 0,
			"a hit's bits that came and went between two polls are rebuilt from the cleared edge")
	next = last.duplicate()
	check(_unseen_update(last, last).is_empty() and _unseen_update(PackedByteArray(), next).is_empty(), "no change, no words")


# ---------------------------------------------------------------- the capture

func _capture() -> void:
	var path := OS.get_environment("SC3_KARMA_CAPTURE")
	if path == "":
		print("capture check skipped (SC3_KARMA_CAPTURE not set)")
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(data is Array and not (data as Array).is_empty(), "the capture %s loads" % path)
	if not data is Array:
		return
	var tb := TextBank.shared()
	check(tb.ok and SysFont.shared().ok, "the text bank and the system font in the viewer assets (make import)")
	var english := tb.english
	tb.english = false                        # the captured board shows Japanese
	_replay(data)
	_soul_points(data)
	tb.english = english


## The capture's state words of the port's MsgMan: head, count, delay, row and the live entries.
func _manager(k: LegendKarma) -> Array:
	var live := []
	for n in k.count:
		var e: Dictionary = k.queue[(k.head + n) % LegendKarma.QUEUE]
		live.append([e.kind, e.value, e.y])
	return [k.head, k.count, k.delay, k.row, live]


static func _game_manager(s: Array) -> Array:
	var live := []
	for n in int(s[1]):
		var e: Array = s[4][(int(s[0]) + n) % LegendKarma.QUEUE]
		live.append([int(e[0]), int(e[1]), float(e[2])])
	return [int(s[0]), int(s[1]), int(s[2]), int(s[3]), live]


static func _port_texts(k: LegendKarma) -> Array:
	var out := []
	for t in k.texts:
		var bytes := []
		for i in (t.name as String).length():
			var c: int = (t.name as String).unicode_at(i)
			if c >= TextBank.CODE_BASE:
				bytes.append_array([(c - TextBank.CODE_BASE) >> 8, (c - TextBank.CODE_BASE) & 0xff])
			else:
				bytes.append(c)
		var cut := bytes.find(0)
		out.append([t.messages, t.kind, t.value, t.timer, EeMem.f(t.x), EeMem.f(t.y), EeMem.f(t.to), EeMem.f(t.value_x),
			EeMem.f(t.value_to), int(t.fading), EeMem.f(t.alpha), EeMem.f(t.scale), t.side,
			bytes if cut < 0 else bytes.slice(0, cut)])
	return out


static func _game_texts(s: Array) -> Array:
	var out := []
	for t in s:
		var name := []
		for i in (t[14] as String).length():
			name.append((t[14] as String).unicode_at(i))
		var row := [int(t[1]), int(t[2]), int(t[3]), int(t[4])]
		for i in range(5, 10):
			row.append(float(t[i]))
		row.append_array([int(t[10]), float(t[11]), float(t[12]), int(t[13]), name])
		out.append(row)
	return out


func _replay(frames: Array) -> void:
	var humans := {}
	for f in frames:
		if f.has("msgman"):                     # a Legend fight, not an attract bout
			humans[int(f.g[G_HUMAN])] = true
	check(humans.size() == 1, "one human side in the whole run (%s)" % [humans.keys()])
	var s := _setup(1 if humans.has(1) else 0)
	var b: Bout = s[0]
	var k: LegendKarma = s[1]
	k.measure = func(t: String, sc: Vector2) -> float:
		return wide_width if TextBank.wide(t) else LegendKarma.pitch_width(t.length(), 14.0, sc.x)
	var stats := PackedByteArray()
	var last_edges := 0
	var repeated := 0
	var rebuilt := 0
	var run := PackedByteArray()
	var known := {}                             # the game's text tasks seen last frame (their addresses)
	var on := false
	var compared := 0
	var stale := 0
	var off := {"manager": 0, "texts": 0, "counter": 0}
	var shown := {"manager": 0, "texts": 0, "counter": 0}
	var texts_seen := 0
	var counted := 0
	var prev_frame := -1
	var gaps := 0
	var missed := 0
	var idle := 0
	var last_g := []
	for i in frames.size():
		var f: Dictionary = frames[i]
		if f.has("run"):
			run = (f.run as String).hex_decode()
		var g: Array = f.g
		var managers: Array = f.get("msgman", []).filter(func(v) -> bool: return v != null)
		var lists: Array = f.get("texts", []).filter(func(v) -> bool: return v != null)
		if not managers.is_empty() and not lists.is_empty():
			if not on:                          # the task's first frame: its init
				on = true
				prev_frame = int(f.frame) - 1
			if int(f.frame) != prev_frame + 1:
				gaps += 1
			prev_frame = int(f.frame)
			var game_list: Array = lists[-1]
			for t in game_list:
				if not known.has(int(t[0])):    # a new text: its side by the captured eye
					var flip: int = int(int(t[2]) >= LegendKarma.OPPONENT_KINDS)
					var human: int = int(g[G_HUMAN])
					var side := int(t[13])
					want_ordered = human if side ^ flip == 0 else 1 - human
					var start := float(t[7]) - (LegendKarma.SLIDE if side == 0 else -LegendKarma.SLIDE)
					wide_width = 2.0 * (LegendKarma.SIDE_X[side] - start)
					texts_seen += 1
			var read := stats.duplicate()
			var older := PackedByteArray()      # the words of an update before `read`'s
			if f.has("stats"):
				var unseen := _unseen_update(stats, (f.stats as String).hex_decode())
				if not unseen.is_empty():
					older = stats
					read = unseen
					rebuilt += 1
			var at_edges := BattleStats.EVENTS_ON - BattleStats.BASE
			var edges := read.decode_u32(at_edges) if read.size() > at_edges else 0
			if edges != 0 and edges == last_edges:
				read.encode_u32(at_edges, 0)
				repeated += 1
			last_edges = edges
			var before_m := _manager(k)
			var before_t := _port_texts(k)
			b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), int(g[G_LOCK]))
			b.m.w8(MotionVM.g(RoundFlow.G_HUMAN_SIDE), int(g[G_HUMAN]))
			b.set_battle(int(g[G_BATTLE]))
			var runs := _updates(last_g, g)
			missed += maxi(runs - 1, 0)
			idle += int(runs == 0)
			for n in range(runs - 1, -1, -1):   # each update on the words of the one before it
				var words := read
				if n > 0 and not older.is_empty():
					words = older if n == runs - 1 else _without_edges(older)
				elif n < runs - 1 and older.is_empty():
					words = _without_edges(read)
				_phase(b, int(g[G_PHASE]), int(g[G_TIME]) - n)
				_write_stats(b, k.fighter, words, int(g[G_BATTLE]))
				k.step(b.vm)
			last_g = g
			compared += 1
			var game_m := _game_manager(managers[-1])
			var game_t := _game_texts(game_list)
			game_t.sort_custom(_before)
			known = {}
			for t in game_list:
				known[int(t[0])] = true
			var late := false
			var port_t := _port_texts(k)
			port_t.sort_custom(_before)
			before_t.sort_custom(_before)
			for pair in [["manager", _manager(k), game_m, before_m], ["texts", port_t, game_t, before_t]]:
				if runs == 0:
					break                       # no update by the phase time, but the polls may have read across one
				if not _same(pair[1], pair[2]):
					if _same(pair[2], pair[3]):
						late = true             # every poll of the frame came before the task's update
					else:
						off[pair[0]] += 1
						if shown[pair[0]] < SHOW:
							shown[pair[0]] += 1
							printerr("frame %d (battle %d phase %d time %d) %s:\n  port %s\n  game %s" %
									[int(f.frame), int(g[G_BATTLE]), int(g[G_PHASE]), int(g[G_TIME]), pair[0], pair[1], pair[2]])
			stale += int(late)
			if runs > 0 and not _same(_manager(k), game_m):
				_resync(k, managers[-1])            # one difference counted once
			var phase := int(g[G_PHASE])
			var at := RUN_ROW9 + ROW_BYTES * int(g[G_BATTLE])
			if (phase == 2 or phase == 3 or phase == 5) and run.size() >= at + 4:
				var counter := run.decode_s32(at)
				counted = maxi(counted, counter)
				if counter != k.counter and not late:
					off.counter += 1
					if shown.counter < SHOW:
						shown.counter += 1
						printerr("frame %d counter: port %d, game %d" % [int(f.frame), k.counter, counter])
		if f.has("stats"):
			stats = (f.stats as String).hex_decode()
	print(("karma capture: %d frames, %d texts, %d gaps, %d read before the update, %d edge words read twice, "
			+ "%d updates between two polls rebuilt, %d more stepped without words, %d frames without an update, the largest "
			+ "counter %d; off %s") % [compared, texts_seen, gaps, stale, repeated, rebuilt, missed, idle, counted, off])
	var least := int(TEXTS_LEAST.get(OS.get_environment("SC3_KARMA_CAPTURE").get_file(), 1))
	check(compared > 1000 and texts_seen >= least and counted > 0,
			"the capture holds Legend fights with bonuses (%d texts, at least %d)" % [texts_seen, least])
	check(off.manager == 0 and off.texts == 0 and off.counter == 0, "KARMANBO equals the game")
	b.dispose()


## The game's updates between two captured frames by the phase time, which each tick of a fight moves by one: 0 when the frame
## counter (a VSync's) moved alone, 2 and more where the polls missed a tick; 1 where the phase time does not tell.
static func _updates(a: Array, b: Array) -> int:
	if a.is_empty() or int(a[G_PHASE]) != int(b[G_PHASE]) or int(a[G_BATTLE]) != int(b[G_BATTLE]) or not int(b[G_PHASE]) in FIGHT_PHASES:
		return 1
	var n := int(b[G_TIME]) - int(a[G_TIME])
	return n if n >= 0 and n <= MAX_UPDATES else 1


## The statistics words with the event edges cleared, as an update after the one that raised them reads them.
static func _without_edges(stats: PackedByteArray) -> PackedByteArray:
	var out := stats.duplicate()
	for at in [BattleStats.EVENTS_ON - BattleStats.BASE, BattleStats.EVENTS_OFF - BattleStats.BASE]:
		if out.size() >= at + 4:
			out.encode_u32(at, 0)
	return out


## The rows of every battle the capture saw scored, from the last statistics words of that battle at the first frame the game's
## rows hold more than the combo counter (row 9, compared in _replay).  FUN_00301740's other inputs (the won test, the round
## result, the clock, the human's life scale and life) come from that frame's globals and `score`; a capture without `score`
## (legend_karma1.json) reads a win from row 10 and a ring-out from row 13 and leaves rows 0 .. 2 and 13 out.
func _soul_points(frames: Array) -> void:
	var words := {}                             # battle -> its last statistics words
	var scored := {}
	var counted := 0
	var table := PackedByteArray()              # the last Legend table read before the frame
	var score := []                             # the last poll's tools/legend_capture.py decode_score
	for f in frames:
		if f.has("score"):
			score = f.score
		if f.has("stats"):
			words[int(f.g[G_BATTLE])] = (f.stats as String).hex_decode()
		if f.has("table"):
			table = (f.table as String).hex_decode()
		if not f.has("run"):
			continue
		var block := (f.run as String).hex_decode()
		for n in range(1, LegendRun.BATTLES + 1):
			var at := RUN_ROWS + ROW_BYTES * (n - 1)
			if scored.has(n) or not words.has(n) or block.size() < at + ROW_BYTES:
				continue
			var game := block.slice(at, at + ROW_BYTES).to_int32_array()
			var written := false
			for i in game.size():
				written = written or (i != LegendRun.ROW_COMBO and game[i] != 0)
			if not written:
				continue
			scored[n] = true
			var head := BattleStats.RECORDS - BattleStats.BASE
			var stats := PackedByteArray()
			stats.resize(head + BattleStats.RECORD_SIZE * (n + 1))
			var captured: PackedByteArray = words[n]
			for i in captured.size():
				stats[i if i < head else head + BattleStats.RECORD_SIZE * n + i - head] = captured[i]
			var run := LegendRun.new(LegendTable.new(), GameRng.new())
			run.start(1, 0, 2, false)
			run.battle = n
			run.entries[n] = block[RUN_ENTRIES + n]     # a record battle scores by its record's Lv
			if not table.is_empty():
				check(run.table.from_bytes(table), "battle %d: the captured Legend table reads" % n)
			var bout := {"karma": game[LegendRun.ROW_COMBO], "run": {"stats": stats}}
			var won := game[10] != 0
			var skip := UNCAPTURED_ROWS
			if not score.is_empty():
				var g: Array = f.g
				var k := FIGHTERS.find(int(score[2]))
				check(k >= 0, "battle %d: the human fighter 0x%x is a fighter" % [n, int(score[2])])
				won = int(g[G_HUMAN]) == int(g[G_WINNER])
				bout.merge({"end": int(score[0]), "time": int(score[1]), "life_scale": float(score[3 + 2 * maxi(k, 0)]),
						"life": float(score[4 + 2 * maxi(k, 0)])})
				skip = []
				print("soul points, battle %d: won %s, result %d, clock %d, life scale %s, life %s" % [n, won, bout.end, bout.time,
						bout.life_scale, bout.life])
			else:
				bout["end"] = LegendRun.END_RING_OUT if game[13] == LegendRun.BONUS else 0
			var port := run.score(won, bout)
			for i in game.size():
				if i in skip or i == LegendRun.ROW_COMBO:
					continue
				counted += int(i != 10 and game[i] != 0)
				check(port[i] == game[i], "battle %d soul-point row %d: port %d, game %d" % [n, i, port[i], game[i]])
			print("soul points, battle %d (frame %d): port %s\n  game %s" % [n, int(f.frame), port, game])
	check(scored.size() >= 2 and counted > 0, "the capture holds scored battles with counted rows (%d, %d)" % [scored.size(), counted])


static func _before(a: Array, b: Array) -> bool:
	for i in 4:
		if a[i] != b[i]:
			return a[i] < b[i]
	return false


static func _resync(k: LegendKarma, s: Array) -> void:
	k.head = int(s[0])
	k.count = int(s[1])
	k.delay = int(s[2])
	k.row = int(s[3])
	for n in LegendKarma.QUEUE:
		k.queue[n] = {"kind": int(s[4][n][0]), "value": int(s[4][n][1]), "y": float(s[4][n][2])}


## The update no poll saw between the captured words `last` and `next`: the edge words lead back from `next`'s event word to the
## one of the update before it (its new bits off, its cleared ones on); where that is not `last`'s, a second update lies between,
## whose words (which this frame's task read) are `next`'s (the combo words change only on damage, which a running combo's bit
## would show) with the edges from `last` to it.  Empty when `next`'s own edges explain the change or contradict its word.
static func _unseen_update(last: PackedByteArray, next: PackedByteArray) -> PackedByteArray:
	var at := BattleStats.EVENTS - BattleStats.BASE
	var on_at := BattleStats.EVENTS_ON - BattleStats.BASE
	var off_at := BattleStats.EVENTS_OFF - BattleStats.BASE
	if last.size() < off_at + 4 or next.size() < off_at + 4:
		return PackedByteArray()
	var was := last.decode_u32(at)
	var now := next.decode_u32(at)
	var on := next.decode_u32(on_at)
	var gone := next.decode_u32(off_at)
	var middle := (now & ~on) | gone
	if middle == was or now & on != on or now & gone != 0:
		return PackedByteArray()
	var out := next.duplicate()
	out.encode_u32(at, middle)
	out.encode_u32(on_at, middle & ~was)
	out.encode_u32(off_at, was & ~middle)
	return out


## Equal values, floats within POSITION_SLACK.
static func _same(a: Variant, b: Variant) -> bool:
	if a is Array and b is Array:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in (a as Array).size():
			if not _same(a[i], b[i]):
				return false
		return true
	if a is float or b is float:
		return absf(float(a) - float(b)) <= POSITION_SLACK
	return a == b


## The captured statistics words (the frame words and the battle's record) into the human fighter `f`.
func _write_stats(b: Bout, f: int, stats: PackedByteArray, battle: int) -> void:
	var head := BattleStats.RECORDS - BattleStats.BASE
	for i in range(0, stats.size(), 4):
		var at := BattleStats.BASE + i if i < head else BattleStats.RECORDS + BattleStats.RECORD_SIZE * battle + i - head
		b.m.w32(f + at, stats.decode_u32(i))
