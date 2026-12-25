class_name LegendSummary
extends RefCounted
## The Legend mode's results task RankKarm (ResuMana kind 2 in scene 0x36, class 0x4b6d10 [B03]: object init FUN_002be068, init
## FUN_002be0c0, update FUN_002be5f0, draw FUN_002beb40, state FUN_002be378; docs/03 2.4 "The Legend summary").  After battle 8:
## the run's name, level, four stats and SOUL POINTS slide in from the right (state 0, 50 frames, the rows' lines 0x29 / 0x2a), the
## run's EXP counts up (state 1); a run that registers (the change screen asked nothing, LegendRun.answer 0: the record of battle 8
## beaten with its EXP, docs/04 2.2.2) gets "Congratulations!" with music 0x178 (state 2, 300 frames, EffeCong), the texts slide out
## and the screen fades to black (state 3), the name entry NameEntr (state 4, LegendNameEntry), the fade back with the texts
## sliding in and the registration FUN_00300890 at its end (state 5); then (or at once for an answered change) the hint window
## (state 6, 600 frames: texts 0x600009a .. 9d by battle 8's outcome and the answer) and the ranking name entry of the run's EXP
## (FUN_001a25a8, GameFlow.legend_rank_entry); state 7 sorts the table (FUN_003013d8), rebuilds LEGEND CHARACTERS (FUN_002baa88)
## and ends the scene (FUN_002bc390 once no ranking name entry is pending).  Start cuts a state's time once its lock ran out (not in
## state 2).  The diagram (Diagram, FUN_002bb5f8: the four stats as a polygon on the results pack's diamond, a crown on a stat of
## 100 or more) follows the texts' slide (ResultsScreen.diagram_*).  `flow` (the arcade's GameFlow) takes the sounds, the music,
## the fades, the letters and the ranking entry; without it (game/legend_flow.gd on its own) only the run and the table change and
## the letters go to `text` (its own BattleText).
## [C code; B03 addresses]

enum { SLIDE, COUNT, CONGRATULATIONS, FADE_OUT, NAME_ENTRY, FADE_IN, HINT, DONE }
## FUN_002be378: each state's timer (+0x2c) and Start lock (+0x54); state 7 the timer 0.
const TIMERS := [[50.0, 20.0], [120.0, 20.0], [300.0, 20.0], [60.0, 60.0], [5940.0, 5940.0], [60.0, 60.0], [600.0, 60.0]]
const PAD_START := Pad.START
const TICK := 4.0                          # FUN_002be068's +0x70: the count's line 0x2b when it runs below 0, then 4 again
const COUNT_MIN := 10                      # FUN_002be9c8: the step int(sqrt(EXP x 10)) in tens, at least 10
const LINE_IN := 0x29                      # sub-bank 0's entries (FUN_0027c310(0, n), GameFlow._sub0_sound): a row's slide reaching the screen,
const LINE_DOWN := 0x2a                    # ... a row landing (FUN_002be878 / FUN_002be920),
const LINE_COUNT := 0x2b                   # ... the count's tick
const MARKS := 7                           # the marks (880 - 40 i) x and (240 - 40 i) x MARK_STEP, i < 7
const MARK_IN := 880.0
const MARK_DOWN := 240.0
const MARK_GAP := 40.0
const MARK_STEP := 0.05681818              # 50 / 880 (f32)
const SPEED := 50.0                        # FUN_002beb40: state 0's t = the timer / 50, state 3's 1 - the timer / 60, state 5's
const FADE_SPEED := 60.0                   # the timer / 60
const MUSIC_CONGRATULATIONS := 0x178       # FUN_0027ca28: the bgm.afs files of state 2's set-up and its end
const MUSIC_RESULTS := 0x65
const FADE := 0x3c                         # FUN_001a5d38(0, 0, 0, 1 / 2, 0x3c): states 3 / 5
const HINT_AT := Vector2(320, 372)         # FUN_002be280: the window centred on it, sized from its text
## The hint texts of state 6: the record of battle 8 not beaten (FUN_00300788 < 1) and not powered up, powered up / strengthened,
## beaten but not registered and weakened, registered.
const HINT_WEAKEN := [0x600009d, "Regardless of how strong a Legend Character is,\nif you weaken them, you should be able to defeat\nthem one day. Never give up!"]
const HINT_UP := [0x600009b, "Legend Characters continue to grow \nstronger as you power them up.\nBecome strong and defeat all challengers!"]
const HINT_WEAKENED := [0x600009c, "Regardless of how strong a Legend Character is,\nif you continue to weaken them, you should be able\nto defeat them one day. Never give up!"]
const HINT_REGISTERED := [0x600009a, "Legend Characters become stronger as\nthey experience more battles!\nBecome strong and defeat all challengers!"]

var run: LegendRun
var flow: GameFlow:                        # the arcade's flow, held weakly (it holds the summary: GameFlow.summary)
	get:
		return _flow.get_ref() if _flow else null
var _flow: WeakRef
var text: BattleText                       # EffeCong's CONGRATULATIONS (FUN_002bbc08), the flow's letters by default
var save_path := ""                        # where the table is saved after the registration and at the end ("" not saved)
var clock := func() -> int: return int(Time.get_unix_time_from_system())   # FUN_0026c660: the registration's time
var state := SLIDE                         # +0x58
var timer := 0.0                           # +0x2c
var prev := 0.0                            # +0x50: the timer before this frame's step (FUN_002bcc90)
var lock := 0.0                            # +0x54
var left := 0                              # +0x78: the EXP still to count
var shown := 0                             # +0x74: the shown SOUL POINTS
var tick := TICK                           # +0x70
var hint: GameWindow                       # +0x94
var entry: LegendNameEntry                 # +0xac
var registered := -1                       # the table slot of the registered record (FUN_00300890), -1 none
var slide := 0.0                           # the last drawn slide P (the diagram stays where the last draw put it)
var drawn := false                         # the last frame drew the texts (not in state 4)


## FUN_002be0c0: the count from 0 to the run's EXP (FUN_00300540), state 0.
func _init(r: LegendRun, f: GameFlow = null, bt: BattleText = null) -> void:
	run = r
	_flow = weakref(f) if f else null
	text = bt if bt else (f.text if f else null)
	left = int(r.record.exp)
	set_state(SLIDE)


## One frame with the player's new pad bits `p` (its held ones `held`, its repeat word `rep`, -1: `p`): RankKarm's update, then
## its child tasks' (the hint window, the name entry: a task made in the update runs in the same frame).  The name entry's
## fade, sounds and sub-bank 0 entries go to the flow.
func step(p: int, held := 0, rep := -1) -> void:
	var dim := flow != null and flow.screen.dimming
	if not dim:
		_update(p)
	if hint:
		hint.step()
		for n in hint.take_sounds():
			_sub0_sound(n)
	if entry:
		entry.step(p, held, p if rep < 0 else rep, dim)
		for n in entry.lines:
			_sub0_sound(n)
		if flow:
			if entry.fade:
				flow.screen.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, LegendNameEntry.FADE)
			for s in entry.sounds:
				flow.sounds.append(Vector3i(BattleText.SOUND_GLOBAL, s.x, s.y))


## FUN_002be5f0: nothing while the screen dims (FUN_001a60c8).
func _update(p: int) -> void:
	if p & PAD_START and lock <= 0.0 and state != CONGRATULATIONS:
		timer = 0.0
	prev = timer                                       # FUN_002bcc90
	lock -= 1.0
	timer -= 1.0
	if lock < 0.0:
		lock = 0.0
	match state:
		SLIDE:                                         # FUN_002be820
			_marks()
			if timer < 0.0:
				set_state(COUNT)
		COUNT:
			_count(p)
		CONGRATULATIONS:
			if timer < 0.0:
				set_state(FADE_OUT)
				_music(MUSIC_RESULTS)
		FADE_OUT:
			if timer < 0.0:
				set_state(NAME_ENTRY)
		NAME_ENTRY:                                    # FUN_002b46f0 on the run's name buffer (FUN_003006f8)
			if entry and entry.taken():
				run.entry_name = entry.name()
				entry = null
				set_state(FADE_IN)
		FADE_IN:
			if timer < 0.0:
				registered = run.register(run.entry_name, clock.call())   # FUN_00300890
				_save()
				set_state(HINT)
		HINT:                                          # [L] the stream 1 (FUN_00277998(1): voice.afs lines of FUN_00276d60,
			if timer < 0.0:                            # which nothing here starts) taken as idle
				set_state(DONE)
				run.table.sort()                       # FUN_003013d8
				_save()
				if flow:
					flow._rebuild_characters()         # FUN_002baa88
		_:
			if timer < 0.0:
				set_state(DONE)


## FUN_002be878 / FUN_002be920: a row's slide reaching the screen (line 0x29) or landing (0x2a) as the timer passes its mark.
func _marks() -> void:
	for k in 2:
		for i in MARKS:
			var t := EeMem.f(EeMem.f((MARK_DOWN if k else MARK_IN) - i * MARK_GAP) * MARK_STEP)
			if timer < t and t <= prev:
				_sub0_sound(LINE_DOWN if k else LINE_IN)


## FUN_002be9c8: the EXP counts into SOUL POINTS by int(sqrt(EXP x 10)) in tens (at least 10, at most what is left), all of it
## on Start once the lock ran out; line 0x2b each time the tick runs below 0; at the end state 2 when the change screen asked
## nothing (DAT_0041a1f2 0: the registration), else state 6.  (Its branch for a results flag +0x6c of 1, ResuMana's +0x60, is
## dead: ResuMana never sets it.)
func _count(p: int) -> void:
	if left != 0:
		var step := left
		if not (p & PAD_START) or lock > 0.0:
			step = int(sqrt(float(int(run.record.exp) * 10))) / 10 * 10
			step = mini(maxi(step, COUNT_MIN), left)
		left -= step
		shown += step
		tick -= 1.0
		if tick < 0.0:
			_sub0_sound(LINE_COUNT)
			tick = TICK
		if left != 0:
			return
	set_state(CONGRATULATIONS if run.answer == LegendRun.ANSWER_NONE else HINT)


## FUN_002be378: state `s` with its timer and lock, and its set-up.
func set_state(s: int) -> void:
	state = s
	if s >= TIMERS.size():
		timer = 0.0
		return
	timer = TIMERS[s][0]
	lock = TIMERS[s][1]
	match s:
		CONGRATULATIONS:                               # FUN_002bbc08 (EffeCong) and the music
			if text:
				text.congratulations()
			_music(MUSIC_CONGRATULATIONS)
		FADE_OUT:
			if flow:
				flow.screen.start(0.0, 0.0, 0.0, ScreenFade.TO_COLOR, FADE)
		NAME_ENTRY:                                    # FUN_002be238: NameEntr on the player's pad (no name, no callback)
			entry = LegendNameEntry.new(int(run.record.id), flow.rng if flow else null)
		FADE_IN:
			if flow:
				flow.screen.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, FADE)
		HINT:
			if hint:
				hint.close()
			var t := TextBank.shared().text(hint_text()[0], hint_text()[1])
			hint = GameWindow.around_text(HINT_AT, t, SysFont.shared(), SysFont.MEDIUM, true, GameWindow.ANIM_GROW,
					GameWindow.STYLE_FRAMED, true)
			hint.panel_sound = true
			hint.over_black = true
			if flow:                                   # FUN_001a25a8 (ResuMana's +0x60, 0 here: always)
				flow.legend_rank_entry(int(run.record.exp), int(run.record.id), int(run.record.k))


## State 6's text (FUN_002be378): by battle 8's record (FUN_00300788), the registration (FUN_00300828) and the answer.
func hint_text() -> Array:
	if run.beaten_record() < 1:
		return HINT_UP if run.answer == LegendRun.ANSWER_UP else HINT_WEAKEN
	if run.can_register():
		return HINT_REGISTERED
	return HINT_UP if run.answer == LegendRun.ANSWER_UP else HINT_WEAKENED


## The task is done (FUN_00386d58: state 7).
func done() -> bool:
	return state == DONE


## FUN_002beb40's slide: state 0 the timer / 50, 3 1 - the timer / 60, 5 the timer / 60, else 0, times 920; -1 in state 4 (no draw).
func slide_of() -> float:
	var t := 0.0
	match state:
		NAME_ENTRY:
			return -1.0
		SLIDE:
			t = EeMem.f(timer / SPEED)
		FADE_OUT:
			t = EeMem.f(1.0 - EeMem.f(timer / FADE_SPEED))
		FADE_IN:
			t = EeMem.f(timer / FADE_SPEED)
	return StageAnim.chop(t * ResultsScreen.LEGEND_SPAN)


## The frame's draws (FUN_002beb40, then the diagram's labels FUN_002c2da0, then the name entry's) on the font `f`.
func draws(f: SysFont) -> Array:
	var p := slide_of()
	drawn = p >= 0.0
	var out := []
	if drawn:
		slide = p
		out = ResultsScreen.legend(f, p, run.entry_name, Legend.level(int(run.record.exp)), run.record.stats, shown)
	out.append_array(ResultsScreen.diagram_texts(f, diagram_at(), run.record.stats))
	if entry:                                          # its children's draws after RankKarm's (their sprites: entry.sprites)
		out.append_array(entry.draws(f))
	return out


## The diagram's place (FUN_002c2a70 from the draw: x 496 + P, y 212, P at least 0).
func diagram_at() -> Vector2:
	return ResultsScreen.LEGEND_DIAGRAM + Vector2(maxf(slide, 0.0), 0.0)


## FUN_0027c8c8(0, n) [B03 0x27c310]: the global bank's sub-bank 0 entry `n` through the flow (GameFlow._sub0_sound).
func _sub0_sound(n: int) -> void:
	if flow:
		flow._sub0_sound(n)


func _music(id: int) -> void:
	if flow:
		flow.bgm.play(id)


func _save() -> void:
	if save_path != "":
		run.table.save(save_path)
