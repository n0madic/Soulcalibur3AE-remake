extends SceneTree
## Tests of remake/engine/weapon_glare.gd (WeaponGlare: the weapon's glare, GlareMan, docs/formats/model.md 5.10).
##
##   godot --headless --path remake --script res://tests/test_weapon_glare.gd
##
## On hand-made records: the spline (FUN_001033d8's natural cubic, the trapezoid lengths of the cubic tangent in either mode,
## FUN_002942d8's arc lookup, two knots), the target mapping (FUN_00297dd8 / FUN_00297ca0 / FUN_00297980), the parts' order and
## bones (type 1's others on the first part's bone), the 6-frame recompute staggered by the task index, a strip's pairs (the
## centre at the glint, the capped half width, across (point - eye) x tangent), the trail's alphas (0.55, x 0.65 a frame), the
## untwist, a set's active part and fades, the flash's trigger and life, FUN_001e1c20's switch before the step; with res://assets/weapon_0368.glb (make import) the
## real records of Mitsurugi's sword.
##
## With SC3_GLARE_CAPTURE=<absolute path of a tools/glare_capture.py json> (and the worn weapons' glb files in res://assets): the
## parts built from the records against the game's tasks (order, task index, segments, length, mode, rate, speed, alpha, loop),
## then every pair of polls one frame apart (a running part's counter +1, the others +0 or +1, all task reads clean): the port's parts take the first
## poll's state (the words, the vertex blocks, the bone matrix, the flashes), step once on the second poll's eye, shadow and
## bone matrices, and must give the second poll's words, tip, vertex blocks and flash.  Each preview's glare on its own; polls taken
## inside a frame's update and vertex blocks the heap moved in it are left out and counted.  SC3_GLARE_VERBOSE=N prints N differences.

var failures := 0


func _initialize() -> void:
	_spline()
	_target()
	_parts()
	_strip()
	_trail()
	_set_test()
	_flash()
	_depth()
	_switch()
	_immediate()
	_real()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _near(a: float, b: float, eps := 1e-5) -> bool:
	return absf(a - b) <= eps


## WPNMDL's switch in a bout (WeaponGlare.switch_on, FUN_001e1878 [B03] 0x1e1960 .. 0x1e1a4c): the weapon's draw word, Olcadan
## off while the battle loads, battle rules 0x1a / 0xc off while the bout runs.
func _switch() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	var vm := MotionVM.new(m)
	BattleRules.clear(vm)
	var f := MotionVM.P1
	m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_RUN)
	check(not WeaponGlare.switch_on(vm, f, 0), "off while +0x2338 is 0")
	m.w32(f + WeaponGlare.F_WEAPON_SHOWN, 1)
	check(WeaponGlare.switch_on(vm, f, 0), "on while the weapon is drawn")
	for id in WeaponGlare.HIDE_RULES:
		BattleRules.clear(vm)
		BattleRules.add(vm, 1.0, 0, id, 1)
		BattleRules.rebuild(vm)
		check(not WeaponGlare.switch_on(vm, f, 0), "rule 0x%x hides the side's weapon in profile 1" % id)
		check(WeaponGlare.switch_on(vm, MotionVM.P2 + 0, 1) == (m.s32(MotionVM.P2 + WeaponGlare.F_WEAPON_SHOWN) != 0),
				"rule 0x%x leaves the other side" % id)
		m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_LOAD)
		check(WeaponGlare.switch_on(vm, f, 0), "rule 0x%x is read in profile 1 only" % id)
		m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_RUN)
	BattleRules.clear(vm)
	m.w16(f + MotionVM.F_ID, Roster.RANDOM_ID)
	check(WeaponGlare.switch_on(vm, f, 0), "Olcadan's on while the bout runs")
	m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_LOAD)
	check(not WeaponGlare.switch_on(vm, f, 0), "Olcadan's off while the battle loads (profile 2)")
	m.w16(f + MotionVM.F_ID, 1)
	check(WeaponGlare.switch_on(vm, f, 0), "another fighter's on while the battle loads")


## FUN_001e1c20's own switch (WeaponGlare.immediate_on / immediate, B03 0x1e1c88 .. 0x1e1cc0): on with +0x2338 outside the
## profiles 2 / 3, applied before that frame's step, so a part turned off by WPNMDL runs again in the same frame (regression:
## the port waited for WPNMDL's decision after the step, a frame late).
func _immediate() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	var vm := MotionVM.new(m)
	var f := MotionVM.P1
	m.w32(f + WeaponGlare.F_WEAPON_SHOWN, 1)
	for profile in [0, 1, 4]:
		m.w16(MotionVM.g(BattleLoad.G_PROFILE), profile)
		check(WeaponGlare.immediate_on(vm, f), "profile %d: on with the weapon drawn" % profile)
	for profile in [2, 3]:
		m.w16(MotionVM.g(BattleLoad.G_PROFILE), profile)
		check(not WeaponGlare.immediate_on(vm, f), "profile %d (a battle loading): off" % profile)
	m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_RUN)
	m.w32(f + WeaponGlare.F_WEAPON_SHOWN, 0)
	check(not WeaponGlare.immediate_on(vm, f), "+0x2338 = 0: off")
	var bone := func(_b): return Transform3D.IDENTITY
	for asked in [false, true]:
		var g := WeaponGlare.new([{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]])}], {buki_1 = 0})
		var p: WeaponGlare.Part = g.parts[0]
		g.step(true, Vector3(0, 0, 4), Vector3(0, 0, -1), bone)   # the start
		g.step(false, Vector3(0, 0, 4), Vector3(0, 0, -1), bone)  # WPNMDL turns it off after the step
		check(not p.strip_on, "WPNMDL off: every part off")
		var before := p.counter
		if asked:
			g.immediate(true)
			check(p.strip_on, "immediate(true): every part on (FUN_002954c0)")
		g.step(true, Vector3(0, 0, 4), Vector3(0, 0, -1), bone)
		check((p.counter == before + 1) == asked, "%s FUN_001e1c20 the part %s in that frame (counter %d -> %d)"
				% ["with" if asked else "without", "runs" if asked else "stands", before, p.counter])
	var g2 := WeaponGlare.new([{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]])}], {buki_1 = 0})
	g2.immediate(false)
	check(not (g2.parts[0] as WeaponGlare.Part).strip_on, "immediate(false): every part off (FUN_00295528)")


func _spline() -> void:
	var line := WeaponGlare.Spline.new(PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(2, 0, 0)]),
			PackedFloat32Array([0.1, 0.2, 0.3]), 1)
	check(line.b[1].is_zero_approx() and _near(line.total, 2.0) and _near(line.lengths[0], 1.0), "a straight line: B 0, unit segments")
	check(line.locate(1.5) == [1, 0.5] and line.locate(5.0) == [1, 1.0] and line.locate(0.25) == [0, 0.25],
			"the arc lookup and past the end [n - 2, 1]")
	check(_near(line.width(1, 0.5), 0.25) and _near(line.max_width, 0.3), "half widths lerp, the largest kept")
	var bent := PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(1, 1, 0)])
	var lin := WeaponGlare.Spline.new(bent, PackedFloat32Array([0, 0, 0]), 1)
	var cub := WeaponGlare.Spline.new(bent, PackedFloat32Array([0, 0, 0]), 0)
	check(lin.b[1].is_equal_approx(Vector3(-0.25, 0.25, 0)), "B[1] = (A[2] - A[1]) / 4 (%s)" % lin.b[1])
	check(_near(lin.lengths[0], 1.0304237) and _near(lin.lengths[1], 1.0304237) and _near(cub.total, lin.total),
			"the lengths integrate the cubic tangent even in linear mode (%s)" % lin.lengths)
	check(lin.point(0, 0.5).is_equal_approx(Vector3(0.5, 0, 0)) and lin.tangent(0, 0.3).is_equal_approx(Vector3(1, 0, 0)),
			"mode 1: the linear blend, P[s+1] - P[s]")
	check(cub.point(0, 0.5).is_equal_approx(Vector3(0.59375, -0.09375, 0)) and cub.point(1, 1.0).is_equal_approx(Vector3(1, 1, 0)),
			"mode 0: the cubic through the knots (%s)" % cub.point(0, 0.5))
	check(cub.tangent(0, 0.0).is_equal_approx(Vector3(1.25, -0.25, 0)), "mode 0: the derivative")
	var five := PackedVector3Array([Vector3.ZERO, Vector3(1, 0.5, 0), Vector3(2, -0.3, 0.2), Vector3(3, 0.4, 0), Vector3(4, 0, 1)])
	var s5 := WeaponGlare.Spline.new(five, PackedFloat32Array([0, 0, 0, 0, 0]), 0)
	var ok := s5.b[0].is_zero_approx() and s5.b[4].is_zero_approx()
	for i in range(1, 4):
		ok = ok and (s5.b[i - 1] + s5.b[i] * 4.0 + s5.b[i + 1]).is_equal_approx(s5.a[i + 1] - s5.a[i])
	check(ok, "five knots: B[i-1] + 4 B[i] + B[i+1] = A[i+1] - A[i], natural ends")
	var two := WeaponGlare.Spline.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 2, 0)]), PackedFloat32Array([0, 0]), 1)
	check(two.b[0].is_zero_approx() and two.b[1].is_zero_approx() and _near(two.total, 2.0), "two knots: B 0 [L]")


static func _strip_rec(points: Array, extra := {}) -> Dictionary:
	var r := {bone = "buki_1", code = 0, flag = 1, speed = 1.0, rate = 1.0, segments = 5, loop = 0, alpha = 1.0, colour = [0.5, 0.6, 0.7],
			points = points}
	r.merge(extra, true)
	return r


func _target() -> void:
	var g := WeaponGlare.new([{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]])}], {buki_1 = 0})
	var p: WeaponGlare.Part = g.parts[0]
	check(_near(p.spline.total, 1.0), "the test strip is 1 long")
	# prev 0 (+0x150 starts 0): x 0.3 -> f 0.3, 0.1 from the mirror's shift; |0 - 0.5| = 0.5 > 0.3 -> r 1, no push (not past);
	# limited to 0 + 2.6667 / 60, then clamped into 0.05 .. 0.95
	var v := g._target(p, 0.3)
	check(_near(p.prev, 2.6666665 / 60.0) and _near(v, 0.05), "the step limit, then the 5 %% ends (%f, %f)" % [p.prev, v])
	check(_near(p.rate_len, -(3.0 / 60.0) / 6.0), "r = 1: the length rate toward 0, limited (%f)" % p.rate_len)
	p.prev = 0.5
	v = g._target(p, 2.0)                      # f = 2.0 mod 2.8 = 2.0 > 1.4 -> 0.8, - 0.2 = 0.6; dist 0 -> r < 0.35
	check(_near(v, 0.5 + 2.6666665 / 60.0) and _near(p.rate_len, 0.0), "mirrored past length + 0.4; r below 0.35: toward 1 (%f)" % v)
	p.prev = 0.85
	v = g._target(p, 1.06)                     # 0.86, moving away from the middle past its edge (r 0.25): pushed back
	check(_near(v, 0.86 - 2.6666665 / 60.0 * 1.3 * 0.25) and _near(p.prev, v), "past the middle's edge it is pushed back by 1.3 x step x r (%f)" % v)
	v = g._target(p, 1.25)
	check(_near(v, 0.8455556 + 2.6666665 / 60.0), "then limited to a step a frame (%f)" % v)


func _parts() -> void:
	var recs := [
		{type = 1, parts = [_strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]]), _strip_rec([[0, 1, 0, 0.05], [2, 1, 0, 0.05]], {bone = "buki_2", flag = 0})]},
		{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]], {bone = "nothing"})},
		{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [0, 0, 1, 0.05]], {bone = "buki_2"})},
	]
	var g := WeaponGlare.new(recs, {buki_1 = 3, buki_2 = 4})
	check(g.parts.size() == 3, "a part without its bone is left out (%d)" % g.parts.size())
	var f: WeaponGlare.Part = g.parts[1]
	check(f.kind == WeaponGlare.FOLLOW and f.bone == 3 and f.spline.mode == 1 and g._up(f) == g.parts[0],
			"type 1's others: the first part's bone and mode, following it")
	check(g.parts[2].bone == 4 and g.parts[2].index == 2, "the task index counts the parts made")
	var frames := []
	for i in 13:
		g.step(true, Vector3(0, 0, 5), Vector3(0, -1, 0), func(_b): return Transform3D.IDENTITY)
		if (g.parts[2] as WeaponGlare.Part).recompute:
			frames.append(i)
	check(frames == [3, 9], "the 6-frame recompute at (counter + index) mod 6 = 0, after the start frame (%s)" % [frames])
	var q: WeaponGlare.Part = g.parts[0]
	check(_near(f.ec, q.ec / q.spline.total * f.spline.total) and f.f4 == q.f4 and f.f4 > 0.0, "FOLLOW takes the first part's fraction and brightness")
	g.step(false, Vector3(0, 0, 5), Vector3(0, -1, 0), func(_b): return Transform3D.IDENTITY)
	check(not q.shown and not f.shown, "off: not drawn")
	check((g.strips().vertices as PackedVector3Array).is_empty(), "off: no triangles")


## A strip along x seen from +z with the light from +z: the glint near the middle, pairs across y.
func _strip() -> void:
	var g := WeaponGlare.new([{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05], [2, 0, 0, 0.05]], {speed = 1.0})}],
			{buki_1 = 0})
	var p: WeaponGlare.Part = g.parts[0]
	p.axis = Vector3(0, 0, 1)                  # the blade's face toward the camera and the light
	var eye := Vector3(1, 0, 4)
	var shadow := Vector3(0, 0, -1)            # c = (0, 0, 1)
	var built := false
	var made := 0
	for i in 8:
		g.step(true, eye, shadow, func(_b): return Transform3D.IDENTITY)
		built = built or p.recompute
		if p.flash != null and made == 0:
			made = p.counter
	check(built and p.f4 > 0.99 and not p.flip, "facing the light: brightness near 1, no flip (%f)" % p.f4)
	var base := p.block(p.ring)
	var mids := []
	for j in p.segs:
		var a := p.pos[base + 2 * j]
		var b := p.pos[base + 2 * j + 1]
		mids.append((a + b) * 0.5)
		if absf(a.x - b.x) > 1e-4 or absf(absf(a.y - b.y) - 0.1) > 1e-4 or absf(a.z) > 1e-6:
			check(false, "pair %d across y, 0.1 wide on the blade (%s, %s)" % [j, a, b])
	check(mids[0].x > mids[p.segs - 1].x and _near(mids[(p.segs - 1) / 2].x, p.ec, 1e-4),
			"pair 0 the far end, the centre pair at the glint (%s, %f)" % [mids, p.ec])
	check(p.flash != null and g.flashes.size() == 1 and p.cooldown == WeaponGlare.FLASH_COOLDOWN, "f > 0.995 starts the flash, cooldown 300")
	# Regression: a new flash first ran a frame late (life 60 at the end of the frame that made it, the game 59, glare_select3)
	check(p.flash != null and p.flash.life == WeaponGlare.FLASH_LIFE - (p.counter - made + 1), "the flash runs in the frame that makes it (life %d after %d frames)" % [
			p.flash.life if p.flash != null else -1, p.counter - made + 1])
	var tri := g.strips()
	check((tri.vertices as PackedVector3Array).size() % 6 == 0 and not (tri.vertices as PackedVector3Array).is_empty()
			and is_equal_approx(tri.colours[0].r, 0.5), "triangles with the record's colour")
	_reject(g, (tri.vertices as PackedVector3Array).size())
	# turned edge-on (the axis across the view): the width is capped to 0.015 and the facing alpha drops to 0
	p.axis = Vector3(0, 1, 0)
	for i in 6:
		g.step(true, eye, shadow, func(_b): return Transform3D.IDENTITY)
	check(_near(p.f8, 0.0) and _near(g._cap(p, 0.0), WeaponGlare.CAP_MIN), "edge-on: alpha 0, the half width capped (%f)" % p.f8)


## FUN_00113388's ADC: a strip vertex with w below 0.08 drops every triangle that holds it.  A camera looking along -x from x = cx
## sees a vertex at w = cx - x.
func _reject(g: WeaponGlare, all: int) -> void:
	var look_x := Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0))
	var far := g.strips(Transform3D(look_x, Vector3(10, 0, 0)), true)
	check((far.vertices as PackedVector3Array).size() == all, "a far camera keeps every triangle")
	var behind := g.strips(Transform3D(look_x, Vector3(-1, 0, 0)), true)
	check((behind.vertices as PackedVector3Array).is_empty(), "every vertex behind the camera: no triangle")
	var cx := 1.0
	var near := g.strips(Transform3D(look_x, Vector3(cx, 0, 0)), true)
	var v: PackedVector3Array = near.vertices
	var close := false
	for p in v:
		close = close or cx - p.x < WeaponGlare.W_REJECT
	check(not v.is_empty() and v.size() < all and v.size() % 3 == 0 and not close,
			"the camera inside the strip: only the triangles whose vertices all lie 0.08 or more in front (%d of %d)" % [v.size(), all])
	var edge := g.strips(Transform3D(look_x, Vector3(cx, 0, 0)), false)
	check((edge.vertices as PackedVector3Array).size() == all, "not culled: every triangle")


func _trail() -> void:
	var g := WeaponGlare.new([{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]], {segments = 3})}], {buki_1 = 0})
	var p: WeaponGlare.Part = g.parts[0]
	p.f8 = 1.0
	p.ring = 2
	p.last_ring = 1
	p.alphas.fill(0.5)
	g._alpha(p)
	var base := p.block(2)
	check(_near(p.alphas[base], 0.55) and _near(p.alphas[p.block(0)], 0.325) and _near(p.alphas[p.block(4) + 5], 0.325),
			"the current block 0.55, the others x 0.65 when the ring moved")
	g._alpha(p)
	check(_near(p.alphas[p.block(0)], 0.325), "no fade while the ring stays")
	p.fc = 0.15
	p.fade = 0.5
	g._alpha(p)
	check(_near(p.alphas[base], 0.5 * 0.5 * 0.55), "below +0xfc 0.3 the alpha falls, times the fade")
	p.pos[base] = Vector3(0, 1, 0)
	p.pos[base + 1] = Vector3(0, -1, 0)
	p.pos[base + 2] = Vector3(1, -1, 0)
	p.pos[base + 3] = Vector3(1, 1, 0)
	p.pos[base + 4] = Vector3(2, 1, 0)
	p.pos[base + 5] = Vector3(2, -1, 0)
	g._untwist(p)
	check(p.pos[base + 2] == Vector3(1, 1, 0) and p.pos[base + 4] == Vector3(2, 1, 0), "the untwist swaps the reversed pair only")


## Two parts of length 1 and 2 on one bone; the set's own lengths come from its knots (0, 1, 3) along x.
func _set_test() -> void:
	var rec := {type = 3, bone = "buki_1", code = 0, speed = 2.0, parts = [
		_strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]]), _strip_rec([[0, 0, 0, 0.05], [2, 0, 0, 0.05]])]}
	var g := WeaponGlare.new([rec], {buki_1 = 0})
	var s: WeaponGlare.Part = g.parts[0]
	check(g.parts.size() == 3 and s.kind == WeaponGlare.SET and s.spline.p == PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(3, 0, 0)]),
			"the set's knots: the cumulative part lengths")
	var l0 := s.spline.lengths[0]
	for x: WeaponGlare.Part in g.parts:
		x.view = true
	s.ec = l0 + 0.5
	g._pick(s)
	var a: WeaponGlare.Part = g.parts[1]
	var b: WeaponGlare.Part = g.parts[2]
	check(s.active == 1 and _near(s.local, 0.5) and b.strip_on and not a.strip_on, "the glint past the first segment: the second part (%f)" % l0)
	s.ec = 0.0
	g._pick(s)
	check(s.active == 0 and _near(s.local, WeaponGlare.SET_EDGE) and a.strip_on, "at 0: the first part, kept 0.0001 in")
	s.ec = 2.9
	s.f0 = 0.1
	g._loop_ease(s)
	check(_near(s.ec, fmod(2.9 + (0.1 + s.spline.total - 2.9) * 0.25, s.spline.total)), "the ease goes the short way round (%f)" % s.ec)
	s.ec = l0 + 1.0                            # the glint on the second part (no recompute in the next two frames: counters 1, 2)
	s.f0 = s.ec
	s.running = true
	g._pick(s)
	var a_counter := a.counter
	var a_ring := a.ring
	g.step(true, Vector3(0, 0, 4), Vector3(0, 0, -1), func(_b): return Transform3D.IDENTITY)
	g.step(true, Vector3(0, 0, 4), Vector3(0, 0, -1), func(_b): return Transform3D.IDENTITY)
	var d := absf(b.ec - 1.0) / 1.0
	check(b.strip_on and _near(b.ec, minf(s.local, 2.0)) and _near(b.fade, 1.0 if d <= 0.7 else pow(1.0 - (d - 0.7) / 0.3, 2)),
			"a set's part at the set's local arc, fading only near its ends (%f, %f)" % [b.ec, b.fade])
	check(a.counter == a_counter and a.ring == a_ring and not a.shown and a.alphas.count(0.0) == a.alphas.size(),
			"the set's off part stands still, its alpha 0: +0x8c is part of FUN_00295f20 (counter %d -> %d)" % [a_counter, a.counter])
	check(a.strip_on and b.strip_on and s.strip_on, "WPNMDL switches every part on after the glare's tasks (FUN_002954c0)")
	g.step(false, Vector3(0, 0, 4), Vector3(0, 0, -1), func(_b): return Transform3D.IDENTITY)
	check(not a.strip_on and not b.strip_on and not s.strip_on, "and off while the weapon is not drawn (FUN_00295528)")
	check(_near(g._target(s, 2.0 * 0.9), fmod(1.8, s.spline.total)), "the set's target: x mod length")
	# A set's flash: placed at the active part by the set's own update, so it lives through the frame that makes it
	s.axis = Vector3(0, 0, 1)
	for _i in 7:
		g.step(true, Vector3(0, 0, 4), Vector3(0, 0, -1), func(_b): return Transform3D.IDENTITY)
		if s.flash != null:
			break
	check(s.flash != null and g.flashes == [s.flash] and s.flash.life == WeaponGlare.FLASH_LIFE - 1 and s.flash.pos != Vector3.ZERO,
			"a set's flash runs in its own frame too, at the active part (%s)" % (s.flash.pos if s.flash else "none"))


func _flash() -> void:
	var g := WeaponGlare.new([{type = 0, part = _strip_rec([[0, 0, 0, 0.05], [1, 0, 0, 0.05]])}], {buki_1 = 0})
	var p: WeaponGlare.Part = g.parts[0]
	g._new_flash(p)
	var f: WeaponGlare.Flash = g.flashes[0]
	g._flash_step(f)
	check(g.flashes.is_empty() and p.flash == null, "a flash at the origin dies at once")
	g._new_flash(p)
	f = g.flashes[0]
	f.pos = Vector3(1, 2, 3)
	var n := 0
	while not g.flashes.is_empty() and n < 100:
		g._flash_step(f)
		n += 1
		if n == 1:
			check(_near(f.alpha, 0.3) and _near(f.half, 0.2 - 0.2 / 60.0), "first frame: alpha 60 x 0.3 / 60, shrunk once")
	check(n == 61 and p.flash == null, "60 frames of life (%d)" % n)
	p.cooldown = 1
	g._aim(p)
	check(p.cooldown == 0 and g.flashes.is_empty(), "the cooldown counts calls")
	# FUN_00110d30's corners (B03 0x1110b0 .. 0x111158): vertices 0 .. 3 the top left, top right, bottom left, bottom right at
	# the angle 0 with the UV records (0, 0), (1, 0), (0, 1), (1, 1) of the table 0x391ec0; a positive angle turns counter-clockwise.
	# Its loop with +0x1f set leaves out the context's aspect factors: the world quad's halves are half / CONTEXT_ASPECT, the same
	# pixels on both axes (regression: a world quad of the half size, 1.1 x 1.0267 the game's, state 476's flash packet).
	g._new_flash(p)
	f = g.flashes[0]
	f.pos = Vector3(0, 0, -5)
	f.half = 1.0
	p.view = true
	var corner := func(q: Dictionary, uv: Vector2) -> Vector3:
		for i in q.uvs.size():
			if q.uvs[i] == uv:
				return q.vertices[i] - f.pos
		return Vector3.INF
	var at := func(x: float, y: float) -> Vector3: return Vector3(x / GsDepth.CONTEXT_ASPECT.x, y / GsDepth.CONTEXT_ASPECT.y, 0.0)
	var q0 := g.flash_quads(Transform3D.IDENTITY)
	check(corner.call(q0, Vector2(0, 0)).is_equal_approx(at.call(-1, 1)) and corner.call(q0, Vector2(1, 0)).is_equal_approx(at.call(1, 1))
			and corner.call(q0, Vector2(0, 1)).is_equal_approx(at.call(-1, -1))
			and corner.call(q0, Vector2(1, 1)).is_equal_approx(at.call(1, -1)),
			"angle 0: UV (0, 0) top left, (1, 0) top right, (0, 1) bottom left, (1, 1) bottom right, halves / the aspect (%s)"
			% corner.call(q0, Vector2(0, 0)))
	f.turn = 0.25
	var q1 := g.flash_quads(Transform3D.IDENTITY)
	check(corner.call(q1, Vector2(1, 0)).is_equal_approx(at.call(-1, 1)) and corner.call(q1, Vector2(0, 0)).is_equal_approx(at.call(-1, -1)),
			"a quarter turn counter-clockwise: the top right corner goes to the top left (%s)" % corner.call(q1, Vector2(1, 0)))


## The depth biases: the strips' draw record +0x28 (0.05, FUN_00295a10), the flash's element +0x38 (0.15, FUN_002988a0), the
## flash's shifted depth held in 0.08 .. 10000 (B03 0x4bcd30), the strips' not (FUN_00113388).
func _depth() -> void:
	var bits := func(x: float) -> int: return PackedFloat32Array([x]).to_byte_array().decode_u32(0)
	check(bits.call(WeaponGlare.STRIP_BIAS) == 0x3d4ccccc and bits.call(WeaponGlare.FLASH_BIAS) == 0x3e199999,
			"the biases are the game's words 0x3d4ccccc / 0x3e199999")
	var root := Node3D.new()
	var strip := WeaponGlare._mesh(root, null, WeaponGlare.STRIP_BIAS, false)
	var flash := WeaponGlare._mesh(root, null, WeaponGlare.FLASH_BIAS, true)
	var p := func(mi: MeshInstance3D, k: String) -> float: return float((mi.material_override as ShaderMaterial).get_shader_parameter(k))
	check(is_equal_approx(p.call(strip, "bias"), WeaponGlare.STRIP_BIAS) and is_equal_approx(p.call(flash, "bias"), WeaponGlare.FLASH_BIAS)
			and is_equal_approx(p.call(flash, "depth_floor"), 0.08) and p.call(flash, "depth_ceiling") == 10000.0,
			"each mesh takes its own bias, the flash the clamp 0.08 .. 10000")
	# FUN_00113388's vmax.z on vf19 (0x11383c) acts on the last vertex's stored depth: the strips' shifted depth is not held
	var held := func(mi: MeshInstance3D) -> bool: return bool((mi.material_override as ShaderMaterial).get_shader_parameter("held"))
	check(not held.call(strip) and held.call(flash), "the strips' depth is not clamped, the flash's is")
	check((strip.material_override as ShaderMaterial).shader.code.contains("gs_biased_w(") and
			not (strip.material_override as ShaderMaterial).shader.code.contains(GsDepth.TOKEN), "the strips' Z through GsDepth")
	root.free()
	var img_path := OS.get_environment("SC3_B03_IMAGE")
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := FileAccess.get_file_as_bytes(img_path)
		var o := 0x4bcd30 - 0x100000
		check(img.decode_float(o + 8) == PackedFloat32Array([WeaponGlare.DEPTH_FLOOR])[0] and img.decode_float(o + 12) == WeaponGlare.DEPTH_CEILING,
				"DEPTH_FLOOR / DEPTH_CEILING = B03 0x4bcd30's z / w")


func _real() -> void:
	var path := "res://assets/weapon_0368.glb"
	if not ResourceLoader.exists(path):
		print("skip: no ", path)
		return
	var n := (load(path) as PackedScene).instantiate()
	var wx := {}
	for c in [n] + n.find_children("*", "", true, false):
		var e = c.get_meta("extras") if c.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_weapon"):
			wx = e.sc3_weapon
			break
	n.free()
	var recs: Array = wx.get("glare", [])
	check(recs.size() == 1 and recs[0].type == 0 and recs[0].part.bone == "buki_1" and recs[0].part.points.size() == 11,
			"weapon 0368: one strip of 11 points on buki_1")
	var g := WeaponGlare.new(recs, {buki_1 = 0})
	for i in 30:
		g.step(true, Vector3(0, 1, 3), Vector3(0.3, -0.8, -0.5).normalized(), func(_b): return Transform3D(Basis(), Vector3(0, 1, 0)))
	var p: WeaponGlare.Part = g.parts[0]
	var ok := true
	for v in p.pos:
		ok = ok and v.is_finite()
	check(ok and p.ec > 0.0 and p.ec < p.spline.total, "30 frames: finite vertices, the glint on the blade (%f of %f)" % [p.ec, p.spline.total])
	check(not WeaponGlare.sprites().is_empty() or not ResourceLoader.exists(WeaponGlare.PACK), "fx_0006.glb's sprites load")


# ------------------------------------------------------------------------------------------------- against a capture

# the task words (tools/glare_capture.py; FUN_00295888, FUN_00296be8, FUN_00298550, FUN_002988a0)
const G_INDEX := 0x33
const G_COUNTER := 0x28
const G_SHOWN := 0x6e
const G_ON := 0x8c
const G_SIDE := 0x80
const G_VERTS := 0x94
const G_BONE := 0x84
const G_FADE_MODE := 0x88
const G_SEGS := 0x8e
const G_RING := 0x8f
const G_LAST_RING := 0x90
const G_TOTAL := 0xbc
const G_MODE := 0xc4
const G_RATE := 0xd0
const G_SPEED := 0xd4
const G_ALPHA := 0xd8
const G_FLASH := 0xdc
const G_HAS_FLASH := 0xe0
const G_COOLDOWN := 0xe4
const G_LOOP := 0xe6
const G_RECOMPUTE := 0xe7
const G_FLIP := 0xe8
const G_FLOATS := {ec = 0xec, f0 = 0xf0, f4 = 0xf4, f8 = 0xf8, fc = 0xfc, fade = 0x100}
const G_TIP := 0x110
const G_EYE := 0x120
const G_RATE_LEN := 0x140
const G_PREV := 0x150
const G_ACTIVE := 0x151
const G_RUNNING := 0x154
const G_LOCAL := 0x158
const M_SIDE := 0x50
const W_VIEW := 0x23
const V_SIZE := 0x40
const V_POS := 0x10
const V_ALPHA := 0x2c
const FL_LIFE := 0x26
const FL_ELEMENT := 0x70                    # the sprite element (+0x5c = task + 0x70, FUN_002988a0)
const KINDS := {strip = WeaponGlare.STRIP, follow = WeaponGlare.FOLLOW, set = WeaponGlare.SET, set_part = WeaponGlare.SET_PART}
const WORD_TOL := 2e-5                      # the floats in 0 .. ~2 (the EE's single precision against the port's mix)
const POS_TOL := 1e-4                       # metres
const FADE_TOL := 4e-5                      # a set part's fade is the square of a distance over 0.3: up to 6.7 x the glint's error


class GlareFrame:
	var parts: Array = []                   # per part, in the task index order: {kind, b: bytes, verts, matrix, clean}
	var flashes := {}                       # address -> bytes
	var man: PackedByteArray
	var wpnmdl: PackedByteArray
	var shadow := Vector3.ZERO
	var fighter := {}
	var clean := true
	var time := 0.0
	var clock := 0                          # the preview's frame counter
	var moved := {}                         # part index -> true: the heap moved its vertex block in this frame


func _capture() -> void:
	var path := OS.get_environment("SC3_GLARE_CAPTURE")
	if path == "":
		return
	var verbose := int(OS.get_environment("SC3_GLARE_VERBOSE")) if OS.get_environment("SC3_GLARE_VERBOSE") != "" else 0
	var cap = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(cap is Dictionary and cap.has("frames"), "SC3_GLARE_CAPTURE: %s holds a glare capture" % path)
	if not cap is Dictionary:
		return
	var stats := {pairs = 0, words = 0, off = {}, worst = {}, built = 0, sets = {}, inside = 0, moved = 0, flash = 0, made = []}
	var shown := [0]
	for side in 2:                              # each preview's own GlareMan and parts
		var frames: Array = []
		for fr in cap.frames:
			frames.append(_glare_frame(fr, side))
		_moved_blocks(frames)
		_capture_side(_whole(frames, stats), stats, shown, verbose)
	print("glare capture: %d pairs (%s), %d words compared, %d flashes (made in the pair: %s), %d polls inside an update and %d moved vertex blocks left out, off %s, worst %s" % [
			stats.pairs, stats.sets, stats.words, stats.flash, stats.made, stats.inside, stats.moved, stats.off, stats.worst])
	check(stats.pairs > 0, "the glare capture holds pairs of polls one frame apart")
	check(stats.off.is_empty(), "every compared word, tip and vertex equals the game's (off %s)" % stats.off)


## The heap closes its gaps while the select loads the next preview: a block's pointer +0x94 steps down and its contents follow
## through the frame, over what the part wrote meanwhile (glare_select3: the off parts' cleared alphas come back). Such a frame says
## nothing about the part's vertices.
func _moved_blocks(frames: Array) -> void:
	var held := {}                              # part index -> the pointer on the last poll of the frame before
	var now := {}
	var clock := -1
	for f: GlareFrame in frames:
		if f.clock != clock:
			held = now.duplicate()
			clock = f.clock
		for i in f.parts.size():
			var at: int = f.parts[i].b.decode_u32(G_VERTS)
			if held.get(i, at) != at:
				f.moved[i] = true
			now[i] = at


## The polls without those the game stood in the middle of its glare tasks at: some parts a frame on, others not until a later poll.
func _whole(frames: Array, stats: Dictionary) -> Array:
	var out: Array = []
	for k in frames.size():
		if _inside(_other(frames, k, -1), frames[k], _other(frames, k, 1)) or _switched(frames, k):
			stats.inside += 1
		elif frames[k].clean:                   # a torn poll between two whole ones hides no frame: the counters tell
			out.append(frames[k])
	return out


## The weapon model's task, the frame's last word on the parts' +0x8c, comes only after poll k: a later poll of the frame has one on.
static func _switched(frames: Array, k: int) -> bool:
	var a: GlareFrame = frames[k]
	for i in range(k + 1, frames.size()):
		var b: GlareFrame = frames[i]
		if a.parts.size() != b.parts.size():
			return false
		for j in a.parts.size():
			if a.parts[j].addr != b.parts[j].addr or a.parts[j].b.decode_u32(G_COUNTER) != b.parts[j].b.decode_u32(G_COUNTER):
				return false
		for j in a.parts.size():
			if a.parts[j].b.decode_u8(G_ON) == 0 and b.parts[j].b.decode_u8(G_ON) != 0:
				return true
	return false


## The nearest poll before or after k whose parts' counters differ; null at a change of the parts or the capture's end.
func _other(frames: Array, k: int, way: int) -> GlareFrame:
	var i := k + way
	while i >= 0 and i < frames.size() and frames[i].parts.size() == frames[k].parts.size():
		for j in frames[k].parts.size():
			if frames[i].parts[j].addr != frames[k].parts[j].addr:
				return null
			if frames[i].parts[j].b.decode_u32(G_COUNTER) != frames[k].parts[j].b.decode_u32(G_COUNTER):
				return frames[i]
		i += way
	return null


static func _inside(a: GlareFrame, b: GlareFrame, c: GlareFrame) -> bool:
	if a == null or c == null:
		return false
	var early := false
	var late := false
	for i in b.parts.size():
		var n: int = b.parts[i].b.decode_u32(G_COUNTER)
		var d0 := n - int(a.parts[i].b.decode_u32(G_COUNTER))
		var d1 := int(c.parts[i].b.decode_u32(G_COUNTER)) - n
		if d0 > 0 and d1 > 0:                  # a part that ran in both: two whole frames
			return false
		early = early or d0 > 0
		late = late or d1 > 0
	return early and late


func _capture_side(frames: Array, stats: Dictionary, shown: Array, verbose: int) -> void:
	var g: WeaponGlare = null
	var key := ""
	for k in frames.size() - 1:
		var a: GlareFrame = frames[k]
		var b: GlareFrame = frames[k + 1]
		if a.parts.is_empty() or a.parts.size() != b.parts.size() or not a.clean or not b.clean:
			continue
		var same := true
		var moved := false
		for i in a.parts.size():
			var d: int = b.parts[i].b.decode_u32(G_COUNTER) - a.parts[i].b.decode_u32(G_COUNTER)
			same = same and a.parts[i].addr == b.parts[i].addr and (d == 0 or d == 1)
			moved = moved or d == 1
		if not (same and moved):                   # one frame apart: a part that runs counts one (an off part stands still)
			continue
		var fk := "%d/%d/%s" % [int(a.fighter.get("id", -1)), int(a.fighter.get("variant", 0)), a.parts[0].addr]
		if fk != key:
			key = fk
			g = _glare_of(a, stats)
		if g == null:
			continue
		for i in a.parts.size():
			if a.parts[i].b.decode_u32(G_VERTS) != b.parts[i].b.decode_u32(G_VERTS):
				b.moved[i] = true
		stats.pairs += 1
		stats.sets[fk] = int(stats.sets.get(fk, 0)) + 1
		var bones := {}                            # this frame's matrices: a part that stood still keeps an old array's pointer
		for i in b.parts.size():
			var q: Dictionary = b.parts[i]
			if q.matrix != null and q.b.decode_u32(G_COUNTER) != a.parts[i].b.decode_u32(G_COUNTER):
				bones[q.b.decode_s32(G_BONE)] = q.matrix
		var on := int(b.fighter.get("model", 0)) != 0 and (b.wpnmdl.is_empty() or b.wpnmdl.decode_u8(W_VIEW) != 0)
		# the light's direction is no part of the tasks: the poll may hold the next frame's, or the glare may have run on the later poll's
		var lights := [b.shadow]
		for f: GlareFrame in [a, frames[mini(k + 2, frames.size() - 1)]]:
			if not lights.has(f.shadow):
				lights.append(f.shadow)
		var best: Dictionary = {}
		for light: Vector3 in lights:
			var tried := {words = 0, moved = 0, flash = 0, made = [], off = {}, worst = {}, lines = []}
			_load(g, a)
			var before := g.flashes.duplicate()
			g.step(on, _vec(b.parts[0].b, G_EYE), light, func(bone): return bones.get(bone, Transform3D.IDENTITY))
			_compare(g, b, tried, before)
			if best.is_empty() or tried.off.is_empty():
				best = tried
			if best.off.is_empty():
				break
		stats.words += best.words
		stats.moved += best.moved
		stats.flash += best.flash
		stats.made.append_array(best.made)
		for what in best.off:
			stats.off[what] = int(stats.off.get(what, 0)) + int(best.off[what])
			stats.worst[what] = maxf(float(stats.worst.get(what, 0.0)), best.worst[what])
		for line in best.lines:
			if shown[0] < verbose:
				shown[0] += 1
				print("  off: ", line)


func _glare_frame(fr: Dictionary, of_side: int) -> GlareFrame:
	var f := GlareFrame.new()
	f.time = float(fr.time)
	var sh := Marshalls.base64_to_raw(fr.shadow)
	f.shadow = _vec(sh, 0)
	var parts := []
	for t in fr.tasks:
		var b := Marshalls.base64_to_raw(t.bytes)
		if String(t.kind) != "flash" and b.decode_s32(M_SIDE if String(t.kind) == "man" else G_SIDE) != of_side:
			continue
		f.clean = f.clean and bool(t.clean)
		match String(t.kind):
			"man":
				f.man = b
				f.wpnmdl = Marshalls.base64_to_raw(t.wpnmdl) if t.has("wpnmdl") else PackedByteArray()
			"flash":
				f.flashes[int(t.addr)] = b
			_:
				parts.append({kind = String(t.kind), addr = int(t.addr), b = b,
						verts = Marshalls.base64_to_raw(t.verts) if t.has("verts") else PackedByteArray(),
						matrix = _matrix(Marshalls.base64_to_raw(t.matrix), 0) if t.has("matrix") else null})
	parts.sort_custom(func(x, y): return x.b.decode_u8(G_INDEX) < y.b.decode_u8(G_INDEX))
	f.parts = parts
	if not f.man.is_empty():
		var side := f.man.decode_s32(M_SIDE)
		if side >= 0 and side < fr.fighters.size() and fr.fighters[side] is Dictionary:
			f.fighter = fr.fighters[side]
			f.clock = int(f.fighter.get("counter", 0))
	return f


static func _vec(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


## An engine row matrix (rows r0 .. r3, p' = x r0 + y r1 + z r2 + r3) as a Transform3D (basis columns = rows).
static func _matrix(b: PackedByteArray, o: int) -> Transform3D:
	return Transform3D(_vec(b, o), _vec(b, o + 0x10), _vec(b, o + 0x20), _vec(b, o + 0x30))


## The glare of the poll's fighter and weapon, its parts checked against the tasks; null without the weapon file or on a mismatch.
func _glare_of(f: GlareFrame, stats: Dictionary) -> WeaponGlare:
	var id := int(f.fighter.get("id", -1))
	var w := Roster.costume_of(int(f.fighter.get("variant", 0)))     # the select's preview draws its CHAR file's own weapon
	var path := WeaponAttach.path_of(id, w)
	if path == "":
		print("skip: no weapon file for fighter %d weapon %d" % [id, w])
		return null
	var n := (load(path) as PackedScene).instantiate()
	var wx := {}
	for c in [n] + n.find_children("*", "", true, false):
		var e = c.get_meta("extras") if c.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_weapon"):
			wx = e.sc3_weapon
			break
	n.free()
	var names := {}
	for r in wx.get("glare", []):
		for q in ([r.part] if r.has("part") else r.get("parts", [])) + ([r] if r.has("bone") else []):
			if q.get("bone") != null and not names.has(String(q.bone)):
				names[String(q.bone)] = names.size()
	var res := int(f.fighter.get("res", id))
	var g := WeaponGlare.new(wx.get("glare", []), names, res)
	var ok := g.parts.size() == f.parts.size()
	for i in mini(g.parts.size(), f.parts.size()):
		var p: WeaponGlare.Part = g.parts[i]
		var t: Dictionary = f.parts[i]
		var b: PackedByteArray = t.b
		var good: bool = p.kind == KINDS[t.kind] and p.index == b.decode_u8(G_INDEX) and _near(p.spline.total, b.decode_float(G_TOTAL), WORD_TOL)
		if p.kind != WeaponGlare.SET:
			good = good and p.segs == b.decode_s8(G_SEGS) and p.spline.mode == b.decode_s32(G_MODE) \
					and _near(p.rate, b.decode_float(G_RATE)) and _near(p.speed, b.decode_float(G_SPEED)) \
					and _near(p.alpha, b.decode_float(G_ALPHA)) and p.loop == (b.decode_u8(G_LOOP) != 0)
		else:
			good = good and _near(p.speed, b.decode_float(G_SPEED))
		if not good:
			print("FAIL detail: fighter %d weapon %d part %d: kind %d/%s index %d/%d total %f/%f segs %d/%d mode %d/%d rate %f/%f speed %f/%f" % [
					id, w, i, p.kind, t.kind, p.index, b.decode_u8(G_INDEX), p.spline.total, b.decode_float(G_TOTAL), p.segs,
					b.decode_s8(G_SEGS), p.spline.mode, b.decode_s32(G_MODE), p.rate, b.decode_float(G_RATE), p.speed, b.decode_float(G_SPEED)])
		ok = ok and good
		p.bone = b.decode_s32(G_BONE)
	check(ok, "fighter %d weapon %d (%s): the parts built from the records equal the game's tasks" % [id, w, path])
	stats.built += 1
	return g if ok else null


## The port's parts take a poll's state.
func _load(g: WeaponGlare, f: GlareFrame) -> void:
	g.flashes.clear()
	for i in g.parts.size():
		var p: WeaponGlare.Part = g.parts[i]
		var t: Dictionary = f.parts[i]
		var b: PackedByteArray = t.b
		p.started = true
		p.counter = b.decode_u32(G_COUNTER)
		p.ring = b.decode_u8(G_RING)
		p.last_ring = b.decode_u8(G_LAST_RING)
		p.recompute = b.decode_u8(G_RECOMPUTE) != 0
		p.flip = b.decode_u8(G_FLIP) != 0
		p.cooldown = b.decode_u16(G_COOLDOWN)
		p.fade_mode = b.decode_s32(G_FADE_MODE)
		p.shown = b.decode_u8(G_SHOWN) != 0
		p.strip_on = b.decode_u8(G_ON) != 0
		for name in G_FLOATS:
			p.set(name, b.decode_float(G_FLOATS[name]))
		p.tip = _vec(b, G_TIP)
		p.eye = _vec(b, G_EYE)
		if t.matrix != null:
			p.m = t.matrix
		if p.kind == WeaponGlare.SET:
			p.active = b.decode_u8(G_ACTIVE)
			p.running = b.decode_s32(G_RUNNING) != 0
			p.local = b.decode_float(G_LOCAL)
		else:
			p.rate_len = b.decode_float(G_RATE_LEN)
			if p.kind == WeaponGlare.STRIP:
				p.prev = b.decode_float(G_PREV)
			var vb: PackedByteArray = t.verts
			for j in mini(p.pos.size(), vb.size() / V_SIZE):
				p.pos[j] = _vec(vb, j * V_SIZE + V_POS)
				p.alphas[j] = vb.decode_float(j * V_SIZE + V_ALPHA)
		p.flash = null
		if b.decode_u32(G_HAS_FLASH) != 0:
			var fb: PackedByteArray = f.flashes.get(b.decode_u32(G_FLASH), PackedByteArray())
			if fb.is_empty():                       # its task came to the poll's list later than its part's words
				p.flash = WeaponGlare.Flash.new()
				p.flash.pos = Vector3.ONE
			else:
				var fl := WeaponGlare.Flash.new()
				fl.pos = _vec(fb, FL_ELEMENT)
				fl.alpha = fb.decode_float(FL_ELEMENT + 0x2c)
				fl.half = fb.decode_float(FL_ELEMENT + 0x30)
				fl.turn = fb.decode_float(FL_ELEMENT + 0x3c)
				fl.life = fb.decode_s16(FL_LIFE)
				fl.owner = i
				p.flash = fl
				g.flashes.append(fl)


func _off(stats: Dictionary, what: String, err: float, detail: String) -> void:
	stats.off[what] = int(stats.off.get(what, 0)) + 1
	stats.worst[what] = maxf(float(stats.worst.get(what, 0.0)), err)
	stats.lines.append(detail)


func _compare(g: WeaponGlare, f: GlareFrame, stats: Dictionary, before: Array) -> void:
	for i in g.parts.size():
		var p: WeaponGlare.Part = g.parts[i]
		var b: PackedByteArray = f.parts[i].b
		var at := "t=%.3f part %d (%d) counter %d" % [f.time, i, p.kind, b.decode_u32(G_COUNTER)]
		var ints := {counter = [p.counter, b.decode_u32(G_COUNTER)], ring = [p.ring, b.decode_u8(G_RING)],
				recompute = [int(p.recompute), b.decode_u8(G_RECOMPUTE)], cooldown = [p.cooldown, b.decode_u16(G_COOLDOWN)],
				fade_mode = [p.fade_mode, b.decode_s32(G_FADE_MODE)], flash = [int(p.flash != null), int(b.decode_u32(G_HAS_FLASH) != 0)],
				on = [int(p.strip_on), b.decode_u8(G_ON)], shown = [int(p.shown), b.decode_u8(G_SHOWN)]}
		if p.kind != WeaponGlare.SET_PART or p.recompute:
			ints["flip"] = [int(p.flip), b.decode_u8(G_FLIP)]
		if p.kind == WeaponGlare.SET:
			ints["active"] = [p.active, b.decode_u8(G_ACTIVE)]
		for name in ints:
			stats.words += 1
			if ints[name][0] != ints[name][1]:
				_off(stats, name, 1.0, "%s %s: port %d game %d" % [at, name, ints[name][0], ints[name][1]])
		var floats := {}
		for name in G_FLOATS:
			floats[name] = [float(p.get(name)), b.decode_float(G_FLOATS[name])]
		if p.kind == WeaponGlare.SET:
			floats["local"] = [p.local, b.decode_float(G_LOCAL)]
		else:
			floats["rate_len"] = [p.rate_len, b.decode_float(G_RATE_LEN)]
			if p.kind == WeaponGlare.STRIP:
				floats["prev"] = [p.prev, b.decode_float(G_PREV)]
		for name in floats:
			stats.words += 1
			var e := absf(floats[name][0] - floats[name][1])
			if not e <= (FADE_TOL if name == "fade" else WORD_TOL):
				_off(stats, name, e, "%s %s: port %.7f game %.7f" % [at, name, floats[name][0], floats[name][1]])
		var fb: PackedByteArray = f.flashes.get(b.decode_u32(G_FLASH), PackedByteArray()) if b.decode_u32(G_HAS_FLASH) != 0 else PackedByteArray()
		if p.flash != null and g.flashes.has(p.flash) and not fb.is_empty():
			var fl: WeaponGlare.Flash = p.flash
			var e := absf(fl.life - fb.decode_s16(FL_LIFE)) + absf(fl.alpha - fb.decode_float(FL_ELEMENT + 0x2c)) \
					+ absf(fl.half - fb.decode_float(FL_ELEMENT + 0x30)) + absf(fl.turn - fb.decode_float(FL_ELEMENT + 0x3c)) \
					+ fl.pos.distance_to(_vec(fb, FL_ELEMENT))
			stats.words += 5
			stats.flash += 1
			if not before.has(fl):
				stats.made.append("kind %d" % p.kind)
			if not e <= POS_TOL:
				_off(stats, "the flash", e, "%s flash: port life %d alpha %.5f half %.5f turn %.5f at %s, game %d %.5f %.5f %.5f at %s" % [at, fl.life,
						fl.alpha, fl.half, fl.turn, fl.pos, fb.decode_s16(FL_LIFE), fb.decode_float(FL_ELEMENT + 0x2c),
						fb.decode_float(FL_ELEMENT + 0x30), fb.decode_float(FL_ELEMENT + 0x3c), _vec(fb, FL_ELEMENT)])
		var tip := _vec(b, G_TIP)
		stats.words += 1
		if not p.tip.distance_to(tip) <= POS_TOL:
			_off(stats, "tip", p.tip.distance_to(tip), "%s tip: port %s game %s" % [at, p.tip, tip])
		if p.kind == WeaponGlare.SET:
			continue
		if f.moved.has(i):
			stats.moved += 1
			continue
		var vb: PackedByteArray = f.parts[i].verts
		var worst_pos := 0.0
		var worst_alpha := 0.0
		var first := ""
		for j in mini(p.pos.size(), vb.size() / V_SIZE):
			var ep := p.pos[j].distance_to(_vec(vb, j * V_SIZE + V_POS))
			var ea := absf(p.alphas[j] - vb.decode_float(j * V_SIZE + V_ALPHA))
			if (not ep <= POS_TOL or not ea <= WORD_TOL) and first == "":
				first = "vertex %d (ring %d): port %s / %.6f game %s / %.6f" % [j, j / (2 * p.segs), p.pos[j], p.alphas[j],
						_vec(vb, j * V_SIZE + V_POS), vb.decode_float(j * V_SIZE + V_ALPHA)]
			worst_pos = maxf(worst_pos, ep)
			worst_alpha = maxf(worst_alpha, ea)
		stats.words += 2
		if not worst_pos <= POS_TOL:
			_off(stats, "vertices", worst_pos, "%s %s" % [at, first])
		if not worst_alpha <= WORD_TOL:
			_off(stats, "alphas", worst_alpha, "%s %s" % [at, first])
