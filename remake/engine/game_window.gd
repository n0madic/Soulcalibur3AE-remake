class_name GameWindow
extends RefCounted
## The game's generic window class (B03 FUN_002c74b0, its parameter block FUN_002c72e0; docs/05 4.2), the style 3 / type 0 /
## layout 0 window the select uses: a frame task (vtable 0x4b6f80, FUN_002d7558 on the base FUN_002d0550) with two children, the
## panel WinFrP (FUN_002d17f8, vtable 0x4ba830, drawn by FUN_002d1888 -> FUN_002d7868) and the text WinTex (FUN_002d4f00, vtable
## 0x4b9938, drawn by FUN_002d4fe8 -> FUN_002d5068 -> FUN_002d5228).  Each of the three runs the base state machine (FUN_002d0698):
## 0 opens (6-frame timer), 1 runs the timer down with the open fraction 1 - t / 6, 2 ends the opening (the frame then opens the
## text), 3 stands, 5 / 6 close with the fraction t / 6, 7 is hidden (or the task dies when it was closed with kill).  The open
## fraction sizes the panel's draw rectangle by the anim kind (FUN_002d0a18).  The panel is a ring 4 px wide between two outlines
## 10 and 6 px outside the rectangle, black outside to a grey inside whose red and green pulse over 600 frames, around a fill of
## colour A at the top and B at the bottom; the four corners are concave quarter circles of radius 6 (FUN_002d7868).  The text is
## the system font's (the window's format `#W#F#Z#C#P#z#b`, colour 0xffe0e0e0), its lines 4 px apart, centred by the flags.  A text
## with a non-ASCII character (a Japanese text's glyph codes, TextBank) is the second text engine's (KanjiFont) as a whole:
## FUN_002d0508 turns it on for such a text (FUN_00190628, docs/05 4.2).
## The block's style (+0x8c, FUN_002c74b0's jump table B03 0x4d7e20) picks the panel: style 3 the ring above (WinFrP), style 1
## the gold frame (WinFrame FUN_002d2a58, vtable 0x4ba220: a gradient quad and four child tasks of three sprites each from the
## texture set 0x42ef80, the menus' description windows), style 6 the title banner (FUN_002d3f48, vtable 0x4b9f18: a gradient
## trapezoid and three tasks of three sprites, the mode select's title).  The block's text scale (+0x3c / +0x40) scales the text.
## The wide screen's x factor 0.8036 (FUN_0012cde0, the frame's +0x98 rounding) is off, as everywhere in the remake [L].
## The block's types 2 .. 4 (+0x94) are list windows: the text task's class has the content vtables 0x4b91f8 (3 items) /
## 0x4b8e58 (4), the same state machine (FUN_002d4f70) with FUN_00387870 in its states 3 / 4 (the pad's new UP / DOWN move the
## cursor, FUN_0037a2a8, and a bar timer runs down from 120) and the draw FUN_002d54a0: the header (the block's +0x64, the window
## text) as above, then each item (+0x68 ..) bottom-aligned (FUN_00388470) in a colour by its code with, on the cursor's row, the
## cursor bar FUN_002d8848.  Every line goes through the text engine's codes (FUN_002cf558 -> FUN_00190a00 / FUN_00191448).

const OPEN_FRAMES := 6.0                   # FUN_002d07a0 / FUN_002d0920: the timer (x DAT_00398f70 = 1 a frame)
const MIN_SIZE := Vector2(104, 12)         # FUN_002d0550: the smallest window; the grow starts from it (FUN_002d0a18)
const OUTER := 10.0                        # FUN_002d7868: the ring's outer outline, this far outside the rectangle
const INNER := 6.0                         # its inner outline (the fill's edge)
const CORNER := 6.0                        # the corners' radius (concave: centred on the outline's corner)
const CORNER_TURNS := [0.166, 0.083]       # the two inner points of each corner (FUN_00100ae0: sin, cos of turns)
const PULSE_FRAMES := 600.0                # the panel's +0xf0: 600 down by 1 a frame in state 3 (FUN_003873f0)
const PULSE := Vector2(0.125, 0.875)       # the grey's red and green x sin(t / 600 turns) x 0.125 + 0.875 (blue not)
const GREY := 0xe0 / 255.0                 # FUN_001905d8(0xff): 0xffe0e0e0, the ring's inner colour and the text's
const STYLE3_COLOUR := Color(0, 0, 0, 0.67249995)  # FUN_002c74b0: style 3's colours A and B when the block leaves them at -1
const TOP := 12.0                          # WinTex +0x80 (block +0x50): the first line's offset from the top
const LINE_GAP := 4.0                      # WinTex +0x84 (block +0x48): between lines
const TEXT_PAD := 24.0                     # FUN_002d5068: the vertical centring measures the text + 24
const TEXT_LEFT := 8.0                     # FUN_002cf558: a left-aligned line starts 8 px in

# The list windows (block types 2 .. 4).
const ITEM_GAP := 16.0                     # +0x128 (block +0x4c): between the items
const LIST_PAD := 28.0                     # FUN_002c74b0 cases 2 .. 4: the height's fixed part ..
const HEADER_GAP := 6.0                    # .. and a header's (when its height is above 0)
const BAR_PAD := Vector2(4, 6)             # FUN_00388588 / FUN_003886b8: the bar 4 px above its item, 6 taller than the tallest
const BAR_FRAMES := 120.0                  # +0x12c: the bar's swing (FUN_00387870: down by 1 a frame, below 0 back to 120)
const BAR_COLOUR := Color(0.5, 1, 0.5, 0.75)   # FUN_002d54a0's colour for FUN_002d8848
const BAR_INSET := 4.0                     # FUN_002d8848: the inner corners
const BAR_SWING := 0.35                    # the centre's x: (sin(t / 120 turns) x 0.35 + 0.5) of the width
const BAR_PULL := 0.765                    # the top and bottom middles' x pulled this much to the centre's
const BAR_DIM := 0.332999974               # D: the colour x this (0x3eaa7ef9, all four), its alpha x 0.875 more
const BAR_DIM_ALPHA := 0.875
const BAR_SAT := Vector2(0.65999997, 0.32999998)  # the centre's saturation (of the colour), the side middles' (of D)
const SOUND_OPEN := 0xe                    # FUN_002d0e40 / FUN_002d0e90: the panel's open and close (`panel_sound`)
const SOUND_CLOSE := 0xf
const SOUND_CURSOR := 1                    # FUN_003879e8 / FUN_00387ac0: FUN_0027c310(0, 1) when the flags +0xa8 have 2
## The item codes (+0x110 .., vtable +0x224; FUN_002d54a0's switch, the cursor's row / the others): 0 highlight + bar / grey,
## 1 the same while the vsync count has 2 / grey, 2 bar / grey, 3 and 4 dark + bar / dark, 5 highlight / grey, 6 grey, 7
## highlight + bar when active / grey, 8 dark + bar when active / dark.  2 and 4 cannot take the cursor (FUN_002d5450).
enum { CODE_ON, CODE_BLINK, CODE_BAR, CODE_DARK, CODE_DARK_OFF, CODE_LIGHT, CODE_GREY, CODE_ACTIVE, CODE_DARK_ACTIVE }

enum { ANIM_FULL, ANIM_GROW, ANIM_HEIGHT, ANIM_WIDTH, ANIM_FADE }
enum { OPENING = 0, STANDING = 3, CLOSING = 5, HIDDEN = 7 }
enum { STYLE_FRAMED = 1, STYLE_RING = 3, STYLE_TITLE = 6 }

const UNSET := Color(0, 0, 0, -1)          # a block colour left at -1: the style's
## FUN_002c74b0's colours for a block colour left at -1 (and the panels' inits FUN_002d2a58 / FUN_002d17f8 / FUN_002d3f48).
const STYLE_COLOURS := {
	STYLE_FRAMED: [Color(0, 0, 0, 0.67249995), Color(0, 0, 0.5, 0.67249995)],
	STYLE_RING: [STYLE3_COLOUR, STYLE3_COLOUR],
	STYLE_TITLE: [Color(0, 0, 0, 0.67249995), Color(0, 0, 0, 0)],
}
## The frame sprites' texture: the set 0x42ef80 (a2/0006, WeaponGlare.sprites: id = descriptor + 1), descriptor 2 (144 x 24)
## for style 1 (FUN_002d3010: FUN_001fd8f0(0x42ef80, task, 2)), 4 for style 6 (FUN_002d3fc8).
const PIECE_SPRITE := {STYLE_FRAMED: 3, STYLE_TITLE: 5}
## The UV cells the pieces' +0x48 picks (corners top left, top right, bottom left, bottom right; texels of the 144 x 24 picture):
## style 1's table B03 0x47fea0 (cells 0 .. 7: the top left corner, the top ornament, the top right corner, the bottom left
## corner, the bottom ornament, the bottom right corner, the bar, the bar turned a quarter), style 6's 0x480220 (cells 0 .. 3:
## the top flourish, the bottom curl, the bottom flourish, the bar).
const PIECE_CELLS := {
	STYLE_FRAMED: [[Vector2(0, 0), Vector2(36, 0), Vector2(0, 12), Vector2(36, 12)],
		[Vector2(76, 0), Vector2(144, 0), Vector2(76, 12), Vector2(144, 12)],
		[Vector2(38, 0), Vector2(74, 0), Vector2(38, 12), Vector2(74, 12)],
		[Vector2(0, 12), Vector2(36, 12), Vector2(0, 24), Vector2(36, 24)],
		[Vector2(76, 13), Vector2(116, 13), Vector2(76, 23), Vector2(116, 23)],
		[Vector2(38, 12), Vector2(74, 12), Vector2(38, 24), Vector2(74, 24)],
		[Vector2(117, 13), Vector2(143, 13), Vector2(117, 23), Vector2(143, 23)],
		[Vector2(117, 23), Vector2(117, 13), Vector2(143, 23), Vector2(143, 13)]],
	STYLE_TITLE: [[Vector2(0, 0), Vector2(144, 0), Vector2(0, 14), Vector2(144, 14)],
		[Vector2(0, 14), Vector2(47, 14), Vector2(0, 24), Vector2(47, 24)],
		[Vector2(48, 14), Vector2(135, 14), Vector2(48, 24), Vector2(135, 24)],
		[Vector2(136, 14), Vector2(144, 14), Vector2(136, 24), Vector2(144, 24)]],
}
const FRAMED_FILL_OUT := 11.0              # FUN_002d0cf8: the gradient quad 11 px out at either side
const TITLE_FILL := [53.0, 18.0, 2.0]      # FUN_002d4bb8: the trapezoid's top 53 px out, its bottom 18, both 2 px in vertically
const TITLE_MIN := Vector2(288, 24)        # FUN_002d4818: the pieces' layout clamps the width and height
const BAR_DEPTH := 0.9921875               # the pieces' z: the window's x this (the bars, style 6's all) ..
const CORNER_DEPTH := 0.984375             # .. or this (style 1's corners and ornaments): nearer than the fill

var rect := Rect2()                        # the base's +0x68 / +0x6c / +0x74 / +0x78 (the block's after its centring)
var anim := ANIM_GROW                      # the base's +0x90 (block +0x8d)
var style := STYLE_RING                    # the block's +0x8c
var colour_a := STYLE3_COLOUR              # the panel's +0x50 (top)
var colour_b := STYLE3_COLOUR              # the panel's +0xc0 (bottom)
var text := ""                             # WinTex +0xc4
var text_scale := Vector2.ONE              # WinTex +0xc8 / +0xcc (block +0x3c / +0x40)
var font := SysFont.SMALL                  # WinTex +0xd4 (block +0x93)
var prop := false                          # +0xd5 (block +0x92): the proportional pitch
var centre_x := false                      # +0xd6 (block +0x8f)
var centre_y := false                      # +0xd7 (block +0x90)
var dead := false                          # closed with kill and done
## The three tasks: state (+0x8c), timer (+0x2c), open fraction, visible (+0x9c).
var frame := {state = OPENING, t = 0.0, f = 0.0, visible = true}
var panel := {state = OPENING, t = 0.0, f = 0.0, visible = true}
var label := {state = OPENING, visible = true}
var pulse_t := PULSE_FRAMES                # the panel's +0xf0
var top := TOP                             # WinTex +0x80 (block +0x50)
## A list window's (block type 2 .. 4) state: its items' texts (+0xf8 ..), their codes (+0x110 ..), the cursor (+0x130), a pad
## to read (+0xac, vtable +0xcc), the cursor sound (+0xa8 & 2, block +0x54), the gap (+0x128) and the bar timer (+0x12c).
var items := PackedStringArray()
var codes := PackedInt32Array()
var cursor := 0
var active := false
var cursor_sound := false
## The panel's open and close sounds (+0xa8 & 1, block +0x84 1 or 3; the default 2 leaves them off) and the ones asked for since
## the last `take_sounds`: SOUND_OPEN by each run of the panel's open FUN_002d0e40, SOUND_CLOSE by its close FUN_002d0e90 (with
## kill FUN_002d0ee0), none for a window of the anim kind 0.  An opening asks twice in its first frame: the frame's open reaches
## the panel, then the panel's own state 0 opens it again.  [C code]
var panel_sound := false
## The panel is drawn straight into the frame's chain (the block's draw mode +0x54 = 0 -> the base's +0x88, FUN_002d0ba8's
## FUN_00120970: 0 the chain, 1 the ordering table, 2 its last slots), so before every picture of the ordering table: a picture
## farther away, drawn after it, fails the depth test wherever the panel wrote its Z, and what shows through is the cleared
## frame.  Of the arcade's windows only the Legend summary's hint has it over a picture of the table [C code + state].
var over_black := false
var _sounds := PackedInt32Array()
var item_gap := ITEM_GAP
var bar_t := BAR_FRAMES
var _kill := false
static var _silhouettes := {}              # texture -> its `_silhouette`


## A window of style `s` over `r` (FUN_002c74b0 with the block's x / y / w / h; the base clamps w >= 104, h >= 12), a colour of
## alpha < 0 (UNSET) taking the style's.  The tasks start in state 0, so a window the caller does not close opens on its first step.
func _init(r := Rect2(), colours := [UNSET, UNSET], kind := ANIM_GROW, s := STYLE_RING) -> void:
	style = s
	rect = Rect2(r.position, Vector2(maxf(r.size.x, MIN_SIZE.x), maxf(r.size.y, MIN_SIZE.y)))
	var d: Array = STYLE_COLOURS[s]
	colour_a = colours[0] if colours[0].a >= 0.0 else d[0]
	colour_b = colours[1] if colours[1].a >= 0.0 else d[1]
	anim = kind


## A window centred on `centre` and sized from its text (the block's w / h below 0 and centring 2, type 0: FUN_002cf938 the widest
## line + 16, at least 104, by FUN_002d0328 the lines' heights 4 px apart + 24), its text in the system font `f`, centred across
## (and down with `down`), in style `s` with the style's colours.
static func around_text(centre: Vector2, t: String, sf: SysFont, f: int, proportional: bool, kind := ANIM_GROW, s := STYLE_RING,
		down := false) -> GameWindow:
	var size := text_size(t, sf, f, proportional)
	return GameWindow.new(Rect2(centre - size * 0.5, size), [UNSET, UNSET], kind, s).set_text(t, f, proportional, true, down)


## FUN_002cf938 / FUN_002d0328: the size a window takes from its text at the scale `sc` (the lines' widths by the text engine's
## advance [L]).
static func text_size(t: String, sf: SysFont, f: int, proportional: bool, sc := Vector2.ONE) -> Vector2:
	var lines := t.split("\n")
	var w := 0.0
	var h := 0.0
	var k := second_engine(t)
	for l in lines:
		var m := line_size(l, sf, f, proportional, k, sc)
		w = maxf(w, m.x)
		h += m.y
	h += LINE_GAP * (lines.size() - 1)
	return Vector2(maxf(w + 16.0, MIN_SIZE.x), h + TEXT_PAD)


## FUN_002d0508's test: a text with a character above 0x7f is drawn by the second text engine.
static func second_engine(t: String) -> bool:
	for i in t.length():
		if t.unicode_at(i) > 0x7f:
			return true
	return false


## A line's size at the text scale `sc` (FUN_002d0218 measures with the block's scale): the text engine's advance over it, its
## codes read (`$Q` icons, `$z`, ..; FUN_00191328), or with `kanji` the second text engine's (KanjiFont.line_size); 0 without
## the font.
static func line_size(l: String, sf: SysFont, f: int, proportional: bool, kanji := false, sc := Vector2.ONE) -> Vector2:
	if kanji:
		var kf := KanjiFont.shared()
		return kf.line_size(l, sc, proportional) if kf.ok else Vector2.ZERO
	if sf == null or not sf.ok:
		return Vector2.ZERO
	return sf.advance(_state(f, proportional, sc, Color.WHITE), l)


## The text engine's state for a window line: the window's font, pitch, scale and a colour.
static func _state(f: int, proportional: bool, sc: Vector2, colour: Color) -> SysFont.State:
	var st := SysFont.State.new()
	st.font = f
	st.prop = proportional
	st.scale = sc
	st.shift_scale = sc.y
	st.colour = colour
	return st


## FUN_002d0328: a text's height, its lines' heights 4 px apart; a text ending in a line feed takes the last gap off again and
## an empty one is -4.
static func text_height(t: String, sf: SysFont, f: int, proportional: bool, sc := Vector2.ONE) -> float:
	var lines := t.split("\n")
	var h := 0.0
	for i in lines.size() - 1:
		h += line_size(lines[i], sf, f, proportional, false, sc).y + LINE_GAP
	return h + (line_size(lines[-1], sf, f, proportional, false, sc).y if lines[-1] != "" else -LINE_GAP)


## FUN_002c74b0's cases 2 .. 4: a list window's size from its header and items, the widest of their FUN_002cf938 widths (the
## widest line + 16, at least 104: FUN_002cfc40 / FUN_002cfd70 for a block width below 0) and the height 28 + the gaps between
## the items + their heights + the header's (+ 6 when above 0; an empty header's -4 stays).
static func list_size(header: String, texts: Array, sf: SysFont, f: int, proportional: bool, gap := ITEM_GAP,
		sc := Vector2.ONE) -> Vector2:
	var w := text_size(header, sf, f, proportional, sc).x
	var hh := text_height(header, sf, f, proportional, sc)
	var h := LIST_PAD + gap * (texts.size() - 1) + (hh + HEADER_GAP if hh > 0.0 else hh)
	for t in texts:
		w = maxf(w, text_size(t, sf, f, proportional, sc).x)
		h += text_height(t, sf, f, proportional, sc)
	return Vector2(w, h)


## The window's text in the system font `f`, the lines centred across and the block down when asked (WinTex setters +0x214 ..).
func set_text(t: String, f: int, proportional: bool, across: bool, down: bool) -> GameWindow:
	text = t
	font = f
	prop = proportional
	centre_x = across
	centre_y = down
	return self


## Makes the window a list of `texts` (block type 2 .. 4: +0x68 ..), every code `code`, the cursor on the first.
func set_list(texts: Array, code := CODE_ON) -> GameWindow:
	items = PackedStringArray(texts)
	codes = PackedInt32Array()
	codes.resize(items.size())
	codes.fill(code)
	cursor = 0
	return self


func is_list() -> bool:
	return not items.is_empty()


## FUN_002d5450: the cursor can stand on an item unless its code is 2 or 4.
func selectable(i: int) -> bool:
	return codes[i] != CODE_BAR and codes[i] != CODE_DARK_OFF


## vtable +0x24c (FUN_00388768): the cursor on `n` (0 past the last item).
func set_cursor(n: int) -> void:
	cursor = n if n < items.size() else 0


## vtable +0x224 (FUN_00388278): item `i`'s code; a cursor left on an item it cannot take moves down (FUN_003879e8).  Returns the
## system sound that move plays (-1 none).
func set_code(i: int, c: int) -> int:
	codes[i] = c
	return -1 if selectable(cursor) else _move_cursor(1)


## FUN_003879e8 (`d` 1, down) / FUN_00387ac0 (-1, up): the cursor one item on, wrapping, until an item it can take (at most
## one round); the system sound 1 when the flags ask for it, whether it found one or not.
func _move_cursor(d: int) -> int:
	var n := items.size()
	for k in n:
		if d > 0:
			cursor = 0 if cursor + 1 > n - 1 else cursor + 1
		else:
			cursor = (n if cursor == 0 else cursor) - 1
		if selectable(cursor):
			break
	return SOUND_CURSOR if cursor_sound else -1


## FUN_00387870, the list's text task in its states 3 / 4: with a pad (FUN_0037a2a8) a new UP moves the cursor up, else a new
## DOWN down; then the bar timer.  Returns the system sound (-1 none).
func _list_step(pad_new: int) -> int:
	var sound := -1
	if active:
		if pad_new & GameFlow.PAD_UP:
			sound = _move_cursor(-1)
		elif pad_new & GameFlow.PAD_DOWN:
			sound = _move_cursor(1)
	bar_t -= 1.0
	if bar_t < 0.0:
		bar_t = BAR_FRAMES
	return sound


## vtable +0x64 (FUN_00386e48): the window to `at` (its top left).
func move(at: Vector2) -> void:
	rect.position = at


## FUN_002d0328 on item `i` (vtable +0x384, FUN_003885d0).
func item_height(i: int, sf: SysFont) -> float:
	return text_height(items[i], sf, font, prop, text_scale)


## FUN_00388470: item `i`'s top, the items bottom-aligned: the bottom less the top margin plus a gap, less a gap and an item's
## height for each of the items 0 .. n - 1 - i (the game sums the first ones' heights, not i's and those below it).
func item_y(i: int, sf: SysFont) -> float:
	var y := rect.end.y - top + item_gap
	for j in items.size() - i:
		y -= item_gap + item_height(j, sf)
	return y


## The cursor bar's rectangle on item `i` (FUN_00388548 / FUN_00388588 / FUN_00388610 / FUN_003886b8): the item's x and top less
## 4, the widest item's width (each the window's), the tallest item's height + 6.
func bar_rect(i: int, sf: SysFont) -> Rect2:
	var h := 0.0
	for j in items.size():
		h = maxf(h, item_height(j, sf))
	return Rect2(rect.position.x, item_y(i, sf) - BAR_PAD.x, rect.size.x, h + BAR_PAD.y)


## FUN_002d54a0's colour and bar for item `i` at the vsync count `tick`: {colour, bar}.
func item_look(i: int, tick: int) -> Dictionary:
	var on := i == cursor
	var grey := SysFont.TEXT_GREY
	var dark := SysFont.TEXT_DARK
	var hl := SysFont.highlight(tick)
	match codes[i]:
		CODE_ON:
			return {colour = hl, bar = true} if on else {colour = grey, bar = false}
		CODE_BLINK:
			return {colour = hl, bar = true} if on and tick & 2 else {colour = grey, bar = false}
		CODE_BAR:
			return {colour = grey, bar = on}
		CODE_DARK, CODE_DARK_OFF:
			return {colour = dark, bar = on}
		CODE_LIGHT:
			return {colour = hl if on else grey, bar = false}
		CODE_ACTIVE:
			return {colour = hl, bar = true} if on and active else {colour = grey, bar = false}
		CODE_DARK_ACTIVE:
			return {colour = dark, bar = on and active}
	return {colour = grey, bar = false}


## FUN_002d8848: the cursor bar over `r` at the bar timer `t` in `colour`, as {fan, ring} of [points, colours] (the game's
## colours: `ResultsScreen.gs` makes them the GS's when drawn).  The fan of 10: a centre swinging across the middle ((sin(t mod 120 / 120
## turns) x 0.35 + 0.5) of the width, half the height down), the inner corners 4 px in and the edges' middles between them
## (the top and bottom ones' x pulled 0.765 of the way to the centre's), round from the top left and back to it; the centre in
## the colour at 0.66 of its saturation, the corners D (the colour x 0.333, its alpha x 0.875 more), the top and bottom middles
## the colour, the side ones D at 0.33 of its saturation [L: the HSV round trip FUN_0011b260 / FUN_0011aed0].  The ring, a strip
## of 10 from the inner corners (D) to the rectangle's (D at alpha 0).  The flags' wide-screen squeeze (0x80 / 0x40,
## FUN_0012cde0) is off.
static func cursor_bar(r: Rect2, t: float, colour := BAR_COLOUR) -> Dictionary:
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	var c := Vector2(x + w * (sin(TAU * fmod(t, BAR_FRAMES) / BAR_FRAMES) * BAR_SWING + 0.5), y + h * 0.5)
	var inner := [Vector2(x + BAR_INSET, y + BAR_INSET), Vector2(x + w - BAR_INSET, y + BAR_INSET),
		Vector2(x + w - BAR_INSET, y + h - BAR_INSET), Vector2(x + BAR_INSET, y + h - BAR_INSET)]
	var outer := [Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)]
	var dim := colour * BAR_DIM
	dim.a *= BAR_DIM_ALPHA
	var out := Color(colour.r, colour.g, colour.b, 0.0) * BAR_DIM
	out.a = 0.0
	var mid_c := Color.from_hsv(colour.h, colour.s * BAR_SAT.x, colour.v, colour.a)
	var side_c := Color.from_hsv(dim.h, dim.s * BAR_SAT.y, dim.v, dim.a)
	var fan := PackedVector2Array([c])
	var fan_c := PackedColorArray([mid_c])
	for k in 4:
		var a: Vector2 = inner[k]
		var b: Vector2 = inner[(k + 1) % 4]
		var m := (a + b) * 0.5
		if k % 2 == 0:                         # the top and bottom edges
			m.x = c.x * BAR_PULL + m.x * (1.0 - BAR_PULL)
		fan.append_array([a, m])
		fan_c.append_array([dim, colour if k % 2 == 0 else side_c])
	fan.append(inner[0])
	fan_c.append(dim)
	var ring := PackedVector2Array()
	var ring_c := PackedColorArray()
	for k in 5:
		ring.append_array([inner[k % 4], outer[k % 4]])
		ring_c.append_array([dim, out])
	return {fan = [fan, fan_c], ring = [ring, ring_c]}


## vtable +0x2c (FUN_00389220): the frame and the panel open, the text waits for the frame.
func open() -> void:
	frame.state = OPENING
	_open_panel()
	label.state = CLOSING


## The panel's vtable +0x2c (FUN_002d0e40): its state 0 and the opening's sound.
func _open_panel() -> void:
	panel.state = OPENING
	_panel_sound(SOUND_OPEN)


func _panel_sound(n: int) -> void:
	if panel_sound and anim != ANIM_FULL:
		_sounds.append(n)


## The open and close sounds (sub-bank 0's entries) asked for since the last call.
func take_sounds() -> PackedInt32Array:
	var out := _sounds
	_sounds = PackedInt32Array()
	return out


## vtable +0x34 (FUN_00389310): all three close.
func close() -> void:
	frame.state = CLOSING
	panel.state = CLOSING
	_panel_sound(SOUND_CLOSE)
	label.state = CLOSING


## vtable +0x3c (FUN_00389380): close, and the tasks die at the end instead of hiding.
func close_kill() -> void:
	close()
	_kill = true


## Closed with kill (the tasks die at the end of the closing).
func killed() -> bool:
	return _kill


## The frame's state (vtable +0x144, the base's +0x8c).
func state() -> int:
	return frame.state


## The frame's drawn width (vtable +0x184: +0xdc).
func drawn_width() -> float:
	return draw_rect_of(rect, anim, frame.f).size.x


## One game frame: the frame task, then its children, the panel and the text (the scheduler runs a parent before its children),
## a list's text task reading the pad's new bits `pad_new`.  Returns the system sound a list's cursor plays (-1 none).
func step(pad_new := 0) -> int:
	if dead:
		return -1
	_base(frame, true)
	_base(panel, false)
	var sound := -1
	match int(label.state):                    # WinTex's update FUN_002d4f70
		0, 1, 2:
			label.state = STANDING
		3, 4:                                  # vtable +0x2ac: a list's FUN_00387870 (the text's FUN_00387770 does nothing)
			if is_list():
				sound = _list_step(pad_new)
		5, 6:
			label.state = HIDDEN
	return sound


func _base(o: Dictionary, is_frame: bool) -> void:
	match int(o.state):
		0:                                     # FUN_002d07a0: its own open, then the timer
			if is_frame:
				open()
			else:
				_open_panel()
			o.t = OPEN_FRAMES
			o.state = 1
			_show(o, is_frame, true)
			o.f = 0.0
		1:                                     # FUN_002d0828
			o.t -= 1.0
			if o.t <= 0.0:
				o.t = 0.0
				o.state = 2
			o.f = 1.0 - o.t / OPEN_FRAMES
		2:                                     # FUN_002d7598 (the frame opens the text) / FUN_002d08a8
			o.state = STANDING
			o.f = 1.0
			if is_frame:
				label.state = 0
		3:                                     # FUN_002d08e8 / the panel's FUN_003873f0
			o.f = 1.0
			if not is_frame:
				pulse_t -= 1.0
				if pulse_t < 0.0:
					pulse_t = PULSE_FRAMES
		5:                                     # FUN_002d0920
			o.t = OPEN_FRAMES
			o.state = 6
			o.f = 1.0
		6:                                     # FUN_002d0968
			o.t -= 1.0
			if o.t <= 0.0:
				o.t = 0.0
				if _kill:
					if is_frame:
						dead = true
				else:
					o.state = HIDDEN
					_show(o, is_frame, false)
			o.f = o.t / OPEN_FRAMES


## vtable +0xdc: the frame's (FUN_0038a590) reaches its children.
func _show(o: Dictionary, is_frame: bool, on: bool) -> void:
	o.visible = on
	if is_frame:
		panel.visible = on
		label.visible = on


## FUN_002d0a18: the draw rectangle at the open fraction `f` by the anim kind (kind 4 fades instead: `draw_alpha`).
static func draw_rect_of(r: Rect2, kind: int, f: float) -> Rect2:
	var sz := r.size
	match kind:
		ANIM_GROW:
			sz = MIN_SIZE + (r.size - MIN_SIZE) * f
		ANIM_HEIGHT:
			sz.y = MIN_SIZE.y + (r.size.y - MIN_SIZE.y) * f
		ANIM_WIDTH:
			sz.x = MIN_SIZE.x + (r.size.x - MIN_SIZE.x) * f
	var at := r.position
	if kind == ANIM_GROW:
		at += (r.size - sz) * 0.5
	return Rect2(at, sz)


static func draw_alpha(kind: int, f: float) -> float:
	return f if kind == ANIM_FADE else 1.0


## The panel draws in the states 0 .. 6 while visible (FUN_002d0ba8 -> +0x2fc).
func panel_shown() -> bool:
	return not dead and panel.visible and int(panel.state) <= 6


## The text task draws in the states 3 / 4 (FUN_002d4fe8): the text, a list's items.
func content_shown() -> bool:
	return not dead and label.visible and (label.state == 3 or label.state == 4)


func text_shown() -> bool:
	return content_shown() and text != ""


## FUN_002d7868's two primitives for the rectangle `r` at alpha `a`: the fill, a fan of 18 vertices (the centre, the inner
## outline's 16 points from the top left clockwise, the first again) coloured A at the top, B at the bottom and their mean at
## the centre; the ring, a strip of 34 vertices (outer / inner pairs round the outline, the first pair again), black outside and
## the pulsing grey inside.  Both as {points, colours, indices} (triangles).
static func panel_geometry(r: Rect2, a: float, ca: Color, cb: Color, pulse: float) -> Dictionary:
	var outline := _outline(r)
	var fill_pts := PackedVector2Array([r.get_center()])
	var fill_col := PackedColorArray([Color((ca.r + cb.r) * 0.5, (ca.g + cb.g) * 0.5, (ca.b + cb.b) * 0.5, (ca.a + cb.a) * a * 0.5)])
	for i in 16:
		fill_pts.append(outline[i * 2 + 1])
		var c: Color = ca if i < 8 else cb
		fill_col.append(Color(c.r, c.g, c.b, c.a * a))
	fill_pts.append(outline[1])
	fill_col.append(Color(ca.r, ca.g, ca.b, ca.a * a))
	var fill_idx := PackedInt32Array()
	for i in range(2, fill_pts.size()):
		fill_idx.append_array([0, i - 1, i])
	var k := sin(TAU * fmod(pulse, PULSE_FRAMES) / PULSE_FRAMES) * PULSE.x + PULSE.y
	var bright := Color(GREY * k, GREY * k, GREY, a)
	var dark := Color(0, 0, 0, a)
	var ring_pts := PackedVector2Array(outline)
	ring_pts.append_array([outline[0], outline[1]])
	var ring_col := PackedColorArray()
	for i in ring_pts.size():
		ring_col.append(dark if i % 2 == 0 else bright)
	var ring_idx := PackedInt32Array()
	for i in range(2, ring_pts.size()):
		ring_idx.append_array([i - 2, i - 1, i])
	return {fill = [fill_pts, fill_col, fill_idx], ring = [ring_pts, ring_col, ring_idx]}


## The 32 outline points of FUN_002d7868 (even: the outer outline, odd: the inner), from the top left corner's left end round
## clockwise: each corner a concave quarter circle about the outline's own corner, sampled at 0, 0.166, 0.083 and 0.25 turns.
static func _outline(r: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var sc := []
	for t in CORNER_TURNS:
		sc.append(Vector2(cos(TAU * t), sin(TAU * t)) * CORNER)
	# the corners: (corner point, x direction into the window, y direction into the window)
	for c in [[Vector2(r.position.x, r.position.y), 1, 1], [Vector2(r.end.x, r.position.y), -1, 1],
			[Vector2(r.end.x, r.end.y), -1, -1], [Vector2(r.position.x, r.end.y), 1, -1]]:
		var d := Vector2(c[1], c[2])
		var arc := [Vector2(0, CORNER), sc[0], sc[1], Vector2(CORNER, 0)]
		if c[1] != c[2]:                       # the right top and left bottom corners run the arc the other way
			arc.reverse()
		for p in arc:
			for off in [OUTER, INNER]:
				var o: Vector2 = c[0] - d * off
				pts.append(o + Vector2(p.x * d.x, p.y * d.y))
	return pts


## FUN_002d0cf8: style 1's fill, a strip of four vertices from 11 px left of the rectangle to 11 px right of it, colour A at the
## top and B at the bottom (their alphas x the draw alpha `a`), as [points, colours].
static func framed_fill(r: Rect2, a: float, ca: Color, cb: Color) -> Array:
	var x0 := r.position.x - FRAMED_FILL_OUT
	var x1 := r.end.x + FRAMED_FILL_OUT
	var ta := Color(ca.r, ca.g, ca.b, ca.a * a)
	var tb := Color(cb.r, cb.g, cb.b, cb.a * a)
	return [PackedVector2Array([Vector2(x0, r.position.y), Vector2(x0, r.end.y), Vector2(x1, r.position.y), Vector2(x1, r.end.y)]),
		PackedColorArray([ta, tb, ta, tb])]


## FUN_002d4bb8: style 6's fill, a strip of six vertices, a trapezoid 53 px out at the top and 18 at the bottom, both edges 2 px
## in, colour B at the ends and A down the middle (alphas x `a`), as [points, colours].
static func title_fill(r: Rect2, a: float, ca: Color, cb: Color) -> Array:
	var top := r.position.y + TITLE_FILL[2]
	var bottom := r.end.y - TITLE_FILL[2]
	var mid := r.position.x + r.size.x * 0.5
	var ta := Color(ca.r, ca.g, ca.b, ca.a * a)
	var tb := Color(cb.r, cb.g, cb.b, cb.a * a)
	return [PackedVector2Array([Vector2(r.position.x - TITLE_FILL[0], top), Vector2(r.position.x - TITLE_FILL[1], bottom),
			Vector2(mid, top), Vector2(mid, bottom), Vector2(r.end.x + TITLE_FILL[0], top), Vector2(r.end.x + TITLE_FILL[1], bottom)]),
		PackedColorArray([tb, tb, ta, ta, tb, tb])]


## Style 1's twelve sprites for the draw rectangle `r` (WinFrame's four child tasks of three: FUN_002d3010's records, laid out
## from the frame's draw rectangle each frame), in their draw order (the corners' tasks nearer, CORNER_DEPTH): each {cell,
## centre, half (the record's half size: the quad spans centre - half .. centre + half + 1), turn (turns)}.
static func framed_pieces(r: Rect2) -> Array:
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	var a := (w - 104.0) * 0.25
	var b := (w - 76.0) * 0.25
	var out := []
	for p in [[6, Vector2(x + w - w * 0.25, y + h), Vector2(w * 0.25, 5)],      # the bottom right bar
			[7, Vector2(x - 11, y + h * 0.5), Vector2(5, h * 0.5)],                    # the left bar
			[7, Vector2(x + w + 11, y + h * 0.5), Vector2(5, h * 0.5), 0.5],           # the right bar, turned half a turn
			[6, Vector2(x + 18 + a, y), Vector2(a + 6, 5)],                            # the top bars
			[6, Vector2(x + w - 18 - a, y), Vector2(a + 6, 5)],
			[6, Vector2(x + 18 + b, y + h), Vector2(b + 8, 5)],                        # the bottom left bar
			[3, Vector2(x, y + h), Vector2(18, 6)],                                    # the bottom corners and ornament
			[4, Vector2(x + w * 0.5, y + h), Vector2(20, 5)],
			[5, Vector2(x + w, y + h), Vector2(18, 6)],
			[0, Vector2(x, y), Vector2(18, 6)],                                        # the top corners and ornament
			[1, Vector2(x + w * 0.5, y - 2), Vector2(34, 6)],
			[2, Vector2(x + w, y), Vector2(18, 6)]]:
		out.append({cell = p[0], centre = p[1], half = p[2], turn = p[3] if p.size() > 3 else 0.0, mirror = false})
	return out


## Style 6's nine sprites (FUN_002d4818: the width and height clamped to 288 x 24; three tasks of three, the left one's U
## mirrored, +0x4d), in their draw order [L]: each {cell, centre, half, turn, mirror}.
static func title_pieces(r: Rect2) -> Array:
	var w := maxf(r.size.x, TITLE_MIN.x)
	var h := maxf(r.size.y, TITLE_MIN.y)
	var x := r.position.x
	var y := r.position.y
	var hw := w * 0.5
	var cx := x + hw
	var f := (hw - 64.0) * 0.5
	var out := []
	for p in [[3, Vector2(cx, y + 4), Vector2(hw - 79, 5), false],                  # the bars (+0xf8)
			[3, Vector2(cx - f, y + h + 2), Vector2(f, 5), false],
			[3, Vector2(cx + f, y + h + 2), Vector2(f, 5), false],
			[0, Vector2(x + 32, y + 1), Vector2(72, 7), true],                      # the left flourishes (+0xf4)
			[1, Vector2(cx - 22, y + h), Vector2(23, 5), true],
			[2, Vector2(x + 44, y + h - 2), Vector2(44, 5), true],
			[0, Vector2(cx + hw - 32, y + 1), Vector2(72, 7), false],               # the right ones (+0xf0)
			[1, Vector2(cx + 22, y + h), Vector2(23, 5), false],
			[2, Vector2(cx + hw - 44, y + h - 2), Vector2(44, 5), false]]:
		out.append({cell = p[0], centre = p[1], half = p[2], turn = 0.0, mirror = p[3]})
	return out


## A strip's triangles (v0 v1 v2, v1 v2 v3, ..).
static func _strip_indices(n: int) -> PackedInt32Array:
	var idx := PackedInt32Array()
	for i in range(2, n):
		idx.append_array([i - 2, i - 1, i])
	return idx


## The pieces of the framed styles on `ci` in colour (1, 1, 1, a): each a quad of its cell's UVs, the record's half size about
## its centre turned by its turn, the U order swapped when mirrored.  `black`: their silhouettes instead (`over_black`).
static func draw_pieces(ci: CanvasItem, s: int, pieces: Array, a: float, black := false) -> void:
	var t: Texture2D = WeaponGlare.sprites().get(PIECE_SPRITE[s])
	if t == null:
		return
	if black:
		t = _silhouette(t)
	var cells: Array = PIECE_CELLS[s]
	var k := Vector2.ONE / t.get_size()
	var col := Color(1, 1, 1, a)
	for p in pieces:
		var q := BoutHud.sprite_rect(p.centre, p.half, BoutHud.CENTRED)
		var v := PackedVector2Array([q.position, Vector2(q.end.x, q.position.y), Vector2(q.position.x, q.end.y), q.end])
		if p.turn != 0.0:
			var m := Transform2D(TAU * float(p.turn), Vector2.ZERO)
			for i in 4:
				v[i] = p.centre + m * (v[i] - p.centre)
		var uv: Array = cells[p.cell]
		if p.mirror:
			uv = [uv[1], uv[0], uv[3], uv[2]]
		var uvs := PackedVector2Array()
		for u in uv:
			uvs.append(u * k)
		var cols := PackedColorArray([col, col, col])
		ci.draw_polygon(PackedVector2Array([v[0], v[1], v[2]]), cols, PackedVector2Array([uvs[0], uvs[1], uvs[2]]), t)
		ci.draw_polygon(PackedVector2Array([v[1], v[3], v[2]]), cols, PackedVector2Array([uvs[1], uvs[3], uvs[2]]), t)


## `t`'s silhouette, made once: black, opaque wherever a texel is not wholly transparent (such a texel writes its Z).
static func _silhouette(t: Texture2D) -> Texture2D:
	if not _silhouettes.has(t):
		_silhouettes[t] = ImageTexture.create_from_image(silhouette_of(t.get_image()))
	return _silhouettes[t]


static func silhouette_of(src: Image) -> Image:
	if src.is_compressed():
		src.decompress()
	var out := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	for y in src.get_height():
		for x in src.get_width():
			out.set_pixel(x, y, Color(0, 0, 0, 1.0 if src.get_pixel(x, y).a > 0.0 else 0.0))
	return out


## The panel by the style, then the text and a list's items, on `ci` (the caller's 640 x 448 transform in force) at the vsync
## count `tick` (the items' highlight and blink).
func draw(ci: CanvasItem, sf: SysFont, tick := 0) -> void:
	if panel_shown():
		var r := draw_rect_of(rect, anim, panel.f)
		var a := draw_alpha(anim, panel.f)
		var rid := ci.get_canvas_item()
		match style:
			STYLE_FRAMED, STYLE_TITLE:
				var g := framed_fill(r, a, colour_a, colour_b) if style == STYLE_FRAMED else title_fill(r, a, colour_a, colour_b)
				var idx := _strip_indices(g[0].size())
				var pieces := framed_pieces(r) if style == STYLE_FRAMED else title_pieces(r)
				if over_black:
					RenderingServer.canvas_item_add_triangle_array(rid, idx, g[0], PackedColorArray([Color.BLACK]))
					draw_pieces(ci, style, pieces, 1.0, true)
				RenderingServer.canvas_item_add_triangle_array(rid, idx, g[0], g[1])
				draw_pieces(ci, style, pieces, a)
			_:
				var g := panel_geometry(r, a, colour_a, colour_b, pulse_t)
				for part in [g.fill, g.ring]:
					RenderingServer.canvas_item_add_triangle_array(rid, part[2], part[0], part[1])
	if text_shown():
		var k := second_engine(text)
		var c := Color(GREY, GREY, GREY)
		for l in text_lines(sf):
			if k:
				var kf := KanjiFont.shared()
				if not kf.ok:
					continue
				if centre_x:
					kf.draw_glyphs(ci, kf.centred(l[0], l[1] + Vector2(0, l[2] * 0.5), text_scale, prop).quads, c)
				else:
					kf.draw(ci, l[0], l[1], c, text_scale, prop)
			elif sf != null and sf.ok:
				draw_line(ci, sf, l[0], l[1], c)
	if content_shown() and is_list() and sf != null and sf.ok:
		_draw_items(ci, sf, tick)


## FUN_002cf558's line: `l` through the text engine (its codes read) from `pen`, left-aligned (FUN_00190a00) or, for a centred
## window, centred across on the pen (FUN_00191448), in `colour`.
func draw_line(ci: CanvasItem, sf: SysFont, l: String, pen: Vector2, colour: Color) -> void:
	var st := _state(font, prop, text_scale, colour)
	st.pen = pen
	if centre_x:
		st.pen.x -= sf.advance(st, l).x * 0.5
	for r in sf.run(st, l, [], true):
		sf.draw_run(ci, r, r.modulate)


## FUN_002d54a0's items: each item's bar on the cursor's row, then its lines from its top, each its height + 4 below the last,
## 8 px in or centred across the window.
func _draw_items(ci: CanvasItem, sf: SysFont, tick: int) -> void:
	for i in items.size():
		if items[i] == "":
			continue
		var look := item_look(i, tick)
		if look.bar:
			_draw_bar(ci, cursor_bar(bar_rect(i, sf), bar_t))
		var y := item_y(i, sf)
		var x := rect.position.x + (rect.size.x * 0.5 if centre_x else TEXT_LEFT)
		for l in items[i].split("\n"):
			draw_line(ci, sf, l, Vector2(x, y), look.colour)
			y += line_size(l, sf, font, prop, false, text_scale).y + LINE_GAP


## The bar's fan and ring in the GS's colours (ResultsScreen.gs).
static func _draw_bar(ci: CanvasItem, g: Dictionary) -> void:
	var rid := ci.get_canvas_item()
	for part in [[g.fan, true], [g.ring, false]]:
		var pts: PackedVector2Array = part[0][0]
		var cols: PackedColorArray = part[0][1]
		for k in range(2, pts.size()):
			var tri := [0, k - 1, k] if part[1] else [k - 2, k - 1, k]
			var tp := PackedVector2Array()
			var tc := PackedColorArray()
			for v in tri:
				tp.append(pts[v])
				tc.append(ResultsScreen.gs(cols[v]))
			RenderingServer.canvas_item_add_triangle_array(rid, PackedInt32Array([0, 1, 2]), tp, tc)


## FUN_002d5068: each line's [text, its pen (the centre x and the top, or the left top), its height]: the first at 12 px from
## the window's top, or for a vertically centred text at 12 + (h - (text height + 24)) / 2, the text height FUN_002d0328's (the
## lines' heights and 4 px between them), the next one its height + 4 lower.
func text_lines(sf: SysFont) -> Array:
	var lines := text.split("\n")
	var heights := []
	var total := -LINE_GAP
	var k := second_engine(text)
	for l in lines:
		var h := line_size(l, sf, font, prop, k, text_scale).y
		heights.append(h)
		total += h + LINE_GAP
	var y := rect.position.y + top
	if centre_y:
		y += (rect.size.y - (total + TEXT_PAD)) * 0.5
	var x := rect.position.x + (rect.size.x * 0.5 if centre_x else TEXT_LEFT)
	var out := []
	for i in lines.size():
		out.append([lines[i], Vector2(x, y), heights[i]])
		y += heights[i] + LINE_GAP
	return out
