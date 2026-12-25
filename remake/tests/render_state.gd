extends SceneTree
## The port's picture of a moment the game saved (tools/state_capture.py extract: a PCSX2x6 save state's fighters, matrix arrays,
## render context and light evaluator; docs/formats/motion-commands.md 5 "The strong hit's light"): both fighters' glb files
## with their weapons, every bone on its matrix-array slot (bone index k at slot k + 2, the weapon bones at their engine numbers,
## WeaponAttach.engine_ids), the camera from the view the context's view-projection (+0x448) was made of (the extract's
## `picture_view`: the view word +0x44c can already hold the next frame's) and its projection (+0x454), and each fighter's materials
## lit by FighterLight with the block of its channel (P1 channel 1, P2 channel 2) the picture's frame drew it with (the
## extract's `picture_light`, tools/light_packets.py: from that frame's VU1 packets; the state's evaluation is the next frame's)
## and program 2's half vectors at the drawn array's body (slot 1) and buki_1 (slot 0x17).  Writes <state>_port_<age>.png
## (RGBA: alpha = where a surface of a fighter or its weapon was drawn, the add / sub blends and add env passes left out, _cover)
## for each age of the matrix arrays (0: each fighter's current array +0xb94, 1: its previous one +0xb98, 2: the one before;
## the picture may show an earlier frame's pose, and each fighter's ring turns on its own, so the two fighters' current
## arrays differ in most states), <state>_nored_<age>.png without the
## strong hit's light (_without_strong) and <state>_side_<age>.png (each fighter unlit in its side's colour, SIDE_COLOURS: which
## fighter each pixel shows, for fitting and comparing the fighters one by one, the add / sub draws left out: each one adds or
## subtracts its colour on the pixel behind it, the pixel shows the surface behind; the alpha-blended layers by their share of
## the pixel, _flat, _owners; the state's stage drawn in
## STAGE_COLOUR in front of them where the game's stage hides them, _stage),
## <state>_depth_<age>.png (each fighter pixel's view depth w in 16 bits, R high and G low byte over 0 .. DEPTH_RANGE, B 255,
## of the draws that write the game's z, both sides of a surface the game does not cull, the texels an alpha test passes: the
## depth the game's effects are tested against, tools/draw_records.py; the blended layers of sections 1 / 2 write none, _depth); the port and nored pictures carry the fighters' shadows
## (ShadowPass on the state's volumes as that age's frame drew them, its eased values taken back from the saved ones,
## ShadowState.volumes, without those the GS drops, ShadowVolumes.gs_kept);
## A state outside the bout (the extract's `flow_scene`: the title) draws its stage alone.
## <state>_scene_<age>.png is the port picture over the state's stage in its own materials, lit by channel 0's block, without
## the glow and the haze (tools/state_capture.py `scene`).
## With a glow whose AREF is not 0 on the state's stage (StageGlow `mark`, extras.sc3_glow_mask; the fighters'
## blends mark it too, a low AREF every alpha write: StageGlow `mark_model`) also <state>_glow_<age>.png
## (the port picture over the state's stage in its own materials, lit by channel 0's block, through StageGlow) and
## <state>_glowmask_<age>.png (8-bit grey, 640 x 448: the GS alpha StageGlow's scene grid reads for each pixel, the alpha test's
## input; tools/glow_capture.py `compare --mask`, the pairs of tools/test_glow_capture.py).
## With Inferno's flames in the state (the extract's `flames`, tools/flame_capture.py `of_memory`) also <state>_flames_<age>.png: the scene
## picture with InfernoFlames' draws of the flames, particles and floor glows of the picture's frame (tools/test_flame_capture.py).
## With cherry petals in the picture's frame (0358, 0508) also <state>_petals_<age>.png: the scene picture with that frame's
## triangles (its packets', `petal_triangles`) drawn by StageFx's petal mesh (tools/test_petal_capture.py).
## `tools/state_capture.py compare` aligns them with the game's picture.  The env passes (program 3) are bound as the viewer
## binds them (FighterRig.env_passes).  It renders, so it runs with a display, not headless:
##   SC3_STATE_CAPTURE=<abs json>[,...] godot --path remake --script res://tests/render_state.gd

const W := 640                            # the game's frame (FRAME FBW 10, SCISSOR 640 x 448)
const H := 448
const SS := 3                             # supersampling of the render
const CENTRE := Vector2(320, 224)         # 2048 - XYOFFSET (0x6c00 / 0x7200 in 1/16 pixels)
const ASSETS := "res://assets"
const ARRAYS := [0x54d0, 0x94d0, 0xd4d0]  # the three matrix arrays (test_fighter_pose.gd)
const AGES := 3                           # the current array, the previous one and the one before
const STRONG_SLOT := 1 + EffectLights.GROUP  # the strong hit's light's slot colour in StageLights.block's cols (0: specular)
const SIDE_COLOURS := [Color(1, 0, 0), Color(0, 1, 0)]   # the side pictures: P1 red, P2 green (state_capture.py SIDE_CHANNELS)
const STAGE_COLOUR := Color(0, 0, 1)      # the stage in the side pictures: neither side's pixel
## Its faces as the stage draws them (StageShade: both sides, but the back faces of a culled program's draws, UV2.y).  Regression:
## a material that culls the back faces lost the ones the game draws, and P2 behind a pillar of 0442 counted as seen.
const STAGE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 colour;
void fragment() {
	if (UV2.y > 0.5 && !FRONT_FACING) {
		discard;
	}
	ALBEDO = colour.rgb;
}
"""
const COLLAPSED := 1e-4                   # a bone scaled below this on an axis is drawn collapsed (its rotation undefined)
const BODY_SLOT := 1                      # the body node: program 2's half vector point of the body (FUN_001041f8)
const BUKI_SLOT := 0x17                   # buki_1: the weapon's skinned part's (FighterLight.AT_WEAPON)
const EE_HUGE := 1e30                     # matrix elements this large are the EE's largest float (_huge)
const GAME_FPS := 59.94                   # the models' animations step 1 / GAME_FPS seconds a frame
## The state's floats are stepped past its own frame's draws; the picture is the frame before the state's (picture_view), whose
## draws took them two steps earlier.
const PICTURE_BACK := 2.0
const DEPTH_RANGE := 32.0                 # the depth pictures' w at 0xffff (tools/draw_records.py DEPTH_RANGE)
# the view depth w (engine view z = -Godot's view z) in 16 bits: the bytes as frame-buffer values (GammaFrame)
const DEPTH_UNIFORM := "uniform float range = 32.0;"
const DEPTH_ALBEDO := """	float v = floor(clamp(-VERTEX.z / range, 0.0, 1.0) * 65535.0 + 0.5);
	float hi = floor(v / 256.0);
	ALBEDO = vec3(hi / 255.0, (v - hi * 256.0) / 255.0, 1.0);"""
const DEPTH_SHADER := "shader_type spatial;\nrender_mode unshaded;\n" + DEPTH_UNIFORM + "\nvoid fragment() {\n" + DEPTH_ALBEDO + "\n}\n"
# a draw a picture leaves out (the side pictures' add / sub draws, _flat; the depth pictures' draws without z, _depth; the
# port pictures' alpha pass's add / sub draws, _cover): no colour, no depth
const NONE_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never;
void fragment() {
	discard;
}
"""
const LIT_ALBEDO := "\tALBEDO = c;"      # FighterLight.SHADER's colour out and an alpha-blended kind's alpha out (ALPHA_OUT),
const LIT_ALPHA := "\n\tALPHA = a;"       # which the side and depth pictures' layers replace (_layer_copy)
const BLEND_CUT := 0.5                    # a pixel of the side pictures is the fighter's whose surfaces make this share of it (_owners)

const WHOLE := ["scene", "flames", "petals", "glow"]   # the variants over the state's stage in its own materials
const PETAL_PRIM := 84                    # a petal's packet: a flat (no IIP) textured blended strip of one triangle ...
const PETAL_ALPHA := 0x44                 # ... Cs As + Cd (1 - As)
const PACKET_VERTEX := 0x30               # (s, t, q, -) floats, (r, g, b, a) and (x, y, z << 4, ADC) words (tools/draw_records.py PK_*)
const LIT_META := &"render_state_lit"     # a mesh's own surface overrides while a picture draws it per surface (_draw_culled)
const CULL_MODES := {BaseMaterial3D.CULL_BACK: "cull_back", BaseMaterial3D.CULL_FRONT: "cull_front",
		BaseMaterial3D.CULL_DISABLED: "cull_disabled"}   # a BaseMaterial3D cull mode -> a shader's render_mode word

static var _layer_shaders := {}           # [a FighterLight lit shader, the uniform its copy adds] -> the copy (_layer_copy)
static var _render_mode: RegEx            # a shader's render_mode list (_cull_of)
var failures := 0
var _lit_tex: StageTex                    # the lit stage's env passes (_stage with flat false): StageGlow.mark_env


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("render_state: needs a display (run without --headless)")
		quit(0)
		return
	var paths := OS.get_environment("SC3_STATE_CAPTURE").split(",", false)
	if paths.is_empty():
		print("render_state: set SC3_STATE_CAPTURE")
		quit(0)
		return
	_run(paths)


func _run(paths: PackedStringArray) -> void:
	await process_frame                              # the root takes children once the loop runs
	for p in paths:
		await _render(p)
	quit(1 if failures else 0)


func _mat(b: PackedByteArray, o: int) -> Transform3D:
	var r := func(i: int) -> Vector3: return Vector3(b.decode_float(o + 16 * i), b.decode_float(o + 16 * i + 4), b.decode_float(o + 16 * i + 8))
	return Transform3D(Basis(r.call(0), r.call(1), r.call(2)), r.call(3))


func _render(path: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("render_state: cannot read %s (an absolute path?)" % path)
		failures += 1
		return
	var data: Dictionary = parsed
	var proj := Marshalls.base64_to_raw(data.proj)
	var fx := -proj.decode_float(0)                  # x' = -fx x + 2048 z, y' = -fy y + 2048 z, w = z
	var fy := -proj.decode_float(20)
	var vw := roundi(W * fy / fx * SS)               # square pixels at fy: the width that keeps the game's horizontal field
	var vp := SubViewport.new()
	vp.size = Vector2i(vw, H * SS)
	vp.mesh_lod_threshold = 0.0                      # every model whole, as the root viewport (project.godot)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.near = 0.05
	cam.far = 30000.0                                # the viewer's: the sky domes
	BoutCamera.set_gs_fov(cam, rad_to_deg(2.0 * atan(CENTRE.y / fy)), fx / fy)   # the GS's pixel grid
	GammaFrame.attach(cam)                           # the shaders write the frame buffer's values
	var sky := Environment.new()                     # the scene pictures' frame background (StageBackground)
	vp.add_child(FighterLight.reset_pass())          # the section-0 blends' set 0 drawn again, as in the viewer
	# engine view space: x left, y up, z forward (screen x = 320 - fx x / z); Godot's camera looks down -z with x right
	var view := _mat(Marshalls.base64_to_raw(data.picture_view), 0)
	cam.global_transform = (Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))) * view).affine_inverse()
	cam.current = true
	if data.get("scene") != null:
		print("render_state: %s has an instance motion; the fighters are drawn without it" % path)
	var ev := Marshalls.base64_to_raw(data.eval)
	var sl := StageLights.new()
	sl.ev = ev
	var stage := _stage(vp, data.get("stage", []), data.get("stage_nodes"))
	var lit := _stage(vp, data.get("stage", []), data.get("stage_nodes"), false)
	var glow: StageGlow = null
	var background: StageBackground = null
	if lit != null:
		var lex := _extras(lit)
		_stage_anims(_lit_tex, data.stage_nodes.get("anims", {}) if data.get("stage_nodes") is Dictionary else {})
		background = StageBackground.new(Marshalls.base64_to_raw(lex.get("sc3_lights", {}).get("table", "")))
		background.bind(sky)
		background.update(cam.global_transform)
		var shade := StageShade.new(lex.get("sc3_light", {}))
		shade.bind(lit)
		StageUnder.bind(lit if lit.name == "stage" else lit.find_child("stage", true, false), lex.get("sc3_stage_under", []), shade,
				_lit_tex)
		var own: Dictionary = data.get("picture_light", {})
		var bright := _picture_brightness(own, 0, sl.stage_brightness())
		if not shade.states.is_empty():              # the stage's packets of the picture's frame, where the extract holds them
			shade.update(_picture_block(sl, 0, own) if own.has("0") else sl.block(0), bright)
		_lit_tex.set_light(sl.fog(), bright)
		glow = StageGlow.from_filters(lex.get("sc3_stage_filter", []))
		if glow and glow.aref == 0:
			glow = null                                  # AREF 0 copies the whole frame: no mask to picture
		if glow:
			glow.mark(lit, lex.get("sc3_glow_mask", {}))
			glow.mark_env(_lit_tex)
	var rigs := []
	# a state outside the bout (the title's, its stage 0778: tools/glow_capture.py pair --title) has no fighters, its fighter
	# records the last bout's (the extract's `flow_scene`, the game flow's scene; older extracts are the bouts')
	var bout := int(data.get("flow_scene", GameFlow.BATTLE)) == GameFlow.BATTLE
	if not bout:
		print("render_state: %s is in scene 0x%x: the stage alone" % [path, int(data.flow_scene)])
	for side in (2 if bout else 0):
		var f: Dictionary = data.fighters[side]
		var rig := _fighter(vp, f, sl, side + 1, data.get("picture_light", {}), data.get("models", []))
		if rig.is_empty():
			failures += 1
			continue
		rigs.append(rig)
		if rig.env:
			(rig.env as StageTex).set_light(GsFog.OFF, rig.bright)
		if glow:
			glow.mark_model(rig.node, rig.light, side)   # the fighter's blends, with a low AREF every alpha write (StageGlow.mark_model)
			glow.mark_env(rig.env)                       # the fighters' env passes over AREF (StageGlow.mark_env)
	var strong_chs := {}                             # the channels whose lists hold a strong hit's light (_without_strong)
	for s in data.get("strong", []):
		strong_chs[int(s.ch)] = true
	var shadows := ShadowState.of(data)              # the fighters' shadow volumes on each age's arrays (ShadowPass)
	var view_floats := Marshalls.base64_to_raw(data.picture_view).to_float32_array()   # the engine view (ShadowVolumes.gs_kept)
	var shadow_pass := ShadowPass.new()
	vp.add_child(shadow_pass)
	if shadows == null:
		print("render_state: %s has no shadow block: no shadows" % path)
	await process_frame
	for rig in rigs:
		if _array_at(rig.f, 1) != int(rig.f.prev):
			push_error("render_state: P%d's previous array 0x%x is not the one before its current 0x%x" % [rig.ch, int(rig.f.prev),
					int(rig.f.cur)])
			failures += 1
	var flames := _flames(data.get("flames"), rigs)
	var petals := _petals(data, lit, vp, fx, fy, view)
	var covers := {}                                 # age -> the alpha of its port and nored pictures (_cover_picture)
	for variant in ["port", "nored", "side", "depth"] + (["scene"] if lit else []) + (["flames"] if lit and flames else []) + (["petals"] if petals else []) + (["glow"] if glow else []):
		for rig in rigs:
			if variant == "depth":
				_depth(rig)
			else:
				_flat(rig, variant == "side")
			_glow_passes(rig, variant == "glow")
		if stage != null:
			stage.visible = variant == "side"
		if lit != null:
			lit.visible = variant in WHOLE
			_show_passes(lit, variant == "glow")
		if flames:
			flames.shown = variant == "flames"
			flames.draw(vp, cam.global_transform, CENTRE.y / fy)
		if petals:
			petals.visible = variant == "petals"
		var full: bool = variant in WHOLE                # a whole frame: the background under everything
		cam.environment = sky if full else null
		vp.transparent_bg = not full
		for rig in rigs:
			(rig.light as FighterLight).background = background if full else null
		if variant == "glow":
			GammaFrame.add_before(cam, glow)
		for age in AGES:
			var used := []
			for rig in rigs:
				var array := _array_at(rig.f, age)
				used.append("P%d 0x%x" % [rig.ch, array])
				(rig.node as Node3D).position = _origin(rig.f, array, 0)   # the fighter's point (slot 0): its layers sort from
				# there as the viewer's do (DrawLayers); _pose places the bones in the world whatever the node's place
				var blk: Dictionary = rig.block if variant != "nored" else _without_strong(rig.block, rig.ch, strong_chs.has(rig.ch))
				(rig.light as FighterLight).update(blk, rig.bright, _origin(rig.f, array, BODY_SLOT), _origin(rig.f, array, BUKI_SLOT))
				var collapsed := _pose(rig, array)
				for s in rig.spins:
					(rig.skel as Skeleton3D).set_bone_pose_rotation(s.bone, StageAnim.rot_y(s.angle).get_rotation_quaternion())
				if variant == "port" and not collapsed.is_empty():
					print("render_state: P%d 0x%x collapses %s" % [rig.ch, array, collapsed])
			shadow_pass.hide_volumes()
			if shadows != null and variant in ["port", "nored"] + WHOLE:
				shadow_pass.show_volumes(ShadowVolumes.gs_kept(shadows.volumes(age), view_floats, fy), shadows.colour())
			for i in 3:
				await RenderingServer.frame_post_draw
			var img := _picture(vp, variant == "depth", variant == "side")
			if variant in ["port", "nored"]:
				if not covers.has(age):
					covers[age] = await _cover_picture(rigs, vp)
				_take_alpha(img, covers[age])
			var out := path.get_basename() + "_%s_%d.png" % [variant, age]
			img.save_png(out)
			print("render_state: %s (%s)" % [out, ", ".join(used)])
			if variant == "glow":
				var mask := _glow_mask(glow)
				var mout := path.get_basename() + "_glowmask_%d.png" % age
				if mask == null or mask.save_png(mout) != OK:
					push_error("render_state: no glow mask for %s" % mout)
					failures += 1
				else:
					print("render_state: %s" % mout)
		if variant == "glow":
			GammaFrame.remove(cam, glow)
	for rig in rigs:                                 # the side colour off while its material lives (a freed override's RID
		_flat(rig, false)                            # was still drawn: "Parameter material is null")
	if stage != null:
		stage.visible = false
	if lit != null:
		lit.visible = false
	await RenderingServer.frame_post_draw
	if flames:
		flames.end()
	vp.queue_free()
	await process_frame


## The state's flames on the textures of the fighter that brings them (`rigs`' extras), null without.
static func _flames(of: Variant, rigs: Array) -> InfernoFlames:
	if not of is Dictionary:
		return null
	for rig in rigs:
		var fl := InfernoFlames.of_extras(rig.extras, GameRng.seeded(0))
		if fl == null:
			continue
		var drawn: Dictionary = of.get("picture", {})          # those the picture's frame drew: the state's tasks have stepped on
		if drawn.get("flames", []).size() != fl.flames.size():
			drawn = of
		for i in fl.flames.size():
			var f := fl.flames[i]
			var s: Array = drawn.flames[i]
			f.at = Vector3(s[0], s[1], s[2])
			f.half = s[3]
			f.cell = int(s[5])
			f.mirror = int(s[6]) != 0
			var near: Array = of.glows.reduce(func(a: Array, b: Array) -> Array:
				return a if Vector2(a[0] - s[0], a[2] - s[2]).length() <= Vector2(b[0] - s[0], b[2] - s[2]).length() else b)
			fl._glow(f, near[1])
		for s: Array in drawn.sparks:
			var p := InfernoFlames.Spark.new()
			p.at = Vector3(s[0], s[1], s[2])
			p.half = s[3]
			p.alpha = s[4]
			p.cell = int(s[5])
			p.mirror = int(s[6]) != 0
			p.shown = true
			fl.sparks.append(p)
		return fl
	return null


## The petals and their shadows the picture's frame drew (the extract's `draws.picture`) in the stage's own petal mesh, null without.
static func _petals(data: Dictionary, lit: Node3D, vp: Node, fx: float, fy: float, view: Transform3D) -> MeshInstance3D:
	if lit == null:
		return null
	var root: Node = lit if lit.name == "stage" else lit.find_child("stage", true, false)
	var sfx := StageFx.new(root.get_meta("extras", {}).get("sc3_stage_fx", {}))
	var packets: Variant = data.get("draws", {}).get("picture")
	var tris := petal_triangles(packets if packets is Array else [], fx, fy, view)
	if sfx.petals.is_empty() or tris.is_empty():
		return null
	var mesh := sfx._quad_mesh(vp, (sfx.petals[0] as Petals).tex, true)
	StageFx._fill_uv_tris(mesh, tris)
	mesh.visible = false
	print("render_state: %d petal triangles" % tris.size())
	return mesh


## The triangles of the petals' packets put back into the world for StageFx._fill_uv_tris: a vertex' view depth is its 1 / q, its
## Z scale what its Z is of that depth's own; the triangle's colour its last vertex'.
static func petal_triangles(packets: Array, fx: float, fy: float, view: Transform3D) -> Array:
	var out := []
	for p: Dictionary in packets:
		var b := Marshalls.base64_to_raw(p.verts)
		if int(p.prim) != PETAL_PRIM or int(p.alpha) != PETAL_ALPHA or b.size() != 3 * PACKET_VERTEX or not p.texture is Array \
				or p.texture[0] != "stage":
			continue
		var tri := []
		var last := 2 * PACKET_VERTEX + 0x10
		var colour := Vector3(b.decode_u32(last), b.decode_u32(last + 4), b.decode_u32(last + 8)) / 128.0
		for k in 3:
			var o := PACKET_VERTEX * k
			var w := 1.0 / b.decode_float(o + 8)
			var at := Vector3(-(b.decode_u32(o + 0x20) / 16.0 - 2048.0) * w / fx, -(b.decode_u32(o + 0x24) / 16.0 - 2048.0) * w / fy, w)
			var z := float(b.decode_u32(o + 0x28) >> 4) / (GsDepth.A + GsDepth.B / w)
			tri.append([view.affine_inverse() * at, Vector2(b.decode_float(o), b.decode_float(o + 4)) * w,
					b.decode_u32(last + 12) / 128.0, z, colour])
		out.append(tri)
	return out


## The fighter glb of (id, k) with the weapon the game draws on it (`WeaponAttach.drawn_path`), lit by `ch`'s block.
func _fighter(vp: Node, f: Dictionary, sl: StageLights, ch: int, pl: Dictionary, models: Array) -> Dictionary:
	var id := int(f.id)
	var fpath := "%s/fighter_%04d.glb" % [ASSETS, Roster.char_slot(id, int(f.k))]
	if not ResourceLoader.exists(fpath):
		push_error("render_state: no %s (id 0x%x, k %d)" % [fpath, id, int(f.k)])
		return {}
	var node := (load(fpath) as PackedScene).instantiate()
	var wpath := WeaponAttach.drawn_path(id, int(f.res), int(f.w), fpath, ASSETS)
	if Roster.is_random(id) and wpath == "":
		push_error("render_state: no weapon file of the pick 0x%x, w %d" % [int(f.res), int(f.w)])
		failures += 1
	var armed := wpath != "" and WeaponAttach.attach(node, wpath)
	DrawLayers.split(node)                           # the blended layers in the game's draw order (FighterRig)
	vp.add_child(node)
	var froot: Node = node if node.has_meta("extras") else node.find_child("fighter", true, false)
	var ex: Dictionary = froot.get_meta("extras", {})
	var skel := node.find_child("Skeleton3D", true, false) as Skeleton3D
	var slots := {}                                  # Skeleton3D bone -> matrix-array slot
	var names: Array = ex.get("sc3_bone_index", [])
	for k in names.size():
		if names[k] != null and skel.find_bone(String(names[k])) >= 0:
			slots[skel.find_bone(String(names[k]))] = k + 2
	if armed:
		var ws := (load(wpath) as PackedScene).instantiate()
		var wroot: Node = ws if ws.has_meta("extras") else ws.find_child("*", true, false)
		var wx: Dictionary = {}
		for n in [ws] + ws.find_children("*", "", true, false):
			if (n as Node).has_meta("extras") and (n as Node).get_meta("extras").has("sc3_weapon"):
				wx = (n as Node).get_meta("extras").sc3_weapon
		var ids := WeaponAttach.engine_ids(wx.get("bones", []), int(ex.sc3_mount.base))
		for b in wx.get("bones", []):
			var bi := skel.find_bone(String(b.name))
			if bi >= 0:
				slots[bi] = int(ids[int(b.i)]) + 2
		ws.free()
	var fl := FighterLight.new()
	fl.bind(node, ex.get("sc3_light", {}).get("materials", {}), ch - 1)   # the layers in the game's draw order of the sides
	TableSort.bind(node, ex.get("sc3_light", {}).get("materials", {}), ex.get("sc3_env", []))
	var spins := FighterRig.spins_of(ex, skel)
	_model_anims(fl, spins, models, ch - 1)
	var env := FighterRig.env_passes(node, ex, ch - 1)   # the viewer's _setup_fighter_env / FighterRig.bind_env
	var unbound := FighterRig.env_unbound(node, ex)
	if not unbound.is_empty():
		push_error("render_state: env passes drawn without the env shader: %s" % [unbound])
		failures += 1
	print("render_state: P%d %s + %s, %d of %d bones on slots, %d env passes, brightness %.3f" % [ch, fpath.get_file(),
			wpath.get_file(), slots.size(), skel.get_bone_count(), ex.get("sc3_env", []).size(), FighterLight.brightness(sl.ev, ch)])
	var draws := draws_of(ex)
	draws.add_sub = add_sub_of(node, env)
	return {node = node, skel = skel, slots = slots, f = f, light = fl, env = env, ch = ch, block = _picture_block(sl, ch, pl),
			bright = _picture_brightness(pl, ch, FighterLight.brightness(sl.ev, ch)), draws = draws, spins = spins,
			extras = ex}


## The animated floats of a fighter's and its weapon's models at the picture's frame (`models`: the extract's, tools/model_anims.py,
## the engine steps them in place): each op 8, flicker and turning joint of the port takes the state's floats of the record that
## starts as its own does, side `side`'s of two loaded models with one record.  Without them (an extract without --a5-dir) they
## stay at the file's start, logged.  Regression: Abyss's aura stood at its sheet's first frame, the darkest, where the game's
## picture shows a later one.
func _model_anims(fl: FighterLight, spins: Array, models: Array, side: int) -> void:
	for a in fl.anims:
		var live := _live_of(models, "uv", a.v, side, int(a.mode), int(a.cols))
		if not live.is_empty():
			a.v = uv_back(int(a.mode), live, PICTURE_BACK / GAME_FPS)
	for fk in fl.flickers:
		var live := _live_of(models, "flickers", PackedFloat32Array([fk.a, fk.b, fk.t]), side)
		if not live.is_empty():
			fk.t = live[2] - PICTURE_BACK / GAME_FPS
	for s in spins:
		var live := _live_of(models, "spins", PackedFloat32Array([s.speed, s.angle]), side)
		if not live.is_empty():
			s.angle = live[1] - s.speed / GAME_FPS       # the record steps before the draw: one frame back
	fl.step(0.0)


## The state's floats of the record `kind` of `models` whose file values are `init` (an op 8's `mode` and `cols` too); empty
## (logged) without one.
static func _live_of(models: Array, kind: String, init: PackedFloat32Array, side: int, mode := -1, cols := -1) -> PackedFloat32Array:
	var hits: Array[PackedFloat32Array] = []
	for m: Dictionary in models:
		for e: Dictionary in m.get(kind, []):
			if (mode < 0 or int(e.mode) == mode and int(e.cols) == cols) and PackedFloat32Array(e.init) == init:
				hits.append(PackedFloat32Array(e.live))
				break
	if hits.is_empty():
		print("render_state: no live %s record of %s (extract with --a5-dir): it stays at the file's start" % [kind, init])
		return PackedFloat32Array()
	return hits[mini(side, hits.size() - 1)]


## The floats of an op 8 (`v`, StageTex.uv_step) `dt` seconds earlier.
static func uv_back(mode: int, v: PackedFloat32Array, dt: float) -> PackedFloat32Array:
	var out := v.duplicate()
	match mode:
		StageTex.UV_SCROLL:
			out[0] -= v[2] * dt
			out[1] -= v[3] * dt
		StageTex.UV_SHEET:
			out[0] = fposmod(v[0] - v[2] * dt, v[1])
		StageTex.UV_WAVE:
			out[0] -= v[3] * dt
			out[1] -= v[4] * dt
	return out


## The lit stage's op 8 floats and flip-book frames at the picture's frame (`anims`: the extract's stage_nodes.anims): a block's
## by its node and file values (a block out of view does not step), a counter's by its frame count and file values.
static func _stage_anims(tex: StageTex, anims: Dictionary) -> void:
	for e in tex.uv:
		for a: Dictionary in anims.get("uv", []):
			if e.node == "node_%04d" % int(a.node) and int(a.mode) == e.mode and int(a.cols) == e.cols and PackedFloat32Array(a.init) == e.v:
				e.v = uv_back(e.mode, PackedFloat32Array(a.live), PICTURE_BACK / GAME_FPS)
				break
	for b in tex.books:
		for a: Dictionary in anims.get("books", []):
			if int(a.count) == b.count and PackedFloat32Array(a.init) == PackedFloat32Array([b.rate, b.frame]):
				b.frame = fposmod(float(a.live[1]) - float(a.live[0]) / GAME_FPS, float(b.count))   # stepped before the draws
				break
	tex.step(0.0)


## The block of channel `ch` the picture's frame drew with (`pl`: the extract's picture_light), in StageLights.block's form.
func _picture_block(sl: StageLights, ch: int, pl: Dictionary) -> Dictionary:
	if not pl.has(str(ch)):
		push_error("render_state: no picture_light for channel %d (re-extract the state): the state's block instead" % ch)
		failures += 1
		return sl.block(ch)
	var tmp := StageLights.new()
	tmp.ev = sl.ev.duplicate()
	var raw := Marshalls.base64_to_raw(pl[str(ch)].block)
	for i in raw.size():
		tmp.ev[StageLights.BLOCK + StageLights.BLOCK_SIZE * ch + i] = raw[i]
	return tmp.block(ch)


## The brightness the picture's frame drew channel `ch` with (`pl` as in _picture_block), `newest` where the extract holds none.
## Regression: a strong hit's dimming is a frame further in the state, and strong_000416_d6's stage came out 4.5 % too dark.
func _picture_brightness(pl: Dictionary, ch: int, newest: float) -> float:
	var own: Variant = pl.get(str(ch))
	return float(own.get("brightness", newest)) if own is Dictionary else newest


## The state's stage (`stage` = [id, layout], the game's 0x419c8c) on the state's own node matrices, weights and matrix arrays
## (`nodes`: the extract's stage_nodes, StageAnim.apply; at its node rest matrices, every node drawn, without them), every mesh
## unlit and opaque in STAGE_COLOUR and hidden until the side pictures: the fighter pixels the game's stage covers (feet below a
## raised floor, a weapon behind a pillar) drop out of the side pictures and so out of the comparison.  Null without its glb
## (logged).  At rest 0102's hidden nodes (weight 0) covered the whole picture of states 198 and 370.
func _stage(vp: Node, stage: Array, nodes: Variant, flat := true) -> Node3D:
	var path := SelectModel.new().stage_path(Vector2i(int(stage[0]), int(stage[1]))) if stage.size() >= 2 else ""
	if path == "":
		print("render_state: no stage glb for %s: the side pictures leave the stage's cover out" % [stage])
		return null
	var node := (load(path) as PackedScene).instantiate() as Node3D
	var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
	if not flat:                                     # its own materials (`lit`: the glow variant), as the viewer draws them
		BoutViewer.apply_gs_blend(node)
		if root:                                     # the blended layers in the game's draw order (the alpha writes' last)
			BoutViewer.order_stage_nodes(root, _extras(node).get("sc3_stage_anim", {}))
		_lit_tex = StageTex.new(_extras(node).get("sc3_stage_tex", {}))
		_lit_tex.bind(root)
	if nodes is Dictionary:
		var anim := StageAnim.new(root.get_meta("extras", {}).get("sc3_stage_anim", {}) if root else {})
		anim.bind(root)
		state_stage(anim, nodes)
		anim.apply()
		print("render_state: stage on the state's node matrices (%d hidden, %d at the picture's frame's)" % [
				range(anim.nodes.size()).filter(func(i: int) -> bool: return not anim.node_drawn(i)).size(),
				nodes.get("picture", {}).get("world", {}).size()])
	else:
		print("render_state: no stage_nodes (extract with --a4-dir): the stage at its node rest matrices")
	if not flat:
		node.visible = false
		vp.add_child(node)
		return node
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = STAGE_SHADER
	mat.set_shader_parameter("colour", STAGE_COLOUR)
	for n in node.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).material_override = mat
	node.visible = false
	vp.add_child(node)
	print("render_state: stage %s in the side pictures" % path.get_file())
	return node


## The stage root's extras of a stage glb's scene.
func _extras(node: Node) -> Dictionary:
	var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
	return root.get_meta("extras", {}) if root else {}


## StageGlow's scene grid as the last frame left it: the GS alpha of each pixel (its last alpha write, else the full alpha).
func _glow_mask(glow: StageGlow) -> Image:
	var raw: PackedByteArray = glow.buffers().get("scene", PackedByteArray())
	if raw.size() != StageGlow.SCENE.x * StageGlow.SCENE.y * 8:
		return null
	var grey := PackedByteArray()
	grey.resize(StageGlow.SCENE.x * StageGlow.SCENE.y)
	for i in grey.size():
		grey[i] = clampi(int(raw.decode_half(8 * i + 6)), 0, 255)
	return Image.create_from_data(StageGlow.SCENE.x, StageGlow.SCENE.y, false, Image.FORMAT_L8, grey)


## Fill `anim`'s node-stream outputs from a state (`nodes`: the extract's stage_nodes, offsets as strings): the world matrices,
## those of the nodes the state's frame moved at the picture's frame's (`picture`, tools/light_packets.py picture_nodes: the
## picture is the frame before the state's; 0102's rocking ships, 0020's turning nodes), the weight words, the arrays' current
## elements and their elements (the skinned packets' palettes), the springs' of the picture's frame (`previous`).
static func state_stage(anim: StageAnim, nodes: Dictionary) -> void:
	for off in nodes.get("world", {}):
		anim.world[int(off)] = StageAnim.engine_matrix(Array(Marshalls.base64_to_raw(nodes.world[off]).to_float32_array()))
	var pic: Dictionary = nodes.get("picture", {}).get("world", {})
	for off in pic:
		anim.world[int(off)] = StageAnim.engine_matrix(Array(Marshalls.base64_to_raw(pic[off]).to_float32_array()))
	for off in nodes.get("weight", {}):
		anim.weights[int(off)] = float(nodes.weight[off])
	for pp in nodes.get("arrays", {}):
		anim.arrays[int(pp)] = int(nodes.get("previous", {}).get(pp, nodes.arrays[pp]))
	for lo in nodes.get("mem", {}):
		var f := Marshalls.base64_to_raw(nodes.mem[lo]).to_float32_array()
		for k in f.size() / 16:
			anim.mem[int(lo) + 0x40 * k] = StageAnim.engine_matrix(Array(f.slice(16 * k, 16 * k + 16)))


## The block without the strong hit's light: on a channel whose list holds one (`strong`, the extract's lights of HSV 0.015, 1, 1)
## the colour of the slot of its group (EffectLights.GROUP 2: slot 2, `cols[3]`, +0x80) and any other colour of its hue (RGB 1,
## 0.09, 0 times its level: the specular +0x50 when it is the dominant light) turned black; the "nored" pictures, whose
## difference from the "port" ones shows where that slot lights the fighter.  The slot also holds the other lights of group 2
## the evaluation adds to the slot's main light (StageLights._slots): state 891's slot 2 is orange, (4.59, 2.81, 0) on P1, and
## its hue alone found no slot there (docs/formats/motion-commands.md 5 "The strong hit's light").
func _without_strong(block: Dictionary, ch: int, has_strong: bool) -> Dictionary:
	var out := block.duplicate(true)
	for i in (out.cols as Array).size():
		var c: Color = out.cols[i]
		if _is_strong(c) or (has_strong and i == STRONG_SLOT):
			out.cols[i] = Color(0, 0, 0)
			print("render_state: channel %d colour %d %s is the strong hit's light%s" % [ch, i, c,
					"" if _is_strong(c) else "'s slot, shared with another light of its group"])
	return out


## Every mesh of the fighter and its weapon drawn unlit and opaque in its side's colour (`on`), or with its own materials again;
## each surface drops the faces its own material drops (`_cull_of` of what it draws: FighterLight's lit shader, cull_back for an
## op that is `culled`, an env pass's shader, or its glb material; one side material per surface where an instance's surfaces
## differ, `_draw_culled`); an add / sub draw (`add_sub_of`: the GS add and sub
## blends, Cd + Cs x As and Cd - Cs x As, and the blended env passes, Cd + Cs x C and Cd x As (+ Cs); every billboard of the DVD
## among them, Abyss's aura and Inferno's and Night Terror's flames, 20 add and 4 sub draws)
## draws nothing (NONE_SHADER): it changes the colour of the pixel behind it and has no surface of its own to show, so the pixel
## is the fighter's whose surface lies behind it (the other fighter's, its own, or no fighter's), as the port pictures' alpha
## (_cover_picture); an alpha-tested or alpha-blended layer (FighterLight's MASK and BLEND kinds: every one of the DVD's is
## bound to its lit shader in an instance of its own) blends the side's colour as its draw blends its own (_side_layer: the alpha
## test's texels, an alpha blend's share As), and the pixel goes to the side with BLEND_CUT of it or more (_owners).
## Regression: the add / sub draws' whole sheets in the side's colour took the other fighter's pixels behind them (Abyss's
## aura disc, wider than Abyss; Night Terror's add-blended wing) and gave the fighter the port's add layers over the empty frame
## (the flames, the wing: the colour on black where the game shows it on the stage), while the port pictures' alpha (since
## _cover) left them out; the alpha-tested and alpha-blended layers drew their whole sheets, their texels' alpha and alpha
## test left out (the hair's and the lashes' cards, the cloth's cut-outs over the other fighter); the side colour's material
## dropped every back face, while the lit shader draws both sides of a surface whose op is not culled (most of them; 117 of
## the fighters' 3,987 meshes mix both), so the fighter's back faces seen past its edges and through its layers' transparent
## texels read port alpha 255 and no side; the multiplying env passes drew their whole sheets (Night Terror's: up to 4 pixels of
## a view); each fragment of an alpha blend was cut at BLEND_CUT on its own, so faint ones over each other, which the lit frame
## adds up past it, took no pixel (fighter 0009's body_tex_2480: 126 pixels of a front view, 0008's body_tex_3380: 296).
static func _flat(rig: Dictionary, on: bool) -> void:
	var colour: Color = SIDE_COLOURS[int(rig.ch) - 1]
	var sides := {}                       # a cull mode -> the side colour's material that drops those faces (_side_mat)
	var none: ShaderMaterial = null
	var layers := {}                      # an alpha-tested / alpha-blended layer's lit material -> its side material
	if on:
		none = _shader_material(NONE_SHADER)
		layers = _layers_of(rig, func(m: Dictionary) -> bool: return int(m.kind) in [FighterLight.MASK, FighterLight.BLEND])
	var side_mat := func(cull: int) -> Material: return _side_mat(sides, cull, colour)
	var side_layer := func(lit: ShaderMaterial) -> Material: return _side_layer(lit, colour)
	for n in _meshes(rig):
		var mi := n as MeshInstance3D
		if not on:
			n.material_override = null
			_lit_back(mi)
			continue
		if _all_of(n, rig.draws.add_sub):
			n.material_override = none
		elif not _draw_layer(n, layers, side_layer):
			_draw_culled(n, side_mat)


## The lit materials of the fighter's and its weapon's layers that `takes` (an entry of FighterLight `mats`, one of `bind`'s
## draws -> bool) picks, each -> null (`_draw_layer` puts its copy there).
static func _layers_of(rig: Dictionary, takes: Callable) -> Dictionary:
	var out := {}
	var light: FighterLight = rig.get("light")
	for m in (light.mats if light else []):
		if m.role == FighterLight.DRAW and takes.call(m):
			out[m.sm] = null
	return out


## `n` drawn in the copy `copy_of` (its lit ShaderMaterial -> Material) makes of its lit material, one copy per material in
## `layers` (`_layers_of`); false, `n` as it was, when it is no instance of one such layer (DrawLayers.split gives every layer
## an instance of its own; one among other surfaces is logged) or its shader gives no copy.
static func _draw_layer(n: GeometryInstance3D, layers: Dictionary, copy_of: Callable) -> bool:
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null:
		return false
	var count := mi.mesh.get_surface_count()
	for s in count:
		var lit := _lit(mi, s)
		if not layers.has(lit):
			continue
		if count > 1:
			push_error("render_state: %s draws a layer (%s) among its %d surfaces" % [mi.name,
					mi.mesh.surface_get_material(s).resource_name, count])
			return false
		if layers[lit] == null:
			layers[lit] = copy_of.call(lit)
		if layers[lit] != null:
			n.material_override = layers[lit]
		return layers[lit] != null
	return false


## `n` drawn in `mat_of`'s material (a BaseMaterial3D cull mode -> Material) that drops the faces its own draw drops
## (`_cull_of`): one override for the instance, or, where its surfaces differ, one material per surface, its own surface
## overrides kept in LIT_META meanwhile (`_lit_back` gives them back: `_flat` with `on` false).
static func _draw_culled(n: GeometryInstance3D, mat_of: Callable) -> void:
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		n.material_override = mat_of.call(BaseMaterial3D.CULL_BACK)   # no surface to follow (Night Terror has an empty mesh)
		return
	var culls := []
	for s in mi.mesh.get_surface_count():
		culls.append(_cull_of(_lit(mi, s)))
	if culls.all(func(c: int) -> bool: return c == culls[0]):
		_lit_back(mi)
		n.material_override = mat_of.call(culls[0])
		return
	n.material_override = null
	if not mi.has_meta(LIT_META):
		var own := []
		for s in culls.size():
			own.append(mi.get_surface_override_material(s))
		mi.set_meta(LIT_META, own)
	for s in culls.size():
		mi.set_surface_override_material(s, mat_of.call(culls[s]))


## The side colour's unshaded material that drops the faces `cull` drops (a BaseMaterial3D cull mode), one per mode in `sides`.
static func _side_mat(sides: Dictionary, cull: int, colour: Color) -> StandardMaterial3D:
	if not sides.has(cull):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = colour
		m.cull_mode = cull
		sides[cull] = m
	return sides[cull]


## The material surface `s` of `mi` draws in its own pictures: its surface override (FighterLight's lit shader, an env pass's
## shader), kept in LIT_META while a side or depth picture draws it (_draw_culled), or its glb material.
static func _lit(mi: MeshInstance3D, s: int) -> Material:
	var own: Material = (mi.get_meta(LIT_META) as Array)[s] if mi.has_meta(LIT_META) else mi.get_surface_override_material(s)
	return own if own != null else mi.mesh.surface_get_material(s)


## `mi`'s own surface overrides back from LIT_META (_draw_culled), if it holds them.
static func _lit_back(mi: MeshInstance3D) -> void:
	if mi == null or not mi.has_meta(LIT_META):
		return
	var own: Array = mi.get_meta(LIT_META)
	for s in own.size():
		mi.set_surface_override_material(s, own[s])
	mi.remove_meta(LIT_META)


## The faces material `m` drops, as a BaseMaterial3D cull mode: a BaseMaterial3D's own, a shader's render_mode (cull_disabled,
## cull_front, else Godot's default cull_back: FighterLight's and StageTex's shaders give cull_back to a culled draw).
static func _cull_of(m: Material) -> int:
	if m is BaseMaterial3D:
		return (m as BaseMaterial3D).cull_mode
	var sm := m as ShaderMaterial
	if sm == null or sm.shader == null:
		return BaseMaterial3D.CULL_BACK
	if _render_mode == null:
		_render_mode = RegEx.create_from_string("render_mode\\s+([^;]*);")
	for hit in _render_mode.search_all(sm.shader.code):
		for t in hit.get_string(1).split(","):
			var cull: Variant = CULL_MODES.find_key(t.strip_edges())
			if cull != null:
				return cull
	return BaseMaterial3D.CULL_BACK


## The side picture's material of an alpha-tested or alpha-blended layer drawn in `lit` (FighterLight's lit shader of its
## kind): a copy of that shader whose colour is `colour`, its blend's alpha the lit draw's As (the texel's alpha x the op's
## alpha_scale x the vertex alpha, at its UV, sheet and GS level), so a side's channel adds up to the share of the pixel its
## surfaces make, as the lit frame's colours do; it keeps the lit draw's pass, order (render priority) and depth: a section-0
## blend's faint fragment writes its z and hides what lies behind it as in the game, a late blend draws over the layers
## drawn before it whatever their depth.
## Regression (the cut by discarding, the copy opaque): a section-0 blend took its strong fragments behind its own faint
## ones (Night Terror's body_tex_1510: 342 pixels in a front view).
static func _side_layer(lit: ShaderMaterial, colour: Color) -> ShaderMaterial:
	var m := _layer_copy(lit, "uniform vec3 side_colour;", {LIT_ALBEDO: "\tALBEDO = side_colour;"})
	if m != null:
		m.set_shader_parameter("side_colour", Vector3(colour.r, colour.g, colour.b))
	return m


## The depth picture's material of a layer with an alpha test drawn in `lit` (FighterLight's lit shader): a copy of that shader
## that writes its view depth (DEPTH_ALBEDO) in place of its colour, a blend's without its alpha (the depth bytes whole), so the
## texels its alpha test drops write none, as in the game (TEST_1 0x5002d: ATST GREATER 2, AFAIL KEEP: neither the colour nor
## the z), and it drops the faces the lit draw drops.
static func _depth_layer(lit: ShaderMaterial) -> ShaderMaterial:
	var m := _layer_copy(lit, DEPTH_UNIFORM, {LIT_ALBEDO: DEPTH_ALBEDO, LIT_ALPHA: ""})
	if m != null:
		m.set_shader_parameter("range", DEPTH_RANGE)
	return m


## A copy of `lit` (FighterLight's lit shader of an alpha-tested or alpha-blended layer) with the lines `swaps` replaced and
## the uniform `uniform` added, `lit`'s uniforms and render priority taken over and none of its passes; null (logged) for a
## shader without the colour out.
static func _layer_copy(lit: ShaderMaterial, uniform: String, swaps: Dictionary) -> ShaderMaterial:
	var key := [lit.shader, uniform]
	if not _layer_shaders.has(key):
		var code := lit.shader.code
		if not LIT_ALBEDO in code:
			push_error("render_state: a lit shader without its colour out (%s)" % lit.shader.resource_path)
			return null
		code = code.replace("shader_type spatial;", "shader_type spatial;\n" + uniform)
		for line: String in swaps:
			code = code.replace(line, swaps[line])
		var sh := Shader.new()
		sh.code = code
		_layer_shaders[key] = sh
	var m := ShaderMaterial.new()
	m.shader = _layer_shaders[key]
	for u: Dictionary in lit.shader.get_shader_uniform_list():
		m.set_shader_parameter(u.name, lit.get_shader_parameter(u.name))
	m.render_priority = lit.render_priority
	return m


## Every mesh of the fighter and its weapon drawn as its view depth (DEPTH_SHADER) where it writes the game's z, each surface
## without the faces its own draw drops (`_draw_culled`, as in the side pictures: the lit shader draws both sides of a surface
## whose op is not culled); a draw of sections 1 / 2 (`draws_of` zless, the billboards among them) draws nothing there
## (NONE_SHADER), a billboard draw that writes z (none on the DVD) is turned to the camera (`_turned`), a layer with an alpha
## test (the op's `above`: the alpha-tested ones and Rock's section-0 blend, 0051, 0053, 0055 draw 25) writes the depth of the
## texels its test passes (`_depth_layer`), the other section-0 blends and an env pass that of their whole sheets, as the
## game's (TEST_1 0x50000).  `_flat` with `on` false gives the own materials back.  Regression: the depth pictures held the
## blended layers of sections 1 / 2, whose pixels the game's effects and shadow volumes are not tested against (model.md 2.2
## "Draw sections"), and dropped every back face (Godot's default cull_back): a back face seen past a fighter's edges or
## through its openings gave the depth of what lies behind it, or none, and an effect between the two was drawn over it; an
## alpha-tested layer, then Rock's blend, wrote its whole sheet's depth, the holes of its texture too, and hid an effect
## behind them.
static func _depth(rig: Dictionary) -> void:
	var turned := _shader_material(_turned(DEPTH_SHADER))
	var none := _shader_material(NONE_SHADER)
	turned.set_shader_parameter("range", DEPTH_RANGE)
	var depths := {}                      # a cull mode -> the depth material that drops those faces (_depth_mat)
	var depth_mat := func(cull: int) -> Material: return _depth_mat(depths, cull)
	var layers := _layers_of(rig, func(m: Dictionary) -> bool: return m.op.has("above"))   # lit material -> its depth material
	for n in _meshes(rig):
		if _all_of(n, rig.draws.zless):
			n.material_override = none
		elif _all_of(n, rig.draws.billboard):
			n.material_override = turned
		elif not _draw_layer(n, layers, _depth_layer):
			_draw_culled(n, depth_mat)


## The depth pictures' material (DEPTH_SHADER) that drops the faces `cull` drops (a BaseMaterial3D cull mode), one per mode in
## `depths`.
static func _depth_mat(depths: Dictionary, cull: int) -> ShaderMaterial:
	if not depths.has(cull):
		var m := _shader_material(DEPTH_SHADER.replace("render_mode unshaded;", "render_mode unshaded, %s;" % CULL_MODES[cull]))
		m.set_shader_parameter("range", DEPTH_RANGE)
		depths[cull] = m
	return depths[cull]


## The add / sub draws of the fighter and its weapon (`add_sub_of`, the billboards among them) drawn in `none` (NONE_SHADER: the
## port pictures' alpha pass, _cover_picture), or with their own materials again (null).
static func _cover(rig: Dictionary, none: ShaderMaterial) -> void:
	for n in _meshes(rig):
		if _all_of(n, rig.draws.add_sub):
			n.material_override = none


## The picture whose alpha the port and nored pictures of this age take (_take_alpha): the same draws but the add / sub ones
## (_cover).  A GS add or sub blend (Cd + Cs x As, Cd - Cs x As; an add env pass Cd + Cs x C) changes the colour of the pixel
## behind it and owns no pixel (_flat), but Godot's blend_add and blend_sub add the source's alpha x alpha to the frame's
## alpha or take it away.  Regression: the add layers over the empty frame read alpha 255 (Inferno's and Night Terror's
## flames, Night Terror's add-blended wing: the colour on black where the game shows it on the stage, taken into
## state_capture.py's measure of both fighters and the placement it lends, `nudge`), the add env passes raised the alpha of
## the half-covered pixels of their base to 255, and the surface behind a sub layer read below 255 (not compared: 883 of 0008's
## 940 pixels under Abyss's aura, fighter_0009's own surface under its sub layer, in rest-pose renders).  The env passes that
## multiply (ENV_MUL; no fighter's or weapon's surface is of the MUL kind) are left out too: in rest-pose renders of ten
## fighters they moved no pixel across 255.
func _cover_picture(rigs: Array, vp: SubViewport) -> Image:
	var none := _shader_material(NONE_SHADER)
	for rig in rigs:
		_cover(rig, none)
	for i in 3:
		await RenderingServer.frame_post_draw
	var img := _picture(vp, false)
	for rig in rigs:
		_cover(rig, null)
	return img


## The viewport's picture at the game's frame size, `nearest` for the depth pictures (their bytes are numbers, not colours),
## `owned` for the side pictures (`_owners` on the drawn pixels, before the resize mixes them).
static func _picture(vp: SubViewport, nearest: bool, owned := false) -> Image:
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	if owned:
		_owners(img)
	img.resize(W, H, Image.INTERPOLATE_NEAREST if nearest else Image.INTERPOLATE_CUBIC)
	return img


## Each pixel of the side picture `img` (RGBA8) whole to the side, or the stage before them, that makes BLEND_CUT of it or more,
## black where none does; its alpha kept.
static func _owners(img: Image) -> void:
	var px := img.get_data()
	var cut := ceili(BLEND_CUT * 255.0)
	for i in range(0, px.size(), 4):
		for c in 3:
			var v := px[i + c]
			if v != 0 and v != 255:
				px[i + c] = 255 if v >= cut else 0
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, px)


## `img`'s colours with `cover`'s alpha (two RGBA8 pictures of one size).
static func _take_alpha(img: Image, cover: Image) -> void:
	var px := img.get_data()
	var cv := cover.get_data()
	for i in range(3, px.size(), 4):
		px[i] = cv[i]
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, px)


## The glb materials of a fighter and its weapon (`ex`: the fighter root's extras, WeaponAttach.attach merged the weapon's
## into them) that draw as billboards (`billboard`, FighterLight.billboard: their vertices at their node's origin, their own
## places in CUSTOM0) and those that write no z in the game (`zless`: every draw of sections 1 / 2 and every env pass of them;
## set 1 begins with ZBUF_1 ZMSK 1 and section 2 goes out with the effects, model.md 2.2 "Draw sections"; every billboard
## draw of the DVD is one of them), each a set of names.
static func draws_of(ex: Dictionary) -> Dictionary:
	var out := {billboard = {}, zless = {}}
	var ops: Dictionary = ex.get("sc3_light", {}).get("materials", {})
	for name: String in ops:
		if FighterLight.billboard(ops[name]):
			out.billboard[name] = true
		if int(ops[name].get("section", 0)) != 0:
			out.zless[name] = true
	for e: Dictionary in ex.get("sc3_env", []):
		if int(e.get("section", 0)) != 0:
			out.zless[String(e.material)] = true
	return out


## The glb materials of the fighter and its weapon under `root` (split and bound, `env` its env passes, FighterRig.env_passes)
## whose draw changes the colour of the pixel behind it: an env pass bound to add or multiply (every StageTex blend but ENV_OPAQUE) and every other
## surface of a GS add or sub blend (FighterLight.kind_of ADD / SUB: the billboards among them; taken from the drawn surfaces,
## as a glb material of such a blend may have no entry in extras.sc3_light), a set of names.
static func add_sub_of(root: Node, env: StageTex) -> Dictionary:
	var out := {}
	var env_blend := {}
	if env != null:
		for e in env.env:
			env_blend[String(e.material)] = int(e.blend)
			if int(e.blend) != StageTex.ENV_OPAQUE:
				out[String(e.material)] = true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if m != null and not env_blend.has(m.resource_name) \
					and FighterLight.kind_of(m) in [FighterLight.ADD, FighterLight.SUB]:
				out[m.resource_name] = true
	return out


## True when every surface of `n` draws a glb material named in `names`.  An instance can take one override alone: one
## whose surfaces differ is logged and false (DrawLayers.split gives every blended surface, the billboards and the draws of
## sections 1 / 2 among them, an instance of its own).
static func _all_of(n: GeometryInstance3D, names: Dictionary) -> bool:
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return false
	var hits := 0
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		hits += int(m != null and names.has(m.resource_name))
	if hits != 0 and hits != mi.mesh.get_surface_count():
		push_error("render_state: %s mixes %d marked surfaces with %d others" % [mi.name, hits,
				mi.mesh.get_surface_count() - hits])
	return hits == mi.mesh.get_surface_count()


## `code` (a spatial shader with `render_mode unshaded;` and no vertex function) with its vertices placed as a billboard draw
## places them (FighterLight.BILLBOARD_GLSL `billboard_vertex`, from the camera that draws it) and both sides drawn, as every
## billboard draw of the DVD (a sheet turned to the camera shows it the same face from anywhere).
static func _turned(code: String) -> String:
	return code.replace("render_mode unshaded;", "render_mode unshaded, cull_disabled;\n" + FighterLight.BILLBOARD_GLSL
			+ "void vertex() {\n\tVERTEX = billboard_vertex(VERTEX, CUSTOM0.xyz, MODEL_MATRIX, INV_VIEW_MATRIX);\n}\n")


static func _shader_material(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


## The fighter's and weapon's drawn meshes, without StageGlow's alpha passes, whose override is their material (regression:
## the variants took it away, so a pass drew its surface again in the default material).
static func _meshes(rig: Dictionary) -> Array:
	return (rig.node as Node).find_children("*", "GeometryInstance3D", true, false) \
			.filter(func(n: Node) -> bool: return not n.has_meta(StageGlow.PASS_META))


## StageGlow's alpha passes of the fighter and weapon shown in the glow picture alone (they write the frame's alpha).
static func _glow_passes(rig: Dictionary, on: bool) -> void:
	_show_passes(rig.node, on)


## StageGlow's alpha passes under `root`, shown (`on`) or not.
static func _show_passes(root: Node, on: bool) -> void:
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		if n.has_meta(StageGlow.PASS_META):
			(n as GeometryInstance3D).visible = on


static func _is_strong(c: Color) -> bool:
	return c.r > 0.2 and c.g < 0.15 * c.r and c.b < 0.05 * c.r


## The matrix array of `age` frames before a fighter's current one: the ring steps up by 0x4000 and wraps (the array before
## 0x54d0 is 0xd4d0; every saved state's +0xb98 says so).
static func _array_at(f: Dictionary, age: int) -> int:
	return ARRAYS[posmod(ARRAYS.find(int(f.cur)) - age, ARRAYS.size())]


## A basis with an element of the EE's float range's end (0x7f7fffff, what its FPU gives for 0 / 0).
static func _huge(b: Basis) -> bool:
	for v in [b.x, b.y, b.z]:
		if absf(v.x) >= EE_HUGE or absf(v.y) >= EE_HUGE or absf(v.z) >= EE_HUGE:
			return true
	return false


## The origin of slot `slot` of matrix array `array` of a fighter (Vector3.ZERO without that array).
func _origin(f: Dictionary, array: int, slot: int) -> Vector3:
	for i in (f.arrays as Array).size():
		if int(f.arrays[i]) == array:
			return _mat(Marshalls.base64_to_raw(f.matrices[i]), 0x40 * slot).origin
	return Vector3.ZERO


## Every bone with a slot on the game's world matrix of array `array`, the others on their parent by their rest; a slot
## beyond the saved array fails.
func _pose(rig: Dictionary, array: int) -> Array[String]:
	var f: Dictionary = rig.f
	var k := -1
	for i in (f.arrays as Array).size():
		if int(f.arrays[i]) == array:                # JSON numbers are floats
			k = i
	if k < 0:
		push_error("render_state: no matrix array 0x%x in the state" % array)
		failures += 1
		return []
	var raw := Marshalls.base64_to_raw(f.matrices[k])
	var sk: Skeleton3D = rig.skel
	var to_sk := sk.global_transform.affine_inverse()
	var n := sk.get_bone_count()
	var glob: Array[Transform3D] = []
	glob.resize(n)
	var missing := []
	var collapsed: Array[String] = []
	for i in n:
		var parent := sk.get_bone_parent(i)
		var slot := int(rig.slots.get(i, -1))
		if slot >= 0 and 0x40 * slot + 0x40 <= raw.size():
			var m := _mat(raw, 0x40 * slot)
			if _huge(m.basis):                       # the EE's largest float (a 0 / 0 on its FPU): no drawable pose
				m.basis = Basis.from_scale(Vector3.ZERO)
			glob[i] = to_sk * m
		else:
			if slot >= 0:
				missing.append(sk.get_bone_name(i))
			glob[i] = (glob[parent] if parent >= 0 else Transform3D.IDENTITY) * sk.get_bone_rest(i)
	for i in n:
		var parent := sk.get_bone_parent(i)
		if parent >= 0 and is_zero_approx(glob[parent].basis.determinant()):
			push_error("render_state: P%d's bone %s hangs on the collapsed %s" % [rig.ch, sk.get_bone_name(i), sk.get_bone_name(parent)])
			failures += 1
			continue
		var local := (glob[parent].affine_inverse() if parent >= 0 else Transform3D.IDENTITY) * glob[i]
		if not local.is_finite():
			push_error("render_state: P%d's bone %s (slot %s) has no finite local pose: %s on %s" % [rig.ch, sk.get_bone_name(i),
					rig.slots.get(i, -1), glob[i], glob[parent] if parent >= 0 else null])
			failures += 1
			continue
		sk.set_bone_pose_position(i, local.origin)
		var sc := local.basis.get_scale()
		if minf(sc.x, minf(sc.y, sc.z)) < COLLAPSED:
			# the game collapses a bone to its point (rows 0: Siegfried's SIRI_r01__SHIT / SIRI_l01__SHIT; rows of the largest
			# float, _huge: Amy's hit08__SHIT), and what it skins is not drawn
			sk.set_bone_pose_rotation(i, Quaternion.IDENTITY)
			sk.set_bone_pose_scale(i, sc)
			collapsed.append(sk.get_bone_name(i))
			continue
		sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
		sk.set_bone_pose_scale(i, local.basis.get_scale())
	# regression: the states saved 128 of the 256 slots, and the helper and spring bones above slot 127 (skirts, thighs,
	# ribbons) stood on their rest
	if not missing.is_empty():
		push_error("render_state: P%d's bones %s have slots beyond the state's %d (re-extract the state)" % [rig.ch, missing,
				raw.size() / 0x40])
		failures += 1
	return collapsed
