extends SceneTree
## GammaFrame (docs/05 3.5 "The frame buffer's values"): the port's shaders write the GS's values and the frame is decoded once
## after the transparent pass.  Regression: every shader decoded its own colour (srgb_to_linear, source_color textures), so
## Godot's blends mixed linear values where the GS mixes the frame buffer's 8-bit ones (a blended layer over a dark pixel came
## out brighter than the game's, save state 750's P2).

const DIRS := ["res://engine", "res://viewer", "res://game", "res://select"]
const SHADER_KINDS := ["shader_type spatial", "shader_type sky"]

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", what)


func _initialize() -> void:
	_decode()
	_compositor()
	_shaders()
	if failures:
		print("FAILED (%d)" % failures)
		quit(1)
	else:
		print("OK")
		quit(0)


func _decode() -> void:
	check(GammaFrame.decode(0.0) == 0.0 and GammaFrame.decode(1.0) == 1.0, "0 and 1 stay")
	check(is_equal_approx(GammaFrame.decode(0.5), 0.21404114), "0.5 -> 0.214 (sRGB)")
	check(is_equal_approx(GammaFrame.decode(0.02), 0.02 / 12.92), "the linear segment")
	check(GammaFrame.decode(1.5) == 1.0 and GammaFrame.decode(-0.25) == 0.0, "clamped to the frame buffer's 0 .. 255")
	# the GLSL decodes like decode(): the same constants
	check(GammaFrame.GLSL.contains("pow((g + vec3(0.055)) / 1.055, vec3(2.4))") and GammaFrame.GLSL.contains("g / 12.92")
			and GammaFrame.GLSL.contains("lessThan(g, vec3(0.04045))"), "the compute shader's curve")
	check(GammaFrame.GLSL.contains("clamp(c.rgb, vec3(0.0), vec3(1.0))"), "the compute shader clamps first")


func _compositor() -> void:
	var cam := Camera3D.new()
	GammaFrame.attach(cam)
	var effects: Array = cam.compositor.compositor_effects if cam.compositor else []
	check(effects.size() == 1 and effects[0] is GammaFrame, "attach: one GammaFrame")
	check(effects.size() == 1 and (effects[0] as CompositorEffect).effect_callback_type
			== CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, "after the transparent pass")
	# a screen filter goes before the decoding (it mixes the GS's values); regression: the viewer's haze stages replaced the
	# compositor and their frame was never decoded
	var haze := StageHaze.new()
	GammaFrame.add_before(cam, haze)
	effects = cam.compositor.compositor_effects
	check(effects.size() == 2 and effects[0] == haze and effects[1] is GammaFrame, "add_before: the filter, then GammaFrame")
	# the decoding alone (the viewer's VS draw mode): the same GammaFrame, the filter left out, the camera's compositor untouched;
	# regression: the VS draw mode took the whole compositor off and its frame was never decoded
	var decode: Compositor = GammaFrame.decoding(cam.compositor)
	var kept: Array = decode.compositor_effects if decode else []
	check(kept.size() == 1 and kept[0] == effects[1], "decoding: the camera's own GammaFrame alone")
	check(cam.compositor.compositor_effects.size() == 2, "decoding leaves the compositor it reads as it was")
	check(GammaFrame.decoding(null) == null, "decoding of no compositor: none")
	GammaFrame.remove(cam, haze)
	effects = cam.compositor.compositor_effects
	check(effects.size() == 1 and effects[0] is GammaFrame, "remove: GammaFrame alone again")
	var bare := Camera3D.new()                    # --light=off: no decoding, the filter alone
	GammaFrame.add_before(bare, haze)
	var alone: Array = bare.compositor.compositor_effects if bare.compositor else []
	check(alone.size() == 1 and alone[0] == haze, "add_before on a camera without GammaFrame: the filter alone")
	check(GammaFrame.decoding(bare.compositor) == null, "decoding of a compositor without GammaFrame: none")
	bare.free()
	cam.free()


## Every spatial / sky shader of the port writes the frame buffer's values: no texture decoded (source_color), no colour
## decoded or encoded in the shader; and no Godot material outside the viewer's debug ruler (its 0 / 1 colours decode to
## themselves).  The exceptions are the two shaders of the viewer's --light=off alone, whose camera has no GammaFrame:
## FighterLight.UNLIT_BILLBOARD_SHADER (the billboard draws' material) and StageMips.GODOT_SHADER (Godot's material at the GS's
## mip level: the stage's and the fighters' mip-mapped materials); they decode their texture as the Godot materials they are
## drawn with.  StageTex.LINEAR_GLSL, which converts the env passes' result, goes into the --light=off shaders alone (test_stage_tex.gd).
func _shaders() -> void:
	var count := 0
	for dir in DIRS:
		for f in _scripts(dir):
			var text := FileAccess.get_file_as_string(f)
			var blocks := text.split('"""')
			for i in range(1, blocks.size(), 2):
				var code: String = blocks[i]
				if not SHADER_KINDS.any(func(k: String) -> bool: return code.contains(k)):
					continue
				count += 1
				if code in [FighterLight.UNLIT_BILLBOARD_SHADER, StageMips.GODOT_SHADER]:   # --light=off alone, whose camera
					continue                     # has no GammaFrame (viewer.gd): linear values, as Godot's materials there
				check(not code.contains("source_color"), "%s: a shader decodes a texture or colour (source_color)" % f)
				check(not code.contains("srgb_to_linear") and not code.contains("linear_to_srgb"),
						"%s: a shader converts its colour" % f)
			if dir != "res://viewer":
				check(not text.contains("StandardMaterial3D.new()"), "%s: a Godot material (linear values)" % f)
	check(count >= 14, "the shaders scanned (%d)" % count)
	# the exempt ones decode as Godot's materials (texture and colour; the vertex colour on BaseMaterial3D's curve where the
	# material says sRGB), the lit ones in their place nothing
	for code: String in [FighterLight.UNLIT_BILLBOARD_SHADER, StageMips.GODOT_SHADER]:
		check(code.contains("sampler2D tex : source_color") and code.contains("vec4 albedo : source_color"),
				"a --light=off shader decodes its texture and colour as Godot's materials")
	var g := StageMips.GODOT_SHADER
	check(g.contains("pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4))") and g.contains("COLOR.rgb * (1.0 / 12.92)")
			and g.contains("lessThan(COLOR.rgb, vec3(0.04045))"), "GODOT_SHADER: BaseMaterial3D's sRGB vertex colour")
	check(not FighterLight.SHADER.contains("source_color") and not StageShade.SHADER.contains("source_color"),
			"the lit shaders decode nothing")


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	return out
