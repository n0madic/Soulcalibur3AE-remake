extends SceneTree
## Tests of remake/engine/stage_tex.gd (UV animation op 0x08 FUN_00108bc8, the texture flip-books and the env-mapped passes of
## VU1 program 3, stage-geometry.md 4 / 4.2 / 5).
##
##   godot --headless --path remake --script res://tests/test_stage_tex.gd
##
## Always: unit tests.  With SC3_TEX_STAGE=res://assets/stage_NNNN.glb: the glb's UV animations and flip-books bind to
## materials of the stage and move them.  With SC3_TEX_STATES=<tools/state_capture.py extract --a4-dir json files of stage
## 0102, comma-separated, absolute> and SC3_TEX_GLB=<that stage's glb, any path>: op 6's view test on each state's node worlds
## and picture camera keeps the sea's blocks the game drew and drops node 75's block of texture 12 (the ranking states,
## work/captures/states_0102/rank_*.p2s; stage-geometry.md 4.1).

const RenderState := preload("res://tests/render_state.gd")
const TOL := 1e-6
const DT := 1.0 / 60.0

var failures := 0


func _init() -> void:
	_main.call_deferred()                    # the culling test's camera needs the tree


func _main() -> void:
	_unit_tests()
	var glb := OS.get_environment("SC3_TEX_STAGE")
	if glb != "":
		_stage_test(glb)
	else:
		print("stage test skipped (set SC3_TEX_STAGE)")
	var states := OS.get_environment("SC3_TEX_STATES")
	if states != "" and OS.get_environment("SC3_TEX_GLB") != "":
		_state_test(OS.get_environment("SC3_TEX_GLB"), states.split(","))
	else:
		print("state test skipped (set SC3_TEX_STATES and SC3_TEX_GLB)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _unit_tests() -> void:
	# mode 0: the offset of this frame, then u += du dt, wrapped to the fractional part (sign kept, modff)
	var v := PackedFloat32Array([0.0, 0.0, -0.12, 0.1])
	var off := StageTex.uv_step(StageTex.UV_SCROLL, 0, v, DT)
	check(off == Vector2.ZERO, "scroll: first frame shows the file offset")
	check(absf(v[0] + 0.002) < TOL and absf(v[1] - 0.1 / 60.0) < TOL, "scroll steps %s" % v)
	v = PackedFloat32Array([0.999, -0.999, 0.12, -0.12])
	StageTex.uv_step(StageTex.UV_SCROLL, 0, v, DT)
	check(absf(v[0] - 0.001) < 1e-5 and absf(v[1] + 0.001) < 1e-5, "scroll wraps keeping the sign %s" % v)
	# mode 1: 8 columns, 32 frames at 30 / s: cell (t mod 8, t div 8), t wraps at 32
	v = PackedFloat32Array([15.0, 32.0, 30.0])
	off = StageTex.uv_step(StageTex.UV_SHEET, 8, v, DT)
	check(off == Vector2(7, 1) and absf(v[0] - 15.5) < TOL, "sheet cell %s, t %s" % [off, v[0]])
	v = PackedFloat32Array([31.8, 32.0, 30.0])
	off = StageTex.uv_step(StageTex.UV_SHEET, 8, v, DT)
	check(off == Vector2(7, 3) and absf(v[0] - 0.3) < 1e-5, "sheet wraps at n (%s)" % v[0])
	v = PackedFloat32Array([31.5, 32.0, 30.0])
	StageTex.uv_step(StageTex.UV_SHEET, 8, v, DT)
	check(v[0] == 0.0, "sheet: a wrapped t below 0.01 dt restarts at 0 (%s)" % v[0])
	# mode 2: offset (sin(phase) amp, v)
	v = PackedFloat32Array([0.25, 0.5, 0.01, 0.2, -0.002])
	off = StageTex.uv_step(StageTex.UV_WAVE, 0, v, DT)
	check(absf(off.x - 0.01) < TOL and off.y == 0.5, "wave offset %s" % off)
	check(absf(v[0] - (0.25 + 0.2 / 60.0)) < TOL and absf(v[1] - (0.5 - 0.002 / 60.0)) < TOL, "wave steps %s" % v)
	# a whole StageTex: UV offset = offset x scale on the named material; a flip-book shows frame (int) counter
	var mat := StandardMaterial3D.new()
	mat.resource_name = "stage_tex_03_uv0__add"
	var book_mat := StandardMaterial3D.new()
	book_mat.resource_name = "stage_tex_04"
	var atlas := Image.create(2, 6, false, Image.FORMAT_RGBA8)
	for i in 3:
		atlas.fill_rect(Rect2i(0, 2 * i, 2, 2), Color(i, 0, 0))
	var tex := StageTex.new({uv = [{material = mat.resource_name, mode = 0, cols = 0, values = [0.5, 0.25, 0.6, 0.0],
			scale = [2.0, 0.5]}], flipbooks = [{materials = [book_mat.resource_name], width = 2, height = 2, count = 3,
			rate = 30.0, frame = 1.5, atlas = Marshalls.raw_to_base64(atlas.save_png_to_buffer())}]})
	var root := Node3D.new()
	for m in [mat, book_mat]:
		var mesh := BoxMesh.new()
		mesh.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		root.add_child(mi)
	tex.bind(root)
	check(tex.uv[0].mats.size() == 1 and tex.books[0].mats.size() == 1, "materials bound by name")
	check(book_mat.albedo_texture == tex.books[0].frames[1], "flip-book shows its start frame")
	tex.step(DT)
	check(mat.uv1_offset.is_equal_approx(Vector3(1.0, 0.125, 0)), "uv1_offset = offset x scale (%s)" % mat.uv1_offset)
	check(absf(tex.uv[0].v[0] - 0.51) < TOL, "the op's floats step in place (%s)" % tex.uv[0].v)
	check(book_mat.albedo_texture == tex.books[0].frames[2], "frame 1.5 + 0.5 -> 2")
	tex.step(DT)
	tex.step(DT)
	check(book_mat.albedo_texture == tex.books[0].frames[0] and absf(tex.books[0].frame) < TOL, "2.5 + 0.5 wraps at count to 0")
	var px := (book_mat.albedo_texture as Texture2D).get_image().get_pixel(0, 0)
	check(px.r == 0.0, "frame 0 is the top of the atlas")
	root.free()
	_env_test()
	_cull_test()


## Op 8 steps only while its block is drawn: op 6's sphere test (FUN_001088e0 case 6) and the walker's skip of weight 0.
## Regression: every block stepped every frame, so a block that had been out of view came back at another phase than the game's.
func _cull_test() -> void:
	var th := Vector2(0.47097, 0.35323)      # the game's 4:3 view: FUN_001079d8's (640 / 1.1) / 2 and (448 / 1.0267) / 2 over 617.68
	var id := Transform3D.IDENTITY
	check(StageTex.sphere_in_view(Vector4(0, 0, 5, 0.1), id, id, th), "a sphere ahead is in view")
	check(not StageTex.sphere_in_view(Vector4(5, 0, 5, 0.1), id, id, th), "x / z 1 > 0.471: out by the left plane")
	check(StageTex.sphere_in_view(Vector4(5, 0, 5, 3.0), id, id, th), "a sphere across the left plane is in (-2.39 > -3)")
	check(not StageTex.sphere_in_view(Vector4(-5, 0, 5, 0.1), id, id, th), "out by the right plane")
	check(not StageTex.sphere_in_view(Vector4(0, 2.5, 5, 0.1), id, id, th), "y / z 0.5 > 0.353: out by the top plane")
	check(StageTex.sphere_in_view(Vector4(0, 1.5, 5, 0.1), id, id, th), "y / z 0.3: in")
	check(not StageTex.sphere_in_view(Vector4(0, 0, -1, 0.5), id, id, th), "behind the near plane 0.08 by more than r")
	check(StageTex.sphere_in_view(Vector4(0, 0, -1, 1.2), id, id, th), "across the near plane")
	var big := Transform3D(Basis.from_scale(Vector3(10, 2, 1)), Vector3.ZERO)
	check(not StageTex.sphere_in_view(Vector4(0.5, 0, 5, 0.2), big, id, th), "the node's world: centre (5, 0, 5), r' 2: out")
	check(StageTex.sphere_in_view(Vector4(0.5, 0, 5, 0.3), big, id, th), "r' = r x the largest axis scale (10): 3 reaches in")
	check(StageTex.engine_view(id) * Vector3(-3, 1, -5) == Vector3(3, 1, 5), "engine view axes: x left, y up, z forward")
	# a whole StageTex linked to a node 10 m ahead of the camera
	var anim := StageAnim.new({})
	anim.nodes = [{name = "node_0001", world = 0x100, weight = 0x104, section = 0, rest_inv = id, mesh = null, blended = false,
			skin = null}]
	anim.world[0x100] = Transform3D(Basis.IDENTITY, Vector3(0, 0, -10))
	anim.weights[0x104] = 1.0
	var tex := StageTex.new({uv = [{material = "stage_tex_05_uv0", mode = 0, cols = 0, values = [0.0, 0.0, 0.6, 0.0],
			scale = [1.0, 1.0], node = "node_0001", sphere = [0.0, 0.0, 0.0, 1.0]}]})
	tex.link(anim)
	check(tex.uv[0].index == 0, "the block finds its node by name")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = BoutCamera.fov_of(BoutCamera.PROJECTION)
	tex.step(DT, cam)
	check(absf(tex.uv[0].v[0] - 0.01) < TOL, "in view: the op steps (%s)" % tex.uv[0].v[0])
	anim.world[0x100] = Transform3D(Basis.IDENTITY, Vector3(0, 0, 10))
	tex.step(DT, cam)
	check(absf(tex.uv[0].v[0] - 0.01) < TOL, "behind the camera: op 6 jumps past the block (%s)" % tex.uv[0].v[0])
	anim.world[0x100] = Transform3D(Basis.IDENTITY, Vector3(30, 0, -10))
	tex.step(DT, cam)
	check(absf(tex.uv[0].v[0] - 0.01) < TOL, "beside the view: kept (%s)" % tex.uv[0].v[0])
	anim.world[0x100] = Transform3D(Basis.IDENTITY, Vector3(0, 0, -10))
	anim.weights[0x104] = 0.0
	tex.step(DT, cam)
	check(absf(tex.uv[0].v[0] - 0.01) < TOL, "weight 0: the walker skips the node (%s)" % tex.uv[0].v[0])
	anim.weights[0x104] = -1.0
	tex.step(DT, cam)
	check(absf(tex.uv[0].v[0] - 0.02) < TOL, "a negative weight draws in section 0: steps (%s)" % tex.uv[0].v[0])
	anim.weights[0x104] = 0.0
	tex.step(DT)
	check(absf(tex.uv[0].v[0] - 0.03) < TOL, "without a camera every block steps (%s)" % tex.uv[0].v[0])
	cam.free()


## An env pass's material is replaced by the env shader, with the base pass's texture as the destination-alpha source.
func _env_test() -> void:
	var env_mat := StandardMaterial3D.new()
	env_mat.resource_name = "stage_tex_09_env0__add"
	env_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	env_mat.albedo_texture = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var base_mat := StandardMaterial3D.new()
	base_mat.resource_name = "stage_tex_02"
	base_mat.albedo_texture = ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	var root := Node3D.new()
	var mis := []
	for m in [base_mat, env_mat]:
		var mesh := BoxMesh.new()
		mesh.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		root.add_child(mi)
		mis.append(mi)
	var tex := StageTex.new({env = [{material = env_mat.resource_name, scale = [2.0, 1.0], dest_alpha = true,
			base = base_mat.resource_name, base_env = false}]})
	tex.bind(root)
	var sm := (mis[1] as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	check(sm != null and sm.shader.code.contains("blend_add"), "the env pass draws with the additive env shader")
	if sm:
		check(sm.get_shader_parameter("env_tex") == env_mat.albedo_texture, "env texture")
		check(sm.get_shader_parameter("base_tex") == base_mat.albedo_texture, "destination alpha from the base pass's texture")
		check(sm.get_shader_parameter("dest_alpha") == StageTex.AD_BASE and sm.get_shader_parameter("scale") == Vector2(2, 1), "uniforms")
	check((mis[0] as MeshInstance3D).get_surface_override_material(0) == null, "the base pass keeps its material")
	check(sm != null and sm.shader.code.contains("cull_disabled"), "an env pass of the both-sided table draws both sides")
	# docs/05 3 "Shadows": the additive env passes are drawn before End, which darkens them on the opaque scene's mask;
	# regression: they were drawn after the shadow pass and never darkened
	check(sm != null and sm.shader.code.contains(ShadowPass.mask_glsl()) and sm.shader.code.contains(StageTex.ADD_SHADE),
			"an additive env pass adds 1 - A of its colour under the shadow mask")
	check(sm != null and sm.shader.code.contains("sdw_masked(SCREEN_UV"), "the additive env passes test the shadow mask")
	var opaque := StageTex.new({env = [{material = base_mat.resource_name, scale = [1.0, 1.0], dest_alpha = false, base = null,
			base_env = false}]})
	opaque.bind(root)
	var osm := (mis[0] as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	check(osm != null and not osm.shader.code.contains("sdw_"),
			"an opaque env pass is shaded by the pass with the opaque scene")
	root.free()
	# a fighter's env pass from the back-face culled table (sc3_env culled): drawn without its back faces
	var root2 := Node3D.new()
	var mi2 := MeshInstance3D.new()
	var mesh2 := BoxMesh.new()
	mesh2.material = env_mat
	mi2.mesh = mesh2
	root2.add_child(mi2)
	var tex2 := StageTex.new({env = [{material = env_mat.resource_name, scale = [1.0, 1.0], dest_alpha = false, base = null,
			base_env = false, add = true, culled = true}]})
	tex2.bind(root2)
	var sm2 := mi2.get_surface_override_material(0) as ShaderMaterial
	check(sm2 != null and sm2.shader.code.contains("cull_back") and not sm2.shader.code.contains("cull_disabled"),
			"a culled env pass is drawn without its back faces")
	# model.md 2.2 "The env pass's blend": a fighter pass blends by its own descriptor's ALPHA_1.  Regression: Night Terror's
	# 0x89 passes (Cd x As, As up to 1.98) were drawn as Cs x Ad + Cd and added near white over his armour.
	var mul_tex := StageTex.new({env = [{material = env_mat.resource_name, scale = [1.0, 1.0], dest_alpha = false, base = null,
			base_env = false, add = false, mul = true, plus_cs = true, alpha_scale = 255.0 / 128.0}]})
	mul_tex.bind(root2)
	var msm := mi2.get_surface_override_material(0) as ShaderMaterial
	check(msm != null and msm.shader.code.contains("blend_premul_alpha") and msm.shader.code.contains(StageTex.MUL_ALPHA)
			and not msm.shader.code.contains("blend_add"), "a Cd x As env pass draws with the premultiplied blend, ALPHA = 1 - As")
	if msm:
		check(msm.get_shader_parameter("alpha_scale") == 255.0 / 128.0 and msm.get_shader_parameter("plus_cs") == true,
				"the GS's alpha byte and the added Cs")
		check(msm.shader.code.contains(ShadowPass.mask_glsl()) and msm.shader.code.contains("sdw_masked(SCREEN_UV"),
				"a Cd x As env pass is drawn before End: under the shadow mask")
	check(mul_tex.env[0].blend == StageTex.ENV_MUL, "blend ENV_MUL")
	# --light=off: the frame holds linear values (no GammaFrame), so the pass turns its GS result into them on the frame it lies
	# on.  Regression: it added its gamma values as linear ones, a sheen several times too bright (Rock's skin grey blue).
	var held := []                                # the materials replaced: one freed while its surface still names it is an error
	for e: Dictionary in [{}, {add = true}, {mul = true, plus_cs = true}]:
		var entry := {material = env_mat.resource_name, scale = [1.0, 1.0], dest_alpha = false, base = null, base_env = false}
		env_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		for linear in [false, true]:
			StageTex.new({env = [entry.merged(e)]}, linear).bind(root2)
			held.append(mi2.get_surface_override_material(0))
			var code: String = held[-1].shader.code
			check(code.contains("to_linear(") == linear, "env pass %s linear %s: decodes its result" % [e, linear])
			check(code.contains("hint_screen_texture") == (linear and not e.is_empty()),
					"env pass %s linear %s: a blended one reads the frame, an opaque one stays opaque" % [e, linear])
	root2.free()


func _stage_test(glb: String) -> void:
	var stage := (load(glb) as PackedScene).instantiate()
	var root: Node = stage if stage.name == "stage" else stage.find_child("stage", true, false)
	var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_tex", {})
	var tex := StageTex.new(ex)
	tex.bind(root)
	var unbound := 0
	for e in tex.uv:
		unbound += int(e.mats.is_empty())
	for b in tex.books:
		unbound += int(b.mats.is_empty())
	check(unbound == 0, "%s: %d of %d animations without a material" % [glb, unbound, tex.uv.size() + tex.books.size()])
	var before := []
	for e in tex.uv:
		before.append(e.v.duplicate())
	for i in 37:                        # not a whole period: 16-cell sheets at 32 / s are back at cell 0 after 60 frames
		tex.step(DT)
	var moved := 0
	for i in tex.uv.size():
		moved += int(tex.uv[i].v != before[i])
	check(moved == tex.uv.size(), "%s: %d of %d UV animations move" % [glb, moved, tex.uv.size()])
	print("%s: %d UV animations, %d flip-books" % [glb, tex.uv.size(), tex.books.size()])
	stage.free()


## The root extras of a glb read from its JSON chunk (no import needed).
static func _glb_extras(path: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 20 or b.slice(0, 4).get_string_from_ascii() != "glTF":
		return {}
	var j: Variant = JSON.parse_string(b.slice(20, 20 + b.decode_u32(12)).get_string_from_utf8())
	for n in (j as Dictionary).get("nodes", []):
		if (n as Dictionary).get("extras", {}).has("sc3_stage_tex"):
			return n.extras
	return {}


const SEA := ["node_0072", "node_0073", "node_0074", "node_0075"]


func _state_test(glb: String, paths: PackedStringArray) -> void:
	var ex := _glb_extras(glb)
	check(not ex.is_empty(), "%s: no stage extras" % glb)
	if ex.is_empty():
		return
	for path in paths:
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary or (data as Dictionary).get("stage_nodes") == null:
			check(false, "%s: no stage_nodes (extract with --a4-dir, an absolute path)" % path)
			continue
		var anim := StageAnim.new(ex.get("sc3_stage_anim", {}))
		RenderState.state_stage(anim, data.stage_nodes)
		var tex := StageTex.new(ex.get("sc3_stage_tex", {}))
		tex.link(anim)
		var proj := Marshalls.base64_to_raw(data.proj)          # x' = -fx x + 2048 z, y' = -fy y + 2048 z
		var th := Vector2(320.0 / -proj.decode_float(0), 224.0 / -proj.decode_float(20))
		var view := StageAnim.engine_matrix(Array(Marshalls.base64_to_raw(data.picture_view).to_float32_array()))
		var n := 0
		for e in tex.uv:
			if not e.node in SEA:
				continue
			n += 1
			var drawn: bool = e.index >= 0 and anim.node_drawn(e.index) and StageTex.sphere_in_view(e.sphere,
					anim.node_world(e.index), view, th)
			var want: bool = e.node != "node_0073" and not (e.node == "node_0075" and str(e.material).begins_with("stage_tex_12_"))
			check(drawn == want, "%s: %s %s drawn %s, the game %s" % [path.get_file(), e.node, e.material, drawn, want])
		check(n == 10, "%s: the sea's 10 UV blocks (%d)" % [path.get_file(), n])
		print("%s: the sea's UV blocks in view as the game drew them" % path.get_file())
