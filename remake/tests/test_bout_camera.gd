extends SceneTree
## Tests of remake/engine/bout_camera.gd (the GameCamera FUN_002291d8 + FUN_00132b20 + FUN_00133090).
##
##   godot --headless --path remake --script res://tests/test_bout_camera.gd
##
## Always: the eye modes of the base (+100 = 1 / 2 / 3: none, the height +0x68, the stage under the eye plus +0x68 eased by
## 0.05 a frame; regression: the K.O. replay's views sat at the target's height), the angle helpers, a snap (+0x228 = 1) puts the camera at the fighters' midpoint with the smoothed values equal to
## the goals, then the follow keeps the fighters' line side on.  With SC3_CAMERA_CAPTURE (tools/camera_capture.py --only-game):
## from each captured frame's camera object, fighters and globals one update must give the next frame's object (target, angles,
## distance, the smoothed values) and the eye the game's render context shows.

const TOL := 1e-4
const ROUND_START := 3                  # the first counters of a round (P1's counter restarts at 0)
const FIELDS := [0x40, 0x44, 0x48, 0x50, 0x54, 0x58, 0x60, 0x100, 0x104, 0x108, 0x110, 0x120, 0x124, 0x128, 0x1e0, 0x1e8, 0x234,
		0x238, 0x23c, 0x240, 0x270, 0x274, 0x2ac, 0x2b4, 0x2c0, 0x2c4, 0x2c8, 0x2d0, 0x2d4, 0x2d8, 0x2e0, 0x2e4]
const F_BLOCKS := {"f0": 0x0, "f400": 0x400, "f1540": 0x1540, "f2300": 0x2300, "f3b30": 0x3b30, "f3d60": 0x3d60, "f4370": 0x4370,
		"fb90": 0xb90}
const G_BLOCKS := {"g3995": 0x399500, "g419d": 0x419d00, "g41a6": 0x41a640, "g425d": 0x425d80, "g4659": 0x465fd0, "g5239": 0x5239f0}

var failures := 0


func _init() -> void:
	_helpers()
	_synthetic()
	_eye_floor()
	var cap := OS.get_environment("SC3_CAMERA_CAPTURE")
	if cap != "":
		_capture(cap)
	else:
		print("capture test skipped (set SC3_CAMERA_CAPTURE)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _helpers() -> void:
	check(BoutCamera.frac(1.25) == 0.25 and BoutCamera.frac(-1.25) == -0.25, "frac = x - trunc(x)")
	check(is_equal_approx(BoutCamera.wrap_turn(0.75), -0.25) and is_equal_approx(BoutCamera.wrap_turn(-0.75), 0.25)
			and is_equal_approx(BoutCamera.wrap_turn(0.5), 0.5), "wrap into (-0.5, 0.5]")
	var a := BoutCamera._angles(Vector3.ZERO, Vector3(0, 0, 10))
	check(absf(a.x) < 1e-6 and absf(a.z - 10.0) < 1e-5, "angles: level, distance 10 (%s)" % a)


static func _fighter(m: EeMem, f: int, pos: Vector3, side: int) -> void:
	m.alloc(f, 0x5c00)
	m.w8(f + 0x22c0, side)
	m.w16(f + 0x412, -1)
	for i in 3:
		m.wf(f + 0x4450 + 4 * i, pos[i])
		m.wf(f + 0x3d70 + 4 * i, pos[i] + (1.0 if i == 1 else 0.0))
	m.wf(f + 0x1544, 1.0)
	for k in 23:
		m.wf(f + 0x54d0 + 0x30 + 0x40 * k + 4, 0.1 * k)


## A level camera (pitch 0) on the target (0, 0, 0) at distance 3: the eye is at the target's height, under every floor.
static func _level_cam(mode: int) -> BoutCamera:
	var m := EeMem.new()
	m.alloc(0x1000, 0x400)
	CameraDirector.fresh_camera(m, 0x1000)
	m.w32(0x1000 + 100, mode)
	m.wf(0x1000 + 0x68, 0.5)
	m.wf(0x1000 + 0x18, 3.0)
	return BoutCamera.new(m, 0x1000)


func _eye_floor() -> void:
	var c := _level_cam(1)
	c._base()
	check(c.m.f32(0x1014) == 0.0 and c.m.f32(0x1040) == 0.0, "mode 1: no floor (eye y %f)" % c.m.f32(0x1014))
	c = _level_cam(2)
	c._base()
	check(c.m.f32(0x1014) == 0.5 and c.m.f32(0x1040) > 0.0, "mode 2: the eye set on +0x68 (%f), the pitch re-aimed (eye above)" % c.m.f32(0x1014))
	c = _level_cam(3)
	var ys := []
	for n in 3:
		c._base()
		ys.append(c.m.f32(0x1014))
	check(is_equal_approx(ys[0], 0.025) and is_equal_approx(ys[1], 0.025 + 0.475 * 0.05) and c.m.f32(0x1040) > 0.0,
			"mode 3: the eye eases by 0.05 a frame toward the floor 0 + 0.5 (%s)" % [ys])
	c = _level_cam(3)
	var asked := []
	c.ground = func(x: float, z: float) -> float:
		asked.append(Vector2(x, z))
		return 1.5
	c._base()
	check(is_equal_approx(c.m.f32(0x1014), 0.1) and asked == [Vector2(0, 3)],
			"mode 3: the stage's floor under last frame's eye, plus +0x68 (%f, %s)" % [c.m.f32(0x1014), asked])
	c = _level_cam(3)
	c.ground = func(_x: float, _z: float) -> float: return -40.0
	c._base()
	check(is_equal_approx(c.m.f32(0x1014), 0.025), "mode 3: a floor below 0 counts as 0 (%f)" % c.m.f32(0x1014))


func _synthetic() -> void:
	var m := EeMem.new()
	_fighter(m, BoutCamera.P1, Vector3(-1.5, 0, 0), 0)
	_fighter(m, BoutCamera.P2, Vector3(1.5, 0, 0), 1)
	m.alloc(BoutCamera.g(0x399500), 0x100)
	m.alloc(BoutCamera.g(0x419d00), 0x140)
	m.wf(BoutCamera.g(BoutCamera.STEP), 1.0)
	m.alloc(0x100000, 0x400)
	var c := BoutCamera.new(m, 0x100000)
	c.reset()
	c.update()
	check(absf(c.r(0x50)) < 1e-5 and absf(c.r(0x58)) < 1e-5 and c.r(0x100) == c.r(0x50) and c.r(0x110) == c.r(0x60),
			"snap: target at the midpoint, smoothed = goal")
	check(c.r(0x60) >= 3.7649999 * 0.99 and c.r(0x60) <= 10.765, "snap: distance within its range (%f)" % c.r(0x60))
	for i in 300:
		c.update()
	var e := c.eye()
	var line := Vector3(3, 0, 0)
	var view := (c.target() - e).normalized()
	check(absf(view.dot(line.normalized())) < 0.1, "the follow looks across the fighters' line (%s)" % view)
	check(e.y > 0.765 and c.eye().distance_to(c.target()) > 3.0, "eye above the floor, behind the target (%s)" % e)


func _capture(path: String) -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var pairs := 0
	var worst := {}
	var bad := 0
	var steps_hist := {}
	for i in frames.size() - 1:
		var a: Dictionary = frames[i]
		var b: Dictionary = frames[i + 1]
		if not a.ok or not b.ok or int(b.c) != int(a.c) + 1:
			continue
		if int(a.c) < ROUND_START:
			continue                    # the round start: the director re-activates the camera between the counters [L]
		var k := _game_sub(a)
		if k < 0 or _game_sub(b) != k:
			continue
		var at := int(a.subs[k])
		var want := _hex(b.sub[str(k)])
		var start := _hex(a.sub[str(k)])
		if start.slice(0x40, 0x130) == want.slice(0x40, 0x130):
			continue                    # no camera update between the two counters (it ticks out of phase)
		# 1 or 2 updates lie between two counters (as for the stage, stage-geometry.md 3.2): one, else two
		var cam: BoutCamera = null
		for n in [1, 2]:
			var m := EeMem.new()
			m.add(at, start)
			_load_world(m, b)
			cam = BoutCamera.new(m, at)
			for j in n:
				cam.update()
			if _close(cam, want):
				steps_hist[n] = int(steps_hist.get(n, 0)) + 1
				break
		pairs += 1
		var off := false
		for o in FIELDS:
			var gv := want.decode_float(o)
			var pv := cam.r(o)
			var err := absf(gv - pv)
			if o in [0x44, 0x124]:
				err = absf(BoutCamera.wrap_turn(gv - pv))
			worst[o] = maxf(float(worst.get(o, 0.0)), err)
			if err > TOL * maxf(1.0, absf(gv)):
				off = true
		if off:
			bad += 1
			if bad <= 5:
				var msg := []
				for o in FIELDS:
					if absf(want.decode_float(o) - cam.r(o)) > TOL:
						msg.append("%x: game %.5f port %.5f" % [o, want.decode_float(o), cam.r(o)])
				print("  counter %d: %s" % [int(b.c), ", ".join(msg)])
	var w2 := []
	for o in FIELDS:
		w2.append("%x %.6f" % [o, float(worst.get(o, 0.0))])
	print("camera capture: %d pairs (updates %s), %d off; worst per field: %s" % [pairs, steps_hist, bad, ", ".join(w2)])
	check(pairs > 0, "the capture has GameCamera pairs")
	check(bad * 20 <= pairs, "at most 5 %% of the steps off (%d of %d)" % [bad, pairs])
	# FUN_00133090: the eye from each captured state (the blend writes +0x10 later in the frame: some reads see the last one)
	var eyes := 0
	var eyes_ok := 0
	for r in frames:
		var k := _game_sub(r)
		if k < 0 or not r.ok:
			continue
		var b := _hex(r.sub[str(k)])
		var m := EeMem.new()
		m.add(int(r.subs[k]), b)
		var e := BoutCamera.new(m, int(r.subs[k])).eye()
		eyes += 1
		if e.distance_to(Vector3(b.decode_float(0x10), b.decode_float(0x14), b.decode_float(0x18))) < 1e-4:
			eyes_ok += 1
	print("eye from the state: %d of %d frames within 0.1 mm" % [eyes_ok, eyes])
	check(eyes_ok * 10 >= eyes * 9, "the eye formula gives the game's eye (%d of %d)" % [eyes_ok, eyes])


static func _close(cam: BoutCamera, want: PackedByteArray) -> bool:
	for o in FIELDS:
		var gv := want.decode_float(o)
		var err := absf(BoutCamera.wrap_turn(gv - cam.r(o))) if o in [0x44, 0x124] else absf(gv - cam.r(o))
		if err > TOL * maxf(1.0, absf(gv)):
			return false
	return true


static func _hex(s: String) -> PackedByteArray:
	return s.hex_decode()


static func _game_sub(r: Dictionary) -> int:
	for k in r.sub:
		var b: PackedByteArray = (r.sub[k] as String).hex_decode()
		if b.decode_u32(0) == 0x4b3dc8 - 0x600 and b.size() > 0x300 and b.decode_float(0x8c) > 0.0:
			return int(k)
	return -1


## The fighters (B03 addresses) and the globals (A10 - 0x600) of a captured frame.
static func _load_world(m: EeMem, r: Dictionary) -> void:
	for side in 2:
		var f: int = [BoutCamera.P1, BoutCamera.P2][side]
		var fb: Dictionary = r.f[side]
		for key in F_BLOCKS:
			if fb.has(key):
				m.add(f + int(F_BLOCKS[key]), (fb[key] as String).hex_decode())
		m.alloc(f + 0x22c0, 8)                          # the side bytes (not captured): P1 0, P2 1
		m.w8(f + 0x22c0, side)
		if fb.has("arr"):
			var idx := (fb.fb90 as String).hex_decode().decode_s32(0)
			m.add(f + BoutCamera.F_ARRAYS + 0x4000 * idx, (fb.arr as String).hex_decode())
	for key in G_BLOCKS:
		if r.has(key):
			m.add(BoutCamera.g(int(G_BLOCKS[key])), (r[key] as String).hex_decode())
	m.add(BoutCamera.g(BoutCamera.VIEWS_ROOT - 0x10), (r.views as String).hex_decode())
	m.add(int(r.root_at), (r.root as String).hex_decode())
