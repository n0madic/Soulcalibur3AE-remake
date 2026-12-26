extends SceneTree
## Tests of the motion-script VM (remake/engine/motion_vm.gd, motion_query.gd, motion_cmd.gd; docs/07 section 6):
## the byte-code machine on hand-made scripts, the half floats, the time expressions, the schedule queue, the weight profiles;
## and, with SC3_MOTION_CAPTURE=<tools/motion_capture.py json>, SC3_A5_DIR=<work/dvd/ex/a5> and SC3_B03_IMAGE=<the decrypted
## B03 executable, work/ghidra/b03/sc3game_B03.bin: static tables> (and SC3_MOTIONS_DIR=<work/dvd/assets/motions>: the clips' root
## tracks for the root motion), the motion part of both
## fighters' 1ST tasks one frame at a time against the game: every pair of consecutive stable frames of a bout loads frame k,
## takes the frame k + 1 inputs (flag 0x1e, the floor heights the queries cached; the pad is decoded from frame k's raw words), steps P1 then P2 and
## compares the channels, clip players, pose layers, status flags and values, script registers and velocities with frame k + 1.
## SC3_MOTION_VERBOSE=N lists the first N mismatches (SC3_MOTION_ONLY=text: of the fields named so), SC3_MOTION_STEPS=N stops after N steps.
##
##   godot --headless --path remake --script res://tests/test_motion_vm.gd

var failures := 0


func _init() -> void:
	_machine()
	_half()
	_time_expr()
	_schedule()
	_profiles()
	_knockback()
	_stage_push_unit()
	_extents_unit()
	_stage_loaded_unit()
	_ground_unit()
	_mass_unit()
	_body_centres_unit()
	_leash_unit()
	_look_unit()
	_resolve_unit()
	_side_unit()
	_react_unit()
	_weapon_scale_unit()
	_substate_unit()
	_cycle_unit()
	_event_unit()
	_event_word_unit()
	_language_unit()
	_spring_mode_unit()
	_hit_load_unit()
	_shapes_unit()
	_throw_unit()
	_hit_unit()
	_hit_log_unit()
	_legs_unit()
	_legs_weapons_unit()
	_lean_limit_unit()
	_hands_unit()
	_damping_unit()
	_rounding_unit()
	_spin_unit()
	_escape_unit()
	_step_gates_unit()
	_pose_blend_unit()
	_stun_unit()
	_point_ground_unit()
	_anchor_unit()
	_weapon_weight_unit()
	_director_unit()
	_throw_count_unit()
	_displacement_unit()
	_stretch_unit()
	_attack_start_unit()
	_hit_counters_unit()
	_tira_mood_unit()
	_voice_tension_unit()
	_run_length_unit()
	_reset_unit()
	_landing_unit()
	_fighter()
	if world_poses != "" and OS.get_environment("SC3_MOTION_CAPTURE") != "" and OS.get_environment("SC3_A5_DIR") != "":
		process_frame.connect(_capture_on_poses, CONNECT_ONE_SHOT)
		return
	_capture()
	if free_set != "" and OS.get_environment("SC3_MOTION_CAPTURE") != "" and OS.get_environment("SC3_A5_DIR") != "":
		process_frame.connect(func() -> void:
			_free_run()
			_finish(), CONNECT_ONE_SHOT)   # the rigs' poses need the scene tree running
		return
	_finish()


func _finish() -> void:
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A fighter at P1 with an empty KH11 table and the globals region, for the unit tests.
const LIMBS := [0.25, 0.3, 0.25, 0.3, 0.46, 0.48, 0.46, 0.48]    # the synthetic fighter's IK chain lengths (LegIK.set_lengths)


func _vm() -> MotionVM:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	m.w32(MotionVM.P1 + MotionVM.F_OPP, MotionVM.P2)
	var vm := MotionVM.new(m)
	vm.init_channels(MotionVM.P1)
	vm.reg_base = MotionVM.g(MotionVM.G_REGS)
	for f in [MotionVM.P1, MotionVM.P2]:
		LegIK.set_lengths(m, f, PackedFloat32Array(LIMBS))
	return vm


func _script(vm: MotionVM, code: PackedByteArray) -> int:
	vm.m.add(0x2000000, code)
	return vm.run(MotionVM.P1, 0x2000000)


func _machine() -> void:
	var vm := _vm()
	# push 7, push 5, -, RET_POP: 2
	check(_script(vm, PackedByteArray([0x89, 0, 7, 0x89, 0, 5, 0x8d, 5])) == 2, "push / sub / ret_pop")
	# reg[3] = 40; reg[3] /= -6 (C truncation): -6
	_script(vm, PackedByteArray([0x89, 0, 40, 0x19, 0, 3, 0x89, 0xff, 0xfa, 0x1d, 0, 3, 2]))
	check(vm.m.s16(vm.reg_base + 6) == -6, "store / divide-assign truncates toward zero (%d)" % vm.m.s16(vm.reg_base + 6))
	# ENTER 2; local0 = 9; local0++ (post); push local0; RET_POP -> 10
	check(_script(vm, PackedByteArray([1, 0, 2, 0x89, 0, 9, 0x19, 1, 0, 0x12, 1, 0, 0x8a, 1, 0, 5])) == 10, "locals and post-increment")
	# 3 < 5 -> JZ not taken -> push 1; else push 2
	check(_script(vm, PackedByteArray([0x89, 0, 3, 0x89, 0, 5, 0xa1, 0x28, 0, 0x0e, 0x89, 0, 1, 5, 0x89, 0, 2, 5])) == 1, "compare and branch")
	# -1 as an immediate is 0xffff: compared signed after the push
	check(_script(vm, PackedByteArray([0x89, 0xff, 0xff, 0x89, 0, 0, 0xa1, 5])) == 1, "immediates are signed on the stack")
	# ABORT sets the flag
	vm.abort = 0
	_script(vm, PackedByteArray([8]))
	check(vm.abort == -1, "abort")
	check(vm.stack.size() == MotionVM.STACK and vm.sp >= 0, "stack intact")


func _half() -> void:
	check(EeMem.half(22080) == 100.0, "half 22080 = 100 (%f)" % EeMem.half(22080))
	check(EeMem.half(0) == 0.0, "half 0")
	check(EeMem.half(-22080) == -100.0, "half negative")
	check(absf(EeMem.half(0x3c00) - 1.0) < 1e-6, "half 0x3c00 = 1")


func _time_expr() -> void:
	var vm := _vm()
	var c := MotionVM.ch(MotionVM.P1, 0)
	vm.m.wf(c + 8, 12.0)
	vm.m.wf(c + 0x10, 40.0)
	check(vm.time_expr(MotionVM.P1, c, 30) == 30.0, "time literal")
	check(vm.time_expr(MotionVM.P1, c, 0x7800 + 3) == 15.0, "time: frame + 3")
	check(vm.time_expr(MotionVM.P1, c, 0x7600 - 2) == 38.0, "time: length - 2")
	check(vm.time_expr(MotionVM.P1, c, 0x7a00) == 28.0, "time: frames left")
	var c1 := MotionVM.ch(MotionVM.P1, 1)
	vm.m.wf(c1 + 8, 5.0)
	check(vm.time_expr(MotionVM.P1, c, 0x6800 + 1) == 6.0, "time: the other channel's frame + 1")


func _schedule() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm._set_context(f, MotionVM.ch(f, 0))
	check(vm.native_schedule(f, 3, PackedInt32Array([10, 6, 0])) == 1, "schedule an event")
	check(vm.native_schedule(f, 3, PackedInt32Array([10, 6, 0])) == 0, "the same event is not queued twice")
	vm.m.wf(f + 0x4480, 0.5)
	vm.m.wf(MotionVM.ch(f, 0) + 8, 9.0)
	vm.event_queue_run(f, MotionVM.ch(f, 0))
	check(vm.m.f32(f + 0x4480) == 0.5, "not fired before its frame")
	vm.m.wf(MotionVM.ch(f, 0) + 8, 10.0)
	vm.event_queue_run(f, MotionVM.ch(f, 0))
	check(vm.m.f32(f + 0x4480) == 0.0, "ZERO_VELOCITY fired at frame 10")


func _profiles() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm.slot_weights(f, 0, 0.5, 1)
	var lb := f + MotionVM.F_LAYERS
	check(absf(vm.m.f32(lb + 0x18 + 4 * 2) - 0.425) < 1e-6, "profile 1 slot 3: 85 % x 0.5")
	check(vm.m.u64(lb + 0x10) & 1 == 0, "slot 1 weight 0: its mask bit off")
	vm.slot_weights(f, 0, 1.0, 0)
	check(vm.m.u64(lb + 0x10) & 0x3fffff == 0x3fffff, "profile 0 sets slots 1..22")


## The hit knockback (FUN_001e7188 / FUN_001e6fa8) on a synthetic row: kind 2 in state 5 takes the hit's impulse (turn 0.25
## = +z, speed 0.006 under the cap 0.01) -> state 6 keeping the index, the decays apply; the integration moves z by the push;
## without flag 0x237f the knockback ends; kind 1 rises to state 2 once its frames ran out.
func _knockback() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var tbl := MotionVM.g(0x426bb8)
	vm.m.alloc(tbl, 0x300)
	vm.m.w32(MotionVM.g(0x41a664), tbl)
	var row := tbl + MotionVM.KB_ROW * 2
	vm.m.w32(row + MotionVM.KB_FRAMES, 4)
	vm.m.wf(row + 0x70, 0.01)
	vm.m.wf(row + 0x74, 0.5)
	vm.m.wf(row + 0x78, 0.5)
	vm.m.wf(row + 0x7c, 1.0)
	vm.m.wf(row + MotionVM.KB_IMPULSE + MotionVM.KB_IMPULSE_SIZE, 0.25)
	vm.m.wf(row + MotionVM.KB_IMPULSE + MotionVM.KB_IMPULSE_SIZE + 4, 0.006)
	vm.m.w32(f + 0x3ad8, 2)
	vm.m.w32(f + 0x2304, 1)
	for a in [0x3af0, 0x3af4, 0x3af8]:
		vm.m.wf(f + a, 1.0)
	vm.m.w16(f + MotionVM.F_VALUES + 2 * 0xd, 5)
	vm.m.w8(f + 0x237f, 1)
	vm.knockback(f)
	check(vm.m.u16(f + MotionVM.F_VALUES + 2 * 0xd) == 6 and vm.m.s32(f + 0x3adc) == 1, "kind 2: the impulse moves -> state 6")
	check(absf(vm.m.f32(f + 0x3ae8) - 0.006) < 1e-7 and absf(vm.m.f32(f + 0x3ae0)) < 1e-7, "the push along +z (%f, %f)" % [
			vm.m.f32(f + 0x3ae0), vm.m.f32(f + 0x3ae8)])
	check(vm.m.f32(f + 0x3af0) == 0.5 and vm.m.f32(f + 0x3af4) == 0.5, "the row's decays")
	vm.m.wf(f + 0x4348, 1.0)
	var z0 := vm.m.f32(f + MotionVM.F_POS + 8)
	vm.integrate(f)
	check(absf(vm.m.f32(f + MotionVM.F_POS + 8) - z0 - 0.006) < 1e-7, "the integration adds the push")
	vm.knockback(f)
	check(absf(vm.m.f32(f + 0x3ae8) - 0.006) < 1e-7, "state 6: decayed by half, then the impulse at half speed (%f)" % vm.m.f32(f + 0x3ae8))
	vm.m.w8(f + 0x237f, 0)
	vm.knockback(f)
	check(vm.m.s32(f + 0x3ad8) == 0 and vm.m.u16(f + MotionVM.F_VALUES + 2 * 0xd) == 0 and vm.m.f32(f + 0x3ae8) == 0.0,
			"kind 2 ends without flag 0x237f")
	var row1 := tbl + MotionVM.KB_ROW
	vm.m.w32(row1 + MotionVM.KB_FRAMES, 4)
	vm.m.wf(row1 + 0x6c, 0.5)
	vm.m.w32(f + 0x3ad8, 1)
	vm.m.wf(f + 0x3af4, 1.0)
	vm.m.w16(f + MotionVM.F_VALUES + 2 * 0xd, 1)
	vm.m.w8(f + 0x2382, 1)
	vm.m.wf(f + 0x3ab4, 0.2)
	vm.m.wf(f + 0x4474, 0.05)
	vm.m.w32(f + 0x3ac0, 3)
	vm.knockback(f)
	check(vm.m.u16(f + MotionVM.F_VALUES + 2 * 0xd) == 1, "kind 1 waits for its frames")
	vm.m.w32(f + 0x3ac0, 4)
	vm.knockback(f)
	check(vm.m.u16(f + MotionVM.F_VALUES + 2 * 0xd) == 2, "kind 1 rises to state 2 (0.2 x 0.5 > the y speed 0.05)")
	# the push in the EE's arithmetic: a capped one of side 2, the words computed apart from the port on exact fractions
	var o := MotionVM.P2
	var imp := row + MotionVM.KB_IMPULSE
	for w in [[row + 0x70, 0.01], [row + 0x74, 0.7], [imp, 0.07], [imp + 4, 0.0231], [MotionVM.g(0x419dd8), 0.3],
			[o + 0x3ae0, 0.004], [o + 0x3ae8, -0.002], [o + 0x3af0, 0.9], [o + 0x3af8, 0.8]]:
		vm.m.wf(w[0], w[1])
	vm.m.w8(o + MotionVM.F_SLOT, 1)
	check(vm.knockback_push(o, 2, 0), "the push moves")
	for w in [[0x3ae0, 0x3bbeea0e], [0x3ae8, 0xbbb3a453], [0x3af0, 0x3f2147ad]]:
		check(vm.m.u32(o + w[0]) == w[1], "the capped push +0x%x: %08x, expected %08x" % [w[0], vm.m.u32(o + w[0]), w[1]])


## Regression: FootSteps (made after the stage push loaded its table, Bout._world) mapped a zeroed region over the stage
## push's globals, so its grid and loaded flags were gone and the viewer's fighters walked through walls and off ring edges.
func _stage_loaded_unit() -> void:
	var vm := _vm()
	var sp := StagePush.new(vm)
	sp.load_table(BoutHarness.push_table(14), 0x01c00000)
	FootSteps.new(vm, sp)
	check(sp.loaded(StagePush.LOADED_PUSH) and sp.loaded(StagePush.LOADED_FLOOR), "the stage push stays loaded after FootSteps")
	check(vm.m.u32(StagePush.g(StagePush.GRID)) == 0x01c00000, "its grid still points at the table")


## The body's extents (StagePush.extents, FUN_001bc238; docs/06 8.0.2): an end grows with the pose at once, holds for 41 frames and then
## goes toward 0.1 by a 60th of the way a frame; a growth starts the frames again, an equal pose does not; a turn sets the ends and
## leaves the count.
func _extents_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
	var sp := StagePush.new(vm)
	sp.statics(false)
	var end := MotionVM.g(StagePush.EXTENT_ENDS[3][0])
	var count := MotionVM.g(StagePush.EXTENT_COUNTS[3])
	var probe := vm.m.s32(MotionVM.g(StagePush.PROBE_TABLE) + 0x20 * (StagePush.EXTENT_LIST[0] - 0x20) + 0x10)
	var stand := func(z: float) -> void:                      # every slot at the placement, the first probe's `z` before it
		for s in WorldStep.SLOTS:
			var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
			for k in 3:
				vm.m.wf(a + 0x14 * k, 1.0)
			vm.m.wf(a + 0x38, z if s == probe else 0.0)
	stand.call(1.0)
	sp.extents(f)
	check(vm.m.f32(end) == 1.0 and vm.m.s32(count) == 0, "the front grows with the pose: %.3f, %d" % [vm.m.f32(end), vm.m.s32(count)])
	for k in 41:
		sp.extents(f)
	check(vm.m.f32(end) == 1.0 and vm.m.s32(count) == 41, "an equal pose is no growth, the front stands: %.3f, %d" % [vm.m.f32(end), vm.m.s32(count)])
	stand.call(0.5)
	sp.extents(f)
	check(is_equal_approx(vm.m.f32(end), 1.0 - 0.9 / 60.0), "the 42nd frame draws it in: %.5f" % vm.m.f32(end))
	stand.call(1.2)
	sp.extents(f)
	check(vm.m.f32(end) == EeMem.f(1.2) and vm.m.s32(count) == 0, "a growth starts the frames again: %.3f, %d" % [vm.m.f32(end), vm.m.s32(count)])
	stand.call(0.5)
	for k in 41:
		sp.extents(f)
	check(vm.m.f32(end) == EeMem.f(1.2), "and the front stands as long: %.5f" % vm.m.f32(end))
	vm.m.wf(f + 0x43d4, 0.2)
	sp.extents(f)
	check(vm.m.f32(end) == 0.5 and vm.m.s32(count) == 41, "a turn sets it: %.3f, %d" % [vm.m.f32(end), vm.m.s32(count)])


## The stage push (StagePush, FUN_001c0128 / FUN_001c0b30) on a synthetic table: the root probe crossed a solid wall since
## last frame and slides back 1 mm in front of it (the whole array moves), the floor under it and the ground heights read
## y 0; an edge wall (class 13) lets it through.
func _stage_push_unit() -> void:
	for wall in [14, 13]:
		var vm := _vm()
		var f := MotionVM.P1
		var o := MotionVM.P2
		vm.m.w32(o + MotionVM.F_OPP, f)
		vm.m.w8(o + MotionVM.F_SLOT, 1)
		vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		var sp := StagePush.new(vm)
		sp.load_table(BoutHarness.push_table(wall), 0x01c00000)
		vm.m.w32(MotionVM.g(StagePush.IDS_COUNT), 1)
		vm.m.w32(MotionVM.g(StagePush.IDS), 1)
		vm.m.w32(MotionVM.g(StagePush.PUSH_FRAMES), 1)
		vm.m.wf(f + 0x1540, 1.0)
		vm.m.wf(f + 0x1544, 1.0)
		for s in WorldStep.SLOTS:
			var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
			for k in 3:
				vm.m.wf(a + 16 * k + 4 * k, 1.0)
			vm.m.wf(a + 0x30, 2.3)
			vm.m.wf(a + 0x34, 1.0)
		var prev := MotionVM.g(StagePush.PREV) + 0x10 * 1
		vm.m.wf(prev, 1.5)
		vm.m.wf(prev + 4, 1.0)
		var c := sp.fighter(f, false)
		var x := vm.m.f32(f + WorldStep.ARRAYS + WorldStep.SLOT + 0x30)
		if wall == 14:
			check(c == 1 and absf(x - 1.999) < 1e-4, "the root slides back in front of the wall (contact %d, x %.5f)" % [c, x])
			check(vm.m.f32(f + WorldStep.ARRAYS + WorldStep.SLOT * 20 + 0x30) == x, "the whole array moves")
			check(vm.m.s32(MotionVM.g(StagePush.WALL_POLY)) >= 2, "the wall polygon is kept (%d)" % vm.m.s32(MotionVM.g(StagePush.WALL_POLY)))
			check(vm.m.f32(MotionVM.g(StagePush.ROOT_FLOOR)) == 0.0 and vm.m.f32(f + 0x4378) == 0.0, "the floor under the root")
		else:
			check(c == 0 and absf(x - 2.3) < 1e-6, "an edge wall (class 13) lets the root through (contact %d, x %.5f)" % [c, x])


## The ground pass (GroundPass, FUN_001de698 / FUN_001c8f68) over the synthetic floor at y 0: feet 5 cm up, the placement
## 2 cm over the floor -> a quarter of the way down (-0.005), the gravity ramp starts, the inertia is damped by 0.8545; with
## the placement 2 cm under the floor the position rises by 0.005 and the ramp stops.
func _ground_unit() -> void:
	for under in [false, true]:
		var vm := _vm()
		var f := MotionVM.P1
		vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		var sp := StagePush.new(vm)
		sp.load_table(BoutHarness.push_table(14), 0x01c00000)
		var gp := GroundPass.new(vm, sp)
		var y0 := -0.02 if under else 0.02
		for s in WorldStep.SLOTS:
			var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
			for k in 3:
				vm.m.wf(a + 16 * k + 4 * k, 1.0)
			vm.m.wf(a + 0x34, y0 if s == 0 else (0.05 if s in [17, 18, 21, 22] else 1.0))
		vm.m.wf(f + MotionVM.F_POS + 4, y0)
		vm.m.wf(f + 0x4470, 0.1)
		vm.m.wf(f + 0x4380, 0.003)
		gp.ground(f)
		var c := vm.m.f32(f + GroundPass.CORRECTION)
		check(absf(c - (0.005 if under else -0.005)) < 1e-6, "the correction is a quarter of the way to the floor (%f)" % c)
		check(absf(vm.m.f32(f + 0x4470) - 0.1 * 0.8544921) < 1e-6, "the inertia is damped on the ground (%f)" % vm.m.f32(f + 0x4470))
		if under:
			check(absf(vm.m.f32(f + MotionVM.F_POS + 4) - (y0 + 0.005)) < 1e-6 and vm.m.f32(f + 0x4380) == 0.0,
					"under the floor: the position rises, the gravity ramp stops")
		else:
			check(absf(vm.m.f32(f + MotionVM.F_POS + 4) - y0) < 1e-7 and absf(vm.m.f32(f + 0x4380) - 0.004) < 1e-6,
					"over the floor: the gravity ramp grows (%f)" % vm.m.f32(f + 0x4380))
	# B03's FUN_001de678 skips the leg pass FUN_001c7680 for a rung-out fighter (flag 0x33, docs/10 G2): the height correction
	# no longer lifts the slots (regression: the port ran LegIK.solve whatever the flag)
	for rung in [false, true]:
		var vm := _vm()
		var f := MotionVM.P1
		vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		var sp := StagePush.new(vm)
		sp.load_table(BoutHarness.push_table(14), 0x01c00000)
		var gp := GroundPass.new(vm, sp)
		for s in WorldStep.SLOTS:
			var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
			for k in 3:
				vm.m.wf(a + 16 * k + 4 * k, 1.0)
			vm.m.wf(a + 0x34, -0.02 if s == 0 else (0.05 if s in [17, 18, 21, 22] else 1.0))
		vm.m.wf(f + MotionVM.F_POS + 4, -0.02)
		vm.m.w8(f + GroundPass.RING_OUT, int(rung))
		gp.ground(f)
		var c := vm.m.f32(f + GroundPass.CORRECTION)
		var lifted := vm.m.s32(f + LegIK.CB + 4 * 0x30) != 0 and c > 0.0
		var y := vm.m.f32(f + WorldStep.ARRAYS + WorldStep.SLOT * 3 + 0x34)
		if rung:
			check(absf(y - 1.0) < 1e-7, "rung out: no leg pass, the slots stay (%f)" % y)
		else:
			check(lifted and absf(y - (1.0 + c)) < 1e-6, "on the stage: the correction lifts the slots (%f, %f)" % [y, c])


## The ground pass reads the airborne flag 0x20 again at its damping (FUN_001de698 [B03 0x1de678]): the frame that lifts the
## fighter more than 0.2 m over the floor keeps the inertia, the one that puts an airborne one back down damps it.  Regression
## (motion_joints8.json set 1, 2026-12-23): the port damped by the flag of the pass's start, so a body knocked off the ground flew
## with 0.85 of the hit's speed.
func _damping_unit() -> void:
	for rising in [true, false]:
		var vm := _vm()
		var f := MotionVM.P1
		vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		var sp := StagePush.new(vm)
		sp.load_table(BoutHarness.push_table(14), 0x01c00000)
		var gp := GroundPass.new(vm, sp)
		var y0 := 1.0 if rising else -0.1                        # the slots so far over the flat floor, or the feet under it
		for s in WorldStep.SLOTS:
			var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
			for k in 3:
				vm.m.wf(a + 20 * k, 1.0)
			vm.m.wf(a + 0x34, y0 + (0.0 if s == 0 else (0.05 if s in [17, 18, 21, 22] else 1.0)))
		vm.m.wf(f + MotionVM.F_POS + 4, y0)
		vm.m.wf(f + 0x4470, 0.1)
		vm.m.w8(f + 0x2390, int(not rising))
		gp.ground(f)
		var v := vm.m.f32(f + 0x4470)
		check(vm.m.u8(f + 0x2390) == int(rising), "the pass %s the airborne flag" % ("sets" if rising else "clears"))
		check(absf(v - 0.1) < 1e-7 if rising else v < 0.0999, "%s: the inertia %f" % ["the launch" if rising else "the landing", v])


## The integrator's sums round toward zero like the EE's add.s: 7 m out a step of 0.4 of a micrometre outward is lost, the same
## step inward takes a whole float32 step (2^-21 m).  Regression (ai_standard2.json set 1, 2026-12-23): with sums to the nearest
## the fighters drifted 1 mm from the game in 1500 frames, enough for another branch of a script.
func _rounding_unit() -> void:
	const FAR := 7.0
	const STEP := 1.0 / (1 << 21)
	for way: Array in [[4e-7, FAR], [-4e-7, FAR - STEP]]:
		for lerped in [false, true]:
			var vm := _vm()
			var f := MotionVM.P1
			for k in [0, 8]:
				vm.m.wf(f + MotionVM.F_POS + k, FAR)
				if lerped:                                       # the pull to a point: half of twice the step
					vm.m.wf(f + 0x4440 + k, FAR + (2.0 * STEP if way[0] > 0.0 else -2.0 * STEP))
				else:
					vm.m.wf(f + MotionVM.F_INERTIA + k, way[0])
			vm.m.wf(f + 0x4348, 1.0)
			vm.m.wf(f + 0x444c, 0.4)
			if lerped:
				vm.lerp_position(f)
			else:
				vm.integrate(f)
			for k in [0, 8]:
				check(vm.m.f32(f + MotionVM.F_POS + k) == way[1], "%s of %.7f at 7 m: %.7f, want %.7f" % [
						"the pull" if lerped else "the step", way[0], vm.m.f32(f + MotionVM.F_POS + k), way[1]])


## The body push's masses (MotionVM.weight_share + WorldStep.mass, FUN_001e6370): 46 and 80 kg give the channels 7 of
## 92 / 126 and 160 / 126; each fighter pushes with the other's, x 0.5625 in value 0 = 2, x 0.1875 more with flag 0x238b.
func _mass_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	vm.m.w32(o + MotionVM.F_OPP, f)
	vm.m.alloc(0x01900000, 0x20)
	vm.m.w16(0x01900004, 46)
	vm.m.w16(0x01900014, 80)
	for k in 2:
		var fi: int = [f, o][k]
		vm.m.w32(fi + 0x2340, 1)
		vm.m.w32(fi + 0x234c, 0x01900000 + 0x10 * k)
	vm.weight_share(f)
	vm.weight_share(o)
	check(absf(vm.m.f32(f + MotionVM.F_BLEND + 28) - 92.0 / 126.0) < 1e-6, "channel 7 = the weight share x 2")
	var ws := WorldStep.new(vm)
	check(absf(ws.mass(f) - 160.0 / 126.0) < 1e-6, "P1 pushes with P2's share")
	vm.m.w16(o + MotionVM.F_VALUES, 2)
	vm.m.w8(o + 0x238b, 1)
	check(absf(ws.mass(o) - 92.0 / 126.0 * 0.5625 * 0.1875) < 1e-6, "value 0 = 2 and flag 0x238b scale the mass")
	check(absf(vm.m.f32(o + MotionVM.F_BLEND + 4) - ws.mass(o)) < 1e-6, "the mass goes to channel 1")


## The body push keeps the world centres of the spheres it saw (WorldStep.centres, the game's shape objects' +0x30, which
## `body` of a capture holds): centre x the slot's matrix + its origin, by the sphere's place in the owner's list, before the
## push moves the arrays; an inactive sphere leaves a gap.
func _body_centres_unit() -> void:
	var vm := _vm()
	var ws := WorldStep.new(vm)
	for fi in [MotionVM.P1, MotionVM.P2]:
		vm.m.w32(fi + 0xb90, 0)
	var a1 := ws.array_of(MotionVM.P1)
	var rows := [Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)]        # slot 2: a quarter turn about y
	for r in 3:
		for k in 3:
			vm.m.wf(a1 + WorldStep.SLOT * 2 + 16 * r + 4 * k, rows[r][k])
	for k in 3:
		vm.m.wf(a1 + WorldStep.SLOT * 2 + 0x30 + 4 * k, [4.0, 0.0, 0.0][k])
		vm.m.wf(ws.array_of(MotionVM.P2) + WorldStep.SLOT * 1 + 0x30 + 4 * k, [0.0, 1.0, 2.0][k])
	for r in 3:
		vm.m.wf(ws.array_of(MotionVM.P2) + WorldStep.SLOT * 1 + 16 * r + 4 * r, 1.0)
	ws.bodies[MotionVM.P1] = [{center = Vector3(0.1, 0, 0), radius = 0.1, weight = 1.0, slot = 2, index = 5}]
	ws.bodies[MotionVM.P2] = [{center = Vector3(0, 0.5, 0), radius = 0.1, weight = 1.0, slot = 1}]
	ws.body_push(MotionVM.P1, MotionVM.P2, 0.0)
	var c1: Dictionary = ws.centres[MotionVM.P1]
	check(c1.keys() == [5] and (c1[5] as Vector3).distance_to(Vector3(4, 0, -0.1)) < 1e-6, "centre x the slot's rows + origin, under the sphere's place")
	check((ws.centres[MotionVM.P2][0] as Vector3).distance_to(Vector3(0, 1.5, 2)) < 1e-6, "without a place the list position keys it")


## The leash FUN_001e6210 [B03 0x1e5d28] (regression: the port ran no leash and no distance, which turned Night Terror's ring-out
## ray, test_ko_replay.gd): past the distance on the floor (x z only) a fighter moves toward the other by the overshoot x his
## share s1^2 / (s1^2 + s2^2) of the x z root speeds (+0x44b0 / +0x44b8, at least 0.0001), P1 first, then P2 on the moved
## positions; off over the void (flag 0x32) or with battle rule 0x4f on either side.  The match reset FUN_001b0e20 sets the
## distance: 8, or with rule 0x4a on either side the value of P1's side's rule.
func _leash_unit() -> void:
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var setup := func(vm: MotionVM, a: Vector3, b: Vector3, va: Vector3, vb: Vector3) -> void:
		vm.m.w32(p2 + MotionVM.F_OPP, p1)
		vm.m.wf(MotionVM.g(WorldStep.LEASH), RoundFlow.LEASH_DEFAULT)
		for k in 3:
			vm.m.wf(p1 + MotionVM.F_POS + 4 * k, a[k])
			vm.m.wf(p2 + MotionVM.F_POS + 4 * k, b[k])
			vm.m.wf(p1 + 0x44b0 + 4 * k, va[k])
			vm.m.wf(p2 + 0x44b0 + 4 * k, vb[k])
	var pos := func(vm: MotionVM, f: int) -> Vector3:
		return Vector3(vm.m.f32(f + MotionVM.F_POS), vm.m.f32(f + MotionVM.F_POS + 4), vm.m.f32(f + MotionVM.F_POS + 8))
	var both := func(ws: WorldStep) -> void:
		ws.leash(p1)
		ws.leash(p2)
	# 10 m apart on the floor (the 5 m of height do not count); P2 stands still (0.0001), P1's speed 5 (its 100 of y do not count)
	var vm := _vm()
	var ws := WorldStep.new(vm)
	setup.call(vm, Vector3(10, 0, 0), Vector3(0, 5, 0), Vector3(3, 100, 4), Vector3.ZERO)
	both.call(ws)
	check(pos.call(vm, p1).distance_to(Vector3(8, 0, 0)) < 1e-5 and pos.call(vm, p2) == Vector3(0, 5, 0),
			"the mover takes the whole overshoot, x z only (%s / %s)" % [pos.call(vm, p1), pos.call(vm, p2)])
	# equal speeds: P1 takes half of 4 m, then P2 half of the 2 m left
	setup.call(vm, Vector3(0, 0, 12), Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, 1))
	both.call(ws)
	check(pos.call(vm, p1).distance_to(Vector3(0, 0, 10)) < 1e-5 and pos.call(vm, p2).distance_to(Vector3(0, 0, 1)) < 1e-5,
			"P1 then P2 on the moved positions (%s / %s)" % [pos.call(vm, p1), pos.call(vm, p2)])
	# within the distance, over the void, or rule 0x4f on either side: no move
	for k in 4:
		vm = _vm()
		ws = WorldStep.new(vm)
		setup.call(vm, Vector3(0, 0, 7.9 if k == 0 else 12.0), Vector3.ZERO, Vector3(1, 0, 0), Vector3(1, 0, 0))
		if k == 1:
			vm.m.w8(p2 + 0x23a2, 1)
		elif k >= 2:
			BattleRules.add(vm, 1.0, 0, WorldStep.LEASH_RULE, k - 1)
			BattleRules.rebuild(vm)
		both.call(ws)
		check(pos.call(vm, p1).z == EeMem.f(7.9 if k == 0 else 12.0) and pos.call(vm, p2) == Vector3.ZERO,
				"no leash: %s" % ["within 8 m", "flag 0x32", "rule 0x4f on P1's side", "rule 0x4f on P2's side"][k])
	# the distance of the match reset
	vm = _vm()
	vm.m.w8(p1 + MotionVM.F_SLOT, 0)
	var round := RoundFlow.new(vm, RoundFlow.ROUND_TIME, RoundFlow.FIGHT_COUNT, false)
	vm.m.wf(MotionVM.g(WorldStep.LEASH), 0.0)
	round.leash_reset()
	check(vm.m.f32(MotionVM.g(WorldStep.LEASH)) == 8.0, "the match reset's distance: 8 m")
	BattleRules.add(vm, 5.0, 3, RoundFlow.LEASH_RULE, 3)
	BattleRules.rebuild(vm)
	round.leash_reset()
	check(vm.m.f32(MotionVM.g(WorldStep.LEASH)) == 5.0, "rule 0x4a: its value (%s)" % vm.m.f32(MotionVM.g(WorldStep.LEASH)))

## FUN_001e50b8's look targets: value 7 / 8 = 2 look at the camera (the render context +0x480, MotionVM.camera_eye); value 1
## looks at the opponent's head (slot 5), except in the first 80 frames of the match-end window for the human player's fighter.
func _look_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	vm.m.w32(f + MotionVM.F_OPP, o)
	for a in [0x5350, 0x3d90, 0x3db8]:
		vm.m.w32(f + a, 5 if a == 0x5350 else 1)
	vm.m.w32(o + 0x2340, 1)
	vm.m.w32(o + 0xb90, 0)
	var head := o + MotionVM.MATRIX_ARRAYS + MotionVM.LOOK_HEAD_SLOT * 0x40 + 0x30
	for k in 3:
		vm.m.wf(head + 4 * k, [1.0, 1.5, 0.0][k])
	vm.camera_eye = Vector3(0, 2, 5)
	vm.m.w16(f + 0x2582, 2)
	vm.m.w16(f + 0x2584, 2)
	vm.look_flags(f)
	var at := func(a: int) -> Vector3: return Vector3(vm.m.f32(a), vm.m.f32(a + 4), vm.m.f32(a + 8))
	check(at.call(f + 0x44f0) == Vector3(0, 2, 5) and at.call(f + 0x44c0) == Vector3(0, 2, 5), "mode 2: head and eyes at the camera")
	check(vm.m.s16(f + 0x1d80) == 1 and vm.m.u8(f + MotionVM.F_FLAGS + 0x18) == 1, "mode 2: both on")
	vm.m.w16(f + 0x2582, 1)
	vm.m.w16(f + 0x2584, 1)
	vm.m.w32(MotionVM.g(MotionVM.G_END_LOOK), 1)
	vm.m.w32(MotionVM.g(MotionVM.G_HUMAN), f)
	vm.m.w32(MotionVM.g(MotionVM.G_END_FRAME), 0x4f)
	vm.look_flags(f)
	check(at.call(f + 0x4500) == Vector3(0, 2, 5) and at.call(f + 0x44d0) == Vector3(0, 2, 5), "the human's first 80 end frames: the camera")
	vm.m.w32(MotionVM.g(MotionVM.G_END_FRAME), 0x50)
	vm.look_flags(f)
	check(at.call(f + 0x4500) == Vector3(1, 1.5, 0) and at.call(f + 0x44d0) == Vector3(1, 1.5, 0), "then the opponent's head")
	vm.m.w32(MotionVM.g(MotionVM.G_HUMAN), o)
	vm.m.w32(MotionVM.g(MotionVM.G_END_FRAME), 0x3c)
	vm.look_flags(f)
	check(at.call(f + 0x4500) == Vector3(1, 1.5, 0), "the other side: 60 frames")


## Two fighters exactly on a line (set 0 frame 3 of shake_slams1.json): the EE's arc tangent of a quarter turn falls half an ulp
## short, so P1 at facing -1/4 bears +2^-26 on P2 and P2 at +1/4 bears -2^-26 on P1, whose sign sets the flags 0xb / 0x2e
## (regression: 0 from the host's atan2, P2's flags off).  FUN_001e8120's bearing and the slam's turn round the same way.
func _line_unit() -> void:
	var vm := _vm()
	vm.m.alloc(0x01a00000, 0x100)
	var at := {MotionVM.P1: [-2.5999999, -0.25, 0x32800000], MotionVM.P2: [-4.5999999, 0.25, 0xb2800000]}
	for f: int in at:
		vm.m.w32(f + 0x234c, 0x01a00000)
		vm.m.w32(f + MotionVM.F_OPP, MotionVM.P1 + MotionVM.P2 - f)
		vm.m.wf(f + 0x2608, 1.0)
		vm.m.wf(f + 0x260c, 1.0)
		vm.m.wf(f + 0x4450, at[f][0])
		vm.m.wf(f + 0x43d4, at[f][1])
	for f: int in at:
		vm.relation(f)
		check(vm.m.u32(f + 0x3b34) == int(at[f][2]) and vm.m.u32(f + 0x3b38) == int(at[f][2]) and vm.m.f32(f + 0x3b30) == 2.0,
				"on a line: bearing %08x, as the game's %08x" % [vm.m.u32(f + 0x3b34), at[f][2]])
		vm.bearing_flags(f)
		for flag in [0xb, 0x2e]:
			check(vm.m.u8(f + MotionVM.F_FLAGS + flag) == int(f == MotionVM.P2), "on a line: flag 0x%x of P2 alone" % flag)
	var row := MotionVM.P1 + 0x5550 + vm.m.s32(MotionVM.P1 + 0xb90) * 0x4000
	vm.m.wf(row, 1.0)
	check(MotionCmd.bearing(vm, MotionVM.P1, 1) == StagePush._turns(1.0, 0.0) and MotionCmd.bearing(vm, MotionVM.P1, 1) < 0.25,
			"FUN_001e8120 / FUN_001bf960: a quarter turn falls short too (%s)" % MotionCmd.bearing(vm, MotionVM.P1, 1))


## sc3_hit_resolve_contacts / sc3_guard_decide (HitResolve): P1 defends against P2's attack record (mask bit 3, flags 9 = a
## high-mid hit, height 1): standing in guard stance 1 it guards (class 0xb, code 6 on the first contact); without a stance a
## standing defender takes a high attack (flags & 1: pass 4, code 1 on every contact); no attack gives 0 (0xf with +0x494).
## FUN_001d92c0's hit side and FUN_001c5f00's root yaw (06-combat-logic.md 8.0.9, formats/animation.md 2.3).
func _side_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	vm.m.alloc(0x01a00000, 0x100)
	vm.m.w16(0x01a00000 + 0x24, 0)                              # character info: row 0, row 1 with flag 0x13 / 0x22
	vm.m.w16(0x01a00000 + 0x26, 1)
	for fi in [f, o]:
		vm.m.w32(fi + 0x234c, 0x01a00000)
		vm.m.wf(fi + 0x2608, 1.0)
		vm.m.wf(fi + 0x260c, 1.0)
	vm.m.w32(f + MotionVM.F_OPP, o)
	vm.m.wf(o + 0x4458, 2.0)                                     # straight ahead: bearing 0
	vm.m.wf(f + 0x16f4, -0.1)                                    # relative bearing 0.1: bucket 12
	vm.relation(f)
	check(is_equal_approx(vm.m.f32(f + 0x3b38), 0.1) and vm.m.s32(f + 0x3b4c) == 0, "bearing 0.1 on row 0: front")
	check(vm.m.u32(f + 0x4398) == MotionVM.g(MotionVM.SIDE_TABLE_AT), "+0x4398 = row 0")
	vm.m.w8(f + 0x2373, 1)
	vm.relation(f)
	check(vm.m.s32(f + 0x3b4c) == 2, "bearing 0.1 on row 1 (flag 0x13): left")
	vm.m.w8(f + 0x2373, 0)
	vm.m.wf(f + 0x16f4, 0.4625)                                  # -0.4625: q = -1894, >> 7 = -15 -> bucket 30
	vm.relation(f)
	check(vm.m.s32(f + 0x3b4c) == 3, "bearing -0.46: back")
	_line_unit()
	vm.m.wf(f + 0x16f4, -0.1)
	vm.m.w8(f + 0x2384, 1)
	vm.m.w16(f + 0x2586, 2)
	vm.relation(f)
	check(vm.m.s32(f + 0x3b4c) == 3, "thrown (+0x2586 2): the side stays")
	# the root yaw: layer 0 sets, layer 1 (slot 1 in its mask) blends by its slot-1 weight, unwrapped toward the new value
	var yaws := {7: 0.4, 8: 0.3}
	vm.root_keys = func(_pack: int, idx: int) -> RootKeys:
		return RootKeys.made([Vector3.ZERO], [yaws[idx]]) if yaws.has(idx) else null
	vm.root_base = func(_pack: int, idx: int) -> float: return 0.5 if idx == 7 else 0.0
	var l0 := f + MotionVM.F_LAYERS
	var l1 := l0 + MotionVM.PL_SIZE
	vm.m.w32(l0 + 4, 7)
	vm.m.w64(l0 + 0x10, 0x7ffffe)
	vm.m.wf(l0 + 0x94, 0.05)
	vm.m.w32(l1 + 4, 8)
	vm.m.w64(l1 + 0x10, 1)
	vm.m.wf(l1 + 0x18, 0.5)
	vm.m.wf(l1 + 0x94, 0.3)
	vm.pose_yaw(f)
	check(is_equal_approx(vm.m.f32(f + 0x16f0), 0.1) and is_equal_approx(vm.m.f32(f + 0x16f4), -0.225),
		"root yaw: wrap(0.9) = -0.1 blended half with 0.3; with +0x94: -0.05 and -0.4 -> -0.225")
	check(is_equal_approx(vm.m.f32(l0 + 0x9c), -0.1) and is_equal_approx(vm.m.f32(l1 + 0x9c), 0.3),
		"each layer in use keeps the yaw a of its own clip: -0.1 (layer 0), 0.3 (layer 1; regression: 0.1, the blended one)")
	yaws[8] = 0.35
	yaws[7] = 0.05                                             # layer 0: 0.55 -> -0.45; layer 1: 0.35, the old -0.45 -> 0.55
	vm.m.wf(l0 + 0x94, 0.0)
	vm.m.wf(l1 + 0x94, 0.0)
	vm.pose_yaw(f)
	check(is_equal_approx(vm.m.f32(f + 0x16f0), 0.45), "root yaw: -0.45 blended half with 0.35 across the wrap = 0.45 (not -0.05)")
	vm.m.w64(l1 + 0x10, 2)
	vm.pose_yaw(f)
	check(is_equal_approx(vm.m.f32(f + 0x16f0), -0.45), "root yaw: a layer without slot 1 keeps layer 0's")
	check(is_equal_approx(vm.m.f32(l1 + 0x9c), 0.35), "... and still stores its own clip's")
	# the clocks on the EE's FPU: 0.2 a frame passes frame 1 in six steps (regression: five, a clash's slow-down a frame short)
	var c := MotionVM.ch(f, 0)
	vm.m.w16(c + 0x48, 1)
	vm.m.wf(c + 8, 0.0)
	vm.m.wf(c + 0x10, 30.0)
	vm.m.wf(f + 0x3a38, 1.0)
	vm.m.wf(c + 0x30, 0.2)
	for a in [0x38, 0x3c, 0x40]:
		vm.m.wf(c + a, 0.0)
	for _i in 5:
		vm.advance_channel(f, c)
	check(vm.m.f32(c + 8) < 1.0 and vm.m.u32(c + 8) == 0x3f7fffff, "five steps of 0.2: 0.99999994 (0x%x)" % vm.m.u32(c + 8))


## HitShapes (FUN_001b8600 and the constructors, formats/model.md 7.1) on a sphere, a two-point shape and a triangle; and the
## body push's set from the executable's table (regression: the viewer took the fighter's CHAR chunk 1, which the game never
## reads and which differs from the table in 338 of 380 packages).
func _shapes_unit() -> void:
	var m := EeMem.new()
	var r := PackedByteArray()
	r.resize(0x20 + 0x28 + 0x30 + 4)
	r.encode_u16(2, 6)
	for c in 6:                                         # sphere: centre 1 2 3, radius 0.5, weight 0.25, slot 9
		r.encode_float(8 + 4 * c, [1.0, 2.0, 3.0, 0.5, 0.25, 0.0][c])
	r.encode_u32(0x1c, 9)
	r.encode_s16(0x20, 1)                               # two points on slots 4 / 7, id 21
	r.encode_u16(0x22, 21)
	r.encode_float(0x28, 1.5)
	r.encode_u32(0x34, 4)
	r.encode_float(0x38, -1.5)
	r.encode_u32(0x44, 7)
	r.encode_s16(0x48, 2)                               # triangle on slot 3, id 40
	r.encode_u16(0x4a, 40)
	r.encode_float(0x50, 0.1)
	r.encode_float(0x5c, 0.2)
	r.encode_float(0x68, 0.3)
	r.encode_u32(0x74, 3)
	r.encode_s16(0x78, -1)
	r.encode_u16(0x7a, 2)                               # the terminator's id counts too (the loop reads it)
	var o := 0x02000000
	m.alloc(o, 0x400)
	var size := HitShapes.build(m, r, 0x02100000, o + 0x210, o + 0x20c, o + 0x214)
	var a := 0x02100000
	check(size == 0x60 + 0x90 + 0x90 and m.u32(o + 0x214) == size and m.u32(o + 0x210) == a, "the list's head and size")
	check(m.s32(o + 0x20c) == 41, "the layer count: the largest id read after a record + 1 (%d)" % m.s32(o + 0x20c))
	check(m.u64(a) == 1 << 6 and m.u16(a + 0xc) == 1 and m.u8(a + 0xe) == 0 and m.u8(a + 0xf) == 6 and m.u32(a + 0x18) == 0x4b2718,
			"the sphere's id bit, activity, kind, layer, vtable")
	check(m.f32(a + 0x24) == 2.0 and m.f32(a + 0x2c) == 1.0 and m.f32(a + 0x50) == 0.5 and m.f32(a + 0x54) == 0.5
			and m.f32(a + 0x58) == 0.25 and m.u32(a + 0x5c) == 9, "the sphere's centre, radii, weight and slot")
	check(m.u32(a + 0x10) == a + 0x60 and m.s32(a + 0x14) == 0x60 and m.u32(a + 0x60 + 0x10) == a + 0xf0
			and m.u32(a + 0xf0 + 0x10) == 0, "the links +0x10 / +0x14")
	var b := a + 0x60
	check(m.f32(b + 0x20) == 1.5 and m.f32(b + 0x30) == -1.5 and m.f32(b + 0x3c) == 1.0 and m.u32(b + 0x80) == 4
			and m.u32(b + 0x84) == 7 and m.u32(b + 0x18) == 0x4b26e0, "the two points and their slots")
	var t := a + 0xf0
	check(is_equal_approx(m.f32(t + 0x20), 0.1) and is_equal_approx(m.f32(t + 0x30), 0.2) and is_equal_approx(m.f32(t + 0x40), 0.3)
			and m.f32(t + 0x4c) == 1.0 and m.u32(t + 0x80) == 3 and m.u8(t + 0xf) == 40, "the triangle")
	var f := MotionVM.P1
	m.alloc(f, MotionVM.FIGHTER_SIZE)
	HitShapes.setup(m, f, PackedByteArray([0xff, 0xff, 0, 0]), 0x02200000)
	var body := m.u32(f + 0x3df0 + 0x200)
	check(m.s32(f + 0x3df0 + 0x208) == 16 and m.u32(f + 0x3df0 + 0x204) == 0x660 and m.f32(body + 0x54) == EeMem.f(0.135)
			and m.u32(body + 0x5c) == 5, "the body set: 17 spheres of the executable's table, count 16, size 0x660 (the captures)")
	check(m.u32(f + 0x3df0 + 0x210) == 0, "no weapon records: no hit shapes")
	var bs := HitShapes.body_spheres()
	check(bs.size() == 17 and bs[1].slot == 3 and bs[1].radius == EeMem.f(0.183), "the body push's spheres")


## Every captured shape list is what HitShapes builds: +0x200 from the executable's table, +0x210 from one WEAP chunk 1 of
## SC3_A5_DIR, all but the words the hit test writes every frame (+0xc activity, +0x30 .. +0x7c the moved points, +0x50 the
## grown radius of layers 6 / 7) and those no constructor writes (+0x1c, +0x88, +0x8c).
func _shapes_capture(cap: Dictionary, a5_dir: String) -> void:
	var weapons := {}                                   # distinct WEAP chunk 1 tables (29 on the DVD)
	for fn in DirAccess.get_files_at(a5_dir):
		var fa := FileAccess.open(a5_dir.path_join(fn), FileAccess.READ) if fn.ends_with(".bin") else null
		if fa == null or fa.get_length() < 16 or fa.get_32() != 6:
			continue
		var head := fa.get_buffer(12)
		fa.seek(head.decode_u32(4))
		var c1 := fa.get_buffer(head.decode_u32(8) - head.decode_u32(4))
		weapons[c1.hex_encode()] = c1
	var lists := 0
	var off := 0
	for set in cap.tables:
		for side in set:
			var shapes: Dictionary = (side as Dictionary).get("shapes", {})
			for key in ["0x200", "0x210"]:
				var got: Array = shapes.get(key, [])
				if got.is_empty():
					continue
				lists += 1
				var cands: Array = [HitShapes.body_records()] if key == "0x200" else weapons.values()
				var best := -1
				for rec in cands:
					if _record_count(rec) != got.size():
						continue
					var m := EeMem.new()
					m.alloc(0x100, 0x20)
					HitShapes.build(m, rec, int(got[0][0]), 0x100, 0x104, 0x108)
					var diff := 0
					for e in got:
						var want := Marshalls.base64_to_raw(e[1])
						var at := int(e[0])
						var sphere := want[0xe] == 0                # the copies are 0x90 bytes; a sphere is 0x60
						var n := mini(int(HitShapes.OBJ_SIZE.get(want[0xe], want.size())), want.size())
						if not m.has(at, n):
							diff = 1 << 20
							break
						for i in range(0, n, 4):
							var runtime := i == 0xc or i == 0x1c or (i >= 0x30 and i <= 0x50 if sphere else i >= 0x40 and i < 0x80 or i >= 0x88)
							if not runtime and m.u32(at + i) != want.decode_u32(i):
								diff += 1
					if best < 0 or diff < best:
						best = diff
				if best != 0:
					off += 1
	if lists == 0:
		print("shape list check skipped (the capture holds no shape lists: tools/motion_capture.py --world)")
		return
	print("shape lists: %d captured, %d not built byte for byte" % [lists, off])
	check(off == 0, "every captured shape list is built by HitShapes")


static func _in_ranges(ranges: Array, off: int) -> bool:
	for r in ranges:
		if off >= int(r[0]) and off < int(r[1]):
			return true
	return false


static func _record_count(rec: PackedByteArray) -> int:
	var n := 0
	var o := 0
	while o + 4 <= rec.size() and HitShapes.REC_SIZE.has(rec.decode_s16(o)):
		o += HitShapes.REC_SIZE[rec.decode_s16(o)]
		n += 1
	return n


## The capture check's shape copies overlap (0x90 bytes, spheres 0x60 apart): the activity of every shape must read back as
## loaded from `act`, also where the previous copy covers it.
func _hit_load_unit() -> void:
	var vm := _vm()
	var a := 0x01b00000
	var tables := []
	for k in 2:
		var shp := []
		for i in 3:
			var b := PackedByteArray()
			b.resize(0x90)
			b.encode_u16(0xc, 1)                                 # the per-bout copy: active, and so its dump of the next shape
			b.encode_u16(0x6c, 1)
			b.encode_u32(0x10, a + 0x60 * (i + 1) if i < 2 else 0)
			shp.append([a, Marshalls.raw_to_base64(b)])
			a += 0x60
		a += 0x100
		tables.append({shapes = {"0x210": shp}})
	hit_last = ""
	_hit_load(vm, tables, 0, 1, ["010000000000000001000000", "000000000100000000000000"])
	var got := []
	for k in 2:
		for e in tables[k].shapes["0x210"]:
			got.append(vm.m.u16(int(e[0]) + 0xc))
	check(got == [1, 0, 1, 0, 1, 0], "the frame's activity reads back under the overlapping copies: %s" % [got])
	vm.m.wf(0x01b00000 + 0x50, 0.25)                             # a radius HitTest._low set in this step ...
	_hit_save(vm, tables, 0, 1)
	var next := _vm()
	_hit_load(next, tables, 0, 2, [])
	check(next.m.f32(0x01b00000 + 0x50) == 0.25, "... is the next step's, not the copy's")
	hit_last = ""
	_hit_ends_unit()


## Regression: the free run started on the per-bout copy's end points of the capsules (any frame's), so its first step swept them across
## the arena and touched: `_hit_shapes` puts the last frame's there, in the pair the next step does not write.
func _hit_ends_unit() -> void:
	var vm := _vm()
	var arrays := []
	for k in 2:
		var s := 0x01b00000 + 0x100 * k
		var b := PackedByteArray()
		b.resize(0x90)
		b.encode_u8(0xe, HitTest.CAPSULE)
		for c in 3:
			b.encode_float(0x20 + 4 * c, 1.0)
			b.encode_float(0x30 + 4 * c, 2.0)
			for pair in 4:
				b.encode_float(0x40 + 0x10 * pair + 4 * c, 99.0)
		vm.m.add(s, b)
		vm.m.w32([MotionVM.P1, MotionVM.P2][k] + WorldStep.OWNER + HitTest.LIST, s)
		var a := 0x01b10000 + 0x100 * k
		vm.m.alloc(a, 0x40)
		for c in 3:
			vm.m.wf(a + 0x14 * c, 1.0)
			vm.m.wf(a + 0x30 + 4 * c, 10.0 * (k + 1))
		arrays.append(a)
	for toggle in 2:
		vm.m.w32(MotionVM.g(HitTest.TOGGLE), toggle)
		_hit_shapes(vm, arrays, HitTest.new(vm, null))
		check(vm.m.u32(MotionVM.g(HitTest.TOGGLE)) == toggle, "the captured toggle stays")
		for k in 2:
			var a := 0x01b00040 + 0x100 * k + 0x20 * toggle
			check(vm.m.v3(a) == Vector3.ONE * (10 * k + 11) and vm.m.v3(a + 0x10) == Vector3.ONE * (10 * k + 12),
					"P%d's capsule starts from its last frame's end points: %s %s" % [k + 1, vm.m.v3(a), vm.m.v3(a + 0x10)])
			for o in [0, 0x10]:
				vm.m.put_v3(a + o, Vector3.ONE * 99.0)


## HitReact's reaction-table lookup by hit side and the damage pool (06-combat-logic.md 8.0.9).
## FUN_001e6838 (A10 0x1e6838): Ivy's value 4 = 8 -> mode 2 at weight 1, other values ease the weight by 0.05 in mode 1; Maxi
## holds weight 1 while flag 3 is set; Mitsurugi gets mode 0; nothing without a weapon object or in scene 0xb.
func _spring_mode_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var hr := HitReact.new(vm)
	vm.m.w16(f + 0x2324, 0xb)
	vm.m.w16(f + MotionVM.F_VALUES + 8, 8)
	hr.spring_modes(f)
	check(vm.m.s32(f + HitReact.SPRING_MODE) == 0, "no weapon object: untouched")
	vm.m.alloc(0x01a10000, 0x100)
	vm.m.w32(f + 0x22d4, 0x01a10000)
	hr.spring_modes(f)
	check(vm.m.s32(f + HitReact.SPRING_MODE) == 2 and vm.m.f32(f + HitReact.SPRING_WEIGHT) == 1.0, "Ivy, value 4 = 8: mode 2, weight 1")
	vm.m.w16(f + MotionVM.F_VALUES + 8, 2)
	hr.spring_modes(f)
	check(vm.m.s32(f + HitReact.SPRING_MODE) == 1 and is_equal_approx(vm.m.f32(f + HitReact.SPRING_WEIGHT), 0.95)
		and vm.m.u16(0x01a10000 + 0x6a) == 0x10, "value 4 = 2: mode 1, the weight eases by 0.05, the weapon object's +0x6a = 0x10")
	vm.m.w16(f + 0x2324, 4)
	vm.m.w8(f + MotionVM.F_FLAGS + 3, 1)
	hr.spring_modes(f)
	check(vm.m.s32(f + HitReact.SPRING_MODE) == 1 and vm.m.f32(f + HitReact.SPRING_WEIGHT) == 1.0, "Maxi with flag 3: weight 1")
	vm.m.w16(f + 0x2324, 1)
	hr.spring_modes(f)
	check(vm.m.s32(f + HitReact.SPRING_MODE) == 0, "Mitsurugi: mode 0")
	vm.m.w32(MotionVM.g(0x41ad08), 0xb)
	vm.m.w16(f + 0x2324, 0xb)
	hr.spring_modes(f)
	check(vm.m.s32(f + HitReact.SPRING_MODE) == 0, "scene 0xb: untouched")


## Command 3002 and FUN_001e9258: a ramp of buki_1's y scale to 2 over 4 frames, then at once back to 1 (A10 0x178364 / 0x1e9258).
func _weapon_scale_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm.m.w32(f + 0x26ec, f + 0x26f0)
	vm.m.wf(f + 0x26f0 + 0x1c, 1.0)
	for i in 2:
		for c in 4:
			vm.m.wf(f + 0x52f0 + 0x10 * i + 4 * c, 1.0)
			vm.m.wf(f + 0x5330 + 0x10 * i + 4 * c, 1.0)
	var hr := HitReact.new(vm)
	var two := 0x4000                                            # 2.0 as a half float
	MotionCmd.bone_param(vm, f, PackedInt32Array([3002, 1, 1, two, 4]))
	check(is_equal_approx(vm.m.f32(f + 0x5314), 0.25) and is_equal_approx(vm.m.f32(f + 0x5334), 2.0), "the step 1/4 toward 2")
	var ys := []
	for k in 5:
		hr.weapon_scales(f)
		ys.append(vm.m.f32(f + 0x1664))
	check(ys == [1.25, 1.5, 1.75, 2.0, 2.0] and vm.m.f32(f + 0x5314) == 0.0, "eased to the target, the step cleared (%s)" % [ys])
	check(vm.m.f32(f + 0x1660) == 1.0 and vm.m.f32(f + 0x1660 + 0x10 * 5) == 1.0, "the other components and slots stay 1")
	MotionCmd.bone_param(vm, f, PackedInt32Array([3002, 1, 1, 0x3c00, 0]))
	hr.weapon_scales(f)
	check(vm.m.f32(f + 0x1664) == 1.0, "at once back to 1")


## SUBSTATE_IS (query 0x17), its opponent form (0x89) and the full-word form (0x8e) over every variant the game's setter can store
## (k 0 .. 25, info +0x10 = 26).  B03 0x18d350 and A10 0x18d130 compare `k & 7` literally, so v = 8, 16 and 24 (the common pack 0000's
## "even group" tests: 0 | 8 | 16 | 24) never match, and a k with k & 7 in 2 .. 5 matches neither v = 0 nor v = 1 (docs/04 2.2.1).
func _substate_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	vm.m.w32(f + MotionVM.F_OPP, o)
	var bad := []
	for k in 26:
		vm.m.w16(f + 0x232e, k)
		vm.m.w16(o + 0x232e, 25 - k)
		for v in 33:
			var own := MotionQuery.query(vm, f, 2, PackedInt32Array([0x17, v]))
			var opp := MotionQuery.query(vm, f, 2, PackedInt32Array([0x89, v]))
			var full := MotionQuery.query(vm, f, 2, PackedInt32Array([0x8e, v]))
			if own != int(v == (k & 7)) or opp != int(v == ((25 - k) & 7)) or full != int(v == k):
				bad.append("k %d v %d: %d / %d / %d" % [k, v, own, opp, full])
	check(bad.is_empty(), "SUBSTATE_IS / opponent / full word over k 0 .. 25 and v 0 .. 32 (%s)" % [bad.slice(0, 4)])
	vm.m.w16(f + 0x232e, 9)
	check(MotionQuery.query(vm, f, 2, PackedInt32Array([0x17, 1])) == 1 and MotionQuery.query(vm, f, 2, PackedInt32Array([0x17, 9])) == 0,
			"k = 9 is the costume-B branch (v = 1), the v = 9 test never matches")
	vm.m.w16(f + 0x232e, 3)
	check(MotionQuery.query(vm, f, 2, PackedInt32Array([0x17, 0])) == 0 and MotionQuery.query(vm, f, 2, PackedInt32Array([0x17, 1])) == 0,
			"k = 3 (colour 1 of costume B) takes neither the v = 0 nor the v = 1 branch")


## Queries 0xfa1 / 0xfa3 / 0xfa2 / 0xfa7 / 0xfa8 on the event clock (A10 0x41a890, FUN_002906f0): the script time t frames is 5t clock
## units, the window is the step lo < 5t <= hi from the previous clock to now; 0x7fff is an open bound.
func _event_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var ev := MotionVM.g(MotionQuery.EVENT)
	var q := func(id: int, args: Array) -> int:
		return MotionQuery.query(vm, f, args.size() + 1, PackedInt32Array([id] + args))
	# a bout: no scene runs, the block is 0, only the open bound holds
	check(q.call(0xfa1, [0]) == 0 and q.call(0xfa1, [1]) == 0 and q.call(0xfa1, [0x7fff]) == 1, "bout: 0xfa1 holds only for 0x7fff")
	check(q.call(0xfa1, [0x7fff, 0x7fff]) == 1 and q.call(0xfa1, [1, 2]) == 0, "bout: the two-bound form")
	check(q.call(0xfa1, []) == 0 and q.call(0xfa1, [1, 2, 3]) == 0, "0xfa1 with no time or three times: 0")
	# a scene step from clock 45 (frame 9) to 50 (frame 10)
	vm.m.w32(ev, 50)
	vm.m.w32(ev + MotionQuery.EVENT_PREV, 45)
	var hits := []
	for t in range(7, 13):
		hits.append(q.call(0xfa1, [t]))
	check(hits == [0, 0, 0, 1, 0, 0], "frame 10 falls in the step 45 .. 50, frame 9 does not (%s)" % [hits])
	check(q.call(0xfa3, [10]) == 1 and q.call(0xfa3, [9]) == 0, "0xfa3 is the same window")
	check(q.call(0xfa1, [5, 11]) == 1 and q.call(0xfa1, [5, 9]) == 0 and q.call(0xfa1, [11, 20]) == 0, "spans: 5 .. 11 overlaps, 5 .. 9 and 11 .. 20 do not")
	check(q.call(0xfa1, [0x7fff, 10]) == 1 and q.call(0xfa1, [3, 0x7fff]) == 1 and q.call(0xfa1, [11, 0x7fff]) == 0, "open bounds of a span")
	# the clocks are taken in order: a backward step (prev above now) is the same window
	vm.m.w32(ev, 45)
	vm.m.w32(ev + MotionQuery.EVENT_PREV, 50)
	check(q.call(0xfa1, [10]) == 1 and q.call(0xfa1, [9]) == 0, "lo / hi are the two clocks in order")
	# 0xfa7: the clock in frames, truncated toward zero; negative clocks too
	vm.m.w32(ev, 49)
	check(q.call(0xfa7, []) == 9, "0xfa7: 49 / 5 = 9")
	vm.m.w32(ev, -7)
	check(q.call(0xfa7, []) == -1, "0xfa7: -7 / 5 = -1 (C truncation)")
	# 0xfa2: the phase byte, 0xfa8: the flag byte (argc 1 only)
	vm.m.w8(ev + MotionQuery.EVENT_PHASE, 3)
	vm.m.w8(ev + MotionQuery.EVENT_FLAG, 0xff)
	check(q.call(0xfa2, []) == 3 and q.call(0xfa2, [3]) == 1 and q.call(0xfa2, [2]) == 0 and q.call(0xfa2, [3, 3]) == 0, "0xfa2: read / compare the phase")
	check(q.call(0xfa8, []) == 0xff and q.call(0xfa8, [1]) == 0, "0xfa8: the flag byte, unsigned; argc 2 answers 0")
	# fighter 0 (an event script, sc3_mscript_start(0, ...)): the query acts on the event block's fighter +0x1c (B03 0x18d130's
	# entry).  Regression: it read the opponent at address 0x22cc and wrote the last call at 0x426e (EeMem's misses).
	vm.m.w32(ev + MotionQuery.EVENT_FIGHTER, f)
	vm.m.w16(f + 0x232e, 2)
	var misses := EeMem.missing.size()
	var via0 := MotionQuery.query(vm, 0, 2, PackedInt32Array([0x17, 2]))
	check(via0 == 1 and vm.m.u16(f + MotionVM.F_LAST_CALL) == 0x17 and EeMem.missing.size() == misses,
			"fighter 0: the event block's fighter answers 0x17 and takes the last call (%d, 0x%x)" % [via0, vm.m.u16(f + MotionVM.F_LAST_CALL)])
	check(vm.unknown.is_empty(), "the event queries are ported, nothing logged (%s)" % [vm.unknown.keys()])


## Command 4023 (MotionCmd.event_word, B03 sc3_cmd_exec case 0xfb7): with two arguments the event block's s16 +0x28 + 2 x the
## fighter's side (+0x22c0) := v; other counts write nothing.  It runs in the port (it was handed to on_effect before).
func _event_word_unit() -> void:
	var vm := _vm()
	var m := vm.m
	var ev := MotionVM.g(MotionQuery.EVENT)
	var p2 := MotionVM.P2
	vm.init_channels(p2)
	m.w8(p2 + MotionVM.F_SLOT, 1)
	var hooked := []
	vm.on_effect = func(_f: int, id: int, _a: PackedInt32Array) -> void: hooked.append(id)
	var cmd := func(f: int, args: Array) -> void:
		vm._set_context(f, MotionVM.ch(f, 0))
		MotionCmd.exec(vm, f, args.size() + 1, PackedInt32Array([4023] + args))
	cmd.call(MotionVM.P1, [0x1234])
	check(m.s16(ev + 0x28) == 0x1234 and m.s16(ev + 0x2a) == 0, "4023: side 0 writes the word +0x28")
	cmd.call(p2, [-2])
	check(m.s16(ev + 0x2a) == -2 and m.s16(ev + 0x28) == 0x1234, "4023: side 1 writes +0x2a, an s16, and leaves side 0's")
	cmd.call(MotionVM.P1, [])
	cmd.call(MotionVM.P1, [7, 8])
	check(m.s16(ev + 0x28) == 0x1234, "4023: one or three arguments write nothing")
	check(m.u32(ev) == 0 and m.u32(ev + 0x24) == 0 and m.u32(ev + 0x2c) == 0, "4023: the clock and the neighbours untouched")
	check(hooked.is_empty() and vm.unknown.is_empty(), "4023 runs in the port: no on_effect, nothing logged (%s, %s)" % [hooked, vm.unknown.keys()])
	# fighter 0 (an event script): the command acts on the event block's fighter +0x1c (B03 0x174e18's entry), a scene command
	# still goes out as fighter 0's (Bout.on_event).  Regression: the last call was written at address 0x426e.
	m.w32(ev + MotionQuery.EVENT_FIGHTER, p2)
	var misses := EeMem.missing.size()
	var whose := []
	vm.on_effect = func(f: int, id: int, _a: PackedInt32Array) -> void: whose.append([f, id])
	MotionCmd.exec(vm, 0, 2, PackedInt32Array([4023, 77]))
	MotionCmd.exec(vm, 0, 3, PackedInt32Array([4006, 10, 0]))
	check(m.s16(ev + 0x2a) == 77 and m.u16(p2 + MotionVM.F_LAST_CALL) == 4006 and whose == [[0, 4006]] and EeMem.missing.size() == misses,
			"fighter 0: 4023 writes the event fighter's side word, 4006 goes out as fighter 0's (%d, %d, %s)" % [
			m.s16(ev + 0x2a), m.u16(p2 + MotionVM.F_LAST_CALL), whose])


## Query 0x1b (MotionQuery.LANGUAGE): the language word is an s16 (`lh` at B03 0x41977c), so the halfword after it does not count;
## 0, the arcade's, answers 0.
func _language_unit() -> void:
	var vm := _vm()
	var at := MotionVM.g(MotionQuery.LANGUAGE)
	var q := func() -> int:
		return MotionQuery.query(vm, MotionVM.P1, 1, PackedInt32Array([0x1b]))
	check(q.call() == 0, "query 0x1b: language 0 answers 0")
	vm.m.w16(at + 2, 0x100)
	check(q.call() == 0, "query 0x1b reads an s16: the next halfword does not count")
	vm.m.w16(at, 1)
	check(q.call() == 1, "query 0x1b: another language answers 1")
	check(vm.unknown.is_empty(), "query 0x1b is ported, nothing logged (%s)" % [vm.unknown.keys()])


## Queries 0x3e8 / 0x3e9 (B03 0x213978 / 0x213ad0): a cycle 1 .. limit per key, moved on once a VSync count (the stamp is shared by all
## askers of a query: the second asker of a frame reads its own counter as it was, 0xf before its first step).
func _cycle_unit() -> void:
	var vm := _vm()
	var m := vm.m
	var f := MotionVM.P1
	var vs := MotionVM.g(0x399590)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.alloc(0x01a00000, 0x100)
	var ask := func(q: int, who: int, tick: int) -> int:
		m.w32(vs, tick)
		return MotionQuery.query(vm, who, 1, PackedInt32Array([q]))
	m.w16(f + 0x2320, 1)
	m.w16(f + 0x2322, 1)                                 # Mitsurugi: limits 3 (0x3e8) and 4 (0x3e9)
	var a := []
	var b := []
	for t in range(1, 8):
		a.append(ask.call(0x3e8, f, t))
		b.append(ask.call(0x3e9, f, t))
	check(a == [1, 2, 3, 1, 2, 3, 1] and b == [1, 2, 3, 4, 1, 2, 3], "the cycles of Mitsurugi: 1 2 3 and 1 2 3 4 (%s / %s)" % [a, b])
	check(ask.call(0x3e8, f, 7) == 1 and ask.call(0x3e8, f, 7) == 1, "asked again in the same VSync count: the same value, no step")
	var o := MotionVM.P2
	m.w16(o + 0x2320, 2)
	m.w16(o + 0x2322, 2)
	check(ask.call(0x3e8, f, 8) == 2 and ask.call(0x3e8, o, 8) == 0xf, "the second asker of a frame reads its counter unchanged (0xf before its first step)")
	check(ask.call(0x3e8, o, 9) == 1 and ask.call(0x3e8, f, 9) == 2, "the stamp is the query's: P2 stepped at 9, P1 reads its 2 from 8")
	# class byte 3 (+0x234c + 7): 0x3e8 caps the limit at 2, 0x3e9 takes 1 off
	m.w32(f + 0x234c, 0x01a00000)
	m.w8(0x01a00007, 3)
	m.w16(f + 0x2322, 3)
	a = []
	b = []
	for t in range(20, 26):
		a.append(ask.call(0x3e8, f, t))
		b.append(ask.call(0x3e9, f, t))
	check(a == [1, 2, 1, 2, 1, 2] and b == [1, 2, 3, 1, 2, 3], "class 3: the 0x3e8 cycle is cut to 2, the 0x3e9 one to 3 (%s / %s)" % [a, b])
	m.w8(0x01a00007, 0)
	# a fighter id above 0x27 with a resource id below it also caps 0x3e8 at 2
	m.w16(f + 0x2320, 0x28)
	m.w16(f + 0x2322, 4)
	a = []
	for t in range(30, 35):
		a.append(ask.call(0x3e8, f, t))
	check(a == [1, 2, 1, 2, 1], "id 0x28 on a resource below 0x28: 0x3e8 cut to 2 (%s)" % [a])
	# Olcadan and Night Terror count under their own keys, with the limits 2 and 1
	m.w16(f + 0x2320, 0x25)
	m.w16(f + 0x2322, 9)
	var olc := []
	for t in range(40, 44):
		olc.append(ask.call(0x3e8, f, t))
	m.w16(f + 0x2320, 0x27)
	m.w16(f + 0x2322, 0x11)
	var nt := []
	for t in range(50, 54):
		nt.append(ask.call(0x3e8, f, t))
	check(olc == [1, 2, 1, 2] and nt == [1, 1, 1, 1], "Olcadan (key 0x25, limit 2) and Night Terror (key 0x27, limit 1): %s / %s" % [olc, nt])
	m.w16(f + 0x2320, 1)
	m.w16(f + 0x2322, 0x70)
	check(ask.call(0x3e8, f, 60) == 0 and vm.unknown.has("query 0x3e8 (cycle key 112 outside the 0x60 counters)"), "a key outside the 0x60 counters logs and answers 0")


func _react_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	vm.m.w32(f + MotionVM.F_OPP, o)
	vm.m.alloc(0x01a00000, 0x100)
	var e := 0x01a00000
	for k in 6:
		for sd in 4:
			vm.m.w16(e + (k * 4 + sd) * 2 + 4, 0x1000 + 0x10 * k + sd)
	var hr := HitReact.new(vm)
	vm.m.w32(f + 0x3b4c, 2)
	check(hr._lookup(f, e, 3) == 0x1032, "slot 3, side 2 (left)")
	vm.m.wf(f + 0x3a0c, 200.0)                                   # life
	vm.m.wf(f + 0x3a04, 1.0)
	vm.m.wf(f + 0x3a20, 30.0)                                    # what is left of the pool
	vm.m.wf(f + 0x3a24, 40.0)                                    # the pool
	vm.m.w32(o + 0x3b68, 0)
	hr.damage_pool(f, 50)
	check(is_equal_approx(vm.m.f32(f + 0x3a0c), 180.0) and is_equal_approx(vm.m.f32(f + 0x3a20), 10.0)
		and vm.m.u32(f + 0x3a1c) == 1 << 3, "50 % of a 40 pool: 20 off the life, 10 left, bit 3 for class 0")
	hr.damage_pool(f, 50)
	check(is_equal_approx(vm.m.f32(f + 0x3a0c), 170.0) and is_equal_approx(vm.m.f32(f + 0x3a20), 0.0),
		"at most what is left of the pool")
	# regression (motion_pads4.json set 3, a throw's two hits of 20 %): the port summed the shares
	check(is_equal_approx(vm.m.f32(f + 0x3a30), 0.5), "+0x3a30 is the last call's share, not the sum")
	hr.damage_pool(f, 120)
	check(is_equal_approx(vm.m.f32(f + 0x3a30), 0.5), "nothing left of the pool: nothing written")
	vm.m.wf(f + 0x3a24, 30.0)
	vm.m.wf(f + 0x3a20, 30.0)
	hr.damage_pool(f, 20)
	check(vm.m.u32(f + 0x3a30) == 0x3e4ccccd, "20 %% divides to the nearest (0x%x)" % vm.m.u32(f + 0x3a30))


func _resolve_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	vm.m.w32(o + MotionVM.F_OPP, f)
	vm.m.w16(MotionVM.g(RoundFlow.G_WORLD), 1)
	vm.m.alloc(0x01a00000, 0x100)
	vm.m.w8(0x01a00000 + 7, 0)                                   # +0x234c table: class 0
	for fi in [f, o]:
		vm.m.w32(fi + 0x5350, 5)
		vm.m.w32(fi + 0x5354, 5)
		vm.m.w32(fi + 0x5360, 5)
		vm.m.w32(fi + 0x234c, 0x01a00000)
		vm.m.w16(fi + 0x494, -1)
	var rec := 0x01a00040
	vm.m.w64(rec, 1 << 3)                                        # the attack's id bits
	vm.m.w16(rec + 0x32, 9)
	vm.m.w16(rec + 0x34, 1)
	vm.m.w32(f + 0x3b50, rec)
	vm.m.wf(f + 0x3b38, 1.0)                                     # far: no clash / impact test
	for a in [0x238b, 0x2391]:                                   # the attacker in its active window
		vm.m.w8(o + a, 1)
	vm.m.w32(f + HitResolve.COUNT, 4)
	vm.m.w64(f + HitResolve.CONTACTS + 8, 1 << 3)               # contacts 1 and 2 touched by the attack
	vm.m.w64(f + HitResolve.CONTACTS + 16, 1 << 3)
	var hr := HitResolve.new(vm)
	vm.m.w16(f + 0x258c, 1)
	hr.resolve(f)
	check(vm.m.s32(f + HitResolve.RESULT) == 0xb and vm.m.u8(f + HitResolve.CODES + 1) == 6
		and vm.m.u8(f + HitResolve.CODES + 2) == 0, "guard stance 1 guards a 9 attack: class 0xb, code 6 once")
	vm.m.w16(f + 0x258c, 0)
	hr.resolve(f)
	check(vm.m.s32(f + HitResolve.RESULT) == 4 and vm.m.u8(f + HitResolve.CODES + 1) == 1
		and vm.m.u8(f + HitResolve.CODES + 2) == 1, "no stance: a high attack hits, code 1 per contact")
	# regression: a guarded hit that draws (code 3) sets the attacker's event bit 0xc (FUN_001fff48), which was logged
	for fi in [f, o]:
		vm.m.w32(fi + 0x26ec, fi + 0x26f0)
	vm.m.wf(o + 0x26f0 + 0x3c, 2.0)                              # the draw never misses
	vm.m.w8(f + 0x2371, 1)                                       # guard held, the attacker near: flag 0x2a (+0x239a)
	vm.m.wf(f + 0x3b38, 0.0)
	hr.resolve(f)
	check(vm.m.u8(f + HitResolve.CODES + 1) == 3 and vm.m.u8(o + 0x2370 + 0x53) == 1 and vm.m.u32(o + 0x26f4) & (1 << 0xc) != 0
		and not vm.unknown.keys().any(func(k: String) -> bool: return k.contains("fff48")),
		"guarded with a draw: code 3, the attacker's flag 0x53 and event bit 0xc (%d %d %x %d)" % [vm.m.u8(f + HitResolve.CODES + 1),
		vm.m.u8(o + 0x2370 + 0x53), vm.m.u32(o + 0x26f4), vm.m.s32(f + HitResolve.RESULT)])
	vm.m.w8(f + 0x2371, 0)
	vm.m.wf(f + 0x3b38, 1.0)
	# command 38's drain: FUN_001e93d8 is empty, nothing logged
	vm.m.wf(f + 0x3a04, 1.0)
	vm.m.wf(f + 0x3a0c, 100.0)
	MotionCmd.heal(vm, f, -10)
	check(vm.m.f32(f + 0x3a0c) == 90.0 and not vm.unknown.keys().any(func(k: String) -> bool: return k.contains("drain")),
		"command 38 drains 10 without a port gap")
	vm.m.w8(o + 0x2391, 0)
	hr.resolve(f)
	check(vm.m.s32(f + HitResolve.RESULT) == 0, "no attack window: 0")
	vm.m.w16(f + 0x494, 3)
	hr.resolve(f)
	check(vm.m.s32(f + HitResolve.RESULT) == 0xf, "0xf with +0x494")
	check(hr.guard_decide(f, 0x100, 1) == 0, "0x100 is unblockable")
	vm.m.w16(f + 0x258c, 2)
	check(hr.guard_decide(f, 8, 1) == 0xb and hr.guard_decide(f, 1, 1) == 0, "stance 2 guards lows only")
	vm.m.w16(f + 0x258c, 0x60)
	check(hr.guard_decide(f, 8, 0x10) == 0xc and hr.guard_decide(f, 8, 1) == 0, "stance 0x60: crouch class, lows of height 0x10")


## The throw sync (WorldStep.throw_sync): on the throw's first step the thrower's root move (+0.16 m x since the previous
## array) is taken out of its array and 1/16 of it becomes its drift; the counter runs; the victim takes the thrower's height.
func _throw_unit() -> void:
	var vm := _vm()
	var t := MotionVM.P1
	var v := MotionVM.P2
	vm.m.w32(v + MotionVM.F_OPP, t)
	var ws := WorldStep.new(vm)
	vm.m.w32(t + 0xb90, 0)
	vm.m.w32(t + 0xb94, t + WorldStep.ARRAYS)
	vm.m.w32(t + 0xb98, t + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE)
	vm.m.wf(t + WorldStep.ARRAYS + 0x70, 1.16)
	vm.m.wf(t + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE + 0x70, 1.0)
	vm.m.w32(MotionVM.g(WorldStep.THROWER), t)
	vm.m.wf(t + MotionVM.F_POS + 4, 0.3)
	vm.m.wf(v + 0x437c, 1.0)
	ws.throw_sync()
	check(absf(vm.m.f32(t + WorldStep.ARRAYS + 0x70) - 1.0) < 1e-6, "the thrower's root move is taken back")
	check(absf(vm.m.f32(t + 0x4480) - 0.01) < 1e-6 and vm.m.s32(t + 0x46e4) == 0x8000, "1/16 of it becomes the thrower's drift")
	check(vm.gs32(WorldStep.THROW_FRAMES) == 1 and absf(vm.m.f32(v + MotionVM.F_POS + 4) - 0.3) < 1e-6, "counter and the victim's height")


## The hit detection's primitives (HitTest, FUN_001b8378 / FUN_001b8070 / FUN_001b7c00): a sphere over a triangle's face, by a
## corner, off it; two crossing triangles and two parallel ones.
func _hit_unit() -> void:
	var t := HitTest.triangle(Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0))
	check(t.valid and t.nondeg, "a right triangle prepares")
	check(HitTest.sphere_tri(0.1, t, Vector3(0.2, 0.2, 0.05)), "a sphere over the face touches it")
	check(HitTest.sphere_tri(0.1, t, Vector3(-0.05, -0.05, 0.0)), "a sphere at the corner touches it")
	check(not HitTest.sphere_tri(0.1, t, Vector3(0.2, 0.2, 0.2)), "a sphere off the plane misses")
	check(not HitTest.sphere_tri(0.1, t, Vector3(0.8, 0.8, 0.0)), "a sphere beyond the long edge misses")
	check(HitTest.tri_tri(t, Vector3(0.2, 0.2, -1), Vector3(0.2, 0.2, 1), Vector3(0.3, 0.5, 1)), "a crossing triangle hits")
	check(not HitTest.tri_tri(t, Vector3(0, 0, 0.5), Vector3(1, 0, 0.5), Vector3(0, 1, 0.5)), "a parallel triangle misses")
	var junk := [Vector3(0, INF, 1e20), Vector3(0, NAN, -1e22), Vector3(-1, 1, 0), Vector3(-2, 0.8, -0.5)]
	check(HitTest.quad_tris(false, junk).is_empty(), "an inactive capsule builds no triangles (motion_world4 set 23: NaN corners)")
	check(HitTest.quad_tris(true, [Vector3.ZERO, Vector3.RIGHT, Vector3(1, 1, 0), Vector3.UP]).size() == 2, "an active one two")


## The hit log (HitLog): an entry per hit type or life change; the first record of a side and of a round (the counter does not
## go up) knows no life before it.
func _hit_log_unit() -> void:
	var b := PackedByteArray()
	b.resize(MotionVM.FIGHTER_SIZE)
	b.encode_float(0x3a0c, 240.0)
	b.encode_u32(HitLog.F_COUNTER, 7)
	var hl := HitLog.new()
	hl.record(1, b)
	check(hl.entries.is_empty(), "no event at a side's first record")
	b.encode_s32(0x3acc, 4)
	b.encode_float(0x3a48, 36.0)
	b.encode_u16(0x412, 0x20e6)
	b.encode_u32(HitLog.F_COUNTER, 8)
	hl.record(1, b)
	check(hl.entries.size() == 1 and int(hl.entries[0].frame) == 8 and int(hl.entries[0].side) == 1 \
			and int(hl.entries[0].type) == 4 and int(hl.entries[0].motion1) == 0x20e6, "a hit type is an event")
	b.encode_s32(0x3acc, 0)
	b.encode_u32(HitLog.F_COUNTER, 9)
	hl.record(1, b)
	b.encode_float(0x3a0c, 226.0)
	b.encode_u32(HitLog.F_COUNTER, 10)
	hl.record(1, b)
	check(hl.entries.size() == 2 and float(hl.entries[1].life) == 226.0, "a life change is an event, a quiet frame none")
	b.encode_float(0x3a0c, 240.0)
	b.encode_u32(HitLog.F_COUNTER, 1)
	hl.record(1, b)
	check(hl.entries.size() == 2, "the next round's life reset is no event")
	var e := HitLog.entry(b)
	var g := e.duplicate()
	g.life = 240.00005
	check(HitLog.diff(e, g).is_empty(), "floats within the tolerance")
	g.value9 = 0xe
	g.stun = 35.0
	check(HitLog.diff(e, g) == PackedStringArray(["stun", "value9"]), "the differing fields in table order")
	g = e.duplicate()
	g.kb_x = NAN
	check(HitLog.diff(e, g) == PackedStringArray(["kb_x"]) and HitLog.diff(g, g).is_empty(), "a NAN differs from a number")
	hl.record(0, PackedByteArray())
	check(hl.entries.size() == 2, "no fighter object: nothing recorded")



## BEGIN_STUN (command 46, FUN_001e8278) and the 1ST task's stun gauge (FUN_001e8428).
func _stun_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var cur := MotionVM.ch(f, 0)
	vm.m.w32(f + MotionVM.F_CUR, cur)
	vm.m.wf(cur + 8, 52.5)                                       # the running motion's frame: 0.5 of the 25 .. 80 span
	vm.m.w16(f + 0x259a, 1)
	MotionCmd.begin_stun(vm, f)
	check(vm.m.u16(f + 0x259a) == 4 and vm.m.f32(f + 0x26cc) == 72.0 and vm.m.f32(f + 0x26c8) == 72.0 \
			and vm.m.f32(f + 0x26bc) == 72.0 and vm.m.f32(f + 0x3a84) == 1.0, "level 1 at frame 52.5: state 4, 72 frames, factor 1")
	check(vm.m.f32(f + MotionVM.F_BLEND + 32) == 0.5 and vm.m.f32(f + 0x2634 + 32) == -1.0, "blend channel 8 = 0.5, no rate")
	vm.m.wf(cur + 8, 200.0)
	vm.m.w16(f + 0x259a, 1)
	MotionCmd.begin_stun(vm, f)
	check(vm.m.f32(f + 0x26cc) == 119.0, "level 1 is clamped to 119 frames (%s)" % vm.m.f32(f + 0x26cc))
	vm.m.w16(f + 0x259a, 2)
	MotionCmd.begin_stun(vm, f)
	check(vm.m.u16(f + 0x259a) == 5 and vm.m.f32(f + 0x26cc) == 327.0, "level 2 is not (%s)" % vm.m.f32(f + 0x26cc))
	vm.m.w16(f + 0x259a, 3)
	MotionCmd.begin_stun(vm, f)
	check(vm.m.u16(f + 0x259a) == 6 and vm.m.f32(f + 0x26cc) == 24.0 and vm.m.f32(f + MotionVM.F_BLEND + 32) == 1.0,
			"level 3: state 6, 24 frames")
	vm.m.w32(f + 0x3a74, 5)
	vm.m.w16(f + 0x259a, 0)
	MotionCmd.begin_stun(vm, f)
	check(vm.m.u16(f + 0x259a) == 0 and vm.m.f32(f + 0x26cc) == -1.0 and vm.m.f32(f + 0x3a84) == 0.0 and vm.m.s32(f + 0x3a74) == 0,
			"no level: idle, factor 0, the ability reset")
	vm.stun_gauge(f)                                             # B03 FUN_001e8428: the idle -1 / -1 gives the factor 1.0 next
	check(vm.m.f32(f + 0x26bc) == -1.0 and vm.m.f32(f + 0x3a84) == 1.0, "idle -1 / -1: the next gauge step makes the factor 1")
	vm.m.w16(f + 0x259a, 1)                                      # a 3 frame stun: 25 + 0 frames at frame 25
	vm.m.wf(cur + 8, 25.0)
	MotionCmd.begin_stun(vm, f)
	check(vm.m.f32(f + 0x26cc) == 24.0, "frame 25: 24 frames (24.999998 truncated)")
	vm.stun_gauge(f)
	check(vm.m.f32(f + 0x26cc) == 23.0 and vm.m.f32(f + 0x26bc) == 23.0 and absf(vm.m.f32(f + 0x3a84) - 23.0 / 24.0) < 1e-6,
			"the gauge counts down, +0x3a84 = 23 / 24")
	for k in 23:
		vm.stun_gauge(f)
	check(vm.m.f32(f + 0x26cc) == 0.0 and vm.m.f32(f + 0x3a84) == 0.0, "the factor is 0 at the end")
	check(vm.m.u16(f + 0x259a) == 0 and vm.m.f32(f + 0x3a88) == 1.0, "the gauge running out ends the stunned state (ability reset)")
	vm.m.w16(f + 0x259a, 2)                                      # a pending level 2 with the life-giving ability bit
	vm.m.alloc(0x01a00000, 0x10)
	vm.m.w32(0x01a00000, 0x80)
	vm.m.w32(f + 0x26ec, 0x01a00000)
	vm.m.wf(f + 0x3a04, 1.0)
	vm.m.wf(f + 0x3a0c, 239.8)
	vm.stun_gauge(f)
	check(vm.m.f32(f + 0x3a0c) == 240.0 and vm.m.u32(f + 0x3a1c) == 0x40, "bit 0x80 gives 0.4 x the scale, at most 240")
	vm.m.w32(0x01a00000, 0x100)
	vm.m.wf(f + 0x3a0c, 100.0)
	vm.stun_gauge(f)
	check(is_equal_approx(vm.m.f32(f + 0x3a0c), 99.8), "bit 0x100 takes 0.2 x the scale (%s)" % vm.m.f32(f + 0x3a0c))
	_attack_setup_unit(vm, f)


## FUN_001e8b30 (B03 FUN_001e8648, `MotionVM.attack_setup`): the stun states' attack values by value 0x13 and the window
## counters +0x3bb6 / +0x3bb8 (docs/09 3.1 "Uses" (1)); the decompile's table.
func _attack_setup_unit(vm: MotionVM, f: int) -> void:
	var f11 := MotionVM.STUN_FACTOR
	# state, +0x3bb6, +0x3bb8 -> +0x3a74, +0x3a78, +0x3a7c, +0x3a88, +0x3a80
	var rows := [
		[4, 1, 0, 1, 2, 7, f11, 0], [4, 0, 1, 0, 2, 7, f11, 1], [4, 0, 0, 0, 2, 7, f11, 0],
		[5, 2, 0, 1, 1, 5, f11, 0], [5, 1, 2, 0, 1, 5, f11, 1], [5, 1, 1, 0, 1, 5, f11, 0],
		[6, 3, 3, 0, 1, 5, f11, 0], [0, 3, 3, 0, 1, 0, 1.0, 0], [1, 3, 3, 0, 1, 0, 1.0, 0], [7, 3, 3, 0, 1, 0, 1.0, 0],
	]
	for r in rows:
		vm.m.w16(f + 0x259a, r[0])
		vm.m.w16(f + 0x3bb6, r[1])
		vm.m.w16(f + 0x3bb8, r[2])
		vm.m.w32(f + 0x3a74, 9)
		vm.m.w16(f + 0x3a80, 9)
		vm.attack_setup(f)
		check(vm.m.s32(f + 0x3a74) == r[3] and vm.m.s32(f + 0x3a78) == r[4] and vm.m.s32(f + 0x3a7c) == r[5] and
				vm.m.f32(f + 0x3a88) == r[6] and vm.m.s16(f + 0x3a80) == r[7],
				"state %d, windows %d / %d: %s" % [r[0], r[1], r[2], [vm.m.s32(f + 0x3a74), vm.m.s32(f + 0x3a78),
				vm.m.s32(f + 0x3a7c), vm.m.f32(f + 0x3a88), vm.m.s16(f + 0x3a80)]])
		if r[6] != 1.0:                                 # regression: 1.1 was written as 0x3f8ccccd, the float nearest 1.1
			check(vm.m.u32(f + 0x3a88) == 0x3f8ccccc, "state %d: the factor's word is the game's 0x3f8ccccc (%x)" % [r[0],
					vm.m.u32(f + 0x3a88)])


## The attract demo's director (FUN_001a7578, docs/09 9.1): infinite life at the intro's frame 0, P2's life 1.0 at fight frame
## 1200, only while the demo sub-mode DAT_00419d1c is 1 or 2.
func _director_unit() -> void:
	var vm := _vm()
	var d := AttractDirector.new(vm)
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE), 1)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	d.step()
	check(vm.m.f32(p1 + 0x3a08) != 1e6, "no demo sub-mode: the director does nothing")
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 2)
	d.step()
	for f in [p1, p2]:
		check(vm.m.f32(f + 0x3a08) == 1e6 and vm.m.f32(f + 0x3a04) == 0.0 and vm.m.f32(f + 0x3a00) == 1.0,
				"intro frame 0: maximum life 1e6, scale 0, life per 240 = 1")
	vm.m.wf(p2 + 0x3a0c, 240.0)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE), 2)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 1199)
	d.step()
	check(vm.m.f32(p2 + 0x3a08) == 1e6 and vm.m.f32(p2 + 0x3a0c) == 240.0, "fight frame 1199: nothing yet")
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 1200)
	d.step()
	check(vm.m.f32(p2 + 0x3a08) == 240.0 and vm.m.f32(p2 + 0x3a04) == 1.0 and vm.m.f32(p2 + 0x3a00) == 1.0
			and vm.m.f32(p2 + 0x3a0c) == 1.0, "fight frame 1200: P2's maximum 240, scale 1, life 1.0")
	check(vm.m.f32(p1 + 0x3a08) == 1e6 and vm.m.f32(p1 + 0x3a04) == 0.0, "P1 stays at infinite life")
	AttractDirector.set_max_life(vm.m, p1, 0.0)
	check(vm.m.f32(p1 + 0x3a08) == EeMem.f(0.01) and vm.m.f32(p1 + 0x3a04) == EeMem.f(240.0 / EeMem.f(0.01)),
			"the setter clamps the maximum to 0.01")
	AttractDirector.set_max_life(vm.m, p1, 480.0)
	check(vm.m.f32(p1 + 0x3a04) == 0.5 and vm.m.f32(p1 + 0x3a00) == 2.0, "maximum 480: scale 0.5, life per 240 = 2")
	# the showcase's requests (DAT_005237b4) and phase 1's bands: the schedule camera_director2.json shows in both bouts
	var got := []
	for at in [[1, 0], [1, 50], [2, -1], [2, 0], [2, 479], [2, 480], [2, 720], [2, 899], [2, 900], [3, 5], [5, 0]]:
		vm.m.w32(MotionVM.g(RoundFlow.G_PHASE), at[0])
		vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), at[1])
		d.step()
		got.append([vm.m.s32(MotionVM.g(CameraDirector.REQUEST)), d.bands])
	check(got == [[5, true], [5, true], [5, false], [-1, false], [-1, false], [6, false], [-1, false], [-1, false], [7, false],
			[7, false], [8, false]], "the showcase's requests 5 / -1 / 6 / -1 / 7 / 8 and phase 1's bands: %s" % [got])
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE), 1)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	d.step()
	check(vm.m.s32(MotionVM.g(CameraDirector.REQUEST)) == 8 and not d.bands, "a player's bout: no request, no bands")


## INERTIA_FROM_DISPLACEMENT (command 57): the inertia is 2 cm a frame x scale along the last frames' move over the floor
## (+0x44a0), whatever its height.  Regression: divided by the move's length in space, a fall over the edge lost its speed (0.6 mm
## for the 6 mm of stats_pads1.json, set 1 frame 702, whose words these are).
func _displacement_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P2
	vm.m.w32(f + MotionVM.F_CUR, MotionVM.ch(f, 0))
	for w in [[0.0073, -0.14452, 0.01326, 0.002894, 0.005256], [0.0, -0.15, 0.0, 0.0, 0.0]]:
		for k in 3:
			vm.m.wf(f + 0x44a0 + 4 * k, w[k])
		vm.m.wf(f + 0x4474, -0.1625)
		MotionCmd.exec(vm, f, 2, PackedInt32Array([57, 0x4f80]))      # 30 / 100
		check(absf(vm.m.f32(f + 0x4470) - w[3]) < 2e-6 and absf(vm.m.f32(f + 0x4478) - w[4]) < 2e-6
				and is_equal_approx(vm.m.f32(f + 0x4474), -0.1625),
				"command 57 on the move %s: inertia (%f, %f)" % [w.slice(0, 3), vm.m.f32(f + 0x4470), vm.m.f32(f + 0x4478)])


## The throw statistics of THROW_HIT (command 43, FUN_001a3568) and the commit transition 2 under a throw (FUN_001b31c0, the
## bearing gains the throw clip's base turn of pose layer 2).
func _throw_count_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	var c := MotionVM.ch(f, 0)
	vm.m.w32(f + MotionVM.F_CUR, c)
	vm.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	vm.m.w16(MotionVM.g(0x419d20), 2)                            # DAT_00419d20, the stage / battle counter (A10 address)
	vm.m.w8(o + 0x238c, 1)                                       # the opponent is already in a throw
	MotionCmd.exec(vm, f, 2, PackedInt32Array([43, 0x2295]))
	check(vm.m.u32(f + 0x4e28) == 1 and vm.m.u32(f + 0x470c + 280) == 1 and vm.m.u32(f + 0x470c) == 1
			and vm.m.u32(f + 0x46e0) == 0x2000, "the throw is counted: total, mode 2, the first mode slot, flag 0x2000")
	check(vm.m.u16(o + 0x494) == 0x2295 and vm.m.u16(o + 0x8c) == 0, "the scripted reaction motion is set as before")
	vm.m.w16(MotionVM.g(0x419d20), 0)
	MotionCmd.exec(vm, f, 2, PackedInt32Array([43, 0x2295]))
	check(vm.m.u32(f + 0x470c) == 3, "mode 0: the same word counts twice (%d)" % vm.m.u32(f + 0x470c))
	vm.m.w32(MotionVM.g(MotionVM.G_PHASE), 1)
	MotionCmd.exec(vm, f, 2, PackedInt32Array([43, 0x2295]))
	check(vm.m.u32(f + 0x4e28) == 2, "outside the fight phase nothing is counted")
	vm.m.w8(o + 0x238c, 0)
	vm.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	MotionCmd.exec(vm, f, 2, PackedInt32Array([43, 0x2295]))
	check(vm.m.u32(f + 0x4e28) == 2, "the opponent not in a throw: not counted")
	# commit transition 2 under a throw: +0x3b34 gains the layer 2 clip's base turn, then the motion starts as before
	vm.m.alloc(0x3100000, 0x200000)                            # an empty KH11 table: the pending motion has a zero record
	vm.m.w32(f + MotionVM.F_KH11, 0x3100000)
	vm.m.w32(vm.record(f, 0x2000) + 0x38, -1)                    # no script
	vm.m.w16(c + 0x64, 0x2000)
	vm.m.w16(c + 0x66, 0)
	vm.m.wf(f + 0x3b34, 0.125)
	vm.m.w8(f + 0x238c, 1)
	var lb := f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * 2
	vm.m.w32(lb, 0x1234)
	vm.m.w32(lb + 4, 9)
	vm.root_base = func(pack: int, idx: int) -> float: return 0.5 if pack == 0x1234 and idx == 9 else 0.0
	vm.commit_transition(f, 1, PackedInt32Array([2]))
	check(vm.m.f32(f + 0x3b34) == 0.625, "commit transition 2 under a throw: bearing 0.125 + 0.5 (%s)" % vm.m.f32(f + 0x3b34))
	vm.m.w16(c + 0x64, 0x2000)
	vm.m.w8(f + 0x238c, 0)
	vm.commit_transition(f, 1, PackedInt32Array([2]))
	check(vm.m.f32(f + 0x3b34) == 0.625, "not under a throw: the bearing stays")


## A motion start with an attack evaluates the attack's window at once (sc3_motion_start calls FUN_001b5ed0 on the new record):
## an attack whose window opens at its first frame has flag 0x21 up in the same tick and drops the pending attack of the one
## before (+0x3c08 / +0x3c0c / +0x3c10, FUN_0037b0c8).  Found on motion_world4 9:329: the port kept the old attack as pending, so
## the contact pass saw its record instead of the new one.
func _attack_start_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var t := 0x3100000
	vm.m.alloc(t, 0x200000)
	vm.m.w32(f + MotionVM.F_KH11, t)
	vm.m.w32(t + 0x10, 0x1000)                                   # the attack records at KH11 + 0x1000
	var rec := vm.record(f, 0x2000)
	vm.m.w32(rec + 0x38, -1)                                     # no script
	vm.m.w32(rec + 0x3c, 1)                                      # attack 1
	var atk := t + 0x1000 + 0x58
	vm.m.w16(atk + 0x36, 0)                                      # the window: frames 0 .. 5
	vm.m.w16(atk + 0x38, 5)
	vm.m.w16(atk + 0x4e, 0xffff)
	vm.m.w8(f + 0x238b, 1)
	vm.m.w32(f + 0x3c08, 1)                                      # the attack before ended in this frame: pending
	vm.m.w32(f + 0x3c0c, 0x1234)
	vm.motion_start(0.0, f, 0, 0x2000, -1, -1, 0, 1)
	check(vm.m.u32(f + MotionVM.F_ATTACK) == atk, "the new attack record is current")
	check(vm.m.u8(f + 0x2391) == 1, "its window is open at the first frame (flag 0x21)")
	check(vm.m.u32(f + 0x3c08) == 0 and vm.m.u32(f + 0x3c0c) == 0 and vm.m.u32(f + 0x3c04) == 0, "the pending attack is dropped")
	vm.m.w16(atk + 0x36, 3)                                      # a window that opens later: the flag stays down
	vm.m.w8(f + 0x2391, 0)
	vm.motion_start(0.0, f, 0, 0x2000, -1, -1, 0, 1)
	check(vm.m.u8(f + 0x2391) == 0 and vm.m.s16(f + MotionVM.F_VALUES + 4) == 1, "a window opening at frame 3: closed, value 2 = 1 (before)")


## Regression: the 1ST task's landing (MotionVM.land, FUN_001d72b0 B03 0x1d7288) was not ported, so nothing dropped flag 0x15
## once ANCHOR_POSE or a hit set it: the fighter lost its root motion (stood on the spot) and the ground pass, correcting it as
## airborne, pulled its lowest probe, an ankle, to the floor (the feet sank through it).  A touching probe of DAT_00429ac8 lands
## it on the ground height +0x4374; rising, over a ring-out void (B03), no listed probe touching: it stays airborne.
func _landing_unit() -> void:
	var f := MotionVM.P1
	var setup := func(vm: MotionVM) -> void:
		vm.m.w8(f + MotionVM.F_FLAGS + 0x15, 1)
		vm.m.w8(f + MotionVM.F_FLAGS + 0x12, 1)
		vm.m.w32(f + 0x20a4, f + 0x43e0)
		vm.m.wf(f + MotionVM.F_POS + 4, -0.08)
		vm.m.wf(f + 0x4374, 0.01)
		for p in MotionVM.PLAYERS:
			vm.m.wf(f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + 0x64, 0.5)
		vm.m.w32(f + 0x1f30 + MotionQuery.CONTACT[0x15], 1)
	var airborne := func(vm: MotionVM) -> bool:
		return vm.m.u8(f + MotionVM.F_FLAGS + 0x15) == 1 and absf(vm.m.f32(f + MotionVM.F_POS + 4) + 0.08) < 1e-7
	var vm := _vm()
	setup.call(vm)
	vm.land(f)
	var samples := range(MotionVM.PLAYERS).map(func(p): return vm.m.f32(f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + 0x64))
	check(vm.m.u8(f + MotionVM.F_FLAGS + 0x15) == 0 and vm.m.u8(f + MotionVM.F_FLAGS + 0x12) == 0 and vm.m.u32(f + 0x20a4) == 0,
			"the right foot touches: flags 0x15 / 0x12 and the anchor drop")
	check(absf(vm.m.f32(f + MotionVM.F_POS + 4) - 0.01) < 1e-7, "the position stands on the ground height (%f)" % vm.m.f32(f + MotionVM.F_POS + 4))
	check(samples == [0.0, 0.0, 0.0, 0.0, 0.5], "players 0..3 restart their root samples, player 4 keeps it (%s)" % [samples])
	vm = _vm()
	setup.call(vm)
	vm.m.wf(f + 0x4474, 0.01)
	vm.land(f)
	check(airborne.call(vm), "rising (+0x4474 + +0x4484 > 0): still airborne")
	vm = _vm()
	setup.call(vm)
	vm.m.wf(f + 0x4474, NAN)
	vm.land(f)
	check(airborne.call(vm), "a NaN vertical speed (the game's `<= 0` is false for it): still airborne")
	vm = _vm()
	setup.call(vm)
	vm.m.w8(f + 0x23a2, 1)
	vm.land(f)
	check(airborne.call(vm), "over a ring-out void (flag 0x32): still airborne")
	vm = _vm()
	setup.call(vm)
	vm.m.w32(f + 0x1f30 + MotionQuery.CONTACT[0x15], 0)
	vm.m.w32(f + 0x1f30 + MotionQuery.CONTACT[0x10], 1)
	vm.land(f)
	check(airborne.call(vm), "only a knee touches (not in the list): still airborne")
	vm = _vm()
	setup.call(vm)
	vm.m.wf(f + 0x4374, 3.0)
	vm.land(f)
	check(vm.m.u8(f + MotionVM.F_FLAGS + 0x15) == 0 and absf(vm.m.f32(f + MotionVM.F_POS + 4) + 0.08) < 1e-7,
			"the ground 2 m or more away: it lands where it is")


## The 1ST task's reset of the hit counters (FUN_001d72b0): found on motion_world4 9:361, where the hit count stayed at 3 after
## the game had restarted it (the counters were only ever raised).
func _hit_counters_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var set_counters := func() -> void:
		vm.m.w32(f + 0x3a60, 2)
		vm.m.w32(f + 0x3a68, 5)
		vm.m.w32(f + 0x3a5c, 3)
		vm.m.w32(f + 0x3a58, 4)
		vm.m.w32(f + 0x3a6c, 6)
	var state := func() -> Array:
		return [vm.m.s32(f + 0x3a60), vm.m.s32(f + 0x3a68), vm.m.s32(f + 0x3a5c), vm.m.s32(f + 0x3a58), vm.m.s32(f + 0x3a6c)]
	set_counters.call()
	vm.m.w8(f + 0x237e, 0)
	vm.hit_counters(f)
	check(state.call() == [0, 1, 0, 0, 1], "no hit state (flag 0xe off): throw count 0, class 1, combo 0, hits 0, maximum 1 (%s)" % [state.call()])
	set_counters.call()
	vm.m.w8(f + 0x237e, 1)
	vm.m.w8(f + 0x2384, 1)
	vm.hit_counters(f)
	check(state.call() == [2, 5, 3, 4, 6], "in the hit state and airborne: unchanged")
	vm.m.w8(f + 0x2384, 0)
	vm.hit_counters(f)
	check(state.call() == [0, 5, 3, 4, 6], "in the hit state on the ground: only the throw count restarts")
	set_counters.call()
	vm.m.w8(f + 0x237f, 1)
	vm.m.w8(f + 0x2384, 1)
	vm.hit_counters(f)
	check(state.call() == [0, 1, 0, 0, 1], "recovering (flag 0xf): everything restarts")


## FUN_001e7b20's mood switch (MotionVM.tira_mood, B03 0x1e7638): Tira counts her frames; on a frame whose flag-3 delta byte is
## 1 (she has just come to lie) past 30 frames her status value 0x21 (+0x25b6) switches 0 -> 1 -> 0 and the count restarts; not
## at 30, not without the delta, never for another fighter.  The round start (FighterMotion.round_init, FUN_001d6918) clears
## value 0x21 but for Tira.  Regression: the switch was not ported, so Tira's mood (her face 0x26 / 0x27 and voice 0x1008's
## variants) changed only by her scripts.
func _tira_mood_unit() -> void:
	var vm := _vm()
	var m := vm.m
	var f := MotionVM.P1
	var mood := func() -> int: return m.s16(f + MotionVM.F_VALUES + 2 * MotionVM.V_MOOD)
	m.alloc(FighterMotion.PARAMS_AT, FighterMotion.PARAMS_SIDE)   # the fighter-info record the reset needs (+0x234c)
	m.w32(f + 0x234c, FighterMotion.PARAMS_AT)
	m.w16(f + MotionVM.F_ID, MotionVM.TIRA)
	for k in 30:
		vm.tira_mood(f)
	m.w8(f + MotionVM.F_FLAGS_DELTA + MotionVM.FLAG_LYING, 1)
	check(m.s32(f + MotionVM.F_MOOD_CLOCK) == 30 and mood.call() == 0, "30 frames counted, no switch yet")
	vm.tira_mood(f)
	check(mood.call() == 1 and m.s32(f + MotionVM.F_MOOD_CLOCK) == 0, "frame 31 lying down: the mood to 1, the count restarts")
	vm.tira_mood(f)
	check(mood.call() == 1 and m.s32(f + MotionVM.F_MOOD_CLOCK) == 1, "the next frame: no switch within 30 frames")
	m.w8(f + MotionVM.F_FLAGS_DELTA + MotionVM.FLAG_LYING, 0)
	for k in 40:
		vm.tira_mood(f)
	check(mood.call() == 1, "without the lying delta: no switch")
	m.w8(f + MotionVM.F_FLAGS_DELTA + MotionVM.FLAG_LYING, 0xff)
	vm.tira_mood(f)
	check(mood.call() == 1, "the flag cleared (delta 0xff): no switch")
	m.w8(f + MotionVM.F_FLAGS_DELTA + MotionVM.FLAG_LYING, 1)
	vm.tira_mood(f)
	check(mood.call() == 0, "lying again past 30 frames: back to 0")
	FighterMotion.round_init(vm, f)
	m.w16(f + MotionVM.F_VALUES + 2 * MotionVM.V_MOOD, 1)
	FighterMotion.round_init(vm, f)
	check(mood.call() == 1, "the round start keeps Tira's mood")
	m.w16(f + MotionVM.F_ID, 0x10)
	m.w32(f + MotionVM.F_MOOD_CLOCK, 50)
	vm.tira_mood(f)
	check(m.s32(f + MotionVM.F_MOOD_CLOCK) == 50 and mood.call() == 1, "another fighter: no count, no switch")
	FighterMotion.round_init(vm, f)
	check(mood.call() == 0, "... and the round start clears its value 0x21")


## FUN_001e7b20's first part (MotionVM.voice_tension, B03 0x1e7638 / 0x1e7368 / 0x1e7578): blend channel 6 = min(the match's tension
## + the fighter's, 1) x the phase's scale in a running player's battle, 0 elsewhere; the voice's pitch rises with it (SoundSE.
## voice_pitch: 1 + channel 6 / 8, 1.05 at most).  Regression: channel 6 was never written, so the voice lines kept pitch 1.
func _voice_tension_unit() -> void:
	var vm := _vm()
	var m := vm.m
	var f := MotionVM.P1
	var o := MotionVM.P2
	m.w32(o + MotionVM.F_OPP, f)
	var put := func(kind: int, phase: int, mode: int, two: int) -> void:
		m.w16(MotionVM.g(KoReplay.G_KIND), kind)
		m.w16(MotionVM.g(MotionVM.G_MODE), 1)
		m.w32(MotionVM.g(MotionVM.G_PHASE), phase)
		m.w16(MotionVM.g(HitReact.G_MODE_ID), mode)
		m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN), two)
	var ch6 := func(fi: int) -> float: return m.f32(fi + MotionVM.F_BLEND + 4 * MotionVM.CH_VOICE)
	m.w16(MotionVM.g(RoundFlow.G_ROUND_SHOWN), 2)
	m.w32(MotionVM.g(Bout.G_ROUNDS_TOTAL), 4)
	m.w16(MotionVM.g(RoundFlow.G_BATTLE), 7)
	m.w32(MotionVM.g(MotionVM.G_RUN_BATTLES), 9)
	m.w32(MotionVM.g(RoundFlow.G_LIMIT), 40)
	m.w32(MotionVM.g(RoundFlow.G_SECONDS), 15)
	for fi in [f, o]:
		AttractDirector.set_max_life(m, fi, 240.0)
	m.wf(f + RoundFlow.LIFE, 120.0)                   # 120 behind: 120 x 0.25 / 240 = 0.125
	m.wf(o + RoundFlow.LIFE, 240.0)
	put.call(0, 2, 1, 0)                               # Standard, phase 2: 2 x 0.125 / 4 + (7 - 5) x 0.275 / 4 + 0.125 + 5 x 0.1 / 20
	vm.voice_tension(f)
	check(absf(ch6.call(f) - 0.35) < 1e-6 and m.f32(f + 0x2634 + 4 * MotionVM.CH_VOICE) == -1.0,
			"Standard battle 7, round 2, 120 behind, 15 s left: channel 6 = 0.35 at once (%f)" % ch6.call(f))
	check(absf(SoundSE.voice_pitch(m, f) - 1.04375) < 1e-6, "... the voice's pitch 1 + 0.35 / 8 (%f)" % SoundSE.voice_pitch(m, f))
	vm.voice_tension(o)
	check(absf(ch6.call(o) - 0.225) < 1e-6, "the side ahead: the match's 0.2 and the clock's 0.025 alone (%f)" % ch6.call(o))
	put.call(0, 5, 1, 0)
	vm.voice_tension(f)
	check(absf(ch6.call(f) - 0.105) < 1e-6, "phase 5: x 0.3 (%f)" % ch6.call(f))
	put.call(0, 4, 1, 0)
	vm.voice_tension(f)
	check(ch6.call(f) == 0.0, "phase 4: 0")
	put.call(1, 2, 1, 0)
	vm.voice_tension(f)
	check(ch6.call(f) == 0.0, "an attract bout (battle kind 1): 0")
	put.call(0, 2, 8, 0)
	vm.voice_tension(f)
	check(absf(ch6.call(f) - 0.15) < 1e-6, "mode 8: no match part, the life and clock's 0.15 (%f)" % ch6.call(f))
	put.call(0, 2, 3, 1)                               # versus: 20 wins behind (16 at most) x 0.275 / 16, round 3 of 2 x 2
	m.w16(MotionVM.g(RoundFlow.G_ROUND_SHOWN), 3)
	m.w32(MotionVM.g(Bout.G_ROUNDS_TOTAL), 2)
	m.w16(o + VersusRecord.AT + VersusRecord.WINS, 20)
	m.w16(f + VersusRecord.AT + VersusRecord.WINS, 0)
	m.w32(MotionVM.g(RoundFlow.G_SECONDS), 0)
	m.wf(f + RoundFlow.LIFE, 0.0)
	vm.voice_tension(f)
	check(absf(ch6.call(f) - 0.8125) < 1e-6, "versus, 20 wins behind: 0.1875 + 0.275 + 0.25 + 0.1 (%f)" % ch6.call(f))
	m.w16(f + VersusRecord.AT + VersusRecord.WINS, 20)
	vm.voice_tension(f)
	check(absf(ch6.call(f) - 0.5375) < 1e-6, "... versus records level: 0.1875 + 0.25 + 0.1 (%f)" % ch6.call(f))
	m.w16(o + VersusRecord.AT + VersusRecord.WINS, 25)
	vm.voice_tension(f)
	check(absf(ch6.call(f) - 0.6234375) < 1e-6, "... 5 wins behind: + 5 x 0.275 / 16 (%f)" % ch6.call(f))
	m.wf(o + RoundFlow.LIFE, 480.0)
	for fi in [f, o]:
		AttractDirector.set_max_life(m, fi, 480.0)
	m.w16(MotionVM.g(RoundFlow.G_ROUND_SHOWN), 16)
	vm.voice_tension(f)
	check(ch6.call(f) == 1.0, "at most 1 (%f)" % ch6.call(f))


## FUN_0019f920 (Bout.run_length, from Bout.match_setup as sc3_set_game_mode runs it before FUN_001a0868): the run's battles
## DAT_0041a0e0 (MotionVM.G_RUN_BATTLES) and its copy: 9 in the Standard mode, 8 in the Legend mode, 9999 with two humans, kept
## by the training's mode.  Regression: nothing wrote it, so the voice's tension divided a late battle by -5.
func _run_length_unit() -> void:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	var run := func() -> int: return b.vm.gs32(MotionVM.G_RUN_BATTLES)
	b.set_mode(1)
	b.set_humans([true, false])
	b.match_setup()
	check(run.call() == 9 and b.vm.gs32(Bout.G_RUN_COPY) == 9, "Standard: 9 battles (%d)" % run.call())
	b.set_mode(Training.MODE)
	b.match_setup()
	check(run.call() == 9, "training keeps the value before (%d)" % run.call())
	b.set_mode(Legend.MODE)
	b.match_setup()
	check(run.call() == 8, "Legend: 8 (%d)" % run.call())
	b.set_mode(3)
	b.set_humans([true, true])
	b.match_setup()
	check(run.call() == Bout.RUN_ENDLESS, "two humans: 9999 (%d)" % run.call())
	b.dispose()


## The fighter's reset (FighterMotion.round_init, FUN_001d6918 [B03 0x1d68f0]): every status flag cleared but the gravity's 0x1f,
## the status values and blend channels to the game's start, value 0x22 by the fighter, both restore masks, the opponent's
## deferred flags, the stun word, the hit level, the look's rates, the tail words.  Regressions: only the w words, flag 0x1f,
## value 0x21 and the budgets were reset, so a round started with the status values, channels (5: the followed point's ease
## at 0, never set at the spawn) and flags the last round left.
func _reset_unit() -> void:
	var b := Bout.new()
	var fm := b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	var vm := b.vm
	var m := b.m
	var f := MotionVM.P1
	var o := MotionVM.P2
	check(m.f32(f + MotionVM.F_BLEND + 20) == 1.0, "a new fighter: channel 5 (the followed point's ease) at 1")
	for i in MotionVM.FLAGS:
		m.w8(f + MotionVM.F_FLAGS + i, 1)
		m.w8(o + 0x24c8 + i, 1)
	for i in 0x2d:
		m.w16(f + MotionVM.F_VALUES + 2 * i, 7)
	for i in 14:
		vm.set_blend_channel(f, 0.5, 0.25, i)
		m.wf(f + MotionVM.F_BLEND + 4 * i, 0.5)
	for c in 2:
		m.w64(MotionVM.ch(f, c) + MotionVM.CH_RESTORE, 0xff)
	for a in [0x26a4, 0x26b0, 0x3a34, 0x3a3c, 0x20a4, 0x3a20, 0x4374, 0x437c, 0x4394, 0x4390, 0x4270]:
		m.w32(f + a, 3)
	m.w32(f + 0x3ad0, 5)
	m.w16(f + MotionVM.F_ID, 0x2a)
	m.w16(o + MotionVM.F_ID, 0x10)
	FighterMotion.round_init(vm, f)
	var flags_set := []
	for i in MotionVM.FLAGS:
		if m.u8(f + MotionVM.F_FLAGS + i) != 0:
			flags_set.append(i)
	check(flags_set == [FighterMotion.FLAG_GRAVITY], "every flag cleared but 0x1f (%s)" % [flags_set])
	var deferred := 0
	for i in MotionVM.FLAGS:
		deferred += m.u8(o + 0x24c8 + i)
	check(deferred == 0, "the opponent's deferred flags cleared")
	var want := {0xb: 0, 0: 1, 1: 1, 3: 0, 4: 0, 2: 0, 7: 1, 8: 1, 9: 0, 10: 0, 0x12: 0, 0x1d: 0, 0x22: 4, 0x11: 0, 0x13: 0, 0x21: 0}
	var got := {}
	for i in want:
		got[i] = m.s16(f + MotionVM.F_VALUES + 2 * i)
	check(got == want, "the status values (fighter 0x2a: value 0x22 4): %s" % [got])
	check(m.s16(f + MotionVM.F_VALUES + 2 * 5) == 7, "the other values kept")
	var ch := []
	var rates := []
	for i in 14:
		ch.append(m.f32(f + MotionVM.F_BLEND + 4 * i))
		rates.append(m.f32(f + 0x2634 + 4 * i))
	var share := EeMem.f(2.0 * float(FighterMotion.LOOK_WEIGHT) / (2.0 * float(FighterMotion.LOOK_WEIGHT)))
	check(ch == [0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0, share, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0] and rates.count(-1.0) == 14,
			"the blend channels 3 / 4 / 5 / 13 at 1, 7 the weight share, the rest 0, no ramp: %s %s" % [ch, rates])
	check(m.u64(MotionVM.ch(f, 0) + MotionVM.CH_RESTORE) == 0 and m.u64(MotionVM.ch(f, 1) + MotionVM.CH_RESTORE) == 0,
			"both restore masks cleared")
	check(m.s32(f + 0x3ad0) == -1 and m.f32(f + 0x26cc) == -1.0 and m.f32(f + 0x26bc) == -1.0 and m.f32(f + 0x26b0) == 0.0,
			"the stun word -1, the gauges +0x26cc / +0x26bc -1, the other gauge words 0")
	var tail := []
	for a in [0x3a34, 0x3a3c, 0x20a4, 0x3a20, 0x4374, 0x437c, 0x4394, 0x4390, 0x4270]:
		tail.append(m.s32(f + a))
	check(tail.count(0) == tail.size() and m.s32(f + 0x3d90) == 1, "the guard, anchor, reaction and run words 0: %s" % [tail])
	var w := EeMem.f(float(m.s16(m.u32(f + 0x234c) + 4)) / FighterMotion.LOOK_WEIGHT)
	check(m.f32(f + 0x1d84) == EeMem.f(EeMem.f(FighterMotion.LOOK_RATE) / w), "the look's rate by the weight (%f)" % m.f32(f + 0x1d84))
	check(absf(m.f32(f + 0x400c) - 0.35) < 1e-7 and m.f32(f + 0x4010) == 1.0, "command 48's words 0.35 / 1")
	m.w16(f + MotionVM.F_ID, 0x98)
	FighterMotion.round_init(vm, f)
	check(m.s16(f + MotionVM.F_VALUES + 2 * 0x22) == 5, "fighter 0x98: value 0x22 5")
	m.w16(MotionVM.g(MotionVM.G_MODE), 2)
	m.wf(f + MotionVM.F_BLEND + 28, 0.5)
	FighterMotion.round_init(vm, f)
	check(m.f32(f + MotionVM.F_BLEND + 28) == 0.0, "outside the profile 1 channel 7 stays cleared")
	m.w32(f + 0x234c, 0)
	m.w32(f + 0x4384, 9)
	m.w8(f + MotionVM.F_FLAGS + 3, 1)
	FighterMotion.round_init(vm, f)
	check(m.s32(f + 0x4384) == 0 and m.u8(f + MotionVM.F_FLAGS + 3) == 1, "without the fighter-info record: the counters alone")
	b.dispose()


## The point query FUN_00283540 (StagePush.point_on_ground, query 0x7d2): a point over the ring-out triangle of the synthetic
## floor is not ground, over the other triangle it is; the weapon tips 0x103 / 0x104 and the feet's middle; no table = ground.
func _point_ground_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
	var t := BoutHarness.push_table(14)
	t.encode_u32(0xc0 + 0x40 + 0xc, 12 << 3)                     # the second floor triangle (z > x) is ring-out
	var sp := StagePush.new(vm)
	sp.load_table(t, 0x01c00000)
	vm.point_ground = sp.point_on_ground
	for s in WorldStep.SLOTS:
		var a := f + WorldStep.ARRAYS + WorldStep.SLOT * s
		for k in 3:
			vm.m.wf(a + 16 * k + 4 * k, 1.0)
		vm.m.wf(a + 0x30, 5.0)
		vm.m.wf(a + 0x34, 1.0)
		vm.m.wf(a + 0x38, -3.0)
	var over_ring := f + WorldStep.ARRAYS + WorldStep.SLOT * 6
	vm.m.wf(over_ring + 0x30, -3.0)
	vm.m.wf(over_ring + 0x38, 5.0)
	check(sp.point_on_ground(f, 5), "slot 5 over the solid triangle is ground")
	check(not sp.point_on_ground(f, 6), "slot 6 over the ring-out triangle is not")
	check(MotionQuery.query(vm, f, 2, PackedInt32Array([0x7d2, 5])) == 1 and MotionQuery.query(vm, f, 2, PackedInt32Array([0x7d2, 6])) == 0,
			"query 0x7d2 answers it")
	vm.m.w16(f + 0x2324, 1)                                      # fighter 1: the tip 0.96 / 0 / 0.08 in slot 23's frame
	var slot23 := f + WorldStep.ARRAYS + WorldStep.SLOT * 23
	vm.m.wf(slot23 + 0x30, -3.0)
	vm.m.wf(slot23 + 0x38, 5.0)
	check(sp.weapon_tip(f, 0).is_equal_approx(Vector3(-2.04, 1.0, 5.08)), "the tip of hand 0: %s" % sp.weapon_tip(f, 0))
	check(not sp.point_on_ground(f, 0x103), "the tip over the ring-out triangle")
	check(sp.weapon_tip(f, 1).is_equal_approx(Vector3(5.0, 1.0, -3.0)) and sp.point_on_ground(f, 0x104),
			"hand 1 of fighter 1 has no tip: slot 24's origin")
	vm.m.w16(f + 0x2324, 0xb)                                    # fighter 0xb: its second hand is slot 31
	var slot31 := f + WorldStep.ARRAYS + WorldStep.SLOT * 31
	vm.m.wf(slot31 + 0x30, -3.0)
	vm.m.wf(slot31 + 0x38, 5.0)
	check(not sp.point_on_ground(f, 0x104), "fighter 0xb's second hand is slot 31")
	vm.m.wf(f + WorldStep.ARRAYS + WorldStep.SLOT * 21 + 0x30, -3.0)    # FEET: the middle of slots 21 (z 5) and 17 (z -3)
	vm.m.wf(f + WorldStep.ARRAYS + WorldStep.SLOT * 21 + 0x38, 5.0)
	vm.m.wf(f + WorldStep.ARRAYS + WorldStep.SLOT * 17 + 0x30, 5.0)
	vm.m.wf(f + WorldStep.ARRAYS + WorldStep.SLOT * 17 + 0x38, -3.0)
	check(sp.point_on_ground(f, StagePush.FEET), "FEET at (1, 1, 1): ground")
	var bare := _vm()                                            # no table loaded
	bare.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
	check(StagePush.new(bare).point_on_ground(MotionVM.P1, 6), "no table: ground")
	check(MotionQuery.query(bare, MotionVM.P1, 2, PackedInt32Array([0x7d2, 6])) == 0 and bare.unknown.size() > 0,
			"without a stage push the query answers 0 and is logged")


## ANCHOR_POSE's matrix (FUN_001e8498 with FUN_00100fa8 / FUN_00101110): slot 0 turned 90 degrees about y, slot 2 the identity.
func _anchor_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var mats := f + 0x54d0
	var rot := [0.0, 0.0, -1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 2.0, 3.0, 1.0]
	var ident := [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0]
	for k in 16:
		vm.m.wf(mats + 4 * k, rot[k])
		vm.m.wf(mats + 0x80 + 4 * k, ident[k])
	for k in 3:
		vm.m.wf(mats + 0x70 + 4 * k, 5.0 + k)                    # slot 1's position
	MotionCmd.anchor(vm, f)
	var got := []
	for k in 16:
		got.append(vm.m.f32(f + 0x43e0 + 4 * k))
	var want := [-1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 2.0, 3.0, 1.0]
	check(got == want, "the anchor: slot 2 x slot 0 transposed, the axes turned (%s)" % [got])
	check(vm.m.u32(f + 0x20a4) == f + 0x43e0 and vm.m.f32(f + MotionVM.F_POS) == 5.0 and vm.m.f32(f + MotionVM.F_POS + 8) == 7.0,
			"the pointer and the position")
	check(MotionCmd.mat_transpose(MotionCmd.mat_transpose(rot)) == rot, "transposing twice")


## Command 4050 (MotionCmd.weapon_weight, sc3_cmd_exec case 0xfd2): the weapon file's table +0x44 {count, word pointers};
## index <= count (the word after the list too), a null entry skipped, flag 1 -> 1.0 else 0, no table at version 9004; a bout
## fighter's weapon file (FighterMotion.WEAPON_FILE_AT) has an empty table, so Lizardman's calls (indices 1 .. 4) write
## nothing; with SC3_A5_DIR his WEAP files 464 .. 471 are checked to be so.
func _weapon_weight_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var m := vm.m
	var obj := 0x3000000
	var file := obj + 0x100
	var table := file + 0x80
	var w1 := file + 0x100
	var w2 := file + 0x104
	m.alloc(obj, 0x400)
	m.w32(f + 0x22d4, obj)
	m.w32(obj + 0x50, file)
	m.w8(file, 9)
	m.w8(file + 1, 14)
	m.w32(file + MotionCmd.MODEL_TABLE, table)
	m.w32(table, 2)                                   # count 2: entry 0 null, entry 1 -> w1, the word after the list -> w2
	m.w32(table + 8, w1)
	m.w32(table + 12, w2)
	vm._set_context(f, MotionVM.ch(f, 0))                # the running channel (exec reads its frame-changed word)
	var cmd := func(index: int, flag: int) -> void:
		MotionCmd.exec(vm, f, 3, PackedInt32Array([4050, index, flag]))
	cmd.call(1, 1)
	check(m.f32(w1) == 1.0, "4050: flag 1 sets entry 1's word to 1.0")
	cmd.call(1, 2)
	check(m.u32(w1) == 0, "4050: any other flag clears it")
	cmd.call(2, 1)
	check(m.f32(w2) == 1.0, "4050: index = count takes the word after the list")
	m.w32(w2, 0)
	cmd.call(3, 1)
	cmd.call(0, 1)
	check(m.u32(w1) == 0 and m.u32(w2) == 0, "4050: past the bound and a null entry write nothing")
	m.w8(file + 1, 4)                                 # version 9004: no table
	cmd.call(1, 1)
	check(m.u32(w1) == 0, "4050: a file of version 9004 has no table")
	MotionCmd.exec(vm, f, 2, PackedInt32Array([4050, 1]))
	check(m.u32(w1) == 0, "4050: two arguments do nothing")
	check(vm.unknown.is_empty(), "4050 is ported, nothing logged (%s)" % [vm.unknown.keys()])
	# a bout fighter's weapon object (FighterMotion.alloc_weapon): its file is version 9014 with an empty table
	m.w32(f + 0x22d4, FighterMotion.alloc_weapon(m, 0))
	var own := m.u32(m.u32(f + 0x22d4) + 0x50)
	check(own == FighterMotion.WEAPON_FILE_AT and m.u8(own) * 1000 + m.u8(own + 1) == 9014
			and m.s32(m.u32(own + MotionCmd.MODEL_TABLE)) == 0, "the bout fighter's weapon file: 9014, empty table")
	var before := m.region(own)
	for index in range(1, 5):
		for flag in 2:
			cmd.call(index, flag)
	check(m.region(own) == before and vm.unknown.is_empty(), "Lizardman's calls leave the bout fighter's weapon file as it was")
	check(FighterMotion.words_off(m, f) == 0, "an empty table hides nothing")
	# the console's weapon with the four severed tails (extras.sc3_weapon.weights): the script 0 of Lizardman's demonstration
	FighterMotion.alloc_weapon(m, 0, [null, 1.0, 1.0, 1.0, 1.0])
	check(FighterMotion.words_off(m, f) == 0, "the file's words are all on")
	for index in range(1, 5):
		cmd.call(index, 0)
	check(FighterMotion.words_off(m, f) == 0b11110, "its four words cleared, the null entry 0 none (%d)" % FighterMotion.words_off(m, f))
	cmd.call(2, 1)
	check(FighterMotion.words_off(m, f) == 0b11010, "the costume's word on again (%d)" % FighterMotion.words_off(m, f))
	var a5 := OS.get_environment("SC3_A5_DIR")
	if a5 == "":
		return
	for slot in range(464, 472):
		var c := _chunk(a5.path_join("%04d.bin" % slot), 0)
		var t := c.decode_u32(MotionCmd.MODEL_TABLE)
		check(c[0] * 1000 + c[1] == 9014 and t > 0 and c.decode_s32(t) == 0, "Lizardman's WEAP %d: version 9014, empty table" % slot)


## The legs (LegIK): its Euler angles invert FUN_00101fa8's order; an ankle whose sole points under the floor (y 0) turns
## toward it (the sole rises) and the toe follows the ankle.
func _legs_unit() -> void:
	for e in [[0.05, -0.1, 0.2], [-0.2, 0.15, -0.3]]:
		var back: Array = LegIK.euler(LegIK.rot(e[0], e[1], e[2]))
		check(absf(back[0] - e[0]) < 1e-5 and absf(back[1] - e[1]) < 1e-5 and absf(back[2] - e[2]) < 1e-5,
				"Euler round trip %s -> %s" % [e, back])
	var vm := _vm()
	var f := MotionVM.P1
	vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
	var sp := StagePush.new(vm)
	sp.load_table(BoutHarness.push_table(14), 0x01c00000)
	var legs := LegIK.new(vm, sp)
	vm.m.wf(f + LegIK.POSE + 0x3c4, 1.0)
	for s in WorldStep.SLOTS:
		legs.set_slot(f, s, Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)))
	# a leg standing on its toes: the knee over the ankle, the ankle pitched down (its x axis 40 degrees under the horizontal)
	legs.set_slot(f, 16, Transform3D(Basis(Vector3.BACK, -0.25 * TAU), Vector3(0, 0.5, 0)))
	var down := Basis(Vector3.BACK, -0.11 * TAU)
	legs.set_slot(f, 17, Transform3D(down, Vector3(0, 0.08, 0)))
	legs.set_slot(f, 18, Transform3D(down, Vector3(0.12, -0.02, 0)))
	var before := (legs.get_slot(f, 17) * Vector3(LegIK.SOLE.x, LegIK.SOLE.y, 0)).y
	legs._ankles(f)
	legs._toes(f)
	var after := (legs.get_slot(f, 17) * Vector3(LegIK.SOLE.x, LegIK.SOLE.y, 0)).y
	check(after > before, "the pressed sole turns up toward the floor (%.4f -> %.4f)" % [before, after])
	check(legs.get_slot(f, 18).origin.distance_to(legs.get_slot(f, 17) * Vector3(LegIK.TOE.x, LegIK.TOE.y, 0)) < 1e-4,
			"the toe sits at its offset under the ankle")


## The leg pass's hand chains 4 / 5 (FUN_001c76a8 [B03 0x1c7680]): the targets that a hit off the ground leaves on the hands
## (HitReact's FUN_001de628) hold them by the chains' weight, which decays by 0.82 a frame in the air; the legs' chains the
## same.  Regression (motion_joints8.json set 1): the port solved the legs alone, the arms under motion 0x9d went off.
func _hands_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
	var sp := StagePush.new(vm)
	sp.load_table(BoutHarness.push_table(14), 0x01c00000)
	var legs := LegIK.new(vm, sp)
	vm.m.w32(f + 0x3d90, 1)
	vm.m.w8(f + 0x2382, 1)
	vm.m.wf(f + LegIK.POSE + 0x3c4, 1.0)
	for s in WorldStep.SLOTS:
		legs.set_slot(f, s, Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)))
	var target := Vector3(0.35, 1.3, 0.1)
	for k in 2:
		var ids: Array = LegIK.HANDS[k]
		legs.set_slot(f, ids[2], Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.0)))       # shoulder, elbow, hand along x
		legs.set_slot(f, ids[1], Transform3D(Basis.IDENTITY, Vector3(0.3, 1.5, 0.0)))
		legs.set_slot(f, ids[0], Transform3D(Basis.IDENTITY, Vector3(0.55, 1.5, 0.0)))
		var c := legs._chain(f, 4 + k)
		for i in 3:
			vm.m.wf(c + 0x10 + 4 * i, target[i])
		vm.m.wf(c + 0x1c, 1.0 if k == 0 else 0.0)
	legs.plant(f)
	check(absf(vm.m.f32(legs._chain(f, 4) + 0x20) - 0.82) < 1e-6, "the weight decays by 0.82 (%f)" % vm.m.f32(legs._chain(f, 4) + 0x20))
	vm.m.wf(legs._chain(f, 4) + 0x20, 1.0)
	legs.solve(f)
	check(legs.get_slot(f, 9).origin.distance_to(target) < 1e-3, "the right hand on its target (%s)" % legs.get_slot(f, 9).origin)
	check(absf(legs.get_slot(f, 9).origin.distance_to(legs.get_slot(f, 8).origin) - 0.25) < 1e-4, "the forearm keeps its length")
	check(legs.get_slot(f, 13).origin.is_equal_approx(Vector3(0.55, 1.5, 0.0)), "a chain without a weight leaves its hand")


## A hit's spin (FUN_001e8388 -> +0x3afc / +0x3b00, FUN_001e4090 [B03 0x1e3ba8]) turns the anchor by speed / 72 turns a frame
## about its world axis, in the placement's frame, and fades by 0.985; flag 0x47 drops the anchor instead.  A height without a
## direction still leaves an axis (table B03 0x429d00: (0, 1e-6)), so its speed stays.  The stick's tilt (FUN_001e6e10) turns
## it about the axes of the drawn view.  Regression (motion_joints8.json set 1): neither the spin nor the view was ported.
func _spin_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var o := MotionVM.P2
	var place := Transform3D(Basis(Vector3.UP, 0.1 * TAU), Vector3(1.0, 0.5, 2.0))
	vm.put_matrix(f + 0x54d0, place)
	vm.put_matrix(o + 0x54d0, Transform3D.IDENTITY)
	vm.put_matrix(f + 0x43e0, Transform3D.IDENTITY)
	vm.m.w32(f + 0x3ad4, 0x01900000)
	vm.m.alloc(0x01900000, 0x80)
	vm.m.w16(0x01900000, 110)                                    # the group's speed
	HitReact.new(vm)._direction(f, 0x01900010)                    # a record of height 0
	var axis := Vector3(vm.m.f32(f + HitReact.SPIN + 4), vm.m.f32(f + HitReact.SPIN + 8), vm.m.f32(f + HitReact.SPIN + 12))
	check(absf(vm.m.f32(f + HitReact.SPIN) - 1.1) < 1e-6 and axis.length() > 0.0 and axis.length() < 1e-5,
			"a height without a direction keeps its spin (%f about %s)" % [vm.m.f32(f + HitReact.SPIN), axis])
	vm.integrate(f)
	var got := vm.matrix_at(f + 0x43e0)
	var want := place.basis.transposed() * Basis(axis.normalized(), 1.1 / 72.0 * TAU) * place.basis
	check(got.basis.is_equal_approx(want) and got.origin.is_equal_approx(place.origin), "the anchor turned (%s, want %s)" % [got.basis, want])
	check(absf(vm.m.f32(f + HitReact.SPIN) - 1.1 * 0.985) < 1e-6, "the spin fades (%f)" % vm.m.f32(f + HitReact.SPIN))
	vm.m.w8(f + MotionVM.F_FLAGS + 0x47, 1)
	vm.m.w32(f + 0x20a4, 0x1234)
	vm.integrate(f)
	check(vm.m.u32(f + 0x20a4) == 0 and vm.matrix_at(f + 0x43e0).basis.is_equal_approx(want), "flag 0x47 drops the anchor, no turn")
	vm.view = Transform3D(Basis(Vector3.UP, 0.25 * TAU), Vector3(3, 1, 0))
	vm.put_matrix(f + 0x54d0, Transform3D.IDENTITY)
	vm.put_matrix(f + 0x43e0, Transform3D.IDENTITY)
	vm.m.w32(f + 0x22f8, 4)                                      # KB_TILT[4]: -0.023 turns about the view's x axis
	vm.knockback_turn(f)
	var x_axis := vm.view.basis.transposed() * Vector3.RIGHT
	check(vm.matrix_at(f + 0x43e0).basis.is_equal_approx(Basis(x_axis, -0.023 * TAU)), "the stick tilts about the view's x axis, %s" % x_axis)


## A throw's escape hits with no move record (HitReact.impulse, group 0): the knockback's inertia is zero, the speed the fighters
## had before is gone.  Regression (motion_pads4.json): the port left it alone.
func _escape_unit() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	for k in 3:
		vm.m.wf(f + 0x4470 + 4 * k, 0.05)
	HitReact.new(vm).impulse(1.0, f, 0, -1)
	for k in 3:
		check(vm.m.f32(f + 0x4470 + 4 * k) == 0.0 and vm.m.f32(f + 0x3ab0 + 4 * k) == 0.0, "no record: no speed on axis %d" % k)


## The 1ST task's early returns (sc3_fighter_task_1st [B03 0x1d7288]): a held fighter (+0x22c4), one that is not ready and memory
## profile 3 leave the landing step out; the select scene steps the motion without the pad's part.
func _step_gates_unit() -> void:
	var landed := func(prepare: Callable) -> float:
		var vm := _vm()
		var f := MotionVM.P1
		vm.m.wf(f + 0x2630, 0.25)                                 # the look weight, set to 1 past every return
		prepare.call(vm, f)
		vm.fighter_step(f)
		return vm.m.f32(f + 0x2630)
	var plain: float = landed.call(func(_vm: MotionVM, _f: int) -> void: pass)
	check(plain == 1.0, "a free fighter's step runs on (%f)" % plain)
	var gates := {
		"held": func(vm: MotionVM, f: int) -> void: vm.m.w32(f + 0x22c4, 1),
		"not ready": func(vm: MotionVM, _f: int) -> void: vm.ready = func(_g: int) -> bool: return false,
		"the select scene": func(vm: MotionVM, _f: int) -> void: vm.m.w32(MotionVM.g(MotionVM.G_SCENE), MotionVM.SCENE_SELECT),
		"memory profile 3": func(vm: MotionVM, _f: int) -> void: vm.m.w16(MotionVM.g(MotionVM.G_MODE), MotionVM.PROFILE_NONE),
	}
	for name in gates:
		check(landed.call(gates[name]) == 0.25, "%s: the step returns early" % name)


## The weapon slots in the leg pass (LegIK, FUN_001c76a8 [B03 0x1c7680]): each rides the pass in its table parent's frame, so a
## positive height correction h lands once more on its local's translation y (along the parent's y axis), it follows its
## parent through the lean, a weapon on a weapon keeps its local, one without a parent only rises, and all keep their rows'
## scale.  Regression (Cassandra's weapon 2.6 mm p90 off in its parent's frame on motion_pads1.json, the captured +0x1ff4: the
## port lifted the weapon slots as world matrices, and the skeleton's weapon bones took neither the lift nor the lean).
## PoseBlend (FUN_001c7380 at the leg pass's end, formats/animation.md 2.3): the pose step turns the arrays before the fade names
## the blend's source (FUN_001df400 before FUN_001e3970: the last frame's array); the ground pass then moves every masked slot
## of the current array toward it by its weight (FUN_00101938), the weapon rows without their scale and scaled again, the
## placement by the rotations' slerp where a lerped row vanishes (a half turn at weight 1/2); with the legs off too, and not
## once rung out (B03 FUN_001de678 skips the leg pass, docs/10 G2).  Regressions: the port blended in the pose, before the world
## step, so the body push saw the blended pose (the game's spheres stand on the unblended one: motion_world5 / 6.json) and a
## lift or push under a blend was not blended; a rung-out fighter's pose was still blended; a half turn of the facing at weight
## 1/2 left the placement's basis zero.
func _pose_blend_unit() -> void:
	var cur2 := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 0.0))
	var last2 := Transform3D(Basis(Vector3.UP, 0.1 * TAU), Vector3(1.0, 1.2, 0.0))
	var sc := Vector3(1.1, 1.2, 1.3)
	var scaled := func(t: Transform3D) -> Transform3D:
		return Transform3D(Basis(t.basis.x * sc.x, t.basis.y * sc.y, t.basis.z * sc.z), t.origin)
	var cur23 := Transform3D(Basis(Vector3.RIGHT, 0.2 * TAU), Vector3(0.3, 1.1, 0.1))
	var last23 := Transform3D(Basis(Vector3.BACK, 0.15 * TAU), Vector3(0.5, 1.3, 0.0))
	for rung in [false, true]:
		var vm := _vm()
		var m := vm.m
		var f := MotionVM.P1
		m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		m.w32(f + 0xb90, 0)
		m.w32(f + 0xb94, f + WorldStep.ARRAYS)
		var last_arr := f + WorldStep.ARRAYS
		PoseBlend.set_slot(m, last_arr, Transform3D(Basis(Vector3.UP, PI), Vector3(0.4, 0.0, 0.0)))   # the placement faced back
		PoseBlend.set_slot(m, last_arr + WorldStep.SLOT * 2, last2)
		PoseBlend.set_slot(m, last_arr + WorldStep.SLOT * 23, scaled.call(last23))
		m.w32(f + 0x3d90, 1)                                   # a model and a trail model (FUN_001e3970's gates)
		m.w32(f + 0x3db4, 1)
		m.w64(f + PoseBlend.MASK, 0xffffffff)
		for k in WorldStep.SLOTS:
			m.wf(f + PoseBlend.WEIGHTS + 4 * k, 0.6)
		m.wf(f + 0x433c, 0.1)
		vm.next_array(f)
		vm.trail_fade(f)
		var cur_arr := f + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE
		check(m.u32(f + 0xb94) == cur_arr and m.u32(f + 0xb98) == last_arr and m.u32(f + PoseBlend.SOURCE) == last_arr,
				"the pose step turns the arrays before the fade names the last frame's as the source")
		check(absf(m.f32(f + PoseBlend.WEIGHTS) - 0.5) < 1e-6, "the weight faded to 0.5 (%f)" % m.f32(f + PoseBlend.WEIGHTS))
		PoseBlend.set_slot(m, cur_arr, Transform3D(Basis.IDENTITY, Vector3.ZERO))
		PoseBlend.set_slot(m, cur_arr + WorldStep.SLOT * 2, cur2)
		PoseBlend.set_slot(m, cur_arr + WorldStep.SLOT * 23, scaled.call(cur23))
		var ground := GroundPass.new(vm, StagePush.new(vm))
		ground.legs = null                                      # the legs off: the blend still ends the leg pass
		m.w8(f + GroundPass.RING_OUT, int(rung))
		ground.ground(f)
		var got2 := PoseBlend.get_slot(m, cur_arr + WorldStep.SLOT * 2)
		var got23 := PoseBlend.get_slot(m, cur_arr + WorldStep.SLOT * 23)
		var got0 := PoseBlend.get_slot(m, cur_arr)
		if rung:
			check(got2.origin.is_equal_approx(cur2.origin) and got2.basis.is_equal_approx(cur2.basis), "rung out: no blend (%s)" % got2.origin)
			continue
		var want2 := PoseBlend.olerp(cur2, last2, 0.5)
		check(got2.origin.distance_to(want2.origin) < 1e-5 and got2.basis.x.distance_to(want2.basis.x) < 1e-5,
				"a slot halfway toward the last frame's (%s, want %s)" % [got2.origin, want2.origin])
		var want23: Transform3D = scaled.call(PoseBlend.olerp(cur23, last23, 0.5))
		check(got23.origin.distance_to(want23.origin) < 1e-5 and got23.basis.x.distance_to(want23.basis.x) < 1e-5
				and got23.basis.y.distance_to(want23.basis.y) < 1e-5,
				"a weapon slot blended without its rows' scale, then scaled again (%s, want %s)" % [got23.basis, want23.basis])
		check(absf(got0.basis.determinant() - 1.0) < 1e-4 and got0.origin.is_equal_approx(Vector3(0.2, 0.0, 0.0)),
				"a half turn of the placement at 1/2 keeps a rotation (%s)" % got0)
		ground.blend = false                                    # the world check's arrays: a capture's, already blended once
		ground.ground(f)
		var again := PoseBlend.get_slot(m, cur_arr + WorldStep.SLOT * 2)
		check(again.origin.is_equal_approx(got2.origin) and again.basis.is_equal_approx(got2.basis),
				"with the blend off the ground pass leaves the arrays (%s)" % again.origin)
	# a blend of 3 frames fades by the EE's sub.s: 2/3, 1/3 as the game holds them (ai_training3.json; regression: a last bit less)
	var vm3 := _vm()
	var f3 := MotionVM.P1
	vm3.m.w32(f3 + 0x4384, 5)
	vm3.m.w32(f3 + 0x3d90, 1)
	vm3.m.w32(f3 + 0x3db4, 1)
	MotionCmd.trail(vm3, f3, 3)
	for want3: int in [0x3f2aaaab, 0x3eaaaaab]:
		vm3.trail_fade(f3)
		check(vm3.m.u32(f3 + PoseBlend.WEIGHTS) == want3, "the blend's weight 0x%x, want 0x%x" % [vm3.m.u32(f3 + PoseBlend.WEIGHTS), want3])


func _legs_weapons_unit() -> void:
	var h := 0.02
	for on in [true, false]:
		var vm := _vm()
		var f := MotionVM.P1
		vm.m.alloc(MotionVM.g(StagePush.FRAME) & ~0xf, 0x10)
		var sp := StagePush.new(vm)
		sp.load_table(BoutHarness.push_table(14), 0x01c00000)
		var legs := LegIK.new(vm, sp)
		vm.m.wf(f + LegIK.POSE + 0x3c4, 1.0)
		for s in WorldStep.SLOTS:
			legs.set_slot(f, s, Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)))
		legs.set_slot(f, 5, Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0)))           # the head
		for z in [-0.1, 0.1]:                                                           # the legs: hip, knee bent forward, ankle, toe
			var b := 15 if z < 0.0 else 19
			var down := Basis(Vector3.BACK, -0.25 * TAU)
			legs.set_slot(f, b, Transform3D(down, Vector3(0.0, 1.0, z)))
			legs.set_slot(f, b + 1, Transform3D(down, Vector3(0.12, 0.55, z)))
			legs.set_slot(f, b + 2, Transform3D(down, Vector3(0.0, 0.12, z)))
			legs.set_slot(f, b + 3, Transform3D(down, Vector3(0.1, 0.02, z)))
		var shin := HandIK.length(Vector3(-0.12, -0.43, 0.0))
		var thigh := HandIK.length(Vector3(0.12, -0.45, 0.0))
		LegIK.set_lengths(vm.m, f, PackedFloat32Array(LIMBS.slice(0, 4) + [shin, thigh, shin, thigh]))
		var hand := Transform3D(Basis(Vector3.BACK, 0.25 * TAU), Vector3(0.3, 1.2, 0.1))  # te_r: its y axis along -x
		legs.set_slot(f, WeaponTable.RIGHT, hand)
		var l23 := Transform3D(Basis(Vector3.UP, 0.1 * TAU), Vector3(0.1, 0.2, 0.3))
		var l24 := Transform3D(Basis(Vector3.RIGHT, 0.2 * TAU), Vector3(0.0, 0.4, 0.0))
		var free := Transform3D(Basis(Vector3.UP, 0.3 * TAU), Vector3(0.5, 0.7, -0.2))
		var sc := Vector3(1.1, 1.2, 1.3)                                                 # the rows' scale (+0x3c4 x 3002's vector)
		var scaled := func(t: Transform3D) -> Transform3D:
			return Transform3D(Basis(t.basis.x * sc.x, t.basis.y * sc.y, t.basis.z * sc.z), t.origin)
		var bare := func(t: Transform3D) -> Transform3D:
			return Transform3D(Basis(t.basis.x.normalized(), t.basis.y.normalized(), t.basis.z.normalized()), t.origin)
		legs.set_slot(f, 23, scaled.call(hand * l23))
		legs.set_slot(f, 24, scaled.call(hand * l23 * l24))
		legs.set_slot(f, 25, scaled.call(free))
		for k in WeaponTable.COUNT:
			vm.m.w8(f + WeaponTable.F_TABLE + k, [WeaponTable.RIGHT, 23][k] if k < 2 else -1)
		var cb := f + LegIK.CB
		vm.m.w32(cb + 4 * 0x30, int(on))
		vm.m.wf(cb + 4 * 0x31, h)
		vm.m.w32(cb + 0x18 * 3 + 8, 1)                    # the head point's entry touches, 1 m over a drop: the lean
		vm.m.wf(cb + 0x18 * 4 + 4, -1.0)
		vm.m.wf(cb + 0x18 * 7 + 4, -1.0)
		legs.solve(f)
		var lift := Vector3(0, h, 0) if on else Vector3.ZERO
		var hand2 := legs.get_slot(f, WeaponTable.RIGHT)
		var w23 := legs.get_slot(f, 23)
		var w24 := legs.get_slot(f, 24)
		var w25 := legs.get_slot(f, 25)
		var near := func(a: Transform3D, b: Transform3D) -> bool:
			return a.origin.distance_to(b.origin) < 1e-5 and (a.basis.x - b.basis.x).length() < 1e-5 \
					and (a.basis.y - b.basis.y).length() < 1e-5 and (a.basis.z - b.basis.z).length() < 1e-5
		var tag := "on" if on else "off"
		if on:
			check(not near.call(hand2, Transform3D(hand.basis, hand.origin + lift)), "the hand leans over the drop")
		else:
			check(near.call(hand2, hand), "no correction: no lean, the hand stays")
		check(near.call(LegIK.inverse_rt(hand2) * bare.call(w23), Transform3D(l23.basis, l23.origin + lift)),
				"%s: weapon 23 on the hand at its local + h along the hand's y (%s)" % [tag, (LegIK.inverse_rt(hand2) * bare.call(w23)).origin])
		check(near.call(LegIK.inverse_rt(bare.call(w23)) * bare.call(w24), Transform3D(l24.basis, l24.origin + lift)),
				"%s: weapon 24 on weapon 23 at its local + h" % tag)
		check(near.call(bare.call(w25), Transform3D(free.basis, free.origin + lift)), "%s: weapon 25 without a parent only rises" % tag)
		for w in [w23, w24, w25]:
			var t: Transform3D = w
			check(Vector3(t.basis.x.length(), t.basis.y.length(), t.basis.z.length()).distance_to(sc) < 1e-5,
					"%s: the rows keep their scale" % tag)


## The lean over a drop stops at a turn of 45 degrees, at 35 against the body's tilt: B03 0x1c7680 writes the sine of half the turn as
## 0x3ec3ef15 or 0x3e99f61c.  Regression: the port held 0.30073762 for the second (0.3007058), so the torso of a fighter leaning over the
## ring's edge stood 60 urad off for as long as it hung there, up to 35 um at the head (ai_standard2 set 1, motion_pads4 set 4).
func _lean_limit_unit() -> void:
	for c in [[0.0, -35.0], [6.0, 45.0]]:                # the base height of the head point's entry, the turn about z (degrees)
		var vm := _vm()
		var f := MotionVM.P1
		var legs := LegIK.new(vm, StagePush.new(vm))
		for s in WorldStep.SLOTS:
			legs.set_slot(f, s, Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)))
		legs.set_slot(f, 5, Transform3D(Basis.IDENTITY, Vector3(1.0, 1.0, -0.19999999)))     # its point 1 m before the root
		var cb := f + LegIK.CB
		vm.m.w32(cb + 0x18 * 3 + 8, 1)
		vm.m.wf(cb + 0x18 * 4 + 4, -1.0)
		vm.m.wf(cb + 0x18 * 7 + 4, -1.0)
		vm.m.wf(cb + 0x18 * 4 + 16, c[0])
		vm.m.wf(cb + 0x18 * 4 + 20, -3.0)
		legs._lean(f)
		var x := legs.get_slot(f, 2).basis.x
		var off := atan2(x.y, x.x) - deg_to_rad(c[1])
		check(absf(off) < 1e-6 and absf(x.z) < 1e-6, "the lean's limit is %.0f degrees (%.1f urad off)" % [absf(c[1]), off * 1e6])


## The viewer's fighter (FighterMotion on res://assets/motions_0608.glb, Mitsurugi, with motions_0000.glb for the common
## clips): motion 0 (the stance) loops without input; forward held leaves it for the walk motions (0x36 -> 0x40 -> 0x41 from
## the stance) and the root motion carries the fighter toward the opponent; A starts the stance's attack 0xda on channel 1.
func _fighter() -> void:
	var path := "res://assets/motions_0608.glb"
	if not ResourceLoader.exists(path) or not ResourceLoader.exists("res://assets/motions_0000.glb"):
		print("fighter check skipped (no %s / motions_0000.glb)" % path)
		return
	var s := (load(path) as PackedScene).instantiate()
	var root: Node = s if s.has_meta("extras") else s.find_child("fighter", true, false)
	var kh11: Dictionary = root.get_meta("extras", {}).get("sc3_kh11", {})
	var own := (s.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&"")
	var cs := (load("res://assets/motions_0000.glb") as PackedScene).instantiate()
	var common := (cs.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&"")
	check(not kh11.is_empty(), "the motions glb carries extras.sc3_kh11")
	if kh11.is_empty():
		s.free()
		cs.free()
		return
	var bout := BoutHarness.new_bout()
	var fm := bout.add(kh11, Vector3(-1.7, 0, 0), 0.25, own, common)
	bout.add(kh11, Vector3(1.7, 0, 0), 0.75, own, common)
	var tick := func(pad: int) -> void: bout.step(PackedInt32Array([pad, 0]), [])
	# the contact window table the attack window reads (DAT_0041a664 + 0x338; B03 image values)
	var tbl := fm.m.u32(MotionVM.g(0x41a664))
	check(fm.m.s16(tbl + 0x338 + 8 * 15) == 3 and fm.m.s16(tbl + 0x338 + 8 * 15 + 2) == 4, "contact window row 15 of group 0")
	check(fm.m.s16(tbl + 0x3b8 + 8 * 1 + 2) == 1, "contact window row 1 of group 1")
	check(fm.m.f32(tbl + 0x90 + 0x6c) != 0.0, "the knockback rows of the battle table (DAT_0041a664 + 0x90 kind 1)")
	for k in 100:
		tick.call(0)
	check(fm.motion(0) == 0 and fm.motion(1) == -1, "the stance loops (0x%x / 0x%x)" % [fm.motion(0), fm.motion(1)])
	check(fm.layers().size() > 0 and fm.layers()[0].bank == 0, "the stance's pose layer")
	for a in [0x26bc, 0x26c8, 0x26cc]:                                   # the 1ST task runs the stun gauge (MotionVM.stun_gauge)
		fm.m.wf(fm.f + a, 5.0)
	tick.call(0)
	check(fm.m.f32(fm.f + 0x26cc) == 4.0 and absf(fm.m.f32(fm.f + 0x3a84) - 0.8) < 1e-6,
			"a tick counts the stun gauge down: %s, factor %s" % [fm.m.f32(fm.f + 0x26cc), fm.m.f32(fm.f + 0x3a84)])
	for a in [0x26bc, 0x26cc]:                                           # back to idle
		fm.m.wf(fm.f + a, -1.0)
	fm.m.wf(fm.f + 0x26c8, 0.0)
	var x0 := fm.position().x
	var seen := {}
	for k in 50:
		tick.call(FighterMotion.PAD_FORWARD)
		seen[fm.motion(0)] = true
	check(not seen.has(0) and seen.size() >= 2, "forward: the stance hands over to the walk motions (%s)" % [seen.keys()])
	check(fm.position().x > x0 + 1.0, "the root motion carries the fighter forward (%.3f -> %.3f)" % [x0, fm.position().x])
	check(absf(fm.position().z) < 0.05 and absf(fm.facing() - 0.25) < 0.01, "straight toward the opponent")
	for k in 70:
		tick.call(0)
	for k in 6:
		tick.call(FighterMotion.PAD_A)
	check(fm.motion(1) == 0xda, "A starts the attack 0xda on channel 1 (0x%x)" % fm.motion(1))
	check(fm.vm.unknown.size() < 10, "few unported calls (%s)" % fm.vm.unknown)
	# the world step's body push: walking into the other fighter stops at the two radii (0.6 m), without it the fighter walks
	# through; the poses stand every slot on the root (no legs)
	for push in [true, false]:
		var w := BoutHarness.new_bout()
		w.legs_on = false
		var a := w.add(kh11, Vector3(-1.0, 0, 0), 0.25, own, common)
		var b := w.add(kh11, Vector3(1.0, 0, 0), 0.75, own, common)
		var poses := []
		for side in [a, b]:
			var fs: FighterMotion = side
			poses.append(func() -> Callable:
				return func(slot: int) -> Transform3D:
					return Transform3D(Basis.IDENTITY, fs.position() + Vector3(0, 0.0 if slot == 0 else 1.0, 0)))
		for k in 150:
			w.step(PackedInt32Array([FighterMotion.PAD_FORWARD, 0]), poses)
			if push:
				w.world_step()
		var gap: float = b.position().x - a.position().x      # the other fighter is pushed too
		if push:
			check(gap > 0.55 and gap < 0.65, "the body push keeps the radii apart: %.3f" % gap)
		else:
			check(gap < 0.0, "without the push the fighter walks through: %.3f" % gap)
	s.free()
	cs.free()


## ================================================================================================ the capture check

const FIELDS := {
	"channel": [[0x02, 2], [0x08, 4], [0x10, 4], [0x1a, 2], [0x1c, 2], [0x1e, 2], [0x24, 2], [0x26, 2], [0x28, 2], [0x30, 4],
			[0x48, 2], [0x4a, 2], [0x4e, 2], [0x52, 2], [0x54, 2], [0x56, 2], [0x58, 2], [0x5c, 4], [0x60, 4], [0x64, 2],
			[0x66, 2], [0x68, 2], [0x6c, 4], [0x70, 4]],
	"player": [[0x02, 2], [0x0a, 2], [0x0c, 2], [0x10, 4], [0x18, 2], [0x20, 4], [0x24, 4], [0x28, 4], [0x2c, 4], [0x30, 4],
			[0x40, 4], [0x92, 2], [0x94, 4]],
	"layer": [[0x04, 4], [0x08, 4], [0x10, 8], [0x94, 4], [0x98, 4], [0xa0, 4], [0xa4, 4], [0xa8, 4]],
}
const FLOATS := [0x08, 0x10, 0x20, 0x24, 0x28, 0x2c, 0x30, 0x40, 0x5c, 0x60, 0x6c, 0x70, 0x94, 0x98, 0xa0, 0xa4, 0xa8]
const TOL := 1e-3

var stats := {}
var shown := 0
var verbose := 0
var trace_set := OS.get_environment("SC3_MOTION_SET").to_int() if OS.get_environment("SC3_MOTION_SET") != "" else -1
var cur_set := 0
var trace_at := -1                       # SC3_MOTION_TRACE=counter: the native calls of that step
var anchor_before := [0, 0]               # each fighter's anchor pointer +0x20a4 before the step
var only := ""                            # SC3_MOTION_ONLY: list the mismatches of the fields whose name contains it


func _capture() -> void:
	var path := OS.get_environment("SC3_MOTION_CAPTURE")
	var a5 := OS.get_environment("SC3_A5_DIR")
	if path == "" or a5 == "":
		print("capture check skipped (SC3_MOTION_CAPTURE / SC3_A5_DIR not set)")
		return
	verbose = OS.get_environment("SC3_MOTION_VERBOSE").to_int()
	only = OS.get_environment("SC3_MOTION_ONLY")
	trace_at = OS.get_environment("SC3_MOTION_TRACE").to_int() if OS.get_environment("SC3_MOTION_TRACE") != "" else -1
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	_shapes_capture(cap, a5)
	var franges: Array = cap.fighter_ranges
	var granges: Array = cap.global_ranges
	var frames: Array = cap.frames
	var files := {}
	var steps := 0
	var skipped := 0
	var apart := 0
	var limit := OS.get_environment("SC3_MOTION_STEPS").to_int()
	var shake_on := world_on and react_on and _in_ranges(granges, CameraDirector.VIEWS + CameraShake.STEPS)   # hits start shakes too
	var shake_phase := _shake_phases(cap, granges) if shake_on else {}
	var points_on := _in_ranges(granges, StagePush.PREV) and _in_ranges(granges, StagePush.EXTENTS)
	for i in frames.size() - 1:
		if limit > 0 and steps >= limit:
			break
		var fa: Dictionary = frames[i]
		var fb: Dictionary = frames[i + 1]
		step_round = _stretch_after(step_round, fa, fb)
		if int(fb.counter) != int(fa.counter) + 1 or int(fa.set) != int(fb.set):
			continue
		var tables: Array = cap.tables[int(fa.set)]
		if not _loadable(tables):
			skipped += 1
			continue
		var vm := _load(cap, fa, tables, franges, granges, a5, files)
		var nxt := _load(cap, fb, tables, franges, granges, a5, files)
		if nxt.gs32(FRAME_COUNT) - vm.gs32(FRAME_COUNT) > FRAMES_APART:
			apart += 1
			continue
		_take_view(vm, fa)
		var ext := _external(vm, nxt)
		var lives := [vm.m.f32(MotionVM.P1 + 0x3a0c), vm.m.f32(MotionVM.P2 + 0x3a0c)]   # the hit log's life before the step
		_inject(vm, nxt)
		for k in 2:                                  # frame k read before its AI ran: the pad out of frame k + 1's history
			var f: int = [MotionVM.P1, MotionVM.P2][k]
			var held := vm.m.u32(f + 0x22d8)
			var read := _read_pad({int(fa.counter): fa, int(fb.counter): fb}, int(fb.counter), k, int(fb.counter), franges)
			if read >= 0 and (read & 0x3c00 != held & 0x3c00 or MotionVM.pad_buttons(read) != MotionVM.pad_buttons(held)):
				vm.m.w32(f + 0x22d8, read)
				vm.m.w32(f + 0x22dc, read & ~held)       # its presses (regression: P1's K of frame 844 began no attack)
				vm.m.w32(f + 0x22e4, held)
				late_pads += 1
		_human_pads(vm.m, nxt.m)
		anchor_before = [vm.m.u32(MotionVM.P1 + 0x20a4), vm.m.u32(MotionVM.P2 + 0x20a4)]
		vm.trace = int(fb.counter) == trace_at and (trace_set < 0 or int(fb.set) == trace_set)
		cur_set = int(fb.set)
		step_counter = int(fb.counter)
		for a in SCENE_WORDS:                        # the scene's update at the tick's head: the phase machine's round words
			vm.m.w32(MotionVM.g(a) & ~3, nxt.m.u32(MotionVM.g(a) & ~3))
		for f in [MotionVM.P1, MotionVM.P2]:         # ... and FUN_001ffab0
			WeaponEffects.clear_events(vm.m, f)
		if scene_first:
			vm.battle_update()
		stats_on = world_on and react_on and _in_ranges(franges, BattleStats.BASE)
		if stats_on and vm.gs16(RoundFlow.G_WORLD) != 0:    # FUN_001ddba8 (priority 0x50), before the tasks
			BattleStats.frame_start(vm, MotionVM.P1, MotionVM.P2)
		_root_yaws(vm, int(fa.set), int(fa.counter))
		_mood_clocks(vm, franges, int(fa.set), int(fa.counter))
		var faces := [vm.m.f32(MotionVM.P1 + 0x43d4), vm.m.f32(MotionVM.P2 + 0x43d4)]   # the stage push's last facing
		var stage: StagePush = _stage_push(vm, faces) if world_on and _world_ready(cap, franges) else null   # query 0x7d2 reads it too
		if stage != null:
			vm.point_ground = stage.point_on_ground
		if world_on:
			_hit_load(vm, cap.tables[int(fb.set)], int(fb.set), int(fb.counter), fa.get("act", []))
		if shake_on:                                     # the scripts' camera shakes (tools/motion_capture.py --shake)
			vm.on_effect = func(f: int, id: int, args: PackedInt32Array) -> void:
				CameraShake.command(vm.m, f, id, args)
				if verbose > 0 and (CameraShake.IDS.has(id) or id in CameraShake.IMPACTS):
					var cur := vm.m.u32(f + MotionVM.F_CUR)
					print("  shake %d: P%d motion 0x%x command %s" % [int(fb.counter), 1 if f == MotionVM.P1 else 2, vm.m.u16(cur + 2), args])
		vm.fighter_step(MotionVM.P1, active[MotionVM.P1])
		_posed(vm, nxt, MotionVM.P1)                     # P1's pose of this frame is evaluated before P2's task runs
		vm.fighter_step(MotionVM.P2, active[MotionVM.P2])
		if world_on:                                     # the trainer's drawn class too, set between the fighters' tasks and the world step
			for f in [MotionVM.P1, MotionVM.P2]:
				classes_drawn += int(_take_class(vm, f, nxt.m.s32(f + HIT_CLASS)))
		clean_step = ext == ""
		no_world_step = false
		if world_on and _world_ready(cap, franges):      # the world task (priority 150), then the 2ND tasks (200 / 201)
			_world(vm, nxt, cap.tables[int(fb.set)], stage)
			if react_on:                                 # the 2ND tasks' hit reaction, P1 then P2 (HitReact)
				var hr := HitReact.new(vm)
				hr.task_2nd(MotionVM.P1)
				hr.task_2nd(MotionVM.P2)
				AttractDirector.new(vm).step()          # the attract demo's life rules (docs/09 9.1)
				if nxt.gs16(RoundFlow.G_WORLD) != 0:     # the feet task's flags, events and FUN_002fbe50
					WorldStep.feet_flags(vm, MotionVM.P1, MotionVM.P2)
					if stats_on:
						BattleStats.feet_events(vm, MotionVM.P1, MotionVM.P2)
						BattleStats.frame_end(vm, MotionVM.P1, MotionVM.P2)
		if not scene_first:                              # SC3_MOTION_SCENE=after: the battle scene's update after the tasks
			vm.battle_update()
		_compare(vm, nxt, int(fb.counter))
		if shake_on:
			vm.on_effect = Callable()
			_shake_check(vm, nxt, int(fb.counter) + int(shake_phase[int(fb.set)]))
		if world_on and react_on:
			_hit_events(vm, nxt, lives, int(fb.counter))
		if world_on and fb.has("act"):
			_activity(vm, cap.tables[int(fb.set)], fb.act, int(fb.counter))
		mood_carry = [int(fb.set), int(fb.counter), vm.m.s32(MotionVM.P1 + MotionVM.F_MOOD_CLOCK), vm.m.s32(MotionVM.P2 + MotionVM.F_MOOD_CLOCK)]
		yaw_carry = [int(fb.set), int(fb.counter), vm.pose_yaws, vm.m.f32(MotionVM.P1 + 0x16f0), vm.m.f32(MotionVM.P1 + 0x16f4),
				vm.m.f32(MotionVM.P2 + 0x16f0), vm.m.f32(MotionVM.P2 + 0x16f4)]
		if world_on:
			_hit_save(vm, cap.tables[int(fb.set)], int(fb.set), int(fb.counter))
		if stage != null and not no_world_step and nxt.gs16(RoundFlow.G_WORLD) != 0:      # else the ground pass did not run
			if points_on:
				_point_bits(nxt, int(fb.counter))
			_floor_bits(nxt, faces, int(fb.counter))
		steps += 1
		if ext != "":
			external[ext] = external.get(ext, 0) + 1
	print("motion capture: %d steps (%d skipped: tables not on the DVD), external events %s, mismatches by field (all / clean steps):" % [
			steps, skipped, external])
	print("  pads read before the AI wrote them, taken from the next frame's input history: ", late_pads)
	var keys := stats.keys()
	keys.sort()
	for k in keys:
		if stats[k][0] or stats[k][2]:
			print("  %s: %d / %d, clean %d / %d" % [k, stats[k][0], stats[k][1], stats[k][2], stats[k][3]])
	print("  not ported: ", vm_unknown)
	print("  pairs with the game elsewhere between them (FRAMES_APART): ", apart)
	print("  falls drawn by the game's generator (DRAWN_FALLS): ", falls_drawn, ", hit classes (_take_class): ", classes_drawn)
	if world_on and react_on:
		print("  hit log events (docs/09 section 9.1): game %d, the port's equal %d (clean %d / %d), the port's own %d, in steps without the game's world step %d" % [
				hit_ev.game, hit_ev.equal, hit_ev.equal_clean, hit_ev.game_clean, hit_ev.port_only, hit_ev.no_world])
		var hit_floor: int = HIT_FLOORS.get(path.get_file(), 0) if limit == 0 else 0   # SC3_MOTION_STEPS: a part, no floor
		check(hit_ev.equal >= hit_floor, "%d of the game's hit events equal in the port (at least %d)" % [hit_ev.equal, hit_floor])
	if world_poses != "" and limit == 0 and path.get_file() in POSED_OFF:
		var allowed: Dictionary = POSED_OFF[path.get_file()].duplicate()
		for w: String in EXACT_WORDS:
			allowed.get_or_add("exact " + w, 0)
		for want: String in allowed:
			var off := 0
			for k: String in stats:
				if k.ends_with(want):
					off = maxi(off, stats[k][0])
			check(off <= int(allowed[want]), "one step on the posed arrays: %s off in %d steps, at most %d" % [want, off, allowed[want]])
	if world_on:
		print("  world steps with the arrays read late (not clean): ", world_unsettled, ", under the pose blend (not clean): ",
				world_blended, ", without a world step: ", world_skipped,
				", stage tables: ", world_stage.keys())
	check(steps > 0, "capture steps")
	if floor_bits.still > 0:
		print("  floor heights under the placement and the feet of fighters standing still: %d, %d equal bit for bit" % [floor_bits.still,
				floor_bits.equal])
		check(floor_bits.equal == floor_bits.still, "the floor query gives the game's heights bit for bit (%d of %d)" % [
				floor_bits.equal, floor_bits.still])
	if points_on:
		print("  the body's end points of the stage push: where the push left them %d, equal bit for bit %d; moved since by the other's %d, apart %d" % [
				point_bits.left, point_bits.equal, point_bits.moved, point_bits.apart])
		check(point_bits.equal == point_bits.left and point_bits.apart == 0 and (point_bits.left > 0 or limit > 0),
				"the push's points are the game's bit for bit (%s)" % point_bits)
	if shake_on:
		print("  camera shake: %d steps, %d equal (%d of them read before the frame's update, or on from such a read); " % [
				shakes.steps, shakes.equal, shakes.shifted]
				+ "%d shakes started in the game, %d of them equal, %d the port's own" % [shakes.game, shakes.started, shakes.own])
		check(shakes.game > 0 or limit > 0, "the game shakes in this capture")
		check(shakes.steps - shakes.equal <= int(SHAKE_TORN.get(path.get_file(), 0)) and shakes.own == 0,
				"every step's shake equals the game's (%d of %d)" % [shakes.equal, shakes.steps])
	_reset_capture(cap, franges, granges, a5, files)


var floor_bits := {still = 0, equal = 0}
var point_bits := {left = 0, equal = 0, moved = 0, apart = 0}


## The body's back, sides and front (ids 0x2d .. 0x30: the captured placement's matrix x the captured extents, StagePush.point) against
## the points the push stored of them (PREV), their x and z: the ground pass moves the array up or down after it, the pose blend
## rewrites it (such frames are left out, as in _floor_bits).  Where the other fighter's push has moved the array since, all four lie apart
## by that one move (`moved`, within POINT_NEAR); everywhere else they are the stored words.
const POINT_NEAR := 5e-6


func _point_bits(nxt: MotionVM, frame: int) -> void:
	var sp := StagePush.new(nxt)
	for f in [MotionVM.P1, MotionVM.P2]:
		if nxt.m.u16(f + MotionVM.F_VALUES) == 0xc or not _arrays_settled(nxt, f) or _blended(nxt, f):
			continue
		var off: Array[Vector2] = []
		for id in range(0x2d, 0x31):
			var want := nxt.m.v3(StagePush.g(StagePush.PREV) + 0x10 * (nxt.m.s8(f + 0x22c0) * StagePush.SIDE_POINTS + id))
			var got := sp.point(f, id)
			off.append(Vector2(got.x - want.x, got.z - want.z))
		var kind := "left"
		if off.any(func(d: Vector2) -> bool: return absf(d.x) > POINT_NEAR or absf(d.y) > POINT_NEAR):
			kind = "moved" if off.all(func(d: Vector2) -> bool: return (d - off[0]).length() <= POINT_NEAR) else "apart"
		point_bits[kind] += 1
		var same := off.all(func(d: Vector2) -> bool: return d == Vector2.ZERO)
		point_bits.equal += int(same)
		if verbose > 0 and (kind == "apart" or kind == "left" and not same):
			print("  points %d:%d P%d %s: %s um" % [cur_set, frame, 1 if f == MotionVM.P1 else 2, kind, off.map(func(d: Vector2) -> Vector2: return d * 1e6)])


## The floors of the contact entries 0 .. 2 (the placement, the feet) from the captured arrays against the captured ones, on the frames
## the fighter does not move (its world step leaves the array where the query read it), but the feet that the leg pass has since put
## elsewhere (the entry's height over slot 0, +0x10, is another one now).  Regression: the crossing of the plane was rounded
## to the nearest, one step of 7.6 um off on half of the frames, and the gravity ramp began on another frame (stats_just1 set 0, 159).
func _floor_bits(nxt: MotionVM, faces: Array, frame: int) -> void:
	var sp := _stage_push(nxt, faces)
	if sp == null:
		return
	var gp := GroundPass.new(nxt, sp)
	for f in [MotionVM.P1, MotionVM.P2]:
		if nxt.m.f32(f + 0x44b0) != 0.0 or nxt.m.f32(f + 0x44b8) != 0.0 or not _arrays_settled(nxt, f) or _blended(nxt, f):
			continue
		var at := range(3).map(func(i: int) -> int: return f + GroundPass.CONTACTS + 0x18 * i + 4)
		var want := at.map(func(a: int) -> int: return nxt.m.u32(a))
		var over := at.map(func(a: int) -> float: return nxt.m.f32(a + 0xc))
		gp.feet(f, nxt.m.u32(f + GroundPass.CONTACTS + 4 * 0x32))
		for i in 3:
			if i > 0 and absf(nxt.m.f32(at[i] + 0xc) - over[i]) > 1e-6:
				continue
			var same: bool = nxt.m.u32(at[i]) == want[i]
			floor_bits.still += 1
			floor_bits.equal += int(same)
			if not same and verbose > 0:
				print("  floor %d:%d P%d entry %d: 0x%x vs game 0x%x" % [cur_set, frame, 1 if f == MotionVM.P1 else 2, i, nxt.m.u32(at[i]), want[i]])


## The stretch of its set that frame `fb` belongs to, `fa` the frame before it in the capture and `round_no` that one's: the restarts of the
## set's frame counter, as _free_run counts them.  Regression: counted over the steps taken, a stretch of two frames went uncounted (the
## continue's in ai_standard2 set 1), and SC3_WORLD_POSES found no poses of the rounds after it.
static func _stretch_after(round_no: int, fa: Dictionary, fb: Dictionary) -> int:
	if int(fb.set) != int(fa.set):
		return 0
	return round_no + int(int(fb.counter) < int(fa.counter))


func _stretch_unit() -> void:
	var fr := [[0, 1], [0, 2], [1, 5], [1, 6], [1, 1], [1, 2], [1, 1], [1, 2]].map(func(a: Array) -> Dictionary: return {set = a[0], counter = a[1]})
	var got := [0]
	for i in range(1, fr.size()):
		got.append(_stretch_after(got[-1], fr[i - 1], fr[i]))
	check(got == [0, 0, 0, 0, 1, 1, 2, 2], "a set's stretches by its counter's restarts: %s" % [got])


const FRAME_COUNT := 0x399590
const FRAMES_APART := 60                   # two frames whose counters follow each other are no step past this (ai_exact2 set 3: the continue's
                                           # screen, 469 frames between counter 1 of phase 4 and counter 2 of phase 5)
const SHAKE_TORN := {"shake_slams1.json": 1}   # frame 888 of set 0, read in the middle of the update: its step counted, its value not
var shakes := {steps = 0, equal = 0, shifted = 0, game = 0, started = 0, own = 0}


## Each set's frame counter DAT_00399590 minus P1's counter: the most frequent one (a read late in its frame has the next's).
func _shake_phases(cap: Dictionary, granges: Array) -> Dictionary:
	var seen := {}
	var at := 0
	for r in granges:
		if FRAME_COUNT >= int(r[0]) and FRAME_COUNT < int(r[1]):
			at += FRAME_COUNT - int(r[0])
			break
		at += int(r[1]) - int(r[0])
	for fr in cap.frames:
		var d := _unz(fr.g).decode_s32(at) - int(fr.counter)
		var of: Dictionary = seen.get_or_add(int(fr.set), {})
		of[d] = of.get(d, 0) + 1
	var out := {}
	for k in seen:
		out[k] = seen[k].keys().reduce(func(a: int, b: int) -> int: return a if seen[k][a] >= seen[k][b] else b)
	return out


## The shake's words after the step's commands and the next frame's update (the capture reads after it), against the game's.
## A frame read before its update (the fighters' tasks have run, the update of task 400 has not) holds the state after the
## commands alone, and the step from it takes two updates: both count as equal, apart in `shifted`.
func _shake_check(vm: MotionVM, nxt: MotionVM, count: int) -> void:
	var v := CameraShake.at()
	var root := vm.m.u32(v + 0x10)
	if not vm.m.has(root, 0x320):
		vm.m.alloc(root, 0x320)
	var mine := vm.m.u32(v + CameraShake.FRESH) != 0
	var kept := range(CameraShake.CURRENT, CameraShake.STATE_END, 4).map(func(o: int) -> int: return vm.m.u32(v + o))
	var unread := _shake_off(vm, nxt).is_empty()          # the state after the commands, before the update
	CameraShake.step(vm.m, count)
	var game := nxt.m.u32(v + CameraShake.ON) != 0 and (nxt.m.s32(v + CameraShake.STEPS) == 1 or nxt.m.u32(v + CameraShake.FRESH) != 0)
	var off := _shake_off(vm, nxt)
	if not off.is_empty():
		var late := unread
		if not late:
			for i in kept.size():
				vm.m.w32(v + CameraShake.CURRENT + 4 * i, kept[i])
			CameraShake.step(vm.m, count - 1)
			CameraShake.step(vm.m, count)
			late = _shake_off(vm, nxt).is_empty()
		if late:
			off = []
			shakes.shifted += 1
	shakes.steps += 1
	shakes.equal += 1 if off.is_empty() else 0
	shakes.game += 1 if game else 0
	shakes.started += 1 if game and mine and off.is_empty() else 0
	shakes.own += 1 if mine and not game and not off.is_empty() else 0
	if not off.is_empty() and verbose > 0:
		print("  shake %d: %s" % [step_counter, ", ".join(off)])


## The shake's words that differ from the game's.
func _shake_off(vm: MotionVM, nxt: MotionVM) -> Array:
	var v := CameraShake.at()
	var off := []
	for o in range(CameraShake.CURRENT, CameraShake.STATE_END - 4, 4):
		if vm.m.u32(v + o) != nxt.m.u32(v + o):
			off.append("+0x%x %x / %x" % [o, vm.m.u32(v + o), nxt.m.u32(v + o)])
	return off


## The fighter's reset (FighterMotion.round_init, FUN_001d6918) on the captured reset frames: the phase handler runs it for both
## fighters at the tick's head of time 0 of the phases 1, 6 and 7 (the battle's start, each round's set-up, the entrances),
## before their 1ST tasks, and a segment's first frame (counter 0) is read between the two.  On each, the words the reset
## writes are spoilt, then round_init runs: the status values, the blend channels and their rates, flag 0x1f and the stun word
## equal the game's (value 0x21 of Tira, which the reset keeps, left as it is).  The other flags are left out: the motions the
## handler starts after the reset set some again (0x37, 0x38, 0x3d).  A frame can be read inside the resets (ai_rare2 68: P2's
## channels cleared, its weight share not yet written): a word the next frame, still at time 0 of the phase, holds as the port
## writes it counts as read early.
const RESET_PHASES := [1, 6, 7]
const RESET_CHECK_CHANNELS := [3, 4, 5, MotionVM.CH_VOICE, 7, 9, 10, 13]


func _reset_capture(cap: Dictionary, franges: Array, granges: Array, a5: String, files: Dictionary) -> void:
	var frames := 0
	var off := 0
	var early := 0
	for i in cap.frames.size():
		var fr: Dictionary = cap.frames[i]
		var tables: Array = cap.tables[int(fr.set)]
		if int(fr.counter) != 0 or not _loadable(tables):
			continue
		var rv := _load(cap, fr, tables, franges, granges, a5, files)
		if rv.gs32(RoundFlow.G_PHASE_TIME) != 0 or not rv.gs32(MotionVM.G_PHASE) in RESET_PHASES:
			continue
		frames += 1
		var words := []                                   # [name, address, size, the game's value]
		for f in [MotionVM.P1, MotionVM.P2]:
			var vals := FighterMotion.RESET_VALUES + [[0x13, 0]]
			if rv.m.s16(f + MotionVM.F_ID) != MotionVM.TIRA:
				vals.append([MotionVM.V_MOOD, 0])
			for iv in vals:
				words.append(["value 0x%x" % iv[0], f + MotionVM.F_VALUES + 2 * iv[0], 2])
			for c in RESET_CHECK_CHANNELS:
				words.append(["channel %d" % c, f + MotionVM.F_BLEND + 4 * c, 4])
				words.append(["channel %d rate" % c, f + 0x2634 + 4 * c, 4])
			words.append(["flag 0x1f", f + MotionVM.F_FLAGS + FighterMotion.FLAG_GRAVITY, 1])
			words.append(["stun word 0x3ad0", f + 0x3ad0, 4])
		for w in words:
			w.append(_word(rv.m, w[1], w[2]))
			_put_word(rv.m, w[1], w[2], 0x5a5a5a5a)
		for f in [MotionVM.P1, MotionVM.P2]:
			FighterMotion.round_init(rv, f)
		for w in words:
			var x := _word(rv.m, w[1], w[2])
			if x != int(w[3]):
				if _reset_word_after(cap, i, rv, w[1], w[2], franges, granges, a5, files) == x:
					early += 1
					continue
				off += 1
				if verbose > 0:
					print("  set %d P%d reset %s: 0x%x vs game 0x%x" % [int(fr.set), 1 if w[1] < MotionVM.P2 else 2, w[0], x, w[3]])
	print("  the fighters' reset: %d frames, %d words off, %d read inside the resets" % [frames, off, early])
	if frames > 0:
		check(off == 0, "the fighter's reset (FighterMotion.round_init) writes the game's words on every captured reset frame")


## The word at `a` of the frame after frame `i` when it is still at time 0 of the same phase (both read in one tick), else -1.
func _reset_word_after(cap: Dictionary, i: int, rv: MotionVM, a: int, size: int, franges: Array, granges: Array, a5: String,
		files: Dictionary) -> int:
	if i + 1 >= cap.frames.size():
		return -1
	var fr: Dictionary = cap.frames[i + 1]
	var tables: Array = cap.tables[int(fr.set)]
	if not _loadable(tables):
		return -1
	var nv := _load(cap, fr, tables, franges, granges, a5, files)
	if nv.gs32(RoundFlow.G_PHASE_TIME) != 0 or nv.gs32(MotionVM.G_PHASE) != rv.gs32(MotionVM.G_PHASE):
		return -1
	return _word(nv.m, a, size)


func _word(m: EeMem, a: int, size: int) -> int:
	return m.u8(a) if size == 1 else (m.u16(a) if size == 2 else m.u32(a))


func _put_word(m: EeMem, a: int, size: int, v: int) -> void:
	if size == 1:
		m.w8(a, v & 0xff)
	elif size == 2:
		m.w16(a, v & 0xffff)
	else:
		m.w32(a, v)


## The round words the phase machine writes at a tick's head, which the one-step check takes from the captured next frame.
const SCENE_WORDS := [MotionVM.G_PHASE, RoundFlow.G_PHASE_TIME, RoundFlow.G_RESULT, RoundFlow.G_WINNER,
		RoundFlow.G_SECONDS]                       # the clock's tick (sc3_clock_sub) is the scene's too: the 1ST tasks read it after
var vm_unknown := {}
var falls_drawn := 0                      # falls the game's generator drew otherwise, taken from the capture (_take_fall)
var classes_drawn := 0                    # ... and hit classes (_take_class)
var ties_taken := 0                       # ties of an extent's growth the game settled the other way (_take_ties)
var tie_most := 0.0                       # m: the widest of them
var spheres_late := {}                    # frame -> how many frames late its body spheres were read (_settle_spheres)
var world_on := OS.get_environment("SC3_WORLD") != ""   # SC3_WORLD=1: run the ported world step (WorldStep) before the compare
var react_on := OS.get_environment("SC3_REACT") != ""   # SC3_REACT=1 (with SC3_WORLD): then the 2ND tasks' hit reaction (HitReact)
var stats_on := false                      # this step runs the battle statistics (a capture that holds their block)
var world_trace := OS.get_environment("SC3_WORLD_TRACE") != ""   # SC3_WORLD_TRACE=1: print each step's moves, game vs WorldStep
var world_unsettled := 0                   # world steps whose captured arrays were read after the next pose (not clean)
var world_blended := 0                     # world steps under the pose blend: the arrays before it not captured (not clean)
var world_skipped := 0                     # steps the game ran no world step in (not clean)
var no_world_step := false                 # this step is one of them
var step_counter := 0
var step_round := 0                       # the set's stretch: the restarts of its frame counter so far
var hit_ev := {game = 0, game_clean = 0, equal = 0, equal_clean = 0, port_only = 0, no_world = 0}
## The game's hit events the one-step check finds equal in the port (2026-10-31): capture file -> count.  The attract demo's
## life rules of frame 1357 are AttractDirector's; what is missing are two contacts of motion_world4 (23:643, 23:1120: pairs 2 cm
## short of touching, the capture check's band, docs/09 9.1) and, in motion_world2, the port's own early contact (5:320).  motion_pads1 holds the scripted bouts of tools/pad_scenarios.json
## (docs/09 9.2); motion_pads3 its wall and ring-out bouts (`place`, stage D).  From shake_slams1 on every event of the game but the eleven
## that follow the captured arrays or are written from outside the step (docs/09 9.1 "On the captures of December").
const HIT_FLOORS := {"motion_world2.json": 68, "motion_world4.json": 152, "motion_pads1.json": 67, "motion_pads3.json": 23,
		"shake_slams1.json": 23, "stats_pads1.json": 49, "stats_slams1.json": 26, "stats_just1.json": 5, "stats_restart1.json": 4,
		"motion_pads4.json": 99, "motion_joints8.json": 77, "motion_rounds1.json": 2, "ai_ability3.json": 41, "ai_astaroth.json": 34,
		"ai_attract4.json": 70, "ai_cervantes.json": 7, "ai_exact2.json": 9, "ai_exact3.json": 58, "ai_exact4.json": 42, "ai_exact6.json": 36,
		"ai_hwang.json": 17, "ai_nightmare.json": 10, "ai_rare1.json": 48, "ai_rare2.json": 55, "ai_standard2.json": 23,
		"ai_training3.json": 69, "ai_xianghua.json": 14}
var hits_shown := 0
var hits_verbose := OS.get_environment("SC3_HITS_VERBOSE").to_int()   # list this many differing hit events


## The hit log's events of this step (HitLog: a hit type or a life change against `lives` before it), the game's against the
## port's field by field.
func _hit_events(vm: MotionVM, nxt: MotionVM, lives: Array, frame: int) -> void:
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		var ge := HitLog.entry(nxt.m.region(f))
		var pe := HitLog.entry(vm.m.region(f))
		var game := HitLog.is_event(ge, lives[k])
		if no_world_step:                            # the game ran no world step, the check's port did: not comparable
			hit_ev.no_world += int(game)
			continue
		if not game:
			if HitLog.is_event(pe, lives[k]):
				hit_ev.port_only += 1
				if hits_shown < hits_verbose:
					hits_shown += 1
					print("  hit event %d:%d P%d the port's only\n    port %s\n    game %s" % [cur_set, frame, k + 1, HitLog.show(pe),
							HitLog.show(ge)])
			continue
		var d := HitLog.diff(pe, ge)
		hit_ev.game += 1
		hit_ev.game_clean += int(clean_step)
		hit_ev.equal += int(d.is_empty())
		hit_ev.equal_clean += int(d.is_empty() and clean_step)
		if not d.is_empty() and hits_shown < hits_verbose:
			hits_shown += 1
			print("  hit event %d:%d P%d%s differs in %s\n    port %s\n    game %s" % [cur_set, frame, k + 1,
					"" if clean_step else " (not clean)", d, HitLog.show(pe), HitLog.show(ge)])


## The capture holds the whole matrix arrays (tools/motion_capture.py --world).
static func _world_ready(cap: Dictionary, franges: Array) -> bool:
	for r in franges:
		if int(r[0]) == WorldStep.ARRAYS and int(r[1]) - int(r[0]) >= WorldStep.SLOT * WorldStep.SLOTS:
			return true
	return false


## The body push of the world step (06-combat-logic.md 8.0) checked through the positions: the residual game - VM of each fighter
## is taken as its push; the matrix arrays before the push are the captured ones moved back by it, and WorldStep must find that
## push again from them.  The bodies are the shape objects of the owner's list +0x200 in memory (`_hit_load`).
func _world(vm: MotionVM, nxt: MotionVM, tables: Array, stage: StagePush) -> void:
	var ws := WorldStep.new(vm)
	var fs := [MotionVM.P1, MotionVM.P2]
	ws.stage = stage
	var posed: Array = posed_arrays.get([cur_set, step_round, step_counter], [])
	var floors: StagePush = ws.stage if ws.stage != null else StagePush.new(vm)
	ws.ground = GroundPass.new(vm, floors) if posed.is_empty() else SettledGround.new(vm, floors, nxt)
	ws.ground.blend = false                      # the captured arrays already carry the game's blend (regression: blended twice)
	ws.hits = HitTest.new(vm, ws.ground.floor_src)
	ws.resolve = HitResolve.new(vm)
	_hit_shapes(vm, fs.map(func(f: int) -> int: return nxt.m.u32(f + 0xb98)), ws.hits)
	for f in fs:
		if _blended(nxt, f):
			clean_step = false
			world_blended += 1
			break
		if not _arrays_settled(nxt, f):
			clean_step = false
			world_unsettled += 1
			break
	var thrown := nxt.m.u8(MotionVM.P1 + 0x238c) != 0 or nxt.m.u8(MotionVM.P2 + 0x238c) != 0
	for f in fs:                                 # FUN_001e6370 writes the mass to owner +0x224 and blend channel 1 alike
		var w := nxt.m.f32(f + WorldStep.OWNER + WorldStep.O_MASS)
		if w != nxt.m.f32(f + MotionVM.F_BLEND + 4) or (w == 0.0 and not thrown):
			clean_step = false                   # the game skipped its world step (FUN_001dccb0's gates)
			world_skipped += 1
			no_world_step = true
			break
	for k in 2:
		var f: int = fs[k]
		var rx := nxt.m.f32(f + MotionVM.F_POS) - vm.m.f32(f + MotionVM.F_POS)
		var rz := nxt.m.f32(f + MotionVM.F_POS + 8) - vm.m.f32(f + MotionVM.F_POS + 8)
		for o in [0xb90, 0xb94, 0xb98]:              # the current array's index and pointer, the previous one's pointer
			vm.m.w32(f + o, nxt.m.u32(f + o))
		for i in 3:
			var a := f + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE * i
			for o in range(0, WorldStep.SLOT * WorldStep.SLOTS, 4):
				vm.m.w32(a + o, nxt.m.u32(a + o))
		if posed.is_empty():
			ws.shift(f, -rx, -rz)
		else:
			_put_posed(vm, f, posed[k], _pos(vm, f) - (posed[2 + k] as Vector3))
	if not posed.is_empty():
		clean_step = true
	var before := [_pos(vm, MotionVM.P1), _pos(vm, MotionVM.P2)]
	var depth := [ws._deepest(MotionVM.P1, MotionVM.P2), 0.0]
	if world_trace and depth[0] > 0.0:
		print("  pairs ", step_counter, " ", _pairs(ws))
	if world_trace:
		var rs := []
		for k in 2:
			rs.append(_pos(nxt, fs[k]) - before[k])
			ws.shift(fs[k], rs[k].x, rs[k].z)
		depth[1] = ws._deepest(MotionVM.P1, MotionVM.P2)
		for k in 2:
			ws.shift(fs[k], -rs[k].x, -rs[k].z)
	ws.push_and_follow(MotionVM.P1, MotionVM.P2)
	if world_trace:
		var line := ""
		for k in 2:
			var f: int = fs[k]
			var want: Vector3 = _pos(nxt, f) - before[k]
			var got: Vector3 = _pos(vm, f) - before[k]
			line += " P%d game %+.4f %+.4f vm %+.4f %+.4f st %d m %.3f |" % [k + 1, want.x, want.z, got.x, got.z,
					vm.m.s32(f + WorldStep.OWNER + WorldStep.O_STATE), vm.m.f32(f + WorldStep.OWNER + WorldStep.O_MASS)]
		var gap := ws.slot_pos(MotionVM.P1, 1) - ws.slot_pos(MotionVM.P2, 1)
		print("  world ", cur_set, ":", step_counter, line, " gap %.4f throw %d %d depth %.4f (captured %.4f)" % [
				Vector2(gap.x, gap.z).length(), vm.m.u8(MotionVM.P1 + 0x238c), vm.m.u8(MotionVM.P2 + 0x238c), depth[0], depth[1]])


## The pairs of the shape phase with an overlap, deepest first: [weighted, raw, slot a, slot b, weight a, weight b].
static func _pairs(ws: WorldStep) -> Array:
	var out := []
	for a in ws.body_spheres(MotionVM.P1):
		for b in ws.body_spheres(MotionVM.P2):
			var r: float = a.radius + b.radius
			var d := ws._center(MotionVM.P1, a).distance_to(ws._center(MotionVM.P2, b))
			if d < r:
				out.append([(r - d) * minf(a.weight, b.weight), r - d, a.slot, b.slot, a.weight, b.weight])
	out.sort_custom(func(x, y): return x[0] > y[0])
	return out.slice(0, 3)


var hit_active := {}                      # shape address -> its activity (+0xc) after the last step of this run of frames
var hit_radius := {}                      # ... and its radius +0x50, which HitTest._low leaves as it last set it
var hit_last := ""                         # "set:counter" of that step


## The bout's hit shapes (the capture's per-bout copy of the owners' +0x210 lists) at their addresses before the VM step, so
## its motion starts switch them (MotionVM.hit_shapes); their activity +0xc from frame k's `act` (motion_capture.py --world, per frame) when the capture
## has it, else our previous step's (gaps keep the last known activity).  The 0x90-byte copies overlap (spheres are 0x60
## apart), so the words are written once all copies are mapped: reads and writes then see the same bytes.
func _hit_load(vm: MotionVM, tables: Array, set_id: int, counter: int, act: Array) -> void:
	if not hit_last.begins_with("%d:" % set_id) or int(hit_last.get_slice(":", 1)) > counter:
		hit_active.clear()                       # another bout
		hit_radius.clear()
	for k in 2:
		for e in (tables[k] as Dictionary).get("shapes", {}).get("0x210", []):
			vm.m.add(int(e[0]), Marshalls.base64_to_raw(e[1]))
		# the body push's list +0x200 too (regression: only +0x210 was mapped, so a bout over the loaded state found no body
		# spheres and never made the shape phase's push, set 5 frame 242); each object in its own size, so the 0x90-byte copies
		# of the 0x60-byte spheres do not overlap
		for e in (tables[k] as Dictionary).get("shapes", {}).get("0x200", []):
			var raw := Marshalls.base64_to_raw(e[1])
			vm.m.add(int(e[0]), raw.slice(0, mini(int(HitShapes.OBJ_SIZE.get(raw[0xe], raw.size())), raw.size())))
			if hit_active.has(int(e[0])):        # command 39 switches layers off (regression: a fallen fighter's 14 spheres stayed on)
				vm.m.w16(int(e[0]) + 0xc, hit_active[int(e[0])])
	for k in 2:
		var shp: Array = (tables[k] as Dictionary).get("shapes", {}).get("0x210", [])
		var words := PackedByteArray()
		if act.size() == 2 and str(act[k]).length() == 8 * shp.size():
			words = str(act[k]).hex_decode()
		for i in shp.size():
			var a := int(shp[i][0])
			if not words.is_empty():
				vm.m.w16(a + 0xc, words.decode_u16(4 * i))
			elif hit_active.has(a):
				vm.m.w16(a + 0xc, hit_active[a])
			else:
				vm.m.w16(a + 0xc, Marshalls.base64_to_raw(shp[i][1]).decode_u16(0xc))
			if hit_radius.has(a):                    # regression: the copy's, of any frame, kept a foot 5 cm larger and it touched (ai_cervantes 218)
				vm.m.w32(a + 0x50, hit_radius[a])


## The shapes' activity after our step against the game's frame k + 1.
func _activity(vm: MotionVM, tables: Array, act: Array, frame: int) -> void:
	for k in 2:
		var shp: Array = (tables[k] as Dictionary).get("shapes", {}).get("0x210", [])
		if act.size() != 2 or str(act[k]).length() != 8 * shp.size():
			continue
		var words := str(act[k]).hex_decode()
		for i in shp.size():
			var x := vm.m.u16(int(shp[i][0]) + 0xc)
			var y := words.decode_u16(4 * i)
			_count("P%d hit activity" % (k + 1), x != y, "%d P%d hit activity shape %d (layer %d): %d vs game %d" % [frame, k + 1, i,
					words[4 * i + 3], x, y])


func _hit_save(vm: MotionVM, tables: Array, set_id: int, counter: int) -> void:
	for k in 2:
		for lst in ["0x200", "0x210"]:
			for e in (tables[k] as Dictionary).get("shapes", {}).get(lst, []):
				hit_active[int(e[0])] = vm.m.u16(int(e[0]) + 0xc)
				if lst == "0x210" and vm.m.u8(int(e[0]) + 0xe) == HitTest.SPHERE:
					hit_radius[int(e[0])] = vm.m.u32(int(e[0]) + 0x50)
	hit_last = "%d:%d" % [set_id, counter]


var a4_dir := OS.get_environment("SC3_A4_DIR")   # with it the world check runs the stage push on the captured stage's table
var world_stage := {}                      # "set: offset" of the stage tables found


## StagePush over the captured globals and the captured stage's table (BoutHarness.captured_table); the static data and the loaded
## flags are not in the capture, nor is FUN_001bc238's last facing (the facing before this step's VM).
func _stage_push(vm: MotionVM, faces: Array) -> StagePush:
	var off := BoutHarness.captured_table(vm.m, a4_dir)
	if off < 0:
		return null
	world_stage["%d: 0x%x" % [cur_set, off]] = true
	var sp := StagePush.new(vm)
	sp.statics(false)
	for k in 2:
		vm.m.wf(MotionVM.g(StagePush.LAST_FACING) + 4 * k, faces[k])
	return sp


## The captured current matrix array is the one the world step left: its root slot minus the previous array's equals the root
## move FUN_001e6158 wrote (+0x44b0, after the push).  A capture read late fits only after the next frame's pose evaluator ran.
static func _arrays_settled(nxt: MotionVM, f: int) -> bool:
	var cur := nxt.m.u32(f + 0xb94)
	var prev := nxt.m.u32(f + 0xb98)
	if not nxt.m.has(cur + 0x70, 12) or not nxt.m.has(prev + 0x70, 12):
		return false
	for k in [0, 8]:
		if absf(nxt.m.f32(cur + 0x70 + k) - nxt.m.f32(prev + 0x70 + k) - nxt.m.f32(f + 0x44b0 + k)) > 1e-5:
			return false
	return true


## The pose blend at the leg pass's end moved the captured arrays after the push (PoseBlend: the root at prev + (1 - w) x the
## move; none once rung out), so the arrays before the step are not in the capture: the step is not clean.  (They were counted
## as read late before: `_arrays_settled` fails on them.)
static func _blended(nxt: MotionVM, f: int) -> bool:
	return (nxt.m.u64(f + PoseBlend.MASK) >> 1) & 1 == 1 and nxt.m.f32(f + PoseBlend.WEIGHTS + 4) > 0.0 \
			and nxt.m.u8(f + GroundPass.RING_OUT) == 0


## The hit shapes (loaded before the step, _hit_load): the capsules' last end points come from `arrays`, each fighter's matrix array of the frame
## before (the per-bout copy's are any frame's), in the pair the captured toggle names; the step takes the other one.  Regression: the toggle
## was set to 1 on every step, so half of the steps cut the swept quad along its other diagonal and touched what the game's missed
## (ai_training3 set 2, frame 1413).
static func _hit_shapes(vm: MotionVM, arrays: Array, ht: HitTest) -> void:
	if not vm.m.has(MotionVM.g(HitTest.TOGGLE), 4):
		vm.m.alloc(MotionVM.g(HitTest.TOGGLE), 4)
	for k in 2:
		for s in ht.shapes([MotionVM.P1, MotionVM.P2][k] + WorldStep.OWNER):
			if vm.m.u8(s + 0xe) == HitTest.CAPSULE:
				ht.update(s, arrays[k])


static func _pos(vm: MotionVM, f: int) -> Vector3:
	return Vector3(vm.m.f32(f + MotionVM.F_POS), 0.0, vm.m.f32(f + MotionVM.F_POS + 8))


func _loadable(tables: Array) -> bool:
	for t in tables:
		if t.kh11[1] == null:
			return false
		for p in t.packs:
			if p[1] == null:
				return false
	return true


## The fighters' tables with bank 4's pack, which captures before 2026-12-23 leave out of their `packs` (four banks): every
## fighter's +0x428c is chunk 1 of a5/0003, Ivy's common motions (FighterMotion.PACK_IVY).
static func _with_bank4(tables: Array, m: EeMem, fs: Array) -> Array:
	var out := []
	for k in tables.size():
		var t: Dictionary = tables[k]
		var at := m.u32(int(fs[k]) + MotionVM.F_PACKS + 4 * FighterMotion.BANK_IVY)
		if t.packs.size() == FighterMotion.BANK_IVY and at != 0:
			t = t.duplicate()
			t.packs = t.packs + [[at, IVY_SLOT]]
		out.append(t)
	return out


## The falls a script draws for a fighter hit in the air: case native 35 (sc3_native_random, taus88) of 0 .. 7 -> 0x2464 .. 0x2469,
## 0x2466, 0x2467 (every KH11 file has the same switch, a5/0625 0xac017).  Only the `--ai` captures hold the generators.
const DRAWN_FALLS := [0x2464, 0x2469]
const HIT_CLASS := 0x3a64
const NEXT_MOTION := 0x52                 # channel: the motion a script asked for, started by the next step
const IVY_SLOT := 3                        # a5/0003 "IVY COMMON MOTION"


func _chunk(path: String, k: int) -> PackedByteArray:
	var b := FileAccess.get_file_as_bytes(path)
	return b.slice(b.decode_u32(4 + 4 * k), b.decode_u32(8 + 4 * k))


## Clip frame counts of a motion pack (u16 at each clip's start; 0 for an empty clip).
static func _pack_frames(c: PackedByteArray) -> PackedInt32Array:
	var n := c.decode_u32(0)
	var out := PackedInt32Array()
	out.resize(n)
	for i in n:
		var o := c.decode_u32(8 + 4 * i)
		var e := c.decode_u32(12 + 4 * i) if i + 1 < n else c.size()
		out[i] = c.decode_u16(o) if e > o else 0
	return out


func _load(cap: Dictionary, fr: Dictionary, tables: Array, franges: Array, granges: Array, a5: String, files: Dictionary) -> MotionVM:
	var m := EeMem.new()
	var fs: Array = cap.fighters
	for k in 2:
		var region := BoutHarness.capture_fighter(_unz(fr["p%d" % (k + 1)]), franges)
		if not _in_ranges(franges, 0x3db0):
			region.encode_s32(0x3db0, 1)                     # the hit-class override, not captured: 1 as FUN_0019a4d8 sets it
		m.add(int(fs[k]), region)
	var gb := _unz(fr.g)
	var gpos := 0
	for r in granges:
		var lo := int(r[0])
		var hi := int(r[1])
		m.add(lo + int(cap.data_shift), gb.slice(gpos, gpos + hi - lo))
		gpos += hi - lo
	var vm := MotionVM.new(m)
	tables = _with_bank4(tables, m, fs)
	for t in tables:
		var slot := int(t.kh11[1])
		var key := "k%d" % slot
		if not files.has(key):
			files[key] = _chunk("%s/%04d.bin" % [a5, slot], 0)
		if not m.has(int(t.kh11[0])):
			m.add(int(t.kh11[0]), files[key])
		for p in t.packs:
			if int(p[1]) == 0 and not m.has(int(p[0]) - _common_offset(a5, files)):
				# the common set a5/0000 is one block in RAM: its chunk 1 (the pack of banks 1..3) places the whole file,
				# with the input command table (chunk 6) fighter +0x3998 points into
				m.add(int(p[0]) - _common_offset(a5, files), files["common"])
			var pk := "p%d" % int(p[1])
			if not files.has(pk):
				files[pk] = _pack_frames(_chunk("%s/%04d.bin" % [a5, int(p[1])], 1))
			vm.packs[int(p[0])] = files[pk]
	if not files.has("image"):                     # static data (tables the code reads) from the decrypted B03 executable
		var img := FileAccess.get_file_as_bytes(OS.get_environment("SC3_B03_IMAGE"))
		files["image"] = img.slice(IMAGE_DATA[0] - IMAGE_BASE, IMAGE_DATA[1] - IMAGE_BASE) if img.size() else PackedByteArray()
	if (files["image"] as PackedByteArray).size():
		m.add_under(IMAGE_DATA[0], files["image"])
		if not _captured(granges, 0x399570):        # the frame-rate words at 60 Hz (docs/07 section 2) for older captures
			m.wf(MotionVM.g(0x399570), 1.0)
			m.wf(MotionVM.g(0x399574), 1.0)
			m.wf(MotionVM.g(0x39956c), 0.01668335)
			m.wf(MotionVM.g(0x39957c), 0.1634968)
	for f in fs:                                    # fighter +0x3994..+0x39a4 (older captures miss them): a5/0000 chunk 6
		if m.u32(int(f) + 0x3998) == 0 and files.has("common"):
			var base := _common_base(m)
			if base != 0:
				var c6 := base + (files["common"] as PackedByteArray).decode_u32(4 + 4 * 6)
				m.w32(int(f) + 0x3994, m.u32(c6))
				m.w32(int(f) + 0x3998, c6 + m.u32(c6 + 4))
				m.w32(int(f) + 0x399c, c6 + m.u32(c6 + 8))
	if motions_dir != "":
		var by_pack := {}
		for t in tables:
			by_pack[int(t.packs[0][0])] = _library("%s/motions_%04d.glb" % [motions_dir, int(t.packs[0][1])])
			for p in t.packs.slice(1):
				by_pack[int(p[0])] = _library("%s/motions_%04d.glb" % [motions_dir, int(p[1])])
		var yaw_by := {}
		var ik_by := {}
		for t in tables:
			for p in t.packs:
				var glb := "%s/motions_%04d.glb" % [motions_dir, int(p[1])]
				yaw_by[int(p[0])] = _yaws.get(glb, {})
				ik_by[int(p[0])] = _iks.get(glb, {})
		vm.root_base = func(pack: int, idx: int) -> float:
			return float((yaw_by.get(pack, {}) as Dictionary).get("clip_%03d" % idx, 0.0))
		vm.root_keys = func(pack: int, idx: int) -> RootKeys:
			var lib: AnimationLibrary = by_pack.get(pack)
			var nm := "clip_%03d" % idx
			return RootKeys.of(lib.get_animation(nm), (ik_by.get(pack, {}) as Dictionary).get(nm, {})) if lib != null and lib.has_animation(nm) else null
	for f in fs:                                    # the loaded model's parts (+0x3d90 / +0x3db4 / +0x3db8, outside the ranges)
		for a in [0x3d90, 0x3db4, 0x3db8]:
			if m.u32(int(f) + a) == 0:
				m.w32(int(f) + a, 1)
	if not _captured(granges, 0x41ad08):                   # the battle scene id (older captures)
		m.w32(MotionVM.g(0x41ad08), 8)
	vm.rng = _rng(m)
	for k in 16:
		vm.argbuf[k] = m.s16(MotionVM.g(0x424a58) + 2 * k)
	vm.clear_floor = false
	return vm


static func _captured(granges: Array, a10: int) -> bool:
	for r in granges:
		if a10 >= int(r[0]) and a10 < int(r[1]):
			return true
	return false


const IMAGE_BASE := 0x100000
const IMAGE_DATA := [0x380000, 0x430000]          # B03 .data / .rodata: char parameters, window tables, ...


var motions_dir := OS.get_environment("SC3_MOTIONS_DIR")   # work/dvd/assets/motions: the clips' root tracks (root motion)
var _libs := {}


## The AnimationLibrary of a motions glb outside the project (GLTFDocument, cached).
func _library(path: String) -> AnimationLibrary:
	if _libs.has(path):
		return _libs[path]
	var lib: AnimationLibrary = null
	var scene := FighterPose.load_glb(path)
	if scene:
		var ap := scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap:
			lib = ap.get_animation_library(&"")
		for n in [scene] + scene.find_children("*", "", true, false):
			var ex: Dictionary = n.get_meta("extras", {})
			if ex.has("sc3_clip_yaw"):
				_yaws[path] = ex.sc3_clip_yaw
			if ex.has("sc3_ik"):
				_iks[path] = ex.sc3_ik
		scene.free()
	_libs[path] = lib
	return lib


var _yaws := {}                           # motions glb path -> extras.sc3_clip_yaw
var _iks := {}                            # ... -> extras.sc3_ik (each clip's frames per stored frame)


func _common_base(m: EeMem) -> int:
	for i in m.bases.size():
		var d := m.datas[i]
		if d.size() > 0x100 and d.decode_u32(0) == 10 and d.decode_u32(4) == 0x80 and d.slice(0x80, 0x84).get_string_from_ascii() == "KH11":
			return m.bases[i]
	return 0


func _common_offset(a5: String, files: Dictionary) -> int:
	if not files.has("common"):
		files["common"] = FileAccess.get_file_as_bytes("%s/0000.bin" % a5)
	return (files["common"] as PackedByteArray).decode_u32(8)


static func _unz(s: String) -> PackedByteArray:
	var z := Marshalls.base64_to_raw(s)
	return z.decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)


## The drawn view of captured frame `fr` for the next step (MotionVM.view: tools/motion_capture.py's `view`, the current matrix
## first); captures without it (before 2026-12-23) keep the one before: the stick then turns a launched body about the world's axes.
static func _take_view(vm: MotionVM, fr: Dictionary) -> void:
	if not fr.has("view"):
		return
	var b := _unz(fr.view)
	var row := func(i: int) -> Vector3: return Vector3(b.decode_float(16 * i), b.decode_float(16 * i + 4), b.decode_float(16 * i + 8))
	vm.view = Transform3D(Basis(row.call(0), row.call(1), row.call(2)), row.call(3))
	vm.camera_eye = vm.view.affine_inverse().origin      # the look's (value 7 / 8 = 2, the match-end window); a shake apart


## The generators' states from the captured globals (remake/engine/game_rng.gd: taus88 0x3db690, MRG 0x3db6a0, MT 0x522618
## with its index 0x3db670).
func _rng(m: EeMem) -> GameRng:
	var r := GameRng.new()
	if not m.has(MotionVM.g(0x3db690), 0x30):
		return r
	r.taus = PackedInt64Array([m.u32(MotionVM.g(0x3db690)), m.u32(MotionVM.g(0x3db694)), m.u32(MotionVM.g(0x3db698))])
	r.mrg = PackedInt64Array()
	for k in 6:
		r.mrg.append(m.u32(MotionVM.g(0x3db6a0) + 4 * k))
	if m.has(MotionVM.g(0x522618), 624 * 4):
		r.mt = PackedInt64Array()
		for k in 624:
			r.mt.append(m.u32(MotionVM.g(0x522618) + 4 * k))
		r.mti = m.s32(MotionVM.g(0x3db670))
	return r


## The frame's inputs: flag 0x1e (the fighters take input) and the floor heights frame k + 1's queries cached (+0x4018); the
## raw pad words frame k ends with are what frame k + 1 decodes (the AI writes them after the motion step).
## The matrix arrays (the captured first 8 slots) and their index +0xb90 of fighter `f` after its pose of the next frame:
## the pose evaluator runs in the fighter's own task, so the other fighter's look (FUN_001e50b8) reads them.
## The pose root yaw +0x16f0 / +0x16f4 (pose object +0x570, outside the captured ranges) and the evaluator's globals: our
## previous step's when it was the frame before, else evaluated from the captured layers (FUN_001c5f00 ran in the last pose step).
var yaw_carry := []


func _root_yaws(vm: MotionVM, set_id: int, counter: int) -> void:
	if yaw_carry.size() == 7 and yaw_carry[0] == set_id and yaw_carry[1] == counter:
		vm.pose_yaws = yaw_carry[2]
		vm.m.wf(MotionVM.P1 + 0x16f0, yaw_carry[3])
		vm.m.wf(MotionVM.P1 + 0x16f4, yaw_carry[4])
		vm.m.wf(MotionVM.P2 + 0x16f0, yaw_carry[5])
		vm.m.wf(MotionVM.P2 + 0x16f4, yaw_carry[6])
	else:
		vm.pose_yaw(MotionVM.P1)
		vm.pose_yaw(MotionVM.P2)


## Tira's mood clock +0x1e130 (FUN_001e7b20, MotionVM.tira_mood), outside the captured ranges: our previous step's, moved on
## by the frames a gap skipped, within a set and a round (the counter rising); else past the hold (MOOD_HOLD + 1), as the fight
## starts long after the spawn and nothing but the switch itself resets the clock.  Regression: the clock read 0 from the
## captured region on every frame, so the check never let the switch fire and listed each of the game's switches as off.
var mood_carry := []


func _mood_clocks(vm: MotionVM, franges: Array, set_id: int, counter: int) -> void:
	if _in_ranges(franges, MotionVM.F_MOOD_CLOCK):
		return
	var known: bool = mood_carry.size() == 4 and int(mood_carry[0]) == set_id and int(mood_carry[1]) <= counter
	for k in 2:
		var t: int = int(mood_carry[2 + k]) + counter - int(mood_carry[1]) if known else MotionVM.MOOD_HOLD + 1
		vm.m.w32([MotionVM.P1, MotionVM.P2][k] + MotionVM.F_MOOD_CLOCK, t)


func _posed(vm: MotionVM, nxt: MotionVM, f: int) -> void:
	vm.m.w32(f + 0xb90, nxt.m.u32(f + 0xb90))
	for k in 3:
		var a := f + MotionVM.MATRIX_ARRAYS + 0x4000 * k
		for i in range(0, 0x200, 4):
			vm.m.w32(a + i, nxt.m.u32(a + i))
	var posed: Array = posed_arrays.get([cur_set, step_round, step_counter], [])
	if not posed.is_empty():
		var k := int(f == MotionVM.P2)
		_put_posed(vm, f, posed[k], _pos(vm, f) - (posed[2 + k] as Vector3))


func _inject(vm: MotionVM, nxt: MotionVM) -> void:
	for f in [MotionVM.P1, MotionVM.P2]:
		active[f] = nxt.m.u8(f + MotionVM.F_FLAGS + 0x1e) != 0
		for a in range(0x4018, 0x4198, 4):
			vm.m.w32(f + a, nxt.m.u32(f + a))


var active := {}
## The battle scene's update (sc3_scene08_update_battle: the attack windows FUN_001b5ed0) runs before the task list (the fighters'
## 1ST tasks at priority 100 / 101, the world task 150, the 2ND tasks 200 / 201): the contact pass sees the windows of the
## previous channel frame (06-combat-logic.md 8.0).  SC3_MOTION_SCENE=after puts it after the tasks.
var scene_first := OS.get_environment("SC3_MOTION_SCENE") != "after"


## A step the motion system cannot reproduce on its own: the hit pass (2ND task) or the round logic changed the fighter
## (hit flags 0xe..0x14, the hit class +0x3a68, the combo count +0x3a5c, the round result +0x39d8, a throw +0x5239d8).
func _external(vm: MotionVM, nxt: MotionVM) -> String:
	for f in [MotionVM.P1, MotionVM.P2]:
		for i in range(0xe, 0x15):
			if vm.m.u8(f + MotionVM.F_FLAGS + i) != nxt.m.u8(f + MotionVM.F_FLAGS + i):
				return "hit flag 0x%x" % i
		for a in [0x3a68, 0x3a5c, 0x39d8]:
			if vm.m.s32(f + a) != nxt.m.s32(f + a):
				return "hit / round word 0x%x" % a
	if vm.gs32(0x5239d8) != 0 or nxt.gs32(0x5239d8) != 0:
		return "throw"
	return ""


var external := {}
var clean_step := true


func _count(key: String, bad: bool, what: String) -> void:
	if not stats.has(key):
		stats[key] = [0, 0, 0, 0]
	stats[key][1] += 1
	if clean_step:
		stats[key][3] += 1
		if bad:
			stats[key][2] += 1
	if bad:
		stats[key][0] += 1
		if shown < verbose and clean_step and (only == "" or key.contains(only)):
			shown += 1
			print("  ", cur_set, ":", what)


## A word bit for bit.
func _exact(vm: MotionVM, nxt: MotionVM, key: String, a: int, frame: int) -> void:
	_count(key, vm.m.u32(a) != nxt.m.u32(a), "%d %s: %08x vs game %08x" % [frame, key, vm.m.u32(a), nxt.m.u32(a)])


func _cmp(vm: MotionVM, nxt: MotionVM, key: String, a: int, size: int, is_float: bool, frame: int) -> void:
	var x: Variant
	var y: Variant
	if is_float:
		x = vm.m.f32(a)
		y = nxt.m.f32(a)
		_count(key, absf(float(x) - float(y)) > TOL and not (is_inf(float(x)) and is_inf(float(y))), "%d %s 0x%x: %s vs game %s" % [frame, key, a, x, y])
		if key.contains("position") and absf(float(x) - float(y)) > 0.001:
			_count(key + " > 1 mm", true, "%d %s 0x%x: %.5f vs game %.5f (d %.4f)" % [frame, key, a, x, y, float(x) - float(y)])
		return
	match size:
		2:
			x = vm.m.s16(a)
			y = nxt.m.s16(a)
		4:
			x = vm.m.s32(a)
			y = nxt.m.s32(a)
		8:
			x = vm.m.u64(a)
			y = nxt.m.u64(a)
		_:
			x = vm.m.u8(a)
			y = nxt.m.u8(a)
	_count(key, x != y, "%d %s 0x%x: %s vs game %s" % [frame, key, a, x, y])


## The fall that the game's generator drew for fighter `f`, put in the place of the port's own draw; whether it was another one.
static func _take_fall(vm: MotionVM, f: int, game: int) -> bool:
	var a := MotionVM.ch(f, 1) + NEXT_MOTION
	var mine := vm.m.u16(a)
	if mine == game or mini(mine, game) < DRAWN_FALLS[0] or maxi(mine, game) > DRAWN_FALLS[1]:
		return false
	vm.m.w16(a, game)
	return true


## StagePush.extents counts the frames since each end of a body last grew and lets it shrink after 40.  A stance that comes round again
## reaches its last end within a rounding error, so whether it grew hangs on the last bits of the pose: the game's own (0.24 um in
## set 4 of ai_exact6, its sums cut toward zero), or the port's (about 1 um, the bones in the engine's floats).  40 frames on, the end
## would be some millimetres off and a wall's push with it.  So on such a tie, the pose's end within EXTENT_TIE of the standing one, the game's
## word is taken: it grew or it did not.  Any other difference of the counts stays the port's.
## `_ends_before`: each side's ends of the pose about to be pushed, and the standing ends and counts, before the world step.
static func _ends_before(vm: MotionVM, floors: StagePush) -> Array:
	return [0, 1].map(func(side: int) -> Dictionary:
		return {reach = floors.reach([MotionVM.P1, MotionVM.P2][side]),
				ends = range(4).map(func(i: int) -> float: return vm.m.f32(MotionVM.g(StagePush.EXTENT_ENDS[i][0]) + 0x10 * side)),
				counts = range(4).map(func(i: int) -> int: return vm.m.s32(MotionVM.g(StagePush.EXTENT_COUNTS[i]) + 4 * side))})


## Returns how many ties the game settled the other way in frame `c`.
func _take_ties(vm: MotionVM, floors: StagePush, before: Array, by_counter: Dictionary, c: int, last: int, granges: Array) -> int:
	var n := 0
	for side in 2:
		for i in 4:
			var was: float = before[side].ends[i]
			var count: int = before[side].counts[i]
			var at := MotionVM.g(StagePush.EXTENT_COUNTS[i]) + 4 * side
			var grown := vm.m.s32(at) == 0
			if absf(before[side].reach[i] - was) >= EXTENT_TIE or not grown and vm.m.s32(at) != count + 1:      # (a turn sets no count)
				continue
			var theirs := _game_grew(vm, by_counter, c, last, granges, i, side)
			if theirs < 0 or (theirs == 1) == grown:
				continue
			vm.m.wf(MotionVM.g(StagePush.EXTENT_ENDS[i][0]) + 0x10 * side, was)
			vm.m.w32(at, count)
			floors.move_end(i, side, before[side].reach[i], theirs == 1)
			tie_most = maxf(tie_most, absf(before[side].reach[i] - was))
			n += 1
	return n


## Whether end `i` of `side` grew in the game's frame `c`: 1, 0, or -1 when no captured frame tells.  A frame lost or read late takes the
## next one's count, which reaches back to its last growth.
static func _game_grew(vm: MotionVM, by_counter: Dictionary, c: int, last: int, granges: Array, i: int, side: int) -> int:
	for t in range(c, last + 1):
		var fr: Dictionary = by_counter.get(t, {})
		if fr.is_empty():
			continue
		var g := _unz(fr.g)
		if t == c and _late_counts(vm, g, granges):
			continue
		var grew := t - _cap_u32(g, granges, StagePush.EXTENT_COUNTS[i] + 4 * side)
		return -1 if grew > c else int(grew == c)
	return -1


## Whether the globals were read a frame late: every count is one more than the port's, or 0.
static func _late_counts(vm: MotionVM, blob: PackedByteArray, granges: Array) -> bool:
	var more := 0
	for i in 4:
		for side in 2:
			var game := _cap_u32(blob, granges, StagePush.EXTENT_COUNTS[i] + 4 * side)
			if game != 0 and game != vm.m.u32(MotionVM.g(StagePush.EXTENT_COUNTS[i]) + 4 * side) + 1:
				return false
			more += int(game != 0)
	return more > 1


## The hit class of fighter `f` this frame (MotionVM.hit_class) where the game's generator drew one of its two rolls otherwise (they
## run anew every frame, and the generator's other callers shift it): the opponent's ability +0x24, which gives 6 for 1 / 10 with
## its pending event 6, and the own one's +0x28, which lowers a class above 1 to 1 with the pending event 7.  And the training's
## RANDOM GUARD draws 6 or no class for the dummy on every frame (Training.step, on the AI's generator).  The game's class
## `game` and the roll's event are put in; whether it was another one.  A class that the frame's contact has rewritten (0, 5)
## hides the roll.
static func _take_class(vm: MotionVM, f: int, game: int) -> bool:
	var m := vm.m
	var mine := m.s32(f + HIT_CLASS)
	if mine == game or mini(mine, game) < 1:
		return false
	if vm.gs16(HitReact.G_MODE_ID) == RoundFlow.MODE_TRAINING and f != vm.gs32(MotionVM.G_HUMAN) and (mine == 6) != (game == 6):
		m.w32(f + HIT_CLASS, game)
		return true
	var o := m.u32(f + MotionVM.F_OPP)
	for roll in [[o, 0x24, 6, func(c: int) -> bool: return c == 6, [1, 10]], [f, 0x28, 7, func(c: int) -> bool: return c == 1, []]]:
		var ab := m.u32(roll[0] + 0x26ec)
		var won: bool = roll[3].call(game)
		if won == bool(roll[3].call(mine)) or not m.has(ab + roll[1], 4) or m.f32(ab + roll[1]) <= 0.0 \
				or not roll[4].is_empty() and not (mine if won else game) in roll[4]:
			continue
		m.w32(f + HIT_CLASS, game)
		var at: int = roll[0] + WeaponEffects.BLOCK + WeaponEffects.PENDING
		m.w32(at, m.u32(at) & ~(1 << int(roll[2])) | int(won) << int(roll[2]))
		return true
	return false


## The first captured frame behind the lost frame `c`; empty when none follows.
static func _next_frame(by_counter: Dictionary, c: int, last: int) -> Dictionary:
	for at in range(c + 1, last + 1):
		if by_counter.has(at):
			return by_counter[at]
	return {}


## The class of the hit that side `k` took in the lost frames around `c` (its life fell between the captured ones), as the next
## captured frame records it (+0x3a68, HitLog's `cls`); 0 without one.
static func _lost_class(by_counter: Dictionary, c: int, k: int, franges: Array) -> int:
	var ends := []
	for way: int in [-1, 1]:
		var at := c
		while not by_counter.has(at):
			at += way
			if absi(at - c) > LOST_AT_MOST:
				return 0
		ends.append(_unz(by_counter[at]["p%d" % (k + 1)]))
	if _cap_f32(ends[1], franges, 0x3a0c) >= _cap_f32(ends[0], franges, 0x3a0c):
		return 0
	return _cap_u32(ends[1], franges, 0x3a68)


func _compare(vm: MotionVM, nxt: MotionVM, frame: int) -> void:
	for f in [MotionVM.P1, MotionVM.P2]:
		falls_drawn += int(_take_fall(vm, f, nxt.m.u16(MotionVM.ch(f, 1) + NEXT_MOTION)))
	for u in vm.unknown:
		vm_unknown[u] = vm_unknown.get(u, 0) + vm.unknown[u]
	for fi in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][fi]
		var tag := "P%d " % (fi + 1)
		for c in 2:
			for e in FIELDS.channel:
				_cmp(vm, nxt, tag + "channel %d +0x%x" % [c, e[0]], MotionVM.ch(f, c) + e[0], e[1], e[0] in FLOATS, frame)
			for q in 16:
				_cmp(vm, nxt, tag + "event queue", MotionVM.ch(f, c) + 0x19c + 0x24 * q, 2, false, frame)
		for p in MotionVM.PLAYERS:
			for e in FIELDS.player:
				_cmp(vm, nxt, tag + "player +0x%x" % e[0], f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + e[0], e[1], e[0] in FLOATS, frame)
			for e in FIELDS.layer:
				_cmp(vm, nxt, tag + "layer +0x%x" % e[0], f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * p + e[0], e[1], e[0] in FLOATS, frame)
			for s in 31:
				_cmp(vm, nxt, tag + "layer weights", f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * p + 0x18 + 4 * s, 4, true, frame)
		for i in MotionVM.FLAGS:
			_cmp(vm, nxt, tag + "flag 0x%x" % i, f + MotionVM.F_FLAGS + i, 1, false, frame)
		for i in 0x2d:
			_cmp(vm, nxt, tag + "value 0x%x" % i, f + MotionVM.F_VALUES + 2 * i, 2, false, frame)
		for i in 0x100:
			_cmp(vm, nxt, tag + "registers", MotionVM.g(MotionVM.G_REGS) + fi * 0x200 + 2 * i, 2, false, frame)
		for a in [0x4470, 0x4474, 0x4478, 0x4480, 0x4484, 0x4488]:
			_cmp(vm, nxt, tag + "velocity 0x%x" % a, f + a, 4, true, frame)
		if world_poses != "":
			for p in MotionVM.PLAYERS:                                 # the layers' weights, ramps and yaw offsets, bit for bit
				for o in [0x18, 0x1c, 0x94, 0x98, 0x9c]:
					_exact(vm, nxt, tag + "exact layer +0x%x" % o, f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * p + o, frame)
			for o in [0x4470, 0x4474, 0x4478, 0x4480, 0x4484, 0x4488]:   # the speeds of the hits and the scripts
				_exact(vm, nxt, tag + "exact 0x%x" % o, f + o, frame)
			# the root slot's motion (RootKeys) and its eased average; the body push moves by the pose's arrays, which the port
			# poses in the engine's floats, so the frames it ran on count apart
			var pushed := vm.m.f32(f + 0x4390) != 0.0 or vm.m.f32(f + 0x4394) != 0.0
			for o in [0x4420, 0x4428, 0x44a0, 0x44a8]:
				_exact(vm, nxt, tag + ("pushed 0x%x" if pushed else "exact 0x%x") % o, f + o, frame)
			for a in [0x43d4, 0x439c, 0x3b30, 0x3b34, 0x3b38]:         # bit for bit: MotionVM.relation / turn in the EE's arithmetic
				_exact(vm, nxt, tag + "exact 0x%x" % a, f + a, frame)
		for a in [0x43d4, 0x3b30, 0x3b34, 0x432c]:
			_cmp(vm, nxt, tag + "facing / tracking 0x%x" % a, f + a, 4, true, frame)
		_cmp(vm, nxt, tag + "hit side 0x3b4c", f + 0x3b4c, 4, false, frame)   # FUN_001d92c0
		for a in [0x3b68, 0x3b6c]:
			_cmp(vm, nxt, tag + "attack class 0x%x" % a, f + a, 4, false, frame)
		for a in [0x4420, 0x4428]:
			_cmp(vm, nxt, tag + "position 0x%x" % a, f + a, 4, true, frame)
		_cmp(vm, nxt, tag + "hit class 0x3a64", f + 0x3a64, 4, false, frame)   # FUN_001daac0 in the 1ST task
		for a in [0x26bc, 0x26c8, 0x26cc, 0x3a84]:                           # BEGIN_STUN and the stun gauge (FUN_001e8428)
			_cmp(vm, nxt, tag + "stun 0x%x" % a, f + a, 4, true, frame)
		_cmp(vm, nxt, tag + "anchor 0x20a4", f + 0x20a4, 4, false, frame)    # ANCHOR_POSE's pointer and, in the step that sets it,
		if anchor_before[fi] == 0 and nxt.m.u32(f + 0x20a4) == f + 0x43e0:   # its matrix (the game rewrites +0x43e0 afterwards)
			for k in 16:
				_cmp(vm, nxt, tag + "anchor matrix", f + 0x43e0 + 4 * k, 4, true, frame)
		if world_on:
			_cmp(vm, nxt, tag + "attack record 0x3b50", f + 0x3b50, 4, false, frame)   # FUN_001dccb0's copy of the opponent's
			for a in [0x4424, 0x4354, 0x1ff4, 0x25fc, 0x4380]:     # the ground pass (FUN_001de698)
				_cmp(vm, nxt, tag + "ground 0x%x" % a, f + a, 4, true, frame)
			for a in [WorldStep.OWNER + WorldStep.O_MASS, MotionVM.F_BLEND + 4]:   # the mass (FUN_001e6370)
				_cmp(vm, nxt, tag + "mass 0x%x" % a, f + a, 4, true, frame)
			for k in HitTest.LAYERS:                              # the hit masks (FUN_001b8d80); 24+ the reach spheres
				_cmp(vm, nxt, tag + ("hit mask" if k < 24 else "hit mask 24+"), f + WorldStep.OWNER + 8 * k, 8, false, frame)
			_cmp(vm, nxt, tag + "contact result 0x3ac8", f + 0x3ac8, 4, false, frame)   # sc3_hit_resolve_contacts
			if react_on:                                     # the 2ND task's hit reaction
				for a2 in [0x3acc, 0x3ad0, 0x3a58, 0x3a5c]:
					_cmp(vm, nxt, tag + "reaction 0x%x" % a2, f + a2, 4, false, frame)
				for a2 in [0x3a20, 0x3a24, 0x3a70, 0x3a48, 0x3a0c]:
					_cmp(vm, nxt, tag + "reaction 0x%x" % a2, f + a2, 4, true, frame)
				for a2 in [0x43a8, 0x43aa]:                  # the 2ND task's tail: the body classes, the lean, the life bar
					_cmp(vm, nxt, tag + "2nd tail 0x%x" % a2, f + a2, 2, false, frame)
				for a2 in [0x43ac, 0x43b0, 0x4364, 0x2010, 0x2014, 0x3a18]:
					_cmp(vm, nxt, tag + "2nd tail 0x%x" % a2, f + a2, 4, true, frame)
				_cmp(vm, nxt, tag + "2nd tail flag history", f + 0x23c6, 8, false, frame)
				for a2 in [WeaponEffects.EVENTS, WeaponEffects.PENDING]:
					_cmp(vm, nxt, tag + "ability events", f + WeaponEffects.BLOCK + a2, 4, false, frame)
			if stats_on:
				for o in range(BattleStats.BASE, BattleStats.END, 4):
					var rel := o - BattleStats.RECORDS
					var word := "+0x%x" % o if o < BattleStats.RECORDS else "record +0x%x" % (rel % BattleStats.RECORD_SIZE)
					_cmp(vm, nxt, tag + "statistics " + word, f + o, 4, false, frame)
			_cmp(vm, nxt, tag + "throw contact 0x3b78", f + 0x3b78, 4, false, frame)
			_cmp(vm, nxt, tag + "contact flags 0x3a56", f + 0x3a56, 2, false, frame)
			for i in 24:
				_cmp(vm, nxt, tag + "contact codes", f + 0x3bc4 + i, 1, false, frame)
		for a in [0x3ae0, 0x3ae8, 0x3af0, 0x3af4, 0x3af8]:            # the knockback (FUN_001e7188)
			_exact(vm, nxt, tag + "knockback 0x%x" % a, f + a, frame)
		for a in [0x3ad8, 0x3adc, 0x3ac0]:
			_cmp(vm, nxt, tag + "knockback 0x%x" % a, f + a, 4, false, frame)
		_cmp(vm, nxt, tag + "voice tension (channel 6)", f + MotionVM.F_BLEND + 4 * MotionVM.CH_VOICE, 4, false, frame)   # FUN_001e7b20, bit for bit
		for a in [0x44f0, 0x44f4, 0x44f8, 0x44c0, 0x44c4, 0x44c8]:     # the look targets (FUN_001e50b8)
			_cmp(vm, nxt, tag + "look target 0x%x" % a, f + a, 4, true, frame)
		for k in 0x78 * 3:                         # the ones the scripts asked (others the AI / hit pass evaluate)
			if vm.m.u8(f + 0x2744 + k) != 0xff:
				_cmp(vm, nxt, tag + "input matches", f + 0x2744 + k, 1, false, frame)


## ================================================================================================ the free-running bout

var free_set := OS.get_environment("SC3_FREE")           # SC3_FREE=<set>: run that bout set free from its first frame
var free_frames := OS.get_environment("SC3_FREE_FRAMES").to_int()   # at most this many frames (0: the whole set)
var free_trace := OS.get_environment("SC3_FREE_TRACE").to_int()     # print both fighters' state for this many frames
var free_ai := OS.get_environment("SC3_FREE_AI") == "1"   # SC3_FREE_AI=1: the computer players ported too (see _free_ai)
## SC3_FREE_FROM=intro starts the run at the round intro; SC3_FREE_FROM=<n> at the fight phase's first frame whose phase time
## is n or more (a late stretch of a long bout, e.g. a time up: timeup_taps1.json from 2320), its own floors (FREE_FROM_FLOORS)
var free_from := OS.get_environment("SC3_FREE_FROM")
## SC3_FREE_FACE=1 steps the face controllers too and fails on a frame whose expression slot (+0x4634) is not the game's: the
## scripts' expressions (command 1003) and the states' (without 1003 motion_pads4.json sets 1 and 2 part).
## SC3_FREE_SYNC=1 puts both fighters' places and the stage push's state back on the game's after every compared frame, so each
## frame's difference is one step's own and none gathers; the run fails when one is above SYNC_MOST (metres).  A frame behind lost
## ones is not counted: its difference gathered over several steps.
var free_sync := OS.get_environment("SC3_FREE_SYNC") == "1"
const SYNC_MOST := 1.5e-5
## Frames where the pose's rounding decides whether a point touches a wall, by capture and set (docs/08 5.1): 2 um of a
## fighter's place (stats_pads1: of the ankle) turn each of them; ai_training3's 1602 is a 25 um step that 2 um move by 9.
const SYNC_KNOWN := {"stats_pads1.json": {1: [620]}, "shake_slams1.json": {2: [496]}, "ai_training3.json": {4: [1602]},
		"ai_standard2.json": {1: [760, 1329, 1447, 1575, 2360]}}
const PLACE_WORDS := [0x4420, 0x4424, 0x4428, 0x4450, 0x4454, 0x4458, 0x4460, 0x4464, 0x4468]
const PUSH_STATE := Vector2i(0x425be0, 0x426a60)                # the stage push's state (A10 addresses, as in the captures)

## The computer players of a free run on a capture of tools/motion_capture.py --exact: each AI step starts from the generators'
## states and the VSync counter the game's own step of that tick started from (`rng1` / `rng2`), since sc3_frame's idle wait draws
## the generators between two ticks as often as the frame's spare time lets it (docs/03 4.1 "Between frames").  In a capture without
## those snapshots a tick's first AI step starts from the states of the frame before (`shared`), moved on by the draws the wait made
## behind that read (`drawn`, AI_DRAWN), and the second goes on from the first's.
class ExactAi extends Ai:
	var snaps := {}                           # counter -> [EeMem or null, EeMem or null]
	var shared := false                       # one snapshot a tick, for both sides
	var drawn := {}                           # counter -> [P1's, P2's] {generator: draws} before that side's step
	var tick := 0                             # the tick the bout runs
	var used := 0
	var missing := []                         # [tick, side] of the steps without a snapshot


	func _init(machine: MotionVM) -> void:
		super(machine)


	func control(f: int) -> void:
		var side := m.s8(f + AiBrain.F_SIDE)
		if side < 2 and not humans[side]:
			var snap: EeMem = snaps.get(tick, [null, null])[side]
			if snap != null:
				used += 1
				vm.rng.read_state(snap)
				m.w32(MotionVM.g(AiVm.VSYNC), snap.u32(MotionVM.g(AiVm.VSYNC)))
			elif not (shared and snaps.has(tick)):
				missing.append([tick, side])
			var more: Dictionary = drawn.get(tick, [{}, {}])[side]
			for g: String in more:
				for n in int(more[g]):
					vm.rng.call(g)
		super(f)


## counter -> [P1's, P2's] [held, pressed] pad words (+0x22d8, +0x22dc) of the ticks no read settled in, as their first task read them
## (`lost` of --exact captures since `ai_exact6`; a side without a record holds null).
static func _lost_pads(frames: Array) -> Dictionary:
	var out := {}
	for fr in frames:
		for t: String in fr.get("lost", {}):
			var row: Dictionary = fr.lost[t]
			out[int(t)] = ["pad1", "pad2"].map(func(key: String) -> Variant:
				if not row.has(key):
					return null
				var words: PackedByteArray = str(row[key]).hex_decode()
				return [words.decode_u32(0), words.decode_u32(4)])
	return out


## The snapshots of a stretch of frames, those of the ticks no read settled in too (`lost`), as ExactAi.snaps.
static func _snapshots(frames: Array, ranges: Array) -> Dictionary:
	var out := {}
	for fr in frames:
		var rows: Dictionary = (fr.get("lost", {}) as Dictionary).duplicate()
		rows[str(int(fr.counter))] = fr
		for t: String in rows:
			var pair := [null, null]
			for k in 2:
				if not rows[t].has("rng%d" % (k + 1)):
					continue
				var words := _unz(rows[t]["rng%d" % (k + 1)])
				var sm := EeMem.new()
				var at := 0
				for r in ranges:
					var n := int(r[1]) - int(r[0])
					sm.add(int(r[0]), words.slice(at, at + n))
					at += n
				pair[k] = sm
			out[int(t)] = pair
	return out


## The same for a capture without the snapshots: tick c's first step of the port's sides (`humans`: not theirs) from the states the read
## of frame c - 1 found, on the VSync counter that frame c's pad stamp tells.  Without a stamp the read tells it but for one, as it
## came before or after the next VSync: then the counter keeps its lead on the frame counter from the last stamp (the stage push takes
## its turns by the counter, StagePush.FRAME: one off moved both fighters 5.8 mm at a wall, ai_attract4 set 0, frame 970).  A lost
## tick and the one behind it have none.
func _frame_states(frames: Array, cap: Dictionary, humans: Array) -> Dictionary:
	var out := {}
	var stamp := AiBrain.SIDES - int(cap.data_shift)
	var lead := -1
	for i in range(1, frames.size()):
		var tick := int(frames[i - 1].counter) + 1
		if int(frames[i].counter) != tick:
			continue
		var words := _unz(frames[i - 1].g)
		var sm := EeMem.new()
		var at := 0
		for r in cap.global_ranges:
			var n := int(r[1]) - int(r[0])
			sm.add(int(r[0]) + int(cap.data_shift), words.slice(at, at + n))
			at += n
		var read := _cap_global(frames[i], cap.global_ranges, AiVm.VSYNC)
		var vsync := read if lead >= 0 and tick + lead == read else read - 1
		for k in 2:
			var a := stamp + k * (AiBrain.SIDE_SIZE + 4)
			var now := _cap_global(frames[i], cap.global_ranges, a)
			if now != _cap_global(frames[i - 1], cap.global_ranges, a):
				vsync = now
				lead = now - tick
				break
		sm.w32(MotionVM.g(AiVm.VSYNC), vsync)
		out[tick] = [sm, null] if not humans[0] else [null, sm]
	return out


## capture file -> set -> [AI pads, positions within 1 cm, motion ids, the hit log]: the frames an SC3_FREE_AI run follows from
## the frame after the fight's first tick.  On the captures of --exact (2026-12-23) both computer players' bouts follow the game
## to their ends: every pad, every action, every hit.  ai_exact6 holds all six CPU modes of the training, ai_exact3 four of them (its
## sets 0 and 4 lost ticks that its stub did not keep: a longer gap than its ring, a player's press).  Set 4 of ai_exact6, 1333 ticks of
## RANDOM GUARD, follows to its end (the ties of _take_ties as the game settled them).  A capture without the snapshots, ai_attract4,
## follows as well once each tick starts from the states read a frame before (ExactAi's `shared`) and the idle wait's few further
## draws that a step needs are known (AI_DRAWN); from the port's own generators its bouts left the game after 6 .. 34 frames, as the
## port cannot know how often the wait drew.  docs/08 5.1, phase 6.
const FREE_AI_FLOORS := {"ai_attract4.json": {0: AI_WHOLE, 5: AI_WHOLE, 9: AI_WHOLE},      # AI_DRAWN
		"ai_exact2.json": {3: AI_WHOLE},      # two rounds of a Standard run: SC3_FREE_ROUND=2 (or none) and 5
		"ai_exact3.json": {1: AI_WHOLE, 2: AI_WHOLE, 3: AI_WHOLE, 5: AI_WHOLE},     # the training's CPU modes, both dummies among them
		"ai_exact4.json": {4: AI_WHOLE, 9: AI_WHOLE, 13: AI_WHOLE},                 # the attract
		"ai_exact6.json": {0: AI_WHOLE, 1: AI_WHOLE, 2: AI_WHOLE, 3: AI_WHOLE, 4: AI_WHOLE, 5: AI_WHOLE}}
## The draws sc3_frame's idle wait made behind a frame's read in a capture without the generators' snapshots: capture file -> set ->
## tick -> [before P1's step, before P2's] {generator: draws}.  Fitted to the game's words: each is one number that gives the game's step,
## not the only one.  test_ai_vm.gd finds them step by step (SC3_AI_DRAWS=1 on the whole capture: its DRAWN_KNOWN counts the
## file's frames, set 9's 642 and 1341 among them), but for set 0's 166: that frame was read inside P1's step, and its one TT800 draw was
## found by free runs (of 1 .. 6, 12, 17, 22 and 27 draws all but 27 give the game's pad).
const AI_DRAWN := {"ai_attract4.json": {
		0: {166: [{tt_int = 1}, {}], 201: [{tt_int = 2}, {}], 205: [{}, {tt_int = 22}], 217: [{}, {tt_int = 1}], 219: [{}, {tt_int = 3}],
				250: [{}, {pm_int = 1}], 252: [{}, {tt_int = 27}], 253: [{tt_int = 6}, {}], 316: [{}, {tt_int = 1}],
				338: [{}, {mt_int = 230, pm_int = 2}], 339: [{}, {tt_int = 22}], 359: [{}, {mt_int = 6}], 385: [{taus_int = 1}, {}],
				534: [{}, {tt_int = 27}], 582: [{tt_int = 22}, {}], 596: [{tt_int = 2}, {}], 598: [{tt_int = 17}, {}],
				614: [{tt_int = 3}, {}], 801: [{tt_int = 22}, {}], 864: [{tt_int = 6}, {}], 943: [{tt_int = 22}, {}],
				969: [{tt_int = 22}, {}], 972: [{tt_int = 17}, {}], 1052: [{pm_int = 2}, {}]},
		5: {189: [{tt_int = 1}, {}], 273: [{}, {taus_int = 4}], 319: [{}, {tt_int = 2}], 333: [{taus_int = 1}, {}],
				427: [{}, {tt_int = 5}], 516: [{tt_int = 2}, {}], 607: [{tt_int = 22}, {}], 613: [{tt_int = 22}, {}],
				619: [{tt_int = 22}, {}], 680: [{tt_int = 17}, {}], 683: [{}, {tt_int = 27}], 776: [{}, {mt_int = 3}],
				811: [{}, {tt_int = 1}], 908: [{}, {tt_int = 22}], 911: [{rand = 3}, {}], 1184: [{tt_int = 6}, {}],
				1185: [{tt_int = 17}, {}], 1223: [{tt_int = 17}, {}], 1348: [{}, {tt_int = 3}], 1349: [{}, {taus_int = 1}],
				1494: [{tt_int = 17}, {}], 1495: [{tt_int = 1}, {}]},
		9: {187: [{tt_int = 12}, {}], 206: [{}, {tt_int = 4}], 226: [{}, {tt_int = 12}], 246: [{}, {tt_int = 17}],
				289: [{tt_int = 5}, {}], 332: [{}, {tt_int = 32}], 343: [{}, {tt_int = 13}], 465: [{}, {tt_int = 12}],
				485: [{pm_int = 2}, {}], 490: [{tt_int = 17}, {}], 508: [{tt_int = 3}, {}], 509: [{tt_int = 17}, {}],
				510: [{tt_int = 2}, {}], 511: [{tt_int = 4}, {}], 512: [{tt_int = 4}, {}], 514: [{taus_int = 2}, {}],
				642: [{}, {tt_int = 649, taus_int = 1}], 669: [{tt_int = 2}, {}], 687: [{}, {tt_int = 22}], 717: [{tt_int = 6}, {}],
				757: [{tt_int = 6}, {}], 813: [{tt_int = 17}, {}], 872: [{}, {pm_int = 2}], 967: [{tt_int = 22}, {}],
				987: [{pm_int = 2}, {}], 1039: [{}, {pm_int = 11}], 1043: [{}, {tt_int = 6}], 1128: [{tt_int = 1}, {}],
				1277: [{}, {pm_int = 2}], 1309: [{}, {taus_int = 4}], 1341: [{}, {pm_int = 1484, tt_int = 16}], 1370: [{}, {tt_int = 22}],
				1404: [{}, {tt_int = 22}], 1415: [{}, {tt_int = 17}], 1470: [{}, {tt_int = 3}]}}}
const EXTENT_TIE := 5e-6                   # m: the pose's end this near the standing one is a tie (_take_ties): the pose's float error
## The frames a capture's sets follow the game from their fight phase (2026-11-01): capture file -> set -> [positions within
## 1 cm, motion ids, the hit log]; the hit log differs first after the positions in all four.  Stage D1: set 15's motion ids
## 248 -> 569 (the layer yaw +0x9c of pose_yaw), the hit logs of sets 10 / 23 90 -> 167 and 128 -> 176 (the hit counters' reset).
## Set 15's position floor fell 98 -> 97 with the layer yaw store, but it is the 1 cm threshold, not a regression (2026-11-02):
## the same ankle push of frame 253 (docs/08 5.1) leaves P2 9.9 mm off without the store and 10.1 mm with it.
## Raised to the runs of 2026-12-11, which had left them behind: set 15's positions 97 -> 735 and its motion ids 569 -> 910 (the
## whole run: none differs), set 23's positions 79 -> 180 (the pose blend at the leg pass's end, docs/README.md) and its hit log
## 176 -> 259.
const ENDLESS := -1                       # a floor: no difference in the whole run
const WHOLE := [ENDLESS, ENDLESS, ENDLESS]
const AI_WHOLE := [ENDLESS, ENDLESS, ENDLESS, ENDLESS]
var free_face := OS.get_environment("SC3_FREE_FACE") == "1"   # the free run steps both face controllers too (FaceCtl)
const FACE_SLOT := 0x4634                  # FaceCtl's layer 0 selector slot (commands 1003, the state's expression)
const LOST_AT_MOST := 60                   # frames lost in a row at most
const DAMAGE_WORDS := [0x3a0c, 0x3a20, 0x3a24, 0x3a28, 0x3a2c, 0x3a30, 0x3a70]   # the life, the pool's words, the ratio
const FREE_FLOORS := {"motion_world2.json": {15: [735, 910, 159], 5: [205, 202, 249], 10: [82, 693, 167]},
		"motion_world4.json": {23: [180, 456, 259]},
		# 2026-12-23: all four bouts follow the game to their ends (the pads of the lost frames out of the input history)
		"shake_slams1.json": {0: WHOLE, 1: WHOLE, 2: WHOLE, 3: WHOLE},
		# guard, counter_trade, impacts, throws, juggle_down, ring_out, wall of tools/pad_scenarios.json, to their ends too: the
		# clocks on the EE's FPU (set 1: 38 frames before), the layer's own yaw +0x9c (set 3: 740)
		"motion_pads4.json": {0: WHOLE, 1: WHOLE, 2: WHOLE, 3: WHOLE, 4: WHOLE, 5: WHOLE, 6: WHOLE},
		# maxi_ivy, ivy_maxi, nt_throws_ivy, ivy_throws_nt, kilik_wins, mina_wins: the hand chains under a launched body's pose, its
		# damping, spin and tilt (set 1: from frames 1220 / 1262 / 1273 on)
		"motion_joints8.json": {0: WHOLE, 1: WHOLE, 2: WHOLE, 3: WHOLE, 4: WHOLE, 9: WHOLE},
		# nt_forced (SC3_FREE_ROUND=1: the fight after Night Terror's return), rock_astaroth_timeup, timeup_dash_repeat
		"motion_rounds1.json": {0: WHOLE, 1: WHOLE, 6: WHOLE},
		# the computer players' bouts (--ai): three of the attract, the training's six CPU modes, both rounds of a Standard battle
		# (SC3_FREE_ROUND=4: the second)
		"ai_attract4.json": {0: WHOLE, 5: WHOLE, 9: WHOLE},
		"ai_training3.json": {0: WHOLE, 1: WHOLE, 2: WHOLE, 3: WHOLE, 4: WHOLE, 5: WHOLE},
		"ai_standard2.json": {1: WHOLE},
		# impacts, wall_hit, juggle_down, counter_trade, throws with the statistics: set 1 falls over the edge, command 57's speed
		# along the floor (8 cm off before)
		"stats_pads1.json": {0: WHOLE, 1: WHOLE, 2: WHOLE, 3: WHOLE, 4: WHOLE},
		# slam_front, slam_back, guard_along (set 2, auto_break: FREE_FROM_FLOORS), just_impact and combo_restart
		"stats_slams1.json": {0: WHOLE, 1: WHOLE, 3: WHOLE}, "stats_just1.json": {0: WHOLE},
		"stats_restart1.json": {0: WHOLE},
		# the weapon tips in a wall and in the grass, and the guard impacts 0xc / 0x12 of the stances (Raphael, Nightmare)
		"tip_wall.json": {0: WHOLE}, "tip_staff.json": {0: WHOLE}, "tip_grass.json": {0: WHOLE}, "guard_impact.json": {0: WHOLE},
		# lava_fall: a kick at the edge of 0310's lava that leaves P1 in the ring, then P2's fall in the AI's play; 2 .. 4 to the
		# script's end (fight frame 320), behind which these takes lost a pad press and two falls' draws; 5 and 6, taken with
		# --exact on an idle machine, to their ends (stage-geometry.md 3.3)
		"lava_kick1.json": {0: WHOLE}, "lava_kick2.json": {0: [308, 308, 308]}, "lava_kick3.json": {0: [320, 320, 320]},
		"lava_kick4.json": {0: [319, 319, 319]}, "lava_kick5.json": {0: WHOLE}, "lava_kick6.json": {0: WHOLE}}
## capture file -> set -> [SC3_FREE_FROM, positions within 1 cm, motion ids, the hit log]: a late stretch run from that phase time
## (2026-12-11).  timeup_taps1.json (tools/pad_scenarios.json `timeup_dash_repeat`): P1 taps a dash into the time up; the motion
## ids follow the game through the whole round-end hold to phase 5's start (261 frames, where the run ends), the positions part
## at 51 with the dashes' push; without RoundFlow.input_clear the port dashed again at frame 85 (docs/07 6.6).
## stats_slams1.json set 2 (auto_break): from the frame after the scenario's poke into the ability block, to its end.
const FREE_FROM_FLOORS := {"timeup_taps1.json": {0: [2320, 50, 260, 0]}, "stats_slams1.json": {2: [4] + WHOLE}}


## SC3_WORLD_POSES=<sets, comma-separated>, with SC3_WORLD=1: the one-step check with the world step's true input.  The captured
## arrays are those the leg pass and the pose blend left at the frame's end, moved back by the push; the game's world step reads
## them before either.  So the sets run free first (equal to the game to their ends: FREE_FLOORS), each frame's arrays are kept as
## the poses wrote them, and the one-step check of these sets pushes the fighters apart on them.
## What stays off then, by capture file, the "exact" words bit for bit.  shake_slams1.json: P1's frame 741 of set 3 was read a frame
## late (its position and array index are frame 742's already): two steps, one of them with the bearing words; 758's arrays were read
## two ticks late (frame 759 is missing, array 0 holds frame 760's pose), so its average move is off; on four
## frames (0x4474) the foot stands within a float's error of the floor and the pose decides whether the fighter falls.
## stats_pads1.json: frame 1 of set 1, the round's reset.  The averages 0x44a0 / 0x44a8 are off beside them in the steps under the
## pose blend, which this check runs without (their arrays before it are not captured).  The frames of a body push count apart ("pushed"): it moves by the pose's arrays, some 0.1 um off
## (Godot's floats against the VU's), and on two of them (1:620, 2:980) that decides whether a point touches the wall, 1 mm.
const EXACT_WORDS := ["layer +0x18", "layer +0x1c", "layer +0x94", "layer +0x98", "layer +0x9c", "0x4470", "0x4474", "0x4478", "0x4480",
		"0x4484", "0x4488", "0x4420", "0x4428", "0x44a0", "0x44a8", "0x43d4", "0x439c", "0x3b30", "0x3b34", "0x3b38"]
const POSED_OFF := {
	"shake_slams1.json": {"position 0x4420 > 1 mm": 2, "position 0x4428 > 1 mm": 2, "flag 0xb": 0, "flag 0x2e": 0, "flag 0x7": 0,
		"exact 0x43d4": 1, "exact 0x439c": 1, "exact 0x3b30": 1, "exact 0x3b34": 1, "exact 0x3b38": 1, "exact 0x4420": 2,
		"exact 0x4428": 2, "exact 0x4474": 2, "exact 0x44a0": 19, "exact 0x44a8": 3, "exact layer +0x98": 2},
	"stats_pads1.json": {"exact 0x3b34": 1, "exact 0x3b38": 1, "exact 0x4420": 1, "exact 0x4428": 1, "exact 0x4474": 2, "exact 0x44a0": 33,
		"exact 0x44a8": 21}}
var late_pads := 0
var world_poses := OS.get_environment("SC3_WORLD_POSES")
var posed_arrays := {}                    # [set, restarts of its frame counter before the step, counter] -> [P1's current array before the world step, P2's, their positions then]


func _capture_on_poses() -> void:
	for id in world_poses.split(","):
		free_set = id
		_free_run()
	_capture()
	_finish()


## A fighter's current array as its pose wrote it, moved by `off` (the free run's own drift from the game, under 1 mm).
static func _put_posed(vm: MotionVM, f: int, array: PackedByteArray, off: Vector3) -> void:
	var cur := f + WorldStep.ARRAYS + vm.m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE
	for o in range(0, array.size(), 4):
		vm.m.w32(cur + o, array.decode_u32(o))
	WorldStep.new(vm).shift(f, off.x, off.z)


## The ground pass of a step on the posed arrays: what follows it (the hit shapes, the pitch of slot 2) reads the arrays the leg
## pass and the pose blend left, the captured ones.
class SettledGround extends GroundPass:
	var after: MotionVM

	func _init(v: MotionVM, s: StagePush, nxt: MotionVM) -> void:
		super(v, s)
		after = nxt

	func ground(f: int) -> void:
		super(f)
		var cur := f + WorldStep.ARRAYS + m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE
		for o in range(0, WorldStep.SLOT * WorldStep.SLOTS, 4):
			m.w32(cur + o, after.m.u32(cur + o))


static func _current_array(vm: MotionVM, f: int) -> PackedByteArray:
	var a := WorldStep.ARRAYS + vm.m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE
	return vm.m.region(f).slice(a, a + WorldStep.SLOT * WorldStep.SLOTS)


## The weapon slots' scale vectors (+0x1660), which the captures do not hold: the ones the start frame's 2ND task left, from its
## eased values with the steps held (a scale of 0 gave the first pose weapons without axes).
func _seed_weapon_scales(vm: MotionVM, f: int) -> void:
	var steps := []
	for i in 2:
		for c in 3:
			var at := f + 0x5310 + 0x10 * i + 4 * c
			steps.append([at, vm.m.u32(at)])
			vm.m.w32(at, 0)
	HitReact.new(vm).weapon_scales(f)
	for s in steps:
		vm.m.w32(s[0], s[1])


## The bout of capture set SC3_FREE run by the port from the set's first frame of the fight phase 2 (from the round intro the
## game starts motion 6 on both fighters at its end by code the port does not have) (Bout over the loaded state, FighterRig poses of
## the fighters' default glb files, the captured stage table) with only the AI's pads of every frame (+0x22d8) from the
## capture (frame k's pad, written by the AI after the fighters' tasks, drives frame k + 1); each captured frame is compared: the root positions +0x4420 / +0x4428, both channels' motion ids, the lives.
## The run drifts from the game where the port differs (the poses, the unported calls) and stays apart (no state is reloaded):
## the frames of the first differences measure how far the bout follows the game.
func _free_run() -> void:
	var ai_run := free_ai
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("SC3_MOTION_CAPTURE")))
	var a5 := OS.get_environment("SC3_A5_DIR")
	var set_id := free_set.to_int()
	var frames := []                               # the set's frames in capture order (a set holds several rounds, each
	for fr in cap.frames:                          # counting its frames from 1)
		if int(fr.set) == set_id:
			frames.append(fr)
	var start := 0                                 # the first round's fight phase on (FREE_ROUND: another round)
	var round_no := OS.get_environment("SC3_FREE_ROUND").to_int()
	for r in round_no:
		while start < frames.size() - 1 and int(frames[start + 1].counter) > int(frames[start].counter):
			start += 1
		start += 1
	while free_from != "intro" and start < frames.size() - 1 \
			and _cap_global(frames[start], cap.global_ranges, MotionVM.G_PHASE) != 2:
		start += 1
	if free_from.is_valid_int():
		while start < frames.size() - 1:
			var t := _cap_global(frames[start], cap.global_ranges, RoundFlow.G_PHASE_TIME)   # 0xffffffff: the phase's first tick
			if _cap_global(frames[start], cap.global_ranges, MotionVM.G_PHASE) == 2 and t >= free_from.to_int() and t < 0x80000000:
				break
			start += 1
	if ai_run:                                     # from the fight's first tick on: it seeds the moods from libc behind other code
		while start < frames.size() - 1 and _cap_global(frames[start], cap.global_ranges, RoundFlow.G_PHASE_TIME) == 0xffffffff:
			start += 1
	var stop := start + 1                          # until the counter starts over (the next round)
	while stop < frames.size() and int(frames[stop].counter) > int(frames[stop - 1].counter):
		stop += 1
	var stretch := range(1, start + 1).filter(func(i: int) -> bool:   # regression: the second round's steps took the first's poses
			return int(frames[i].counter) < int(frames[i - 1].counter)).size()
	frames = frames.slice(start, stop)
	var tables: Array = cap.tables[set_id] if set_id < cap.tables.size() else []
	if frames.size() < 2 or not _loadable(tables):
		print("free run skipped (set %d: %d frames)" % [set_id, frames.size()])
		return
	var franges: Array = cap.fighter_ranges
	var vm := _load(cap, frames[0], tables, franges, cap.global_ranges, a5, {})
	vm.clear_floor = true                          # the bout clears the floor heights itself; the one-step check injects them
	cur_set = set_id
	mood_carry = []                                  # Tira's mood clock past the hold: the fight starts long after the spawn
	_mood_clocks(vm, franges, set_id, int(frames[0].counter))
	_hit_load(vm, cap.tables[set_id], set_id, int(frames[0].counter), frames[0].get("act", []))
	_hit_shapes(vm, [MotionVM.P1, MotionVM.P2].map(func(f: int) -> int: return vm.m.u32(f + 0xb94)), HitTest.new(vm, null))
	for f in [MotionVM.P1, MotionVM.P2]:
		_seed_weapon_scales(vm, f)
	var bout := BoutHarness.new_bout(vm)
	bout.legs_on = OS.get_environment("SC3_FREE_LEGS") != "off"   # SC3_FREE_LEGS=off: no LegIK (which slots it moves)
	bout.floors = _stage_push(vm, [vm.m.f32(MotionVM.P1 + 0x43d4), vm.m.f32(MotionVM.P2 + 0x43d4)])
	var holder := Node3D.new()
	root.add_child(holder)
	var rigs := []
	for k in 2:
		var slot := int(tables[k].kh11[1])
		var files := _captured_files(vm.m, [MotionVM.P1, MotionVM.P2][k])
		var fpath: String = files[0]
		var mpath := "res://assets/motions_%04d.glb" % slot
		if not ResourceLoader.exists(fpath) or not ResourceLoader.exists(mpath):
			print("free run skipped (no %s / %s: make import)" % [fpath, mpath])
			return
		var fm := FighterMotion.new()
		fm.bind(bout, [MotionVM.P1, MotionVM.P2][k])
		fm._last_pad = vm.m.u32(fm.f + 0x22d8)          # the held pad of the start frame: the next frame's presses follow it
		var rig := FighterRig.new(fpath, mpath, holder, OS.get_environment("SC3_FREE_IK") == "off", files[1])
		rig.attach(fm)
		if _captured(franges, BoutHarness.LOOK_STATE):       # the eased look and its side: behind the back it stays on the one it took
			rig.pose_eval.look_state = BoutHarness.look_state(vm.m, fm.f)
		if vm.m.s16(fm.f + WeaponTable.F_LAYER_ID) in SwingSystem.CHAIN_IVY + SwingSystem.CHAIN_MAXI:
			rig.setup_swing()                             # the chained weapons' springs, for the traced slot 24 (no wind on them)
		if free_face:                                    # its face controller, on the captured expression
			var held := vm.m.u32(fm.f + FACE_SLOT)
			fm.face_ctl((rig.extras.get("sc3_face_poses", {}) as Dictionary).get("selector", []))
			vm.m.w32(fm.f + FACE_SLOT, held)
		rigs.append(rig)
		for p in _with_bank4(tables, vm.m, [MotionVM.P1, MotionVM.P2])[k].packs:
			bout.pack_map[int(p[0])] = [k, {0: 1, IVY_SLOT: FighterMotion.BANK_IVY}.get(int(p[1]), 0)]
	rigs[0].set_opponent(rigs[1])
	rigs[1].set_opponent(rigs[0])
	if ai_run and not _free_ai(bout, vm, cap, tables, frames):
		print("free run skipped (SC3_FREE_AI needs an --ai capture whose set has both command files, and `make import`'s assets/ai)")
		return
	bout.scene_update()                            # the next tick's head: the captured frame ends one tick, the bout starts with it
	var by_counter := {}
	for fr in frames:
		by_counter[int(fr.counter)] = fr
	var first := int(frames[0].counter)
	var last := int(frames[-1].counter)
	if free_frames > 0:
		last = mini(last, first + free_frames)
	var lost_pads := _lost_pads(frames)
	var pads := PackedInt32Array([vm.m.u32(MotionVM.P1 + 0x22d8), vm.m.u32(MotionVM.P2 + 0x22d8)])
	for k in 2:                                    # the held word of the frame before, for the first step's presses and releases
		if ai_run and not bout.ai.humans[k]:
			continue                                # the first step reads the words the game's AI left (Bout.step)
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		vm.m.w32(f + 0x22d8, (vm.m.u32(f + 0x22d8) & ~vm.m.u32(f + 0x22dc)) | vm.m.u32(f + 0x22e4))
	var marks := {"pos 1 cm": -1, "pos 10 cm": -1, "motion": -1, "life": -1, "hits": -1, "body 1 cm": -1, "damage bits": -1}
	if ai_run:
		marks.merge({"pad": -1, "action": -1})
	var ai_equal := [0, 0, 0]                      # P1's and P2's AI pads equal to the game's, of the frames compared; the ones read before the AI's step
	var game_lives := [NAN, NAN]                   # the life before each frame (NAN: not known, as the port's log at its start)
	var logged := 0                                # the port's hit log entries already compared
	var hits_game := 0                             # the game's hit events of the run
	var hits_equal := 0                            # of them equal in the port before the log's first difference
	var compared := 0
	var faces := {equal = 0, compared = 0}         # the fighters' expressions (FaceCtl's selector slot)
	var worst := 0.0
	var worst_high := [0.0, 0]                     # the height's, m, and its frame
	var steps: Array[float] = []                             # free_sync: each compared frame's own difference
	var step_bad := false
	var synced := first                            # the last frame that started from the game's places
	var spheres := []                              # the captured spheres off the port's, waiting for its next frames (_free_body)
	for c in range(first + 1, last + 1):
		var fr: Dictionary = by_counter.get(c, {})
		var blobs := []
		for k in 2:
			if not fr.is_empty():
				blobs.append(_unz(fr["p%d" % (k + 1)]))
		if ai_run:
			(bout.ai as ExactAi).tick = c
		_take_view(vm, by_counter.get(c - 1, {}))
		vm.trace = c == trace_at                        # SC3_MOTION_TRACE=<counter>: that frame's native calls
		for k in 2:                                    # the frame before lost, or read before its AI ran: the pad out of the history
			if ai_run and not bout.ai.humans[k]:
				continue
			var kept: Variant = lost_pads.get(c, [null, null])[k]
			var read: int = kept[0] if kept != null else _read_pad(by_counter, c, k, last, franges)
			if kept != null:
				pads[k] = read
			elif read >= 0 and (read & 0x3c00 != pads[k] & 0x3c00 or MotionVM.pad_buttons(read) != MotionVM.pad_buttons(pads[k])):
				pads[k] = read
			var press: int = kept[1] if kept != null else _read_press(by_counter, c, k, last, franges)
			if press >= 0:                              # set_pad's presses are the bits its last word lacks
				var fm: FighterMotion = bout.sides[k]
				fm._last_pad = (pads[k] & ~press) | (fm._last_pad & ~pads[k])
		var falls := [MotionVM.P1, MotionVM.P2].map(func(f: int) -> int: return vm.m.u16(MotionVM.ch(f, 1) + NEXT_MOTION))
		bout.step(pads, [rigs[0].pose, rigs[1].pose])
		if world_poses != "":                          # the arrays the world step finds (_capture_on_poses)
			posed_arrays[[set_id, stretch, c]] = [_current_array(vm, MotionVM.P1), _current_array(vm, MotionVM.P2),
					_pos(vm, MotionVM.P1), _pos(vm, MotionVM.P2)]
		vm.trace = false
		for k in blobs.size():                         # the AI writes the pad after the 1ST task: the next frame reads it
			pads[k] = _cap_u32(blobs[k], franges, 0x22d8)    # (Bout.step leaves the words of a side the port's AI drives)
		for k in blobs.size():
			classes_drawn += int(_take_class(vm, [MotionVM.P1, MotionVM.P2][k], _cap_u32(blobs[k], franges, HIT_CLASS)))
		if fr.is_empty():                              # a hit in a frame that was lost: its class out of the next one's record
			for k in 2:
				var lost := _lost_class(by_counter, c, k, franges)
				classes_drawn += int(lost > 0 and _take_class(vm, [MotionVM.P1, MotionVM.P2][k], lost))
				var f: int = [MotionVM.P1, MotionVM.P2][k]
				var after := _next_frame(by_counter, c, last)
				if vm.m.u16(MotionVM.ch(f, 1) + NEXT_MOTION) != falls[k] and not after.is_empty():      # ... and a fall drawn in it
					falls_drawn += int(_take_fall(vm, f, _cap_u32(_unz(after["p%d" % (k + 1)]), franges, MotionVM.ch(0, 1) + NEXT_MOTION - 2) >> 16))
		var ends_before := _ends_before(vm, bout.floors) if bout.floors != null else []
		bout.world_step()
		for k in 2:
			(rigs[k] as FighterRig).apply_world_slots(bout.world)
			(rigs[k] as FighterRig).swing_frame(Vector3.ZERO, func(p: Vector3) -> float: return bout.floors.floor_at(p.x, p.z)[0] if bout.floors else 0.0)
		if bout.floors != null:
			ties_taken += _take_ties(vm, bout.floors, ends_before, by_counter, c, last, cap.global_ranges)
		var port_ev := [{}, {}]
		for e in bout.hits.entries.slice(logged):
			port_ev[int(e.side)] = e
		logged = bout.hits.entries.size()
		if fr.has("body") and not _late_body(by_counter.get(c - 1, {}), fr, by_counter.get(c + 1, {})):
			_free_body(bout.world, fr, franges, spheres, c)
		_settle_spheres(bout.world, spheres, marks, c)
		# the attract director's life drop of P2 (AttractDirector) is in the next tick's head, which the port has already run
		var dropping := RoundFlow.in_demo(vm) and vm.gs32(RoundFlow.G_PHASE) == 2 and vm.gs32(RoundFlow.G_PHASE_TIME) == AttractDirector.DROP_FRAME
		if dropping and int(port_ev[1].get("type", 0)) == 0:
			port_ev[1] = {}
		if fr.is_empty():
			game_lives = [NAN, NAN]
			continue
		for k in 2:                                    # the hit log: the game's events against the port's
			var ge := HitLog.entry(BoutHarness.capture_fighter(blobs[k], franges))
			var before: float = game_lives[k]
			var game_ev := HitLog.is_event(ge, before)
			game_lives[k] = ge.life
			var pe: Dictionary = port_ev[k]
			if is_nan(before) and not pe.is_empty() and int(pe.type) == 0:
				pe = {}                                # a life change after a dropped frame: the game's side cannot see it
			hits_game += int(game_ev)
			var port_has := not pe.is_empty()
			var d := HitLog.diff(pe, ge) if game_ev and port_has else PackedStringArray()
			if game_ev != port_has or not d.is_empty():
				if marks["hits"] < 0:
					marks["hits"] = c
					print("  first hit log difference at %d: P%d %s\n    port %s\n    game %s" % [c, k + 1,
							d if not d.is_empty() else ("the game's event only" if game_ev else "the port's event only"),
							HitLog.show(pe) if not pe.is_empty() else "-", HitLog.show(ge) if game_ev else "-"])
			elif game_ev and marks["hits"] < 0:
				hits_equal += 1
		for k in 2:
			var fk: int = [MotionVM.P1, MotionVM.P2][k]
			falls_drawn += int(_take_fall(vm, fk, _cap_u32(blobs[k], franges, MotionVM.ch(0, 1) + NEXT_MOTION - 2) >> 16))
		if dropping:
			game_lives[1] = vm.m.f32(MotionVM.P2 + RoundFlow.LIFE)
		if OS.get_environment("SC3_FREE_DIFF") == "first":
			_free_first(vm, blobs, franges, c)
		elif c == OS.get_environment("SC3_FREE_DIFF").to_int():
			_free_diff(vm, fr, cap)
		# the game's tick that ended the round (the phase after 3 at time -1): the port's Bout.step has run the next tick's head
		# too, whose frame 0 puts both fighters on the scene's motions: nothing of this frame is left to compare.  The K.O. replay
		# (phase 4) resets the counter in its first head, so the run's last frame is the one before
		# (phase 10's next head starts phase 1)
		var game_phase := _cap_global(fr, cap.global_ranges, MotionVM.G_PHASE)
		if game_phase == RoundFlow.NEXT_ROUND or vm.gs32(MotionVM.G_PHASE) > 3 and (c == last or (game_phase > 3 \
				and _cap_global(fr, cap.global_ranges, RoundFlow.G_PHASE_TIME) == 0xffffffff)):
			break
		compared += 1
		if ai_run:
			_free_ai_compare(bout, fr, by_counter.get(c - 1, {}), cap, marks, ai_equal, c)
		for k in 2:
			var f: int = [MotionVM.P1, MotionVM.P2][k]
			if _late_fighter(vm.m, f, blobs[k], by_counter.get(c + 1, {}), k, franges):
				continue
			var d := Vector2(vm.m.f32(f + 0x4420) - _cap_f32(blobs[k], franges, 0x4420),
					vm.m.f32(f + 0x4428) - _cap_f32(blobs[k], franges, 0x4428)).length()
			worst = maxf(worst, d)
			if free_sync and synced == c - 1:
				steps.append(d)
				if d > SYNC_MOST:
					print("  one step %.1f um off at %d: P%d" % [1e6 * d, c, k + 1])
					step_bad = step_bad or not (SYNC_KNOWN.get(OS.get_environment("SC3_MOTION_CAPTURE").get_file(), {}) as Dictionary).get(set_id, []).has(c)
			var high := absf(vm.m.f32(f + 0x4424) - _cap_f32(blobs[k], franges, 0x4424))
			if high > worst_high[0]:
				worst_high = [high, c]
			if d > 0.01 and marks["pos 1 cm"] < 0:
				marks["pos 1 cm"] = c
			if d > 0.1 and marks["pos 10 cm"] < 0:
				marks["pos 10 cm"] = c
			for ch in 2:
				var a := vm.m.s16(MotionVM.ch(f, ch) + 2)
				var b := _cap_u32(blobs[k], franges, 8 + 0x408 * ch) >> 16
				if (a & 0xffff) != (b & 0xffff) and marks["motion"] < 0:
					marks["motion"] = c
					print("  first motion difference at %d: P%d channel %d 0x%x vs game 0x%x" % [c, k + 1, ch, a & 0xffff, b & 0xffff])
			if free_trace > 0 and c - first <= free_trace:
				print("  %d P%d pos (%.4f, %.4f) game (%.4f, %.4f) y %.4f / %.4f m0 0x%x %.1f / 0x%x %.1f m1 0x%x / 0x%x facing %.4f / %.4f pad 0x%x" % [
						c, k + 1, vm.m.f32(f + 0x4420), vm.m.f32(f + 0x4428), _cap_f32(blobs[k], franges, 0x4420),
						_cap_f32(blobs[k], franges, 0x4428), vm.m.f32(f + 0x4424), _cap_f32(blobs[k], franges, 0x4424),
						vm.m.u16(MotionVM.ch(f, 0) + 2), vm.m.f32(MotionVM.ch(f, 0) + 8), _cap_u32(blobs[k], franges, 8) >> 16,
						_cap_f32(blobs[k], franges, 0x10), vm.m.u16(MotionVM.ch(f, 1) + 2), _cap_u32(blobs[k], franges, 0x410) >> 16,
						vm.m.f32(f + MotionVM.F_FACING), _cap_f32(blobs[k], franges, MotionVM.F_FACING), pads[k]])
			if free_trace > 0 and c - first <= free_trace:
				var mo := 0
				var mg := 0
				for l in HitTest.LAYERS:
					mo |= vm.m.u64(f + WorldStep.OWNER + 8 * l)
					mg |= _cap_u32(blobs[k], franges, WorldStep.OWNER + 8 * l) | _cap_u32(blobs[k], franges, WorldStep.OWNER + 8 * l + 4) << 32
				if c - first == free_trace:                   # the last traced frame: the shapes behind the masks
					var ht := HitTest.new(vm, null)
					var acts: Array = fr.get("act", [])
					var words := str(acts[k]).hex_decode() if acts.size() == 2 else PackedByteArray()
					var i := 0
					for sh in ht.shapes(f + WorldStep.OWNER):
						var on := vm.m.u16(sh + 0xc)
						var game_on := words.decode_u16(4 * i) if words.size() >= 4 * i + 2 else -1
						if on != 0 or game_on > 0:
							print("       shape %d id %d layer %d type %d on %d / game %d  r %.3f  c (%.2f %.2f %.2f) slot %d" % [i,
									_bit(vm.m.u64(sh)), vm.m.u8(sh + 0xf), vm.m.u8(sh + 0xe), on, game_on,
									vm.m.f32(sh + 0x50), vm.m.f32(sh + 0x30), vm.m.f32(sh + 0x34), vm.m.f32(sh + 0x38),
									vm.m.u32(sh + 0x5c) if vm.m.u8(sh + 0xe) == 0 else vm.m.u32(sh + 0x80)])
						i += 1
				var arr := f + WorldStep.ARRAYS + vm.m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE
				var garr := WorldStep.ARRAYS + int(_cap_u32(blobs[k], franges, 0xb90)) * WorldStep.ARRAY_STRIDE
				var errs := []
				for sl in [1, 2, 5, 9, 13, 17, 21, 23, 24]:
					var o := Vector3(vm.m.f32(arr + 0x40 * sl + 0x30), vm.m.f32(arr + 0x40 * sl + 0x34), vm.m.f32(arr + 0x40 * sl + 0x38))
					if sl == 24 and (rigs[k] as FighterRig).swing != null:   # a chain's link: the springs' (the captured array holds them)
						var sk: Skeleton3D = rigs[k].skeleton
						o = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("buki_2"))).origin
					var go := Vector3(_cap_f32(blobs[k], franges, garr + 0x40 * sl + 0x30), _cap_f32(blobs[k], franges, garr + 0x40 * sl + 0x34),
							_cap_f32(blobs[k], franges, garr + 0x40 * sl + 0x38))
					errs.append("%d:%.3f" % [sl, o.distance_to(go)])
				print("       slot errors (m) ", " ".join(errs))
				var bad := []
				for sl in WorldStep.SLOTS:
					if not Vector3(vm.m.f32(arr + 0x40 * sl + 0x30), vm.m.f32(arr + 0x40 * sl + 0x34), vm.m.f32(arr + 0x40 * sl + 0x38)).is_finite() \
							or not Vector3(vm.m.f32(arr + 0x40 * sl), vm.m.f32(arr + 0x40 * sl + 4), vm.m.f32(arr + 0x40 * sl + 8)).is_finite():
						bad.append(sl)
				if not bad.is_empty():
					print("       non-finite slots %s; look target (%.3f %.3f %.3f) on %d" % [bad, vm.m.f32(f + 0x1d70), vm.m.f32(f + 0x1d74), vm.m.f32(f + 0x1d78), vm.m.s16(f + 0x1d80)])
				var game_codes := PackedByteArray()
				game_codes.resize(8)
				game_codes.encode_u32(0, _cap_u32(blobs[k], franges, HitResolve.CODES))
				game_codes.encode_u32(4, _cap_u32(blobs[k], franges, HitResolve.CODES + 4))
				print("     masks 0x%x / game 0x%x  result %d / %d  count %d / %d  codes %s / %s" % [mo, mg, vm.m.s32(f + 0x3ac8),
						_cap_u32(blobs[k], franges, 0x3ac8), vm.m.s32(f + HitResolve.COUNT), _cap_u32(blobs[k], franges, HitResolve.COUNT),
						vm.m.region(f).slice(HitResolve.CODES, HitResolve.CODES + 8).hex_encode(), game_codes.hex_encode()])
			if vm.faces_of.has(f) and _captured(franges, FACE_SLOT):
				faces.compared += 1
				if vm.m.s32(f + FACE_SLOT) == EeMem.s32v(_cap_u32(blobs[k], franges, FACE_SLOT)):
					faces.equal += 1
				elif verbose > 0:
					print("  face %d: P%d motion 0x%x slot %d vs game %d" % [c, k + 1, vm.m.u16(vm.m.u32(f + MotionVM.F_CUR) + 2),
							vm.m.s32(f + FACE_SLOT), _cap_u32(blobs[k], franges, FACE_SLOT)])
			if absf(vm.m.f32(f + 0x3a0c) - _cap_f32(blobs[k], franges, 0x3a0c)) > 0.01 and marks["life"] < 0 and not (dropping and k == 1):
				marks["life"] = c
			for a in DAMAGE_WORDS:
				if marks["damage bits"] < 0 and vm.m.u32(f + a) != _cap_u32(blobs[k], franges, a) and not (dropping and k == 1):
					marks["damage bits"] = c
					print("  first damage word off at %d: P%d +0x%x 0x%x vs game 0x%x" % [c, k + 1, a, vm.m.u32(f + a), _cap_u32(blobs[k], franges, a)])
		if free_sync:
			for k in 2:
				var fs: int = [MotionVM.P1, MotionVM.P2][k]
				if not _late_fighter(vm.m, fs, blobs[k], by_counter.get(c + 1, {}), k, franges):
					for o: int in PLACE_WORDS:
						vm.m.w32(fs + o, _cap_u32(blobs[k], franges, o))
			var push_words := _unz(fr.g)
			for o in range(PUSH_STATE.x, PUSH_STATE.y, 4):
				if vm.m.has(o + int(cap.data_shift), 4):
					vm.m.w32(o + int(cap.data_shift), _cap_u32(push_words, cap.global_ranges, o))
			synced = c
		if c - first in [10, 60, 300, 600]:
			print("  after %d frames: worst position %.3f m so far, marks %s" % [c - first, worst, marks])
	_settle_spheres(bout.world, spheres, marks, last, true)
	print("free run of set %d: frames %d .. %d, %d compared; first differences (frame): %s; worst position %.3f m, height %.4f m at %d; %d frames' spheres read late; hit log %d of the game's %d events equal before its first difference; falls drawn by the game %d; classes %d; growth ties %d, %.1f um at most; unported %s" % [
			set_id, first, last, compared, marks, worst, worst_high[0], worst_high[1], spheres_late.size(), hits_equal, hits_game, falls_drawn, classes_drawn, ties_taken, 1e6 * tie_most, vm.unknown.keys()])
	if free_face:
		print("  expressions (the face's selector slot): %d of %d equal the game's" % [faces.equal, faces.compared])
		check(faces.compared > 0 and faces.equal == faces.compared, "every frame's expressions equal the game's (%s)" % faces)
	if free_sync:
		steps.sort()
		check(not steps.is_empty() and not step_bad, "each step within %.0f um of the game" % (1e6 * SYNC_MOST))
		print("one step at a time: %d steps, median %.2f um, 99%% %.2f um, most %.2f um" % [steps.size(), 1e6 * steps[steps.size() / 2],
				1e6 * steps[int(steps.size() * 0.99)], 1e6 * steps[-1]])
	check(compared > 0, "the free run compared frames")
	check(marks["motion"] < 0 or marks["motion"] > first + 1, "the first frame's motions follow the game")
	var capture := OS.get_environment("SC3_MOTION_CAPTURE").get_file()
	var floors: Array = (FREE_FLOORS.get(capture, {}) as Dictionary).get(set_id, [])
	var names := ["pos 1 cm", "motion", "hits"]
	if ai_run:
		print("  the AI's pads equal the game's on %d of the compared frames (P1) and %d (P2), %d read before the AI's step; AI gaps %s"
				% [ai_equal[0], ai_equal[1], ai_equal[2], bout.ai.unknown])
		check(bout.ai.unknown.is_empty(), "set %d: the AI runs without a gap (%s)" % [set_id, bout.ai.unknown])
		var exact := bout.ai as ExactAi
		print("  %d %s from the game's generators, %d without a snapshot %s" % [exact.used, "ticks" if exact.shared else "AI steps",
				exact.missing.size(), exact.missing])
		floors = (FREE_AI_FLOORS.get(capture, {}) as Dictionary).get(set_id, [])
		names = ["pad", "pos 1 cm", "motion", "hits"]
	if free_from.is_valid_int() and not ai_run:          # a late stretch: its floors where they start from this phase time
		var late: Array = (FREE_FROM_FLOORS.get(capture, {}) as Dictionary).get(set_id, [])
		floors = late.slice(1) if not late.is_empty() and int(late[0]) == free_from.to_int() else []
	elif free_from != "":
		floors = []
	if not floors.is_empty() and free_frames == 0 and (round_no == 0 or floors == AI_WHOLE):
		for e in range(names.size()).map(func(i): return [names[i], floors[i]]):
			var at: int = marks[e[0]]
			check(at < 0 or (int(e[1]) != ENDLESS and at - first >= int(e[1])), "set %d follows the game (%s) for at least %d frames (%d)" % [set_id, e[0], e[1],
					at - first])
		if floors in [WHOLE, AI_WHOLE]:
			check(marks["damage bits"] < 0, "set %d: the life, the pools and the ratio equal the game's bit for bit (frame %d)" % [set_id, marks["damage bits"]])
	holder.queue_free()


## Whether the shape objects of frame `fr` were read after the next frame's body push: one fighter's equal the `next` frame's (a fighter
## standing still too, which leaves its frame out for nothing), or, two late reads in a row, its previous centres (32 bytes a
## sphere: the centre, then the one before) are on neither side the centres of the frame before, `last` (ai_standard2.json frame
## 1781; on one side alone they are moved by the push itself).
static func _late_body(last: Dictionary, fr: Dictionary, next: Dictionary) -> bool:
	if next.has("body") and _same_body(fr, next):
		return true
	return last.has("body") and not _same_body(last, fr) and [0, 1].all(func(k: int) -> bool:
		return _body_words(fr, k, 16) != _body_words(last, k, 0))


static func _same_body(a: Dictionary, b: Dictionary) -> bool:
	return a.body[0] == b.body[0] or a.body[1] == b.body[1]


## The x y z of each body sphere of side `k` at `at` in its 32 bytes, as hex.
static func _body_words(fr: Dictionary, k: int, at: int) -> PackedStringArray:
	var words := str(fr.body[k])
	var out := PackedStringArray()
	for o in range(0, words.length(), 64):
		out.append(words.substr(o + 2 * at, 24))
	return out


## Whether fighter `k`'s block of a frame was read in the next one: its base motion's clock and its place are the next frame's
## already, and not the port's.
func _late_fighter(m: EeMem, f: int, blob: PackedByteArray, next: Dictionary, k: int, franges: Array) -> bool:
	if next.is_empty():
		return false
	var after := _unz(next["p%d" % (k + 1)])
	var clock := MotionVM.F_CH + 8
	return _cap_u32(blob, franges, clock) != m.u32(f + clock) and [clock, 0x4420, 0x4428].all(
			func(o: int) -> bool: return _cap_u32(blob, franges, o) == _cap_u32(after, franges, o))


## The pad table's words a player's 1ST task reads in this step (read_pad): the ones the next frame holds, which nothing rewrites
## after that task.  Without them the players of a capture press nothing.
func _human_pads(m: EeMem, after: EeMem) -> void:
	for f in [MotionVM.P1, MotionVM.P2]:
		if m.u32(f + 0x2318) != 1:
			continue
		var table := MotionVM.g(MotionVM.G_PADS)
		if not m.has(table, 2 * MotionVM.PAD_STRIDE):
			m.alloc(table, 2 * MotionVM.PAD_STRIDE)
		var words := [0x22d8, 0x22dc, 0x22e4, 0x22e0]
		for i in 4:
			m.w32(table + MotionVM.PAD_STRIDE * m.s8(f + 0x22c2) + 4 * i, after.u32(f + words[i]))


## The presses of the frame a player's 1ST task read, as raw pad bits, out of the frame's history entry (its second word keeps the
## directions too, MotionVM.player_buttons); -1 for a computer's side and where the history does not reach.  A capture that pokes
## the pad table (tools/motion_capture.py --training) writes the held word as the presses on every frame, which no edge gives.
func _read_press(by_counter: Dictionary, c: int, k: int, last: int, franges: Array) -> int:
	var at := c
	while at <= last and not by_counter.has(at):
		at += 1
	if at > last:
		return -1
	var blob := _unz(by_counter[at]["p%d" % (k + 1)])
	if _cap_u32(blob, franges, 0x2318) != 1:
		return -1
	if _cap_u32(blob, franges, 0x2a90) <= at - c:
		return _cap_u32(blob, franges, 0x22dc) if at == c else -1
	var word := _cap_u32(blob, franges, 0x2a94 + 0xc * posmod(_cap_u32(blob, franges, 0x2a8c) - (at - c), 0x140)) >> 16
	var press := word & MotionVM.PLAYER_KEPT
	for b in HISTORY_BUTTONS:
		if word & b:
			press |= FighterMotion.PAD_K | HISTORY_BUTTONS[b] if b == 4 else HISTORY_BUTTONS[b]   # K is either raw bit
	return press


## The pad word fighter `k`'s 1ST task read in frame `c`, out of the input history (MotionVM.push_history: an entry a frame, the
## buttons and the direction nibble decoded) of the first captured frame from `c` on; -1 when it does not reach back to it (the
## history cleared since, MotionVM.clear_history).  The AI's step writes the words +0x22d8 and +0x22e8 themselves after the task;
## with a cleared history +0x22d8 still stands for the pad read when its direction is the one decoded, and the frame before's word
## is lost or has another one (it was read before the AI wrote it: ai_attract4.json set 0, frame 166), or when the guard is held in
## the frame (flag 1) and the frame before's word lacks G (stats_restart1.json frame 362, the AI's first pad after the script).
const HISTORY_BUTTONS := {1: 0x200, 2: 0x100, 4: 0x80, 8: 0x40, 0x10: 0x8000}


func _read_pad(by_counter: Dictionary, c: int, k: int, last: int, franges: Array) -> int:
	var at := c
	while at <= last and not by_counter.has(at):
		at += 1
	if at > last:
		return -1
	var blob := _unz(by_counter[at]["p%d" % (k + 1)])
	if _cap_u32(blob, franges, 0x2a90) <= at - c:
		var own := _cap_u32(blob, franges, 0x22d8)
		var dir := _cap_u32(blob, franges, 0x22f8)
		if at != c or dir != (own & 0x3c00) >> 10:
			return -1
		if not by_counter.has(c - 1):
			return own
		var before := _cap_u32(_unz(by_counter[c - 1]["p%d" % (k + 1)]), franges, 0x22d8)
		var guards := own & ~before & FighterMotion.PAD_G != 0 and _cap_u32(blob, franges, 0x2370) >> 8 & 0xff != 0
		return own if guards or (before & 0x3c00) >> 10 != dir else -1
	var e := 0x2a94 + 0xc * posmod(_cap_u32(blob, franges, 0x2a8c) - (at - c), 0x140)
	var pad := (_cap_u32(blob, franges, e + 8) >> 16) << 10
	for b in HISTORY_BUTTONS:
		if _cap_u32(blob, franges, e) & b:
			pad |= HISTORY_BUTTONS[b]
	return pad


## [body glb, weapon glb] of the captured fighter at `f`: its own body in its variant (the id +0x2320, the variant +0x232e) with the
## weapon index +0x235a; the random-fighter id (Olcadan) wears the picked fighter's weapon (+0x2322) on his own body.  "" for the
## weapon: its package has no glb, and the rig takes the body's default.
static func _captured_files(m: EeMem, f: int) -> Array:
	var id := m.u8(f + 0x2320)
	var pick := m.u16(f + 0x2322) if Roster.is_random(id) else id
	return ["res://assets/fighter_%04d.glb" % Roster.char_slot(id, m.u8(f + 0x232e)), WeaponAttach.path_of(pick, m.u8(f + 0x235a))]


## SC3_FREE_AI=1: the computer players ported too, from the frame after the fight's first tick (that tick seeds the moods from
## libc behind other code's draws).  The captured brains and their words come with the run's first frame (an `--ai` capture's
## globals); the command files go to the captured addresses, the stage's area polygon is built as the full
## reset builds it, every generator starts from the frame's state, and the port's AI drives the sides whose control type is not
## a human's (their captured pads are not used).  False when the capture or the viewer lacks a command file.
func _free_ai(bout: Bout, vm: MotionVM, cap: Dictionary, tables: Array, frames: Array) -> bool:
	if not cap.has("ai"):
		return false
	var m := vm.m
	for k in 2:
		var c: Dictionary = tables[k].get("cmd", {})
		if not c.get("exact", false):
			return false
		var file := BoutHarness.command_file(c, {})
		if file.is_empty():
			return false
		if not m.has(int(c.addr)):
			m.add(int(c.addr), file)
	if not m.has(MotionVM.g(OperatorSettings.BLOCK_AT)):
		m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	var ai := ExactAi.new(vm)
	ai.brains.set_fighters(MotionVM.P1, MotionVM.P2)
	ai.humans = [m.s32(MotionVM.P1 + AiBrain.F_TYPE) == Ai.TYPE_HUMAN, m.s32(MotionVM.P2 + AiBrain.F_TYPE) == Ai.TYPE_HUMAN]
	if cap.has("rng_ranges"):
		ai.snaps = _snapshots(frames, cap.rng_ranges)
	else:
		ai.shared = true
		ai.snaps = _frame_states(frames, cap, ai.humans)
		ai.drawn = (AI_DRAWN.get(OS.get_environment("SC3_MOTION_CAPTURE").get_file(), {}) as Dictionary).get(int(frames[0].set), {})
	ai.loaded = [true, true]
	AiArea.build(m, AiArea.key_of(vm))
	vm.rng.read_state(m)
	bout.ai = ai
	bout.round.ai = ai
	bout.director.ai = ai
	return true


## The AI's pads (+0x22d8, written in frame `c`'s world step for the next frame) and actions (+0x151c) against the game's.  A frame
## read inside its tick, before the AI's step, still holds the pad of the frame before (`last`): it tells nothing of this one's.
func _free_ai_compare(bout: Bout, fr: Dictionary, last: Dictionary, cap: Dictionary, marks: Dictionary, equal: Array, c: int) -> void:
	var torn := not last.is_empty() and BoutHarness.inside_tick(cap, _unz(fr.g))
	for k in 2:
		if bout.ai.humans[k]:
			continue
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		var port := bout.m.u32(f + 0x22d8)
		var game := _cap_u32(_unz(fr["p%d" % (k + 1)]), cap.fighter_ranges, 0x22d8)
		if torn and port != game and game == _cap_u32(_unz(last["p%d" % (k + 1)]), cap.fighter_ranges, 0x22d8):
			equal[2] += 1
			continue
		equal[k] += int(port == game)
		if port != game and marks["pad"] < 0:
			marks["pad"] = c
			print("  first AI pad difference at %d: P%d 0x%x vs game 0x%x" % [c, k + 1, port, game])
		var at := AiBrain.brain(k) + AiThink.B_ACTION
		var action := bout.m.u16(at)
		var theirs := _cap_global(fr, cap.global_ranges, at - int(cap.data_shift)) & 0xffff
		if action != theirs and marks["action"] < 0:
			marks["action"] = c
			print("  first AI action difference at %d: P%d %d vs game %d" % [c, k + 1, action, theirs])


## SC3_FREE with a capture that holds `body` (motion_world5.json on, docs/08 5.1): the world centres of the body spheres in this
## frame's body push against the game's shape objects (32 bytes each: the centre, then the previous one), which only the push
## updates, so they are the pose as the push saw it, before its shift and the leg IK.  A side with a sphere more than 1 cm off
## goes to `off` for _settle_spheres; SC3_FREE_BODY=<counter> prints every sphere's error for that frame and the two around it,
## SC3_FREE_BODY_ALL=1 a line a frame and fighter: the root's error and every sphere's (mm, by its place in the list).
func _free_body(world: WorldStep, fr: Dictionary, franges: Array, off: Array, c: int) -> void:
	var around := OS.get_environment("SC3_FREE_BODY")
	var show := around != "" and absi(c - around.to_int()) <= 1
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		var words := str(fr.body[k]).hex_decode()
		var kept: Dictionary = world.centres.get(f, {})
		var per := ""
		var rel := ""
		var blob := _unz(fr["p%d" % (k + 1)])
		var pp := Vector3(world.m.f32(f + 0x4420), world.m.f32(f + 0x4424), world.m.f32(f + 0x4428))
		var gpos := Vector3(_cap_f32(blob, franges, 0x4420), _cap_f32(blob, franges, 0x4424), _cap_f32(blob, franges, 0x4428))
		for i in kept:
			if 32 * i + 12 > words.size():
				continue
			var g := Vector3(words.decode_float(32 * i), words.decode_float(32 * i + 4), words.decode_float(32 * i + 8))
			var e: float = (kept[i] as Vector3).distance_to(g)
			var slot := int(HitShapes.BODY[i][6]) if i < HitShapes.BODY.size() else -1
			per += " %d:%.1f" % [i, 1000.0 * e]
			rel += " %d:%.1f" % [i, 1000.0 * ((kept[i] as Vector3) - pp).distance_to(g - gpos)]
			if show:
				print("  body %d P%d sphere %2d slot %2d: port (%.3f %.3f %.3f) game (%.3f %.3f %.3f) error %.4f" % [c, k + 1, i, slot,
						kept[i].x, kept[i].y, kept[i].z, g.x, g.y, g.z, e])
			if e > SPHERE_OFF and (off.is_empty() or off[-1].frame != c or off[-1].side != k):
				off.append({frame = c, side = k, words = words, said = "P%d sphere %d (slot %d) port %s game %s" % [k + 1, i, slot, kept[i], g]})
		if OS.get_environment("SC3_FREE_BODY_ALL") != "":
			var pe := Vector2(pp.x - gpos.x, pp.z - gpos.z)
			print("  bodyerr %d P%d root %.1f spheres%s rel%s" % [c, k + 1, 1000.0 * pe.length(), per, rel])


const SPHERE_OFF := 0.01                   # m
const READ_LATE := 3                       # frames: the longest a read ran behind the tick it was noted for

## The sides of `off` whose captured spheres are all where the port's stand in a later frame, `c` now, were read late (the push had
## already moved on: the frame's neighbours are missing from the capture, so _late_body cannot tell); a side not found within
## READ_LATE frames is a difference.
func _settle_spheres(world: WorldStep, off: Array, marks: Dictionary, c: int, end := false) -> void:
	for p: Dictionary in off.duplicate():
		var kept: Dictionary = world.centres.get([MotionVM.P1, MotionVM.P2][p.side], {})
		var words: PackedByteArray = p.words
		if c > p.frame and not kept.is_empty() and kept.keys().all(func(i: int) -> bool:
				return 32 * i + 12 > words.size() or (kept[i] as Vector3).distance_to(Vector3(words.decode_float(32 * i),
						words.decode_float(32 * i + 4), words.decode_float(32 * i + 8))) < SPHERE_OFF):
			spheres_late[p.frame] = c - p.frame
			off.erase(p)
		elif end or c - p.frame >= READ_LATE:
			if marks["body 1 cm"] < 0:
				marks["body 1 cm"] = p.frame
				print("  first body sphere off by 1 cm at %d: %s" % [p.frame, p.said])
			off.erase(p)


## A word of the captured globals (A10 address) of frame `fr`.
func _cap_global(fr: Dictionary, granges: Array, a10: int) -> int:
	return _cap_u32(_unz(fr.g), granges, a10)


## SC3_FREE_DIFF=<counter>: the words of both fighters' captured ranges and of the captured globals where the free run
## differs from the game at that frame (the matrix arrays and the pose object left out).
## SC3_FREE_DIFF=first: the frame on which each word of both fighters (without the pose objects) leaves the game's for the first
## time in the run, as it happens: "first 1598 P1 +0x4428: port vs game".
## Then every frame on which a fighter's place is further off than ever before by half as much again: "drift 1504 P1 0.3 mm".
var _first_off := {}
var _drift := [1e-6, 1e-6]


func _free_first(vm: MotionVM, blobs: Array, franges: Array, frame: int) -> void:
	for k in blobs.size():
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		var off := Vector2(vm.m.f32(f + 0x4420) - _cap_f32(blobs[k], franges, 0x4420),
				vm.m.f32(f + 0x4428) - _cap_f32(blobs[k], franges, 0x4428)).length()
		if off > 1.5 * _drift[k]:
			_drift[k] = off
			print("drift %d P%d %.4f mm, motion 0x%x" % [frame, k + 1, off * 1000.0, vm.m.u16(MotionVM.ch(f, 0) + NEXT_MOTION)])
		var pos := 0
		for r in franges:
			var lo := int(r[0])
			var hi := int(r[1])
			var top := mini(hi, 0x54d0)
			if top > lo and (vm.m.region(f) as PackedByteArray).slice(lo, top) != (blobs[k] as PackedByteArray).slice(pos, pos + top - lo):
				for o in range(lo, top, 4):
					if o >= 0x1180 and o < 0x2000 or _first_off.has(f + o) or not vm.m.has(f + o, 4):
						continue
					var g: int = (blobs[k] as PackedByteArray).decode_u32(pos + o - lo)
					if g != vm.m.u32(f + o):
						_first_off[f + o] = frame
						print("first %d P%d +0x%x: 0x%08x (%f) vs game 0x%08x (%f)" % [frame, k + 1, o, vm.m.u32(f + o), vm.m.f32(f + o), g,
								(blobs[k] as PackedByteArray).decode_float(pos + o - lo)])
			pos += hi - lo


func _free_diff(vm: MotionVM, fr: Dictionary, cap: Dictionary) -> void:
	var n := 0
	for k in 2:
		n = 0                                          # at most 80 words per fighter
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		var blob := _unz(fr["p%d" % (k + 1)])
		var pos := 0
		for r in cap.fighter_ranges:
			var lo := int(r[0])
			var hi := int(r[1])
			for o in range(lo, hi, 4):
				if o >= 0x54d0 or (o >= 0x1180 and o < 0x2000 and OS.get_environment("SC3_FREE_DIFF_POSE") != "1"):
					continue                               # SC3_FREE_DIFF_POSE=1: the pose object too (the leg / hand chains)
				var g := blob.decode_u32(pos + o - lo)
				var mine := vm.m.u32(f + o)
				if g != mine and n < 80:
					print("    diff P%d +0x%x: 0x%08x (%f) vs game 0x%08x (%f)" % [k + 1, o, mine, vm.m.f32(f + o), g, blob.decode_float(pos + o - lo)])
					n += 1
			pos += hi - lo
	var gb := _unz(fr.g)
	if free_ai:                                        # the brains first: the generators' words would fill the list below
		for k in 2:
			var shown := 0
			for o in range(0, AiBrain.BRAIN_SIZE, 4):
				var a := AiBrain.brain(k) + o
				var theirs := _cap_global(fr, cap.global_ranges, a - int(cap.data_shift))
				if vm.m.has(a, 4) and vm.m.u32(a) != theirs and shown < 40:
					print("    diff brain %d +0x%x: 0x%08x vs game 0x%08x" % [k + 1, o, vm.m.u32(a), theirs])
					shown += 1
	n = 0                                              # at most 400 words of the globals
	var gpos := 0
	for r in cap.global_ranges:
		var lo := int(r[0])
		var hi := int(r[1])
		for o in range(lo, hi, 4):
			var a := o + int(cap.data_shift)
			var g := gb.decode_u32(gpos + o - lo)
			if vm.m.has(a, 4) and vm.m.u32(a) != g and n < 400:
				print("    diff global 0x%x: 0x%08x vs game 0x%08x" % [o, vm.m.u32(a), g])
				n += 1
		gpos += hi - lo


static func _bit(v: int) -> int:
	for i in 64:
		if v == 1 << i:
			return i
	return -1


static func _cap_u32(blob: PackedByteArray, ranges: Array, off: int) -> int:
	var pos := 0
	for r in ranges:
		var lo := int(r[0])
		var hi := int(r[1])
		if off >= lo and off + 4 <= hi:
			return blob.decode_u32(pos + off - lo)
		pos += hi - lo
	return 0


static func _cap_f32(blob: PackedByteArray, ranges: Array, off: int) -> float:
	var pos := 0
	for r in ranges:
		var lo := int(r[0])
		var hi := int(r[1])
		if off >= lo and off + 4 <= hi:
			return blob.decode_float(pos + off - lo)
		pos += hi - lo
	return 0.0
