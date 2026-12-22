extends SceneTree
## The effects at the edge of the GS's coordinates, drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_frame_edge.gd
## A sprite with a corner 2048 pixels or more from the frame's centre is not drawn, and a strip's triangle with such a vertex or one
## nearer than 0.08 m neither (GsDepth.SPAN, docs/formats/motion-commands.md 5 "The frame's edge").  Each effect shader draws a sheet
## over the whole frame twice: once just inside the limit and once past it.
## Regression: the port drew both (20 of 352 of command 5000's sprites on 15 save states have no packet in the game).

const HALF_TAN := 0.35
const DEPTH := 2.0
const INSIDE := 0.97                       # of GsDepth.reach
const OUTSIDE := 1.03
const TICKS := 3

var failed := 0
var vp := SubViewport.new()
var cam := Camera3D.new()
var tex: ImageTexture


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		print("FAIL: ", what)


## Whether the frame's centre is lit after `make` built its draw under a node of its own.
func _lit(make: Callable) -> bool:
	var host := Node3D.new()
	vp.add_child(host)
	make.call(host)
	for i in TICKS:
		await process_frame
	var img := vp.get_texture().get_image()
	host.queue_free()
	await process_frame
	return img.get_pixel(vp.size.x / 2, vp.size.y / 2).r > 0.2


## A quad's corners at DEPTH that reach `k` of the limit upward and cover the centre: top left, bottom left, top right, bottom right.
func _corners(k: float) -> Array:
	var y := GsDepth.reach(HALF_TAN).y * DEPTH * k
	return [Vector3(-y, y, -DEPTH), Vector3(-y, -1, -DEPTH), Vector3(y, y, -DEPTH), Vector3(y, -1, -DEPTH)].map(
			func(v: Vector3) -> Vector3: return Vector3(v.x * 0.5, v.y, v.z))


func _tri_mesh(parent: Node, code: String, v: Array, params := {}) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = GsDepth.with_funcs(code)
	mat.set_shader_parameter("tex", tex)
	for p: String in params:
		mat.set_shader_parameter(p, params[p])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(v)
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 1, 3])
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	(mi.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)


func _trail(parent: Node, k: float) -> void:
	var c := _corners(k)
	var tr := WeaponTrail.new()
	tr.rim = PackedVector3Array([c[0], c[2]])
	tr.centre = PackedVector3Array([c[1], c[3]])
	tr.arc = PackedFloat32Array([0.0, 1.0])
	tr.colours = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
	tr.shown_alpha = 1.0
	tr.alpha_reg = WeaponTrail.ALPHA_REGS[0]
	tr.draw(parent, {}, {WeaponTrail.KIND_SPRITE[0][0]: [tex]})


## A square of half size `half` turned by an eighth: its corners lie sqrt(2) x half from the centre.
func _sprite(parent: Node, half: float) -> void:
	var fx := StageFx.new({})
	var mi := fx.billboards(parent, tex, 1, false)
	mi.multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(0, 0, -DEPTH)))
	mi.multimesh.set_instance_color(0, Color.WHITE)
	mi.multimesh.set_instance_custom_data(0, Color(half, half, 0.125, 0))


func _smoke(parent: Node, half: float) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = GsDepth.with_funcs(SelectSmoke.SHADER)
	mat.set_shader_parameter("tex", tex)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = MultiMesh.new()
	mi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mi.multimesh.use_colors = true
	mi.multimesh.use_custom_data = true
	mi.multimesh.mesh = QuadMesh.new()
	mi.multimesh.instance_count = 1
	mi.multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(0, 0, -DEPTH)))
	mi.multimesh.set_instance_color(0, Color.WHITE)
	mi.multimesh.set_instance_custom_data(0, Color(half, half, 0.125, 0))
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)


func _command_sprite(parent: Node, half: float) -> void:
	var d := FxDraw.new()
	d.begin(cam.global_transform, HALF_TAN)
	d.sprite(1, FxDraw.ADD, Vector3(0, 0, -DEPTH), Vector2(half, half), Color.WHITE, 1.0, 0.125)
	d.flush(parent, {1: tex}, {})


func _run() -> void:
	await process_frame
	vp.size = Vector2i(64, 48)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	cam.fov = rad_to_deg(2.0 * atan(HALF_TAN))
	cam.near = 0.01
	vp.add_child(cam)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	tex = ImageTexture.create_from_image(img)

	check(not await _lit(func(_p: Node) -> void: pass), "an empty frame is dark")
	for name: String in ["RAIN_SHADER", "STREAK_SHADER", "glare", "lightning"]:
		var code: String = {RAIN_SHADER = StageFx.RAIN_SHADER, STREAK_SHADER = FighterSprites.STREAK_SHADER, glare = WeaponGlare.SHADER,
				lightning = StageFx.LGT_SHADER}[name]
		check(await _lit(func(p: Node) -> void: _tri_mesh(p, code, _corners(INSIDE))), "%s: a sheet inside the limit" % name)
		check(not await _lit(func(p: Node) -> void: _tri_mesh(p, code, _corners(OUTSIDE))), "%s: a sheet past it" % name)
		var near := _corners(0.5)
		near[0] = Vector3(-0.01, 0.01, -0.07)
		near[2] = Vector3(0.01, 0.01, -0.07)
		check(not await _lit(func(p: Node) -> void: _tri_mesh(p, code, near)), "%s: a sheet that starts at the eye" % name)
	check(await _lit(func(p: Node) -> void: _trail(p, INSIDE)), "a trail inside the limit")
	check(not await _lit(func(p: Node) -> void: _trail(p, OUTSIDE)), "a trail past it")
	# the narrower limit is the width's
	var edge := GsDepth.reach(HALF_TAN).x * DEPTH / sqrt(2.0)
	for name: String in ["a sprite", "a command's sprite", "the select's smoke"]:
		var draw: Callable = {"a sprite": _sprite, "a command's sprite": _command_sprite, "the select's smoke": _smoke}[name]
		check(await _lit(func(p: Node) -> void: draw.call(p, edge * INSIDE)), name + " inside the limit")
		check(not await _lit(func(p: Node) -> void: draw.call(p, edge * OUTSIDE)), name + " with a corner past it")
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)
