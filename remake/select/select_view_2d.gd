class_name SelectView2D
extends Control
## The character select's 2D half (docs/04 2.2.2 "The cells", "The cursors", "The title", "The 2D background", "The timers"):
## the textures of select_ui.glb (CHRFACE, STGTHUM, 2D) drawn in the game's 640 x 448 frame, fitted 4:3 into the window over the
## 3D half.  The background sprites BG00 .. BG05, the cells (faces, their shadows, the entry slide, the small / full / pulsing
## states), each side's cursor with its brightness pulse and label, the "SELECT CHARACTER" title animation, the timer, the names
## and the RANDOM help box; the stage select draws the stage cells (STGTHUM), the picking side's cursor and the stage name.  The
## state is SelectModel's; `step` advances the animations one game frame.  The title, the timer, the names and the help box's
## title are drawn in the game's system fonts (SysFont, sys_font.glb); the stage name and the help box's body in the second text
## engine's font (KanjiFont, kanji_font.glb: a2/0017 with its black outline).  The mirror pick's cell pulses with its SUBFACE copy
## (the second player's costume).  Over them the choosing side's "COSTUME n", the versus stage select's "P1 SELECT STAGE" / "PLEASE
## WAIT" and, last, the key guide in its band along the bottom.
## The mode window, the Legend mode's prompt and the help box's frame are the game's generic window class (GameWindow, FUN_002c74b0
## style 3; docs/04 2.2.2 "The names and the help box"); the Legend mode's panel too, with the Legend record's level and name
## and its face in the extra cell 0x1e (docs/04 2.2.2 "The Legend mode's cell").

const SELECT_UI := "res://assets/select_ui.glb"
const SCREEN := Vector2(640, 448)
## The cell positions (B03 0x455498, FUN_0025bd60 / FUN_0025bd80): x = 59 + 58 column, y = 303 / 349 / 395; 4 / 5 are the
## holes, where the Legend mode's extra cell stands.
const CELL_POS := [Vector2(59, 303), Vector2(117, 303), Vector2(175, 303), Vector2(233, 303), Vector2(383, 193),
	Vector2(55, 193), Vector2(407, 303), Vector2(465, 303), Vector2(523, 303), Vector2(581, 303),
	Vector2(59, 349), Vector2(117, 349), Vector2(175, 349), Vector2(233, 349), Vector2(291, 349), Vector2(349, 349),
	Vector2(407, 349), Vector2(465, 349), Vector2(523, 349), Vector2(581, 349),
	Vector2(59, 395), Vector2(117, 395), Vector2(175, 395), Vector2(233, 395), Vector2(291, 395), Vector2(349, 395),
	Vector2(407, 395), Vector2(465, 395), Vector2(523, 395), Vector2(581, 395)]
## The CHRFACE frame of each grid cell (the records at B03 0x4d2c40, byte +5; 0xff for the holes) and the STGTHUM frame of each
## stage cell (0x4d2da8 +5).  A fighter cell (variant count +4 of 6) adds k & 1 for the costume-B face (FUN_0025bd30).
const FACES := [0x3e, 0x34, 0x12, 0x0e, 0xff, 0xff, 0x20, 0x2c, 0x16, 0x3c, 0x22, 0x24, 0x14, 0x10, 0x1a, 0x2a, 0x36, 0x32,
	0x30, 0x3a, 0x38, 0x28, 0x1c, 0x18, 0x00, 0x46, 0x40, 0x2e, 0x26, 0x1e]
const THUMBS := [0x05, 0x1d, 0x12, 0x09, 0xff, 0xff, 0x0a, 0x0e, 0x11, 0x07, 0x13, 0x1c, 0x0f, 0x0b, 0x10, 0x18, 0x02, 0x08,
	0x1b, 0x1a, 0x21, 0x17, 0x0c, 0x06, 0x00, 0x1f, 0x14, 0x19, 0x22, 0x1e]
const NO_FRAME := 0xff
const CELL_START := Vector2(320, 340)      # every cell slides from here to its place (FUN_0025d7c0: +0x174 = 30 frames)
const ENTRY_FRAMES := 30
const SMALL := 1                           # a fighter cell's states (`cell_state`)
const FULL := 2
const PULSING := 3
const COPYING := 4
const CELL_HALF := Vector2(29, 23)         # FUN_0025ba08: the sprite's half size
const CELL_SMALL := Vector2(0.86206895, 0.8695652)   # state 1 (FUN_0025be98): 25 / 29 x 20 / 23
const SHADOW_SHIFT := Vector2(5, 4)        # the shadow: x 5 px at the screen edge, out from the centre x = 320; y 4 px
const SHADOW_ALPHA := 0.82                 # x the cell's scale (FUN_0025be98)
const PULSE_FRAMES := 100.0                # the pulses' period (FUN_00100aa8(t / 100): cos of turns)
const CURSOR_HALF := Vector2(29, 25)       # FUN_0025c9e0
const CURSOR_FRAMES := [4, 5]              # P1 magenta, P2 cyan (10 green for a computer side)
const CURSOR_UP := 2.0                     # FUN_0025d160: on the cell 2 px up
const CURSOR_PHASE := 50.765               # P2's pulse starts this many frames later
const CURSOR_PULSE := Vector2(0.45, 1.0999999)  # FUN_0025cf10: colour = cos x 0.45 + 1.1 (all four channels; >1 brightens)
const LABEL_FRAME := 13                    # the 64 x 64 label sheet: column = side, rows P1 / P2, LGD, LC, LG, CPU
const LABEL_OFFSET := Vector2(11, -21)     # FUN_0025cce0: x -11 for P1, +11 for P2
const LABEL_HALF := Vector2(16, 6)
const LABEL_CUT := Vector2(30, 10)         # texels: UV (side x 32 + 1, row x 12 + 1) / 64
const LABEL_ROW := 12
const LABEL_LGD := 1                       # the Legend opponent's side (FUN_0025b9d0) [L: the second pick's cursor shows it, `P1 LGD`]
## BG00 .. BG05 (B03 0x455208: 2D frame, x, y, w, h, anchor flags, mirror; FUN_0025e1e0 / FUN_0025c858): the name frame and the
## emblem centred (half sizes), the blade ornament twice at the top edge and the marble wall in two halves (full sizes from the
## anchor: 0x10 the top left corner, 0x20 the top right one).  All six at depth 0.32, their tasks made in record order (priority
## 4 + i): one ordering-table bucket, which draws LIFO, so the last record is drawn first and the frame, whose oval holds the
## timer, over the marble wall (`bg_draw_order`).
const BG := [[1, 320.0, 282.0, 256.0, 64.0, 0, false], [2, 320.0, 64.0, 64.0, 64.0, 0, false],
	[3, 342.0, 0.0, 296.0, 48.0, 0x10, false], [3, 298.0, 0.0, 296.0, 48.0, 0x20, true],
	[0, 0.0, 274.0, 320.0, 176.0, 0x10, false], [0, 319.0, 274.0, 320.0, 176.0, 0x10, true]]
const WALL_FRAME := 0
const WALL_REACH := 320.0 / 319.0          # its right half ends at x 639, a pixel short of the frame
## The title (task CTITLE, FUN_0025f078 / FUN_0025f190 / FUN_0025f310): text 0x6000178 at (320, 160) over a dark copy 1 px
## down-right; 60 frames hidden, then it shrinks from scale 10 by a step of 0.4 that loses 0.002 a frame (at least 0.001) to its
## fit scale (600 px wide at most) while its alpha rises from 32 by 2; from frame 151 it stretches (+0.4 a frame up to 12, drawn
## 1 / scale tall) and fades by 10 a frame (at least 10), and from frame 167 it is gone.
const TITLE := "SELECT CHARACTER"
const TITLE_POS := Vector2(320, 160)
const TITLE_FIT := 600.0
const TITLE_SHADOW := Color8(0x0f, 0x0f, 0x0f)
## FUN_0025f310: `#c$p1` (colour code 7) then "$l$P1#b#Z#z#C%s": the large font, proportional, its alpha byte honoured (`#b`;
## the colour word's bytes / 255, FUN_0011ae08).
const TITLE_PALETTE := 7
## FUN_002925f8: "$l$P0#z" and "%d" centred: the large font at the fixed pitch, the default colour code 0 and white.
const TIMER_POS := Vector2(320, 284)       # FUN_0025fdd8 -> FUN_00292540(320, 284, 0.7, 0.7, 40)
const TIMER_SCALE := 0.7
const TIMER_DIGIT_DX := 20.0               # FUN_002925f8: the digits at x -+ 20 x scale
const TIMER_PALETTE := 0
## FUN_0025e5a8: measured at 0.75 ("$l#z$P1/%i"), fitted to 250 px across (x scale only), its left edge so that it is centred in
## its half of the screen 8 px off the centre line, drawn from (x, 238) with colour code 14 and colour (1.2, 1.2, 1.0) over two
## black copies of colour code 12 (alpha 0.75 at (+-2, +3), 0.25 at (+-3, +4.5)), all under `#b`.
const NAME_Y := 238.0                      # NAME1P at x 10, NAME2P at 330 (FUN_0025e520)
const NAME_SCALE := 0.75
const NAME_FIT := 250.0
const NAME_GAP := 8.0
const NAME_PALETTE := 14
const NAME_SHADOW_PALETTE := 12
const NAME_COLOUR := Color(1.1999999, 1.1999999, 1.0)
const NAME_SHADOWS := [[Vector2(2, 3), 0.75], [Vector2(3, 4.5), 0.25]]   # x mirrored for P2
## SUBFACE (FUN_0025be98 state 4): the mirror pick's second face, the second player's costume, behind the cell, pulsing half a
## period later.
const SUBFACE_PHASE := 50.0
## STGNAME (vtable 0x4b49d0; FUN_0025eb90 places, FUN_0025edc8 steps, FUN_0025ee50 draws): while the stage cursor stands on a
## stage cell (the RANDOM cell has no record, +0x98 = 0: no name), its name in the second text engine (`$P1`, `#X#Y`: left-aligned
## from (int(x), y), lines 20 apart, colour 0xffe0e0e0) over a band.  A cursor move (FUN_0025eb90(side, 0)) measures the name
## (FUN_00191328) and aims it at the cell's point on the map table (B03 0x4552b0: cell, y, x about (320, 160)): a point right of
## the centre gets the name's right end 16 px right of it, a point left of it the name's left end 16 px left of it; its top 14 px
## below the point, 32 px above it from y 200 on.  A cell off the map (14, 15, 25) gets it centred on (320, 160).  The name starts
## at x -640 (the first side picking) / 1280 on the target's y.
## Every frame it moves halfway to its target (FUN_00103050, t 0.5, on VU0); once the stage is in (DAT_0041969c = 5) its draw
## aims it at the picking side's corner: x 32 / 608 - its width, y 200 (FUN_0025eb90(side, 1)).  The band: the 14 points at
## 0x455320 times (width, height + 6) from (x, y - 3), a strip of (0.1, 0.1, 0.1) with the alphas at 0x528a40 (FUN_00269e18).
const STAGE_NAME_START := [-640.0, 1280.0]
const STAGE_NAME_CORNER := Vector3(32, 608, 200)           # x of the first side, x + width of the second, y
const STAGE_NAME_ORIGIN := Vector2(320, 160)
const STAGE_NAME_GAP := 16.0
const STAGE_NAME_LOW := Vector3(200, -32, 14)              # y >= 200: - 32, else + 14
const STAGE_NAME_RATE := 0.5
const STAGE_NAME_BAND_PAD := 6.0
const STAGE_NAME_BAND_DY := -3.0
const STAGE_NAME_BAND_RGB := 0.099999994
## B03 0x4552b0: stage cell -> its point (x, y) on the map, about STAGE_NAME_ORIGIN.
const STAGE_MAP := {0: Vector2(-157, -54), 1: Vector2(-219, -4), 2: Vector2(230, 7), 3: Vector2(220, 13), 6: Vector2(-212, -57),
	7: Vector2(-28, 19), 8: Vector2(-184, 1), 9: Vector2(-184, -42), 10: Vector2(53, 17), 11: Vector2(153, -6),
	12: Vector2(64, 71), 13: Vector2(110, 11), 16: Vector2(-105, 32), 17: Vector2(-81, 12), 18: Vector2(-126, -24),
	19: Vector2(230, 7), 20: Vector2(-172, -32), 21: Vector2(237, 4), 22: Vector2(-172, -32), 23: Vector2(-137, -2),
	26: Vector2(-71, -19), 27: Vector2(-259, 27), 28: Vector2(-70, 32), 29: Vector2(93, -43)}
## The curtain task (vtable 0x4b4af0, class 0x302, init FUN_0026a710; sc3_charselect_main makes it in state 6 while the stage
## layer is below 1, and it dies once the select's state is below 5): its inline sprite (+0x70, the task's +0x5c) is the 2D frame 4,
## the 560 x 240 world map, centred at (320, 160), depth 0.5, colour (1, 1, 1) at the curtain's alpha (+0x2c: SelectView3D.curtain),
## shown while that alpha is not 0 (+0x4c, FUN_0026a8e8); its draw (FUN_0026a9b8) adds the black 640 x 448 quad behind it at depth
## 0.6 with the same alpha (SelectView3D's curtain_rect).
const MAP_FRAME := 4
const MAP_HALF := Vector2(280, 120)        # about STAGE_NAME_ORIGIN
## The map's dots (FUN_0025e910, which STGNAME's draw FUN_0025ee50 calls first while the curtain task stands): after the text
## engine's reset `$l$p1#c$b1%C#Z` (B03 0x4d2450: the large system font, priority 1, colour code 7, blend 1, the grey (0.375,
## 0.375, 0.375) at the curtain's alpha, depth 0.49 just over the map), for each of the 30 cells in order whose record has a stage
## (+0x14c) and a point on the map (FUN_0025e890 = 2: STAGE_MAP) the glyph 0xa5 centred on the point (FUN_0011f6c8); the cell
## under the cursor (STGNAME +0x98, none on the RANDOM cell) larger and pulsing: `#z` 1.25, 1.25 (0x4d2460), `#c%C$p2` + the glyph
## (0x4d2468) with the colour code 7 and the brightness c = sin((DAT_00398f90 & 0x1f) / 32 turns) + 1 at the same alpha, priority
## 2, then `$l$p1#c%C` (0x4d2478) back to the grey; last `$b0$p0` (0x4d2490).  [C code, 2026-11-28]
const DOT_CODE := "$l$p1#c$b1%C#Z"
const DOT_CURRENT_ZOOM := "#z"
const DOT_CURRENT_CODE := "#c%C$p2"
const DOT_BACK_CODE := "$l$p1#c%C"
const DOT_END_CODE := "$b0$p0"
const DOT_GLYPH := 0xa5
const DOT_PALETTE := 7
const DOT_GREY := 0.375                    # 0x3ec00000
const DOT_DEPTH := 0.48999998              # DAT_004d2498: the double of the float 0x3efae147
const DOT_ZOOM := 1.25                     # 0x3ff4000000000000
const DOT_PULSE_MASK := 0x1f
const DOT_PULSE_RATE := 0.03125
## B03 0x455320: the band's 14 points (x of the width, y of the height + 6), a strip; 0x528a40: their alphas.
const STAGE_NAME_BAND := [Vector2(-0.099999994, 0.7), Vector2(-0.099999994, 0.29999998), Vector2(-0.06, 0.9),
	Vector2(-0.06, 0.099999994), Vector2(0, 1), Vector2(0, 0), Vector2(0.5, 1), Vector2(0.5, 0), Vector2(1, 1), Vector2(1, 0),
	Vector2(1.06, 0.9), Vector2(1.06, 0.099999994), Vector2(1.0999999, 0.7), Vector2(1.0999999, 0.29999998)]
const STAGE_NAME_ALPHA := [0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 0.5, 0.5, 0.25, 0.25, 0.0, 0.0]
## The RANDOM help box (vtable 0x4b4818, FUN_00268e38 / FUN_00269388): for a side's RANDOM cell a style-3 window (GameWindow,
## colours (0.1, 0.1, 0.1, 0.8) / (0.2, 0.2, 0.2, 0.85), depth 0.2, the grow) centred at x 160 / 480, y 152, as wide as its widest
## text + 16 clamped to 180 .. 256, 160 tall (180 and 10 px lower for a body taller than 42.5 px); for the stage select's RANDOM
## cell one centred at (320, 164), 180 .. 400 wide, its "?" too (every box code below 8 makes the icon task, 0x48 "?").  The box's
## +0x98 is its widest - 6 (250 / 394): the title's and the body's fit width.  The window is a child task of the box, so it goes with it.
## Once the window has grown to its width (vtable +0x184 >= the box's) the box shows the title (text 0x600017b) centred 16 px
## below the top in the medium system font, fitted to the widest - 6, CHRFACE's "?" (72) 40 px half size 74 px below the top and
## the body (0x600017c / 0x600017d) from 132 px.  The "?" grows, turns once and fades in over 12 frames (+0xa0), then pulses with
## t (+0x9c, + 1/128 turn a frame): brightness (sin t + 1) / 2 + 1, scale 1 + 0.1 |sin t|, a turn of 0.01 sin t.
## The confirm swaps it for the confirmed box (FUN_00268728 kills the box's roulette task and starts one with the code -0xf0, whose
## init FUN_00268560 gives the new box +0xa8 = 1): no window and no body, its centre 20 px higher (y 132), the title fading in by
## 1/12 a frame (+0xa4, "$b1#A" before the title), the "?" 60.95 px half size and 24 px lower (98 px below the top), both running
## at once; it stays until the stage select (the select's state above 4: FUN_00269388) [C code, 2026-11-27; a PCSX2x6 capture of
## the Standard select shows it from the confirm to the select's end, with no preview of the rolled fighter].  Under it, while
## sc3_fighter_ready(the side's player object, 1) fails (the roll's files still loading: `roll_ready`, SelectView3D.load_roll),
## NOW LOADING centred 100 px below its centre (FUN_00192260(0, x, y + 100) after FUN_00190618(0), B03 0x2696b0 .. 0x2696ec;
## NowLoading) [C code, 2026-11-27].
const HELP_X := [160.0, 480.0]
const HELP_Y := 152.0
const HELP_W := Vector2(180, 256)
const HELP_H := 160.0
const HELP_TALL := Vector2(180, 10)        # a body taller than 42.5 px: the box 180 tall, 10 px lower
const HELP_TALL_FROM := 42.5
const HELP_STAGE := Vector3(320, 164, 400) # the stage select's box: centre x, y, the widest
const HELP_FIT := 6.0                      # +0x98 = the widest - 6: the title's and the body's fit width
const HELP_ICON := 72
const HELP_ICON_HALF := 40.0
const HELP_ICON_Y := 74.0
const HELP_ICON_FADE := 0.0833333358168602 # +0xa0: + 1/12 a frame (float32 0x3daaaaab, summed in float32: 1 on the 13th)
const HELP_DONE_DY := -20.0                # the confirmed box: its centre 20 px higher
const HELP_DONE_HALF := 60.9523811340332   # its "?": half size 0x4273cf3d
const HELP_DONE_ICON_DY := 24.0            # its "?": 24 px lower in the box
const HELP_LOADING_DY := 100.0             # NOW LOADING: centred 100 px below the confirmed box's centre (+0x64)
const HELP_ICON_RATE := 0.0078125          # +0x9c: + DAT_00398f70 / 128 turn a frame
const HELP_ICON_PULSE := Vector2(0.099999994, 0.01)  # the scale's |sin t| and the turn's sin t
const HELP_TITLE_Y := 16.0
const HELP_BODY_Y := 132.0                 # the body's first line centred 132 px below the top (FUN_00190ce8), fitted to the
                                           # widest - 6 (`#z`) like the title
const HELP_TITLE_PALETTE := 0              # FUN_00269388: "$m$P1#z%i$b0" centred, after FUN_00190990's reset and `#C` 0xffe0e0e0
const HELP_TEXT := Color8(0xe0, 0xe0, 0xe0)
const HELP_COLOURS := [Color(0.099999994, 0.099999994, 0.099999994, 0.79999995), Color(0.19999999, 0.19999999, 0.19999999, 0.84999996)]
## The mode window (FUN_0025fdd8): a style-3 window 256 x 36 at x 28 (the first side without control) or 356, y 136 (80 in the
## Legend mode), with the mode's name (0x6000001 .. 3) centred in the medium system font at the proportional pitch; closed at its
## creation (so it shrinks away in the first 6 frames), opened when the title is done (CTITLE state 5, sc3_charselect_main) and
## killed when the waiting side's pick begins (its state 2 -> 0).  The Legend mode adds the prompt (0x6000080 in the small font,
## 256 x 62 at y 80), opened then.  The Standard mode's stands to the select's end or a challenger's join; the versus select (mode
## 0xd) has no mode window.
const MODE_X := [28.0, 356.0]
const MODE_Y := 136.0
const MODE_Y_LEGEND := 80.0
const MODE_SIZE := Vector2(256, 36)
const PROMPT_SIZE := Vector2(256, 62)      # 276 x 82 less the style-3 margins 2 x 10 (FUN_002d0458 / FUN_002d04b0)
## The Legend panel (task vtable 0x4b4908: FUN_002698f8 (x, 152, 276, 82), init FUN_00269950, draw FUN_00269a88): a style-3
## window inside its rectangle less the margins (10, FUN_002d0458 / FUN_002d04b0), colours (0, 0, 0, 0.6) both, the grow, depth
## 20.085 (behind the 2D), made with the mode window and closed at once, opened with it when the title is done (FUN_00269da8),
## killed only with the select.  While the window stands (state 3) the draw prints, for the code of the side still choosing
## (SelectModel.legend_code), "Lv.%3d" with the Legend record's level at (x + 66, y + 16) and its name at (x + 66, y + 48) in the
## medium system font at the fixed pitch (`$P0$m`, the formatter's default colour code 0, white), a white line from (x + 68,
## y + 40) to (x + 188, y + 40) (FUN_001227a0, width 1) and shows the cell task 0x1e at hole cell 4 + the human side (FUN_0025d7c0:
## full size, no shadow, no slide) with CHRFACE frame DAT_004686e0[id] + (k & 1) of the record (the table equals the grid
## cells' frames, `FACES`); for the RANDOM code "Lv.???", "??????????" and frame 0.  The x is 18 or 346 (MODE_X - the margin).
const LEGEND_PANEL_Y := 152.0
const LEGEND_PANEL_SIZE := Vector2(276, 82)
const LEGEND_MARGIN := 10.0
const LEGEND_COLOURS := [Color(0, 0, 0, 0.59999996), Color(0, 0, 0, 0.59999996)]
const LEGEND_LV_AT := Vector2(66, 16)
const LEGEND_NAME_AT := Vector2(66, 48)
const LEGEND_LINE := Vector3(68, 188, 40)  # x from, x to, y: from the panel's top left
const LEGEND_CELL := 4                     # the hole cell of the human side 0, the next for side 1
const LEGEND_RANDOM_FRAME := 0             # CHRFACE's "?" tile
const TEXT_LV := "Lv.%3d"                  # of "$P0$mLv.%3d" (0x4d28a0)
const TEXT_LV_RANDOM := "Lv.???"           # ... (0x4d28b8)
const TEXT_NAME_RANDOM := "??????????"     # ... (0x4d28c8)
# The bank's texts (TextBank, the board's language; these English copies stand in without text_bank.glb).
const TEXT_LEGEND_MODE := "LEGEND MODE"                                 # text 0x6000003
const TEXT_LEGEND_PROMPT := "Select a Legend\nCharacter to challenge."  # 0x6000080
const TEXT_TRAINING_MODE := "TRAINING MODE"                             # text 0x6000002
const TEXT_TRAINING_PROMPT := "Please select your opponent."            # text 0x6000044
const TEXT_STANDARD_MODE := "STANDARD MODE"                             # text 0x6000001
const ID_STANDARD_MODE := 0x6000001
const ID_LEGEND_MODE := 0x6000003
const ID_LEGEND_PROMPT := 0x6000080
const ID_TRAINING_MODE := 0x6000002
const ID_TRAINING_PROMPT := 0x6000044
const ID_RANDOM := 0x600017b
const ID_RANDOM_FIGHTER := 0x600017c
const ID_RANDOM_STAGE := 0x600017d
## Training's prompt (the task vtable 0x4bc418, FUN_002f9730 / FUN_002f9820), made by sc3_charselect_main when the computer's side
## leaves its waiting state: a style-3 window centred on (320, 192) and sized from text 0x6000044 (the medium font, proportional,
## centred across, anim kind 1), closed after 240 frames or once both sides have chosen (or a challenger came, or the mode is not
## 0x1a, or the computer side's +0xd0 is set), the task gone once it is closed.
const TRAINING_PROMPT_AT := Vector2(320, 192)
const TRAINING_PROMPT_FRAMES := 0xf0
## The key guide (the task HELPBOX, vtable 0x4b49a0, init FUN_0025f878, draw FUN_0025f8b0), the last thing drawn: a black band
## (alpha 0.5, depth 0.085) from (0, 422), 640 x 26, over it in the second text engine "G Change costume" at (8, 422) and "A B K
## Confirm" from 640 - (its width + 10 + 8).  The costume's half goes with the stage select (the select's state 6), and in the
## Legend mode stands only while the player picks the own fighter (`guide_costume`).
const GUIDE_BAND := Rect2(0, 422, 640, 26)
const GUIDE_BAND_COLOUR := Color(0, 0, 0, 0.5)
const GUIDE_X := 8.0
const GUIDE_GAP := 10.0
const ID_GUIDE_COSTUME := 0x6000007
const ID_GUIDE_CONFIRM := 0x6000008
const TEXT_GUIDE_COSTUME := "$Q36/ Change costume"
const TEXT_GUIDE_CONFIRM := "$Q33/$Q34/$Q35/ Confirm"
## The variant's label (sc3_charselect_main's side state 0, B03 0x262da8 ..): "COSTUME n", n the variant k + 1, at (24, 38), P2's
## ending at x 616, in the side's colour code, over a shadow (1, 2) px off [C code].  The game queues the shadow after the text: drawn under it.
const ID_COSTUME := 0x6000173
const TEXT_COSTUME := "COSTUME %d"
const COSTUME_FORMAT := "#X#Y$m$z0.75/1.0#c#C$P1%i"      # 0x4d25b8
const COSTUME_MEASURE := "$m$z0.75/1.0$P1%i"             # 0x4d25e0
const COSTUME_X := [24.0, 616.0]
const COSTUME_Y := 38.0
const COSTUME_SHADOW := [Vector2(25, 40), Vector2(615, 40)]   # x from the left, x of the right end; y
const SIDE_CODES := [0xb, 5]               # the sides' colour codes (`#c`)
const SHADOW_CODE := 0xc
const COSTUME_SHADOW_WORD := 0x78000000    # `#C`: black, alpha 0x78
## The versus stage select's texts (the select's state 6 in mode 0xd): "P1 SELECT STAGE" centred on the picking side's (145 / 495,
## 48), fitted to 200 px, 12 frames of 16, its shadow 2 px lower; "PLEASE WAIT" on the other side's, in the small font.
const ID_SELECT_STAGE := 0x6000177
const TEXT_SELECT_STAGE := "%s SELECT STAGE"
const ID_SIDE_NAMES := [0x6000124, 0x6000125]            # FUN_001922a0
const TEXT_SIDE_NAMES := ["P1", "P2"]
const SELECT_STAGE_FORMAT := "$m#z#c#C$P1%i"             # 0x4d2628
const WAIT_FORMAT := "$s#c#C$P1%i"                       # 0x4d2638
const TEXT_WAIT := "PLEASE WAIT"                         # 0x4d2648, no bank text
const STAGE_TEXT_X := [145.0, 495.0]
const STAGE_TEXT_Y := 48.0
const STAGE_TEXT_SHADOW_Y := 50.0
const STAGE_TEXT_FIT := 200.0
const STAGE_TEXT_BLINK := Vector2i(12, 16) # shown while (the VSync count & 15) < 12
const TEXT_RANDOM := "RANDOM"                                          # text 0x600017b
const TEXT_RANDOM_FIGHTER := "Character will be selected\nat random."  # 0x600017c
const TEXT_RANDOM_STAGE := "Stage will be selected at random."         # 0x600017d

var ok := false
var chrface: Array[Texture2D] = []
var stgthum: Array[Texture2D] = []
var two_d: Array[Texture2D] = []
var model: SelectModel
var stage_phase := false
var stage_side := 0
var frame := 0                             # game frames since the select opened
var entry := 0                             # the frame the shown cells started their slide
var cursor_t := [0.0, CURSOR_PHASE]
var cell_t := 0.0                          # the shared cell's pulse (the cell's +0x2c: it runs in state 3 only)
var subface_t := 0.0                       # its SUBFACE copy's
## The fighter cells' states (+0x169, FUN_0025be98) by grid cell, SMALL where none: 1 small, 2 full size, 4 the frame a cell both
## cursors share creates its SUBFACE copy (the copy's clock the cell's + 50 mod 100, its first step in the same frame, the cell's
## not yet; the game's word is 3 again once the cell's task has run), 3 pulsing with it.
var cell_state := {}
var cell_face := {}                        # grid cell -> the variant its face shows (+0x10a, FUN_0025bd30): the last a cursor gave it
var costume := [-1, -1]                    # per side: the variant its label names, -1 for no label (`_cells_step`)
var _at := [-1, -1]                        # per side: the cell its cursor stood on at its last choosing frame (the cursor's +0x133)
var _chose := [true, true]                 # per side: it chose at the last frame (its confirm's frame still sets its cell)
var stage_loaded := false                  # the stage select's stage is in (DAT_0041969c = 5; select.gd from SelectView3D)
var curtain := 0.0                         # the curtain task's alpha (select.gd from SelectView3D.curtain)
var roll_ready := [true, true]             # per side: its RANDOM roll's files are in (select.gd from SelectView3D.roll_ready)
var loading := NowLoading.new()            # NOW LOADING's pulse (DAT_003dd110 / DAT_003dd114)
var stage_name := {}                       # STGNAME while it names a stage: {cell, text, size, pos, target}
var help_box: Array = [{}, {}, {}]         # per side and the stage select: {win, rect, fade, t, w, done, title_a} while it stands
enum { HELP_NONE, HELP_OPEN, HELP_DONE }   # _help_kind: no box, the choosing side's box, the confirmed box
var mode_win: GameWindow                   # the select's +0x1af270
var prompt_win: GameWindow                 # +0x1af274
var legend_panel: GameWindow               # the Legend panel task's window (its +0x50; the task is the select's +0xbc)
var prompt_t := 0                          # training's prompt task's +0x28: its frames
var prompted := false                      # training's prompt task made for the player's pick
var _xform := Transform2D.IDENTITY         # this draw's 640 x 448 frame
var title := {state = 0, t = 0.0, alpha = 32.0, step = 0.39999998, scale = 10.0, fit = 1.0}
var sf: SysFont
var kf: KanjiFont


func _init(m: SelectModel = null) -> void:
	model = m
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	sf = SysFont.shared()
	kf = KanjiFont.shared()
	var w := sf.measure(TITLE, SysFont.LARGE, true, Vector2.ONE).x if sf.ok else 0.0
	title.fit = TITLE_FIT / w if w > TITLE_FIT else 1.0      # FUN_0025f078
	if not ResourceLoader.exists(SELECT_UI):
		push_warning("select: no %s (make import); the 2D select is off" % SELECT_UI)
		return
	chrface = ui_textures("chrface")
	stgthum = ui_textures("stgthum")
	two_d = ui_textures("two_d")
	ok = chrface.size() > HELP_ICON and two_d.size() > 3


## The textures of select_ui.glb's sheet `key` (chrface, stgthum, two_d) by frame; empty without the file.  (The mode select's
## faces are CHRFACE too: its a2/0023 is the bundle's chunk.)
static func ui_textures(key: String) -> Array[Texture2D]:
	if not ResourceLoader.exists(SELECT_UI):
		return []
	var ui := (load(SELECT_UI) as PackedScene).instantiate()
	var sel: Dictionary = SelectView3D._root_extras(ui).get("sc3_select", {})
	ui.free()
	return png_textures(sel.get(key, []))


static func png_textures(pngs: Array) -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	for b in pngs:
		var img := Image.new()
		out.append(ImageTexture.create_from_image(img) if b is String and b != "" \
				and img.load_png_from_buffer(Marshalls.base64_to_raw(b)) == OK else null)
	return out


## Text `id` of the bank in the board's language (TextBank.shared, the arcade sets its language), `fallback` its English copy.
func _t(id: int, fallback: String) -> String:
	return TextBank.shared().text(id, fallback)


## The stage select opens or closes: its cells (or the fighters') slide in anew.
func show_stage(on: bool, side := 0) -> void:
	if on != stage_phase:
		stage_phase = on
		entry = frame
		cell_state.clear()                     # FUN_002609f0: every cell back to state 1
	stage_side = side


## One game frame of the animations: the title, the pulses.
func step() -> void:
	frame += 1
	var was: int = title.state
	_title_step()
	_mode_windows(was != 5 and title.state == 5)
	_cells_step()
	for s in 2:
		cursor_t[s] = _pulse_step(cursor_t[s])
	_help_step()
	_stage_name_step()
	queue_redraw()


## The Legend mode's and training's windows (FUN_0025fdd8, sc3_charselect_main): made closed with the mode, the mode window opened
## by the end of the title (`title_done`; at once when the mode comes after it), swapped for the prompt at the first pick's confirm;
## a joining player (FUN_00261418, SelectModel.versus_join) closes them for good and ends the Legend panel.
func _mode_windows(title_done: bool) -> void:
	var legend := model != null and not model.legend.is_empty()
	if model != null and model.second >= 0 and not legend:
		_training_windows(title_done)
		return
	var cpu := model.no_pick.find(true) if model != null and not legend else -1
	if cpu >= 0:                               # the Standard mode: no pick begins on that side, the window stands
		_open_mode_window(MODE_X[cpu], MODE_Y, ID_STANDARD_MODE, TEXT_STANDARD_MODE, title_done)
		mode_win.step()
		return
	if not legend:
		legend_panel = null                    # its task ends at once (FUN_00261418, the select's end FUN_002609f0)
		for win in [mode_win, prompt_win]:     # the windows close for good (vtable +0x3c) and shrink away
			if win != null and not win.killed():
				win.close_kill()
	elif legend_panel == null:
		var x: float = MODE_X[model.second]    # the windows take the half of the side without the player (+0x5e of side 0)
		_open_mode_window(x, MODE_Y_LEGEND, ID_LEGEND_MODE, TEXT_LEGEND_MODE, title_done)
		prompt_win = GameWindow.new(Rect2(Vector2(x, MODE_Y_LEGEND), PROMPT_SIZE)).set_text(_t(ID_LEGEND_PROMPT, TEXT_LEGEND_PROMPT), SysFont.SMALL,
				true, true, true)
		legend_panel = GameWindow.new(legend_panel_window(legend_panel_rect(model.second)), LEGEND_COLOURS)
		prompt_win.close()
		legend_panel.close()
		if title.state == 5:
			legend_panel.open()
	elif title_done:
		if mode_win != null and not mode_win.killed():     # a window the first pick has closed for good stays closed
			mode_win.open()
		legend_panel.open()
	if legend and not model.waiting(model.second) and mode_win != null and not mode_win.killed():
		mode_win.close_kill()
		prompt_win.open()
	for win in [mode_win, prompt_win, legend_panel]:
		if win != null:
			win.step()
	if mode_win != null and mode_win.dead:
		mode_win = null
	if prompt_win != null and prompt_win.dead:
		prompt_win = null


## The mode window, made closed with the select (it shrinks at once) and opened by the title's end; a window made after that opens
## in the same frame, one closed for good stays closed.
func _open_mode_window(x: float, y: float, id: int, fallback: String, title_done: bool) -> void:
	var made := mode_win == null
	if made:
		mode_win = GameWindow.new(Rect2(Vector2(x, y), MODE_SIZE)).set_text(_t(id, fallback), SysFont.MEDIUM, true, true, true)
		mode_win.close()
	if not mode_win.killed() and (title_done or made and title.state == 5):
		mode_win.open()


## Training's: the mode window on the computer's half (x 28 for side 0, 356 for side 1; y 136), killed when its pick begins,
## when the prompt task starts.
func _training_windows(title_done: bool) -> void:
	var cpu := model.second
	var picked := not model.waiting(cpu)
	if not picked and mode_win == null:
		_open_mode_window(MODE_X[cpu], MODE_Y, ID_TRAINING_MODE, TEXT_TRAINING_MODE, title_done)
		prompted = false
	elif title_done and mode_win != null and not mode_win.killed():
		mode_win.open()
	if picked and not prompted:
		prompted = true
		if mode_win != null and not mode_win.killed():
			mode_win.close_kill()
		prompt_win = GameWindow.around_text(TRAINING_PROMPT_AT, _t(ID_TRAINING_PROMPT, TEXT_TRAINING_PROMPT), sf, SysFont.MEDIUM, true)
		prompt_t = 0
	if prompt_win != null and not prompt_win.killed():
		prompt_t += 1
		if prompt_t > TRAINING_PROMPT_FRAMES or model.both_confirmed():
			prompt_win.close_kill()
	for win in [mode_win, prompt_win]:
		if win != null:
			win.step()
	if mode_win != null and mode_win.dead:
		mode_win = null
	if prompt_win != null and prompt_win.dead:
		prompt_win = null


## The help boxes: a box stands while its RANDOM cell is under the cursor; its window opens with it and goes with it.  The confirm
## replaces a side's box with the confirmed one (no window, the title fading in).
func _help_step() -> void:
	for i in 3:
		var kind := _help_kind(i)
		if kind == HELP_NONE:
			help_box[i] = {}
			continue
		var b: Dictionary = help_box[i]
		var done := kind == HELP_DONE
		if b.is_empty() or b.done != done:
			var box := _help_rect(i, done)
			b = {win = null if done else GameWindow.new(box, HELP_COLOURS), rect = box, fade = 0.0, t = 0.0, w = box.size.x,
					done = done, title_a = 0.0, fit = help_fit(i)}
			help_box[i] = b
		if done:
			b.title_a = clampf(StageAnim.f32(b.title_a + HELP_ICON_FADE), 0.0, 1.0)
		else:
			b.win.step()
			if b.win.drawn_width() < b.w:      # FUN_00269388 waits for the window
				continue
		if b.fade < 1.0:
			b.fade = clampf(StageAnim.f32(b.fade + HELP_ICON_FADE), 0.0, 1.0)
		else:
			b.t = fmod(b.t + HELP_ICON_RATE, 1.0)


## Which box `i` (0 / 1 a side's, 2 the stage select's) stands: HELP_OPEN while its side has the cursor on the RANDOM cell and
## chooses, HELP_DONE once that side has confirmed it (until the stage select), else HELP_NONE.
func _help_kind(i: int) -> int:
	if model == null or frame - entry < ENTRY_FRAMES:
		return HELP_NONE
	if i == 2:
		return HELP_OPEN if stage_phase and Roster.STAGE_GRID[model.stage_cell] == Roster.GRID_RANDOM else HELP_NONE
	if stage_phase or not model.picks(i) or model.fighter_id(i) >= 0:
		return HELP_NONE
	return HELP_DONE if model.confirmed[i] else HELP_OPEN


## FUN_00268e38: box `i`'s window: as wide as the widest text + 16 (180 .. the widest), 160 tall or 180 and 10 px lower; the
## confirmed box (`done`) measures no body and stands 20 px higher.
func _help_rect(i: int, done := false) -> Rect2:
	var c := Vector2(HELP_STAGE.x, HELP_STAGE.y) if i == 2 else Vector2(HELP_X[i], HELP_Y)
	var widest := HELP_STAGE.z if i == 2 else HELP_W.y
	var body := _t(ID_RANDOM_STAGE, TEXT_RANDOM_STAGE) if i == 2 else _t(ID_RANDOM_FIGHTER, TEXT_RANDOM_FIGHTER)
	var tw := sf.measure(_t(ID_RANDOM, TEXT_RANDOM), SysFont.MEDIUM, true, Vector2.ONE).x if sf.ok else 0.0
	var bm := Vector2.ZERO if done else _body_size(body)
	if done:
		c.y += HELP_DONE_DY
	var sz := Vector2(clampf(maxf(tw, bm.x) + 16.0, HELP_W.x, widest), HELP_H)
	if bm.y > HELP_TALL_FROM:
		sz.y = HELP_TALL.x
		c.y += HELP_TALL.y
	return Rect2(c - sz * 0.5, sz)


## The body's width and height (FUN_00191328 on the second text engine, after FUN_00190990's reset: scale 1, proportional).
func _body_size(body: String) -> Vector2:
	return kf.measure(body) if kf.ok else Vector2(0.0, KanjiFont.LINE * body.split("\n").size())


## STGNAME's text: the stage grid record's text id in the bank's language (FUN_0025eb90), as the help body.
static func stage_text(stage_id: int, layout: int) -> String:
	return TextBank.shared().text(Roster.stage_text_id(stage_id, layout), Roster.stage_name(stage_id, layout))


## STGNAME's frame: a new stage cell under the cursor places the name (FUN_0025eb90(side, 0)), the RANDOM cell or the fighter
## select drops it; then it moves halfway to its target, and once the stage is in its target is the picking side's corner.
func _stage_name_step() -> void:
	var cell := model.stage_cell if model != null and stage_phase else -1
	var e := Roster.stage_of_cell(cell)
	if e.x < 0:
		stage_name = {}
		return
	var moved: bool = stage_name.get("cell", -1) != cell
	if moved:                                  # the move also sets the stage (FUN_001e9250): not in before the next frames
		var text := stage_text(e.x, e.y)
		var size := _body_size(text)
		var t := stage_name_target(cell, size.x)
		stage_name = {cell = cell, text = text, size = size, target = t, pos = Vector2(STAGE_NAME_START[stage_side], t.y)}
	var p: Vector2 = stage_name.pos
	var t: Vector2 = stage_name.target
	stage_name.pos = Vector2(StageAnim.chop_add(p.x * STAGE_NAME_RATE, t.x * STAGE_NAME_RATE),
			StageAnim.chop_add(p.y * STAGE_NAME_RATE, t.y * STAGE_NAME_RATE))
	if stage_loaded and not moved:
		stage_name.target = Vector2(STAGE_NAME_CORNER.y - stage_name.size.x if stage_side else STAGE_NAME_CORNER.x, STAGE_NAME_CORNER.z)


## FUN_0025eb90(side, 0)'s target for a name `w` wide on stage cell `cell`: by the cell's point on the map, or centred on (320, 160).
static func stage_name_target(cell: int, w: float) -> Vector2:
	if not STAGE_MAP.has(cell):
		return Vector2(StageAnim.f32(STAGE_NAME_ORIGIN.x - w * 0.5), STAGE_NAME_ORIGIN.y)
	var m: Vector2 = STAGE_MAP[cell]
	var x := m.x + STAGE_NAME_GAP - w if m.x >= 0.0 else m.x - STAGE_NAME_GAP
	var y := m.y + STAGE_NAME_ORIGIN.y
	return Vector2(StageAnim.f32(x + STAGE_NAME_ORIGIN.x), y + (STAGE_NAME_LOW.y if y >= STAGE_NAME_LOW.x else STAGE_NAME_LOW.z))


## The fighter cells' states (sc3_charselect_main's side state 0, on every frame of a choosing side, P1 first; FUN_0025be98 on its
## sprite): the cell a cursor leaves goes back to small, even with the other side's confirmed cursor on it; the cell it stands on
## is full size with its variant's face, or, with the other side's cursor on it too, pulses between P1's face and the SUBFACE copy
## with P2's, on the clock of P1's cursor at the start.  Once both have chosen the cells stay as they are.  [C code]
func _cells_step() -> void:
	costume = [-1, -1]
	if model == null or stage_phase:
		return
	if model.joined:
		_cells_joined()
		return
	var fresh := -1
	for s in 2:
		if not model.picks(s) or s == model.opened:
			_chose[s] = true
			continue
		if model.confirmed[s] and not _chose[s]:
			continue
		_chose[s] = not model.confirmed[s]
		var c: int = model.cursor[s]
		if model.fighter_id(s) >= 0 and (model.legend.is_empty() or s != model.second):    # FUN_0025b650
			costume[s] = model.k[s]
		if _at[s] >= 0 and _at[s] != c:
			cell_state[_at[s]] = SMALL
		_at[s] = c
		var shared: bool = _at[1 - s] == c and model.picks(1 - s)
		if not shared:
			cell_state[c] = FULL
		elif not cell_state.get(c, SMALL) in [PULSING, COPYING]:
			cell_state[c] = COPYING
			cell_t = cursor_t[0]
			subface_t = _pulse_step(fmod(cell_t + SUBFACE_PHASE, PULSE_FRAMES))     # FUN_0012f688(t + 50, 100); the copy's
			                                                                        # own task, made in this frame, runs in it too
			fresh = c
		cell_face[c] = model.k[0] if shared else model.k[s]
	var p := pulsing_cell()
	if p >= 0 and p != fresh:
		cell_state[p] = PULSING
		cell_t = _pulse_step(cell_t)
		subface_t = _pulse_step(subface_t)


## The frame a second player joins in (FUN_00261418, FUN_0025fb30): every cell small but the cursors' own, full size with their
## sides' faces in turn (a shared cell pulses from the next frame on), and a cursor made anew with its first clock (FUN_0025c9e0).
func _cells_joined() -> void:
	model.joined = false
	cell_state.clear()
	for s in 2:
		if model.new_cursor[s]:
			model.new_cursor[s] = false
			cursor_t[s] = CURSOR_PHASE * s
		_at[s] = model.cursor[s]
		_chose[s] = true
		cell_state[_at[s]] = FULL
		cell_face[_at[s]] = model.k[s]


## The cell in state 3 or 4, -1 for none.
func pulsing_cell() -> int:
	for c in cell_state:
		if cell_state[c] in [PULSING, COPYING]:
			return c
	return -1


## The pulse clocks (FUN_0025cf10 / FUN_0025be98): +1 a frame, back to 0 once past 100.
static func _pulse_step(t: float) -> float:
	t += 1.0
	return 0.0 if t > PULSE_FRAMES else t


## cos(t / 100 turns) (FUN_00100aa8 = FUN_001009b8 of x + 0.25: the sine a quarter turn on).
static func pulse(t: float) -> float:
	return cos(TAU * t / PULSE_FRAMES)


## FUN_0025f190: the title's state machine (0 wait, 2 shrink and fade in, 4 stretch and fade out, 5 done).
func _title_step() -> void:
	title.t += 1.0
	var u: float = title.t - 30.0
	match int(title.state):
		0:
			if u > 29.0:
				title.state = 2
		2:
			title.alpha = minf(title.alpha + 2.0, 255.0)
			var s: float = title.step
			title.step = s - 0.0019999999
			title.scale -= s
			if title.step < 0.0009999999:
				title.step = 0.0009999999
			title.scale = maxf(title.scale, title.fit)
			if u > 120.0:
				title.state = 4
		4:
			title.alpha = maxf(title.alpha - 10.0, 10.0)
			title.scale = minf(title.scale + 0.39999998, 12.0)
			if u > 136.0:
				title.state = 5


## The cell's slide position `n` frames into the entry (FUN_0025be98: +0x174 counts 30 down, each frame above 0 adds the constant
## step (target - start) / 30, the 30th puts the cell on its place).
static func cell_position(cell: int, n: int) -> Vector2:
	var target: Vector2 = CELL_POS[cell]
	if n >= ENTRY_FRAMES:
		return target
	return CELL_START + (target - CELL_START) / ENTRY_FRAMES * maxi(n, 0)


## The shadow's offset from its cell at x (out from the screen centre, FUN_0025ba08 / FUN_0025bda0) [L: the exact curve].
static func shadow_offset(x: float, scale: Vector2) -> Vector2:
	return Vector2(SHADOW_SHIFT.x * (x - 320.0) / 160.0, SHADOW_SHIFT.y) * scale


## The Legend panel's rectangle (FUN_002698f8's x, y, w, h): the mode window's x less the margin, on the half of side `s`, the one
## the player does not play.
static func legend_panel_rect(s := 1) -> Rect2:
	return Rect2(Vector2(MODE_X[s] - LEGEND_MARGIN, LEGEND_PANEL_Y), LEGEND_PANEL_SIZE)


## Its window (FUN_00269950): the rectangle less the style-3 margins.
static func legend_panel_window(r: Rect2) -> Rect2:
	return r.grow(-LEGEND_MARGIN)


## What the panel shows for the code `code` (FUN_00269a88): {lv, name: the texts, face: the CHRFACE frame of cell 0x1e}; {} for
## a code without a Legend record.
func legend_panel_content(code: int) -> Dictionary:
	if code == Roster.GRID_RANDOM:
		return {lv = TEXT_LV_RANDOM, name = TEXT_NAME_RANDOM, face = LEGEND_RANDOM_FRAME}
	var r := model.legend_record(code) if model != null and code >= 0 else {}
	if r.is_empty():
		return {}
	var c := Roster.cell_of(code)
	var f: int = FACES[c] if c >= 0 else 0  # DAT_004686e0[id]: the cell's frame, 0 for an id without one
	return {lv = TEXT_LV % int(r.lv), name = String(r.name), face = f + (int(r.k) & 1)}


## The Legend panel: its window and, while it stands, the record's level and name, the line and the face in cell 0x1e.
func _legend_panel() -> void:
	if legend_panel == null:
		return
	legend_panel.draw(self, sf)
	if legend_panel.state() != GameWindow.STANDING:
		return
	var p := legend_panel_content(model.legend_code())
	if p.is_empty():
		return
	var at := legend_panel_rect(model.second).position
	var tex := _face_tex(p.face)
	if tex != null:
		_quad(tex, Rect2(CELL_POS[LEGEND_CELL + 1 - model.second] - CELL_HALF, CELL_HALF * 2.0), Rect2(Vector2.ZERO, tex.get_size()), Color.WHITE)
	draw_line(at + Vector2(LEGEND_LINE.x, LEGEND_LINE.z), at + Vector2(LEGEND_LINE.y, LEGEND_LINE.z), Color.WHITE, 1.0)
	if sf.ok:
		sf.draw(self, p.lv, at + LEGEND_LV_AT, SysFont.MEDIUM, false, 0, Color.WHITE, Vector2.ONE)
		sf.draw(self, p.name, at + LEGEND_NAME_AT, SysFont.MEDIUM, false, 0, Color.WHITE, Vector2.ONE)


## The face frame of grid cell `cell` with variant `k` (FUN_0025bd30: + k & 1 on a cell with two or more variants).
static func face(cell: int, k := 0) -> int:
	var f: int = FACES[cell]
	return f if f == NO_FRAME or Roster.grid_code(cell) >= Roster.GRID_RANDOM else f + (k & 1)


func _draw() -> void:
	if not ok or model == null:
		return
	var r := BoutHud.fit_rect(size)                   # the 640 x 448 frame on a 4:3 picture centred in the control
	var base := Transform2D(0, r.size / SCREEN, 0, r.position)
	_xform = base
	draw_set_transform_matrix(base)
	if stage_phase and curtain > 0.0:
		_map()
	for b in bg_draw_order():
		_bg(b)
	var f := frame - entry
	if stage_phase:
		_stage(f)
	else:
		_fighters(f)
	draw_set_transform_matrix(base)
	if sf.ok:
		draw_timer(self, sf, model.timer_shown(), TIMER_POS)
	if not stage_phase and title.state != 0 and title.state != 5 and sf.ok:
		var sx: float = title.scale
		var sy: float = 1.0 / sx if title.state == 4 else sx
		var a := title_alpha(title.alpha)
		# the dark copy is queued after the white one: the OT's LIFO bucket draws it first, under the white
		sf.draw_centred(self, TITLE, TITLE_POS + Vector2.ONE, SysFont.LARGE, true, TITLE_PALETTE, Color(TITLE_SHADOW, a), Vector2(sx, sy), true)
		sf.draw_centred(self, TITLE, TITLE_POS, SysFont.LARGE, true, TITLE_PALETTE, Color(1, 1, 1, a), Vector2(sx, sy), true)
	for s in 2:
		for q in costume_runs(sf, s, costume[s], _t(ID_COSTUME, TEXT_COSTUME)):
			sf.draw_run(self, q, q.modulate)
	if stage_phase and versus():
		for q in stage_text_runs(sf, stage_side, _t(ID_SELECT_STAGE, TEXT_SELECT_STAGE),
				_t(ID_SIDE_NAMES[stage_side], TEXT_SIDE_NAMES[stage_side]), frame):
			sf.draw_run(self, q, q.modulate)
	_guide()
	draw_set_transform_matrix(Transform2D.IDENTITY)


## Two players pick (the game mode 0xd): neither side is the computer's or waits for a second pick.
func versus() -> bool:
	return model.second < 0 and not model.no_pick.has(true)


## The label of side `s`'s variant `k` (-1: none) with the text `text`, as `font`'s runs in the order they are drawn.
static func costume_runs(font: SysFont, s: int, k: int, text: String) -> Array:
	if k < 0 or not font.ok:
		return []
	var st := SysFont.State.new()
	font.apply(st, "$b1")
	var x := Vector2(COSTUME_X[s], COSTUME_SHADOW[s].x)
	if s == 1:
		x -= Vector2.ONE * font.advance(st, COSTUME_MEASURE, [text, k + 1]).x
	var out := font.apply(st, COSTUME_FORMAT, [x.y, COSTUME_SHADOW[s].y, SHADOW_CODE, COSTUME_SHADOW_WORD, text, k + 1])
	out.append_array(font.apply(st, COSTUME_FORMAT, [x.x, COSTUME_Y, SIDE_CODES[s], -1, text, k + 1]))
	return out


## The versus stage select's texts at the VSync count `tick`: side `s` picks, `text` its line for the name `who`.
static func stage_text_runs(font: SysFont, s: int, text: String, who: String, tick: int) -> Array:
	if not font.ok:
		return []
	var st := SysFont.State.new()
	font.apply(st, "$b1")
	var out := []
	if tick % STAGE_TEXT_BLINK.y < STAGE_TEXT_BLINK.x:
		var z := clampf(STAGE_TEXT_FIT / font.advance(st, SELECT_STAGE_FORMAT, [1.0, 1.0, SIDE_CODES[s], 1, text, who]).x, 0.0, 1.0)
		out = font.centred(st, Vector2(STAGE_TEXT_X[s], STAGE_TEXT_SHADOW_Y), SELECT_STAGE_FORMAT, [z, 1.0, SHADOW_CODE, 0x80000000, text, who])
		out.append_array(font.centred(st, Vector2(STAGE_TEXT_X[s], STAGE_TEXT_Y), SELECT_STAGE_FORMAT, [z, 1.0, SIDE_CODES[s], -1, text, who]))
	out.append_array(font.centred(st, Vector2(STAGE_TEXT_X[1 - s], STAGE_TEXT_Y), WAIT_FORMAT, [0, -1, TEXT_WAIT]))
	return out


## The key guide shows the costume's key: not in the stage select; in the Legend mode while the player picks the own fighter (the
## Legend's side waits, the side state 2).
func guide_costume() -> bool:
	return not stage_phase and (model.legend.is_empty() or model.waiting(model.second))


## The key guide's texts as KanjiFont.line_pieces: the costume's (when it shows), then the confirm's.
func guide_pieces() -> Array:
	var out := []
	if guide_costume():
		out = kf.line_pieces(_t(ID_GUIDE_COSTUME, TEXT_GUIDE_COSTUME), GUIDE_BAND.position + Vector2(GUIDE_X, 0), KanjiFont.State.new())
	var confirm := _t(ID_GUIDE_CONFIRM, TEXT_GUIDE_CONFIRM)
	var x := SCREEN.x - (kf.advance(confirm, KanjiFont.State.new()) + GUIDE_GAP + GUIDE_X)
	out.append_array(kf.line_pieces(confirm, Vector2(x, GUIDE_BAND.position.y), KanjiFont.State.new()))
	return out


func _guide() -> void:
	draw_rect(BoutHud.widened(GUIDE_BAND, screens_wide(size)), GUIDE_BAND_COLOUR)      # to the window's sides, as the wall [port]
	if not kf.ok:
		return
	for p in guide_pieces():
		if p.has("icon"):
			var r := sf.icon_run(p.icon, 0, SysFont.PRIORITY) if sf.ok else {}
			if not r.is_empty():
				sf.draw_run(self, r, r.modulate)
		elif p.has("quads"):
			kf.draw_glyphs(self, p.quads, p.colour, p.scale)


## The timer task's digits (FUN_002925f8; the select's and the mode select's, both made at the scale 0.7): `shown` (SelectModel
## .shown_seconds, -1 blinking off) as two digits of the large font, each centred at `at` -+ 20 x the scale.
static func draw_timer(ci: CanvasItem, font: SysFont, shown: int, at: Vector2) -> void:
	if shown < 0:
		return
	var digits := "%02d" % mini(shown, 99)
	for i in 2:
		font.draw_centred(ci, digits[i], at + Vector2((i * 2 - 1) * TIMER_DIGIT_DX * TIMER_SCALE, 0), SysFont.LARGE, false,
				TIMER_PALETTE, Color.WHITE, Vector2.ONE * TIMER_SCALE)


## The curtain's map and its dots, behind the BG sprites (depth 0.5 / 0.49 against their 0.32).
func _map() -> void:
	var tex: Texture2D = two_d[MAP_FRAME] if MAP_FRAME < two_d.size() else null
	if tex:
		_quad(tex, Rect2(STAGE_NAME_ORIGIN - MAP_HALF, MAP_HALF * 2.0), Rect2(Vector2.ZERO, tex.get_size()), Color(1, 1, 1, curtain))
	var cell := model.stage_cell if Roster.stage_of_cell(model.stage_cell).x >= 0 else -1
	for r in map_dots(sf, cell, curtain, frame):
		sf.draw_run(self, r, r.modulate)


## FUN_0025e910's runs for the cursor's stage cell `current` (-1 none), the curtain's `alpha` and the VSync count `tick`, in the
## order they are drawn: the ordering table draws a higher priority's entry later and a later run of one entry first (BattleText
## .ordered); empty without the font.  [L: the order between the priorities; `#Z` puts the runs at the map's depth]
static func map_dots(font: SysFont, current: int, alpha: float, tick: int) -> Array:
	if not font.ok:
		return []
	var grey := Color(DOT_GREY, DOT_GREY, DOT_GREY, alpha)
	var glyph := String.chr(DOT_GLYPH)
	var st := SysFont.State.new()
	var runs := font.apply(st, DOT_CODE, [DOT_PALETTE, grey, DOT_DEPTH])
	for c in Roster.STAGE_GRID.size():
		if not STAGE_MAP.has(c) or Roster.stage_of_cell(c).x < 0:
			continue
		var at: Vector2 = STAGE_NAME_ORIGIN + STAGE_MAP[c]
		if c != current:
			runs += font.centred(st, at, glyph)
			continue
		var k := dot_pulse(tick)
		runs += font.apply(st, DOT_CURRENT_ZOOM, [DOT_ZOOM, DOT_ZOOM])
		runs += font.centred(st, at, DOT_CURRENT_CODE + glyph, [DOT_PALETTE, Color(k, k, k, alpha)])
		runs += font.apply(st, DOT_BACK_CODE, [DOT_PALETTE, grey])
	runs += font.apply(st, DOT_END_CODE)
	var out := []
	for p in [1, 2]:
		for i in range(runs.size() - 1, -1, -1):
			if int(runs[i].priority) == p:
				out.append(runs[i])
	return out


## The cursor's dot's brightness at the VSync count `tick`: sin((tick & 0x1f) x 0.03125 turns) + 1 (FUN_001009b8), 0 .. 2.
static func dot_pulse(tick: int) -> float:
	return StageAnim.f32(StageAnim.f32(sin(TAU * StageAnim.f32(float(tick & DOT_PULSE_MASK) * DOT_PULSE_RATE))) + 1.0)


## BG00 .. BG05 in the order they are drawn: one depth bucket, LIFO, so the reverse of their queueing (record) order.
static func bg_draw_order() -> Array:
	var order := BG.duplicate()
	order.reverse()
	return order


## Record `b`'s place on the screen (FUN_00110128): art for a 16:9 screen (the record's flags 0xc0, the task's +0x6f bit 0x80), which
## a 4:3 one shows BoutHud.WIDE_ART times as wide about its middle, so the wall's outer pillars and the blades' ends leave it.  (The game's
## 16:9 mode fills the wide screen with the art and draws the rest 1 / WIDE_ART as wide, the same proportion.)  In a window `wide`
## 4:3 screens wide (`screens_wide`) the marble wall alone goes on to the sides [port]: the frame, the emblem and the blades keep
## their proportion to the cells.
static func bg_rect(b: Array, wide := 1.0) -> Rect2:
	return BoutHud.widened(BoutHud.sprite_rect(Vector2(b[1], b[2]), Vector2(b[3], b[4]), int(b[5]) >> 4),
			maxf(BoutHud.WIDE_ART, wide * WALL_REACH) if b[0] == WALL_FRAME else BoutHud.WIDE_ART)


## How many 4:3 screens of its height `window` is wide, at least 1.
static func screens_wide(window: Vector2) -> float:
	var r := BoutHud.fit_rect(window)
	return maxf(window.x / r.size.x, 1.0) if r.size.x > 0.0 else 1.0


## The part of the record's sheet it shows, in texels: the UVs of its frame (B03 0x4d28e0, 4 x 16 bytes a frame) end at the sprite's
## size, short of the 192 rows of the wall's sheet and the 64 of the blades'.
static func bg_source(b: Array) -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(b[3], b[4]) * (2.0 if int(b[5]) >> 4 == BoutHud.CENTRED else 1.0))


func _bg(b: Array) -> void:
	var tex: Texture2D = two_d[b[0]] if b[0] < two_d.size() else null
	if tex != null:
		_quad(tex, bg_rect(b, screens_wide(size)), bg_source(b), Color.WHITE, b[6])


## The source rectangle that draws `src` mirrored: Godot mirrors one of negative width about its own place, its position stays the
## left edge.  Regression: the position was moved to the right edge, so the wall's right half and the ornament's left one drew the
## texture's last column.
static func mirrored(src: Rect2) -> Rect2:
	return Rect2(src.position, Vector2(-src.size.x, src.size.y))


## A sprite: `src` of `tex` (texels) into `rect`, mirrored when `flip`.
func _quad(tex: Texture2D, rect: Rect2, src: Rect2, colour: Color, flip := false) -> void:
	draw_texture_rect_region(tex, rect, mirrored(src) if flip else src, colour)


func _fighters(f: int) -> void:
	_legend_panel()
	for c in Roster.GRID.size():
		if FACES[c] == NO_FRAME:
			continue
		var state: int = cell_state.get(c, SMALL)
		var pulsing := state == PULSING
		var sub := _face_tex(face(c, model.k[1])) if pulsing else null   # FUN_0025bd30 with the second player's +0x2360
		_cell(_face_tex(face(c, cell_face.get(c, 0))), cell_position(c, f), state != SMALL, pulsing,
				Roster.grid_code(c) == Roster.GRID_RANDOM, sub)
	if f >= ENTRY_FRAMES:
		var shared: bool = model.cursor[0] == model.cursor[1] and model.picks(0) and model.picks(1)
		for s in 2:
			if model.picks(s):                 # the cursor's +0x11b: none for a side without control (Standard's computer)
				_cursor(s, CELL_POS[model.cursor[s]], shared)
	for win in [mode_win, prompt_win]:
		if win != null:
			win.draw(self, sf)
	for s in 2:
		if model.picks(s):
			_name(s)
	for s in 2:
		if not help_box[s].is_empty():
			_help(help_box[s], _t(ID_RANDOM_FIGHTER, TEXT_RANDOM_FIGHTER))
			var at := loading_at(help_box[s], roll_ready[s])
			if at.x >= 0.0:
				NowLoading.draw(self, sf, at, NowLoading.CENTRED, loading.frames(frame))


## Where box `b` prints NOW LOADING (FUN_00269388: the confirmed box while its side's roll is not `ready`), (-1, -1) for none.
static func loading_at(b: Dictionary, ready: bool) -> Vector2:
	if b.is_empty() or not b.done or ready:
		return Vector2(-1, -1)
	var c: Vector2 = (b.rect as Rect2).get_center()
	return Vector2(c.x, c.y + HELP_LOADING_DY)


func _stage(f: int) -> void:
	for c in Roster.STAGE_GRID.size():
		if THUMBS[c] == NO_FRAME:
			continue
		var tex: Texture2D = stgthum[THUMBS[c]] if THUMBS[c] < stgthum.size() else null
		_cell(tex, cell_position(c, f), model.stage_cell == c, false, Roster.STAGE_GRID[c] == Roster.GRID_RANDOM, null)
	if f >= ENTRY_FRAMES:
		_cursor(stage_side, CELL_POS[model.stage_cell], false)
	if not stage_name.is_empty():
		_stage_name(stage_name)
	if not help_box[2].is_empty():
		_help(help_box[2], _t(ID_RANDOM_STAGE, TEXT_RANDOM_STAGE))


func _face_tex(fr: int) -> Texture2D:
	return chrface[fr] if fr < chrface.size() else null


## A cell: its shadow, then the face, small (state 1) or full size (2, a cursor on it), pulsing (3) when both cursors share it;
## `sub`, the SUBFACE copy's face, between the shadow and the face (depth + 0.001, the shadow's + 0.002; FUN_0025ba08 kind 2).
func _cell(tex: Texture2D, at: Vector2, full: bool, pulsing: bool, single: bool, sub: Texture2D) -> void:
	if tex == null:
		return
	var scale := Vector2.ONE if full else CELL_SMALL
	var half := CELL_HALF * scale
	var src := Rect2(Vector2.ZERO, tex.get_size())
	_quad(tex, Rect2(at + shadow_offset(at.x, scale) - half, half * 2.0), src, Color(0, 0, 0, SHADOW_ALPHA * scale.x))
	if sub != null:
		_quad(sub, Rect2(at - half, half * 2.0), Rect2(Vector2.ZERO, sub.get_size()), pulse_colour(subface_t, single))
	_quad(tex, Rect2(at - half, half * 2.0), src, pulse_colour(cell_t, single) if pulsing else Color.WHITE)


## State 3's colour (FUN_0025be98): alpha cos(t / 100 turns) x 0.5 + 0.5, the colour 1.5 times that on a single-variant cell.
static func pulse_colour(t: float, single: bool) -> Color:
	var a := pulse(t) * 0.5 + 0.5
	var c := a * 1.5 if single else a
	return Color(c, c, c, a)


## Side `s`'s cursor on the cell at `at`, its brightness pulsing, and its label; `shared`: both cursors on one cell, each draws
## its half of the frame (the Half task, FUN_0025cb90).
func _cursor(s: int, at: Vector2, shared: bool) -> void:
	var tex: Texture2D = chrface[CURSOR_FRAMES[s]]
	if tex == null:
		return
	var c := pulse(cursor_t[s]) * CURSOR_PULSE.x + CURSOR_PULSE.y
	var colour := Color(c, c, c, minf(c, 1.0))
	var centre := at - Vector2(0, CURSOR_UP)
	var rect := Rect2(centre - CURSOR_HALF, CURSOR_HALF * 2.0)
	var src := Rect2(Vector2.ZERO, tex.get_size())
	if shared:
		rect.size.x *= 0.5
		src.size.x *= 0.5
		if s == 1:
			rect.position.x += rect.size.x
			src.position.x += src.size.x
	_quad(tex, rect, src, colour)
	var label: Texture2D = chrface[LABEL_FRAME]
	if label:
		var lc := centre + Vector2(LABEL_OFFSET.x * (1 if s == 1 else -1), LABEL_OFFSET.y)
		var row := LABEL_LGD if model and s == model.second and not model.legend.is_empty() else 0
		_quad(label, Rect2(lc - LABEL_HALF, LABEL_HALF * 2.0), Rect2(Vector2(s * 32 + 1, row * LABEL_ROW + 1), LABEL_CUT), Color(c, c, c, 1.0))


## NAME1P / NAME2P: the cursor's fighter, centred in its half of the screen, over two dark copies.
func _name(s: int) -> void:
	var id := model.fighter_id(s)              # the cell code's name: none on the RANDOM cell, its roll included
	if id < 0 or not sf.ok:
		return
	var text := Roster.name_of(id)
	var sx := name_scale(sf.measure(text, SysFont.LARGE, true, Vector2.ONE * NAME_SCALE).x)
	var x := name_x(s, sf.measure(text, SysFont.LARGE, true, Vector2(sx, NAME_SCALE)).x)
	var mirror := -1.0 if s == 1 else 1.0
	for sh in NAME_SHADOWS:     # queued after the name: drawn under it
		sf.draw(self, text, Vector2(x + sh[0].x * mirror, NAME_Y + sh[0].y), SysFont.LARGE, true, NAME_SHADOW_PALETTE,
				Color(0, 0, 0, sh[1]), Vector2(sx, NAME_SCALE), true)
	sf.draw(self, text, Vector2(x, NAME_Y), SysFont.LARGE, true, NAME_PALETTE, NAME_COLOUR, Vector2(sx, NAME_SCALE), true)


## The title's alpha byte as a colour (`#b`, FUN_0011ae08: / 255).
static func title_alpha(a: float) -> float:
	return clampf(a / 255.0, 0.0, 1.0)


## FUN_0025e5a8: the name's x scale from its width `w` at 0.75: 250 / w x 0.75 when wider than 250 px.
static func name_scale(w: float) -> float:
	return NAME_FIT / w * NAME_SCALE if w > NAME_FIT else NAME_SCALE


## FUN_0025e5a8: the left edge of a name `w` px wide, centred in side `s`'s half 8 px off the centre line.
static func name_x(s: int, w: float) -> float:
	var x := (320.0 - w) * 0.5
	return x - NAME_GAP if s == 0 else x + 320.0 + NAME_GAP


## The RANDOM help box `b` (FUN_00269388): its window, and once that has grown to its width the title, the "?" and the body;
## the confirmed box the title at its alpha (+0xa4 under blend 1) and the bigger "?", lower.
func _help(b: Dictionary, body: String) -> void:
	var win: GameWindow = b.win
	if win != null:
		win.draw(self, sf)
		if win.drawn_width() < b.w:
			return
	var rect: Rect2 = b.rect
	var top := rect.position
	var cx := rect.get_center().x
	var fit: float = b.fit
	if sf.ok:
		var title := _t(ID_RANDOM, TEXT_RANDOM)
		var tw := sf.measure(title, SysFont.MEDIUM, true, Vector2.ONE).x
		sf.draw_centred(self, title, Vector2(cx, top.y + HELP_TITLE_Y), SysFont.MEDIUM, true, HELP_TITLE_PALETTE,
				Color(HELP_TEXT, b.title_a) if b.done else HELP_TEXT, Vector2(clampf(fit / tw, 0.0, 1.0) if tw > 0.0 else 1.0, 1.0),
				b.done)
	if chrface[HELP_ICON]:
		var sn := sin(TAU * b.t)
		var c := (sn + 1.0) * 0.5 + 1.0
		var grown: bool = b.fade >= 1.0
		var scale: float = absf(sn) * HELP_ICON_PULSE.x + 1.0 if grown else b.fade
		var turn: float = sn * HELP_ICON_PULSE.y if grown else b.fade
		var half := Vector2.ONE * (HELP_DONE_HALF if b.done else HELP_ICON_HALF) * scale
		var y: float = top.y + HELP_ICON_Y + (HELP_DONE_ICON_DY if b.done else 0.0)
		draw_set_transform_matrix(_xform * Transform2D(TAU * turn, Vector2(cx, y)))
		_quad(chrface[HELP_ICON], Rect2(-half, half * 2.0), Rect2(Vector2.ZERO, chrface[HELP_ICON].get_size()),
				Color(c, c, c, b.fade))
		draw_set_transform_matrix(_xform)
	if b.done:
		return
	var lay := help_body(b, body)
	for quads in lay.lines:
		kf.draw_glyphs(self, quads, KanjiFont.DEFAULT_COLOUR, lay.scale)


## Box `i`'s +0x98: its widest - 6, the title's and the body's fit width (FUN_00268e38: 256 for a side's box, 400 for the stage
## select's).
static func help_fit(i: int) -> float:
	return (HELP_STAGE.z if i == 2 else HELP_W.y) - HELP_FIT


## The body of box `b` (FUN_00269388): "#z" scales it to the fit width over its measured width (at most 1, FUN_001385e8), then
## each line is centred on the box's x, the first 132 px below its top, 20 px apart (FUN_00190ce8): {lines: each line's quads,
## scale}; no lines without the font.
func help_body(b: Dictionary, body: String) -> Dictionary:
	if not kf.ok:
		return {lines = [], scale = Vector2.ONE}
	var rect: Rect2 = b.rect
	var bw := kf.measure(body).x
	var scale := Vector2(clampf(float(b.fit) / bw, 0.0, 1.0) if bw > 0.0 else 1.0, 1.0)
	return {lines = kf.centred_lines(body, Vector2(rect.get_center().x, rect.position.y + HELP_BODY_Y), scale),
			scale = scale}


## STGNAME's draw (FUN_0025ee50): the band, then the name from its place.
func _stage_name(n: Dictionary) -> void:
	var at: Vector2 = n.pos
	var size: Vector2 = n.size
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for i in STAGE_NAME_BAND.size():
		var v: Vector2 = STAGE_NAME_BAND[i]
		pts.append(Vector2(at.x + v.x * size.x, at.y + STAGE_NAME_BAND_DY + v.y * (size.y + STAGE_NAME_BAND_PAD)))
		cols.append(Color(STAGE_NAME_BAND_RGB, STAGE_NAME_BAND_RGB, STAGE_NAME_BAND_RGB, STAGE_NAME_ALPHA[i]))
		if i >= 2:
			idx.append_array([i - 2, i - 1, i])
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)
	if kf.ok:
		kf.draw(self, n.text, at)
