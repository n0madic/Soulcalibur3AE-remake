class_name LegendTable
extends RefCounted
## The Legend mode's table (docs/04-content-tables.md 2.2.2 "The Legend record" and "The run's rules"; B03 addresses): 27 records
## of 40 bytes at 0x482ac8, sorted by EXP, saved in the battery-backed RAM (0x438 bytes, FUN_002badd0 / FUN_002bae20); here in
## SAVE_PATH as the same block after a magic and the registration serial counter (0x469074).  A record is a Dictionary:
## id, k (variant), lv, wins (+4, how often it beat a run), stats (STR, DEX, VIT, LUC), serial, exp, time, tag (+0x18), name.
##
## The default table (B03 0x4d8eb0, FUN_002fde40) is in DEFAULT; its names are staff nicknames of the executable, read from the
## B03 image when one is given (SC3_B03_IMAGE), else placeholders.

const RECORDS := 27
const RECORD_SIZE := 40
const BLOCK_SIZE := 0x438                 # RECORDS x RECORD_SIZE
const DEFAULT_AT := 0x4d8eb0              # B03: the default table FUN_002fde40 copies
const IMAGE_BASE := 0x100000              # B03 address - file offset of work/ghidra/b03/sc3game_B03.bin
const NAME_AT := 0x1a
const NAME_LEN := 10                      # +0x1a .. +0x23, a NUL at +0x24
const SAVE_PATH := "user://legend_table.bin"
const SAVE_MAGIC := 0x4c334353            # "SC3L"
const SERIAL_UNSET := -1                  # FUN_002baf90: -1 steps to 1
const RECORD_STAT_MAX := 200              # FUN_002c4858: a record's stats stop at 200
const STAT_MIN := 1                       # FUN_002c4ca0: a weakened stat stops at 1
const EXP_ROUND := 100                    # FUN_00300be8 / FUN_00300d78: the change in whole hundreds
const DEFAULT_LV := 50
const DEFAULT_STATS := [17, 16, 16, 16]
const PLACEHOLDER := "LEGEND %02d"
## B03 0x4d8eb0 in its order: (fighter id, variant, EXP, wins); Lv 50, DEFAULT_STATS, serial = row + 1, time 0.
const DEFAULT := [
	[1, 0, 191300, 1], [2, 0, 190000, 1], [3, 2, 191200, 1], [4, 0, 190100, 1], [5, 5, 190800, 1], [6, 0, 189800, 1],
	[7, 5, 190600, 1], [8, 5, 189600, 1], [9, 3, 191600, 1], [11, 2, 191100, 1], [12, 3, 190400, 1], [13, 3, 190200, 1],
	[14, 2, 189400, 1], [15, 2, 189500, 1], [17, 4, 190500, 1], [18, 0, 190900, 1], [20, 3, 189700, 1], [21, 3, 190700, 1],
	[22, 3, 190300, 1], [23, 4, 191000, 1], [26, 1, 189900, 1], [30, 5, 191500, 1], [34, 4, 191700, 2], [35, 4, 191800, 3],
	[36, 4, 191900, 4], [37, 0, 192000, 5], [48, 0, 191400, 1],
]
## FUN_00300be8: the base share f (battle < 8; battle 8 won / lost), 0x3e800000, 0x3ecccccc, 0x3e4ccccc.
const SHARE := 0x3e800000
const SHARE_LAST_WON := 0x3ecccccc
const SHARE_LAST_LOST := 0x3e4ccccc
const WEAKEN_SHARE := 0x3e4ccccc          # FUN_00300d78
## FUN_003009a0: (minimum level difference, share) from the top; 0 below 1.
const LEVEL_SHARES := [[900, 0x3f4ccccc], [800, 0x3f400000], [700, 0x3f000000], [600, 0x3ecccccc], [500, 0x3e999999],
	[400, 0x3e4ccccc], [300, 0x3e199999], [200, 0x3dcccccc], [100, 0x3d8f5c28], [50, 0x3d4ccccc], [1, 0x3cf5c28f]]
## FUN_00300af8: the share by the number of the run's battles with a round the human lost (the human fighter's per-battle
## records 1 .. 8: their +0x80 word, +0x4800 + 0x8c k; 0 from 5).
const LOSS_SHARES := [0x3d4ccccc, 0x3d23d70a, 0x3cf5c28f, 0x3ca3d70a, 0x3c23d70a]
const BATTLES := 8

var records: Array = []
var serial := SERIAL_UNSET


func _init(img := PackedByteArray()) -> void:
	reset(img)


## A float32 from its bits.
static func bits(u: int) -> float:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, u)
	return b.decode_float(0)


## The default table's records (B03 0x4d8eb0); the names from `img` (the B03 image) when it holds the table.
static func default_records(img := PackedByteArray()) -> Array:
	var out := []
	var at := DEFAULT_AT - IMAGE_BASE
	for i in DEFAULT.size():
		var e: Array = DEFAULT[i]
		var r := {"id": e[0], "k": e[1], "lv": DEFAULT_LV, "wins": e[3], "stats": PackedByteArray(DEFAULT_STATS),
			"serial": i + 1, "exp": e[2], "time": 0, "tag": 0, "name": PLACEHOLDER % (i + 1)}
		if img.size() >= at + RECORD_SIZE * RECORDS:
			r.name = _name(img, at + RECORD_SIZE * i + NAME_AT)
		out.append(r)
	return out


static func _name(b: PackedByteArray, at: int) -> String:
	var n := PackedByteArray()
	for i in NAME_LEN:
		if b[at + i] == 0:
			break
		n.append(b[at + i])
	return n.get_string_from_ascii()


## FUN_002baf90: the next registration serial.
func next_serial() -> int:
	serial = 1 if serial == SERIAL_UNSET else serial + 1
	return serial


## FUN_002fde40 (the backup reset): the default table, sorted, then each record a new serial, the time `now` and +0x18 = 0.
func reset(img := PackedByteArray(), now := 0) -> void:
	records = default_records(img)
	sort()
	for r in records:
		r.serial = next_serial()
		r.time = now
		r.tag = 0


## FUN_003013d8: a bubble sort by EXP, descending (unsigned), swapping only on a strict <, so equal EXPs keep their order.
func sort() -> void:
	var last := RECORDS - 1
	while last > 0:
		var swapped := -1
		for i in last:
			if records[i].exp < records[i + 1].exp:
				var t: Dictionary = records[i]
				records[i] = records[i + 1]
				records[i + 1] = t
				swapped = i
		last = swapped


## FUN_002ffc08: the index of fighter `id`'s record, 0 when there is none (as the game).
func index_of(id: int) -> int:
	for i in records.size():
		if records[i].id == (id & 0xff):
			return i
	return 0


func record_of(id: int) -> Dictionary:
	return records[index_of(id)]


## FUN_00300490: fighter `id`'s record beat a run.
func add_win(id: int) -> void:
	var r := record_of(id & 0x7f)
	r.wins = (r.wins + 1) & 0xffff


## FUN_00300890 (the Legend summary's state 5; it sorts the table with FUN_003013d8 in its state 7): the run record `run` with the
## name `name` replaces the record of the same fighter, with a new serial, the time `now` and +0x18 cleared.  -> its slot.
func register(run: Dictionary, name: String, now: int) -> int:
	var i := index_of(run.id)
	var r := run.duplicate(true)
	r.name = name.substr(0, NAME_LEN)
	r.serial = next_serial()
	r.time = now
	r.tag = 0
	records[i] = r
	return i


## FUN_003009a0: the share of a level difference.
static func level_share(diff: int) -> float:
	for e in LEVEL_SHARES:
		if diff >= e[0]:
			return bits(e[1])
	return 0.0


## FUN_00300af8: the share of `lost` battles: the human fighter's per-battle records 1 .. 8 (BattleStats.RECORDS + 0x8c n) whose
## rounds-lost word +0x80 (+0x4800 + 0x8c (n - 1), counted by FUN_002fbe50 at each round end) is not 0.  [C code]
static func loss_share(lost: int) -> float:
	return bits(LOSS_SHARES[lost]) if lost < LOSS_SHARES.size() else 0.0


## The EXP change of FUN_00300be8 / FUN_00300d78: trunc(run_exp x (share + level share + loss share)) in whole hundreds; the sums
## and the product round toward zero (add.s / mul.s, StageAnim.fpu_add / chop).
static func exp_change(share: float, rec_lv: int, run_lv: int, lost: int, run_exp: int) -> int:
	var s := StageAnim.fpu_add(StageAnim.fpu_add(share, level_share(rec_lv - run_lv)), loss_share(lost))
	var v := StageAnim.chop(EeMem.f(float(run_exp)) * s)
	return int(v) / EXP_ROUND * EXP_ROUND


## FUN_00300be8: strengthen fighter `id`'s record after battle `battle` of a run with EXP `run_exp` and level `run_lv`; `human_won`
## the battle's result (FUN_00300788), `lost` the run's battles with a lost round (loss_share).  -> the stat points the record gains.
func strengthen(id: int, battle: int, human_won: bool, run_exp: int, run_lv: int, lost: int) -> int:
	var r := record_of(id & 0x7f)
	var share := bits(SHARE)
	if battle >= BATTLES:
		share = bits(SHARE_LAST_WON) if human_won else bits(SHARE_LAST_LOST)
	var old_lv: int = r.lv
	r.exp = (r.exp + exp_change(share, old_lv, run_lv, lost, run_exp)) & 0xffffffff
	r.lv = Legend.level(r.exp)
	return absi(_points(r.lv) - _points(old_lv))


## FUN_00300d78: weaken fighter `id`'s record (EXP down, not below 0).  -> the stat points it loses.
func weaken(id: int, run_exp: int, run_lv: int, lost: int) -> int:
	var r := record_of(id & 0x7f)
	var old_lv: int = r.lv
	var d := exp_change(bits(WEAKEN_SHARE), old_lv, run_lv, lost, run_exp)
	r.exp = 0 if r.exp < d else r.exp - d
	r.lv = Legend.level(r.exp)
	return absi(_points(old_lv) - _points(r.lv))


static func _points(lv: int) -> int:
	return int(EeMem.f(float(lv) * Legend.POINTS_PER_LEVEL))


## FUN_002c0d28 / FUN_002c4858: `points` given one by one, every pass + 1 to each stat equal to the lowest stat below `cap` (STR
## first), until none is left or all stats are at `cap`.  -> the points added to each stat; `points` left = points - their sum.
static func distribute_up(stats: PackedByteArray, points: int, cap: int) -> PackedInt32Array:
	var added := PackedInt32Array([0, 0, 0, 0])
	var guard := 9999
	while points > 0 and guard > 0:
		var low := 9999
		for v in stats:
			if v < low and v < cap:
				low = v
		if low == 9999:
			break
		for i in 4:
			if points > 0 and stats[i] == low:
				stats[i] += 1
				added[i] += 1
				points -= 1
		guard -= 1
	return added


## FUN_002c4ca0: `points` taken one by one, every pass - 1 from each stat equal to the highest stat above 1.  -> the points
## taken from each stat (negative).
static func distribute_down(stats: PackedByteArray, points: int) -> PackedInt32Array:
	var taken := PackedInt32Array([0, 0, 0, 0])
	while points > 0:
		var high := -1
		for v in stats:
			if v > high and v > STAT_MIN:
				high = v
		if high < 0:
			break
		for i in 4:
			if points > 0 and stats[i] == high:
				stats[i] -= 1
				taken[i] -= 1
				points -= 1
	return taken


## One record in the game's 40-byte layout.
static func record_bytes(r: Dictionary) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(RECORD_SIZE)
	b[0] = r.id
	b[1] = r.k
	b.encode_u16(2, r.lv)
	b.encode_s16(4, r.wins)
	for i in 4:
		b[6 + i] = r.stats[i]
	b.encode_u32(0xc, r.serial & 0xffffffff)
	b.encode_u32(0x10, r.exp & 0xffffffff)
	b.encode_u32(0x14, r.time & 0xffffffff)
	b.encode_u16(0x18, r.tag)
	var n: PackedByteArray = String(r.name).to_ascii_buffer()
	for i in mini(n.size(), NAME_LEN):
		b[NAME_AT + i] = n[i]
	return b


static func record_from(b: PackedByteArray, at: int) -> Dictionary:
	return {"id": b[at], "k": b[at + 1], "lv": b.decode_u16(at + 2), "wins": b.decode_s16(at + 4),
		"stats": b.slice(at + 6, at + 10), "serial": b.decode_u32(at + 0xc), "exp": b.decode_u32(at + 0x10),
		"time": b.decode_u32(at + 0x14), "tag": b.decode_u16(at + 0x18), "name": _name(b, at + NAME_AT)}


func to_bytes() -> PackedByteArray:
	var b := PackedByteArray()
	for r in records:
		b.append_array(record_bytes(r))
	return b


## Fighter `id` has a record of its own (one of the default table's 27 fighters); for any other id `index_of` answers record 0.
static func known(id: int) -> bool:
	return DEFAULT.any(func(e: Array) -> bool: return e[0] == id)


## The block back; false (and nothing changed) when it is not 27 records of different known fighters.
func from_bytes(b: PackedByteArray) -> bool:
	if b.size() != BLOCK_SIZE:
		return false
	var out := []
	var seen := {}
	for i in RECORDS:
		var r := record_from(b, RECORD_SIZE * i)
		if not known(r.id) or seen.has(r.id):
			return false
		seen[r.id] = true
		out.append(r)
	records = out
	return true


## Saved as the magic, the serial counter and the block (synchronously, SaveFile).
func save(path := SAVE_PATH) -> bool:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, serial & 0xffffffff)
	b.append_array(to_bytes())
	return SaveFile.write(path, SAVE_MAGIC, b, "LegendTable")


## Loads `path`; a missing, short or corrupt file resets the table to the default (as a bad battery does, docs/03 6).
func load_from(path := SAVE_PATH, img := PackedByteArray(), now := 0) -> bool:
	var b := SaveFile.read(path, SAVE_MAGIC, 4 + BLOCK_SIZE, "LegendTable")
	if not b.is_empty():
		if from_bytes(b.slice(4)):
			var s := b.decode_u32(0)
			serial = SERIAL_UNSET if s == 0xffffffff else s
			return true
		push_warning("LegendTable: %s is not a Legend table, reset to the default" % path)
	serial = SERIAL_UNSET
	reset(img, now)
	return false
