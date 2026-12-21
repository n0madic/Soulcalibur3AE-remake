class_name StageShade
extends RefCounted
## The stage's VU1 vertex lighting (docs/formats/stage-geometry.md 4.2; A10): every block selects a micro-program (op 1) and
## loads its constants (op 0xb, FUN_00109100) from the model's colour table and the block of light channel 0 (the render
## context entry type 7 of the stage model).  The colour paths are the fighters' (FighterLight):
##   path 0 (programs 0 / 5):  c = vc x A
##   path 1 (program 1):       c = min(vc x (A + sum_i<4 C_i max(0, n . d_i)), 255/128)
##   path 2 (program 2):       three lights and the highlight of the specular entry [L: the fighters' program 792], its
##                             direction the half vector of block +0x00 and the eye at the node's translation (the transform
##                             tuple (8, p), FUN_00104300 -> FUN_001041f8; FighterLight.half_vector) [L: the instance's
##                             matrix element 0 instead in the model modes 1 / 3, which the stage's are not known to be]
## with A and C_i from FighterLight.constants (0102's deck, colour 0 + the ambient and colour 1 x the diffuse colours, facing up:
## A + sum = (0.72, 0.65, 0.87)).  `n . d_i` is the world normal against the world direction (the lighting matrix of the
## transform tuple (7, p) holds the directions in the node's frame), so a moving node turns under the light.
##
## The draws' states (extras.sc3_light.states, tools/sc3_gltf.light_states) are rows 1.. of a float texture the shader reads by
## the vertex's TEXCOORD_1.x (row 0: vc alone, the skinned packets); the last row holds the directions.  Every stage material
## but the env passes (StageTex's overrides) gets a ShaderMaterial with its transparency, blend and depth modes (Cd x As,
## `__mul`, unlit: the light does not reach the alpha it uses, FighterLight.MUL_COLOUR), both sides drawn but the back faces of the draws whose
## micro-program culls them (TEXCOORD_1.y = 1, model.md 2.2 "Back-face culling": the screen's winding, as the VU tests it); the
## texel is modulated in its stored (gamma) values and clamped like the GS (FighterLight.gs_modulate).  The transparent ones
## shade themselves under the fighters' shadow mask (`shade_kind`: their shaders hold ShadowPass.mask_glsl).  The source
## materials stay the state of StageTex's flip-books and op-8 UV offsets: sync() copies their texture and offset.  The texel is
## read at the GS's mip level (StageMips: the view depth's LOD with the descriptor's own levels, the base level without).
## The alpha test (TEST_1 0x5002d: the GS draws As > 2) drops the fragments below `alpha_cutoff`, a blend's too.
## Under --light=off (`bind_unlit`) the stage keeps Godot's materials, those with the game's levels and the blends with an alpha
## test in StageMips.godot's copy.
## The vertex colours reach 2.0, but Godot's import keeps them in 8 bits, clipped at 1: the export divides those of a
## material above 1 by their maximum (extras.sc3_stage_tex.colour_scales) and the shaders multiply it back (`colour_scale`): after StageTex.bind,
## which puts it on the materials.
## Regression: 194,571 of the 65 stages' 3,513,587 vertices drew darker than their colours, lit or not.

const BRIGHTNESS := 1.0                   # the stage model's context entry type 8 in a bout (1.0000001 -> 1 on 0216 [C capture])
const CUTOFF := "sc3_cutoff"              # a tested blend's material meta: its `alpha_cutoff` (StageTex.bind)
const COLOUR_SCALE := "sc3_colour_scale"  # a material's meta: what its vertex colours are multiplied by (StageTex.bind)
const PLAIN := 0                          # state row of the draws without constants
const COLUMNS := 8                        # A + path, C_0..3, spec colour, spec words, spec +0x1c
const SHADER := """
shader_type spatial;
render_mode unshaded, %s;
uniform sampler2D tex : filter_linear_mipmap, repeat_enable, hint_default_white;   // the stored (gamma) values, as the GS reads them
uniform highp sampler2D states : filter_nearest;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
uniform float cutoff = 0.5;
uniform float clamp_max;
uniform float colour_scale = 1.0;
uniform vec4 mip = vec4(0.0, 0.0, 1.0, 1.0);   // the GS's level (StageMips.params; NONE: the base level)
varying vec3 lit;
//MASK_GLSL
//LOD_GLSL

void vertex() {
	UV = UV * uv_scale.xy + uv_offset.xy;
	COLOR.rgb *= colour_scale;
	int s = int(UV2.x + 0.5);
	int dirs = textureSize(states, 0).y - 1;
	vec4 a = texelFetch(states, ivec2(0, s), 0);
	int path = int(a.w + 0.5);
	if (path == 0) {
		lit = COLOR.rgb * a.rgb;
	} else {
		vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 l = a.rgb;
		int lights = path == 2 ? 3 : 4;
		for (int i = 0; i < lights; i++) {
			l += texelFetch(states, ivec2(1 + i, s), 0).rgb * max(0.0, dot(n, texelFetch(states, ivec2(i, dirs), 0).xyz));
		}
		vec3 c = COLOR.rgb * l;
		if (path == 2) {
			vec4 w = texelFetch(states, ivec2(6, s), 0);
			vec3 sb = texelFetch(states, ivec2(4, dirs), 0).xyz;
			vec3 e = normalize(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
			float d = dot(n, e == -sb ? sb : normalize(e + sb));
			float sp = max(0.0, d + w.x) * w.w + min(max(0.0, d + w.y) * texelFetch(states, ivec2(7, s), 0).x, w.z);
			c += texelFetch(states, ivec2(5, s), 0).rgb * sp;
		}
		lit = min(c, vec3(clamp_max));
	}
}

void fragment() {
	if (UV2.y > 0.5 && !FRONT_FACING) {   // a culled micro-program's back face: the VU drops it on the screen's winding
		discard;
	}
	vec4 t = textureLod(tex, UV, gs_lod(-VERTEX.z, mip));
	vec3 c = min(t.rgb * lit, vec3(1.0));
//COLOUR
//MASK_SHADE
	ALBEDO = c;
	%s
}
"""
const BLEND := {BaseMaterial3D.BLEND_MODE_MIX: "blend_mix", BaseMaterial3D.BLEND_MODE_ADD: "blend_add",
		BaseMaterial3D.BLEND_MODE_SUB: "blend_sub", BaseMaterial3D.BLEND_MODE_MUL: "blend_mul"}
## Cd x As: the texel's alpha (in the RGB, tools/sc3_gltf.py `gs_rgba`) x the vertex alpha, which the stage export holds in the
## colours' RGB too, with alpha 1 (sc3_gltf.stage_gltf `colour_uv`; the fighters' keep it in COLOR.a, FighterLight.MUL_COLOUR).
## Regression: read from COLOR.a it was left out: ten surfaces of 0054, 0061, 0324, 0331, 0372 and 0660 (0372's floor shadow).
const MUL_COLOUR := "\tc = min(t.rgb * COLOR.r, vec3(1.0));"
const DEPTH := {BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY: "depth_draw_opaque", BaseMaterial3D.DEPTH_DRAW_ALWAYS: "depth_draw_always",
		BaseMaterial3D.DEPTH_DRAW_DISABLED: "depth_draw_never"}

var states: Array = []                    # the op 0xb states of extras.sc3_light, row i + 1
var image: Image
var texture: ImageTexture
var mats: Array = []                      # [{src: BaseMaterial3D, sm: ShaderMaterial, tex, offset, godot: bind_unlit's (a vec2 offset)}]
var _shaders := {}                        # render modes + alpha line -> Shader


func _init(extras: Dictionary) -> void:
	states = extras.get("states", [])
	image = Image.create_empty(COLUMNS, states.size() + 2, false, Image.FORMAT_RGBAF)
	for s in states.size() + 1:
		image.set_pixel(0, s, Color(1, 1, 1, 0))      # vc alone until the first update
	texture = ImageTexture.create_from_image(image)


## Give every lit surface under `root` its shader material (one per source material); returns the count of materials.  Without
## states (`--light=off`, a glb before extras.sc3_light) the stage keeps its materials: vertex colours alone (--light=off's
## mip-mapped ones at the GS's level: `bind_unlit`).
func bind(root: Node) -> int:
	if states.is_empty():
		return 0
	order_opaque(root)
	var made := {}
	_bind(root, made)
	return made.size()


## The opaque and alpha-tested materials under `root` draw in the order of their last use in the stream, by their render
## priorities (`root`'s nodes and their surfaces are in its order), before every priority-0 draw: of two opaque draws at one
## depth the GS shows the later one (ZTST GEQUAL, stage-geometry.md 4.1 "Coplanar opaque draws").  The marks and redraws of
## FighterLight and StageGlow draw with the transparent ones, after all of these.  Regression: Godot shows the one its shader's
## and material's ids put last, which depend on what was loaded before: 0660 got the rubble under its floor's tiles; in the order
## of the first use 0028 had 40 pixels of a view wrong.
static func order_opaque(root: Node) -> void:
	var used := {}
	for mi: MeshInstance3D in ([root] if root is MeshInstance3D else []) + root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count() if mi.mesh else 0:
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or mi.get_surface_override_material(s) != null:
				continue
			if mat.transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR]:
				used.erase(mat)                          # to the end: a Dictionary keeps the order its keys came in
				used[mat] = true
	var rank := Material.RENDER_PRIORITY_MIN
	for mat: BaseMaterial3D in used:
		mat.render_priority = mini(rank, Material.RENDER_PRIORITY_MAX)
		rank += 1


func _bind(node: Node, made: Dictionary) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or mi.get_surface_override_material(s) != null:
				continue
			if not made.has(mat):
				made[mat] = _material(mat)
			mi.set_surface_override_material(s, made[mat])
	for c in node.get_children():
		_bind(c, made)


func _material(mat: BaseMaterial3D) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = shader_for(mat)
	sm.render_priority = mat.render_priority
	sm.set_shader_parameter("tex", mat.albedo_texture)
	sm.set_shader_parameter("states", texture)
	sm.set_shader_parameter("uv_scale", mat.uv1_scale)
	sm.set_shader_parameter("uv_offset", mat.uv1_offset)
	sm.set_shader_parameter("cutoff", alpha_cutoff(mat))
	sm.set_shader_parameter("clamp_max", FighterLight.CLAMP)
	sm.set_shader_parameter("colour_scale", mat.get_meta(COLOUR_SCALE, 1.0))
	sm.set_shader_parameter("mip", StageMips.of(mat))
	mats.append({src = mat, sm = sm, tex = mat.albedo_texture, offset = mat.uv1_offset})
	return sm


## The FighterLight kind (BLEND, ADD, SUB) a transparent source material shades itself as under the shadow pass's mask, -1 for
## the opaque and alpha-tested ones, which the pass shades with the opaque scene: the stage's blended section is drawn in buffer
## set 0, before the fighters' late layers and End, without z writes (formats/model.md 2.2 "Draw sections"), so End darkens its
## layers on the opaque scene's mask as it darkens the fighters' (docs/05 3 "Shadows").
static func shade_kind(mat: BaseMaterial3D) -> int:
	match mat.blend_mode:
		BaseMaterial3D.BLEND_MODE_ADD:
			return FighterLight.ADD
		BaseMaterial3D.BLEND_MODE_SUB:
			return FighterLight.SUB
		BaseMaterial3D.BLEND_MODE_MIX:
			if mat.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH,
					BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]:
				return FighterLight.BLEND
	return -1


## The alpha test of a source material as the least a = As / 128 it draws, 0 without one: an alpha-tested opaque one's is the glb's
## alphaCutoff (tools/sc3_gltf.py `gs_material_params`: As > 2 -> 3 / 128), a blend's, which glTF does not hold, the meta CUTOFF
## (extras.sc3_stage_tex.tests).  Regression: the glb's was 2 / 128, which drew the texels at 2 themselves, and a blend's test
## was left out.
static func alpha_cutoff(mat: BaseMaterial3D) -> float:
	if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		return mat.alpha_scissor_threshold
	return mat.get_meta(CUTOFF, 0.0)


## The shader of a source material's modes: opaque, alpha scissor, or blended by vertex alpha x texel alpha (x the node's
## fade, GeometryInstance3D.transparency, which starts ALPHA), the fragments below its alpha test's `cutoff` dropped.
func shader_for(mat: BaseMaterial3D) -> Shader:
	var modes := ["cull_disabled", BLEND.get(mat.blend_mode, "blend_mix"),
			DEPTH.get(mat.depth_draw_mode, "depth_draw_opaque")]
	var alpha := ""
	match mat.transparency:
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			alpha = "ALPHA = t.a * COLOR.a;\n\tALPHA_SCISSOR_THRESHOLD = cutoff;"
		BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			alpha = "ALPHA *= t.a * COLOR.a;"
		BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
			modes.append("depth_prepass_alpha")
			alpha = "ALPHA *= t.a * COLOR.a;"
	if alpha.begins_with("ALPHA *= ") and alpha_cutoff(mat) > 0.0:
		alpha += StageMips.ALPHA_TEST
	if mat.no_depth_test:
		modes.append("depth_test_disabled")
	var kind := shade_kind(mat)
	var key := ", ".join(modes) + alpha + str(kind)
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = (SHADER % [", ".join(modes), alpha]).replace("//LOD_GLSL", StageMips.GLSL)
		if mat.blend_mode == BaseMaterial3D.BLEND_MODE_MUL:
			sh.code = sh.code.replace("//COLOUR", MUL_COLOUR)
		if kind >= 0:
			sh.code = sh.code.replace("//MASK_GLSL", ShadowPass.mask_glsl()) \
					.replace("//MASK_SHADE", FighterLight.MASK_SHADE % FighterLight.SHADED[kind])
		_shaders[key] = sh
	return _shaders[key]


## This frame's block of channel 0 (StageLights.block) into the state rows.
func update(block: Dictionary, bright := BRIGHTNESS) -> void:
	for i in states.size():
		var k := FighterLight.constants(states[i], block, bright)
		var row := i + 1
		var amb: Vector3 = k.ambient
		image.set_pixel(0, row, Color(amb.x, amb.y, amb.z, k.program))
		var cols: PackedVector3Array = k.colours
		for c in 4:
			image.set_pixel(1 + c, row, Color(cols[c].x, cols[c].y, cols[c].z))
		var sc: Vector3 = k.spec_colour
		var w: Vector4 = k.spec_words
		image.set_pixel(5, row, Color(sc.x, sc.y, sc.z))
		image.set_pixel(6, row, Color(w.x, w.y, w.z, w.w))
		image.set_pixel(7, row, Color(k.spec_last, 0, 0))
	var last := states.size() + 1
	for i in 4:
		var d: Vector3 = block.dirs[i + 1]
		image.set_pixel(i, last, Color(d.x, d.y, d.z))
	var sd: Vector3 = block.dirs[0]
	image.set_pixel(4, last, Color(sd.x, sd.y, sd.z))
	texture.update(image)


## The source materials' texture and UV offset (StageTex's flip-books and op 8) into their shader materials; every frame.
func sync() -> void:
	for m in mats:
		var src: BaseMaterial3D = m.src
		if src.albedo_texture != m.tex:
			m.tex = src.albedo_texture
			(m.sm as ShaderMaterial).set_shader_parameter("tex", m.tex)
		if src.uv1_offset != m.offset:
			m.offset = src.uv1_offset
			(m.sm as ShaderMaterial).set_shader_parameter("uv_offset",
					Vector2(m.offset.x, m.offset.y) if m.get("godot", false) else m.offset)


## The stage in Godot's own shading (the viewer's --light=off: no states, the stage on its vertex colours alone): every surface
## under `root` whose material has the game's mip levels (StageMips' meta: StageTex.bind gave them) draws StageMips.godot's copy
## of it, read at the GS's level, and so do a blend with an alpha test (`alpha_cutoff`), which Godot's own material cannot
## drop fragments for, and a material with vertex colours above 1 (COLOUR_SCALE); the others keep theirs (a descriptor without levels: its glb sampler has none, Godot reads the
## base level as the GS does), and so do the surfaces with an override (StageTex's env passes).  `sync` keeps the copies'
## texture and offset (the flip-books, op 8).  Regression: under --light=off the 670 mip-mapped stage materials read the level
## Godot picks from the screen derivatives, trilinear.  The opaque materials draw in the stream's order
## (`order_opaque`).  Returns the count of materials with a copy.
func bind_unlit(root: Node) -> int:
	order_opaque(root)
	var made := {}
	for mi: MeshInstance3D in ([root] if root is MeshInstance3D else []) + root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or mi.get_surface_override_material(s) != null:
				continue
			var test: float = mat.get_meta(CUTOFF, 0.0)
			if not StageMips.levelled(mat) and test == 0.0 and not mat.has_meta(COLOUR_SCALE):
				continue
			if not made.has(mat):
				made[mat] = StageMips.godot(mat, StageMips.of(mat), test)
				mats.append({src = mat, sm = made[mat], tex = mat.albedo_texture, offset = mat.uv1_offset, godot = true})
			mi.set_surface_override_material(s, made[mat])
	return made.size()


## The shader's vertex colour on the CPU (tests): state row `s` (0 = vc alone), world normal `n`, packet colour `vc` (1 = 128),
## the eye and the node's translation (path 2's half vector).
func vertex_colour(s: int, n: Vector3, vc: Vector3, block: Dictionary, bright := BRIGHTNESS, eye := Vector3.ZERO,
		node := Vector3.ZERO) -> Vector3:
	if s == PLAIN:
		return vc
	return FighterLight.vertex_colour(FighterLight.constants(states[s - 1], block, bright), n, vc, eye, node)
