extends Control
## The character select (docs/08 phase 4, functional): the game's 30-cell grid (Roster.GRID, 10 x 3), each side's cursor, costume,
## colour and weapon, then the stage select on the stage grid (Roster.STAGE_GRID, the same 10 x 3), then the bout in the viewer.  The
## state and the rules are SelectModel's (engine/select_model.gd); this is the view.  Behind it runs the 3D half (SelectView3D: the
## select camera, the mode's background and each side's preview fighter on its cursor's cell, which plays its confirm motion once
## its side has chosen) and over it the 2D half (SelectView2D: the game's background sprites, cells, cursors, title, timer, names
## and RANDOM box); without their files a Control grid stands alone.  The select runs at the game's 59.94 frames a second: the
## 40-second timer confirms the sides still choosing when it runs out, and 121 frames after both have chosen the stage select opens
## (its own 40 seconds, then its cursor's stage is taken).  The select's music (track 0x62 at 0.56, down to 0.35 in the stage
## select), its interface sounds and the previews' lines play under the flow on the flow's Bgm, on its own on a Bgm of its own
## (GameFlow.select_music) and an ArcadeSound under the tree's root; the music stops when the select leaves.
##
## The select reads each side's pad (Pad: its keys and joypad) as the game does [select_b03.c]: the directions move, A / B / K
## confirm (not in the first SelectModel.CONFIRM_FROM frames), G steps the variant on and the pad's bit 0x4 back.  The remake's
## own: Q / , or L1 for that bit, R / / or R1 = weapon, Space / Enter = confirm P1 / P2, Esc = quit.  Stage select: the pad of the
## side that picks the stage moves its cursor, its A / B / K (or Space / Enter) = fight, Backspace / Esc = back to the fighters.
## The viewer's Backspace returns here.  M (before a pick, the select on its own) or --legend switches to the Legend mode
## (SelectModel.legend_mode; under the flow on its player's side): the player's pad picks the own fighter, then the Legend to
## challenge, and the run starts (game/legend_flow.gd, LegendFlow) 121 frames later.
##
##   godot --path remake res://select/select.tscn [--legend | --training-side=SIDE] [--lang=ja] [--cursor=P1CELL,P2CELL] [--pick | --confirm]
##     [--screenshot=PNG --shot-frames=N]
##
## Under the arcade's game flow (GameFlow.current in scene 0x0b, game/arcade.gd) the mode comes from the mode select: the Legend
## mode's select switches itself on, and the choices go back to the flow (GameFlow.select_done) instead of the viewer; the
## player's side is the human one, the other the computer's.  In the Standard mode only the player picks (the other side has no
## pick, SelectModel.solo) and there is no stage select: the run gives the opponent and the stage.  In training the player picks
## both fighters (its own, then the computer's: SelectModel.training_mode) with its own keys, then the stage.

const VIEWER := "res://viewer/viewer.tscn"
const CURSOR_COLORS := [Color(0.35, 0.6, 1.0), Color(1.0, 0.45, 0.35)]
const BASE_COLOR := Color(0.16, 0.16, 0.18)
const OFF_COLOR := Color(0.1, 0.1, 0.1)
const CELL_ALPHA_3D := 0.7                 # the cells' opacity over the 3D half
const STAGE_MUSIC_LEVEL := 0.349999994      # the stage select's music level (FUN_0027dba0(-1, 0.35, 180, 0))
const STAGE_MUSIC_FRAMES := 0xb4
const FIGHTERS_MUSIC_LEVEL := 0.56         # back from it to the fighters (FUN_002609f0: FUN_0027d5e8(-1, 0.56, 60, 0))
const FIGHTERS_MUSIC_FRAMES := 0x3c
const STAGE_SIDE := 0                      # the side that picks the stage on its own (no flow: P1's pad)
const TICK := 1.0 / 59.94
const WEAPON := Pad.WEAPON                 # the remake's weapon step, above the pad word's 16 bits
## The select's keys besides the pads' (key -> side, bits) and joypad buttons (button -> bits).
const EXTRA_KEYS := {KEY_SPACE: Vector2i(0, Pad.A), KEY_ENTER: Vector2i(1, Pad.A), KEY_KP_ENTER: Vector2i(1, Pad.A),
	KEY_Q: Vector2i(0, Pad.PREV), KEY_COMMA: Vector2i(1, Pad.PREV), KEY_R: Vector2i(0, WEAPON), KEY_SLASH: Vector2i(1, WEAPON)}
const EXTRA_BUTTONS := {JOY_BUTTON_LEFT_SHOULDER: Pad.PREV, JOY_BUTTON_RIGHT_SHOULDER: WEAPON}
const LEGEND_KEY := KEY_M                  # the Legend mode on the select on its own (L is P2's right)
const PAD_HELP := ["P1: arrows  Z / X / C confirm  V / Q variant  R weapon", "P2: I J K L  Y / U / O confirm  P / , variant  / weapon"]
const STAGE_HELP := [["arrows", "Z / X / C"], ["I J K L", "Y / U / O"]]
const BOX_MARGIN := 16
const HELP_TOP := 60.0                     # the key help's top in the 2D half's frame: under its "COSTUME n" and "SELECT STAGE",
const HELP_WIDE := 308.0                   # its far end from its edge: clear of the windows on the other half,
const HELP_FONT := 10.0                    # and its font's size, all in lines of the 448
const JOY_HELP := "Pad: Square / Triangle / Circle confirm  Cross / L1 variant  R1 weapon    Esc quit"
enum Phase { FIGHTERS, STAGE }

var model := SelectModel.new()
var rng := GameRng.seeded(Time.get_ticks_usec() & 0xfff)   # seeded in the boot's range; the flow's (the game's one state) from _ready
var phase := Phase.FIGHTERS
var title: Label
var fighter_grid: GridContainer
var stage_grid: GridContainer
var cells: Array[PanelContainer] = []
var tags: Array[Label] = []
var stage_cells: Array[PanelContainer] = []
var info: Array[Label] = []
var stage_label: Label
var help: Label
var box: VBoxContainer                      # the plain grid's controls and the help
var view: SelectView3D
var view2d: SelectView2D
var shot_path := ""
var shot_frames := 120
var _shot_wait := 0
var _acc := 0.0
var _wait := 0                             # frames since both fighters were chosen and stood (state 4)
var _stage_out := false                    # the stage select's timer ran out and took the stage
var _stage_taken := false                  # a press took the stage: the frame's step starts the bout
var _legend_begun := false                 # the Legend run started (LegendFlow.begin)
var _sticks := Pad.sticks_now()            # the joypads' left sticks as last seen (Pad.press)
var _held := [0, 0]                        # per pad: the directions held in the last frame (`_repeat_pads`)
var _repeats: Array[Pad.Repeat] = [Pad.Repeat.new(), Pad.Repeat.new()]
var _sound: ArcadeSound                    # the sounds' player without the arcade's flow (the select on its own), else null
var _bgm: Bgm                              # the select's own music without the arcade's flow (its track 0x62), else null
const SOUND_NODE := "SelectSound"          # that player under the tree's root (_own_sound)


func _ready() -> void:
	if GameFlow.current:
		rng = GameFlow.current.rng
	else:
		_sound = _own_sound()
		_bgm = Bgm.new()                               # the flow's set-up of the select's music, on the select's own Bgm
		_bgm.scene = GameFlow.LOAD
		if _sound.bgm_player:                          # a select after a bout: the player follows this Bgm from its start
			_sound.stop_all(_bgm)
		GameFlow.select_music(_bgm)
	view2d = SelectView2D.new(model)
	add_child(view2d)
	if not view2d.ok:
		view2d.queue_free()
		view2d = null
	box = VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, BOX_MARGIN)
	add_child(box)
	title = Label.new()
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	fighter_grid = _grid(box, _fighter_text, cells, tags)
	stage_grid = _grid(box, _stage_text, stage_cells, [])
	var row := HBoxContainer.new()
	box.add_child(row)
	for s in 2:
		var l := Label.new()
		l.custom_minimum_size = Vector2(420, 90)
		l.add_theme_color_override("font_color", CURSOR_COLORS[s])
		row.add_child(l)
		info.append(l)
	stage_label = Label.new()
	box.add_child(stage_label)
	help = Label.new()
	help.modulate = Color(1, 1, 1, 0.75)
	help.add_theme_color_override("font_outline_color", Color.BLACK)   # over the 2D half's bright sky and ornament
	help.add_theme_constant_override("outline_size", 6)
	help.visible = DeviceSettings.keyboard          # it names keys: the desktops' only
	box.add_child(help)
	resized.connect(_place_help)
	_place_help()
	var gf := _flow()
	if gf:
		_take_flow(gf)
	_args()
	_set_view()
	_refresh()


## The key help under the 2D half's own texts at the top of its frame, on the half without the mode's windows (player 2's are on
## the left one); over the plain grid nothing moves.
func _place_help() -> void:
	if view2d:
		var r := help_rect(size)
		box.offset_top = r.position.y
		help.custom_minimum_size.x = r.size.x
		var right: bool = model.second == 0 or model.no_pick[0]
		help.size_flags_horizontal = Control.SIZE_SHRINK_END if right else Control.SIZE_SHRINK_BEGIN
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		help.add_theme_font_size_override("font_size", roundi(HELP_FONT * BoutHud.fit_rect(size).size.y / SelectView2D.SCREEN.y))


## The key help's place in a window: from its left edge (or its right one, mirrored) over HELP_WIDE, from HELP_TOP on.
static func help_rect(window: Vector2) -> Rect2:
	var r := BoutHud.fit_rect(window)
	var k := r.size / SelectView2D.SCREEN
	var at := Vector2(BOX_MARGIN, r.position.y + HELP_TOP * k.y)
	return Rect2(at, Vector2(r.position.x + HELP_WIDE * k.x - at.x, (SelectView2D.MODE_Y - HELP_TOP) * k.y))


## The select under the arcade's flow: the cursors where the fighter objects kept them (sc3_scene0b_init_battle_load; DAT_00419718,
## the side holding the cabinet, is the versus champion), then the mode's sides.
func _take_flow(gf: GameFlow) -> void:
	model.start_at(gf.cursors, gf.champion if gf.mode == GameFlow.MODE_VERSUS else -1)
	if gf.mode == GameFlow.MODE_LEGEND and model.legend.is_empty():
		_toggle_legend()
	if gf.mode == GameFlow.MODE_STANDARD and gf.player >= 0:
		model.solo(gf.player)                          # the computer's side picks nothing (state 0xd)
	if gf.mode == GameFlow.MODE_TRAINING and gf.player >= 0:
		model.training_mode(gf.player)                 # the computer's side waits (state 2), then the player picks it
	if keeps_champion(gf):
		model.keep(gf.champion)                        # the champion keeps its cell


## The 3D half (SelectView3D) on the background of the select's mode (SelectView3D.background_of: the Legend mode's 0039,
## training's 0040, else 0038), behind the 2D half; built anew when M switches the select on its own to or from the Legend mode.
## Without its files the select keeps the 2D half or the grid.
func _set_view() -> void:
	var bg := SelectView3D.background_of(_mode())
	if not ResourceLoader.exists(SelectView3D._bg_path(bg)):   # the arcade's modes reach 0038 .. 0040, which make import exports
		bg = SelectView3D.BG_STANDARD
	if view and view.background_id == bg:
		return
	if view:
		remove_child(view)                             # its _exit_tree closes it
		view.queue_free()
	view = SelectView3D.new(bg)
	add_child(view)
	move_child(view, 0)
	if not view.ok:
		view.queue_free()
		view = null
		return
	var gf := _flow()
	var music := _music()                              # the previews' voice lines: the voice set's language, the buses' gains
	view.english = gf.settings.english() if gf else TextBank.shared().english
	view.buses = music.buses if music else null
	view.allowed = music.allowed if music else Callable()   # the gate (FUN_00277b38), as the interface sounds'
	view.music = _bgm                                  # on its own the previewed stage's loops follow the select's Bgm


## The game mode the select runs in: the flow's (its mode select's); on its own the Legend mode, training (the one player's two
## picks) or else versus (both sides pick).
func _mode() -> int:
	var gf := _flow()
	if gf:
		return gf.mode
	if not model.legend.is_empty():
		return GameFlow.MODE_LEGEND
	return GameFlow.MODE_TRAINING if model.second >= 0 else GameFlow.MODE_VERSUS


## The sound engine's state the select's music and sounds follow: the flow's Bgm while the flow runs the select's scene, the
## select's own on its own, else null.
func _music() -> Bgm:
	var gf := _flow()
	return gf.bgm if gf else _bgm


## The select on its own: its music stops with the scene (the bout the viewer opens plays its own; the game's battle load starts
## its jingle on the same stream).
func _exit_tree() -> void:
	if _bgm and _sound and _sound.bgm_player:
		_bgm.stop()
		_sound.bgm_player.sync(_bgm)


## The select on its own: one ArcadeSound under the tree's root, kept across the scene changes (the stage confirm's sound plays on
## into the bout that start() opens) and shared by the selects after it; it plays from the frame after it enters the tree.
func _own_sound() -> ArcadeSound:
	var n := get_tree().root.get_node_or_null(SOUND_NODE) as ArcadeSound
	if n == null:
		n = ArcadeSound.new()
		n.name = SOUND_NODE
		get_tree().root.add_child.call_deferred(n)
	return n


## sc3_charselect_main's set-up [B03 0x261900]: the versus champion (DAT_004197d4) keeps its fighter in mode 0xd with CHARACTER
## CHANGE AT VS GAME and EVENT MODE off (DAT_0055b762 / DAT_0055b765), unless the select follows the mode select (DAT_0041a710 7)
## with the champion's versus wins (+0x51e8) at 0.  [C code]
static func keeps_champion(gf: GameFlow) -> bool:
	if gf.mode != GameFlow.MODE_VERSUS or gf.champion < 0 or gf.character_change_vs or gf.event_mode:
		return false
	return not (gf.previous == GameFlow.MODE_SELECT and gf.versus[gf.champion].wins == 0)


## The arcade's flow while it runs its select scene (0x0b), else null (the select on its own).
static func _flow() -> GameFlow:
	var gf := GameFlow.current
	return gf if gf and gf.scene == GameFlow.LOAD else null


## The choices went to the flow already (GameFlow.select_done: the curtain closing, or the next scene set): the select starts
## nothing more.
static func _handed_off(gf: GameFlow) -> bool:
	return gf != null and (gf.next_scene >= 0 or not gf.select_exit.is_empty())


## The select's exit runs (GameFlow._select_out, FUN_00264ac8): the display keeps the picture of the last choice's frame, then the
## exit ends the select's tasks, hides both previews and draws a copy of that picture under the curtain [C code].  So the select stands
## still on it: no step, no input (no preview has a sound left to ask for: docs/05 3.3 "The curtain").  Regression: the previews, the
## windows and the cursors went on under the closing curtain.
static func _left() -> bool:
	var gf := _flow()
	return gf != null and not gf.select_exit.is_empty()


## --cursor=P1CELL,P2CELL puts the cursors on those grid cells, --pick confirms P1's, --confirm goes on to the stage select (both fighters chosen),
## --stage-cell=N (after --confirm) puts the stage cursor on stage cell N, --screenshot=PNG saves the window after --shot-frames=N
## frames and quits (renders for review).  `args`: the command line, the engine's flags too (a test's own).
func _args(args: PackedStringArray = OS.get_cmdline_user_args() + OS.get_cmdline_args()) -> void:
	for a in args:
		if a.begins_with("--cursor="):
			var c := a.trim_prefix("--cursor=").split(",")
			for s in mini(c.size(), 2):
				if c[s].is_valid_int() and model.available(c[s].to_int()):
					model.cursor[s] = c[s].to_int()
		elif a == "--legend":
			_toggle_legend()
		elif a.begins_with("--lang="):                 # the board's language: ja draws the bank's Japanese texts (TextBank)
			TextBank.shared().english = a.trim_prefix("--lang=") != "ja"
		elif a.begins_with("--training-side="):       # training's select: side SIDE the player, the other its second pick
			model.training_mode(clampi(a.trim_prefix("--training-side=").to_int(), 0, 1))
		elif a == "--pick":                            # the player's pick only (the second pick then shows)
			model.confirm(1 - model.second if model.second >= 0 else 0, rng.tt_float, rng.rand)
		elif a == "--confirm":
			for s in 2:
				model.confirm(s, rng.tt_float, rng.rand)
			if model.legend.is_empty():
				stage_select()
		elif a.begins_with("--stage-cell="):
			var c := a.trim_prefix("--stage-cell=").to_int()
			if phase == Phase.STAGE and model.stage_available(c):      # a cell the cursor could reach (its stage file is in)
				model.stage_cell = c
		elif a.begins_with("--screenshot="):
			shot_path = a.trim_prefix("--screenshot=")
			Pad.unplug(get_viewport())
		elif a.begins_with("--shot-frames="):
			shot_frames = a.trim_prefix("--shot-frames=").to_int()


func _process(delta: float) -> void:
	_acc = minf(_acc + delta, TICK * 4)
	while _acc >= TICK and is_inside_tree():
		_acc -= TICK
		_tick()
	if shot_path == "" or not is_inside_tree():          # start() / LegendFlow.begin change the scene inside the ticks
		return
	_shot_wait += 1
	if _shot_wait == shot_frames:
		get_viewport().get_texture().get_image().save_png(shot_path)
		get_tree().quit()


func _fighter_text(cell: int) -> String:
	var code := Roster.grid_code(cell)
	return "RANDOM" if code == Roster.GRID_RANDOM else "" if code == Roster.GRID_EMPTY else Roster.name_of(code)


func _stage_text(cell: int) -> String:
	var code: int = Roster.STAGE_GRID[cell]
	var e := Roster.stage_of_cell(cell)
	return "RANDOM" if code == Roster.GRID_RANDOM else "" if code == Roster.STAGE_EMPTY else Roster.stage_name(e.x, e.y)


## A 10 x 3 grid of cells labelled by `label_of(cell)` into `panels`, with a tag line per cell (into `tag_labels`).
func _grid(box: Container, label_of: Callable, panels: Array[PanelContainer], tag_labels: Array) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = Roster.GRID_COLUMNS
	box.add_child(grid)
	for c in Roster.GRID.size():
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(112, 52)
		var label := Label.new()
		label.text = label_of.call(c)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var v := VBoxContainer.new()
		v.add_child(label)
		var tag := Label.new()
		tag.add_theme_font_size_override("font_size", 11)
		v.add_child(tag)
		tag_labels.append(tag)
		panel.add_child(v)
		grid.add_child(panel)
		panels.append(panel)
	return grid


func _input(event: InputEvent) -> void:
	if _left():
		return
	_press_event(event)
	_sounds()


## A key or button event of the select: the pads' cursors, variant and weapon steps and confirms, or the stage picker's.
func _press_event(event: InputEvent) -> void:
	var key := KEY_NONE
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		key = Pad.key_of(event)
	var p := _press(event, key)
	if phase == Phase.STAGE:
		_stage_press(p, key)
		return
	if key == KEY_ESCAPE:
		if _flow() == null:                            # under the flow the arcade quits
			get_tree().quit()
		return
	if key == LEGEND_KEY:                              # under the flow the mode select picks the mode
		if model.confirmed == [false, false] and _flow() == null:
			_toggle_legend()
		return
	if p.x < 0 or model.second >= 0 and p.x != 1 - model.second:
		return                                         # the one player's two picks: the other pad does nothing
	var s := model.driven(p.x)
	model.pad(s, p.y & ~Pad.BUTTONS, p.y, rng.tt_float, rng.rand)
	if p.y & WEAPON:
		model.weapon(s, 1)
	if p.y & Pad.BUTTONS and model.confirmable():
		_confirm(s)
	_refresh()


## What `event` (its physical `key`, KEY_NONE for a joypad's) presses: Pad.press with the select's own keys and buttons.
func _press(event: InputEvent, key: Key) -> Vector2i:
	if EXTRA_KEYS.has(key):
		return EXTRA_KEYS[key]
	if event is InputEventJoypadButton and event.pressed and Pad.side_of(event.device) >= 0 \
			and EXTRA_BUTTONS.has(event.button_index):
		return Vector2i(Pad.side_of(event.device), EXTRA_BUTTONS[event.button_index])
	return Pad.press(event, _sticks)


## The side that picks the stage, the select's +0x54 (select_b03.c 1094 .. 1098, docs/04 2.2.2): the human side when one plays
## (training's player), in versus (two humans) the side other than the incumbent's DAT_00419718 (GameFlow.player: the
## champion), so the challenger picks; on its own STAGE_SIDE.
func _stage_side() -> int:
	var gf := _flow()
	if gf == null or gf.player < 0:
		return STAGE_SIDE
	return 1 - gf.player if gf.mode == GameFlow.MODE_VERSUS else gf.player


## A press in the stage select: the pad of the side that picks the stage moves its cursor and takes the stage with A / B / K
## (so do Space / Enter, either side's); Backspace / Esc go back (the remake's: the game has no cancel; under the flow Esc is the
## arcade's pause menu, Backspace alone goes back).
func _stage_press(p: Vector2i, key: Key) -> void:
	if _stage_taken:
		return
	if key == KEY_BACKSPACE or key == KEY_ESCAPE and _flow() == null:
		phase = Phase.FIGHTERS
		model.unconfirm()
		_wait = 0
		_refresh()
		return
	var mine := p.x == _stage_side()
	if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER] or mine and p.y & Pad.BUTTONS:
		if model.stage_confirmable() and model.stage_confirm(_stage_side()):
			_stage_taken = true                        # the select's step of this frame hands it over, after the flow's: the
		return                                         # exit starts in the next one (regression: a frame early)
	if not mine:
		return
	model.stage_pad(p.y)                               # the cursor and its sound (on any direction, moved or not)
	_refresh()


## Side `s` confirms its cell (a button); under the flow the pick counts in the usage.
func _confirm(s: int) -> void:
	var before := model.confirmed.duplicate()
	model.confirm(s, rng.tt_float, rng.rand)
	_book(before)


## The sides confirmed since `before` count in the usage under the flow (GameFlow.book_pick: FUN_0026bb68 at the confirm of
## FUN_00261900, the RANDOM cell as -1).
func _book(before: Array) -> void:
	var gf := _flow()
	if gf == null:
		return
	for s in 2:
		if model.confirmed[s] and not before[s] and not model.no_pick[s]:
			gf.book_pick(s, model.fighter_id(s), model.k[s])


## One game frame: the timer (its run-out confirms the sides still choosing, or takes the stage cursor's stage), the wait of
## state 4 from both fighters chosen to the stage select, and the 2D half's animations; then the frame's sounds.
func _tick() -> void:
	if _left():
		if view:
			view.set_process(false)
		if _flow().select_exit.has("legend"):
			_legend_out(_flow())                       # the curtain still closing
		return
	if not _stage_taken:
		_repeat_pads()
	_frame()
	if view2d and _left():                             # the last choice's own frame: its picture stays
		view2d.step()
	if _bgm:                                           # on its own: sc3_sound_frame's step (the last frame's) and the player
		_bgm.step()                                    # (ArcadeSound.frame), before this frame's key-ons
		if _sound.bgm_player:
			_sound.bgm_player.sync(_bgm)
	_sounds()


## The held directions of both pads that repeat in this frame (Pad.Repeat at 20 / 12 frames, the select's set-up 0x265028: the
## game steers both cursors by the repeat word); the new ones came as events (`_press_event`).
func _repeat_pads() -> void:
	for p in 2:
		var held := Pad.held(p, &"select") & SelectModel.STAGE_DIRECTIONS
		var fresh := held & ~int(_held[p])
		_held[p] = held
		var word := _repeats[p].step(fresh, held, Pad.REPEAT_MENU)
		if fresh == 0 and word != 0:
			steer_pad(p, word)


## Pad `p`'s direction bits on the cursor it steers: the stage picker's, its side's, or the one player's second pick's.
func steer_pad(p: int, bits: int) -> void:
	if phase == Phase.STAGE:
		if p == _stage_side():
			model.stage_pad(bits)
	elif model.second < 0 or p == 1 - model.second:
		model.steer(model.driven(p), bits)
	_refresh()


## The select's sounds asked for since the last call (SelectModel.take_sounds: sub-bank 0's entries) keyed on: under the arcade
## through the flow's gate (GameFlow._sub0_sound, FUN_0027c310's FUN_00277b38) and its ArcadeSound, dropped once the flow has
## left the select's scene; on its own (no flow) through its own Bgm's gate on the select's own player, at its buses' gains.
func _sounds() -> void:
	var out := model.take_sounds()
	if GameFlow.current:
		var gf := _flow()
		if gf:
			for n in out:
				gf._sub0_sound(n)
	elif _sound:
		for n in out:
			if _bgm.allowed():
				_sound.sub0_sound(n, _bgm.buses)


func _frame() -> void:
	var gf := _flow()
	if gf and gf.select_join >= 0:
		_versus_join(gf)                               # the select's whole update in this frame
	elif phase == Phase.STAGE:
		if _stage_taken:
			_stage_taken = false
			start()
			return
		if model.stage_step() and not _stage_out:
			_stage_out = true                          # the run-out takes the stage once (a start without files warns once)
			model.stage_confirm(_stage_side())         # its 0x200: the confirm's sound
			_sounds()
			start()
			return
	else:
		var before := model.confirmed.duplicate()
		if view:
			model.loaded = [view.side_ready(0), view.side_ready(1)]
		if model.step(rng.tt_float, rng.rand):
			_wait += 1
			if _wait == SelectModel.STAGE_WAIT:        # once (a stage select without files warns once)
				if gf and gf.mode == GameFlow.MODE_STANDARD:
					_standard_done(gf)                 # no stage select: the run gives each battle's stage
					return
				if gf and gf.mode == GameFlow.MODE_VERSUS and not gf.stage_select_vs:
					model.open_stage_select()          # STAGE SELECT <VS GAME> off: a random stage (FUN_0026aa50)
					start()
					return
				if model.legend.is_empty():
					stage_select()
				else:                                  # the Legend mode has no stage select (FUN_0025b758)
					_legend_out(gf)
					return
		if model.confirmed != before:
			_book(before)
			_refresh()
	for s in 2:
		if view:
			view.load_roll(s, _roll_paths(s))
		if view2d:                                     # NOW LOADING under the confirmed RANDOM box until the roll is in
			view2d.roll_ready[s] = view == null or view.roll_ready(s)
	if view2d:
		view2d.show_stage(phase == Phase.STAGE, _stage_side())
		view2d.stage_loaded = view != null and view.stage_in()       # STGNAME goes to its corner once the stage is in
		view2d.curtain = view.curtain if view != null else 0.0       # the curtain's map and dots
		view2d.step()


## The files side `s`'s player object loads for the RANDOM cell's roll (SelectModel.rolled: its fighter in its variant, the
## motions and the costume's weapon, none for Olcadan, whose readiness skips the weapon): [] off the cell.
func _roll_paths(s: int) -> Array:
	var r: Dictionary = model.rolled[s]
	if r.is_empty():
		return []
	var path := model.fighter_path(int(r.id), int(r.k))
	if path == "":
		return []
	var weapon := "" if Roster.is_random(int(r.id)) else WeaponAttach.path_of(int(r.id), Roster.costume_of(int(r.k)), model.dir)
	return [path, ViewerCatalog.motions_of(path, model.dir), weapon]


## A challenger joined (GameFlow._select_join; sc3_charselect_main's states 3, 4 and 6 call FUN_00261418 once a second player
## plays): the stage select ends (FUN_002609f0), both sides choose again (SelectModel.versus_join), state 4's wait starts over
## (+0x28 = 0); the mode, the stage select and its side are now the versus game's.  FUN_002609f0 brings the music back up from the
## stage select's level and silences the stage's loops (slider 4 at 0), the sliders 1 .. 3 at 1.
func _versus_join(gf: GameFlow) -> void:
	gf.select_join = -1
	if phase == Phase.STAGE:
		var g := _music()
		if g:
			g.fade(-1.0, FIGHTERS_MUSIC_LEVEL, FIGHTERS_MUSIC_FRAMES, false)
			g.buses.set_slider(0.0, SoundBus.SLIDERS - 1, 1, g.locked())
			g.buses.set123(1.0, 1.0, 1.0, g.locked())
	phase = Phase.FIGHTERS
	model.versus_join()
	_wait = 0
	_stage_out = false
	_refresh()


## The Legend run's start (once): in the arcade after the select's exit closed the curtain (GameFlow.select_done /
## select_closed, FUN_00264ac8), which the course screen opens.
func _legend_out(gf: GameFlow) -> void:
	if _legend_begun:
		return
	if gf:
		gf.select_done({"legend": true, "starts": model.starts()})
		if not gf.select_closed():
			return
	_legend_begun = true
	var p := 1 - model.second
	LegendFlow.begin(get_tree(), model.chosen_id(p), model.chosen_k(p), model.chosen_id(model.second))


## On to the stage select (the game's state 5: the stage cursor starts on the RANDOM cell, whose stage is drawn at once).
func stage_select() -> void:
	if model.available_cells().is_empty() or model.available_stage_cells().is_empty():
		push_warning("no fighter or stage files: run make import")
		return
	model.open_stage_select()
	var g := _music()
	if g:                                               # sc3_charselect_main's state 5 [B03 0x261900]: the music down to 0.35
		g.fade(-1.0, STAGE_MUSIC_LEVEL, STAGE_MUSIC_FRAMES, false)   # in 180 frames, the stage's loops back (slider 4 at
		g.buses.set_slider(1.0, SoundBus.SLIDERS - 1, 1, g.locked())   # 1.0), the sliders 1 .. 3 at 1.0
		g.buses.set123(1.0, 1.0, 1.0, g.locked())
	phase = Phase.STAGE
	_stage_out = false
	_refresh()


## The Legend mode on or off (only before a pick): the side the player does not play becomes the second pick, its variants the saved
## table's records', and the 3D half takes the mode's background.
func _toggle_legend() -> void:
	if model.legend.is_empty():
		var gf := _flow()
		model.legend_mode(LegendFlow.load_table(), 1 if gf and gf.player == 1 else 0)
	else:
		model.normal_mode()
	if view:                                           # M on the select on its own: the mode's background
		_set_view()
	_refresh()


## The bout the choices make, in the viewer.
func start() -> void:
	if _handed_off(_flow()):
		return
	if model.available_cells().is_empty():
		push_warning("no fighter files: run make import")
		return
	var b := model.resolve(rng.tt_float, rng.rand, rng.mrg_float)
	var sides: Array = b.sides
	if not SelectModel.complete(sides[0]) or not SelectModel.complete(sides[1]) or b.stage == "":
		push_warning("no files for this choice: %s" % [b])
		return
	var picked := BoutSetup.files(b.stage, sides[0].fighter, sides[0].motions, sides[0].weapon, sides[1].fighter, sides[1].motions,
			sides[1].weapon)
	var gf := _flow()
	if gf:
		var humans := [true, true] if gf.mode == GameFlow.MODE_VERSUS else [gf.player == 0, gf.player == 1]
		gf.select_done({"picked": picked, "humans": humans, "starts": model.starts(),
			"sides": [{"id": sides[0].id, "k": sides[0].k}, {"id": sides[1].id, "k": sides[1].k}]})
		return
	if not picked.draw_picks(Roster.no_picks(), rng.mt_float):   # in the arcade the flow's (Arcade.bout_picked)
		push_warning("no files for the random fighter: run make import")
		return
	BoutViewer.next_bout = picked
	get_tree().change_scene_to_file(VIEWER)


## The Standard mode's pick goes to the flow (FUN_00264ac8 starts the run: GameFlow.select_done).
func _standard_done(gf: GameFlow) -> void:
	if _handed_off(gf):
		return
	var side := model.side_files(gf.player)
	if not SelectModel.complete(side):
		push_warning("no files for this choice: %s" % [side])
		return
	gf.select_done({"human": side, "starts": model.starts()})


func _refresh() -> void:
	var on_stage := phase == Phase.STAGE
	fighter_grid.visible = not on_stage and view2d == null
	stage_grid.visible = on_stage and view2d == null
	title.visible = view2d == null
	for l in info:
		l.visible = view2d == null
	title.text = "P%d SELECT STAGE" % (_stage_side() + 1) if on_stage else "LEGEND MODE" if not model.legend.is_empty() else "SELECT CHARACTER"
	for r in cells.size():
		var cursors := []
		var tag := ""
		for s in 2:
			if model.cursor[s] == r:
				cursors.append(s)
				tag += "P%d " % (s + 1)
		_paint(cells[r], Roster.grid_code(r) != Roster.GRID_EMPTY, model.available(r), cursors)
		tags[r].text = tag
	for r in stage_cells.size():
		_paint(stage_cells[r], Roster.STAGE_GRID[r] != Roster.STAGE_EMPTY, model.stage_available(r), [_stage_side()] if model.stage_cell == r else [])
	for s in 2:
		var id := model.fighter_id(s)
		if id < 0:
			info[s].text = "P%d  RANDOM\na fighter and a variant rolled on the cell, not shown" % (s + 1)
		elif Roster.is_random(id):
			info[s].text = "P%d  %s  costume %d  colour %d\nhis body, a random fighter's moves + weapon 7\n(another pick every round)" % [
					s + 1, Roster.name_of(id), Roster.costume_of(model.k[s]), Roster.colour_of(model.k[s])]
		else:
			info[s].text = "P%d  %s\ncostume %d  colour %d  weapon %d" % [s + 1, Roster.name_of(id), Roster.costume_of(model.k[s]),
					Roster.colour_of(model.k[s]), model.weapon_of(s)]
	_place_help()
	_show_previews()
	stage_label.visible = on_stage and view2d == null
	if on_stage:
		var e := model.stage_choice(rng.mrg_float)
		var random: bool = Roster.STAGE_GRID[model.stage_cell] == Roster.GRID_RANDOM
		stage_label.text = "Stage: %s%s" % ["RANDOM -> " if random else "", ViewerCatalog.stage_name(model.stage_path(e))]
		help.text = "P%d: %s  stage    %s fight    Backspace / Esc back" % [_stage_side() + 1,
				STAGE_HELP[_stage_side()][0], STAGE_HELP[_stage_side()][1]]
	elif model.second >= 0:                          # the one player's two picks: its own pad only
		help.text = "%s\n(own fighter, then the opponent)\n%s" % [PAD_HELP[1 - model.second], JOY_HELP]
	else:
		help.text = "%s\n%s\n%s" % [PAD_HELP[0], PAD_HELP[1], JOY_HELP]


## Each side's preview: the fighter on its cursor's cell in its variant and weapon (none on the RANDOM cell, its roll included: the
## preview task follows the cell's code 0xf0, docs/04 2.2.2 "The RANDOM cell"), confirmed once its side has chosen; none for the Legend mode's computer side (its player object is
## off, +0x2340 = 0, from the human's confirm, and its side waits hidden before it; its draw flag DAT_00528b30 is 0:
## FUN_0025b9d0).  In the stage select the cursor's stage with the camera turning about it; on the RANDOM cell its draw loads
## but stays out (the help box holds the loader, SelectView3D.show_stage).
func _show_previews() -> void:
	if view == null:
		return
	if phase == Phase.STAGE:
		var e := model.stage_choice(rng.mrg_float)
		view.show_stage(e, model.stage_path(e), Roster.STAGE_GRID[model.stage_cell] == Roster.GRID_RANDOM)
	else:
		view.hide_stage()
	for s in 2:
		var id := model.preview_id(s) if model.legend.is_empty() or s != model.second else -1
		var kk := model.chosen_k(s)
		var path := model.fighter_path(id, kk) if id >= 0 else ""
		var wi := model.weapon_of(s) if model.fighter_id(s) >= 0 else Roster.default_weapon(id, kk)
		var random := id < 0 and model.legend.is_empty() and model.picks(s)
		view.show_side(s, Roster.GRID_RANDOM if random else id, kk, wi, path, ViewerCatalog.motions_of(path, model.dir) if path != "" else "",
				WeaponAttach.path_of(id, wi, model.dir) if id >= 0 else "", model.confirmed[s])


## A cell's look: transparent for a hole (it keeps its place, so the grid stays 10 x 3), dimmed when not available, a border in the
## colour of each cursor on it.
func _paint(panel: PanelContainer, shown: bool, on: bool, cursors: Array) -> void:
	if not shown:
		panel.modulate = Color.TRANSPARENT
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = BASE_COLOR if on else OFF_COLOR
	if view:
		sb.bg_color.a = CELL_ALPHA_3D
	sb.set_border_width_all(0)
	for s in cursors:
		sb.border_color = CURSOR_COLORS[s] if sb.border_width_left == 0 else sb.border_color.lerp(CURSOR_COLORS[s], 0.5)
		sb.set_border_width_all(4)
	panel.add_theme_stylebox_override("panel", sb)
	panel.modulate = Color.WHITE if on else Color(1, 1, 1, 0.35)
