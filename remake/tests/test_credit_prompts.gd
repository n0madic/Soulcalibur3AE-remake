extends SceneTree
## Tests of remake/engine/credit_prompts.gd (CreditPrompts: the credit overlay sc3_hud_credit_prompts [B03 0x19d998], docs/03 2.4
## "The credit overlay") on GameFlow states.
##
##   godot --headless --path remake --script res://tests/test_credit_prompts.gd
##
## The attract layout (P1's centred line by who has a credit, the start prompt's coins, DEMONSTRATION in an attract bout, the
## credit line), the blink and the 64-frame steps, the join rule (the fades of the logo scenes, CANNOT JOIN at the mode select
## after a join, the Standard bout's join prompts and PLEASE WAIT once the result is a loss, phase 8, the ending, training and
## Legend by their settings), the players' status lines (STAGE n with the run's time, CHAMPION / CHALLENGER by the records, the
## hints), the continue layout and VERSUS CONTINUE? with its count stepped and cleared.
## With SC3_CREDIT_CAPTURE=<absolute path of a tools/credit_capture.py json> (`work/captures/credit_standard1.json`: the attract, a
## Standard run with a lost first battle and its continue, the ending; `credit_standard2.json`: the attract, the menus, a fight;
## `credit_gate1.json`: the attract, a join by a start pressed while the overlay's gate is off, five battles, the gate too) the
## layout word DAT_00522af0 frame by frame against the game.

var failures := 0


func _initialize() -> void:
	_attract()
	_joins()
	_standard()
	_continue()
	_versus()
	_modes()
	_flow_join()
	_gate()
	_bout_gate()
	_stall()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## The vsync count goes on through a stall (GameFlow.stall: the time the host drops): whole vblanks of it at 59.94 a second, the
## fraction carried, so the overlay's blink (the count & 0x3f < 0x30) is where the game's would be after a load.
func _stall() -> void:
	var f := _flow()
	f.stall(0.5)
	check(f.ticks == 29, "half a second is 29 vblanks (%d)" % f.ticks)
	f.stall(0.0)
	check(f.ticks == 29, "no time, no vblank")
	var g := _flow()
	for n in 10:
		g.stall(1.0 / 59.94 * 0.5)                  # half a vblank ten times: five whole ones through the carry
	check(g.ticks == 5, "the fractions carry (%d)" % g.ticks)
	var h := _flow()
	h.ticks = 0x2f
	h.stall(2.0 / 59.94)
	check((h.ticks & CreditPrompts.BLINK_MASK) >= CreditPrompts.BLINK_ON, "a stall of two vblanks moves the blink from its shown part (0x2f) to the hidden")


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _flow() -> GameFlow:
	var r := GameRng.new()
	r.seed_all(0x77)
	var f := GameFlow.new(r)
	f.scene = GameFlow.TITLE
	return f


## One frame of the overlay at vsync count `t`: its lines {side, text, at, centred}.
func _items(f: GameFlow, t := 0) -> Array:
	f.ticks = t
	f.overlay()
	return f.prompts.items


## The line drawn at `at` ("-" none).
func _at(items: Array, at: Vector2) -> String:
	for it in items:
		if it.at == at:
			return it.text
	return "-"


func _bottom(items: Array) -> String:
	for it in items:
		if it.side == 1 and not it.centred and it.at.y > 400.0:
			return it.text
	return "-"


## A game of side 0 in a bout of mode `m` (scene 8, its HUD shown).
func _game(m: int) -> GameFlow:
	var f := _flow()
	f.in_game = true
	f.player = 0
	f.mode = m
	if m == GameFlow.MODE_STANDARD:
		f.run = StandardRun.new()
		f.run.battle = 3
	f.scene = GameFlow.BATTLE
	f.battle_words = {"phase": 2, "result": 0, "hud": true}
	return f


func _attract() -> void:
	var f := _flow()
	var it := _items(f)
	var title := Vector2(CreditPrompts.LINE_X, CreditPrompts.LINE_Y_TITLE)
	check(_at(it, title) == "PRESS P1/P2 START" and _bottom(it) == "-",
			"free play, the title: PRESS P1/P2 START at (320, 334), no FREE PLAY bottom right (regression) (%s)" % [it])
	check(_at(_items(f, 0x30), title) == "-" and _bottom(f.prompts.items) == "-", "blinking: off at count & 0x3f = 0x30")
	f.free_play = false
	f.settings.start_cost = 2
	f.credits = PackedInt32Array([0, 0])
	check(_at(_items(f), title) == CreditPrompts.INSERT_N % 2 and _bottom(f.prompts.items) == "CREDIT(S) 0", "no coins: INSERT 2 COINS")
	f.credits = PackedInt32Array([1, 0])
	check(_at(_items(f), title) == CreditPrompts.INSERT_MORE % 1, "one of two: INSERT 1 MORE COIN")
	f.credits = PackedInt32Array([0, 2])
	check(_at(_items(f), title) == "PRESS P2 START", "P2's credit alone: PRESS P2 START")
	f.free_play = true
	f.scene = GameFlow.RANKING
	check(_at(_items(f), Vector2(320, CreditPrompts.LINE_Y_RANKING)) == "PRESS P1/P2 START", "the ranking's line at y 408")
	f.scene = GameFlow.BATTLE
	f.mode = GameFlow.MODE_ATTRACT
	f.kind = GameFlow.KIND_ROTATION
	var bout := Vector2(320, CreditPrompts.LINE_Y_BATTLE)
	var demo := TextBank.shared().text(BattleText.TEXT + CreditPrompts.T_DEMO, "")
	check(_at(_items(f), bout) == "PRESS P1/P2 START" and _at(_items(f, 0x40), bout) == demo,
			"an attract bout (kind 1): the line at y 400, DEMONSTRATION every other 64 frames")
	f.kind = CreditPrompts.KIND_RANKING
	check(_at(_items(f, 0x40), bout) == "PRESS P1/P2 START", "kind 6 (after the ranking's set-up): no DEMONSTRATION")
	check(f.prompts.mode == CreditPrompts.ATTRACT, "the attract layout")
	f.scene = GameFlow.RESULTS
	check(_items(f).is_empty() and f.prompts.mode == CreditPrompts.ATTRACT, "the results: nothing drawn")


func _joins() -> void:
	var f := _flow()
	check(CreditPrompts.joinable(f, 0) and CreditPrompts.joinable(f, 1), "the title takes a start")
	f.screen.dim(10)
	check(not CreditPrompts.joinable(f, 0), "... not while the picture dims (FUN_001a61f8)")
	f.screen.undim()
	f.screen.start(0, 0, 0, ScreenFade.FROM_COLOR, 30)
	check(not CreditPrompts.joinable(f, 0), "... nor while a colour fade covers 0.8 or more")
	for _i in 8:
		f.screen.step()
	check(CreditPrompts.joinable(f, 0), "... and again below it")
	f.scene = GameFlow.STAFF
	check(not CreditPrompts.joinable(f, 0), "the staff roll takes no start")
	f.scene = GameFlow.SETUP
	check(not CreditPrompts.joinable(f, 0), "nor the set-up")
	# the mode select after a join: mode 0
	var g := _flow()
	g.in_game = true
	g.player = 0
	g.scene = GameFlow.MODE_SELECT
	check(CreditPrompts.rule(g, 1) == CreditPrompts.Rule.CANNOT and not g.can_challenge(1),
			"the mode select after a join (mode 0): CANNOT JOIN")
	var a := CreditPrompts.ANCHORS[1]
	var seq := []
	for t in [0, 0x40, 0x80, 0xc0]:
		seq.append(_at(_items(g, t), a))
	check(seq == [" ", "CANNOT JOIN", "PLEASE WAIT", "CANNOT JOIN"], "its 64-frame steps at (500, 16), FREE PLAY's blank (%s)" % [seq])
	check(_at(_items(g), CreditPrompts.ANCHORS[0]) == " " and g.prompts.mode == CreditPrompts.BATTLE,
			"the player's side: a blank line in the battle layout")


func _standard() -> void:
	var f := _game(GameFlow.MODE_STANDARD)
	f.battle_words.clock = PackedInt32Array([60, 0, 1, 2, 30, 0, 0])
	var it := _items(f, 0x30)
	check(_at(it, CreditPrompts.ANCHORS[0]) == "STAGE 3  1'02\"50", "the player's STAGE n and time, shown though it blinks (%s)" % [it])
	check(_at(it, CreditPrompts.ANCHORS[1]) == "-", "the other side's prompt blinks off")
	check(_bottom(it) == "-", "the battle layout has no credit line")
	var seq := []
	for t in [0, 0x40, 0x80, 0xc0]:
		seq.append(_at(_items(f, t), CreditPrompts.ANCHORS[1]))
	check(seq == [" ", "PRESS P2 START", "TO JOIN IN", "PRESS P2 START"], "with a credit, FREE PLAY's blank (%s)" % [seq])
	check(f.can_challenge(1) and not f.can_challenge(0), "the other side may challenge")
	f.free_play = false
	f.credits = PackedInt32Array([0, 0])
	check(_at(_items(f), CreditPrompts.ANCHORS[1]) == CreditPrompts.INSERT
			and _at(_items(f, 0x40), CreditPrompts.ANCHORS[1]) == "CREDIT(S) 0", "without one: the start prompt, in turn the credit")
	f.free_play = true
	f.battle_words.hud = false
	check(_at(_items(f), CreditPrompts.ANCHORS[0]) == "-", "the HUD flag off: no status")
	for r in [[3, false], [4, true], [5, true], [0xa, false], [0xc, true]]:
		f.battle_words.phase = 5
		f.battle_words.result = r[0]
		check((CreditPrompts.rule(f, 1) == CreditPrompts.Rule.WAIT) == r[1], "phase 5, result %d: PLEASE WAIT %s" % r)
	check(_at(_items(f), CreditPrompts.ANCHORS[1]) == CreditPrompts.PLEASE_WAIT and not f.can_challenge(1), "PLEASE WAIT, no join")
	f.vs_offer[1] = GameFlow.Count.new()
	_items(f)
	check(f.vs_offer[1] == null, "a waiting battle clears the offer (FUN_001ae370)")
	f.battle_words.phase = 2
	f.phase = GameFlow.PHASE_ENDING
	check(CreditPrompts.rule(f, 1) == CreditPrompts.Rule.CANNOT, "the ending: CANNOT JOIN")
	f.phase = GameFlow.PHASE_GAME_OVER
	check(CreditPrompts.rule(f, 1) == CreditPrompts.Rule.WAIT, "the game over: PLEASE WAIT")


func _continue() -> void:
	var f := _game(GameFlow.MODE_STANDARD)
	f.phase = GameFlow.PHASE_CONTINUE
	f.battle_words.hud = false
	f.phase_frame = CreditPrompts.CONTINUE_PLAYS + 1       # the overlay sees the last update's frame, 10
	var at := Vector2(CreditPrompts.LINE_X, CreditPrompts.CONTINUE_Y)
	check(_at(_items(f), at) == "-" and f.prompts.mode == CreditPrompts.BATTLE, "phase 8's first frames: the side still plays")
	f.phase_frame = CreditPrompts.CONTINUE_PLAYS + 2
	var t := TextBank.shared().text(BattleText.TEXT + CreditPrompts.T_CONTINUE, "")
	var it := _items(f)
	check(_at(it, at) == t and _bottom(it) == "-", "past 10 frames: PRESS START BUTTON at (320, 400) (%s)" % [it])
	check(_at(it, CreditPrompts.ANCHORS[1]) == CreditPrompts.PLEASE_WAIT, "the other side: PLEASE WAIT")
	check(not f.can_challenge(1), "no challenge in phase 8")


func _versus() -> void:
	var f := _game(GameFlow.MODE_VERSUS)
	f.champion = 0
	var it := _items(f)
	check(_at(it, CreditPrompts.ANCHORS[0]) == " " and _at(it, CreditPrompts.ANCHORS[1]) == " ", "no wins yet: both blank")
	f.versus[0].wins = 1
	it = _items(f)
	check(_at(it, CreditPrompts.ANCHORS[0]) == "CHAMPION 1 WIN" and _at(it, CreditPrompts.ANCHORS[1]) == "CHALLENGER",
			"CHAMPION 1 WIN / CHALLENGER (%s)" % [it])
	f.versus[0].wins = 1200
	check(_at(_items(f), CreditPrompts.ANCHORS[0]) == "CHAMPION 999 WINS", "the wins shown up to 999")
	check(not f.can_challenge(1), "both play: no join")
	# the champion's mode select: the loser's offer and its count
	f.scene = GameFlow.MODE_SELECT
	f.versus[0].wins = 1
	f.vs_offer[1] = GameFlow.Count.new()
	it = _items(f)
	check(_at(it, Vector2(368, 82)) == "VERSUS CONTINUE? 9" and (f.vs_offer[1] as GameFlow.Count).count == 9,
			"VERSUS CONTINUE? at (368, 82), stepped by the overlay (%s)" % [it])
	check(f.can_challenge(1), "the loser may come back at the champion's mode select (mode 0xd)")
	f.mode = GameFlow.MODE_NONE
	_items(f)
	check(f.vs_offer[1] == null, "CANNOT JOIN clears the offer")


func _modes() -> void:
	var f := _game(GameFlow.MODE_TRAINING)
	f.challenge_training = false
	check(CreditPrompts.rule(f, 1) == CreditPrompts.Rule.CANNOT, "training, CHALLENGER AT TRAINING off: CANNOT JOIN")
	f.challenge_training = true
	check(f.can_challenge(1), "... on: a join")
	var hint := CreditPrompts.HINT_FMT % TextBank.shared().text(BattleText.TEXT + CreditPrompts.T_HINT[1], "")
	check(_at(_items(f, 0x40), CreditPrompts.ANCHORS[0]) == hint and _at(_items(f, 0x30), CreditPrompts.ANCHORS[0]) == " ",
			"the training hints in turn, blank while the blink is off")
	var g := _game(GameFlow.MODE_LEGEND)
	g.settings.challenger_legend = false
	check(CreditPrompts.rule(g, 1) == CreditPrompts.Rule.CANNOT, "Legend, CHALLENGER AT LEGEND off: CANNOT JOIN")
	g.settings.challenger_legend = true
	check(CreditPrompts.rule(g, 1) == CreditPrompts.Rule.OPEN, "... on: open")
	g.legend_words = {"battle": 4}                    # GameFlow.legend_intro
	check(_at(_items(g), CreditPrompts.ANCHORS[0]) == "BATTLE 4", "BATTLE n")
	g.legend_words.final = true
	check(_at(_items(g), CreditPrompts.ANCHORS[0]) == "FINAL BATTLE", "past battle 7: FINAL BATTLE")
	g.legend_words.boss = 2
	check(_at(_items(g), CreditPrompts.ANCHORS[0]) == "VS LEGEND!!", "a Legend boss: VS LEGEND!!")


## The flow's join through the overlay: a start in the title joins, not while it fades in.
func _flow_join() -> void:
	var f := _flow()
	f.scene = GameFlow.BOOT
	f.goto(GameFlow.TITLE, 1)
	for _i in 2 + ScreenFade.DIM_TAIL:
		f.step(PackedInt32Array([0, 0]))
	check(f.scene == GameFlow.TITLE, "the title")
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(not f.in_game, "no join while the title fades in")
	var drawn := false
	for _i in GameFlow.FADE_IN_LONG:
		f.step(PackedInt32Array([0, 0]))
		drawn = drawn or not f.text.draws.is_empty()
	# the title's PRESS P1/P2 START (the join's own frame draws nothing since FREE PLAY is left out: the mode select's lines
	# for the player are blank, P2's first step is the blank credit)
	check(drawn or not f.text.font.ok, "the overlay's runs are the flow's letters")
	while f.key_on > 0:                                # the title's line, just keyed: a goto waits for it (test_game_flow.gd)
		f.step(PackedInt32Array([0, 0]))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.in_game and f.player == 0 and f.next_scene == GameFlow.MODE_SELECT and f.kind == 0, "then a start joins")
	# FUN_00192768 runs the overlay (its join's sc3_scene_goto: the dim FUN_001a6028) before the scene's task, whose update
	# steps the dim (FUN_001a60c8) in the same frame; the mode select's two tasks each step it.
	check(f.screen.dimming and is_equal_approx(f.screen.brightness, 1.0 - 2.0 / GameFlow.FADE),
			"the join's dim takes its first step in the join's frame (%s)" % f.screen.brightness)
	check(f.fade == GameFlow.FADE and f.fade_frame == 1, "and so does the scene change's count (%d)" % f.fade_frame)



## The overlay's gate (GameFlow.gate, FUN_0019e5e8): off, no lines and no start, but the starts pressed meanwhile are pressed anew
## in the frame it is on again.  Regression: the port drew the lines and lost such a start in the select's exit and dims.
func _gate() -> void:
	var none := PackedInt32Array([0, 0])
	var p2 := PackedInt32Array([0, GameFlow.PAD_START])
	var f := _game(GameFlow.MODE_STANDARD)
	f.step(none)
	check(not f._overlay_runs.is_empty() or not f.text.font.ok, "the gate on: the overlay's lines")
	f.battle_words.gate = false
	f.step(p2)
	f.step(none)
	check(f._overlay_runs.is_empty() and f.challenger < 0 and f.kept_starts == [false, true], "off: no lines, P2's start kept")
	f.battle_words.paused = true
	f.step(none)
	check(not f._overlay_runs.is_empty() or not f.text.font.ok, "a pause draws the overlay with the gate off")
	f.battle_words.paused = false
	f.battle_words.gate = true
	f.step(none)
	check(f.challenger == 1 and f.kept_starts == [false, false], "on again: the kept start challenges")
	# the select's exit keeps a start for scene 8's first frame
	var g := _game(GameFlow.MODE_STANDARD)
	g.scene = GameFlow.LOAD
	check(g.gate(), "the select: on")
	g.select_exit = {"legend": true}
	check(not g.gate(), "its exit: off")
	g.step(p2)
	g.select_exit = {}
	g.goto(GameFlow.BATTLE, 0, false)
	check(not g.gate(), "... until scene 8's init")
	g.battle_words.phase = 5
	g.battle_words.result = 5
	g.step(none)
	check(g.scene == GameFlow.BATTLE and g.challenger < 0 and g.battle_words.phase == 0, "scene 8 starts in phase 0")
	g.step(none)
	check(g.challenger < 0 and g._overlay_runs.is_empty(), "its first frame: the overlay runs before the init, still off")
	g.step(none)
	check(g.challenger == 1, "... and takes the start kept from the select's exit")
	for t in _select_gates():
		var want: Array = [[GameFlow.MODE_SELECT, 0, 1], [GameFlow.LOAD, 0, 31]] if t[0] == GameFlow.MODE_SELECT \
				else [[GameFlow.LOAD, 0, 32], [GameFlow.BATTLE, 0, 1]]
		check(t[1] == want, "the gate around the select, from scene 0x%x: %s (the game %s, credit_gate1.json)" % [t[0], t[1], want])
	g = _game(GameFlow.MODE_STANDARD)
	g.scene = GameFlow.MODE_SELECT
	g.goto(GameFlow.LOAD)
	check(not g.gate(), "sc3_start_battle's dim into the select: off")
	# scene 8 takes a start under an attract bout's dim, the title under its own does not
	for c in [[GameFlow.BATTLE, true], [GameFlow.TITLE, false]]:
		var a := _flow()
		a.scene = GameFlow.RANKING if c[0] == GameFlow.TITLE else GameFlow.TITLE
		a.mode = GameFlow.MODE_ATTRACT
		a.kind = GameFlow.KIND_ROTATION
		a.goto(c[0])
		a.step(PackedInt32Array([GameFlow.PAD_START, 0]))
		check(not a.in_game, "the goto's own frame, scene 0x%x's word not in yet: no start" % c[0])
		a.step(none)
		a.step(PackedInt32Array([GameFlow.PAD_START, 0]))
		check(a.in_game == c[1] and (a.next_scene == GameFlow.MODE_SELECT) == c[1], "a start under the dim into scene 0x%x: %s" % c)


## A bout's changes of the gate from its load to its fight: [phase, phase time, load task's state, gate] of each.  `special`: an
## attract bout.
func _gates(special: bool) -> Array:
	var b := _bout(GameFlow.MODE_ATTRACT if special else GameFlow.MODE_STANDARD, special)
	b.battle_load()
	var out := []
	var last := -1
	for _i in 1600:
		b.step(PackedInt32Array([0, 0]), [])
		b.world_step()
		var on := int(CreditPrompts.words_of(b).gate)
		if on != last:
			out.append([b.round.phase(), b.vm.gs32(RoundFlow.G_PHASE_TIME), b.vm.gs32(BattleLoad.G_TASK), on])
			last = on
		if b.round.phase() == 2 and b.vm.gs32(RoundFlow.G_PHASE_TIME) > 0:
			break
	b.dispose()
	return out


## The gate at the ends of the frames around the select, as `[scene it is left from, [[scene word, gate, frames] ...]]` while it is
## off: the mode select's start with its dim, and the select's exit into scene 8.
func _select_gates() -> Array:
	var none := PackedInt32Array([0, 0])
	var out := []
	for from in [GameFlow.MODE_SELECT, GameFlow.LOAD]:
		var f := _game(GameFlow.MODE_VERSUS)
		f.scene = from
		f.step(none)
		if from == GameFlow.MODE_SELECT:
			f.goto(GameFlow.LOAD)
		else:
			f.select_done({"stage": 6})
		var words := []
		while not f.gate() and words.size() < 100:
			words.append([f.bgm.scene, 0])
			f.step(none)
		out.append([from, _runs(words)])
	return out


## [word, gate] pairs as runs [word, gate, frames].
static func _runs(words: Array) -> Array:
	var out := []
	for w: Array in words:
		if not out.is_empty() and out[-1][0] == w[0] and out[-1][1] == w[1]:
			out[-1][2] += 1
		else:
			out.append([w[0], w[1], 1])
	return out


func _bout(mode: int, special: bool) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode)
	b.set_humans([not special, false])
	b.legs_on = false
	b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), GameFlow.KIND_ROTATION if special else 0)
	return b


## The bout's word of the gate (RoundFlow.gate): on at the load's start, off with its task's state 2, on at frame 3 of phase 6 (a
## player's bout) or 1 (the attract's), off in the intro's last 5 frames, on at the fight's frame 0; off for phase 0xa's one frame.
func _bout_gate() -> void:
	var off := RoundFlow.INTRO - RoundFlow.GATE_OFF_TAIL
	var got := _gates(false)
	check(got == [[0, 0, 1, 1], [0, 0, 2, 0], [6, 3, 0, 1], [1, off, 0, 0], [2, 0, 0, 1]], "a player's bout: the gate %s" % [got])
	got = _gates(true)
	off = RoundFlow.INTRO_SPECIAL - RoundFlow.GATE_OFF_TAIL
	check(got == [[0, 0, 1, 1], [0, 0, 2, 0], [1, 3, 0, 1], [1, off, 0, 0], [2, 0, 0, 1]], "an attract bout: the gate %s" % [got])
	var b := _bout(GameFlow.MODE_STANDARD, false)
	b.round.set_phase(RoundFlow.NEXT_ROUND)
	check(not CreditPrompts.words_of(b).gate, "phase 0xa: off")
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()
	check(b.round.phase() == 1 and CreditPrompts.words_of(b).gate, "the next round's intro: on")
	b.dispose()


## The gate of every bout of a capture that holds it (credit_gate1.json) from its load to its fight, and the rounds' phase 0xa,
## against the port's (`_gates`).  A read inside the tick finds the time a set phase starts from, -1, for the frame 0.  The start
## kept while the gate was off joins in the frame after it is on.
func _gate_capture(frames: Array) -> void:
	var want := {true: _gates(true), false: _gates(false)}
	var bouts := 0
	var rounds := 0
	var bad := []
	var kept := -1
	for i in range(1, frames.size()):
		var w: Dictionary = frames[i]
		var prev: Dictionary = frames[i - 1]
		if w.latches[0] and not prev.latches[0]:
			kept = i
			check(int(w.gate) == 0, "a start is kept while the gate is off")
		if prev.latches[0] and not w.latches[0]:
			check(int(prev.gate) == 1 and int(w.frame) - int(prev.frame) == 1 and int(w.scene) == GameFlow.MODE_SELECT
					and int(frames[i - 2].gate) == 0, "the kept start joins in the frame after the gate is on")
		if int(w.scene) != GameFlow.BATTLE:
			continue
		if int(w.phase) == RoundFlow.NEXT_ROUND:
			rounds += 1
			check(int(w.gate) == 0 and int(frames[i + 1].gate) == 1 and int(frames[i + 1].phase) == 1, "phase 0xa: off for its frame")
		if int(w.load) != 1 or int(prev.load) == 1:
			continue
		var got := []
		var last := -1
		for j in range(i, frames.size()):
			var x: Dictionary = frames[j]
			if int(x.scene) != GameFlow.BATTLE:
				break
			if int(x.gate) != last:
				last = int(x.gate)
				got.append([int(x.phase), maxi(int(x.phase_frame), 0), int(x.load), last])
			if int(x.phase) == 2 and int(x.phase_frame) > 0:
				bouts += 1
				if got != want[int(w.kind) != 0]:
					bad.append([int(w.frame), got])
				break
	print("the overlay's gate: %d bouts, %d rounds, a kept start %s, off %s" % [bouts, rounds, kept >= 0, bad.slice(0, 3)])
	check(bouts >= 5 and rounds >= 4 and kept >= 0 and bad.is_empty(), "the gate equals the game's in every bout")
	# around the select: off from the start's frame (sc3_start_battle) to the select's set-up, and in its exit to scene 8's init
	for t in _select_gates():
		var seen := 0
		for i in range(1, frames.size()):
			if int(frames[i].gate) or not int(frames[i - 1].gate) or int(frames[i].scene) != t[0]:
				continue
			var words := []
			var j := i
			while j < frames.size() and int(frames[j].gate) == 0:
				check(int(frames[j].frame) - int(frames[j - 1].frame) == 1, "no frame missed around the select")
				words.append([int(frames[j].scene), 0])
				j += 1
			seen += 1
			check(_runs(words) == t[1], "the gate off around the select, from scene 0x%x: game %s, port %s" % [t[0], _runs(words), t[1]])
		check(seen == 1, "scene 0x%x left once (%d)" % [t[0], seen])


## The layout word DAT_00522af0 against `credit_standard1.json` frame by frame.  The overlay runs first in the game's frame
## (FUN_00192768), so frame k's overlay sees the words frame k - 1 ended with (the scene, the battle kind, the mode, the phase, the
## result code, the human side, the HUD flag) and frame k's vsync count; a frame whose predecessor was not polled takes the
## captured word and is not compared.  The frames before the first nonzero word (the boot's, before the scene manager's first
## pass) are skipped.
## PINE reads while the EE runs, so a poll may land inside the next frame's pass, after P1's call and before P2's: such a frame
## shows what P1's call alone writes on its own words (phase 8's entry: 3 for the continuing side), and is counted apart.
func _capture() -> void:
	var path := OS.get_environment("SC3_CREDIT_CAPTURE")
	if path == "":
		print("capture check skipped (SC3_CREDIT_CAPTURE not set)")
		return
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap.frames
	if frames[0].has("gate"):
		_gate_capture(frames)
	var first := 0
	while first < frames.size() and int(frames[first].layout) == 0:
		first += 1
	var f := _flow()
	f.prompts.mode = int(frames[first].layout)
	var compared := 0
	var bad := 0
	var mid := 0
	var seen := {}
	for i in range(first + 1, frames.size()):
		var prev: Dictionary = frames[i - 1]
		var fr: Dictionary = frames[i]
		if int(fr.frame) != int(prev.frame) + 1:
			f.prompts.mode = int(fr.layout)
			continue
		var before := f.prompts.mode
		_words(f, prev, int(fr.frame))
		if int(prev.get("gate", 1)) != 0:            # off, the overlay does not run (`_gate_capture`)
			f.overlay()
		compared += 1
		seen[int(fr.layout)] = seen.get(int(fr.layout), 0) + 1
		if f.prompts.mode == int(fr.layout):
			continue
		var after := f.prompts.mode
		f.prompts.mode = before                     # the next pass's P1 call on this frame's own words
		_words(f, fr, int(fr.frame) + 1)
		f.prompts._side(f, 0, f.text.font, f.text.st, [])
		if f.prompts.mode == int(fr.layout):
			mid += 1
			f.prompts.mode = after
			continue
		bad += 1
		if bad <= 5:
			print("  frame %d: scene 0x%x kind %d phase 0x%x: the port's layout %d, the game's %d" % [int(fr.frame),
					int(prev.scene), int(prev.kind), int(prev.phase), after, int(fr.layout)])
		f.prompts.mode = int(fr.layout)
	print("credit overlay: %d frames compared from the first with a layout word (frame %d), %d differ, %d polls inside the next pass; the game's layouts %s"
			% [compared, int(frames[first].frame), bad, mid, seen])
	check(compared > 1000 and bad == 0 and mid * 1000 < compared,
			"the layout word equals the game's in every compared frame (%d of %d)" % [bad, compared])
	# the battle layout needs a player's bout (kind 0 in scene 8): an attract-only capture (credit_attract3.json) has none to hold
	var player_bout := frames.any(func(w: Dictionary) -> bool: return int(w.scene) == GameFlow.BATTLE and int(w.kind) == 0)
	check(seen.has(CreditPrompts.ATTRACT), "the capture holds the attract layout")
	check(seen.has(CreditPrompts.BATTLE) or not player_bout, "the capture holds the battle layout when it has a player's bout")


## The captured words a frame's overlay reads, and the vsync count `t`.
func _words(f: GameFlow, w: Dictionary, t: int) -> void:
	f.scene = int(w.scene)
	f.kind = int(w.kind)
	f.mode = int(w.mode)
	f.player = int(w.human)
	f.phase = GameFlow.PHASE_BOUT
	f.battle_words = {"phase": int(w.phase), "result": int(w.result), "hud": int(w.hud) != 0}
	f.ticks = t
