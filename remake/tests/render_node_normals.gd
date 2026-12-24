extends SceneTree
## The rigid stage nodes' normals and the texel alphas above 1, drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_node_normals.gd
## * A lit quad of a sheared node (NodeScene) under one light: the game's colour is ambient + colour x (n x Rn) . direction, Rn the
##   unit rows of the node's world (docs/formats/stage-geometry.md 3.2).  Regression: the inverse transpose, turned by the
##   instance's matrix.
## * A Cd x As and an additive layer over a grey one, their texels' alphas above the GS's 0x80 (4.1 "As above 1").  Regression:
##   clipped at 1.

const AMBIENT := 0.1
const LIGHT := 0.6
const TOLERANCE := 1.5 / 255.0
const GREY := 0.4
const TEXEL := 0.2
const SCALE := 255.0 / 128.0
const AT := 200                               # a texel's GS alpha: 1.5625

var vp: SubViewport


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	vp = SubViewport.new()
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
	var fails := await _normals() + await _alphas()
	print("OK" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails else 0)


func _pixel() -> float:
	for i in 4:
		await RenderingServer.frame_post_draw
	return vp.get_texture().get_image().get_pixel(32, 32).srgb_to_linear().r      # no GammaFrame: sRGB out


func _normals() -> int:
	var fails := 0
	var rest := NodeScene.sheared()
	for turn in [0.0, 0.5, -0.4]:
		for channels in [true, false]:
			var part := NodeScene.quad(rest if channels else null, StandardMaterial3D.new())
			var world := Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * rest
			part.transform = world * rest.affine_inverse()
			vp.add_child(part)
			var sh := StageShade.new({"states": [NodeScene.STATE]})
			sh.bind(part)
			var dir := Vector3(0.6, 0, 0.8)
			sh.update(NodeScene.block(dir, LIGHT, AMBIENT))
			var got: float = await _pixel()
			var n := NodeScene.turned(NodeScene.N, world if channels else part.transform)
			var want := GsDepth.modulated(255, AMBIENT + LIGHT * maxf(0.0, n.dot(dir)))
			if absf(got - want) > TOLERANCE:
				fails += 1
				print("FAIL: turn %.1f, channels %s: %.4f, not %.4f" % [turn, channels, got, want])
			part.free()
	return fails


func _alphas() -> int:
	var fails := 0
	var cases := [["__mul", BaseMaterial3D.BLEND_MODE_MUL, Color8(AT, AT, AT), GREY * AT / 128.0],
			["__add", BaseMaterial3D.BLEND_MODE_ADD, Color(TEXEL, TEXEL, TEXEL, AT / 255.0), GREY + TEXEL * AT / 128.0]]
	for c in cases:
		var scene := Node3D.new()
		var under := StandardMaterial3D.new()
		under.resource_name = "stage_tex_00"
		under.albedo_texture = _texture(Color(GREY, GREY, GREY))
		scene.add_child(NodeScene.quad(null, under, Vector2.ZERO))
		var mat := StandardMaterial3D.new()
		mat.resource_name = "stage_tex_01" + c[0]
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = c[1]
		mat.albedo_texture = _texture(c[2])
		var over := NodeScene.quad(null, mat, Vector2.ZERO)
		over.position.z = 0.5
		scene.add_child(over)
		vp.add_child(scene)
		StageTex.new({"texel_scales": [{"materials": [mat.resource_name], "scale": SCALE}]}).bind(scene)
		var sh := StageShade.new({"states": [NodeScene.STATE]})
		sh.bind(scene)
		sh.update(NodeScene.block(Vector3.UP, 0.0, 1.0))
		var got: float = await _pixel()
		if absf(got - c[3]) > TOLERANCE:
			fails += 1
			print("FAIL: %s, As %.3f: %.4f, not %.4f" % [c[0], AT / 128.0, got, c[3]])
		scene.free()
	return fails


static func _texture(c: Color) -> ImageTexture:
	var im := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	im.fill(c)
	return ImageTexture.create_from_image(im)
