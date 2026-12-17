class_name ScreenFit
extends Control
## The game's picture on the device's screen (the remake's own), under the arcade (game/arcade.gd) from its start.  The game's
## frame is 4:3 (every 2D layer fits it, BoutHud.fit_rect), the 3D keeps the game's vertical angle (BoutCamera.set_gs_fov,
## KEEP_HEIGHT) and its readers take the viewport's height for the game's 448 lines (BoutCamera.gs_screen, the stage effects'
## sizes, StageGlow's and StageHaze's grids).  A window wider than 4:3 shows more of the 3D beside the frame, as on a desktop; a
## narrower one (a foldable's inner screen, a tablet held upright) would crop the 3D's sides and stand the 2D frame inside a
## taller 3D, so its root gets a 4:3 viewport at the window's width, letterboxed (the content scale at 1:1, `content_size`).
## The device's settings (DeviceSettings) add the rest: FRAME 4:3 blacks out the 3D beside the frame (this control's draw, over
## the arcade's screens, its fades and the scenes under them; under its menus, whose options are wider than the frame, and the
## touch controls, which keep their places beside it), 3D SCALE draws the 3D at a share of the viewport's width and height
## (Viewport.scaling_3d_scale, the effects on its internal size; the 2D at the screen's own), the root's and the 3D views' own
## SubViewports' (VIEWS_3D: the title's, the mode select's, the ranking's, the character select's).  The arcade gives it the
## device's settings on a touch screen only, where DEVICE OPTIONS can change them.  It runs while the tree is paused, so a
## change in DEVICE OPTIONS shows at once behind the menu.  The touches in a letterbox's bars reach the game outside its
## viewport: the touch controls' pause button stands in the top bar's right corner (TouchView, drawn there by a viewport of
## its own), the bars take no other.

const MASK := Color.BLACK
const VIEWS_3D := &"screen_fit_views_3d"   # the group of the 3D views' SubViewports (TitleView, SelectView3D): the root's 3D scale

var settings: DeviceSettings
var _key := []                             # the window's size and the settings applied last


func _init(s: DeviceSettings) -> void:
	settings = s
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func _process(_delta: float) -> void:
	step()


## One frame: the window's size and the settings into the root window and the mask, when they changed (a fold or a turn of the
## phone, a setting of DEVICE OPTIONS); the root's 3D scale on the 3D views' SubViewports (VIEWS_3D, also the ones new since).
func step() -> void:
	var win := get_tree().root
	var key := [win.size, settings.frame, settings.scale_3d]
	if key != _key:
		_key = key
		fit(win, settings.scale_3d / 100.0)
		visible = settings.frame == DeviceSettings.FRAME_4_3
		queue_redraw()
	for vp: Viewport in get_tree().get_nodes_in_group(VIEWS_3D):
		if not is_equal_approx(vp.scaling_3d_scale, win.scaling_3d_scale):
			vp.scaling_3d_scale = win.scaling_3d_scale


## The root's content size for a window of `window` pixels: a 4:3 viewport at the window's width (its height floored: never
## narrower than 4:3) when the window is narrower than 4:3, else Vector2i.ZERO (no content scale: the viewport is the window).
static func content_size(window: Vector2i) -> Vector2i:
	if window.x <= 0 or window.y <= 0 or window.x * 3 >= window.y * 4:
		return Vector2i.ZERO
	return Vector2i(window.x, floori(window.x * 0.75))


## `win`'s content scale for its size (`content_size`, letterboxed: the aspect kept) and its 3D drawn at `scale_3d` of its
## width and height; only what changed is set (a content scale set again resizes the viewport).
static func fit(win: Window, scale_3d := 1.0) -> void:
	var want := content_size(win.size)
	var mode := Window.CONTENT_SCALE_MODE_DISABLED if want == Vector2i.ZERO else Window.CONTENT_SCALE_MODE_VIEWPORT
	if win.content_scale_mode != mode or win.content_scale_size != want:
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		win.content_scale_size = want
		win.content_scale_mode = mode
	if not is_equal_approx(win.scaling_3d_scale, scale_3d):
		win.scaling_3d_scale = scale_3d


## FRAME 4:3's black: the parts of a `size` viewport outside the game's 4:3 frame (none of zero area).
static func mask_rects(size: Vector2) -> Array[Rect2]:
	var f := BoutHud.fit_rect(size)
	var out: Array[Rect2] = []
	for r in [Rect2(0, 0, f.position.x, size.y), Rect2(f.end.x, 0, size.x - f.end.x, size.y),
			Rect2(f.position.x, 0, f.size.x, f.position.y), Rect2(f.position.x, f.end.y, f.size.x, size.y - f.end.y)]:
		if r.has_area():
			out.append(r)
	return out


func _draw() -> void:
	for r in mask_rects(size):
		draw_rect(r, MASK)
