class_name SkinNormals
extends RefCounted
## The skinned normals as the game's micro-programs light with them (docs/formats/model.md 5.4): set B's programs sum
## n = sum(w_b R_b n_b) over a vertex's influences and use the sum as it is, for the diffuse and specular dot products (182, 442,
## ..) and for the env passes' sphere map (840); the whole set holds no reciprocal square root.  So a vertex of a bent joint is
## lit by a shorter normal (two bones 90 degrees apart, half each: 0.71) and one of a scaled bone by a longer one (Night Terror's
## wings, weapon scale 1.15).  Godot skins in a compute pass that normalises the normal and leaves a vertex shader neither the
## influences nor the bones, so the glb carries both as custom channels (tools/sc3_gltf.py `skin_channels`: CUSTOM0 the bind
## pose's normal, CUSTOM1 / CUSTOM2 the influences, 2 x joint + weight) and this object keeps each skin's bone matrices in a
## texture, a row of three texels (the basis' columns) per joint, written when the skeleton hands its pose to the skin
## (`skeleton_updated`: once a drawn frame, after every pose step).
## Regression: the lit normal was normalised, so Night Terror's wings were 6 % too dark and every bent joint too bright.

const META := "skin_normals"               # the skeleton's meta: its SkinNormals
const TOKEN := "//SKIN_NORMAL_GLSL"
## `skin_normal(NORMAL, CUSTOM0.xyz, CUSTOM1, CUSTOM2)`: the game's sum in the skeleton's frame, `n` itself on a material without
## (`skin_on` false: a rigid part, whose node's rows the game normalises, FUN_001023a8).
const GLSL := """
uniform sampler2D skin_rows : filter_nearest, repeat_disable;
uniform bool skin_on = false;
vec3 skin_normal(vec3 n, vec3 own, vec4 a, vec4 b) {
	if (!skin_on) {
		return n;
	}
	vec3 s = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		float f = i < 4 ? a[i] : b[i - 4];
		if (f <= 0.0) {
			break;
		}
		int j = int(floor(f * 0.5));
		vec3 r = texelFetch(skin_rows, ivec2(0, j), 0).xyz * own.x + texelFetch(skin_rows, ivec2(1, j), 0).xyz * own.y
				+ texelFetch(skin_rows, ivec2(2, j), 0).xyz * own.z;
		s += r * (f - 2.0 * float(j));
	}
	return s;
}
"""
const ROW := 3                             # texels of a joint's row, RGB floats

var skeleton: Skeleton3D
var skins: Array = []                      # [{skin, bones: PackedInt32Array, binds: Array[Basis], rows: PackedVector3Array,
										   #   image: Image, texture: ImageTexture}]


## Give the material `sm` that draws surface `s` of `mi` the bones of its skin; false, the material unchanged, for a surface
## without the channels (a rigid part, an unlit draw, a billboard) or without a skeleton.  Call it for every material whose shader
## holds `GLSL`: a material is drawn on one skin (a body's or a weapon's own).
static func give(mi: MeshInstance3D, s: int, sm: ShaderMaterial) -> bool:
	if mi.skin == null or mi.skeleton.is_empty() or not carries(mi.mesh, s):
		return false
	var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if sk == null:
		push_error("SkinNormals: %s has a skin but no skeleton at %s" % [mi.name, mi.skeleton])
		return false
	var own: SkinNormals = sk.get_meta(META) if sk.has_meta(META) else SkinNormals.new(sk)
	sm.set_shader_parameter("skin_rows", own.texture_of(mi.skin))
	sm.set_shader_parameter("skin_on", true)
	return true


## True for a surface with the influences' channel (CUSTOM1; the billboards have CUSTOM0 alone).
static func carries(mesh: Mesh, s: int) -> bool:
	return mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_CUSTOM1 != 0


func _init(sk: Skeleton3D) -> void:
	skeleton = sk
	sk.set_meta(META, self)
	sk.skeleton_updated.connect(update)


## The bone texture of `skin` on this skeleton.
func texture_of(skin: Skin) -> ImageTexture:
	for e in skins:
		if e.skin == skin:
			return e.texture
	var n := skin.get_bind_count()
	var binds: Array[Basis] = []
	var e := {skin = skin, bones = PackedInt32Array(), binds = binds, rows = PackedVector3Array(), image = null, texture = null}
	e.rows.resize(ROW * n)
	for i in n:
		var bind := String(skin.get_bind_name(i))
		e.bones.append(skeleton.find_bone(bind) if bind != "" else skin.get_bind_bone(i))
		e.binds.append(skin.get_bind_pose(i).basis)
	_rows(e)
	e.image = Image.create_from_data(ROW, n, false, Image.FORMAT_RGBF, e.rows.to_byte_array())
	e.texture = ImageTexture.create_from_image(e.image)
	skins.append(e)
	return e.texture


## The skeleton's pose into every skin's texture.
func update() -> void:
	for e in skins:
		_rows(e)
		(e.image as Image).set_data(ROW, e.bones.size(), false, Image.FORMAT_RGBF, (e.rows as PackedVector3Array).to_byte_array())
		(e.texture as ImageTexture).update(e.image)


func _rows(e: Dictionary) -> void:
	var rows: PackedVector3Array = e.rows
	var bones: PackedInt32Array = e.bones
	var binds: Array[Basis] = e.binds
	var o := 0
	for i in bones.size():
		if bones[i] >= 0:
			var b := skeleton.get_bone_global_pose(bones[i]).basis * binds[i]
			rows[o] = b.x
			rows[o + 1] = b.y
			rows[o + 2] = b.z
		o += ROW
	e.rows = rows


## The shader's sum on the CPU (tests): the normal of vertex `v` of the surface arrays `arr` in the skeleton's frame.
func normal_of(skin: Skin, arr: Array, v: int) -> Vector3:
	texture_of(skin)
	var rows: PackedVector3Array
	for e in skins:
		if e.skin == skin:
			rows = e.rows
	var own: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0]
	var n := Vector3(own[4 * v], own[4 * v + 1], own[4 * v + 2])
	var out := Vector3.ZERO
	for i in 8:
		var infl: Variant = arr[Mesh.ARRAY_CUSTOM1 if i < 4 else Mesh.ARRAY_CUSTOM2]
		var f: float = (infl as PackedFloat32Array)[4 * v + i % 4] if infl is PackedFloat32Array else 0.0
		if f <= 0.0:
			break
		var j := floori(f * 0.5)
		var o := ROW * j
		out += (rows[o] * n.x + rows[o + 1] * n.y + rows[o + 2] * n.z) * (f - 2.0 * j)
	return out
