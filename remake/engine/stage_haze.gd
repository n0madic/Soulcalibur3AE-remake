class_name StageHaze
extends CompositorEffect
## Screen filter type 2 of node record kind 6 (docs/formats/stage-geometry.md 3.1; A10 FUN_00174ba0 -> FUN_001749b0, grid
## FUN_00173418, rebuilt every frame by FUN_00173750 into three buffers): a grid of `cols` x `rows` offsets over the 640 x 448
## frame. Every frame each node takes `v x p0 + (the node below) x p1` (with probability p3 a spark adds `below x p4`), and the row
## under the last one gets new random offsets `(r - 0.5) p2 x (0.625, 0.875)` (texture units of the 1024 x 512 frame copy); the
## frame is then drawn as `cols - 1` triangle strips ((i, 0), (i + 1, 0), (i, 1), (i + 1, 1), ...: each cell split from its top
## right to its bottom left corner, S and T linear in each triangle, the pixel at its integer position, bilinear) into the copy
## FBP 0x162 and mixed back over the frame (a copy at the texel centres, MODULATE by the colour `min(128 hsv(params[5..7]), 255)`,
## white on all four stages, ALPHA from cfg[1] (0x44 -> (Cs - Cd) FIX + Cd), FIX = cfg[0]): a shimmer rising from the bottom of
## the screen (0310, 0324, 0331, 0400).  Equal to the game's pictures pixel for pixel within the 16-bit picture's step
## (tools/glow_capture.py `compare_haze`, docs/formats/stage-geometry.md 3.1 type 2).
## Port: the grid runs on the CPU (`step`) on the EE's FPU (mul.s rounds toward zero, add.s as StageAnim.fpu_add) and on the
## game's one libc `rand` state (FUN_00154d30 for the source row, FUN_00154740 for the spark test while p3 > 0): `share` puts
## it on the bout's generator, the one the other ported callers draw from.  [C: the captured grid frame by frame, each frame's
## source row a run of the game's one rand sequence between two frames' states, the step bit for bit, glow_capture.py
## `check_grid`, tests/test_stage_filter.gd with SC3_HAZE_GRID]  Two compute passes after the transparent objects run the
## packets in the GS's integers: the port's frame is put on the game's 640 x 448 grid as the
## glow's is (StageGlow.GS_GLSL `grid_value`), then each port pixel at its place on that grid takes S and T of the GS pixel there
## (the offsets interpolated in the strips' triangles, + its texel's centre) in 1/16 texel, the GS's bilinear sample of the grid
## (`gs_sample`), MODULATE by the colour (Ct x Cv >> 7) and ALPHA_2 over its own value (`gs_blend`): equal to
## `glow_capture.haze` on a 640 x 448 frame (tests/render_glow.gd, tools/test_glow_capture.py with SC3_GLOW_RENDER).

const HAZE := 2
const MODE_MIX := 0x44
const FULL_ALPHA := 0x80
const SPARK_SCALE := 2147483520.0       # FUN_00173750: rand < p3 x 0x4effffff (2.1474835e+09, the float below 2^31)
const SOURCE_U := 0.625                 # the source row's (r - 0.5) p2 x these: S and T of the 1024 x 512 copy
const SOURCE_V := 0.875
const FRAME := Vector2i(640, 448)       # the GS's frame: the strips' grid spans it
const WARP_TEX := Vector2(1024, 512)    # S and T are in the frame copy's texture units (TW / TH)
enum { PASS_GRID, PASS_WARP }
const SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(rgba16f, set = 0, binding = 1) uniform image2D grid_image;
layout(set = 0, binding = 2) uniform sampler2D offset_tex;
layout(push_constant, std430) uniform Params {
	ivec2 size;         // the port's frame
	ivec2 grid;         // columns, rows
	ivec4 tint;         // the mix's vertex colour (RGBAQ bytes)
	int fix;            // ALPHA_2's FIX
	int mode;           // cfg[1]
	int pass;           // 0 the scene grid, 1 the warp and mix
	int pad;
} p;

const ivec2 FRAME = ivec2(640, 448);
const vec2 WARP_TEX = vec2(1024.0, 512.0);

ivec4 fetch(ivec2 t) {
	return ivec4(imageLoad(grid_image, clamp(t, ivec2(0), FRAME - 1)));
}

vec4 port_load(ivec2 t) {
	return imageLoad(color_image, clamp(t, ivec2(0), p.size - 1));
}
//GS_GLSL

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (p.pass == 0) {
		if (px.x < FRAME.x && px.y < FRAME.y) {
			imageStore(grid_image, px, vec4(grid_value(grid_point(px, p.size, FRAME)), 255.0));
		}
		return;
	}
	if (px.x >= p.size.x || px.y >= p.size.y) {
		return;
	}
	// the GS pixel at the port pixel's place on the game's grid (its integer position), in cells of the strips' grid
	vec2 g = grid_point(px, FRAME, p.size);
	vec2 c = clamp(g, vec2(0.0), vec2(FRAME) - 1.0) / vec2(FRAME) * vec2(p.grid - 1);
	ivec2 ij = min(ivec2(c), p.grid - 2);
	vec2 f = c - vec2(ij);
	vec2 a00 = texelFetch(offset_tex, ij, 0).xy;
	vec2 a10 = texelFetch(offset_tex, ij + ivec2(1, 0), 0).xy;
	vec2 a01 = texelFetch(offset_tex, ij + ivec2(0, 1), 0).xy;
	vec2 a11 = texelFetch(offset_tex, ij + ivec2(1, 1), 0).xy;
	// FUN_00173750's triangles: (i, j), (i + 1, j), (i, j + 1) and (i + 1, j), (i, j + 1), (i + 1, j + 1)
	vec2 off = f.x + f.y <= 1.0 ? a00 + f.x * (a10 - a00) + f.y * (a01 - a00)
		: a11 + (1.0 - f.x) * (a01 - a11) + (1.0 - f.y) * (a10 - a11);
	// S / T: the pixel on its texel's centre (+ 1/2048, + 1/1024) and the offsets, in 1/16 texel
	vec2 uv16 = floor((g + 0.5 + off * WARP_TEX) * 16.0);
	ivec4 t = gs_sample(int(uv16.x), int(uv16.y));
	ivec3 cs = min((t.rgb * p.tint.rgb) >> 7, ivec3(255));
	vec4 d = imageLoad(color_image, px);
	imageStore(color_image, px, vec4(vec3(gs_blend(cs, gs_value(d.rgb), p.mode, p.fix)) / 255.0, d.a));
}
"""

var cols := 0
var rows := 0
var p := PackedFloat32Array([0, 0, 0, 0, 0])   # decay, feed from below, amplitude, spark chance, spark gain
var fix := FULL_ALPHA                   # ALPHA_2's FIX (cfg[0])
var mode := MODE_MIX                    # the mix's ALPHA (cfg[1])
var tint := PackedInt32Array([FULL_ALPHA, FULL_ALPHA, FULL_ALPHA, FULL_ALPHA])   # the mix's RGBAQ, FUN_0011aa20 of hsv(params[5..7])
var grid := PackedFloat32Array()        # (rows + 1) x cols x 2: the last row is the random source
var rng := GameRng.new()                # the libc rand state it draws from: its own until `share`
var _lock := Mutex.new()
var _published := PackedByteArray()     # the grid's rows the render thread draws (`publish`)
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _scene: RID                         # the port's frame on the game's 640 x 448 grid
var _offsets: RID
var _sampler: RID


## -> a StageHaze for the first type-2 record of `filters` (extras.sc3_stage_filter), or null.
static func from_filters(filters: Array, seed_value := 0) -> StageHaze:
	for f in filters:
		var cfg: Array = f.get("cfg", [])
		var prm: Array = f.get("params", [])
		if int(f.type) == HAZE and cfg.size() >= 4 and prm.size() >= 5:
			var h := StageHaze.new()
			h.setup(int(cfg[2]), int(cfg[3]), prm, int(cfg[0]), int(cfg[1]), seed_value)
			return h
	return null


func setup(c: int, r: int, prm: Array, fix_alpha: int, alpha_mode := MODE_MIX, seed_value := 0) -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	cols = maxi(c, 2)
	rows = maxi(r, 2)
	p = PackedFloat32Array([prm[0], prm[1], prm[2], prm[3], prm[4]])
	fix = fix_alpha
	mode = alpha_mode
	if prm.size() >= 8:
		tint = StageGlow.tint_bytes(prm[5], prm[6], prm[7])
	rng.srand(seed_value)
	_start()


## Draw from `shared` (the bout's generator, the one the game's every libc caller shares) from here on: the grid starts again
## on it (FUN_00173418 runs in the stage's load, on the game's one state).
func share(shared: GameRng) -> void:
	rng = shared
	_start()


## FUN_00173418: the source row, then row rows-1-j = source x p1^(2^j) (each product and the square on the EE's FPU).
func _start() -> void:
	grid.resize((rows + 1) * cols * 2)
	_source()
	var k := p[1]
	for j in rows:
		var r_ := rows - 1 - j
		for i in cols:
			grid[(r_ * cols + i) * 2] = StageAnim.chop(grid[(rows * cols + i) * 2] * k)
			grid[(r_ * cols + i) * 2 + 1] = StageAnim.chop(grid[(rows * cols + i) * 2 + 1] * k)
		k = StageAnim.chop(k * k)
	publish()


## The source row: FUN_00154d30's floats, two a column, `((r - 0.5) p2) x 0.625 / 0.875` (sub.s, mul.s, mul.s).
func _source() -> void:
	for i in cols:
		grid[(rows * cols + i) * 2] = StageAnim.chop(StageAnim.chop(StageAnim.fpu_add(rng.libc_float(), -0.5) * p[2]) * SOURCE_U)
		grid[(rows * cols + i) * 2 + 1] = StageAnim.chop(StageAnim.chop(StageAnim.fpu_add(rng.libc_float(), -0.5) * p[2]) * SOURCE_V)


## FUN_00173750: one frame of the grid, top to bottom (the node below still last frame's), `v p0 + below p1` as mul.s, mul.s,
## add.s; FUN_00154740's integer draw tests each node's spark only while p3 > 0.
func step() -> void:
	var spark := StageAnim.chop(p[3] * SPARK_SCALE)
	for r in rows:
		for i in cols:
			var a := (r * cols + i) * 2
			var b := ((r + 1) * cols + i) * 2
			grid[a] = StageAnim.fpu_add(StageAnim.chop(grid[a] * p[0]), StageAnim.chop(grid[b] * p[1]))
			grid[a + 1] = StageAnim.fpu_add(StageAnim.chop(grid[a + 1] * p[0]), StageAnim.chop(grid[b + 1] * p[1]))
			if p[3] > 0.0 and float(rng.rand()) < spark:
				grid[a] = StageAnim.fpu_add(grid[a], StageAnim.chop(grid[b] * p[4]))
				grid[a + 1] = StageAnim.fpu_add(grid[a + 1], StageAnim.chop(grid[b + 1] * p[4]))
	_source()
	publish()


## Hand the grid's rows (without the source row) to the picture: a copy the render callback takes whole, as with the render
## thread apart (`--render-thread separate`) it runs while the main thread steps the grid.  `_start` and `step` end with it; a
## caller that writes `grid` itself (the tests' fixed grids) calls it.  Before, the callback read `grid` itself: a race with
## the step under a render thread apart (found in the code; no torn picture was caught).
func publish() -> void:
	var bytes := grid.slice(0, rows * cols * 2).to_byte_array()
	_lock.lock()
	_published = bytes
	_lock.unlock()


## The rows last handed over (`publish`).
func published() -> PackedByteArray:
	_lock.lock()
	var bytes := _published
	_lock.unlock()
	return bytes


func _render_callback(_type: int, data: RenderData) -> void:
	var offsets := published()
	if _rd == null:
		_rd = RenderingServer.get_rendering_device()
		if _rd == null:
			RenderCheck.fail("no rendering device")
			return
		var src := RDShaderSource.new()
		src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
		src.source_compute = SHADER.replace("//GS_GLSL", StageGlow.GS_GLSL)
		var spirv := _rd.shader_compile_spirv_from_source(src)
		if spirv.compile_error_compute != "":
			RenderCheck.fail("StageHaze shader: " + spirv.compile_error_compute)
			return
		_shader = _rd.shader_create_from_spirv(spirv)
		_pipeline = _rd.compute_pipeline_create(_shader)
		if not _pipeline.is_valid():
			RenderCheck.fail("StageHaze: no compute pipeline")
		var ss := RDSamplerState.new()
		ss.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
		ss.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
		_sampler = _rd.sampler_create(ss)
		var gf := RDTextureFormat.new()
		gf.format = RenderingDevice.DATA_FORMAT_R32G32_SFLOAT
		gf.width = cols
		gf.height = rows
		gf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		_offsets = _rd.texture_create(gf, RDTextureView.new(), [offsets])
		var sf := RDTextureFormat.new()
		sf.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		sf.width = FRAME.x
		sf.height = FRAME.y
		sf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		_scene = _rd.texture_create(sf, RDTextureView.new())
	if not _pipeline.is_valid():
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	_rd.texture_update(_offsets, 0, offsets)
	for view in buffers.get_view_count():
		var u0 := RDUniform.new()
		u0.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u0.binding = 0
		u0.add_id(buffers.get_color_layer(view))
		var u1 := RDUniform.new()
		u1.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u1.binding = 1
		u1.add_id(_scene)
		var u2 := RDUniform.new()
		u2.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u2.binding = 2
		u2.add_id(_sampler)
		u2.add_id(_offsets)
		var set := UniformSetCacheRD.get_cache(_shader, 0, [u0, u1, u2])
		for pass_ in [PASS_GRID, PASS_WARP]:
			var at := FRAME if pass_ == PASS_GRID else size
			var pc := PackedInt32Array([size.x, size.y, cols, rows, tint[0], tint[1], tint[2], tint[3],
					fix, mode, pass_, 0]).to_byte_array()
			var list := _rd.compute_list_begin()
			_rd.compute_list_bind_compute_pipeline(list, _pipeline)
			_rd.compute_list_bind_uniform_set(list, set, 0)
			_rd.compute_list_set_push_constant(list, pc, pc.size())
			_rd.compute_list_dispatch(list, (at.x + 7) / 8, (at.y + 7) / 8, 1)
			_rd.compute_list_end()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		GammaFrame.release([_scene, _offsets, _sampler, _shader])
