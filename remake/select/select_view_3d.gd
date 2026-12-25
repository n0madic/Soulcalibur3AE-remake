class_name SelectView3D
extends SubViewportContainer
## The character select's 3D half (docs/04 2.2.2 "The 3D background", "The camera and the preview placement", "The previews"):
## one camera at (0, 1, 2.8) looking along -z with the AttentionCamera's projection, the mode's background (select_bg_0038 ..
## 0040.glb, an arena model at the origin under its own light table: StageAnim, StageTex, StageShade, StageLights) and each
## side's preview fighter (FighterRig, the common KH11 with the select's pack in bank 2; SelectPreview's state machine, placement
## and slide) with its smoke (SelectSmoke over the MOYA sheet of select_ui.glb, on the preview's bones).  Both previews are the
## sides of one Bout, each the other's opponent (+0x22cc) as the select's two player objects are: a side whose files are not in
## stands as a fighter object without its model (the common KH11 only), placed by the select but not stepped, and a side's new
## fighter is spawned again in its place (Bout.respawn).  The preview's files load on a thread
## (ResourceLoader.load_threaded_request).  The preview then stays in its load state, its rig hidden but posed at the slide's
## far end, until the smoke's emitters stand on its bones in full (`_ready_side`).  Every request is fetched once (load_threaded_get):
## an unfetched one keeps its task and resource for good, so a preview the cursor left before its files came in hands them to
## `_stale`; the fetched resources stay held while the preview shows them (FighterRig's loads then hit the cache).  Without the
## select files it reports `ok` false and the select keeps its 2D grid.
## A headless run (the tests) loads each request on the main thread at once through the same bookkeeping (`threaded` false):
## Godot 4.7's dummy renderer keeps its textures in an RID owner that is not thread-safe (RID_PtrOwner<DummyTexture>, dummy
## texture_storage.h), so a loader thread allocating a texture while the main thread freed or initialised another left a
## queued init on a freed RID ("Parameter "t" is null") or a texture RID leaked at exit.  The real renderers' owners are.

const ASSETS := "res://assets"
const SELECT_MOTIONS := ASSETS + "/select_motions.glb"
const SELECT_UI := ASSETS + "/select_ui.glb"
const BG_STANDARD := 38                   # a2 0038: the select's background in the Standard and versus modes (background_of)
const NEAR := 0.05
const FAR := 30000.0                      # the viewer's; the backgrounds' sky planes stand 3 000 m off (z -3004 in 0038)
const TICK := 1.0 / 59.94
const CHOOSING := 0                       # the side's state byte (SelectPreview.step): choosing / confirmed and placed
const CONFIRMED := 0xc
const LIGHT_SUN := Vector4(0, 0, 0, 1)    # 0x39bb80 (the viewer's)
## The stage select (sc3_charselect_main state 6) turns sub-camera 5 about its target (FUN_00133908 / FUN_00133938): the yaw
## (turns) by stage id from B03 0x4d2270 plus YAW_OFFSET on a cursor move and while the stage loads (YAW_OFFSET alone from stage
## 0x1a and for the code 0x109), then YAW_STEP a frame, but on the stages of YAW_STILL.
const STAGE_YAW := [0.0, 0.75, 0.0, 0.5, 0.0, 0.32, 0.5, 0.35, 0.25, 0.9, 0.39999998, 0.9, 0.0, 0.5, 0.95, 0.16499999, 0.5, 0.0, 0.0, 0.52,
		0.5, 0.0, 0.346, 0.5, 0.0, 0.0]
const YAW_OFFSET := -0.023999998          # 0xbcc49ba5
const YAW_STEP := 0.00019999999           # 0x3951b717
const YAW_STILL := [4, 0x11]
const YAW_TABLE_END := 0x1a
const YAW_PLAIN_CODE := 0x109             # stage 9 in layout 1: YAW_OFFSET alone
## The previewed stage's light (channel 0's factor, FUN_001445d0): +0x2c from FADE_START by FADE_STEP a frame once loaded (clamped
## to -1 .. 1), the factor 1 + sin(0.75 + 0.25 clamp(+0x2c, 0, 1) turns).
const FADE_START := -0.099999994          # 0xbdcccccc
const FADE_STEP := 0.016666666
## The curtain task (vtable 0x4b4af0, FUN_0026a710 / FUN_0026a8e8 / FUN_0026a9b8): a black screen-wide quad over the 3D (its map
## sprite and STGNAME's dots on it: SelectView2D._map), its alpha up by CURTAIN_UP a frame while the stage's light is at 0 (+0xc4 =
## 0), down by CURTAIN_DOWN once it shows.
const VOICE_LINE := 2001                  # the motion command PLAY_VOICE_LINE (FUN_0027bc90 [B03 0x27b6d8]): voice id, [variant]
const CURTAIN_UP := 0.08333333
const CURTAIN_DOWN := 0.041666664
## The backdrops' mirrors (remake-own: the game draws the 4:3 frame alone, a wider window shows more 3D at the sides, ScreenFit):
## the sheets a background spans the 4:3 frame with end at its sides, which a wider window shows over the black frame background.
## 0038's far layers (node 0's sky plane, node 4's sky layer and bands at z -2966 .. -3004 over x -1877 .. 1801) end 5 px from a
## 16:9 window's left edge and 29 from its right at 720 lines; 0039's fog band on the horizon (x -32.8 .. 33.1 at z -38) ends at x
## 52 and 2522 of a 2560 x 1080 window; 0040's sky, one sheet sloping up towards the eye (y -6.9 at z -56.7, 0.296 per metre: its
## base, band and cloud layers over x -39.5 .. 39.3, the base narrowing from 35.2 to 22.8 towards the eye), shows its sides rising
## off the horizon from 16:9 on (the base's far corners at 0.59 of the depth, the clouds' at 0.67).  `mirror_backdrop` puts each
## such sheet's mirror image beyond its left and right ends, so it goes on as its own reflection; seen along -z the images lie
## beyond the 4:3 frame's edges (its half width 0.47 of the depth), and the turned camera of the stage select could see them in
## the frame, so they show only while the stage select is off (`_backdrop_frame`).  BACKDROPS: per background, node name -> groups
## of its glb surfaces (their indices before DrawLayers' split), each group mirrored as one picture about its ends: 0038's node 4
## about its sky layer's (its bands, pieces of sky, keep their places beside it, as node 0's plane), 0040's layers each about its
## own (they end centimetres apart).  0040's glow (surface 4) fades out before its ends; 0039's cloud dome closes over the frame
## background, its beams end as beams and its multiplying side layers (nodes 38 / 40) draw white.
const BACKDROPS := {
	38: {"node_0000": [[0]], "node_0004": [[0, 1, 2]]},
	39: {"node_0000": [[0]]},
	40: {"node_0001": [[0], [1], [2], [3], [5]]},
}

var ok := false
var viewport: SubViewport
var camera: Camera3D
var world_env: WorldEnvironment
var chrpos: Array = []                    # select_ui.glb sc3_select.chrpos: per fighter id [id, P1 x y z, P2 x y z]
var select_kh11 := {}                     # select_motions.glb sc3_kh11 (the common KH11, bank 2's frames)
var select_lib: AnimationLibrary
var select_extras := {}
var stage_anim: StageAnim
var stage_tex: StageTex
var stage_shade: StageShade
var lights: StageLights
var background: StageBackground
var background_run: StageRun               # the background's own systems (its effect objects and wind; StageRun)
var background_id := BG_STANDARD          # the a2 slot of the background (background_of)
var backdrop: Array[MeshInstance3D] = []   # the sheets' mirror images (mirror_backdrop)
var moya: Texture2D                       # select_ui.glb sc3_select.moya[0]: the smoke's 8 x 8 sheet
var smoke := SelectSmoke.new()
var bout: Bout = null                     # both previews' fighters (sides 0 / 1, each the other's opponent)
var sides: Array = []                     # per side: {preview, want, loading, res, rig, fm, confirmed, root, roll_want, roll}
var _stale: Array = []                    # requested paths of a left preview, fetched (and dropped) once they are in
var threaded := DisplayServer.get_name() != "headless"   # the requests load on threads (else at once on the main thread)
var _sync := {}                           # without threads: path -> [resource or null, requests not fetched]
var _acc := 0.0
var stage_on := false                     # the stage select runs (state 6): the previews hidden, the cursor's stage shown
var stage := {}                           # the previewed stage: {e, path, loading, root, anim, tex, shade, lights, bg, fade, alpha, moved}
var yaw := 0.0                            # sub-camera 5's yaw (turns)
var curtain := 0.0                        # the curtain task's alpha (its sprite's +0x2c)
var curtain_rising := true                # the curtain task's +0xc4 = 0
var curtain_rect: ColorRect
var english := true                       # the voice set of the previews' lines (DAT_00419840: the select sets it from the flow)
var buses: SoundBus = null                # the sound engine's buses (the flow's Bgm.buses): a line's gain; null: the default volume
var allowed := Callable()                 # the sound engine's gate (the flow's Bgm.allowed); invalid: SoundSE.allowed on the bout
var music: Bgm = null                     # the sound engine the previewed stage's sounds follow; null: the flow's in its scene 0xb
var sound: SoundSE                        # the previews' voice banks (sides 0 / 1: voice / voice_index); null without the banks
var room := VoiceRoom.new()               # the previews' voice lines


## The view on the background of a2 slot `bg` (background_of: 38 / 39 / 40 in the arcade's modes).
func _init(bg := BG_STANDARD) -> void:
	background_id = bg
	stretch = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.mesh_lod_threshold = 0.0               # every model whole, as the root viewport (project.godot)
	viewport.add_to_group(ScreenFit.VIEWS_3D)       # DEVICE OPTIONS' 3D SCALE as the root's
	add_child(viewport)
	add_child(room)
	for p in [SELECT_MOTIONS, SELECT_UI, _bg_path(bg)]:
		if not ResourceLoader.exists(p):
			push_warning("select: no %s (make import); the 3D select is off" % p)
			return
	_load_select()
	_setup_world()
	_load_background(bg)
	if moya:
		smoke.bind(viewport, moya)
	if GameFlow.current:                                # the game's one state of each generator: the flow's
		smoke.share(GameFlow.current.rng)
	for s in 2:
		sides.append({preview = SelectPreview.new(s), want = {}, loading = [], res = [], rig = null, fm = null,
				confirmed = false, root = null, glare = null, roll_want = [], roll = [], ready = false, random = false})
	bout = Bout.new()
	SelectPreview.select_globals(bout)
	sound = SoundSE.new()
	if not sound.ready():
		sound = null
	for d in sides:
		_placeholder(d, {})
	curtain_rect = ColorRect.new()
	curtain_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain_rect.color = Color(0, 0, 0, 0)
	add_child(curtain_rect)
	ok = true


## FUN_0026a650 [B03 0x26a650] + 0x26: the a2 slot of the select's 3D background in game mode `mode` (DAT_0041971e), which
## sc3_scene0b_init_battle_load loads: 0039 in the modes 0x15, 0x19 and 0x1b (Legend), 0040 in 3, 0xb and 0x1a (training), 0041
## in 0x18, 0042 in 0x16, 0043 in 7 and 8, 0038 in the others (Standard, versus); in mode 0x14 by its sub-mode `sub`
## (DAT_00419724): 0042 for 1, 0039 for 2 and 3, else 0038.  [C code]
static func background_of(mode: int, sub := 0) -> int:
	match mode:
		3, 0xb, 0x1a:
			return BG_STANDARD + 2
		7, 8:
			return BG_STANDARD + 5
		0x14:
			return BG_STANDARD + (4 if sub == 1 else 1 if sub == 2 or sub == 3 else 0)
		0x15, 0x19, 0x1b:
			return BG_STANDARD + 1
		0x16:
			return BG_STANDARD + 4
		0x18:
			return BG_STANDARD + 3
	return BG_STANDARD


static func _bg_path(bg: int) -> String:
	return "%s/select_bg_%04d.glb" % [ASSETS, bg]


func _load_select() -> void:
	var ui := (load(SELECT_UI) as PackedScene).instantiate()
	var sel: Dictionary = _root_extras(ui).get("sc3_select", {})
	ui.free()
	chrpos = sel.get("chrpos", [])
	var sheets: Array = sel.get("moya", [])
	var img := Image.new()
	if sheets.is_empty() or img.load_png_from_buffer(Marshalls.base64_to_raw(sheets[0])) != OK:
		push_warning("select: %s has no MOYA sheet: no smoke" % SELECT_UI)
	else:
		moya = ImageTexture.create_from_image(img)
	var mo := (load(SELECT_MOTIONS) as PackedScene).instantiate()
	select_extras = _root_extras(mo)
	select_kh11 = select_extras.get("sc3_kh11", {})
	select_lib = (mo.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&"")
	mo.free()
	if select_kh11.is_empty():
		push_warning("select: %s has no sc3_kh11 (re-export it): the previews stand still" % SELECT_MOTIONS)


## The extras of a glb scene's root node (the importer may put it under a scene root without them).
static func _root_extras(n: Node) -> Dictionary:
	for c in [n] + n.find_children("*", "", true, false):
		if c.has_meta("extras"):
			return c.get_meta("extras")
	return {}


func _setup_world() -> void:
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
	viewport.add_child(camera)
	GammaFrame.attach(camera)                        # the shaders write the frame buffer's values
	camera.look_at_from_position(SelectPreview.EYE, SelectPreview.TARGET, Vector3.UP)


func _load_background(bg: int) -> void:
	var root := StageRun.arcade_root()
	if root:
		root.scale = StageWind.SCALE_SELECT     # the select's init (sc3_scene0b_init_battle_load) blows at 1 before any battle
	var st := instance_stage(load(_bg_path(bg)) as PackedScene, viewport, -1, root)
	background_run = st.run
	background_run.view(camera)
	stage_anim = st.anim
	stage_tex = st.tex
	stage_shade = st.shade
	lights = st.lights
	background = st.bg
	if background:
		background.bind(world_env.environment)
	backdrop = mirror_backdrop(st.root, BACKDROPS.get(bg, {}))


## The sheets' mirror images under `root` (an instanced background whose systems are bound: StageShade's materials, the layers
## DrawLayers split off): for each surface of `sheets` (BACKDROPS' entry) a child instance of the node or layer that draws it
## (`_drawn_at`), holding the surface reflected about its group's left and right ends (`_ends`, `_mirrored`), with that
## instance's material of the surface, sorting offset and shadow mode.
static func mirror_backdrop(root: Node, sheets: Dictionary) -> Array[MeshInstance3D]:
	var made: Array[MeshInstance3D] = []
	for node_name: String in sheets:
		var node := root.find_child(node_name, true, false) as MeshInstance3D
		for group: Array in (sheets[node_name] if node else []):
			var parts := group.map(func(k: int) -> Array: return _drawn_at(node, k))
			var ends := _ends(parts.map(func(at: Array) -> Array: return (at[0].mesh as ArrayMesh).surface_get_arrays(at[1])))
			for i in parts.size():
				var mi: MeshInstance3D = parts[i][0]
				var s: int = parts[i][1]
				var src := mi.mesh as ArrayMesh
				var m := ArrayMesh.new()
				m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mirrored(src.surface_get_arrays(s), ends[i]), [], {},
						src.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
				var w := MeshInstance3D.new()
				w.name = "%s_mirror_%d" % [mi.name, s]
				w.mesh = m
				w.set_surface_override_material(0, mi.get_active_material(s))
				w.cast_shadow = mi.cast_shadow
				w.layers = mi.layers
				w.sorting_use_aabb_center = mi.sorting_use_aabb_center
				w.sorting_offset = mi.sorting_offset    # the surface's slot among the blended layers (DrawLayers)
				mi.add_child(w)
				made.append(w)
	return made


## The instance that draws glb surface `s` of mesh node `node` after DrawLayers' split, and the surface's index in its mesh: the
## layer it went to (SURFACE_META), else the node, whose mesh kept its other surfaces in their order.
static func _drawn_at(node: MeshInstance3D, s: int) -> Array:
	var moved := 0
	for c in node.get_children():
		if c is MeshInstance3D and c.has_meta(DrawLayers.SURFACE_META):
			var k: int = c.get_meta(DrawLayers.SURFACE_META)
			if k == s:
				return [c, 0]
			if k < s:
				moved += 1
	return [node, s - moved]


## Per vertex of each of the surface arrays `parts` (triangles: a group mirrored as one picture), the group's left and right ends
## where the vertex lies across x: the least and greatest x of the group's triangles' cuts by the plane through the vertex that
## holds the x axis and runs along the group (`_along`).  A sheet at one depth ends at one x on each side, 0040's sloping layers
## along the lines of their ends (its base narrows towards the eye).  Per part [left ends, right ends].
static func _ends(parts: Array) -> Array:
	var verts := PackedVector3Array()
	for a: Array in parts:
		verts.append_array(a[Mesh.ARRAY_VERTEX])
	var along := _along(verts)
	var edges := []                                 # every triangle edge of the group: [x, place] at both ends
	for a: Array in parts:
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		for t in range(0, idx.size(), 3):
			for e in 3:
				var p := v[idx[t + e]]
				var q := v[idx[t + (e + 1) % 3]]
				edges.append([p.x, along.dot(Vector2(p.y, p.z)), q.x, along.dot(Vector2(q.y, q.z))])
	var at := {}                                    # place across x -> Vector2(left end, right end) there
	var out := []
	for a: Array in parts:
		var left := PackedFloat64Array()
		var right := PackedFloat64Array()
		for p: Vector3 in a[Mesh.ARRAY_VERTEX]:
			var k := along.dot(Vector2(p.y, p.z))
			if not at.has(k):
				var lo := INF
				var hi := -INF
				for e: Array in edges:
					var dj: float = e[1] - k
					var dk: float = e[3] - k
					if dj * dk > 0.0:
						continue                        # the edge lies on one side of the plane
					var xs: Array = [e[0], e[2]] if dj == dk else [lerpf(e[0], e[2], dj / (dj - dk))]
					for x: float in xs:
						lo = minf(lo, x)
						hi = maxf(hi, x)
				at[k] = Vector2(lo, hi)
			left.append(at[k].x)
			right.append(at[k].y)
		out.append([left, right])
	return out


## The way a group of vertices `v` runs across x: the principal direction of their (y, z) (a sheet at one depth: y; 0040's
## sloping one: up its slope).
static func _along(v: PackedVector3Array) -> Vector2:
	var mean := Vector2.ZERO
	for p in v:
		mean += Vector2(p.y, p.z)
	mean /= maxf(v.size(), 1)
	var cyy := 0.0
	var czz := 0.0
	var cyz := 0.0
	for p in v:
		var q := Vector2(p.y, p.z) - mean
		cyy += q.x * q.x
		czz += q.y * q.y
		cyz += q.x * q.y
	return Vector2.from_angle(0.5 * atan2(2.0 * cyz, cyy - czz))


## Surface arrays `a` (triangles) once for each of `ends` (per vertex the x it is reflected about, `_ends`), reflected about
## them: the vertices' x and the normals' and tangents' x (the tangents' sign with them) mirrored, the other attributes as they
## are, every triangle turned back to face the way it faced.
static func _mirrored(a: Array, ends: Array) -> Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n := v.size()
	var normals: Variant = a[Mesh.ARRAY_NORMAL]
	var tangents: Variant = a[Mesh.ARRAY_TANGENT]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(n))
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for k in Mesh.ARRAY_MAX:
		if a[k] != null and k not in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_INDEX]:
			var copies: Variant = a[k].duplicate()
			for c in ends.size() - 1:
				copies.append_array(a[k])
			out[k] = copies
	var verts := PackedVector3Array()
	var nrm := PackedVector3Array()
	var tng := PackedFloat32Array()
	var tri := PackedInt32Array()
	for c in ends.size():
		var e: PackedFloat64Array = ends[c]
		for i in n:
			verts.append(Vector3(2.0 * e[i] - v[i].x, v[i].y, v[i].z))
		if normals != null:
			for q: Vector3 in normals:
				nrm.append(Vector3(-q.x, q.y, q.z))
		if tangents != null:
			for i in n:
				tng.append_array([-tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2], -tangents[4 * i + 3]])
		for t in range(0, idx.size(), 3):
			tri.append_array([c * n + idx[t], c * n + idx[t + 2], c * n + idx[t + 1]])
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = nrm if normals != null else null
	out[Mesh.ARRAY_TANGENT] = tng if tangents != null else null
	out[Mesh.ARRAY_INDEX] = tri
	return out


## The mirror images show while the stage select is off (the camera looks along -z: they lie beside the 4:3 frame), with their
## nodes' fade (StageAnim `_fade` writes the nodes' and their layers' transparency, which a child does not inherit).
func _backdrop_frame() -> void:
	for w in backdrop:
		w.visible = not stage_on
		w.transparency = (w.get_parent() as GeometryInstance3D).transparency


## An arena scene put under `parent` (a view's SubViewport) with its systems (StageAnim, StageTex, StageShade; StageLights and
## StageBackground from its light table, none without one; StageRun, the node records' other systems, for the game's stage id
## `id`, -1 the select's background; `wind_root` the scene's wind root, stepped by its frame when `steps`, StageRun): {root, anim, tex,
## shade, lights, bg, run, ex (the root's extras)}.  The title's view (game/title_view.gd) shares it.
static func instance_stage(scene: PackedScene, parent: Node, id := -1, wind_root: StageWind = null, steps := true) -> Dictionary:
	var node := scene.instantiate()
	BoutViewer.apply_gs_blend(node)
	parent.add_child(node)
	var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
	var ex: Dictionary = root.get_meta("extras", {}) if root else {}
	BoutViewer.order_stage_nodes(root, ex.get("sc3_stage_anim", {}))
	var st := {root = node, anim = StageAnim.new(ex.get("sc3_stage_anim", {})), tex = StageTex.new(ex.get("sc3_stage_tex", {})),
			shade = StageShade.new(ex.get("sc3_light", {})), lights = null, bg = null, ex = ex}
	(st.anim as StageAnim).bind(root)
	(st.tex as StageTex).bind(root)
	(st.tex as StageTex).link(st.anim)
	(st.shade as StageShade).bind(root)
	StageUnder.bind(root, ex.get("sc3_stage_under", []), st.shade, st.tex)
	var table := Marshalls.base64_to_raw(ex.get("sc3_lights", {}).get("table", ""))
	if not table.is_empty():
		var l := StageLights.new()
		l.load_table(table)
		l.sun = LIGHT_SUN
		st.lights = l
		st.bg = StageBackground.new(table)
	st.run = StageRun.new(ex, id, node, st.anim, st.lights, wind_root, steps)
	if (st.run as StageRun).glow:
		(st.run as StageRun).glow.mark_env(st.tex)     # the env passes' masks (the title's shards, 0778)
	return st


## The stage select shows stage `e` = (stage id, layout) from the glb `path` ("" none): a new stage (a cursor move) loads on a
## thread, its light at 0 (+0x2c = FADE_START) and the camera's yaw back to the stage's start.  `held`: the RANDOM cell's draw,
## which FUN_00269818 sends to the loader (FUN_001e9250) while the cell's help box sets the hold DAT_00455400 = 1 (FUN_00268e38:
## its code 0), so the loader reads the files and waits in its state 2 (sc3_stage_load_task): the stage never goes in, the floor
## and wind stay the background's and the curtain stays up [C code + PINE capture, 2026-11-28: `wind_select3.json`, the gates 0
## and the background's Para over 900 frames on the cell].
func show_stage(e: Vector2i, path: String, held := false) -> void:
	if not ok:
		return
	stage_on = true
	if stage.get("e", Vector2i(-1, -1)) == e and stage.get("path", "") == path and stage.get("held", false) == held:
		return
	_drop_stage()
	stage = {e = e, path = path, held = held, loading = false, root = null, fade = FADE_START, light = 0.0, moved = true}
	if path != "" and _request(path):
		stage.loading = true


## The previewed stage stands loaded (DAT_0041969c = 5; `_stage_loaded` puts it in during `stage_step`).
func stage_in() -> bool:
	return stage_on and stage.has("e") and stage.get("root") != null


## The stage select ends (back to the fighters, or on to the bout): the previewed stage goes, the camera looks along -z again.
func hide_stage() -> void:
	if not stage_on:
		return
	stage_on = false
	_drop_stage()
	stage = {}
	yaw = 0.0
	curtain = 0.0
	curtain_rising = true
	if curtain_rect:
		curtain_rect.color.a = 0.0
	_aim()


## The previewed stage goes: its nodes, its request still out (to `_stale`), and its sky, which `_stage_loaded` bound to the
## environment (the select's own sky again, or the plain colour without one).
func _drop_stage() -> void:
	if stage.get("run") != null:
		(stage.run as StageRun).release()
	if stage.get("root") != null:
		(stage.root as Node).queue_free()
	if stage.get("bg") != null:
		if background:
			background.bind(world_env.environment)
		else:
			world_env.environment.sky = null
			world_env.environment.background_mode = Environment.BG_COLOR
	if stage.get("loading", false):
		_stale.append(stage.path)
	stage.root = null
	stage.bg = null
	stage.run = null
	stage.loading = false


## The previewed stage is in (DAT_0041969c = 5): its threaded load fetched and put into the view once.
func _stage_loaded() -> bool:
	if stage.get("root") != null:
		return true
	if not stage.get("loading", false) or stage.get("held", false):
		return false
	var st := _status(stage.path)
	if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return false
	stage.loading = false
	var scene := _fetch(stage.path) as PackedScene
	if scene == null:
		push_warning("select: could not load %s" % stage.path)
		return false
	# the stage's wind record rebuilds the background's root (the one WindRoot), which the background's frame steps
	stage.merge(instance_stage(scene, viewport, (stage.e as Vector2i).x, background_run.wind, false), true)
	(stage.root as Node3D).visible = false
	if stage.bg:
		(stage.bg as StageBackground).bind(world_env.environment)
	var run: StageRun = stage.run
	run.view(camera)
	var gf := GameFlow.current                     # the select's scene 0xb: the stage load keys on the loops (FUN_0027c690)
	run.listen(music if music else gf.bgm if gf and gf.scene == GameFlow.LOAD else null)
	run.start_loops()
	return true


## One frame of the stage select's stage and camera (sc3_charselect_main state 6, B03 0x264510 ..): the light's fade once the
## stage is in, the curtain while the light is below 1, then sub-camera 5's yaw.
func stage_step() -> void:
	var moved: bool = stage.get("moved", false)
	stage.moved = false
	var loaded := _stage_loaded()
	var a := 0.0
	if stage.has("e") and loaded:
		stage.fade = clampf(EeMem.f(stage.fade + FADE_STEP), -1.0, 1.0)
		a = stage_light(stage.fade)
		(stage.root as Node3D).visible = a > 0.0     # DAT_004196bc -> STG_MDL +0x69: at 0 neither it nor its effects are drawn
	stage.light = a
	if a < 1.0:
		curtain_rising = a == 0.0
	curtain = clampf(EeMem.f(curtain + (CURTAIN_UP if curtain_rising else -CURTAIN_DOWN)), 0.0, 1.0)
	curtain_rect.color.a = curtain
	var e: Vector2i = stage.get("e", Vector2i(-1, -1))
	yaw = stage_yaw(e, yaw, moved or not loaded)
	_aim()


## The stage's light for its fade word: 1 + sin(0.75 + 0.25 clamp(fade, 0, 1) turns), 0 .. 1 (FUN_001009b8).
static func stage_light(fade: float) -> float:
	return EeMem.f(1.0 + EeMem.f(sin(TAU * EeMem.f(EeMem.f(clampf(fade, 0.0, 1.0) * 0.25) + 0.75))))


## Sub-camera 5's yaw (turns) for stage `e` = (stage id, layout): its start on a move or while the stage loads (`reset`), else
## `from` plus YAW_STEP (but on the YAW_STILL stages).
static func stage_yaw(e: Vector2i, from: float, reset: bool) -> float:
	if reset:
		if e.x >= 0 and e.x < YAW_TABLE_END and (e.x | e.y << 8) != YAW_PLAIN_CODE:
			return EeMem.f(STAGE_YAW[e.x] + YAW_OFFSET)
		return YAW_OFFSET
	if e.x in YAW_STILL:
		return from
	return EeMem.f(from + YAW_STEP)


## The camera at the AttentionCamera's eye for the yaw: the target (0, 1, 0) plus 2.8 along (sin yaw, 0, cos yaw), looking at it.
func _aim() -> void:
	if camera:
		var eye := SelectPreview.TARGET + SelectPreview.EYE_Z * Vector3(sin(TAU * yaw), 0.0, cos(TAU * yaw))
		camera.look_at_from_position(eye, SelectPreview.TARGET, Vector3.UP)


## Side `s` shows fighter `id` (-1: none, e.g. the RANDOM cell) in variant `k` with weapon `w` from `fighter` / `motions` /
## `weapon` (glb paths; motions "" = the common pack only); `confirmed`: the side's fighter is chosen (4k + 5).
func show_side(s: int, id: int, k: int, w: int, fighter: String, motions: String, weapon: String, confirmed: bool) -> void:
	if not ok:
		return
	var d: Dictionary = sides[s]
	d.confirmed = confirmed
	d.random = id == Roster.GRID_RANDOM
	var want := {} if id < 0 or fighter == "" else {id = id, k = k, w = w, fighter = fighter,
			motions = motions if motions != "" else FighterRig.COMMON_MOTIONS, weapon = weapon}
	if want == d.want:
		return
	d.want = want
	_drop(d)
	_placeholder(d, want)
	for p in [want.get("fighter", ""), want.get("motions", ""), want.get("weapon", "")]:
		if p != "" and _request(p):
			d.loading.append(p)


## Side `s`'s player object takes the RANDOM cell's roll (FUN_00268728 writes the rolled fighter and variant to it on the cursor's
## arrival, docs/04 2.2.2 "The RANDOM cell"): `paths` (its fighter, motions and weapon files) load hidden, the preview showing
## none; [] drops them (their requests still out to `_stale`).
func load_roll(s: int, paths: Array) -> void:
	var d: Dictionary = sides[s]
	if paths == d.roll_want:
		return
	d.roll_want = paths
	_stale.append_array(d.roll)
	d.roll = []
	for p in paths:
		if p != "" and _request(p):
			d.roll.append(p)


## sc3_fighter_ready(player, 1) for side `s`'s roll (B03 0x1d60a0: the model +0x5350 = 5, the motions' state 4 and, but for
## Olcadan, the weapon +0x5354 = 5): none of its files still loading.
func roll_ready(s: int) -> bool:
	if not ok:
		return true
	for p in sides[s].roll:
		if _status(p) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
	return true


## sc3_fighter_ready for side `s`'s fighter: the previewed one is in (`_ready_side`), or none of the RANDOM cell's roll's files is
## still loading.
func side_ready(s: int) -> bool:
	if not ok:
		return true
	if sides[s].want.is_empty():
		return roll_ready(s)
	return sides[s].ready


## The side's preview goes: its rig, its held resources and its requests still out (to `_stale`).  Its fighter object stays (the
## other side's opponent) until `_placeholder` or `close`.
func _drop(d: Dictionary) -> void:
	if d.root:
		d.root.queue_free()
	d.root = null
	d.rig = null
	d.glare = null
	d.ready = false
	d.res = []
	_stale.append_array(d.loading)
	d.loading = []


## Side `d`'s fighter object for the fighter `want` shows (an empty `want`: the fighter it had) without its model, as the select's
## player object stands while the fighter's files load: spawned with the common KH11 alone, not stepped (FighterMotion.loaded),
## placed by the select every frame.  It drops the last fighter's clips.
func _placeholder(d: Dictionary, want: Dictionary) -> void:
	var p: SelectPreview = d.preview
	var id: int = want.get("id", d.fm.m.s16(d.fm.f + MotionVM.F_ID) if d.fm else 0)
	var at := _spot(d, id)
	d.fm = bout.respawn(p.side, SelectPreview.kh11(select_kh11, {}, id, id, int(want.get("k", 0)), int(want.get("w", 0))),
			Vector3(at.x, at.y, at.z), at.w, null, FighterRig.common().get("lib"))
	d.fm.loaded = false


## Where side `d`'s player object stands and faces (x, y, z, facing in turns) when it is spawned again: the select's player
## object is one object for the whole select (the cursor's fighter loads into it), so it keeps its position and facing words; the
## first one stands at its stand with the slide, facing the eye.
func _spot(d: Dictionary, id: int) -> Vector4:
	var p: SelectPreview = d.preview
	if d.fm:
		var fm: FighterMotion = d.fm
		var pos := fm.position()
		return Vector4(pos.x, pos.y, pos.z, fm.facing())
	var pos := SelectPreview.stand(p.side, id, chrpos, p.slide, p.facing)
	p.facing = SelectPreview.facing_of(pos)
	return Vector4(pos.x, pos.y, pos.z, p.facing)


## Fetches the stale requests that are no longer loading (a failed one too: the fetch ends its request); `wait` blocks for the
## others as well.
func release_stale(wait := false) -> void:
	var left := []
	for p in _stale:
		var st := _status(p)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS and not wait:
			left.append(p)
		elif st != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_fetch(p)
	_stale = left


## A request for `path` (ResourceLoader.load_threaded_request; without threads the file loads now and counts as one request).
func _request(path: String) -> bool:
	if threaded:
		return ResourceLoader.load_threaded_request(path) == OK
	if not _sync.has(path):
		_sync[path] = [ResourceLoader.load(path), 0]
	_sync[path][1] += 1
	return true


## The request's state (ResourceLoader.load_threaded_get_status): INVALID_RESOURCE once every request of `path` is fetched.
func _status(path: String) -> int:
	if threaded:
		return ResourceLoader.load_threaded_get_status(path)
	if not _sync.has(path):
		return ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	return ResourceLoader.THREAD_LOAD_LOADED if _sync[path][0] != null else ResourceLoader.THREAD_LOAD_FAILED


## Fetches one request of `path` (ResourceLoader.load_threaded_get, waiting for it): the resource, null if it failed.
func _fetch(path: String) -> Resource:
	if threaded:
		return ResourceLoader.load_threaded_get(path)
	var e: Array = _sync.get(path, [null, 0])
	e[1] -= 1
	if e[1] <= 0:
		_sync.erase(path)
	return e[0]


## Both previews and their bout go and every request out is fetched (waiting for the ones still loading): the view leaves the
## select and is off from then on (`ok` false: no bout to tick or to spawn the previews in).
func close() -> void:
	hide_stage()
	ok = false
	for d in sides:
		_drop(d)
		load_roll(sides.find(d), [])
		d.fm = null
	if bout:
		bout.dispose()
		bout = null
	release_stale(true)


func _exit_tree() -> void:
	close()
	GsDepth.set_brightness(1.0)                      # FUN_00265b80: the fighters' channels again, whose factors are 1


## sc3_fighter_ready(side `d`'s fighter, 1) for the preview task: its rig is built and the smoke's emitters of this reload stand on
## its bones in full.  In the game the load outlasts the emitters, one a frame (about 21) and each fading in over 12: 45 and 35
## frames in `smoke_select6.json` (a shorter load leaves the last ones thin or at the origin [C: the select's save states]).
## Meanwhile the fighter's 1ST task runs in scene 0xb whether its model is in or not (B03 0x1d7288, without the ready test), so
## the new fighter stands hidden in its select clip at the slide's far end and the smoke gathers there [C capture: its slots are
## the new fighter's skeleton in that clip's first frames].  The port's files are in after some 10 frames: the rig runs hidden for
## the rest, then spawns again, as the game's fighter starts its clip anew once its model is in [C capture].
func _ready_side(d: Dictionary) -> bool:
	if d.ready:
		return true
	var p: SelectPreview = d.preview
	if not _loaded(d) or p.key != [d.want.id, d.want.k] or not smoke.gathered(p.side, p.reloads):
		return false
	_spawn(d)
	d.ready = true
	return true


func _loaded(d: Dictionary) -> bool:
	if d.rig:
		return true
	if d.want.is_empty():
		return false
	for p in d.loading:
		var st := _status(p)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
		if st != ResourceLoader.THREAD_LOAD_LOADED:
			push_warning("select: could not load %s" % p)
			d.want = {}
			_drop(d)
			_placeholder(d, {})
			return false
	for p in d.loading:                              # held while the preview shows them: FighterRig.load finds them cached
		d.res.append(_fetch(p))
	d.loading = []
	_build(d)
	return d.rig != null


## The preview's rig, spawned in its side's place of the bout, once its files are in (FighterRig.load hits the threaded loads' cache).
func _build(d: Dictionary) -> void:
	var w: Dictionary = d.want
	var root := Node3D.new()
	viewport.add_child(root)
	var armed := not SelectPreview.NO_WEAPON_IDS.has(int(w.id))     # their weapon is never drawn here; Olcadan has no file
	var rig := FighterRig.new(w.fighter, w.motions, root, false, w.weapon, armed)
	rig.kh11 = SelectPreview.kh11(select_kh11, rig.kh11, w.id, w.id, w.k, w.w)
	d.root = root
	d.rig = rig
	_spawn(d)
	rig.setup_swing()                                # its springs (the spawn's reset request settles them at the first tail)
	rig.bind_env()
	if lights:
		rig.bind_light()
	d.glare = WeaponGlare.of_rig(rig)                # the weapon's glare (GlareMan), its meshes beside the rig
	if d.glare:
		(d.glare as WeaponGlare).attach(root)
	var sx := FighterRig.sound_extras(rig.extras, english)   # the CHAR load's voice package (FUN_001e1680, every scene's: the bank
	if sound:                                        # of the side, its voice table) and the lines' lip sync
		sound.voice[rig.side] = String(sx.get("voice", ""))
		sound.voice_index[rig.side] = sx.get("voice_index", [])


## The rig of side `d` as a new fighter object in its side's place, where the old one stands: the fighter's tables, the select's
## clips, and what the 2ND task's tail runs on the preview: the face with its lip sync, the fingers and the weapon's mechanisms.
func _spawn(d: Dictionary) -> void:
	var rig: FighterRig = d.rig
	var p: SelectPreview = d.preview
	var at := _spot(d, d.want.id)
	p.placed = false
	rig.join(bout, Vector3(at.x, at.y, at.z), at.w * TAU, p.side)
	rig.set_select_clips(select_lib, select_extras)
	rig.setup_controls(FighterRig.hands_extras())
	d.fm = rig.fm
	var lx: Dictionary = FighterRig.sound_extras(rig.extras, english).get("lips", {})
	if rig.fm.task_2nd and rig.fm.task_2nd.face and not lx.is_empty():
		rig.fm.task_2nd.face.lips = LipSync.new(lx)


func _process(delta: float) -> void:
	if not ok:
		return
	_acc = minf(_acc + delta, TICK * 4)
	while _acc >= TICK:
		_acc -= TICK
		tick()


## One frame: the wind root's samples (a top-level task before the scene's: the previews' points of the previous frame), each
## side's preview task and placement (both sides placed before either fighter steps: the select's task runs before the fighters'
## 1ST tasks), the loaded fighters' motion and pose, their 2ND tasks (`_task_2nd`), the smoke, then the background and the lights.
func tick() -> void:
	if not ok:
		return
	release_stale()
	var winds := [Vector3.ZERO, Vector3.ZERO]
	for d in sides:
		if d.rig:
			winds[(d.preview as SelectPreview).side] = SelectPreview.wind_at(background_run.wind, d.fm)
	var inputs := []
	var poses := [null, null]
	for d in sides:
		var p: SelectPreview = d.preview
		inputs.append({preview = p, id = -1})
		if d.want.is_empty():
			_step_empty(d, inputs)
			continue
		var ready := _ready_side(d)
		if d.want.is_empty():                       # a file failed: no preview
			continue
		p.step(ready, [d.want.id, d.want.k], CONFIRMED if d.confirmed else CHOOSING, 1.0, ready, not stage_on)
		if stage_on:                                # state 6: FUN_001e1c20(either fighter, 0), DAT_00528b30 / 31 = 0
			p.shown = false
			p.called = true
		SelectPreview.draw_flags(d.fm, p.shown)
		p.place_fighter(d.fm, int(d.want.id), chrpos, d.confirmed, ready)
		if d.rig:
			poses[p.side] = (d.rig as FighterRig).pose
	bout.step(PackedInt32Array([0, 0]), poses)
	for d in sides:
		if d.rig:
			_voice_lines(d)
	for d in sides:
		if d.rig:
			_task_2nd(d, winds[(d.preview as SelectPreview).side])
	for d in sides:
		if d.rig:
			var fm: FighterMotion = d.fm
			# until it is ready the game has no model to draw: the draw words still hold the last fighter's 1 in the reload's frame
			_set_draw((d.rig as FighterRig).node, d.ready and fm.m.s32(fm.f + SelectPreview.F_BODY_ON) != 0,
					d.ready and fm.m.s32(fm.f + SelectPreview.F_WEAPON_ON) != 0)
	for i in sides.size():
		var d: Dictionary = sides[i]
		if not d.want.is_empty():
			var fm: FighterMotion = d.fm
			inputs[i] = {preview = d.preview, id = int(d.want.id), variant = int(d.want.k), weapon = int(d.want.w),
					resource = fm.m.s16(fm.f + MotionVM.F_RES_ID) if d.rig else int(d.want.id), bones = _slots(d.rig) if d.rig else []}
	if stage_on:
		stage_step()
	# the effects' brightness: channel 0's fade factor of the last frame's end (FUN_001447e8; the context task takes the word
	# over into the sprites' scale a frame later [C capture])
	GsDepth.set_brightness(StageLights.gf(lights.ev, StageLights.FACTOR_FADE) if lights else 1.0)
	smoke.step(inputs, camera)
	smoke.draw(camera)
	var cam := camera.global_transform
	background_run.frame(stage_anim, camera, SelectPreview.TARGET)
	_backdrop_frame()
	stage_tex.step(TICK, camera)
	for d in sides:                                  # the drawn previews' own animations (FighterRig.step_model)
		var rig: FighterRig = d.rig
		if rig and rig.node.is_visible_in_tree():
			rig.step_model(TICK)
	if stage.get("root") != null:
		(stage.run as StageRun).frame(stage.anim, camera, SelectPreview.TARGET)
		(stage.tex as StageTex).step(TICK, camera)
	_light_frame(cam)
	stage_shade.sync()
	background_run.sync()
	if stage.get("root") != null:
		(stage.shade as StageShade).sync()
		(stage.run as StageRun).sync()
	var bg: StageBackground = stage.bg if stage.get("bg") != null else background
	if bg:
		bg.update(cam)
	_glare_frame(cam)


## A frame of side `d`'s preview task without a preview.  On the RANDOM cell it follows the cell's code 0xf0: a reload whose list
## is empty (FUN_002677e8 from 0xf0 on), so the last preview's smoke fades out, then its states on the roll's load.  A side
## whose player object is off (+0x2340 = 0) has its smoke killed (FUN_00267d68), and its next fighter reloads.
func _step_empty(d: Dictionary, inputs: Array) -> void:
	var p: SelectPreview = d.preview
	if d.random:
		var key := [Roster.GRID_RANDOM, 0]
		var ready: bool = p.key == key and roll_ready(p.side)
		p.step(ready, key, CONFIRMED if d.confirmed else CHOOSING, 1.0, ready, false)
		inputs[p.side] = {preview = p, id = Roster.GRID_RANDOM}
	else:
		p.key = null
		p.smoke = 0.0
	p.shown = false


## The voice lines of side `d`'s commands this frame (the select's confirmed motion 4k + 5 asks for one: command 2001 with the
## voice 0x1007 / 0x1008 or 1, docs/04 2.2.2 "The sounds"): FUN_0027bc90 [B03 0x27b6d8] past the gate FUN_00277b38 keys on the
## voice table's entry (SoundSE.voice_request, the variant first by SoundSE.voice_variant) of the side's bank at the volume 1.0, the
## pan of the preview's place on the screen (FUN_0027d3c8, SoundSE.fighter_pan) and the pitch min(1 + +0x2614 / 8, 1.05), on the
## entry's own bus, and the face's lip sync takes it.  The face ids
## (0x4000 ..) and the streamed ones (0x200e ..) do not come from the select's scripts and are left out.  [C code]
func _voice_lines(d: Dictionary) -> void:
	var fm: FighterMotion = d.fm
	var side: int = (d.preview as SelectPreview).side
	for e in fm.effects:
		var a: PackedInt32Array = e[2]
		if int(e[1]) != VOICE_LINE or a.size() < 2 or sound == null:
			continue
		var id := a[1]
		if id & 0x4000 or id >= SoundSE.VOICE_IDS or not (allowed.call() if allowed.is_valid() else SoundSE.allowed(bout.vm)):
			continue
		var req := sound.fighter_line(fm.m, fm.f, id, a[2] if a.size() > 2 else 0, side)
		if req.is_empty() or req.get("stream") == null:
			continue
		req.pitch = SoundSE.voice_pitch(fm.m, fm.f)
		var scale := fm.m.f32(fm.f + BoutSound.F_SCALE) if fm.m.has(fm.f + BoutSound.F_SCALE, 4) else 1.0
		req.pan = BoutSound.pan_of(camera, (d.rig as FighterRig).slot_world(SoundSE.HEARD_SLOT) * (SoundSE.HEARD_POINT * scale))
		var fc: FaceCtl = fm.task_2nd.face if fm.task_2nd else null
		if fc and fc.lips:                              # FUN_00273c78 -> FUN_00284318: the line's mouth, with its key-on
			req.then = fc.lips.start.bind(int(req.sub), int(req.index), float(req.pitch))
		room.buses = buses
		room.key_on(req)


## A preview's sc3_fighter_task_2nd_hitreact (A10 0x1dacc0), which runs in the select: its clip players set DAT_00523a20[side]
## every frame (FUN_001decd8 / FUN_001dee50 after the 1ST task clears it) and the world is stopped (SelectPreview.select_globals),
## so the task skips the hit reaction and runs its tail: the fingers' clocks, the mechanisms' switch, the face controller, the
## weapon slots' scales and the pass (sc3_collision_pass: 10 times on the spawn's reset request): the mechanisms on the camera
## (FighterRig.after_world), then the springs on `wind` (the chained weapons' modes are not set in scene 0xb, HitReact.spring_modes).
## [C code]
func _task_2nd(d: Dictionary, wind: Vector3) -> void:
	var rig: FighterRig = d.rig
	var fm: FighterMotion = d.fm
	if not fm.task_2nd.react(fm.f):
		return
	fm.task_2nd.tail(fm.f)
	rig.after_world(camera.global_position)
	rig.swing_frame(wind, _spring_floor, fm.take_spring_reset())


## The springs' floor under a preview (FUN_001c28d8 on the loaded collision table): the previewed stage's while one is in (its
## stage load loads its table, FUN_001e97a0), else the flat fallback (the background's table is never loaded, docs/04 2.2.2).
func _spring_floor(p: Vector3) -> float:
	var run: StageRun = stage.run if stage.get("run") != null else background_run
	return run.floors.floor_at(p.x, p.z)[0]


## The weapons' glare (GlareMan's parts, after the fighters' tasks): switched at once by the preview task's FUN_001e1c20 (states
## 0 / 1 / 4 and the stage select's state 6: WeaponGlare.immediate; the preview tasks run inside the select task, before GlareMan),
## on while the fighter's weapon is drawn (+0x2338, which the
## select's FUN_001e1c20 sets; WPNMDL's weapon test holds once the glare is built, WeaponGlare.switch_on) and the preview is
## visible (an effect: the channel's factor does not dim it), lit
## by channel 0's shadow direction of the select's light table, seen from the camera.
func _glare_frame(cam: Transform3D) -> void:
	var shadow := Vector3(0, 1, 0)
	if lights:
		var v := StageLights.gv(lights.ev, StageLights.SHADOW_DIR)
		shadow = Vector3(v.x, v.y, v.z)
	for d in sides:
		var g: WeaponGlare = d.glare
		if g == null:
			continue
		var rig: FighterRig = d.rig
		var fm: FighterMotion = d.fm
		var on: bool = fm.m.s32(fm.f + SelectPreview.F_WEAPON_ON) != 0 and rig.node.visible
		var sk := rig.skeleton
		if (d.preview as SelectPreview).called:     # FUN_001e1c20 in the preview task, before the glare's tasks (the select's profile 0)
			g.immediate(WeaponGlare.immediate_on(fm.vm, fm.f))
		g.step(on, cam.origin, shadow, func(b: int) -> Transform3D: return sk.global_transform * sk.get_bone_global_pose(b))
		g.draw(cam, tan(deg_to_rad(camera.fov) * 0.5))


## A light table seen from the camera `cam` (its view matrix, eye, yaw and pitch, as the viewer gives them).
static func aim_lights(l: StageLights, cam: Transform3D) -> void:
	var fwd := -cam.basis.z
	l.view = BoutViewer.engine_view(cam)
	l.cam_pos = Vector4(cam.origin.x, cam.origin.y, cam.origin.z, 1)
	l.cam_yaw = 0.75 - atan2(fwd.z, fwd.x) / TAU
	l.cam_pitch = asin(clampf(-fwd.y, -1.0, 1.0)) / TAU


## An arena's frame of lights alone (no fighter on its channels): seen from `cam`, its point on channel 0 at the origin, its
## vertices lit with channel 0's block (`shade`), its env passes under its brightness and fog (`tex`).
static func light_stage(l: StageLights, shade: StageShade, tex: StageTex, cam: Transform3D) -> void:
	aim_lights(l, cam)
	l.add_point(0, Vector3.ZERO)
	l.step()
	shade.update(l.block(0), l.stage_brightness())
	tex.set_light(l.fog(), l.stage_brightness())


## The preview's 32 slot matrices: the fighter's current array (FighterMotion.write_arrays; the game's +0x54 = fighter + 0xb94).
static func _slots(rig: FighterRig) -> Array:
	var fm := rig.fm
	var a := fm.f + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE * fm.m.s32(fm.f + 0xb90)
	var out := []
	for s in WorldStep.SLOTS:
		out.append(fm.vm.matrix_at(a + WorldStep.SLOT * s))
	return out


## A preview fighter drawn with its body (the model task +0x22d0, FUN_001e1878: +0x2334) and its weapon (the WPNMDL task +0x22d4:
## +0x2338, WeaponAttach.PART meshes) on or off.
static func _set_draw(node: Node, body: bool, weapon: bool) -> void:
	node.visible = body or weapon
	for mi in node.find_children("*", "GeometryInstance3D", true, false):
		# a blended layer (DrawLayers) follows its mesh node: a weapon's layers are the weapon's
		(mi as GeometryInstance3D).visible = weapon if DrawLayers.source_of(mi).has_meta(WeaponAttach.PART) else body


## The lights of the frame as the viewer runs them: the camera, each preview on its side's channel (1 / 2), the background on 0.
func _light_frame(cam: Transform3D) -> void:
	if lights == null:
		return
	aim_lights(lights, cam)
	var sl: StageLights = stage.lights if stage.get("root") != null and stage.get("lights") != null else null
	for l: StageLights in [lights, sl]:              # channel 0 lights the background and the previewed stage
		if l:
			l.set_factor(stage.get("light", 0.0) if stage_on else 1.0, 0, StageLights.FACTOR_FADE)
	for d in sides:
		lights.set_factor((d.preview as SelectPreview).light, (d.preview as SelectPreview).side + 1, StageLights.FACTOR_FADE)
		var rig: FighterRig = d.rig
		if rig and rig.light:
			var ch: int = (d.preview as SelectPreview).side + 1
			for pt in rig.light_points():
				lights.add_point(ch, pt)
			lights.mark_view(ch)
	lights.add_point(0, Vector3.ZERO)
	lights.step()
	stage_shade.update(lights.block(0), lights.stage_brightness())
	stage_tex.set_light(lights.fog(), lights.stage_brightness())
	if sl:                                           # the previewed stage under its own light table
		light_stage(sl, stage.shade, stage.tex, cam)
	for d in sides:
		var rig: FighterRig = d.rig
		if rig and rig.light:
			var ch: int = (d.preview as SelectPreview).side + 1
			var pts := rig.light_points()               # the body's slot 1 and buki_1: the half vectors' points
			var bright := FighterLight.brightness(lights.ev, ch)
			rig.light.update(lights.block(ch), bright, pts[0], pts[-1])
			if rig.env:
				rig.env.set_light(GsFog.OFF, bright)
