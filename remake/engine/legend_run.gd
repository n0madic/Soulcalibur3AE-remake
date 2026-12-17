class_name LegendRun
extends RefCounted
## A Legend-mode run (docs/04-content-tables.md 2.2.2 "The Legend record" and "The run's rules"; B03 addresses): the run record
## (0x540998, a LegendTable record), the battle (DAT_00419720 = DAT_0041a0dc, 1 .. BATTLES), the course (DAT_00540a22), the target
## Legend (DAT_0041a1f1), the opponent of each battle (FUN_002ffc80: the rank DAT_0041a1f0, the course bytes 0x540a28 + battle,
## the variants 0x540a30 + battle, the types 0x540a38 + battle, the generated record 0x540a10), the soul-point rows (0x540a54,
## FUN_00301740), the EXP, the status-point pool (DAT_00540a20) and the change of a beaten or winning Legend record.
## Random draws: `rng.mrg_float` (FUN_00155298) and `rng.ai_rand` (sc3_ai_rand).  No AI: the bout's computer side is the flow's.

const BATTLES := 8                        # DAT_0041a0e0
const RECORD_BATTLE := 5                  # FUN_002ffc80: the target's battle
const COURSE_COUNT := 17
const TOP_RECORDS := 2                    # FUN_002ff388 refuses the fighters of records 0 and 1
const EXCLUDED := [38, 39, 19]            # B03 0x4d8db8
const GROUP_MAX := 0x2e
const GROUP_PICK := 100.0
const RANDOM_TYPES := 9.0
const VARIANTS := 6
const VARIANT_UNSET := 0xff
const LV_SPREAD := 15.0
const LV_DROP := 5
const ROSTER_TRIES := 0x51
const FALLBACK_ID := 1
const RECORD_BIT := 0x80
const RUN_STAT_MAX := 100                 # FUN_002c0660 / FUN_002c0d28
const ROWS := 18
const FLAG_STRENGTHEN := 9                # FUN_00300be8
const FLAG_WEAKEN := 0x11                 # FUN_00300d78
const FLAG_LOST := 0x21                   # FUN_003003e8
const END_PERFECT := 2                    # DAT_0041974a [L: the round-end kind]
const END_RING_OUT := 3
const BONUS := 10000                      # FUN_00301550(2) / (0xd)
const RECORD_ROW_BASE := 30000            # row 10 against a record: (Lv / 2) x 100 + 30000
const BATTLE_ROW_STEP := 2000             # row 10 otherwise: 2000 battle + 8000
const BATTLE_ROW_BASE := 8000
## FUN_00301740: (row, the word of the battle's statistics record (BattleStats), value a count).
const COUNT_ROWS := [[3, 0x50, 3000], [4, 0x48, 500], [0x11, 0x5c, 3000], [0xe, 0x54, 200], [0xf, 0x58, 3000],
	[0x10, 0x18, 1000]]
## (row, record word, the first event's value, the step, the cap).
const RISING_ROWS := [[0xb, 0x40, 500, 100, 1000], [7, 0x44, 300, 100, 1000], [0xc, 0x4c, 1000, 100, 1500],
	[5, 0x34, 1000, 200, 3000], [6, 0x38, 5000, 1000, 10000]]
const ROW_COMBO := 9                      # KARMANBO's combo bonus (LegendKarma.counter)
const ROW_OVERKILL := 8                   # a third of the record word +0x74, in hundreds
const OVERKILL_WORD := 0x74
const EXP_CHUNK := 10                     # FUN_002c04b8
## The change a battle's end leads to (the result scene's state 7, B03 0x2bfbc8).
enum Change { NONE, NOTICE, CHOICE, POWER_UP, REGISTER }
## DAT_0041a1f2, the change screen's answer (FUN_002c3c..'s states 1 / 3): 0 nothing asked (cleared by each result's state 7
## and the run's start), 1 strengthen or power up, 2 weaken, 3 no power-up; the Legend summary reads it (LegendSummary).
enum { ANSWER_NONE, ANSWER_UP, ANSWER_WEAKEN, ANSWER_NO_UP }
const NOTICE_TEXT := 544                  # state 0xc's window
const REGISTER_TEXT := 122                # state 10's window

## B03 0x4829e0: 17 courses, byte b - 1 for battle b; bit 0x80 picks a group (low 7 bits), else a fixed fighter.
const COURSES := [
	[0x8c, 0x8c, 0x8c, 0x8c, 0x26, 0x9b, 0x9b, 0x26], [0x8d, 0x8d, 0x8d, 0x8d, 0x26, 0x9c, 0x9c, 0x26], [0x82, 0x83, 0x84, 0x85, 0x26, 0x87, 0x86, 0x26], [0x84, 0x86, 0x83, 0x87, 0x26, 0x85, 0x82, 0x26],
	[0x88, 0x88, 0x88, 0x88, 0x26, 0x9d, 0x9d, 0x26], [0x8a, 0x8a, 0x8a, 0x8a, 0x26, 0x9e, 0x9e, 0x26], [0x89, 0x89, 0x89, 0x89, 0x26, 0x9f, 0x9f, 0x26], [0xab, 0xab, 0xab, 0xab, 0x26, 0x8e, 0xa0, 0x26],
	[0xa9, 0xa9, 0xa9, 0xa9, 0x26, 0x8f, 0xa1, 0x26], [0xaa, 0xaa, 0xaa, 0xaa, 0x26, 0x90, 0xa2, 0x26], [0x91, 0x9c, 0x91, 0x9c, 0x26, 0xa3, 0x8d, 0x26], [0x92, 0x92, 0x92, 0x92, 0x26, 0xa4, 0xa4, 0x26],
	[0x93, 0x93, 0x93, 0x93, 0x26, 0xa5, 0xa5, 0x26], [0x94, 0x94, 0x94, 0x95, 0x26, 0xa6, 0xa6, 0x26], [0x96, 0x96, 0x97, 0x97, 0x26, 0x97, 0x97, 0x26], [0x99, 0x98, 0x98, 0x9a, 0x26, 0x9a, 0x9a, 0x26],
	[0x8b, 0xa7, 0x8b, 0xa7, 0x26, 0x8b, 0xa7, 0x26],
]
## B03 0x482768 (pointer, count): the groups of (fighter id, type) pairs.
const GROUPS := [
	[1, 4, 2, 4, 3, 4, 4, 4, 5, 4, 6, 4, 7, 4, 8, 4, 9, 4, 11, 4, 12, 0, 13, 1, 14, 2, 15, 3, 17, 4, 18, 5, 20, 6, 21, 7, 22, 8, 23, 9, 26, 4, 30, 4, 34, 4, 35, 4, 36, 4, 37, 4, 48, 4],
	[38, 4, 39, 4],
	[1, 6, 3, 7, 15, 8, 34, 5],
	[2, 6, 4, 7, 9, 9, 13, 5],
	[12, 9, 18, 7, 26, 8, 37, 4],
	[6, 6, 30, 5, 8, 6, 14, 5, 48, 4, 21, 7, 22, 8],
	[5, 8, 17, 6, 20, 7, 23, 6],
	[7, 9, 11, 7, 35, 8, 36, 5],
	[6, 6, 7, 9, 12, 4, 9, 9, 13, 5, 2, 6, 3, 7, 4, 5, 15, 7, 22, 8],
	[1, 5, 2, 4, 8, 6, 9, 9, 30, 8, 23, 6, 26, 8, 48, 7, 37, 9],
	[5, 8, 11, 7, 48, 7, 14, 6, 34, 9, 36, 4, 17, 5, 18, 7, 20, 5, 21, 5, 35, 8],
	[1, 5, 2, 6, 3, 7, 4, 5, 5, 8, 6, 9, 7, 4, 8, 8, 9, 9, 11, 7, 12, 4, 13, 9, 14, 6, 15, 8, 17, 6, 18, 7, 20, 5, 21, 7, 22, 8, 23, 6, 26, 8, 30, 8, 34, 5, 35, 8, 36, 5, 48, 4, 37, 9],
	[34, 5, 35, 8, 36, 5, 22, 8, 23, 4, 21, 5, 12, 4, 4, 7, 13, 5, 11, 7, 17, 6, 18, 7],
	[13, 5, 23, 4, 2, 6, 22, 8, 35, 8, 3, 9, 34, 5, 6, 6, 11, 7, 48, 7],
	[1, 5, 2, 6, 8, 6, 9, 9, 3, 7, 7, 4, 5, 8, 30, 5, 6, 6, 20, 5],
	[12, 4, 13, 5, 4, 7, 18, 5, 11, 7, 17, 6, 15, 8, 14, 6],
	[22, 8, 26, 5, 23, 4, 21, 7, 35, 8, 34, 9, 36, 5, 48, 7, 37, 9],
	[7, 9, 12, 4, 9, 5, 1, 6, 8, 6, 4, 7, 30, 8, 37, 9],
	[6, 9, 12, 4, 9, 5, 13, 9, 17, 6, 36, 4, 7, 4, 21, 7, 20, 7],
	[30, 8, 23, 6, 6, 6, 22, 8, 14, 5, 20, 7, 3, 9, 48, 4, 15, 8, 21, 7, 17, 6, 7, 9],
	[8, 6, 26, 8, 30, 8, 48, 7, 9, 9],
	[3, 9, 15, 8, 5, 7, 14, 6, 18, 5],
	[18, 5, 22, 7, 35, 7, 26, 8],
	[13, 9, 23, 6, 2, 6, 7, 4, 12, 4, 34, 5, 6, 9, 4, 7, 1, 5, 3, 7],
	[30, 8, 9, 9, 11, 7, 21, 5, 14, 6],
	[8, 8, 20, 5, 5, 7],
	[15, 8, 17, 6, 36, 5, 48, 4, 37, 9],
	[34, 1, 35, 5, 36, 1, 22, 5, 23, 5, 21, 5, 12, 1, 4, 1, 13, 1, 11, 1, 17, 5, 18, 1],
	[13, 3, 23, 3, 2, 3, 22, 3, 35, 3, 3, 3, 34, 3, 6, 3, 11, 3, 48, 3],
	[6, 3, 7, 3, 12, 5, 9, 1, 13, 1, 2, 5, 3, 1, 4, 1, 15, 5, 22, 5],
	[5, 5, 11, 5, 48, 1, 14, 1, 34, 1, 36, 1, 17, 3, 18, 3, 20, 3, 21, 3, 35, 5],
	[1, 1, 2, 3, 8, 5, 9, 1, 30, 3, 23, 5, 26, 1, 48, 1, 37, 5],
	[1, 1, 2, 6, 8, 1, 9, 3, 3, 5, 7, 1, 5, 5, 30, 1, 6, 1, 20, 3],
	[12, 5, 13, 1, 4, 3, 18, 5, 11, 1, 17, 3, 15, 5, 14, 1],
	[22, 5, 26, 1, 23, 3, 21, 5, 35, 1, 34, 3, 36, 5, 48, 1, 37, 3],
	[7, 3, 12, 3, 9, 3, 1, 5, 8, 5, 4, 7, 30, 5, 37, 1],
	[6, 5, 12, 5, 9, 3, 13, 3, 17, 5, 36, 3, 7, 5, 21, 3, 20, 3],
	[30, 1, 23, 1, 6, 5, 22, 5, 14, 1, 20, 1, 3, 3, 48, 3, 15, 5, 21, 3, 17, 5, 7, 1],
	[3, 5, 15, 3, 5, 3, 14, 1, 18, 5],
	[1, 5, 2, 3, 3, 1, 4, 5, 5, 1, 6, 3, 7, 1, 8, 3, 9, 5, 11, 1, 12, 1, 13, 5, 14, 5, 15, 1, 17, 5, 18, 5, 20, 5, 21, 5, 22, 1, 23, 3, 26, 5, 30, 5, 34, 5, 35, 1, 36, 5, 48, 1, 37, 3],
	[1, 2, 2, 2, 8, 2, 9, 2, 3, 2, 7, 2, 5, 2, 30, 2, 6, 2, 20, 2],
	[12, 2, 13, 2, 4, 2, 18, 2, 11, 2, 17, 2, 15, 2, 14, 2],
	[22, 2, 26, 2, 23, 2, 21, 2, 35, 2, 34, 2, 36, 2, 48, 2, 37, 2],
	[1, 0, 2, 0, 8, 0, 9, 0, 3, 0, 7, 0, 5, 0, 30, 0, 6, 0, 20, 0],
	[12, 0, 13, 0, 4, 0, 18, 0, 11, 0, 17, 0, 15, 0, 14, 0],
	[22, 0, 26, 0, 23, 0, 21, 0, 35, 0, 34, 0, 36, 0, 48, 0, 37, 0],
	[26, 4, 2, 6, 9, 4],
]
## B03 0x4d9300: the types' STR / DEX / VIT / LUC percentages (the random draw reaches 0 .. RANDOM_TYPES - 1).
const TYPES := [[70, 20, 0, 10], [10, 70, 20, 0], [0, 20, 80, 0], [0, 0, 20, 80], [20, 30, 20, 30], [20, 60, 20, 0], [0, 30, 40, 30], [20, 40, 40, 0], [20, 0, 40, 40], [10, 20, 30, 40]]
## B03 0x4d8e90: FUN_002ff4f8's roster.
const ROSTER := [36, 35, 34, 9, 30, 48, 1, 3, 11, 23, 18, 5, 21, 7, 17, 12, 22, 13, 4, 2, 26, 6, 20, 37, 8, 15, 14]

var table: LegendTable
var rng: GameRng
var record := {}                          # 0x540998
var battle := 0
var course := 0
var target := -1
var rank := 0
var flags := 0                            # DAT_00540a28
var entries := PackedByteArray()          # 0x540a28 + battle: the opponent, | RECORD_BIT for a table record
var variants := PackedByteArray()         # 0x540a30 + battle
var types := PackedByteArray()            # 0x540a38 + battle
var type := 0                             # DAT_00540a23
var generated := {}                       # 0x540a10
var pool := 0                             # DAT_00540a20
var rows: Array = []                      # 0x540a54: BATTLES x ROWS
var results: Array = []                   # the human won battle n + 1 (its record's rounds won +0x7c / lost +0x80)
var enter := PackedByteArray([1, 1])      # 0x540cdc: the sides' entrance flags (FUN_00301c68 / FUN_00301c88; phase 6 reads side 0)
var saved_record := {}                    # 0x5409c0: the run record at the battle's start (FUN_00301050)
var saved_table := {}                     # 0x5409e8: a record battle's table record at its start, {} none
var answer := ANSWER_NONE                 # DAT_0041a1f2
var entry_name := ""                      # 0x540cde: the summary's name entry's name (FUN_002b46f0), the registration's


func _init(t: LegendTable, r: GameRng) -> void:
	table = t
	rng = r


func _rand(n: float) -> int:
	return int(StageAnim.chop(rng.mrg_float() * n))


## FUN_002fdfc8: a run of fighter `fighter` in variant `k`: Lv 1, all stats 1, the target `target_id` (a random record's fighter
## when below 0) and a random course when `draw_course` (the human fighter's +0x39bc is 0, [L]).
func start(fighter: int, k: int, target_id := -1, draw_course := true) -> void:
	record = {"id": fighter, "k": k, "lv": 1, "wins": 0, "stats": PackedByteArray([1, 1, 1, 1]), "serial": 0, "exp": 0,
		"time": 0, "tag": 0, "name": ""}
	entries = PackedByteArray()
	entries.resize(BATTLES + 1)
	variants = PackedByteArray()
	variants.resize(BATTLES + 1)
	for b in range(1, BATTLES + 1):
		variants[b] = VARIANT_UNSET
	types = PackedByteArray()
	types.resize(BATTLES + 1)
	battle = 0
	rank = 0
	flags = 0
	pool = 0
	type = 0
	generated = {}
	results = []
	enter = PackedByteArray([1, 1])
	saved_record = {}
	saved_table = {}
	answer = ANSWER_NONE                  # FUN_002fdfc8 (the block 0x540998 .. 0x540cec cleared: the name too)
	entry_name = ""
	rows = []
	for b in BATTLES:
		var r := PackedInt32Array()
		r.resize(ROWS)
		rows.append(r)
	target = target_id
	if target < 0:
		var i := _rand(LegendTable.RECORDS)
		target = table.records[0 if i >= LegendTable.RECORDS else i].id
	course = 0
	if draw_course:
		course = _rand(COURSE_COUNT)
		if course >= COURSE_COUNT:
			course = 0


## FUN_002ff270(0, 1): the run's level, refreshed from its EXP.
func level() -> int:
	record.lv = Legend.level(record.exp)
	return record.lv


func course_byte(b: int) -> int:
	return COURSES[course][b - 1]


## FUN_002ff388: `id` (low 7 bits) when it may be this battle's generated opponent, else 0.
func accepts(id: int) -> int:
	var u := id & 0x7f
	if id == 0 or u == record.id or u == target:
		return 0
	for i in TOP_RECORDS:
		if table.records[i].id == u:
			return 0
	for b in range(1, battle):
		if entries[b] == u:
			return 0
	if u in EXCLUDED:
		return 0
	for b in range(battle, BATTLES):
		var c := course_byte(b)
		if c & RECORD_BIT == 0 and c == u:
			return 0
	return u


## FUN_002ff4f8: a fighter of ROSTER that accepts() takes, 0 after ROSTER_TRIES draws.
func roster_pick() -> int:
	for _i in ROSTER_TRIES:
		var id: int = ROSTER[rng.ai_rand(ROSTER.size()) & 0xff]
		if accepts(id) != 0:
			return id
	return 0


## FUN_002ff570: this battle's generated opponent and its type, from the course byte.
func generate() -> int:
	var c := course_byte(battle)
	var id := 0
	if c & RECORD_BIT == 0:
		id = accepts(c)
		type = _rand(RANDOM_TYPES)
	else:
		var g := c & 0x7f
		if g > GROUP_MAX:
			g = 0
		var pairs: Array = GROUPS[g]
		var n := pairs.size() / 2
		var i := GameRng.tmod(_rand(GROUP_PICK), n)
		if i >= n:
			i = 0
		for _t in n:
			if accepts(pairs[2 * i]) != 0:
				type = pairs[2 * i + 1]
				id = pairs[2 * i]
				break
			i = (i + 1) % n
	if id == 0:
		id = roster_pick()
		if id == 0:
			id = FALLBACK_ID
		type = _rand(RANDOM_TYPES)
	types[battle] = type
	entries[battle] = id
	return id


## The table index of a record opponent (rank 1 .. 4).
func _rank_index() -> int:
	if rank == 4:
		return table.index_of(target if battle != BATTLES else record.id)
	return rank - 1


## Moves to the next battle and picks its opponent (FUN_002ffc80); -> the fighter id.
func next_battle() -> int:
	battle += 1
	return opponent()


## FUN_002ffc80 + FUN_002ff7a0: this battle's opponent.
func opponent() -> int:
	rank = 0
	if battle == RECORD_BATTLE:
		if target == record.id:
			rank = 2 if table.records[0].id == record.id else 1
		else:
			rank = 4
	elif battle == BATTLES:
		var own: int = table.records[table.index_of(record.id)].id
		rank = 4
		for k in 3:
			if table.records[k].id == own:
				rank = k + 1
	if rank >= 1 and rank <= 4:
		var i := _rank_index()
		if rank == 4 and i < 3:
			rank = i + 1
		var id: int = table.records[i].id
		entries[battle] = id | RECORD_BIT
		return id
	if entries[battle] != 0:
		return entries[battle] & 0x7f
	var id := generate()
	var lv := maxi(level() + _rand(LV_SPREAD) - LV_DROP, 1)
	var stats := PackedByteArray([0, 0, 0, 0])
	var base := int(StageAnim.chop(EeMem.f(float(lv)) * Legend.POINTS_PER_LEVEL))
	for s in 4:
		stats[s] = mini(base * int(TYPES[type][s]) / 100 + 1, Legend.STAT_MAX)
	generated = {"id": id, "k": 0, "lv": lv, "stats": stats}
	return id


func is_record_battle() -> bool:
	return entries[battle] & RECORD_BIT != 0


## FUN_002ff970: the opponent's variant (the mirror rule for a generated one).
func opponent_variant() -> int:
	if rank >= 1 and rank <= 4:
		var v: int = table.records[_rank_index()].k
		variants[battle] = v
		return v
	if variants[battle] < VARIANTS:
		if record.id == entries[battle] and record.k == variants[battle]:
			variants[battle] = record.k ^ 1
		return variants[battle]
	var v := _rand(VARIANTS)
	if v == record.k:
		v ^= 1
	variants[battle] = v
	return v


## FUN_00301050 (FUN_001a1318's Legend case, after the battle's opponent FUN_002ffc80 and variant FUN_002ff970): the run record
## kept (0x5409c0); a record battle keeps its table record (0x5409e8), any other clears that copy; the flags DAT_00540a28 cleared.
## Not ported: FUN_00300ee0, which for battle > 1 books the last battle's record change (the flags) in the board's statistics
## (0x455980: bookkeeping, out of the port's scope).  [C code]
func backup() -> void:
	saved_record = _copy(record)
	saved_table = _copy(table.record_of(entries[battle] & 0x7f)) if is_record_battle() else {}
	flags = 0


## FUN_003011e8 (the resumption FUN_001a22e0 after a versus the champion won; DAT_0041a0dc = DAT_00419854, the battle the challenge
## stopped): battle `n` again with the run record of its start (`backup`), with the human block's fighter +0x2368 and variant
## +0x236a when they differ (`id` / `k`, -1 none); a record battle's table record written back where its fighter's record is
## (FUN_002ffc08, no sort), the copy cleared and the flags 0; the battle's soul-point rows cleared (0x540a0c + n x 0x48).  The
## port's list of the battles' results drops battle n's (the game's per-battle slots are written again).  [C code]
func restore(n: int, id := -1, k := -1) -> void:
	battle = n
	if not saved_record.is_empty():
		record = _copy(saved_record)
	if id >= 0 and id != record.id:
		record.id = id
	if k >= 0 and k != record.k:
		record.k = k
	if not saved_table.is_empty():
		table.records[table.index_of(int(saved_table.id))] = _copy(saved_table)
		saved_table = {}
		flags = 0
	if n >= 1 and n <= BATTLES:
		var r := PackedInt32Array()
		r.resize(ROWS)
		rows[n - 1] = r
	if results.size() > n - 1:
		results.resize(maxi(n - 1, 0))


## A record's copy (its stats its own).
static func _copy(r: Dictionary) -> Dictionary:
	var c := r.duplicate()
	if c.has("stats"):
		c.stats = (r.stats as PackedByteArray).duplicate()
	return c


## FUN_002feef0(1, ..): the opponent's record (a table record, or the generated one).
func opponent_record() -> Dictionary:
	if rank >= 1 and rank <= 4:
		return table.records[_rank_index()]
	return generated


## FUN_003003e8 after the bout: a lost record battle counts a win for the record; the human's entrance flag goes to 0 (the next
## battles start without its entrance).  `won`: the human side won.
func finish_battle(won: bool) -> void:
	results.append(won)
	if is_record_battle():
		rank = 0
		if not won:
			table.add_win(entries[battle])
			flags |= FLAG_LOST
	enter[0] = 0


## FUN_00301740: the battle's soul-point rows.  `bout` (the viewer's result): "time" (DAT_00419794), "life_scale" / "life"
## (fighter +0x3a00 / +0x3a0c), "end" (DAT_0041974a), "karma" (LegendKarma.counter, row 9) and "run" (Bout.run_state: its
## "stats" block holds the battle's record).
func score(won: bool, bout: Dictionary) -> PackedInt32Array:
	var r := PackedInt32Array()
	r.resize(ROWS)
	var run: Dictionary = bout.get("run", {})
	var stats: PackedByteArray = run.get("stats", PackedByteArray())
	var record := BattleStats.RECORDS - BattleStats.BASE + BattleStats.RECORD_SIZE * battle
	var word := func(off: int) -> int:
		return stats.decode_s32(record + off) if record + off + 4 <= stats.size() else 0
	if won:
		var t: int = bout.get("time", 0)
		r[0] = t * t / 10 * 100
		r[1] = GameRng.tdiv(int(StageAnim.chop(EeMem.f(bout.get("life_scale", 0.0)) * EeMem.f(bout.get("life", 0.0)))), 2) * 100
		r[2] = BONUS if bout.get("end", 0) == END_PERFECT else 0
		if is_record_battle():
			r[10] = GameRng.tdiv(table.record_of(entries[battle] & 0x7f).lv, 2) * 100 + RECORD_ROW_BASE
		else:
			r[10] = BATTLE_ROW_STEP * battle + BATTLE_ROW_BASE
		if bout.get("end", 0) == END_RING_OUT:
			r[13] = BONUS
		else:
			var over: float = stats.decode_float(record + OVERKILL_WORD) if record + OVERKILL_WORD + 4 <= stats.size() else 0.0
			r[ROW_OVERKILL] = GameRng.tdiv(int(over), 3) * 100
	for e in COUNT_ROWS:
		r[e[0]] = int(word.call(e[1])) * int(e[2])
	for e in RISING_ROWS:
		var sum := 0
		for n in int(word.call(e[1])):
			sum += nth_value(n + 1, e[2], e[3], e[4])
		r[e[0]] = sum
	r[ROW_COMBO] = int(bout.get("karma", 0))
	rows[battle - 1] = r
	return r


## FUN_00301550's rising bonus: the value of the n-th event (0 for none), `first`, then `step` more an event while below
## `cap`.
static func nth_value(n: int, first: int, step: int, cap: int) -> int:
	if n <= 0:
		return 0
	var v := first
	for _i in n - 1:
		if v < cap:
			v += step
	return v


## FUN_00300588.
func battle_sum(b: int) -> int:
	var s := 0
	for v in rows[b - 1]:
		s += v
	return s


## FUN_002c04b8's step: the EXP counted in one frame of a `total` with `left` to go ([L] the root, trunc(sqrt) / 10 x 10).
static func exp_chunk(total: int, left: int) -> int:
	return mini(maxi(int(sqrt(float(total))) / EXP_CHUNK * EXP_CHUNK, EXP_CHUNK), left)


## FUN_00300550: EXP += n.
func add_exp(n: int) -> void:
	record.exp = (record.exp + n) & 0xffffffff


## FUN_00300698: the status points of the levels gained (the Lv still the old one), in DAT_00540a20; the result screen places
## its own copy (+0x7c), so the word keeps this value [C code, work/captures/legend_screens1.json: 26 after the points went].
func make_pool() -> int:
	pool = Legend.level_points(record.exp, record.lv)
	return pool


## FUN_002ff208(0, stat, d) from the result screen: the run's stat `stat` by `d` (the screen checks the pool and the bounds; the
## skill masks it also refreshes, FUN_002fef98, are a function of the stats: Legend.mask_group).
func add_stat(stat: int, d: int) -> void:
	record.stats[stat] += d


## FUN_002c0d28's passes: `points` to the lowest stats below RUN_STAT_MAX -> the points each stat took.
func distribute(points: int) -> PackedInt32Array:
	return LegendTable.distribute_up(record.stats, points, RUN_STAT_MAX)


## FUN_00300788: the record beaten this battle (its id), 0 when the human lost or the opponent was generated.
func beaten_record() -> int:
	if battle < 1 or results.size() < battle or not results[battle - 1] or not is_record_battle():
		return 0
	return entries[battle] & 0x7f


## FUN_00300828: the human beat its record in a battle with at least that record's EXP.
func can_register() -> bool:
	var id := beaten_record()
	return id != 0 and table.record_of(id).exp <= record.exp


## The result scene's state 7: what follows this battle's result screen.
func change_kind() -> Change:
	if battle < BATTLES:
		if not is_record_battle():
			return Change.NONE
		return Change.CHOICE if beaten_record() != 0 else Change.NOTICE
	if beaten_record() == 0:
		return Change.POWER_UP
	return Change.REGISTER if can_register() else Change.CHOICE


## The battles with a round the human lost (FUN_00300af8's count: the per-battle records' rounds-lost words; one round wins a
## Legend battle and a draw counts for neither side, so a lost round is a lost battle).
func losses() -> int:
	return results.count(false)


## FUN_00300be8 on this battle's record.  -> the record's stat points (LegendTable.distribute_up with RECORD_STAT_MAX).
func strengthen() -> int:
	flags |= FLAG_STRENGTHEN
	return table.strengthen(entries[battle] & 0x7f, battle, beaten_record() != 0, record.exp, level(), losses())


## FUN_00300d78 on this battle's record.  -> the points it loses (LegendTable.distribute_down).
func weaken() -> int:
	flags |= FLAG_WEAKEN
	return table.weaken(entries[battle] & 0x7f, record.exp, level(), losses())


## FUN_00300890: the run becomes its fighter's Legend record (its table slot; the summary sorts the table later).
func register(name: String, now: int) -> int:
	level()
	return table.register(record, name, now)
