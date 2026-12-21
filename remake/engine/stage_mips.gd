class_name StageMips
extends RefCounted
## The stage textures' own mip levels and the GS's choice of level (docs/formats/model.md 2.2 "Texture filter"; GS TEX1 /
## MIPTBP1).  561 of the 5,946 stage descriptors set MXL 1 .. 3 and a mip-mapping MMIN; their levels lie in VRAM at MIPTBP1's
## pointers (tools/a4_parse.py `mip_images`, the game's own pictures, not box filtered) and the GS picks one per pixel from the
## vertex's Q = 1 / w, w the view depth in world units (the projection +0x454 takes w = view z, the view +0x44c is rigid):
##   LOD = log2(w) x 2^L + K       (LCM 0; LCM 1: LOD = K)
## rounded to the nearest level for the *_MIPMAP_NEAREST filters (MMIN 2 / 4: every stage descriptor but four), blended
## between the two for *_MIPMAP_LINEAR (MMIN 5: four), clamped to 0 .. MXL; below 0 the base level magnified (MMAG linear).
## Godot picks its level from the screen derivatives instead, so the shaders sample `textureLod` at `gs_lod(w, mip)`.
##
## The fighters' two (a5/0086 and 0266 +0x2b10, TEX1 0xfe700000124) come in their extras.sc3_light ops (`apply_ops`).
##
## Source: `extras.sc3_stage_tex.mips` of the stage root (tools/sc3_gltf.py stage_tex_extras): per descriptor its materials'
## names, its levels 1 .. MXL as PNGs and TEX1's K, LCM, MMIN and L.  `apply` gives those materials one texture whose mip chain
## holds the game's levels (the base level is the material's own; the levels past MXL, never sampled, stay Godot's) and the
## material meta `sc3_mip` = `params`; a material without levels samples its base level (`NONE`: MXL 0).

const META := "sc3_mip"
const NONE := Vector4(0.0, 0.0, 1.0, 1.0)  # K, MXL, round (1) or blend (0), 2^L (0 for LCM 1): the base level alone
const MMIN_ROUND := [2, 4]                 # *_MIPMAP_NEAREST
const W_MIN := 1e-6                        # log2's floor (a fragment at the eye)
const LN2 := 0.6931471805599453
## The level the GS samples at view depth w for `mip` (`params`); the shaders' copy of `lod`.
const GLSL := """
float gs_lod(float w, vec4 m) {
	float l = log2(max(w, 1e-6)) * m.w + m.x;
	if (m.z > 0.5) {
		l = floor(l + 0.5);
	}
	return clamp(l, 0.0, m.y);
}
"""

var entries: Array = []                    # [{materials: [String], mip: Vector4, levels: [Image]}]


func _init(extras: Array) -> void:
	for e in extras:
		var levels := decode(e)
		if not levels.is_empty():
			entries.append({materials = e.materials, mip = params(e, levels.size()), levels = levels})


## An entry's levels (base64 PNGs, tools/sc3_gltf.py `mip_extras`) as RGBA8 images; empty when one does not load.
static func decode(e: Dictionary) -> Array[Image]:
	var levels: Array[Image] = []
	for png in e.get("levels", []):
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(png)) != OK:
			push_warning("a mip level of %s does not load" % [e.get("materials", "a fighter texture")])
			return []
		img.convert(Image.FORMAT_RGBA8)
		levels.append(img)
	return levels


## The mip entry of the op `name` in `ops` (extras.sc3_light.materials): its `mip`, or, when that is a material's name (the
## descriptor's other materials, tools/sc3_gltf.py light_keys), that material's; {} for none.
static func entry(ops: Dictionary, name: String) -> Dictionary:
	var m: Variant = (ops.get(name, {}) as Dictionary).get("mip")
	if m is String:
		m = (ops.get(m, {}) as Dictionary).get("mip")
	return m if m is Dictionary else {}


## Give the materials under `root` whose extras.sc3_light op (`ops`: name -> op) carries `mip` their game levels and the meta,
## as `apply` does for a stage: FighterLight's lit shader and the env passes over them (FighterRig.env_passes) read both; the
## materials of one descriptor share one texture.  A material that has the meta already is left as it is (the imported
## materials are shared by every instance of the glb); returns the count of materials given their levels.
static func apply_ops(root: Node, ops: Dictionary) -> int:
	var done := 0
	var made := {}                         # the entry's owner -> [texture, params]
	for mi: MeshInstance3D in ([root] if root is MeshInstance3D else []) + root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or mat.albedo_texture == null or mat.has_meta(META):
				continue
			var e := entry(ops, mat.resource_name)
			if e.is_empty():
				continue
			var m: Variant = ops[mat.resource_name].mip
			var key: String = m if m is String else mat.resource_name
			if not made.has(key):
				var levels := decode(e)
				var base := base_image(mat.albedo_texture, mat.resource_name) if not levels.is_empty() else null
				var tex := chain(base, levels) if base != null else null
				made[key] = [tex, params(e, levels.size())]
			if made[key][0] == null:
				push_warning("the mip levels of %s do not fit its texture" % mat.resource_name)
				continue
			mat.albedo_texture = made[key][0]
			mat.set_meta(META, made[key][1])
			done += 1
	return done


## TEX1's fields as the shaders take them: (K, MXL, round, 2^L or 0 for LCM 1).
static func params(e: Dictionary, mxl: int) -> Vector4:
	var scale := 0.0 if int(e.get("lcm", 0)) == 1 else float(1 << int(e.get("l", 0)))
	return Vector4(float(e.k), float(mxl), 1.0 if MMIN_ROUND.has(int(e.mmin)) else 0.0, scale)


## The GS's LOD (`GLSL`'s gs_lod) at view depth `w`.
static func lod(w: float, m: Vector4) -> float:
	var l := log(maxf(w, W_MIN)) / LN2 * m.w + m.x
	if m.z > 0.5:
		l = floorf(l + 0.5)
	return clampf(l, 0.0, m.y)


## The material's `params` (NONE for a material without the game's levels).
static func of(mat: Material) -> Vector4:
	return mat.get_meta(META, NONE) if mat else NONE


## True for a material with the game's levels (MXL > 0).
static func levelled(mat: Material) -> bool:
	return of(mat).y > 0.0


## Godot's own material at the GS's level (the viewer's --light=off, Godot's shading): `mat` drawn as Godot's BaseMaterial3D
## draws it (its shading mode, diffuse and specular models, blend, transparency, culling, depth, render priority, colour, UV
## scale and offset, vertex colours, decoded from sRGB where it says so with Godot's curve, roughness, metallic and specular),
## its texture read at `gs_lod` of `mip` (its `params`) where Godot picks the level from the screen derivatives.  The texture
## and the colour decode from sRGB as Godot's materials do: --light=off has no GammaFrame (viewer.gd `_setup_world`;
## tests/test_gamma_frame.gd exempts this shader alone with FighterLight's billboard one).  It draws the materials with the
## game's levels (`levelled`) there: the stage's (StageShade.bind_unlit) and the fighters' two (FighterLight.unlit).
## Regression: under --light=off they sampled the level Godot picks, trilinear between two, not the GS's.  It also draws the
## blends with the GS's alpha test there, with levels or not (`test`: their cutoff, FighterLight.alpha_cutoff; ALPHA_TEST): a
## BaseMaterial3D either blends or drops fragments.  They read the vertex colours whatever the material's flag says, for the
## test is on As = the texel's x the vertex's alpha and Godot's importer leaves the flag off for a material that is only ever
## its meshes' first primitive: BoutViewer.apply_gs_blend sets the stages', the fighters' keep the importer's.
const GODOT_SHADER := """
shader_type spatial;
render_mode %s;
uniform sampler2D tex : source_color, filter_linear_mipmap, %s;
uniform vec4 albedo : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);       // the material's uv1_offset: StageShade.sync, FighterLight.step_uv
uniform vec4 mip = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool vertex_colour = false;       // vertex_color_use_as_albedo
uniform bool srgb_colour = false;         // vertex_color_is_srgb
uniform float colour_scale = 1.0;         // of the stored vertex colours, before their decode (StageShade.COLOUR_SCALE)
uniform float cutoff = 0.5;
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform float specular = 0.5;
//LOD_GLSL

void vertex() {
	COLOR.rgb *= colour_scale;
	if (srgb_colour) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4)), COLOR.rgb * (1.0 / 12.92),
				lessThan(COLOR.rgb, vec3(0.04045)));
	}
	UV = UV * uv_scale + uv_offset;
}

void fragment() {
	vec4 t = textureLod(tex, UV, gs_lod(-VERTEX.z, mip));
	if (vertex_colour) {
		t *= COLOR;
	}
	ALBEDO = albedo.rgb * t.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular;
%s
}
"""
## BaseMaterial3D's transparency as `GODOT_SHADER` writes it (a hashed alpha as a plain one; the depth pre-pass in its modes),
## times ALPHA's start, 1 - the instance's transparency (StageAnim's node fades), as BaseMaterial3D does.  Regression: written
## over, it lost the fade of 0310's lava falls.
const GODOT_ALPHA := {
	BaseMaterial3D.TRANSPARENCY_ALPHA: "\tALPHA *= albedo.a * t.a;",
	BaseMaterial3D.TRANSPARENCY_ALPHA_HASH: "\tALPHA *= albedo.a * t.a;",
	BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS: "\tALPHA *= albedo.a * t.a;",
	BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR: "\tALPHA *= albedo.a * t.a;\n\tALPHA_SCISSOR_THRESHOLD = cutoff;",
}
## The alpha test of a blended fragment, after its ALPHA (As / 128, a node's fade in it): the GS draws none of its pixels below
## `cutoff`.  A discard, for Godot's ALPHA_SCISSOR_THRESHOLD draws the material with the opaque ones, unblended.
const ALPHA_TEST := "\n\tif (ALPHA < cutoff) {\n\t\tdiscard;\n\t}"
const GODOT_CULL := {BaseMaterial3D.CULL_BACK: "cull_back", BaseMaterial3D.CULL_FRONT: "cull_front",
		BaseMaterial3D.CULL_DISABLED: "cull_disabled"}
const GODOT_DIFFUSE := {BaseMaterial3D.DIFFUSE_BURLEY: "diffuse_burley", BaseMaterial3D.DIFFUSE_LAMBERT: "diffuse_lambert",
		BaseMaterial3D.DIFFUSE_LAMBERT_WRAP: "diffuse_lambert_wrap", BaseMaterial3D.DIFFUSE_TOON: "diffuse_toon"}
const GODOT_SPECULAR := {BaseMaterial3D.SPECULAR_SCHLICK_GGX: "specular_schlick_ggx",
		BaseMaterial3D.SPECULAR_TOON: "specular_toon", BaseMaterial3D.SPECULAR_DISABLED: "specular_disabled"}
static var _godot := {}                    # render modes + repeat + alpha lines -> Shader (GODOT_SHADER)


static func godot(mat: BaseMaterial3D, mip: Vector4, test := 0.0) -> ShaderMaterial:
	var modes: Array = [GODOT_CULL[mat.cull_mode], StageShade.BLEND.get(mat.blend_mode, "blend_mix"),
			StageShade.DEPTH.get(mat.depth_draw_mode, "depth_draw_opaque"), GODOT_DIFFUSE[mat.diffuse_mode],
			GODOT_SPECULAR[mat.specular_mode]]
	if mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		modes.append("unshaded")
	elif mat.shading_mode == BaseMaterial3D.SHADING_MODE_PER_VERTEX:
		modes.append("vertex_lighting")
	if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
		modes.append("depth_prepass_alpha")
	if mat.no_depth_test:
		modes.append("depth_test_disabled")
	var repeat := "repeat_enable" if mat.texture_repeat else "repeat_disable"
	var alpha: String = GODOT_ALPHA.get(mat.transparency, "") + (ALPHA_TEST if test > 0.0 else "")
	var key := ", ".join(modes) + repeat + alpha
	if not _godot.has(key):
		var sh := Shader.new()
		sh.code = (GODOT_SHADER % [", ".join(modes), repeat, alpha]).replace("//LOD_GLSL", GLSL)
		_godot[key] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _godot[key]
	sm.render_priority = mat.render_priority
	sm.set_shader_parameter("tex", mat.albedo_texture)
	sm.set_shader_parameter("albedo", mat.albedo_color)
	sm.set_shader_parameter("uv_scale", Vector2(mat.uv1_scale.x, mat.uv1_scale.y))
	sm.set_shader_parameter("uv_offset", Vector2(mat.uv1_offset.x, mat.uv1_offset.y))
	sm.set_shader_parameter("mip", mip)
	sm.set_shader_parameter("vertex_colour", mat.vertex_color_use_as_albedo or test > 0.0)
	sm.set_shader_parameter("srgb_colour", mat.vertex_color_is_srgb)
	sm.set_shader_parameter("colour_scale", mat.get_meta(StageShade.COLOUR_SCALE, 1.0))
	sm.set_shader_parameter("cutoff", test if test > 0.0 else mat.alpha_scissor_threshold)
	sm.set_shader_parameter("roughness", mat.roughness)
	sm.set_shader_parameter("metallic", mat.metallic)
	sm.set_shader_parameter("specular", mat.metallic_specular)
	return sm


## The image of the texture `tex` (the base level of `what`'s materials) for `chain`; null, with an error, when it is
## VRAM-compressed.  The port's textures import lossless (project.godot's importer_defaults "texture"); an editor session
## that draws one in a 3D view re-imports it compressed unless its .import is pinned (tools/import_pins.py), and the
## compressed image then refuses the levels and shows other texels than the game's.
static func base_image(tex: Texture2D, what: String) -> Image:
	var img := tex.get_image()
	if img != null and img.is_compressed():
		push_error("StageMips: the texture of %s is VRAM-compressed, its game mip levels are left out; pin the imports (make import: tools/import_pins.py) and import again" % what)
		return null
	return img


## A texture of `base`'s pixels whose levels 1 .. n are `levels` (each half the one before, at least 1); null when a level's
## size is not that, or when `base` is VRAM-compressed (it takes no levels: `base_image`).
static func chain(base: Image, levels: Array) -> ImageTexture:
	if base.is_compressed():
		return null
	var img := base.duplicate() as Image
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	var data := img.get_data()
	for i in levels.size():
		var n := i + 1
		var lv := levels[i] as Image
		if lv.get_size() != Vector2i(maxi(1, img.get_width() >> n), maxi(1, img.get_height() >> n)):
			return null
		var src := lv.get_data()
		var at := img.get_mipmap_offset(n)
		data = data.slice(0, at) + src + data.slice(at + src.size())
	img.set_data(img.get_width(), img.get_height(), true, Image.FORMAT_RGBA8, data)
	return ImageTexture.create_from_image(img)


## Give the named materials (`by_name`: resource_name -> [BaseMaterial3D], StageTex._collect) their game levels; returns the
## count of descriptors applied.
func apply(by_name: Dictionary) -> int:
	var done := 0
	for e in entries:
		var mats: Array = []
		for n in e.materials:
			mats.append_array(by_name.get(n, []))
		if mats.is_empty() or (mats[0] as BaseMaterial3D).albedo_texture == null:
			continue
		var base := base_image((mats[0] as BaseMaterial3D).albedo_texture, str(e.materials))
		if base == null:
			continue
		var tex := chain(base, e.levels)
		if tex == null:
			push_warning("mip levels of %s do not fit its texture" % [e.materials])
			continue
		for m in mats:
			(m as BaseMaterial3D).albedo_texture = tex
			(m as BaseMaterial3D).set_meta(META, e.mip)
		done += 1
	return done
