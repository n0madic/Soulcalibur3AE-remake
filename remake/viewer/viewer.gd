class_name BoutViewer
extends Node3D
## Phase 1 static viewer (docs/08-remake-plan.md section 5): one stage, one fighter, its motion clips.
## Assets come from `make assets` (tools/convert.py) and are copied to res://assets/.
##
## Keys: Left/Right = previous/next clip, R = root motion on/off, G = 2 m ruler, Space = pause, F = spring physics on/off,
## W = stage wind on/off, A = stage animation on/off, C = camera back on the fighter, , / . = previous / next fighter and [ / ] = previous /
## next stage among the glb files in res://assets (engine/viewer_catalog.gd; the scene reloads and keeps the camera), - / = (or PageUp / PageDown) = start the
## previous / next motion id of the fighter's table (with Shift: the first motion of the previous / next bank).  Mouse: left drag = orbit, right / middle drag or Shift + left drag = pan, wheel = zoom.
## Trackpad: two-finger scroll = pan, pinch = zoom.
## Command line (after `--`): viewer/viewer_args.gd (ViewerArgs: the flags of the bout and the viewer's own).  A scene that
## starts a bout hands it over in `next_bout` (BoutSetup, merged with the command line's by BoutSetup.resolve); a flow's
## bout (BoutSetup.flow: the arcade's game, the Legend run) leaves the match's result in `flow_result` and returns there.
##
## Motion-script VM (remake/engine/motion_vm.gd, docs/07 section 6): when the motions glb carries `extras.sc3_kh11` the
## fighter runs its motion scripts like the game: one 1ST-task tick per 1/59.94 s (remake/engine/fighter_motion.gd) with the
## keyboard as its pad (arrows = the screen's directions; Z / X / C / V = A / B / K / G), the pose layers
## blended by remake/engine/fighter_pose.gd, the position and facing from the fighter object.  The other fighter (P2, `--p2`,
## remake/viewer/fighter_rig.gd) stands at the other start point and runs the same VM in the same bout (remake/engine/bout.gd:
## the world step's body push, hit detection, contact pass and hit reaction between the two, the rounds of RoundFlow; the HUD
## shows both lives, the clock and the round); it has its pose, springs, light, face, fingers, weapon mechanisms, effects, SE
## sounds and voices (SE side 1).  The common motions (banks 1..3) come from res://assets/motions_0000.glb.
##
## Spring physics (remake/engine/swing.gd): one engine pass per 1/59.94 s after the clip pose, like the arcade game, with
## the stage wind of that frame at the fighter's position (remake/engine/wind.gd, the stage glb's `extras.sc3_wind`, bout scale,
## the ring-edge level of the collision polygon under the fighter for the WindRing updraft, the wind gust of each clip's attack when its active window opens, plus the gusts of `--enbu`); the floor
## height is the game's floor query on the stage's collision table (StagePush.floor_at).  The fighter starts where the game puts that side in round 1 of a bout
## (remake/engine/start.gd: the stage start record of the stage id of the glb's a4 slot, FUN_001aef88), on the highest floor
## of three probes 0.1 m around the point on the collision table (FUN_001c2980), facing the opponent.  The game never
## jumps a pose (its motions chain and blend); when the viewer loops a clip or switches clips it resets the physics like the
## engine's reset (10 passes on the new pose) instead of letting the springs swing out of the jump.
## Stage animation (remake/engine/stage_anim.gd, the stage glb's `extras.sc3_stage_anim`): one frame per 1/59.94 s moves and
## fades the stage nodes (rocking ships, gears, clock hands, camera zones and fades, occluders between the camera and the fighter);
## remake/engine/stage_tex.gd (`extras.sc3_stage_tex`) scrolls the UVs, steps the sprite sheets and the texture flip-books;
## remake/engine/stage_shade.gd (`extras.sc3_light`) lights the stage's vertices like VU1 with the block of light channel 0;
## remake/engine/stage_fx.gd (`extras.sc3_stage_fx`) runs the stage effect objects (lens flares).
## remake/engine/stage_glow.gd and stage_haze.gd (`extras.sc3_stage_filter`) draw the screen filters of node record kind 6.
## The bout's parts of their own: the sounds (`audio`, viewer/bout_sound.gd), the game's cameras (`cameras`,
## viewer/bout_cameras.gd) and the battle load's screen and VS scene (`loading`, viewer/battle_load_view.gd).

const STAGE := "res://assets/stage_0102.glb"
const FIGHTER := "res://assets/fighter_0008.glb"
const MOTIONS := "res://assets/motions_0608.glb"
## EnbuWind sample bones (engine index -> name; the same in every CHAR model).
const ENBU_BONES := {7: "te_r", 11: "te_l", 15: "ashi_r", 19: "ashi_l", 21: "buki_1", 22: "buki_2"}
const TICKS := 59.94                # motion frames per second (attack windows are in frames)
const F_VARIANT := 0x232e            # fighter: the variant k (sc3_player_set_fighter, ShadowRS's records)
## VM ticks per rendered frame at most: a bout whose tick is slower than the game's frame runs slower than the game.  2, not 4:
## with a tick slower than the frame (an attract bout's fight, README "Speed") both run as many ticks a second, 2 drawing
## twice the frames (when measured at a 20 ms tick: 4 drew 12 frames a second, 2 drew 25, 1 drew 45 but ran 45 ticks).
const MAX_TICKS := 2
const XFADE_LAYER := 2               # the cross-fade's canvas layer: over hud_layer (1), the HUD, the texts and the load screen
## The game draws the stage nodes in draw-stream order (stage-geometry.md 3.2); a growing sorting offset (m) per node keeps that
## order for the transparent layers, which Godot would otherwise sort by distance (sky planes over the asteroids of 0428).  The
## nodes sort by their origins (the rest world's; a moving node's own), so the distance moves a node's key by far less than this.
const DRAW_ORDER_STEP := 1.0e4
const OCC_TARGET_HEIGHT := 1.0          # m above the fighter's point: the occluder target of a viewer without a bout [port convention]

## The bout the viewer's next load runs (null: the command line's alone): a scene's handoff (the select's files, a game's bout,
## a Legend battle) or a stage / fighter switch, which reloads the scene (every system is built in _ready) with the choice and
## the camera.  BoutSetup.resolve merges it with the command line's.
static var next_bout: BoutSetup = null
static var parked := {}                  # what the last flow bout left the views' GameCamera (BoutCamera.park), `eye` the views' last; {}: none yet
static var flow_result := {}             # the last flow bout's: won, time (s), life_scale, life (the human's), end (G_RESULT)
static var _common_table := PackedByteArray()   # `common_table`'s bytes, read once
const SELECT := "res://select/select.tscn"

var command_line := PackedStringArray()   # the flags _ready parses (ViewerArgs); empty: FrameBench.user_args (a test's own)
var player: AnimationPlayer
var clips: PackedStringArray
var clip_index := 0
var root_motion := false
var paused := false
var camera: Camera3D
var ruler: Node3D
var hud: Label
var bench: FrameBench                 # the frame times' benchmark (the environment's SC3_BENCH), else null
var hud_layer: CanvasLayer
var battle_hud: BoutHud                  # the game's battle HUD (bars, marks, timer, names), shown by the round's G_HUD
var training_hud: TrainingHud             # a training bout's CPU mode text (under the battle HUD's frame)
var karma_hud: LegendKarmaHud             # a Legend bout's bonus texts (KARMANBO, under the battle HUD's frame)
var skill_view: BattleTextView            # a Legend bout's skills: the names that acted, the entering fighter's (RoundFlow.skills)
var battle_text_view: BattleTextView      # the battle's big texts (the round call, K.O., the results: RoundFlow.text)
var cam_yaw := 1.4
var cam_pitch := 0.15
var cam_dist := 3.4
var cam_height := 1.0
var dragging := false
var panning := false
var cam_pan := Vector3.ZERO         # camera target offset from the fighter (mouse / trackpad panning)
var cameras := BoutCameras.new(self)   # the game's cameras (--camera=bout / showcase / intro): GameCamera, director, the chain
var cam_target := Vector3.ZERO      # the point the camera looks at (FUN_00135d60 for the stage sounds' mix)
var start_clip := "clip_172"         # a standing guard (motion 157 of 0608): the fighter on its feet
var seek_time := -1.0
var shot_path := ""
var shot_frames := 30               # --shot-frames=N: render frames before the screenshot
var stage_path := STAGE
var fighter_path := FIGHTER
var motions_path := MOTIONS
var weapon_path := ""               # --weapon=res://assets/weapon_NNNN.glb (default: the costume's, WeaponAttach.default_path)
var fighter_pos := Vector3.ZERO
var fighter_yaw := 0.0              # radians about +Y (FightStart.yaw of the side's facing)
var side := 0                       # the bout side of the command line's fighter (--side=2: P2); the other fighter takes 1 - side
var pos_given := false
var shot_wait := 0
const FRAME := 1.0 / 59.94
var swing_on := true
var swing_acc := 0.0
var wind: StageWind                 # a flow's bout: the arcade's one root (GameFlow.wind_root), else the stage's own
var wind_record := {}               # the stage's wind record (sc3_wind; {} none), which rebuilds a flow's root at its stage load
var winds: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # by bout side: the wind of this frame at each fighter (+0xc40)
var wind_frames := []               # the VM ticks' `winds` the springs have not taken yet (_vm_tick, _swing_frame)
var wind_off := false
var enbu_id := -1                   # resource fighter id of the EnbuWind sample points, -1 = off
var enbu_prev := {}
var clip_pos := 0.0                 # animation position of the previous advance (loop detection)
var env_off := false                # --env=off: no gloss pass on the fighters
var light_off := false              # --light=off: the fighters under FighterLight.PLAIN_BLOCK, the stage on its vertex colours alone,
									# no fog, no shadows
var lights: StageLights             # the stage's light list and evaluator (extras.sc3_lights, root-a4.md 4.1)
var side_lights: Array = [null, null]   # ModelLights by bout side (AbyssLights, InfernoLights)
var side_flames: Array = [null, null]   # InfernoFlames by bout side
var effect_lights: EffectLights     # the effect lights on that list and the fighters' light dimming (1007 .. 1019, the sparks)
var stage_shade: StageShade         # the stage's VU1 vertex lighting (extras.sc3_light, stage-geometry.md 4.2)
var shadows := ShadowVolumes.new()  # the fighters' shadow volumes (ShadowRS, docs/05 3 "Shadows")
var shadow_pass: ShadowPass         # their screen pass (made with the world: a viewer freed before it leaks no node)
var arcade_shadows := false        # --arcade-shadows: the camera cuts the volumes as the arcade's hardware does (_shadow_frame)
var shadow_built := [[], []]        # each volume side's (fighter id, resource id, variant) of its build
var light_acc := 0.0
var track_path := ""               # --track=res://assets/track_NNNN.csv: a stage camera track (tools/a4_parse.py track)
var track: Array = []                # [[eye, target]] per frame, blocks back to back
var track_frame := 0
var break_group := -1               # --break=G: a hit on breakable group G in front of the fighter at the stage's first frame
var wall_crack := -1                # --wall=G: crack the breakable walls of group G (StageWalls, as the stage push's wall hit)
var wall_break := -1                # --wall-break=G: break wall group G in front of the fighter
var grass_off := false              # --grass=off: no drifting grass blades (StageGrass)
var cascade_off := false            # --cascade=off: no falling-water streaks (StageCascade)
var splash_at := false             # --splash: the stage's splash at the fighter on the stage's first frame (_splash)
var breath_time := 0.0              # --breath=T: the fighter breathes for T seconds from the stage's first frame (StageBreath)
var ik_off := false                 # --ik=off: forward kinematics only
var attacks_on := true
var attack_frame := -1              # motion frame of the previous physics frame (rising edge of the active window)
var attack_gusts := 0
var stage_anim: StageAnim
var stage_tex: StageTex
var stage_fx: StageFx
var stage_fx_node: Node3D               # StageFx's meshes (its flares' CanvasLayer beside them), drawn from the stage shown (_fx_drawn)
var background: StageBackground       # the frame's two-colour background (light table +0x1650 / +0x165c)
var stage_glow: StageGlow             # type-1 screen filter (soft glow)
var stage_haze: StageHaze             # type-2 screen filter (distortion grid)
var world_env: WorldEnvironment
var p2_point := Vector3.ZERO           # the other fighter's position (its start until the bout runs)
var p2_yaw := 0.0                      # its start facing (radians)
var p2_path := ""                      # --p2=res://assets/fighter_NNNN.glb: the other fighter (default: the same one)
var p2_motions := ""                   # --p2-motions=: its motions glb (default: the catalog's, or the fighter's own)
var p2_weapon := ""                    # --p2-weapon=: its weapon glb (default: the costume's)
var weapon_words := []                 # a flow's bout: each side's +0x235a / +0x235c after the load (GameFlow.load_weapon_words)
var p2_pad := 0                        # --p2-pad=0x200: the other fighter's held pad bits (default none)
var p2_record: PadRecord = null        # --p2-pad=<file>: its pads tick by tick (PadRecord, the second word of each line)
var pad_log: PadRecord = null          # --record-pads=<file>: both sides' pads of every tick
var pad_log_path := ""
var flow_scene := ""                   # the flow to return to once the match is over (BoutSetup.flow)
var legend_stats := []                 # --legend=: [the human's, the computer's] STR, DEX, VIT, LUC (Bout.legend), empty: no
var game_mode := -1                    # a flow's bout: the game mode (BoutSetup.mode, Bout.set_mode); -1: the bare bout's
var start_phase := -1                   # --phase=N: the bout's phase machine starts at phase N (1: the round's intro and call)
var battle_kind := 0                   # a flow's bout: the battle kind (BoutSetup.battle_kind: 1 / 2 the attract bouts)
var boss := 0                          # the attract's Legend boss bout: its rank 1 .. 3 (BoutSetup.boss) and record (boss_record)
var boss_record := {}
var humans := [true, true]             # a flow's bout: the sides the keys drive (BoutSetup.humans); a computer side takes none
var ending_scene := 0                # a flow's last Standard battle: its ending's a3 scene (BoutSetup.ending: 0x4b / 0x4c, EndingScene), 0 none
var exhibition := 0                  # --exhibition: the martial-arts demo's a3 scene (EndingScene.SCENE_DEMO_VERSUS), 0 none
var demo_id := -1                    # --demo / BoutSetup.demo: the demonstration's fighter id (game mode 10, EnbuDemo), -1 none
var run_in := {}                       # a flow's bout: the run's clock, score and battle (BoutSetup.run, Bout.set_run / set_battle)
var training: Training = null          # a flow's training bout: the game's Training (BoutSetup.training, Bout.set_training)
var settings: OperatorSettings = null  # a flow's bout: the operator's settings (BoutSetup.settings, Bout.set_settings / match_setup)
var continuing := -1                   # a flow's bout after a continue: the side that continued (BoutSetup.continuing), -1 none
var incumbent := -1                    # a flow's versus bout: the side holding the cabinet (BoutSetup.incumbent, Bout.set_incumbent)
var versus_in: Array = []              # a flow's bout: each side's versus record (BoutSetup.versus, Bout.set_versus)
var legend_hud := {}                   # a Legend bout: its HUD panel's data (BoutSetup.legend_hud, BoutHud.legend)
var pick_counters: Array = Roster.no_picks()   # a bare bout's recent random fighters (`_picks`: a game's are GameFlow.pick_counters)
var curtain_view: CurtainView         # phase 0xa's curtain of a bout outside the arcade (RoundFlow.own_curtain), null until one runs
var xfade_view: CrossFadeView         # a bout outside the arcade's game: its round's cross-fade (the arcade draws GameFlow's)
var common_kh11 := PackedByteArray()   # the common KH11 (a5/0000 chunk 0, `common_table`)
var stage_light_table := PackedByteArray()   # the stage's light table (extras.sc3_lights), back at the load's end
var legend_enter := 1                  # a Legend bout: 1 when the human side enters too (BoutSetup.legend_enter, RoundFlow)
var legend_screens: LegendFlow            # a Legend run's bout: phase 5's result task (`_result_task`)
var legend_need := 0                   # a Legend bout: the EXP the run still needs for its record (BoutSetup.legend_need,
                                       # LoadHelp.need_of: the battle-8 help text)
var loading := BattleLoadView.new(self)   # a game's new battle: the load's screen, its VS scene and its tasks' sprites and windows
var pad_tick := 0                      # the bout's ticks (the record's line)
var bout: Bout                         # both fighters' memory, VM, world step and rounds (remake/engine/bout.gd)
var rig: FighterRig                    # the command line's fighter: its model, pose, springs and light (remake/viewer/fighter_rig.gd);
                                       # the camera, the wind, the clip browser and the switches of one fighter follow it
var rigs: Array[FighterRig] = []       # a bout's sides (index = bout side, 0 = P1): `rig` at `side`, the other fighter (--p2) at 1 - side
var fxs: Array[FighterFx] = [null, null]    # each side's effect commands (floor smoke, weapon trails); side 0's also takes the
                                            # gimmick objects' smokes and both fighters' step dust
## The floor queries on the stage's collision table (start placement, springs, effects, grass, breakables, ring-edge level, the
## throw camera); without a table the game's flat stand-in (FUN_001bea68).
var floors := FightStart.table_floors(PackedByteArray())
var filter_off := false             # --filter=off: no screen filter (the glow of node record kind 6)
var stage_anim_on := true
var stage_acc := 0.0
var stage_time := 0.0
## A flow bout's battle load holds the stage's clocks (_stage_clock): its node records' tasks until the stage load's case 3
## (stage_fx.waiting, _stage_in), its model's draw (transform stream, flip-books, UV animations) until the stage is shown
## (BattleLoad.stage_shown); each VM tick before holds one stage step of its frame (frame_steps: one a tick).  Both come a tick
## after the load reaches them (`stage_due`, `stream_due`), with the fighters' step of that frame.
var stage_held := 0
var stage_due := false
var stream_waiting := false
var stream_held := 0
var stream_due := false
var collision_table := PackedByteArray()   # the stage's raw collision table (extras.sc3_collision_table): the stage push
var fx_off := false                 # --fx=off
var look_off := false               # --look=off: no upper-body / head look (FighterPose.look)
const BREATH_COMMAND := 49           # motion-script command 49: breath vapour (formats/stage-geometry.md 3.3)
var eyes_off := false               # --eyes=off: the face bones keep the clip pose (no FacePose)
var grass_pool: GrassPool           # the particle pool "Grass" (FUN_002813a8: the steps on grass)
var sparks: HitSparks               # the hit sparks (FUN_001dc878 from the defender's 2ND task) on the shared effect group
var effect_objects: EffectObjects   # their shock waves and spark meshes (the same group)
var command_fx: CommandFx           # the motion scripts' effect commands 5000 .. 6015 and 6027 (the same group)
var warp_view: FrameWarpView        # command 5015's lens and rings over the 3D frame
var vm_frames := 0                  # VM ticks (the frame counter DAT_00399590 of the blast gate)
var last_blast := [-1000, -1000]    # per side: the frame of its last WindLBom blast (DAT_0053e7f0[side])
const BLAST_GAP := 0x3c
var wall_hit_at := false            # --wall-hit: one at the fighter, its wall behind it
var twister_at := false             # --twister: one at the fighter's point
var face_off := false               # --face=off: no expressions (FaceCtl's layers) or smoothing on the face bones
var hands_off := false              # --hands=off: the fingers keep their rest pose (no HandPose)
var stage_sound: StageSound         # the stage's looped sounds, slots and sound objects (type 68)
var audio := BoutSound.new(self)    # the bout's sounds: the SE pool, the narrator, voices, key-ons, the stage's loops, the BGM
var voice_at := []                  # --voice=I[,V]: voice line I (variant V) once the face controller is active
var mech_off := false               # --mech=off: the mechanism bones keep their rest pose (no WeaponMech)
var mech_values := []               # --mech=S,P: the script values 35 / 36 = S (scissors) and 37 / 38 = P (spins) every tick
var glares := []                    # both sides' weapon glare (WeaponGlare, null without glare records), after the VM's set-up
var glare_off := false              # --glare=off: no weapon glare in the bout
var glare_ticks := 0                # game ticks since the glare's last frame (_vm_tick counts, _glare_frame steps)
var glare_requests := []            # per tick since then: FUN_001e1c20's switches (fighter -> on, MotionVM.glare_switch)
var forced_values := {}             # --value=I,V (repeatable): status value I held at V every tick (e.g. 4,1: Ivy's whip mode)
var expression_id := -1             # --expression=N: FUN_001d40b8(f, N, by command) at the start
var hitbones_on := true             # --push=off: no world step (Bout.world_step: push, hits, 2ND tasks, round)
var legs_off := false               # --legs=off: no foot plant / leg IK of the ground pass (LegIK)
var ring_levels := [0, 0]           # without a bout (which keeps DAT_00425d98): by side, set by the polygon under it unless 15 (keep)
var swing_resets := 0
var stage_smokes := 0               # the gimmick objects' smokes handed to FighterFx (_stage_smokes)
var stage_setups := 0               # the rounds' stage set-ups (RoundFlow.on_stage_setup)
var stage_steps := 0                # the frames the stage's tasks ran (_stage_frame)
var stream_steps := 0               # the frames its model's draw ran the transform stream
var vm_on := true                   # --vm=off: the clip browser
var vm_acc := 0.0
var start_motion := -1              # --motion=ID
var motion_pick := -1               # the motion last started with PageUp / PageDown (-1: none yet)
var pad_hold := 0                   # --pad=...: inputs held from the start
var pad_frames := -1                # --pad-frames=N: release the held inputs after N VM ticks (-1: never)
const FX_PACK := "res://assets/fx_0000.glb"


func _init() -> void:
	audio.breathe = _breathe


func _ready() -> void:
	var handoff := next_bout
	var s := BoutSetup.resolve(ViewerArgs.parse(command_line if not command_line.is_empty() else FrameBench.user_args(), self),
			handoff)
	if shot_path != "":
		Pad.unplug(get_viewport())
	if handoff == null:
		ViewerArgs.default_files(s)
	_apply_setup(s, handoff != null)
	if demo_id >= 0:                                     # FUN_001afa00(4, 1, 10, ..): game mode 10, kind 5 (the console's 4)
		game_mode = EnbuDemo.MODE
		battle_kind = EnbuDemo.KIND
	if flow_scene != "" or exhibition != 0 or demo_id >= 0:   # a flow's bout, a demo: the game's camera, no viewer HUD or ruler
		cameras.bout_cam_on = true
		side = 0                                         # the game sets their sides (`fighter` P1; the demonstration's P2 absent)
	elif training:                                       # --training: the command line's fighter the human, on its side
		humans = [side == 0, side == 1]
	_setup_world()
	if flow_scene != "" or exhibition != 0 or demo_id >= 0:
		ruler.visible = false
		hud.visible = false
	audio.load_banks()                                  # the converted SE banks (tools/se_export.py), when present
	var stage := (load(stage_path) as PackedScene).instantiate()
	apply_gs_blend(stage)
	add_child(stage)
	var stage_root: Node = stage if stage.name == "stage" else stage.find_child("stage", true, false)
	var stage_extras: Dictionary = stage_root.get_meta("extras", {}) if stage_root else {}
	order_stage_nodes(stage_root, stage_extras.get("sc3_stage_anim", {}))
	stage_anim = StageAnim.new(stage_extras.get("sc3_stage_anim", {}))
	cameras.intro_track = Marshalls.base64_to_raw(str(stage_extras.get("sc3_intro_track", "")))
	stage_anim.stage_id = _stage_id(stage_path)
	stage_anim.stage_layout = maxi(FightStart.stage_of_path(stage_path).y, 0)
	stage_anim.bind(stage_root)
	stage_tex = StageTex.new(stage_extras.get("sc3_stage_tex", {}))
	stage_tex.bind(stage_root)
	stage_tex.link(stage_anim)
	stage_shade = shade_stage(stage_root, stage_extras, stage_tex)   # after StageTex: env passes keep theirs
	stage_fx = StageFx.new(stage_extras.get("sc3_stage_fx", {}), _stage_id(stage_path))
	stage_fx_node = Node3D.new()
	stage_fx_node.name = "stage_fx"
	add_child(stage_fx_node)
	stage_fx.bind(stage_fx_node)
	var fx := FighterFx.new(stage_fx.smoke, _stage_id(stage_path), 0, stage_fx, self)   # side 0's
	fx.aura_of = func() -> int: return bout.round.aura_of(MotionVM.P1) if bout else -1   # the Legend aura, live
	fxs[0] = fx
	if ResourceLoader.exists(FX_PACK):                 # the effect texture set (a2/0000): the weapon trails' sprites
		var pk := (load(FX_PACK) as PackedScene).instantiate()
		var pack: Array = WeaponTrail.load_pack(FighterFx.fx_pack(pk))
		fx.fx_sprites = pack[0]
		fx.fx_palettes = pack[1]
		pk.free()
		if fx.fx_sprites.is_empty():
			push_warning("%s has no sc3_fx_pack: the weapon trails and sprites are not drawn" % FX_PACK)
	else:
		push_warning("no %s: the weapon trails and sprites are not drawn" % FX_PACK)
	grass_pool = GrassPool.new(GameRng.seeded(0), fx.fx_sprites.get(GrassPool.SPRITE))   # the "Grass" pool, sprite 37
	if grass_pool.tex:
		grass_pool.mesh = stage_fx._quad_mesh(self, grass_pool.tex, true)
	background = StageBackground.new(Marshalls.base64_to_raw(stage_extras.get("sc3_lights", {}).get("table", "")))
	background.bind(world_env.environment)
	stage_glow = null if filter_off else StageGlow.from_filters(stage_extras.get("sc3_stage_filter", []))
	if stage_glow:
		stage_glow.mark(stage_root, stage_extras.get("sc3_glow_mask", {}))
		stage_glow.mark_env(stage_tex)
		GammaFrame.add_before(camera, stage_glow)       # on the frame buffer's values, then their decoding
	if track_path != "":
		track = load_track(track_path)
	stage_haze = null if filter_off else StageHaze.from_filters(stage_extras.get("sc3_stage_filter", []))
	if stage_haze:
		GammaFrame.add_before(camera, stage_haze)       # on the frame buffer's values, then their decoding
	wind_record = stage_extras.get("sc3_wind", {})
	if flow_scene != "":                                  # the game's one root, which the record rebuilds at the stage load
		wind = StageRun.arcade_root()                     # (_stage_in); until then it blows as the scene before left it
		if wind == null:                                  # outside the arcade: a new root (sc3_wind_root_create)
			wind = StageWind.new_root()
	else:
		wind = StageWind.new(wind_record, 0, false, game_mode)
	if audio.sound:
		audio.sound.stage = String(stage_extras.get("sc3_sound", {}).get("bank", ""))
	var fx_objs: Array = stage_extras.get("sc3_stage_fx", {}).get("objects", [])
	stage_sound = StageSound.new(_stage_id(stage_path), fx_objs.filter(func(o): return int(o.type) == StageSound.TYPE),
			stage_fx.model_mats)
	stage_fx.stage_sound = stage_sound
	stage_anim.sound_slots = stage_sound.slots
	collision_table = Marshalls.base64_to_raw(stage_extras.get("sc3_collision_table", ""))
	floors = FightStart.table_floors(collision_table)
	if wind_off:                                          # DAT_00419e10, a global switch: a flow's root keeps what it had
		wind.enabled = false
	if not pos_given:
		var start := start_placement(side)
		fighter_pos = start.pos
		fighter_yaw = start.yaw
	var other := start_placement(1 - side)                       # the other fighter's start
	p2_point = other.pos
	p2_yaw = other.yaw
	ruler.position = fighter_pos + Basis(Vector3.UP, fighter_yaw).x * 0.9
	var unarmed := demo_id >= 0 and weapon_path == "" and EnbuDemo.weapon_of(demo_id) == EnbuDemo.UNARMED      # Olcadan's kata
	rig = FighterRig.new(fighter_path, motions_path, self, ik_off, weapon_path, not unarmed)
	rig.node.position = fighter_pos
	rig.node.rotation.y = fighter_yaw
	rig.side = side
	rig.eyes_off = eyes_off
	rig.face_layers_off = face_off
	if unarmed and not rig.kh11.is_empty():
		rig.kh11["weapon_words"] = EnbuDemo.UNARMED_WORDS
	elif weapon_words.size() == 2 and not rig.kh11.is_empty():
		rig.kh11["weapon_words"] = weapon_words[side]
	player = AnimationPlayer.new()
	rig.node.add_child(player)
	player.root_node = NodePath("..")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_load_motions()
	clip_index = maxi(0, clips.find(start_clip))
	_play()
	_setup_vm()
	if rigs.is_empty():                                  # without the VM the command line's fighter alone
		rigs = [rig]
	if bout:                                             # the game's one state of each generator: the bout's
		share_rng(bout.vm.rng)
	_advance(0.0)
	_update_root()
	if not rig.setup_swing():                            # without the fighter's springs neither side's run
		swing_on = false
	for r in rigs:                                       # the other fighter's springs (under --swing=off too: F turns them on)
		if r != rig:
			r.setup_swing()
	_setup_fighter_env()
	_setup_lights(stage_extras)
	if swing_on:
		_swing_settle()
	if seek_time >= 0.0:            # play up to the requested time with the physics running, frame by frame
		var t := 0.0
		while t + FRAME <= seek_time + 1e-9:
			_advance(FRAME)
			_update_root()
			_check_loop()
			if swing_on:
				_swing_frame()
			t += FRAME
		paused = true
	_update_camera()
	if stage_anim_on:
		_stage_frame(0.0)
		var t := 0.0
		while t + FRAME <= stage_time + 1e-9:
			_stage_frame(FRAME)
			_light_frame()                              # the lights run with the stage (faders, the lightning's LgtLight)
			t += FRAME
	_light_frame()
	bench = FrameBench.from_env(self)


## The draw flags of fighter `f` on its scene `node`: the body (+0x2334) and the weapon (+0x2338) apart (FighterRig.show_drawn).
## A side without a model (+0x2340 0: Bout.absent, the demonstration's P2) draws nothing whatever its flags say: the game has no
## model there to draw, the port keeps one.  Regression: the battle load's end shows every fighter (FUN_001e1c28 on both), and
## the demonstration's absent P2 lay on the stage.
func _show_drawn(node: Node3D, f: int) -> void:
	var model := bout.m.s32(f + BattleLoad.F_LOADED) != 0
	FighterRig.show_drawn(node, model and bout.m.s32(f + RoundFlow.F_SHOWN) != 0,
			model and bout.m.s32(f + RoundFlow.F_WEAPON_SHOWN) != 0, FighterMotion.words_off(bout.m, f))
	RoundFlow.model_word(bout.m, f, bout.vm.gs16(BattleLoad.G_PROFILE))


## The bout `s` (BoutSetup.resolve) on the viewer's members: its files and its flow's fields; the kind of bout where `s` sets
## it, else the member's (its default, or what a test set); a `handed` bout (a handoff) also stands the fighter at the stage's
## start and plays the clip from its beginning, and takes a switch's camera.
func _apply_setup(s: BoutSetup, handed: bool) -> void:
	stage_path = s.stage
	fighter_path = s.fighter
	motions_path = s.motions
	weapon_path = s.weapon
	p2_weapon = s.p2_weapon
	weapon_words = s.weapon_words
	if s.p2 != "":
		p2_path = s.p2
	if s.p2_motions != "":
		p2_motions = s.p2_motions
	if s.mode >= 0:
		game_mode = s.mode
	if not s.humans.is_empty():
		humans = s.humans
	if not s.legend.is_empty():
		legend_stats = s.legend
	if s.exhibition != 0:
		exhibition = s.exhibition
	if s.demo >= 0:
		demo_id = s.demo
	if s.training:
		training = s.training
	flow_scene = s.flow
	battle_kind = s.battle_kind
	run_in = s.run
	settings = s.settings
	ending_scene = s.ending
	boss = s.boss
	boss_record = s.boss_record
	continuing = s.continuing
	incumbent = s.incumbent
	versus_in = s.versus
	legend_enter = s.legend_enter
	legend_need = s.legend_need
	legend_hud = s.legend_hud
	if settings:                                          # the voice set follows the board's language (DAT_00419e40)
		audio.english = settings.english()
	if not handed:
		return
	if s.has_camera:                                      # the select leaves the camera at its default
		cam_yaw = s.cam_yaw
		cam_pitch = s.cam_pitch
		cam_dist = s.cam_dist
		cam_height = s.cam_height
		cam_pan = s.cam_pan
	pos_given = false
	seek_time = -1.0


## The operator's settings a bout runs with: the flow's `s`, else the defaults on the board language of the voice set the viewer
## plays (`--lang`), so the voice flag DAT_00419e40 that query 0x5b reads matches the voice banks.
static func bout_settings(s: OperatorSettings, english_voice: bool) -> OperatorSettings:
	if s:
		return s
	var d := OperatorSettings.new()
	if not english_voice:
		d.area = OperatorSettings.AREA_JAPAN
	return d


## Switch to the next / previous fighter (`kind` "fighter_") or stage ("stage_") of the assets folder and reload.  False when
## there is nothing else to switch to or this is not the running scene (the tests build the viewer by hand).
func switch_to(kind: String, by: int) -> bool:
	var dir := "res://assets"
	var paths := ViewerCatalog.list(dir, kind)
	var current := fighter_path if kind == "fighter_" else stage_path
	var next := ViewerCatalog.step(paths, current, by)
	if next == current:
		return false
	var s := BoutSetup.files(next if kind == "stage_" else stage_path, next if kind == "fighter_" else fighter_path,
			ViewerCatalog.motions_of(next, dir) if kind == "fighter_" else motions_path, weapon_path if kind != "fighter_" else "",
			p2_path, p2_motions, p2_weapon)
	s.has_camera = true
	s.cam_yaw = cam_yaw
	s.cam_pitch = cam_pitch
	s.cam_dist = cam_dist
	s.cam_height = cam_height
	s.cam_pan = cam_pan
	if flow_scene != "":                                  # a flow's bout keeps its way back, its mode and its Legend stats
		s.flow = flow_scene
		s.legend = legend_stats
		s.mode = game_mode
		s.battle_kind = battle_kind
		s.humans = humans
		s.run = run_in
		s.ending = ending_scene
		s.training = training
		s.settings = settings
	next_bout = s
	return is_inside_tree() and get_tree().current_scene == self and get_tree().reload_current_scene() == OK


## - / = and PageUp / PageDown: start the next / previous motion id of the fighter's table on channel 0 (like --motion), counted from the last picked one
## (the running motion before the first pick); `bank` jumps to the first motion of the next / previous non-empty bank.
## Returns the started id, -1 without the VM.
func pick_motion(by: int, bank := false) -> int:
	if not vm_on or rig.fm == null:
		return -1
	var ids := rig.fm.motion_ids()
	if ids.is_empty():
		return -1
	var cur := motion_pick if motion_pick >= 0 else rig.fm.motion(0) & 0xffff
	var i := ids.find(cur)
	if bank:
		var starts: Array[int] = []                      # the first index of each non-empty bank
		var j := -1                                      # the bank holding `cur`
		for k in ids.size():
			if k == 0 or ids[k] >> 12 != ids[k - 1] >> 12:
				starts.append(k)
			if k == i:
				j = starts.size() - 1
		i = starts[posmod(j + by, starts.size())] if j >= 0 else starts[0 if by > 0 else -1]
	elif i < 0:
		i = 0 if by > 0 else ids.size() - 1
	else:
		i = posmod(i + by, ids.size())
	motion_pick = ids[i]
	rig.fm.start(motion_pick)
	return motion_pick


## The stage nodes in their draw-stream order (DRAW_ORDER_STEP), each one's blended draws in theirs: Godot sorts the transparent
## surfaces of one instance by the instance's depth alone, in an order that changed with whatever else was drawn, so the
## layers of every node but a skinned one (StageAnim rebuilds its surfaces whole) become instances of their own (DrawLayers,
## its slot `stage_unit`; StageGlow's passes follow them in it).  Before StageAnim.bind and the binders of the materials.
static func order_stage_nodes(stage_root: Node, anim: Dictionary) -> void:
	var nodes: Array = anim.get("nodes", [])
	for i in nodes.size():
		var mi := stage_root.find_child(nodes[i].name, false, false) as GeometryInstance3D
		if mi == null:
			continue
		mi.sorting_use_aabb_center = false
		mi.sorting_offset = i * DRAW_ORDER_STEP
		var unit := DrawLayers.stage_unit(mi.sorting_offset, DRAW_ORDER_STEP)
		mi.set_meta(DrawLayers.STEP_META, unit)
		DrawLayers.split(mi, unit, nodes[i].get("late", []))
		for layer in mi.get_children():
			if layer.has_meta(DrawLayers.META):
				var section := int(nodes[i].get("section", 0))
				layer.set_meta(DrawLayers.SECTION_META, section)
				if section == FighterLight.TABLE_SECTION:          # among the effects, by the depth of what it draws
					(layer as MeshInstance3D).sorting_offset = 0.0
					(layer as MeshInstance3D).sorting_use_aabb_center = true


## The stage's VU1 vertex lighting (StageShade, extras.sc3_light) on the stage under `stage_root`, after StageTex (its env
## passes keep their own), and the pictures its layers that read the frame draw from (StageUnder).
static func shade_stage(stage_root: Node, stage_extras: Dictionary, tex: StageTex = null) -> StageShade:
	var shade := StageShade.of(stage_extras)
	if stage_root:
		shade.bind(stage_root)
		StageUnder.bind(stage_root, stage_extras.get("sc3_stage_under", []), shade, tex)
	return shade


## The GS blends glTF cannot express on the materials of the stage under `node` (FighterLight.gs_blend, by the name's suffix,
## tools/sc3_gltf.py stage_material).
static func apply_gs_blend(node: Node) -> void:
	var mi := node as MeshInstance3D
	var mesh := mi.mesh as ArrayMesh if mi else null
	if mesh:
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as BaseMaterial3D
			if mat == null:
				continue
			if mat.resource_name == "stage_untextured_blend":      # a blended draw without a texture bind (0291's rings)
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			FighterLight.gs_blend(mat)
	for c in node.get_children():
		apply_gs_blend(c)


## The clip browser's player (--vm=off) on the fighter's clips: a copy of its motions glb's library, every clip looped.  The
## motion file has the fighter's node tree (same names), so its tracks resolve against the fighter scene.
func _load_motions() -> void:
	var lib := rig.lib.duplicate(true) as AnimationLibrary
	for n in lib.get_animation_list():
		lib.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	FighterPose.mute_locals(lib)
	player.add_animation_library(&"", lib)
	clips = player.get_animation_list()


## The stage objects, the wind, the fighters' effects and the step dust draw from `shared` (the bout's GameRng: the game's one
## state of each generator, stage-geometry.md 3.1 "Random numbers"); their load drew from their own.
func share_rng(shared: GameRng) -> void:
	for o in [stage_anim, stage_fx, stage_sound, stage_haze, wind, fxs[0], fxs[1]]:
		if o:
			o.share(shared)
	if grass_pool:
		grass_pool.rng = shared
	if bout and bout.world and bout.world.feet and fxs[0] and not fx_off:
		bout.world.feet.smokes = fxs[0]                  # FUN_0029e558 makes its smokes as it draws


## The motion-script VM (FighterMotion) and its pose (FighterPose) when the motions glb carries extras.sc3_kh11.
## The common KH11 (a5/0000 chunk 0), whose motion 0 the battle load's VS set-up starts (BattleLoad._vs_setup: each fighter's
## VS pose): select_motions.glb carries it (extras.sc3_kh11.table, tools/sc3_gltf.py); motions_0000.glb has the common clips
## alone.  Read once; empty without the file.  Regression: the viewer read it from motions_0000.glb, got nothing, and every
## flow bout's load ran the fighter's own motion 0 instead of its VS pose (the demonstration's kata on the VS screen, its
## sounds played again as the kata started).
static func common_table() -> PackedByteArray:
	if _common_table.is_empty() and ResourceLoader.exists(SelectView3D.SELECT_MOTIONS):
		var n := (load(SelectView3D.SELECT_MOTIONS) as PackedScene).instantiate()
		_common_table = Marshalls.base64_to_raw(str(SelectView3D._root_extras(n).get("sc3_kh11", {}).get("table", "")))
		n.free()
	return _common_table


func _setup_vm() -> void:
	if not vm_on or rig.kh11.is_empty() or rig.skeleton == null:
		vm_on = false
		return
	if FighterRig.common().is_empty():
		push_warning("no %s: the common motions (banks 1..3) are missing" % FighterRig.COMMON_MOTIONS)
	common_kh11 = common_table()
	bout = Bout.new()
	BattleLoad.map_common(bout.m, common_kh11)            # the battle load's VS set-up runs it
	if game_mode >= 0:
		bout.set_mode(game_mode, battle_kind)
	var sid := FightStart.stage_of_path(stage_path)
	if sid.x >= 0:                                        # FUN_001e9738: the stage id and layout (query 0x73, the music title)
		bout.set_stage(sid.x, sid.y)
	bout.set_settings(bout_settings(settings, audio.english))    # the boot's copy FUN_00203b18 (the voice flag query 0x5b reads)
	bout.stage_table = collision_table
	bout.stage_events = _stage_event
	bout.on_attack = _attack_opens
	bout.legs_on = not legs_off
	var other := _other_rig()
	rigs.assign([rig, other] if side == 0 else [other, rig])
	for r in rigs:                                        # the sides in the bout's order: P1's fighter object first
		r.look_off = look_off
		r.join(bout, fighter_pos if r == rig else p2_point, fighter_yaw if r == rig else p2_yaw)
	rigs[0].set_opponent(rigs[1])                         # a throw plays the other fighter's clips (bank BANK_OPP)
	rigs[1].set_opponent(rigs[0])
	bout.round.place = _place_round
	if flow_scene != "" and GameFlow.current:              # a bout of the arcade's game: the game's BGM (its words are global)
		bout.round.use_bgm(GameFlow.current.bgm)          # and screen fades, its cross-fade (game/arcade.gd draws it)
		bout.round.screen = GameFlow.current.screen
		bout.round.use_xfade(GameFlow.current.xfade)
		GameFlow.current.live_bout = bout
		bout.round.on_match_end = _match_goes_on
	else:
		_xfade_view(bout.round.xfade)
	if stage_sound:                                       # the loop voices' word and gain: the bout's buses (the game's in a game)
		stage_sound.buses = bout.round.bgm.buses
		if audio.sound and flow_scene == "":              # a bare bout has no battle load, whose end keys the loops on
			audio.start_loops()
		elif audio.sound:
			bout.round.on_loops = audio.start_loops
	bout.round.on_stage_setup = func() -> void:          # FUN_0016f538: the broken walls back; the ring-edge level 0 (FUN_001bcb90)
		if stage_anim and stage_anim.walls:
			stage_anim.walls.reset(-1)
		stage_setups += 1
	bout.round.on_effects_clear = func(fi: int) -> void:  # FUN_00210690: a side's effect groups, or 0 the shared ones
		if effect_lights:
			effect_lights.kill_side(bout.m.s8(fi + MotionVM.F_SLOT) if fi != 0 else -1)
		for fx: FighterFx in fxs:
			if fx and fi == 0:
				fx.clear_side(true)
		if sparks and fi == 0:
			sparks.clear()
		if effect_objects and fi == 0:
			effect_objects.clear()
		if command_fx:
			command_fx.clear(bout.m.s8(fi + MotionVM.F_SLOT) if fi != 0 else -1)
		var fx: FighterFx = _fx_of(fi)
		if fx:
			fx.clear_side()
	bout.round.on_voices_clear = func(fi: int) -> void:  # FUN_00278a68 [B03 0x2784b0]: the side's voice sequences
		var vs: VoiceSeq = audio.voices[0 if bout.m.s8(fi + MotionVM.F_SLOT) == 0 else 1]
		if vs:
			vs.stop()
	bout.round.on_reload = _reload
	bout.round.on_shadows = func() -> void: shadow_built = [[], []]   # (`_shadow_frame` builds both sides again)
	bout.round.on_system_sounds = audio.stop_system
	bout.round.on_all_sounds = audio.stop_all
	bout.round.on_side_sounds = func(fi: int) -> void: audio.stop_side(_side_of(fi))
	bout.round.on_standing = func(fi: int) -> void:      # FUN_00211a70: the side's standing effects
		if effect_lights:
			effect_lights.forget_sides()                 # FUN_002046c8
		var fx: FighterFx = _fx_of(fi)
		if fx and not fx_off:
			fx.standing()
	bout.round.on_script_reset = func() -> void:         # sc3_mscript_reset: the dimming's entries
		if effect_lights:
			effect_lights.reset_dims()
	bout.round.narrator_busy = audio.narrator_busy        # FUN_00277f50(1): the narrator's channel still plays its line
	bout.round.replay.host_sink = func(k: int, a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> void:
		rigs[k].replay(a, b, t)
	for r in rigs:
		_side_setup(r)
	audio.voice_words()                                   # FUN_00278230 [B03 0x277c78]: each side's voice word (the bus 13 + side)
	if flow_scene != "" or training:                      # FUN_001af6c8: the player's side, then the run's state in its block
		bout.set_humans(humans)
		if game_mode == GameFlow.MODE_ATTRACT:        # FUN_001b16c0's sides 1 / 2, the boss bout's Legend rank (the PROFILE panels)
			bout.attract_sides(boss, boss_record)
		if incumbent >= 0:                            # versus: DAT_00419dd4, whose opponent the battle load voices
			bout.set_incumbent(incumbent)
		bout.set_versus(versus_in)                    # +0x51e8: the HUD's trophy, the scripts' query 0x51e8
		if run_in.has("clock"):
			bout.set_run(run_in.clock, run_in.stats, run_in.battle)
		elif run_in.has("battle"):                    # the Legend run: its battle n only
			bout.set_battle(run_in.battle)
		if training:                                  # the task TRAINI, then FUN_001a0868 (case 0x1a)
			bout.set_training(training)
		bout.match_setup()                            # FUN_001a0868: the mode's clock, rounds and life rate
		if demo_id < 0:
			bout.enable_ai(humans)                    # the brains and command files; the AI drives the sides without keys
		if run_in.has("final"):                       # the Standard run's final opponent and level adjustment
			bout.set_cpu_run(int(run_in.final), int(run_in.get("adjust", 0)))
	if demo_id >= 0:                                      # the demonstration: P1 a player's side, P2 none (FUN_001afa00's mode 10),
		bout.set_humans([true, false])                    # no brain; the kata, phase 0x14 (EnbuDemo), EnbuWind on its fighter
		bout.absent(1)
		bout.m.w16(MotionVM.P1 + MotionVM.F_ID, EnbuDemo.id_on(bout.m.s16(MotionVM.P1 + MotionVM.F_ID), fighter_path))
		bout.round.arm_demo(EnbuDemo.new(bout.round, MotionVM.P1))
		cameras.demo_slot = 0
		if enbu_id < 0:
			enbu_id = Roster.resource_id(demo_id)
	bout.player_pads(humans, game_eye)             # the keys' sides read the screen's directions, off the last view
	if battle_hud == null and hud_layer:
		battle_hud = BoutHud.new()
		hud_layer.add_child(battle_hud)
		hud_layer.move_child(battle_hud, 0)            # under the viewer's debug label
	if battle_hud:
		battle_hud.round_flow = bout.round
		battle_hud.legend = legend_hud
	if training and training_hud == null and battle_hud:
		training_hud = TrainingHud.new()
		training.eye = game_eye
		battle_hud.add_child(training_hud)
	if battle_text_view == null and hud_layer:
		battle_text_view = BattleTextView.new()
		hud_layer.add_child(battle_text_view)
		hud_layer.move_child(battle_text_view, 1 if battle_hud else 0)   # over the HUD, under the debug label
	cameras.setup()
	_arm_ending()
	glares = [] if glare_off else [WeaponGlare.of_rig(rigs[0]), WeaponGlare.of_rig(rigs[1])]
	for g in glares:                                     # GlareMan of each side's weapon (WEAP chunk 2), world-space meshes
		if g:
			(g as WeaponGlare).attach(self)
	if not legend_stats.is_empty():                      # the Legend mode's bout (game mode 0x1b)
		bout.legend(legend_stats, human_side(), int(legend_hud.get("rank", 0)))
		if flow_scene != "" and LegendFlow.run != null and LegendFlow.out:
			bout.round.on_result_task = _result_task
		bout.karma.eye = game_eye                        # the last frame's view (FUN_0022c5b0)
		if karma_hud == null and battle_hud:
			karma_hud = LegendKarmaHud.new()
			battle_hud.add_child(karma_hud)
		if skill_view == null and battle_text_view:
			skill_view = BattleTextView.new()
			hud_layer.add_child(skill_view)
			hud_layer.move_child(skill_view, battle_text_view.get_index())   # under the battle's big texts
	if exhibition != 0 and not _arm_event(exhibition):  # a martial-arts demo: the scene (BattleLoad's end goes to its phase)
		push_warning("no %s (make assets, make import)" % EndingScene.asset_path(exhibition).get_file())
	if flow_scene != "":                                 # a game's bout, the attract's too (load_attract1.json: the load, then
		bout.round.legend_enter = legend_enter           # phase 1, whose frame 0 gives the demo its infinite life)
		_start_battle()
	elif exhibition != 0:                                # a bare martial-arts demo: the scene from phase 0x19's frame 0
		if bout.round.ending != null:
			bout.round.set_phase(EndingScene.PHASE)
	elif demo_id >= 0:                                   # a bare demonstration from phase 0x14's frame 0
		bout.round.set_phase(EnbuDemo.PHASE)
	elif start_phase >= 0:                               # a bare bout from that phase (its frame 0 runs at the first tick)
		bout.round.set_phase(start_phase)
	for s in bout.sides:                                 # the battle rules' puffs (BattleRules.life_rate) on the side's sprites
		var fx: FighterFx = fxs[s.side]
		if fx and not fx_off and s.task_2nd:
			s.task_2nd.on_puff = func(_f: int, scale: float, set: int, time: int, kind: int, colour: int) -> void:
				fx.puff(scale, set, time, kind, colour)
	if sparks:
		sparks.clear()
	sparks = HitSparks.new(bout.vm)                      # the hit sparks of both defenders (HitReact.on_sparks)
	if effect_objects:
		effect_objects.clear()
	else:
		effect_objects = EffectObjects.new()
	effect_objects.rng = bout.vm.rng                    # the game's one libc state
	effect_objects.on_mesh = cameras.shake_blend
	if command_fx:
		command_fx.clear_all()
	else:
		command_fx = CommandFx.new()
		warp_view = FrameWarpView.new(command_fx.warp)
		add_child(warp_view)
	command_fx.rng = bout.vm.rng
	command_fx.on_mesh = cameras.shake_blend
	command_fx.ground = _ground
	sparks.eye = game_eye
	sparks.on_trail_hit = func(o: int, slot: int) -> void:
		var tfx: FighterFx = _fx_of(o)
		if tfx:
			tfx.trail_hit(slot)
	sparks.sprites.floor_hit = func(a: Vector3, b: Vector3) -> Array: return bout.floors.bounce(a, b) if bout.floors else [-1]
	sparks.on_replay = bout.round.replay.event
	bout.on_script_sparks = sparks.script
	bout.round.replay.on_event = _replay_event
	for s in bout.sides:
		if s.task_2nd:
			s.task_2nd.on_sparks = func(f: int, _group: int) -> void: sparks.dispatch(f)
	if start_motion >= 0:
		rig.fm.start(start_motion)
		_forward_effects()                              # the start script's commands (Bout.step clears them)
		if cameras.throw_cam:
			cameras.throw_commands()
	player.stop()
	for r in rigs:                                      # each fighter's pose before its springs settle, the helper bones with it
		if r.fm.loaded:                                 # an absent side (the demonstration's P2) has no 1ST task to pose it
			r.pose()
		r.defer_helpers = true                          # the ticks' poses leave them for the world slots' pass (_flush_helpers else)


## The other fighter (--p2, its motions --p2-motions, its weapon --p2-weapon; by default the command line's fighter again).
func _other_rig() -> FighterRig:
	var path := p2_path if p2_path != "" else fighter_path
	var mpath := p2_motions
	if mpath == "":
		mpath = ViewerCatalog.motions_of(path, path.get_base_dir()) if p2_path != "" else motions_path
	if not ResourceLoader.exists(path) or not ResourceLoader.exists(mpath):
		push_warning("no %s / %s: the other fighter is this one" % [path, mpath])
		path = fighter_path
		mpath = motions_path
	var other := FighterRig.new(path, mpath, self, ik_off, p2_weapon if path == p2_path else "")
	if weapon_words.size() == 2 and not other.kh11.is_empty():
		other.kh11["weapon_words"] = weapon_words[1 - side]
	return other


## A bout side's controls (FighterRig.setup_controls: the face, the fingers, the weapon's mechanisms; under --face=off the command
## line's fighter keeps its face controller and drops its layers, `face_layers_off`, the other runs without one), its effects
## (side 1's FighterFx on side 0's sprites) and its sounds (BoutSound.side_setup).
func _side_setup(r: FighterRig) -> void:
	var s := r.side
	var fm := r.fm
	r.setup_controls({} if hands_off else FighterRig.hands_extras(), r == rig or not face_off, not mech_off)
	if s == 1 and fxs[0]:
		var fx1 := FighterFx.new(stage_fx.smoke, _stage_id(stage_path), 1, stage_fx, self)
		fx1.aura_of = func() -> int: return bout.round.aura_of(MotionVM.P2) if bout else -1
		fx1.fx_sprites = fxs[0].fx_sprites
		fx1.fx_palettes = fxs[0].fx_palettes
		fx1.share(bout.vm.rng)
		fx1.join(fxs[0])
		fxs[1] = fx1
	_side_files(r)


## What of a side follows its files (a load's and phase 0xa's, `_reload_side`): its effects' ids and trail springs, its sounds.
func _side_files(r: FighterRig) -> void:
	var fm := r.fm
	var fx: FighterFx = fxs[r.side]
	if fx:
		fx.resource_id = bout.m.s16(fm.f + WeaponTable.F_LAYER_ID)
		fx.fighter_id = bout.m.s16(fm.f + MotionVM.F_ID)
		fx.trail_springs = WeaponTrail.bone_springs(r.extras.get("sc3_swing", {}).get("springs", []))
	if side_flames[r.side]:
		(side_flames[r.side] as InfernoFlames).end()
	side_flames[r.side] = InfernoFlames.of_extras(r.extras, bout.vm.rng)
	audio.side_setup(r)


## Phase 0xa's new files (RoundFlow.on_reload): the random fighters of the marked sides drawn (Roster.load_picks, on the picks the
## game remembers), then each side's pack and weapon put on (`_reload_side`).  A pick without its files is drawn again; without
## any the fighter keeps the files it has.
func _reload(sides: Array) -> void:
	var own := [-1, -1]
	for s in 2:
		if sides[s]:
			own[s] = bout.m.s16(rigs[s].fm.f + MotionVM.F_ID)
	var dir := fighter_path.get_base_dir()
	var picks := Roster.load_picks(own, _picks(), bout.vm.rng.mt_float,
			func(id: int) -> bool: return not WeaponAttach.pick_files(id, dir).has(""))
	for s in 2:
		if picks[s] < 0:
			continue
		var files := WeaponAttach.pick_files(picks[s], dir)
		if files.has(""):
			push_warning("no files for the random fighter's pick 0x%x (make import): he keeps the last one's" % picks[s])
			continue
		_reload_side(s, files[0], files[1])


## The recent random fighters of the game this bout belongs to.
func _picks() -> Array:
	if flow_scene != "" and GameFlow.current:
		return GameFlow.current.pick_counters
	return LegendFlow.picks if flow_scene != "" else pick_counters


## Side `s`'s fighter on the pack of the motions glb `motions` and the weapon glb `weapon`, his own body (docs/04 2.2.1 "Olcadan's
## reload"): a new model of the same character with that weapon in the old one's place (the weapon's draws, springs and lights are
## merged into the model at its load, WeaponAttach), on the same fighter object (FighterMotion.new_files).  All of it behind the
## closed curtain; the next phase's round set-up stands him at his start.
func _reload_side(s: int, motions: String, weapon: String) -> void:
	var old := rigs[s]
	var fm := old.fm
	var path := fighter_path if old == rig or p2_path == "" else p2_path
	var r := FighterRig.new(path, motions, self, ik_off, weapon)
	r.side = s
	r.look_off = old.look_off
	r.eyes_off = old.eyes_off
	r.face_layers_off = old.face_layers_off
	r.defer_helpers = old.defer_helpers
	fm.new_files(r.kh11, r.lib)
	fm.hit_shapes(Marshalls.base64_to_raw(str(r.extras.get("sc3_hit_shapes", ""))))
	r.attach(fm)
	rigs[s] = r
	if old == rig:
		rig = r
		player.get_parent().remove_child(player)
		r.node.add_child(player)
		player.remove_animation_library(&"")
		_load_motions()
		clip_index = clampi(clip_index, 0, maxi(0, clips.size() - 1))
	rigs[0].set_opponent(rigs[1])
	rigs[1].set_opponent(rigs[0])
	if bout.round.ending != null:                         # bank 3 is the scene's, which stays loaded
		var ea := EndingScene.assets(ending_scene if ending_scene != 0 else exhibition)
		if not ea.is_empty() and ea.lib != null:
			r.set_event_clips(bout.round.ending.frames, ea.lib, ea.extras)
	r.setup_controls({} if hands_off else FighterRig.hands_extras(), false, not mech_off)
	_side_files(r)
	cameras.load_sets(s)
	r.setup_swing()
	if stage_glow:
		stage_glow.unmark(old.env)
		stage_glow.unmark(old.light)
	if not env_off:
		_rig_env(r)
	_rig_light(r)
	_side_lights(r)
	if not glares.is_empty():
		if glares[s]:
			(glares[s] as WeaponGlare).detach()
		glares[s] = WeaponGlare.of_rig(r)
		if glares[s]:
			(glares[s] as WeaponGlare).attach(self)
	old.node.free()                                       # not queued: its pose callables are done with for this frame
	_show_drawn(r.node, fm.f)


## The run's last battle (BoutSetup.ending: the a3 scene 0x4b / 0x4c): the scene's clips are bank 3 of both fighters (motion and pose),
## the ending armed on the round (RoundFlow.next_round plays it in phase 0x19 when the human wins the match) and its commands on
## the bout's script hook.  Without the scene's glb (`make import`) the match ends as before and the flow goes on to the staff
## roll.
func _arm_ending() -> void:
	if ending_scene == 0 or flow_scene == "" or bout == null:
		return
	if not _arm_event(ending_scene):
		push_warning("no ending_%04d.glb (make import): the run goes on to the staff roll" % ending_scene)


## The a3 scene `scene_id` (EndingScene) armed on the bout: its clips bank 3 of both fighters, its commands on the script hook.
## False without its glb.
func _arm_event(scene_id: int) -> bool:
	var ea := EndingScene.assets(scene_id)
	if ea.is_empty() or ea.lib == null:
		return false
	var e := EndingScene.new(bout.round, scene_id, ea.event)
	for r in rigs:
		r.set_event_clips(e.frames, ea.lib, ea.extras)
	bout.round.arm_ending(e)
	bout.on_event = e.command
	return true


## The match's end in the arcade's game (RoundFlow.on_match_end): true when the flow goes on over this bout (a lost Standard
## battle's continue, GameFlow.runs_on), which then has its result; the viewer stays until the flow's next scene or bout.
func _match_goes_on() -> bool:
	var g := GameFlow.current
	var r := _result()
	if g == null or not g.runs_on(r):
		return false
	g.bout_done(r)
	return true


## A flow's bout is over (the match, or an attract bout by its director): it returns (`_flow_return`); true then.
func _match_ended() -> bool:
	if flow_scene == "" or not (bout.round.match_over or bout.director.over):
		return false
	_flow_return()
	return true


## Phase 5's result task in a Legend run's bout (RoundFlow.on_result_task): BATTLE RESULT over the live victory scene, stepped
## from this tick on (`_vm_tick`).  The match has no winner yet: the side that holds its rounds.
func _result_task() -> Object:
	var r := _result()
	r.winner = bout.round.match_winner()
	r.won = r.winner == human_side()
	legend_screens = LegendFlow.over_bout(hud_layer, r)
	return legend_screens


## The human's side (DAT_00419716): the flow's player's, the command line's fighter with two humans or none (a versus, the attract).
func human_side() -> int:
	return humans.find(true) if humans[0] != humans[1] else side


## The flow that started this bout takes the match's result back (FUN_00301740's inputs: the human side's win, the clock's
## seconds DAT_00419794 [A10 0x419d94], the life and its scale, the round result DAT_0041974a [A10 0x419d4a]; the winner side,
## -1 when an attract bout's director ended it first) and the last frame, which the arcade shows until the flow's next scene.
func _flow_return() -> void:
	flow_result = _result()
	var img := last_picture()
	if img:
		flow_result.image = img
	park_camera()
	var scene := flow_scene
	flow_scene = ""
	next_bout = null
	get_tree().change_scene_to_file(scene)


## The picture on the screen, null where there is none (a headless run).
func last_picture() -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var img := get_viewport().get_texture().get_image()
	return img if img and not img.is_empty() else null


## What this bout leaves the views' GameCamera (`parked`), as its viewer goes.
func park_camera() -> void:
	if cameras.bout_cam and camera:
		parked = BoutCamera.park(bout.m, cameras.bout_cam.cam, GameFlow.TITLE_DIM, GameFlow.TITLE_FLOOR)
		parked.eye = game_eye()


## The match's result as `_flow_return` leaves it (`code`: the result code DAT_00419d0e, GameFlow's versus dispatch reads it;
## `ending`: the run's last battle played its ending scene).
func _result() -> Dictionary:
	var m := bout.m
	var h: int = bout.round.fighters[human_side()]
	return {"won": bout.round.winner == human_side(), "winner": bout.round.winner, "time": bout.round.seconds(),
		"end": m.s16(MotionVM.g(RoundFlow.G_RESULT)), "code": bout.vm.gs8(RoundFlow.G_MATCH_CODE),
		"life_scale": m.f32(h + RoundFlow.LIFE_SCALE), "life": m.f32(h + RoundFlow.LIFE), "run": bout.run_state(),
		"karma": bout.karma.counter if bout.karma else 0, "scored": legend_screens != null,
		"ending": bout.round.ending != null and bout.round.ending.started}


## RoundFlow's placement: round `r` (FUN_001aef88: round 1 at the stage start, later ones around the kept midpoint `mid`), each
## side at its start on the highest floor, facing the other.
func _place_round(r: int, mid: Vector2) -> void:
	var sp := start_placement(0)
	var row: int = sp.row
	if row < 0 and not sp.known:
		return
	var first := r == 1
	var pl: Array = FightStart.place(row, first, mid, -1, -1, battle_kind in [1, 2])
	for k in 2:
		var e: Dictionary = pl[k]
		var at: Vector3 = e.pos
		at.y = start_floor(at)
		var fm := rigs[k].fm
		FightStart.put_side(fm.vm, fm.f, at, e.facing)


## The bout's HUD line: both lives, the round clock, the round and its result (RoundFlow).
const RESULT_NAMES := {1: "K.O.", 2: "PERFECT", 3: "RING OUT", 4: "TIME UP", 0xa: "DOUBLE K.O.", 0xb: "DOUBLE RING OUT", 0xc: "DRAW"}


func _bout_line() -> String:
	if bout == null:
		return ""
	var m := bout.m
	var r := bout.round
	var res: int = m.s16(MotionVM.g(RoundFlow.G_RESULT))
	return "\nP1 %.0f (%d)   P2 %.0f (%d)   time %d   round %d   %s%s" % [m.f32(MotionVM.P1 + RoundFlow.LIFE),
			m.s16(MotionVM.P1 + RoundFlow.WINS), m.f32(MotionVM.P2 + RoundFlow.LIFE), m.s16(MotionVM.P2 + RoundFlow.WINS),
			r.seconds(), bout.vm.gs32(RoundFlow.G_ROUND), RESULT_NAMES.get(res, ""),
			("   match: P%d" % (r.winner + 1)) if r.match_over else ""]


## The command line's fighter's pad: the first keys, joypad and touch controls (and --pad) as raw pad bits.  The ticks read
## the touches as the reader `reader` (each tick its next change, Pad.held); the HUD line shows the bits held now (&"" no
## reader: a reader there would take the ticks' changes, a double tap's let-go between two frames' ticks).
func _pad(reader := &"bout") -> int:
	var p := pad_hold if pad_frames < 0 or vm_frames <= pad_frames else 0
	return p | Pad.held(0, reader)


## One VM tick and its pose: the fighter object's position and facing place the model.
func _vm_tick() -> void:
	vm_frames += 1
	_glare_collect()
	glare_ticks += 1
	glare_requests.append({})
	var m := bout.m
	var fc := BoutCamera.g(ThrowCamera.FRAME_COUNT)
	if m.has(fc, 4):                                      # the game's frame counter DAT_00399590
		m.w32(fc, vm_frames)
	cameras.begin()
	if camera:
		bout.vm.camera_eye = game_eye()                      # look mode 2's target (the render context +0x480)
	var poses := [rigs[0].pose, rigs[1].pose]             # each fighter's pose evaluation, after its motion part
	poses[side] = _held_pose
	var replay := bout.round.replay                       # the K.O. replay: last frame's whole pose into the frame it recorded
	if replay.fresh:
		for k in 2:
			replay.host_frame(k, rigs[k].capture())
	if camera:
		bout.round.replay_eye = game_eye()
	var pad2 := p2_record.pad(1 - side, pad_tick) if p2_record else p2_pad
	pad2 |= Pad.held(1, &"bout")
	var pads := PackedInt32Array([0, 0])
	pads[side] = _pad()
	pads[1 - side] = pad2
	for s in 2:                                           # a flow's computer side takes no keys (the AI drives it), the
		if not humans[s] or demo_id >= 0:                 # demonstration none (its kata reads none; the attract has no player)
			pads[s] = 0
	if pad_log:
		pad_log.add(pads)
	pad_tick += 1
	if wind:                                              # the WindRoot's task, before the fighters' (their points and levels
		var blown := _wind_root()                         # of the frame before)
		if swing_on:
			wind_frames.append(blown)
	if camera != null:
		bout.vm.view = StageTex.engine_view(camera.global_transform)   # the frame before's: the camera steps after the fighters
	bout.step(pads, poses)
	if _match_ended():
		return
	var demo_over := bout.round.demo != null and bout.round.demo.over
	if (exhibition != 0 and bout.round.ending_over or demo_over) and is_inside_tree() and get_tree().current_scene == self:
		get_tree().reload_current_scene()                 # a bare demo again from its start (a flow's goes on to the NAMCO logo)
		return
	audio.round_sounds()                                  # the narrator's line, a fighter's own bank, the frame's key-ons
	if hitbones_on:                                       # the world task, the 2ND tasks and the round (Bout.world_step)
		bout.world_step()
		if _match_ended():                                # in the frame of its end, whose picture the game does not show
			return
	if legend_screens != null and legend_screens.result != null:
		legend_screens.step()
	_loading_frame()
	_stage_clock()
	_curtain_frame()
	loading.tasks()
	audio.bgm_sync()
	var frozen := bout.round.frozen()                     # the K.O. replay: the fighters stand as recorded (host_sink)
	if hitbones_on and not frozen:
		for r in rigs:
			r.apply_world_slots(bout.world)
	_flush_helpers()
	p2_point = rigs[1 - side].fm.position()
	for r in rigs:                                        # the mechanisms' helper list
		r.after_world(game_eye(), frozen)
	if battle_hud:                                        # scene 8's HUD task after the round's phases (FUN_002df680)
		battle_hud.step(bout.vm, bout.round.fighters)
		battle_hud.start_texts(bout.round.music_title, bout.round.skip_prompt, vm_frames, bout.round.replay_text,
				bout.round.skip_prompt_y(), RoundFlow.REPLAY_BANDS if bout.round.letterbox else
				AttractDirector.BANDS if bout.director.bands else [])
	if training_hud:
		training_hud.step(training, pads[training.human_side() & 1] & Training.PAD_START != 0, vm_frames)
	if karma_hud and bout.karma:
		karma_hud.step(bout.karma, bout.vm.gs32(RoundFlow.G_RESULT_LOCK) != 0)
	if skill_view:
		var skill_draws: Array = bout.round.skills.draws(skill_view.font) if bout.round.skills else []
		if bout.round.entrance_skills:
			skill_draws.append_array(bout.round.entrance_skills.draws(skill_view.font))
		skill_view.show_draws(BattleText.order(skill_draws))
	if battle_text_view:
		battle_text_view.fx_sprites = fxs[0].fx_sprites if fxs[0] else {}
		battle_text_view.show_frame(bout.round.text)
	_foot_events()
	_forward_effects()
	cameras.step()                                        # the GameCamera after the fighters' tasks (docs/05 3.2), the director
	for r in rigs:                                        # the model tasks after them: FUN_001e1c20's draw flags (the battle
		_show_drawn(r.node, r.fm.f)                       # start, the replay's camera distance, the showcase's, a3 command 4008)
	for r in rigs:                                        # .. and their children, Inferno's flames
		_flame_frame(r)
	var bright := 1.0
	for s in rigs.size():                                 # the 1010 points of both sides before the sprites that use them
		if fxs[s] and not fx_off:
			fxs[s].step_points(rigs[s].slot_world)
	for s in rigs.size():
		var fx: FighterFx = fxs[s]
		if fx == null or fx_off:
			continue
		var r := rigs[s]
		fx.shown = FighterRig.body_drawn(r.node)
		var fi := r.fm.f
		fx.lights = effect_lights                         # the sprite root's FUN_00210568 [L: before the groups]
		fx.owner = fi
		if effect_lights == null or not effect_lights.held():
			fx.aura_step(m.u16(fi + MotionVM.F_VALUES + 2 * 0x13))
		fx.step(r.slot_world, _ground, wind if wind and wind.enabled else null)
		bright = fx.brightness(bright)
		for br in fx.breaks:
			_break_hit(br.at, br.power)
	GsDepth.set_brightness(bright)                        # the render context's word: 1 but for 1029's ramp
	if effect_lights:
		effect_lights.brightness = bright
	_spark_step()


## One tick of the flames of side `r`'s model.
func _flame_frame(r: FighterRig) -> void:
	var fl: InfernoFlames = side_flames[r.side]
	if fl == null or fx_off:
		return
	fl.step(func(slot: int) -> Vector3: return r.slot_world(slot).origin, r.fm.m.s32(r.fm.f + HitSparks.F_COMBO_COUNT),
			func(x: float, z: float) -> float: return _ground(x, z).x, vm_frames, r.fm.m.s32(r.fm.f + RoundFlow.F_SHOWN) != 0)
	fl.draw(self, camera.global_transform, tan(deg_to_rad(camera.fov) * 0.5))


## The command line's fighter's pose evaluation in the tick (Bout.step): its held status values first (--value, --mech=S,P),
## the expression of --expression once its face controller is active; then FighterRig.pose.
func _held_pose() -> Callable:
	var fm := rig.fm
	for i in forced_values:
		fm.m.w16(fm.f + MotionVM.F_VALUES + 2 * int(i), forced_values[i])
	if mech_values.size() == 2:
		for k in 2:
			fm.m.w16(fm.f + MotionVM.F_VALUES + 2 * WeaponMech.VALUES[k], mech_values[0])
			fm.m.w16(fm.f + MotionVM.F_VALUES + 2 * WeaponMech.SPIN_VALUES[k], mech_values[1])
	var fc := fm.task_2nd.face if fm.task_2nd else null
	if fc and expression_id >= 0 and rig.face_pose and not eyes_off and fm.m.s32(fm.f + 0x4388) >= 2:
		fc.expression(fm.f, expression_id, true)
		expression_id = -1
	return rig.pose()


## The K.O. replay's stream records the host plays back (KoReplay.on_event): 1 the hit sparks (HitSparks.replay, FUN_00219088),
## 5 the floor dust (FootSteps.replay, FUN_002843f0), 6 a wall crack (FUN_002844b0: StageWalls.crack and its sound 0x11 of the
## record's class), 7 a wall break (FUN_00284598: StageWalls.break_at at the record's point).
func _replay_event(e: Array) -> void:
	var rp: KoReplay = bout.round.replay if bout else null
	match int(e[0]):
		KoReplay.EV_SPARKS:
			if sparks:
				sparks.replay(int(e[1]), rp.fighters[int(e[2]) & 1], int(e[3]), int(e[4]))
		KoReplay.EV_DUST:
			if bout.world and bout.world.feet:
				bout.world.feet.replay(rp.fighters[int(e[1]) & 1], int(e[2]), int(e[3]))
		KoReplay.EV_CRACK:
			if stage_anim and stage_anim.walls:
				stage_anim.walls.crack(int(e[1]))
			_surface_sound(SoundSE.SOUND_CRACK, int(e[3]))
		KoReplay.EV_BREAK:
			if stage_anim and stage_anim.walls:
				stage_anim.walls.break_at(int(e[1]), KoReplay.break_point(e))


## The hit sparks' frame: the shared group's sprites step and draw (on the effect set of a2/0000), and the dispatcher's requests
## of the frame: its sounds play at the contact point (FUN_0027b4b0 at the defender), its lights (FUN_00204860, no owner: the
## shared group 2) and the guard codes' dim flash (FUN_00204500 on the defender's side) go to EffectLights, its shock waves and
## spark meshes to EffectObjects, which then step and draw (created, first updated and drawn in the frame of the hit: the effect
## manager's task, priority 500, runs after the fighters' and the cameras').
func _spark_step() -> void:
	if sparks == null:
		return
	if fxs[0] and not fx_off:
		sparks.step(_ground)
		sparks.sprites.draw(stage_fx, self, fxs[0].fx_sprites)
	for r: Dictionary in sparks.take_requests():
		if r.kind == "light" and effect_lights:
			effect_lights.create(r.point, r.colour, int(r.life), int(r.light_kind))
		elif r.kind == "dim" and effect_lights and int(r.side) >= 0 and int(r.side) < EffectLights.SIDES:
			var fl: Array = r.flash
			EffectLights.flash(effect_lights.dims[int(r.side)], fl[0], fl[1], fl[2], fl[3], fl[4])
		elif r.kind == "sound" and not fx_off:
			audio.se(int(r.id), _side_of(int(r.fighter)))
		elif r.kind == "wave" and effect_objects and not fx_off:
			effect_objects.wave(r.point, r.basis, r.mild)
		elif r.kind == "mesh" and effect_objects and not fx_off:
			if int(r.contact) >= 0:
				effect_objects.owner_mesh(int(r.contact))
			else:
				effect_objects.mesh(r.point, r.dir)
	if effect_objects and fxs[0] and not fx_off:
		effect_objects.step(_ground)
		effect_objects.draw(stage_fx, self, fxs[0].fx_sprites)
	if command_fx and not fx_off:
		if twister_at:                                    # --twister: command 5007 at the fighter
			command_fx.start_twister(_fighter_point())
			twister_at = false
		command_fx.camera = camera.global_transform
		command_fx.eye = cameras.weighted_eye(camera)
		command_fx.step(stage_fx.tint if stage_fx else Color(0, 0, 0, 0))
		if fxs[0]:
			command_fx.half_tan = tan(deg_to_rad(camera.fov) * 0.5)
			command_fx.draw(self, fxs[0].fx_sprites, fxs[0].fx_palettes)


## What a body's impact of side `s` reaches (BodyImpact): the floor, the weapon tips `tip`, the grass pool, the stage wind.
func _impact_reach(s: int, tip := Callable()) -> BodyImpact.Reach:
	var reach := BodyImpact.Reach.new()
	reach.ground = _ground
	reach.tip = tip
	reach.blast = _wall_blast.bind(s)
	if grass_pool:
		reach.blades = grass_pool.spawn
	return reach


## Commands 2018 / 2019 of side `s`, the matrices as `who` saw them: the breakable pieces under the root and their floor's sound, then the
## bursts.  Its SE is BoutSound's, its shake CameraShake's.
func _body_impact(s: int, args: PackedInt32Array, who: CommandFx.Source) -> void:
	var fm := rigs[s].fm
	if BodyImpact.silent(fm.m, fm.f):
		return
	var root := who.seen(BodyImpact.ROOT).origin
	if BodyImpact.breaks(args):
		_break_hit(Vector3(root.x, 0.0, root.z), 1.0)
		_surface_sound(SoundSE.SOUND_BREAK, StagePush.surface_under(fm.m, s))
	var tip := func(hand: int) -> Vector3:
		var at := bout.floors.tip_of(fm.f, hand)
		return who.seen(at[0]) * (at[1] as Vector3)
	if command_fx and bout.floors:
		BodyImpact.command(command_fx, args, root, fm.m.s16(fm.f + MotionVM.F_RES_ID), _impact_reach(s, tip))


## The impact of side `s` against a wall of normal `normal`, its root at `root`.
func _wall_impact(s: int, root: Vector3, normal: Vector3) -> void:
	var fm := rigs[s].fm
	if command_fx and not BodyImpact.silent(fm.m, fm.f, true):
		BodyImpact.wall(command_fx, root, fm.m.s16(fm.f + MotionVM.F_RES_ID), _impact_reach(s), normal)


## FUN_00280108's blast: a WindLBom at the impact's point with the default strength, life and speed, at most once per 60 frames per side
## (DAT_0053e1f0[side] against the frame counter DAT_00398f90).
func _wall_blast(at: Vector3, s := 0) -> void:
	if wind and vm_frames - int(last_blast[s]) > BLAST_GAP:
		wind.add_blast(at)
		last_blast[s] = vm_frames


## The bout side (0 P1, 1 P2) of fighter object `f`.
func _side_of(f: int) -> int:
	return 1 if rigs.size() > 1 and f == rigs[1].fm.f else 0


## FUN_002ed958 [B03 0x2ed3a0]: side `s` sinks into the water: the sound by its weight (FUN_0027c3f0) and the splash at its slot 2,
## StageSplash's (FUN_002edaf0) or, on the lava stage, which has no water manager, FxLava's; the other stages without one do nothing.
## Without a bout (--vm=off) `--splash` shows the viewer's fighter's, silent.
func _splash(s: int) -> void:
	var water: StageSplash = stage_fx.water if stage_fx else null
	if water == null and FightStart.stage_of_path(stage_path).x != FxLava.STAGE:
		return
	var body: FighterRig = rigs[s] if bout else rig
	if audio.sound and bout:
		var m := bout.m
		var info := m.u32(body.fm.f + 0x234c)
		audio.play_sound(audio.sound.stage_request(StageSplash.sound_of(m.s16(info + 4) if m.has(info + 4, 2) else StageSplash.WEIGHT)))
	if water:
		water.start(body.slot_world(2).origin)
	elif command_fx and not fx_off:
		FxLava.create(command_fx, body.slot_world)


## The stage push's events (StagePush.on_effect) of fighter `f`: breakable walls to StageWalls (the stage-event kinds 1 / 2 of
## FUN_0016f3f0 / 0016f460), the splash to `_splash`, the wall hit to its burst and blast, and the sounds of the hit
## (0x12) and the crack (0x11) by the wall's surface class (`_surface_sound`).
func _stage_event(kind: String, f: int, args: Array) -> void:
	var s := _side_of(f)
	if kind == "splash":
		_splash(s)
		return
	if kind == "wall_hit" and args.size() >= 5:     # FUN_00280108: the bursts along the wall and the WindLBom blast
		if not fx_off:
			_wall_impact(s, args[4], args[3])
		return
	if kind == "sound":
		_surface_sound(int(args[0]), int(args[1]))
		return
	if stage_anim == null or stage_anim.walls == null:
		return
	match kind:
		"wall_crack":
			stage_anim.walls.crack(int(args[0]))
		"wall_break":
			stage_anim.walls.break_at(int(args[0]), args[1])


## 6022's and 6025's hit on the breakable pieces of the polygon's group (FUN_00170b48): their sound when something broke.
func _break_hit(at: Vector3, power: float) -> void:
	var code := _break_code(at.x, at.z)
	if code >= 0 and stage_anim and stage_anim.break_group(code, at, power, _breaking_view()):
		_surface_sound(SoundSE.SOUND_BREAK, code & StagePush.CODE_CLASS)


## FUN_0027bd80 [B03] (id, class): the stage bank's sound of a surface class (SoundSE.surface_request), centred.
func _surface_sound(id: int, surface: int) -> void:
	if audio.sound:
		audio.play_sound(audio.sound.surface_request(id, surface))


## The gimmick objects' smokes of this step (the animals' dust, FUN_00169918): the floor's surface class under each (FUN_001bf6f8
## [B03], `_ground`), then FighterFx.spawn.
func _stage_smokes() -> void:
	if fxs[0] and not fx_off:
		for sm in stage_anim.smokes:
			var p: Vector3 = sm.p
			fxs[0].spawn(float(sm.s), float(sm.life), p, sm.v, sm.colour, int(_ground(p.x, p.z).y))
			stage_smokes += 1
	stage_anim.smokes.clear()


## FootSteps' events of this frame: the steps' sounds (BoutSound.step), the slide's SE 0x67 (0.6 volume), the floor dust (FighterFx).
func _foot_events() -> void:
	var feet: FootSteps = bout.world.feet if bout and bout.world else null
	if feet == null:
		return
	for e in feet.events:                                 # both fighters' steps
		var s := _side_of(int(e.fighter))
		match String(e.kind):
			"sound":
				audio.step(s, e)
			"slide_sound", "wall_sound":
				audio.se(int(e.id), s, float(e.volume))
			"grass":
				if grass_pool and not fx_off:
					grass_pool.spawn(e.at, int(e.get("n", 1)))
			"wall_sparks":
				if command_fx and not fx_off:
					command_fx.add(FxSweat.sparks(e.at))
			"dust":
				if fxs[0] and not fx_off:
					for sm in e.smokes:
						fxs[0].spawn(float(sm.s), float(sm.life), sm.p, sm.v, sm.colour, int(sm.surface))
	feet.events.clear()


## FUN_0015c928(StageBreath.COMMAND_TIME, side): the side's breath on a stage with the breath effect (StageBreath.breathe
## decides by the fighter's id, state and +0x2334), from command 49 and after each voice line's key-on.
func _breathe(s: int) -> void:
	if stage_fx == null or stage_fx.breath == null:
		return
	var fm := rigs[s].fm
	var st := rigs[s].state()
	stage_fx.breath.breathe(s, StageBreath.COMMAND_TIME, fm.m.s32(fm.f + 0x2334) != 0, st[0], st[1])


## The side `s` as the source of a script's effect command that ran with the sides `posed` (Bout.posed; the K.O. replay restores
## both before its stream): each side's matrices as the command found them, this frame's or the frame before's.
func _fx_source(s: int, posed: int) -> CommandFx.Source:
	var o := 1 - s
	var replayed := bout.round.replay.state() == KoReplay.PLAYING
	var foe := Callable()
	if o < rigs.size() and fxs[o]:
		foe = rigs[o].slot_world if replayed or posed >> o & 1 else fxs[o].last_world.bind(rigs[o].slot_world)
	var who := CommandFx.Source.new(fxs[s], rigs[s].slot_world, foe, s)
	who.posed = replayed or posed >> s & 1
	return who


## The effect commands the VM issued since its last step to FighterFx; command 49 makes the fighter breathe (StageBreath).
func _forward_effects() -> void:
	audio.commands()
	audio.voice_tick()
	if voice_at.size() == 2 and audio.sound and bout.m.s32(rig.fm.f + 0x4388) >= 2:
		audio.voice_line(voice_at[0], voice_at[1], side)
		voice_at = []
	if stage_fx and stage_fx.breath:
		for s in rigs.size():
			for e in rigs[s].fm.effects:
				if int(e[1]) == BREATH_COMMAND:              # FUN_0015c928: 0.4 s in a fighter script, on the side's slot
					_breathe(s)
	for s in rigs.size():
		if fxs[s] and not fx_off:
			for e in rigs[s].fm.effects:
				var who := _fx_source(s, e[4])
				if BodyImpact.COMMANDS.has(int(e[1])):
					_body_impact(s, e[2], who)
				elif not fxs[s].command(e[2], e[3], who.posed) and command_fx:
					command_fx.command(e[2], who)
	if effect_lights:
		for s in rigs.size():
			var fm := rigs[s].fm
			for e in fm.effects:
				_effect_light_command(fm, s, e[2])


## Commands 1007 .. 1009, 1011 .. 1015, 1019 and 1031 of bout side `s` to EffectLights, 1011 .. 1015 at their set's point
## (FighterFx.set_point on this frame's slots: none without the side's FighterFx).
func _effect_light_command(fm: FighterMotion, s: int, args: PackedInt32Array) -> void:
	if args.is_empty() or int(args[0]) not in EffectLights.COMMANDS:
		return
	var set := EffectLights.command_set(args)
	var fx: FighterFx = fxs[s]
	var point: Variant = null
	var follow: FighterSprites.Follow = null
	if set >= 0:
		if fx == null or fx_off:
			return
		var at: Variant = fx.set_point(set, rigs[s].slot_world, rigs[1 - s].slot_world, _ground)
		if at is FighterSprites.Follow:
			follow = at
		else:
			point = at
	effect_lights.command(fm.f, args, point, follow, fm.m.s16(fm.f + 0x2320))


## A game's bout: the battle load (BattleLoad, behind the LOADING screen), which goes on to the stage intro and the entrances; a
## continue's reload goes to the entrances at once (RoundFlow.battle_start).  Without the world step (--push=off) the round, and
## with it the load, never runs, so the bout starts as before the load (phase 6) rather than behind a screen that never lifts.
func _start_battle() -> void:
	loading.clear_tasks()
	if continuing >= 0 or not hitbones_on:
		if audio.sound and stage_sound:                   # no load to key the loops on: a continue's (phase 0xa -> 7 in the
			audio.start_loops(false)                      # game's one bout) play on at their bus's level
		if continuing < 0 or StageRun.arcade_root() == null:   # a continue's root blows on as its bout left it
			_wind_in()
		bout.battle_start(continuing)
		return
	bout.battle_load()
	stage_fx.waiting = true                               # the stage's tasks come with its stage load (_stage_in)
	stream_waiting = true                                 # its model's draw once it is shown (_stage_clock)
	_fx_drawn(false)
	loading.show()                                        # the load's screen (BattleLoadView), then its first frame
	_loading_frame()


## The cross-fade `x`'s picture on a layer over the HUD's (XFADE_LAYER).
func _xfade_view(x: CrossFade) -> void:
	if xfade_view == null:
		var layer := CanvasLayer.new()
		layer.layer = XFADE_LAYER
		xfade_view = CrossFadeView.new()
		layer.add_child(xfade_view)
		add_child(layer)
	xfade_view.bind(x)


## The round's own curtain (a bout outside the arcade, which draws GameFlow's): its view on the cross-fade's layer and its lines.
func _curtain_frame() -> void:
	var c := bout.round.own_curtain
	if c == null:
		return
	if curtain_view == null:
		var layer := CanvasLayer.new()
		layer.layer = XFADE_LAYER
		curtain_view = CurtainView.new()
		layer.add_child(curtain_view)
		add_child(layer)
	curtain_view.curtain = c
	curtain_view.show_frame()
	for l in c.take_lines():
		if audio.sound:
			audio.play_sound(audio.sound.sub0_request(l))


## One frame of the battle load's stage clocks and screen: the stage load's case 3 (_stage_in) the tick after the load reaches it,
## the wind root's scale as the load leaves it, then the load's screen and its VS scene (BattleLoadView.frame).
## The load runs in the phase machine, the head of the game's next frame, at the tick's end (RoundFlow.step), while the fighters'
## step of that frame is the next tick's (BoutCameras._stands): the stage's tasks, its lights and its wind record go with them.
## Regression: they started in the load's own tick and stayed a frame ahead of the fighters through the bout.
func _loading_frame() -> void:
	var ld := bout.round.load
	if stage_fx and stage_fx.waiting and (stage_due or ld == null):
		_stage_in()
	stage_due = ld != null and ld.stage_in()
	if wind and (ld == null or ld.wind >= 0.0):          # before its VS set-up the root keeps the scale the scene before left
		wind.scale = ld.wind if ld else BattleLoad.RUN_WIND
	loading.frame(ld)


## One VM tick of the stage's clocks in a battle load (after _loading_frame, which runs _stage_in at the stage load's case 3):
## a tick before _stage_in holds that tick's stage step, a tick up to the stage shown (BattleLoad.stage_shown) its model's
## draw [C code, B03 0x1e9850 / 0x1e9640: the node records' tasks are STG_MDL's children from the case 3, the model's draw
## from +0x69; C live 2026-12-11, attract loads: STG_MDL's first update at step 165, its model's entry in the render context and
## its stream's first step at 171].
func _stage_clock() -> void:
	if stage_fx and stage_fx.waiting:
		stage_held += 1
	if stream_waiting:
		var ld := bout.round.load
		if stream_due or ld == null:
			stream_waiting = false
			_fx_drawn(true)
		else:
			stream_held += 1
			stream_due = ld.stage_shown()


## The stage's effect objects drawn or not: sc3_task_run skips the draw of a task with both 0x200 and 0x800, and STG_MDL, whose
## children they are, passes its 0x800 to them until its model is shown (BattleLoad.stage_shown, step 171); every one of them
## that draws through the draw-type table carries 0x200 (0x302, 0x305, 0x306, 0xb09, 0xb89 read live), so they update from the
## stage load's case 3 and draw from the stage shown [C code, B03 0x128500; C capture, `load_tasks0324.json` /
## `load_tasks0344.json`; the rain and the snow run their draw once at case 3 already, which the game's picture does not show].
## The VS draw mode's cull mask hides the 3D ones anyway; the flares' sprites (a CanvasLayer) it does not.  Of the updates only
## those that test the flag themselves wait too: the meteor's and MeteoSun's copies' (`StageFx.hidden`), 0236's lights'
## (`StageAnim`) and the instance motion's hand-over of the lights' scene matrices (_light_frame) [C code, B03 0x16b710 /
## 0x16a978 / 0x1652a8 / 0x162cc8].
## Regression: the lens flare's sprites could show over the load's VS picture from the stage load on.
func _fx_drawn(on: bool) -> void:
	if stage_fx:
		stage_fx.hidden = not on
	if stage_fx_node:
		stage_fx_node.visible = on
	if stage_fx and stage_fx.layer:
		stage_fx.layer.visible = on


## sc3_stage_load_task's case 3 in the battle load (BattleLoad.stage_in: the loading task's word 2, its step 165): the
## stage's node-record tasks are made (FUN_00117318: the meteors with their MeteoSun, the lightning's LgtLight, FUN_00159dc8) and
## its light table loaded after them (FUN_001e97a0 -> FUN_0022b770 on chunk 2), the VS draw mode still on to the load's end
## [C code, B03 0x1e9850].  The stage's tasks run from this tick on (_stage_clock; STG_MDL counts its first update in this
## frame, C live 2026-12-11).
func _stage_in() -> void:
	if lights:
		lights.stage_model = true                         # STG_MDL made before the node records' tasks and the light table
	if lights and not stage_light_table.is_empty():
		lights.load_table(stage_light_table)
		lights.sun = Vector4(0, 0, 0, 1)
	stage_fx.stage_in()
	if lights and not stage_fx.lightning.is_empty():
		lights.lgt_create()
	_wind_in()


## FUN_001f09e0, the stage's type-5 record among the node-record tasks of its stage load: the root's emitters killed and the
## record's WindPara and a WindRing made, drawing from the bout's generators; a stage without a record leaves the root as the
## scene before left it [C code, B03 0x1f04f8 -> 0x1f00d8 / 0x1eff10; docs/formats/model.md 5.6 "One root for the whole game"].
## The commands wait for the root's next update (StageWind.queue), a frame after the stage load's.
func _wind_in() -> void:
	if wind and not wind_record.is_empty():
		wind.queue(wind_record, false, game_mode)


## The FighterFx of fighter `fi` (MotionVM.P1 / P2), null for another or without one.
func _fx_of(fi: int) -> FighterFx:
	return fxs[0] if fi == MotionVM.P1 else (fxs[1] if fi == MotionVM.P2 else null)


## The rig of bout side `s` (without the VM the command line's fighter's).
func _rig_of_side(s: int) -> FighterRig:
	return rigs[s] if rigs.size() == 2 else rig


## FUN_001c2ad0 (mode 0, from command 6022's hit): the breakable group code of the floor polygon under (x, z), -1 none.
func _break_code(x: float, z: float) -> int:
	return floors.break_code_at(x, z)


## FUN_001c28d8 / FUN_001bf720 (mode 0; the effects' smoke, rings and sprites): the floor under (x, z) and its surface class,
## Vector2(height, class); no polygon reads (-40, -1), and the effects take a height below 0 as no floor like the game.
func _ground(x: float, z: float) -> Vector2:
	return floors.ground_at(x, z)


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR          # black until the stage's background (StageBackground) binds
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	shadow_pass = ShadowPass.new()
	add_child(shadow_pass)
	add_child(FighterLight.reset_pass())               # the section-0 blends' set 0 drawn again (FighterLight SET0 redraw)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.1
	add_child(sun)
	camera = Camera3D.new()
	camera.fov = 50
	camera.near = 0.05
	camera.far = 30000
	GammaFrame.attach(camera)                           # the port's shaders write the frame buffer's values
	add_child(camera)
	ruler = _make_ruler()
	add_child(ruler)
	hud_layer = CanvasLayer.new()
	hud = Label.new()
	hud.position = Vector2(12, 8)
	hud.add_theme_color_override("font_color", Color.WHITE)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	hud_layer.add_child(hud)
	add_child(hud_layer)


func _make_ruler() -> Node3D:
	# 2 m pole next to the fighter, alternating 0.5 m segments (scale check)
	var r := Node3D.new()
	for i in 4:
		var seg := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.03, 0.5, 0.03)
		seg.mesh = box
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color.RED if i % 2 == 0 else Color.WHITE
		seg.material_override = mat
		seg.position = Vector3(0, 0.25 + 0.5 * i, 0)
		r.add_child(seg)
	return r


func _play() -> void:
	if clips.is_empty():
		return
	player.play(clips[clip_index])
	clip_pos = 0.0
	attack_frame = -1
	if rig.swing and swing_on:      # a new clip jumps the pose: reset (the start-up settles in _ready)
		_advance(0.0)
		_update_root()
		_reset_springs()


## The clip wrapped around since the previous advance: the pose jumped back to its start.
func _check_loop() -> void:
	if vm_on and rig.fm:
		return
	var p := player.current_animation_position
	if p + 1e-6 < clip_pos:
		attack_frame = -1           # the clip starts over: its attack window opens again
		if rig.swing and swing_on:
			_reset_springs()
	clip_pos = p


func _reset_springs() -> void:
	swing_resets += 1
	enbu_prev = {}                  # no gusts from the jump either
	_swing_settle()


func _process(delta: float) -> void:
	if bout != null and bout.round.left:                  # scene 8's task is gone (RoundFlow.leave): the picture stands
		return
	if bench:
		bench.begin()
	stage_held = 0                                        # this frame's ticks hold its stage steps (_stage_clock), no earlier
	stream_held = 0
	var ticks := _advance(0.0 if paused else delta)       # the VM's ticks this frame (-1 without the VM)
	if not is_inside_tree():                              # _flow_return changed the scene: this one is gone
		return
	if bench:
		bench.ticks(ticks)
	_flush_helpers()                                      # a tick that returned early left them
	_update_root()
	_check_loop()
	if swing_on and not paused:
		var st := frame_steps(swing_acc, delta, ticks)
		swing_acc = st[1]
		for i in int(st[0]):
			_swing_frame()
		if bench:
			bench.lap("springs", int(st[0]))
	_update_camera()
	_glare_frame()
	background.update(camera.global_transform)
	if bench:
		bench.lap("camera, glare")
	if stage_anim_on and not paused:
		var st := frame_steps(stage_acc, delta, ticks)
		stage_acc = st[1]
		for i in int(st[0]):
			_stage_frame(FRAME, i == int(st[0]) - 1)
			if bench:
				bench.lap("stage, shown step" if i == int(st[0]) - 1 else "stage, step")
	if not paused:
		var st := frame_steps(light_acc, delta, ticks)
		light_acc = st[1]
		_light_ticks(int(st[0]))
	var title := "%s  |  %s\n" % [ViewerCatalog.stage_name(stage_path), ViewerCatalog.fighter_name(fighter_path)]
	if vm_on and rig.fm:
		hud.text = title + "motion 0x%x frame %.1f   channel 1: 0x%x   pad 0x%x%s\n[arrows] directions  [Z X C V] A B K G  [- =] motion (+Shift: bank)  [Space] pause  [F] springs  [W] wind  [A] stage  [, .] fighter  [ [ ] ] stage" % [
				rig.fm.motion(0) & 0xffff, rig.fm.frame(0), rig.fm.motion(1) & 0xffff, _pad(&""),
				"   picked 0x%x" % motion_pick if motion_pick >= 0 else ""] + _bout_line()
	else:
		_hud_clips(title)
	if bench:
		bench.end()
	if shot_path != "":
		shot_wait += 1
		if shot_wait == shot_frames:
			get_viewport().get_texture().get_image().save_png(shot_path)
			get_tree().quit()


## The weapons' glare (GlareMan's parts, which run before the weapon model's task WPNMDL switches them): one step per game tick
## of this frame, after FUN_001e1c20's switches of that tick (WeaponGlare.immediate) and with WPNMDL's (WeaponGlare.switch_on),
## seen from this frame's camera and lit by light channel 0's shadow direction, as the select's previews
## (SelectView3D._glare_frame).  In a bout the glare's tasks (500) run after the camera task (400) and the fade tasks (docs/05 3.2
## "The frame's order"), so the eye they read (FUN_00135d60) is this frame's (`BoutCameras.weighted_eye`) [C code + capture].
func _glare_frame() -> void:
	_glare_collect()
	var n := glare_ticks
	var requests := glare_requests
	glare_ticks = 0
	glare_requests = []
	if glares.is_empty() or camera == null or bout == null:
		return
	var shadow := Vector3(0, 1, 0)
	if lights:
		var v := StageLights.gv(lights.ev, StageLights.SHADOW_DIR)
		shadow = Vector3(v.x, v.y, v.z)
	var cam := camera.global_transform
	var eye := cameras.weighted_eye(camera)
	for s in 2:
		var g: WeaponGlare = glares[s]
		if g == null:
			continue
		var sk := rigs[s].skeleton
		var f := rigs[s].fm.f
		for i in n:
			var asked: Dictionary = requests[i] if i < requests.size() else {}
			if asked.has(f):                               # FUN_001e1c20 ran in that tick, before the glare's tasks
				g.immediate(asked[f])
			var model := bout.m.s32(f + BattleLoad.F_LOADED) != 0   # a side without a model has no weapon to glare (Bout.absent)
			g.step(model and WeaponGlare.switch_on(bout.vm, f, s), eye, shadow,
					func(b: int) -> Transform3D: return sk.global_transform * sk.get_bone_global_pose(b))
		g.draw(cam, tan(deg_to_rad(camera.fov) * 0.5))


## Moves the switches FUN_001e1c20 asked for during the last tick (MotionVM.glare_switch) to that tick's entry.
func _glare_collect() -> void:
	if bout == null:
		return
	if not glare_requests.is_empty():
		(glare_requests[-1] as Dictionary).merge(bout.vm.glare_switch, true)
	bout.vm.glare_switch.clear()


func _hud_clips(title: String) -> void:
	var cur := clips[clip_index] if not clips.is_empty() else "-"
	hud.text = title + "%s  (%d/%d)  t=%.2f s   root motion: %s   springs: %s   wind: %s   stage: %s   [Left/Right] clip  [R] root motion  [F] springs  [W] wind  [A] stage  [G] ruler  [Space] pause" % [
		cur, clip_index + 1, clips.size(), player.current_animation_position, "on" if root_motion else "off",
		("on" if swing_on else "off") if rig.swing else "-",
		("%.1f cm/frame%s" % [winds[side].length() * 100.0, "" if enbu_id < 0 else ", %d gusts" % wind.gusts.size()]
			if wind.enabled else "off") if wind.para else "-", "on" if stage_anim_on else "off"]


## Both fighters' env passes (FighterRig.env_passes).
func _setup_fighter_env() -> void:
	if env_off:
		return
	for r in rigs:
		_rig_env(r)


func _rig_env(r: FighterRig) -> void:
	r.bind_env()
	if stage_glow:                                   # their passes over the glow's AREF (StageGlow.mark_env)
		stage_glow.mark_env(r.env)


## A fighter's lit materials: under the section-0 blends the frame background, under the stage's glow their marks.
func _rig_light(r: FighterRig) -> void:
	if r.bind_light():
		r.light.background = background              # under the section-0 blends (FighterLight's mark passes)
	elif r == rig:
		push_warning("no lit materials: the fighter keeps the Godot sun; re-export the fighter glb")
	if stage_glow:                                   # the fighters' blends, with a low AREF every alpha write (StageGlow.mark_model)
		stage_glow.mark_model(r.node, r.light, r.side)


## The stage's lights (StageLights.load_table) for the stage (channel 0) and the fighters' lit materials; a fighter is on
## the channel of its side + 1 (P1 1, P2 2).  Under --light=off, or without a table, the stage draws its vertex colours alone and
## the fighters take FighterLight.PLAIN_BLOCK (_light_frame).
func _setup_lights(stage_extras: Dictionary) -> void:
	var table: Dictionary = stage_extras.get("sc3_lights", {})
	for r in rigs:
		_rig_light(r)
	if light_off or table.is_empty():
		if not light_off:
			push_warning("no stage lights: the stage keeps its vertex colours, the fighters a plain light; re-export the stage glb")
		return
	lights = StageLights.new()
	lights.stage_model = not stage_fx.waiting           # a battle load (_start_battle, before): no STG_MDL, so no light's
	stage_light_table = Marshalls.base64_to_raw(table.table)   # fader (FUN_00144118), until its stage load (_stage_in)
	lights.load_table(stage_light_table)
	lights.sun = Vector4(0, 0, 0, 1)                  # 0x39bb80: the origin in the captures
	stage_fx.lights = lights
	if not stage_fx.lightning.is_empty() and not stage_fx.waiting:   # FUN_00159dc8 creates LgtLight with the first lightning
		lights.lgt_create()                                           # record (a bout's load: at its stage load, _stage_in)
	if bout:
		lights.share(bout.vm.rng)                      # before the first draw of LgtLight's and the faders'
	if stage_anim:
		ClipLights.attach(stage_anim, lights)
	for r in rigs:
		_side_lights(r)
	if rig.fm and bout:
		_setup_effect_lights()


## The lights a fighter's model brings at its load: Abyss's dark ones on the other side's channel (FUN_00165e88), those of Inferno's
## flames on both (FUN_002f0880).  Those of the model it replaces go with it, none for a side without a model (the demonstration's
## absent P2).
func _side_lights(r: FighterRig) -> void:
	_end_side_lights(r.side)
	if lights == null or r.fm == null:
		return
	var m := r.fm.m
	var f := r.fm.f
	if m.s32(f + BattleLoad.F_LOADED) == 0:
		return
	match m.s16(f + MotionVM.F_ID):
		AbyssLights.FIGHTER:
			side_lights[r.side] = AbyssLights.new(r.side, func() -> Vector3: return r.slot_world(AbyssLights.SLOT).origin,
					func() -> float: return m.f32(f + AiVm.F_DIST))
		InfernoLights.FIGHTER:
			side_lights[r.side] = InfernoLights.new(r.slot_world)
		_:
			return
	lights.tasks.append(side_lights[r.side])


func _end_side_lights(of: int) -> void:
	if side_lights[of]:
		(side_lights[of] as ModelLights).end(lights)
		side_lights[of] = null


## The effect lights and the dimming on the stage's light list: owner drawn (+0x22d0's +0x69: the side's node shown), the
## fighters ready (sc3_fighter_ready, HitResolve.ready), the scene word.
func _setup_effect_lights() -> void:
	effect_lights = EffectLights.new(lights, bout.m)
	effect_lights.rng = bout.vm.rng                     # the game's one taus88 state
	effect_lights.shown = func(f: int) -> bool:
		return FighterRig.body_drawn(rigs[0 if f == rigs[0].fm.f else 1].node)
	effect_lights.ready = func(f: int) -> bool:
		return bout.world.resolve.ready(f) if bout.world and bout.world.resolve else true


## The engine's view matrix (world -> view, row vectors; view axes x left, y up, z forward) of a Godot camera transform.
static func engine_view(cam: Transform3D) -> PackedFloat32Array:
	var axes := [-cam.basis.x, cam.basis.y, -cam.basis.z]
	var v := PackedFloat32Array()
	v.resize(16)
	for c in 3:
		var a: Vector3 = axes[c]
		v[c] = a.x
		v[4 + c] = a.y
		v[8 + c] = a.z
		v[12 + c] = -cam.origin.dot(a)
	v[15] = 1.0
	return v


## One frame of the lights: the context (camera, scene rotation), each fighter's channel point (the mean of its models'
## matrices, FUN_00147cc0: the body node, at slot 1's origin, and the weapon bone buki_1, slot 0x17 [C PCSX2x6 probe]; the
## command line's fighter's channel always, the other's with lit materials), the update and evaluation, then the fighters'
## constants (`present`: the frame's last step; the constants are the shaders' uniforms, which only the drawn step's set shows).
func _light_frame(present := true) -> void:
	if lights == null:                                  # --light=off
		for r in rigs:
			if r.light and present:                      # no specular light in it: the half vectors' points do not matter
				r.light.update(FighterLight.PLAIN_BLOCK, 1.0, Vector3.ZERO, Vector3.ZERO)
		return
	var cam := camera.global_transform
	var fwd := -cam.basis.z
	lights.view = engine_view(cam)
	var eye := cameras.late_eye(camera)                   # FUN_00145378 reads the render context +0x480, after the effects
	lights.cam_pos = Vector4(eye.x, eye.y, eye.z, 1)
	lights.cam_yaw = 0.75 - atan2(fwd.z, fwd.x) / TAU     # render context +0x5d4 [C capture]
	lights.cam_pitch = asin(clampf(-fwd.y, -1.0, 1.0)) / TAU  # +0x5d0 [C capture]
	if stage_anim and not stage_anim.motions.is_empty() and not stream_waiting:   # FUN_00162cc8: a hidden task hands none over
		lights.set_scene(stage_anim.scene_motion(), stage_anim.scene_inverse())
	var lit: Array[FighterRig] = [rig]
	for r in rigs:
		if r != rig and r.light:
			lit.append(r)
	var pts := []
	for r in lit:
		pts.append(r.light_points())
		for p in pts[-1]:
			lights.add_point(r.side + 1, p)
		lights.mark_view(r.side + 1)
	lights.add_point(0, Vector3.ZERO)                # the stage model's draw: its world translation [L: the origin]
	lights.lgt_step(1.0 / 60.0)                      # DAT_0039956c: +1/60 a drawn frame [C capture]
	if effect_lights:
		effect_lights.step()                         # the effect light tasks and FUN_0020fff8's channel factors [L: before]
	if bout and bout.m.has(MotionVM.g(LightZones.MGR), LightZones.SIZE):   # the dark ground's level and the falls'
		for r in rigs:
			if r.fm and bout.m.s32(r.fm.f + BattleLoad.F_LOADED) != 0:
				lights.set_factor(LightZones.level(bout.m, r.side, bout.m.f32(r.fm.f + 0x4454)), r.side + 1, StageLights.FACTOR_LEVEL)
	lights.step()
	stage_shade.update(lights.block(0), lights.stage_brightness())
	var fog := lights.fog()
	if stage_tex:
		stage_tex.set_light(fog, lights.stage_brightness())
	for r in rigs:
		if r.env:
			r.env.set_light(GsFog.OFF, FighterLight.brightness(lights.ev, r.side + 1))
	for i in lit.size():
		var ch := lit[i].side + 1
		if lit[i].light and present:
			lit[i].light.update(lights.block(ch), FighterLight.brightness(lights.ev, ch), pts[i][0], pts[i][-1])
	_shadow_frame(present)


## The fighters' shadows (ShadowRS, docs/05 3 "Shadows"): each fighter's volumes (built again when its fighter id, resource id
## or variant changes), its ChkLand and volumes on this frame's slots (the game's draw callbacks run on the drawn frame's arrays,
## the save states' volumes equal them [C]) under its light channel's shadow direction (+0x710) and view term (+0x16ac), the
## camera depth (the view's z: the projection +0x454 makes w = z), then the pass's colour of channels 1 / 2.  A fighter's
## volume side is its light channel - 1, its bout side; a side whose shadow word +0x233c
## is 0 takes the other's colour (FUN_001f9698's copy modes), none drawn hides the pass.  The volumes stay whole
## (ShadowVolumes.WHOLE), the remake's own; with `arcade_shadows` the camera cuts them as in the game: shortened near it, and one
## with a vertex nearer than 0.08 or off the GS's guard band not drawn (ShadowVolumes.gs_dropped), which breaks a near leg's
## shadow off at the foot.  The fighters' blended materials, the additive env
## passes and the stage's transparent surfaces shade themselves under the same mask, and the glow mask marks nothing under it
## (every shader that holds ShadowPass.mask_glsl reads the volumes the pass sets).  `present`: the frame's last tick, whose
## volumes the pass shows; the ticks before it step ChkLand and the volumes alone (their floors' smoothing and fades run every
## game frame).
func _shadow_frame(present := true) -> void:
	if shadow_pass == null:
		return
	if not vm_on or bout == null or rig.fm == null or camera == null or lights == null:
		if present:
			shadow_pass.hide_volumes()
		return
	var m := bout.m
	var view := engine_view(camera.global_transform)
	var depth := Vector4(view[2], view[6], view[10], view[14]) if arcade_shadows else ShadowVolumes.WHOLE
	var vols := []
	var shown := [false, false]
	var low := [false, false]
	for s in 2:
		var f := rigs[s].fm.f
		shown[s] = m.s32(f + RoundFlow.F_SHOWN_3) != 0
		if m.s32(f + BattleLoad.F_LOADED) == 0:           # no model, no volumes (the demonstration's absent P2; regression: its
			continue                                      # shadow lay on the stage), its shadow word 0 [C code]
		var built := [m.s16(f + MotionVM.F_ID), m.s16(f + MotionVM.F_RES_ID), m.u8(f + F_VARIANT)]
		if built != shadow_built[s]:
			shadow_built[s] = built
			shadows.build(s, built[0], built[1], built[2], ShadowVolumes.remaps(game_mode, bout.round.phase()))
		low[s] = m.f32(f + AiEvents.F_HEIGHT) < ShadowVolumes.MIX_LOW
		var ch := s + 1
		vols += shadows.step(s, rigs[s].slot_world, StageLights.gv(lights.ev, StageLights.SHADOW_DIR + 0x10 * ch),
				_floor_height, StageLights.gf(lights.ev, StageLights.DOM + 0x1c + 0x20 * ch), depth,
				m.s32(f + RoundFlow.F_SHOWN) != 0, m.s32(f + RoundFlow.F_WEAPON_SHOWN) != 0)
	var fy := ShadowVolumes.focal_y(camera.fov)
	if not present:
		if arcade_shadows:                                # a dropped volume hides the one that goes with it next frame
			ShadowVolumes.gs_kept(shadows.owners(vols), view, fy)
		return
	if not shown[0] and not shown[1]:
		shadow_pass.hide_volumes()                        # (show_volumes hides the pass itself when it draws nothing)
		return
	var col := func(ch: int) -> Vector4: return StageLights.gv(lights.ev, StageLights.SHADOW_COL + 0x10 * ch)
	if arcade_shadows:
		vols = ShadowVolumes.gs_kept(vols, view, fy)
	shadow_pass.show_volumes(vols, ShadowVolumes.colour(col.call(1), col.call(2), 0 if shown[0] and shown[1] else
			(2 if shown[0] else 3), low[0], low[1]))


## One pose step: the clip, then the hand IK (FUN_001c5f00 runs FUN_001c5900 after the clip's matrices, before the springs).
## With the VM, the ticks `dt` brings (at most MAX_TICKS) and their count; without it the clip over `dt` and -1.
func _advance(dt: float) -> int:
	if vm_on and rig.fm:
		vm_acc += dt
		var n := 0
		while vm_acc >= FRAME - 1e-9 and n < MAX_TICKS and is_inside_tree():   # a flow's return leaves the tree mid-frame
			vm_acc -= FRAME
			_vm_tick()
			n += 1
		if n == MAX_TICKS:                                # a tick slower than a frame (two fighters in GDScript): drop the
			vm_acc = minf(vm_acc, FRAME)                  # backlog instead of running ever more ticks a frame
		return n
	player.advance(dt)
	rig.hand_ik(_clip_name(), _clip_time())
	rig.helper_frame()
	return -1


## The game frames a frame-stepped system (the springs, the stage, the lights) runs in this drawn frame: with the VM, one a VM
## tick of the frame (`ticks` >= 0), as the game runs every task once a game frame; without it, the whole FRAMEs of `acc` +
## `delta` seconds, at most MAX_TICKS (the backlog dropped as the VM's).  Regression: the three ran every FRAME of real time
## behind the VM's MAX_TICKS, so a bout slower than the game stepped them more often than the fighters (7 a frame against
## 4), which slowed its frames further.  [steps, the seconds left over].
static func frame_steps(acc: float, delta: float, ticks: int) -> Array:
	if ticks >= 0:
		return [ticks, 0.0]
	acc += delta
	var n := 0
	while acc >= FRAME and n < MAX_TICKS:
		acc -= FRAME
		n += 1
	if n == MAX_TICKS:
		acc = minf(acc, FRAME)
	return [n, acc]


## The helper bones the tick's pose left for the world slots' pass, when that pass did not run; both fighters'.
func _flush_helpers() -> void:
	for r in rigs:
		r.flush_helpers()


## The clip the command line's fighter shows (VM: the first layer's own-pack clip, FighterRig.clip_name; the clip browser:
## its player's) and its time in seconds.
func _clip_name() -> String:
	return rig.clip_name() if vm_on and rig.fm else String(player.current_animation)


func _clip_time() -> float:
	return rig.clip_time() if vm_on and rig.fm else player.current_animation_position


## Round-1 start of a side on the loaded stage (FightStart, docs/06-combat-logic.md 2.3): {pos, yaw}; the stage id comes from
## the a4 slot in the file name (stage_NNNN.glb).  Other files: the origin.  y = the start floor (start_floor).
func start_placement(s: int) -> Dictionary:
	var id := FightStart.stage_of_path(stage_path)
	var row := FightStart.start_row(id.x, id.y)
	var known := id.x >= 0                              # a stage of the DVD: without a record the default placement (FightStart.DEFAULT_START)
	var pos := Vector3.ZERO
	var facing := 0.0
	if known:
		var p: Dictionary = FightStart.place(row, true, Vector2.ZERO, -1, -1, battle_kind in [1, 2])[s]
		pos = p.pos
		facing = p.facing
	pos.y = start_floor(pos)
	return {"pos": pos, "yaw": FightStart.yaw(facing), "row": row, "known": known}


## FUN_001c2980 on the stage's collision table (FightStart.start_floor): the start floor under p.
func start_floor(p: Vector3) -> float:
	return FightStart.start_floor(floors, p)


## FUN_001c28d8 in mode 0 on the collision table (StagePush.floor_at): the first floor polygon of the (x, z) cell's list,
## skipping ring-out and water, -40 without one.  Every viewer caller asks mode 0: the snow and rain (FUN_002e73c8 /
## FUN_002ec960), the stage grass (FUN_002f7698) and the springs (FUN_001cb1e8, _floor_under).
func _floor_height(x: float, z: float) -> float:
	return floors.floor_at(x, z)[0]


## The stage id of a stage glb named stage_NNNN (its a4 slot), -1 if unknown.
func _stage_id(path: String) -> int:
	return FightStart.stage_of_path(path).x


## Bout side s's ring-edge level from the polygons under its root p (FUN_001bcbf0, StagePush.ring_level_at; RING_KEEP keeps it).
func _ring_level(s: int, p: Vector3) -> void:
	var lv := floors.ring_level_at(p.x, p.z)
	if lv != StagePush.RING_KEEP:
		ring_levels[s] = lv


## FUN_001efc38: the wind at both fighters, each at its own point (+0x4450) and ring-edge level, by bout side; the emitters step.
## A bout's are the memory's, of the frame before; without one the drawn fighters'.
func _wind_root() -> Array[Vector3]:
	if bout == null or not vm_on:
		return wind.fighters_step(_side_points(), ring_levels)
	var m := bout.m
	var loaded := m.has(MotionVM.g(StagePush.LOADED_TABLE)) and m.u8(MotionVM.g(StagePush.LOADED_TABLE)) != 0
	var levels := [0, 0]
	var at := []
	for s in 2:
		at.append(m.v3(rigs[s].fm.f + 0x4450))
		if loaded:
			levels[s] = m.s32(BoutCamera.g(BoutCamera.RING_LEVEL) + 4 * s)
	return wind.fighters_step(at, levels)


## The bout's attack gusts (FUN_001e8190, from FUN_001b5ed0): the frame the active window of fighter `f`'s attack record `rec`
## opens, at the matrix slot of its hit zones (the pose of the frame before), either fighter's.
func _attack_opens(f: int, rec: int) -> void:
	if wind == null or not attacks_on:
		return
	var m := bout.m
	var row := f + WorldStep.ARRAYS + m.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE + StageWind.attack_slot(m.u32(rec)) * WorldStep.SLOT
	if wind.attack_gust([m.s16(rec + 8), m.s16(rec + 0xe), m.s16(rec + 0x26)], m.u16(rec + 0x34), m.f32(f + MotionVM.F_FACING),
			m.v3(row + 0x30), m.s32(f + 0x3b68) == 2):
		attack_gusts += 1


## One spring frame of both fighters (the command line's fighter first), each in the wind at its own point: the bout's tick has
## run the WindRoot (_wind_root); without one the root runs here, after the ring-edge levels and the shown clip's gust.  The 2nd
## task's reset requests (FighterMotion.take_spring_reset: the round starts, the K.O. replay's, the ending's cuts): the states
## zeroed and 10 passes this frame.
func _swing_frame() -> void:
	if enbu_id >= 0:
		_enbu()
	if vm_on and bout:
		if not wind_frames.is_empty():
			winds.assign(wind_frames.pop_front())
	else:
		_ring_level(side, _root_point())
		_ring_level(1 - side, p2_point)
		if attacks_on:
			_attack_gust()
		winds.assign(_wind_root())
	var order := _spring_order()
	var frozen := bout != null and bout.round.frozen()    # the K.O. replay: the 1ST task runs the pass (mode 1) on the recorded
	var resets := []                                      # pose; a request waits for the 2ND task behind the replay
	for r in order:
		resets.append(r.fm != null and not frozen and r.fm.take_spring_reset())
	if resets[0]:
		swing_resets += 1
	for i in order.size():
		order[i].swing_frame(winds[order[i].side], _floor_under, resets[i], frozen)


## The floor under a fighter's root p for its springs (sc3_collision_pass: FUN_001c28d8 mode 0 at slot 1's x / z, _floor_height).
func _floor_under(p: Vector3) -> float:
	return _floor_height(p.x, p.z)


## Without a bout: the attack of the clip's first motion with one blows its gust on the frame its active window opens
## (FUN_001b5ed0; the bout's: _attack_opens).
func _attack_gust() -> void:
	var list: Array = rig.attacks.get(_clip_name(), [])
	var f := int(_clip_time() * TICKS + 1e-4)
	if not list.is_empty() and attack_frame < int(list[0]["start"]) and f >= int(list[0]["start"]):
		var origins := {}
		var root_m: Transform3D = rig.motion_node.global_transform if rig.motion_node else Transform3D.IDENTITY
		origins[1] = root_m.origin
		var g := rig.skeleton.global_transform
		for bone in ENBU_BONES:
			var b := rig.skeleton.find_bone(ENBU_BONES[bone])
			if b >= 0:
				origins[bone + 2] = (g * rig.skeleton.get_bone_global_pose(b)).origin
		var z := root_m.basis.z         # facing = atan2 of the root slot's z axis (fighter + 0x43d4, model.md 5.6)
		if wind.attack_gust_record(list[0], atan2(z.x, z.z) / TAU, origins):
			attack_gusts += 1
	attack_frame = f


## The light loop over `steps` game frames (frame_steps): `_light_frame` each (the fighters' constants on the last), and while
## the stage animation is off (--stage-anim=off / A freeze the stage alone) the fighters' op-8 UV animations, which
## `_stage_frame` steps otherwise.
func _light_ticks(steps: int) -> void:
	for i in steps:
		if not stage_anim_on:
			_fighters_model(FRAME)
		_light_frame(i == steps - 1)
		if bench:
			bench.lap("light, shown step" if i == steps - 1 else "light, step")


## One drawn frame of the shown fighters' own animations (FighterRig.step_model): from `_stage_frame` (before StageGlow.sync) or
## `_light_ticks`.
func _fighters_model(dt: float) -> void:
	for r in rigs:
		if r.node.is_visible_in_tree():
			r.step_model(dt)


## One game frame of the stage with this frame's camera and the fighter as the occluder target: its programs, gimmicks,
## effects and sounds every frame; with `present` (the drawn frame's last step, frame_steps) also what only the picture
## shows: the nodes' matrices, visibility and fades (StageAnim.apply), the materials' copies (StageShade / StageGlow sync)
## and the effects' meshes (draw).  Nothing in a frame reads them back.  In a battle load the stage's tasks wait for its
## stage load and its model's draw for the stage shown (_stage_clock); the fighters' parts (UV, dust, blades) and the buses run.
## Regression: they ran from the load's first frame, 165 game frames ahead of the game's at the fight's start.
func _stage_frame(dt: float, present := true) -> void:
	var tasks := stage_held == 0 and not (stage_fx and stage_fx.waiting)
	stage_held = maxi(stage_held - 1, 0)
	var drawn := tasks and stream_held == 0 and not stream_waiting
	stream_held = maxi(stream_held - 1, 0)
	if tasks:
		stage_steps += 1
	if drawn:
		stream_steps += 1
	stage_anim.fighters = _stage_fighters()
	track_frame += 1
	if break_group >= 0:
		stage_anim.break_group(break_group, _fighter_point() + Basis(Vector3.UP, fighter_yaw).z * 0.5 + Vector3(0, 1, 0), 1.0,
				_breaking_view())
		break_group = -1
	if stage_anim.walls and (wall_crack >= 0 or wall_break >= 0):
		if wall_crack >= 0:
			stage_anim.walls.crack(wall_crack)
		if wall_break >= 0:
			stage_anim.walls.break_at(wall_break, _fighter_point() + Basis(Vector3.UP, fighter_yaw).z * 0.5)
		wall_crack = -1
		wall_break = -1
	if tasks:
		stage_fx.muted = bout != null and not SoundSE.allowed(bout.vm)
		stage_fx.lightning_step(cameras.weighted_eye(camera), stage_anim)   # writes the weight words this frame's node programs read
		stage_anim.wind = wind.far if wind else Vector3.ZERO
		stage_anim.step(dt, camera.global_transform, camera.get_frustum(), _occluder_targets(), drawn, cameras.weighted_eye(camera))
	if present and drawn:
		stage_anim.apply()
	if drawn:
		stage_tex.step(dt, camera)
	_fighters_model(dt)                              # before StageGlow.sync: the marks follow the offsets
	if present and drawn:
		stage_shade.sync()
		if stage_glow:
			stage_glow.sync()
	if tasks:
		if stage_haze:
			stage_haze.step()
		stage_fx.fighters = _side_points()
		stage_fx.view = cameras.task_view(camera)
		stage_fx.shown = _bodies_shown()
		stage_fx.phase = bout.round.phase() if bout else 0
		stage_fx.step(dt, camera, stage_anim.scene_inverse(), wind, _floor_height, _fighter_point())
		stage_fx.splash_step(stage_anim.waves, stage_anim.scene_inverse())
	audio.stage_sounds()
	_stage_smokes()
	audio.loop_mix(tasks)
	audio.room.follow()
	if wall_hit_at:                                      # --wall-hit
		_wall_impact(side, rig.slot_world(1).origin, -rig.node.global_transform.basis.z)
		wall_hit_at = false
	if grass_pool:                                       # the grass blades (frame steps, blown by the stage wind)
		if dt > 0.0:
			grass_pool.step(func(p): return wind.sample(p) if wind else Vector3.ZERO)
		if present:
			grass_pool.draw(camera.global_transform)
	if not tasks:                                         # the stage's effect objects below are its tasks too
		return
	if not stage_fx.grass.is_empty() and not grass_off:  # type 65: the drifting grass blades (frame steps)
		var vp := camera.get_viewport().get_visible_rect().size
		var ty := tan(deg_to_rad(camera.fov) * 0.5)
		for gr in stage_fx.grass:
			gr.twister = command_fx.twister if command_fx else {}
			if dt > 0.0:
				gr.step(stage_fx.view, Vector2(ty * vp.x / vp.y, ty), _floor_height)
			if present:
				gr.draw()
	for cs in stage_fx.cascades:                         # type 14: the falling-water streaks (frame steps)
		if dt > 0.0 and not cascade_off:
			cs.step(cameras.weighted_eye(camera))
		if present:
			cs.draw(camera.global_transform)
	if splash_at:
		_splash(side)
		splash_at = false
	if stage_fx.water:                                    # type 29: the water splashes (frame steps)
		var fwd: Vector3 = -(stage_fx.view as Transform3D).basis.z
		if dt > 0.0:
			stage_fx.water.step(atan2(fwd.y, Vector2(fwd.x, fwd.z).length()) / TAU)
		if present:
			stage_fx.water.draw()
	if stage_fx.breath:                                   # type 24: both fighters' breath (by bout side)
		var states := [[0, 0], [0, 0]]
		for r in rigs:
			if r.fm:
				states[r.side] = r.state()
		if breath_time > 0.0:                            # --breath: the command line's fighter's
			stage_fx.breath.breathe(side, breath_time, true, states[side][0], states[side][1])
			breath_time = 0.0
		var winds := [Vector3.ZERO, Vector3.ZERO]
		if wind:
			winds[side] = wind.sample(_fighter_point() + Vector3(0, 1, 0))
			if rigs.size() == 2:
				winds[1 - side] = wind.sample(p2_point + Vector3(0, 1, 0))
		stage_fx.breath.step(dt, func(s: int, slot: int) -> Transform3D: return _rig_of_side(s).face_slot(slot), winds, states)
		if present:
			stage_fx.breath.draw(camera.global_transform, states)


## A camera track as written by `tools/a4_parse.py track <file> <csv>`: rows block, frame, eye xyz, target xyz.
static func load_track(path: String) -> Array:
	var out := []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("no camera track at " + path)
		return out
	f.get_csv_line()
	while not f.eof_reached():
		var r := f.get_csv_line()
		if r.size() >= 8:
			out.append([Vector3(r[2].to_float(), r[3].to_float(), r[4].to_float()), Vector3(r[5].to_float(), r[6].to_float(), r[7].to_float())])
	return out


## The command line's fighter as the stage's gimmicks see it (StageAnim.fighters): root and body point (both the wind's point
## here), fighter id (unknown here: -1) and the world matrices of the feet and weapon slots 15 / 19 / 21 / 22; there is no
## second fighter.
func _stage_fighters() -> Array:
	var sk := rig.skeleton
	if sk == null:
		return [{root = _fighter_point(), body = _fighter_point(), id = -1, active = true, bones = []}]
	var g := sk.global_transform
	var bones := []
	for slot in StageAnim.FLOCK_PECK:
		var b := sk.find_bone(ENBU_BONES[slot])
		if b < 0:
			return [{root = _fighter_point(), body = _fighter_point(), id = -1, active = true, bones = []}]
		bones.append(g * sk.get_bone_global_pose(b))
	return [{root = _fighter_point(), body = _fighter_point(), id = -1, active = true, bones = bones}]


## The command line's fighter's position the wind samples (fighter + 0x4450: taken as the root slot over the stand height [L]).
func _fighter_point() -> Vector3:
	if rig.motion_node:
		return Vector3(rig.motion_node.global_position.x, fighter_pos.y, rig.motion_node.global_position.z)
	return fighter_pos


## The points the stage's occluders keep in view: the bout's (Bout.seen), both fighters' in the fight.
func _occluder_targets() -> Array:
	return bout.seen if bout and vm_on else [_fighter_point() + Vector3(0, OCC_TARGET_HEIGHT, 0)]


## The command line's fighter's root slot (root_motion; the ring-edge level under it without a bout).
func _root_point() -> Vector3:
	return rig.motion_node.global_position if rig.motion_node else fighter_pos


## Both fighters' wind points by bout side (the command line's _fighter_point, the other's p2_point).
func _side_points() -> Array:
	return [_fighter_point(), p2_point] if side == 0 else [p2_point, _fighter_point()]


## Per side whether the body model is drawn (what the petals take their shadows' light by).
func _bodies_shown() -> Array:
	return [0, 1].map(func(i: int) -> bool: return i < rigs.size() and rigs[i] != null and rigs[i].node != null and FighterRig.body_drawn(rigs[i].node))


## EnbuWind: this frame's world matrices of the sample bones against the previous frame's.
func _enbu() -> void:
	var cur := {}
	var sk := rig.skeleton
	var g := sk.global_transform
	for e in ENBU_BONES:
		var b := sk.find_bone(ENBU_BONES[e])
		if b >= 0:
			cur[e] = g * sk.get_bone_global_pose(b)
	if not enbu_prev.is_empty():
		wind.enbu(enbu_prev, cur, StageWind.enbu_points(enbu_id))
	enbu_prev = cur


## Both fighters' springs settled from their poses, the command line's fighter's first (the start, a clip jump, F).
func _swing_settle() -> void:
	for r in _spring_order():
		r.swing_frame(winds[r.side], _floor_under, true)


## The fighters in their springs' order: the command line's first.
func _spring_order() -> Array[FighterRig]:
	var order: Array[FighterRig] = [rig]
	for r in rigs:
		if r != rig:
			order.append(r)
	return order


## Key F: the springs off (both fighters' spring bones back at rest) or on again, settled from the pose.
func toggle_springs() -> void:
	if rig.swing == null:
		return
	swing_on = not swing_on
	if swing_on:
		_swing_settle()
		return
	for r in rigs:
		if r.swing:
			for sp in r.swing.springs:
				if r.swing_bones.has(sp.bone):
					r.skeleton.reset_bone_pose(r.swing_bones[sp.bone])


func _update_root() -> void:
	if vm_on and rig.fm:
		return
	if rig.motion_node and not root_motion:
		# keep the height of the root slot, drop the travel in the ground plane
		rig.motion_node.position = Vector3(0, rig.motion_node.position.y, 0)


## The view's eye as the game's logic reads it (BoutCameras.eye); without a camera the origin.
func game_eye() -> Vector3:
	return cameras.eye(camera) if camera else Vector3.ZERO


## The eye the stage's tasks and the loops' mix hear from (FUN_00135d60, BoutCameras.weighted_eye).
func sound_eye() -> Vector3:
	return cameras.weighted_eye(camera) if camera else Vector3.ZERO


## What 6022's and 6025's debris turn to (FUN_0016f648): the drawn view's axes from the weighted eye.
func _breaking_view() -> Transform3D:
	return Transform3D(camera.global_transform.basis, cameras.weighted_eye(camera))


## The view's target as the stage's tasks and the loops' mix read it, after the effects (BoutCameras.late_target).
func sound_target() -> Vector3:
	return cameras.late_target(cam_target)


func _update_camera() -> void:
	if not track.is_empty():               # a4 camera track (stage-geometry.md 7): eye and target per frame [H: 60 frames a second]
		var e: Array = track[track_frame % track.size()]
		camera.look_at_from_position(e[0], e[1], Vector3.UP)
		cam_target = e[1]
		return
	if cameras.apply(camera):                 # the director's blend: the game's cameras, the showcase, an intro track
		cam_target = cameras.target()
		return
	var target := Vector3(0, cam_height, 0)
	if rig.motion_node:
		target = Vector3(rig.motion_node.global_position.x, fighter_pos.y + cam_height, rig.motion_node.global_position.z)
	target += cam_pan
	var yaw := cam_yaw + fighter_yaw
	var off := Vector3(sin(yaw) * cos(cam_pitch), sin(cam_pitch), cos(yaw) * cos(cam_pitch)) * cam_dist
	camera.look_at_from_position(target + off, target, Vector3.UP)
	cam_target = target


## Move the camera target in the view plane by a screen-space delta (pixels); the speed follows the zoom.
func _pan(rel: Vector2) -> void:
	var k := cam_dist * 0.0015
	cam_pan += (-camera.global_basis.x * rel.x + camera.global_basis.y * rel.y) * k


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if vm_on and rig.fm and Pad.P1_KEYS.has(Pad.key_of(event)):
			return
		if flow_scene != "":                                    # a flow's bout: no viewer keys (the arcade reads Start and the coins)
			return
		match event.keycode:
			KEY_RIGHT:
				clip_index = (clip_index + 1) % clips.size()
				_play()
			KEY_LEFT:
				clip_index = (clip_index - 1 + clips.size()) % clips.size()
				_play()
			KEY_R:
				root_motion = not root_motion
			KEY_C:
				cam_pan = Vector3.ZERO
			KEY_BACKSPACE:                                       # back to the character select
				if ResourceLoader.exists(SELECT) and is_inside_tree() and get_tree().current_scene == self:
					next_bout = null
					get_tree().change_scene_to_file(SELECT)
			KEY_COMMA, KEY_PERIOD:
				switch_to("fighter_", 1 if event.keycode == KEY_PERIOD else -1)
			KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
				switch_to("stage_", 1 if event.keycode == KEY_BRACKETRIGHT else -1)
			KEY_PAGEUP, KEY_PAGEDOWN, KEY_MINUS, KEY_EQUAL:      # - / = for keyboards without Page keys (Mac: also Fn + Up / Down)
				pick_motion(1 if event.keycode in [KEY_PAGEDOWN, KEY_EQUAL] else -1, event.shift_pressed)
			KEY_G:
				ruler.visible = not ruler.visible
			KEY_F:
				toggle_springs()
			KEY_W:
				wind.enabled = not wind.enabled
			KEY_A:
				stage_anim_on = not stage_anim_on
				if stage_anim_on:
					_stage_frame(0.0)
				else:
					stage_anim.rest()
			KEY_SPACE:
				paused = not paused
	elif event is InputEventMouse and flow_scene != "" and Input.is_emulating_touch_from_mouse():
		return                                                  # --touch: the mouse plays the touch controls, not the camera
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed and not event.shift_pressed
			panning = event.pressed and event.shift_pressed
		elif event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			cam_dist = maxf(0.8, cam_dist * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			cam_dist = minf(60.0, cam_dist * 1.1)
	elif event is InputEventMouseMotion:
		if panning:
			_pan(event.relative)
		elif dragging:
			cam_yaw -= event.relative.x * 0.01
			cam_pitch = clampf(cam_pitch + event.relative.y * 0.01, -1.2, 1.4)
	elif event is InputEventPanGesture:          # trackpad two-finger scroll
		_pan(-event.delta * 12.0)
	elif event is InputEventMagnifyGesture:      # trackpad pinch
		cam_dist = clampf(cam_dist / event.factor, 0.8, 60.0)


func _exit_tree() -> void:
	if pad_log and pad_log_path != "" and not pad_log.save(pad_log_path):
		push_warning("cannot write the pad record %s" % pad_log_path)
	GsDepth.set_brightness(1.0)
	for r in rigs:                                        # the models go: their lights off the list, which their fighters hold too
		_end_side_lights(r.side)
	if bout:                                              # a scene change (a reload, the flow's return): the bout frees
		if GameFlow.current and bout.round.bgm == GameFlow.current.bgm:
			bout.round.bgm.bind(null)                     # the game's BGM back to the flow's words and frame
		if GameFlow.current and GameFlow.current.live_bout == bout:
			GameFlow.current.live_bout = null
		bout.dispose()
