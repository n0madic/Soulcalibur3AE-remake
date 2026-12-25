class_name LegendResult
extends RefCounted
## Legend's BATTLE RESULT after each bout of the run (RankKaBa, class 0x4d7568, vtable 0x4b6cb0 [B03]; made by the phase-5 result
## manager FUN_002bb758 (kind 2), done when its state is 8 or 0xf (vtable +0x44 FUN_00386d78)): the bout's bonus rows slide in
## and the battle's sum counts into the run's EXP (LEVEL UP on each level, the level-up line FUN_001b2d28(0x102)), then the
## status panel with the four stats' list window, where the new status points go by hand (RIGHT / LEFT) or by Start, the skill
## grades (DispSkil) and a 20-second timer; then by the run's state (LegendRun.change_kind) the next battle, the registration's
## or the notice's window, or the change screen (FUN_002bf650: Phase D's LegendChange, `make_change`).  docs/05 4.6, docs/04 2.2.2
## "The run's rules".  [C code: init FUN_002bf2a8, set_state FUN_002bf880, update FUN_002bfbc8, draw FUN_002c0ff8]

## The states (+0x58).
enum { ROWS, EXP_IN, COUNT, LEVEL, GUIDE, STATUS_IN, POINTS, POINTS_END, NEXT, REGISTER_OUT, REGISTER, NOTICE_OUT, NOTICE,
	CHANGE_OUT, CHANGE, DONE, POWER_UP_OUT, POWER_UP }

## FUN_002bf880: each state's timer +0x2c and lock +0x54 (KEEP: the lock left as it is); the states past the table take 0.
const KEEP := -1.0
const TIMERS := [[50.0, 20.0], [10.0, 20.0], [300.0, 20.0], [90.0, 20.0], [600.0, 30.0], [30.0, 20.0], [1800.0, KEEP],
	[60.0, KEEP], [0.0, KEEP], [50.0, 50.0], [300.0, 90.0], [50.0, 50.0], [300.0, 90.0], [50.0, 50.0], [50.0, 50.0], [0.0, KEEP],
	[50.0, 50.0], [50.0, 50.0]]
const SKIP := -0.099999994                # 0xbdcccccc: states 9 .. 0xc's timer on a button once the lock ran out
const LINE_POINT := 0x2c                   # a stat raised or lowered by hand or by the auto-allocation
const LINE_GRADE := 0x2f                   # DispSkil: a grade rose, a grade fell (once each a frame)
const LINE_CURSOR := GameWindow.SOUND_CURSOR   # the list's cursor (FUN_0027c310(0, 1))
const LINE_DONE := 0                       # FUN_0019f310(0) at the points' end
const PAD_START := Pad.START
const PAD_BUTTONS := Pad.BUTTONS
const STAT_MAX := LegendRun.RUN_STAT_MAX
const STATS := 4
const BATTLE_ONE := 1                      # the guide window comes in the run's first battle only
const STATUS_LINE := 30.0                  # FUN_002c0198: state 5's line 0x29 as the timer passes 30 (0x2a as it passes 0)

## The title window (FUN_002bcb90 with vtable +0x3c FUN_002bf858: "BATTLE RESULT").
const TITLE := [0x60000d2, "BATTLE RESULT"]
## The message windows (FUN_002bf490): centred on (320, 248) and sized from their text, the medium font, proportional.
const MESSAGE_AT := Vector2(320, 248)
const GUIDE_TEXT := [0x6000034, "Strengthen Your Character"]
const REGISTERED := [0x6000000 + LegendRun.REGISTER_TEXT, "Your character is the new Legend Character!"]
const NOTICED := [0x6000000 + LegendRun.NOTICE_TEXT, "You failed to defeat the Legend Character!"]
## The stats' list window (FUN_002bf380): type 4 over (48, 220, 224, 148), style 3, the medium font, proportional, its items
## bottom-aligned from the top margin 0 (y 224 + 40 i), the cursor sound on, on the player's pad.
const LIST_RECT := Rect2(48, 220, 224, 148)
const LIST_TOP := 0.0
const STAT_NAMES := ResultsScreen.LEGEND_STATS
## The timer (FUN_002bf548: SecTimer at (320, 104), 20 seconds; 99 for the results flag +0x6c, which ResuMana never sets) and its
## frame (FUN_002bf5b0: the results pack's sprite 3 at (320, 110), 64 x 64 half).
const TIMER_AT := Vector2(320, 104)
const TIMER_SECONDS := 20
const FRAME_SPRITE := 3
const FRAME_AT := Vector2(320, 110)
const FRAME_HALF := Vector2(64, 64)
## The crowns (FUN_002bf6d8: sprite 2 at (204, 225 + 40 i), 16 half), shown on the stats at 100 while the list stands
## (FUN_002c0098).
const CROWN_SPRITE := 2
const CROWN_AT := Vector2(204, 225)
const CROWN_HALF := Vector2(16, 16)
const STAT_STEP := 40.0
const SPARK_AT := Vector2(236, 225)        # a stat's spark (EffeStUp) on its row
const MUSIC_LINE := 0x102                  # the level-up line (MusicLine)

## FUN_002c1290: the 17 bonus rows: the run's row words (LegendRun.rows; 13 the sum of 14 and 15) and their names (FUN_002fe538).
const ROW_WORDS := [[10], [0], [1], [2], [3], [4], [9], [11], [7], [12], [5], [6], [16], [14, 15], [8], [13], [17]]
const ROW_NAMES := [[0x600001c, "Battle Clear Bonus"], [0x600001d, "Time Bonus"], [0x600001e, "Vitality Bonus"],
	[0x600006f, "Perfect Bonus"], [0x600001f, "First Attack Bonus"], [0x6000083, "Stun Bonus"], [0x6000084, "Combo Bonus"],
	[0x6000074, "Guard Break Bonus"], [0x6000021, "Counter Hit Bonus"], [0x6000073, "Wall Hit Bonus"], [0x6000020, "Impact Bonus"],
	[0x6000071, "Just Impact Bonus"], [0x6000070, "Throw-escape Bonus"], [0x6000075, "Ukemi Bonus"], [0x6000022, "Overkill Bonus"],
	[0x6000072, "Ring Out Bonus"], [0x6000086, "Stun Recovery Bonus"]]
## FUN_002c01f0 / FUN_002c0308: the marks' rows (10, 0, 1, 3, 5, 7, 8), each counting when its word is above 0.
const MARK_WORDS := [10, 0, 1, 3, 5, 7, 8]
const ROW_SPAN := 1280.0                   # row i's x: max(0, P x 1280 - (16 - i) x 40) + x0
const ROW_GAP := 40.0
const ROW_LAST := 16
const ROW_Y := 93.0
const ROW_STEP := 22.0
const ROW_COLUMN := 8                      # rows a column
const ROW_X := [170.0, 16.0]               # x0: one column (at most 8 rows) or two, 320 apart
const ROW_COLUMN_GAP := 320.0
const ROW_VALUE := Vector2(286, 4)         # the value right-aligned, scaled to fit 68
const ROW_VALUE_FIT := 68.0
const ROW_BAR := Rect2(-4, 6, 294, 16)     # FUN_002c6f88 black, k 0.75, flags 0
const BAR_K := 0.75
const BAR_COLOUR := Color(0, 0, 0, 1)
const NO_BONUS := [0x6000024, "No Bonus"]
const NO_BONUS_AT := Vector2(320, 200)     # centred, x + max(0, P x 1280 - 200)
const NO_BONUS_OFF := 200.0
const NO_BONUS_BAND := Rect2(180, 187, 280, 26)
const TOTAL := [0x6000023, "Total Bonus"]
const TOTAL_LINES := [Rect2(161, 4, 313, 1), Rect2(8, 4, 624, 1)]   # one column / two: below the lowest row
const TOTAL_DOWN := 11.0
const TOTAL_X := 170.0
const TOTAL_VALUE_X := 465.0
const TOTAL_BAND := Rect2(-4, -2, 648, 26)
## FUN_002c1b28: the run's EXP over its band.
const EXP_CODE := "#c#F#z"
const EXP_ARGS := [14, 2, 0.5, 0.75]
const EXP_BAND := Rect2(-4, 348, 648, 48)
const EXP_LABEL := [0x6000025, "TOTAL SOUL POINTS"]
const EXP_AT := Vector2(64, 356)
const EXP_VALUE_X := 576.0
## FUN_002c1cf0: the status panel, sliding left by P x 640.
const ST_LV := [0x6000066, "Lv."]
const ST_LV_AT := Vector2(48, 88)
const ST_LV_VALUE_X := 88.0
const ST_LIFE := [0x600006d, "Life"]
const ST_LIFE_AT := Vector2(64, 120)
const ST_ATTACK := [0x600006e, "Attack"]
const ST_ATTACK_AT := Vector2(64, 152)
const ST_SKILL_X := 152.0
const ST_SKILL_FORMAT := "%d\u007f"        # 0x7f: the font's percent sign
const ST_NAME := "$c14$z0.5/1.0/#X#Y%s"
const ST_NAME_AT := Vector2(160, 88)
const ST_NAME_SHADOW := "$c0#C#X#Y%s"
const ST_RULE := Rect2(40, 112, 220, 1)
const ST_BAND := Rect2(38, 178, 276, 32)
const ST_POINTS := [0x6000032, "STATUS POINTS"]
const ST_POINTS_AT := Vector2(48, 184)
const ST_POINTS_VALUE_X := 304.0
const ST_LIST_AT := Vector2(48, 220)
const ST_VALUE := Vector2(204, 225)        # each stat's value right-aligned, 40 apart
const ST_ADDED := Vector2(234, 8)          # "+%d" in the small font at 0.75
const ST_LEFT := 120.0                     # the blinking arrows (the vsync count & 8, the cursor's row): '\x18' with points added,
const ST_RIGHT := 208.0                    # '\x1a' with points left and the stat below 100
const ST_BLINK := 8
## The help box (FUN_00252ed0): the cursor's stat's text, the list's and the confirm or Start legend.
const HELP_STATS := [[0x600002e, "STR: Affects attack power."], [0x600002f, "DEX: Affects a variety of special effects."],
	[0x6000030, "VIT: Affects life."], [0x6000031, "LUC: May help to win the battle."]]
const HELP_SELECT := [0x6000035, "$Q58/: Select parameter"]
const HELP_CONFIRM := 7
const HELP_AUTO := 8
const HELP_X := 24.0
const HELP_LINE := 22.0
const HELP_RIGHT := 616.0
## The legends' texts: 7's and 8's, and the id 0 of every other kind's (both arcade builds), which sc3_text_get answers with " "
## (FUN_00293e00's out-of-range string, or DAT_004c0590 without the bank).
const HELP_TEXT_CONFIRM := [0x6000036, "$Q33/$Q34/$Q35/: Confirm"]
const HELP_TEXT_AUTO := [0x6000090, "START: Auto-allocate points"]
const HELP_BLANK := " "
## The legends' formats (B03 0x4d1d60, 0x4d1d70, 0x4d1d80, 0x4d1d98, 0x4d1da0, 0x4d1c78): `$Q18` .. `$Q21` are the console pad's
## button icons (below SysFont.ICON_FIRST, not drawn; their pen steps stay).
const HELP_KEYS_A := "$Q18$Q20 %s"
const HELP_KEYS_B := "$Q19$Q21 %s"
const HELP_KEYS_AB := "$Q18$Q20 %s $Q19$Q21 %s"
const HELP_FORMAT_2 := "%s %s"
const HELP_FORMAT_3 := "%s %s %s"
const HELP_FORMAT_1 := "%s"
## FUN_00252ed0's legend switch on the kind: its groups, each a list of lines [dy (from the texts' y), format, texts] right-aligned
## together on HELP_RIGHT (the group's widest line sets their x).
const HELP_LEGENDS := {
	1: [[[0.0, HELP_KEYS_A, [HELP_BLANK]], [HELP_LINE, HELP_KEYS_B, [HELP_BLANK]]]],
	2: [[[0.0, HELP_KEYS_B, [HELP_BLANK]]]],
	3: [[[0.0, HELP_KEYS_A, [HELP_BLANK]]]],
	4: [[[0.0, HELP_KEYS_A, [HELP_BLANK]], [HELP_LINE, HELP_KEYS_B, [HELP_BLANK]]]],
	5: [[[0.0, HELP_KEYS_AB, [HELP_BLANK, HELP_BLANK]]]],
	6: [[[0.0, HELP_KEYS_A, [HELP_BLANK]], [HELP_LINE, HELP_KEYS_B, [HELP_BLANK]]]],
	HELP_CONFIRM: [[[HELP_LINE, HELP_FORMAT_1, [HELP_TEXT_CONFIRM]]]],
	HELP_AUTO: [[[HELP_LINE, HELP_FORMAT_1, [HELP_TEXT_AUTO]]]],
	9: [[[HELP_LINE, HELP_FORMAT_2, [HELP_BLANK, HELP_BLANK]]]],
	10: [[[HELP_LINE, HELP_FORMAT_3, [HELP_BLANK, HELP_BLANK, HELP_BLANK]]]],
	0xb: [[[0.0, HELP_FORMAT_3, [HELP_BLANK, HELP_BLANK, HELP_BLANK]]], [[HELP_LINE, HELP_FORMAT_1, [HELP_BLANK]]],
		[[HELP_LINE * 2.0, HELP_FORMAT_1, [HELP_BLANK]]]],
	0xc: [[[0.0, HELP_FORMAT_1, [HELP_BLANK]]]],
	0xd: [[[0.0, HELP_FORMAT_3, [HELP_BLANK, HELP_BLANK, HELP_BLANK]]]],
	0xe: [[[0.0, HELP_FORMAT_3, [HELP_BLANK, HELP_BLANK, HELP_BLANK]]]],
}
const HELP_MIN_LINES := {1: 2, 4: 2, 9: 2, 10: 2, 0xc: 2, 0xd: 2, 0xe: 2, 0xb: 3}
const HELP_TOPS := {1: [408.0, 413.0], 2: [388.0, 392.0]}   # the lines -> the strip's top and the texts' y; else 368 / 371
const HELP_TOP := [368.0, 371.0]
const HELP_BOTTOM := 440.0
const HELP_MID := 220.0                    # the strip's middle: top / 2 + 220
const HELP_ALPHAS := [1.0, 1.0, 0.84999996, 0.84999996, 0.84999996, 0.84999996, 1.0, 1.0]

var run: LegendRun
var flow: GameFlow:                        # the arcade's flow, held weakly
	get:
		return _flow.get_ref() as GameFlow if _flow else null
var _flow: WeakRef
var text: BattleText                       # EffeLeve's LEVEL UP (FUN_002bbb28), the flow's letters by default
var make_change := Callable()              # FUN_002bf650's change screen: kind (0 choice, 1 power-up) -> an object with step(p, rep),
                                           # done() (its state 0xe), draws(f), sprites(), windows(); unset: none (state 0xe waits)
var state := ROWS                          # +0x58
var timer := 0.0                           # +0x2c
var prev := 0.0                            # +0x50
var lock := 0.0                            # +0x54
var tick := 0.0                            # +0x70: the count's line 0x2b below 0, then 4 (FUN_002bf220 zeroes it)
var left := 0                              # +0x74: the battle's sum still to count
var voice_idle := false                    # +0x78: the BGM's stream 0 was idle at an update (phase 5's victory jingle ended)
var shown_level := 0                       # +0x79
var start_level := 0                       # +0x7a
var pool0 := 0                             # +0x7b: the points the count gave (LegendRun.make_pool)
var pool := 0                              # +0x7c: the points still to place (the run's word DAT_00540a20 keeps pool0)
var added := PackedInt32Array([0, 0, 0, 0])   # +0x7d .. +0x80
var floors := PackedByteArray()            # +0x81 .. +0x84: the stats at the screen's start
var title: GameWindow                      # the base's +0x60
var message: GameWindow                    # +0x88
var skills: Skills                         # +0x8c
var list: GameWindow                       # +0x90
var clock: SecTimer                        # +0x94
var change: Object                         # +0x98
var frame_shown := false                   # +0x9c
var crowns := PackedByteArray()            # +0xa0 .. +0xac: made in state 6 (4 entries), each its visibility
var sparks := []                           # Spark
var music: MusicLine                       # the level-up line, null none
var frames := 0                            # the vsync count without a flow
var bgm: Bgm                               # the BGM's stream (FUN_00277998(0)): the flow's; null taken as idle


## FUN_002bf2a8: the title window, the start level and the battle's sum (FUN_00300588), the stats' floors, state 0.
func _init(r: LegendRun, f: GameFlow = null, bt: BattleText = null) -> void:
	run = r
	_flow = weakref(f) if f else null
	text = bt if bt else (f.text if f else null)
	bgm = f.bgm if f else null
	title = ResultsScreen.title_window(ResultsScreen.KIND_LEGEND)
	title.set_text(_text(TITLE), SysFont.LARGE, true, true, true)
	start_level = Legend.level(int(r.record.exp))
	shown_level = start_level
	left = r.battle_sum(r.battle)
	floors = PackedByteArray(r.record.stats)
	set_state(ROWS)


## One frame with the player's new pad bits `p` (the pad's +4: Start and the buttons) and its repeat word `rep` (+0xc: the
## directions; -1: `p`): RankKaBa's update (none while the screen dims), then
## its children's (a task made in the update runs in the same frame): the windows, DispSkil, the timer, the sparks, the level-up
## line and the change screen.
func step(p: int, rep := -1) -> void:
	frames += 1
	if rep < 0:
		rep = p
	if not (flow != null and flow.screen.dimming):
		_update(p, rep)
	for w in [title, message, list]:
		if w == null:
			continue
		var snd: int = w.step(rep if w == list else 0)
		if snd >= 0:
			_sub0_sound(snd)
		for n in w.take_sounds():
			_sub0_sound(n)
	if skills:
		for n in skills.step():
			_sub0_sound(n)
	if clock:
		clock.step()
	sparks = sparks.filter(func(s: Spark) -> bool: return s.step())
	if music and not music.step(flow):
		music = null
	if change:
		change.step(p, rep)


## FUN_002bfbc8.
func _update(p: int, rep: int) -> void:
	if flow and flow.challenger >= 0:                  # DAT_0041974c: a challenger's window freezes the screen
		if list:
			list.active = false
		if clock:
			clock.paused = true
		return
	if p & PAD_START and lock <= 0.0 and state != LEVEL:
		timer = 0.0
	if bgm == null or not bgm.busy():                  # FUN_00277998(0): the BGM's stream idle (its statuses 1 .. 4 busy)
		voice_idle = true
	prev = timer                                       # FUN_002bcc90
	lock -= 1.0
	if lock < 0.0:
		lock = 0.0
	timer -= 1.0
	match state:
		ROWS:                                          # FUN_002c0140
			_marks()
			if timer < 0.0:
				set_state(EXP_IN)
		EXP_IN:
			if timer < 0.0:
				set_state(COUNT)
		COUNT:
			_count(p)
		LEVEL:
			if timer < 0.0:
				set_state(GUIDE if run.battle == BATTLE_ONE else STATUS_IN)
		GUIDE:
			if timer < 0.0:
				message = null                         # killed at once (+0xe 4)
				set_state(STATUS_IN)
		STATUS_IN:                                     # FUN_002c0198
			if timer < STATUS_LINE and STATUS_LINE <= prev:
				_sub0_sound(LegendSummary.LINE_IN)
			if timer < 0.0 and 0.0 <= prev:
				_sub0_sound(LegendSummary.LINE_DOWN)
			if timer < 0.0:
				set_state(POINTS)
		POINTS:
			_points(p, rep)
		POINTS_END:
			_crowns()
			if timer < 0.0:
				run.answer = LegendRun.ANSWER_NONE
				set_state(_branch())
		NEXT, DONE:
			if timer < 0.0:
				set_state(state)
		REGISTER_OUT, REGISTER, NOTICE_OUT, NOTICE:
			if p & PAD_BUTTONS and lock <= 0.0:
				timer = SKIP
			if timer < 0.0:
				set_state({REGISTER_OUT: REGISTER, REGISTER: DONE, NOTICE_OUT: NOTICE, NOTICE: DONE}[state])
		CHANGE_OUT:
			if timer < 0.0:
				set_state(CHANGE)
		POWER_UP_OUT:
			if timer < 0.0:
				set_state(POWER_UP)
		CHANGE, POWER_UP:                              # FUN_002c32f0: the change screen's state 0xe
			if change and change.done():
				set_state(DONE)


## The state the screen goes to after the points (state 7's branch): LegendRun.change_kind.
func _branch() -> int:
	match run.change_kind():
		LegendRun.Change.NOTICE:
			return NOTICE_OUT
		LegendRun.Change.CHOICE:
			return CHANGE_OUT
		LegendRun.Change.POWER_UP:
			return POWER_UP_OUT
		LegendRun.Change.REGISTER:
			return REGISTER_OUT
	return NEXT


## FUN_002c01f0 / FUN_002c0308: a row's slide reaching the screen (0x29) and landing (0x2a) as the timer passes its mark, for the
## marks' rows above 0 (LegendSummary's marks).
func _marks() -> void:
	var words: Array = _row_words()
	for k in 2:
		for i in LegendSummary.MARKS:
			if int(words[MARK_WORDS[i]]) <= 0:
				continue
			var top := LegendSummary.MARK_DOWN if k else LegendSummary.MARK_IN
			var t := EeMem.f(EeMem.f(top - i * LegendSummary.MARK_GAP) * LegendSummary.MARK_STEP)
			if timer < t and t <= prev:
				_sub0_sound(LegendSummary.LINE_DOWN if k else LegendSummary.LINE_IN)


## FUN_002c04b8: the battle's sum counts into the EXP (LegendRun.exp_chunk a frame, all of it on Start once the lock ran out),
## line 0x2b each time the tick runs below 0, LEVEL UP on each new level; then, once the BGM's stream was idle (+0x78: phase 5's
## victory jingle over) and the narrator's stream 1 is (FUN_00277998(1), taken as idle [L: idle at the end of all three captured
## counts]) or the timer ran out, the status points of the levels gained (FUN_00300698, the screen's copy +0x7c too) and state 3.
func _count(p: int) -> void:
	if left != 0:
		var chunk := left
		if not (p & PAD_START) or lock > 0.0:
			chunk = LegendRun.exp_chunk(run.battle_sum(run.battle), left)
		run.add_exp(chunk)
		left -= chunk
		tick -= 1.0
		if tick < 0.0:
			_sub0_sound(LegendSummary.LINE_COUNT)
			tick = LegendSummary.TICK
		var lv := Legend.level(int(run.record.exp))
		if lv > shown_level:
			shown_level = lv
			if text:
				text.level_up()
		if left != 0:
			return
	if not voice_idle and timer >= 0.0:
		return
	pool0 = run.make_pool()
	pool = pool0
	set_state(LEVEL)


## FUN_002c0660: the crowns, Start's auto-allocation, the cursor's stat up (RIGHT, points left, below 100) or down (LEFT, above
## its floor) with line 0x2c and a spark, the screen's pool +0x7c down or up; the end (the timer at 0, no points given, every stat
## at 100, or no points left and a new button): the rest allocated, line 0, state 7.  The end reads the stats from before this
## frame's input.
func _points(p: int, rep: int) -> void:
	_crowns()
	if p & PAD_START:
		_auto()
	var stats := PackedByteArray(run.record.stats)
	var i := list.cursor if list else 0
	if rep & Pad.RIGHT:
		if pool != 0 and stats[i] < STAT_MAX:
			run.add_stat(i, 1)
			pool -= 1
			added[i] += 1
			_sub0_sound(LINE_POINT)
			_spark(SPARK_AT + Vector2(0, STAT_STEP * i), true)
	elif rep & Pad.LEFT:
		if floors[i] < stats[i]:
			run.add_stat(i, -1)
			pool += 1
			added[i] -= 1
			_sub0_sound(LINE_POINT)
			_spark(SPARK_AT + Vector2(0, STAT_STEP * i), false)
	var full := true
	for s in stats:
		full = full and s >= STAT_MAX
	if not ((clock and clock.seconds == 0) or pool0 == 0 or full):
		if pool != 0 or not (p & PAD_BUTTONS):
			return
	_auto()
	_sub0_sound(LINE_DONE)
	set_state(POINTS_END)


## FUN_002c0d28: the points left to the lowest stats (LegendRun.distribute), line 0x2c and a spark on each stat raised.
func _auto() -> void:
	if pool == 0:
		return
	var add := run.distribute(pool)
	for i in STATS:
		pool -= add[i]
		added[i] += add[i]
		if add[i] > 0:
			_sub0_sound(LINE_POINT)
			_spark(SPARK_AT + Vector2(0, STAT_STEP * i), true)


## FUN_002c0098: while the list stands, a crown on each stat at 100.
func _crowns() -> void:
	if crowns.is_empty() or list == null or list.state() != GameWindow.STANDING:
		return
	for i in STATS:
		crowns[i] = 1 if run.record.stats[i] >= STAT_MAX else 0


## FUN_002bf880: state `s`, its timer and lock, and its set-up.
func set_state(s: int) -> void:
	state = s
	var tl: Array = TIMERS[s] if s < TIMERS.size() else [0.0, KEEP]
	timer = tl[0]
	if tl[1] != KEEP:
		lock = tl[1]
	match s:
		LEVEL:
			if start_level < shown_level and music == null:
				music = MusicLine.new(MUSIC_LINE, flow)
		GUIDE:
			message = _message(GUIDE_TEXT)
		STATUS_IN:                                     # FUN_002bf380 and FUN_002c0f90
			list = stat_list(LIST_RECT)
			list.active = true
			skills = Skills.new(run)
		POINTS:                                        # FUN_002bf6d8, FUN_002bf548, FUN_002bf5b0
			crowns = PackedByteArray([0, 0, 0, 0])
			clock = SecTimer.new(TIMER_AT, TIMER_SECONDS)
			frame_shown = true
		POINTS_END:
			if list:
				list.active = false
			if clock:
				clock.paused = true
		REGISTER_OUT, NOTICE_OUT, CHANGE_OUT, POWER_UP_OUT:
			crowns.fill(0)
			skills = null
			clock = null
			frame_shown = false
		REGISTER:
			message = _message(REGISTERED)
		NOTICE:
			message = _message(NOTICED)
		CHANGE:
			_change(0)
		POWER_UP:
			_change(1)


## FUN_002bf490: a message window centred on (320, 248).
func _message(t: Array) -> GameWindow:
	var w := GameWindow.around_text(MESSAGE_AT, _text(t), SysFont.shared(), SysFont.MEDIUM, true, GameWindow.ANIM_HEIGHT,
			GameWindow.STYLE_RING, true)
	w.panel_sound = true
	return w


## FUN_002bf650: the change screen of kind `kind` against this battle's record (none for a generated opponent).
func _change(kind: int) -> void:
	if (run.entries[run.battle] & 0x7f) > 0 and make_change.is_valid():
		change = make_change.call(kind)


func _spark(at: Vector2, up: bool) -> void:
	var s := Spark.new(at, up)
	sparks.append(s)


## The task is done (FUN_00386d78: state 8 or 0xf).
func done() -> bool:
	return state == NEXT or state == DONE


## The kill (FUN_002bf358): the flow's fighters rebuilt (FUN_002baa88).
func end() -> void:
	if flow:
		flow._rebuild_characters()


func _ticks() -> int:
	return flow.ticks if flow else frames


func _row_words() -> Array:
	var b := run.battle - 1
	return run.rows[b] if b >= 0 and b < run.rows.size() else []


## The rows' values in their drawn order (FUN_002c1290).
func row_values() -> PackedInt32Array:
	var words := _row_words()
	var out := PackedInt32Array()
	for ws in ROW_WORDS:
		var v := 0
		for k in ws:
			v += int(words[k]) if k < words.size() else 0
		out.append(v)
	return out


## The frame's draws (FUN_002c0ff8, BattleText's {text} / {tri} / {kanji}) on the font `f`, then DispSkil's, the timer's and
## the change screen's.
func draws(f: SysFont) -> Array:
	var w := ResultsScreen._Writer.new(f)
	var st := w.start()
	match state:
		ROWS:
			_rows(w, st, EeMem.f(timer / LegendSummary.SPEED))
		EXP_IN:
			_rows(w, st, 0.0)
			_exp(w, st, EeMem.f(timer / 10.0))
		COUNT, LEVEL:
			_rows(w, st, 0.0)
			_exp(w, st, 0.0)
		STATUS_IN:
			_status(w, st, EeMem.f(timer / 30.0))
		POINTS, POINTS_END, NEXT:
			_status(w, st, 0.0)
			_help(w)
		REGISTER_OUT, NOTICE_OUT, CHANGE_OUT, POWER_UP_OUT:
			_status(w, st, EeMem.f(1.0 - EeMem.f(timer / 50.0)))
	var out := w.out
	if skills:
		out.append_array(skills.draws(f))
	if clock:
		out.append_array(clock.draws(f))
	if change:
		out.append_array(change.draws(f))
	return out


## FUN_002c1290: the rows above 0 (one column of up to 8 rows at x 170, else two from x 16), each sliding in from the right by
## its index; "No Bonus" when the sum is below 1, else, once landed, the rule, "Total Bonus" and the sum counted so far.
func _rows(w: ResultsScreen._Writer, st: SysFont.State, p: float) -> void:
	var values := row_values()
	var n := 0
	var sum := 0
	for v in values:
		if v > 0:
			n += 1
			sum += v
	var one := n < ROW_COLUMN + 1
	var x0: float = ROW_X[0 if one else 1]
	var y := ROW_Y
	var ymax := ROW_Y
	var col := 0
	w.apply(st, "#F", [0])
	for i in values.size():
		if values[i] <= 0:
			continue
		var x := maxf(EeMem.f(p * ROW_SPAN - (ROW_LAST - i) * ROW_GAP), 0.0) + x0
		w.apply(st, "$P1")
		w.plain(st, Vector2(x, y), _text(ROW_NAMES[i]))
		w.apply(st, "$P0")
		var v := "%d" % values[i]
		var width := w.f.advance(st, v).x
		w.apply(st, "#z", [ROW_VALUE_FIT / width if width > ROW_VALUE_FIT else 1.0, 1.0])
		w.plain(st, Vector2(x + ROW_VALUE.x, y + ROW_VALUE.y), v, true)
		w.apply(st, "#z", [1.0, 1.0])
		w.slant(Rect2(x + ROW_BAR.position.x, y + ROW_BAR.position.y, ROW_BAR.size.x, ROW_BAR.size.y), BAR_COLOUR, BAR_K, 0)
		y += ROW_STEP
		ymax = maxf(ymax, y)
		col += 1
		if col > ROW_COLUMN - 1:
			x0 += ROW_COLUMN_GAP
			y = ROW_Y
			col = 0
	if sum < 1:
		var x := maxf(EeMem.f(p * ROW_SPAN - NO_BONUS_OFF), 0.0)
		w.centred(st, Vector2(x + NO_BONUS_AT.x, NO_BONUS_AT.y), _text(NO_BONUS))
		w.band(Rect2(x + NO_BONUS_BAND.position.x, NO_BONUS_BAND.position.y, NO_BONUS_BAND.size.x, NO_BONUS_BAND.size.y),
				ResultsScreen.PANEL_COLOUR, Color(0, 0, 0, 0))
	elif p <= 0.0:
		var r: Rect2 = TOTAL_LINES[0 if one else 1]
		w.line(Rect2(r.position.x, ymax + r.position.y, r.size.x, r.size.y), 0.0)
		var ty := ymax + TOTAL_DOWN
		w.apply(st, "$P1")
		w.plain(st, Vector2(TOTAL_X, ty), _text(TOTAL))
		w.apply(st, "$P0")
		w.plain(st, Vector2(TOTAL_VALUE_X, ty + ROW_VALUE.y), "%d" % (run.battle_sum(run.battle) - left), true)
		w.apply(st, "$P1")
		w.band(Rect2(TOTAL_BAND.position.x, ty + TOTAL_BAND.position.y, TOTAL_BAND.size.x, TOTAL_BAND.size.y),
				ResultsScreen.PANEL_COLOUR, Color(0, 0, 0, 0))


## FUN_002c1b28: TOTAL SOUL POINTS and the run's EXP, sliding in from the right by P x 640 (its band in place).
func _exp(w: ResultsScreen._Writer, st: SysFont.State, p: float) -> void:
	w.apply(st, EXP_CODE, EXP_ARGS)
	var x := maxf(EeMem.f(p * 640.0), 0.0)
	var exp := int(run.record.exp)
	if exp <= 0:
		return
	w.band(EXP_BAND, ResultsScreen.PANEL_COLOUR, Color(0, 0, 0, 0), 1.0, 0.0)
	w.plain(st, Vector2(x + EXP_AT.x, EXP_AT.y), _text(EXP_LABEL))
	w.apply(st, ResultsScreen.PITCH, [0])
	w.plain(st, Vector2(x + EXP_VALUE_X, EXP_AT.y), "%d" % exp, true)
	w.apply(st, ResultsScreen.PITCH, [1])


## FUN_002c1cf0: the level, Life and Attack, the run's name, STATUS POINTS and the pool, the list window moved along, and while it
## stands the stats' values, the points added and the cursor's arrows (the list's codes set on the way: 7 on the cursor's stat
## below 100, 8 on the stats at 100).  Its level is FUN_003004d8(0)'s, which refreshes the run record's Lv (+2) from its EXP: the
## next battle's pool (FUN_00300698) counts from it.
func _status(w: ResultsScreen._Writer, st: SysFont.State, p: float) -> void:
	var x := minf(EeMem.f(-p * 640.0), 0.0)
	var stats: PackedByteArray = run.record.stats
	w.text(st, Vector2(x + ST_LV_AT.x, ST_LV_AT.y), _text(ST_LV))
	w.text(st, Vector2(x + ST_LIFE_AT.x, ST_LIFE_AT.y), _text(ST_LIFE))
	w.text(st, Vector2(x + ST_ATTACK_AT.x, ST_ATTACK_AT.y), _text(ST_ATTACK))
	w.apply(st, ResultsScreen.PITCH, [0])
	w.text(st, Vector2(x + ST_LV_VALUE_X, ST_LV_AT.y), "%d" % run.level())   # FUN_003004d8(0): the run's Lv refreshed from its EXP
	w.text(st, Vector2(x + ST_SKILL_X, ST_LIFE_AT.y), ST_SKILL_FORMAT % Legend.skill_value(Legend.LIFE, stats))
	w.text(st, Vector2(x + ST_SKILL_X, ST_ATTACK_AT.y), ST_SKILL_FORMAT % Legend.skill_value(Legend.ATTACK, stats))
	w.apply(st, ResultsScreen.PITCH, [1])
	w.apply(st, ST_NAME, [x + ST_NAME_AT.x, ST_NAME_AT.y, run.entry_name])
	w.apply(st, ST_NAME_SHADOW, [ResultsScreen.BLACK, x + ST_NAME_AT.x + ResultsScreen.SHADOW.x,
			ST_NAME_AT.y + ResultsScreen.SHADOW.y, run.entry_name])
	w.apply(st, "#C$z1.0/1.0", [ResultsScreen.GREY])
	w.apply(st, "#C", [ResultsScreen.GREY])
	w.line(ST_RULE, x)
	w.band(Rect2(x + ST_BAND.position.x, ST_BAND.position.y, ST_BAND.size.x, ST_BAND.size.y), ResultsScreen.PANEL_COLOUR,
			Color(0, 0, 0, 0))
	w.plain(st, Vector2(x + ST_POINTS_AT.x, ST_POINTS_AT.y), _text(ST_POINTS))
	w.apply(st, "#P$c4", [0])
	w.plain(st, Vector2(x + ST_POINTS_VALUE_X, ST_POINTS_AT.y), "%d" % pool, true)
	w.apply(st, "#P$c0", [1])
	if list == null:
		return
	list.move(Vector2(x + ST_LIST_AT.x, ST_LIST_AT.y))
	if list.state() != GameWindow.STANDING:
		return
	w.apply(st, ResultsScreen.PITCH, [0])
	var blink := (_ticks() & ST_BLINK) != 0 and list.active
	for i in STATS:
		var y := ST_VALUE.y + STAT_STEP * i
		w.apply(st, "#C", [ResultsScreen.GREY])
		if stats[i] < STAT_MAX:
			if list.cursor == i:
				if list.active:
					w.apply(st, "#C", [_colour_word(SysFont.highlight(_ticks()))])
				list.set_code(i, GameWindow.CODE_ACTIVE)
		else:
			w.apply(st, "#C", [_colour_word(SysFont.TEXT_DARK)])
			list.set_code(i, GameWindow.CODE_DARK_ACTIVE)
		w.plain(st, Vector2(x + ST_VALUE.x, y), "%d" % stats[i], true)
		if added[i] != 0:
			w.apply(st, "$s$z0.75/0.75/")
			w.plain(st, Vector2(x + ST_ADDED.x, y + ST_ADDED.y), "+%d" % added[i])
			w.apply(st, "$m$z1.0/1.0/")
		if blink and list.cursor == i:
			if added[i] != 0:
				w.plain(st, Vector2(x + ST_LEFT, y), char(0x18))
			if pool != 0 and stats[i] < STAT_MAX:
				w.plain(st, Vector2(x + ST_RIGHT, y), char(0x1a))
	w.apply(st, "#C", [ResultsScreen.GREY])
	w.apply(st, ResultsScreen.PITCH, [1])


## FUN_002c2510: the help box on the cursor's stat.
func _help(w: ResultsScreen._Writer) -> void:
	w.out.append_array(stat_help(w.f, list.cursor if list else 0, pool))


## FUN_002c2510 / FUN_002c5898: the help box on the stat `i` (its help and the select line), the Start legend while `pool`
## points are left, else the confirm legend.
static func stat_help(f: SysFont, i: int, pool: int) -> Array:
	return help_box(f, [_text(HELP_STATS[i]), _text(HELP_SELECT), null], HELP_CONFIRM if pool == 0 else HELP_AUTO)


## FUN_002c0f90 / FUN_002c38c8: the four stats' list window over `r` (type 4, style 3, the block's top 0, the medium font at
## proportional pitch, the cursor's sound flag 2), its pad not set.
static func stat_list(r: Rect2) -> GameWindow:
	var w := GameWindow.new(r, [GameWindow.UNSET, GameWindow.UNSET], GameWindow.ANIM_HEIGHT, GameWindow.STYLE_RING)
	w.set_list(STAT_NAMES.map(func(t: Array) -> String: return _text(t)))
	w.font = SysFont.MEDIUM
	w.prop = true
	w.top = LIST_TOP
	w.cursor_sound = true
	return w


## FUN_00252ed0's draws: the black strip over the screen's bottom (its top by the lines: the texts' line feeds plus the mode, at
## least the kind's minimum) and the texts `texts` ([t0, t1, t2], null for none) stacked from x 24 on the second text engine, then
## the kind's legend (help_legends) right-aligned on 616.  Only 7's and 8's show a text: the other kinds' are blanks after the
## console pad's button icons.
static func help_box(f: SysFont, texts: Array, kind: int) -> Array:
	var t0 = texts[0] if texts.size() > 0 else null
	var t1 = texts[1] if texts.size() > 1 else null
	var t2 = texts[2] if texts.size() > 2 else null
	if t0 == null and kind == 0:
		return []
	var mode := 0
	var minimum := 0
	if t1 == null:
		if t2 == null:
			mode = 1
			minimum = HELP_MIN_LINES.get(kind, 1)
	else:
		mode = 2 if t2 == null else 3
	var a: String = (t0 if t0 != null else "") if mode > 0 else ""
	var b: String = (t1 if t1 != null else "") if mode > 1 else ""
	var lines := maxi(a.count("\n") + b.count("\n") + mode, minimum)
	var tops: Array = HELP_TOPS.get(lines, HELP_TOP)
	var top: float = tops[0]
	var ty: float = tops[1]
	var mid := top * 0.5 + HELP_MID
	var w := ResultsScreen._Writer.new(f)
	var pts := PackedVector2Array([Vector2(0, top), Vector2(640, top), Vector2(0, mid), Vector2(640, mid), Vector2(0, mid),
		Vector2(640, mid), Vector2(0, HELP_BOTTOM), Vector2(640, HELP_BOTTOM)])
	var cols := PackedColorArray()
	for al in HELP_ALPHAS:
		cols.append(ResultsScreen.gs(Color(0, 0, 0, al)))
	w.strip(pts, cols)
	var y := ty
	if mode > 0:
		w.kanji(Vector2(HELP_X, y), a, KanjiFont.State.new())
	if mode >= 2:
		y += (a.count("\n") + 1) * HELP_LINE
		w.kanji(Vector2(HELP_X, y), b, KanjiFont.State.new())
	if mode == 3 and t2 != null:
		y += (b.count("\n") + 1) * HELP_LINE
		w.kanji(Vector2(HELP_X, y), t2, KanjiFont.State.new())
	var kf := KanjiFont.shared()
	for group in help_legends(kind):
		var width := 0.0                       # FUN_00191328's width; a group's lines share the widest one's x
		for l in group:
			width = maxf(width, kf.advance(l[1], KanjiFont.State.new()) if kf.ok else 0.0)
		for l in group:
			w.kanji(Vector2(HELP_RIGHT - width, ty + float(l[0])), l[1], KanjiFont.State.new())
	return w.out


## The legend of the help kind `kind` (HELP_LEGENDS) as its groups of lines [dy, text], the formats filled; [] for a kind without.
static func help_legends(kind: int) -> Array:
	var out := []
	for group in HELP_LEGENDS.get(kind, []):
		var lines := []
		for l in group:
			lines.append([l[0], l[1] % l[2].map(func(t) -> String: return t if t is String else _text(t))])
		out.append(lines)
	return out


## The sprites of the frame ({sheet, index, at, half, colour, turn, flip}, the results pack's: LegendNameEntry.SHEET_RESULTS):
## the crowns, the timer's frame, the sparks (RankKaBa's and DispSkil's) and the change screen's.
func sprites() -> Array:
	var out := []
	for i in crowns.size():
		if crowns[i]:
			out.append(sprite(CROWN_SPRITE, CROWN_AT + Vector2(0, STAT_STEP * i), CROWN_HALF))
	if frame_shown:
		out.append(sprite(FRAME_SPRITE, FRAME_AT, FRAME_HALF))
	for s in sparks:
		out.append_array(s.sprites())
	if skills:
		for s in skills.sparks:
			out.append_array(s.sprites())
	if change:
		out.append_array(change.sprites())
	return out


static func sprite(index: int, at: Vector2, half: Vector2, colour := Color.WHITE, flip := 0) -> Dictionary:
	return {sheet = LegendNameEntry.SHEET_RESULTS, index = index, at = at, half = half, colour = colour, turn = 0.0, flip = flip}


## The windows of the frame, in their creation order: the title, the message, the list and the change screen's.
func windows() -> Array[GameWindow]:
	var out: Array[GameWindow] = []
	for w in [title, message, list]:
		if w:
			out.append(w)
	if change:
		out.append_array(change.windows())
	return out


## FUN_0027c8c8(0, n) [B03 0x27c310]: the global bank's sub-bank 0 entry `n` through the flow (GameFlow._sub0_sound).
func _sub0_sound(n: int) -> void:
	if flow:
		flow._sub0_sound(n)


static func _text(t: Array) -> String:
	return TextBank.shared().text(t[0], t[1])


## A text colour as the `#C` word (0xAABBGGRR).
static func _colour_word(c: Color) -> int:
	return (c.a8 << 24) | (c.b8 << 16) | (c.g8 << 8) | c.r8


## A stat's or a grade's spark (EffeStUp, class 0x4d74f8, vtable 0x4b6bc0: init FUN_002c5b58, update FUN_002c5ca8): two of the
## results pack's sprite 1 (8 half) 8 apart, for 30 frames: each at f = (0.75 t + 8 k) mod 16 below its start (up) or above it
## upside down (down), white (up) or cyan (down), its alpha the fade (in over the first 5 frames, out over the last 10) x
## sin(f / 64 turns).
class Spark:
	const LIFE := 30.0
	const SPRITE := 1
	const HALF := Vector2(8, 8)
	const GAP := 8.0
	const SPEED := 0.75
	const SPAN := 16.0
	const FADE_IN := 25.0
	const FADE_IN_FRAMES := 5.0
	const FADE_OUT := 10.0
	var at := Vector2.ZERO
	var up := true
	var t := LIFE
	var look := []                         # the two sprites' [y, colour] of the last update

	func _init(p: Vector2, rise: bool) -> void:
		at = p
		up = rise

	## One update; false when it died (below 0: +0xe 4, gone before the draw).
	func step() -> bool:
		var a := 1.0
		if t > FADE_IN:
			a = 1.0 - (t - FADE_IN) / FADE_IN_FRAMES
		elif t < FADE_OUT:
			a = t / FADE_OUT
		look = []
		for k in 2:
			var f := fmod(t * SPEED + k * GAP, SPAN)
			var y := at.y + f if up else at.y - f + SPAN
			look.append([y, Color(1.0 if up else 0.0, 1.0, 1.0, a * sin(f * 0.25 * 0.0625 * TAU))])
		t -= 1.0
		return t >= 0.0

	func sprites() -> Array:
		var out := []
		for l in look:
			out.append(LegendResult.sprite(SPRITE, Vector2(at.x, l[0]), HALF, l[1], 0 if up else 2))
		return out


## The skills' grades (DispSkil, class 0x4d74c8, vtable 0x4b6ec0: create FUN_002c0f90 / FUN_002bb978, init FUN_002c6048, update
## FUN_002c6168, draw FUN_002c6300): the ten skills' grades (FUN_002fe2f0) of the run's stats, each row with a grade above 0 on
## a black bar, sliding in from the right over 20 frames (from the left with its x below 320); a grade that rose or fell makes
## a spark and the line 0x2f.  A Legend bout's entrances (phase 7) show each fighter's own (`entrance`), under a title.
class Skills:
	const AT := Vector2(392, 72)           # BATTLE RESULT's +0x50 / +0x54 ...
	const STEP := 26.0                     # ... and its row step +0x58
	const ENTRANCE_X := [32.0, 378.0]      # phase 7's by the fighter's screen slot
	const ENTRANCE_Y := 32.0
	const ENTRANCE_STEP := 30.0            # FUN_002bbd80's defaults: the step, the title (+0x5c) on
	const TITLE := [0x6000027, "SKILL:"]
	const TITLE_LINE := Rect2(-8, 24, 246, 1)
	const MIDDLE := 320.0
	const SLIDE_FRAMES := 20.0
	const SLIDE := 320.0
	const IDS := [Legend.AUTO_COUNTER, Legend.COUNTER_PREVENTION, Legend.GUARD_DAMAGE, Legend.LIFE_DRAIN, Legend.IMPACT_RECOVERY,
		Legend.AUTO_BREAK, Legend.AUTO_THROW_ESCAPE, Legend.RING_OUT_PREVENTION, Legend.REGENERATION, Legend.POISON]
	const NAMES := [[0x600000e, "Auto-Counter"], [0x6000012, "Counter Prevention"], [0x600000f, "Guard Damage"],
		[0x6000077, "Life Drain"], [0x6000076, "Impact Recovery"], [0x6000011, "Auto-Break"], [0x6000014, "Auto-Throw Escape"],
		[0x6000015, "Ring Out Prevention"], [0x6000079, "Regeneration"], [0x6000078, "Poison"]]
	## FUN_002fe2f0's steps on the skill's base: grade 1, then 2 .. 8 from these.
	const GRADE_STEPS := [20, 40, 60, 80, 100, 150, 200]
	const BASE_MIN := 2
	## FUN_002fe3b0 / FUN_002fe4e0: the grade's text and palette (1 and the others: "E", palette 0).
	const GRADE_TEXTS := {2: [0x600001a, "D"], 3: [0x6000019, "C"], 4: [0x6000018, "B"], 5: [0x6000017, "A"], 6: [0x6000016, "\u000f"],
		7: [0x600007d, "\u000f\u000f"], 8: [0x600007e, "\u000f\u000f\u000f"]}
	const GRADE_OTHER := [0x600001b, "E"]
	const PALETTES := {2: 1, 3: 4, 4: 3, 5: 2, 6: 0xe, 7: 0xe, 8: 0xe}
	## FUN_002c67d0: the grade's scale and offset.
	const GRADE_LOOKS := {6: ["$z0.625/0.625/", Vector2(-4, -4)], 7: ["$z0.375/0.625/", Vector2(-5, -4)],
		8: ["$z0.25/0.625/", Vector2(-6, -4)]}
	const GRADE_LOOK := ["$z0.5/0.5/", Vector2.ZERO]
	const GRADE_X := 198.0
	const NAME_X := 4.0
	const TEXT_DOWN := 4.0
	const NAME_FIT := 174.0
	const BAR := Vector2(230, 15)
	const BAR_DOWN := 12.0
	const BAR_FLAGS := 3                   # x at 320 or more: the bars lean left (flags 3), the panel slides from the right;
	const BAR_FLAGS_LEFT := 2              # else flags 2, from the left
	var run: LegendRun                     # its record's stats, or
	var own := PackedByteArray()           # these (`entrance`)
	var at := AT
	var gap := STEP
	var titled := false                    # +0x5c
	var t := SLIDE_FRAMES                  # +0x2c
	var grades := PackedInt32Array()       # +0x64 .. +0x6d
	var sparks := []                       # LegendResult.Spark

	func _init(r: LegendRun, stats := PackedByteArray()) -> void:
		run = r
		own = stats
		grades = current()

	## Phase 7's panel of the fighter on the screen slot `slot` with the stats `stats` (FUN_002bb978 in sc3_phase7_handler).
	static func entrance(stats: PackedByteArray, slot: int) -> Skills:
		var s := Skills.new(null, stats)
		s.at = Vector2(ENTRANCE_X[slot & 1], ENTRANCE_Y)
		s.gap = ENTRANCE_STEP
		s.titled = true
		return s

	## FUN_002fe890: a skill's base on the stats (STR, DEX, VIT, LUC).
	static func base(skill: int, s: PackedByteArray) -> int:
		match skill:
			Legend.AUTO_COUNTER:
				return (s[0] + s[1]) / 2
			Legend.COUNTER_PREVENTION, Legend.AUTO_BREAK, Legend.REGENERATION:
				return s[3]
			Legend.GUARD_DAMAGE, Legend.IMPACT_RECOVERY, Legend.AUTO_THROW_ESCAPE:
				return s[1]
			Legend.LIFE_DRAIN:
				return (s[2] + s[1]) / 2
			Legend.RING_OUT_PREVENTION:
				return (s[2] + s[3]) / 2
			Legend.POISON:
				return (s[0] + s[3]) / 2
			Legend.ATTACK:
				return s[0]
			Legend.LIFE:
				return s[2]
		return 0

	## FUN_002fe2f0: 0 below a base of 2 or for a skill of value 0, else 1 .. 8 by the base.
	static func grade(skill: int, s: PackedByteArray) -> int:
		var b := base(skill, s)
		if b < BASE_MIN or Legend.skill_value(skill, s) == 0:
			return 0
		var g := 1
		for step in GRADE_STEPS:
			if b >= step:
				g += 1
		return g

	func current() -> PackedInt32Array:
		var out := PackedInt32Array()
		for id in IDS:
			out.append(grade(id, run.record.stats if run != null else own))
		return out

	## FUN_002c6168: the slide, then the grades against the last ones (a spark at each shown row's grade, line 0x2f once for any
	## rise and once for any fall); its sparks' updates (its children).  -> the sub-bank 0 entries.
	func step() -> Array:
		t = maxf(t - 1.0, 0.0)
		var now := current()
		var y := at.y + gap
		var rose := false
		var fell := false
		for i in now.size():
			if now[i] == 0:
				continue
			var place := Vector2(at.x + GRADE_X, y)
			y += gap
			if grades[i] < now[i]:
				rose = true
				sparks.append(LegendResult.Spark.new(place, true))
			if now[i] < grades[i]:
				fell = true
				sparks.append(LegendResult.Spark.new(place, false))
		var lines := []
		if rose:
			lines.append(LegendResult.LINE_GRADE)
		if fell:
			lines.append(LegendResult.LINE_GRADE)
		grades = now
		sparks = sparks.filter(func(s: LegendResult.Spark) -> bool: return s.step())
		return lines

	## FUN_002c6300.
	func draws(f: SysFont) -> Array:
		var w := ResultsScreen._Writer.new(f)
		var st := SysFont.State.new()
		w.apply(st, "#C", [ResultsScreen.GREY])
		w.apply(st, "$P1")
		var left := at.x < MIDDLE
		var x := at.x + t * SLIDE / SLIDE_FRAMES * (-1.0 if left else 1.0)
		var y := at.y + gap
		for i in IDS.size():
			var g := grades[i]
			if g == 0:
				continue
			w.slant(Rect2(x, y + BAR_DOWN, BAR.x, BAR.y), LegendResult.BAR_COLOUR, LegendResult.BAR_K,
					BAR_FLAGS_LEFT if left else BAR_FLAGS)
			w.apply(st, "$m$z1.0/1.0/#c", [0])
			var name := LegendResult._text(NAMES[i])
			var nw := f.advance(st, name).x
			w.apply(st, "#z", [NAME_FIT / nw if nw > NAME_FIT else 1.0, 1.0])
			w.plain(st, Vector2(x + NAME_X, y + TEXT_DOWN), name)
			w.apply(st, "$l#c", [PALETTES.get(g, 0)])
			var look: Array = GRADE_LOOKS.get(g, GRADE_LOOK)
			w.apply(st, look[0])
			w.plain(st, Vector2(x + GRADE_X, y + TEXT_DOWN) + look[1], LegendResult._text(GRADE_TEXTS.get(g, GRADE_OTHER)))
			y += gap
		if titled and at.y + gap * 1.5 < y:                # a row at least
			w.apply(st, "$m$z1.0/1.0/#c", [0])
			w.text(st, Vector2(x, at.y), LegendResult._text(TITLE))
			w.line(Rect2(Vector2(x, at.y) + TITLE_LINE.position, TITLE_LINE.size), 0.0)
		return w.out


## FUN_001b2d28(id): the music line task (one at a time, DAT_00422d48: a new one kills the last; init B03 0x1b2c00, update
## FUN_001b2c30): the music down to 0 over 60 frames at its start, the narrator's line `id` streamed on its sixth update (the
## frame count +0x28 at 5: FUN_00276e48 [B03], no gate, at the fixed level 0.81 (0x3f4f5c28: BattleText.SOUND_MUSIC,
## SoundBus.music_vol; its second argument, the stream channel, 2 instead of 1 when DAT_0041971e is 0x1b, DAT_00419728 5 and
## DAT_0041971a 0, not ported; its stop of the narrator's stream FUN_0027c860 neither), and the music back to 0.343 (0x3eaf9db1) over 180 frames once the
## count reaches the line's length (the table DAT_00422b50 [id]: 0x100 200, 0x101 240, 0x102 200), the task's end.  [C code]
class MusicLine:
	const AT := 5
	const LENGTHS := {0x100: 200, 0x101: 240, 0x102: 200}
	const DOWN := 60
	const BACK := 0.343
	const UP := 180
	var id := 0
	var frame := 0                         # +0x28

	func _init(n: int, flow: GameFlow) -> void:
		id = n
		if flow:
			flow.bgm.fade(-1.0, 0.0, DOWN, false)

	## One update; false at its end.
	func step(flow: GameFlow) -> bool:
		var n := frame
		frame += 1
		if n == AT:
			if flow:
				flow.sounds.append(Vector3i(BattleText.SOUND_MUSIC, id, 0))
		elif n > AT and n >= int(LENGTHS.get(id, 0)):
			if flow:
				flow.bgm.fade(-1.0, BACK, UP, false)
			return false
		return true
