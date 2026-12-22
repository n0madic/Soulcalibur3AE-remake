extends SceneTree
## The screen filters of node record kind 6 (docs/formats/stage-geometry.md 3.1): StageGlow (remake/engine/stage_glow.gd, the
## soft glow's packet FUN_00171aa8: its vertex colour, blends and alpha test; its passes on the GPU against the packet's model:
## tests/render_glow.gd + tools/test_glow_capture.py; the mask of the glows whose AREF is not 0, `mark`, of the env passes,
## `mark_env`, and with a low AREF of the fighters, `mark_model`) and StageHaze (the distortion grid; with SC3_HAZE_GRID=<absolute
## paths of tools/glow_capture.py grid captures, comma-separated> its step against the game's grid read by read).
## Regression: the glow was Godot's environment glow (one blur level, the colour as a glow map, no alpha test), not the packet;
## the glows of AREF above 0x80 copied nothing (0428's spots on the floor: tools/test_glow_capture.py's pairs); the env
## passes never marked (Talim's chest on 0606, the title's shards on 0778); and the alpha passes were next passes of their
## materials, which Godot sorts in any order within one instance (0428: two writes on one pixel with no clear between).

var failed := 0


func _init() -> void:
	_tint()
	_blend()
	_records()
	_mask()
	_mask_env()
	_mask_model()
	_haze()
	_haze_grid()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


## FUN_0011b098 packed by FUN_0011aa20 x 128 (truncated, at most 255): pass 5's vertex colour bytes.
func _tint() -> void:
	check(StageGlow.tint_bytes(0.0, 0.0, 1.0) == PackedInt32Array([128, 128, 128, 128]), "saturation 0: white, 0x80")
	check(StageGlow.tint_bytes(0.6, 0.6, 1.0) == PackedInt32Array([128, 97, 51, 128]), "0014: hue 0.6 sixths, s 0.6 -> (1, 0.76, 0.4)")
	check(StageGlow.tint_bytes(4.0, 1.0, 1.0) == PackedInt32Array([0, 0, 128, 128]), "hue 4: blue")
	check(StageGlow.tint_bytes(5.0, 0.54, 1.93) == PackedInt32Array([247, 113, 247, 128]), "0216: value 1.93 below the clamp")
	check(StageGlow.tint_bytes(0.0, 0.0, 3.0) == PackedInt32Array([255, 255, 255, 128]), "clamped at 255")
	check(StageGlow.tint_bytes(6.5, 1.0, 1.0) == StageGlow.tint_bytes(0.5, 1.0, 1.0), "a hue past 5 wraps")


## ALPHA_2 of pass 5: ((A - B) x FIX >> 7) + D, clamped to 0 .. 255 (the >> floors).
func _blend() -> void:
	check(StageGlow.blend(200, 100, StageGlow.MODE_MIX, 64) == 150, "0x44: (Cs - Cd) FIX + Cd")
	check(StageGlow.blend(100, 200, StageGlow.MODE_MIX, 3) == 197, "0x44 below: (-100 x 3) >> 7 = -3 (floor)")
	check(StageGlow.blend(200, 100, StageGlow.MODE_ADD, 64) == 200, "0x48: Cs FIX + Cd")
	check(StageGlow.blend(200, 250, StageGlow.MODE_ADD, 128) == 255, "0x48: clamped at 255")
	check(StageGlow.blend(200, 100, StageGlow.MODE_SUB, 64) == 0, "0x42: Cd - Cs FIX, clamped at 0")
	check(StageGlow.blend(77, 100, 10, 64) == 77, "another ALPHA (10): Cs")


## The records (extras.sc3_stage_filter): the first type-1 record makes the glow; its alpha test against the port's scene alpha.
func _records() -> void:
	var g := StageGlow.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0, 0]},
			{"type": 1, "cfg": [60, 0, 72, 2], "params": [0.6, 0.6, 1.0]}])
	check(g != null and g.fix == 60 and g.aref == 0 and g.mode == StageGlow.MODE_ADD and g.passes == 2 and g.copies(),
			"0014: FIX 60, AREF 0, additive, 2 passes, the whole frame copied")
	check(g.effect_callback_type == CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, "after the transparent objects")
	check(StageGlow.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04]}]) == null, "a haze is no glow")
	var m := StageGlow.from_filters([{"type": 1, "cfg": [128, 250, 72, 2], "params": [0.0, 0.0, 1.0]}])
	check(not m.copies() and StageGlow.from_filters([{"type": 1, "cfg": [30, 40, 72, 2], "params": [0.0, 0.0, 1.0]}]).copies(),
			"AREF 250 above the scene's 0x80: nothing copied; 40 below: the whole frame")


func _grey_png(w: int, h: int, v: Array) -> String:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for i in v.size():
		img.set_pixel(i % w, i / w, Color8(v[i], v[i], v[i], 255))
	return Marshalls.raw_to_base64(img.save_png_to_buffer())


func _surface(root: Node, mat_name: String, override: Material = null) -> StandardMaterial3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.uv1_scale = Vector3(2, 1, 1)
	q.material = m
	mi.mesh = q
	if override:
		mi.set_surface_override_material(0, override)
	root.add_child(mi)
	return m


## extras.sc3_glow_mask: each named material's drawn material (the override, else its own) gets the clear and the write pass,
## each drawn by an instance of its own after the surface's mesh node (its other surfaces hidden, sorted right after the node
## in surface order, following the node's mesh, fade and offset: `sync`); they take the source's UV transform and alpha test
## and follow its offset, the write tests the shadow mask (End comes after it); a writer below AREF clears but does not make
## the glow copy.
func _mask() -> void:
	var t := {"materials": ["stage_tex_37", "stage_tex_37_uv1"], "above": -1, "max": 0xff, "alpha": _grey_png(4, 4, [0x80,
			0xfa, 0xff, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff]), "levels": [_grey_png(2, 2, [0xfb, 0, 0, 0x11])]}
	var below := {"materials": ["stage_tex_05"], "above": 2, "max": 0x40, "alpha": _grey_png(1, 1, [0x40]), "levels": []}
	var tex := StageGlow.mask_texture(t)
	check(tex != null and tex.get_image().has_mipmaps(), "the mask's texture with its levels")
	var img := tex.get_image()
	var at := img.get_mipmap_offset(1)
	var data := img.get_data()
	check(data[at] == 0xfb and data[at + 12] == 0x11 and data[1 * 4] == 0xfa, "level 1 is the GS's (0xfb, .., 0x11), the base the raw alpha")
	check(StageGlow.mask_texture({"materials": [], "alpha": t.alpha, "levels": [_grey_png(3, 3, [0, 0, 0, 0, 0, 0, 0, 0, 0])]}) == null,
			"a level of the wrong size: no texture")
	var root := Node3D.new()
	var own := _surface(root, "stage_tex_37")
	var shade := ShaderMaterial.new()
	var before := ShaderMaterial.new()
	shade.next_pass = before
	var src := _surface(root, "stage_tex_37_uv1", shade)
	var other := _surface(root, "stage_tex_00")
	var low := _surface(root, "stage_tex_05")
	var g := StageGlow.from_filters([{"type": 1, "cfg": [128, 250, 72, 2], "params": [0.0, 0.0, 1.0]}])
	check(not g.copies(), "AREF 250 without a mask: nothing copied")
	check(StageGlow.from_filters([{"type": 1, "cfg": [128, 222, 72, 2], "params": [0.0, 0.0, 1.0]}]).mark(root,
			{"aref": 250, "textures": [t]}) == 0, "a mask of another AREF is not this glow's")
	var lone := StageGlow.from_filters([{"type": 1, "cfg": [128, 250, 72, 2], "params": [0.0, 0.0, 1.0]}])
	var empty := Node3D.new()
	check(lone.mark(empty, {"aref": 250, "textures": [below]}) == 0 and not lone.copies(), "a writer below AREF: no copy")
	empty.free()
	var own_mi := root.get_child(0) as MeshInstance3D
	var src_mi := root.get_child(1) as MeshInstance3D
	var low_mi := root.get_child(3) as MeshInstance3D
	var two := MeshInstance3D.new()                      # a node of two surfaces: the second one writes
	var am := ArrayMesh.new()
	for n in ["stage_tex_00", "stage_tex_37"]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m := StandardMaterial3D.new()
		m.resource_name = n
		m.render_priority = Material.RENDER_PRIORITY_MIN     # an opaque material's place (StageShade.opaque_ranks)
		am.surface_set_material(am.get_surface_count() - 1, m)
	two.mesh = am
	two.sorting_offset = 3.0e4                           # the stage's fourth node (BoutViewer.order_stage_nodes)
	two.transparency = 0.25
	root.add_child(two)
	check(g.mark(root, {"aref": 250, "textures": [t, below]}) == 4 and g.copies(), "the four drawn materials; the glow copies")
	var kids := func(mi: Node) -> Array:
		return mi.get_children().filter(func(c: Node) -> bool: return c.has_meta(StageGlow.PASS_META))
	var pass_of := func(mi: Node, k: int) -> ShaderMaterial:
		return (kids.call(mi)[k] as MeshInstance3D).material_override as ShaderMaterial
	check(kids.call(own_mi).size() == 2 and kids.call(src_mi).size() == 2 and kids.call(low_mi).size() == 2
			and kids.call(root.get_child(2)).is_empty() and kids.call(two).size() == 2, "two pass instances a written surface")
	var c1: ShaderMaterial = pass_of.call(own_mi, 0)
	var p1: ShaderMaterial = pass_of.call(own_mi, 1)
	var c2: ShaderMaterial = pass_of.call(src_mi, 0)
	var p2: ShaderMaterial = pass_of.call(src_mi, 1)
	check(c1 != null and p1 != null and shade.next_pass == before and before.next_pass == null and own.next_pass == null,
			"the passes are no next passes (the drawn materials untouched)")
	check(c1.shader.code.contains("blend_mul") and not c1.shader.code.contains("sdw_masked") and c1.shader.code.contains("ALPHA = 0.0000610352")
			and p1.shader.code.contains("blend_add") and p1.shader.code.contains("sdw_masked") and p1.shader.code.contains("sqrt(4096.0 + 16.0 * (sdw_masked")
			and p1.shader.code.contains("? floor(sdw_alpha * 128.0 + 0.5) : as_"),
			"the clear (x 1/16384) then the write (+ 4096 + 16 As, the End sprite's A in the shadows)")
	# an additive layer that writes no alpha in the game adds up to 1 to the mark in Godot: the fp16 alpha keeps the mark.
	# Regression: MARK 256 + As, 0792's clouds (As 128) under its additive layers read 129, its AREF, and glowed
	var fp16 := Image.create(256, 1, false, Image.FORMAT_RGBAH)
	for as_ in 256:
		fp16.set_pixel(as_, 0, Color(0, 0, 0, StageGlow.MARK + StageGlow.MARK_STEP * as_ + 1.0))
	check(range(256).all(func(as_: int) -> bool:
			return fp16.get_pixel(as_, 0).a == StageGlow.MARK + StageGlow.MARK_STEP * as_), "an additive layer leaves the mark")
	check(p1.get_shader_parameter("own_alpha") != true and p1.shader.code.contains("(int(t.a * 255.0 + 0.5) + own_shift) >> own_shift"),
			"the export's mask (R), not the drawn texture's alpha")
	check(float(p1.get_shader_parameter("above")) == -1.0 and p1.get_shader_parameter("uv_scale") == Vector3(2, 1, 1)
			and c1.get_shader_parameter("uv_scale") == Vector3(2, 1, 1), "the alpha test, the UV scale on both")
	var cl: ShaderMaterial = pass_of.call(low_mi, 0)
	var pl: ShaderMaterial = pass_of.call(low_mi, 1)
	check(float(pl.get_shader_parameter("above")) == 2.0 and float(cl.get_shader_parameter("above")) == 2.0, "0x5002d: where As > 2 alone")
	var tw: Array = kids.call(two)
	var t0 := tw[0] as MeshInstance3D
	var t1 := tw[1] as MeshInstance3D
	var w1 := t1.material_override as ShaderMaterial
	var idx: PackedInt32Array = t0.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] if t0.mesh else PackedInt32Array()
	check(int(t0.get_meta(StageGlow.PASS_META)) == 3 and int(t1.get_meta(StageGlow.PASS_META)) == 4 and t0.mesh == t1.mesh
			and t0.mesh.get_surface_count() == 1 and t0.custom_aabb == am.get_aabb()
			and (t0.material_override as ShaderMaterial).shader.code.contains("blend_mul") and w1.shader.code.contains("blend_add"),
			"the second surface's passes: steps 3 and 4, that surface alone, the node's box (its centre to sort by)")
	var big := ArrayMesh.new()                           # a triangle list: the GS's last triangle first
	var barr := []
	barr.resize(Mesh.ARRAY_MAX)
	barr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.ZERO, Vector3.UP, Vector3.LEFT])
	barr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 3, 4, 5])
	big.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, barr)
	check(StageGlow._reversed(big, 0) == PackedInt32Array([3, 4, 5, 0, 1, 2]) and idx.size() == 3, "the triangles in reverse order")
	check((t0.material_override as ShaderMaterial).shader.code.contains("stencil_mode write, compare_always, 0;")
			and w1.shader.code.contains("stencil_mode read, write, compare_not_equal, 2;"),
			"the clear sets the stencil to 0, the write writes where it is not 2 and sets it: the first triangle that passes")
	check((t0.material_override as ShaderMaterial).render_priority == 0 and w1.render_priority == 0,
			"the passes sort among the stage's blended layers, whatever the opaque material's own priority")
	var late := StandardMaterial3D.new()
	late.render_priority = -1                           # a section-0 pass among FighterLight's stencil passes
	var lp := g._alpha_pair(late, StageGlow.mask_texture(t), Vector4(0, 0, 1, 1), -1.0, true)
	check(not lp[0].shader.code.contains("stencil_mode") and not lp[1].shader.code.contains("stencil_mode")
			and lp[1].render_priority == -1, "below priority 0: no stencil (FighterLight's marks stay)")
	var after_end := g._alpha_pair(late, StageGlow.mask_texture(t), Vector4(0, 0, 1, 1), -1.0, false)
	check(lp[1].shader.code.contains("sdw_masked(SCREEN_UV") and not after_end[1].shader.code.contains("sdw_")
			and after_end[1].shader.code.contains("ALPHA = sqrt(4096.0 + 16.0 * as_);") and after_end[0].shader == lp[0].shader,
			"a write after the shadows' End holds no mask (the mask's globals reach every shader that holds it); one clear")
	check(t0.sorting_offset == 3.0e4 + 3.0 and t1.sorting_offset == 3.0e4 + 4.0 and t0.transparency == 0.25
			and t0.sorting_use_aabb_center and t0.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"right after the stage node in surface order, before the next node; its fade, no shadow")
	check(DrawLayers.source_of(t0) == two, "a pass instance stands for its mesh node")
	var masked := func(sm: ShaderMaterial) -> bool: return sm.shader.code.contains("sdw_masked(SCREEN_UV")
	check([p1, p2, pl, w1].all(masked) and not [c1, c2, cl].any(masked)
			and g.marks.all(func(m: Dictionary) -> bool: return masked.call(m.mask)),
			"the stage's write passes test the shadow mask (End comes after them), the clears do not")
	src.uv1_offset = Vector3(0.25, 0.5, 0)
	two.transparency = 0.5
	two.sorting_offset = 5.0e6                           # far down the draw list: the step in 64 ulps of the offset
	var before_mesh := t0.mesh
	var am2 := am.duplicate() as ArrayMesh
	two.mesh = am2                                       # another mesh (StageAnim.rest: the imported one back)
	g.sync()
	check(p2.get_shader_parameter("uv_offset") == Vector3(0.25, 0.5, 0) and c2.get_shader_parameter("uv_offset") == Vector3(0.25, 0.5, 0)
			and p1.get_shader_parameter("uv_offset") == Vector3.ZERO, "the source's UV offset (StageTex op 8) followed")
	var unit := 5.0e6 * StageGlow.PASS_STEP_ULPS
	var after := t0.mesh
	g.sync()
	var kept := t0.mesh == after
	am2.set_meta(StageAnim.SKINNED_MESH, true)           # a skinned node's, rebuilt every frame in place
	g.sync()
	check(after != before_mesh and kept and t0.mesh != after and t1.mesh == t0.mesh,
			"the surface copied again for another mesh, kept while it stays, every frame for a skinned node's")
	check(t0.transparency == 0.5 and is_equal_approx(t0.sorting_offset, 5.0e6 + 3.0 * unit)
			and t1.sorting_offset > t0.sorting_offset and unit > 32.0 and 4.0 * unit < 1.0e4,
			"the node's new mesh, fade and offset followed; the steps stay resolvable and below the next node")
	var layer := MeshInstance3D.new()                    # a fighter's layer (DrawLayers: sorted by its origin, STEP apart)
	layer.mesh = QuadMesh.new()
	layer.sorting_use_aabb_center = false
	layer.sorting_offset = 2.0 * DrawLayers.STEP
	root.add_child(layer)
	g._instance(layer, 0, [c1, p1])
	var lk: Array = kids.call(layer)
	check(lk.size() == 2 and is_equal_approx((lk[1] as MeshInstance3D).sorting_offset, 2.0 * DrawLayers.STEP + 2.0 * StageGlow.PASS_STEP)
			and 2.0 * StageGlow.PASS_STEP < DrawLayers.STEP and not (lk[0] as MeshInstance3D).sorting_use_aabb_center,
			"after a fighter's layer: PASS_STEP apart, below the next layer")
	root.free()
	g.sync()
	check(g.pass_nodes.is_empty(), "the freed nodes' passes dropped")


## StageGlow.mark_env: the env passes (StageTex `env`) whose texture reaches AREF (`glow`, tools/sc3_gltf.py env_glow) get the
## alpha passes on their surfaces (instances after the pass's mesh node), at its sphere-map UV (StageTex.ENV_UV_GLSL) with its
## scale and culling; a pass of sections 0 / 1 is drawn before the shadows' End, one of section 2 after it (no shadow client);
## nothing for a texture below AREF or a glow that copies the whole frame.  Regression: section 1 was taken as after End.
func _mask_env() -> void:
	var hi := {"max": 250, "alpha": _grey_png(2, 2, [250, 93, 0x80, 0]), "levels": []}
	var low := {"max": 200, "alpha": _grey_png(1, 1, [200]), "levels": []}
	var entry := func(name: String, glow: Variant, culled: bool, section: int) -> Dictionary:
		return {"material": name, "base": null, "dest_alpha": false, "scale": [0.5, 0.25], "add": true, "culled": culled,
				"section": section, "glow": glow}
	var ex := {"env": [entry.call("fighter_env_4110_3510", hi, true, 0), entry.call("weapon_env_3e10_2b90", hi, false, 1),
			entry.call("fighter_env_3e10_2c90", hi, false, FighterLight.TABLE_SECTION),
			entry.call("fighter_env_3e90_2d90", low, false, 0), entry.call("fighter_env_3f10_2f90", null, false, 0)]}
	var root := Node3D.new()
	for e in ex.env:
		_surface(root, e.material)
	var tex := StageTex.new(ex)
	tex.bind(root)
	var flat_root := Node3D.new()
	var env_img := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	for e in ex.env:
		_surface(flat_root, e.material).albedo_texture = env_img
	var flat_tex := StageTex.new(ex)
	flat_tex.bind(flat_root)
	var flat := StageGlow.from_filters([{"type": 1, "cfg": [30, 40, 72, 2], "params": [0.0, 0.0, 1.0]}])
	var nf := flat.mark_env(flat_tex)
	check(flat.marks_all() and nf == 5, "AREF 40: every env pass writes its alpha (%d)" % nf)
	var own: Array = flat_tex.env.map(func(e: Dictionary) -> ShaderMaterial:
			var c: Array = ((e.surfaces[0] as Array)[0] as MeshInstance3D).get_children()
			return (c[1] as MeshInstance3D).material_override as ShaderMaterial if c.size() == 2 else null)
	check(own.all(func(m: ShaderMaterial) -> bool: return m != null) and own[0].get_shader_parameter("own_alpha") != true
			and bool(own[4].get_shader_parameter("own_alpha"))
			and own[4].get_shader_parameter("mask") == (flat_tex.env[4].shader as ShaderMaterial).get_shader_parameter("env_tex"),
			"a pass with a glow mask samples it, one without its own env texture's alpha")
	check(not StageGlow.from_filters([{"type": 1, "cfg": [60, 0, 72, 2], "params": [0.0, 0.0, 1.0]}]).marks_all()
			and StageGlow.from_filters([{"type": 1, "cfg": [60, 0, 72, 2], "params": [0.0, 0.0, 1.0]}]).mark_env(flat_tex) == 0,
			"AREF 0: nothing fails, no passes")
	flat_root.free()
	var g := StageGlow.from_filters([{"type": 1, "cfg": [136, 222, 72, 2], "params": [0.0, 0.0, 1.0]}])
	check(g.mark_env(null) == 0, "no env passes")
	check(g.mark_env(tex) == 3 and g.copies(), "the three passes reaching AREF 222 marked (not 200's); the glow copies")
	var s0 := tex.env[0].shader as ShaderMaterial
	var pairs := []
	for e in tex.env:
		var mi := (e.surfaces[0] as Array)[0] as MeshInstance3D
		pairs.append(mi.get_children().map(func(c: Node) -> ShaderMaterial:
				return (c as MeshInstance3D).material_override as ShaderMaterial))
	var k0: ShaderMaterial = pairs[0][0] if pairs[0].size() == 2 else null
	var m0: ShaderMaterial = pairs[0][1] if pairs[0].size() == 2 else null
	var m1: ShaderMaterial = pairs[1][1] if pairs[1].size() == 2 else null
	var m2: ShaderMaterial = pairs[2][1] if pairs[2].size() == 2 else null
	check(m0 != null and m1 != null and m2 != null and pairs[3].is_empty() and pairs[4].is_empty() and s0.next_pass == null,
			"on the surfaces of the passes above AREF alone, as instances of their own")
	check(bool(k0.get_shader_parameter("env")) and k0.shader.code.contains("blend_mul"), "the clear at the env pass's UV too")
	check(bool(m0.get_shader_parameter("env")) and m0.get_shader_parameter("env_scale") == Vector2(0.5, 0.25)
			and bool(m0.get_shader_parameter("env_culled")) and not bool(m1.get_shader_parameter("env_culled"))
			and m0.render_priority == s0.render_priority, "the pass's UV scale, culling and render priority")
	var call := RegEx.create_from_string("env_uv_of\\(skin_normal\\(NORMAL, .*?own_rows\\(.*?MODEL_MATRIX\\),\\s*VIEW_MATRIX, (env_)?scale,")
	check(call.search(m0.shader.code) != null and call.search(s0.shader.code) != null,
			"the mask samples the env pass's own UV (one function for both)")
	check(m0.shader.code.contains("sdw_masked(SCREEN_UV") and m1.shader.code.contains("sdw_masked(SCREEN_UV"),
			"sections 0 and 1 come before the shadows' End: under the shadow mask")
	check(not m2.shader.code.contains("sdw_") and m2.shader.code.contains("ALPHA = sqrt(4096.0 + 16.0 * as_);"),
			"section 2 goes out with the effects' ordering table, after End: its own As, no mask")
	g.sync()                                          # the env masks have no source offset to follow
	root.free()


## StageGlow.mark_model: with a low AREF (0764's 40) every lit surface of a fighter (FighterLight, after DrawLayers.split) gets
## the alpha passes of its own texture (`own_alpha`), its alpha test (As > its op's `above`, a blend's too), in the render priority of
## its section and model (an opaque surface's at its section-0 blends', after the model's REDRAW), sorted by the node's origin
## right after it, before its first layer; above 0x80 its blended layers alone (the opaque surfaces hide the marks behind them
## by their depth); Night Terror's wide flames are read as the GS's byte (`own_shift` 0); an op-8 material's UV offset
## follows into its passes (`sync`).  Regressions: 0764's glow passed the fighters' pixels whose textures write alphas below 40;
## 0428's floor glowed through Abyss's dark aura, whose As the game's frame holds there.
func _mask_model() -> void:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.name = "body"
	var am := ArrayMesh.new()
	var ops := {}
	var tex := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	for n in ["body_tex_10", "body_tex_20", "body_tex_30"]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m := StandardMaterial3D.new()
		m.resource_name = n
		m.albedo_texture = tex
		if n == "body_tex_20":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 3.0 / 128.0
		elif n == "body_tex_30":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		am.surface_set_material(am.get_surface_count() - 1, m)
		ops[n] = {"program": 1, "section": 0, "above": 2.0} if n == "body_tex_20" else {"program": 1, "section": 0}
	ops["body_tex_30"] = {"program": 5, "section": 0, "above": 2.0, "alpha_scale": 255.0 / 128.0,
			"uv": {"mode": StageTex.UV_SCROLL, "cols": 0, "values": [0.0, 0.0, 0.5, -0.25], "scale": [2.0, 1.0]}}
	mi.mesh = am
	root.add_child(mi)
	check(DrawLayers.split(root) == 2, "the alpha-tested and the blended surface are layers")
	var light := FighterLight.new()
	light.bind(root, ops, 1)
	var high := root.duplicate()
	check(StageGlow.from_filters([{"type": 1, "cfg": [136, 222, 72, 2], "params": [0.0, 0.0, 1.0]}]).mark_model(high, light, 1) == 1,
			"AREF above 0x80: the fighter's blend alone, whose As takes the marks under it")
	check(high.find_children("*_glow_*", "", true, false).size() == 2, "its clear and its write")
	high.free()
	check(StageGlow.from_filters([{"type": 1, "cfg": [60, 0, 72, 2], "params": [0.0, 0.0, 1.0]}]).mark_model(root, light, 1) == 0,
			"AREF 0: the whole frame passes, nothing to mark")
	var g := StageGlow.from_filters([{"type": 1, "cfg": [30, 40, 72, 2], "params": [0.0, 0.0, 1.0]}])
	check(g.mark_model(root, null, 1) == 0, "no lit materials")
	check(g.mark_model(root, light, 1) == 3, "the three drawn materials")
	var kids := func(n: Node) -> Array:
		return n.get_children().filter(func(c: Node) -> bool: return c.has_meta(StageGlow.PASS_META))
	var layers := mi.get_children().filter(func(c: Node) -> bool: return c.has_meta(DrawLayers.META) and not c.has_meta(StageGlow.PASS_META))
	var opq: Array = kids.call(mi)
	check(opq.size() == 2 and layers.size() == 2 and kids.call(layers[0]).size() == 2 and kids.call(layers[1]).size() == 2,
			"two pass instances on each surface: the opaque one's after the mesh node, the layers' after them")
	var w0 := (opq[1] as MeshInstance3D).material_override as ShaderMaterial
	var w1 := (kids.call(layers[0])[1] as MeshInstance3D).material_override as ShaderMaterial
	var w2 := (kids.call(layers[1])[1] as MeshInstance3D).material_override as ShaderMaterial
	var drawn := mi.get_surface_override_material(0) as ShaderMaterial
	check(bool(w0.get_shader_parameter("own_alpha")) and w0.get_shader_parameter("mask") == drawn.get_shader_parameter("tex"),
			"the opaque surface's own texture")
	check(float(w0.get_shader_parameter("above")) == -1.0 and float(w1.get_shader_parameter("above")) == 2.0
			and float(w2.get_shader_parameter("above")) == 2.0, "As > 2 (0x5002d) for the alpha-tested draw and the tested blend, the other every pixel (0x50000)")
	var prio := FighterLight.priority(0, true, 1)
	check(w0.render_priority == prio and w1.render_priority == prio and w2.render_priority == prio
			and not w0.shader.code.contains("stencil_mode"), "P2's body section 0: its blends' priority, no stencil")
	var p0 := opq[1] as MeshInstance3D
	check(not mi.sorting_use_aabb_center and p0.sorting_offset > mi.sorting_offset
			and p0.sorting_offset < (layers[0] as MeshInstance3D).sorting_offset, "sorted by the origin, before the first layer")
	check(w0.shader.code.contains("sdw_masked(SCREEN_UV") and w2.shader.code.contains("sdw_masked(SCREEN_UV"),
			"section 0 comes before the shadows' End: under the shadow mask")
	for section in [1, FighterLight.TABLE_SECTION]:
		var other := StageGlow.from_filters([{"type": 1, "cfg": [30, 40, 72, 2], "params": [0.0, 0.0, 1.0]}])
		var one := FighterLight.new()
		var host := Node3D.new()
		var quad := MeshInstance3D.new()
		quad.mesh = am.duplicate()
		host.add_child(quad)
		one.bind(host, {"body_tex_10": ops.body_tex_10, "body_tex_20": ops.body_tex_20,
				"body_tex_30": {"program": 1, "section": section}}, 1)
		other.mark_model(host, one, 1)
		var last: Array = kids.call(quad)
		var code := ((last[-1] as MeshInstance3D).material_override as ShaderMaterial).shader.code if not last.is_empty() else ""
		check(code != "" and code.contains("sdw_masked(SCREEN_UV") == (section == 1),
				"a blend of section %d is drawn %s the shadows' End" % [section, "before" if section == 1 else "after"])
		host.free()
	check(int(w0.get_shader_parameter("own_shift")) == 1 and int(w2.get_shader_parameter("own_shift")) == 0,
			"a wide texture's alpha is its glb byte (FighterLight alpha_scale), the others' (a + 1) >> 1")
	light.step_uv(1.0 / 60.0)
	light.step_uv(1.0 / 60.0)                     # the second frame shows the offset the first stepped to
	g.sync()
	var drawn2 := (layers[1] as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	var off: Vector2 = drawn2.get_shader_parameter("uv_offset")
	check(off.is_equal_approx(Vector2(0.5 / 60.0 * 2.0, -0.25 / 60.0)) and w2.get_shader_parameter("uv_offset") == Vector3(off.x, off.y, 0.0)
			and w0.get_shader_parameter("uv_offset") == null, "the op-8 offset x the scale reaches the material's passes alone")
	root.free()


## StageHaze (FUN_00173418 / FUN_00173750): the grid starts as the source row x p1^(2^j) and the offsets rise from the bottom.
func _haze() -> void:
	check(StageHaze.from_filters([{"type": 1, "cfg": [60, 0, 72, 2], "params": [0.6, 0.6, 1.0]}]) == null, "a glow is not a haze")
	var h := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.0, 0.0]}], 7)
	check(h != null and h.cols == 11 and h.rows == 29 and h.fix == 38 and h.mode == 0x44, "0310: 11 x 29 grid, FIX 38, mode 0x44")
	var src: float = h.grid[(29 * 11) * 2]
	check(absf(src) <= 0.04 * 0.625 * 0.5 + 1e-6, "source offsets within (r - 0.5) x 0.04 x 0.625")
	# FUN_00173418 / FUN_00173750: the source row from libc's float FUN_00154d30, two a column
	var ref := GameRng.new()
	ref.srand(7)
	var u0 := (ref.libc_float() - 0.5) * 0.04 * 0.625
	var v0 := (ref.libc_float() - 0.5) * 0.04 * 0.875
	check(is_equal_approx(src, u0) and is_equal_approx(h.grid[(29 * 11) * 2 + 1], v0), "the source row: libc floats")
	var h0 := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.0, 0.0]}], 7)
	ref.srand(7)
	for i in 11 * 2 * 2:                # the load's row, then (p3 0: no spark draws) only the next one
		ref.rand()
	h0.step()
	check(h0.rng.libc == ref.libc, "p3 0: a step draws only the source row")
	var sp := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.5, 1.0]}], 7)
	ref.srand(7)
	for i in 11 * 2 + 29 * 11 + 11 * 2:  # the load's row, one integer draw a node (FUN_00154740), the next row
		ref.rand()
	sp.step()
	check(sp.rng.libc == ref.libc, "p3 > 0: one integer draw a node")
	check(is_equal_approx(h.grid[(28 * 11) * 2], src * 0.85) and is_equal_approx(h.grid[(27 * 11) * 2], src * 0.85 * 0.85)
		and is_equal_approx(h.grid[(26 * 11) * 2], src * pow(0.85, 4)), "rows above: x p1, x p1^2, x p1^4")
	var top := 0.0
	for f in 300:
		h.step()
		top = maxf(top, absf(h.grid[0]))
	check(top > 0.0 and top < 0.05, "the top row moves, bounded (%f)" % top)
	# the render callback's copy (publish): the grid's rows without the source row, of the load and of each step; a write to
	# the grid after it does not reach the copy (the render thread may read it while the main thread steps)
	var load_rows := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.0, 0.0]}], 7)
	check(load_rows.published() == load_rows.grid.slice(0, 29 * 11 * 2).to_byte_array(), "the load publishes its rows")
	var rows_now := h.grid.slice(0, 29 * 11 * 2).to_byte_array()
	check(h.published() == rows_now and rows_now.size() == 29 * 11 * 2 * 4, "a step publishes its rows, the source row left out")
	h.grid[0] += 1.0
	check(h.published() == rows_now, "the published rows are a copy: a later write to the grid stays out")
	h.publish()
	check(h.published() != rows_now and h.published() == h.grid.slice(0, 29 * 11 * 2).to_byte_array(), "publish hands the grid over")
	check(h.tint == PackedInt32Array([128, 128, 128, 128]), "no colour in params[5..7]: white")
	var c := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.0, 0.0,
			0.0, 0.0, 1.0]}])
	check(c.tint == PackedInt32Array([128, 128, 128, 128]), "0310's params[5..7] (0, 0, 1): white, 128")
	var t := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.0, 0.0,
			0.6, 0.6, 1.0]}])
	check(t.tint == PackedInt32Array([128, 97, 51, 128]), "the mix's colour: hsv(params[5..7]) x 128")
	# the game's source row on the EE's FPU (mul.s rounds toward zero): a frame of 0310's grid capture whose haze drew from the
	# rand state 0xab97e8445f7a0f93 (tools/glow_capture.py check-grid).  Regression: Godot's nearest rounding, an ulp off
	var g := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.038, 0.0, 0.0]}])
	g.rng.libc = (0xab97e844 << 32) | 0x5f7a0f93
	g._source()
	check(_bits(g.grid[29 * 11 * 2]) == 1005352057 and _bits(g.grid[29 * 11 * 2 + 2]) == 3143868087,
			"the source row as the game's: %d %d" % [_bits(g.grid[29 * 11 * 2]), _bits(g.grid[29 * 11 * 2 + 2])])
	check(StageHaze.SPARK_SCALE == 2147483520.0, "the spark's scale: 0x4effffff, the float below 2^31")
	# `share`: the bout's generator, the game's one rand state; the grid starts again on it (FUN_00173418)
	var shared := GameRng.new()
	shared.srand(9)
	var ref2 := GameRng.new()
	ref2.srand(9)
	var hs := StageHaze.from_filters([{"type": 2, "cfg": [38, 68, 11, 29], "params": [0.15, 0.85, 0.04, 0.0, 0.0]}], 7)
	hs.share(shared)
	var u := StageAnim.chop(StageAnim.chop(StageAnim.fpu_add(ref2.libc_float(), -0.5) * hs.p[2]) * StageHaze.SOURCE_U)
	for i in 11 * 2 - 1:
		ref2.rand()
	check(hs.rng == shared and hs.grid[29 * 11 * 2] == u and shared.libc == ref2.libc, "share: the load's row from the shared state")
	shared.rand()                       # another caller's draw between two frames
	ref2.rand()
	hs.step()
	for i in 11 * 2:
		ref2.rand()
	check(shared.libc == ref2.libc, "a step draws its row from where the other callers left the shared state")


func _bits(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


## SC3_HAZE_GRID: the game's grid read by read (tools/glow_capture.py grid: the haze task's grid, packet index and libc rand
## state).  Between two reads with one update (the index's step) the port's step from the first read's grid, its rand state
## walked to where the haze's draws begin (the first offset whose source row is the second read's), gives the second read's
## grid bit for bit.  Regression: the grid on Godot's nearest rounding and on a rand stream of its own.
func _haze_grid() -> void:
	var paths := OS.get_environment("SC3_HAZE_GRID")
	if paths == "":
		return
	for path in paths.split(","):
		var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if cap == null:
			check(false, "no grid capture %s" % path)
			continue
		var cols := int(cap.cols)
		var rows := int(cap.rows)
		var h := StageHaze.from_filters([{"type": 2, "cfg": [128, 0x44, cols, rows], "params": cap.params}])
		var per := cols * 2
		var src := rows * cols * 2
		var frames: Array = cap.frames
		var stepped := 0
		var equal := 0
		for k in frames.size() - 1:
			var f0: Dictionary = frames[k]
			var f1: Dictionary = frames[k + 1]
			if f0.torn or f1.torn or (int(f1.index) - int(f0.index) + 3) % 3 != 1:
				continue
			stepped += 1
			var g0 := Marshalls.base64_to_raw(f0.grid).to_float32_array()
			var g1 := Marshalls.base64_to_raw(f1.grid).to_float32_array()
			var s1 := _seed(f1.seed)
			var r := GameRng.new()
			r.libc = _seed(f0.seed)
			for walk in 200000:                 # glow_capture.GRID_WALK
				var at := r.libc
				h.rng.libc = at
				h._source()
				if h.grid.slice(src) == g1.slice(src):
					h.grid = g0.duplicate()
					h.rng.libc = at
					h.step()
					equal += int(h.grid == g1)
					break
				if r.libc == s1:
					break
				r.rand()
		print("%s: %d of %d single updates equal the game's grid" % [path.get_file(), equal, stepped])
		check(stepped > 0 and equal == stepped, "%s: every single update equals the game's grid" % path.get_file())


## A capture's rand state: 16 hex digits.
func _seed(hex: String) -> int:
	return (hex.substr(0, 8).hex_to_int() << 32) | hex.substr(8).hex_to_int()
