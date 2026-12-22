class_name TableSort
extends Node
## The order of a model's section-2 draws (docs/formats/model.md 2.2 "Section 2: the EE's triangles"): the game skins those
## packets on the EE and links every triangle on its own into the effects' ordering table (FUN_0010b370 / FUN_0010db58, B03):
## slot = int(min(0.12 k, 1) x size), k the mean of its vertices' 1 / w, linked at the slot's head, so the far triangles draw first
## and of one slot the last.  Godot draws a surface's triangles in its index order, so before each frame every such surface gets
## its indices in the table's order for the view's camera, and the surfaces stack by the mean slot of their triangles.
## The key here is 1 / the w of a triangle's centroid (for 5 cm at 3 m a hundredth of a slot off), from the triangle's share per
## joint: one dot product each, about 0.02 ms a surface in a debug build (only the bones the surface hangs on, found once).
## Left out: the triangles of two surfaces do not interleave, among them or with the effects' sprites (against every triangle
## drawn on its own, 126 fighters in six views each: 35,858 pixels differed in the strips' order, about 500 do now, at ten
## of the fighters).
## Regression: they drew in the strips' order, so a lock's far side could lie over its near one.

const KEY_SCALE := 0.12
const SIZE := 0x1fea - 2                  # the table's (DAT_004e4d34, FUN_0010d5a0)
const ORDER_BITS := 16                    # a key: slot << ORDER_BITS | the place from the end

## [{mi: MeshInstance3D (a DrawLayers layer), skel, tris: PackedInt32Array, bones: PackedInt32Array and binds: Array[Transform3D]
## (the bones the surface hangs on and their bind poses), first: PackedInt32Array (a triangle's first part, one more at the end),
## joint: PackedInt32Array (into bones), part: PackedVector4Array (its share of the centroid in the joint's frame), words:
## PackedInt64Array (a triangle's three 16-bit indices), order, mean: the mean slot}], in the draw lists' order
var surfaces: Array = []
var offsets: Array = []                   # their sorting offsets, rising


## The section-2 layers under `root` (after DrawLayers.split) by the ops `ops` (extras.sc3_light.materials) and the env passes
## `env` (extras.sc3_env), sorted from now on; null without any.
static func bind(root: Node, ops: Dictionary, env: Array = []) -> TableSort:
	var out := TableSort.new()
	out.name = "table_sort"
	var names := {}
	for n: String in ops:
		names[n] = int(ops[n].get("section", 0)) == 2
	for e: Dictionary in env:
		names[e.material] = int(e.get("section", 0)) == 2
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var mat := mi.mesh.surface_get_material(0) if mi.has_meta(DrawLayers.META) else null      # a layer: one surface, a mesh of its own
		if mat and names.get(mat.resource_name, false):
			out._add(mi)
	if out.surfaces.is_empty():
		out.free()
		return null
	out.offsets = out.surfaces.map(func(e: Dictionary) -> float: return (e.mi as MeshInstance3D).sorting_offset)
	out.offsets.sort()
	root.add_child(out)
	return out


func _enter_tree() -> void:
	RenderingServer.frame_pre_draw.connect(sync)


func _exit_tree() -> void:
	RenderingServer.frame_pre_draw.disconnect(sync)


func sync() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		step(cam.global_transform)


func _add(mi: MeshInstance3D) -> void:
	var skel := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	var arr := mi.mesh.surface_get_arrays(0)
	var tris: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if skel == null or mi.skin == null or arr[Mesh.ARRAY_BONES] == null or tris.size() < 6:
		return
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / pos.size()
	var used := {}                                   # a bind of the skin -> its place in `on`
	var on := PackedInt32Array()
	var binds: Array[Transform3D] = []
	var first := PackedInt32Array([0])
	var joint := PackedInt32Array()
	var part := PackedVector4Array()
	for t in tris.size() / 3:
		var sums := {}                               # joint -> sum of w (p, 1) / 3
		for c in 3:
			var v := tris[3 * t + c]
			for k in per:
				var w := weights[per * v + k] / 3.0
				if w > 0.0:
					var b := bones[per * v + k]
					sums[b] = sums.get(b, Vector4.ZERO) + Vector4(pos[v].x, pos[v].y, pos[v].z, 1.0) * w
		for b: int in sums:
			if not used.has(b):
				used[b] = on.size()
				var bone := mi.skin.get_bind_bone(b)
				on.append(bone if bone >= 0 else skel.find_bone(mi.skin.get_bind_name(b)))
				binds.append(mi.skin.get_bind_pose(b))
			joint.append(used[b])
			part.append(sums[b])
		first.append(joint.size())
	assert(pos.size() <= 0xffff)                     # 16-bit indices
	var words := PackedInt64Array()
	for t in tris.size() / 3:
		words.append(tris[3 * t] | tris[3 * t + 1] << 16 | tris[3 * t + 2] << 32)
	surfaces.append({mi = mi, skel = skel, tris = tris, bones = on, binds = binds, first = first, joint = joint, part = part,
			words = words, order = PackedInt32Array(), mean = 0.0})


## The index buffer (16-bit) of the triangles `words` in the order `order`.
static func indices(words: PackedInt64Array, order: PackedInt32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(6 * order.size() + 2)                 # the last triangle's word reaches two bytes past it
	var at := 0
	for t in order:
		out.encode_s64(at, words[t])
		at += 6
	out.resize(6 * order.size())
	return out


## The game's slot of a view depth.
static func slot(w: float) -> int:
	return int(minf(KEY_SCALE / w, 1.0) * SIZE) if w > 0.0 else SIZE


## The surfaces and their triangles as the camera at `camera` sees them, after the frame's pose.
func step(camera: Transform3D) -> void:
	var stack := []
	for e: Dictionary in surfaces:
		if not (e.mi as MeshInstance3D).is_visible_in_tree():
			continue
		var order := order_of(e, camera)
		stack.append([e.mean, -stack.size(), e])
		if order == e.order:
			continue
		e.order = order
		RenderingServer.mesh_surface_update_index_region((e.mi as MeshInstance3D).mesh.get_rid(), 0, 0, indices(e.words, order))
	if surfaces.size() < 2:                          # nothing to stack
		return
	stack.sort()
	for k in stack.size():
		(stack[k][2].mi as MeshInstance3D).sorting_offset = offsets[k]


## The triangles of surface `e` in the order the table draws them; its `mean` with them.
static func order_of(e: Dictionary, camera: Transform3D) -> PackedInt32Array:
	var rows: PackedVector4Array = []                # a joint -> the view depth of its frame's points
	var skel: Skeleton3D = e.skel
	var bones: PackedInt32Array = e.bones
	var binds: Array[Transform3D] = e.binds
	var to_view := camera.affine_inverse() * skel.global_transform
	for k in bones.size():
		var m := to_view * skel.get_bone_global_pose(bones[k]) * binds[k]
		rows.append(-Vector4(m.basis.x.z, m.basis.y.z, m.basis.z.z, m.origin.z))
	var first: PackedInt32Array = e.first
	var joint: PackedInt32Array = e.joint
	var part: PackedVector4Array = e.part
	var n := first.size() - 1
	var keys := PackedInt64Array()
	keys.resize(n)
	var i := 0
	for t in n:
		var w := 0.0
		var end := first[t + 1]
		while i < end:
			w += rows[joint[i]].dot(part[i])
			i += 1
		keys[t] = (int(minf(KEY_SCALE / w, 1.0) * SIZE) if w > 0.0 else SIZE) << ORDER_BITS | (n - 1 - t)      # `slot`, inline
	keys.sort()
	var sum := 0
	for k in keys:
		sum += k >> ORDER_BITS
	e.mean = sum / float(n)
	return _drawn_order(keys)


## The order the table draws the triangles `tris` of the points `pos` in, seen from `camera` (a stage node's section-2 packets,
## which StageAnim skins itself: 0564's ropes): the key is the game's, the mean of the points' 1 / w.
static func order_points(pos: PackedVector3Array, tris: PackedInt32Array, camera: Transform3D) -> PackedInt32Array:
	var forward := -camera.basis.z
	var inverse := PackedFloat32Array()              # 1 / w of a point, INF behind the eye
	for p in pos:
		var w := forward.dot(p - camera.origin)
		inverse.append(1.0 / w if w > 0.0 else INF)
	var n := tris.size() / 3
	var keys := PackedInt64Array()
	keys.resize(n)
	for t in n:
		var sum := inverse[tris[3 * t]] + inverse[tris[3 * t + 1]] + inverse[tris[3 * t + 2]]
		keys[t] = slot(3.0 / sum) << ORDER_BITS | (n - 1 - t)
	keys.sort()
	return _drawn_order(keys)


## The triangles of the sorted keys (`ORDER_BITS`).
static func _drawn_order(keys: PackedInt64Array) -> PackedInt32Array:
	var n := keys.size()
	var out := PackedInt32Array()
	out.resize(n)
	for k in n:
		out[k] = n - 1 - (keys[k] & ((1 << ORDER_BITS) - 1))
	return out
