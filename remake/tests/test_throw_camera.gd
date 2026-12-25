extends SceneTree
## Tests of remake/engine/throw_camera.gd (the director's throw camera, slot type 12, its fader and the MotionCamera) and
## remake/engine/camera_blend.gd (the root's blend FUN_00135808), both ported from the code only: synthetic worlds check the
## behaviour the code describes (no capture has a throw or two weighted sub-cameras).
##
##   godot --headless --path remake --script res://tests/test_throw_camera.gd
##
## With SC3_A3_DIR the event camera (mode 0xf, command 4014, slot type 17) plays a3/0001's camera chunk 2 (format 1: the
## records' target, eye in mm, fov in radians, roll), frame by frame.
## With SC3_INTRO_CAPTURE (`tools/intro_capture.py`'s capture of a Standard bout's start, `intro_standard2.json`: per frame the
## phase, its time, the director's mode and the 8 sub-cameras' weights, sub-camera 3's words and slot 3) the round intro's
## weights and the great camera's eye are compared frame by frame.
## With SC3_TRACK_CAPTURE (`tools/track_capture.py`'s captures, comma-separated) the stage intros' and panoramas' keys of the viewer
## assets' own tracks equal the game's on the captured instance motion.
## With SC3_A4_DIR the stage intro plays a real a4 camera track (0103, stage 0102's K + 1) through the director's track slot
## and the MotionCamera: every frame's eye and target must be the file's (stage-geometry.md 7), looped.

const TRACK_FILES := 116                  # the camera track files of the DVD's arenas (a4: slots K + 1 and K + 3)
const ROOT := 0x100000
const SUBS := 0x110000                    # sub-camera k at SUBS + 0x400 k
const FADER := 0x130000
const THROW := 0x131000
const KEYS := 0x140000
const MATS := 0x150000                    # the fighters' matrix arrays

const TORN := 0.05                                      # the share of a track capture's frames read half written, one step of the motion off

var failures := 0


func _init() -> void:
	_blend()
	_blend_view()
	_task_view()
	_start()
	_track_sets()
	_intro_track()
	_great()
	_round_intro()
	_showcase_start()
	_round_start()
	_replay_views()
	_ring_view()
	_vs_view()
	_victory_view()
	_other_modes()
	_track_types()
	_track_in_the_scene()
	if OS.get_environment("SC3_TRACK_CAPTURE") != "":
		for path in OS.get_environment("SC3_TRACK_CAPTURE").split(","):
			_tracks_capture(path)
	_intro_to_bout()
	_event_track()
	_bout_variants()
	_free_camera()
	_orbit()
	_track()
	_fade_from_nothing()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Views, root, 8 attention-like sub-cameras, the slot table with the fader (slot 8) and the throw slot (3), two fighters.
func _world() -> EeMem:
	var m := EeMem.new()
	m.alloc(BoutCamera.g(CameraDirector.VIEWS), 0x80)
	m.w32(BoutCamera.g(CameraDirector.VIEWS) + 0x10, ROOT)
	m.alloc(ROOT, 0x320)
	for k in 8:
		var c := SUBS + 0x400 * k
		m.alloc(c, 0x400)
		m.w32(ROOT + 0xf8 + 4 * k, c)
		for kv in [[4, 617.68], [0x78, 1.0], [0x7c, 1.0], [0x74, 1.0], [0x60, 3.0], [0x110, 3.0], [0x178, -0.25], [0x17c, 0.25],
				[0x1a8, 0.5], [0x1ac, 250.0]]:
			m.wf(c + kv[0], kv[1])
	m.wf(SUBS + 0x8c, 1.0)                        # the GameCamera holds the view
	m.alloc(BoutCamera.g(CameraDirector.SLOTS), 0x1d94)   # up to the views object 0x445820
	m.w32(BoutCamera.g(CameraDirector.SLOTS) + ThrowCamera.POINTERS + 4 * ThrowCamera.FADER_SLOT, FADER)
	m.alloc(FADER, 0x100)
	m.w32(FADER + 0xa4, 1)
	m.alloc(THROW, 0x340)
	m.alloc(BoutCamera.g(0x4435a0), 0x20)
	m.w32(BoutCamera.g(ThrowCamera.ACTIVE), 1)
	m.w32(BoutCamera.g(ThrowCamera.ENABLED), 1)
	m.alloc(BoutCamera.g(0x419d00), 0x140)
	m.alloc(BoutCamera.g(0x399500), 0x100)
	m.wf(BoutCamera.g(BoutCamera.STEP), 1.0)
	m.alloc(BoutCamera.g(0x445870), 0x10)
	for side in 2:
		var fi: int = [BoutCamera.P1, BoutCamera.P2][side]
		m.alloc(fi, 0x5c00)
		m.w8(fi + BoutCamera.F_SIDE, side)
		m.w32(fi + 0x22cc, [BoutCamera.P2, BoutCamera.P1][side])
		m.wf(fi + BoutCamera.F_BODY, -1.0 if side == 0 else 1.0)
		m.w8(fi + ThrowCamera.F_THROWING, 1)
		m.alloc(MATS + 0x400 * side, 0x400)              # the fighter's matrix array (zero heights)
		m.w32(fi + CameraDirector.F_OBJ, MATS + 0x400 * side)
	return m


func _blend() -> void:
	var m := _world()
	var a := SUBS
	var b := SUBS + 0x400 * 3
	for kv in [[a + 0x10, 1.0], [a + 0x120, 0.02], [a + 0x124, 0.1], [b + 0x10, 3.0], [b + 0x120, 0.06], [b + 0x124, 0.3],
			[b + 0x8c, 0.0]]:
		m.wf(kv[0], kv[1])
	check(CameraBlend.blend(m, ROOT), "one weighted sub-camera blends")
	var rc := ROOT + CameraBlend.CAM
	check(is_equal_approx(m.f32(ROOT + 0x10), 1.0) and absf(m.f32(rc + 0x124) - 0.1) < 1e-5 and absf(m.f32(rc + 0x120) - 0.02) < 1e-5
			and is_equal_approx(m.f32(ROOT), 617.68), "weight 1: the root is that sub-camera (%f %f)" % [m.f32(rc + 0x120), m.f32(rc + 0x124)])
	m.wf(a + 0x8c, 0.5)
	m.wf(b + 0x8c, 0.5)
	CameraBlend.blend(m, ROOT)
	check(is_equal_approx(m.f32(ROOT + 0x10), 2.0) and absf(m.f32(rc + 0x124) - 0.2) < 2e-3 and absf(m.f32(rc + 0x120) - 0.04) < 2e-3,
			"half and half: eye between, angles slerped about halfway (the yaw in the pitched frame) (%f %f)" % [m.f32(rc + 0x120), m.f32(rc + 0x124)])
	m.w32(ROOT + CameraBlend.SHAKE_ON, 1)
	m.wf(ROOT + CameraBlend.SHAKE + 4, 0.1)
	CameraBlend.blend(m, ROOT)
	check(m.f32(ROOT + 0x14) == 0.0, "the shake leaves the root's eye (%f)" % m.f32(ROOT + 0x14))   # camera_shake2.json
	var t := CameraBlend.transform(m, ROOT)
	check(t.origin.is_equal_approx(Vector3(2.0, 0.1, 0.0)), "the drawn view starts at the blended eye lifted by the shake")
	# FUN_00132138: y x X x Z(roll) with z ahead, so a positive roll lifts the picture's left axis by sin(roll) cos(pitch)
	# (regression 2026-12-25: the port rolled the other way; test_ending.gd holds it to the game's frames)
	m.wf(rc + 0x128, 0.05)
	m.wf(rc + 0xd8, 0.03)                                  # the view offsets add to the roll and the pitch
	var pitch := m.f32(rc + 0x120)
	m.wf(rc + 0xd0, 0.01)
	t = CameraBlend.transform(m, ROOT)
	check(absf(-t.basis.x.y - sin(0.08 * TAU) * cos((pitch + 0.01) * TAU)) < 1e-3, "the roll lifts the left axis (%f)" % -t.basis.x.y)
	check(absf(t.basis.z.y - CameraBlend.view_of(Vector3.ZERO, pitch + 0.01, 0.0, 0.0).basis.z.y) < 1e-5, "the roll keeps the view's direction, the offset pitches it")
	for at in [0xd0, 0xd8, 0x128]:
		m.wf(rc + at, 0.0)


## The eye and the view tasks make themselves: the sub-cameras' own eyes by their weights (FUN_00135d60, never shaken) and the
## heaviest one's goal angles (FUN_00136030 .. 70), not the root's blend.
func _task_view() -> void:
	var m := _world()
	for kv in [[SUBS + 0x10, 1.0], [SUBS + 0x40, 0.02], [SUBS + 0x44, 0.1], [SUBS + 0x8c, 0.25], [SUBS + 0xc00 + 0x10, 3.0],
			[SUBS + 0xc00 + 0x40, 0.06], [SUBS + 0xc00 + 0x44, 0.3], [SUBS + 0xc00 + 0x48, 0.01], [SUBS + 0xc00 + 0x8c, 0.75]]:
		m.wf(kv[0], kv[1])
	m.w32(ROOT + CameraBlend.SHAKE_ON, 1)
	m.wf(ROOT + CameraBlend.SHAKE + 4, 0.1)
	CameraBlend.blend(m, ROOT)
	check(CameraBlend.heaviest(m, ROOT) == 3, "the heaviest sub-camera")
	var v := CameraBlend.task_view(m, ROOT)
	check(v.origin.is_equal_approx(Vector3(2.5, 0.0, 0.0)), "the tasks' eye: by the weights, without the shake (%s)" % v.origin)
	check(v.basis.is_equal_approx(CameraBlend.view_of(Vector3.ZERO, 0.06, 0.3, 0.01).basis), "the tasks' view: the heaviest sub-camera's goals")
	m.wf(SUBS + 0x8c, 0.75)
	check(CameraBlend.heaviest(m, ROOT) == 0, "of two equal weights the first")


func _orbit() -> void:
	var m := _world()
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	var o := THROW
	m.w32(o + 0x10, 1)
	m.w32(o + 0x338, BoutCamera.P1)
	m.w32(o + 0x328, 5)
	m.wf(o + 0x304, 70.0)
	m.w32(o + 0x334, 0x400 | 0x2000)
	m.wf(o + 0x2d8, 0.01)
	m.wf(o + 0x2cc, 0.0)
	m.wf(o + 0x2ec, 0.1)
	m.wf(o + 0x2e0, -0.1)
	m.wf(o + 0x2f8, 0.3)
	m.wf(o + 0x300, 4.0)
	m.wf(o + 0x2d0, 2.5)
	m.wf(o + 0x2dc, 0.1)
	m.w32(o + 0x2c4, 1)
	m.w32(SUBS + 0x2e8, BoutCamera.P1)
	for i in 3:
		m.wf(SUBS + 0x50 + 4 * i, [0.5, 1.0, -0.5][i])
	var cam := SUBS + 0x400 * 3
	var peak := 0.0
	for i in 36:                                  # frames 1 .. 36: the fade in starts at 5 and takes 30
		tc.step(o)
		tc.fader_step()
		peak = maxf(peak, tc.weight(3))
	check(m.s32(o + 0x324) == 1 and tc.weight(3) == 1.0 and tc.weight(0) == 0.0, "the start fades sub-camera 3 in over 30 frames")
	check(is_equal_approx(m.f32(cam + 0x40), 0.1) and Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
			.is_equal_approx(Vector3(0.5, 1.0, -0.5)), "pitch clamped to its range, aimed at the GameCamera's target")
	check(m.f32(o + 0x2d8) == 0.0 and m.f32(o + 0x2fc) >= ThrowCamera.NEAR_YAW, "the yaw swings past the base and stops (%f)" % m.f32(o + 0x2fc))
	check(m.f32(o + 0x300) < 4.0 and m.f32(o + 0x300) > 2.5, "the distance eases toward its goal (%f)" % m.f32(o + 0x300))
	for i in 40:
		tc.step(o)
		tc.fader_step()
	check(m.s32(o + 0x318) == 0xffff and m.s32(BoutCamera.g(ThrowCamera.ACTIVE)) == 0 and m.u32(FADER + 0xa4) == 0,
			"the end hands back and clears the throw camera")
	check(tc.weight(0) == 1.0 and tc.weight(3) == 0.0, "the GameCamera has the view again (%f %f)" % [tc.weight(0), tc.weight(3)])


func _track() -> void:
	var m := _world()
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	var o := THROW
	var cam := SUBS + 0x400 * 7
	ThrowCamera.motion_init(m, cam)
	m.alloc(KEYS, 0x200)
	m.w16(KEYS + 4, 3)                            # format 2: one segment of 3 keys (0x28 bytes, millimetres)
	for i in 3:
		var k := KEYS + 0x28 * i
		for j in 3:
			m.wf(k + 0x20 + 4 * j, [0.0, 1000.0, 0.0][j])
			m.wf(k + 0x2c + 4 * j, [1000.0 * i, 1500.0, 3000.0][j])
		m.wf(k + 0x38, 40.0)
	m.w32(FADER + 0xb0, KEYS)
	m.w32(o + 0x10, 1)
	m.w32(o + 0x318, 1)
	m.w32(o + 0x84, 2)
	m.w32(o + 0x20, 7)
	m.w32(o + 0x338, BoutCamera.P1)
	m.wf(o + 0x304, 100.0)
	m.wf(o + 0x31c, 10.0)
	m.wf(o + 0x320, 10.0)
	m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 1)
	tc.step(o)
	tc.fader_step()
	tc.motion_step(cam)
	var eye := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	check(eye.is_equal_approx(Vector3(0.0, 1.5, 3.0)) and m.f32(o + 4) == 1.0,
			"frame 0: key 0's eye, the opponent's place taken after the keys (%s)" % eye)
	check(m.f32(cam + 0x50) == 0.0 and is_equal_approx(m.f32(cam + 0x54), 1.0), "key 0's target")
	check(absf(BoutCamera.new(m, cam).fov() - 2.0 * rad_to_deg(atan(224.0 * tan(deg_to_rad(20.0)) / (320.0 * 1.0266667)))) < 0.01,
			"the key's 40-degree horizontal fov sets the projection, shown over the y focal pr x 1.0267 (%f)" % BoutCamera.new(m, cam).fov())
	m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 2)
	tc.step(o)
	tc.motion_step(cam)
	check(is_equal_approx(m.f32(cam + 0x10), 1.0 + 1.0) and m.f32(cam + 0x50) == 1.0,
			"frame 1: key 1's eye beside the opponent (%f)" % m.f32(cam + 0x10))
	for i in 5:
		tc.fader_step()
	m.w32(BoutCamera.g(ThrowCamera.ACTIVE), 0)
	tc.step(o)
	check(m.s32(o + 0x324) == 4 and tc.tasks.size() == 2, "losing the throw fades sub-camera 7 out, the GameCamera in (%d)" % tc.tasks.size())
	for i in 20:
		tc.tasks_step()
	check(tc.weight(0) == 1.0 and tc.weight(7) == 0.0 and tc.tasks.is_empty(), "the tasks fade back to the GameCamera")


## A fade with every weight 0: the game divides each weight by their sum without a test and the EE's 0 / 0 is the largest float, so
## the others show 1 until the end (throw_track1.json's first take, a bout without a round intro).
func _fade_from_nothing() -> void:
	var m := _world()
	var tc := ThrowCamera.new(CameraDirector.new(m))
	m.wf(SUBS + 0x8c, 0.0)
	tc.fade(ThrowCamera.MOTION_VIEW, 0, 15)
	for i in 3:
		tc.fader_step()
	check(tc.weight(0) == 1.0 and tc.weight(3) == 1.0 and absf(tc.weight(ThrowCamera.MOTION_VIEW) - 0.0432273) < 1e-6,
			"0 of 0 weighs 1 (%f, %f)" % [tc.weight(0), tc.weight(ThrowCamera.MOTION_VIEW)])
	for i in 12:
		tc.fader_step()
	check(tc.weight(0) == 0.0 and tc.weight(ThrowCamera.MOTION_VIEW) == 1.0, "the end leaves the new camera alone")


## With the GameCamera alone the blended view is the GameCamera's own (eye and view direction).
func _blend_view() -> void:
	var m := _world()
	var gc := SUBS
	var c := BoutCamera.new(m, gc)
	for kv in [[0x50, 0.3], [0x54, 1.1], [0x58, -0.4], [0x60, 4.2], [0x40, 0.03], [0x44, 0.17], [0x48, 0.0]]:
		m.wf(gc + kv[0], kv[1])
	for i in 3:
		c._base()
	c.eye()
	CameraBlend.blend(m, ROOT)
	var a := c.transform()
	var b := CameraBlend.transform(m, ROOT)
	check(a.origin.is_equal_approx(b.origin) and a.basis.z.dot(b.basis.z) > 0.99999,
			"weight 1: the blend shows the GameCamera's view (%s / %s)" % [a.basis.z, b.basis.z])


## FUN_0021aad8 / FUN_0021d7d0: the command's arguments, the start delay, the orbit's flags and limits from the GameCamera.
func _start() -> void:
	check(ThrowCamera.command_args(PackedInt32Array([47, 0x5122, 0x3022, 20])) == [0x51223022, 20]
			and ThrowCamera.command_args(PackedInt32Array([47])) == [0, 15], "command 47: flags hi / lo, the delay")
	var m := _world()
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	m.w32(SUBS + 0x2e8, BoutCamera.P2)                     # the GameCamera's fighters (flag 0x800 reads the left one's side)
	m.w32(SUBS + 0x2ec, BoutCamera.P1)
	m.wf(BoutCamera.P1 + ThrowCamera.F_LENGTH, 120.0)
	m.wf(SUBS + 0x44, 0.2)
	m.wf(SUBS + 0x60, 12.0)
	check(tc.start(BoutCamera.P1, 0x3 | 0x2000, 30), "the command arms the throw camera")
	var o := tc.slot_object(ThrowCamera.THROW_SLOT)
	check(m.s32(o + 0x328) == 15 and m.s32(o + 0x318) == 0 and m.s32(o + 0x324) == 0 and m.f32(o + 0x304) == 120.0,
			"the orbit, starting at most 15 frames in, ending with the motion")
	check(m.u32(o + 0x334) == ThrowCamera.PRESETS[0], "bit 0 picks a preset among bits 1..8 (%x)" % m.u32(o + 0x334))
	check(is_equal_approx(m.f32(o + 0x300), ThrowCamera.DIST_RANGE[1]) or m.f32(o + 0x300) <= 10.765, "distance within 3.5 .. 10.765")
	check(m.s32(BoutCamera.g(ThrowCamera.ACTIVE)) == 1, "the throw belongs to P1")
	m.wf(BoutCamera.P1 + ThrowCamera.F_LENGTH, 60.0)
	tc.start(BoutCamera.P1, 0, 0)
	check(m.s32(o + 0x324) == 4, "a motion under 90 frames gets no throw camera")


## Phase 4's views (regression: view 1 was an AttentionCamera reset onto the origin, which left the fighters out of the idle
## replay; the game's is the battle's type-6 GameCamera turned to the winner, checked live in work/captures/replay_live3.json):
## view 1 a side GameCamera alone (weight 1, view 0 0) on the winner's side, its target three quarters of the way from the winner
## to the loser (kk = +0x284 / 4 + 0.5; live 0.756 at phase-4 frame 191) where the plain GameCamera takes the midpoint;
## view 5 the pad camera with its drawn pitch / distance, weight 0, under the pad (+0x148) for a human winner only.
func _replay_views() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	for kv in [[BoutCamera.P1, -3.0], [BoutCamera.P2, 1.0]]:     # P1 (the winner) at x -3, P2 at x 1
		m.wf(kv[0] + BoutCamera.F_BODY, kv[1])
		m.wf(kv[0] + BoutCamera.F_CAM_POINT, kv[1])
	BoutCamera.new(m, tc.d.view(0)).reset()
	var cam := tc.replay_start(true, 0x180000, func() -> float: return 0.5, BoutCamera.P1)
	var still := tc.d.view(ThrowCamera.STILL_VIEW)
	check(still == 0x180000 and cam == tc.d.view(ThrowCamera.REPLAY_VIEW) and m.s32(still + 0x20) == BoutCamera.KIND_SIDE
			and m.s32(still + 0x278) == 1 and m.f32(still + 0x284) == 1.0 and m.s32(still + 0x228) == 1,
			"view 1: a GameCamera of the side variant, reset (snap), on side 0 with +0x284 1")
	check(tc.weight(ThrowCamera.STILL_VIEW) == 1.0 and tc.weight(0) == 0.0 and tc.weight(ThrowCamera.REPLAY_VIEW) == 0.0,
			"view 1 alone holds the view")
	check(m.s32(cam + 0x148) == 1 and is_equal_approx(m.f32(cam + 0x60), 3.3) and is_equal_approx(m.f32(cam + 0x40), 0.111111104 - 0.5 * 0.152777776),
			"view 5: a human winner's pad camera, distance r + 2.8, pitch 0.111 - r x 0.153")
	for i in 30:
		tc.still_step()
	var x := m.f32(still + 0x50)
	check(absf(x - (-3.0 + 4.0 * 0.75)) < 1e-4, "view 1's target at 3/4 from the winner (x %f, midpoint -1)" % x)
	check(m.f32(still + 0x14) >= 0.3, "view 1 keeps its eye above the GameCamera's floor (%f)" % m.f32(still + 0x14))
	# view 1 has the bout's GameCamera's order of the fighters (regression: P1 always on the left, so with P2 there it stood on the
	# other side; camera_replay1.json, five changes in a replay)
	for left: int in [BoutCamera.P2, BoutCamera.P1]:
		m.w32(tc.d.view(0) + 0x2e8, left)
		tc.still_step()
		check(m.u32(still + 0x2e8) == left and m.u32(still + 0x2ec) == BoutCamera.P1 + BoutCamera.P2 - left,
				"view 1's order is view 0's (%x)" % m.u32(still + 0x2e8))
	# at its stops the pitch stands (regression: it rocked by 1/300 a frame)
	for stop: Array in [[0x3ccccccc, FighterMotion.PAD_DOWN], [0x3df5c28f, FighterMotion.PAD_UP]]:
		m.w32(cam + 0x40, stop[0])
		m.wf(cam + 0x180, 0.0)
		m.wf(cam + 0x14, 1.0)
		tc.replay_control(cam, stop[1])
		check(m.f32(cam + 0x180) == 0.0 and m.u32(cam + 0x40) == stop[0], "the pitch stands at its stop %x" % stop[0])
	var cpu := tc.replay_start(false, 0x180000, func() -> float: return 0.5, BoutCamera.P2)
	check(m.s32(cpu + 0x148) == 0 and m.s32(tc.d.view(ThrowCamera.STILL_VIEW) + 0x278) == 2,
			"the computer's win: view 5 without the pad, view 1 on side 1")


## Phase 0x1c's view 5 (FUN_001aa100; regression: the phase was not ported): alone with weight 1, pitch -0.0222, the target
## 1.5 m over Night Terror, 7 m away, the yaw 1/36 turn back of his direction from the centre and 0.1 degree more a frame.
func _ring_view() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	FighterMotion.put(m, BoutCamera.P2, Vector3(3.6, 0.0, 4.8), 0.0)
	var cam := tc.ring_return_start(0x180000, BoutCamera.P2)
	tc.ring_return_step(BoutCamera.P2, 0)
	check(cam == tc.d.view(ThrowCamera.REPLAY_VIEW) and tc.weight(ThrowCamera.REPLAY_VIEW) == 1.0 and tc.weight(0) == 0.0
			and tc.weight(1) == 0.0, "view 5 alone")
	check(m.f32(cam + 0x50) == EeMem.f(3.6) and m.f32(cam + 0x54) == 1.5 and m.f32(cam + 0x58) == EeMem.f(4.8)
			and m.f32(cam + 0x60) == 7.0, "the target 1.5 m over him, 7 m away")
	var yaw0 := m.f32(cam + 0x44)
	var dir := FightStart.atan2_turns(-3.6, -4.8)
	check(absf(yaw0 - (dir - 0.027777776)) < 1e-5, "frame 0: the yaw 1/36 turn back of his direction (%f)" % yaw0)
	tc.ring_return_step(BoutCamera.P2, 36)
	check(absf(m.f32(cam + 0x44) - (yaw0 + 0.01)) < 1e-5, "frame 36: 3.6 degrees on (%f)" % m.f32(cam + 0x44))


## The battle load's VS camera (FUN_001a7e30's counter 0; regression: the port drew the picture over the fighters with the bout's
## camera): the director's mode 4, then view 5 alone with weight 1 aimed at (0, 2.27, 0) with pitch / yaw / roll 0 from 1.43 m:
## its eye 1.43 m before the target on +z, looking down -z, the vertical field of view 2 atan(224 / 617.68).
func _vs_view() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	tc.set_weight(ThrowCamera.ORBIT_VIEW, 0.5)
	var cam := tc.vs_start(ROOT, SUBS, 0x180000)
	tc.d.camera_step(cam)
	CameraBlend.blend(m, ROOT)
	check(cam == tc.d.view(ThrowCamera.REPLAY_VIEW) and tc.weight(ThrowCamera.REPLAY_VIEW) == 1.0 and tc.weight(0) == 0.0
			and tc.weight(ThrowCamera.ORBIT_VIEW) == 0.0, "view 5 alone")
	check(m.f32(cam + 0x54) == EeMem.f(2.27) and m.f32(cam + 0x60) == EeMem.f(1.43) and m.f32(cam + 0x40) == 0.0
			and m.f32(cam + 0x44) == 0.0, "the target 2.27 m up, 1.43 m away, angles 0")
	var xf := CameraBlend.transform(m, ROOT)
	check(xf.origin.distance_to(Vector3(0, 2.27, 1.43)) < 1e-3 and (-xf.basis.z).distance_to(Vector3(0, 0, -1)) < 1e-3,
			"the eye at (0, 2.27, 1.43) looking down -z (%s, %s)" % [xf.origin, -xf.basis.z])
	check(absf(CameraBlend.fov(m, ROOT) - SelectPreview.fov_degrees()) < 1e-3, "the projection's field of view (%f)" % CameraBlend.fov(m, ROOT))


## Phase 5's victory camera (director mode 10, FUN_00220778 case 10; regression: it was not ported and phase 5 kept the bout's
## cameras): view 5 a fresh AttentionCamera alone (+0x68 0.55, +100 = 2, +0x148 1 again after the reset), slot 5 a type-8 slot
## on the fighter with the id's record (the table + 0x34 id), ids above 0x13 -> 1, id 0 drawn; its first step starts the
## camera from the record (distance +0x14) and eases the distance toward +0x18 at +8.
func _victory_view() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var fi := BoutCamera.P1
	m.wf(fi + CameraDirector.F_YAW, 0.25)
	var o := tc.victory_start(0x180000, fi, 7)
	var cam := tc.d.view(ThrowCamera.VICTORY_SLOT)
	var tab := BoutCamera.g(ThrowCamera.VICTORY_RECORDS_AT)
	var slots := BoutCamera.g(CameraDirector.SLOTS)
	check(o == CameraDirector.slot(ThrowCamera.VICTORY_SLOT) and tc.slot_object(ThrowCamera.VICTORY_SLOT) == o
			and m.s32(slots + 4 * ThrowCamera.VICTORY_SLOT) == ThrowCamera.RECORD_TYPE and m.u32(o + 0x10) == 1,
			"slot 5 becomes an active type-8 slot")
	check(m.u32(o + 0x1c) == fi and m.s32(o + 0x20) == 7 and m.u32(o + 0x18) == tab + 7 * ThrowCamera.VICTORY_RECORD_SIZE
			and m.s32(o) == 0, "the slot holds the fighter, the id and its record (FUN_0021bc40)")
	var r7 := tab + 7 * ThrowCamera.VICTORY_RECORD_SIZE
	check(m.s32(r7) == 5 and m.f32(r7 + 4) == EeMem.f(0.06) and m.f32(r7 + 0x14) == 5.0 and m.f32(r7 + 0x18) == 1.5
			and m.u32(r7 + 0x24) == 0x3ef1c71c and m.s32(tab + 11 * ThrowCamera.VICTORY_RECORD_SIZE) == 1,
			"the records in the memory (record 7: slot 5, rates 0.06, distance 5 -> 1.5; record 11: slot 1)")
	check(cam == 0x180400 and tc.weight(ThrowCamera.VICTORY_SLOT) == 1.0 and tc.weight(0) == 0.0
			and tc.weight(ThrowCamera.ORBIT_VIEW) == 0.0, "view 5 alone with the weight 1")
	check(m.f32(cam + 0x68) == EeMem.f(CameraDirector.EYE_FLOOR) and m.s32(cam + 100) == 2 and m.s32(cam + 0x148) == 1,
			"view 5: the eye floor 0.55 (mode 2), +0x148 set again by the reset")
	check(m.s32(BoutCamera.g(ThrowCamera.DIRECTOR_MODE)) == 10 and m.s32(BoutCamera.g(ThrowCamera.FADE_OVERRIDE)) == 2,
			"the director's mode 10, DAT_00445874 = 2")
	tc.d.record_step(o)
	check(m.s32(o) == 1 and absf(m.f32(cam + 0x60) - (5.0 + (1.5 - 5.0) * 0.008)) < 1e-5 and m.f32(cam + 0x40) == 0.0,
			"the first step: from the record's distance 5 toward 1.5 at 0.008, the pitch 0 (%f)" % m.f32(cam + 0x60))
	tc.d.camera_step(cam)
	tc.victory_step(o)
	check(m.s32(o) == 2, "victory_step steps the slot (frame %d)" % m.s32(o))
	o = tc.victory_start(0x180000, fi, 0x14)
	check(m.s32(o + 0x20) == 1 and m.u32(o + 0x18) == tab + ThrowCamera.VICTORY_RECORD_SIZE, "an id above 0x13 is 1")
	o = tc.victory_start(0x180000, fi, 0)
	check(m.s32(o + 0x20) >= 1 and m.s32(o + 0x20) <= 0x12, "id 0 draws 1 .. 0x12 (%d)" % m.s32(o + 0x20))


## FUN_0021d530: a throw with flags 0x8001 plays its track from the fighter's camera sets (KH11 chunk 2 layout).
func _track_sets() -> void:
	var m := _world()
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var c := 0x150000
	m.alloc(c, 0x400)
	var offs := [0x14, 0x14 + 0x7c, 0x14 + 0x7c + 0x48, 0x14 + 0x7c + 0x48 + 0x20 + 3 * 0x28]
	m.w32(c, 3)
	for k in 4:
		m.w32(c + 4 + 4 * k, offs[k])
	var rec: int = c + offs[0]
	m.w16(rec + 0x34, 0)
	m.w16(rec + 0x38, 8)
	m.w16(rec + 0x3a, 6)
	var choice: int = c + offs[1]
	m.w16(choice + 2, 0)
	m.w16(choice + 0x18, 1)
	m.w16(choice + 0x20, 0)
	var keys: int = c + offs[2]
	m.w16(keys + 4, 3)
	for i in 3:
		for j in 3:
			m.wf(keys + 0x20 + 0x28 * i + 4 * j, [0.0, 1000.0, 0.0][j])
			m.wf(keys + 0x2c + 0x28 * i + 4 * j, [500.0 * i, 1600.0, -2500.0][j])
		m.wf(keys + 0x38 + 0x28 * i, 45.0)
	m.w32(BoutCamera.P1 + ThrowCamera.F_CAMERAS, c)
	m.w32(SUBS + 0x2e8, BoutCamera.P1)
	check(tc.start(BoutCamera.P1, 0x8001, 0), "the command arms the track")
	var o := tc.slot_object(ThrowCamera.THROW_SLOT)
	check(m.s32(o + 0x318) == 1 and m.s32(o + 0x20) == ThrowCamera.MOTION_VIEW and m.s32(o + 0x324) == 0
			and m.f32(o + 0x31c) == 8.0 and m.f32(o + 0x320) == 6.0 and m.f32(o + 0x304) == 3.0,
			"track 0 chosen: sub-camera 2, its fades and 3 frames")
	m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 1)
	tc.step(o)
	var cam := ROOT + 0x1400
	tc.motion_step(cam)
	check(Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18)).is_equal_approx(Vector3(0.0, 1.6, -2.5)),
			"the MotionCamera stands on key 0")
	tc.fader_step()
	check(m.s32(tc.slot_object(ThrowCamera.FADER_SLOT) + 0x70) == ThrowCamera.MOTION_VIEW, "the fader brings sub-camera 2 in")
	m.w32(BoutCamera.P1 + ThrowCamera.F_CAMERAS, 0)
	tc.start(BoutCamera.P1, 0x8001, 0)
	check(m.s32(o + 0x324) == 4, "without camera sets the throw has no camera")


## The director's stage intro (type 3) on real a4 track files: 0103 (one block) and 0781 (four blocks: the segments).
func _intro_track() -> void:
	var dir := OS.get_environment("SC3_A4_DIR")
	if dir == "":
		print("intro track test skipped (set SC3_A4_DIR)")
		return
	for name in ["0103", "0781"]:
		_intro_file(dir.path_join(name + ".bin"), name)
	_all_tracks(dir)


## Every camera track of the DVD's arenas (the a4 files that are not stage containers: they start with the block count 1 .. 4 and
## hold 24-byte frames, slots K + 1 intro and K + 3 panorama, 116 of them) plays through the director's track slot frame by frame.
func _all_tracks(dir: String) -> void:
	var played := 0
	var names := Array(DirAccess.get_files_at(dir)).filter(func(n: String) -> bool: return n.ends_with(".bin"))
	names.sort()
	for n in names:
		var raw := FileAccess.get_file_as_bytes(dir.path_join(n))
		if not _is_track(raw):
			continue
		_intro_file(dir.path_join(n), n.get_basename(), false)
		played += 1
	print("camera tracks of the arenas: %d played" % played)
	check(played == TRACK_FILES, "all %d camera track files of the arenas were checked (%d)" % [TRACK_FILES, played])


## A track file (a4_parse.parse_track): the type 1 and 1, 2 or 4 blocks (the containers start with their chunk count 11).
static func _is_track(raw: PackedByteArray) -> bool:
	return raw.size() >= 0x48 and raw.decode_u32(0) == 1 and [1, 2, 4].has(raw.decode_u32(4))


func _intro_file(path: String, name: String, verbose := true) -> void:
	var raw := FileAccess.get_file_as_bytes(path)
	check(raw.size() > 0x48, "a4/%s read" % name)
	var frames := []                                   # the file's own frames: [eye, target] (stage-geometry.md 7)
	var block_of := []                                 # the block of each frame
	var at := 0x48
	for b in raw.decode_u32(4):
		var size := raw.decode_u32(8 + 8 * b + 4)
		for i in raw.decode_u32(at + 4):
			var k := at + 0x20 + 24 * i
			frames.append([Vector3(raw.decode_float(k), raw.decode_float(k + 4), raw.decode_float(k + 8)),
					Vector3(raw.decode_float(k + 12), raw.decode_float(k + 16), raw.decode_float(k + 20))])
			block_of.append(b)
		at += size
	var m := _world()
	var file := 0x200000
	m.add(file, raw)
	var o := ThrowCamera.setup_track(m, ROOT, file)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var cam := ROOT + 0x1400
	var bad := 0
	var under := 0                                     # the file's frames whose eye is below the floor (the game lifts it)
	var cuts := 0                                      # the file's frames whose next key is farther than JUMP (the camera shows that key)
	var steps := frames.size() + 20                    # past the end: the loop
	for i in steps:
		m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), i + 1)
		tc.track_slot(o)
		tc.motion_step(cam)
		var gi := i % frames.size()
		var want: Array = frames[gi]
		if gi + 1 < frames.size() and block_of[gi + 1] == block_of[gi]:
			var nx: Array = frames[gi + 1]                # keys farther apart than JUMP cut to the next key instead of blending (_play_keys)
			if want[0].distance_to(nx[0]) > ThrowCamera.JUMP or want[1].distance_to(nx[1]) > ThrowCamera.JUMP:
				want = nx
				if i < frames.size():
					cuts += 1
		var lifted := maxf(want[0].y, 0.0)                 # FUN_0022abd8 keeps the eye above the floor (here y = 0: no ground, FLOOR_HEIGHT 0)
		if lifted != want[0].y and i < frames.size():
			under += 1
		want = [Vector3(want[0].x, lifted, want[0].z), want[1]]
		var eye := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
		var tgt := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
		if not eye.is_equal_approx(want[0]) or not tgt.is_equal_approx(want[1]):
			bad += 1
			if bad <= 3:
				print("  intro frame %d: eye %s / %s target %s / %s" % [i, eye, want[0], tgt, want[1]])
	if verbose or bad > 0 or under > 0 or cuts > 0:
		print("intro track %s: %d frames, %d of %d steps off%s%s" % [name, frames.size(), bad, steps,
				", %d frames with the eye below the floor lifted" % under if under > 0 else "",
				", %d frames cut to the next key" % cuts if cuts > 0 else ""])
	check(bad == 0, "the intro camera plays the a4 track %s frame by frame and loops" % name)


## Director mode 3 (the round end's "great" cameras, slot type 2 FUN_0021b388): sub-camera 3 alone, far across the fighters'
## line, easing to 5.6 m for 119 frames; at frame 60 the GameCamera restarts and the fader (mode 3) hands back over 60 frames.
func _great() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	m.wf(BoutCamera.P2 + BoutCamera.F_BODY + 8, 2.0)       # P2 at (1, 0, 2): the line turns 1/8
	m.wf(BoutCamera.P1 + BoutCamera.F_CAM_POINT + 4, 1.0)
	m.wf(BoutCamera.P2 + BoutCamera.F_CAM_POINT + 4, 1.2)
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	var o := tc.great_start(0)
	var cam := ROOT + 0x1000
	var line := BoutCamera._wrap_half(-0.125)
	check(tc.weight(3) == 1.0 and tc.weight(0) == 0.0 and tc.weight(2) == 0.0, "variant 0: sub-camera 3 alone")
	check(m.f32(cam + 0x60) == 20.0 and absf(m.f32(cam + 0x44) - (line + 0.38)) < 1e-5 and absf(m.f32(cam + 0x54) - 1.1) < 1e-5,
			"variant 0: 20 m away, the line's yaw + 0.38, the camera points' height (%f %f)" % [m.f32(cam + 0x44), m.f32(cam + 0x54)])
	check(m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT) == ThrowCamera.GREAT_TYPE
			and m.s32(o + 0x48) == 0, "slot 3 of type 2, variant 0")
	var fader := tc.slot_object(ThrowCamera.FADER_SLOT)
	var gc := SUBS
	m.w32(gc + 0x2e8, BoutCamera.P2)                       # the GameCamera's fighters before its restart
	m.w32(gc + 0x2ec, BoutCamera.P1)
	var dist := []
	var mode_at_70 := -1
	for i in 130:
		tc.great_step(o)
		tc.fader_step()
		d.camera_step(cam)
		dist.append(m.f32(cam + 0x60))
		if i == 59:
			check(m.u32(gc + 0x2e8) == BoutCamera.P1 and m.s32(gc + 0x298) == 1 and m.s32(fader + 0x7c) == 3
					and m.s32(fader + 0x70) == 0, "frame 60: the GameCamera restarts (P1 left), the fader hands back")
		if i == 69:
			mode_at_70 = m.s32(fader + 0x7c)
	check(dist[0] < 20.0 and dist[118] < dist[117] and dist[119] == dist[118] and dist[129] == dist[118],
			"the distance eases toward 5.6 for 119 frames, then stays (%f %f %f)" % [dist[0], dist[118], dist[129]])
	check(dist[118] > ThrowCamera.GREAT_DIST and dist[118] < 6.0, "... close to 5.6 by then (%f)" % dist[118])
	check(mode_at_70 == 3 and m.s32(fader + 0x7c) == 0 and m.s32(gc + 0x230) == 0, "the fade ends (mode 0, the GameCamera free)")
	check(tc.weight(0) > 0.999 and tc.weight(3) < 0.001,
			"the GameCamera has the view back (the game leaves the last eased share: %f / %f)" % [tc.weight(0), tc.weight(3)])
	# variant 4: the roll eases toward its goal, the yaw stays
	var m4 := _world()
	ThrowCamera.setup_bout(m4, ROOT, SUBS)
	var tc4 := ThrowCamera.new(CameraDirector.new(m4))
	var o4 := tc4.great_start(4)
	m4.wf(cam + 0x48, 0.1)
	var yaw4 := m4.f32(cam + 0x44)
	check(absf(m4.f32(cam + 0x60) - 22.2) < 1e-5 and absf(m4.f32(cam + 0x40) - 0.04) < 1e-6, "variant 4: 22.2 m, pitch 0.04")
	for i in 10:
		tc4.great_step(o4)
	check(m4.f32(cam + 0x44) == yaw4 and m4.f32(cam + 0x48) < 0.1 and m4.f32(cam + 0x48) > 0.06,
			"variant 4: the roll eases at 0.04, the yaw stays (%f)" % m4.f32(cam + 0x48))
	# Regression: the easing rounded to nearest; the EE's product rounds toward zero and its sums run as add.s, which
	# intro_standard2.json shows bit for bit (step 10's distance and step 31's pitch differ by an ulp with nearest).
	check(m4.f32(cam + 0x60) == EeMem.f(18.48706817626953), "variant 4: step 10's distance is the game's (%.9f)" % m4.f32(cam + 0x60))
	for i in 21:
		tc4.great_step(o4)
	check(m4.f32(cam + 0x40) == EeMem.f(0.015591511502861977) and m4.f32(cam + 0x60) == EeMem.f(13.172706604003906),
			"variant 4: step 31's pitch and distance are the game's (%.9f %.9f)" % [m4.f32(cam + 0x40), m4.f32(cam + 0x60)])


## Phase 1's frame 0 in a player's bout (ThrowCamera.round_intro): a running throw camera ends, the fade tasks' override is 1 and
## mode 3 puts the great camera alone on sub-camera 3; from frame 60 the fader hands the view back over 60 frames, the last eased
## shares (0.9993 / 0.0007) stay, and phase 2's mode 4 (setup_bout keeping sub-camera 0's weight) drops sub-camera 3's.
## Regression: the viewer ran mode 4 from phase 1's frame 0 (no great camera); live capture intro_standard1.json.
func _round_intro() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	m.wf(BoutCamera.P2 + BoutCamera.F_BODY + 8, 2.0)
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	var fader := tc.slot_object(ThrowCamera.FADER_SLOT)
	m.w32(BoutCamera.g(ThrowCamera.ACTIVE), 1)            # a throw camera still running at the round's end
	m.w32(fader + 0xa4, 1)
	var o := tc.round_intro()
	check(m.s32(BoutCamera.g(ThrowCamera.ACTIVE)) == 0 and m.s32(fader + 0xa4) == 0
			and m.s32(BoutCamera.g(ThrowCamera.FADE_OVERRIDE)) == 1, "round intro: the throw ends, the fade override 1")
	check(m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT) == ThrowCamera.GREAT_TYPE
			and m.s32(BoutCamera.g(ThrowCamera.DIRECTOR_MODE)) == 3, "round intro: the director's mode 3, slot 3 the great camera")
	check(tc.weight(ThrowCamera.ORBIT_VIEW) == 1.0 and tc.weight(0) == 0.0, "round intro: sub-camera 3 alone")
	var w0 := []
	var w3 := []
	for t in ThrowCamera.GREAT_BACK * 2:
		tc.great_step(o)
		tc.fader_step()
		tc.tasks_step()
		d.camera_step(d.view(ThrowCamera.ORBIT_VIEW))
		w0.append(tc.weight(0))
		w3.append(tc.weight(ThrowCamera.ORBIT_VIEW))
	var bad := 0
	for t in w0.size():
		var n := clampi(t - (ThrowCamera.GREAT_BACK - 1), 0, ThrowCamera.GREAT_BACK - 1)
		var want := (1.0 - cos(PI * n / ThrowCamera.GREAT_BACK)) / 2.0
		if absf(w0[t] - want) > 1e-5 or absf(w3[t] - (1.0 - want)) > 1e-5:
			bad += 1
			if bad <= 3:
				print("  round intro frame %d: weights %f / %f, want %f" % [t, w0[t], w3[t], want])
	check(bad == 0, "round intro: sub-camera 3 alone to frame 59, then the eased shares to 0.9993 at 118, kept at 119")
	check(absf(w0[60] - 0.000685) < 1e-5 and absf(w0[118] - 0.999315) < 1e-5, "round intro: the captured ends (%f %f)" % [w0[60], w0[118]])
	ThrowCamera.setup_bout(m, ROOT, SUBS, true)
	check(tc.weight(0) == w0[119] and tc.weight(ThrowCamera.ORBIT_VIEW) == 0.0 and tc.weight(ThrowCamera.MOTION_VIEW) == 0.0,
			"phase 2's mode 4 keeps the GameCamera's 0.9993 and drops sub-camera 3's share (%f)" % tc.weight(0))
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	check(tc.weight(0) == 1.0, "the viewer's own set-up gives the GameCamera 1")
	var path := OS.get_environment("SC3_INTRO_CAPTURE")
	if path == "":
		return
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var seen := 0
	var off := 0
	for fr in frames:
		if int(fr.phase) != 1 or int(fr.director) != 3 or int(fr.time) < 0 or int(fr.time) >= w0.size():
			continue
		var got := {}
		for sub in fr.subs:
			got[int(sub[0])] = float(sub[3])
		seen += 1
		var t := int(fr.time)
		if absf(float(got.get(0, 0.0)) - w0[t]) > 1e-4 or absf(float(got.get(3, 0.0)) - w3[t]) > 1e-4:
			off += 1
			if off <= 3:
				print("  intro capture t %d: game %f / %f, port %f / %f" % [t, got.get(0, 0.0), got.get(3, 0.0), w0[t], w3[t]])
	print("round intro vs %s: %d of %d frames off" % [path.get_file(), off, seen])
	check(seen > 100 and off == 0, "round intro: the weights equal the captured ones frame by frame")
	_round_intro_eye(frames, path.get_file())


## The capture's `cam3` (sub-camera 3's +0x40 .. +0x60: pitch, yaw, roll, -, target, -, distance) and `slot3` (the slot's
## count, active word, variant) from `intro_capture.py` (intro_standard2.json): the great camera started on the captured
## fighters and variant, stepped as the game, must give sub-camera 3's words bit for bit after each counted step.
func _round_intro_eye(frames: Array, file: String) -> void:
	var first := {}
	for fr in frames:
		if int(fr.phase) == 1 and int(fr.director) == 3 and fr.has("slot3") and int(fr.slot3[0]) == 1:
			first = fr
			break
	if first.is_empty():
		print("round intro eye: no cam3 / slot3 in %s, skipped" % file)
		return
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	for side in 2:
		var fi: int = [BoutCamera.P1, BoutCamera.P2][side]
		var body: Array = first.points[2 * side]
		var point: Array = first.points[2 * side + 1]
		for k in 3:
			m.wf(fi + BoutCamera.F_BODY + 4 * k, float(body[k]))
			m.wf(fi + BoutCamera.F_CAM_POINT + 4 * k, float(point[k]))
	var d := CameraDirector.new(m)
	var tc := ThrowCamera.new(d)
	var o := tc.round_intro()
	var v := int(first.slot3[2])
	o = tc.great_start(v, 1)
	var cam := d.view(ThrowCamera.ORBIT_VIEW)
	var got := {}                                   # step count -> sub-camera 3's 9 words after it
	for n in range(1, ThrowCamera.GREAT_FRAMES + 3):
		tc.great_step(o)
		tc.fader_step()
		tc.tasks_step()
		d.camera_step(cam)
		var words := []
		for k in 9:
			words.append(m.f32(cam + 0x40 + 4 * k))
		got[m.s32(o)] = words
	var seen := 0
	var off := 0
	for fr in frames:
		if int(fr.phase) != 1 or int(fr.director) != 3 or not fr.has("slot3") or not got.has(int(fr.slot3[0])):
			continue
		seen += 1
		var words: Array = got[int(fr.slot3[0])]
		for k in 9:
			if EeMem.f(float(fr.cam3[k])) != words[k]:
				off += 1
				if off <= 3:
					print("  intro eye step %d word +0x%x: game %.9f, port %.9f" % [int(fr.slot3[0]), 0x40 + 4 * k, fr.cam3[k], words[k]])
				break
	print("round intro eye vs %s (variant %d): %d of %d frames off" % [file, v, off, seen])
	check(seen > 100 and off == 0, "round intro: the great camera's pitch, yaw, roll, target and distance equal the game's")


## Director mode 7 (case 7, the attract bouts' phase 1 / 2 frame 0): sub-camera 3 fresh and alone, slot 3 the showcase in its
## free sub-mode with FUN_0021c268's goals; the request picks the next frame's sub-mode; a command 47 writes the mode word 4 and
## leaves slot 3 alone (camera_director2.json).
func _showcase_start() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	m.alloc(BoutCamera.g(ThrowCamera.NO_THROW) & ~0xf, 0x10)
	m.w8(BoutCamera.g(ThrowCamera.NO_THROW), 1)                # an attract bout (DAT_00419d1c = 1)
	CameraDirector.set_request(m, 5)
	var d := CameraDirector.new(m, GameRng.seeded(7))
	var tc := ThrowCamera.new(d)
	var cam := d.view(ThrowCamera.ORBIT_VIEW)
	m.wf(cam + 0x44, 0.3)                                       # the old camera's yaw: the fresh one has 0
	for k in range(0, 0x40, 4):
		m.w32(CameraDirector.slot(3) + k, 0x7f7f7f7f)
	var o := tc.showcase_start()
	check(o == CameraDirector.slot(3) and m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * 3) == CameraDirector.SHOWCASE_TYPE
			and m.s32(o + 0x10) == 1 and m.s32(BoutCamera.g(ThrowCamera.DIRECTOR_MODE)) == 7, "mode 7: slot 3 the showcase, active")
	check(tc.weight(ThrowCamera.ORBIT_VIEW) == 1.0 and tc.weight(0) == 0.0 and tc.weight(ThrowCamera.MOTION_VIEW) == 0.0,
			"mode 7: sub-camera 3 alone")
	check(m.f32(cam + 0x44) == 0.0 and m.f32(cam + 0x60) == 3.0 and m.s32(cam + 0x148) == 1 and m.s32(cam + 100) == 1,
			"mode 7: sub-camera 3 a fresh AttentionCamera, +0x148 back to 1 (the restart)")
	check(m.s32(o) == 0 and m.s32(o + 0x28) == CameraDirector.SHOWCASE_LIMIT and m.s32(o + 0x2c) == 0
			and m.f32(o + 0x30) == 0.0 and m.f32(o + 0x34) == 0.0 and m.f32(o + 0x38) == 0.0, "mode 7: free sub-mode 0, 180 frames, the target at 0")
	var pitch := m.f32(o + 0x18)
	var yaw := m.f32(o + 0x1c)
	var dist := m.f32(o + 0x20)
	var rate := m.f32(o + 0x24)
	check(pitch >= -0.0052 and pitch <= 0.115 and absf(yaw) <= 0.1 and dist >= 4.0 and dist <= 6.0 and rate >= 0.005 and rate <= 0.055,
			"mode 7: FUN_0021c268's goals in range (%f %f %f %f)" % [pitch, yaw, dist, rate])
	d.showcase(o)
	check(m.s32(o + 0x2c) == 5 and m.s32(o) == 1, "the request 5: the arena sweep from the next step")
	CameraDirector.set_request(m, -1)
	o = tc.showcase_start()
	d.showcase(o)
	check(m.s32(o + 0x2c) == 0 and m.f32(o + 0x24) == EeMem.f(CameraDirector.FREE_RATE)
			and is_equal_approx(m.f32(o + 0x34), EeMem.f(CameraDirector.LOOK_HEIGHT * CameraDirector.SMOOTH)),
			"the request -1: the free shot on the midpoint, its target gliding from 0 (%f)" % m.f32(o + 0x34))
	check(not tc.start(BoutCamera.P1, 0, 0) and m.s32(BoutCamera.g(ThrowCamera.DIRECTOR_MODE)) == 4
			and m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * 3) == CameraDirector.SHOWCASE_TYPE,
			"a command 47 in the attract: the mode word 4, slot 3 still the showcase")


## Director mode 2 (the round start, FUN_00220778 case 2): the StareCamera's three shots and slot type 4.
func _round_start() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var cam := ROOT + 0x1000
	m.wf(BoutCamera.P1 + CameraDirector.F_YAW, 0.25)
	var slot3 := BoutCamera.P1 + BoutCamera.F_ARRAYS + 0x40 * 3 + 0x30
	for i in 3:
		m.wf(slot3 + 4 * i, [1.0, 1.2, 0.5][i])
	check(tc.round_start(BoutCamera.P1, 0) == 0, "the wide shot has no slot")
	check(m.s32(cam + 0x20) == ThrowCamera.STARE_TYPE and tc.weight(3) == 1.0 and tc.weight(0) == 0.0
			and absf(m.f32(cam + 0x44) - 0.0625) < 1e-6 and m.f32(cam + 0x60) == 3.0 and absf(m.f32(cam + 0x40) + 0.0625) < 1e-6,
			"wide shot: a StareCamera alone, yaw = facing - 3/16, 3 m, pitch -1/16")
	# The capture camera_scenes1.json's start.  Regression: the AttentionCamera's rates and a smoothed distance of 3 m stood in it,
	# and the pitch's bounds were spread over the yaw's words.
	_stare_start(m, cam, [-0.0625, 0.0212499984], "wide shot")
	tc.stare_step(cam)
	check(absf(m.f32(cam + 0x110) - m.f32(cam + 0x60) * m.f32(cam + 0x7c)) < 1e-5, "wide shot: the distance eases out from 0")
	var away := absf(m.f32(cam + 0x18) - m.f32(cam + 0x108))
	for i in 9:
		tc.stare_step(cam)
	check(m.f32(cam + 0x110) >= away, "wide shot: and on to its goal")
	var t := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
	check(t.is_equal_approx(Vector3(1.0, 1.2, 0.5)), "wide shot: aimed at the fighter's matrix slot 3 (%s)" % t)
	check(absf(m.f32(cam + 0x44) - (0.0625 + 10 * 0.000488281)) < 1e-5 and absf(m.f32(cam + 0x60) - (3.0 - 10 * 0.006)) < 1e-4,
			"wide shot: turning 0.000488 and zooming in 0.006 a frame (%f %f)" % [m.f32(cam + 0x44), m.f32(cam + 0x60)])
	for i in 240:
		tc.stare_step(cam)
	var y := m.f32(cam + 0x44)
	tc.stare_step(cam)
	check(m.s32(cam + 0x230) == ThrowCamera.STARE_LIMIT and m.f32(cam + 0x44) == y and m.f32(cam + 0x190) == 0.0,
			"wide shot: everything stops after 240 frames")
	# the close-up beside the fighters, following the fighter's root steps
	tc.round_start(BoutCamera.P1, 1)
	var yaw := 0.25 - 0.0287499987
	var want := Vector3(cos(yaw * TAU) * 0.45, 0.0, sin(yaw * TAU) * 0.45)
	t = Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
	check(t.distance_to(want) < 1e-5 and absf(m.f32(cam + 0x60) - 1.54) < 1e-6 and m.s32(cam + 0x238) == 1,
			"close-up: 0.45 m beside the midpoint, 1.54 m, following the root (%s / %s)" % [t, want])
	m.wf(BoutCamera.P1 + ThrowCamera.F_ROOT_TRAVEL[0], 0.01)
	tc.stare_step(cam)
	check(absf(m.f32(cam + 0x50) - (want.x - 0.01)) < 1e-5, "close-up: the target moves against the root step")
	_stare_start(m, cam, [m.f32(cam + 0x1d0), m.f32(cam + 0x1e0)], "close-up", false)
	# the eye keeps 0.3 m over the stage's floor (FUN_00133090 with 1, the StareCamera's alone).  Regression: it went under it
	for floor_at: float in [0.0, 0.5, -2.0]:
		var asked := []
		tc.ground = func(_x: float, _z: float, mode := ThrowCamera.GROUND_MODE) -> float:
			asked.append(mode)
			return floor_at
		m.wf(cam + 0x40, -0.2)                            # looking up from below the target
		m.wf(cam + 0x120, -0.2)
		m.wf(cam + 0x178, -0.25)
		tc.stare_step(cam)
		check(absf(m.f32(cam + 0x14) - (maxf(floor_at, 0.0) + 0.3)) < 1e-5 and asked == [0],
				"close-up over a floor of %.1f: the eye at %f (the queries' modes %s)" % [floor_at, m.f32(cam + 0x14), asked])
	var low := BoutCamera.new(m, cam).eye().y
	check(low < 0.0, "the other cameras' eye has no such floor (%f)" % low)
	tc.ground = Callable()
	# the rising shot: slot type 4 lifts the target offset, the camera pitches up
	var o := tc.round_start(BoutCamera.P1, 2)
	check(o != 0 and m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT) == ThrowCamera.RISE_TYPE
			and is_equal_approx(m.f32(o + 0x24), ThrowCamera.RISE_START), "rising shot: slot 3 of type 4 from -0.765")
	var p0 := m.f32(cam + 0x40)
	for i in 100:
		tc.rise_step(o)
		tc.stare_step(cam)
	check(absf(m.f32(cam + 0xe4) - (ThrowCamera.RISE_START + 99 * ThrowCamera.RISE_STEP)) < 1e-4 and m.f32(cam + 0x40) > p0,
			"rising shot: the target offset rises 0.00765 a frame and the pitch climbs (%f)" % m.f32(cam + 0xe4))


## A StareCamera's words at its start, `bounds` the pitch's low and high one.
func _stare_start(m: EeMem, cam: int, bounds: Array, what: String, fresh := true) -> void:
	var zero := [0x174, 0x1c0, 0x1a8, 0x148] + ([0x110, 0x120, 0x124] if fresh else [])
	check(zero.all(func(o: int) -> bool: return m.f32(cam + o) == 0.0), "%s: the words the base starts at 0 (%s)"
			% [what, zero.map(func(o: int) -> String: return "%x: %x" % [o, m.u32(cam + o)])])
	for e: Array in [[0x1d0, bounds[0]], [0x1d4, bounds[0]], [0x1e0, bounds[1]], [0x1e4, bounds[1]]]:
		check(absf(m.f32(cam + e[0]) - float(e[1])) < 1e-6, "%s: the pitch's bound +0x%x (%f)" % [what, e[0], m.f32(cam + e[0])])


## Director modes 6 / 8 / 0xb: slot types 11 (the circling camera), 7 (the watch: a StayCamera closing in) and 9 (the drift).
func _other_modes() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var cam := ROOT + 0x1000
	for i in 3:
		m.wf(BoutCamera.P1 + ThrowCamera.F_HEAD + 4 * i, [0.5, 1.6, 0.2][i])
	m.wf(BoutCamera.P1 + ThrowCamera.F_SLOT1_Y, 0.9)
	# mode 6
	var o := tc.spin_start(BoutCamera.P1)
	check(m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT) == ThrowCamera.SPIN_TYPE and tc.weight(3) == 1.0,
			"mode 6: slot type 11 on sub-camera 3 alone")
	check(m.s32(cam + 0x148) == 1, "mode 6: the restart sets +0x148 (regression: 0)")
	for i in 100:
		tc.spin_step(o)
	var t := 100.0
	var pitch := 0.04 + 0.0001 * t - 0.01 * sin(t / 256.0 * TAU)
	check(absf(m.f32(cam + 0x44) - 100 * 0.00166666671) < 1e-4 and absf(m.f32(cam + 0x40) - pitch) < 1e-5
			and absf(m.f32(cam + 0x60) - (3.0 + 2.0 * sin(t / 1024.0 * TAU))) < 1e-4,
			"mode 6: the yaw turns 1/600, the pitch and distance follow t (%f %f %f)" % [m.f32(cam + 0x44), m.f32(cam + 0x40), m.f32(cam + 0x60)])
	var y := m.f32(cam + 0x54)
	check(y > 0.9 and y < 1.0, "mode 6: the target rises slowly from slot 1's height toward the head (%f)" % y)
	# mode 8
	var w := tc.watch_start(BoutCamera.P1)
	check(m.s32(cam + 0x20) == ThrowCamera.STAY_TYPE and m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT)
			== ThrowCamera.WATCH_TYPE, "mode 8: a StayCamera and slot type 7")
	check(m.f32(cam + 0x174) == 0.0 and m.f32(cam + 0x1c0) == 0.0 and m.s32(cam + 0x148) == 1,
			"mode 8: without the AttentionCamera's rates (regression: 1, 0.01), +0x148 set")
	tc.watch_step(w)
	var e0 := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	for i in 10:
		tc.watch_step(w)
	var e1 := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	var body := Vector3(-1.0, e1.y, 0.0)
	check(absf(e0.distance_to(body) - e1.distance_to(body) - 10 * 0.0327) < 0.01 and absf(e1.y - 1.7) < 1e-5,
			"mode 8: the eye closes in 0.0327 a frame at the head's height + 0.1 (%f -> %f)" % [e0.distance_to(body), e1.distance_to(body)])
	var tg := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
	var a := BoutCamera._angles(tg, e1)
	check(absf(BoutCamera.wrap_turn(m.f32(cam + 0x44) - a.y)) < 1e-5 and absf(m.f32(cam + 0x40) - a.x) < 1e-5
			and absf(m.f32(cam + 0x60) - a.z) < 1e-5, "mode 8: the StayCamera's angles look from the eye at the target")
	# mode 0xb
	for kv in [[SUBS + 0x40, 0.02], [SUBS + 0x44, 0.1], [SUBS + 0x60, 4.0], [SUBS + 0x54, 1.0]]:
		m.wf(kv[0], kv[1])
	var dr := tc.drift_start()
	for i in 10:
		tc.drift_step(dr)
	check(absf(m.f32(cam + 0x44) - 0.1) < 1e-6 and absf(m.f32(cam + 0x40) - (0.02 + 10 * 0.0001)) < 1e-6
			and m.f32(cam + 0x60) == 4.0, "mode 0xb: the GameCamera's view, the pitch drifting up 0.0001 a frame (%f)" % m.f32(cam + 0x40))


## The other track slots: type 17 waits for the fader's +0x9c and does not advance, type 16 keeps its placement.
func _track_types() -> void:
	var m := _world()
	var file := 0x200000
	m.alloc(file, 0x48 + 0x20 + 3 * 24)
	m.w32(file, 1)
	m.w32(file + 4, 1)
	m.w32(file + 0xc, 0x20 + 3 * 24)
	m.w16(file + 0x48 + 4, 3)
	for i in 3:
		m.wf(file + 0x48 + 0x20 + 24 * i, float(i))         # eye x = the frame
	var o := ThrowCamera.setup_track(m, ROOT, file)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var fader := tc.slot_object(ThrowCamera.FADER_SLOT)
	for i in 3:
		m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), i + 1)
		tc.track_slot(o, 17)
	check(m.f32(o + 4) == 0.0 and m.f32(ROOT + 0x1400 + 0x1e0) == 0.0, "type 17: not before the fader's +0x9c")
	m.w32(fader + 0x9c, 1)
	for i in 3:
		m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 10 + i)
		tc.track_slot(o, 17)
	check(m.f32(o + 4) == 0.0 and m.u32(ROOT + 0x1400 + 0x208) == 1, "type 17: plays its keys without advancing")
	m.wf(o + 0x50, 2.0)
	m.wf(o + 0x44, 0.25)
	m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 20)
	tc.track_slot(o, 16)
	check(m.f32(o + 0x50) == 2.0 and m.f32(o + 0x44) == 0.25 and m.f32(o + 4) == 1.0,
			"type 16: keeps its placement and advances")


## Regression (2026-12-22): a segment whose first s16 of the table's row is not 0 plays in the frame of the stage's instance motion:
## its keys times the scene's M^-1 (FUN_00225388; format 1 by the first row's, FUN_00224de8).  The port played every track in the
## world, so the intro and the panorama of 0040, 0250, 0564 and 0592 stood still over the turning surroundings.
func _track_in_the_scene() -> void:
	var inv := Transform3D(Basis(Vector3.UP, 0.25 * TAU), Vector3(0, 0, 3))
	for flag in 2:
		var m := _world()
		var file := 0x200000
		m.alloc(file, 0x48 + 0x20 + 3 * 24)
		m.w32(file, 1)
		m.w32(file + 4, 1)
		m.w16(file + 8, flag)
		m.w32(file + 0xc, 0x20 + 3 * 24)
		m.w16(file + 0x48 + 4, 3)
		for i in 3:
			for kv in [[0x20, 1.0], [0x24, 2.0], [0x2c, 0.5]]:       # the eye at (1, 2, 0), the target at (0.5, 0, 0)
				m.wf(file + 0x48 + kv[0] + 24 * i, kv[1])
		var o := ThrowCamera.setup_track(m, ROOT, file)
		var tc := ThrowCamera.new(CameraDirector.new(m))
		tc.scene_inverse = func() -> Transform3D: return inv
		m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 1)
		tc.track_slot(o)
		var cam := ROOT + 0x1400
		var eye := Vector3(m.f32(cam + 0x1e0), m.f32(cam + 0x1e4), m.f32(cam + 0x1e8))
		var target := Vector3(m.f32(cam + 0x1f0), m.f32(cam + 0x1f4), m.f32(cam + 0x1f8))
		var want: Array = [Vector3(1, 2, 0), Vector3(0.5, 0, 0)]
		if flag != 0:
			want = want.map(func(v: Vector3) -> Vector3: return inv * v)
		check(eye.is_equal_approx(want[0]) and target.is_equal_approx(want[1]),
				"a track of flag %d %s the scene's motion: %s %s" % [flag, "takes" if flag else "leaves", eye, target])


static func _stage_extras(scene: Node) -> Dictionary:
	var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
	return root.get_meta("extras", {}) if root else {}


## The tracks against the game (tools/track_capture.py): each frame's keys from the stage's own track (`extras.sc3_intro_track` /
## `sc3_panorama_track`) and the captured M^-1: in a bout, whose cameras step before the stage's tasks, of the frame before, in the
## ranking, where they step after them, of the same frame.  At most TORN of the frames were read while the game wrote them.
func _tracks_capture(path: String) -> void:
	var runs: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	for r in runs:
		var p := TitleView.stage_path(int(r.stage))
		var scene := (load(p) as PackedScene).instantiate() if ResourceLoader.exists(p) else null
		var raw := PackedByteArray()
		if scene:
			raw = Marshalls.base64_to_raw(str(_stage_extras(scene).get("sc3_%s_track" % r.kind, "")))
			scene.free()
		if raw.size() <= 0x48:
			print("  %s on code %d skipped (make import)" % [r.kind, int(r.stage)])
			continue
		var m := _world()
		var file := 0x200000
		m.add(file, raw)
		var o := ThrowCamera.setup_track(m, ROOT, file, r.kind == "panorama")
		var tc := ThrowCamera.new(CameraDirector.new(m))
		var inv := [Transform3D.IDENTITY]
		tc.scene_inverse = func() -> Transform3D: return inv[0]
		var cam := ROOT + 0x1400
		var off := PackedFloat64Array()
		var before: Dictionary = {}
		for fr: Dictionary in r.frames:
			var next: bool = not before.is_empty() and fr.v == before.v + 1 and fr.at == before.at + 1
			if next:
				var pair: Variant = fr.inv if r.kind == "panorama" else before.inv
				inv[0] = StageAnim.engine_matrix(pair) if pair else Transform3D.IDENTITY
				m.wf(o + 4, float(before.at))
				if int(before.at) <= 1:                          # frame 0 sets the segments up
					m.wf(o + 4, 0.0)
					m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), 1)
					tc.track_slot(o)
					m.wf(o + 4, float(before.at))
				m.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), int(fr.v))
				tc.track_slot(o)
				var o_f := 0.0
				for i in 3:
					o_f = maxf(o_f, maxf(absf(m.f32(cam + 0x1e0 + 4 * i) - fr.keys[i]), absf(m.f32(cam + 0x1f0 + 4 * i) - fr.keys[3 + i])))
				off.append(o_f)
			before = fr
		if off.size() < 100:
			continue                                    # the scene's end
		off.sort()
		var most := off[int(ceil(off.size() * (1.0 - TORN))) - 1]
		print("  %s on code %d%s: %d frames, off by %.7f, the worst by %.7f" % [r.kind, int(r.stage), " (moving)" if before.inv else "",
				off.size(), most, off[-1]])
		check(most < 2e-5, "%s on code %d: the track's keys" % [r.kind, int(r.stage)])


## Regression: after the stage intro (mode 1's track on the MotionCamera at root + 0x1400, weighted 1 as sub-camera 3) the bout's
## cameras (mode 4) put a MotionCamera on sub-camera 2 at the same place; the port kept the intro's weight 1 there, so every
## fight blended the GameCamera half and half with the intro's last view (the camera above the fighters).  Mode 4 creates it
## with the weight 0 (FUN_00227230's type 7 stores its f12, 0 in mode 4): the blend is the GameCamera's alone.
func _intro_to_bout() -> void:
	var m := _world()
	var file := 0x200000
	m.alloc(file, 0x48 + 0x20 + 3 * 24)
	m.w32(file, 1)
	m.w32(file + 4, 1)
	m.w32(file + 0xc, 0x20 + 3 * 24)
	m.w16(file + 0x48 + 4, 3)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var o := ThrowCamera.setup_track(m, ROOT, file)
	tc.track_slot(o)
	tc.motion_step(ROOT + 0x1400)
	check(tc.weight(ThrowCamera.ORBIT_VIEW) == 1.0, "the intro track's MotionCamera weighted 1")
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	check(tc.weight(ThrowCamera.MOTION_VIEW) == 0.0 and m.f32(ROOT + 0x1400 + 0x8c) == 0.0,
			"mode 4's MotionCamera starts at weight 0 (%f)" % m.f32(ROOT + 0x1400 + 0x8c))
	var eye := Vector3(1.0, 1.5, 5.0)
	for i in 3:
		m.wf(SUBS + 0x10 + 4 * i, eye[i])
		m.wf(SUBS + 0x100 + 4 * i, [1.0, 1.0, 0.0][i])
	m.wf(SUBS + 0x120, 0.01)
	m.wf(SUBS + 0x124, 0.03)
	CameraBlend.blend(m, ROOT)
	var got := Vector3(m.f32(ROOT + 0x10), m.f32(ROOT + 0x14), m.f32(ROOT + 0x18))
	var yaw := m.f32(ROOT + CameraBlend.CAM + 0x124)
	check(got == eye and is_equal_approx(yaw, 0.03), "the fight's view is the GameCamera's alone (eye %s, yaw %f)" % [got, yaw])


## The event camera on a real a3 scene camera (a3/0001 chunk 2): every frame the MotionCamera holds the record's target and
## eye (mm -> m), its fov (radians) as the projection and the roll (radians -> turns).
func _event_track() -> void:
	var dir := OS.get_environment("SC3_A3_DIR")
	if dir == "":
		print("event track test skipped (set SC3_A3_DIR)")
		return
	var pack := FileAccess.get_file_as_bytes(dir.path_join("0001.bin"))
	var lo := pack.decode_u32(4 + 4 * 2)
	var chunk := pack.slice(lo, pack.decode_u32(4 + 4 * 3))
	var frames := chunk.decode_u32(0x88 + 4)
	check(chunk.decode_u32(0) == 2 and frames > 0 and chunk.decode_u16(0x48) == 3, "a3/0001 chunk 2: a camera track with 3 cuts")
	var m := _world()
	var data := 0x200000
	m.add(data, chunk)
	var o := ThrowCamera.setup_event_track(m, ROOT, data)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var cam := ROOT + 0x1400
	var bad := 0
	for i in frames:
		m.wf(o + 4, float(i))
		tc.track_slot(o)
		tc.motion_step(cam)
		var r := 0xa8 + 32 * i
		var k := 0.000999999931
		var tgt := Vector3(chunk.decode_float(r), chunk.decode_float(r + 4), chunk.decode_float(r + 8)) * k
		var eye := Vector3(chunk.decode_float(r + 12), chunk.decode_float(r + 16), chunk.decode_float(r + 20)) * k
		var fov := chunk.decode_float(r + 24)
		var roll := BoutCamera._wrap_half(-chunk.decode_float(r + 28) / TAU)
		var e := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
		var t := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
		var proj := 320.0 / tan(deg_to_rad(rad_to_deg(fov) * 0.5))
		if e.distance_to(eye) > 1e-3 or t.distance_to(tgt) > 1e-3 or absf(m.f32(cam + 4) - proj) > 0.05 * proj / 100.0 \
				or absf(BoutCamera.wrap_turn(m.f32(cam + 0x48) - roll)) > 1e-5:
			bad += 1
			if bad <= 3:
				print("  event frame %d: eye %s / %s target %s / %s proj %f / %f" % [i, e, eye, t, tgt, m.f32(cam + 4), proj])
	print("event track a3/0001 chunk 2: %d frames, %d off" % [frames, bad])
	check(bad == 0, "the event camera plays the a3 track frame by frame")
	check(m.f32(o + 4) == float(frames - 1), "type 17 does not advance its frame itself")


## Director modes 0x12 (the GameCamera's view frozen into sub-camera 7, no weight moved) and 0x13 (sub-camera 5 alone).
func _bout_variants() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	for kv in [[0x120, 0.03], [0x124, 0.2], [0x110, 6.0], [0x100, 0.5], [0x104, 1.1], [0x108, -0.3]]:
		m.wf(SUBS + kv[0], kv[1])
	tc.bout_variant(0x12, 0x160000)
	var c7 := tc.d.view(7)
	check(c7 == 0x160400 and absf(m.f32(c7 + 0x124) - 0.2) < 1e-6 and absf(m.f32(c7 + 0x44) - 0.2) < 1e-6
			and m.f32(c7 + 0x60) == 6.0 and absf(m.f32(c7 + 0x54) - 1.1) < 1e-6 and tc.weight(0) == 1.0 and tc.weight(7) == 0.0,
			"mode 0x12: sub-camera 7 holds the GameCamera's view, the weights stay")
	check(m.s32(BoutCamera.g(CameraDirector.SLOTS) + 4 * ThrowCamera.THROW_SLOT) == 12
			and m.u32(tc.slot_object(ThrowCamera.THROW_SLOT) + 0x10) == 0, "mode 0x12: the throw slot armed idle")
	tc.bout_variant(0x13, 0x160000)
	var c5 := tc.d.view(5)
	check(tc.weight(5) == 1.0 and tc.weight(0) == 0.0 and is_equal_approx(m.f32(c5 + 0x50), -0.6) and is_equal_approx(m.f32(c5 + 0x54), 1.2),
			"mode 0x13: sub-camera 5 alone on (-0.6, 1.2, 0)")


## Director mode 0x10: the FreeCamera alone on sub-camera 6, orbiting (target 5 m ahead) or flying with the pad.
func _free_camera() -> void:
	var m := _world()
	ThrowCamera.setup_bout(m, ROOT, SUBS)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	var pad := 0x170000
	m.alloc(pad, 0x20)
	var cam := tc.free_screen(0x160000, pad)
	check(tc.weight(ThrowCamera.FREE_VIEW) == 1.0 and tc.weight(3) == 0.0 and m.s32(cam + 0x20) == ThrowCamera.FREE_TYPE
			and m.f32(cam + 0x54) == 1.5 and m.f32(cam + 0x18) == 5.0, "mode 0x10: the FreeCamera alone, eye (0, 1, 5)")
	m.w32(pad, 0x800)
	for i in 10:
		tc.free_step(cam)
	var e := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	var t := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
	check(absf(m.f32(cam + 0x44) - 10 * 0.0035) < 1e-5 and absf(e.distance_to(t) - 5.0) < 1e-4
			and (t - e).normalized().is_equal_approx(tc._view_dir(cam)), "orbit: button 0x800 turns 0.0035 a frame, the target 5 m ahead")
	m.w32(pad, 0x200)
	tc.free_step(cam)
	var e2 := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	check(absf(e2.distance_to(e) - 0.006) < 1e-5 and absf(m.f32(cam + 0x1c4) - 0.006) < 1e-6, "orbit: button 0x200 moves the eye 0.006 ahead")
	m.w32(pad, ThrowCamera.FREE_ORBIT | 0x800)
	for i in 20:
		tc.free_step(cam)
	var e3 := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	check(e3.y == e2.y and e3.distance_to(e2) > 0.01 and m.f32(cam + 0x1c0) <= 0.05,
			"fly: button 0x800 slides the eye level, its speed capped at 0.05 (%f)" % m.f32(cam + 0x1c0))

