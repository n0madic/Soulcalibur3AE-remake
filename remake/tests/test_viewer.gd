extends SceneTree
## Tests of remake/viewer/viewer.gd on the phase-1 assets (`make import`; skipped without them).
##
##   godot --headless --path remake --script res://tests/test_viewer.gd
##
## Regression: looping a clip jumped the pose and the springs swung out (the game never jumps a pose); the viewer now resets
## the physics on the jump.  clip_045 of fighter 0008: largest spring tip speed in the 0.5 s after the loop 0.36 m/frame
## with the reset, 0.90 without it.
## Attack wind: clip_122 (motion 427, attack 157: active window 23..25, knock-back speeds 90 / 40 / 100) blows one gust of
## strength 200 / 15 per loop, on the frame its window opens (FUN_001b5ed0).
## Ring edge: the collision polygon under the fighter sets its ring-edge level (stage 0102 triangle 1: level 3), which scales
## the WindRing updraft; a polygon with 15 keeps the level.  The floor lookups (springs, smoke, breakables) are the game's mode-0
## queries on the collision table: under the ring-edge polygons (kind 3, up to 14 m) they answer the floor below.
## Start: the fighter stands at its side's round-1 start (engine/start.gd; stage 0102 = stage id 6, angle 0.5: P1 at x = -1.7 on
## the deck, y = 0, facing +x, P2 mirrored), the floor is the highest of three probes on the collision table and reads 0 below
## -0.5 (the old viewer stood the fighter beside the ship at (15, -6, 3), where the highest polygon is -0.501).

const FRAME := 1.0 / 59.94
const CLIP := "clip_045"
const CALM := 0.6                   # m per frame, between the two
const WINDOW := 0.5                 # s after the loop
const ATTACK_CLIP := "clip_122"
const ATTACK_START := 23
const LEVEL3_POINT := Vector3(7.1646, 14.0, -0.2709)    # centroid of stage 0102 collision triangle 1 (kind 3, level nibble 3)
const OUTSIDE_POINT := Vector3(1000.0, 0.0, 0.0)         # outside every stage's collision grid
const RING_0250_Y := 0.004                               # the ring's floor of stages 14 / 26 (test_start.gd START_0250_Y)
const START_P1 := Vector3(-1.7, 0, 0)
const MIRROR_TICKS := 30          # the mirrored bouts' first ticks, the springs still swinging from their start
const DECK_NODE := "node_0036"                         # stage 0102: the deck under the start points
const SEA_POINT := Vector3(15, 0, 3)                     # beside the ship: highest collision polygon -0.501

var failures := 0
var v: Node3D
var n := 0
var length := 0.0
var resets := 0
var after := 0.0
var phase := 0
var gust_frames: Array = []
var closing_since := -1                    # the ticks (ms) the checks ended at, -1 before
## The wait between the sounds' stop and the quit: the audio server drops a stopped playback only on its next mix (its own
## thread), so a quit right after the stop left AudioStreamPlaybackWAV / AudioStreamWAV objects alive at the exit now and then.
const CLOSE_MS := 200


func _initialize() -> void:
	_frame_steps_checks()
	_legend_arg_checks()
	_settings_checks()
	_setup_keeps_args()
	_touch_reads()
	_uv_with_the_stage_at_rest()
	_uv_under_light_off()
	_shade_stage()
	_cli_motions()
	if not FileAccess.file_exists("res://assets/fighter_0008.glb"):
		BoutHarness.dispose_all()
		print("viewer tests skipped (run make import)" if failures == 0 else "FAILED (%d)" % failures)
		quit(1 if failures else 0)
		return
	v = load("res://viewer/viewer.gd").new()
	v.vm_on = false                 # these checks drive raw clips (the VM has its own, tests/test_motion_vm.gd)
	root.add_child(v)


## BoutViewer.frame_steps (no assets): the springs, the stage and the lights step once a VM tick of the frame; without the VM
## whole FRAMEs of the time, at most MAX_TICKS with the backlog dropped.  Regression: they ran every FRAME of real time behind
## the VM's cap, 7 steps a frame against the fighters' 4 in a bout slower than the game.
func _frame_steps_checks() -> void:
	var f := BoutViewer.FRAME
	check(BoutViewer.frame_steps(0.5 * f, 0.2, 3) == [3, 0.0], "with the VM: its ticks, nothing carried over")
	check(BoutViewer.frame_steps(0.0, 0.2, 0) == [0, 0.0], "with the VM and no tick: no step")
	var slow := BoutViewer.frame_steps(0.0, 0.2, -1)
	check(slow[0] == BoutViewer.MAX_TICKS and slow[1] <= f, "without the VM a slow frame: MAX_TICKS steps, the backlog dropped (%s)" % [slow])
	var half := BoutViewer.frame_steps(0.0, 0.5 * f, -1)
	check(half[0] == 0 and is_equal_approx(half[1], 0.5 * f), "half a frame: no step, carried over (%s)" % [half])
	var one := BoutViewer.frame_steps(half[1], 0.5 * f + 1e-6, -1)
	check(one[0] == 1 and one[1] < 1e-5, "the second half: one step (%s)" % [one])


## `--legend=` (ViewerArgs.legend_stats, needs no assets).  Regression: split_floats read a non-numeric token as 0, which the
## clamp raised to 1, so a typo ran the bout at stat 1 instead of being refused.
func _legend_arg_checks() -> void:
	var one: Array = ViewerArgs.legend_stats("20,1,1,200")
	check(one.size() == 2 and one[0] == PackedByteArray([20, 1, 1, 200]) and one[1] == one[0], "one group: both sides: %s" % [one])
	var two: Array = ViewerArgs.legend_stats("20,1,1,200:5,10,10,0")
	check(two.size() == 2 and two[1] == PackedByteArray([5, 10, 10, 1]), "two groups, a stat clamped to 1: %s" % [two])
	for bad in ["STR20,1,1,200", "20,1,1", "20,1,1,2x0", "20,1,1,200:5,10,10"]:
		check(ViewerArgs.legend_stats(bad).is_empty(), "--legend=%s refused" % bad)
	var v := BoutViewer.new()                              # the Legend's human: a run's one side with keys, else the command line's side
	var sides := []
	for c: Array in [[[true, true], 0], [[true, true], 1], [[true, false], 1], [[false, true], 0]]:
		v.humans = c[0]
		v.side = c[1]
		sides.append(v.human_side())
	check(sides == [0, 1, 0, 1], "the human's side: --side= alone, a flow's human before it (%s)" % [sides])
	v.free()


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _process(_d: float) -> bool:
	if v == null:
		return true
	if closing_since >= 0:
		if Time.get_ticks_msec() - closing_since < CLOSE_MS:
			return false
		print("FAILED (%d)" % failures if failures else "OK")
		quit(1 if failures else 0)
		return true
	if phase == 1:
		return _attack_phase()
	if n == 0:
		v.set_process(false)        # driven frame by frame below
		v.clip_index = maxi(0, v.clips.find(CLIP))
		v._play()
		length = v.player.current_animation_length
		resets = v.swing_resets
	v._process(FRAME)
	n += 1
	var t: float = n * FRAME
	if t > length:
		for s in v.rig.swing.springs:
			after = maxf(after, (s.V as Vector3).length())
	if t < length + WINDOW:
		return false
	check(v.swing_resets == resets + 1, "the loop of %s (%.2f s) reset the springs once (%d)" % [CLIP, length, v.swing_resets - resets])
	check(after < CALM, "springs after the loop: %.3f m/frame" % after)
	print("%s loops after %.2f s; largest tip speed in the next %.1f s: %.3f m/frame" % [CLIP, length, WINDOW, after])
	phase = 1
	n = 0
	return false


func _attack_phase() -> bool:
	if n == 0:
		v.clip_index = maxi(0, v.clips.find(ATTACK_CLIP))
		v._play()
		length = v.player.current_animation_length
		resets = v.attack_gusts
	var before: int = v.attack_gusts
	v._process(FRAME)
	n += 1
	if v.attack_gusts > before:
		gust_frames.append(n)
	if n * FRAME < 2.0 * length + 0.05:
		return false
	var loop := int(round(length * 59.94))
	check(gust_frames.size() == 2, "one attack gust per loop of %s: frames %s" % [ATTACK_CLIP, gust_frames])
	if gust_frames.size() == 2:
		check(absi(gust_frames[0] - ATTACK_START) <= 1 and absi(gust_frames[1] - gust_frames[0] - loop) <= 1, "gust on the window's first frame %s" % [gust_frames])
	var g: StageWind.Gust = v.wind.gusts.back() if not v.wind.gusts.is_empty() else null
	check(g != null and absf(g.strength - 200.0 * 0.06666666) < 1e-4, "attack gust strength")
	print("%s: attack gusts at frames %s (loop %d frames)" % [ATTACK_CLIP, gust_frames, loop])
	_ring_checks()
	_break_checks()
	_start_checks()
	_side2_bout_checks()
	_side2_mirror_checks()
	_side2_training_checks()
	_deck_checks()
	_blast_checks()
	_flow_switch_checks()
	_flow_bout_checks()
	_haze_checks()
	_replay_checks()
	_present_checks()
	_local_track_checks()
	# regression: the side sounds read the surface table DAT_00425d20 [P2] where no stage push had mapped it
	check(EeMem.missing.is_empty(), "no read outside the memory regions: %s" % [EeMem.missing.keys().map(func(a): return "0x%x" % a)])
	BoutHarness.dispose_all()
	BoutHarness.stop_sounds(root)
	closing_since = Time.get_ticks_msec()
	return false


## Regression: the AnimationPlayer's clips kept the weapons' local tracks ('<bone>_local', FighterPose's data, no node in the
## fighter scene) on, and the mixer warned of each of them on every cache build (thousands of lines a run).
func _local_track_checks() -> void:
	var lib: AnimationLibrary = v.player.get_animation_library(&"")
	var on := 0
	var off := 0
	var read := 0
	for nm in lib.get_animation_list():
		var a := lib.get_animation(nm)
		for i in a.get_track_count():
			if not str(a.track_get_path(i)).ends_with(FighterPose.LOCAL_SUFFIX):
				continue
			if a.track_is_enabled(i):
				on += 1
			else:
				off += 1
				if read == 0 and a.track_get_key_count(i) > 0 and a.track_get_type(i) == Animation.TYPE_POSITION_3D:
					read = 1 if a.position_track_interpolate(i, 0.0) == a.track_get_key_value(i, 0) else -1
	check(on == 0 and off > 0, "the weapon locals are off in the player (%d on, %d off)" % [on, off])
	check(read >= 0, "an off weapon local still samples its key")


## Regression (no assets): a bout without the flow's settings ran its scripts with the default board's voice flag (English,
## DAT_00419e40, which query 0x5b reads) while --lang=ja played the Japanese voice banks.
func _settings_checks() -> void:
	var ja := BoutViewer.bout_settings(null, false)
	var b := BoutHarness.new_bout()
	b.set_settings(ja)
	check(not ja.english() and b.vm.gs32(OperatorSettings.G_VOICE_ENGLISH) == 0, "--lang=ja: the bout's voice flag is Japanese")
	b.set_settings(BoutViewer.bout_settings(null, true))
	check(b.vm.gs32(OperatorSettings.G_VOICE_ENGLISH) == 1, "English: the voice flag is English")
	var own := OperatorSettings.new()
	check(BoutViewer.bout_settings(own, false) == own, "a flow's settings as they are")


## --fighter without --motions plays the fighter's own pack (ViewerArgs.cli_motions, ViewerCatalog.motions_of); regression: it
## played Mitsurugi's (MOTIONS) on every fighter.  Night Terror's model (CHAR 176) plays Nightmare's pack 635 (Roster's
## sc3_motion_slot remap) without the assets; with them the path is his copy of it (ViewerCatalog.boss_pack), else Nightmare's.
func _cli_motions() -> void:
	var nt := "res://assets/fighter_0176.glb"
	check(Roster.pack_of(ViewerCatalog.block_of(ViewerCatalog.slot_of(nt, "fighter_"))) == 635,
			"Night Terror's model plays Nightmare's pack 635")
	check(ViewerArgs.cli_motions(nt, "res://x/motions_0001.glb") == "res://x/motions_0001.glb", "--motions wins")
	var own := ""
	for f in ["res://assets/motions_0635_39.glb", "res://assets/motions_0635.glb"]:   # his copy of the pack, else the donor's
		if own == "" and ResourceLoader.exists(f):
			own = f
	check(ViewerArgs.cli_motions(nt, "") == (own if own != "" else BoutViewer.MOTIONS),
			"--fighter alone: its own pack (MOTIONS without that file): %s" % ViewerArgs.cli_motions(nt, ""))
	check(ViewerArgs.cli_motions("res://x/not_a_fighter.glb", "") == BoutViewer.MOTIONS, "no pack: MOTIONS")


## Regression (no assets): --stage-anim=off / A freeze the stage alone; the shown fighter's op-8 UV animations
## (FighterLight.step_uv) stepped only in _stage_frame, so they froze with it.  The light loop (`_light_ticks`) steps them then.
func _uv_with_the_stage_at_rest() -> void:
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	var mat := StandardMaterial3D.new()
	mat.resource_name = "body_tex_10"
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	root.add_child(mi)
	var fl := FighterLight.new()
	var speed := 0.6
	fl.bind(mi, {"body_tex_10": {program = FighterLight.UV_PROGRAM, section = 1,
			uv = {mode = StageTex.UV_SCROLL, cols = 0, values = [0.0, 0.0, speed, 0.0], scale = [1.0, 1.0]}}})
	var r := FighterRig.new()                      # a rig without a model: its node and light set here
	r.node = mi
	r.light = fl
	w.rigs.assign([r])
	w.stage_anim_on = false
	w._light_ticks(2)                              # two ticks: the second draws the offset the first stepped to
	var sm := mi.get_surface_override_material(0) as ShaderMaterial
	var off: Variant = sm.get_shader_parameter("uv_offset")   # null while nothing stepped
	check(off is Vector2 and (off as Vector2).is_equal_approx(Vector2(speed * BoutViewer.FRAME, 0.0)),
			"the stage at rest: the fighter's scroll runs (%s)" % off)
	w.stage_anim_on = true
	w._light_ticks(1)                              # _stage_frame steps them then, not the light loop
	check(sm.get_shader_parameter("uv_offset") == off, "the stage running: the light loop leaves them to _stage_frame")
	mi.free()
	w.free()


## The viewer's --light=off (no assets, `_setup_lights` without the stage's lights): the fighters keep their lit shaders under
## FighterLight.PLAIN_BLOCK (`_light_frame`) and their op-8 UV animations run.  Regression: that mode drew Godot's own materials,
## whose blends are not the GS's, and no FighterLight stepped the animations.
func _uv_under_light_off() -> void:
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	var mat := StandardMaterial3D.new()
	mat.resource_name = "body_tex_10"
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	root.add_child(mi)
	var speed := 0.6
	var r := FighterRig.new()                      # a rig without a model: its node and extras set here
	r.node = mi
	r.extras = {sc3_light = {materials = {"body_tex_10": {program = FighterLight.UV_PROGRAM, section = 1,
			uv = {mode = StageTex.UV_SCROLL, cols = 0, values = [0.0, 0.0, speed, 0.0], scale = [1.0, 1.0]}}}}}
	w.rigs.assign([r])
	w.light_off = true
	w._setup_lights({})
	check(w.lights == null and r.light != null and r.light.anims.size() == 1 and r.light.mats.size() == 1,
			"--light=off: the rig's light holds the material and its animation, no stage light runs")
	w.stage_anim_on = false
	w._light_ticks(2)                              # two ticks: the second draws the offset the first stepped to
	var sm := mi.get_surface_override_material(0) as ShaderMaterial
	var off: Variant = sm.get_shader_parameter("uv_offset") if sm else null
	check(off is Vector2 and is_equal_approx((off as Vector2).x, speed * BoutViewer.FRAME), "the fighter's scroll runs (%s)" % off)
	check(sm != null and (sm.get_shader_parameter("ambient") as Vector3).is_equal_approx(Vector3(0.76, 0.76, 0.79)),
			"--light=off: the plain light's ambient")
	mi.free()
	w.free()


## The stage's shading (no assets, BoutViewer.shade_stage): every surface takes StageShade's material, which draws the vertex
## colours alone until the first `update` (--light=off, where none runs): each state's row holds an ambient of 1 and program 0.
func _shade_stage() -> void:
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	for i in 2:
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(i, StandardMaterial3D.new())
	var extras := {sc3_light = {states = [{program = 1, mode = 4, flags = 0x83, ambient = [0.0, 0.0, 0.0, 1.0],
			diffuse = [1.0, 1.0, 1.0, 1.0], spec = null}]}}
	var stage := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = am
	stage.add_child(mi)
	var shade := BoutViewer.shade_stage(stage, extras)
	check(mi.get_surface_override_material(0) is ShaderMaterial and mi.get_surface_override_material(1) is ShaderMaterial,
			"StageShade's material on every surface")
	for row in shade.states.size() + 1:
		check(shade.image.get_pixel(0, row) == Color(1, 1, 1, 0) and shade.image.get_pixel(7, row).g == 0.0,
				"row %d before an update: the vertex colours alone, no fog" % row)
	stage.free()
	check(BoutViewer.shade_stage(null, extras).mats.is_empty(), "no stage root: nothing bound")


## Regression (no assets): the HUD line read the pad as the bout's touch reader once a frame, so with one tick a frame a double
## tap's let-go went to the HUD and the ticks saw a held direction; the line reads the bits held now, the ticks every change.
func _touch_reads() -> void:
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	Pad.touch.reset()
	w._pad()                                               # the bout's reader starts at the log's end
	var t := Time.get_ticks_msec()
	for b in [Pad.RIGHT, 0, Pad.RIGHT, 0]:
		Pad.touch.set_bits(b, t)
	var ticks := []
	for i in 4:
		ticks.append(w._pad() & Pad.RIGHT)
		w._pad(&"")                                        # the frame's HUD line after its one tick
	check(ticks == [Pad.RIGHT, 0, Pad.RIGHT, 0], "a double tap reaches the ticks between the HUD's reads (%s)" % [ticks])
	Pad.touch.reset()
	w.free()


## Regression (no assets): a fighter or stage switch reloads through `next_bout`, which has no mode, sides or training outside
## a flow; the handoff reset them, so --training lost its computer side and clock after a switch.
func _setup_keeps_args() -> void:
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	var cli := ViewerArgs.parse(PackedStringArray(["--training"]), w)
	var t := cli.training
	w._apply_setup(BoutSetup.resolve(cli, BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb")), true)
	check(t != null and w.training == t and w.game_mode == Training.MODE and w.humans == [true, false], "a switch keeps --training")
	w.free()
	w = load("res://viewer/viewer.gd").new()
	var flow := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb")
	flow.mode = GameFlow.MODE_VERSUS
	flow.humans = [true, true]
	w._apply_setup(BoutSetup.resolve(ViewerArgs.parse(PackedStringArray(), w), flow), true)
	check(w.training == null and w.game_mode == GameFlow.MODE_VERSUS and w.humans == [true, true], "a flow's bout sets them")
	check(w.continuing == -1 and w.legend_enter == 1, "no continue, the Legend human enters by default")
	var cont := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb")
	cont.continuing = 1
	cont.legend_enter = 0
	w._apply_setup(cont, true)
	check(w.continuing == 1 and w.legend_enter == 0, "a continue's side and the Legend run's flag come through the handoff")
	check(w.incumbent == -1, "no incumbent outside a versus")
	var vs := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb")
	vs.incumbent = 1
	w._apply_setup(vs, true)
	check(w.incumbent == 1, "the versus incumbent comes through the handoff")
	w.free()
	# the stage words of a stage file (FUN_001e9738 / FightStart.stage_of_slot): its a4 slot -> id and layout
	check(FightStart.stage_of_path("res://assets/stage_0102.glb") == Vector2i(6, 0) and FightStart.stage_of_path("stage_0028.glb") == Vector2i(1, 2)
			and FightStart.stage_of_path("res://assets/select_bg_0038.glb") == Vector2i(-1, -1), "stage file -> (id, layout)")


## A stage with the haze filter (type 2: 0310) keeps the frame's decoding: StageHaze, then GammaFrame in the camera's
## compositor (GammaFrame.add_before).  Regression: the viewer gave the camera a compositor of the haze alone, the frame of the
## haze stages was never decoded.
func _haze_checks() -> void:
	var st := "res://assets/stage_0310.glb"
	if not ResourceLoader.exists(st):
		print("haze checks skipped (no %s: make import)" % st)
		return
	BoutViewer.next_bout = BoutSetup.files(st, "res://assets/fighter_0008.glb", "res://assets/motions_0608.glb")
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	var fx: Array = w.camera.compositor.compositor_effects if w.camera.compositor else []
	check(w.stage_haze != null and fx.size() == 2 and fx[0] == w.stage_haze and fx[1] is GammaFrame,
			"the haze stage's camera: StageHaze, then GammaFrame (%s)" % [fx])
	# the VS draw mode (BattleLoad.posed) drops the stage's filter and keeps the decoding, then gives the compositor back.
	# Regression: it took the whole compositor off, and the VS picture and the posed fighters showed undecoded (washed out).
	var saved := w.camera.compositor
	w.loading.vs_scene(true)
	var vs_fx: Array = w.camera.compositor.compositor_effects if w.camera.compositor else []
	check(vs_fx.size() == 1 and fx.size() == 2 and vs_fx[0] == fx[1], "the VS draw mode: the camera's GammaFrame alone (%s)" % [vs_fx])
	w.loading.vs_scene(false)
	check(w.camera.compositor == saved and saved.compositor_effects == fx, "after the VS draw mode: the haze and the decoding back")
	BoutHarness.stop_sounds(w)
	w.queue_free()
	BoutViewer.next_bout = null


## A game's bout in the viewer starts with the battle load (BattleLoad, docs/03 2.4.1 "The battle load"): phase 0 behind the
## LOADING screen for 172 frames, the computer's (P2's) own-bank entry 1 asked at the counter's frame 0x47 and played on the next
## tick, both eyelids shut at 0x5b; then the battle start (RoundFlow.battle_start): the stage words set, phase 6 with both
## fighters hidden, the stage's intro track (stage 0102: a4/0103, extras.sc3_intro_track) driving the camera on sub-camera 3
## alone and the music title on the HUD; an attract bout loads too, then goes to phase 1, where the director's mode 7 (the
## showcase) takes the view, and again at phase 2's frame 0.
func _flow_bout_checks() -> void:
	var st := "res://assets/stage_0102.glb"
	var track := Marshalls.base64_to_raw(str(_root_extras(st).get("sc3_intro_track", "")))
	if track.size() <= 0x48:
		print("flow bout checks skipped (no intro track in %s: make assets, make import)" % st)
		return
	BoutViewer.next_bout = BoutHarness.flow_bout(st, GameFlow.MODE_STANDARD, 0, [true, false])
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	var vm: MotionVM = w.bout.vm
	check(vm.gs32(RoundFlow.G_STAGE) == 6 and vm.gs32(Bout.G_LAYOUT) == 0, "the bout's stage words (stage id 6)")
	check(w.bout.round.loading() and w.bout.round.phase() == 0 and w.loading.loading_screen and w.loading.loading_screen.visible,
			"a game's new battle starts with its load behind the LOADING screen (phase %d)" % w.bout.round.phase())
	var own: AudioStream = w.audio.sound.char_request(1, BattleLoad.VOICE_ENTRY).get("stream") if w.audio.sound else null
	var sys: AudioStream = w.audio.sound.system_request(BattleLoad.SYSTEM_SOUND).get("stream") if w.audio.sound else null
	var asked := []
	var heard := -1
	var sys_heard := -1
	var tick := [0]
	var lids := []                                        # Bout's eyelid hook (FaceCtl.blink_mode(f, 0)): [tick, fighter, mode]
	var hook: Callable = w.bout.round.on_eyelids
	w.bout.round.on_eyelids = func(fi: int) -> void:
		hook.call(fi)
		var face: FaceCtl = w.bout._face(fi)
		lids.append([tick[0], fi, face._i(fi, 2) if face else -1])
	var n := 0
	var pics := {}                                        # the load screen's picture per tick (regression: a black LOADING)
	var bgm := w.bout.round.bgm
	var jingle := []                                      # the BGM at the load's frame 0: [file, level, the player on at some frame of the load]
	while w.bout.round.loading() and n < 400:
		tick[0] = n
		w._vm_tick()
		if n == 0:
			jingle = [bgm.file, bgm.volume, false]
		if bgm.file == Bgm.JINGLE_FILE and w.audio.bgm_player != null and w.audio.bgm_player.playing:
			jingle[2] = true                              # the stream's preparing frames (Bgm.PREP_*) come first: not on at frame 0
		if w.bout.round.loading():
			pics[w.loading.loading_screen.slot] = true
		if w.bout.round.own_sound.x >= 0:
			asked.append([n, w.bout.round.own_sound])
		if heard < 0 and own and not w.audio.room.sounding(own).is_empty():
			heard = n
		if sys_heard < 0 and sys and not w.audio.room.sounding(sys).is_empty():
			sys_heard = n
		n += 1
	check(n == 173 and w.bout.round.phase() == 6 and not w.loading.loading_screen.visible,
			"the load ends at its frame 172 in the stage intro, the screen hidden (%d ticks, phase %d)" % [n, w.bout.round.phase()])
	check(asked == [[BattleLoad.VOICE_AT, Vector2i(1, BattleLoad.VOICE_ENTRY)]], "P2's entry 1 asked at frame 0x47 (%s)" % [asked])
	_spring_reset_checks(w)
	_stage_smoke_checks(w)
	_glare_checks(w)
	_light_point_checks(w)
	_bgm_checks(w, jingle)
	if own:
		check(heard == BattleLoad.VOICE_AT + VoiceMix.COPY_BUSY, "heard once its sample is in the SPU2 (%d)" % heard)
	var want := BattleLoad.PICTURE if LoadScreen.pictures().has(BattleLoad.PICTURE) else -2
	if want >= 0:
		check(pics.keys() == [want] and not w.loading.loading_screen.text_on and LoadScreen.pictures()[want].get_size() == Vector2(640, 448),
				"the load shows the VS picture a2/0053 on every frame, no NOW LOADING (%s)" % [pics.keys()])
	else:
		print("load picture check skipped (no screens.glb with slot 0x35: make assets, make import)")
	if sys:                                               # regression: the system sound 0x1c had no bank (FUN_0027ca38)
		check(sys_heard == BattleLoad.SOUND_AT + VoiceMix.COPY_BUSY, "the system sound 0x1c played at frame 0x%x's tick (%d)" % [BattleLoad.SOUND_AT, sys_heard])
	var faced := w.bout._face(MotionVM.P1) != null
	check(lids == ([[BattleLoad.EYES_AT, MotionVM.P1, 0], [BattleLoad.EYES_AT, MotionVM.P2, 0]] if faced else
			[[BattleLoad.EYES_AT, MotionVM.P1, -1], [BattleLoad.EYES_AT, MotionVM.P2, -1]]),
			"both fighters' eyelids set to mode 0 at frame 0x5b (%s)" % [lids])
	var eyes := []                                        # the track's eyes (block 0's frames from 0x48 + 0x20, 24 bytes each)
	for k in 8:
		var at := 0x68 + 24 * k
		eyes.append(Vector3(track.decode_float(at), track.decode_float(at + 4), track.decode_float(at + 8)))
	for k in 3:
		w._vm_tick()
	var eye := CameraBlend.transform(w.bout.m, BoutCameras.DIRECTOR_AT).origin
	var near: float = eyes.map(func(e: Vector3) -> float: return e.distance_to(eye)).min()
	check(not w.rigs[0].node.visible and not w.rigs[1].node.visible, "both fighters hidden in the stage intro")
	check(w.cameras.start_cam == 6 and near < 0.05, "the intro track drives the camera (eye %s, %.3f m from the track)" % [eye, near])
	check(w.bout.round.music_title == RoundFlow.MUSIC_TITLES[6], "the stage's music title (0x%x)" % w.bout.round.music_title)
	if TextBank.shared().text(RoundFlow.MUSIC_TITLES[6]) != "":
		check(w.battle_hud.music_title == TextBank.shared().text(RoundFlow.MUSIC_TITLES[6]), "the HUD draws it (%s)" % w.battle_hud.music_title)
	# Regression: the round intro (phase 1) ran the bout's cameras (mode 4) from its frame 0; the game runs mode 3 there (the
	# great camera alone on sub-camera 3, handed back to the GameCamera from frame 60) and mode 4 from phase 2's frame 0
	# (ThrowCamera.round_intro, intro_standard1.json).
	w.bout.round.set_phase(1)
	# A tick ends with the head of the game's next frame (RoundFlow.step), so the camera's frame k meets the fighters' step k in the
	# tick after k + 1 (regression: the phases' cameras ran a frame ahead of the fighters; console_enbu_2.json, BoutCameras._stands).
	var intro := []                                       # per tick from phase 1's frame 0: [start_cam, GameCamera weight, sub-camera 3 weight]
	for k in RoundFlow.INTRO + 2:
		w._vm_tick()
		intro.append([w.cameras.start_cam, w.cameras.throw_cam.weight(0), w.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW)])
	check(intro[0][0] == 1 and intro[30] == [1, 0.0, 1.0] and intro[60][1] == 0.0 and intro[61][1] > 0.0 and intro[61][1] < 0.001,
			"phase 1: the great camera alone to frame 59, the hand-back from 60 (%s %s %s)" % [intro[0], intro[30], intro[61]])
	var last: Array = intro[RoundFlow.INTRO + 1]
	check(intro[RoundFlow.INTRO][0] == 1 and w.bout.round.phase() == 2 and last[0] == 0 and absf(last[1] - 0.999315) < 1e-5
			and last[2] == 0.0 and w.cameras.throw_cam.d.view(0) == BoutCameras.BOUT_CAM_AT,
			"phase 2's frame 0: the bout's cameras, the GameCamera keeping 0.9993 (%s %s)" % [intro[RoundFlow.INTRO], last])
	# Regression: the frame phase 7 ends (phase 1 at its time -1) ran the bout's cameras between the entrance's StareCamera and
	# the round intro's great camera; the director keeps mode 2 until phase 1's frame 0.
	w.cameras.throw_cam.round_start(MotionVM.P1, 0)
	w.cameras.start_cam = 7
	w.bout.round.set_phase(7)
	for k in 2:                                           # phase 7's frame 0, then (with an entrant left) its last frame
		w._vm_tick()
		if w.bout.round.phase() == 1:
			break
		w.bout.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), RoundFlow.ENTRANCES - 1)
	var hand := [w.bout.round.phase(), w.bout.vm.gs32(RoundFlow.G_PHASE_TIME), w.cameras.start_cam, w.cameras.throw_cam.weight(0)]
	check(hand == [1, -1, 7, 0.0], "phase 7's last frame keeps the entrance's camera (phase, time, start_cam, GameCamera: %s)" % [hand])
	w._vm_tick()
	check(w.cameras.start_cam == 1 and w.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0 and w.cameras.throw_cam.weight(0) == 0.0,
			"phase 1's frame 0: the great camera alone (start_cam %d)" % w.cameras.start_cam)
	# Regression: only P1's command 47 armed the throw camera, and only P1 had its KH11 camera sets
	var tc: ThrowCamera = w.cameras.throw_cam
	var bm := w.bout.m
	for s in 2:
		var f: int = w.rigs[s].fm.f
		var sets := Marshalls.base64_to_raw(str(w.rigs[s].kh11.get("cameras", "")))
		check(not sets.is_empty() and bm.u32(f + ThrowCamera.F_CAMERAS) == BoutCameras.CAMERA_SETS_AT[s]
				and bm.u32(BoutCameras.CAMERA_SETS_AT[s]) == sets.decode_u32(0), "P%d's camera sets at +0x3ddc" % (s + 1))
		var fx: Array = w.rigs[s].fm.effects
		w.rigs[s].fm.effects = [[f, ThrowCamera.COMMAND, PackedInt32Array([ThrowCamera.COMMAND, 0, 0x8001, 0])]]
		var other: Array = w.rigs[1 - s].fm.effects
		w.rigs[1 - s].fm.effects = []
		bm.w32(tc.slot_object(ThrowCamera.THROW_SLOT) + 0x338, 0)
		w.cameras.throw_commands()
		check(bm.u32(tc.slot_object(ThrowCamera.THROW_SLOT) + 0x338) == f, "P%d's command 47 arms the throw camera for it" % (s + 1))
		w.rigs[s].fm.effects = fx
		w.rigs[1 - s].fm.effects = other
	_camera_order(w)
	# Regression: without the world step (--push=off) the round never runs, so a load started there held the LOADING screen for
	# good; the bout starts in the stage intro instead, and with the world step it loads.
	w.hitbones_on = false
	w._start_battle()
	check(not w.bout.round.loading() and w.bout.round.phase() == 6, "--push=off: no load, the stage intro")
	w.hitbones_on = true
	w._start_battle()
	check(w.bout.round.loading() and w.loading.loading_screen.visible, "with the world step: the load behind its screen")
	# Regression: a drawn frame slower than the game stepped the stage, the springs and the lights every FRAME of its time (12
	# for 0.2 s) behind the VM's MAX_TICKS ticks; now once a tick.
	var vm0 := w.vm_frames
	var stage0 := w.track_frame
	w._process(0.2)
	check(w.vm_frames - vm0 == BoutViewer.MAX_TICKS and w.track_frame - stage0 == w.vm_frames - vm0,
			"a 0.2 s frame: %d VM ticks, %d stage steps" % [w.vm_frames - vm0, w.track_frame - stage0])
	# the fighter's light constants go to its shaders once a drawn frame, from the frame's last step (_light_frame `present`)
	check(w.rig.light != null and w.lights != null, "the bout's fighter is lit")
	if w.rig.light and w.lights:
		var ch := w.side + 1
		var off := 0
		for lit in w.rig.light.mats:
			var k := FighterLight.constants(lit.op, w.lights.block(ch), FighterLight.brightness(w.lights.ev, ch))
			for p in k:
				off += int((lit.sm as ShaderMaterial).get_shader_parameter(p) != k[p])
		check(off == 0 and not w.rig.light.mats.is_empty(), "the shaders hold the last step's light constants (%d off)" % off)
	BoutHarness.stop_sounds(w)                            # the entrance's sounds still on: a playback at the quit leaks
	w.queue_free()
	BoutViewer.next_bout = BoutHarness.flow_bout(st, GameFlow.MODE_ATTRACT, 1, [false, false])
	var a: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(a)
	a.set_process(false)
	check(a.bout.round.loading() and a.bout.round.phase() == 0, "an attract bout starts with its load")
	var k := 0
	while a.bout.round.loading() and k < 400:
		a._vm_tick()
		k += 1
	check(not a.bout.round.loading() and a.bout.round.phase() == 1, "the attract's load goes on to phase 1 (load_attract1.json)")
	a._vm_tick()
	var lives := a.bout.sides.map(func(sd): return a.bout.m.f32(sd.f + AttractDirector.MAX_LIFE))
	check(lives == [AttractDirector.INFINITE_LIFE, AttractDirector.INFINITE_LIFE],
			"regression: phase 1's frame 0 gives the demo its infinite life (it started in the fight and never had it: %s)" % [lives])
	var sm := a.bout.m
	var showcase := CameraDirector.slot(CameraDirector.SHOWCASE_VIEW)
	check(a.cameras.start_cam == BoutCameras.SHOWCASE_CAM and a.cameras.showcase_phase == 1 and a.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0
			and a.cameras.throw_cam.weight(0) == 0.0 and sm.s32(showcase + 0x2c) == 5,
			"the attract's phase 1: the director's mode 7, the showcase alone on its arena sweep (request 5; it kept the bout's cameras)")
	check(a.bout.director.bands and a.battle_hud != null and a.battle_hud.bands == AttractDirector.BANDS, "the attract's phase 1: its bands")
	k = 0
	while a.bout.round.phase() == 1 and k < 400:
		a._vm_tick()
		k += 1
	check(a.bout.vm.gs32(RoundFlow.G_PHASE_TIME) == -1 and sm.s32(showcase) == RoundFlow.INTRO_SPECIAL and sm.s32(showcase + 0x2c) == 5,
			"the tick before phase 2's hand-over frame: the sweep still runs, 155 frames on (camera_director2.json: counter 156 in that frame, sub-mode 5)")
	a._vm_tick()
	check(a.bout.round.phase() == 2 and a.bout.vm.gs32(RoundFlow.G_PHASE_TIME) == 0 and a.cameras.showcase_phase == 2
			and sm.s32(showcase + 0x2c) == 0 and sm.s32(showcase) == 1 and a.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0
			and not a.bout.director.bands and a.battle_hud.bands.is_empty(),
			"the attract's phase 2 frame 0: mode 7 again, the free shot (request -1), no bands (%d %d %d %d %d %f %s %s)" % [
			a.bout.round.phase(), a.bout.vm.gs32(RoundFlow.G_PHASE_TIME), a.cameras.showcase_phase, sm.s32(showcase + 0x2c), sm.s32(showcase),
			a.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW), a.bout.director.bands, a.battle_hud.bands])
	for i in 30:
		a._vm_tick()
	check(a.cameras.start_cam == BoutCameras.SHOWCASE_CAM and a.cameras.throw_cam.weight(ThrowCamera.ORBIT_VIEW) == 1.0, "the showcase keeps the fight")
	BoutHarness.stop_sounds(a)
	a.queue_free()
	BoutViewer.next_bout = null


## The BGM of a game's bout (Bgm, docs/05 5.1 "The battle's BGM"): the jingle at the load's frame 0 (level 0.63), the stage 6's track
## bgm.afs 18 at the load's end with phase 6's level 0.56; with the files (convert.py --audio: SC3_AUDIO_DIR) the player plays them
## at Bgm.out_vol, without them none starts and the stream ends at once (its error status: not busy).
## Regression: the springs' reset request (fighter +0x22a0: the round starts, the K.O. replay's, the ending's cuts) had no
## reader; the viewer's spring frame now takes it for both fighters (FighterMotion.take_spring_reset) and settles their springs
## (10 passes), as the 2nd task does; the next frame runs one pass again.
func _spring_reset_checks(w: BoutViewer) -> void:
	if w.rig.swing == null or w.rigs.size() < 2:
		print("spring reset checks skipped (no springs)")
		return
	var m: EeMem = w.bout.m
	for f in [MotionVM.P1, MotionVM.P2]:
		m.w32(f + FighterMotion.F_SPRING_RESET, 1)
	var before: int = w.swing_resets
	w._swing_frame()
	check(m.s32(MotionVM.P1 + FighterMotion.F_SPRING_RESET) == 0 and m.s32(MotionVM.P2 + FighterMotion.F_SPRING_RESET) == 0,
			"the spring frame takes both fighters' reset requests")
	check(w.swing_resets == before + 1, "and settles P1's springs once (%d)" % (w.swing_resets - before))
	w._swing_frame()
	check(w.swing_resets == before + 1, "no request: no settle on the next frame")
	_mech_pass_checks(w)
	_spring_toggle_checks(w)


class CountedMech extends WeaponMech:
	var passes := 0

	func update(_f: int, _skeleton: Skeleton3D, _place: Transform3D, _opp: Vector3, _camera := Vector3.ZERO) -> void:
		passes += 1


## The mechanisms run in every pass of the springs: 10 in the tick of a reset request, once in any other and under the K.O.
## replay (regression: once in the reset's tick too, and none under the replay); the weapon's scale of a 2ND task shows from the
## next pose on (regression: a frame early).
func _mech_pass_checks(w: BoutViewer) -> void:
	var r: FighterRig = w.rigs[0]
	var kept := r.mech
	var m: EeMem = w.bout.m
	var mech := CountedMech.new(r.fm.vm, r.skeleton, [])
	r.mech = mech
	var runs := []
	for step in [[1, false], [1, false], [0, false], [0, true]]:      # the request, the same one before the springs took it, none, frozen
		m.w32(r.fm.f + FighterMotion.F_SPRING_RESET, step[0])
		mech.passes = 0
		r.after_world(Vector3.ZERO, step[1])
		runs.append(mech.passes)
	check(runs == [SwingSystem.SETTLE_PASSES, 1, 1, 1], "the mechanisms' passes by tick %s" % [runs])
	r.mech = kept
	var b := r.skeleton.find_bone("buki_1")
	var scale: Array = r.fm.weapon_scales()
	if b < 0 or scale.is_empty():
		print("weapon scale check skipped (no weapon)")
		return
	var shown := r.skeleton.get_bone_pose_scale(b)
	var at := r.fm.f + FighterMotion.F_WEAPON_SCALES
	var word := m.f32(at)
	m.wf(at, word * 2.0)
	r.after_world(Vector3.ZERO)
	check(r.skeleton.get_bone_pose_scale(b) == shown, "a new weapon scale waits for the next pose")
	r._scale_weapon()
	check(r.skeleton.get_bone_pose_scale(b).is_equal_approx(shown * Vector3(2.0, 1.0, 1.0)), "which shows it (%s, before %s)" % [
			r.skeleton.get_bone_pose_scale(b), shown])
	m.wf(at, word)
	r._scale_weapon()


## Regression: key F turned both fighters' springs off, but turning them on again settled only the command line's fighter's, so
## the other's went on from the velocities it had before (BoutViewer.toggle_springs).
func _spring_toggle_checks(w: BoutViewer) -> void:
	var other: FighterRig = w.rigs[1 - w.side]
	if other.swing == null or other.swing.springs.is_empty():
		print("spring toggle checks skipped (no springs on the other fighter)")
		return
	var stale := Vector3(50, 0, 0)
	for s in other.swing.springs:
		s.V = stale
	w.toggle_springs()
	w.toggle_springs()
	var kept := other.swing.springs.filter(func(s) -> bool: return not s.chain and s.V == stale).size()
	check(w.swing_on and kept == 0, "F off and on settles the other fighter's springs too (%d kept the old velocity)" % kept)


## The weapons' glare in the bout (BoutViewer._glare_frame, WeaponGlare.switch_on; model.md 5.10): built for both sides when the
## weapon has glare records, one step per game tick, its parts switched by the fighter's weapon word +0x2338 (regression: the
## bout ran no glare, the game does, PCSX2x6 probe 2026-11-27).
func _glare_checks(w: BoutViewer) -> void:
	if w.glares.size() != 2 or w.glares[0] == null:
		print("glare checks skipped (no glare records on %s)" % w.fighter_path)
		return
	var g: WeaponGlare = w.glares[0]
	var m: EeMem = w.bout.m
	var shown := m.s32(MotionVM.P1 + WeaponGlare.F_WEAPON_SHOWN)   # given back at the end: the viewer draws the weapon by it
	w.glare_ticks = 0
	w._vm_tick()
	check(w.glare_ticks == 1, "a game tick counts one glare step (%d)" % w.glare_ticks)
	m.w32(MotionVM.P1 + WeaponGlare.F_WEAPON_SHOWN, 1)    # after the tick: the round's phases write the word too
	w._glare_frame()
	check(w.glare_ticks == 0, "the frame takes the ticks")
	check(g.parts.all(func(p: WeaponGlare.Part) -> bool: return p.strip_on), "the weapon drawn: every part on (FUN_002954c0)")
	m.w32(MotionVM.P1 + WeaponGlare.F_WEAPON_SHOWN, 0)
	w.glare_ticks = 1
	w._glare_frame()
	check(g.parts.all(func(p: WeaponGlare.Part) -> bool: return not p.strip_on), "+0x2338 = 0: every part off (FUN_00295528)")
	m.w32(MotionVM.P1 + WeaponGlare.F_WEAPON_SHOWN, 1)
	# FUN_001e1c20 inside a tick (Round.show, the K.O. replay): the request belongs to that tick and turns the parts on before
	# its step, so the parts WPNMDL left off run in that frame (regression: they waited a frame for WPNMDL)
	var strips := g.parts.filter(func(p: WeaponGlare.Part) -> bool: return p.kind == WeaponGlare.STRIP and p.started)
	for asked in [false, true]:
		g.immediate(false)
		w.glare_ticks = 0
		w.glare_requests = []
		w._vm_tick()
		if asked:
			w.bout.vm.glare_switch[MotionVM.P1] = true
		w._glare_collect()
		check(w.glare_requests.size() == 1 and w.bout.vm.glare_switch.is_empty()
				and (w.glare_requests[0] as Dictionary).has(MotionVM.P1) == asked, "the tick's FUN_001e1c20 request kept for it")
		var before := strips.map(func(p: WeaponGlare.Part) -> int: return p.counter)
		w._glare_frame()
		var ran := range(strips.size()).all(func(i: int) -> bool: return (strips[i] as WeaponGlare.Part).counter == before[i] + 1)
		var stood := range(strips.size()).all(func(i: int) -> bool: return (strips[i] as WeaponGlare.Part).counter == before[i])
		check(strips.is_empty() or (ran if asked else stood), "%s the request the strips %s in that frame"
				% ["with" if asked else "without", "run" if asked else "stand"])
		check(w.glare_requests.is_empty(), "the frame takes the requests")
	m.w32(MotionVM.P1 + WeaponGlare.F_WEAPON_SHOWN, shown)
	# The model tasks' shadow word (FUN_001e1878): 1 in a running bout even for a hidden fighter, 0 in a load and without a model.
	# Regression: FUN_001e1c20's 0 stayed, and the shadow of the fighter still drawn took the wrong channel's tone
	var fi := w.rigs[0].fm.f
	var drawn := m.s32(fi + RoundFlow.F_SHOWN) != 0
	w.bout.round.show(fi, false)
	w._show_drawn(w.rigs[0].node, fi)
	check(not FighterRig.body_drawn(w.rigs[0].node) and m.s32(fi + RoundFlow.F_SHOWN_3) == 1, "hidden, its shadow word 1")
	for e: Array in [[0, 1], [1, 1], [2, 0], [4, 0], [5, 1]]:
		RoundFlow.model_word(m, fi, int(e[0]))
		check(m.s32(fi + RoundFlow.F_SHOWN_3) == int(e[1]), "profile %d: the shadow word %d" % [e[0], m.s32(fi + RoundFlow.F_SHOWN_3)])
	m.w32(fi + BattleLoad.F_LOADED, 0)
	RoundFlow.model_word(m, fi, 1)
	check(m.s32(fi + RoundFlow.F_SHOWN_3) == 0, "no model: 0")
	m.w32(fi + BattleLoad.F_LOADED, 1)
	w.bout.round.show(fi, drawn, shown)
	w._show_drawn(w.rigs[0].node, fi)


## The joints that turn draws of a fighter's model (extras.sc3_spin: Yoshimitsu's gears, docs/formats/model.md 3.2): each drawn
## frame the angle steps by speed x dt first and the joint stands rotated about y by it, and a K.O. replay's recorded poses leave
## them running.  Regression: the gears were rigid on their bones.
func _spins(w: BoutViewer) -> void:
	var r := FighterRig.new()
	r.node = Node3D.new()
	r.skeleton = Skeleton3D.new()
	r.node.add_child(r.skeleton)
	w.add_child(r.node)
	for n in ["mune2", "mune2_spin3"]:
		r.skeleton.add_bone(n)
	r.skeleton.set_bone_parent(1, 0)
	r.spins = FighterRig.spins_of({sc3_spin = [{bone = "mune2_spin3", speed = -0.4, angle = 0.0}]}, r.skeleton)
	var pose := r.capture()
	for i in 3:
		r.step_model(BoutViewer.FRAME)
	var want := Quaternion(Vector3.UP, -0.4 * 3.0 * BoutViewer.FRAME * TAU)
	check(r.skeleton.get_bone_pose_rotation(1).is_equal_approx(want) and r.skeleton.get_bone_pose_rotation(0).is_equal_approx(
			Quaternion.IDENTITY), "three frames of -0.4 turns a second (%s, want %s)" % [r.skeleton.get_bone_pose_rotation(1), want])
	r.replay(pose, pose, 0.0)
	check(r.skeleton.get_bone_pose_rotation(1).is_equal_approx(want), "the replay's pose leaves the gear at its angle")
	var turned := Quaternion(Vector3.UP, 0.5)              # slot 87 (engine bone 85) is the last one recorded
	for b in 2:
		r.skeleton.set_bone_pose_rotation(b, turned)
	for last in [[84, true], [85, false]]:
		var index := []
		index.resize(last[0])
		index.append_array(["mune2", "mune2_spin3"])
		r.skeleton.set_bone_pose_rotation(1, turned)
		var live := FighterRig.live_bones(r.skeleton, index)
		FighterRig.replay_pose(r.node, r.skeleton, pose, pose, 0.0, live)
		check(live.has(1) != last[1] and not live.has(0) and r.skeleton.get_bone_pose_rotation(1).is_equal_approx(
				Quaternion.IDENTITY if last[1] else turned), "engine bone %d %s the record" % [last[0] + 1, "from" if last[1] else "not from"])
	r.node.free()


## The fighter's light channel point (FUN_00115d70 -> FUN_00147cc0): the body draw adds matrix slot 1 (the hips' height), the
## weapon draw slot 0x17 (buki_1) [C PCSX2x6 probe, 2026-11-27: the evaluator's sums +0x610 / +0x620 equal those two slots of
## each fighter's current matrix array]; the rigs' light points are those two.
func _light_point_checks(w: BoutViewer) -> void:
	# regression: the viewer's own light points asked for a skeleton first, FighterRig.light_points did not (a glb without one)
	_spins(w)
	var bare := FighterRig.new()
	bare.node = Node3D.new()
	w.add_child(bare.node)
	bare.node.position = Vector3(1, 2, 3)
	check(bare.light_points() == [bare.node.global_position + Vector3(0, 1, 0)], "a rig without a skeleton: one light point over its node")
	bare.node.free()
	var r := w.rig
	if r.skeleton == null or r.skeleton.find_bone("buki_1") < 0:
		print("light point checks skipped (no weapon bone)")
		return
	var pts := r.light_points()
	check(pts.size() == 2, "two light points: the body and the weapon (%d)" % pts.size())
	if pts.size() == 2:
		check((pts[0] as Vector3).is_equal_approx(r.slot_world(1).origin), "the body's point is slot 1's (%s vs %s)"
				% [pts[0], r.slot_world(1).origin])
		check((pts[1] as Vector3).is_equal_approx(r.slot_world(FighterFx.WEAPON_FIRST).origin), "the weapon's point is slot 0x17's")


## The animals' smokes (StageAnim.smokes) go to FighterFx with the surface under them and the list is cleared.
func _stage_smoke_checks(w: BoutViewer) -> void:
	var fx: FighterFx = w.fxs[0]
	if fx == null or w.fx_off or w.stage_anim == null:
		print("stage smoke checks skipped (no effects)")
		return
	var before: int = w.stage_smokes
	var live: int = fx.smoke.size()
	var p: Vector3 = w._fighter_point()
	w.stage_anim.smokes.append({s = StageAnim.FLOCK_OUT_DUST, life = StageAnim.FLOCK_DUST_LIFE, p = p, v = Vector3(0.01, 0, 0),
			colour = StageAnim.FLOCK_OUT_COLOUR})
	w._stage_smokes()
	check(w.stage_anim.smokes.is_empty() and w.stage_smokes == before + 1, "the viewer hands the animals' smokes to FighterFx")
	var k := int(w._ground(p.x, p.z).y)
	var kk := k if k >= 0 and k < StageFx.SMOKE_CLASSES else FighterFx.SURF_WOOD
	if not (fx.textures.get(kk, []) as Array).is_empty() and live < FighterFx.SMOKE_MAX:
		var sm: Dictionary = fx.smoke[-1]
		check(fx.smoke.size() == live + 1 and is_equal_approx(sm.alpha, StageAnim.FLOCK_OUT_COLOUR.a),
				"a smoke of the floor's class %d made" % kk)


func _bgm_checks(w: BoutViewer, jingle: Array) -> void:
	var bgm := w.bout.round.bgm
	var dir := w.audio.sound.audio_dir if w.audio.sound else ""
	check(jingle.slice(0, 2) == [Bgm.JINGLE_FILE, EeMem.f(BattleLoad.JINGLE_LEVEL)], "the load's frame 0: the jingle at 0.63 (%s)" % [jingle])
	check(bgm.file == 18 and bgm.track == 18 and bgm.volume == EeMem.f(RoundFlow.BGM_STAGE_INTRO),
			"the load's end: stage 6's track 18 at phase 6's 0.56 (%d, %s)" % [bgm.file, bgm.volume])
	if dir != "" and FileAccess.file_exists(dir + BgmPlayer.JINGLE_WAV):
		check(jingle[2], "the jingle's file plays")
	if dir != "" and FileAccess.file_exists(dir + "bgm_018.wav"):
		# the track starts at the load's end: its player is on exactly when the stream's status is PLAYING (after the preparing frames)
		check(w.audio.bgm_player and w.audio.bgm_player.playing == (bgm.status == Bgm.PLAYING) and bgm.busy()
				and (w.audio.bgm_player.stream as AudioStreamWAV).loop_mode != 0 and is_equal_approx(w.audio.bgm_player.volume_db, bgm.out_vol() / 10.0),
				"bgm_018.wav plays looped at %.1f dB" % (bgm.out_vol() / 10.0))
	else:
		check(not bgm.busy() and (w.audio.bgm_player == null or not w.audio.bgm_player.playing), "no bgm_018.wav: silent, the stream ended")
		print("BGM player check without files (set SC3_AUDIO_DIR to convert.py --audio's audio/)")
	# Regression: without the sound (--sound=off, no converted banks) a start stayed busy for good, so the load's stream case
	# waited for the counter's 0x13e; it ends at once, as a missing file.
	var keep := w.audio.sound
	w.audio.sound = null
	if w.audio.bgm_player:                                      # the player takes `enabled` at its creation: a new one, without the sound
		w.audio.bgm_player.stop()
		w.audio.bgm_player.free()
		w.audio.bgm_player = null
	bgm.play(BattleLoad.STREAM)
	w.audio.bgm_sync()
	check(bgm.file == BattleLoad.STREAM and not bgm.busy() and (w.audio.bgm_player == null or not w.audio.bgm_player.playing),
			"without the sound: a started stream ends at once, nothing plays")
	w.audio.sound = keep


## The K.O. replay in a versus bout (docs/06 2 "The K.O. replay"): the fighters replay their recorded poses (FighterRig.capture_pose
## / replay_pose through KoReplay's host hooks), views 5 and 1 drive the camera (ThrowCamera.replay_start ..), "REPLAY" blinks,
## and phase 5 gives the bout's cameras back.
func _replay_checks() -> void:
	var vs := BoutHarness.flow_bout("res://assets/stage_0102.glb", GameFlow.MODE_VERSUS, 0, [true, true])
	vs.incumbent = 0
	BoutViewer.next_bout = vs
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	var r := w.bout.round
	var m := w.bout.m
	check(w.bout.vm.gs32(MotionVM.G_INCUMBENT) == MotionVM.P1, "a versus bout's incumbent from the handoff (P1 holds the cabinet)")
	var voice := []                                       # the battle load first: the incumbent's opponent's (P2's) entry 1
	for k in 200:
		if not r.loading():
			break
		w._vm_tick()
		if r.own_sound.x >= 0:
			voice.append([k, r.own_sound])
	check(voice == [[BattleLoad.VOICE_AT, Vector2i(r.own_slot(1), BattleLoad.VOICE_ENTRY)]],
			"versus: the load voices the incumbent's opponent (%s)" % [voice])
	w.audio.room.silence()                                   # its line ends here (both sides share the sample)
	r.set_phase(1)
	for k in RoundFlow.INTRO + 40:
		w.p2_pad = FighterMotion.PAD_FORWARD if k % 40 < 20 else FighterMotion.PAD_BACK   # P2 moves: a pose to replay
		w._vm_tick()
		if k == RoundFlow.INTRO + 20:                         # an effect command of P2 into the replay's stream
			r.replay.mirror(MotionVM.P2, PackedInt32Array([CommandFx.STAR, 1, 30]))
	w.p2_pad = 0
	m.w32(MotionVM.P2 + RoundFlow.RESULT, 1)
	m.wf(MotionVM.P2 + RoundFlow.LIFE, 0.0)
	_source_checks(w)
	m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), 1)           # the match's last replay: the narrator task runs
	var n := 0
	while r.phase() != 4 and n < 400:
		w._vm_tick()
		n += 1
	check(r.phase() == 4, "a versus K.O. replays (phase %d)" % r.phase())
	var voiced := []                                       # the narrator task's second sound asked: [phase time, slot, tick]
	var heard := -1                                        # the first tick a pool voice holds the winner's (P1's) own-bank entry
	var own: AudioStream = w.audio.sound.char_request(0, RoundFlow.REPLAY_VOICE_ENTRY).get("stream") if w.audio.sound else null
	var talking := false                                   # SC3_AUDIO_DIR: the narrator's line plays on its own channel
	var eyes := []
	var texts := 0
	var p2_x := []
	var star: FxStar = null                                # the stream's command 5000
	var orders := 0                                        # ticks whose still view has the bout camera's order of the fighters
	var live := _live_checks(w)
	var stepped: int = w.bout.world.feet.frame
	n = 0
	while r.phase() == 4 and n < 1000:
		if n == 10 and w.audio.narrator_busy():
			talking = true
			w.audio.room.stop_stream(BoutSound.NARRATOR)                       # its line ends here (this loop runs no audio frames)
		w._vm_tick()
		_live_step(w, live)
		if n % 20 == 0:
			eyes.append(CameraBlend.transform(m, BoutCameras.DIRECTOR_AT).origin)
			p2_x.append(w.rigs[1].node.global_position.x)
		texts += int(w.battle_hud.replay_text)
		var stars: Array = w.command_fx.groups[0].filter(func(t: FxTask) -> bool: return t is FxStar)
		if star == null and not stars.is_empty():
			star = stars[0]
			check(star.at.is_equal_approx(w.rigs[1].slot_world(1).origin),
					"a replayed command reads its frame's own matrices (%s, %s)" % [star.at, w.rigs[1].slot_world(1).origin])
		if r.own_sound.x >= 0:
			voiced.append([m.s32(MotionVM.g(RoundFlow.G_PHASE_TIME)), r.own_sound.x, n, r.own_sound.y])
		if heard < 0 and own and not w.audio.room.sounding(own).is_empty():
			heard = n
		if n == 5:
			check(w.cameras.replay_cam and w.cameras.throw_cam.d.view(ThrowCamera.REPLAY_VIEW) != 0, "views 5 and 1 drive the replay")
		var still := w.cameras.throw_cam.d.view(ThrowCamera.STILL_VIEW)
		if still != 0:
			orders += 1 if m.u32(still + 0x2e8) == m.u32(w.cameras.throw_cam.d.view(0) + 0x2e8) and m.u32(still + 0x2e8) != 0 else -1000
		n += 1
	check(orders > 50, "the still view keeps the bout camera's left and right fighter (%d)" % orders)
	check(live.size() == 2, "both fighters have springs")
	check(w.bout.world.feet.frame - stepped == n, "the feet step in every frame of the replay (%d of %d)" % [w.bout.world.feet.frame - stepped, n])
	for k in live:
		check(live[k][0] > 0.0005, "P%d's springs run under the K.O. replay (%.5f m)" % [k + 1, live[k][0]])
	check(r.phase() == 5 and not w.cameras.replay_cam and w.cameras.throw_cam.d.view(ThrowCamera.REPLAY_VIEW) == 0, "phase 5: the bout's cameras back")
	if own:                                                # regression: the check ran on the tick of the request, before the viewer
		check(voiced.size() == 1 and voiced[0][1] == 0 and voiced[0][3] == RoundFlow.REPLAY_VOICE_ENTRY and heard == voiced[0][2] + VoiceMix.COPY_BUSY
				and (not talking or voiced[0][2] >= 10),
				"the replay's second sound: asked once for the winner's (P1) slot after the narrator's line, heard once its sample is in the SPU2 (%s, heard %d)" % [voiced, heard])
	var result: AudioStream = w.audio.sound.char_request(0, RoundFlow.RESULT_VOICE_ENTRY).get("stream") if w.audio.sound else null
	if result:                                             # phase 5's result task in a versus bout (DAT_00419d13 set): the
		var asked := []                                    # winner's entry 0 at its frame 0, after the replay's sound stop,
		var played := -1                                   # heard COPY_BUSY frames on
		for k in 3 + VoiceMix.COPY_BUSY:
			w._vm_tick()
			if r.own_sound.x >= 0:
				asked.append([m.s32(MotionVM.g(RoundFlow.G_PHASE_TIME)), r.own_sound])
			if played < 0 and not w.audio.room.sounding(result).is_empty():
				played = k
		check(asked == [[0, Vector2i(0, RoundFlow.RESULT_VOICE_ENTRY)]] and played == VoiceMix.COPY_BUSY,
				"phase 5: the winner's (P1) entry 0 asked at frame 0 and heard once its sample is in the SPU2 (%s, played %d)" % [asked, played])
	check(star != null, "the K.O. replay runs the stream's effect commands again")
	check(texts > 0 and texts < n, "REPLAY blinks (%d of %d)" % [texts, n])
	var spread := 0.0
	for e in eyes:
		spread = maxf(spread, (e as Vector3).distance_to(eyes[0]))
	check(spread > 0.05 and eyes.all(func(e: Vector3) -> bool: return e.is_finite()), "the replay camera moves (%.3f m)" % spread)
	var walk := 0.0
	for x in p2_x:
		walk = maxf(walk, absf(float(x) - float(p2_x[0])))
	check(walk > 0.05, "P2 walks again in the replay (%.3f m)" % walk)
	_narrator_channel_checks(w)
	_stream_level_checks(w)
	_voice_centre_checks(w)
	_gate_checks(w)
	_replay_stop_checks(w)
	w.queue_free()
	BoutViewer.next_bout = null


## The springs under the K.O. replay: side -> [the largest move of a particle in one tick, each spring's particle].
func _live_checks(w: BoutViewer) -> Dictionary:
	var out := {}
	for k in 2:
		var r: FighterRig = w.rigs[k]
		if r.swing == null:
			continue
		out[k] = [0.0, {}]
		var bones := FighterRig.live_bones(r.skeleton, r.extras.get("sc3_bone_index", []))
		check(r.swing.springs.all(func(s) -> bool: return not r.swing_bones.has(s.bone) or bones.has(r.swing_bones[s.bone])),
				"every spring of P%d is left out of the recorded pose" % [k + 1])
		check(["koshi", "te_r", "atama", "buki_1"].all(func(nm: String) -> bool: return not bones.has(r.skeleton.find_bone(nm))),
				"the body and the weapon come from the record")
	return out


func _live_step(w: BoutViewer, live: Dictionary) -> void:
	w._swing_frame()
	for k in live:
		var r: FighterRig = w.rigs[k]
		for s in r.swing.springs:
			if live[k][1].has(s.bone):
				live[k][0] = maxf(live[k][0], s.P.distance_to(live[k][1][s.bone]))
			live[k][1][s.bone] = s.P


## What a drawn frame of several ticks shows is what its last tick left (frame_steps: the picture's work on the last step only).
## Regressions guarded: the helper bones posed once a tick by the world slots' pass from the final pose (not by the pose before
## it as well; flushed when that pass does not run), the stage's nodes and effects drawn from the last step, the shadow pass fed
## on the last step alone.
func _present_checks() -> void:
	var vs := BoutHarness.flow_bout("res://assets/stage_0102.glb", GameFlow.MODE_VERSUS, 0, [true, true])
	vs.incumbent = 0
	BoutViewer.next_bout = vs
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	for k in 200:
		if not w.bout.round.loading():
			break
		w._vm_tick()
	w.bout.round.set_phase(1)
	for k in RoundFlow.INTRO + 40:
		w.p2_pad = FighterMotion.PAD_FORWARD if k % 40 < 20 else FighterMotion.PAD_BACK
		w._vm_tick()
	var vm0 := w.vm_frames
	w._process(FRAME * BoutViewer.MAX_TICKS)
	check(w.vm_frames - vm0 == BoutViewer.MAX_TICKS, "the frame ran %d ticks" % (w.vm_frames - vm0))
	# the stage's occluders keep both fighters' body points in view (regression: one point, a metre over the command line's fighter)
	var bodies := [MotionVM.P1, MotionVM.P2].map(func(f: int) -> Vector3: return w.bout.m.v3(f + 0x4450))
	check(w.stage_anim.targets == bodies and bodies[0] != bodies[1], "the occluders' targets %s: both fighters' body points %s" % [w.stage_anim.targets, bodies])
	# the helper bones: none left due, and posing them again from the last pose changes nothing
	var none_due := func() -> bool: return w.rigs.size() == 2 and w.rigs.all(func(r: FighterRig) -> bool: return not r.helpers_due)
	check(none_due.call(), "the frame's last pose has its helper bones")
	var poses := func() -> Array:
		var out := []
		for r in w.rigs:
			for i in r.skeleton.get_bone_count():
				out.append(r.skeleton.get_bone_pose(i))
		return out
	var drawn: Array = poses.call()
	for r in w.rigs:
		r.helper_frame()
	check(poses.call() == drawn, "the helper bones posed again from the last pose: unchanged")
	w.hitbones_on = false                                # no world step's slots pass (as under the K.O. replay's freeze)
	w._process(FRAME * BoutViewer.MAX_TICKS)
	check(none_due.call(), "without the world slots' pass the frame flushes the helper bones itself")
	w.hitbones_on = true
	# the stage's nodes stand where the last step put them; a step that is not the frame's last leaves them
	var sa := w.stage_anim
	var nodes := func() -> Array:
		var out := []
		for i in sa.nodes.size():
			var mi: GeometryInstance3D = sa.nodes[i].mesh
			if mi != null and sa.nodes[i].skin == null:
				out.append([i, mi.transform, mi.visible, mi.transparency])
		return out
	var placed: Array = nodes.call()
	var off := placed.filter(func(e: Array) -> bool: return e[1] != sa.node_transform(e[0]) or e[2] != sa.node_drawn(e[0]))
	check(not placed.is_empty() and off.is_empty(), "the stage's %d nodes as the last step left them (%d off)" % [placed.size(), off.size()])
	w._stage_frame(FRAME, false)
	var moved := placed.filter(func(e: Array) -> bool: return e[1] != sa.node_transform(e[0]))
	check(nodes.call() == placed, "a step that is not the frame's last leaves the nodes (%d moved in the model)" % moved.size())
	check(not moved.is_empty(), "0102's ships move on every step")
	w._stage_frame(FRAME, true)
	off = nodes.call().filter(func(e: Array) -> bool: return e[1] != sa.node_transform(e[0]) or e[2] != sa.node_drawn(e[0]))
	check(off.is_empty(), "the frame's last step places them (%d off)" % off.size())
	# the shadow pass: fed on the frame's last step only
	var sp := w.shadow_pass
	ShadowPass.globals[&"sdw_count"] = -1                # a count no pass writes
	sp.visible = false
	w._shadow_frame(false)
	check(int(ShadowPass.globals[&"sdw_count"]) == -1 and not sp.visible,
			"a step that is not the frame's last leaves the shadow pass")
	w._shadow_frame(true)
	check(int(ShadowPass.globals[&"sdw_count"]) > 0 and sp.visible,
			"the frame's last step feeds it (%d volumes, shown %s)" % [ShadowPass.globals[&"sdw_count"], sp.visible])
	_whole_shadow_checks(w)
	BoutHarness.stop_sounds(w)
	w.queue_free()


## The shadows stay whole under a camera close to a fighter, where the arcade's rules drop volumes (`arcade_shadows`).  Regression:
## a low, near camera broke the shadow of the leg before it off at the foot.
func _whole_shadow_checks(w: BoutViewer) -> void:
	var count := func(arcade: bool) -> int:
		w.arcade_shadows = arcade
		w._shadow_frame(true)
		return int(ShadowPass.globals[&"sdw_count"])
	var body: Vector3 = w.bout.m.v3(MotionVM.P1 + 0x4450)
	var cam := w.camera.global_transform
	w.camera.look_at_from_position(body + Vector3(0, 0, 30.0), body)
	var far: Array = [count.call(false), count.call(true)]
	w.camera.look_at_from_position(body + Vector3(0, 0, 0.7), body)
	var near: Array = [count.call(false), count.call(true)]
	check(far[0] == far[1] and near[0] == far[0] and near[1] < near[0],
			"volumes whole / as the arcade's: from 30 m %s, from 0.7 m %s" % [far, near])
	w.arcade_shadows = false
	w.camera.global_transform = cam


## The K.O. replay's end (RoundFlow.stop_system, stop_sides; regression: the viewer stopped only the SE pool and the narrator's channel): the
## next tick also drops each side's running voice sequences and ends their lip-sync lines (FUN_0027cd98).
func _replay_stop_checks(w: BoutViewer) -> void:
	var sh := PackedByteArray()
	sh.resize(64)
	var lv := PackedByteArray()
	lv.resize(128)
	var desc := {"lines": [[[0, 60]]], "shapes": Marshalls.raw_to_base64(sh), "levels": Marshalls.raw_to_base64(lv)}
	var lips := []
	for r in w.rigs:
		var fm := r.fm
		var face: FaceCtl = fm.task_2nd.face if fm.task_2nd else null
		if face:
			face.lips = LipSync.new(desc)
			face.lips.start(0, 0, 1.0)
			lips.append(face.lips)
	var seqs := [VoiceSeq.new([[0, 1]], [[[30, 2, 0]]]), VoiceSeq.new([[0, 1]], [[[30, 2, 0]]])]
	w.audio.voices[0] = seqs[0]
	w.audio.voices[1] = seqs[1]
	for vs in seqs:
		vs.request(0, 0)
	w.bout.round.stop_sides()
	w.bout.round.stop_system()
	w._vm_tick()
	for k in VoiceMix.COPY_BUSY - 1:                          # its sample's way into the SPU2 (a dummy of 56 samples: one frame)
		w._vm_tick()
	var end: AudioStream = w.audio.sound.system_request(RoundFlow.REPLAY_END_SOUND).get("stream") if w.audio.sound else null
	if end:                                               # regression: FUN_0027ce18's 0x35 was not keyed on
		check(not w.audio.room.sounding(end).is_empty(),
				"FUN_0027c860 keys the system sound 0x35 on after its stop")
	check(seqs.all(func(vs: VoiceSeq) -> bool: return vs.slots.all(func(sl) -> bool: return sl.count == -1)),
			"the replay's end drops both sides' voice sequences")
	check(not lips.is_empty() and lips.all(func(ls: LipSync) -> bool: return ls.state != 2),
			"the replay's end ends both sides' lip-sync lines (%d channels)" % lips.size())
	# The fighter's reset (RoundFlow.fighter_reset, FUN_001e3d88's FUN_00278a68) drops that side's sequences alone and ends its
	# lip-sync lines (FUN_00283ea0); regression: a round's reset left the round before's queued lines running.
	for vs in seqs:
		vs.request(0, 0)
	for ls: LipSync in lips:
		ls.start(0, 0, 1.0)
	w.bout.round.fighter_reset(w.rigs[0].fm.f)
	check(seqs[0].slots.all(func(sl) -> bool: return sl.count == -1) and seqs[1].slots.any(func(sl) -> bool: return sl.count != -1),
			"P1's reset drops P1's voice sequences, not P2's")
	check(lips.size() < 1 or (lips[0] as LipSync).state != 2, "P1's reset ends P1's lip-sync line")



## The narrator's line plays on a channel of its own (regression: it took a voice of the SE pool, so a full pool or an SE stop
## cut it and freed RoundFlow.narrator_busy early, letting the replay's second sound start over the line).
func _narrator_channel_checks(w: BoutViewer) -> void:
	var line := AudioStreamWAV.new()
	line.format = AudioStreamWAV.FORMAT_16_BITS
	line.data = PackedByteArray()
	line.data.resize(2 * 48000)
	var other := line.duplicate() as AudioStreamWAV
	w.audio.play_stream(BoutSound.NARRATOR, {stream = line}, 0)
	for k in VoiceMix.VOICES + 1:
		w.audio.play_sound({stream = other})
	w.audio.play_sound({stop = -1})
	var p := w.audio.room.channel(BoutSound.NARRATOR)
	check(p.playing and p.stream == line and bool(w.bout.round.narrator_busy.call()), "the narrator's line outlives a full SE pool and an SE stop")
	p.stop()
	check(not bool(w.bout.round.narrator_busy.call()), "its end frees the narrator's channel")
	w.audio.room.mix().stop_groups([0])


## The voice.afs streams at the game's levels (FUN_00276d60 / FUN_00276b00 [B03], SoundBus.narrator_vol / line_vol).
## Regression: the narrator's line and the fighters' streamed lines played at 0 dB (a fighter's line louder still near the
## camera), some 9 dB above the game, so the round call's BATTLE n / FIGHT!! (the system bank on the bus 15) sounded quieter.
func _stream_level_checks(w: BoutViewer) -> void:
	var line := AudioStreamWAV.new()
	line.format = AudioStreamWAV.FORMAT_16_BITS
	line.data = PackedByteArray()
	line.data.resize(2 * 4800)
	var b := w.audio.buses()
	var p := w.audio.play_narrator({stream = line})
	var level := func(q: AudioStreamPlayer2D) -> float:     # dB, centred: VoiceRoom.STREAM_CENTRE of it on each side
		var g := VoiceRoom.gains_of(q)
		return linear_to_db(g.x / VoiceRoom.STREAM_CENTRE) if is_equal_approx(g.x, g.y) else INF
	check(p == w.audio.room.channel(BoutSound.NARRATOR) and absf(level.call(p) - b.narrator_vol() / 10.0) < 1e-4,
			"the narrator's line at %.1f dB (%.1f), centred" % [b.narrator_vol() / 10.0, level.call(p)])
	var system := linear_to_db(b.gain(SoundBus.SYSTEM))
	check(b.narrator_vol() / 10.0 < system and b.narrator_vol() / 10.0 > system - 1.5,
			"... about the system sounds' %.1f dB less 0.9 (BATTLE n / FIGHT!!)" % system)
	p.stop()
	var fm := w.rigs[0].fm
	var cid := fm.m.s16(fm.f + 0x2332) if fm.m.s16(fm.f + 0x2332) != 0 else fm.m.s16(fm.f + WeaponTable.F_LAYER_ID)
	if w.audio.sound and not w.audio.sound.stream_line(0x200e, 0, cid, 1 if w.audio.english else 0).is_empty():
		w.audio.voice_line(0x200e, 0, 0)                       # P1's entrance line 0 from voice.afs
		var q := w.audio.room.channel(BoutSound._line(0))
		# FUN_002772f0 [B03] gives the ADX stream no pan: centred (regression: at the fighter, panned)
		check(q.playing and absf(level.call(q) - b.line_vol(0) / 10.0) < 1e-4,
				"P1's streamed line at %.1f dB (%.1f), centred" % [b.line_vol(0) / 10.0, level.call(q)])
		w.audio.play_sound({stop = 0})
		check(not q.playing, "the side's stop ends it")
	else:
		print("streamed line level check skipped (no voice.afs lines: SC3_AUDIO_DIR)")

## A fighter's table line in the bout (FUN_0027bc90 [B03 0x27b6d8]: volume 1.0, the pan FUN_0027d3c8 of its place on the screen)
## plays by the fighter's x on the screen, not by the distance, at the voice's pitch; a rung-out fighter below the root y -2 in the
## fight says nothing (SoundSE.battle_line).
## Regression: the bout's lines played in 3D at the fighter, then centred.
func _voice_centre_checks(w: BoutViewer) -> void:
	var fm := w.rigs[0].fm
	var line := -1
	for id in [0x1008, 0x1007, 1, 0, 7, 8, 9]:
		if w.audio.sound and w.audio.sound.fighter_line(fm.m, fm.f, id, 0, 0).get("stream") != null:
			line = id
			break
	if line < 0:
		print("centred voice line check skipped (no voice bank for P1)")
		return
	var vm := w.bout.vm
	var keep := [vm.gs16(MotionVM.G_MODE), vm.gs32(MotionVM.G_PHASE), fm.m.s32(fm.f + SoundSE.F_RESULT), fm.m.f32(fm.f + SoundSE.F_ROOT_Y)]
	fm.m.w16(MotionVM.g(MotionVM.G_MODE), SoundSE.PROFILE_RUN)
	fm.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	fm.m.w32(fm.f + SoundSE.F_RESULT, 0)
	var want: AudioStream = w.audio.sound.fighter_line(fm.m, fm.f, line, 0, 0).stream
	w.audio.play_sound({stop = 0})
	w.audio.voice_line(line, 0, 0)
	for k in VoiceMix.COPY_BUSY + VoiceMix.COPY_LINE:        # a line of the second bank waits for its sample, and for the copy before
		if w.audio.room.sounding(want).is_empty():
			w.audio.room.mix().frame()
	var on := w.audio.room.sounding(want)
	check(on.size() == 1 and on[0].group == 5 and on[0].bus == 13 and absf(on[0].pitch / SoundSE.voice_pitch(fm.m, fm.f) - 1.0) < 1e-3
			and int(on[0].req.pan) == w.audio.fighter_pan(0) and VoiceRoom.gains_of(on[0].player).distance_to(on[0].gains(w.audio.buses()).abs()) < 1e-4,
			"P1's line 0x%x by its place on the screen (%d voices, pan %d)" % [line, on.size(), w.audio.fighter_pan(0)])
	var sides := [w.audio.fighter_pan(0), w.audio.fighter_pan(1)]
	var right := w.camera.global_transform.basis.x
	var gap := (w.rigs[1].slot_world(SoundSE.HEARD_SLOT).origin - w.rigs[0].slot_world(SoundSE.HEARD_SLOT).origin).dot(right)
	check(absf(gap) < 0.2 or signi(sides[1] - sides[0]) == signi(int(gap * 100.0)), "the fighter on the right is heard on the right (%s, %.2f m)" % [sides, gap])
	_breath_checks(w, line)
	_face_ids(w, line)
	w.audio.play_sound({stop = 0})
	fm.m.w32(fm.f + SoundSE.F_RESULT, 3)
	fm.m.wf(fm.f + SoundSE.F_ROOT_Y, -3.0)
	var sb := _breath(w)
	w.audio.voice_line(line, 0, 0)
	check(w.audio.room.mix().waiting.is_empty() and w.audio.room.sounding(want).is_empty() and sb.sides[0].time == 0.0,
			"a fighter rung out below y -2 in the fight says nothing, nor breathes")
	_breath(w, true)
	fm.m.w16(MotionVM.g(MotionVM.G_MODE), keep[0])
	fm.m.w32(MotionVM.g(MotionVM.G_PHASE), keep[1])
	fm.m.w32(fm.f + SoundSE.F_RESULT, keep[2])
	fm.m.wf(fm.f + SoundSE.F_ROOT_Y, keep[3])


## The face ids of command 2001: 0x4000 an expression, 0x4001 the eyelid mode alone, 0x4002 the brow factor alone, each the normal
## face while a result is out, which says no line either.  Regression: 0x4001 and 0x4002 set the expression `variant` too.
func _face_ids(w: BoutViewer, line: int) -> void:
	var fm: FighterMotion = w.rigs[0].fm
	var f := fm.f
	var lock := MotionVM.g(RoundFlow.G_RESULT_LOCK)
	w.audio.voice_line(0x4000, 5, 0)
	check(fm.m.s32(f + 0x4654) == 5, "0x4000: the expression (%d)" % fm.m.s32(f + 0x4654))
	w.audio.voice_line(0x4001, 1, 0)
	check(fm.m.s32(f + 0x4654) == 5 and fm.m.s32(f + 0x4638) == 1, "0x4001: the eyelid mode alone (%d, mode %d)" % [
			fm.m.s32(f + 0x4654), fm.m.s32(f + 0x4638)])
	w.audio.voice_line(0x4002, 0, 0)
	check(fm.m.s32(f + 0x4654) == 5 and fm.m.f32(f + 0x465c) == 0.0, "0x4002: the brow factor alone (%d, %f)" % [
			fm.m.s32(f + 0x4654), fm.m.f32(f + 0x465c)])
	w.audio.voice_line(0x4002, 300, 0)
	check(absf(fm.m.f32(f + 0x465c) - 300.0 / 65535.0) < 1e-9, "0x4002: the variant over 65535, as sprite_calls3.json (%f)" % fm.m.f32(f + 0x465c))
	w.audio.voice_line(0x4002, 0, 0)
	w.audio.voice_line(0x4002, 12902, 0)
	check(fm.m.f32(f + 0x465c) == 0.0, "a variant from 400 on: nothing (regression: it set the factor, %f)" % fm.m.f32(f + 0x465c))
	fm.m.w32(lock, 1)
	w.audio.voice_line(0x4001, 4, 0)
	check(fm.m.s32(f + 0x4654) == 1, "a result out: the normal face (%d)" % fm.m.s32(f + 0x4654))
	w.audio.play_sound({stop = 0})
	w.audio.voice_line(line, 0, 0)
	check(w.audio.room.mix().waiting.is_empty(), "a result out: no line")
	fm.m.w32(lock, 0)


## A table line's key-on breathes (FUN_0027b6d8 [B03] -> FUN_0015c928(0.4, side): StageBreath's side time 0.4 on a stage with
## the breath, BoutViewer._breathe), the streamed lines (0x200e ..) and the face ids (0x4000) do not.  Regression: only command 49
## breathed, a voice line never.
func _breath_checks(w: BoutViewer, line: int) -> void:
	var sb := _breath(w)
	w.audio.voice_line(line, 0, 0)
	check(sb.sides[0].time == StageBreath.COMMAND_TIME and sb.sides[1].time == 0.0,
			"P1's line 0x%x: P1 breathes 0.4 s (%s)" % [line, sb.sides[0].time])
	sb = _breath(w)
	w.audio.voice_line(0x4002, 0, 0)
	w.audio.voice_line(0x200e, 0, 0)
	check(sb.sides[0].time == 0.0, "a face id and a streamed line: no breath (%s)" % sb.sides[0].time)
	_breath(w, true)


## A fresh StageBreath on the viewer's stage effects (the one there kept aside), or with `restore` the stage's own back.
var _kept_breath: StageBreath = null
var _breath_kept := false
var _made_fx := false


func _breath(w: BoutViewer, restore := false) -> StageBreath:
	if restore:
		if _made_fx:
			w.stage_fx = null
		elif w.stage_fx:
			w.stage_fx.breath = _kept_breath
		_breath_kept = false
		_made_fx = false
		return null
	if w.stage_fx == null:
		w.stage_fx = StageFx.new({})
		_made_fx = true
	if not _breath_kept:
		_kept_breath = w.stage_fx.breath
		_breath_kept = true
	var rec := {matrix = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], a = 0, b = 0}
	w.stage_fx.breath = StageBreath.new(rec, null, GameRng.seeded(0))
	return w.stage_fx.breath


## The sound engine's gate on every key-on (SoundSE.allowed, FUN_002780f0; regression: only the BGM asked it, so an attract
## bout without SOUND IN ATTRACT MODE still played its SE, voices and narrator): closed, the pool and the narrator's channel
## key nothing on; SOUND IN ATTRACT MODE or a player's battle opens it.
func _gate_checks(w: BoutViewer) -> void:
	var vm := w.bout.vm
	var a := MotionVM.g(OperatorSettings.G_ATTRACT_SOUND)
	if not vm.m.has(a, 1):
		vm.m.alloc(a, 1)
	var special := vm.gs8(RoundFlow.G_SPECIAL)
	var byte := vm.m.u8(a)
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(48000)
	tone.data = pcm
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 1)
	vm.m.w8(a, 0)
	check(not SoundSE.allowed(vm) and w.audio.play_sound({stream = tone}) == null and w.audio.play_narrator({stream = tone}) == null,
			"an attract bout without SOUND IN ATTRACT MODE keys nothing on")
	vm.m.w8(a, 1)
	var p := w.audio.play_sound({stream = tone})
	check(SoundSE.allowed(vm) and p != null and p.player.playing, "... and with it, the sound plays")
	vm.m.w8(a, 0)
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0)
	check(w.audio.play_sound({stream = tone}) != null, "a player's battle keys on without the setting")
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), special)
	vm.m.w8(a, byte)
	# regression: a system sound's delay was dropped (0x18 played at once); it waits that many frames now (FUN_00275860)
	var mix := w.audio.room.mix()
	mix.stop_groups([0])
	w.audio.play_sound({stream = tone, delay = 3})
	var at := []
	for k in 4:
		mix.frame()
		at.append(not w.audio.room.sounding(tone).is_empty())
	check(at == [false, false, false, true] and mix.waiting.is_empty(), "a key-on of the delay 3 plays at the fourth tick (%s)" % [at])
	mix.stop_groups([0])
	if w.audio.sound and not w.audio.sound.system_request(0x18).is_empty():
		w.bout.round.keyons.clear()
		w.bout.round.key_system(0x18, 50)
		w.audio.keyons()
		check(mix.waiting.size() == 1 and mix.waiting[0].frames == 55, "0x18 at delay 50 waits 55 frames (%d requests)" % mix.waiting.size())
		w.audio.play_sound({stop = 1})
		check(mix.waiting.is_empty(), "a side's stop drops every key-on still waiting (FUN_00275668)")
		w.bout.round.keyons.clear()
	_side_sound_checks(w)


## The script sounds of a side.  Regression: 2013 stopped every sound; FUN_002815a0 [B03] plays the SE table's 0x9c, the scabbard's,
## at 1.5.  The fighters' sounds are silent while a result is out (RoundFlow.G_RESULT_LOCK), the round's go on.
func _side_sound_checks(w: BoutViewer) -> void:
	var saya: Array = w.audio.sound.request(BoutSound.SCABBARD_SE, 1) if w.audio.sound else []
	if saya.is_empty():
		print("scabbard sound check skipped (no bank)")
		return
	var m := w.bout.m
	var lock := MotionVM.g(RoundFlow.G_RESULT_LOCK)
	var keep := m.s32(lock)
	var fm := FighterMotion.new()
	fm.m = m
	fm.f = MotionVM.P2
	fm.effects = [[MotionVM.P2, 2013, PackedInt32Array([2013]), Vector3.ZERO]]
	for shut in [1, 0]:
		m.w32(lock, shut)
		w.audio.play_sound({stop = -1})
		w.audio._side_sounds(fm, 1, null)
		var on := w.audio.room.sounding(saya[0].stream)
		check(on.size() == 1 - shut and (shut == 1 or on[0].volume == BoutSound.SCABBARD_VOLUME and on[0].group == 4),
				"2013: P2's scabbard sound at 1.5, none under a result (lock %d, %d voices, curtain %s)" % [shut, on.size(), w.bout.round.curtained()])
	m.w32(lock, keep)
	w.audio.play_sound({stop = -1})


func _root_extras(path: String) -> Dictionary:
	if not ResourceLoader.exists(path):
		return {}
	var sc := (load(path) as PackedScene).instantiate()
	var r: Node = sc if sc.name == "stage" else sc.find_child("stage", true, false)
	var x: Dictionary = r.get_meta("extras", {}) if r else {}
	sc.free()
	return x


## Regression: in a flow's bout (the Legend run) a stage or fighter key reloads the viewer through `next_bout`, which switch_to built
## without "flow" and "legend": the reloaded bout lost the Legend stats and never went back to the run.
func _flow_switch_checks() -> void:
	if ViewerCatalog.list("res://assets", "stage_").size() < 2:
		print("flow switch checks skipped (one stage)")
		return
	var stats := [PackedByteArray([20, 1, 1, 200]), PackedByteArray([5, 10, 10, 1])]
	v.flow_scene = LegendFlow.SCENE
	v.legend_stats = stats
	v.switch_to("stage_", 1)                           # not the running scene here: `next_bout` is built, nothing reloads
	var b := BoutViewer.next_bout
	check(b != null and b.flow == LegendFlow.SCENE and b.legend == stats and b.has_camera,
			"a stage switch in a flow's bout keeps its way back, its Legend stats and the camera")
	BoutViewer.next_bout = null
	v.flow_scene = ""
	v.legend_stats = []
	v.switch_to("stage_", 1)
	b = BoutViewer.next_bout
	check(b != null and b.flow == "" and b.legend.is_empty(), "a plain bout's switch carries no flow")
	BoutViewer.next_bout = null


## FUN_002806c0's WindLBom: a wall hit blows one blast at the root slot, at most one per 60 frames per side.
func _blast_checks() -> void:
	var w: StageWind = v.wind
	var before := w.blasts.size()
	v.vm_frames = 1000
	v.last_blast = [-1000, -1000]
	v._wall_blast(Vector3(1, 1, 1))
	v.vm_frames += 30
	v._wall_blast(Vector3(1, 1, 1))
	check(w.blasts.size() == before + 1, "one blast within 60 frames (%d)" % (w.blasts.size() - before))
	# regression: both fighters shared one gap, so the other side's wall hit lost its blast (DAT_0053e7f0[side])
	v._wall_blast(Vector3(3, 1, 1), 1)
	check(w.blasts.size() == before + 2, "the other side's blast within the first side's 60 frames")
	v.vm_frames += 31
	v._wall_blast(Vector3(2, 1, 1))
	check(w.blasts.size() == before + 3 and (w.blasts.back() as StageWind.Blast).pos == Vector3(2, 1, 1), "the next after 61 frames")
	_sound_state_checks()


## The SE dispatcher's state is the requester's (regression: the other fighter's sounds were remapped by this fighter's attack
## state, as side 0): its own class / sub / id, its SE side, the opponent on the other side.
func _sound_state_checks() -> void:
	var m := EeMem.new()
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		m.alloc(f, MotionVM.FIGHTER_SIZE)
		m.w32(f + MotionVM.F_OPP, [MotionVM.P2, MotionVM.P1][k])
		m.w32(f + 0x3b6c, 10 + k)
		m.w32(f + 0x3b68, 20 + k)
		m.w32(f + 0x3a68, 30 + k)
		m.w16(f + 0x2324, 1 + k)
	var st: Dictionary = BoutSound.sound_state(m, MotionVM.P2, 1)
	check(st.cls == 11 and st.sub == 21 and st.hit_class == 31 and st.fid == 2 and st.side == 1, "the requester's own state: %s" % st)
	check(st.opp.cls == 10 and st.opp.fid == 1 and st.opp.side == 0, "its opponent on the other side: %s" % st.opp)
	# regression: 6016's sound was read behind its last argument, so none played; 6022 took 0x10d too, and 6017, 6019, 6025, 6026 were left out
	for k: Array in [[[6016, 17, 11878, 21376, 15360, 94], 94], [[6016, 17, 11878, 21376, 15360], -1], [[6017, 13, 10526, 19712, 17664, 37], 37],
			[[6018, 14, 0, 0, 0, 6, 104], 104], [[6019, 5, 13926, 14745, 20352, 6, 12], 12], [[6022, 14, 20, 0, 0x10c], 0x10c], [[6022, 14, 20, 0, 0x10d], -1],
			[[6025, -32745, 20, 0, 0x10d, 0], 0x10d], [[6025, 14, 20, 0, 0x10e, 0], -1], [[6025, 14, 20, 0, -1, 0], -1],
			[[6026, 23, -32745, 12902, 20352, 15360, 0], 0], [[6027, 64, 192, 4, 5144, 4120], -1]]:
		check(BoutSound.dust_sound(PackedInt32Array(k[0])) == k[1], "the sound of %s: %d" % [k[0], BoutSound.dust_sound(PackedInt32Array(k[0]))])
	# regression: the other fighter's 2023 (stop its loop) was ignored, so its 2022 loop played on for ever
	var fm := FighterMotion.new()
	fm.m = m
	fm.f = MotionVM.P2
	fm.effects = [[MotionVM.P2, 2023, PackedInt32Array([2023]), Vector3.ZERO]]
	var tone := AudioStreamWAV.new()
	tone.data = PackedByteArray()
	tone.data.resize(4800)
	var keys := [v.audio.room.key_on({stream = tone}), v.audio.room.key_on({stream = tone})]
	v.audio.sound_loops.assign(keys)
	v.audio._side_sounds(fm, 1, null)
	check(v.audio.sound_loops[1] == null and v.audio.sound_loops[0] == keys[0] and keys[1].state == VoiceMix.OVER and keys[0].state == VoiceMix.LIVE,
			"2023 stops the requesting side's sound only")
	v.audio.room.mix().stop(keys[0])


## The matrices an effect command finds (BoutViewer._fx_source): each side's this frame's once its step and pose were done (Bout.posed).
## Regression: both sides' were always the frame before's, also for a hit reaction's scripts and for P2's look at P1.
func _source_checks(w: BoutViewer) -> void:
	const SLOT := 1
	var kept := [0, 1].map(func(s: int) -> Transform3D: return w.fxs[s]._prev[SLOT])
	var now := [0, 1].map(func(s: int) -> Vector3: return w.rigs[s].slot_world(SLOT).origin)
	var before := [Vector3(50, 0, 0), Vector3(60, 0, 0)]
	for s in 2:
		w.fxs[s]._prev[SLOT] = Transform3D(Basis.IDENTITY, before[s])
	for posed in 4:
		for s in 2:
			var who: CommandFx.Source = w._fx_source(s, posed)
			var own: Vector3 = who.seen(SLOT).origin
			var foe: Vector3 = (who.foe.call(SLOT) as Transform3D).origin
			var o := 1 - s
			check(own.is_equal_approx(now[s] if posed >> s & 1 else before[s]), "side %d's own matrix with %d posed: %s" % [s, posed, own])
			check(foe.is_equal_approx(now[o] if posed >> o & 1 else before[o]), "side %d's opponent with %d posed: %s" % [s, posed, foe])
	# regression: 6022's hit on the breakables was always at the frame before's matrix
	for id: int in [FighterFx.IMPACT_FX, FighterFx.IMPACT_FX_B]:
		for posed in 2:
			w.fxs[0].pending_breaks.clear()
			var fm: FighterMotion = w.rigs[0].fm
			var theirs := [fm.effects, w.rigs[1].fm.effects]
			fm.effects = [[fm.f, id, PackedInt32Array([id, 0x8000 | SLOT, 0, 100, -1, 0]), Vector3(0, 0, -1), posed]]
			w.rigs[1].fm.effects = []
			w._forward_effects()
			fm.effects = theirs[0]
			w.rigs[1].fm.effects = theirs[1]
			check(w.fxs[0].pending_breaks == [{slot = SLOT, power = 1.0, posed = posed == 1}], "%d's hit, posed %d: %s" % [id, posed, w.fxs[0].pending_breaks])
	w.fxs[0].pending_breaks.clear()
	for s in 2:
		w.fxs[s]._prev[SLOT] = kept[s]


## Each fighter's wind (fighter + 0xc40) at its own point and ring-edge level, and either fighter's attack gust (FUN_001e8190 from
## the VM's attack window).  Regressions: the other fighter's springs took the command line's fighter's wind, and only that
## fighter's shown clip blew gusts.
func _side_wind_checks(w: BoutViewer) -> void:
	var m := w.bout.m
	const REC := 0x01b00000
	m.alloc(REC, 0x60)
	m.w32(REC, 0x10)                                           # te_l's zone: slot 9
	m.w16(REC + 8, 200)
	m.w16(REC + 0x34, 4)
	var before: Array = w.wind.gusts.duplicate()
	w.wind.gusts.clear()
	w.bout.vm.on_effect.call(MotionVM.P1, -3, PackedInt32Array([REC]))
	check(w.wind.gusts.size() == 1, "P1's attack blows its gust beside the command line's P2")
	if w.wind.gusts.size() == 1:
		var g: StageWind.Gust = w.wind.gusts[0]
		var hand := WorldStep.new(w.bout.vm).slot_pos(MotionVM.P1, 9)
		check(g.pos == hand and absf(g.strength - 20.0) < 1e-4, "... at its hand's slot 9 (%s, %s)" % [g.pos, hand])
	w.wind.gusts.clear()
	var level := BoutCamera.g(BoutCamera.RING_LEVEL)
	if w.bout.world == null:                                   # the world step's stage push maps the level words
		w.bout._world()
	var kept := [m.s32(level), m.s32(level + 4), w.wind.ring.out]
	m.w32(level, 0)
	m.w32(level + 4, 3)
	w.wind.ring.out = Vector3(0, 0.01, 0)
	var both := w._wind_root()
	check(both[1].y - both[0].y > 0.005, "the updraft of P2's level on P2 alone (%s)" % [both])
	m.w32(level, kept[0])
	m.w32(level + 4, kept[1])
	w.wind.ring.out = kept[2]
	w.wind.gusts.assign(before)


func _ring_checks() -> void:
	if not String(v.stage_path).ends_with("stage_0102.glb"):
		return
	v.ring_levels = [0, 0]
	v._ring_level(v.side, LEVEL3_POINT)
	var fy: float = v._floor_under(LEVEL3_POINT)
	check(v.ring_levels[v.side] == 3 and v.ring_levels[1 - v.side] == 0, "level-3 polygon under the fighter: %s" % [v.ring_levels])
	# regression: the springs' floor came from a ray, which here hit the level-3 polygon 14 m up (kind 3, not a floor: mode 0
	# skips it), so the springs could not hang below 14 m; sc3_collision_pass asks FUN_001c28d8 mode 0 = the deck
	check(absf(fy) < 1e-4, "the springs' floor under the level-3 polygon is the deck (%.3f)" % fy)
	v._ring_level(v.side, OUTSIDE_POINT)                        # nothing under the point: the level stays
	check(v.ring_levels[v.side] == 3, "no polygon keeps the level")
	var w: StageWind = v.wind
	w.ring.out = Vector3(0, 0.01, 0)
	# regression: the other fighter's springs took this fighter's wind, its updraft too
	var both := w.fighters_step([StageWind.FAR_POINT, StageWind.FAR_POINT], v.ring_levels)
	check(both[v.side].y - both[1 - v.side].y > 0.005, "the ring updraft blows at level 3 on its own fighter alone (%s)" % [both])
	print("ring edge: polygon levels %s" % [v.ring_levels])


## 6022's hit on the breakables (FighterFx.breaks): the polygon under P1's start is wood (code 2 = surface 2, word 0xffff), the
## group of 0102's breakable pieces, so the hit breaks some (stage-geometry.md 6).
func _break_checks() -> void:
	if not String(v.stage_path).ends_with("stage_0102.glb"):
		return
	var code: int = v._break_code(START_P1.x, START_P1.z)
	check(code == 2, "breakable code under P1's start on 0102: %d" % code)
	check(v.stage_anim.break_group(code, Vector3(START_P1.x, 0.0, START_P1.z), 1.0), "the hit breaks 0102's group-2 pieces")
	v.stage_anim.reset_breakables()
	_surface_sound_checks()
	# regression: under the ring-edge polygons (kind 3, 12 .. 14 m up) the ray answered their class 0 (stone) and code 0, not
	# the deck's wood
	check(v._break_code(LEVEL3_POINT.x, LEVEL3_POINT.z) == 2, "the deck's code under the ring-edge polygons: %d" % v._break_code(LEVEL3_POINT.x, LEVEL3_POINT.z))
	var g: Vector2 = v._ground(LEVEL3_POINT.x, LEVEL3_POINT.z)
	check(absf(g.x) < 1e-4 and g.y == 2.0, "the smoke's floor and class there are the deck's, wood: %s" % g)
	check(v._ground(OUTSIDE_POINT.x, OUTSIDE_POINT.z) == Vector2(StagePush.NONE, -1), "no polygon: (-40, -1)")
	_stacked_floor_checks()


## The stage bank's sounds of a surface class (FUN_0027bd80): a wall hit, a crack live and from the replay's record, broken pieces
## key their entry on, centred.  Regression: the viewer dropped the stage push's sounds and the breakables had none.
func _surface_sound_checks() -> void:
	const DECK := 2                                       # 0102's wood
	if v.audio.sound == null:
		print("surface sound checks skipped (no converted banks)")
		return
	var f := MotionVM.P1
	var at := Vector3(START_P1.x, 0.0, START_P1.z)
	for c in [["a wall hit", SoundSE.SOUND_WALL, func() -> void: v._stage_event("sound", f, [SoundSE.SOUND_WALL, DECK])],
			["a crack", SoundSE.SOUND_CRACK, func() -> void: v._stage_event("sound", f, [SoundSE.SOUND_CRACK, DECK])],
			["the replay's crack", SoundSE.SOUND_CRACK, func() -> void: v._replay_event(KoReplay.crack_record(0, 1.0, DECK))],
			["broken pieces", SoundSE.SOUND_BREAK, func() -> void: v._break_hit(at, 1.0)]]:
		var want: AudioStream = v.audio.sound.surface_request(int(c[1]), DECK).get("stream")
		v.audio.play_sound({stop = -1})
		(c[2] as Callable).call()
		var on: Array = v.audio.room.sounding()
		check(want != null and on.size() == 1 and on[0].req.stream == want and int(on[0].req.get("pan", 0)) == 0, "%s sounds: %d voices" % [c[0], on.size()])
	v.audio.play_sound({stop = -1})
	v.stage_anim.reset_breakables()


## Stages 14 and 26 (a4 0250 / 0442, from make import) lay one ring-edge polygon (kind 3, level 0) 14 m over the whole
## arena.  Regression: the viewer's floor lookups were rays that took the highest polygon, so the springs, effects, grass and
## dust stood 14 m up; the game's mode-0 query skips kind 3 and answers the ring at 0.004 (the start capture's height).
func _stacked_floor_checks() -> void:
	var keep: StagePush = v.floors
	for slot in [250, 442]:
		var path := "res://assets/stage_%04d.glb" % slot
		if not ResourceLoader.exists(path):
			print("stage %04d floor checks skipped (run make import)" % slot)
			continue
		var st := (load(path) as PackedScene).instantiate()
		var sr: Node = st if st.name == "stage" else st.find_child("stage", true, false)
		v.floors = FightStart.table_floors(Marshalls.base64_to_raw(str(sr.get_meta("extras", {}).get("sc3_collision_table", ""))))
		st.free()
		var y: float = v._floor_height(0.0, 0.0)
		check(absf(y - RING_0250_Y) < 0.0005, "stage %04d: the floor at the centre is the ring (%.4f), not 14 m" % [slot, y])
		check(absf(v._floor_under(Vector3(0.0, 14.0, 0.0)) - RING_0250_Y) < 0.0005, "stage %04d: the springs' floor is the ring" % slot)
		check(absf(v._ground(0.0, 0.0).x - RING_0250_Y) < 0.0005, "stage %04d: the smoke's floor is the ring" % slot)
	v.floors = keep


func _start_checks() -> void:
	if not String(v.stage_path).ends_with("stage_0102.glb"):
		return
	check((v.fighter_pos as Vector3).distance_to(START_P1) < 1e-4, "P1 start on stage 0102: %s" % v.fighter_pos)
	var p2: Dictionary = v.start_placement(1)
	check((p2.pos as Vector3).distance_to(-START_P1) < 1e-4 and p2.row == 6, "P2 start: %s" % [p2])
	for pair in [[v.fighter_yaw, -START_P1 - START_P1], [p2.yaw, START_P1 - (p2.pos as Vector3)]]:
		var z := Basis(Vector3.UP, pair[0]).z
		check(z.distance_to((pair[1] as Vector3).normalized()) < 1e-4, "a side faces the other (%s)" % z)
	check(is_equal_approx(v.start_floor(SEA_POINT), 0.0), "a floor below -0.5 reads 0")
	# the other fighter stands at the other side's start (1 - side); regression: with --side=2 the viewer asked for start 2 of the
	# two FightStart.place entries
	check((v.p2_point as Vector3).distance_to(p2.pos) < 1e-4 and is_equal_approx(v.p2_yaw, p2.yaw), "the other fighter's start")
	check((v.start_placement(1 - 1).pos as Vector3).distance_to(v.fighter_pos) < 1e-4, "--side=2's other side is P1's start")
	print("start: P1 %s yaw %.4f, P2 %s yaw %.4f" % [v.fighter_pos, v.fighter_yaw, p2.pos, p2.yaw])


## --side=2 (BoutViewer.side 1): the command line's fighter is the bout's side 1 (P2) at P2's start, the other fighter (--p2)
## side 0; each takes its own side's light channel (side + 1) and draw priorities (FighterLight.priority / redraw_priority).
## Regression: the command line's fighter stayed the bout's side 0 but took side 1's light channel and priorities, so in a
## mirror match both fighters drew at P2's priorities.
func _side2_bout_checks() -> void:
	BoutViewer.next_bout = BoutSetup.files("res://assets/stage_0102.glb", "res://assets/fighter_0008.glb",
		"res://assets/motions_0608.glb", "", "res://assets/fighter_0008.glb")
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	w.side = 1
	w.swing_on = false                                   # --swing=off as well
	root.add_child(w)
	w.set_process(false)
	check(w.rigs.size() == 2 and w.rigs[1] == w.rig and w.rig.side == 1 and w.rig.fm.side == 1 and w.rig.fm.f == MotionVM.P2
			and w.rigs[0].side == 0 and w.rigs[0].fm.f == MotionVM.P1, "--side=2: the command line's fighter is the bout's side 1")
	# regression: under --swing=off the other fighter's springs were never set up, so F later swung only this one's
	check(w.rig.swing != null and w.rigs[0].swing != null, "--swing=off: both fighters' springs set up all the same")
	# regression: --wall-hit spent side 0's blast gap (DAT_0053e7f0[side]) whatever the command line's fighter's side
	w.vm_frames = 1000
	w.last_blast = [-1000, -1000]
	w.wall_hit_at = true
	w._stage_frame(BoutViewer.FRAME)
	check(w.last_blast == [-1000, 1000], "--wall-hit blows on the command line's fighter's side (%s)" % [w.last_blast])
	check(w.rig.fm.position().distance_to(w.start_placement(1).pos) < 1e-4
			and w.rigs[0].fm.position().distance_to(w.start_placement(0).pos) < 1e-4, "... at P2's start, the other at P1's")
	_side_wind_checks(w)
	check(w.rig.light != null and w.rigs[0].light != null, "both fighters lit")
	if w.rig.light and w.rigs[0].light:
		var checked := 0
		var apart := 0
		var off := 0
		for r in w.rigs:
			for lit in r.light.mats:
				var body: bool = lit.at == FighterLight.AT_BODY
				var want: Variant = null
				var other: Variant = null
				if lit.role == FighterLight.REDRAW:
					want = FighterLight.redraw_priority(body, r.side)
					other = FighterLight.redraw_priority(body, 1 - r.side)
				elif lit.role == FighterLight.DRAW and lit.kind != FighterLight.OPAQUE and lit.kind != FighterLight.MASK:
					want = FighterLight.priority(int(lit.op.get("section", 0)), body, r.side)
					other = FighterLight.priority(int(lit.op.get("section", 0)), body, 1 - r.side)
				if want == null:
					continue
				checked += 1
				apart += int(want != other)
				off += int((lit.sm as ShaderMaterial).render_priority != want)
		check(checked > 0 and apart > 0 and off == 0,
				"each fighter's blended passes at its own side's priorities (%d checked, %d differ by side, %d off)" % [checked, apart, off])
		w._process(BoutViewer.FRAME)
		var coff := 0
		for r in w.rigs:
			var ch := r.side + 1
			for lit in r.light.mats:
				var k := FighterLight.constants(lit.op, w.lights.block(ch), FighterLight.brightness(w.lights.ev, ch))
				for q in k:
					coff += int((lit.sm as ShaderMaterial).get_shader_parameter(q) != k[q])
		check(coff == 0, "each fighter's shaders hold its own light channel's constants (side + 1; %d off)" % coff)
	# Regression: the viewer's own P1 pose evaluator took IVY COMMON MOTION's tables from set_ivy and then replaced its slot,
	# parent and IK tables by three-entry lists, so P1 played bank 4's clips (Ivy's own moves) without their slots, weapon
	# parents and hand IK targets while P2 had them.
	var iv := FighterRig.ivy()
	if not iv.is_empty():
		for r in w.rigs:
			var i := r.pose_eval.lib_index(FighterPose.BANK_IVY)
			check(r.pose_eval.clip_slots[i] == iv.extras.get("sc3_clip_slots", {})
					and r.pose_eval.clip_parents[i] == iv.extras.get("sc3_clip_parents", {})
					and r.pose_eval.clip_ik[i] == iv.extras.get("sc3_ik", {}),
					"side %d's pose plays IVY COMMON MOTION with its slots, weapon parents and IK targets" % r.side)
	BoutHarness.stop_sounds(w)
	w.queue_free()
	BoutViewer.next_bout = null


## Regression: the set-up posed only the command line's fighter before the springs settled, so the other fighter's springs
## settled from its unposed skeleton and --side=2 was not the default bout's mirror.  With one fighter on both sides and no
## stage wind (it is taken at the command line's fighter), the default bout and the --side=2 one are the same bout: each
## side's bones equal at the start and after the first ticks.
## Regression: --training made side 0 the human (`humans` [true, false]) while --side=2 put the command line's fighter on side
## 1, so the AI drove the keys' fighter and the keys went to nobody; the human is the command line's fighter's side.
func _side2_training_checks() -> void:
	BoutViewer.next_bout = BoutSetup.files("res://assets/stage_0102.glb", "res://assets/fighter_0008.glb",
		"res://assets/motions_0608.glb", "", "res://assets/fighter_0008.glb")
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	w.command_line = PackedStringArray(["--training", "--side=2"])
	root.add_child(w)
	w.set_process(false)
	var human := func(r: FighterRig) -> bool: return w.bout.m.u8(r.fm.f + 0x22c6) == 0
	check(w.humans == [false, true] and human.call(w.rig) and not human.call(w.rigs[0]) and w.training.human_side() == 1,
			"--training --side=2: the command line's fighter (side 1) the human, the other the computer (humans %s)" % [w.humans])
	# a change of the CPU mode plays sub-bank 0's entry 7 once (FUN_0019f3a0(0); regression: the port changed it silently)
	var cursor: AudioStream = w.audio.sound.sub0_request(Training.CURSOR_SOUND).get("stream") if w.audio.sound else null
	var playing := func() -> int:
		return w.audio.room.sounding(cursor).size()
	check(cursor != null or w.audio.sound == null, "sub-bank 0 holds the cursor sound")
	if cursor:
		w.audio.round_sounds()
		check(playing.call() == 0, "no change, no cursor sound")
		w.training.moves = 1
		w.audio.round_sounds()
		w.audio.round_sounds()
		check(playing.call() == 1 and w.training.moves == 0, "one change plays it once (%d)" % playing.call())
	BoutHarness.stop_sounds(w)
	w.queue_free()
	BoutViewer.next_bout = null


func _side2_mirror_checks() -> void:
	var runs := []
	for s in 2:
		BoutViewer.next_bout = BoutSetup.files("res://assets/stage_0102.glb", "res://assets/fighter_0008.glb",
			"res://assets/motions_0608.glb", "", "res://assets/fighter_0008.glb")
		var w: BoutViewer = load("res://viewer/viewer.gd").new()
		w.side = s
		w.wind_off = true
		root.add_child(w)
		w.set_process(false)
		var frames := [_side_bones(w)]
		for t in MIRROR_TICKS:
			w._process(BoutViewer.FRAME)
		frames.append(_side_bones(w))
		runs.append(frames)
		BoutHarness.stop_sounds(w)
		w.queue_free()
	BoutViewer.next_bout = null
	for k in 2:
		var off := 0
		for i in mini(runs[0][k].size(), runs[1][k].size()):
			off += int(runs[0][k][i] != runs[1][k][i])
		check(runs[0][k].size() == runs[1][k].size() and runs[0][k].size() > 2 and off == 0,
				"--side=2 mirrors the default bout %s (%d of %d node and bone transforms off)"
				% ["at the springs' start" if k == 0 else "after %d ticks" % MIRROR_TICKS, off, runs[0][k].size()])


## Each bout side's fighter node and bones in the world, P1's first.
func _side_bones(w: BoutViewer) -> Array:
	var out := []
	for r in w.rigs:
		out.append(r.node.global_transform)
		for i in r.skeleton.get_bone_count():
			out.append(r.skeleton.get_bone_global_pose(i))
	return out

## Stage 0102 rocks by its instance motion: the nodes that read M^-1 (the ships and sea around) move, the deck (node 36, no
## program) stays put, and the fighter stands on it.  Regression: the viewer hung the fighter under M^-1 and it sank through
## the deck as the ship rocked.
func _deck_checks() -> void:
	if not String(v.stage_path).ends_with("stage_0102.glb") or not v.stage_anim_on:
		return
	var moved := 0
	var deck: GeometryInstance3D = null
	for i in v.stage_anim.nodes.size():
		var nd: Dictionary = v.stage_anim.nodes[i]
		if nd.name == DECK_NODE:
			deck = nd.mesh
		if not v.stage_anim.node_transform(i).is_equal_approx(Transform3D.IDENTITY):
			moved += 1
	check(moved > 0, "the instance motion moves the nodes around the deck (%d)" % moved)
	check(deck != null and deck.global_transform.is_equal_approx(Transform3D.IDENTITY), "the deck stays put")
	var sa: StageAnim = v.stage_anim
	var m_inv: Transform3D = sa.mem.get(int(sa.motions[0].pair) + StageAnim.PAIR_INVERSE, Transform3D.IDENTITY)
	check((m_inv * Vector3(-1.7, 0, 0)).distance_to(Vector3(-1.7, 0, 0)) > 1e-3, "M^-1 moves the start point (%s)" % m_inv)
	var feet: Vector3 = (v.rig.motion_node.get_parent() as Node3D).global_position
	check(absf(feet.y - (v.fighter_pos as Vector3).y) < 1e-4, "the fighter stands on the deck (%s)" % feet)
	print("deck: %d nodes move around it, M^-1 would carry the start point to %s, fighter root %s" % [moved,
		m_inv * Vector3(-1.7, 0, 0), feet])


## A frame's camera order in a battle (docs/05 3.2 "The frame's order"; B03 FUN_0012abc8, FUN_0012ab60).  Regression: the fade
## tasks moved the weights before the frame's own blend, and the director's slots read the GameCamera already stepped.
func _camera_order(w: BoutViewer) -> void:
	var c := w.cameras
	var m := w.bout.m
	var tc := c.throw_cam
	var root := BoutCameras.DIRECTOR_AT
	var r := w.bout.round
	r.set_phase(2)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 10)
	m.w32(tc.slot_object(ThrowCamera.THROW_SLOT) + 0x10, 0)
	c.step()
	check(c.start_cam == 0 and tc.tasks.is_empty(), "the bout's cameras, no fade")
	tc.set_weight(0, 0.0)
	tc.set_weight(ThrowCamera.MOTION_VIEW, 1.0)
	m.w32(BoutCamera.g(ThrowCamera.FADE_OVERRIDE), 0)
	tc.fade_task(1.0, 0, 15)
	tc.fade_task(0.0, ThrowCamera.MOTION_VIEW, 15)
	var motion := tc.d.view(ThrowCamera.MOTION_VIEW)
	var game := tc.d.view(0)
	for k in 2:
		c.begin()
		c.step()
	var at := m.v3(motion + 0x10)
	var gap := m.v3(game + 0x10) - at
	check(gap.length() > 0.5 and absf(tc.weight(0) - 1.0 / 15.0) < 1e-6 and m.v3(root + 0x10).distance_to(at) < 1e-5
			and c.shown.origin.distance_to(at) < 1e-5 and c.still_eye.distance_to(at) < 1e-5,
			"the frame's blend comes before the fade tasks (weight %f, %.4f m off)" % [tc.weight(0), c.shown.origin.distance_to(at)])
	c.begin()
	var faded := at + gap / 15.0
	check(c.still_eye.distance_to(faded) < 1e-4 and c.shown.origin.distance_to(at) < 1e-5,
			"the next frame starts with the faded weights for the readers of the eye, the picture kept (%.4f m off)" % c.still_eye.distance_to(faded))
	c.step()
	c.shake_blend()
	check(c.late_eye(w.camera).distance_to(at + (m.v3(game + 0x10) - at) * tc.weight(0)) < 1e-4 if c.drives else true,
			"an effect's blend takes the weights after the fade tasks")
	var sum := at * tc.weight(ThrowCamera.MOTION_VIEW) + m.v3(game + 0x10) * tc.weight(0)
	var drove := c.drives
	c.drives = true
	check(c.weighted_eye(w.camera).distance_to(sum) < 1e-4, "FUN_00135d60's eye has them too (%.4f m off)" % c.weighted_eye(w.camera).distance_to(sum))
	# regression 2026-12-25: the stage's tasks took the drawn view, the shake in it, for this eye
	w.stage_held = 0
	w._stage_frame(1.0 / 59.94, false)
	var own: Transform3D = w.stage_fx.view
	check(own.origin.distance_to(sum) < 1e-4 and w.stage_anim.task_eye.distance_to(sum) < 1e-4 and w.sound_eye().distance_to(sum) < 1e-4
			and w.camera.global_position.distance_to(sum) > 0.01, "the stage's tasks and sounds take it (%.4f m off)" % own.origin.distance_to(sum))
	check(own.basis.is_equal_approx(CameraBlend.task_view(m, root).basis), "along the heaviest sub-camera's goals")
	c.drives = drove
	tc.tasks = []
	r.set_phase(5)                                        # no winner: view 3 copies the GameCamera's view at its first frame
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	r.victory_view = RoundFlow.VIEW_DRAW
	m.wf(game + 0x50, 123.0)
	c.step()
	check(m.f32(tc.d.view(ThrowCamera.ORBIT_VIEW) + 0x50) == 123.0 and m.f32(game + 0x50) != 123.0,
			"a slot reads the GameCamera of the frame before (%f, then %f)" % [m.f32(tc.d.view(ThrowCamera.ORBIT_VIEW) + 0x50), m.f32(game + 0x50)])
	r.victory_view = 0
	r.set_phase(1)
	c.step()
	check(c.victory_cam == 0, "the bout's cameras back")
