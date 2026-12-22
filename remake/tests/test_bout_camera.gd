extends SceneTree
## Tests of remake/engine/bout_camera.gd (the GameCamera FUN_002291d8 + FUN_00132b20 + FUN_00133090).
##
##   godot --headless --path remake --script res://tests/test_bout_camera.gd
##
## Always: the eye modes of the base (+100 = 1 / 2 / 3: none, the height +0x68, the stage under the eye plus +0x68 eased by
## 0.05 a frame; regression: the K.O. replay's views sat at the target's height), the angle helpers, a snap (+0x228 = 1) puts the camera at the fighters' midpoint with the smoothed values equal to
## the goals, then the follow keeps the fighters' line side on.  With SC3_CAMERA_CAPTURE (tools/camera_capture.py --only-game):
## from each captured frame's camera object, fighters and globals one update must give the next frame's object (target, angles,
## distance, the smoothed values) and the eye the game's render context shows.  With SC3_TITLE_CAPTURE (tools/title_capture.py):
## `park` on the blocks the last bout left gives the camera of each captured title's dark frames, the left fighter by the ranking's
## last eye.

const TOL := 1e-4
const ROUND_START := 3                  # the first counters of a round (P1's counter restarts at 0)
const FRESH := 10                       # _capture: the camera started anew, + its updates since
const SET_UP := 21                      # _capture: one update on the fighters of the frame before: they are placed anew after the camera's step
const FIELDS := [0x40, 0x44, 0x48, 0x50, 0x54, 0x58, 0x60, 0x100, 0x104, 0x108, 0x110, 0x120, 0x124, 0x128, 0x1e0, 0x1e8, 0x234,
		0x238, 0x23c, 0x240, 0x270, 0x274, 0x2ac, 0x2b4, 0x2c0, 0x2c4, 0x2c8, 0x2d0, 0x2d4, 0x2d8, 0x2e0, 0x2e4]
const TITLE_BLOCKS := {"scale": 0x1540, "side": 0x22c0, "turn": 0x2390, "near": 0x3b30, "point": 0x3d60, "body": 0x4370}   # title_capture.SPANS
const TITLE_WORDS := [0x1544, 0x22c0, 0x3b30, 0x3d70, 0x3d74, 0x3d78, 0x4378, 0x4390, 0x4394, 0x43d4, 0x4450, 0x4454, 0x4458, 0x4490, 0x4498]
const TITLE_LATE := 4
const TITLE_TOL := 2e-5                 # metres, and of the unit direction
const F_BLOCKS := {"f0": 0x0, "f400": 0x400, "f1540": 0x1540, "f2300": 0x2300, "f3b30": 0x3b30, "f3d60": 0x3d60, "f4370": 0x4370,
		"fb90": 0xb90}
const G_BLOCKS := {"g3995": 0x399500, "g419d": 0x419d00, "g41a6": 0x41a640, "g425b": 0x425b50, "g425d": 0x425d80, "g4659": 0x465fd0, "g5239": 0x5239f0}

var failures := 0


func _init() -> void:
	_helpers()
	_synthetic()
	_follow_rates()
	_eye_floor()
	_park()
	var cap := OS.get_environment("SC3_CAMERA_CAPTURE")
	if cap != "":
		_capture(cap)
	else:
		print("capture test skipped (set SC3_CAMERA_CAPTURE)")
	var titles := OS.get_environment("SC3_TITLE_CAPTURE")
	if titles != "":
		for path in titles.split(","):
			_titles(JSON.parse_string(FileAccess.get_file_as_string(path)))
	else:
		print("title test skipped (set SC3_TITLE_CAPTURE)")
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


## The camera between the bouts (`park`): the eyes the game's views had in the dark frames of three titles (2026-12-22): since
## the boot (two zeroed fighters), P1 the left one, P2 the left one.
func _park() -> void:
	for t: Array in [[Vector3.ZERO, Vector3.ZERO, 0.0, 0.0, 0, Vector3(-2.9965, 1.2241, 0.0), Vector3(0.9988, -0.048, 0.0)],
			[Vector3(-1.9599, 0.2778, -0.0492), Vector3(1.36, 0.1362, 0.0), 0.8, 0.96, 0, Vector3(-0.3754, 1.3373, 5.0603), Vector3(0.015, -0.048, -0.999)],
			[Vector3(-0.7831, 1.0788, 0.1496), Vector3(1.36, 0.1362, 0.0), 0.8, 1.0, 1, Vector3(0.0124, 1.2707, -3.8793), Vector3(0.07, -0.048, 0.996)]]:
		var m := EeMem.new()
		for k in 2:
			var f: int = [BoutCamera.P1, BoutCamera.P2][k]
			_fighter(m, f, t[k], k)
			for i in 3:
				m.wf(f + 0x3d70 + 4 * i, t[2] if i == 1 else (t[k] as Vector3)[i])
			m.wf(f + 0x1544, t[3])
		m.alloc(BoutCamera.g(BoutCamera.ORDER_MODE), 4)
		m.alloc(0x1000, 0x300)
		var got := BoutCamera.park(m, 0x1000, GameFlow.TITLE_DIM, GameFlow.TITLE_FLOOR)
		check(got.points == [t[0], t[1]] and got.poses[0].size() == GameFlow.TITLE_DIM and got.poses[1].size() == GameFlow.TITLE_DIM, "park's points and frames")
		for at: Transform3D in [got.poses[t[4]][0], got.poses[t[4]][-1]]:
			check(at.origin.distance_to(t[5]) < 0.02 and (-at.basis.z).distance_to(t[6]) < 2e-3,
					"the views between the bouts: %s toward %s (the game %s %s)" % [at.origin, -at.basis.z, t[5], t[6]])
		if t[3] > 0.0:                                    # the side the views' last eye was on is kept
			check(BoutCamera.left_first(t[0], t[1], t[5]) == (t[4] == 0), "the left fighter from the views' eye")
		else:
			check(TitleView.dark_cameras({})[0].is_equal_approx(got.poses[0][0]), "the boot's camera is the one on two zeroed fighters")
	_park_reset()


## Regression (2026-12-22): `park` ran on the bout's status flags, matrix array index, pause and battle rules, which the match
## reset of the next scene's init (FUN_0019a4d8) clears: after a ring-out (flag 0x32, over the void) the title's camera would
## have swung round, after a hit in the air it would have stood lower.
func _park_reset() -> void:
	var near := [Vector3(-0.8, 3.0, 0.2), Vector3(1.4, 3.0, 0.0)]
	var close := [Vector3(0.0, 0.0, 0.0), Vector3(0.6, 0.0, 0.3)]     # nearer than 1 m the arrays' extents decide about the turn
	var far := [Vector3(-9.0, 0.0, 0.0), Vector3(9.0, 0.0, 0.0)]
	for t: Array in [["flag +0x2374", BoutCamera.P1 + 0x2374, 1, near], ["flag +0x2390", BoutCamera.P1 + 0x2390, 1, near],
			["flag +0x23a2", BoutCamera.P1 + 0x23a0, 1 << 16, near], ["the matrix array's index", BoutCamera.P1 + 0xb90, 1, close],
			["the pause", BoutCamera.g(BoutCamera.PAUSE), 1, near], ["the battle rules", BoutCamera.g(BattleRules.SLOT_MASKS), 1, far]]:
		var poses := []
		for left_over: int in [0, t[2]]:
			var m := EeMem.new()
			for k in 2:
				var f: int = [BoutCamera.P1, BoutCamera.P2][k]
				_fighter(m, f, t[3][k], k)
				m.wf(f + 0x3d70, t[3][k].x * 0.9)                   # the followed point off the body: the camera eases to it
				m.alloc(f + 0x5c00, 0x4000)
				for s in 23:                                        # the second array: high above the other fighter
					m.wf(f + 0x54d0 + 0x4000 + 0x30 + 0x40 * s + 4, 9.0)
			m.alloc(BoutCamera.g(BoutCamera.PAUSE), 4)
			m.alloc(BoutCamera.g(BoutCamera.ORDER_MODE), 4)
			m.alloc(BoutCamera.g(BattleRules.SLOT_MASKS), 4)
			m.alloc(BoutCamera.g(BattleRules.RULE_BITS), 8 * BattleRules.IDS)
			m.w32(BoutCamera.g(BattleRules.RULE_BITS) + 4 * BoutCamera.RULE_FAR2, 1)
			m.w32(t[1], left_over)
			m.alloc(0x1000, 0x300)
			poses.append(BoutCamera.park(m, 0x1000, GameFlow.TITLE_DIM, GameFlow.TITLE_FLOOR).poses[0])
		check(poses[0] == poses[1], "the camera between the bouts does not see %s" % t[0])
	# regression (2026-12-22): the ring-edge level the bout left pitched the camera from the first frame, not from the new
	# stage's; the game's pitch at the counters 17 and 30 (title_ring2.json, level 1)
	var m := EeMem.new()
	for k in 2:
		_fighter(m, [BoutCamera.P1, BoutCamera.P2][k], near[k], k)
	m.alloc(BoutCamera.g(BoutCamera.RING_READY), 1)
	m.alloc(BoutCamera.g(BoutCamera.RING_LEVEL), 8)
	m.w8(BoutCamera.g(BoutCamera.RING_READY), 1)
	m.w32(BoutCamera.g(BoutCamera.RING_LEVEL), 1)
	m.alloc(BoutCamera.g(BoutCamera.ORDER_MODE), 4)
	m.alloc(0x1000, 0x300)
	var tilt: Array = BoutCamera.park(m, 0x1000, GameFlow.TITLE_DIM, GameFlow.TITLE_FLOOR).poses[0].map(
			func(p: Transform3D) -> float: return -p.basis.z.y)
	check(is_equal_approx(tilt[0], tilt[GameFlow.TITLE_FLOOR - 1]) and absf(tilt[GameFlow.TITLE_FLOOR] - tilt[0] + 0.00306) < 1e-4
			and absf(tilt[29] - tilt[0] + 0.03635) < 3e-4, "the ring-edge level pitches the camera from the stage's frame on: %s" % [tilt])


static func _view_off(p: Transform3D, r: Dictionary) -> float:
	return maxf(p.origin.distance_to(Vector3(r.eye[0], r.eye[1], r.eye[2])), (-p.basis.z).distance_to(Vector3(r.dir[0], r.dir[1], r.dir[2])))


## Of a capture's blocks the words that BoutCamera reads in both fighters, but for the status flags, which the match reset clears.
static func _camera_words(blocks: Dictionary) -> Array:
	var out := []
	for k in 2:
		for n: String in TITLE_BLOCKS:
			var raw := Marshalls.base64_to_raw(blocks["%d%s" % [k, n]])
			for o: int in TITLE_WORDS:
				if o >= TITLE_BLOCKS[n] and o < TITLE_BLOCKS[n] + raw.size():
					out.append(raw.decode_u32(o - TITLE_BLOCKS[n]))
	return out


## The views' eye at the first frame after a captured ranking: its panorama's next frame in the world; of a capture without the
## ranking's stage the context's last eye (none of its stages moves).
static func _ranking_eye(r: Variant) -> Vector3:
	if r is Array:
		return Vector3(r[0], r[1], r[2])
	var f := GameFlow.new()
	f.scene = GameFlow.RANKING
	f.stage_word = int(r.stage)
	f.page = int(r.page)
	var v := TitleView.new("", f.ranking_stage())
	var eye := Vector3(r.eye[0], r.eye[1], r.eye[2])
	if v.play_panorama():
		for _i in f.ranking_frames() + 1:
			v._camera_step()
		eye = v.track_eye()
	v.free()
	return eye


## Every captured title: after the boot (no bout yet), after a bout, on blocks written into the game's memory.
func _titles(titles: Array) -> void:
	check(not titles.is_empty(), "titles captured")
	for i in titles.size():
		var t: Dictionary = titles[i]
		var at := "title %d" % (i + 1)
		check(not (t.frames as Array).is_empty(), "%s: dark frames" % at)
		check(t.bout == null or _camera_words(t.bout) == _camera_words(t.blocks), "%s: no scene after the bout writes the words the camera reads" % at)
		var m := EeMem.new()
		for k in 2:
			var f: int = [BoutCamera.P1, BoutCamera.P2][k]
			m.alloc(f, 0x5c00)
			m.w16(f + 0x412, -1)                              # (not captured; -1 in every state of the ranking and the title)
			for n: String in TITLE_BLOCKS:
				var raw := Marshalls.base64_to_raw(t.blocks["%d%s" % [k, n]])
				for o in range(0, raw.size(), 4):
					m.w32(f + TITLE_BLOCKS[n] + o, raw.decode_u32(o))
		m.alloc(0x1000, 0x300)
		var ring: Array = t.get("ring", [0, 0])
		m.alloc(BoutCamera.g(BoutCamera.RING_READY), 1)
		m.alloc(BoutCamera.g(BoutCamera.RING_LEVEL), 8)
		for k in 2:
			m.w32(BoutCamera.g(BoutCamera.RING_LEVEL) + 4 * k, int(ring[k]))
		m.alloc(BoutCamera.g(BoutCamera.ORDER_MODE), 4)
		var parked := BoutCamera.park(m, 0x1000, GameFlow.TITLE_DIM, GameFlow.TITLE_FLOOR)
		var off := [0.0, 0.0]
		var late := [0, 0]
		for left in 2:
			for r: Dictionary in t.frames:
				# the render context shows the views a frame late; the counter and the context may be read a frame apart
				var o := _view_off(parked.poses[left][int(r.count) - 1], r)
				var beside := [int(r.count) - 2, mini(int(r.count), GameFlow.TITLE_DIM - 1)]
				if o >= TITLE_TOL and beside.any(func(k: int) -> bool: return _view_off(parked.poses[left][k], r) < TITLE_TOL):
					late[left] += 1
				else:
					off[left] = maxf(off[left], o)
		var side := 0 if off[0] <= off[1] else 1
		if t.ranking != null and not t.written:                # (the logos' views had taken a side on the bout's blocks before the write)
			parked.eye = _ranking_eye(t.ranking)
			side = 0 if BoutCamera.left_first(parked.points[0], parked.points[1], parked.eye) else 1
		check(late[side] <= TITLE_LATE, "%s: %d frames whose counter and view were read apart" % [at, late[side]])
		print("  %s (%s, ring-edge level %d): %d frames, %d read apart, off by %.7f" % [at, "blocks written" if t.written else "after a bout" if t.bout != null else "after the boot", int(ring[0]),
				(t.frames as Array).size(), late[side], off[side]])
		check(off[side] < TITLE_TOL, "%s: the parked camera (off by %f, the other side %f)" % [at, off[side], off[1 - side]])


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


## Regression (2026-12-22): Bout.tick_counters left out the counter of every 16th VSync (0x3995a0), whose low byte 0 stands for
## fighters that move: the camera's follow rates +0x2e0 / +0x2e4 stayed at 1 beside two fighters standing still, where the game
## lets them fall by 0.0765 a frame to 0.
func _follow_rates() -> void:
	var b := Bout.new()
	var m := b.m
	_fighter(m, BoutCamera.P1, Vector3(-1.5, 0, 0), 0)
	_fighter(m, BoutCamera.P2, Vector3(1.5, 0, 0), 1)
	for f: int in [BoutCamera.P1, BoutCamera.P2]:
		m.w16(f + 0x412, -1)
		m.w16(f + 10, 0)
	m.alloc(0x1000, 0x300)
	var c := BoutCamera.new(m, 0x1000)
	c.reset()
	var rates := []
	for i in 40:
		b.tick_counters()
		c.update()
		rates.append(c.r(0x2e0))
	check(m.u32(BoutCamera.g(BoutCamera.COUNT_16)) == 40 >> 4, "the counter of every 16th VSync runs (%d)" % m.u32(BoutCamera.g(BoutCamera.COUNT_16)))
	check(rates[14] == 1.0 and absf(rates[15] - (1.0 - 0.0765)) < 1e-6 and rates[30] == 0.0 and rates[39] == 0.0,
			"beside standing fighters the follow rates fall to 0 (%s)" % [rates])
	b.dispose()


func _capture(path: String) -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var pairs := 0
	var worst := {}
	var bad := 0
	var steps_hist := {}
	var torn := 0
	for i in frames.size() - 1:
		var a: Dictionary = frames[i]
		var b: Dictionary = frames[i + 1]
		if not a.ok or not b.ok:
			continue
		if a.has("v"):                  # captured on the VSync count: the frames before a round's first counter too
			if int(b.v) - int(a.v) > 2:
				continue
		elif int(b.c) != int(a.c) + 1 or int(a.c) < ROUND_START:
			continue                    # P1's counter stands at 0 for the 24 frames of a round's set-up
		var k := _game_sub(a)
		if k < 0 or _game_sub(b) != k:
			continue
		var at := int(a.subs[k])
		var want := _hex(b.sub[str(k)])
		var start := _hex(a.sub[str(k)])
		if _torn(want) or _torn(start):
			torn += 1
			continue
		if start.slice(0x40, 0x130) == want.slice(0x40, 0x130):
			continue                    # no camera update between the two counters (it ticks out of phase)
		# 1 or 2 updates lie between two counters (as for the stage, stage-geometry.md 3.2): one, else two, else the director's
		# start of the camera (a round's set-up) with one update or none yet
		var cam: BoutCamera = null              # the first try, one update, unless another one fits
		for n: int in [1, 2, FRESH, FRESH + 1, SET_UP]:
			var m := EeMem.new()
			m.add(at, start.duplicate())    # EeMem writes into the array it is given: two updates ran on after the one tried first
			_load_world(m, a if n in [2, SET_UP] else b, a)
			var t := BoutCamera.new(m, at)
			if n in [FRESH, FRESH + 1]:
				t.reset()
			for j in n % FRESH:
				if j > 0:                   # two updates: a was read before its own frame's, whose world it holds
					_load_world(m, b, a)
				t.update()
			if cam == null:
				cam = t
			if _close(t, want):
				cam = t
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
			if bad <= 12:
				var msg := []
				for o in FIELDS:
					if absf(want.decode_float(o) - cam.r(o)) > TOL:
						msg.append("%x: game %.5f port %.5f" % [o, want.decode_float(o), cam.r(o)])
				print("  counter %d, frame %d: %s" % [int(b.c), i + 1, ", ".join(msg)])
	var w2 := []
	for o in FIELDS:
		w2.append("%x %.6f" % [o, float(worst.get(o, 0.0))])
	print("camera capture: %d pairs (updates %s, %d torn left out), %d off; worst per field: %s" % [pairs, steps_hist, torn, bad, ", ".join(w2)])
	check(pairs > 0, "the capture has GameCamera pairs")
	check(bad == 0, "every step equals the game's (%d of %d off)" % [bad, pairs])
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


## A camera read in the middle of its update: the angles, target and distance (+0x40 .. +0x60) are not the smoothed values
## (+0x100 .. +0x128) they are copied from (the course +0x44 folded into one turn, the smoothed one counts the turns on); a
## camera just started has none yet.
static func _torn(b: PackedByteArray) -> bool:
	if b.slice(0x100, 0x12c).count(0) == 0x2c:
		return false
	return b.slice(0x50, 0x5c) != b.slice(0x100, 0x10c) or b.slice(0x60, 0x64) != b.slice(0x110, 0x114) \
			or b.slice(0x40, 0x44) != b.slice(0x120, 0x124) or b.slice(0x48, 0x4c) != b.slice(0x128, 0x12c) \
			or absf(BoutCamera.wrap_turn(b.decode_float(0x44) - b.decode_float(0x124))) > 1e-6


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
		if b.decode_u32(0) == 0x4b3dc8 - 0x600 and b.size() > 0x300:
			return int(k)
	return -1


## The fighters (B03 addresses) and the globals (A10 - 0x600) of the captured frame `r`; the view, whose eye orders the
## fighters, as the frame `before` left it.
static func _load_world(m: EeMem, r: Dictionary, before: Dictionary) -> void:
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
	m.add(BoutCamera.g(BoutCamera.VIEWS_ROOT - 0x10), (before.views as String).hex_decode())
	m.add(int(before.root_at), (before.root as String).hex_decode())
