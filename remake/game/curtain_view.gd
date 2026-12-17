class_name CurtainView
extends Control
## The curtain's drawing (Curtain.bands, FUN_001f1678; docs/05 3.3 "The curtain"): its 640 x 448 frame on the 4:3 picture
## centred in the viewport (BoutHud.fit_rect), each band a rectangle in the curtain's colour and its soft edge, one row of the
## frame each, from the colour to clear; NOW LOADING (LoadScreen.draw_loading) while Curtain.loading holds, its pulse counted
## by the frames it shows (NowLoading.frames: restarted after a gap of 21 frames).  [C code for the geometry; the edge's blend as a linear ramp: L]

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


func _draw() -> void:
	if curtain == null or not curtain.alive:
		return
	var r := BoutHud.fit_rect(get_viewport_rect().size)
	var k := r.size / Curtain.SCREEN
	var solid := Curtain.COLOR
	var clear := Color(solid, 0.0)
	for band in curtain.bands():
		var rect: Rect2 = band[0]
		var x0 := maxf(rect.position.x, 0.0)
		var x1 := minf(rect.end.x, Curtain.SCREEN.x)
		if x1 > x0:
			draw_rect(Rect2(r.position + Vector2(x0, rect.position.y) * k, Vector2(x1 - x0, rect.size.y) * k), solid)
		for row in band[1]:
			var a: Vector2 = row[0]
			var bx: float = row[1]
			var lo := clampf(minf(a.x, bx), 0.0, Curtain.SCREEN.x)    # the row inside the frame, its ramp kept
			var hi := clampf(maxf(a.x, bx), 0.0, Curtain.SCREEN.x)
			if hi <= lo or bx == a.x:
				continue
			var c0 := solid.lerp(clear, (lo - a.x) / (bx - a.x))
			var c1 := solid.lerp(clear, (hi - a.x) / (bx - a.x))
			var p0 := r.position + Vector2(lo, a.y) * k
			var p1 := r.position + Vector2(hi, a.y) * k
			var h := Vector2(0, k.y)
			draw_polygon(PackedVector2Array([p0, p1, p1 + h, p0 + h]), PackedColorArray([c0, c1, c1, c0]))
	if curtain.loading():
		LoadScreen.draw_loading(self, r, _text_frames)
