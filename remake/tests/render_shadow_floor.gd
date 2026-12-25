extends SceneTree
## The fighters' shadow on a floor drawn among the blended surfaces (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_shadow_floor.gd
## The game's End sprite tests its z buffer, which a section-0 blend and an opaque draw after it write as the ground does, and
## darkens the finished pixel: S A + (1 - A) x the picture without shadows, once (docs/05 3 "Shadows").  A made-up stage: an opaque
## ground, a half-transparent section-0 floor before it with one layer of each blend on it, an opaque wall drawn late with a layer
## before it.  Regressions: Godot's depth texture holds neither the floor nor the wall, so the layers on them stood lit in a
## volume that ends above the ground (0414's light and shade on its carpets), a volume below the floor darkened the
## ground seen through it, and a Cd x As layer left out S A (1 - As).

const TOLERANCE := 1.6 / 255.0
const SHADE := Vector4(0.1, 0.02, 0.05, 0.6)     # S (gamma), A
const GROUND := -2.0                             # the planes' z, the camera on +z looking down it
const FLOOR := 0.0
const LAYER := 0.02
const WALL := -0.5
const STATE := {"colours": [[1, 1, 1, 1]], "program": 0}
const B := BaseMaterial3D.TRANSPARENCY_ALPHA
const O := BaseMaterial3D.TRANSPARENCY_DISABLED

var root3 := Node3D.new()
var vp := SubViewport.new()


func _init() -> void:
	_run.call_deferred()


static func _quad(x0: float, x1: float, y0: float, y1: float, z: float, c: Color) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y1, z),
			Vector3(x0, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z)])
	var cols := PackedColorArray()
	cols.resize(6)
	cols.fill(c)
	a[Mesh.ARRAY_COLOR] = cols
	return a


## A draw node of quads: [[material name, transparency, blend mode, texel scale, the quad]].
func _node(name: String, draws: Array) -> void:
	var mesh := ArrayMesh.new()
	for d: Array in draws:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, d[4])
		var m := StandardMaterial3D.new()
		m.resource_name = d[0]
		m.transparency = d[1]
		m.blend_mode = d[2]
		m.set_meta(StageShade.TEXEL_SCALE, d[3])
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	root3.add_child(mi)


## A prism over the whole view between the planes z0 and z1.
static func _volume(z0: float, z1: float) -> Dictionary:
	return {matrix = Transform3D(Basis(Vector3(40, 0, 0), Vector3(0, 0, z1 - z0), Vector3(0, -40, 0)), Vector3(0, 0, z0)), kind = 0, sign = 1}


func _picture() -> Image:
	for i in 4:
		await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func _run() -> void:
	await process_frame
	vp.size = Vector2i(200, 100)
	vp.own_world_3d = true
	vp.mesh_lod_threshold = 0.0
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 40.0
	cam.position = Vector3(0, 0, 10)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	cam.environment = env
	vp.add_child(cam)
	root3.name = "stage"
	vp.add_child(root3)
	var mix := BaseMaterial3D.BLEND_MODE_MIX
	_node("node_0000", [["ground", O, mix, 1.0, _quad(-9, 9, -6, 6, GROUND, Color(0.5, 0.45, 0.4))]])
	_node("node_0001", [["floor", B, mix, 1.0, _quad(-5, 3, 0, 5, FLOOR, Color(0.7, 0.3, 0.2, 0.5))]])
	_node("node_0002", [["behind", B, mix, 1.0, _quad(3.5, 6, -5, 5, WALL - 0.1, Color(0.2, 0.2, 0.9, 0.5))],
			["wall", O, mix, 1.0, _quad(3.5, 6, 0, 5, WALL, Color(0.3, 0.6, 0.3))]])
	var on := func(x: float, c: Color) -> Array: return _quad(x, x + 1.0, 0.5, 4, LAYER, c)
	_node("node_0003", [["mix", B, mix, 1.0, on.call(-3.5, Color(0.2, 0.6, 0.8, 0.5))],
			["add", B, BaseMaterial3D.BLEND_MODE_ADD, 1.0, on.call(-2.0, Color(0.3, 0.2, 0.1, 0.5))],
			["sub", B, BaseMaterial3D.BLEND_MODE_SUB, 1.0, on.call(-0.5, Color(0.2, 0.1, 0.1, 0.5))],
			["mul", B, BaseMaterial3D.BLEND_MODE_MUL, 1.5, on.call(1.0, Color(1, 1, 1))],
			["wall_mix", B, mix, 1.0, on.call(4.0, Color(0.8, 0.2, 0.2, 0.5))]])
	BoutViewer.order_stage_nodes(root3, {"nodes": [{"name": "node_0000", "section": 0}, {"name": "node_0001", "section": 0},
			{"name": "node_0002", "section": 0, "late": ["wall"]}, {"name": "node_0003", "section": 1}]})
	var tex := StageTex.new({})
	tex.bind(root3)
	var shade := StageShade.new({"states": [STATE]})
	shade.bind(root3)
	var under := StageUnder.bind(root3, [], shade, tex)
	var pass_ := ShadowPass.new()
	vp.add_child(pass_)
	var plain := await _picture()
	# [name, x, y, its points in the game's z]
	var places := [["the floor alone", -4.4, 2.0, FLOOR], ["a mixing layer on it", -3.0, 2.0, FLOOR], ["an adding one", -1.5, 2.0, FLOOR],
			["a subtracting one", 0.0, 2.0, FLOOR], ["Cd x As", 1.5, 2.0, FLOOR], ["the ground", -3.0, -2.0, GROUND],
			["the wall drawn late", 5.6, 2.0, WALL], ["a layer before it", 4.4, 2.0, WALL], ["the blend under the wall", 5.0, -2.0, WALL - 0.1]]
	var volumes := [["holding the floor, not the ground", -0.3, 0.3], ["below the floor", -2.5, -1.5], ["around the wall", -0.8, -0.3],
			["holding all", -2.5, 0.3]]
	var failed := int(under == null)
	var s: Vector3 = ShadowPass.packed(SHADE)[0]
	var a: float = ShadowPass.packed(SHADE)[1]
	for v: Array in volumes:
		pass_.show_volumes([_volume(v[1], v[2])], SHADE)
		var im := await _picture()
		for p: Array in places:
			var px := Vector2i(cam.unproject_position(Vector3(p[1], p[2], p[3])).round())
			var was := plain.get_pixelv(px).srgb_to_linear()      # no GammaFrame: sRGB out
			var got := im.get_pixelv(px).srgb_to_linear()
			var shadowed: bool = p[3] > v[1] and p[3] < v[2]
			var want := Vector3(was.r, was.g, was.b)
			if shadowed:
				want += (s - want) * a
			var ok := \
					absf(got.r - want.x) <= TOLERANCE and absf(got.g - want.y) <= TOLERANCE and absf(got.b - want.z) <= TOLERANCE
			failed += int(not ok)
			print("%s a volume %s, %s: (%.3f, %.3f, %.3f), want (%.3f, %.3f, %.3f)%s" % ["ok  " if ok else "FAIL", v[0], p[0],
					got.r, got.g, got.b, want.x, want.y, want.z, " in the shadow" if shadowed else ""])
	print("OK" if failed == 0 else "FAILED: %d of %d" % [failed, places.size() * volumes.size()])
	quit(1 if failed else 0)
