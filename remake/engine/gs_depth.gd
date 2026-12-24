class_name GsDepth
extends RefCounted
## The GS depth of the effects' draws (docs/formats/stage-geometry.md 3.3 "The effects' depth", tools/draw_records.py): an effect
## tests its Z against the depth the stage and the fighters wrote (the larger nearer, ZTST GEQUAL) and writes none.  Its Z is the
## 24-bit field (bits 68 .. 91) of the packed XYZF2 that `vftoi4` makes of z (x 16, truncated, saturated), z the projection's
## z' / w (z' = A w + B, the render context's +0x454 [2][2] / [3][2], the same in all twelve save states) with one of two
## changes [C: A10 FUN_00110d30 0x110e50 `vmulx.z vf3,vf3,vf5`, FUN_00113388 0x113724 `vmulz.z vf3,vf3,vf24` and 0x113828 ..
## 0x1138c8]:
## * a draw record without +0x1f scales it, z = k z' / w (k: a sprite's +0x38, a triangle record's +0x28): the hit glow's
##   sprites (1.2) show in front of what they are a little behind, the cherry petals high up (0.9) behind it;
## * with +0x1f set z is the plain one at w less a bias (the same words; FUN_00110d30 holds that w in 0.08 .. 10000,
##   FUN_00113388 does not, so a streak's corner nearer than its bias gets a negative or infinite z).
## `field` is that Z: past 2^24 it wraps (a hit glow sprite at w below 0.0796 k falls behind everything), from 2^27 it saturates
## at the nearest, a negative z (beyond the far end, or a streak corner behind its bias) wraps from the
## top.  Godot keeps its own projection, so a draw takes the view depth whose plain
## Z is the game's (`depth`, at least NEAR: no plain Z is larger) and the shaders put that depth in POSITION's z (`funcs`,
## `with_funcs`): the order against every other depth stays the game's, and the depth of a triangle's inside too (Z is affine
## in 1 / w on both sides); a vertex nearer than NEAR (or behind the camera) keeps its plain position.

const A := -132.60104                   # z' = A w + B
const B := 1336010.25
const TOKEN := "GS_DEPTH_FUNCS"         # the shaders' line `with_funcs` replaces
const NEAR := 0.08                      # FUN_00110d30 / FUN_00113388 draw nothing nearer; a vertex nearer keeps its own
                                        # position, so the GPU's near clip of a triangle across it stays the plain one
const FTOI4 := 16.0                     # vftoi4: x 16, truncated toward 0
const INT_MAX := 2147483647             # its saturation
const INT_MIN := -2147483648
const Z_BITS := 0xffffff                # the XYZF2 word's Z: bits 4 .. 27 of the integer
const Z_WRAP := 16777216.0
const INT_MAX_F32 := 2147483520.0       # the largest float below 2^31 (the shader's saturation)
## The render context's +0x388 / +0x38c: FUN_00110d30's and FUN_001167e0's unbiased loops scale a sprite's turned corner offsets
## by them (the projection's x / y focal over the sprite scale +0x380), so a world quad through Godot's projection is that
## sprite; their loops with +0x1f set do not (B03 0x111104 / 0x111108 `vmulz.xw` / `vmulw.yz` by vf27 against 0x111508 ..
## 0x111510): such a sprite is a world quad of half sizes / CONTEXT_ASPECT [C disassembly; the eighteen save states' packets,
## the glare's flash 1 / 1.1 x 1 / 1.0267 of the port's before, tools/test_draw_records.py].
const CONTEXT_ASPECT := Vector2(1.1, 1.02666652)      # 0x3f8ccccd, 0x3f8369cf in every save state
## The same unbiased loops' near fade: a float colour's alpha x w below w = 1, after the clamp (B03 0x110f60 / 0x116a34
## `vmulx.w vf1,vf1,vf2`, vf2.x = w); FUN_00112028 (draw type 3) has none [C disassembly; state 798's packet, alpha 59.7 -> 56].
const NEAR_FADE := 1.0
## A vertex nearer than NEAR or SPAN pixels or more from the frame's centre has no GS coordinate (0 .. 4095 with the centre at 2048: the
## `ppach` test of the four draw functions, B03 0x111180 / 0x112318 / 0x113784 / 0x116c78).  A sprite with such a corner is not drawn at all
## (FUN_00110d30, FUN_00112028, FUN_001167e0); a strip's vertex takes the triangles it is in with it (FUN_00113388's ADC) [C disassembly +
## state].  `reach` / `on_frame` test it on the CPU, `gs_lost` in the shaders: a sprite moves out of the clip volume (`GS_NOWHERE`), a
## triangle's fragments fall by the varying their lost vertex sets.
const SPAN := 2048.0
const FRAME_ROWS := 448.0
## A second pass over a surface already drawn (an env pass over its base, StageGlow's alpha passes over their draw): the GS draws
## it from the same vertices, so its Z equals the first pass's bit for bit and ZTST GEQUAL passes everywhere; Godot's other
## shader can land an ulp behind on some pixels and lose them (0778's node 161: lines of its env pass's alpha write lost behind
## its own opaque base).  `coplanar_position` moves the clip z toward the camera by COPLANAR_BIAS of itself (the reversed depth
## grows nearer): about a hundred ulps of the depth, 2 mm at 100 m.
const COPLANAR_BIAS := 1.0 / 65536.0
## The brightness word of the render context the 3D scene draws in (+0x410 of the first context, B03 0x393bd0; FUN_0012a438 holds
## +0x384 = 128 x it in 0 .. 128): every sprite's and triangle's colour and alpha is multiplied by it before the packing (vf27.y in
## FUN_00110128, FUN_001106c0, FUN_00110d30, FUN_001116b8, FUN_00112028, FUN_00113388, FUN_00113a20, FUN_00113f40, FUN_00114a78,
## FUN_00114f40, FUN_001163b8 and FUN_001167e0) [C code].  The frame's end sets it to the largest fade factor (+0xcc) of the
## evaluator's mask (FUN_001447e8), so the character select's stage takes its effects with it; 1029 ramps it down.  The 2D
## screens draw in a context of their own (0x396720), whose word stays 1 [C capture].  One word for all effects, as the game's:
## a global shader uniform (project.godot).
const BRIGHTNESS := &"gs_brightness"
static var brightness := 1.0


## Set the word: the host's, once a frame, and 1 again when its scene ends.
static func set_brightness(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	if v != brightness:
		brightness = v
		RenderingServer.global_shader_parameter_set(BRIGHTNESS, v)


const COPLANAR_TOKEN := "//COPLANAR_GLSL"   # the shaders' line COPLANAR_GLSL replaces (after CORNER_GLSL's)
const COPLANAR_GLSL := """
vec4 coplanar_position(mat4 proj, mat4 modelview, vec3 v, bool dropped) {
	vec4 p = gs_corner(proj, modelview * vec4(v, 1.0), dropped);
	p.z *= 1.0 + %.10f;
	return p;
}
""" % COPLANAR_BIAS

## The vertices of a model's or a stage's draw as the VU1 programs, the EE and the GS take them:
## * No VU1 program clips a triangle.  Each tests its vertices (`clipw` on x, y and z after the division, `fcand 0x3ffff` over the last
##   three: the ADC bit) against MODEL_SPAN pixels about the frame's centre and the z field's ends, w = NEAR .. FAR, and a triangle
##   with one vertex beyond is not drawn there at all [C VU1 disassembly: all sixteen programs of set A; the words B03 FUN_001050e8's
##   case 6 writes at 0x70000180 / 190: -2048 and 1 / 2047, -zmax / 2 and 1 / (zmax / 2 - 1)].
## * The EE draws those triangles of a stage's rigid packets once more, cut at CLIP_SPAN pixels and w = CLIP_NEAR: op 2 under draw mode
##   bit 0 (FUN_00109640) notes a packet whose sphere crosses the limits, FUN_00108720 cuts its triangles (FUN_0010b808, FUN_00108390)
##   and sends each as a fan to the same program, with no plane at FAR.  Not for the programs that cull the back faces (bit 31 of the
##   program's word), the skinned packets (op 5's chains) and the fighters' and weapons' models (modes 0 and 4): `dropped` below
##   [C code; C picture: 0372 at 900 (states_stages) shows the floor's triangle with a corner 0.39 m before the eye, 4452 pixels down].
## * The GS interpolates the vertex colour, the alpha too, over the triangle on the screen without perspective, the texture's
##   coordinates alone with it: a colour x `gs_w` over gs_w, both interpolated with perspective, is that one (as GsFog's F).
## `gs_corner` gives POSITION, no number for a vertex whose triangles are not drawn: the GPU drops them.  `gs_w` of a vertex the EE cuts
## off is the w at which its x or y comes to the limit, so that the colours run nearly as over the cut triangle, whose own corners the
## vertex shader does not know: over 400 random floors and walls cut as the EE cuts them, off by 2 % of the vertices' difference in the
## median and 10 % at the ninth decile (with perspective 13 % and 32 %).
## Regression: 0449 at 900 (states_stages), the camera close to a wall of a few large triangles: up to 3 levels too bright.
const MODEL_SPAN := 2047.0
const FAR := 10000.0
const CLIP_SPAN := 2040.0                 # FUN_001079d8's second projection
const CLIP_NEAR := NEAR * 1.01
const DROPPED := 0.25                     # UV2.y of a stage's vertex above it / 2: `dropped` (1: its back faces culled too)
const CORNER_TOKEN := "//CORNER_GLSL"
const CORNER_GLSL := """
float gs_span(mat4 proj, vec4 view) {      // the farther of |x| and |y| from the frame's centre, x w, 1 = MODEL_SPAN pixels
	vec2 at = abs(view.xy) * abs(proj[1][1]) * vec2(%.9f, %.9f);
	return max(at.x, at.y);
}
float gs_w(mat4 proj, vec4 view, bool dropped) {
	float w = proj[2][3] * view.z + proj[3][3];
	float span = gs_span(proj, view);
	return dropped || proj[3][3] != 0.0 || w >= max(span, %.3f) ? w : max(span * %.9f, %.4f);
}
vec4 gs_corner(mat4 proj, vec4 view, bool dropped) {
	bool lost = proj[3][3] == 0.0 && (-view.z > %.1f || dropped && -view.z < max(gs_span(proj, view), %.3f));
	return lost ? vec4(uintBitsToFloat(0x7fc00000u)) : proj * view;
}
""" % [CONTEXT_ASPECT.x / CONTEXT_ASPECT.y * 0.5 * FRAME_ROWS / MODEL_SPAN, 0.5 * FRAME_ROWS / MODEL_SPAN, NEAR, MODEL_SPAN / CLIP_SPAN,
		CLIP_NEAR, FAR, NEAR]


## The 24-bit Z the GS gets for z (vftoi4, saturated, bits 4 .. 27).
static func field(z: float) -> float:
	var i: int
	if is_nan(z):
		return 0.0
	if z * FTOI4 >= float(INT_MAX):
		i = INT_MAX
	elif z * FTOI4 <= float(INT_MIN):
		i = INT_MIN
	else:
		i = int(z * FTOI4)
	return float((i >> 4) & Z_BITS)


## The view depth whose plain Z is the field of z: 0 .. 2^24 - 1 above A, so B / (Z - A) lies within 10075 m, the far end
## (the plain Z 0); at least NEAR.
static func depth(z: float) -> float:
	return maxf(B / (field(z) - A), NEAR)


## The view depth of a draw without +0x1f at depth `w`, scale `k`.
static func scaled_w(w: float, k: float) -> float:
	return depth(k * (A + B / w))


## The view depth of a draw with +0x1f at depth `w`, bias `bias` (FUN_00113388: w - bias unclamped; 0 gives the nearest).
static func biased_w(w: float, bias: float) -> float:
	var d := w - bias
	return NEAR if d == 0.0 else depth(A + B / d)


## The largest |x| / w and |y| / w a vertex may have in the view of half the vertical angle of tangent `half_tan` (SPAN).
static func reach(half_tan: float) -> Vector2:
	return Vector2(CONTEXT_ASPECT.y / CONTEXT_ASPECT.x, 1.0) * (SPAN / (0.5 * FRAME_ROWS) * half_tan)


## Whether the point `p` of the camera's frame, `half` around it, has GS coordinates within `lim` (`reach`).
static func on_frame(p: Vector3, lim: Vector2, half := Vector2.ZERO) -> bool:
	return -p.z >= NEAR and absf(p.x) + half.x < -p.z * lim.x and absf(p.y) + half.y < -p.z * lim.y


## The point `p` of the camera's frame, NEAR or more before the eye, where the GS's 16 bits of X and Y put it (4096 pixels around):
## at its own depth, so its Q stays.  A fan about a point off the coordinates is drawn about it (FUN_00113388, FUN_00113f40).
static func wrapped(p: Vector3, lim: Vector2) -> Vector3:
	var half := lim * -p.z
	return Vector3(fposmod(p.x + half.x, 2.0 * half.x) - half.x, fposmod(p.y + half.y, 2.0 * half.y) - half.y, p.z)


## The half width and height of the box around a quad of half sizes `half` turned by `turn` turns.
static func turned_box(half: Vector2, turn: float) -> Vector2:
	var c := absf(cos(turn * TAU))
	var s := absf(sin(turn * TAU))
	return Vector2(absf(half.x) * c + absf(half.y) * s, absf(half.x) * s + absf(half.y) * c)


## The GLSL of a model's or a stage's draw in the integers of the VU1 programs and the GS (docs/05 3.5 "The shifts"), each value back at
## 1 = 255 (colours) or 0x80 (vertex colours, alphas).  In the vertex: `gs_packet` a packet's colour out of the mesh's 8 bits `c` x
## the material's scale `s` (tools/sc3_gltf.py `scale_bright_colours`): the whole unit of the packet within the step the import
## stored, which cuts an unscaled colour and gets a scaled one rounded (0.5 came back as 63.75 of 128), or else the colour as it is
## (the packets are floats: 102.4 stays); `gs_vertex` the lit colour as `ftoi0` cuts it.  In the fragment: `gs_modulate` Ct Cf >> 7, at most
## 255; `gs_byte` a colour cut to its byte (the fog's); `gs_share` As = At Af >> 7, at most 255; `gs_layer` the colour c of an
## additive layer (`up`: of a subtracting one) so that Godot's c x a leaves what the blend's shift does, Cs As >> 7 (takes
## -(-Cs As >> 7)).  A mix's shift comes out at the frame's end (GammaFrame).  Cf keeps its fraction between the vertices, as in the
## pictures these were checked on (cut there too, the frame was half a level under them); 0.004: less than Cf's step of 1 / 128.
const BLEND_TOKEN := "//BLEND_GLSL"
const BLEND_GLSL := """
float gs_packet(float c, float s) {
	float x = c * s * 128.0;
	float below = s > 1.0 ? s * 0.251 : 0.0;
	float n = ceil(x - below - 0.01);
	return (n < x + s * 0.502 - below + 0.004 ? n : x) / 128.0;
}
vec3 gs_vertex(vec3 c) {
	return floor(c * 128.0 + 0.01) / 128.0;
}
vec3 gs_byte(vec3 c) {
	return min(floor(c * 255.0 + 0.01), vec3(255.0)) / 255.0;
}
vec3 gs_modulate(vec3 t, vec3 f) {
	return min(floor(floor(t * 255.0 + 0.01) * f + 0.004), vec3(255.0)) / 255.0;
}
float gs_share(float at, float af) {
	return min(floor(floor(at * 128.0 + 0.26) * af + 0.004), 255.0) / 128.0;   // a glb's alpha is 8-bit: a quarter off at most
}
vec3 gs_layer(vec3 c, float a, bool up) {
	vec3 p = floor(c * 255.0 + 0.5) * a;
	return (up ? ceil(p) : floor(p)) / (255.0 * max(a, 1e-5));
}
"""


## What the shaders of BLEND_GLSL draw of a texel (0 .. 255) under the lit colour `lit` at the vertices (tests): 1 = 255.
static func modulated(texel: int, lit: float) -> float:
	return minf(floorf(texel * floorf(lit * 128.0 + 0.01) / 128.0), 255.0) / 255.0


## The GLSL of `field`, `depth`, `scaled_w`, `biased_w` and of a clip position at a given view depth (every name
## prefixed gs_: the shaders' uniforms, such as `bias`, stay apart), and of a fragment's colour and alpha for a texel t and a vertex
## colour f (1 = the GS's 0x80) in the GS's integers: `gs_cs` / `gs_as` the modulate Ct Cf >> 7, At Af >> 7 (at most 255); `gs_added` for
## blend_add what ALPHA 0x48 adds, Cs As >> 7; `gs_taken` for blend_sub what 0x42 takes, -(-Cs As >> 7); `gs_mixed` for blend_mix the
## plain product (0x44's (Cs - Cd) As >> 7 hangs on Cd).  A mesh's COLOR has 8 bits: it holds the GS's byte itself
## (`stored`), which `gs_colour` reads; a MultiMesh's colours and CUSTOM0 are floats.  A mesh whose vertices differ in colour hands it
## over as `tint_w` = the colour x `gs_clip_w` and that w, and the fragment divides: the GS runs a colour over the triangle on the
## screen without perspective (CORNER_GLSL).  Regression: in floats every additive layer left
## up to a level more than the game's, 7 .. 10 levels under the many glows of Inferno's flames (state strong_001403_d6,
## tools/test_flame_capture.py).
static func funcs() -> String:
	return """
global uniform float gs_brightness;
float gs_field(float gs_z) {
	float gs_i = clamp(trunc(gs_z * %.1f), -2147483648.0, %.1f);
	float gs_f = floor(gs_i / 16.0);
	return gs_f - %.1f * floor(gs_f / %.1f);
}
float gs_depth(float gs_z) {
	return max(%.2f / (gs_field(gs_z) - (%.5f)), %.2f);
}
float gs_scaled_w(float gs_w, float gs_k) {
	return gs_depth(gs_k * (%.5f + %.2f / gs_w));
}
float gs_biased_w(float gs_w, float gs_bias) {
	float gs_d = gs_w - gs_bias;
	return gs_d == 0.0 ? %.2f : gs_depth(%.5f + %.2f / gs_d);
}
vec4 gs_at_depth(mat4 gs_proj, vec4 gs_view, float gs_d) {
	vec4 gs_clip = gs_proj * gs_view;
	if (gs_view.z >= -%.2f) {
		return gs_clip;
	}
	vec4 gs_at = gs_proj * vec4(gs_view.xy, -gs_d, 1.0);
	return vec4(gs_clip.xy, gs_at.z / gs_at.w * gs_clip.w, gs_clip.w);
}
const vec4 GS_NOWHERE = vec4(2.0, 2.0, 0.0, 1.0);
bool gs_lost(mat4 gs_proj, vec3 gs_p, vec2 gs_half) {
	vec2 gs_at = (abs(gs_p.xy) + gs_half) * abs(gs_proj[1][1]) * vec2(%.9f, %.9f);
	return -gs_p.z < %.2f || max(gs_at.x, gs_at.y) >= -gs_p.z;
}
vec4 gs_colour(vec4 gs_stored) {
	return gs_stored * (255.0 / 128.0);
}
float gs_clip_w(mat4 gs_proj, vec4 gs_view) {
	return gs_proj[2][3] * gs_view.z + gs_proj[3][3];
}
vec3 gs_cs(vec3 gs_ct, vec3 gs_cf) {
	return min(floor(floor(gs_ct * 255.0 + 0.01) * floor(gs_cf * 128.0 * gs_brightness + 0.01) / 128.0), vec3(255.0));
}
float gs_as(float gs_at, float gs_af) {
	return min(floor(floor(gs_at * 128.0 + 0.5) * floor(gs_af * 128.0 * gs_brightness + 0.01) / 128.0), 255.0);
}
vec4 gs_added(vec4 gs_t, vec4 gs_f) {
	return vec4(floor(gs_cs(gs_t.rgb, gs_f.rgb) * gs_as(gs_t.a, gs_f.a) / 128.0) / 255.0, 1.0);
}
vec4 gs_taken(vec4 gs_t, vec4 gs_f) {
	return vec4(ceil(gs_cs(gs_t.rgb, gs_f.rgb) * gs_as(gs_t.a, gs_f.a) / 128.0) / 255.0, 1.0);
}
vec4 gs_mixed(vec4 gs_t, vec4 gs_f) {
	return vec4(min(gs_t.rgb * gs_f.rgb * gs_brightness, vec3(1.0)), gs_t.a * gs_f.a * gs_brightness);
}
""" % [FTOI4, INT_MAX_F32, Z_WRAP, Z_WRAP, B, A, NEAR, A, B, NEAR, A, B, NEAR, 1.0 / reach(1.0).x, 1.0 / reach(1.0).y, NEAR]


## The vertex colour of a mesh for the GS colour `c` (1 = 0x80): each channel's byte, c x 128 cut and at most 255, as the 8 bits Godot
## stores (it cuts c x 255 too, hence the quarter).  Regression: stored as c, 0.25 came back as 31 of 128, not 32, and nothing above 1 fitted.
static func stored(c: Color) -> Color:
	return Color(_byte(c.r), _byte(c.g), _byte(c.b), _byte(c.a))


## The GS colour (1 = 0x80) of a sprite record's colour bytes 0 .. 255 (a record without the float bits of +0x4a): the renderers
## FUN_00110d30 / FUN_00112028 send (c + 1) x 128 >> 8, the 128 the context's +0x390, FUN_0012a2c8's brightness word [C code; state:
## the packets of `work/captures/states_impact`, alpha 199 -> 100].
static func of_bytes(rgb: Vector3i, alpha: int) -> Color:
	return Color((rgb.x + 1) >> 1, (rgb.y + 1) >> 1, (rgb.z + 1) >> 1, (alpha + 1) >> 1) / 128.0


static func _byte(v: float) -> float:
	return (clampf(floorf(v * 128.0 + 0.01), 0.0, 255.0) + 0.25) / 255.0


## `code` with TOKEN replaced by `funcs`.
static func with_funcs(code: String) -> String:
	return code.replace(TOKEN, funcs())
