extends SceneTree
## Tests of remake/engine/stage_fx.gd (stage effect objects, stage-geometry.md 3.3: the lens flare FUN_0015a7b8 and its
## sprites, the wisps of type 13, the particles of type 19 and the rain of type 27).
##
##   godot --headless --path remake --script res://tests/test_stage_fx.gd

const TOL := 1e-5

var failures := 0


func _initialize() -> void:
	await process_frame                 # the root window joins the tree (the rain's and the snow's camera)
	_unit_tests()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A mesh keeps the GS's byte of a colour whole, for every byte (Godot cuts x 255 to 8 bits).
func _stored_bytes() -> void:
	var cols := PackedColorArray()
	var verts := PackedVector3Array()
	for k in 256:
		cols.append(GsDepth.stored(Color(k / 128.0, k / 128.0, k / 128.0, k / 128.0)))
		verts.append(Vector3.ZERO)
	cols.append_array([GsDepth.stored(Color(3.0, -1.0, 0.3, 0.99)), Color.BLACK])
	verts.append_array([Vector3.ZERO, Vector3.ZERO])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arr)
	var got: PackedColorArray = am.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var off := []
	for k in 256:
		if got[k].r8 != k or got[k].a8 != k:
			off.append(k)
	check(off.is_empty(), "bytes a mesh does not keep: %s" % [off])
	check([got[256].r8, got[256].g8, got[256].b8, got[256].a8] == [255, 0, 38, 126], "held in 0 .. 255 and cut (%s)" % got[256])


## The stage's own effects go out after its blended layers, as the fighters' do: every mesh `bind` makes takes EFFECT_PRIORITY
## (0358's petals were drawn under the wall painting behind them; the state states_petals/p0358b shows both of them on it).
func _draw_order() -> void:
	var m := [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
	var pts := [[1.5, 1.5, 1.0, 1, 0, 0, 0, 0], [0.25, 2.5, 0.0, 1, 0, 0, 0, 0], [1.0, 1.0, 0.0, 1, 0, 0, 0, 0], [2.0, 1.0, 0.0, 1, 0, 0, 0, 0]]
	var made := {StageFx.TYPE_PETALS: 1, StageFx.TYPE_FIREFLY: 1, StageFx.TYPE_WISP: 2, StageFx.TYPE_CASCADE: 2, StageFx.TYPE_SPLASH: 3,
			StageFx.TYPE_SNOW: 1, StageFx.TYPE_BREATH: 1, StageFx.TYPE_RAIN: 2, StageFx.TYPE_SHEET: 1, StageFx.TYPE_WATER: 3,
			StageFx.TYPE_GRASS: 1}
	for type in made:
		var fx := StageFx.new({objects = [{type = type, a = 3.0, b = 1.0, textures = [-1, -1, -1], matrix = m, points = pts}]}, -1, 5)
		var host := Node3D.new()
		fx.bind(host)
		var drawn := host.get_children().filter(func(n): return n is GeometryInstance3D)
		check(drawn.size() == made[type], "type %d: %d meshes" % [type, drawn.size()])
		for mi in drawn:
			check(mi.material_override.render_priority == StageFx.EFFECT_PRIORITY, "type %d draws after the stage's blended layers: %d"
					% [type, mi.material_override.render_priority])
		host.free()


## The render context's brightness word: one global uniform of the project, held in 0 .. 1, which the shaders' colour functions take
## (tests/render_fx_layers.gd draws them) and the lens flares' sprites.
func _brightness() -> void:
	check(ProjectSettings.get_setting("shader_globals/%s" % GsDepth.BRIGHTNESS, {}).get("value") == 1.0, "the project's uniform, 1")
	var code := GsDepth.funcs()
	check(code.contains("global uniform float %s;" % GsDepth.BRIGHTNESS), "the shaders' uniform")
	for f in ["vec3 gs_cs(", "float gs_as(", "vec4 gs_mixed("]:
		var at := code.find(f)
		check(code.substr(at, code.find("}", at) - at).contains(GsDepth.BRIGHTNESS), "%s) takes it" % f)
	GsDepth.set_brightness(1.5)
	check(GsDepth.brightness == 1.0, "at most 1 (FUN_0012a438's clamp)")
	GsDepth.set_brightness(0.5)
	var fx := StageFx.new({}, 0)
	var sp := Sprite2D.new()
	fx._place(sp, Vector2.ZERO, Vector2.ONE, 0.0, 0.8, StageFx.SCREEN)
	check(sp.modulate.is_equal_approx(Color(0.5, 0.5, 0.5, 0.4)), "a flare's colour and alpha x the word (%s)" % sp.modulate)
	sp.free()
	GsDepth.set_brightness(1.0)


func _unit_tests() -> void:
	_stored_bytes()
	_brightness()
	_generators()
	_splash()
	_fireflies()
	_lightning()
	_flipbooks()
	_breath()
	_water()
	_cascade()
	_grass()
	_draw_order()
	# sun sprite: above 0.5 alpha = v, scale 1; at 0.5 the curves meet (alpha sin(1) = 0.5 + 0.5, scale 0.25 + 0.75 sin(1/4))
	check(StageFx.sun_alpha_scale(0.8) == Vector2(0.8, 1.0), "visible sun")
	var a := StageFx.sun_alpha_scale(0.5)
	check(absf(a.x - 0.5) < TOL and absf(a.y - 1.0) < TOL, "v = 0.5: alpha 0.5, scale 1 (%s)" % a)
	a = StageFx.sun_alpha_scale(0.0)
	check(absf(a.x) < TOL and absf(a.y - 0.25) < TOL, "v = 0: alpha 0, scale 1/4 (%s)" % a)
	# ghosts by the sun's distance from the centre
	check(StageFx.ghost_alpha_scale(0.6, 10.0, 1.0, 1.0) == Vector2(0.6, 1.0), "near the centre: full")
	a = StageFx.ghost_alpha_scale(1.0, 225.0, 1.0, 1.0)
	check(absf(a.x - 0.5) < TOL and absf(a.y - 0.51) < TOL, "half way: alpha 0.5, scale 0.3 x 0.7 + 0.3 (%s)" % a)
	a = StageFx.ghost_alpha_scale(1.0, 500.0, 0.28, 1.0)
	check(a.x == 0.0 and absf(a.y - (1.0 - 0.7 * 0.28)) < TOL, "far: alpha 0, scale 1 - 0.7 f1 (%s)" % a)
	# turn: the sun moved a quarter turn with cross z > 0 -> angle -1/4 (FUN_00102e90), turn -= 0.3 x angle, at most dt / 4
	var t := StageFx.sun_turn(0.5, Vector2(100, 0), Vector2(0, 100), 1.0)
	check(absf(t - (0.5 + 0.075)) < TOL, "turn follows 0.3 x the angle (%f)" % t)
	t = StageFx.sun_turn(0.5, Vector2(100, 0), Vector2(0, 100), 1.0 / 60.0)
	check(absf(t - (0.5 + 0.25 / 60.0)) < TOL, "at most dt / 4 a frame (%f)" % t)
	# record -> flare: sun = point 0, size from the length of matrix row 0, ghosts from the further points
	var fx := StageFx.new({objects = [{type = 4, a = 0.0, b = 0.1, textures = [-1, -1],
			matrix = [0.2, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
			points = [[10.0, 20.0, 30.0, 1.0, 0, 0, 0, 0], [1.0, 0.5, 0.15, 1.0, 0.002, 0.001, 0, 0]]}]})
	var fl: Dictionary = fx.flares[0]
	check(fl.sun == Vector3(10, 20, 30) and fl.half.is_equal_approx(Vector2(0.2 * 448 * 1.1, 0.2 * 448)), "sun %s" % fl)
	check(absf(fl.rate - 1.0 / 6.0) < TOL, "rate 1 / (b x 60)")
	var g: Dictionary = fl.ghosts[0]
	check(g.k == 0.5 and g.half.is_equal_approx(Vector2(0.15 * 224 * 1.1, 0.15 * 224)), "ghost size")
	check(absf(g.f1 - 0.28) < 1e-4 and absf(g.f2 - 0.64) < 1e-4, "ghost fades 1 - 360 x the second vector")
	# particles (type 19): respawn faces in the camera frame (x left, y up, z forward), box depth 15
	var tx := 0.5
	var ty := 0.375
	check(StageFx.snow_spawn(0, 0.5, 0.5, tx, ty).is_equal_approx(Vector3(0, 7.5 * ty + StageFx.SNOW_GAP, 7.5)), "top face")
	check(StageFx.snow_spawn(1, 0.2, 1.0, tx, ty).is_equal_approx(Vector3(3 * tx + StageFx.SNOW_GAP, -7.5, 3)), "right face: y <= 0")
	check(StageFx.snow_spawn(3, 0.2, 0.5, tx, ty).is_equal_approx(Vector3(-3 * tx - StageFx.SNOW_GAP, 0, 3)), "left face")
	check(StageFx.snow_spawn(4, 1.0, 0.0, tx, ty).is_equal_approx(Vector3(15 * tx, -15 * ty, 15)), "far plane")
	var fx2 := StageFx.new({objects = [{type = 19, a = 3.0, b = 0.8, textures = [-1], matrix = [], points = []}]})
	check(fx2.snows.size() == 1 and fx2.snows[0].count == 3 and fx2.snows[0].p.size() == 3, "a = particle count")
	# rain (type 27): D = row 3 normalised, length / width = rows 1 / 0, speed b / 60, splash size 0.1 x point 0's x
	var fx3 := StageFx.new({objects = [{type = 27, a = 9.0, b = 16.0, textures = [-1, -1],
			matrix = [0.4, 0, 0, 0, 0, 2.5, 0, 0, 0, 0, 1, 0, 1.5, -2, -1.25, 1], points = [[0.2, 0, 0, 1, 0, 0, 0, 0]]}]})
	var rn: Dictionary = fx3.rains[0]
	check(rn.count == 9 and rn.splashes.size() == 18, "a drops, 2a splashes")
	check(rn.d.is_equal_approx(Vector3(1.5, -2, -1.25).normalized()) and is_equal_approx(rn.len, 2.5) and is_equal_approx(rn.w, 0.4), "drop shape")
	check(is_equal_approx(rn.speed, 16.0 / 60.0) and absf(rn.splash - 0.02) < 1e-6, "speed and splash")
	# wisps (type 13): amplitude 180 x the second vector (x, y, x), periods in proportion
	var fx4 := StageFx.new({objects = [{type = 13, a = 0.0, b = 0.0, textures = [-1], matrix = [],
			points = [[1.0, 2.0, 3.0, 1.0, 0.0083, 0.0056, 0, 0]]}]})
	var w: Dictionary = fx4.wisps[0].w[0]
	check(w.amp.is_equal_approx(Vector3(0.0083, 0.0056, 0.0083) * 180.0), "wisp amplitude %s" % w.amp)
	check(w.per.x >= 600.0 * w.amp.x and w.per.x <= 650.0 * w.amp.x and is_equal_approx(w.per.w, (2 * w.amp.x + w.amp.y) * 123.21), "wisp periods")
	check(fx4.wisps[0].tails.size() == StageFx.WISP_TAILS, "6 tails per wisp")
	fx4.centre = Vector3.ZERO
	fx4.wisp_step(fx4.wisps[0], Vector3(0, 0, -100))           # wisp beyond the midpoint from the camera: stays lit
	check(fx4.wisps[0].w[0].fade == 1.0, "far side: fade 1")
	fx4.wisp_step(fx4.wisps[0], Vector3(0, 0, 100))            # camera on the wisp's side: fades out
	check(absf(fx4.wisps[0].w[0].fade - (1.0 - StageFx.WISP_FADE)) < 1e-6, "near side: fades by 0.025")
	# falling rocks (type 21): box at (0, 11, -10) size (1, 5, 1); camera at the origin looking at it -> a fall starts after
	# the wait; pieces appear below the box (y < 8.5) and fade out at the floor
	var fx5 := StageFx.new({objects = [{type = 21, a = 0.1, b = 0.1, textures = [-1], points = [[5.0, 13.0, 0.0, 1.0, 0.0028, 0.0006, 0.0, 0.0]],
			matrix = [1, 0, 0, 0, 0, 5, 0, 0, 0, 0, 1, 0, 0, 11, -10, 1]}]})
	var f: Dictionary = fx5.falls[0]
	check(f.size.is_equal_approx(Vector3(1, 5, 1)) and f.pts[0].pieces.size() == 5, "box and pieces")
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 11, 0))         # looks along -z, at the box
	var seen := 0.0
	var started := false
	for i in 120:
		fx5.fall_step(f, cam, 1.0 / 60.0)
		started = started or f.pts[0].live > 0
		for q in f.pts[0].pieces:
			if q.a > 0.0:
				seen = maxf(seen, q.a)
				check(q.p.y < 8.5 + 0.3, "a lit piece is below the box (%f)" % q.p.y)
	check(started and seen > 0.5, "a fall started and its pieces faded in (%f)" % seen)
	var cam2 := Transform3D(Basis.IDENTITY.rotated(Vector3.UP, PI), Vector3(0, 11, 0))   # looking away: no new fall
	var fx6 := StageFx.new({objects = [{type = 21, a = 0.1, b = 0.1, textures = [-1], points = [[5.0, 13.0, 0.0, 1.0, 0.0028, 0.0006, 0.0, 0.0]],
			matrix = [1, 0, 0, 0, 0, 5, 0, 0, 0, 0, 1, 0, 0, 11, -10, 1]}]})
	for i in 60:
		fx6.fall_step(fx6.falls[0], cam2, 1.0 / 60.0)
	check(fx6.falls[0].pts[0].live == 0, "box behind the camera: no fall")
	# leaf vortex (type 25): leaves circle the axis, sink to b / 2 and stay within the cone; the centre heads for the fan ahead
	var fx7 := StageFx.new({objects = [{type = 25, a = 2.0, b = 0.3, textures = [-1],
			matrix = [0.2, 0, 0, 0, 0, 1.5, 0, 0, 0, 0, 0.75, 0, 0, 0.05, 0, 1], points = [[3.0, 0.35, 1.4, 1.0, 0.0056, 0.0044, 0.0017, 0.0]]}]})
	var vx: Dictionary = fx7.vortices[0]
	var cam3 := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 6))
	var probe := fx7.rng.copy()
	var tg: Variant = StageFx.vortex_target(cam3, 0.05, fx7.rng)
	var word := probe.tt_int()
	check(fx7.rng.tti == probe.tti and fx7.rng.tt == probe.tt, "one TT800 word a pick")
	var fan: Array = StageFx.VORTEX_FAN.map(func(e): return Vector3(0, 0.05, 6) + Vector3(0, 0, -1).rotated(Vector3.UP, e.x / 12.0 * TAU) * e.y)
	fan = fan.filter(func(p): return Vector2(p.x, p.z).length() < StageFx.VORTEX_REACH)
	check(tg is Vector3 and (tg as Vector3).is_equal_approx(fan[word % fan.size()]), "the word's unsigned remainder picks the point (%s)" % [tg])
	check(StageFx.vortex_target(Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 30)), 0.05, fx7.rng) == null and probe.tt_int() >= 0
			and fx7.rng.tti == probe.tti and fx7.rng.tt == probe.tt, "no fan point within 8 m: the word drawn, no target")
	check(tg is Vector3 and tg.z < 6.0 and Vector2(tg.x, tg.z).length() < 8.0, "vortex target ahead of the camera, within 8 m (%s)" % [tg])
	var lit := 0
	for i in 120:
		fx7.vortex_step(vx, cam3, 1.0 / 60.0)
	for q in vx.kinds[0].leaves:
		lit += int(q.a > 0.0)
		var d: Vector3 = q.p - vx.p
		check(Vector2(d.x, d.z).length() < 3.0 and q.p.y >= vx.p.y + 0.15 - 1e-4, "leaf near the vortex, above b / 2 (%s)" % d)
	check(lit == 3, "all 3 leaves lit after 2 s (%d)" % lit)
	# wave sheet (type 28): grows until point0.x, then drops 4.9 t^2 and fades by 1 / point0.y
	var fx8 := StageFx.new({objects = [{type = 28, a = 3.9, b = 4.0, textures = [-1], points = [[1.5, 1.5, 1.0, 1, 0, 0, 0, 0],
			[-0.15, 0, 0, 1, 0, 0, 0, 0], [2.0, 3.0, 0, 1, 0, 0, 0, 0]], matrix = [9, 0, 0, 0, 0, 1, 0, 0, 0, 0, 15, 0, 0, -9, 0, 1]}]})
	var sh: Dictionary = fx8.sheets[0]
	var cam4 := Transform3D(Basis.IDENTITY, Vector3(0, 0, 50))
	for i in 12:                                                  # past the period: restart
		fx8.sheet_step(sh, cam4, 1.0 / 60.0)
	check(sh.t < 0.2 and sh.a == 1.0 and sh.w > 0.0 and sh.y == -9.0, "restart at the period, growing")
	for i in 120:
		fx8.sheet_step(sh, cam4, 1.0 / 60.0)
	check(sh.y < -9.0 and sh.a < 1.0, "after point0.x it drops and fades (y %f, a %f)" % [sh.y, sh.a])
	check(sh.rep == Vector2(2, 3) and sh.scroll0 == Vector2(-0.3, 0), "UV repeat and scroll")
	var tm := MeshInstance3D.new()
	tm.mesh = ArrayMesh.new()
	StageFx._fill_uv_tris(tm, [[[Vector3.ZERO, Vector2.ZERO, 1.0, 0.9], [Vector3.RIGHT, Vector2.RIGHT, 1.0, 0.9],
			[Vector3.UP, Vector2.UP, 1.0, 0.9]], [[Vector3.ZERO, Vector2.ZERO, 1.0], [Vector3.RIGHT, Vector2.RIGHT, 1.0],
			[Vector3.UP, Vector2.UP, 1.0]]])
	var uv2 := (tm.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array
	check(uv2.size() == 6 and absf(uv2[0].x + 0.1) < TOL and uv2[5].x == 0.0, "UV2.x = the Z scale less 1, 0 without one")
	tm.free()
	# GsDepth: Z = k z' / w as the depth of the plain projection (tools/test_draw_records.py's cases)
	check(absf(GsDepth.scaled_w(4.0, 1.0) - 4.0) < 1e-4, "k = 1: the same depth")
	# 2048 pixels from the centre of a 448-row frame: at half the angle's tangent t, |y| / w = 2048 / 224 t; a column is 1.0267 / 1.1 of a row
	var lim := GsDepth.reach(0.35)
	check(lim.is_equal_approx(Vector2(3.2 * 1.0266667 / 1.1, 3.2)), "the GS's coordinates end at %s" % lim)
	check(GsDepth.on_frame(Vector3(0, 6.39, -2), lim) and not GsDepth.on_frame(Vector3(0, -6.41, -2), lim) and not GsDepth.on_frame(Vector3(6.0, 0, -2), lim)
			and not GsDepth.on_frame(Vector3(0, 0, -0.079), lim) and not GsDepth.on_frame(Vector3(0, 0, 2), lim)
			and not GsDepth.on_frame(Vector3(0, 6.0, -2), lim, Vector2(0, 0.5)), "a point on it, past it, at the eye, behind it, a sprite's corner past it")
	check(GsDepth.wrapped(Vector3(0, 6.6, -2), lim).is_equal_approx(Vector3(0, -6.2, -2))
			and GsDepth.wrapped(Vector3(-lim.x * 2.0 * 2.25, 1, -2), lim).is_equal_approx(Vector3(-lim.x * 2.0 * 0.25, 1, -2))
			and GsDepth.wrapped(Vector3(1, 2, -2), lim).is_equal_approx(Vector3(1, 2, -2)),
			"a point past the GS's coordinates comes in again at the other side, at its depth")
	check(GsDepth.turned_box(Vector2(2, 1), 0.25).is_equal_approx(Vector2(1, 2))
			and GsDepth.turned_box(Vector2(1, 1), 0.625).is_equal_approx(Vector2.ONE * sqrt(2.0)), "a turned sprite's box")
	check(GsDepth.scaled_w(4.2, 1.1) < 4.0 and GsDepth.scaled_w(3.8, 0.9) > 4.0 and GsDepth.scaled_w(4.5, 1.2) < 4.0,
			"1.1 at 4.2 and 1.2 at 4.5 in front of 4, 0.9 at 3.8 behind it")
	check(absf(GsDepth.scaled_w(10.0, 1.2) - 1336010.25 / (1.2 * (-132.60104 + 133601.025) + 132.60104)) < 1e-3, "the formula")
	check(GsDepth.scaled_w(1e9, 2.0) == GsDepth.NEAR, "beyond the far end (10075 m) k z' / w < 0 wraps from the top: the nearest")
	check(absf(GsDepth.depth(0.0) - 1336010.25 / 132.60104) < 1e-2, "Z 0: the far end")
	# the 24-bit field of vftoi4 (tools/draw_records.py gs_z): wraps past 2^24, saturates from 2^27, a negative z from the top
	check(GsDepth.field(16777216.0 + 100.5) == 100.0, "Z wraps past 2^24")
	check(GsDepth.field(268435456.0) == 16777215.0 and GsDepth.field(INF) == 16777215.0, "Z saturates at the nearest")
	check(GsDepth.field(-10.0) == 16777206.0 and GsDepth.field(-1e12) == 0.0 and GsDepth.field(-INF) == 0.0,
			"a negative z: from the top, 0 once saturated")
	check(GsDepth.scaled_w(0.09, 1.2) > 1.2 and absf(GsDepth.scaled_w(0.1, 1.2) - 0.08334) < 1e-4,
			"a 1.2 sprite at 0.09 m wraps behind, at 0.1 m it stays near")
	check(absf(GsDepth.biased_w(4.5, 0.5) - 4.0) < 1e-4 and GsDepth.biased_w(0.5, 0.5) == GsDepth.NEAR,
			"w less the bias; at the bias the nearest")
	check(absf(GsDepth.biased_w(0.1, 0.05) - 0.13437) < 1e-4 and absf(GsDepth.biased_w(0.3, 0.5) - 0.13232) < 1e-4,
			"a glare strip at 0.1 m wraps to 0.134, a streak corner 0.2 m behind its bias to 0.132")
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	StageFx._fill(mi, [[Vector3.ZERO, Vector3.DOWN, Vector3.RIGHT, Vector3(1, -1, 0), 0.5]])
	var arr := (mi.mesh as ArrayMesh).surface_get_arrays(0)
	check((arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 6 and (arr[Mesh.ARRAY_COLOR] as PackedColorArray)[0].a8 == 64, "a quad = 2 triangles with the alpha")
	mi.free()


## 0116's flip-book strips (type 26, FUN_00288588 / FUN_00288320): the group waits b (0.25..0.4) s, plays its 2 x 2 cells at
## 10 frames a second, then waits b (0.75..1.25) s; the camera factor fades the strips out when it looks away.
func _flipbooks() -> void:
	var pts := [[2.0, 2.0, 10.0, 1.0, 0.0, 0.0, 0.0, 0.0]]
	for v in [[0, 1, 0], [1, 1, 0], [0, 0, 0], [1, 0, 0]]:
		pts.append([float(v[0]), float(v[1]), -10.0, 1.0, 0.0, 0.0, 0.0, 0.0])
		pts.append([float(v[0]), 1.0 - v[1], 0.8, 1.0, 0.0, 0.0, 0.0, 0.0])
	pts.append([0.5, 0.5, -10.0, 1.0, 0.0, 0.0, 0.0, 0.0])      # the sound point
	var rec := {"type": 26, "matrix": [], "a": 1.0, "b": 1.0, "textures": [-1], "points": pts}
	var fx := StageFx.new({"objects": [rec, rec.duplicate(true)]}, -1, 7)
	check(fx.flipbooks.size() == 2 and fx.flipbooks[0].verts.size() == 4 and fx.fb_groups.size() == 1, "two strips of 4 vertices, one group")
	check(fx.fb_dir.is_equal_approx(Vector3(0.5, 0.5, -10).normalized()), "the strips' direction")
	var cam := Transform3D(Basis.IDENTITY, Vector3.ZERO)        # looking down -z, towards the strips
	var dt := 1.0 / 60.0
	var starts: Array[int] = []
	var cells := {}
	var was := false
	for f in 240:
		fx.flipbook_step(cam, dt)
		var on: bool = fx.flipbooks[0].on
		if on and not was:
			starts.append(f + 1)
			check(fx.sounds.size() == 2 and fx.sounds.all(func(e): return e[0] == 0xce and e[1] == Vector3(0.5, 0.5, -10)),
					"every strip's start sounds 0xce at its sound point (%s)" % [fx.sounds])
		elif not fx.sounds.is_empty():
			check(false, "a sound outside a start (frame %d)" % f)
		fx.sounds.clear()
		if on:
			cells[Vector2i(fx.flipbooks[0].col, fx.flipbooks[0].row)] = true
		was = on
	check(starts.size() >= 2 and starts[0] >= 15 and starts[0] <= 26, "first play after 0.25..0.4 s (%s)" % [starts])
	for i in starts.size() - 1:
		check(starts[i + 1] - starts[i] >= 24 + 45 and starts[i + 1] - starts[i] <= 26 + 76, "the next after the cells and 0.75..1.25 s (%s)" % [starts])
	check(cells.size() == 4 and fx.flipbooks[1].on == fx.flipbooks[0].on, "all 4 cells, both strips together")
	check(StageFx.fb_facing(Vector3(0, 0, -1), Vector3(0, 0, -1)) == 1.0 and StageFx.fb_facing(Vector3(0, 0, 1), Vector3(0, 0, -1)) == 0.0
			and absf(StageFx.fb_facing(Vector3(sqrt(0.84), 0, 0.4), Vector3(0, 0, -1)) - 0.2) < 1e-6, "camera factor 1 / 0 / 2 d + 1")


## Lightning (types 2 / 23, FUN_00159dc8): the control indices, a bolt's points and strip, the controller's first strike after
## 182 frames, the build over the shared 5 steps a frame, the flash and the weight words of the control point.
func _lightning() -> void:
	check(StageFx.lgt_index(0.0027777778) == 1 and StageFx.lgt_index(-0.0083333) == 3 and StageFx.lgt_index(0.0) == 0,
			"indices: turns x 360 rounded half away from zero")
	var r := GameRng.seeded(5)
	var a := Vector3(0, 20, 0)
	var b := Vector3(0, 0, 0)
	var cam := Vector3(0, 10, 30)
	var pts := StageFx.lgt_points(a, b, 40, 1.0, cam, r)
	check(pts[0] == a and pts[-1] == b and pts.size() >= 2 and pts.size() <= 40, "endpoints kept, at most n points (%d)" % pts.size())
	var steps := 0
	for i in pts.size() - 1:
		var d: float = (pts[i] as Vector3).distance_to(pts[i + 1])
		if absf(d - 1.0) < 1e-4:
			steps += 1
		else:
			check(d < 2.0 + 1e-4, "the fronts meet within 2 seg (%.3f)" % d)
	check(steps >= pts.size() - 2, "every other step is one segment (%d of %d)" % [steps, pts.size() - 1])
	# the strip of a straight bolt seen side on: width / 4 at the start, width / 2 inside; a branch ends in its tip
	var line: Array = [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(0, 2, 0), Vector3(0, 3, 0)]
	var s0 := StageFx.lgt_strip(line, 2.0, false, Vector3(0, 1, 10))
	check(s0.size() == 4 and absf((s0[0][0] as Vector3).distance_to(s0[0][1]) - 1.0) < 1e-5
			and absf((s0[1][0] as Vector3).distance_to(s0[1][1]) - 2.0) < 1e-5, "main bolt: widths 1 then 2")
	check((s0[3][0] as Vector3).distance_to(s0[3][1]) > 1.0 and s0[0][2] == 0.0 and s0[1][2] == 1.0, "wide end, v alternates")
	var s1 := StageFx.lgt_strip(line, 2.0, true, Vector3(0, 1, 10))
	check(s1[3][0] == s1[3][1] and s1[3][0] == line[3], "a branch ends in its tip")
	# a type 23 record: point 0 the cloud, point 1 the control point (word 1 = flash, word 2 inverted), point 2 the target
	var m := [1.0, 0, 0, 0, 0, 5.0, 0, 0, 0, 0, 25.0, 0, 1.0, 0, 0, 1]
	var rec := {"type": 23, "matrix": m, "a": 1.0, "b": 2.0, "textures": [-1, -1, -1], "points": [
			[0.0, 30.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 1.0, 0.0, 1.0 / 360.0, -2.0 / 360.0, 0.0],
			[5.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]]}
	var fx := StageFx.new({"objects": [rec], "model_tables": {"words": [0, 100, 200], "mats": []}}, -1, 3)
	check(fx.lightning.size() == 1 and fx.lightning[0].cnt == 1, "one record, one target")
	var anim := StageAnim.new({})
	anim.consts[100] = [1.0]
	anim.consts[200] = [1.0]
	var c: Dictionary = fx.lightning[0]
	var strike := -1
	var lit := -1
	var dark := -1
	var words_ok := true
	var peak := 0.0
	var heard := []
	for f in 900:
		fx.lightning_step(Vector3(0, 2, 40), anim)
		for e in fx.sounds:
			heard.append([f + 1, e[0]])
			check(e[1] == StageFx.LGT_SE_POINT, "thunder at (0, 10, 100)")
		fx.sounds.clear()
		if strike < 0 and int(c.state) == 2:
			strike = f + 1
			# a task runs in the frame that makes it (sc3_task_create puts it behind its maker, sc3_task_run goes on to it).
			# Regression: the bolt and its branches began a frame late each
			check(int(c.bolts[0].step) == 1 and not (c.bolts[0].pts as Array).is_empty(), "the bolt's points in the strike's frame")
		if lit < 0 and c.flash > 0.0:
			lit = f + 1
			check(c.bolts.any(func(bo): return bo.shown) and c.clouds.all(func(cl): return cl.shown), "bolt and clouds shown with the flash")
			check(not c.spark.is_empty() and c.bits.size() >= 4 and c.bits.size() <= 8, "near record: glow and 4..8 sparks (%d)" % c.bits.size())
		if lit > 0 and dark < 0 and int(c.state) == 0:
			dark = f + 1
		peak = maxf(peak, c.flash)
		words_ok = words_ok and anim.consts[100][0] == c.flash and anim.consts[200][0] == maxf(1.0 - c.flash * 0.5, 0.0)
	check(strike == 182, "the first strike on frame 182 (%d)" % strike)
	# a branch goes behind the bolt that makes it, so its points are laid in that frame too
	var straight: Array = []
	for k in 12:
		straight.append(Vector3(0.0, 0.0, float(k)) if k < 3 else Vector3(float(k - 2), 0.0, 2.0))    # one bend of 1/4 turn
	fx.lgt.budget = StageFx.LGT_BUILD
	c.bolts.clear()
	c.made = 0
	c.done = 0
	fx._lgt_bolt(c, false, 1.0, 1.0, 100.0, 1.0, straight[0], straight[-1])
	c.bolts[0].merge({"pts": straight, "step": 2}, true)
	fx._lgt_bolts(c, Vector3(0, 2, 40))
	check(c.bolts.size() == 2 and int(c.bolts[0].step) == 3 and int(c.bolts[1].step) == 1 and int(fx.lgt.budget) == StageFx.LGT_BUILD - 2,
			"a branch is built from its maker's frame on (%d bolts)" % c.bolts.size())
	check(lit > strike + 3 and lit < strike + 40, "the flash after the bolt is built (frame %d)" % lit)
	check(dark > lit and int(fx.lgt.active) >= 0 and peak <= 2.0 and peak >= 0.5, "the flash ends (frame %d, peak %.2f)" % [dark, peak])
	check(words_ok, "word 1 = the flash, word 2 = 1 - flash / 2")
	check(heard.size() >= 2 and heard[0][1] == 0xca and heard[0][0] > lit + StageFx.LGT_FLICKER and heard[0][0] <= lit + StageFx.LGT_FLICKER + 2
			and heard[1][1] == 0xce and heard[1][0] - heard[0][0] >= 12 and heard[1][0] - heard[0][0] <= 36,
			"a near strike: 0xca the frame after the flicker, 0xce 12..36 frames later (%s, lit %d)" % [heard, lit])
	_thunder()


## LgtSE (FUN_001594c0) alone: requests only while idle; flag 2 waits 72..120 frames for 0xcc, flag 4 sounds 0xce at once, each
## followed by its rest.
func _thunder() -> void:
	var fx := StageFx.new({}, -1, 11)
	var ignored := true
	for trial in 20:
		fx.lgt_se_request(StageFx.LGT_SE_FLAG_FAR)
		var at := -1
		var idle := -1
		for f in 400:
			fx.lgt_se_step()
			if not fx.sounds.is_empty():
				check(at < 0 and fx.sounds.size() == 1 and fx.sounds[0][0] == StageFx.LGT_SE_FAR, "one 0xcc (%s)" % [fx.sounds])
				at = f + 1
				fx.sounds.clear()
			if int(fx.lgt_se.state) == 0:
				idle = f + 1
				break
			fx.lgt_se_request(StageFx.LGT_SE_FLAG_ROLL)      # ignored while busy
			ignored = ignored and int(fx.lgt_se.flags) == 0
		check(at >= 72 and at <= 120, "0xcc after 72..120 frames (%d)" % at)
		check(idle - at >= 36 and idle - at <= 72, "then 36..72 frames of rest (%d)" % (idle - at))
	check(ignored, "requests are dropped while busy")
	fx.lgt_se_request(StageFx.LGT_SE_FLAG_ROLL)
	fx.muted = true                                      # FUN_002780f0 closed: the update returns at once
	var held := fx.rng.copy()
	fx.lgt_se_step()
	check(int(fx.lgt_se.flags) == StageFx.LGT_SE_FLAG_ROLL and fx.sounds.is_empty() and fx.rng.same_state(held),
			"a closed gate: the request kept, nothing sounds, no draw")
	fx.muted = false
	fx.lgt_se_step()
	check(fx.sounds.size() == 1 and fx.sounds[0][0] == StageFx.LGT_SE_ROLL, "flag 4: 0xce at once")


## 0102's cannon shot sprites (StageFx.splash_step over StageAnim's events): the shot follows the path, fades after the impact
## Each object draws from the game's generators in its function's order and form (stage-geometry.md 3.1 "Random numbers"):
## a copy of the generator taken before the step, drawn as the game's function draws, ends in the same state.
func _generators() -> void:
	var fx := StageFx.new({}, -1, 4)
	# FUN_00166228: a spray particle draws MT, Park-Miller, an MT word, Park-Miller, libc, MT, Park-Miller twice (the
	# velocity's w unread), libc, MT
	var g := fx.rng.copy()
	var parts := fx._spray_parts({rec = {level = 3}, height = 1.0, radius = 1.0, pd = 0.0}, Vector3.ZERO)
	for i in 3:
		g.mt_float(); g.pm_float(); g.mt_int(); g.pm_float(); g.libc_float(); g.mt_float(); g.pm_float(); g.pm_float()
		g.libc_float(); g.mt_float()
	check(parts.size() == 3 and fx.rng.same_state(g), "spray: ten draws a particle on MT, Park-Miller and libc")
	# FUN_00157740: a lightning record's rest +0x90 and its counter +0x8c from two TT800 draws
	var m := [1.0, 0, 0, 0, 0, 5.0, 0, 0, 0, 0, 25.0, 0, 1.0, 0, 0, 1]
	var rec := {"type": 2, "matrix": m, "a": 1.0, "b": 2.0, "textures": [-1, -1, -1], "points": [
			[0.0, 30.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0], [5.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]]}
	g = GameRng.seeded(6)
	var lf := StageFx.new({"objects": [rec]}, -1, 6)
	var rest := int(float(StageFx.FPS * 20) * (g.tt_float() * 0.79999995 + 0.39999998))
	check(lf.lightning[0].rest == rest and lf.lightning[0].t == int(float(rest) * g.tt_float()) and lf.rng.same_state(g),
			"lightning record: rest 20 s x (0.4 .. 1.2), the counter within it, TT800")
	# FUN_0015cd40 / FUN_0015d168: a puff draws five TT800 numbers (life, spin, its sign, the unread +4, the flip), the next
	# interval one more
	var b := StageBreath.new({"matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 1, 0, 1], "a": 0.25, "b": 0.3}, null, GameRng.seeded(2))
	b.breathe(0, StageBreath.COMMAND_TIME, true, 0, 0)
	g = b.rng.copy()
	b.step(1.0 / 60.0, func(_s, _k): return Transform3D.IDENTITY, [Vector3.ZERO, Vector3.ZERO], [[0, 0], [0, 0]])
	for i in 6:
		g.tt_int()
	check(b.puffs.filter(func(p): return p.on).size() == 1 and b.rng.same_state(g), "breath: six TT800 draws for a puff and the interval")
	# FUN_00291500: a cascade streak draws four Park-Miller numbers
	var k := 1.0 / 360.0
	var cs := StageCascade.new({"a": 4.0, "b": 2.0, "points": [[0.0, 9.0, 0.0, 1.0, 0.1 * k, 18.0 * k, 1.0 * k, 0.0],
			[0.0, 0.0, 0.0, 1.0, 0.0, 10.0 * k, 0.0, 0.0]]}, [null, null], GameRng.seeded(8))
	g = cs.rng.copy()
	for i in 7:
		cs.step(Vector3(0, 2, 20))
	for i in 4:
		g.pm_float()
	check(cs.count == 1 and cs.rng.same_state(g), "cascade: four Park-Miller draws a streak")
	# FUN_002ec960 / the snow's update: two libc floats every frame, whatever the count
	var vp := SubViewport.new()                         # a view of the camera's own size
	vp.size = Vector2i(640, 448)
	root.add_child(vp)
	var camera := Camera3D.new()
	vp.add_child(camera)
	var sr := StageFx.new({"objects": [{"type": StageFx.TYPE_RAIN, "matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -1, 0, 1],
			"a": 0, "b": 1.0, "points": [], "textures": [-1, -1]}, {"type": StageFx.TYPE_SNOW, "matrix": [], "a": 0, "b": 1.0,
			"points": [], "textures": [-1]}]}, -1, 9)
	g = sr.rng.copy()
	sr.rain_step(sr.rains[0], camera, Callable())
	sr.snow_step(sr.snows[0], camera, null, Callable())
	check(sr.rains[0].r1 == g.libc_float() and sr.rains[0].r2 == g.libc_float() and sr.snows[0].r1 == g.libc_float()
			and sr.snows[0].r2 == g.libc_float() and sr.rng.same_state(g), "rain and snow: the frame's two libc numbers")
	# regression 2026-12-25: the snow, the rain and the wisps go by the view they make themselves (the weighted eye, the heaviest
	# sub-camera's angles), not by the drawn one with its shake
	var own := StageFx.new({"objects": [{"type": StageFx.TYPE_RAIN, "matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -1, 0, 1],
			"a": 8.0, "b": 1.0, "points": [], "textures": [-1, -1]}, {"type": StageFx.TYPE_SNOW, "matrix": [], "a": 8.0, "b": 1.0,
			"points": [], "textures": [-1]}, {type = 13, a = 0.0, b = 0.0, textures = [-1], matrix = [],
			points = [[1.0, 2.0, 3.0, 1.0, 0.0083, 0.0056, 0, 0]]}]}, -1, 9)
	own.view = Transform3D(Basis.IDENTITY, Vector3(0, 0, 1000))
	camera.position = Vector3(0, 0, -1000)
	for i in 8:
		own.step(1.0 / 60.0, camera)
	var apart := func(ps: Array, on: Array) -> bool:
		for i in ps.size():
			if on[i] and absf((ps[i] as Vector3).z - 1000.0) > 100.0:
				return false
		return on.has(true)
	check(apart.call(own.snows[0].p, own.snows[0].on), "the snow falls about the tasks' own view")
	check(apart.call(own.rains[0].p, range(own.rains[0].p.size()).map(func(_i): return true)), "the rain too")
	check(own.wisps[0].w[0].fade < 1.0, "the wisps fade on the side of that eye")
	vp.free()
	# FUN_0016b710: a new meteor segment from seven libc floats
	var ss := StageSound.new(-1, [], [], 5)
	g = ss.rng.copy()
	ss.meteor_slots(Vector3.ZERO, 1.0 / 60.0)
	var mt: Dictionary = ss.meteor
	var a := Vector3(g.libc_float() * 10.0 + 25.0, g.libc_float() * 10.0 + 5.0, g.libc_float() * 5.0 - 15.0)
	var bx := -20.0 - g.libc_float() * 10.0
	var bv := Vector3(bx, g.libc_float() * 10.0 - 15.0, g.libc_float() * 5.0 - 17.0)
	check(mt.a == a and mt.b == bv and mt.rate == 1.0 / (g.libc_float() * 4.0 + 6.0) and ss.rng.same_state(g),
			"meteor sound: the segment and its rate from libc")
	# `share`: the host's generator reaches the objects the stage made
	var shared := GameRng.seeded(10)
	var sh := StageFx.new({"objects": [{"type": StageFx.TYPE_BREATH, "matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 1, 0, 1],
			"a": 0.25, "b": 0.3, "points": [], "textures": [-1]}]})
	sh.share(shared)
	check(sh.rng == shared and sh.breath.rng == shared, "share: the stage and its breath draw from the host's generator")


## with its trail dying from the tail; the spray rises, falls and fades out below its start height.
func _splash() -> void:
	var fx := StageFx.new({"objects": [{"type": 15, "matrix": [], "a": 0, "b": 0, "points": [], "textures": [-1, -1]}]})
	check(not fx.splash.is_empty(), "type 15 sets up the splash sprites")
	var w := {shot_pos = Vector3(0, 10, 0), at = Vector3.ZERO, events = [{kind = "shot"}]}
	fx.splash_step(w, Transform3D.IDENTITY)
	check(fx.splash.shot.on and w.events.is_empty(), "shot started, events consumed")
	for i in 3:
		w.shot_pos += Vector3(0, -1, 0)
		fx.splash_step(w, Transform3D.IDENTITY)
	var l0: Vector3 = fx.splash.shot.links[0].pos
	check(fx.splash.shot.pos == Vector3(0, 7, 0) and l0.y > 7.0 and l0.y < 8.0, "the first link trails the shot (%s)" % l0)
	w.at = Vector3(0, 6, 0)
	w.events.append({kind = "land"})
	for i in 6:
		fx.splash_step(w, Transform3D.IDENTITY)
	check(not fx.splash.shot.on, "the shot is gone a few frames after the impact")
	# on the rocking stage: the shot takes each frame's M^-1 (FUN_00167d58), its trail and drift go on from the drawn places
	w = {shot_pos = Vector3(0, 10, 0), at = Vector3.ZERO, events = [{kind = "shot"}]}
	fx.splash_step(w, Transform3D(Basis.IDENTITY, Vector3(1, 0, 0)))
	fx.splash_step(w, Transform3D(Basis.IDENTITY, Vector3(2, 0, 0)))
	check(fx.splash.shot.pos == Vector3(2, 10, 0) and is_equal_approx(fx.splash.shot.links[0].pos.x, 1.75),
			"the first link lies between the shot's two places (%s)" % fx.splash.shot.links[0].pos)
	w.at = Vector3(0, 9, 0)
	w.events.append({kind = "land"})
	fx.splash_step(w, Transform3D(Basis.IDENTITY, Vector3(3, 0, 0)))
	var fell: Vector3 = Vector3(3, 9, 0) + (Vector3(0, 9, 0) - Vector3(2, 10, 0)) * StageFx.SHOT_DRAG
	check(fx.splash.shot.pos.is_equal_approx(fell), "it drifts by the end less the last drawn place (%s, %s)" % [fx.splash.shot.pos, fell])
	var stay: Vector3 = fx.splash.shot.pos + fx.splash.shot.v * StageFx.SHOT_DRAG
	fx.splash_step(w, Transform3D(Basis.IDENTITY, Vector3(9, 0, 0)))
	check(fx.splash.shot.pos.is_equal_approx(stay), "and no longer follows the stage")
	var col := {rec = {level = 0}, height = 1.0, radius = 1.0, pd = 0.0}
	var parts := fx._spray_parts(col, Vector3.ZERO)
	check(parts.size() == StageFx.SPRAY_DEFAULT, "32 particles for a record level of 0")
	var top := 0.0
	var on := true
	for f in 600:
		StageFx.spray_step(parts, minf(f / 160.0, 1.0))
		for q in parts:
			top = maxf(top, q.pos.y)
	on = parts.any(func(q): return q.on)
	check(top > 1.0 and not on, "the spray rises %.1f m and fades out below its start" % top)


## Grand Labyrinth's fireflies (FUN_002891a0 ..): they light up over their life, stay inside the octagon and scatter from a fighter.
func _fireflies() -> void:
	check(StageFx.ff_wall(Vector3(0, 2, 0)) == [6, 19.0], "centre: zone 6, 19 m from the x wall")
	check(StageFx.ff_wall(Vector3(0, 2, -17)) == [4, 0.5], "beyond z -12.5: zone 4, wall at 17.5")
	var w: Array = StageFx.ff_wall(Vector3(-14.5, 0, -15.0))
	check(w[0] == 0 and absf(w[1]) < 0.1, "zone 0 corner line from (-19, -12.5) to (-10, -17.5) (%s)" % [w])
	var fx := StageFx.new({"objects": [{"type": 7, "matrix": [], "a": 0.135, "b": 0, "points": [], "textures": [-1]}]})
	check(fx.fireflies.size() == 1 and fx.fireflies[0].parts.size() == 60, "60 fireflies")
	fx.fighters = [Vector3(-1, 0, 0), Vector3(1, 0, 0)]
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 8))
	var lit := 0
	var out := 0
	for f in 1200:
		fx.firefly_step(fx.fireflies[0], cam, null)
	for q in fx.fireflies[0].parts:
		if q.on and q.alpha > 0.05:
			lit += 1
		if absf(q.pos.x) > 21.0 or absf(q.pos.z) > 19.5:
			out += 1
	check(lit > 10, "after 20 s %d fireflies glow" % lit)
	check(out == 0, "none left the arena (%d outside)" % out)
	check(fx.ff_near(Vector3(-1, 1.2, 0.5)) == 3 and fx.ff_near(Vector3(-1, 1.2, 2.2)) == 1 and fx.ff_near(Vector3(9, 1, 9)) == 0,
		"nearness classes 3 / 1 / 0 around a fighter's chest")


## Type 24 (StageBreath): the record's matrix holds the parameters (translation, Euler x 360, axis lengths); command 49 makes a
## fighter breathe 0.4 s: the first puff leaves the mouth at once, 0.03 m out along (lip - mean of the cheeks and the jaw), at
## speed x dt a frame, damped, rising, growing from 0.02 and fading in / out; at most 20 puffs a fighter; no breath while out.
func _breath() -> void:
	var rot := StageAnim.euler(0.5 / 360.0, 0.8 / 360.0, 0.2 / 360.0)
	var m := Transform3D(Basis(rot.x * 0.05, rot.y * 0.5, rot.z * 0.8), Vector3(1.5, 0.9, 0.1))
	var rows := [m.basis.x.x, m.basis.x.y, m.basis.x.z, 0.0, m.basis.y.x, m.basis.y.y, m.basis.y.z, 0.0,
			m.basis.z.x, m.basis.z.y, m.basis.z.z, 0.0, m.origin.x, m.origin.y, m.origin.z, 1.0]
	var b := StageBreath.new({"matrix": rows, "a": 0.25, "b": 0.3}, null, GameRng.seeded(0))
	check(absf(b.speed - 1.5) < TOL and absf(b.damping - 0.9) < TOL and absf(b.rise - 0.1) < TOL, "translation: speed, damping, rise")
	check(absf(b.wind_gain - 0.5) < 1e-3 and absf(b.wind_damping - 0.8) < 1e-3 and absf(b.growth - 0.2) < 1e-3, "Euler x 360: wind gain, damping, growth")
	check(absf(b.fade_in - 0.05) < TOL and absf(b.fade_out - 0.5) < TOL and absf(b.life - 0.8) < TOL, "axis lengths: fade in / out, life")
	var slots := {75: Vector3(0, 1.5, 0.05), 67: Vector3(0, 1.5, -0.05), 81: Vector3(0, 1.45, 0), 78: Vector3(0.1, 1.5, 0)}
	var at := func(_side: int, slot: int) -> Transform3D: return Transform3D(Basis.IDENTITY, slots.get(slot, Vector3.ZERO))
	var dt := 1.0 / 60.0
	var states := [[0, 0], [0, 0]]
	var winds := [Vector3.ZERO, Vector3.ZERO]
	b.breathe(0, StageBreath.COMMAND_TIME, false, 0, 0)
	b.step(dt, at, winds, states)
	check(b.puffs.filter(func(p): return p.on).is_empty(), "no breath while out")
	b.breathe(0, StageBreath.COMMAND_TIME, true, 0xf, 0)
	check(b.sides[0].time == 0.0, "no breath in state 0xf")
	b.breathe(0, StageBreath.COMMAND_TIME, true, 0, 0)
	b.step(dt, at, winds, states)
	var on := b.puffs.filter(func(p): return p.on)
	check(on.size() == 1, "the first puff at once")
	var c := Vector3(0, 1.5 + 1.5 + 1.45, 0) / 3.0
	var d := (Vector3(0.1, 1.5, 0) - c).normalized()
	var v0 := d * 1.5 * dt
	var want := d * 0.03 + Vector3(0.1, 1.5, 0) + v0 * 0.9 + Vector3(0, 0.1 * dt, 0)
	check((on[0].pos as Vector3).distance_to(want) < 1e-5, "out of the mouth, then one frame of flight (%s vs %s)" % [on[0].pos, want])
	check(absf(on[0].size - (0.02 + 0.2 * dt)) < 1e-6 and absf(on[0].a - 0.3 * dt / 0.05) < 1e-5, "grows, fades in")
	for k in 200:
		b.breathe(0, 10.0, true, 0, 0)
		b.step(dt, at, winds, states)
	check(b.sides[0].count <= StageBreath.SIDE_MAX and b.sides[0].count == b.puffs.filter(func(p): return p.on).size(), "at most 20 a fighter")
	for k in 120:
		b.sides[0].time = 0.0
		b.step(dt, at, winds, states)
	check(b.puffs.filter(func(p): return p.on).is_empty() and b.sides[0].count == 0, "all gone after their life")


## Type 29 (StageSplash): a splash = 9 + 9 sheets at once and 18 after 17 frames, droplet groups of 70 / 100 with ripple pools of
## half their size; a sheet's outer ring rises by b / 60 a frame less 0.0109 a frame, spreads by a / 60, the inner vertices sit
## at half of it plus a / 16; everything fades and ends.
func _water() -> void:
	var w := StageSplash.new([null, null, null], GameRng.seeded(0))
	var at := Vector3(1, 0.5, 2)
	w.start(at)
	var sp: Dictionary = w.splashes[0]
	check(sp.waves.size() == 36 and sp.drops.size() == 2 and sp.drops[0].parts.size() == 70 and sp.drops[1].parts.size() == 100
		and sp.drops[0].ripples.size() == 35 and sp.drops[1].ripples.size() == 50, "36 sheets, 70 + 100 droplets, 35 + 50 ripples")
	var w0: Dictionary = sp.waves[0]
	w.step(0.0)
	check(absf(w0.p[1].y - (17.0 / 60.0 + StageSplash.WAVE_FALL)) < 1e-6 and absf(w0.p[1].x - (2.0 / 8.0 + 2.0 / 60.0)) < 1e-6,
		"the outer ring rises and spreads (%s)" % w0.p[1])
	check((w0.p[0] as Vector3).is_equal_approx(w0.p[1] * 0.5 + Vector3(2.0 / 16.0, 0, 0)), "the inner vertex at half plus a / 16")
	check(sp.waves[18].p[1].y == 0.0 and sp.waves[18].delay == StageSplash.WAVE_LATE - 1.0, "the third ring waits 17 frames")
	check(not sp.drops[0].ripples[0].free and (sp.drops[0].ripples[0].c as Vector3) == at, "the first group's ripple at the splash")
	var landed := false
	for f in 600:
		w.step(0.0)
		for g in sp.drops:
			for r in g.ripples.slice(1):
				landed = landed or not r.free
		if w.splashes.is_empty():
			break
	check(landed, "landing droplets ripple")
	check(w.splashes.is_empty(), "the splash ends")


## Type 14 (StageCascade): the point pairs' second vectors x 360 are the parameters; a faucet drops a streak every interval
## (0.1 s = 6 frames) under its cap; the streak falls at speed / 60 a frame, starts a splash sprite at B when its tail gets
## there and ends when its head does; the sprite runs 8 frames of its sheet over 16 frames, then the counts drop.
func _cascade() -> void:
	var k := 1.0 / 360.0
	var rec := {"a": 4.0, "b": 2.0, "points": [[0.0, 9.0, 0.0, 1.0, 0.1 * k, 18.0 * k, 1.0 * k, 0.0],
			[0.0, 0.0, 0.0, 1.0, 0.0, 10.0 * k, 0.0, 0.0]]}
	var cs := StageCascade.new(rec, [null, null], GameRng.seeded(0))
	var f: Dictionary = cs.faucets[0]
	check(absf(f.interval - 0.1) < 1e-5 and absf(f.speed - 18.0) < 1e-4 and absf(f.ring - 0.1) < 1e-6 and f.cap == 2 and cs.cap == 4,
		"faucet parameters (x 360)")
	var cam := Vector3(0, 2, 20)
	for i in 7:                                          # 0.1 s (the record's float32 0.09999999 makes it frame 6)
		cs.step(cam)
	check(cs.count == 1 and f.count == 1, "the first streak after 0.1 s")
	var s: Dictionary = cs.streaks.filter(func(x): return x.on)[0]
	check(absf((s.v as Vector3).length() - 0.3) < 1e-5 and absf((s.streak as Vector3).length() - 1.5) < 1e-5, "18 / 60 a frame, 1.5 m long")
	for i in 30:
		cs.step(cam)
	check(f.count == 2 and cs.count == 2, "the faucet's cap of 2 holds")
	var rung := false
	for i in 40:
		cs.step(cam)
		rung = rung or cs.rings.any(func(r): return r.on)
	check(rung, "a splash sprite where the streak lands")
	for i in 40:
		cs.step(cam)
	check(cs.streaks.filter(func(x): return x.on).size() <= 2 and cs.count <= 2, "the counts drop when the sprites end")
	var q := StageCascade.ribbon(Vector3(0, 0, -5), Vector3(0, 1, -5), 0.04)
	check(q.size() == 4 and absf((q[1] - q[0]).length() - 0.08) < 1e-6 and absf(q[2].y - 1.016) < 1e-6, "the ribbon: 0.08 wide, ends 0.016 out")


## Type 65 (StageGrass): 50 blades drift by their velocity and spin; one that leaves the view is gone, and with a Twister (or after
## one) it comes back at a view edge within 30 m (or the far plane) and fades in / out over the nearest and farthest 3 m.
func _grass() -> void:
	# Regression: without a Twister the blades came back for ever; FUN_002f7138 leaves the count +0xf0 at 0 (commands_twister1.json)
	var bare := StageGrass.new(null, GameRng.seeded(0))
	var near_view := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 6))
	for i in 4:
		bare.step(near_view, Vector2(0.7, 0.4), func(_x, _z): return 0.0)
	var left := bare.blades.filter(func(b: Dictionary) -> bool: return b.on).size()
	check(left > 0 and left < 50, "the blades in view fly on, the others are gone (%d)" % left)
	for i in 4:
		bare.step(Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 40)), Vector2(0.7, 0.4), func(_x, _z): return 0.0)
	check(bare.blades.all(func(b: Dictionary) -> bool: return not b.on), "out of the view: none is left")
	var still: Vector3 = bare.blades[0].pos
	bare.step(near_view, Vector2(0.7, 0.4), func(_x, _z): return 0.0)
	check(bare.blades[0].pos == still, "a gone blade stands still")
	bare.twister = {center = Vector3.ZERO, active = false, radius = 1.0}
	bare.step(near_view, Vector2(0.7, 0.4), func(_x, _z): return 0.0)
	check(bare.blades.all(func(b: Dictionary) -> bool: return not b.on), "a Twister switched off calls none back")
	bare.twister.active = true
	bare.step(near_view, Vector2(0.7, 0.4), func(_x, _z): return 0.0)
	check(bare.blades.all(func(b: Dictionary) -> bool: return b.on and b.a == 0.0), "an active one all at once, unseen in that frame")
	bare.twister = {}
	for i in 4:
		bare.step(Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 90)), Vector2(0.7, 0.4), func(_x, _z): return 0.0)
	check(bare.blades.all(func(b: Dictionary) -> bool: return b.on), "and they keep coming back after it")
	var g := StageGrass.new(null, GameRng.seeded(0))
	g.count = StageGrass.BLADES
	check(g.blades.size() == 50, "50 blades")
	var b0: Dictionary = g.blades[0]
	var p0: Vector3 = b0.pos
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 40))     # far from the start box: every blade is out of view
	var half := Vector2(0.7, 0.4)
	g.step(cam, half, func(_x, _z): return 0.0)
	check((b0.pos as Vector3) != p0 + (b0.v as Vector3) or g.frame == 1, "one frame")
	for i in 8:
		g.step(cam, half, func(_x, _z): return 0.0)
	var inv := cam.affine_inverse()
	var inside := 0
	for b in g.blades:
		var c: Vector3 = inv * (b.pos as Vector3)
		var z := -c.z
		if z > -0.5 and z <= StageGrass.DEPTH + 0.5:      # the edge places may lie off screen (FUN_002f7698's offsets)
			inside += 1
	check(inside == 50, "every blade back in front within 30 m (%d)" % inside)
	check(is_equal_approx(StageGrass.new(null, GameRng.seeded(0))._spawn(4, half).z, StageGrass.DEPTH), "place 4: the far plane")
	# the Twister: active -> strength 90, a blade 2 m off at 1 m height moves toward the centre on a spiral and, within its
	# radius, rises; inactive -> the strength falls 1 a frame
	var tw := StageGrass.new(null, GameRng.seeded(0))
	tw.twister = {center = Vector3.ZERO, active = true, radius = 3.0}
	var bt: Dictionary = tw.blades[0]
	bt.v = Vector3.ZERO
	bt.pos = Vector3(2, 1, 0)
	var view := Transform3D(Basis.IDENTITY, Vector3(0, 1, 6))
	tw.step(view, half, func(_x, _z): return 0.0)
	var q: Vector3 = bt.pos
	check(tw.strength == StageGrass.TWIST_HOLD, "active: strength 90")
	check(q.x < 2.0 and absf(q.z) > 1e-4, "pulled in on a spiral (%s)" % q)
	check(q.y > 1.0, "within the radius it rises (%s)" % q)
	tw.twister.active = false
	tw.step(view, half, func(_x, _z): return 0.0)
	check(tw.strength == StageGrass.TWIST_HOLD - 1.0, "inactive: the strength falls by 1 a frame")
	# Regression: a blade put back at the view's edge was drawn in that frame already, by its new depth's alpha
	var back := StageGrass.new(null, GameRng.seeded(0))
	back.count = StageGrass.BLADES
	var gone: Array[int] = []
	for i in back.blades.size():
		back.blades[i].pos = Vector3(500, 1, 0)
	back.step(cam, half, func(_x, _z): return 0.0)
	for i in back.blades.size():
		if (back.blades[i].pos as Vector3).x < 400.0:
			gone.append(i)
	check(gone.size() == 25 and gone.all(func(i: int) -> bool: return back.blades[i].a == 0.0), "put back unseen (%d)" % gone.size())
	back.step(cam, half, func(_x, _z): return 0.0)
	check(gone.any(func(i: int) -> bool: return back.blades[i].a > 0.0), "and seen from the next frame on")

