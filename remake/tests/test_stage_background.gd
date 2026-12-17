extends SceneTree
## StageBackground (remake/engine/stage_background.gd): the frame's two colours from the light table and their split line.

var failed := 0


func _init() -> void:
	_colours()
	_rgbaq()
	_split()
	_single_fill()
	_environment()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


func near(a: Color, b: Color, eps := 1e-3) -> bool:
	return absf(a.r - b.r) < eps and absf(a.g - b.g) < eps and absf(a.b - b.b) < eps


## A light table with 0102's background words (+0x1650: HSV above, +0x165c: HSV below, +0x1668: the height, +0x166c: the
## split's flag 1).
static func table_0102() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x1680)
	var w := [4.4045, 0.41, 0.2, 5.63, 0.44, 0.27, 999.9996]
	for i in w.size():
		t.encode_float(StageBackground.ABOVE + 4 * i, w[i])
	t[StageBackground.FLAG] = 1
	return t


## 0014's words: flag 0, HSV (4.11, 0.74, 0.14) above, black below, height 0 (40 of the 65 stages' tables have flag 0, 21 of
## them a colour above).
static func table_0014() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x1680)
	var w := [4.11, 0.74, 0.14]
	for i in w.size():
		t.encode_float(StageBackground.ABOVE + 4 * i, w[i])
	return t


func _colours() -> void:
	# PCSX2x6 (B03, a forced 0102 bout): the render setup holds (0.1512, 0.118, 0.2) at +0x90 and (0.27, 0.1512, 0.1952) at +0x80;
	# the frame under the horizon shows (69, 40, 50) of 255 with the sky and the sea zeroed (the port drew black there)
	var b := StageBackground.new(table_0102())
	check(near(b.above, Color(0.1512, 0.118, 0.2)), "0102 above: hue 4.4045 (%s)" % b.above)
	check(near(b.below, Color(0.27, 0.1512, 0.1952)), "0102 below: hue 5.63 (%s)" % b.below)
	check(is_equal_approx(b.height, 999.9996), "0102 height")
	var none := StageBackground.new(PackedByteArray())
	check(none.above == Color.BLACK and none.below == Color.BLACK, "no table: black")
	var path := "res://assets/stage_0102.glb"
	if ResourceLoader.exists(path):
		var scene := (load(path) as PackedScene).instantiate()
		var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
		var tab: String = root.get_meta("extras", {}).get("sc3_lights", {}).get("table", "")
		var real := StageBackground.new(Marshalls.base64_to_raw(tab))
		check(near(real.below, Color(0.27, 0.1512, 0.1952)), "stage_0102.glb: the exported light table's colour below (%s)" % real.below)
		scene.free()


## Regression (2026-11-28): the port wrote the colours' floats (0102 below 68.85 of 255); the game packs RGBAQ by VMULi 255
## and VFTOI0 (FUN_0011aa20), truncating: PCSX2x6 state 198's 32-bit scene buffer FBP 0 is filled with (68, 38, 49).
func _rgbaq() -> void:
	var b := StageBackground.new(table_0102())
	var below := StageBackground.gs(b.below) * 255.0
	check(below.is_equal_approx(Vector3(68.0, 38.0, 49.0)), "0102 below fills (68, 38, 49), truncated (%s)" % below)
	var above := StageBackground.gs(b.above) * 255.0
	check(above.is_equal_approx(Vector3(38.0, 30.0, 51.0)), "0102 above: (38, 30, 51), truncated (%s)" % above)
	var c := b.colour(Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.0)), Vector3(0.0, -0.5, -1.0).normalized())
	check(is_equal_approx(c.r * 255.0, 68.0) and is_equal_approx(c.g * 255.0, 38.0), "colour() gives the GS values (%s)" % c)
	check(StageBackground.gs(Color(1.0, 0.0, 0.5)).is_equal_approx(Vector3(1.0, 0.0, 127.0 / 255.0)), "1.0 stays 255, 0.5 -> 127")


func _split() -> void:
	var b := StageBackground.new(table_0102())
	var cam := Transform3D(Basis(Vector3.UP, 0.5), Vector3(1.0, 3.0, 2.0))
	var s := b.split(cam)
	check((s[0] as Vector3).is_equal_approx(Vector3(-sin(0.5), 0.0, -cos(0.5))), "the flat view direction (%s)" % s[0])
	check(is_equal_approx(s[1], (999.9996 - 3.0) / 10000.0), "the rise of the line at 10000 ahead")
	var down := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3.ZERO)       # looking straight down: no flat direction
	check((b.split(down)[0] as Vector3).length() > 0.99, "a vertical camera keeps a direction")


func _single_fill() -> void:
	# A10 FUN_0012c718: the setup's +0x70 (= +0x74, the table's flag != 0: FUN_0012ad00 / FUN_00252560) clear, the frame gets
	# one fill of +0x90 (FUN_0013b9f8), the colour above, everywhere; the 0102 states read +0x70 = 1 and the split fill, the
	# eighteen others +0x70 = 0 (their stages' colours black) [C code + state, 2026-11-28]
	var split := StageBackground.new(table_0102())
	var single := StageBackground.new(table_0014())
	check(split.split_on and not single.split_on, "the flag +0x166c switches the split")
	var cam := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.0))
	var down := Vector3(0.0, -0.5, -1.0).normalized()
	var up := Vector3(0.0, 0.5, -1.0).normalized()
	var gs := func(c: Color) -> Color:
		var v := StageBackground.gs(c)
		return Color(v.x, v.y, v.z)
	check(split.colour(cam, down) == gs.call(split.below) and split.colour(cam, up) == gs.call(split.above), "split: below under the line, above over it")
	check(single.colour(cam, down) == gs.call(single.above) and single.colour(cam, up) == gs.call(single.above),
			"flag 0: the colour above everywhere (%s)" % single.colour(cam, down))
	check(single.above.b > 0.1 and single.below == Color.BLACK, "0014: a colour above, black below (the port drew the black under the line)")
	var env := Environment.new()
	single.bind(env)
	check(single.material.get_shader_parameter("split_on") == false, "the sky shader takes the switch")
	var u := split.uniforms()
	check(u.bg_on and u.bg_split and is_equal_approx(u.bg_height, 999.9996) and (u.bg_below as Vector3).is_equal_approx(StageBackground.gs(split.below)),
			"the spatial uniforms (%s)" % u)
	var sh := Shader.new()
	sh.code = "shader_type spatial;\n" + StageBackground.GLSL + "void fragment() { ALBEDO = frame_background(vec3(0.0, -1.0, 0.0), vec3(0.0), vec3(0.0, 0.0, -1.0)); }\n"
	check(sh.get_shader_uniform_list().size() == 5, "GLSL declares its five uniforms (%d)" % sh.get_shader_uniform_list().size())
	for stage in [["0102", true], ["0014", false]]:
		var path := "res://assets/stage_%s.glb" % stage[0]
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
		var tab: String = root.get_meta("extras", {}).get("sc3_lights", {}).get("table", "")
		check(StageBackground.new(Marshalls.base64_to_raw(tab)).split_on == stage[1], "stage_%s.glb: the split %s" % stage)
		scene.free()


func _environment() -> void:
	var env := Environment.new()
	var b := StageBackground.new(table_0102())
	b.bind(env)
	check(env.background_mode == Environment.BG_SKY and env.sky != null and env.sky.sky_material == b.material, "the background is the sky")
	check(env.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED, "no reflected light from it")
	# a Color uniform would reach the shader decoded from sRGB, then GammaFrame decodes the frame again: 0102's (69, 40, 50)
	# showed as (15, 5, 8) (a PCSX2 state of the attract's ranking, 2026-11-28)
	var below: Variant = b.material.get_shader_parameter("below")
	check(below is Vector3 and (below as Vector3).is_equal_approx(StageBackground.gs(b.below)), "the colours go in as GS values (%s)" % below)
	check(b.material.get_shader_parameter("above") is Vector3, "the colour above too")
	b.update(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	check(is_equal_approx(b.material.get_shader_parameter("rise"), (999.9996 - 1.0) / 10000.0), "update follows the camera")
