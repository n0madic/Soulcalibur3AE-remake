extends SceneTree
## Tests of the game options (game/settings_menu.gd, SettingsMenu): its rows against OperatorSettings.ITEMS and its layout, the
## values' texts, the two columns inside the menu's frame (with sys_font.glb), a choice into the settings and their file, the
## defaults, the cursor across the columns, Left / Right and the buttons, the mouse, EXIT and Esc, the pause while open, the
## start-up hint (game/settings_hint.gd, SettingsHint) and the arcade's F2 (game/arcade.gd open_settings).
##
##   godot --headless --path remake --script res://tests/test_settings_menu.gd

const TMP := "user://test_settings_menu.cfg"

var failures := 0


## On the first frame: the root and the autoloads are in the tree only then (a control's _ready, get_tree).
func _process(_delta: float) -> bool:
	_rows()
	_texts()
	_layout()
	_menu()
	_hint()
	_arcade()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
	return true


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Every operator item is a row or left out with a reason, once; every row in the layout once.
func _rows() -> void:
	var rows := {}
	for row in SettingsMenu.ROWS:
		check(not rows.has(row[0]), "%s: one row" % row[0])
		rows[row[0]] = true
		check(not SettingsMenu.EXCLUDED.has(row[0]), "%s: a row and not excluded" % row[0])
		check(not SettingsMenu.values_of(row[0]).is_empty(), "%s: an item of OperatorSettings" % row[0])
	for it in OperatorSettings.ITEMS:
		check(rows.has(it[0]) or SettingsMenu.EXCLUDED.has(it[0]), "%s: in the menu or excluded" % it[0])
	for k in ["free_play", "start_cost", "continue_cost", "area", "barcode_password"]:
		check(not rows.has(k), "%s: not in the menu (out of scope or unread)" % k)
	var placed := {}
	var headings := 0
	for col in SettingsMenu.LAYOUT:
		check(SettingsMenu.kind_of(col[0]) == "heading", "a column opens with a heading (%s)" % col[0])
		for name in col:
			if SettingsMenu.kind_of(name) == "heading":
				headings += 1
			else:
				check(not placed.has(name), "%s: once in the layout" % name)
				placed[name] = true
	for row in SettingsMenu.ROWS:
		check(placed.has(row[0]), "%s: in the layout" % row[0])
	check(placed.has(SettingsMenu.DEFAULTS) and placed.has(SettingsMenu.EXIT), "DEFAULT SETTINGS and EXIT in the layout")
	check(headings == 5, "five headings (%d)" % headings)


func _texts() -> void:
	for row in SettingsMenu.ROWS:
		check(SettingsMenu.value_texts(row).size() == SettingsMenu.values_of(row[0]).size(), "%s: a text per value" % row[0])
	check(SettingsMenu.value_texts(SettingsMenu.row_of("difficulty"))[5] == "EXTREMELY HARD", "difficulty's texts")
	check(SettingsMenu.value_texts(SettingsMenu.row_of("hit_colour")) == PackedStringArray(["NORMAL", "MILD"]), "hit colour's texts")
	check(SettingsMenu.value_texts(SettingsMenu.row_of("life_bar"))[0] == "80%", "life bar's texts")
	check(SettingsMenu.value_texts(SettingsMenu.row_of("training_time"))[2] == "300 SEC", "training time's texts")
	check(SettingsMenu.value_texts(SettingsMenu.row_of("neutral_guard")) == PackedStringArray(["OFF", "ON"]), "a flag's texts")
	check(SettingsMenu.engine_text("100%") == "100%%", "'%' doubled for the text engine")


## With the game's font: both columns, the title and the notes inside CANVAS, apart; every row's label, the gap and its widest
## value inside its window (no scrolling); the rows inside their windows.
func _layout() -> void:
	var sf := SysFont.shared()
	if not sf.ok:
		print("settings menu: layout checks skipped (no sys_font.glb: make import)")
		return
	var menu := SettingsMenu.new(OperatorSettings.new(), "")
	var out := GameWindow.FRAMED_FILL_OUT
	var a := menu.columns[0].rect
	var b := menu.columns[1].rect
	check(a.position.x - out >= 0.0 and b.end.x + out <= SettingsMenu.CANVAS.x, "the columns inside CANVAS (%s, %s)" % [a, b])
	check(a.end.x + out * 2.0 <= b.position.x, "the columns apart")
	check(a.size.y == b.size.y and a.position.y == b.position.y, "the columns of one height")
	check(SettingsMenu.TITLE_RECT.end.y <= a.position.y, "the title above the columns")
	check(menu.notes_bottom() <= SettingsMenu.CANVAS.y, "the notes inside CANVAS (%s)" % menu.notes_bottom())
	for c in SettingsMenu.LAYOUT.size():
		var w := menu.columns[c]
		var inner := w.rect.size.x - GameWindow.TEXT_LEFT * 2.0
		for i in SettingsMenu.LAYOUT[c].size():
			var name: String = SettingsMenu.LAYOUT[c][i]
			check(SettingsMenu.entry_width(name, sf) <= inner, "%s: fits its window" % name)
			var r := menu.row_rect(c, i)
			check(r.position.y >= w.rect.position.y and r.end.y <= w.rect.end.y, "%s: inside its window" % name)
			if i > 0:
				check(r.position.y > menu.row_rect(c, i - 1).position.y, "%s: below the row before" % name)
		check(menu.row_rect(c, 0).position.y - w.rect.position.y == menu.row_rect(0, 0).position.y - a.position.y,
				"column %d's rows from the same top" % c)
	menu.free()


func _stand(menu: SettingsMenu) -> void:
	for _i in GameWindow.OPEN_FRAMES + 3:
		menu.step(0)


func _press(menu: SettingsMenu, bits: int) -> void:
	menu.step(bits)
	menu.step(0)


func _menu() -> void:
	var s := OperatorSettings.new()
	s.round_time = 60
	s.neutral_guard = true
	s.free_play = false
	s.area = OperatorSettings.AREA_JAPAN
	var menu := SettingsMenu.new(s, TMP)
	var sounds := []
	menu.play_sound = func(n: int) -> void: sounds.append(n)
	root.add_child(menu)
	check(menu.value_text("round_time") == "60 SEC", "a row shows its setting (60 SEC)")
	check(menu.value_text("neutral_guard") == "ON", "a flag on shows ON")
	menu.choose("life_bar", 4)
	check(s.life_bar == 120, "a choice sets the value")
	var t := OperatorSettings.new()
	check(t.load_from(TMP) == OK and t.life_bar == 120 and t.round_time == 60, "a choice is saved with the others")
	menu.reset_defaults()
	check(s.round_time == 40 and s.life_bar == 100 and s.fight_count == 2 and not s.neutral_guard, "the defaults")
	check(menu.value_text("round_time") == "40 SEC", "the rows show the defaults")
	check(not s.free_play and s.area == OperatorSettings.AREA_JAPAN, "the defaults keep the excluded items")
	# The pause; no input before the windows stand.
	paused = false
	menu.open(self)
	check(paused, "open: the tree paused")
	check(menu.process_mode == Node.PROCESS_MODE_ALWAYS, "the menu runs while the tree is paused")
	check(menu.cursor_entry() == "difficulty", "the cursor on the first row, past the heading")
	_press(menu, Pad.DOWN)
	check(menu.cursor_entry() == "difficulty" and sounds.is_empty(), "no move before the windows stand")
	_stand(menu)
	check(menu.standing(), "the windows stand")
	check(is_equal_approx(menu.dim, SettingsMenu.DIM), "the picture dimmed to %s (%s)" % [SettingsMenu.DIM, menu.dim])
	# The cursor: down past the headings, from one column into the other and round.
	_press(menu, Pad.DOWN)
	check(menu.cursor_entry() == "fight_count", "Down moves the cursor")
	_press(menu, Pad.UP)
	_press(menu, Pad.UP)
	check(menu.cursor_entry() == SettingsMenu.EXIT and menu.column == 1, "Up from the first row wraps to EXIT")
	_press(menu, Pad.DOWN)
	check(menu.cursor_entry() == "difficulty" and menu.column == 0, "Down from EXIT wraps to the first row")
	menu.focus("character_change")
	_press(menu, Pad.DOWN)
	check(menu.cursor_entry() == "difficulty_legend", "Down passes a heading")
	menu.focus("challenger_training")
	_press(menu, Pad.DOWN)
	check(menu.cursor_entry() == "fight_count_vs" and menu.column == 1, "Down from the first column's end into the second")
	check(menu.columns[1].active and not menu.columns[0].active, "the bar on the cursor's column only")
	check(sounds.size() == 6 and sounds.all(func(n: int) -> bool: return n == GameWindow.SOUND_CURSOR),
			"each move sounds sub-bank 0's entry 1 (%s)" % [sounds])
	# Left / Right step the cursor's setting round its list, saved; a button steps it on.
	menu.focus("difficulty")
	_press(menu, Pad.RIGHT)
	check(s.difficulty == 2, "Right: the next value (HARD)")
	for i in 3:
		_press(menu, Pad.LEFT)
	check(s.difficulty == 5 and menu.value_text("difficulty") == "EXTREMELY HARD", "Left past the first value wraps")
	check(t.load_from(TMP) == OK and t.difficulty == 5, "a step is saved")
	_press(menu, Pad.A)
	check(s.difficulty == 0, "a button: the next value, round the list (EASY)")
	menu._key_confirm = true
	menu.step(0)
	check(s.difficulty == 1, "Enter / Space: the same")
	# DEFAULT SETTINGS; Left / Right on a button do nothing.
	s.round_time = 60
	menu.focus(SettingsMenu.DEFAULTS)
	var n := sounds.size()
	_press(menu, Pad.RIGHT)
	check(s.round_time == 60 and sounds.size() == n, "Right on a button: nothing")
	_press(menu, Pad.K)
	check(s.round_time == 40 and s.difficulty == 1, "DEFAULT SETTINGS: the defaults")
	check(sounds.back() == SettingsMenu.SOUND_DECIDE, "DEFAULT SETTINGS sounds entry 8")
	# The mouse: a row under the pointer takes the cursor, a left click is a button, a right click steps back.
	check(menu.size.x > 0.0 and menu.size.y > 0.0, "the menu covers the viewport (%s)" % menu.size)
	var x := menu.canvas_xform()
	check(is_equal_approx(x.x.x / x.y.y, SettingsMenu.PIXEL_ASPECT), "the menu's pixels shaped as the game frame's")
	var far := x * SettingsMenu.CANVAS
	var near := x * Vector2.ZERO
	check(near.x >= -0.5 and near.y >= -0.5 and far.x <= menu.size.x + 0.5 and far.y <= menu.size.y + 0.5,
			"the menu's frame inside the view (%s .. %s)" % [near, far])
	var at := x * menu.row_rect(1, SettingsMenu.LAYOUT[1].find("event_mode")).get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = at
	menu._input(motion)
	check(menu.cursor_entry() == "event_mode", "the pointer moves the cursor (%s)" % menu.cursor_entry())
	var click := InputEventMouseButton.new()
	click.position = at
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	menu._input(click)
	check(s.event_mode, "a left click: the next value")
	click.button_index = MOUSE_BUTTON_RIGHT
	menu._input(click)
	check(not s.event_mode, "a right click: the value before")
	motion.position = x * Vector2(SettingsMenu.CANVAS.x * 0.5, 4.0)
	menu._input(motion)
	check(menu.cursor_entry() == "event_mode", "the pointer off the rows leaves the cursor")
	# EXIT: the windows close, then the menu ends and gives the tree back.
	var ends := []
	menu.closed.connect(func() -> void: ends.append(paused))
	menu.focus(SettingsMenu.EXIT)
	menu.step(0)
	menu.step(Pad.START)
	check(menu.phase == SettingsMenu.Phase.CLOSING and ends.is_empty(), "EXIT: the windows close")
	check(sounds.back() == SettingsMenu.SOUND_DECIDE, "EXIT sounds entry 8")
	for _i in 30:                                          # Start held: the windows shut, no end yet
		menu.step(Pad.START)
	check(menu.columns.all(func(w: GameWindow) -> bool: return w.state() == GameWindow.HIDDEN), "EXIT: the windows closed")
	check(ends.is_empty() and menu.phase == SettingsMenu.Phase.RELEASE and paused, "no end while a button is held")
	menu.step(0)
	check(ends.size() == 1 and not paused, "let go: closed once, the tree runs again (%s)" % [ends])
	check(menu.dim == 0.0, "the dim gone as the windows closed")
	check(menu.is_queued_for_deletion(), "EXIT: the menu goes")
	# Esc leaves too.
	var esc_menu := SettingsMenu.new(s, "")
	root.add_child(esc_menu)
	esc_menu.open(self)
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	esc_menu._input(esc)
	for _i in 30:
		if esc_menu.phase != SettingsMenu.Phase.DONE:
			esc_menu.step(0)
	check(not paused and esc_menu.is_queued_for_deletion(), "Esc: the menu goes and the tree runs again")


## The start-up hint: full while held, fading over FADE, then gone; finish() ends it at once.
func _hint() -> void:
	var h := SettingsHint.new()
	root.add_child(h)
	check(h.visible and h.alpha() == 1.0, "the hint shows from the start")
	for i in SettingsHint.HOLD:
		h.step()
	check(h.alpha() == 1.0 and h.visible, "held full for HOLD frames")
	for i in SettingsHint.FADE / 2:
		h.step()
	check(is_equal_approx(h.alpha(), 0.5), "half faded half-way through the fade (%.2f)" % h.alpha())
	for i in SettingsHint.FADE:
		h.step()
	check(h.done() and not h.visible and h.alpha() == 0.0, "gone after the fade")
	var g := SettingsHint.new()
	root.add_child(g)
	g.finish()
	check(g.done() and not g.visible, "finish: gone at once")
	h.free()
	g.free()


## The arcade's F2 opens the menu on the flow's settings, once; closing it lets a new one open.
func _arcade() -> void:
	var arc := root.get_node_or_null("Arcade")
	check(arc != null, "the Arcade autoload")
	if arc == null:
		return
	arc.flow = GameFlow.new(GameRng.new())
	arc._hint = SettingsHint.new()
	arc.add_child(arc._hint)
	var f2 := InputEventKey.new()
	f2.physical_keycode = SettingsMenu.OPEN_KEY
	f2.pressed = true
	arc._input(f2)
	var menu: SettingsMenu = arc._menu
	check(menu != null and menu.settings == arc.flow.settings, "F2: the menu on the flow's settings")
	check(menu != null and menu.play_sound.is_valid(), "F2: the menu sounds through the arcade")
	check(paused, "F2: the game paused")
	check(arc._hint.done() and not arc._hint.visible, "F2: the start-up hint ends")
	arc._input(f2)
	check(arc._menu == menu and arc.get_children().filter(func(c: Node) -> bool: return c is SettingsMenu).size() == 1,
			"a second F2 while paused opens no second menu")
	if menu:
		menu.save_path = ""                                  # the player's own file untouched
		menu.close()
	check(arc._menu == null and not paused, "closed: the arcade's menu gone and the game running")
	arc._hint.free()
	arc._hint = null
	arc.flow = null
