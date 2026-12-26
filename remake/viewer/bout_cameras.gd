class_name BoutCameras
extends RefCounted
## The game's cameras of the viewer's bout (BoutViewer.cameras, docs/05 3.2): with --camera=bout (every flow's bout and demo) the
## GameCamera (BoutCamera) and the director's sub-cameras (ThrowCamera on CameraDirector) in the bout's VM memory, blended by
## CameraBlend at DIRECTOR_AT; each tick after the fighters' tasks the chain of the phases' cameras (the battle load's VS camera,
## the K.O. replay's, Night Terror's ring-out return, phase 5's victory, the ending's scene, the demonstration's track, the battle
## start's) takes the view while its phase runs, else the throw camera (command 47) blends with the GameCamera.  --camera=showcase
## runs the director's showcase slot alone, --camera=intro= / panorama= an a4 camera track.  The viewer's own orbit and CSV
## track cameras are the viewer's (BoutViewer._update_camera).

const BOUT_CAM_AT := 0x1f00000      # the camera object's place in the VM memory (no game object lives there)
const DIRECTOR_AT := 0x1f10000      # the director's views root and sub-camera 3 in the VM memory
const CAMERA_SETS_AT := [0x1f40000, 0x2800000]   # each side's camera sets (extras.sc3_kh11.cameras) in the VM memory, 0x3d300 bytes at most
const INTRO_FILE_AT := 0x1f80000    # the track file in the VM memory
const SHOWCASE_CAM := 0x70          # start_cam: the attract's showcase (the director's mode 7)
const SHOWCASE_PHASES := [1, 2, 3]  # the phases it keeps the view through (phase 5 hands it to the victory camera)
const STANDS := 2                   # `stands` of a camera started in this tick (_stands)
const REPLAY_CAMS_AT := 0x1f30000   # the K.O. replay's views 1 and 5 (ThrowCamera.replay_start) in the VM memory

var host: BoutViewer                # the viewer: its rigs (their camera sets and command 47) and floors (the throw camera's ground)
var bout: Bout:                     # the viewer's bout, whose memory holds the cameras
	get: return host.bout
var bout_cam_on := false            # --camera=bout: the game's GameCamera (engine/bout_camera.gd) instead of the orbit
var bout_cam: BoutCamera
var showcase_request := -2          # --camera=showcase[=N]: the director's showcase (engine/camera_director.gd), request N
var director: Array = []            # [CameraDirector, slot object, camera] of the showcase
var intro_path := ""                # --camera=intro=<a4 track file> (or panorama=): the director's track slot (05 3.2)
var intro_panorama := false
var intro_slot := 0
var throw_cam: ThrowCamera          # --camera=bout: the director's throw camera (slot 3, command 47) blended with the GameCamera
var replay_cam := false             # the K.O. replay's cameras run (phase 4)
var ring_cam := false               # phase 0x1c's camera runs (Night Terror's return)
var load_cam := false               # the battle load's VS camera runs (BattleLoad.posed, _load_camera)
var victory_cam := 0                # phase 5's camera (_victory_camera): 0 the bout's, RoundFlow.VIEW_VICTORY / VIEW_DRAW
var victory_slot := 0               # its slot object (slot 5's record camera / slot 3's drift)
var intro_track := PackedByteArray()   # the stage's intro camera track (a4 slot K + 1, extras.sc3_intro_track)
var start_cam := 0                     # the battle start's camera (_start_camera): 0 the bout's, 6 the intro track, 7 an entrance,
                                       # 1 the round intro's great camera, SHOWCASE_CAM the attract's showcase
var start_slot := 0                    # the intro track's / great camera's / showcase's slot object (ThrowCamera.setup_track /
                                       # round_intro / showcase_start)
var showcase_phase := 0                # the phase whose frame 0 last started the showcase (1 or 2)
var drives := false                    # `apply` put a game camera's view on the viewer's camera
var shown := Transform3D.IDENTITY      # ... this one, the last tick's blend with the shake, and its field of view (_shoot)
var shown_fov := 0.0
var still_eye := Vector3.ZERO          # the root's eye and target, the shake apart
var still_target := Vector3.ZERO
var faded := false                     # a fade task moved the weights after the blend: the next frame starts with another (begin)
var reblended := false                 # an effect blended the root with the shake after the frame's own blend (shake_blend) ..
var moved_eye := Vector3.ZERO          # .. and left it here
var moved_target := Vector3.ZERO
var stop_cam := 0                    # the camera of a challenger's window or of phase 8 / 9 (_stop_camera): the fighter it was set
var stop_watch := false              # on, 0 none; director mode 8 (the watch), else 6 (the circle)
var stop_slot := 0                   # its slot object
var stands := 0                      # ticks until the phase's camera, just started, leaves its frame 0 (_stands)
var demo_slot := 0                   # the demonstration's camera track's slot object (director mode 0x11), 0 before phase 0x14's frame 0


func _init(h: BoutViewer) -> void:
	host = h


## The cameras in the bout's memory, as the command line asks for them: the GameCamera and the director's throw camera with P1's
## camera sets (KH11 chunk 2), the showcase, or an a4 track slot.  Once the bout's rigs have joined it.
func setup() -> void:
	start_cam = 0
	stop_cam = 0
	faded = false
	reblended = false
	var m := bout.m
	var h := host                                        # (a lambda on a member would hold this object: a cycle through throw_cam)
	var inverse := func() -> Transform3D: return h.stage_anim.scene_inverse() if h.stage_anim else Transform3D.IDENTITY
	if bout_cam_on:
		m.alloc(BOUT_CAM_AT, 0x300)
		bout_cam = BoutCamera.new(m, BOUT_CAM_AT)
		bout_cam.reset()
		ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)
		throw_cam = ThrowCamera.new(CameraDirector.new(m, bout.vm.rng))
		throw_cam.xfade = bout.round.xfade               # FUN_00225388's cut
		throw_cam.d.show = bout.round.show                # the showcase's
		throw_cam.scene_inverse = inverse
		throw_cam.ground = func(x: float, z: float, mode := ThrowCamera.GROUND_MODE) -> float: return h.floors.floor_at(x, z, mode)[0]
		for s in host.rigs.size():
			load_sets(s)
		bout_cam.eye()
		CameraBlend.blend(m, DIRECTOR_AT)
		_shoot()
	elif showcase_request >= -1:
		director = CameraDirector.setup(m, DIRECTOR_AT, showcase_request, bout.vm.rng)
		director[0].show = bout.round.show
	elif intro_path != "":
		var raw := FileAccess.get_file_as_bytes(intro_path)
		if raw.size() > 0x48:
			m.add(INTRO_FILE_AT, raw)
			intro_slot = ThrowCamera.setup_track(m, DIRECTOR_AT, INTRO_FILE_AT, intro_panorama)
			throw_cam = ThrowCamera.new(CameraDirector.new(m, bout.vm.rng))
			throw_cam.xfade = bout.round.xfade
			throw_cam.scene_inverse = inverse
		else:
			push_warning("no a4 camera track at %s" % intro_path)


## Side `s`'s camera sets (its pack's KH11 chunk 2) at the fighter's +0x3ddc (FUN_0021fbf0 at every load of its files).
func load_sets(s: int) -> void:
	var r := host.rigs[s]
	var sets := Marshalls.base64_to_raw(str(r.kh11.get("cameras", "")))
	if bout_cam_on and not sets.is_empty():
		bout.m.add(CAMERA_SETS_AT[s], sets)
		bout.m.w32(r.fm.f + ThrowCamera.F_CAMERAS, CAMERA_SETS_AT[s])


## The start of a frame, before the fighters' tasks: the game's first blend (B03 FUN_0012ab60, priority -9999) runs over the
## weights the fade tasks left behind the frame before's own, and what reads the eye until this frame's cameras sees that one.
func begin() -> void:
	reblended = false
	if faded:
		faded = false
		CameraBlend.blend(bout.m, DIRECTOR_AT)
		_still()


## One tick of the cameras after the fighters' tasks, in the order of the game's camera task (B03 FUN_0012abc8, priority 400 in a
## battle, docs/05 3.2 "The frame's order"): the director's slots, the shake and the fader, then every sub-camera's own step (the
## slots read the GameCamera of the frame before) and the blend that is drawn; the fade tasks after it.  The first camera of the
## chain whose phase runs has the views (each one, when it does not, hands them back as it leaves; the order matters: a camera
## that takes the view skips the ones after it), else the throw camera; the a4 track slot, the showcase.
func step() -> void:
	var m := bout.m
	if _runs():                                           # one shake update a frame, before the root's blend
		CameraShake.step(m, m.u32(BoutCamera.g(ThrowCamera.FRAME_COUNT)))
	if bout_cam and not _load_camera() and not _replay_camera() and not _ring_camera() and not _victory_camera() \
			and not _ending_camera() and not _demo_camera() and not _stop_camera() and not _start_camera():
		_throw_camera()
	if intro_slot != 0:                                   # the stage intro / panorama track slot and its MotionCamera
		throw_cam.track_slot(intro_slot)
		throw_cam.motion_step(DIRECTOR_AT + 0x1400)
		CameraBlend.blend(m, DIRECTOR_AT)
	if not director.is_empty():                           # the showcase slot, then its camera (as the game, 05 3.2)
		director[0].showcase(director[1])
		director[0].camera_step(director[2])
		CameraBlend.blend(m, DIRECTOR_AT)                 # the root's blend (only sub-camera 3 weighted)
	_shoot()
	if throw_cam:
		faded = not throw_cam.tasks.is_empty()
		throw_cam.tasks_step()


## A phase's camera started in this tick (`stands` = STANDS) stands on its frame 0 for the next one too, which is true here.  The port
## runs the phase machine, the head of the game's next frame, at the tick's end (RoundFlow.step), so a phase's cut and draw flags
## show with the fighters' last step of the phase before; from the second tick on the camera's step t meets the fighters'
## step t, as in the game's frame (the phase machine, the fighters, the cameras).  Not the K.O. replay's and Night Terror's
## return's cameras, whose phases place the fighters themselves, nor the ending's: its frame 1 steps them (RoundFlow.ending_step),
## nor a challenger's window's: GameFlow's step comes before the bout's tick, so its frame 0 is that tick's (camera_window1.json).
## [C capture: console_enbu_2.json; regression: the camera ran a frame ahead of the fighters]
func _stands() -> bool:
	if stands == 0:
		return false
	stands -= 1
	return stands == 0


## The GameCamera's own step and the root's blend, after the slots of the camera that has the views; the sub-cameras step in the
## order of their numbers (FUN_001355b8): `next` the steps of those that read the GameCamera's.
func _blend(next := Callable()) -> void:
	bout_cam.update()
	bout_cam.eye()
	if next.is_valid():
		next.call()
	CameraBlend.blend(bout.m, DIRECTOR_AT)


## The view of the frame's own blend: drawn until the next one, whatever blends the root in between.
func _shoot() -> void:
	if _runs():
		shown = CameraBlend.transform(bout.m, DIRECTOR_AT)
		shown_fov = CameraBlend.fov(bout.m, DIRECTOR_AT)
		_still()


func _still() -> void:
	still_eye = bout.m.v3(DIRECTOR_AT + 0x10)
	still_target = bout.m.v3(DIRECTOR_AT + 0x20)


## The director's blend on `camera` (its transform with the shake, the GS's field of view) when a game camera runs; false: the
## viewer's own.
func apply(camera: Camera3D) -> bool:
	drives = _runs()
	if not drives:
		return false
	camera.global_transform = shown
	BoutCamera.set_gs_fov(camera, shown_fov)
	return true


## A game camera holds the views: the GameCamera's set, a track slot or the showcase.
func _runs() -> bool:
	return bout_cam != null or intro_slot != 0 or not director.is_empty()


## The eye the game's logic reads (the root's +0x10, the render context's +0x480): the last blend's, without the shake; without a
## game camera the viewer's own.
func eye(camera: Camera3D) -> Vector3:
	return still_eye if drives else camera.global_position


## FUN_00135d60 for the tasks after the cameras' (the glare, the lightning, the cascades): the sub-cameras' own eyes by the weights
## the fade tasks have moved, never shaken; without a game camera the viewer's own.
func weighted_eye(camera: Camera3D) -> Vector3:
	if not drives:
		return camera.global_position
	return CameraBlend.weighted_eye(bout.m, DIRECTOR_AT)


## The view the tasks make themselves (CameraBlend.task_view); without a game camera the viewer's own.
func task_view(camera: Camera3D) -> Transform3D:
	return CameraBlend.task_view(bout.m, DIRECTOR_AT) if drives else camera.global_transform


## The blended view's target (the root's +0x20, for the stage sounds' mix).
func target() -> Vector3:
	return still_target


## A spark mesh's init (FUN_002a5858, in the effects' tasks after the cameras') blends the root with the shake for the view's axes
## (FUN_00135808), over the weights the fade tasks have moved: its eye and target are these until the next frame's first blend,
## and what runs in between reads them (`late_eye`, `late_target`: the lights, the target of the stage's sounds and loops).
## docs/05 3.2 "The shake".
func shake_blend() -> void:
	reblended = _runs()
	if reblended:
		CameraBlend.blend(bout.m, DIRECTOR_AT)
		var off := CameraBlend.shake_offset(bout.m, DIRECTOR_AT)
		moved_eye = bout.m.v3(DIRECTOR_AT + 0x10) + off
		moved_target = bout.m.v3(DIRECTOR_AT + 0x20) + off


## The root's eye and target for the tasks after the effects; `own` the viewer's own target, without a game camera.
func late_eye(camera: Camera3D) -> Vector3:
	return moved_eye if reblended and drives else eye(camera)


func late_target(own: Vector3) -> Vector3:
	return moved_target if reblended and drives else own


## The command 47 among this tick's effect commands arms the throw camera for its fighter, either one (P1's task runs first).
func throw_commands() -> void:
	for r in host.rigs:
		for e in r.fm.effects:
			if int(e[1]) == ThrowCamera.COMMAND:
				var fa: Array = ThrowCamera.command_args(e[2])
				var ok := throw_cam.start(int(e[0]), fa[0], fa[1])
				print_verbose("throw camera: P%d, flags 0x%x delay %d armed %s" % [r.side + 1, fa[0], fa[1], ok])


## The director's throw camera in the bout (docs/05 3.2): the command 47 arms it, then its slot, the fader, the sub-cameras'
## steps and the blend with the GameCamera.
func _throw_camera() -> void:
	throw_commands()
	throw_cam.step(throw_cam.slot_object(ThrowCamera.THROW_SLOT))
	throw_cam.fader_step()
	throw_cam.d.camera_step(DIRECTOR_AT + 0x1000)
	throw_cam.motion_step(DIRECTOR_AT + 0x1400)
	_blend()
	var o := throw_cam.slot_object(ThrowCamera.THROW_SLOT)
	if OS.is_stdout_verbose() and bout.m.s32(o + 0x10) != 0:
		print_verbose("throw camera: path %d phase %d frame %.1f of %.1f, weights 0 %.2f 2 %.2f 3 %.2f" % [bout.m.s32(o + 0x318),
				bout.m.s32(o + 0x324), bout.m.f32(o + 4), bout.m.f32(o + 0x304), throw_cam.weight(0), throw_cam.weight(2),
				throw_cam.weight(3)])
		var mc := DIRECTOR_AT + 0x1400
		print_verbose("  motion camera eye %s target %s keys eye %s floor mode %d height %f" % [
				Vector3(bout.m.f32(mc + 0x10), bout.m.f32(mc + 0x14), bout.m.f32(mc + 0x18)),
				Vector3(bout.m.f32(mc + 0x50), bout.m.f32(mc + 0x54), bout.m.f32(mc + 0x58)),
				Vector3(bout.m.f32(mc + 0x1e0), bout.m.f32(mc + 0x1e4), bout.m.f32(mc + 0x1e8)),
				throw_cam._gs(ThrowCamera.FLOOR_MODE), bout.m.f32(BoutCamera.g(ThrowCamera.FLOOR_HEIGHT))])


## The battle load's VS camera (BattleLoad.posed: the director's mode 4 with view 5 alone, ThrowCamera.vs_start); on leaving it
## the bout's views again.  True while it drives the view.
func _load_camera() -> bool:
	var m := bout.m
	var ld := bout.round.load
	if ld == null or not ld.posed or throw_cam == null:
		if load_cam:
			load_cam = false
			m.w32(DIRECTOR_AT + 0xf8 + 4 * ThrowCamera.REPLAY_VIEW, 0)
			ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)
		return false
	if not load_cam:
		load_cam = true
		throw_cam.vs_start(DIRECTOR_AT, BOUT_CAM_AT, REPLAY_CAMS_AT)
	throw_cam.d.camera_step(throw_cam.d.view(ThrowCamera.REPLAY_VIEW))
	_blend()
	return true


## The K.O. replay's cameras (phase 4, docs/06 2 "The K.O. replay"; ThrowCamera.replay_start / replay_frame / replay_step):
## view 5 on the winner's pad and view 1 blended by the round's weight.  True while it drives the view.  On leaving phase 4 the
## bout's cameras come back, which phase 5's frame 0 hands to its own (_victory_camera).
func _replay_camera() -> bool:
	var m := bout.m
	var r := bout.round
	if r.phase() != 4:
		if replay_cam:
			replay_cam = false
			for k in [ThrowCamera.STILL_VIEW, ThrowCamera.REPLAY_VIEW]:
				m.w32(DIRECTOR_AT + 0xf8 + 4 * k, 0)
			ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)
		return false
	var w := r.fighters[maxi(bout.vm.gs8(RoundFlow.G_WINNER), 0)]
	if not replay_cam:
		replay_cam = true
		var human := w != bout.vm.gs32(MotionVM.G_COMPUTER)
		var vm := bout.vm                                # (not `bout` in the lambda: it would hold this object, see setup)
		throw_cam.replay_start(human, REPLAY_CAMS_AT, func() -> float: return vm.rng.mrg_float(), w)
	throw_cam.replay_frame(bout.vm.gs32(RoundFlow.G_PHASE_TIME), w, r.fighters[r.replay_target], r.replay_weight)
	throw_cam.replay_step(throw_cam.d.view(ThrowCamera.REPLAY_VIEW), m.u32(w + 0x22d8))
	_blend(throw_cam.still_step)
	return true


## Phase 0x1c's camera (Night Terror's return after a ring out, RoundFlow.ring_return): view 5 alone, turning about him
## (ThrowCamera.ring_return_start / ring_return_step); on leaving it the bout's views again (phase 0x1d's FUN_00227068(0) and
## director mode 4).  True while it drives the view.
func _ring_camera() -> bool:
	var m := bout.m
	var r := bout.round
	if r.phase() != RoundFlow.RING_RETURN or r.ring_fighter == 0:
		if ring_cam:
			ring_cam = false
			m.w32(DIRECTOR_AT + 0xf8 + 4 * ThrowCamera.REPLAY_VIEW, 0)
			ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)
		return false
	if not ring_cam:
		ring_cam = true
		throw_cam.ring_return_start(REPLAY_CAMS_AT, r.ring_fighter)
	throw_cam.ring_return_step(r.ring_fighter, bout.vm.gs32(RoundFlow.G_PHASE_TIME))
	_blend()
	return true


## Phase 5's cameras (RoundFlow.victory, FUN_001ad970 from its frame 0): with a winner the director's mode 10, the victory
## camera on the scene's fighter (ThrowCamera.victory_start / victory_step: slot 5's record camera on view 5 alone, the record
## RoundFlow.victory_record), without one mode 0xb (view 3 taking the GameCamera's view and drifting up, ThrowCamera.drift_start
## / drift_step).  It keeps the view through phase 10's one tick between the rounds; then the bout's views again (the next
## round's director mode 4).  True while it drives the view.
func _victory_camera() -> bool:
	var m := bout.m
	var r := bout.round
	var on := r.phase() == 5 and bout.vm.gs32(RoundFlow.G_PHASE_TIME) >= 0 and r.victory_view != 0
	if not on and not (r.phase() == RoundFlow.NEXT_ROUND and victory_cam != 0):
		if victory_cam != 0:
			victory_cam = 0
			m.w32(DIRECTOR_AT + 0xf8 + 4 * ThrowCamera.VICTORY_SLOT, 0)
			ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)
		return false
	if victory_cam == 0:
		victory_cam = r.victory_view
		if victory_cam == RoundFlow.VIEW_VICTORY:
			victory_slot = throw_cam.victory_start(REPLAY_CAMS_AT, r.victory_fighter, r.victory_record)
		else:
			victory_slot = throw_cam.drift_start()
		stands = STANDS
	if _stands():
		pass
	elif victory_cam == RoundFlow.VIEW_VICTORY:
		throw_cam.victory_step(victory_slot)
	else:
		throw_cam.drift_step(victory_slot)
	_blend()
	return true


## Phase 0x19's camera: the scene's own track (4014) on sub-camera 3 alone, the bout's views again once the phase ends.  True while it
## drives the view.
func _ending_camera() -> bool:
	var e := bout.round.ending
	if e == null or bout.round.phase() != EndingScene.PHASE or throw_cam == null:
		return false
	if not e.camera_step(throw_cam, DIRECTOR_AT, BOUT_CAM_AT):   # its own blend, the GameCamera without weight
		return false
	bout_cam.update()
	return true


## Phase 0x14's camera (EnbuDemo; director mode 0x11, FUN_001d47e0): at the phase's frame 0 the director's mode 0 (FUN_0021fc30)
## then the fighter's first camera-set track on sub-camera 3 alone (ThrowCamera.setup_fighter_track), at the fighter's place and
## facing after its placement (FUN_00224660's re-anchor); each frame the track plays (slot type 16) and the views blend.  The pad
## camera on sub-camera 5 and the selector task FUN_00223be0 keep weight 0 in the attract (not ported).  True while it drives.
func _demo_camera() -> bool:
	var d := bout.round.demo
	if d == null or bout.round.phase() != EnbuDemo.PHASE or throw_cam == null:
		return false
	var m := bout.m
	if d.camera_pending:
		d.camera_pending = false
		ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)
		demo_slot = throw_cam.setup_fighter_track(host.rigs[0].fm.f)
		stands = STANDS
	if demo_slot == 0:
		return false
	if not _stands():
		throw_cam.track_slot(demo_slot, ThrowCamera.FIGHTER_TRACK)
		throw_cam.motion_step(throw_cam.d.view(ThrowCamera.ORBIT_VIEW))   # the track's MotionCamera is sub-camera 3 itself
	_blend()
	return true


## The cameras of a stopped bout: a challenger's window over the fight or its hold (the director's mode 8 on RoundFlow.watched:
## a StayCamera closing in on the player that held the cabinet, ThrowCamera.watch_start / watch_step) while the phases 2 and 3
## last, and the continue's and the game over's phases 8 and 9 (mode 6 on the loser, RoundFlow.circled: an AttentionCamera
## circling it, spin_start / spin_step), each on sub-camera 3 alone from its frame 0 on; another phase has the bout's views
## again.  True while it drives the view.
func _stop_camera() -> bool:
	var r := bout.round
	var watch := r.watched != 0 and r.phase() in [2, 3]
	var on := r.watched if watch else r.circled if r.phase() in [RoundFlow.CONTINUE, RoundFlow.GAME_OVER] else 0
	if on == 0:
		if stop_cam != 0:
			stop_cam = 0
			ThrowCamera.setup_bout(bout.m, DIRECTOR_AT, BOUT_CAM_AT)
		return false
	if stop_cam != on or stop_watch != watch:
		stop_cam = on
		stop_watch = watch
		ThrowCamera.setup_bout(bout.m, DIRECTOR_AT, BOUT_CAM_AT)   # the views' memory as the bout lays it out (as mode 3's)
		stop_slot = throw_cam.watch_start(on) if watch else throw_cam.spin_start(on)
		stands = 0 if watch else STANDS                  # the flow opens the window at the tick's head, before the fighters' step
	throw_commands()                                     # a command 47 under way starts the slot's task again
	if not _stands():
		if watch:
			throw_cam.watch_step(stop_slot)
		else:
			throw_cam.spin_step(stop_slot)
		throw_cam.fader_step()
	_blend()
	return true


## The battle start's cameras (docs/03 2.4.1 "The battle start"): phase 6 the director's mode 1, the stage's intro track on
## sub-camera 3 alone (ThrowCamera.setup_track, weights by FUN_00227068); phase 7 from an entrant's frame 1 mode 2
## (ThrowCamera.round_start with the fighter's +0x23ae as the variant, the StareCamera); every round's phase 1 in a player's
## bout from its frame 0 mode 3 (ThrowCamera.round_intro: the "great" camera, handed back to the GameCamera from its frame 60);
## from phase 2 the bout's cameras again (mode 4, ThrowCamera.setup_bout; after the round intro the GameCamera keeps its
## weight).  The frame phase 7 (or 6) hands over to phase 1 (its time -1) keeps the start's camera: the director's mode stays
## until phase 1's frame 0 sets mode 3 (regression: the bout's cameras showed for that one frame).  True while it drives the
## view.  A command 47 during an entrance would hand it to the throw camera in the game, but none comes: the KH11 packs call it
## in motions of bank 0 alone, never in the entrances' bank 1 [C data].  The attract's bouts
## (DAT_00419d1c 1 .. 2) run the director's mode 7 instead, at phase 1's and again at phase 2's frame 0 (ThrowCamera.showcase_start:
## the showcase on sub-camera 3 alone, its sub-modes asked by AttractDirector.REQUESTS); it keeps the view through the fight and
## the round's end (phase 3; the attract has no K.O. replay) until phase 5's victory camera, as in camera_director2.json.  (Game
## mode 0xb's FUN_00220118 / FUN_00221e48 are dead code: the arcade never stores the mode, docs/03 1.)
func _start_camera() -> bool:
	var m := bout.m
	var ph := bout.round.phase()
	var t := bout.vm.gs32(RoundFlow.G_PHASE_TIME)
	var player := bout.vm.gs8(RoundFlow.G_SPECIAL) == 0              # a player's bout: every phase 1 runs the round intro
	if (ph == 1 or ph == 2) and t == 0 and RoundFlow.in_demo(bout.vm) and throw_cam \
			and not (start_cam == SHOWCASE_CAM and showcase_phase == ph):
		start_slot = throw_cam.showcase_start()
		start_cam = SHOWCASE_CAM
		stands = STANDS
		showcase_phase = ph
	if ph == 1 and start_cam != 1 and t == 0 and player and throw_cam:
		ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT)   # the views' memory as the bout lays it out (sub-camera 3 at +0x1000)
		start_slot = throw_cam.round_intro()
		start_cam = 1
		stands = STANDS
	if ph == 6 and start_cam == 0 and intro_track.size() > 0x48 and throw_cam:
		m.add(INTRO_FILE_AT, intro_track)
		start_slot = ThrowCamera.setup_track(m, DIRECTOR_AT, INTRO_FILE_AT)
		m.w32(DIRECTOR_AT + 0xf8 + 4 * ThrowCamera.MOTION_VIEW, 0)   # the track's camera takes the bout MotionCamera's memory:
		for k in 8:                                                   # view 2 off until setup_bout, or the blend adds it twice
			throw_cam.set_weight(k, 1.0 if k == ThrowCamera.ORBIT_VIEW else 0.0)
		start_cam = 6
		stands = STANDS
	if ph == 7 and bout.round.entering != 0 and throw_cam:
		throw_cam.round_start(bout.round.entering, int(m.u8(bout.round.entering + 0x23ae) != 0))
		start_cam = 7
		stands = STANDS
	var intro_next := ph == 1 and t < 0 and player                    # phase 1's frame 0 (mode 3) comes next
	if start_cam != 0 and ph != 6 and ph != 7 and not intro_next and not (start_cam == 1 and (ph == 1 or t < 0)) \
			and not (start_cam == SHOWCASE_CAM and ph in SHOWCASE_PHASES):
		ThrowCamera.setup_bout(m, DIRECTOR_AT, BOUT_CAM_AT, start_cam == 1)
		start_cam = 0
	if start_cam == 0:
		return false
	if start_cam == SHOWCASE_CAM:
		throw_commands()                                      # a command 47 sets the mode word 4 only (DAT_00419d1c)
	match 0 if _stands() else start_cam:
		SHOWCASE_CAM:
			throw_cam.d.showcase(start_slot)
			throw_cam.fader_step()
			throw_cam.d.camera_step(throw_cam.d.view(ThrowCamera.ORBIT_VIEW))
		1:
			throw_cam.great_step(start_slot)
			throw_cam.fader_step()
			throw_cam.d.camera_step(throw_cam.d.view(ThrowCamera.ORBIT_VIEW))
		6:
			throw_cam.track_slot(start_slot)
			throw_cam.motion_step(DIRECTOR_AT + 0x1400)
		7:
			throw_cam.stare_step(throw_cam.d.view(ThrowCamera.ORBIT_VIEW))
	_blend()
	return true
