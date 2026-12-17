class_name KanjiFont
extends RefCounted
## The second text engine's font (docs/05 4.3; tools/kanji_font.py writes `select/kanji_font.glb` from a2/0017 and the executable's
## code tables).  In the Latin languages the text dispatch (FUN_001906e8) gives it the texts drawn while FUN_00190618(1) is on:
## on the character select the stage name and the help box's body.
##
## `glyphs` ports the glyph loop of one line (FUN_00138ea8's single-byte path, which every byte takes outside Japanese and Korean):
## a byte's glyph code (the u16 table at 0x3999a0) gives a glyph index (FUN_0013a0d8: `glyph_index`), its 20-texel cell on page
## index / 1275 and, proportional (`$P1`, the engine's default), its width 21 - the blank columns of its metrics byte, shifted
## right by the left ones; the space is int(6.83 x scale) wide (20.5 at fixed pitch).  The glyph's width is then made its pen
## advance: int(width x 0.65 + scale / 2) (x 4 / 3 for byte 2, x 1 for 0x0f / 0x19), so the Latin letters, the font's full-width
## shapes, are drawn squeezed to 65 %; proportional, the pen moves 3 x scale more after a glyph narrower than 10, else 2 x scale.
## A glyph is a quad of its width + 1 by 20 x scale + 1 from the pen (FUN_001389f0), sampled bilinearly (TEX1 0x61) from texel +
## 0.5; its colour is the GS's modulate of the texel by (colour + 1) / 2 (`gs_modulate`), blended normally (ALPHA 0x44).  Under it
## four black copies of the line with the colour's alpha, offset by +-1.07 x scale on both axes (FUN_001377e8; FUN_00138080 /
## FUN_00138268 draw copies 0 .. 3, which the bucket's LIFO order puts below the glyphs).
## In Japanese (DAT_00398f66 0 or 7) a byte from 0x80 on and the next are one glyph code (TextBank keeps it as the character
## TextBank.CODE_BASE + code): FUN_0013a0d8 takes the code as it is and its glyph's width (x scale) is the pen advance, not
## squeezed; the ASCII bytes of a Japanese text take the single-byte path.  The pen (+0xc) is a float: after a glyph it is pen +
## advance, proportional + gap (add.s, no cvt: B03 0x139134 .. 0x139170); only a single-byte advance is truncated.  At most 96
## cells a line [C code, B03 0x138ea8].
## `pieces` interprets the codes of FUN_00139220 ('$' with a literal number ended by '/', '#' taking the next argument): `P` the
## pitch, `I` a colour of the system font's table (FUN_0011b898), `C` a colour word, `A` the alpha, `Q` an icon (the system
## font's, SysFont.icon_run, queued at (int(pen + 1), int(y + scale.y)); the pen on by int(20 x scale + 2)), `X` / `Y` / `L` /
## `R` / `U` / `D` the pen; the other letters read their number and change nothing the port draws (the depth `Z`, the 16:9
## flags ...).  `$$`, `##`, `%%` are the characters.  `%` is a printf conversion on the next argument (`_printf`: vsprintf, its
## output drawn as characters; `D` / `F` in the wide digits, `i` an include, `C` a colour, `@` an inline cell).  [C code, B03
## 0x139220]

const PATH := "res://assets/kanji_font.glb"
const SPACE_CODES := [0x8007, 0x8807]
const SPACE_PROP := 6.8333325              # the space's width, proportional / at fixed pitch (FUN_0013a0d8)
const SPACE_FIXED := 20.5
const CELL_WIDTH := 21                     # 0x15: the cell's columns the metrics' blanks come off
const GROUP_SIZE := 256
const SQUEEZE := 0.65                      # FUN_00138ea8's advance factors: byte classes 0, 1 (byte 2), 2 (0x0f, 0x19)
const WIDE := 1.3333333
const NARROW := 10.0                       # proportional: below it the pen moves 3 x scale more, else 2 x scale
const GAP_NARROW := 3.0
const GAP_WIDE := 2.0
const OUTLINE := 1.0699999                 # FUN_001377e8: the black copies' offset, x scale
const OUTLINE_COPIES := [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
const CENTRE_ROUND := 1.25                 # FUN_00138268: the line's top left = centre - int((size + 1.25) / 2)
const LINE := 20.0                         # the line height FUN_00190990 sets (FUN_001908c0(20)), FUN_00190920's advance
const DEFAULT_COLOUR := Color8(0xe0, 0xe0, 0xe0, 0xff)   # FUN_00190990's `#C` 0xffe0e0e0
const NO_CODE := 0x3f
const MAX_CELLS := 96                      # FUN_00138ea8: a line's cell records (the escapes stop past 0x5f)
const LAST_CELL := 0x5f
const PRINTF_MAX := 64                     # FUN_00139220: `%D` / `%F` draw at most the output's first 64 characters
const DIGIT_PAGE := 0x8000                 # `%D` / `%F`: code 0x80 << 8 | byte; '.' 0x77, '-' 0x6f, ' ' 7, else c x 4 - 0x39
const DIGIT_DOT := 0x77
const DIGIT_MINUS := 0x6f
const DIGIT_SPACE := 0x07
const COLOUR_SCALE := 256.0                # FUN_0011ac50: a channel's byte is int(x x 256), clamped

static var _shared: KanjiFont


## The engine's state of one pass (its block, param_1 of FUN_00139220): the pen (+0xc / +0x10), the scale (+0x1c / +0x20), the
## colour (+0x24), the pitch (+0x30) and the blend byte (+0x2c, for the icons).
class State:
	var pen := Vector2.ZERO
	var scale := Vector2.ONE
	var colour := DEFAULT_COLOUR
	var prop := true
	var blend := 0

	func copy() -> State:
		var s := State.new()
		s.pen = pen
		s.scale = scale
		s.colour = colour
		s.prop = prop
		s.blend = blend
		return s

var ok := false
var size := Vector2(1024, 512)
var cell := 20
var columns := 51
var page_glyphs := 1275
var metrics := PackedByteArray()
var codes := PackedInt32Array()
var groups := PackedInt32Array()
var _pages: Array = []                     # one PNG (base64) a page
var _tex := {}                             # page -> CanvasTexture (bilinear)


## The font of kanji_font.glb, loaded once.
static func shared() -> KanjiFont:
	if _shared == null:
		_shared = KanjiFont.new()
		_shared._load()
	return _shared


func _load() -> void:
	if not ResourceLoader.exists(PATH):
		push_warning("kanji_font: no %s (its sources are a2/0017 and SC3AC10.BIN: make extract, make assets, make import); the stage names and help texts are off" % PATH)
		return
	var scene := load(PATH) as PackedScene
	if scene == null:
		push_warning("kanji_font: %s does not load as a scene (run make import again); the stage names and help texts are off" % PATH)
		return
	var n := scene.instantiate()
	var font := {}
	for c in [n] + n.find_children("*", "", true, false):
		var e = c.get_meta("extras") if c.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_kanji_font"):
			font = e.sc3_kanji_font
			break
	n.free()
	set_data(font)


## The extras (tests pass their own).
func set_data(font: Dictionary) -> void:
	var s: Array = font.get("size", [1024, 512])
	size = Vector2(s[0], s[1])
	cell = int(font.get("cell", 20))
	columns = int(font.get("columns", 51))
	page_glyphs = int(font.get("page", 1275))
	metrics = PackedByteArray(font.get("metrics", []))
	codes = PackedInt32Array(font.get("codes", []))
	groups = PackedInt32Array(font.get("groups", []))
	_pages = font.get("pages", [])
	_tex.clear()
	ok = codes.size() == 256 and not groups.is_empty() and not metrics.is_empty()


## Page `p` of the atlas.
func page(p: int) -> Texture2D:
	if not _tex.has(p):
		var img := Image.new()
		var b = _pages[p] if p < _pages.size() else null
		var t: CanvasTexture = null
		if b is String and img.load_png_from_buffer(Marshalls.base64_to_raw(b)) == OK:
			t = CanvasTexture.new()
			t.diffuse_texture = ImageTexture.create_from_image(img)
			t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_tex[p] = t
	return _tex[p]


## FUN_0013a0d8: a glyph code -> its index (page = index / page_glyphs), -1 for the space.
func glyph_index(code: int) -> int:
	if code in SPACE_CODES:
		return -1
	var g := mini((code >> 11) & 15, groups.size() - 1)
	return (groups[g] + ((code >> 3) & 0xfff) - GROUP_SIZE * g) & 0xffff


static func _f32(x: float) -> float:
	return StageAnim.f32(x)


## mul.s / add.s on the EE's FPU: single precision, rounded toward zero (StageAnim.chop / fpu_add).
static func _mul(a: float, b: float) -> float:
	return StageAnim.chop(_f32(a) * _f32(b))


static func _add(a: float, b: float) -> float:
	return StageAnim.fpu_add(_f32(a), _f32(b))


## Glyph code `code`'s cell (FUN_0013a0d8): {idx (-1 for the space), w: its width x scale.x (the space int(6.83 x scale), 20.5 at
## fixed pitch), src: its texels, page}.
func _glyph(code: int, sx: float, prop: bool) -> Dictionary:
	var idx := glyph_index(code)
	if idx < 0:
		return {idx = -1, w = float(int(_mul(SPACE_PROP if prop else SPACE_FIXED, sx)))}
	var k := idx - page_glyphs if idx >= page_glyphs else idx    # page 1: index - 1275 (FUN_0013a0d8's + 0xfb05)
	var u := float((k % columns) * cell + 1)
	var w0 := float(cell)
	if prop and idx < metrics.size():
		var m := metrics[idx]
		u += m >> 4
		w0 = float(CELL_WIDTH - ((m & 15) + (m >> 4)))
	return {idx = idx, w = _mul(w0, sx), src = Rect2(u + 0.5, floorf(float(k) / columns) * cell + 1 + 0.5, w0, cell),
		page = 1 if idx >= page_glyphs else 0}


## One line's glyphs from the pen `at` (FUN_00138ea8): {quads: [{rect: destination, src: source texels, page}], end: the pen after
## the last glyph}, at most `room` glyphs.  Spaces move the pen only (their quad samples texel (0, 0), the blank first cell).
func glyphs(text: String, at: Vector2, scale := Vector2.ONE, prop := true, room := MAX_CELLS) -> Dictionary:
	var sx := _f32(scale.x)
	var h := _mul(cell, scale.y)
	var half := _mul(sx, 0.5)
	var pen := _f32(at.x)
	var out := []
	for i in mini(text.length(), maxi(room, 0)):
		var c := text.unicode_at(i)
		var wide := c >= TextBank.CODE_BASE
		if c > 255 and not wide:
			c = NO_CODE
		var g := _glyph(c - TextBank.CODE_BASE if wide else codes[c], sx, prop)
		var w: float = g.w
		if not wide:
			var adv := w
			if c == 2:
				adv = _mul(w, WIDE)
			elif c != 0x0f and c != 0x19:
				adv = _mul(w, SQUEEZE)
			w = float(int(_add(adv, half)))
		if g.idx >= 0:
			out.append({rect = Rect2(pen, _f32(at.y), w + 1.0, _add(h, 1.0)), src = g.src, page = g.page})
		pen = _add(pen, w)
		if prop:
			pen = _add(pen, _mul(sx, GAP_NARROW if w < NARROW else GAP_WIDE))
	return {quads = out, end = Vector2(pen, _f32(at.y))}


## One line of `text` with its codes from `st` (FUN_00139220, see the header): [{quads, colour, scale}] for each run of glyphs,
## [{icon: {code, at, scale, colour, blend}}] for each icon and [{cell: position}] for each `%@`, in order; `st` ends with the pen
## after the line.  `args` is the call's argument list, which `#` and `%` read in turn.
func pieces(text: String, st: State, args := []) -> Array:
	var out := []
	_line(text, st, args, [0], out, true, MAX_CELLS)
	return out


## FUN_00138ea8 over `text` from st.pen with the argument cursor `cur` ([index]): at most `room` glyphs, the escapes' cells
## counted too, and nothing after the count passes 0x5f.  `codes` false is its flag 1: `#`, `$` and `%` are characters.  Returns
## the cells taken.
func _line(text: String, st: State, args: Array, cur: Array, out: Array, codes: bool, room: int) -> int:
	var cells := 0
	var run := ""
	var i := 0
	if room <= 0:
		return 0
	while i < text.length():
		var ch := text[i]
		if codes and ch in ["$", "#", "%"] and i + 1 < text.length() and text[i + 1] != ch:
			if not run.is_empty():
				_flush(run, st, out)
				run = ""
			if ch == "%":
				var r := _printf(text, i + 1, st, args, cur, out, room - cells)
				i = r[0]
				cells += r[1]
			else:
				var letter := text[i + 1]
				i += 2
				var v := 0.0
				if ch == "$":
					var r := SysFont._number(text, i)
					v = r[0]
					i = r[1]
				else:
					var a: Variant = _arg(args, cur)
					v = float(a) if a is float or a is int else 0.0
				_code(letter, v, st)
				if letter == "Q":
					out.append({icon = {code = int(v), at = Vector2(float(int(_add(st.pen.x, 1.0))), float(int(_add(st.pen.y, st.scale.y)))),
						scale = st.scale, colour = st.colour, blend = st.blend}})
					st.pen.x = float(int(_add(_add(st.pen.x, _mul(st.scale.x, SysFont.ICON)), 2.0)))
		else:
			run += ch                                # `$$`, `##`, `%%`: the character
			i += 2 if codes and ch in ["$", "#", "%"] and i + 1 < text.length() else 1
			cells += 1
			if cells >= room:
				break
		if cells > LAST_CELL:
			break
	if not run.is_empty():
		_flush(run, st, out)
	return cells


## The next argument of the list (va_arg; 0 past its end).
static func _arg(args: Array, cur: Array) -> Variant:
	var v: Variant = args[cur[0]] if cur[0] < args.size() else 0
	cur[0] += 1
	return v


## FUN_00139220's '%' at text[i] (after the '%'): the bytes up to a conversion letter make a printf format.  `#` / `$` / `%` print
## that character (`c`); `d` `o` `u` `x` `X` `c` take an integer, `e` `E` `f` a double, `s` a string, `D` / `F` are `d` / `f` drawn
## in the font's wide digits (`_digits`); the output of the others goes through the line again as characters (flag 1).  `i`
## includes its string argument with its codes (on the same list), `C` sets the colour from a colour argument (FUN_0011ac50) and
## counts a cell, `@` gives its argument the cell (pen + 1, y + scale.y) and moves the pen 20 x scale + 2 without moving the text
## on, so it repeats until the line's cells pass 0x5f (each time on the next argument).  [next index, cells]
func _printf(text: String, i: int, st: State, args: Array, cur: Array, out: Array, room: int) -> Array:
	var spec := ""
	var j := i
	while j < text.length():
		var c := text[j]
		j += 1
		match c:
			"#", "$", "%":
				return [j, _line(c_format(spec, "c", c.unicode_at(0)), st, args, cur, out, false, room)]
			"@":
				_arg(args, cur)
				out.append({cell = Vector2(_add(st.pen.x, 1.0), _add(st.pen.y, st.scale.y))})   # y - 0 x scale + scale
				st.pen.x = _add(st.pen.x, _add(_mul(st.scale.x, SysFont.ICON), 2.0))
				return [i - 1, 1]
			"C":                                       # its counted cell keeps a stale record in the game; no arcade text
				var v: Variant = _arg(args, cur)       # reaches it (only dead ARENASEL draws 0x4d9918, docs/05 4.3)
				if v is Color:
					st.colour = colour_bytes(v)
				else:
					push_warning("kanji_font: %C wants a Color, not %s" % [v])
				return [j, 1]
			"i":
				return [j, _line(str(_arg(args, cur)), st, args, cur, out, true, room)]
			"D", "F":
				return [j, _digits(c_format(spec, "d" if c == "D" else "f", _arg(args, cur)), st, out)]
			"d", "o", "u", "x", "X", "c", "e", "E", "f", "s":
				return [j, _line(c_format(spec, c, _arg(args, cur)), st, args, cur, out, false, room)]
		spec += c
	return [j, 0]


## FUN_0011ac50: a colour of floats as the colour word, each channel int(x 256) clamped to 0 .. 255.
static func colour_bytes(c: Color) -> Color:
	var b := func(x: float) -> int: return clampi(int(_mul(x, COLOUR_SCALE)), 0, 255)
	return Color8(b.call(c.r), b.call(c.g), b.call(c.b), b.call(c.a))


## `%D` / `%F`'s output `s` (its first 64 characters) in the font's wide shapes (FUN_0013a0d8 on code 0x80 << 8 | the byte: '.'
## 0x77, '-' 0x6f, ' ' 7 (the space), any other c x 4 - 0x39, so a digit d is glyph 16 + d): each at the pen, unsqueezed, the pen
## on by its width, then 3 more below 10, else 2, unscaled and at either pitch.  Returns the cells.
func _digits(s: String, st: State, out: Array) -> int:
	var sx := _f32(st.scale.x)
	var h := _mul(cell, st.scale.y)
	var quads := []
	var n := mini(s.length(), PRINTF_MAX)
	for k in n:
		var ch := s.unicode_at(k)
		var lo := DIGIT_DOT if ch == 0x2e else DIGIT_MINUS if ch == 0x2d else DIGIT_SPACE if ch == 0x20 else (ch * 4 - 0x39) & 0xff
		var g := _glyph(DIGIT_PAGE | lo, sx, st.prop)
		if g.idx >= 0:
			quads.append({rect = Rect2(st.pen.x, _f32(st.pen.y), g.w + 1.0, _add(h, 1.0)), src = g.src, page = g.page})
		st.pen.x = _add(st.pen.x, g.w)
		st.pen.x = _add(st.pen.x, GAP_NARROW if g.w < NARROW else GAP_WIDE)
	if n:
		out.append({quads = quads, colour = st.colour, scale = st.scale})
	return n


## The EE libc's vsprintf (FUN_0036f7a8) on one conversion: `spec` the bytes between '%' and the letter `conv` (flags `-` `+` ` `
## `#` `0`, a width, a precision; length letters are skipped), `v` the argument; the output ends at a NUL.
static func c_format(spec: String, conv: String, v: Variant) -> String:
	var left := false
	var plus := false
	var blank := false
	var alt := false
	var zero := false
	var j := 0
	while j < spec.length() and spec[j] in ["-", "+", " ", "#", "0"]:
		match spec[j]:
			"-":
				left = true
			"+":
				plus = true
			" ":
				blank = true
			"#":
				alt = true
			"0":
				zero = true
		j += 1
	var width := 0
	while j < spec.length() and spec[j].is_valid_int():
		width = width * 10 + int(spec[j])
		j += 1
	var prec := -1
	if j < spec.length() and spec[j] == ".":
		prec = 0
		j += 1
		while j < spec.length() and spec[j].is_valid_int():
			prec = prec * 10 + int(spec[j])
			j += 1
	var sign := ""
	var prefix := ""
	var body := ""
	var numeric := true
	match conv:
		"d":
			var n := int(v) if v is int or v is float or v is bool else 0
			n = n & 0xffffffff
			if n >= 0x80000000:
				n -= 0x100000000
			sign = "-" if n < 0 else "+" if plus else " " if blank else ""
			body = str(absi(n)) if n != -0x80000000 else "2147483648"
		"o", "u", "x", "X":
			var u := (int(v) if v is int or v is float or v is bool else 0) & 0xffffffff
			match conv:
				"o":
					body = _base(u, 8, false)
				"u":
					body = str(u)
				_:
					body = _base(u, 16, conv == "X")
			if alt and u != 0 and conv != "o" and conv != "u":
				prefix = "0" + conv
		"c":
			numeric = false
			var ch := (int(v) if v is int or v is float or v is bool else 0) & 0xff
			body = String.chr(ch) if ch else ""
			if not body:
				return " ".repeat(maxi(width - 1, 0)) if not left else ""
		"s":
			numeric = false
			body = v if v is String else str(v)
			if prec >= 0:
				body = body.left(prec)
		"e", "E", "f":
			var x := float(v) if v is int or v is float else 0.0
			sign = "-" if x < 0.0 or (x == 0.0 and 1.0 / x < 0.0) else "+" if plus else " " if blank else ""
			body = _float_body(absf(x), conv, 6 if prec < 0 else prec, alt)
			prec = -1
	if numeric and prec >= 0:
		if prec == 0 and body == "0":
			body = ""
		body = body.lpad(prec, "0")
		zero = false
	if conv == "o" and alt and not body.begins_with("0"):
		body = "0" + body
	var core := sign + prefix + body
	if core.length() >= width:
		return core
	if left:
		return core.rpad(width)
	if zero and numeric:
		return sign + prefix + body.lpad(width - sign.length() - prefix.length(), "0")
	return core.lpad(width)


static func _base(u: int, b: int, upper: bool) -> String:
	if u == 0:
		return "0"
	var digits := "0123456789ABCDEF" if upper else "0123456789abcdef"
	var s := ""
	while u > 0:
		s = digits[u % b] + s
		u /= b
	return s


## '%f' / '%e' of a non-negative `x` with `prec` fraction digits (`alt` keeps the point at 0 digits).
static func _float_body(x: float, conv: String, prec: int, alt: bool) -> String:
	if is_inf(x):
		return "INF" if conv == "E" else "inf"
	if is_nan(x):
		return "NAN" if conv == "E" else "nan"
	if conv == "f":
		var s := String.num(x, prec)           # rounds as the libc does (2.5 -> 2, 3.5 -> 4); trailing zeros dropped
		var whole := s.get_slice(".", 0)
		if prec == 0:
			return whole + "." if alt else whole
		return whole + "." + (s.get_slice(".", 1) if "." in s else "").rpad(prec, "0")
	var e := 0
	var m := x
	if x != 0.0:
		e = int(floorf(log(x) / log(10.0)))
		m = x / pow(10.0, e)
		if snappedf(m, pow(10.0, -prec)) >= 10.0:
			e += 1
			m = x / pow(10.0, e)
		elif m < 1.0:
			e -= 1
			m = x / pow(10.0, e)
	var mant := _float_body(m, "f", prec, alt)
	var es := str(absi(e)).lpad(2, "0")
	return mant + ("E" if conv == "E" else "e") + ("-" if e < 0 else "+") + es


func _flush(run: String, st: State, out: Array) -> void:
	var g := glyphs(run, st.pen, st.scale, st.prop)
	out.append({quads = g.quads, colour = st.colour, scale = st.scale})
	st.pen.x = g.end.x


## One code of FUN_00139220's switch with its number `v` (the icon's pen step is the caller's).
static func _code(letter: String, v: float, st: State) -> void:
	match letter:
		"P":
			st.prop = v != 0.0
		"I":
			var n := int(v)
			st.colour = SysFont.word_colour(SysFont.INDEX_COLOURS[n if n >= 0 and n < SysFont.INDEX_COLOURS.size() else 0])
		"C":
			st.colour = SysFont.word_colour(int(v))
		"A":
			st.colour.a = v
		"X":
			st.pen.x = v
		"Y":
			st.pen.y = v
		"L":
			st.pen.x -= v
		"R":
			st.pen.x += v
		"U":
			st.pen.y -= v
		"D":
			st.pen.y += v


## `text`'s lines from `at` with `st`'s codes (FUN_00190a00 on this engine: each line from (at.x, at.y + LINE x k)), the pieces
## of every line in one list.
func line_pieces(text: String, at: Vector2, st: State, args := []) -> Array:
	var out := []
	var y := at.y
	for l in text.split("\n"):
		st.pen = Vector2(float(int(at.x)), y)
		out.append_array(pieces(l, st, args))
		y += LINE
	return out


## The pen's advance over `text` with its codes (FUN_00191328's width of one line), on a copy of `st`.
func advance(text: String, st: State, args := []) -> float:
	var m := st.copy()
	var from := float(int(m.pen.x))
	m.pen.x = from
	pieces(text, m, args)
	return m.pen.x - from


## The size of one line (FUN_001375c8): the pen's end from 0 and 20 x scale.
func line_size(text: String, scale := Vector2.ONE, prop := true) -> Vector2:
	return Vector2(glyphs(text, Vector2.ZERO, scale, prop).end.x, _mul(cell, scale.y))


## The size of `text`'s lines (FUN_00191328): the widest line and LINE a line.
func measure(text: String, scale := Vector2.ONE, prop := true) -> Vector2:
	var w := 0.0
	var lines := text.split("\n")
	for l in lines:
		w = maxf(w, line_size(l, scale, prop).x)
	return Vector2(w, LINE * lines.size())


## One line centred on `centre` (FUN_00138268): laid out from 0, moved by centre - int((size + 1.25) / 2), every glyph's corner
## truncated to whole pixels.
func centred(text: String, centre: Vector2, scale := Vector2.ONE, prop := true) -> Dictionary:
	var g := glyphs(text, Vector2.ZERO, scale, prop)
	var h := _mul(cell, scale.y)
	var o := Vector2(_add(centre.x, -float(int(_mul(_add(g.end.x, CENTRE_ROUND), 0.5)))),
			_add(centre.y, -float(int(_mul(_add(h, CENTRE_ROUND), 0.5)))))
	for q in g.quads:
		q.rect.position = Vector2(float(int(_add(q.rect.position.x, o.x))), float(int(_add(q.rect.position.y, o.y))))
	return g


## The GS's modulate factor of a vertex colour: (c + 1) / 2 a channel, over 0x80 (FUN_001389f0's PADDUH / PSRLH).
static func gs_modulate(c: Color) -> Color:
	return Color(((c.r8 + 1) >> 1) / 128.0, ((c.g8 + 1) >> 1) / 128.0, ((c.b8 + 1) >> 1) / 128.0, ((c.a8 + 1) >> 1) / 128.0)


## Draws laid-out glyphs: the four black copies, then the glyphs.
func draw_glyphs(ci: CanvasItem, quads: Array, colour := DEFAULT_COLOUR, scale := Vector2.ONE) -> void:
	var m := gs_modulate(colour)
	var shade := Color(0, 0, 0, m.a)
	var off := Vector2(_mul(scale.x, OUTLINE), _mul(scale.y, OUTLINE))
	for d in OUTLINE_COPIES:
		for q in quads:
			var t := page(q.page)
			if t != null:
				ci.draw_texture_rect_region(t, Rect2(q.rect.position + d * off, q.rect.size), q.src, shade)
	for q in quads:
		var t := page(q.page)
		if t != null:
			ci.draw_texture_rect_region(t, q.rect, q.src, m)


## `text`'s lines left-aligned from `at` (FUN_00190a00 on the engine: `#X#Y` puts the pen at (int(x), y)), LINE apart.
func draw(ci: CanvasItem, text: String, at: Vector2, colour := DEFAULT_COLOUR, scale := Vector2.ONE, prop := true) -> void:
	var y := at.y
	for l in text.split("\n"):
		draw_glyphs(ci, glyphs(l, Vector2(float(int(at.x)), y), scale, prop).quads, colour, scale)
		y += LINE


## `text`'s lines each centred on x, the first on `centre.y`, LINE apart (FUN_00190ce8: FUN_00190920's advance is the line
## height FUN_00190990 sets, 20): the quads of each line.
func centred_lines(text: String, centre: Vector2, scale := Vector2.ONE, prop := true) -> Array:
	var out := []
	var y := centre.y
	for l in text.split("\n"):
		out.append(centred(l, Vector2(centre.x, y), scale, prop).quads)
		y += LINE
	return out


## Draws `centred_lines`, a line at a time (each line its own FUN_00138658 call: its black copies under its glyphs).
func draw_centred(ci: CanvasItem, text: String, centre: Vector2, colour := DEFAULT_COLOUR, scale := Vector2.ONE,
		prop := true) -> void:
	for quads in centred_lines(text, centre, scale, prop):
		draw_glyphs(ci, quads, colour, scale)
