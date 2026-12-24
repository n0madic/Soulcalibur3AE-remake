extends SceneTree
## The stage's fog and brightness (docs/formats/root-a4.md 4.2): the light table's words in StageLights, GsFog's share, the
## uniforms of StageShade, FighterLight and StageTex; and the picture's frame of the animated floats in tests/render_state.gd.

const RenderState := preload("res://tests/render_state.gd")
const DECK := {"program": 1, "mode": 0, "flags": 0x83, "ambient": [1.0, 1.0, 1.0, 1.0], "diffuse": [1.0, 1.0, 1.0, 1.0], "spec": null}
const SKY := {"program": 0, "mode": 4, "flags": 0x81, "ambient": [1.0, 1.0, 1.0, 1.0], "diffuse": null, "spec": null}

var failed := 0


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	_table()
	_share()
	_brightness()
	_shade()
	_fighter()
	_env()
	_uv_table()
	_picture_floats()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


## A light table with the fog's words alone.
static func table(on: int, hsv: Vector3, near: float, far: float, share_far: float, share_near: float) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x1700)
	t.encode_u16(2, on)
	for e: Array in [[4, hsv.x], [8, hsv.y], [0xc, hsv.z], [0x14, near], [0x18, far], [0x1c, share_far], [0x20, share_near]]:
		t.encode_float(e[0], e[1])
	return t


static func lights(t: PackedByteArray, factor := 1.0) -> StageLights:
	var sl := StageLights.new()
	sl._load_fog(t)
	sl.ev.encode_float(0x8c, factor)
	sl.ev.encode_float(0xcc, 1.0)
	return sl


func _table() -> void:
	var f := lights(table(1, Vector3(0.0, 0.0, 0.5), 10.0, 110.0, 0.25, 1.0)).fog()
	check(f.colour == Vector3.ONE * (127.0 / 255.0), "FOGCOL holds whole 255ths (%s)" % f.colour)
	check(f.span.is_equal_approx(Vector4(10.0, 110.0, 1.0, 0.25)), "near, far and the own colour's share at each (%s)" % f.span)
	check(lights(table(0, Vector3(0, 0, 1), 10.0, 110.0, 0.0, 1.0)).fog() == GsFog.OFF, "+2 = 0: no fog")
	check(lights(table(1, Vector3(0, 0, 1), 0.005, 0.005, 0.0, 1.0)).fog() == GsFog.OFF, "both distances below 0.01: no fog")
	f = lights(table(1, Vector3(0, 0, 1), 0.0, 50000.0, -1.0, 2.0)).fog()
	check(f.span.is_equal_approx(Vector4(0.08, 10000.0, 1.0, 0.0)), "the distances clamped to 0.08 .. 10000, the shares to 0 .. 1 (%s)" % f.span)
	check(lights(table(1, Vector3(0, 0, 1), 1.0, 2.0, 0.0, 1.0), 0.5).fog().colour == Vector3.ONE * (127.0 / 255.0),
			"the colour takes channel 0's factor +0x8c (the dimming)")


func _share() -> void:
	var span := Vector4(10.0, 110.0, 1.0, 0.25)
	for e: Array in [[0.0, 1.0], [10.0, 1.0], [60.0, 0.625], [110.0, 0.25], [500.0, 0.25]]:
		check(is_equal_approx(GsFog.share(e[0], span), e[1]), "share at %s m: %s" % e)
	check(GsFog.mix_colour(Vector3.ONE, 110.0, {colour = Vector3.ZERO, span = span}).is_equal_approx(Vector3.ONE * 0.25), "C = F Cs + (1 - F) FOGCOL")
	check(GsFog.share(1e4, GsFog.OFF.span) == 1.0, "OFF leaves the colour alone")
	check(GsFog.fogged(0) and GsFog.fogged(2) and not GsFog.fogged(4) and not GsFog.fogged(6), "op 0xb's mode bit 2: no fog")
	check(GsFog.GLSL.contains("clamp((w - span.x) / (span.y - span.x), 0.0, 1.0)") and GsFog.GLSL.contains("v.x / v.y"),
			"the shader's F: the same clamp, interpolated without perspective")


## Regression: context entry 8 (FUN_00115b08) was held at 1.
func _brightness() -> void:
	var sl := StageLights.new()
	for e: Array in [[1.0, 1.0, 1.0, 1.0], [0.0, 1.0, 1.0, 0.0], [1.0 / 3.0, 1.0, 1.0, 0.5], [1.0, 0.5, 0.5, 0.25], [1.0, 2.0, 1.0, 1.0]]:
		sl.ev.encode_float(0x10c, e[0])
		sl.ev.encode_float(0x8c, e[1])
		sl.ev.encode_float(0xcc, e[2])
		check(absf(sl.stage_brightness() - e[3]) < 1e-6, "sin(%s quarter turns) x %s x %s = %s (%s)" % (e + [sl.stage_brightness()]))
	var dim := FighterLight.constants(SKY, sl.block(0), 0.5)
	check((dim.ambient as Vector3).is_equal_approx(Vector3.ONE * 0.5), "the brightness scales op 0xb's ambient (%s)" % dim.ambient)


## StageShade's texture: a state's last column holds whether it is fogged, the direction row the colour and the span.
func _shade() -> void:
	var sh := StageShade.new({"states": [DECK, SKY]})
	var rows := sh.image.get_height() - 1
	check(sh.image.get_pixel(7, 1).g == 0.0, "no fog before the first update (--light=off)")
	var sl := lights(table(1, Vector3(0.0, 0.0, 1.0), 10.0, 110.0, 0.25, 1.0), 0.5)
	sl.ev.encode_float(0x10c, 1.0)
	sh.update(sl.block(0), sl.stage_brightness())
	check(sh.image.get_pixel(7, 1).g == 1.0 and sh.image.get_pixel(7, 2).g == 0.0, "mode 0 is fogged, mode 4 is not")
	var c := sh.image.get_pixel(5, rows)
	var s := sh.image.get_pixel(6, rows)
	check(is_equal_approx(c.r, 127.0 / 255.0) and Vector4(s.r, s.g, s.b, s.a).is_equal_approx(Vector4(10, 110, 1, 0.25)),
			"the direction row: the fog's colour and span (%s, %s)" % [c, s])
	check(is_equal_approx(sh.image.get_pixel(0, 2).r, 0.5), "the sky's ambient x the brightness")
	var code := sh.shader_for(StandardMaterial3D.new()).code
	check(code.contains(GsFog.GLSL) and code.contains("gs_byte(fog_mix(gs_modulate(t.rgb, lit), fog_colour, fog_fw))"),
			"mixed after the texture function's clamp")


## Regression: the port fogged the fighters like the stage; the game's loader takes the fog off their models (FUN_0014abc8).
func _fighter() -> void:
	check(not FighterLight.shader().code.contains("fog_mix"), "no fog on a fighter")
	check(not FighterLight.constants(DECK, StageLights.new().block(1), 1.0).has("fog_span"), "nor in its constants")


func _env() -> void:
	var root := Node3D.new()
	var mats := []
	for i in 2:
		var m := StandardMaterial3D.new()
		m.resource_name = "stage_tex_%02d_env" % i
		m.albedo_texture = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
		var mesh := BoxMesh.new()
		mesh.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		root.add_child(mi)
		mats.append(m)
	var env := []
	for i in 2:
		env.append({material = mats[i].resource_name, scale = [1.0, 1.0], dest_alpha = false, base = null, base_env = false,
				add = true, fog = i == 0})
	var tex := StageTex.new({env = env})
	tex.bind(root)
	var f := {colour = Vector3(0.5, 0.25, 0.0), span = Vector4(1, 2, 1, 0)}
	tex.set_light(f, 1.5)
	var a := tex.env[0].shader as ShaderMaterial
	var b := tex.env[1].shader as ShaderMaterial
	check(a.get_shader_parameter("bright") == 1.0 and b.get_shader_parameter("bright") == 1.0, "an env pass's constant colour, 1 at most")
	check(a.get_shader_parameter("fog_span") == f.span and a.get_shader_parameter("fog_colour") == f.colour, "the fogged pass's fog")
	check(b.get_shader_parameter("fog_span") == null, "the other pass has none")
	var copy := tex.collect_material(a)
	check(copy != null and copy != a and copy.shader.code.contains("blend_premul_alpha") and copy.shader.code.contains(StageTex.COLLECT_ADD.strip_edges())
			and not copy.shader.code.contains("sdw_"), "its copy for a picture of blends: added to it, without the shadow mask")
	check(tex.collect_material(a) == copy and tex.collect_material(StandardMaterial3D.new()) == null, "one copy a pass")
	tex.set_light(f, 0.5)
	check(copy.get_shader_parameter("bright") == 0.5, "the light goes to the copy too")
	root.free()


## Regression: op 9 was read as drawing at (0, 0) for good: the blocks of the stage's UV table stood still.  They step every
## frame, in view or not (FUN_00108db0 with the table of FUN_00108bc8).
func _uv_table() -> void:
	var root := Node3D.new()
	var mats := []
	var uv := []
	for i in 2:
		var m := StandardMaterial3D.new()
		m.resource_name = "stage_tex_%02d" % i
		var mesh := BoxMesh.new()
		mesh.material = m
		var mi := MeshInstance3D.new()
		mi.name = "node_%04d" % i
		mi.mesh = mesh
		root.add_child(mi)
		mats.append(m)
		uv.append({material = m.resource_name, mode = StageTex.UV_SCROLL, cols = 0, values = [0.0, 0.0, 0.5, 0.0], scale = [1.0, 1.0],
				node = "node_%04d" % i, sphere = [0.0, 0.0, 0.0, 1.0], table = i == 0})
	var rest := [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
	var anim := StageAnim.new({"nodes": [{"name": "node_0000", "world": 0, "weight": 0x40, "rest": rest},
			{"name": "node_0001", "world": 0x50, "weight": 0x90, "rest": rest}]})
	anim.bind(root)
	var tex := StageTex.new({uv = uv})
	tex.bind(root)
	tex.link(anim)
	check(tex.uv[0].table and not tex.uv[1].table, "the export marks the blocks of the table")
	var cam := Camera3D.new()
	get_root().add_child(root)
	root.add_child(cam)
	cam.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, -50))      # both nodes behind it
	tex.step(0.1, cam)
	tex.step(0.1, cam)
	check(is_equal_approx((mats[0] as BaseMaterial3D).uv1_offset.x, 0.05) and (mats[1] as BaseMaterial3D).uv1_offset.x == 0.0,
			"the table's block steps behind the camera, the other waits (%s, %s)" % [
			(mats[0] as BaseMaterial3D).uv1_offset, (mats[1] as BaseMaterial3D).uv1_offset])
	root.free()


## tests/render_state.gd: the state's floats taken back to the picture's frame.
func _picture_floats() -> void:
	const DT := 2.0 / 59.94
	for e: Array in [[StageTex.UV_SCROLL, 0, [0.25, 0.5, 0.75, -0.5]], [StageTex.UV_SHEET, 8, [12.0, 32.0, 30.0]]]:
		var start := PackedFloat32Array(e[2])
		var v := start.duplicate()
		for i in 2:
			StageTex.uv_step(e[0], e[1], v, DT / 2.0)
		var back := RenderState.uv_back(e[0], v, DT)
		for i in start.size():
			check(absf(back[i] - start[i]) < 1e-4, "mode %d: two steps back (%s, %s)" % [e[0], back, start])
	check(is_equal_approx(RenderState.uv_back(StageTex.UV_SHEET, PackedFloat32Array([0.5, 32.0, 30.0]), 1.0 / 30.0)[0], 31.5),
			"a sheet's time wraps back")
	var models := [{"uv": [{"mode": 0, "cols": 0, "init": [0, 0, 1, 0], "live": [0.5, 0, 1, 0]}]},
			{"uv": [{"mode": 0, "cols": 0, "init": [0, 0, 1, 0], "live": [0.75, 0, 1, 0]}, {"mode": 1, "cols": 8, "init": [0, 0, 1, 0], "live": [9, 0, 1, 0]}]}]
	var init := PackedFloat32Array([0, 0, 1, 0])
	check(RenderState._live_of(models, "uv", init, 0, 0, 0)[0] == 0.5 and RenderState._live_of(models, "uv", init, 1, 0, 0)[0] == 0.75,
			"two models with one record: the side's own")
	check(RenderState._live_of(models, "uv", init, 0, 1, 8)[0] == 9.0, "the record of its mode and columns, one model's for either side")
