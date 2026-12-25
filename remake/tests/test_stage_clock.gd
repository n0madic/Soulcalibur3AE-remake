extends SceneTree
## The stage's clocks through a flow bout's battle load (BoutViewer._stage_clock / _stage_frame, BattleLoad.stage_in /
## stage_shown; docs/formats/stage-geometry.md 3.1 "Every scene", docs/03 2.4.1 "The battle load").  The game makes the stage's
## node-record tasks (effect objects, movers, gimmicks, instance motion, filters: FUN_00117318) as STG_MDL's children at its
## stage load's case 3, the loading task's step 165, and runs them from that frame; STG_MDL draws the model, whose draw runs the
## transform stream (FUN_00104300: animation records, node programs, flip-books), from the frame the stage is shown (+0x69: the
## loading word 3, step 171) [C code, B03 0x1e9850 / 0x1e9640; C live 2026-12-11, attract loads of stage ids 25, 24, 20 and two
## forced to stage id 4 (0074)].
## The port runs the load, a part of the phase machine, at its tick's end, the head of the game's next frame, and the fighters' step
## of that frame in the next tick: the stage starts in that one too, one tick after the load's words (BoutViewer.stage_due).
## Regressions: the port ran the whole stage from the load's first frame, 165 game frames ahead of the game's at the fight; then
## from the load's own tick, a frame ahead of the fighters and of the cameras that stand with them.
##
##   godot --headless --path remake --script res://tests/test_stage_clock.gd
## Needs the viewer assets (`make import`: stage_0310.glb, stage_0074.glb, fighter_0008.glb, motions_0608.glb; the reel's
## piece: `make import`, EnbuDemo.files of Abyss) and is skipped without them.

const STAGE := "res://assets/stage_0310.glb"      # a haze grid (its filter task), movers and animation records
const LOAD_FRAMES := 400                 # at most this many frames to the load's end
const SHOWN_AFTER := 6                   # the stage shown 6 frames after its stage load (steps 165 / 171)
const AFTER := 10                        # frames run after the load
const ABYSS := 0x26                      # a demonstration reel piece (game mode 10's short load)
## 0074's one kind-3 mover through an attract load, live 2026-12-11 (B03 through PINE every vsync, the bout forced to stage id 4):
## FUN_00162608 registers and starts it at the stage load's case 3 (t one frame's step, 1/240), the mover task FUN_00162ae0 runs
## it in that frame and every frame on with dt 1 and the factor 1: its t and target position after the stage load's frame and
## after the fight's first frame (phase 1), 7 frames later; the positions as read, to 3 places.
const STAGE_MOVER := "res://assets/stage_0074.glb"
const INTRO_STAGE := "res://assets/stage_0400.glb"   # a player's bout from its load to the fight (_round_intro_clock)
const STARE_UPDATES := 0x230             # the StareCamera's updates (ThrowCamera.stare_step)
const MOVER_T := [0.008333333767950535, 0.03749999776482582]
const MOVER_POS := [Vector3(0.119, 0.0, -0.026), Vector3(0.964, 0.0, -0.215)]
const POS_EPS := 0.0006
## The game's eye in a Standard run's stage intros [C capture track_intro1.json]: {the track's frames played: the eye}.  The track of
## 0040 and 0250 turns with the stage's instance motion, whose task has run 7 frames before the track's first.
const INTRO_EYES := {"res://assets/stage_0040.glb": {2: Vector3(-5.9523, 1.0981, 3.0673), 101: Vector3(-5.0787, 1.7728, 7.4497), 359: Vector3(2.6517, 2.2199, 8.0329)},
		"res://assets/stage_0250.glb": {2: Vector3(-2.9852, 0.9432, -6.9082), 101: Vector3(-6.0518, 0.7696, 1.8198), 359: Vector3(-0.5838, 1.7617, 6.9948)}}
const EYE_EPS := 0.0002

var failures := 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	if not FileAccess.file_exists(STAGE) or not FileAccess.file_exists("res://assets/fighter_0008.glb") \
			or not FileAccess.file_exists("res://assets/motions_0608.glb"):
		print("stage clock checks skipped (run make import)")
	else:
		var at := await _flow_clock(_viewer(STAGE), true)
		if at >= 2:
			await _process_frame(at)
		if FileAccess.file_exists(STAGE_MOVER):
			await _mover_clock()
			for path in OS.get_environment("SC3_LOAD_CAPTURE").split(",", false):
				await _mover_capture(path)
		else:
			print("mover check skipped (run make import)")
		await _showcase_clock()
		if FileAccess.file_exists(INTRO_STAGE):
			await _round_intro_clock()
		await _wind_root()
		for stage in INTRO_EYES:
			if FileAccess.file_exists(stage):
				await _intro_eyes(stage)
			else:
				print("intro check on %s skipped (run make import)" % stage)
	var abyss := EnbuDemo.files(ABYSS)
	if not abyss.is_empty() and FileAccess.file_exists(abyss.fighter) and FileAccess.file_exists(abyss.stage):
		await _flow_clock(_demo_piece(ABYSS), false)
	else:
		print("demonstration piece check skipped (run make import)")
	BoutHarness.dispose_all()
	BoutViewer.next_bout = null
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func _viewer(stage: String) -> BoutViewer:
	BoutViewer.next_bout = BoutHarness.flow_bout(stage, GameFlow.MODE_ATTRACT, 1, [false, false])
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	return w


## A piece of the demonstration reel as game/arcade.gd's `bout_picked` makes it (game mode 10, its quick load).
func _demo_piece(id: int) -> BoutViewer:
	var fs := EnbuDemo.files(id)
	BoutViewer.next_bout = BoutHarness.demo_bout(fs, id)
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	return w


## One frame of the viewer as its _process runs it with one tick: the VM's tick (the load's step, _loading_frame, _stage_clock),
## the stage, the lights.
static func _frame(w: BoutViewer) -> void:
	w._vm_tick()
	w._stage_frame(BoutViewer.FRAME)
	w._light_frame()


## What only the stage's tasks change (the gimmicks' frame counter DAT_00399590, the haze grid) and what only its model's draw
## changes (the transform stream's animation records and node matrices, the flip-books).
static func _tasks_state(w: BoutViewer) -> Array:
	return [w.stage_anim.flock_frame, w.stage_haze.grid.duplicate() if w.stage_haze else PackedFloat32Array()]


static func _stream_state(w: BoutViewer) -> int:
	return str([w.stage_anim.anims, w.stage_anim.world, w.stage_anim.weights]).hash()


## A flow bout through its load: nothing of the stage runs before its stage load; its tasks from the tick after the stage load came
## (BattleLoad.stage_in), its model's draw SHOWN_AFTER ticks later (BattleLoad.stage_shown) in a full load; both on to the
## load's end and after.  -> the frame the stage load came at (-1 when it never came).
func _flow_clock(w: BoutViewer, full: bool) -> int:
	var r := w.bout.round
	var name := "demonstration" if not full else "attract bout"
	check(r.loading() and w.stage_fx.waiting and w.stream_waiting, "%s: its load holds the stage" % name)
	var tasks0 := _tasks_state(w)
	var stream0 := _stream_state(w)
	var steps0 := w.stage_steps
	var draws0 := w.stream_steps
	var n := 0
	var early := 0
	var faded := 0                                          # frames with a light's fader before STG_MDL (FUN_00144118)
	var bare := 0                                           # ticks past the load without the stage's draw
	var fx_seen := 0                                        # frames with StageFx drawn before the stage is shown
	while r.load and not r.load.stage_in() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
		early += int(w.stage_steps != steps0 or w.stream_steps != draws0 or _tasks_state(w) != tasks0
				or _stream_state(w) != stream0)
		faded += int(w.lights != null and (w.lights.stage_model or not w.lights.faders.is_empty()))
		fx_seen += int(_fx_visible(w))
	check(early == 0, "%s: no stage step up to its stage load's tick (%d frames with one)" % [name, early])
	check(faded == 0, "%s: no STG_MDL and no light fader up to the stage load's tick (%d frames with one)" % [name, faded])
	if r.load == null or not r.load.stage_in():
		check(false, "%s: the stage load during the battle load (%d frames)" % [name, n])
		w.queue_free()
		await process_frame
		return -1
	var loaded := n
	var shown := n if r.load.stage_shown() else -1          # the tick the load shows the stage in
	_frame(w)
	n += 1
	var at := n                                             # the stage's first tick
	check(w.stage_steps == steps0 + 1 and w.stage_anim.flock_frame == tasks0[0] + 1,
			"%s: the stage's tasks run from the tick after the stage load's (frame %d: %d steps)" % [name, at, w.stage_steps - steps0])
	check(w.lights.stage_model, "%s: STG_MDL lives from the stage's first tick" % name)
	if full:                                                # 0310's two kind-6 lights of type 1 (C live on 0324 / 0344: 6 / 1)
		var want := w.lights.order.filter(func(i: int) -> bool: return w.lights.lights[i][0xc] == 1).size()
		check(want == 2 and w.lights.faders.size() == want,
				"the list's flickering lights get their faders in the stage's first tick (%d of %d)" % [w.lights.faders.size(), want])
	if w.stage_haze:
		check(w.stage_haze.grid != tasks0[1], "%s: the haze filter task ran its grid at the stage load" % name)
	if shown < 0 and r.load and r.load.stage_shown():
		shown = n
	while shown != n - 1 and r.load and n < LOAD_FRAMES:
		check(w.stream_steps == draws0 and _stream_state(w) == stream0,
				"%s: no model draw up to the tick the stage is shown in (frame %d)" % [name, n])
		fx_seen += int(_fx_visible(w))
		_frame(w)
		n += 1
		bare += int(not r.loading() and w.stream_waiting)
		if shown < 0 and (r.load == null or r.load.stage_shown()):
			shown = n
	check(bare == 0, "%s: the stage is drawn in the load's last tick (%d ticks without it)" % [name, bare])
	check(shown >= 0 and w.stream_steps == draws0 + 1 and _stream_state(w) != stream0,
			"%s: the model's draw from the tick after the stage is shown (frame %d, %d draws)" % [name, shown, w.stream_steps - draws0])
	check(fx_seen == 0 and _fx_visible(w), "%s: the stage's effect objects draw from the stage shown (%d frames before, %s then)" % [
			name, fx_seen, _fx_visible(w)])
	check(w.stage_steps - steps0 == n - at + 1, "%s: the tasks every frame since the stage load (%d steps in %d frames)" % [
			name, w.stage_steps - steps0, n - at + 1])
	if full:
		check(shown - loaded == SHOWN_AFTER, "the stage shown %d frames after its stage load (%d)" % [SHOWN_AFTER, shown - loaded])
	while r.loading() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	check(not r.loading(), "%s: the load ends (frame %d)" % [name, n])
	if full:
		check(n == shown + 1, "the load ends the frame after the stage is shown (%d, %d)" % [n, shown])
	for i in AFTER:
		_frame(w)
		n += 1
	check(w.stage_steps - steps0 == n - at + 1 and w.stream_steps - draws0 == n - shown,
			"%s: both clocks on after the load (%d / %d steps)" % [name, w.stage_steps - steps0, w.stream_steps - draws0])
	check(await BoutHarness.drain_sounds(self, w), "%s: the bout's sounds let go" % name)
	w.queue_free()
	await process_frame
	return loaded


## StageFx drawn: its meshes' node and its flares' CanvasLayer (BoutViewer._fx_drawn: the 0x200 / 0x800 rule of sc3_task_run).
## Regression: the effect objects drew from the load's start, the flares' sprites over the VS picture.
static func _fx_visible(w: BoutViewer) -> bool:
	return w.stage_fx_node.visible and (w.stage_fx.layer == null or w.stage_fx.layer.visible)


## 0074's mover against the game's: after the stage load's frame and after the fight's first frame.
func _mover_clock() -> void:
	var w := _viewer(STAGE_MOVER)
	var r := w.bout.round
	var n := 0
	while r.load and not r.load.stage_in() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	check(w.stage_anim.movers.size() == 1, "0074 has one mover (%d)" % w.stage_anim.movers.size())
	if w.stage_anim.movers.size() == 1:
		_frame(w)                                           # the stage's step of the load's frame: the tick after's
		n += 1
		_check_mover(w, 0, "the stage load's frame %d" % n)
		while r.loading() and n < LOAD_FRAMES:
			_frame(w)
			n += 1
		_frame(w)
		n += 1
		_check_mover(w, 1, "the fight's first frame %d" % n)
	check(await BoutHarness.drain_sounds(self, w), "0074: the bout's sounds let go")
	w.queue_free()
	await process_frame


## SC3_LOAD_CAPTURE's load on 0074 (load_tasks0074.json): the mover's t and target place on every captured frame from the stage
## load's on, by the updates it has had: t = (k + 2) / 240 after the k-th.  And by the phase's time: in the frame of (phase, time)
## the mover is on the same update as the game's.  The port's tick that runs that frame's fighters and stage is the one after the
## tick whose end set the words.
func _mover_capture(path: String) -> void:
	var game := {}
	var timed := {}                                         # [phase, time] -> the updates the mover has had
	for fr in JSON.parse_string(FileAccess.get_file_as_string(path)):
		if fr.has("movers") and fr.movers.size() == 1 and int(fr.movers[0][1]) == 0:
			var k := roundi(float(fr.movers[0][0]) * 240.0) - 2
			game[k] = fr.movers[0]
			if int(fr.phase) > 0 and int(fr.time) >= 0:
				timed[[int(fr.phase), int(fr.time)]] = k
	if game.is_empty():
		return
	var w := _viewer(STAGE_MOVER)
	var n := 0
	while w.bout.round.load and not w.bout.round.load.stage_in() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	_frame(w)                                               # the stage's step of the load's frame
	var off := []
	var ahead := {}                                         # the port's updates less the game's -> frames
	for k in int(game.keys().max()) + 1:
		if k > 0:
			var at := [w.bout.round.phase(), w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)]
			_frame(w)
			if timed.has(at) and not w.stage_anim.movers.is_empty():
				var by: int = roundi(float(w.stage_anim.movers[0].t) * 240.0) - 2 - timed[at]
				ahead[by] = int(ahead.get(by, 0)) + 1
		if not game.has(k) or w.stage_anim.movers.is_empty():
			continue
		var mv: Dictionary = w.stage_anim.movers[0]
		var pos: Vector3 = (w.stage_anim.mem.get(int(mv.target), Transform3D.IDENTITY) as Transform3D).origin
		if StageAnim.f32(float(game[k][0])) != float(mv.t) or pos != Vector3(game[k][2], game[k][3], game[k][4]):
			off.append([k, mv.t, pos, game[k]])
	print("%s: the mover on %d frames, off %d %s" % [path.get_file(), game.size(), off.size(), off.slice(0, 3)])
	check(w.stage_anim.movers.size() == 1 and game.size() > 100 and off.is_empty(), "%s: 0074's mover equals the game's" % path.get_file())
	check(ahead.keys() == [0] and ahead[0] > 100, "%s: the mover on the game's update at every phase time (the port ahead by %s)" % [
			path.get_file(), ahead])
	check(await BoutHarness.drain_sounds(self, w), "%s: the bout's sounds let go" % path.get_file())
	w.queue_free()
	await process_frame


## The attract's showcase camera is on the phase's step through the phases 1 and 2: in the frame of time t its slot has had t + 1
## updates, as in the game [C captures camera_director3.json, camera_director4.json].  Regression: one ahead.
func _showcase_clock() -> void:
	var w := _viewer(STAGE)
	var n := 0
	var by := {}                                            # [phase, updates - time] -> frames
	while w.bout.round.phase() != 2 or w.bout.vm.gs32(RoundFlow.G_PHASE_TIME) < 60:
		var at := [w.bout.round.phase(), w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)]
		_frame(w)
		n += 1
		if n > 2 * LOAD_FRAMES:
			break
		if at[0] in [1, 2] and at[1] >= 0 and w.cameras.start_slot != 0:
			var k := [at[0], w.bout.m.s32(w.cameras.start_slot) - at[1]]
			by[k] = int(by.get(k, 0)) + 1
	check(by.keys() == [[1, 1], [2, 1]] and by[[1, 1]] > 100 and by[[2, 1]] >= 55, "the showcase on the phases' steps (%s)" % by)
	check(await BoutHarness.drain_sounds(self, w), "the showcase: the bout's sounds let go")
	w.queue_free()
	await process_frame


## The round intro's camera by phase 1's time in a player's bout, from its load through the stage intro and the entrances: the
## weights of the sub-cameras 0 and 3 after the frame of each phase time.  By the code's own shares (the GameCamera's
## (1 - cos(pi n / 60)) / 2 from the frame ThrowCamera.GREAT_BACK on, n = time - 59), and with SC3_INTRO_CAPTURE
## (tools/intro_capture.py, intro_standard2.json) by the captured frames of the same phase time.  Before it the entrances: the
## StareCamera's updates (+0x230) after the frame of phase 7's time t are t, the second entrant's t - RoundFlow.ENTRANCE, as in
## the game (test_camera_director.gd `_entrance_clock` on camera_scenes1.json); the tick that starts it shows the cut alone.
func _round_intro_clock() -> void:
	BoutViewer.next_bout = BoutHarness.flow_bout(INTRO_STAGE, GameFlow.MODE_STANDARD, 0, [true, false])
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	var got := {}                                           # phase 1's time -> the weights [0, 3]
	var stare := {}                                         # phase 7's time less the StareCamera's updates -> frames
	var n := 0
	while w.bout.round.phase() != 2 and n < 6 * LOAD_FRAMES:
		var at := [w.bout.round.phase(), w.bout.vm.gs32(RoundFlow.G_PHASE_TIME)]
		_frame(w)
		n += 1
		if at[0] == 1 and at[1] >= 0:
			got[at[1]] = [w.cameras.throw_cam.weight(0), w.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW)]
		if at[0] == 7 and w.cameras.start_cam == 7 and w.bout.round.phase() == 7 and w.bout.round.entering == 0:
			var late: int = at[1] - w.bout.m.s32(w.cameras.throw_cam.d.view(ThrowCamera.ORBIT_VIEW) + STARE_UPDATES)
			stare[late] = int(stare.get(late, 0)) + 1
	check(stare.keys() == [0, RoundFlow.ENTRANCE] and stare[0] >= RoundFlow.ENTRANCE - 2 and stare[RoundFlow.ENTRANCE] >= RoundFlow.ENTRANCE - 3,
			"the entrances' cameras on the phase's step (%s)" % stare)
	var bad := 0
	for t in got:
		var share := (1.0 - cos(PI * clampi(t - ThrowCamera.GREAT_BACK + 1, 0, ThrowCamera.GREAT_BACK - 1) / ThrowCamera.GREAT_BACK)) / 2.0
		if absf(got[t][0] - share) > 1e-5 or absf(got[t][1] - (1.0 - share)) > 1e-5:
			bad += 1
			if bad <= 3:
				print("  round intro at time %d: %s, want %f" % [t, got[t], share])
	check(got.size() > 100 and bad == 0, "the round intro's shares by the phase's time (%d of %d off)" % [bad, got.size()])
	var path := OS.get_environment("SC3_INTRO_CAPTURE")
	if path != "":
		var seen := 0
		bad = 0
		for fr in JSON.parse_string(FileAccess.get_file_as_string(path)):
			if int(fr.phase) != 1 or not got.has(int(fr.time)):
				continue
			var subs := {}
			for sub in fr.subs:
				subs[int(sub[0])] = float(sub[3])
			seen += 1
			if absf(subs[0] - got[int(fr.time)][0]) > 1e-4 or absf(subs[3] - got[int(fr.time)][1]) > 1e-4:
				bad += 1
		print("round intro's clock vs %s: %d of %d frames off" % [path.get_file(), bad, seen])
		check(seen > 100 and bad == 0, "the round intro's weights at each captured phase time")
	check(await BoutHarness.drain_sounds(self, w), "the round intro: the bout's sounds let go")
	w.queue_free()
	await process_frame


func _check_mover(w: BoutViewer, i: int, at: String) -> void:
	var mv: Dictionary = w.stage_anim.movers[0]
	var pos: Vector3 = (w.stage_anim.mem.get(int(mv.target), Transform3D.IDENTITY) as Transform3D).origin
	check(float(mv.t) == StageAnim.f32(MOVER_T[i]) and pos.distance_to(MOVER_POS[i]) < POS_EPS,   # the float32 the game read
			"0074's mover after %s: t %.9f at %s, the game's %.9f at %s" % [at, mv.t, pos, MOVER_T[i], MOVER_POS[i]])


## The stage intro on a moving stage: the camera goes with the surroundings (ThrowCamera.scene_inverse), in step with the stage's
## tasks since its load.  Regression: the port's track stood in the world, up to 3.3 m off on 0040.
func _intro_eyes(stage: String) -> void:
	BoutViewer.next_bout = BoutHarness.flow_bout(stage, GameFlow.MODE_STANDARD, 0, [true, false])
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	var n := 0
	while w.bout.round.phase() != 6 and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	check(w.bout.round.phase() == 6, "%s: a Standard bout's load ends in the stage intro" % stage)
	var want: Dictionary = INTRO_EYES[stage]
	var played := 0
	while played < 359 and w.bout.round.phase() == 6 and n < 2 * LOAD_FRAMES:
		if w.cameras.start_slot != 0 and w.cameras.start_cam == 6:
			played = int(w.bout.m.f32(w.cameras.start_slot + 4))
			if want.has(played):
				var eye := CameraBlend.transform(w.bout.m, BoutCameras.DIRECTOR_AT).origin
				check(eye.distance_to(want[played]) < EYE_EPS, "%s: the intro's eye after %d frames %s, the game's %s" % [
						stage, played, eye, want[played]])
		_frame(w)
		n += 1
	check(played == 359, "%s: the intro runs (%d frames)" % [stage, played])
	check(await BoutHarness.drain_sounds(self, w), "%s: the bout's sounds let go" % stage)
	w.queue_free()
	await process_frame


## The arcade's one wind root through a flow bout's load: the bout blows the root the scene before left (its emitters and its
## scale) until its VS set-up writes the scale 0.2 and its stage load's case 3 runs the stage's type-5 record (FUN_001f09e0: the
## emitters killed, the record's WindPara and a WindRing made, all in the root's next update, StageWind.queue); the load's end
## writes 1 [C code, B03 0x1a7e70 / 0x1f04f8 / 0x1eff10 / 0x1ef750; docs/formats/model.md 5.6 "One root for the whole game"].
## Regression: the record rebuilt the root in the stage load's own frame, one before the game's; and a flow bout built a root of
## its own from the record at its set-up, 165 frames ahead of the game's, and the next scenes saw the select's or the title's
## emitters instead of the bout's.
func _wind_root() -> void:
	var gf := GameFlow.new()
	GameFlow.current = gf
	gf.wind_root.rebuild({"dir": [1.0, 0.0, 0.0], "strength": 7.5, "period": 3.0})   # the scene before's emitters and a
	gf.wind_root.scale = StageWind.SCALE_NEW          # scale none of the load's writes gives (the values only tell them apart)
	var before := gf.wind_root.para
	var w := _viewer(STAGE)
	var r := w.bout.round
	check(w.wind == gf.wind_root and w.wind.para == before and not w.wind_record.is_empty(),
			"a flow bout blows the arcade's root as the scene before left it")
	var n := 0
	var kept := true
	var scale_ok := true
	while r.load and not r.load.stage_in() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
		if r.load and not r.load.stage_in():
			kept = kept and gf.wind_root.para == before
			scale_ok = scale_ok and gf.wind_root.scale == (BattleLoad.VS_WIND if r.load.posed else StageWind.SCALE_NEW)
	check(kept, "the root keeps the scene before's emitters to the stage load")
	check(r.load and r.load.stage_in() and gf.wind_root.para == before, "and through the stage load's tick %d" % n)
	_frame(w)                                               # the game's frame of the stage load: the record's commands wait
	n += 1
	check(gf.wind_root.para == before, "and through the stage load's own frame, the tick after")
	_frame(w)
	n += 1
	check(scale_ok, "the scene before's scale to the VS set-up, then 0.2")
	var want := StageWind.compressed(float(w.wind_record.get("strength", 0.0)), w.game_mode)
	check(gf.wind_root.para != before and gf.wind_root.para != null and gf.wind_root.para.strength == want
			and gf.wind_root.ring != null, "the frame after, %d: the stage's record rebuilt the root" % n)
	while r.loading() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	check(gf.wind_root.scale == BattleLoad.RUN_WIND, "the load's end: the root's scale 1")
	check(await BoutHarness.drain_sounds(self, w), "the wind bout's sounds let go")
	w.queue_free()
	await process_frame
	GameFlow.current = null


## _process with two VM ticks in one drawn frame, the stage's first tick the second: the first tick's stage step is held, the
## second's runs (frame_steps: the stage steps once a tick, after all of the frame's ticks).
func _process_frame(at: int) -> void:
	var w := _viewer(STAGE)
	for i in at - 1:
		_frame(w)
	var steps := w.stage_steps
	var flock := w.stage_anim.flock_frame
	check(not w.bout.round.load.stage_in(), "the tick before the stage load")
	w._process(BoutViewer.FRAME * 2.5)
	check(w.bout.round.load.stage_in(), "the drawn frame's first tick is the stage load's")
	check(w.stage_steps == steps + 1 and w.stage_anim.flock_frame == flock + 1,
			"one stage step of the frame's two: the tick after the stage load's (%d)" % [w.stage_steps - steps])
	check(await BoutHarness.drain_sounds(self, w), "the bout's sounds let go")
	w.queue_free()
	await process_frame
