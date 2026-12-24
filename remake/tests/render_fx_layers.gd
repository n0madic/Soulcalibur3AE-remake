extends SceneTree
## Many faint additive layers of the effects' shaders drawn on one pixel (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --always-on-top --script res://tests/render_fx_layers.gd
## Each layer adds what the GS's integers leave of it, Cs As >> 7 of the modulated Ct Cf >> 7 (GsDepth.funcs `gs_added`; ALPHA 0x42 takes the
## same rounded up), of the byte a mesh stores (GsDepth.stored).  Regression: in floats each layer came out up to a level too bright,
## Inferno's floor glows 7 .. 10 in all.
## The same at a brightness word below 1 (GsDepth.set_brightness): it scales the colour and the alpha before the integers.
## And the character select's smoke against a surface in front of it (SelectSmoke.FACTOR: its Z is scaled, `GsDepth.scaled_w`): each blend
## shows as far behind the surface as the GS's Z lets it.  Regression: at its own depth it lay behind the fighter coming out of it.

## [layers, texel level, vertex colour]: many faint layers; the shares a colour cut to 8 bits lost a level or two of (0.25 came back as 31 of
## 128), at full alpha; colours above 1.  The sums stay below 255: above 1 the half floats are coarser than a level.
const CASES := [[20, 100, Color(1.0, 0.6, 0.2, 0.1)], [1, 255, Color(0.25, 0.125, 0.0078125, 1.0)], [1, 255, Color(0.5, 0.375, 0.765625, 1.0)],
	[1, 120, Color(1.5, 1.25, 1.9921875, 1.0)], [2, 60, Color(1.0, 0.7, 0.4, 1.9)]]
const BRIGHTNESSES := [1.0, 0.5, 0.0]       # the render context's word
const BACK := 0.5                          # what SUB takes from
const TICKS := 3
const WALL := 4.0                          # the surface's depth, and the smoke's behind it
const SMOKE_AT := [4.3, 4.5, 4.9, 5.6]

var failed := 0
var tex: ImageTexture
var layers := 0
var texel := 0
var colour := Color.WHITE


func _init() -> void:
	_run.call_deferred()


## Levels the layers add, by the GS (`up`: 0x42's).
func _levels(c: float, up: bool) -> float:
	var cs := mini((texel * int(c * 128.0 * GsDepth.brightness + 0.01)) >> 7, 255)
	var share := cs * int(colour.a * 128.0 * GsDepth.brightness + 0.01) / 128.0
	return layers * (ceilf(share) if up else floorf(share))


func _run() -> void:
	await process_frame
	var add := {
		RAIN = StageFx._blended(StageFx.RAIN_SHADER, false),
		STREAK = GsDepth.with_funcs(FighterSprites.STREAK_SHADER),
		GLARE = GsDepth.with_funcs(WeaponGlare.SHADER),
		WAVE = GsDepth.with_funcs(EffectObjects.WAVE_SHADER),
		TRAIL = GsDepth.with_funcs(WeaponTrail.SHADER),
	}
	for k: Array in CASES:
		layers = k[0]
		texel = k[1]
		colour = k[2]
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color8(texel, texel, texel))
		tex = ImageTexture.create_from_image(img)
		for b: float in BRIGHTNESSES:
			GsDepth.set_brightness(b)
			for name: String in add:
				await _check(name, add[name], false)
			await _fx_draw(FxDraw.ADD)
			await _fx_draw(FxDraw.SUB)
			await _mixed()
	GsDepth.set_brightness(1.0)
	await _smoke()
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
		var want: float = _levels(colour[k], up) * (-1.0 if up else 1.0)
		var have: float = (got[k] - base[k]) * 255.0
		if absf(have - want) > 0.6:
			failed += 1
			print("FAIL: %s, brightness %.1f, channel %d: %d layers of %s give %.2f levels, the GS %.0f" % [what, GsDepth.brightness, k, layers, colour, have, want])


func _check(name: String, code: String, up: bool) -> void:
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
	for i in layers:
		for q: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1)]:
			pts.append(Vector3(q.x, q.y, -3.0))
			uvs.append(q * 0.5 + Vector2(0.5, 0.5))
			cols.append(GsDepth.stored(colour))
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
	for i in layers:
		d.sprite(0, blend, Vector3(0, 0, -3), Vector2.ONE, colour)
	d.flush(v[0], {0: tex}, {})
	_compare("FxDraw 0x%x" % blend, await _pixel(v[0]), base, up)
	(v[0] as SubViewport).queue_free()


## One layer of (Cs - Cd) As + Cd over BACK: the plain product, the colour and the alpha x the word.
func _mixed() -> void:
	var v := _view(BACK)
	var base: Color = await _pixel(v[0])
	var d := FxDraw.new()
	d.begin((v[1] as Camera3D).global_transform, tan(deg_to_rad(30.0)))
	d.sprite(0, FxDraw.MIX, Vector3(0, 0, -3), Vector2.ONE, Color(colour, minf(colour.a, 1.0)))
	d.flush(v[0], {0: tex}, {})
	var got: Color = await _pixel(v[0])
	var a := minf(colour.a, 1.0) * GsDepth.brightness
	for k in 3:
		var want := lerpf(base[k], minf(texel / 255.0 * colour[k] * GsDepth.brightness, 1.0), a)
		if absf(got[k] - want) * 255.0 > 1.0:
			failed += 1
			print("FAIL: mixed, brightness %.1f, channel %d: %.2f levels, not %.2f" % [GsDepth.brightness, k, got[k] * 255.0, want * 255.0])
	(v[0] as SubViewport).queue_free()


func _smoke() -> void:
	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var v := _view(0.0)
	var wall := MeshInstance3D.new()
	wall.mesh = QuadMesh.new()
	(wall.mesh as QuadMesh).size = Vector2(20, 20)
	wall.position = Vector3(0, 0, -WALL)
	var grey := StandardMaterial3D.new()
	grey.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grey.albedo_color = Color(BACK, BACK, BACK)
	wall.material_override = grey
	(v[0] as SubViewport).add_child(wall)
	var base: Color = await _pixel(v[0])
	var sm := SelectSmoke.new()
	sm.bind(v[0], ImageTexture.create_from_image(img))
	for w: float in SMOKE_AT:
		for kind in 3:
			var y := SelectSmoke.Layer.new()
			y.kind = kind
			y.count = 1
			y.ready = true
			y.scale = 1.0
			y.colour = Color(1, 1, 1)
			y.pos = PackedVector3Array([Vector3(0, 0, -w)])
			y.offset = PackedVector3Array([Vector3.ZERO])
			y.alpha = PackedFloat32Array([0.5])
			y.half = PackedFloat32Array([1.0])
			y.turn = PackedFloat32Array([0.0])
			y.frame = PackedFloat32Array([0.0])
			y.flips = PackedInt32Array([0])
			y.visible = PackedByteArray([1])
			var e := SelectSmoke.Emitter.new()
			e.matrix = true
			e.layers = [y]
			(sm.sides[0] as SelectSmoke.SideList).emitters = [e]
			sm.draw(v[1])
			var got: Color = await _pixel(v[0])
			var want := GsDepth.scaled_w(w, SelectSmoke.FACTOR[kind]) < WALL
			if (absf(got.r - base.r) > 0.05) != want:
				failed += 1
				print("FAIL: smoke of blend %d at %.1f m %s the surface at %.1f m (%s, bare %s)" % [kind, w,
						"does not show over" if want else "shows over", WALL, got, base])
	(v[0] as SubViewport).queue_free()
