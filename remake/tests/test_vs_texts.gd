extends SceneTree
## Tests of remake/engine/vs_texts.gd (VsTexts) in BattleLoad / RoundFlow (docs/03 2.4.1 "The VS texts"; B03 FUN_0019fd40, called by
## scene 8's case 2 every frame of the battle load).
##
##   godot --headless --path remake --script res://tests/test_vs_texts.gd
##
## Without assets (a synthetic font of 10 x 12 cells, every code advancing 10): the title and subtitle by mode, kind and battle (the
## open cases draw none), the names' flag, the curtain's closing and the white copy word skipping only the title, the name ids (the
## Legend record's 0x80 on the computer's side), the versus wins of the incumbent, a boss's lower names, the opponent's head into the
## eye target (+0x44d0), the logo's pulse, and the draws' layout (the title's white line at priority 3 under three black copies 2 / 4 /
## 7 px lower, the names' four draws, the fit that moves and squeezes a long name, the logo's four passes); the round's `load_vs`
## through the load's last frame.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const TOL := 0.05

var failures := 0


func _initialize() -> void:
	_titles()
	_skip()
	_names()
	_eyes()
	_pulse()
	_layout()
	_fit()
	_logo()
	_hook()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _near(a: float, b: float, tol := TOL) -> bool:
	return absf(a - b) <= tol


## Two model-less fighters (ids 36 and 21) in a bout of `mode` and `kind`, the battle `battle`, the load started and one frame run.
func _bout(mode: int, kind := 0, battle := 1, humans := [true, false]) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode, kind)
	b.set_humans(humans)
	b.legs_on = false
	b.m.w16(P1 + MotionVM.F_ID, 36)
	b.m.w16(P2 + MotionVM.F_ID, 21)
	b.m.w16(MotionVM.g(RoundFlow.G_BATTLE), battle)
	b.battle_load()
	return b


func _frame(b: Bout) -> void:
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()


func _vs(b: Bout) -> VsTexts:
	return b.round.load.vs


static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	var font := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [font, font, font])
	return f


static func _text(id: int, fallback: String) -> String:
	return TextBank.shared().text(id, fallback)


## The title and subtitle by mode, kind and battle; whether the names draw.
func _titles() -> void:
	var stage := func(n: int) -> String: return VsTexts._fmt(_text(VsTexts.STAGE_LINE, "STAGE %d"), n)
	var battle := func(n: int) -> String: return VsTexts._fmt(_text(VsTexts.BATTLE_LINE, "BATTLE %d"), n)
	# [mode, kind, battle, title, subtitle, plain, names, label]
	var cases := [
		[1, 0, 3, _text(VsTexts.TITLE_STANDARD, "STANDARD MODE"), stage.call(3), "", true, "Standard"],
		[1, 0, 9, _text(VsTexts.TITLE_STANDARD, "STANDARD MODE"), _text(VsTexts.FINAL_STAGE, "FINAL STAGE"), "", true, "Standard, the final stage"],
		[0xd, 0, 4, "VERSUS", "", "", true, "versus"],
		[0x1a, 0, 1, "TRAINING MODE", "", "", true, "training"],
		[0x1b, 0, 7, _text(VsTexts.TITLE_LEGEND, "LEGEND MODE"), battle.call(7), "", true, "Legend, battle 7"],
		[0x1b, 0, 8, _text(VsTexts.TITLE_LEGEND, "LEGEND MODE"), _text(VsTexts.FINAL_BATTLE, "FINAL BATTLE"), "", true, "Legend, battle 8"],
		[1, 1, 3, _text(VsTexts.DEMONSTRATION, "DEMONSTRATION"), "", "", true, "attract kind 1"],
		[0xd, 2, 3, _text(VsTexts.DEMONSTRATION, "DEMONSTRATION"), "", "", true, "attract kind 2"],
		[0x13, 2, 3, "", "", "", false, "attract kind 2 in mode 0x13"],
		[1, 3, 3, _text(VsTexts.TITLE_STANDARD, "STANDARD MODE"), stage.call(3), "", true, "kind 3 follows the mode"],
		[7, 0, 3, "", "", "", false, "mode 7"],
		[10, 0, 3, "", "", "", false, "mode 10"],
		[0x10, 0, 3, "", "", "", false, "mode 0x10"],
		[0x13, 0, 3, "", "", "", false, "mode 0x13"],
		[3, 0, 3, "", "", "", true, "mode 3: text 0, the names"],
		[0x12, 0, 3, "", "", "", true, "mode 0x12: text 0, the names"],
		[2, 0, 5, "", "", _text(VsTexts.STAGE_LINE, "STAGE %d"), true, "another mode: the plain line"],
	]
	for c in cases:
		var b := _bout(c[0], c[1], c[2])
		_frame(b)
		var v := _vs(b)
		check(v.shown, "%s: called" % c[7])
		check(v.title == c[3], "%s: title '%s' (%s)" % [c[7], c[3], v.title])
		check(v.subtitle == c[4], "%s: subtitle '%s' (%s)" % [c[7], c[4], v.subtitle])
		check(v.plain == c[5], "%s: plain line (%s)" % [c[7], v.plain])
		check(v.names == c[6], "%s: names %s" % [c[7], c[6]])
		b.dispose()
	for g in [[1, true, "STAGE %d", 6], [0, false, "", 0]]:           # mode 0x14: DAT_00419d24 = 1 shows the stage line and the names
		var b := _bout(0x14, 0, 6)
		b.m.w32(MotionVM.g(BattleLoad.G_TEXT_IF), g[0])
		_frame(b)
		check(_vs(b).names == g[1], "mode 0x14, DAT_00419d24 %d: names %s" % [g[0], g[1]])
		check(_vs(b).subtitle == (VsTexts._fmt(_text(VsTexts.STAGE_LINE, "STAGE %d"), 6) if g[1] else ""), "mode 0x14: its subtitle")
		b.dispose()


## The curtain's closing (FUN_001f1068 = 1) and the white copy word skip the title lines; the names draw whatever the mode (the
## switch is jumped over: mode 7's and 0x13's names too).
func _skip() -> void:
	for mode in [1, 7, 0x13]:
		var b := _bout(mode)
		var sf := ScreenFade.new()
		sf.curtain = Curtain.new()
		b.round.screen = sf
		_frame(b)
		var v := _vs(b)
		check(v.names == (mode == 1), "mode %d: without a curtain the names follow the mode" % mode)
		sf.curtain.start()
		check(sf.curtain.state() == Curtain.State.CLOSING, "the curtain closes")
		v.frame(b.round.load)
		check(v.title == "" and v.subtitle == "" and v.plain == "" and v.names, "mode %d: closing: no title, the names" % mode)
		while sf.curtain.state() == Curtain.State.CLOSING:
			sf.curtain.step(8)
		v.frame(b.round.load)
		check(v.names == (mode == 1), "mode %d: closed: the mode again" % mode)
		sf.curtain.copy_armed = true
		v.frame(b.round.load)
		check(v.title == "" and v.subtitle == "" and v.names, "mode %d: the white copy word skips the title" % mode)
		b.dispose()


## The name ids, the Legend record's 0x80 on the computer's side, the incumbent's versus wins, the bosses' lower names.
func _names() -> void:
	var b := _bout(1)
	_frame(b)
	check(_vs(b).ids == [36, 21] and _vs(b).wins == [0, 0] and not _vs(b).low, "plain: the fighters' ids, no wins, not low")
	b.m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), 2)
	b.m.w8(MotionVM.g(Bout.G_COMPUTER_SIDE), 1)
	_vs(b).frame(b.round.load)
	check(_vs(b).ids == [36, VsTexts.LEGEND_ID], "the Legend record's name on the computer's side: %s" % [_vs(b).ids])
	b.m.w8(MotionVM.g(Bout.G_COMPUTER_SIDE), 0)
	_vs(b).frame(b.round.load)
	check(_vs(b).ids == [VsTexts.LEGEND_ID, 21], "... on side 0 when the computer plays it")
	b.dispose()
	var v := _bout(0xd, 0, 1, [true, true])
	v.set_incumbent(1)
	v.m.w16(P1 + VsTexts.F_VERSUS_WINS, 4)
	v.m.w16(P2 + VsTexts.F_VERSUS_WINS, 1234)
	_frame(v)
	check(_vs(v).wins == [0, 999], "versus: the incumbent's wins alone, at most 999: %s" % [_vs(v).wins])
	v.m.w16(P2 + VsTexts.F_VERSUS_WINS, -3)
	_vs(v).frame(v.round.load)
	check(_vs(v).wins == [0, -3], "a negative count is not clamped up (drawn only above 0)")
	v.dispose()
	var s := _bout(1)
	s.m.w16(P2 + 0x2320, 0x26)
	_frame(s)
	check(_vs(s).low, "a boss: the names lower")
	s.dispose()


## The eye target +0x44d0: the opponent's head (slot 5 of its current array) x 1.0999999, y + 0.099999994 + 20, z 0.29999998.
## The load step runs at the head of the next tick, after the fighters' pose steps, whose FUN_001df400 turned the arrays
## (MotionVM.next_array): it reads the array this frame's pose made current, not the one current before the frame (regression:
## the test wrote the head there and passed only while a model-less fighter's arrays never turned).
func _eyes() -> void:
	var b := _bout(1)
	var o := P2
	var before := o + WorldStep.ARRAYS + b.m.s32(o + 0xb90) * WorldStep.ARRAY_STRIDE + VsTexts.HEAD_AT
	var head := o + WorldStep.ARRAYS + (b.m.s32(o + 0xb90) + 1) % 3 * WorldStep.ARRAY_STRIDE + VsTexts.HEAD_AT
	check(b.m.has(head, 8) and b.m.has(before, 8), "the model-less opponent's head slots are in memory")
	b.m.wf(before, 9.0)                   # the last frame's array: not read
	b.m.wf(before + 4, 9.0)
	b.m.wf(head, 0.5)
	b.m.wf(head + 4, 1.75)
	_frame(b)
	check(b.m.s32(o + 0xb90) == (head - VsTexts.HEAD_AT - o - WorldStep.ARRAYS) / WorldStep.ARRAY_STRIDE,
			"the frame's pose step made the head's array current")
	var t := P1 + VsTexts.F_EYE_TARGET
	check(b.m.f32(t) == EeMem.f(0.5 * EeMem.f(1.0999999)), "x: the head x 1.0999999 (%f)" % b.m.f32(t))
	check(b.m.f32(t + 4) == EeMem.f(EeMem.f(1.75 + EeMem.f(0.099999994)) + 20.0), "y: + 0.099999994 + 20 (%f)" % b.m.f32(t + 4))
	check(b.m.u32(t + 8) == 0x3e999999, "z: 0.29999998")
	b.dispose()


## The logo's pulse: +0.016666666 a call modulo 1 while the names draw, its brightness 0.75 + 0.25 sin(turns).
func _pulse() -> void:
	var b := _bout(1)
	var v := _vs(b)
	var seen := 0.0
	var wrapped := -1
	for n in 70:
		_frame(b)
		if v.pulse < seen and wrapped < 0:
			wrapped = n
		seen = v.pulse
	check(wrapped == 60 or wrapped == 59, "the pulse wraps after about 60 calls (%d)" % wrapped)
	check(v.pulse >= 0.0 and v.pulse < 0.2, "... and goes on from 0 (%f)" % v.pulse)
	v.pulse = 0.0
	check(v.glow() == 0.75, "glow at 0: 0.75")
	v.pulse = 0.25
	check(_near(v.glow(), 1.0, 0.0001), "glow at a quarter turn: 1")
	v.pulse = 0.75
	check(_near(v.glow(), 0.5, 0.0001), "glow at three quarters: 0.5")
	b.dispose()
	var n7 := _bout(7)                                      # no names: the pulse stands still
	_frame(n7)
	_frame(n7)
	check(_vs(n7).pulse == 0.0, "no names: the pulse does not step")
	n7.dispose()


## The draws' layout on a font of 10 x 12 cells: the versus title's white line (priority 3) at (290, 24) under three black copies
## (priority 2, additive-blended words 0xd8 / 0x80 / 0x20) 2 / 4 / 7 px lower and wider by 1.01 / 1.03 / 1.05; the subtitle at y 60.
func _layout() -> void:
	var f := _font()
	var b := _bout(1, 0, 3)
	_frame(b)
	var v := _vs(b)
	var d := v.draws(f)
	var runs: Array = d.map(func(x: Dictionary) -> Dictionary: return x.text)
	var white: Array = runs.filter(func(r: Dictionary) -> bool: return r.priority == 3)
	check(white.size() == 2, "a title and a subtitle line at priority 3 (%d)" % white.size())
	var title: Dictionary = white[0]
	var cw := _text(VsTexts.TITLE_STANDARD, "STANDARD MODE").length() * 10.0
	check(title.modulate == SysFont.rgbaq(Color(1, 1, 1, 1), 0), "the title is white")
	check(_near(title.quads[0][0].position.x, 320.0 - cw / 2.0) and _near(title.quads[0][0].position.y, 24.0),
			"the title is centred on (320, 30): %s" % [title.quads[0][0].position])
	var i := runs.find(title)
	for k in 3:
		var sh: Dictionary = runs[i + 1 + k]
		var w: float = cw * VsTexts.SHADOW_SX[k]
		check(sh.priority == 2 and sh.blend == SysFont.BLENDS[1], "shadow %d: priority 2, the blend 1" % k)
		check(sh.modulate == SysFont.rgbaq(SysFont.word_colour(VsTexts.SHADOW_WORDS[k]), 1), "shadow %d: its colour word" % k)
		check(_near(sh.quads[0][0].position.y, 24.0 + VsTexts.SHADOW_DY[k]) and _near(sh.quads[0][0].position.x, 320.0 - w / 2.0),
				"shadow %d: %s lower and wider" % [k, VsTexts.SHADOW_DY[k]])
		check(_near(sh.quads[0][0].size.x, 11.0 * VsTexts.SHADOW_SX[k]), "shadow %d: its scale" % k)
	var sub: Dictionary = white[1]
	check(_near(sub.quads[0][0].position.y, 54.0), "the subtitle is centred on y 60 (%f)" % sub.quads[0][0].position.y)
	check(runs.find(sub) > i + 3, "the subtitle after the title's shadows")
	# the names: per side four draws, the colour (1.25, 1.125, 1, 1) at palette 0xe, then black palette 0xc at 0.75 / 0.4 / 0.2
	for k in 2:
		var name := v.name_text(f, v.ids[k])
		var nw := name.length() * 10.0 * VsTexts.NAME_SCALE
		var main := runs.filter(func(r: Dictionary) -> bool: return r.palette == VsTexts.NAME_CODE)
		check(main.size() == 2, "a main name draw a side")
		var r: Dictionary = main[k]
		check(r.modulate == SysFont.rgbaq(VsTexts.NAME_COLOUR, 1) and r.blend == SysFont.BLENDS[1], "name %d: the gold colour" % k)
		check(_near(r.quads[0][0].position.x, VsTexts.NAME_X[k] - nw / 2.0, 0.1)
				and _near(r.quads[0][0].position.y, 379.0 - 12.0 * VsTexts.NAME_SCALE / 2.0, 0.1),
				"name %d: centred on (%.0f, 379): %s" % [k, VsTexts.NAME_X[k], r.quads[0][0].position])
		var at := runs.find(r)
		for s in 3:
			var sh: Dictionary = runs[at + 1 + s]
			var want: Array = VsTexts.NAME_SHADOWS[s]
			check(sh.palette == VsTexts.SHADOW_CODE and _near(sh.modulate.a, SysFont.rgbaq(Color(0, 0, 0, want[2]), 1).a, 0.0001)
					and sh.modulate.r == 0.0, "name %d shadow %d: black, palette 0xc, alpha %f" % [k, s, want[2]])
			check(_near(sh.quads[0][0].position.x, r.quads[0][0].position.x + VsTexts.NAME_STEP[k] * want[0], 0.1)
					and _near(sh.quads[0][0].position.y, r.quads[0][0].position.y + want[1], 0.1),
					"name %d shadow %d: %s px out, %s lower" % [k, s, VsTexts.NAME_STEP[k] * want[0], want[1]])
	# a boss fights: the names at y 299
	b.m.w16(P2 + 0x2320, 0x26)
	v.frame(b.round.load)
	var low := v.draws(f).map(func(x: Dictionary) -> Dictionary: return x.text).filter(
			func(r: Dictionary) -> bool: return r.palette == VsTexts.NAME_CODE)
	check(_near(low[0].quads[0][0].position.y, 299.0 - 12.0 * VsTexts.NAME_SCALE / 2.0, 0.1), "a boss: the names at y 299")
	# versus: the incumbent's wins on (520, 300) in white, WIN for one
	b.dispose()
	var vb := _bout(0xd, 0, 1, [true, true])
	vb.set_incumbent(1)
	vb.m.w16(P2 + VsTexts.F_VERSUS_WINS, 1)
	_frame(vb)
	var is_wins := func(r: Dictionary) -> bool: return r.palette == 0 and r.priority == 2 and _near(r.quads[0][0].position.y, 294.0)
	var vruns := _vs(vb).draws(f).map(func(x: Dictionary) -> Dictionary: return x.text).filter(is_wins)
	check(vruns.size() == 1 and vruns[0].quads.size() == 4 and _near(vruns[0].quads[0][0].position.x, 520.0 - 25.0),
			"'1 WIN' (4 glyphs, a space) centred on (520, 300): %d runs" % vruns.size())
	vb.m.w16(P2 + VsTexts.F_VERSUS_WINS, 12)
	_vs(vb).frame(vb.round.load)
	var more := _vs(vb).draws(f).map(func(x: Dictionary) -> Dictionary: return x.text).filter(is_wins)
	check(more.size() == 1 and more[0].quads.size() == 6 and _near(more[0].quads[0][0].position.x, 520.0 - 35.0),
			"'12 WINS' (6 glyphs) centred on x 520")
	vb.m.w16(P2 + VsTexts.F_VERSUS_WINS, 0)
	_vs(vb).frame(vb.round.load)
	check(_vs(vb).draws(f).map(func(x: Dictionary) -> Dictionary: return x.text).filter(is_wins).is_empty(), "no wins: no line")
	vb.dispose()


## The fit: a name wider than 272 px moves in from the middle (its half width past x 296 / 344); one that then reaches past x 20 / 620
## is squeezed to 276 px at x 158 / 482.
func _fit() -> void:
	var f := _font()
	var b := _bout(1)
	b.m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), 1)
	_frame(b)
	var v := _vs(b)
	for c in [[0, 42, 23.0, 0.65, "moves in"], [0, 50, 20.0, 276.0 / 325.0 * 0.65, "squeezed"],
			[1, 42, 480.0 + (344.0 - (480.0 - 136.5)) - 136.5, 0.65, "moves out"], [1, 50, 344.0, 276.0 / 325.0 * 0.65, "squeezed"]]:
		b.m.w8(MotionVM.g(Bout.G_COMPUTER_SIDE), c[0])
		v.record_name = "A".repeat(c[1])
		v.frame(b.round.load)
		var runs := v.draws(f).map(func(x: Dictionary) -> Dictionary: return x.text).filter(
				func(r: Dictionary) -> bool: return r.palette == VsTexts.NAME_CODE)
		var r: Dictionary = runs[c[0]]
		check(_near(r.quads[0][0].position.x, c[2], 0.1), "side %d, %d letters (%s): the name starts at x %.2f (%.3f)" % [c[0], c[1], c[4], c[2],
				r.quads[0][0].position.x])
		check(_near(r.quads[0][0].size.x, 11.0 * c[3], 0.01), "side %d, %d letters (%s): the scale %.3f" % [c[0], c[1], c[4], c[3]])
	var empty := VsTexts.new()
	check(empty.name_text(f, 0xf0) == "" and empty.name_text(f, -1) == "" and empty.name_text(f, VsTexts.LEGEND_ID) == "",
			"no name for an id past 0xef, below 0 or the Legend id without a record")
	b.dispose()


## The logo (side 0's pass): the additive glow, the gold copy, two black copies 4 p apart; p = 0.75 + 0.25 sin(pulse).
func _logo() -> void:
	var f := _font()
	var b := _bout(1)
	_frame(b)
	var v := _vs(b)
	v.pulse = 0.25
	var p := v.glow()
	check(p == 1.0, "p at a quarter turn")
	var runs := v.draws(f).map(func(x: Dictionary) -> Dictionary: return x.text)
	var glow_c := SysFont.rgbaq(Color(1.5, 1.55, 1.75, EeMem.f(p * EeMem.f(0.19999999))), 2)
	var gold_c := SysFont.rgbaq(Color(1.2, 1.25, 0.9, EeMem.f(p * EeMem.f(0.84999996))), 1)
	var black_c := SysFont.rgbaq(Color(0, 0, 0, EeMem.f(p * EeMem.f(0.45))), 1)
	var glow := runs.filter(func(r: Dictionary) -> bool: return r.blend == SysFont.BLEND_ADD)
	var gold := runs.filter(func(r: Dictionary) -> bool: return r.modulate == gold_c)
	var black := runs.filter(func(r: Dictionary) -> bool: return r.modulate == black_c)
	check(glow.size() == 11 and gold.size() == 11 and black.size() == 22, "the logo's four passes of 11 runs (the kerning codes split them): %d %d %d" % [
			glow.size(), gold.size(), black.size()])
	if glow.size() == 11 and gold.size() == 11 and black.size() == 22:
		check(glow.all(func(r: Dictionary) -> bool: return r.modulate == glow_c and r.priority == 2), "the glow: additive, 0.2 p")
		# 12 glyphs of 10 less the kerning 2 + 1 + 1 + 2 + 1 + 1 + 1 + 1 + 2 + 1 = 13: 107 wide; the small font is the first of the three
		check(_near(glow[0].quads[0][0].position.x, 320.0 - 53.5) and _near(glow[0].quads[0][0].position.y, 432.25 - 6.0),
				"the glow centred on (320, 432.25): %s" % [glow[0].quads[0][0].position])
		check(_near(gold[0].quads[0][0].position.x, 322.0 - 53.5) and _near(gold[0].quads[0][0].position.y, 434.0 - 6.0),
				"the gold copy centred on (322, 434): %s" % [gold[0].quads[0][0].position])
		check(_near(black[0].quads[0][0].position.x, 322.0 + 4.0 * p - 53.5) and _near(black[11].quads[0][0].position.x, 322.0 - 4.0 * p - 53.5)
				and _near(black[0].quads[0][0].position.y, 435.0 - 6.0), "the black copies 4 p to each side on y 435: %s %s" % [
				black[0].quads[0][0].position, black[11].quads[0][0].position])
		check(runs.find(glow[0]) < runs.find(gold[0]) and runs.find(gold[0]) < runs.find(black[0]) and runs.find(black[0]) < runs.find(black[11]),
				"drawn in the game's order: glow, gold, black, black")
	v.pulse = 0.0
	check(is_equal_approx(v.glow(), 0.75), "p at 0 is 0.75")
	var n7 := _bout(7)
	_frame(n7)
	var none := _vs(n7).draws(f).filter(func(x: Dictionary) -> bool: return x.text.blend == SysFont.BLEND_ADD)
	check(none.is_empty(), "no names, no logo")
	n7.dispose()
	b.dispose()


## Round.load_vs: the texts of each load step, the step that ends the load too, none after it.
func _hook() -> void:
	var b := _bout(1)
	check(b.round.load_vs == null, "before the first step: none")
	var frames := 0
	var last_vs: VsTexts = null
	while b.round.load != null and frames < 400:
		_frame(b)
		frames += 1
		check(b.round.load_vs != null, "frame %d: the load's texts" % frames)
		last_vs = b.round.load_vs
	check(frames > 100 and b.round.load == null and last_vs != null and last_vs.shown, "the end frame had them (%d frames)" % frames)
	_frame(b)
	check(b.round.load_vs == null, "the frame after the load: none")
	b.dispose()
