extends SceneTree
## The skinned normals' length, drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_skin_normals.gd
## A lit skinned quad (SkinScene) under one light along its normal: the game lights it with the blended normal as it is
## (docs/formats/model.md 5.4), so the colour is ambient + colour x scale x cos(the half angle between its two bones); an env
## pass on it maps the shorter normal to the sphere map (StageTex.ENV_UV_GLSL).  Regression: Godot's skinning normalises the
## normal, so all three drew the same.

const AMBIENT := 0.1
const LIGHT := 0.6
const CASES := [[0.0, 1.0], [PI / 4, 1.0], [PI / 3, 1.0], [0.0, 1.15]]      # half angle, bone scale
const TOLERANCE := 1.5 / 255.0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var fails := 0
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 64)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 1.0
	cam.position = Vector3(0, 0, 5)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	cam.environment = env
	vp.add_child(cam)
	for turn in [0.0, 0.7]:                           # the model turned: the sum goes on into the world
		var q := SkinScene.quad()
		vp.add_child(q)
		var fl := FighterLight.new()
		fl.bind(q, {SkinScene.NAME: {program = 1}})
		q.rotation.y = turn
		for m in fl.mats:
			var sm: ShaderMaterial = m.sm
			sm.set_shader_parameter("program", 1)
			sm.set_shader_parameter("ambient", Vector3.ONE * AMBIENT)
			sm.set_shader_parameter("colours", PackedVector3Array([Vector3.ONE * LIGHT, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]))
			sm.set_shader_parameter("dirs", PackedVector3Array([Vector3.BACK.rotated(Vector3.UP, turn), Vector3.UP, Vector3.UP, Vector3.UP]))
		for c in CASES:
			SkinScene.pose(q, c[0], c[1])
			for i in 4:
				await RenderingServer.frame_post_draw
			var got := vp.get_texture().get_image().get_pixel(32, 32).srgb_to_linear().r      # no GammaFrame: sRGB out
			var want := GsDepth.modulated(255, AMBIENT + LIGHT * c[1] * cos(c[0]))
			if absf(got - want) > TOLERANCE:
				fails += 1
				print("FAIL: half angle %.2f scale %.2f turn %.1f: %.4f, not %.4f" % [c[0], c[1], turn, got, want])
		q.queue_free()
	fails += await _env(vp)
	print("OK" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails else 0)


## The env pass of a normal along the view maps to the middle of the sphere map whatever its length; one turned by `TURN` to
## the side to -(0.5 + 0.5 l sin(TURN)): the texture's u is painted into its red.
func _env(vp: SubViewport) -> int:
	const TURN := 0.6
	var im := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for x in 256:
		im.set_pixel(x, 0, Color8(x, 0, 0))
	var q := SkinScene.quad(true, "body_env_0")
	vp.add_child(q)
	var mi := q.get_node("Skeleton3D/mesh") as MeshInstance3D
	(mi.mesh.surface_get_material(0) as StandardMaterial3D).albedo_texture = ImageTexture.create_from_image(im)
	var uv := PackedVector2Array([Vector2(1, 0), Vector2(1, 0), Vector2(1, 0), Vector2(1, 0)])
	var arr := mi.mesh.surface_get_arrays(0)
	arr[Mesh.ARRAY_TEX_UV2] = uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, DrawLayers.copy_flags(mi.mesh, 0))
	mesh.surface_set_material(0, mi.mesh.surface_get_material(0))
	mi.mesh = mesh
	var t := StageTex.new({"env": [{"material": "body_env_0", "base": null, "dest_alpha": false, "scale": [1.0, 1.0], "add": false}]})
	t.bind(q)
	q.rotation.y = TURN
	var fails := 0
	for c in CASES:
		SkinScene.pose(q, c[0], c[1])
		for i in 4:
			await RenderingServer.frame_post_draw
		var got := vp.get_texture().get_image().get_pixel(32, 32).srgb_to_linear().r
		var l: float = c[1] * cos(c[0])
		var want := fposmod(-(0.5 - 0.5 * l * sin(TURN)), 1.0)       # env_uv_of: the engine's view x is Godot's -x
		if absf(got - want) > 2.5 / 255.0:
			fails += 1
			print("FAIL: env pass, half angle %.2f scale %.2f: u %.4f, not %.4f" % [c[0], c[1], got, want])
	q.queue_free()
	return fails
