extends SceneTree
## StageMips (remake/engine/stage_mips.gd): the GS's LOD from the view depth and TEX1, the game's levels in the texture's mip
## chain, Godot's own material read at the GS's level (--light=off, `godot`), and on a real stage glb (with `make import`'s
## assets) every descriptor of extras.sc3_stage_tex.mips applied.

var failed := 0


func _init() -> void:
	_lod()
	_chain()
	_apply()
	_shared_ops()
	_godot()
	_real()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


func _lod() -> void:
	# the commonest TEX1 0xfe700000124 with MXL 2: K -1.5625, LINEAR_MIPMAP_NEAREST (rounded), L 0
	var m := StageMips.params({k = -1.5625, lcm = 0, mmin = 4, l = 0}, 2)
	check(m == Vector4(-1.5625, 2, 1, 1), "params %s" % m)
	# w 1: -1.56 -> 0 (the base level, magnified); w 4: 0.44 -> 0; w 6: log2 6 - 1.5625 = 1.02 -> 1; w 2^2.0625 rounds up to 1;
	# w 100: 5.08 -> MXL 2
	var got := []
	for w in [1.0, 4.0, 6.0, pow(2.0, 2.0625), 100.0, 0.0]:
		got.append(StageMips.lod(w, m))
	check(got == [0.0, 0.0, 1.0, 1.0, 2.0, 0.0], "rounded levels %s" % [got])
	# LINEAR_MIPMAP_LINEAR (MMIN 5): the LOD itself, between two levels
	var lin := StageMips.params({k = -1.5625, lcm = 0, mmin = 5, l = 0}, 2)
	check(lin.z == 0.0 and absf(StageMips.lod(6.0, lin) - (log(6.0) / log(2.0) - 1.5625)) < 1e-6, "blended level")
	# L 1: log2(w) x 2 + K; LCM 1: K alone
	var l1 := StageMips.params({k = -2.0, lcm = 0, mmin = 4, l = 1}, 3)
	check(l1.w == 2.0 and StageMips.lod(2.0, l1) == 0.0 and StageMips.lod(4.0, l1) == 2.0, "L 1 doubles log2(w)")
	var fixed := StageMips.params({k = 1.25, lcm = 1, mmin = 4, l = 0}, 2)
	check(fixed.w == 0.0 and StageMips.lod(1000.0, fixed) == 1.0 and StageMips.lod(0.5, fixed) == 1.0, "LCM 1: K at every depth")
	check(StageMips.lod(1e6, StageMips.NONE) == 0.0, "NONE: the base level")
	check(StageMips.of(null) == StageMips.NONE and StageMips.of(StandardMaterial3D.new()) == StageMips.NONE, "no meta: NONE")


func _image(w: int, h: int, c: Color) -> Image:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return img


func _chain() -> void:
	# an 8 x 4 red base, the game's 4 x 2 green and 2 x 1 blue levels: levels 1 and 2 are the game's, 3 (1 x 1) Godot's
	var tex := StageMips.chain(_image(8, 4, Color.RED), [_image(4, 2, Color.GREEN), _image(2, 1, Color.BLUE)])
	check(tex != null, "chain built")
	if tex == null:
		return
	var img := tex.get_image()
	check(img.has_mipmaps() and img.get_mipmap_count() == 3, "a full chain (%d levels past the base)" % img.get_mipmap_count())
	var px := func(level: int) -> Color:
		var off := img.get_mipmap_offset(level)
		var d := img.get_data()
		return Color8(d[off], d[off + 1], d[off + 2], d[off + 3])
	check(px.call(0) == Color.RED and px.call(1) == Color.GREEN and px.call(2) == Color.BLUE, "levels %s %s %s" % [px.call(0), px.call(1), px.call(2)])
	check(StageMips.chain(_image(8, 4, Color.RED), [_image(4, 4, Color.GREEN)]) == null, "a level of the wrong size is refused")
	# regression: a VRAM-compressed base (a texture the editor's Detect 3D re-imported, tools/import_pins.py) went through
	# five engine errors to a texture without the game's levels, which the material then took with the levels' meta
	var packed := _image(8, 4, Color.RED)
	if packed.compress(Image.COMPRESS_S3TC) == OK and packed.is_compressed():   # the editor binary's compressor
		check(StageMips.chain(packed, [_image(4, 2, Color.GREEN), _image(2, 1, Color.BLUE)]) == null, "a compressed base is refused")
	else:
		print("  no S3TC compressor here: the compressed base's case is not run")


func _apply() -> void:
	var png := Marshalls.raw_to_base64(_image(2, 2, Color.GREEN).save_png_to_buffer())
	var mips := StageMips.new([{materials = ["stage_tex_05", "stage_tex_05_uv0"], k = -1.5625, lcm = 0, mmin = 4, l = 0, levels = [png]},
			{materials = ["stage_tex_09"], k = 0.0, lcm = 0, mmin = 4, l = 0, levels = [png]}])
	check(mips.entries.size() == 2, "entries")
	var a := StandardMaterial3D.new()
	var b := StandardMaterial3D.new()
	var base := ImageTexture.create_from_image(_image(4, 4, Color.RED))
	a.albedo_texture = base
	b.albedo_texture = base
	var other := StandardMaterial3D.new()
	other.albedo_texture = base
	check(mips.apply({"stage_tex_05": [a], "stage_tex_05_uv0": [b], "stage_tex_07": [other]}) == 1, "one descriptor applied (09 absent)")
	check(a.albedo_texture == b.albedo_texture and a.albedo_texture != base, "its materials share the chain")
	check(StageMips.of(a) == Vector4(-1.5625, 1, 1, 1) and StageMips.of(b) == StageMips.of(a), "their TEX1 fields (MXL 1)")
	check(other.albedo_texture == base and StageMips.of(other) == StageMips.NONE, "another material is left alone")


## Regression: a mip-mapped fighter descriptor drawn with several lighting constants or sections (its `_l<n>` copies) carried its
## levels in every copy's op and each built its own chain.  The first op holds the entry, the others the owner's name
## (tools/sc3_gltf.py light_keys): `entry` resolves it and `apply_ops` gives all of them one texture.
func _shared_ops() -> void:
	var png := Marshalls.raw_to_base64(_image(2, 2, Color.GREEN).save_png_to_buffer())
	var e := {k = -1.5625, lcm = 0, mmin = 4, l = 0, levels = [png]}
	var ops := {"body_tex_2b10": {program = 1, section = 0, mip = e}, "body_tex_2b10_l1": {program = 6, section = 1, mip = "body_tex_2b10"},
			"body_tex_2b20": {program = 1, section = 0}, "body_tex_2b30": {program = 1, section = 0, mip = "missing"}}
	check(StageMips.entry(ops, "body_tex_2b10") == e and StageMips.entry(ops, "body_tex_2b10_l1") == e, "a copy's name resolves to the entry")
	check(StageMips.entry(ops, "body_tex_2b20").is_empty() and StageMips.entry(ops, "body_tex_2b30").is_empty()
			and StageMips.entry(ops, "absent").is_empty(), "no entry: none, a dangling name, an absent op")
	var root := Node3D.new()
	var base := ImageTexture.create_from_image(_image(4, 4, Color.RED))
	var mats := {}
	for name in ["body_tex_2b10_l1", "body_tex_2b10", "body_tex_2b20", "body_tex_2b30"]:   # a copy before its owner
		var mat := StandardMaterial3D.new()
		mat.resource_name = name
		mat.albedo_texture = base
		mats[name] = mat
		var am := ArrayMesh.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		root.add_child(mi)
	check(StageMips.apply_ops(root, ops) == 2, "the owner and its copy take the levels")
	var a: BaseMaterial3D = mats["body_tex_2b10"]
	var b: BaseMaterial3D = mats["body_tex_2b10_l1"]
	check(a.albedo_texture != base and a.albedo_texture == b.albedo_texture, "they share one chain")
	check(StageMips.of(a) == Vector4(-1.5625, 1, 1, 1) and StageMips.of(b) == StageMips.of(a), "and the TEX1 fields")
	check(mats["body_tex_2b20"].albedo_texture == base and mats["body_tex_2b30"].albedo_texture == base, "the others keep their texture")
	root.free()


## Godot's own material at the GS's level (the viewer's --light=off): StageMips.godot draws a BaseMaterial3D as Godot does, in
## its modes and parameters, its texture read at gs_lod of the levels it is given; one shader per modes.  Regression: under
## --light=off the mip-mapped stage and fighter materials read the level Godot picks from the screen derivatives; and ALPHA,
## written over, lost its start 1 - the instance's transparency (StageAnim's node fades: 0310's lava falls brighter).
func _godot() -> void:
	var tex := ImageTexture.create_from_image(_image(4, 4, Color.RED))
	var mip := Vector4(-1.5625, 2, 1, 1)
	var a := StandardMaterial3D.new()            # a stage's additive layer: unshaded, sRGB vertex colours, depth pre-pass
	a.albedo_texture = tex
	a.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	a.vertex_color_use_as_albedo = true
	a.vertex_color_is_srgb = true
	a.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	a.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	a.cull_mode = BaseMaterial3D.CULL_DISABLED
	a.texture_repeat = false
	a.uv1_scale = Vector3(2, 3, 1)
	a.uv1_offset = Vector3(0.5, 0.25, 0)
	a.render_priority = 3
	a.albedo_color = Color(1, 0.5, 0.25, 0.75)
	var sa := StageMips.godot(a, mip)
	var code := sa.shader.code
	var modes := code.get_slice("\n", 2)
	for m in ["cull_disabled", "blend_add", "depth_draw_opaque", "unshaded", "depth_prepass_alpha", "diffuse_burley",
			"specular_schlick_ggx"]:
		check(m in modes, "modes hold %s: %s" % [m, modes])
	check("repeat_disable" in code and "textureLod(tex, UV, gs_lod(-VERTEX.z, mip))" in code and StageMips.GLSL in code,
			"its texture clamped as the material's, read at the GS's LOD")
	check("ALPHA *= albedo.a * t.a;" in code and "ALPHA = " not in code, "its alpha times ALPHA's start (the instance's fade)")
	for t in StageMips.GODOT_ALPHA:
		check((StageMips.GODOT_ALPHA[t] as String).begins_with("\tALPHA *= "), "transparency %d: ALPHA times its start" % t)
	check(sa.render_priority == 3 and sa.get_shader_parameter("tex") == tex and sa.get_shader_parameter("mip") == mip
			and sa.get_shader_parameter("uv_scale") == Vector2(2, 3) and sa.get_shader_parameter("uv_offset") == Vector2(0.5, 0.25)
			and sa.get_shader_parameter("vertex_colour") == true and sa.get_shader_parameter("srgb_colour") == true
			and sa.get_shader_parameter("albedo") == Color(1, 0.5, 0.25, 0.75), "its parameters")
	var b := StandardMaterial3D.new()            # a fighter's lit draw: per pixel, back faces culled, alpha-tested
	b.albedo_texture = tex
	b.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	b.alpha_scissor_threshold = 0.25
	b.cull_mode = BaseMaterial3D.CULL_BACK
	b.roughness = 0.75
	b.metallic = 0.125
	b.metallic_specular = 0.375
	var sb := StageMips.godot(b, mip)
	var bmodes := sb.shader.code.get_slice("\n", 2)
	check("unshaded" not in bmodes and "cull_back" in bmodes and "blend_mix" in bmodes and "repeat_enable" in sb.shader.code,
			"lit by Godot, back faces culled: %s" % bmodes)
	check("ALPHA_SCISSOR_THRESHOLD = cutoff;" in sb.shader.code and is_equal_approx(sb.get_shader_parameter("cutoff"), 0.25),
			"alpha scissor at the material's threshold")
	check(is_equal_approx(sb.get_shader_parameter("roughness"), 0.75) and is_equal_approx(sb.get_shader_parameter("metallic"), 0.125)
			and is_equal_approx(sb.get_shader_parameter("specular"), 0.375), "its roughness, metallic and specular")
	check(StageMips.ALPHA_TEST not in sa.shader.code and StageMips.ALPHA_TEST not in sb.shader.code, "a blend without a test, a scissor: no line")
	var st := StageMips.godot(a, StageMips.NONE, 3.0 / 128.0)      # a blend's alpha test: glTF and BaseMaterial3D hold none
	check(st.shader != sa.shader and st.shader.code.contains("\tALPHA *= albedo.a * t.a;" + StageMips.ALPHA_TEST)
			and st.get_shader_parameter("cutoff") == 3.0 / 128.0 and st.shader.code.get_slice("\n", 2) == modes,
			"a tested blend drops its fragments below the cutoff, in its own modes")
	# regression: the test is on As = At x Av, but Godot's importer leaves vertex_color_use_as_albedo off for a material that is
	# only ever its meshes' first primitive, so the copy tested, and blended, the texel's alpha alone
	var bare := StandardMaterial3D.new()
	bare.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	check(StageMips.godot(bare, StageMips.NONE, 3.0 / 128.0).get_shader_parameter("vertex_colour") == true
			and StageMips.godot(bare, StageMips.NONE).get_shader_parameter("vertex_colour") == false, "a tested blend reads the vertex alphas")
	var c := StandardMaterial3D.new()            # opaque: no alpha written (ALPHA keeps its start, as Godot's material)
	c.albedo_texture = tex
	var sc := StageMips.godot(c, mip)
	check("ALPHA" not in sc.shader.code.get_slice("void fragment()", 1), "opaque: no alpha written")
	var d := StandardMaterial3D.new()
	d.albedo_texture = ImageTexture.create_from_image(_image(2, 2, Color.BLUE))
	check(StageMips.godot(d, StageMips.NONE).shader == sc.shader, "one shader per modes")
	check(not StageMips.levelled(c) and not StageMips.levelled(null), "no levels: not levelled")
	c.set_meta(StageMips.META, mip)
	check(StageMips.levelled(c), "MXL 2: levelled")


func _real() -> void:
	var path := "res://assets/stage_0000.glb"
	if not ResourceLoader.exists(path):
		print("SKIP: no %s" % path)
		return
	var scene := (load(path) as PackedScene).instantiate()
	var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
	var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_tex", {})
	var listed: Array = ex.get("mips", [])
	check(not listed.is_empty(), "stage_0000.glb lists its mip-mapped descriptors (re-export the stage)")
	var tex := StageTex.new(ex)
	tex.bind(root)
	check(tex.mips.entries.size() == listed.size(), "every listed descriptor loads (%d of %d)" % [tex.mips.entries.size(), listed.size()])
	var applied := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var m := (mi as MeshInstance3D).mesh.surface_get_material(s) as BaseMaterial3D
			if m and m.has_meta(StageMips.META):
				applied += 1
				var e: Dictionary = tex.mips.entries.filter(func(x: Dictionary) -> bool: return x.materials.has(m.resource_name))[0]
				var img := m.albedo_texture.get_image()
				var lv := e.levels[0] as Image
				var off := img.get_mipmap_offset(1)
				check(img.get_data().slice(off, off + lv.get_data().size()) == lv.get_data(), "%s: level 1 is the game's" % m.resource_name)
	check(applied > 0, "stage_0000.glb: mip-mapped materials (%d surfaces)" % applied)
	scene.free()
