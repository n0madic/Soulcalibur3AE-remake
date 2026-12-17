extends SceneTree
## StageGlow's passes on the GPU (remake/engine/stage_glow.gd, docs/formats/stage-geometry.md 3.1 "Screen filters", type 1),
## drawn (run with a display, not headless):
##   SC3_GLOW_RENDER=<absolute dir> /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_glow.gd
## A 640 x 448 frame of the synthetic pattern of tools/glow_capture.py (`pattern`: GS values written as value / 255 by an
## unshaded shader at each pixel) goes through StageGlow and GammaFrame for each case of CASES; the frames are written as
## <dir>/glow_<name>.png (8-bit: the GS values after the decoding and Godot's encoding).  tools/test_glow_capture.py
## (`SC3_GLOW_RENDER=<dir>`) compares them with the packet's model `glow_capture.run`, which the game's frames were checked with.
## The same for StageHaze (type 2) on HAZE_CASES with a fixed grid (`haze_offset`, no step): <dir>/haze_<name>.png against
## `glow_capture.haze` on FUN_00173750's packet of that grid.

const SIZE := Vector2i(640, 448)          # the game's frame: StageGlow's scene grid is the port's frame itself
## [name, cfg (FIX, AREF, mode, passes), params (hue, saturation, value)]: the records of 0014, 0054, 0291 and 0428
const CASES := [
	["add", [60, 0, 72, 2], [0.6, 0.6, 1.0]],
	["mix", [50, 0, 68, 0], [0.0, 0.0, 1.0]],
	["wide", [128, 0, 72, 5], [0.9, 0.3, 1.0]],
	["masked", [128, 250, 72, 2], [0.0, 0.0, 1.0]],
]
## [name, cfg (FIX, mode, columns, rows)]: the layouts of 0310 and 0324
const HAZE_CASES := [
	["tall", [38, 68, 11, 29]],
	["wide", [100, 68, 21, 15]],
]
const PATTERN := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, fog_disabled;
void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.5, 1.0);
}
void fragment() {
	ivec2 p = ivec2(FRAGCOORD.xy);
	int r = (p.x * 7 + p.y * 13) & 255;
	int g = ((p.x * 3) ^ (p.y * 5)) & 255;
	int b = ((p.x + p.y) * 9) & 255;
	ALBEDO = vec3(float(r), float(g), float(b)) / 255.0;
}
"""


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := OS.get_environment("SC3_GLOW_RENDER")
	if DisplayServer.get_name() == "headless" or out == "":
		print("render_glow: needs a display and SC3_GLOW_RENDER=<dir>")
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(out)
	var failed := 0
	var shots := []
	for c in CASES:
		shots.append(["glow_%s.png" % c[0], StageGlow.from_filters([{"type": StageGlow.GLOW, "cfg": c[1], "params": c[2]}])])
	for c in HAZE_CASES:
		var h := StageHaze.from_filters([{"type": StageHaze.HAZE, "cfg": c[1], "params": [0.0, 0.0, 0.0, 0.0, 0.0]}])
		for j in h.rows:
			for i in h.cols:
				var o := haze_offset(i, j)
				h.grid[(j * h.cols + i) * 2] = o.x
				h.grid[(j * h.cols + i) * 2 + 1] = o.y
		h.publish()                                     # the grid written here, not by a step
		shots.append(["haze_%s.png" % c[0], h])
	for shot in shots:
		var im := await _frame(shot[1])
		var path := out.path_join(shot[0])
		if im == null or im.save_png(path) != OK:
			failed += 1
			print("FAIL: ", shot[0])
		else:
			print("wrote ", path)
	quit(1 if failed else 0)


## The haze cases' node offsets (S, T in the 1024 x 512 texture's units; tools/test_glow_capture.py `haze_offsets`).
static func haze_offset(i: int, j: int) -> Vector2:
	return Vector2(0.004 * ((i * 7 + j * 3) % 5 - 2), 0.003 * ((i * 5 + j * 11) % 7 - 3))


func _frame(effect: CompositorEffect) -> Image:
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.mesh_lod_threshold = 0.0                      # every model whole, as the root viewport (project.godot)
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	vp.add_child(cam)
	GammaFrame.attach(cam)
	GammaFrame.add_before(cam, effect)
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.extra_cull_margin = 16384.0
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PATTERN
	sm.shader = sh
	quad.material_override = sm
	quad.position = Vector3(0, 0, -1)
	vp.add_child(quad)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	root.remove_child(vp)
	vp.queue_free()
	return im
