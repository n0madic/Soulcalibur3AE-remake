extends SceneTree
## The demonstration (game mode 10, phase 0x14: engine/enbu_demo.gd, docs/03 2.3 "The demonstration on the console"): the MODE DATA records
## (FUN_001d4540's rules), the mode-10 KH11 slot (Roster.demo_slot), the phase on a bout (the record's place, the kata's records,
## the absent side, the one-sided world step, the white fade and the end), the viewer's `--demo` (the pack's camera track on
## sub-camera 3) and a flow's demonstration (the battle load's end goes to phase 0x14).
##
##   godot --headless --path remake --script res://tests/test_enbu_demo.gd
##
## The bout and viewer parts need make import's assets/data/mode_data.bin and Zasalamel (fighter_0158, his small
## pack motions_0657, stage_0000 .. ); skipped without.  With SC3_ENBU_CAPTURE=<absolute paths of tools/console_capture.py demo-ref
## json files, comma-separated> (work/captures/console_enbu_2_ref.json; console_enbu_tail1_ref.json: Lizardman's, id 0x38 in both
## costumes, needs make console-assets; console_theatre2_ref.json and console_theatre3_ref.json: all 25 fighters in the museum's
## Exhibition Theater, Lizardman in his four colours too, some 15 minutes) every captured fighter's demonstration runs in the viewer against every captured
## run of it: P1's place, the render context's eye (the drawn one, with the camera shake), the stage, the length and the weapon's
## weight words (which severed tail is drawn).

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const ZASALAMEL := 0x24
const TIRA := 0x23
const LIZARDMAN := 0x0e
const QUICK_FRAMES := 12                  # the quick load's frames at most (the stage's slot 8 read and the task's state 2)
## The load of a flow's demonstration (console_enbu_2.json, mode 10 phase 0): [fighter, its VS pose, the pose after it, the pose's
## clip, its frames (the arcade's a5/0000: Zasalamel's clip 0x1402 has 118, the console's own data 120), a female record].
const LOAD_POSES := [[ZASALAMEL, 4, 9, 0x1402, 118, 0], [TIRA, 6, 11, 0x1353, 80, 1]]
## The MODE DATA records of the console attract's fighters (a2/0534 = the console's a2/0531; the pool of console_enbu_2.json):
## [length, stage, place x, place z, facing].
const RECORDS := {0x22: [1820, 20, 0.7, -5.8, 0.0], 0x23: [1720, 4, -5.4, -3.9, -0.11], 0x24: [1660, 2, 0.0, -3.7, 0.0],
	0x0c: [3830, 15, 9.0, 1.7, 0.0], 0x0d: [3576, 22, -2.4, -0.5, 0.0]}
const KATA_RECORD := 500                  # Zasalamel's kata: records 0 .. 3, each 500 frames (the capture's)
const EYE_AT_1 := Vector3(-1.576, 1.377, -0.073)   # console_enbu_2.json: Zasalamel's eye of phase frame 0 (read in frame 1, before its cameras)
const EYE_TOLERANCE := 0.002
## The capture against the port, per run: the 99th percentile of P1's place and the eye, each with this frame's or the last's.
const POS_P99 := 0.002                    # m; a few reads fall inside the write of the place: TORN
const TORN := 0.02
const EYE_P99 := 0.00001                  # m
const LATE := 0.15                        # the share of the places read before the frame's own step at most
const AHEAD := 0.005                      # ... and of those that ran into the next frame's step (one in 1218: Lizardman's frame 78)
const MIN_ROWS := 0.85                    # the share of a run's phase frames the capture read (its last run is cut short)
## The runs of the console's theatre whose fighter wears another body than the arcade's of the same costume (the captured image is a
## fan modification, whose CHAR slots hold other models, tools/console_capture.py): [id, k].  The legs carry the body point, so its
## height is that model's; with those bodies in place of the arcade's all seven runs pass without this exception, the places
## within 0.7 mm at the 99th percentile (2026-12-25, a copy of the project with the image's bodies; the arcade's: 2 .. 34 mm).
const OTHER_BODIES := [[0x04, 1], [0x08, 0], [0x08, 1], [0x0c, 9], [0x0d, 9], [0x0f, 1], [0x24, 9]]
const HEIGHT := 0.04                      # m: the largest height such a body makes; on the floor POS_P99 as the others
## The 25 fighters with a demonstration record (MODE DATA +0xc), as EnbuDemo.all_fighters lists them: the console's three first.
const ALL_DEMOS := [0x24, 0x23, 0x22, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x11, 0x12, 0x14,
	0x15, 0x16, 0x17, 0x1a, 0x25, 0x26]
const KATA_FRAMES := 120                  # each kata's frames the default run checks (SC3_ENBU_ALL=1: to its end)
const FLOW_FRAME := 600                   # the phase frame the flow's and the bare demonstration are compared on (a step of the kata)

var failures := 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	_records()
	_slots()
	var fs := EnbuDemo.files(ZASALAMEL)
	if fs.is_empty():
		print("demonstration bout / viewer tests skipped (no mode_data.bin or Zasalamel's files: make import)")
	else:
		_bout(fs)
		await _viewer()
		_side2()
		await _flow(fs)
		await _flow_load()
		await _quick_load()
		await _arcade()
		await _all_katas()
		await _lizard()
		for cap in OS.get_environment("SC3_ENBU_CAPTURE").split(",", false):
			await _capture(cap)
	BoutViewer.next_bout = null
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## FUN_001d4540's rules on a table of its own: id 0x38 reads 0xe's record, an id past the 40 records or with length 0 record 0;
## stage -1 is the fighter's home stage (FUN_001d45f8); the frames are the length over the frame step.  With the DVD's table:
## the attract's fighters' records.
func _records() -> void:
	var t := PackedByteArray()
	t.resize(EnbuDemo.RECORD_SIZE * EnbuDemo.RECORDS)
	var put := func(id: int, length: int, stage: int, x: float, z: float, facing: float) -> void:
		var at := id * EnbuDemo.RECORD_SIZE
		t.encode_s32(at, length)
		t.encode_s32(at + 4, stage)
		t.encode_s32(at + 8, EnbuDemo.BGM_STAGE)
		t.encode_s32(at + 0xc, 1)
		t.encode_float(at + 0x10, x)
		t.encode_float(at + 0x14, z)
		t.encode_float(at + 0x18, facing)
	put.call(0, 10000, 1, 0.0, 0.0, 0.0)
	put.call(0xe, 2000, -1, 1.5, -2.0, 0.25)
	put.call(0x24, 1660, 2, 0.0, -3.7, 0.0)
	var r := EnbuDemo.record(0x38, t)
	check(r.length == 2000 and r.place == Vector3(1.5, 0, -2.0) and is_equal_approx(r.facing, 0.25), "id 0x38 reads 0xe's record")
	check(EnbuDemo.record(0x23, t).length == 10000, "an id of length 0 takes record 0")
	check(EnbuDemo.record(40, t).length == 10000 and EnbuDemo.record(-1, t).length == 10000, "an id past the table takes record 0")
	check(EnbuDemo.record(0x24, PackedByteArray([1, 2, 3])).is_empty(), "a short table gives no record")
	check(EnbuDemo.frames_of(EnbuDemo.record(0x24, t)) == 1660, "the phase's frames: the length / the frame step")
	check(EnbuDemo.stage_of(0x38, t) == Roster.home_stage(0x38) and EnbuDemo.stage_of(0x24, t) == 2,
			"stage -1 is the fighter's home stage, else the record's")
	if not EnbuDemo.available():
		print("MODE DATA records skipped (no %s: make import)" % EnbuDemo.DATA)
		return
	for id in RECORDS:
		var want: Array = RECORDS[id]
		var got := EnbuDemo.record(id)
		check(got.length == want[0] and got.stage == want[1] and got.has == 1 and got.bgm == EnbuDemo.BGM_STAGE
				and got.place.is_equal_approx(Vector3(want[2], 0, want[3])) and is_equal_approx(got.facing, want[4]),
				"MODE DATA record 0x%x: %s" % [id, got])
	check(EnbuDemo.record(0).length == 10000 and EnbuDemo.record(0).has == 0, "record 0: 10000 frames, no demonstration")


## sc3_motion_slot in mode 10: the small file after the pack (Setsuka 653, Tira 655, Zasalamel 657).
func _slots() -> void:
	check(Roster.demo_slot(0x22) == 653 and Roster.demo_slot(0x23) == 655 and Roster.demo_slot(ZASALAMEL) == 657,
			"the demonstrations' KH11 slots: %d %d %d" % [Roster.demo_slot(0x22), Roster.demo_slot(0x23), Roster.demo_slot(ZASALAMEL)])
	check(Roster.demo_slot(ZASALAMEL) == Roster.kh11_slot(ZASALAMEL) + 1, "s4 + 1")
	check(EnbuDemo.pack_path(ZASALAMEL, "res://no_such_dir") == "", "no pack file, no path")
	# regression: the demonstration wore the costume's weapon; the set-up passes weapon 1 (the console's shots: Zasalamel's second
	# weapon in his first costume)
	var fs := EnbuDemo.files(ZASALAMEL)
	if not fs.is_empty():
		check(fs.w == EnbuDemo.WEAPON and fs.weapon == WeaponAttach.path_of(ZASALAMEL, EnbuDemo.WEAPON) and fs.k == 0,
				"the demonstration's weapon 1 in costume 0: %s" % fs.weapon)


## Phase 0x14 on a bout of Zasalamel (his small pack) with side 1 absent: frame 0 places him at his record's place and facing,
## his kata's records follow every 500 frames, side 1 is neither stepped nor drawn, the one-sided world step keeps the midpoint at
## his body point and the distance 0, the picture fades to white over the last 120 frames, and the length ends the match.
func _bout(fs: Dictionary) -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var bh := BoutHarness.new(holder)
	var t := bh.bout_at([fs.fighter.get_file(), fs.motions.get_file()], [fs.fighter.get_file(), fs.motions.get_file()],
			Vector3(-1, 0, 0), 0.0, Vector3(1, 0, 0), PI)
	var bt: Bout = t[0]
	var m := bt.m
	var r := bt.round
	bt.set_mode(EnbuDemo.MODE, EnbuDemo.KIND)
	bt.set_humans([true, false])
	bt.absent(1)
	check(bt.one_sided() and not bt.sides[1].loaded and m.s32(P2 + RoundFlow.F_SHOWN) == 0 and m.u8(P2 + 0x22c6) == Bout.SIDE_NONE,
			"side 1 absent: no model, not drawn, no player")
	r.screen = ScreenFade.new()
	var demo := EnbuDemo.new(r, P1)
	r.arm_demo(demo)
	r.set_phase(EnbuDemo.PHASE)
	var p2_at := Vector3(m.f32(P2 + 0x4420), m.f32(P2 + 0x4424), m.f32(P2 + 0x4428))
	var p2_frame := m.f32(MotionVM.ch(P2, 0) + 8)
	BoutHarness.tick(t, 0, 0)
	var at := Vector3(m.f32(P1 + 0x4420), m.f32(P1 + 0x4424), m.f32(P1 + 0x4428))
	check(demo.length == 1660 and at.is_equal_approx(Vector3(0, 0, -3.7)) and m.f32(P1 + CameraDirector.F_YAW) == 0.0,
			"frame 0: the length 1660 and the record's place (%s)" % at)
	check(r.world_runs() and demo.camera_pending and m.s32(MotionVM.g(EnbuDemo.G_DEMO_FIGHTER)) == P1,
			"frame 0: the world on, the camera's set-up for the host, the demonstrated fighter")
	var records := {}
	var faded_at := -1
	for i in 1700:
		BoutHarness.tick(t, 0, 0)
		var tt := bt.vm.gs32(RoundFlow.G_PHASE_TIME)
		records[m.u16(MotionVM.ch(P1, 0) + 2)] = records.get(m.u16(MotionVM.ch(P1, 0) + 2), tt)
		if faded_at < 0 and r.screen.mode == ScreenFade.TO_COLOR:
			faded_at = tt
		if demo.over:
			break
	check(records.keys() == [0, 1, 2, 3] and records[1] == KATA_RECORD + 1 and records[3] == 3 * KATA_RECORD + 1,
			"the kata's records 0 .. 3 every 500 frames: %s" % [records])
	check(demo.over and r.match_over and bt.vm.gs32(RoundFlow.G_PHASE_TIME) == demo.length, "the length ends the match")
	check(faded_at == demo.length - EnbuDemo.FADE_FRAMES and r.screen.color == Color(1, 1, 1), "the white fade from length - 120")
	check(Vector3(m.f32(P2 + 0x4420), m.f32(P2 + 0x4424), m.f32(P2 + 0x4428)) == p2_at and m.f32(MotionVM.ch(P2, 0) + 8) == p2_frame,
			"side 1 never stepped")
	var body := Vector3(m.f32(P1 + 0x4450), m.f32(P1 + 0x4454), m.f32(P1 + 0x4458))
	var mid := Vector3(m.f32(MotionVM.g(WorldStep.G_MID)), m.f32(MotionVM.g(WorldStep.G_MID) + 4), m.f32(MotionVM.g(WorldStep.G_MID) + 8))
	check(mid == body and m.f32(MotionVM.g(WorldStep.G_DIST)) == 0.0, "the one-sided step: the midpoint his body point, distance 0")
	check(bt.vm.unknown.is_empty(), "nothing unported: %s" % [bt.vm.unknown])
	BoutHarness.free_bout(t)
	holder.free()


func _demo_viewer(id: int, flow := "", side := 0, kk := 0) -> BoutViewer:
	var fs := EnbuDemo.files(id, kk)
	BoutViewer.next_bout = BoutHarness.demo_bout(fs, id, flow)
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	w.side = side
	root.add_child(w)
	w.set_process(false)
	return w


## `--demo` (picked "demo"): phase 0x14 from the set-up, side 1 absent and hidden, the game's camera on the pack's track: sub-camera
## 3 alone, the eye of the capture's first track frame (regression: the track's MotionCamera was stepped at the event track's
## place, +0x1400, and the eye stood at the camera's default), EnbuWind on Zasalamel; the end ends the match.
func _viewer() -> void:
	var w := _demo_viewer(ZASALAMEL)
	var r := w.bout.round
	check(r.demo != null and r.phase() == EnbuDemo.PHASE and w.bout.one_sided(), "the demonstration armed in phase 0x14")
	check(w.cameras.bout_cam_on and not w.hud.visible and w.enbu_id == Roster.resource_id(ZASALAMEL), "the game's camera, EnbuWind on")
	w._shadow_frame()                                    # regression: the meshes 1 / 2 of a bout, whose shadows bulged at the joints
	var meshes: Array = w.shadows.objs[0].map(func(o: ShadowVolumes.Sdw) -> int: return o.kind)
	check(meshes.has(3) and meshes.has(4) and not meshes.has(1) and not meshes.has(2) and w.shadows.objs[1].is_empty(),
			"mode 10's shadow volumes on the finer meshes 3 / 4 for 2 / 1 (%s)" % [meshes])
	# Regression: the set-up posed every side before the springs settled, the absent one too, whose pose step wrote its
	# weapon table (+0x1d64 .. +0x1d6c); the bout's 1ST tasks pose only the loaded sides.
	var table := PackedByteArray()
	for k in WeaponTable.COUNT:
		table.append(w.bout.m.u8(w.rigs[1].fm.f + WeaponTable.F_TABLE + k))
	check(not w.rigs[1].fm.loaded and table.count(0) == WeaponTable.COUNT,
			"the set-up poses no absent side: side 1's weapon table words unwritten (%s)" % table.hex_encode())
	w._vm_tick()
	var at := BoutCameras.DIRECTOR_AT
	var eye := Vector3(w.bout.m.f32(at + 0x10), w.bout.m.f32(at + 0x14), w.bout.m.f32(at + 0x18))
	check(w.cameras.demo_slot != 0 and w.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0, "the track on sub-camera 3 alone")
	check(eye.distance_to(EYE_AT_1) < EYE_TOLERANCE, "the track's first eye %s (the console's %s)" % [eye, EYE_AT_1])
	# Regression: the track ran a frame ahead of the kata and its shakes (console_enbu_2.json: both on the phase frame's step).
	var eyes := [eye]
	for k in 2:
		w._vm_tick()
		eyes.append(w.bout.m.v3(at + 0x10))
	check(eyes[1] == eyes[0] and eyes[2] != eyes[0], "the track's frame 0 stands through the kata's first step, then runs on (%s)" % [eyes])
	check(not w.rigs[1].node.visible and w.rigs[0].node.visible, "side 1 hidden")
	check(w.bout.m.s16(P1 + 0x235a) == EnbuDemo.WEAPON and w.bout.m.s16(P1 + 0x235c) == EnbuDemo.WEAPON, "P1's weapon words 1")
	var n := 0
	while not r.demo.over and n < 1700:
		w._vm_tick()
		n += 1
	check(r.demo.over and r.match_over, "the demonstration ends")
	check(await BoutHarness.drain_sounds(self, w), "the demonstration's sounds let go")
	w.queue_free()


## Lizardman's demonstration cuts his tail off: on the console's files (id 0x38, make console-assets) his body has none and his
## weapon holds four, one per costume and colour number, of which the kata's script leaves his own on (command 4050); the console's
## words: k 0 the entry 1, k 1 the entry 2, k 8 and 9 (EDIT COLOR 1 / 2) the entries 3 and 4.  Without the files Lizardman himself
## plays it.
## Regressions: all four tails were drawn, the blue one over the green fighter's; the demonstration ran on the body with a tail.
func _lizard() -> void:
	check(EnbuDemo.files(LIZARDMAN, 0, "res://no_such_dir").is_empty(), "no files, no demonstration")
	for kk: int in EndingScene.TAIL_WORDS:
		var fs := EnbuDemo.files(LIZARDMAN, kk)
		if fs.is_empty():
			print("Lizardman's demonstration skipped (make import)")
			return
		check(fs.hash() == EnbuDemo.files(EnbuDemo.DEMO_ID_ALIAS, kk).hash(), "the ids 0xe and 0x38 take the same files")
		if fs.id != EnbuDemo.DEMO_ID_ALIAS:
			check(fs.fighter.get_file() == "fighter_%04d.glb" % (80 + (kk if kk < 8 else 0)), "without the console's files Lizardman's own body: %s" % fs.fighter)
			print("Lizardman's tail skipped (make console-assets)")
			continue
		check([fs.fighter.get_file(), fs.weapon.get_file(), fs.k, fs.w] == ["console_fighter_%04d.glb" % (672 + kk), "console_weapon_1268.glb", kk, 1],
				"the console's costume %d and weapon 1: %s" % [kk, fs])
		var w := _demo_viewer(LIZARDMAN, "", 0, kk)
		check(w.bout.m.s16(P1 + MotionVM.F_ID) == EnbuDemo.DEMO_ID_ALIAS and w.bout.m.s16(P1 + MotionVM.F_RES_ID) == LIZARDMAN
				and w.bout.m.s16(P1 + 0x232e) == kk, "id 0x38 on Lizardman's resources in costume %d" % kk)
		for i in 3:
			w._vm_tick()
		var want := [0.0, 0.0, 0.0, 0.0, 0.0]
		var own: int = EndingScene.TAIL_WORDS[kk]
		want[own] = 1.0
		check(_weight_words(w.bout.m) == want, "k %d: the kata's script leaves the word %d on: %s" % [kk, own, _weight_words(w.bout.m)])
		check(BoutHarness.word_parts(w.rigs[0].node) == ["weapon_skinned_w%d" % own], "k %d: one tail drawn, the costume's: %s" % [kk, BoutHarness.word_parts(w.rigs[0].node)])
		check(await BoutHarness.drain_sounds(self, w), "the sounds let go")
		# `--demo=14 --fighter=<the tailless body>` alone: regression: the body's default weapon, without the severed tail
		var s := ViewerArgs.parse(PackedStringArray(["--demo=14", "--fighter=" + fs.fighter]), w)
		ViewerArgs.default_files(s)
		check(s.weapon == fs.weapon and s.fighter == fs.fighter, "the tailless body takes the weapon with the tail: %s" % s.weapon)
		w.queue_free()


## Regression: under --side=2 (BoutViewer.side 1) the command line's fighter became the bout's side 1, which the demonstration
## makes absent, and the kata played on the other fighter; game mode 10's fighter is P1 whatever the side asked.
func _side2() -> void:
	var w := _demo_viewer(ZASALAMEL, "", 1)
	check(w.side == 0 and w.rigs[0] == w.rig and w.rig.fm.loaded and not w.rigs[1].fm.loaded,
			"--side=2 on a demonstration: its fighter P1 all the same, side 1 absent")
	BoutHarness.stop_sounds(w)
	w.queue_free()

## A flow's demonstration (GameFlow.console_step's launch): the battle load, whose end goes to phase 0x14 at once (the console's
## battle start FUN_001a4bb0), then the kata, P1 where the bare `--demo` stands him on the same phase frame (the flow's picked
## humans are [false, false]; the demonstration makes P1 the human side all the same, whose feet alone the phase steps).
func _flow(_fs: Dictionary) -> void:
	var bare := _demo_viewer(ZASALAMEL)
	var bare_at := _place_at(bare, FLOW_FRAME)
	check(await BoutHarness.drain_sounds(self, bare), "the bare demonstration's sounds let go")
	bare.queue_free()
	var w := _demo_viewer(ZASALAMEL, LegendFlow.SCENE)
	var r := w.bout.round
	var n := 0
	while r.loading() and n < 400:
		w._vm_tick()
		n += 1
	w._vm_tick()
	check(not r.loading() and r.phase() == EnbuDemo.PHASE and r.demo.length == 1660, "the load's end: phase 0x14 (%x)" % r.phase())
	check(w.bout.ai == null, "no computer brain")
	check(w.bout.vm.gs32(MotionVM.G_HUMAN) == P1, "P1 the human side")
	var at := _place_at(w, FLOW_FRAME)
	check(at == bare_at, "the flow's P1 at phase frame %d %s, the bare run's %s" % [FLOW_FRAME, at, bare_at])
	check(await BoutHarness.drain_sounds(self, w), "the flow's demonstration's sounds let go")
	w.queue_free()


## A flow's demonstration's load as the console runs it (LOAD_POSES; `--now-loading`, BattleLoad.quick_screens off): P1 on the common KH11 in its VS pose (the common motion 0:
## query 0x59 on the fighter record's female byte), the pose's clip to its end, then the next; not drawn (the mode's quiet load);
## the kata (record 0 on the own table) only from phase 0x14; no loop voice keyed before the load's end (FUN_0027c690 there); then
## side 1, without a model, not drawn though the load's end shows both (the console's side 1 has +0x2334 / +0x2338 = 1 too).
## Regressions: the viewer read no common table (motions_0000.glb has none), so the load ran the kata, its first sounds on the VS
## screen and again at the start; the record's female byte 0 (the women in the men's pose); the loops keyed at the stage's load,
## the VS screen's first frame playing them at the last bout's bus level; side 1's model and its shadow lying on the stage.
func _flow_load() -> void:
	BattleLoad.quick_screens = false
	for want in LOAD_POSES:
		if EnbuDemo.files(want[0]).is_empty():
			print("skip: no files of 0x%x's demonstration (make import)" % want[0])
			continue
		var w := _demo_viewer(want[0], LegendFlow.SCENE)
		var r := w.bout.round
		var m := w.bout.m
		var ch := MotionVM.ch(P1, 0)
		var seq := []
		var clip := -1
		var early := []
		var n := 0
		while r.loading() and n < 400:
			w._vm_tick()
			n += 1
			if not r.loading():
				break
			var rec := m.u16(ch + 2)
			if seq.is_empty() or seq[-1][0] != rec:
				seq.append([rec, n])
				if rec == want[1]:
					clip = m.u16(MotionVM.P1 + MotionVM.F_PLAYERS + 2)
			if m.u32(P1 + MotionVM.F_KH11) != BattleLoad.COMMON_KH11_AT and not early.has("own table"):
				early.append("own table")
			if not w.stage_sound.playing.is_empty() and not early.has("loops"):
				early.append("loops")
			if w.rigs[0].node.visible and not early.has("drawn"):
				early.append("drawn")
		var name := "0x%x" % want[0]
		check(m.u8(FighterMotion.PARAMS_AT + FighterInfo.FEMALE) == want[5], "%s: the record's female byte %d" % [name, want[5]])
		check(seq.slice(1) == [[want[1], 2], [want[2], 2 + want[4]]],
				"%s's load: pose %d for its %d frames, then %d (%s)" % [name, want[1], want[4], want[2], seq])
		check(clip == want[3], "%s's pose clip 0x%x (0x%x)" % [name, want[3], clip])
		check(early.is_empty(), "%s's load: no kata, no loop voice, nothing drawn (%s)" % [name, early])
		w._vm_tick()
		check(r.phase() == EnbuDemo.PHASE and m.u16(ch + 2) == 0 and m.u32(P1 + MotionVM.F_KH11) != BattleLoad.COMMON_KH11_AT,
				"%s: the kata from phase 0x14 on its own table" % name)
		check(m.s32(P2 + RoundFlow.F_SHOWN) == 1 and not w.rigs[1].node.visible and w.rigs[0].node.visible,
				"%s: side 1 shown by the load's end yet not drawn (no model), P1 drawn" % name)
		check(w.audio.sound == null or not w.stage_sound.playing.is_empty() or w.stage_sound.voices.is_empty(),
				"%s: the loop voices keyed at the load's end" % name)
		check(await BoutHarness.drain_sounds(self, w), "%s's load's sounds let go" % name)
		w.queue_free()
	BattleLoad.quick_screens = true


## The remake's quick load (BattleLoad.quick, the default): the demonstration's load ends as soon as the stage is in, at most
## QUICK_FRAMES frames, with no VS picture and no NOW LOADING on any frame, nothing drawn, no loop voice before its end; then the
## kata from phase 0x14 on the own table, the loops keyed.  Regression: the 172-frame wait of the console's screen, which in the
## port loads nothing.
func _quick_load() -> void:
	if EnbuDemo.files(ZASALAMEL).is_empty():
		print("skip: no files of Zasalamel's demonstration (make import)")
		return
	var w := _demo_viewer(ZASALAMEL, LegendFlow.SCENE)
	var r := w.bout.round
	var m := w.bout.m
	var ld := r.load
	var seen := []
	var n := 0
	while r.loading() and n < 400:
		w._vm_tick()                                      # each frame as the viewer draws it: after its tick
		n += 1
		if not r.loading():
			break
		if ld.showing() and not seen.has("picture"):
			seen.append("picture")
		if ld.loading_text() and not seen.has("NOW LOADING"):
			seen.append("NOW LOADING")
		if w.rigs[0].node.visible and not seen.has("drawn"):
			seen.append("drawn")
		if not w.stage_sound.playing.is_empty() and not seen.has("loops"):
			seen.append("loops")
	check(ld.quick and n <= QUICK_FRAMES and seen.is_empty(), "the quick load: %d frames (at most %d), nothing shown (%s)" % [n, QUICK_FRAMES, seen])
	w._vm_tick()
	check(r.phase() == EnbuDemo.PHASE and m.u16(MotionVM.ch(P1, 0) + 2) == 0 and m.u32(P1 + MotionVM.F_KH11) != BattleLoad.COMMON_KH11_AT
			and w.rigs[0].node.visible, "the quick load: the kata from phase 0x14 on its own table, drawn")
	check(w.audio.sound == null or not w.stage_sound.playing.is_empty() or w.stage_sound.voices.is_empty(), "the quick load: the loops keyed at its end")
	check(await BoutHarness.drain_sounds(self, w), "the quick load's sounds let go")
	w.queue_free()


## P1's place once the viewer's phase frame reaches `t`.
func _place_at(w: BoutViewer, t: int) -> Vector3:
	var n := 0
	while w.bout.vm.gs32(RoundFlow.G_PHASE_TIME) < t and n < t + 10:
		w._vm_tick()
		n += 1
	var m := w.bout.m
	return Vector3(m.f32(P1 + 0x4420), m.f32(P1 + 0x4424), m.f32(P1 + 0x4428))


## The arcade's step 2 (game/arcade.gd: on in the release build, `console_attract_of`): the exhibition's launch gives both sides' files, the a3 scene and the
## attract's computer sides, and its battle load ends in the scene's phase 0x19; a demonstration's gives P1's files alone.
func _arcade() -> void:
	var script := load("res://game/arcade.gd") as GDScript
	var arc: Node = script.new()
	root.add_child(arc)
	arc.start()
	var f: GameFlow = arc.flow
	check(not f.console_attract, "a debug build's arcade (the tests' engine) without the flag: the arcade's attract alone")
	check(f.demo_fighters == [0x24, 0x23, 0x22], "the console's three demonstrations: %s" % [f.demo_fighters])
	var of := func(args: Array, debug: bool) -> int: return script.console_attract_of(PackedStringArray(args), debug)
	var step2: Dictionary = script.get_script_constant_map().Step2
	check(of.call([], false) == step2.ALL and of.call([], true) == step2.OFF, "the release build plays step 2 with every demonstration, a debug one none")
	check(of.call(["--console-attract"], true) == step2.CONSOLE and of.call(["--console-attract"], false) == step2.CONSOLE
			and of.call(["--console-attract=off"], false) == step2.OFF
			and of.call(["--console-attract=all"], false) == step2.ALL and of.call(["--console-attract=off", "--console-attract=all"], true) == step2.ALL,
			"--console-attract[=all|off] override the build, the last counts")
	check(of.call(["--demo-reel"], true) == step2.REEL and of.call(["--demo-reel", "--console-attract=off"], false) == step2.OFF,
			"--demo-reel: the reel, in either build")
	f.console_attract = true
	var ex: BoutSetup = arc.bout_picked(f.console_step())
	var demo: BoutSetup = arc.bout_picked(f.console_step())
	check(demo.demo == ZASALAMEL and demo.p2 == "" and demo.mode == EnbuDemo.MODE and demo.battle_kind == EnbuDemo.KIND
			and demo.humans == [false, false] and demo.stage == EnbuDemo.files(ZASALAMEL).stage
			and demo.weapon == EnbuDemo.files(ZASALAMEL).weapon, "the arcade's demonstration: P1's files, mode 10: %s" % [demo.fighter])
	check(demo.weapon_words[0] == [EnbuDemo.WEAPON, EnbuDemo.WEAPON] and f.weapon_index[0] == EnbuDemo.WEAPON,
			"the demonstration's load loads WEAP file 1: %s" % [demo.weapon_words])
	if ex == null or not ResourceLoader.exists(EndingScene.asset_path(EndingScene.SCENE_DEMO_VERSUS)):
		print("the arcade's exhibition skipped (no Kilik / Xianghua or exhibition_0161.glb: make import)")
	else:
		check(ex.exhibition == EndingScene.SCENE_DEMO_VERSUS and ex.p2 != "" and ex.mode == GameFlow.MODE_EXHIBITION
				and ex.battle_kind == GameFlow.KIND_EXHIBITION and ex.humans == [false, false],
				"the arcade's exhibition: both sides, the a3 scene, mode 0x13")
		ex.flow = LegendFlow.SCENE
		BoutViewer.next_bout = ex
		var w: BoutViewer = load("res://viewer/viewer.gd").new()
		root.add_child(w)
		w.set_process(false)
		var r := w.bout.round
		var n := 0
		var m := w.bout.m
		var vs := [false, false]                          # each side seen on the common KH11 through the load
		while r.loading() and n < 400:
			w._vm_tick()
			n += 1
			for i in 2:
				vs[i] = vs[i] or m.u32(r.fighters[i] + MotionVM.F_KH11) == BattleLoad.COMMON_KH11_AT
		w._vm_tick()
		w._vm_tick()
		var kh := [m.u32(P1 + MotionVM.F_KH11), m.u32(MotionVM.P2 + MotionVM.F_KH11)]
		var recs := [m.u16(MotionVM.ch(P1, 0) + 2), m.u16(MotionVM.ch(MotionVM.P2, 0) + 2)]
		check(r.ending != null and r.phase() == EndingScene.PHASE, "the exhibition's load ends in phase 0x19 (%x)" % r.phase())
		check(vs == [true, true] and not kh.has(BattleLoad.COMMON_KH11_AT)
				and not recs.has(4) and not recs.has(7) and not recs.has(9) and not recs.has(12),
				"the exhibition's load: the VS poses on the common KH11, the scene on each side's own (kind 1's match reset; the console's records 4572 and on): %s %s" % [kh, recs])
		check(await BoutHarness.drain_sounds(self, w), "the exhibition's sounds let go")
		w.queue_free()
	root.remove_child(arc)
	arc.free()
	await _arcade_all(script)


## The release build's default (--console-attract=all) through the arcade: the flow's list is every fighter with files
## (EnbuDemo.all_fighters), and the arcade
## launches each with its own files; Olcadan (the random-fighter id) keeps his own body and kata 659, with no weapon, no pick,
## no weapon 7 (FUN_001a1568's mode-10 return); Abyss his body with his copy of Zasalamel's kata.
func _arcade_all(script: GDScript) -> void:
	var arc: Node = script.new()
	root.add_child(arc)
	arc.start(PackedStringArray(), false)                 # the release build without flags
	var f: GameFlow = arc.flow
	check(BattleLoad.quick_screens, "the arcade's default: the quick load before the demonstrations")
	check(f.console_attract and f.demo_fighters == EnbuDemo.all_fighters() and f.demo_fighters.slice(0, 3) == [0x24, 0x23, 0x22],
			"the release build: step 2 on, every demonstration after the exhibition: %s" % [f.demo_fighters])
	var want := {0x25: ["fighter_0164.glb", "motions_0659.glb", ""],
			0x26: ["fighter_0170.glb", "motions_0657_38.glb", "weapon_0585.glb"]}
	var seen := []
	for _i in f.demo_fighters.size() + 1:
		var l := f.console_step()
		if not l.has("demo"):
			continue
		var p: BoutSetup = arc.bout_picked(l)
		seen.append(p.demo)
		if want.has(l.demo):
			var files := [p.fighter.get_file(), p.motions.get_file(), p.weapon.get_file()]
			check(files == want[l.demo] and p.weapon_words[0] == [EnbuDemo.WEAPON, EnbuDemo.WEAPON],
					"0x%x's demonstration through the arcade: %s, weapon words %s" % [l.demo, files, p.weapon_words])
	check(seen == f.demo_fighters and f.demo_index == 0, "every listed demonstration launched once, then the exhibition: %s" % [seen])
	root.remove_child(arc)
	arc.free()
	arc = script.new()                                    # --demo-reel: no logos, the exhibition first, the whole list
	root.add_child(arc)
	arc.start(PackedStringArray(["--demo-reel", "--now-loading"]), true)
	f = arc.flow
	check(not BattleLoad.quick_screens, "--now-loading: the console's load screen kept")
	BattleLoad.quick_screens = true
	check(f.demo_reel and f.console_attract and f.demo_fighters == EnbuDemo.all_fighters() and f.next_scene == GameFlow.BATTLE
			and f.launch.get("mode", -1) == GameFlow.MODE_EXHIBITION and f.demo_index == 1,
			"--demo-reel: the exhibition launched from the start, every demonstration after it")
	check(arc._hint == null, "--demo-reel: no PRESS F2 FOR GAME OPTIONS over the reel")
	for _i in 40:
		f.step(PackedInt32Array([0, 0]))
	arc._render()
	check(f.scene == GameFlow.BATTLE and arc._bg.visible and not arc._screen.visible,
			"scene 8 without a bout on screen: the dark background, no text (regression: the engine's grey clear colour)")
	root.remove_child(arc)
	arc.free()
	arc = script.new()                                    # the reel starts after the flags: --title does not replace it
	root.add_child(arc)
	arc.start(PackedStringArray(["--demo-reel", "--title"]), true)
	f = arc.flow
	check(f.next_scene == GameFlow.BATTLE and f.launch.get("mode", -1) == GameFlow.MODE_EXHIBITION and f.demo_index == 1,
			"--demo-reel --title: the reel's exhibition launched all the same (regression: the title replaced it, the exhibition lost)")
	root.remove_child(arc)
	arc.free()


## --console-attract=all's demonstrations (EnbuDemo.all_fighters): every fighter with a record, each in the viewer with its own kata
## (Olcadan his own 659 on his body with no weapon, FUN_001a1568 keeping his id in mode 10; Abyss his copy of Zasalamel's kata on
## his model: regressions, the kata went by the catalog's owner and to Zasalamel's skeleton), weapon 1 (Olcadan's box: a regression too), at its record's place, no
## unported command for KATA_FRAMES frames; with SC3_ENBU_ALL=1 each runs to its length.
func _all_katas() -> void:
	var ids := EnbuDemo.all_fighters()
	if ids.size() < ALL_DEMOS.size():
		print("all the demonstrations: %d of %d have their files (make import): the others skipped" % [ids.size(), ALL_DEMOS.size()])
	else:
		check(ids == ALL_DEMOS, "every record's fighter, the console's three first: %s" % [ids])
	var full := OS.get_environment("SC3_ENBU_ALL") != ""
	for id in ids:
		var fs := EnbuDemo.files(id)
		var kata := Roster.demo_slot(id)
		var olcadan: bool = id == Roster.RANDOM_ID
		var own: String = "res://assets/" + EnbuDemo.LIZARD_WEAPON if fs.id == EnbuDemo.DEMO_ID_ALIAS else WeaponAttach.path_of(id, EnbuDemo.WEAPON)
		check(fs.w == (-1 if olcadan else EnbuDemo.WEAPON) and fs.weapon == ("" if olcadan else own) and fs.motions.get_file()
				== ("motions_%04d_%02d.glb" % [kata, id] if Roster.resource_id(id) != id else "motions_%04d.glb" % kata),
				"0x%x: its kata %s and weapon %d %s" % [id, fs.motions.get_file(), fs.w, fs.weapon.get_file()])
		var w := _demo_viewer(id)
		var r := w.bout.round
		var m := w.bout.m
		var parts := w.rig.node.find_children("*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool: return n.has_meta(WeaponAttach.PART))
		check(parts.is_empty() == olcadan
				and [m.s16(P1 + 0x235a), m.s16(P1 + 0x235c)] == ([-1, 0] if olcadan else [fs.w, fs.w]),
				"0x%x: a weapon on the body but on Olcadan's, the words %d %d" % [id, m.s16(P1 + 0x235a), m.s16(P1 + 0x235c)])
		w._vm_tick()
		var rec := EnbuDemo.record(id)
		var at := Vector3(m.f32(P1 + 0x4420), m.f32(P1 + 0x4424), m.f32(P1 + 0x4428))
		check(r.phase() == EnbuDemo.PHASE and r.demo.length == rec.length and at.is_equal_approx(rec.place),
				"0x%x: phase 0x14, its record's length %d and place %s (%s)" % [id, rec.length, rec.place, at])
		var n := 0
		while not r.demo.over and n < (rec.length + 10 if full else KATA_FRAMES):
			w._vm_tick()
			n += 1
		check(w.bout.vm.unknown.is_empty(), "0x%x: nothing unported: %s" % [id, w.bout.vm.unknown])
		if full:
			check(r.demo.over and n == rec.length and w.bout.vm.gs32(RoundFlow.G_PHASE_TIME) == rec.length,
					"0x%x: its length ends it at phase frame %d (%d ticks after frame 0)" % [id, rec.length, n])
		check(await BoutHarness.drain_sounds(self, w), "0x%x: the sounds let go" % id)
		w.queue_free()


## SC3_ENBU_CAPTURE: each captured fighter's demonstration in the viewer against every captured run of it.  A camera shake turns on
## one bit of the game's frame counter (CameraShake), which each run enters its phase with odd or even: the port runs with both.
func _capture(path: String) -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	if ref == null or not ref.has("runs"):
		check(false, "SC3_ENBU_CAPTURE %s: no runs" % path)
		return
	var ids := {}
	for run in ref.runs:
		ids[Vector2i(int(run.id), int(run.get("k", 0)))] = true
	for own: Vector2i in ids:
		var id := own.x
		var fs := EnbuDemo.files(id, own.y)
		if fs.is_empty() or id == EnbuDemo.DEMO_ID_ALIAS and fs.id != id:
			print("capture of 0x%x skipped (no files: make import%s)" % [id, ", make console-assets" if not fs.is_empty() else ""])
			continue
		var ports := [await _demo_frames(id, 0, own.y), await _demo_frames(id, 1, own.y)]
		var length: int = ports[0].length
		for run in ref.runs:
			if Vector2i(int(run.id), int(run.get("k", 0))) != own:
				continue
			if not run.get("words", []).is_empty():
				check(run.words == ports[0].words, "0x%x k %d: the weapon's weight words %s (the port's %s)" % [id, own.y, run.words, ports[0].words])
			check(int(run.stage) == EnbuDemo.stage_of(id) and int(run.length) == length,
					"0x%x: the stage %d and length %d (the port's %d / %d)" % [id, run.stage, run.length, EnbuDemo.stage_of(id), length])
			var rows := {}
			for f in run.frames:                         # the last read of each phase frame (a frame's first may be torn)
				rows[int(f[0])] = f
			var other := OTHER_BODIES.has([id, own.y])
			var fits := ports.map(func(p: Dictionary) -> Dictionary: return _fit(rows, p.frames, other))
			var fit: Dictionary = fits[0] if fits[0].eye_sum <= fits[1].eye_sum else fits[1]
			check(fit.places > 0 and fit.place_p99 <= POS_P99 and fit.height <= HEIGHT and fit.place_max <= TORN and fit.late <= fit.places * LATE
					and fit.ahead <= fit.places * AHEAD
					and fit.eye_p99 <= EYE_P99 and rows.size() > (rows.keys().max() - rows.keys().min()) * MIN_ROWS,
					"0x%x k %d (%d frames, %d late, %d ahead): place p99 %.4f max %.4f height %.4f, eye p99 %.6f max %.4f" % [id, own.y, rows.size(),
					fit.late, fit.ahead, fit.place_p99, fit.place_max, fit.height, fit.eye_p99, fit.eye_max])


## The port's demonstration of `id` in costume `kk`: {length, words: the weapon file's weight words at its end, frames: phase frame ->
## [P1's place, the drawn eye]}, the frame counter `odd` later.
func _demo_frames(id: int, odd: int, kk := 0) -> Dictionary:
	var w := _demo_viewer(id, "", 0, kk)
	var m := w.bout.m
	w.vm_frames += odd                               # the frame counter DAT_00399590 (_vm_tick)
	var frames := {}
	var demo := w.bout.round.demo
	var n := 0
	while demo != null and not demo.over and n < EnbuDemo.record(0).length:
		w._vm_tick()
		n += 1
		if w.bout.round.phase() == EnbuDemo.PHASE:
			frames[w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)] = [Vector3(m.f32(P1 + 0x4420), m.f32(P1 + 0x4424), m.f32(P1 + 0x4428)),
				w.cameras.shown.origin]
	var length := demo.length if demo != null else 0
	var words := _weight_words(m)
	check(await BoutHarness.drain_sounds(self, w), "0x%x: the sounds let go" % id)
	w.queue_free()
	return {length = length, words = words, frames = frames}


## The weight words of P1's weapon file by entry, 0 for a null one; [] for an empty table.
func _weight_words(m: EeMem) -> Array:
	var table := m.u32(m.u32(m.u32(P1 + 0x22d4) + 0x50) + MotionCmd.MODEL_TABLE)
	return range(m.s32(table)).map(func(i: int) -> float:
		var at := m.u32(table + 4 + 4 * i)
		return m.f32(at) if at != 0 else 0.0)


## A captured run's rows (phase frame -> demo-ref's frame) on the port's `frames`: the distances of the places and the eyes.  The
## game's frame t is the port's tick that ends with the head of t + 1; a read before the frame's own step shows the frame before
## (`late`), one whose place came after the next frame's step that frame's (`ahead`).  `floor_only` (OTHER_BODIES): the places on
## the floor alone, the heights' largest difference apart (`height`).
func _fit(rows: Dictionary, frames: Dictionary, floor_only := false) -> Dictionary:
	var height := 0.0
	var dp := []
	var de := []
	var late := 0
	var ahead := 0
	for pf in rows:
		if pf < 1 or not frames.has(pf) or not frames.has(pf + 1):
			continue
		var f: Array = rows[pf]
		var place := Vector3(f[1], f[2], f[3])
		if floor_only:
			height = maxf(height, absf(place.y - frames[pf + 1][0].y))
			place.y = frames[pf + 1][0].y
		var now := place.distance_to(frames[pf + 1][0])
		var before := place.distance_to(frames[pf][0])
		var off := minf(now, before)
		var next := place.distance_to(frames[pf + 2][0]) if off > POS_P99 and frames.has(pf + 2) else INF
		if next < off:
			ahead += 1
		else:
			late += int(before < now)
		dp.append(minf(off, next))
		var eye := Vector3(f[5], f[6], f[7])
		de.append(minf(eye.distance_to(frames[pf + 1][1]), eye.distance_to(frames[pf][1])))
	dp.sort()
	de.sort()
	var q := func(a: Array, p: float) -> float: return a[mini(int(a.size() * p), a.size() - 1)] if not a.is_empty() else INF
	return {height = height, places = dp.size(), late = late, ahead = ahead, place_p99 = q.call(dp, 0.99), place_max = q.call(dp, 1.0), eye_p99 = q.call(de, 0.99),
			eye_max = q.call(de, 1.0), eye_sum = de.reduce(func(a: float, d: float) -> float: return a + d, 0.0)}
