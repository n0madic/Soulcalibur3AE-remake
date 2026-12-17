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
const CONTEXT_ASPECT := Vector2(1.1, 1.0266667)
## The same unbiased loops' near fade: a float colour's alpha x w below w = 1, after the clamp (B03 0x110f60 / 0x116a34
## `vmulx.w vf1,vf1,vf2`, vf2.x = w); FUN_00112028 (draw type 3) has none [C disassembly; state 798's packet, alpha 59.7 -> 56].
const NEAR_FADE := 1.0
## A second pass over a surface already drawn (an env pass over its base, StageGlow's alpha passes over their draw): the GS draws
## it from the same vertices, so its Z equals the first pass's bit for bit and ZTST GEQUAL passes everywhere; Godot's other
## shader can land an ulp behind on some pixels and lose them (0778's node 161: lines of its env pass's alpha write lost behind
## its own opaque base).  `coplanar_position` moves the clip z toward the camera by COPLANAR_BIAS of itself (the reversed depth
## grows nearer): about a hundred ulps of the depth, 2 mm at 100 m.
const COPLANAR_BIAS := 1.0 / 65536.0
const COPLANAR_TOKEN := "//COPLANAR_GLSL"   # the shaders' line COPLANAR_GLSL replaces
const COPLANAR_GLSL := """
vec4 coplanar_position(mat4 proj, mat4 modelview, vec3 v) {
	vec4 p = proj * (modelview * vec4(v, 1.0));
	p.z *= 1.0 + %.10f;
	return p;
}
""" % COPLANAR_BIAS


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


## The GLSL of `field`, `depth`, `scaled_w`, `biased_w` and of a clip position at a given view depth (every name
## prefixed gs_: the shaders' uniforms, such as `bias`, stay apart).
static func funcs() -> String:
	return """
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
""" % [FTOI4, INT_MAX_F32, Z_WRAP, Z_WRAP, B, A, NEAR, A, B, NEAR, A, B, NEAR]


## `code` with TOKEN replaced by `funcs`.
static func with_funcs(code: String) -> String:
	return code.replace(TOKEN, funcs())
