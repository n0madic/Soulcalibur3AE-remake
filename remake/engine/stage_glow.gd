class_name StageGlow
extends CompositorEffect
## Screen filter type 1 of node record kind 6, the soft glow (docs/formats/stage-geometry.md 3.1 "Screen filters"; A10
## FUN_00174938 -> init FUN_00174808, its packet built once by FUN_00172000 -> FUN_00171aa8 and queued every frame by
## FUN_00174900).  The packet works in context 2 on the 640 x 448 scene buffer FBP 0 (PSMCT32):
##   1. clears the 320 x 224 buffer FBP 0x162 to (0, 0, 0, 0xff) and copies the scene into it halved, through the alpha test
##      GEQUAL cfg[1] on the copied alpha (TEST_2 0x3000b | AREF << 4; TCC 1, DECAL; a failing pixel keeps the clear);
##   2. halves that into FBP 0x185 (160 x 112), RGB alone from here on (TEST_2 0x33001: never, AFAIL RGB_ONLY);
##   3. cfg[3] times copies it into FBP 0x191 shifted by +1/2 texel and back shifted by -1/2 (FUN_00171420 offsets +8 / -8);
##   4. doubles FBP 0x185 back into FBP 0x162;
##   5. draws FBP 0x162 doubled over the whole scene, MODULATE by the vertex colour `tint` (FUN_0011b098's hsv of params[0..2]
##      packed by FUN_0011aa20 with the factor 128) and ALPHA_2 by cfg[2] (0x44 -> (Cs - Cd) FIX + Cd, 0x48 -> Cs FIX + Cd,
##      0x42 -> Cd - Cs FIX; else 10 = Cs) with FIX = cfg[0].
## Each pass is a row of 64-pixel sprites whose texture coordinates are the destination pixel's centre scaled into the source
## (FUN_00171180 / FUN_001712b0 / FUN_00171368 / FUN_00171420), so every pixel is one bilinear sample of the GS: taps at
## (u - 8) / 16 and the next, each clamped to the source's region (CLAMP_2 REGION_CLAMP), weights in 1/16 (TEX1_2 0x60), the
## rows mixed first; the blends ((A - B) x C >> 7) + D clamped to 0 .. 255.
## Port: the passes as compute passes after the transparent objects, before GammaFrame (the frame buffer's values, docs/05 3.5),
## in the GS's integers on its buffer sizes.  The port's frame is first put on the game's 640 x 448 grid (`PASS_SCENE`: each
## game pixel the port frame at its centre, clamped to the frame buffer's 0 .. 255 and rounded); pass 5 runs per port pixel at
## its centre's place on that grid.  The scene's alpha: the GS writes each draw's As to the frame's alpha, so pass 1 copies the
## pixels whose last draw had As >= AREF.  AREF 0 copies the whole frame (19 stages: every pixel counts as drawn at full alpha,
## `scene_alpha` 0x80); with an AREF the port keeps the GS's alpha writes (extras.sc3_glow_mask, tools/sc3_gltf.py `glow_masks`:
## the textured stage draws that write their alpha, by their TEST_1, `above`, with their raw alpha; above 0x80 (0428, 0488,
## 0606, 0778, 0792) those whose alpha can reach AREF, up to 0x80 (0764's 40, `marks_all`) every one; the fighters' and
## weapons' own draws too, `mark_model`: their blends, with a low AREF all): `mark` gives each of their drawn surfaces two
## alpha passes (`_instance`: child instances sorted right after the mesh node, its triangles in reverse order under the
## stencil's first write), the first multiplies the colour buffer's alpha by CLEAR_ALPHA (blend_mul, the RGB x 1), the second
## adds MARK + MARK_STEP x As (blend_add adds ALPHA squared, the RGB nothing), As = At x Av >> 7, both only where the draw's
## alpha test passes (As > `above`): the last write wins, as in the GS, also between the triangles of one draw.
## PASS_SCENE reads a game pixel's alpha as `(a - MARK) / MARK_STEP`, rounded, where the port pixel nearest its centre was
## written (a >= MARK_MIN), the full alpha elsewhere, and pass 5 puts the written alphas back to 1.  The shadows' End sprite
## (docs/05 3 "Shadows") comes after every draw and writes its alpha (the shadow colour's, below 0x80) wherever the volumes'
## mask is set: the write passes of the draws before End (all but draw section 2, FighterLight.TABLE_SECTION) hold the mask
## (ShadowPass.mask_glsl) and write End's A (min(w x 128, 255) of the shadow's channel weight w, ShadowPass sdw_alpha: 0764
## 79, 0428 57) where it is set; the later ones write their own As (WRITE_OUT_LATE).  [C: 0428's pair, the glow's spots end
## at P2's shadow; port: a draw without the passes (ALPHA_1 RGB_ONLY layers, the effects' draws) scales a written alpha as
## Godot's blend does (x (1 - a) for a mix, + a squared for an add): the GS keeps it (RGB_ONLY) or writes its own As]
## The env passes (program 3, StageTex `env`) write As = At x Av >> 7 of their sphere map, Av 0x80 (a fighter's) or the node
## weight (a stage's): `mark_env` gives each pass whose env texture reaches AREF (its `glow`) the two passes at the same UV
## (StageTex.ENV_UV_GLSL), of the fighters' and weapons' (FighterRig.env_passes) and the stage's.  [C: 0606's save state holds
## 95 .. 250 under Talim's chest env pass, its texture's 93 .. 250; the title's glow (0778) lights its shards' env passes alone]

const GLOW := 1
const MODE_MIX := 0x44
const MODE_ADD := 0x48
const MODE_SUB := 0x42
const FULL_ALPHA := 0x80                # the GS's alpha 1.0
const CLEAR := [0, 0, 0, 0xff]          # RGBAQ of pass 1's clear
const SCENE := Vector2i(640, 448)       # FBP 0, FBW 10
const HALF := Vector2i(320, 224)        # FBP 0x162, FBW 5
const QUARTER := Vector2i(160, 112)     # FBP 0x185 / 0x191, FBW 3
const SHIFT_OFFSET := 8                 # FUN_00171420's offsets +8 / -8 (1/16 texel)
enum { PASS_SCENE, PASS_COPY, PASS_SAMPLE, PASS_BLEND }
const GROUP := 8
const MARK := 4096.0                    # the write pass's base: MARK + MARK_STEP x As
const MARK_STEP := 16.0                 # one As: the fp16 alpha's step is 4 from 4096 to 8192, so what a layer that writes no
										#   alpha in the game (ALPHA_1 RGB_ONLY) adds in Godot, its alpha squared (up to 1), is lost
const MARK_MIN := MARK / 2.0            # a written pixel: the clear leaves a scene alpha (<= a few) and an earlier write below 1
const CLEAR_ALPHA := 1.0 / 16384.0      # the clear pass's factor
const PASS_NODE := "_glow_%d"           # an alpha pass's instance name after its mesh node's (`_instance`)
const PASS_META := "glow_pass"          # an alpha pass's instance: its step after its mesh node (1 ..)
const PASS_STEP := DrawLayers.STEP / 512.0  # m of sorting offset between two passes after a model's mesh node or layer:
                                         # a mesh node's opaque surfaces (up to 255) all before its first layer
const STAGE_PASS_STEP := 1.0            # after a node sorted by its box's centre (a model's mesh without layers)
const PASS_STEP_ULPS := 64.0 / 8388608.0    # 64 ulps of a float of that magnitude
const SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D src_image;
layout(rgba16f, set = 0, binding = 1) uniform image2D dst_image;
layout(push_constant, std430) uniform Params {
	ivec2 src_size;     // the source's region: REGION_CLAMP to 0 .. size - 1
	ivec2 dst_size;
	int pass;           // 0 scene grid, 1 copy, 2 sample, 3 blend
	int shift;          // pass 2: > 0 FUN_001712b0 ((x16 + 8) << shift), < 0 FUN_00171368 ((x16 + 8) >> -shift)
	int offset;         // pass 2: FUN_00171420's offset (1/16 texel) with shift 0
	int aref;           // pass 1: the alpha test's reference
	ivec4 tint;         // pass 3: the vertex colour (RGBAQ bytes)
	int fix;            // pass 3: ALPHA_2's FIX
	int mode;           // pass 3: cfg[2]
	int alpha;          // pass 0: the scene's alpha
	int pad;
} p;

ivec4 fetch(ivec2 t) {
	return ivec4(imageLoad(src_image, clamp(t, ivec2(0), p.src_size - 1)));
}

vec4 port_load(ivec2 t) {
	return imageLoad(src_image, clamp(t, ivec2(0), p.src_size - 1));
}
//GS_GLSL

int tex_coord(int x) {
	int x16 = x * 16 + 8;
	if (p.shift > 0) {
		return x16 << p.shift;
	}
	if (p.shift < 0) {
		return x16 >> -p.shift;
	}
	return x16 + p.offset;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= p.dst_size.x || px.y >= p.dst_size.y) {
		return;
	}
	if (p.pass == 0) {
		vec2 c = grid_point(px, p.src_size, p.dst_size);
		float a = port_load(ivec2(floor(c + 0.5))).a;
		imageStore(dst_image, px, vec4(grid_value(c), a >= MARK_MIN ? clamp(floor((a - MARK) / MARK_STEP + 0.5), 0.0, 255.0) : float(p.alpha)));
	} else if (p.pass == 1) {
		ivec4 s = gs_sample((px.x * 16 + 8) << 1, (px.y * 16 + 8) << 1);
		imageStore(dst_image, px, s.a >= p.aref ? vec4(s) : vec4(0.0, 0.0, 0.0, 255.0));
	} else if (p.pass == 2) {
		ivec4 s = gs_sample(tex_coord(px.x), tex_coord(px.y));
		imageStore(dst_image, px, vec4(vec3(s.rgb), imageLoad(dst_image, px).a));   // RGB alone (AFAIL RGB_ONLY)
	} else {
		// pass 5 at the port pixel's centre on the game's grid: u = (x16 + 8) >> 1 for game pixel x
		vec2 g = (vec2(px) + 0.5) * vec2(640.0, 448.0) / vec2(p.dst_size);
		ivec4 t = gs_sample(int(floor(g.x * 8.0)), int(floor(g.y * 8.0)));
		ivec3 cs = min((t.rgb * p.tint.rgb) >> 7, ivec3(255));
		vec4 frame = imageLoad(dst_image, px);
		ivec3 o = gs_blend(cs, gs_value(frame.rgb), p.mode, p.fix);
		imageStore(dst_image, px, vec4(vec3(o) / 255.0, frame.a >= MARK_MIN ? 1.0 : frame.a));
	}
}
"""

## The GS's arithmetic shared by the screen filters' compute shaders (StageGlow, StageHaze); the including shader defines
## `ivec4 fetch(ivec2)` (a texel of the sampled buffer, clamped to its region: REGION_CLAMP) and `vec4 port_load(ivec2)` (a pixel
## of the port's frame, clamped to it).
## * gs_sample: the bilinear sample at the texture coordinates u16 / v16 (1/16 texel): the taps at (u - 8) >> 4 and the next,
##   the weights (u - 8) & 15, the rows mixed first, every mix a + ((b - a) f >> 4) truncated (TEX1 0x60);
## * gs_blend: ALPHA_2 ((A - B) x FIX >> 7) + D by the filter's mode (0x44 (Cs - Cd) FIX + Cd, 0x48 Cs FIX + Cd, 0x42 Cd - Cs FIX,
##   else 10 = Cs), clamped to the frame buffer's 0 .. 255 (COLCLAMP);
## * gs_value: a port frame value as its 8-bit frame buffer value (clamped, rounded);
## * grid_point / grid_value: the game pixel `px` of a `grid`-sized frame (the 640 x 448 scene) as a place on the port's frame
##   of `port` pixels, and the port's frame there (bilinear between its four nearest pixels) as 8-bit values.
const GS_GLSL := """
ivec4 gs_sample(int u16, int v16) {
	int u = u16 - 8;
	int v = v16 - 8;
	int x0 = u >> 4;
	int y0 = v >> 4;
	int fu = u & 15;
	int fv = v & 15;
	ivec4 a = fetch(ivec2(x0, y0));
	ivec4 b = fetch(ivec2(x0 + 1, y0));
	ivec4 c = fetch(ivec2(x0, y0 + 1));
	ivec4 d = fetch(ivec2(x0 + 1, y0 + 1));
	ivec4 top = a + (((b - a) * fu) >> 4);
	ivec4 bot = c + (((d - c) * fu) >> 4);
	return top + (((bot - top) * fv) >> 4);
}

ivec3 gs_blend(ivec3 cs, ivec3 cd, int mode, int fix) {
	ivec3 o;
	if (mode == 0x44) {
		o = (((cs - cd) * fix) >> 7) + cd;
	} else if (mode == 0x48) {
		o = ((cs * fix) >> 7) + cd;
	} else if (mode == 0x42) {
		o = (((-cs) * fix) >> 7) + cd;
	} else {
		o = cs;
	}
	return clamp(o, ivec3(0), ivec3(255));
}

ivec3 gs_value(vec3 c) {
	return ivec3(floor(clamp(c, 0.0, 1.0) * 255.0 + 0.5));
}

vec2 grid_point(ivec2 px, ivec2 port, ivec2 grid) {
	return (vec2(px) + 0.5) * vec2(port) / vec2(grid) - 0.5;
}

vec3 grid_value(vec2 c) {
	ivec2 i = ivec2(floor(c));
	vec2 f = c - vec2(i);
	vec3 a = clamp(port_load(i).rgb, 0.0, 1.0);
	vec3 b = clamp(port_load(i + ivec2(1, 0)).rgb, 0.0, 1.0);
	vec3 d = clamp(port_load(i + ivec2(0, 1)).rgb, 0.0, 1.0);
	vec3 e = clamp(port_load(i + ivec2(1, 1)).rgb, 0.0, 1.0);
	return floor(mix(mix(a, b, f.x), mix(d, e, f.x), f.y) * 255.0 + 0.5);
}
"""

## The alpha write's passes (`mark`), drawn after their surface (`_instance`), where the descriptor's GS alpha At (the mask texture, raw)
## x the vertex alpha Av (COLOR.a, 1 = 0x80; a Cd x As material's COLOR.r, tools/sc3_gltf.py `colour_uv`) x the node's fade
## (ALPHA's start) >> 7 passes the draw's alpha test (As > `above`): the clear (CLEAR, blend_mul: the colour buffer's alpha x
## CLEAR_ALPHA) and the write (WRITE, blend_add: + MARK + MARK_STEP x As; where the shadows' mask is set the End sprite's A, ShadowPass
## mask_glsl's sdw_alpha x 128, which End writes there after the draw, WRITE_OUT; a write after End its As alone,
## WRITE_OUT_LATE); the base pass's back-face rule and UV transform.
const ALPHA_PASS_SHADER := """
shader_type spatial;
render_mode unshaded, BLEND_MODE, depth_draw_never, cull_disabled;//STENCIL
uniform sampler2D mask : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
uniform float above = -1.0;
uniform bool av_in_rgb = false;
uniform vec4 mip = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool env = false;               // over an env pass (mark_env): its sphere map's UV, Av its node's weight, its own culling
uniform vec2 env_scale = vec2(1.0);
uniform bool env_culled = false;
uniform bool edge_lost = false;         // over a draw whose triangles past the frame's limits are lost (GsDepth.CORNER_GLSL)
uniform bool own_alpha = false;         // `mask` is the drawn texture itself (mark_model, a low AREF's env passes): its glb alpha
										// min(2 At, 255) (tools/a2_gstx.decode_texture), At = (a + 1) >> 1 below 0x80, 0x80 at 255
uniform float av_scale = 1.0;           // the vertex alphas' (FighterLight's `vertex_alpha_scale`, StageShade.ALPHA_SCALE)
varying vec2 av_w;                      // the draw's vertex alpha and 1, x gs_w (GsDepth.CORNER_GLSL)
uniform int own_shift = 1;              // 0: a wide texture's glb alpha is At itself (FighterLight's `alpha_scale`)
//LOD_GLSL
//MASK_GLSL
//ENV_UV_GLSL
//CORNER_GLSL
//COPLANAR_GLSL
//BILLBOARD_GLSL
//SKIN_NORMAL_GLSL
//NODE_NORMAL_GLSL

// A texel's GS alpha: the mask's raw value (R), or the drawn texture's from its glb alpha (`own_alpha`).
int gs_texel(ivec2 p, int lv) {
	vec4 t = texelFetch(mask, p, lv);
	return own_alpha ? (int(t.a * 255.0 + 0.5) + own_shift) >> own_shift : int(t.r * 255.0 + 0.5);
}

// The GS's bilinear sample of the mask's level `lv` (TEX1 0x60): the coordinate in 1/16 texel (S / Q x the size, truncated), the
// taps at (u - 8) >> 4 and the next (the sampler's repeat), the weights (u - 8) & 15, the rows mixed first, each mix truncated.
int gs_at(vec2 uv, int lv) {
	ivec2 size = textureSize(mask, lv);
	ivec2 t = ivec2(floor(uv * vec2(size) * 16.0)) - ivec2(8);
	ivec2 f = t & ivec2(15);
	ivec2 i = t >> ivec2(4);
	ivec2 j = ((i + ivec2(1)) % size + size) % size;
	i = (i % size + size) % size;
	int a = gs_texel(i, lv);
	int b = gs_texel(ivec2(j.x, i.y), lv);
	int c = gs_texel(ivec2(i.x, j.y), lv);
	int d = gs_texel(j, lv);
	int top = a + (((b - a) * f.x) >> 4);
	int bot = c + (((d - c) * f.x) >> 4);
	return top + (((bot - top) * f.y) >> 4);
}

// At: the GS's sample at the LOD `lod` (StageMips' gs_lod): one level's, between two levels mixed by the fraction in 1/16.
float gs_mask(vec2 uv, float lod) {
	int l0 = int(floor(lod));
	int a = gs_at(uv, l0);
	int fr = int((lod - float(l0)) * 16.0);
	return float(fr > 0 ? a + (((gs_at(uv, l0 + 1) - a) * fr) >> 4) : a);
}

void vertex() {
	UV = env ? env_uv_of(skin_normal(NORMAL, CUSTOM0.xyz, CUSTOM1, CUSTOM2), UV2.x, own_rows(CUSTOM0.xyz, CUSTOM1.xyz, CUSTOM2.xyz, MODEL_MATRIX),
			VIEW_MATRIX, env_scale, textureSize(mask, 0)) : UV * uv_scale.xy + uv_offset.xy;
	vec3 v = billboard ? billboard_vertex(VERTEX, CUSTOM0.xyz, MODEL_MATRIX, INV_VIEW_MATRIX) : VERTEX;   // a billboard node's
	bool gone = edge_lost || UV2.y > 0.1;   // GsDepth.DROPPED
	POSITION = coplanar_position(PROJECTION_MATRIX, MODELVIEW_MATRIX, v, gone);   // over its draw: the GS's equal Z
	av_w = vec2(av_in_rgb ? COLOR.r : COLOR.a, 1.0) * gs_w(PROJECTION_MATRIX, MODELVIEW_MATRIX * vec4(v, 1.0), gone);
}

void fragment() {
	bool culled = env ? env_culled : UV2.y > 0.5;
	if (culled && !FRONT_FACING) {
		discard;
	}
	float at = gs_mask(UV, gs_lod(-VERTEX.z, mip));
	float av = env ? 1.0 : av_w.x / av_w.y * av_scale;
	float as_ = min(floor(at * av * ALPHA + 0.01), 255.0);
	if (as_ <= above) {
		discard;
	}
	//OUT
}
"""
const CLEAR_OUT := "ALBEDO = vec3(1.0);\n\tALPHA = CLEAR_ALPHA;"
const STENCIL_WRITTEN := 2              # a pixel the draw's write pass wrote (`_instance`); FighterLight's mark is 1
const STENCIL_CLEAR := "\nstencil_mode write, compare_always, 0;"
const STENCIL_WRITE := "\nstencil_mode read, write, compare_not_equal, %d;" % STENCIL_WRITTEN
const WRITE_OUT := "ALBEDO = vec3(0.0);\n\tALPHA = sqrt(MARK + MARK_STEP * (sdw_masked(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX) ? floor(sdw_alpha * 128.0 + 0.5) : as_));"
const WRITE_OUT_LATE := "ALBEDO = vec3(0.0);\n\tALPHA = sqrt(MARK + MARK_STEP * as_);"

var fix := 0
var aref := 0
var mode := MODE_ADD
var passes := 0
var tint := PackedInt32Array([FULL_ALPHA, FULL_ALPHA, FULL_ALPHA, FULL_ALPHA])
var scene_alpha := FULL_ALPHA
var marks: Array = []                   # [{src: BaseMaterial3D (the surface's own; null over an env pass), clear, mask: the
										#   passes (ShaderMaterial), offset, reaches: At reaches AREF, owner: the StageTex or
										#   FighterLight they belong to (`unmark`; none on the stage's own)}]
var pass_nodes: Array = []              # [{nodes: the clear's and the write's instance (children of `source`), source: the mesh
										#   node, surface, rev: its reversed indices, rev_of, built: the meshes they are of}]
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _scene: RID
var _half: RID
var _quarter: RID
var _shifted: RID


## -> a StageGlow for the first type-1 record of `filters` (extras.sc3_stage_filter), or null.
static func from_filters(filters: Array) -> StageGlow:
	for f in filters:
		var cfg: Array = f.get("cfg", [])
		var prm: Array = f.get("params", [])
		if int(f.type) == GLOW and cfg.size() >= 4 and prm.size() >= 3:
			var g := StageGlow.new()
			g.setup(cfg, prm)
			return g
	return null


func setup(cfg: Array, prm: Array) -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	fix = int(cfg[0])
	aref = int(cfg[1])
	mode = int(cfg[2])
	passes = int(cfg[3])
	tint = tint_bytes(float(prm[0]), float(prm[1]), float(prm[2]))


## Whether pass 1 copies the frame: the scene's alpha passes the alpha test, or the mask marks what does (else the copy is the
## clear's black, which the additive glows of those stages add as nothing).
func copies() -> bool:
	return scene_alpha >= aref or marks.any(func(m: Dictionary) -> bool: return m.reaches)


## Give the surfaces of the alpha-writing descriptors under `root` (extras.sc3_glow_mask: {aref, textures: [{materials: [names],
## above, max, alpha: PNG, levels}]}) their alpha passes (`_instance`), one pair of materials for each drawn material (the
## surface override, StageShade's, where there is one, else the surface's material) in its render priority; returns the
## count of materials.  After StageShade.bind and BoutViewer.order_stage_nodes.
func mark(root: Node, masks: Dictionary) -> int:
	if masks.is_empty() or int(masks.get("aref", -1)) != aref:
		return 0
	var by_name := {}
	for t in masks.get("textures", []):
		var tex := mask_texture(t)
		if tex == null:
			push_error("StageGlow: the glow mask of %s does not load" % [t.materials])
			continue
		for n in t.materials:
			by_name[String(n)] = {tex = tex, above = float(t.above), reaches = int(t.max) >= aref}
	var made := {}
	_mark(root, by_name, made)
	return made.size()


## Whether every alpha write is marked: an AREF up to the full alpha (0764's 40) passes what a draw at full alpha wrote, the
## pixels whose last draw wrote less (the fighters' textures and blended layers, a stage texture's low alphas) fail, so every
## draw that writes its alpha takes the passes (`mark`, `mark_env`, `mark_model`), its own texture's alpha where the export
## gave no mask.
func marks_all() -> bool:
	return aref > 0 and aref <= scene_alpha


## Give the env passes of `tex` (StageTex: the stage's, or a fighter's and its weapon's, FighterRig.env_passes) whose env
## texture's alpha reaches AREF (their `glow`, tools/sc3_gltf.py env_glow), every one of them with a low AREF (`marks_all`: the
## texture's own alpha where it has no `glow`), the alpha passes at the pass's own UV; returns the count.
## A pass of draw section 2 goes out after the shadows' End (docs/05 3 "Shadows"), so it marks under the shadows too.  After
## the passes are bound (their render priorities set).
func mark_env(tex: StageTex) -> int:
	if tex == null or aref <= 0:
		return 0
	var n := 0
	for e in tex.env:
		var g: Variant = e.glow
		if e.shader == null or not marks_all() and (g == null or int(g.max) < aref):
			continue
		var sm0 := e.shader as ShaderMaterial
		var mt: Texture2D = sm0.get_shader_parameter("env_tex") if g == null else mask_texture(g)
		if mt == null:
			push_error("StageGlow: the glow mask of %s does not load" % e.material)
			continue
		var pair := _alpha_pair(e.shader, mt, sm0.get_shader_parameter("env_mip"), -1.0, int(e.section) != FighterLight.TABLE_SECTION)
		for sm in pair:
			sm.set_shader_parameter("env", true)
			sm.set_shader_parameter("env_scale", e.scale)
			sm.set_shader_parameter("env_culled", e.culled)
			sm.set_shader_parameter("edge_lost", sm0.get_shader_parameter("edge_lost"))
			sm.set_shader_parameter("own_alpha", g == null)
			sm.set_shader_parameter("own_shift", 0 if e.get("alpha_scale", 1.0) > 1.0 else 1)   # its texture holds the GS's byte
		marks.append({src = null, clear = pair[0], mask = pair[1], offset = Vector3.ZERO, reaches = true, owner = tex})
		for sf in e.surfaces:
			for sm in pair:
				SkinNormals.give(sf[0], sf[1], sm)      # the pass's own sphere map UV
				NodeNormals.give(sf[0], sf[1], sm)
			_instance(sf[0], sf[1], pair)
		n += 1
	return n


## Give the lit surfaces of a fighter or weapon under `root` (`light`: its FighterLight, bound for side `side`, 0 = P1, after
## DrawLayers.split), every one with a low AREF (`marks_all`), else the blended ones alone (an opaque surface's depth hides the
## marks behind it, and its As passes no higher AREF), the alpha passes of its own texture (`own_alpha`; an untextured draw's white:
## As = Av), the vertex alpha Av, the alpha test of a draw with one (As > its op's `above`, the fighters' TEST_1 0x5002d, a
## blend's too, docs/formats/model.md 2.2) and every pixel otherwise (0x50000), in the render priority of the surface's draw
## section and model (FighterLight.priority: an opaque surface's passes after its model's REDRAW, before its layers, the stage's
## after them), its env passes by `mark_env`; returns the count of materials.  [C: 0764's pair, docs/formats/stage-geometry.md
## 3.1 "The masks": the game's glow fails on the fighters' pixels of the textures without an env pass, the env passes write
## their sphere map's 0x80; 0428 with Abyss (state s0428_300): no glow under his dark aura, a blended billboard]
## Regressions: the blended layers were marked with a low AREF alone, so 0428's floor glowed through the aura; a blend's test
## was not applied, so its pixels of As <= 2 were written, where the game (AFAIL KEEP) keeps the alpha under them.
func mark_model(root: Node, light: FighterLight, side: int) -> int:
	if aref <= 0 or light == null:
		return 0
	var drawn := {}
	for m in light.mats:
		if m.role == FighterLight.DRAW and (marks_all() or not m.kind in [FighterLight.OPAQUE, FighterLight.MASK]):
			drawn[m.sm] = m
	var made := {}
	var first := marks.size()
	_mark_model(root, drawn, made, side)
	for i in range(first, marks.size()):
		marks[i].owner = light
	return made.size()


## The marks of a model that leaves (its env passes or its light `owner`) go with it; its pass instances are its children.
func unmark(owner: RefCounted) -> void:
	if owner != null:
		marks = marks.filter(func(m: Dictionary) -> bool: return m.get("owner") != owner)


func _mark_model(node: Node, drawn: Dictionary, made: Dictionary, side: int) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh and not mi.has_meta(PASS_META) and not mi.has_meta(StageUnder.COPY_META):
		for s in mi.mesh.get_surface_count():
			var sm := mi.get_surface_override_material(s) as ShaderMaterial
			if sm == null or not drawn.has(sm):
				continue
			if not made.has(sm):
				var m: Dictionary = drawn[sm]
				var above := float(m.op.get("above", -1))
				var prio := FighterLight.priority(int(m.op.get("section", 0)), m.at == FighterLight.AT_BODY, side)
				var pair := _alpha_pair(sm, sm.get_shader_parameter("tex"), sm.get_shader_parameter("mip"),
						above, int(m.op.get("section", 0)) != FighterLight.TABLE_SECTION, prio)
				for p in pair:
					p.set_shader_parameter("edge_lost", true)
					p.set_shader_parameter("own_alpha", true)
					p.set_shader_parameter("own_shift", 0 if m.op.has("alpha_scale") else 1)
					p.set_shader_parameter("av_in_rgb", false)
					p.set_shader_parameter("av_scale", float(m.op.get("vertex_alpha_scale", 1.0)))
					p.set_shader_parameter("billboard", FighterLight.billboard(m.op))   # placed as its draw
				made[sm] = pair
				marks.append({src = sm if m.op.has("uv") or m.op.has("flicker") else null, clear = pair[0], mask = pair[1],
						offset = Vector3.ZERO, reaches = true})   # src: a material FighterLight.step moves
			mi.sorting_use_aabb_center = false       # the passes sort by the node's origin, as its layers (DrawLayers)
			_instance(mi, s, made[sm])
	for c in node.get_children():
		_mark_model(c, drawn, made, side)


## A mask entry's texture: its alpha plane (R) with the GS's levels (`levels`, StageMips.chain) where it has them; null when
## a picture does not load or a level does not fit.
static func mask_texture(t: Dictionary) -> ImageTexture:
	var pics: Array[Image] = []
	for b in [t.alpha] + Array(t.get("levels", [])):
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(String(b))) != OK:
			return null
		img.convert(Image.FORMAT_RGBA8)
		pics.append(img)
	return StageMips.chain(pics[0], pics.slice(1))


func _mark(node: Node, by_name: Dictionary, made: Dictionary) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh and not mi.has_meta(PASS_META) and not mi.has_meta(StageUnder.COPY_META):
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if src == null or not by_name.has(src.resource_name):
				continue
			var drawn: Material = mi.get_surface_override_material(s)
			if drawn == null:
				drawn = src
			if not made.has(drawn):
				var w: Dictionary = by_name[src.resource_name]
				var pair := _alpha_pair(drawn, w.tex, StageMips.of(src), w.above, true, 0)   # among the stage's blended layers
				for sm in pair:
					sm.set_shader_parameter("uv_scale", src.uv1_scale)
					sm.set_shader_parameter("uv_offset", src.uv1_offset)
					sm.set_shader_parameter("av_in_rgb", src.blend_mode == BaseMaterial3D.BLEND_MODE_MUL)
					sm.set_shader_parameter("av_scale", src.get_meta(StageShade.COLOUR_SCALE
							if src.blend_mode == BaseMaterial3D.BLEND_MODE_MUL else StageShade.ALPHA_SCALE, 1.0))
				made[drawn] = pair
				marks.append({src = src, clear = pair[0], mask = pair[1], offset = src.uv1_offset, reaches = w.reaches})
			_instance(mi, s, made[drawn])
	for c in node.get_children():
		_mark(c, by_name, made)


## The clear and the write pass of `tex` sampled at the level `mip` (StageMips) for the alpha test As > `above`, in the render
## priority of `drawn` (or `priority`): [clear, write]; the write of a draw before the shadows' End (`before_end`) under their
## mask (`_alpha_shader`).
func _alpha_pair(drawn: Material, tex: Texture2D, mip: Vector4, above: float, before_end: bool,
		priority: Variant = null) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	var prio: int = drawn.render_priority if priority == null else int(priority)
	var stencil := prio >= 0
	for shader in [_alpha_shader(true, stencil), _alpha_shader(false, stencil, before_end)]:
		var sm := ShaderMaterial.new()
		sm.shader = shader
		sm.render_priority = prio
		sm.set_shader_parameter("mask", tex)
		sm.set_shader_parameter("above", above)
		sm.set_shader_parameter("mip", mip)
		out.append(sm)
	return out


## Draw `pair` (the clear, then the write) on surface `s` of `mi` (a stage node's mesh, or a fighter's layer: DrawLayers).  Godot
## sorts the passes of one instance by the instance's depth alone, so next passes of the drawn material stacked in any order;
## each pass is a child instance of `mi` of its own, sorted by `_follow` right after `mi`: the passes of a node stack in
## surface order after its own draws, before the next node's.  Both draw the surface alone with its triangles in reverse
## order (`_reversed`) and, at a render priority of 0 or more (the stage's and the fighters' late sections, after every
## FighterLight stencil pass), with the stencil: the clear sets it to 0, the write passes where it is not STENCIL_WRITTEN and
## sets it, so the first triangle that passes on a pixel writes, the GS's last one (a blended stage layer writes no z, ZMSK 1:
## each of a draw's triangles on one pixel writes its As in turn; 0428's node 131 lies over itself, two writes on one pixel
## made 2 x MARK + .., the sky over AREF).
func _instance(mi: MeshInstance3D, s: int, pair: Array[ShaderMaterial]) -> void:
	var p := {nodes = [], source = mi, surface = s, rev = PackedInt32Array(), rev_of = null, built = null}
	for k in pair.size():
		var c := MeshInstance3D.new()
		c.name = mi.name + PASS_NODE % (2 * s + k)
		c.set_meta(PASS_META, 2 * s + k + 1)
		c.set_meta(DrawLayers.META, true)            # not split again; stands for its mesh node (DrawLayers.source_of)
		c.skin = mi.skin
		if mi.skeleton.is_absolute():
			c.skeleton = mi.skeleton
		elif not mi.skeleton.is_empty():
			c.skeleton = NodePath("../" + String(mi.skeleton))          # one level further down
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.layers = mi.layers
		c.extra_cull_margin = mi.extra_cull_margin
		c.sorting_use_aabb_center = mi.sorting_use_aabb_center
		c.material_override = pair[k]
		mi.add_child(c)
		p.nodes.append(c)
	_follow(p)
	pass_nodes.append(p)


## A pair of pass instances follows its mesh node: the surface (`_reversed`; again when the node draws another mesh, and every
## frame for a mesh StageAnim rebuilds, a skinned node's), the AABB (a node sorted by its box's centre: the whole mesh's, the
## same centre to sort by; a model's node's own, none for a skinned one: its skeleton's), the
## fade (GeometryInstance3D.transparency starts ALPHA: the node's weight in As) and the sorting offset plus the pass's step:
## a stage node's or layer's slot (DrawLayers.STEP_META, BoutViewer.order_stage_nodes: they sort by their origins and leave
## the slots for these passes), PASS_STEP after a fighter's layer (DrawLayers sorts by the origin, layers DrawLayers.STEP
## apart), STAGE_PASS_STEP or 64 ulps of the offset's float after a mesh sorted by its box's centre.
func _follow(p: Dictionary) -> void:
	var mi: MeshInstance3D = p.source
	if mi.mesh != p.built or mi.mesh.has_meta(StageAnim.SKINNED_MESH):
		if mi.mesh != p.rev_of:                     # a skinned node's own mesh orders its vertices otherwise
			p.rev = _reversed(mi.mesh, p.surface)
			p.rev_of = mi.mesh
		var arr := mi.mesh.surface_get_arrays(p.surface)
		arr[Mesh.ARRAY_INDEX] = p.rev
		var m := ArrayMesh.new()
		var am := mi.mesh as ArrayMesh
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, DrawLayers.copy_flags(am, p.surface) if am else 0)
		p.built = mi.mesh
		# a node sorted by its box's centre: the passes take the whole mesh's; one sorted by its origin, a stage node or a
		# model's, keeps their own, and a skinned one's box follows its skeleton unless one is set (the bind pose's box culled
		# the passes of a fighter posed away from it: no fighter pass ever drew, 0606's chest and 0764's fighters)
		var box := mi.custom_aabb if mi.custom_aabb.has_volume() or not mi.sorting_use_aabb_center else mi.mesh.get_aabb()
		for c: MeshInstance3D in p.nodes:
			c.mesh = m
			c.custom_aabb = box
	var step: float = mi.get_meta(DrawLayers.STEP_META) if mi.has_meta(DrawLayers.STEP_META) \
			else PASS_STEP if not mi.sorting_use_aabb_center \
			else maxf(STAGE_PASS_STEP, absf(mi.sorting_offset) * PASS_STEP_ULPS)
	for c: MeshInstance3D in p.nodes:
		c.transparency = mi.transparency
		c.sorting_offset = mi.sorting_offset + int(c.get_meta(PASS_META)) * step


## The indices of surface `s` of `src` (a triangle list) with its triangles in reverse order.
static func _reversed(src: Mesh, s: int) -> PackedInt32Array:
	var arr := src.surface_get_arrays(s)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null \
			else PackedInt32Array(range((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()))
	var out := PackedInt32Array()
	out.resize(idx.size())
	var n := idx.size() / 3
	for t in n:
		var o := 3 * (n - 1 - t)
		out[3 * t] = idx[o]
		out[3 * t + 1] = idx[o + 1]
		out[3 * t + 2] = idx[o + 2]
	return out


static var _shaders := {}               # [clear, stencil, shaded] -> Shader


## The clear (`clear`) or the write pass's shader; a write before the shadows' End (`before_end`) holds the mask.
static func _alpha_shader(clear: bool, stencil: bool, before_end := false) -> Shader:
	var shaded := before_end and not clear
	var key := [clear, stencil, shaded]
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = ALPHA_PASS_SHADER.replace("BLEND_MODE", "blend_mul" if clear else "blend_add") \
				.replace("//STENCIL", "" if not stencil else STENCIL_CLEAR if clear else STENCIL_WRITE) \
				.replace("//OUT", CLEAR_OUT if clear else WRITE_OUT if shaded else WRITE_OUT_LATE) \
				.replace("//LOD_GLSL", StageMips.GLSL) \
				.replace("//MASK_GLSL", ShadowPass.mask_glsl() if shaded else "").replace("//ENV_UV_GLSL", StageTex.ENV_UV_GLSL) \
				.replace(GsDepth.CORNER_TOKEN, GsDepth.CORNER_GLSL).replace(GsDepth.COPLANAR_TOKEN, GsDepth.COPLANAR_GLSL) \
				.replace(FighterLight.BILLBOARD_TOKEN, FighterLight.BILLBOARD_GLSL).replace(SkinNormals.TOKEN, SkinNormals.GLSL) \
				.replace(NodeNormals.TOKEN, NodeNormals.GLSL) \
				.replace("CLEAR_ALPHA", "%.10f" % CLEAR_ALPHA).replace("MARK_STEP", "%.1f" % MARK_STEP).replace("MARK", "%.1f" % MARK)
		_shaders[key] = sh
	return _shaders[key]


## The source materials' UV offsets (op 8: StageTex's, FighterLight's `uv_offset`) and vertex alpha scales into their mask passes
## and the pass instances after their mesh nodes (`_follow`); every frame, after StageAnim's apply, StageTex's and FighterLight's step.
func sync() -> void:
	for m in marks:
		var src: Material = m.src
		if src == null:
			continue
		var off := uv_offset_of(src)
		if off != m.offset:
			m.offset = off
			for sm in [m.clear, m.mask]:
				(sm as ShaderMaterial).set_shader_parameter("uv_offset", m.offset)
		var weight: Variant = (src as ShaderMaterial).get_shader_parameter("vertex_alpha_scale") if src is ShaderMaterial else null
		if weight != null:                       # a fighter's flickering weight (FighterLight.step_flicker)
			for sm in [m.clear, m.mask]:
				(sm as ShaderMaterial).set_shader_parameter("av_scale", weight)
	pass_nodes = pass_nodes.filter(func(p: Dictionary) -> bool: return is_instance_valid(p.source))   # a model left
	for p in pass_nodes:
		_follow(p)


## A source material's UV offset: a stage material's uv1_offset, a fighter's (FighterLight) `uv_offset`.
static func uv_offset_of(src: Material) -> Vector3:
	if src is BaseMaterial3D:
		return (src as BaseMaterial3D).uv1_offset
	var o: Variant = (src as ShaderMaterial).get_shader_parameter("uv_offset")
	return Vector3(o.x, o.y, 0.0) if o is Vector2 else Vector3.ZERO


## FUN_0011b098 (hue in sixths of a turn: the RGB hexagon's sector and fraction; saturation lerps toward white; value scales;
## alpha 1) packed by FUN_0011aa20 with the factor 128 (VMULi, VFTOI0: each channel min(trunc(c x 128), 255), alpha 128):
## pass 5's vertex colour as RGBAQ bytes (0x80 = 1).
static func tint_bytes(h: float, s: float, v: float) -> PackedInt32Array:
	var i := int(h)
	if i > 5:
		h = fmod(h, 6.0)
		i = int(h)
	var f := h - float(i)
	var c := Vector3.ZERO
	match i:
		0: c = Vector3(1.0, f, 0.0)
		1: c = Vector3(1.0 - f, 1.0, 0.0)
		2: c = Vector3(0.0, 1.0, f)
		3: c = Vector3(0.0, 1.0 - f, 1.0)
		4: c = Vector3(f, 0.0, 1.0)
		5: c = Vector3(1.0, 0.0, 1.0 - f)
	var sat := clampf(s, 0.0, 1.0)
	c = (c * sat + Vector3.ONE * (1.0 - sat)) * maxf(v, 0.0)
	return PackedInt32Array([mini(int(c.x * 128.0), 255), mini(int(c.y * 128.0), 255), mini(int(c.z * 128.0), 255),
			FULL_ALPHA])


## Pass 5's ALPHA_2 on one channel: ((A - B) x FIX >> 7) + D clamped to the frame buffer's 0 .. 255 (cs, cd: GS values).
static func blend(cs: int, cd: int, blend_mode: int, fix_alpha: int) -> int:
	var o := cs
	match blend_mode:
		MODE_MIX: o = (((cs - cd) * fix_alpha) >> 7) + cd
		MODE_ADD: o = ((cs * fix_alpha) >> 7) + cd
		MODE_SUB: o = ((-cs * fix_alpha) >> 7) + cd
	return clampi(o, 0, 255)


func _render_callback(type: int, data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or not _ready_device():
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	for view in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipeline)
		_pass(list, color, size, _scene, SCENE, PASS_SCENE)
		_pass(list, _scene, SCENE, _half, HALF, PASS_COPY)
		_pass(list, _half, HALF, _quarter, QUARTER, PASS_SAMPLE, 1)
		for k in passes:
			_pass(list, _quarter, QUARTER, _shifted, QUARTER, PASS_SAMPLE, 0, SHIFT_OFFSET)
			_pass(list, _shifted, QUARTER, _quarter, QUARTER, PASS_SAMPLE, 0, -SHIFT_OFFSET)
		_pass(list, _quarter, QUARTER, _half, HALF, PASS_SAMPLE, -1)
		_pass(list, _half, HALF, color, size, PASS_BLEND)
		_rd.compute_list_end()


func _pass(list: int, src: RID, src_size: Vector2i, dst: RID, dst_size: Vector2i, pass_id: int, shift := 0, offset := 0) -> void:
	var a := RDUniform.new()
	a.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	a.binding = 0
	a.add_id(src)
	var b := RDUniform.new()
	b.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	b.binding = 1
	b.add_id(dst)
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader, 0, [a, b]), 0)
	var pc := PackedInt32Array([src_size.x, src_size.y, dst_size.x, dst_size.y, pass_id, shift, offset, aref,
			tint[0], tint[1], tint[2], tint[3], fix, mode, scene_alpha, 0]).to_byte_array()
	_rd.compute_list_set_push_constant(list, pc, pc.size())
	_rd.compute_list_dispatch(list, (dst_size.x - 1) / GROUP + 1, (dst_size.y - 1) / GROUP + 1, 1)
	_rd.compute_list_add_barrier(list)


func _ready_device() -> bool:
	if _rd != null:
		return _pipeline.is_valid()
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		RenderCheck.fail("no rendering device")
		return false
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = SHADER.replace("//GS_GLSL", GS_GLSL).replace("MARK_MIN", "%.1f" % MARK_MIN) \
			.replace("MARK_STEP", "%.1f" % MARK_STEP).replace("MARK", "%.1f" % MARK)
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		RenderCheck.fail("StageGlow shader: " + spirv.compile_error_compute)
		return false
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)
	_scene = _buffer(SCENE)
	_half = _buffer(HALF)
	_quarter = _buffer(QUARTER)
	_shifted = _buffer(QUARTER)
	if not _pipeline.is_valid():
		RenderCheck.fail("StageGlow: no compute pipeline")
	return _pipeline.is_valid()


func _buffer(size: Vector2i) -> RID:
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT     # the GS's bytes, exact in half floats
	f.width = size.x
	f.height = size.y
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	return _rd.texture_create(f, RDTextureView.new())


## The GS buffers as the last frame left them (tests): {scene, half, quarter, shifted} -> PackedByteArray of half floats.
func buffers() -> Dictionary:
	if _rd == null or not _pipeline.is_valid():
		return {}
	return {scene = _rd.texture_get_data(_scene, 0), half = _rd.texture_get_data(_half, 0),
			quarter = _rd.texture_get_data(_quarter, 0), shifted = _rd.texture_get_data(_shifted, 0)}


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		GammaFrame.release([_scene, _half, _quarter, _shifted, _shader])   # the pipeline goes with its shader
