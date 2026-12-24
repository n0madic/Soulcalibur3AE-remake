extends SceneTree
## Tests of remake/engine/body_impact.gd and hit_burst.gd (FUN_00280108 / FUN_0027fbf8 / FUN_0027f588 [B03], docs/06-combat-logic.md 8.0.2
## "The body's impact"): the commands 2018 / 2019 of the motion scripts and the fighter that flies into a wall.
##
##   godot --headless --path remake --script res://tests/test_body_impact.gd
##
## From the code [C code]; the bursts' steps, draws of MT19937 and records against the game: test_command_capture.gd on commands_impact1.json.
## With the viewer's assets (`make import`) a motion runs its own commands in a bout.

const F := MotionVM.P1

var failures := 0


func _initialize() -> void:
	_factors()
	_burst()
	_wall()
	_commands()
	_points()
	_arguments()
	await _bout()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


func _factors() -> void:
	for k: Array in [[50, 0.5], [99, 0.99], [100, 1.25], [200, 1.75], [300, 2.25], [0, 0.0]]:
		check(is_equal_approx(BodyImpact.factor(k[0]), k[1]), "the factor of %d: %f" % [k[0], BodyImpact.factor(k[0])])


## A ground burst: 8 particles, nine words of MT19937 each, the flip first; black on the counters 15 .. 31 at 0.6 a frame.
func _burst() -> void:
	var rng := GameRng.seeded(3)
	var want := rng.copy()
	var t := HitBurst.new(rng, HitBurst.DUST, Vector3(1, 2, 3), 1.25, 1.25)
	check(t.flips[0] == want.mt_int() & 3, "the flip is the first draw")
	var off := Vector3(want.mt_float() - 0.5, want.mt_float() - 0.5, want.mt_float() - 0.5).normalized()
	check(t.at[0].is_equal_approx(Vector3(1, 2, 3) + off * 0.05), "then the offset, 5 cm")
	for k in HitBurst.DRAWS * HitBurst.GROUND_COUNT - 4:
		want.mt_float()
	check(want.same_state(rng) and t.at.size() == HitBurst.GROUND_COUNT, "nine draws a particle, MT19937's alone")
	check(t.colour == Vector3i.ZERO and is_equal_approx(t.half, 0.125) and is_equal_approx(t.ring, 12.5), "the ground's: black, sized by the arguments")
	check(range(t.v.size()).all(func(i: int) -> bool: return t.v[i].length() <= 0.0376), "no faster than 0.03 x the size")
	# regression: the cell was the counter's after its step, 0.6 ahead
	t.step(null, 1.0)
	check(t.cells[0] == 15 and is_equal_approx(t.counters[0], 15.6), "the first frame shows the counter as it was")
	t.step(null, 1.0)
	t.step(null, 1.0)
	check(t.cells[0] == 16, "the third 16 (16.2 before its step), not 16.8's: %d" % t.cells[0])
	var frames := 3
	while not t.dead and frames < 100:
		t.step(null, 1.0)
		frames += 1
	check(frames == 30 and t.cells[0] == 31, "it ends in the frame that finds the counters at 32: %d frames" % frames)
	# regression: the bytes were taken for the GS's own, 128 = 1, so every burst was twice as dense and as bright as the packets of
	# work/captures/states_impact: the dust's alpha 199 goes out as 100, the flash's (240, 136, 34) as (120, 68, 17)
	for k: Array in [[HitBurst.DUST, 199.0, Color(0, 0, 0, 100)], [HitBurst.FLASH, 210.0, Color(120, 68, 17, 105)],
			[HitBurst.FLASH_SMOKE, 170.0, Color(80, 80, 80, 85)]]:
		var b := HitBurst.new(rng, k[0], Vector3(0, 0, -5), 1.0, 1.0)
		b.alpha = k[1]
		var out := FxDraw.new()
		out.begin(Transform3D.IDENTITY)
		b.draw(out)
		var c: PackedFloat32Array = out.items[0].colours
		check(Color(c[0], c[1], c[2], c[3]).is_equal_approx(k[2] / 128.0), "row %d draws %s of 128: %s" % [k[0], k[2], c.slice(0, 4)])


## Against a wall (regression: one burst of size 1): five bones, so five bursts at the root, of 7 grey particles, size 100's 1.25,
## strength 0.5 and a ring half as wide again, in the frame that turns +Y onto the wall's normal.
func _wall() -> void:
	var n := Vector3(0, 0, 1)
	check((HitBurst.frame_to(n) * Vector3.UP).is_equal_approx(n), "the burst's frame turns +Y onto the normal")
	check((HitBurst.frame_to(Vector3.DOWN) * Vector3.UP).is_equal_approx(Vector3.DOWN), "... down too")
	var h := CommandFx.new()
	h.rng = GameRng.seeded(5)
	var blasts := []
	var blades := []
	var reach := _reach(blades, blasts)
	BodyImpact.wall(h, Vector3(1, 1, 1), 0, reach, n)
	var made: Array = h.groups[CommandFx.SHARED]
	check(made.size() == 5, "five bursts: %d" % made.size())
	for t: HitBurst in made:
		check(t.at.size() == HitBurst.WALL_COUNT and t.colour == HitBurst.WALL_COLOUR and is_equal_approx(t.half, 0.125) and is_equal_approx(t.ring, 7.5),
				"7 grey particles of size 1.25, ring 7.5")
		check(t.rise.is_equal_approx(n * 0.0005) and t.at.count(t.at[0]) == 1 and t.at[0].distance_to(Vector3(1, 1, 1)) < 0.0501, "rising off the wall from the root")
	check(blades.is_empty() and blasts.size() == 5, "no blades; the blast's own gap thins the five calls")


static func _reach(blades: Array, blasts: Array, surface := BodyImpact.GRASS) -> BodyImpact.Reach:
	var reach := BodyImpact.Reach.new()
	reach.ground = func(_x: float, _z: float) -> Vector2: return Vector2(0.25, surface)
	reach.tip = func(hand: int) -> Vector3: return Vector3(5.0, 1.0, hand)
	reach.blades = func(at: Vector3, n: int) -> void: blades.append([at, n])
	reach.blast = func(at: Vector3) -> void: blasts.append(at)
	return reach


func _made(args: Array, resource := 0, blades := [], blasts := [], surface := BodyImpact.GRASS) -> Array:
	var h := CommandFx.new()
	h.rng = GameRng.seeded(5)
	BodyImpact.command(h, PackedInt32Array(args), Vector3(1, 1, 1), resource, _reach(blades, blasts, surface))
	return h.groups[CommandFx.SHARED].map(func(t: HitBurst) -> Array: return [HitBurst.ROWS.find_key(t.row), snappedf(t.half / float(t.row.half), 1e-3)])


## The rows and sizes of a command, a burst a bone; the kind 8 with two larger ones of the smoke's row; fewer with the resource 0x17.
func _commands() -> void:
	check(_made([2018, 14, 100, 100]) == [[1, 1.25]], "2018 on one bone")
	check(_made([2018, 266, 200, 200, 98, 30]).size() == 5 and _made([2018, 256, 200, 100]).size() == 2 and _made([2018, 261, 200, 100]).size() == 3, "a burst a bone of the set")
	check(_made([2019, 14, 200, 200, 98]) == [[8, 1.75], [8, 1.75], [9, 3.5], [9, 2.975]], "2019: two flashes, the smoke at x 2 and x 1.7: %s" % [_made([2019, 14, 200, 200, 98])])
	check(_made([2019, 14, 200, 200, 98], BodyImpact.ONCE_RESOURCE) == [[8, 1.75], [9, 3.5]], "the resource 0x17: one of each")
	check(_made([2018, 14, 100]).is_empty() and _made([2018, 14, 100, 100, 98, 30, 1]).is_empty(), "other argument counts do nothing")
	check(BodyImpact.COMMANDS.keys() == [2018, 2019], "the commands the packs call")
	var h := CommandFx.new()
	h.rng = GameRng.seeded(5)
	for i in HitBurst.MOST + 3:
		h.burst(HitBurst.DUST, Vector3.ZERO, 1.0, 1.0)
	check(h.groups[CommandFx.SHARED].size() == HitBurst.MOST, "128 alive at most")


## Where they stand: the root on the floor under it, off the floor with the bit 0x1000; the weapon's tip, which the bones after it keep.
func _points() -> void:
	var blades := []
	var blasts := []
	_made([2018, 266, 200, 200], 0, blades, blasts)
	check(blasts.size() == 5 and blasts.all(func(p: Vector3) -> bool: return p == Vector3(1, 0.25, 1)), "every bone of a set at the root's point on the floor: %s" % [blasts])
	check(blades.size() == 5 and blades.all(func(b: Array) -> bool: return b[1] == BodyImpact.BLADES), "four blades a bone on grass")
	blasts.clear()
	_made([2018, 4110, 200, 200], 0, [], blasts)
	check(blasts == [Vector3(1, 1, 1)], "0x1000: at the root's height")
	blasts.clear()
	_made([2018, 264, 200, 200], 0, [], blasts)
	check(blasts == [Vector3(1, 0.25, 1), Vector3(5, 0.25, 0)], "the set 0x108: the root, then the weapon's tip: %s" % [blasts])
	blasts.clear()
	_made([2019, 14, 200, 200], BodyImpact.TIP_RESOURCE, [], blasts)
	check(blasts == [Vector3(5, 0.25, 0)], "2019 of the resource 0x12: at the tip")
	blades.clear()
	_made([2018, 266, 200, 200], 0, blades, [], 3)
	check(blades.is_empty(), "no blades off the grass")


func _arguments() -> void:
	for k: Array in [[[2018, 14, 200, 200], -1, 0], [[2018, 14, 200, 200, 98], 98, 0], [[2018, 14, 200, 200, 98, 80], 98, 80], [[2019, 14, 1, 1, 0x10e, 5], -1, 5],
			[[2018, 14, 1, 1, -1, 0], -1, 0], [[2016, 14, 1, 1, 98, 30], -1, 0], [[2018, 14, 1, 1, 98, -30], 98, 0]]:
		var a := PackedInt32Array(k[0])
		check(BodyImpact.sound(a) == k[1] and BodyImpact.shake(a) == k[2], "%s: SE %d, shake %d" % [k[0], BodyImpact.sound(a), BodyImpact.shake(a)])
	check(BodyImpact.breaks(PackedInt32Array([2018, 14, 1, 1, 98])) and not BodyImpact.breaks(PackedInt32Array([2018, 14, 1, 1, 99])), "SE 0x62 hits the breakable pieces")
	var m := _memory()
	check(not BodyImpact.silent(m, F), "sounds and shows at rest")
	m.w16(F + BodyImpact.F_VALUE_9, BodyImpact.VALUE_NONE)
	check(BodyImpact.silent(m, F) and not BodyImpact.silent(m, F, true), "value 9 = 0x11 silences a command, not a wall")
	m.w16(F + BodyImpact.F_VALUE_9, 0)
	m.w8(F + BodyImpact.F_FLAG_OUT, 1)
	check(BodyImpact.silent(m, F) and BodyImpact.silent(m, F, true), "the flag 0x33 (fallen out) both")


func _memory() -> EeMem:
	var m := EeMem.new()
	m.alloc(F, MotionVM.FIGHTER_SIZE)
	return m


func _bout() -> void:
	const FILES := ["res://assets/stage_0216.glb", "res://assets/fighter_0092.glb", "res://assets/motions_0635.glb"]
	if FILES.any(func(f: String) -> bool: return not ResourceLoader.exists(f)):
		print("the impacts of pack 0635 skipped (run make import)")
		return
	BoutViewer.next_bout = BoutSetup.files(FILES[0], FILES[1], FILES[2])
	var v: Node = load("res://viewer/viewer.gd").new()
	root.add_child(v)
	await process_frame                                     # its _ready, which turns its processing on
	v.set_process(false)
	var fm: FighterMotion = v.rigs[0].fm
	for i in 60:
		v._process(BoutViewer.FRAME)
	var impacts := []                                       # the bursts a frame with the command adds
	fm.vm.motion_start(0.0, fm.f, 1, 0x2390, -1, -1, 0, 1)
	for i in 70:
		var before: int = _bursts(v)
		v._process(BoutViewer.FRAME)
		if fm.effects.any(func(e: Array) -> bool: return (e[2] as PackedInt32Array)[0] == 2018):
			impacts.append(_bursts(v) - before)
	check(impacts == [5, 5], "motion 0x2390: two impacts of the set 0x10a, five bursts each: %s" % [impacts])
	v.command_fx.clear(-1)
	v._wall_impact(0, Vector3(0, 1, 0), Vector3.RIGHT)
	check(_bursts(v) == 5, "the wall's five go to the same group")
	fm.m.w8(fm.f + BodyImpact.F_FLAG_OUT, 1)
	v._wall_impact(0, Vector3(0, 1, 0), Vector3.RIGHT)
	check(_bursts(v) == 5, "none for a fighter fallen out")
	check(await BoutHarness.drain_sounds(self, v), "the sounds let go")
	v.queue_free()
	await process_frame


static func _bursts(v: Node) -> int:
	return v.command_fx.groups[CommandFx.SHARED].filter(func(t: FxTask) -> bool: return t is HitBurst).size()
