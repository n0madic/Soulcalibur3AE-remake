extends SceneTree
## Tests of the cherry blossoms (engine/petals.gd, docs/formats/stage-geometry.md 3.1 "Cherry blossoms").
## With SC3_PETAL_CAPTURE=<absolute paths of tools/petal_capture.py captures, comma-separated> (work/captures/petals_0358.json,
## petals_0508.json: attract bouts on the two stages) every petal is stepped once from the game's frame k with the wind of frame
## k + 1 (the fighters' counters one apart) and compared with the game's frame k + 1: place, speed, angles, floor, alpha, Z scale and
## the depth its draw left; so are the shadows' matrices, the shadows' light, the petals that end and those that start (their
## places too), and the spawner's count.
## SC3_PETAL_VERBOSE=N prints the first N differences of each kind.
##
##   godot --headless --path remake --script res://tests/test_petals.gd

const RECORD := {a = 32.0, b = 150.0, points = [[0.0, 10.0, 15.0], [8.0, 8.0, 6.0], [12.0, 11.0, 15.0], [6.0, 6.0, 6.0], [15.0, 9.0, 4.0],
		[5.0, 6.0, 6.0], [15.0, 11.0, -7.5], [5.0, 6.0, 6.0]]}
const TOL := 1e-5
const VERY_FAR := Vector3(0, 0, 1e4)

var failures := 0
var lim := GsDepth.reach(tan(0.35))


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_load_unit()
	_spawn_unit()
	_fall_unit()
	_floor_unit()
	_box_unit()
	_shadow_unit()
	_draw_unit()
	var paths := OS.get_environment("SC3_PETAL_CAPTURE")
	if paths != "":
		for p in paths.split(","):
			PetalCapture.new(self).run(p)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _petal(at: Vector3, depth := 10.0) -> Petals.Petal:
	var q := Petals.Petal.new()
	q.p = at
	q.made = true
	q.depth = depth
	return q


## FUN_00164220 and FUN_00163260: the load's petals and the generators they draw from, each in its order.
func _load_unit() -> void:
	var pe := Petals.new(RECORD)
	check(pe.steps == 6 and pe.pairs.size() == 3 and pe.post_max == Vector3(15, 11, 7.5) and pe.post_min == Vector3(5, 6, 6),
			"three pairs, the last two points the box' posts")
	var r := GameRng.seeded(4)
	var g := r.copy()
	pe.step(Transform3D.IDENTITY, lim, VERY_FAR, null, r)
	check(pe.live.size() == 115 and pe.live.filter(func(q: Petals.Petal) -> bool: return q.warm).size() == 75,
			"150 / 6 warm petals a pair, the lasting ones up to 100 + 32 / 6 a pair (%d)" % pe.live.size())
	for i in 230:                                             # the places; more live than `a`: no draw for the spawner
		g.pm_float()
	var q := pe.live[0]
	var e := Vector3(g.mt_float(), g.pm_float(), g.tt_float())
	var rate := Vector3((g.tt_float() + 0.5) * 0.43588987, (g.pm_float() + 0.5) * 0.06431242, (g.mt_float() + 0.5) * 0.33166248)
	check(q.rate == rate, "a petal's rates from TT800, Park-Miller, MT after its angles")
	check(absf(q.e.x - Petals.turn(e.x + rate.x * (q.v.length() * 64.0 + 0.125) * 1.0)) < 1e-6, "its first tumble, on a level normal")
	g.mrg_float()
	check(q.k == g.tt_float() * 0.5 and q.a == 1.0, "its share of the wind the last draw")
	var small := Petals.new({a = 48.0, b = 64.0, points = [[4.0, 12.0, 20.0], [8.0, 8.0, 6.0]]})
	small.step(Transform3D.IDENTITY, lim, VERY_FAR, null, r)
	check(small.steps == 0 and small.live.size() == 1 and small.post_max == Vector3(8, 12, 20), "two points alone: the posts and the pair, no load")
	var none := Petals.new({a = 0.0, b = 0.0, points = RECORD.points})
	check(none.limit == 32 and none.warm == 150, "the defaults")


func _spawn_unit() -> void:
	var pe := Petals.new({a = 4.0, b = 6.0, points = RECORD.points})
	var r := GameRng.seeded(9)
	var g := r.copy()
	var ahead := Transform3D(Basis.IDENTITY, Vector3(0, 10, 38))   # looks along -z: the first pair's centre right ahead
	pe.pairs = [pe.pairs[0], pe.pairs[0], pe.pairs[0]]
	pe.spawn_point(ahead, r)
	for i in 3:
		g.tt_float()
	check(r.same_state(g), "a pair ahead: one draw and the point's two")
	pe.spawn_point(ahead.rotated_local(Vector3.UP, PI), r)
	for i in 6:
		g.tt_float()
	check(r.same_state(g), "none ahead: four tries")
	pe.loaded = true
	for i in 400:
		pe.step(ahead, lim, VERY_FAR, null, r)
		check(pe.live.size() + pe._shadow_count() <= 4 + 1, "no more than `a` tasks")
	check(pe.live.size() > 0, "petals start in the bout")


func _fall_unit() -> void:
	var pe := Petals.new(RECORD)
	var r := GameRng.seeded(2)
	var q := _petal(Vector3(0, 6, 2))
	q.k = 0.5
	q.rate = Vector3(0.4, 0.05, 0.3)
	check(pe.update(q, Vector3(0.01, 0.0, 0.0), VERY_FAR, 2, r), "it lives")
	check(q.v.is_equal_approx(Vector3(0.01 * 1.5 * 0.1 * 0.5, 0, 0)), "half the wind x 1.5 x 0.1 across a level normal (%s)" % q.v)
	check(absf(q.fall) < TOL, "a level petal does not fall faster (%f)" % q.fall)
	var turned := StageAnim.euler(q.e.x, q.e.y, q.e.z)
	check(q.up == turned.y and q.e.x > 0.04, "the next normal: row 1 of the angles' matrix Rz Ry Rx (%s)" % q.up)
	q.up = Vector3.RIGHT
	pe.update(q, Vector3.ZERO, VERY_FAR, 2, r)
	check(absf(q.fall + 0.0316666625) < TOL, "on its edge it falls at the most, 1 / 31.6 m a frame")
	q = _petal(Vector3(0, 6, 0.5))
	q.k = 0.4
	pe.update(q, Vector3(0, 0.01, 0), VERY_FAR, 2, r)
	check(q.v.is_equal_approx(Vector3(0, 0.0225 * 2.1 * 0.1, 0)), "a rising wind x 2.25, the share a quarter before z = 0.75 (%s)" % q.v)
	check(Petals.z_scale(0.5, 0.5) == Petals.Z_LOW and Petals.z_scale(6.0, 6.0) == Petals.Z_HIGH and Petals.z_scale(3.0, 3.0) == 1.0
			and Petals.z_scale(0.9, 5.5) == Petals.Z_LOW, "the Z scales by height")
	q = _petal(Vector3(0, 6, 2))
	q.warm = true
	for i in 9:
		check(pe.update(q, Vector3.ZERO, VERY_FAR, 6, r), "a warm petal falls through the round's start")
	check(not pe.update(q, Vector3.ZERO, VERY_FAR, 1, r), "and ends with it")
	q = _petal(Vector3(0, 3, 2), 101.0)
	pe.update(q, Vector3.ZERO, VERY_FAR, 2, r)
	check(absf(q.a - 1.0 + 1.0 / 60.0) < TOL, "far from the view (depth 100, 66 m) it fades")
	check(Petals.turn(1.25) == 0.25 and Petals.turn(-0.25) == 0.75, "the angles stay in 0 .. 1")


func _floor_unit() -> void:
	var pe := Petals.new(RECORD)
	var r := GameRng.seeded(2)
	var eye := Vector3(0, 1, 6)
	var q := _petal(Vector3(0, 0.03, 0))
	q.fall = -0.02
	q.up = Vector3.RIGHT
	q.e = Vector3(0.4, 0.2, 0.8)
	var g := r.copy()
	pe.update(q, Vector3.ZERO, eye, 2, r)
	check(q.p.y == Petals.FLOOR and q.landed == 4 and q.v == Vector3.ZERO and q.e.is_equal_approx(Vector3(0.1, 0.2, 0.2)), "it lies down")
	check(absf(q.a - 1.0 + 1.0 / 60.0) < TOL and r.same_state(g), "above 0.95 it fades without its clock")
	var frames := 0
	while q.timer < 120.0 and frames < 400:
		pe.update(q, Vector3.ZERO, eye, 2, r)
		frames += 1
	check(absi(frames - 160) < 16, "120 / 1.5 updates of its clock, one in two frames (%d)" % frames)
	check(q.timer >= 120.0 and q.a > 0.93, "then holds, the clock running every other frame (%f)" % q.a)
	q.a = 0.9
	var a := q.a
	pe.update(q, Vector3.ZERO, eye, 2, r)
	check(absf(a - q.a - 1.0 / 360.0) < TOL, "and fades slowly")
	q.timer = 0.0
	a = q.a
	pe.update(q, Vector3.ZERO, eye + Vector3(8, 0, 0), 2, r)
	check(absf(a - q.a - 1.0 / 60.0) < TOL, "farther than 7 m from the eye it fades")
	a = q.a
	q.depth = 4.4                                            # regression: the port took this word for the petal's age, 4.5 s
	pe.update(q, Vector3.ZERO, eye, 2, r)
	check(absf(a - q.a - 1.0 / 60.0) < TOL, "as close to the drawn view (depth 4.5, 2.7 m)")
	q.depth = -1.0
	a = q.a
	pe.update(q, Vector3.ZERO, eye, 2, r)
	check(absf(a - q.a - 1.0 / 60.0) < TOL, "and off its frame")
	q = _petal(Vector3(11.8, -0.5, 0))                        # it fell beside the ring and drifts under it
	q.v = Vector3(-0.3, 0, 0)
	q.k = 0.0
	pe.update(q, Vector3.ZERO, eye, 2, r)
	check(absf(q.p.x - 12.1) < TOL and q.landed == 0, "under the ring it backs out of its step (%f)" % q.p.x)


func _box_unit() -> void:
	var pe := Petals.new(RECORD)
	check(pe.keep_out(Vector3(3, 5.5, 3)) == Vector3(3, 5.5, 3), "under the box nothing pushes")
	check(pe.keep_out(Vector3(3, 7, 8)) == Vector3(3, 7, 8.699998), "over 6 m out of the near z wall")
	check(pe.keep_out(Vector3(-3, 7, -8)) == Vector3(-3, 7, -8.699998), "or the other")
	check(pe.keep_out(Vector3(-11, 7, 0)) == Vector3(-11, 7, 0), "out of the x walls over 11 m alone")
	check(pe.keep_out(Vector3(-11, 12, 0)) == Vector3(-11.799999, 12, 0), "there it does")
	check(pe.keep_out(Vector3(14, 3, 0)) == Vector3(14, 3, 0), "outside the ring free")
	var p := pe.keep_out(Vector3(14.8, 3, 7.5))               # 0.2 m beside the post at (15, 7.5)
	check(p.is_equal_approx(Vector3(14.8 + 0.2 * 1.375, 3, 7.5)), "but for the posts' 0.5 m (%s)" % p)
	check(pe.keep_out(Vector3(15, 3, 7.5)) == Vector3(15, 3, 7.5), "at a post's middle no direction")


func _shadow_unit() -> void:
	var pe := Petals.new(RECORD)
	pe.light = Vector4(0.6, -0.8, 0.0, 0.5)
	var to := pe.flattened(Petals.FLOOR)
	check((to * Vector3(1, 0.8225, 2)).is_equal_approx(Vector3(1.6, 0.0225, 2)), "along the light onto the floor (%s)" % (to * Vector3(1, 0.8225, 2)))
	pe.loaded = true
	var q := _petal(Vector3(0, 1.4, 0))
	pe.live.append(q)
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 6))
	var r := GameRng.seeded(2)
	pe.limit = 0
	pe.step(cam, lim, cam.origin, null, r)
	check(q.shadow == null, "no shadow above 1 m")
	q.p.y = 1.0
	pe.step(cam, lim, cam.origin, null, r)
	check(q.shadow != null and q.shadow.alpha == 0.0 and q.shadow.depth > 6.0, "a shadow, unseen in its first frame")
	pe.step(cam, lim, cam.origin, null, r)
	check(absf(q.shadow.alpha - q.a * 0.5) < TOL and pe.shadows == 1, "then the petal's alpha x the light's share")
	q.p.y = 2.5
	pe.step(cam, lim, cam.origin, null, r)
	check(q.shadow == null and pe.shadows == 1, "gone above 2 m, counted once more")
	check(Petals.shadow_light(null, [true, true]) == Vector4(0, -1, 0, 0.35), "without lights straight down")


func _draw_unit() -> void:
	var pe := Petals.new(RECORD)
	pe.loaded = true
	pe.limit = 0
	var q := _petal(Vector3(0, 1, 0), 0.0)
	pe.live.append(q)
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 6))
	var r := GameRng.seeded(2)
	pe.step(cam, lim, cam.origin, null, r)
	check(q.alpha == 0.0 and absf(q.depth - (18.0 - 1.0) / 2.0 - Petals.Z_LOW) < 0.1, "the draw leaves its key's inverse (%f)" % q.depth)
	var flat := Transform3D(Basis.IDENTITY, Vector3(0, 1.9, 0))
	var side := Transform3D(Basis.IDENTITY, Vector3(6.03 * lim.x + 0.015, 2, 6))    # the frame's limit through its right corner
	check(Petals.drawn_depth(side, lim, flat, Petals.CORNERS, 1.0) == StageAnim.FLOAT_MOST, "one vertex alone: the largest float")
	pe.step(cam, lim, cam.origin, null, r)
	check(q.alpha == q.a, "and the next one shows it")
	var tris := pe.triangles()
	check(tris.size() == 2, "the petal and its shadow (%d)" % tris.size())
	var colours := tris.map(func(t: Array) -> Vector3: return t[0][4])
	check(Petals.COLOUR in colours and Petals.SHADOW_COLOUR in colours, "each flat in its last vertex' colour")
	# regression: the port drew the shadows in the petals' white
	check(tris.all(func(t: Array) -> bool: return t.all(func(c: Array) -> bool: return c[4] == t[0][4])), "one colour a triangle")
	pe.step(cam.rotated_local(Vector3.UP, PI), lim, cam.origin, null, r)
	check(q.depth == -1.0 and pe.triangles().is_empty(), "off the frame no draw")
	pe.step(cam, lim, cam.origin, null, r, 2, false)
	check(q.depth == -1.0, "nor under a load")


## A capture of tools/petal_capture.py against the port, a petal and a shadow a step at a time.
class PetalCapture extends RefCounted:
	const Wind := preload("res://tests/test_wind.gd")
	const KUROKO := "kuroko"
	const PETAL := "petal"
	const SHADOW := "shadow"
	const T_ID := 0x34
	const PLACE_TOL := 2e-5
	const ANGLE_TOL := 2e-4
	const DEPTH_TOL := 2e-3
	const MATRIX_TOL := 1e-3
	const LIGHT_TOL := 1e-5
	const START_TOL := 0.05

	var test: Object
	var verbose := int(OS.get_environment("SC3_PETAL_VERBOSE"))
	var counts := {}
	var off := {}

	func _init(t: Object) -> void:
		test = t

	static func _v3(b: PackedByteArray, o: int) -> Vector3:
		return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))

	static func _v4(b: PackedByteArray, o: int) -> Vector4:
		return Vector4(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8), b.decode_float(o + 12))

	## The matrix of the bytes at `o`: the engine's rows are Godot's columns.
	static func _matrix(b: PackedByteArray, o: int) -> Transform3D:
		return Transform3D(_v3(b, o), _v3(b, o + 0x10), _v3(b, o + 0x20), _v3(b, o + 0x30))

	static func _petal(b: PackedByteArray) -> Petals.Petal:
		var q := Petals.Petal.new()
		q.made = true
		q.p = _v3(b, 0xc0)
		q.v = _v3(b, 0xd0)
		q.fall = b.decode_float(0xe0)
		q.e = _v3(b, 0xe4)
		q.floor = b.decode_float(0xf0)
		q.h = b.decode_float(0xf4)
		q.k = b.decode_float(0xf8)
		q.a = b.decode_float(0xfc)
		q.rate = _v3(b, 0x100)
		q.timer = b.decode_float(0x10c)
		q.warm = b.decode_s32(0x114) != 0
		q.landed = b.decode_s32(0x11c)
		q.steps = b.decode_s32(0x28)
		q.up = _v3(b, 0x90)
		q.z = b.decode_float(0x78)
		q.depth = b.decode_float(0x7c)
		if b.decode_s32(0x124) != 0:
			q.shadow = Petals.Shadow.new()
		return q

	func _count(what: String, good: bool, note := "") -> void:
		counts[what] = int(counts.get(what, 0)) + 1
		if not good:
			off[what] = int(off.get(what, 0)) + 1
			if off[what] <= verbose:
				print("    %s: %s" % [what, note])

	func _near(what: String, got: float, want: float, tol: float, at: String) -> void:
		_count(what, absf(got - want) <= tol, "%s: %f, the game's %f" % [at, got, want])

	func _near3(what: String, got: Vector3, want: Vector3, tol: float, at: String) -> void:
		_count(what, got.distance_to(want) <= tol, "%s: %s, the game's %s" % [at, got, want])

	func _tasks(f: Dictionary) -> Dictionary:
		var out := {KUROKO: {}, PETAL: {}, SHADOW: {}}
		for t: Array in f.tasks:
			var b := Marshalls.base64_to_raw(t[2])
			out[t[1]]["%d:%d" % [int(t[0]), b.decode_s32(T_ID)]] = b
		return out

	func _wind(f: Dictionary, at: Vector3) -> Vector3:
		var w := Vector3.ZERO
		var em := Marshalls.base64_to_raw(f.emitters)
		for o in range(0, em.size(), 4 + Wind.EMITTER_SIZE):
			var raw := em.slice(o + 4, o + 4 + Wind.EMITTER_SIZE)
			w += Wind.emitter_force(Wind.VTABLES.B03.get(raw.decode_u32(0x4c), "?"), raw, at, 0)
		var root := Marshalls.base64_to_raw(f.root)
		w *= root.decode_float(0x54) if not root.is_empty() else 0.0
		return w * minf(1.0, StageWind.CLAMP / w.length()) if w.length() > 0.0 else w

	func run(path: String) -> void:
		var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var fr: Array = cap.frames
		var stage: String = {20: "0358", 29: "0508"}[int(cap.stage)]
		var ex: Dictionary = BoutHarness.glb_extras("res://assets/stage_%s.glb" % stage)
		var rec: Dictionary = RECORD
		for o: Dictionary in ex.get("sc3_stage_fx", {}).get("objects", []):
			if int(o.type) == StageFx.TYPE_PETALS:
				rec = o
		var pe := Petals.new(rec)
		for i in range(1, fr.size()):
			if int(fr[i].counter) == int(fr[i - 1].counter) + 1:
				_pair(pe, fr[i - 1], fr[i], i)
		var line := []
		for k in counts:
			line.append("%s %d%s" % [k, counts[k], " (%d off)" % off[k] if off.has(k) else ""])
		print("%s (%s): " % [path.get_file(), stage], ", ".join(line))
		test.check(off.is_empty() and int(counts.get("place", 0)) > 1000, "%s: %s" % [path.get_file(), off])

	func _pair(pe: Petals, f0: Dictionary, f1: Dictionary, i: int) -> void:
		var was := _tasks(f0)
		var now := _tasks(f1)
		if was[KUROKO].size() != 1 or was[KUROKO].keys() != now[KUROKO].keys():
			return
		var ku: PackedByteArray = now[KUROKO].values()[0]
		var eye := _v3(ku, 0x70)
		var view := _matrix(Marshalls.base64_to_raw(f1.view), 0)          # the engine's looks along +z
		_near3("eye", eye, view.affine_inverse().origin, 0.35, "frame %d" % i)
		_light(ku, f0, f1, i)
		for key: String in was[PETAL]:
			var at := "frame %d petal %s" % [i, key]
			var q := _petal(was[PETAL][key])
			var q0 := _petal(was[PETAL][key])
			var lives := pe.update(q, _wind(f1, q.p), eye, int(f1.phase), GameRng.seeded(1))
			_count("lives", lives == now[PETAL].has(key), "%s: %s, a %f, depth %f" % [at, lives, q.a, q.depth])
			if lives and now[PETAL].has(key):
				_petal_step(q0, q, now[PETAL][key], view, int(f1.shown[0]) != 0, at)
		for key: String in now[SHADOW]:
			_shadow(now, key, was[SHADOW].get(key, PackedByteArray()), ku, "frame %d shadow %s" % [i, key])
		_spawns(pe, was, now, ku, i)

	## The evaluator's channels of the frame before: the lights are evaluated at a frame's end.
	func _light(ku: PackedByteArray, f: Dictionary, f1: Dictionary, i: int) -> void:
		var dirs := Marshalls.base64_to_raw(f.dirs)
		var cols := Marshalls.base64_to_raw(f.colours)
		var ev := PackedByteArray()
		ev.resize(StageLights.SHADOW_COL + 0x40)
		for c in 3:
			StageLights.sv(ev, StageLights.SHADOW_DIR + 0x10 * c, _v4(dirs, 0x10 * c))
			StageLights.sv(ev, StageLights.SHADOW_COL + 0x10 * c, _v4(cols, 0x10 * c))
		var want := Petals.light_of(ev, [int(f1.shown[1]) != 0, int(f1.shown[2]) != 0])
		var got := Vector4(ku.decode_float(0x80), ku.decode_float(0x84), ku.decode_float(0x88), ku.decode_float(0xc8))
		_count("light", want.distance_to(got) <= LIGHT_TOL, "frame %d: %s, the game's %s" % [i, want, got])

	## `drawn`: the stage is shown, and with it its effects (not in a load's first part).
	func _petal_step(q0: Petals.Petal, q: Petals.Petal, b: PackedByteArray, view: Transform3D, drawn: bool, at: String) -> void:
		var g := _petal(b)
		_near3("place", q.p, g.p, PLACE_TOL, at)
		_near3("speed", q.v, g.v, PLACE_TOL, at)
		_near("fall", q.fall, g.fall, 1e-6, at)
		_near("floor", q.floor, g.floor, 1e-6, at)
		_near("alpha", q.a, g.a, 1e-5, at)
		_near("z scale", q.z, g.z, 1e-6, at)
		_near3("angles", (q.e - g.e) - (q.e - g.e).round(), Vector3.ZERO, ANGLE_TOL, at)
		_near3("normal", q.up, g.up, MATRIX_TOL, at)
		_count("landed", q.landed == g.landed and (q.shadow != null or q.h >= Petals.SHADOW_TO) == (g.shadow != null or q.h >= Petals.SHADOW_TO),
				"%s: %d, the game's %d" % [at, q.landed, g.landed])
		if q.landed == 4 and g.timer != q0.timer:
			_count("clock", g.timer - q0.timer >= 1.0 and g.timer - q0.timer < 2.0, "%s: %f" % [at, g.timer - q0.timer])
		elif q.landed == 4:
			_count("clock", q.timer == q0.timer, "%s: stands" % at)
		else:
			_near("clock", q.timer, g.timer, 1e-4, at)
		_near("depth", _depth(view, _matrix(b, 0x80), Petals.CORNERS, g.z) if drawn else q0.depth, g.depth, DEPTH_TOL, at)

	## Petals.drawn_depth on the game's matrix, whose view looks along +z.
	func _depth(view: Transform3D, to: Transform3D, corners: Array, z: float) -> float:
		var cam := (Transform3D(Basis.from_scale(Vector3(1, 1, -1)), Vector3.ZERO) * view).affine_inverse()
		return Petals.drawn_depth(cam, Vector2(GsDepth.SPAN / 679.45, GsDepth.SPAN / 634.15), to, corners, z)

	func _shadow(now: Dictionary, key: String, before: PackedByteArray, ku: PackedByteArray, at: String) -> void:
		var b: PackedByteArray = now[SHADOW][key]
		var id := b.decode_s32(0x108)
		for k: String in now[PETAL]:
			if int(k.get_slice(":", 1)) != id:
				continue
			var pe := Petals.new(RECORD)
			pe.light = Vector4(ku.decode_float(0x80), ku.decode_float(0x84), ku.decode_float(0x88), ku.decode_float(0xc8))
			var q := _petal(now[PETAL][k])
			var got := pe.flattened(q.floor) * _matrix(now[PETAL][k], 0x80)
			var want := _matrix(b, 0xc0)
			for c: Vector3 in Petals.SHADOW_CORNERS:
				_near3("shadow", got * c, want * c, MATRIX_TOL, at)
			return
		_count("shadow's petal", before.is_empty(), "%s: gone" % at)

	## Within the extents of its pair, its first step apart.
	static func _inside(d: Vector3, extents: Vector3) -> bool:
		var e := extents + Vector3.ONE * START_TOL
		return Vector2(d.x / e.x, d.y / e.y).length() <= 1.0 and absf(d.z) <= e.z

	## A new petal's first frame and the spawner's count.
	func _spawns(pe: Petals, was: Dictionary, now: Dictionary, ku: PackedByteArray, i: int) -> void:
		var k0: PackedByteArray = was[KUROKO].values()[0]
		var made := 0
		for key: String in now[PETAL]:
			if not was[PETAL].has(key):
				made += 1
				var at := _v3(now[PETAL][key], 0xc0)
				_count("starts", pe.pairs.any(func(q: Array) -> bool: return _inside(at - q[0], q[1])), "frame %d: %s" % [i, at])
		_count("spawns", made == int(k0.decode_s32(0x64) < 1), "frame %d: %d made, armed %d" % [i, made, k0.decode_s32(0x64)])
		if k0.decode_s32(0x64) >= 1 and ku.decode_s32(0x64) < 1:
			_count("room", was[PETAL].size() + was[SHADOW].size() + (k0.decode_s32(0x6c) >> 1) < pe.limit + 2, "frame %d: armed on a full pool" % i)
