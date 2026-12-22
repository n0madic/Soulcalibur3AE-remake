class_name FrameWarpView
extends CanvasLayer
## Command 5015's lenses and rings (FrameWarp) over the 3D frame and under the HUD: their place in the game's frame, after every
## effect and the stage's glow / haze (the effects' ordering table, bucket 0x1fea).  They stand in the view's plane at their point and
## their depth test always passes, so 2D triangles draw them, mixed by their alpha on the frame buffer's encoded values as
## the GS mixes them.  Their texture is the picture last shown, its HUD included: `_last`, a viewport drawn before this one's
## frame, copies this viewport's texture while it still holds the frame before.

const LAYER := 0                         # under the HUD's layer (1)
const NEAR_W := 0.08                     # FUN_00113388 draws no vertex nearer
## The GS's window coordinates (12.4 bits; the frame's corner at 2048 - (320, 224)): a triangle with a vertex outside is dropped.
const WINDOW := Rect2(-1728.0, -1824.0, 4096.0, 4096.0)

var warp: FrameWarp
var _last := SubViewport.new()
var _picture := TextureRect.new()
var _canvas := Node2D.new()
var _drawn := false                      # something on the canvas


func _init(of: FrameWarp = null) -> void:
	warp = of
	layer = LAYER
	_last.disable_3d = true
	_last.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_last.add_child(_picture)
	add_child(_last)
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_canvas.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED      # CLAMP_2: the region 0 .. 639, 0 .. 447
	_canvas.draw.connect(_draw_warp)
	add_child(_canvas)


func _process(_delta: float) -> void:
	var on := warp != null and not warp.draws().is_empty() and DisplayServer.get_name() != "headless"
	_last.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if on:
		if _picture.texture == null:
			_picture.texture = get_viewport().get_texture()
		_last.size = Vector2i(_picture.texture.get_size())
		_picture.size = _last.size
	if on or _drawn:
		_canvas.queue_redraw()
	_drawn = on


func _draw_warp() -> void:
	var cam := get_viewport().get_camera_3d()
	if warp == null or cam == null or _picture.texture == null:
		return
	var view := get_viewport().get_visible_rect().size
	for t: Variant in warp.draws():
		var g := triangles(FrameWarp.shape(t), t.pos, cam, view)
		if not (g[3] as PackedInt32Array).is_empty():
			RenderingServer.canvas_item_add_triangle_array(_canvas.get_canvas_item(), g[3], g[0], g[2], g[1],
					PackedInt32Array(), PackedFloat32Array(), _last.get_texture().get_rid())


## [canvas points, UVs in the last picture, colours, triangle indices] of a FrameWarp.shape `s` about the world point `at`
## through `cam` on a view of `view` pixels; no triangles behind the camera's near limit.
static func triangles(s: Array, at: Vector3, cam: Camera3D, view: Vector2) -> Array:
	var w := -(cam.global_transform.affine_inverse() * at).z
	if w < NEAR_W:
		return [PackedVector2Array(), PackedVector2Array(), PackedColorArray(), PackedInt32Array()]
	var p := cam.get_camera_projection()
	var centre := cam.unproject_position(at)
	var k := Vector2(p.x.x, p.y.y) * view * 0.5 / w                      # the view plane's metre at w in pixels
	var place := Transform2D(Vector2(-k.x, 0.0), Vector2(0.0, -k.y), centre)     # the engine's view x goes to the left
	var to_gs := StageFx.SCREEN / view
	var shift := BoutCamera.GS_PIXEL_SHIFT if cam.projection == Camera3D.PROJECTION_FRUSTUM else Vector2.ZERO
	var points: PackedVector2Array = place * (s[0] as PackedVector2Array)
	var uvs := PackedVector2Array()
	for r: Vector2 in place * (s[1] as PackedVector2Array):
		uvs.append((r * to_gs - shift) / FrameWarp.UV_SPAN)
	var drawn := PackedByteArray()
	for q in points:
		drawn.append(1 if WINDOW.has_point(q * to_gs - shift) else 0)
	var tris := PackedInt32Array()
	var all: PackedInt32Array = s[3]
	for i in range(0, all.size(), 3):
		if drawn[all[i]] and drawn[all[i + 1]] and drawn[all[i + 2]]:
			tris.append_array([all[i], all[i + 1], all[i + 2]])
	return [points, uvs, s[2], tris]
