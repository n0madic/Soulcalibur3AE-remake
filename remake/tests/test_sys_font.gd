extends SceneTree
## Tests of remake/engine/sys_font.gd (SysFont: the game's system fonts, docs/05 4.1).
##
##   godot --headless --path remake --script res://tests/test_sys_font.gd
##
## Without assets: on a synthetic font and synthetic accent and kerning tables (the game's are its executable's) the glyph quads (cell + 1 times the scale from the pen, the source rectangle of the code,
## the proportional pitch's offset and width bytes, a space and a line feed), the measure (the widest line, the lines times the
## cell height), the letter spacing `#M` (after every character, taken off the measure once) `$Q`'s icon advance, `$I`'s colour table (with SC3_B03_IMAGE against the image) and the printf flags and width.  With sys_font.glb (make import): the six fonts and sixteen pages load, the large font's cell, 'A' and 'S'
## where tools/sys_font.py puts them, and the title "SELECT CHARACTER" measured at the proportional pitch; the accent and
## kerning tables load (with SC3_B03_IMAGE they are the image's); the letters with a descender lie lower in the large font alone,
## the capitals' accents higher (FUN_0011e120's shift, `_shift`).

var failures := 0


func _initialize() -> void:
	_synthetic()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A font of 10 x 12 cells: 'A' at (1, 1) .. (12, 14), 'B' at (13, 1), '?' at (25, 1); 'A' (offset 1, width 8), 'B' (0, 11),
## space (0, 4); the other codes at (0, 0) .. (1, 1).
static func _font() -> Dictionary:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	for r in [[0x41, [1, 1, 12, 14], [1, 8]], [0x42, [13, 1, 24, 14], [0, 11]], [0x20, [0, 0, 1, 1], [0, 4]],
			[SysFont.NO_CODE, [25, 1, 36, 14], [0, 9]]]:
		for i in 4:
			rects[r[0] * 4 + i] = r[1][i]
		widths[r[0] * 2] = r[2][0]
		widths[r[0] * 2 + 1] = r[2][1]
	return {cell = [10, 12], rects = rects, widths = widths}


## Accent bases for 0xc0 .. 0xff: 'A' at 0xc0 and 0xc4, 'N' at 0xd1, 'U' at 0xd9, 'c' at 0xc7 and 'Y' at 0xdd (neither kerns),
## 0xe0 'a' (past the kerning's range), none elsewhere.
static func _accent_table() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x100 - SysFont.ACCENT_FIRST)
	for e in [[0xc0, 0x41], [0xc4, 0x41], [0xc7, 0x63], [0xd1, 0x4e], [0xd9, 0x55], [0xdd, 0x59], [0xe0, 0x61]]:
		t[e[0] - SysFont.ACCENT_FIRST] = e[1]
	return t


static func _kern_table() -> PackedByteArray:
	var t := PackedByteArray()
	for i in 26 * SysFont.KERN_ROW:
		t.append((i * 7 + 3) & 0xff)
	return t


func _synthetic() -> void:
	SysFont.set_tables(_accent_table(), _kern_table())
	var f := SysFont.new()
	var font := _font()
	f.set_data([], [font, font, font])
	check(f.ok, "three fonts are enough for the select's texts")
	var q := f.quads("AB", Vector2(100, 50), SysFont.LARGE, false, Vector2.ONE)
	check(q.size() == 2 and q[0][0] == Rect2(100, 50, 11, 13) and q[0][1] == Rect2(1, 1, 11, 13)
			and q[1][0] == Rect2(110, 50, 11, 13) and q[1][1] == Rect2(13, 1, 11, 13), "fixed pitch: cell + 1 quads one cell apart (%s)" % [q])
	q = f.quads("AB", Vector2(100, 50), SysFont.LARGE, true, Vector2(2, 0.5))
	check(q.size() == 2 and q[0][0] == Rect2(98, 50, 22, 6.5) and q[1][0] == Rect2(116, 50, 22, 6.5),
			"proportional: the quad shifted left by the offset byte, the pen moved by the width byte, both scaled (%s)" % [q])
	q = f.quads("A B\nB", Vector2(0, 0), SysFont.LARGE, true, Vector2.ONE)
	check(q.size() == 3 and q[1][0].position == Vector2(12, 0) and q[2][0].position == Vector2(0, 12),
			"a space moves the pen only, a line feed goes back to the line's start one cell lower (%s)" % [q])
	check(f.measure("AB", SysFont.LARGE, false, Vector2.ONE) == Vector2(20, 12), "fixed pitch: two cells wide, one tall")
	check(f.measure("AB", SysFont.LARGE, true, Vector2(2, 0.5)) == Vector2(38, 6), "proportional: the width bytes times the scale")
	check(f.measure("AB\nA", SysFont.LARGE, true, Vector2.ONE) == Vector2(19, 24), "the widest line, two lines tall")
	check(f.quads("é", Vector2.ZERO, SysFont.LARGE, false, Vector2.ONE)[0][1] == Rect2(0, 0, 1, 1)
			and f.quads("Ж", Vector2.ZERO, SysFont.LARGE, false, Vector2.ONE)[0][1] == Rect2(25, 1, 11, 13),
			"Latin-1 codes as bytes (0xe9 its own cell), others as '?'")
	q = f.quads("AB", Vector2(100, 50), SysFont.LARGE, false, Vector2(0.5, 1), -5.0)
	check(q[1][0].position.x == 100 + 5 - 5, "#M: the pen moves by the scaled cell plus the spacing (%s)" % [q])
	check(f.measure("AB", SysFont.LARGE, false, Vector2(0.5, 1), -5.0) == Vector2(10 - 5 - 5 + 5, 12)
			and f.measure("A", SysFont.LARGE, false, Vector2.ONE, -5.0).x == 10.0,
			"#M: the measure adds the spacing after each character and takes it off once (FUN_0011e970)")
	var ms := SysFont.State.new()
	var plain := f.advance(ms, "AB").x
	f.run(ms, "#MAB", [7.0], true)
	check(f.advance(ms, "AB").x == plain and ms.pen.x == SysFont.PEN_X + plain + 7.0,
			"#M belongs to its pass (FUN_0011ea40's local): the next text has none, and a drawn text's pen ends without the last one")
	var st := SysFont.State.new()
	check(f.advance(st, "A$Q27/B").x - f.advance(st, "AB").x == SysFont.ICON + 2.0
			and f.advance(st, "$z0.5/1/A$Q58/").x == 5.0 + SysFont.ICON * 0.5 + 2.0,
			"$Q: an icon moves the pen 20 x the scale + 2 (FUN_0011cb58 case 0x51)")
	var sc := SysFont.State.new()
	f.run(sc, "$I6/A", [], false)
	var yellow := sc.colour
	f.run(sc, "$I99/A", [], false)
	var past := sc.colour
	f.run(sc, "#IA", [17], false)
	check(yellow == Color8(0xff, 0xff, 0x20, 0xff) and past == Color.WHITE and sc.colour == Color8(0xff, 0x08, 0x08, 0xff),
			"$I<n>/ / #I: the colour table 0x392140, beyond 0x17 its first entry (FUN_0011b898) (%s %s %s)" % [yellow, past, sc.colour])
	_printf(f)
	_icons(f)
	_accents(f)
	_shift(f)
	var cc := SysFont.State.new()
	f.run(cc, "%CA", [9], false)
	var indexed := cc.colour
	f.run(cc, "%CA", [Color(0.25, 0.5, 0.75, 1)], false)
	var given := cc.colour
	f.run(cc, "%CA", [0x15], false)
	check(indexed == SysFont.RUNTIME_COLOURS[9] and given == Color(0.25, 0.5, 0.75, 1) and cc.colour == Color.WHITE
			and SysFont.RUNTIME_COLOURS.size() == 0x15 and SysFont.RUNTIME_COLOURS[0] == Color(0, 0, 0, 1),
			"%%C: below 0x15 an index into the runtime table 0x3934e0, else four floats (%s %s %s)" % [indexed, given, cc.colour])
	var img_path := OS.get_environment("SC3_B03_IMAGE")
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := FileAccess.get_file_as_bytes(img_path)
		var bad := []
		for i in SysFont.INDEX_COLOURS.size():
			if img.decode_u32(0x392140 - 0x100000 + 4 * i) != SysFont.INDEX_COLOURS[i]:
				bad.append(i)
		check(bad.is_empty(), "INDEX_COLOURS = the B03 table 0x392140 (%s)" % [bad])
		bad = []
		for i in SysFont.ICON_GLYPHS.size():
			if img[0x393698 - 0x100000 + SysFont.ICON_FIRST + i] != SysFont.ICON_GLYPHS[i]:
				bad.append(i)
		check(bad.is_empty(), "ICON_GLYPHS = the B03 table 0x393698 from 0x18 (%s)" % [bad])
	var none := SysFont.new()
	none.set_data([], [])
	check(not none.ok and none.page(0) == null, "no data: not ok, no pages")
	_no_tables()


## `$Q`'s icons (FUN_00127a60 / FUN_00127c30): icon 58 is the medium font's glyph 0x14 at the pen + 1, centred on the line less the
## scale (y + (12 - 20) / 2 - 1), its scale the text's x (1, 0.8333), before the next letter; an icon below 0x18 draws nothing.
func _icons(f: SysFont) -> void:
	var st := SysFont.State.new()
	st.pen = Vector2(100, 50)
	st.scale = Vector2(0.5, 1)
	var runs := f.run(st, "$Q58/A", [], true)
	var size := Vector2(11, 13) * Vector2(0.5, 1) * SysFont.ICON_SCALE
	check(runs.size() == 2 and runs[0].quads[0][0] == Rect2(Vector2(101, 45), size) and runs[0].quads[0][1] == f.glyph_rect(SysFont.MEDIUM, 0x14)
			and runs[1].quads[0][0].position.x == 100 + 0.5 * SysFont.ICON + 2.0,
			"$Q58/: the glyph 0x14 run at (101, 45), the letter after the icon's advance (%s)" % [runs])
	st = SysFont.State.new()
	check(f.run(st, "$Q6/", [], true).is_empty() and st.pen.x == SysFont.PEN_X + SysFont.ICON + 2.0,
			"$Q6/: a button sprite (not drawn), the advance kept")


## Without tables of the right size: no base letter and no kerning.  Run last of the synthetic checks.
func _no_tables() -> void:
	SysFont.set_tables(PackedByteArray([0x41]), PackedByteArray())
	check(SysFont._accents.is_empty() and SysFont._kern.is_empty(), "a table of another size is none")


## The accent font (the large one) draws a byte 0xc0 .. 0xff as its own glyph and its base letter on the same rectangle
## (FUN_0011e120); the kerning reads an accented 0xc0 .. 0xdf as its base letter 'A' .. 'U' (FUN_001f0770).
func _accents(f: SysFont) -> void:
	var q := f.quads("\u00c0B", Vector2(5, 6), SysFont.LARGE, false, Vector2.ONE)
	check(q.size() == 3 and q[0][1] == f.glyph_rect(SysFont.LARGE, 0xc0) and q[1][0] == q[0][0] and q[1][1] == Rect2(1, 1, 11, 13)
			and q[2][0].position.x == 15.0, "\u00c0 in the large font: its glyph, then 'A' on the same rectangle; the pen once (%s)" % [q])
	check(f.quads("\u00c0", Vector2.ZERO, SysFont.MEDIUM, false, Vector2.ONE).size() == 1, "no second glyph outside the accent font")
	check(f.quads("\u00c3\u00c6", Vector2.ZERO, SysFont.LARGE, false, Vector2.ONE).size() == 2, "\u00c3 / \u00c6: no base letter (0)")
	var letters := [[0xc0, 0x41], [0xc4, 0x41], [0xd1, 0x4e], [0xd9, 0x55], [0xc3, 0xc3], [0xc7, 0xc7], [0xdd, 0xdd], [0xe0, 0xe0],
			[0x41, 0x41]]
	var bad := letters.filter(func(c: Array) -> bool: return SysFont.kern_letter(c[0]) != c[1])
	check(bad.is_empty() and SysFont.kern_pair(0xc0, 0x56) == SysFont.kern_pair(0x41, 0x56) and SysFont.kern_pair(0xe0, 0x56) == -1,
			"FUN_001f0770: 0xc0 .. 0xdf kern as their base letters 'A' .. 'U', the others as themselves (%s)" % [bad])


## Regression (the 'p' of the name entry's SPACE key was drawn on the line as high as a capital): the table DAT_003933e0 moves the
## quads of some letters by the font's shift x the y scale, cut to 1/16 pixel: down in the accent font alone, the accents of the
## capitals up in every font with a shift, their base letter unmoved.  `z` sets the scale of the shift ("0.5" is just below a half, FUN_0011ca28),
## `v` keeps the last one.
func _shift(f: SysFont) -> void:
	f._fonts[SysFont.LARGE].shift = 10.0
	f._fonts[SysFont.MEDIUM].shift = 4.0
	SysFont.set_shifts(PackedByteArray([0xc0]), "B".to_ascii_buffer())
	var ys := func(font: int, sy: float) -> Array:
		return f.quads("AB\u00c0", Vector2(0, 50), font, false, Vector2(1, sy)).map(func(q: Array) -> float: return q[0].position.y)
	check(ys.call(SysFont.LARGE, 1.0) == [50.0, 60.0, 40.0, 50.0], "the large font: B 10 lower, \u00c0's accent 10 higher over its A (%s)" % [ys.call(SysFont.LARGE, 1.0)])
	check(ys.call(SysFont.LARGE, 0.33) == [50.0, 53.25, 46.75, 50.0], "3.3 pixels are 52 sixteenths (%s)" % [ys.call(SysFont.LARGE, 0.33)])
	check(ys.call(SysFont.MEDIUM, 1.0) == [50.0, 50.0, 46.0], "the medium font has no lowered letters (%s)" % [ys.call(SysFont.MEDIUM, 1.0)])
	for c in [["$l#YB", 60.0], ["$l$z1 0.5/#YB", 54.9375], ["$l$z1 0.5/$v1 2/#YB", 54.9375], ["$l$z1 0.5/$l#YB", 60.0], ["$m#YB", 50.0]]:
		var r := f.run(SysFont.State.new(), c[0], [50.0], true)
		check(r.size() == 1 and r[0].quads[0][0].position.y == c[1], "%s: B at y %.2f (%s)" % [c[0], c[1], r])
	SysFont.set_shifts(PackedByteArray(), PackedByteArray())


## FUN_0011cb58's printf flags and width (the mode select panel's "Lv.%3d"): FUN_0011c308 for '%d', FUN_0011c780 for '%s'.
func _printf(f: SysFont) -> void:
	var ints := [[5, 3, 0, "  5"], [42, 5, 1, "00042"], [7, 0, 2, "+7"], [-7, 4, 0, "  -7"], [-7, 4, 1, "-007"], [12345, 3, 0, "V45"],
			[0, 0, 0, "0"], [123, 0, 0, "123"], [9, 1, 0, "9"]]
	var bad := ints.filter(func(c: Array) -> bool: return SysFont.format_int(c[0], c[1], c[2]) != c[3])
	check(bad.is_empty(), "FUN_0011c308: width with the sign, '0' / '+', 'V' for the cut digits (%s)" % [bad])
	var strs := [["AB", 5, 0, "AB   "], ["AB", 5, 2, "   AB"], ["ABCD", 2, 0, "AB"], ["ABCD", 2, 2, "CD"], ["AB", 0, 0, "AB"]]
	bad = strs.filter(func(c: Array) -> bool: return SysFont.format_string(c[0], c[1], c[2]) != c[3])
	check(bad.is_empty(), "FUN_0011c780: left-aligned and cut, '+' right-aligned on the last characters (%s)" % [bad])
	var st := SysFont.State.new()
	check(f.advance(st, "%3d", [5]).x == f.advance(st, "  5").x and f.advance(st, "B%05dA", [42]).x == f.advance(st, "B00042A").x
			and f.advance(st, "%+3s|", ["A"]).x == f.advance(st, "  A|").x and f.advance(st, "#4sB", ["A"]).x == f.advance(st, "A   B").x,
			"the codes carry the flags and width to the letter")
	var runs := f.run(SysFont.State.new(), "A%cB", [0], true)
	check(runs.size() == 1 and runs[0].quads.size() == 1 and f.advance(st, "%cB", [65]).x == f.advance(st, "AB").x
			and f.advance(st, "A%cB", [0]).x == f.advance(st, "A").x,
			"%%c takes a character code; a NUL ends vsprintf's string, so nothing after it is drawn (%s)" % [runs])


func _real() -> void:
	if not ResourceLoader.exists(SysFont.PATH):
		print("sys_font checks skipped (run make import)")
		return
	var f := SysFont.shared()
	check(f.ok and f._fonts.size() == 6 and f._pages.size() == 16, "six fonts and sixteen pages")
	if not f.ok:
		return
	check(SysFont._accents.size() == 64 and SysFont._kern.size() == 26 * SysFont.KERN_ROW,
			"the accent and kerning tables (make assets, make import again after an update)")
	var img_path := OS.get_environment("SC3_B03_IMAGE")
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := FileAccess.get_file_as_bytes(img_path)
		check(img.slice(0x4bcf20 - 0x100000, 0x4bcf20 - 0x100000 + 64) == SysFont._accents, "the accent bases = the B03 table 0x4bcf20")
		check(img.slice(0x4c7478 - 0x100000, 0x4c7478 - 0x100000 + SysFont._kern.size()) == SysFont._kern,
				"the kerning nibbles = the B03 table 0x4c7478")
	check(f._fonts[SysFont.LARGE].cell == Vector2(49, 45), "the large font's cell is 49 x 45")
	check(f._fonts[SysFont.LARGE].shift == 10.0 and f.shift_of(SysFont.LARGE, 0x70, 0.5) == 5.0 and f.shift_of(SysFont.LARGE, 0x53, 1.0) == 0.0
			and f.shift_of(SysFont.MEDIUM, 0x70, 1.0) == 0.0, "the large font's 'p' lies 10 pixels x the scale lower")
	var q := f.quads("AS", Vector2.ZERO, SysFont.LARGE, false, Vector2.ONE)
	check(q[0][1] == Rect2(1, 1, 50, 46) and q[1][1] == Rect2(401, 47, 50, 46), "'A' and 'S' on the sheet (%s)" % [q])
	check(f.measure(" ", SysFont.LARGE, true, Vector2.ONE).x == 16.0, "the large font's space is 16 wide")
	var tex := f.page(7)
	check(tex != null and tex.get_size() == Vector2(512, 896), "the title's palette page is the 512 x 896 sheet")
	var w := f.measure("SELECT CHARACTER", SysFont.LARGE, true, Vector2.ONE).x
	check(w > SelectView2D.TITLE_FIT, "the title is wider than its fit (%f), so it is scaled down" % w)
