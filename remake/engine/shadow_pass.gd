class_name ShadowPass
extends MeshInstance3D
## The shadow pass of the fighters' volumes (ShadowRS's MdfV-Stt / C2S / End, FUN_001f9698 / FUN_001f9200 / FUN_001f9b08 [B03],
## docs/05 3 "Shadows"): the game draws the volumes (ShadowVolumes) against the scene's depth into a mask and then one sprite
## over the screen whose pixels take (S - D) A / 128 + D where the mask is set: S the pass's colour (ShadowVolumes.colour)
## packed by FUN_0011aa20 (each channel min(trunc(c x 255), 255), A = min(trunc(w x 128), 255)), D the frame buffer's colour.
## The port does it in one screen pass after the opaque scene: each pixel's depth point is tested against the volumes'
## prisms (their outlines, ShadowVolumes.outline) and takes the mask's level (ShadowVolumes.mask_level: + 1 for each adding
## volume holding it, - 1 for each subtracting one, modulo 16); a pixel whose level is not 0 is darkened, in the frame buffer's
## gamma values (the port's frame buffer holds them too until GammaFrame decodes it).  So a pixel inside two volumes is
## darkened once (save state 532, docs/05 3 "Shadows" [C]), one inside an adding and a subtracting volume not at all.
## The game's End sprite comes after every fighter draw, the blended ones too (Astaroth's fur fringe, save state 532), on the
## mask of the z buffer the blended draws leave as it is (Rock's blended parts over a point outside the volumes stay
## lit, save state 750), while Godot draws its transparent surfaces after this pass and its screen texture holds the opaque
## scene only: so the fighters' blended materials shade themselves where this pass shades the opaque scene behind them
## (`sdw_masked`, FighterLight SHADED), and so do the layers drawn before End in the game: the blended env passes of the
## fighters and the stage (StageTex), the stage's transparent surfaces (StageShade) and the glow mask's section-0 writes
## (StageGlow).  Every shader that holds the mask (`mask_glsl`) reads the frame's volumes from global uniforms, which the pass
## sets once a frame (one texture upload and three values, not every shaded material's parameters).
## The game's mask is taken on its z buffer, which the section-0 blends write too, while Godot's depth texture holds the opaque
## scene alone: StageUnder draws the stage's such draws once more, as their distance, and `sdw_masked` takes the nearer of the two.
## Regression: a layer over a half-transparent floor (0414's light and shade on its carpets) was tested at the ground below that
## floor, which the volumes do not reach, and stood lit in the shadow.

const MAX := 128                          # volumes a frame (two fighters: at most 2 x (fighter + weapon records) of the tables)
const SUBTRACT := 8                       # kinds[i] + this: a subtracting volume
const FLAT := 1e-12                       # a volume of no thickness (a zero length) holds no point
const VOLUME_TEXELS := 5                  # sdw_vols: a volume's texels (RGBA32F): its bound, its inverse matrix's columns
const BOUND_SLACK := 1e-3                 # the bound's radius x (1 + this) + this: float32 points on its sphere stay inside
## MASK_GLSL's globals but the textures sdw_vols and sdw_blends, and their types.
const GLOBALS := {&"sdw_count": RenderingServer.GLOBAL_VAR_TYPE_INT, &"sdw_colour": RenderingServer.GLOBAL_VAR_TYPE_VEC3,
		&"sdw_alpha": RenderingServer.GLOBAL_VAR_TYPE_FLOAT, &"sdw_blended": RenderingServer.GLOBAL_VAR_TYPE_BOOL}

## The mask and the shade (`mask_glsl`), every name prefixed sdw_ (the shaders that hold it keep their own names): the
## global uniforms the pass sets (GLOBALS, sdw_vols: VOLUME_TEXELS texels a volume, a sphere around its prism (centre, squared
## radius), then the columns of its inverse matrix, the kind in the first one's w, which reaches the product's w alone), the
## meshes' outlines, sdw_level(p) = ShadowVolumes.mask_level at the world point p (a point outside a volume's sphere skips its
## four other texels and the test: a texture fetch costs every shaded pixel more than a uniform array's read did),
## sdw_shade(d) = (S - D) A / 128 + D on gamma values, sdw_masked(uv, ...) = the level at the point of a screen position in the
## game's z buffer not 0, sdw_own(uv, p, ...) = the same for a draw that wrote its own z there, its view point `p`; COUNT_GLSL
## the count alone, for a shader of the opaque pass (one that reads the depth texture is drawn after it).
const COUNT_GLSL := "global uniform int sdw_count;"
const MASK_GLSL := """
global uniform sampler2D sdw_vols;
global uniform int sdw_count;
global uniform vec3 sdw_colour;           // S: 8-bit gamma values / 255
global uniform float sdw_alpha;           // A / 128
global uniform sampler2D sdw_blends;      // the view distance of the nearest blended draw that writes z: the sum of r and g, 0 none
global uniform bool sdw_blended;          // whether this frame has that picture
const vec2 SDW_OUTLINE[%d] = vec2[](%s);
const int SDW_START[5] = int[](%s);
const int SDW_SIZE[5] = int[](%s);

// written so that a NaN point is outside
bool sdw_inside(int k, vec3 q) {
	if (!(q.y >= 0.0 && q.y <= 1.0 && abs(q.x) <= 1.0 && abs(q.z) <= 1.0)) {
		return false;
	}
	int s = SDW_START[k];
	int n = SDW_SIZE[k];
	for (int i = 0; i < n; i++) {
		vec2 a = SDW_OUTLINE[s + i];
		vec2 e = SDW_OUTLINE[s + (i + 1) %% n] - a;
		if (!(e.x * (q.z - a.y) - e.y * (q.x - a.x) >= 0.0)) {    // the outlines run counter-clockwise in (x, z)
			return false;
		}
	}
	return true;
}

int sdw_level(vec3 p) {
	int level = 0;
	for (int i = 0; i < sdw_count; i++) {
		int t = %d * i;
		vec4 b = texelFetch(sdw_vols, ivec2(t, 0), 0);
		vec3 d = p - b.xyz;
		if (dot(d, d) > b.w) {            // (a NaN point goes on to the test)
			continue;
		}
		vec4 c0 = texelFetch(sdw_vols, ivec2(t + 1, 0), 0);
		mat4 inv = mat4(c0, texelFetch(sdw_vols, ivec2(t + 2, 0), 0), texelFetch(sdw_vols, ivec2(t + 3, 0), 0),
				texelFetch(sdw_vols, ivec2(t + 4, 0), 0));
		int k = int(c0.w);
		if (sdw_inside(k & 7, (inv * vec4(p, 1.0)).xyz)) {
			level += k < %d ? 1 : -1;
		}
	}
	return level & %d;                    // modulo ShadowVolumes.MASK_LEVELS
}

vec3 sdw_shade(vec3 d) {
	return clamp(d + (sdw_colour - d) * sdw_alpha, 0.0, 1.0);
}

uniform sampler2D sdw_depth : hint_depth_texture, filter_nearest;

float sdw_blend_distance(vec2 uv) {
	if (!sdw_blended) {
		return 0.0;
	}
	vec2 d = texelFetch(sdw_blends, ivec2(uv * vec2(textureSize(sdw_blends, 0))), 0).rg;
	return d.x + d.y;
}

// whether the mask is set at the screen position uv: the level at the point there of the opaque scene (Godot's depth texture,
// reverse z) or of the blended draw before it (nothing drawn: no point, white)
bool sdw_masked(vec2 uv, mat4 inv_proj, mat4 inv_view) {
	float z = textureLod(sdw_depth, uv, 0.0).r;
	float blend = sdw_blend_distance(uv);
	if (z <= 0.0 && blend <= 0.0) {
		return false;
	}
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, z > 0.0 ? z : 1.0, 1.0);
	vec3 p = v.xyz / v.w;
	if (blend > 0.0 && (z <= 0.0 || blend < -p.z)) {
		p *= blend / -p.z;
	}
	return sdw_level((inv_view * vec4(p, 1.0)).xyz) != 0;
}

// at a draw's own point p (view space) unless another one before it wrote its z there: the opaque scene's or a blended one's
bool sdw_own(vec2 uv, vec3 p, mat4 inv_proj, mat4 inv_view) {
	float z = textureLod(sdw_depth, uv, 0.0).r;
	float d = -p.z;
	if (z > 0.0) {
		vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, z, 1.0);
		d = min(d, -v.z / v.w);
	}
	float blend = sdw_blend_distance(uv);
	if (blend > 0.0) {
		d = min(d, blend);
	}
	return sdw_level((inv_view * vec4(p * (d / -p.z), 1.0)).xyz) != 0;
}
"""

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
uniform sampler2D screen : hint_screen_texture, filter_nearest;
void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

%s
void fragment() {
	if (!sdw_masked(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	ALBEDO = sdw_shade(textureLod(screen, SCREEN_UV, 0.0).rgb);
}
"""

## The globals as a pass last set them (RenderingServer gives them back in the editor alone): GLOBALS' values and `texels`,
## sdw_vols's floats (the volumes after the frame's count are left from before).
static var globals := {&"sdw_count": 0, &"sdw_colour": Vector3.ZERO, &"sdw_alpha": 0.0, &"sdw_blended": false}
static var texels := PackedFloat32Array()
static var _image: Image
static var _texture: ImageTexture
static var _no_blends: ImageTexture       # sdw_blends without a picture: one black texel
static var _blends: Texture2D             # the picture sdw_blends holds
static var _writer := 0                   # the instance id of the pass whose volumes the globals hold: its exit empties them

var mat := ShaderMaterial.new()


func _init() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	mesh = q
	extra_cull_margin = 16384.0                   # the quad covers the screen wherever its node stands
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mat.shader = shader()
	mat.render_priority = Material.RENDER_PRIORITY_MIN   # the first of the transparent pass: right after the opaque scene
	material_override = mat
	visible = false


## The mask's GLSL (MASK_GLSL) with the meshes' outlines (ShadowVolumes.outline) as constants; its globals made before the
## first shader that reads them.
static func mask_glsl() -> String:
	_add_globals()
	var pts := []
	var starts := []
	var sizes := []
	for k in ShadowVolumes.MESHES.size():
		var o := ShadowVolumes.outline(k)
		starts.append(str(pts.size()))
		sizes.append(str(o.size()))
		for p in o:
			pts.append("vec2(%.9f, %.9f)" % [p.x, p.y])
	return MASK_GLSL % [pts.size(), ", ".join(pts), ", ".join(starts), ", ".join(sizes), VOLUME_TEXELS, SUBTRACT,
			ShadowVolumes.MASK_LEVELS - 1]


## COUNT_GLSL, its global made before.
static func count_glsl() -> String:
	_add_globals()
	return COUNT_GLSL


## MASK_GLSL's global uniforms, added once (a shader that names a global the RenderingServer does not hold does not compile).
static func _add_globals() -> void:
	if _texture != null:
		return
	texels.resize(VOLUME_TEXELS * 4 * MAX)
	_image = Image.create_empty(VOLUME_TEXELS * MAX, 1, false, Image.FORMAT_RGBAF)
	_texture = ImageTexture.create_from_image(_image)
	RenderingServer.global_shader_parameter_add(&"sdw_vols", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _texture)
	_no_blends = ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBAF))
	_blends = _no_blends
	RenderingServer.global_shader_parameter_add(&"sdw_blends", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _blends)
	for g: StringName in GLOBALS:
		RenderingServer.global_shader_parameter_add(g, GLOBALS[g], globals[g])


## Whether the frame has volumes: the picture for `sdw_blends` is of use.
static func casting() -> bool:
	return globals[&"sdw_count"] > 0


## The picture of the blended draws' distance (StageUnder) for the masks from now on, `on`: this frame's.  The texture changes with
## the stage alone: every material that holds the mask is made anew for it.
static func set_blends(tex: Texture2D, on: bool) -> void:
	_add_globals()
	if on and tex != _blends:
		_blends = tex
		RenderingServer.global_shader_parameter_set(&"sdw_blends", tex)
	if on != globals[&"sdw_blended"] and (on or tex == _blends):
		_set_global(&"sdw_blended", on)


## The picture `tex` is about to go.
static func drop_blends(tex: Texture2D) -> void:
	if tex == _blends:
		set_blends(tex, false)
		_blends = _no_blends
		RenderingServer.global_shader_parameter_set(&"sdw_blends", _blends)


static func _set_global(g: StringName, value: Variant) -> void:
	globals[g] = value
	RenderingServer.global_shader_parameter_set(g, value)


## The pass's shader.
static func shader() -> Shader:
	var sh := Shader.new()
	sh.code = SHADER % mask_glsl()
	return sh


## FUN_0011aa20 (255.0) of the pass's colour: (S, A / 128).
static func packed(c: Vector4) -> Array:
	var s := Vector3(mini(int(c.x * 255.0), 255), mini(int(c.y * 255.0), 255), mini(int(c.z * 255.0), 255)) / 255.0
	return [s, mini(int(c.w * 128.0), 255) / 128.0]


## This frame's volumes ([{matrix, kind, sign}], ShadowVolumes.step) under colour `c` (ShadowVolumes.colour) into the mask's
## globals; none hides the pass.
func show_volumes(vols: Array, c: Vector4) -> void:
	var n := mini(vols.size(), MAX)
	if vols.size() > MAX:
		push_warning("ShadowPass: %d volumes, drawing %d" % [vols.size(), MAX])
	var f := texels
	var k := 0
	for i in n:
		var m: Transform3D = vols[i].matrix
		if absf(m.basis.determinant()) < FLAT:
			continue
		var o := VOLUME_TEXELS * 4 * k
		var b := bound(m)
		f[o] = b.x
		f[o + 1] = b.y
		f[o + 2] = b.z
		f[o + 3] = b.w
		o += 4
		var q := Projection(m.affine_inverse())
		for col in 4:
			var v: Vector4 = q[col]
			f[o] = v.x
			f[o + 1] = v.y
			f[o + 2] = v.z
			f[o + 3] = v.w
			o += 4
		f[VOLUME_TEXELS * 4 * k + 7] = int(vols[i].kind) + (SUBTRACT if int(vols[i].sign) < 0 else 0)
		k += 1
	texels = f
	var p := packed(c)
	if k == 0 or p[1] <= 0.0:
		hide_volumes()
		return
	_image.set_data(VOLUME_TEXELS * MAX, 1, false, Image.FORMAT_RGBAF, f.to_byte_array())
	_texture.update(_image)
	_writer = get_instance_id()
	_set_global(&"sdw_count", k)
	_set_global(&"sdw_colour", p[0])
	_set_global(&"sdw_alpha", p[1])
	visible = true


## A sphere around the prism of matrix `m` (its box x, z in -1 .. 1, y in 0 .. 1): (centre, squared radius), the radius
## widened by BOUND_SLACK.
static func bound(m: Transform3D) -> Vector4:
	var c := m * Vector3(0, 0.5, 0)
	var r := 0.0
	for s: Vector3 in [Vector3(1, 0.5, 1), Vector3(1, 0.5, -1), Vector3(1, -0.5, 1), Vector3(1, -0.5, -1)]:
		r = maxf(r, (m.basis * s).length())
	r = r * (1.0 + BOUND_SLACK) + BOUND_SLACK
	return Vector4(c.x, c.y, c.z, r * r)


## No shadows this frame: the pass hidden, the mask empty.
func hide_volumes() -> void:
	visible = false
	_writer = get_instance_id()
	_set_global(&"sdw_count", 0)


## The pass whose volumes the globals hold empties them as it leaves (the views after a bout draw no shadow: the select's previews
## hold the mask too); another pass's leaving keeps them.
func _notification(what: int) -> void:
	if (what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE) and _writer == get_instance_id():
		_writer = 0
		_set_global(&"sdw_count", 0)
