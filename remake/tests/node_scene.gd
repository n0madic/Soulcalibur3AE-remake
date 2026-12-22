class_name NodeScene
extends RefCounted
## A quad in the plane z = 0 as a glb's stage draw node for test_node_normals.gd and render_node_normals.gd: its normal N of the
## packet, its node's rest matrix `rest` in the exporter's channels (tools/sc3_gltf.py `rest_channels`) or without.

const N := Vector3(0.6, 0, 0.8)
const STATE := {"program": 1, "mode": 4, "flags": 0x83, "ambient": [0.0, 0.0, 0.0, 1.0], "diffuse": [1.0, 1.0, 1.0, 1.0], "spec": null}


## A node matrix of the title's kind: rows of different lengths, the third leaning over the first.
static func sheared() -> Transform3D:
	return Transform3D(Vector3(2, 0, 0), Vector3(0, 0.5, 0), Vector3(0.9, 0, 1.2), Vector3(0.1, 0.2, -0.3))


## n x Rn, Rn the rows of the matrix `m` normalised (FUN_001023a8).
static func turned(n: Vector3, m: Transform3D) -> Vector3:
	return m.basis.x.normalized() * n.x + m.basis.y.normalized() * n.y + m.basis.z.normalized() * n.z


static func quad(rest: Variant, material: Material, uv2 := Vector2(1, 0)) -> MeshInstance3D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-4, -4, 0), Vector3(-4, 4, 0), Vector3(4, 4, 0), Vector3(4, -4, 0)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([N, N, N, N])
	a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	a[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([uv2, uv2, uv2, uv2])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var flags := 0
	if rest is Transform3D:
		for i in 3:
			var c := PackedFloat32Array()
			for v in 4:
				c.append_array([rest.basis[i].x, rest.basis[i].y, rest.basis[i].z, rest.origin[i]])
			a[Mesh.ARRAY_CUSTOM0 + i] = c
			flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + i * Mesh.ARRAY_FORMAT_CUSTOM_BITS)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
	mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


## Channel 0's block with one light of the direction `d` and the colour `c` over the ambient `amb`.
static func block(d: Vector3, c: float, amb: float) -> Dictionary:
	return {ambient = Color(amb, amb, amb), cols = [Color.BLACK, Color(c, c, c), Color.BLACK, Color.BLACK, Color.BLACK],
			dirs = [Vector3.UP, d, Vector3.UP, Vector3.UP, Vector3.UP]}
