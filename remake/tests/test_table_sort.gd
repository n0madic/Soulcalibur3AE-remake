extends SceneTree
## TableSort (remake/engine/table_sort.gd): the order of a model's section-2 triangles, the effects' ordering table's
## (docs/formats/model.md 2.2 "Section 2: the EE's triangles"), on made-up strands and on res://assets/fighter_0009.glb.

const OPS := {"hair": {"section": 2}, "tail": {"section": 2}, "fringe": {"section": 1}}

var failed := 0


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	_slots()
	_order()
	_points()
	_indices()
	_real()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


func _slots() -> void:
	check(TableSort.slot(4.0) == int(0.03 * 8168) and TableSort.slot(0.1) == 8168 and TableSort.slot(1e9) == 0, "slot = min(0.12 / w, 1) x 8168")
	check(TableSort.slot(-1.0) == 8168, "behind the eye: the nearest")


## A model of a skeleton with two bones and one mesh: a surface per [name, [[z, bone] per triangle]].
static func _model(surfaces: Array) -> Node3D:
	var root := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	root.add_child(skel)
	var skin := Skin.new()
	for b in 2:
		skel.add_bone("b%d" % b)
		skin.add_bind(b, Transform3D.IDENTITY)
	var mesh := ArrayMesh.new()
	for s: Array in surfaces:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		var pos := PackedVector3Array()
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		for t: Array in s[1]:
			for c in [Vector3(0, 0, t[0]), Vector3(1, 0, t[0]), Vector3(0, 1, t[0])]:
				pos.append(c)
				bones.append_array([t[1], 0, 0, 0])
				weights.append_array([1.0, 0.0, 0.0, 0.0])
		a[Mesh.ARRAY_VERTEX] = pos
		a[Mesh.ARRAY_BONES] = bones
		a[Mesh.ARRAY_WEIGHTS] = weights
		a[Mesh.ARRAY_INDEX] = PackedInt32Array(range(pos.size()))
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var m := StandardMaterial3D.new()
		m.resource_name = s[0]
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	var mi := MeshInstance3D.new()
	mi.name = "body"
	mi.mesh = mesh
	mi.skin = skin
	mi.skeleton = NodePath("..")
	skel.add_child(mi)
	return root


## Regression: a surface drew its triangles in the strips' order whatever the view.
func _order() -> void:
	var root := _model([["hair", [[0.0, 0], [0.5, 0], [0.5, 0], [-0.5, 0]]], ["tail", [[-2.0, 0], [-1.5, 0]]], ["fringe", [[0.0, 0], [1.0, 0]]]])
	get_root().add_child(root)
	DrawLayers.split(root)
	var ts := TableSort.bind(root, OPS)
	check(ts != null and ts.surfaces.size() == 2, "section 2's layers alone")
	var front := Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	var back := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -5))
	ts.step(front)
	check(ts.surfaces[0].order == PackedInt32Array([3, 0, 2, 1]), "the far triangles first, of one slot the last first (%s)" % ts.surfaces[0].order)
	var hair: MeshInstance3D = ts.surfaces[0].mi
	var tail: MeshInstance3D = ts.surfaces[1].mi
	check(tail.sorting_offset < hair.sorting_offset, "the farther surface first")
	ts.step(back)
	check(ts.surfaces[0].order == PackedInt32Array([2, 1, 0, 3]), "from behind the other way round (%s)" % ts.surfaces[0].order)
	check(tail.sorting_offset > hair.sorting_offset, "the surfaces too")
	# the pose counts: bone 1 carries its triangle in front of the others
	root.free()
	root = _model([["hair", [[0.0, 1], [0.5, 0]]]])
	get_root().add_child(root)
	DrawLayers.split(root)
	ts = TableSort.bind(root, OPS)
	ts.step(front)
	var rest: PackedInt32Array = ts.surfaces[0].order
	(root.get_node("Skeleton3D") as Skeleton3D).set_bone_pose_position(1, Vector3(0, 0, 1))
	ts.step(front)
	check(rest == PackedInt32Array([0, 1]) and ts.surfaces[0].order == PackedInt32Array([1, 0]), "the skinned triangles (%s, %s)" % [rest, ts.surfaces[0].order])
	root.free()
	root = _model([["fringe", [[0.0, 0], [1.0, 0]]]])
	DrawLayers.split(root)
	check(TableSort.bind(root, OPS) == null, "nothing to sort without a section-2 layer")
	check(TableSort.bind(root, {}, [{"material": "fringe", "section": 2}]) != null, "an env pass of section 2 too")
	root.free()


## The index buffer of an order: 16-bit indices, the highest one too, the length the buffer's own.
func _indices() -> void:
	var tris := PackedInt32Array([0, 1, 2, 0xffff, 40000, 3, 7, 8, 0x8000])
	var words := PackedInt64Array()
	for t in 3:
		words.append(tris[3 * t] | tris[3 * t + 1] << 16 | tris[3 * t + 2] << 32)
	var out := TableSort.indices(words, PackedInt32Array([2, 0, 1]))
	var read := range(9).map(func(i: int) -> int: return out.decode_u16(2 * i))
	check(out.size() == 18 and read == [7, 8, 0x8000, 0, 1, 2, 0xffff, 40000, 3], "the triangles' indices in their order (%s)" % [read])
	var root := _model([["hair", [[0.0, 0], [0.5, 0], [-0.5, 0]]]])
	DrawLayers.split(root)
	get_root().add_child(root)
	var e: Dictionary = TableSort.bind(root, OPS).surfaces[0]
	var all := TableSort.indices(e.words, PackedInt32Array([0, 1, 2]))
	check(range(9).all(func(i: int) -> bool: return all.decode_u16(2 * i) == e.tris[i]), "a surface's own words")
	root.free()


## Triangles given by their points (a stage's section-2 packets, StageAnim `_skin_mesh`): the key is the mean of the points' 1 / w.
func _points() -> void:
	var pos := PackedVector3Array()
	for z: Array in [[0.0, 0.0, 0.0], [0.5, 0.5, 0.5], [0.5, 0.5, 0.5], [-3.0, 2.0, 2.0], [-3.0, -3.0, -3.0]]:
		pos.append_array([Vector3(0, 0, z[0]), Vector3(1, 0, z[1]), Vector3(0, 1, z[2])])
	var tris := PackedInt32Array(range(pos.size()))
	var front := TableSort.order_points(pos, tris, Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	check(front == PackedInt32Array([4, 0, 2, 1, 3]), "far first, of one slot the last first, 1 / w and not w averaged (%s)" % front)
	var back := TableSort.order_points(pos, tris, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -5)))
	check(back == PackedInt32Array([2, 1, 0, 3, 4]), "from behind (%s)" % back)
	check(TableSort.order_points(pos, PackedInt32Array(), Transform3D.IDENTITY).is_empty(), "no triangles")


func _real() -> void:
	var path := "res://assets/fighter_0009.glb"
	if not ResourceLoader.exists(path):
		print("%s: skipped (no asset)" % path)
		return
	var node := (load(path) as PackedScene).instantiate()
	DrawLayers.split(node)
	var fr: Node = node if node.has_meta("extras") else node.find_child("fighter", true, false)
	var ex: Dictionary = fr.get_meta("extras")
	var ts := TableSort.bind(node, ex.sc3_light.materials, ex.get("sc3_env", []))
	check(ts != null and ts.surfaces.size() == 1, "0009: one section-2 surface")
	get_root().add_child(node)
	for z in [3.0, -3.0]:
		var cam := Transform3D(Basis(Vector3.UP, 0.0 if z > 0.0 else PI), Vector3(0, 1.3, z))
		ts.step(cam)
		var e: Dictionary = ts.surfaces[0]
		var n: int = e.tris.size() / 3
		var sorted: PackedInt32Array = e.order.duplicate()
		sorted.sort()
		check(n > 300 and sorted == PackedInt32Array(range(n)), "every triangle once (%d)" % n)
	node.free()
