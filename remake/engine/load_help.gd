class_name LoadHelp
extends RefCounted
## The battle load's help windows (the task "helpwnd", class 0x4c1c08), which scene 8's step starts at the load counter's frame 0
## (FUN_001a7e70 [A10 0x1a7e30] case 2, beside the VS set-up) in the modes 0x1a and 0x1b [C code; B03 addresses]:
## * training (vtable 0x4bc3e8: init FUN_002f99c0, update FUN_002f9ab8): text 0x6000045 with the time left DAT_0041a0c0
##   (Training.G_TIME), centred on (320, 240); it opens at once and closes once its count passes 300, on a challenger
##   (DAT_0041974c), outside mode 0x1a or in phase 1;
## * Legend (vtable 0x4bc4d8: init FUN_002fc588, update FUN_002fc780): by the run's battle DAT_0041a0dc, battle 1 0x6000069,
##   battle 5 0x600021f (VS LEGEND!!), battle 8 by the EXP the run still needs for its record (FUN_00301c10: below 1 0x600009e,
##   below 100000 0x60000a2 with the number, else 0x60000a3), else no text; centred on (320, 192) and closed at once (vtable +0x34
##   right after its creation: the window's tasks shrink away from their first step), opened at phase 6's frame 0 (the stage
##   intro, when it has a text; the count restarts there) and closed once phase 6's count passes 300, on a challenger, outside
##   mode 0x1b or in phase 7 (the entrances).
## Both windows: FUN_002c74b0 sized from the text (block centring 2), style 3, anim 1 (grow), the medium system font,
## proportional, centred across (not down).  Once closed the task dies when the window is hidden (vtable +0x4c).  The block's +0x80,
## the side's pad (the table 0x398490 by the first fighter's side +0x22c0), goes to the window's +0xac, which only list classes
## read (slot +0x2b4); the text class's slot is empty, so the help window has no use for it [C code].
## docs/05 4.6 "The load's help windows".

enum { TRAINING, LEGEND }
const MODES := [0x1a, 0x1b]                # DAT_0041971e (HitReact.G_MODE_ID) the task stays in
const AT := [Vector2(320, 240), Vector2(320, 192)]
const END_PHASES := [1, 7]                 # DAT_00419728 (RoundFlow.G_PHASE): the phase that closes each
const PHASE_INTRO := 6                     # the Legend window opens at this phase's frame 0 and counts in it
const FRAMES := 300                        # the count past which the window closes
const NEED_NEAR := 100000                  # FUN_002fc588: below this the battle-8 text names the soul points
const TRAINING_TEXT := [0x6000045, "$I4/%d seconds$I0/ remaining.\nHold $I6/START$I0/ and use $I6/$Q27/$Q58/$Q29/$I0/ to\nchange your opponent's movement."]
const LEGEND_FIRST := [0x6000069, "Strengthen yourself through battles and\nobtain the ultimate glory of becoming\n a $I15/Legend Character$I0/!"]
const LEGEND_VERSUS := [0x600021f, "$I15/VS LEGEND!!$I0/\n\nStrengthen or weaken a Legend\nCharacter after defeating them.\nBattle for victory! "]
const LEGEND_WIN := [0x600009e, "$I15/VS LEGEND!!$I0/\n\nObtain the glory of becoming a\nLegend Character by winning this battle!"]
const LEGEND_EARN := [0x60000a2, "$I15/VS LEGEND!!$I0/\n\nEarn$I4/ %d $I0/Soul Points and win this battle\nto obtain the glory of becoming a Legend Character! "]
const LEGEND_CLOSER := [0x60000a3, "$I15/VS LEGEND!!$I0/\n\nWin this battle to move one step closer\nto becoming a Legend Character!"]
const LEGEND_FIRST_BATTLE := 1
const LEGEND_VERSUS_BATTLE := 5
const LEGEND_LAST_BATTLE := 8

var kind := TRAINING
var text := ""                             # +0x58: the printed text ("" none)
var window: GameWindow                     # +0x50
var count := 0                             # +0x28
var closing := false                       # +0x54
var dead := false                          # +0x25


## FUN_002f99c0 / FUN_002fc588: the window around `t` (the Legend's closed at once).
func _init(k: int, t: String) -> void:
	kind = k
	text = t
	window = GameWindow.around_text(AT[k], t, SysFont.shared(), SysFont.MEDIUM, true)
	if k == LEGEND:
		window.close()


## The training window: the time left `seconds`.
static func training(seconds: int) -> LoadHelp:
	return LoadHelp.new(TRAINING, _text(TRAINING_TEXT) % seconds)


## The Legend window of the run's `battle`, `need` the EXP the run still needs (`need_of`).
static func legend(battle: int, need: int) -> LoadHelp:
	return LoadHelp.new(LEGEND, legend_text(battle, need))


## FUN_002fc588's text.
static func legend_text(battle: int, need: int) -> String:
	match battle:
		LEGEND_FIRST_BATTLE:
			return _text(LEGEND_FIRST)
		LEGEND_VERSUS_BATTLE:
			return _text(LEGEND_VERSUS)
		LEGEND_LAST_BATTLE:
			if need < 1:
				return _text(LEGEND_WIN)
			if need < NEED_NEAR:
				return _text(LEGEND_EARN) % need
			return _text(LEGEND_CLOSER)
	return ""


## FUN_00301c10: the EXP of the table's record of the run's fighter (FUN_00300708 -> FUN_002ffc08: the first record when it has
## none) less the run's (FUN_00300540).
static func need_of(run: LegendRun) -> int:
	return int(run.table.record_of(int(run.record.id)).exp) - int(run.record.exp)


## One frame (FUN_002f9ab8 / FUN_002fc780 on the phase DAT_00419728, its frame DAT_0041972c, the mode and the challenger's lock
## DAT_0041974c), then the window's (its task runs after its parent's).
func step(phase: int, phase_time: int, mode: int, locked: bool) -> void:
	if dead:
		return
	if not closing:
		count += 1
		if kind == LEGEND:
			if phase == PHASE_INTRO and phase_time == 0:
				if text != "":
					window.open()
				count = 0
			if phase == PHASE_INTRO and count > FRAMES:
				_close()
		elif count > FRAMES:
			_close()
		if locked:
			_close()
		if mode != MODES[kind]:
			_close()
		if phase == END_PHASES[kind]:
			_close()
	elif window.state() == GameWindow.HIDDEN:
		dead = true
		return
	window.step()


func _close() -> void:
	closing = true
	window.close()


## The window to draw this frame (null once the task died).
func shown() -> GameWindow:
	return null if dead else window


static func _text(t: Array) -> String:
	return TextBank.shared().text(t[0], t[1])
