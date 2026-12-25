class_name CreditPrompts
extends RefCounted
## The credit overlay (sc3_hud_credit_prompts [B03 0x19d998], docs/03 2.4 "The credit overlay"): FUN_0019e5e8 calls it for P1,
## then P2, from the scene manager FUN_00192768 every frame.  Per side it picks a line by the scene, the battle's phase and
## result, whether the side plays (`+0x22c6` 0) and the game mode, and draws it in the system font at the side's anchor
## (+0x2350 / +0x2354: (140, 16), (500, 16)):
## * a side that plays: its status, drawn while the HUD flag DAT_00419818 is set: STAGE n and the run's time (mode 1), CHAMPION n
##   WIN(S) / CHALLENGER (mode 0xd, by the versus records +0x51e8), training's two hints in turn (0x1a), BATTLE n / FINAL BATTLE /
##   VS LEGEND!! (0x1b); nothing in the select and the mode select;
## * a side that does not: the join prompts, blinking (shown while the vsync count DAT_00398f88 & 0x3f < 0x30) and stepping every
##   64 frames: where its mode takes no join [the credit, CANNOT JOIN, PLEASE WAIT, CANNOT JOIN] (the offer cleared), in the
##   battle's waiting phases PLEASE WAIT, without a credit the start prompt (in turn with the credit in the battle layout), with
##   one PRESS Pn START (in the battle layout [the credit, PRESS Pn START, TO JOIN IN, PRESS Pn START]), and its start joins
##   (FUN_0019ea20: GameFlow's join and challenge, `joinable`).
## The prompt mode DAT_00522af0 (`mode`, kept across frames) picks the layout: 4 (BATTLE) in the scenes 7 / 8 / 0xb of a player's
## battle: each side's line at its anchor and the versus loser's VERSUS CONTINUE? count (FUN_001ae260 steps it here), no credit
## line; 3 (CONTINUE) for phase 8's continuing side: PRESS START BUTTON (text 0x147; the start prompt without a credit) at
## (320, 400); 1 (ATTRACT) elsewhere: P1's call alone draws the start line at x 320 (PRESS P1 / P2 / P1/P2 START by who has a
## credit, in turn with DEMONSTRATION in an attract bout); in the modes 1 / 3 the credit line goes to the bottom right (P2's call).
## [C code, B03 addresses, 2026-11-24; C capture: the layout word equals the game's frame by frame and the lines, texts and positions
## its window shots (tools/credit_capture.py, test_credit_prompts.gd with SC3_CREDIT_CAPTURE, docs/03 2.4)]
## Not ported (coin mechanics, out of the port's scope): the coin counter setting FUN_00271698 (setting 4 of 0x45ef65; its 1 draws
## P1's credit line bottom left and the join prompt sc3_format_join_prompt as P1's attract line; the port takes another value
## [L]), the per-chute credit texts (the port shows the coins of both sides, CREDIT(S) n, and under free play nothing: the game's
## FREE PLAY is left out, `credit_text`) and the start prompt's coin
## value per chute; the Japanese texts' second text engine at scale 0.75 (FUN_00138658, iStack_84); the pad lock bit 0x4000.

enum Rule { PLAYS, OPEN, WAIT, CANNOT }

const ATTRACT := 1                         # DAT_00522af0's layouts
const CONTINUE := 3
const BATTLE := 4
## The scenes in which it sets the layout 1 and draws nothing; the ones that draw nothing and keep it; the ones that take no
## start while the screen fades (FUN_001a61f8); the battle's scenes.  Any other scene takes no start (iStack_70).
const RETURN_SCENES := [0, 1, 2, 5, 9, 0xe, 0x10, 0x11, 0x12, 0x14, 0x21, 0x22, 0x23, 0x31, 0x32, 0x35, 0x36, 0x37]
const SILENT_SCENES := [0xc, 0x1e]
const FADE_SCENES := [6, 0xa, 0xd, 0x1d, 0x24]
const BATTLE_SCENES := [7, 8, 0xb]
const FADE_BUSY := 0.7999999523162842      # FUN_001a61f8: a colour fade at this share or more
const KIND_RANKING := 6                    # DAT_0041971c after the ranking's set-up FUN_0019b9e8: no DEMONSTRATION
const ANCHORS := [Vector2(140, 16), Vector2(500, 16)]   # +0x2350 / +0x2354 (sc3_fighter_init_round)
const BLINK_MASK := 0x3f                   # shown while (count & 0x3f) < 0x30
const BLINK_ON := 0x30
const STEP_SHIFT := 6                      # the 64-frame steps: (count >> 6) & 3, the turns (count >> 6) & 1
const CONTINUE_PLAYS := 10                 # phase 8: the continuing side plays (+0x22c6 0) up to the phase's frame 10
const LINE_X := 320.0
const LINE_Y := 340.0                      # the attract line's y: 400 in scene 8, 334 in the title, 408 in the ranking
const LINE_Y_BATTLE := 400.0
const LINE_Y_TITLE := 334.0
const LINE_Y_RANKING := 408.0
const CONTINUE_Y := 400.0
const OFFER_X := [20.0, 368.0]             # VERSUS CONTINUE? %d: x by side, y 82 (48 in a Legend select)
const OFFER_Y := 82.0
const OFFER_Y_LEGEND := 48.0
const MARGIN := 16.0                       # the credit line's distance from the bottom right corner
const SCREEN := Vector2(640, 448)
const WHITE := -1                          # the colour argument 0xffffffff
const RESET_FMT := "$P0$s"                 # 0x4c0dd8 after FUN_0011fc88(0)
const SIDE_FMT := "#C%i"                   # 0x4c0ea8 (FUN_0011f6c8 at the anchor)
const LINE_FMT := "#C%s"                   # 0x4c0ef0
const CREDIT_FMT := "#X#Y#C%s"             # 0x4c0ef8
const OFFER_FMT := "$s$P0#X#Y#CVERSUS CONTINUE? %d"     # 0x4c0ed0
const HINT_FMT := " $P1%s$P0"              # 0x4c0e20: training's hints in the system font (FUN_001906e8 != 1: not Japanese)
const SPACE := " "                         # 0x4c0db0
const STAGE := "STAGE %d %s"               # 0x4c0de0 (FUN_001ea228's time)
const FINAL := "FINAL BATTLE"              # 0x4c0df0
const BATTLE_N := "BATTLE %d"              # 0x4c0e00
const VS_LEGEND := "VS LEGEND!!"           # 0x4c0e10
const CHALLENGER := "CHALLENGER"           # 0x4c0e30
const CHAMPION_1 := "CHAMPION %d WIN"      # 0x4c0e40
const CHAMPION_N := "CHAMPION %d WINS"     # 0x4c0e50, the wins at most 999
const WINS_MAX := 999
const CANNOT_JOIN := "CANNOT JOIN"         # 0x4c0e68
const PLEASE_WAIT := "PLEASE WAIT"         # 0x4c0e78
const TO_JOIN_IN := "TO JOIN IN"           # 0x4c0e88
const PRESS := ["", "PRESS P1 START", "PRESS P2 START", "PRESS P1/P2 START"]   # PTR 0x421a80 by (P2 has a credit) x 2 + P1
const T_HINT := [0x6b, 0x56]               # training's hints (texts 0x600006b / 0x6000056) in turn
const T_CONTINUE := 0x147                  # PRESS START BUTTON
const T_DEMO := 0x148                      # DEMONSTRATION
## sc3_format_start_prompt (0x4d4bd8 ..): the line of a side without a credit.
const START := "PRESS START"
const INSERT := "INSERT COIN"
const INSERT_N := "INSERT %d COINS"
const INSERT_MORE := "INSERT %d MORE COIN"
const INSERT_MORE_N := "INSERT %d MORE COINS"

var mode := ATTRACT                        # DAT_00522af0 (sc3_match_state_reset's FUN_0037a4c0(1))
var items: Array = []                      # this frame's lines for the tests: {side, text, at, centred}


## One frame of the overlay, P1's call then P2's: the layout and the offers change, the draws ({text = run}) come back in the
## order drawn.  `st` is the text engine's state (GameFlow.text's, the game's one global).
func frame(f: GameFlow, font: SysFont, st: SysFont.State) -> Array:
	items.clear()
	var out := []
	for s in 2:
		_side(f, s, font, st, out)
	return out


func _side(f: GameFlow, s: int, font: SysFont, st: SysFont.State, out: Array) -> void:
	var sc := f.scene
	if sc in RETURN_SCENES:
		mode = ATTRACT
		return
	if sc in SILENT_SCENES:
		return
	var t := f.ticks
	var blink := (t & BLINK_MASK) < BLINK_ON
	var turn := (t >> STEP_SHIFT) & 1
	var step := (t >> STEP_SHIFT) & 3
	var big := credit_text(f)                         # acStack_110: the credit (sc3_format_credit_text), or a status
	var line := SPACE                                 # pcVar24
	var shown := blink                                # uVar21
	var gm := game_mode(f)
	var has := f.has_credit(s)
	var wait := false
	if sc in BATTLE_SCENES:
		if f.kind == 0:
			mode = BATTLE
			wait = _waits(f, s)
			if phase_of(f) == GameFlow.PHASE_CONTINUE and s == f.player:
				mode = CONTINUE                       # DAT_0041a0f8: the continuing side
			if wait:
				f.vs_offer[s] = null                  # FUN_001ae370
		else:
			mode = ATTRACT
	st.reset()
	font.apply(st, RESET_FMT)
	if f.challenger >= 0:                             # DAT_0041974c: a challenger's window
		pass
	elif plays(f, s):
		if sc != GameFlow.MODE_SELECT and sc != GameFlow.LOAD:
			var hud := bool(f.battle_words.get("hud", false))
			shown = hud
			if hud:
				big = _status(f, s, gm, blink, turn, big)
				line = big
	else:
		var r := rule(f, s)
		if r == Rule.CANNOT:
			f.vs_offer[s] = null                      # FUN_001ae370
			line = [big, CANNOT_JOIN, PLEASE_WAIT, CANNOT_JOIN][step]
		elif r == Rule.WAIT:
			line = PLEASE_WAIT
		elif not has:
			line = big if turn != 0 and mode == BATTLE else start_text(f, s)
		elif mode == BATTLE:
			line = [big, PRESS[s + 1], TO_JOIN_IN, PRESS[s + 1]][step]
		else:
			line = PRESS[s + 1]
	match mode:
		BATTLE:
			if shown:
				_put(out, s, line, ANCHORS[s], true, font.centred(st, ANCHORS[s], SIDE_FMT, [WHITE, line]))
			if wait or f.vs_offer[s] == null:
				return
			if f.step_offer(s):                       # FUN_001ae260: below 0 the offer ends
				f.vs_offer[s] = null
				return
			var at := Vector2(OFFER_X[s], OFFER_Y_LEGEND if sc == GameFlow.LOAD and gm == GameFlow.MODE_LEGEND else OFFER_Y)
			var n: int = (f.vs_offer[s] as GameFlow.Count).count
			_put(out, s, "VERSUS CONTINUE? %d" % n, at, false, font.apply(st, OFFER_FMT, [at.x, at.y, WHITE, n]))
			return
		CONTINUE:
			line = TextBank.shared().text(BattleText.TEXT + T_CONTINUE, "") if has else start_text(f, s)
			if s == f.player and shown:
				var at := Vector2(LINE_X, CONTINUE_Y)
				_put(out, s, line, at, true, font.centred(st, at, LINE_FMT, [WHITE, line]))
		_:
			if s == 0:
				if shown:
					var n := (int(f.has_credit(1)) << 1) | int(has)
					if n != 0:
						line = PRESS[n]
				if f.kind != 0 and f.kind != KIND_RANKING and turn != 0:
					line = TextBank.shared().text(BattleText.TEXT + T_DEMO, "")
				if shown:
					var at := Vector2(LINE_X, line_y(sc))
					_put(out, s, line, at, true, font.centred(st, at, LINE_FMT, [WHITE, line]))
	if s != 1 or f.free_play:                         # free play: no credit line (credit_text)
		return
	var size := font.advance(st, big)                 # FUN_0011fa78
	var c := Vector2(SCREEN.x - size.x - MARGIN, SCREEN.y - size.y - MARGIN)
	_put(out, s, big, c, false, font.apply(st, CREDIT_FMT, [c.x, c.y, WHITE, big]))


## A playing side's status (the HUD flag set) by the game mode.
func _status(f: GameFlow, s: int, gm: int, blink: bool, turn: int, big: String) -> String:
	match gm:
		GameFlow.MODE_STANDARD:
			var b: int = f.run.battle if f.run else 1
			return STAGE % [b, StandardRun.clock_text(f.battle_words.get("clock", f.run.clock if f.run else PackedInt32Array()))]
		GameFlow.MODE_VERSUS:
			var w: int = f.versus[s].wins
			if w == 0:
				return SPACE if f.versus[1 - s].wins < 1 else CHALLENGER
			return CHAMPION_1 % w if w == 1 else CHAMPION_N % mini(w, WINS_MAX)
		GameFlow.MODE_TRAINING:
			if not blink:
				return SPACE
			return HINT_FMT % TextBank.shared().text(BattleText.TEXT + T_HINT[turn], "")
		GameFlow.MODE_LEGEND:                         # DAT_0041a1f0 (the boss rank), FUN_001a1e18(0), DAT_00419720
			var lw := f.legend_words                  # GameFlow.legend_intro
			if int(lw.get("boss", 0)) != 0:
				return VS_LEGEND
			return FINAL if lw.get("final", false) else BATTLE_N % int(lw.get("battle", 1))
	return SPACE


func _put(out: Array, s: int, text: String, at: Vector2, centred: bool, runs: Array) -> void:
	items.append({side = s, text = text, at = at, centred = centred})
	for r in runs:
		out.append({text = r})


## The attract line's y by the scene.
static func line_y(sc: int) -> float:
	match sc:
		GameFlow.BATTLE:
			return LINE_Y_BATTLE
		GameFlow.TITLE:
			return LINE_Y_TITLE
		GameFlow.RANKING:
			return LINE_Y_RANKING
	return LINE_Y


## sc3_format_credit_text as the port keeps it: the coins of both sides, or under free play a blank (the game's FREE PLAY left out:
## the remake is always free to play, so the text told nothing; its steps in the side lines show blank, the bottom line goes).
static func credit_text(f: GameFlow) -> String:
	return SPACE if f.free_play else "CREDIT(S) %d" % (f.credits[0] + f.credits[1])


## sc3_format_start_prompt for side `s`: PRESS START with a credit, else the coins it still needs (INSERT COIN, INSERT n COINS,
## INSERT n MORE COIN(S) once some are in).
static func start_text(f: GameFlow, s: int) -> String:
	if f.has_credit(s):
		return START
	var need: int = f.coins_per_credit - f.credits[s]
	if f.credits[s] == 0:
		return INSERT if need < 2 else INSERT_N % need
	return (INSERT_MORE if need < 2 else INSERT_MORE_N) % need


## The game mode DAT_0041971e as the overlay reads it: outside a game the match reset's 1 (sc3_match_state_reset at the boot and
## in the ranking's set-up), else the flow's (0 at the mode select after a join, sc3_set_game_mode(0, 0)).
static func game_mode(f: GameFlow) -> int:
	if not f.in_game and f.mode == GameFlow.MODE_NONE:
		return GameFlow.MODE_STANDARD
	return f.mode


## The battle phase DAT_00419728: the flow's continue / game over / ending, else the running or last bout's (it stays after the
## bout, as the game's global does, until the match reset).
static func phase_of(f: GameFlow) -> int:
	return f.phase if f.phase != GameFlow.PHASE_BOUT else int(f.battle_words.get("phase", 0))


## Whether side `s` plays (+0x22c6 0): in a game the player's side (phase 8's continuing side only up to the phase's frame 10,
## DAT_0041972c, which is the last update's as the overlay comes first: then it takes the prompts' branch, cVar23 2, and its start),
## both sides in the versus select and bout (FUN_001af708); the versus loser at the
## champion's mode select is the computer's (FUN_001ad1b8).
static func plays(f: GameFlow, s: int) -> bool:
	if not f.in_game:
		return false
	if s == f.player:
		return not (f.scene == GameFlow.BATTLE and f.kind == 0 and phase_of(f) == GameFlow.PHASE_CONTINUE
				and f.phase_frame - 1 > CONTINUE_PLAYS)
	return f.mode == GameFlow.MODE_VERSUS and f.scene != GameFlow.MODE_SELECT


## The prompts' branch for side `s`: PLAYS, CANNOT (its mode takes no join: bVar4), WAIT (the battle waits: bVar10) or OPEN.
static func rule(f: GameFlow, s: int) -> Rule:
	if plays(f, s):
		return Rule.PLAYS
	var cannot := true
	match game_mode(f):
		GameFlow.MODE_STANDARD:
			cannot = phase_of(f) == GameFlow.PHASE_ENDING
		GameFlow.MODE_ATTRACT, GameFlow.MODE_VERSUS, GameFlow.MODE_DEMO, GameFlow.MODE_EXHIBITION:
			cannot = false
		GameFlow.MODE_TRAINING:
			cannot = not f.challenge_training         # CHALLENGER AT TRAINING (DAT_0055b767)
		GameFlow.MODE_LEGEND:
			cannot = not f.settings.challenger_legend  # CHALLENGER AT LEGEND (DAT_0055b768)
	if cannot:
		return Rule.CANNOT
	return Rule.WAIT if _waits(f, s) else Rule.OPEN


## bVar10 (the scenes 7 / 8 / 0xb of a player's battle): the round end, K.O. replay and match end once the result code is a loss
## (4, not in versus or Legend), a clear or later (5 .. 9, 0xb and on); phase 8 for the side that does not continue; the phases
## 9, 0x13 and 0x19.  (Phase 0xa reads the phase after it, DAT_0041a0d0: the port's is always phase 1, which does not wait.)
static func _waits(f: GameFlow, s: int) -> bool:
	if f.scene not in BATTLE_SCENES or f.kind != 0:
		return false
	match phase_of(f):
		3, 4, 5:
			var r := int(f.battle_words.get("result", 0))
			if r == 4:
				return game_mode(f) != GameFlow.MODE_VERSUS and game_mode(f) != GameFlow.MODE_LEGEND
			return r >= 5 and r <= 9 or r >= 0xb
		GameFlow.PHASE_CONTINUE:
			return s != f.player
		GameFlow.PHASE_GAME_OVER, 0x13, GameFlow.PHASE_ENDING:
			return true
	return false


## Whether side `s`'s start (with a credit) joins this frame (the prompts' FUN_0019ea20): a scene that takes a start (not while the
## screen fades in the logo and attract scenes), no challenger's window, no pause (DAT_00419700), and the branch OPEN.
static func joinable(f: GameFlow, s: int, sc := f.scene) -> bool:
	if sc in RETURN_SCENES or sc in SILENT_SCENES or f.challenger >= 0 or f.battle_words.get("paused", false):
		return false
	if sc in FADE_SCENES:
		if fade_busy(f.screen):
			return false
	elif sc not in BATTLE_SCENES:
		return false
	return rule(f, s) == Rule.OPEN


## FUN_001a61f8: the picture dims, or a colour fade runs at FADE_BUSY or more, or the brightness is 0.
static func fade_busy(sf: ScreenFade) -> bool:
	return sf.dimming or sf.mode != 0 and sf.level >= FADE_BUSY or sf.brightness == 0.0


## The words of a running bout the overlay reads (GameFlow.battle_words): the phase, the result code, the HUD flag, the pause, the
## overlay's gate (GameFlow.gate) and the human's run clock.
static func words_of(b: Bout) -> Dictionary:
	var vm := b.vm
	var w := {"phase": b.round.phase(), "result": vm.gs8(RoundFlow.G_MATCH_CODE), "hud": vm.gs16(RoundFlow.G_HUD) != 0,
		"paused": vm.gs16(RoundFlow.G_PAUSED) != 0, "gate": vm.gs32(RoundFlow.G_GATE) != 0}
	var c := b.run_clock()
	if not c.is_empty():
		w.clock = c
	return w
