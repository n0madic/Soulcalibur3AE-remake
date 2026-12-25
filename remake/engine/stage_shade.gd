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
## the vertex's TEXCOORD_1.x (row 0: vc alone, the skinned packets); the last row holds the directions and the fog (GsFog, of the states whose
## op 0xb mode has bit 2 clear).  Every stage material
## but the env passes (StageTex's overrides) gets a ShaderMaterial with its transparency, blend and depth modes (Cd x As,
## `__mul`, unlit: the light does not reach the alpha it uses, FighterLight.MUL_COLOUR), both sides drawn but the back faces of the draws whose
## micro-program culls them (TEXCOORD_1.y = 1, model.md 2.2 "Back-face culling": the screen's winding, as the VU tests it); the
## texel is modulated in its stored (gamma) values and clamped like the GS (FighterLight.gs_modulate).  The transparent ones
## shade themselves under the fighters' shadow mask (`shade_kind`: their shaders hold ShadowPass.mask_glsl).  The source
## materials stay the state of StageTex's flip-books and op-8 UV offsets: sync() copies their texture and offset.  The texel is
## read at the GS's mip level (StageMips: the view depth's LOD with the descriptor's own levels, the base level without).
## The alpha test (TEST_1 0x5002d: the GS draws As > 2) drops the fragments below `alpha_cutoff`, a blend's too.
## Under --light=off no `update` runs: every state row keeps (1, 1, 1) and program 0, the vertex colours alone.
## The vertex colours reach 2.0, but Godot's import keeps them in 8 bits, clipped at 1: the export divides those of a
## material above 1 by their maximum (extras.sc3_stage_tex.colour_scales) and the shaders multiply it back (`colour_scale`): after StageTex.bind,
## which puts it on the materials.  The vertex alphas the same (`alpha_scales`, `vertex_alpha_scale`): regression, the export clipped
## them at 1, 0428's light shafts (192: As up to 1.5) and layers of 0372, 0358, 0074 and 0778 among them.
## Regression: 194,571 of the 65 stages' 3,513,587 vertices drew darker than their colours, lit or not.

const CUTOFF := "sc3_cutoff"              # a tested blend's material meta: its `alpha_cutoff` (StageTex.bind)
const COLOUR_SCALE := "sc3_colour_scale"  # a material's meta: what its vertex colours are multiplied by (StageTex.bind)
const ALPHA_SCALE := "sc3_alpha_scale"    # and its vertex alphas (extras.sc3_stage_tex.alpha_scales)
const TEXEL_SCALE := "sc3_texel_scale"    # and its texels' alphas, the GS's bytes (extras.sc3_stage_tex.texel_scales): As = At x Av up to 1.99
## What a material draws with (`material_for`): itself, or one end of a layer that reads the frame under it (StageUnder): the layer
## (blended by the alpha under it, the same drawn opaque, subtracting from the colour under it) or a draw under one (writing its
## alpha, collecting its blend, or writing its distance for the shadows' mask).
enum { USE_DRAW, USE_BY_ALPHA, USE_SOLID, USE_SUB, USE_WRITE_ALPHA, USE_COLLECT, USE_WRITE_Z }
const PLAIN := 0                          # state row of the draws without constants
const NO_RANK := -1                       # `opaque_ranks`: a blended surface
const RANK_MARGIN := 0.05                 # m around the boxes there: two nearly coplanar draws meet (stage-geometry.md 4.1)
const COLUMNS := 8                        # A + path, C_0..3, spec colour, spec words, spec +0x1c + fogged (GsFog)
## A lit draw's normal length in its light state's fraction (a skinned one's StageAnim.skin_normals, a rigid one's the glb's):
## state + (length - 1) / NORMAL_STEP, lengths up to NORMAL_TOP (the fraction stays below a half).  The skinned nodes' bones have
## no scale and a sheared node's unit rows make sqrt(3) at most, but
## for 0414's twelve of no number (tools/a5_parse.py `vu_numbers`), which the top stands for: the lights saturate on them.
const NORMAL_STEP := 4.0
const NORMAL_TOP := 2.5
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
uniform float vertex_alpha_scale = 1.0;
uniform float texel_scale = 1.0;
uniform vec4 mip = vec4(0.0, 0.0, 1.0, 1.0);   // the GS's level (StageMips.params; NONE: the base level)
varying vec4 lit_w;                              // the lit colour and 1, x gs_w (GsDepth.CORNER_GLSL)
varying vec2 own_w;                              // the packet's alpha and red, x gs_w
varying vec2 fog_fw;                              // GsFog's fog_vary, 1 for a draw without
varying vec3 fog_colour;
//MASK_GLSL
//LOD_GLSL
//FOG_GLSL
//BLEND_GLSL
//CORNER_GLSL
//NODE_NORMAL_GLSL

void vertex() {
	UV = UV * uv_scale.xy + uv_offset.xy;
	COLOR = vec4(gs_packet(COLOR.r, colour_scale), gs_packet(COLOR.g, colour_scale), gs_packet(COLOR.b, colour_scale),
			gs_packet(COLOR.a, vertex_alpha_scale));
	int s = int(UV2.x + 0.5);
	int dirs = textureSize(states, 0).y - 1;
	vec4 a = texelFetch(states, ivec2(0, s), 0);
	int path = int(a.w + 0.5);
	vec3 lit;
	if (path == 0) {
		lit = COLOR.rgb * a.rgb;
	} else {
		// the normal is as long as the micro-program's sum of a skinned node (StageAnim.skin_normals) or a rigid node's rows make it
		float len = 1.0 + (UV2.x - float(s)) * 4.0;
		vec3 own = NORMAL * (len > 2.4 ? 1.0e15 : len);
		mat3 rows = node_rows(CUSTOM0.xyz, CUSTOM1.xyz, CUSTOM2.xyz, MODEL_MATRIX);
		vec3 n = rows * own;
		vec3 l = a.rgb;
		int lights = path == 2 ? 3 : 4;
		for (int i = 0; i < lights; i++) {
			l += texelFetch(states, ivec2(1 + i, s), 0).rgb * max(0.0, dot(n, texelFetch(states, ivec2(i, dirs), 0).xyz));
		}
		vec3 c = COLOR.rgb * l;
		if (path == 2) {
			vec4 w = texelFetch(states, ivec2(6, s), 0);
			// FUN_001041f8: the half vector in the node's frame, unit there
			vec3 sb = texelFetch(states, ivec2(4, dirs), 0).xyz * rows;
			vec3 e = normalize(CAMERA_POSITION_WORLD - node_origin(CUSTOM0, CUSTOM1, CUSTOM2, MODEL_MATRIX)) * rows;
			float d = dot(own, e == -sb ? sb : normalize(e + sb));
			float sp = max(0.0, d + w.x) * w.w + min(max(0.0, d + w.y) * texelFetch(states, ivec2(7, s), 0).x, w.z);
			c += texelFetch(states, ivec2(5, s), 0).rgb * sp;
		}
		lit = min(c, vec3(clamp_max));
	}
	vec4 at = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	bool dropped = UV2.y > 0.1;           // GsDepth.DROPPED
	POSITION = gs_corner(PROJECTION_MATRIX, at, dropped);
	lit_w = vec4(gs_vertex(lit), 1.0) * gs_w(PROJECTION_MATRIX, at, dropped);
	own_w = COLOR.ar * lit_w.w;
	fog_fw = vec2(1.0);
	if (texelFetch(states, ivec2(7, s), 0).y > 0.5) {
		fog_fw = fog_vary(lit_w.w, texelFetch(states, ivec2(6, dirs), 0));
		fog_colour = texelFetch(states, ivec2(5, dirs), 0).rgb;
	}
}

void fragment() {
	if (UV2.y > 0.5 && !FRONT_FACING) {   // a culled micro-program's back face: the VU drops it on the screen's winding
		discard;
	}
	vec4 t = textureLod(tex, UV, gs_lod(-VERTEX.z, mip));
	t.a *= texel_scale;
	vec3 lit = lit_w.rgb / lit_w.w;
	vec2 own = own_w / lit_w.w;
	vec3 c = gs_byte(fog_mix(gs_modulate(t.rgb, lit), fog_colour, fog_fw));
	float share = gs_share(t.a, own.x);    // As of the packet's alpha
//COLOUR
//MASK_SHADE
	ALBEDO = c;
	%s
}
"""
const BLEND := {BaseMaterial3D.BLEND_MODE_MIX: "blend_mix", BaseMaterial3D.BLEND_MODE_ADD: "blend_add",
		BaseMaterial3D.BLEND_MODE_SUB: "blend_sub", BaseMaterial3D.BLEND_MODE_MUL: "blend_mul",
		BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA: "blend_premul_alpha"}
## Cd x As: the texel's alpha (in the RGB, tools/sc3_gltf.py `gs_rgba`) x the vertex alpha, which the stage export holds in the
## colours' RGB too, with alpha 1 (sc3_gltf.stage_gltf `colour_uv`; the fighters' keep it in COLOR.a, FighterLight.MUL_COLOUR).
## Regression: read from COLOR.a it was left out: ten surfaces of 0054, 0061, 0324, 0331, 0372 and 0660 (0372's floor shadow).
## Above 1 it brightens the frame (0236, 0270, 0284, 0298, 0550 .., texels up to 255 / 128).  Regression: clipped at 1, there and
## in the export.  The picture's own alpha stays 1: blend_mul multiplies the frame's alpha, the glow's marks (StageGlow), by ALPHA.
## The node's fade is in the vertex alpha (ALPHA's start, as in BLEND_ALPHA).
const MUL_COLOUR := "\tc = vec3(gs_share(t.r * texel_scale, own.y * ALPHA));\n\tt.a = 1.0;\n\tshare = 1.0;"
## As of a blended draw: ALPHA begins as the node's fade, which the game multiplies into the vertex alpha.
const BLEND_ALPHA := "ALPHA = gs_share(t.a, own.x * ALPHA);"
## Cs x As + Cd and Cd - Cs x As: what the shift of the GS's product leaves (GsDepth.BLEND_GLSL `gs_layer`).
const LAYER_COLOUR := {BaseMaterial3D.BLEND_MODE_ADD: "\tc = gs_layer(c, gs_share(t.a, own.x * ALPHA), false);",
		BaseMaterial3D.BLEND_MODE_SUB: "\tc = gs_layer(c, gs_share(t.a, own.x * ALPHA), true);"}
## Cd x As as Godot's premultiplied blend ALBEDO + Cd x (1 - ALPHA), ALPHA below 0 where As is above 1, and under the shadows'
## mask: End makes S A + (1 - A) Cd As of it, the frame below is S A + (1 - A) Cd already, S A (1 - As) are added.  Regression: that
## was left out, 7 levels of red on 0414's shadowed floor under its light map (As up to 2).
const MUL_OVER := "ALPHA = 1.0 - c.r;\n\tALBEDO = vec3(0.0);"
const MUL_SHADE := "\n" + FighterLight.MASK_SHADE % "ALBEDO = sdw_colour * (sdw_alpha * ALPHA);"
## Cs + Cd x As (0102's shadow under the ship's gate): Godot's premultiplied blend is ALBEDO + Cd x (1 - ALPHA).  Regression:
## drawn as Cd x As, without its own colour, the deck's strip there was up to 25 levels too dark.
const OVER_ALPHA := "ALPHA = 1.0 - share;"
## The alpha of an opaque draw among the blended ones (DrawLayers `late_copy`): its fade alone, its alpha test on its As.
const LATE_ALPHA := "ALPHA *= 1.0;\n\tif (share < cutoff) {\n\t\tdiscard;\n\t}"
## The shaders' ends of the layers that read the frame and the draws under them (`USE_*`): the texture `under` is StageUnder's.
const UNDER := "uniform sampler2D under : filter_nearest, repeat_disable, hint_default_black;\n"
const FRAME := "uniform sampler2D frame : hint_screen_texture, filter_nearest, repeat_disable;\nuniform bool full = true;\n"
## The alpha under the layer; the full one where the opaque scene hides the draw that wrote it (`behind`: `WRITE_ALPHA`'s view
## distance, a half float, against the depth buffer's).
const DEPTH_SLACK := 0.998                # of a distance: a half float keeps it to 1 / 1024 at least
const BY_ALPHA := """vec2 u = textureLod(under, SCREEN_UV, 0.0).rg;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth, SCREEN_UV, 0.0).r, 1.0);
	ALPHA = u.g * %f > -scene.z / scene.w ? 1.0 : u.r;
	ALBEDO = gs_layer(ALBEDO, ALPHA, false);""" % DEPTH_SLACK
const DEPTH_OF := "uniform sampler2D depth : hint_depth_texture, filter_nearest, repeat_disable;\n"
const SOLID := "ALBEDO *= textureLod(under, SCREEN_UV, 0.0).r;"
## Cd - Cs x As, no more than what is there (the GS clamps the difference at 0, COLCLAMP): the frame under the layer is the
## opaque scene under the blends collected in `under`.  `full`: and from 1 at most, as the draws before it left the GS's frame;
## off over another such layer, which took that excess out already (0428's node 132 over 30).
const SUB_OUT := """
	vec4 u = textureLod(under, SCREEN_UV, 0.0);
	vec3 d = max(textureLod(frame, SCREEN_UV, 0.0).rgb * (1.0 - u.a) + u.rgb, vec3(0.0));
	ALBEDO = min(ALBEDO + (full ? max(d - vec3(1.0), vec3(0.0)) / max(ALPHA, 1e-4) : vec3(0.0)), d / max(ALPHA, 1e-4));"""
const WRITE_ALPHA := "ALBEDO = vec3(a, -VERTEX.z, 0.0);\n\tALPHA = 1.0;"
## The distance in two halves, the rounded one and what it left out: a half alone keeps 4 mm at 5 m (ShadowPass sdw_blend_distance).
const WRITE_Z := "float d = -VERTEX.z;\n\tfloat h = unpackHalf2x16(packHalf2x16(vec2(d, 0.0))).x;\n\tALBEDO = vec3(h, d - h, 0.0);\n\tALPHA = 1.0;"
const HIDE := "ALBEDO = vec3(0.0);\n\tALPHA = 0.0;"        # an opaque draw among them: its depth alone
## A draw's blend as `ALBEDO + (1 - ALPHA) x` what is under it (Godot's premultiplied blend), by its blend mode.
const COLLECT := {BaseMaterial3D.BLEND_MODE_MIX: "ALBEDO *= a;\n\tALPHA = a;",
		BaseMaterial3D.BLEND_MODE_ADD: "ALBEDO *= a;\n\tALPHA = 0.0;",
		BaseMaterial3D.BLEND_MODE_SUB: "ALBEDO *= -a;\n\tALPHA = 0.0;",
		BaseMaterial3D.BLEND_MODE_MUL: MUL_OVER,
		BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA: "ALPHA = 1.0 - a;"}
const DEPTH := {BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY: "depth_draw_opaque", BaseMaterial3D.DEPTH_DRAW_ALWAYS: "depth_draw_always",
		BaseMaterial3D.DEPTH_DRAW_DISABLED: "depth_draw_never"}

var states: Array = []                    # the op 0xb states of extras.sc3_light, row i + 1
var image: Image
var texture: ImageTexture
var mats: Array = []                      # [{src: BaseMaterial3D, sm: ShaderMaterial}]
var sources: Array = []                   # [{src, sms: [ShaderMaterial] (every material made of it), tex, offset: what they hold}]
var _source_at := {}                      # src -> its index in `sources`
var marked := false                       # the glow reads the frame's alpha (extras.sc3_glow_mask, StageGlow): Cd x As leaves it as it
										  #   is, drawn as blend_mul, unshaded (0778, the title's: no shadows there)
var _shaders := {}                        # render modes + alpha line -> Shader


func _init(extras: Dictionary) -> void:
	states = extras.get("states", [])
	image = Image.create_empty(COLUMNS, states.size() + 2, false, Image.FORMAT_RGBAF)
	for s in states.size() + 1:
		image.set_pixel(0, s, Color(1, 1, 1, 0))      # vc alone until the first update
	texture = ImageTexture.create_from_image(image)


## The shading of a stage with the root extras `ex`.
static func of(ex: Dictionary) -> StageShade:
	var shade := StageShade.new(ex.get("sc3_light", {}))
	shade.marked = not (ex.get("sc3_glow_mask", {}) as Dictionary).is_empty()
	return shade


## Give every lit surface under `root` its shader material (one per source material, an opaque one's per rank too:
## `opaque_ranks`); returns the count of materials.  Without states (a glb before extras.sc3_light) the stage keeps its materials.
func bind(root: Node) -> int:
	if states.is_empty():
		return 0
	var made := {}
	var ranks := opaque_ranks(root)
	for mi in _meshes(root):
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or mi.get_surface_override_material(s) != null:
				continue
			var rank: int = ranks.get([mi, s], NO_RANK)
			var table := rank == NO_RANK and int(mi.get_meta(DrawLayers.SECTION_META, 0)) == FighterLight.TABLE_SECTION
			var key := [mat, rank, table]
			if not made.has(key):
				var sm := material_for(mat, USE_DRAW, table)
				if table:
					sm.render_priority = FighterLight.TABLE_PRIORITY
				elif rank != NO_RANK:
					sm.render_priority = mini(Material.RENDER_PRIORITY_MIN + rank, -1)
				made[key] = sm
			mi.set_surface_override_material(s, made[key])
	return made.size()


## Whether a draw at the view distance `d` (as the picture under a layer holds it) lies behind the opaque scene at `scene`
## (BY_ALPHA's test).
static func behind(d: float, scene: float) -> bool:
	return d * DEPTH_SLACK > scene


## The meshes under `root`, itself included, in the order of the draw stream (its nodes' and their layers').
static func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n in [root] + root.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			out.append(n)
	return out


## {[mesh node, surface]: rank} of the opaque and alpha-tested surfaces under `root`: a surface's rank is above that of every
## one of another material before it in the stream whose box touches its own (at rest), so of two opaque draws at one depth the
## later one shows, as the GS has it (ZTST GEQUAL, stage-geometry.md 4.1 "Coplanar opaque draws").  The ranks are render
## priorities below 0 (at most 79 of the 128 on the 65 stages): the marks and redraws of FighterLight and StageGlow draw with the
## transparent ones, after all of these.  Regression: Godot shows the one its shader's and material's ids put last, which depend
## on what was loaded before: 0660 got the rubble under its floor's tiles; one rank per material, by its last use, left 249 pixels
## of 390 views wrong (0298, 0449, 0778).
static func opaque_ranks(root: Node) -> Dictionary:
	var out := {}
	var before := []                          # [material, box, rank]
	for mi in _meshes(root):
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or mi.get_surface_override_material(s) != null or not opaque(mat) or mat.has_meta(DrawLayers.LATE_META):
				continue
			var box := (_world(mi, root) * (RenderingServer.mesh_get_surface(mi.mesh.get_rid(), s).aabb as AABB)).grow(RANK_MARGIN)
			var rank := 0
			for b: Array in before:
				if b[2] >= rank and (b[1] as AABB).intersects(box):
					rank = b[2] + int(b[0] != mat)
			before.append([mat, box, rank])
			out[[mi, s]] = rank
	return out


## The transform of `n` in `root`'s frame, `root`'s own included (out of the tree too).
static func _world(n: Node3D, root: Node) -> Transform3D:
	var x := n.transform
	var p := n
	while p != root and p.get_parent() is Node3D:
		p = p.get_parent()
		x = p.transform * x
	return x


## A shader material of the source material `mat` for the use `use` (`USE_*`), kept on it by `sync`; `table`: of a section-2 layer.
func material_for(mat: BaseMaterial3D, use: int, table := false) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = shader_for(mat, use, table)
	sm.set_shader_parameter("tex", mat.albedo_texture)
	sm.set_shader_parameter("states", texture)
	sm.set_shader_parameter("uv_scale", mat.uv1_scale)
	sm.set_shader_parameter("uv_offset", mat.uv1_offset)
	sm.set_shader_parameter("cutoff", alpha_cutoff(mat))
	sm.set_shader_parameter("clamp_max", FighterLight.CLAMP)
	sm.set_shader_parameter("colour_scale", mat.get_meta(COLOUR_SCALE, 1.0))
	sm.set_shader_parameter("vertex_alpha_scale", mat.get_meta(ALPHA_SCALE, 1.0))
	sm.set_shader_parameter("texel_scale", mat.get_meta(TEXEL_SCALE, 1.0))
	sm.set_shader_parameter("mip", StageMips.of(mat))
	mats.append({src = mat, sm = sm})
	if not _source_at.has(mat):
		_source_at[mat] = sources.size()
		sources.append({src = mat, sms = [], tex = mat.albedo_texture, offset = mat.uv1_offset})
	(sources[_source_at[mat]].sms as Array).append(sm)
	return sm


## Whether a source material's draw replaces the frame: an opaque or alpha-tested one, drawn late among the blended ones or not.
static func opaque(mat: BaseMaterial3D) -> bool:
	return mat.transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR] \
			or mat.has_meta(DrawLayers.LATE_META)


## The FighterLight kind (BLEND, ADD, SUB, OVER) a transparent source material shades itself as under the shadow pass's mask, -1 for
## the opaque and alpha-tested ones, which the pass shades with the opaque scene: the stage's blended section is drawn in buffer
## set 0, before the fighters' late layers and End, without z writes in section 1 (formats/model.md 2.2 "Draw sections"), so End
## darkens its layers on the mask of the z behind them as it darkens the fighters' (docs/05 3 "Shadows"); a section-0 one wrote its
## own z, which the mask takes from StageUnder's picture.  The layers of section 2 (0564's ropes) go out with the effects' ordering table, after End: none
## (`shader_for`'s `table`).
static func shade_kind(mat: BaseMaterial3D) -> int:
	match mat.blend_mode:
		BaseMaterial3D.BLEND_MODE_ADD:
			return FighterLight.ADD
		BaseMaterial3D.BLEND_MODE_SUB:
			return FighterLight.SUB
		BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA:
			return FighterLight.OVER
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
func shader_for(mat: BaseMaterial3D, use := USE_DRAW, table := false) -> Shader:
	if use != USE_DRAW:
		return _under_shader(mat, use)
	var modes := ["cull_disabled", BLEND.get(mat.blend_mode, "blend_mix"),
			DEPTH.get(mat.depth_draw_mode, "depth_draw_opaque")]
	var alpha := ""
	match mat.transparency:
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			alpha = "ALPHA = share;\n\tALPHA_SCISSOR_THRESHOLD = cutoff;"
		BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			alpha = LATE_ALPHA if mat.has_meta(DrawLayers.LATE_META) else \
					OVER_ALPHA if mat.blend_mode == BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA else BLEND_ALPHA
		BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
			modes.append("depth_prepass_alpha")
			alpha = BLEND_ALPHA
	if alpha in [BLEND_ALPHA, LATE_ALPHA] and alpha_cutoff(mat) > 0.0:
		alpha += StageMips.ALPHA_TEST
	if mat.no_depth_test:
		modes.append("depth_test_disabled")
	var kind := -1 if table else shade_kind(mat)
	var over := mat.blend_mode == BaseMaterial3D.BLEND_MODE_MUL and not marked
	if over:
		modes[1] = BLEND[BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA]
		alpha = MUL_OVER if table else MUL_OVER + MUL_SHADE
	var key := ", ".join(modes) + alpha + str(kind)
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = (SHADER % [", ".join(modes), alpha]).replace("//LOD_GLSL", StageMips.GLSL).replace("//FOG_GLSL", GsFog.GLSL) \
				.replace(GsDepth.BLEND_TOKEN, GsDepth.BLEND_GLSL).replace(GsDepth.CORNER_TOKEN, GsDepth.CORNER_GLSL).replace(NodeNormals.TOKEN, NodeNormals.GLSL)
		if mat.blend_mode == BaseMaterial3D.BLEND_MODE_MUL:
			sh.code = sh.code.replace("//COLOUR", MUL_COLOUR)
		elif mat.blend_mode in LAYER_COLOUR:
			sh.code = sh.code.replace("//COLOUR", LAYER_COLOUR[mat.blend_mode])
		if kind >= 0 or over and not table:
			sh.code = sh.code.replace("//MASK_GLSL", ShadowPass.mask_glsl())
		if kind >= 0:
			sh.code = sh.code.replace("//MASK_SHADE", FighterLight.MASK_SHADE % FighterLight.SHADED[kind])
		_shaders[key] = sh
	return _shaders[key]


## The shader of a layer that reads the frame under it or of a draw under one (`use`): SHADER with the end and the modes of `USE_*`.
## The layers shade themselves under the shadows' mask as their kind does; the draws under them hold no shade.
func _under_shader(mat: BaseMaterial3D, use: int) -> Shader:
	var solid := opaque(mat)
	var key := [use, mat.blend_mode, solid]
	if _shaders.has(key):
		return _shaders[key]
	var own := "\tfloat a = %s;\n\tif (a < cutoff) {\n\t\tdiscard;\n\t}\n\t" % ("c.r"
			if mat.blend_mode == BaseMaterial3D.BLEND_MODE_MUL else "share" if solid else "gs_share(t.a, own.x * ALPHA)")
	var modes := "cull_disabled, "
	var head := UNDER
	var end := ""
	var kind := -1
	match use:
		USE_BY_ALPHA:
			modes += "blend_add, depth_draw_never"
			head += DEPTH_OF
			end = BY_ALPHA
			kind = FighterLight.ADD
		USE_SOLID:
			modes += "blend_mix, depth_draw_opaque"
			end = SOLID
		USE_SUB:
			modes += "blend_sub, depth_draw_never"
			head += FRAME
			end = BLEND_ALPHA + SUB_OUT
			kind = FighterLight.SUB
		USE_WRITE_ALPHA:
			modes += "blend_mix, " + ("depth_draw_always" if solid else "depth_draw_never")
			head = ""
			end = own + WRITE_ALPHA
		USE_WRITE_Z:
			modes += "blend_mix, depth_draw_always"
			head = ""
			end = own + WRITE_Z
		USE_COLLECT:
			modes += "blend_premul_alpha, " + ("depth_draw_always" if solid else "depth_draw_never")
			head = ""
			end = own + (HIDE if solid else COLLECT[mat.blend_mode])
	var sh := Shader.new()
	sh.code = (SHADER % [modes, end]).replace("varying vec4 lit_w;", head + "varying vec4 lit_w;") \
			.replace("//LOD_GLSL", StageMips.GLSL).replace("//FOG_GLSL", GsFog.GLSL) \
			.replace(GsDepth.BLEND_TOKEN, GsDepth.BLEND_GLSL).replace(GsDepth.CORNER_TOKEN, GsDepth.CORNER_GLSL).replace(NodeNormals.TOKEN, NodeNormals.GLSL)
	if mat.blend_mode == BaseMaterial3D.BLEND_MODE_MUL:
		sh.code = sh.code.replace("//COLOUR", MUL_COLOUR)
	elif use != USE_BY_ALPHA and mat.blend_mode in LAYER_COLOUR:
		sh.code = sh.code.replace("//COLOUR", LAYER_COLOUR[mat.blend_mode])
	if kind >= 0:
		sh.code = sh.code.replace("//MASK_GLSL", ShadowPass.mask_glsl()) \
				.replace("//MASK_SHADE", FighterLight.MASK_SHADE % FighterLight.SHADED[kind])
	_shaders[key] = sh
	return sh


## This frame's block of channel 0 (StageLights.block) and brightness (StageLights.stage_brightness) into the state rows.
func update(block: Dictionary, bright := 1.0) -> void:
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
		image.set_pixel(7, row, Color(k.spec_last, float(GsFog.fogged(int(states[i].get("mode", 0)))), 0))
	var last := states.size() + 1
	for i in 4:
		var d: Vector3 = block.dirs[i + 1]
		image.set_pixel(i, last, Color(d.x, d.y, d.z))
	var sd: Vector3 = block.dirs[0]
	image.set_pixel(4, last, Color(sd.x, sd.y, sd.z))
	var fog: Dictionary = block.get("fog", GsFog.OFF)
	image.set_pixel(5, last, Color(fog.colour.x, fog.colour.y, fog.colour.z))
	image.set_pixel(6, last, Color(fog.span.x, fog.span.y, fog.span.z, fog.span.w))
	texture.update(image)


## The source materials' texture and UV offset (StageTex's flip-books and op 8) into their shader materials; every frame, each
## source looked at once (0216: 142 of them for 780 materials, one per opaque rank and picture under a layer).
func sync() -> void:
	for e: Dictionary in sources:
		var src: BaseMaterial3D = e.src
		var tex := src.albedo_texture
		if tex != e.tex:
			e.tex = tex
			for sm: ShaderMaterial in e.sms:
				sm.set_shader_parameter("tex", tex)
		var offset := src.uv1_offset
		if offset != e.offset:
			e.offset = offset
			for sm: ShaderMaterial in e.sms:
				sm.set_shader_parameter("uv_offset", offset)


## The shader's vertex colour on the CPU (tests): state row `s` (0 = vc alone), world normal `n`, packet colour `vc` (1 = 128),
## the eye and the node's translation (path 2's half vector).
func vertex_colour(s: int, n: Vector3, vc: Vector3, block: Dictionary, bright := 1.0, eye := Vector3.ZERO,
		node := Vector3.ZERO) -> Vector3:
	if s == PLAIN:
		return vc
	return FighterLight.vertex_colour(FighterLight.constants(states[s - 1], block, bright), n, vc, eye, node)
