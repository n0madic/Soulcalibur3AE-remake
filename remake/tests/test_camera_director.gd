extends SceneTree
## Tests of remake/engine/camera_director.gd (the director's showcase FUN_0021c868 / FUN_0021d148, follow FUN_0021b138 and record
## camera FUN_0021bc68 on the AttentionCamera base).
##
##   godot --headless --path remake --script res://tests/test_camera_director.gd
##
## Always: the helpers, the showcase's intro modes on a synthetic world.  With SC3_DIRECTOR_CAPTURE (tools/camera_capture.py
## --director --settle captures, comma-separated): from each captured frame the showcase slot, its camera, the follow slot and
## the record camera, stepped as STEPS says, must give the next frame's state; the steps where a new shot begins (the free
## mode's random draw, mode 7's start) are counted apart (the game's generators are not aligned).  The fighters' screen sides +0x22c7
## (MotionVM.screen_order, FUN_0022c5b0) too, on every frame of the phases 2 and 3, from the frame before's view eye.
## With SC3_REPLAY_CAPTURE (tools/camera_capture.py replay): the K.O. replay's views 1 and 5 (ThrowCamera.replay_start ..,
## docs/06 2 "The K.O. replay"): their first state and every step.

const TOL := 1e-4
const SHOWCASE_SLOT := 3
const FOLLOW_SLOT := 7
const SLOT_FIELDS := [0x0, 0x18, 0x1c, 0x20, 0x24, 0x28, 0x2c, 0x30, 0x34, 0x38]
## The updates between two samples a and b, by the frame whose fighters and globals each runs on: b's; a's and b's when a was
## read before its own frame's update; a's when both were.
const STEPS := ["b", "ab", "a"]
const FOLLOW_FIELDS := [0x20, 0x24, 0x28]
const CAM_FIELDS := [0x40, 0x44, 0x48, 0x50, 0x54, 0x58, 0x60, 0x100, 0x104, 0x108, 0x110, 0x120, 0x124, 0x128]
const INT_FIELDS := [0x0, 0x28, 0x2c]
const RECORD_SLOT := 5
## A camera's words the port does not keep: the vtable, the view index +0x130 (FUN_001340a8), the name +0x134 .. +0x143
## (FUN_001340f0) and the pointer +0x1cc.
const UNMODELLED_CAMERA_WORDS := [0x0, 0x130, 0x134, 0x138, 0x13c, 0x140, 0x1cc]
const F_BLOCKS := {"f0": 0x0, "f400": 0x400, "f1540": 0x1540, "f2300": 0x2300, "f3b30": 0x3b30, "f3d60": 0x3d60, "f4370": 0x4370,
		"fb90": 0xb90, "f22c0": 0x22c0}
const G_BLOCKS := {"g3995": 0x399500, "g419d": 0x419d00, "g5237": 0x5237b0, "g41b3": 0x41b310}
const REPLAY_BLOCKS := {"g41a6": 0x41a640, "g425b": 0x425b50, "g425d": 0x425d80, "g4659": 0x465fd0, "g5239": 0x5239f0}   # what a GameCamera reads too
const REPLAY_PHASE := 4
const REPLAY_FIELDS := {0: [0x10, 0x14, 0x18], ThrowCamera.STILL_VIEW: [0x10, 0x14, 0x18, 0x278, 0x27c, 0x284], ThrowCamera.REPLAY_VIEW: [0x10, 0x14, 0x18, 0x148, 0x180, 0x190, 0x1b0]}

var failures := 0
var mode7 := {requests = 0, requests_off = 0, starts = 0, starts_ok = 0, phases = {}}   # over all the captures
var victory_starts := 0


func _init() -> void:
	_helpers()
	_synthetic()
	var cap := OS.get_environment("SC3_DIRECTOR_CAPTURE")
	if cap != "":
		for path in cap.split(","):
			_capture(path)
			_screen_sides(path)
		check(mode7.phases.has(1) and mode7.phases.has(2) and mode7.starts >= 4 and mode7.starts_ok == mode7.starts,
				"mode 7's starts as the game's (%d of %d)" % [mode7.starts_ok, mode7.starts])
		check(victory_starts > 0, "the captures have victory starts")
	else:
		print("capture test skipped (set SC3_DIRECTOR_CAPTURE)")
	if OS.get_environment("SC3_REPLAY_CAPTURE") != "":
		_replay_capture(JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("SC3_REPLAY_CAPTURE"))))
	else:
		print("replay test skipped (set SC3_REPLAY_CAPTURE)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _helpers() -> void:
	check(is_equal_approx(CameraDirector.fold(1.75), -0.25) and is_equal_approx(CameraDirector.fold(-1.75), 0.25)
			and is_equal_approx(CameraDirector.fold(0.25), 0.25), "fold: frac into [-0.5, 0.5] (FUN_001a4a40)")
	check(CameraDirector._soft(0.0) == 0.0 and absf(CameraDirector._soft(0.5) - pow(0.5, 0.9)) < 1e-6, "soft: x^0.9")
	var sc := CameraDirector._sincos(0.25)
	check(absf(sc.x - 1.0) < 1e-6 and absf(sc.y) < 1e-6, "sincos in turns (%s)" % sc)


## A world with P1 at (-1, 0, 0), P2 at (1, 0, 0), one views root with sub-camera 3 and the showcase slot.
func _world() -> Array:
	var m := EeMem.new()
	for side in 2:
		var fi: int = [BoutCamera.P1, BoutCamera.P2][side]
		m.alloc(fi, 0x5c00)
		m.wf(fi + BoutCamera.F_BODY, -1.0 if side == 0 else 1.0)
		m.wf(fi + CameraDirector.F_YAW, 0.25 if side == 0 else -0.25)
		m.w32(fi + CameraDirector.F_OBJ, 0x180000 + 0x1000 * side)
		m.alloc(0x180000 + 0x1000 * side, 0x200)
		m.wf(0x180000 + 0x1000 * side + 0x174, 1.5)
		m.wf(0x180000 + 0x1000 * side + 0x74, 1.1)
	m.alloc(BoutCamera.g(0x419d00), 0x140)
	m.alloc(BoutCamera.g(0x5237b0), 0x10)
	m.alloc(BoutCamera.g(CameraDirector.VIEWS), 0x80)
	m.w32(BoutCamera.g(CameraDirector.VIEWS) + 0x10, 0x100000)
	m.alloc(0x100000, 0x200)
	m.alloc(0x110000, 0x400)
	m.w32(0x100000 + 0xf8 + 4 * CameraDirector.SHOWCASE_VIEW, 0x110000)
	m.alloc(BoutCamera.g(CameraDirector.SLOTS), 0x1d90)
	var o := CameraDirector.slot(SHOWCASE_SLOT)
	m.w32(o + 0x10, 1)
	m.w32(o + 0x2c, 0)
	m.w32(o + 0x28, 1000)                           # the free mode's frame limit (else it draws at once)
	var cam := 0x110000
	m.wf(cam + 0x78, 1.0)
	m.wf(cam + 0x7c, 1.0)
	m.wf(cam + 0x60, 4.0)
	m.wf(cam + 0x1a8, 0.5)
	m.wf(cam + 0x1ac, 250.0)
	m.wf(cam + 0x178, -0.25)
	m.wf(cam + 0x17c, 0.25)
	return [m, o, cam]


func _synthetic() -> void:
	var wv := _world()
	var m: EeMem = wv[0]
	var o: int = wv[1]
	var cam: int = wv[2]
	var d := CameraDirector.new(m)
	m.w32(BoutCamera.g(CameraDirector.REQUEST), 3)
	d.showcase(o)
	check(m.s32(o + 0x2c) == 3 and m.s32(o + 0x28) == 0x3c, "request 3: P1's close-up for 60 frames")
	check(is_equal_approx(m.f32(o + 0x1c), CameraDirector.fold(0.25 - 2.0 * 60.0 / 360.0)),
			"close-up: the yaw goal sweeps from P1's facing (%f)" % m.f32(o + 0x1c))
	m.w32(BoutCamera.g(CameraDirector.REQUEST), -1)
	for i in 400:
		d.showcase(o)
		d.camera_step(cam)
	check(m.s32(o + 0x2c) in [0, 1, 2], "request -1: the free modes (%d)" % m.s32(o + 0x2c))
	var t := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
	check(absf(t.y - CameraDirector.LOOK_HEIGHT) < 0.01 and absf(t.x) <= 1.0 + 1e-3, "free: the target near a fighter (%s)" % t)
	var dist := m.f32(cam + 0x60)
	check(dist >= 4.9 and dist <= 7.1, "free: the distance goal 5 .. 7 (%f)" % dist)
	# The end of FUN_0021c868: the fighters drawn or hidden by their distance to the root's eye (regression: never hidden)
	m.alloc(MotionVM.g(MotionVM.G_PHASE), 4)
	for e: Array in [[2, -1.0, 0.89, 0, 1], [2, -1.0, 0.91, 1, 1], [2, 1.0, -0.5, 1, 0], [5, 9.0, 0.0, 1, 0]]:
		m.w32(MotionVM.g(MotionVM.G_PHASE), int(e[0]))
		m.wf(0x100000 + 0x10, float(e[1]))
		m.wf(0x100000 + 0x18, float(e[2]))
		d.showcase(o)
		var words := [m.s32(BoutCamera.P1 + RoundFlow.F_SHOWN), m.s32(BoutCamera.P2 + RoundFlow.F_SHOWN)]
		check(words == [e[3], e[4]] and m.s32(BoutCamera.P1 + RoundFlow.F_WEAPON_SHOWN) == int(e[3]),
				"phase %d, the eye at (%.2f, %.2f): drawn %s" % [e[0], e[1], e[2], words])
	m.w16(BoutCamera.P1 + CameraDirector.F_MOTION, CameraDirector.NO_WEAPON_ID)
	m.w32(BoutCamera.P1 + RoundFlow.F_WEAPON_SHOWN, 0)
	d.showcase(o)
	check(m.s32(BoutCamera.P1 + RoundFlow.F_SHOWN) == 1 and m.s32(BoutCamera.P1 + RoundFlow.F_WEAPON_SHOWN) == 0,
			"Olcadan in phase 5 keeps his weapon word")
	m.w16(BoutCamera.P1 + CameraDirector.F_MOTION, 0)
	m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	# A free mode whose frame limit runs out in the frame a request arrives draws a new free mode first (FUN_0021c868 takes the
	# request, then the expired counter overrides it for that frame); the request is taken on the next frame.
	m.w32(o + 0x28, 3)
	m.w32(o, 3)
	m.w32(BoutCamera.g(CameraDirector.REQUEST), 7)
	d.showcase(o)
	check(m.s32(o + 0x2c) in [0, 1, 2], "request 7 in the frame the free limit runs out: a free mode is drawn first (%d)" % m.s32(o + 0x2c))
	d.showcase(o)
	check(m.s32(o + 0x2c) == 7, "and the request is taken on the next frame (%d)" % m.s32(o + 0x2c))
	m.w32(BoutCamera.g(CameraDirector.REQUEST), -1)
	d.showcase(o)
	# the random free mode left the counter anywhere in its limit, so start the slow turn with the counter far from it
	m.w32(o, 0)
	m.w32(o + 0x28, 1000)
	m.w32(BoutCamera.g(CameraDirector.REQUEST), 7)
	var y0 := m.f32(o + 0x1c)
	d.showcase(o)
	d.showcase(o)
	check(m.s32(o + 0x2c) == 7 and is_equal_approx(m.f32(o + 0x1c), CameraDirector.fold(0.5) + 2.0 * CameraDirector.SPIN)
			and y0 != m.f32(o + 0x1c), "request 7: P1's slow turn (%f)" % m.f32(o + 0x1c))


## The computer's fighters keep +0x22c7 = FUN_0022c5b0(opponent, self) as they read their pads (the phases 2 and 3), off the
## view the frame before left (the views root's eye +0x10).
func _screen_sides(path: String) -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not frames[0].f[0].has("f22c0"):                    # an older capture without the byte
		print("screen sides skipped (no +0x22c7 in this capture)")
		return
	var vm := MotionVM.new()
	var at := [MotionVM.P1, MotionVM.P2]
	for f in at:
		vm.m.alloc(f, MotionVM.FIGHTER_SIZE)
	var checked := 0
	var off := 0
	for i in range(1, frames.size()):
		var a: Dictionary = frames[i - 1]
		var b: Dictionary = frames[i]
		var phase := (b.g419d as String).hex_decode().decode_s32(0x28)
		if not a.ok or not b.ok or int(b.c) != int(a.c) + 1 or not phase in [2, 3]:
			continue
		var root := (a.root as String).hex_decode()
		var eye := Vector3(root.decode_float(0x10), root.decode_float(0x14), root.decode_float(0x18))
		vm.view_eye = func() -> Vector3: return eye
		for k in 2:
			var pos := (a.f[k].f4370 as String).hex_decode()
			vm.m.wf(at[k] + 0x4450, pos.decode_float(0x4450 - 0x4370))
			vm.m.wf(at[k] + 0x4458, pos.decode_float(0x4458 - 0x4370))
		for k in 2:
			checked += 1
			var side := vm.screen_order(at[1 - k], at[k])
			if side != (b.f[k].f22c0 as String).hex_decode().decode_u8(7):
				off += 1
				print("  screen side of P%d at frame %d: the game not %d" % [k + 1, i, side])
	print("screen sides: %d of %d off" % [off, checked])
	check(checked > 1000 and off == 0, "the screen sides equal the game's")


## Frame a's state after one `step` on each of the worlds `steps` names ("a" / "b").
static func _stepped(a: Dictionary, b: Dictionary, steps: String, step: Callable) -> EeMem:
	var worlds := {a = a, b = b}
	var m := _memory(a, worlds[steps[0]])
	var d := CameraDirector.new(m)
	for i in steps.length():
		if i > 0:
			_add_world(m, worlds[steps[i]])
		step.call(d)
	return m


func _capture(path: String) -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var stats := {pairs = 0, ok = 0, random = 0, bad = 0, follow = 0, follow_ok = 0, drawn_off = 0, hidden = 0}
	var orders := {}
	var modes := {}
	for i in frames.size() - 1:
		var a: Dictionary = frames[i]
		var b: Dictionary = frames[i + 1]
		if not a.ok or not b.ok or int(b.c) != int(a.c) + 1 or a.dir != b.dir:
			continue
		var sa := (a.slots as String).hex_decode()
		var sb := (b.slots as String).hex_decode()
		if sa.decode_s32(4 * SHOWCASE_SLOT) != 6 or sb.decode_s32(4 * SHOWCASE_SLOT) != 6:
			continue
		var cam := int(a.subs[CameraDirector.SHOWCASE_VIEW])
		if int(b.subs[CameraDirector.SHOWCASE_VIEW]) != cam:
			continue
		var want_cam := (b.sub[str(CameraDirector.SHOWCASE_VIEW)] as String).hex_decode()
		var start_cam := (a.sub[str(CameraDirector.SHOWCASE_VIEW)] as String).hex_decode()
		var so := SHOWCASE_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ
		if start_cam.slice(0x40, 0x130) == want_cam.slice(0x40, 0x130) and sa.slice(so, so + 0x40) == sb.slice(so, so + 0x40):
			continue                                    # no tick between the two counters
		stats.pairs += 1
		var hit := ""
		var best := {}
		var drawn := []                                 # the step's draw words (FUN_001e1c28): fighter -> [body, weapon]
		for steps: String in STEPS:
			var m := _stepped(a, b, steps, func(d: CameraDirector) -> void:
				d.show = func(f: int, on: bool, weapon := -1) -> void:
					drawn.append([f, int(on), int(on) if weapon == -1 else weapon])
				d.showcase(CameraDirector.slot(SHOWCASE_SLOT))
				d.camera_step(cam))
			var errs := _errors(m, cam, sb, so, want_cam)
			if OS.get_environment("SC3_DIRECTOR_VERBOSE") != "" and stats.pairs < 4:
				print("  %d on %s: %s" % [int(b.c), steps, errs])
			if errs.is_empty():
				hit = steps
				break
			if best.is_empty() or errs.size() < best.size():
				best = errs
		var mode := sb.decode_s32(so + 0x2c)
		if hit != "":
			for e: Array in drawn.slice(-2):
				var words := (b.f[0 if int(e[0]) == BoutCamera.P1 else 1].f2300 as String).hex_decode()
				stats.hidden += int(int(e[1]) == 0)
				if words.decode_s32(0x34) != int(e[1]) or words.decode_s32(0x38) != int(e[2]):
					stats.drawn_off += 1
					print("  counter %d: the draw words of %x game %d %d, port %d %d" % [int(b.c), e[0], words.decode_s32(0x34),
							words.decode_s32(0x38), e[1], e[2]])
			stats.ok += 1
			orders[hit] = int(orders.get(hit, 0)) + 1
			modes[mode] = int(modes.get(mode, 0)) + 1
		elif mode < 5 and (sb.decode_s32(so) < sa.decode_s32(so) or sb.decode_s32(so + 0x28) != sa.decode_s32(so + 0x28)):
			stats.random += 1                           # a new shot: the free mode's random draw (counter reset, a new limit), mode 7's start
		else:
			stats.bad += 1
			if stats.bad <= 8:
				print("  counter %d mode %d: %s" % [int(b.c), mode, ", ".join(best.keys().map(func(k): return "%s %s" % [k, best[k]]))])
		# the follow slot (type 5, sub-camera 7): its own state only (the camera has no weight in the attract)
		var fo := FOLLOW_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ
		if sa.decode_s32(4 * FOLLOW_SLOT) == 5 and sa.slice(fo, fo + 0x30) != sb.slice(fo, fo + 0x30):
			stats.follow += 1
			for steps: String in STEPS:
				var m2 := _stepped(a, b, steps, func(d: CameraDirector) -> void: d.follow(CameraDirector.slot(FOLLOW_SLOT)))
				if FOLLOW_FIELDS.all(func(k: int) -> bool:
						return absf(m2.f32(CameraDirector.slot(FOLLOW_SLOT) + k) - sb.decode_float(fo + k)) <= TOL):
					stats.follow_ok += 1
					break
	_record_capture(frames)
	_victory_capture(frames)
	_mode7_capture(frames)
	print("director capture: %s; orders %s; modes %s" % [stats, orders, modes])
	check(stats.pairs > 0, "the capture has showcase steps")
	check(stats.bad == 0, "every showcase step equals the game's (%d of %d off)" % [stats.bad, stats.pairs])
	check(stats.drawn_off == 0 and stats.hidden > 0, "the fighters' draw words (FUN_001e1c28) as the game's (%d off, %d hidden)"
			% [stats.drawn_off, stats.hidden])
	check(stats.follow_ok == stats.follow, "the follow slot (%d of %d)" % [stats.follow_ok, stats.follow])


## Director mode 7 in the attract bouts (ThrowCamera.showcase_start, AttractDirector.REQUESTS): the request word follows the
## schedule (the latest entry of the phase at or before its frame, else the earlier phase's); each start the capture holds
## (the showcase's counter back to 0 or 1 in phase 1 / 2) is rebuilt from the last clean sample before it: at counter 0 the slot
## (its random goals in FUN_0021c268's ranges) and sub-camera 3 (fresh, alone) as the game holds them, at counter 1 the first
## step from the game's goals.
func _mode7_capture(frames: Array) -> void:
	var so := SHOWCASE_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ
	var want_req := 0
	var known := false
	var stats := mode7
	for i in frames.size():
		var b: Dictionary = frames[i]
		if not b.ok:
			continue
		var g := (b.g419d as String).hex_decode()
		var ph := g.decode_s32(0x28)
		var t := g.decode_s32(0x2c)
		var sp := g.decode_s8(0x1c)
		if sp < 1 or sp > 2:
			continue
		for r: Array in AttractDirector.REQUESTS.get(ph, []):
			if t >= int(r[0]):
				want_req = int(r[1])
				known = true
		var req := (b.g5237 as String).hex_decode().decode_s32(CameraDirector.REQUEST & 0xf)
		if known and int(b.c) > 0:                      # on the reset frame (counter 0) the director's task may not have run yet
			stats.requests += 1
			if req != want_req:
				stats.requests_off += 1
				if stats.requests_off <= 3:
					print("  mode 7 request: phase %d frame %d game %d, schedule %d" % [ph, t, req, want_req])
		var sb := (b.slots as String).hex_decode()
		var n := sb.decode_s32(so)
		if i == 0 or (ph != 1 and ph != 2) or (b.dir as String).hex_decode().decode_u32(0) != 7 or n > 1 \
				or sb.decode_s32(4 * SHOWCASE_SLOT) != CameraDirector.SHOWCASE_TYPE or (n == 0 and sb.decode_s32(so + 0x2c) != 0):
			continue
		var j := i - 1                                  # the last clean sample before (the start's own frame reads torn)
		while j > 0 and not frames[j].ok:
			j -= 1
		var a: Dictionary = frames[j]
		var sa := (a.slots as String).hex_decode()
		if sa.slice(so, so + 0x40) == sb.slice(so, so + 0x40):
			continue                                    # the same start again: read before this frame's update
		if not a.ok or j < i - 2 or (sa.decode_s32(4 * SHOWCASE_SLOT) == CameraDirector.SHOWCASE_TYPE and sa.decode_s32(so) == n - 1):
			continue                                    # no new start between the two samples
		if t > 1:
			continue                                    # the running showcase's own next shot (the free mode's draw, a sub-mode's end)
		stats.starts += 1
		stats.phases[ph] = int(stats.phases.get(ph, 0)) + 1
		var m := _memory(a, b)
		var d := CameraDirector.new(m)
		var tc := ThrowCamera.new(d)
		var o := tc.showcase_start()
		var cam := d.view(CameraDirector.SHOWCASE_VIEW)
		var want_cam := (b.sub[str(CameraDirector.SHOWCASE_VIEW)] as String).hex_decode()
		var errs := {}
		if n == 0:
			for k in range(0, mini(want_cam.size(), CameraDirector.CAMERA_SIZE), 4):
				if k not in UNMODELLED_CAMERA_WORDS and m.u32(cam + k) != want_cam.decode_u32(k):
					errs["cam+%x" % k] = "%08x / %08x" % [want_cam.decode_u32(k), m.u32(cam + k)]
			for k in [0x0, 0x10, 0x28, 0x2c, 0x30, 0x34, 0x38]:
				if m.u32(o + k) != sb.decode_u32(so + k):
					errs["slot+%x" % k] = "%08x / %08x" % [sb.decode_u32(so + k), m.u32(o + k)]
			var goals := [sb.decode_float(so + 0x18), sb.decode_float(so + 0x1c), sb.decode_float(so + 0x20), sb.decode_float(so + 0x24)]
			if goals[0] < -0.0052 or goals[0] > 0.115 or absf(goals[1]) > 0.1 or goals[2] < 4.0 or goals[2] > 6.0 \
					or goals[3] < 0.005 or goals[3] > 0.055:
				errs["goals"] = str(goals)
		else:
			for k in [0x18, 0x1c, 0x20]:                # the game's draws; the rate becomes the free shots' at the first step
				m.wf(o + k, sb.decode_float(so + k))
			d.showcase(o)
			d.camera_step(cam)
			errs = _errors(m, cam, sb, so, want_cam)
		for k in 8:
			var sub: String = b.sub.get(str(k), "")
			if sub != "" and absf(tc.weight(k) - sub.hex_decode().decode_float(0x8c)) > TOL:
				errs["weight %d" % k] = "%f / %f" % [sub.hex_decode().decode_float(0x8c), tc.weight(k)]
		if errs.is_empty():
			stats.starts_ok += 1
		if OS.get_environment("SC3_DIRECTOR_VERBOSE") != "" or not errs.is_empty():
			print("  mode 7 start (frame %d, phase %d, counter %d): %s" % [i, ph, n, errs])
	print("mode 7 capture: %s" % stats)
	check(stats.requests > 1000 and stats.requests_off == 0, "the attract's showcase requests follow the schedule")


## The slot and camera fields that differ from the next frame (name -> "game / port").
func _errors(m: EeMem, cam: int, sb: PackedByteArray, so: int, want_cam: PackedByteArray) -> Dictionary:
	var out := {}
	var o := CameraDirector.slot(SHOWCASE_SLOT)
	for k in SLOT_FIELDS:
		if k in INT_FIELDS:
			if m.s32(o + k) != sb.decode_s32(so + k):
				out["slot+%x" % k] = "%d / %d" % [sb.decode_s32(so + k), m.s32(o + k)]
		elif _off(sb.decode_float(so + k), m.f32(o + k), k == 0x1c):
			out["slot+%x" % k] = "%.5f / %.5f" % [sb.decode_float(so + k), m.f32(o + k)]
	for k in CAM_FIELDS:
		if _off(want_cam.decode_float(k), m.f32(cam + k), k in [0x44, 0x124]):
			out["cam+%x" % k] = "%.5f / %.5f" % [want_cam.decode_float(k), m.f32(cam + k)]
	return out


static func _off(gv: float, pv: float, angle: bool) -> bool:
	var err := absf(BoutCamera.wrap_turn(gv - pv)) if angle else absf(gv - pv)
	return err > TOL * maxf(1.0, absf(gv))


## Frame a's director slots and cameras, frame b's world (fighters, globals).
static func _memory(a: Dictionary, b: Dictionary) -> EeMem:
	var m := EeMem.new()
	m.add(BoutCamera.g(CameraDirector.SLOTS), (a.slots as String).hex_decode())
	m.add(BoutCamera.g(CameraDirector.VIEWS), (a.views as String).hex_decode())
	m.add(int(a.root_at), (a.root as String).hex_decode())
	var keys: Array = a.sub.keys()
	keys.sort_custom(func(x, y): return int(a.subs[int(x)]) > int(a.subs[int(y)]))
	for k in keys:                                  # the sub-cameras lie 0x2f0 apart: each address in one region
		m.add_under(int(a.subs[int(k)]), (a.sub[k] as String).hex_decode())
	_add_world(m, b)
	for k in a.get("recs", {}):                     # the slots' records
		var at := (a.slots as String).hex_decode().decode_u32(int(k) * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ + 0x18)
		if not m.has(at, 0x40):
			m.add(at, (a.recs[k] as String).hex_decode())
	return m


## Frame b's world (the fighters' blocks, the globals) into m, replacing the regions of an earlier frame.
static func _add_world(m: EeMem, b: Dictionary) -> void:
	for side in 2:
		var f: int = [BoutCamera.P1, BoutCamera.P2][side]
		var fb: Dictionary = b.f[side]
		for key in F_BLOCKS:
			if fb.has(key):
				m.add(f + int(F_BLOCKS[key]), (fb[key] as String).hex_decode())
		if fb.has("arr"):
			var idx := (fb.fb90 as String).hex_decode().decode_s32(0)
			m.add(f + BoutCamera.F_ARRAYS + 0x4000 * idx, (fb.arr as String).hex_decode())
		if fb.has("obj"):
			m.alloc(f + CameraDirector.F_OBJ, 4)
			m.w32(f + CameraDirector.F_OBJ, int(fb.obj_at))
			m.add(int(fb.obj_at), (fb.obj as String).hex_decode())
	for key in G_BLOCKS:
		if b.has(key):
			m.add(BoutCamera.g(int(G_BLOCKS[key])), (b[key] as String).hex_decode())


## The record camera (type 8, slot 5, sub-camera 5; the victory mode 10): its slot then its camera, once or twice.
func _record_capture(frames: Array) -> void:
	var pairs := 0
	var good := 0
	for i in frames.size() - 1:
		var a: Dictionary = frames[i]
		var b: Dictionary = frames[i + 1]
		if not a.ok or not b.ok or int(b.c) != int(a.c) + 1:
			continue
		var sa := (a.slots as String).hex_decode()
		var sb := (b.slots as String).hex_decode()
		if sa.decode_s32(4 * RECORD_SLOT) != 8 or sb.decode_s32(4 * RECORD_SLOT) != 8 or not a.has("recs"):
			continue
		var so := RECORD_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ
		var cam := int(a.subs[CameraDirector.RECORD_VIEW])
		var want := (b.sub[str(CameraDirector.RECORD_VIEW)] as String).hex_decode()
		var start := (a.sub[str(CameraDirector.RECORD_VIEW)] as String).hex_decode()
		if sa.slice(so, so + 4) == sb.slice(so, so + 4) and start.slice(0x40, 0x130) == want.slice(0x40, 0x130):
			continue
		pairs += 1
		var best := {}
		for steps: String in STEPS:
			var m := _stepped(a, b, steps, func(d: CameraDirector) -> void:
				d.record_step(CameraDirector.slot(RECORD_SLOT))
				d.camera_step(cam))
			var errs := {}
			if m.s32(CameraDirector.slot(RECORD_SLOT)) != sb.decode_s32(so):
				errs["slot+0"] = "%d / %d" % [sb.decode_s32(so), m.s32(CameraDirector.slot(RECORD_SLOT))]
			for k in CAM_FIELDS:
				if _off(want.decode_float(k), m.f32(cam + k), k in [0x44, 0x124]):
					errs["cam+%x" % k] = "%.5f / %.5f" % [want.decode_float(k), m.f32(cam + k)]
			if errs.is_empty():
				good += 1
				best = {}
				break
			if best.is_empty() or errs.size() < best.size():
				best = errs
		if not best.is_empty() and pairs - good <= 6:
			print("  record counter %d: %s" % [int(b.c), best])
	print("record camera: %d of %d steps" % [good, pairs])
	if pairs > 0:
		check(good == pairs, "the record camera (%d of %d)" % [good, pairs])
	var recs := 0                                    # the victory camera's records (ThrowCamera.VICTORY_RECORDS, mode 10)
	var rec_bad := 0
	for a in frames:
		if not a.ok or not a.has("recs"):
			continue
		var sa := (a.slots as String).hex_decode()
		if sa.decode_s32(4 * RECORD_SLOT) != ThrowCamera.RECORD_TYPE:
			continue
		var so := RECORD_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ
		var id := sa.decode_s32(so + 0x20)
		var got := (a.recs[str(RECORD_SLOT)] as String).hex_decode()
		var ok := sa.decode_u32(so + 0x18) == BoutCamera.g(ThrowCamera.VICTORY_RECORDS_AT) + ThrowCamera.VICTORY_RECORD_SIZE * id
		for k in ThrowCamera.VICTORY_RECORD_SIZE / 4:
			ok = ok and got.decode_u32(4 * k) == int(ThrowCamera.VICTORY_RECORDS[id][k])
		recs += 1
		rec_bad += int(not ok)
	print("victory records: %d frames, %d differ" % [recs, rec_bad])
	check(rec_bad == 0, "the captured record is the table's at table + 0x34 id (%d of %d differ)" % [rec_bad, recs])


## The K.O. replay (phase 4): the views' first state on the captured winner (view 5's pitch, yaw and distance come from three
## draws: held to their ranges), then every step of view 5 under the captured pad and of view 1 on the played-back fighters.
func _replay_capture(frames: Array) -> void:
	var views := [0, ThrowCamera.STILL_VIEW, ThrowCamera.REPLAY_VIEW]
	var orders := {}                                  # the fighter on the left, by view 1
	var pairs := 0
	var good := 0
	var started := false
	var moved := {}                                   # pad speeds seen: turns, tilts, zooms
	var eased := 0
	for i in frames.size() - 1:
		var a: Dictionary = frames[i]
		var b: Dictionary = frames[i + 1]
		var ga := (a.g419d as String).hex_decode()
		var gb := (b.g419d as String).hex_decode()
		var t := gb.decode_s32(RoundFlow.G_PHASE_TIME - 0x419d00)
		if gb.decode_s32(RoundFlow.G_PHASE - 0x419d00) != REPLAY_PHASE or not b.ok or t < 1:   # (-1: before the set-up)
			continue
		var winner: int = [BoutCamera.P1, BoutCamera.P2][maxi(gb.decode_s8(RoundFlow.G_WINNER - 0x419d00), 0)]
		var side := 0 if winner == BoutCamera.P1 else 1
		var five := (b.sub[str(ThrowCamera.REPLAY_VIEW)] as String).hex_decode()
		var one := (b.sub[str(ThrowCamera.STILL_VIEW)] as String).hex_decode()
		if not started:
			started = true
			check(t <= 4, "the replay's first clean frame is its frame %d" % t)
			check(one.decode_s32(0x278) == side + 1 and one.decode_float(0x284) == 1.0, "view 1 on the winner's side (%d, %f)" % [
					one.decode_s32(0x278), one.decode_float(0x284)])
			check(five.decode_float(0x60) >= 2.79 and five.decode_float(0x60) <= 3.81, "view 5's distance r + 2.8 (%f)" % five.decode_float(0x60))
			check(five.decode_float(0x40) <= ThrowCamera.REPLAY_PITCH and five.decode_float(0x40) >= ThrowCamera.REPLAY_PITCH - ThrowCamera.REPLAY_PITCH_SPAN,
					"view 5's pitch 0.111 - 0.153 r (%f)" % five.decode_float(0x40))
		if not a.ok or ga.decode_s32(RoundFlow.G_PHASE - 0x419d00) != REPLAY_PHASE or int(b.v) != int(a.v) + 1 or t < 2:
			continue
		var was := (a.sub[str(ThrowCamera.REPLAY_VIEW)] as String).hex_decode().decode_float(0x8c)
		var weight := five.decode_float(0x8c)
		var to := [0.0, 1.0].map(func(goal: float) -> float:
			return StageAnim.fpu_add(was, StageAnim.chop(StageAnim.fpu_add(goal, -was) * EeMem.f(RoundFlow.REPLAY_EASE))))
		eased += int(weight in to)
		pairs += 1
		for k in [0x180, 0x190, 0x1b0]:
			moved[k] = moved.get(k, false) or five.decode_float(k) != 0.0
		orders[one.decode_u32(0x2e8)] = true
		var best := {}
		for steps: String in STEPS:
			var worlds := [b] if steps == "b" else [a, b] if steps == "ab" else [a]
			var m := _memory(a, worlds[0])
			for w: Dictionary in worlds:
				_add_world(m, w)
				for key in REPLAY_BLOCKS:
					m.add(BoutCamera.g(int(REPLAY_BLOCKS[key])), (w[key] as String).hex_decode())
				var tc := ThrowCamera.new(CameraDirector.new(m))
				var first := BoutCamera.new(m, tc.d.view(0))   # view 0 goes on unseen: view 1 takes its order of the fighters
				first.update()
				first.eye()
				tc.replay_frame(t, winner, winner, weight)
				tc.replay_step(tc.d.view(ThrowCamera.REPLAY_VIEW), m.u32(winner + 0x22d8))
				tc.still_step()
			var errs := {}
			for v: int in views:
				var want := (b.sub[str(v)] as String).hex_decode()
				if m.u32(int(a.subs[v]) + 0x2e8) != want.decode_u32(0x2e8):
					errs["view %d's order" % v] = "%x / %x" % [want.decode_u32(0x2e8), m.u32(int(a.subs[v]) + 0x2e8)]
				for k: int in CAM_FIELDS + REPLAY_FIELDS[v]:
					if _off(want.decode_float(k), m.f32(int(a.subs[v]) + k), k in [0x44, 0x124]):
						errs["view %d +%x" % [v, k]] = "%.5f / %.5f" % [want.decode_float(k), m.f32(int(a.subs[v]) + k)]
			if best.is_empty() or errs.size() < best.size():
				best = errs
			if errs.is_empty():
				good += 1
				best = {}
				break
		if not best.is_empty() and pairs - good <= 6:
			print("  replay frame %d: %s" % [t, best])
	print("K.O. replay: %d of %d steps, the weight eased on %d, the pad's speeds seen: %s" % [good, pairs, eased, moved])
	check(started and pairs > 100 and good == pairs, "the replay's cameras (%d of %d steps)" % [good, pairs])
	check(orders.size() == 2, "the fighters changed sides in the replay")
	check(eased == pairs, "the replay's weight eases by 0.15 a frame (%d of %d)" % [eased, pairs])
	check(not moved.values().has(false) and moved.size() == 3, "the pad turned, tilted and zoomed the camera")


## The victory camera's start (director mode 10, ThrowCamera.victory_start): from the last frame before the mode turns 10, the
## start on the captured fighter and record id must give the first frame of mode 10 (the read lands after phase 5's set-up,
## before the camera task's first step: slot +0 = 0, sub-camera 5 fresh), and two steps (the set-up frame's and the next one's,
## each on its own frame's world) the next frame.
func _victory_capture(frames: Array) -> void:
	var starts := 0
	var last := -1
	for i in frames.size() - 1:
		var b: Dictionary = frames[i]
		if not b.ok:
			continue
		var prev := last
		last = i
		if b.dir != "0a000000" or prev < i - 3 or prev < 0 or frames[prev].dir == "0a000000":
			continue                                    # no start, or no clean sample close to it
		var a: Dictionary = frames[prev]
		var nb: Dictionary = frames[i + 1]
		var sb := (b.slots as String).hex_decode()
		var so := RECORD_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ
		starts += 1
		var cam := int(b.subs[CameraDirector.RECORD_VIEW])
		var m := _memory(a, b)
		for at in [ThrowCamera.FADE_OVERRIDE, ThrowCamera.DIRECTOR_MODE]:
			m.alloc(BoutCamera.g(at), 4)
		var fader_ptr := BoutCamera.g(CameraDirector.SLOTS) + ThrowCamera.POINTERS + 4 * ThrowCamera.FADER_SLOT
		m.alloc(fader_ptr, 4)                         # the capture ends before the fader's pointer; its object is captured
		m.w32(fader_ptr, CameraDirector.slot(ThrowCamera.FADER_SLOT))
		var tc := ThrowCamera.new(CameraDirector.new(m))
		var o := tc.victory_start(cam - 0x400, sb.decode_u32(so + 0x1c), sb.decode_s32(so + 0x20))
		var errs := {}
		var fo := ThrowCamera.FADER_SLOT * CameraDirector.SLOT_STRIDE + CameraDirector.SLOT_OBJ + 0x7c
		if m.u32(CameraDirector.slot(ThrowCamera.FADER_SLOT) + 0x7c) != sb.decode_u32(fo):
			errs["fader+7c"] = "%d / %d" % [sb.decode_u32(fo), m.u32(CameraDirector.slot(ThrowCamera.FADER_SLOT) + 0x7c)]
		if m.u32(BoutCamera.g(ThrowCamera.DIRECTOR_MODE)) != (b.dir as String).hex_decode().decode_u32(0):
			errs["mode"] = m.u32(BoutCamera.g(ThrowCamera.DIRECTOR_MODE))
		if m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * RECORD_SLOT) != sb.decode_s32(4 * RECORD_SLOT):
			errs["type"] = m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * RECORD_SLOT)
		check(o == CameraDirector.slot(RECORD_SLOT), "victory start: slot 5's object")
		var stepped := sb.decode_s32(so)                # 1 when the sample was read after the frame's own step
		for k in stepped:
			tc.victory_step(o)
		for k in [0x0, 0x10, 0x18, 0x1c, 0x20]:
			if m.u32(o + k) != sb.decode_u32(so + k):
				errs["slot+%x" % k] = "%x / %x" % [sb.decode_u32(so + k), m.u32(o + k)]
		var want := (b.sub[str(CameraDirector.RECORD_VIEW)] as String).hex_decode()
		for k in (CAM_FIELDS if stepped > 0 else range(0, CameraDirector.CAMERA_SIZE, 4)):
			if k in UNMODELLED_CAMERA_WORDS:
				continue
			if _off(want.decode_float(k), m.f32(cam + k), k in [0x44, 0x124]) if stepped > 0 else m.u32(cam + k) != want.decode_u32(k):
				errs["cam+%x" % k] = "%08x / %08x" % [want.decode_u32(k), m.u32(cam + k)]
		for k in b.sub:
			var w := (b.sub[k] as String).hex_decode().decode_float(0x8c)
			if m.f32(int(b.subs[int(k)]) + 0x8c) != w:
				errs["weight %s" % k] = "%f / %f" % [w, m.f32(int(b.subs[int(k)]) + 0x8c)]
		if not errs.is_empty():
			print("  victory start at counter %d: %s" % [int(b.c), errs])
		check(errs.is_empty(), "victory start at counter %d equals the game's (%d fields off)" % [int(b.c), errs.size()])
		if not nb.ok or int(nb.c) != int(b.c) + 1:
			continue
		if stepped == 0:
			tc.victory_step(o)
		_add_world(m, nb)
		tc.victory_step(o)
		var nsb := (nb.slots as String).hex_decode()
		var nwant := (nb.sub[str(CameraDirector.RECORD_VIEW)] as String).hex_decode()
		var step_errs := {}
		if m.s32(o) != nsb.decode_s32(so):
			step_errs["slot+0"] = "%d / %d" % [nsb.decode_s32(so), m.s32(o)]
		for k in CAM_FIELDS:
			if _off(nwant.decode_float(k), m.f32(cam + k), k in [0x44, 0x124]):
				step_errs["cam+%x" % k] = "%.5f / %.5f" % [nwant.decode_float(k), m.f32(cam + k)]
		if not step_errs.is_empty():
			print("  victory steps at counter %d: %s" % [int(nb.c), step_errs])
		check(step_errs.is_empty(), "victory camera's first two steps at counter %d (%d fields off)" % [int(nb.c), step_errs.size()])
	print("victory starts: %d" % starts)
	victory_starts += starts
