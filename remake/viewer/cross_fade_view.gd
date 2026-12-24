class_name CrossFadeView
extends Control
## The cross-fade's picture (CrossFade; docs/05 3.3 "The picture cross-fade"): when the X-Fade asks for its copy, the picture
## the viewport last showed (its texture before this frame's render: what the game's held display keeps up); while the hold
## lasts that picture alone, then FUN_0014e030's sprites, the copy over the whole screen at each fading task's alpha in the
## GS's 1/128 steps (`CrossFade.gs_alpha`).  The host
## puts it over the HUD and the texts (the sprite's depth 0.0811 sorts it after their order entries 0x1ff3 .. 0x1ff6) and under
## the screen fades (game/arcade.gd's colour and dim).

var fade: CrossFade
var picture: Image                       # the last copy (tests read it)
var _tex: ImageTexture
var _newer: Image                        # the last two rendered pictures, kept while CrossFade.older is set
var _older: Image


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	RenderingServer.frame_post_draw.connect(_rendered)


## Draw cross-fade `f` (its copies come here).
func bind(f: CrossFade) -> void:
	if fade and fade.on_copy == _copy:
		fade.on_copy = Callable()
	fade = f
	if f:
		f.on_copy = _copy


func _exit_tree() -> void:
	bind(null)


## The frame just rendered, kept (with the one before) while the next copy is the picture before the last one.
func _rendered() -> void:
	if fade == null or not fade.older or not is_inside_tree():
		_newer = null
		_older = null
		return
	var img := grab(get_viewport())
	if img == null or img.is_empty():
		return
	_older = _newer
	_newer = img


## The viewport's last rendered picture; null where nothing renders (a headless run's dummy renderer has no texture: reading it
## prints an engine error on every copy).
static func grab(vp: Viewport) -> Image:
	if vp == null or DisplayServer.get_name() == "headless":
		return null
	var vt := vp.get_texture()
	return vt.get_image() if vt else null


## The picture a copy takes: the one before the last when `older` (and two renders are kept), else the last.
static func pick(older: bool, newer: Image, older_image: Image) -> Image:
	return older_image if older and older_image != null else newer


## `img` (a viewport's picture) with the game-screen rectangles `rects` (640 x 448) painted black on the 4:3 fit of the viewport:
## the intro's bands, where the 2D lines were drawn, so the copy keeps the bands alone.
static func blank(img: Image, rects: Array) -> void:
	var f := BoutHud.fit_rect(Vector2(img.get_size()))
	var k := f.size / Vector2(640.0, 448.0)
	for r: Rect2 in rects:
		img.fill_rect(Rect2i(Vector2i((f.position + r.position * k).round()), Vector2i((r.size * k).round())), Color.BLACK)


func _copy() -> void:
	var live := grab(get_viewport()) if is_inside_tree() else null
	var img := pick(fade.older, live, _older)
	_newer = null
	_older = null
	if img == null or img.is_empty():
		return
	if fade.bands_only:
		blank(img, AttractDirector.BANDS)
	picture = img
	if _tex and _tex.get_size() == Vector2(img.get_size()):
		_tex.update(img)
	else:
		_tex = ImageTexture.create_from_image(img)


func _process(_delta: float) -> void:
	queue_redraw()


## The share of the screen the copy has: all of it under the hold, else what the fading sprites leave of the new picture.
func share() -> float:
	if fade == null or _tex == null:
		return 0.0
	if fade.hold:
		return 1.0
	var through := 1.0
	for a in fade.alphas():
		through *= 1.0 - minf(CrossFade.gs_alpha(a), 1.0)
	return 1.0 - through


func _draw() -> void:
	if fade == null or _tex == null:
		return
	var r := Rect2(Vector2.ZERO, get_viewport_rect().size)
	if fade.hold:
		draw_texture_rect(_tex, r, false)
	for a in fade.alphas():
		draw_texture_rect(_tex, r, false, Color(1, 1, 1, CrossFade.gs_alpha(a)))
