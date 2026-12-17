extends SceneTree
## Tests of remake/engine/roster.gd (Roster: the roster rows and the slot functions of the game, docs/04 2.2 / 2.2.1).
##
##   godot --headless --path remake --script res://tests/test_roster.gd
##
## The rows against docs/data/characters.csv (ids, the CHAR / WEAP / KH11 slot ranges, the alt-voice flag, the home stage;
## skipped when the docs folder is not beside the project), the names through the text bank (a bank of the test's own; the real
## one's only by their shape: the sources hold no names, docs/08 section 2), the CHAR / WEAP / KH11 slot formulas (sc3_char_pkg_slot,
## sc3_weapon_pkg_slot, sc3_motion_slot with its remap), the variant counts, the costume / colour split of k and the random pool.
## The weapon counts of the game's weapon table (B03 0x455588) and the stage grid's codes and text ids (the records at B03
## 0x4d2da8) are checked against the image with SC3_B03_IMAGE (work/ghidra/b03/sc3game_B03.bin).
## Regression: the KH11 packs of the roster entries after Hwang (Xianghua = 629, not 608 + 2 k) and Abyss / Night Terror, which
## play Zasalamel's and Nightmare's packs (the KH10 files of their own rows are never loaded).

var failures := 0


func _initialize() -> void:
	_rows_checks()
	_slot_checks()
	_variant_checks()
	_pool_checks()
	_pick_checks()
	_weapon_checks()
	_grid_checks()
	_csv_checks()
	_weapon_table_image()
	_grid_image()
	_name_checks()
	_capture_identity()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _rows_checks() -> void:
	check(Roster.count() == 30, "30 roster rows")
	var seen := {}
	for r in Roster.count():
		var id := Roster.id_of(r)
		check(not seen.has(id) and Roster.row_of(id) == r, "row %d: id %d unique and found again" % [r, id])
		seen[id] = true
		check(Roster.char_slot(id, 0) == 8 + 6 * r, "row %d: half A starts at 8 + 6 r" % r)
		check(Roster.weapon_slot(id, 0) == 368 + 8 * r and Roster.weapon_slot(id, 7) == 375 + 8 * r, "row %d: weapons 368 + 8 r .. +7" % r)
	check(Roster.weapon_slot(2, 8) == -1 and Roster.weapon_slot(2, -1) == -1 and Roster.weapon_slot(99, 0) == -1, "a weapon index outside 0 .. 7 names no package")
	check(Roster.variant_of_slot(8) == 0 and Roster.variant_of_slot(13) == 5 and Roster.variant_of_slot(190) == 2 and Roster.variant_of_slot(367) == 5, "variant of a slot, either voice half")
	check(Roster.id_of(0) == 1 and Roster.id_of(8) == 9 and Roster.id_of(9) == 11 and Roster.id_of(29) == 48, "ids skip 10 and 16")
	check(Roster.row_of(10) == -1 and Roster.row_of(0x18) == -1 and Roster.char_slot(10, 0) == -1, "an id outside the roster has no row")
	check(Roster.home_stage(1) == 6 and Roster.home_stage(14) == 10 and Roster.home_stage(0x24) == 2, "home stages (Lizardman's flag bit stripped)")


func _slot_checks() -> void:
	check(Roster.char_slot(1, 0) == 8 and Roster.char_slot(1, 5) == 13, "Mitsurugi 8 .. 13")
	check(Roster.char_slot(1, 6) == 8 and Roster.char_slot(1, 99) == 8, "k above 5 -> the first variant")
	check(Roster.char_slot(1, 0, true) == 188 and Roster.char_slot(1, 3, true) == 191, "voice B = +180")
	check(Roster.char_slot(5, 0, true) == 32 and Roster.char_slot(0xe, 2, true) == 82, "Voldo / Lizardman have no half B: voice B stays on half A")
	check(Roster.char_slot(0x27, 0, true) == 176 and Roster.char_slot(0x13, 0, true) == 104, "Night Terror / Inferno too")
	check(Roster.char_slot(0x13, 3) == 105 and Roster.char_slot(0x27, 9) == 176, "the variant limit clamps k (Inferno 1), k above 5 resets it")
	check(Roster.kh11_slot(1) == 608 and Roster.kh11_slot(0xd) == 629 and Roster.kh11_slot(0xe) == 631, "KH11 slots: Xianghua 629, Lizardman 631")
	check(Roster.kh11_slot(0x30) == 662 and Roster.kh11_slot(9) == 624 and Roster.kh11_slot(0x1e) == 651, "Amy 662, Hwang 624, Li Long 651")
	check(Roster.resource_id(0x26) == 0x24 and Roster.resource_id(0x27) == 0x11 and Roster.resource_id(1) == 1, "the resource remap")
	check(Roster.kh11_slot(0x26) == 656 and Roster.kh11_slot(0x27) == 635, "Abyss plays Zasalamel's pack, Night Terror Nightmare's")
	check(Roster.kh11_slot(0x28) == -1 and Roster.kh11_slot(0x25) == 658, "0x28 maps to 0x54, which has no row; Olcadan's own row is 658")
	check(Roster.pack_of(0) == 608 and Roster.pack_of(11) == 629 and Roster.pack_of(12) == 631, "packs of the entries")
	check(Roster.pack_of(26) == 0 and Roster.pack_of(-1) == 0 and Roster.pack_of(30) == 0, "no pack: Olcadan (the random id), outside the roster")
	check(Roster.pack_of(27) == 656 and Roster.pack_of(28) == 635, "Abyss and Night Terror play the packs of Zasalamel and Nightmare")
	check(Roster.has_alt_voice(1) and not Roster.has_alt_voice(5) and not Roster.has_alt_voice(0x13) and not Roster.has_alt_voice(0x27), "alt voices")


func _variant_checks() -> void:
	check(Roster.variant_word(1, 25) == 25 and Roster.variant_word(1, 26) == 26 and Roster.variant_word(1, 99) == 26 and Roster.variant_word(0x27, 25) == 4,
			"the setter keeps k up to the fighter's limit (26; Night Terror 4), although the select and the CHAR slot stop at 5")
	check(Roster.char_slot(1, 25) == 8 and Roster.default_weapon(1, 25) == 1 and Roster.default_weapon(1, 24) == 0, "k above 5: the first CHAR slot, w = k & 1")
	check(Roster.variants(1) == 6 and Roster.variants(0x13) == 1 and Roster.variants(0x27) == 4 and Roster.variants(99) == 0, "variant counts")
	for k in 6:
		check(Roster.variant_of(Roster.costume_of(k), Roster.colour_of(k)) == k, "k %d splits into costume and colour and back" % k)
	check(Roster.costume_of(0) == 0 and Roster.costume_of(1) == 1 and Roster.colour_of(5) == 2 and Roster.colour_of(1) == 0, "costume = k & 1, colour = k >> 1")
	check(Roster.default_weapon(1, 0) == 0 and Roster.default_weapon(1, 3) == 1 and Roster.default_weapon(1, 4) == 0, "the default weapon is the costume's")
	check(Roster.default_weapon(Roster.RANDOM_ID, 2) == 7 and Roster.is_random(0x25) and not Roster.is_random(0x24), "Olcadan: the random id with weapon 7")


func _pool_checks() -> void:
	var pool: Array = Roster.RANDOM_POOL
	check(pool.size() == 26, "26 ids to pick from")
	for id in pool:
		check(Roster.row_of(id) >= 0, "pool id %d is a roster fighter" % id)
	for id in [0x13, 0x25, 0x26, 0x27]:
		check(not pool.has(id), "id %d is not picked at random" % id)
	check(pool.has(0x30) and pool.has(0x24) and pool.has(1), "Amy, Zasalamel and Mitsurugi are")


## The random-fighter pick (FUN_001a1568) and the mirror match's variant (FUN_001e87b8) with scripted draws.
func _pick_checks() -> void:
	var counters := PackedByteArray()
	counters.resize(0xf0)
	var draws := [0.5 / 49.0, 1.5 / 49.0, 0.0]      # id 0: not in the pool (no second draw); id 1, counter 0 <= draw 0: taken
	var rand := func(): return draws.pop_front()
	check(Roster.pick_random(counters, rand) == 1 and counters[1] == 10, "the pick takes a pool id and sets its counter to 10")
	counters[2] = 4
	draws.assign([2.5 / 49.0, 0.5])                  # id 2: its counter is 3 after the decrement, the draw int(0.5 * 6) = 3: taken
	check(Roster.pick_random(counters, rand) == 2 and counters[2] == 10 and counters[1] == 9, "the counters lose one per pick; a counter not above the draw is taken")
	counters.fill(9)
	counters[5] = 0
	draws.assign([3.5 / 49.0, 0.99, 5.5 / 49.0, 0.0])    # id 3: counter 8 > draw 5: skipped; id 5: taken
	check(Roster.pick_random(counters, rand) == 5, "a recently picked id is skipped")
	check(Roster.other_variant(0x13, 0x13, 0, func(): return 5) == 0 and Roster.other_variant(0x26, 0x26, 0, func(): return 5) == 0, "Inferno / Abyss: 0")
	var ints := [3, 4]
	var rint := func(): return ints.pop_front()
	check(Roster.other_variant(1, 1, 3, rint) == 4, "the mirror match skips the other's variant")
	check(Roster.other_variant(1, 2, 3, func(): return 9) == 3, "another fighter: any variant (9 mod 6)")


## docs/data/characters.csv: [roster_idx, fighter_id, voiceA, voiceB, alt voice, weapon, motion, home stage].
func _csv_checks() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../docs/data/characters.csv")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		print("characters.csv checks skipped (no %s)" % path)
		return
	var head := f.get_csv_line()
	var col := {}
	for i in head.size():
		col[head[i]] = i
	var n := 0
	while not f.eof_reached():
		var r := f.get_csv_line()
		if r.size() < head.size() or int(r[col["roster_idx"]]) < 0:
			continue
		n += 1
		var row := int(r[col["roster_idx"]])
		var id := int(r[col["fighter_id"]])
		check(Roster.id_of(row) == id, "row %d is id %d" % [row, id])
		check(Roster.char_slot(id, 0) == int(r[col["a5_char_voiceA"]].split("-")[0]), "id %d: half A" % id)
		check(Roster.char_slot(id, 0, true) == int(r[col["a5_char_voiceB"]].split("-")[0]) or r[col["has_alt_voice"]] == "0", "id %d: half B" % id)
		check(Roster.has_alt_voice(id) == (r[col["has_alt_voice"]] == "1"), "id %d: alt voice flag" % id)
		check(Roster.weapon_slot(id, 0) == int(r[col["a5_weapon"]].split("-")[0]), "id %d: weapon group" % id)
		check(Roster.kh11_slot(id) == int(r[col["a5_motion"]].split("-")[0]) or id in [0x26, 0x27], "id %d: KH11 slot" % id)
		check(Roster.home_stage(id) == (int(r[col["home_stage_id"]]) & 0xff), "id %d: home stage" % id)
	check(n == 30, "30 playable rows in characters.csv, got %d" % n)


## The weapon table: the count per id, Hwang / Inferno / Li Long without a record, and the indices the select offers.
func _weapon_checks() -> void:
	check(Roster.weapon_count(1) == 8 and Roster.weapon_count(0x25) == 8, "main fighters draw from eight weapons")
	check(Roster.weapon_count(0x26) == 2 and Roster.weapon_count(0x27) == 1 and Roster.weapon_count(0x30) == 6, "Abyss 2, Night Terror 1, Amy 6")
	for id in [9, 0x13, 0x1e, 0x99]:
		check(Roster.weapon_count(id) == 0, "id %d has no record" % id)
	check(Roster.weapons_offered(1) == 8 and Roster.weapons_offered(0x30) == 6, "the offered indices follow the count")
	check(Roster.weapons_offered(0x27) == 2 and Roster.weapons_offered(9) == 2 and Roster.weapons_offered(0x13) == 2,
			"never below the two costume weapons (Night Terror's 1, no record)")
	for r in Roster.count():
		check(Roster.weapons_offered(Roster.id_of(r)) <= Roster.WEAPONS, "row %d: at most one group of eight" % r)


## SC3_B03_IMAGE: the records {id, count, 0, 0} from B03 0x455588 on (sorted by id, ended by id 0) against WEAPON_COUNTS.
## The select's grid (docs/04 2.2.2): 30 cells in 10 columns, the holes, RANDOM once, Hwang and Li Long on it and Inferno, Abyss and
## Night Terror not, every roster fighter without a cell is one of those; the neighbour table is a consistent torus (a step right
## is undone by one left, a step down by one up, but for the cells that share a hole's column) and no step enters a hole.
func _grid_checks() -> void:
	check(Roster.GRID.size() == 30 and Roster.GRID_NEIGHBOURS.size() == 30 and Roster.GRID_COLUMNS == 10, "30 cells, 10 columns")
	check(Roster.GRID.count(Roster.GRID_RANDOM) == 1 and Roster.GRID[Roster.GRID_START] == Roster.GRID_RANDOM, "the RANDOM cell is the start cell")
	check(Roster.GRID.count(Roster.GRID_EMPTY) == 2 and Roster.GRID[4] == Roster.GRID_EMPTY and Roster.GRID[5] == Roster.GRID_EMPTY, "two holes: cells 4 and 5")
	check(Roster.cell_of(9) == 29 and Roster.cell_of(0x1e) == 20, "Hwang (cell 29) and Li Long (cell 20) are on the grid")
	for id in [0x13, 0x26, 0x27]:
		check(Roster.cell_of(id) == -1, "fighter %d has no cell" % id)
	var on_grid := 0
	for r in Roster.count():
		var id := Roster.id_of(r)
		if Roster.cell_of(id) >= 0:
			on_grid += 1
			check(Roster.grid_code(Roster.cell_of(id)) == id, "%s: the cell holds its id" % Roster.name_of(id))
		else:
			check([0x13, 0x26, 0x27].has(id), "%s is missing from the grid" % Roster.name_of(id))
	check(on_grid == 27, "27 roster fighters are on the grid (%d)" % on_grid)
	var seen := {}
	for code in Roster.GRID:
		if code < Roster.GRID_RANDOM:
			check(not seen.has(code) and Roster.row_of(code) >= 0, "cell code %d is a roster fighter, once" % code)
			seen[code] = true
	for c in Roster.GRID.size():
		if Roster.GRID[c] == Roster.GRID_EMPTY:
			continue
		for d in 4:
			check(Roster.GRID[Roster.grid_step(c, d)] != Roster.GRID_EMPTY, "cell %d, direction %d: no step into a hole" % [c, d])
		var right := Roster.grid_step(c, Roster.DIR_RIGHT)
		var down := Roster.grid_step(c, Roster.DIR_DOWN)
		check(Roster.grid_step(right, Roster.DIR_LEFT) == c, "cell %d: right then left is back" % c)
		check(Roster.grid_step(down, Roster.DIR_UP) == c, "cell %d: down then up is back" % c)
		check(Roster.grid_step(c, Roster.DIR_LEFT) / 10 == c / 10 and right / 10 == c / 10, "cell %d: left and right stay in the row" % c)
	check(Roster.grid_code(-1) == Roster.GRID_EMPTY and Roster.grid_code(30) == Roster.GRID_EMPTY, "a cell outside the grid is empty")
	# the stage grid shares the geometry: the same holes and RANDOM cell, 27 stage / layout pairs, every home stage among them
	check(Roster.STAGE_GRID.size() == Roster.GRID.size(), "the stage grid has the character grid's 30 cells")
	var pairs := {}
	for c in Roster.STAGE_GRID.size():
		var e := Roster.stage_of_cell(c)
		if Roster.GRID[c] == Roster.GRID_EMPTY:
			check(Roster.STAGE_GRID[c] == Roster.STAGE_EMPTY and e.x < 0, "stage cell %d is a hole" % c)
		elif Roster.GRID[c] == Roster.GRID_RANDOM:
			check(Roster.STAGE_GRID[c] == Roster.GRID_RANDOM and e.x < 0, "stage cell %d is the RANDOM cell" % c)
		else:
			check(e.x >= 1 and e.x < FightStart.STAGE_LAYOUTS.size() and e.y < FightStart.STAGE_LAYOUTS[e.x] and not pairs.has(e), "stage cell %d: stage %s is a stage with that layout, once" % [c, e])
			pairs[e] = true
	check(pairs.size() == 27, "27 stage / layout pairs (%d)" % pairs.size())
	for r in Roster.count():
		check(pairs.has(Vector2i(Roster.home_stage(Roster.id_of(r)), 0)), "%s: the home stage %d is on the stage grid" % [Roster.name_of(Roster.id_of(r)), Roster.home_stage(Roster.id_of(r))])
	# regression: the layout is the code's bits 8 .. 11 (FUN_001e9250), so 0x209 is stage 9 layout 2 (its record's text: Lakeside
	# Coliseum (Day)); bit 9 alone read it as layout 1 and loaded a4 0157 / 0183 instead of 0164 / 0190
	check(Roster.stage_of_cell(20) == Vector2i(9, 2) and Roster.stage_of_cell(28) == Vector2i(10, 2) and Roster.stage_of_cell(22) == Vector2i(9, 0), "Lakeside Coliseum (Day) and the Grand Shrine of Palgaea are layout 2")
	check(Roster.stage_of_code(0x209) == Vector2i(9, 2) and Roster.stage_of_code(0x10) == Vector2i(16, 0), "stage codes: stage | layout << 8")
	check(Roster.stage_text_id(9, 2) == Roster.STAGE_TEXT_IDS[20] and Roster.stage_text_id(9) == Roster.STAGE_TEXT_IDS[22]
			and Roster.stage_text_id(9, 1) == Roster.stage_text_id(9), "the layouts the grid holds name their own record's text")
	check(Roster.stage_text_id(0) == 0 and Roster.stage_text_id(Roster.GRID_RANDOM) == 0 and Roster.stage_text_id(26) == 0,
			"no text off the grid")
	for c in Roster.STAGE_GRID.size():
		var code: int = Roster.STAGE_GRID[c]
		var holds := code != Roster.STAGE_EMPTY and code != Roster.GRID_RANDOM
		check((Roster.STAGE_TEXT_IDS[c] != 0) == holds, "stage cell %d: a text id exactly where it holds a stage" % c)
	# the random stage table (FUN_0026aa50): 30 pairs, every one a stage of the stage grid (its layout-2 pairs are the grid's)
	check(Roster.RANDOM_STAGES.size() == 30, "the random stage table has 30 pairs")
	for p in Roster.RANDOM_STAGES:
		check(pairs.has(Vector2i(p[0], p[1])), "random stage %s is on the stage grid" % [p])


## The names through the text bank: a bank of the test's own (made-up names), then the real one's shape when it is there.
func _name_checks() -> void:
	var fighters := []
	fighters.resize(0x80)
	fighters.fill("")
	fighters[0x13] = "NAME 13"
	fighters[0x30] = "NAME 30"
	var en := []
	en.resize(551)
	en.fill("")
	en[Roster.STAGE_TEXT_IDS[20] - TextBank.ID_BASE] = "TWO"
	en[Roster.STAGE_TEXT_IDS[22] - TextBank.ID_BASE] = "ZERO"
	var ja := en.duplicate()
	ja[Roster.STAGE_TEXT_IDS[22] - TextBank.ID_BASE] = "JA"
	var fake := TextBank.new()
	fake.set_data({"ja": ja, "en": en, "names": {"fighters": fighters}})
	fake.english = false
	var real := TextBank.swap(fake)
	check(Roster.name_of(0x13) == "NAME 13" and Roster.name_of(0x30) == "NAME 30", "the bank's names by fighter id")
	check(Roster.name_of(1) == "FIGHTER 1" and Roster.name_of(99) == "FIGHTER 99", "FIGHTER <id> for an id the bank does not name")
	check(Roster.stage_name(9, 2) == "TWO" and Roster.stage_name(9) == "ZERO" and Roster.stage_name(9, 1) == "ZERO",
			"stage names: the record's text of the layout, in English whatever the bank's language")
	check(Roster.stage_name(0) == "stage 0", "a stage off the grid: stage <id>")
	check(SelectView2D.stage_text(9, 0) == "JA" and SelectView2D.stage_text(9, 2) == "TWO",
			"the select's stage name (STGNAME): the record's text in the bank's language")
	fake.english = true
	check(SelectView2D.stage_text(9, 0) == "ZERO", "an English bank: the English text")
	TextBank.swap(TextBank.new())                         # no bank at all (a clone without assets)
	check(Roster.name_of(0x13) == "FIGHTER 19" and Roster.stage_name(9) == "stage 9", "without the bank: the fallbacks")
	TextBank.swap(real)
	if not real.ok:
		print("real names skipped (no %s)" % TextBank.PATH)
		return
	for r in Roster.count():                              # the executable's names: every roster entry has one, in capitals
		var n := Roster.name_of(Roster.id_of(r))
		check(n.strip_edges() != "" and not n.begins_with("FIGHTER") and n == n.to_upper(), "roster row %d: a name in capitals" % r)
	for c in Roster.STAGE_GRID.size():
		var e := Roster.stage_of_cell(c)
		if e.x > 0:
			check(not Roster.stage_name(e.x, e.y).begins_with("stage"), "stage cell %d: a name" % c)


## SC3_B03_IMAGE: the grid and its neighbour table against the image (records at 0x4d2c40, 12 bytes, the code is the u16 at +2;
## the table at 0x4d2bc8, 4 bytes a cell).
func _grid_image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "":
		print("grid image check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	for c in 30:
		var at := 0x4d2c40 - 0x100000 + 12 * c
		check(img.decode_u16(at + 2) == Roster.GRID[c], "cell %d: code %x, image %x" % [c, Roster.GRID[c], img.decode_u16(at + 2)])
		check(img.decode_u16(at + 6) == 0, "cell %d: the condition word is 0 (FUN_0026a260 leaves the record alone)" % c)
		for d in 4:
			check(img.decode_u8(0x4d2bc8 - 0x100000 + 4 * c + d) == Roster.GRID_NEIGHBOURS[c][d], "cell %d, direction %d: the neighbour table" % [c, d])
		var st := img.decode_u32(0x4d2da8 - 0x100000 + 12 * c) >> 16               # the stage grid: the high half of the record's first word
		check(st == Roster.STAGE_GRID[c] or (st == 0xff and Roster.STAGE_GRID[c] == Roster.STAGE_EMPTY), "stage cell %d: %x, image %x" % [c, Roster.STAGE_GRID[c], st])
		var tid := img.decode_u32(0x4d2da8 - 0x100000 + 12 * c + 8)              # the record's +8: the stage name's text id
		check(tid == Roster.STAGE_TEXT_IDS[c], "stage cell %d: text id %x, image %x" % [c, Roster.STAGE_TEXT_IDS[c], tid])
	for i in Roster.RANDOM_STAGES.size():                                     # the random stage table: (stage id, layout) bytes
		var at := 0x455450 - 0x100000 + 2 * i
		var p := [img.decode_u8(at), img.decode_u8(at + 1)]
		check(p == Roster.RANDOM_STAGES[i], "random stage %d: %s, image %s" % [i, Roster.RANDOM_STAGES[i], p])
	for i in Roster.RANDOM_STAGE_HISTORY:                                     # the history starts empty: 0x00ff
		check(img.decode_u16(0x455448 - 0x100000 + 2 * i) == Roster.RANDOM_STAGE_NONE, "the random stage history starts at 0xff")


func _weapon_table_image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "":
		print("weapon table check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	var at := 0x455588 - 0x100000
	var rec := {}
	while img.decode_u16(at) != 0:
		check(img.decode_u16(at + 4) == 0 and img.decode_u16(at + 6) == 0, "record %d: the two spare words are 0" % img.decode_u16(at))
		rec[img.decode_u16(at)] = img.decode_u16(at + 2)
		at += 8
	check(rec.size() == 47, "47 records, got %d" % rec.size())
	for r in Roster.count():
		var id := Roster.id_of(r)
		check(Roster.weapon_count(id) == int(rec.get(id, 0)), "%s: weapon count %d, table %s" % [Roster.name_of(id), Roster.weapon_count(id), rec.get(id, "none")])
	for id in Roster.WEAPON_COUNTS:
		check(rec.has(id), "id %d is in the table" % id)


## SC3_MOTION_CAPTURE (a tools/motion_capture.py json with bout sets): the identity words (+0x2320 id, +0x2322 / +0x2324 / +0x2326
## resource id, +0x232a / +0x232c CHAR source, +0x232e k, +0x235a / +0x235c w) of every settled fighter SETTLE frames into each
## captured bout against the rules of docs/04 2.2.1: a fighter's resources, source and id are one id (Roster.char_slot, FUN_001d5fa8),
## k is the variant word of Roster.variant_word below 6, w is 0 .. 7; Olcadan (0x25) keeps its own id as the source and carries a
## fighter of the random pool (FUN_001a1568) as the resource id, with w = 7.  A fighter whose bout is still loading (the old bout's
## resources under the new id) is not settled and is skipped.
const SETTLE := 60


func _capture_identity() -> void:
	var path := OS.get_environment("SC3_MOTION_CAPTURE")
	if path == "":
		print("identity capture check skipped (SC3_MOTION_CAPTURE not set)")
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		failures += 1
		print("FAIL: cannot read the capture %s" % path)
		return
	var cap: Dictionary = parsed
	var frames: Array = cap.frames
	if frames.is_empty() or not frames[0].has("set"):
		print("identity capture check skipped (%s has no bout sets)" % path.get_file())
		return
	var first := {}
	var last := {}
	for i in frames.size():
		var s := int(frames[i].set)
		if not first.has(s):
			first[s] = i
		last[s] = i
	var seen := [0, 0, 0]                            # ordinary fighters, Olcadan, skipped
	for s in first:
		var fr: Dictionary = frames[mini(int(first[s]) + SETTLE, int(last[s]))]
		for k in 2:
			var blob := Marshalls.base64_to_raw(fr["p%d" % (k + 1)]).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
			var w := func(off: int) -> int: return _captured_s16(cap.fighter_ranges, blob, off)
			var id: int = w.call(0x2320)
			var res: int = w.call(0x2322)
			var src: int = w.call(0x232c)
			var tag := "%s set %d P%d (id %d, resource %d, source %d)" % [path.get_file(), s, k + 1, id, res, src]
			var words := [w.call(0x2324), w.call(0x2326)]
			var alias: int = w.call(0x232a)
			var kk: int = w.call(0x232e)
			var w1: int = w.call(0x235a)
			var w2: int = w.call(0x235c)
			if id == 0:
				continue
			if id == Roster.RANDOM_ID:
				if src != id or res == id:
					seen[2] += 1
					continue
				seen[1] += 1
				check(Roster.RANDOM_POOL.has(res) and words == [res, res], "%s: Olcadan carries a pool fighter's resources" % tag)
				check(alias == id, "%s: Olcadan's CHAR source alias is his own id" % tag)
				check(w1 == Roster.RANDOM_WEAPON and w2 == Roster.RANDOM_WEAPON, "%s: Olcadan's weapon index is 7 (%d / %d)" % [tag, w1, w2])
			else:
				if res != id or src != id:
					seen[2] += 1
					continue
				seen[0] += 1
				check(words == [id, id] and alias == id, "%s: the resource words and the source alias are the id" % tag)
				check(w1 >= 0 and w1 < Roster.WEAPONS and w2 >= 0 and w2 < Roster.WEAPONS, "%s: weapon index 0 .. 7 (%d / %d)" % [tag, w1, w2])
			check(kk >= 0 and kk < Roster.BLOCK and Roster.variant_word(id, kk) == kk, "%s: k %d is a variant of its fighter" % [tag, kk])
	print("identity words of %s: %d fighters, %d Olcadan, %d still loading" % [path.get_file(), seen[0], seen[1], seen[2]])


## The s16 at fighter offset `off` of a capture's packed fighter ranges (the ranges back to back; 0 outside them).
func _captured_s16(ranges: Array, blob: PackedByteArray, off: int) -> int:
	var pos := 0
	for r in ranges:
		var lo := int(r[0])
		var hi := int(r[1])
		if off >= lo and off + 2 <= hi:
			return blob.decode_s16(pos + off - lo)
		pos += hi - lo
	return 0
