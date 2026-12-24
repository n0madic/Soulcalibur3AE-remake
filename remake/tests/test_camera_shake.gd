extends SceneTree
## Tests of remake/engine/camera_shake.gd (the shake of the camera root that the scripts' commands 15 / 16 / 17 and 6022 / 6025
## start, FUN_00227580 .. FUN_002276e8, docs/05-rendering-audio-ui.md 3.2 "The shake").
##
##   godot --headless --path remake --script res://tests/test_camera_shake.gd
##
## The curves of `_curve` are the game's own words from `work/captures/shake_wall1.json`; that capture itself is held by
## test_motion_vm.gd (`tools/motion_capture.py --shake`: the commands and every word of the state, step by step).
## With SC3_SHAKE_CAPTURE=<tools/camera_capture.py json, comma-separated> (`camera_shake1.json`, `camera_shake2.json`) every update of
## the state and the root's words equal the game's bit for bit, the root's eye is the still blend and the render context's eye that
## blend moved by the shake (a sample read inside the second, still blend holds the first one's eye in the root: `inside`; one read
## before it, or in the frame a spark mesh starts in, holds it too: `between`).
## With SC3_SHAKE_EYES=<absolute path of work/captures/eye_mesh1.json> (`tools/camera_capture.py eyes`, a bout read without a pause)
## the root's eye at the end of every frame is the still one, but in the frames whose hit starts a spark mesh (contact code 3): there it
## is the drawn one.
## The viewer part needs the viewer assets (make import); skipped without.

const ROOT := 0x100000
const CAM := 0x110000
const ASSETS := "res://assets/"
const FILES := ["stage_0102.glb", "fighter_0158.glb", "motions_0656.glb"]
## The amplitudes (float bits) on every turn of [15, 20] (across, decay 0.5) and [16, 30] (up, 0.65), the last below the end.
const ACROSS_20 := [0x3c75c28f, 0xbbd5f24f, 0x3b3a4053, 0xbaa22422, 0x3a0d26ee, 0xb975c292]
const UP_30 := [0x3cb851eb, 0xbc5bd5f7, 0x3c0318f5, 0xbb9c5bab, 0x3b3a7c6c, 0xbade6b50, 0x3a84a359, 0xba1e320d, 0x39bcad71]
const EYE_TOL := 2e-4                     # m: the blend's own error against the game's eye
const UNTURNED := 3                       # updates of a new shake before its amplitudes can turn: a sample shows what was started
const HIDDEN_MAX := 3                     # starts between two samples of one capture
const BETWEEN_MAX := 1
const TORN_MAX := 1
const CTX_EYE := 0x30                     # the drawn view's eye in a capture's `ctx`
const CLOSE_MS := 300                     # the audio server drops a stopped playback only on its next mix (test_viewer.gd CLOSE_MS)
const BLEND_EYE := 0x130                  # the eye of the root's scratch camera, which each blend resets and fills before the root's own

var failures := 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	_library()
	_curve()
	_start_rules()
	_one_shake()
	_commands()
	_impact()
	_blend()
	_round_stop()
	for path in OS.get_environment("SC3_SHAKE_CAPTURE").split(",", false):
		_capture(path)
	for path in OS.get_environment("SC3_SHAKE_EYES").split(",", false):
		_eyes_capture(path)
	_viewer()
	# on the clock: a SceneTreeTimer counts frames' lengths, and the first one's is this whole function's
	var closing := Time.get_ticks_msec()
	while Time.get_ticks_msec() - closing < CLOSE_MS:
		await process_frame
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _memory() -> EeMem:
	var m := EeMem.new()
	m.alloc(ROOT, 0x320)
	m.w32(CameraShake.ready(m) + 0x10, ROOT)
	return m


static func _axis(m: EeMem, i: int) -> float:
	return m.f32(CameraShake.at() + CameraShake.CURRENT + 4 * i)


static func _root(m: EeMem) -> Vector3:
	return m.v3(ROOT + CameraBlend.SHAKE) if m.u32(ROOT + CameraBlend.SHAKE_ON) != 0 else Vector3.ZERO


## The game's own ln and exp stay near the real ones.
func _library() -> void:
	for x in [0.05, 0.3, 0.5, 0.65, 0.9, 1.0, 1.7]:
		check(absf(CameraShake.ee_ln(EeMem.f(x)) - log(x)) < 1e-6, "ln %f = %f" % [x, CameraShake.ee_ln(EeMem.f(x))])
	for x in [-3.6, -0.83177662, -0.5169, 0.0, 0.7]:
		check(absf(CameraShake.ee_exp(EeMem.f(x)) / exp(x) - 1.0) < 1e-5, "e ^ %f = %f" % [x, CameraShake.ee_exp(EeMem.f(x))])


## One shake from its command to its end: three quarters of the asked amplitude for two updates, a turn of the sign with decay ^ 1.2
## on every odd frame count, off below 0.0005 m.
func _curve() -> void:
	for c in [[15, 20, 0, ACROSS_20], [16, 30, 1, UP_30]]:
		for first in [1, 2]:                                # the start on an odd and on an even count
			var m := _memory()
			CameraShake.command(m, 0, c[0], PackedInt32Array([c[0], c[1]]))
			check(_axis(m, c[2]) == 0.0 and _root(m) == Vector3.ZERO, "nothing moves before the update")
			var want: Array = c[3]
			var seen := []
			var frames := 0
			var marks := []
			for k in 60:
				CameraShake.step(m, first + k)
				if m.u32(CameraShake.at() + CameraShake.ON) == 0:
					break
				frames += 1
				var bits := m.u32(CameraShake.at() + CameraShake.CURRENT + 4 * int(c[2]))
				if seen.is_empty() or seen[-1] != bits:
					seen.append(bits)
				if m.u32(ROOT + CameraShake.ROOT_FIRST) != 0:
					marks.append(k)
				check(m.u32(ROOT + CameraBlend.SHAKE + 4 * int(c[2])) == bits and m.u32(ROOT + CameraBlend.SHAKE_ON) == 1, "the root has it")
			check(seen == want.slice(0, want.size() - 1), "command %d %d: the game's amplitudes (%s)" % [c[0], c[1], seen.map(func(b): return "%x" % b)])
			check(m.u32(CameraShake.at() + CameraShake.CURRENT + 4 * int(c[2])) == want[-1], "... and its last word")
			check(frames == 2 * (want.size() - 2) + (2 if first == 1 else 3), "%d frames (from count %d)" % [frames, first])
			check(marks == [2], "the root's +0x314 on the third update alone (%s)" % [marks])
			check(m.u32(ROOT + CameraBlend.SHAKE_ON) == 0 and m.s32(CameraShake.at() + CameraShake.WRITTEN) == -1, "off at the end")


## What a start does by its amplitude, against a running shake of the same axis.
func _start_rules() -> void:
	var v := CameraShake.at()
	var m := _memory()
	CameraShake.start(m, 0, 0.1, 0.5)
	CameraShake.step(m, 2)
	check(is_equal_approx(_axis(m, 0), 0.075), "three quarters of the amplitude")
	CameraShake.start(m, 0, 0.07, 0.9)
	check(m.u32(v + CameraShake.FRESH) == 0 and m.f32(v + CameraShake.DECAY) == 0.5, "a weaker one is dropped, its decay too")
	CameraShake.start(m, 0, -100.0, 0.25)
	check(m.u32(v + CameraShake.FRESH) == 0 and m.f32(v + CameraShake.DECAY) == 0.25 and is_equal_approx(_axis(m, 0), 0.075),
			"-100: the decay alone")
	CameraShake.start(m, 0, -0.08, 0.5)
	CameraShake.step(m, 4)
	check(is_equal_approx(_axis(m, 0), -0.06), "a stronger one replaces it, its sign kept (%f)" % _axis(m, 0))
	CameraShake.start(m, 1, 0.007, 0.5)
	CameraShake.step(m, 6)
	check(_root(m).y == 0.0 and m.u32(ROOT + CameraBlend.SHAKE_ON) == 0, "0.007 on any axis ends the shake")
	CameraShake.start(m, 2, 0.02, 0.0)
	for k in 3:
		CameraShake.step(m, 7 + k)
	check(m.u32(v + CameraShake.ON) == 0 and _axis(m, 2) == 0.0, "decay 0: over at the first turn")


## One shake for the bout: starts of one frame go together, a later one ends the other axes'.
func _one_shake() -> void:
	var m := _memory()
	CameraShake.start(m, 0, 0.04, 0.5)
	CameraShake.start(m, 1, 0.08, 0.5)
	CameraShake.step(m, 2)
	check(_root(m).is_equal_approx(Vector3(0.03, 0.06, 0.0)), "two axes of one frame together (%s)" % _root(m))
	CameraShake.step(m, 4)
	CameraShake.start(m, 2, 0.02, 0.5)
	check(_root(m).is_equal_approx(Vector3(0.03, 0.06, 0.0)), "the new one waits for the update")
	CameraShake.step(m, 6)
	check(_root(m).is_equal_approx(Vector3(0.0, 0.0, 0.015)), "a new shake along the view ends the others (%s)" % _root(m))
	# The game's quirk: a start on the frame after another's first update finds the root already written for step 1 (+0xc8 = +0xc4)
	# and leaves it still for that frame.
	CameraShake.start(m, 2, 0.04, 0.5)
	CameraShake.step(m, 7)
	check(_root(m) == Vector3.ZERO and is_equal_approx(_axis(m, 2), 0.03), "a start right after a first step: one still frame")
	CameraShake.step(m, 8)
	check(_root(m).is_equal_approx(Vector3(0.0, 0.0, 0.03)), "... then its amplitude (%s)" % _root(m))


## The commands' arguments: amplitude / 1000, the axis' default decay or the half float / 100; 6022 / 6025's sixth argument.
func _commands() -> void:
	var v := CameraShake.at()
	const F := 0x200000
	for c in [
			[[15, 80], 0, 0.08, 0.5], [[16, 100], 1, 0.1, 0.65], [[17, 800], 2, 0.8, 0.5],
			[[15, 20, 20352], 0, 0.02, EeMem.half(20352) / 100.0], [[17, 200, 21056], 2, 0.2, EeMem.half(21056) / 100.0],
			[[16, -30], 1, -0.03, 0.65], [[6022, 5, 0, 0, 0, 40], 1, 0.04, 0.65], [[6025, 5, 15, 100, 98, 40], 1, 0.04, 0.65]]:
		var m := _memory()
		m.alloc(F + MotionVM.F_ID, 2)
		CameraShake.command(m, F, c[0][0], PackedInt32Array(c[0]))
		check(is_equal_approx(m.f32(v + CameraShake.PENDING + 4 * int(c[1])), c[2] * 0.75)
				and is_equal_approx(m.f32(v + CameraShake.DECAY + 4 * int(c[1])), c[3]) and m.u32(v + CameraShake.FRESH) == 1,
				"%s: axis %d by %f, decay %f" % c)
	for a in [[6022, 5, 0, 0], [6022, 5, 0, 0, 0], [6025, 5, 0, 100, 0, 0], [6022, 5, 0, 0, 0, -40], [2000, 1, 2, 3, 4, 40], [16, -1]]:
		var m := _memory()
		m.alloc(F + MotionVM.F_ID, 2)
		CameraShake.command(m, F, a[0], PackedInt32Array(a))
		check(m.u32(v + CameraShake.ON) == 0 and m.u32(v + CameraShake.FRESH) == 0, "%s shakes nothing" % [a])
	var odd := _memory()                                  # the id 0x2a: 6022 out, 6025 in
	odd.alloc(F + MotionVM.F_ID, 2)
	odd.w16(F + MotionVM.F_ID, CameraShake.NO_IMPACT_ID)
	CameraShake.command(odd, F, 6022, PackedInt32Array([6022, 5, 0, 0, 0, 40]))
	check(odd.u32(v + CameraShake.ON) == 0, "6022 skips the fighter id 0x2a")
	CameraShake.command(odd, F, 6025, PackedInt32Array([6025, 5, 0, 0, 0, 40]))
	check(odd.u32(v + CameraShake.ON) == 1, "6025 does not")


## A body's impact (2018 / 2019 with all six arguments) shakes the view up, unless its fighter has fallen out or holds the value 9 = 0x11.
func _impact() -> void:
	var v := CameraShake.at()
	const F := 0x200000
	for c: Array in [[[2018, 14, 100, 100, 98, 60], 0, 0, 0.045], [[2019, 266, 200, 200, 74, 50], 0, 0, 0.0375], [[2018, 14, 100, 100, 98], 0, 0, 0.0],
			[[2018, 14, 100, 100, 98, 60], 1, 0, 0.0], [[2018, 14, 100, 100, 98, 60], 0, BodyImpact.VALUE_NONE, 0.0]]:
		var m := _memory()
		m.alloc(F, MotionVM.FIGHTER_SIZE)
		m.w8(F + BodyImpact.F_FLAG_OUT, c[1])
		m.w16(F + BodyImpact.F_VALUE_9, c[2])
		CameraShake.command(m, F, c[0][0], PackedInt32Array(c[0]))
		check(is_equal_approx(m.f32(v + CameraShake.PENDING + 4 * CameraShake.UP), c[3]) and (m.u32(v + CameraShake.ON) == 1) == (c[3] > 0.0),
				"%s, flag 0x33 %d, value 9 %x: up by %f" % c)


## The drawn eye under each axis, seen by a camera looking along its own yaw.
func _blend() -> void:
	for yaw in [0.0, 0.25, 0.6]:
		var eyes := []
		for axis in 4:                                    # 3: no shake
			var m := _memory()
			m.alloc(CAM, 0x300)
			m.w32(ROOT + 0xf8, CAM)
			m.wf(CAM + 0x8c, 1.0)
			m.wf(CAM + 4, 617.68)
			m.wf(CAM + 0x124, yaw)
			m.wf(CAM + 0x44, yaw)
			if axis < 3:
				CameraShake.start(m, axis, 0.1, 0.5)
			CameraShake.step(m, 2)
			CameraBlend.blend(m, ROOT)
			eyes.append([CameraBlend.transform(m, ROOT), m.v3(ROOT + 0x10), m.v3(ROOT + 0x20)])
		var still: Transform3D = eyes[3][0]
		for axis in 3:
			var d: Vector3 = still.basis.inverse() * ((eyes[axis][0] as Transform3D).origin - still.origin)
			var along := Vector3(absf(d.x), absf(d.y), absf(d.z))
			check(along.is_equal_approx([Vector3(0.075, 0, 0), Vector3(0, 0.075, 0), Vector3(0, 0, 0.075)][axis]),
					"yaw %.2f: axis %d moves the eye across / up / along the view (%s)" % [yaw, axis, d])
			check(eyes[axis][1] == eyes[3][1] and eyes[axis][2] == eyes[3][2] and (eyes[axis][0] as Transform3D).basis == still.basis,
					"the root's eye and target, which the game's logic reads, and the view's turn stay")


## The bout's hook takes both sides' commands, a round's set-up (FUN_001b1168) ends the shake.
func _round_stop() -> void:
	var b := BoutHarness.new_bout()
	var m := b.m
	if not m.has(ROOT, 0x320):
		m.alloc(ROOT, 0x320)
	m.w32(CameraShake.ready(m) + 0x10, ROOT)
	for f in [MotionVM.P1, MotionVM.P2]:
		b.vm.on_effect.call(f, 16, PackedInt32Array([16, 100]))
		CameraShake.step(m, 2)
		check(is_equal_approx(_root(m).y, 0.075), "P%d's command 16 shakes the bout's camera" % (1 if f == MotionVM.P1 else 2))
		CameraShake.step(m, 3)
		CameraShake.stop(m)
		CameraShake.step(m, 4)
		check(_root(m) == Vector3.ZERO, "the stop ends it")
	b.dispose()


## A capture of the camera root: from each sample to the next as many updates as the game's step count moved.  A new shake between
## the two is not known here (the pending words show it only when the read fell between): `hidden` counts the samples that are the
## updates of a start with their own amplitudes.
func _capture(path: String) -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var st := {samples = 0, steps = 0, equal = 0, starts = 0, root = 0, root_equal = 0, eyes = 0, still = 0, inside = 0, between = 0, drawn = 0, late = 0, lost = 0, hidden = 0, torn = 0}
	var a: Dictionary = {}
	var moved := Vector3.INF                               # the port's drawn eye on the sample before, `before` it the last other one
	var before := Vector3.INF
	var before_still := Vector3.INF
	for b: Dictionary in frames:
		var sb := (b.shake as String).hex_decode()
		var on := sb.decode_u32(CameraShake.ON - 0x70) != 0
		var n := sb.decode_s32(CameraShake.STEPS - 0x70)
		if on and sb.decode_u32(CameraShake.FRESH - 0x70) == 0 and sb.decode_s32(CameraShake.WRITTEN - 0x70) != n:
			st.torn += 1                                      # read inside the update itself: the step counted, not yet written
			continue
		if on:
			st.samples += 1
		if not a.is_empty() and on:
			var sa := (a.shake as String).hex_decode()
			var was := sa.decode_s32(CameraShake.STEPS - 0x70)
			var fresh := sa.decode_u32(CameraShake.FRESH - 0x70) != 0
			if fresh and sb.decode_u32(CameraShake.FRESH - 0x70) == 0:
				st.starts += 1
				was = 0
			if sa.decode_u32(CameraShake.ON - 0x70) != 0 and n > was and int(b.v) - int(a.v) < 4:
				st.steps += 1
				if _steps(a, sb, n - was):
					st.equal += 1
				elif n <= UNTURNED and _steps(_started(sb), sb, n):
					st.hidden += 1
				elif OS.get_environment("SC3_SHAKE_VERBOSE") != "":
					print("  v %d: %d updates off" % [int(b.v), n - was])
		var rb := (b.root as String).hex_decode()
		var e := _eye(b, rb)
		if e.moved.distance_to(moved) > EYE_TOL:               # two samples can hold one update
			before = moved
		if on and sb.decode_u32(CameraShake.FRESH - 0x70) == 0:
			if rb.decode_u32(CameraBlend.SHAKE_ON) != 0:
				st.root += 1
				st.root_equal += 1 if rb.slice(CameraBlend.SHAKE, CameraBlend.SHAKE + 12) == sb.slice(0, 12) else 0
				if b.ok:
					st.eyes += 1
					if e.root.distance_to(e.still) < EYE_TOL:
						st.still += 1
					elif e.root.distance_to(e.moved) < EYE_TOL:
						st["inside" if _v3(rb, BLEND_EYE).distance_to(e.root) > EYE_TOL else "between"] += 1
					if e.context.distance_to(e.moved) < EYE_TOL:
						st.drawn += 1
					elif e.context.distance_to(before) < EYE_TOL:
						st.late += 1
					elif int(b.v) - int(a.v) != 1 or e.still.distance_to(before_still) > EYE_TOL:
						st.lost += 1                              # a frame between, or a camera on the move: its eye is in no sample
					elif OS.get_environment("SC3_SHAKE_VERBOSE") != "":
						print("  v %d: the drawn eye %s, moved %s, the one before's %s" % [int(b.v), e.context, e.moved, before])
		moved = e.moved
		before_still = e.still
		a = b
	print("shake capture %s: %s" % [path.get_file(), st])
	check(st.steps > 0 and st.equal + st.hidden == st.steps and st.hidden <= HIDDEN_MAX, "every update equals the game's (%d of %d, %d hidden starts)"
			% [st.equal, st.steps, st.hidden])
	check(st.torn <= TORN_MAX, "%d samples read inside an update" % st.torn)
	check(st.root > 0 and st.root_equal == st.root, "the root holds the state's amplitudes (%d of %d)" % [st.root_equal, st.root])
	check(st.still > 0 and st.still + st.inside + st.between == st.eyes and st.between <= BETWEEN_MAX, "the root's eye is the still blend's (%d + %d + %d of %d)"
			% [st.still, st.inside, st.between, st.eyes])
	check(st.drawn > 0 and st.drawn + st.late >= st.eyes - st.lost - 1, "the drawn eye is the moved one, this frame's or the one before's (%d + %d of %d, %d lost)"
			% [st.drawn, st.late, st.eyes, st.lost])


static func _v3(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


## A sample's shake as the start that made it left it: its amplitudes pending, no update yet.
static func _started(sb: PackedByteArray) -> Dictionary:
	var a := sb.duplicate()
	for i in CameraShake.AXES:
		a.encode_u32(CameraShake.PENDING - 0x70 + 4 * i, sb.decode_u32(CameraShake.CURRENT - 0x70 + 4 * i))
	a.encode_u32(CameraShake.FRESH - 0x70, 1)
	a.encode_u32(CameraShake.STEPS - 0x70, 0)
	a.encode_s32(CameraShake.WRITTEN - 0x70, -1)
	return {shake = a.hex_encode()}


## The rows of `tools/camera_capture.py eyes`, one per drawn frame: how far the root's eye lies from the drawn one, nothing or the shake.
func _eyes_capture(path: String) -> void:
	var st := {still = 0, moved = 0, off = 0}
	var was: Array = []                                  # the row before's sides: a contact code stands until the next frame's hit pass
	for r: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(path)):
		var sk := (r.root_shake as String).hex_decode()
		var size := _v3(sk, 0).length() if sk.decode_u32(CameraBlend.SHAKE_ON - CameraBlend.SHAKE) != 0 else 0.0
		var apart := _v3((r.eye as String).hex_decode(), 0).distance_to(_v3((r.ctx as String).hex_decode(), 0))
		var mesh := (r.mesh as Array).any(func(side: float) -> bool: return not was.has(side))
		was = r.mesh
		if size < 10.0 * EYE_TOL:
			continue
		if absf(apart - (0.0 if mesh else size)) > EYE_TOL:
			st.off += 1
			print("  fight frame %d: the root's eye lies %.4f from the drawn one, the shake is %.4f, %s mesh" % [int(r.timer), apart, size, "a" if mesh else "no"])
		else:
			st["moved" if mesh else "still"] += 1
	print("eyes capture %s: %s" % [path.get_file(), st])
	check(st.off == 0 and st.moved > 0 and st.still > 0, "the root keeps the drawn eye in a spark mesh's frame alone (%s)" % st)


## `n` updates from sample `a` on, equal to the state `want` on one of the two frame parities (the counter's read can fall a frame off).
func _steps(a: Dictionary, want: PackedByteArray, n: int) -> bool:
	for parity in 2:
		var m := EeMem.new()
		var v := CameraShake.at()
		m.alloc(v, CameraShake.STATE_END)
		m.alloc(ROOT, 0x320)
		m.w32(v + 0x10, ROOT)
		var sa := (a.shake as String).hex_decode()
		for o in range(0, sa.size(), 4):
			m.w32(v + 0x70 + o, sa.decode_u32(o))
		for k in n:
			CameraShake.step(m, parity + k)
		var same := true
		for o in range(0, CameraShake.WRITTEN + 4 - 0x70, 4):
			same = same and (m.u32(v + 0x70 + o) == want.decode_u32(o) or (0x70 + o >= CameraShake.PENDING and 0x70 + o < CameraShake.PENDING + 12))
		if same:
			return true
	return false


## A sample's eyes: the game's `root` and drawn `context`, the port's `still` blend of its sub-cameras and that one `moved` by the shake.
func _eye(b: Dictionary, rb: PackedByteArray) -> Dictionary:
	var m := EeMem.new()
	var at := int(b.root_at)
	m.add(at, rb.duplicate())
	var keys: Array = b.sub.keys()
	keys.sort_custom(func(x: String, y: String) -> bool: return int(b.subs[int(x)]) > int(b.subs[int(y)]))
	for k in keys:
		var blk := (b.sub[k] as String).hex_decode()
		if blk.size() < 0x1b8:
			blk.resize(0x1b8)
		m.add_under(int(b.subs[int(k)]), blk)
	CameraBlend.blend(m, at)
	var still := m.v3(at + 0x10)
	return {root = _v3(rb, 0x10), context = _v3((b.ctx as String).hex_decode(), CTX_EYE), still = still,
			moved = CameraBlend.transform(m, at).origin}


## A spark mesh's init blends the root with the shake after the frame's own blend (B03 FUN_002a5858 -> FUN_00135808): the lights' eye
## and the target of the stage's sounds are the drawn ones in that frame alone, the logic's eye never.  The hit's mesh and command
## 6015's; without a shake nothing moves.
func _mesh_frame(w: BoutViewer, shaken: bool) -> void:
	for by in ["hit", "command 6015"]:
		CameraShake.reset(w.bout.m)
		if shaken:
			CameraShake.command(w.bout.m, MotionVM.P2, 16, PackedInt32Array([16, 200]))
		for frame in 2:
			if frame == 0 and by == "hit":
				w.sparks.requests.append({kind = "mesh", contact = -1, point = Vector3(0, 1, 0), dir = Vector3.FORWARD})
			elif frame == 0:
				w.command_fx.add(FxShapes.SparkMesh.new(func() -> Transform3D: return Transform3D.IDENTITY, Color.WHITE, FxDraw.ADD,
						EffectObjects.MESH_SIZE, EffectObjects.MESH_SPEED, EffectObjects.MESH_LIFE))
			w._vm_tick()
			w._update_camera()
			w._light_frame()
			var drawn := w.camera.global_position - w.game_eye()
			var want := drawn if frame == 0 else Vector3.ZERO
			var lit := Vector3(w.lights.cam_pos.x, w.lights.cam_pos.y, w.lights.cam_pos.z) - w.game_eye()
			check((absf(drawn.y) > 0.05) == shaken, "%s, frame %d: the picture %s" % [by, frame, drawn])
			check(lit.distance_to(want) < 1e-5 and (w.sound_target() - w.cam_target).distance_to(want) < 1e-5,
					"%s, frame %d%s: the lights' eye %s and the sounds' target %s off the still view, the mesh's blend %s" % [by, frame,
					", shaken" if shaken else "", lit, w.sound_target() - w.cam_target, want])


## The viewer's bout: a command of P2 lifts the drawn camera on the same tick's camera step, then swings it back past its place.
func _viewer() -> void:
	for f in FILES:
		if not ResourceLoader.exists(ASSETS + f):
			print("viewer check skipped (no %s: run make import)" % f)
			return
	var lifts := {}
	var eyes := {}
	for shaken in [false, true]:
		var b := BoutSetup.files(ASSETS + FILES[0], ASSETS + FILES[1], ASSETS + FILES[2], "", ASSETS + FILES[1], ASSETS + FILES[2])
		b.flow = LegendFlow.SCENE
		b.mode = GameFlow.MODE_STANDARD
		b.humans = [true, true]
		BoutViewer.next_bout = b
		var w: BoutViewer = load("res://viewer/viewer.gd").new()
		root.add_child(w)
		w.set_process(false)
		w.bout.round.set_phase(2)
		for k in 30:
			w._vm_tick()
		if shaken:
			CameraShake.command(w.bout.m, MotionVM.P2, 16, PackedInt32Array([16, 200]))
		var ys := []
		eyes[shaken] = []
		for k in 12:
			w._vm_tick()
			w._update_camera()
			ys.append(w.camera.global_position.y)
			eyes[shaken].append(w.game_eye())
		lifts[shaken] = ys
		_mesh_frame(w, shaken)
		BoutHarness.stop_sounds(w)                            # a playback at the quit leaks
		w.queue_free()
	BoutViewer.next_bout = null
	var d := []
	for k in 12:
		d.append(lifts[true][k] - lifts[false][k])
	check(absf(d[0] - 0.15) < 1e-3 and absf(d[1] - 0.15) < 1e-3, "command 16 lifts the camera by 0.15 m (%s)" % [d])
	check(d[3] < -0.08 and d[5] > 0.04, "and swings it back (%s)" % [d])
	check(eyes[true] == eyes[false], "the eye the game's logic reads does not shake")
