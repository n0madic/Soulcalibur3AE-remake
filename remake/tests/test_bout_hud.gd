extends SceneTree
## Tests of remake/viewer/bout_hud.gd (BoutHud: the battle HUD, docs/05 4.4) and the HUD's inputs in the bout.
##
##   godot --headless --path remake --script res://tests/test_bout_hud.gd
##
## The life colour (FUN_001ea6c0's gradient, its extrapolation, FUN_0011aed0's HSV), the layout (the life strip, the round
## marks, the sprite anchors), the timer's text, scale and blink colour, the chip kind (FUN_002db0a0's overrides,
## FUN_001eaa40's lowest bit), the chip-kind word a side (regression: the life update wrote a byte at +side instead of a word at
## +4 side), the chips' spawn, length, motion and death, the stored kind-2 loss and its recoverable chip with the smoke, a won
## round's fade and glow, the HUD flag G_HUD of the round's intro / end, Legend's flash on the side behind (regression: the
## port lit the leading side), the trophy counts (their feed at the round set-up and the versus end, the pieces, the numbers'
## place), the Legend panel (dots, band, glow, the record's name) and the versus record in memory; the ring out's bar
## (RoundFlow.ring_out_bars at phase 3's frame 0: the bar emptied, the jolting chip under the HUD) and the HUD bits' drop at
## each tick's head (HitReact.clear_hud_bits; regression: the port never dropped them); the bars behind the names, see-through
## (regression: opaque).

var failures := 0
const P1 := MotionVM.P1
const P2 := MotionVM.P2


func _initialize() -> void:
	_colours()
	_layout()
	_timer()
	_kinds()
	_bar_kind_word()
	_chips()
	_ring_out()
	_bits_drop()
	_marks()
	_hud_flag()
	_keeps()
	_legend_flash()
	_name_bars()
	_trophies()
	_versus_memory()
	_panel()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 1e-5 and absf(a.g - b.g) < 1e-5 and absf(a.b - b.b) < 1e-5


func _vm() -> MotionVM:
	var m := EeMem.new()
	m.alloc(P1, MotionVM.FIGHTER_SIZE)
	m.alloc(P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	m.alloc(MotionVM.g(HitReact.G_BAR_KIND), 8)
	m.w32(P1 + MotionVM.F_OPP, P2)
	m.w32(P2 + MotionVM.F_OPP, P1)
	for k in 2:
		var f: int = [P1, P2][k]
		m.w8(f + MotionVM.F_SLOT, k)
		m.wf(f + AttractDirector.LIFE_PER_UNIT, 1.0)
		m.wf(f + RoundFlow.BAR, 240.0)
		m.w32(f + RoundFlow.NEEDED, 2)
	return MotionVM.new(m)


func _colours() -> void:
	check(near(BoutHud.life_colour(1.0), Color(0, 230 / 255.0, 0)), "life per 240 of 1: the first colour")
	check(near(BoutHud.life_colour(1.1), Color(24 / 255.0, 211 / 255.0, 72 / 255.0)), "1.1: half way to the second colour")
	check(near(BoutHud.life_colour(0.9), Color(0, 249 / 255.0, 0)), "0.9: the first line extended, clamped")
	var k := (1.3 - 1.2) / (1.41 - 1.2)
	check(near(BoutHud.life_colour(1.3), Color((48 - 16 * k) / 255.0, (192 - 160 * k) / 255.0, (144 + 111 * k) / 255.0)),
			"1.3: between the second and third colours: %s" % BoutHud.life_colour(1.3))
	check(near(BoutHud.life_colour(3.0), Color(240 / 255.0, 240 / 255.0, 248 / 255.0)), "above 2.5: the last colour")
	check(near(BoutHud.hsv(0.375, 1.0), Color(0.9, 0.3375, 0)), "HSV hue 0.375 (of 6), value 0.9: %s" % BoutHud.hsv(0.375, 1.0))
	check(near(BoutHud.hsv(2.0, 1.0), Color(0, 0.9, 0)), "hue 2: green")
	check(near(BoutHud.hsv(-1.0, 1.0), Color(0.9, 0.9, 0.9)), "a negative hue: grey")
	check(near(BoutHud.hsv(8.5, 0.5), BoutHud.hsv(2.5, 0.5)), "the hue wraps at 6")


func _layout() -> void:
	var v := BoutHud.life_strip(1, 1.0)
	check(v == PackedVector2Array([Vector2(387.5, 28), Vector2(601.5, 28), Vector2(375.5, 40), Vector2(589.5, 40)]),
			"P2's full strip from 55.5 px right of the centre, slanted 12 px: %s" % v)
	v = BoutHud.life_strip(0, 0.5)
	check(v == PackedVector2Array([Vector2(252.5, 28), Vector2(145.5, 28), Vector2(264.5, 40), Vector2(157.5, 40)]),
			"P1's half strip mirrored: %s" % v)
	check(BoutHud.mark_rect(1, 0) == Rect2(360, 41, 18, 32), "P2's first mark from x 360")
	check(BoutHud.mark_rect(0, 1) == Rect2(242, 41, 18, 32), "P1's second mark ends at x 260")
	check(BoutHud.sprite_rect(Vector2(10, 20), Vector2(4, 5), BoutHud.CENTRED) == Rect2(6, 15, 9, 11),
			"a centred sprite: its size is the half extent, one pixel more")
	check(BoutHud.sprite_rect(Vector2(10, 20), Vector2(4, 5), BoutHud.FROM_RIGHT) == Rect2(6, 20, 4, 5), "anchor mode 2")
	check(BoutHud.mark_count(9, 1) == 1 and BoutHud.mark_count(9, 0) == 9 and BoutHud.mark_count(3, 1) == 3,
			"above 8 rounds one mark in mode 1, all in mode 0")


func _timer() -> void:
	var t := BoutHud.timer_text(45.0, 0.0)
	check(t.text == "45" and t.scale == Vector2(0.5, 0.65) and t.palette == 0xe, "45 s: white, scale 0.5: %s" % t)
	t = BoutHud.timer_text(120.0, 0.0)
	check(t.text == "120" and is_equal_approx(t.scale.x, 0.4), "above 99 the narrow scale")
	check(BoutHud.timer_text(1500.0, 0.0).text == "999", "at most 999")
	t = BoutHud.timer_text(-1.0, 0.0)
	check(t.text == BoutHud.TIMER_INF and t.scale == BoutHud.TIMER_INF_SCALE, "a negative clock: the infinity glyphs")
	check(BoutHud.timer_text(5.0, 0.0).palette == 2, "under 10 s, the sine's non-negative half: red")
	check(BoutHud.timer_text(5.0, 0.75).palette == 0xe, "under 10 s, the negative half: white")
	check(BoutHud.timer_text(10.0, 0.0).palette == 0xe, "at 10 s: white")
	var hud := BoutHud.new()
	var vm := _vm()
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	vm.m.w32(MotionVM.g(RoundFlow.G_SECONDS), 10)
	hud.blink = 0.4
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.blink == 0.0 and hud.phase == 0.0, "exactly 10 s resets the blink")
	vm.m.w32(MotionVM.g(RoundFlow.G_SECONDS), 4)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.phase == 0.0 and absf(hud.blink - 0.1) < 1e-6, "the frame draws with the phase before its advance of (10 - 4) / 60")
	hud.free()


func _kinds() -> void:
	check(HitReact.low_bit(0) == 8 and HitReact.low_bit(0b100) == 2 and HitReact.low_bit(1 << 9) == 8 and HitReact.low_bit(0b1010) == 1,
			"FUN_001eaa40: the lowest of bits 0 .. 8, 8 with none")
	var vm := _vm()
	var m := vm.m
	m.w32(P1 + 0x3a1c, 0b100)
	check(BoutHud.chip_kind(m, P1, 2) == 2, "bit 2: the word's kind 2 stays")
	m.w32(P1 + 0x3a1c, 0b1)
	check(BoutHud.chip_kind(m, P1, 2) == 3, "bit 0: kind 3")
	m.w32(P1 + 0x3a1c, 0b1000)
	check(BoutHud.chip_kind(m, P1, 0) == 3, "bit 3: kind 3 (the life update's 0 overridden)")
	m.w32(P1 + 0x3a1c, 0b100000)
	check(BoutHud.chip_kind(m, P1, 3) == 0, "bit 5: kind 0")
	m.w32(P1 + 0x3a1c, 0)
	check(BoutHud.chip_kind(m, P1, 3) == 0, "no bit (8): kind 0")
	m.w32(P1 + 0x3a1c, 0b100)
	m.w16(P1 + 0x25cc, 0x1a)
	check(BoutHud.chip_kind(m, P1, 2) == 3, "a guard break: kind 3")
	m.w32(P1 + 0x3a1c, 0b100000)
	check(BoutHud.chip_kind(m, P1, 2) == 0, "a guard break with bit 5: kind 0")


## Regression: the life update stored the chip kind as a byte at DAT_00523d38 + side (and into unallocated memory); the game's
## sw (B03 0x1e54b4) writes a word at + 4 side.
func _bar_kind_word() -> void:
	var vm := _vm()
	var m := vm.m
	m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	var hr := HitReact.new(vm)
	for k in 2:
		var f: int = [P1, P2][k]
		m.wf(f + 0x3a04, 1.0)
		m.wf(f + 0x3a0c, 100.0)
		m.wf(f + RoundFlow.BAR, 200.0)
		m.w32(f + 0x3a1c, [0b100, 0b1][k])
		hr.life_update(f)
	var at := MotionVM.g(HitReact.G_BAR_KIND)
	check(m.s32(at) == 2 and m.s32(at + 4) == 3, "the kind words: P1 2 (bit 2), P2 3 (bit 0): %d %d" % [m.s32(at), m.s32(at + 4)])
	check(m.f32(P1 + RoundFlow.BAR) == 100.0, "the bar drops to the life")


func _drop(vm: MotionVM, hud: BoutHud, f: int, bar: float, bits: int, word: int) -> void:
	vm.m.wf(f + RoundFlow.BAR, bar)
	vm.m.w32(f + 0x3a1c, bits)
	vm.m.w32(MotionVM.g(HitReact.G_BAR_KIND) + 4 * vm.m.s8(f + MotionVM.F_SLOT), word)
	hud.step(vm, PackedInt32Array([P1, P2]))


func _chips() -> void:
	var vm := _vm()
	var hud := BoutHud.new()
	var fs := PackedInt32Array([P1, P2])
	hud.step(vm, fs)
	check(not hud.shown, "no HUD flag: hidden")
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	vm.m.wf(P2 + RoundFlow.BAR, 120.0)
	hud.step(vm, fs)
	check(hud.shown and hud.rate[1] == 0.5 and hud.chips.is_empty(), "the round set-up takes the bar without a chip")
	_drop(vm, hud, P2, 72.0, 0b10, 3)
	check(hud.chips.size() == 1 and hud.bursts.size() == 1, "a kind-3 drop of bit 1: a falling chip and its burst")
	var c: Dictionary = hud.chips[0] if hud.chips.size() else {}
	check(not c.is_empty() and absf(c.length - 0.2 * 214.0) < 1e-4 and c.kind == BoutHud.CHIP_FALL,
			"the chip: 0.2 x 214 long, a plain fall: %s" % c)
	check(not c.is_empty() and c.start == Vector2(320 + 55.5 + 0.3 * 214.0, 40), "it starts at the bar's new end, 4 px below the anchor")
	_drop(vm, hud, P1, 200.0, 0b1, 3)
	check(hud.chips.size() == 2 and hud.chips[1].kind == BoutHud.CHIP_JOLT and hud.bursts.size() == 1,
			"bit 0: a shaking chip, no burst")
	for i in 6:
		hud.step(vm, fs)
	check(hud.bursts.is_empty(), "the burst lasts 5 frames")
	for i in 40:
		hud.step(vm, fs)
	check(hud.chips.size() == 2, "the chips last 50 frames")
	for i in 6:
		hud.step(vm, fs)
	check(hud.chips.is_empty(), "then fade out (alpha 1 - 0.0256 t^4)")
	check(BoutHud.chip_alpha(0.0) == 1.0 and absf(BoutHud.chip_alpha(2.5)) < 1e-6, "the chip's alpha")
	# kind 2 stores the loss (shown by the recoverable chip while the hits go on), the next kind-3 drop adds it
	vm.m.w32(P2 + 0x3a58, 1)
	_drop(vm, hud, P2, 48.0, 0b100, 2)
	check(hud.chips.is_empty() and absf(hud.stored[1] - 0.1 * 214.0) < 1e-4, "a kind-2 drop stores its length")
	check(hud.keeps.size() == 1 and hud.keeps[0].length == hud.stored[1] and hud.smokes.size() == 1,
			"and shows it as a recoverable chip with its smoke")
	_drop(vm, hud, P2, 24.0, 0b10, 3)
	check(hud.chips.size() == 1 and absf(hud.chips[0].length - 0.2 * 214.0) < 1e-4 and hud.stored[1] == 0.0,
			"the kind-3 chip carries the stored length")
	check(hud.keeps.is_empty(), "and ends the recoverable chip")
	_drop(vm, hud, P2, 12.0, 0b10, 3)
	vm.m.w8(P2 + 0x2390, 1)
	_drop(vm, hud, P2, 0.0, 0b10, 3)
	var fly: Dictionary = hud.chips[-1]
	check(fly.kind == BoutHud.CHIP_FLY and fly.vy < 0.0, "state +0x2390: the flying chip starts upward")
	hud.free()


func _marks() -> void:
	var vm := _vm()
	var hud := BoutHud.new()
	var fs := PackedInt32Array([P1, P2])
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	hud.step(vm, fs)
	check(hud.marks == [2, 2] and hud.won == [0, 0], "two marks a side, none won")
	vm.m.w16(P1 + RoundFlow.WINS, 1)
	hud.step(vm, fs)
	check(hud.won[0] == 1 and hud.mark_t[0] == 1.0, "a won round: its mark fades in from frame 1")
	check(hud.glows.size() == 1 and hud.glows[0].centre == Vector2(320 - 49, 57), "and its glow at (271, 57)")
	hud.step(vm, fs)
	check(hud.mark_t[0] == 2.0, "the fade advances a frame")
	for i in 300:
		hud.step(vm, fs)
	check(hud.glows.is_empty(), "the glow ends after 300 frames")
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 0)
	hud.step(vm, fs)
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	hud.step(vm, fs)
	check(hud.won[0] == 1 and hud.mark_t[0] == 0.0 and hud.glows.is_empty(), "the next round's set-up: the mark won, no fade")
	# Past the marks (training goes on after the rounds to win): sc3_add_round_win still calls FUN_002dfc40 once a win, the
	# marks stay full and each win starts one glow on the last mark.  Regression: the port compared the word with the capped
	# count, so every frame started another glow and some 300 of them summed to a white ball over the last mark.
	vm.m.w16(P1 + RoundFlow.WINS, 2)
	hud.step(vm, fs)
	vm.m.w16(P1 + RoundFlow.WINS, 3)
	hud.step(vm, fs)
	check(hud.won[0] == 2 and hud.glows.size() == 2 and hud.glows[1].centre == Vector2(320 - 69, 57),
			"a win past the marks: the marks full, one more glow on the last mark")
	for i in 10:
		hud.step(vm, fs)
	check(hud.glows.size() == 2 and hud.mark_t[0] == 11.0, "and no glow a frame after it, the fade going on")
	vm.m.w16(P1 + RoundFlow.WINS, 0)
	hud.step(vm, fs)
	check(hud.won[0] == 0 and hud.mark_t[0] == 0.0, "the word cleared (FUN_002dd940): no mark won")
	vm.m.w16(P1 + RoundFlow.WINS, 1)
	hud.step(vm, fs)
	check(hud.won[0] == 1 and hud.glows.size() == 3, "and the next win counts again")
	hud.free()


## RoundFlow.ring_out_bars (FUN_001e5cd8, phase 3's frame 0 of round_end): a rung-out fighter's bar goes to 0 and, with the HUD
## shown, the ring out's bit breaks the rest off as a jolting chip without a burst; the winner, a K.O.'s loser and Night
## Terror's ring out (result 8) keep their bars.  Regression: the port left the rung-out fighter's bar where it stood.
func _ring_out() -> void:
	var vm := _vm()
	var round := RoundFlow.new(vm)
	var hud := BoutHud.new()
	var fs := PackedInt32Array([P1, P2])
	var end_frame0 := func(results: Array, bars: Array, hud_on: bool) -> void:
		for k in 2:
			vm.m.w32(fs[k] + RoundFlow.RESULT, results[k])
			vm.m.wf(fs[k] + RoundFlow.BAR, bars[k])
			vm.m.w32(fs[k] + HitReact.HUD_BITS, 0)
		vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1 if hud_on else 0)
		round.set_phase(3)
		vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
		round.round_end()
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	vm.m.wf(P2 + RoundFlow.BAR, 42.8)
	hud.step(vm, fs)                                   # the round set-up: the bars taken as they stand
	end_frame0.call([0, RoundFlow.RESULT_RING_OUT], [240.0, 42.8], true)
	check(vm.m.f32(P2 + RoundFlow.BAR) == 0.0 and vm.m.u32(P2 + HitReact.HUD_BITS) == RoundFlow.HUD_BIT_RING_OUT,
			"the ring out empties the loser's bar and sets its bit under the HUD")
	check(vm.m.f32(P1 + RoundFlow.BAR) == 240.0 and vm.m.u32(P1 + HitReact.HUD_BITS) == 0, "the winner's bar stays")
	hud.step(vm, fs)
	var c: Dictionary = hud.chips[0] if hud.chips.size() == 1 else {}
	check(not c.is_empty() and c.kind == BoutHud.CHIP_JOLT and c.side == 1 and absf(c.length - 42.8 / 240.0 * 214.0) < 1e-3
			and hud.bursts.is_empty() and hud.rate[1] == 0.0, "the HUD breaks the rest of the bar off as a jolting chip: %s" % c)
	end_frame0.call([RoundFlow.RESULT_RING_OUT, 0], [100.0, 240.0], false)
	check(vm.m.f32(P1 + RoundFlow.BAR) == 0.0 and vm.m.u32(P1 + HitReact.HUD_BITS) == 0,
			"without the HUD (the attract): the bar emptied, no bit (motion_pads3.json set 0: 42.8 -> 0)")
	end_frame0.call([0, RoundFlow.RING_RESULT], [240.0, 60.0], true)
	check(vm.m.f32(P2 + RoundFlow.BAR) == 60.0 and vm.m.u32(P2 + HitReact.HUD_BITS) == 0,
			"Night Terror's ring out (result 8): his bar stays, he flies back")
	end_frame0.call([0, 1], [240.0, 30.0], true)
	check(vm.m.f32(P2 + RoundFlow.BAR) == 30.0 and vm.m.u32(P2 + HitReact.HUD_BITS) == 0, "a K.O.'s loser: the bar stays")
	hud.free()


## HitReact.clear_hud_bits (FUN_001eadc8, the battle scene's head): Bout.step drops both fighters' HUD bits, so a hit's bit
## lives one frame (ai_standard1.json).  Regression: the port never dropped them, and the lowest bit a fighter had ever had
## picked the kind of every later drop of its bar.
func _bits_drop() -> void:
	var b := Bout.new()
	b.add({}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 2), 0.5)
	for f in [P1, P2]:
		b.m.w32(f + HitReact.HUD_BITS, 0b1000010)
	b.step(PackedInt32Array([0, 0]), [])
	check(b.m.u32(P1 + HitReact.HUD_BITS) == 0 and b.m.u32(P2 + HitReact.HUD_BITS) == 0, "a tick drops both fighters' HUD bits")
	b.dispose()


func _hud_flag() -> void:
	var vm := _vm()
	var round := RoundFlow.new(vm)
	check(vm.gs16(RoundFlow.G_HUD) == 1 and round.phase() == 2, "round 1 starts in phase 2 with the skipped intro's HUD flag")
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 0)
	round.set_phase(1)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	round.intro()
	check(vm.gs16(RoundFlow.G_HUD) == 1, "the intro's frame 0 shows the HUD")
	round.set_phase(5)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	vm.m.w8(MotionVM.g(RoundFlow.G_WINNER), 0xff)
	round.next_round()
	check(vm.gs16(RoundFlow.G_HUD) == 0, "phase 5's frame 0 hides it")
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 1)
	round.set_phase(1)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	round.intro()
	check(vm.gs16(RoundFlow.G_HUD) == 0, "no HUD in the attract bouts (DAT_00419d1c)")
	var b := Bout.new()
	check(b.vm.gs16(RoundFlow.G_HUD) == 1, "a fresh bout shows the HUD")
	b.set_mode(9, 1)
	check(b.vm.gs16(RoundFlow.G_HUD) == 0, "an attract bout's kind hides it")
	b.set_mode(1, 0)
	check(b.vm.gs16(RoundFlow.G_HUD) == 1, "a player's mode shows it")
	b.dispose()


func _shown(vm: MotionVM, hud: BoutHud) -> void:
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	hud.step(vm, PackedInt32Array([P1, P2]))


## FUN_002dc108 / FUN_002dc718: the newest recoverable chip lives, shakes under a hit class above 1, shrinks over 20 frames once
## the hit count is 0, its smoke lasts 7 frames.
func _keeps() -> void:
	var vm := _vm()
	var m := vm.m
	var hud := BoutHud.new()
	_shown(vm, hud)
	m.w32(P2 + 0x3a58, 2)
	m.w32(P2 + 0x3a68, 2)
	_drop(vm, hud, P2, 216.0, 0b100, 2)
	check(hud.keeps.size() == 1 and absf(hud.keeps[0].length - 0.1 * 214.0) < 1e-4, "a kind-2 drop: one recoverable chip")
	var k: Dictionary = hud.keeps[0] if hud.keeps.size() else {}
	check(not k.is_empty() and k.at == Vector2(320 + 55.5 + 0.9 * 214.0, 40) and k.alpha == 1.0,
			"it starts at the bar's new end, opaque: %s" % [k.get("at")])
	var t := BoutHud.KEEP_SHAKE_T
	check(not k.is_empty() and is_equal_approx(k.ys[1], k.ys[0] - 8.0 / (t * t * 24.0 + 1.0)) and is_equal_approx(k.ys[3], k.ys[2] + k.ys[1] - k.ys[0]),
			"its first frame (count 0): the far end up by 8 / (24 t^2 + 1): %s" % [k.get("ys")])
	_drop(vm, hud, P2, 192.0, 0b100, 2)
	check(hud.keeps.size() == 1 and absf(hud.keeps[0].length - 0.2 * 214.0) < 1e-4 and hud.smokes.size() == 2,
			"a second loss: the stored total, the older chip gone, a second smoke")
	for i in 5:
		hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.smokes.size() == 1 and hud.smokes[0].frame == 6, "the smoke: 7 frames, its sheet's cell a frame on")
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.smokes.is_empty(), "then gone")
	m.w32(P2 + 0x3a58, 0)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.keeps.size() == 1 and hud.keeps[0].alpha == BoutHud.KEEP_FADE and hud.stored[1] == 0.0,
			"the hits over: it shrinks at alpha 0.6, the stored loss 0")
	var frames := 1
	while not hud.keeps.is_empty() and frames < 40:
		hud.step(vm, PackedInt32Array([P1, P2]))
		frames += 1
	check(frames == 21, "it shrinks back: 20 frames shown (1 - 0.0256 t^3 from t 0.5 by 0.15), gone on the 21st: %d" % frames)
	hud.free()


## FUN_002dcb30 in Legend under 10 s: the side behind (life x rate) blinks hue 0.375, the computer's on a tie.
func _legend_flash() -> void:
	var vm := _vm()
	var m := vm.m
	m.w16(MotionVM.g(HitReact.G_MODE_ID), Legend.MODE)
	m.w32(MotionVM.g(MotionVM.G_HUMAN), P1)
	m.w32(MotionVM.g(MotionVM.G_COMPUTER), P2)
	m.w32(MotionVM.g(RoundFlow.G_SECONDS), 5)
	var hud := BoutHud.new()
	vm.m.w16(MotionVM.g(RoundFlow.G_HUD), 1)
	m.wf(P1 + 0x3a0c, 50.0)
	m.wf(P2 + 0x3a0c, 200.0)
	hud.step(vm, PackedInt32Array([P1, P2]))
	var lit := BoutHud.hsv(BoutHud.LEGEND_HUE, 1.0)
	check(near(hud.colour[0], lit) and not near(hud.colour[1], lit), "the human behind: its bar blinks")
	m.wf(P1 + 0x3a0c, 200.0)
	m.wf(P2 + 0x3a0c, 50.0)
	hud.blink = 0.0
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(near(hud.colour[1], lit) and not near(hud.colour[0], lit), "the computer behind: its bar")
	m.wf(P1 + 0x3a0c, 100.0)
	m.wf(P2 + 0x3a0c, 100.0)
	hud.blink = 0.0
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(near(hud.colour[1], lit), "a tie: the computer's")
	hud.free()


## RoundFlow.trophy_feed (FUN_001e5aa8) at the round set-up and the versus end, FUN_002da6a0's pieces, FUN_002de2f8's showing.
## The bars behind a name (FUN_002ddd20: 0xcccc3030 and 0x80cc3030 through FUN_001234e0, whose alpha is (a + 1) >> 1 of 0x80).
func _name_bars() -> void:
	var bars := BoutHud.name_bars(76.0, 80.0, 20.0)
	check((bars[0][0] as Rect2).is_equal_approx(Rect2(76, 55, 80, 4)) and (bars[1][0] as Rect2).is_equal_approx(Rect2(76, 52, 80, 2)),
			"the names' bars: %s, %s" % [bars[0][0], bars[1][0]])
	check(is_equal_approx(bars[0][1].a, 0x66 / 128.0) and is_equal_approx(bars[1][1].a, 0.5), "the bars are see-through")
	for b in bars:
		check(near(b[1], Color(0x30 / 255.0, 0x30 / 255.0, 0xcc / 255.0, b[1].a)), "the bars' blue: %s" % b[1])


func _trophies() -> void:
	var counts := [[0, 5], [2, 5], [3, 6], [4, 6], [5, 7], [9, 7], [10, 8], [24, 8], [25, 9], [49, 9], [50, 10], [99, 10], [100, 11], [999, 11]]
	check(counts.all(func(c): return BoutHud.trophy_texture(c[0]) == c[1]), "the chess pieces by the count")
	var bout := BoutHarness.new_bout()
	for k in 2:                                   # what Bout.add sets: the side bytes, the opponents
		bout.vm.m.w8(bout.round.fighters[k] + MotionVM.F_SLOT, k)
		bout.vm.m.w32(bout.round.fighters[k] + MotionVM.F_OPP, bout.round.fighters[1 - k])
	var champion := VersusRecord.new()
	champion.add_win(3)
	champion.add_win(4)
	bout.set_mode(RoundFlow.VERSUS_MODE)
	bout.set_humans([true, true])
	bout.set_incumbent(1)
	bout.set_versus([VersusRecord.new(), champion])
	bout.round.match_reset()
	check(bout.round.trophy == PackedInt32Array([0, 2]), "the round set-up: the incumbent's streak on its side: %s" % bout.round.trophy)
	check(bout.vm.m.s16(bout.round.fighters[1] + VersusRecord.AT) == 2, "the record's wins in memory (+0x51e8)")
	bout.round._versus_end(0)
	check(bout.round.trophy == PackedInt32Array([1, 0]), "the versus end: the winner's new streak alone: %s" % bout.round.trophy)
	check(VersusRecord.streak_at(bout.vm.m, bout.round.fighters[1]) == 0 and bout.vm.m.s16(bout.round.fighters[1] + VersusRecord.AT) == 0,
			"the loser's record cleared")
	bout.set_mode(9)
	bout.round.trophy = PackedInt32Array([0, 0])
	bout.round.match_reset()
	check(bout.round.trophy == PackedInt32Array([0, 0]), "the attract's mode 9 feeds nothing")
	var hud := BoutHud.new()
	hud.mode = 0xd
	hud.shown = true
	check(hud.trophy_shown(), "shown with the HUD")
	hud.mode = 0xf
	check(not hud.trophy_shown(), "never in mode 0xf")
	hud.mode = 3
	hud.shown = false
	hud.match_code = 0xe
	check(hud.trophy_shown(), "modes 3 / 0x19: on the match code 0xe without the HUD")
	check(BoutHud._trophy_text_x(0) == 57.0 and BoutHud._trophy_text_x(1) == 583.0, "the number 17 px out from the piece's point")
	hud.free()


## VersusRecord in memory: FUN_001e59c0 shifts the ids (Inferno's copy first), FUN_001e5920 keeps the wins for an interrupted
## champion.
func _versus_memory() -> void:
	var vm := _vm()
	var m := vm.m
	var r := VersusRecord.new()
	r.add_win(7)
	r.write(m, P1)
	m.w8(P2 + MotionVM.F_ID, VersusRecord.INFERNO)
	m.w8(P2 + VersusRecord.F_COPIED, 12)
	VersusRecord.add_win_at(m, P1)
	check(m.s16(P1 + VersusRecord.AT) == 2 and VersusRecord.streak_at(m, P1) == 2, "a win: wins and streak + 1")
	check(m.u8(P1 + VersusRecord.AT + VersusRecord.IDS) == 12 and m.u8(P1 + VersusRecord.AT + VersusRecord.IDS + 1) == 7,
			"Inferno's copied fighter first, the older id after it")
	VersusRecord.clear_at(m, P1, true)
	check(m.s16(P1 + VersusRecord.AT) == 2 and VersusRecord.streak_at(m, P1) == 0 and m.u8(P1 + VersusRecord.AT + VersusRecord.IDS) == 0,
			"an interrupted champion keeps its wins")
	VersusRecord.clear_at(m, P1)
	check(m.s16(P1 + VersusRecord.AT) == 0, "the loser's: all cleared")


## The dots' textures themselves: a won battle's is red, a lost one's blue.
func _dot_colours() -> void:
	if not ResourceLoader.exists(BoutHud.PATH):
		print("the dots' colours skipped (no hud.glb: make import)")
		return
	var hud := BoutHud.new()
	hud.load_textures()
	for e in [[BoutHud.TEX_DOT_WON, true], [BoutHud.TEX_DOT_LOST, false]]:
		var img: Image = (hud.tex[e[0]] as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		var c := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
		check((c.r > c.b) == e[1] and absf(c.r - c.b) > 0.1, "texture %d (%s)" % [e[0], c])
	hud.free()


## FUN_002dec28 / FUN_002de890: the dots' places, the band's colours, the current dot's glow at phase 3's frame 2, the record's
## name on the computer's side.
func _panel() -> void:
	check(BoutHud.panel_point(0) == Vector2(40, 81) and BoutHud.panel_point(1) == Vector2(600, 81), "the panels' points")
	check(BoutHud.dot_centre(0, 0) == Vector2(59, 68) and BoutHud.dot_centre(0, 3) == Vector2(23, 68)
			and BoutHud.dot_centre(0, 4) == Vector2(65, 80) and BoutHud.dot_centre(1, 7) == Vector2(611, 80),
			"the dots: two rows of four, the second 54 px back and 12 lower")
	check(near(BoutHud.abgr(0x90000000), Color(0, 0, 0, 0x48 / 128.0)) and near(BoutHud.abgr(0xcc0000a5), Color(0xa5 / 255.0, 0, 0, 0x66 / 128.0))
			and BoutHud.abgr(0xcc0000a5).a == 0x66 / 128.0, "the band's words: RGB / 255, alpha (A + 1) >> 1 over 0x80")
	var vm := _vm()
	var m := vm.m
	m.w16(MotionVM.g(HitReact.G_MODE_ID), Legend.MODE)
	m.w8(MotionVM.g(Bout.G_COMPUTER_SIDE), 1)
	m.w8(MotionVM.g(Bout.G_HUMAN_SIDE), 0)
	m.w16(MotionVM.g(RoundFlow.G_BATTLE), 3)
	var hud := BoutHud.new()
	hud.legend = {"rank": 2, "levels": [12, 40], "pk": 5, "name": "CHAMPION", "results": [true, false]}
	_shown(vm, hud)
	check(hud.names[1] == "CHAMPION" and hud.names[0] != "CHAMPION", "the record's name on the computer's side")
	m.w32(MotionVM.g(RoundFlow.G_PHASE), 3)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 2)
	m.w8(MotionVM.g(RoundFlow.G_WINNER), 0)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.dot_glows.size() == 1 and hud.dot_glows[0].centre == BoutHud.dot_centre(0, 2)
			and hud.dot_glows[0].cols[1] == Color(1.0, 0.25, 0.25), "phase 3, frame 2: a glow on battle 3's dot, red for a win")
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 3)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.dot_glows.size() == 1 and hud.dot_glows[0].t == 2.0, "one glow; it runs")
	# regression (2026-12-25): the won battles showed the blue dot and glow, the lost ones the red (the game's picture of a run)
	check(BoutHud.TEX_DOT_WON == 0x11 - 1 and BoutHud.TEX_DOT_LOST == 0x12 - 1, "FUN_002dec28: frame 0x11 for a slot of 0, 0x12 else")
	_dot_colours()
	# FUN_002fc410 at phase 3's frame 0 adds a round lost (+0x80 of the battle's record) to the loser alone: the dot is red
	# (slot 0) unless the human lost; a draw (-1) leaves both words 0.
	m.w8(MotionVM.g(RoundFlow.G_WINNER), 1)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(not hud.won_now, "the computer won: the human's rounds-lost word is 1, the dot is blue")
	m.w8(MotionVM.g(RoundFlow.G_WINNER), 0xff)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.won_now, "a draw: neither word counts, the dot stays red")
	m.w8(MotionVM.g(RoundFlow.G_WINNER), 0)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.won_now, "the human won: the dot is red")
	m.w32(MotionVM.g(RoundFlow.G_PHASE), 5)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.dot_glows.is_empty(), "it ends with phase 3")
	m.w32(MotionVM.g(RoundFlow.G_PHASE), 1)
	hud.step(vm, PackedInt32Array([P1, P2]))
	check(hud.karman_t == 0, "phase 1 resets the panel's count")
	hud.free()

