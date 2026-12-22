class_name NodeNormals
extends RefCounted
## The normals of a rigid stage node as the game turns them (docs/formats/stage-geometry.md 3.2): n x Rn, Rn the rows of the
## node's current matrix, each normalised (FUN_001023a8; the lighting matrix of the transform tuple 7, the env matrix of 9 / 0xe).
## That is neither the inverse transpose nor normalised again: a sheared node's normals lean and change their length.
## The glb bakes a node's vertices at its rest matrix and StageAnim moves it by rest^-1 x world, which holds the node's rows no
## more, so the vertices of the nodes that turn carry the rest matrix as custom channels (tools/sc3_gltf.py `rest_channels`:
## CUSTOM0 .. CUSTOM2, a row each, w = that component of the translation) and their NORMAL is the packet's own.  The others' NORMAL
## is already turned by the rows at rest; their channels read as zeros, and the instance's rotation carries it on.
## Regression: the instance's matrix turned the baked normals, so the title's shards, whose rest matrices are sheared, had the
## highlights of other facets than the game's, and the highlight of program 2 took the instance's origin for the node's.

const TOKEN := "//NODE_NORMAL_GLSL"
const GLSL := """
uniform bool rest_on = false;             // the custom channels hold the node's rest matrix (`give`; the stage's lit draws' always)

vec3 node_unit(vec3 v) {
	float l = length(v);
	return l > 0.0 ? v / l : vec3(0.0);
}

bool node_rest(vec3 a, vec3 b, vec3 c) {
	return a != vec3(0.0) || b != vec3(0.0) || c != vec3(0.0);
}

// Rn as columns: `node_rows(..) * n` is n x Rn, `v * node_rows(..)` a world vector in the node's frame.
mat3 node_rows(vec3 a, vec3 b, vec3 c, mat4 model) {
	mat3 m = mat3(model);
	if (!node_rest(a, b, c)) {
		return mat3(node_unit(m[0]), node_unit(m[1]), node_unit(m[2]));
	}
	return mat3(node_unit(m * a), node_unit(m * b), node_unit(m * c));
}

// node_rows where the channels may hold something else.
mat3 own_rows(vec3 a, vec3 b, vec3 c, mat4 model) {
	return rest_on ? node_rows(a, b, c, model) : node_rows(vec3(0.0), vec3(0.0), vec3(0.0), model);
}

// The node's origin in the world.
vec3 node_origin(vec4 a, vec4 b, vec4 c, mat4 model) {
	return (model * vec4(node_rest(a.xyz, b.xyz, c.xyz) ? vec3(a.w, b.w, c.w) : vec3(0.0), 1.0)).xyz;
}
"""


## Tell the env material `sm` that draws surface `s` of `mi` that its custom channels hold a stage node's rest matrix: the same
## channels hold a skin's influences (SkinNormals) or a billboard's position (FighterLight) on the models.
static func give(mi: MeshInstance3D, s: int, sm: ShaderMaterial) -> void:
	if carries(mi, s):
		sm.set_shader_parameter("rest_on", true)


## True for a surface with the rest matrix's channels.
static func carries(mi: MeshInstance3D, s: int) -> bool:
	var mesh := mi.mesh as ArrayMesh
	return mesh != null and mi.skin == null and mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_CUSTOM2 != 0


## The shader's sum on the CPU (tests): the normal of vertex `v` of the surface arrays `arr`, of length `len`, on an instance at `model`.
static func normal_of(arr: Array, v: int, len: float, model: Transform3D) -> Vector3:
	var n: Vector3 = (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array)[v] * len
	var rows := [model.basis.x, model.basis.y, model.basis.z]
	if arr[Mesh.ARRAY_CUSTOM2] is PackedFloat32Array:
		for i in 3:
			var c: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0 + i]
			rows[i] = model.basis * Vector3(c[4 * v], c[4 * v + 1], c[4 * v + 2])
	return (rows[0] as Vector3).normalized() * n.x + (rows[1] as Vector3).normalized() * n.y + (rows[2] as Vector3).normalized() * n.z
