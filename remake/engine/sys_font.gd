class_name SysFont
extends RefCounted
## The game's system fonts (docs/05 4.1; tools/sys_font.py writes `select/sys_font.glb`): the executable's glyph sheet in its
## sixteen palettes (the colour code `$c<n>`) and six fonts, 0 small (`$s`), 1 medium (`$m`), 2 large (`$l`), 3 kana, 4 / 5 the
## namco logo.  `quads` / `measure` port the text engine's glyph loop for one run of text (FUN_0011e120 / FUN_0011e700): each
## character is a quad of its cell size + 1 times the scale, its top left at the pen; the pen moves by the cell width (`$P0`,
## fixed pitch) or by the character's width byte (`$P1`, proportional; the quad is shifted left by its offset byte), times the
## scale.  A space only moves the pen, a line feed puts it back to the line's start one cell height lower.  A glyph's colour is
## the palette's texel times `colour` (the GS's modulate with RGBAQ = colour x 128, FUN_0011deb8), its alpha the texel's, times
## colour.a only under `#b` (`use_alpha`; without it FUN_0011deb8 forces 0x80).  A font change resets the scale to 1 (the codes'
## LAB_0011cf08), so the callers pass theirs.  `#M` (FUN_0011cb58 case 0x4d) sets the extra letter spacing (the pass' word +0x10,
## 0 at the start of every pass, `spacing`, in pixels): the glyph loop adds it to the pen after every character, the measure too and takes it off once at the
## end (FUN_0011e970); the battle timer passes -5 (docs/05 4.4).
## A font with the accent flag (+0x19: the large font) draws a byte 0xc0 .. 0xff as its accent glyph (tools/sys_font.py) and, on
## the same rectangle, its base letter (FUN_0011e120, PTR_PTR_003921c8; `set_tables`).  Some letters' quads are shifted (the
## table DAT_003933e0, which FUN_0011be38 fills at boot from two strings; `shift_of`): in the large font `, g p q y` and the
## cedillas lie lower, by 10 pixels x the y scale, and the accents of the capitals higher in every font with a shift.  No arcade
## text holds a byte 0xc0 .. 0xff (the English bank, the name entries' characters, the default Legend names); of the fighters'
## names only the console story's class 45 (DOPPELGÄNGER) does.

const PATH := "res://assets/sys_font.glb"
const SMALL := 0                           # `$s` / `$t`
const MEDIUM := 1                          # `$m`
const LARGE := 2                           # `$l`
const LINE_FEED := 10
const SPACE := 0x20
const NO_CODE := 0x3f                      # a character beyond Latin-1 (the game's strings are bytes)

## `$I<n>/` (FUN_0011cb58 case 0x49 -> FUN_0011b898): the colour words of the table B03 0x392140, 24 of them (`word_colour`).
const INDEX_COLOURS := [0xffffffff, 0xffffb646, 0xff6060ff, 0xffff9bd4, 0xff80ff80, 0xffffff20, 0xff20ffff, 0xfffff8f8,
	0xffffe7ce, 0xffc3ff39, 0xff90c1ff, 0xffc6b0ff, 0xff787878, 0xffc0c0c0, 0xffbbd9ff, 0xff54a0ff, 0xffff0808, 0xff0808ff,
	0xff088208, 0xff08ffff, 0xffffc103, 0xffc3ff39, 0xffff08ff, 0xff000000]

const PROFILE_IDS := 0x80                 # the fighter ids with a profile entry (DAT_0042ae90)

static var _shared: SysFont

var ok := false
var _pages: Array = []                     # one PNG (base64) a palette
var _tex := {}                             # palette -> ImageTexture
var _fonts: Array = []                     # {cell: Vector2, shift: float, rects: PackedInt32Array 256 x 4, widths: PackedInt32Array 256 x 2}
var names: Array = []                      # PROFILE_IDS hand-kerned names of the fighter ids (tools/sys_font.py `names`), "" none


## The fonts of sys_font.glb, loaded once.
static func shared() -> SysFont:
	if _shared == null:
		_shared = SysFont.new()
		_shared._load()
	return _shared


func _load() -> void:
	if not ResourceLoader.exists(PATH):
		push_warning("sys_font: no %s (its source is SC3AC10.BIN: make extract, make assets, make import); the game's texts are off" % PATH)
		return
	var n := (load(PATH) as PackedScene).instantiate()
	var font := {}
	for c in [n] + n.find_children("*", "", true, false):
		var e = c.get_meta("extras") if c.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_font"):
			font = e.sc3_font
			break
	n.free()
	set_data(font.get("pages", []), font.get("fonts", []))
	names = font.get("names", [])
	set_tables(str(font.get("accents", "")).hex_decode(), str(font.get("kern", "")).hex_decode())
	set_shifts(str(font.get("raised", "")).hex_decode(), str(font.get("lowered", "")).hex_decode())


## The extras' pages and fonts (tests pass their own).
func set_data(pages: Array, fonts: Array) -> void:
	_pages = pages
	_tex.clear()
	_fonts.clear()
	for f in fonts:
		_fonts.append({cell = Vector2(f.cell[0], f.cell[1]), shift = float(f.get("shift", 0.0)), rects = PackedInt32Array(f.rects), widths = PackedInt32Array(f.widths)})
	ok = _fonts.size() > LARGE


## Palette `p`'s page of the sheet.
func page(p: int) -> Texture2D:
	if not _tex.has(p):
		var img := Image.new()
		var b = _pages[p] if p < _pages.size() else null
		_tex[p] = ImageTexture.create_from_image(img) if b is String and img.load_png_from_buffer(Marshalls.base64_to_raw(b)) == OK else null
	return _tex[p]


static func _code(text: String, i: int) -> int:
	var c := text.unicode_at(i)
	return c if c < 256 else NO_CODE


func _advance(f: Dictionary, c: int, prop: bool) -> float:
	return float(f.widths[c * 2 + 1]) if prop else f.cell.x


## The size of `text` (FUN_0011fa78 / FUN_0011e700 / FUN_0011e970): the widest line's pen advance (each character's plus the
## letter spacing, the spacing taken off once at the end) and the lines times the cell height.
func measure(text: String, font: int, prop: bool, scale: Vector2, spacing := 0.0) -> Vector2:
	var f: Dictionary = _fonts[font]
	var w := 0.0
	var best := 0.0
	var lines := 1
	var spaced := false
	for i in text.length():
		var c := _code(text, i)
		if c == LINE_FEED:
			best = maxf(best, w)
			w = 0.0
			lines += 1
		else:
			w += _advance(f, c, prop) * scale.x
			if spacing != 0.0:
				w += spacing
				spaced = true
	return Vector2(maxf(best, w) - (spacing if spaced else 0.0), lines * f.cell.y * scale.y)


## The glyph quads of `text` from the pen `at` (FUN_0011e120): [destination, source texels] pairs.
func quads(text: String, at: Vector2, font: int, prop: bool, scale: Vector2, spacing := 0.0) -> Array:
	var f: Dictionary = _fonts[font]
	var rects: PackedInt32Array = f.rects
	var widths: PackedInt32Array = f.widths
	var cell: Vector2 = f.cell
	var size := (cell + Vector2.ONE) * scale
	var out := []
	var pen := at
	for i in text.length():
		var c := _code(text, i)
		if c == LINE_FEED:
			pen = Vector2(at.x, pen.y + cell.y * scale.y)
			continue
		if c != SPACE:
			var x := pen.x - (widths[c * 2] * scale.x if prop else 0.0)
			var k := c * 4
			out.append([Rect2(Vector2(x, pen.y + shift_of(font, c, scale.y)), size), Rect2(rects[k], rects[k + 1], rects[k + 2] - rects[k], rects[k + 3] - rects[k + 1])])
			var base := accent_base(c) if font == ACCENT_FONT else 0
			if base != 0:
				out.append([Rect2(Vector2(x, pen.y), size), glyph_rect(font, base)])
		pen.x += _advance(f, c, prop) * scale.x + spacing
	return out


## How far below its line `font` draws the byte `c` (FUN_0011e120: the state's +0x60 = the font record's +8 x the y scale `sy`
## x 16, cut to the GS's sixteenths): lower the `_lowered` letters in the accent font alone, higher (below 0) the `_raised`.
func shift_of(font: int, c: int, sy: float) -> float:
	if not (_lowered.has(c) and font == ACCENT_FONT) and not _raised.has(c):
		return 0.0
	var amount := int(_fonts[font].shift * sy * 16.0) / 16.0
	return -amount if _raised.has(c) else amount


## The base letter of the byte `c`, 0 for none or a byte below 0xc0.
static func accent_base(c: int) -> int:
	if c < ACCENT_FIRST or c > 0xff:
		return 0
	if _accents.is_empty():
		shared()
	return 0 if _accents.is_empty() else _accents[c - ACCENT_FIRST]


## FUN_001f0770: the letter an accented 0xc0 .. 0xdf kerns as (its base letter when 'A' .. 'U'), else `c`.
static func kern_letter(c: int) -> int:
	if c < ACCENT_FIRST or c > ACCENT_KERN_LAST:
		return c
	var b := accent_base(c)
	b = b - 0x100 if b >= 0x80 else b              # a signed char
	return b if b - 0x41 >= 0 and b - 0x41 <= 0x14 else c


## The texels of `c` in `font`'s sheet (its UV table, DAT_00392fc8[font] [B03]); nothing before the sheet loaded.
func glyph_rect(font: int, c: int) -> Rect2:
	if font >= _fonts.size():
		return Rect2()
	var rects: PackedInt32Array = _fonts[font].rects
	var k := clampi(c, 0, 255) * 4
	return Rect2(rects[k], rects[k + 1], rects[k + 2] - rects[k], rects[k + 3] - rects[k + 1])


## Draws `text` with its top left at `at` (FUN_0011eda8) on `ci`.
func draw(ci: CanvasItem, text: String, at: Vector2, font: int, prop: bool, palette: int, colour: Color, scale: Vector2,
		use_alpha := false, spacing := 0.0) -> void:
	var tex := page(palette)
	if tex == null:
		return
	var m := Color(colour.r, colour.g, colour.b, colour.a if use_alpha else 1.0)
	for q in quads(text, at, font, prop, scale, spacing):
		ci.draw_texture_rect_region(tex, q[0], q[1], m)


## Draws `text` centred on `centre` (FUN_0011f6c8).
func draw_centred(ci: CanvasItem, text: String, centre: Vector2, font: int, prop: bool, palette: int, colour: Color,
		scale: Vector2, use_alpha := false) -> void:
	draw(ci, text, centre - measure(text, font, prop, scale) * 0.5, font, prop, palette, colour, scale, use_alpha)


# ---------------------------------------------------------------- the text engine's codes

## GS ALPHA by the state's blend byte (`$b` / `#b`, DAT_00392f40 [B03 0x392f40]): 0x44 (Cs - Cd) As + Cd, 0x48 Cs As + Cd,
## 0x42 Cd - Cs As; the bytes 4 / 5 (0x09, 0x49) no text of the port uses.
const BLEND_MIX := 0
const BLEND_ADD := 1
const BLEND_SUB := 2
const BLENDS := [BLEND_MIX, BLEND_MIX, BLEND_ADD, BLEND_SUB, BLEND_MIX, BLEND_MIX]
const TENTH := 0.09999999403953552        # 0x3dcccccc: FUN_0011ca28's factor per decimal
const DECIMALS := 7                        # the decimals it takes, the further ones skipped
const PRIORITY := 2                        # `$p0`'s and the reset's priority (FUN_0011cb58 case 'p')
const ICON := 20.0                         # `$Q`'s icon width (FUN_0011cb58 case 0x51: the pen + 20 x the scale + 2)
## `$Q<n>/`'s icons 0x18 .. 0x3a (FUN_00127a60 queues them on the list B03 0x3936e8, FUN_00127c30 draws them at the list's
## flush): a glyph of the medium font, "#X#Y$m#b#C#z#P%c" (0x4bd418) with the code of the table B03 0x393698 [n], at fixed pitch,
## its scale the text's x (1, 0.8333) (the list's +0x304 is 0).  The icons below 0x18 (0x12 .. 0x17 remapped by the language
## DAT_00398f66) are the button sprites of FUN_00128170: the console's pad buttons (a PSMT4 128 x 64 sheet in the executable's
## package B03 0x3d9dd0, 6 x 3 cells of 21 x 21 from (1, 1) by FUN_00127ee0, drawn 21 x the scale), which only text 372
## (`$Q8/$Q6/ Change Costume`, L1 / R1) and the help box's legends of the kinds 1 .. 6 (LegendResult.HELP_LEGENDS, kinds only
## the console's menus carry) ask for; the select loads that text's id, 0x6000175, only as a word above 0 and never fetches it
## (its key guide shows 0x6000007, `$Q36/`: SelectView2D.guide_pieces), so they are not ported [C code].
const ICON_FIRST := 0x18
const ICON_GLYPHS := [0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x10, 0x11, 0x12, 0x13, 0x06, 0x07, 0x08, 0x05, 0x15, 0x16, 0x17, 0x18,
	0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x86, 0x87, 0x88, 0x85, 0xa8, 0xa9, 0xaa, 0xab, 0xac, 0xad, 0xae, 0xaf, 0x14]
const ICON_SCALE := Vector2(1.0, 0.8333333)
## The accent font's second glyph, and for 0xc0 .. 0xdf the kerning's letter (FUN_001f0770: the base letter, kept unless
## 'A' .. 'U'); the base letters are the executable's (`set_tables`).
const ACCENT_FONT := LARGE
const ACCENT_FIRST := 0xc0
const ACCENT_KERN_LAST := 0xdf
## The runtime colour table B03 0x3934e0 (FUN_00126f10's 21 RGBA entries; 0 black, 7 / 8 white): `%C` takes an argument below
## 0x15 as its index, else as a pointer to four floats (the port passes a Color).
const RUNTIME_COLOURS := [
	Color(0, 0, 0, 1),
	Color(0, 0, 1, 1),
	Color(1, 0, 0, 1),
	Color(1, 0, 1, 1),
	Color(0, 1, 0, 1),
	Color(0, 1, 1, 1),
	Color(1, 1, 0, 1),
	Color(1, 1, 1, 1),
	Color(1, 1, 1, 1),
	Color(0.7529999613761902, 0.7529999613761902, 1, 1),
	Color(0.5, 0.09799999743700027, 0.09799999743700027, 1),
	Color(1, 0.37699997425079346, 0.09799999743700027, 1),
	Color(0.19999998807907104, 0.6959999799728394, 0.09799999743700027, 1),
	Color(0.5979999899864197, 1, 1, 1),
	Color(1, 0.5979999899864197, 0.09799999743700027, 1),
	Color(0.5979999899864197, 0.5979999899864197, 0.5979999899864197, 1),
	Color(0.7529999613761902, 0.15699999034404755, 1, 1),
	Color(0.562999963760376, 1, 0.656999945640564, 1),
	Color(1, 0.8949999809265137, 0.5979999899864197, 1),
	Color(1.25, 0.9719999432563782, 0.29999998211860657, 1),
	Color(1, 1.0699999332427979, 1.25, 1)
]
## The menus' text colours: FUN_001905d8's grey 0xe0e0e0, FUN_001905f0's dark 0x404040 and FUN_00190558's highlight, the colour
## FUN_00190498 sets each frame by the vsync count DAT_00398f88 & 3: white, yellow, 0xcbcbcb, yellow.
const TEXT_GREY := Color(0xe0 / 255.0, 0xe0 / 255.0, 0xe0 / 255.0)
const TEXT_DARK := Color(0x40 / 255.0, 0x40 / 255.0, 0x40 / 255.0)
const HIGHLIGHTS := [Color(1, 1, 1), Color(1, 1, 0), Color(0xcb / 255.0, 0xcb / 255.0, 0xcb / 255.0), Color(1, 1, 0)]


static func highlight(tick: int) -> Color:
	return HIGHLIGHTS[tick & 3]
const PEN_X := 8.0                         # the reset's pen x (FUN_0011fc30: "#p#P#W$s#b#C#c#X#Y#Z" with 2, 0, 0, 0, -1, 0, 8)
const KERN_FONT := LARGE
const KERN_BASE := 0x31                    # FUN_001f0840: k + left(c1) + width(c1) - 0x31 - left(c2)
const KERN_ROW := 13                       # nibbles per first letter, two second letters a byte
# The executable's two tables, from sys_font.glb (tools/sys_font.py `text_tables`):
# _accents: the base letter of each byte 0xc0 .. 0xff, 0 none (B03 0x4bcf20);
# _kern: FUN_001f07b0's kerning nibbles (DAT_004c7478), 26 x KERN_ROW bytes; letter pair (c1, c2), both 'A' .. 'Z':
# byte (c1 - 'A') x 13 + (c2 - 'A') / 2, its high nibble for an even c2 - 'A', its low one for an odd.
static var _kern := PackedByteArray()
static var _accents := PackedByteArray()
# The letters FUN_0011e120 shifts by the font's `shift` (B03 0x4bcf00 / 0x4bcf18): the accented capitals up, the descenders down.
static var _raised := PackedByteArray()
static var _lowered := PackedByteArray()


## Takes `accents` (64 bytes) and `kern` (26 x KERN_ROW bytes) as the tables: the loader's and the tests'.  A table of another
## size is none: no accent's base letter, no kerning.
static func set_tables(accents: PackedByteArray, kern: PackedByteArray) -> void:
	_accents = accents if accents.size() == 0x100 - ACCENT_FIRST else PackedByteArray()
	_kern = kern if kern.size() == 26 * KERN_ROW else PackedByteArray()


## Takes the bytes drawn higher and lower (`shift_of`): the loader's and the tests'.
static func set_shifts(raised: PackedByteArray, lowered: PackedByteArray) -> void:
	_raised = raised
	_lowered = lowered


## The text engine's persistent state (DAT_00392ec0 [B03], docs/05 4.1): every code a pass reads changes it and it stays
## changed, across calls and frames, until a code or the reset (FUN_0011fc88) sets it again.
class State:
	var font := SMALL                      # byte 0
	var code := 0                          # byte 1: the palette (`$c` / `#c`)
	var prop := false                      # byte 4: `$P` (0 fixed pitch)
	var blend := 0                         # byte 5: `$b` / `#b`
	var priority := PRIORITY               # byte 6: `$p` (0 -> 2), the ordering table's layer
	var scale := Vector2.ONE               # +8 / +0xc
	var shift_scale := 1.0                 # the y scale of the letters' shift +0x60: 1 from a font change, `z`'s own, kept by `v`
	var pen := Vector2(PEN_X, 0.0)         # +0x10 / +0x14
	var colour := Color(1, 1, 1, 1)        # +0x20 .. +0x2c (floats, 1 = 0x80)
	var spacing := 0.0                     # `#M` (+0x10 of the pass, FUN_0011ea40's local: `run` clears it)

	func copy() -> State:
		var s := State.new()
		s.font = font
		s.code = code
		s.prop = prop
		s.blend = blend
		s.priority = priority
		s.scale = scale
		s.shift_scale = shift_scale
		s.pen = pen
		s.colour = colour
		s.spacing = spacing
		return s

	## FUN_0011fc88 (the defaults FUN_0011be38 kept: FUN_0011fc30's format with 2, 0, 0, 0, -1, 0, 8).
	func reset() -> void:
		font = SMALL
		code = 0
		prop = false
		blend = 0
		priority = PRIORITY
		scale = Vector2.ONE
		shift_scale = 1.0
		pen = Vector2(PEN_X, 0.0)
		colour = Color(1, 1, 1, 1)
		spacing = 0.0


## The GS's RGBAQ of `colour` under `blend` (FUN_0011deb8 / FUN_0011aa20) as a modulate: each byte min(int(c x 128), 255) / 128;
## the alpha 0x80 (1) under blend byte 0.
static func rgbaq(colour: Color, blend: int) -> Color:
	return Color(_q(colour.r), _q(colour.g), _q(colour.b), 1.0 if blend == 0 else _q(colour.a))


static func _q(c: float) -> float:
	return clampi(int(c * 128.0), 0, 255) / 128.0


## One pass of the text engine over `text` (FUN_0011ea40): the characters between codes are runs, drawn (`draw`) or only
## measured with the state at that point; each `$` / `#` / `%` code changes the state (FUN_0011cb58), `#` and `%` taking the
## next of `args`.  Returns the runs drawn: {palette, modulate (rgbaq), blend (BLEND_*), priority, quads ([dest, source])}.
## The pen ends after the text, the letter spacing taken off once (FUN_0011e970 measuring, FUN_0011e858 drawing).
func run(st: State, text: String, args: Array, draw_it: bool) -> Array:
	var runs := []
	var cur := {}
	var ai := [0]
	var line_x := st.pen.x
	var spaced := false
	var s := text
	var i := 0
	st.spacing = 0.0                       # the pass' own word: no `#M` lasts into the next text
	while i < s.length():
		var ch := s.unicode_at(i)
		if ch == 0x23 or ch == 0x24 or ch == 0x25:
			cur = {}
			var r := _parse_code(st, s, i, args, ai)
			if r.has("include"):
				s = r.include
				i = 0
				continue
			if r.has("icon") and draw_it:
				var ir := icon_run(r.icon, st.code, st.priority)
				if not ir.is_empty():
					runs.append(ir)
			i = r.next
			for c in str(r.get("literal", "")):
				spaced = _glyph(st, c.unicode_at(0), line_x, draw_it, runs, cur) or spaced
			continue
		spaced = _glyph(st, ch, line_x, draw_it, runs, cur) or spaced
		i += 1
	if spaced:
		st.pen.x -= st.spacing
	return runs


## One character at the pen: a line feed back to the line's start one cell lower, a glyph quad into `cur` (drawing), the pen
## on by its advance x the scale plus the letter spacing.  True when the spacing was added.
func _glyph(st: State, c: int, line_x: float, draw_it: bool, runs: Array, cur: Dictionary) -> bool:
	if c > 255:
		c = NO_CODE
	var f: Dictionary = _fonts[st.font] if st.font < _fonts.size() else {}
	if f.is_empty():
		return false
	var cell: Vector2 = f.cell
	if c == LINE_FEED:
		st.pen = Vector2(line_x, st.pen.y + cell.y * st.scale.y)
		return false
	if c != SPACE and draw_it:
		if cur.is_empty():
			cur.merge({palette = st.code, modulate = rgbaq(st.colour, st.blend), blend = BLENDS[clampi(st.blend, 0, 5)],
				priority = st.priority, quads = []})
			runs.append(cur)
		var widths: PackedInt32Array = f.widths
		var rects: PackedInt32Array = f.rects
		var x := st.pen.x - (widths[c * 2] * st.scale.x if st.prop else 0.0)
		var k := c * 4
		cur.quads.append([Rect2(Vector2(x, st.pen.y + shift_of(st.font, c, st.shift_scale)), (cell + Vector2.ONE) * st.scale),
			Rect2(rects[k], rects[k + 1], rects[k + 2] - rects[k], rects[k + 3] - rects[k + 1])])
	st.pen.x += _advance(f, c, st.prop) * st.scale.x + st.spacing
	return st.spacing != 0.0


## Applies `fmt`'s codes to the state and draws its characters (FUN_0011eda8 / FUN_0011fbc0: the format strings of the
## battle texts are codes alone).
func apply(st: State, fmt: String, args := []) -> Array:
	return run(st, fmt, args, true)


## FUN_0011f6c8: `text` drawn centred on `at`: measured on a copy of the state (its codes included), the pen set to `at` less
## half the pen's advance and half the advance down plus the line height (+0x54, the cell height x the scale), then drawn;
## the codes in the text stay in the state.
func centred(st: State, at: Vector2, text: String, args := []) -> Array:
	if not ok:
		return []
	var m := st.copy()
	run(m, text, args, false)
	var w := m.pen.x - st.pen.x
	var h := m.pen.y + _cell_h(m) - st.pen.y
	st.pen = Vector2(at.x - w * 0.5, at.y - h * 0.5)
	return run(st, text, args, true)


## FUN_00127c30's draw of a queued icon {code, at, scale, colour, blend} (`$Q`, FUN_00127a60): the run of its glyph (ICON_GLYPHS)
## in the medium font at fixed pitch, scaled by its scale x ICON_SCALE, in the palette `palette` at `priority`; {} for a code
## outside 0x18 .. 0x3a (the button sprites below 0x18, FUN_00128170, are unreached in the arcade: ICON_FIRST).  [C code; drawn
## in the text's place, the game
## draws the list at its flush L]
func icon_run(icon: Dictionary, palette: int, priority: int) -> Dictionary:
	var n: int = icon.code
	if n < ICON_FIRST or n >= ICON_FIRST + ICON_GLYPHS.size() or MEDIUM >= _fonts.size():
		return {}
	var c: int = ICON_GLYPHS[n - ICON_FIRST]
	var sc: Vector2 = icon.scale * ICON_SCALE
	var blend: int = icon.blend
	return {palette = palette, modulate = rgbaq(icon.colour, blend), blend = BLENDS[clampi(blend, 0, 5)], priority = priority,
		quads = [[Rect2(icon.at, (_fonts[MEDIUM].cell + Vector2.ONE) * sc), glyph_rect(MEDIUM, c)]]}


## FUN_0011fa78: the pen's advance over `text` on a copy of the state (the state itself does not change).
func advance(st: State, text: String, args := []) -> Vector2:
	if not ok:
		return Vector2.ZERO
	var m := st.copy()
	var from := m.pen
	run(m, text, args, false)
	return Vector2(m.pen.x - from.x, m.pen.y + _cell_h(m) - from.y)


func _cell_h(st: State) -> float:
	return (_fonts[st.font].cell.y if st.font < _fonts.size() else 0.0) * st.scale.y


## A colour word as the text engine stores it (state +0x1c: red in the low byte, alpha in the high one).
static func word_colour(w: int) -> Color:
	w &= 0xffffffff
	return Color8(w & 0xff, (w >> 8) & 0xff, (w >> 16) & 0xff, (w >> 24) & 0xff)


## FUN_0011cb58: the code at `s[i]` ('$' literal numbers, '#' the next argument, '%' a pointer argument or printf; any of them may carry
## printf flags '+' / '0' and a width before the letter, read by '%d' / '%s' / '#s').  Returns
## {next} (the index after it), with {literal} for printf text to draw and {include} for `#i` / `%i` (the argument's string
## followed by the rest of `s`, parsed on).
func _parse_code(st: State, s: String, i: int, args: Array, ai: Array) -> Dictionary:
	var kind := s[i]
	var p := [i + 1]                       # the cursor (lambdas capture locals by value)
	var flags := 0                         # printf flags: 1 '0' (zero padding), 2 '+' (the sign / a string right-aligned)
	var width := 0
	while p[0] < s.length() and (s[p[0]] == "+" or s[p[0]].is_valid_int()):
		if s[p[0]] == "+":
			flags |= 2
			p[0] += 1
			continue
		if s[p[0]] == "0":
			flags |= 1
			p[0] += 1
		var w := _integer(s, p[0], true)
		width = w[0]
		p[0] = w[1]
		if p[0] < s.length() and s[p[0]] == ".":
			p[0] = _integer(s, p[0] + 1, true)[1]   # the precision: read by '%f' only (FUN_0011c0a8, not ported)
	if p[0] >= s.length():
		return {next = p[0]}
	var letter := s[p[0]]
	p[0] += 1
	if letter == "#" or letter == "$" or letter == "%":
		return {next = p[0], literal = letter}
	var lit := kind == "$"
	var arg := func() -> Variant:
		var v: Variant = args[ai[0]] if ai[0] < args.size() else 0
		ai[0] += 1
		return v
	var val := func() -> float:
		if not lit:
			return float(arg.call())
		var r := _number(s, p[0])
		p[0] = r[1]
		return r[0]
	match letter:
		"l":
			if lit and (p[0] >= s.length() or not (s[p[0]].is_valid_int() or s[p[0]] == "-")):
				_font(st, LARGE)
			elif kind != "%":
				st.pen.x -= val.call() * st.scale.x
		"m":
			_font(st, MEDIUM)
		"t":
			_font(st, SMALL)
		"n":
			_font(st, 5)
		"N":
			_font(st, 4)
		"F":
			_font(st, posmod(int(val.call()), 6))
		"s":
			if lit:
				_font(st, SMALL)
			else:
				return {next = p[0], literal = format_string(str(arg.call()), width, flags)}
		"P":
			st.prop = int(val.call()) != 0
		"c":
			if kind == "%":                        # a NUL ends vsprintf's string: nothing more is drawn
				var code := int(arg.call())
				return {next = s.length() if code == 0 else p[0], literal = String.chr(code) if code != 0 else ""}
			st.code = int(val.call()) & 0xff
		"b":
			if kind != "%":
				st.blend = int(val.call()) & 0xff
		"p":
			st.priority = int(val.call()) & 0xff
			if st.priority == 0:
				st.priority = PRIORITY
		"C":
			if kind == "#":
				st.colour = word_colour(int(arg.call()))
			elif kind == "%":
				var v: Variant = arg.call()
				if v is Color:
					st.colour = v
				elif (v is int or v is float) and int(v) >= 0 and int(v) < RUNTIME_COLOURS.size():
					st.colour = RUNTIME_COLOURS[int(v)]
				else:
					st.colour = Color(1, 1, 1, 1)
		"I":                                                   # FUN_0011b898: a colour of the table, n > 0x17 -> 0
			var n := int(val.call())
			st.colour = word_colour(INDEX_COLOURS[n if n >= 0 and n < INDEX_COLOURS.size() else 0])
		"A":
			st.colour.a = val.call()
		"z":
			var sx: float = val.call()
			st.scale = Vector2(sx, val.call())
			st.shift_scale = st.scale.y
		"v":
			var vx: float = val.call()
			st.scale *= Vector2(vx, val.call())
		"i":
			return {next = p[0], include = str(arg.call()) + s.substr(p[0])}
		"X":
			if kind != "%":
				st.pen.x = val.call()
		"Y":
			st.pen.y = val.call()
		"M":
			st.spacing = val.call()
		"L":
			st.pen.x -= val.call()
		"R":
			st.pen.x += val.call()
		"r":
			st.pen.x += val.call() * st.scale.x
		"U":
			st.pen.y -= val.call()
		"u":
			st.pen.y -= val.call() * st.scale.y
		"D":
			st.pen.y += val.call()
		"d":
			if kind == "%":
				return {next = p[0], literal = format_int(int(arg.call()), width, flags)}
			st.pen.y += val.call()
		"Q":                                                   # an icon (FUN_00127a60): at the pen + 1, centred on the line
			var n := int(val.call())
			var icon := {code = n, at = Vector2(st.pen.x + 1.0, st.pen.y + (_cell_h(st) - st.scale.y * ICON) * 0.5 - st.scale.y),
				scale = st.scale, colour = st.colour, blend = st.blend}
			st.pen.x += st.scale.x * ICON + 2.0
			return {next = p[0], icon = icon}
		"W", "Z":
			val.call()                                         # the 16:9 flags, the depth: no use in the 4:3 port
		_:
			push_warning("sys_font: the code %s%s is not ported" % [kind, letter])
	return {next = p[0]}


## FUN_0011c8c0: an integer at `s[j]`, blanks (1 .. 0x20) skipped, a '-' anywhere negating it, a trailing '/' eaten when
## `slash` (FUN_0011ca28 reads its fraction first).  [value, next index, negative]
static func _integer(s: String, j: int, slash: bool) -> Array:
	var neg := false
	var n := 0
	while j < s.length() and s.unicode_at(j) >= 1 and s.unicode_at(j) <= 0x20:
		j += 1
	while j < s.length() and (s[j] == "-" or s[j].is_valid_int()):
		if s[j] == "-":
			neg = true
		else:
			n = n * 10 + int(s[j])
		j += 1
	if slash and j < s.length() and s[j] == "/":
		j += 1
	return [-n if neg else n, j, neg]


## FUN_0011c308: '%d' at `width` (0: the digits' count) with `flags` (1 zero padding, 2 a '+' sign).  The width counts the
## sign; a number wider than it keeps its low digits and shows 'V' in the first place.
static func format_int(v: int, width: int, flags: int) -> String:
	var sign := ""
	if v < 0:
		v = -v
		sign = "-"
	elif flags & 2:
		sign = "+"
	var w := width - sign.length() if width else str(v).length()
	var digits := ""
	while w > 1 and v > 9:
		digits = str(v % 10) + digits
		v /= 10
		w -= 1
	digits = (str(v) if v < 10 else "V") + digits
	var fill := ("0" if flags & 1 else " ").repeat(maxi(w - 1, 0))
	return sign + fill + digits if flags & 1 else fill + sign + digits


## FUN_0011c780: '%s' / '#s' at `width` (0: as it is): left-aligned and cut to the width, with flag 2 right-aligned on its
## last `width` characters; spaces fill.
static func format_string(t: String, width: int, flags: int) -> String:
	if width == 0:
		return t
	return t.right(width).lpad(width) if flags & 2 else t.left(width).rpad(width)


## FUN_0011ca28 (FUN_0011c8c0 for the integer part): a number at `s[j]`, a trailing '/' eaten, in the EE's floats: the first seven
## decimals times a tenth's power, added away from an integer part below 0 (so "-0.5" is 0.5).  [value, next index]
static func _number(s: String, j: int) -> Array:
	var r := _integer(s, j, false)
	j = r[1]
	var v := float(r[0])
	if j < s.length() and s[j] == ".":
		j += 1
		var scale := 1.0
		var frac := 0
		var n := 0
		while j < s.length() and s[j].is_valid_int():
			if n < DECIMALS:
				n += 1
				scale = StageAnim.chop(scale * TENTH)
				frac = frac * 10 + int(s[j])
			j += 1
		var part := StageAnim.chop(frac * scale)
		v = StageAnim.fpu_add(v, -part if v < 0.0 else part)
	if j < s.length() and s[j] == "/":
		j += 1
	return [v, j]


func _font(st: State, f: int) -> void:
	st.font = f
	st.scale = Vector2.ONE
	st.shift_scale = 1.0


## FUN_001f0840: `text` with kerning codes between its large-font letter pairs: for c1 c2 both 'A' .. 'Z' (FUN_001f07b0's
## table) n = k + left(c1) + width(c1) - 0x31 - left(c2) with font 2's left offset / width bytes (PTR_DAT_00392e30,
## the sheet's `widths`); n > 0 puts "$l<n>" before c2 (and "/" before a digit).  Without the font: `text` as it is.
## The pair's letters go through FUN_001f0770 (kern_letter: an accented 0xc0 .. 0xdf as its base letter), the widths take the bytes.
func kern(text: String) -> String:
	if not ok or text.length() < 2:
		return text
	var widths: PackedInt32Array = _fonts[KERN_FONT].widths
	var out := text[0]
	for i in range(1, text.length()):
		var c1 := _code(text, i - 1)
		var c2 := _code(text, i)
		var k := kern_pair(c1, c2)
		if k > 0:
			var n := k + widths[c1 * 2] + widths[c1 * 2 + 1] - KERN_BASE - widths[c2 * 2]
			if n > 0:
				out += "$l%d" % n + ("/" if c2 >= 0x30 and c2 <= 0x39 else "")
		out += text[i]
	return out


## FUN_001f0b20: the fighter `id`'s name as the profile record holds it, hand-kerned ("MI$l2T$l3S..."), or `fallback` kerned
## (FUN_001f0840) for an id without a record: the game's FUN_002ffac8 there, the Legend record's name, for the ids 0x60 .. 0x7f,
## which no fighter of the arcade has [C code; the records from tools/sys_font.py].
func profile_name(id: int, fallback: String) -> String:
	var n = names[id] if id >= 0 and id < names.size() else null
	return n if n is String and n != "" else kern(fallback)


## FUN_001f07b0: the kerning nibble of the pair, -1 unless both are 'A' .. 'Z'.
static func kern_pair(c1: int, c2: int) -> int:
	if _kern.is_empty():
		shared()
	var a := kern_letter(c1) - 0x41
	var b := kern_letter(c2) - 0x41
	if _kern.is_empty() or a < 0 or a >= 26 or b < 0 or b >= 26:
		return -1
	var byte := _kern[a * KERN_ROW + (b >> 1)]
	return byte & 0xf if b & 1 else byte >> 4


## The run's glyphs on `ci` (its blend is the caller's canvas item's) with the modulate `m` (the run's, its alpha cut or split
## by the caller).
func draw_run(ci: CanvasItem, r: Dictionary, m: Color) -> void:
	var tex := page(r.palette)
	if tex == null:
		return
	for q in r.quads:
		ci.draw_texture_rect_region(tex, q[0], q[1], m)
