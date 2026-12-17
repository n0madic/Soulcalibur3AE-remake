extends SceneTree
## Tests of remake/engine/rankings.gd (Rankings: the STANDARD, VS, LEGEND MODE and LEGEND CHARACTERS lists of the block 0x469070
## and the character usage counts, docs/03 2.4.1 "The rankings"),
## remake/engine/save_file.gd and remake/engine/name_entry.gd (NameEntry: the ranking name entry FUN_001a2750, its narrator lines
## and its overlay's draws on a synthetic font); with SC3_RANKING_CAPTURE=<tools/ranking_capture.py json> the ranking screen's
## sprites (game/ranking_view.gd: the title frame, the logo, the rows' faces and their children) frame by frame against the game's.
##
##   godot --headless --path remake --script res://tests/test_rankings.gd

const SAVE := "user://test_rankings.bin"

var failures := 0


func _initialize() -> void:
	_defaults()
	_bank_names()
	_places()
	_inserts()
	_legend()
	_characters()
	_usage()
	_storage()
	_entry_intro()
	_entry_typing()
	_entry_repeat()
	_entry_full()
	_entry_end()
	_entry_lines()
	_entry_runs()
	var cap := OS.get_environment("SC3_RANKING_CAPTURE")
	if cap != "":
		_capture(cap)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _defaults() -> void:
	var r := Rankings.new()
	check(r.standard.size() == 10 and r.vs.size() == 10, "ten rows a list")
	check(r.standard[0].name == Rankings.default_name(0) and r.standard[0].id == 0x24 and r.standard[0].m == 20, "STANDARD 1st: id 0x24 20'00\"00")
	check(r.standard[9].name == Rankings.default_name(9) and r.standard[9].id == 0x17 and r.standard[9].m == 29, "STANDARD 10th: id 0x17 29'00\"00")
	check(r.vs[0].wins == 5 and r.vs[4].wins == 3 and r.vs[9].wins == 1 and r.vs[4].name == Rankings.default_name(4), "VS wins 5 .. 1")


## The default rows' names and fighter 2's come from the text bank (the executable's literals); a bank of the test's own, then none.
func _bank_names() -> void:
	var fake := TextBank.new()
	var fighters := []
	fighters.resize(0x80)
	fighters.fill("")
	fighters[2] = "NAME 2"
	var defaults := range(10).map(func(i: int) -> String: return "ROW %d" % i)
	fake.set_data({"ja": [], "en": [], "names": {"fighters": fighters, "rank_defaults": defaults, "mina": "LITERAL 2"}})
	var real := TextBank.swap(fake)
	var r := Rankings.new()
	check(r.standard[0].name == "ROW 0" and r.vs[9].name == "ROW 9" and r.legend[4].name == "ROW 4", "the reset's names: the bank's literals")
	check(NameEntry.mina_name() == "LITERAL 2" and r.characters[19].name == "LITERAL 2" and Roster.name_of(2) == "NAME 2",
			"fighter 2: its own literal, not its profile name")
	TextBank.swap(TextBank.new())
	r = Rankings.new()
	check(r.standard[0].name == "FIGHTER 36" and NameEntry.mina_name() == "FIGHTER 2", "without the bank: the fighters' fallbacks")
	TextBank.swap(real)
	if real.ok:
		for i in 10:
			check(Rankings.default_name(i) == Roster.name_of(Rankings.DEFAULT_IDS[i]), "default row %d: its fighter's name in capitals" % i)


func _places() -> void:
	var r := Rankings.new()
	check(r.standard_place(0) == 0, "any fast time is first")
	check(r.standard_place(20 * 6000) == 0, "an equal time goes before the row")
	check(r.standard_place(20 * 6000 + 1) == 1, "a hundredth slower: second")
	check(r.standard_place(29 * 6000) == 9 and r.standard_place(29 * 6000 + 1) == Rankings.NOT_RANKED, "after the tenth: no place")
	check(r.vs_place(5) == 0 and r.vs_place(4) == 1 and r.vs_place(1) == 7, "VS: the first row with no more wins")
	check(r.vs_place(0) == Rankings.NOT_RANKED, "no wins: no VS place")


func _inserts() -> void:
	var r := Rankings.new()
	var at := r.insert_standard({"id": 6, "k": 3, "m": 21, "s": 30, "cs": 5, "name": "NEW NAME  "})
	check(at == 2 and r.standard[2].id == 6 and r.standard[2].k == 3 and r.standard[2].cs == 5, "inserted at its place")
	check(r.standard[3].name == Rankings.default_name(2) and r.standard[9].name == Rankings.default_name(8) and r.standard.size() == 10, "the rest shifted, the tenth out")
	check(r.insert_standard({"id": 1, "k": 0, "m": 40, "s": 0, "cs": 0, "name": "SLOW"}) == Rankings.NOT_RANKED, "too slow: nothing")
	check(r.standard[9].name == Rankings.default_name(8), "unchanged")
	at = r.insert_vs({"wins": 4, "id": 9, "k": 1, "name": "ABCDEFGHIJKL"})
	check(at == 1 and r.vs[1].name == "ABCDEFGHIJ" and r.vs[2].name == Rankings.default_name(1) and r.vs[9].name == Rankings.default_name(8), "VS insert, ten characters")


func _legend() -> void:
	var r := Rankings.new()
	check(r.legend.size() == 10 and r.legend[0].value == 10000 and r.legend[0].id == 0x24 and r.legend[0].lv == 10
			and r.legend[9].value == 1000 and r.legend[9].lv == 1 and r.legend[9].name == Rankings.default_name(9), "LEGEND MODE: 10000 .. 1000, Lv 10 .. 1")
	check(r.legend_place(10000) == 0 and r.legend_place(9999) == 1 and r.legend_place(1000) == 9 and r.legend_place(999) == Rankings.NOT_RANKED,
			"FUN_002ba6d0: the first row not above the value")
	var at := r.insert_legend({"value": 9500, "id": 6, "k": 3, "name": "ABCDEFGHIJKL"})
	check(at == 1 and r.legend[1].lv == Legend.level(9500) and r.legend[1].name == "ABCDEFGHIJ" and r.legend[2].name == Rankings.default_name(1)
			and r.legend[9].name == Rankings.default_name(8), "FUN_002ba970: inserted with its level, the tenth out")


func _characters() -> void:
	var r := Rankings.new()
	check(r.characters.size() == 27 and r.characters[0].id == 36 and r.characters[0].lv == 40 and r.characters[0].exp == Legend.level_exp(40)
			and r.characters[19].name == NameEntry.mina_name() and r.characters[26].id == 14 and r.characters[26].lv == 14,
			"FUN_002ba3c8: the roster order, Lv 40 .. 14 with their EXP, fighter 2's literal")
	var t := LegendTable.new()
	r.rebuild_characters(t)
	var sorted := true
	for i in 26:
		sorted = sorted and r.characters[i].exp >= r.characters[i + 1].exp
	check(sorted and r.characters[0].id == 37 and r.characters[0].exp == 192000 and r.characters[1].id == 36
			and r.characters[0].name == t.record_of(37).name, "FUN_002baa88: the Legend records by EXP")
	t.record_of(1).exp = 192000                         # a tie with the first: it keeps its place after it
	r.rebuild_characters(t)
	check(r.characters[0].id == 37 and r.characters[1].id == 1, "a tie keeps the order the list had")


func _usage() -> void:
	var r := Rankings.new()
	for i in 3:
		r.book_usage(1, 2)
	r.book_usage(36, 0)
	r.book_usage(-1, 4)
	r.book_usage(99, 0)
	check(r.usage[6 * 6 + 2] == 3 and r.usage[0] == 1 and r.usage[27 * 6 + 4] == 1, "FUN_0026bb68: roster place x 6 + k, RANDOM the last row")
	check(r.usage_row(0) == {"id": 1, "k": 2, "rate": 75.0} and r.usage_row(1) == {"id": 36, "k": 0, "rate": 25.0}
			and r.usage_row(2).id == 35 and r.usage_row(2).rate == 0.0, "FUN_0026c3b0: by share (RANDOM not counted), ties in roster order")
	r.usage[0] = Rankings.USAGE_MAX
	r.book_usage(36, 0)
	check(r.usage[0] == Rankings.USAGE_MAX, "at most 0xff00")
	var none := Rankings.new()
	check(none.usage_row(0) == {"id": 36, "k": 0, "rate": 0.0} and none.usage_row(26).id == 14, "no picks: 0 for all, roster order [L]")


func _storage() -> void:
	var r := Rankings.new()
	r.insert_standard({"id": 0x13, "k": 1, "m": 3, "s": 59, "cs": 99, "name": "AB-C \u000f    "})
	r.insert_vs({"wins": 300, "id": 2, "k": 5, "name": "MINA"})
	r.insert_legend({"value": 123456, "id": 7, "k": 1, "name": "EXP"})
	r.rebuild_characters(LegendTable.new())
	r.book_usage(3, 5)
	var b := r.to_bytes()
	check(b.size() == Rankings.BLOCK_SIZE and b[0] == 0x13 and b[2] == 3 and b[3] == 59 and b[4] == 99, "STANDARD row bytes")
	check(b.decode_u16(160) == 300 and b[162] == 2 and b[163] == 5 and b[164] == "M".unicode_at(0), "VS row bytes")
	var u := Rankings.new()
	check(u.from_bytes(b) and u.to_bytes() == b and u.standard[0].name == "AB-C \u000f    " and u.vs[0].wins == 300
			and u.legend[0].value == 123456 and u.legend[0].lv == Legend.level(123456) and u.characters[0].id == 37
			and u.usage[7 * 6 + 5] == 1, "bytes round trip")
	check(r.save(SAVE) and not FileAccess.file_exists(SAVE + ".tmp"), "saved")
	var v := Rankings.new()
	check(v.load_from(SAVE) and v.to_bytes() == b, "and loaded")
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_32(0x12345678)
	f.close()
	check(not v.load_from(SAVE) and v.to_bytes() == Rankings.new().to_bytes(), "a foreign file: the defaults")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	check(not v.load_from(SAVE) and v.standard[0].name == Rankings.default_name(0), "a missing file too")


## An entry armed for STANDARD place `p` and run through its intro.
func _armed(p := 0, mask := NameEntry.MASK_MODE) -> NameEntry:
	var e := NameEntry.new()
	e.arm(mask, p, 1)
	while e.state == NameEntry.INTRO:
		e.step(0, 0)
	return e


## Presses `bits` for one frame (then a frame released).
func _press(e: NameEntry, bits: int) -> bool:
	var t := e.step(bits, bits)
	e.step(0, 0)
	return t


func _entry_intro() -> void:
	var e := NameEntry.new()
	e.arm(NameEntry.MASK_MODE | NameEntry.MASK_VS, 12, 1)
	check(e.active() and e.place == 9 and e.state == NameEntry.INTRO and e.seconds == 60, "armed: place min(12, 9)")
	var seen := []
	var frames := 0
	while e.state == NameEntry.INTRO:
		var t := e.banner()
		if t != "" and (seen.is_empty() or seen[-1] != t):
			seen.append(t)
		e.step(0, 0)
		frames += 1
	check(frames == NameEntry.INTRO_LAST + 1, "the intro: frames 0 .. 0x81 (%d)" % frames)
	check(seen == ["ENTER YOUR NAME", "STANDARD RANK IN", "ENTER YOUR NAME", "VS RANK IN"], "both lists' banners %s" % [seen])
	var v := NameEntry.new()
	v.arm(NameEntry.MASK_VS, 0, 1)
	for i in 0x30:
		v.step(0, 0)
	check(v.frame == 0x30 and v.banner() == "VS RANK IN", "VS only: VS RANK IN in the second slot")
	check(e.line().begins_with("10TH  A") and e.line().ends_with("  60"), "the entry line: %s" % e.line())


func _entry_typing() -> void:
	var e := _armed()
	_press(e, NameEntry.PAD_DOWN)                          # A -> B
	check(not _press(e, 0x200), "a button takes B")
	check(e.name == "B" and e.index == NameEntry.FIRST, "B, the cursor back to A")
	_press(e, NameEntry.PAD_UP)                            # A -> _
	_press(e, 0x20)
	check(e.name == "B ", "the space")
	_press(e, NameEntry.PAD_UP)
	_press(e, NameEntry.PAD_UP)                            # below _: END
	check(e.index == NameEntry.END, "below the space: END")
	_press(e, NameEntry.PAD_DOWN)                          # past END: the space
	check(e.index == 0, "past END: the space")
	_press(e, NameEntry.PAD_G)
	check(e.name == "B", "G deletes")
	e.index = NameEntry.DEL
	_press(e, 0x100)
	_press(e, NameEntry.PAD_G)
	check(e.name == "", "DEL deletes, an empty name stays empty")


func _entry_repeat() -> void:
	var e := _armed()
	var at := []
	var last := e.index
	for i in 40:
		e.step(NameEntry.PAD_DOWN if i == 0 else 0, NameEntry.PAD_DOWN)
		if e.index != last:
			at.append(i)
			last = e.index
	check(at == [0, 15, 21, 27, 33, 39], "held down: a step at the press, after 15 frames, then every 6 (%s)" % [at])


func _entry_full() -> void:
	var e := _armed()
	for i in 10:
		_press(e, 0x200)
	check(e.name == "AAAAAAAAAA" and e.index == NameEntry.END, "ten characters, the cursor on END")
	_press(e, NameEntry.PAD_UP)
	check(e.index == NameEntry.DEL, "then DEL")
	_press(e, NameEntry.PAD_UP)
	check(e.index == NameEntry.END, "and only DEL / END")
	_press(e, NameEntry.PAD_DOWN)
	check(e.index == NameEntry.DEL, "past END: DEL")
	_press(e, 0x200)
	check(e.name == "AAAAAAAAA", "DEL taken")


func _entry_end() -> void:
	var e := _armed(3)
	_press(e, 0x200)
	check(e.step(NameEntry.PAD_START, NameEntry.PAD_START), "Start takes the name")
	check(e.state == NameEntry.SHOWN and e.name == "A         " and e.name.length() == 10, "padded to ten: '%s'" % e.name)
	var frames := 1
	while e.active():
		e.step(0, 0)
		frames += 1
	check(frames == NameEntry.SHOWN_LAST + 1 and e.mask == -1, "shown 0xf1 frames, then done (%d)" % frames)
	var t := _armed()
	var frames2 := 0
	var taken := false
	while t.state == NameEntry.ENTRY and frames2 < 5000:
		taken = t.step(0, 0) or taken
		frames2 += 1
	check(taken and t.name == NameEntry._pad(Roster.name_of(1).to_upper()),
		"the count runs out: END with an empty name, which the word filter blocks: the fighter's name '%s'" % t.name)
	check(frames2 == 61 * 61, "after 61 counts of 61 frames (%d)" % frames2)
	var b := _armed()
	b.fighter = 2
	b.blocked = func(_n: String) -> bool: return true
	_press(b, 0x200)
	b.step(NameEntry.PAD_START, NameEntry.PAD_START)
	check(b.name == NameEntry._pad(NameEntry.mina_name()), "a blocked name: fighter 2's literal")
	var c := _armed()
	c.fighter = 6
	c.blocked = func(_n: String) -> bool: return true
	c.step(NameEntry.PAD_START, NameEntry.PAD_START)
	check(c.name == NameEntry._pad(Roster.name_of(6).to_upper()), "else the fighter's name '%s'" % c.name)


## The narrator's lines (FUN_0019f3a0 / f368 / f330 by the side byte): the cursor moved 7 / 10 (1 in the mode select), DEL 9 / 0xc,
## a character or END 8 / 0xb; a frame without a step none; up and down pressed in one frame step down (the second press wins).
func _entry_lines() -> void:
	var got := []
	for sd in 2:
		var e := _armed()
		e.side = sd
		var seq := []
		for bits in [NameEntry.PAD_UP | NameEntry.PAD_DOWN, 0, 0x200, NameEntry.PAD_G, NameEntry.PAD_START]:
			e.step(bits, bits)
			seq.append(e.lines.duplicate())
			e.step(0, 0)
		got.append(seq)
	check(got[0] == [[7], [], [8], [9], [8]] and got[1] == [[10], [], [0xb], [0xc], [0xb]], "the lines by side: %s" % [got])
	var d := _armed()
	d.step(NameEntry.PAD_UP | NameEntry.PAD_DOWN, NameEntry.PAD_UP | NameEntry.PAD_DOWN)
	check(d.index == NameEntry.FIRST + 1, "up and down together: down")
	var m := _armed()
	m.scene = NameEntry.MENU_SCENE
	m.step(NameEntry.PAD_DOWN, NameEntry.PAD_DOWN)
	check(m.lines == [1], "in the mode select the cursor's line is 1")


## A font of 10 x 12 cells, every code at (0, 0) .. (1, 1), advance 10.
static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	var font := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [font, font, font])
	return f


## FUN_001a2750's draw centred on the anchor (140, 16): the intro's label cyan / yellow by frame & 2 while frame & 0x10, the
## entry's line (green place, white name, the cursor red or white by the vsync count & 2, white seconds) over the underline at
## + 2, nothing on the taking frame, the shown name blinking over the underline.
func _entry_runs() -> void:
	var f := _font()
	var at := Vector2(140, 16)
	var col := func(w: int) -> Color: return SysFont.rgbaq(SysFont.word_colour(w), 0)
	var e := NameEntry.new()
	e.arm(NameEntry.MASK_MODE, 0, 1)
	for i in 0x11:                                         # the frames 0 .. 0x10 drawn
		e.step(0, 0)
	var r := e.runs(f, SysFont.State.new(), at, 0)
	check(r.size() == 1 and r[0].modulate == col.call(NameEntry.CYAN) and r[0].quads.size() == "ENTERYOURNAME".length(),
		"the intro at frame 0x10: ENTER YOUR NAME in cyan")
	e.step(0, 0)
	e.step(0, 0)
	r = e.runs(f, SysFont.State.new(), at, 0)
	check(r.size() == 1 and r[0].modulate == col.call(NameEntry.YELLOW), "at frame 0x12 yellow")
	e.step(0, 0)
	check(e.runs(f, SysFont.State.new(), at, 0).size() == 1, "frame 0x13 still shows")
	var g := _armed()
	g.step(0x200, 0x200)                                   # A taken; the cursor shows A
	r = g.runs(f, SysFont.State.new(), at, 0)
	var mods := r.map(func(x: Dictionary) -> Color: return x.modulate)
	check(mods == [col.call(NameEntry.GREEN), col.call(NameEntry.WHITE), col.call(NameEntry.RED), col.call(NameEntry.WHITE),
			col.call(NameEntry.WHITE)], "the line's colours: green, white, red, white, then the underline (%s)" % [mods])
	check(r[0].quads[0][0].position == Vector2(140 - 85 + 10, 10) and r[1].quads[0][0].position.x == 140 - 85 + 40
			and r[4].quads[0][0].position == Vector2(140 - 95 + 50, 12),
		"17 cells centred on 140 (the place's blank skipped), the underline's 19 two pixels lower, under the name")
	r = g.runs(f, SysFont.State.new(), at, NameEntry.CURSOR_BLINK)
	check(r[2].modulate == col.call(NameEntry.WHITE), "the cursor white while the vsync count & 2")
	check(g.step(NameEntry.PAD_START, NameEntry.PAD_START) and g.runs(f, SysFont.State.new(), at, 0).is_empty(),
		"nothing on the frame the name is taken")
	var shown := []
	for i in 0x20:
		g.step(0, 0)
		shown.append(g.runs(f, SysFont.State.new(), at, 0).size())
	check(shown.slice(0, 0xf).all(func(n: int) -> bool: return n == 1) and shown.slice(0xf, 0x1f).all(func(n: int) -> bool: return n == 3)
			and shown[0x1f] == 1,
		"the shown name (frames 1 ..) blinks over its underline while frame & 0x10 (%s)" % [shown])


## The ranking screen against a capture (tools/ranking_capture.py, the attract's ranking scenes): for each page, the view on the
## captured rankings block, stepped to each captured page frame c, and every captured sprite (by its key: the page's frame and logo,
## a row by its index, a row's child by the row, sprite, piece and pack) with the port's of the same key: centre, half size, alpha,
## depth, scale, sprite and, for a row, its flags.
func _capture(path: String) -> void:
	var scenes: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(scenes is Array and not scenes.is_empty(), "the ranking capture %s reads" % path)
	if not scenes is Array:
		return
	var verbose := OS.get_environment("SC3_RANKING_VERBOSE") != ""
	for sc: Dictionary in scenes:
		var rk := Rankings.new()
		var block := PackedByteArray()
		block.append_array(_hex(sc.store))
		block.append_array(_hex(sc.usage))
		check(rk.from_bytes(block), "page %d: the captured rankings block reads" % sc.page)
		var v := RankingView.new(int(sc.page), rk, false)
		var compared := 0
		var bad := 0
		var missing := 0
		for fr: Dictionary in sc.frames:
			var c := int(fr.c)
			if c < 1:
				continue
			while v.frames < c:                     # the task system adds +0x28 after the update: the game's c is the port's
				v.tick()                            # `frames` after the tick that used c - 1
			var port := _port_keys(v)
			var game := _game_keys(fr)
			for key: String in game:
				if not port.has(key):
					missing += 1
					if verbose and missing <= 10:
						print("  page %d c %d: %s not in the port" % [sc.page, c, key])
					continue
				var diff := _sprite_diff(game[key], port[key])
				compared += 1
				if diff != "":
					bad += 1
					if verbose and bad <= 20:
						print("  page %d c %d %s: %s" % [sc.page, c, key, diff])
			for key: String in port:
				if not game.has(key) and int(port[key].frames) > 2:
					missing += 1
					if verbose and missing <= 10:
						print("  page %d c %d: the port's %s not in the game" % [sc.page, c, key])
		print("page %d: %d frames, %d sprite states compared, %d differ, %d unmatched" % [sc.page, sc.frames.size(), compared,
				bad, missing])
		check(compared > 0, "page %d: sprites compared" % sc.page)
		check(bad == 0 and missing == 0, "page %d: the ranking screen's sprites equal the game's (%d differ, %d unmatched)" % [
				sc.page, bad, missing])
		v.free()


static func _hex(s: String) -> PackedByteArray:
	return s.hex_decode()


## The port's sprites by key.
func _port_keys(v: RankingView) -> Dictionary:
	var out := {}
	for s: RankingView.Spr in v.sprites:
		var key := ""
		if s.parent == null:
			key = "row:%d" % s.idx if s.row else "page:%d" % s.tex
		else:
			key = "child:%d:%d:%d:%d" % [s.parent.idx, s.tex, s.piece, int(s.hud)]
		out[key] = s
	return out


## The captured sprites by key ([parent, frames, dead, blend, chunk, sprite, cx, cy, alpha, hx, hy, depth, sx, sy, piece, row,
## flags, id, rate], tools/ranking_capture.decode_sprite).
func _game_keys(fr: Dictionary) -> Dictionary:
	var task := int(fr.task)
	var rows := {}
	for a: String in fr.sprites:
		var d: Array = fr.sprites[a]
		if int(d[0]) == task and int(d[5]) != RankingView.FRAME[0] and int(d[5]) != RankingView.LOGO[0]:
			rows[a.hex_to_int()] = d
	var out := {}
	for a: String in fr.sprites:
		var d: Array = fr.sprites[a]
		if int(d[2]) != 0:
			continue
		var parent := int(d[0])
		var key := ""
		if parent == task:
			key = "row:%d" % int(d[15]) if rows.has(a.hex_to_int()) else "page:%d" % int(d[5])
		elif rows.has(parent):
			var r: Array = rows[parent]
			key = "child:%d:%d:%d:%d" % [int(r[15]), int(d[5]), int(d[14]), int(int(d[4]) != int(r[4]))]
		else:
			continue
		out[key] = d
	return out


static func _sprite_diff(d: Array, s: RankingView.Spr) -> String:
	var out := []
	if not is_equal_approx(float(d[6]), s.centre.x) or not is_equal_approx(float(d[7]), s.centre.y):
		out.append("centre (%s, %s) vs (%s, %s)" % [d[6], d[7], s.centre.x, s.centre.y])
	if float(d[9]) != s.half.x or float(d[10]) != s.half.y:
		out.append("half (%s, %s) vs %s" % [d[9], d[10], s.half])
	if int(d[8]) != s.alpha:
		out.append("alpha %d vs %d" % [int(d[8]), s.alpha])
	if not is_equal_approx(float(d[11]), s.depth):
		out.append("depth %s vs %s" % [d[11], s.depth])
	if not is_equal_approx(float(d[12]), s.scale.x) or not is_equal_approx(float(d[13]), s.scale.y):
		out.append("scale (%s, %s) vs %s" % [d[12], d[13], s.scale])
	if s.row and int(d[16]) != s.flags:
		out.append("flags 0x%x vs 0x%x" % [int(d[16]), s.flags])
	if int(d[5]) != s.tex:                         # a row's face (FUN_00284628 on the page's list), the others by their key
		out.append("sprite %d vs %d" % [int(d[5]), s.tex])
	return ", ".join(out)
