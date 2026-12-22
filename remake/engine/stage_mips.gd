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


## The alpha test of a blended fragment, after its ALPHA (As / 128, a node's fade in it): the GS draws none of its pixels below
## `cutoff`.  A discard, for Godot's ALPHA_SCISSOR_THRESHOLD draws the material with the opaque ones, unblended.
const ALPHA_TEST := "\n\tif (ALPHA < cutoff) {\n\t\tdiscard;\n\t}"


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
