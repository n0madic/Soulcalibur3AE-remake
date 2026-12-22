extends SceneTree
## NodeNormals: a rigid stage node's normals as the game turns them (docs/formats/stage-geometry.md 3.2).  render_node_normals.gd
## draws them.
##   Godot --headless --path remake --script res://tests/test_node_normals.gd

const TOL := 1.0e-4
const TITLE := "res://assets/stage_0778.glb"

var fails := 0


func _init() -> void:
	_normals()
	_materials()
	_title()
	print("OK" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", what)


## The runtime's instance matrix rest^-1 x world over the baked vertices: the normal is n x the unit rows of the world.
func _normals() -> void:
	var rest := NodeScene.sheared()
	var arr := _arrays(rest)
	for turn in [0.0, 0.7, 2.5]:
		var world := Transform3D(Basis(Vector3(1, 2, 3).normalized(), turn), Vector3(5, 0, 1)) * rest
		var want := NodeScene.turned(NodeScene.N, world)
		var got := NodeNormals.normal_of(arr, 1, 1.0, world * rest.affine_inverse())
		check(got.distance_to(want) < TOL, "turned by %.1f: %s, not %s" % [turn, got, want])
	check(absf(NodeScene.turned(NodeScene.N, rest).length() - 1.0) > 0.2, "the sheared rows change the normal's length")
	# regression: the baked inverse transpose, turned by the instance's matrix, leant the other way
	var old := (rest.basis.inverse().transposed() * NodeScene.N).normalized()
	check(old.distance_to(NodeScene.turned(NodeScene.N, rest)) > 0.5, "which the inverse transpose does not give")
	arr = _arrays(null)
	check(NodeNormals.normal_of(arr, 0, 1.1, Transform3D(Basis.from_scale(Vector3(2, 3, 4)))).distance_to(NodeScene.N * 1.1) < TOL,
			"without the channels: the glb's own normal, the instance's scale left out")


func _arrays(rest: Variant) -> Array:
	var part := NodeScene.quad(rest, StandardMaterial3D.new())
	var arr := part.mesh.surface_get_arrays(0)
	part.free()
	return arr


func _materials() -> void:
	var sh := StageShade.new({"states": [NodeScene.STATE]})
	var code := sh.shader_for(StandardMaterial3D.new()).code
	check(code.contains("mat3 node_rows(") and code.contains("vec3 n = rows * own;") and not code.contains(NodeNormals.TOKEN),
			"the lit shader turns the packet's normal by the node's unit rows")
	for channels in [true, false]:
		var root := Node3D.new()
		var mat := StandardMaterial3D.new()
		mat.resource_name = "stage_tex_00_env0"
		root.add_child(NodeScene.quad(NodeScene.sheared() if channels else null, mat))
		var t := StageTex.new({"env": [{"material": mat.resource_name, "base": null, "dest_alpha": false, "scale": [1.0, 1.0], "add": false}]})
		t.bind(root)
		var sm := (root.get_child(0) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
		check(sm != null and (sm.get_shader_parameter("rest_on") == true) == channels, "an env pass reads the channels when they are a rest matrix")
		root.free()


## The title's shards: every env pass of a turning node carries its rest matrix, whose rows are sheared.
func _title() -> void:
	if not ResourceLoader.exists(TITLE):
		print("asset test skipped (no viewer assets)")
		return
	var scene := (load(TITLE) as PackedScene).instantiate()
	var carried := 0
	var lean := 0.0
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			if not NodeNormals.carries(mi, s):
				continue
			carried += 1
			var arr := mi.mesh.surface_get_arrays(s)
			var r := []
			for i in 3:
				var c: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0 + i]
				r.append(Vector3(c[0], c[1], c[2]).normalized())
			lean = maxf(lean, absf(r[0].dot(r[1])))
	check(carried > 100 and lean > 0.1, "0778: %d surfaces with their rest matrix, rows up to %.2f out of square (re-export the stage)" % [carried, lean])
	scene.free()
