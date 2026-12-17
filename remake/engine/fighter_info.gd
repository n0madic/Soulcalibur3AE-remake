class_name FighterInfo
## The fighter-info records (sc3_fighter_info [B03 0x1dfd78]: `id - 1 < 0xef ? *(0x4285c8 + 4 id) : 0`, docs/04-content-tables.md
## 2.3): per fighter id 0x28 bytes, +0 age, +2 height, +4 weight (kg), +6 female, +7 class (2 every arcade fighter), +8 .. +0xe the
## alias ids, +0x10, +0x12 the home stage, +0x14 .. +0x20 four floats, +0x24 / +0x26 the hit-side rows.  sc3_player_set_fighter
## [B03 0x1dfb88] points the fighter's +0x234c at the record of its id +0x2320 [C code].  The records come from the executable:
## tools/viewer_assets.py --fighter-info (make import) writes them as fighter_info.bin, IDS records by id, zero for an id the
## table has none of.

const DATA := "res://assets/data/fighter_info.bin"
const SIZE := 0x28                        # one record
const IDS := 0xf0                         # the ids the table answers, 1 .. 0xef
const WEIGHT := 4                         # u16 kg (FUN_001d6918: the look's rate)
const FEMALE := 6                         # u8 1 for a woman (queries 0x59 / 0x5a: the common motion 0's VS pose)
const CLASS := 7                          # s8 (FUN_001b1c38): 2 a fighter of the arcade's (phase 6's narrator: its own pair)

static var _data := PackedByteArray()
static var _data_path := ""


## The records' bytes at `path` (DATA), read once; empty without the file (`make import`) or with one of another size, which it
## warns of once: `record` then has none, and a bout's fighters take FighterMotion.info_record's stand-in (the look's weight,
## no female byte, class 0, hit-side row 0).
static func data(path := DATA) -> PackedByteArray:
	if path != _data_path:
		_data_path = path
		_data = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
		if _data.size() != SIZE * IDS:
			_data = PackedByteArray()
			push_warning("no fighter-info records at %s (make import): no fighter has its record (no female byte, class 0, hit-side row 0)"
					% path)
	return _data


## Puts `records` in the place of DATA's bytes and returns the ones it replaced (tests: records of their own, then the real
## ones back).
static func swap(records: PackedByteArray) -> PackedByteArray:
	var was := data()
	_data = records
	return was


static func available(path := DATA) -> bool:
	return not data(path).is_empty()


## The record of fighter `id`, SIZE bytes; empty where the game's table holds none (the game would point +0x234c at 0) or
## without the file.
static func record(id: int) -> PackedByteArray:
	var d := data()
	if d.is_empty() or id < 1 or id >= IDS:
		return PackedByteArray()
	var r := d.slice(SIZE * id, SIZE * (id + 1))
	return PackedByteArray() if r.count(0) == SIZE else r


## The record's female byte is 1.
static func female(id: int) -> bool:
	var r := record(id)
	return not r.is_empty() and r[FEMALE] == 1
