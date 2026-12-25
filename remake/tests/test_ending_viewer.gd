extends SceneTree
## The Standard ending in the viewer (viewer/viewer.gd `_arm_ending`, viewer/bout_cameras.gd `_ending_camera`, docs/03 2.4.1 "The ending"): a flow's last
## battle arms the a3 scene of `BoutSetup.ending` on the round, the human's last win plays it in phase 0x19 (the scene's camera
## track on sub-camera 3, the clips of bank 3 on both fighters, the hidden side), and the result the flow takes back says the
## scene ran.
##
##   godot --headless --path remake --script res://tests/test_ending_viewer.gd
##
## Needs the viewer assets (make import: fighter_0158 / fighter_0170, motions_0656, a stage, ending_0075.glb); skipped without.
## The console's martial-arts demo as `--exhibition` runs it (`BoutSetup.exhibition`): the scene from phase 0x19's frame 0 on the game's
## camera, both fighters on their clips, to its end; needs fighter_0068 / fighter_0074, motions_0627 / motions_0629 and
## exhibition_0161.glb.  Lizardman's demo 0xa0 needs fighter_0080 / fighter_0081, motions_0631, stage_0216 and exhibition_0160.glb.
## With SC3_TAIL_CAPTURE=<absolute path of work/captures/console_tail_swing1.json> (and the console's files, make console-assets) the
## severed tail's joint and ten springs against the console on every captured frame.

const ASSETS := "res://assets/"
const STAGE := ASSETS + "stage_0102.glb"
const P1 := MotionVM.P1
const P2 := MotionVM.P2
const CLIP_HUMAN := 0x3003                # Zasalamel's pack 0656: the human's clip of scene 0x4b (the capture's), the computer's 0x3002
const CLIP_COMPUTER := 0x3002
const EYE_AT_5 := Vector3(0.533999, 4.508163, -1.563609)    # the capture's sub-camera 3 at phase frame 5 (tests/test_ending.gd)
const ENDING_FILES := ["fighter_0158.glb", "fighter_0170.glb", "motions_0656.glb", "ending_0075.glb", "stage_0102.glb"]
const DEMO_FILES := ["fighter_0068.glb", "fighter_0074.glb", "motions_0627.glb", "motions_0629.glb", "exhibition_0161.glb", "stage_0102.glb"]
const DEMO_END := 1353                    # the demo's end flag at phase frame 1352 (tests/test_ending.gd)
const LIZARD_FILES := ["fighter_0080.glb", "fighter_0081.glb", "motions_0631.glb", "exhibition_0160.glb", "stage_0216.glb"]
const LIZARD_SWAP := 537                  # 0xa0: side 1 hidden, side 0 shown at script time 536 (phase frame 537)
const LIZARD_CLIPS := [[1, 0x3001], [501, 0x3002], [1111, 0x3003]]   # [phase frame, the clip both sides play from it]
const LIZARD_END := 1232                  # its end flag at phase frame 1231 (script time 1230)
const TAIL_ROOT := "buki_3"                # the severed tail's joint and last spring bone in the console's weapon file
const TAIL_TIP := "LIZ1p_SHIPPO10__SWING"
const TAIL_SLOT := 23                      # the joint's engine bone; the springs LIZ1p_SHIPPO01 .. 10 from TAIL_SPRINGS on
const TAIL_SPRINGS := 141
const TAIL_FRAMES := 400                   # at least so many captured frames from the swap on compare (SC3_TAIL_CAPTURE)
const TAIL_EPS := 1e-3
const TAIL_TORN := 1                       # frames of a capture that may be off: 861 of console_tail_swing1.json, read as the pass turned its arrays
## The console's places of the joint and the tip at phase frames, on the hip's bone koshi the first [C capture, tools/console_capture.py's
## scene 0xa0 of 2026-12-25]: whole in the swing, in the air, on the floor, and as it lies while he looks round.
const TAIL_PLACES := {545: [Vector3(-0.053, 1.321, 0.865), Vector3(-0.115, 1.294, -0.586)], 600: [Vector3(-0.089, 0.489, 1.926), Vector3(0.103, 1.930, 0.836)],
		700: [Vector3(-0.107, 0.105, 2.892), Vector3(-0.036, 0.917, 1.651)], 900: [Vector3(-0.116, 0.105, 2.889), Vector3(-0.474, 0.645, 1.640)],
		1200: [Vector3(-0.116, 0.105, 2.886), Vector3(-0.352, 0.489, 1.518)]}
const SOUNDS_FX := [2000, 2015, 6016, 1010, 1012]   # PLAY_SE, PLAY_VOICE_SEQUENCE, BONE_DUST, BONE_TRACKER, SPAWN_COLOR_FX_A

var failures := 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


## Whether `files` are all in the assets (else a note that `what` is skipped).
func _have(files: Array, what: String) -> bool:
	for f in files:
		if not ResourceLoader.exists(ASSETS + f):
			print("%s skipped (no %s: run make import)" % [what, f])
			return false
	return true


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A flow's last battle with the ending `ending` (0 none); `side` the viewer's --side (BoutViewer.side) before its set-up.
func _viewer(ending: int, side := 0) -> BoutViewer:
	var b := BoutSetup.files(STAGE, ASSETS + "fighter_0158.glb", ASSETS + "motions_0656.glb", "", ASSETS + "fighter_0170.glb",
		ASSETS + "motions_0656.glb")
	b.flow = LegendFlow.SCENE
	b.mode = GameFlow.MODE_STANDARD
	b.humans = [true, false]
	b.ending = ending
	BoutViewer.next_bout = b
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	w.side = side
	root.add_child(w)
	w.set_process(false)
	return w


## Phase 5 over a round the human (side 0) won with the match's last win, then ticks until phase 0x19 (or `limit`).
func _win(w: BoutViewer, limit: int) -> void:
	var r := w.bout.round
	var m := w.bout.m
	for f in [P1, P2]:
		m.w32(f + RoundFlow.NEEDED, 2)
	m.w16(P1 + RoundFlow.WINS, 2)
	m.w8(MotionVM.g(RoundFlow.G_WINNER), 0)
	r.set_phase(5)
	w._vm_tick()
	m.w32(MotionVM.g(RoundFlow.G_HOLD), 1)
	var n := 0
	while r.phase() != EndingScene.PHASE and n < limit:
		w._vm_tick()
		n += 1


func _run() -> void:
	if _have(ENDING_FILES, "ending viewer test"):
		await _ending()
		await _side2("a flow's bout", _viewer(0, 1))
	if _have(DEMO_FILES, "martial-arts demo viewer test"):
		await _exhibition()
		await _side2("an exhibition", _exhibition_viewer(1))
	if _have(LIZARD_FILES, "Lizardman's demo viewer test"):
		await _lizard_demo()
	# regression: the scenes' scripts run with fighter 0 and their queries read 0x22cc / wrote 0x426e (MotionQuery's EVENT_FIGHTER)
	check(EeMem.missing.is_empty(), "no access outside the memory regions: %s" % [EeMem.missing.keys().map(func(x): return "0x%x" % x)])
	BoutViewer.next_bout = null
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## The demo 0xa1 (`--exhibition`): armed at the bout's set-up in phase 0x19 without a flow, its clips on both sides from the scene's
## first frame, its camera track alone, no viewer HUD, and its end (the command line's viewer then reloads to play it again).
func _exhibition() -> void:
	var w := _exhibition_viewer()
	var r := w.bout.round
	check(r.ending != null and r.ending.scene == EndingScene.SCENE_DEMO_VERSUS and w.bout.on_event.is_valid()
			and r.phase() == EndingScene.PHASE, "the demo is armed in phase 0x19 at the set-up")
	check(w.cameras.bout_cam_on and not w.hud.visible, "the game's camera, no viewer HUD")
	for k in 6:
		w._vm_tick()
	var clip := func(f: int) -> int: return w.bout.m.s16(f + MotionVM.F_PLAYERS + 2) & 0xffff
	check(r.ending.started and clip.call(P1) == 0x3003 and clip.call(P2) == 0x3007,
			"Kilik and Xianghua play the clips 0x3003 / 0x3007 (0x%x / 0x%x)" % [clip.call(P1), clip.call(P2)])
	check(w.rigs[0].node.visible and w.rigs[1].node.visible, "both sides drawn")
	check(r.ending.camera_track == 0 and w.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0, "the scene's camera track drives the view")
	var guard := 0
	while not r.ending_over and guard < DEMO_END + 10:
		w._vm_tick()
		guard += 1
	check(r.ending_over and not r.ending.skipped and w.bout.vm.gs32(RoundFlow.G_PHASE_TIME) == DEMO_END,
			"the demo ends at phase frame %d (%d)" % [DEMO_END, w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)])
	check(w.bout.vm.unknown.is_empty(), "nothing unported: %s" % [w.bout.vm.unknown])
	check(await BoutHarness.drain_sounds(self, w), "the demo's sounds let go")   # BGM 45 fading out: a playback at the quit leaks
	w.queue_free()


## The demo 0xa1 (Kilik on side 0, Xianghua on side 1); `side` the viewer's --side (BoutViewer.side) before its set-up.
func _exhibition_viewer(side := 0) -> BoutViewer:
	var b := BoutSetup.files(STAGE, ASSETS + "fighter_0068.glb", ASSETS + "motions_0627.glb", "", ASSETS + "fighter_0074.glb",
		ASSETS + "motions_0629.glb")
	b.exhibition = EndingScene.SCENE_DEMO_VERSUS
	BoutViewer.next_bout = b
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	w.side = side
	root.add_child(w)
	w.set_process(false)
	return w


## Regression: under --side=2 (BoutViewer.side 1) the command line's fighter became the bout's side 1 in every bout, so the P1
## file of an exhibition or of a flow's bout joined as P2 and the scene's sides swapped; the game sets those sides itself.
func _side2(what: String, w: BoutViewer) -> void:
	check(w.side == 0 and w.rigs.size() == 2 and w.rigs[0] == w.rig and w.rig.fm.f == P1,
			"--side=2 on %s: the command line's fighter P1 all the same" % what)
	check(await BoutHarness.drain_sounds(self, w), "%s's sounds let go" % what)
	w.queue_free()


func _ending() -> void:
	# A last battle without its scene's glb is not armed (the flow goes on to the staff roll); a battle before it has none.
	var w := _viewer(0)
	check(w.bout.round.ending == null and w.bout.on_event == Callable(), "no ending scene: nothing armed")
	check(await BoutHarness.drain_sounds(self, w), "the ending's sounds let go")
	w.queue_free()
	w = _viewer(EndingScene.SCENE_ABYSS)
	var r := w.bout.round
	check(r.ending != null and r.ending.scene == EndingScene.SCENE_ABYSS and w.bout.on_event.is_valid(), "the last battle arms a3 0x4b")
	var n := 0
	while r.loading() and n < 400:                        # the battle load, then the stage intro: phase 6
		w._vm_tick()
		n += 1
	_win(w, 40)
	check(r.phase() == EndingScene.PHASE and not r.match_over, "the human's last win: phase 0x19, the bout goes on")
	for k in 6:                                           # phase frames 0 .. 5
		w._vm_tick()
	var pt := w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)
	check(r.ending.started and pt >= 4, "the scene runs (phase frame %d)" % pt)
	var clip := func(f: int) -> int: return w.bout.m.s16(f + MotionVM.F_PLAYERS + 2) & 0xffff
	check(clip.call(P1) == CLIP_HUMAN and clip.call(P2) == CLIP_COMPUTER,
			"the fighters play the scene's clips 0x%x / 0x%x of bank 3 (0x%x / 0x%x)" % [CLIP_HUMAN, CLIP_COMPUTER, clip.call(P1), clip.call(P2)])
	check(w.rigs[0].node.visible and w.rigs[1].node.visible, "both sides drawn in the scene's first half")
	check(r.ending.camera_track == 0 and w.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0 and w.cameras.throw_cam.weight(0) == 0.0,
			"the scene's camera track alone drives the view")
	var guard := 0
	while w.bout.vm.gs32(RoundFlow.G_PHASE_TIME) < 5 and guard < 5:
		w._vm_tick()
		guard += 1
	var eye := CameraBlend.transform(w.bout.m, BoutCameras.DIRECTOR_AT).origin
	check(w.bout.vm.gs32(RoundFlow.G_PHASE_TIME) == 5 and eye.distance_to(EYE_AT_5) < 1e-3,
			"the view's eye at phase frame 5 is the captured one (%s)" % [eye])
	w.flow_scene = ""                                     # no way back to a flow here: the match end would leave the scene
	for k in 800:                                         # to the scene's end (the script's t = 740)
		if r.ending_over:
			break
		w._vm_tick()
	check(r.ending_over and r.match_over and w._result().ending, "the scene ends by itself: the result says it played")
	check(w.rigs[0].node.visible and not w.rigs[1].node.visible, "from frame 390 on the computer's side is hidden, the human's stands")
	check(await BoutHarness.drain_sounds(self, w), "the ending's sounds let go")
	w.queue_free()


## Whether the weapon meshes (WeaponAttach.PART) of rigs `a` and `b` are the same meshes (surfaces and vertex counts) drawn at one
## place: the skins' bound bones at the same global poses (within 1 mm), or the meshes' own transforms for an unskinned one.
func _weapons_one(a: Node3D, b: Node3D) -> bool:
	var parts := func(n: Node3D) -> Array:
		return n.find_children("*", "MeshInstance3D", true, false).filter(func(mi): return mi.has_meta(WeaponAttach.PART))
	var shape := func(mi: MeshInstance3D) -> Array:
		return range(mi.mesh.get_surface_count()).map(func(k): return mi.mesh.surface_get_array_len(k))
	var places := func(mi: MeshInstance3D) -> Array:
		var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		if sk == null or mi.skin == null:
			return [mi.global_transform]
		return range(mi.skin.get_bind_count()).map(func(k):
			var bone := sk.find_bone(mi.skin.get_bind_name(k)) if mi.skin.get_bind_name(k) != &"" else mi.skin.get_bind_bone(k)
			return sk.global_transform * sk.get_bone_global_pose(bone))
	var pa: Array = parts.call(a)
	var pb: Array = parts.call(b)
	if pa.is_empty() or pa.size() != pb.size():
		print("  weapon meshes %d / %d" % [pa.size(), pb.size()])
		return false
	for i in pa.size():
		if shape.call(pa[i]) != shape.call(pb[i]):
			print("  weapon mesh %d: %s %s / %s %s" % [i, pa[i].name, shape.call(pa[i]), pb[i].name, shape.call(pb[i])])
			return false
		var qa: Array = places.call(pa[i])
		var qb: Array = places.call(pb[i])
		if qa.is_empty() or qa.size() != qb.size():
			print("  weapon mesh %d (%s): %d / %d places" % [i, pa[i].name, qa.size(), qb.size()])
			return false
		for k in qa.size():
			if qa[k].origin.distance_to(qb[k].origin) > 1e-3 or not qa[k].basis.is_equal_approx(qb[k].basis):
				print("  weapon mesh %d (%s) place %d: %s / %s" % [i, pa[i].name, k, qa[k].origin, qb[k].origin])
				return false
	return true


## Lizardman's demo 0xa0 (`--exhibition=0xa0`, EndingScene.EXHIBITION_SIDES): side 0 runs the routing as fighter id 56, on the
## console disc's files where there are any (EndingScene.CONSOLE_SIDE: his body without the tail, the tail on his weapon), else on
## Lizardman's second costume, side 1 as Lizardman; both play the clips 0x3001 .. 0x3003 on one spot, side 1 drawn first, side 0
## from the swap, when side 1 keeps only its weapon (4008(1, 0, 1)); only side 1's scripts make sounds and effects.  The tail falls
## and lies as the console's (TAIL_PLACES; regressions: the tail stayed on, the weapon's springs were reset at the camera's cuts and
## the root's x / z took the hip scale).
func _lizard_demo() -> void:
	var fs := EndingScene.exhibition_files(EndingScene.SCENE_DEMO_LIZARDMAN)
	var disc: Array = EndingScene.CONSOLE_SIDE[EndingScene.SCENE_DEMO_LIZARDMAN].map(func(f: String) -> String: return ASSETS + f)
	var console := disc.all(func(p: String) -> bool: return ResourceLoader.exists(p))
	print("Lizardman's demo on ", "the console's files" if console else "the arcade's files (the tail's checks skipped: make console-assets)")
	check([fs.fighter, fs.weapon] == (disc if console else [ASSETS + "fighter_0081.glb", WeaponAttach.path_of(EndingScene.LIZARDMAN, 0)])
			and fs.p2 == ASSETS + "fighter_0080.glb" and fs.stage == ASSETS + "stage_0216.glb" and fs.p2_weapon == "" and fs.weapon != "",
			"0xa0's files: side 0's, Lizardman's first costume on side 1, stage 12 (%s)" % [fs])
	var cli := BoutSetup.new()                          # the command line's `--exhibition=0xa0`
	cli.exhibition = EndingScene.SCENE_DEMO_LIZARDMAN
	ViewerArgs.default_files(cli)
	check(cli.stage == fs.stage and cli.fighter == fs.fighter and cli.p2 == fs.p2 and cli.weapon == fs.weapon
			and cli.p2_weapon == "", "--exhibition=0xa0 takes the scene's files, side 0's weapon included")
	var b := BoutSetup.files(fs.stage, fs.fighter, ViewerCatalog.motions_of(fs.fighter, "res://assets"), fs.weapon, fs.p2,
		ViewerCatalog.motions_of(fs.p2, "res://assets"), fs.p2_weapon)
	b.exhibition = EndingScene.SCENE_DEMO_LIZARDMAN
	BoutViewer.next_bout = b
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	var r := w.bout.round
	var m := w.bout.m
	var made := [{}, {}]                                  # the side's sound and effect commands (vm.on_effect)
	var own: Callable = w.bout.vm.on_effect
	w.bout.vm.on_effect = func(f: int, id: int, args) -> void:
		if id in SOUNDS_FX:
			made[0 if f == P1 else 1][id] = true
		if own.is_valid():
			own.call(f, id, args)
	var clip := func(f: int) -> int: return m.s16(f + MotionVM.F_PLAYERS + 2) & 0xffff
	var pt := func() -> int: return w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)
	var tail := _tail_capture(OS.get_environment("SC3_TAIL_CAPTURE")) if console else {}
	var off := []                                         # per captured frame the bones' largest distance
	var clips_ok := true
	var guard := 0
	while not r.ending_over and guard < LIZARD_END + 10:
		w._process(BoutViewer.FRAME)                         # a whole frame: the springs run after the tick
		guard += 1
		if console and TAIL_PLACES.has(pt.call()):
			_tail_places(w.rigs[0], pt.call())
		if pt.call() >= LIZARD_SWAP and tail.has(pt.call()):
			for places: Dictionary in tail[pt.call()]:
				off.append(_tail_off(w.rigs[0], places))
		for c in LIZARD_CLIPS:
			if pt.call() == c[0] + 1 and (clip.call(P1) != c[1] or clip.call(P2) != c[1]):
				clips_ok = false
				print("  phase frame %d: clips 0x%x / 0x%x, not 0x%x" % [pt.call(), clip.call(P1), clip.call(P2), c[1]])
		if pt.call() == 2:
			check(m.s16(P1 + MotionVM.F_ID) == EndingScene.DEMO_LIZARD_ID and m.s16(P2 + MotionVM.F_ID) == EndingScene.LIZARDMAN,
					"side 0 routes as id 56, side 1 as Lizardman (%d / %d)" % [m.s16(P1 + MotionVM.F_ID), m.s16(P2 + MotionVM.F_ID)])
			check(not w.rigs[0].node.visible and w.rigs[1].node.visible, "side 1 alone drawn at first")
		elif pt.call() == LIZARD_SWAP:
			check(w.rigs[0].node.visible and _drawn(w.rigs[0].node) == [true, true], "side 0 drawn from the swap, body and weapon")
			if console:                                    # regression: the blue tail of another costume lay over the green fighter's
				check(BoutHarness.word_parts(w.rigs[0].node) == ["weapon_skinned_w1"], "the tail of his costume alone: %s" % [BoutHarness.word_parts(w.rigs[0].node)])
			check(m.s32(P2 + RoundFlow.F_SHOWN) == 0 and m.s32(P2 + RoundFlow.F_WEAPON_SHOWN) == 1 and w.rigs[1].node.visible
					and _drawn(w.rigs[1].node) == [false, true], "side 1 keeps its weapon, its body hidden (%s)" % [_drawn(w.rigs[1].node)])
			# regression: the effects read the body's draw byte (+0x22d0's +0x69), not the node drawn for its weapon alone
			check(not FighterRig.body_drawn(w.rigs[1].node) and FighterRig.body_drawn(w.rigs[0].node)
					and not w.effect_lights.shown.call(P2) and w.effect_lights.shown.call(P1),
					"the effects take side 1 as not drawn, side 0 as drawn")
		elif pt.call() == LIZARD_SWAP + 180:
			check(_joints_one(w.rigs) if console else _weapons_one(w.rigs[0].node, w.rigs[1].node),
					"the two weapons drawn after the swap are one: the same meshes on one spot")
	if not tail.is_empty():
		var far := off.filter(func(d: float) -> bool: return d > TAIL_EPS)
		print("the tail against the console: %d frames, %d over %.1f mm (%s), the others at most %.2f mm off" % [off.size(), far.size(), 1e3 * TAIL_EPS,
				far, 1e3 * off.filter(func(d: float) -> bool: return d <= TAIL_EPS).max()])
		check(off.size() > TAIL_FRAMES and far.size() <= TAIL_TORN, "the tail on every captured frame within %.1f mm of the console's" % [1e3 * TAIL_EPS])
	check(clips_ok, "both sides play 0x3001 / 0x3002 / 0x3003 from the phase frames 1 / 501 / 1111")
	check(r.ending_over and pt.call() == LIZARD_END, "the demo ends at phase frame %d (%d)" % [LIZARD_END, pt.call()])
	check(made[0].is_empty() and made[1].has(2000) and made[1].has(1010) and made[1].has(6016),
			"only side 1 makes sounds and effects (side 0 %s, side 1 %s)" % [made[0].keys(), made[1].keys()])
	check(w.bout.vm.unknown.is_empty(), "nothing unported: %s" % [w.bout.vm.unknown])
	check(await BoutHarness.drain_sounds(self, w), "Lizardman's demo's sounds let go")
	w.queue_free()


## Whether the axe and the shield of both sides hang on one spot (the console's weapon file has its own meshes of them).
func _joints_one(rigs: Array) -> bool:
	return ["buki_1", "buki_2"].all(func(n: String) -> bool: return _bone_at(rigs[0], n).distance_to(_bone_at(rigs[1], n)) < 1e-3)


func _bone_at(rig: FighterRig, bone: String) -> Vector3:
	return (rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone(bone))).origin


## The matrix arrays of a capture of the scene on the console (tools/swing_capture.py scene, console_tail_swing1.json): {phase
## frame: [{engine bone: its place}, ..]} of the tail's joint and its ten springs, the frames read during a pass left out (a spring's
## particle off its bone's axis).  The phase's time ticks at the frame's head and the pass comes later, so a read between the two
## holds the frame before's array; the ring tells: each pass turns it by one, so its index less the time is one lower then.
func _tail_capture(path: String) -> Dictionary:
	var out := {}
	if path == "":
		print("the tail's capture check skipped (set SC3_TAIL_CAPTURE)")
		return out
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ring: Array = cap.layout.matrix_buffers
	var phase := func(fr: Dictionary) -> int:
		return posmod(ring.find(float(Marshalls.base64_to_raw(fr.blocks.matptr).decode_u32(0))) - int(fr.counter), ring.size())
	var phases: Array = cap.frames.map(phase)
	var passed: int = range(ring.size()).reduce(func(a: int, b: int) -> int: return b if phases.count(b) > phases.count(a) else a)
	for k in cap.frames.size():
		var fr: Dictionary = cap.frames[k]
		var b: Dictionary = fr.blocks
		var raw := Marshalls.base64_to_raw(b["matrices_%x" % Marshalls.base64_to_raw(b.matptr).decode_u32(0)])
		var at := func(bone: int, row: int) -> Vector3:
			var o := 64 * bone + 16 * row
			return Vector3(raw.decode_float(o), raw.decode_float(o + 4), raw.decode_float(o + 8))
		var places := {TAIL_SLOT: at.call(TAIL_SLOT, 3)}
		var whole := true
		for key: String in b:
			if key.begins_with("spring_"):
				var s := Marshalls.base64_to_raw(b[key])
				var bone := s.decode_s16(0x10)
				var tip: Vector3 = at.call(bone, 3) + (at.call(bone, 0) as Vector3).normalized() * s.decode_float(0x90)
				whole = whole and tip.distance_to(Vector3(s.decode_float(0x60), s.decode_float(0x64), s.decode_float(0x68))) < 1e-5
				if bone >= TAIL_SPRINGS:
					places[bone] = at.call(bone, 3)
		if whole:
			var at_frame := int(fr.counter) - posmod(passed - int(phases[k]), ring.size())
			if not out.has(at_frame):
				out[at_frame] = []
			out[at_frame].append(places)
	return out


## The largest distance of the tail's bones of `rig` from their captured `places`.
func _tail_off(rig: FighterRig, places: Dictionary) -> float:
	var out := 0.0
	for bone: int in places:
		var i: int = rig.skeleton.find_bone(TAIL_ROOT) if bone == TAIL_SLOT else rig.swing_bones[bone]
		out = maxf(out, (rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(i)).origin.distance_to(places[bone]))
	return out


## The severed tail of `rig` at phase frame `n`: within 5 mm of the console's.
func _tail_places(rig: FighterRig, n: int) -> void:
	for k in 2:
		var bone: String = [TAIL_ROOT, TAIL_TIP][k]
		var got := _bone_at(rig, bone)
		check(got.distance_to(TAIL_PLACES[n][k]) < 5e-3, "phase frame %d: %s at the console's place (%s, want %s)" % [n, bone, got, TAIL_PLACES[n][k]])


## [any body mesh drawn, any weapon mesh drawn] of a fighter scene (FighterRig.show_drawn's split; layers left out).
func _drawn(node: Node3D) -> Array:
	var out := [false, false]
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta(DrawLayers.META) and mi.visible:
			out[1 if mi.has_meta(WeaponAttach.PART) else 0] = true
	return out
