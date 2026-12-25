class_name LegendChange
extends RefCounted
## Legend's change screen for a Legend record (class 0x4d74b8 "KaSUpDo", vtable 0x4b6e90 [B03]: create FUN_002bb8f0 with the
## block {kind, texture set, pad, record} (zeroed by FUN_002c31f8, the record taken by FUN_002c4e60), init FUN_002c32b8, update
## FUN_002c3c68, draw FUN_002c4ea8, done FUN_002c32f0: state 0xe), made by the BATTLE RESULT's states 0xe / 0x11 (FUN_002bf650:
## LegendResult.make_change) after a battle against a record: the question window with a 15-second timer (kind 0, the record
## beaten: power it up or down; kind 1, the last battle lost to it: power it up or do nothing), then the record's soul points
## counting to their new value (FUN_00300be8 / FUN_00300d78: LegendRun.strengthen / weaken), its new level, and the stat points
## it gains (or loses) placed by hand (RIGHT / LEFT on the list's stat) or by Start (FUN_002c4858 / FUN_002c4ca0) in 20
## seconds; the answer goes to DAT_0041a1f2 (LegendRun.answer), the summary's hint.  docs/05 4.6, docs/04 2.2.2 "The run's
## rules".  [C code]

## The states (+0x50).  UP_NOTE / DOWN_NOTE (7 / 0xb, the info window FUN_002c3710) are set by no code [L: unreachable].
enum { CHOOSE, CHOSEN, CHOOSE_UP, CHOSEN_UP, UP_IN, UP_COUNT, UP_POINTS, UP_NOTE, DOWN_IN, DOWN_COUNT, DOWN_POINTS, DOWN_NOTE,
	KEEP, END, DONE }

const KIND_CHOICE := 0
const KIND_POWER_UP := 1
## FUN_002c39d8 (the jump table B03 0x4d78c0): each state's timer +0x2c and lock +0x58 (the lock kept for the states not
## listed, whose timer is 0).
const TIMERS := {CHOOSE: [3600.0, 60.0], CHOSEN: [120.0, 120.0], CHOOSE_UP: [3600.0, 60.0], CHOSEN_UP: [120.0, 120.0],
	UP_IN: [50.0, 20.0], UP_POINTS: [60.0, 20.0], UP_NOTE: [60.0, 60.0], DOWN_IN: [50.0, 20.0], DOWN_POINTS: [60.0, 20.0],
	DOWN_NOTE: [60.0, 60.0], KEEP: [50.0, 20.0], END: [180.0, 180.0]}
const SKIP := LegendResult.SKIP            # 0xbdcccccc: the question's timer on a button once the lock ran out
const SLIDE_FRAMES := 50.0                 # states 4 / 8 / 0xc: the panel slides in over their timer
const PAD_START := Pad.START
const PAD_BUTTONS := Pad.BUTTONS
const STAT_MAX := LegendTable.RECORD_STAT_MAX   # a record's stat stops at 200 ..
const STAT_MIN := LegendTable.STAT_MIN     # .. and at 1
const STATS := 4
const TICK := 4.0                          # +0x5c: the count's line 0x2b below 0, then 4

## The sounds (FUN_0027c310(0, n)).
const LINE_DECIDE := 8                     # FUN_0019f330(0): the question answered
const LINE_COUNT := LegendSummary.LINE_COUNT   # 0x2b: the count's tick
const LINE_POINT := LegendResult.LINE_POINT    # 0x2c: a stat changed, a level changed
const LINE_DOWN := 0x2d                    # the record powered down, or left as it is
const LINE_UP := 0x2e                      # the record powered up
const LINE_DONE := LegendResult.LINE_DONE  # FUN_0019f310(0) at the points' end
const MUSIC_DOWN := 0x100                  # FUN_001b2d28: the music line of a power-down (or none) ..
const MUSIC_UP := 0x101                    # .. and of a power-up

## The question window (FUN_002c3300): a type-3 list window (style 1, centred on (320, 256), the block's colours A and B
## (0.03125, -1 -> 0 [L], 0, 0.6725), the medium font at proportional pitch, centred across, the cursor's sound flag 2): its
## header the question, its items the power-up, the pad's icons (code 2: the cursor stands there at the start, no answer) and
## the power-down or nothing; `%s` the record's name (FUN_0036f7a8 with the record's +0x1a).
const MAIN_AT := Vector2(320, 256)
const MAIN_COLOUR := Color(0.03125, 0, 0, 0.67249995)
const QUESTION := [0x6000094, "You have defeated the Legend Character!\n\nAdjust Legend Character\n%s's power level?"]
const QUESTION_LAST := [0x6000097, "You cannot become a Legend Character as\nyou have not surpassed Legend Character\n%s's level."]
const QUESTION_POWER_UP := [0x6000221, "You failed to defeat the Legend Character!\n\nPower-up the Legend Character,\n%s? "]
const LAST_BATTLE := 8                     # DAT_00419720 below 8: QUESTION, else QUESTION_LAST
const UP_ITEM := [0x6000098, "Power-up %s"]
const ICONS := [0x60000a1, "$Q31/$Q58/$Q25/"]
const DOWN_ITEM := [0x6000099, "Power-down  %s"]
const NOTHING := [0x6000096, "Do nothing"]
const UP_ROW := 0
const NEUTRAL := 1
const DOWN_ROW := 2
const TIMER_AT := LegendResult.TIMER_AT    # FUN_002c37b8: (320, 104)
const ASK_SECONDS := 15
const POINTS_SECONDS := 20

## The stat list (FUN_002c38c8) and the help window (FUN_002c3668: style 1, centred on (48, 248), then moved by the draw to
## that top left) with the raise or lower text; the info window (FUN_002c3710, centred on (320, 224)).
const LIST_RECT := Rect2(380, 220, 224, 148)
const HELP_AT := Vector2(48, 248)
const RAISE_HELP := [0x6000092, "Increase Legend\nCharacter\n%s's \nparameters."]
const LOWER_HELP := [0x6000091, "Decrease Legend\nCharacter\n%s's\nparameters."]
const NOTE_AT := Vector2(320, 224)
const NOTES := {UP_NOTE: [0x600007b, "The registered Legend Character's\nlevel has increased."],
	DOWN_NOTE: [0x600007c, "The registered Legend Character's\nlevel has decreased."]}

## FUN_002c4fc0: the panel slid by p (the timer / 50 in states 4 / 8 / 0xc, else 0): its parts max(0, p x 880 - k) to the right
## (k 160 the level and skills, 200 the points, 240 the list), the soul points min(0, 80 - p x 880) and the help window
## min(0, 40 - p x 880) to the left.
const SLIDE := 880.0
const SLIDE_TOP := 160.0
const SLIDE_POINTS := 200.0
const SLIDE_LIST := 240.0
const SLIDE_EXP := 80.0
const SLIDE_HELP := 40.0
const ARROW := "#X#Y$m\u0010"              # 0x4d7990: the arrow between the old level and the new
const ARROW_AT := Vector2(496, 88)
const LV_AT := Vector2(384, 88)
const LIFE_AT := Vector2(390, 120)
const ATTACK_AT := Vector2(390, 152)
const OLD_LV_X := 424.0
const NEW_LV_X := 528.0
const SKILL_X := 472.0
const RULE := Rect2(380, 112, 224, 1)
const BAND := Rect2(346, 178, 284, 32)
const POINTS_AT := Vector2(356, 184)
const POOL_X := 612.0
const VALUE := Vector2(156, 225)           # each stat's value right-aligned, 40 apart
const ADDED := Vector2(188, 8)             # "+%d" / "-%d" in the small font at 0.75
const LEFT_X := 72.0                       # the blinking arrows (the vsync count & 8, the cursor's row)
const RIGHT_X := 160.0
const BLINK := 8
const SOUL_POINTS := [0x600005a, "SOUL POINTS"]
const EXP_LABEL_AT := Vector2(64, 152)
const EXP_AT := Vector2(264, 184)

## EffeStUp's sparks: on the level and the points when the level changed, on a stat's row (568, 225 + 40 i).
const LEVEL_SPARKS := [Vector2(528, 88), Vector2(612, 184)]
const SPARK_AT := Vector2(568, 225)

var run: LegendRun
var flow: GameFlow:                        # the arcade's flow, held weakly
	get:
		return _flow.get_ref() as GameFlow if _flow else null
var _flow: WeakRef
var kind := KIND_CHOICE                    # +0x54
var record: Dictionary                     # +0xa4: the battle's Legend record (LegendTable's, changed in place)
var state := CHOOSE                        # +0x50
var t := 0.0                               # +0x2c
var lock := 0.0                            # +0x58
var tick := 0.0                            # +0x5c
var shown := 0                             # +0x60: the soul points shown
var start_exp := 0                         # +0x64: the record's at the start
var pool := 0                              # +0x68: the points left to place (or to take)
var points := 0                            # +0x6a: the points the change gave (or took)
var new_lv := 0                            # +0x6c
var old_lv := 0                            # +0x6e
var floors := PackedByteArray()            # +0x70 .. +0x73: the record's stats at the start
var added := PackedInt32Array([0, 0, 0, 0])   # +0x74 .. +0x77
var help: GameWindow                       # +0x78
var info: GameWindow                       # +0x7c
var main: GameWindow                       # +0x80
var list: GameWindow                       # +0x84
var clock: SecTimer                        # +0x94
var frame_shown := false                   # +0x98: the timer's frame sprite
var sparks := []                           # LegendResult.Spark
var music: LegendResult.MusicLine
var frames := 0                            # the vsync count without a flow
var _closing := []                         # windows closed and still closing


## FUN_002bb8f0 / FUN_002c4e60 / FUN_002c32b8: the change of kind `k` against the battle's record (`rec`, by default the table's
## record of the battle's Legend fighter: FUN_002feef0(1, 0)).
func _init(r: LegendRun, k: int, f: GameFlow = null, rec := {}) -> void:
	run = r
	kind = k
	_flow = weakref(f) if f else null
	record = rec if not rec.is_empty() else r.table.record_of(r.entries[r.battle] & 0x7f)
	start_exp = int(record.exp)
	old_lv = int(record.lv)
	floors = PackedByteArray(record.stats)
	set_state(CHOOSE if kind == KIND_CHOICE else CHOOSE_UP)


## One frame with the player's new pad bits `p` (the pad's +4: Start and the buttons) and its repeat word `rep` (+0xc: the
## directions; -1: `p`): the update (none while the screen dims), then its
## children's: the windows (the lists on the pad), the timer, the sparks and the music line.
func step(p: int, rep := -1) -> void:
	frames += 1
	if rep < 0:
		rep = p
	if not (flow != null and flow.screen.dimming):
		_update(p, rep)
	for w in windows():
		var snd: int = w.step(rep)
		if snd >= 0:
			_sub0_sound(snd)
		for n in w.take_sounds():
			_sub0_sound(n)
	_closing = _closing.filter(func(w: GameWindow) -> bool: return not w.dead and w.state() != GameWindow.HIDDEN)
	if clock:
		clock.step()
	sparks = sparks.filter(func(s: LegendResult.Spark) -> bool: return s.step())
	if music and not music.step(flow):
		music = null


## FUN_002c3c68.
func _update(p: int, rep: int) -> void:
	if flow and flow.challenger >= 0:                  # DAT_0041974c: the question window dies, the list and the timer stop
		if main:
			main.close_kill()
			_closing.append(main)
			main = null
		if list:
			list.active = false
		if clock:
			clock.paused = true
		return
	if p & PAD_START and lock <= 0.0:
		t = 0.0
	lock -= 1.0
	t -= 1.0
	if lock < 0.0:
		lock = 0.0
	match state:
		CHOOSE, CHOOSE_UP:
			_choose(p)
		CHOSEN, CHOSEN_UP:
			if t >= 0.0:
				return
			var row := main.cursor if main else NEUTRAL
			if row != DOWN_ROW:
				_power_up()
			elif state == CHOSEN:
				_power_down()
			else:
				_keep()
		UP_IN:
			if t < 0.0:
				set_state(UP_COUNT)
		DOWN_IN:
			if t < 0.0:
				set_state(DOWN_COUNT)
		UP_COUNT:
			_count(p, 1)
		DOWN_COUNT:
			_count(p, -1)
		UP_POINTS:
			_points_up(p, rep)
		DOWN_POINTS:
			_points_down(p, rep)
		UP_NOTE, DOWN_NOTE, KEEP:
			if t < 0.0:
				set_state(END)
		END, DONE:
			if t < 0.0:
				set_state(DONE)


## States 0 / 2: a new button on an answer once the lock ran out stops the timer; the timer's end (or the clock's) takes the
## cursor's answer (the power-up when it still stands on the icons), line 8, the answer blinking, state 1 / 3.
func _choose(p: int) -> void:
	var row := main.cursor if main else NEUTRAL
	if lock <= 0.0 and p & PAD_BUTTONS and row != NEUTRAL:
		t = SKIP
		if clock:
			clock.paused = true
	if t < 0.0 or (clock and clock.seconds == 0):
		_sub0_sound(LINE_DECIDE)
		if main:
			if row == NEUTRAL:
				row = UP_ROW
			main.set_cursor(row)
			main.set_code(row, GameWindow.CODE_BLINK)
		set_state(CHOSEN if state == CHOOSE else CHOSEN_UP)


## FUN_002c47b8: answer 1, state 4, the record strengthened (FUN_00300be8), the count from the old EXP, line 0x2e, music 0x101.
func _power_up() -> void:
	run.answer = LegendRun.ANSWER_UP
	set_state(UP_IN)
	points = run.strengthen()
	shown = start_exp
	_sub0_sound(LINE_UP)
	music = LegendResult.MusicLine.new(MUSIC_UP, flow)


## FUN_002c4808: answer 2, state 8, the record weakened (FUN_00300d78), line 0x2d, music 0x100.
func _power_down() -> void:
	run.answer = LegendRun.ANSWER_WEAKEN
	set_state(DOWN_IN)
	points = run.weaken()
	shown = start_exp
	_sub0_sound(LINE_DOWN)
	music = LegendResult.MusicLine.new(MUSIC_DOWN, flow)


## State 3's "Do nothing": answer 3, no points, state 0xc, the clock at 0, line 0x2d, music 0x100.
func _keep() -> void:
	run.answer = LegendRun.ANSWER_NO_UP
	pool = 0
	shown = start_exp
	set_state(KEEP)
	if clock:
		clock.set_seconds(0)
	_sub0_sound(LINE_DOWN)
	music = LegendResult.MusicLine.new(MUSIC_DOWN, flow)


## FUN_002c41d8 (`d` 1) / FUN_002c4388 (-1): the soul points shown toward the record's, a chunk a frame (LegendRun.exp_chunk of
## the change so far; all of the rest on Start once the lock ran out), line 0x2b every fifth frame; once there (a frame later:
## the check reads the gap before the step) state 6 / 10, the new level, the points to place, and with a level gained (lost)
## line 0x2c and sparks up (down) on the level and the points.
func _count(p: int, d: int) -> void:
	var target := int(record.exp)
	var gap := (target - shown) * d
	if gap != 0:
		var chunk := gap
		if not (p & PAD_START) or lock > 0.0:
			chunk = LegendRun.exp_chunk((target - start_exp) * d, gap)
		shown += chunk * d
		tick -= 1.0
		if tick < 0.0:
			_sub0_sound(LINE_COUNT)
			tick = TICK
		return
	set_state(UP_POINTS if d > 0 else DOWN_POINTS)
	new_lv = int(record.lv)
	pool = points
	var changed := old_lv < new_lv if d > 0 else new_lv < old_lv
	if changed:
		_sub0_sound(LINE_POINT)
		for at in LEVEL_SPARKS:
			_spark(at, d > 0)


## FUN_002c4540: Start's allocation, the cursor's stat up (RIGHT, points left, below 200) or down (LEFT, above its start); the
## end (the clock at 0, no points given, every stat at 200, or no points left and a new button): the rest allocated, state 0xd,
## line 0.
func _points_up(p: int, rep: int) -> void:
	if p & PAD_START:
		_auto_up()
	var i := list.cursor if list else 0
	if rep & Pad.RIGHT:
		if pool != 0 and record.stats[i] < STAT_MAX:
			_move(i, 1, -1)
	elif rep & Pad.LEFT:
		if record.stats[i] > floors[i]:
			_move(i, -1, 1)
	if not (clock and clock.seconds == 0) and points != 0:
		var open := false
		for v in record.stats:
			open = open or v < STAT_MAX
		if open and (pool != 0 or not (p & PAD_BUTTONS)):
			return
	_auto_up()
	set_state(END)
	_sub0_sound(LINE_DONE)


## FUN_002c4a20: Start's allocation, the cursor's stat back up (RIGHT, below its start) or down (LEFT, points left to take, above
## 1); the end (the clock at 0, no points taken, every stat at 1, or none left and a new button): the rest taken, state 0xd,
## line 0.
func _points_down(p: int, rep: int) -> void:
	if p & PAD_START:
		_auto_down()
	var i := list.cursor if list else 0
	if rep & Pad.RIGHT:
		if record.stats[i] < floors[i]:
			_move(i, 1, 1)
	elif rep & Pad.LEFT:
		if pool != 0 and record.stats[i] > STAT_MIN:
			_move(i, -1, -1)
	if not (clock and clock.seconds == 0) and points != 0:
		var open := false
		for v in record.stats:
			open = open or v > STAT_MIN
		if open and (pool != 0 or not (p & PAD_BUTTONS)):
			return
	_auto_down()
	set_state(END)
	_sub0_sound(LINE_DONE)


## Stat `i` by `d`, the pool by `dp`: line 0x2c and a spark on its row (up for a raise).
func _move(i: int, d: int, dp: int) -> void:
	record.stats[i] += d
	pool += dp
	added[i] += d
	_sub0_sound(LINE_POINT)
	_spark(SPARK_AT + Vector2(0, LegendResult.STAT_STEP * i), d > 0)


## FUN_002c4858: the pool to the lowest stats below 200 (LegendTable.distribute_up), line 0x2c and a spark on each stat raised.
func _auto_up() -> void:
	if pool == 0:
		return
	var add := LegendTable.distribute_up(record.stats, pool, STAT_MAX)
	_auto(add)


## FUN_002c4ca0: the pool taken from the highest stats above 1 (LegendTable.distribute_down), line 0x2c and a spark down on each.
func _auto_down() -> void:
	if pool == 0:
		return
	var take := LegendTable.distribute_down(record.stats, pool)
	_auto(take)


func _auto(add: PackedInt32Array) -> void:
	for i in STATS:
		pool -= absi(add[i])
		added[i] += add[i]
	for i in STATS:
		if add[i] != 0:
			_sub0_sound(LINE_POINT)
			_spark(SPARK_AT + Vector2(0, LegendResult.STAT_STEP * i), add[i] > 0)


## FUN_002c39d8: state `s`, its timer and lock, and its set-up.
func set_state(s: int) -> void:
	state = s
	var tl: Array = TIMERS.get(s, [0.0, -1.0])
	t = tl[0]
	if tl[1] >= 0.0:
		lock = tl[1]
	match s:
		CHOOSE, CHOOSE_UP:                             # FUN_002c3300, FUN_002c37b8, FUN_002c3820
			main = _question()
			clock = SecTimer.new(TIMER_AT, ASK_SECONDS)
			frame_shown = true
		CHOSEN, CHOSEN_UP:
			if main:
				main.active = false
		UP_IN, DOWN_IN, KEEP:
			if main:
				main.close()
				_closing.append(main)
				main = null
			list = LegendResult.stat_list(LIST_RECT)
		UP_POINTS, DOWN_POINTS:                        # FUN_002c3598 (slot 0), FUN_002c3668
			help = GameWindow.around_text(HELP_AT, _named(RAISE_HELP if s == UP_POINTS else LOWER_HELP), SysFont.shared(),
					SysFont.MEDIUM, true, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_FRAMED, true)
			help.panel_sound = true
			if clock:
				clock.set_seconds(POINTS_SECONDS)
				clock.paused = false
			if list:
				list.active = true
		UP_NOTE, DOWN_NOTE:
			info = GameWindow.around_text(NOTE_AT, LegendResult._text(NOTES[s]), SysFont.shared(), SysFont.MEDIUM, true,
					GameWindow.ANIM_HEIGHT, GameWindow.STYLE_FRAMED, true)
			info.panel_sound = true
		END:
			if list:
				list.active = false
			if clock:
				clock.paused = true


## FUN_002c3300: the question window, the cursor on the icons (code 2: no answer yet).
func _question() -> GameWindow:
	var q: Array = QUESTION_POWER_UP
	if kind == KIND_CHOICE:
		q = QUESTION if run.battle < LAST_BATTLE else QUESTION_LAST
	var header := _named(q)
	var items := [_named(UP_ITEM), LegendResult._text(ICONS), _named(NOTHING if kind == KIND_POWER_UP else DOWN_ITEM)]
	var sf := SysFont.shared()
	var size := GameWindow.list_size(header, items, sf, SysFont.MEDIUM, true)
	var w := GameWindow.new(Rect2(MAIN_AT - size * 0.5, size), [MAIN_COLOUR, MAIN_COLOUR], GameWindow.ANIM_HEIGHT,
			GameWindow.STYLE_FRAMED)
	w.set_text(header, SysFont.MEDIUM, true, true, false)
	w.set_list(items)
	w.cursor_sound = true
	w.panel_sound = true
	w.active = true
	w.set_code(NEUTRAL, GameWindow.CODE_BAR)
	w.set_cursor(NEUTRAL)
	return w


## FUN_002c3598's text: the bank's text `t` with `%s` the record's name (sprintf).
func _named(t: Array) -> String:
	return LegendResult._text(t).replace("%s", String(record.get("name", "")))


func _spark(at: Vector2, up: bool) -> void:
	sparks.append(LegendResult.Spark.new(at, up))


## The screen is done (FUN_002c32f0: state 0xe).
func done() -> bool:
	return state == DONE


func _ticks() -> int:
	return flow.ticks if flow else frames


## FUN_002c4ea8's draws (BattleText's {text} / {tri} / {kanji}) on the font `f`, then the timer's: nothing while the question
## stands, the panel sliding in during states 4 / 8 / 0xc, then standing; the help box with it.
func draws(f: SysFont) -> Array:
	var w := ResultsScreen._Writer.new(f)
	var st := w.start()
	match state:
		CHOOSE, CHOSEN, CHOOSE_UP, CHOSEN_UP:
			pass
		UP_IN, DOWN_IN, KEEP:
			_body(w, st, EeMem.f(t / SLIDE_FRAMES))
			w.out.append_array(LegendResult.stat_help(f, list.cursor if list else 0, pool))
		_:
			_body(w, st, 0.0)
			w.out.append_array(LegendResult.stat_help(f, list.cursor if list else 0, pool))
	var out := w.out
	if clock:
		out.append_array(clock.draws(f))
	return out


## FUN_002c4fc0: the old level (and the new with the arrow), Life and Attack of the record's stats, the rule, STATUS POINTS and
## the pool, the list window moved along with, while it stands, the stats' values, the points added or taken and the cursor's
## arrows (code 7 on the cursor's row), SOUL POINTS and the count, the help window moved along.
func _body(w: ResultsScreen._Writer, st: SysFont.State, p: float) -> void:
	var stats: PackedByteArray = record.stats
	var a := EeMem.f(p * SLIDE)
	var x := maxf(EeMem.f(a - SLIDE_TOP), 0.0)
	if new_lv != 0:
		w.apply(st, ARROW, [x + ARROW_AT.x, ARROW_AT.y])
	w.text(st, Vector2(x + LV_AT.x, LV_AT.y), LegendResult._text(LegendResult.ST_LV))
	w.text(st, Vector2(x + LIFE_AT.x, LIFE_AT.y), LegendResult._text(LegendResult.ST_LIFE))
	w.text(st, Vector2(x + ATTACK_AT.x, ATTACK_AT.y), LegendResult._text(LegendResult.ST_ATTACK))
	w.apply(st, "$P0")
	w.text(st, Vector2(x + OLD_LV_X, LV_AT.y), "%d" % old_lv)
	if new_lv != 0:
		w.text(st, Vector2(x + NEW_LV_X, LV_AT.y), "%d" % new_lv)
	w.text(st, Vector2(x + SKILL_X, LIFE_AT.y), LegendResult.ST_SKILL_FORMAT % Legend.skill_value(Legend.LIFE, stats))
	w.text(st, Vector2(x + SKILL_X, ATTACK_AT.y), LegendResult.ST_SKILL_FORMAT % Legend.skill_value(Legend.ATTACK, stats))
	w.apply(st, "$P1")
	w.line(RULE, x)
	var x2 := maxf(EeMem.f(a - SLIDE_POINTS), 0.0)
	w.band(Rect2(x2 + BAND.position.x, BAND.position.y, BAND.size.x, BAND.size.y), ResultsScreen.PANEL_COLOUR, Color(0, 0, 0, 0))
	w.plain(st, Vector2(x2 + POINTS_AT.x, POINTS_AT.y), LegendResult._text(LegendResult.ST_POINTS))
	w.apply(st, "#P$c4", [0])
	w.plain(st, Vector2(x2 + POOL_X, POINTS_AT.y), "%d" % pool, true)
	w.apply(st, "#P$c0", [1])
	var x3 := maxf(EeMem.f(a - SLIDE_LIST), 0.0) + LIST_RECT.position.x
	if list:
		list.move(Vector2(x3, LIST_RECT.position.y))
		if list.state() == GameWindow.STANDING:
			_rows(w, st, x3, stats)
	var x4 := minf(EeMem.f(SLIDE_EXP - a), 0.0)
	w.apply(st, "#F", [1])
	w.text(st, Vector2(x4 + EXP_LABEL_AT.x, EXP_LABEL_AT.y), LegendResult._text(SOUL_POINTS))
	w.apply(st, ResultsScreen.PITCH, [0])
	w.text(st, Vector2(x4 + EXP_AT.x, EXP_AT.y), "%d" % shown, true)
	w.apply(st, ResultsScreen.PITCH, [1])
	if help:
		help.move(Vector2(minf(EeMem.f(SLIDE_HELP - a), 0.0) + HELP_AT.x, HELP_AT.y))


func _rows(w: ResultsScreen._Writer, st: SysFont.State, x3: float, stats: PackedByteArray) -> void:
	w.apply(st, ResultsScreen.PITCH, [0])
	var cur := list.cursor
	var blink := (_ticks() & BLINK) != 0 and list.active
	var up := old_lv < new_lv
	for i in STATS:
		var v: int = stats[i]
		var c: int = added[i]
		var y := VALUE.y + LegendResult.STAT_STEP * i
		w.apply(st, "#C", [ResultsScreen.GREY])
		if cur == i:
			if list.active:
				w.apply(st, "#C", [LegendResult._colour_word(SysFont.highlight(_ticks()))])
			list.set_code(i, GameWindow.CODE_ACTIVE)
		w.plain(st, Vector2(x3 + VALUE.x, y), "%d" % v, true)
		w.apply(st, "$s$z0.75/0.75/")
		if c > 0:
			w.plain(st, Vector2(x3 + ADDED.x, y + ADDED.y), "+%d" % c)
		elif c < 0:
			w.plain(st, Vector2(x3 + ADDED.x, y + ADDED.y), "-%d" % -c)
		w.apply(st, "$m$z1.0/1.0/")
		if blink and cur == i:
			var left := c >= 1 if up else (pool != 0 and v > STAT_MIN)
			var right := (pool != 0 and v < STAT_MAX) if up else c < 0
			if left:
				w.plain(st, Vector2(x3 + LEFT_X, y), char(0x18))
			if right:
				w.plain(st, Vector2(x3 + RIGHT_X, y), char(0x1a))
	w.apply(st, "#C", [ResultsScreen.GREY])
	w.apply(st, ResultsScreen.PITCH, [1])


## The sprites of the frame (LegendResult.sprite's): the timer's frame and the sparks.
func sprites() -> Array:
	var out := []
	if frame_shown:
		out.append(LegendResult.sprite(LegendResult.FRAME_SPRITE, LegendResult.FRAME_AT, LegendResult.FRAME_HALF))
	for s in sparks:
		out.append_array(s.sprites())
	return out


## The windows of the frame, in their creation order: the closing ones, the question, the list, the help and the info window.
func windows() -> Array[GameWindow]:
	var out: Array[GameWindow] = []
	out.append_array(_closing)
	for w in [main, list, help, info]:
		if w:
			out.append(w)
	return out


## FUN_0027c8c8(0, n) [B03 0x27c310]: the global bank's sub-bank 0 entry `n` through the flow (GameFlow._sub0_sound).
func _sub0_sound(n: int) -> void:
	if flow:
		flow._sub0_sound(n)
