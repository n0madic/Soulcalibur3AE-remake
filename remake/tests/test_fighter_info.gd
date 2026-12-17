extends SceneTree
## FighterInfo: the fighter-info records of the executable (make import's assets/data/fighter_info.bin) as each fighter's +0x234c.
## A bout's fighter points at its id's whole record; its readers then take the game's values: phase 6's narrator gives the
## computer its own pair (class byte 2), the hit side runs on the record's rows (+0x24, +0x26 under the fighter flags +0x2373 /
## +0x2382; Taki's row 2, Cervantes's row 5).  Regression: the port's stand-in record held only the weight and the female byte (the class byte and
## the rows 0).  Skipped without the file.
## SC3_B03_IMAGE=<the decrypted B03 executable>: the file equals B03's table (0x4285c8, ids 1 .. 0xef) record for record.
##   godot --headless --path remake --script res://tests/test_fighter_info.gd

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const ROW := 0x20                           # one hit-side row (MotionVM.SIDE_TABLE_AT)
const TAKI := 3
const CERVANTES := 0x14
const HWANG := 9
const ZASALAMEL := 0x24
const SETSUKA := 0x22

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", what)


func _initialize() -> void:
	if not FighterInfo.available():
		print("skip: no %s (make import)" % FighterInfo.DATA)
	else:
		_game()
		_bout_records()
		_narrator()
		_hit_side()
	print("OK" if failures == 0 else "FAILED (%d)" % failures)
	quit(1 if failures else 0)


## The file against B03's table: each id's record, none where its pointer is 0; 165 records.
func _game() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	var img := FileAccess.get_file_as_bytes(path) if path != "" else PackedByteArray()
	if img.is_empty():
		print("skip: SC3_B03_IMAGE not set (the records against the game's)")
		return
	const BASE := 0x100000
	const POINTERS := 0x4285c8
	var off := []
	var records := 0
	for id in range(0, 0x100):
		var at := img.decode_u32(POINTERS - BASE + 4 * id) if id >= 1 and id < FighterInfo.IDS else 0
		var want := img.slice(at - BASE, at - BASE + FighterInfo.SIZE) if at != 0 else PackedByteArray()
		records += int(at != 0)
		if FighterInfo.record(id) != want:
			off.append(id)
	check(records == 165 and off.is_empty(), "the records (%d) as B03's table (off: %s)" % [records, off])


func _pair(ids: Array, humans := [true, false]) -> Bout:
	var b := Bout.new()
	b.add({"fighter_id": ids[0]}, Vector3(-1, 0, 0), 0.25)
	b.add({"fighter_id": ids[1]}, Vector3(1, 0, 0), 0.75)
	b.set_mode(GameFlow.MODE_STANDARD)
	b.set_humans(humans)
	return b


## Each side's +0x234c holds its id's whole record: the female byte, the class 2 of an arcade fighter, the rows; an id without one
## a zero record with the look's default weight.
func _bout_records() -> void:
	for ids in [[1, TAKI], [ZASALAMEL, SETSUKA], [0x26, 0x25]]:
		var b := _pair(ids)
		for k in 2:
			var f: int = [P1, P2][k]
			var info := b.m.u32(f + 0x234c)
			var got := PackedByteArray()
			for i in FighterInfo.SIZE:
				got.append(b.m.u8(info + i))
			check(got == FighterInfo.record(ids[k]) and b.m.s8(info + FighterInfo.CLASS) == 2,
					"0x%x: +0x234c holds its record, class %d" % [ids[k], b.m.s8(info + FighterInfo.CLASS)])
		check(b.m.u8(b.m.u32(P2 + 0x234c) + FighterInfo.FEMALE) == int(ids[1] == TAKI or ids[1] == SETSUKA),
				"0x%x: the female byte" % ids[1])
		b.dispose()
	var z := _pair([0, 1])
	var info := z.m.u32(P1 + 0x234c)
	check(z.m.u16(info + FighterInfo.WEIGHT) == int(FighterMotion.LOOK_WEIGHT) and z.m.s8(info + FighterInfo.CLASS) == 0,
			"an id without a record: the look's weight, the rest 0")
	z.dispose()


## Phase 6's narrator (FUN_001a99e0's line): the computer's fighter with class 2 gets its own pair 0x1c + 2 id + rand(2), Hwang
## the generic lines all the same.  Regression: class 0 for everyone, always a generic line.
func _narrator() -> void:
	var b := _pair([1, ZASALAMEL])
	var own := ZASALAMEL * 2 + RoundFlow.NARRATOR_OWN
	for _i in 8:
		var n := b.round.narrator_line()
		check(n == own or n == own + 1, "the computer's Zasalamel: his own pair (0x%x)" % n)
	b.dispose()
	var h := _pair([1, HWANG])
	for _i in 8:
		var n := h.round.narrator_line()
		check(n >= RoundFlow.NARRATOR_GENERIC and n < RoundFlow.NARRATOR_GENERIC + 8, "the computer's Hwang: a generic line (0x%x)" % n)
	h.dispose()


## FUN_001d92c0's hit-side row on the bout's own records: Mitsurugi row 0, row 1 under the fighter flag +0x2373; Taki row 2,
## Cervantes row 5.  Regression: the stand-in record's rows were 0, so row 1 and the fighters' own rows 2 .. 5 never ran.
func _hit_side() -> void:
	var b := _pair([1, TAKI])
	var rows := MotionVM.g(MotionVM.SIDE_TABLE_AT)
	b.vm.relation(P1)
	check(b.m.u32(P1 + 0x4398) == rows, "Mitsurugi: row 0")
	b.m.w8(P1 + 0x2373, 1)
	b.vm.relation(P1)
	check(b.m.u32(P1 + 0x4398) == rows + ROW, "Mitsurugi with the flag at +0x2373: row 1")
	b.vm.relation(P2)
	check(b.m.u32(P2 + 0x4398) == rows + 2 * ROW, "Taki: row 2")
	b.dispose()
	var c := _pair([CERVANTES, 1])
	c.vm.relation(P1)
	check(c.m.u32(P1 + 0x4398) == rows + 5 * ROW, "Cervantes: row 5")
	c.dispose()
