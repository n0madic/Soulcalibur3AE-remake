class_name ModeSelectView
extends Control
## The mode select's 2D half (scene 7, docs/03 2.4 "The mode select"; its 3D half is stage STAGE on a TitleView).  The set-up
## FUN_00292fa8 loads the sheet a2 SHEET (profile +0x78; screens.glb `sc3_sheets`, LoadScreen.sheet) and the faces a2/0023
## (CHRFACE, the select's: SelectView2D.chrface), then makes the IMAGE sprites of FUN_002920a8 (centre, depth, size, sprite):
## the pillars, the timer's frame, the glow and the three emblems, bright (alpha = the item's level) over dark; the windows of
## GameWindow: the title banner (style 6, "MODE SELECT" at 0.7) and the description (style 1, the item's text); the timer task
## FUN_00292540 (its digits, SelectView2D.draw_timer); the Legend panel task FUN_00292708 (a style-1 window opened on LEGEND,
## the Legend table's champion: its face with a shadow, name, level and stats, FUN_002928c0).  `tick` is sc3_modeselect_update's
## drawing half, once a game frame: the glow's pulse, and while the timer runs the levels and the glow's scale; a move of the
## flow's item (GameFlow._menu) puts the glow on the new emblem in the item's colour (nearer, depth 1), sets the description and
## opens or closes the panel.  The sprites are drawn far to near and, at one depth, the later-made first (the OT's LIFO bucket)
## [L].  The ×1.1 x factor of a task's +0x120 is not applied, as in the other ports [L].

const SHEET := 0x16                        # a2/0022 (tools/convert.py MODE_SELECT_SHEET)
const STAGE := 49                          # FUN_001e9318(0x31, ..): a4/0764, under the title's FreeCamera
## The stage's updates before the one of the set-up's frame: STG_MDL's update count is the mode select task's (its +0xf0) + 2 and the stage's op 8
## floats and flip-books have run as many steps [C state: four states of one run, 13 / 63 / 173 / 373 updates].
const LEAD := 1
const SCREEN := Vector2(640, 448)
## FUN_002920a8's sprites: [descriptor, centre, size, depth] (the half size is size / 2, the quad centre -+ half, + 1).
const PILLARS := [[0, Vector2(64, 228), Vector2(128, 448), 2.0], [1, Vector2(576, 228), Vector2(128, 448), 2.0]]
const TIMER_FRAME := [9, Vector2(320, 112), Vector2(128, 128), 2.0]
const GLOW := 2
const BRIGHT := 3                          # the bright emblem of item i: 3 + 2 i, its dark one 4 + 2 i
const EMBLEM_X := Vector2(156, 164)        # item i at x = 156 + 164 i
const EMBLEM_Y := 228.0
const EMBLEM_SIZE := Vector2(256, 256)
const BRIGHT_DEPTH := 2.0
const DARK_DEPTH := 5.0
const GLOW_DEPTH := [2.0, 1.0]             # made at 2, moved to 1 by the first move
## The glow's colour by item (sc3_modeselect_update; the set-up's (1, 0.2, 0.2) whatever the start).
const GLOW_COLOURS := [Color(0.19999999, 1, 0.19999999), Color(1, 0.19999999, 0.19999999), Color(0.19999999, 0.19999999, 1)]
const GLOW_START := Color(1, 0.19999999, 0.19999999)
## The update's numbers are float32 (the EE's adds: StageAnim.fpu_add), so the pulse falls 16 frames and rises 26.
const PULSE_START := 0.699999988079071     # FUN_00292c28: +0xd8 = 0x3f333333, falling (+0xdc = 1)
const PULSE_STEP := 0.019999999552965164   # 0.02
const PULSE_TOP := 0.89999997615814209     # 0x3f666666: at or above it the pulse stops there and falls
const PULSE_LOW := 0.39999997615814209     # 0x3ecccccc: at or below it the pulse stops there and rises
const GLOW_ALPHA := 0.099999994039535522   # the glow's alpha: the pulse + this
const LEVEL_STEP := 0.099999994039535522   # the items' levels +0xcc: toward 1 (the item) or 0, clamped
const SCALE_LOW := 0.949999988079071       # an emblem's (and the glow's) scale: level x 0.05 + 0.95; the dark ones 0.95
const SCALE_LEVEL := 0.049999997019767761
const TITLE_RECT := Rect2(90, 28, 460, 47.5)   # the block (x, y, w, h: 47.4999962), style 6, the large font at 0.7
const TITLE_TEXT := "MODE SELECT"              # 0x4686b0
const TITLE_SCALE := Vector2(0.7, 0.7)
const DESC_RECT := Rect2(80, 324, 480, 96)     # style 1, the small font, centred both ways
const TIMER_AT := Vector2(320, 108)            # FUN_00292540(320, 108, 0.7, 0.7, task, 20)
## The Legend panel (FUN_00292708(240, 148, 320, 160) -> FUN_00292760): a style-1 window of anim kind 1 in (0, 0, 0, 0.6),
## closed at once; its face FUN_002920a8(x + 278, y + 60, 0.1, 56, 48, the faces, DAT_004686e0[id] + (k & 1), shadow on).
const PANEL_RECT := Rect2(240, 148, 320, 160)
const PANEL_COLOUR := Color(0, 0, 0, 0.59999996)
const FACE_AT := Vector2(278, 60)
const FACE_SIZE := Vector2(56, 48)
const FACE_DEPTH := 0.099999994
const SHADOW_OFFSET := Vector2(8, 8)       # FUN_00292448: a black quad of the sprite's size 8 px right and down, alpha 0.6 x its
const SHADOW_ALPHA := 0.59999996
const SHADOW_DEPTH := 30.0
## DAT_004686e0: the face frame of each fighter id (the select's cells' frames, SelectView2D.FACES), + (k & 1).
const FACE_BY_ID := [0, 14, 16, 18, 20, 22, 24, 26, 28, 30, 0, 32, 34, 36, 38, 40, 0, 42, 44, 0, 46, 48, 50, 52, 0, 0, 54, 0, 0,
	0, 56, 0, 0, 0, 58, 60, 62, 64]
## FUN_002928c0's lines while the panel's window stands (state 3): the title through FUN_00190a00 (left at the pen), the fields
## "#X#Y" then the format (`$P0$m`: the medium font, fixed pitch) at the panel's (x, y) + the offset.
const PANEL_TITLE_AT := Vector2(0, 10)
const PANEL_TITLE := "$I6/$m$P1/$z1.2/1.2/%s$I0/"   # 0x4d5fb8
const PANEL_TITLE_ID := 0x600008c
const PANEL_TITLE_TEXT := "1st Legend Character"
const PANEL_FIELDS := [[Vector2(8, 44), "$P0$m%s", "name"], [Vector2(8, 68), "$P0$mLv.%3d", "lv"],
	[Vector2(24, 96), "$P0$mSTR%3d", 0], [Vector2(24, 122), "$P0$mDEX%3d", 1], [Vector2(180, 96), "$P0$mVIT%3d", 2],
	[Vector2(180, 122), "$P0$mLUC%3d", 3]]
## The items' descriptions (DAT_004686d0 by item; item 2's a printf of the training time, FUN_0036f7a8 with DAT_0055b75e).  The
## bank's texts (TextBank); these English copies stand in without text_bank.glb.
const DESC_TEXTS := ["Fight through 8 battles and\nstrengthen your character in order to \nbecome a Legend Character.\nThe game will proceed whether you win or lose.",
	"Fight through all 9 stages\nas quickly as possible.", "Practice under various conditions\nfor %d seconds."]
const TRAINING := 2

var ok := false
var sheet: Array[Texture2D] = []
var faces: Array[Texture2D] = []
var sf: SysFont
var menu := GameFlow.MENU_START            # the item the view shows (the task's +0xf4)
var pulse := PULSE_START                   # +0xd8
var falling := true                        # +0xdc
var levels := [0.0, 1.0, 0.0]              # +0xcc ..
var glow_colour := GLOW_START
var glow_alpha := 1.0                      # FUN_002920a8's until the first update
var glow_scale := SCALE_LOW + SCALE_LEVEL
var glow_depth: float = GLOW_DEPTH[0]
var title_win: GameWindow
var desc_win: GameWindow
var panel_win: GameWindow
var champion := {}                         # the Legend table's first record {id, k, lv, stats, name}
var training_time := 300
var shown_seconds := GameFlow.MENU_SECONDS # the timer's digits (-1 blinking off)
var _xform := Transform2D.IDENTITY


## The view as the set-up makes it for item `start` (GameFlow.MENU_START), the champion record `rec` and the training time.
func _init(start := GameFlow.MENU_START, rec := {}, train := 300) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu = start
	champion = rec
	training_time = train
	for i in levels.size():
		levels[i] = 1.0 if i == start else 0.0
	glow_scale = levels[start] * SCALE_LEVEL + SCALE_LOW
	sf = SysFont.shared()
	var u := [GameWindow.UNSET, GameWindow.UNSET]
	title_win = GameWindow.new(TITLE_RECT, u, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_TITLE)
	title_win.set_text(TITLE_TEXT, SysFont.LARGE, true, true, true)
	title_win.text_scale = TITLE_SCALE
	desc_win = GameWindow.new(DESC_RECT, u, GameWindow.ANIM_HEIGHT, GameWindow.STYLE_FRAMED)
	desc_win.set_text(description(start), SysFont.SMALL, true, true, true)
	panel_win = GameWindow.new(PANEL_RECT, [PANEL_COLOUR, PANEL_COLOUR], GameWindow.ANIM_GROW, GameWindow.STYLE_FRAMED)
	panel_win.close()
	sheet = LoadScreen.sheet(SHEET)
	faces = SelectView2D.ui_textures("chrface")
	ok = sheet.size() > BRIGHT + 2 * GameFlow.MENU.size()
	if not ok:
		push_warning("mode select: no sheet a2/%04d in %s (make assets, make import); the mode select is text" % [SHEET, LoadScreen.PATH])


## Item `i`'s description: the bank's text (item 2's with the training time).
func description(i: int) -> String:
	var t := TextBank.shared().text(GameFlow.MENU_TEXTS[i], DESC_TEXTS[i])
	return t % training_time if i == TRAINING else t


## One game frame (after the flow's): sc3_modeselect_update with the flow's item `item` and timer `seconds` (below 0: run
## out), then the windows' tasks (made after the mode select's task, so later in the scheduler's list [L]), and the digits the
## timer task shows (`shown`, SelectModel.shown_seconds).
func tick(item: int, seconds: int, shown: int) -> void:
	if falling:
		pulse = StageAnim.fpu_add(pulse, -PULSE_STEP)
		if pulse <= PULSE_LOW:
			pulse = PULSE_LOW
			falling = false
	else:
		pulse = StageAnim.fpu_add(pulse, PULSE_STEP)
		if pulse >= PULSE_TOP:
			pulse = PULSE_TOP
			falling = true
	glow_alpha = StageAnim.fpu_add(pulse, GLOW_ALPHA)
	if seconds >= 0:
		if item != menu:
			menu = item
			glow_depth = GLOW_DEPTH[1]
			glow_colour = GLOW_COLOURS[item]
			if item == 0:
				panel_win.open()
			else:
				panel_win.close()
			desc_win.text = description(item)
		glow_scale = levels[menu] * SCALE_LEVEL + SCALE_LOW
		for i in levels.size():
			if i == menu:
				levels[i] = minf(StageAnim.fpu_add(levels[i], LEVEL_STEP), 1.0)
			else:
				levels[i] = maxf(StageAnim.fpu_add(levels[i], -LEVEL_STEP), 0.0)
	for w in [title_win, desc_win, panel_win]:
		w.step()
	shown_seconds = shown


## The IMAGE sprites far to near: {tex (descriptor), centre, half, colour} (the shadow as tex -1, untextured).
func sprites() -> Array:
	var made := []                             # in the set-up's order: [descriptor, centre, half, colour, depth]
	for p in PILLARS + [TIMER_FRAME]:
		made.append([p[0], p[1], p[2] * 0.5, Color.WHITE, p[3]])
	made.append([GLOW, emblem_at(menu), EMBLEM_SIZE * 0.5 * glow_scale, Color(glow_colour, glow_alpha), glow_depth])
	for i in GameFlow.MENU.size():
		var s: float = levels[i] * SCALE_LEVEL + SCALE_LOW
		made.append([BRIGHT + 2 * i, emblem_at(i), EMBLEM_SIZE * 0.5 * s, Color(1, 1, 1, levels[i]), BRIGHT_DEPTH])
		made.append([BRIGHT + 2 * i + 1, emblem_at(i), EMBLEM_SIZE * 0.5 * SCALE_LOW, Color.WHITE, DARK_DEPTH])
	if face_shown():
		made.append([-2, PANEL_RECT.position + FACE_AT, FACE_SIZE * 0.5, Color.WHITE, FACE_DEPTH])
		made.append([-1, PANEL_RECT.position + FACE_AT + SHADOW_OFFSET, FACE_SIZE * 0.5, Color(0, 0, 0, SHADOW_ALPHA), SHADOW_DEPTH])
	var order := range(made.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return made[a][4] > made[b][4] or made[a][4] == made[b][4] and a > b)
	return order.map(func(k: int) -> Dictionary:
		return {tex = made[k][0], centre = made[k][1], half = made[k][2], colour = made[k][3]})


static func emblem_at(i: int) -> Vector2:
	return Vector2(EMBLEM_X.x + EMBLEM_X.y * i, EMBLEM_Y)


## The panel's face and lines show while its window stands (FUN_002928c0: the window's state 3).
func face_shown() -> bool:
	return panel_win.state() == GameWindow.STANDING and not champion.is_empty()


## The champion's face frame (DAT_004686e0[id] + (k & 1); 0 for an id past the table).
func face_frame() -> int:
	var id: int = champion.get("id", 0)
	return (FACE_BY_ID[id] if id >= 0 and id < FACE_BY_ID.size() else 0) + (int(champion.get("k", 0)) & 1)


## FUN_002928c0's lines: [pen, format, argument].
func panel_lines() -> Array:
	var p := PANEL_RECT.position
	var out := [[p + PANEL_TITLE_AT, PANEL_TITLE, TextBank.shared().text(PANEL_TITLE_ID, PANEL_TITLE_TEXT)]]
	for f in PANEL_FIELDS:
		var v: Variant
		if f[2] is String:
			v = champion.get(f[2], "")
		else:
			v = int((champion.get("stats", PackedByteArray([0, 0, 0, 0])) as PackedByteArray)[f[2]])
		out.append([p + f[0], f[1], v])
	return out


func _draw() -> void:
	if not ok:
		return
	var r := BoutHud.fit_rect(size)
	_xform = Transform2D(0, r.size / SCREEN, 0, r.position)
	draw_set_transform_matrix(_xform)
	for s in sprites():
		var q := BoutHud.sprite_rect(s.centre, s.half, BoutHud.CENTRED)
		if s.tex == -1:                            # FUN_001234e0: the shadow, w x h from the corner + 8
			draw_rect(Rect2(q.position, s.half * 2.0), s.colour)
			continue
		var tex: Texture2D = null
		if s.tex == -2:
			var fr := face_frame()
			tex = faces[fr] if fr < faces.size() else null
		elif s.tex < sheet.size():
			tex = sheet[s.tex]
		if tex != null:
			draw_texture_rect_region(tex, q, Rect2(Vector2.ZERO, tex.get_size()), s.colour)
	for w in [panel_win, desc_win, title_win]:     # one depth (0.17), LIFO
		w.draw(self, sf)
	if sf.ok:
		SelectView2D.draw_timer(self, sf, shown_seconds, TIMER_AT)
		if face_shown():
			var st := SysFont.State.new()
			for l in panel_lines():
				for run in sf.apply(st, "#X#Y", [l[0].x, l[0].y]) + sf.apply(st, l[1], [l[2]]):
					sf.draw_run(self, run, run.modulate)
	draw_set_transform_matrix(Transform2D.IDENTITY)
