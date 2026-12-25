extends SceneTree
## Tests of remake/engine/foot_steps.gd (FUN_001bcce0 / FUN_001bce30 / FUN_001bcef0 / FUN_001bdbc8 / FUN_0027b040 /
## FUN_0029e558, docs/06-combat-logic.md 8.0.10).
##
##   godot --headless --path remake --script res://tests/test_foot_steps.gd
##
## Always, on the flat floor without a collision table: an ankle lifted past 15 mm and set down under 10 mm lands once (the
## hysteresis), the landing plays the stage step 19 surface + (a step within 8 frames) and kicks dust; a fighter lying down
## (its body probes under 0.3 m) makes no steps; the slide past 0.4 m plays SE 0x67 once until the fighter stops.
## With SC3_STEPS_CAPTURE=<tools/motion_capture.py --world captures, unpacked, comma-separated> the music manager's foot words
## (its ankles, moves, heights, hip scales and contact states) one frame at a time against the game (SC3_STEPS_VERBOSE=N prints
## the first N differences).  With SC3_A4_DIR=<extracted a4 files> too the weapon tips' words of the captures that hold them
## (tip_wall.sc3cap, tip_grass.sc3cap: the last tip, the frames of the blades and of the wall's sound), one frame at a time.

const TIP_LAST := 0x53c910                # A10: the last tips, a quadword a side (FootSteps.tips)
const TIP_FRAMES := 0x465cb8              # A10: the wall's frame of each side, then the blades'

var failures := 0


func _init() -> void:
	_steps()
	_weapon()
	_replay_frame()
	_stage_setup()
	for p in OS.get_environment("SC3_STEPS_CAPTURE").split(",", false):
		_capture(p)
		_tip_capture(p)
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Every pair of neighbouring frames of a --world capture with the world running: the moves +0x40 are the ankles' places +0x00 less
## the frame before's, the two heights +0x100 differ as the places do, and the contact states +0x110 follow from the frame
## before's by `foot_state` on the frame's heights while the fighter stands (`contacts`' test: the flags, and the body probe of the
## captured arrays over the feet's floors, the ground pass' contact entries 2 / 1).
func _capture(path: String) -> void:
	var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var mgr := MotionVM.g(FootSteps.MGR)
	if not cap is Dictionary or not (cap.global_ranges as Array).any(
			func(r: Array) -> bool: return int(r[0]) <= FootSteps.MGR and int(r[1]) >= FootSteps.MGR + 0x200):
		check(false, "%s: not a --world capture" % path)
		return
	var frames: Array = cap.frames
	var n := {pairs = 0, moves = 0, heights = 0, states = 0, landings = 0, lifts = 0, lying = 0}
	var shown := OS.get_environment("SC3_STEPS_VERBOSE").to_int()
	var was: EeMem = null
	for i in frames.size():
		var now := BoutHarness.frame_mem(cap, frames[i])
		var next: bool = i > 0 and int(frames[i].counter) == int(frames[i - 1].counter) + 1 and int(frames[i].set) == int(frames[i - 1].set)
		var vm := MotionVM.new(now)
		var phase := vm.gs32(MotionVM.G_PHASE)
		if next and vm.gs16(RoundFlow.G_WORLD) != 0 and vm.gs32(RoundFlow.G_PHASE_TIME) > 1 and phase >= 1 and phase <= 5:
			var push := StagePush.new(vm)
			var feet := FootSteps.new(vm, push)
			for f in [MotionVM.P1, MotionVM.P2]:
				var side := now.s8(f + 0x22c0) & 1
				var a := mgr + side * 0x20
				var h := mgr + 0x100 + side * 8
				var st := mgr + 0x110 + side * 8
				var y: Array[float] = []
				var moved := true
				for k in 2:
					y.append(now.f32(a + 0x10 * k + 4))
					for c in 3:
						var at := a + 0x10 * k + 4 * c
						moved = moved and StageAnim.chop_add(now.f32(at), -was.f32(at)) == now.f32(at + 0x40)
				var off := absf((now.f32(h) - now.f32(h + 4)) - (y[0] - y[1])) > 1e-6
				var want := [now.s32(st), now.s32(st + 4)]
				var old := [was.s32(st), was.s32(st + 4)]
				var stands := now.u8(f + MotionVM.F_FLAGS + 0x16) != 0 and now.u8(f + MotionVM.F_FLAGS + 0x13) == 0
				var over := [0, 1].map(func(k: int) -> float: return (push.point(f, FootSteps.BODY[0]).y
						- now.f32(f + GroundPass.CONTACTS + 0x18 * (2 - k) + 4)))
				stands = stands and over[0] > FootSteps.DOWN and over[1] > FootSteps.DOWN
				var got: Array = old.duplicate()
				if stands:
					for k in 2:
						now.w32(st + 4 * k, old[k])
						var r := feet.foot_state(f, k)
						got[k] = now.s32(st + 4 * k)
						n.landings += int(r == 2)
						n.lifts += int(r == 3)
						now.w32(st + 4 * k, want[k])
				n.pairs += 1
				n.lying += int(not stands)
				n.moves += int(moved)
				n.heights += int(not off)
				n.states += int(got == want)
				if (got != want or not moved or off) and shown > 0:
					shown -= 1
					print("  set %d counter %d phase %d time %d side %d: moves %s, heights off %s, states %s -> game %s, port %s (heights %s, body %s)" % [
							int(frames[i].set), int(frames[i].counter), phase, vm.gs32(RoundFlow.G_PHASE_TIME), side, moved, off, old, want, got,
							[now.f32(h), now.f32(h + 4)], over])
		was = BoutHarness.frame_mem(cap, frames[i])
	print("%s: %s" % [path.get_file(), n])
	check(n.pairs > 0 and n.moves == n.pairs and n.heights == n.pairs and n.states == n.pairs, "%s: every frame's foot words" % path.get_file())
	check(n.landings > 0 and n.lifts > 0, "%s: steps in the capture" % path.get_file())


## The weapon tips' words (FUN_00281d30) of a capture that holds them, one frame at a time: from the frame before's, `weapon` on the
## frame's matrices, flag and stage table leaves the game's last tip, bit for bit, and its frames of the blades and the wall.  The
## frame count goes on before most reads, so the tick ran on the captured one or on the one before: the frame it wrote tells which.
func _tip_capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (cap.global_ranges as Array).any(func(r: Array) -> bool: return int(r[0]) == TIP_LAST):
		return
	var n := {pairs = 0, tips = 0, frames = 0, attacking = 0, grass = 0, wall_frames = 0, wall_sounds = 0}
	var shown := OS.get_environment("SC3_STEPS_VERBOSE").to_int()
	var frames: Array = cap.frames
	var was: EeMem = null
	for i in frames.size():
		var now := BoutHarness.frame_mem(cap, frames[i])
		var vm := MotionVM.new(now)
		var next: bool = i > 0 and int(frames[i].counter) == int(frames[i - 1].counter) + 1 and int(frames[i].set) == int(frames[i - 1].set)
		if next and vm.gs16(RoundFlow.G_WORLD) != 0 and vm.gs32(RoundFlow.G_PHASE_TIME) > 1 and vm.gs32(MotionVM.G_PHASE) in [1, 2, 3, 5]:
			if BoutHarness.captured_table(now, OS.get_environment("SC3_A4_DIR")) < 0:
				check(false, "%s: no stage table for the tips (SC3_A4_DIR)" % path.get_file())
				return
			var push := StagePush.new(vm)
			push.statics(false)
			var feet := FootSteps.new(vm, push)
			var vsync := now.s32(MotionVM.g(MotionQuery.CYCLE_VSYNC))
			for side in 2:
				var last := MotionVM.g(TIP_LAST) + 0x10 * side
				var at := [MotionVM.g(TIP_FRAMES) + 8 + 4 * side, MotionVM.g(TIP_FRAMES) + 4 * side]      # the blades', the wall's
				feet.tips[side] = was.v3(last)
				feet.tip_grass[side] = was.s32(at[0])
				feet.tip_wall[side] = was.s32(at[1])
				feet.frame = vsync - 1
				for a in at:
					if now.s32(a) != was.s32(a) and now.s32(a) == vsync:
						feet.frame = vsync
				feet.events.clear()
				var f: int = [MotionVM.P1, MotionVM.P2][side]
				feet.weapon(f)
				var same: bool = feet.tips[side] == now.v3(last)
				var timed: bool = feet.tip_grass[side] == now.s32(at[0]) and feet.tip_wall[side] == now.s32(at[1])
				n.pairs += 1
				n.tips += int(same)
				n.frames += int(timed)
				n.attacking += int(now.u8(f + MotionVM.F_FLAGS + FootSteps.ATTACKING) != 0)
				for e in feet.events:
					n[{grass = "grass", wall_sparks = "wall_frames", wall_sound = "wall_sounds"}[e.kind]] += 1
				if shown > 0 and not (same and timed):
					shown -= 1
					print("  set %d counter %d side %d flag %d res 0x%x: tip %s, game %s; frame %d: blades %d, wall %d, game %d, %d" % [
							int(frames[i].set), int(frames[i].counter), side, now.u8(f + MotionVM.F_FLAGS + FootSteps.ATTACKING), now.s16(f + 0x2322),
							feet.tips[side], now.v3(last), feet.frame, feet.tip_grass[side], feet.tip_wall[side], now.s32(at[0]), now.s32(at[1])])
		was = BoutHarness.frame_mem(cap, frames[i])
	print("%s: the weapon tips %s" % [path.get_file(), n])
	check(n.pairs > 0 and n.tips == n.pairs and n.frames == n.pairs, "%s: every frame's weapon tips" % path.get_file())
	check(n.grass + n.wall_frames > 0, "%s: a tip in the grass or in a wall" % path.get_file())


## FUN_001be8f0 at every FUN_001dd9f0 (RoundFlow.world_start, the world running or not): both sides' probes and push counts,
## the polygons' query bits 8 .. 11, the splash words, the music manager's foot and ring-edge words with the hip scales and the
## ankles' positions, the flags 0x32 .. 0x34 and the host's walls (`on_stage_setup`).
func _stage_setup() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424c00 - 0x419c80)
	var vm := MotionVM.new(m)
	var round := RoundFlow.new(vm)
	StagePush.map_globals(m)                                      # as FootSteps maps them with the world
	var mgr := MotionVM.g(FootSteps.MGR)
	var polys := 0x1f90000
	m.alloc(polys, 0x100)
	var dirty := func() -> void:
		for side in 2:
			m.w32(StagePush.g(StagePush.PUSH_FRAMES) + 4 * side, 9)
			m.wf(StagePush.g(StagePush.PREV) + 0x10 * StagePush.SIDE_POINTS * side + 0x14, 2.5)
			m.w32(StagePush.g(StagePush.CONTACTS) + 4 * StagePush.SIDE_POINTS * side, 1)
			m.w32(StagePush.g(StagePush.OUTSIDE) + 4 * (StagePush.SIDE_POINTS * side + 3), 1)
			m.w32(StagePush.splash_word(side), 1)
			m.w32(mgr + 0x1b8 + 4 * side, 2)
			m.w32(mgr + 0x1c0 + 4 * side, 1)
			m.w32(mgr + 0x138 + 4 * side, 7)
			m.w32(mgr + 0x158 + 4 * side, 5)
			m.w32(mgr + 0x1f8 + 4 * side, 0)
		for f in [MotionVM.P1, MotionVM.P2]:
			for i in RoundFlow.STAGE_FLAGS:
				m.w8(f + MotionVM.F_FLAGS + i, 1)
		m.w16(polys + 0x1e, 2)                                     # the grid's header: 2 polygons (its own block here)
		m.w32(polys + 0x40 + 0x1c, 0x00000f55)
		m.w32(polys + 0x80 + 0x1c, 0x12345a78)
		m.w32(StagePush.g(StagePush.GRID), polys)
		m.w32(StagePush.g(StagePush.GRID) + 12, polys + 0x40)
	m.wf(MotionVM.P2 + 0x1540, 1.25)
	m.wf(MotionVM.P2 + 0x1544, 0.75)
	m.w32(MotionVM.P2 + 0xb90, 1)
	_set_slot(m, MotionVM.P2 + WorldStep.ARRAY_STRIDE, 17, Vector3(0.5, 0.25, -1.0))
	var walls := [0]
	round.on_stage_setup = func() -> void: walls[0] += 1
	for call in 2:                                                # the world off, then already running
		dirty.call()
		round.world_start()
		var ok: bool = walls[0] == call + 1 and round.world_runs()
		for side in 2:
			ok = ok and m.s32(StagePush.g(StagePush.PUSH_FRAMES) + 4 * side) == 0 \
				and m.f32(StagePush.g(StagePush.PREV) + 0x10 * StagePush.SIDE_POINTS * side + 0x14) == 0.0 \
				and m.s32(StagePush.g(StagePush.CONTACTS) + 4 * StagePush.SIDE_POINTS * side) == 0 \
				and m.s32(StagePush.g(StagePush.OUTSIDE) + 4 * (StagePush.SIDE_POINTS * side + 3)) == 0 \
				and m.s32(StagePush.splash_word(side)) == 0
		check(ok, "call %d: the probes, push counts and splash words cleared, the walls reset" % call)
		check(m.u32(polys + 0x40 + 0x1c) == 0x55 and m.u32(polys + 0x80 + 0x1c) == 0x12345078, "call %d: the query bits 8 .. 11 off" % call)
		var lv := [m.s32(mgr + 0x1b8), m.s32(mgr + 0x1c0), m.s32(mgr + 0x1c8), m.s32(mgr + 0x1d0)]
		check(lv == [0, 3, 0, 0] and m.s32(mgr + 0x138) == 8 and m.s32(mgr + 0x158) == 0 and m.s32(mgr + 0x1f8) == -1
				and m.f32(mgr + 0x1a0) == 1.0 and m.s32(mgr + 0x110) == 1 and m.s32(mgr + 0x114) == 1,
				"call %d: the foot and ring-edge words (%s)" % [call, lv])
		var flags_off := true
		for f in [MotionVM.P1, MotionVM.P2]:
			for i in RoundFlow.STAGE_FLAGS:
				flags_off = flags_off and m.u8(f + MotionVM.F_FLAGS + i) == 0
		check(flags_off, "call %d: the flags 0x32 .. 0x34 off" % call)
	check(m.f32(mgr + 0x198) == 1.25 and m.f32(mgr + 0x19c) == 0.75, "P2's hip scales")
	check(m.f32(mgr + 0x30) == 0.5 and m.f32(mgr + 0x34) == 0.25 and m.f32(mgr + 0x38) == -1.0,
			"P2's left ankle (slot 17) from its current matrix array (buffer 1)")


func _set_slot(m: EeMem, f: int, s: int, p: Vector3) -> void:
	var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
	for r in 3:
		for k in 3:
			m.wf(a + 16 * r + 4 * k, 1.0 if r == k else 0.0)
	m.wf(a + 0x30, p.x)
	m.wf(a + 0x34, p.y)
	m.wf(a + 0x38, p.z)


## GrassPool (FUN_002813a8 / FUN_0027eda8): 16 particles, the oldest replaced, a blade lives 121 frames, rises then falls,
## and the wind (x 1.8) carries it and flutters its height.
func _pool() -> void:
	var g := GrassPool.new(GameRng.seeded(0))
	for i in 20:
		g.step()
		g.spawn(Vector3(i, 0, 0))
	check(g.live() == 16 and g.parts.all(func(p): return p.pos.x >= 3.5), "16 blades, the oldest replaced (%d)" % g.live())
	var h := GrassPool.new(GameRng.seeded(0))
	h.spawn(Vector3.ZERO)
	h.parts[0].vel = Vector3(0.0, 0.005, 0.0)       # an upward kick (the spawn's random direction may point down)
	var top := 0.0
	var n := 0
	while h.live() > 0 and n < 300:
		h.step()
		top = maxf(top, h.parts[0].pos.y)
		n += 1
	check(n == 121 and top > 0.0 and h.parts[0].pos.y < top, "a blade lives 121 frames, rising then falling (%d)" % n)
	# regression: the row's gravity is 0.00015 a frame (0.0001 was taken), and its bytes go out halved: white at alpha 196 as 128 and 98
	h.spawn(Vector3.ZERO)
	var fall: float = h.parts[0].vel.y
	h.step()
	check(is_equal_approx(fall - h.parts[0].vel.y, 0.00015), "a blade falls by 0.00015 a frame: %f" % (fall - h.parts[0].vel.y))
	h.mesh = MeshInstance3D.new()
	h.mesh.mesh = ArrayMesh.new()
	h.draw(Transform3D.IDENTITY)
	var c: Color = h.mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR][0]
	check(c.r8 == 128 and c.a8 == 98, "a blade's colour in the mesh, the GS's bytes: %d, %d" % [c.r8, c.a8])
	h.mesh.free()
	var w := GrassPool.new(GameRng.seeded(0))
	w.spawn(Vector3.ZERO)
	var x0: float = w.parts[0].pos.x
	w.step(func(_p): return Vector3(0.01, 0, 0))
	check(absf(w.parts[0].pos.x - x0 - w.parts[0].vel.x - 0.018) < 1e-4 and w.parts[0].rate > 0.0, "the wind x 1.8 moves it and drives the flutter")


## FUN_00281d30 on a table with a grass floor and a wall at x = 2 (class 7, or ring-out): the tip of an active attack throws up four
## blades of grass on the floor under it, again after more than 10 frames; a heavy arm through the wall strikes sparks at the wall every
## frame and sounds after as long a break; without the flag, with another arm or on ring-out nothing happens.
func _weapon() -> void:
	var reach := 1.54                                          # the tip of resource 0x11, with 0.04 on z
	for c in [[0x11, 1, 7], [0x11, 0, 7], [1, 1, 7], [0x11, 1, StagePush.OUT], [0x11, 1, 14]]:
		var b := BoutHarness.new_bout()
		var m: EeMem = b.m
		var f := MotionVM.P1
		m.w16(f + 0x2322, c[0])
		m.w8(f + MotionVM.F_FLAGS + FootSteps.ATTACKING, c[1])
		m.w32(f + 0xb90, 0)
		var push := StagePush.new(b.vm)
		push.load_table(BoutHarness.push_table(c[2], FootSteps.SURF_GRASS), 0x01c00000)
		var feet := FootSteps.new(b.vm, push)
		var grass := []
		var sounds := []
		var sparks := []
		for k in 40:
			_set_slot(m, f, 23, Vector3(1.0, 0.2 if k < 30 else 0.4, 0.0) if k < 12 or k >= 14 else Vector3(0.0, 0.2, 0.0))
			feet.weapon(f)
			for e in feet.events:
				match e.kind:
					"grass":
						grass.append([k, e.n, e.at])
					"wall_sound":
						sounds.append([k, e.id])
					"wall_sparks":
						sparks.append([k, e.at])
			feet.events.clear()
			feet.tick()
		var on: bool = c[1] == 1
		check(grass.map(func(e: Array) -> int: return e[0]) == ([0, 11, 22] if on else []) and grass.all(func(e: Array) -> bool:
				return e[1] == 4 and (e[2] as Vector3).y == 0.0), "%s: four blades on the floor every 11 frames under 0.35 m (%s)" % [c, grass])
		var rings: bool = on and c[0] == 0x11 and c[2] == 7
		# the tip on the grass lies on the floor: the segment from the hand to it meets the wall at 1 / 1.54 of the way down
		check(sounds == ([[0, 0x33]] if rings else []) and sparks.size() == (38 if rings else 0),
				"%s: one sound while the wall is touched, sparks every frame (%s, %d)" % [c, sounds, sparks.size()])
		if rings:
			check((sparks[0][1] as Vector3).is_equal_approx(Vector3(2.0, 0.2 * (1.0 - 1.0 / reach), 0.04 / reach))
					and (sparks[-1][1] as Vector3).is_equal_approx(Vector3(2.0, 0.4, 0.04 / reach)), "at the wall (%s)" % [sparks[0]])


## The K.O. replay's frozen bout runs the ankles, the steps and the weapon on the restored matrices (regression: no steps there).
func _replay_frame() -> void:
	var b := BoutHarness.new_bout()
	var m: EeMem = b.m
	var push := StagePush.new(b.vm)
	push.statics(false)
	var feet := FootSteps.new(b.vm, push)
	var fs := [MotionVM.P1, MotionVM.P2]
	m.w8(MotionVM.P2 + 0x22c0, 1)
	for f in fs:
		m.wf(f + 0x1540, 1.0)
		m.wf(f + 0x1544, 1.0)
		m.w32(f + 0xb90, 0)
		m.w8(f + MotionVM.F_FLAGS + 0x16, 1)
		m.w8(f + MotionVM.F_FLAGS + 0x13, 0)
		for s in range(1, 24):
			_set_slot(m, f, s, Vector3(0, 1.0, 0))
	FootSteps.stage_setup(m, fs[0], fs[1])
	feet.events.clear()
	var steps := []
	var frame := feet.frame
	for h in [0.13, 0.2, 0.13]:
		for f in fs:
			_set_slot(m, f, 21, Vector3(0.1, h, 0))
			_set_slot(m, f, 17, Vector3(-0.1, 0.13, 0))
		feet.replay_frame(fs)
	for e in feet.events:
		if e.kind == "sound":
			steps.append([fs.find(e.fighter), e.foot])
	check(steps == [[0, 0], [1, 0]] and feet.frame == frame + 3, "one step of each fighter in the replay, a frame counted once (%s, %d)" % [
			steps, feet.frame - frame])


func _steps() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424c00 - 0x419c80)
	var vm := MotionVM.new(m)
	var f := MotionVM.P1
	m.wf(f + 0x1540, 1.0)
	m.wf(f + 0x1544, 1.0)
	m.w32(f + 0xb90, 0)
	for s in 23:
		_set_slot(m, f, s, Vector3(0, 1.0, 0))
	var feet := FootSteps.new(vm, StagePush.new(vm))
	FootSteps.stage_setup(m, f, MotionVM.P2)
	m.w8(f + MotionVM.F_FLAGS + 0x16, 1)                         # standing
	var foot := func(h: float) -> void:
		_set_slot(m, f, 21, Vector3(0.1, 0.13 + h, 0))
		_set_slot(m, f, 17, Vector3(-0.1, 0.13, 0))
	var landed := 0
	var sounds := []
	for h in [0.0, 0.012, 0.02, 0.012, 0.005, 0.0]:
		foot.call(h)
		feet.measure(f)
		feet.contacts(f)
		feet.tick()
		for e in feet.events:
			if e.kind == "sound":
				landed += 1
				sounds.append(e.index)
		feet.events.clear()
	check(landed == 1 and sounds == [0], "one landing after the lift (15 / 10 mm hysteresis): stage entry 0 (%s)" % [sounds])
	foot.call(0.02)
	feet.measure(f)
	feet.contacts(f)
	foot.call(0.0)
	feet.measure(f)
	feet.contacts(f)
	var dust := false
	for e in feet.events:
		if e.kind == "sound":
			sounds.append(e.index)
		dust = dust or e.kind == "dust"
	feet.events.clear()
	check(sounds.size() == 2 and sounds[1] == 1 and dust, "a step within 8 frames: entry 1, with dust (%s)" % [sounds])
	# on grass (surface 5) a landing on an odd frame also kicks one blade of the pool "Grass", lowered by the 15 mm lift
	for k in 2:
		m.w32(MotionVM.g(FootSteps.MGR) + 0x120 + 4 * k, FootSteps.SURF_GRASS)
	var blades := []
	for odd in [0, 1]:
		feet.frame = odd
		foot.call(0.02)
		feet.measure(f)
		feet.contacts(f)
		foot.call(0.0)
		feet.measure(f)
		feet.contacts(f)
		blades.append(feet.events.filter(func(e): return e.kind == "grass"))
		feet.events.clear()
	check(blades[0].is_empty() and blades[1].size() == 1 and absf((blades[1][0].at as Vector3).y - (0.13 - 0.015)) < 1e-5,
			"grass: one blade on the odd frame, 15 mm under the ankle (%s)" % [blades])
	for k in 2:
		m.w32(MotionVM.g(FootSteps.MGR) + 0x120 + 4 * k, 0)
	# lying: the body probes under 0.3 m -> no steps
	for s in 23:
		if s != 21 and s != 17:
			_set_slot(m, f, s, Vector3(0, 0.1, 0))
	foot.call(0.02)
	feet.measure(f)
	feet.contacts(f)
	foot.call(0.0)
	feet.measure(f)
	feet.contacts(f)
	check(feet.events.filter(func(e): return e.kind == "sound").is_empty(), "lying down: no steps")
	feet.events.clear()
	# the height is the probe 0x25's alone.  Regression: the left foot's floor was held against 0x26 (stats_slams1: a fighter on his side)
	var heard := []
	for high in 2:
		for k in 2:                                                  # the probes on slots 2 / 3 without an offset
			var e := MotionVM.g(StagePush.PROBE_TABLE) + 0x20 * (int(FootSteps.BODY[k]) - 0x20)
			m.w32(e + 0x10, 2 + k)
			_set_slot(m, f, 2 + k, Vector3(0, 0.4 if k == high else 0.1, 0))
		for h in [0.02, 0.0]:
			foot.call(h)
			feet.measure(f)
			feet.contacts(f)
		heard.append(feet.events.filter(func(e): return e.kind == "sound").size())
		feet.events.clear()
	check(heard == [1, 0], "a step with 0x25 over 0.3 m, none with 0x26 alone (%s)" % [heard])
	# the slide: 0.5 m in steps of 0.1 -> one SE 0x67, again only after stopping
	var slides := 0
	for i in 12:
		m.wf(f + 0x438c, 0.1 if i < 10 else 0.0)
		feet.slide(f)
		slides += feet.events.filter(func(e): return e.kind == "slide_sound").size()
		feet.events.clear()
	check(slides == 1, "one slide sound per slide (%d)" % slides)
	_pool()
	feet.tick([f])                                             # last frame's origins = these: the foot has not moved
	var d := feet.dust(f, 21, 3)
	check(d.size() == 1 and is_equal_approx(d[0].colour.a, 0.59999996) and is_equal_approx(d[0].s, (65.0 * 0.0025 + 0.625) * 0.1),
		"a still foot's dust: one smoke, alpha 0.6, size 0.1 x (0.625 + 65 / 400)")
	# command 2007 (regression: left out): dust at eight slots on the surface under the root; a script before its frame's pose sees the
	# last frame's array as the current one, so the frame before's origins are the older ones
	m.w32(MotionVM.g(StagePush.SURFACES), 3)
	feet.events.clear()
	feet.tick([f])
	for sl in FootSteps.TRACKED:
		feet.older_pos[f][sl] += Vector3(0.0, 0.0, 0.07)
	feet.script_dust(f, true)
	feet.script_dust(f, false)
	check(feet.events.size() == 2 and feet.events.all(func(e): return e.kind == "dust" and e.fighter == f), "2007: a dust event a call")
	check(feet.events[0].smokes.size() == FootSteps.SCRIPT_SLOTS.size() and feet.events[0].smokes.all(func(q): return q.surface == 3),
			"a still body: one smoke at each of the eight slots, surface 3: %s" % [feet.events[0].smokes.size()])
	check(feet.events[1].smokes.size() > feet.events[0].smokes.size(), "before the pose the older origins tell the move")
	feet.events.clear()
	# regression: the bout ticked once per fighter, so a frame was two, and both fighters shared the origins of the frame before
	for sl in FootSteps.TRACKED:
		_set_slot(m, MotionVM.P2, sl, Vector3(3.0, 0.13, 0.0))
	var frame := feet.frame
	feet.tick([f, MotionVM.P2])
	var still: Array = feet.dust(f, 21, 3)
	check(feet.frame == frame + 1 and still.size() == 1, "with a second fighter 3 m off: one frame on, still one smoke (%d, %d)" % [feet.frame - frame, still.size()])
	var recs: Array = []                                       # FUN_00284370's record; FUN_002843f0 kicks slot 0 / 1 by its bit
	feet.on_replay = func(e: Array) -> void: recs.append(e)
	m.w8(f + 0x22c0, 1)
	_set_slot(m, f, 1, Vector3(0.4, 0.13, 0.2))
	feet.dust(f, 17, 0x23)
	check(recs == [[KoReplay.EV_DUST, 1, 1, 0x23]], "the dust's record: side, the slot's bit 0, the surface (%s)" % [recs])
	feet.events.clear()
	feet.replay(f, recs[0][2], recs[0][3])
	var ev: Array = feet.events.filter(func(e): return e.kind == "dust")
	check(ev.size() == 1 and ev[0].smokes.size() >= 1 and is_equal_approx((ev[0].smokes[0].p as Vector3).x, 0.4),
		"its playback kicks slot 1, not the recorded ankle [quirk] (%s)" % [ev])
	m.w8(f + 0x22c0, 0)
	feet.on_replay = Callable()
