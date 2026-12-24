class_name GammaFrame
extends CompositorEffect
## The frame buffer in the GS's values (docs/05 3.5 "The frame buffer's values"): the GS blends the 8-bit values its draws
## write, which the screen shows as they are (gamma-encoded), so every spatial shader of the port writes its colour as the GS's
## value / 255 (`ALBEDO = c`, textures sampled without source_color) and Godot's blends mix the values the GS mixes; this
## effect, after the transparent pass, clamps the colour buffer to the frame buffer's 0 .. 255, cuts it to its 8 bits (the shift of
## a mix, ((Cs - Cd) As >> 7) + Cd, which Godot's blend leaves a fraction of) and decodes it once (srgb_to_linear) for Godot's linear output, which encodes it back for the screen.  Each 3D viewport's camera carries it
## (`attach`); without a rendering device (headless) it does nothing, and off the headless runs it reports that (RenderCheck).

const GLSL := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(push_constant, std430) uniform Params {
	vec2 size;
	vec2 pad;
} params;

void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= int(params.size.x) || p.y >= int(params.size.y)) {
		return;
	}
	vec4 c = imageLoad(color_image, p);
	vec3 g = floor(clamp(c.rgb, vec3(0.0), vec3(1.0)) * (255.0 + %.1f) + 0.01) / 255.0;
	c.rgb = mix(pow((g + vec3(0.055)) / 1.055, vec3(2.4)), g / 12.92, lessThan(g, vec3(0.04045)));
	imageStore(color_image, p, c);
}
""" % BYTE_SLACK
## What two draws lose of a byte in the frame's half floats, of the colour's own size in levels: up to an eighth of a level each at
## 0.5, cut toward zero.  So a mix whose fraction is that near the next level shows it instead.
const BYTE_SLACK := 0.4
const GROUP := 8

var rd: RenderingDevice
var shader: RID
var pipeline: RID


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	RenderingServer.call_on_render_thread(_build)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		release([shader])                   # the pipeline goes with its shader


## Free a compositor effect's rendering-device objects `rids` (the valid ones) on the render thread, the only one that may
## free them: the effect itself is deleted on the main thread, which is another one under `--render-thread separate`.  The
## call carries the RIDs alone, as the effect is gone when a render thread apart runs it.  Regression: the effects freed
## them in their own NOTIFICATION_PREDELETE, where the device refused ("free_rid can only be called from the render
## thread") and they leaked at the exit.
static func release(rids: Array) -> void:
	var live := rids.filter(func(r: RID) -> bool: return r.is_valid())
	if not live.is_empty():
		RenderingServer.call_on_render_thread(GammaFrame._free.bind(live))


static func _free(rids: Array) -> void:
	var device := RenderingServer.get_rendering_device()
	if device:
		for r: RID in rids:
			device.free_rid(r)


func _build() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		RenderCheck.fail("no rendering device")
		return
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = GLSL
	var spirv := rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		RenderCheck.fail("GammaFrame: %s" % spirv.compile_error_compute)
		return
	shader = rd.shader_create_from_spirv(spirv)
	pipeline = rd.compute_pipeline_create(shader)
	if not pipeline.is_valid():
		RenderCheck.fail("GammaFrame: no compute pipeline")


func _render_callback(type: int, render_data: RenderData) -> void:
	if rd == null or not pipeline.is_valid() or type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT:
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	var push := PackedFloat32Array([size.x, size.y, 0.0, 0.0]).to_byte_array()
	for view in buffers.get_view_count():
		var image := RDUniform.new()
		image.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		image.binding = 0
		image.add_id(buffers.get_color_layer(view))
		var uniforms := UniformSetCacheRD.get_cache(shader, 0, [image])
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list, pipeline)
		rd.compute_list_bind_uniform_set(list, uniforms, 0)
		rd.compute_list_set_push_constant(list, push, push.size())
		rd.compute_list_dispatch(list, (size.x - 1) / GROUP + 1, (size.y - 1) / GROUP + 1, 1)
		rd.compute_list_end()


## A compositor holding this effect, for a Camera3D (`Camera3D.compositor`) or a WorldEnvironment.
static func compositor() -> Compositor:
	var c := Compositor.new()
	c.compositor_effects = [GammaFrame.new()]
	return c


## Give `cam` the decoding compositor (every camera that draws the port's shaders).
static func attach(cam: Camera3D) -> void:
	cam.compositor = compositor()


## Put `effect` (a screen filter on the frame buffer: StageHaze) into `cam`'s compositor before the decoding, so that it mixes
## the GS's values as the game's filter does; a camera without GammaFrame gets it alone.
## Regression: the viewer gave the haze stages' camera a compositor of the haze alone, and their frame was never decoded.
static func add_before(cam: Camera3D, effect: CompositorEffect) -> void:
	var c := cam.compositor if cam.compositor else Compositor.new()
	var list: Array[CompositorEffect] = c.compositor_effects.duplicate()
	var at := list.find_custom(func(e: CompositorEffect) -> bool: return e is GammaFrame)
	list.insert(at if at >= 0 else list.size(), effect)
	c.compositor_effects = list
	cam.compositor = c


## The decoding of compositor `c` alone: a compositor of its GammaFrame (the same effect), its screen filters (StageGlow,
## StageHaze) left out; null without a compositor or a GammaFrame in it.  For a view drawn without the stage's
## filters, the viewer's VS draw mode.
static func decoding(c: Compositor) -> Compositor:
	if c == null:
		return null
	var list: Array[CompositorEffect] = []
	for e in c.compositor_effects:
		if e is GammaFrame:
			list.append(e)
	if list.is_empty():
		return null
	var out := Compositor.new()
	out.compositor_effects = list
	return out


## Take `effect` out of `cam`'s compositor again (a stage that goes: the select's previewed stage).
static func remove(cam: Camera3D, effect: CompositorEffect) -> void:
	if cam.compositor == null:
		return
	var list: Array[CompositorEffect] = []
	for e in cam.compositor.compositor_effects:
		if e != effect:
			list.append(e)
	cam.compositor.compositor_effects = list


## The decoding a pixel takes (the GLSL's), for tests and the CPU side: the GS value `g` (0 .. 1, clamped, cut to 8 bits) -> linear.
static func decode(g: float) -> float:
	g = floorf(clampf(g, 0.0, 1.0) * (255.0 + BYTE_SLACK) + 0.01) / 255.0
	return g / 12.92 if g < 0.04045 else pow((g + 0.055) / 1.055, 2.4)
