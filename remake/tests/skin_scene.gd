class_name SkinScene
extends RefCounted
## A skinned quad in the plane z = 0 for test_skin_normals.gd and render_skin_normals.gd: two joints (bones 1 and 2 under bone 0;
## the skin's binds in the other order than the bones), the bind normal +Z, every vertex half on each joint, with the exporter's
## channels (tools/sc3_gltf.py `skin_channels`) or without.

const NAME := "body_tex_0"


static func quad(channels := true, material := NAME) -> Node3D:
	var root := Node3D.new()
	var sk := Skeleton3D.new()
	sk.name = "Skeleton3D"
	root.add_child(sk)
	for b in ["root", "a", "b"]:
		sk.add_bone(b)
	for i in [1, 2]:
		sk.set_bone_parent(i, 0)
	sk.reset_bone_poses()
	var skin := Skin.new()
	skin.add_named_bind("b", Transform3D.IDENTITY)
	skin.add_named_bind("a", Transform3D.IDENTITY)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, -1, 0), Vector3(-1, 1, 0), Vector3(1, 1, 0), Vector3(1, -1, 0)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var joints := PackedInt32Array()
	var weights := PackedFloat32Array()
	var own := PackedFloat32Array()
	var infl := PackedFloat32Array()
	for v in 4:
		joints.append_array([1, 0, 0, 0])            # "a", "b"
		weights.append_array([0.5, 0.5, 0.0, 0.0])
		own.append_array([0.0, 0.0, 1.0, 1.0])
		infl.append_array([2.5, 0.5, 0.0, 0.0])
	a[Mesh.ARRAY_BONES] = joints
	a[Mesh.ARRAY_WEIGHTS] = weights
	var flags := 0
	if channels:
		a[Mesh.ARRAY_CUSTOM0] = own
		a[Mesh.ARRAY_CUSTOM1] = infl
		flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT \
				| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
	var m := StandardMaterial3D.new()
	m.resource_name = material
	mesh.surface_set_material(0, m)
	var mi := MeshInstance3D.new()
	mi.name = "mesh"
	mi.mesh = mesh
	mi.skin = skin
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	return root


## The pose: joint a turned by +`half` and b by -`half` radians about x, both scaled by `scale`.  The game's normal is then
## scale x cos(half) x +Z.
static func pose(root: Node3D, half: float, scale := 1.0) -> void:
	var sk := root.get_node("Skeleton3D") as Skeleton3D
	for k in 2:
		sk.set_bone_pose_rotation(1 + k, Quaternion(Vector3.RIGHT, half if k == 0 else -half))
		sk.set_bone_pose_scale(1 + k, Vector3.ONE * scale)
