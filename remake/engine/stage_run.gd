class_name StageRun
extends RefCounted
## The stage's own systems in a scene without fighters, beside its node animation (StageAnim): the select's background and
## previewed stage (SelectView3D), the title's, the mode select's and the ranking's stage (TitleView).  Every scene that loads a
## stage registers the model's node records (the stage load task A10 0x1e9d38 `STG_MDL` and the select's background loader:
## FUN_00117318 = the effect objects FUN_001621f8 (kind 2), the movers FUN_00162608, the gimmick objects FUN_0016bbd8, the
## instance motion FUN_00162b90 and the screen filters FUN_00174608 (kind 6); docs/formats/stage-geometry.md 3.1); the stage load
## also loads the stage's sound bank (chunk 10 `STAGE SOUND`, FUN_0027adb0) and, in the battle loader's scene 0xb (the select),
## keys on the loop voices (FUN_0027c690 with the bus 11's ramp) [C code].  So such a scene runs, after StageAnim's step:
## * the effect objects (StageFx: snow, rain, petals, lens flares, lightning re-colouring the scene's StageLights, ...) with the
##   wind root (StageWind), the type-68 sound objects and the loop voices (StageSound).  The root is the arcade's one top-level
##   task, which outlives the scenes (GameFlow.wind_root, StageWind.new_root): a stage's wind record rebuilds its emitters
##   (FUN_001f09e0 -> StageWind.rebuild; a stage without one leaves them), its scale is the last battle's, and the scene steps it
##   once a frame (`step_wind`: the select's previewed stage shares the background's root, which the background steps);
## * the screen filters: StageGlow and StageHaze in the camera's compositor before GammaFrame;
## * the FUN_0027c460 requests of the effects, the gimmick objects and the sound objects (StageFx / StageAnim / StageSound
##   `sounds`), each keyed on through the sound engine's gate FUN_002780f0 (`bgm`, Bgm.allowed: the title and the ranking are
##   silent unless SOUND IN ATTRACT MODE) and heard at its bus's gain (Bgm.buses, SoundBus.gain): the stage bank plays on bus 11
##   [C data: the entries 0xbe .. 0xd0 of every stage bank], which the menus' slider 4 at 0 silences in the mode select and the
##   select (GameFlow.menu_sliders);
## * the gimmick objects' smokes (StageAnim `smokes`: the animals' dust) on FighterFx, with the floor class under each.
## Without the arcade's flow (the standalone select, `listen` not called) nothing sounds.  The effects and the players live
## under `parent` (the stage's node), so they go with it.  [C code; the effects under the select's brightness word, GsDepth.brightness; L: the
## floor table under the smokes]

const TICK := 1.0 / 59.94
const VOICES := 16                        # the one-shot players (BoutSound.SOUND_VOICES)
const SILENT_DB := -100.0                 # linear_to_db's floor for a gain of 0

var id := -1                              # the game's stage id (DAT_00419c8c; -1: the select's background)
var parent: Node
var fx: StageFx
var wind: StageWind                       # the scene's wind root (shared: `root` of _init), else the stage's own
var step_wind := true                     # `frame` steps the root (one StageRun of the scene does)
var glow: StageGlow                       # null without a type-1 filter
var haze: StageHaze                       # null without a type-2 filter
var smoke: FighterFx
var stage_sound: StageSound
var floors: StagePush
var sound: SoundSE                        # the stage's bank, null without one or without the converted banks
var bgm: Bgm                              # the arcade's sound engine state: the gate FUN_002780f0 and the buses; null: silent
var buses: SoundBus                       # its buses (Bgm.buses)
var players: Array = []                   # the one-shot voices, the least recently started first
var loops: Array = []                     # [[voice, AudioStreamPlayer3D, bus]]: the keyed-on loop voices
var played := 0                           # the requests keyed on
var dropped := 0                          # the requests the gate (or a missing bank entry) dropped
var spawned := 0                          # the smokes handed to FighterFx
var _camera: Camera3D


## The systems of the stage with the root extras `ex` and id `stage_id`, their nodes under `parent`; `anim` its StageAnim (the
## host steps it through `frame`), `lights` the scene's light list (LgtLight / MeteoSun re-colour it), null without; `root` the
## scene's wind root, which the stage's wind record rebuilds (null: a root of the stage's own at the bout's scale, the views
## outside the arcade's flow), stepped by `frame` when `steps`.
func _init(ex: Dictionary, stage_id: int, node: Node, anim: StageAnim, lights: StageLights = null, root: StageWind = null,
		steps := true) -> void:
	id = stage_id
	parent = node
	var fx_ex: Dictionary = ex.get("sc3_stage_fx", {})
	fx = StageFx.new(fx_ex, id)
	fx.bind(parent)
	fx.lights = lights
	if lights and not fx.lightning.is_empty():          # FUN_00159dc8 creates LgtLight with the first lightning record
		lights.lgt_create()
	if root:
		wind = root
		if ex.has("sc3_wind"):                             # FUN_001f09e0: only a stage with a wind record (type 5)
			root.rebuild(ex.sc3_wind)
	else:
		wind = StageWind.new(ex.get("sc3_wind", {}), 0, false)
	step_wind = steps
	glow = StageGlow.from_filters(ex.get("sc3_stage_filter", []))
	if glow:
		glow.mark(node, ex.get("sc3_glow_mask", {}))      # after StageShade.bind (SelectView3D.instance_stage)
	haze = StageHaze.from_filters(ex.get("sc3_stage_filter", []))
	smoke = FighterFx.new(fx.smoke, id, 0, fx, parent)
	# the select's background's collision table is never loaded (docs/04 2.2.2 "The 3D background"): the flat fallback
	floors = FightStart.table_floors(Marshalls.base64_to_raw(ex.get("sc3_collision_table", "")) if id >= 0 else PackedByteArray())
	var objs: Array = fx_ex.get("objects", [])
	stage_sound = StageSound.new(id, objs.filter(func(o): return int(o.type) == StageSound.TYPE), fx.model_mats)
	fx.stage_sound = stage_sound
	if GameFlow.current:                                # the game's one state of each generator: the flow's
		for o in [anim, fx, stage_sound, haze, wind, smoke, lights]:
			if o:
				o.share(GameFlow.current.rng)
	if lights:
		ClipLights.attach(anim, lights)
	anim.stage_id = id
	anim.sound_slots = stage_sound.slots
	var bank := String(ex.get("sc3_sound", {}).get("bank", ""))
	if bank != "":
		sound = SoundSE.new()
		sound.stage = bank


## The arcade's wind root (GameFlow.wind_root) for a view's stage, null outside the arcade's flow (the stage's own root).
static func arcade_root() -> StageWind:
	return GameFlow.current.wind_root if GameFlow.current else null


## After StageTex's step and StageShade.sync: the glow mask's UV offsets (StageGlow.sync).
func sync() -> void:
	if glow:
		glow.sync()


## The scene's view: the glow and the haze in its camera's compositor.
func view(camera: Camera3D) -> void:
	_camera = camera
	for f in [glow, haze]:
		if f and camera:
			GammaFrame.add_before(camera, f)        # on the frame buffer's values, then their decoding


## The arcade's sound engine (`state`: GameFlow.bgm, its gate and buses); null leaves the stage silent.
func listen(state: Bgm) -> void:
	bgm = state
	buses = state.buses if state else null
	stage_sound.buses = buses


## The sound engine's gate is open (FUN_002780f0).
func audible() -> bool:
	return bgm != null and bgm.allowed()


## FUN_0027c690 (the stage load in scene 0xb): the bus 11's ramp from 0 (StageSound.start: SoundBus.loops_start) and the stage's
## loop voices keyed on, each heard by `frame` at its mix x its bus's gain.  Nothing behind a closed gate.
func start_loops() -> void:
	if sound == null or not audible():
		return
	for v in stage_sound.start():
		var r := sound.stage_request(int(v.index))
		if r.is_empty():
			continue
		var pl := _player()
		pl.stream = r.stream
		pl.volume_db = SILENT_DB
		pl.play()
		loops.append([int(v.voice), pl, int(r.get("bus", -1))])


## The stage goes: its voices stopped and freed (FUN_0027c848 at the next stage's request), its filters off the view.
func release() -> void:
	for pl in players:
		(pl as AudioStreamPlayer3D).stop()
		(pl as Node).queue_free()
	for lp in loops:
		(lp[1] as AudioStreamPlayer3D).stop()
		(lp[1] as Node).queue_free()
	players.clear()
	loops.clear()
	for f in [glow, haze]:
		if f and _camera:
			GammaFrame.remove(_camera, f)


## One game frame of the stage after the camera moved: the lightning (before the node programs read its weight words), the node
## animation, the wind and the effect objects, the haze's grid, the requests (sounds, smokes), the smokes' step and the loop
## voices' mix.  `target` = the camera's look-at point (its +0x20), which the positional mix hears from.
func frame(anim: StageAnim, camera: Camera3D, target: Vector3, drawn := true) -> void:
	var cam := camera.global_transform
	fx.lightning_step(cam.origin, anim)
	anim.wind = wind.sample(StageWind.FAR_POINT) if wind else Vector3.ZERO       # this frame's: `wind.step` below returns the same
	anim.step(TICK, cam, camera.get_frustum(), [], drawn)
	anim.apply()
	if step_wind:
		wind.step()
	var inv := anim.scene_inverse()
	fx.step(TICK, camera, inv, wind, _floor_height)
	fx.splash_step(anim.waves, inv)
	if not fx.grass.is_empty():                        # type 65's blades (no Twister: the fighters' command)
		var vp := camera.get_viewport().get_visible_rect().size
		var ty := tan(deg_to_rad(camera.fov) * 0.5)
		for gr in fx.grass:
			gr.step(cam, Vector2(ty * vp.x / vp.y, ty), _floor_height)
			gr.draw()
	for cs in fx.cascades:
		cs.step(cam.origin)
		cs.draw(cam)
	if haze:
		haze.step()
	var motion := anim.scene_motion()
	stage_sound.step(TICK, cam.origin, anim.world, motion)
	for q in [fx.sounds, anim.sounds, stage_sound.sounds]:
		for e in q:
			_play(int(e[0]), e[1], cam.origin, target)
		q.clear()
	smoke.step(func(_s: int) -> Transform3D: return Transform3D.IDENTITY, _ground, wind)
	for sm in anim.smokes:                             # FUN_00169918's dust: the floor class under it (FUN_001bf6f8); it moves from the
		# next frame on, the stage's tasks run after the effects' [C capture]
		var p: Vector3 = sm.p
		if smoke.spawn(float(sm.s), float(sm.life), p, sm.v, sm.colour, int(_ground(p.x, p.z).y)):
			spawned += 1
	anim.smokes.clear()
	for lp in loops:                                    # FUN_00279958: each loop voice's volume and place
		var m := stage_sound.mix(int(lp[0]), cam.origin, target, motion)
		var pl: AudioStreamPlayer3D = lp[1]
		pl.global_position = motion * (stage_sound.slots[int(lp[0])] as Vector3)
		pl.volume_db = _db(float(m.volume), int(lp[2]))


## FUN_0027c460: stage-bank entry `index` at `at`, heard from `eye` looking at `target`, behind the gate.
func _play(index: int, at: Vector3, eye: Vector3, target: Vector3) -> void:
	var r := sound.positional(index, at, eye, target) if sound and audible() else {}
	if r.is_empty() or r.get("stream") == null:
		dropped += 1
		return
	var pick: AudioStreamPlayer3D = null
	for pl in players:
		if not (pl as AudioStreamPlayer3D).playing:
			pick = pl
			break
	if pick == null:
		if players.size() < VOICES:
			pick = _player()
		else:
			pick = players[0]
	players.erase(pick)
	players.append(pick)                                # the least recently started first
	pick.stream = r.stream
	pick.pitch_scale = float(r.pitch)
	pick.global_position = at                           # Godot pans by the direction (the game's pan word [L])
	pick.volume_db = _db(minf(float(r.volume), 1.0), int(r.get("bus", -1)))   # [H: the key-on clamps]
	pick.play()
	played += 1


## A level x its bus's gain in dB.
func _db(level: float, bus: int) -> float:
	var g := level * (buses.gain(bus) if buses else 0.0)
	return linear_to_db(g) if g > 0.0 else SILENT_DB


func _player() -> AudioStreamPlayer3D:
	var pl := AudioStreamPlayer3D.new()
	pl.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED   # the game's own distance volume (SoundSE.stage_mix)
	parent.add_child(pl)
	return pl


func _ground(x: float, z: float) -> Vector2:
	return floors.ground_at(x, z)


func _floor_height(x: float, z: float) -> float:
	return floors.floor_at(x, z)[0]
