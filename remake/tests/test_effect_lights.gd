extends SceneTree
## Tests of remake/engine/effect_lights.gd (the effect lights FUN_00204860 / FUN_00204c48 / FUN_00204fb0 / FUN_00204700 and the
## light dimming FUN_00204450 / 4a8 / 500 / 568 / FUN_0020fff8, docs/formats/motion-commands.md 5 "Effect lights" / "Light
## dimming"), StageLights' task slots and channel factors, FighterFx.set_point (FUN_002154a0), 1019's group kill and 1031's.
##
##   godot --headless --path remake --script res://tests/test_effect_lights.gd
##
## From the code ([C code]; the update and the dimming against the game: test_effect_capture.gd, whose rounding facts the
## bit checks here keep): the dimming's ramps, holds and factors (held, not ready),
## each kind's light object, masks and groups, the update's intensity, shadow weight, flicker, decay and end, the slots'
## reuse, the one-a-side lights and their fade, the commands' arguments and defaults, the colour codes, the kills by group,
## an evaluation lit by an effect light, the set points and the round's script reset.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const EPS := 1e-5

var failures := 0


func _initialize() -> void:
	_dim_ramps()
	_factors()
	_create()
	_update()
	_decay_and_fade()
	_decay_rounding()
	_side_lights()
	_commands()
	_codes()
	_kills()
	_clear_command()
	_evaluation()
	_set_points()
	_group_kill()
	_script_reset()
	_life_zero()
	_table_switch()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


## A bout's memory (P1 side 0, P2 side 1, the scene a bout's) and an empty light list.
func _setup() -> EffectLights:
	var b := BoutHarness.new_bout()
	var m := b.m
	m.w8(P1 + MotionVM.F_SLOT, 0)
	m.w8(P2 + MotionVM.F_SLOT, 1)
	m.w32(P1 + MotionVM.F_OPP, P2)
	m.w32(P2 + MotionVM.F_OPP, P1)
	for f in [P1, P2]:
		m.w8(f + ThrowCamera.F_HITSTOP, 0)
	if m.has(MotionVM.g(BoutCamera.PAUSE), 4):
		m.w32(MotionVM.g(BoutCamera.PAUSE), 0)
	if not m.has(MotionVM.g(MotionVM.G_SCENE), 4):
		m.alloc(MotionVM.g(MotionVM.G_SCENE), 4)
	m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	var sl := StageLights.new()
	sl.reset()                                        # as load_table starts
	return EffectLights.new(sl, m)


## FUN_00204450 / FUN_002044a8 / FUN_00204500 and FUN_00204568's states.
func _dim_ramps() -> void:
	var d := EffectLights.new_dim()
	check(d[EffectLights.D_VALUE] == 1.0 and d[EffectLights.D_HIGH] == 1.0 and is_equal_approx(d[EffectLights.D_LOW], 0.7)
			and d[EffectLights.D_STATE] == EffectLights.REST, "FUN_002043f0: at rest at 1, low 0.7")
	check(EffectLights.dim_step(d) == 1.0, "a rest entry keeps its value")
	# 1009's defaults: 12 down, 20 held, 100 back.
	EffectLights.flash(d, 12.0, 20.0, 100.0, 0.7, 1.0)
	var n := 0
	var last := 1.0
	while d[EffectLights.D_STATE] == EffectLights.DOWN and n < 40:
		var v := EffectLights.dim_step(d)
		check(v <= last, "down: the value falls (%f after %f)" % [v, last])
		last = v
		n += 1
	check(n == 12 or n == 13, "the ramp down takes 12 frames (%d)" % n)
	check(d[EffectLights.D_VALUE] == d[EffectLights.D_LOW] and last == d[EffectLights.D_LOW], "the ramp ends on low exactly")
	check(d[EffectLights.D_STATE] == EffectLights.HOLD and d[EffectLights.D_LEFT] == 20.0, "then held 20 frames")
	n = 0
	while d[EffectLights.D_STATE] == EffectLights.HOLD and n < 40:
		check(EffectLights.dim_step(d) == d[EffectLights.D_LOW], "held: the value stays low")
		n += 1
	check(n == 20, "the hold lasts 20 frames (%d)" % n)
	check(is_equal_approx(d[EffectLights.D_STEP], 0.3 / 100.0), "the way back: (high - low) / 100 a frame")
	n = 0
	while d[EffectLights.D_STATE] == EffectLights.BACK and n < 200:
		EffectLights.dim_step(d)
		n += 1
	check(n >= 99 and n <= 101 and d[EffectLights.D_VALUE] == 1.0 and d[EffectLights.D_STATE] == EffectLights.REST,
			"back to 1 over 100 frames (%d), at rest" % n)
	# 1007: down to the level and stay; 1008: back up.
	check(not EffectLights.dim_to(d, 5.0, 0.5), "FUN_00204450 reports a fall")
	for k in 5:
		EffectLights.dim_step(d)
	check(d[EffectLights.D_VALUE] == 0.5 and d[EffectLights.D_STATE] == EffectLights.REST, "1007: at the level and resting")
	check(not EffectLights.restore(d, 10.0, 1.0), "FUN_002044a8 reports a rise")
	n = 0
	while d[EffectLights.D_STATE] == EffectLights.BACK and n < 20:
		EffectLights.dim_step(d)
		n += 1
	# 0.05 a frame toward zero leaves 0.99999994 after ten: the eleventh reaches 1 (the game's rounding, effect_attract2.json)
	check(n >= 10 and n <= 11 and d[EffectLights.D_VALUE] == 1.0 and d[EffectLights.D_STATE] == EffectLights.REST,
			"1008: back at 1 (%d frames)" % n)
	EffectLights.dim_to(d, 0.0, 0.8)
	check(d[EffectLights.D_DOWN] == 1.0 and is_equal_approx(d[EffectLights.D_STEP], -0.2), "a time of 0 counts as 1")


## FUN_0020fff8: channel 0 = the least entry of the ready fighters, channels 1 / 2 its quarter-turn sine; held: nothing.
func _factors() -> void:
	var e := _setup()
	EffectLights.dim_to(e.dims[0], 1.0, 0.7)
	EffectLights.dim_to(e.dims[1], 1.0, 0.9)
	e.factors()
	var ev := e.lights.ev
	check(is_equal_approx(ev.decode_float(0x8c), 0.7), "channel 0's factor = P1's 0.7 (%f)" % ev.decode_float(0x8c))
	var s := sin(0.7 * 0.25 * TAU)
	check(is_equal_approx(ev.decode_float(0x8c + 4), s) and is_equal_approx(ev.decode_float(0x8c + 8), s),
			"channels 1 / 2 = sin(0.7 / 4 turn) = %f" % s)
	check(is_equal_approx(ev.decode_float(0x8c + 12), 1.0), "channel 3 untouched")
	EffectLights.restore(e.dims[0], 1.0, 1.0)
	e.ready = func(f: int) -> bool: return f != P1
	e.factors()
	check(is_equal_approx(ev.decode_float(0x8c), 0.9) and is_equal_approx(e.dims[0][EffectLights.D_VALUE], 0.7),
			"a fighter not ready is not stepped nor counted")
	e.ready = Callable()
	e.m.w8(P2 + ThrowCamera.F_HITSTOP, 1)
	e.factors()
	check(is_equal_approx(e.dims[0][EffectLights.D_VALUE], 0.7) and is_equal_approx(ev.decode_float(0x8c), 0.9),
			"a hit-stop holds the dimming and its factors")
	e.m.w8(P2 + ThrowCamera.F_HITSTOP, 0)
	e.factors()
	check(e.dims[0][EffectLights.D_VALUE] == 1.0 and is_equal_approx(ev.decode_float(0x8c), 0.9), "released: it steps again")


func _on(e: EffectLights, t: EffectLights.Light, c: int) -> bool:
	for n: Dictionary in e.lights.chans[c]:
		if int(n.light) == t.li:
			return true
	return false


## FUN_00204860's light objects, masks and groups per kind.
func _create() -> void:
	var e := _setup()
	var hsv := Vector4(0.65, 1.0, 1.0, 1.0)
	var t := e.create(Vector3(1, 2, 3), hsv, 16, 0)
	var l: PackedByteArray = e.lights.lights[t.li]
	check(StageLights.kind_of(l) == 8 and StageLights.prio_of(l) == 3 and l[0x36] == 0xfd and l.decode_s32(0x58) == 2,
			"kind 0: a point light of priority 3, group 2")
	check(is_equal_approx(StageLights.gf(l, 0x4c), 6.0) and l.decode_s32(0x5c) == 2 and l[0x48] == 1 and l[0x49] == 2
			and l.decode_u16(0x4a) == 1, "range 6, attenuation row 2, flags 1 / 2")
	check(is_equal_approx(StageLights.gf(l, 0x38), 1.3) and is_equal_approx(StageLights.gf(l, 0x3c), 1.3),
			"weights 1.3")
	check(StageLights.gv(l, 0x90) == Vector4(1, 2, 3, 1) and StageLights.gv(l, 0xa0) == hsv, "position (w 1) and colour")
	check(l[0xe] & 2 != 0, "on (bit 49)")
	check(_on(e, t, 1) and _on(e, t, 2) and not _on(e, t, 0) and t.mask == EffectLights.FIGHTERS, "on channels 1 / 2")
	check(t.group == EffectLights.SHARED_GROUP, "no owner: the shared group 2")
	var t3 := e.create(Vector3.ZERO, hsv, 16, 3, P1)
	var l3: PackedByteArray = e.lights.lights[t3.li]
	check(is_equal_approx(StageLights.gf(l3, 0x3c), 2.0) and l3.decode_s32(0x5c) == 0 and is_equal_approx(StageLights.gf(l3,
			0x4c), 2.0), "kind 3: weight 2, attenuation row 0, range 2")
	check(l3[0xe] & 2 == 0 and t3.group == 5, "kind 3 starts off, in P1's group 2 x 0 + 5")
	var t2 := e.create(Vector3.ZERO, hsv, 16, 2, P2)
	check(t2.mask == 0x80000004 and _on(e, t2, 2) and not _on(e, t2, 1) and t2.group == 6,
			"kind 2 of P2: its channel only, its group 6")
	var a := e.create(Vector3.ZERO, hsv, 16, 4)
	var b := e.create(Vector3.ZERO, hsv, 16, 4)
	var la: PackedByteArray = e.lights.lights[a.li]
	var lb: PackedByteArray = e.lights.lights[b.li]
	check(la.decode_s32(0x58) == 0 and lb.decode_s32(0x58) == 1 and e.count_4 == 2 and StageLights.gf(la, 0x3c) == 0.0
			and is_equal_approx(StageLights.gf(la, 0x4c), 1.0), "kind 4: groups by the count's parity, weight 0, range 1")
	var amb := e.create(null, hsv, 16, 5)
	var lm: PackedByteArray = e.lights.lights[amb.li]
	check(amb != null and StageLights.kind_of(lm) == 5 and StageLights.prio_of(lm) == 6 and lm[0x34] == 0x80
			and _on(e, amb, 0) and _on(e, amb, 1) and _on(e, amb, 2) and lm[0xe] & 2 == 0, "kind 5: an ambient on 0..2, off")
	check(e.create(null, hsv, 16, 0) == null, "no point and no 1010 point: no light")
	var fo := FighterSprites.Follow.new()
	fo.point = Vector3(4, 5, 6)
	var tf := e.create(null, hsv, 16, 0, 0, fo)
	check(tf != null and StageLights.gv(e.lights.lights[tf.li], 0x90) == Vector4(4, 5, 6, 1), "the 1010 point's position")


## FUN_00204c48: intensity, shadow weight by channel 0's factor, the follow, the flicker, the end and the slot's reuse.
func _update() -> void:
	var e := _setup()
	var t := e.create(Vector3.ZERO, Vector4(0, 0.5, 0.75, 1), 16, 1)
	var l: PackedByteArray = e.lights.lights[t.li]
	var fo := FighterSprites.Follow.new()
	t.follow = fo
	var levels := []
	var sats := []
	for k in 16:
		if k == 3:
			fo.point = Vector3(7, 8, 9)
			fo.ready = true
		check(not t.ended, "alive at update %d" % k)
		e.step()
		levels.append(StageLights.gf(l, 0x44))
		sats.append([StageLights.gf(l, 0xa4), StageLights.gf(l, 0xa8)])
		if k == 4:
			check(StageLights.gf(l, 0x3c) == 0.0, "channel 0 at 1: no shadow weight")
			check(StageLights.gv(l, 0x90) == Vector4(7, 8, 9, 1), "it follows the 1010 point once that is ready")
	check(t.ended and e.tasks.is_empty(), "16 frames: ended")
	check(is_equal_approx(float(levels[0]), 1.0) and is_equal_approx(float(levels[15]), 1.0 / 16.0),
			"intensity = frames left / 16 (%s)" % [levels])
	check(sats[0] == [0.5, 0.75] and sats[1] == [0.5, 0.75] and sats[2] == [0.0, 1.5] and sats[3] == [0.0, 1.5]
			and sats[4] == [0.5, 0.75], "kind 1 flickers on count bit 2: saturation 0, value doubled (%s)" % [sats.slice(0, 5)])
	check(not _on(e, t, 1) and not _on(e, t, 2), "the end takes it off its channels")
	var u := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 4, 0)
	check(u.li == t.li, "the next light reuses the freed slot")
	e.lights.set_factor(0.7, EffectLights.STAGE)
	e.held()
	t = u
	l = e.lights.lights[t.li]
	EffectLights.dim_to(e.dims[0], 1.0, 0.7)
	e.step()
	check(is_equal_approx(StageLights.gf(l, 0x3c), 1.3), "channel 0 dimmed below 0.8: shadow weight 1.3 x the level")


## Life < 0: the decay table; -5 keeps its level; FUN_00204820 ends a light after one more frame.
## The decay's product rounds toward zero (the EE's FPU): effect_attract1.json's light 0xc2b (life -2) went from 0x3f1c7cd6 to
## 0x3f0dd121 (nearest: 0x3f0dd122) and 0x3f008585 (0x3f008586); the framed light's left / total rounds to nearest (its
## intensity read 0.6666667 = 0x3f2aaaab at 20 / 30, toward zero 0x3f2aaaaa).
func _decay_rounding() -> void:
	var e := _setup()
	var t := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), -2, 0)
	t.level = _bits(0x3f1c7cd6)
	e.step()
	check(f32_bits(t.level) == 0x3f0dd121, "decay toward zero: 0x%x, the game 0x3f0dd121" % f32_bits(t.level))
	e.step()
	check(f32_bits(t.level) == 0x3f008585, "decay toward zero: 0x%x, the game 0x3f008585" % f32_bits(t.level))
	var f := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 30, 0)
	f.left = 20.0
	e.step()
	var i := StageLights.gf(e.lights.lights[f.li], 0x44)
	check(f32_bits(i) == f32_bits(StageAnim.f32(20.0 / 30.0)), "20 / 30 to nearest: %.9f" % i)


static func _bits(u: int) -> float:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, u)
	return b.decode_float(0)


static func f32_bits(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


func _decay_and_fade() -> void:
	var e := _setup()
	var t := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), -2, 0)
	var l: PackedByteArray = e.lights.lights[t.li]
	var n := 0
	var expect := 1.0
	while not t.ended and n < 200:
		e.step()
		if not t.ended or n == 0:
			check(is_equal_approx(StageLights.gf(l, 0x44), expect), "decay frame %d: %f" % [n, expect])
		expect *= 0.90625
		n += 1
	var want := int(ceil(log(0.0009999999) / log(0.90625)))
	check(n == want, "life -2 ends after %d frames (%d)" % [want, n])
	var k := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), -5, 2)
	for i in 300:
		e.step()
	check(not k.ended and is_equal_approx(StageLights.gf(e.lights.lights[k.li], 0x44), 1.0), "life -5 keeps level 1")
	EffectLights.fade(k)
	e.step()
	check(k.ended, "a faded light ends after one more frame")
	var f := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 10, 0)
	e.step()
	e.step()
	EffectLights.fade(f)
	check(f.life == -1 and is_equal_approx(f.level, 0.8), "a framed light fades from frames left / total (%f)" % f.level)
	e.step()
	check(f.ended and is_equal_approx(StageLights.gf(e.lights.lights[f.li], 0x44), 0.0) or f.ended, "then ends")
	var msg := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 10, 0)
	msg.message = 1
	e.step()
	check(msg.ended, "message 1 ends it")


## FUN_00204700: one light a side (a new one fades the old), set 0x5a without a 1010 point makes none, the end frees the slot.
func _side_lights() -> void:
	var e := _setup()
	var a := e.side_light(P1, Vector3.ZERO, null, 96, 16, 0)
	check(e.sides[0] == a and a.one and is_equal_approx(StageLights.gf(e.lights.lights[a.li], 0xa0), 3.0),
			"1014: the side's light, hue 96 / 32")
	var b := e.side_light(P1, Vector3.ZERO, null, 0, 16, 1)
	check(e.sides[0] == b and a.rate == 0.0 and a.life == -1, "a second light fades the first")
	e.step()
	check(a.ended and not b.ended and e.sides[0] == b, "the faded one ends, the slot keeps the new")
	check(e.side_light(P2, null, null, 0, 16, 0) == null, "set 0x5a without a 1010 point: none")
	var c := e.side_light(P2, Vector3.ZERO, null, 0, 2, 0)
	e.step()
	e.step()
	check(c.ended and e.sides[1] == null, "its end clears the side's slot")
	e.forget_sides()
	check(e.sides[0] == null and not b.ended, "FUN_002046c8 forgets the slots, the lights run on")


## The commands' arguments and defaults.
func _commands() -> void:
	var e := _setup()
	check(e.command(P1, PackedInt32Array([1007])), "1007 handled")
	check(e.dims[0][EffectLights.D_DOWN] == 12.0 and is_equal_approx(e.dims[0][EffectLights.D_LOW], 0.7)
			and e.dims[0][EffectLights.D_STATE] == EffectLights.DOWN, "1007's defaults: 12 frames to 0.7")
	e.command(P2, PackedInt32Array([1007, 5, 14950]))
	check(e.dims[1][EffectLights.D_DOWN] == 5.0 and is_equal_approx(e.dims[1][EffectLights.D_LOW], EeMem.half(14950)),
			"1007 (5, half 14950) on P2's side")
	e.command(P1, PackedInt32Array([1008]))
	check(e.dims[0][EffectLights.D_BACK] == 100.0 and e.dims[0][EffectLights.D_HIGH] == 1.0
			and e.dims[0][EffectLights.D_STATE] == EffectLights.BACK, "1008's defaults: back to 1 over 100")
	e.command(P1, PackedInt32Array([1009, 50, 25, 25, 14540]))
	var d := e.dims[0]
	check(d[EffectLights.D_DOWN] == 50.0 and d[EffectLights.D_HOLD] == 25.0 and d[EffectLights.D_BACK] == 25.0
			and is_equal_approx(d[EffectLights.D_LOW], EeMem.half(14540)) and d[EffectLights.D_HIGH] == 1.0
			and d[EffectLights.D_NEXT] == EffectLights.HOLD, "1009 (50, 25, 25, half 14540), high 1")
	e.command(P1, PackedInt32Array([1011, 90, 1, 128, 30]), Vector3(1, 0, 0))
	var t: EffectLights.Light = e.sides[0]
	check(t != null and t.kind == 1 and t.life == 30 and is_equal_approx(StageLights.gf(e.lights.lights[t.li], 0xa0), 4.0),
			"1011 (set, kind 1, colour 128, life 30)")
	var fo := FighterSprites.Follow.new()
	e.command(P2, PackedInt32Array([1013, 192, -3]), null, fo)
	var u: EffectLights.Light = e.sides[1]
	check(u != null and u.kind == 1 and u.follow == fo and is_equal_approx(u.rate, 0.9375)
			and StageLights.gf(e.lights.lights[u.li], 0xa4) == 0.0, "1013 (white, life -3): flicker on the 1010 point")
	check(EffectLights.command_set(PackedInt32Array([1011, 90])) == 90 and EffectLights.command_set(PackedInt32Array([1012]))
			== 0x5a and EffectLights.command_set(PackedInt32Array([1015])) == 0x59
			and EffectLights.command_set(PackedInt32Array([1007])) == -1, "the commands' sets")
	check(not e.command(P1, PackedInt32Array([1010, 2])), "other ids are not EffectLights'")
	var mine := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0, P1)
	var shared := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0)
	var big := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 3, P1)
	EffectLights.dim_to(e.dims[0], 1.0, 0.7)
	EffectLights.dim_step(e.dims[0])
	e.command(P1, PackedInt32Array([1019]))
	check(mine.ended and t.ended and not shared.ended and not big.ended, "1019 kills P1's group 4 only")
	check(e.dims[0][EffectLights.D_STATE] == EffectLights.BACK and e.dims[0][EffectLights.D_BACK] == 100.0,
			"1019 restores the side's light over 100 frames")


## FUN_00207078's codes.
func _codes() -> void:
	check(EffectLights.hsv_of(96) == Vector4(3, 1, 1, 1), "code 96: hue 3")
	check(EffectLights.hsv_of(0xc0) == Vector4(0, 0, 1, 1) and EffectLights.hsv_of(0xc1) == Vector4(0, 0, 1, 1),
			"0xc0 / 0xc1 white")
	check(EffectLights.hsv_of(0xff, 2) == Vector4(1.25, 1, 1, 1) and EffectLights.hsv_of(0xff) == Vector4(0, 0, 1, 1),
			"0xff: the fighter's hue (white without one)")
	check(EffectLights.hsv_of(0xfe) == Vector4(0, 1, 1, 1) and EffectLights.hsv_of(0xd0) == Vector4(0, 1, 1, 1),
			"0xfe and 0xc2 .. 0xfd: hue 0")


## FUN_002101a8 / FUN_00210280: the side's groups or the shared ones; scene 0x2d puts everything in the shared groups.
func _kills() -> void:
	var e := _setup()
	var p1a := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0, P1)
	var p1b := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 3, P1)
	var p2a := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0, P2)
	var sh := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0)
	e.kill_side(0)
	check(p1a.ended and p1b.ended and not p2a.ended and not sh.ended, "P1's groups 4 / 5")
	e.kill_side(-1)
	check(sh.ended and not p2a.ended, "the shared groups 2 / 3")
	e.m.w32(MotionVM.g(MotionVM.G_SCENE), EffectLights.SCENE_SHARED)
	var x := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0, P2)
	check(x.group == EffectLights.SHARED_GROUP, "scene 0x2d: the shared group")
	e.clear()
	check(e.tasks.is_empty() and p2a.ended and x.ended, "clear ends them all")


## 1031 (FUN_002101a8 on the command's fighter): both groups of its side end, the stun aura's endless light (life -5) with
## its handle's end; the other side's and the shared ones run on; scene 0x2d ends the shared groups.  Regression: the command
## used to reach FighterFx only, which forgot the aura's handle and left its light lit for good.
func _clear_command() -> void:
	var e := _setup()
	var ended := [0]
	var aura := e.create(null, Vector4(0, 1, 1, 1), -5, 2, P1, FighterSprites.Follow.new(), false,
			func(_t: EffectLights.Light) -> void: ended[0] += 1)
	var big := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 3, P1)
	var other := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0, P2)
	var sh := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0)
	check(aura != null and aura.life == -5, "the aura's endless light")
	check(e.command(P1, PackedInt32Array([1031])), "1031 handled by EffectLights")
	check(aura.ended and big.ended and ended[0] == 1, "1031 ends P1's groups 4 / 5 and runs the aura's end")
	check(not other.ended and not sh.ended, "P2's group and the shared ones run on")
	e.m.w32(MotionVM.g(MotionVM.G_SCENE), EffectLights.SCENE_SHARED)
	var x := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 16, 0, P2)
	e.command(P2, PackedInt32Array([1031]))
	check(x.ended and sh.ended and not other.ended, "scene 0x2d: the shared groups 2 / 3")


## A channel with a dim ambient and an effect light: the light's red reaches the diffuse slot of its group 2.
func _evaluation() -> void:
	var e := _setup()
	var amb := StageLights.new_light()                  # a stage's ambient (the evaluation looks for one first)
	amb[0x35] = 5
	amb[0x37] = 6
	amb[0xe] |= 3
	StageLights.sv(amb, 0xa0, Vector4(0, 0, 0.1, 1))
	e.lights.add_light(amb, 0x80000002)
	e.create(Vector3(0, 1, 0), Vector4(0, 1, 1, 1), 16, 0)
	e.lights.add_point(1, Vector3.ZERO)
	e.step()
	e.lights.step()
	var c: Vector4 = StageLights.gv(e.lights.ev, StageLights.BLOCK + StageLights.BLOCK_SIZE + 0x60 + 0x10 * 2)
	check(c.x > 0.1 and c.x > c.y and c.x > c.z, "a red effect light puts red in channel 1's slot 2 (%s)" % c)


## FUN_002154a0 on fake slot matrices.
func _set_points() -> void:
	var fx := FighterFx.new({})
	var now := func(slot: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(slot, 1, 0))
	var other := func(slot: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(-slot, 3, 0))
	var ground := func(_x: float, _z: float) -> Vector2: return Vector2(0.25, 0)
	check(fx.set_point(0x59, now, other, ground) == Vector3(0, 2, 0), "0x59: the midpoint of both slot 1s")
	check(fx.set_point(0, now, other, ground) == Vector3(14, 0.25, 0), "0: slot 14 on the floor")
	check(fx.set_point(0x5a, now, other, ground) == null, "0x5a without a 1010 point: null")
	fx.sprites.start_follow(3, null, false)
	check(fx.set_point(0x5a, now, other, ground) == fx.sprites.follow, "0x5a: the 1010 point")
	check(fx.set_point(9, now, other, ground) == Vector3(9, 1, 0), "a slot's origin")
	check(fx.set_point(91, now, other, ground) == Vector3(2, 1, 0), "a table set's first slot (91 -> 2)")


## 1019 in FighterFx: the side's sprite groups of 2 side + 4 end, those of 2 side + 5 (flags 0x100000) run on.
func _group_kill() -> void:
	var fx := FighterFx.new({})
	var a := fx.sprites.start_burst(2, 1.0, 1.0, 1, -1, Vector3.UP, Vector3.ZERO)
	var b := fx.sprites.start_burst(2, 1.0, 1.0, 1, -1, Vector3.UP, Vector3.ZERO, FighterSprites.F_GROUP_B)
	check(a != null and b != null, "two burst groups")
	check(fx.command(PackedInt32Array([1019])), "1019 handled by FighterFx")
	check(fx.sprites.groups.size() == 1 and fx.sprites.groups[0] == b, "only the group of flags 0x100000 is left")


## sc3_mscript_reset runs from a fighter's round reset (FUN_001b13a8).
func _script_reset() -> void:
	var b := BoutHarness.new_bout()
	var n := [0]
	b.round.on_script_reset = func() -> void: n[0] += 1
	b.round.script_reset()
	check(n[0] == 1, "script_reset calls the host")


## Regression: a light of life 0 divided 0 / 0 into a NaN intensity; the EE's division gives the largest float (EeMem.FMAX),
## so the light shines at full strength for its one frame and ends.
func _life_zero() -> void:
	var e := _setup()
	var t := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 0, 0)
	var l: PackedByteArray = e.lights.lights[t.li]
	e.step()
	var v := StageLights.gf(l, 0x44)
	check(v == EeMem.FMAX, "life 0: the intensity is the EE's 0 / 0, the largest float (%s)" % v)
	check(t.ended and e.tasks.is_empty(), "life 0: ended after one frame")


## Regression: a light table switch (StageLights.reset from load_table, as the VS set-up's) under a live light left its
## index stale: its updates wrote the new list's light in that slot and its end freed that slot.  The game's task keeps its
## own light object, which the reset unlinks: the light runs on unseen and ends.
func _table_switch() -> void:
	var e := _setup()
	var t := e.create(Vector3.ZERO, Vector4(0, 1, 1, 1), 2, 0)
	e.lights.reset()
	var stage := StageLights.new_light()
	StageLights.sf(stage, 0x44, 0.25)
	var li := e.lights.add_light(stage, EffectLights.FIGHTERS)
	check(li == t.li and not e.linked(t), "the new list's first light takes the old index (%d, %d), the effect light is unlinked"
			% [li, t.li])
	var before := stage.duplicate()
	for k in 3:
		e.step()
	check(t.ended and e.tasks.is_empty(), "the unlinked light runs on and ends")
	check(e.lights.lights[li] == before, "the new list's light in that slot is untouched")
	check(e.lights.linked(li, EffectLights.FIGHTERS), "and stays on its channels")
	check(StageLights.gf(t.obj, 0x44) > 0.0, "the task wrote its own light object")
