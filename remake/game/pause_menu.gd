class_name PauseMenu
extends Control
## The remake's pause menu, opened by Esc (OPEN_KEY) under the arcade (game/arcade.gd): the tree (the flow, the scene and their
## sounds) paused, the picture dimmed, a title banner "PAUSE" and a list window of CONTINUE / GAME OPTIONS / RETURN TO TITLE /
## EXIT GAME drawn by the game's own window class (GameWindow, docs/05 4.2: the mode select's banner, style 6 with the large font
## at 0.7, over a style-1 list with the cursor bar, as Legend's question window) in the game's system font, with the menus'
## interface sounds (sub-bank 0's entry 1 on a move, 8 on a choice).  Not the game's: the cabinet has no pause.
## Either player's pad moves the cursor (Up / Down) and chooses (A, B, K or Start; Enter and Space too); Esc again (a joypad's
## Back, Android's Back: `back`) continues, F2 (SettingsMenu.OPEN_KEY) takes GAME OPTIONS; a touch on an item takes it.  EXIT
## GAME is left out on iOS (`can_quit`: an app there is not quit by its own menu).  On a touch screen the touch controls play it as a
## pad (their stick and buttons are P1's), their pause button is Esc (`back`), and a touch on an item is the item's (`claims`).
## A choice closes the windows.  GAME OPTIONS then
## opens the game options (SettingsMenu, on `settings`) in the menu, the tree still paused, and their leaving opens the windows
## again on the item (no `settings`: the item dark, the cursor passes it).  On a touch screen (a DeviceSettings given) DEVICE
## OPTIONS after it does the same with the device's settings (SettingsMenu on DEVICE_LAYOUT).  The items' ids (CONTINUE ..
## DEVICE) are `chosen`'s and `cursor`'s, whatever their place in the list.  A return to the title darkens the picture to black; the other choices then
## wait for the pads' buttons to be let go (a button still held would be a press of the game's next frame) and emit `chosen`.
## It runs on its own game frames (TICK) while the tree is paused.  Without sys_font.glb the items fall back to Godot's font.

signal chosen(item: int)

enum { CONTINUE, OPTIONS, TITLE, QUIT, DEVICE }
enum Phase { OPEN, CLOSING, OPTIONS, RELEASE, DONE }

const OPEN_KEY := KEY_ESCAPE
const TICK := 1.0 / 59.94
const ITEMS := ["CONTINUE", "GAME OPTIONS", "RETURN TO TITLE", "EXIT GAME", "DEVICE OPTIONS"]   # by id
const TITLE_TEXT := "PAUSE"
const TITLE_SCALE := Vector2(0.7, 0.7)     # the mode select's banner (ModeSelectView.TITLE_SCALE)
const TITLE_RECT := Rect2(176, 104, 288, 47.5)   # on the 640 x 448 frame: style 6 at its narrowest (GameWindow.TITLE_MIN)
const LIST_CENTRE := Vector2(320, 248)
const DIM := 0.5                           # the picture's darkening under the menu
const DIM_FRAMES := 6.0                    # .. reached as the windows open (GameWindow.OPEN_FRAMES)
const BLACK_FRAMES := 20.0                 # a return to the title: the dim to black after the choice
const CONFIRM := Pad.BUTTONS | Pad.START
const CONFIRM_KEYS := [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
const SOUND_DECIDE := 8                    # sub-bank 0's entry 8 (FUN_0019f330(0)): a choice (LegendChange.LINE_DECIDE)
const FALLBACK_SIZE := 18
const FALLBACK_HIGHLIGHT := Color(1.0, 0.82, 0.35)

static var can_quit := not OS.has_feature("ios")   # EXIT GAME listed (the tests set it)

var title_win: GameWindow
var list_win: GameWindow
var phase := Phase.OPEN
var choice := -1
var dim := 0.0                             # the darkening drawn now
var frames := 0                            # game frames since the menu opened
var play_sound := Callable()               # (sub-bank 0 entry) -> void: the arcade's (ArcadeSound.ui_sound)
var settings: OperatorSettings:            # the game options' settings (the flow's); null: no GAME OPTIONS
	set(v):
		settings = v
		if list_win:
			list_win.set_code(ids.find(OPTIONS), GameWindow.CODE_ON if v else GameWindow.CODE_DARK_OFF)
var options_path := OperatorSettings.PATH  # where the game options save ("" nowhere: the tests)
var device: DeviceSettings                 # the device's settings (DEVICE OPTIONS), null none
var device_path := DeviceSettings.PATH     # where they save ("" nowhere: the tests)
var ids: Array[int] = []                   # the list's items, top down
var options: SettingsMenu                  # the game options (or the device's) while open
var _held := 0                             # both pads' held bits at the last frame
var _key_confirm := false                  # Enter / Space this frame
var _black := 0.0                          # frames of the dim to black
var _was_paused := false
var _acc := 0.0


func _init(device_settings: DeviceSettings = null) -> void:
	device = device_settings
	ids.assign([CONTINUE, OPTIONS] + ([DEVICE] if device else []) + [TITLE] + ([QUIT] if can_quit else []))
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP     # the scene under it takes no clicks
	process_mode = Node.PROCESS_MODE_ALWAYS
	var sf := SysFont.shared()
	var u := [GameWindow.UNSET, GameWindow.UNSET]
	title_win = GameWindow.new(TITLE_RECT, u, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_TITLE)
	title_win.set_text(TITLE_TEXT, SysFont.LARGE, true, true, true)
	title_win.text_scale = TITLE_SCALE
	var texts := ids.map(func(i: int) -> String: return ITEMS[i])
	var size := GameWindow.list_size("", texts, sf, SysFont.MEDIUM, true)
	list_win = GameWindow.new(Rect2(LIST_CENTRE - size * 0.5, size), u, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_FRAMED)
	list_win.set_text("", SysFont.MEDIUM, true, true, false)
	list_win.set_list(texts)
	list_win.cursor_sound = true
	list_win.active = true
	list_win.set_code(ids.find(OPTIONS), GameWindow.CODE_DARK_OFF)
	Pad.touch.restart()                      # no touch made before the menu is one of its presses
	_held = _pads()                          # the press that opened nothing of the pads; held buttons are not new


## Pauses the tree while the menu is open.
func open(tree: SceneTree) -> void:
	_was_paused = tree.paused
	tree.paused = true


## The cursor's item (its id).
func cursor() -> int:
	return ids[list_win.cursor]


## Takes the item of id `id` (the cursor goes there): the windows close, then `chosen` once they are shut (and, for the title,
## the picture black) and the pads' buttons are let go.
func choose(id: int) -> void:
	var i := ids.find(id)
	if phase != Phase.OPEN or i < 0 or not list_win.selectable(i):
		return
	list_win.cursor = i
	choice = id
	phase = Phase.CLOSING
	list_win.active = false
	title_win.close()
	list_win.close()
	_sound(SOUND_DECIDE)


func _process(delta: float) -> void:
	_acc = minf(_acc + delta, TICK * 4)
	while _acc >= TICK and phase != Phase.DONE:
		_acc -= TICK
		step(_pads())


## One game frame with both pads' held bits `held`.
func step(held: int) -> void:
	var new := held & ~_held
	_held = held
	frames += 1
	if phase == Phase.OPTIONS:                # the game options run on their own
		return
	var standing := list_win.state() == GameWindow.STANDING
	if phase == Phase.OPEN and standing and (new & CONFIRM or _key_confirm):
		choose(cursor())
	_key_confirm = false
	_sound(title_win.step())
	_sound(list_win.step(new if phase == Phase.OPEN else 0))
	match phase:
		Phase.OPEN:
			dim = minf(DIM, DIM * frames / DIM_FRAMES)
		Phase.CLOSING:
			if choice == TITLE:
				_black += 1.0
				dim = lerpf(DIM, 1.0, minf(_black / BLACK_FRAMES, 1.0))
			if list_win.state() == GameWindow.HIDDEN and choice in [OPTIONS, DEVICE]:
				_open_options()
			elif list_win.state() == GameWindow.HIDDEN and (choice != TITLE or _black >= BLACK_FRAMES):
				phase = Phase.RELEASE
	if phase == Phase.RELEASE and held & CONFIRM == 0:
		_finish()
	queue_redraw()


## The menu's end: `chosen` with the tree still paused (the arcade's choice runs before any scene's frame), then the pause as it
## was before.
func _finish() -> void:
	phase = Phase.DONE
	chosen.emit(choice)
	if is_inside_tree():
		get_tree().paused = _was_paused
	queue_free()


## GAME OPTIONS (DEVICE OPTIONS) in the menu: SettingsMenu on `settings` (`device`), the tree kept paused; its leaving opens the
## windows again.
func _open_options() -> void:
	phase = Phase.OPTIONS
	if choice == DEVICE:
		options = SettingsMenu.new(device, device_path, SettingsMenu.DEVICE_LAYOUT, SettingsMenu.DEVICE_TITLE)
	else:
		options = SettingsMenu.new(settings, options_path)
	options.play_sound = play_sound
	options.closed.connect(_options_closed)
	add_child(options)
	if is_inside_tree():
		options.open(get_tree())


func _options_closed() -> void:
	options = null
	phase = Phase.OPEN
	choice = -1
	title_win.open()
	list_win.open()
	list_win.active = true
	Pad.touch.restart()                      # nor the touches made in them
	_held = _pads()                          # the buttons that left the options are no new press here
	_key_confirm = false


func _input(event: InputEvent) -> void:
	if phase == Phase.OPTIONS or phase == Phase.DONE:     # DONE: ended, freed at the frame's end; the arcade's from now
		return
	if event is InputEventScreenTouch and event.pressed:
		var i := item_at(event.position)
		if i >= 0 and list_win.state() == GameWindow.STANDING:
			choose(ids[i])
		get_viewport().set_input_as_handled()
		return
	if Pad.back_pressed(event):
		back()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key := Pad.key_of(event)
	if key == OPEN_KEY:
		choose(CONTINUE)
		get_viewport().set_input_as_handled()
	elif key == SettingsMenu.OPEN_KEY:
		choose(OPTIONS)
		get_viewport().set_input_as_handled()
	elif key in CONFIRM_KEYS:
		_key_confirm = true
		get_viewport().set_input_as_handled()


## The list's item under `at` (viewport pixels), -1 none.
func item_at(at: Vector2) -> int:
	for i in ids.size():
		if item_rect(i).has_point(at):
			return i
	return -1


## Item `i`'s place in viewport pixels: its cursor bar (the fallback's line without the game's font).
func item_rect(i: int) -> Rect2:
	var sf := SysFont.shared()
	var r := list_win.bar_rect(i, sf) if sf.ok else Rect2(list_win.rect.position.x,
			_fallback_y(i) - (FALLBACK_SIZE + GameWindow.ITEM_GAP) * 0.5, list_win.rect.size.x, FALLBACK_SIZE + GameWindow.ITEM_GAP)
	return frame_xform() * r


## A touch at `at` (viewport pixels) is the menu's (the touch controls leave it, TouchView.menu_hit): an item, an options row.
func claims(at: Vector2) -> bool:
	if phase == Phase.OPTIONS:
		return options != null and options.claims(at)
	return item_at(at) >= 0


## Esc's step back (the touch controls' pause button): the options left, else CONTINUE.
func back() -> void:
	if phase == Phase.OPTIONS:
		if options:
			options.leave()
	elif phase == Phase.OPEN:
		choose(CONTINUE)


## The game's 640 x 448 frame into the control (BoutHud.fit_rect).
func frame_xform() -> Transform2D:
	var r := BoutHud.fit_rect(size)
	return Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position)


## Without the game's font: item `i`'s line's middle.
func _fallback_y(i: int) -> float:
	return LIST_CENTRE.y + (i - (ids.size() - 1) * 0.5) * (FALLBACK_SIZE + GameWindow.ITEM_GAP)


func _sound(n: int) -> void:
	if n >= 0 and play_sound.is_valid():
		play_sound.call(n)


static func _pads() -> int:
	return Pad.held(0, &"pause") | Pad.held(1, &"pause")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, dim))
	draw_set_transform_matrix(frame_xform())
	var sf := SysFont.shared()
	title_win.draw(self, sf, frames)
	list_win.draw(self, sf, frames)
	if not sf.ok and phase == Phase.OPEN:
		_draw_fallback()
	draw_set_transform_matrix(Transform2D.IDENTITY)


## Without the game's font: the banner's and the items' texts in Godot's default font, the cursor's item highlighted.
func _draw_fallback() -> void:
	var font := ThemeDB.fallback_font
	var lines := [[TITLE_TEXT, TITLE_RECT.get_center(), Color.WHITE]]
	for i in ids.size():
		var c := FALLBACK_HIGHLIGHT if i == list_win.cursor else Color(GameWindow.GREY, GameWindow.GREY, GameWindow.GREY)
		lines.append([ITEMS[ids[i]], Vector2(LIST_CENTRE.x, _fallback_y(i)), c])
	for l in lines:
		var w := font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE).x
		draw_string(font, l[1] + Vector2(-w * 0.5, FALLBACK_SIZE * 0.35), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE, l[2])
