extends SceneTree
## StageShade (remake/engine/stage_shade.gd): the stage's VU1 vertex lighting from op 0xb's states and channel 0's block.

var failed := 0

const DECK := {"program": 1, "mode": 4, "flags": 0x83, "ambient": [0.0, 0.0, 0.0, 1.0], "diffuse": [1.0, 1.0, 1.0, 1.0], "spec": null}
const SEA := {"program": 0, "mode": 6, "flags": 0x81, "ambient": [1.0, 1.0, 1.0, 1.0], "diffuse": null, "spec": null}


func _init() -> void:
	_colours()
	_rows()
	_bind()
	_every_surface()
	_opaque_order()
	_table_section()
	_mul_colour()
	_bright_colours()
	_alpha_test()
	_real()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


## Channel 0's block on 0102 in a bout (PINE, stage-geometry.md 4.2; equal to StageLights.evaluate(0)).
static func block_0102() -> Dictionary:
	return {ambient = Color(0.18, 0.18, 0.3),
			cols = [Color(0, 0, 0), Color(0.932, 0.85, 1.0), Color(0.428, 0.508, 0.659), Color(0.33, 0.24, 0.35), Color(0.349, 0.262, 0.349)],
			dirs = [Vector3.ZERO, Vector3(0.164, 0.437, 0.884), Vector3(0.366, -0.451, -0.814), Vector3(0.382, 0.017, 0.924),
					Vector3(-0.726, 0.358, -0.588)]}


func _colours() -> void:
	var sh := StageShade.new({"states": [DECK, SEA]})
	# the deck facing up: colour 0 + the ambient, colour 1 x the diffuse lights; the game's deck is x (0.72, 0.65, 0.87) of
	# the vertex colours (EE patch of its op 0xb: (0.5, 0.46, 0.6) measured for (0.47, 0.44, 0.55) predicted [C capture])
	var up := sh.vertex_colour(1, Vector3.UP, Vector3.ONE, block_0102())
	check(up.is_equal_approx(Vector3(0.7178, 0.6493, 0.8679)) or up.distance_to(Vector3(0.7178, 0.6493, 0.8679)) < 2e-3,
			"0102 deck facing up (%s)" % up)
	check(sh.vertex_colour(2, Vector3.UP, Vector3(0.5, 0.6, 0.7), block_0102()).is_equal_approx(Vector3(0.5, 0.6, 0.7)),
			"0102 sea (mode 6, colour 1, no ambient): the vertex colour")
	check(sh.vertex_colour(StageShade.PLAIN, Vector3.UP, Vector3(1.5, 1, 1), block_0102()) == Vector3(1.5, 1, 1), "row 0: vc alone")
	var down := sh.vertex_colour(1, Vector3.DOWN, Vector3(2, 2, 2), block_0102())
	check(down.distance_to(Vector3(0.18 + 0.428 * 0.451, 0.18 + 0.508 * 0.451, 0.3 + 0.659 * 0.451) * 2.0) < 2e-3,
			"facing down: the second light only (%s)" % down)


func _rows() -> void:
	var sh := StageShade.new({"states": [DECK, SEA]})
	check(sh.image.get_size() == Vector2i(StageShade.COLUMNS, 4), "rows: plain, two states, directions")
	check(sh.image.get_pixel(0, 1) == Color(1, 1, 1, 0), "vc alone before the first update")
	sh.update(block_0102())
	var a := sh.image.get_pixel(0, 1)
	check(Vector3(a.r, a.g, a.b).is_equal_approx(Vector3(0.18, 0.18, 0.3)) and a.a == 1.0, "deck row: A and the lit path (%s)" % a)
	var c := sh.image.get_pixel(1, 1)
	check(Vector3(c.r, c.g, c.b).is_equal_approx(Vector3(0.932, 0.85, 1.0)), "deck row: C_0 = colour 1 x diffuse 1")
	var s := sh.image.get_pixel(0, 2)
	check(Vector3(s.r, s.g, s.b).is_equal_approx(Vector3.ONE) and s.a == 0.0, "sea row: A = colour 1, unlit path")
	var d := sh.image.get_pixel(0, 3)
	check(Vector3(d.r, d.g, d.b).is_equal_approx(Vector3(0.164, 0.437, 0.884)), "direction row")


func _bind() -> void:
	var sh := StageShade.new({"states": [DECK]})
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	var mesh := ArrayMesh.new()
	var mats: Array[StandardMaterial3D] = []
	for i in 4:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mats.append(StandardMaterial3D.new())
		mesh.surface_set_material(i, mats[i])
	mats[1].blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mats[1].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats[2].blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	mats[2].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats[3].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var env := ShaderMaterial.new()
	var root := Node3D.new()
	root.add_child(mi)
	var mi2 := MeshInstance3D.new()
	mi2.mesh = mesh
	root.add_child(mi2)
	mi2.set_surface_override_material(0, env)            # an env pass (StageTex) keeps its material
	check(StageShade.new({}).bind(root) == 0 and mi.get_surface_override_material(0) == null,
			"no states (--light=off): the materials stay")    # the shader would read rows that are not there: black
	check(sh.bind(root) == 4, "one shader material per source material")
	var sm0 := mi.get_surface_override_material(0) as ShaderMaterial
	check(sm0 != null and mi2.get_surface_override_material(1) == mi.get_surface_override_material(1), "shared per source material")
	# docs/05 3.5 "The frame buffer's values": regression, Cd x As kept Godot's material, which multiplied the frame by the
	# decoded (linear) vertex colour x texel; the GS multiplies the frame's values by the texel's alpha x the vertex alpha
	var mul := (mi.get_surface_override_material(2) as ShaderMaterial).shader.code
	check(mul.contains("blend_premul_alpha") and mul.contains(StageShade.MUL_COLOUR) and mul.contains(StageShade.MUL_OVER) and not mul.contains("srgb"),
			"Cd x As: the frame's values x the texel's alpha x the vertex alpha")
	check(mi2.get_surface_override_material(0) == env, "an overridden surface is left alone")
	var add := (mi.get_surface_override_material(1) as ShaderMaterial).shader.code
	check(add.contains("blend_add") and add.contains(StageShade.BLEND_ALPHA)
			and add.contains(StageShade.LAYER_COLOUR[BaseMaterial3D.BLEND_MODE_ADD]), "additive, blended by its alpha, in the GS's integers")
	check((mi.get_surface_override_material(3) as ShaderMaterial).shader.code.contains("ALPHA_SCISSOR_THRESHOLD"), "alpha scissor")
	check(not sm0.shader.code.contains("ALPHA"), "opaque")
	# docs/05 3 "Shadows": the stage's blended section is drawn before End, which darkens it on the opaque scene's mask;
	# regression: its transparent surfaces were drawn after the shadow pass and never darkened
	var glsl := ShadowPass.mask_glsl()
	check(add.contains(glsl) and add.contains(FighterLight.SHADED[FighterLight.ADD]) and add.contains("sdw_masked(SCREEN_UV"),
			"additive: adds 1 - A of its colour under the mask")
	check(not sm0.shader.code.contains("sdw_") and not (mi.get_surface_override_material(3) as ShaderMaterial).shader.code.contains("sdw_"),
			"opaque and alpha-tested: shaded by the pass with the opaque scene")
	var masked := sh.mats.filter(func(m: Dictionary) -> bool:
		return (m.sm as ShaderMaterial).shader.code.contains("sdw_masked(SCREEN_UV"))
	check(masked.map(func(m: Dictionary) -> Material: return m.sm) == [mi.get_surface_override_material(1), mi.get_surface_override_material(2)],
			"the transparent materials alone test the mask")
	var kinds := []
	for m in [[BaseMaterial3D.BLEND_MODE_MIX, BaseMaterial3D.TRANSPARENCY_ALPHA], [BaseMaterial3D.BLEND_MODE_MIX,
			BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS], [BaseMaterial3D.BLEND_MODE_SUB, BaseMaterial3D.TRANSPARENCY_ALPHA],
			[BaseMaterial3D.BLEND_MODE_MIX, BaseMaterial3D.TRANSPARENCY_DISABLED], [BaseMaterial3D.BLEND_MODE_MIX,
			BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR]]:
		var sm := StandardMaterial3D.new()
		sm.blend_mode = m[0]
		sm.transparency = m[1]
		kinds.append(StageShade.shade_kind(sm))
	check(kinds == [FighterLight.BLEND, FighterLight.BLEND, FighterLight.SUB, -1, -1], "shade kinds %s" % [kinds])
	var blend := StandardMaterial3D.new()
	blend.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	check(sh.shader_for(blend).code.contains(FighterLight.SHADED[FighterLight.BLEND]), "a blend mixes its shaded colour")
	# model.md 2.2 "Texture filter": regression, every stage texture took Godot's mipmaps, where most descriptors set TEX1 0x61
	# (no mip levels), and the mip-mapped ones took Godot's levels at Godot's LOD; the texel is read at the GS's level (StageMips),
	# the base level for a material without the game's levels
	check(sm0.shader.code.contains("textureLod(tex, UV, gs_lod(-VERTEX.z, mip))") and sm0.shader.code.contains(StageMips.GLSL),
			"the texel at the GS's LOD")
	check(sm0.get_shader_parameter("mip") == StageMips.NONE, "a material without levels: the base level")
	var mipped := StandardMaterial3D.new()
	mipped.set_meta(StageMips.META, Vector4(-1.5625, 2, 1, 1))
	var mipped_sm := sh.material_for(mipped, StageShade.USE_DRAW)
	check(mipped_sm.get_shader_parameter("mip") == Vector4(-1.5625, 2, 1, 1) and mipped_sm.shader == sh.shader_for(StandardMaterial3D.new()),
			"a mip-mapped one: its TEX1 fields, the same shader")
	# model.md 2.2 "Back-face culling": regression, the stage drew the draws of the culled micro-programs on both sides; their
	# vertices carry TEXCOORD_1.y = 1 and every kind discards their back faces (the others keep both)
	for i in [0, 1, 3]:
		var code := (mi.get_surface_override_material(i) as ShaderMaterial).shader.code
		check(code.contains("if (UV2.y > 0.5 && !FRONT_FACING)") and code.contains("cull_disabled"),
				"surface %d: both sides drawn, the culled draws' back faces discarded" % i)
	# StageTex moves the source materials' UVs and swaps their textures: sync() follows
	var tex := ImageTexture.create_from_image(Image.create_empty(2, 2, false, Image.FORMAT_RGBA8))
	mats[0].uv1_offset = Vector3(0.25, 0.5, 0)
	mats[0].albedo_texture = tex
	sh.sync()
	check(sm0.get_shader_parameter("uv_offset") == Vector3(0.25, 0.5, 0) and sm0.get_shader_parameter("tex") == tex, "sync")
	# every material made of a source follows it, one made after a change too; each source is looked at once
	var late := sh.material_for(mats[0], StageShade.USE_COLLECT)
	mats[0].uv1_offset = Vector3(0.75, 0, 0)
	sh.sync()
	check([sm0, late].all(func(m: ShaderMaterial) -> bool: return m.get_shader_parameter("uv_offset") == Vector3(0.75, 0, 0))
			and late.get_shader_parameter("tex") == tex, "all the materials of one source")
	check(sh.sources.size() < sh.mats.size() and sh.sources.all(func(e: Dictionary) -> bool: return e.sms.size() >= 1), "listed by source")
	root.free()


## A section-2 layer goes out with the effects' ordering table (formats/model.md 2.2 "Section 2"): after every other draw and the
## shadows' End, so nothing darkens it.  The same material in section 1 keeps its place and its shade.
func _table_section() -> void:
	var sh := StageShade.new({"states": [DECK]})
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.surface_set_material(0, mat)
	var root := Node3D.new()
	var got: Array[ShaderMaterial] = []
	for section in [1, 2]:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.set_meta(DrawLayers.SECTION_META, section)
		root.add_child(mi)
	sh.bind(root)
	for mi: MeshInstance3D in root.get_children():
		got.append(mi.get_surface_override_material(0))
	check(got[0].render_priority == 0 and got[0].shader.code.contains("sdw_masked(SCREEN_UV"), "section 1: among the stage's layers, shaded")
	check(got[1].render_priority == StageFx.EFFECT_PRIORITY and not got[1].shader.code.contains("sdw_"), "section 2: with the effects, no shadow")
	root.free()


## The opaque stage surfaces draw in the stream's order where they touch: of two opaque draws at one depth the later one shows
## (ZTST GEQUAL, stage-geometry.md 4.1 "Coplanar opaque draws").  Regressions: Godot's own order (shader, then material ids, which
## depend on what was loaded before) drew 0660's rubble (node 30) over the tiles of its floor (node 46); one rank per material
## put a draw over the later ones where its material came once more (0298, 0449, 0778).
func _opaque_order() -> void:
	var root := Node3D.new()
	var mats: Array[StandardMaterial3D] = []
	for i in 4:
		mats.append(StandardMaterial3D.new())
	mats[1].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats[2].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	# opaque, blended, alpha-tested, another opaque, the first one again; then two far away, the second beside the first
	for e: Array in [[0, 0.0], [1, 0.0], [2, 0.0], [3, 0.0], [0, 0.0], [3, 50.0], [2, 51.5], [2, 50.0]]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mats[e[0]])
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position.x = e[1]
		root.add_child(mi)
	BoutViewer.shade_stage(root, {"sc3_light": {"states": [DECK]}})
	var prio := root.get_children().map(func(mi: MeshInstance3D) -> int: return _drawn(mi, 0).render_priority + 128)
	check(prio == [0, 128, 1, 2, 3, 0, 0, 1], "a rank above every earlier draw it touches; a blend's priority 0 after them %s" % [prio])
	check(_drawn(root.get_child(0), 0) != _drawn(root.get_child(4), 0), "one source material at two ranks: two materials")
	check(_drawn(root.get_child(2), 0) == _drawn(root.get_child(7), 0) and mats.all(func(m: Material) -> bool: return m.render_priority == 0),
			"one a rank; the glb's shared ones untouched")
	root.free()
	for id in ["0298", "0449", "0660", "0778"]:
		var path := "res://assets/stage_%s.glb" % id
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		var stage: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
		var ex: Dictionary = stage.get_meta("extras", {})
		BoutViewer.apply_gs_blend(scene)
		BoutViewer.order_stage_nodes(stage, ex.sc3_stage_anim)
		var ranks := StageShade.opaque_ranks(stage)
		BoutViewer.shade_stage(stage, ex)
		var seen := []
		var wrong := 0
		for k: Array in ranks:
			var mi: MeshInstance3D = k[0]
			var m := mi.mesh.surface_get_material(k[1])
			var box := (StageShade._world(mi, stage) * (RenderingServer.mesh_get_surface(mi.mesh.get_rid(), k[1]).aabb as AABB)).grow(0.05)
			var p := _drawn(mi, k[1]).render_priority
			wrong += seen.filter(func(b: Array) -> bool: return b[0] != m and b[2] >= p and (b[1] as AABB).intersects(box)).size()
			seen.append([m, box, p])
		check(wrong == 0 and ranks.values().max() < 127, "%s: no draw at or above a later one it touches (%d; %d ranks)" % [id, wrong, ranks.values().max() + 1])
		scene.free()


static func _drawn(mi: MeshInstance3D, s: int) -> Material:
	var over := mi.get_surface_override_material(s)
	return over if over else mi.mesh.surface_get_material(s)


## The lit Cd x As layers scale the frame by the texel's x the vertex alpha: the stage export holds both in the RGB, alpha 1
## (tools/sc3_gltf.py `colour_uv`).  Regression: the shader took the fighters' COLOR.a, so ten surfaces of six stages drew without
## their vertex alphas (0372's floor shadow).
func _mul_colour() -> void:
	var sh := StageShade.new({"states": [DECK]})
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	var code := sh.shader_for(mat).code
	check(code.contains("c = vec3(gs_share(t.r * texel_scale, own.y * ALPHA));"),
			"Cd x As: the vertex alpha of the colours' RGB, above 1 too, with the node's fade")
	# docs/05 3 "Shadows": End darkens the finished pixel, S A + (1 - A) Cd As; regression: the layer scaled the shaded frame alone,
	# S A (1 - As) short (tests/render_shadow_floor.gd draws it)
	check(code.contains("blend_premul_alpha") and code.contains(StageShade.MUL_OVER + StageShade.MUL_SHADE) and code.contains(ShadowPass.mask_glsl()),
			"over the shaded frame: what the shade's colour lacks")
	check(not sh.shader_for(mat, StageShade.USE_DRAW, true).code.contains("sdw_"), "of section 2: after End, no shadow")
	# a glow that reads the frame's alpha (the title's, 0778): blend_mul multiplies its marks by ALPHA, and a scaled one doubled the
	# glow under node 232
	var title := StageShade.of({"sc3_light": {"states": [DECK]}, "sc3_glow_mask": {"aref": 0x90}})
	var kept := title.shader_for(mat).code
	check(title.marked and not sh.marked and kept.contains("blend_mul") and not kept.contains("sdw_") and kept.contains("t.a = 1.0;")
			and kept.find("t.a = 1.0;") > kept.find("t.a *= texel_scale;"), "and there the frame's alpha stays")
	mat.resource_name = "stage_tex_115__over"
	check(FighterLight.gs_blend(mat) and mat.blend_mode == BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA, "Cs + Cd x As by the name's suffix")
	code = sh.shader_for(mat).code
	check(code.contains("blend_premul_alpha") and code.contains("ALPHA = 1.0 - share;") and not code.contains("t.r * texel_scale")
			and code.contains("c *= 1.0 - sdw_alpha;"), "Cs + Cd x As: its own lit colour over the frame x As, darkened by End as an additive one")
	code = sh.shader_for(mat, StageShade.USE_COLLECT).code
	check(code.contains("blend_premul_alpha") and code.contains("ALPHA = 1.0 - a;"), "and collected under a layer that reads the frame")
	var path := "res://assets/stage_0372.glb"
	if not ResourceLoader.exists(path):
		return
	var scene := (load(path) as PackedScene).instantiate()
	var low := 1.0
	var grey := true
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m and m.resource_name.ends_with("__mul"):
				for c: Color in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_COLOR]:
					low = minf(low, c.r)
					grey = grey and c.r == c.g and c.g == c.b and c.a == 1.0
	check(grey and low < 0.9, "0372's Cd x As layers: vertex alphas in the RGB (down to %.2f), alpha 1" % low)
	scene.free()


## The vertex colours above 1 (the GS's 0x80; up to 2.0): the export divides a material's by its extras.sc3_stage_tex
## colour_scales entry, and the shader multiplies it back.  Regression: Godot's import holds colours in 8 bits, clipped at 1:
## 194,571 vertices of the stages drew darker than their colours.
func _bright_colours() -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	var root := Node3D.new()
	for n: String in ["stage_tex_00", "stage_tex_01", "stage_tex_02", "stage_tex_03"]:
		var mat := StandardMaterial3D.new()
		mat.resource_name = n
		if n == "stage_tex_02":
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mat)
		var part := MeshInstance3D.new()
		part.mesh = mesh
		root.add_child(part)
	BoutViewer.apply_gs_blend(root)
	StageTex.new({colour_scales = [{material = "stage_tex_01", scale = 1.5}], alpha_scales = [
			{material = "stage_tex_02", scale = 1.6}, {material = "stage_tex_03", scale = 1.7}],
			texel_scales = [{materials = ["stage_tex_02"], scale = 1.9}]}).bind(root)
	BoutViewer.shade_stage(root, {"sc3_light": {"states": [DECK]}})
	# the vertex alphas above 1 of a blend, and of an opaque draw (the glow's mask alone reads it).  Regression: the export
	# clipped them (0428's light shafts at 1.5)
	var want := [[1.0, 1.0], [1.5, 1.0], [1.0, 1.6], [1.0, 1.7]]
	for i in 4:
		var sm := (root.get_child(i) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
		check(sm != null and sm.shader.code.contains("gs_packet(COLOR.r, colour_scale)")
				and sm.shader.code.contains("gs_packet(COLOR.a, vertex_alpha_scale)")
				and [sm.get_shader_parameter("colour_scale"), sm.get_shader_parameter("vertex_alpha_scale")] == want[i],
				"stage_tex_0%d: its colours and alphas x %s" % [i, want[i]])
		# regression: a blend's texels above the GS's 0x80 were clipped at 1 (stage-geometry.md 4.1 "As above 1")
		check(sm.shader.code.contains("t.a *= texel_scale;") and sm.get_shader_parameter("texel_scale") == (1.9 if i == 2 else 1.0),
				"stage_tex_0%d: its texels' alphas" % i)
	root.free()
	var path := "res://assets/stage_0216.glb"
	if not ResourceLoader.exists(path):
		return
	var scene := (load(path) as PackedScene).instantiate()
	var stage: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
	StageTex.new(stage.get_meta("extras", {}).get("sc3_stage_tex", {})).bind(stage)
	var top := Color.BLACK
	var mi := stage.find_child("node_0011", false, false) as MeshInstance3D
	for s in mi.mesh.get_surface_count():
		var k: float = mi.mesh.surface_get_material(s).get_meta("sc3_colour_scale", 1.0)
		for c: Color in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_COLOR]:
			if c.r * k > top.r:
				top = Color(c.r * k, c.g * k, c.b * k)
	check(absf(top.r - 1.3) < 0.01 and absf(top.g - 1.2) < 0.01 and absf(top.b - 1.1) < 0.01,
			"0216's node 11: (1.3, 1.2, 1.1) after the import: %s (re-export the stage)" % top)
	scene.free()


## Every stage in res://assets, set up as the viewer does: each surface draws with one of the port's shaders, StageShade's or
## StageTex's env pass, whose values GammaFrame decodes; a material of Godot's own would write linear ones.
func _every_surface() -> void:
	var stages := 0
	var surfaces := 0
	var lost := {}
	var files := DirAccess.get_files_at("res://assets") if DirAccess.dir_exists_absolute("res://assets") else PackedStringArray()
	for f in files:
		if not (f.begins_with("stage_") and f.ends_with(".glb")):
			continue
		stages += 1
		var node := (load("res://assets/" + f) as PackedScene).instantiate()
		BoutViewer.apply_gs_blend(node)
		var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
		var ex: Dictionary = root.get_meta("extras", {})
		BoutViewer.order_stage_nodes(root, ex.get("sc3_stage_anim", {}))
		var tex := StageTex.new(ex.get("sc3_stage_tex", {}))
		tex.bind(root)
		BoutViewer.shade_stage(root, ex, tex)
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count() if mi.mesh else 0:
				surfaces += 1
				if not mi.get_active_material(s) is ShaderMaterial:
					lost[f] = lost.get(f, []) + ["%s/%d" % [mi.name, s]]
		node.free()
	if stages == 0:
		print("SKIP: no stage in res://assets (make import)")
		return
	print("stage surfaces: %d on %d stages" % [surfaces, stages])
	check(lost.is_empty(), "every stage surface draws with a shader of the port: %s do not" % [lost])


## The stages' alpha test (stage-geometry.md 4.1: TEST_1 0x5002d draws the pixels of As > 2): the opaque materials' is the glb's
## cutoff (MASK, 3 / 128), a blend's the meta StageTex.bind gives it from extras.sc3_stage_tex.tests, and the shader drops its
## fragments of a lower ALPHA, the node's fade in it (the weight scales the vertex alpha before the GS, 3.2).
## A material without a test has no such line.  Regression: the
## test was a >= 2 / 128 and a blend's was left out, so the texels at 2 / 128 and below were blended.
func _alpha_test() -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	var mesh := ArrayMesh.new()
	var mats: Array[StandardMaterial3D] = []
	var names := ["stage_tex_00", "stage_tex_01__add", "stage_tex_02", "stage_tex_03"]
	for i in 4:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mats.append(StandardMaterial3D.new())
		mats[i].resource_name = names[i]
		mats[i].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		mesh.surface_set_material(i, mats[i])
	mats[1].blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mats[1].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats[3].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mats[3].alpha_scissor_threshold = 3.0 / 128.0
	var bare := MeshInstance3D.new()                     # a blended draw without a texture bind (0291's rings): apply_gs_blend
	bare.mesh = ArrayMesh.new()
	(bare.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var bare_mat := StandardMaterial3D.new()
	bare_mat.resource_name = "stage_untextured_blend"
	bare.mesh.surface_set_material(0, bare_mat)
	BoutViewer.apply_gs_blend(bare)
	check(bare_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "stage_untextured_blend blends")
	bare.free()
	var test := StageMips.ALPHA_TEST
	check(test.contains("if (ALPHA < cutoff)") and test.contains("discard;"), "the line drops ALPHA below the cutoff")
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	root.add_child(mi)
	BoutViewer.apply_gs_blend(root)
	StageTex.new({tests = [{materials = ["stage_tex_00", "stage_tex_01__add"], above = 2.0}]}).bind(root)   # 02: no test
	check(mats.map(StageShade.alpha_cutoff) == [3.0 / 128.0, 3.0 / 128.0, 0.0, 3.0 / 128.0], "the materials' cutoffs")
	var sh := BoutViewer.shade_stage(root, {"sc3_light": {"states": [DECK]}})
	check(sh.mats.size() == 4, "each takes a material (%d)" % sh.mats.size())
	for i in 4:
		var sm := mi.get_surface_override_material(i) as ShaderMaterial
		var frag := sm.shader.code.get_slice("void fragment()", 1)
		check(frag.contains(test) == (i < 2), "%s, the test's line" % names[i])
		check(i == 2 or sm.get_shader_parameter("cutoff") == 3.0 / 128.0, "%s at 3 / 128" % names[i])
		if i < 2:
			check(frag.find(test) > frag.find("ALPHA *="), "%s, on the faded alpha" % names[i])
			check(not frag.contains("ALPHA_SCISSOR"), "%s stays blended" % names[i])
			check(sm.shader.code.contains("blend_add") == (i == 1), "%s, its blend" % names[i])
	root.free()


## The imported stage's materials (0216): an alpha-tested one's threshold is 3 / 128, and every blended one that the extras list
## has its cutoff after StageTex.bind.
func _real_tests() -> void:
	var path := "res://assets/stage_0216.glb"
	if not ResourceLoader.exists(path):
		return
	var scene := (load(path) as PackedScene).instantiate()
	var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
	var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_tex", {})
	var listed := []
	for t: Dictionary in ex.get("tests", []):
		listed.append_array(t.materials)
	check(not listed.is_empty(), "stage_0216.glb lists its tested blends (re-export the stage)")
	StageTex.new(ex).bind(root)
	var masks := 0
	var blends := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null:
				continue
			var mask := mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			var tested := mask or listed.has(mat.resource_name)
			masks += int(mask)
			blends += int(tested and not mask)
			check(is_equal_approx(StageShade.alpha_cutoff(mat), 3.0 / 128.0 if tested else 0.0),
					"%s: cutoff %s" % [mat.resource_name, StageShade.alpha_cutoff(mat)])
	check(masks > 0 and blends > 0, "stage_0216.glb: tested surfaces (%d opaque, %d blended)" % [masks, blends])
	scene.free()


func _real() -> void:
	_real_tests()
	var path := "res://assets/stage_0102.glb"
	if not ResourceLoader.exists(path):
		return
	var scene := (load(path) as PackedScene).instantiate()
	var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
	var ex: Dictionary = root.get_meta("extras", {})
	var tex := StageTex.new(ex.get("sc3_stage_tex", {}))
	tex.bind(root)
	var sh := StageShade.new(ex.get("sc3_light", {}))
	check(sh.states.size() == 11, "stage_0102.glb: eleven light states, three of them the skinned packets' (%d)" % sh.states.size())
	var deck := -1
	for i in sh.states.size():
		var s: Dictionary = sh.states[i]
		if int(s.program) == 1 and int(s.mode) == 4 and s.ambient[0] == 0.0 and s.diffuse[0] == 1.0:
			deck = i + 1
	check(deck > 0, "the deck's state")
	check(sh.bind(root) > 0, "stage_0102.glb: lit materials")
	var env_kept := 0
	for e in tex.env:
		if e.shader:
			env_kept += 1
	var env_shaders := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var o := (mi as MeshInstance3D).get_surface_override_material(s) as ShaderMaterial
			if o and o.shader.code.contains("env_tex"):
				env_shaders += 1
	check(env_kept > 0 and env_shaders > 0, "the env passes keep StageTex's shader")
	scene.free()
