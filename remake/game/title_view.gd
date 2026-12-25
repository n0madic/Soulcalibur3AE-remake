class_name TitleView
extends SubViewportContainer
## The title's 3D half (sc3_scene06_update_title, GameFlow.TITLE_*; docs/03 2.2 "The title"): stage GameFlow.TITLE_STAGE (a4/0778,
## whose models are the SOULCALIBUR III ARCADE EDITION logo, its lightning and the sky, moved by the stage's node animation)
## under its own light table, seen by the FreeCamera from GameFlow.TITLE_EYE toward TITLE_TARGET with the cameras' projection
## (617.68 over the 448 lines, SelectPreview.fov_degrees).  The arcade steps it once a game frame from the title's time 0 on
## (`tick`, GameFlow.title_time), after the frames the stage ran in the dark before it (`lead`).  Without the stage's glb (make
## import) `ok` is false and the title keeps its text.
## The mode select (FUN_00292fa8) shows its stage `ModeSelectView.STAGE` (a4/0764) the same way: the FreeCamera alone on
## sub-camera 6 at the same eye and target (`stage_id`).  The ranking screen (FUN_00285be8) shows the last bout's stage under
## the panorama (`play_panorama`: director mode 0xd, the stage's a4 slot K + 3 track on the director's track slot).
## The stage's other node records run too (StageRun: its effect objects, filters, gimmick sounds and smokes); its sounds key on
## through the arcade's gate (Bgm.allowed: the title and the ranking only with SOUND IN ATTRACT MODE) at the buses' gain (the
## mode select's slider 4 at 0), heard from the camera looking at TITLE_TARGET or the panorama's look-at point.
## [C code for the stage, the camera and the timing; the FreeCamera's smoothing (FUN_00132f88) is taken as at rest, L]

const NEAR := 0.05
const FAR := 30000.0                       # the viewer's
const TICK := 1.0 / 59.94
const BOOT_EYE := Vector3(-2.996535, 1.224144, 0)   # the GameCamera on two zeroed fighters (BoutCamera.reset, update)
const BOOT_TARGET := Vector3(0, 1.08, 0)
const TRACK_ROOT := 0x100000               # the panorama's EeMem: the views' root (CameraBlend) and the track file
const TRACK_FILE := 0x200000

var ok := false
var viewport: SubViewport
var camera: Camera3D
var world_env: WorldEnvironment
var stage := {}                            # SelectView3D.instance_stage: {root, anim, tex, shade, lights, bg, run, ex}
var frames := 0                            # the frames stepped (the title's +0x2c)
var shown_steps := 0                       # the model's draws among the stage's updates (`lead`'s too)
var stage_id := GameFlow.TITLE_STAGE       # the stage's code: the layout in bits 8 .. 11
var panorama := false                      # `play_panorama` was asked for: the ranking screen's view, playing or not
var track_mem: EeMem                       # the panorama's camera objects, null without one
var _dark: Array = []                      # the cameras (Transform3D) of the coming ticks before the scene's own (`lead`)
var _track: ThrowCamera
var _track_slot := 0
var _track_played := 0.0                   # the track's frame of the last step (its own word is a frame on, or held at the end)
var _track_frame := 0                      # the panorama's camera steps: the frame counter its track advances by


func _init(path := "", id := GameFlow.TITLE_STAGE) -> void:
	stage_id = id
	stretch = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.mesh_lod_threshold = 0.0               # every model whole, as the root viewport (project.godot)
	viewport.add_to_group(ScreenFit.VIEWS_3D)       # DEVICE OPTIONS' 3D SCALE as the root's
	add_child(viewport)
	if path == "":
		path = stage_path(stage_id)
	if path == "" or not ResourceLoader.exists(path):
		push_warning("title: no stage %d glb (make import); the screen has no 3D" % stage_id)
		return
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	world_env = WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)
	camera = Camera3D.new()
	camera.near = NEAR
	camera.far = FAR
	BoutCamera.set_gs_fov(camera, SelectPreview.fov_degrees())
	camera.transform = Transform3D(Basis.looking_at(GameFlow.TITLE_TARGET - GameFlow.TITLE_EYE, Vector3.UP), GameFlow.TITLE_EYE)
	GammaFrame.attach(camera)                        # the shaders write the frame buffer's values
	viewport.add_child(camera)
	stage = SelectView3D.instance_stage(load(path) as PackedScene, viewport, Roster.stage_of_code(stage_id).x,
			StageRun.arcade_root())
	if stage.lights:
		(stage.lights as StageLights).sun = SelectView3D.LIGHT_SUN
	if stage.bg:
		(stage.bg as StageBackground).bind(env)
	var run: StageRun = stage.run
	run.view(camera)
	run.listen(GameFlow.current.bgm if GameFlow.current else null)
	ok = true


## The glb of stage code `code` (Roster.stage_of_code; the title's GameFlow.TITLE_STAGE), "" without it.
static func stage_path(code := GameFlow.TITLE_STAGE) -> String:
	return SelectModel.new().stage_path(Roster.stage_of_code(code))


## The panorama (sc3_camera_director(0, 0xd): FUN_00224628's track slot of type 13 with the stage glb's
## `extras.sc3_panorama_track`, ThrowCamera.setup_track) from now on, its MotionCamera alone giving the view.  False without a
## track (an older export).
func play_panorama() -> bool:
	panorama = true
	if not ok:
		return false
	(stage.run as StageRun).bout_over()
	var raw := Marshalls.base64_to_raw(str((stage.get("ex", {}) as Dictionary).get("sc3_panorama_track", "")))
	if raw.size() <= 0x48:
		push_warning("title: stage %d has no panorama track (make assets, make import)" % stage_id)
		return false
	track_mem = EeMem.new()
	track_mem.add(TRACK_FILE, raw)
	track_mem.alloc(BoutCamera.g(ThrowCamera.FRAME_COUNT), 4)
	_track_slot = ThrowCamera.setup_track(track_mem, TRACK_ROOT, TRACK_FILE, true)
	_track = ThrowCamera.new(CameraDirector.new(track_mem, GameFlow.current.rng if GameFlow.current else null))
	_track.scene_inverse = (stage.anim as StageAnim).scene_inverse
	_camera_step()
	return true


## The camera's look-at point (its +0x20, which the stage sounds' mix hears from): the panorama's views' blend (the root's
## +0x20 .. 0x28), else the FreeCamera's TITLE_TARGET.
func target() -> Vector3:
	if track_mem:
		return Vector3(track_mem.f32(TRACK_ROOT + 0x20), track_mem.f32(TRACK_ROOT + 0x24), track_mem.f32(TRACK_ROOT + 0x28))
	return GameFlow.TITLE_TARGET


## The eye of the track's last played frame in the world, without the scene's motion: the views' at the next scene's first frame,
## which goes on with the track while the stage is gone.
func track_eye() -> Vector3:
	if not _track:
		return camera.position if ok else Vector3.ZERO
	var inverse := _track.scene_inverse
	var at := track_mem.f32(_track_slot + 4)
	_track.scene_inverse = Callable()
	track_mem.wf(_track_slot + 4, _track_played)
	_track.track_slot(_track_slot)                   # (the frame counter stands: the track does not advance)
	track_mem.wf(_track_slot + 4, at)
	_track.scene_inverse = inverse
	var cam := TRACK_ROOT + 0x1400
	return Vector3(track_mem.f32(cam + 0x1e0), track_mem.f32(cam + 0x1e4), track_mem.f32(cam + 0x1e8))


## One frame of the panorama's camera: the track slot, its MotionCamera, the views' blend; the Camera3D takes the result.
func _camera_step() -> void:
	_track_frame += 1
	track_mem.w32(BoutCamera.g(ThrowCamera.FRAME_COUNT), _track_frame)
	_track_played = track_mem.f32(_track_slot + 4)
	_track.track_slot(_track_slot)
	_track.motion_step(TRACK_ROOT + 0x1400)
	CameraBlend.blend(track_mem, TRACK_ROOT)
	camera.transform = CameraBlend.transform(track_mem, TRACK_ROOT)
	BoutCamera.set_gs_fov(camera, CameraBlend.fov(track_mem, TRACK_ROOT))


## The stage's `count` updates before the scene's own time 0: it comes in while the goto's dim still runs in the new scene
## (GameFlow.TITLE_LEAD), its tasks and node animation run from then on.  The scene's camera is set at its time 0 and drawn from
## the next frame on; until then the views show the GameCamera on what the last bout left (`cameras`: its frames up to time 0's,
## `dark_cameras`), and the blocks out of its view step no op 8: the clouds of the title's nodes 231 / 232 start their UVs 15
## frames before the logo's own, or with it, as that camera happens to look [C capture: four titles, frame by frame].
## Regressions: the clouds always 15 frames ahead, then never.  No `cameras`: the scene's own from the start (the mode select's
## stage, ModeSelectView.LEAD).
## `shown`: the model draws in the last so many of them (-1: in all).
func lead(count: int, cameras: Array = [], shown := -1) -> void:
	_dark = cameras.slice(-(count + 1))
	for i in count:
		tick(shown < 0 or count - i <= shown)
	frames = 0


## The cameras of the title's frames up to its time 0 (GameFlow.TITLE_DIM) after the bout that left `parked`
## (BoutViewer.parked; {}: none since the boot, whose fighters are all zero).
static func dark_cameras(parked: Dictionary) -> Array:
	if parked.is_empty():
		var boot := []
		boot.resize(GameFlow.TITLE_DIM)
		boot.fill(Transform3D(Basis.looking_at(BOOT_TARGET - BOOT_EYE, Vector3.UP), BOOT_EYE))
		return boot
	return parked.poses[0 if BoutCamera.left_first(parked.points[0], parked.points[1], parked.eye) else 1]


## One game frame of the stage: its node animation and other node records (StageRun), textures, lights and vertex shade, its sky;
## `drawn` false: before the stage is shown, without the model's own (its transform stream and textures).  The panorama's camera
## steps after the stage, on this frame's instance motion [C live, 2026-12-22: the order of the words' writes in the ranking's frames].
func tick(drawn := true) -> void:
	if not ok:
		return
	var cam := camera.global_transform
	if not _dark.is_empty():
		camera.transform = _dark.pop_front()
	(stage.run as StageRun).frame(stage.anim, camera, target(), drawn)
	if drawn:
		(stage.tex as StageTex).step(TICK, camera)
		shown_steps += 1
	if _track:
		_camera_step()
		cam = camera.global_transform
	camera.global_transform = cam
	if stage.lights:
		SelectView3D.light_stage(stage.lights, stage.shade, stage.tex, cam)
	(stage.shade as StageShade).sync()
	(stage.run as StageRun).sync()
	if stage.bg:
		(stage.bg as StageBackground).update(cam)
	frames += 1
