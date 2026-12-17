extends SceneTree
## Tests of remake/engine/legend_table.gd and legend_run.gd (the Legend mode's table and run, docs/04 2.2.2 "The Legend record",
## "The run's rules").
##
##   godot --headless --path remake --script res://tests/test_legend_run.gd
##
## Without data: the default table's order and serials, the stable sort, the 40-byte layout, the save file and its fallback, the
## registration, the strengthen / weaken rules (the capture's battle 8: Zasalamel 191 900 -> 204 800, Lv 52, all stats 17), the
## stat passes, the soul-point rows, the EXP levels of the captured run, the pool, the opponents of a seeded run, the change
## each battle's end leads to and the battle-start copy with the resumption's restore (FUN_00301050 / FUN_003011e8).  SC3_B03_IMAGE (work/ghidra/b03/sc3game_B03.bin) also compares the ported tables with the image.

const SAVE := "user://test_legend_table.bin"
const IMAGE_BASE := 0x100000

var failures := 0


func _initialize() -> void:
	_table()
	_layout()
	_save()
	_register()
	_change_rules()
	_passes()
	_run_points()
	_score()
	_opponents()
	_change_kind()
	_backup_restore()
	_ai_rand()
	_image()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## FUN_00301050 at a battle's start and FUN_003011e8 at the resumption: the run record of the battle's start comes back (with the
## human's fighter and variant when they differ), a record battle's table record too (the flags cleared), the battle's rows and
## the port's result of the battle are dropped.
func _backup_restore() -> void:
	var t := LegendTable.new()
	var r := LegendRun.new(t, GameRng.new())
	r.start(1, 0, 36)
	for _i in 4:
		r.next_battle()
	r.opponent_variant()
	r.backup()
	check(r.saved_table.is_empty() and r.flags == 0 and r.saved_record.exp == 0, "battle 4: the run record kept, no table record")
	r.record.exp = 5000
	r.record.stats[0] = 9
	r.rows[3][0] = 100
	r.results = [true, false, true, true]
	r.restore(4)
	check(r.battle == 4 and r.record.exp == 0 and r.record.stats[0] == 1 and r.rows[3][0] == 0 and r.results.size() == 3,
			"the restore: the battle-start record, its rows and result dropped")
	r.record.stats[1] = 7
	check(r.saved_record.stats[1] == 1, "the copy's stats are its own")
	r.next_battle()
	r.opponent_variant()
	r.backup()
	var rec := t.record_of(36)
	var exp: int = rec.exp
	check(r.is_record_battle() and r.saved_table.id == 36 and r.saved_table.exp == exp, "battle 5: the target's record kept")
	rec.exp += 1000
	rec.stats[1] = 99
	r.flags = LegendRun.FLAG_STRENGTHEN
	r.restore(5, 2, 1)
	rec = t.record_of(36)
	check(rec.exp == exp and rec.stats[1] != 99 and r.flags == 0 and r.saved_table.is_empty(), "the table record written back, the flags 0")
	check(r.record.id == 2 and r.record.k == 1, "the human's fighter and variant when they differ")


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _table() -> void:
	var t := LegendTable.new()
	check(t.records.size() == LegendTable.RECORDS, "27 records")
	check(t.records[0].id == 37 and t.records[0].exp == 192000 and t.records[1].id == 36, "sorted by EXP: Olcadan's 192000 first")
	var ok := true
	for i in LegendTable.RECORDS:
		ok = ok and t.records[i].serial == i + 1 and (i == 0 or t.records[i - 1].exp >= t.records[i].exp)
	check(ok and t.serial == 27, "the reset numbers the sorted records 1 .. 27")
	check(t.index_of(99) == 0 and t.index_of(36) == 1 and t.record_of(36).wins == 4, "index_of: 0 for an unknown fighter")
	t.records[5].exp = t.records[4].exp
	var a: Dictionary = t.records[4]
	var b: Dictionary = t.records[5]
	t.sort()
	check(t.records[4] == a and t.records[5] == b, "equal EXPs keep their order (the strict < of FUN_003013d8)")
	t.records[20].exp = 500000
	var top: Dictionary = t.records[20]
	t.sort()
	check(t.records[0] == top, "a record with more EXP bubbles to the top")


func _layout() -> void:
	var t := LegendTable.new()
	var r: Dictionary = t.records[1]
	var b := LegendTable.record_bytes(r)
	check(b.size() == 40 and b[0] == 36 and b[1] == 4 and b.decode_u16(2) == 50 and b.decode_s16(4) == 4 and b[6] == 17 and b[9] == 16,
			"id, variant, Lv, wins, stats at +0 .. +9")
	check(b.decode_u32(0x10) == 191900 and b.decode_u32(0xc) == 2 and b.slice(0x1a, 0x24).get_string_from_ascii() == r.name.substr(0, 10),
			"serial +0xc, EXP +0x10, name +0x1a")
	var blk := t.to_bytes()
	check(blk.size() == LegendTable.BLOCK_SIZE, "the block is 0x438 bytes")
	var u := LegendTable.new()
	u.records[0].exp = 1
	check(u.from_bytes(blk) and u.to_bytes() == blk, "the block reads back")
	var bad := blk.duplicate()
	bad[0] = 99
	check(not u.from_bytes(bad) and u.to_bytes() == blk, "an unknown fighter id refuses the block")


func _save() -> void:
	var t := LegendTable.new()
	t.records[3].wins = 9
	t.next_serial()
	check(t.save(SAVE), "the table saves")
	var u := LegendTable.new()
	check(u.load_from(SAVE) and u.to_bytes() == t.to_bytes() and u.serial == t.serial, "and loads with its serial counter")
	# regression: the save wrote the file in place, so an interrupted write left a short file that reset the whole table; it now
	# writes a temporary file and renames it over the old one (an old file is replaced, no temporary is left)
	t.records[3].wins = 10
	check(t.save(SAVE) and not FileAccess.file_exists(SAVE + ".tmp") and u.load_from(SAVE) and u.records[3].wins == 10,
			"a second save replaces the first through a temporary file")
	check(LegendTable.known(36) and not LegendTable.known(10) and not LegendTable.known(0), "the table's fighters")
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string("not a table")
	f.close()
	var v := LegendTable.new()
	v.records[0].exp = 7
	check(not v.load_from(SAVE) and v.to_bytes() == LegendTable.new().to_bytes(), "a corrupt file resets to the default")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	check(not v.load_from(SAVE) and v.records[0].id == 37, "a missing file too")


func _register() -> void:
	var t := LegendTable.new()
	var run := {"id": 36, "k": 2, "lv": 60, "wins": 0, "stats": PackedByteArray([30, 20, 25, 40]), "serial": 0, "exp": 300000,
		"time": 0, "tag": 5, "name": ""}
	var slot := t.index_of(36)
	var i := t.register(run, "ABCDEFGHIJKL", 1234)
	check(i == slot and t.records[slot].exp == 300000 and t.records[slot].name == "ABCDEFGHIJ", "registered in its fighter's slot")
	t.sort()
	check(t.records[0].id == 36 and t.records[0].name == "ABCDEFGHIJ" and t.records[0].serial == 28, "registered at the top, a new serial")
	check(t.records[0].time == 1234 and t.records[0].tag == 0 and t.records[0].k == 2 and t.records[0].stats[3] == 40, "the run record copied, +0x18 cleared")
	var ids := {}
	for r in t.records:
		ids[r.id] = true
	check(ids.size() == 27 and run.name == "", "the old record replaced (still 27 fighters), the run untouched")


func _change_rules() -> void:
	check(LegendTable.level_share(0) == 0.0 and is_equal_approx(LegendTable.level_share(1), 0.03) and is_equal_approx(LegendTable.level_share(49), 0.03)
			and is_equal_approx(LegendTable.level_share(50), 0.05) and is_equal_approx(LegendTable.level_share(950), 0.8), "FUN_003009a0's steps")
	check(is_equal_approx(LegendTable.loss_share(0), 0.05) and is_equal_approx(LegendTable.loss_share(4), 0.01) and LegendTable.loss_share(5) == 0.0, "FUN_00300af8's steps")
	# The capture's battle 8: Zasalamel (EXP 191 900, Lv 50) beat a run of EXP 56 100 at Lv 21.
	var t := LegendTable.new()
	var points := t.strengthen(36, 8, false, 56100, 21, 6)
	var r := t.record_of(36)
	check(r.exp == 204800 and r.lv == 52 and points == 3, "strengthen: 191900 + 12900 = 204800, Lv 52, 3 points (%d, %d, %d)" % [r.exp, r.lv, points])
	var added := LegendTable.distribute_up(r.stats, points, LegendTable.RECORD_STAT_MAX)
	check(r.stats == PackedByteArray([17, 17, 17, 17]) and added == PackedInt32Array([0, 1, 1, 1]), "the points to the lowest stats: all 17")
	var u := LegendTable.new()
	u.strengthen(36, 3, true, 56100, 21, 6)
	check(u.record_of(36).exp == 191900 + int(56100 * 0.28) / 100 * 100, "battle < 8: the share 0.25")
	var w := LegendTable.new()
	var lost := w.weaken(36, 56100, 21, 6)
	var wr := w.record_of(36)
	check(wr.exp == 179000 and wr.lv == Legend.level(179000) and lost == 62 - int(wr.lv * 1.25), "weaken: 191900 - 12900 (%d, Lv %d, %d)" % [wr.exp, wr.lv, lost])
	var z := LegendTable.new()
	z.record_of(36).exp = 1000
	z.weaken(36, 56100, 21, 6)
	check(z.record_of(36).exp == 0, "a weakened EXP stops at 0")


func _passes() -> void:
	var s := PackedByteArray([20, 18, 20, 1])
	var taken := LegendTable.distribute_down(s, 3)
	check(s == PackedByteArray([18, 18, 19, 1]) and taken == PackedInt32Array([-2, 0, -1, 0]), "down: the highest stats first, every pass (%s)" % s)
	var o := PackedByteArray([1, 1, 2, 1])
	LegendTable.distribute_down(o, 5)
	check(o == PackedByteArray([1, 1, 1, 1]), "a stat stops at 1")
	var c := PackedByteArray([100, 99, 100, 100])
	var added := LegendTable.distribute_up(c, 5, LegendRun.RUN_STAT_MAX)
	check(c == PackedByteArray([100, 100, 100, 100]) and added == PackedInt32Array([0, 1, 0, 0]), "up: a run's stats stop at 100")


func _run_points() -> void:
	check(Legend.level(23400) == 10 and Legend.level(56100) == 21, "the captured run: EXP 23 400 = Lv 10, 56 100 = Lv 21")
	var run := LegendRun.new(LegendTable.new(), GameRng.new())
	run.start(1, 0, 36, false)
	run.add_exp(23400)
	check(run.make_pool() == 11 and run.record.lv == 1, "the pool trunc((10 - 1) x 1.25) = 11, the Lv still 1")
	var added := run.distribute(run.pool)
	check(run.record.stats == PackedByteArray([4, 4, 4, 3]) and run.pool == 11 and added == PackedInt32Array([3, 3, 3, 2]),
			"Start: the passes STR first, the run's word DAT_00540a20 kept (%s)" % run.record.stats)
	check(run.level() == 10 and run.record.lv == 10, "the Lv refreshed at its next read")
	run.add_stat(1, 1)
	check(run.record.stats[1] == 5 and run.pool == 11, "FUN_002ff208: the stat alone (the result screen counts its own pool)")
	run.add_stat(1, -1)
	check(run.record.stats[1] == 4, "and back")
	check(LegendRun.exp_chunk(10000, 10000) == 100 and LegendRun.exp_chunk(50, 50) == 10 and LegendRun.exp_chunk(10000, 30) == 30, "the count-up chunks")


func _score() -> void:
	var run := LegendRun.new(LegendTable.new(), GameRng.new())
	run.start(1, 0, 36, false)
	run.battle = 3
	run.entries[3] = 12
	var m := EeMem.new()                                       # a fighter's statistics with battle 3's record
	m.alloc(0, BattleStats.END)
	var record := BattleStats.RECORDS + BattleStats.RECORD_SIZE * 3
	for w in [[0x40, 3], [0x38, 2], [0x50, 2], [0x44, 10]]:
		m.w32(record + w[0], w[1])
	m.wf(record + LegendRun.OVERKILL_WORD, 9.0)
	m.w32(BattleStats.RECORDS + BattleStats.RECORD_SIZE * 2 + 0x18, 7)     # another battle's record is not read
	var bout := {"time": 30, "life_scale": 1.0, "life": 200.0, "end": LegendRun.END_PERFECT, "karma": 1200,
		"run": {"stats": BattleStats.read_block(m, 0)}}
	var r := run.score(true, bout)
	check(r[0] == 9000 and r[1] == 10000 and r[2] == 10000 and r[10] == 14000 and r[8] == 300 and r[13] == 0, "the won rows: time, life, perfect, battle, row 8")
	check(r[0xb] == 1800 and r[6] == 11000 and r[3] == 6000 and r[7] == 7200, "the counter rows (rising up to their cap)")
	check(r[LegendRun.ROW_COMBO] == 1200 and r[0x10] == 0, "row 9 from KARMANBO, the other battle's words not read")
	check(run.battle_sum(3) == 9000 + 10000 + 10000 + 14000 + 300 + 1800 + 11000 + 6000 + 7200 + 1200,
			"FUN_00300588 sums the 18 rows")
	check(LegendRun.nth_value(0, 300, 100, 1000) == 0 and LegendRun.nth_value(3, 300, 100, 1000) == 500
			and LegendRun.nth_value(12, 300, 100, 1000) == 1000, "FUN_00301550: the n-th event's value, capped")
	bout.end = LegendRun.END_RING_OUT
	r = run.score(true, bout)
	check(r[13] == 10000 and r[8] == 0 and r[2] == 0, "a ring-out: row 13, no row 8")
	r = run.score(false, bout)
	check(r[0] == 0 and r[1] == 0 and r[10] == 0 and r[13] == 0 and r[0xb] == 1800, "a loss: the counter rows only")
	run.battle = 5
	run.entries[5] = 36 | LegendRun.RECORD_BIT
	r = run.score(true, {})
	check(r[10] == 25 * 100 + 30000, "against a record: (Lv / 2) x 100 + 30000")


func _opponents() -> void:
	for seed in [1, 77, 4242]:
		var t := LegendTable.new()
		var rng := GameRng.new()
		rng.seed_all(seed)
		var run := LegendRun.new(t, rng)
		run.start(1, 2, 36)
		check(run.course >= 0 and run.course < LegendRun.COURSE_COUNT, "seed %d: a course 0 .. 16" % seed)
		var seen := {}
		for b in range(1, LegendRun.BATTLES + 1):
			var id := run.next_battle()
			var v := run.opponent_variant()
			if b == LegendRun.RECORD_BATTLE:
				check(id == 36 and run.rank == t.index_of(36) + 1 and v == t.record_of(36).k, "seed %d: battle 5 is the target's record" % seed)
			elif b == LegendRun.BATTLES:
				var i := t.index_of(1)
				check(id == 1 and run.rank == (i + 1 if i < 3 else 4) and run.is_record_battle(), "seed %d: battle 8 is the own fighter's record" % seed)
			else:
				var g := run.opponent_record()
				var base := int(g.lv * 1.25)
				var stats_ok := true
				for s in 4:
					stats_ok = stats_ok and g.stats[s] == mini(base * LegendRun.TYPES[run.types[b]][s] / 100 + 1, 200)
				check(not run.is_record_battle() and not (id in LegendRun.EXCLUDED) and id != 1 and id != 36 and id != 37
						and not seen.has(id) and g.lv >= 1 and g.lv <= 1 + 9 and stats_ok and v != 2 and v < 6,
						"seed %d battle %d: a fresh generated fighter %d (Lv %d, type %d, variant %d)" % [seed, b, id, g.lv, run.types[b], v])
				seen[id] = true
			run.finish_battle(true)


func _change_kind() -> void:
	var t := LegendTable.new()
	var run := LegendRun.new(t, GameRng.new())
	run.start(1, 0, 36, false)
	run.battle = 3
	run.entries[3] = 12
	run.results = [true, true, true]
	check(run.change_kind() == LegendRun.Change.NONE, "a generated opponent: no change")
	run.battle = 5
	run.entries[5] = 36 | LegendRun.RECORD_BIT
	run.results = [true, true, true, true]
	run.finish_battle(false)
	check(run.change_kind() == LegendRun.Change.NOTICE and t.record_of(36).wins == 5 and run.flags & LegendRun.FLAG_LOST == LegendRun.FLAG_LOST,
			"battle 5 lost: the notice, the record's win counted")
	run.results[4] = true
	check(run.change_kind() == LegendRun.Change.CHOICE and run.beaten_record() == 36, "battle 5 won: strengthen or weaken")
	# Regression (legend_screens2.json, battle 5): FUN_00300af8 counts the battles with a lost round, not the battles won; five
	# battles won give the share 0.05 (the port passed 5 wins: share 0, 14 points where the game gave 16).
	check(run.losses() == 0, "five battles won: no lost battle")
	var rec: Dictionary = t.record_of(36)
	rec.exp = 192000
	rec.lv = Legend.level(rec.exp)
	run.record.exp = 282900
	run.record.lv = Legend.level(run.record.exp)
	var gain := 282900 * 30 / 100 / 100 * 100
	check(run.level() >= rec.lv and LegendTable.level_share(rec.lv - run.level()) == 0.0, "the record's level not above the run's")
	run.strengthen()
	check(t.record_of(36).exp == 192000 + gain, "strengthen with no lost battle: 0.25 + 0.05 of 282 900 = +%d (%d)" % [gain, t.record_of(36).exp])
	run.results = [true, false, true, true, true]
	check(run.losses() == 1 and is_equal_approx(LegendTable.loss_share(run.losses()), 0.04), "one lost battle: the share 0.04")
	run.battle = 8
	run.entries[8] = 1 | LegendRun.RECORD_BIT
	run.results = [true, true, true, true, true, true, true, false]
	check(run.change_kind() == LegendRun.Change.POWER_UP, "battle 8 lost: the power-up question")
	run.results[7] = true
	run.record.exp = t.record_of(1).exp
	check(run.change_kind() == LegendRun.Change.REGISTER and run.can_register(), "battle 8 won with the record's EXP: the registration")
	run.record.exp -= 1
	check(run.change_kind() == LegendRun.Change.CHOICE, "with less EXP: strengthen or weaken")
	var before: int = t.record_of(1).exp
	var points := run.strengthen()
	check(t.record_of(1).exp > before and run.flags & LegendRun.FLAG_STRENGTHEN == LegendRun.FLAG_STRENGTHEN and points >= 0, "strengthen through the run: battle 8 won, share 0.4")


func _ai_rand() -> void:
	var rng := GameRng.new()
	rng.seed_all(5)
	var ok := true
	for i in 8:
		var v := rng.ai_rand(27)
		ok = ok and v >= 0 and v < 27 and rng.ai_turn == (i + 1) & 3
	check(ok, "sc3_ai_rand: 0 .. n - 1, the generators in turn")


func _image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path.is_empty():
		print("Legend image check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	if img.is_empty():
		check(false, "SC3_B03_IMAGE unreadable: " + path)
		return
	var at := func(a: int) -> int: return a - IMAGE_BASE
	var ok := true
	var names_ok := true
	var recs := LegendTable.default_records(img)
	for i in LegendTable.RECORDS:
		var o: int = at.call(LegendTable.DEFAULT_AT) + LegendTable.RECORD_SIZE * i
		var r := LegendTable.record_from(img, o)
		var e: Array = LegendTable.DEFAULT[i]
		ok = ok and r.id == e[0] and r.k == e[1] and r.exp == e[2] and r.wins == e[3] and r.lv == LegendTable.DEFAULT_LV
		ok = ok and r.stats == PackedByteArray(LegendTable.DEFAULT_STATS) and r.serial == i + 1
		names_ok = names_ok and recs[i].name == r.name and not r.name.is_empty()
	check(ok, "the default table equals B03 0x4d8eb0")
	check(names_ok, "the default names are read from the image")
	var courses := true
	for c in LegendRun.COURSE_COUNT:
		for b in 8:
			courses = courses and img[at.call(0x4829e0) + 8 * c + b] == LegendRun.COURSES[c][b]
	check(courses, "the courses equal B03 0x4829e0")
	var groups := true
	for g in LegendRun.GROUPS.size():
		var p := img.decode_u32(at.call(0x482768) + 8 * g)
		var n := img.decode_s32(at.call(0x482768) + 8 * g + 4)
		groups = groups and n * 2 == LegendRun.GROUPS[g].size()
		for i in mini(n * 2, LegendRun.GROUPS[g].size()):
			groups = groups and img[at.call(p) + i] == LegendRun.GROUPS[g][i]
	check(groups and LegendRun.GROUPS.size() == LegendRun.GROUP_MAX + 1, "the groups equal B03 0x482768")
	var types := true
	for t in LegendRun.TYPES.size():
		for s in 4:
			types = types and img[at.call(0x4d9300) + 4 * t + s] == LegendRun.TYPES[t][s]
	check(types, "the types equal B03 0x4d9300")
	var roster := []
	for i in LegendRun.ROSTER.size():
		roster.append(img[at.call(0x4d8e90) + i])
	var excl := [img[at.call(0x4d8db8)], img[at.call(0x4d8db8) + 1], img[at.call(0x4d8db8) + 2]]
	check(roster == LegendRun.ROSTER and excl == LegendRun.EXCLUDED, "the roster 0x4d8e90 and the exclusions 0x4d8db8")
