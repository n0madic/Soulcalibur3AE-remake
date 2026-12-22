extends SceneTree
## Tests of remake/engine/draw_layers.gd (the stacking of a model's blended layers, docs/formats/model.md 2.2 "Draw order"): a
## made-up mesh split into its opaque part and its layers (surface order, sorting offsets, overrides, skin), a second split doing
## nothing, and res://assets/fighter_0050.glb (Rock, save state 750) when it is there: his blended fur layers in the draw order
## of tools/sc3_gltf.py `layer_keys` (body_tex_2490, 2410, 2290, 2410_l1, 2410), the same on two loads, and no mesh left with
## the importer's shadow mesh of other surfaces (his mace's rigid part).
## The stage's nodes (BoutViewer.order_stage_nodes): made-up nodes far down the draw stream (node 661 of 663) split into their
## layers in surface order with StageGlow's passes between them, every sorting offset apart in Godot's float32, the skinned node
## whole, StageAnim's fade on the layers; and res://assets/stage_0270.glb when it is there: node 52's seven blended draws.
## Regression (2026-12-11): a stage node's blended surfaces were next surfaces of one instance, which Godot sorts in any order
## (by the instance's depth alone): 0270's sky planes took turns in front of its backdrop (the mountains' picture, its top
## faded by the vertex alpha, came and went with a hard edge as the camera moved).
##
##   godot --headless --path remake --script res://tests/test_draw_layers.gd

var failures := 0


func _init() -> void:
	_made_up()
	_weapon_layers()
	_rock()
	_stage_nodes()
	_stage_0270()
	_stage_skinned()
	_stage_skinned_all()
	_no_lod()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _material(name: String, transparency: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.transparency = transparency as BaseMaterial3D.Transparency
	return m


## A triangle list of `n` triangles at height y.
static func _arrays(n: int, y: float) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array()
	for i in n * 3:
		v.append(Vector3(i % 3, y, i / 3))
	a[Mesh.ARRAY_VERTEX] = v
	return a


func _made_up() -> void:
	var kinds := [["opaque_a", BaseMaterial3D.TRANSPARENCY_DISABLED], ["blend_a", BaseMaterial3D.TRANSPARENCY_ALPHA],
			["opaque_b", BaseMaterial3D.TRANSPARENCY_DISABLED], ["tex__add", BaseMaterial3D.TRANSPARENCY_ALPHA],
			["env_a", BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR], ["blend_a_run", BaseMaterial3D.TRANSPARENCY_ALPHA]]
	var mesh := ArrayMesh.new()
	for i in kinds.size():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(i + 1, float(i)))
		mesh.surface_set_material(i, _material(kinds[i][0], kinds[i][1]))
	mesh.shadow_mesh = mesh.duplicate()            # as the importer makes one for a rigid part (create_shadow_meshes)
	var root := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	root.add_child(skel)
	var mi := MeshInstance3D.new()
	mi.name = "body"
	mi.mesh = mesh
	mi.skin = Skin.new()
	mi.skeleton = NodePath("..")                     # as the glTF importer sets it
	mi.sorting_offset = 2.0
	skel.add_child(mi)
	var over := ShaderMaterial.new()
	mi.set_surface_override_material(1, over)        # a binder that ran first: its material follows the surface
	var kept := ShaderMaterial.new()
	mi.set_surface_override_material(2, kept)
	check(DrawLayers.split(root) == 4, "four layers: the blends, the GS blend and the alpha test")
	check(mi.mesh != mesh and mesh.get_surface_count() == kinds.size(), "the shared mesh stays whole, the node draws a copy")
	check(mi.mesh.get_surface_count() == 2, "the opaque surfaces stay")
	check((mi.mesh.surface_get_material(0) as Material).resource_name == "opaque_a"
			and (mi.mesh.surface_get_material(1) as Material).resource_name == "opaque_b", "in their order")
	check(mi.get_surface_override_material(0) == null and mi.get_surface_override_material(1) == kept,
			"the kept surfaces keep their overrides at their new indices")
	check(mi.mesh.surface_get_array_len(1) == 9, "opaque_b keeps its 3 triangles")
	check((mi.mesh as ArrayMesh).shadow_mesh == null, "no shadow mesh of the old surfaces (the depth pre-pass draws it by index)")
	check(not mi.sorting_use_aabb_center, "the mesh sorts by its origin")
	var layers := mi.get_children()
	check(layers.size() == 4, "four children")
	var names := ["blend_a", "tex__add", "env_a", "blend_a_run"]
	var counts := [6, 12, 15, 18]
	for k in mini(layers.size(), 4):
		var l := layers[k] as MeshInstance3D
		check(l != null and l.has_meta(DrawLayers.META), "layer %d is a marked MeshInstance3D" % k)
		if l == null:
			continue
		check(l.name == "body_layer_%d" % k, "layer %d's name" % k)
		check((l.mesh.surface_get_material(0) as Material).resource_name == names[k], "layer %d draws %s" % [k, names[k]])
		check(l.mesh.surface_get_array_len(0) == counts[k], "layer %d keeps its vertices" % k)
		check(is_equal_approx(l.sorting_offset, 2.0 + (k + 1) * DrawLayers.STEP), "layer %d's sorting offset" % k)
		check(not l.sorting_use_aabb_center, "layer %d sorts by its origin (the mesh node's)" % k)
		check(l.skin == mi.skin and l.skeleton == NodePath("../.."), "layer %d skinned on the mesh's skeleton" % k)
	check((layers[0] as MeshInstance3D).get_surface_override_material(0) == over, "the moved surface keeps its override")
	check(DrawLayers.split(root) == 0, "a second split leaves everything as it is")
	root.free()


## A mesh node of one opaque and one blended surface named `name` under `parent`, marked a weapon part when `weapon`.
func _part(parent: Node, name: String, weapon: bool) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for i in 2:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(1, float(i)))
	mesh.surface_set_material(0, _material(name + "_opaque", BaseMaterial3D.TRANSPARENCY_DISABLED))
	mesh.surface_set_material(1, _material(name + "_blend", BaseMaterial3D.TRANSPARENCY_ALPHA))
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	if weapon:
		mi.set_meta(WeaponAttach.PART, true)
	parent.add_child(mi)
	return mi


## Regression (2026-11-28): a layer is a new node that carried only its own mark, so FighterLight.point_of took a weapon's
## blended layers for the body's (210 of the 225 weapon glbs have one): the body's late priority, stencil place and half-vector
## point; and the select's draw switches showed them with the body and hid them with the weapon alone.
func _weapon_layers() -> void:
	var root := Node3D.new()
	var skel := Skeleton3D.new()
	root.add_child(skel)
	var body := _part(skel, "body", false)
	var skinned := _part(skel, "weapon", true)                   # a skinned weapon part: on the skeleton
	var bone := BoneAttachment3D.new()
	skel.add_child(bone)
	var rigid := _part(bone, "rigid", true)                      # a rigid one: at its bone
	check(DrawLayers.split(root) == 3, "one layer each")
	var want := {body: FighterLight.AT_BODY, skinned: FighterLight.AT_WEAPON, rigid: FighterLight.AT_NODE}
	for mi: MeshInstance3D in want:
		var layer := mi.get_child(0) as MeshInstance3D
		check(layer != null and DrawLayers.source_of(layer) == mi and DrawLayers.source_of(mi) == mi, "%s: its layer's source" % mi.name)
		if layer:
			check(FighterLight.point_of(layer) == want[mi], "%s: the layer's point is its mesh's (%d)" % [mi.name, FighterLight.point_of(layer)])
	var ops := {}
	for n in ["body_blend", "weapon_blend", "rigid_blend"]:
		ops[n] = {"section": 1}
	var light := FighterLight.new()
	light.bind(root, ops, 1)
	for mi: MeshInstance3D in [body, skinned]:
		var sm := (mi.get_child(0) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
		var p := FighterLight.priority(1, mi == body, 1)
		check(sm != null and sm.render_priority == p, "%s's layer: the late priority of the %s (%d)" % [mi.name, "body" if mi == body else "weapon", p])
	SelectView3D._set_draw(root, 1.0, false, true)
	check(not body.visible and not (body.get_child(0) as Node3D).visible, "body off: its layer too")
	check(skinned.visible and (skinned.get_child(0) as Node3D).visible and (rigid.get_child(0) as Node3D).visible,
			"the weapon alone: its layers with it")
	root.free()


func _rock() -> void:
	var path := "res://assets/fighter_0050.glb"
	if not ResourceLoader.exists(path):
		print("SKIP: no %s" % path)
		return
	var want := ["body_tex_2490", "body_tex_2410", "body_tex_2290", "body_tex_2410_l1", "body_tex_2410"]
	var orders := []
	for load_ in 2:
		var node := (load(path) as PackedScene).instantiate()
		WeaponAttach.attach_default(node, path)
		DrawLayers.split(node)
		for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			var sm := (mi.mesh as ArrayMesh).shadow_mesh
			check(sm == null or sm.get_surface_count() == mi.mesh.get_surface_count(),
					"%s: a shadow mesh of its own surfaces or none (the mace's stage cut, state 750)" % mi.name)
		var blended := []
		var offsets := {}                                  # mesh node -> its layers' offsets
		for l: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not l.has_meta(DrawLayers.META):
				continue
			var mat := l.mesh.surface_get_material(0) as BaseMaterial3D
			check(DrawLayers.layered(mat), "%s is a layer" % mat.resource_name)
			(offsets.get_or_add(l.get_parent(), []) as Array).append(l.sorting_offset)
			if FighterLight.kind_of(mat) == FighterLight.BLEND:
				blended.append(mat.resource_name)
		for o: Array in offsets.values():
			for k in range(1, o.size()):
				check(o[k] > o[k - 1], "a mesh's layers' offsets grow in surface order")
		check(blended.slice(-want.size()) == want, "Rock's last blended layers in draw order: %s" % [blended])
		orders.append(blended)
		node.free()
	check(orders[0] == orders[1], "the same order on two loads")


## A stage node `name` under `root`: one surface per material of `kinds` ([name, transparency]).
func _stage_node(root: Node, name: String, kinds: Array) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for i in kinds.size():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(1, float(i)))
		mesh.surface_set_material(i, _material(kinds[i][0], kinds[i][1]))
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	root.add_child(mi)
	return mi


func _stage_nodes() -> void:
	var o := BaseMaterial3D.TRANSPARENCY_DISABLED
	var b := BaseMaterial3D.TRANSPARENCY_ALPHA
	var root := Node3D.new()
	var near := _stage_node(root, "node_0001", [["near_blend", b]])
	var far := _stage_node(root, "node_0661", [["sky_a", b], ["rock", o], ["sky_b__add", b], ["moss", o], ["mist", b]])
	var next := _stage_node(root, "node_0662", [["next_blend", b]])
	var skinned := _stage_node(root, "node_0663", [["skin_a", b], ["skin_rock", o], ["skin_b", b]])
	var nodes := []
	for i in 664:
		nodes.append({"name": "node_%04d" % i})
	nodes[663]["skin"] = _skin_extras(3)
	BoutViewer.order_stage_nodes(root, {"nodes": nodes})
	var unit := DrawLayers.stage_unit(661.0 * BoutViewer.DRAW_ORDER_STEP, BoutViewer.DRAW_ORDER_STEP)
	check(far.get_meta(DrawLayers.STEP_META, 0.0) == unit and unit > 32.0 and not far.sorting_use_aabb_center,
			"node 661: its slot (64 ulps of 6.62e6, %.1f m), sorted by its origin" % unit)
	var layers := far.get_children()
	check(far.mesh.get_surface_count() == 2 and layers.size() == 3, "the two opaque draws stay, the three blended ones split")
	var anim := StageAnim.new({"nodes": [{"name": "node_0661", "world": 0, "weight": 0x40, "rest": [1, 0, 0, 0, 0, 1, 0, 0,
			0, 0, 1, 0, 0, 0, 0, 1]}]})
	anim.bind(root)                                        # as the viewer: after order_stage_nodes, before StageGlow.mark
	var n: Dictionary = anim.nodes[0]
	check(n.blended and n.layers == layers, "StageAnim: the node blended by its layers, which it holds")
	anim.weights[0x40] = 0.25
	anim.apply()
	check(far.transparency == 0.75 and layers.all(func(l: Node) -> bool: return (l as GeometryInstance3D).transparency == 0.75),
			"the node's weight fades its layers too")
	anim.rest()
	check(layers.all(func(l: Node) -> bool: return (l as GeometryInstance3D).transparency == 0.0), "and rest() shows them whole")
	var names := ["sky_a", "sky_b__add", "mist"]
	var keys := [near.sorting_offset, far.sorting_offset]   # the sort offsets in drawing order, as Godot holds them (float32)
	var g := StageGlow.from_filters([{"type": 1, "cfg": [128, 250, 72, 2], "params": [0.0, 0.0, 1.0]}])
	var pair: Array[ShaderMaterial] = [ShaderMaterial.new(), ShaderMaterial.new()]
	g._instance(far, 1, pair)                              # the passes of the node's last own surface: slots 3 and 4
	for c: MeshInstance3D in far.get_children().filter(func(c: Node) -> bool: return c.has_meta(StageGlow.PASS_META)):
		keys.append(c.sorting_offset)
	for k in mini(layers.size(), names.size()):
		var l := layers[k] as MeshInstance3D
		check((l.mesh.surface_get_material(0) as Material).resource_name == names[k] and l.get_meta(DrawLayers.STEP_META, 0.0) == unit
				and not l.sorting_use_aabb_center, "layer %d: %s, the node's slot, sorted by its origin" % [k, names[k]])
		check(absf(l.sorting_offset - far.sorting_offset - (5.0 + 3.0 * k) * unit) <= 0.5,      # an ulp of 6.62e6
				"layer %d after the own surfaces' four pass slots, three slots a layer" % k)
		keys.append(l.sorting_offset)
		g._instance(l, 0, pair)
		for c: MeshInstance3D in l.get_children().filter(func(c: Node) -> bool: return c.has_meta(StageGlow.PASS_META)):
			keys.append(c.sorting_offset)
	keys.append(next.sorting_offset)
	check(keys.size() == 14, "every instance in the list: two nodes, the passes, the layers and theirs, the next node (%d)" % keys.size())
	for k in range(1, keys.size()):
		check(keys[k] > keys[k - 1], "sort offset %d past offset %d in float32 (%.3f, %.3f)" % [k, k - 1, keys[k], keys[k - 1]])
	check(near.mesh.get_surface_count() == 0 and near.get_child_count() == 1, "a node of one blended draw: one layer")
	# a section-2 node's layers sort with the effects, by the depth of what they draw (formats/model.md 2.2 "Section 2")
	var ropes := _stage_node(root, "node_0664", [["rope", b]])
	nodes.append({"name": "node_0664", "section": 2})
	BoutViewer.order_stage_nodes(root, {"nodes": nodes})
	var rope := ropes.get_child(0) as MeshInstance3D
	check(rope.get_meta(DrawLayers.SECTION_META) == 2 and rope.sorting_offset == 0.0 and rope.sorting_use_aabb_center,
			"section 2: sorted by its own depth (%f)" % rope.sorting_offset)
	_skinned_layers(root, skinned)
	root.free()
	g.sync()


## Regression (2026-12-11): a skinned stage node stayed one instance, StageAnim rebuilding all its surfaces in one mesh, so its
## blended draws stacked in any order (0550's node 62, 0640's node 240).  It splits like the others, and StageAnim skins each
## instance's own surfaces: the node its opaque one, each layer the one it took (DrawLayers.SURFACE_META), every frame, and
## rest() puts the imported meshes back.
func _skinned_layers(root: Node, skinned: MeshInstance3D) -> void:
	var layers := skinned.get_children()
	var unit: float = skinned.get_meta(DrawLayers.STEP_META, 0.0)
	check(skinned.mesh.get_surface_count() == 1 and layers.size() == 2 and skinned.has_meta(DrawLayers.STEP_META),
			"the skinned node splits: its opaque draw stays, its two blended ones are layers")
	check(layers.map(func(l: Node) -> int: return int(l.get_meta(DrawLayers.SURFACE_META, -1))) == [0, 2],
			"each layer holds the index of the surface it took")
	if layers.size() != 2:
		return
	var file_meshes := [skinned.mesh] + layers.map(func(l: Node) -> Mesh: return (l as MeshInstance3D).mesh)
	var sa := StageAnim.new({"nodes": [{"name": "node_0663", "world": 0, "weight": 0x44, "rest": [1, 0, 0, 0, 0, 1, 0, 0,
			0, 0, 1, 0, 0, 0, 0, 1], "skin": _skin_extras(3)}]})
	sa.bind(root)
	var sk = sa.nodes[0].skin
	check(sk != null and (sk.parts as Array).size() == 3, "StageAnim binds the skin over the node and its two layers")
	if sk == null:
		return
	sa.apply()
	# skinned surface s lies at y = 10 + s (_skin_extras), its material the imported one of its instance
	for want: Array in [[skinned, 1, "skin_rock"], [layers[0], 0, "skin_a"], [layers[1], 2, "skin_b"]]:
		var mi := want[0] as MeshInstance3D
		var m := mi.mesh
		check(m.has_meta(StageAnim.SKINNED_MESH) and m.get_surface_count() == 1
				and (m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array)[0].y == 10.0 + want[1]
				and (m.surface_get_material(0) as Material).resource_name == want[2],
				"%s draws skinned surface %d (%s) on its rebuilt vertices" % [mi.name, want[1], want[2]])
	check(absf(layers[1].sorting_offset - skinned.sorting_offset - 6.0 * unit) <= 1.0 and unit > 32.0,
			"the layers keep their slots: the second one three slots after the first, past the own surface's two")
	sa.rest()
	check([skinned.mesh] + layers.map(func(l: Node) -> Mesh: return (l as MeshInstance3D).mesh) == file_meshes,
			"rest() puts back every instance's imported mesh")


## A skinned node's extras (tools/sc3_gltf.py skin_extras) of `n` surfaces: one triangle each, every vertex on palette slot 0
## with weight 1, surface s at y = 10 + s.
static func _skin_extras(n: int) -> Dictionary:
	var b64f := func(a: Array) -> String: return Marshalls.raw_to_base64(PackedFloat32Array(a).to_byte_array())
	var surfaces := []
	for s in n:
		var infl := []
		for v in 3:
			infl.append_array([1.0, float(v % 3), 10.0 + s, float(v) / 2.0])
		surfaces.append({"counts": Marshalls.raw_to_base64(PackedByteArray([1, 1, 1])),
			"slots": Marshalls.raw_to_base64(PackedByteArray([0, 0, 0])), "infl": b64f.call(infl), "uv": b64f.call([0, 0, 1, 0, 0, 1]),
			"col": b64f.call([1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]), "uv2": b64f.call([0, 0, 0, 0, 0, 0]),
			"tris": Marshalls.raw_to_base64(PackedInt32Array([0, 1, 2]).to_byte_array())})
	return {"array": 0, "palette": [0], "surfaces": surfaces}


## Regression (2026-12-11): the importer's automatic mesh LOD drew the stage's and the fighters' meshes simplified with their
## distance, but for the layers DrawLayers splits (copied without LODs), so a node's opaque draws could be simplified and its
## blended ones not; the game draws every model whole.  Every view that draws the game has automatic LOD off.
func _no_lod() -> void:
	check(ProjectSettings.get_setting("rendering/mesh_lod/lod_change/threshold_pixels") == 0.0
			and get_root().mesh_lod_threshold == 0.0, "the root viewport draws no mesh LOD")
	var title := TitleView.new("res://none.glb")
	check(title.viewport.mesh_lod_threshold == 0.0, "the title's view draws no mesh LOD (the select's: test_select_preview.gd)")
	title.free()


## The skinned nodes with blended layers on the DVD's stages: 0550's node 62 (three blends) and 0640's node 240 (a blend and an
## add) split into their draws' order, and StageAnim skins each layer at the file pose over its imported surface's points.
func _stage_skinned() -> void:
	for want: Array in [["0550", "node_0062", ["stage_tex_54", "stage_tex_55", "stage_tex_56"]],
			["0640", "node_0240", ["stage_tex_113", "stage_tex_114_env35__add"]]]:
		var path := "res://assets/stage_%s.glb" % want[0]
		if not ResourceLoader.exists(path):
			print("SKIP: no %s" % path)
			continue
		var node := (load(path) as PackedScene).instantiate()
		BoutViewer.apply_gs_blend(node)
		var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
		var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_anim", {})
		BoutViewer.order_stage_nodes(root, ex)
		var mi := root.find_child(want[1], false, false) as MeshInstance3D
		var layers := mi.get_children()
		check(layers.map(func(l: Node) -> String: return (l as MeshInstance3D).mesh.surface_get_material(0).resource_name) == want[2],
				"%s %s: its blended draws are layers in their order" % [want[0], want[1]])
		var file_pose: Dictionary = ex.duplicate()
		file_pose.erase("launchers")
		var sa := StageAnim.new(file_pose)
		sa.bind(root)
		var i := -1
		for k in sa.nodes.size():
			if sa.nodes[k].name == want[1]:
				i = k
		check(i >= 0 and sa.nodes[i].skin != null and (sa.nodes[i].skin.parts as Array).size() == 1 + layers.size(),
				"%s %s: skinned over the node and its %d layers" % [want[0], want[1], layers.size()])
		if i >= 0 and sa.nodes[i].skin != null:
			var imported := layers.map(func(l: Node) -> AABB: return (l as MeshInstance3D).mesh.get_aabb())
			sa._skin_mesh(i)
			var off := 0.0
			for k in layers.size():
				var m := (layers[k] as MeshInstance3D).mesh
				off = maxf(off, m.get_aabb().position.distance_to(imported[k].position) + m.get_aabb().end.distance_to(imported[k].end))
				check(m.has_meta(StageAnim.SKINNED_MESH), "%s %s layer %d: its rebuilt mesh" % [want[0], want[1], k])
			check(off < 1e-3, "%s %s: the layers' skinned vertices cover their imported surfaces (%f m)" % [want[0], want[1], off])
			sa.rest()
		node.free()


## Every skinned node of the stages in res://assets: StageAnim binds its skin over the node and its layers (a part whose
## surfaces do not match drops the skin and leaves the node at rest, `_bind_skin`), at the file's pose each part's rebuilt mesh
## covers the imported one, and every part keeps its instance's overrides (the lit materials) through a second rebuild.
func _stage_skinned_all() -> void:
	var stages := 0
	var skinned := 0
	var split := 0
	var unbound := []
	var off := []
	var worn := ShaderMaterial.new()
	var several := 0
	var bare := []
	var files := DirAccess.get_files_at("res://assets") if DirAccess.dir_exists_absolute("res://assets") else PackedStringArray()
	for f in files:
		if not (f.begins_with("stage_") and f.ends_with(".glb")):
			continue
		var node := (load("res://assets/" + f) as PackedScene).instantiate()
		BoutViewer.apply_gs_blend(node)
		var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
		var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_anim", {})
		var nodes: Array = ex.get("nodes", [])
		if not nodes.any(func(n: Dictionary) -> bool: return n.has("skin")):
			node.free()
			continue
		stages += 1
		BoutViewer.order_stage_nodes(root, ex)
		var imported := {}
		for n: Dictionary in nodes:
			var mi := root.find_child(n.name, false, false) as MeshInstance3D
			if n.has("skin") and mi:
				imported[n.name] = [mi.mesh.get_aabb() if mi.mesh.get_surface_count() > 0 else AABB()] + \
						mi.get_children().map(func(l: Node) -> AABB: return (l as MeshInstance3D).mesh.get_aabb())
		var file_pose: Dictionary = ex.duplicate()
		file_pose.erase("launchers")
		var sa := StageAnim.new(file_pose)
		sa.bind(root)
		for i in sa.nodes.size():
			if not imported.has(sa.nodes[i].name):
				continue
			skinned += 1
			var sk: Variant = sa.nodes[i].skin
			var boxes: Array = imported[sa.nodes[i].name]
			if sk == null or (sk.parts as Array).size() != boxes.size():
				unbound.append("%s %s" % [f, sa.nodes[i].name])
				continue
			if boxes.size() > 1:
				split += 1
			for p: Dictionary in sk.parts:
				for s in (p.mi as MeshInstance3D).get_surface_override_material_count():
					(p.mi as MeshInstance3D).set_surface_override_material(s, worn)
			sa._skin_mesh(i)
			sa._skin_mesh(i)
			for k in boxes.size():
				var pi := (sk.parts as Array)[k].mi as MeshInstance3D
				var m := pi.mesh
				if m.get_surface_count() == 0:
					continue
				several += m.get_surface_count() - 1
				for s in m.get_surface_count():
					if pi.get_surface_override_material(s) != worn:
						bare.append("%s %s part %d surface %d" % [f, sa.nodes[i].name, k, s])
				var d := m.get_aabb().position.distance_to(boxes[k].position) + m.get_aabb().end.distance_to(boxes[k].end)
				if d > 1e-3:
					off.append("%s %s part %d: %.4f m" % [f, sa.nodes[i].name, k, d])
		sa.rest()
		node.free()
	if stages == 0:
		print("SKIP: no stage with skinned nodes in res://assets (make import)")
		return
	print("skinned stage nodes: %d on %d stages, %d of them split" % [skinned, stages, split])
	check(unbound.is_empty(), "every skinned node binds over its node and layers: %s" % [unbound])
	check(off.is_empty(), "every skinned part covers its imported surfaces at the file's pose: %s" % [off.slice(0, 12)])
	check(bare.is_empty(), "every skinned part keeps its overrides, %d surfaces past the first: %d lost, %s" % [several, bare.size(),
			bare.slice(0, 40)])


## stage_0270.glb's node 52: the sky planes (01, 02, 00), the backdrop (07), the mist and clouds in their draw order.
func _stage_0270() -> void:
	var path := "res://assets/stage_0270.glb"
	if not ResourceLoader.exists(path):
		print("SKIP: no %s" % path)
		return
	var node := (load(path) as PackedScene).instantiate()
	BoutViewer.apply_gs_blend(node)
	var root: Node = node if node.name == "stage" else node.find_child("stage", true, false)
	BoutViewer.order_stage_nodes(root, root.get_meta("extras", {}).get("sc3_stage_anim", {}))
	var sky := root.find_child("node_0052", false, false) as MeshInstance3D
	var got := []
	var offs := []
	for l: MeshInstance3D in sky.get_children():
		got.append(l.mesh.surface_get_material(0).resource_name)
		offs.append(l.sorting_offset)
	check(got == ["stage_tex_01", "stage_tex_02", "stage_tex_00", "stage_tex_07", "stage_tex_08", "stage_tex_03_uv3",
			"stage_tex_09_uv4"], "0270 node 52: the sky planes, then the backdrop, the mist and the clouds: %s" % [got])
	for k in range(1, offs.size()):
		check(offs[k] > offs[k - 1], "0270 node 52: layer %d sorts after layer %d" % [k, k - 1])
	var after := root.find_child("node_0053", false, false) as GeometryInstance3D
	check(not offs.is_empty() and offs[-1] < after.sorting_offset, "0270 node 52's layers before node 53")
	node.free()
