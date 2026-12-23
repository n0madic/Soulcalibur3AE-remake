extends SceneTree
## Tests of remake/engine/effect_objects.gd (the shock wave FUN_002ab300 / FUN_002acd20 / FUN_002ae2c8 and the spark mesh
## FUN_002a5740 / FUN_002a5858 / FUN_002a5f50, docs/formats/motion-commands.md 5 "The shock wave" / "The spark mesh"); the hit
## sparks' two in-place quirks they bring (the wave's moved point, the mesh's scaled direction) are in test_hit_sparks.gd.
##
##   godot --headless --path remake --script res://tests/test_effect_objects.gd
##
## From the code ([C code]; the pieces' updates against the game: test_effect_capture.gd): the wave's frame (yaw, pitch
## clamp, the moved point), its six pieces, the fan's shape,
## UVs and alphas over the life, the thin path, the mesh's pieces, their fall and bounce.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const EPS := 1e-5

var failures := 0


func _initialize() -> void:
	_wave_frame()
	_wave_pieces()
	_fan()
	_rounding()
	_fade()
	_thin()
	_mesh()
	_bounce()
	_draw()
	process_frame.connect(_in_the_tree, CONNECT_ONE_SHOT)


## The checks that need the running tree, then the verdict.
func _in_the_tree() -> void:
	_draw_off_the_frame()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


func _near(a: Vector3, b: Vector3, eps := 1e-4) -> bool:
	return (a - b).length() < eps


## FUN_002ab300: the opponent at +x, the direction +x: yaw 0, the turned direction (-1, 0, 0), pitch 0 -> 1/8.
func _wave_frame() -> void:
	var wf := EffectObjects.wave_frame(Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 0, 0))
	check(_near(wf[0], Vector3(-0.25, 1, 0)), "the point moves 1/4 along the turned direction (%s)" % [wf[0]])
	var b: Basis = wf[1]
	check(b.is_equal_approx(StageAnim.euler(0.125, 0.5, 0.0)), "Euler (1/8, 1/2, 0): the flat pitch kept off (%s)" % [b])
	# the yaw 1/2 flips x and z: the direction (0, y, z) turns to (0, y, -z), pitch atan2(y, -z)
	wf = EffectObjects.wave_frame(Vector3.ZERO, Vector3(1, 0, 0), Vector3.ZERO, Vector3(0, 1, 2))
	check((wf[1] as Basis).is_equal_approx(StageAnim.euler(0.375, 0.5, 0.0)), "a pitch above 3/8 clamps to 3/8")
	wf = EffectObjects.wave_frame(Vector3.ZERO, Vector3(1, 0, 0), Vector3.ZERO, Vector3(0, -1, 2))
	check((wf[1] as Basis).is_equal_approx(StageAnim.euler(-0.375, 0.5, 0.0)), "below -3/8 -> -3/8")
	wf = EffectObjects.wave_frame(Vector3.ZERO, Vector3(1, 0, 0), Vector3.ZERO, Vector3(0, 1, -0.5))
	var p := VuTrig.atan_t(1.0, 0.5)
	check((wf[1] as Basis).is_equal_approx(StageAnim.euler(p, 0.5, 0.0)), "a pitch in [1/8, 3/8] is kept")
	wf = EffectObjects.wave_frame(Vector3.ZERO, Vector3(1, 0, 0), Vector3.ZERO, Vector3(0, -0.5, -1))
	check((wf[1] as Basis).is_equal_approx(StageAnim.euler(0.125, 0.5, 0.0)), "a pitch within +-1/8 -> +1/8 (even below 0)")
	# the opponent at +z: yaw atan2(-1, 0) = -1/4
	wf = EffectObjects.wave_frame(Vector3.ZERO, Vector3(0, 0, 1), Vector3.ZERO, Vector3(1, 0, 0))
	check((wf[1] as Basis).is_equal_approx(StageAnim.euler(0.125, 0.25, 0.0)), "the yaw follows the opponent (%s)" % [wf[1]])


## FUN_002acd20: six pieces - the straight pair (up, down) and four tilted by 1/32 turn about x / z with radius, growth x 0.75
## and half the alpha; all at the point, life 10, thickness 1/2.
func _wave_pieces() -> void:
	var eo := EffectObjects.new()
	var b := StageAnim.euler(0.125, 0.5, 0.0)
	eo.wave(Vector3(1, 2, 3), b, false)
	check(eo.pieces.size() == 6, "six pieces")
	var downs := eo.pieces.map(func(p: EffectObjects.Piece) -> bool: return p.down)
	check(downs == [false, true, false, true, false, true], "the classes 0x4b6138 / 0x4b6048 alternate (%s)" % [downs])
	for i in 6:
		var p: EffectObjects.Piece = eo.pieces[i]
		var tilt := i >= 2
		check(p.xf.origin == Vector3(1, 2, 3) and p.left == 10.0 and p.total == 10.0 and p.thick == 0.5 and
				p.sprite == EffectObjects.SPRITE_NORMAL, "piece %d: at the point, life 10, thickness 1/2, sprite 0x2a" % i)
		check(is_equal_approx(p.radius, 0.5625 if tilt else 0.75) and is_equal_approx(p.growth, 0.15 if tilt else 0.2) and
				is_equal_approx(p.colour.a, 0.25 if tilt else 0.5), "piece %d: radius, growth and alpha" % i)
	check(eo.pieces[0].xf.basis.is_equal_approx(b), "the straight pieces take the wave's rotation")
	check(eo.pieces[2].xf.basis.is_equal_approx(b * StageAnim.euler(0.03125, 0, 0)), "tilt +x in the wave's frame")
	check(eo.pieces[5].xf.basis.is_equal_approx(b * StageAnim.euler(0, 0, -0.03125)), "tilt -z")
	eo.wave(Vector3.ZERO, Basis.IDENTITY, true)
	check(eo.pieces[6].sprite == EffectObjects.SPRITE_MILD, "HIT COLOR MILD: sprite 0x30")


## The radius grows by add.s toward zero and the tilted pieces' growth is 0.2 x 0.75 toward zero: effect_attract1.json's
## pieces read 0x3f733333, 0x3f933333, 0x3faccccc .. 0x402ffffc (straight, ten updates) and growth 0x3e199999 to 0x4003ffff.
func _rounding() -> void:
	var eo := EffectObjects.new()
	eo.wave(Vector3.ZERO, Basis.IDENTITY, false)
	var up: EffectObjects.Piece = eo.pieces[0]
	var tilt: EffectObjects.Piece = eo.pieces[2]
	check(_bits(tilt.growth) == 0x3e199999, "tilted growth 0x%x, the game 0x3e199999" % _bits(tilt.growth))
	var seen: Array[int] = []
	for i in 10:
		EffectObjects.piece_step(up)
		EffectObjects.piece_step(tilt)
		seen.append(_bits(up.radius))
	check(seen.slice(0, 3) == [0x3f733333, 0x3f933333, 0x3faccccc] and seen[9] == 0x402ffffc,
			"the straight radius toward zero (%s)" % [seen.map(func(x: int) -> String: return "0x%x" % x)])
	check(_bits(tilt.radius) == 0x4003ffff, "the tilted radius after ten updates 0x%x, the game 0x4003ffff" % _bits(tilt.radius))


static func _bits(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


## The fan's shape and UVs (thickness 1/2: k = 0) after one update: radius 0.95, moved 0.01 along x.
func _fan() -> void:
	var eo := EffectObjects.new()
	eo.wave(Vector3.ZERO, Basis.IDENTITY, false)
	var up: EffectObjects.Piece = eo.pieces[0]
	var dn: EffectObjects.Piece = eo.pieces[1]
	check(up.pos[4] == Vector3.ZERO and up.uv[0] == Vector2.ONE, "before the first update: the vertices at 0, st (1, 1)")
	check(up.alpha[1] == 0.0 and up.alpha[2] == 0.0 and up.alpha[8] == 0.0 and up.alpha[9] == 0.0 and up.alpha[0] == 0.5,
			"FUN_002ae8f8: the back vertices' alpha 0")
	var want_uv := [Vector2(1, 1), Vector2(1, 1), Vector2(1, 0), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(0, 0),
		Vector2(1, 0), Vector2(1, 0), Vector2(1, 1)]
	check(Array(up.uv) == want_uv, "FUN_002ae198's UVs (%s)" % [up.uv])
	eo.step(Callable())
	var r := 0.95
	check(is_equal_approx(up.radius, r) and _near(up.xf.origin, Vector3(0.01, 0, 0)) and up.left == 9.0,
			"one update: radius + 0.2, the move along x, life 9")
	var want := [Vector3(0, 0.05, 0), Vector3(-0.1 * r, -0.025, 0), Vector3(-0.05 * r, -0.025, r), Vector3(0, -0.025, r),
		Vector3(r, -0.025, r), Vector3(r, -0.025, 0), Vector3(r, -0.025, -r), Vector3(0, -0.025, -r),
		Vector3(-0.05 * r, -0.025, -r), Vector3(-0.1 * r, -0.025, 0)]
	var ok := true
	for i in 10:
		ok = ok and _near(up.pos[i], want[i])
	check(ok, "FUN_002ae600: the cone up (%s)" % [up.pos])
	ok = true
	for i in 10:
		var w: Vector3 = want[i]
		ok = ok and _near(dn.pos[i], Vector3(w.x, -w.y, w.z))
	check(ok, "FUN_002aef20: the cone down (%s)" % [dn.pos])


## FUN_002ae9b0: alpha x (1 - sin(1/4 left / total + 1/4)) on vertices 0, 3 .. 7; the piece ends after life 0.
func _fade() -> void:
	var eo := EffectObjects.new()
	eo.wave(Vector3.ZERO, Basis.IDENTITY, false)
	var p: EffectObjects.Piece = eo.pieces[0]
	var seen := []
	for k in 10:
		eo.step(Callable())
		var a := 0.5 * (1.0 - VuTrig.sin_t(p.left / 10.0 * 0.25 + 0.25))
		seen.append(is_equal_approx(p.alpha[3], a) and is_equal_approx(p.alpha[0], a) and p.alpha[1] == 0.0)
	check(not seen.has(false) and eo.pieces.size() == 6, "ten updates: the fading alpha, all alive")
	check(is_zero_approx(p.alpha[5]), "life 0: alpha 0")
	eo.step(Callable())
	check(eo.pieces.is_empty(), "the 11th update ends them")


## The thin path (thickness < 1/4, FUN_002ae0a8 / FUN_002ae448; no hit takes it): a wedge of half angle t/2.
func _thin() -> void:
	var p := EffectObjects.Piece.new()
	p.thick = 0.125
	p.down = true
	EffectObjects.piece_init(p)
	var sc := VuTrig.sincos(0.0625)
	var k := sc.x / sc.y
	check(p.uv[3] == Vector2(0, 1.0 - k) and p.uv[5] == Vector2(0, 1) and p.uv[0] == Vector2.ONE, "FUN_002ae0a8's UVs")
	EffectObjects.piece_step(p)
	var r := p.radius
	check(_near(p.pos[3], Vector3(r, -0.025, r * k)) and p.pos[4] == p.pos[3] and _near(p.pos[6], Vector3(r, -0.025, -r * k)) and
			_near(p.pos[2], Vector3(r - 0.05 * r, -0.025, r * k)) and _near(p.pos[0], Vector3(0, 0.05, 0)),
			"FUN_002ae448: the wedge, the cone up for both classes")


## FUN_002a5858: 15 pieces about the point, the velocity out along i / 15 turns plus the base (dir x -0.0005).
func _mesh() -> void:
	var eo := EffectObjects.new()
	eo.rng.srand(1)
	eo.mesh(Vector3(0, 1, 0), Vector3(2, 0, 0))
	check(eo.sparks.size() == 15, "15 pieces")
	var ok := true
	for i in 15:
		var s: EffectObjects.Spark = eo.sparks[i]
		var f := s.size / EffectObjects.MESH_SIZE
		ok = ok and f >= 0.75 and f <= 1.0 and absf(s.pos.x) <= 0.2 and absf(s.pos.y - 1.0) <= 0.2 and absf(s.pos.z) <= 0.2
		var v := s.vel - Vector3(-0.001, 0, 0)
		ok = ok and is_equal_approx(v.length(), EffectObjects.MESH_SPEED * f)
		var sc := VuTrig.sincos(EffectObjects.MESH_STEP * i)
		var h := Vector2(v.x, v.z).normalized()
		ok = ok and (Vector2(sc.x, sc.y) - h).length() < 1e-3
		ok = ok and s.rate >= 0.05 and s.rate <= 0.1 and s.left >= 20.0 and s.left <= 40.0 and s.cell >= 0 and s.cell < 4
		ok = ok and s.turn >= 0.0 and s.turn < 1.0
	check(ok, "each piece's factor, offset, speed, heading, rate, life, cell and turn")
	eo.owner_mesh(2)
	check(eo.sparks.size() == 15 and eo.unreached.size() == 1, "fighter 0x31's mesh: logged, nothing made")


## FUN_002a5f50: fall by 0.003 a frame, bounce off the floor + size while falling (rate x 0.8), end after the life.
func _bounce() -> void:
	var eo := EffectObjects.new()
	var s := EffectObjects.Spark.new()
	s.pos = Vector3(0, 0.05, 0)
	s.vel = Vector3(0, -0.04, 0)
	s.size = 0.02
	s.rate = 0.1
	s.left = 3.0
	eo.sparks.append(s)
	var ground := func(_x: float, _z: float) -> Vector2: return Vector2(0.0, 0.0)
	eo.step(ground)
	check(is_equal_approx(s.pos.y, 0.02) and s.vel.y > 0.0 and s.vel.y <= 0.043 * 1.125 + EPS and is_equal_approx(s.rate, 0.08) and
			is_equal_approx(s.turn, 0.1), "under the floor + size while falling: bounce (%s, %s)" % [s.pos, s.vel])
	var vy := s.vel.y
	eo.step(ground)
	check(is_equal_approx(s.vel.y, vy - EffectObjects.MESH_GRAVITY) and is_equal_approx(s.rate, 0.08), "rising: no bounce")
	eo.step(ground)
	eo.step(ground)
	check(eo.sparks.is_empty(), "life 3: ends on the 4th update")


## The draw: each sprite's pieces become one surface of FAN - 2 triangles a piece (regression: the fans were built in
## copies of the packed arrays, so the surface came out empty and the wave was never drawn), the sparks a billboard pool.
func _draw() -> void:
	var eo := EffectObjects.new()
	var host := StageFx.new({})
	var parent := Node3D.new()
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	var tex := ImageTexture.create_from_image(img)
	var sprites := {EffectObjects.SPRITE_NORMAL: tex, EffectObjects.MESH_SPRITE: tex}
	eo.wave(Vector3(0, 1, 0), Basis.IDENTITY, false)
	eo.mesh(Vector3(0, 1, 0), Vector3(1, 0, 0))
	eo.draw(host, parent, sprites)
	var mi: MeshInstance3D = eo._meshes.get(EffectObjects.SPRITE_NORMAL)
	var am: ArrayMesh = mi.mesh if mi else null
	var n := (EffectObjects.FAN - 2) * 3 * eo.pieces.size()
	check(am != null and am.get_surface_count() == 1 and
			(am.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == n,
			"the wave's six pieces: one surface of %d vertices" % n)
	var arrays: Array = am.surface_get_arrays(0) if am and am.get_surface_count() else []
	if not arrays.is_empty():
		var p: EffectObjects.Piece = eo.pieces[0]
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var c: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		check(_near(v[0], p.xf * p.pos[0]) and _near(v[1], p.xf * p.pos[1]) and _near(v[2], p.xf * p.pos[2]) and
				is_equal_approx(c[1].a, 0.0), "the first triangle: vertices 0, 1, 2 in the world, back vertex 1 clear")
	# (the headless server keeps no MultiMesh instance data, so only the pool is checked)
	check(eo._billboards != null and eo._billboards.multimesh.instance_count == EffectObjects.MESH_LIMIT,
			"the mesh's sparks: a pool of MESH_LIMIT billboards")
	var seen := PackedVector3Array()
	for i in EffectObjects.FAN:
		seen.append(Vector3(0.1 * i, 0, -2))
	var lim := GsDepth.reach(0.35)
	var whole := EffectObjects.fan_indices(seen, lim)
	check(whole.size() == (EffectObjects.FAN - 2) * 3 and whole == EffectObjects.fan_indices(PackedVector3Array(), lim), "a fan on the frame: whole")
	seen[4] = Vector3(0, 100, -2)
	var cut := EffectObjects.fan_indices(seen, lim)
	check(cut.size() == whole.size() - 9 and cut.slice(0, 6) == PackedInt32Array([0, 1, 2, 0, 2, 3]) and cut[7] == 6,
			"vertex 4 off the GS's coordinates: no triangle ends on 4, 5 and 6 (%s)" % cut)
	seen[4] = seen[3]
	seen[0] = Vector3(0, 6.6, -2)
	check(EffectObjects.fan_indices(seen, lim) == whole.slice(3), "a fan about a point off the GS's coordinates: but for the first, about the wrapped one")
	seen[0] = Vector3(0, 0, 1)
	check(EffectObjects.fan_indices(seen, lim).is_empty(), "a fan about a point behind the eye")
	eo.clear()
	eo.draw(host, parent, sprites)
	check(am != null and am.get_surface_count() == 0, "no pieces: the surface is cleared")
	parent.free()


## A wave the camera does not see draws no surface (regression: its sprite got an empty one, an engine error a
## frame: the count is 0 then too, tools/godot_tests.py fails the test on the ERROR line).
func _draw_off_the_frame() -> void:
	var eo := EffectObjects.new()
	var host := StageFx.new({})
	var parent := Node3D.new()
	root.add_child(parent)
	var camera := Camera3D.new()
	parent.add_child(camera)
	camera.make_current()
	var sprites := {EffectObjects.SPRITE_NORMAL: ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))}
	for at: Array in [[Vector3(0, 0, -5), 1], [Vector3(0, 0, 50), 0]]:
		eo.pieces.clear()
		eo.wave(at[0], Basis.IDENTITY, false)
		eo.draw(host, parent, sprites)
		var mi: MeshInstance3D = eo._meshes.get(EffectObjects.SPRITE_NORMAL)
		check(mi != null and (mi.mesh as ArrayMesh).get_surface_count() == at[1], "a wave at %s: %d surfaces" % at)
	parent.free()
