extends SceneTree
## FighterFx (remake/engine/fighter_fx.gd): the 6016 bone task and its smoke against values worked out by hand from
## FUN_002a30d8 / FUN_002a2b38 / FUN_002a2f48 and the class hooks, the weapon trails of 1000 / 1024 / 1004
## (engine/weapon_trail.gd: FUN_00217de0 .. FUN_00218558), the sprite system of 1020 / 1025 and the trails' modes >= 8
## (engine/fighter_sprites.gd: FUN_002139e8 / FUN_0020c588 .. FUN_0020f1e8) and its streaks of 1006 (FUN_00213868,
## FUN_00207da0 .. FUN_00208428) (docs/formats/motion-commands.md 5); with SC3_SPRITE_CAPTURE the sprite system, and with
## SC3_AURA_CAPTURE the stun aura and with SC3_SCRIPT_FX_CAPTURE what the scripts' calls 1001, 1005, 1016, 1017, 1026 and 2001 start,
## against captures of the game; with SC3_DRAW_STATES 1029's bursts against the draw records of
## save states (work/captures/states_flash: tools/state_capture.py extract).

var failures := 0
var foot := Transform3D.IDENTITY              # slot 17's world matrix
var floors := 0.0                             # the ground's height (< 0: none)


func _init() -> void:
	_sets()
	_command()
	_puff()
	_trail()
	_limits()
	_wet()
	_rings()
	_air()
	_impact()
	_line()
	_trail_tables()
	_trail_splines()
	_trail_command()
	_trail_frames()
	_trail_bones()
	_trail_stop()
	_trail_modes()
	_ribbon_trail()
	_trail_alpha()
	_effect_draw_order()
	_sort_order()
	_sprite_channels()
	_sprite_colours()
	_sprite_command()
	_sprite_spawn()
	_sprite_life()
	_sprite_moving()
	_sprite_slow()
	_sprite_floor()
	_sprite_trail()
	_streak_command()
	_streak_frames()
	_streak_quad()
	_ribbon_command()
	_ribbon_follow()
	_last_point()
	_ribbon_ring()
	_ribbon_strip()
	_flash()
	_script_flash()
	_script_ribbons()
	_quads()
	_bursts()
	_state_bursts()
	_standing()
	_stun_aura()
	_inhale()
	_fx_pack()
	_class_data()
	_sprite_capture()
	_aura_capture()
	_script_captures()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near(a: float, b: float, what: String, eps := 1e-5) -> void:
	check(absf(a - b) <= eps, "%s: %f != %f" % [what, a, b])


func _slot(_s: int) -> Transform3D:
	return foot


func _ground(_x: float, _z: float) -> Vector2:
	return Vector2(floors, 0 if floors >= 0.0 else -1)


func _fx(stage := -1) -> FighterFx:
	var tex := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	return FighterFx.new({0: [tex], 2: [tex], 7: [tex]}, stage, 1)


func _sets() -> void:
	check(FighterFx.set_slots(17) == [17], "single slot")
	check(FighterFx.set_slots(96) == [17, 21], "set 96 = both ankles")
	check(FighterFx.set_slots(0x8017) == [23], "0x8017: weapon bone buki_1 (slot 23)")
	check(FighterFx.set_slots(0x8018, 7) == [23], "resource 7 reads slot 23 for weapon bone 24")
	check(FighterFx.set_slots(0x8000 | 96) == [14], "0x8000 with a table set: its word +2")
	check(FighterFx.set_slots(0x8011) == [17], "0x8000 with a body bone: that bone")


func _command() -> void:
	var fx := _fx()
	check(fx.command(PackedInt32Array([6016, 21, 11878, 21376, 15360, 94])), "6016 is ported")
	check(fx.tasks.size() == 1 and fx.tasks[0].slot == 21, "one task on slot 21")
	near(fx.tasks[0].s, 0.099975586, "scale half 11878")
	near(fx.tasks[0].life, 60.0, "life half 21376")
	near(fx.tasks[0].t, 1.0, "duration half 15360")
	fx.command(PackedInt32Array([6016, 96]))
	check(fx.tasks.size() == 3 and fx.tasks[2].s == FighterFx.DEF_SCALE and fx.tasks[2].life == 60.0, "defaults, two slots")
	check(not fx.command(PackedInt32Array([6000, 14, 1, 2, 3])), "6000 is not ported")


## First frame of a D = 1 task: one smoke at the foot's floor point, the velocity made horizontal and reversed.  Its init and first update run
## in the pass that makes it (regression: they waited for the next one; the captures' new smokes have one frame of their life gone).
func _puff() -> void:
	var fx := _fx()
	floors = 0.0
	foot = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.3, 0.0))
	fx.step(_slot, _ground)                               # last frame's matrices
	foot = Transform3D(Basis.IDENTITY, Vector3(0.1, 0.3, 0.0))
	fx.command(PackedInt32Array([6016, 17, 11878, 21376, 15360]))
	fx.step(_slot, _ground)
	check(fx.smoke.size() == 1, "one puff: %d" % fx.smoke.size())
	if fx.smoke.size() != 1:
		return
	var sm: Dictionary = fx.smoke[0]
	var s := 0.099975586
	# p = (0.1, s / 2, 0), q = (0, s / 2, 0): d = (-1, 0, 0), dir = -0.75 x: v = -1.75 s x -> init: |v| / 2 > s / 2 -> s / 2 along +x
	var vx := s * 0.5 * FighterFx.DRAG
	var vy := -FighterFx.SINK * FighterFx.DRAG
	near(sm.life, 59.0, "life")
	near(sm.half, s + s * FighterFx.GROWTH, "growth")
	near(sm.v.x, vx, "the init's speed and one drag")
	near(sm.v.y, vy, "sink")
	near(sm.p.x, 0.1 + vx, "away from the floor point")
	near(sm.p.y, maxf(s * 0.5 + vy, sm.size * 0.5), "kept above the floor")
	near(sm.alpha, sin(59.0 / 60.0 * 0.25 * TAU), "alpha")
	fx.step(_slot, _ground)
	check(fx.tasks.is_empty() and fx.smoke.size() == 1, "the task ends after D")
	near(sm.life, 58.0, "one frame of its life a pass")
	near(sm.v.x, vx * FighterFx.DRAG, "drag")
	for i in 60:
		fx.step(_slot, _ground)
	check(fx.smoke.is_empty(), "the smoke dies after its life")


## A longer task lays smokes along the foot's path on the later frames.
func _trail() -> void:
	var fx := _fx()
	floors = 0.0
	foot = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	fx.step(_slot, _ground)
	fx.command(PackedInt32Array([6016, 17, 11878, 21376, 18432]))       # D = 8
	fx.step(_slot, _ground)
	check(fx.smoke.size() == 1, "first frame: one smoke even standing still")
	var n := fx.smoke.size()
	fx.step(_slot, _ground)
	check(fx.smoke.size() == n, "no trail while the foot stands")
	foot = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.5))
	fx.step(_slot, _ground)
	var added := fx.smoke.size() - n
	# spacing 0.075 x 60 x s' (s' >= 0.0625): every 0.28..0.73 m of the 0.5 m step -> 1 or 2 smokes
	check(added >= 1 and added <= 2, "trail smokes: %d" % added)
	floors = -1.0
	n = fx.smoke.size()
	foot = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 1.0))
	fx.step(_slot, _ground)
	check(fx.smoke.size() <= n, "no floor: no smoke")


func _limits() -> void:
	var fx := _fx()
	floors = 0.0
	for i in 25:
		fx.spawn(0.1, 60.0, Vector3.ZERO, Vector3.ONE, Color.WHITE, 0)
	check(fx.smoke.size() == FighterFx.SMOKE_MAX, "at most 20 smokes")
	var none := FighterFx.new({}, -1, 1)
	check(not none.spawn(0.1, 60.0, Vector3.ZERO, Vector3.ONE, Color.WHITE, 3), "no texture record: no smoke")
	check(fx.smoke[0].v.y == 0.0, "init makes the velocity horizontal")


func _wet() -> void:
	var fx := _fx(FighterFx.WET_STAGE)
	fx.spawn(0.1, 60.0, Vector3.ZERO, Vector3(-1, 0, 0), Color.WHITE, FighterFx.SURF_WOOD)
	var sm: Dictionary = fx.smoke[0]
	check(sm.wet and sm.life == 15.0, "0344 wood: wet class, life L / 4")
	check(sm.v.is_equal_approx(Vector3(FighterFx.WET_PUSH, 0, 0)), "wet push: %s" % sm.v)
	fx.spawn(0.1, 60.0, Vector3.ZERO, Vector3(-1, 0, 0), Color.WHITE, 0)
	check(not fx.smoke[1].wet, "stone stays dry")


## 6018 / 6022: one frame of n / 2 + n smokes around the bone's floor point, moving towards it after the init.
func _rings() -> void:
	var fx := _fx()
	floors = 0.0
	foot = Transform3D(Basis.IDENTITY, Vector3(1.0, 0.9, 2.0))
	fx.command(PackedInt32Array([6018, 14, 12492, 12492, 20352, 6]))
	check(fx.rings.size() == 2 and fx.rings[0].n == 3 and fx.rings[1].n == 6, "6018: rings of 3 and 6")
	fx.step(_slot, _ground)
	check(fx.smoke.size() == 9 and fx.rings.is_empty(), "6018: 9 smokes in one frame: %d" % fx.smoke.size())
	var size := 0.14990234                                    # half 12492
	for sm in fx.smoke:
		check(sm.life == 29.0, "6018 life a4, one frame gone")
		check(sm.base >= size * 0.75 - 1e-6 and sm.base <= size + 1e-6, "6018 size: %f" % sm.base)
		var from: Vector3 = sm.p - sm.v
		check(Vector2(from.x - 1.0, from.z - 2.0).length() < 1e-6, "ring smokes start at the point")
		check(sm.p.y >= size * 0.5 - FighterFx.SINK and sm.p.y < size, "ring at floor + size / 2: %f" % sm.p.y)
	fx.step(_slot, _ground)
	for sm in fx.smoke:
		var r := Vector2(sm.p.x - 1.0, sm.p.z - 2.0).length()
		check(r > 0.0 and r < size, "ring smokes spread: %f" % r)
	var im := _fx()
	im.command(PackedInt32Array([6022, 14, 25, 100, 98, 50]))
	im.step(_slot, _ground)
	check(im.smoke.size() == 9, "6022: 3 + 6 smokes")
	check(im.smoke.all(func(sm): return sm.life == 29.0 and sm.base <= 0.25 + 1e-6 and sm.base >= 0.1875 - 1e-6), "6022 size / life")
	var none := _fx()
	check(none.command(PackedInt32Array([6022, 14, 0, 100])) and none.rings.is_empty(), "6022 size 0: no smoke")
	# the breakable hit: the set's first slot at last frame's pose, on the floor plane y 0, strength a3 / 100
	var br := _fx()
	foot = Transform3D(Basis.IDENTITY, Vector3(0.4, 0.9, -0.2))
	br.step(_slot, _ground)
	foot = Transform3D(Basis.IDENTITY, Vector3(5.0, 0.9, 5.0))
	br.command(PackedInt32Array([6022, 96, 100, 150, 94]))
	br.step(_slot, _ground)
	check(br.breaks.size() == 1 and (br.breaks[0].at as Vector3).is_equal_approx(Vector3(0.4, 0.0, -0.2)), "break at last frame's slot: %s" % [br.breaks])
	check(br.breaks.size() == 1 and absf(br.breaks[0].power - 1.5) < 1e-6, "break power a3 / 100")
	br.command(PackedInt32Array([6022, 96, 100]))
	br.step(_slot, _ground)
	check(br.breaks.is_empty(), "no strength, no break")


## 6017 / 6019: 6016's and 6018's smokes at the bone itself.  Regression: 6019 was taken for 6018, its smokes lay on the floor.
func _air() -> void:
	var fx := _fx()
	floors = 0.0
	foot = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.2, 0.0))
	fx.step(_slot, _ground)
	foot = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.0))
	check(fx.command(PackedInt32Array([6017, 17, 11878, 21376, 15360, 94])), "6017 is ported")
	fx.step(_slot, _ground)
	check(fx.smoke.size() == 1 and (fx.smoke[0].p - fx.smoke[0].v).is_equal_approx(foot.origin), "6017's smoke starts at the bone: %s" % [fx.smoke])
	# the way back (0, -1, 0) and the x axis x -0.75 give 1.25 x s: over the s / 2 the init allows, along the level part alone
	near(fx.smoke[0].v.x, fx.smoke[0].base * 0.5 * FighterFx.DRAG, "6017's speed")
	# no floor under either point: nothing; under one: the other's height is its own too, and the way is level
	for bare: Array in [[-1.0, -1.0, INF], [0.0, -1.0, 1.5], [-1.0, 0.0, 1.2]]:
		var one := _fx()
		var under := func(x: float, _z: float) -> Vector2: return Vector2(bare[0] if x > 0.1 else bare[1], 0)
		one._prev[17] = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.2, 0.0))
		foot = Transform3D(Basis.IDENTITY, Vector3(0.2, 1.5, 0.0))
		one.command(PackedInt32Array([6017, 17]))
		one.step(_slot, under)
		check(one.smoke.is_empty() if bare[2] == INF else one.smoke.size() == 1 and is_equal_approx(one.smoke[0].p.y - one.smoke[0].v.y, bare[2]),
				"6017 with the floors %s: %s" % [bare, one.smoke])
	# the trail behind a fast bone lies on the line between its two places
	var far := _fx()
	foot = Transform3D(Basis.IDENTITY, Vector3(0.0, 2.0, 0.0))
	far.step(_slot, _ground)
	far.command(PackedInt32Array([6017, 17, 11878, 19712, 18432]))      # L 20, D 8
	far.step(_slot, _ground)
	var n := far.smoke.size()
	foot = Transform3D(Basis.IDENTITY, Vector3(0.6, 2.8, 0.0))
	far.step(_slot, _ground)
	check(far.smoke.size() >= n + 5, "a trail over a metre: %d" % (far.smoke.size() - n))
	for sm in far.smoke.slice(n):
		var from: Vector3 = sm.p - sm.v
		near((from - Vector3(0.0, 2.0, 0.0)).cross(Vector3(0.6, 0.8, 0.0)).length(), 0.0, "a trail smoke on the bone's way")
	var ring := _fx()
	foot = Transform3D(Basis.IDENTITY, Vector3(1.0, 0.9, 2.0))
	ring.command(PackedInt32Array([6019, 14, 13516, 14540, 20352, 6]))
	check(ring.rings.size() == 2 and ring.rings[0].n == 3 and ring.rings[1].n == 6, "6019: rings of 3 and 6")
	ring.step(_slot, func(_x: float, _z: float) -> Vector2: return Vector2(-40.0, -1))
	check(ring.smoke.size() == 9, "6019 asks for no floor: %d" % ring.smoke.size())
	check(ring.smoke.all(func(sm: Dictionary) -> bool: return (sm.p - sm.v).is_equal_approx(foot.origin)), "6019's smokes start at the bone")


## 6025 is 6022 again; the point either hits the breakables at comes from the matrices the script finds: the frame before's, or this frame's
## when it runs after the poses (a hit reaction's).  Regression: always the frame before's.
func _impact() -> void:
	floors = 0.0
	for id: int in [6022, 6025]:
		for posed: bool in [false, true]:
			var fx := _fx()
			foot = Transform3D(Basis.IDENTITY, Vector3(0.4, 0.9, -0.2))
			fx.step(_slot, _ground)
			foot = Transform3D(Basis.IDENTITY, Vector3(5.0, 0.9, 5.0))
			check(fx.command(PackedInt32Array([id, 14, 20, 70, 94, 50]), Vector3(0, 0, -1), posed), "%d is ported" % id)
			fx.step(_slot, _ground)
			var want := Vector3(5.0, 0.0, 5.0) if posed else Vector3(0.4, 0.0, -0.2)
			check(fx.breaks.size() == 1 and (fx.breaks[0].at as Vector3).is_equal_approx(want) and is_equal_approx(fx.breaks[0].power, 0.7),
					"%d's hit, posed %s: %s" % [id, posed, fx.breaks])
			check(fx.smoke.size() == 9 and fx.smoke.all(func(sm: Dictionary) -> bool: return sm.life == 29.0 and sm.base <= 0.2 + 1e-6 and sm.p.y < 0.2),
					"%d: 3 + 6 smokes on the floor" % id)
	var none := _fx()
	none.command(PackedInt32Array([6025, 0x8017, 0, 70, 0, 0]))
	check(none.rings.is_empty() and none.pending_breaks.size() == 1, "6025 of size 0: the hit alone")


## 6026: resting smokes on the floor between two bones.  The scripts' only call names one bone twice: no smoke (its sound alone).
func _line() -> void:
	var at := {14: Vector3(0.0, 0.9, 0.0), 17: Vector3(0.0, 0.4, 5.0)}
	var place := func(s: int) -> Transform3D: return Transform3D(Basis.IDENTITY, at.get(s, Vector3(3.0, 1.0, 0.0)))
	var fx := _fx()
	floors = 0.0
	check(fx.command(PackedInt32Array([6026, 23, -32745, 12902, 20352, 15360, 0])), "6026 is ported")
	check(fx.tasks.size() == 1 and fx.tasks[0].slot == 23 and fx.tasks[0].to == 23, "the packs' call: bone 23 with itself")
	fx.step(place, _ground)
	fx.step(place, _ground)
	check(fx.smoke.is_empty() and fx.tasks.is_empty(), "the packs' call makes no smoke")
	fx.command(PackedInt32Array([6026, 14, 17, 12902, 20352, 15360]))                  # s 0.2, L 30: 1.125 x their size apart
	fx.step(place, _ground)
	check(fx.smoke.size() == FighterFx.TRAIL_MAX, "ten smokes at most: %d" % fx.smoke.size())
	var last := 6.0
	for sm in fx.smoke:
		check(sm.base >= 0.2 * 0.625 - 1e-4 and sm.base <= 0.2 * 1.375 + 1e-4, "6026 size: %f" % sm.base)
		check(sm.v.x == 0.0 and sm.v.z == 0.0 and sm.p.x == 0.0 and sm.p.z < last and sm.p.z >= 0.0, "a resting smoke from the second bone on: %s" % sm.p)
		check(sm.p.y > 0.09 and sm.p.y < 0.2, "over the floor: %f" % sm.p.y)
		last = sm.p.z
	near(fx.smoke[0].p.z, 5.0, "the first at the second set's bone")
	fx.step(place, _ground)
	check(fx.smoke.size() == FighterFx.TRAIL_MAX, "one frame of it")


var blade := Transform3D.IDENTITY             # the weapon slots' world matrix in the trail tests


func _blade(_s: int) -> Transform3D:
	return blade


## FUN_0011b098 / FUN_00216548 / FUN_002077f8 and the sampler rows of 0x43fd38 / 0x442998 / 0x440100.
func _trail_tables() -> void:
	var c := WeaponTrail.hsv(0.0, 0.8, 0.8, 1.0)
	check(c.is_equal_approx(Color(0.8, 0.16, 0.16, 1.0)), "hsv red, s 0.8, v 0.8: %s" % c)
	check(WeaponTrail.hsv(2.5, 1.0, 1.0, 3.0).is_equal_approx(Color(0.0, 1.0, 0.5, 2.0)), "sextant 2, alpha clamped to 2")
	check(WeaponTrail.hsv(4.0, 0.0, 0.5, 1.0).is_equal_approx(Color(0.5, 0.5, 0.5, 1.0)), "s 0: grey")
	var own := WeaponTrail.kind_colours(0, WeaponTrail.HUE_OWN, WeaponTrail.HUES[1])
	check((own[3] as Color).is_equal_approx(Color(0, 0, 0, 0)), "kind 0 tail centre: black, alpha 0")
	var white := WeaponTrail.kind_colours(0, WeaponTrail.WHITE, 3.0)
	check((white[0] as Color).is_equal_approx(Color(0.8, 0.8, 0.8, 1.0)), "hue 0xc1: white x v")
	var blue := WeaponTrail.kind_colours(0, 0x80, 0.0)
	check((blue[0] as Color).is_equal_approx(WeaponTrail.hsv(4.0, 0.8, 0.8, 1.0)), "hue 0x80 = 4 sextants")
	check(WeaponTrail.palette_of(WeaponTrail.PALETTE_OWN, 1) == 0 and WeaponTrail.palette_of(WeaponTrail.PALETTE_OWN, 3) == 6,
			"palette 0x400: the fighter's (Mitsurugi 0, Taki 6)")
	check(WeaponTrail.palette_of(0x20, 1) == 0xd and WeaponTrail.palette_of(5, 1) == 5, "palette codes")
	var sm := WeaponTrail.sampler_for(1, 0)
	check(sm != null and sm.matrix_slot == 23, "Mitsurugi slot 0: matrix slot 23")
	check(sm.tip_local.is_equal_approx(Vector3(0.95, 0.0, 0.072)) and sm.base_local.is_equal_approx(Vector3(0.079, 0.0, -0.037)),
			"Mitsurugi blade: tip / base vectors (row 1)")
	check(WeaponTrail.sampler_for(1, 9) == null and WeaponTrail.trail_sampler(1, 9) == null,
			"slot 9: the table has no row; without both flagged springs FUN_00218768 makes no sampler")
	var bs := WeaponTrail.trail_sampler(1, 9, [137, 90])
	check(bs.matrix_slot == 137 and bs.base_matrix_slot() == 90 and bs.tip_local == Vector3.ZERO and bs.base_local == Vector3.ZERO,
			"slot 9: the springs' index bytes as matrix slots, their origins (FUN_0020a370)")
	check(WeaponTrail.bone_springs([{bone = 90, flags = 1}, {bone = 100, flags = 2, weapon = true}, {bone = 137, flags = 2},
			{bone = 140, flags = 3}]) == [137, 90] and WeaponTrail.bone_springs([{bone = 149, flags = 5}]) == [-1, 149],
			"FUN_001cc0e8: the first CHAR spring with the bits (flags 5 has bit 1)")
	for res in WeaponTrail.TWO_MATRIX_RESOURCES:
		var iv0 := WeaponTrail.trail_sampler(res, 0)
		var iv9 := WeaponTrail.trail_sampler(res, 9)
		var iv3 := WeaponTrail.trail_sampler(res, 3)
		check(iv0.matrix_slot == 0x1f and iv0.base_matrix_slot() == 0x1d and iv0.tip_local.is_equal_approx(Vector3(0.2, 0, 0))
				and iv0.base_local.is_equal_approx(Vector3(-0.2, 0, 0)) and iv9.tip_local == iv0.tip_local
				and iv3.tip_local == (WeaponTrail.TRAIL_VECTORS[82][0] as Vector3) and iv3.matrix_slot == 0x1f,
				"resource 0x%x: tip through slot 0x1f, base through 0x1d; slot 9 on slot 0's row 81, slot 3 on row 82" % res)
		check(WeaponTrail.trail_sampler(res, 0x19).matrix_slot == 64 and WeaponTrail.sampler_for(res, 0).matrix_slot == 23,
				"the slots from 10 on as before; the sprite system's table lookup keeps the table's slot")
	var two := WeaponTrail.trail_sampler(0xb, 0)
	two.record(Transform3D(Basis.IDENTITY, Vector3(1, 0, 0)), Transform3D(Basis.IDENTITY, Vector3(0, 5, 0)))
	check(two.tips[two.head].is_equal_approx(Vector3(1.2, 0, 0)) and two.bases[two.head].is_equal_approx(Vector3(-0.2, 5, 0)),
			"two matrices: the tip through the first, the base through the second")
	sm.record(Transform3D(Basis.IDENTITY, Vector3(1, 0, 0)))
	sm.record(Transform3D(Basis.IDENTITY, Vector3(2, 0, 0)))
	check(sm.head == 14 and sm.tips[14].is_equal_approx(Vector3(2.95, 0.0, 0.072)) and sm.tips[15].x > 1.9,
			"the ring runs backwards, newest at head")


func _trail_splines() -> void:
	var b := WeaponTrail.bspline(PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3(1, 0, 0), Vector3(2, 0, 0),
			Vector3(2, 0, 0)]), 2, WeaponTrail.BSPLINE_STEPS)
	check(b.size() == 9 + 10 + 1, "2 segments: 9 + 10 points and the last control point: %d" % b.size())
	near(b[0].x, 1.0 / 6.0, "B-spline start (P0 + 4 P0 + P1) / 6")
	near(b[9].x, 1.0, "segment 1 starts at (P1 + 4 P2 + P3) / 6")
	near(b[18].x, 11.0 / 6.0, "last spline point")
	near(b[19].x, 2.0, "the control point after the last segment")
	var pts := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 2, 0), Vector3(2, 0, 1), Vector3(3, 1, 1)])
	var nat := WeaponTrail.natural_spline(pts, WeaponTrail.NATURAL_STEPS)
	check(nat.size() == 7 * 3 + 1, "natural: 7 points a segment and the last: %d" % nat.size())
	for i in 4:
		check(nat[7 * i].is_equal_approx(pts[i]), "natural spline through point %d: %s" % [i, nat[mini(7 * i, nat.size() - 1)]])
	var line := WeaponTrail.natural_spline(PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(2, 0, 0)]), 6)
	near(line[3].x, 3.0 / 7.0, "a straight line stays straight")
	var arc := WeaponTrail.arc_length(PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(1, 3, 0)]))
	check(arc[0] == 0.0 and absf(arc[1] - 0.25) < 1e-6 and absf(arc[2] - 1.0) < 1e-6, "arc length 0, 1/4, 1: %s" % arc)


## (1000, 0) of Mitsurugi's A / B: slot 0, to the motion end, 10 points, mode 1 -> kind 0, his hue / palette.
func _trail_command() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	check(fx.command(PackedInt32Array([1000, 0]), Vector3(6.0, 32.0, -1.0)), "1000 is ported")
	check(fx.trails.size() == 1 and fx.trail_slots.has(0) and fx.samplers.has(0), "a trail, its slot and its sampler")
	var tr: WeaponTrail = fx.trails[0]
	check(tr.kind == 0 and tr.points == WeaponTrail.POINTS and tr.n == 1 and tr.flags == 0, "kind 0, 10 points, n 1")
	near(tr.time, 26.0, "time 0x7fff: length - frame")
	near(tr.fade, WeaponTrail.FADE, "fade -1/14")
	check(tr.palette == 0 and (tr.colours[0] as Color).is_equal_approx(Color(0.8, 0.16, 0.16, 1.0)), "Mitsurugi: red, palette 0")
	check(fx.command(PackedInt32Array([1000, 0, 12, 20, 0, 0x40]), Vector3(6.0, 32.0, -1.0)) and fx.trails.size() == 1,
			"a second 1000 on the slot restarts the same trail")
	check(tr.points == WeaponTrail.POINTS_MAX and tr.time == 12.0, "points capped at 14, time a2")
	check((tr.colours[0] as Color).is_equal_approx(WeaponTrail.hsv(2.0, 0.8, 0.8, 1.0)), "hue a5 / 32")
	fx.command(PackedInt32Array([1024, 2]), Vector3(0.0, 10.0, -1.0))
	check(fx.trails.size() == 2 and (fx.trails[1] as WeaponTrail).flags & WeaponTrail.NATURAL, "1024: flags bit 0")
	var gate := _fx()
	gate.resource_id = 0
	check(gate.command(PackedInt32Array([1000, 1])) and gate.trails.is_empty(), "slot 1 needs 0x43a260[res] >= 2")
	var frozen := _fx()
	frozen.resource_id = 1
	frozen.command(PackedInt32Array([1000, 0, -32768 | 0x7fff]), Vector3(4.0, 40.0, 20.0))
	var fz: WeaponTrail = frozen.trails[0]
	check(fz.flags & WeaponTrail.FROZEN and absf(fz.time - 17.0) < 1e-6 and fz.fade == WeaponTrail.FADE_FROZEN,
			"time 0xffff: frozen, to the attack's end + 1, fade -1/24: %f" % fz.time)
	# a frozen ribbon keeps its curve in the world while the sampler writes its whole ring over, its sides turned to the camera of the
	# frame [C state: c_beam_1, c_tear_stain_0, tools/test_draw_records.py]
	fz.ribbon = true
	fz.width = 0.08
	var sm: WeaponTrail.Sampler = frozen.samplers[0]
	for i in 17:
		blade = Transform3D(Basis(Vector3.UP, 0.1 * i), Vector3(0, 1, 0))
		frozen.step(_blade, _ground)
	check(fz.time == 0.0 and fz.rim.size() > 0, "its time is over: %f, %d points" % [fz.time, fz.rim.size()])
	var curve := fz.rim.duplicate()
	var ring := sm.tips.duplicate()
	for i in WeaponTrail.RING + 1:
		blade = Transform3D(Basis.IDENTITY, Vector3(5, 1, 0.1 * i))
		frozen.step(_blade, _ground)
	check(fz.rim == curve and range(WeaponTrail.RING).all(func(i: int) -> bool: return sm.tips[i] != ring[i]),
			"17 frames on, the ring written over: the same curve")
	var seen: Array = [Transform3D(Basis.IDENTITY, Vector3(0, 1, 5)), Transform3D(Basis(Vector3.UP, 1.0), Vector3(4, 1, 3))].map(
			func(cam: Transform3D) -> PackedVector3Array: return fz.strip(cam)[0])
	var mid := 2 * (curve.size() / 2)
	check(((seen[0][mid] + seen[0][mid + 1]) * 0.5).is_equal_approx(curve[mid / 2]) and
			((seen[1][mid] + seen[1][mid + 1]) * 0.5).is_equal_approx(curve[mid / 2]) and seen[0][mid].distance_to(seen[1][mid]) > 1e-3,
			"its sides turn with the camera about the curve")


## The tasks run from the command's frame on [C capture: trail_attract4.json lists a sampler that has not run for a few milliseconds, not
## for a frame]: the sampler records last frame's matrix and this frame's, the trail grows one point a frame and has geometry from 3 points.
func _trail_frames() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	blade = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.step(_blade, _ground)
	fx.command(PackedInt32Array([1000, 0]), Vector3(6.0, 32.0, -1.0))
	var tr: WeaponTrail = fx.trails[0]
	var sm: WeaponTrail.Sampler = fx.samplers[0]
	check(sm.head == 0 and tr.n == 1 and tr.time == 26.0, "made by the command")
	blade = Transform3D(Basis(Vector3.UP, 0.2), Vector3(0, 1, 0))
	fx.step(_blade, _ground)
	check(sm.head == 14, "first run: two records")
	check(sm.tips[15].is_equal_approx(Vector3(0, 1, 0) + Vector3(0.95, 0, 0.072)),
			"the first record is last frame's matrix")
	check(tr.n == 2 and tr.rim.is_empty() and tr.time == 25.0, "n 2: no geometry yet")
	for k in 3:
		blade = Transform3D(Basis(Vector3.UP, 0.3 + 0.1 * k), Vector3(0, 1, 0))
		fx.step(_blade, _ground)
	check(tr.n == 5 and tr.rim.size() == 9 * 4 + 2 and tr.centre.size() == tr.rim.size(), "n 5: 38 rim / centre points")
	near(tr.arc[0], 0.0, "arc starts at 0")
	near(tr.arc[tr.arc.size() - 1], 1.0, "arc ends at 1")
	var tip := sm.tips[sm.head]
	check(tr.rim[0].distance_to(tip) < 0.1, "the rim starts at the newest tip")
	check(tr.centre[tr.centre.size() - 1].is_equal_approx(tr.rim[tr.rim.size() - 1]), "the band ends on the tip path")
	var st := tr.strip()
	check((st[0] as PackedVector3Array).size() == 2 * tr.rim.size(), "strip: two vertices a point")
	check((st[1] as PackedVector2Array)[0] == Vector2(0.5, 0.5) and (st[1] as PackedVector2Array)[1].is_equal_approx(Vector2(0.5, 0.0)),
			"UV: centre (0.5, 0.5), rim from the top")
	var c0: Color = tr.colours[0]
	check(((st[2] as PackedColorArray)[1] as Color).is_equal_approx(GsDepth.stored(c0)),
			"rim head colour c0, the GS's bytes")
	for k in 20:
		fx.step(_blade, _ground)
	check(tr.n == WeaponTrail.POINTS, "n stops at the point count")


## Trail slot 9 (Lizardman's tail): the sampler records the origins of matrix slots 137 / 90 (the springs' index bytes), its
## first run on last frame's matrices of both; with res://assets/fighter_0080.glb the springs and the bones they name.
func _trail_bones() -> void:
	var fx := _fx()
	fx.resource_id = 0x16
	fx.fighter_id = 14
	fx.trail_springs = [137, 90]
	var at := func(s: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(s, blade.origin.y, 0))
	blade = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.step(at, _ground)
	blade.origin.y = 2.0
	fx.step(at, _ground)
	check(fx.command(PackedInt32Array([1000, 9]), Vector3(6.0, 32.0, -1.0)) and fx.samplers.has(9), "1000 slot 9 makes its sampler")
	blade.origin.y = 3.0
	fx.step(at, _ground)
	var sm: WeaponTrail.Sampler = fx.samplers[9]
	check(sm.tips[sm.head] == Vector3(137, 3, 0) and sm.bases[sm.head] == Vector3(90, 3, 0) and sm.tips[15] == Vector3(137, 2, 0)
			and sm.bases[15] == Vector3(90, 2, 0), "tip slot 137, base slot 90; the first record last frame's (%s / %s)" % [sm.tips, sm.bases])
	var none := _fx()
	check(not none.command(PackedInt32Array([1000, 9])) and none.trails.is_empty(), "no flagged springs: no slot-9 trail")
	if not ResourceLoader.exists("res://assets/fighter_0080.glb"):
		print("skip: no res://assets/fighter_0080.glb")
		return
	var scene: Node = (load("res://assets/fighter_0080.glb") as PackedScene).instantiate()
	var root: Node = scene if scene.has_meta("extras") else scene.find_child("fighter", true, false)
	var ex: Dictionary = root.get_meta("extras", {})
	var idx: Array = ex.get("sc3_bone_index", [])
	check(WeaponTrail.bone_springs(ex.get("sc3_swing", {}).get("springs", [])) == [137, 90] and idx.size() > 135
			and idx[135] == "SHIPPO08__SWING" and idx[88] == "comaneci_l__SLERP_momo_l__I70_X0",
			"Lizardman 0080: SHIPPO10 / SHIPPO01 flag 2 / 1; slots 137 / 90 are the bones of index 135 / 88")
	scene.free()


## 1004: the slot is free, the trail drops 2 points a frame and fades, then ends.
func _trail_stop() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.command(PackedInt32Array([1000, 0]), Vector3(0.0, 40.0, -1.0))
	for k in 12:
		blade = Transform3D(Basis(Vector3.UP, 0.1 * k), Vector3.ZERO)
		fx.step(_blade, _ground)
	var tr: WeaponTrail = fx.trails[0]
	check(tr.n == 10, "grown")
	fx.command(PackedInt32Array([1004, 0]))
	check(not fx.trail_slots.has(0) and tr.time == 0.0, "1004 frees the slot and ends the time")
	fx.step(_blade, _ground)
	check(tr.n == 8 and absf(tr.alpha - (1.0 + WeaponTrail.FADE)) < 1e-6, "n - 2, alpha + fade")
	for k in 4:
		fx.step(_blade, _ground)
	check(fx.trails.is_empty(), "ended once n < 1")
	fx.command(PackedInt32Array([1000, 0]), Vector3(0.0, 3.0, -1.0))
	check(fx.trails.size() == 1 and fx.trail_slots.has(0), "a new trail on the free slot")
	for k in 4:
		fx.step(_blade, _ground)
	check(not fx.trail_slots.has(0), "time over: the slot is free")


## Modes: 6 = kind 3 (fire frames, white, half scale), 7 = kind 2; 2 / 3 (FUN_00217560) and >= 8 are not ported.
func _trail_modes() -> void:
	var fx := _fx()
	fx.resource_id = 1
	check(fx.command(PackedInt32Array([1000, 0, 32767, 14, 6, 255, 15872]), Vector3(0.0, 30.0, -1.0)), "mode 6")
	var tr: WeaponTrail = fx.trails[0]
	check(tr.kind == 3 and absf(tr.scale - 0.75) < 1e-6, "mode 6: kind 3, scale half(15872) / 2")
	check((tr.colours[0] as Color).is_equal_approx(Color(1, 1, 1, 1)), "mode 6: white")
	var sprites := {}
	for i in 8:
		sprites[17 + i] = ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	for k in 3:
		fx.step(_blade, _ground)
	check(tr.texture(sprites, {}) == sprites[17 + tr.shown_frame] and tr.shown_frame == 2, "fire frame %d" % tr.shown_frame)
	var pal := {14: [null, sprites[17]]}
	tr.kind = 0
	tr.palette = 1
	check(tr.texture(sprites, pal) == sprites[17], "kind 0: the palette variant")
	check(fx.command(PackedInt32Array([1000, 3, 32767, -1, 7]), Vector3(0.0, 30.0, -1.0)) and fx.trails[1].kind == 2, "mode 7")
	check(fx.command(PackedInt32Array([1000, 4, 32767, -1, 2])) and fx.trails[2].ribbon and fx.trails[2].kind == 1
			and absf(fx.trails[2].width - 0.04) < 1e-7, "mode 2: kind 1's ribbon, half width 0.04")
	check(fx.command(PackedInt32Array([1000, 4, 32767, -1, 8])) and fx.sprites.groups.size() == 1, "mode 8: the sprite system")
	var wide := _fx()
	wide.resource_id = 1
	check(wide.command(PackedInt32Array([1000, 0x14])) and wide.trails[0].ribbon and absf(wide.trails[0].width - 0.04) < 1e-7,
			"slot 0x14 at mode 0: mode 2's ribbon")
	var res23 := _fx()
	res23.resource_id = WeaponTrail.WIDE_RESOURCE
	check(res23.command(PackedInt32Array([1000, 0])) and absf(res23.trails[0].width - 0.08) < 1e-7,
			"resource 0x23 at mode 0: mode 2, half width 0.08")


## FUN_002178f8 / FUN_00217548 / FUN_00218768: the ribbon's widths, its sides and the special samplers.
func _ribbon_trail() -> void:
	near(WeaponTrail.ribbon_width(2, 0x19, true), 0.02, "mode 2 on an eye: 0.02 before resource 0x23's 0.08", 1e-9)
	near(WeaponTrail.ribbon_width(3, 0x1a, false), 0.005, "mode 3 on an eye", 1e-9)
	near(WeaponTrail.ribbon_width(3, 4, true), 0.024999999, "mode 3: 0.025, resource 0x23 aside", 1e-9)
	var eye := WeaponTrail.sampler_for(-1, 0x19)
	check(eye != null and eye.matrix_slot == 64 and eye.tip_local == Vector3(0, 0, 0.019999998)
			and eye.base_local == Vector3(0, 0, 0.009999999), "slot 0x19: eye_r's matrix slot 64, any resource")
	check(WeaponTrail.sampler_for(1, 0x1a).matrix_slot == 72 and WeaponTrail.sampler_for(1, 10).matrix_slot == 2, "slots 0x1a / 10")
	check(WeaponTrail.sampler_for(1, 27) == null, "no slot 27")
	var p := PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(3, 0, 0), Vector3(4, 0, 0)])
	var s := WeaponTrail.ribbon_sides(p, WeaponTrail.arc_length(p), 0.3)
	var half := [0.0, 0.3, 0.2, 0.1, 0.0]
	for i in 5:
		var a: Vector3 = s[0][i]
		var b: Vector3 = s[1][i]
		check(a.is_equal_approx(p[i] + Vector3(0, half[i], 0)) and b.is_equal_approx(p[i] - Vector3(0, half[i], 0)),
				"point %d: one lead point (arc < 0.1), up w / 1, down w / 3, A on the quarter turn's - side: %s %s" % [i, a, b])
	var tr := WeaponTrail.new()
	tr.ribbon = true
	tr.width = 0.3
	tr.rim = p
	tr.arc = WeaponTrail.arc_length(p)
	tr.colours = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
	var cam := Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(2, 0, 5))   # rolled a quarter turn about its view axis
	var st: Array = tr.strip(cam)
	var v: PackedVector3Array = st[0]
	var off := v[2] - p[1]
	check(v.size() == 10 and absf(off.length() - 0.3) < 1e-5 and absf(off.dot(Vector3.RIGHT)) < 1e-5
			and absf(off.z) < 1e-5 and (v[2] + v[3]).is_equal_approx(p[1] * 2.0),
			"the strip: B / A around each world point, 0.3 off across the curve in the view plane: %s" % off)


## The trails' ALPHA_2 (B03 0x439e50 + 8 a8): entry 0 = 0x48 (Cs As + Cd), entry 5 = 0x44 ((Cs - Cd) As + Cd) for Abyss's and
## Night Terror's mode 0, with As the vertex alpha (alpha x scale x fade, capped at 255 / 128), so a trail dims as it fades.
## Regression: the port read the table at 0x43a3d0 + 4 a8 (a UTF-16 string the decompiler named), drew every trail as
## Cs x 108 / 128 + Cd without its vertex alpha (a frozen trail hung at full brightness through its fade, then vanished) and
## left entry 5 undrawn (no trail for Night Terror's and Abyss's mode 0).  tests/render_trail.gd checks the pixels.
func _trail_alpha() -> void:
	check(WeaponTrail.ALPHA_REGS == [0x48, 0x42, 0x89, 0x09, 0x49, 0x44, 0x01, 0x54, 0x2a], "the ALPHA_2 table")
	check(WeaponTrail.blend_of(0x48) == [Vector2(0, 1), Vector2(1, 0)], "0x48: Cs As + Cd")
	check(WeaponTrail.blend_of(0x44) == [Vector2(0, 1), Vector2(1, -1)], "0x44: Cs As + Cd (1 - As)")
	check(WeaponTrail.blend_of(0x42) == [Vector2(0, -1), Vector2(1, 0)], "0x42: Cd - Cs As")
	check(WeaponTrail.blend_of(0x89) == [Vector2.ZERO, Vector2(0, 1)], "0x89: Cd As")
	check(WeaponTrail.blend_of(0x2a) == [Vector2(1, 0), Vector2.ZERO], "0x2a: Cs (FIX 0)")
	check(WeaponTrail.blend_of(0x8000000068) == [Vector2(1, 0), Vector2(1, 0)], "0x68 with FIX 0x80: Cs FIX / 128 + Cd")
	check(WeaponTrail.blend_of(0x54).is_empty(), "0x54: C = Ad, not ported")
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	check(fx.command(PackedInt32Array([1000, 0])) and (fx.trails[0] as WeaponTrail).alpha_reg == 0x48, "entry 0: 0x48")
	for id in WeaponTrail.ALPHA5_CHARS:
		var nt := _fx()
		nt.resource_id = id
		nt.fighter_id = id
		check(nt.command(PackedInt32Array([1000, 0])) and (nt.trails[0] as WeaponTrail).alpha_reg == 0x44,
				"fighter 0x%x, mode 0: entry 5's 0x44, a trail" % id)
		check(nt.command(PackedInt32Array([1000, 0, 32767, -1, 1])) and nt.trails.size() == 1
				and (nt.trails[0] as WeaponTrail).alpha_reg == 0x48, "fighter 0x%x, mode 1 on the slot: its restart takes entry 0" % id)
	var tr := WeaponTrail.new()
	tr.rim = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT])
	tr.centre = PackedVector3Array([Vector3.DOWN, Vector3(1, -1, 0)])
	tr.arc = PackedFloat32Array([0.0, 1.0])
	tr.colours = WeaponTrail.kind_colours(0, WeaponTrail.HUE_OWN, 3.0)
	tr.shown_alpha = 0.25
	var col: PackedColorArray = tr.strip()[2]
	check(col[1].a8 == 32, "the head rim's alpha 1 x the fade 0.25 (%d)" % col[1].a8)
	check(col[0].a8 == 28, "the head centre's 0.9 (%d)" % col[0].a8)
	check(col[3].a8 == 12, "the tail rim's 0.4 (%d)" % col[3].a8)
	check(col[1].r == GsDepth.stored(tr.colours[0]).r, "the colour not scaled by the alpha (FUN_00218558)")
	tr.scale = 100.0                                   # mode 3's half 0x5640
	col = tr.strip()[2]
	check(col[1].a8 == 255, "x 100: at most 255")
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "":
		print("trail ALPHA table check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	for e in WeaponTrail.ALPHA_REGS.size():
		check(img.decode_u64(TRAIL_ALPHA_AT + 8 * e - B03_BASE) == WeaponTrail.ALPHA_REGS[e], "B03 0x%x entry %d" % [TRAIL_ALPHA_AT, e])


const TRAIL_ALPHA_AT := 0x439e50           # B03: the u64 FUN_002161a0 loads (lui 0x44, ld -0x61b0 + 8 a8)


## The fighters' effects go out after the stage: the viewer gives the stage's blended nodes a sorting offset of a node index each
## (BoutViewer.DRAW_ORDER_STEP) and Godot sorts the transparent pass by priority first, then by that offset, so an effect on the
## default priority 0 and offset 0 was drawn before every such layer and the sky planes, water and glow layers covered it (the
## game draws its effects after the stage and only tests them against its depth).  The weapon trail's strip, the billboards of the
## sprite system / the inhale / the floor dust (StageFx.billboards), the sprite system's quads (streaks, ribbons, quads, bursts)
## and the weapon glare's meshes all take StageFx.EFFECT_PRIORITY.
func _effect_draw_order() -> void:
	var late := StageFx.EFFECT_PRIORITY
	check(late > 0, "the effects' priority is above the stage's 0")
	var host := Node3D.new()
	var tex := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var tr := WeaponTrail.new()
	tr.draw(host, {}, {})
	_priority(tr.mesh, late, "the weapon trail's strip")
	_priority(StageFx.new({}).billboards(host, tex, 2, false), late, "the sprite system's billboards (add)")
	_priority(StageFx.new({}).billboards(host, tex, 2, true), late, "the floor dust's billboards (mix)")
	var sp := FighterSprites.new()
	var g := FighterSprites.Group.new()
	sp._quads_mesh(g, host, tex)
	_priority(g.quads, late, "the sprite system's quads (streaks, ribbons, quads, bursts)")
	check((g.quads.material_override as ShaderMaterial).get_shader_parameter("bias") == 0.0, "a ribbon / quad group: no w bias")
	var gs := FighterSprites.Group.new()
	gs.streak = true
	gs.streak_bias = -FighterSprites.STREAK_BIAS
	sp._quads_mesh(gs, host, tex)
	var sm := gs.quads.material_override as ShaderMaterial
	check(sm.get_shader_parameter("bias") == -FighterSprites.STREAK_BIAS and sm.shader.code.contains("gs_at_depth(")
			and not sm.shader.code.contains(GsDepth.TOKEN), "a streak group: its w bias through GsDepth's position")
	var bb := StageFx.new({}).billboards(host, tex, 2, false)
	check((bb.material_override as ShaderMaterial).shader.code.contains("gs_scaled_w(-c.z, z_scale)"),
			"the billboards' depth: the centre's w scaled by z_scale")
	# FUN_00110d30 / FUN_001167e0: a float colour's alpha x w below w = 1 (regression: not ported, state 798's packet 56 where
	# the records give 59.7); draw type 3 (FUN_00112028, the inhale) has none
	var bm := bb.material_override as ShaderMaterial
	check(bm.get_shader_parameter("near_fade") == true and bm.shader.code.contains("fade = near_fade ? min(-c.z / 1.0, 1.0) : 1.0;")
			and bm.shader.code.contains("vec4(COLOR.rgb, COLOR.a * fade)"), "the billboards' near fade: alpha x w below w = 1")
	var ih := StageFx.new({}).billboards(host, tex, 2, false, Vector2.ONE, false, false)
	check((ih.material_override as ShaderMaterial).get_shader_parameter("near_fade") == false, "draw type 3: no near fade")
	_priority(WeaponGlare._mesh(host, tex, WeaponGlare.STRIP_BIAS, false), late, "the weapon glare's mesh")
	host.free()


# FUN_0010d868: the ordering table's buckets min(key x 0.12, 1) x 8168 upward, the last emitted first within a bucket, keys
# outside 0 .. 12.5 dropped (the sorted sprites' draw order, F_SORT)
func _sort_order() -> void:
	var o := FighterSprites.sort_order(PackedFloat32Array([1.0, 2.0, 1.0, 13.0, -1.0, 0.5]))
	check(o == PackedInt32Array([5, 2, 0, 1]), "sort_order: by bucket, the later of a bucket first, 13 / -1 dropped (%s)" % o)
	o = FighterSprites.sort_order(PackedFloat32Array([9.0, 12.5, 8.4]))
	check(o == PackedInt32Array([2, 1, 0]), "sort_order: every key from 8.34 in the last bucket, 12.5 kept (%s)" % o)
	o = FighterSprites.sort_order(PackedFloat32Array([1.0001, 1.0]))
	check(o == PackedInt32Array([1, 0]), "sort_order: keys in one bucket (980) keep the reversed emission order (%s)" % o)
	check(FighterSprites.sort_order(PackedFloat32Array()).is_empty(), "sort_order: no sprites")


func _priority(mi: GeometryInstance3D, want: int, what: String) -> void:
	var mat := mi.material_override as ShaderMaterial if mi else null
	check(mat != null and mat.render_priority == want, "%s draws after the stage's materials (priority %d): %d" % [what, want,
			mat.render_priority if mat else -1])


## FUN_0020b388: clamp (the rate stops at a bound), wrap and bounce in [min, max]; a zero step changes nothing.
func _sprite_channels() -> void:
	var r := FighterSprites.channel_step(100.0, -12.5, 100.0, 0.0, false, false, 1.0)
	check(r.is_equal_approx(Vector2(87.5, -12.5)), "clamp: a step down")
	r = FighterSprites.channel_step(5.0, -12.5, 100.0, 0.0, false, false, 1.0)
	check(r == Vector2(0.0, 0.0), "clamp at the low bound, rate 0")
	r = FighterSprites.channel_step(0.99, 0.0357, 0.0, 0.9999, true, false, 1.0)
	near(r.x, 0.0258, "wrap past the top")
	near(r.y, 0.0357, "wrap keeps the rate")
	r = FighterSprites.channel_step(0.9, 0.2, 0.0, 1.0, false, true, 1.0)
	check(r.is_equal_approx(Vector2(0.9, -0.2)), "bounce off the top")
	check(FighterSprites.channel_step(0.3, 0.0, 0.0, 1.0, false, false, 1.0) == Vector2(0.3, 0.0), "rate 0: unchanged")


## FUN_002076b8 / FUN_0011aed0 with 0x43f5d0 = (s 0.78, v 1.5, a 2): rgb clamped to 1.
func _sprite_colours() -> void:
	check(FighterSprites.colour_of(8, 1).is_equal_approx(Color(1.0, 0.6225, 0.33, 2.0)), "code 8: 0.25 sextant")
	check(FighterSprites.colour_of(64, 1).is_equal_approx(Color(0.33, 1.0, 0.33, 2.0)), "code 64: green")
	check(FighterSprites.colour_of(0xc0, 1).is_equal_approx(Color(1, 1, 1, 2)), "0xc0: white")
	check(FighterSprites.colour_of(0xc1, 1).is_equal_approx(Color(1, 1, 1, 2)), "0xc1: white")
	check(FighterSprites.colour_of(0xff, 6).is_equal_approx(FighterSprites.colour_of(int(5.75 / FighterSprites.HUE_STEP), 1)),
			"0xff: the fighter's hue (Taki 5.75)")


## 1020 (case 0x3fc): kind -> class, count x scale (at least 4) x bones, time, colour and size; 6 / 7 arguments only.
func _sprite_command() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	check(fx.command(PackedInt32Array([1020, 0, 15360, -1, 3, 23]), Vector3(6.0, 32.0, -1.0)), "1020 kind 0 is ported")
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 39 and g.limit == 48 and g.slots == [23] and g.flags == 0x1001049, "class 39, 48 particles on slot 23")
	near(g.time, 26.0, "time -1: length - frame")
	check(g.colour.is_equal_approx(Color(1.0, 0.6225, 0.33, 2.0)), "the kind's colour 8")
	fx.command(PackedInt32Array([1020, 10, 15360, 20, 0, 23, 64]))
	g = fx.sprites.groups[1]
	check(g.cls == 46 and g.time == 20.0 and g.colour.is_equal_approx(Color(0.33, 1.0, 0.33, 2.0)), "kind 10, colour a6 64")
	fx.command(PackedInt32Array([1020, 8, 15360, 30, 0, 23]))
	check((fx.sprites.groups[2] as FighterSprites.Group).colour.is_equal_approx(Color(1, 1, 1, 1.4)), "kind 8: alpha x 0.7")
	fx.command(PackedInt32Array([1020, 0, 14336, 32, 0, 96]))
	g = fx.sprites.groups[3]
	check(g.limit == 48 and g.slots == [17, 21], "scale 0.5: 24 a bone, two bones")
	fx.command(PackedInt32Array([1020, 0, 0, 32, 0, 23]))
	check((fx.sprites.groups[4] as FighterSprites.Group).limit == 4, "scale 0: at least 4")
	check(fx.command(PackedInt32Array([1020, 14, 15360, 385, 0, 12, 144])), "kind 14 (emitter FUN_00208c50)")
	g = fx.sprites.groups[5]
	check(g.cls == 0x1b and g.ribbon and g.limit == 16 and g.slots == [12] and g.flags == 0x100c009 and g.weights == 0,
			"kind 14: ribbons of class 0x1b, 16 on slot 12, the knots-only B-spline")
	check(FighterSprites.mixes(FighterSprites.DESCS[0x43def0]) and not FighterSprites.mixes(FighterSprites.DESCS[0x43df40]),
			"sprite 0x24 mixes (ALPHA 0x44), sprite 26 adds (0x48)")
	check(not fx.command(PackedInt32Array([1020, 0, 15360, -1, 3])), "5 arguments: nothing")
	check(fx.sprites.groups.size() == 6, "six groups")


## A still blade: one particle a frame (it moved less than 0.2 m), between 10 and 50 % from the tip toward the base, pushed
## 0.064 .. 0.08 m out; the group runs from the command's frame on.
func _sprite_spawn() -> void:
	var fx := _fx()
	fx.resource_id = 1
	blade = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.command(PackedInt32Array([1020, 0, 15360, 10, 3, 23]))
	var g: FighterSprites.Group = fx.sprites.groups[0]
	fx.step(_blade, _ground)
	check(g.particles.size() == 1, "one particle: the blade stands still")
	var p: FighterSprites.Particle = g.particles[0]
	var tip := Vector3(0.95, 1.0, 0.072)
	var base := Vector3(0.079, 1.0, -0.037)
	var a := tip.lerp(base, 0.1)
	var b := tip.lerp(base, 0.5)
	var q := Geometry3D.get_closest_point_to_segment(p.pos, a, b)
	check(p.pos.distance_to(q) <= 0.0801, "near the blade's outer half (%f)" % p.pos.distance_to(q))
	check(p.half >= 0.12 and p.half <= 0.24 and absf(p.depth - 1.0999999) < 1e-6, "half size 0.12 + 0.12 r, depth 1.1")
	check(p.vel == Vector3.ZERO, "no start velocity")
	var s := -1.0 / p.ch[1]
	check(s >= 0.08 - 1e-6 and s <= 0.22 + 1e-6 and p.ch[0] == 100.0, "life 100 at -1 / s, s = 0.08 + 0.14 r")
	check(p.ch[8] >= 0.0 and p.ch[8] < 1.0 and p.ch[9] == 0.0, "turn: a random phase")
	check(p.variant >= 0 and p.variant < 6 and p.flip >= 0 and p.flip < 4, "variant of 6, random flips")
	var y0 := p.pos.y
	var x0 := p.pos.x
	fx.step(_blade, _ground)
	check(p.pos.y - y0 >= 0.012 - 1e-6 and p.pos.y - y0 <= 0.02 + 1e-6 and p.pos.x == x0, "it rises 0.02 x (0.6 .. 1)")
	check(g.particles.size() == 2 and g.particles[1] == p, "newest first")


## Channel 0 runs out after ceil(100 s) frames; the cell walks the variant's frames with channel 5; the group ends after its
## time and goes once its particles have.
func _sprite_life() -> void:
	var fx := _fx()
	fx.resource_id = 1
	blade = Transform3D.IDENTITY
	fx.command(PackedInt32Array([1020, 0, 15360, 10, 3, 23]))
	fx.step(_blade, _ground)
	var g: FighterSprites.Group = fx.sprites.groups[0]
	var p: FighterSprites.Particle = g.particles[0]
	var s := -1.0 / p.ch[1]
	var frames := 0
	var cells_ok := true
	while p in g.particles and frames < 40:
		fx.step(_blade, _ground)
		frames += 1
		if p in g.particles:
			var v: Array = FighterSprites.DESCS[0x43df40].variants[p.variant]
			var want := int(v[0]) + int(float(v[1]) * minf(0.01 * frames / s, 0.9999))
			cells_ok = cells_ok and absi(int(fx.sprites.sprite(g, p)[3]) - want) <= 1
	check(absi(frames - ceili(100.0 * s)) <= 1, "dead after %d frames (100 s = %f)" % [frames, 100.0 * s])
	check(cells_ok, "cell = base + frames x channel 5")
	check(not g.emitting and g.emitted == 10, "time 10: ten frames of one particle")
	for k in 30:
		fx.step(_blade, _ground)
	check(fx.sprites.groups.is_empty(), "the group goes with its last particle")


## A moving blade: 4 particles a frame, spread between this and last frame's place; the pool holds at most 48.
func _sprite_moving() -> void:
	var fx := _fx()
	fx.resource_id = 1
	blade = Transform3D.IDENTITY
	fx.step(_blade, _ground)
	fx.command(PackedInt32Array([1020, 0, 15360, 60, 3, 23]))
	blade = Transform3D(Basis(Vector3.UP, 1.2), Vector3.ZERO)
	fx.step(_blade, _ground)
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.particles.size() == 4, "4 particles: the blade moved")
	var most := 0
	for k in 40:
		blade = Transform3D(Basis(Vector3.UP, 1.2 * (k + 2)), Vector3.ZERO)
		fx.step(_blade, _ground)
		most = maxi(most, g.particles.size())
	check(most == 48, "the pool caps at 48 (%d)" % most)


## Regression: FUN_0020e978's slow-point test compares the SQUARED move (FUN_00103158) with 0.2, so a point that moved 0.3 m
## (0.09) still spawns one particle; 0.5 m (0.25) spawns the frame's four.
func _sprite_slow() -> void:
	for mv in [[0.3, 1], [0.5, 4]]:
		var fx := _fx()
		fx.resource_id = 1
		blade = Transform3D.IDENTITY
		fx.step(_blade, _ground)
		fx.command(PackedInt32Array([1020, 0, 15360, 60, 3, 23]))
		blade = Transform3D(Basis.IDENTITY, Vector3(float(mv[0]), 0, 0))
		fx.step(_blade, _ground)
		var g: FighterSprites.Group = fx.sprites.groups[0]
		check(g.particles.size() == int(mv[1]), "moved %.1f m: %d particles (%d)" % [mv[0], mv[1], g.particles.size()])


## 1025 (case 0x401): bone set a4, time a5, flags 0x40000: the point no higher than the floor.
func _sprite_floor() -> void:
	var fx := _fx()
	fx.resource_id = 1
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 2, 0))
	floors = 0.5
	check(fx.command(PackedInt32Array([1025, 8, 14848, 0, 20, 10])), "1025 kind 8")
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 43 and g.slots == [20] and g.time == 10.0 and g.limit == 36, "class 43 on slot 20, 48 x 0.75")
	check(g.flags & FighterSprites.F_FLOOR and g.flags & FighterSprites.F_FLOOR_COLOUR, "flags 0x40000 | 0x4000000")
	fx.step(_slot, _ground)
	check(g.particles.size() == 1 and (g.particles[0] as FighterSprites.Particle).pos.y <= 0.5 + 0.0801, "on the floor")
	foot = Transform3D.IDENTITY
	floors = 0.0


## Trail modes >= 8 (FUN_00217de0): kind mode - 8 on the slot's set 0x442ed8, time a2 & 0x7fff, colour a5.
func _sprite_trail() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	check(fx.command(PackedInt32Array([1000, 0, 32767, -1, 8]), Vector3(0.0, 30.0, -1.0)), "mode 8")
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 39 and g.slots == [23] and g.time == 30.0, "kind 0 on set 23, to the motion's end")
	check(g.colour.is_equal_approx(Color(1.0, 0.33, 0.33, 2.0)), "hue 0xff: Mitsurugi's 0")
	fx.command(PackedInt32Array([1000, 9, 12, -1, 9, 0xc1]))
	g = fx.sprites.groups[1]
	check(g.cls == 40 and g.slots == [14] and g.time == 12.0 and g.colour.is_equal_approx(Color(1, 1, 1, 2)),
			"mode 9 on slot 9: kind 1 on set 14, the kind's colour 0xc0")
	check(fx.trails.is_empty(), "no trail")


## 1006 (FUN_00213868): style -> class, alpha factor and colour; one streak a bone; the emitter's flags and scale.
func _streak_command() -> void:
	var fx := _fx()
	fx.fighter_id = 1
	check(fx.command(PackedInt32Array([1006, 2, 30, 0, 0])), "1006 is ported")
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 0x12 and g.streak and g.limit == 1 and g.slots == [2] and g.time == 30.0 and g.flags == 0x3001025,
			"style 0: class 0x12, one streak on slot 2 for 30 frames")
	check(g.colour.is_equal_approx(Color(1.0, 0.33, 0.33, 2.0)) and g.streak_scale == 1.0, "colour code 0, scale 1")
	check(g.streak_bias == FighterSprites.STREAK_BIAS, "FUN_00207f80: the record's w bias +0x28 = 0.5")
	fx.command(PackedInt32Array([1006, 96, 20, 1]))
	g = fx.sprites.groups[1]
	check(g.cls == 0x13 and g.limit == 2 and g.slots == [17, 21], "style 1: class 0x13, both ankles")
	check(g.colour.is_equal_approx(Color(0.33, 1.0, 0.33, 1.5999999)), "4 arguments: the style's colour 0x40, alpha x 0.8")
	fx.command(PackedInt32Array([1006, 14, 30, 2, 0xc1, 1]))
	g = fx.sprites.groups[2]
	check(g.cls == 0x32 and g.colour.is_equal_approx(Color(1.0, 0.33, 1.0, 2.0)), "style 2: class 0x32, colour 0xa0")
	near(g.streak_scale, 1.4, "flags bit 0: x 1.4")
	check(g.streak_bias == -FighterSprites.STREAK_BIAS, "flags bit 0: the bias -0.5 (behind)")
	fx.command(PackedInt32Array([1006, 14, 30, 0, 0, 0, 14336]))
	near((fx.sprites.groups[3] as FighterSprites.Group).streak_scale, 0.5, "a6 = half 0.5")
	check(not fx.command(PackedInt32Array([1006, 2, 30, 3, 0])), "style 3: nothing")
	check(not fx.command(PackedInt32Array([1006, 2, 30])), "3 arguments: nothing")
	check(not fx.command(PackedInt32Array([1006, 0x8017, 30, 0, 0])), "a bit-0x8000 set: not ported")
	check(fx.sprites.groups.size() == 4, "four groups")


## One particle a frame round the set; each takes its bone's vector pair and width from the frame after its spawn; alpha 4 ->
## 0 over the time, clamped to 1; the cell walks 16 cells in 28 frames; the particles live `time` frames after their spawn.
func _streak_frames() -> void:
	var fx := _fx()
	fx.fighter_id = 1
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.command(PackedInt32Array([1006, 96, 10, 0, 0]))
	var g: FighterSprites.Group = fx.sprites.groups[0]
	fx.step(_slot, _ground)
	check(g.particles.size() == 1 and (g.particles[0] as FighterSprites.Particle).slot == 17 and g.emitting,
			"the first bone's streak")
	var p: FighterSprites.Particle = g.particles[0]
	check(p.born and p.width == 0.0, "set up, not drawn on its first frame")
	fx.step(_slot, _ground)
	check(g.particles.size() == 2 and (g.particles[0] as FighterSprites.Particle).slot == 21 and not g.emitting,
			"the second bone, then the group ends")
	check(p.a.is_equal_approx(Vector3(0.04, 0.68, 0.0)) and p.b.is_equal_approx(Vector3(0.02, 1.16, 0.0)),
			"P1 = M v1, P0 = M v0 of slot 17")
	near(p.width, 0.13999999 * 0.95, "width 0.14 x 0x439720[1]")
	var s := fx.sprites.sprite(g, p)
	check(s[3] == 0 and is_equal_approx(s[4], 2.0), "cell 0, alpha min(3.6, 1) x 2")
	fx.step(_slot, _ground)
	check(int(fx.sprites.sprite(g, p)[3]) == 1, "cell 1 after two frames")
	for i in 7:
		fx.step(_slot, _ground)
	check(g.particles.has(p), "alive 9 frames after its spawn")
	near(float(fx.sprites.sprite(g, p)[4]), 0.8, "alpha 0.4 x 2", 1e-4)
	fx.step(_slot, _ground)
	check(not g.particles.has(p) and g.particles.size() == 1, "gone after 10")
	fx.step(_slot, _ground)
	check(fx.sprites.groups.is_empty(), "the group goes with its particles")
	foot = Transform3D.IDENTITY


## FUN_00208428 in the camera frame (camera at z = 5 looking along -z: the engine's x left / z forward is Godot's -x / -z).
func _streak_quad() -> void:
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	var q := FighterSprites.streak_quad(cam, Vector3(0, 1, 0), Vector3(0, 0, 0), 0.1)
	check(q.size() == 4, "four corners")
	check(q[0].is_equal_approx(Vector3(0.1, -0.04, 0)) and q[1].is_equal_approx(Vector3(-0.1, -0.04, 0)),
			"P1 end moved out by 0.4 w; n = axis x -z, corner 0 on the screen's right (the engine's -x)")
	check(q[2].is_equal_approx(Vector3(0.1, 1.04, 0)) and q[3].is_equal_approx(Vector3(-0.1, 1.04, 0)), "P0 end")
	q = FighterSprites.streak_quad(cam, Vector3(0.05, 0, -1), Vector3(0, 0, 0), 0.1)
	check(q.size() == 4 and is_equal_approx(q[0].z, q[3].z) and is_equal_approx(q[2].y - q[0].y, 0.2),
			"end-on: the middle's depth, 2 w tall")
	check(is_equal_approx(q[0].x - q[1].x, 0.2) and is_equal_approx(q[0].y, q[1].y), "end-on: horizontal width 2 w")
	check(FighterSprites.streak_quad(cam, Vector3.ONE, Vector3.ONE, 0.1).is_empty(), "no length: no quad")


## 1010 (FUN_0020fce0) sets the follow point; 1018 (case 0x3fa) starts class 9 on it (set 0x5a: one empty bone, 8
## particles, 8 frames, colour 0x80) or on a1's set; without a 1010 point nothing; kinds 15 / 16 of 1020.
func _ribbon_command() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	check(not fx.command(PackedInt32Array([1018])), "1018 before any 1010: nothing")
	check(fx.command(PackedInt32Array([1010, 9, 1])), "1010 (9, 1)")
	var f := fx.sprites.follow
	check(f != null and f.slot == 9 and f.vec == null and f.live, "slot 9's origin, every frame")
	check(fx.command(PackedInt32Array([1018])), "1018 is ported")
	check((fx.sprites.groups[0] as FighterSprites.Group).cls == 23, "FUN_00212088's flash first")
	var g: FighterSprites.Group = fx.sprites.groups[1]
	check(g.cls == 9 and g.ribbon and g.target == f and g.slots == [-1] and g.limit == 8 and g.time == 8.0,
			"class 9 on the 1010 point, 8 particles, 8 frames")
	check(g.flags == 0x100c009 and g.weights == 0, "follow, jitter, timed; the knots-only B-spline")
	check(g.colour.is_equal_approx(FighterSprites.colour_of(0x80, 1)) and is_equal_approx(g.colour.a, 2.0), "colour 0x80")
	check(fx.command(PackedInt32Array([1018, 23])), "1018 on set 23")
	var fl: FighterSprites.Group = fx.sprites.groups[2]
	check(fl.cls == 23 and fl.target == null and fl.source and fl.source.slot == 23, "the flash at slot 23's origin")
	g = fx.sprites.groups[3]
	check(g.target == null and g.slots == [23], "a1's set: the bone, no target")
	check(not fx.command(PackedInt32Array([1018, 23, 0])), "3 arguments: nothing")
	check(fx.command(PackedInt32Array([1010, 89])), "1010 (89)")
	check(fx.sprites.follow.slot == 0 and not fx.sprites.follow.live, "set 0x59 -> slot 0 (FUN_0020d340), once")
	check(fx.command(PackedInt32Array([1010, 0x8017])), "1010 on weapon bone 23")
	var sm := WeaponTrail.sampler_for(1, 0)
	check(fx.sprites.follow.slot == sm.matrix_slot and fx.sprites.follow.vec == sm.tip_local, "M v0: the blade's tip")
	check(fx.command(PackedInt32Array([1020, 15, 15360, 30, 0, 12])), "kind 15")
	g = fx.sprites.groups[4]
	check(g.cls == 0x1c and g.weights == 2 and g.flags == 0x1018009, "class 0x1c, 3 points a segment, fine jitter")
	check(fx.command(PackedInt32Array([1020, 16, 15360, 30, 0, 12])), "kind 16")
	check((fx.sprites.groups[5] as FighterSprites.Group).cls == 0x3b, "class 0x3b")
	check(fx.sprites.start_class(39, 10.0, 1.0, 4, [23], 0, FighterSprites.F_FOLLOW, 1) == null,
			"flags 0x8000 on a default class: not ported")
	fx.sprites.clear()
	check(fx.sprites.follow == null, "FUN_0020fcd0 with the reset")


## The 1010 point follows the slot every frame; 1018's particles spawn 2.56 .. 5.12 m from it (template 0x43d9e0: nearly
## straight up), their whole ring there; each frame the head steps down and ring[new] = lerp(ring[old], point, channel 2),
## then ring[old] jitters by up to 0.16 a axis; a frozen 1010 keeps the command frame's point.
func _ribbon_follow() -> void:
	var fx := _fx()
	fx.resource_id = 1
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.command(PackedInt32Array([1010, 9, 1]))
	fx.command(PackedInt32Array([1018]))
	var g: FighterSprites.Group = fx.sprites.groups[1]
	fx.step(_slot, _ground)
	check(g.particles.size() == 3 and fx.sprites.follow.point == Vector3(0, 1, 0), "the command's frame: rate 3 x emission 1 at the point")
	var p: FighterSprites.Particle = g.particles[0]
	var r := p.pos.distance_to(Vector3(0, 1, 0))
	check(r >= 2.5599 and r <= 5.1201, "2.56 .. 5.12 m from the point (%f)" % r)
	check(p.ring.size() == 16 and p.ring.count(p.pos) == 16 and p.born, "the whole ring at the spawn")
	check(p.half >= 0.0799 and p.half <= 0.1601, "half size 0.08 + 0.08 r")
	var spawn := p.pos
	var h := g.head
	foot = Transform3D(Basis.IDENTITY, Vector3(1, 1, 0))
	fx.step(_slot, _ground)
	check(fx.sprites.follow.point == Vector3(1, 1, 0), "the live point follows the slot")
	check(g.head == (h - 1) & 15, "the head steps down")
	var t := p.ch[2 * FighterSprites.CH_FOLLOW]
	check(t > 0.0 and t < 0.2 and not p.born, "channel 2 rises from 0")
	check(p.ring[g.head].is_equal_approx(spawn.lerp(Vector3(1, 1, 0), t)), "ring[new] = lerp(ring[old], point, ch2)")
	var j := p.ring[h] - spawn
	check(j != Vector3.ZERO and absf(j.x) <= 0.16 and absf(j.y) <= 0.16 and absf(j.z) <= 0.16, "ring[old] jittered")
	check(g.particles.size() == 6, "three more")
	for k in 8:
		fx.step(_slot, _ground)
	check(not g.emitting and g.emitted == 8, "8 frames, at most 8 particles")
	var fx2 := _fx()
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 2, 0))
	fx2.step(_slot, _ground)
	fx2.command(PackedInt32Array([1010, 9]))
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 3, 0))
	fx2.step(_slot, _ground)
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 4, 0))
	fx2.step(_slot, _ground)
	check(fx2.sprites.follow.point == Vector3(0, 2, 0), "frozen: the matrices of the command's frame")
	foot = Transform3D.IDENTITY


## The game's 1010 point is one for both fighters (DAT_0043f1f4), and a point's task runs as long as something uses it: an
## effect light goes on after its point when the next 1010 comes.  Regression: the port had a point a side, and stepped the
## last one alone, so the light stood still from the next 1010 on.
func _last_point() -> void:
	var a := _fx()
	var b := FighterFx.new({}, -1, 1)
	b.join(a)
	var far := func(_s: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(9, 1, 0))
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	a.command(PackedInt32Array([1010, 9, 1]))
	var first := a.sprites.follow
	check(b.sprites.follow == first, "P1's point is P2's too")
	b.command(PackedInt32Array([1010, 9, 1]))
	check(a.sprites.follow == b.sprites.follow and a.sprites.follow != first, "P2's 1010 takes P1's place")
	a.command(PackedInt32Array([1018]))
	a.step_points(_slot)
	b.step_points(far)
	a.step(_slot, _ground)
	b.step(far, _ground)
	var tgt: FighterSprites.Follow = (a.sprites.groups[1] as FighterSprites.Group).target
	check(tgt == b.sprites.follow and tgt.point == Vector3(9, 1, 0), "P1's 1018 runs on P2's point, on P2's matrices (%s)" % tgt.point)
	foot = Transform3D(Basis.IDENTITY, Vector3(2, 1, 0))
	a.step(_slot, _ground)
	check(first.point == Vector3(2, 1, 0), "the first point, still held here, follows on (%s)" % first.point)
	check(a.sprites.points.size() == 1, "one task of P1's")
	first = null
	a.step(_slot, _ground)
	check(a.sprites.points.is_empty(), "nothing holds it: its task ends")
	b.clear_side()
	check(a.sprites.follow == null, "either side's 1031 clears it")
	foot = Transform3D.IDENTITY


## Without flags 0x8000 (class 0x3b) ring[new] = ring[old] + (v + F), v x= 0.985; flags 0x400000 stop the head at slot 1
## and set 0x2000: from then on ring[0] = ring[1] + F.
func _ribbon_ring() -> void:
	var sp := FighterSprites.new(3)
	var now := func(_s: int) -> Transform3D: return Transform3D.IDENTITY
	var vec := func(s: int) -> Array: return [s, Vector3(0.1, 0, 0), Vector3(-0.1, 0, 0), 0.1]
	var gnd := func(_x: float, _z: float) -> Vector2: return Vector2(-1, -1)
	var g := sp.start_class(0x3b, 30.0, 1.0, 4, [5], 0x80, FighterSprites.F_HOLD, 1)
	check(g != null and g.ribbon and g.flags & FighterSprites.F_HOLD, "class 0x3b with flags 0x400000")
	sp.step(now, now, gnd, vec)
	sp.step(now, now, gnd, vec)
	var p: FighterSprites.Particle = g.particles[0]
	var v := p.vel
	var prev := p.ring[g.head]
	sp.step(now, now, gnd, vec)
	var d := p.ring[g.head] - prev - v
	check(absf(d.x) < 1e-6 and absf(d.z) < 1e-6 and d.y <= -0.0899 and d.y >= -0.1501, "v + F, F = (0, -0.15, 0) x 0.6 .. 1")
	check(p.vel.is_equal_approx(v * 0.98499995), "drag 0.985")
	while g.head != 1:
		sp.step(now, now, gnd, vec)
	check(g.flags & FighterSprites.F_STILL == 0, "running until slot 1")
	sp.step(now, now, gnd, vec)
	check(g.head == 1 and g.flags & FighterSprites.F_STILL, "the head stays at 1, flags 0x2000")
	var ones := {}
	for q: FighterSprites.Particle in g.particles:
		ones[q] = q.ring[1]
	sp.step(now, now, gnd, vec)
	var still := 0
	for q: FighterSprites.Particle in g.particles:
		if ones.has(q):        # a particle alive before and after the step (the oldest may die of its life)
			var e: Vector3 = q.ring[0] - ones[q]
			check(absf(e.x) < 1e-6 and absf(e.z) < 1e-6 and e.y < -0.0899, "ring[0] = ring[1] + F: no velocity %s" % e)
			still += 1
	check(still > 0, "a held particle survives the step")


## FUN_00214c20 + FUN_00215cc0: 17 knots (table 0) or 47 points (table 2), newest first; FUN_00214cb8: a straight path
## across the screen widens by 2 x the half size; FUN_00214ef0: the arc length 0 .. 1; FUN_00215788: alpha a (1 - i / n),
## UVs the centre and the circle (the top at both ends).
func _ribbon_strip() -> void:
	var ring := PackedVector3Array()
	for i in 16:
		ring.append(Vector3(0.1 * i, 0, 0))
	var path := FighterSprites.ribbon_path(ring, 0, 0)
	check(path.size() == 17, "17 points")
	check(path[0].is_equal_approx(Vector3(0.1 / 6.0, 0, 0)) and path[1].is_equal_approx(Vector3(0.1, 0, 0)),
			"knots: (5 P0 + P1) / 6, then (P0 + 4 P1 + P2) / 6")
	check(path[16].is_equal_approx(Vector3(1.5, 0, 0)), "the last point as is")
	check(FighterSprites.ribbon_path(ring, 0, 2).size() == 47, "table 2: 47 points")
	var shifted := FighterSprites.ribbon_path(ring, 15, 0)
	check(shifted[0].is_equal_approx(Vector3(1.25, 0, 0)) and shifted[16].is_equal_approx(Vector3(1.4, 0, 0)),
			"from the head 15: (5 ring[15] + ring[0]) / 6 first, ring[14] last")
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	var st := FighterSprites.ribbon_strip(cam, path, 0.1)
	var hi: PackedVector3Array = st[0]
	var lo: PackedVector3Array = st[1]
	var arc: PackedFloat32Array = st[2]
	var wide := true
	for i in hi.size():
		wide = wide and (hi[i] - lo[i]).is_equal_approx(Vector3(0, -0.2, 0))
	check(wide, "2 x half across the step")
	check(arc[0] == 0.0 and is_equal_approx(arc[16], 1.0) and arc[8] > arc[7], "arc length 0 .. 1")
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var n := FighterSprites.ribbon_vertices(st, 0, Vector2(1, 1), 2.0, Color(0.33, 0.33, 1.0, 2.0), verts, uvs, cols)
	check(n == 17 and verts.size() == 34 and verts[0] == hi[0] and verts[1] == lo[0], "pairs (+ side, - side)")
	check(cols[0].a8 == 255 and cols[0].b8 == 128, "alpha 2 at most 255, blue 1 = 0x80 (%s)" % cols[0])
	check(cols[33].a8 == 15, "the last pair: a / n (%d)" % cols[33].a8)
	check(uvs[0] == Vector2(0.5, 0.5) and uvs[1].is_equal_approx(Vector2(0.5, 0.0)) and uvs[33].is_equal_approx(
			Vector2(0.5, 0.0)), "the centre; the circle's top at both ends")
	check(FighterSprites.ribbon_strip(cam, PackedVector3Array([Vector3.ONE, Vector3.ONE]), 0.1)[0].size() == 2,
			"no length: a point strip, no failure")


## FUN_00212088 -> FUN_0020c140: class 23, one particle of the fixed white (class +0x44), drawn mirrored (descriptor flags
## 0x4000: draw type 22); at a frozen 1010 point it spawns there (+ the template's 0.064 .. 0.08 offset), at a live one near
## 0 (the sprite adds the point); half size 2.56 + 0.32 r growing with channels 1 / 2 from 0, alpha 1 -> 0.3.
func _flash() -> void:
	var fx := _fx()
	fx.fighter_id = 1
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 2, 0))
	fx.step(_slot, _ground)
	fx.command(PackedInt32Array([1010, 9]))
	fx.command(PackedInt32Array([1018]))
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 23 and g.limit == 1 and g.colour == Color(1, 1, 1, 1) and g.mirror and g.flags == 0x1001005,
			"one white particle, mirrored")
	fx.step(_slot, _ground)
	fx.step(_slot, _ground)
	check(g.particles.size() == 1 and not g.emitting, "counted: one particle, then the group stops")
	var p: FighterSprites.Particle = g.particles[0]
	var r := p.pos.distance_to(Vector3(0, 2, 0))
	check(r >= 0.0639 and r <= 0.0801, "at the frozen point + the offset (%f)" % r)
	check(p.half >= 2.5599 and p.half <= 2.8801 and p.ch[2] < 0.2 and p.ch[4] < 0.2, "half 2.56 + 0.32 r, scale from 0")
	for k in 6:
		fx.step(_slot, _ground)
	check(fx.sprites.sprite(g, p)[4] < 1.0 and fx.sprites.sprite(g, p)[4] > 0.3, "alpha falls toward 0.3")
	var fx2 := _fx()
	fx2.command(PackedInt32Array([1010, 9, 1]))
	fx2.command(PackedInt32Array([1018]))
	fx2.step(_slot, _ground)
	fx2.step(_slot, _ground)
	var q: FighterSprites.Particle = (fx2.sprites.groups[0] as FighterSprites.Group).particles[0]
	check(q.pos.length() <= 0.0801, "a live point: spawned at 0 (%s)" % q.pos)
	check(not FighterSprites.DESCS[0x43df40].flips & FighterSprites.DESC_MIRROR, "the other descriptors: draw type 5")
	foot = Transform3D.IDENTITY


## Command 1016 (regression: no code ran it): a mirrored flash of class 23 (kind 0) or 0x33 (1) at a set's point or the 1010 point.
func _script_flash() -> void:
	var fx := _fx()
	fx.fighter_id = 1
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 2, 0))
	fx.step(_slot, _ground)
	check(fx.command(PackedInt32Array([1016, 1, 90])) and fx.sprites.groups.is_empty(), "set 0x5a without a 1010 point: nothing")
	fx.command(PackedInt32Array([1010, 9, 1]))
	check(fx.command(PackedInt32Array([1016, 1, 90])), "1016 is FighterFx's")
	fx.command(PackedInt32Array([1016, 0, 9]))
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 0x33 and g.limit == 1 and g.mirror and g.flags == 0x1001005, "kind 1: one particle of class 0x33, mirrored")
	check((fx.sprites.groups[1] as FighterSprites.Group).cls == 23, "kind 0: class 23")
	fx.step(_slot, _ground)
	fx.step(_slot, _ground)
	for k in 2:
		var ps: Array = (fx.sprites.groups[k] as FighterSprites.Group).particles
		check(ps.size() == 1, "kind %d: a particle" % (1 - k))
	check(not fx.command(PackedInt32Array([1016, 2, 9])), "kind 2: no script's")
	foot = Transform3D.IDENTITY


## Command 1005 (regression: no code ran it): the ribbons of class 0x19 or 9 or the quads of class 0x18 on a bone set.
func _script_ribbons() -> void:
	for case in [[0, 0x19, 5, 0x7c], [1, 0x18, 0x18, FighterSprites.COLOUR_KIND], [2, 9, 8, 0x7c]]:
		var fx := _fx()
		fx.resource_id = 1
		fx.fighter_id = 1
		check(fx.command(PackedInt32Array([1005, 96, 40, case[0], 0xc1]), Vector3.ZERO), "1005 mode %d is ported" % case[0])
		var g: FighterSprites.Group = fx.sprites.groups[0]
		check(g.cls == case[1] and g.limit == 2 * case[2] and g.slots == [17, 21] and g.time == 40.0, "class 0x%x, %d a bone of set 96, 40 frames" % [
				case[1], case[2]])
		var same := FighterSprites.new(5).start_class(case[1], 40.0, 1.0, case[2], [17, 21], case[3], 0, 1)
		check(g.colour == same.colour, "0xc1: the mode's colour (%s)" % g.colour)
		fx.command(PackedInt32Array([1005, 96, 40, case[0]]))
		check((fx.sprites.groups[1] as FighterSprites.Group).colour == g.colour, "without a colour: 0xc1")
		fx.command(PackedInt32Array([1005, 96, -1, case[0], 0xc1]), Vector3(6.0, 32.0, -1.0))
		near((fx.sprites.groups[2] as FighterSprites.Group).time, 26.0, "time -1: length - frame")
	var fx := _fx()
	check(not fx.command(PackedInt32Array([1005, 96, 40, 3, 0xc1])) and not fx.command(PackedInt32Array([1005, 96, 40])),
			"another mode or count: nothing")
	check(fx.sprites.groups.is_empty(), "no group of those")
	_follow_ribbons()


## 1005 on set 0x5a, as the motions 0x2328 / 0x2329 call it, a lying fighter's under Nightmare's 2A+B throw (regression: `set_slots`
## has no such set, so the bolt never came): one empty bone on the 1010 point, which the group keeps when the script's next 1010
## makes another.
func _follow_ribbons() -> void:
	var fx := _fx()
	fx.resource_id = 1
	fx.fighter_id = 1
	check(fx.command(PackedInt32Array([1005, 90, 35, 2, 193])) and fx.sprites.groups.is_empty(), "set 0x5a without a 1010 point: nothing")
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.command(PackedInt32Array([1010, 89]))
	fx.command(PackedInt32Array([1010, 3, 1]))
	var point := fx.sprites.follow
	check(fx.command(PackedInt32Array([1005, 90, 35, 2, 193])), "set 0x5a is ported")
	fx.command(PackedInt32Array([1010, 89]))
	check(fx.sprites.follow != point and fx.sprites.groups.size() == 1, "the script's next 1010: another point (%d groups)" % fx.sprites.groups.size())
	if fx.sprites.groups.size() != 1:
		return
	var g: FighterSprites.Group = fx.sprites.groups[0]
	check(g.cls == 9 and g.ribbon and g.limit == 8 and g.slots == [-1] and g.time == 35.0, "class 9, 8 on one empty bone, 35 frames")
	check(g.target == point and point.slot == 3 and point.live, "on the point of bone 3, not on the next one")
	check(g.colour.is_equal_approx(FighterSprites.colour_of(0x7c, 1)), "0xc1: the mode's colour")
	fx.step(_slot, _ground)
	foot = Transform3D(Basis.IDENTITY, Vector3(2, 1, 0))
	fx.step(_slot, _ground)
	check(not g.particles.is_empty() and point.point == Vector3(2, 1, 0), "its ribbons follow the bone (%d, %s)" % [g.particles.size(), point.point])
	foot = Transform3D.IDENTITY
	for mode in 2:                                       # no script's, the same rule in FUN_0020c588
		fx.command(PackedInt32Array([1005, 90, 10, mode]))
		check((fx.sprites.groups[-1] as FighterSprites.Group).target == fx.sprites.follow, "mode %d on set 0x5a: the point too" % mode)


## FUN_0020f648 / FUN_0020fbc0: classes 0x18 / 0x1d keep the ring like the ribbons and draw one quad from 3 frames back to the
## head; in the camera frame the step turned a quarter turn gives the width (camera at z = 5 looking along -z).
func _quads() -> void:
	var sp := FighterSprites.new(5)
	var g := sp.start_class(0x18, 10.0, 1.0, 4, [5], 0x80, 0, 1)
	check(g != null and g.quad and g.ringed and not g.ribbon and g.flags == 0x100c009, "class 0x18: quads, follow, jitter")
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	var q := FighterSprites.quad_corners(cam, Vector3.ZERO, Vector3(1, 0, 0), 0.1)
	check(q[0].is_equal_approx(Vector3(0, 0.1, 0)) and q[1].is_equal_approx(Vector3(0, -0.1, 0)) and
			q[2].is_equal_approx(Vector3(1, 0.1, 0)) and q[3].is_equal_approx(Vector3(1, -0.1, 0)),
			"old -+ d, head -+ d with d = (0, -w, 0) for a step to the screen's right")
	check(sp.start_class(0x1d, 10.0, 1.0, 4, [5], 0x80, 0, 1).quad, "class 0x1d")


## 1029's brightness ramp (FUN_002136a8 / FUN_002136f0): 1 for 161 updates, down to 0.2 over 60, held until the side's group is
## killed (1019, 1031, the fighter's reset).  Regression: it was not ported.
func _ramp() -> void:
	var fx := _fx()
	check(fx.brightness() == 1.0, "no ramp")
	fx.command(PackedInt32Array([1029, 64]))
	var words := PackedFloat32Array()
	for i in 240:
		fx.step(_slot, _ground)
		words.append(fx.brightness())
	check(words[0] == 1.0 and words[159] == 1.0 and words[160] == 1.0, "160 frames of wait, then from 1")
	check(is_equal_approx(words[161], 1.0 - 0.8 / 60.0) and is_equal_approx(words[190], 0.6), "0.8 / 60 a frame")
	check(is_equal_approx(words[220], 0.2) and is_equal_approx(words[239], 0.2), "0.2 from the 60th on")
	fx.command(PackedInt32Array([1019]))
	check(fx.ramps.is_empty() and fx.brightness() == 1.0, "1019 ends it")
	fx.command(PackedInt32Array([1029, 64]))
	fx.clear_side()
	check(fx.ramps.is_empty(), "1031 and the reset too")


## 1029 (FUN_00213c80): class 0x37 (8 bursts, the point of slot 2) and 0x38 (64 default particles, slot 14), 64 frames,
## colour 8; a burst stays where it spawned (flags 0x2000) and has 16 spikes of length half x channel 2.
func _bursts() -> void:
	var fx := _fx()
	fx.fighter_id = 1
	foot = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	fx.step(_slot, _ground)
	check(fx.command(PackedInt32Array([1029, 64])), "1029 is ported")
	var b: FighterSprites.Group = fx.sprites.groups[0]
	var d: FighterSprites.Group = fx.sprites.groups[1]
	check(b.cls == 0x37 and b.burst and b.limit == 8 and b.time == 64.0 and b.source.slot == 2, "class 0x37 at slot 2")
	check(d.cls == 0x38 and not d.ringed and d.limit == 64 and d.source.slot == 14, "class 0x38 at slot 14")
	check(b.colour.is_equal_approx(FighterSprites.colour_of(8, 1)), "colour 8")
	foot = Transform3D(Basis.IDENTITY, Vector3(5, 1, 0))
	fx.step(_slot, _ground)
	check(b.particles.size() == 2 and d.particles.size() == 8, "rates 2 and 8")
	var p: FighterSprites.Particle = b.particles[0]
	check(p.pos == Vector3(0, 1, 0), "at the point of the command's frame (no offset)")
	check(p.spikes.size() == 16 and is_equal_approx(p.spikes[3].length(), 1.0) and p.spike_w[3] >= 0.3999 and
			p.spike_w[3] <= 1.0001, "16 unit spikes, w 0.4 .. 1")
	check(is_equal_approx(p.vel.length(), 1.0), "speed 1 (only the spikes' turn: flags 0x2000)")
	fx.step(_slot, _ground)
	check(p.ring[b.head] == Vector3(0, 1, 0), "it stays")
	var e: FighterSprites.Particle = d.particles[-1]
	check(e.pos.distance_to(Vector3(0, 1, 0)) < 0.2, "0x38 near its point (rise 0.015 a frame)")
	var q := FighterSprites.Particle.new()
	q.half = 2.0
	q.ch.resize(16)
	q.ch[2 * FighterSprites.CH_FOLLOW] = 0.5
	q.spikes = PackedVector3Array([Vector3(1, 0, 0)])
	q.spike_w = PackedFloat32Array([1.0])
	var tri := FighterSprites.burst_triangles(Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)), q, Vector3(0, 1, 0))
	check(tri.size() == 3 and tri[0].is_equal_approx(Vector3(0, 1, 0)), "the head first")
	_ramp()
	check(tri[1].is_equal_approx(Vector3(1, 0.9, 0)) and tri[2].is_equal_approx(Vector3(1, 1.1, 0)),
			"tip at half x channel 2 = 1 m, d = quarter(head - tip) = up x 1 x 0.5 x 0.2: tip - d below, tip + d above")
	foot = Transform3D.IDENTITY


const VERT := 0x40                          # a draw record's vertex: UV, position +0x10, colour +0x20
const P_CH_AT := 0x14                       # the particle's bytes of draw_records.burst_of: channels, velocity, half size, then
const P_VEL_AT := 0x160                     # the ring's head and the 16 directions
const P_HALF_AT := 0x184
const P_HEAD_AT := 0x198
const P_DIRS_AT := 0x1a4
const BURST_TOL := 2e-5                     # m, at up to 5 m from the head: float32 against the EE


## Every burst of the save states: the 48 vertices FUN_00208498 wrote for a particle, in the camera's frame, are its
## burst_triangles / burst_uvs, their alpha channel 6 x the emitter's (one factor for the draw).
func _state_bursts() -> void:
	var drawn := 0
	var worst := 0.0
	for path in OS.get_environment("SC3_DRAW_STATES").split(",", false):
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var to_view := ShadowState.mat(Marshalls.base64_to_raw(data.fx_camera.view), 0)
		var view := to_view.affine_inverse()
		var cam := Transform3D(Basis(-view.basis.x, view.basis.y, -view.basis.z), view.origin)
		for t: Dictionary in data.draws.tasks:
			if not t.has("burst"):
				continue
			var records := Marshalls.base64_to_raw(t.records)
			var factor := -1.0
			for i in (t.burst as Array).size():
				var b := Marshalls.base64_to_raw(t.burst[i])
				var p := FighterSprites.Particle.new()
				p.ch = b.slice(P_CH_AT, P_CH_AT + 64).to_float32_array()
				p.vel = _vec(b, P_VEL_AT)
				p.half = b.decode_float(P_HALF_AT)
				for k in FighterSprites.BURST_SPIKES:
					p.spikes.append(_vec(b, P_DIRS_AT + 16 * k))
					p.spike_w.append(b.decode_float(P_DIRS_AT + 16 * k + 12))
				var tri := FighterSprites.burst_triangles(cam, p, _vec(b, P_HEAD_AT))
				var uv := FighterSprites.burst_uvs(0, Vector2.ONE)
				var fade := p.ch[2 * FighterSprites.CH_ALPHA]
				for k in tri.size():
					var o := (i * tri.size() + k) * VERT
					worst = maxf(worst, (to_view * tri[k]).distance_to(_vec(records, o + 0x10)))
					check(uv[k % 3].distance_to(Vector2(records.decode_float(o), records.decode_float(o + 4))) < 1e-5,
							"%s: a burst's UV %d" % [path.get_file(), k % 3])
					if fade > 0.05:
						var f := records.decode_float(o + 0x2c) / fade
						factor = f if factor < 0.0 else factor
						check(absf(f - factor) < 1e-4, "%s: one alpha factor" % path.get_file())
				drawn += 1
	if OS.get_environment("SC3_DRAW_STATES") != "":
		check(worst < BURST_TOL, "the bursts' vertices, %.6f m off at most" % worst)
		print("bursts of the states: %d particles, %.6f m off at most" % [drawn, worst])


func _vec(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b.decode_float(at), b.decode_float(at + 4), b.decode_float(at + 8))


## FUN_00211588 [B03] (1032, the round flow's resets; regression: not ported before 2026-11-24): by the fighter id the eyes'
## mode-3 ribbons (Yoshimitsu 0xf and Night Terror 0x27 on the slots 0x19 / 0x1a, Abyss 0x26 on 0x1a and the inhale; held,
## time 5, 14 points, half width 0.005), none for the others; the aura only with a colour code (RoundFlow.aura_of).
func _standing() -> void:
	for c in [[0xf, [0x19, 0x1a], 0], [0x27, [0x19, 0x1a], 0], [0x26, [0x1a], 1], [1, [], 0]]:
		var fx := _fx()
		fx.fighter_id = c[0]
		fx.resource_id = 1
		check(fx.command(PackedInt32Array([FighterFx.STANDING])), "1032 is ported")
		var slots: Array = fx.trail_slots.keys()
		slots.sort()
		var ok: bool = slots == c[1] and fx.trails.size() == (c[1] as Array).size()
		for tr: WeaponTrail in fx.trails:
			ok = ok and tr.ribbon and absf(tr.width - 0.005) < 1e-9 and tr.flags & WeaponTrail.HOLD != 0
			ok = ok and tr.time == 5.0 and tr.points == 14
		check(ok and fx.inhales.size() == c[2] and fx.sprites.groups.is_empty(),
				"fighter 0x%x: the eye ribbons %s, %d inhale, no aura without a colour code" % c)
	var fx := _fx()
	fx.fighter_id = 0x26
	fx.resource_id = 1
	fx.aura_of = func() -> int: return 0x70
	fx.standing()
	var slots := FighterFx.set_slots(FighterFx.AURA_SET, 1)
	var g: FighterSprites.Group = fx.sprites.groups[0] if fx.sprites.groups.size() == 1 else null
	check(g != null and g.cls == 0x32 and g.streak and g.slots == slots and g.limit == slots.size() and slots.size() == 11
			and g.flags & FighterSprites.F_ETERNAL and g.flags & FighterSprites.F_GROUP_B, "the aura: class 0x32, one streak a bone of set 0x67, held")
	if g == null:
		return
	near(g.streak_scale, 1.5, "the aura's streak block: 1.5 x width")
	var col := FighterSprites.colour_of(0x70, 0x26)
	check(g.colour.is_equal_approx(Color(col.r, col.g, col.b, col.a * 0.39999998)), "colour 0x70 at alpha x 0.4")
	blade = Transform3D.IDENTITY
	for k in 120:
		fx.step(_blade, _ground)
	check(g in fx.sprites.groups and g.particles.size() == slots.size(), "flags 0x80000: the streaks outlive their time (%d)"
			% g.particles.size())
	var plain := _fx()
	plain.fighter_id = 1
	plain.resource_id = 1
	var pg := plain.sprites.start_class(FighterFx.AURA_CLASS, FighterFx.AURA_TIME, FighterFx.AURA_ALPHA, 1, slots, 0x70, 0, 1)
	for k in 120:
		plain.step(_blade, _ground)
	check(pg != null and plain.sprites.groups.is_empty(), "without 0x80000 the same group dies")
	# FUN_002101a8 [B03] (1031): the side's groups go, the inhale's master is killed and its child drains
	check(fx.command(PackedInt32Array([FighterFx.EFFECTS_CLEAR])), "1031 is ported")
	check(fx.sprites.groups.is_empty() and fx.inhales.size() == 1 and not (fx.inhales[0] as InhaleFx).master
			and fx.trails.size() == 1, "1031: the aura gone, the inhale's master killed, the eye ribbon kept [L]")
	var n := 0
	while not fx.inhales.is_empty() and n < 200:
		fx.step(_blade, _ground)
		n += 1
	check(fx.inhales.is_empty() and n > 1, "the inhale ends once its last particle sleeps (%d frames)" % n)
	fx.standing()
	fx.clear_side(true)
	check(fx.inhales.is_empty(), "the shared groups' clear ends the inhale at once")


## FUN_002e6798's tasks (InhaleFx): a particle wakes every 2 frames; its radius, turns, age and alpha by FUN_002f91b0; the point
## is (r, 0, 0) turned about z by a, then about x by b.
func _inhale() -> void:
	var o := Vector3(1, 2, 3)
	check(InhaleFx.position(o, 0.5, 0.25, 0.0).is_equal_approx(o + Vector3(0, 0.5, 0)), "a = 1/4 turn: (0, r, 0)")
	check(InhaleFx.position(o, 0.5, 0.25, 0.25).is_equal_approx(o + Vector3(0, 0, 0.5)), "then b = 1/4 turn: (0, 0, r)")
	var rng := GameRng.seeded(7)
	var ih := InhaleFx.new(rng)
	var awake := func() -> int: return ih.parts.filter(func(p: Dictionary) -> bool: return p.awake).size()
	ih.step(o)
	check(awake.call() == 0, "frame 1: none awake")
	var want := rng.copy()
	ih.step(o)
	var p: Dictionary = ih.parts[0]
	var wr := 0.8 * (want.libc_float() * 0.25 + 0.75)
	var wa := 0.5 * want.libc_float()
	var wb := want.libc_float()
	check(is_equal_approx(p.r, wr) and is_equal_approx(p.a, wa) and p.b == wb and want.same_state(rng),
			"the wake draws libc rand's r, a, b (FUN_002f9b20)")
	check(awake.call() == 1 and p.age == 0.0 and p.centre == o, "frame 2: one wakes at the slot's origin")
	check(p.r >= 0.6 - 1e-6 and p.r <= 0.8 + 1e-6 and p.a >= 0.0 and p.a <= 0.5 and p.b >= 0.0 and p.b <= 1.0,
			"r = 0.8 (0.75 + 0.25 r), a = 0.5 r, b = r: %f %f %f" % [p.r, p.a, p.b])
	p.r = 0.5
	p.a = 0.1
	p.b = 0.2
	var o2 := Vector3(-1, 0, 0)
	ih.step(o2)
	near(p.age, 1.0, "age + 1")
	near(p.alpha, 0.1, "alpha = age x 0.1")
	near(p.r, 0.47, "r -= 0.05 / r^2 x 0.1 + 0.01")
	near(p.b, 0.206, "b += (k + 0.01) x 0.2")
	check(p.pos.is_equal_approx(InhaleFx.position(o2, p.r, 0.1, p.b)) and p.centre == o2, "the point on this frame's origin")
	check(awake.call() == 1, "frame 3: none more")
	ih.step(o2)
	check(awake.call() == 2, "frame 4: the second")
	p.r = 0.5
	p.age = 20.0
	ih.step(o2)
	near(p.alpha, 1.0, "alpha capped at 1")
	ih.master = false                             # no wake in between
	p.r = 0.001
	ih.step(o2)
	check(not p.awake, "asleep at r <= 0")
	var n := 0
	while ih.step(o2) and n < 500:
		n += 1
	check(n < 500 and awake.call() == 0, "without its master the child ends once all sleep (%d)" % n)


## Regression: the imported fx_0000.glb carries its extras on the glb's node, a child of the scene root.
## FUN_00210568 [B03] (the stun aura, docs/formats/motion-commands.md 5 "Stun aura"; [C code]): level 1's first frame (the
## followed 1010 point, its kind-2 light, the endless class 0x18 / 0x3d sparks on set 9, the first streak), the streak
## schedule and its releases, the level change's release and fade, the charged level's first frame only (the resource's
## set, set 0x72 at x 1.4 x 1.4, the kind-10 group), fighter 0x19 without a set, and FUN_002104f8's forget.
func _stun_aura() -> void:
	var b := BoutHarness.new_bout()
	var m := b.m
	m.w8(MotionVM.P1 + MotionVM.F_SLOT, 0)
	if not m.has(MotionVM.g(MotionVM.G_SCENE), 4):
		m.alloc(MotionVM.g(MotionVM.G_SCENE), 4)
	m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	var sl := StageLights.new()
	sl.reset()
	var fx := _fx()
	fx.fighter_id = 1
	fx.resource_id = 1
	fx.lights = EffectLights.new(sl, m)
	fx.owner = MotionVM.P1
	fx.aura_step(0)
	check(fx.sprites.groups.is_empty() and fx.aura_light == null, "level 0: no aura")
	fx.aura_step(1)
	var sparks := FighterFx.set_slots(FighterFx.AURA_SPARK_SET, 1)
	var g0: FighterSprites.Group = fx.aura_groups[0]
	var g1: FighterSprites.Group = fx.aura_groups[1]
	var g2: FighterSprites.Group = fx.aura_groups[2]
	var endless := FighterSprites.F_ENDLESS | FighterSprites.F_GROUP_B
	check(g0 != null and g0.cls == 0x18 and g0.slots == sparks and g0.limit == 16 * sparks.size()
			and g0.flags & endless == endless and g0.time == 2.0, "level 1: class 0x18, 16 a bone of set 9, 2 frames, endless")
	check(g2 != null and g2.cls == 0x3d and g2.limit == 3 * sparks.size() and g2.flags & endless == endless and g2.time == 6.0,
			"level 1: class 0x3d, 3 a bone of set 9, 6 frames, endless")
	var col := FighterSprites.colour_of(0x78, 1)
	if g0:
		check(g0.colour.is_equal_approx(Color(col.r, col.g, col.b, col.a * 0.59999996)), "level 1: colour 0x78 at alpha x 0.6")
	var held := FighterSprites.F_ETERNAL | FighterSprites.F_GROUP_B
	check(g1 != null and g1.cls == 0x31 and g1.streak and g1.slots == FighterFx.set_slots(0x60, 1) and g1.flags & held == held
			and g1.time == 16.0 and g1.streak_scale == 1.0, "level 1, frame 0: a held class-0x31 streak on set 0x60")
	if g1:
		check(g1.colour.is_equal_approx(Color(col.r, col.g, col.b, col.a * 0.79999995)), "level 1's streak at alpha x 0.8")
	var lt := fx.aura_light
	check(lt != null and lt.kind == 2 and lt.life == -5 and lt.owner == MotionVM.P1 and lt.follow == fx.sprites.follow
			and fx.sprites.follow.slot == 0x17 and fx.sprites.follow.live, "level 1: a kind-2 light, life -5, on the followed slot 0x17")
	var made := fx.sprites.groups.size()
	fx.aura_step(1)
	fx.aura_step(1)
	check(fx.sprites.groups.size() == made and fx.aura_groups[1] == g1, "frames 1 / 2: nothing new")
	fx.aura_step(1)
	var g1b: FighterSprites.Group = fx.aura_groups[1]
	check(g1b != g1 and g1b != null and g1b.slots == FighterFx.set_slots(0x5f, 1) and g1.flags & FighterSprites.F_ETERNAL == 0
			and g1.flags & FighterSprites.F_GROUP_B,
			"frame 3: the streak on set 0x5f, the last one released")
	for k in 40:
		fx.aura_step(1)
		fx.step(_blade, _ground)
	check(g0 in fx.sprites.groups and g0.emitting and g2 in fx.sprites.groups and g2.emitting,
			"the endless sparks outlive their time")
	check((fx.aura_groups[1] as FighterSprites.Group).slots == FighterFx.set_slots(0x5c, 1), "frame 18's streak (set 0x5c) stays")
	var light := fx.aura_light
	fx.aura_step(4)
	check(g0.flags & (FighterSprites.F_ENDLESS | FighterSprites.F_ETERNAL) == 0
			and g2.flags & (FighterSprites.F_ENDLESS | FighterSprites.F_ETERNAL) == 0, "the level change releases the groups")
	check(light != null and light.rate == 0.0 and fx.aura_light == null, "the level change fades the light")
	var c0: FighterSprites.Group = fx.aura_groups[0]
	var c1: FighterSprites.Group = fx.aura_groups[1]
	var c2: FighterSprites.Group = fx.aura_groups[2]
	check(c0 != null and c0.cls == 0x31 and c0.slots == FighterFx.set_slots(FighterFx.AURA_SETS[1], 1) and c0.streak_scale == 1.0,
			"level 4: a streak on the resource's set")
	check(c1 != null and c1.cls == 0x31 and c1.slots == FighterFx.set_slots(0x72, 1), "level 4: a streak on set 0x72")
	if c1:
		near(c1.streak_scale, 1.39999998 * 1.4, "the block {1, 1.4}: x 1.4 twice")
		check(c1.colour.is_equal_approx(Color(col.r, col.g, col.b, col.a * 0.39999998)), "level 4: colour 0x78 at alpha x 0.4")
	check(c2 != null and c2.slots == FighterFx.set_slots(0x5d, 1) and c2.flags & endless == endless, "level 4: the kind-10 group on set 0x5d, endless")
	check(fx.aura_light == null, "level 4: no light")
	made = fx.sprites.groups.size()
	for k in 5:
		fx.aura_step(4)
	check(fx.sprites.groups.size() == made, "level 4: the first frame only")
	var nt := _fx()
	nt.fighter_id = FighterFx.AURA_NO_SET_FIGHTER
	nt.resource_id = 1
	nt.aura_step(5)
	check(nt.aura_groups[0] == null and nt.aura_groups[1] != null and nt.aura_groups[2] != null, "fighter 0x19: no resource set")
	if nt.aura_groups[1]:
		var c5 := FighterSprites.colour_of(0x48, FighterFx.AURA_NO_SET_FIGHTER)
		check((nt.aura_groups[1] as FighterSprites.Group).colour.is_equal_approx(Color(c5.r, c5.g, c5.b, c5.a * 0.39999998)),
				"level 5: colour 0x48")
	fx.clear_side(false)
	check(fx.aura_level == 0 and fx.aura_groups == [null, null, null] and fx.aura_light == null, "FUN_002104f8: the words zeroed")
	fx.aura_step(4)
	check(fx.aura_groups[1] != null and fx.aura_groups[1] != c1, "after the forget the level starts again")


func _fx_pack() -> void:
	var root := Node3D.new()
	var fx := Node3D.new()
	fx.set_meta("extras", {sc3_fx_pack = {sprites = {"26": ""}}})
	root.add_child(fx)
	check(FighterFx.fx_pack(root).has("sprites"), "the pack on the child node")
	root.set_meta("extras", {sc3_fx_pack = {palettes = {}}})
	check(FighterFx.fx_pack(root).has("palettes"), "the pack on the root")
	var empty := Node3D.new()
	check(FighterFx.fx_pack(empty).is_empty(), "no pack")
	empty.free()
	root.free()


## The sprite system's tables in the B03 image (SC3_B03_IMAGE = work/ghidra/b03/sc3game_B03.bin, base 0x100000; data = A10 -
## 0x600): every ported class (0x43e270 + 0x50 i), channel block, force block, spawn template, emission channel and descriptor.
const B03_BASE := 0x100000
const B03_DATA := -0x600
const UV_GRIDS := {0x43ab20: Vector2(8, 8), 0x43a720: Vector2(4, 4), 0x43a620: Vector2(2, 2), 0x43c820: Vector2(8, 4),
	0x43a560: Vector2(1, 1), 0x43a5a0: Vector2(2, 1), 0x43bc20: Vector2(4, 2)}
const FIXED_AT := 0x439630                 # the fixed colours (FUN_00207328 fills them at the start: not in the image)


func _class_data() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "":
		print("sprite class data check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	var at := func(a10: int) -> int: return a10 + B03_DATA - B03_BASE
	var f := func(a10: int) -> float: return img.decode_float(at.call(a10))
	var w := func(a10: int) -> int: return img.decode_u32(at.call(a10))
	var bad: Array = []
	for cls in FighterSprites.CLASSES:
		var cl: Dictionary = FighterSprites.CLASSES[cls]
		var o: int = 0x43e270 + 0x50 * int(cls)
		var ptrs := [[0x0, cl.spawn], [0x4, cl.emit], [0x38, cl.channels], [0x3c, cl.force], [0x40, cl.desc]]
		for pp in ptrs:
			if int(w.call(o + int(pp[0]))) != int(pp[1]) + B03_DATA:
				bad.append("class 0x%x +0x%x" % [cls, pp[0]])
		var fl := [[0x8, cl.rate], [0x10, cl.size[0]], [0x1c, cl.size[1]], [0x20, cl.size[2]], [0x2c, cl.size[3]],
				[0x30, cl.life[0]], [0x34, cl.life[1]]]
		for pf in fl:
			if absf(float(f.call(o + int(pf[0]))) - float(pf[1])) > 1e-6:
				bad.append("class 0x%x +0x%x %f != %f" % [cls, pf[0], f.call(o + int(pf[0])), pf[1]])
		if int(w.call(o + 0x48)) != int(cl.flags):
			bad.append("class 0x%x flags" % cls)
		if int(w.call(o + 0x44)) != FIXED_AT + 16 * int(cl.get("fixed", 0)) + B03_DATA:
			bad.append("class 0x%x fixed colour +0x44" % cls)
	for blk in FighterSprites.CHANNELS:
		var c: Dictionary = FighterSprites.CHANNELS[blk]
		for k in 8:
			for j in 3:
				if absf(float(f.call(int(blk) + 16 * k + 4 * j)) - float(c.ch[k][j])) > 1e-6:
					bad.append("channels 0x%x ch %d.%d" % [blk, k, j])
		if int(w.call(int(blk) + 0x80)) != int(c.wrap) or int(w.call(int(blk) + 0x84)) != int(c.bounce):
			bad.append("channels 0x%x masks" % blk)
	for blk in FighterSprites.FORCES:
		var fo: Array = FighterSprites.FORCES[blk]
		var v := Vector3(f.call(blk), f.call(blk + 4), f.call(blk + 8))
		if not v.is_equal_approx(fo[0]) or absf(float(f.call(blk + 0x10)) - float(fo[1])) > 1e-6 or \
				absf(float(f.call(blk + 0x14)) - float(fo[2])) > 1e-6:
			bad.append("force 0x%x" % blk)
	for blk in FighterSprites.SPAWNS:
		var sp: Array = FighterSprites.SPAWNS[blk]
		var cube := Vector3(f.call(blk + 0x10), f.call(blk + 0x14), f.call(blk + 0x18))
		var off := Vector3(f.call(blk + 0x20), f.call(blk + 0x24), f.call(blk + 0x28))
		if absf(float(f.call(blk)) - float(sp[0])) > 1e-6 or absf(float(f.call(blk + 4)) - float(sp[1])) > 1e-6 or \
				not cube.is_equal_approx(sp[2]) or not off.is_equal_approx(sp[3]) or \
				absf(float(f.call(blk + 0x30)) - float(sp[4])) > 1e-6 or absf(float(f.call(blk + 0x34)) - float(sp[5])) > 1e-6:
			bad.append("spawn 0x%x" % blk)
	for blk in FighterSprites.EMITS:
		var em: Array = FighterSprites.EMITS[blk]
		for j in 3:
			if absf(float(f.call(int(blk) + 4 * j)) - float(em[j])) > 1e-6:
				bad.append("emission 0x%x" % blk)
	for blk in FighterSprites.DESCS:
		var ds: Dictionary = FighterSprites.DESCS[blk]
		var o: int = at.call(int(blk))
		var nv := maxi(img.decode_u16(o + 6), 1)
		var grid: Variant = UV_GRIDS.get(int(w.call(blk)) - B03_DATA)
		if img.decode_u16(o + 4) != int(ds.sprite) or img.decode_u16(o + 0xe) != int(ds.flips) or grid != ds.grid or \
				nv != (ds.variants as Array).size():
			bad.append("descriptor 0x%x" % blk)
			continue
		for v in nv:
			var want: Array = ds.variants[v]
			if img.decode_u16(o + 16 * v + 0xa) != int(want[0]) or img.decode_u16(o + 16 * v + 0xc) != int(want[1]):
				bad.append("descriptor 0x%x variant %d" % [blk, v])
	for k in FighterFx.SET_TABLE:                 # the bone sets 0x43f098: count and mask
		var o: int = at.call(0x43f098 + 16 * int(k))
		var bits: Array = []
		for b in 96:
			if img.decode_u32(o + 4 + 4 * (b >> 5)) & (1 << (b & 31)):
				bits.append(b)
		if bits != FighterFx.SET_TABLE[k] or img.decode_u16(o) != bits.size():
			bad.append("bone set %d %s" % [k, bits])
	for r in FighterFx.AURA_SETS.size():           # the stun aura's set a resource (B03 0x439d50)
		if img.decode_s16(at.call(0x439d50 - B03_DATA) + 2 * r) != int(FighterFx.AURA_SETS[r]):
			bad.append("aura set %d" % r)
	check(bad.is_empty(), "the port's sprite tables match the B03 image: %s" % [bad])



## SC3_SPRITE_CAPTURE = a tools/sprite_capture.py capture: for every pair of consecutive clean frames, each particle alive in both
## (same pool offset, not new) is stepped by the port's rules (FUN_0020d8d8): the 8 channels (channel_step), the ring's head
## (h - 1), the new head (flags 0x8000 with a target: lerp(old head, the 1010 point, channel 2); without 0x8000: old head + v
## (0 with 0x2000) + F with F = the force block x k, one k in 0.6 .. 1 for the array), the jitter of the old head (0.16 /
## 0.04 a axis or none) and the drag; the class from the RAM class table (blocks, flags, the group's rate and life).
## SC3_SPRITE_VERBOSE lists the failures.
const CAP_DATA := 0x50
const CAP_PARTICLE := 0x1a0
const CAP_POINT_SLOT := 0x10                  # a 1010 point's data: its matrix slot, its callback, live (B03 FUN_0020f7f8)
const CAP_POINT_CALLBACK := 0x30
const CAP_POINT_LIVE := 0x64
const CAP_POINT_ORIGIN := 0x209f08            # B03: the callback that takes the slot's origin
const CAP_TASK := 0x190
var blocks := {}                              # captured channel / force blocks by B03 address
var follow_fx := {}                           # fighter address -> [FighterFx with its ids (sprite_vectors), its matrices' key]


## The class whose life and size rules (`_cap_born`) an array's particles are held to, -1: none.  Its group must carry the class's own
## words (CAP_G_COPIES: other classes share the blocks, FUN_0020c140 scales the size).  A flash's group ends in the frame it makes its
## one particle: an array on the 1010 point with the flash's blocks is 1018's class 0x17 (or 1016's 0x33, the same but for the sprite).
const CAP_G_COPIES := [[0x60, 0x10], [0x70, 0x20], [0x90, 0x30], [0x94, 0x34]]   # [group data, class row]: the size's x, the life
const CAP_SPAWN_TOL := 1e-4
const CAP_TORN := 2                           # reads inside one particle's channels a capture may hold; more is a wrong rate
const RAMP_STEPS := 240                       # past the wait and the ramp
const RAMP_TOL := 1e-5                        # 0.0133 a frame


func _cap_rules(table: PackedByteArray, A: Dictionary) -> int:
	var g: PackedByteArray = A.group
	var cls: int = A.cls
	if g.is_empty():
		var row := AURA_ROW * int(FighterSprites.FLASH_CLASSES[0])
		return FighterSprites.FLASH_CLASSES[0] if int(A.a[7]) != 0 and int(A.a[4]) == table.decode_u32(row + 0x38) and \
				int(A.a[5]) == table.decode_u32(row + 0x3c) else -1
	if not FighterSprites.CLASSES.has(cls) or int(A.a[6]) & (FighterSprites.F_LIFE_TIME | FighterSprites.F_COPY_VELOCITY) or \
			CAP_G_COPIES.any(func(c: Array) -> bool: return g.decode_u32(c[0]) != table.decode_u32(AURA_ROW * cls + c[1])):
		return -1
	return cls


## What the port's rules for a new particle (FighterSprites._spawn) leave in it for its life: its length, its half size and, without
## a drag, its speed, by the class's words (a + b r) and its template.  "" within them.  Held on a stepped particle: the frame of the
## spawn is often read inside it, over the record's last use.
func _cap_born(cls: int, p: PackedByteArray, drag: float) -> String:
	var cl: Dictionary = FighterSprites.CLASSES[cls]
	var sp: Array = FighterSprites.SPAWNS[int(cl.spawn)]
	var rules := [["life", -1.0 / p.decode_float(0x18), cl.life[0], cl.life[1]], ["half", p.decode_float(0x180), cl.size[0], cl.size[2]]]
	if drag == 1.0:
		rules.append(["speed", _cap_vec(p, 0x160).length(), sp[4], sp[5]])
	for c in rules:
		if c[1] < float(c[2]) - CAP_SPAWN_TOL or c[1] > float(c[2]) + float(c[3]) + CAP_SPAWN_TOL:
			return "%s %f, the class 0x%x's %f + %f r" % [c[0], c[1], cls, c[2], c[3]]
	return ""


## The render context's brightness words of a capture (1029's ramp FUN_002136f0, read before the frame's end sets the word back to 1):
## each is a word of the port's ramp.
func _cap_ramp(frames: Array) -> void:
	var fx := _fx()
	fx.command(PackedInt32Array([1029, 64]))
	var words := PackedFloat32Array()
	for i in RAMP_STEPS:
		fx.step(_slot, _ground)
		words.append(fx.brightness())
	var seen := 0
	var off: Array = []
	for fr: Dictionary in frames:
		var b := float(fr.get("brightness", 1.0))
		if b == 1.0:
			continue
		seen += 1
		if not Array(words).any(func(w: float) -> bool: return absf(w - b) < RAMP_TOL):
			off.append([fr.counter, b])
	print("sprite capture: %d brightness words under 1" % seen)
	check(off.is_empty(), "every brightness word is one of 1029's ramp (%s)" % [off])


## The channel block {wrap, bounce, ch} and force block [vector, drag, scale] of a captured array: the port's tables for its
## classes (and checked against the capture's bytes), else the captured blocks.  [] when a block was not captured.
func _cap_blocks(cls: int, ch_ptr: int, fo_ptr: int) -> Array:
	if FighterSprites.CLASSES.has(cls):
		var cl: Dictionary = FighterSprites.CLASSES[cls]
		return [FighterSprites.CHANNELS[int(cl.channels)], FighterSprites.FORCES[int(cl.force)], true]
	if not blocks.has(ch_ptr) or not blocks.has(fo_ptr):
		return []
	var c: PackedByteArray = blocks[ch_ptr]
	var f: PackedByteArray = blocks[fo_ptr]
	var ch: Array = []
	for k in 8:
		ch.append([c.decode_float(16 * k), c.decode_float(16 * k + 4), c.decode_float(16 * k + 8)])
	return [{wrap = c.decode_u32(0x80), bounce = c.decode_u32(0x84), ch = ch}, [_cap_vec(f, 0), f.decode_float(0x10),
			f.decode_float(0x14)], false]


func _cap_u32(b: PackedByteArray, o: int) -> int:
	return b.decode_u32(o)


func _cap_vec(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


## {arrays: {task addr: {a: [first, pool, count, head, channels, force, flags, target, group, serial], cls, parts: {offset:
## bytes}}}, points: {data addr: Vector3}} of a captured frame.
func _cap_frame(table: PackedByteArray, fr: Dictionary) -> Dictionary:
	var groups := {}
	var points := {}
	var live := {}                                   # a live point's data address -> [its fighter, its matrix slot]
	var arrays := {}
	for t: Dictionary in fr.tasks:
		var b := Marshalls.base64_to_raw(t.bytes)
		if t.kind == "group":
			groups[int(t.addr) + CAP_DATA] = b.slice(CAP_DATA)
		elif t.kind == "point":
			points[int(t.addr) + CAP_DATA] = _cap_vec(b, CAP_DATA + 0x50)
			if b.decode_u32(CAP_DATA + CAP_POINT_LIVE) != 0 and b.decode_u32(CAP_DATA + CAP_POINT_CALLBACK) == CAP_POINT_ORIGIN:
				live[int(t.addr) + CAP_DATA] = [_cap_u32(b, CAP_DATA), b.decode_u32(CAP_DATA + CAP_POINT_SLOT)]
	for t: Dictionary in fr.tasks:
		if t.kind != "array":
			continue
		var b := Marshalls.base64_to_raw(t.bytes)
		var d := b.slice(CAP_DATA)
		var a := [d.decode_s32(0x4), _cap_u32(d, 0xc), _cap_u32(d, 0x10), _cap_u32(d, 0x14), _cap_u32(d, 0x18),
				_cap_u32(d, 0x1c), _cap_u32(d, 0x20), _cap_u32(d, 0x24), _cap_u32(d, 0x28), _cap_u32(b, 0x34), _cap_u32(d, 0x38), _cap_u32(d, 0x2c)]
		var g: PackedByteArray = groups.get(int(a[8]), PackedByteArray())
		var cls := -1
		for i in 62:
			var o := i * 0x50
			if _cap_u32(table, o + 0x38) != int(a[4]) or _cap_u32(table, o + 0x3c) != int(a[5]) or \
					_cap_u32(table, o + 0x48) & ~int(a[6]) != 0:
				continue
			if not g.is_empty() and (g.slice(0x50, 0x54) != table.slice(o + 0x08, o + 0x0c) or
					g.slice(0x90, 0x98) != table.slice(o + 0x30, o + 0x38)):
				continue
			cls = i
			break
		var pool := Marshalls.base64_to_raw(fr.pools.get("%x" % int(t.addr), ""))
		var parts := {}
		var off: int = a[0]
		while off >= 0 and off + CAP_PARTICLE <= pool.size() and not parts.has(off) and parts.size() < 0x200:
			parts[off] = pool.slice(off, off + CAP_PARTICLE)
			off = pool.decode_s32(off + 0x4)
		arrays[int(t.addr)] = {a = a, cls = cls, parts = parts, group = g}
	var mats := {}
	for k in ["mats1", "mats2"]:
		var m := Marshalls.base64_to_raw(fr.get(k, ""))
		var slots: Array = []
		for i in m.size() / 0x40:
			var r := func(j: int) -> Vector3: return _cap_vec(m, 0x40 * i + 16 * j)
			slots.append(Transform3D(Basis(r.call(0), r.call(1), r.call(2)), r.call(3)))
		mats[k] = slots
	return {arrays = arrays, points = points, live = live, mats = mats}


## Whether PINE read a particle's earlier record inside its channel steps: from some channel on they take exactly two steps to
## the later record, the ones before it one.
func _cap_torn(blk: Dictionary, p0: PackedByteArray, p1: PackedByteArray, dt: float) -> bool:
	var two := false
	for k in 8:
		var b: Array = blk.ch[k]
		var wrap := (int(blk.wrap) >> k) & 1 != 0
		var bounce := (int(blk.bounce) >> k) & 1 != 0
		var want := Vector2(p1.decode_float(0x14 + 8 * k), p1.decode_float(0x18 + 8 * k))
		var one := FighterSprites.channel_step(p0.decode_float(0x14 + 8 * k), p0.decode_float(0x18 + 8 * k), b[0], b[2], wrap, bounce, dt)
		var next := FighterSprites.channel_step(one.x, one.y, b[0], b[2], wrap, bounce, dt)
		two = two or absf(one.x - want.x) > 1e-4 or absf(one.y - want.y) > 1e-4
		if two and (k == 0 or absf(next.x - want.x) > 1e-4 or absf(next.y - want.y) > 1e-4):
			return false
	return two


func _sprite_capture() -> void:
	var path := OS.get_environment("SC3_SPRITE_CAPTURE")
	if path == "":
		print("sprite capture check skipped (SC3_SPRITE_CAPTURE not set)")
		return
	var verbose := OS.get_environment("SC3_SPRITE_VERBOSE") != ""
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var table := Marshalls.base64_to_raw(cap.classes)
	blocks.clear()
	for k in cap.get("blocks", {}):
		blocks[k.hex_to_int()] = Marshalls.base64_to_raw(cap.blocks[k])
	var frames: Array = cap.frames
	var fails: Array = []
	var stats := {}                                  # class -> [particles checked, failures]
	var order := {now = 0, before = 0, mats_now = 0, mats_before = 0, bounces = 0, point_late = 0}   # the 1010 point / matrices of frame N + 1 or N matched
	follow_fx.clear()
	for i in 2:
		follow_fx[int(cap.fighters[i])] = [FighterFx.new({}, -1, 0), "mats%d" % (i + 1), i]
	var skipped := {no_blocks = 0, bone_follow = 0, not_one_step = 0, held = 0, respawned = 0, mid_update = 0, mid_channels = 0}
	var last := {}
	var last_n := -10
	var born := {seen = {}, classes = {}, table = table}
	for fr: Dictionary in frames:
		var cur := _cap_frame(table, fr) if fr.clean else {}
		var n := int(fr.counter)
		if fr.clean and n == last_n + 1 and not last.is_empty():
			cur.dt = float(fr.get("dt", 1.0))
			var ids: Array = fr.get("ids", cap.ids)      # older captures: the ids of the capture's start only
			for who in follow_fx.values():
				(who[0] as FighterFx).fighter_id = int(ids[2 * int(who[2])])
				(who[0] as FighterFx).resource_id = int(ids[2 * int(who[2]) + 1])
			_cap_pair(last, cur, stats, fails, order, skipped, born)
		last = cur
		last_n = n if fr.clean else -10
	stats.erase("")
	var total := 0
	for c in stats:
		total += int(stats[c][0])
	print("sprite capture: %d particle steps checked %s, skipped %s, follow targets of frame N+1 / N: point %d / %d (%d read before its step), matrices %d / %d, floor bounces %d, %d failures" % [
			total, stats, skipped, order.now, order.before, order.point_late, order.mats_now, order.mats_before, order.bounces, fails.size()])
	print("sprite capture: particles held to their class's life, size and speed %s" % born.classes)
	if verbose:
		for s in fails.slice(0, 40):
			print("  ", s)
	_cap_ramp(frames)
	check(total > 0, "the sprite capture has particle steps to check")
	check(fails.is_empty(), "the sprite system steps as in the capture (%d failures; SC3_SPRITE_VERBOSE lists them)" % fails.size())


## SC3_AURA_CAPTURE = tools/sprite_capture.py captures of P1's Soul Charge (`--charge`) and of the held levels 5 and 6
## (`--aura 5,6`), comma-separated: FighterFx.aura_step, run on the levels of the
## frames' stun-aura words (`aura`, B03 0x528500: the level, the three groups' array handles, the frame count, the light's
## handle; docs/formats/motion-commands.md 5 "Stun aura"), must count the same frames, make and drop its groups on the same
## frames with the game's class, bone set, limit, time and endless / held / group-B bits, and make the same light (kind,
## life, owner, hue, saturation, value).  The groups run from the frame that makes them: when the capture first lists one, it has made as
## many particles as the port's, or one less when read between its making and its run (few), or more where the moving bones make more.
const AURA_G_FLAGS := 0x98                    # the group task's data (task + 0x50): flags, set iterator, time, limit, and
const AURA_G_SET := 0x9c                      # words copied from its class table row (AURA_G_ROW: rate, sizes, life)
const AURA_G_TIME := 0xf8
const AURA_G_EMITTED := 0xfc
const AURA_G_LIMIT := 0x100
const AURA_G_ROW := [[0x50, 0x08], [0x60, 0x10], [0x6c, 0x1c], [0x70, 0x20], [0x90, 0x30], [0x94, 0x34]]   # [group data, class row]
const AURA_ROW := 0x50                        # the class table's row (channel / force blocks at +0x38 / +0x3c, flags +0x48)
const AURA_P_BONE := 0x12                     # a particle's bone slot
const AURA_FLAG_BITS := FighterSprites.F_ENDLESS | FighterSprites.F_ETERNAL | FighterSprites.F_GROUP_B
const AURA_BLOCK := 0x18                      # a side's aura words
const AURA_L_KIND := 0x140                    # the light task
const AURA_L_LIFE := 0x144
const AURA_L_HSV := 0x170
const AURA_L_OWNER := 0x180


## The array task `a` of a new aura group against the port's class row and flags: "" equal.
func _aura_array(table: PackedByteArray, a: Dictionary, g: FighterSprites.Group) -> String:
	var row := table.slice(AURA_ROW * g.cls, AURA_ROW * (g.cls + 1))
	if row.decode_u32(0x38) != int(a.a[4]) or row.decode_u32(0x3c) != int(a.a[5]) or row.decode_u32(0x48) & ~int(a.a[6]):
		return "class %d: the array's channels / force / flags differ" % g.cls
	if int(a.a[6]) & AURA_FLAG_BITS != g.flags & AURA_FLAG_BITS:
		return "flags %x, the game's array %x" % [g.flags, a.a[6]]
	return ""


## A new aura group of the port against the game's array task `h` and its group task: "" equal, "?" not in this frame yet.
## A group that emitted all its particles has ended already (its array holds no group): then the particles' bones are the
## port's set, "." equal.
func _aura_group(table: PackedByteArray, parsed: Dictionary, tasks: Dictionary, h: int, g: FighterSprites.Group,
		resource: int) -> String:
	var a: Dictionary = parsed.arrays.get(h, {})
	if a.is_empty():
		return "?"
	if int(a.a[8]) == 0:
		if (a.parts as Dictionary).size() < g.limit:
			return "?"
		var bones := {}
		for part: PackedByteArray in a.parts.values():
			bones[part.decode_u16(AURA_P_BONE)] = true
		var want := {}
		for slot in g.slots:
			want[slot] = true
		if bones != want or a.parts.size() != g.limit:
			return "particles on %s x %d, the port's %s x %d" % [bones.keys(), a.parts.size(), g.slots, g.limit]
		var bad := _aura_array(table, a, g)
		return "." if bad == "" else bad
	if not tasks.has(int(a.a[8]) - CAP_DATA):
		return "?"
	var data: PackedByteArray = (tasks[int(a.a[8]) - CAP_DATA] as PackedByteArray).slice(CAP_DATA)
	if data.decode_u32(AURA_G_FLAGS) == 0:        # the task made, its data not written yet
		return "?"
	var row := table.slice(AURA_ROW * g.cls, AURA_ROW * (g.cls + 1))
	for r in AURA_G_ROW:
		if data.decode_u32(r[0]) != row.decode_u32(r[1]):
			return "class %d: the group's row +0x%x differs" % [g.cls, r[1]]
	var differs := _aura_array(table, a, g)
	if differs != "":
		return differs
	var set_id := data.decode_u16(AURA_G_SET)
	if FighterFx.set_slots(set_id, resource) != g.slots:
		return "slots %s, the game's set %x" % [g.slots, set_id]
	if data.decode_s32(AURA_G_LIMIT) != g.limit or g.emitting and data.decode_float(AURA_G_TIME) != g.time:
		return "limit %d time %f, the game %d %f" % [g.limit, g.time, data.decode_s32(AURA_G_LIMIT), data.decode_float(AURA_G_TIME)]
	if data.decode_u32(AURA_G_FLAGS) & AURA_FLAG_BITS != g.flags & AURA_FLAG_BITS:
		return "flags %x, the game %x" % [g.flags, data.decode_u32(AURA_G_FLAGS)]
	var ahead := data.decode_s32(AURA_G_EMITTED) - g.emitted
	if ahead < -1:
		return "%d particles made, the game %d" % [g.emitted, data.decode_s32(AURA_G_EMITTED)]
	return "<" if ahead < 0 else ""


## A new aura light of the port against the game's light task at `at`: "" equal, "?" not in this frame yet.
func _aura_light(tasks: Dictionary, at: int, lt: EffectLights.Light, sl: StageLights, owner: int) -> String:
	if not tasks.has(at):
		return "?"
	var t: PackedByteArray = tasks[at]
	var hsv := [(sl.lights[lt.li] as PackedByteArray).decode_float(0xa0), lt.sat, lt.val]
	var game := [t.decode_float(AURA_L_HSV), t.decode_float(AURA_L_HSV + 4), t.decode_float(AURA_L_HSV + 8)]
	if t.decode_s32(AURA_L_KIND) != lt.kind or t.decode_s32(AURA_L_LIFE) != lt.life or hsv != game \
			or t.decode_u32(AURA_L_OWNER) != owner:
		return "light kind %d life %d hsv %s, the game %d %d %s owner %x" % [lt.kind, lt.life, hsv,
				t.decode_s32(AURA_L_KIND), t.decode_s32(AURA_L_LIFE), game, t.decode_u32(AURA_L_OWNER)]
	return ""


func _aura_capture() -> void:
	if OS.get_environment("SC3_AURA_CAPTURE") == "":
		print("aura capture check skipped (SC3_AURA_CAPTURE not set)")
	else:
		for path in OS.get_environment("SC3_AURA_CAPTURE").split(","):
			_aura_run(path)


func _aura_run(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var table := Marshalls.base64_to_raw(cap.classes)
	blocks.clear()
	for k in cap.get("blocks", {}):
		blocks[k.hex_to_int()] = Marshalls.base64_to_raw(cap.blocks[k])
	var b := BoutHarness.new_bout()
	var m := b.m
	m.w8(MotionVM.P1 + MotionVM.F_SLOT, 0)
	if not m.has(MotionVM.g(MotionVM.G_SCENE), 4):
		m.alloc(MotionVM.g(MotionVM.G_SCENE), 4)
	m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	var sl := StageLights.new()
	sl.reset()
	var fx := _fx()
	fx.fighter_id = int(cap.ids[0])
	fx.resource_id = int(cap.ids[1])
	fx.lights = EffectLights.new(sl, m)
	fx.owner = MotionVM.P1
	var from := 0                                 # the frame counter less the steps at the first frame
	var clock := -1                               # the steps the game had made: the other side's count, which no level change resets
	var seen := [null, null, null, null]         # per slot (3 groups, the light): the game's [handle, level] at the last clean frame
	var kept := [null, null, null, null]         # ... and the port's object then
	var pending := {}                             # slot -> [id, the port's object] not in the capture's tasks yet
	var levels := {}
	var made := {frames = 0, groups = 0, before = 0, arrays = 0, lights = 0, never_listed = 0, early = 0}
	var fails: Array = []
	for fr: Dictionary in cap.frames:
		var c := int(fr.counter)
		if not fr.has("aura"):
			continue
		var w := Marshalls.base64_to_raw(fr.aura)
		var level := w.decode_s32(0)
		if clock < 0:                             # the capture starts with no aura: take the game's count
			fx.aura_level = level
			fx.aura_t = w.decode_float(16)
			clock = int(w.decode_float(AURA_BLOCK + 16))
			from = c - clock
			continue
		var steps := int(w.decode_float(AURA_BLOCK + 16)) - clock
		clock += steps
		var late: int = c - from - clock              # a frame can be read before its aura's step: a step behind the frame counter
		if absi(late) > 1 or w.decode_s32(AURA_BLOCK) != 0:
			fails.append("%d: %d steps behind the frame counter, the other side at level %d" % [c, late, w.decode_s32(AURA_BLOCK)])
		if steps == 0:
			made.early += 1
			continue
		for k in steps:                           # the steps before a level change are the old level's: the count starts at 0 with it
			fx.aura_step(fx.aura_level if level != fx.aura_level and k < steps - int(w.decode_float(16)) else level)
			fx.sprites.step(_blade, _blade, _ground, fx.sprite_vectors)
		if not fr.clean:
			continue
		made.frames += 1
		levels[level] = true
		if fx.aura_t != w.decode_float(16):
			fails.append("%d: count %f, the game %f" % [c, fx.aura_t, w.decode_float(16)])
			fx.aura_t = w.decode_float(16)
		var parsed := _cap_frame(table, fr)
		var tasks := {}
		for t: Dictionary in fr.tasks + fr.get("effects", []):
			tasks[int(t.addr)] = Marshalls.base64_to_raw(t.bytes)
		for i in 4:
			var h := w.decode_u32(4 + 4 * i if i < 3 else 20)
			var id: Variant = [h, level] if h != 0 else null
			var port: Variant = fx.aura_groups[i] if i < 3 else fx.aura_light
			if (port != null) != (h != 0):
				fails.append("%d level %d slot %d: port %s, the game's handle %x" % [c, level, i, port, h])
			elif (id != seen[i]) != (port != kept[i]):
				fails.append("%d level %d slot %d: new here %s, in the game %s" % [c, level, i, port != kept[i], id != seen[i]])
			elif id != seen[i]:
				made.never_listed += int(pending.has(i))
				pending.erase(i)
				if h != 0:
					pending[i] = [id, port]
			if pending.has(i) and pending[i][0] == id and pending[i][1] == port:
				var bad := _aura_group(table, parsed, tasks, h, port, fx.resource_id) if i < 3 \
						else _aura_light(tasks, h - CAP_DATA, port, sl, int(cap.fighters[0]))
				if bad != "?":
					pending.erase(i)
					if bad == "" or bad == "<":
						made["groups" if i < 3 else "lights"] += 1
						made.before += int(bad == "<")
					elif bad == ".":
						made.arrays += 1
					else:
						fails.append("%d level %d slot %d: %s" % [c, level, i, bad])
			seen[i] = id
			kept[i] = port
	print(("aura capture: %d clean frames, levels %s, %d groups (%d read before their run), %d emitted arrays and %d lights equal, %d replaced before "
			+ "the capture showed them, %d frames read before the step, %d differences") % [made.frames, levels.keys(), made.groups, made.before, made.arrays, made.lights,
			made.never_listed + pending.size(), made.early, fails.size()])
	for f in fails.slice(0, 20):
		print("  ", f)
	check(made.groups > 0 and (levels.has(1) and levels.has(4) and made.lights > 0 or levels.has(5) and levels.has(6)),
			"the capture holds a Soul Charge or the held levels 5 and 6, which make no light")
	check(made.before * 4 <= made.groups, "the groups run in the frame that makes them (%d of %d had not when read)" % [made.before, made.groups])
	check(fails.is_empty(), "the stun aura steps as in the capture")


## A floor bounce (FUN_0020d8d8 -> FUN_001bfda8): the move old + (v0 + F k) dt (old the head before the jitter) cast from the
## jittered old head old1 hit the floor at a point of that segment; the velocity became the step reflected on the floor's
## normal (its length kept, no drag) and the head that point + v1. The capture holds no collision table, so the check is the
## geometry: the point head - v1 on the segment, |v1| = |step|. Returns "" when it holds, else what is off.
func _cap_bounce(old: Vector3, old1: Vector3, head: Vector3, v0: Vector3, v1: Vector3, fv: Vector3, dt: float, still: bool) -> String:
	var hit := head - v1
	var a := old - old1 + (Vector3.ZERO if still else v0 * dt)
	var b := fv * dt
	var d := hit - old1
	var t := 0.0
	var u := 0.0                                     # t k
	if b == Vector3.ZERO:
		t = d.dot(a) / a.length_squared() if a != Vector3.ZERO else 0.0
	else:                                            # least squares of d = t a + u b
		var aa := a.dot(a)
		var ab := a.dot(b)
		var bb := b.dot(b)
		var det := aa * bb - ab * ab
		if absf(det) < 1e-12:
			return "degenerate step %s / force %s" % [a, b]
		t = (d.dot(a) * bb - d.dot(b) * ab) / det
		u = (d.dot(b) * aa - d.dot(a) * ab) / det
	if (d - a * t - b * u).length() > 1e-3:
		return "point %s off the step %s from %s" % [hit, a, old1]
	if t < -1e-4 or t > 1.0 + 1e-4:
		return "point at %f of the step" % t
	var k := u / t if absf(t) > 1e-6 else 0.0
	if b != Vector3.ZERO and absf(t) > 1e-6 and (k < FighterSprites.FORCE_LO - 1e-3 or k > 1.0 + 1e-3):
		return "force factor %f" % k
	var step := a + b * k
	if absf(v1.length() - step.length()) > 1e-3 * maxf(1.0, step.length()):
		return "|v1| %f, |step| %f" % [v1.length(), step.length()]
	return ""


## Every particle of the pair kept its life (and there is one): frame N + 1 was read inside the array's update.
func _cap_unspent(A0: Dictionary, A1: Dictionary) -> bool:
	var n := 0
	for off in A1.parts:
		if not A0.parts.has(off):
			continue
		var a: PackedByteArray = A0.parts[off]
		var b: PackedByteArray = A1.parts[off]
		if a.decode_float(0x18) == 0.0:
			continue
		if a.decode_float(0x14) != b.decode_float(0x14):
			return false
		n += 1
	return n > 0


func _cap_pair(f0: Dictionary, f1: Dictionary, stats: Dictionary, fails: Array, order: Dictionary, skipped: Dictionary,
		born: Dictionary) -> void:
	for addr in f1.arrays:
		if not f0.arrays.has(addr):
			continue
		var A0: Dictionary = f0.arrays[addr]
		var A1: Dictionary = f1.arrays[addr]
		if int(A0.a[9]) != int(A1.a[9]) or int(A1.cls) < 0:
			continue
		var cls: int = A1.cls
		var bl := _cap_blocks(cls, int(A1.a[4]), int(A1.a[5]))
		if bl.is_empty():
			skipped.no_blocks += 1
			continue
		var blk: Dictionary = bl[0]
		var fo: Array = bl[1]
		var flags0: int = A0.a[6]
		var flags: int = A1.a[6]
		var h0: int = A0.a[3]
		var h1: int = A1.a[3]
		var dt: float = f1.get("dt", 1.0)
		var w := (h0 - 1) & 15                        # FUN_0020d8d8 writes slot (head - 1) even when 0x400000 holds the head
		var key := "0x%x%s" % [cls, "" if bl[2] else "*"]
		var st: Array = stats.get(key, [0, 0])
		var bad := func(what: String) -> void:
			fails.append("class 0x%x array %x: %s" % [cls, addr, what])
			st[1] += 1
		if flags0 & FighterSprites.F_HOLD != 0 and (w <= 1 or h0 == 1):
			skipped.held += 1                         # a held head gives no clock for the pair
			continue
		if h1 != w:                                   # the fighter counter is not in step with the sprite tasks: only pairs
			skipped.not_one_step += 1                 # one array update apart are compared
			continue
		# PINE can stop the EE inside FUN_0020d8d8 (the head written, the particles not yet): then frame N + 1 shows the head
		# moved and no life spent, and the pair after it two steps of life for one of the head
		var lives := 0
		var mid := false
		for off in A1.parts:
			var q1: PackedByteArray = A1.parts[off]
			if not A0.parts.has(off) or q1.decode_u16(0x10) != 0:
				continue
			var q0: PackedByteArray = A0.parts[off]
			var spent := q0.decode_float(0x14) - q1.decode_float(0x14)
			var rate := -q0.decode_float(0x18) * dt
			if rate <= 0.0 or q1.decode_float(0x14) <= 0.0:
				continue
			lives += 1
			if absf(spent - 2.0 * rate) < 1e-3 * maxf(rate, 1.0):
				mid = true
			elif absf(spent) < 1e-6:
				lives -= 1
		if mid or (lives == 0 and not A1.parts.is_empty() and A0.parts.size() > 0 and _cap_unspent(A0, A1)):
			skipped.mid_update += 1
			continue
		var ks: Array = []
		var rules := _cap_rules(born.table, A0)
		for off in A1.parts:
			var p1: PackedByteArray = A1.parts[off]
			if not A0.parts.has(off) or p1.decode_u16(0x10) != 0:
				continue
			var p0: PackedByteArray = A0.parts[off]
			if p1.decode_float(0x14) >= p0.decode_float(0x14) or p1.decode_float(0x14) <= 0.0 or p0.decode_float(0x18) == 0.0 or \
					p1.decode_float(0x18) != p0.decode_float(0x18):
				skipped.respawned += 1                    # the life went up, is out or runs at another rate: another particle
				continue
			var still := false                            # a channel without a rate changed: the record holds another particle
			for k in range(1, 8):
				if p0.decode_float(0x18 + 8 * k) == 0.0 and p0.decode_float(0x14 + 8 * k) != p1.decode_float(0x14 + 8 * k) and \
						p1.decode_float(0x18 + 8 * k) == 0.0:
					still = true
			if still or p0.decode_s16(0x12) != p1.decode_s16(0x12) or p0.decode_u16(0x10) != 0:   # new at N: the group may still be writing it
				skipped.respawned += 1
				continue
			if skipped.mid_channels < CAP_TORN and _cap_torn(blk, p0, p1, dt):
				skipped.mid_channels += 1                 # frame N read between two channels of this particle
				continue
			st[0] += 1
			var id := [addr, A1.a[9], off, p1.decode_float(0x18)]
			if rules >= 0 and not born.seen.has(id):
				born.seen[id] = true
				born.classes["0x%x" % rules] = int(born.classes.get("0x%x" % rules, 0)) + 1
				var why := _cap_born(rules, p1, float(fo[1]))
				if why != "":
					bad.call("@%x born with %s" % [off, why])
			for k in 8:
				var b: Array = blk.ch[k]
				var r := FighterSprites.channel_step(p0.decode_float(0x14 + 8 * k), p0.decode_float(0x18 + 8 * k), b[0], b[2],
						(int(blk.wrap) >> k) & 1 != 0, (int(blk.bounce) >> k) & 1 != 0, dt)
				if absf(r.x - p1.decode_float(0x14 + 8 * k)) > 1e-4 or absf(r.y - p1.decode_float(0x18 + 8 * k)) > 1e-4:
					bad.call("@%x channel %d: %s -> %s, port %s" % [off, k, Vector2(p0.decode_float(0x14 + 8 * k),
							p0.decode_float(0x18 + 8 * k)), Vector2(p1.decode_float(0x14 + 8 * k), p1.decode_float(0x18 + 8 * k)), r])
			var old := _cap_vec(p0, 0x60 + 16 * h0)
			var head := _cap_vec(p1, 0x60 + 16 * w)
			var jit := _cap_vec(p1, 0x60 + 16 * h0) - old
			var amp := 0.0
			if flags & FighterSprites.F_JITTER:
				amp = FighterSprites.JITTER[1]
			elif flags & FighterSprites.F_FOLLOW and flags & FighterSprites.F_JITTER_FINE:
				amp = FighterSprites.JITTER_FINE[1]
			if absf(jit.x) > amp + 1e-4 or absf(jit.y) > amp + 1e-4 or absf(jit.z) > amp + 1e-4:
				bad.call("@%x old head moved %s (jitter %f)" % [off, jit, amp])
			if flags & FighterSprites.F_FOLLOW:
				var tgt: int = A1.a[7]
				if tgt == 0:
					var who: Array = follow_fx.get(int(A1.a[10]), [])
					var vv: Array = (who[0] as FighterFx).sprite_vectors(p1.decode_s16(0x12)) if not who.is_empty() else []
					if vv.is_empty():
						skipped.bone_follow += 1
						continue
					var hitm := false
					for pair in [[f1, "mats_now"], [f0, "mats_before"]]:
						var ms: Array = (pair[0] as Dictionary).mats.get(who[1], [])
						if int(vv[0]) >= ms.size():
							continue
						var m: Transform3D = ms[int(vv[0])]
						var pt := (m * (vv[2] as Vector3)).lerp(m * (vv[1] as Vector3), p1.decode_float(0x2c))
						if head.distance_to(old.lerp(pt, p1.decode_float(0x24))) < 1e-3:
							order[pair[1]] += 1
							hitm = true
							break
					if not hitm:
						bad.call("@%x bone follow (slot %d): head %s, old %s, ch2 %f ch3 %f" % [off, p1.decode_s16(0x12), head, old,
								p1.decode_float(0x24), p1.decode_float(0x2c)])
					continue
				var t2 := p1.decode_float(0x24)
				var hit := false
				for pair in [[f1, "now"], [f0, "before"]]:
					var pts: Dictionary = (pair[0] as Dictionary).points
					if pts.has(tgt) and head.is_equal_approx(old.lerp(pts[tgt], t2)):
						order[pair[1]] += 1
						hit = true
						break
				var on: Array = f1.live.get(tgt, [0, 0])     # the pool read between the point's step and the array's: the point it had
				var bones: Array = f1.mats.get((follow_fx.get(on[0], [null, ""]) as Array)[1], []) if not hit else []   # next, its slot's origin
				if on[1] < bones.size() and head.distance_to(old.lerp((bones[on[1]] as Transform3D).origin, t2)) < 1e-3:
					order.point_late += 1
					hit = true
				if not hit:
					bad.call("@%x follow: head %s, old %s, ch2 %f, point %s" % [off, head, old, t2, f1.points.get(tgt)])
				continue
			var v0 := _cap_vec(p0, 0x160)
			var v1 := _cap_vec(p1, 0x160)
			if flags & FighterSprites.F_BOUNCE and p1.decode_float(0x194) != p0.decode_float(0x194):
				var why := _cap_bounce(old, _cap_vec(p1, 0x60 + 16 * h0), head, v0, v1, fo[0], dt, flags0 & FighterSprites.F_STILL != 0)
				if p1.decode_float(0x194) != p0.decode_float(0x194) - 1.0:
					why = "bounces %f -> %f" % [p0.decode_float(0x194), p1.decode_float(0x194)]
				if why != "":
					bad.call("@%x floor bounce: %s" % [off, why])
				order.bounces += 1
				continue
			if v1 == v0 and v0 != Vector3.ZERO and float(fo[1]) != 1.0:
				skipped.mid_update += 1                   # read between this particle's channels and its motion
				continue
			var d := (head - old) / dt - (Vector3.ZERO if flags0 & FighterSprites.F_STILL else v0)
			var fv: Vector3 = fo[0]
			if fv == Vector3.ZERO:
				if d.length() > 1e-4:
					bad.call("@%x moved %s beyond v" % [off, d])
			else:
				var kk := d.dot(fv) / fv.length_squared()
				if (d - fv * kk).length() > 1e-4 or kk < FighterSprites.FORCE_LO - 1e-4 or kk > 1.0 + 1e-4:
					bad.call("@%x force: d %s, k %f" % [off, d, kk])
				ks.append(kk)
			if not v1.is_equal_approx(v0 * pow(float(fo[1]), dt)):
				bad.call("@%x drag: %s -> %s" % [off, v0, v1])
		for kk in ks:
			if absf(float(kk) - float(ks[0])) > 1e-3:
				bad.call("one force factor per array: %s" % [ks])
				break
		stats[key] = st


## SC3_SCRIPT_FX_CAPTURE = tools/sprite_capture.py `capture --script` captures, comma-separated: what the calls 1001, 1005, 1016,
## 1026 and 2001's face ids make in the game against what the port makes of the same arguments (B03).  The calls are the capture's
## forced ones (`--force --calls`), else SCRIPT_BOUT's, the scenarios `nm_bolt` and `throw_camera`, each on its frame of the motion that makes it.
## 1017: the burst's point, direction and colour by the hit shapes the command found.
## 1005: a new group's class, bone set or 1010 point, count, time, flags and colour.  1016 and 1001: a new flash's or burst's
## particles, their place and direction within the port's spawn rule on the arrays the command found (the frame's step leaves them as
## the previous ones).  The face: every overlay, eyelid mode 4 and brow factor the capture shows is a call's.
const SCRIPT_BOUT := [[0, 0xe9, 3, [1005, 23, 30, 0, 193]], [0, 0xe9, 19, [1016, 1, 90]], [0, 0x178, 31, [1005, 13, 30, 0, 193]],
		[1, 0x2328, 61, [1005, 90, 35, 2, 193]],     # [side, motion, its frame, the call]; from here `throw_camera`'s
		[0, 0xcf, 16, [1017, 20, 2]], [0, 0xcf, 40, [1017, 20, 2]], [0, 0xcf, 64, [1017, 20, 2]], [0, 0xd3, 83, [1017, 20, 2]],
		[0, 0xd3, 83, [1016, 0, 23]], [1, 0xcf, 16, [1017, 20, 2]], [1, 0xcf, 40, [1017, 20, 2]], [1, 0xcf, 64, [1017, 20, 2]],
		[1, 0xd3, 83, [1017, 20, 2]], [1, 0xd3, 83, [1016, 0, 23]]]
const SCRIPT_LATE := 4.0                      # frames after its call a new group may first be read, with every frame read clean
const SCRIPT_TOL := 3e-3                      # m
const SCRIPT_AGE := 100.0                     # channel 0 of a particle not stepped yet
const SCRIPT_P_AGE := 0x14                    # a particle: channel 0, its ring's or point's first place, its speed
const SCRIPT_E_COLOUR := 0x90                 # a ribbon's, quad's or streak's emitter: its colour; a sprite's: its descriptor
const SCRIPT_E_DESC := 0x74
const SCRIPT_E_FIXED := 0x88                   # a burst ribbon's: its entry of the colours FighterSprites.FIXED, SCRIPT_FIXED their table
const SCRIPT_FIXED := 0x439030
const SCRIPT_DATA_SHIFT := 0x600              # A10 - B03, the class table's descriptors
const SCRIPT_FACE := [0x8, 0x2c, 0x30, 0x34]  # the face controller (fighter +0x4630): eyelid mode, brow factor, layer 4's slot and weight
const SCRIPT_BLOW := 0xd                       # 1017's burst: its class, its two colours; a light's place in its task; a hit shape
const SCRIPT_WEAK := 0xd
const SCRIPT_STRONG := 0xc
const SCRIPT_LIGHT_AT := 0x50 + 0x90
const SCRIPT_SHAPE := 0x90
const SCRIPT_SHAPES_AT := 0x10000
const SCRIPT_BROW := 0.1                      # what an expression sets them to
const SCRIPT_NO_SLOT := 0x24


func _script_captures() -> void:
	if OS.get_environment("SC3_SCRIPT_FX_CAPTURE") == "":
		print("script effects check skipped (SC3_SCRIPT_FX_CAPTURE not set)")
		return
	for path in OS.get_environment("SC3_SCRIPT_FX_CAPTURE").split(","):
		_script_capture(path)


func _script_capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var table := Marshalls.base64_to_raw(cap.classes)
	var calls: Array = SCRIPT_BOUT.filter(func(c: Array) -> bool:
			return (cap.frames as Array).any(func(fr: Dictionary) -> bool: return fr.clean and _script_due(fr, c)))
	if cap.has("calls"):
		calls = (cap.calls as Array).map(func(c: Array) -> Array: return [-1, 0, 0, c.map(func(v: float) -> int: return int(v))])
	var out := {found = {}, bad = [], several = 0, gap = 0}   # the call -> how often seen; the differences; frames with more bursts
	                                                 # than a call's; frames not read before this one
	var seen := {}
	var last: Array = []                             # the clean frame before: [counter, matrix arrays]
	var flashes: Array = FighterSprites.FLASH_CLASSES.map(func(k: int) -> int: return int(FighterSprites.CLASSES[k].desc))
	for fr: Dictionary in cap.frames:
		if not fr.clean:
			continue
		out.gap = maxi(int(fr.counter) - int(last[0]) - 1, 0) if not last.is_empty() else 0
		var tasks := {}
		for t: Dictionary in fr.tasks:
			tasks[int(t.addr)] = Marshalls.base64_to_raw(t.bytes)
		var parsed := _cap_frame(table, fr)
		var mats: Array = (fr.arrays as Array).map(func(s: Array) -> Array: return s.map(Marshalls.base64_to_raw))
		var drag: Array = []
		for at: int in parsed.arrays:
			var a: Dictionary = parsed.arrays[at]
			var key := [at, a.a[9]]
			var group: PackedByteArray = tasks.get(int(a.a[8]) - CAP_DATA, PackedByteArray())
			var em: PackedByteArray = tasks.get(int(a.a[11]), PackedByteArray())
			if seen.has(key) or em.is_empty() or not group.is_empty() and group.decode_u32(CAP_DATA + AURA_G_FLAGS) == 0:
				continue                             # seen, or its group made and not written yet
			var desc := em.decode_u32(CAP_DATA + SCRIPT_E_DESC) + SCRIPT_DATA_SHIFT
			if desc in flashes and (a.parts as Dictionary).is_empty():
				continue                             # its group's first step makes the particle
			seen[key] = true
			if desc in flashes:
				_script_flash_at(fr, a, desc, parsed, mats, calls, out)
			elif a.cls == SCRIPT_BLOW and calls.any(func(c: Array) -> bool: return int(c[3][0]) == HitSparks.SCRIPT_HIT):
				_script_blow_at(fr, a, em.slice(CAP_DATA), last, calls, out)
			elif not group.is_empty():
				_script_group(cap, table, fr, a, group.slice(CAP_DATA), em.slice(CAP_DATA), calls, out)
			elif desc == int(FighterSprites.CLASSES[FighterSprites.DRAG_CLASS].desc):
				drag.append(a)
		if not drag.is_empty() and not last.is_empty() and int(last[0]) == int(fr.counter) - 1:
			_script_drag_at(int(fr.counter), drag, mats, last[1], calls, out)
		_script_face(fr, calls, out)
		last = [fr.counter, mats, fr]
	print("script effects %s: %s, %d frames with several calls' sparks" % [path.get_file(), out.found, out.several])
	for line in (out.bad as Array).slice(0, 20):
		print("  ", line)
	check((out.bad as Array).is_empty(), "%s: every effect is what the port makes of its call (%d not)" % [path.get_file(), out.bad.size()])
	for c: Array in calls:
		# an attract bout without `--sound` runs no voice command
		check(out.found.has(str(c[3])) or int(c[3][0]) == 1010 or int(c[3][0]) == 2001 and not (cap.get("sound", false) and _script_shows(c[3])),
				"%s: the call %s is seen" % [path.get_file(), c[3]])


## Whether the frame `fr` stands where the call `c` of a scripted bout is made (a forced one anywhere).
func _script_due(fr: Dictionary, c: Array) -> bool:
	if c[0] < 0:
		return true
	return (fr.motions[c[0]] as Array).any(func(ch: Array) -> bool:
			return int(ch[0]) == c[1] and float(ch[1]) >= c[2] - 1.0 and float(ch[1]) <= c[2] + SCRIPT_LATE)


func _script_group(cap: Dictionary, table: PackedByteArray, fr: Dictionary, a: Dictionary, data: PackedByteArray, em: PackedByteArray,
		calls: Array, out: Dictionary) -> void:
	var side: int = (cap.fighters as Array).map(func(v: float) -> int: return int(v)).find(int(a.a[10]))
	var set_id := data.decode_u16(AURA_G_SET)
	for c: Array in calls:
		if int(c[3][0]) != 1005 or int(c[3][1]) != set_id or not _script_due(fr, c) or c[0] >= 0 and c[0] != side:
			continue
		var fx := _fx()
		fx.fighter_id = int(fr.ids[2 * maxi(side, 0)])
		fx.resource_id = int(fr.ids[2 * maxi(side, 0) + 1])
		fx.command(PackedInt32Array([1010, 3, 1]))
		fx.command(PackedInt32Array(c[3]), Vector3.ZERO)
		var g: FighterSprites.Group = fx.sprites.groups[0]
		if g.cls != a.cls and _aura_array(table, a, g) != "":
			continue                                 # another call's on the same bones
		var late := g.time - data.decode_float(AURA_G_TIME)
		var colour := Color(em.decode_float(SCRIPT_E_COLOUR), em.decode_float(SCRIPT_E_COLOUR + 4), em.decode_float(SCRIPT_E_COLOUR + 8),
				em.decode_float(SCRIPT_E_COLOUR + 12))
		var slots := [-1] if set_id == FighterSprites.FOLLOW_SET else FighterFx.set_slots(set_id, fx.resource_id)
		var differs := _aura_array(table, a, g)
		if late < 0.0 or late > SCRIPT_LATE + out.gap or data.decode_s32(AURA_G_LIMIT) != g.limit or slots != g.slots:
			differs += " time %f limit %d, the game's %f %d" % [g.time, g.limit, data.decode_float(AURA_G_TIME), data.decode_s32(AURA_G_LIMIT)]
		if (g.target != null) != (int(a.a[7]) != 0):
			differs += " a point %s" % (g.target != null)
		if not colour.is_equal_approx(g.colour):
			differs += " colour %s, the game's %s" % [g.colour, colour]
		if differs != "":
			out.bad.append("%d %s:%s" % [fr.counter, c[3], differs])
		out.found[str(c[3])] = int(out.found.get(str(c[3]), 0)) + 1
		return


## [place, speed] of the particles of `a` that no step has moved yet.
func _script_born(a: Dictionary) -> Array:
	var born: Array = []
	for p: PackedByteArray in (a.parts as Dictionary).values():
		if p.decode_float(SCRIPT_P_AGE) == SCRIPT_AGE:
			born.append([_cap_vec(p, 0x60 + 0x10 * int(a.a[3])), _cap_vec(p, 0x160)])
	return born


func _script_flash_at(fr: Dictionary, a: Dictionary, desc: int, parsed: Dictionary, mats: Array, calls: Array, out: Dictionary) -> void:
	for c: Array in calls:
		if int(c[3][0]) != 1016 or desc != int(FighterSprites.CLASSES[FighterSprites.FLASH_CLASSES[c[3][1]]].desc) or not _script_due(fr, c):
			continue
		if (int(c[3][2]) == FighterSprites.FOLLOW_SET) != (int(a.a[7]) != 0):
			continue                                 # 1018's flash
		var fx := _fx()
		fx.command(PackedInt32Array([1010, 3, 1]))
		fx.command(PackedInt32Array(c[3]))
		var g: FighterSprites.Group = fx.sprites.groups[0]
		if int(a.a[6]) != g.flags or int(a.a[2]) != g.limit:
			out.bad.append("%d %s: flags %x x %d, the game's %x x %d" % [fr.counter, c[3], g.flags, g.limit, a.a[6], a.a[2]])
		var places: Array = []
		if int(a.a[7]) != 0:
			places.append(parsed.points.get(int(a.a[7]), Vector3.INF))
		else:
			for s in 4:
				places.append(_cap_vec(mats[s >> 1][s & 1], WorldStep.SLOT * int(c[3][2]) + 0x30))
		var sp: Array = FighterSprites.SPAWNS[int(FighterSprites.CLASSES[g.cls].spawn)]
		for b: Array in _script_born(a):
			if not places.any(func(at: Vector3) -> bool: return at.distance_to(b[0]) < float(sp[0]) + float(sp[1]) + SCRIPT_TOL):
				out.bad.append("%d %s: a particle at %s, off %s" % [fr.counter, c[3], b[0], places])
		out.found[str(c[3])] = int(out.found.get(str(c[3]), 0)) + 1
		return


## A frame's new bursts of 1001: HitSparks._drag's points and direction on one side's arrays hold every particle.
func _script_drag_at(n: int, drag: Array, mats: Array, before: Array, calls: Array, out: Dictionary) -> void:
	var born: Array = []
	for a: Dictionary in drag:
		born.append_array(_script_born(a))
	var call := calls.filter(func(c: Array) -> bool: return int(c[3][0]) == HitSparks.SCRIPT_DRAG)
	if born.is_empty() or call.is_empty():
		return
	if born.size() > HitSparks.DRAG_BURSTS * FighterSprites.DRAG_COUNT:
		out.several += 1
		return
	var most := 0
	for s in 2:
		for pair: Array in [[mats[s][1], before[s][1]], [mats[s][0], mats[s][1]], [before[s][0], before[s][1]]]:
			most = maxi(most, _script_drag_fit(born, pair[0], pair[1]))
	if most != born.size():
		out.bad.append("%d 1001: %d of %d sparks between the ankles along their move" % [n, most, born.size()])
	out.found[str(call[0][3])] = int(out.found.get(str(call[0][3]), 0)) + 1


func _script_drag_fit(born: Array, now: PackedByteArray, last: PackedByteArray) -> int:
	var ends: Array[Vector3] = []
	var back := Vector3.ZERO
	for slot: int in HitSparks.DRAG_SLOTS:
		ends.append(_cap_vec(now, WorldStep.SLOT * slot + 0x30))
		back += (_cap_vec(last, WorldStep.SLOT * slot + 0x30) - ends[-1]) * 0.5
	return _script_spawned(born, FighterSprites.DRAG_CLASS, ends[0], ends[1], back)


## How many of the particles `born` ([place, speed]) a burst of class `cls` along `dir` from a point between `p` and `q` can spawn: the
## speed's direction in the class's cube about `dir`, the place that way from the point by its offset.
func _script_spawned(born: Array, cls: int, p: Vector3, q: Vector3, dir: Vector3) -> int:
	var sp: Array = FighterSprites.SPAWNS[int(FighterSprites.CLASSES[cls].spawn)]
	var fit := 0
	for b: Array in born:
		var d: Vector3 = (b[1] as Vector3).normalized()
		var near_line := false
		for i in 41:
			var at: Vector3 = b[0] - d * (float(sp[0]) + float(sp[1]) * i / 40.0)
			near_line = near_line or at.distance_to(Geometry3D.get_closest_point_to_segment(at, p, q)) < SCRIPT_TOL
		var lo := 0.0                                # d x k lies in the cube for a k
		var hi := INF
		for i in 3:
			var x0: float = dir[i] - (sp[3] as Vector3)[i] - SCRIPT_TOL * 0.1
			var x1: float = x0 + (sp[2] as Vector3)[i] + SCRIPT_TOL * 0.2
			if absf(d[i]) < 1e-9:
				continue
			lo = maxf(lo, minf(x0 / d[i], x1 / d[i]))
			hi = minf(hi, maxf(x0 / d[i], x1 / d[i]))
		if near_line and lo <= hi:
			fit += 1
	return fit


## A new burst of 1017 (HitSparks._script_hit): the hit shapes of the frame before are the ones the command finds.  Its light stands on
## the point, a strong hit's moved by its shock wave (EffectObjects.SHIFT); its colour tells which.
func _script_blow_at(fr: Dictionary, a: Dictionary, em: PackedByteArray, last: Array, calls: Array, out: Dictionary) -> void:
	for c: Array in calls:
		if int(c[3][0]) != HitSparks.SCRIPT_HIT or not _script_due(fr, c) or last.is_empty() or int(last[0]) != int(fr.counter) - 1:
			continue
		var born := _script_born(a)
		if born.is_empty() or not (last[2] as Dictionary).has("shapes"):
			return
		var by := HitSparks.shape_means(_script_shapes(last[2], c[0]), 0, c[3][1])
		var on: Vector3 = HitSparks.shape_means(_script_shapes(last[2], 1 - c[0]), 0, c[3][2])[0]
		var dir: Vector3 = ((by[0] as Vector3) - by[1]).normalized()
		var colour := (em.decode_s32(SCRIPT_E_FIXED) - SCRIPT_FIXED) >> 4
		var weak := colour == SCRIPT_WEAK
		if not weak and colour != SCRIPT_STRONG:
			out.bad.append("%d %s: colour %x" % [fr.counter, c[3], colour])
		var lights: Array = (fr.effects as Array).filter(func(e: Dictionary) -> bool: return e.kind == "light").map(
				func(e: Dictionary) -> Vector3: return _cap_vec(Marshalls.base64_to_raw(e.bytes), SCRIPT_LIGHT_AT))
		var moved := 0.0 if weak else EffectObjects.SHIFT
		var point: Variant = null
		for at: Vector3 in lights:
			if absf(at.distance_to(on) - moved) < SCRIPT_TOL:
				point = at
		if point == null:
			out.bad.append("%d %s: no light %.2f m from the blow's point %s: %s" % [fr.counter, c[3], moved, on, lights])
		elif _script_spawned(born, SCRIPT_BLOW, point, point, dir) != born.size():
			out.bad.append("%d %s: %d of %d sparks from %s along %s: %s" % [fr.counter, c[3], _script_spawned(born, SCRIPT_BLOW, point, point, dir),
					born.size(), point, dir, born])
		out.found[str(c[3])] = int(out.found.get(str(c[3]), 0)) + 1
		return


## A side's captured hit shapes as an owner at address 0.
func _script_shapes(fr: Dictionary, side: int) -> EeMem:
	var raw := Marshalls.base64_to_raw(fr.shapes[side])
	for i in raw.size() / SCRIPT_SHAPE:
		raw.encode_u32(SCRIPT_SHAPE * i + 0x10, SCRIPT_SHAPES_AT + SCRIPT_SHAPE * (i + 1) if SCRIPT_SHAPE * (i + 1) < raw.size() else 0)
	var mem := EeMem.new()
	mem.add(SCRIPT_SHAPES_AT, raw)
	mem.alloc(HitShapes.HIT, 4)
	mem.w32(HitShapes.HIT, SCRIPT_SHAPES_AT if not raw.is_empty() else 0)
	mem.alloc(MotionVM.g(HitTest.TOGGLE), 4)
	mem.w32(MotionVM.g(HitTest.TOGGLE), int(fr.toggle))
	return mem


## What a face call writes: {the word's index in SCRIPT_FACE: its value}, {} nothing (a variant the game refuses).
func _script_words(c: Array) -> Dictionary:
	if int(c[0]) == 1026:
		return {2: float(FaceCtl.EXPRESSION[c[1]]), 3: EeMem.half(c[2])}
	if int(c[2]) >= BoutSound.VARIANTS:
		return {}
	return {0: float(c[2])} if int(c[1]) == 0x4001 else {1: clampf(c[2] / 65535.0, 0.0, 1.0)} if int(c[1]) == 0x4002 else {}


## Whether a voice call leaves a face no expression does: the eyelid mode 4 or a brow factor.
func _script_shows(c: Array) -> bool:
	var w := _script_words(c)
	return w.get(0, 0.0) == 4.0 or w.has(1)


func _script_face(fr: Dictionary, calls: Array, out: Dictionary) -> void:
	for s in 2:
		var b := Marshalls.base64_to_raw(fr.face[s])
		var w := [float(b.decode_s32(SCRIPT_FACE[0])), b.decode_float(SCRIPT_FACE[1]), float(b.decode_s32(SCRIPT_FACE[2])), b.decode_float(SCRIPT_FACE[3])]
		var odd := {0: w[0] == 4.0, 1: absf(w[1] - SCRIPT_BROW) > 1e-6, 2: w[2] != SCRIPT_NO_SLOT, 3: w[2] != SCRIPT_NO_SLOT}
		var told := {}
		for c: Array in calls:
			if int(c[3][0]) != 1026 and int(c[3][0]) != 2001:
				continue
			var want := _script_words(c[3])
			var keys: Array = want.keys().filter(func(k: int) -> bool: return odd[k])
			if not keys.is_empty() and keys.all(func(k: int) -> bool: return absf(want[k] - w[k]) < 1e-6):
				out.found[str(c[3])] = int(out.found.get(str(c[3]), 0)) + 1
				for k: int in keys:
					told[k] = true
		for k: int in odd:
			if odd[k] and not told.has(k) and calls.any(func(c: Array) -> bool: return _script_words(c[3]).has(k) if int(c[3][0]) in [1026, 2001] else false):
				out.bad.append("%d side %d: face word +0x%x = %f, no call's" % [fr.counter, s + 1, SCRIPT_FACE[k], w[k]])
