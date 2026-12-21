extends SceneTree
## Tests of remake/engine/fighter_light.gd (the fighters' VU1 lighting, docs/formats/root-a4.md 4.1): the constants of
## FUN_00109100, the vertex colour of the set-A programs 0 / 1 / 2, the channel brightness of FUN_00115d70, the shader, and
## the binding to res://assets/fighter_0008.glb when it is there (extras.sc3_light), the billboard nodes (modifier op 0xc0),
## and tests/render_state.gd's side and depth pictures of them.
##
##   godot --headless --path remake --script res://tests/test_fighter_light.gd

const RenderState := preload("res://tests/render_state.gd")

var failures := 0


func _init() -> void:
	_bright_colours()
	_bright_alpha()
	_unlit_vertex_colours()
	_constants()
	_programs()
	_fog_less()
	_modulate()
	_brightness()
	_shader()
	_kinds()
	_alpha_test()
	_culled()
	_shaded()
	_sections()
	_bind()
	_rock_cull()
	_untextured()
	_mips()
	_uv_animation()
	_unlit()
	_unlit_alpha_test()
	_billboard()
	_unlit_billboard()
	_state_pictures()
	_unlit_uv()
	_unlit_mips()
	_glb_filters()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) < 1e-5


## A block as StageLights.block gives it: index 0 the specular light, 1..4 the diffuse lights.
static func _block() -> Dictionary:
	return {dirs = [Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0)],
			cols = [Color(1, 1, 1), Color(0.5, 0.4, 0.3), Color(0.2, 0.2, 0.2), Color(0.1, 0.0, 0.0), Color(0.0, 0.3, 0.0)],
			ambient = Color(0.3, 0.3, 0.4), constant = Color(0, 0, 0)}


const SPEC := [0.3, 0.1915, 0.1389, -0.8363, -0.6156, 0.1674, 5.0869, 0.7583]   # 0008's first specular entry


func _constants() -> void:
	var k := FighterLight.constants({program = 1, mode = 0, ambient = [0.1, 0.2, 0.9, 1], diffuse = [0.8, 0.8, 0.8, 1]}, _block(), 1.0)
	check(near(k.ambient, Vector3(0.4, 0.5, 1.0)), "ambient = min(material + block, 1) (%s)" % k.ambient)
	check(near((k.colours as PackedVector3Array)[0], Vector3(0.4, 0.32, 0.24)), "diffuse = block x material")
	check(near((k.dirs as PackedVector3Array)[3], Vector3(-1, 0, 0)), "the diffuse directions are block +0x10..+0x40")
	var d := FighterLight.constants({program = 1, mode = 3, ambient = [0.1, 0.2, 0.3, 1], diffuse = [1, 1, 1, 1]}, _block(), 0.5)
	check(near(d.ambient, Vector3(0.1, 0.2, 0.3) * 1.99 * 0.5), "mode 3: no block ambient, doubled, times the brightness")
	var s := FighterLight.constants({program = 2, mode = 0, ambient = [0, 0, 0, 1], diffuse = [1, 1, 1, 1], spec = SPEC}, _block(), 1.0)
	check(near(s.spec_colour, Vector3(0.3, 0.1915, 0.1389)), "specular colour = block +0x50 x the entry's colour")
	check(near(s.spec_base, Vector3(0, 0, 1)), "the highlight's base direction is block +0x00")


func _programs() -> void:
	var b := _block()
	var op := {program = 1, mode = 0, ambient = [0, 0, 0, 1], diffuse = [1, 1, 1, 1]}
	var k := FighterLight.constants(op, b, 1.0)
	# up-facing normal: ambient + light 1 (0, 1, 0) only
	var c := FighterLight.vertex_colour(k, Vector3.UP, Vector3.ONE)
	check(near(c, Vector3(0.8, 0.7, 0.7)), "program 1: ambient + max(0, n.L) C (%s)" % c)
	check(near(FighterLight.vertex_colour(k, Vector3.UP, Vector3(0.5, 0.5, 0.5)), c * 0.5), "the packet colour scales it")
	var big := FighterLight.constants({program = 1, mode = 1, ambient = [1, 1, 1, 1], diffuse = [1, 1, 1, 1]}, b, 1.0)
	var cl := FighterLight.vertex_colour(big, Vector3.UP, Vector3.ONE)
	check(absf(cl.x - FighterLight.CLAMP) < 1e-6, "the colour clamps at 255 / 128 (%s)" % cl)
	var p0 := FighterLight.constants({program = 0, mode = 0, ambient = [0.2, 0.2, 0.2, 1]}, b, 1.0)
	check(near(FighterLight.vertex_colour(p0, Vector3.UP, Vector3.ONE), Vector3(0.5, 0.5, 0.6)), "program 0: the ambient only")
	# program 2: three lights, the fourth replaced by the highlight
	var p2 := FighterLight.constants({program = 2, mode = 0, ambient = [0, 0, 0, 1], diffuse = [1, 1, 1, 1], spec = SPEC}, b, 1.0)
	var eye := Vector3(0, 0, 5)                      # the eye along +0x00 from the model's point: the half vector is +0x00
	var back := FighterLight.vertex_colour(p2, Vector3(-1, 0, 0), Vector3.ONE, eye)
	check(near(back, Vector3(0.3, 0.3, 0.4)), "program 2 drops the fourth diffuse light (%s)" % back)
	var front := FighterLight.vertex_colour(p2, Vector3(0, 0, 1), Vector3.ONE, eye)
	var s := maxf(0.0, 1.0 - 0.8363) * 5.0869 + minf(maxf(0.0, 1.0 - 0.6156) * 0.7583, 0.1674)
	check(near(front, Vector3(0.3, 0.3, 0.4) + Vector3(0.3, 0.1915, 0.1389) * s), "program 2: the highlight at n = Ls (%s)" % front)
	var side := FighterLight.vertex_colour(p2, Vector3(0, 0.6, 0.8), Vector3.ONE, eye)
	var s2 := maxf(0.0, 0.8 - 0.8363) * 5.0869 + minf(maxf(0.0, 0.8 - 0.6156) * 0.7583, 0.1674)
	check(absf(s2 - 0.1398) < 1e-3, "the highlight's broad term below the sharp one (%f)" % s2)
	check(near(side, Vector3(0.3, 0.3, 0.4) + Vector3(0.5, 0.4, 0.3) * 0.6 + Vector3(0.3, 0.1915, 0.1389) * s2), "program 2 off the peak")
	_half_vector(p2)


## Programs 6 / 7 / 8 (op 1 arg bit 0x80) are 0 / 1 / 2 without the fog word (VU1 set A 387 / 86 / 855).  Regression: the shader
## knew 0 and 2 only, so program 8 (Tira's ring blade, weapon_0560's `_l1`, state strong_000891_d10: the game's packets carry the
## highlight colour in the fourth column) took the fourth diffuse light of program 1 and the blade showed green.
func _fog_less() -> void:
	var b := _block()
	var eye := Vector3(1, 2, 5)
	for k in 3:
		var op := {program = k, mode = 4, ambient = [0.1, 0.1, 0.1, 1], diffuse = [1, 1, 1, 1], spec = SPEC}
		var plain := FighterLight.constants(op, b, 1.0)
		op.program = k + FighterLight.NO_FOG
		var fogless := FighterLight.constants(op, b, 1.0)
		check(fogless.program == k, "program %d lights as %d (%d)" % [k + FighterLight.NO_FOG, k, fogless.program])
		for n in [Vector3.UP, Vector3(0, 0, 1), Vector3(0.6, 0, 0.8), Vector3(-1, 0, 0)]:
			check(near(FighterLight.vertex_colour(fogless, n, Vector3.ONE, eye), FighterLight.vertex_colour(plain, n, Vector3.ONE, eye)),
					"program %d's colour at %s" % [k + FighterLight.NO_FOG, n])
	check(FighterLight.lighting(9) == 3, "program 9 is the fog-less env pass")


## FUN_001041f8: program 2's highlight direction is the half vector of block +0x00 and the eye seen from the model's point
## (regression: the port took block +0x00 itself, so the fighters' highlights did not move with the camera).
func _half_vector(p2: Dictionary) -> void:
	var h := FighterLight.half_vector(Vector3(0, 0, 1), Vector3(5, 0, 0), Vector3.ZERO)
	check(near(h, Vector3(1, 0, 1).normalized()), "the half vector of +0x00 and the eye's direction (%s)" % h)
	check(near(FighterLight.half_vector(Vector3(0, 0, 1), Vector3(0, 0, -3), Vector3.ZERO), Vector3(0, 0, 1)),
			"opposite directions keep +0x00")
	# state strong_000307_d2, P2's body: block +0x00 of channel 2, the newest frame's eye and slot 1; the packet's fourth light
	# column in world space (tools/light_packets.py) is (0.7040777, 0.6396614, 0.3083957)
	var g := FighterLight.half_vector(Vector3(0.6411369, 0.7080227, -0.2960528), Vector3(3.8771054, 2.3339077, 3.2365164),
			Vector3(1.7998846, 0.9644659, -0.05235004))
	check(g.distance_to(Vector3(0.7040777, 0.6396614, 0.3083957)) < 1e-5, "the game's packet: %s" % g)
	# the eye at the side: the highlight peaks where the normal is the half vector, not +0x00
	var at := FighterLight.vertex_colour(p2, Vector3(1, 0, 1).normalized(), Vector3.ONE, Vector3(5, 0, 0))
	var off := FighterLight.vertex_colour(p2, Vector3(0, 0, 1), Vector3.ONE, Vector3(5, 0, 0))
	check(at.x > off.x, "the highlight follows the eye (%s / %s)" % [at, off])


func _modulate() -> void:
	check(FighterLight.gs_modulate(Vector3(0.5, 0.5, 0.5), Vector3(1.5, 0.5, 4.0)) == Vector3(0.75, 0.25, 1.0),
			"the GS modulates the texel's stored value and clamps at 255")
	check(not "source_color" in FighterLight.SHADER.get_slice("tex :", 1).get_slice(";", 0), "the texture is read undecoded")


func _brightness() -> void:
	var sl := StageLights.new()
	sl.reset()
	check(absf(FighterLight.brightness(sl.ev, 1) - 1.0) < 1e-6, "the factors at 1 give brightness 1")
	sl.ev.encode_float(0x10c + 4, 0.0)
	check(absf(FighterLight.brightness(sl.ev, 1)) < 1e-6, "+0x10c = 0 darkens the channel")
	sl.ev.encode_float(0x10c + 4, 1.0)
	sl.ev.encode_float(0x8c + 4, 0.5)
	check(absf(FighterLight.brightness(sl.ev, 1) - 0.5) < 1e-6, "+0x8c scales it")


func _shader() -> void:
	var sh := FighterLight.shader()
	var names := sh.get_shader_uniform_list().map(func(u): return u.name)
	for n in ["tex", "program", "ambient", "colours", "dirs", "spec_colour", "spec_base", "spec_point", "spec_at_node", "spec_words",
			"spec_last", "clamp_max"]:
		check(n in names, "the shader has uniform %s" % n)
	# regression: the sampler took Godot's mipmaps, where TEX1_1 0x61 samples the base level alone (a distant fighter's detail blurred):
	# the level is the GS's (StageMips), the base one for a material without the game's levels (`mip` NONE: MXL 0)
	check("textureLod(tex, UV, gs_lod(-VERTEX.z, mip))" in sh.code and "texture(tex, UV)" not in sh.code and StageMips.GLSL in sh.code,
			"the texture is sampled at the GS's level")
	check(sh.get_shader_uniform_list().any(func(u): return u.name == "mip"), "the shader has uniform mip")
	check(StageMips.lod(1e6, StageMips.NONE) == 0.0, "NONE samples the base level at any depth")


## The shader of a material follows its GS state (tools/sc3_gltf.py gs_material_params): regression, the alpha-blended eyebrows and
## lashes were drawn by the colour-only shader as solid wedges.
func _kinds() -> void:
	var m := StandardMaterial3D.new()
	check(FighterLight.kind_of(m) == FighterLight.OPAQUE, "an opaque material")
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	check(FighterLight.kind_of(m) == FighterLight.MASK, "alpha scissor = the alpha test")
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	check(FighterLight.kind_of(m) == FighterLight.BLEND, "the importer's BLEND (alpha with a depth pre-pass)")
	for suffix in FighterLight.SUFFIXES:
		m.resource_name = "body_tex_2590%s_l1" % suffix
		check(FighterLight.kind_of(m) == FighterLight.SUFFIXES[suffix], "the name's %s wins, a lighting copy `_l1` too" % suffix)
	var want := {FighterLight.OPAQUE: [], FighterLight.MASK: ["discard"], FighterLight.BLEND: ["ALPHA = a;", "depth_draw_always"],
			FighterLight.ADD: ["ALPHA = a;", "blend_add"], FighterLight.SUB: ["blend_sub"], FighterLight.MUL: ["blend_mul"]}
	for kind in want:
		var code := FighterLight.shader(kind).code
		for frag in want[kind]:
			check(frag in code, "kind %d: the shader has `%s`" % [kind, frag])
		check(("ALPHA = a;" in code) == (kind in [FighterLight.BLEND, FighterLight.ADD, FighterLight.SUB, FighterLight.MUL]),
				"kind %d: only the blends write the alpha" % kind)
		check("float a = t.a * alpha_scale * va;" in code and "va = COLOR.a * vertex_alpha_scale;" in code,
				"kind %d: the alpha is the texel's x the vertex's (As = At x Av, docs/formats/model.md 2.2 \"Untextured draws\")" % kind)
		check((FighterLight.MUL_COLOUR in code) == (kind == FighterLight.MUL), "kind %d: only Cd x As drops the lit colour" % kind)
		check(FighterLight.shader(kind) == FighterLight.shader(kind), "kind %d: the shader is shared" % kind)
		check("cutoff" in FighterLight.shader(kind).get_shader_uniform_list().map(func(u): return u.name), "kind %d: the cutoff uniform" % kind)


## The alpha test of a draw (TEST_1 0x5002d: ATST GREATER, AREF 2, AFAIL KEEP; the op's `above`): the shader draws the fragments
## of a = As / 128 >= `alpha_cutoff`, which over every texel and vertex alpha are those of the GS's integers (At x Av >> 7) >
## above, the texel's alpha as the glb holds it (min(2 At, 255), tools/a2_gstx.scale_alpha, or a wide texture's own byte x
## `alpha_scale`).  Every lit material of such an op takes it, a blend's of any section and a section-0 blend's mark pass and an
## alpha-tested one's redraw too, one without a test none, and the glb material's own cutoff is not read.  Regressions: the
## test was a >= 2 / 128, so the texels at 2 were drawn; a blend's was lost (glTF holds a cutoff for MASK alone), so the
## transparent texels of Rock's section-0 blend (0051, 0053, 0055 draw 25) wrote their z.
func _alpha_test() -> void:
	check(FighterLight.alpha_cutoff({program = 1}) == 0.0, "no test: every fragment is drawn")
	check("if (a < cutoff) {" in FighterLight.ALPHA_TEST, "the shader drops a < cutoff")
	for above in [0, 2]:
		var cut := FighterLight.alpha_cutoff({above = float(above)})   # the glb's JSON numbers are floats
		var off := []
		for at in 0x100:
			for av in 0x100:
				var drawn: bool = (at * av) >> 7 > above
				if at <= 0x80 and (minf(2.0 * at, 255.0) / 255.0 * av / 128.0 >= cut) != drawn:
					off.append([at, av])
				if (at / 255.0 * (255.0 / 128.0) * av / 128.0 >= cut - 1e-9) != drawn:   # the division's last bit
					off.append([at, av, "wide"])
		check(off.is_empty(), "above %d: the shader's fragments are the GS's (off: %d, %s)" % [above, off.size(), off.slice(0, 4)])
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var am := ArrayMesh.new()
	var ops := {"body_tex_10": {program = 1, section = 0, above = 2.0}, "body_tex_20": {program = 1, section = 0, above = 2.0},
			"body_tex_30": {program = 1, section = 1, above = 2.0}, "body_tex_40": {program = 1, section = 2, above = 2.0},
			"body_tex_50": {program = 1, section = 0}, "body_tex_60": {program = 1, section = 0}}
	for n in ops:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m := StandardMaterial3D.new()
		m.resource_name = n
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS   # the importer's BLEND
		if n == "body_tex_10":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5                                 # not read: the op decides
		elif n == "body_tex_60":
			m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		am.surface_set_material(am.get_surface_count() - 1, m)
	mi.mesh = am
	root.add_child(mi)
	var fl := FighterLight.new()
	fl.bind(root, ops, 0)
	var got := {}
	for m in fl.mats:
		got["%s/%d" % [ops.find_key(m.op) if m.op.has("above") else "none", m.role]] = m.sm.get_shader_parameter("cutoff")
	check(got.size() == 8 and got.keys().all(func(k: String) -> bool:
			return got[k] == (0.0 if k.begins_with("none") else 3.0 / 128.0)),
			"the tested draws, a mark and a redraw pass at 3 / 128, the others at 0 (%s)" % got)
	root.free()


## Back-face culling (model.md 2.2 "Back-face culling"): regression, every material drew both sides, so the back of an open part
## (Siegfried's apron in a saved state of the attract) showed lit red by the strong hit's light where the game's picture shows the
## part behind it (docs/formats/motion-commands.md 5 "The strong hit's light"); then the port culled op 1's table bit 0x40 (the
## skinned program set B, both sides in the game) and drew table 1's culled programs on both sides (Rock's fur shells, a5/0050
## 0x21, lit red from behind in save state 750).  The flag is the exported `culled` (tools/a5_parse.culled_program), not the table.
func _culled() -> void:
	check(not FighterLight.culled({}) and not FighterLight.culled({table = 2}) and not FighterLight.culled({table = 3}),
			"the table alone culls nothing")
	check(FighterLight.culled({table = 1, culled = true}) and not FighterLight.culled({table = 3, culled = false}),
			"the exported flag decides")
	for kind in [FighterLight.OPAQUE, FighterLight.MASK, FighterLight.BLEND]:
		var both := FighterLight.shader(kind).code
		var one := FighterLight.shader(kind, true).code
		check("cull_disabled" in both and not "cull_back" in both, "kind %d: both sides" % kind)
		check("cull_back" in one and not "cull_disabled" in one, "kind %d culled: the back faces are not drawn" % kind)
		check(FighterLight.shader(kind, true) == FighterLight.shader(kind, true), "kind %d culled: the shader is shared" % kind)


## The shadow mask on the blended kinds (ShadowPass.mask_glsl): regression, Astaroth's fur fringe (BLEND) was drawn after the
## shadow pass and never darkened, where the game's End sprite darkens it (save state 532, docs/05 3 "Shadows"); a late blended
## fragment follows the mask of the opaque scene behind it, not its own point (Rock's fur fringes, save state 750), a
## section-0 one its own point's (it wrote its z, formats/model.md 2.2 "Draw sections").
func _shaded() -> void:
	var glsl := ShadowPass.mask_glsl()
	for kind in [FighterLight.OPAQUE, FighterLight.MASK, FighterLight.BLEND, FighterLight.ADD, FighterLight.SUB, FighterLight.MUL]:
		for cut in [false, true]:
			var code := FighterLight.shader(kind, cut).code
			var shaded := FighterLight.SHADED.has(kind)
			check((glsl in code) == shaded, "kind %d: the mask's GLSL %s" % [kind, "in" if shaded else "left out"])
			var own := "sdw_level((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz)"
			var where := own if kind == FighterLight.BLEND else "sdw_masked(SCREEN_UV"
			check((where in code and FighterLight.SHADED[kind] in code) if shaded else not "sdw_" in code,
					"kind %d: its fragment %s" % [kind, "shaded under the mask" if shaded else "left to the pass"])
			if shaded:
				var late := FighterLight.shader(kind, cut, true).code
				check("sdw_masked(SCREEN_UV" in late and not own in late, "kind %d late: the mask of the opaque scene behind" % kind)
	check(FighterLight.SHADED.has(FighterLight.BLEND) and FighterLight.SHADED.has(FighterLight.ADD)
			and FighterLight.SHADED.has(FighterLight.SUB), "the blend, add and sub kinds shade themselves")
	check("sdw_masked(SCREEN_UV" in ShadowPass.shader().code and glsl in ShadowPass.shader().code, "the pass tests the same mask")
	check("global uniform int sdw_count;" in glsl and "global uniform float sdw_alpha;" in glsl,
			"a shaded material reads the pass's volumes and A / 128 from the globals the pass sets (test_shadow_volumes _pass)")


## Whether `sm` shades itself under the shadow pass's mask (its own point's or the opaque scene's behind it).
static func _under_mask(sm: ShaderMaterial) -> bool:
	return sm != null and ("sdw_masked(SCREEN_UV" in sm.shader.code or "sdw_level((INV_VIEW_MATRIX" in sm.shader.code)


## The draw stream's sections (docs/formats/model.md 2.2 "Draw sections", save states 532 / 750): a section-0 blend goes with the
## opaque scene and writes z (Rock's face), a late one (1 / 2: the fur fringes) writes none and draws after the stage's blended
## layers, the four models of buffer set 1 in the game's order (P1's weapon, P2's weapon, P1's body, P2's body), the effects
## after them; regression: every blend wrote depth (depth_prepass_alpha) and sorted with the stage's layers by depth alone;
## then a section-0 blend wrote the depth of its texels of alpha 1 alone (depth_prepass_alpha), where the game's (ZMSK 0, no
## alpha test) writes every fragment's.
func _sections() -> void:
	check(FighterLight.priority(0, true, 1) == FighterLight.SECTION0_PRIORITY and FighterLight.SECTION0_PRIORITY < 0
			and FighterLight.SECTION0_PRIORITY > Material.RENDER_PRIORITY_MIN, "section 0: after the shadow pass, before the stage's layers")
	# regression: the section-0 blends of the four models shared one priority, so the depth sort ordered them, not set 0: a later
	# model's blend behind an earlier one's showed through it, where the game's earlier blend wrote its z first
	var set0 := [FighterLight.priority(0, false, 0), FighterLight.priority(0, false, 1), FighterLight.priority(0, true, 0),
			FighterLight.priority(0, true, 1)]
	var redraws := [FighterLight.redraw_priority(false, 0), FighterLight.redraw_priority(false, 1), FighterLight.redraw_priority(true, 0),
			FighterLight.redraw_priority(true, 1)]
	check(set0 == [-7, -5, -3, -1] and redraws == [-8, -6, -4, -2], "set 0: P1 weapon, P2 weapon, P1 body, P2 body, each model's "
			+ "redraw before its blends: %s %s" % [set0, redraws])
	check(FighterLight.MARK_PRIORITY < FighterLight.RESET_PRIORITY and FighterLight.RESET_PRIORITY < redraws.min()
			and FighterLight.MARK_PRIORITY > Material.RENDER_PRIORITY_MIN, "the marks, then the reset, after the shadow pass")
	var order := [FighterLight.priority(1, false, 0), FighterLight.priority(1, false, 1), FighterLight.priority(1, true, 0),
			FighterLight.priority(1, true, 1)]
	check(order == [1, 2, 3, 4] and order.max() < StageFx.EFFECT_PRIORITY, "set 1: P1 weapon, P2 weapon, P1 body, P2 body, then the effects: %s" % [order])
	# regression: section 2 went to set 1 with section 1; its op-2 packets are drawn on the EE, every triangle in the effects'
	# ordering table (FUN_0010db58), so its layers go out with the effects, sorted with them by depth
	var table := [FighterLight.priority(2, false, 0), FighterLight.priority(2, true, 1)]
	check(table == [StageFx.EFFECT_PRIORITY, StageFx.EFFECT_PRIORITY], "section 2: the effects' ordering table: %s" % [table])
	check(SelectSmoke.RENDER_PRIORITY == StageFx.EFFECT_PRIORITY, "the select's smoke goes out with the effects")
	var early := FighterLight.shader(FighterLight.BLEND).code
	var late := FighterLight.shader(FighterLight.BLEND, false, true).code
	check("depth_draw_always" in early and not "depth_draw_opaque" in early and not "depth_prepass_alpha" in early,
			"a section-0 blend writes every fragment's depth")
	check(not "depth_draw_always" in late and not "depth_prepass_alpha" in late and "blend_mix" in late, "a late blend writes no depth")
	check(FighterLight.shader(FighterLight.BLEND, true, true) == FighterLight.shader(FighterLight.BLEND, true, true)
			and FighterLight.shader(FighterLight.BLEND, true, true) != FighterLight.shader(FighterLight.BLEND, true), "the late shaders are shared, apart")
	check("blend_add" in FighterLight.shader(FighterLight.ADD, false, true).code, "a late add keeps its blend")
	_set0_redraw()
	# a made-up mesh: a late blend, an early blend, an opaque surface of section 1 and one of section 0 of P2's body
	var mesh := ArrayMesh.new()
	var names := ["fur", "face", "skin", "eye"]
	for k in names.size():
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(k, 0, 0), Vector3(k, 1, 0), Vector3(k + 1, 0, 0)])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var m := StandardMaterial3D.new()
		m.resource_name = names[k]
		m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if k >= 2 else BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		mesh.surface_set_material(k, m)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var fl := FighterLight.new()
	fl.bind(mi, {fur = {section = 1}, face = {section = 0}, skin = {section = 1}, eye = {section = 0}}, 1)
	var fur := mi.get_surface_override_material(0) as ShaderMaterial
	var face := mi.get_surface_override_material(1) as ShaderMaterial
	var skin := mi.get_surface_override_material(2) as ShaderMaterial
	var eye := mi.get_surface_override_material(3) as ShaderMaterial
	check(fur.render_priority == FighterLight.priority(1, true, 1) and fur.shader == FighterLight.shader(FighterLight.BLEND, false, true)
			and fur.next_pass == null, "the fur: P2's body in set 1, no depth, no mark")
	check(face.render_priority == FighterLight.SECTION0_PRIORITY and face.shader == FighterLight.shader(FighterLight.BLEND),
			"the face: with the opaque scene, its depth written, last of set 0 (P2's body)")
	var mark := face.next_pass as ShaderMaterial
	check(mark != null and mark.render_priority == FighterLight.MARK_PRIORITY
			and mark.shader == FighterLight.shader(FighterLight.BLEND, false, false, FighterLight.MARK), "the face's mark pass: before the reset")
	check(skin.render_priority == 0 and not "stencil_mode" in skin.shader.code and skin.next_pass == null,
			"an opaque surface of set 1 keeps the default priority, no stencil, no redraw")
	var redraw := eye.next_pass as ShaderMaterial
	check(eye.render_priority == 0 and eye.shader == FighterLight.shader(FighterLight.OPAQUE) and not "stencil_mode" in eye.shader.code
			and redraw != null and redraw.shader == FighterLight.shader(FighterLight.OPAQUE, false, false, FighterLight.REDRAW)
			and redraw.render_priority == FighterLight.redraw_priority(true, 1), "an opaque surface of set 0: drawn again on the marks")
	var marks := fl.mats.filter(func(m: Dictionary) -> bool: return m.role == FighterLight.MARK)
	check(marks.size() == 1 and marks[0].sm == mark and _under_mask(mark), "the mark pass is bound and shaded (%d)" % marks.size())
	var again := fl.mats.filter(func(m: Dictionary) -> bool: return m.role == FighterLight.REDRAW)
	check(again.size() == 1 and again[0].sm == redraw and _under_mask(redraw), "the redraw is bound and shaded (%d)" % again.size())
	var sl := StageLights.new()
	sl.reset()
	fl.update(sl.block(1), 1.0, Vector3.ZERO, Vector3.ZERO)
	check(mark.get_shader_parameter("bg_on") == false, "no background: the mark writes the stencil alone")
	var t := PackedByteArray()
	t.resize(StageBackground.FLAG + 4)
	for i in 3:
		t.encode_float(StageBackground.ABOVE + 4 * i, [4.11, 0.74, 0.14][i])
	fl.background = StageBackground.new(t)
	fl.update(sl.block(1), 1.0, Vector3.ZERO, Vector3.ZERO)
	var bg := fl.background.uniforms()
	check(mark.get_shader_parameter("bg_on") == true and mark.get_shader_parameter("bg_above") == bg.bg_above
			and mark.get_shader_parameter("bg_split") == false and face.get_shader_parameter("bg_on") == null,
			"the background's colours go to the mark pass alone")
	mi.free()
	# the env passes: an additive weapon pass of section 1, a body pass of section 0 and a body pass blended Cd x As
	# (FighterRig.env_passes)
	var env_mesh := ArrayMesh.new()
	var env_names := ["weapon_env_9_none_s1", "fighter_env_7_none", "fighter_env_8_none_s1"]
	for k in env_names.size():
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(k, 0, 0), Vector3(k, 1, 0), Vector3(k + 1, 0, 0)])
		env_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var m := StandardMaterial3D.new()
		m.resource_name = env_names[k]
		env_mesh.surface_set_material(k, m)
	var env_mi := MeshInstance3D.new()
	env_mi.mesh = env_mesh
	var ex := {sc3_env = [{material = env_names[0], base = null, dest_alpha = false, scale = [1.0, 1.0], add = true, section = 1},
			{material = env_names[1], base = null, dest_alpha = false, scale = [1.0, 1.0], add = true},
			{material = env_names[2], base = null, dest_alpha = false, scale = [1.0, 1.0], add = false, mul = true,
			alpha_scale = 255.0 / 128.0, section = 1}]}
	FighterRig.env_passes(env_mi, ex, 0)
	# model.md 2.2 "The env pass's blend": a Cd x As pass (Night Terror's 0x89) is blended too and keeps its section's order
	check((env_mi.get_surface_override_material(2) as ShaderMaterial).render_priority == FighterLight.priority(1, true, 0),
			"a body's Cd x As env pass: P1's body in set 1")
	check((env_mi.get_surface_override_material(0) as ShaderMaterial).render_priority == FighterLight.priority(1, false, 0),
			"a weapon's late env pass: P1's weapon in set 1")
	check((env_mi.get_surface_override_material(1) as ShaderMaterial).render_priority == FighterLight.priority(0, true, 0)
			and FighterLight.priority(0, true, 0) < 0, "a body's env pass of section 0 (no section in old extras): with the opaque scene, P1's body in set 0")
	for k in env_names.size():
		env_mi.set_surface_override_material(k, null)   # the headless dummy renderer has no instance parameters of the env shader
	env_mi.free()


## Section 0 under the stage (model.md 2.2 "Draw sections"): the game draws buffer set 0 right after sc3_frame's background fill
## and before the stage, every section-0 draw writing z, so a section-0 blend lies over the background or the surfaces set 0 drew
## before it and hides the stage behind it.  FighterLight's SET0 redraw: a blend's mark pass writes the background's colour and
## the mark, the reset clears the marked pixels' z, each model draws its opaque section-0 surfaces again there before its blends.
## Regressions: the port blended over the stage (the transparent edges of hair and lashes showed the stage where the game shows the
## background); then over the background where a stage surface stood between the blend and an earlier model's surface
## (tests/render_section0.gd draws both).
func _set0_redraw() -> void:
	check([FighterLight.order(false, 0), FighterLight.order(false, 1), FighterLight.order(true, 0), FighterLight.order(true, 1)]
			== [4, 3, 2, 1], "set 0's order from the end: P1 weapon, P2 weapon, P1 body, P2 body")
	var blend := FighterLight.shader(FighterLight.BLEND).code
	var mark := FighterLight.shader(FighterLight.BLEND, false, false, FighterLight.MARK).code
	check(not "stencil_mode" in blend and "depth_draw_always" in blend and "ALPHA = a;" in blend and not "frame_background(" in blend,
			"the blend draws wherever its depth passes, writing its z")
	check("stencil_mode write, compare_always, 1;" in mark and "depth_draw_never" in mark and not "depth_draw_always" in mark
			and "c = frame_background(ray" in mark and "ALPHA = bg_on ? 1.0 : 0.0;" in mark and "discard" in mark
			and "sdw_level(" in mark and "blend_mix" in mark, "the mark writes the stencil and the background's colour, shaded, no z")
	var names := FighterLight.shader(FighterLight.BLEND, false, false, FighterLight.MARK).get_shader_uniform_list().map(func(u): return u.name)
	check(["bg_on", "bg_above", "bg_below", "bg_split", "bg_height", "cutoff"].all(func(n): return n in names),
			"the mark's uniforms: the background's and the alpha test (%s)" % [names])
	for kind in [FighterLight.OPAQUE, FighterLight.MASK]:
		var redraw := FighterLight.shader(kind, true, false, FighterLight.REDRAW).code
		check("stencil_mode read, compare_equal, 1;" in redraw and "depth_draw_always, blend_mix" in redraw and "ALPHA = 1.0;" in redraw
				and "cull_back" in redraw and "sdw_level((INV_VIEW_MATRIX" in redraw and ("discard" in redraw) == (kind == FighterLight.MASK),
				"kind %d's redraw: on the marks, its colour whole and its z, shaded at its point" % kind)
		check(not "stencil_mode" in FighterLight.shader(kind).code, "kind %d draws no stencil" % kind)
	var reset := FighterLight.RESET_SHADER
	check("stencil_mode read, compare_equal, 1;" in reset and "depth_test_inverted" in reset and "depth_draw_always" in reset
			and "DEPTH = 0.0;" in reset and "ALPHA = 0.0;" in reset, "the reset: the marked pixels' z back to nothing, the colour kept")
	var rp := FighterLight.reset_pass()
	check((rp.material_override as ShaderMaterial).render_priority == FighterLight.RESET_PRIORITY and rp.extra_cull_margin > 1000.0,
			"the reset quad covers the screen at its priority")
	rp.free()
	for k in [FighterLight.ADD, FighterLight.SUB, FighterLight.MUL]:
		check(FighterLight.shader(k, false, false, FighterLight.MARK) == FighterLight.shader(k)
				and FighterLight.shader(k, false, false, FighterLight.REDRAW) == FighterLight.shader(k), "kind %d: no mark, no redraw" % k)
	check(FighterLight.shader(FighterLight.BLEND, false, true, FighterLight.MARK) == FighterLight.shader(FighterLight.BLEND, false, true)
			and FighterLight.shader(FighterLight.OPAQUE, false, true, FighterLight.REDRAW) == FighterLight.shader(FighterLight.OPAQUE, false, true)
			and FighterLight.shader(FighterLight.BLEND, false, false, FighterLight.REDRAW) == FighterLight.shader(FighterLight.BLEND),
			"a late draw has no mark and no redraw, a blend no redraw")


func _bind() -> void:
	var path := "res://assets/fighter_0008.glb"
	if not ResourceLoader.exists(path):
		print("binding test skipped (no %s)" % path)
		return
	var f := (load(path) as PackedScene).instantiate()
	var armed := WeaponAttach.default_path(path) != "" and WeaponAttach.attach_default(f, path)
	var root: Node = f if f.name == "fighter" else f.find_child("fighter", true, false)
	var ops: Dictionary = root.get_meta("extras", {}).get("sc3_light", {}).get("materials", {})
	check(not ops.is_empty(), "the fighter glb carries extras.sc3_light")
	var fl := FighterLight.new()
	var n := fl.bind(f, ops)
	check(n > 0, "lit materials bound (%d)" % n)
	var blends := 0
	var late := 0
	var culled := 0
	var marks := 0
	var redraws := 0
	for lit in fl.mats:
		var sm := lit.sm as ShaderMaterial
		var sh := sm.shader
		for c in [false, true]:
			if sh == FighterLight.shader(FighterLight.BLEND, c):
				blends += 1
				check(sm.next_pass != null and (sm.next_pass as ShaderMaterial).shader == FighterLight.shader(FighterLight.BLEND, c, false, FighterLight.MARK),
						"a section-0 blend marks its pixels")
			elif sh == FighterLight.shader(FighterLight.BLEND, c, true):
				blends += 1
				late += 1
		marks += int(lit.role == FighterLight.MARK)
		redraws += int(lit.role == FighterLight.REDRAW)
		if lit.role == FighterLight.REDRAW:
			check(sm.render_priority == FighterLight.redraw_priority(lit.at == FighterLight.AT_BODY, 0), "a redraw at its model's place")
		var cut := "cull_back" in (lit.sm as ShaderMaterial).shader.code
		check(cut == FighterLight.culled(lit.op), "a material is culled as its flag says")
		culled += int(cut)
	check(blends > 0, "the alpha-blended textures (eyebrows, lashes, hair) keep their blend (%d)" % blends)
	var late_ops := 0
	for lit in fl.mats:
		if int(lit.op.get("section", 0)) != 0 and int(lit.kind) == FighterLight.BLEND:
			late_ops += 1
	check(late > 0 and late == late_ops, "the blends of the draw sections 1 / 2 take the late shader (%d of %d)" % [late, late_ops])
	check(marks == blends - late, "every section-0 blend has its mark (%d of %d; 0008 has none)" % [marks, blends - late])
	var early_solid := fl.mats.filter(func(m: Dictionary) -> bool:
		return m.role == FighterLight.DRAW and int(m.op.get("section", 0)) == 0 and int(m.kind) in [FighterLight.OPAQUE, FighterLight.MASK]).size()
	check(redraws == early_solid and redraws > 0, "the opaque surfaces of set 0 are drawn again on the marks (%d of %d)" % [redraws, early_solid])
	# model.md 2.2 "Back-face culling": 0008's draws use the tables 0 / 2 alone (op 1 args 0x01 .. 0x03, 0x41 .. 0x43)
	check(culled == 0, "none of 0008's materials is culled (%d of %d)" % [culled, fl.mats.size()])
	var shaded := fl.mats.filter(func(m: Dictionary) -> bool:
		return FighterLight.SHADED.has(int(m.kind)) or m.role == FighterLight.REDRAW)
	var masked := fl.mats.filter(func(m: Dictionary) -> bool: return _under_mask(m.sm))
	check(shaded.size() > 0 and masked == shaded,
			"the blended materials and the redraws shade themselves under the shadow mask, no other (%d of %d)" % [masked.size(), shaded.size()])
	# the half vector's point (FUN_001041f8): the body at its slot 1, a weapon's rigid part at its own node
	var at := {}
	for lit in fl.mats:
		at[lit.at] = int(at.get(lit.at, 0)) + 1
		check(bool((lit.sm as ShaderMaterial).get_shader_parameter("spec_at_node")) == (lit.at == FighterLight.AT_NODE),
				"spec_at_node follows the material's point")
	check(at.get(FighterLight.AT_BODY, 0) > 0, "the body's materials take the body's point (%s)" % at)
	if armed:
		check(at.get(FighterLight.AT_NODE, 0) > 0, "the weapon's rigid parts take their own node (%s)" % at)
	var sl := StageLights.new()
	sl.reset()
	fl.update(sl.block(1), 1.0, Vector3(0, 1, 0), Vector3(0.3, 1.2, 0))
	for lit in fl.mats:
		var want := Vector3(0.3, 1.2, 0) if lit.at == FighterLight.AT_WEAPON else Vector3(0, 1, 0)
		check((lit.sm as ShaderMaterial).get_shader_parameter("spec_point") == want, "update gives each material its point")
	# regression: update computes the constants once per op (the draw and its mark / redraw passes share it); every material
	# must still take its own op's, not another's
	var sets := {}
	var uses := {}
	for lit in fl.mats:
		var k := FighterLight.constants(lit.op, sl.block(1), 1.0)
		sets[k] = true
		uses[lit.op] = int(uses.get(lit.op, 0)) + 1
		for p in k:
			check((lit.sm as ShaderMaterial).get_shader_parameter(p) == k[p], "update gives each material its own op's %s" % p)
	check(sets.size() >= 2 and uses.values().max() >= 2, "the materials hold several ops, one shared (%d sets, %d uses at most)"
			% [sets.size(), uses.values().max()])
	f.free()


## model.md 2.2 "Back-face culling": regression, the port culled every draw with op 1's arg bit 0x40 (tables 2 and 3) and none of
## table 1's.  Rock (a5 0050) culls his fur alone: +0x2410's draws 53 / 54 / 57 / 58 (arg 0x21, table 1) and 56 (0x61, table 3);
## his cape fringe +0x2290 (0x41, table 2) is drawn on both sides.
func _rock_cull() -> void:
	var path := "res://assets/fighter_0050.glb"
	if not ResourceLoader.exists(path):
		print("Rock's cull test skipped (no %s)" % path)
		return
	var f := (load(path) as PackedScene).instantiate()
	var root: Node = f if f.name == "fighter" else f.find_child("fighter", true, false)
	var ops: Dictionary = root.get_meta("extras", {}).get("sc3_light", {}).get("materials", {})
	var got := []
	for name in ops:
		if FighterLight.culled(ops[name]):
			got.append(name)
	got.sort()
	check(got == ["body_tex_2410", "body_tex_2410_l1"], "Rock's culled materials are his fur's: %s" % [got])
	check(ops.has("body_tex_2290") and not FighterLight.culled(ops["body_tex_2290"]), "his cape fringe keeps both sides")
	# two of his blends are drawn in section 0 (of the viewer's 168 fighter files only Rock's 0050 .. 0055 and 0176 have such)
	var fl := FighterLight.new()
	fl.bind(f, ops, 1)
	var marks := 0
	for m in fl.mats:
		if m.role == FighterLight.MARK:
			marks += 1
			check(int(m.op.get("section", 0)) == 0 and (m.sm as ShaderMaterial).render_priority == FighterLight.MARK_PRIORITY,
					"a mark pass of section 0, before the reset")
	check(marks == 2, "Rock's two section-0 blends mark their pixels (%d)" % marks)
	f.free()


## The untextured draws (docs/formats/model.md 2.2 "Untextured draws": a texture pointer with ALPHA_1 / TEST_1 and no TEX0, TME off):
## regression, they had no material and Godot drew its default one, a pale opaque sheet over Siegfried's shins.
func _untextured() -> void:
	var w := FighterLight.white()
	check(w == FighterLight.white() and w.get_width() == 1 and w.get_image().get_pixel(0, 0) == Color.WHITE, "one shared white texel")
	var mat := StandardMaterial3D.new()
	mat.resource_name = "body_state_2890"
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	var fl := FighterLight.new()
	check(fl.bind(mi, {"body_state_2890": {program = 1, section = 0}}) == 1, "the untextured material is bound")
	var sm := mi.get_surface_override_material(0) as ShaderMaterial
	check(sm != null and sm.get_shader_parameter("tex") == w, "it samples the white texel")
	check(int(fl.mats[0].kind) == FighterLight.BLEND and "ALPHA = a;" in sm.shader.code, "ALPHA 0x44 blends by the vertex alpha")
	mi.free()
	var path := "res://assets/fighter_0044.glb"
	if not ResourceLoader.exists(path):
		print("untextured glb test skipped (no %s)" % path)
		return
	var f := (load(path) as PackedScene).instantiate()
	var root: Node = f if f.name == "fighter" else f.find_child("fighter", true, false)
	var ops: Dictionary = root.get_meta("extras", {}).get("sc3_light", {}).get("materials", {})
	var states := 0
	var bare := 0
	for node in f.find_children("*", "MeshInstance3D", true, false):
		var m := (node as MeshInstance3D).mesh
		for k in m.get_surface_count():
			var sm3 := m.surface_get_material(k) as BaseMaterial3D
			bare += int(sm3 == null)
			if sm3 and sm3.resource_name.begins_with("body_state_"):
				states += 1
				check(ops.has(sm3.resource_name) and sm3.albedo_texture == null, "%s is lit and has no texture" % sm3.resource_name)
	check(states > 0 and bare == 0, "fighter_0044's shin layers have their state materials (%d), no surface is bare" % states)
	f.free()


## The two mip-mapped fighter descriptors (a5/0086 and 0266 +0x2b10, TEX1 0xfe700000124): regression, their level 1 (MIPTBP1_1) was
## not converted and they sampled the base level at every depth.  A material whose op carries `mip` gets a texture whose level 1 is
## the game's and the TEX1 fields; another keeps its texture and NONE; two meshes of one material share the chain.
func _mips() -> void:
	var base := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	base.fill(Color.RED)
	var lv := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	lv.fill(Color.GREEN)
	var png := Marshalls.raw_to_base64(lv.save_png_to_buffer())
	var root := Node3D.new()
	var mats := {}
	for name in ["body_tex_2b10", "body_tex_2b20"]:
		var mat := StandardMaterial3D.new()
		mat.resource_name = name
		mat.albedo_texture = ImageTexture.create_from_image(base)
		mats[name] = mat
	for name in ["body_tex_2b10", "body_tex_2b10", "body_tex_2b20"]:
		var am := ArrayMesh.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(0, mats[name])
		var mi := MeshInstance3D.new()
		mi.mesh = am
		root.add_child(mi)
	var fl := FighterLight.new()
	var ops := {"body_tex_2b10": {program = 1, section = 0, mip = {k = -1.5625, lcm = 0, mmin = 4, l = 0, levels = [png]}},
			"body_tex_2b20": {program = 1, section = 0}}
	check(fl.bind(root, ops) == 2, "two lit materials")
	var sm: Array = root.get_children().map(func(m: MeshInstance3D) -> ShaderMaterial: return m.get_surface_override_material(0))
	check(sm[0] == sm[1], "one material for its two meshes")
	var tex := sm[0].get_shader_parameter("tex") as Texture2D
	var img := tex.get_image() if tex else null
	var at := img.get_mipmap_offset(1) if img and img.has_mipmaps() else -1
	check(at > 0 and img.get_data().slice(at, at + 4) == PackedByteArray([0, 255, 0, 255]), "level 1 is the game's (green)")
	check(sm[0].get_shader_parameter("mip") == Vector4(-1.5625, 1, 1, 1), "the TEX1 fields: K -1.5625, MXL 1, rounded, L 0")
	check(sm[2].get_shader_parameter("tex") == mats["body_tex_2b20"].albedo_texture and sm[2].get_shader_parameter("mip") == StageMips.NONE,
			"a material without levels keeps its texture and the base level")
	# the material itself takes them (the env passes over it read its base level as drawn, FighterRig.env_passes), once
	check(mats["body_tex_2b10"].albedo_texture == tex and StageMips.of(mats["body_tex_2b10"]) == Vector4(-1.5625, 1, 1, 1),
			"the material carries the chain and the TEX1 fields")
	check(StageMips.apply_ops(root, ops) == 0 and mats["body_tex_2b10"].albedo_texture == tex, "a second bind keeps the chain")
	root.free()
	var path := "res://assets/fighter_0086.glb"
	if not ResourceLoader.exists(path):
		print("0086's mip test skipped (no %s)" % path)
		return
	var f := (load(path) as PackedScene).instantiate()
	var froot: Node = f if f.name == "fighter" else f.find_child("fighter", true, false)
	var fops: Dictionary = froot.get_meta("extras", {}).get("sc3_light", {}).get("materials", {})
	var fl2 := FighterLight.new()
	fl2.bind(f, fops)
	var mipped := fl2.mats.filter(func(m: Dictionary) -> bool: return m.op.has("mip"))
	var owners := fops.keys().filter(func(n: String) -> bool: return (fops[n] as Dictionary).get("mip") is Dictionary)
	check(owners.size() == 1, "0086's levels ride once, in one material's op (%d)" % owners.size())
	check(mipped.size() > 0 and mipped.all(func(m: Dictionary) -> bool:
			return (m.sm as ShaderMaterial).get_shader_parameter("mip") == Vector4(-1.5625, 1, 1, 1)),
			"0086's +0x2b10 samples its own level 1 (%d materials)" % mipped.size())
	for m in mipped:
		var img2 := ((m.sm as ShaderMaterial).get_shader_parameter("tex") as Texture2D).get_image()
		var want := StageMips.decode(fops[owners[0]].mip)[0].get_data()
		var off := img2.get_mipmap_offset(1)
		check(img2.get_data().slice(off, off + want.size()) == want, "its level 1 is the game's")
	f.free()


## The draws after an op 8 (program 5: program 0's micro-code with the UV offset kept, the run-time tables) light as program 0,
## and their material's `uv_offset` steps as FUN_00108bc8 (StageTex.uv_step) x the UV scale: regression, program 5 was lit as
## program 1 and Night Terror's wing flames (a5/0592 .. 0597, an 8 x 8 sprite sheet at 16 frames a second) showed cell 0 alone.
func _uv_animation() -> void:
	for p in [FighterLight.UV_PROGRAM, FighterLight.UV_PROGRAM + FighterLight.NO_FOG]:
		check(FighterLight.lighting(p) == 0, "program %d lights as program 0 (%d)" % [p, FighterLight.lighting(p)])
	var mat := StandardMaterial3D.new()
	mat.resource_name = "weapon_tex_790__add"
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	var fl := FighterLight.new()
	var uv := {mode = StageTex.UV_SHEET, cols = 8, values = [0.0, 64.0, 16.0], scale = [0.125, 0.125]}
	check(fl.bind(mi, {"weapon_tex_790__add": {program = 5, section = 1, uv = uv}}) == 1 and fl.anims.size() == 1,
			"the animated material is bound with its animation")
	var sm := mi.get_surface_override_material(0) as ShaderMaterial
	check(sm != null and "UV += uv_offset;" in sm.shader.code, "the shader adds the offset")
	check(float(sm.get_shader_parameter("alpha_scale")) == 1.0, "a texture of the 0x80 scaling keeps its alpha")
	var wide := MeshInstance3D.new()
	wide.mesh = am.duplicate()
	(wide.mesh as ArrayMesh).surface_set_material(0, mat.duplicate())
	wide.mesh.surface_get_material(0).resource_name = "weapon_tex_690__add"
	var fw := FighterLight.new()
	fw.bind(wide, {"weapon_tex_690__add": {program = 5, section = 1, alpha_scale = 255.0 / 128.0}})
	var wsm := wide.get_surface_override_material(0) as ShaderMaterial
	check(is_equal_approx(float(wsm.get_shader_parameter("alpha_scale")), 255.0 / 128.0)
			and "t.a * alpha_scale * va" in wsm.shader.code, "a wide texture's alpha is scaled by 255 / 128 (As up to 1.99)")
	wide.free()
	var dt := 1.0 / 60.0
	var want := {0: Vector2.ZERO, 4: Vector2(0.125, 0.0), 8: Vector2(0.25, 0.0), 28: Vector2(0.875, 0.0), 34: Vector2(0.125, 0.125)}
	for f in 35:
		fl.step_uv(dt)                            # frame f shows cell int(16 f dt) (t steps after the offset is taken)
		if want.has(f):
			var got: Vector2 = sm.get_shader_parameter("uv_offset")
			check(got.is_equal_approx(want[f]), "frame %d: offset %s, want %s" % [f, got, want[f]])
	mi.free()


## The viewer's --light=off (Godot's shading, no lit shader): the glb materials take the lit shader's blend and depth on
## per-instance copies: a GS blend its blend mode with plain alpha, a late blend plain alpha without z (a section-0 blend keeps the
## importer's depth pre-pass), a wide texture its albedo alpha x 255 / 128 and a culled draw its back faces dropped; regression:
## Night Terror's wings drew their flames (weapon_tex_690__add, culled) in the importer's blend (a depth pre-pass, MIX) at half
## their alpha, both sides, behind the depth pre-pass of the section-1 sheet over them (weapon_tex_610).
func _unlit() -> void:
	var pre := BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS     # the importer's glTF BLEND
	var surfaces := [["weapon_tex_690__add", pre], ["body_tex_30", BaseMaterial3D.TRANSPARENCY_DISABLED],
			["weapon_tex_610__sub_l1", pre], ["body_tex_40", BaseMaterial3D.TRANSPARENCY_DISABLED], ["weapon_tex_610", pre],
			["body_tex_50", pre], ["weapon_env_910_710", pre]]
	var am := ArrayMesh.new()
	for k in surfaces.size():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat := StandardMaterial3D.new()
		mat.resource_name = surfaces[k][0]
		mat.transparency = surfaces[k][1]
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED                # the exporter's double-sided materials
		am.surface_set_material(k, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	var ops := {"weapon_tex_690__add": {program = 1, section = 1, culled = true, alpha_scale = 255.0 / 128.0},
			"body_tex_30": {program = 1, section = 0, culled = false}, "body_tex_40": {program = 1, section = 0, culled = true},
			"weapon_tex_610": {program = 5, section = 1, culled = true}, "body_tex_50": {program = 2, section = 0}}
	check(FighterLight.new().unlit(mi, ops) == 4, "the add, the sub, the culled opaque and the late blend surface get a copy")
	var got := func(k: int) -> StandardMaterial3D: return mi.get_surface_override_material(k) as StandardMaterial3D
	var add: StandardMaterial3D = got.call(0)
	check(add != null and add.blend_mode == BaseMaterial3D.BLEND_MODE_ADD and add.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA
			and add.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY, "Cs x As + Cd: Godot's ADD with plain alpha, no z")
	check(add != null and is_equal_approx(add.albedo_color.a, 255.0 / 128.0), "a wide texture's alpha x 255 / 128 (As up to 1.99)")
	check(add != null and add.cull_mode == BaseMaterial3D.CULL_BACK, "a culled draw drops its back faces as the lit shader's cull_back")
	var sub: StandardMaterial3D = got.call(2)
	check(sub != null and sub.blend_mode == BaseMaterial3D.BLEND_MODE_SUB and sub.albedo_color.a == 1.0
			and sub.cull_mode == BaseMaterial3D.CULL_DISABLED, "a layer copy's suffix (_l1 after __sub) blends too, at its own alpha")
	check(got.call(1) == null, "an opaque material without a scale or culling is left alone")
	var body: StandardMaterial3D = got.call(3)
	check(body != null and body.cull_mode == BaseMaterial3D.CULL_BACK and body.blend_mode == BaseMaterial3D.BLEND_MODE_MIX
			and body.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "an opaque culled draw stays opaque, its back faces dropped")
	var late: StandardMaterial3D = got.call(4)
	check(late != null and late.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and late.blend_mode == BaseMaterial3D.BLEND_MODE_MIX
			and late.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY, "a section-1 blend writes no z (no depth pre-pass)")
	check(got.call(5) == null, "a section-0 blend keeps the importer's depth pre-pass (no mark or redraw pass to pair its z with)")
	check(got.call(6) == null, "a blend without an op (no lit material) keeps the importer's")
	var own := am.surface_get_material(0) as StandardMaterial3D
	check(own.blend_mode == BaseMaterial3D.BLEND_MODE_MIX and own.albedo_color.a == 1.0 and own.cull_mode == BaseMaterial3D.CULL_DISABLED
			and own.transparency == pre, "the glb's shared material stays")
	check(FighterLight.new().unlit(mi, ops) == 0 and is_equal_approx(add.albedo_color.a, 255.0 / 128.0),
			"a second call changes nothing (the scale is not applied twice)")
	check(not FighterLight.gs_blend(am.surface_get_material(1)), "gs_blend leaves a material without a GS blend")
	mi.free()


## The alpha test under --light=off (the op's `above`, TEST_1 0x5002d: As > 2): an alpha-tested material's is the glb's cutoff,
## 3 / 128 (tools/sc3_gltf.py `gs_material_params`), Godot's own; a blend's, which neither glTF nor BaseMaterial3D holds, takes
## StageMips.godot's copy with the test's line, a section-0 one in the importer's depth pre-pass, a late one's plain alpha, a
## wide texture's on As / 128 (its alpha scale in the colour).  Regression: a blend's test was left out.
func _unlit_alpha_test() -> void:
	var pre := BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	var ops := {"body_tex_10": {program = 1, section = 0, above = 2.0}, "body_tex_20": {program = 1, section = 0, above = 2.0},
			"body_tex_30": {program = 1, section = 1, above = 2.0, culled = true},
			"weapon_tex_40__add": {program = 1, section = 2, above = 2.0, alpha_scale = 255.0 / 128.0},
			"body_tex_50": {program = 1, section = 1}}
	var am := ArrayMesh.new()
	for n: String in ops:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat := StandardMaterial3D.new()
		mat.resource_name = n
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if n == "body_tex_10" else pre
		mat.alpha_scissor_threshold = 3.0 / 128.0
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		am.surface_set_material(am.get_surface_count() - 1, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	check(FighterLight.new().unlit(mi, ops) == 4, "the three tested blends and the late blend get a copy")
	var got := range(ops.size()).map(func(s: int) -> Material: return mi.get_surface_override_material(s))   # held past mi.free()
	check(got[0] == null, "an alpha-tested draw keeps its glb material and cutoff")
	check(got[4] is StandardMaterial3D, "a blend without a test: Godot's own copy")
	var want := [[1, "depth_prepass_alpha", "cull_disabled", 1.0], [2, "blend_mix", "cull_back", 1.0], [3, "blend_add", "cull_disabled", 255.0 / 128.0]]
	for w: Array in want:
		var sm := got[w[0]] as ShaderMaterial
		var modes := sm.shader.code.get_slice("\n", 2) if sm else ""
		check(sm != null and sm.shader.code.contains(StageMips.ALPHA_TEST) and sm.get_shader_parameter("cutoff") == 3.0 / 128.0
				and sm.get_shader_parameter("mip") == StageMips.NONE, "surface %d: drops As <= 2" % w[0])
		check(w[1] in modes and w[2] in modes and ("depth_prepass_alpha" in modes) == (w[0] == 1), "surface %d: %s" % [w[0], modes])
		check(sm != null and is_equal_approx((sm.get_shader_parameter("albedo") as Color).a, w[3]), "surface %d: its alpha scale" % w[0])
	mi.free()


## The billboard nodes (modifier op 0xc0, docs/formats/model.md 3.2 "Modifier programs"; Abyss's aura, Inferno's flames, Night
## Terror's wing flames): a surface whose vertices stand at their node's origin with their own positions in CUSTOM0 keeps that
## channel through DrawLayers.split and StageGlow's pass instances, its materials (the drawn one and StageGlow's alpha passes) turn
## it to the camera (`billboard`, BILLBOARD_GLSL), its instance's cull margin reaches its farthest vertex, and the basis is the
## game's (FUN_00106af8: z to the eye, x = up x z, y = z x x; a rotation, not a mirror).  Regression: the exporter baked the node
## on its bone's bind frame, so Abyss's aura (a dish behind his chest) stood beside him and turned with his chest.
func _billboard() -> void:
	var own := PackedFloat32Array(BILLBOARD_OWN)
	var root := _billboard_root()
	var mi := root.get_child(0) as MeshInstance3D
	check(DrawLayers.split(root) == 1, "the aura is a layer")
	var layer := mi.get_child(0) as MeshInstance3D
	var fmt: int = layer.mesh.surface_get_format(0)
	check((fmt >> Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) & Mesh.ARRAY_FORMAT_CUSTOM_MASK == Mesh.ARRAY_CUSTOM_RGBA_FLOAT
			and layer.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == own, "the layer keeps CUSTOM0 as floats")
	var ops := {"body_tex_10": {program = 1, section = 0}, "body_tex_1a90__sub": {program = 5, section = 1, billboard = true}}
	var light := FighterLight.new()
	light.bind(root, ops, 0)
	var sm := layer.get_surface_override_material(0) as ShaderMaterial
	var body := mi.get_surface_override_material(0) as ShaderMaterial
	check(sm != null and bool(sm.get_shader_parameter("billboard")) and "billboard_vertex(VERTEX, CUSTOM0.xyz" in sm.shader.code
			and FighterLight.BILLBOARD_TOKEN not in sm.shader.code, "the aura's material turns it to the camera")
	check(sm != null and "source_color" not in sm.shader.code, "the lit aura writes the frame buffer's values (GammaFrame decodes)")
	check(body != null and not bool(body.get_shader_parameter("billboard")), "the body's does not")
	check(is_equal_approx(layer.extra_cull_margin, Vector3(0, 1.5, -0.5).length()) and mi.extra_cull_margin == 0.0,
			"the aura's instance reaches its farthest vertex (%f)" % layer.extra_cull_margin)
	var g := StageGlow.from_filters([{"type": 1, "cfg": [30, 40, 72, 2], "params": [0.0, 0.0, 1.0]}])
	check(g.mark_model(root, light, 0) == 2, "a low AREF marks both")
	var passes := layer.get_children().filter(func(c: Node) -> bool: return c.has_meta(StageGlow.PASS_META))
	check(passes.size() == 2, "two pass instances on the aura")
	for c: MeshInstance3D in passes:
		var pm := c.material_override as ShaderMaterial
		check(bool(pm.get_shader_parameter("billboard")) and "billboard_vertex(VERTEX, CUSTOM0.xyz" in pm.shader.code
				and FighterLight.BILLBOARD_TOKEN not in pm.shader.code, "its alpha pass stands where it draws")
		check(c.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == own and c.extra_cull_margin == layer.extra_cull_margin,
				"its pass instance keeps CUSTOM0 and the margin")
	root.free()
	# the basis: z to the eye, x across the camera's up, a rotation
	var at := Vector3(0.5, 1.0, -2.0)
	var eye := Vector3(3.0, 2.0, 4.0)
	var up := Vector3(0.1, 1.0, 0.2).normalized()
	var b := StageAnim.billboard_basis(at, eye, up)
	check(b.z.is_equal_approx((eye - at).normalized()) and absf(b.x.dot(up)) < 1e-6 and absf(b.x.dot(b.z)) < 1e-6
			and is_equal_approx(b.determinant(), 1.0) and b.is_equal_approx(b.orthonormalized()),
			"z faces the eye, x lies across the up, a rotation: %s" % b)
	check(b.y.dot(up) > 0.0, "y leans to the camera's up")


## The vertices' own places (CUSTOM0, RGBA float) of `_billboard_root`'s aura triangle.
const BILLBOARD_OWN := [0.0, 0.0, -1.0, 0.0, 1.0, 0.0, -1.0, 0.0, 0.0, 1.5, -0.5, 0.0]


## A fighter's mesh "body" under a Node3D: a body surface (body_tex_10, opaque) and an aura surface (body_tex_1a90__sub, its
## three vertices at the node's origin (0, 1, 0), their own places in CUSTOM0, BILLBOARD_OWN), each its own glb material.
static func _billboard_root() -> Node3D:
	var am := ArrayMesh.new()
	var tex := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	var custom := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	for n in ["body_tex_10", "body_tex_1a90__sub"]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		var bb: bool = n.ends_with("__sub")
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0)]) if bb \
				else PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		if bb:
			arr[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array(BILLBOARD_OWN)
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, custom if bb else 0)
		var m := StandardMaterial3D.new()
		m.resource_name = n
		m.albedo_texture = tex
		if bb:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		am.surface_set_material(am.get_surface_count() - 1, m)
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.name = "body"
	mi.mesh = am
	root.add_child(mi)
	return root


## The billboard nodes in Godot's own pipeline (the viewer's --light=off, `FighterLight.unlit`): the aura's surface takes
## `unlit_billboard`'s material (the glb material's texture, decoded, and colour, the alpha times the op's scale, unshaded, its
## GS blend and culling, the vertex turned by `billboard_vertex`), one per glb material, its instance the margin of its farthest
## vertex; the body's opaque surface keeps its glb material.  Regression: under --light=off the aura's and the flames' vertices stood at their
## node's origin, so none of them was seen.
func _unlit_billboard() -> void:
	var root := _billboard_root()
	var mi := root.get_child(0) as MeshInstance3D
	var aura := mi.mesh.surface_get_material(1) as BaseMaterial3D
	aura.albedo_color = Color(0.5, 0.25, 1.0, 0.75)
	var ops := {"body_tex_10": {program = 1, section = 0},
			"body_tex_1a90__sub": {program = 5, section = 1, billboard = true, alpha_scale = 2.0}}
	check(FighterLight.new().unlit(root, ops) == 1, "the aura's surface alone is given a material")
	var sm := mi.get_surface_override_material(1) as ShaderMaterial
	check(mi.get_surface_override_material(0) == null, "the body keeps its glb material")
	check(sm != null and "VERTEX = billboard_vertex(VERTEX, CUSTOM0.xyz, MODEL_MATRIX, INV_VIEW_MATRIX);" in sm.shader.code
			and FighterLight.BILLBOARD_TOKEN not in sm.shader.code, "the aura's material turns it to the camera")
	var modes := sm.shader.code.get_slice("\n", 2) if sm else ""
	check(modes.begins_with("render_mode") and "blend_sub" in modes and "cull_disabled" in modes and "unshaded" in modes,
			"unshaded (program 5) in the aura's GS blend, both sides drawn: %s" % modes)
	check("source_color" in sm.shader.code, "its texture decoded as Godot's materials' (no GammaFrame under --light=off)")
	# read at the GS's level as the lit shader reads it (TEX1 0x61: the base level), its alpha times ALPHA's start (the
	# instance's transparency) as Godot's materials; regression: Godot's level, trilinear
	check("textureLod(tex, UV, gs_lod(-VERTEX.z, mip))" in sm.shader.code and StageMips.GLSL in sm.shader.code
			and sm.get_shader_parameter("mip") == StageMips.NONE, "the texture at the GS's level: the base level")
	check("ALPHA *= albedo.a * t.a;" in sm.shader.code, "its alpha times ALPHA's start")
	check(sm != null and sm.get_shader_parameter("tex") == aura.albedo_texture
			and (sm.get_shader_parameter("albedo") as Color).is_equal_approx(Color(0.5, 0.25, 1.0, 1.5)),
			"the glb material's texture and colour, the alpha times its scale")
	check(is_equal_approx(mi.extra_cull_margin, Vector3(0, 1.5, -0.5).length()),
			"the instance reaches the aura's farthest vertex (%f)" % mi.extra_cull_margin)
	check(FighterLight.new().unlit(root, ops) == 0 and mi.get_surface_override_material(1) == sm, "a second call changes nothing")
	var culled := ops.duplicate(true)
	culled["body_tex_1a90__sub"]["culled"] = true
	var root2 := _billboard_root()
	FighterLight.new().unlit(root2, culled)
	var sm2 := (root2.get_child(0) as MeshInstance3D).get_surface_override_material(1) as ShaderMaterial
	check(sm2 != null and "cull_back" in sm2.shader.code and "cull_disabled" not in sm2.shader.code,
			"a culled draw's back faces are dropped")
	var root3 := _billboard_root()
	FighterLight.new().unlit(root3, ops)
	check(((root3.get_child(0) as MeshInstance3D).get_surface_override_material(1) as ShaderMaterial).shader == sm.shader,
			"one shader per kind and culling")
	for r in [root, root2, root3]:
		r.free()


## tests/render_state.gd's side and depth pictures (`_flat`, `_depth`) of `_billboard_root` split and bound as a state's
## fighter is: in the side picture the add / sub draws (`add_sub_of`: the aura's layer, a sub blend, a plain add layer, an env
## pass bound to add: each changes the pixel behind it, the surface there owns the pixel) draw nothing, the body, a multiplying
## layer, opaque env passes and a glb layer without an op the side colour's StandardMaterial3D that drops the faces their own
## material drops (`_cull_of`: the lit shader's both sides, a culled op's and a culled env pass's back faces, the glb
## material's own mode; the body's two opaque surfaces, one culled, each their own, their lit materials kept and given back
## alike after a second side picture and a depth picture, and after a depth picture alone), an alpha-blended and an alpha-tested layer a copy of
## their lit shader in the side's colour (`_side_layer`: their uniforms and render priority, the alpha test's cutoff, the
## blend's alpha 1 from As BLEND_CUT on and 0 below, a section-0 blend's z written as its lit draw's and none of its passes);
## in the depth picture the aura (section 1: the game
## writes no z for it, model.md 2.2 "Draw sections") draws nothing, the body and the section-0 layers their depth, each surface
## without the faces its own draw drops (`_depth_culls`), an alpha-tested one where its test passes (`_depth_mask`); the env passes of sections 1 / 2 write
## no z either; a billboard of section 0 (none on the DVD) is turned in the depth picture; the own materials come back; the
## port pictures' alpha pass (`_cover`) draws nothing of the add / sub draws (`add_sub_of`: the aura, a plain add layer
## without an op entry, an env pass bound to add) and the body, a multiplying layer, an alpha-blended layer and an opaque env
## pass in their own materials, which come back after it, and the port picture keeps its colours with that pass's alpha
## (`_take_alpha`).
## Regression: the billboards' vertices stood at their node's origin in both pictures, the depth pictures held the section-1
## layers, the side pictures drew the add / sub draws' whole sheets (the billboards', then the others') and the alpha-tested and
## alpha-blended layers' whole sheets, which took the other fighter's pixels behind them (a copy that discarded a blend's
## fragments below the cut took a section-0 blend's pixels behind its own faint fragments), and the port pictures' alpha came
## from Godot's blend_add / blend_sub (the add layers over the empty frame 255: the flames, Night
## Terror's wing; the add env passes' half-covered base pixels 255; the surface behind a sub layer below 255), and the side
## colour's and the depth pictures' materials dropped the back faces the lit shader draws (port alpha 255 and no side past the
## fighter's edges; the depth of what lies behind them, or none), and an alpha-tested layer wrote its whole sheet's depth, the
## holes of its texture too (a section-0 blend with a test, Rock's, the last of them).
func _state_pictures() -> void:
	var root := _billboard_root()
	var mi := root.get_child(0) as MeshInstance3D
	var am := mi.mesh as ArrayMesh
	var tex := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	for n in ["body_tex_20__add", "body_tex_30__mul", "body_tex_40", "body_env_a", "body_env_o", "body_tex_50", "body_tex_60",
			"body_tex_70", "body_env_oc", "body_tex_90", "body_tex_80", "body_tex_a0"]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m := StandardMaterial3D.new()
		m.resource_name = n
		m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # every layer of its own, as the DVD's env passes
		if n in ["body_tex_50", "body_tex_80"]:              # an alpha test, the second one's op culled
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 3.0 / 128.0          # the glb's alphaCutoff; the lit draw takes its op's `above`
		elif n == "body_tex_70":                             # the body's second opaque surface, culled
			m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		elif n == "body_tex_90":                             # a layer without an op: its glb material, both sides
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		am.surface_set_material(am.get_surface_count() - 1, m)
	DrawLayers.split(root)
	var layers := {}                                         # glb material name -> its layer
	for c in mi.get_children():
		var l := c as MeshInstance3D
		if l != null and l.mesh != null and l.mesh.get_surface_count() == 1:
			layers[l.mesh.surface_get_material(0).resource_name] = l
	var layer := layers.get("body_tex_1a90__sub") as MeshInstance3D
	var ops := {"body_tex_10": {program = 1, section = 0}, "body_tex_1a90__sub": {program = 5, section = 1, billboard = true},
			"body_tex_30__mul": {program = 1, section = 1}, "body_tex_40": {program = 1, section = 1, alpha_scale = 1.5, above = 2},
			"body_tex_50": {program = 1, section = 0, above = 2}, "body_tex_60": {program = 1, section = 0},
			"body_tex_70": {program = 1, section = 0, culled = true},
			"body_tex_80": {program = 1, section = 0, culled = true, alpha_scale = 1.5, above = 0x4c},
			"body_tex_a0": {program = 1, section = 0, above = 2}}      # Rock's draw 25: a section-0 blend with an alpha test
	var fl := FighterLight.new()
	fl.bind(root, ops, 1)
	var env_entry := {base = null, dest_alpha = false, base_env = false, scale = [1.0, 1.0]}
	var env := FighterRig.env_passes(root, {sc3_light = {materials = ops}, sc3_env = [env_entry.merged({material = "body_env_a",
			add = true}), env_entry.merged({material = "body_env_o"}), env_entry.merged({material = "body_env_oc", culled = true})]},
			1)
	check(layers.size() == 12 and env != null and env.env.size() == 3 and int(env.env[0].blend) == StageTex.ENV_ADD
			and int(env.env[1].blend) == StageTex.ENV_OPAQUE and int(env.env[2].blend) == StageTex.ENV_OPAQUE,
			"twelve layers, an add and two opaque env passes (%s)" % [layers.keys()])
	var body_s := {}                                         # glb material name -> its surface of the body's instance
	for s in mi.mesh.get_surface_count():
		body_s[mi.mesh.surface_get_material(s).resource_name] = s
	var lit_both := mi.get_surface_override_material(body_s.get("body_tex_10", 0)) as ShaderMaterial
	var lit_back := mi.get_surface_override_material(body_s.get("body_tex_70", 0)) as ShaderMaterial
	check(body_s.size() == 2 and lit_both != null and lit_back != null and lit_back.next_pass != null
			and "cull_disabled" in lit_both.shader.code and "cull_back" in lit_back.shader.code,
			"the body's instance: an opaque surface drawn on both sides and a culled one (%s)" % [body_s.keys()])
	var add_sub := RenderState.add_sub_of(root, env)
	check(add_sub.size() == 3 and add_sub.has("body_tex_1a90__sub") and add_sub.has("body_tex_20__add")
			and add_sub.has("body_env_a"), "the add / sub draws: the aura, the add layer, the add env pass (%s)" % [add_sub.keys()])
	var draws := RenderState.draws_of({sc3_light = {materials = ops},
			sc3_env = [{material = "body_env_s1", section = 1}, {material = "body_env", section = 0}]})
	check(draws.billboard.size() == 1 and draws.billboard.has("body_tex_1a90__sub") and draws.zless.size() == 4
			and draws.zless.has("body_tex_1a90__sub") and draws.zless.has("body_tex_30__mul") and draws.zless.has("body_tex_40")
			and draws.zless.has("body_env_s1"),
			"the billboards and the draws without z by name: %s" % draws)
	var rig := {node = root, ch = 2, draws = draws.merged({add_sub = add_sub}), light = fl}
	var lit_blend := layers["body_tex_40"].get_surface_override_material(0) as ShaderMaterial
	var lit_mask := layers["body_tex_50"].get_surface_override_material(0) as ShaderMaterial
	var lit_early := layers["body_tex_60"].get_surface_override_material(0) as ShaderMaterial
	var empty := MeshInstance3D.new()                        # a mesh without surfaces (Night Terror has one)
	empty.mesh = ArrayMesh.new()
	root.add_child(empty)
	RenderState._flat(rig, true)
	check(empty.material_override is StandardMaterial3D, "a mesh without surfaces in the side colour's material")
	var side := layer.material_override as ShaderMaterial
	check(side != null and side.shader.code == RenderState.NONE_SHADER and "discard;" in side.shader.code
			and "depth_draw_never" in side.shader.code and "ALBEDO" not in side.shader.code,
			"the aura claims no pixel in the side picture, nor hides one")
	_side_culls(mi, body_s, layers, [lit_both, lit_back], "")
	RenderState._flat(rig, true)
	_side_culls(mi, body_s, layers, [lit_both, lit_back], " (a second side picture)")
	for n in ["body_tex_20__add", "body_env_a"]:
		check(layers[n].material_override is ShaderMaterial
				and (layers[n].material_override as ShaderMaterial).shader.code == RenderState.NONE_SHADER,
				"%s claims no pixel in the side picture, nor hides one" % n)
	var green := Vector3(0, 1, 0)
	for n in ["body_tex_40", "body_tex_50", "body_tex_60"]:
		var lit: ShaderMaterial = {body_tex_40 = lit_blend, body_tex_50 = lit_mask, body_tex_60 = lit_early}[n]
		var sm := layers[n].material_override as ShaderMaterial
		var code := sm.shader.code if sm else ""
		check(sm != null and lit != null and sm != lit and "\tALBEDO = side_colour;" in code and "ALBEDO = c;" not in code
				and "float a = t.a * alpha_scale * va;" in code and sm.get_shader_parameter("side_colour") == green
				and sm.render_priority == lit.render_priority,
				"%s draws a copy of its lit shader in the side colour, in the lit draw's order" % n)
		check(sm != null and lit != null and sm.get_shader_parameter("tex") == lit.get_shader_parameter("tex")
				and sm.get_shader_parameter("alpha_scale") == lit.get_shader_parameter("alpha_scale")
				and sm.get_shader_parameter("cutoff") == lit.get_shader_parameter("cutoff"),
				"%s keeps its lit uniforms (texture, alpha scale, cutoff)" % n)
	var blend_side := layers["body_tex_40"].material_override as ShaderMaterial
	var mask_side := layers["body_tex_50"].material_override as ShaderMaterial
	check(blend_side and "\n\tALPHA = a < %.4f ? 0.0 : 1.0;" % RenderState.BLEND_CUT in blend_side.shader.code
			and "ALPHA = a;" not in blend_side.shader.code and "blend_mix" in blend_side.shader.code
			and blend_side.render_priority == lit_blend.render_priority and lit_blend.render_priority != 0
			and is_equal_approx(blend_side.get_shader_parameter("alpha_scale"), 1.5) and RenderState.BLEND_CUT == 0.5,
			"the alpha blend owns its pixel from As 64 / 128 on, in the lit draw's pass and order")
	check(mask_side and "if (a < cutoff) {" in mask_side.shader.code and "ALPHA" not in mask_side.shader.code.get_slice(
			"void fragment()", 1) and is_equal_approx(mask_side.get_shader_parameter("cutoff"), 3.0 / 128.0),
			"the alpha test keeps its cutoff, opaque")
	var early_side := layers["body_tex_60"].material_override as ShaderMaterial
	check(lit_early != null and lit_early.next_pass != null and "depth_draw_always" in lit_early.shader.code
			and early_side != null and early_side.next_pass == null and "depth_draw_always" in early_side.shader.code
			and "\n\tALPHA = a < %.4f ? 0.0 : 1.0;" % RenderState.BLEND_CUT in early_side.shader.code
			and early_side.render_priority == lit_early.render_priority,
			"a section-0 blend's copy writes its z as its lit draw does, none of its lit passes along")
	for when: String in ["after the side pictures", "on its own"]:   # the second round without a side picture before it
		RenderState._depth(rig)
		var none := layer.material_override as ShaderMaterial
		check(none != null and "discard;" in none.shader.code and "depth_draw_never" in none.shader.code,
				"the aura writes no depth (section 1), %s" % when)
		_depth_culls(mi, body_s, layers, [lit_both, lit_back], when)
		_depth_mask(layers["body_tex_50"], "cull_disabled", 3.0 / 128.0, 1.0, when)
		_depth_mask(layers["body_tex_80"], "cull_back", 77.0 / 128.0, 1.5, when)
		_depth_mask(layers["body_tex_a0"], "cull_disabled", 3.0 / 128.0, 1.0, when)
		check((layers["body_tex_40"].material_override as ShaderMaterial).shader.code == RenderState.NONE_SHADER,
				"a late blend with an alpha test writes no depth, %s" % when)
		check(_depth_cull(empty.material_override) == "cull_back", "a mesh without surfaces in the depth material, %s" % when)
		RenderState._flat(rig, false)
		check(mi.material_override == null and layer.material_override == null
				and layer.get_surface_override_material(0) is ShaderMaterial, "the own materials back, %s" % when)
		check(mi.get_surface_override_material(body_s.get("body_tex_10", 0)) == lit_both
				and mi.get_surface_override_material(body_s.get("body_tex_70", 0)) == lit_back and lit_back.next_pass != null
				and not mi.has_meta(RenderState.LIT_META),
				"the body's own lit materials back on their surfaces, passes and all, %s" % when)
		check(layers["body_tex_50"].material_override == null and lit_mask != null and lit_mask.next_pass != null
				and layers["body_tex_50"].get_surface_override_material(0) == lit_mask,
				"the alpha-tested layer's own lit material back, its redraw pass along, %s" % when)
	var env_a := layers.get("body_env_a") as MeshInstance3D
	var env_sm := env_a.get_surface_override_material(0) if env_a else null
	check(env_sm is ShaderMaterial and "env_tex" in (env_sm as ShaderMaterial).shader.code, "the add env pass in its env shader")
	var cover := RenderState._shader_material(RenderState.NONE_SHADER)
	RenderState._cover(rig, cover)
	for n in ["body_tex_1a90__sub", "body_tex_20__add", "body_env_a"]:
		check(layers[n].material_override == cover, "the port pictures' alpha pass leaves %s out" % n)
	for n in ["body_tex_30__mul", "body_tex_40", "body_env_o", "body_tex_50", "body_env_oc", "body_tex_90"]:
		check(layers[n].material_override == null, "the port pictures' alpha pass draws %s in its own material" % n)
	check(mi.material_override == null, "the port pictures' alpha pass draws the body in its own material")
	RenderState._cover(rig, null)
	for n in layers:
		check(layers[n].material_override == null, "%s without an override after the alpha pass" % n)
	check(layer.get_surface_override_material(0) is ShaderMaterial and env_a.get_surface_override_material(0) == env_sm,
			"the aura's own material and the env pass's env shader back after the alpha pass")
	var img := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color8(200, 120, 40, 255))        # a flame over the empty frame: blend_add's alpha
	img.set_pixel(1, 0, Color8(30, 20, 10, 140))          # the body behind the aura: blend_sub's alpha
	var cov := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	cov.set_pixel(0, 0, Color8(0, 0, 0, 0))
	cov.set_pixel(1, 0, Color8(90, 90, 90, 255))
	RenderState._take_alpha(img, cov)
	check(img.get_pixel(0, 0) == Color8(200, 120, 40, 0) and img.get_pixel(1, 0) == Color8(30, 20, 10, 255),
			"the port picture keeps its colours and takes the alpha pass's alpha (%s, %s)" % [img.get_pixel(0, 0),
			img.get_pixel(1, 0)])
	var ops0 := ops.duplicate(true)
	ops0["body_tex_1a90__sub"]["section"] = 0
	RenderState._depth({node = root, ch = 1, draws = RenderState.draws_of({sc3_light = {materials = ops0}})})
	var turned := layer.material_override as ShaderMaterial
	check(turned != null and "VERTEX = billboard_vertex(VERTEX, CUSTOM0.xyz" in turned.shader.code
			and "float v = floor(clamp(-VERTEX.z / range" in turned.shader.code and "cull_disabled" in turned.shader.code
			and turned.get_shader_parameter("range") == RenderState.DEPTH_RANGE,
			"a billboard that writes z is turned in the depth picture")
	root.free()


## `_state_pictures`' side picture by culling: the body's instance draws its two opaque surfaces in their own side materials
## (body_tex_10's both sides as its lit shader, body_tex_70's culled back faces), its lit materials `lit` kept in LIT_META,
## and the one-surface layers in the side colour's material of their own material's culling (the multiplying layer's and
## the opaque env pass's lit shaders both sides, the culled env pass's back faces dropped, the glb layer's own both sides).
func _side_culls(mi: MeshInstance3D, body_s: Dictionary, layers: Dictionary, lit: Array, when: String) -> void:
	var green: Color = RenderState.SIDE_COLOURS[1]
	var by_cull := func(m: Variant, cull: int) -> bool:
		var sm := m as StandardMaterial3D
		return sm != null and sm.albedo_color == green and sm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED \
				and sm.cull_mode == cull
	var both := mi.get_surface_override_material(body_s.get("body_tex_10", 0))
	var back := mi.get_surface_override_material(body_s.get("body_tex_70", 0))
	var kept: Array = mi.get_meta(RenderState.LIT_META, [])
	check(mi.material_override == null and by_cull.call(both, BaseMaterial3D.CULL_DISABLED)
			and by_cull.call(back, BaseMaterial3D.CULL_BACK), "the body's surfaces each drop their lit draw's faces%s" % when)
	check(kept.size() == 2 and kept[body_s.get("body_tex_10", 0)] == lit[0] and kept[body_s.get("body_tex_70", 0)] == lit[1],
			"the body's lit materials kept while it draws its side colour%s" % when)
	for n in ["body_tex_30__mul", "body_env_o", "body_tex_90"]:
		check(by_cull.call(layers[n].material_override, BaseMaterial3D.CULL_DISABLED),
				"%s in the side colour's material, both sides as its own draw%s" % [n, when])
	check(by_cull.call(layers["body_env_oc"].material_override, BaseMaterial3D.CULL_BACK),
			"the culled env pass in the side colour's material without its back faces%s" % when)


## `_state_pictures`' depth picture by culling: the body's two opaque surfaces each in the depth material that drops the faces
## its lit material drops, `lit` kept in LIT_META, and the section-0 layers of one surface in that of their own culling.
func _depth_culls(mi: MeshInstance3D, body_s: Dictionary, layers: Dictionary, lit: Array, when: String) -> void:
	var kept: Array = mi.get_meta(RenderState.LIT_META, [])
	check(mi.material_override == null
			and _depth_cull(mi.get_surface_override_material(body_s.get("body_tex_10", 0))) == "cull_disabled"
			and _depth_cull(mi.get_surface_override_material(body_s.get("body_tex_70", 0))) == "cull_back",
			"the body's surfaces write the depth of the faces their lit draws show, %s" % when)
	check(kept.size() == 2 and kept[body_s.get("body_tex_10", 0)] == lit[0] and kept[body_s.get("body_tex_70", 0)] == lit[1],
			"the body's lit materials kept while it writes its depth, %s" % when)
	for n in ["body_env_o", "body_tex_60", "body_tex_90"]:
		check(_depth_cull(layers[n].material_override) == "cull_disabled",
				"%s writes the depth of both its sides, as its own draw, %s" % [n, when])
	check(_depth_cull(layers["body_env_oc"].material_override) == "cull_back",
			"the culled env pass writes no depth of its back faces, %s" % when)


## `_state_pictures`' depth picture of an alpha-tested section-0 layer (a blend with a test too, its alpha out left out: the
## depth bytes whole): a copy of its lit shader that writes its depth in place of its colour (`_depth_layer`), with its alpha
## test (cutoff `cut`), its culling `cull` and its uniforms, without the lit draw's redraw or mark pass.
func _depth_mask(layer: MeshInstance3D, cull: String, cut: float, scale: float, when: String) -> void:
	var lit := layer.get_surface_override_material(0) as ShaderMaterial
	var sm := layer.material_override as ShaderMaterial
	var code := sm.shader.code if sm else ""
	var frag := code.get_slice("void fragment()", 1)
	var at_test := frag.find("if (a < cutoff) {\n\t\tdiscard;")
	check(sm != null and sm != lit and "float v = floor(clamp(-VERTEX.z / range" in frag and "ALBEDO = vec3(hi / 255.0" in frag
			and "ALBEDO = c;" not in frag and "ALPHA" not in frag and at_test > 0 and "uniform float range" in code
			and sm.get_shader_parameter("range") == RenderState.DEPTH_RANGE,
			"%s writes its depth where its alpha test passes alone, %s" % [layer.name, when])
	check(sm != null and lit != null and is_equal_approx(lit.get_shader_parameter("cutoff"), cut)
			and is_equal_approx(lit.get_shader_parameter("alpha_scale"), scale)
			and sm.get_shader_parameter("cutoff") == lit.get_shader_parameter("cutoff")
			and sm.get_shader_parameter("alpha_scale") == lit.get_shader_parameter("alpha_scale")
			and sm.get_shader_parameter("tex") == lit.get_shader_parameter("tex")
			and sm.get_shader_parameter("mip") == lit.get_shader_parameter("mip"),
			"%s tests its lit draw's texels (cutoff, alpha scale, texture, level) in the depth picture, %s" % [layer.name, when])
	check(sm != null and cull in code and lit != null and cull in lit.shader.code and sm.next_pass == null
			and lit.next_pass != null and "ALBEDO = c;" in lit.shader.code,
			"%s drops its lit draw's faces (%s), none of its passes along, its lit shader as it was, %s" % [layer.name, cull, when])


## The cull mode of a depth picture's material (DEPTH_SHADER over DEPTH_RANGE), "" for any other material.
func _depth_cull(m: Material) -> String:
	var sm := m as ShaderMaterial
	if sm == null or sm.get_shader_parameter("range") != RenderState.DEPTH_RANGE:
		return ""
	for c: String in ["cull_disabled", "cull_back"]:
		if sm.shader.code == RenderState.DEPTH_SHADER.replace("render_mode unshaded;", "render_mode unshaded, %s;" % c):
			return c
	return ""


## The op-8 UV animations in Godot's own shading (the viewer's --light=off, `FighterLight.unlit`, FighterRig.bind_unlit): an
## animated material is copied, an opaque one too, and its copy moves as the lit shader's offset does (StandardMaterial3D's
## `uv1_offset`), the billboard's material by its `uv_offset`; each glb material is animated once, the FighterLight holds no
## lit material and the glb's shared materials stay at 0.  Regression: under --light=off every sheet (Abyss's aura, the
## flames) stood on its first frame.
func _unlit_uv() -> void:
	var root := _billboard_root()
	var mi := root.get_child(0) as MeshInstance3D
	var speed := Vector2(0.5, 0.25)
	var ops := {"body_tex_10": {program = FighterLight.UV_PROGRAM, section = 0,
			uv = {mode = StageTex.UV_SCROLL, cols = 0, values = [0.0, 0.0, speed.x, speed.y], scale = [1.0, 1.0]}},
			"body_tex_1a90__sub": {program = FighterLight.UV_PROGRAM, section = 1, billboard = true,
			uv = {mode = StageTex.UV_SHEET, cols = 8, values = [0.0, 64.0, 16.0], scale = [0.125, 0.125]}}}
	var fl := FighterLight.new()
	check(fl.unlit(root, ops) == 2 and fl.anims.size() == 2 and fl.mats.is_empty(),
			"both animated surfaces get a copy and an animation, nothing lit (%d)" % fl.anims.size())
	var body := mi.get_surface_override_material(0) as StandardMaterial3D
	var aura := mi.get_surface_override_material(1) as ShaderMaterial
	check(body != null and body.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
			and body.blend_mode == BaseMaterial3D.BLEND_MODE_MIX, "the opaque animated draw stays opaque, on its own copy")
	check(aura != null and "UV += uv_offset;" in aura.shader.code, "the billboard's shader adds the offset")
	var dt := 1.0 / 60.0
	for f in 35:
		fl.step_uv(dt)                            # the offsets of frame 34: the floats stepped 34 times before it
	var sheet: Variant = aura.get_shader_parameter("uv_offset") if aura else null
	check(sheet is Vector2 and (sheet as Vector2).is_equal_approx(Vector2(0.125, 0.125)),
			"the aura's sheet on cell 9 at frame 34, as the lit shader's (%s)" % sheet)
	var scroll := Vector2(body.uv1_offset.x, body.uv1_offset.y) if body else Vector2.ZERO
	check(scroll.distance_to(speed * 34.0 * dt) < 1e-5 and body.uv1_offset.z == 0.0,
			"the body's scroll in its uv1_offset (%s)" % scroll)
	check((mi.mesh.surface_get_material(0) as StandardMaterial3D).uv1_offset == Vector3.ZERO, "the glb's shared material stays")
	check(fl.unlit(root, ops) == 0 and fl.anims.size() == 2, "a second call animates nothing again")
	root.free()


## The mip-mapped descriptors in Godot's own shading (the viewer's --light=off, `FighterLight.unlit`): their game levels come
## with `unlit` itself (StageMips.apply_ops, as `bind`), and each draws StageMips.godot's copy of its material, or of its
## blended / culled copy, read at the GS's level (the TEX1 fields K -1.5625, MXL 1); the other materials keep theirs.
## Regression: under --light=off 0086's +0x2b10 read the level Godot picks, and without the env passes (--env=off) Godot's own
## level 1, not the game's.
func _unlit_mips() -> void:
	var base := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	base.fill(Color.RED)
	var lv := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	lv.fill(Color.GREEN)
	var png := Marshalls.raw_to_base64(lv.save_png_to_buffer())
	var root := Node3D.new()
	var mats := {}
	for name in ["body_tex_2b10", "body_tex_2b10_l1", "body_tex_2b20"]:
		var mat := StandardMaterial3D.new()
		mat.resource_name = name
		mat.albedo_texture = ImageTexture.create_from_image(base)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED         # the glb's: both sides
		mats[name] = mat
	mats["body_tex_2b10_l1"].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # a blend of section 1: late
	for name in ["body_tex_2b10", "body_tex_2b10", "body_tex_2b10_l1", "body_tex_2b20"]:
		var am := ArrayMesh.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(0, mats[name])
		var mi := MeshInstance3D.new()
		mi.mesh = am
		root.add_child(mi)
	var ops := {"body_tex_2b10": {program = 1, section = 0, mip = {k = -1.5625, lcm = 0, mmin = 4, l = 0, levels = [png]}},
			"body_tex_2b10_l1": {program = 6, section = 1, culled = true, mip = "body_tex_2b10"},
			"body_tex_2b20": {program = 1, section = 0}}
	check(FighterLight.new().unlit(root, ops) == 3, "the levelled surfaces take a copy")
	var sm: Array = root.get_children().map(func(m: MeshInstance3D) -> Material: return m.get_surface_override_material(0))
	check(sm[0] is ShaderMaterial and sm[0] == sm[1], "one copy for the owner's two meshes")
	var mip := Vector4(-1.5625, 1, 1, 1)
	for i in [0, 2]:
		var m := sm[i] as ShaderMaterial
		check(m != null and "textureLod(tex, UV, gs_lod(-VERTEX.z, mip))" in m.shader.code and m.get_shader_parameter("mip") == mip,
				"surface %d: read at the GS's level, the TEX1 fields" % i)
	var tex := (sm[0] as ShaderMaterial).get_shader_parameter("tex") as Texture2D
	var img := tex.get_image() if tex else null
	var at := img.get_mipmap_offset(1) if img and img.has_mipmaps() else -1
	check(at > 0 and img.get_data().slice(at, at + 4) == PackedByteArray([0, 255, 0, 255]), "level 1 is the game's (green)")
	check(tex == mats["body_tex_2b10"].albedo_texture and tex == (sm[2] as ShaderMaterial).get_shader_parameter("tex"),
			"the owner and its copy share the glb material's chain")
	var modes0: String = (sm[0] as ShaderMaterial).shader.code.get_slice("\n", 2)
	var modes2: String = (sm[2] as ShaderMaterial).shader.code.get_slice("\n", 2)
	check("unshaded" not in modes0 and "cull_disabled" in modes0, "lit by Godot as its glb material, both sides: %s" % modes0)
	check("cull_back" in modes2 and "blend_mix" in modes2 and "ALPHA *= albedo.a * t.a;" in (sm[2] as ShaderMaterial).shader.code,
			"the late culled copy: a plain alpha blend, back faces dropped: %s" % modes2)
	check(sm[3] == null, "a material without levels keeps its own")
	check((root.get_child(0) as MeshInstance3D).mesh.surface_get_material(0) == mats["body_tex_2b10"], "the glb material stays")
	root.free()


## The imported fighter's materials filter as the GS reads their texture (formats/model.md 2.2 "The mip levels": the glb sampler
## follows TEX1, tools/sc3_gltf.py `_materials`): LINEAR for TEX1 0x61, the base level, and Godot's levels for the one
## mip-mapped descriptor of a5/0086 (+0x2b10; the env passes' own textures: tools/test_sc3_gltf.py), and a weapon's all LINEAR
## (no weapon descriptor has levels).  Godot's own materials (--light=off) read them so.  Regression: every fighter and weapon
## sampler was LINEAR_MIPMAP_LINEAR, Godot's generated levels, trilinear.
func _glb_filters() -> void:
	var path := "res://assets/fighter_0086.glb"
	if not ResourceLoader.exists(path):
		print("the glb filter test skipped (no %s)" % path)
		return
	var f := (load(path) as PackedScene).instantiate()
	var seen := _textured(f)
	var mipped := seen.keys().filter(func(m: BaseMaterial3D) -> bool: return seen[m])
	var plain := seen.keys().filter(func(m: BaseMaterial3D) -> bool: return not seen[m])
	check(mipped.size() > 0 and mipped.all(func(m: BaseMaterial3D) -> bool:
			return m.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS),
			"0086's +0x2b10 materials read Godot's levels (%d)" % mipped.size())
	var off := plain.filter(func(m: BaseMaterial3D) -> bool: return m.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR)
	check(plain.size() > 10 and off.is_empty(), "0086's TEX1 0x61 materials read the base level (%d of %d off)"
			% [off.size(), plain.size()])
	f.free()
	var wpath := "res://assets/weapon_0517.glb"
	if not ResourceLoader.exists(wpath):
		print("the weapon's glb filter test skipped (no %s)" % wpath)
		return
	var w := (load(wpath) as PackedScene).instantiate()
	var wmats := _textured(w).keys()
	var woff := wmats.filter(func(m: BaseMaterial3D) -> bool: return m.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR)
	check(wmats.size() > 0 and woff.is_empty(), "weapon 0517's materials read the base level (%d of %d off)"
			% [woff.size(), wmats.size()])
	w.free()


## The textured materials of the meshes under `root`: material -> whether its texture is 0086's +0x2b10.
func _textured(root: Node) -> Dictionary:
	var seen := {}
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s) as BaseMaterial3D
			if mat != null and mat.albedo_texture != null:
				seen[mat] = mat.albedo_texture.resource_path.get_file().contains("_tex_2b10")
	return seen


## The packet colours above 1 (128): the export divides a material's by its op's `colour_scale` (tools/sc3_gltf.py
## `scale_bright_colours`), the lit shader, its extra passes and --light=off multiply it back.  Regression: Godot's import clips
## COLOR_0 at 1, so 10,874 vertices of 21 fighters drew too dark.
func _bright_colours() -> void:
	var ops := {"body_tex_10": {"program": 1, "section": 0}, "body_tex_20": {"program": 1, "section": 0, "colour_scale": 1.5}}
	for off in [false, true]:
		var root := _coloured(ops.keys(), Color.WHITE, false)      # no vertex colour flag: the importer's first primitives
		var light := FighterLight.new()
		if off:
			light.unlit(root, ops)
		else:
			light.bind(root, ops)
		var plain := (root.get_child(0) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
		var bright := (root.get_child(1) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
		check(plain == null if off else plain.get_shader_parameter("colour_scale") == 1.0, "off %s: no colour_scale, x 1" % off)
		check(bright != null and bright.get_shader_parameter("colour_scale") == 1.5
				and bright.shader.code.contains("COLOR.rgb *= colour_scale;"), "off %s: the colours x their scale" % off)
		if off:
			check(bright != null and bright.get_shader_parameter("vertex_colour") == true
					and bright.get_shader_parameter("srgb_colour") == true, "--light=off: the copy reads the colours, decoded")
		elif bright:
			check(bright.next_pass != null and (bright.next_pass as ShaderMaterial).get_shader_parameter("colour_scale") == 1.5,
					"the set-0 redraw too")
		root.free()
	var path := "res://assets/fighter_0051.glb"
	if not ResourceLoader.exists(path):
		return
	var scene := (load(path) as PackedScene).instantiate()
	var real := {}
	for n in [scene] + scene.find_children("*", "", true, false):
		real.merge(n.get_meta("extras", {}).get("sc3_light", {}).get("materials", {}))
	var top := 0.0
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(s).resource_name == "body_tex_2590":
				for c: Color in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_COLOR]:
					top = maxf(top, maxf(c.r, maxf(c.g, c.b)) * float(real.body_tex_2590.get("colour_scale", 1.0)))
	check(absf(top - 1.8) < 0.01, "0051's +0x2590 reaches 1.8 after the import: %.2f (re-export the fighter)" % top)
	scene.free()


## The packet alphas above 1 (Rock's fur, 153.6 = 1.2): the export divides a material's by its op's `vertex_alpha_scale`; the lit
## shader, --light=off and StageGlow's marks multiply it back.  Regression: Godot's import clipped 90 vertices each of 0051, 0053
## and 0055 at 1.
func _bright_alpha() -> void:
	var ops := {"body_tex_10": {"program": 1, "section": 1}, "body_tex_20": {"program": 1, "section": 1, "vertex_alpha_scale": 1.25}}
	for off in [false, true]:
		var root := _coloured(ops.keys(), Color.WHITE, true)
		var light := FighterLight.new()
		if off:
			light.unlit(root, ops)
		else:
			light.bind(root, ops)
		var plain := (root.get_child(0) as MeshInstance3D).get_surface_override_material(0)
		var bright := (root.get_child(1) as MeshInstance3D).get_surface_override_material(0)
		if off:
			check(is_equal_approx((plain as BaseMaterial3D).albedo_color.a, 1.0)
					and is_equal_approx((bright as BaseMaterial3D).albedo_color.a, 1.25), "--light=off: the alpha x its scale")
		else:
			check(plain.get_shader_parameter("vertex_alpha_scale") == 1.0 and bright.get_shader_parameter("vertex_alpha_scale") == 1.25
					and bright.shader.code.contains("va = COLOR.a * vertex_alpha_scale;"), "the lit shader: the vertex alpha x its scale")
			var g := StageGlow.from_filters([{"type": 1, "cfg": [30, 40, 72, 2], "params": [0.0, 0.0, 1.0]}])
			g.mark_model(root, light, 0)
			var got := []
			for mi in root.get_children():
				for c in mi.get_children():
					if c.has_meta(StageGlow.PASS_META):
						var pass_mat := (c as MeshInstance3D).material_override as ShaderMaterial
						got.append(pass_mat.get_shader_parameter("av_scale"))
						check(pass_mat.shader.code.contains("COLOR.a * av_scale"), "the mark reads the scale")
			check(got == [1.0, 1.0, 1.25, 1.25], "the glow's marks take the same alpha: %s" % [got])
		root.free()
	for id in ["0051", "0053", "0055"]:
		var path := "res://assets/fighter_%s.glb" % id
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		var real := {}
		for n in [scene] + scene.find_children("*", "", true, false):
			real.merge(n.get_meta("extras", {}).get("sc3_light", {}).get("materials", {}))
		var above := 0
		var top := 0.0
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				var k := float(real.get(mi.mesh.surface_get_material(s).resource_name, {}).get("vertex_alpha_scale", 1.0))
				for c: Color in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_COLOR]:
					above += int(c.a * k > 1.01)
					top = maxf(top, c.a * k)
		check(above > 0 and absf(top - 1.2) < 0.005, "%s's fur reaches alpha 1.2 after the import: %.3f (re-export the fighter)" % [id, top])
		scene.free()


## --light=off: a surface draws its vertex colours, decoded from sRGB as the stage's (BoutViewer.apply_gs_blend), whatever flag
## Godot's importer gave its material.  Regression: 164 surfaces of the fighters (Rock's skin) and 473 of the weapons drew
## without them, and the others' were read as linear values.
func _unlit_vertex_colours() -> void:
	var ops := {"body_tex_10": {"program": 1, "section": 0}}
	var root := _coloured(ops.keys(), Color(0.5, 0.5, 0.5), false)
	FighterLight.new().unlit(root, ops)
	var mi := root.get_child(0) as MeshInstance3D
	var mat := mi.get_active_material(0) as BaseMaterial3D
	check(mat.vertex_color_use_as_albedo and mat.vertex_color_is_srgb, "the vertex colours are drawn, decoded")
	root.free()
	var env := _coloured(["fighter_env_10_20"], Color(0.5, 0.5, 0.5), false)      # an env pass has no op and reads no colour
	FighterLight.new().unlit(env, ops)
	mat = (env.get_child(0) as MeshInstance3D).get_active_material(0) as BaseMaterial3D
	check(not mat.vertex_color_use_as_albedo and not mat.vertex_color_is_srgb, "an env pass's material keeps its flags")
	env.free()


## A node with one mesh node per material name, a triangle of the vertex colour `colour`; `blended`: an alpha blend.
func _coloured(names: Array, colour: Color, blended: bool) -> Node3D:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([colour, colour, colour])
	var root := Node3D.new()
	for n: String in names:
		var mat := StandardMaterial3D.new()
		mat.resource_name = n
		if blended:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		root.add_child(mi)
	return root
