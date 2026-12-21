class_name StageTex
extends RefCounted
## Stage texture animation (docs/formats/stage-geometry.md 4 / 5; A10 addresses):
## * UV animation, draw-list op 0x08 (FUN_00108bc8): every frame the op of a block hands its offset to the VU1 constants of the
##   block's draws and then steps its own floats by dt.  The draws sample `(uv + offset) x scale` (FUN_0010b190: offset x the
##   bind's UV scale); the glb bakes `uv x scale`, so the material's uv1_offset is `offset x scale`.  Modes: 0 scroll
##   {u, v, du, dv}; 1 sprite sheet {t, n, speed}: cell (t mod cols, t div cols), t wraps at n; 2 wave {phase, v, amp, dphase,
##   dv}: offset (sin(phase) x amp, v).  Scroll and wave keep the fractional part (FUN_0035cf70 = modff).
## * Texture flip-books: the transform tuple (0x14) steps a counter (frame += rate x dt, wraps at count) and the draw tuple
##   (0x14) uploads frame `(int) frame` of the track into the texture's VRAM hole every frame (FUN_0010f6d8).
## * Env-mapped passes, VU1 program 3 (stage-geometry.md 4.2): the micro-program maps `e = (n + p x k) x Rn x View` (exported
##   as NORMAL x TEXCOORD_1.x in the rest world, `Rn` = the node rows normalised) to `uv = -scale x (0.5 + 0.5 e.xy)` in the
##   engine's view axes (x = -x of Godot's view, y = y), colour = the node colour constant (brightness 1 in a bout, alpha =
##   the node weight).  A pass with C = Ad adds `env x Ad`; Ad, the frame-buffer alpha, is the alpha the pass drawn before it
##   over the same packet wrote: its texture alpha x vertex alpha (or its env texel) [L: other draws between the two passes
##   are not taken into account].  A fighter's pass blends by its own descriptor (formats/model.md 2.2 "The env pass's
##   blend"): Cs x Ad + Cd, Cs x As + Cd, Cs (opaque), or Cd x As (+ Cs): the frame times the sphere map's alpha As, up to
##   1.98 (`alpha_scale` over the texture's GS byte), drawn as Godot's premultiplied blend `Cs' + Cd x (1 - A)` with
##   A = 1 - As (a float target takes 1 - A above 1).  The materials are replaced by `ENV_SHADER`.
## * The game steps an op-8 block only while the block is drawn: a node the walker skips (weight 0, FUN_00104960) is not walked,
##   and the block's first op, op 6 (FUN_001088e0 case 6, A10 0x1089c8), jumps past it when its bounding sphere is out of view
##   (`sphere_in_view`; every one of the 1,942 UV blocks has its op 6 before its op 8).  With `link` and a camera, `step` does the
##   same; the side planes take the port's window, whose 4:3 is the game's (a wider window steps the blocks it shows).
##
## Source: `extras.sc3_stage_tex` of the stage root (tools/sc3_gltf.py stage_tex_extras): per UV-animated block its own
## material, mode, columns, floats, UV scale, draw node and op-6 sphere; per animated texture its materials, the frames stacked in one PNG and the
## counter; per env pass its material, UV scale and destination-alpha source (`add`: additive whatever the material's blend
## mode, `mul`: Cd x As, with `plus_cs` Cd x As + Cs, `alpha_scale`: its texture's alpha is the GS's byte, As = a x 255 / 128:
## the fighters' extra pass by its descriptor's blend, tools/sc3_gltf.py env_materials; `culled`: a fighter pass whose
## micro-program is from the back-face culled table, drawn without its back faces; `glow`: its env texture's GS alpha where it
## reaches a glow's AREF above 0x80, StageGlow.mark_env); per mip-mapped descriptor its game levels (StageMips, applied first).

const UV_SCROLL := 0
const UV_SHEET := 1
const UV_WAVE := 2
const SHEET_SNAP := 0.01                # mode 1: a wrapped t below 0.01 x dt restarts at 0
const CULL_NEAR := 0.08                 # vf21.z of op 6's near test: the render context's near +0xe5c (FUN_001079d8)
## Godot's camera axes -> the engine's view axes (x left, y up, z forward)
const ENGINE_AXES := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
const AD_NONE := 0                      # env pass blends by its own alpha (C = As) or is opaque
const AD_BASE := 1                      # C = Ad: the base pass's texture alpha x vertex alpha
const AD_BASE_ENV := 2                  # C = Ad over an env pass: that pass's env texel alpha
const ENV_OPAQUE := 0                   # an env pass's blend (`blend` of an entry, bind): Cs
const ENV_ADD := 1                      # Cs x C + Cd (C: `dest_alpha`)
const ENV_MUL := 2                      # Cd x As, + Cs with `plus_cs`
## The env pass's UV (program 3's sphere map): `n` x `k` in the node's frame with its rows normalised, into the view, mapped to
## -s x (0.5 + 0.5 e.xy) in the engine's view axes.  Shared by ENV_SHADER and StageGlow's mask pass over the same draw.
const ENV_UV_GLSL := """
vec2 env_uv_of(vec3 n, float k, mat4 model, mat4 view, vec2 s) {
	vec3 e = n * k;
	mat3 r = mat3(normalize(model[0].xyz), normalize(model[1].xyz), normalize(model[2].xyz));
	vec3 v = mat3(view) * (r * e);
	return -s * (0.5 + 0.5 * vec2(-v.x, v.y));
}
"""
const ENV_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, %s;
uniform sampler2D env_tex : filter_linear_mipmap, repeat_enable;   // the stored (gamma) values, as the GS reads them
uniform sampler2D base_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 env_mip = vec4(0.0, 0.0, 1.0, 1.0);                   // the GS's level of each (StageMips)
uniform vec4 base_mip = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec2 scale = vec2(1.0);
uniform int dest_alpha = 0;
uniform float alpha_scale = 1.0;                                   // the env texture's alpha -> As (its GS byte: 255 / 128)
uniform bool plus_cs = false;                                      // Cd x As + Cs (ENV_MUL)
varying vec2 env_uv;
//MASK_GLSL
//LOD_GLSL
//ENV_UV_GLSL
//COPLANAR_GLSL
void vertex() {
	env_uv = env_uv_of(NORMAL, UV2.x, MODEL_MATRIX, VIEW_MATRIX, scale);
	POSITION = coplanar_position(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX);   // over its base: the GS's equal Z
}
void fragment() {
	vec4 t = textureLod(env_tex, env_uv, gs_lod(-VERTEX.z, env_mip));
	ALBEDO = t.rgb;
//MASK_SHADE
	%s
}
"""
## Under the shadow mask an additive pass adds 1 - A of its gamma colour (FighterLight SHADED's ADD): the game's End darkens the
## frame after it (the fighters' env passes are drawn in section 0, the stage's in buffer set 0, both before End).  A Cd x As
## pass scales a frame the mask already darkened, so only its Cs takes the shade.
const ADD_SHADE := "ALBEDO *= 1.0 - sdw_alpha;"
## Cd x As (+ Cs) in Godot's premultiplied blend `ALBEDO + Cd x (1 - ALPHA)`: ALPHA = 1 - As, below 0 where As goes above 1.
const MUL_ALPHA := "ALBEDO *= float(plus_cs);\n\tALPHA = 1.0 - t.a * alpha_scale;"
## A pass over a frame of linear values (`linear`: the viewer's --light=off, whose camera has no GammaFrame and whose materials
## write linear ones): the GS blends its stored values, r = Cs x C + Cd or Cd x As + Cs, so the pass takes Cd from the frame
## after the opaque draws (the screen texture: its base, an opaque draw of section 0 but for the few on a blended base, which
## it takes for what lies behind them), computes r in the GS's values and gives Godot's blend what makes it the decoded r.  An
## opaque pass decodes its texel alone (a screen texture would make it a transparent draw).  Regression: under --light=off the
## passes added their stored values to the linear frame, a sheen several times too bright (Rock's skin grey blue).
const LINEAR_GLSL := """
vec3 to_linear(vec3 g) {
	return mix(pow((g + vec3(0.055)) / 1.055, vec3(2.4)), g / 12.92, lessThan(g, vec3(0.04045)));
}

vec3 to_stored(vec3 l) {
	return mix(1.055 * pow(l, vec3(1.0 / 2.4)) - vec3(0.055), l * 12.92, lessThan(l, vec3(0.0031308)));
}
"""
const LINEAR_SCREEN := "uniform sampler2D frame : hint_screen_texture, filter_nearest, repeat_disable;\n"
const LINEAR_OUT := {
	ENV_OPAQUE: "\n\tALBEDO = to_linear(ALBEDO);",
	ENV_ADD: "\n\tvec3 cd = max(textureLod(frame, SCREEN_UV, 0.0).rgb, vec3(0.0));" +
			"\n\tALBEDO = (to_linear(to_stored(cd) + ALBEDO * ALPHA) - cd) / max(ALPHA, 1e-3);",
	ENV_MUL: "\n\tvec3 cd = max(textureLod(frame, SCREEN_UV, 0.0).rgb, vec3(0.0));" +
			"\n\tALBEDO = to_linear(to_stored(cd) * (1.0 - ALPHA) + ALBEDO) - cd * (1.0 - ALPHA);",
}

var uv: Array = []                      # [{mats: [BaseMaterial3D], material, mode, cols, v: PackedFloat32Array, scale: Vector2,
										#   node: glb node name, sphere: Vector4 (x, y, z, r) or null, index: StageAnim node or -1}]
var anim: StageAnim = null              # the stage's nodes (link): their worlds and weights decide which blocks step
var books: Array = []                   # [{mats, materials, frames: [Texture2D], count, rate, frame}]
var env: Array = []                     # [{material, base, dest_alpha (AD_*), scale: Vector2, shader: ShaderMaterial, add, mul,
										#   plus_cs, alpha_scale, culled, section, blend: ENV_* (bind), glow: its glow mask or null
										#   (StageGlow.mark_env), surfaces: [[MeshInstance3D, surface]] the pass draws on (bind)}]
var linear := false                     # the frame holds linear values (--light=off: a camera without GammaFrame): LINEAR_OUT
var mips: StageMips
var tests: Array = []                   # [{materials: [String], above}] the blended descriptors' alpha tests (StageShade.CUTOFF)
var colour_scales: Array = []           # [{material, scale}] the materials with vertex colours above 1 (StageShade.COLOUR_SCALE)
var _shaders := {}                      # blend x 2 + culled -> Shader


func _init(extras: Dictionary, linear_frame := false) -> void:
	linear = linear_frame
	mips = StageMips.new(extras.get("mips", []))
	tests = extras.get("tests", [])
	colour_scales = extras.get("colour_scales", [])
	for e in extras.get("uv", []):
		var sph: Variant = e.get("sphere")
		uv.append({material = e.material, mats = [], mode = int(e.mode), cols = int(e.cols),
				v = PackedFloat32Array(e.values), scale = Vector2(e.scale[0], e.scale[1]), node = str(e.get("node", "")),
				sphere = null if sph == null else Vector4(sph[0], sph[1], sph[2], sph[3]), index = -1})
	for e in extras.get("flipbooks", []):
		var atlas := Image.new()
		if atlas.load_png_from_buffer(Marshalls.base64_to_raw(e.atlas)) != OK:
			push_warning("flip-book atlas of %s does not load" % [e.materials])
			continue
		var frames: Array[Texture2D] = []
		var w := int(e.width)
		var h := int(e.height)
		for i in int(e.count):
			frames.append(ImageTexture.create_from_image(atlas.get_region(Rect2i(0, i * h, w, h))))
		books.append({materials = e.materials, mats = [], frames = frames, count = int(e.count),
				rate = float(e.rate), frame = StageAnim.f32(e.frame)})
	for e in extras.get("env", []):
		var ad := AD_NONE
		if e.dest_alpha and e.base != null:
			ad = AD_BASE_ENV if e.base_env else AD_BASE
		env.append({material = e.material, base = e.base if e.base != null else "", dest_alpha = ad,
				scale = Vector2(e.scale[0], e.scale[1]), shader = null, add = bool(e.get("add", false)),
				mul = bool(e.get("mul", false)), plus_cs = bool(e.get("plus_cs", false)),
				alpha_scale = float(e.get("alpha_scale", 1.0)), culled = bool(e.get("culled", false)),
				section = int(e.get("section", 0)), blend = ENV_OPAQUE, glow = e.get("glow"), surfaces = []})


## Find the materials by name under the stage root (the importer shares one material per glTF material).
func bind(stage_root: Node) -> void:
	var by_name := {}
	_collect(stage_root, by_name)
	mips.apply(by_name)
	for t: Dictionary in tests:
		for n: String in t.materials:
			for mat: BaseMaterial3D in by_name.get(n, []):
				mat.set_meta(StageShade.CUTOFF, FighterLight.alpha_cutoff(t))
	for c: Dictionary in colour_scales:
		for mat: BaseMaterial3D in by_name.get(c.material, []):
			mat.set_meta(StageShade.COLOUR_SCALE, float(c.scale))
	for e in uv:
		e.mats = by_name.get(e.material, [])
	for b in books:
		for n in b.materials:
			b.mats.append_array(by_name.get(n, []))
	for b in books:
		_show_frame(b)
	var surfaces := {}
	_surfaces(stage_root, surfaces)
	for e in env:
		var src: Array = by_name.get(e.material, [])
		if src.is_empty():
			continue
		var mat := src[0] as BaseMaterial3D
		var sm := ShaderMaterial.new()
		e.blend = ENV_MUL if e.mul else ENV_ADD if e.add or mat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD else ENV_OPAQUE
		var base: Array = by_name.get(e.base, [])
		sm.shader = _env_shader(e.blend, e.culled)
		sm.set_shader_parameter("env_tex", mat.albedo_texture)
		sm.set_shader_parameter("env_mip", StageMips.of(mat))
		sm.set_shader_parameter("scale", e.scale)
		sm.set_shader_parameter("dest_alpha", e.dest_alpha)
		sm.set_shader_parameter("alpha_scale", e.alpha_scale)
		sm.set_shader_parameter("plus_cs", e.plus_cs)
		if not base.is_empty():
			sm.set_shader_parameter("base_tex", (base[0] as BaseMaterial3D).albedo_texture)
			sm.set_shader_parameter("base_mip", StageMips.of(base[0] as BaseMaterial3D))
		e.shader = sm
		e.surfaces = surfaces.get(mat, [])
		for s in e.surfaces:
			(s[0] as MeshInstance3D).set_surface_override_material(s[1], sm)


## The env pass's shader by its blend (ENV_*); `culled`: its micro-program is the back-face culled one (FighterLight.culled).
## Each texture is sampled at the GS's level (StageMips: the base level of a descriptor without mip levels).
func _env_shader(blend: int, culled := false) -> Shader:
	var key := blend * 2 + int(culled)
	if not _shaders.has(key):
		var sh := Shader.new()
		var lod := "gs_lod(-VERTEX.z, base_mip)"
		var alpha := "ALPHA = dest_alpha == %d ? textureLod(base_tex, UV, %s).a * COLOR.a : dest_alpha == %d ? textureLod(base_tex, env_uv, %s).a : t.a * alpha_scale;" % [AD_BASE, lod, AD_BASE_ENV, lod]
		# TODO: the game's section-0 env pass writes its z (TEST_1 0x50000, no alpha test); a blended one writes none here, so over
		# the texels its base's alpha test drops (a5/0158, 0160, 0162) the depth behind them stays
		var modes := {ENV_OPAQUE: ["depth_draw_opaque", ""], ENV_ADD: ["blend_add, depth_draw_never", alpha],
				ENV_MUL: ["blend_premul_alpha, depth_draw_never", MUL_ALPHA]}
		sh.code = (ENV_SHADER % modes[blend]) \
				.replace("//LOD_GLSL", StageMips.GLSL).replace("//ENV_UV_GLSL", ENV_UV_GLSL) \
				.replace(GsDepth.COPLANAR_TOKEN, GsDepth.COPLANAR_GLSL)
		if blend != ENV_OPAQUE:
			sh.code = sh.code.replace("//MASK_GLSL", ShadowPass.mask_glsl()) \
					.replace("//MASK_SHADE", FighterLight.MASK_SHADE % ADD_SHADE)
		if linear:
			sh.code = sh.code.replace("varying vec2 env_uv;\n", (LINEAR_SCREEN if blend != ENV_OPAQUE else "") + LINEAR_GLSL + "varying vec2 env_uv;\n")
			sh.code = sh.code.insert(sh.code.rfind("}"), LINEAR_OUT[blend] + "\n")
		if culled:
			sh.code = sh.code.replace("cull_disabled", "cull_back")
		_shaders[key] = sh
	return _shaders[key]


func _surfaces(node: Node, out: Dictionary) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat:
				(out.get_or_add(mat, []) as Array).append([mi, s])
	for c in node.get_children():
		_surfaces(c, out)


func _collect(node: Node, by_name: Dictionary) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat:
				var list: Array = by_name.get_or_add(mat.resource_name, [])
				if not list.has(mat):
					list.append(mat)
	for c in node.get_children():
		_collect(c, by_name)


## Tie the UV blocks to the stage's nodes by their glb names: `step` with a camera then moves a block only while it is drawn.
func link(stage_anim: StageAnim) -> void:
	anim = stage_anim
	var by_name := {}
	for i in stage_anim.nodes.size():
		by_name[str(stage_anim.nodes[i].name)] = i
	for e in uv:
		e.index = by_name.get(e.node, -1)


## One frame: the flip-book counters step first (transform stream), then each op 8 shows its offset and steps (draw stream).
## With a camera and `link`, a block whose node is not walked or whose sphere is out of the camera's view keeps its offset and
## floats (FUN_00104960 / FUN_001088e0); after StageAnim.step, whose node worlds and weights it reads.
func step(dt: float, camera: Camera3D = null) -> void:
	for b in books:
		b.frame = StageAnim.f32(b.frame + StageAnim.f32(b.rate * dt))
		if b.frame >= b.count:
			b.frame = StageAnim.f32(b.frame - b.count)
		_show_frame(b)
	var cull := camera != null and anim != null
	var view := Transform3D.IDENTITY
	var tan_half := Vector2.ZERO
	if cull:
		view = engine_view(camera.global_transform)
		var size := camera.get_viewport().get_visible_rect().size
		tan_half.y = tan(deg_to_rad(camera.fov) * 0.5)
		tan_half.x = tan_half.y * size.x / size.y
	for e in uv:
		if cull and e.index >= 0 and (not anim.node_drawn(e.index)
				or e.sphere != null and not sphere_in_view(e.sphere, anim.node_world(e.index), view, tan_half)):
			continue
		var v: PackedFloat32Array = e.v
		var off := uv_step(e.mode, e.cols, v, dt)
		e.v = v
		for mat in e.mats:
			(mat as BaseMaterial3D).uv1_offset = Vector3(off.x * e.scale.x, off.y * e.scale.y, 0.0)


func _show_frame(b: Dictionary) -> void:
	var tex: Texture2D = b.frames[clampi(int(b.frame), 0, b.count - 1)]
	for mat in b.mats:
		(mat as BaseMaterial3D).albedo_texture = tex


## The engine's view matrix of a Godot camera transform: world -> view axes x left, y up, z forward.
static func engine_view(camera: Transform3D) -> Transform3D:
	return Transform3D(ENGINE_AXES, Vector3.ZERO) * camera.affine_inverse()


## Op 6's view test (FUN_001088e0 case 6, A10 0x1089c8): p = the sphere's centre x the node's world x the view, r' = r x the
## largest axis scale of the node's world (DAT_004e50d4, FUN_00109980: every stage block is walked with matrix flag bit 0); out of
## view when one side plane's distance `n . p` (n = normalize(+-1, 0, tx) / normalize(0, +-1, ty): FUN_001079d8's planes through
## the eye, tx / ty the view's half tangents) or the near distance p.z - CULL_NEAR is below -r' (VCLIP mask 0xaa8).
static func sphere_in_view(sphere: Vector4, world: Transform3D, view: Transform3D, tan_half: Vector2) -> bool:
	var p := view * (world * Vector3(sphere.x, sphere.y, sphere.z))
	var sc := world.basis.get_scale().abs()
	var r := -sphere.w * maxf(sc.x, maxf(sc.y, sc.z))
	if p.z - CULL_NEAR < r:
		return false
	for n: Vector3 in [Vector3(1, 0, tan_half.x), Vector3(-1, 0, tan_half.x), Vector3(0, 1, tan_half.y),
			Vector3(0, -1, tan_half.y)]:
		if n.normalized().dot(p) < r:
			return false
	return true


## FUN_00108bc8 on the floats `v` of one op 8 (stepped in place): -> the offset it hands to this frame's draws.
static func uv_step(mode: int, cols: int, v: PackedFloat32Array, dt: float) -> Vector2:
	var off := Vector2.ZERO
	match mode:
		UV_SCROLL:
			off = Vector2(v[0], v[1])
			v[0] = fmod(StageAnim.f32(v[0] + StageAnim.f32(v[2] * dt)), 1.0)
			v[1] = fmod(StageAnim.f32(v[1] + StageAnim.f32(v[3] * dt)), 1.0)
		UV_SHEET:
			var t := int(v[0])
			off = Vector2(t % cols, t / cols)
			var nt: float = StageAnim.f32(v[0] + StageAnim.f32(v[2] * dt))
			if v[1] <= nt:
				nt = StageAnim.f32(nt - v[1])
				if nt < StageAnim.f32(dt * SHEET_SNAP):
					nt = 0.0
			v[0] = nt
		UV_WAVE:
			off = Vector2(StageAnim.f32(sin(v[0] * TAU) * v[2]), v[1])
			v[0] = fmod(StageAnim.f32(v[0] + StageAnim.f32(v[3] * dt)), 1.0)
			v[1] = fmod(StageAnim.f32(v[1] + StageAnim.f32(v[4] * dt)), 1.0)
	return off
