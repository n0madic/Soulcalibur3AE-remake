extends SceneTree
## The Legend mode's screens against the game, frame by frame (opt-in, docs/05 4.6):
##
##   SC3_LEGEND_SCREENS_CAPTURE=<absolute path of work/captures/legend_screens1.json> \
##     godot --headless --path remake --script res://tests/test_legend_screens.gd
##
## (legend_screens1.json: battles 1 .. 3, no change screen; legend_screens2.json: battles 1 .. 8, battle 5's record beaten
## (strengthen), battle 8 lost to its record (power-up); legend_player2.json: battles 1 .. 4 of player 2, the human on side 1.)
##
## The capture (tools/legend_capture.py) holds per frame the battle globals and, for the load's intro (LegendLoad), the help
## window (LoadHelp), BATTLE RESULT (LegendResult) and its change screen (LegendChange), every state the frame's polls saw
## (before, inside or after the task's update).  Each screen starts at the frame its task appears, from the run the capture read
## last (LegendRun: the run block, the Legend table, the rank / target / answer bytes, the bouts' results from the winner and the
## human side; the result's from its RESULT_RUN_AT-th frame: the bout's rows are written as it is made, the EXP moves from its
## state 2); the port steps once a frame whose globals (profile,
## load counter, phase, phase time) moved and not on a lag frame (the vsync count ran, the logic did not); across frames the
## capture missed, the logic frames the counter or the phase time moved by.  The game's logic can end after the next vsync (a
## heavy frame), so the port's state after a step must be among the states of its frame or the frames beside it; the port's task
## dies where the game's does (one frame either way).  The load counter can move by 2 in a logic frame (the main loop's frame
## skip); the counts that step by one an update are not affected.  In profile 1 the logic can run twice in a vsync: the steps
## follow the counter there.  A frame whose polls all came before its update (each the previous frame's last record) is not
## compared; the battle's first frame can hold two updates (its counter at 0 already).  BATTLE RESULT stops at its end state: the
## game's task lives on under the dim (FUN_001a60c8 skips its update).  The BGM's stream (FUN_00277998(0), phase 5's victory
## jingle) is the capture's: idle from the first frame
## RankKaBa's +0x78 reads 1 (the jingle 0x14a: 7 frames of preparation and 267.5 of sound).  The pads are idle on these screens.
## A read of the load's globals between the counter's step and the phase time's (the time 0, else -1) counts as the counter's next
## (`_counter`).
## The run's summary (LegendSummary, RankKarm) and what it makes, NameEntr (LegendNameEntry) and the ranking name entry
## (NameEntry), run in scene 0x36, where those globals stand: they step by the summary's own timer and the entry's frame count, and
## take the capture's presses (`pads`, each in the frame the game's record shows it act in).  A thrown key's speed is random:
## it is taken from the capture's first frame of the flight.  legend_player2_weaken.json: battle 8's record weakened, the
## ranking entry typed; legend_player2_full.json: the registration, the name entry's time run out; legend_names1.json: the name
## entry typed, Start's cuts.  A press reaches the tasks that read the pad while the tool holds it there: it is given to the port's
## when the game's record shows that it acted (`_acted`).
## Without the variable the test passes untouched.

const RUN_RECORD := 0                      # the run block 0x540998: the run record
const RUN_GENERATED := 0x78                # 0x540a10: the generated opponent
const RUN_POOL := 0x88                     # 0x540a20
const RUN_COURSE := 0x8a                   # 0x540a22
const RUN_SAVED := 0x28                    # 0x5409c0: the run record at the battle's start
const RUN_SAVED_TABLE := 0x50              # 0x5409e8: a record battle's table record at its start
const RUN_ENTRIES := 0x90                  # 0x540a28 (+ battle; byte 0 the flags)
const RUN_VARIANTS := 0x98                 # 0x540a30
const RUN_TYPES := 0xa0                    # 0x540a38
const RUN_ROWS := 0xbc                     # 0x540a54: BATTLES x ROWS words
const ROW_BYTES := 0x48
const PROFILE_BATTLE := 1                  # the memory profile DAT_00419702 of the battle (2: its load)
const G_PROFILE := 0
const G_COUNTER := 1
const G_MODE := 2
const G_BATTLE := 3
const G_PHASE := 4
const G_TIME := 5
const G_LOCK := 6
const G_HUMAN := 7
const G_WINNER := 8
const L_RANK := 0                          # the Legend bytes 0x41a1f0: the rank, the target, the answer
const L_TARGET := 1
const L_ANSWER := 2
const R_IDLE := 6                          # the result tuple's +0x78
const RESULT_RUN_AT := 10
const PHASE_VICTORY := 5
const PROFILE_LOAD := 2
const HELD_ONLY := 0x10000                 # in a frame's `pads`: the held word alone
const S_STATE := 0                         # the summary tuple: the state, the timer
const S_TIMER := 1
const E_KEY := 9                           # the name entry tuple's key under the cursor: the character, home, place, speed, pulse, flight, hits
const N_MASK := 0                          # the ranking entry tuple: the mask, two floats, then the words +0x5214 .. and the name
const N_PLACE := 3
const N_FIGHTER := 4
const N_STATE := 5
const N_FRAME := 6
const N_COUNT := 8
const N_UNKNOWN := 13                      # +0x523c
const AHEAD := 3                           # the most steps past the frames gone by that an alignment tries
const ROWS_TIME := 49                     # the result's timer after its first update
const SHOW := 4                            # the differences printed per screen

var failures := 0
var frames: Array = []


func _initialize() -> void:
	var path := OS.get_environment("SC3_LEGEND_SCREENS_CAPTURE")
	if path == "":
		print("OK (SC3_LEGEND_SCREENS_CAPTURE not set: skipped)")
		quit(0)
		return
	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text)
	if not data is Array or data.is_empty():
		check(false, "the capture %s reads" % path)
		quit(1)
		return
	frames = data
	var counts := {"load": 0, "help": 0, "result": 0, "summary": 0, "rank_in": 0}
	for i in frames.size():
		_rank_in(i, counts)
		for kind in counts:
			if kind == "rank_in":
				continue
			if not frames[i].get(kind, []).is_empty() and (i == 0 or frames[i - 1].get(kind, []).is_empty()):
				counts[kind] += 1
				match kind:
					"load":
						_load(i)
					"help":
						_help(i)
					"result":
						_result(i)
					"summary":
						_summary(i)
	check(counts.load > 0 and counts.help > 0 and counts.result > 0, "the capture holds each screen (%s)" % counts)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## The logic frames the game ran from the frame `i - 1` to `i`: 0 when its globals did not move (a lag frame); in the battle's
## profile 1 the counter's step (the main loop runs the logic twice in a vsync to catch up: the counter, the phase time and the
## tasks all move by 2); else 1 from the frame before, the load counter's or the phase time's step when the capture missed frames
## in between (the load's counter can step by 2 in one logic frame, its tasks by 1).
func _steps(i: int) -> int:
	if i == 0:
		return 1
	var a: Array = frames[i - 1].g
	var b: Array = frames[i].g
	var moved := _counter(a) != _counter(b)
	for k in [G_PROFILE, G_PHASE, G_TIME]:
		moved = moved or a[k] != b[k] and not (k == G_TIME and _loading(a) and _loading(b))
	if not moved:
		return 0
	if a[G_PROFILE] == PROFILE_BATTLE and b[G_PROFILE] == PROFILE_BATTLE and a[G_COUNTER] >= 0 and b[G_COUNTER] > a[G_COUNTER]:
		return int(b[G_COUNTER] - a[G_COUNTER])
	if a[G_PROFILE] != PROFILE_BATTLE and b[G_PROFILE] == PROFILE_BATTLE and b[G_COUNTER] >= 0:
		return int(b[G_COUNTER]) + 2                   # the battle's counter starts at -1
	if int(frames[i].frame) - int(frames[i - 1].frame) == 1:
		return 1
	if a[G_PROFILE] == b[G_PROFILE] and a[G_COUNTER] >= 0 and b[G_COUNTER] > a[G_COUNTER]:
		return _counter(b) - _counter(a)
	if a[G_PHASE] == b[G_PHASE] and a[G_TIME] >= 0 and b[G_TIME] > a[G_TIME]:
		return int(b[G_TIME] - a[G_TIME])
	return 1


## Whether the globals `g` are a battle load's.
func _loading(g: Array) -> bool:
	return g[G_PROFILE] == PROFILE_LOAD and g[G_PHASE] == 0


## The load counter of `g`, the next one for a read inside the update (the phase time 0: set to -1 further on).
func _counter(g: Array) -> int:
	return int(g[G_COUNTER]) + (1 if _loading(g) and g[G_TIME] == 0 and g[G_COUNTER] >= 0 else 0)


## The value of `key` the capture read last at or before the frame `i` (a run block, the table, the Legend bytes), null none.
func _last(i: int, key: String) -> Variant:
	for j in range(i, -1, -1):
		if frames[j].has(key):
			return frames[j][key]
	return null


## The run (LegendRun) the capture read last at or before the frame `i`: the run block, the Legend table and bytes when the
## capture holds them, the bouts' results (a battle's winner, set at its K.O., against the human side).
func _run_at(i: int) -> LegendRun:
	var r := LegendRun.new(LegendTable.new(), GameRng.new())
	r.battle = int(frames[i].g[G_BATTLE])
	var tb = _last(i, "table")
	if tb != null:
		check(r.table.from_bytes(str(tb).hex_decode()), "the table at frame %d reads" % frames[i].frame)
	var lb = _last(i, "legend")
	if lb != null:
		r.rank = int(lb[L_RANK])
		r.target = int(lb[L_TARGET])
		r.answer = int(lb[L_ANSWER])
	var won := {}
	for j in i + 1:
		var g: Array = frames[j].g
		if int(g[G_WINNER]) >= 0:
			won[int(g[G_BATTLE])] = int(g[G_WINNER]) == int(g[G_HUMAN])
	for k in range(1, r.battle + 1):
		if won.has(k):
			r.results.append(won[k])
	var hb = _last(i, "run")
	if hb == null:
		return r
	var b := str(hb).hex_decode()
	r.record = LegendTable.record_from(b, RUN_RECORD)
	r.saved_record = LegendTable.record_from(b, RUN_SAVED)
	r.generated = LegendTable.record_from(b, RUN_GENERATED)
	r.pool = b[RUN_POOL]
	r.course = b[RUN_COURSE]
	r.entries = b.slice(RUN_ENTRIES, RUN_ENTRIES + LegendRun.BATTLES + 1)
	r.variants = b.slice(RUN_VARIANTS, RUN_VARIANTS + LegendRun.BATTLES + 1)
	r.types = b.slice(RUN_TYPES, RUN_TYPES + LegendRun.BATTLES + 1)
	r.flags = r.entries[0]
	r.rows = []
	for k in LegendRun.BATTLES:
		var row := PackedInt32Array()
		for j in LegendRun.ROWS:
			row.append(b.decode_s32(RUN_ROWS + ROW_BYTES * k + 4 * j))
		r.rows.append(row)
	return r


## The load's intro: its levels and stats from the run (LegendFlow.hud_panel), state 2 after its first update, its death once
## the profile leaves 2.
func _load(i0: int) -> void:
	var run := _run_at(i0)
	var o := run.opponent_record()
	var ld := LegendLoad.of_human(int(frames[i0].g[G_HUMAN]), [run.level(), int(o.get("lv", 1))],
			[run.record.stats, o.get("stats", PackedByteArray())])
	var bad := 0
	var n := 0
	for i in range(i0, frames.size()):
		var f: Dictionary = frames[i]
		for _k in 1 if i == i0 else _steps(i):
			ld.step(int(f.g[G_PROFILE]))
		if ld.dead:
			check(_gone(i, "load"), "battle %d: the intro dies at frame %d as the game's" % [f.g[G_BATTLE], f.frame])
			break
		var t: Array = [ld.state, ld.levels[0], ld.levels[1]]
		for s in 2:
			for v in ld.stats[s]:
				t.append(v)
		n += 1
		if not _near(t, i, "load"):
			bad += 1
			if bad <= SHOW:
				print("  load frame %d: port %s, game %s" % [f.frame, t, f.load])
	check(bad == 0 and n > 0, "battle %d: the intro's state, levels and stats as the game's (%d frames, %d off)"
			% [frames[i0].g[G_BATTLE], n, bad])


## The help window: its count, closing, its window's state, timer and visibility.
func _help(i0: int) -> void:
	var battle := int(frames[i0].g[G_BATTLE])
	var need := 0
	if battle == LoadHelp.LEGEND_LAST_BATTLE:
		if _last(i0, "table") == null:
			print("  help of battle 8 skipped: its text needs the table's EXP, which the capture lacks")
			return
		need = LoadHelp.need_of(_run_at(i0))
	var h := LoadHelp.legend(battle, need)
	var bad := 0
	var n := 0
	for i in range(i0, frames.size()):
		var f: Dictionary = frames[i]
		var g: Array = f.g
		var steps := 1 if i == i0 else _steps(i)
		for k in steps:                            # a missed frame's phase time: counted back from this frame's
			h.step(int(g[G_PHASE]), int(g[G_TIME]) - (steps - 1 - k), int(g[G_MODE]), int(g[G_LOCK]) != 0)
		if h.dead:
			check(_gone(i, "help"), "battle %d: the help window's task dies at frame %d as the game's" % [battle, f.frame])
			break
		var w := h.window
		var t: Array = [h.count, int(h.closing), w.frame.state, w.frame.t, int(w.frame.visible)]
		if steps > 0 and _unseen(i, "help"):
			continue
		n += 1
		if not _near(t, i, "help"):
			bad += 1
			if bad <= SHOW:
				print("  help frame %d: port %s, game %s" % [f.frame, t, f.help])
	check(bad == 0 and n > 0, "battle %d: the help window as the game's (%d frames, %d off)" % [battle, n, bad])


## BATTLE RESULT until the game's task goes: the state, timer, its previous value, the lock, the tick, the sum left and the
## bytes +0x78 .. +0x84; its change screen (KaSUpDo) from the frame the game's appears: the state, timer, lock, tick, the soul
## points shown, the EXP at the start, the pool, the points, the new and old levels, the floors and the stats added.
func _result(i0: int) -> void:
	var run := _run_at(mini(i0 + RESULT_RUN_AT, frames.size() - 1))
	run.battle = int(frames[i0].g[G_BATTLE])
	var m := LegendResult.new(run)
	m.make_change = func(k: int) -> LegendChange: return LegendChange.new(run, k)
	m.bgm = Bgm.new()
	m.bgm.start_file(RoundFlow.JINGLE_WIN)
	var bad := 0
	var n := 0
	var states := {}
	var c_bad := 0
	var c_n := 0
	var c_states := {}
	for i in range(i0, frames.size()):
		var f: Dictionary = frames[i]
		if f.result.is_empty():
			break
		for _k in 1 if i == i0 else _steps(i):
			if m.done():                           # the dim from the end's frame on: FUN_001a60c8 skips the game's update (the
				break                              # task lives until phase 5 kills it), the port's flow kills it at once
			for r in f.result:
				if int(r[R_IDLE]) == 1 and not m.voice_idle:
					m.bgm.finished()
			m.step(0, 0)
		var t: Array = [m.state, m.timer, m.prev, m.lock, m.tick, m.left, int(m.voice_idle), m.shown_level, m.start_level,
				m.pool0, m.pool]
		for v in m.added:
			t.append(v & 0xff)
		for v in m.floors:
			t.append(v)
		states[m.state] = true
		n += 1
		if not _near(t, i, "result") and not _inside(i, "result"):
			bad += 1
			if bad <= SHOW:
				print("  result frame %d: port %s, game %s" % [f.frame, t, f.result])
		var c: LegendChange = m.change
		if c == null:
			continue
		var ct: Array = [c.state, c.t, c.lock, c.tick, c.shown, c.start_exp, c.pool, c.points, c.new_lv, c.old_lv]
		for v in c.floors:
			ct.append(v)
		for v in c.added:
			ct.append(v)
		c_states[c.state] = true
		c_n += 1
		if not _near(ct, i, "change"):
			c_bad += 1
			if c_bad <= SHOW:
				print("  change frame %d: port %s, game %s" % [f.frame, ct, f.get("change", [])])
	check(bad == 0 and n > 0, "battle %d: BATTLE RESULT as the game's (%d frames, states %s, %d off)"
			% [run.battle, n, states.keys(), bad])
	_over_victory(i0, run.battle)
	var shown := false
	for i in range(i0, frames.size()):
		if frames[i].result.is_empty():
			break
		shown = shown or not frames[i].get("change", []).is_empty()
	check(c_bad == 0 and (c_n > 0) == shown, "battle %d: the change screen as the game's (%d frames, states %s, %d off)"
			% [run.battle, c_n, c_states.keys(), c_bad])


## BATTLE RESULT runs with phase 5 (RoundFlow._start_result_task, next_round): its timer has run once at the phase's frame 0, and
## the phase is over with it.
func _over_victory(i0: int, battle: int) -> void:
	var off := 0
	var n := 0
	var i := i0
	while i < frames.size() and not frames[i].result.is_empty():
		var g: Array = frames[i].g
		if int(g[G_PHASE]) == PHASE_VICTORY and int(g[G_TIME]) >= 0 and int(g[G_TIME]) < ROWS_TIME:
			var at := ROWS_TIME - int(g[G_TIME])
			n += 1
			if not frames[i].result.any(func(r: Array) -> bool: return absf(float(r[1]) - at) <= 1.0):   # (a poll before the update)
				off += 1
		i += 1
	check(int(frames[i0].g[G_PHASE]) == PHASE_VICTORY and n > ROWS_TIME / 2 and off == 0,
			"battle %d: the result's timer goes with phase 5's (%d frames, %d off)" % [battle, n, off])
	if i >= frames.size():
		print("  battle %d: the capture ends inside its result" % battle)
		return
	var after := mini(i + 1, frames.size() - 1)
	check(int(frames[after].g[G_PROFILE]) != PROFILE_BATTLE or int(frames[after].g[G_PHASE]) != PHASE_VICTORY
			or int(frames[after].scene) != GameFlow.BATTLE,      # battle 8: scene 0x36, the battle's words stand
			"battle %d: the phase is over with it (%s)" % [battle, frames[after].g])


## The presses the capture holds for the frame `i` as [new bits, held bits]; none, or none that `acted`: idle.
func _pads(i: int, acted: Callable) -> Array:
	for w in frames[i].get("pads", []):
		var bits := int(w) & ~HELD_ONLY
		if acted.call(i):
			return [0 if int(w) & HELD_ONLY else bits, bits]
	return [0, 0]


## Whether the game's summary or name entry shows a press in the frame `i`: the summary's timer cut, or a change of the entry's state,
## characters, cursor, press pulse or flight.
func _acted(i: int) -> bool:
	var a: Array = frames[i - 1].get("entry", [])
	var b: Array = frames[i].get("entry", [])
	if not a.is_empty() and not b.is_empty():
		var marks := func(t: Array) -> Array:
			var k = t[E_KEY]
			return [t[0], t[6], float(t[8]) > float(LegendNameEntry.PULSE) - 1.5, k.slice(0, 3) + k.slice(8) if k != null else null]
		return marks.call(a[-1]) != marks.call(b[-1])
	a = frames[i - 1].summary
	b = frames[i].summary
	return not a.is_empty() and not b.is_empty() and float(a[-1][S_TIMER]) > 2.0 and (a[-1][S_STATE] != b[-1][S_STATE]
			or float(b[-1][S_TIMER]) < 0.0)


## ... the ranking entry of side `side`: its state, character, count, repeat or name.
func _acted_rank(i: int, side: int) -> bool:
	var marks := func(t: Array) -> Array: return [t[N_STATE]] + t.slice(N_FRAME + 1, N_COUNT + 1) + t.slice(N_COUNT + 3)
	return marks.call(_rank(i - 1, side)) != marks.call(_rank(i, side))


## The run's summary from its first record on, stepped to each frame's last record of its own state and timer (`_reach`), with
## the name entry it makes; then the run's registration, its state DONE and the task's end.
func _summary(i0: int) -> void:
	var run := _run_at(i0)
	var m := LegendSummary.new(run)
	m.clock = func() -> int: return 0
	var bad := 0
	var n := 0
	var e_bad := 0
	var e_n := 0
	var e_states := {}
	var states := {}
	var thrown := [0]                                  # counted in the lambda below, which holds a copy of a plain variable
	var before := []                                   # the name entry before the frame's steps
	var at := i0
	var i := i0
	while i < frames.size() and not frames[i].summary.is_empty():
		var c: Array = frames[i].summary[-1]
		if float(c[S_TIMER]) < 0.0 and int(c[S_STATE]) != LegendSummary.NAME_ENTRY:
			i += 1                                     # read inside the update that changes the state: its timer not set yet
			continue
		var pads := _pads(i, _acted)
		var now := func() -> Array: return [m.state, m.timer, m.prev, m.lock, m.tick, m.shown, m.left]
		var step := func(p: Array) -> void:
			m.step(p[0], p[1], p[0])
			if m.entry and not m.entry.keys.is_empty() and p[1] & Pad.G and p[0] & (Pad.A | Pad.B):
				thrown[0] += int(_throw(m.entry, i))
			if m.entry and not frames[i].entry.is_empty() and int(frames[i].entry[-1][2]) == 1:   # the game still loads its sheet
				m.entry = LegendNameEntry.new(int(run.record.id))                    # (the port's has it at once)
		if not _reach(now, step, c, int(frames[i].frame) - int(frames[at].frame), pads):
			bad += 1
			if bad <= SHOW:
				print("  summary frame %d: port %s, game %s" % [frames[i].frame, now.call(), c])
		at = i
		n += 1
		states[m.state] = true
		if m.entry and not frames[i].entry.is_empty() and not _unseen(i, "entry"):
			var t := _entry_tuple(m.entry)
			e_n += 1
			e_states[m.entry.state] = true
			if not _entry_near(t, i) and not _entry_mixed(before, t, frames[i].entry[-1]):
				e_bad += 1
				if e_bad <= SHOW:
					print("  name entry frame %d: port %s, game %s" % [frames[i].frame, t, frames[i].entry])
			before = t
		i += 1
	check(bad == 0 and n > 0, "the summary as the game's (%d frames, states %s, %d off)" % [n, states.keys(), bad])
	check(m.state == LegendSummary.DONE and _gone(i, "summary"), "it ends with the game's (frame %d)" % frames[mini(i, frames.size() - 1)].frame)
	var shown := false
	for j in range(i0, i):
		shown = shown or not frames[j].get("entry", []).is_empty()
	check(e_bad == 0 and (e_n > 0) == shown, "the name entry as the game's (%d frames, states %s, %d off; the name \"%s\", %d keys thrown)"
			% [e_n, e_states.keys(), e_bad, run.entry_name, thrown[0]])


## Steps the port until `now` gives the captured tuple `c`: none when it stands there, at most the frames gone by and AHEAD
## more; the presses `pads` act in the first.
func _reach(now: Callable, step: Callable, c: Array, gone: int, pads: Array) -> bool:
	for k in gone + AHEAD:
		if _among(now.call(), [c]):
			return true
		step.call(pads if k == 0 else [0, 0])
	return _among(now.call(), [c])


## NameEntr's tuple as tools/legend_capture.py decode_entry reads it: the parts after `first` null until the slots are made, the
## keyboard's until the keys are.
func _entry_tuple(e: LegendNameEntry) -> Array:
	var t: Array = [e.state, e.timer, int(e.first), e.clock.seconds, e.cur, e.blink, Array(e.slots), e.cycle, e.press_pulse, null,
			Array(e.slot_pulse)]
	if not e.keys.is_empty():
		var k := e.keys[e.cursor]
		t[E_KEY] = [k.ch, k.home.x, k.home.y, k.pos.x, k.pos.y, k.vel.x, k.vel.y, k.pulse, k.flight, k.hits]
	return t


## `t` is one of the name entry's states of the frame `i` or the frames beside it; the parts the capture does not hold (null, an
## older capture's shorter key, no pulses) are not compared.
func _entry_near(t: Array, i: int) -> bool:
	for j in range(maxi(i - 1, 0), mini(i + 2, frames.size())):
		for c in frames[j].get("entry", []):
			if _entry_same(t, c):
				return true
	return false


## `c` was read inside the update: each of its parts is the port's from before the frame (`a`) or after it (`b`).
func _entry_mixed(a: Array, b: Array, c: Array) -> bool:
	for k in c.size():
		if not (_entry_same(b[k], c[k]) or not a.is_empty() and _entry_same(a[k], c[k])):
			return false
	return true


func _entry_same(t: Variant, c: Variant) -> bool:
	if c == null or t == null:
		return true
	if c is Array:
		if not t is Array:
			return false
		for k in mini(t.size(), c.size()):
			if not _entry_same(t[k], c[k]):
				return false
		return true
	return is_equal_approx(float(c), float(t))


## The key just thrown takes the captured flight's place and speed (its speed is two draws of the libc generator): the first
## record of it in the air.
func _throw(e: LegendNameEntry, i: int) -> bool:
	var k := e.keys[e.cursor]
	for j in range(i, mini(i + AHEAD, frames.size())):
		for c in frames[j].entry:
			var g = c[E_KEY]
			if g != null and g.size() > 9 and int(g[8]) == 1 and int(g[0]) == k.ch:
				k.pos = Vector2(g[3], g[4])
				k.vel = Vector2(g[5], g[6])
				return true
	return false


## The ranking name entry of each side from the frame its mask is set to the one that clears it: the arming (GameFlow.legend_rank_entry
## on the run's EXP), then every update by its own frame count.  Each capture holds one run: `counts.rank_in` counts them.
func _rank_in(i0: int, counts: Dictionary) -> void:
	for side in 2:
		if _rank(i0, side).is_empty() or i0 == 0 or int(_rank(i0, side)[N_MASK]) <= 0 or int((_rank(i0 - 1, side) + [0])[N_MASK]) > 0:
			continue
		counts.rank_in += 1
		var run := _run_at(i0)
		var flow := GameFlow.new(GameRng.new())
		flow.player = side
		flow.mode = GameFlow.MODE_LEGEND
		flow.legend_rank_entry(int(run.record.exp), int(run.record.id), int(run.record.k))
		var e := flow.entry
		check(e != null and flow.entry_side == int(frames[i0].g[G_HUMAN]), "the ranking entry of side %d is armed (frame %d)" % [side, frames[i0].frame])
		if e == null:
			continue
		var bad := 0
		var n := 0
		var at := i0
		var i := i0
		while i < frames.size() and not _rank(i, side).is_empty():
			var c := _rank_tuple(_rank(i, side))
			var now := func() -> Array:
				return [e.mask, e.place, e.fighter, e.state, e.frame, e.index, e.seconds, e.ticks, e.repeat_dir, e.repeat, e.name]
			if not _reach(now, func(p: Array) -> void: e.step(p[0], p[1]), c, int(frames[i].frame) - int(frames[at].frame),
					_pads(i, _acted_rank.bind(side))):
				bad += 1
				if bad <= SHOW:
					print("  ranking entry frame %d: port %s, game %s" % [frames[i].frame, now.call(), c])
			at = i
			n += 1
			if int(c[0]) < 0:
				break
			i += 1
		check(bad == 0 and n > NameEntry.INTRO_LAST and e.mask < 0,
				"the ranking entry as the game's (%d frames, %d off; place %d, the name \"%s\")" % [n, bad, e.place, e.name])


func _rank(i: int, side: int) -> Array:
	var r = frames[i].get("rank_in")
	return r[side] if r != null and r[side] != null else []


func _rank_tuple(w: Array) -> Array:
	return [w[N_MASK], w[N_PLACE], w[N_FIGHTER], w[N_STATE], w[N_FRAME]] + [w[N_FRAME + 1]] + w.slice(N_COUNT + 1, N_UNKNOWN) + [w[-1]]


## The game's `kind` task is gone after the frame `i` (one frame either way: a poll of the frame `i` or `i + 1` may precede the
## update that kills it) and was there before.
func _gone(i: int, kind: String) -> bool:
	if i == 0 or frames[i - 1][kind].is_empty():
		return false
	for j in range(i + 2, mini(i + 5, frames.size())):
		if not frames[j][kind].is_empty():
			return false
	return true


## `t` is among the `kind` states of the frame `i` or the frames beside it.
func _near(t: Array, i: int, kind: String) -> bool:
	for j in range(maxi(i - 1, 0), mini(i + 2, frames.size())):
		if _among(t, frames[j].get(kind, [])):
			return true
	return false


## The capture holds no record of the frame `i`'s update of `kind`: its polls all came before it (each equals the frame `i - 1`'s
## last record) although the frame's logic ran.
func _unseen(i: int, kind: String) -> bool:
	var now: Array = frames[i].get(kind, [])
	var before: Array = frames[i - 1].get(kind, []) if i > 0 else []
	if now.is_empty() or before.is_empty():
		return false
	for c in now:
		if c != before[-1]:
			return false
	return true


## The frame `i`'s last record of `kind` was read inside the update that changed its state: its timer (the second word) below 0,
## the next frame in another state.
func _inside(i: int, kind: String) -> bool:
	if i + 1 >= frames.size() or frames[i + 1].get(kind, []).is_empty():
		return false
	var c: Array = frames[i][kind][-1]
	return float(c[S_TIMER]) < 0.0 and int(c[S_STATE]) != int(frames[i + 1][kind][0][S_STATE])


## `t` equals one of the captured tuples (JSON numbers are floats; a missing window is null).
func _among(t: Array, list: Array) -> bool:
	for c in list:
		if c.size() != t.size():
			continue
		var same := true
		for k in t.size():
			if c[k] == null or (c[k] != t[k] if c[k] is String else float(c[k]) != float(t[k])):
				same = false
				break
		if same:
			return true
	return false


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)
	else:
		print("  ", what)
