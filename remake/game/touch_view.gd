class_name TouchView
extends Control
## The touch controls on the screen (the remake's own): TouchPad's controls drawn half-transparent, the fingers fed to it, its
## bits handed to the pads as P1's (Pad.touch: each reader takes them on its own polls), and their presses and lets go sent to the
## screens that wait for events (the character select, the Legend screens) as joypad buttons of Pad.TOUCH_DEVICE (the select's
## L / R as the shoulders).  The pause button opens the pause menu (`pause_pressed`: the arcade's open_pause), the one way into
## the menus on a phone without keys.
## The arcade (game/arcade.gd) puts it on a layer of its own (LAYER, over its screens, under its render problem) on a touch screen
## (DeviceSettings.touch_screen, --touch on a desktop) and says what runs: `playback` (no player in the game, a cut scene: only
## START and the pause button), `fight` (a bout: the macros) and `select` (the select's L / R).  The device's settings (DeviceSettings) say the rest: the
## controls ON, OFF (the pause button only) or AUTO (hidden while a joypad plays P1, back at the next touch: `gamepad`), the
## macros, the size, the vibration; ON displaces joypad 0 to P2 (Pad.displaced).  While the tree is paused (`menu`: the pause menu
## or the options are open) the controls play the menu as a pad: the full ones even over a cut scene, without the macros,
## L / R and START (A, B and K choose), the stick on four ways; the pause button steps back as Esc does (the arcade's), and a
## touch the menu claims (`menu_hit`: a pause item, an options row) that no control is drawn under is the menu's, not the
## stick's nor a control's slack around its drawing (TouchPad.drawn_at).  Every finger lets go when the app or window loses
## the focus (the lifts meanwhile are never delivered).
## The pause button stands in the screen's top right corner (`screen_rect`: the window in the viewport's pixels).  Under a
## letterbox (ScreenFit: a window narrower than 4:3) that corner lies in the bar above the root's viewport, and START in the
## bottom bar's middle (TouchPad); the root's viewport draws nothing in the bars: a SubViewport of a bar's size (`bar_rect`)
## attached straight to the window draws the controls' parts there (RenderingServer viewport_attach_to_screen; the root's
## viewport is attached to its own part, none overlaps another), and the touches there reach `_input` outside the viewport's
## rectangle.

signal pause_pressed

const LAYER := 110                         # over the arcade's screens and menus (Arcade.LAYER), under its render problem (128)
const ALPHA := 0.55                        # a control at rest ..
const PRESSED_ALPHA := 0.95                # .. and pressed
const OUTLINE := Color(0.62, 0.62, 0.62)   # a control's edge at rest (white while pressed)
const FILL := 0.15                         # a control's dark backing at rest, and pressed
const PRESSED_FILL := 0.3
const HINT_ALPHA := 0.25                   # the stick's rest
const LINE := 2.0
const VIBRATE_MS := 12
const BUZZ := Pad.A | Pad.B | Pad.K | Pad.G | Pad.START | Pad.PREV | Pad.WEAPON   # a press of these buzzes
const LATCH_MASK := ~(Pad.PREV | Pad.WEAPON)   # the select's L / R reach it as events only, not in the pad words
## The select's L / R as its shoulders (select.gd EXTRA_BUTTONS).
const SHOULDERS := {Pad.PREV: JOY_BUTTON_LEFT_SHOULDER, Pad.WEAPON: JOY_BUTTON_RIGHT_SHOULDER}

enum { BAR_TOP, BAR_BOTTOM }               # a letterbox's bars (`bar_rect`)
const SAFE_POLL := 30                      # frames between two reads of the safe area (a call into the platform each)

var pad := TouchPad.new()
var settings: DeviceSettings
var playback := false                      # the arcade's: START and the pause button only
var select := false                        # the arcade's: the character select runs (its L / R shown)
var fight := false                         # the arcade's: a bout runs (the macros shown; elsewhere a macro's G or A would act)
var menu := false                          # a menu is open (the tree paused): the controls play it
var menu_hit := Callable()                 # the arcade's: (viewport point) -> true where a touch is the open menu's
var old_share := 0.0:                      # the arcade's: the share of the screen's light an older picture has (its dim's hold, the
	set(v):                                # cross-fade), with these controls already in it (`over_old`)
		old_share = v
		self_modulate.a = over_old(0.0 if menu else v)
var gamepad := false                       # AUTO: a joypad played since the last touch
var mobile := OS.has_feature("mobile")     # the safe area and the physical size (desktops: the window, the short side's share)
var sent: Array[InputEventJoypadButton] = []   # the last batch of events sent (the tests read them)
var _sent_bits := 0                        # the bits the screens have as joypad buttons
var _queue: Array[InputEventJoypadButton] = []
var safe := Rect2()                        # the safe area the controls stand in (safe_area, read again every SAFE_POLL frames)
var _laid := []                            # the settings, size and safe area of the last layout
var _safe_age := 0
var _bars: Array[SubViewport] = []         # the letterbox's top and bottom bars (BAR_TOP, BAR_BOTTOM), drawn straight to the window
var bar_attached := [false, false]         # each bar's viewport on the window (`_place_bars`)

## The bits as the joypad buttons the screens read: Pad.JOY_BUTTONS turned round, and SHOULDERS.
static var buttons := _buttons()


static func _buttons() -> Dictionary:
	var out := SHOULDERS.duplicate()
	for b in Pad.JOY_BUTTONS:
		out[Pad.JOY_BUTTONS[b]] = b
	return out


## A bar viewport's drawing: the bar black, the controls on it through the window's transform less the bar's place (their parts
## in the bar show).
class BarCanvas extends Node2D:
	var view: TouchView
	var side := BAR_TOP

	func _draw() -> void:
		var r := view.bar_rect(side)
		draw_rect(Rect2(Vector2.ZERO, Vector2(r.size)), Color.BLACK)
		view.draw_controls(self, Transform2D(0, -Vector2(r.position)) * view.get_viewport().get_screen_transform())


func _init(s: DeviceSettings) -> void:
	settings = s
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	for side in [BAR_TOP, BAR_BOTTOM]:
		var bar := SubViewport.new()
		bar.disable_3d = true
		bar.gui_disable_input = true
		bar.size = Vector2i(2, 2)
		bar.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var canvas := BarCanvas.new()
		canvas.view = self
		canvas.side = side
		bar.add_child(canvas)
		add_child(bar)
		_bars.append(bar)


func _ready() -> void:
	resized.connect(_layout)
	_layout()


## The controls placed anew when the window or a setting changed.
func _layout() -> void:
	safe = safe_area()
	_safe_age = 0
	_laid = _layout_key()
	pad.macros = settings.touch_macros if fight and not menu else 0
	pad.start = not menu
	pad.layout(size, safe, settings.touch_size / 100.0,
			TouchPad.unit_cap(DisplayServer.screen_get_dpi()) if mobile else INF, screen_rect())
	_publish()                                 # a finger on a control no longer laid out (a macro at a bout's end) let go
	_place_bars()


func _layout_key() -> Array:
	return [size, settings.touch_macros, settings.touch_size, fight and not menu, menu, safe, screen_rect()]


## The window in this control's (the viewport's) pixels: the root's, past its viewport in a letterbox's bars; Rect2() in a
## sub-viewport (its own rectangle).
func screen_rect() -> Rect2:
	var win := get_viewport() as Window
	if win == null or not is_inside_tree():
		return Rect2()
	return win.get_screen_transform().affine_inverse() * Rect2(Vector2.ZERO, Vector2(win.size))


## A letterbox's bar (`side`: BAR_TOP above the viewport, BAR_BOTTOM below it) in the window's pixels, where a shown control is
## drawn into it (the pause button in the top one, START in the bottom one); Rect2i() none.
func bar_rect(side: int) -> Rect2i:
	var win := get_viewport() as Window
	if win == null or not is_inside_tree():
		return Rect2i()
	var vp := get_viewport_rect().size
	var pic := win.get_screen_transform() * Rect2(Vector2.ZERO, vp)    # the viewport on the window
	var r := Rect2i(0, 0, win.size.x, floori(pic.position.y)) if side == BAR_TOP \
			else Rect2i(0, ceili(pic.end.y), win.size.x, win.size.y - ceili(pic.end.y))
	if r.size.y < 1:
		return Rect2i()
	for c in pad.shown():
		var drawn := Rect2(c.centre - Vector2(c.radius, c.radius), Vector2(c.radius, c.radius) * 2.0) if c.round() else c.rect
		if drawn.position.y < 0.0 if side == BAR_TOP else drawn.end.y > vp.y:
			return r
	return Rect2i()


## Each bar's viewport on the window at its `bar_rect`, or off it.
func _place_bars() -> void:
	for side in [BAR_TOP, BAR_BOTTOM]:
		var bar := _bars[side]
		var r := bar_rect(side)
		if not r.has_area():
			if bar_attached[side]:
				RenderingServer.viewport_attach_to_screen(bar.get_viewport_rid(), Rect2(), DisplayServer.INVALID_WINDOW_ID)
				bar.render_target_update_mode = SubViewport.UPDATE_DISABLED
				bar_attached[side] = false
			continue
		bar.size = r.size
		bar.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		RenderingServer.viewport_attach_to_screen(bar.get_viewport_rid(), Rect2(r), get_window().get_window_id())
		bar_attached[side] = true
		bar.get_child(0).queue_redraw()


## The display's safe area in this control's coordinates (Rect2() on a desktop or where unknown): `safe_in_view` on the root
## window's size and its letterbox (ScreenFit).  A window that does not cover the screen (split screen, a pop-up) needs no
## more: on Android and iOS the engine gives the safe area and the screen's size of its own view, not of the display (Godot
## 4.7 GodotIO.getDisplaySafeArea: the decor view's size less its insets, OS_Android's display size the surface's;
## DisplayServerAppleEmbedded: the rendering layer's bounds and the view's insets), read from the source, run full screen only.
func safe_area() -> Rect2:
	if not mobile:
		return Rect2()
	var vp := get_viewport()
	var win := vp as Window                    # the root (a sub-viewport: its own size)
	return safe_in_view(DisplayServer.get_display_safe_area(), DisplayServer.screen_get_size(),
			win.size if win else Vector2i(vp.get_visible_rect().size), vp.get_screen_transform())


## The safe area `safe` of a view (its pixels, `screen` big) on a viewport whose window is `window` pixels and covers the
## view, `to_window` its viewport-to-window transform (Viewport.get_screen_transform: a letterbox's offset);
## Rect2() where unknown.
static func safe_in_view(safe: Rect2i, screen: Vector2i, window: Vector2i, to_window: Transform2D) -> Rect2:
	if safe.size.x <= 0 or screen.x <= 0 or screen.y <= 0:
		return Rect2()
	var k := Vector2(window) / Vector2(screen)
	return to_window.affine_inverse() * Rect2(Vector2(safe.position) * k, Vector2(safe.size) * k)


## The controls' mode from the settings and what runs.
func mode() -> TouchPad.Mode:
	if settings.touch_controls == DeviceSettings.TOUCH_OFF or settings.touch_controls == DeviceSettings.TOUCH_AUTO and gamepad:
		return TouchPad.Mode.PAUSE_ONLY
	return TouchPad.Mode.PLAYBACK if playback and not menu else TouchPad.Mode.FULL


func _process(_delta: float) -> void:
	step()


## One frame: the settings and the arcade's state into the controls (a menu: the tree paused).
func step() -> void:
	Pad.displaced = settings.touch_controls == DeviceSettings.TOUCH_ON
	menu = is_inside_tree() and get_tree().paused
	old_share = old_share
	_safe_age += 1
	if _safe_age >= SAFE_POLL:                 # a turn by 180 degrees moves the cutout to the other side, the window's size the same
		_safe_age = 0
		safe = safe_area()
	if _laid != _layout_key():
		_layout()
	var m := mode()
	var shoulders := select and not menu
	if m != pad.mode or shoulders != pad.shoulders or menu != pad.four_way:
		pad.set_mode(m)
		pad.set_shoulders(shoulders)
		pad.set_four_way(menu)
		_publish()
		_place_bars()
	_flush()


## How strong the controls are drawn (1: as usual) over an older picture of the screen that has them in it and `share` of its
## light: together with the picture's own copy a control at rest (ALPHA a) then covers a of its pixels, a x share x (1 - k a) +
## k a = a, whatever the share (regression: over a held picture every control showed twice, brighter than before and after it).
static func over_old(share: float) -> float:
	var s := clampf(share, 0.0, 1.0)
	return (1.0 - s) / (1.0 - ALPHA * s)


## Every finger let go: no bit held, the screens' buttons released.
func release_all() -> void:
	pad.reset()
	_publish()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			release_all()


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if plays(event) and settings.touch_controls == DeviceSettings.TOUCH_AUTO and not gamepad:
			gamepad = true                                 # a joypad plays P1: the controls give way
			step()
		return
	var now := Time.get_ticks_msec()
	if event is InputEventScreenTouch:
		if event.pressed:
			if gamepad:                                    # a touch brings the controls back, and acts
				gamepad = false
				step()
			if menu and menu_hit.is_valid() and pad.drawn_at(event.position) == null and menu_hit.call(event.position):
				return                                     # the menu's item or row, no control drawn over it: the menu's touch
			match pad.press(event.index, event.position, now):
				TouchPad.Hit.PAUSE:
					get_viewport().set_input_as_handled()
					pause_pressed.emit()
					return
				TouchPad.Hit.TAKEN:
					get_viewport().set_input_as_handled()
		elif pad.holds(event.index):
			pad.release(event.index, now)
			get_viewport().set_input_as_handled()
		_publish()
	elif event is InputEventScreenDrag and pad.holds(event.index):
		pad.move(event.index, event.position)
		get_viewport().set_input_as_handled()
		_publish()


## A real joypad's play (not the touch controls' own events, not a stick's drift).
static func plays(event: InputEvent) -> bool:
	if event.device == Pad.TOUCH_DEVICE:
		return false
	if event is InputEventJoypadButton:
		return event.pressed
	return event is InputEventJoypadMotion and absf(event.axis_value) >= Pad.STICK_THRESHOLD


## The controls' bits to the pads (Pad.touch), their changes to the screens as joypad buttons (sent at the frame's end: not from
## inside another event's handling), a buzz for a button's press.
func _publish() -> void:
	var b := pad.bits
	Pad.touch.set_bits(b & LATCH_MASK, Time.get_ticks_msec())
	var changed := b ^ _sent_bits
	for bit: int in buttons:
		if changed & bit:
			var e := InputEventJoypadButton.new()
			e.device = Pad.TOUCH_DEVICE
			e.button_index = buttons[bit]
			e.pressed = b & bit != 0
			e.pressure = 1.0 if e.pressed else 0.0
			_queue.append(e)
	if b & ~_sent_bits & BUZZ and settings.vibration and mobile:
		Input.vibrate_handheld(VIBRATE_MS)
	_sent_bits = b
	if not _queue.is_empty():
		_flush.call_deferred()
	queue_redraw()
	for side in [BAR_TOP, BAR_BOTTOM]:
		if bar_attached[side]:
			_bars[side].get_child(0).queue_redraw()


func _flush() -> void:
	if _queue.is_empty() or not is_inside_tree():
		return
	var q := _queue.duplicate()
	_queue.clear()
	sent = q
	for e in q:
		get_viewport().push_input(e)


func _draw() -> void:
	draw_controls(self)


## The controls drawn on `ci` through `xf` (this control's pixels to `ci`'s: the bar viewport's canvas, BarCanvas).
func draw_controls(ci: CanvasItem, xf := Transform2D.IDENTITY) -> void:
	ci.draw_set_transform_matrix(xf)
	var u := pad.unit
	if pad.mode == TouchPad.Mode.FULL and pad.stick_zone.has_area():
		if pad.stick_origin != Vector2.INF:
			ci.draw_circle(pad.stick_origin, TouchPad.STICK_RADIUS * u, Color(1, 1, 1, 0.12))
			ci.draw_arc(pad.stick_origin, TouchPad.STICK_RADIUS * u, 0, TAU, 48, Color(OUTLINE, ALPHA), LINE, true)
			var knob := pad.stick_origin + (pad.stick_at - pad.stick_origin).limit_length(TouchPad.STICK_RADIUS * u)
			ci.draw_circle(knob, 0.55 * u, Color(1, 1, 1, PRESSED_ALPHA * 0.6))
		else:
			ci.draw_arc(pad.stick_rest(), TouchPad.STICK_RADIUS * u, 0, TAU, 48, Color(OUTLINE, HINT_ALPHA), LINE, true)
	for c in pad.shown():
		var down := c.kind != TouchPad.Kind.PAUSE and pad.held & c.bits == c.bits
		var alpha := PRESSED_ALPHA if down else ALPHA
		var edge := Color(Color.WHITE if down else OUTLINE, alpha)
		var backing := Color(0, 0, 0, (PRESSED_FILL if down else FILL) * alpha)
		if not c.round():
			ci.draw_rect(c.rect, backing)
			ci.draw_rect(c.rect, edge, false, LINE)
			_label(ci, c.label, c.rect.get_center(), c.rect.size.y * 0.45, alpha)
			continue
		ci.draw_circle(c.centre, c.radius, backing)
		ci.draw_arc(c.centre, c.radius, 0, TAU, 40, edge, LINE, true)
		if c.kind == TouchPad.Kind.PAUSE:
			var bar := Vector2(c.radius * 0.18, c.radius * 0.8)
			for side in [-1, 1]:
				ci.draw_rect(Rect2(c.centre + Vector2(side * c.radius * 0.22 - bar.x * 0.5, -bar.y * 0.5), bar), Color(1, 1, 1, alpha))
		else:
			_label(ci, c.label, c.centre, c.radius * (0.8 if c.kind == TouchPad.Kind.BUTTON else 0.55), alpha)


func _label(ci: CanvasItem, text: String, at: Vector2, height: float, alpha: float) -> void:
	var font := ThemeDB.fallback_font
	var s := maxi(int(height), 8)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x
	ci.draw_string(font, at + Vector2(-w * 0.5, s * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, s, Color(1, 1, 1, alpha))
