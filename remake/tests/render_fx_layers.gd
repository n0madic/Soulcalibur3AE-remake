extends SceneTree
## Many faint additive layers of the effects' shaders drawn on one pixel (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --always-on-top --script res://tests/render_fx_layers.gd
## Each layer adds what the GS's integers leave of it, Cs As >> 7 of the modulated Ct Cf >> 7 (GsDepth.funcs `gs_added`; ALPHA 0x42 takes the
## same rounded up).  Regression: in floats LAYERS layers came out up to LAYERS levels too bright, Inferno's floor glows 7 .. 10.

const LAYERS := 20
const TEXEL := Color8(100, 100, 100, 255)
const COLOUR := Color(1.0, 0.6, 0.2, 0.1)   # the sums stay below 255: above 1 the half floats are coarser than a level
const BACK := 0.5                          # what SUB takes from
const TICKS := 3

var failed := 0
var tex: ImageTexture


func _init() -> void:
	_run.call_deferred()


## Levels LAYERS layers add, by the GS (`up`: 0x42's).
static func _levels(c: float, up: bool) -> float:
	var cs := (int(TEXEL.r8) * int(c * 128.0 + 0.01)) >> 7
	var share := cs * int(COLOUR.a * 128.0 + 0.01) / 128.0
	return LAYERS * (ceilf(share) if up else floorf(share))


func _run() -> void:
	await process_frame
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(TEXEL)
	tex = ImageTexture.create_from_image(img)
	var add := {
		RAIN = StageFx._blended(StageFx.RAIN_SHADER, false),
		STREAK = GsDepth.with_funcs(FighterSprites.STREAK_SHADER),
		GLARE = GsDepth.with_funcs(WeaponGlare.SHADER),
		WAVE = GsDepth.with_funcs(EffectObjects.WAVE_SHADER),
		TRAIL = GsDepth.with_funcs(WeaponTrail.SHADER),
	}
	for name: String in add:
		await _check(name, add[name], false, 2.0 if name in ["STREAK", "TRAIL"] else 1.0)
	await _fx_draw(FxDraw.ADD)
	await _fx_draw(FxDraw.SUB)
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func _view(back: float) -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(32, 32)
	vp.use_hdr_2d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 60.0
	vp.add_child(cam)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(back, back, back).srgb_to_linear() if back > 0.0 else Color.BLACK
	vp.add_child(we)
	return [vp, cam]


## The pixel in the middle, in the values the shaders write.
func _pixel(vp: SubViewport) -> Color:
	for i in TICKS:
		await process_frame
	return vp.get_texture().get_image().get_pixel(16, 16)


func _compare(what: String, got: Color, base: Color, up: bool) -> void:
	for k in 3:
		var want: float = _levels(COLOUR[k], up) * (-1.0 if up else 1.0)
		var have: float = (got[k] - base[k]) * 255.0
		if absf(have - want) > 0.6:
			failed += 1
			print("FAIL: %s, channel %d: %d layers give %.2f levels, the GS %.0f" % [what, k, LAYERS, have, want])


func _check(name: String, code: String, up: bool, halved: float) -> void:
	var v := _view(0.0)
	var base: Color = await _pixel(v[0])
	var sh := Shader.new()
	sh.code = code
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tex", tex)
	var pts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	for i in LAYERS:
		for q: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1)]:
			pts.append(Vector3(q.x, q.y, -3.0))
			uvs.append(q * 0.5 + Vector2(0.5, 0.5))
			cols.append(Color(COLOUR.r, COLOUR.g, COLOUR.b, COLOUR.a / halved))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	(mi.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.material_override = mat
	(v[0] as SubViewport).add_child(mi)
	_compare(name, await _pixel(v[0]), base, up)
	(v[0] as SubViewport).queue_free()


func _fx_draw(blend: int) -> void:
	var up := blend == FxDraw.SUB
	var v := _view(BACK if up else 0.0)
	var base: Color = await _pixel(v[0])
	var d := FxDraw.new()
	d.begin((v[1] as Camera3D).global_transform, tan(deg_to_rad(30.0)))
	for i in LAYERS:
		d.sprite(0, blend, Vector3(0, 0, -3), Vector2.ONE, COLOUR)
	d.flush(v[0], {0: tex}, {})
	_compare("FxDraw 0x%x" % blend, await _pixel(v[0]), base, up)
	(v[0] as SubViewport).queue_free()
