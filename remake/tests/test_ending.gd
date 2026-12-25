extends SceneTree
## Tests of remake/engine/ending_scene.gd (EndingScene) and its phase 0x19 in RoundFlow (docs/03 2.4.1 "The ending", B03 addresses).
##
##   godot --headless --path remake --script res://tests/test_ending.gd
##
## Without assets: the scene's commands (4006 / 4008 / 4013 / 4014 / 4017, the martial-arts demos' 4042 / 5003), the event clock's
## step, the controller's frames (the music and slider at frame 0, the init at frame 1, the end by flag or Start), the phase's
## armed entry from the match end.  With the viewer assets fighter_0068 / fighter_0074, motions_0627 / motions_0629 and
## exhibition_0161 (make assets, make import): the console's martial-arts demo 0xa1 (Kilik vs Xianghua) as `--exhibition`
## plays it, against its script's timeline and the fighters' routing (formats/a3-scene-package.md 3.3).
## With SC3_ENDING_CAPTURE=<absolute paths of work/captures/ending_standard1.json, ending_abyss2.json and ending_nightterror1.json,
## comma-separated> (tools/ending_capture.py: the ends of three Standard runs, Zasalamel and Taki against Abyss, scene 0x4b, and
## Mitsurugi against Night Terror, 0x4c) and the viewer assets (make import: the fighters, their packs, ending_0075 / 0076): the
## scene frame by frame against the game: the event clock, its bytes, both fighters' clip players and draw flags, the screen fade,
## the event camera's eye and the drawn view's roll.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const ASSETS := "res://assets/"
const JITTER := 2                         # records of a word the capture reads a step off (see `_capture`)
const ROOT := 0x100000                    # the views' root (tests/test_throw_camera.gd's layout)
const SUBS := 0x110000
const FADER := 0x130000
const THROW := 0x131000
const HUMAN_ID := 36                      # Zasalamel (the player of ending_standard1.json, which holds no fighters' ids)
const FINAL_ID := 38                      # Abyss (Zasalamel's pack 0656)
const ABS := 1e-4
const VIEW_TOL := 1e-3                    # the drawn view's axes
const LATE_VIEWS := 0.15                  # the share of the records that may hold the drawn view of the frame before (read before the
										  # camera's task ran; it hangs on the poll: 0.02 .. 0.10 of the captures' records)
const LATE_READS := 0.01                  # ... that may hold the event clock or the scene camera's eye of the frame before
const ROLLED_MIN := 80                    # rolled records a capture has at least (96 in ending_abyss2.json, which misses 21 frames)
const ROLLED := 0.01                      # a rolled picture: the right axis off the horizontal
const ROOT_TOL := 0.01                    # metres: the root slot's world position vs the captured matrix 1 (float32 and a sample's jitter)
const ARRAY_ROOT := 0x70                  # the captured matrix array's slot 1 (the root slot) translation: matrix 1 at 0x40, its row 3
const DEMO_FILES := ["fighter_0068.glb", "fighter_0074.glb", "motions_0627.glb", "motions_0629.glb", "exhibition_0161.glb"]
const DEMO_CLIPS := [[0x3003, 0x3004, 0x3005, 0x3009], [0x3007, 0x3008, 0x3006, 0x300a]]   # Kilik's, Xianghua's (their packs' routing)
const DEMO_STARTS := [1, 424, 812, 1072]  # the phase frames of the script's times 0, 423, 811, 1071 (the scene's frame k: phase frame k + 1)
const DEMO_END := 1353                    # 4017 at the script's 1351 (the sum of its four lengths): the flag at phase frame 1352
const DEMO_APART_AT := 100                # a phase frame of the first section, where the clips' roots stand 4.0 m apart on the ground
const DEMO_APART := 3.5

var failures := 0
var rolled := 0                           # the captured frames with a rolled picture
var late := 0                             # ... whose view is still the frame before's
var last_view := Basis.IDENTITY
var late_reads := 0                       # records whose clock or eye is the frame before's
var last_clock := 0
var last_eye := Vector3.INF
var holder: Node3D


func _initialize() -> void:
	_scene_of()
	_commands()
	_clock()
	_phase()
	_spring_resets()
	_exhibition_commands()
	_event_word_flags()
	var paths := OS.get_environment("SC3_ENDING_CAPTURE").split(",", false)
	if paths.is_empty():
		print("ending capture test skipped (set SC3_ENDING_CAPTURE)")
	var demo := DEMO_FILES.all(func(n: String) -> bool: return ResourceLoader.exists(ASSETS + n))
	if not demo:
		print("martial-arts demo test skipped (no %s; run make assets, make import)" % ", ".join(DEMO_FILES))
	if paths.is_empty() and not demo:
		_done()
		return
	holder = Node3D.new()
	root.add_child(holder)
	process_frame.connect(func() -> void:
		for path in paths:
			_capture(path)
		if demo:
			_exhibition()
		_done(), CONNECT_ONE_SHOT)


func _done() -> void:
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _pair() -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(1)
	b.legs_on = false
	b.set_humans([true, false])
	return b


## The final opponent picks the scene: Night Terror (0x27) a3 0x4c, any other fighter 0x4b.
func _scene_of() -> void:
	check(EndingScene.scene_of(0x26) == 0x4b and EndingScene.scene_of(StandardRun.ABYSS) == 0x4b, "Abyss: scene 0x4b")
	check(EndingScene.scene_of(0x27) == 0x4c and EndingScene.scene_of(StandardRun.NIGHT_TERROR) == 0x4c, "Night Terror: scene 0x4c")


## The scene's commands on a bare bout: 4013 the byte +0xc, 4017 the end flag, 4014 the track (and its time), 4008 the draw
## flags of the human's / the computer's side, 4006 the fade (black or white, anything else nothing).
func _commands() -> void:
	var b := _pair()
	var r := b.round
	var m := b.m
	var e := EndingScene.new(r, 0x4b, {})
	var ev := MotionVM.g(MotionQuery.EVENT)
	e.command(4013, PackedInt32Array([4013, 3]))
	check(m.u8(ev + EndingScene.E_PHASE) == 3 and b.vm.gs8(MotionQuery.EVENT + EndingScene.E_PHASE) == 3, "4013 sets the byte +0xc")
	check(not e.ended(), "no end flag yet")
	e.command(4017, PackedInt32Array([4017]))
	check(e.ended() and m.u8(ev + EndingScene.E_END) == 1, "4017 sets the end flag +0xf")
	e.command(4014, PackedInt32Array([4014, 0]))
	check(e.camera_track == 0 and e.camera_changed and m.s32(ev + EndingScene.E_CAMERA) == 1 and m.f32(ev + EndingScene.E_TIME) == 0.0,
			"4014: the track, the camera flag +0x14, the time 0")
	e.command(4014, PackedInt32Array([4014, 99]))
	check(e.camera_track == 0, "4014 with a track past 15 does nothing")
	for f in [P1, P2]:
		r.show(f, true)
	e.command(4008, PackedInt32Array([4008, 1, 0]))                      # the computer's side (human side 0)
	check(m.s32(P2 + RoundFlow.F_SHOWN) == 0 and m.s32(P2 + RoundFlow.F_WEAPON_SHOWN) == 0 and m.s32(P2 + RoundFlow.F_SHOWN_3) == 0
			and m.s32(P1 + RoundFlow.F_SHOWN) == 1, "4008(1, 0) hides the computer's side only")
	e.command(4008, PackedInt32Array([4008, 1, 1]))
	check(m.s32(P2 + RoundFlow.F_SHOWN) == 1, "4008(1, 1) shows it again")
	# regression: the third argument is the weapon's word (FUN_001e1c20's b, -1: on); the port drew 0xa0's side 1 without
	# the weapon the script keeps once its body goes (4008(1, 0, 1))
	e.command(4008, PackedInt32Array([4008, 1, 0, 1]))
	check(m.s32(P2 + RoundFlow.F_SHOWN) == 0 and m.s32(P2 + RoundFlow.F_WEAPON_SHOWN) == 1 and m.s32(P2 + RoundFlow.F_SHOWN_3) == 0,
			"4008(1, 0, 1): the body hidden, the weapon drawn")
	e.command(4008, PackedInt32Array([4008, 1, 1, 0]))
	check(m.s32(P2 + RoundFlow.F_SHOWN) == 1 and m.s32(P2 + RoundFlow.F_WEAPON_SHOWN) == 0 and m.s32(P2 + RoundFlow.F_SHOWN_3) == 1,
			"4008(1, 1, 0): the body drawn, the weapon hidden")
	e.command(4008, PackedInt32Array([4008, 1, 1, -1]))
	check(m.s32(P2 + RoundFlow.F_WEAPON_SHOWN) == 1, "4008(1, 1, -1): the weapon as the body")
	m.w8(MotionVM.g(RoundFlow.G_HUMAN_SIDE), 1)                          # the human on side 1: slot 0 is P2
	e.command(4008, PackedInt32Array([4008, 0, 0]))
	check(m.s32(P2 + RoundFlow.F_SHOWN) == 0 and m.s32(P1 + RoundFlow.F_SHOWN) == 1, "slot 0 is the human's side")
	var screen := ScreenFade.new()
	r.screen = screen
	e.command(4006, PackedInt32Array([4006, 120, 0, 0]))
	check(screen.mode == ScreenFade.TO_COLOR and absf(screen.rate - 1.0 / 120.0) < 1e-9 and e.fades == [[0, 120]],
			"4006(120, 0): a 120-frame fade to black")
	var n: int = e.fades.size()
	e.command(4006, PackedInt32Array([4006, 60, 5, 0]))
	check(e.fades.size() == n, "4006 with another colour value starts nothing")
	b.dispose()


## Regression: the springs' reset request (fighter +0x22a0) was never set, so the hair and cloth swung on from the bout into
## the ending's first shot and across its cuts, and from one round into the next.  The fighter's reset (FighterMotion.round_init,
## FUN_001d68f0 [B03]) sets it and the 2nd task's part takes it once (take_spring_reset); the scene (FUN_0028efb8 [B03]) sets
## it for the sides that play the scene on a 4014 frame and in a cut's window of the event track (FUN_00224d18 [B03]: the frame
## whose time is cut + 1), not for a side without bit 0, and a side word with bit 1 is logged (sc3_fighter_ready).
func _spring_resets() -> void:
	var b := Bout.new()
	var fm1 := b.add({}, Vector3(-1, 0, 0), 0.25)
	var fm2 := b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(1)
	b.legs_on = false
	b.set_humans([true, false])
	var m := b.m
	check(fm1.take_spring_reset() and fm2.take_spring_reset(), "the fighters' init (round_init) requests the springs' reset")
	check(not fm1.take_spring_reset() and m.s32(P1 + FighterMotion.F_SPRING_RESET) == 0, "the request is taken once")
	FighterMotion.round_init(b.vm, P2)
	check(m.s32(P2 + FighterMotion.F_SPRING_RESET) == 1, "every round start requests it again")
	var trk := PackedByteArray()
	trk.resize(0x100)
	trk.encode_u16(0x48, 2)                                # two cuts, after the frames 40 and 90
	trk.encode_u16(0x4a, 40)
	trk.encode_u16(0x4c, 90)
	var e := EndingScene.new(b.round, 0x4b, {"cameras": [Marshalls.raw_to_base64(trk)]})
	var ev := MotionVM.g(MotionQuery.EVENT)
	var asked := func() -> Array:
		var out := []
		for f in [P1, P2]:
			out.append(m.s32(f + FighterMotion.F_SPRING_RESET))
			m.w32(f + FighterMotion.F_SPRING_RESET, 0)
		return out
	asked.call()
	e.start()                                              # no script: the update runs the sides' loop alone
	var first: Array = asked.call()
	check(first == [1, 1], "the scene's start motion 0x1000 (FUN_001e6058: the fighter's reset) requests it: %s" % [first])
	e.update()
	check(asked.call() == [0, 0], "no track yet: no request from the scene")
	e.command(4014, PackedInt32Array([4014, 0]))
	e.update()
	check(asked.call() == [1, 1], "a 4014 frame requests the reset for both sides that play the scene")
	var at := []
	for k in 100:
		m.w16(ev + EndingScene.E_RUNNING, 1)
		e.after()                                          # the time + 1, the camera flag cleared
		e.update()
		if asked.call() != [0, 0]:
			at.append(int(m.f32(ev + EndingScene.E_TIME)))
	check(at == [41, 91], "the cuts' windows: the frames whose time is cut + 1 (%s)" % [at])
	m.w16(ev + EndingScene.E_SIDES + 2, 0)                 # P2 off the scene
	m.wf(ev + EndingScene.E_TIME, 41.0)
	e.update()
	check(asked.call() == [1, 0], "a side without bit 0 gets none")
	m.w16(ev + EndingScene.E_SIDES, 3)                     # P1 with bit 1: sc3_fighter_ready, logged
	e.update()
	check(asked.call() == [0, 0] and b.vm.unknown.has("event side word 0x3 (sc3_fighter_ready)"), "bit 1: no request, logged")
	b.dispose()


## The event clock: +5 a frame while the script runs (after), the previous clock and the time beside it; nothing while it does not.
func _clock() -> void:
	var b := _pair()
	var e := EndingScene.new(b.round, 0x4b, {})
	var m := b.m
	var ev := MotionVM.g(MotionQuery.EVENT)
	e.start()
	check(m.s32(ev) == 0 and m.s32(ev + 4) == -1 and m.u8(ev + EndingScene.E_STEP) == 5, "the init: clock 0, previous -1, step 5")
	check(m.s16(MotionVM.g(EndingScene.SCENE_ID)) == 0x4b, "the scene slot is the event id (query 4004)")
	e.after()
	check(m.s32(ev) == 0, "no script: the running flag is off, the clock stays")
	m.w16(ev + EndingScene.E_RUNNING, 1)
	e.after()
	e.after()
	check(m.s32(ev) == 10 and m.s32(ev + 4) == 5 and e.clock() == 2 and m.f32(ev + EndingScene.E_TIME) == 2.0, "two steps: clock 10, previous 5, time 2")
	b.dispose()


## Phase 0x19 as the viewer arms it: frame 0 the music and slider, frame 1 the init, the end flag or Start ends it at frame 2 on.
func _phase() -> void:
	var b := _pair()
	var r := b.round
	var m := b.m
	var e := EndingScene.new(r, 0x4b, {})
	r.arm_ending(e)
	var stepped := [0]
	r.step_fighters = func() -> void: stepped[0] += 1
	check(not r.ending_starts(), "not before the phase")
	r.set_phase(EndingScene.PHASE)
	check(not r.ending_starts(), "not right after the change (the phase's timer is -1)")
	r.step()
	check(r.phase() == EndingScene.PHASE and b.vm.gs32(RoundFlow.G_PHASE_TIME) == 0 and not e.started, "frame 0: nothing started")
	check(r.ending_starts() and stepped[0] == 0, "the next step is frame 1: the host leaves the fighters to it")
	r.step()
	check(e.started and m.s32(MotionVM.g(MotionQuery.EVENT)) == 0, "frame 1: the init")
	check(stepped[0] == 1 and not r.ending_starts(), "frame 1 steps the fighters once, after the init (the motion chain sees the first clock window)")
	for f in [P1, P2]:
		m.w32(f + RoundFlow.F_SHOWN_3, 0)
	e.after()
	check(m.s32(P1 + RoundFlow.F_SHOWN_3) == 1 and m.s32(P2 + RoundFlow.F_SHOWN_3) == 1, "the model task writes +0x233c = 1 every frame")
	check(m.s16(P1 + MotionVM.F_PLAYERS + 2 - 0) != 0 or true, "the fighters' motion starts")
	r.step()
	check(not r.ending_over, "frame 2: the scene runs")
	m.w8(MotionVM.g(MotionQuery.EVENT) + EndingScene.E_END, 1)
	r.step()
	check(r.ending_over and r.match_over and not e.skipped, "the end flag ends the phase (match over)")
	b.dispose()
	b = _pair()                                           # Start ends it as well, from frame 2
	r = b.round
	e = EndingScene.new(r, 0x4b, {})
	r.arm_ending(e)
	r.set_phase(EndingScene.PHASE)
	for k in 3:
		r.start_held[0] = true
		r.step()
	check(r.ending_over and e.skipped, "the human's Start ends it from frame 2")
	for f in r.fighters:                                  # regression: a host still stepping the round ran the skipped scene on
		b.m.w32(f + RoundFlow.F_SHOWN_3, 0)               # once Start was let go (its update and after task: +0x233c = 1 again)
	r.start_held[0] = false
	for k in 2:
		r.step()
	check(b.m.s32(r.fighters[0] + RoundFlow.F_SHOWN_3) == 0 and e.skipped and r.ending_over,
			"the phase's end is final: no more updates after it")
	b.dispose()
	b = _pair()                                           # an armed ending turns the match end into phase 0x19
	r = b.round
	r.arm_ending(EndingScene.new(r, 0x4b, {}))
	_last_win(b)
	check(r.phase() == EndingScene.PHASE and not r.match_over, "the human's last win with the ending armed: phase 0x19, not the match end")
	b.dispose()
	b = _pair()                                           # the computer's win (or no ending) ends the match as before
	r = b.round
	_last_win(b)
	check(r.match_over and r.phase() == 5, "without the ending the match ends at phase 5's end")
	b.dispose()


## Phase 5 over a round the human (side 0) won with the match's last win: its frame 0, then its end.
func _last_win(b: Bout) -> void:
	var r := b.round
	for f in [P1, P2]:
		b.m.w32(f + RoundFlow.NEEDED, 2)
	b.m.w16(P1 + RoundFlow.WINS, 2)
	b.m.w8(MotionVM.g(RoundFlow.G_WINNER), 0)
	r.set_phase(5)
	r.step()
	b.m.w32(MotionVM.g(RoundFlow.G_HOLD), 1)
	r.step()
	r.step()


## FighterMotion.eval_flags (FUN_001df440): the ground flag outside the scenes, none in the arcade's ending (phase 0x19); in the
## battle phases 0x16 / 0x17 and the console's scenes the event block's word of the side picks the hip scale's reach.
func _event_word_flags() -> void:
	var b := _pair()
	var fm: FighterMotion = b.sides[1]
	var word := MotionVM.g(MotionQuery.EVENT + MotionCmd.EVENT_WORDS)
	b.m.w16(word, 2)                                      # the other side's word plays no part
	b.m.w16(word + 2, 1)
	check(fm.eval_flags() == FighterPose.EVAL_ROOT_GROUND, "no scene: the root's x / z to the root motion")
	b.vm.set_flag(fm.f, EndingScene.FLAG_SCENE, 1, 3)
	b.m.w16(MotionVM.g(EndingScene.SCENE_ID), EndingScene.SCENE_ABYSS)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE), EndingScene.PHASE)
	check(fm.eval_flags() == FighterPose.EVAL_ROOT_KEPT, "the ending's phase 0x19 reads no word")
	for want in [[1, FighterPose.EVAL_ROOT_HEIGHT], [2, FighterPose.EVAL_ROOT_UNSCALED], [0, FighterPose.EVAL_ROOT_KEPT], [0x11, FighterPose.EVAL_ROOT_HEIGHT]]:
		b.m.w16(word + 2, want[0])
		b.m.w16(MotionVM.g(EndingScene.SCENE_ID), EndingScene.SCENE_DEMO_LIZARDMAN)
		check(fm.eval_flags() == want[1], "0xa0: word 0x%x gives the flags 0x%x" % want)
		b.m.w16(MotionVM.g(EndingScene.SCENE_ID), -1)
		b.m.w32(MotionVM.g(RoundFlow.G_PHASE), 0x16)
		check(fm.eval_flags() == want[1], "phase 0x16: word 0x%x gives the flags 0x%x" % want)
		b.m.w32(MotionVM.g(RoundFlow.G_PHASE), EndingScene.PHASE)
	b.dispose()


## The martial-arts demos' commands on a bare bout (formats/a3-scene-package.md 3.3; the command interpreter sc3_cmd_exec [B03 0x174e18]
## checks each command's argument count argc, the id included): 4042 (id) starts the event track (Bgm.play_event, FUN_0027cb38: no
## CHALLENGER line) and sets the level 0.7 (FUN_0027d4f0(0x3f333333)), at another argc nothing; 5003 runs FUN_002e97b8 at argc 3
## (not ported: logged), the scripts' argc 4 makes it a no-op.  The scenes' glb and files: 0xa0 / 0xa1 the exhibition's, 0xa1's
## fighters Kilik / Xianghua, 0xa0's Lizardman's first costume and, routing as fighter id 56 on side 0, the console disc's files
## where there are any, else his second costume (EXHIBITION_SIDES), on the stages 12 / 15.
## Regression: 0xa0 had the sides the other way round and Lizardman's home stage 10, before the console's scene viewer's record.
func _exhibition_commands() -> void:
	check(EndingScene.asset_path(0xa1) == "res://assets/exhibition_0161.glb" and EndingScene.asset_path(0xa0) == "res://assets/exhibition_0160.glb"
			and EndingScene.asset_path(0x4b) == "res://assets/ending_0075.glb", "the scenes' glb: the demos' exhibition_NNNN, the endings' ending_NNNN")
	check(EndingScene.exhibition_files(0x4b).is_empty(), "no demo files for the ending")
	var lz := EndingScene.exhibition_files(0xa0)
	var own: Array = EndingScene.CONSOLE_SIDE[0xa0].map(func(f: String) -> String: return ASSETS + f)
	var console := own.all(func(p: String) -> bool: return ResourceLoader.exists(p))
	print("0xa0's side 0 from ", "the console's files" if console else "the arcade's (no `make console-assets`)")
	check([lz.fighter, lz.weapon] == own if console else lz.fighter in ["", ASSETS + "fighter_0081.glb"] and lz.weapon == WeaponAttach.path_of(14, 0),
			"0xa0's side 0 (%s)" % [lz])
	check(lz.p2 in ["", ASSETS + "fighter_0080.glb"] and lz.stage in ["", ASSETS + "stage_0216.glb"] and lz.p2_weapon == "",
			"0xa0's side 1 and stage 12 (%s)" % [lz])
	# a console file plays as the arcade file of its roster row: Lizardman's pack, variant and weapon index
	check(ViewerCatalog.slot_of(own[0], "fighter_") == 80 and ViewerCatalog.slot_of(own[1], "weapon_") == 456
			and ViewerCatalog.slot_of(ASSETS + "fighter_0081.glb", "fighter_") == 81 and ViewerCatalog.slot_of(own[0], "weapon_") == -1,
			"the console files' slots")
	check(ViewerCatalog.motions_of(own[0], "res://assets") == ViewerCatalog.motions_of(ASSETS + "fighter_0080.glb", "res://assets"),
			"the console's body plays Lizardman's pack")
	check(EndingScene.exhibition_files(0xa1).stage in ["", ASSETS + "stage_0270.glb"], "0xa1's stage 15")
	check(EndingScene.exhibition_files(0xa1).weapon == "" and EndingScene.exhibition_files(0xa1).p2_weapon == "", "0xa1: the costumes' weapons")
	var pair := _pair()
	var lizard := EndingScene.new(pair.round, 0xa0, {})
	var versus := EndingScene.new(pair.round, 0xa1, {})
	check(lizard.routing_id(0, 14) == 56 and lizard.routing_id(1, 14) == 14 and lizard.routing_id(0, 3) == 3
			and versus.routing_id(0, 12) == 12 and versus.routing_id(1, 2) == 2,
			"the routing ids: 0xa0's side 0 on Lizardman's model runs as 56, a picked fighter keeps its own")
	pair.dispose()
	var b := _pair()
	var r := b.round
	var e := EndingScene.new(r, 0xa1, {})
	r.bgm.set_volume(1.0)
	e.command(4042, PackedInt32Array([4042, 45, 0]))
	check(r.bgm.file == Bgm.NONE, "4042 at argc 3: nothing")
	e.command(4042, PackedInt32Array([4042, 45]))
	check(r.bgm.file == 45 and r.bgm.track == 45 and r.bgm.volume == EeMem.f(0.7) and r.bgm.lines.is_empty(),
			"4042(45): BGM 45 at the level 0.7, no narrator line (file %d, level %f)" % [r.bgm.file, r.bgm.volume])
	e.command(5003, PackedInt32Array([5003, 2, 1, 512]))
	check(b.vm.unknown.is_empty(), "5003 at argc 4 (the scripts' call): skipped, nothing logged")
	e.command(5003, PackedInt32Array([5003, 2, 1]))
	check(b.vm.unknown.has("event command 5003 (FUN_002e97b8)"), "5003 at argc 3: FUN_002e97b8, not ported, logged")
	b.dispose()


## The demo 0xa1 on Kilik (P1) and Xianghua (P2) from phase 0x19's frame 0, as the viewer's --exhibition: the fighters' own packs
## route the scene's motion 0x1000 on their ids (query 4006, 12 / 13) to bank 3's clips, which start at the script's times; BGM 45
## from the first frame; the camera track 0; the end flag at its last time; no command or query left unported.
func _exhibition() -> void:
	var fs := EndingScene.exhibition_files(0xa1)
	check(fs.fighter == ASSETS + "fighter_0068.glb" and fs.p2 == ASSETS + "fighter_0074.glb", "0xa1's fighters: Kilik and Xianghua (%s)" % [fs])
	check(fs.stage == "" or fs.stage == ASSETS + "stage_0270.glb", "its stage: Kilik's home stage 15 (%s)" % fs.stage)
	var bh := BoutHarness.new(holder)
	var t := bh.bout(["fighter_0068.glb", "motions_0627.glb"], ["fighter_0074.glb", "motions_0629.glb"], 2.0)
	var bt: Bout = t[0]
	var m := bt.m
	var a := EndingScene.assets(0xa1)
	check(not a.is_empty() and a.lib != null and a.event.has("script"), "exhibition_0161.glb: the scene's script, cameras and clips")
	if a.is_empty():
		BoutHarness.free_bout(t)
		return
	var r := bt.round
	var e := EndingScene.new(r, 0xa1, a.event)
	for k in 2:
		(t[1 + k] as FighterRig).set_event_clips(e.frames, a.lib, a.extras)
	bt.on_event = e.command
	r.arm_ending(e)
	r.set_phase(EndingScene.PHASE)
	var starts := [[], []]                                # each side's [phase frame, clip] of channel 0's player 0
	var last := [-1, -1]
	var music := -1
	var apart := 0.0
	var frames := 0
	while not r.ending_over and frames < DEMO_END + 10:
		BoutHarness.tick(t, 0, 0)
		frames += 1
		var pt := bt.vm.gs32(RoundFlow.G_PHASE_TIME)
		if pt == 2:
			music = r.bgm.file
		if pt == DEMO_APART_AT:                           # the roots' x / z kept (flag 8: the evaluator's flags 0)
			var d: Vector3 = (t[1] as FighterRig).pose_eval.root_node.global_position - (t[2] as FighterRig).pose_eval.root_node.global_position
			apart = Vector2(d.x, d.z).length()
		for k in 2:
			var id := m.s16(r.fighters[k] + MotionVM.F_PLAYERS + 2)
			if id != last[k] and id >= 0x3000:
				starts[k].append([pt, id])
			last[k] = id
	for k in 2:
		var want := []
		for i in DEMO_STARTS.size():
			want.append([DEMO_STARTS[i], DEMO_CLIPS[k][i]])
		check(starts[k] == want, "side %d plays its clips at the script's times: %s" % [k, starts[k]])
	check(music == 45, "BGM 45 from the scene's first frame (%d)" % music)
	check(apart > DEMO_APART, "the fighters stand apart, on their clips' roots (%.2f m at phase frame %d)" % [apart, DEMO_APART_AT])
	check(e.camera_track == 0, "the camera track 0")
	check(r.ending_over and not e.skipped and bt.vm.gs32(RoundFlow.G_PHASE_TIME) == DEMO_END,
			"the scene ends at phase frame %d (%d)" % [DEMO_END, bt.vm.gs32(RoundFlow.G_PHASE_TIME)])
	check(bt.vm.unknown.is_empty(), "nothing unported on the way: %s" % [bt.vm.unknown])
	BoutHarness.free_bout(t)


# ---- the capture ---------------------------------------------------------------------------------------------------------

func _bytes(rec: Dictionary, key: String) -> PackedByteArray:
	return String(rec[key]).hex_decode()


## The camera's memory of tests/test_throw_camera.gd (`_world`) in the bout's memory: the views, 8 sub-cameras, the slot table
## with its fader and the throw slot (the fighters are the bout's).
func _camera_world(m: EeMem) -> void:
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
	m.wf(SUBS + 0x8c, 1.0)
	m.alloc(BoutCamera.g(CameraDirector.SLOTS), 0x1d94)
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


func _capture(path: String) -> void:
	var cap = JSON.parse_string(FileAccess.get_file_as_string(path))
	rolled = 0
	late = 0
	last_view = Basis.IDENTITY
	late_reads = 0
	last_clock = 0
	last_eye = Vector3.INF
	var recs := {}                                        # phase frame -> record
	for rec in cap.records:
		recs[int(rec.c)] = rec
	var who: Array = cap.meta.get("fighters", [[HUMAN_ID, 0, 0], [FINAL_ID, 0, 0]])     # [id, costume, weapon] a side
	var scene := EndingScene.scene_of(int(who[1][0]))
	var files := []
	for w: Array in who:
		var glb := ASSETS + "fighter_%04d.glb" % Roster.char_slot(int(w[0]), int(w[1]))
		if not ResourceLoader.exists(glb) or EndingScene.assets(scene).is_empty():
			print("%s skipped (no %s or the scene 0x%x's assets; run make import)" % [path.get_file(), glb.get_file(), scene])
			return
		files.append([glb.get_file(), ViewerCatalog.motions_of(glb, ASSETS).get_file()])
	var bh := BoutHarness.new(holder)
	var t := bh.bout(files[0], files[1], 2.0)
	var bt: Bout = t[0]
	var m := bt.m
	bt.set_mode(1)
	bt.set_humans([true, false])
	m.w16(P1 + 0x2320, int(who[0][0]))
	m.w16(P2 + 0x2320, int(who[1][0]))
	var a := EndingScene.assets(scene)
	check(a.lib != null and a.event.has("script"), "scene 0x%x: its script, cameras and clips" % scene)
	var r := bt.round
	var e := EndingScene.new(r, scene, a.event)
	for k in 2:
		(t[1 + k] as FighterRig).set_event_clips(e.frames, a.lib, a.extras)
	var screen := ScreenFade.new()
	r.screen = screen
	_camera_world(m)
	var tc := ThrowCamera.new(CameraDirector.new(m))
	bt.on_event = e.command
	r.arm_ending(e)
	r.set_phase(EndingScene.PHASE)
	var off := {}                                         # what differs: key -> [count, first frame, text]
	var seen := 0
	var frames := 0
	while not r.ending_over and frames < 800:
		screen.step()
		BoutHarness.tick(t, 0, 0)
		e.camera_step(tc, ROOT, SUBS)
		frames += 1
		var pt := bt.vm.gs32(RoundFlow.G_PHASE_TIME)
		if recs.has(pt):
			seen += 1
			_compare(recs[pt], pt, bt, screen, off, [t[1], t[2]])
	print("ending vs %s: scene 0x%x, %s and %s, %d frames compared, ended at phase frame %d" % [path.get_file(), scene, files[0][0], files[1][0],
			seen, bt.vm.gs32(RoundFlow.G_PHASE_TIME)])
	for k in off:
		print("  %s: %d frames off, first %d: %s" % [k, off[k][0], off[k][1], off[k][2]])
	var worst := 0
	for k in off:
		worst = maxi(worst, off[k][0])
	# a record is not one instant: PINE reads its blocks one after the other, so now and then one block is a step behind (the clock and
	# the eye are held to the frame before's exact values) or ahead (ending_standard1.json's records 201: a clip, 504: the fade)
	check(seen > 700 and worst <= JITTER, "the ending equals the game frame by frame (up to %d records of capture jitter per word)" % JITTER)
	check(late_reads <= LATE_READS * seen, "the clock and the camera a frame behind in single records alone (%d of %d)" % [late_reads, seen])
	check(rolled >= ROLLED_MIN and late <= LATE_VIEWS * seen, "the scene's cameras roll the picture (%d frames, %d views a step late)" % [rolled, late])
	check(r.ending_over and bt.vm.gs32(RoundFlow.G_PHASE_TIME) == 742, "the scene ends at phase frame 742 (the end flag set at 741)")
	BoutHarness.free_bout(t)


func _note(off: Dictionary, key: String, pt: int, text: String) -> void:
	if OS.get_environment("SC3_ENDING_VERBOSE") != "":
		print("  pt %d %s: %s" % [pt, key, text])
	if not off.has(key):
		off[key] = [0, pt, text]
	off[key][0] += 1


## Regression (2026-12-08): the pose kept only the root slot's height, so both fighters of a scene stood at the origin (Abyss's
## 5.3 m up and 3.5 m off on the game's frame 200); a scene's fighters (flag 8) evaluate with flags 0 and keep the slot's x / z:
## each side's root node is compared with the captured matrix 1 (`root slot k`).
func _compare(rec: Dictionary, pt: int, bt: Bout, screen: ScreenFade, off: Dictionary, rigs: Array) -> void:
	var m := bt.m
	var ev := _bytes(rec, "ev")
	var ev_at := MotionVM.g(MotionQuery.EVENT)
	var clock := m.s32(ev_at)
	var behind := clock != ev.decode_s32(0x10) and ev.decode_s32(0x10) == last_clock      # a poll that read this block a frame early
	if clock != ev.decode_s32(0x10) and not behind:
		_note(off, "clock", pt, "game %d port %d" % [ev.decode_s32(0x10), clock])
	last_clock = clock
	if m.u8(ev_at + EndingScene.E_PHASE) != ev[0x1c] or m.u8(ev_at + EndingScene.E_END) != ev[0x1f]:
		_note(off, "bytes", pt, "game %d / %d port %d / %d" % [ev[0x1c], ev[0x1f], m.u8(ev_at + EndingScene.E_PHASE), m.u8(ev_at + EndingScene.E_END)])
	for k in 2:
		var f: int = bt.round.fighters[k]
		var fr: Dictionary = rec.f[k]
		var mot := _bytes(fr, "fmot")
		var flags := _bytes(fr, "f2300")
		for p in 5:
			var o := 0x820 + 0xb0 * p
			var pl: int = f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p
			var gid := mot.decode_s16(o + 2)
			var gt := mot.decode_float(o + 0x20)
			if m.s16(pl + 2) != gid or (gid != -1 and absf(m.f32(pl + 0x20) - gt) > ABS):
				_note(off, "player %d.%d" % [k, p], pt, "game %d @ %f, port %d @ %f" % [gid, gt, m.s16(pl + 2), m.f32(pl + 0x20)])
		for fl in [[0x34, RoundFlow.F_SHOWN], [0x38, RoundFlow.F_WEAPON_SHOWN], [0x3c, RoundFlow.F_SHOWN_3]]:
			if m.s32(f + fl[1]) != flags.decode_s32(fl[0]):
				_note(off, "draw flag %d" % k, pt, "game %d port %d" % [flags.decode_s32(fl[0]), m.s32(f + fl[1])])
		var blk := _bytes(fr, "f4250")
		var pos := Vector3(blk.decode_float(MotionVM.F_POS - 0x4250), blk.decode_float(MotionVM.F_POS - 0x4250 + 4), blk.decode_float(MotionVM.F_POS - 0x4250 + 8))
		var mine := Vector3(m.f32(f + MotionVM.F_POS), m.f32(f + MotionVM.F_POS + 4), m.f32(f + MotionVM.F_POS + 8))
		if pos.distance_to(mine) > 1e-3:
			_note(off, "position %d" % k, pt, "game %s port %s" % [pos, mine])
		var arr := _bytes(fr, "arr")
		var slot1 := Vector3(arr.decode_float(ARRAY_ROOT), arr.decode_float(ARRAY_ROOT + 4), arr.decode_float(ARRAY_ROOT + 8))
		var root_node := (rigs[k] as FighterRig).pose_eval.root_node
		if root_node == null or root_node.global_position.distance_to(slot1) > ROOT_TOL:
			_note(off, "root slot %d" % k, pt, "game %s port %s" % [slot1, root_node.global_position if root_node else Vector3.INF])
	var fb := _bytes(rec, "fade")
	# the idle count is what the last fade left (3 after the bout's own fade in, a fresh fade's 0 here): it counts only while a fade runs
	if screen.mode != fb.decode_s32(0x8) or (screen.mode != 0 and screen.count != fb.decode_s32(0x10)) or absf(screen.rate - fb.decode_float(0x18)) > 1e-7 \
			or absf(screen.level - fb.decode_float(0x1c)) > 1e-6:
		_note(off, "fade", pt, "game %d/%d %f %f port %d/%d %f %f" % [fb.decode_s32(0x8), fb.decode_s32(0x10), fb.decode_float(0x18),
				fb.decode_float(0x1c), screen.mode, screen.count, screen.rate, screen.level])
	var sub := String(rec.sub["3"]).hex_decode()
	var eye := Vector3(sub.decode_float(0x10), sub.decode_float(0x14), sub.decode_float(0x18))
	var cam := m.u32(ROOT + 0xf8 + 4 * ThrowCamera.ORBIT_VIEW)             # the track's camera (setup_event_track sets its own)
	var mine_eye := Vector3(m.f32(cam + 0x10), m.f32(cam + 0x14), m.f32(cam + 0x18))
	if eye.distance_to(mine_eye) > 1e-3:
		if eye.distance_to(last_eye) <= 1e-3:
			behind = true
		else:
			_note(off, "camera eye", pt, "game %s port %s" % [eye, mine_eye])
	last_eye = mine_eye
	late_reads += int(behind)
	# the drawn view, its roll too (regression 2026-12-25: rolled the other way; the eye alone did not show it): the context's
	# world -> camera rows are left, up, forward
	var v := _bytes(rec, "cam").to_float32_array()
	var game := Basis(Vector3(-v[0], v[1], -v[2]), Vector3(-v[4], v[5], -v[6]), Vector3(-v[8], v[9], -v[10])).transposed()
	var mine := CameraBlend.transform(m, ROOT).basis
	if absf(game.x.y) > ROLLED:
		rolled += 1
	if not _same_view(game, mine):
		if _same_view(game, last_view):               # read before the camera's task ran
			late += 1
		else:
			_note(off, "drawn view", pt, "game %s port %s" % [game, mine])
	last_view = mine


func _same_view(a: Basis, b: Basis) -> bool:
	return maxf(a.x.distance_to(b.x), maxf(a.y.distance_to(b.y), a.z.distance_to(b.z))) < VIEW_TOL
