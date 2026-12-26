extends SceneTree
## Tests of remake/engine/hit_sparks.gd (the hit sparks FUN_001dc878 and its code functions, docs/formats/motion-commands.md 5
## "Hit effects") and of the burst geometry and floor bounce they use (FighterSprites.start_burst, the disc / annulus emitters,
## StagePush.bounce).
##
##   godot --headless --path remake --script res://tests/test_hit_sparks.gd
##
## Code only ([C code]; the arcade's sparks are not captured): the visiting orders and the screen side, the frame load's call
## limit, the shape means, the contact point / direction (layer bits, reverse, the random fallback, the trail stop), each code's
## groups and requests (weak / strong / HIT COLOR, the wave's moved point, combos, the load limit, the spark mesh and its scaled
## direction, codes 2 .. 7, the guard word's colours
## and the dim flash, the replay records), the Legend contact point, the burst groups' emitters, colours and angles, the disc
## and annulus rings, the floor bounce on a one-cell table and the particles' bounce or end.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const SHAPES := 0x1f00000                  # free memory for the synthetic shape lists
const TABLE := 0x1f10000                   # ... and for the collision table
const C := 3                               # the contact (layer) the tests hit
const EPS := 1e-4

var failures := 0


func _initialize() -> void:
	_calls()
	_order()
	_shape_means()
	_contact()
	_strikes()
	_combo_and_load()
	_simple_codes()
	_guard_codes()
	_flash()
	_script_hits()
	_script_drag()
	_legend_point()
	_bursts()
	_disc()
	_annulus()
	_bounce()
	_ring_step()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


func _calls() -> void:
	for c in [[1.0, 1], [0.95, 2], [0.9, 2], [0.85, 3], [0.79999995, 3], [0.79, 4], [0.0, 4]]:
		check(HitSparks.calls(c[0]) == c[1], "load %f: %d calls of codes 1 / 9 (got %d)" % [c[0], c[1], HitSparks.calls(c[0])])


## A bout's memory with P1 the attacker and P2 the defender, both shape lists empty, the globals the sparks read mapped.
func _setup() -> HitSparks:
	var b := BoutHarness.new_bout()
	var m := b.m
	if not m.has(SHAPES):
		m.alloc(SHAPES, 0x1000)
	for a in [OperatorSettings.G_HIT_COLOUR, HitSparks.G_LEGEND_POINT]:
		if not m.has(MotionVM.g(a), 12):
			m.alloc(MotionVM.g(a), 16)
	m.w32(P1 + MotionVM.F_OPP, P2)
	m.w32(P2 + MotionVM.F_OPP, P1)
	m.w8(P1 + MotionVM.F_SLOT, 0)
	m.w8(P2 + MotionVM.F_SLOT, 1)
	for f in [P1, P2]:
		m.w32(f + HitShapes.OWNER + HitShapes.HIT, 0)
		m.w32(f + HitSparks.RECORD, 0)
		for c in HitSparks.CONTACT_COUNT:
			m.w8(f + HitSparks.CONTACTS + c, 0)
			m.w64(f + HitShapes.OWNER + 8 * c, 0)
	var s := HitSparks.new(b.vm, 1)
	s.eye = func() -> Vector3: return Vector3(0, 0, 1)
	return s


## Sphere shapes [owner, layer, this frame's centre, last frame's] linked into their owners' lists (newest first).
func _spheres(m: EeMem, list: Array) -> void:
	for k in list.size():
		var e: Array = list[k]
		var s := SHAPES + 0x90 * k
		var head := (e[0] as int) + HitShapes.OWNER + HitShapes.HIT
		m.w8(s + 0xe, HitTest.SPHERE)
		m.w8(s + 0xf, e[1])
		m.w32(s + 0x10, m.u32(head))
		m.w32(head, s)
		for c in 3:
			m.wf(s + 0x30 + 4 * c, (e[2] as Vector3)[c])
			m.wf(s + 0x40 + 4 * c, (e[3] as Vector3)[c])


## The defender's shape of layer C at (0, 1, 0), the attacker's of layer 0x15 moving +x by 1, the contact's bits naming that
## layer and trail slot 0.
func _standard(s: HitSparks) -> void:
	_spheres(s.m, [[P2, C, Vector3(0, 1, 0), Vector3(0, 1, 0)], [P1, 0x15, Vector3(2, 1, 0), Vector3(1, 1, 0)]])
	s.m.w64(P2 + HitShapes.OWNER + 8 * C, 0x200000)


func _order() -> void:
	var s := _setup()
	var m := s.m
	check(s.order(P2) == HitSparks.ORDER_A, "no attack record: order A")
	m.w32(P2 + HitSparks.RECORD, SHAPES + 0xf00)
	m.w32(P1 + HitSparks.RECORD, SHAPES + 0xf00)
	m.wf(P1 + BoutCamera.F_BODY, 1.0)          # P1 at (1, 0), P2 at (0, 0), the eye at (0, 0, 1): P1 left of P2's line
	m.wf(P1 + BoutCamera.F_BODY + 8, 0.0)
	m.wf(P2 + BoutCamera.F_BODY, 0.0)
	m.wf(P2 + BoutCamera.F_BODY + 8, 0.0)
	check(HitSparks.screen_order(m, Vector3(0, 0, 1)) and not HitSparks.screen_order(m, Vector3(0, 0, -1)),
			"FUN_0022c5b0: the side of the eye")
	check(s.screen_side() == 1, "the screen side 1 with the eye at +z")
	for t in [2, 3]:
		s.camera_type = func() -> int: return t
		check(s.screen_side() == 0, "camera type %d: screen side 0 (FUN_001a6560)" % t)
	s.camera_type = Callable()
	m.w16(SHAPES + 0xf00 + 0x34, HitSparks.ORDER_FLAG)
	check(s.order(P2) == HitSparks.ORDER_A, "+0x34 bit 3, the defender on the screen side: order A")
	check(s.order(P1) == HitSparks.ORDER_B, "+0x34 bit 3, the other side: order B")
	m.w16(SHAPES + 0xf00 + 0x34, 0)
	check(s.order(P2) == HitSparks.ORDER_C and s.order(P1) == HitSparks.ORDER_D, "bit 3 clear: orders C / D")
	for o in [HitSparks.ORDER_A, HitSparks.ORDER_B, HitSparks.ORDER_C, HitSparks.ORDER_D]:
		var seen := {}
		for c in o:
			seen[c] = true
		check(o.size() == HitSparks.CONTACT_COUNT and seen.size() == HitSparks.CONTACT_COUNT, "each order visits 19 contacts once")


func _shape_means() -> void:
	var s := _setup()
	var m := s.m
	_spheres(m, [[P2, 3, Vector3(1, 0, 0), Vector3(0, 0, 0)], [P2, 3, Vector3(3, 2, 0), Vector3(0, 2, 0)],
			[P2, 4, Vector3(9, 9, 9), Vector3(9, 9, 9)]])
	var ab: Array = HitSparks.shape_means(m, P2 + HitShapes.OWNER, 3)
	check((ab[0] as Vector3).is_equal_approx(Vector3(2, 1, 0)) and (ab[1] as Vector3).is_equal_approx(Vector3(0, 1, 0)),
			"spheres of layer 3: the means of +0x30 / +0x40 (%s)" % [ab])
	ab = HitSparks.shape_means(m, P2 + HitShapes.OWNER, 5)
	check(ab[0] == Vector3.ZERO and ab[1] == Vector3.ZERO, "no shape of the layer: zero")
	var cap := SHAPES + 0x90 * 3                # a capsule: its end-point pairs +0x40 / +0x50 and +0x60 / +0x70
	m.w8(cap + 0xe, 1)
	m.w8(cap + 0xf, 7)
	m.w32(cap + 0x10, m.u32(P2 + HitShapes.OWNER + HitShapes.HIT))
	m.w32(P2 + HitShapes.OWNER + HitShapes.HIT, cap)
	var pts := [Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(0, 4, 0), Vector3(0, 4, 2)]
	for k in 4:
		for c in 3:
			m.wf(cap + 0x40 + 0x10 * k + 4 * c, (pts[k] as Vector3)[c])
	for t in 2:
		m.w32(MotionVM.g(HitTest.TOGGLE), t)
		ab = HitSparks.shape_means(m, P2 + HitShapes.OWNER, 7)
		var now := Vector3(1, 0, 0) if t == 0 else Vector3(0, 4, 1)
		var last := Vector3(0, 4, 1) if t == 0 else Vector3(1, 0, 0)
		check((ab[0] as Vector3).is_equal_approx(now) and (ab[1] as Vector3).is_equal_approx(last),
				"capsule, toggle %d: the pair DAT_00424a84 picks, the other last frame's (%s)" % [t, ab])


func _contact() -> void:
	var s := _setup()
	_standard(s)
	var trails: Array = []
	s.on_trail_hit = func(o: int, slot: int) -> void: trails.append([o, slot])
	var pd: Array = s.contact(P2, C, false, true)
	check((pd[0] as Vector3).is_equal_approx(Vector3(0, 1, 0)), "the point: the defender's shapes of layer c (%s)" % [pd[0]])
	check((pd[1] as Vector3).is_equal_approx(Vector3(1, 0, 0)), "the direction: the attacker's layer 0x15 moving (%s)" % [pd[1]])
	check(trails == [[P1, 0]], "bits 0x200000: the attacker's trail slot 0 stopped (%s)" % [trails])
	pd = s.contact(P2, C, true, false)
	check((pd[1] as Vector3).is_equal_approx(Vector3(-1, 0, 0)) and trails.size() == 1, "reversed, no trail stop")
	s.m.w64(P2 + HitShapes.OWNER + 8 * C, 0x40000)  # layer 0x12 (no shape of it): a zero move, the random fallback
	pd = s.contact(P2, C, false, true)
	var d: Vector3 = pd[1]
	check(d != Vector3.ZERO and absf(d.x) <= 1.0 and absf(d.y) <= 1.0 and absf(d.z) <= 1.0,
			"no move: random 2r - 1 per axis (FUN_00213d98, %s)" % [d])
	check(trails.size() == 2 and trails[1] == [P1, 0x17], "bits 0x40000: trail slot 0x17 (%s)" % [trails])
	s.m.w64(P2 + HitShapes.OWNER + 8 * C, 0)        # no layer bits: the defender's own move
	_spheres(s.m, [[P2, C, Vector3(0, 1, 2), Vector3(0, 1, 0)]])
	pd = s.contact(P2, C, false, false)
	check((pd[1] as Vector3).is_equal_approx(Vector3(0, 0, 1)), "no layer bits: the defender's own shapes (%s)" % [pd[1]])


## Command 1017 (the blows of a throw; regression: no code ran it, the throws hit without a spark).
func _script_hits() -> void:
	for case in [[1, 0, HitSparks.LIGHT_WEAK, 0xd, 0], [2, 0, HitSparks.LIGHT_STRONG, 0xc, 1], [2, 1, HitSparks.LIGHT_MILD, 0xc, 9]]:
		var s := _setup()
		_standard(s)
		s.m.w32(P2 + HitSparks.F_HIT_CLASS, case[0])
		s.m.w8(MotionVM.g(OperatorSettings.G_HIT_COLOUR), case[1])
		var trails: Array = []
		s.on_trail_hit = func(o: int, slot: int) -> void: trails.append([o, slot])
		var replayed: Array = []
		s.on_replay = func(rec: Array) -> void: replayed.append(rec)
		var want := _setup()
		want.kind_sparks(case[4], Vector3.ZERO, Vector3.RIGHT)
		check(s.script(P1, PackedInt32Array([1017, 0x15, C])), "1017 is HitSparks' own")
		var reqs := s.take_requests()
		var cl := _classes(s)
		check(cl.slice(0, -1) == _classes(want) and cl[-1] == [0xd, 2], "class %d, HIT COLOR %d: kind %d, then the burst 0xd x 2 (%s)" % [
				case[0], case[1], case[4], cl])
		check(_kinds(reqs) == (["light"] if case[0] < 2 else ["wave", "light"]) and reqs[-1].colour == case[2],
				"... the light of the strength, a strong one's wave, no sound (%s)" % [_kinds(reqs)])
		var g: FighterSprites.Group = s.sprites.groups[-1]
		check(g.colour == FighterSprites.FIXED[case[3]] and g.dir.is_equal_approx(Vector3.RIGHT),
				"... the burst's colour %d along the attacker's layer (%s)" % [case[3], g.dir])
		if case[0] < 2:
			check(g.source.point.is_equal_approx(Vector3(0, 1, 0)), "... at the thrown fighter's layer (%s)" % g.source.point)
		check(trails.is_empty() and replayed.is_empty(), "layer 0x15 stops no trail; the replay has the command")
	for by: int in HitSparks.SCRIPT_TRAILS:
		var s := _setup()
		var trails: Array = []
		s.on_trail_hit = func(o: int, slot: int) -> void: trails.append([o, slot])
		s.script(P1, PackedInt32Array([1017, by, C]))
		check(trails == [[P1, HitSparks.SCRIPT_TRAILS[by]]], "layer 0x%x: the attacker's trail stops (%s)" % [by, trails])


## Command 1001 (regression: no code ran it): 16 bursts of class 8 between the ankles, against their move.
func _script_drag() -> void:
	var s := _setup()
	var m := s.m
	var ends := {17: [Vector3(1, 0, 0), Vector3(0, 0, 0)], 21: [Vector3(1, 0, 2), Vector3(0, 0, 2)]}   # slot -> now, last
	for k in 2:
		m.w32(P1 + 0xb94 + 4 * k, P1 + 0x54d0 + 0x4000 * k)
		for slot: int in ends:
			for c in 3:
				m.wf(P1 + 0x54d0 + 0x4000 * k + 0x40 * slot + 0x30 + 4 * c, (ends[slot][k] as Vector3)[c])
	check(s.script(P1, PackedInt32Array([1001])), "1001 is HitSparks' own")
	check(s.sprites.groups.size() == 16 and s.take_requests().is_empty(), "16 bursts and nothing else (%d)" % s.sprites.groups.size())
	var places := {}
	for g: FighterSprites.Group in s.sprites.groups:
		check(g.cls == 8 and g.limit == 2 and g.dir.is_equal_approx(Vector3(-1, 0, 0)), "class 8 x 2 against the move (%s)" % g.dir)
		check(is_equal_approx(g.source.point.x, 1.0) and g.source.point.z >= 0.0 and g.source.point.z <= 2.0, "between this frame's ankles (%s)" % g.source.point)
		places[g.source.point.z] = true
	check(places.size() > 8, "each at a point of its own")
	check(not s.script(P1, PackedInt32Array([1002])), "no other command")


func _classes(s: HitSparks) -> Array:
	var out: Array = []
	for g: FighterSprites.Group in s.sprites.groups:
		out.append([g.cls, g.limit])
	return out


func _kinds(reqs: Array) -> Array:
	var out: Array = []
	for r: Dictionary in reqs:
		out.append(r.kind)
	return out


func _strikes() -> void:
	var s := _setup()
	_standard(s)
	s.m.w8(P2 + HitSparks.CONTACTS + C, 1)
	s.dispatch(P2)
	var r := s.take_requests()
	check(_classes(s) == [[2, 1], [0xd, 2]], "weak code 1: kind 0 (class 2) and a class-0xd burst of 2 (%s)" % [_classes(s)])
	var g: FighterSprites.Group = s.sprites.groups[1]
	check(g.colour == FighterSprites.FIXED[0xd] and g.ribbon and g.weights == FighterSprites.BURST_RIBBON_WEIGHTS,
			"the weak burst: colour 0xd, the ribbon emitter")
	check(g.source.point.is_equal_approx(Vector3(0, 1, 0)) and g.dir.is_equal_approx(Vector3(1, 0, 0)), "the burst's point and bias")
	check(_kinds(r) == ["light"] and r[0].colour == HitSparks.LIGHT_WEAK and r[0].life == HitSparks.LIGHT_LIFE,
			"weak: the light 0x5284a0 only (%s)" % [r])
	check(s.take_requests().is_empty(), "take_requests empties the list")
	for k in 3:                                     # the defender at 0, the attacker at +x
		s.m.wf(P2 + MotionVM.F_POS + 4 * k, 0.0)
		s.m.wf(P1 + MotionVM.F_POS + 4 * k, 2.0 if k == 0 else 0.0)
	for mild in [0, 1]:
		s.clear()
		s.m.w8(MotionVM.g(OperatorSettings.G_HIT_COLOUR), mild)
		s.m.w32(P2 + HitSparks.F_HIT_CLASS, 2)
		s.dispatch(P2)
		r = s.take_requests()
		var kind := 0x16 if mild else 0x15
		check(_classes(s) == [[kind, 1], [0xd, 2]], "strong, HIT COLOR %d: class 0x%x, the burst (%s)" % [mild, kind, _classes(s)])
		check((s.sprites.groups[1] as FighterSprites.Group).colour == FighterSprites.FIXED[0xc], "the strong burst: colour 0xc")
		check(_kinds(r) == ["wave", "light", "sound"] and r[1].colour == (HitSparks.LIGHT_MILD if mild else HitSparks.LIGHT_STRONG) and
				r[2].id == HitSparks.SOUND_STRONG, "strong: the wave, the light, sound 0x30 (%s)" % [_kinds(r)])
		# FUN_002ab300 moves the point (0, 1, 0) by 1/4 along the direction (1, 0, 0) turned to face the opponent: (-1, 0, 0)
		var moved := Vector3(-0.25, 1, 0)
		check(r[0].point.is_equal_approx(moved) and (r[0].basis as Basis).is_equal_approx(StageAnim.euler(0.125, 0.5, 0.0)) and
				r[0].mild == (mild == 1), "strong: the wave's moved point and rotation (%s)" % [r[0]])
		check(r[1].point.is_equal_approx(moved) and r[2].point.is_equal_approx(moved), "the light and the sound at the moved point [quirk]")
		check((s.sprites.groups[0] as FighterSprites.Group).source.point.is_equal_approx(moved) and
				(s.sprites.groups[1] as FighterSprites.Group).source.point.is_equal_approx(moved),
				"the sparks and the burst at the moved point [quirk]")
	s.clear()
	s.m.w8(MotionVM.g(OperatorSettings.G_HIT_COLOUR), 0)
	s.m.w32(P2 + HitSparks.F_HIT_CLASS, 0)
	s.m.w32(P2 + HitSparks.F_STRONG, 1)
	s.dispatch(P2)
	check(_kinds(s.take_requests())[0] == "wave", "+0x3d6c set: strong")
	s.clear()
	s.m.w32(P2 + HitSparks.F_STRONG, 0)
	s.m.w16(P2 + HitSparks.F_FIGHTER_ID, HitSparks.MESH_FIGHTER)
	s.m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.RECORDING)
	var recs: Array = []
	s.on_replay = func(e: Array) -> void: recs.append(e)
	s.dispatch(P2)
	r = s.take_requests()
	check(_kinds(r) == ["light", "mesh", "sound"] and r[1].contact == C and r[2].id == HitSparks.SOUND_MESH and
			recs == [[KoReplay.EV_SPARKS, HitSparks.REPLAY_STRIKE, s.m.u8(P2 + MotionVM.F_SLOT), C, 0]],
			"fighter 0x31: the spark mesh, sound 0xf2; the replay's record (%s, %s)" % [r, recs])
	s.clear()                                       # the record played back: the same effects, no new record
	s.m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.PLAYING)
	s.replay(recs[0][1], P2, recs[0][3], recs[0][4])
	check(_kinds(s.take_requests()) == ["light", "mesh", "sound"] and recs.size() == 1, "its replay: the same requests, no record")
	s.m.w16(MotionVM.g(MotionVM.G_REPLAY), 0)
	s.m.w8(P2 + HitSparks.CONTACTS + C, 9)
	s.clear()
	s.dispatch(P2)
	check(_classes(s) == [[2, 1], [0xd, 2]], "code 9 = code 1")


func _combo_and_load() -> void:
	var s := _setup()
	_standard(s)
	for c in [3, 6, 14, 12, 7]:                     # ORDER_A's first codes after 20
		s.m.w8(P2 + HitSparks.CONTACTS + c, 1)
	s.dispatch(P2)
	check(_classes(s) == [[2, 1], [0xd, 2], [0xd, 2], [0xd, 2], [0xd, 2]], "load 0: 4 calls, the kind on the first (%s)" % [_classes(s)])
	s.clear()
	s.frame_load = 1.0
	s.dispatch(P2)
	check(_classes(s) == [[2, 1], [0xd, 2]], "load 1: one call")
	s.frame_load = HitSparks.FRAME_LOAD
	s.m.w8(P2 + HitSparks.F_COMBO, 1)
	for n in [[2, [[2, 1], [0xd, 1]]], [3, [[2, 1], [0xd, 1]]], [4, [[2, 1]]], [1, [[2, 1], [0xd, 2], [0xd, 2], [0xd, 2], [0xd, 2]]]]:
		s.clear()
		s.m.w32(P2 + HitSparks.F_COMBO_COUNT, n[0])
		s.dispatch(P2)
		check(_classes(s) == n[1], "combo count %d: %s (got %s)" % [n[0], n[1], _classes(s)])


func _simple_codes() -> void:
	var cases := [[2, [[0xb, 3], [5, 12]], HitSparks.LIGHT_2, true, HitSparks.REPLAY_2, false],
		[3, [[0x34, 1], [0x35, 16]], HitSparks.LIGHT_3, true, HitSparks.REPLAY_3, true],
		[4, [[6, 1], [7, 16]], HitSparks.LIGHT_4, true, HitSparks.REPLAY_4, false],
		[5, [[0xb, 3], [5, 12]], HitSparks.LIGHT_5, false, HitSparks.REPLAY_5, false]]
	for e in cases:
		var s := _setup()
		_standard(s)
		var trails: Array = []
		s.on_trail_hit = func(o: int, slot: int) -> void: trails.append([o, slot])
		s.m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.RECORDING)
		var recs: Array = []
		s.on_replay = func(rec: Array) -> void: recs.append(rec)
		s.m.w8(P2 + HitSparks.CONTACTS + C, e[0])
		s.dispatch(P2)
		var r := s.take_requests()
		check(_classes(s) == e[1], "code %d: %s (got %s)" % [e[0], e[1], _classes(s)])
		var want_dir := Vector3(-1, 0, 0) if e[3] else Vector3(1, 0, 0)
		if e[5]:                                    # FUN_002a5740 scales the caller's direction before the bursts [quirk]
			want_dir *= EffectObjects.MESH_SCALE
		for g: FighterSprites.Group in s.sprites.groups:
			check(g.dir.is_equal_approx(want_dir), "code %d: direction %s (got %s)" % [e[0], want_dir, g.dir])
		var kinds := ["mesh", "light"] if e[5] else ["light"]
		check(_kinds(r) == kinds, "code %d: requests %s (got %s)" % [e[0], kinds, _kinds(r)])
		if e[5]:
			check(r[0].dir.is_equal_approx(Vector3(-1, 0, 0)) and r[0].contact == -1, "code 3: the mesh's unscaled direction")
		var light: Dictionary = r[kinds.find("light")]
		check(light.colour == e[2] and light.light_kind == 0, "code %d: its light" % e[0])
		check(recs.size() == 1 and recs[0][0] == KoReplay.EV_SPARKS and recs[0][1] == e[4] and recs[0][3] == C,
				"code %d: replay record kind %d (%s)" % [e[0], e[4], recs])
		var groups := _classes(s)
		s.clear()
		s.m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.PLAYING)
		s.replay(e[4], P2, C, recs[0][4])
		check(_classes(s) == groups and _kinds(s.take_requests()) == kinds and recs.size() == 1,
				"code %d: the record plays the same groups and requests" % e[0])
		check(trails.is_empty(), "code %d: no trail stop (only codes 1 / 9)" % e[0])
		check((s.sprites.groups[0] as FighterSprites.Group).colour == FighterSprites.FIXED[int(FighterSprites.CLASSES[e[1][0][0]].get("fixed", 0))],
				"code %d: the class's own colour" % e[0])


func _guard_codes() -> void:
	# [word, colour, light, reversed, scale, sound, dim]
	var cases := [[0x10, 9, HitSparks.LIGHT_6_9, true, HitSparks.SCALE_6, HitSparks.SOUND_6, false],
		[0x40, 10, HitSparks.LIGHT_6_10, false, HitSparks.SCALE_6, HitSparks.SOUND_6, false],
		[0x56, 10, HitSparks.LIGHT_6_10, false, HitSparks.SCALE_6, HitSparks.SOUND_6, false],
		[0x57, 9, HitSparks.LIGHT_6_9, true, HitSparks.SCALE_6, HitSparks.SOUND_6, false],
		[0x41, 11, HitSparks.LIGHT_6_11, false, HitSparks.SCALE_6_SPECIAL, HitSparks.SOUND_6_SPECIAL, true],
		[0x1d, 11, HitSparks.LIGHT_6_11, true, HitSparks.SCALE_6_SPECIAL, HitSparks.SOUND_6_SPECIAL, true]]
	for code in [6, 7]:
		var s := _setup()
		_standard(s)
		s.m.w8(P2 + HitSparks.CONTACTS + C, code)
		s.m.w16(P1 + HitSparks.F_WEAPON_KIND, 0)
		s.dispatch(P2)
		check(s.sprites.groups.is_empty() and s.take_requests().is_empty(), "code %d, word 0: nothing" % code)
		for e in cases:
			s.clear()
			s.m.w16(P1 + HitSparks.F_WEAPON_KIND, e[0])
			s.dispatch(P2)
			var r := s.take_requests()
			check(_classes(s) == [[0x26, 2], [0x25, 3], [0xb, 3], [5, 16]], "code %d word 0x%x: the groups (%s)" % [code, e[0], _classes(s)])
			var gs: Array = s.sprites.groups
			for k in 2:
				var g: FighterSprites.Group = gs[k]
				check(g.colour == FighterSprites.FIXED[e[1]] and is_equal_approx(g.size_scale, e[4]),
						"code %d word 0x%x: class 0x%x colour %d, scale %f" % [code, e[0], g.cls, e[1], e[4]])
			check((gs[2] as FighterSprites.Group).colour == FighterSprites.FIXED[2] and is_equal_approx((gs[2] as FighterSprites.Group).size_scale, 1.0),
					"class 0xb: its own colour 2, scale 1")
			check((gs[0] as FighterSprites.Group).burst and (gs[1] as FighterSprites.Group).annulus and (gs[2] as FighterSprites.Group).disc and
					(gs[3] as FighterSprites.Group).quad, "the emitters: burst, annulus, disc, quad")
			var want_dir := Vector3(-1, 0, 0) if e[3] else Vector3(1, 0, 0)
			check((gs[0] as FighterSprites.Group).dir.is_equal_approx(want_dir), "code %d word 0x%x: direction %s" % [code, e[0], want_dir])
			var kinds := ["dim", "light", "sound"] if e[6] else ["light", "sound"]
			check(_kinds(r) == kinds, "code %d word 0x%x: requests %s (got %s)" % [code, e[0], kinds, _kinds(r)])
			var light: Dictionary = r[kinds.find("light")]
			check(light.colour == e[2] and light.light_kind == 1 and r[-1].id == e[5], "code %d word 0x%x: light kind 1, sound 0x%x" % [code, e[0], e[5]])
			if e[6]:
				check(r[0].side == 1 and r[0].flash == HitSparks.DIM_FLASH, "the dim flash of the defender's side")


## FUN_00212320 (the battle rules 0x15 / 0x53's sparks, console only): spark kind 0 at the current array's slot, the weak
## light, record kind 7; played back the same with no new record.
func _flash() -> void:
	var s := _setup()
	var m := s.m
	var at := P2 + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE * m.s32(P2 + 0xb90) + WorldStep.SLOT * 5 + 0x30
	m.wf(at, 1.5)
	m.wf(at + 4, 2.0)
	m.wf(at + 8, -3.0)
	m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.RECORDING)
	var recs: Array = []
	s.on_replay = func(e: Array) -> void: recs.append(e)
	s.flash(P2, 5)
	var r := s.take_requests()
	var want := _classes(s)
	check(want.size() == HitSparks.KINDS[0].size() and (s.sprites.groups[0] as FighterSprites.Group).source.point.is_equal_approx(
			Vector3(1.5, 2.0, -3.0)), "the flash: kind 0's groups at slot 5 (%s)" % [want])
	check(_kinds(r) == ["light"] and r[0].colour == HitSparks.LIGHT_WEAK, "the flash: the weak light")
	check(recs == [[KoReplay.EV_SPARKS, HitSparks.REPLAY_FLASH, 1, 5, 0]], "the flash's record (%s)" % [recs])
	s.clear()
	m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.PLAYING)
	s.replay(HitSparks.REPLAY_FLASH, P2, 5, 0)
	check(_classes(s) == want and recs.size() == 1, "the flash played back")
	m.w16(MotionVM.g(MotionVM.G_REPLAY), 0)


func _legend_point() -> void:
	var s := _setup()
	_standard(s)
	var at := MotionVM.g(HitSparks.G_LEGEND_POINT)
	s.m.w8(P2 + HitSparks.CONTACTS + C, 1)
	s.m.w16(MotionVM.g(HitReact.G_MODE_ID), HitSparks.MODE_LEGEND)
	s.m.w32(MotionVM.g(MotionVM.G_HUMAN), P2)
	s.dispatch(P2)
	check(s.m.f32(at + 4) == 0.0, "the human's own contact: no point (FUN_002fc550)")
	s.m.w32(MotionVM.g(MotionVM.G_HUMAN), P1)
	s.dispatch(P2)
	check(Vector3(s.m.f32(at), s.m.f32(at + 4), s.m.f32(at + 8)).is_equal_approx(Vector3(0, 1, 0)), "mode 0x1b: the contact point into 0x482200")
	s.m.wf(at + 4, 0.0)
	s.m.w16(MotionVM.g(HitReact.G_MODE_ID), 0)
	s.dispatch(P2)
	check(s.m.f32(at + 4) == 0.0, "other modes: no point")


func _bursts() -> void:
	var sp := FighterSprites.new(3)
	check(sp.start_burst(0x12, 1.0, 1.0, 1, -1, Vector3.ZERO, Vector3.ZERO) == null, "the streak emitter needs bones: no group")
	check(sp.start_burst(0xd, 1.0, 1.0, 1, -1, Vector3.ZERO, null) == null, "no point and no 1010 follow: no group")
	check(sp.start_burst(0xd, 1.0, 1.0, 0, -1, Vector3.ZERO, Vector3.ZERO) == null, "count 0: no group")
	var g := sp.start_burst(0x25, 1.0, 0.5, 3, 11, Vector3(0, 1, 0), Vector3(1, 2, 3))
	check(g.annulus and g.ringed and g.limit == 3 and g.slots == [-1] and g.source.ready and g.source.point == Vector3(1, 2, 3),
			"class 0x25: the annulus, 3 particles at a ready point")
	check(is_equal_approx(g.angles.x, -0.25) and g.colour == FighterSprites.FIXED[11] and
			g.size_scale == 0.5, "up: pitch -0.25 turn; colour 11, scale 0.5 (%s)" % [g.angles])
	g = sp.start_burst(0x25, 1.0, 1.0, 1, -1, Vector3(0, 0, 1), Vector3.ZERO)
	check(absf(g.angles.x) < EPS and absf(g.angles.y) < EPS, "along +z: no turn (%s)" % [g.angles])
	g = sp.start_burst(0x25, 1.0, 1.0, 1, -1, Vector3(1, 0, 0), Vector3.ZERO)
	check(absf(g.angles.x) < EPS and is_equal_approx(g.angles.y, VuTrig.atan_t(1.0, 0.0)), "along +x: the yaw atan(x, z) (%s)" % [g.angles])
	g.colour = FighterSprites.FIXED[11]
	var c := FighterSprites._vcol(g, 3.0)
	check([c.r8, c.g8, c.a8] == [128, 38, 255], "vertex colour: the GS's bytes, alpha 3 at most 255 (%s)" % [c])
	check(FighterSprites.circle_uv(Vector2.ZERO, Vector2.ONE, 0.0).is_equal_approx(Vector2(0.5, 0.0)) and
			FighterSprites.circle_uv(Vector2.ZERO, Vector2.ONE, 0.25).is_equal_approx(Vector2(1.0, 0.5)), "the cell's circle UV")
	var f := FighterSprites.Follow.new()
	g = sp.start_burst(5, 1.0, 1.0, 16, -1, Vector3.ZERO, f)
	check(g.quad and g.source == f and g.flags & FighterSprites.F_BOUNCE, "class 5: the quad emitter on the given point, the floor bounce")
	sp.follow = FighterSprites.Follow.new()
	g = sp.start_burst(0xb, 1.0, 1.0, 3, -1, Vector3.ZERO, null)
	check(g.disc and g.target == sp.follow and g.colour == FighterSprites.FIXED[2], "class 0xb: the disc on the 1010 point, colour 2")
	check(FighterSprites.new(7).rng.same_state(GameRng.seeded(7)),
			"regression: a sprite system draws nothing at its start (the disc list is the boot's own)")


func _particle() -> FighterSprites.Particle:
	var p := FighterSprites.Particle.new()
	p.ch.resize(16)
	p.ring.resize(FighterSprites.RING)
	return p


func _disc() -> void:
	var pts := FighterSprites.disc_points()
	check(pts == FighterSprites.make_disc_points(GameRng.seeded(FighterSprites.DISC_SEED & 0xfff))
			and pts.size() == FighterSprites.DISC_POINTS, "16 points from DISC_SEED's taus88")
	for k in pts.size():
		var q: Vector3 = pts[k]
		var a := TAU * k / FighterSprites.DISC_POINTS
		var l := q.length()
		check(absf(q.z) < EPS and l >= 0.29999998 - EPS and l <= 1.0 + EPS and q.normalized().is_equal_approx(Vector3(-sin(a), cos(a), 0)),
				"disc point %d: (0, 1, 0) turned k / 16 about z, 0.3 .. 1 long (%s)" % [k, q])
	check(is_equal_approx(FighterSprites.disc_angle(0), 1.0 / 16) and is_equal_approx(FighterSprites.disc_angle(14), 15.0 / 16) and
			FighterSprites.disc_angle(15) == FighterSprites.DISC_LAST_ANGLE, "the rim UV angles: the next point's")
	var p := _particle()
	p.half = 2.0
	p.ch[2 * FighterSprites.CH_FOLLOW] = 0.5
	var head := Vector3(1, 2, 3)
	var rim := FighterSprites.disc_rim(pts, p, head)
	check(rim[4].is_equal_approx(head + pts[4]), "no turn: rim = head + point x half x ch2")
	p.ch[2 * FighterSprites.CH_TURN] = 0.25
	rim = FighterSprites.disc_rim(pts, p, head)
	check(rim[0].is_equal_approx(head + Vector3(-pts[0].y, 0, 0)), "ch4 0.25: a quarter turn about z (%s)" % [rim[0]])
	p.ch[2 * FighterSprites.CH_TURN] = 0.0
	p.vel = Vector3(0.25, 0, 0)
	rim = FighterSprites.disc_rim(pts, p, Vector3.ZERO)
	check(rim[0].is_equal_approx(Vector3(0, 0, pts[0].y)), "the velocity as angles: x 0.25 turns (0, 1, 0) to +z (%s)" % [rim[0]])


func _annulus() -> void:
	var p := _particle()
	p.half = 1.0
	var rings := FighterSprites.annulus_rings(p, Vector3.ZERO, Vector3(5, 0, 0))
	var a := TAU * float(FighterSprites.ANNULUS_BAND[1])
	check((rings[0] as PackedVector3Array).size() == FighterSprites.ANNULUS_SEGS and (rings[1] as PackedVector3Array).size() == FighterSprites.ANNULUS_SEGS,
			"two rings of 32")
	var ok := true
	for k in FighterSprites.ANNULUS_SEGS:
		var i: Vector3 = rings[0][k] - Vector3(5, 0, 0)
		var o: Vector3 = rings[1][k] - Vector3(5, 0, 0)
		ok = ok and i.length() < EPS and absf(Vector2(o.x, o.y).length() - sin(a)) < EPS and absf(o.z - (cos(a) - 1.0)) < EPS
	check(ok, "ch2 0: the inner ring at the head, the outer at polar 0.025 turn, moved by (0, 0, -1)")
	p.ch[2 * FighterSprites.CH_FOLLOW] = 1.0
	p.half = 2.0
	rings = FighterSprites.annulus_rings(p, Vector3(0, 0.25, 0), Vector3.ZERO)
	var i0: Vector3 = rings[0][0]
	var b := TAU * float(FighterSprites.ANNULUS_BAND[0])
	var want := StageAnim.euler(0.0, 0.25, 0.0) * ((StageAnim.euler(b / TAU, 0.0, 0.0) * Vector3.BACK + FighterSprites.ANNULUS_OFFSET) * 2.0)
	check(i0.is_equal_approx(want), "ch2 1, half 2, a yaw: the inner ring at polar 0.1 turn, scaled, turned (%s vs %s)" % [i0, want])


## A one-cell table: x and z in -10 .. 10, two floor triangles at y = 0 of surface `surface`.
func _table(sp: StagePush, surface: int) -> void:
	var t := PackedByteArray()
	t.resize(0x200)
	t.encode_float(0x0, 20.0)
	t.encode_float(0x4, -10.0)
	t.encode_float(0xc, 10.0)
	t.encode_s16(0x1c, 1)                      # columns
	t.encode_s16(0x1e, 2)                      # polygons
	t.encode_s16(0x20, 1)                      # cells
	t.encode_u16(0x30, 0)                      # column 0: both ranges cell 0, one cell
	t.encode_u16(0x32, 1)
	t.encode_u16(0x34, 0)
	t.encode_u16(0x36, 1)
	var cell := 0x40
	t.encode_float(cell, -10.0)
	t.encode_float(cell + 4, 10.0)
	t.encode_u16(cell + 8, 0)
	t.encode_u16(cell + 10, 1)
	t.encode_u16(cell + 12, 0xffff)
	var tris := [[Vector3(-10, 0, -10), Vector3(10, 0, -10), Vector3(10, 0, 10)], [Vector3(-10, 0, -10), Vector3(10, 0, 10), Vector3(-10, 0, 10)]]
	for k in 2:
		var p := 0x80 + 0x40 * k
		for v in 3:
			for c in 3:
				t.encode_float(p + 0x10 * v + 4 * c, (tris[k][v] as Vector3)[c])
		t.encode_u32(p + 0xc, surface << 3)
		t.encode_float(p + 0x34, 1.0)          # the normal (0, 1, 0), d 0
	sp.load_table(t, TABLE)


func _bounce() -> void:
	var b := BoutHarness.new_bout()
	var sp := StagePush.new(b.vm)
	check(sp.bounce(Vector3(0, 1, 0), Vector3(0, -1, 0)) == [-1], "no table: -1")
	_table(sp, 0)
	var r := sp.bounce(Vector3(0, 1, 0), Vector3(0.5, -1, 0.2))
	check(r[0] == 1 and (r[1] as Vector3).is_equal_approx(Vector3(0.25, 0, 0.1)) and (r[2] as Vector3).is_equal_approx(Vector3(0.5, 2, 0.2)),
			"a step through the floor: the point and the step reflected (%s)" % [r])
	check(sp.bounce(Vector3(0, 1, 0), Vector3(0, 0.5, 0)) == [0], "above the floor: 0")
	var b2 := BoutHarness.new_bout()
	var sp2 := StagePush.new(b2.vm)
	_table(sp2, StagePush.BOUNCE_NONE)
	check(sp2.bounce(Vector3(0, 1, 0), Vector3(0, -1, 0)) == [0], "class 14: no bounce")
	var b3 := BoutHarness.new_bout()
	var sp3 := StagePush.new(b3.vm)
	_table(sp3, StagePush.BOUNCE_SKIP)
	check(sp3.bounce(Vector3(0, 1, 0), Vector3(0, -1, 0)) == [0], "class 15: skipped by the cast")


func _ring_step() -> void:
	var sp := FighterSprites.new(1)
	var g := FighterSprites.Group.new()
	g.flags = FighterSprites.F_BOUNCE
	var none := func(_s: int) -> Transform3D: return Transform3D.IDENTITY
	var vecs := func(_s: int) -> Array: return []
	var p := _particle()
	p.vel = Vector3(0, -1, 0)
	p.ring[0] = Vector3(0, 0.5, 0)
	p.bounces = 1.0
	var calls: Array = []
	sp.floor_hit = func(a: Vector3, bb: Vector3) -> Array:
		calls.append([a, bb])
		return [0]
	check(sp._ring_step(g, p, 0, 15, Vector3.ZERO, 0.5, none, vecs) and p.vel.is_equal_approx(Vector3(0, -0.5, 0)) and
			p.ring[15].is_equal_approx(Vector3(0, -0.5, 0)) and calls == [[Vector3(0, 0.5, 0), Vector3(0, -0.5, 0)]],
			"no hit: the move and the drag")
	sp.floor_hit = func(_a: Vector3, _b: Vector3) -> Array: return [1, Vector3(0, 0, 0), Vector3(0.1, 0.4, 0)]
	check(sp._ring_step(g, p, 15, 14, Vector3.ZERO, 0.5, none, vecs) and p.vel.is_equal_approx(Vector3(0.1, 0.4, 0)) and
			p.ring[14].is_equal_approx(Vector3(0.1, 0.4, 0)) and p.bounces == 0.0, "a hit: the reflected step, no drag, one bounce spent")
	check(not sp._ring_step(g, p, 14, 13, Vector3.ZERO, 0.5, none, vecs), "a hit with no bounce left ends the particle")
	sp.floor_hit = Callable()
	p.bounces = 1.0
	p.vel = Vector3(0, -1, 0)
	check(sp._ring_step(g, p, 13, 12, Vector3.ZERO, 0.5, none, vecs) and p.vel == Vector3(0, -1, 0) and p.bounces == 0.0,
			"no table (-1): a hit without a turn")
	g.flags = 0
	sp.floor_hit = func(_a: Vector3, _b: Vector3) -> Array:
		calls.append(0)
		return [1, Vector3.ZERO, Vector3.ZERO]
	var n := calls.size()
	check(sp._ring_step(g, p, 12, 11, Vector3.ZERO, 0.5, none, vecs) and calls.size() == n, "without flags 0x20000: no floor cast")
