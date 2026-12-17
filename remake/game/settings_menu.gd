class_name SettingsMenu
extends Control
## The remake's game options: the test menu's items (docs/04 5.1, OperatorSettings) that something in the remake reads, drawn by
## the game's own window class (GameWindow, docs/05 4.2) in the game's system font, as the pause menu (PauseMenu): a title banner
## "GAME OPTIONS" (style 6, the large font at 0.7) over two list windows (style 1, the small font) of the settings grouped by
## mode under their headings (rows the cursor skips, coloured by the text engine's `$I`), each value right-aligned on its row,
## and DEFAULT SETTINGS / EXIT as the last rows; the cursor bar on one column at a time (code 7, CODE_ACTIVE).  Not the game's:
## the test menu's own screens are not ported, this one sets the same values.  The menu has its own frame CANVAS, wider than the
## game's 640 x 448 (two columns of the small font need it), fitted into the viewport with the game's pixel shape.
## The arcade (game/arcade.gd) opens it on OPEN_KEY over whatever runs, and the pause menu on its GAME OPTIONS (back to the pause
## menu on leaving); the scene tree is paused while it is open.  Either player's pad: Up / Down move the cursor (down the first
## column into the second and round), Left / Right step the cursor's setting through its values, a button (A, B, K or Start;
## Enter and Space too) steps it on or takes DEFAULT SETTINGS / EXIT; Esc, OPEN_KEY or a joypad's Back leave: the windows close, then the menu
## waits for the pads' buttons to be let go (a button still held would be a press of the scene's next frame) and ends.  The mouse: a row under the pointer
## takes the cursor, a left click is a button, a right click steps back.  A touch (the touch screens'): a row takes the cursor;
## on its value's side (the row's right half) a touch steps the setting back on that side's left half, on on its right half;
## DEFAULT SETTINGS and EXIT as a button; the touch controls play it as a pad, their pause button is Esc.  Under
## --touch's mouse touches the mouse's own events are left alone (each click would act twice).  Moves sound sub-bank 0's entry 1,
## the defaults and the leaving entry 8 (PauseMenu.SOUND_DECIDE).
## The pause menu's DEVICE OPTIONS opens it on the device's own settings (DeviceSettings: DEVICE_LAYOUT, one column) instead.
## Every change goes into the settings at once and is saved to OperatorSettings.PATH; the flow's own readers (attract sound,
## challengers, event mode, character change, stage select, fight count of a new run, training time) see it at once, a bout's
## (difficulty, round time, life bar, fight count, neutral guard, hit colour) from its next set-up, as each bout copies the
## settings then (Bout.match_setup).  The cabinet's own items stay out (docs/08 "out of scope"): the coin settings (free play,
## start / continue cost), the board's area (Japanese), and BARCODE & PASSWORD, which nothing ported reads (OperatorSettings).
## It runs on its own game frames (TICK) while the tree is paused.  Without sys_font.glb the texts fall back to Godot's font.

signal closed

enum Phase { OPEN, CLOSING, RELEASE, DONE }

const OPEN_KEY := KEY_F2                   # the cabinet's TEST switch on MAME's default keys
const TICK := 1.0 / 59.94
const CANVAS := Vector2(720, 448)          # the menu's frame, fitted into the viewport (the game's is 640 x 448) ..
const PIXEL_ASPECT := (4.0 / 3.0) / (640.0 / 448.0)   # .. with the game's pixels: its frame fills a 4:3 picture (BoutHud.fit_rect)
const TITLE := "GAME OPTIONS"
const TITLE_SCALE := Vector2(0.7, 0.7)     # the mode select's banner (PauseMenu.TITLE_SCALE)
const TITLE_RECT := Rect2(216, 12, 288, 47.5)   # style 6 at its narrowest (GameWindow.TITLE_MIN), centred on CANVAS
const COLUMNS_TOP := 72.0
const COLUMN_GAP := 44.0                   # between the two windows (their fills reach 11 px out, GameWindow.FRAMED_FILL_OUT)
const VALUE_GAP := 16.0                    # the least room between a label and its widest value
const ITEM_GAP := 5.0                      # the lists' gap (block +0x4c; the game's 16 leaves no room for 13 rows)
const FONT := SysFont.SMALL
const HEADING_COLOUR := 10                 # `$I10/`: INDEX_COLOURS' light orange (SysFont), the group headings
const DEVICE_TITLE := "DEVICE OPTIONS"
const PAD_NOTE := "UP / DOWN: SELECT     LEFT / RIGHT: CHANGE"
const KEY_NOTE := "     ESC: BACK"           # the keyboard's (DeviceSettings.keyboard)
const TOUCH_NOTE := "TAP A VALUE: LEFT HALF BACK, RIGHT HALF NEXT"
const GAME_NOTE := "SAVED AT ONCE; A BOUT IN PLAY KEEPS ITS OWN UNTIL THE NEXT"
const NOTE_SCALE := Vector2(0.75, 0.75)
const NOTE_GAP := 10.0                     # between the columns and the first note
const DIM := 0.75                          # the picture's darkening under the menu (the windows' fills are 0.67 opaque) ..
const DIM_FRAMES := 6.0                    # .. reached as the windows open (GameWindow.OPEN_FRAMES), gone as they close
const CONFIRM := Pad.BUTTONS | Pad.START
const CONFIRM_KEYS := [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
const SOUND_DECIDE := 8                    # sub-bank 0's entry 8: the defaults, the leaving (PauseMenu.SOUND_DECIDE)
const FALLBACK_SIZE := 14
const DEFAULTS := "DEFAULT SETTINGS"
const EXIT := "EXIT"

# [OperatorSettings property, the row's label under its heading (the test menu's text in the comment), the values' texts: an
# Array (by index of the item's list), a format of the value, or "" for OFF / ON]
const ROWS := [
	["difficulty", "DIFFICULTY", OperatorSettings.DIFFICULTIES],          # DIFFICULTY LEVEL <STANDARD>
	["fight_count", "FIGHT COUNT", "%d"],                                # FIGHT COUNT <STANDARD>
	["life_bar", "LIFE BAR", "%d%%"],                                    # LIFE BAR <STANDARD>
	["round_time", "ROUND TIME", "%d SEC"],                              # ROUND TIME <STANDARD>
	["character_change", "CHARACTER CHANGE", ""],                        # CHARACTER CHANGE AT CONTINUE
	["difficulty_legend", "DIFFICULTY", OperatorSettings.DIFFICULTIES],   # DIFFICULTY LEVEL <LEGEND>
	["challenger_legend", "CHALLENGER", ""],                             # CHALLENGER AT LEGEND
	["training_time", "ROUND TIME", "%d SEC"],                           # ROUND TIME <TRAINING>
	["challenger_training", "CHALLENGER", ""],                           # CHALLENGER AT TRAINING
	["fight_count_vs", "FIGHT COUNT", "%d"],                             # FIGHT COUNT <VS GAME>
	["life_bar_vs", "LIFE BAR", "%d%%"],                                 # LIFE BAR <VS GAME>
	["round_time_vs", "ROUND TIME", "%d SEC"],                           # ROUND TIME <VS GAME>
	["character_change_vs", "CHARACTER CHANGE", ""],                     # CHARACTER CHANGE AT VS GAME
	["stage_select_vs", "STAGE SELECT", ""],                             # STAGE SELECT <VS GAME>
	["neutral_guard", "NEUTRAL GUARD", ""],                              # NEUTRAL GUARD
	["hit_colour", "HIT COLOR", OperatorSettings.HIT_COLOURS],           # HIT COLOR
	["attract_sound", "SOUND IN ATTRACT", ""],                           # SOUND IN ATTRACT MODE
	["event_mode", "EVENT MODE", ""],                                    # EVENT MODE
]
# The two columns, top down: a heading (any other text), a row (a ROWS property), DEFAULTS or EXIT.
const LAYOUT := [
	["STANDARD", "difficulty", "fight_count", "life_bar", "round_time", "character_change",
		"LEGEND", "difficulty_legend", "challenger_legend",
		"TRAINING", "training_time", "challenger_training"],
	["VS GAME", "fight_count_vs", "life_bar_vs", "round_time_vs", "character_change_vs", "stage_select_vs",
		"GENERAL", "neutral_guard", "hit_colour", "attract_sound", "event_mode",
		DEFAULTS, EXIT],
]
# The device's page (DeviceSettings.ITEMS; ROWS' form).
const DEVICE_ROWS := [
	["touch_controls", "CONTROLS", DeviceSettings.TOUCH_MODES],
	["touch_macros", "MACROS", DeviceSettings.MACRO_SETS],
	["touch_size", "SIZE", "%d%%"],
	["vibration", "VIBRATION", ""],
	["frame", "FRAME", DeviceSettings.FRAMES],
	["scale_3d", "3D SCALE", "%d%%"],
]
const DEVICE_LAYOUT := [["TOUCH CONTROLS", "touch_controls", "touch_macros", "touch_size", "vibration",
	"SCREEN", "frame", "scale_3d", DEFAULTS, EXIT]]
# OperatorSettings.ITEMS left out, with the reason.
const EXCLUDED := {
	"barcode_password": "no ported reader (the password scene is out of scope)",
	"free_play": "coin mechanics (out of scope)",
	"start_cost": "coin mechanics (out of scope)",
	"continue_cost": "coin mechanics (out of scope)",
	"area": "the board's area: Japanese (out of scope)",
}

var settings: Object                       # the page's: OperatorSettings, or DeviceSettings on DEVICE_LAYOUT
var save_path := OperatorSettings.PATH     # "" saves nothing (the tests)
var layout: Array = LAYOUT                 # the columns: LAYOUT, DEVICE_LAYOUT
var title := TITLE
var notes := PackedStringArray()           # the lines under the columns
var play_sound := Callable()               # (sub-bank 0 entry) -> void: the arcade's (ArcadeSound.ui_sound)
var title_win: GameWindow
var columns: Array[GameWindow] = []
var column := 0                            # the cursor's column; its row is that window's cursor
var phase := Phase.OPEN
var dim := 0.0                             # the darkening drawn now
var frames := 0                            # game frames since the menu opened
var _held := 0                             # both pads' held bits at the last frame
var _key_confirm := false                  # Enter / Space this frame
var _out := 0.0                            # frames of the closing
var _was_paused := false
var _acc := 0.0


func _init(s: Object, path := OperatorSettings.PATH, page := LAYOUT, page_title := TITLE) -> void:
	settings = s
	save_path = path
	layout = page
	title = page_title
	notes = notes_of(page == LAYOUT, DeviceSettings.keyboard, DeviceSettings.touch_screen)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP     # the scene under it takes no clicks
	process_mode = Node.PROCESS_MODE_ALWAYS
	var sf := SysFont.shared()
	var u := [GameWindow.UNSET, GameWindow.UNSET]
	title_win = GameWindow.new(TITLE_RECT, u, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_TITLE)
	title_win.set_text(title, SysFont.LARGE, true, true, true)
	title_win.text_scale = TITLE_SCALE
	var sizes := []
	for col in layout:
		sizes.append(column_size(col, sf))
	var height := 0.0
	var total := COLUMN_GAP * (layout.size() - 1)
	for sz in sizes:
		height = maxf(height, sz.y)
		total += sz.x
	var x := (CANVAS.x - total) * 0.5
	for c in layout.size():
		var w := GameWindow.new(Rect2(x, COLUMNS_TOP, sizes[c].x, height), u, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_FRAMED)
		w.set_text("", FONT, true, false, false)
		w.item_gap = ITEM_GAP
		var texts := []
		for name in layout[c]:
			texts.append(_item_text(name))
		w.set_list(texts, GameWindow.CODE_ACTIVE)
		for i in texts.size():
			if kind_of(layout[c][i]) == "heading":
				w.codes[i] = GameWindow.CODE_BAR          # the cursor cannot take it (FUN_002d5450)
		w.top += height - sizes[c].y                     # the shorter column's rows from the top, as the taller's
		w.cursor = _first(c)
		columns.append(w)
		x += sizes[c].x + COLUMN_GAP
	columns[0].active = true
	Pad.touch.restart()                      # no touch made before the menu is one of its presses
	_held = _pads()                          # the press that opened the menu is no new press


## A LAYOUT entry's kind: "row", "defaults", "exit" or "heading".
static func kind_of(name: String) -> String:
	if name == DEFAULTS:
		return "defaults"
	if name == EXIT:
		return "exit"
	return "row" if not row_of(name).is_empty() else "heading"


## The lines under the columns: the pad's (with Esc on a keyboard), the touches' on a touch screen, the game page's note.
static func notes_of(game_page: bool, keyboard: bool, touch: bool) -> PackedStringArray:
	var out := PackedStringArray([PAD_NOTE + (KEY_NOTE if keyboard else "")])
	if touch:
		out.append(TOUCH_NOTE)
	if game_page:
		out.append(GAME_NOTE)
	return out


## The ROWS (or DEVICE_ROWS) row of the property `prop` ([] none).
static func row_of(prop: String) -> Array:
	for row in ROWS + DEVICE_ROWS:
		if row[0] == prop:
			return row
	return []


## The values' texts of `row` in the order of its item's list.
static func value_texts(row: Array) -> PackedStringArray:
	var out := PackedStringArray()
	var fmt: Variant = row[2]
	if fmt is String and fmt == "":
		return PackedStringArray(["OFF", "ON"])
	for v in values_of(row[0]):
		out.append(str(fmt[v]) if fmt is Array else fmt % v)
	return out


## The values of OperatorSettings' (or DeviceSettings') item `prop` ([false, true] for a flag).
static func values_of(prop: String) -> Array:
	for it in OperatorSettings.ITEMS + DeviceSettings.ITEMS:
		if it[0] == prop:
			return [false, true] if (it[1] as Array).is_empty() else it[1]
	return []


## A text for the text engine: '%' is a code there, "%%" draws one.
static func engine_text(t: String) -> String:
	return t.replace("%", "%%")


## An entry's line in its window: a heading in HEADING_COLOUR, a row's label, a button's text.
static func _item_text(name: String) -> String:
	match kind_of(name):
		"row":
			return row_of(name)[1]
		"heading":
			return "$I%d/%s" % [HEADING_COLOUR, name]
	return name


## A line's width in the menu's font (Godot's fallback font without the game's).
static func text_width(t: String, sf: SysFont) -> float:
	if sf != null and sf.ok:
		return GameWindow.line_size(engine_text(t), sf, FONT, true).x
	return ThemeDB.fallback_font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE).x


## The width an entry needs: a row's label, VALUE_GAP and its widest value; a heading's or a button's text.
static func entry_width(name: String, sf: SysFont) -> float:
	if kind_of(name) != "row":
		return text_width(name, sf)
	var row := row_of(name)
	var widest := 0.0
	for t in value_texts(row):
		widest = maxf(widest, text_width(t, sf))
	return text_width(row[1], sf) + VALUE_GAP + widest


## A column's window size (`entries` its layout's): its widest entry + 8 px either side (at least the window's 104), the list's
## height (FUN_002c74b0 cases 2 .. 4 with ITEM_GAP).
static func column_size(entries: Array, sf: SysFont) -> Vector2:
	var w := GameWindow.MIN_SIZE.x
	var texts := []
	for name in entries:
		w = maxf(w, entry_width(name, sf) + GameWindow.TEXT_LEFT * 2.0)
		texts.append(_item_text(name))
	var n: int = texts.size()
	var h := GameWindow.list_size("", texts, sf, FONT, true, ITEM_GAP).y if sf != null and sf.ok \
			else GameWindow.TOP * 2.0 + n * (FALLBACK_SIZE + ITEM_GAP)
	return Vector2(w, h)


## Column `c`'s first row the cursor can take.
func _first(c: int) -> int:
	for i in layout[c].size():
		if kind_of(layout[c][i]) != "heading":
			return i
	return 0


## Pauses the tree (the flow, the scene and their sounds) while the menu is open.
func open(tree: SceneTree) -> void:
	_was_paused = tree.paused
	tree.paused = true


## The cursor's entry (a ROWS property, DEFAULTS or EXIT).
func cursor_entry() -> String:
	return layout[column][columns[column].cursor]


## The cursor onto the entry `name` (no sound).
func focus(name: String) -> void:
	for c in layout.size():
		var i: int = layout[c].find(name)
		if i >= 0 and kind_of(name) != "heading":
			_set_cursor(c, i)
			return


func _set_cursor(c: int, i: int) -> void:
	column = c
	columns[c].cursor = i
	for k in columns.size():
		columns[k].active = k == c


## The cursor `d` rows on (1 down, -1 up) past the headings, from the end of a column into the next one and round.
func move(d: int) -> void:
	var c := column
	var i := columns[c].cursor
	for _k in layout.reduce(func(n: int, col: Array) -> int: return n + col.size(), 0):
		i += d
		if i < 0 or i >= layout[c].size():
			c = posmod(c + d, layout.size())
			i = 0 if d > 0 else layout[c].size() - 1
		if kind_of(layout[c][i]) != "heading":
			break
	_set_cursor(c, i)
	_sound(GameWindow.SOUND_CURSOR)


## Value `index` of `prop`'s list into the settings, saved.
func choose(prop: String, index: int) -> void:
	settings.set(prop, values_of(prop)[index])
	_save()


## The setting `prop` `d` values on (1 the next, -1 the one before), round its list.
func change(prop: String, d: int) -> void:
	var values := values_of(prop)
	var i := values.find(settings.get(prop))
	choose(prop, posmod((i if i >= 0 else 0) + d, values.size()))
	_sound(GameWindow.SOUND_CURSOR)


## A button on the cursor's entry: the next value of a setting, the defaults, or the leaving.
func confirm() -> void:
	var name := cursor_entry()
	match kind_of(name):
		"row":
			change(name, 1)
		"defaults":
			reset_defaults()
			_sound(SOUND_DECIDE)
		"exit":
			leave()


## Every item of the page back to its default (the test menu's on the game page); the excluded ones keep theirs.
func reset_defaults() -> void:
	var d: Object = settings.get_script().new()
	for col in layout:
		for name in col:
			if kind_of(name) == "row":
				settings.set(name, d.get(name))
	_save()


## The windows close, then the menu ends (`close`).
func leave() -> void:
	if phase != Phase.OPEN:
		return
	phase = Phase.CLOSING
	title_win.close()
	for w in columns:
		w.close()
	_sound(SOUND_DECIDE)


## The menu's end at once: the pause as it was before, `closed`, the node freed.
func close() -> void:
	if phase == Phase.DONE:
		return
	phase = Phase.DONE
	if is_inside_tree():
		get_tree().paused = _was_paused
	closed.emit()
	queue_free()


func _save() -> void:
	if save_path == "":
		return
	var err: Error = settings.save_to(save_path)
	if err != OK:
		push_error("SettingsMenu: saving %s failed (%s)" % [save_path, error_string(err)])


func _process(delta: float) -> void:
	_acc = minf(_acc + delta, TICK * 4)
	while _acc >= TICK and phase != Phase.DONE:
		_acc -= TICK
		step(_pads())


## One game frame with both pads' held bits `held`: the input once the windows stand, then the windows and the dim.
func step(held: int) -> void:
	var new := held & ~_held
	_held = held
	frames += 1
	if standing():
		if new & Pad.UP:
			move(-1)
		elif new & Pad.DOWN:
			move(1)
		elif new & (Pad.LEFT | Pad.RIGHT):
			if kind_of(cursor_entry()) == "row":
				change(cursor_entry(), -1 if new & Pad.LEFT else 1)
		elif new & CONFIRM or _key_confirm:
			confirm()
	_key_confirm = false
	title_win.step()
	for w in columns:
		w.step(0)                            # the cursor is the menu's (`move`), across both windows
	match phase:
		Phase.OPEN:
			dim = minf(DIM, DIM * frames / DIM_FRAMES)
		Phase.CLOSING:
			_out += 1.0
			dim = DIM * maxf(0.0, 1.0 - _out / DIM_FRAMES)
			if columns.all(func(w: GameWindow) -> bool: return w.state() == GameWindow.HIDDEN):
				phase = Phase.RELEASE
	if phase == Phase.RELEASE and held & CONFIRM == 0:
		close()
		return
	queue_redraw()


## The windows stand and take input.
func standing() -> bool:
	return phase == Phase.OPEN and columns[column].state() == GameWindow.STANDING


func _input(event: InputEvent) -> void:
	if phase != Phase.OPEN:
		return
	if Pad.back_pressed(event):
		leave()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := Pad.key_of(event)
		if key == OPEN_KEY or key == KEY_ESCAPE:
			leave()
			get_viewport().set_input_as_handled()
		elif key in CONFIRM_KEYS:
			_key_confirm = true
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and event.pressed and standing():
		if _point(event.position):
			tap(canvas_xform().affine_inverse() * event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouse and Input.is_emulating_touch_from_mouse():
		return                                   # --touch: the mouse's touches act, not its clicks too
	elif event is InputEventMouseMotion and standing():
		_point(event.position)
	elif event is InputEventMouseButton and event.pressed and standing():
		if _point(event.position) and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if event.button_index == MOUSE_BUTTON_RIGHT and kind_of(cursor_entry()) == "row":
				change(cursor_entry(), -1)
			elif event.button_index == MOUSE_BUTTON_LEFT:
				confirm()
			get_viewport().set_input_as_handled()


## A touch at `p` (on CANVAS) on the cursor's row: a setting's value (the row's right half) a step back on its left half, on on
## its right half, the setting's name nothing more (the cursor came); a button.
func tap(p: Vector2) -> void:
	if kind_of(cursor_entry()) != "row":
		confirm()
		return
	var r := row_rect(column, columns[column].cursor)
	if p.x >= r.get_center().x:
		change(cursor_entry(), -1 if p.x < r.position.x + r.size.x * 0.75 else 1)


## The row under the pointer at `at` (viewport pixels) takes the cursor; true when there is one.
func _point(at: Vector2) -> bool:
	var e := entry_at(at)
	if e.x < 0:
		return false
	if e.x != column or e.y != columns[e.x].cursor:
		_set_cursor(e.x, e.y)
		_sound(GameWindow.SOUND_CURSOR)
	return true


## The entry under `at` (viewport pixels) as (column, row), (-1, -1) none: a setting's row, DEFAULT SETTINGS or EXIT.
func entry_at(at: Vector2) -> Vector2i:
	var p := canvas_xform().affine_inverse() * at
	for c in columns.size():
		for i in layout[c].size():
			if kind_of(layout[c][i]) != "heading" and row_rect(c, i).has_point(p):
				return Vector2i(c, i)
	return Vector2i(-1, -1)


## A touch at `at` (viewport pixels) is the menu's (the touch controls leave it, TouchView.menu_hit): a row.
func claims(at: Vector2) -> bool:
	return entry_at(at).x >= 0


## Row `i` of column `c` on CANVAS: its cursor bar's rectangle.
func row_rect(c: int, i: int) -> Rect2:
	var w := columns[c]
	var sf := SysFont.shared()
	if sf.ok:
		return w.bar_rect(i, sf)
	return Rect2(w.rect.position.x, _fallback_y(w, i) - GameWindow.BAR_PAD.x, w.rect.size.x, FALLBACK_SIZE + GameWindow.BAR_PAD.y)


## CANVAS into the control: as large as fits, centred, its pixels as the game frame's (PIXEL_ASPECT wide for 1 high).
func canvas_xform() -> Transform2D:
	var s := minf(size.x / (CANVAS.x * PIXEL_ASPECT), size.y / CANVAS.y)
	var sc := Vector2(s * PIXEL_ASPECT, s)
	return Transform2D(0, sc, 0, (size - CANVAS * sc) * 0.5)


func _sound(n: int) -> void:
	if n >= 0 and play_sound.is_valid():
		play_sound.call(n)


static func _pads() -> int:
	return Pad.held(0, &"options") | Pad.held(1, &"options")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, dim))
	draw_set_transform_matrix(canvas_xform())
	var sf := SysFont.shared()
	title_win.draw(self, sf, frames)
	if not sf.ok and title_win.content_shown():
		_fallback_line(title, Vector2((CANVAS.x - text_width(title, sf)) * 0.5, TITLE_RECT.get_center().y - FALLBACK_SIZE * 0.5),
				Color.WHITE)
	for c in columns.size():
		columns[c].draw(self, sf, frames)
		if columns[c].content_shown():
			_draw_values(c, sf)
	if columns[0].content_shown():
		_draw_notes(sf)
	draw_set_transform_matrix(Transform2D.IDENTITY)


## Each row's value right-aligned on its row (8 px in from the window's right), in the row's colour.
func _draw_values(c: int, sf: SysFont) -> void:
	var w := columns[c]
	for i in layout[c].size():
		var name: String = layout[c][i]
		var k := kind_of(name)
		var colour: Color = w.item_look(i, frames).colour
		if not sf.ok:
			var text: String = _item_text(name) if k != "heading" else name
			_fallback_line(text, Vector2(w.rect.position.x + GameWindow.TEXT_LEFT, _fallback_y(w, i)),
					Color(1.0, 0.75, 0.55) if k == "heading" else colour)
		if k != "row":
			continue
		var t := value_text(name)
		var right := w.rect.end.x - GameWindow.TEXT_LEFT
		if sf.ok:
			var e := engine_text(t)
			w.draw_line(self, sf, e, Vector2(right - text_width(t, sf), w.item_y(i, sf)), colour)
		else:
			_fallback_line(t, Vector2(right - text_width(t, sf), _fallback_y(w, i)), colour)


## The setting `prop`'s value now as its text.
func value_text(prop: String) -> String:
	var i := values_of(prop).find(settings.get(prop))
	var texts := value_texts(row_of(prop))
	return texts[i] if i >= 0 else str(settings.get(prop))


## The notes under the columns, centred, grey.
func _draw_notes(sf: SysFont) -> void:
	var y := columns[0].rect.end.y + NOTE_GAP
	var grey := Color(GameWindow.GREY, GameWindow.GREY, GameWindow.GREY)
	for t in notes:
		if sf.ok:
			var sz := sf.measure(t, FONT, true, NOTE_SCALE)
			sf.draw(self, t, Vector2((CANVAS.x - sz.x) * 0.5, y), FONT, true, 0, grey, NOTE_SCALE)
			y += sz.y + GameWindow.LINE_GAP
		else:
			_fallback_line(t, Vector2((CANVAS.x - text_width(t, sf)) * 0.5, y), grey)
			y += FALLBACK_SIZE + GameWindow.LINE_GAP


## The bottom of the last note on CANVAS.
func notes_bottom() -> float:
	var sf := SysFont.shared()
	var y := columns[0].rect.end.y + NOTE_GAP
	for t in notes:
		y += (sf.measure(t, FONT, true, NOTE_SCALE).y if sf.ok else float(FALLBACK_SIZE)) + GameWindow.LINE_GAP
	return y - GameWindow.LINE_GAP


## Without the game's font: row `i`'s top, from the window's top down.
func _fallback_y(w: GameWindow, i: int) -> float:
	return w.rect.position.y + GameWindow.TOP + i * (FALLBACK_SIZE + ITEM_GAP)


func _fallback_line(t: String, at: Vector2, colour: Color) -> void:
	draw_string(ThemeDB.fallback_font, at + Vector2(0, FALLBACK_SIZE * 0.85), t, HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE,
			colour)
