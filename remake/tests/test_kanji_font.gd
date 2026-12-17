extends SceneTree
## Tests of remake/engine/kanji_font.gd (KanjiFont: the second text engine's font, docs/05 4.3).
##
##   godot --headless --path remake --script res://tests/test_kanji_font.gd
##
## On a synthetic font (the game's code layout: byte c >= 0x20 -> 0x8007 + 8 (c - 0x20), the B03 group bases): the code -> glyph
## index rule (FUN_0013a0d8), the glyph loop (FUN_00138ea8: the metrics' blanks, the 65 % squeeze, the pen's 2 / 3 x scale gaps,
## the space), the EE's rounding toward zero (10 x 0.65f = 6.4999995, + 0.5 truncates to 6), the centring (FUN_00138268), the
## measure (FUN_00191328), the GS modulate, a Japanese text's two-byte codes (TextBank.CODE_BASE + code: unsqueezed), the float
## pen and the '%' conversions (FUN_00139220: vsprintf, the wide digits of `%D` / `%F`, `%i`, `%C`, `%@`, the 96 cells); with
## res://assets/kanji_font.glb (make import) the real font's 'A' and, with text_bank.glb, the English stage names' widths the game
## measured (STAGE_NAME_WIDTHS).

var failures := 0


func _initialize() -> void:
	_index()
	_glyphs()
	_layout()
	_codes()
	_printf()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _font() -> KanjiFont:
	var codes := []
	for c in 256:
		codes.append(0x8007 + 8 * (c - 0x20) if c >= 0x20 and c < 0x80 else 0x90af)
	codes[0x80] = 0xbc37                   # group 7 -> group 4: 425 + 0x786 - 1024 = 1327, page 1's glyph 52
	var metrics := []
	metrics.resize(2601)
	metrics.fill(0)
	metrics[33] = 0x12                     # 'A': 1 blank column left, 2 right -> 18 wide
	metrics[73] = 0x34                     # 'i': 14
	metrics[34] = 0x56                     # 'B': 10
	metrics[1327] = 0x20
	var f := KanjiFont.new()
	f.set_data({size = [1024, 512], cell = 20, columns = 51, page = 1275, metrics = metrics, codes = codes,
			groups = [0, 0, 153, 255, 425], pages = []})
	return f


func _index() -> void:
	var f := _font()
	check(f.ok, "the synthetic font is complete")
	check(f.glyph_index(0x810f) == 33 and f.glyph_index(0x8077) == 14, "group 0: (code >> 3) & 0xfff")
	check(f.glyph_index(0x8007) == -1 and f.glyph_index(0x8807) == -1, "0x8007 / 0x8807: the space")
	check(f.glyph_index(0x90af) == 153 + 0x215 - 0x200 and f.glyph_index(0xa007) == 425 and f.glyph_index(0xf807) == 425 + 0xf00 - 0x400,
			"groups 2, 4 and past 4 from their bases")


func _glyphs() -> void:
	var f := _font()
	var g := f.glyphs("A", Vector2(0, 0))
	var q: Dictionary = g.quads[0]
	check(q.rect == Rect2(0, 0, 13, 21) and q.src == Rect2(33 * 20 + 1 + 1 + 0.5, 1.5, 18, 20) and q.page == 0,
			"'A': 18 texels from column 1 of cell 33, squeezed to int(18 x 0.65 + 0.5) = 12, a quad 1 wider and taller (%s)" % [q])
	check(g.end.x == 14.0, "the pen: 12 + 2 (12 is not below 10)")
	check(f.glyphs("i", Vector2.ZERO).end.x == 12.0, "'i': int(14 x 0.65 + 0.5) = 9, + 3 below 10")
	check(f.glyphs(" ", Vector2.ZERO).end.x == 7.0 and f.glyphs(" ", Vector2.ZERO).quads.is_empty(),
			"the space: int(6.83) = 6, int(6 x 0.65 + 0.5) = 4, + 3, no quad")
	check(f.glyphs("B", Vector2.ZERO).quads[0].rect.size.x == 7.0,
			"mul.s rounds toward zero: 10 x 0.65f = 6.4999995, + 0.5 truncates to 6 (IEEE single and doubles give 7)")
	check(f.glyphs("A", Vector2.ZERO, Vector2.ONE, false).quads[0].src.size.x == 20.0 and f.glyphs("A", Vector2.ZERO, Vector2.ONE, false).end.x == 13.0,
			"fixed pitch: the full 20 texels, int(20 x 0.65 + 0.5) = 13 and no gap")
	var p1: Dictionary = f.glyphs(char(0x80), Vector2.ZERO).quads[0]
	check(p1.page == 1 and p1.src.position == Vector2(20 + 1 + 2 + 0.5, 21.5), "index 1327: page 1, cell 52 (%s)" % [p1])
	var s := f.glyphs("A", Vector2(5, 7), Vector2(0.5, 2))
	check(s.quads[0].rect == Rect2(5, 7, 7, 41) and s.end.x == 12.5,
			"scale (0.5, 2): int(9 x 0.65 + 0.25) = 6, 40 tall; the pen 5 + 6 + 3 x 0.5 = 12.5, not truncated (%s)" % [s])
	check(f.glyphs("A", Vector2(5.75, 0)).quads[0].rect.position.x == 5.75 and f.glyphs("A", Vector2(5.75, 0)).end.x == 19.75,
			"the pen is a float (add.s, no cvt: B03 0x139134 .. 0x139170)")
	# A Japanese glyph code (TextBank.CODE_BASE + code): FUN_0013a0d8 takes the code itself, its width is the advance, unsqueezed.
	var j := f.glyphs(char(TextBank.CODE_BASE + 0x810f) + "A", Vector2.ZERO)
	check(j.quads[0].src == g.quads[0].src and j.quads[0].rect.size.x == 19.0 and j.quads[1].rect.position.x == 20.0,
			"code 0x810f: glyph 33, 18 wide, not squeezed, + 2 (%s)" % [j.quads])
	check(f.glyphs(char(TextBank.CODE_BASE + 0x8007), Vector2.ZERO).end.x == 9.0 and f.glyphs(char(TextBank.CODE_BASE + 0x8007), Vector2.ZERO).quads.is_empty(),
			"the wide space: int(6.83) = 6, unsqueezed, + 3")
	var hj := f.glyphs(char(TextBank.CODE_BASE + 0x810f), Vector2.ZERO, Vector2(0.5, 1))
	check(hj.quads[0].rect.size.x == 10.0 and hj.end.x == 10.5, "scale 0.5: 9 wide, the pen 9 + 3 x 0.5 (%s)" % [hj])
	check(f.glyphs("A".repeat(100), Vector2.ZERO).quads.size() == KanjiFont.MAX_CELLS, "at most 96 cells a line")


func _layout() -> void:
	var f := _font()
	var c := f.centred("A", Vector2(100, 50))
	check(c.quads[0].rect.position == Vector2(93, 40), "centred: 100 - int((14 + 1.25) / 2), 50 - int(21.25 / 2) (%s)" % [c.quads[0]])
	var c2 := f.centred("A", Vector2(100.5, 50.25), Vector2(0.75, 1))
	check(c2.quads[0].rect.position == Vector2(float(int(100.5 - int((c2.end.x + 1.25) * 0.5))), 40),
			"the corners truncated to whole pixels")
	check(f.measure("A\ni") == Vector2(14, 40) and f.line_size("Ai") == Vector2(26, 20), "measure: the widest line, 20 a line")
	var m := KanjiFont.gs_modulate(KanjiFont.DEFAULT_COLOUR)
	check(m.is_equal_approx(Color(0.875, 0.875, 0.875, 1.0)), "0xffe0e0e0 modulates by 0x70 / 0x80, alpha 0x80 (%s)" % m)
	check(is_equal_approx(KanjiFont.gs_modulate(Color8(0, 0, 0, 128)).a, 0.5), "alpha 128 -> 64 / 128")


## FUN_00139220's codes (KanjiFont.pieces): `$I` re-colours the next run, `$P0/` the pitch, `$Q` an icon at (int(pen + 1),
## int(y + scale.y)) moving the pen int(20 x scale + 2), `$$` a dollar, the lines LINE apart.
func _codes() -> void:
	var f := _font()
	var st := KanjiFont.State.new()
	var p := f.pieces("A$I6/A", st)
	var a := f.glyphs("A", Vector2.ZERO)
	check(p.size() == 2 and p[0].colour == KanjiFont.DEFAULT_COLOUR and p[1].colour == Color8(0xff, 0xff, 0x20, 0xff)
			and p[1].quads[0].rect.position.x == a.end.x and st.pen.x == f.glyphs("AA", Vector2.ZERO).end.x,
			"$I6/: the table's yellow for the run after it, the pen running on (%s)" % [p])
	st = KanjiFont.State.new()
	st.pen = Vector2(10, 5)
	st.scale = Vector2(0.5, 2)
	p = f.pieces("$Q58/A", st)
	check(p.size() == 2 and p[0].has("icon") and p[0].icon.code == 58 and p[0].icon.at == Vector2(11, 7)
			and p[1].quads[0].rect.position.x == 10 + int(0.5 * 20 + 2),
			"$Q58/: the icon at (int(10 + 1), int(5 + 2)), the pen on int(0.5 x 20 + 2) (%s)" % [p])
	st = KanjiFont.State.new()
	p = f.pieces("$P0/A", st)
	check(not st.prop and p[0].quads[0].src.size.x == 20.0, "$P0/: fixed pitch")
	st = KanjiFont.State.new()
	check(f.pieces("$$", st)[0].quads.size() == 1 and f.advance("$Q58/", KanjiFont.State.new()) == 22.0,
			"$$ is a character; the advance counts the icon")
	st = KanjiFont.State.new()
	var lp := f.line_pieces("A\n$I6/A", Vector2(3, 4), st)
	check(lp.size() == 2 and lp[1].quads[0].rect.position == Vector2(3, 4 + KanjiFont.LINE), "lines LINE apart (%s)" % [lp])


## FUN_00139220's '%' (KanjiFont._printf): vsprintf's output as characters, the wide digits, the include, the colour, the cell.
func _printf() -> void:
	var f := _font()
	check(KanjiFont.c_format("", "d", -42) == "-42" and KanjiFont.c_format("05", "d", 42) == "00042"
			and KanjiFont.c_format("+", "d", 7) == "+7" and KanjiFont.c_format("-4", "d", 7) == "7   "
			and KanjiFont.c_format(".3", "d", 7) == "007" and KanjiFont.c_format("", "d", 0x80000000) == "-2147483648",
			"vsprintf %d: sign, zero padding, left, precision, 32 bits")
	check(KanjiFont.c_format("", "u", -1) == "4294967295" and KanjiFont.c_format("#", "x", 255) == "0xff"
			and KanjiFont.c_format("04", "X", 0xab) == "00AB" and KanjiFont.c_format("#", "o", 8) == "010",
			"vsprintf %u / %x / %X / %o")
	check(KanjiFont.c_format(".2", "f", 3.14159) == "3.14" and KanjiFont.c_format("", "f", 1.5) == "1.500000"
			and KanjiFont.c_format("6.1", "f", -2.25) == "  -2.2" or KanjiFont.c_format("6.1", "f", -2.25) == "  -2.3",
			"vsprintf %%f (%s)" % KanjiFont.c_format("6.1", "f", -2.25))
	check(KanjiFont.c_format(".0", "f", 2.5) == "2" and KanjiFont.c_format(".0", "f", 3.5) == "4"
			and KanjiFont.c_format("#.0", "f", 3.0) == "3.", "vsprintf %%.0f rounds half to even; '#' keeps the point")
	check(KanjiFont.c_format(".2", "e", 12345.0) == "1.23e+04" and KanjiFont.c_format(".1", "E", 0.000999) == "1.0E-03",
			"vsprintf %%e / %%E (%s, %s)" % [KanjiFont.c_format(".2", "e", 12345.0), KanjiFont.c_format(".1", "E", 0.000999)])
	check(KanjiFont.c_format("5", "s", "ab") == "   ab" and KanjiFont.c_format(".1", "s", "ab") == "a"
			and KanjiFont.c_format("3", "c", 0x41) == "  A" and KanjiFont.c_format("", "c", 0) == "",
			"vsprintf %s / %c (a NUL ends the output)")
	# regression: %c called int() on any argument, a Color (or another non-number) stopped the script
	check(KanjiFont.c_format("", "c", Color.RED) == "" and KanjiFont.c_format("2", "c", "x") == " ",
			"vsprintf %c on a non-number: 0, the NUL")
	# The output goes through the line again with flag 1: its '$' is a character, the run's pen carries on.
	var st := KanjiFont.State.new()
	var p := f.pieces("A%dB", st, [12])
	var plain := f.glyphs("A12B", Vector2.ZERO)
	check(p.size() == 3 and p[1].quads.size() == 2 and p[2].quads[0].rect == plain.quads[3].rect and st.pen.x == plain.end.x,
			"%%d: '12' drawn as characters between the runs (%s)" % [p])
	st = KanjiFont.State.new()
	p = f.pieces("%s", st, ["$I6/"])
	check(p.size() == 1 and p[0].quads.size() == 4 and st.colour == KanjiFont.DEFAULT_COLOUR, "%s: its codes are characters")
	st = KanjiFont.State.new()
	check(f.pieces("%5$", st)[0].quads.size() == 1 and st.pen.x == f.glyphs("    $", Vector2.ZERO).end.x, "%5$: '    $'")
	# %i includes its string with its codes, on the same argument list.
	st = KanjiFont.State.new()
	p = f.pieces("%i#C", st, ["$I6/A#R", 4.0, 0xff0000ff])
	check(p.size() == 1 and p[0].colour == Color8(0xff, 0xff, 0x20, 0xff) and st.pen.x == f.glyphs("A", Vector2.ZERO).end.x + 4.0
			and st.colour == Color8(0xff, 0, 0, 0xff), "%%i: the include's codes, then the list goes on (%s, %s)" % [p, st.colour])
	# %C: a colour of floats as the word, x 256 clamped (FUN_0011ac50).
	st = KanjiFont.State.new()
	f.pieces("%C", st, [Color(0.5, 1.0, 0.25, 0.999)])
	check(st.colour == Color8(128, 255, 64, 255), "%%C: int(x 256) clamped to 255 (%s)" % st.colour)
	# %D / %F: the wide digits (code 0x80 << 8 | c x 4 - 0x39 -> glyph c - 0x20), unsqueezed, the pen + width + 3 / 2 unscaled.
	st = KanjiFont.State.new()
	st.scale = Vector2(0.5, 1)
	p = f.pieces("%D", st, [-1])
	var minus := f._glyph(0x806f, 0.5, true)
	var one := f._glyph(0x808b, 0.5, true)
	check(p.size() == 1 and p[0].quads.size() == 2 and p[0].quads[0].src == minus.src and p[0].quads[1].src == one.src
			and minus.w == 10.5 and p[0].quads[1].rect.position.x == 12.5 and st.pen.x == 25.0,
			"%%D -1: '-' 0x806f and '1' 0x808b at full width (21 x 0.5), + 2 unscaled from 10 on (%s)" % [p])
	st = KanjiFont.State.new()
	p = f.pieces("%.1F", st, [2.5])
	check(p[0].quads.size() == 3 and p[0].quads[1].src == f._glyph(0x8077, 1.0, true).src, "%F: '.' is code 0x8077")
	st = KanjiFont.State.new()
	f.pieces("%3D", st, [7])
	var sp := f._glyph(0x8007, 1.0, true)
	check(sp.w == 6.0 and st.pen.x == 2.0 * (6.0 + 3.0) + 21.0 + 2.0, "%3D: two spaces (code 0x8007, 6 + 3) and '7' (21 + 2)")
	# %@: the cell (pen + 1, y + scale), the pen 20 x scale + 2 on; the text does not move on, so it repeats to the 96th cell.
	st = KanjiFont.State.new()
	st.pen = Vector2(10, 4)
	p = f.pieces("A%@", st, [])
	var cells := p.filter(func(q: Dictionary) -> bool: return q.has("cell"))
	var a := f.glyphs("A", Vector2(10, 4))
	check(cells.size() == KanjiFont.MAX_CELLS - 1 and cells[0].cell == Vector2(a.end.x + 1.0, 5.0)
			and cells[1].cell.x == a.end.x + 23.0 and st.pen.x == a.end.x + 22.0 * (KanjiFont.MAX_CELLS - 1),
			"%%@: 95 cells after 'A', 22 apart (%d, %s)" % [cells.size(), cells.slice(0, 2)])


func _real() -> void:
	if not ResourceLoader.exists(KanjiFont.PATH):
		print("skip: no ", KanjiFont.PATH)
		return
	var f := KanjiFont.shared()
	check(f.ok, "kanji_font.glb loads")
	var q: Dictionary = f.glyphs("A", Vector2.ZERO).quads[0]
	check(q.src == Rect2(662.5, 1.5, 18, 20) and q.rect.size.x == 13.0, "the real 'A' (%s)" % [q])
	var t := f.page(0)
	check(t is CanvasTexture and t.get_size() == Vector2(1024, 512) and (t as CanvasTexture).texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR,
			"page 0: 1024 x 512, bilinear")
	var img: Image = (t as CanvasTexture).diffuse_texture.get_image()
	var a := 0
	for y in 20:
		for x in 18:
			a += 1 if img.get_pixel(662 + x, 1 + y).a > 0.9 else 0
	check(a > 60, "the 'A' cell has opaque texels (%d)" % a)
	_stage_names(f)


## The English stage names' widths as the game measured them (STGNAME +0x8c, FUN_00191328 at scale 1), read in training's stage
## select with the English bank registered (docs/05 4.3 "Checked against the game"): bank index -> width.
const STAGE_NAME_WIDTHS := {381: 178, 384: 131, 389: 205, 390: 292, 392: 253, 393: 321, 395: 163, 397: 335, 398: 128, 399: 286,
	401: 261, 403: 343, 404: 140, 405: 317, 407: 263, 408: 178, 409: 164, 410: 282}


func _stage_names(f: KanjiFont) -> void:
	var tb := TextBank.shared()
	if not tb.ok:
		print("skip: no ", TextBank.PATH)
		return
	var was := tb.english
	tb.english = true
	for i in STAGE_NAME_WIDTHS:
		var w := f.measure(tb.text(TextBank.ID_BASE + i)).x
		check(w == STAGE_NAME_WIDTHS[i], "stage name %d: %s wide, the game %d" % [i, w, STAGE_NAME_WIDTHS[i]])
	tb.english = was
