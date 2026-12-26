extends SceneTree
## Tests of the lava's splash, remake/engine/fx_lava.gd (docs/formats/stage-geometry.md 3.3 "Lava splash"), and of the sound of a
## fighter going under (BoutViewer._splash).
##
##   godot --headless --path remake --script res://tests/test_fx_lava.gd
##
## The task, its flames and smokes frame by frame from the code [C code]; with the viewer's assets (`make import`) a fighter falls
## into the lava of stage 0310.  Regression: only a stage with a water manager (type 29) splashed and sounded; 0310 has none.

const EPS := 1e-5
const LAVA := "res://assets/stage_0310.glb"
const WATER := "res://assets/stage_0074.glb"        # a water manager
const POND := "res://assets/stage_0674.glb"         # water without one
const FIGHTER := "res://assets/fighter_0008.glb"
const MOTIONS := "res://assets/motions_0608.glb"
const OVER_LAVA := Vector3(12.0, 0.0, 0.0)          # past 0310's ring (x up to 7.7 m)
const LAVA_Y := -1.165
const FALL := 60                                    # frames at most until the root is under

var failures := 0


func _initialize() -> void:
	_weights()
	_slots()
	_order()
	_flame()
	_smoke()
	_pictures()
	await _viewer()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


static func _near(a: float, b: float, eps := EPS) -> bool:
	return absf(a - b) <= eps


static func _host(seed_value: int) -> CommandFx:
	var c := CommandFx.new()
	c.rng = GameRng.seeded(seed_value)
	c.camera = Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	return c


## Slot k of a body at `heights` (slot -> y, 0 without).
static func _bones(heights: Dictionary) -> Callable:
	return func(slot: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(slot, heights.get(slot, 0.0), 0))


static func _of(c: CommandFx, blend: int) -> Array:
	return c.groups[0].filter(func(t: FxTask) -> bool: return t is FxLava.Sprites and t.blend == blend)


## FUN_002ed958's limits: 50, 75 and 100 kg.
func _weights() -> void:
	for k: Array in [[45, 0xc6], [49, 0xc6], [50, 0xc7], [74, 0xc7], [75, 0xc8], [99, 0xc8], [100, 0xc9], [150, 0xc9]]:
		check(StageSplash.sound_of(k[0]) == k[1], "%d kg: entry 0x%x" % k)


## Each of the seven slots once, when it is at or under the height slot 2 had; the task ends in the update after the last.
func _slots() -> void:
	var c := _host(3)
	var y := {2: -1.0, 5: -0.5, 8: 1.0, 11: 1.0, 14: 1.0, 17: 1.0, 20: 1.0, 3: -9.0}
	FxLava.create(c, _bones(y))
	c.step()
	check(_of(c, FxDraw.MIX).size() == 1, "slot 2 itself at once, slot 5 is still above it, slot 3 is not asked")
	y[2] = -2.0
	c.step()
	check(_of(c, FxDraw.MIX).size() == 1, "slot 2 once")
	y[5] = -1.0
	c.step()
	check(_of(c, FxDraw.MIX).size() == 2, "slot 5 at the height it had, not slot 2's now")
	for k in [8, 11, 14, 17]:
		y[k] = -3.0
	c.step()
	check(_of(c, FxDraw.MIX).size() == 6 and c.groups[0][0] is FxLava.Splash, "four more, the task waits for the last")
	y[20] = -3.0
	c.step()
	check(_of(c, FxDraw.MIX).size() == 7 and c.groups[0][0] is FxLava.Splash, "all seven")
	c.step()
	check(not c.groups[0].any(func(t: FxTask) -> bool: return t is FxLava.Splash), "the task ends an update later")
	FxLava.create(c, _bones({}))
	c.clear()
	check(c.groups[0].is_empty(), "the shared group's clear ends it")


## A slot's three tasks in their order, their places and the draws of rand: the smoke's height and life before any init.
func _order() -> void:
	var c := _host(11)
	var twin := GameRng.seeded(11)
	c.made = 7
	FxLava.create(c, _bones({2: -1.0, 5: 1, 8: 1, 11: 1, 14: 1, 17: 1, 20: 1}))
	c.step()
	var g: Array = c.groups[0]
	check(g.size() == 4 and g[1] is FxLava.Flame and g[2] is FxLava.Flame and g[3] is FxLava.Smoke, "a flame, its dark copy, a smoke")
	check(g[1].blend == 0x48 and g[2].blend == 0x42 and g[3].blend == 0x44, "added, subtracted, mixed")
	check([g[0].serial, g[1].serial, g[2].serial, g[3].serial] == [7, 8, 9, 10], "the tasks' serials")
	check(g[1].tone.is_equal_approx(Color(1, 0.5, 0.1, 1)) and g[2].tone.is_equal_approx(Color(0.5, 1, 1, 0.5)), "their colours")
	var up := twin.libc_float() * 0.75
	var life := twin.libc_float() * 20.0 + 100.0
	check(_near(g[3].at.y, -1.0 + up) and g[3].at.x == 2.0 and _near(g[3].life, life, 1e-4), "the smoke up to 0.75 m over the slot, 100 .. 120 frames")
	check(g[1].at == Vector3(2, -1, 0) and g[2].at == Vector3(2, -1, 0), "the flames on the slot")
	for t in [g[1], g[2]]:
		check(t.bits.size() == 5 and t.bits.all(func(b: FxLava.Bit) -> bool: return b.cell == (twin.rand() & 7) * 8), "five flames, each its sheet's row")
	for i in 5:
		var b: FxLava.Bit = g[3].bits[i]
		check(b.cell == twin.rand() & 7, "smoke %d's cell" % i)
		check(b.flips == (twin.rand() & 1) + (twin.rand() & 1) * 2, "smoke %d's mirrors" % i)
		check(_near(b.depth, 1.0 + 0.01 * i), "smoke %d's Z scale at serial 10: %f" % [i, b.depth])
	check(_near(g[3].clock, 1.0 - twin.libc_float() * 5.0), "the smoke waits up to 5 frames")
	check(c.rng.libc_float() == twin.libc_float(), "no other draw")


## Five sprites 4 frames apart, 16 frames each: they rise 0.2 m a frame and shrink from 1 m to nothing, a cell every other frame.
func _flame() -> void:
	var c := _host(5)
	var t := FxLava.Flame.new(Vector3(0, 1, 0), FxLava.FLAME, FxDraw.ADD)
	c.add(t)
	c.step()
	check(t.bits.map(func(b: FxLava.Bit) -> bool: return b.shown) == [true, false, false, false, false], "the first at once")
	var row: int = t.bits[0].cell
	check(_near(t.bits[0].pos.y, 1.2) and t.bits[0].half.is_equal_approx(Vector2.ONE * 0.9375), "its first frame moves it")
	c.step()
	check(t.bits[0].cell == row + 1 and not t.bits[1].shown, "the next cell with the second frame")
	for i in 2:
		c.step()
	check(not t.bits[1].shown, "the second not in 4 frames")
	c.step()
	check(t.bits[1].shown and t.bits[1].pos.y < t.bits[0].pos.y, "but in the fifth")
	for i in 10:
		c.step()
	check(t.bits[0].shown and t.bits[0].cell == row + 7 and _near(t.bits[0].half.x, 0.0625), "the 15th frame: the last cell, 6 cm")
	c.step()
	check(not t.bits[0].shown, "gone with the 16th")
	var n := 16
	while not c.groups[0].is_empty() and n < 100:
		c.step()
		n += 1
	check(n == 33, "the last ends with frame 32, the task a frame later (%d)" % n)


## Five sprites that drift, grow over the life and go from the light colour to the dark one, every third (by the serial) slower.
func _smoke() -> void:
	var c := _host(9)
	c.made = 13
	var t := FxLava.Smoke.new(Vector3(1, 2, 3), 100.0)
	c.add(t)
	var first := 0
	while not (first > 0 and t.bits[0].shown) and first < 10:
		c.step()
		first += 1
	var b := t.bits[0]
	check(first <= 6, "the first within 5 frames (%d)" % first)
	check(_near(b.depth, 1.006) and _near(t.bits[4].depth, 1.046), "the Z scales at serial 13")
	check(b.half.is_equal_approx(Vector2(0.205, 0.5015)) and _near(b.pos.y, 2.09), "a frame's growth and rise: %s, %f" % [b.half, b.pos.y])
	check(absf(b.pos.x - 1.0) <= 0.503 and absf(b.pos.z - 3.0) <= 0.503 and b.pos.x != 1.0, "within half a metre")
	check(b.colour.is_equal_approx(FxLava.SMOKE_FROM), "the light colour first")
	var off := b.pos.x - 1.0
	for i in 4:
		c.step()
	check(_near(b.pos.x - 1.0, off * pow(1.005, 4)), "it drifts outward by half a percent a frame")
	check(t.bits[1].shown and _near(t.bits[1].pos.y, 2.0 - 0.3 + 0.09), "the second 4 frames later, 0.3 m lower")
	for i in 46:                                                # b's 51st frame: age 50, k = 0.6; the third's (13 + 2) % 3 = 0
		c.step()
	check(_near(b.colour.r, 0.58) and _near(b.colour.b, 0.38) and _near(b.colour.a, 0.5), "half its life: 0.6 of the way (%s)" % b.colour)
	check(_near(t.bits[2].age, 43.0, 1e-3) and _near(t.bits[2].colour.r, 1.0 - 0.7 * 0.42 * 1.2 * 0.9 * 0.8, 1e-4), "the third at 0.8 of its own (%s)" % t.bits[2].colour)
	for i in 44:                                                # age 94: k = 1.128, the alpha 0.5 x 0.36
		c.step()
	check(_near(b.colour.r, 0.3) and _near(b.colour.a, 0.18, 1e-4), "past the dark colour the alpha falls (%s)" % b.colour)
	for i in 6:                                                 # 1.2 as a float32 is 1.1999999: at age 100 the alpha is not yet 0
		c.step()
	check(_near(b.age, 101.0, 1e-3) and b.shown and b.colour.a < 1e-6, "clear at the end of its life")
	c.step()
	check(not b.shown, "gone a frame later")
	var n := first + 101
	while not c.groups[0].is_empty() and n < 400:
		c.step()
		n += 1
	check(n > first + 16 + 125 and n <= first + 16 + 128, "the fifth fades by 1.25 lives, the task a frame later (%d)" % (n - first))


## What reaches the ordering table: the sheets, blends, cells and sizes.
func _pictures() -> void:
	var c := _host(2)
	FxLava.create(c, _bones({5: 1, 8: 1, 11: 1, 14: 1, 17: 1, 20: 1}))
	for i in 7:
		c.step()
	c.collect()
	var by := {}
	for it: FxDraw.Item in c.drawer.items:
		by[[it.sheet, it.blend]] = by.get([it.sheet, it.blend], 0) + 1
	check(by.get([0x1a, 0x48], 0) == 2 and by.get([0x1a, 0x42], 0) == 2 and by.get([0x28, 0x44], 0) in [1, 2], "two flames each, the smoke: %s" % by)
	var it: FxDraw.Item = c.drawer.items[0]
	var b: FxLava.Bit = c.groups[0][1].bits[0]
	var lo := Vector2(b.cell % 8, b.cell / 8) / 8.0
	check(it.uvs[0].is_equal_approx(lo) and it.uvs[5].is_equal_approx(lo + Vector2.ONE / 8.0), "an eighth of the sheet, its row's cell")
	check(it.extra[3] == 0.0, "draw type 3: no near fade")


# --- the viewer ---------------------------------------------------------------------------------------------------------

func _open(stage: String) -> BoutViewer:
	BoutViewer.next_bout = BoutSetup.files(stage, FIGHTER, MOTIONS)
	var v: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(v)
	v.set_process(false)
	await process_frame                                     # its _ready
	v.set_process(false)                    # again: _ready turns it on
	return v


## Regression: the quit right after the last view's stop left its AudioStreamPlaybackWAV / AudioStreamWAV alive at the exit now
## and then.
func _close(v: BoutViewer) -> void:
	check(await BoutHarness.drain_sounds(self, v), "the view's sounds let go")
	root.remove_child(v)
	v.free()
	BoutViewer.next_bout = null


static func _splashes(v: BoutViewer) -> int:
	return v.command_fx.groups[0].filter(func(t: FxTask) -> bool: return t is FxLava.Splash).size()


## Whether a voice sounds entry `index` of the stage bank.
static func _sounds(v: BoutViewer, index: int) -> bool:
	var want: AudioStream = v.audio.sound.stage_request(index).get("stream")
	return want != null and v.audio.room.sounding().any(func(x) -> bool: return x.req.stream == want)


func _viewer() -> void:
	if [LAVA, WATER, POND, FIGHTER, MOTIONS].any(func(f: String) -> bool: return not ResourceLoader.exists(f)):
		print("the viewer's splashes skipped (run make import)")
		return
	var v := await _open(LAVA)
	check(v.stage_fx.water == null and v.fxs[0].fx_sprites.has(FxLava.FLAME_SHEET) and v.fxs[0].fx_sprites.has(FxLava.SMOKE_SHEET),
			"0310: no water manager, both sheets in the effect set")
	var kg := v.bout.m.s16(v.bout.m.u32(MotionVM.P1 + 0x234c) + 4)
	var entry := StageSplash.sound_of(kg)
	if v.audio.sound:
		for i in range(0xc6, 0xca):
			check(not v.audio.sound.stage_request(i).is_empty(), "0310's bank has 0x%x" % i)
	# before the bout's first tick: the ring's edge would hold a standing fighter that was on it
	FighterMotion.put(v.bout.m, MotionVM.P1, OVER_LAVA, 0.0)
	var under := -1
	var heard := false
	var smokes := 0
	var others := 0
	for i in FALL:
		v._process(BoutViewer.FRAME)
		if under < 0 and _splashes(v) > 0:
			under = i
			var y: float = v.rigs[0].slot_world(1).origin.y
			check(y < LAVA_Y and y > LAVA_Y - 0.5, "the root just under the lava (%f)" % y)
			var lava: FxLava.Splash = v.command_fx.groups[0].filter(func(t: FxTask) -> bool: return t is FxLava.Splash)[0]
			check(absf(lava.level - v.rigs[0].slot_world(2).origin.y) < 1e-4 and lava.done[0] == 1,
					"its height is slot 2's of the frame (%f, %f), as in the capture" % [lava.level, v.rigs[0].slot_world(2).origin.y])
			heard = v.audio.sound == null or _sounds(v, entry)
			check(_of(v.command_fx, FxDraw.ADD).size() >= 1, "the first flames in the same frame")
		smokes = maxi(smokes, _of(v.command_fx, FxDraw.MIX).size())
		others = maxi(others, _splashes(v))
		if under >= 0 and i > under + 20:
			break
	check(under >= 0, "P1 falls into the lava within %d frames" % FALL)
	check(heard, "%d kg: entry 0x%x sounds" % [kg, entry])
	check(others == 1, "one splash a fall (%d)" % others)
	check(smokes == 7, "every slot goes under (%d smokes)" % smokes)
	print("0310: under after %d frames, %d kg, entry 0x%x, %d smokes at once" % [under, kg, entry, smokes])
	await _close(v)
	v = await _open(POND)
	v._stage_event("splash", MotionVM.P1, [])
	check(v.stage_fx.water == null and _splashes(v) == 0 and (v.audio.sound == null or not _sounds(v, entry)), "0674: water without a manager, nothing")
	await _close(v)
	v = await _open(WATER)
	v._stage_event("splash", MotionVM.P1, [])
	check(v.stage_fx.water.splashes.size() == 1 and _splashes(v) == 0 and (v.audio.sound == null or _sounds(v, entry)), "0074: the water's splash and its sound")
	var bout := v.bout                                           # as under --vm=off, whose --splash has no bout to ask
	v.bout = null
	v._splash(0)
	v.bout = bout
	check(v.stage_fx.water.splashes.size() == 2, "0074: --splash without a bout")
	await _close(v)
