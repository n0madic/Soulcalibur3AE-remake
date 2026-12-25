extends SceneTree
## Tests of remake/engine/command_fx.gd (CommandFx: the motion scripts' effect commands 5000 .. 5023 / 6000 .. 6015,
## docs/formats/motion-commands.md 5 "The effect commands 5000 .. 6015") and of its lens and rings, engine/frame_warp.gd with
## viewer/frame_warp_view.gd.
##
##   godot --headless --path remake --script res://tests/test_command_fx.gd
##   SC3_DRAW_STATES=<abs paths of tools/state_capture.py extract json files, comma-separated> godot --headless ... (the same)
##
## From the code [C code]: each command's tasks, their clocks, draws of libc `rand` and shapes, on argument lists of the arcade's
## scripts.  With the viewer's assets (`make import`) two motions run their own commands in a bout.  With SC3_DRAW_STATES every lens
## and ring of the states equals the port's shape: the vertices, and the pixel of the last picture each one reads
## (`work/captures/states_stages/s0310_900.json`: three lenses, six rings).

const EPS := 1e-5
const VERT := 0x40                        # a type-9 vertex: st, position +0x10, colour +0x20
const H_MATRIX := 0x30                    # the draw header's matrix
const POINT_TOL := 2e-4                   # metres
const PIXEL_TOL := 0.05                   # game pixels: the test frame's rounded width over points up to 900 pixels off the centre

const FRAME := 16                         # the test's frame over the game's: its rounded width keeps the game's x scale

var failures := 0
var frames := 0                           # lenses and rings of the states compared


func _initialize() -> void:
	_warp_clock()
	_warp_shapes()
	_warp_tint()
	_warp_command()
	await _warp_states()
	_arguments()
	_drawer()
	_star()
	_seen()
	_blast()
	_beam()
	_wave()
	_pillar()
	_mesh()
	_dome()
	_aura()
	_mist()
	_inhale()
	_rocks()
	_sweat()
	_tear()
	_disc()
	_twister()
	await _viewer()
	await _dust_scripts()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: %s" % what)


## A fighter whose slot k stands at (k, 0, 0), unturned, its opponent's at (k, 0, 10).
static func _source(fighter_id := 0, side := 0) -> CommandFx.Source:
	var fx := FighterFx.new({})
	fx.fighter_id = fighter_id
	return CommandFx.Source.new(fx, func(slot: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(slot, 0, 0)),
			func(slot: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(slot, 0, 10)), side)


func _near(a: float, b: float, eps := EPS) -> bool:
	return absf(a - b) <= eps


## The countdown's rings in its third pass (their first update in it), a lens of n steps beside rings of n - 2 and n - 6, the
## rings on the bone's place then, their turns from libc `rand` in the order of making.
func _warp_clock() -> void:
	var w := FrameWarp.new()
	w.rng = GameRng.seeded(7)
	var want := GameRng.seeded(7)
	var turns := [want.libc_float(), want.libc_float()]
	var at := [Vector3(1, 2, 3)]
	w.start(func() -> Vector3: return at[0], at[0])
	check(w.tasks.size() == 2 and w.tasks[0] is FrameWarp.Count and w.tasks[1] is FrameWarp.Lens, "the countdown, then the lens")
	at[0] = Vector3(4, 5, 6)
	w.step()
	w.step()
	check(w.tasks.size() == 2, "no rings in the first two passes")
	w.step()
	check(w.tasks.size() == 3 and w.tasks[1] is FrameWarp.Ring and w.tasks[2] is FrameWarp.Ring, "the rings in the third, the countdown over")
	var l: FrameWarp.Lens = w.tasks[0]
	var a: FrameWarp.Ring = w.tasks[1]
	var b: FrameWarp.Ring = w.tasks[2]
	check(l.pos == Vector3(1, 2, 3) and a.pos == Vector3(4, 5, 6) and b.pos == a.pos, "the lens where the command ran, the rings where the bone is")
	check(_near(l.alpha, 1.0 - 3 * 0.0125) and _near(a.radius, 0.45) and _near(a.alpha, 0.975) and _near(a.speed, 0.41), "ring 1's first update in that pass")
	check(b.radius == 0.0 and b.delay == 3.0 and b.alpha == 1.0, "ring 2 waits 4 passes")
	check(_near(a.thick, 0.25) and _near(b.thick, 0.125) and [a.turn, b.turn] == turns, "their thickness and turns")
	check(w.draws() == [a, l], "the last task first, a ring of radius 0 not drawn")
	for i in 16:
		w.step()
	# the state's youngest set: 19 lens steps with 17 and 13 ring steps
	check(_near(l.alpha, 0.7625, 1e-4) and _near(a.alpha, 0.575, 1e-4) and _near(b.alpha, 0.675, 1e-4), "19 / 17 / 13 steps (%f %f %f)" % [l.alpha, a.alpha, b.alpha])
	check(_near(a.speed, 0.02) and _near(a.radius, 2.87, 1e-3) and _near(b.radius, 2.79, 1e-3), "the speed's floor 0.02 (%f %f)" % [a.radius, b.radius])
	for i in 80:
		w.step()
	check(w.tasks.is_empty(), "all over: rings after 40 updates, the lens after 81")


func _warp_shapes() -> void:
	var p := FrameWarp.lens_points()
	check(p.size() == 24 and p[0] == Vector2.ZERO and p[1] == p[23] and p[1].is_equal_approx(Vector2(0.6, 0)), "the lens's fan")
	check(_near(p[6].x, 0.6 * cos(TAU * 5 / 22), 1e-4) and _near(p[6].y, 0.5 * sin(TAU * 5 / 22), 1e-4), "0.6 x 0.5, 1/22 turn a step")
	var r := FrameWarp.lens_reads(p, 0.5)
	check(r[1].is_equal_approx(Vector2(0.45, 0)), "the rim reads x (1 - a / 2)")
	var q := FrameWarp.ring_points(0.25)
	check(q.size() == 72 and q[0].is_equal_approx(Vector2(1, 0)) and q[1].is_equal_approx(Vector2(1.25, 0)) and q[37].is_equal_approx(Vector2(0.875, 0)),
			"the bands: t outside, t / 2 inside")
	var c := cos(TAU * 3 / 17)
	var s := sin(TAU * 3 / 17)
	check((q[6] - Vector2(c, s * 0.5)).length() < 1e-4 and (q[7] - Vector2(c * 1.25, s * 0.75)).length() < 1e-4
			and (q[43] - Vector2(c * 0.875, s * 0.375)).length() < 1e-4, "the bands' edge is t (cos, sin) off the ellipse, not t x it")
	var rr := FrameWarp.ring_reads(q, 0.4)
	check(rr[6] == q[6] and (rr[7] - q[7] * 0.93).length() < 1e-5 and (rr[43] - q[43] * 1.07).length() < 1e-5, "(1 - 0.175 a) outside, (1 + 0.175 a) inside")
	var t := FrameWarp.placed(PackedVector2Array([Vector2(1, 0)]), 2.0, 0.25)
	check((t[0] - Vector2(0, 2)).length() < 1e-4, "the turn from x to y")
	var ring := FrameWarp.Ring.new()
	ring.thick = 0.25
	ring.radius = 1.0
	ring.alpha = 0.5
	var sh := FrameWarp.shape(ring)
	check((sh[3] as PackedInt32Array).size() == 70 * 3 and _near((sh[2] as PackedColorArray)[2].a, 0.5) and (sh[2] as PackedColorArray)[3].a == 0.0, "a strip of 72, alpha on the even ones")
	check((FrameWarp.shape(FrameWarp.Lens.new())[3] as PackedInt32Array).size() == 22 * 3, "a fan of 24")


## The lens flare's screen tint (StageFx.flare_tint) and the ring's colour that takes it out.
func _warp_tint() -> void:
	var t := StageFx.flare_tint(Color(0, 0, 0, 0), 0.8, 0.0)
	check(_near(t.r, 0.13333333 * 0.8 * 0.22) and _near(t.a, 0.065 * 0.8 * 0.22), "a rising flare: 0.22 of the way")
	var u := StageFx.flare_tint(Color(0.1, 0.1, 0.1, 0.1), 0.0, 0.8)
	check(_near(u.r, 0.097) and _near(u.g, 0.095) and _near(u.b, 0.093) and _near(u.a, 0.09), "a falling one: 3 / 5 / 7 / 10 %")
	var g := FrameWarp.Ring.new()
	FrameWarp.ring_step(g, Color(0.25, 0.0, 1.0, 0.1))
	check(_near(g.colour.r, 0.9 / 1.25) and _near(g.colour.g, 0.9) and _near(g.colour.b, 0.45), "(1 - a) / (1 + rgb)")


func _warp_command() -> void:
	var c := CommandFx.new()
	var world := _source()
	check(c.command(PackedInt32Array([5015, 9]), world) and c.warp.tasks.size() == 2 and c.warp.tasks[1].pos.x == 9.0, "5015 on bone 9")
	check(c.command(PackedInt32Array([5015, 9, 1]), world) and c.warp.tasks.size() == 2, "a second argument: nothing runs")
	c.clear()
	check(c.warp.tasks.is_empty(), "the shared groups' clear")
	check(not c.command(PackedInt32Array([5023, 1, 2]), world), "5023 is not this host's")


func _floats(b: PackedByteArray, o: int, n: int) -> PackedFloat32Array:
	return b.slice(o, o + 4 * n).to_float32_array()


## Every lens and ring of the save states (the draw tasks whose texture is the frame buffer).
func _warp_states() -> void:
	for path in OS.get_environment("SC3_DRAW_STATES").split(",", false):
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var rows: Array = data.draws.tasks.filter(func(t: Dictionary) -> bool: return str(t.texture[0]) == "frame")
		if rows.is_empty():
			continue
		var vp := SubViewport.new()
		root.add_child(vp)
		var cam := Camera3D.new()
		vp.add_child(cam)
		var proj := Marshalls.base64_to_raw(data.fx_camera.proj)
		var fx := -proj.decode_float(0)
		var fy := -proj.decode_float(20)
		vp.size = Vector2i(roundi(640.0 * fy / fx * FRAME), 448 * FRAME)
		cam.near = 0.05
		cam.far = 30000.0
		BoutCamera.set_gs_fov(cam, rad_to_deg(2.0 * atan(224.0 / fy)), fx / fy)
		var view := ShadowState.mat(Marshalls.base64_to_raw(data.fx_camera.view), 0).affine_inverse()
		cam.global_transform = Transform3D(Basis(-view.basis.x, view.basis.y, -view.basis.z), view.origin)
		cam.make_current()
		await process_frame
		for t: Dictionary in rows:
			_state_shape(path.get_file(), t, cam, Vector2(vp.size))
		vp.queue_free()
	if OS.get_environment("SC3_DRAW_STATES") != "":
		print("lenses and rings of the states: %d" % frames)


func _state_shape(name: String, t: Dictionary, cam: Camera3D, view: Vector2) -> void:
	var records := Marshalls.base64_to_raw(t.records)
	var m := ShadowState.mat(Marshalls.base64_to_raw(t.header), H_MATRIX)
	var n := records.size() / VERT
	var alpha := records.decode_float(0x2c)
	var shape: Variant
	if n == FrameWarp.LENS_VERTS:
		shape = FrameWarp.Lens.new()
	else:
		shape = FrameWarp.Ring.new()
		shape.thick = records.decode_float(VERT + 0x10) - 1.0
		shape.radius = m.basis.x.length()
		# the turn between the view's plane and the ring's first axis; the engine's view x goes to the camera's left
		var x := -cam.global_basis.x.dot(m.basis.x)
		var y := cam.global_basis.y.dot(m.basis.x)
		shape.turn = fposmod(atan2(y, x) / TAU, 1.0)
	shape.alpha = alpha
	shape.pos = m.origin
	frames += 1
	var s := FrameWarp.shape(shape)
	check((s[0] as PackedVector2Array).size() == n, "%s: %d vertices" % [name, n])
	var g := FrameWarpView.triangles(s, m.origin, cam, view)
	var off := 0.0
	var read_off := 0.0
	for i in n:
		var p := _floats(records, i * VERT + 0x10, 3)
		var plane: Vector2 = s[0][i]
		var here := m.origin - cam.global_basis.x * plane.x + cam.global_basis.y * plane.y
		off = maxf(off, (here - m * Vector3(p[0], p[1], p[2])).length())
		var st := _floats(records, i * VERT, 2)
		read_off = maxf(read_off, ((g[1][i] as Vector2) * StageFx.SCREEN - Vector2(st[0], st[1]) * Vector2(1024.0, 512.0)).length())
		check(_near((s[2] as PackedColorArray)[i].a, records.decode_float(i * VERT + 0x2c), 1e-3), "%s: vertex %d's alpha" % [name, i])
	check(off < POINT_TOL, "%s: the vertices of a %d-fold shape %f m off" % [name, n, off])
	check(read_off < PIXEL_TOL, "%s: the pixels a %d-fold shape reads %f off" % [name, n, read_off])


# --- the tasks of CommandFx ---------------------------------------------------------------------------------------------

## A host on a flat floor at `floor`, its libc `rand` from `seed_value`, the camera 5 m before the origin.
static func _host(seed_value := 5, floor := 0.0) -> CommandFx:
	var c := CommandFx.new()
	c.rng = GameRng.seeded(seed_value)
	c.ground = func(_x: float, _z: float) -> Vector2: return Vector2(floor, 0.0)
	c.camera = Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	return c


static func _run(c: CommandFx, args: Array, side := 0, fighter := 0) -> bool:
	return c.command(PackedInt32Array(args), _source(fighter, side))


static func _steps(c: CommandFx, n: int) -> void:
	for i in n:
		c.step()


## The steps until `group` is empty, at most `most`.
static func _ends(c: CommandFx, group := 0, most := 400) -> int:
	for i in most:
		if c.groups[group].is_empty():
			return i
		c.step()
	return most


## `n` draws of a twin of the host's generator, floats; then both stand at the same point when the counts agree.
static func _draws(rng: GameRng, n: int) -> Array:
	return range(n).map(func(_i: int) -> float: return rng.libc_float())


func _same_rand(c: CommandFx, want: GameRng, what: String) -> void:
	check(c.rng.libc_float() == want.libc_float(), "%s: the draws of rand" % what)


func _colour(a: Color, b: Color, what: String) -> void:
	check(_near(a.r, b.r, 1e-4) and _near(a.g, b.g, 1e-4) and _near(a.b, b.b, 1e-4) and _near(a.a, b.a, 1e-4), "%s: %s, not %s" % [what, a, b])


## An argument count that no case takes makes nothing; a side's clear leaves the other side's and the shared effects.
func _arguments() -> void:
	for args: Array in [[5000, 24, 1, 1, 1, 1], [5001, 3, 20352], [5001, 3, 1, 1, 1, 1, 0, 0], [5008, 25, 20480], [5012, 78, 1, 1],
			[5012, 78, 1, 1, 1, 1, 1, 1, 1, 1], [5017, 78, 1, 1, 1, 1], [5019, 3, 1, 1, 1, 1], [6002, 13, 1, 1, 1, 1], [6014, 23, 1, 1, 1, 1]]:
		var c := _host()
		check(_run(c, args), "%s is this host's" % [args])
		c.step()
		check(c.groups == [[], [], []], "%s: nothing runs" % [args])
	var c := _host()
	check(not _run(c, [5023, 0]) and not _run(c, [6016, 17]) and not _run(c, [5000]), "commands that are not this host's")
	_run(c, [5008, 25, 20480, 16537], 0)
	_run(c, [5008, 13, 22544, 14540], 1)
	_run(c, [6015, 23])
	c.step()
	check(c.groups.map(func(g: Array) -> int: return g.size()) == [13, 1, 1], "the auras' masters in the sides' groups")
	c.clear(1)
	check(c.groups.map(func(g: Array) -> int: return g.size()) == [13, 1, 0], "side 1's clear")
	c.clear()
	check(c.groups.map(func(g: Array) -> int: return g.size()) == [0, 1, 0], "the shared one")
	c.clear_all()
	check(c.groups == [[], [], []], "all")
	_colour(CommandFx.colour_of(96, Vector4(0, 1, 1, 1), 0), Color(0, 1, 1), "code 96: hue 3/6")
	_colour(CommandFx.colour_of(16, Vector4(0, 0.8, 0.8, 1), 0), Color(0.8, 0.48, 0.16), "code 16: hue 1/12, 0.8, 0.8")
	_colour(CommandFx.colour_of(192, Vector4(0, 1, 1, 0.5), 0), Color(1, 1, 1, 0.5), "code 0xc0: white")
	check(CommandFx.sheet_of(22) == 0x17 and CommandFx.sheet_of(50) == 0x2b and CommandFx.sheet_of(51) == 0x2c and CommandFx.sheet_of(99) == 0, "FUN_0029d258")
	c = _host()
	_run(c, [6000, 23, 192, 7])
	check(c.unported == ["6000: ALPHA 7"], "an ALPHA index no script passes is named")


## FxDraw: the table's order, a sheet on a CLUT, the line.
func _drawer() -> void:
	var d := FxDraw.new()
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	d.sprite(6, FxDraw.ADD, Vector3(0, 0, 0), Vector2.ONE, Color.WHITE)
	d.sprite(7, FxDraw.SUB, Vector3(0, 0, -5), Vector2.ONE, Color.WHITE)
	d.sprite(6, FxDraw.ADD, Vector3(0, 0, 0), Vector2.ONE, Color.WHITE)
	d.sprite(6, FxDraw.ADD, Vector3(0, 0, 4.95), Vector2.ONE, Color.WHITE)
	var runs := d.runs()
	check(d.items.size() == 3 and runs.size() == 2 and runs[0][0].sheet == 7 and runs[1].size() == 2, "the far one first, one run a sheet and blend, none at the eye")
	check((runs[1][0] as FxDraw.Item).index == 2, "in a bucket the last linked first")
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)), 0.5)
	d.line(FxDraw.MIX, Vector3(-1, 0, 0), Vector3(1, 0, 0), Color.WHITE, Color(1, 0, 0, 0))
	var it := d.items[0]
	check(it.sheet == FxDraw.BLANK and it.verts.size() == 6 and _near(it.extra[1], 5.0 * 0.5 / 448.0, 1e-6) and _near(it.extra[0], 0.0), "a line is a row of the frame thick")
	check(_near(it.colours[3], 1.0) and it.colours[7] == 0.0, "its alpha 1 is the GS's 0x80")
	_strip_keys()
	var a := ImageTexture.new()
	var b := ImageTexture.new()
	var pals := {0x10: [a, b]}
	check(d.texture(0x10, {0x10: a}, pals) == a and d.texture(0x10 + 2 * FxDraw.PALETTE, {}, pals) == b
			and d.texture(0x10 + 3 * FxDraw.PALETTE, {}, pals) == null and d.texture(FxDraw.BLANK, {}, {}) != null, "the sheets on their CLUTs")


## A strip's bucket from its mean depth with a -1 in both sums (FUN_00113388, FUN_00113f40), and its triangles at the frame's edge.
func _strip_keys() -> void:
	var d := FxDraw.new()
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)), 0.35)
	var tones := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	var uvs := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var quad := PackedVector3Array([Vector3(-1, 1, 0), Vector3(-1, -1, 0), Vector3(1, 1, 0), Vector3(1, -1, 0)])
	d.strip(1, FxDraw.ADD, quad, uvs, tones, 1.05)
	d.strip(1, FxDraw.ADD, quad, uvs, tones, 1.05, false, true)
	check(d.items[0].bucket == int(0.12 * 3.0 / (19.0 + 3.0 * 1.05) * 8168.0) and d.items[1].bucket == int(0.12 * 3.0 / 19.0 * 8168.0),
			"a strip's key, draw type 20's without the Z scale")
	d.strip(1, FxDraw.ADD, quad, uvs, tones, 1.0, true, false, 1)
	check(d.items[2].verts.size() == 3, "a hidden vertex draws no triangle")
	var near := quad.duplicate()
	near[3] = Vector3(1, -1, 5.5)                                     # behind the eye
	d.begin(d.camera, 0.35)
	d.strip(1, FxDraw.ADD, near, uvs, tones)
	check(d.items.size() == 1 and d.items[0].verts == near.slice(0, 3), "a vertex behind the eye takes its triangle with it")
	d.begin(d.camera, 0.35)
	d.strip(1, FxDraw.ADD, near, uvs, tones, 1.0, true, true)
	check(d.items.size() == 2 and d.items[0].verts == near.slice(0, 3) and d.items[1].verts == near.slice(1, 4)
			and d.items[0].bucket == int(0.12 * 2.0 / 14.0 * 8168.0) and d.items[1].bucket > d.items[0].bucket,
			"draw type 20 draws it cut, as a strip's in a fan too, in its own bucket")
	d.begin(d.camera, 0.35)
	near[3] = Vector3(400, -1, 0)                                      # off the GS's coordinates
	d.strip(1, FxDraw.ADD, near, uvs, tones, 1.0, false, true)
	check(d.items.size() == 2 and d.items[1].bucket == int(0.12 / 5.0 * 8168.0), "cut at the side its corners keep their depth")
	d.begin(d.camera, 0.35)
	var hub := PackedVector3Array([Vector3(0, 16.5, 0), Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0)])       # 16 at 5 m is the limit
	d.strip(1, FxDraw.ADD, hub, uvs, tones, 1.0, true)
	check(d.items.size() == 1 and d.items[0].verts.size() == 3 and d.items[0].verts[0].is_equal_approx(Vector3(0, -15.5, 0))
			and d.items[0].verts.slice(1) == hub.slice(2) and d.items[0].bucket == int(0.12 * 2.0 / 16.0 * 8168.0),
			"a fan about a vertex off the GS's coordinates: its third triangle on, about the vertex wrapped in 16 bits")
	d.begin(d.camera, 0.35)
	d.strip(1, FxDraw.ADD, hub, uvs, tones, 1.0, true, true)
	check(d.items.size() == 2 and d.items[0].verts.size() == 3 and d.items[0].verts[0].is_equal_approx(Vector3(0, -15.5, 0))
			and d.items[0].verts.slice(1) == hub.slice(2) and d.items[1].verts == hub.slice(0, 3),
			"draw type 20: the triangles about the wrapped vertex and the cut one")
	d.begin(d.camera, 0.35)
	hub[0] = Vector3(0, 0, 5.5)
	d.strip(1, FxDraw.ADD, hub, uvs, tones, 1.0, true)
	check(d.items.is_empty(), "about one behind the eye: none")
	d.strip(1, FxDraw.ADD, hub, uvs, tones, 1.0, true, true)
	check(d.items.size() == 1 and d.items[0].verts == hub.slice(0, 3), "draw type 20: the cut one alone")
	d.begin(d.camera, 0.35)
	var most := GsDepth.reach(0.35).y * 5.0                             # the sprite's half height at 5 m that touches the limit
	d.sprite(1, FxDraw.ADD, Vector3.ZERO, Vector2(1.0, most * 0.99), Color.WHITE)
	d.sprite(1, FxDraw.ADD, Vector3.ZERO, Vector2(1.0, most * 1.01), Color.WHITE)
	d.sprite(1, FxDraw.ADD, Vector3(0, most * 0.5, 0), Vector2(1.0, most * 0.51), Color.WHITE)
	check(d.items.size() == 1, "a sprite with a corner off the GS's coordinates has no packet")


## 5000: 20 frames on slot 24, 7 slots for sparks of half to one second, one every 3 frames.
func _star() -> void:
	var c := _host(3)
	var want := GameRng.seeded(3)
	_run(c, [5000, 24, 20, 17408, 136])
	c.step()
	var s: FxStar = c.groups[0][0]
	var r := _draws(want, 7)
	check(s.sparks.size() == 7 and _near(s.sparks[0].life, r[3] * 0.5 + 0.5 - 1.0 / 60.0), "a spark on the first frame")
	var v := Vector3(r[0] - 0.5, r[1] - 0.5, r[2] - 0.5) * 0.8
	check((s.sparks[0].pos - Vector3(24.0 + v.x / 10.0, v.y / 100.0, v.z / 10.0)).length() < 1e-5, "its first step")
	check(_near(s.sparks[0].turn, r[4]) and _near(s.sparks[0].size, r[6]), "its turn and size drawn anew")
	c.camera.origin = Vector3(24, 0, 10)
	c.collect()
	check(c.drawer.items.size() == 2 and c.drawer.items[0].sheet == 6 and c.drawer.items[1].sheet == 7, "two sprites a spark")
	_steps(c, 2)
	check(s.sparks[1].life <= 0.0, "none for two frames")
	c.step()
	check(0.0 < s.sparks[1].life, "the next on the fourth")
	_steps(c, 16)
	check(s.sparks.all(func(p: FxStar.Spark) -> bool: return 0.0 < p.life), "seven of them in 20 frames")
	var left := _ends(c)
	check(left > 28 and left <= 61, "then they go out (%d)" % left)


## Whose matrices a command's case reads: a script's the frame before's, the K.O. replay's stream (after the frame's matrices) its
## own frame's.
func _seen() -> void:
	var who := _source()
	who.fx._prev = {24: Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))}
	check(who.seen(24).origin == Vector3(1, 2, 3) and who.seen(5).origin == Vector3(5, 0, 0), "a script reads the last pass's slots")
	who.posed = true
	check(who.seen(24).origin == Vector3(24, 0, 0), "a command after the pose reads the frame's")
	check(who.before(24).origin == Vector3(1, 2, 3), "the array before stays the array before")
	who.posed = false
	who.fx._prev = {5: Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))}
	var c := _host()
	c.command(PackedInt32Array([CommandFx.WARP, 5]), who)        # its set: slot 5
	check(c.warp.tasks[1].pos == Vector3(1, 2, 3) and c.warp.tasks[0].at.call() == Vector3(5, 0, 0),
			"5015's lens on the matrices its case reads, its countdown on the frame's")


## 5010 on slot 5: 13 draws at the command, the rest in the inits.
func _blast() -> void:
	var c := _host(11)
	var want := GameRng.seeded(11)
	_run(c, [5010, 5])
	var r := _draws(want, 13)
	check(c.groups[0].size() == 9, "three bursts, two lights, the point, three chips")
	var p: FxBlast.Point = c.groups[0][5]
	check((p.vel - Vector3(r[0] - 0.5, r[1] - 0.5, r[2] - 0.5) * 0.15).length() < 1e-5 and _near(p.life, r[3] * 20.0 + 20.0, 1e-4), "the point's velocity and life")
	c.step()
	var a: FxBlast.Smoke = c.groups[0][0]
	var b: FxBlast.Smoke = c.groups[0][1]
	check(a.bits.size() == 10 and b.bits.size() == 5 and c.groups[0][2].bits.size() == 12, "10, 5 and 12 smokes")
	check(b.bits.all(func(q: FxBlast.Bit) -> bool: return q.shown) and not a.bits.any(func(q: FxBlast.Bit) -> bool: return q.shown), "the flashes at once, the smoke 5 frames later")
	var first := want.libc_float()                            # burst 0's first smoke: the colour, the cell, the turn
	check(first >= 0.0 and a.bits[0].cell == want.rand() % 4 and a.bits[0].turn == want.libc_float(), "the first init's draws")
	c.collect()
	check(c.drawer.items.size() == 5 + 2 + 3, "drawn: the flashes, the lights and the chips")
	_steps(c, 5)
	check(a.bits[0].shown, "the first smoke")
	var n := 6 + _ends(c)
	check(n > 60 and n <= 63, "the chips last 60 frames (%d)" % n)


## 5017: 270 degrees of yaw send the beam along +z at 100 m a second for 75 frames, then its 0.43 m narrow by 0.05 a frame.
func _beam() -> void:
	var c := _host()
	c.camera = Transform3D(Basis.looking_at(Vector3(1, 0, 0)), Vector3(70, 0, 0))
	_run(c, [5017, 78, 23608, 0, 21680, 22080, 14049, 3, 128, 0])
	c.step()
	var b: FxBeam = c.groups[0][0]
	check((b.reach - Vector3(0, 0, 100.0 / 60.0)).length() < 1e-4 and _near(b.width, 0.42993, 1e-4), "its speed and width")
	_colour(b.colour, Color(0, 0, 1, 2), "code 128 is blue, its alpha twice")
	c.collect()
	check(c.drawer.items.size() == 1 and c.drawer.items[0].sheet == 7 and c.drawer.items[0].verts.size() == 18, "a strip of 8")
	var n := 1 + _ends(c)
	check(n == 75 + 8, "75 frames and nine narrower ones, the first of them the 75th (%d)" % n)
	var cam := Transform3D(Basis.IDENTITY, Vector3(1, 0, 5))
	var s := FxBeam.shape(Vector3.ZERO, Vector3(2, 0, 0), 0.25, cam)
	var pts: PackedVector3Array = s[0]
	check(not s[2] and pts.size() == 8 and _near((s[1] as PackedVector2Array)[3].x, 0.5), "side on: a band, its middle the sheet's")
	var box := AABB(pts[0], Vector3.ZERO)
	for q in pts:
		box = box.expand(q)
	check((box.position - Vector3(-0.25, -0.25, 0)).length() < 1e-4 and (box.end - Vector3(2.25, 0.25, 0)).length() < 1e-4, "round ends past both points: %s" % box)
	cam = Transform3D(Basis.looking_at(Vector3(1, 0, 0)), Vector3(-5, 0, 0))
	check(FxBeam.shape(Vector3(5, 0, 0), Vector3(50, 0, 0), 0.25, cam)[2], "end on: a disc")
	cam = Transform3D(Basis.looking_at(Vector3(0.2, -0.3, -1.0)), Vector3(3, 1, 4))
	s = FxBeam.shape(Vector3(1, 2, -3), Vector3(2, 1, -5), 0.25, cam)
	cam.origin = Vector3(-7, 5, 9)
	check(s == FxBeam.shape(Vector3(1, 2, -3), Vector3(2, 1, -5), 0.25, cam), "the camera's turn alone shapes the band")


## 6000 / 6001: six cones; 6000's whole cones at half the alpha.
func _wave() -> void:
	var c := _host()
	_run(c, [6000, 23, 192])
	c.step()
	var w: FxShapes.Wave = c.groups[0][0]
	check(w.pieces.size() == 6 and w.pieces.all(func(p: EffectObjects.Piece) -> bool:
		return p.whole and _near(p.xf.origin.distance_to(Vector3(23, 0, 0)), 0.0625, 1e-4)), "six whole cones, a step off the bone")
	check(_near(w.pieces[0].colour.a, 0.25) and _near(w.pieces[2].colour.a, 0.125) and _near(w.pieces[2].radius, 1.5 * 0.75, 1e-3), "half the alpha, 3/4 the size for the tilted")
	check(w.pieces[0].alpha.count(w.pieces[0].alpha[0]) == 10, "one alpha on the whole fan")
	c.camera.origin = Vector3(23, 0, 10)
	c.collect()
	check(c.drawer.items.size() == 6 and c.drawer.items[0].verts.size() == 24, "fans of 10")
	check(1 + _ends(c) == 21, "20 frames")
	_run(c, [6001, 23, 192, 0, 14540, 15360, 10854, 14172, 22944, 50])
	c.step()
	w = c.groups[0][0]
	var p := w.pieces[0]
	check(not p.whole and p.alpha[1] == 0.0 and p.alpha[3] > 0.0 and p.sprite == 0x2b, "6001: the back clear, its own sheet")
	check(_near(p.thick, 0.6, 1e-3) and _near(p.radius, 1.05, 1e-3) and _near(p.growth, 0.05, 1e-3) and _near(p.total, 180.0), "its numbers (%f %f %f %f)" % [p.thick, p.radius, p.growth, p.total])


## 6012: 13 columns, the low end on the base radius, 30 frames.
func _pillar() -> void:
	var c := _host(9, 0.5)
	var want := GameRng.seeded(9)
	_run(c, [6012, 17, 96, 0, 11878, -5144, 11878, 8478, 11878, 9502, 20352, 51])
	c.step()
	var p: FxShapes.Pillar = c.groups[0][0]
	for i in 13:
		want.rand()
	var turn := (want.libc_float() - 0.5) * 0.0625 - 1.0
	check(_near(p.turn, turn) and p.points.size() == 26 and p.sheet == 0x2c, "a small turn, 13 pairs")
	check(_near(p.height, 0.1 - 0.001, 1e-4) and _near(p.points[0].y, 0.5), "it stands on the floor and falls")
	check(_near(Vector2(p.points[0].x - 17.0, p.points[0].z).length(), p.base, 1e-5) and _near(Vector2(p.points[1].x - 17.0, p.points[1].z).length(), p.far, 1e-5), "the two radii")
	check(_near(p.points[1].y - 0.5, p.height * (1.0 + want.libc_float() * 0.125 - 0.0625), 1e-5), "the high end's height off by up to 1/16")
	_colour(p.tones[0], Color(0, 1, 1, sin(29.0 / 30.0 * 0.25 * TAU)), "the low end")
	check(p.tones[1].a == 0.0, "the high end clear")
	check(1 + _ends(c) == 31, "30 frames")


## 6015: 15 sparks that live 5 to 10 frames.
func _mesh() -> void:
	var c := _host()
	_run(c, [6015, 23, 192, 0, 9134, 9830, 18688])
	c.step()
	var m: FxShapes.SparkMesh = c.groups[0][0]
	check(m.sparks.size() == 15 and m.sparks[0].size <= 0.0151 and m.sparks[0].size >= 0.011 and absf(m.sparks[0].pos.x - 23.0) < 0.23, "15 small ones about the bone")
	var n := 1 + _ends(c)
	check(n > 6 and n <= 11, "5 .. 10 frames (%d)" % n)


## 5001: the two domes and the rings of the outer one, 30 frames of swelling, then the rings alone.
func _dome() -> void:
	var c := _host(4, 0.25)
	var want := GameRng.seeded(4)
	_run(c, [5001, 3, 20352, 16640, 14950, 16])
	c.step()
	check(c.groups[0].size() == 3 and c.groups[0][2] is FxDome.Rings, "two domes, the rings made and run in the same pass")
	var a: FxDome = c.groups[0][0]
	var b: FxDome = c.groups[0][1]
	var g: FxDome.Rings = c.groups[0][2]
	check(a.outer and not b.outer and a.place == Vector3(3, 0.25, 0), "on the floor under the bone")
	check(_near(a.radius, 2.5 * 0.5 / 1.7, 1e-4) and _near(b.radius, 2.5 * 0.25 / 1.7, 1e-4), "half and a quarter of the size, by the sheet's disc")
	_colour(a.colour, Color(0.8, 0.48 * 0.6, 0.16 * 0.3, 2.0), "the outer from the command's colour")
	_colour(b.colour, Color(1.0, 0.6, 0.3, 1.5), "the inner its own")
	check(_near(g.phase, want.libc_float() - 0.05) and _near(g.wide, a.radius * 0.85 * 1.2) and _near(g.high, a.radius * 0.85 * 0.8), "the rings about it")
	_draws(want, 30)
	_same_rand(c, want, "the rings' init")
	check(g.alphas[0] == 0.0 and g.alphas[13] == 0.0 and _near(g.alphas[3], 1.0), "clear at both ends")
	c.collect()
	var sheets := {}
	for it in c.drawer.items:
		sheets[[it.sheet, it.blend]] = sheets.get([it.sheet, it.blend], 0) + 1
	check(sheets == {[0x27, FxDraw.ADD]: 2, [0x10 + 13 * FxDraw.PALETTE, FxDraw.SUB]: 1, [0x10 + 13 * FxDraw.PALETTE, FxDraw.ADD]: 11},
			"two shells, the dark disc, eleven rings: %s" % sheets)
	_steps(c, 15)
	check(_near(a.radius, (1.25 + 1.25 * (1.0 - 0.125)) / 1.7, 1e-4), "1 - (1 - t)^3 at half its life")
	_steps(c, 15)
	check(c.groups[0].size() == 3, "31 updates")
	c.step()
	check(c.groups[0].size() == 1 and g.dome == null and _near(g.alphas[3], 0.5), "the domes over, the rings left at half")
	var n := _ends(c)
	check(n == 25 or n == 26, "and out in 25 frames (%d)" % n)
	var flat := FxDome.shell(Vector3(0, 5, 0.00001))
	check((flat[1] - Vector3(0, 0, -0.7071068)).length() < 1e-4 and (flat[3] - Vector3(0, 0, 0.7071068)).length() < 1e-4, "seen from above: a square on the floor")
	var side := FxDome.shell(Vector3(5, 0, 0))
	check((side[1] - Vector3(0, 0.7071068, 0)).length() < 1e-4 and (side[3] - Vector3(0.7071068, 0, 0)).length() < 1e-4
			and _near(absf(side[2].z), 0.7071068, 1e-4), "from the side: its back half upright, the front on the floor to the eye")
	var d := FxDraw.new()
	var near := FxDome.new()                                           # not outer: the shell alone
	near.radius = 1.0
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.29999998)), 0.35)
	near.draw(d)
	var back := FxDome.shell(d.camera.origin)[1] * 2.0
	var hidden := 0
	for it in d.items:
		for k in it.verts.size():
			if it.verts[k].is_equal_approx(-back):
				hidden += 1
				check(it.uvs[k] == Vector2(0.5, 0.5), "the corners the game writes no texture coordinates for: the sheet's middle")
	check(hidden > 0, "a cut shell draws its hidden corners")


## 5008: the six sprites wait one frame for their aura, hold for its 32 frames and go out in 10.
func _aura() -> void:
	var c := _host(6)
	var want := GameRng.seeded(6)
	_run(c, [5008, 25, 20480, 16537])
	c.step()
	c.collect()
	check(c.groups[0].size() == 6 and c.groups[1].size() == 1 and c.drawer.items.is_empty(), "no size in the first frame")
	_draws(want, 5)
	_same_rand(c, want, "four turns and a size")
	c.step()
	var g: FxSwarm.Glow = c.groups[0][1]
	var size := EeMem.half(16537)
	check(g.at == Vector3(25, 0, 0) and _near(g.half, (0.5 + 0.15 * 2.0 / 80.0) * size, 1e-4) and _near(g.alpha, 0.75 + 0.25 * 2.0 / 70.0, 1e-4), "the keys at age 1")
	_steps(c, 30)
	check(c.groups[1].is_empty() and c.groups[0].size() == 6, "the aura's 32 frames")
	c.step()
	check(_near(g.left, 9.0), "then the sprites'")
	check(_ends(c) == 9, "10")
	var r := GameRng.seeded(1)
	check(_near(FxSwarm.curve(5.0, [1.0, 3.0, 20.0, FxSwarm.LINEAR], r), 1.5) and _near(FxSwarm.curve(15.0, [1.0, 3.0, 20.0, FxSwarm.TRIANGLE], r), 2.0)
			and _near(FxSwarm.curve(10.0, [1.0, 3.0, 20.0, FxSwarm.EASE], r), 2.5) and _near(FxSwarm.curve(15.0, [1.0, 3.0, 20.0, FxSwarm.TRIANGLE_EASE], r), 2.5)
			and _near(FxSwarm.curve(5.0, [1.0, 3.0, 20.0, FxSwarm.SINE], r), 2.0, 1e-4) and _near(FxSwarm.curve(7.0, [1.0, 3.0, 20.0, FxSwarm.HOLD], r), 1.0), "FUN_002f16b0's kinds")


## 5012: ten frames of a puff every second one, each of 15 frames.
func _mist() -> void:
	var c := _host(8)
	var want := GameRng.seeded(8)
	_run(c, [5012, 78, 19328, 18688, 148, 19072, 15360, 22944], 1)
	c.step()
	check(c.groups[2].size() == 1 and c.groups[0].size() == 1, "the emitter in the side's group, its cloud in the shared one")
	var cl: FxSwarm.Cloud = c.groups[0][0]
	var r := _draws(want, 4)
	var yaw := 22944.0 / 360.0 * TAU                          # the half float's bits read as degrees
	var v := Vector3(cos(yaw), 0, -sin(yaw)) + Vector3(r[0] - 0.5, r[1] - 0.5, r[2] - 0.5) * 0.5
	check(cl.puffs.size() == 7 and (cl.puffs[0].v - v).length() < 1e-3 and _near(cl.puffs[0].turn, r[3]), "the first puff's way and turn")
	check(_near(cl.puffs[0].v.x, cl.puffs[0].v.x) and cl.puffs[0].at == Vector3(78, 0, 0) and not cl.started, "it starts in the next frame")
	_steps(c, 4)
	var p: Dictionary = cl.puffs[0]
	check(_near(p.age, 4.0) and _near(p.half, 0.5 * 3.0 / 15.0, 1e-5) and _near(p.alpha, 0.8, 1e-5), "it grows and fades")
	check((p.at - Vector3(78, 0, 0) - v * (13.0 / 60.0 * (0 + 1 + 2 + 3) / 15.0)).length() < 1e-3, "and speeds up")
	_steps(c, 5)
	check(c.groups[2].is_empty() and cl.puffs.filter(func(q: Dictionary) -> bool: return not q.is_empty()).size() == 5, "five in ten frames")
	check(10 + _ends(c) == 25, "the last one's 15 frames")
	_run(c, [5012, 78, 19328, 18688, 148], 1)
	c.step()
	c.clear(1)
	check(c.groups[2].is_empty() and c.groups[0].size() == 1, "a side's clear ends the emitter alone")


## 5019: the standing inhale's particles for 30 frames, toward the opponent.
func _inhale() -> void:
	var c := _host(12)
	_run(c, [5019, 3, 20352, 15360, 13926, 360, 11878])
	c.step()
	check(c.groups[1].size() == 1 and c.groups[0].size() == 1, "the master and its particles")
	var sw: FxInhale.Swirl = c.groups[0][0]
	check(sw.fx.parts.size() == 20 and not sw.fx.follow and _near(sw.fx.radius, 1.0) and _near(sw.fx.spread, 0.5) and _near(sw.fx.size, 0.1, 1e-4), "20, of the command's numbers")
	check((sw.fx.turn * Vector3.RIGHT - Vector3(0, 0, 1)).length() < 1e-5, "their axis to the opponent")
	var up := FxInhale.facing(Vector3.ZERO, Vector3(0, 3, 4)) * Vector3.RIGHT
	check(_near(up.y, sin(atan2(3.0, 5.0)), 1e-5), "the pitch over the whole distance")
	c.step()
	check(sw.fx.parts[0].awake and not sw.fx.parts[1].awake, "one every second frame")
	var was: Vector3 = sw.fx.parts[0].centre
	_steps(c, 2)
	c.collect()
	check(c.drawer.items.size() == 2 and c.drawer.items[0].colours[3] > 0.0 and c.drawer.items[1].colours[3] == 0.0 and was == Vector3(3, 0, 0),
			"drawn, the one just awake clear")
	_steps(c, 26)
	check(c.groups[1].size() == 1, "30 frames,")
	c.step()
	check(c.groups[1].is_empty() and not sw.fx.master and c.groups[0].size() == 1, "one more, the particles after it")
	check(_ends(c) < 60, "until none is awake")
	_run(c, [5019, 3, 20352, 15360, 13926, 360, 11878])
	_steps(c, 3)
	c.clear(0)
	check(not (c.groups[0][0] as FxInhale.Swirl).fx.master, "a side's clear lets the particles finish")


## 6014 on set 0x8017: six rocks that bounce and split, the dust, the pillar with the polar sheet.
func _rocks() -> void:
	var c := _host(2)
	var want := GameRng.seeded(2)
	_run(c, [6014, -32745, 13312, 12328])
	check(c.groups[0].size() == 3, "three tasks")
	c.step()
	var k: FxRocks = c.groups[0][0]
	var d: FxRocks.Dust = c.groups[0][1]
	var p: FxShapes.Pillar = c.groups[0][2]
	var r := _draws(want, 4)
	var speed := EeMem.half(12328)
	var f: float = r[1] * 0.3125 + 0.6875
	var v := Vector3(0, (r[0] * 0.5 + 0.5) * 4.0, 1).normalized() * (speed * 0.8 * (1.375 - f))
	check(k.rocks.size() == 6 and _near(k.rocks[0].size, 0.25 * f) and (k.rocks[0].v + Vector3(0, 0.00275, 0) - v).length() < 1e-5, "the first rock's size and speed")
	check((k.rocks[0].at - Vector3(23.0 + (r[2] - 0.5) * 0.4, 0, (r[3] - 0.5) * 0.4) - k.rocks[0].v).length() < 1e-5, "its start on the floor")
	check(_near(d.size, 0.25 * 0.75 + 0.005) and d.at.size() == 12 and d.cell == int(1.0 / 60.0 * 31.0), "the dust")
	var out := FxDraw.new()
	out.begin(Transform3D(Basis.IDENTITY, Vector3(23, 0, 20)))
	d.draw(out)
	check(out.items.size() == 12 and (out.items[0].verts[0] - d.at[0] - d.v[0]).length() < 1e-5 and d.v[0].length() > 1e-3, "drawn a step ahead of its place")
	check(p.polar and p.sheet == 0x26 and p.blend == FxDraw.MIX and _near(p.uvs[1].distance_to(Vector2(0.5, 0.5)), 0.5) and _near(p.life, 30.0), "the pillar's disc")
	_steps(c, 30)
	check(c.groups[0].size() == 2, "the pillar's 30 frames")
	_steps(c, 30)
	check(c.groups[0].size() == 1 and k.rocks.is_empty(), "the dust's and the rocks' 60")
	check(61 + _ends(c) == 81, "their task's 80")
	var one := FxRocks.Rock.new(Vector3(0, 0.05, 0), Vector3(0, -0.3, 0), 0.1, 60.0, want)
	k = FxRocks.new(Callable(), 0.0, 0.0, 60.0, Color.WHITE)
	k.rocks = [one]
	k.step(c, 1.0)
	check(k.rocks.size() == 2 and _near(one.at.y, 0.1) and _near(one.half, 0.05) and _near(k.rocks[1].size, 0.05) and _near(one.v.length(), 0.30275 * 0.375, 1e-4)
			and 0.0 <= one.v.y, "a hard fall splits off a half one")


## 6002: five drops of half to all of 15 frames, lines without a texture.
func _sweat() -> void:
	var c := _host(13)
	var want := GameRng.seeded(13)
	_run(c, [6002, 13])
	c.step()
	var s: FxSweat = c.groups[0][0]
	var r := _draws(want, 4)
	var f: float = (r[3] + 1.0) * 0.5
	var v := Vector3(r[0] - 0.5, r[1] - 0.5, r[2] - 0.5).normalized() * 0.05 * f - Vector3(0, 0.0025, 0)
	check(s.at.size() == 5 and (s.v[0] - v).length() < 1e-5 and _near(s.lives[0], 15.0 * f - 1.0, 1e-4), "the first drop")
	_draws(want, 16)
	for i in 6:
		want.rand()
	_same_rand(c, want, "five drops and their blinks")
	c.collect()
	check(c.drawer.items.size() == 5 and c.drawer.items[0].sheet == FxDraw.BLANK, "lines")
	check(1 + _ends(c) == 16, "15 frames")
	var moved := FxSweat.new(func() -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(1, 0, 0)), Vector3.ZERO, Color.WHITE, 0.0, 15.0)
	moved.start(c)
	check(moved.v[0].is_equal_approx(Vector3(0.075, 0, 0)), "0.075 of the bone's movement")


## 6027's drop on the scripts' own arguments: it falls from the eye slot as the command found it, its tail growing; on the floor the tail
## runs out while the drop spreads, and a stain comes and goes.
func _tear() -> void:
	var c := _host(5)
	var fx := FighterFx.new({})
	fx._prev[72] = Transform3D(Basis.IDENTITY, Vector3(0.1, 0.05, 0.0))
	var who := CommandFx.Source.new(fx, func(_s: int) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(9, 9, 9)), func(_s: int) -> Transform3D: return Transform3D.IDENTITY)
	check(c.command(PackedInt32Array([6027, 72, 192, 4, 5144, 4120]), who), "6027 is this host's")
	check(c.unported.is_empty(), "its ALPHA index 4 is known")
	var t: FxTear = null
	c.step()
	t = c.groups[0][0]
	var rate := EeMem.half(4120)
	check(t.blend == FxDraw.LIGHT and t.colour == Color.WHITE and _near(t.size, EeMem.half(5144), 1e-9), "white, 0x49, its size (%s)" % t.colour)
	check(_near(t.at.x, 0.1) and _near(t.at.y, 0.048) and _near(t.v.y, -0.002) and _near(t.tail, 0.0185 + rate, 1e-7), "its first step from the last pass's slot: %s" % t.at)
	var n := 1
	while not t.down and n < 20:
		c.step()
		n += 1
	check(n == 7 and t.at.y == 0.0 and _near(t.tail, 0.0185 + 7.0 * rate, 1e-6), "on the floor after 7 steps: %d" % n)
	check(c.groups[0].size() == 2 and c.groups[0][1] is FxTear.Stain, "a stain")
	var stain: FxTear.Stain = c.groups[0][1]
	check(_near(stain.at.y, 0.001, 1e-6) and _near(stain.size, t.size * 2.0 + 0.002, 1e-7) and stain.left == 59.0, "twice its size, run in the pass that makes it")
	var size := t.size
	c.step()
	check(_near(t.size, size + 0.001, 1e-7) and _near(t.tail, 0.0185 + 4.5 * rate, 1e-6), "the drop spreads, the tail runs out")
	for i in 60:
		c.step()
	check(_near(stain.alpha, 0.0, 1e-6), "the stain is gone at the end of its life")
	c.step()
	check(c.groups[0].is_empty(), "the end: %s" % [c.groups])
	# the draw: no disc while it falls, a line back along its way; the alpha goes with the distance to the camera, frame after frame
	var d := FxDraw.new()
	var fall := FxTear.new(Vector3.ZERO, Color.WHITE, FxDraw.LIGHT, 0.0009, 0.0005)
	fall.v = Vector3(0, -0.004, 0)
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 4)))
	fall.draw(d)
	check(d.items.size() == 1 and d.items[0].verts[1].is_equal_approx(Vector3(0, 0.0185, 0)) and d.items[0].colours[7] == 0.0, "its tail above it")
	check(fall.colour.a == 1.0, "nearer than 5 m it keeps its alpha")
	for k in 2:
		d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 7)))
		fall.draw(d)
		check(_near(fall.colour.a, pow(0.8, k + 1), 1e-6) and _near(d.items[0].colours[3], fall.colour.a, 1e-6), "at 7 m a fifth of it goes each frame")
	fall.size = 0.01
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 16)))
	fall.draw(d)
	check(fall.colour.a == 0.0 and d.items.size() == 2 and _near(d.items[0].colours[7], 0.64, 1e-6), "past 15 m nothing is left, the disc a frame behind")
	fall.colour.a = 1.0
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 4)), 0.5, Vector3(0, 0, 7))
	fall.draw(d)
	check(_near(fall.colour.a, 0.8, 1e-6), "the distance is the weighted eye's, not the drawn view's (regression 2026-12-25)")


## FxDraw.disc: twelve triangles about the centre, round in the frame's pixels; the blend 0x49 writes no colour of its own.
func _disc() -> void:
	var d := FxDraw.new()
	d.begin(Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)), 0.35)
	d.disc(FxDraw.LIGHT, Vector3.ZERO, 0.0009, Color.WHITE, Color.WHITE)
	check(d.items.is_empty(), "none smaller than 0.001")
	d.disc(FxDraw.LIGHT, Vector3.ZERO, 0.02, Color(1, 1, 1, 0), Color(1, 1, 1, 0.5))
	var it := d.items[0]
	check(it.sheet == FxDraw.BLANK and it.blend == FxDraw.LIGHT and it.verts.size() == 36, "a fan of twelve")
	for i in 12:
		check(it.extra[12 * i] == 0.0 and it.extra[12 * i + 1] == 0.0 and it.colours[12 * i + 3] == 0.0 and it.colours[12 * i + 7] == 0.5, "the centre clear, the rim not")
		var rim := Vector2(it.extra[12 * i + 4], it.extra[12 * i + 5]) * GsDepth.CONTEXT_ASPECT
		check(_near(rim.length(), 0.02, 1e-6) and _near(fposmod(-rim.angle() / TAU * 12.0 - i + 0.5, 12.0), 0.5, 1e-3), "rim vertex %d clockwise from the right: %s" % [i, rim])
	var code := d._material(FxDraw.BLANK, FxDraw.LIGHT, ImageTexture.new()).shader.code
	check(code.contains("blend_premul_alpha") and code.contains("ALPHA = -ALPHA") and not d._material(FxDraw.BLANK, FxDraw.ADD, ImageTexture.new()).shader.code.contains("-ALPHA"),
			"Cd As + Cd")


## Two motions of the common pack run their own commands in the viewer's bout (skipped without the assets).
## 5007 and 5009.  Regression: the call only pulled the grass, the whirl it draws was missing.
func _twister() -> void:
	var c := _host(9)
	_run(c, [5009, 0, 1])
	_run(c, [5007, 1, 0x4000])
	check(c.twister.is_empty() and c.groups[0].is_empty(), "5009 without a Twister and 5007 without a whole point do nothing")
	var want := GameRng.seeded(9)
	_run(c, [5007, 0x3c00, 0x4000, 0xc000])
	check(c.twister == {center = Vector3(1, 2, -2), active = true, radius = 1.0, changed = false}, "at the point (%s)" % c.twister)
	c.step()
	check(c.groups[0].size() == 1 + FxTwister.COUNT, "five arcs a frame, run in the pass that makes them")
	var base := want.libc_float() + 0.5
	for i in FxTwister.COUNT:
		var up := want.libc_float() * 10.0
		var arc: FxTwister.Arc = c.groups[0][1 + i]
		var sc := VuTrig.sincos(up * 0.25 + 0.01)
		check((arc.frame.origin - Vector3(1.0 + sc.x * up * 0.1, 2.0 + up, -2.0 + sc.x * up * 0.1)).length() < 1e-4, "arc %d on the spirals" % i)
		check(_near(arc.radius, base * 0.5 + (2.0 + up) * 0.5 + 0.02, 1e-4), "wider with its height")
		check(_near(arc.phase, want.libc_float() - 0.05) and _near(arc.alphas[3], 0.435) and arc.alphas[1] == 0.0, "its turn and light")
		check(arc.frame.basis.x == Vector3(1, 1, 0) and _near(arc.frame.basis.y.y, sc.y * -0.2) and arc.frame.basis.y.x == 1.0
				and _near(arc.frame.basis.z.y, sc.y * -0.2), "leaning by the game's rows")
	_same_rand(c, want, "the whirl's draws")
	# Regression: the arc's axis was the dome's (up); the game's is its local x, and it turns about it (commands_twister1.json)
	var one := FxTwister.Arc.new(Transform3D.IDENTITY, 2.0, 0.25)
	one.start(c)
	check(one.points[0].is_equal_approx(Vector3(0.25, 0, 1.25)) and one.points[13].is_equal_approx(Vector3(0, 1, 0)), "the arc about x")
	check((one.world() * Vector3(1, 1, 0)).is_equal_approx(Vector3(2, 0, 2)), "a quarter turn takes y to z (%s)" % (one.world() * Vector3(1, 1, 0)))
	c.collect()
	check(c.drawer.items.size() == FxTwister.COUNT and c.drawer.items.all(func(it: FxDraw.Item) -> bool:
			return it.sheet == FxDome.DISC_SHEET and it.blend == FxDraw.ADD), "the dome's ring sheet, added")
	_steps(c, 30)
	check(c.groups[0].size() == 1 + 16 * FxTwister.COUNT, "an arc is drawn 16 times (%d)" % c.groups[0].size())
	_run(c, [5009, 0, 0])
	_run(c, [5009, 1, 0x4200])
	check(c.twister.radius == 3.0 and not c.twister.active, "5009: the radius factor and the active byte (%s)" % c.twister)
	c.step()
	check(c.groups[0].size() == 1 + 15 * FxTwister.COUNT, "switched off: no new arcs")
	_run(c, [5007, 0, 0, 0])
	check(c.twister.center == Vector3.ZERO and not c.twister.active and c.twister.radius == 3.0, "a new place keeps both (%s)" % c.twister)
	c.step()
	var whirls: Array = c.groups[0].filter(func(t: FxTask) -> bool: return t is FxTwister)
	check(whirls.size() == 2 and not whirls[0].on and whirls[1].on and whirls[0].size == 3.0 and whirls[1].size == 1.0,
			"the new one starts afresh, the old one stays as set")
	_run(c, [5009, 0, 1])
	c.step()
	check(whirls.all(func(t: FxTwister) -> bool: return t.on and t.size == 3.0), "5009 sets every whirl")
	_run(c, [5009, 1, 0])
	_steps(c, 20)
	check(c.groups[0].size() == 2, "no arcs of size 0")
	c.clear(0)
	check(not c.twister.is_empty(), "a side's clear leaves it")
	c.clear()
	check(c.twister.is_empty() and c.groups[0].is_empty(), "the shared effects' clear ends it")


func _viewer() -> void:
	if not FileAccess.file_exists("res://assets/fighter_0008.glb"):
		print("the viewer's bout skipped (run make import)")
		return
	# [motion, frames, the effects it starts]
	for k: Array in [[0x10c3, 30, [CommandFx.MESH]], [0x1156, 130, [CommandFx.WARP]], [0x1144, 270, [CommandFx.STAR, CommandFx.BEAM]],
			[0x11c8, 485, [CommandFx.TEAR]]]:
		var v: Node = load("res://viewer/viewer.gd").new()
		v.start_motion = k[0]
		root.add_child(v)
		v.set_process(false)
		await process_frame                                     # its _ready
		v.set_process(false)                    # again: _ready turns it on
		var fx: CommandFx = v.command_fx
		var seen := {}
		for i in int(k[1]):
			v._process(BoutViewer.FRAME)
			if not fx.warp.tasks.is_empty():
				seen[CommandFx.WARP] = true
			for t: FxTask in fx.groups[0]:
				if t is FxShapes.SparkMesh:
					seen[CommandFx.MESH] = true
				elif t is FxStar:
					seen[CommandFx.STAR] = true
				elif t is FxBeam:
					seen[CommandFx.BEAM] = true
				elif t is FxTear:
					seen[CommandFx.TEAR] = true
		for id: int in k[2]:
			check(seen.has(id), "motion 0x%x starts %d" % [k[0], id])
		BoutHarness.stop_sounds(v)
		root.remove_child(v)
		v.free()


## Attacks of pack 0635 (Nightmare) run the dust commands in the viewer's bout: [motion on channel 1, frames, command].  6017's smokes
## stand on the blade, not on the floor; 6026's task joins the blade's slot with itself (0x154 lays 6018's rings beside it).  Skipped without the assets.
func _dust_scripts() -> void:
	const FILES := ["res://assets/stage_0216.glb", "res://assets/fighter_0092.glb", "res://assets/motions_0635.glb"]
	if FILES.any(func(f: String) -> bool: return not ResourceLoader.exists(f)):
		print("the dust commands of pack 0635 skipped (run make import)")
		return
	BoutViewer.next_bout = BoutSetup.files(FILES[0], FILES[1], FILES[2])
	var v: Node = load("res://viewer/viewer.gd").new()
	root.add_child(v)
	v.set_process(false)
	await process_frame                                     # its _ready
	v.set_process(false)                    # again: _ready turns it on
	var fm: FighterMotion = v.rigs[0].fm
	for k: Array in [[0xe7, 12, FighterFx.BONE_FX_AIR], [0x154, 45, FighterFx.LINE_FX], [0x174, 40, FighterFx.IMPACT_FX_B]]:
		v.fxs[0].smoke.clear()
		fm.vm.motion_start(0.0, fm.f, 1, k[0], -1, -1, 0, 1)
		var made := -1
		var high := 0.0
		for i in int(k[1]):
			var before: int = v.fxs[0].smoke.size()
			v._process(BoutViewer.FRAME)
			if fm.effects.any(func(e: Array) -> bool: return (e[2] as PackedInt32Array)[0] == k[2]):
				made = v.fxs[0].smoke.size() - before
				for sm: Dictionary in v.fxs[0].smoke.slice(before):
					high = maxf(high, sm.p.y)
				break
		check(made >= 0, "motion 0x%x calls %d" % [k[0], k[2]])
		check(made > 0, "0x%x: %d smokes in the frame of %d" % [k[0], made, k[2]])
		if k[2] == FighterFx.LINE_FX:
			var lines: Array = v.fxs[0].tasks.filter(func(t: Dictionary) -> bool: return t.to >= 0)
			check(lines.size() == 1 and lines[0].slot == 23 and lines[0].to == 23, "6026 from the blade to itself: %s" % [lines])
		if k[2] == FighterFx.BONE_FX_AIR:
			check(high > 0.3, "6017's smoke in the air: %f" % high)
	check(await BoutHarness.drain_sounds(self, v), "the sounds let go")
	root.remove_child(v)
	v.free()
