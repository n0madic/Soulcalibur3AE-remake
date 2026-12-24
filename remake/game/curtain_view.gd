class_name CurtainView
extends Control
## The curtain's drawing (Curtain.bands, FUN_001f1678; docs/05 3.3 "The curtain"): its 640 x 448 frame on the 4:3 picture
## centred in the viewport (BoutHud.fit_rect), each band a rectangle in the curtain's colour and its soft edge, one row of the
## frame each, from the colour to clear; NOW LOADING (LoadScreen.draw_loading) while Curtain.loading holds, its pulse counted
## by the frames it shows (NowLoading.frames: restarted after a gap of 21 frames).  The game's curtain covers its whole screen;
## in a window wider than 4:3 (the remake's own, ScreenFit: the 3D beside the frame) each row beside the frame takes the cover
## of the frame's column on its side (`quads`), so the closed curtain covers the whole picture and the frame keeps the game's.
## Regression: the curtain covered the 4:3 frame alone, and the select's 3D showed on both sides of it while it closed and
## stood closed at the select's exit (tests/test_curtain.gd `_view`).  The arcade's viewport is never narrower than 4:3
## (ScreenFit.content_size): no rows above or below the frame.  [C code for the geometry; the edge's blend as a linear ramp: L]

var curtain: Curtain                      # null: nothing drawn
var _text_frames := 0
var _pulse := NowLoading.new()
var _frame := 0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## One frame: redraw, and the text's pulse.
func show_frame() -> void:
	_frame += 1
	if curtain and curtain.loading():
		_text_frames = _pulse.frames(_frame)
	queue_redraw()


## The quads that draw `bands` (Curtain.bands) in a viewport of `size`: per quad [its rectangle, the colour at its left side,
## the colour at its right side].  In the frame the game's, clipped to it; beside the frame each row in the colour of the frame's
## column on its side (x 0 / 640): a band's rectangle that reaches that column runs on to the viewport's edge, and an edge row
## that reaches it gives the row beside the frame its colour there.  A 4:3 viewport has nothing beside the frame.
static func quads(bands: Array, size: Vector2) -> Array:
	var r := BoutHud.fit_rect(size)
	var k := r.size / Curtain.SCREEN
	var w := Curtain.SCREEN.x
	var solid := Curtain.COLOR
	var clear := Color(solid, 0.0)
	var left := r.position.x > 0.0
	var right := r.end.x < size.x
	var out := []
	for band in bands:
		var rect: Rect2 = band[0]
		var x0 := maxf(rect.position.x, 0.0)
		var x1 := minf(rect.end.x, w)
		if x1 > x0:
			var a := 0.0 if x0 == 0.0 else r.position.x + x0 * k.x
			var b := size.x if x1 == w else r.position.x + x1 * k.x
			out.append([Rect2(a, r.position.y + rect.position.y * k.y, b - a, rect.size.y * k.y), solid, solid])
		for row in band[1]:
			var o: Vector2 = row[0]
			var bx: float = row[1]
			var lo := clampf(minf(o.x, bx), 0.0, w)    # the row inside the frame, its ramp kept
			var hi := clampf(maxf(o.x, bx), 0.0, w)
			if hi <= lo or bx == o.x:
				continue
			var c0 := solid.lerp(clear, (lo - o.x) / (bx - o.x))
			var c1 := solid.lerp(clear, (hi - o.x) / (bx - o.x))
			var y := r.position.y + o.y * k.y
			out.append([Rect2(r.position.x + lo * k.x, y, (hi - lo) * k.x, k.y), c0, c1])
			if left and lo == 0.0:
				out.append([Rect2(0.0, y, r.position.x, k.y), c0, c0])
			if right and hi == w:
				out.append([Rect2(r.end.x, y, size.x - r.end.x, k.y), c1, c1])
	return out


## `rect` on the canvas item `ci` from the colour c0 at its left to c1 at its right, as two triangles of its own: draw_polygon
## triangulates and refuses a rectangle next to nothing wide (regression: "Invalid polygon data" on a row whose ramp just
## enters the frame).
static func ramp(ci: RID, rect: Rect2, c0: Color, c1: Color) -> void:
	RenderingServer.canvas_item_add_triangle_array(ci, PackedInt32Array([0, 1, 2, 0, 2, 3]),
			PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]),
			PackedColorArray([c0, c1, c1, c0]))


func _draw() -> void:
	if curtain == null or not curtain.alive:
		return
	var size := get_viewport_rect().size
	for q in quads(curtain.bands(), size):
		var rect: Rect2 = q[0]
		var c0: Color = q[1]
		var c1: Color = q[2]
		if c0 == c1:
			draw_rect(rect, c0)
		else:
			ramp(get_canvas_item(), rect, c0, c1)
	if curtain.loading():
		LoadScreen.draw_loading(self, BoutHud.fit_rect(size), _text_frames)
