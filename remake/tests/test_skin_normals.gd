extends SceneTree
## SkinNormals: the skinned normals as long as the game's sum (docs/formats/model.md 5.4).  render_skin_normals.gd draws them.
##   Godot --headless --path remake --script res://tests/test_skin_normals.gd

const TOL := 1.0e-4
const WINGS := "res://assets/weapon_0592.glb"          # Night Terror's: weapon scale 1.15
const FIGHTER := "res://assets/fighter_0170.glb"
const WING_SCALE := 1.15

var fails := 0


func _init() -> void:
	_run.call_deferred()


func check(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", what)


func _run() -> void:
	await _sum()
	_shaders()
	_assets()
	print("OK" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails else 0)


## The bones reach the texture once the skeleton hands its pose over, and the sum keeps its length.
func _sum() -> void:
	var q := SkinScene.quad()
	root.add_child(q)
	var mi := q.get_node("Skeleton3D/mesh") as MeshInstance3D
	var fl := FighterLight.new()
	fl.bind(q, {SkinScene.NAME: {program = 1}})
	var sm := mi.get_surface_override_material(0) as ShaderMaterial
	check(bool(sm.get_shader_parameter("skin_on")) and sm.get_shader_parameter("skin_rows") is ImageTexture, "the material has the bones")
	check(sm.next_pass != null and (sm.next_pass as ShaderMaterial).get_shader_parameter("skin_rows") == sm.get_shader_parameter("skin_rows"),
			"its redraw pass the same ones")
	var sn: SkinNormals = mi.get_node(mi.skeleton).get_meta(SkinNormals.META)
	var arr := mi.mesh.surface_get_arrays(0)
	check(sn.normal_of(mi.skin, arr, 0).distance_to(Vector3.BACK) < TOL, "the bind pose: a unit normal")
	SkinScene.pose(q, PI / 4)
	await process_frame
	await process_frame
	var n := sn.normal_of(mi.skin, arr, 2)
	check(n.distance_to(Vector3(0, 0, sqrt(0.5))) < TOL, "two bones 90 degrees apart, half each: 0.71 long (%s)" % n)
	SkinScene.pose(q, 0.0, WING_SCALE)
	await process_frame
	await process_frame
	n = sn.normal_of(mi.skin, arr, 2)
	check(n.distance_to(Vector3(0, 0, WING_SCALE)) < TOL, "scaled bones: as long as their scale (%s)" % n)
	var im: Image = sn.skins[0].image                 # headless: the dummy renderer gives no texture back
	check(im.get_size() == Vector2i(3, 2) and absf(im.get_pixel(2, 0).b - WING_SCALE) < TOL, "the texture holds the pose")
	q.free()
	var plain := SkinScene.quad(false)
	root.add_child(plain)
	mi = plain.get_node("Skeleton3D/mesh") as MeshInstance3D
	FighterLight.new().bind(plain, {SkinScene.NAME: {program = 1}})
	check(mi.get_surface_override_material(0).get_shader_parameter("skin_on") != true, "a surface without the channels keeps Godot's normal")
	plain.free()


func _shaders() -> void:
	for kind in [FighterLight.OPAQUE, FighterLight.ADD]:
		var code := FighterLight.shader(kind).code
		check(code.contains("vec3 skin_normal(") and not code.contains(SkinNormals.TOKEN), "the lit shader sums the normal")
		check(code.contains("if (!skin_on) {\n\t\tn = normalize(n);"), "a rigid part's normal is of unit length")


## The imported files: the influences are the mesh's own, the bind normals of unit length, and the wings' lit ones 1.15 long.
func _assets() -> void:
	if not ResourceLoader.exists(WINGS) or not ResourceLoader.exists(FIGHTER):
		print("asset test skipped (no viewer assets)")
		return
	var node := (load(FIGHTER) as PackedScene).instantiate()
	check(WeaponAttach.attach(node, WINGS), "the wings attach")
	DrawLayers.split(node)
	root.add_child(node)
	var ex: Dictionary = (node if node.has_meta("extras") else node.find_child("fighter", true, false)).get_meta("extras")
	var ops: Dictionary = ex.sc3_light.materials
	FighterLight.new().bind(node, ops)
	var env := FighterRig.env_passes(node, ex)
	var seen := {wings = 0, body = 0, env = 0}
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null:
			continue
		for s in mi.mesh.get_surface_count():
			var name := mi.mesh.surface_get_material(s).resource_name
			var reads: bool = not ops.has(name) or int(ops[name].program) % FighterLight.NO_FOG in [1, 2]
			check(SkinNormals.carries(mi.mesh, s) == reads, "%s: the channels where a program reads the normal" % name)
			if not reads:
				continue
			check(bool(mi.get_surface_override_material(s).get_shader_parameter("skin_on")), "%s: its material has the bones" % name)
			var sn: SkinNormals = mi.get_node(mi.skeleton).get_meta(SkinNormals.META)
			var arr := mi.mesh.surface_get_arrays(s)
			var per: int = arr[Mesh.ARRAY_BONES].size() / arr[Mesh.ARRAY_VERTEX].size()
			var wings := DrawLayers.source_of(mi).has_meta(WeaponAttach.PART)
			for v in range(0, arr[Mesh.ARRAY_VERTEX].size(), 3):
				for i in per:
					var infl: Variant = arr[Mesh.ARRAY_CUSTOM1 if i < 4 else Mesh.ARRAY_CUSTOM2]
					var f: float = infl[4 * v + i % 4] if infl is PackedFloat32Array else 0.0
					var w: float = arr[Mesh.ARRAY_WEIGHTS][per * v + i]
					var j := floori(f * 0.5)
					check(absf(f - 2.0 * j - w) < 1.0e-3 and (w < 1.0e-3 or j == arr[Mesh.ARRAY_BONES][per * v + i]),
							"%s: influence %d of vertex %d is %.4f, not %.4f" % [name, i, v, f, w])     # Godot's weights: 16 bits
				var l := sn.normal_of(mi.skin, arr, v).length()
				if wings:
					check(l < WING_SCALE + 0.01, "%s: the wing's normal %d is %.3f long" % [name, v, l])
					seen.wings += 1 if absf(l - WING_SCALE) < 0.01 else 0
				else:
					seen.body += 1
			seen.env += 0 if ops.has(name) else 1
	check(seen.wings > 20 and seen.body > 500, "wings and body checked (%s)" % seen)
	check(env == null or seen.env > 0, "the env passes read them too")
	node.free()
