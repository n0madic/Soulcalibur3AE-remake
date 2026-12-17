class_name StageBackground
extends RefCounted
## The frame's background, the first draw of every frame (sc3_frame's own packet, A10 FUN_0012c718, before the model lists):
## sprites over the viewport at z 0 under TEST_1 0x30000 (z test ALWAYS, ZMSK 0), so they write the colour and reset the z buffer
## (docs/formats/stage-geometry.md 4.1 "Frame background").  With the render setup's +0x70 set (FUN_0012ad00 copies +0x74, the
## light table's flag +0x166c != 0, FUN_00252560) they are two colours split at a screen line (FUN_0012c868 -> FUN_0012b858):
## the colour of the setup +0x90 above it and +0x80 below (x the setup's +0x7c = 1.0, x 255 truncated into RGBAQ); with it clear one fill
## of +0x90 (FUN_0013b9f8).  The line is the image of the horizontal line at the height +0x78, 10000 units ahead of the camera
## along its horizontal direction (the camera position with y := the height, plus 10000 x the flat view direction; its slope
## from the camera's roll).  FUN_00252560 / FUN_002524a0 fill both colours at the stage load from the light table (chunk 2 of
## the a4 file, `extras.sc3_lights.table`): FUN_0011aed0 (hue in sixths, saturation, value) of +0x1650 (above, +0x90) and
## +0x165c (below, +0x80), the height +0x1668.  The stage's sky planes hide the upper colour almost everywhere; the lower one
## is what the additive sea of 0102 (and the other water stages) is laid over.
## Port: a sky shader over every pixel: below when the split is on and the view ray's rise over its run along the flat view
## direction is under (height - camera y) / 10000.  The colours are GS values, written as the frame buffer's (GammaFrame).
## `GLSL` gives a spatial shader the same colour for a view ray (FighterLight: a section-0 blend over the frame background).

const ABOVE := 0x1650                   # light table: HSV of the colour above the line (render setup +0x90)
const BELOW := 0x165c                   # HSV of the colour below it (+0x80)
const HEIGHT := 0x1668                  # the line's height (+0x78)
const FLAG := 0x166c                    # the split's switch (u8: setup +0x74 = it != 0, copied to +0x70 every frame)
const AHEAD := 10000.0                  # FUN_0012b858: the line's distance in front of the camera (0x461c4000)
const SHADER := """
shader_type sky;
uniform vec3 above;
uniform vec3 below;
uniform bool split_on = false;
uniform vec3 flat_dir = vec3(0.0, 0.0, -1.0);
uniform float rise = 0.0;
void sky() {
	COLOR = split_on && EYEDIR.y < rise * dot(EYEDIR, flat_dir) ? below : above;
}
"""
## The background's colour of a world-space view ray `ray` from the eye `eye` looking along `forward` (uniforms(): the stage's
## values; without a background bg_on is false and the caller keeps its own colour).
const GLSL := """
uniform bool bg_on = false;
uniform vec3 bg_above;
uniform vec3 bg_below;
uniform bool bg_split = false;
uniform float bg_height = 0.0;
vec3 frame_background(vec3 ray, vec3 eye, vec3 forward) {
	vec3 flat_dir = vec3(forward.x, 0.0, forward.z);
	flat_dir = length(flat_dir) > 0.0 ? normalize(flat_dir) : vec3(0.0, 0.0, -1.0);
	float rise = (bg_height - eye.y) / 10000.0;
	return bg_split && ray.y < rise * dot(ray, flat_dir) ? bg_below : bg_above;
}
"""

var above := Color.BLACK
var below := Color.BLACK
var height := 0.0
var split_on := false                   # the setup's +0x70: two colours at the line, else one fill of `above`
var material: ShaderMaterial


## The colours, the height and the split from a light table (the raw bytes of `extras.sc3_lights.table`); black without one.
func _init(table: PackedByteArray) -> void:
	if table.size() < FLAG + 1:
		return
	above = hsv(table, ABOVE)
	below = hsv(table, BELOW)
	height = table.decode_float(HEIGHT)
	split_on = table[FLAG] != 0


## FUN_00252560: FUN_0011aed0 of the three floats at `o` (hue mod 6, RGB clamped to 0..1).
static func hsv(table: PackedByteArray, o: int) -> Color:
	var c := StageLights.hsv2rgb_clamped(Vector4(table.decode_float(o), table.decode_float(o + 4), table.decode_float(o + 8), 1.0))
	return Color(c.x, c.y, c.z)


## The flat view direction and the rise (height - camera y) / AHEAD of the split line for a camera.
func split(camera: Transform3D) -> Array:
	var f := -camera.basis.z
	var flat := Vector3(f.x, 0.0, f.z)
	flat = flat.normalized() if flat.length() > 0.0 else Vector3(0.0, 0.0, -1.0)
	return [flat, (height - camera.origin.y) / AHEAD]


## Draw the background as the environment's sky (no ambient or reflected light from it).
func bind(env: Environment) -> void:
	var sh := Shader.new()
	sh.code = SHADER
	material = ShaderMaterial.new()
	material.shader = sh
	# as Vector3: Godot turns a Color given to a vec3 uniform from sRGB into linear (with GammaFrame's decode the frame showed
	# 0102's (69, 40, 50) as (15, 5, 8)); the shader writes the GS values themselves
	material.set_shader_parameter("above", gs(above))
	material.set_shader_parameter("below", gs(below))
	material.set_shader_parameter("split_on", split_on)
	var sky := Sky.new()
	sky.sky_material = material
	sky.radiance_size = Sky.RADIANCE_SIZE_32           # no light comes from it; the radiance map follows the camera anyway
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED


## A colour's GS values as the shader takes them (a Vector3: no sRGB decoding on the way in): FUN_0011aa20 packs the RGBAQ
## colour with VMULi by 255 and VFTOI0, so each channel is c x 255 truncated toward zero (0102's below (0.27, 0.1512, 0.1952)
## fills (68, 38, 49), PCSX2x6 state 198's scene buffer; docs/formats/stage-geometry.md 4.1).
static func gs(c: Color) -> Vector3:
	return Vector3(floorf(c.r * 255.0), floorf(c.g * 255.0), floorf(c.b * 255.0)) / 255.0


## The uniforms of `GLSL` for this background.
func uniforms() -> Dictionary:
	return {bg_on = true, bg_above = gs(above), bg_below = gs(below), bg_split = split_on, bg_height = height}


## The background's colour (GS values) of the world-space view ray `ray` of a camera: `GLSL`'s frame_background on the CPU.
func colour(camera: Transform3D, ray: Vector3) -> Color:
	var s := split(camera)
	var v := gs(below if split_on and ray.y < float(s[1]) * ray.dot(s[0]) else above)
	return Color(v.x, v.y, v.z)


## Follow the camera (every frame).
func update(camera: Transform3D) -> void:
	if material == null:
		return
	var s := split(camera)
	material.set_shader_parameter("flat_dir", s[0])
	material.set_shader_parameter("rise", s[1])
