extends SceneTree
## Tests of remake/engine/stage_run.gd (the stage's systems in the scenes without fighters: the select's background and
## previewed stage, the title's, the mode select's and the ranking's stage; docs/05 5.3, docs/formats/stage-geometry.md 3.1) on
## the viewer's stage assets (`make import`; skipped without them).
##
##   godot --headless --path remake --script res://tests/test_stage_run.gd
##
## Regression: those views ran only a stage's node animation and dropped its requests (StageAnim.drop_requests), though every
## scene that loads a stage registers all its node records (FUN_00117318: the effect objects, the gimmick objects, the screen
## filters): the effects, the filters, the gimmick sounds and the animals' dust were missing.

const ASSETS := "res://assets"
const ARENA := 102                        # stage id 6: a bank, the smoke type 34, the cannon splashes, the loops 0xbe / 0xc0
const ARENA_ID := 6
const HAZE := 400                         # the type-2 filter (StageHaze)
const LIGHTNING := 592                    # lightning (type 2) and a glow (StageGlow)
const SWEEP := [0, 54, 270, 344, 400, 414, 522, 592]   # flares, snow, breath, vortex, rain, sheets, rocks, grass, lightning
const SOUND := 0xca                       # a stage-bank entry (bus 11)
const AT := Vector3(2.0, 1.0, -4.0)
const TARGET := Vector3(0.0, 1.0, 0.0)

var failures := 0


func _initialize() -> void:
	_run.call_deferred()                    # the root is in the tree from the first frame on


func _run() -> void:
	if not ResourceLoader.exists(_path(ARENA)):
		print("stage run tests skipped (no stage_%04d.glb: make import)" % ARENA)
		quit(0)
		return
	_requests()
	_gate()
	_loops()
	_filters()
	_lightning()
	_sweep()
	_wind_root()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _path(a4: int) -> String:
	return "%s/stage_%04d.glb" % [ASSETS, a4]


## A view as the select's / the title's: a SubViewport with a camera (GammaFrame on it) and an environment.
func _view() -> Dictionary:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	root.add_child(vp)
	var env := Environment.new()
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	vp.add_child(cam)
	GammaFrame.attach(cam)
	cam.look_at_from_position(Vector3(0, 1.5, 6), TARGET, Vector3.UP)
	return {vp = vp, cam = cam, env = env}


func _stage(v: Dictionary, a4: int, id: int) -> Dictionary:
	var st := SelectView3D.instance_stage(load(_path(a4)) as PackedScene, v.vp, id)
	(st.run as StageRun).view(v.cam)
	return st


func _free(v: Dictionary) -> void:
	(v.vp as Node).free()


## A Bgm outside a bout in scene `scene` (the flow's words), its sliders reset to 1.0.
static func _bgm(scene: int, attract_sound := false) -> Bgm:
	var b := Bgm.new()
	b.scene = scene
	b.attract = false
	b.attract_sound = attract_sound
	return b


## The requests: a cry keyed on at the game's positional mix x its bus's gain, the animals' dust on FighterFx, both queues
## cleared; the menus' slider 4 at 0 keys it on silent (the select, the mode select).
func _requests() -> void:
	var v := _view()
	var st := _stage(v, ARENA, ARENA_ID)
	var run: StageRun = st.run
	var anim: StageAnim = st.anim
	check(anim.stage_id == ARENA_ID and anim.sound_slots == run.stage_sound.slots, "the stage id and the sound slots reach StageAnim")
	check(run.sound != null and run.sound.stage != "", "the stage's bank (extras.sc3_sound)")
	var bgm := _bgm(GameFlow.LOAD)
	run.listen(bgm)
	anim.sounds.append([SOUND, AT])
	var p := Vector3(0.0, 0.2, 0.0)
	anim.smokes.append({s = StageAnim.FLOCK_OUT_DUST, life = StageAnim.FLOCK_DUST_LIFE, p = p, v = Vector3(0.01, 0, 0),
			colour = Color.WHITE})
	var cam: Camera3D = v.cam
	run.frame(anim, cam, TARGET)
	check(anim.sounds.is_empty() and anim.smokes.is_empty(), "the frame takes both queues")
	var want := run.sound.positional(SOUND, AT, cam.global_position, TARGET)
	check(run.played == 1 and run.dropped == 0 and not want.is_empty(), "the cry keyed on (played %d, dropped %d)" % [run.played, run.dropped])
	if run.played == 1 and not want.is_empty():
		var on := run.room.sounding(want.stream)
		check(int(want.bus) == SoundBus.LOOPS, "the stage bank plays on bus 11 (%d)" % int(want.bus))
		check(on.size() == 1 and on[0].volume == float(want.volume) and is_equal_approx(on[0].player.pitch_scale, on[0].pitch)
				and VoiceRoom.gains_of(on[0].player).distance_to(on[0].gains(bgm.buses).abs()) < 2.0 / VoiceMix.PAN_TOP,
				"at the game's volume x the bus's gain, its pan and its pitch (%d voices)" % on.size())
	check(run.spawned == 1 and run.smoke.smoke.size() == 1, "the dust goes to FighterFx (%d)" % run.spawned)
	var puff: Dictionary = run.smoke.smoke[0]
	check(puff.life == StageAnim.FLOCK_DUST_LIFE and puff.p == p, "the animals' dust moves from the next frame on: %s" % puff)
	bgm.buses.set_slider(0.0, SoundBus.SLIDERS - 1, 1)     # GameFlow.menu_sliders: slider 4 at 0 in one frame
	bgm.buses.frame()
	anim.sounds.append([SOUND, AT])
	run.frame(anim, cam, TARGET)
	check(puff.life == StageAnim.FLOCK_DUST_LIFE - 1.0 and puff.p.x < p.x, "then by one frame: %s" % puff)
	var last: VoiceMix.Voice = run.room.sounding().back()
	check(run.played == 2 and last.player.playing and last.player.volume_db == VoiceRoom.SILENT_DB,
			"slider 4 at 0: keyed on, silent (%f dB)" % last.player.volume_db)
	_free(v)


## The gate FUN_002780f0: no flow (no listen) drops a request; the title (scene 6) drops it unless SOUND IN ATTRACT MODE.
func _gate() -> void:
	var v := _view()
	var st := _stage(v, ARENA, ARENA_ID)
	var run: StageRun = st.run
	var anim: StageAnim = st.anim
	anim.sounds.append([SOUND, AT])
	run.frame(anim, v.cam, TARGET)
	check(run.played == 0 and run.dropped == 1 and anim.sounds.is_empty(), "without the flow: dropped")
	run.listen(_bgm(GameFlow.TITLE))
	anim.sounds.append([SOUND, AT])
	run.frame(anim, v.cam, TARGET)
	check(run.played == 0 and run.dropped == 2, "the title without SOUND IN ATTRACT MODE: dropped")
	run.listen(_bgm(GameFlow.TITLE, true))
	anim.sounds.append([SOUND, AT])
	run.frame(anim, v.cam, TARGET)
	check(run.played == 1, "the title with SOUND IN ATTRACT MODE: keyed on")
	_free(v)


## FUN_0027c690 in scene 0xb: the stage's loop voices keyed on with the bus 11's ramp from 0, each heard at its mix x the gain;
## behind a closed gate none; release stops them.
func _loops() -> void:
	var v := _view()
	var st := _stage(v, ARENA, ARENA_ID)
	var run: StageRun = st.run
	run.start_loops()
	check(run.room.sounding().is_empty(), "no flow: no loop voice")
	var bgm := _bgm(GameFlow.LOAD)
	run.listen(bgm)
	run.start_loops()
	var want: int = StageSound.LOOPS[ARENA_ID].size()
	var loops := run.room.sounding()
	check(run.stage_sound.playing.size() == want and loops.size() >= want and bgm.buses.ramps.has(SoundBus.LOOPS),
			"the loop voices keyed on (%d of %d) and the bus 11's ramp started" % [run.stage_sound.playing.size(), want])
	bgm.buses.tasks()
	bgm.buses.frame()
	run.frame(st.anim, v.cam, TARGET)
	var cam: Camera3D = v.cam
	for lp in run.stage_sound.playing:
		var m := run.stage_sound.mix(int(lp[0]), cam.global_position, TARGET, (st.anim as StageAnim).scene_motion())
		var on: VoiceMix.Voice = lp[1]
		check(on.player.playing and on.volume == float(m.volume) and on.group == VoiceMix.LOOPS
				and VoiceRoom.gains_of(on.player).distance_to(on.gains(bgm.buses).abs()) < 1e-4,
				"loop voice %d at its mix x the gain (%f dB)" % [int(lp[0]), on.player.volume_db])
	run.release()
	check(run.room.sounding().is_empty() and run.stage_sound.playing.is_empty()
			and loops.all(func(on: VoiceMix.Voice) -> bool: return on.state == VoiceMix.OVER and not on.player.playing),
			"release stops the voices")
	_free(v)


## The screen filters: the glow and the haze in the camera's compositor before GammaFrame (on the frame buffer's values);
## release takes them off the view (the select's next stage).
func _filters() -> void:
	for a4 in [HAZE, LIGHTNING]:
		if not ResourceLoader.exists(_path(a4)):
			continue
		var v := _view()
		var st := _stage(v, a4, 18 if a4 == HAZE else 22)
		var run: StageRun = st.run
		var f: CompositorEffect = run.haze if a4 == HAZE else run.glow
		var fx: Array = (v.cam as Camera3D).compositor.compositor_effects
		check(f != null and (run.glow == null) == (a4 == HAZE) and fx.size() == 2 and fx[0] == f and fx[1] is GammaFrame,
				"%04d: its filter before the decoding (%s)" % [a4, fx])
		run.release()
		fx = (v.cam as Camera3D).compositor.compositor_effects
		check(fx.size() == 1 and fx[0] is GammaFrame, "%04d release: the decoding alone again" % a4)
		_free(v)


## The lightning re-colours the scene's light list: LgtLight made with the stage (FUN_00159dc8), the bolts stepped each frame.
func _lightning() -> void:
	if not ResourceLoader.exists(_path(LIGHTNING)):
		return
	var v := _view()
	var st := _stage(v, LIGHTNING, 22)
	var run: StageRun = st.run
	check(st.lights != null and not (st.lights as StageLights).lgt.is_empty() and not run.fx.lightning.is_empty(),
			"LgtLight on the scene's lights")
	var f0: int = run.fx.lgt.f
	var state: int = run.fx.lgt.state
	for i in 3:
		run.frame(st.anim, v.cam, TARGET)
	check(state == 0 and int(run.fx.lgt.state) == state and int(run.fx.lgt.f) == f0 + 3 * 2,      # LgtSuper's state 0: 2 a frame
			"the lightning steps once a frame (%d -> %d)" % [f0, run.fx.lgt.f])
	_free(v)


## Every effect kind steps in a view without fighters (no script error), the select's backgrounds too.
func _sweep() -> void:
	var paths: Array = SWEEP.map(func(a4): return _path(a4)).filter(func(p): return ResourceLoader.exists(p))
	for bg in [38, 39, 40]:
		var p := "%s/select_bg_%04d.glb" % [ASSETS, bg]
		if ResourceLoader.exists(p):
			paths.append(p)
	for p in paths:
		var v := _view()
		var st := SelectView3D.instance_stage(load(p) as PackedScene, v.vp, -1)
		var run: StageRun = st.run
		run.view(v.cam)
		for i in 4:
			run.frame(st.anim, v.cam, TARGET)
		check(run.fx.frame == 4, "%s: 4 frames" % p.get_file())
		_free(v)


## The scene's one wind root (StageWind.new_root, GameFlow.wind_root): the select's background's record rebuilds it, a previewed
## stage's record again (FUN_001f09e0: the root is a singleton), a stage without one leaves it; only the scene's stepping run
## steps it.  Regression: every view's stage made a root of its own at the bout's scale, so the select's previewed stage blew
## beside the background's and a view before any battle had wind (the game's root starts at the scale 0).
func _wind_root() -> void:
	var bg_path := "%s/select_bg_0038.glb" % ASSETS
	if not ResourceLoader.exists(bg_path):
		return
	var v := _view()
	var r := StageWind.new_root(3)
	var bg := SelectView3D.instance_stage(load(bg_path) as PackedScene, v.vp, -1, r)
	var bg_run: StageRun = bg.run
	var bg_wind: Dictionary = (bg.ex as Dictionary).get("sc3_wind", {})
	check(bg_run.wind == r and bg_run.step_wind and r.para != null and r.para.strength == float(bg_wind.get("strength", -1.0)),
			"the background's record rebuilds the root (strength %s)" % [r.para.strength if r.para else null])
	var arena := SelectView3D.instance_stage(load(_path(ARENA)) as PackedScene, v.vp, ARENA_ID, r, false)
	var run: StageRun = arena.run
	var arena_wind: Dictionary = (arena.ex as Dictionary).get("sc3_wind", {})
	check(run.wind == r and not run.step_wind and r.para.strength == float(arena_wind.get("strength", -1.0)),
			"the previewed stage's record rebuilds the same root")
	var phase: float = r.para.phase[0]
	run.frame(arena.anim, v.cam, TARGET)
	check(r.para.phase[0] == phase, "the previewed stage does not step the root")
	bg_run.frame(bg.anim, v.cam, TARGET)
	check(r.para.phase[0] != phase, "the background steps it")
	check(r.scale == 0.0 and r.sample(StageWind.FAR_POINT) == Vector3.ZERO, "a new root keeps the scale 0: no wind")
	var para := r.para
	var bare := Node3D.new()
	v.vp.add_child(bare)
	StageRun.new({}, 50, bare, StageAnim.new({}), null, r, false)
	check(r.para == para, "a stage without a wind record leaves the root's emitters")
	check(StageRun.arcade_root() == (GameFlow.current.wind_root if GameFlow.current else null), "the flow's root, none outside it")
	_free(v)
