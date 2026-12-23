class_name Roster
extends RefCounted
## The playable roster and the way a bout picks the files of a fighter: the rows of the game's tables (docs/04 2.2, B03
## 0x4c4050 roster rows, 0x4c417e id -> row, 0x4285c8 fighter info) and the three slot functions sc3_char_pkg_slot (0x1d5d70),
## sc3_weapon_pkg_slot (0x1d5e00) and sc3_motion_slot (0x1d5f10), docs/04 2.2.1.  A fighter is picked by (id, k, w): the fighter
## id, the variant k 0..5 of its CHAR block (costume = k & 1, colour = k >> 1) and the weapon index w 0..7 of its WEAP group (the
## costume's weapon unless the select says otherwise).  The row index is the CHAR block k of root-a5.md 1.

const CHAR_FIRST := 8                  # first CHAR slot; a row's half A is 8 + 6 r .. 13 + 6 r
const BLOCK := 6                       # variants per row: 2 costumes x 3 colours
const OTHER_VOICE := 180               # half B: the same slots + 180 (the voice flag's other language, docs/04 2.2)
const WEAPON_FIRST := 368              # a row's WEAP group is 368 + 8 r .. 375 + 8 r
const WEAPONS := 8
const COSTUME_WEAPONS := 2             # w = 0 / 1 are the weapons of the two costumes (w = k & 1)
const RANDOM_ID := 0x25               # Olcadan: the random-fighter id (FUN_001e7320, FUN_001a1568), docs/04 2.2.1
const RANDOM_WEAPON := 7               # the weapon index sc3_player_set_fighter / FUN_001a1490 give it
const PICK_IDS := 0xf0                 # DAT_00522d20: a side's recent picks, a byte per fighter id
const PICK_RECENT := 10                # ... of the last pick
const PICKS_PER_LOAD := 2              # a load picks twice for the random-fighter id (`load_picks`)

## [fighter id, KH11 slot of the row (s4), alt-voice flag (s2), variant limit (info +0x10), home stage id (docs/04 2.2)].  The
## names are the executable's (`name_of`: TextBank's profile names), not the sources' (docs/08 section 2).
const ROWS := [
	[1, 608, 1, 26, 6],
	[2, 610, 1, 26, 8],
	[3, 612, 1, 26, 14],
	[4, 614, 1, 26, 11],
	[5, 616, 0, 26, 13],
	[6, 618, 1, 26, 3],
	[7, 620, 1, 26, 12],
	[8, 622, 1, 26, 9],
	[9, 624, 1, 26, 24],
	[11, 625, 1, 26, 7],
	[12, 627, 1, 26, 15],
	[13, 629, 1, 26, 22],
	[14, 631, 0, 26, 10],
	[15, 633, 1, 26, 17],
	[17, 635, 1, 26, 12],
	[18, 637, 1, 26, 10],
	[19, 639, 0, 1, 18],
	[20, 641, 1, 26, 19],
	[21, 643, 1, 26, 21],
	[22, 645, 1, 26, 5],
	[23, 647, 1, 26, 23],
	[26, 649, 1, 26, 1],
	[30, 651, 1, 26, 9],
	[34, 652, 1, 26, 20],
	[35, 654, 1, 26, 4],
	[36, 656, 1, 26, 2],
	[37, 658, 1, 26, 16],
	[38, 660, 1, 26, 25],
	[39, 661, 0, 4, 25],
	[48, 662, 1, 26, 21],
]
const COL_ID := 0
const COL_KH11 := 1
const COL_ALT_VOICE := 2
const COL_LIMIT := 3
const COL_HOME := 4

## sc3_motion_slot's remap of the resource id before the row lookup: Abyss plays Zasalamel's pack, Night Terror Nightmare's.
## 0x28 .. 0x2a (FUN_001d5fa8's +0x2324 remap) have no row of their own and are not fighters of the roster.
const MOTION_REMAP := {0x26: 0x24, 0x27: 0x11, 0x28: 0x54, 0x29: 0x46, 0x2a: 0x17}
## Olcadan is the random-fighter id: his bout takes another fighter's resources (docs/04 2.2.1), so he has no pack to load; his own
## row's KH11 slot 658 is a small file.
const NO_PACK := [RANDOM_ID]
## The ids FUN_001e7040(id, 4, 0) lets the random-fighter pick choose from (docs/04 2.2.1).
const RANDOM_POOL := [1, 2, 3, 4, 5, 6, 7, 8, 9, 0xb, 0xc, 0xd, 0xe, 0xf, 0x11, 0x12, 0x14, 0x15, 0x16, 0x17, 0x1a, 0x1e, 0x22, 0x23,
	0x24, 0x30]

## The number of weapons the game draws a fighter's weapon index from: the records {id, count, 0, 0} of the table at B03 0x455588
## (FUN_0026ab68 looks an id 1 .. 0x54 up in it; FUN_00261038, which every computer-chosen fighter's weapon goes through, picks
## floor(count x rand) and 0 for an id without a record).  The table also holds the non-roster ids 0x28 .. 0x54; Hwang, Inferno
## and Li Long have no record.  Abyss's 2 and Night Terror's 1 are the costume weapons the old-format packages 590 .. 599 follow.
const WEAPON_COUNTS := {1: 8, 2: 8, 3: 8, 4: 8, 5: 8, 6: 8, 7: 8, 8: 8, 11: 8, 12: 8, 13: 8, 14: 8, 15: 8, 17: 8, 18: 8, 20: 8,
	21: 8, 22: 8, 23: 8, 26: 8, 34: 8, 35: 8, 36: 8, 37: 8, 38: 2, 39: 1, 48: 6}

## The character select's grid (docs/04 2.2.2): the 30 cells of the records at B03 0x4d2c40 (12 bytes, the cell code is the u16 at
## +2), 10 columns x 3 rows.  A code below 0xf0 is the fighter id on the cell, GRID_RANDOM the RANDOM cell and GRID_EMPTY a hole
## (cells 4 and 5, no cell is built for them).  The arcade's grid has Hwang (cell 29) and Li Long (20) and no Inferno, Abyss or
## Night Terror: those are not offered by the select.
const GRID_COLUMNS := 10
const GRID_RANDOM := 0xf0
const GRID_EMPTY := 0xf8
const GRID := [0x24, 0x17, 0x03, 0x01, 0xf8, 0xf8, 0x0b, 0x12, 0x05, 0x23,
	0x0c, 0x0d, 0x04, 0x02, 0x07, 0x11, 0x1a, 0x16, 0x15, 0x22,
	0x1e, 0x0f, 0x08, 0x06, 0xf0, 0x30, 0x25, 0x14, 0x0e, 0x09]
## The neighbour table at B03 0x4d2bc8 (4 bytes a cell: the cell the pad's left (0x800), up (0x2000), right (0x400) and down
## (0x1000) bit leads to, FUN_0026a5f0 / 0026a608 / 0026a638 / 0026a620 as read by sc3_charselect_main).  The rows wrap, the
## holes are skipped, and the cells below the holes (14, 15) and under them (24, 25) are each other's up and down.
const GRID_NEIGHBOURS := [
	[9, 20, 1, 10], [0, 21, 2, 11], [1, 22, 3, 12], [2, 23, 6, 13], [0, 0, 0, 0], [0, 0, 0, 0], [3, 26, 7, 16], [6, 27, 8, 17],
	[7, 28, 9, 18], [8, 29, 0, 19],
	[19, 0, 11, 20], [10, 1, 12, 21], [11, 2, 13, 22], [12, 3, 14, 23], [13, 24, 15, 24], [14, 25, 16, 25], [15, 6, 17, 26],
	[16, 7, 18, 27], [17, 8, 19, 28], [18, 9, 10, 29],
	[29, 10, 21, 0], [20, 11, 22, 1], [21, 12, 23, 2], [22, 13, 24, 3], [23, 14, 25, 14], [24, 15, 26, 15], [25, 16, 27, 6],
	[26, 17, 28, 7], [27, 18, 29, 8], [28, 19, 20, 9]]
## The stage select's grid (the records at B03 0x4d2da8, docs/04 2.2.2): the same 30 cells and neighbour table, a cell holding a
## stage id with the layout in bits 8 .. 11 (the stage setter FUN_001e9250 takes a code above 0xff as stage | layout << 8: 0x209 =
## stage 9, layout 2, whose record names it Lakeside Coliseum (Day)), STAGE_EMPTY for the holes and GRID_RANDOM at the RANDOM cell.
## A record's +8 is the stage name's text id (0x6000192 = text 401): STAGE_TEXT_IDS, 0 for the holes and the RANDOM cell
## (no name, docs/04 2.2.2 "The stage name").
const STAGE_EMPTY := 0xff
const STAGE_GRID := [0x02, 0x17, 0x0e, 0x06, 0xff, 0xff, 0x07, 0x0a, 0x0d, 0x04,
	0x0f, 0x16, 0x0b, 0x08, 0x0c, 0x12, 0x01, 0x05, 0x15, 0x14,
	0x209, 0x11, 0x09, 0x03, 0xf0, 0x19, 0x10, 0x13, 0x20a, 0x18]
const STAGE_TEXT_IDS := [0x6000181, 0x6000196, 0x600018e, 0x6000185, 0, 0, 0x6000186, 0x6000189, 0x600018d, 0x6000183,
	0x6000199, 0x6000195, 0x600018b, 0x6000187, 0x600018c, 0x6000197, 0x600017e, 0x6000184, 0x6000194, 0x6000193,
	0x6000192, 0x600019b, 0x6000190, 0x6000182, 0, 0x6000198, 0x600019c, 0x600018f, 0x600018a, 0x600019a]
const STAGE_LAYOUT_SHIFT := 8
const STAGE_LAYOUT_MASK := 0xf
## The stages a random stage is drawn from (B03 0x455450: 30 (stage id, layout) byte pairs, FUN_0026aa50): the stage select's
## RANDOM cell and a versus bout without the stage select.  A draw avoids the last RANDOM_STAGE_HISTORY picks (the u16 stage |
## layout << 8 at 0x455448, 0x00ff at boot) with at most RANDOM_STAGE_TRIES draws, the last one taken as it is.
const RANDOM_STAGES := [[6, 0], [8, 0], [14, 0], [11, 0], [13, 0], [3, 0], [12, 0], [9, 0], [24, 0], [7, 0], [15, 0], [22, 0],
	[10, 2], [17, 0], [12, 0], [10, 0], [18, 0], [19, 0], [21, 0], [5, 0], [23, 0], [1, 0], [9, 2], [20, 0], [4, 0], [2, 0],
	[16, 0], [25, 0], [25, 0], [21, 0]]
const RANDOM_STAGE_HISTORY := 4
const RANDOM_STAGE_TRIES := 4
const RANDOM_STAGE_NONE := 0xff
const DIR_LEFT := 0
const DIR_UP := 1
const DIR_RIGHT := 2
const DIR_DOWN := 3
## The cell the fighter-id lookup falls back to (FUN_0026a3e8's default: the index of the 0xf0 cell): the RANDOM cell.
const GRID_START := 24
## The cells a new game's sides start on (FUN_0019e9f0 / FUN_0019ea20 [B03]: the fighter object's cell code +0x235e = 0x24 for P1,
## 0x23 for P2, its variant +0x2360 = the side): Zasalamel, Tira in costume B.  [C code + capture reload_standard1.json]
const SIDE_START := [0x24, 0x23]



static func count() -> int:
	return ROWS.size()


## The row (= CHAR block) of a fighter id, -1 for an id outside the roster (sc3_roster_row's id table).
static func row_of(id: int) -> int:
	for r in ROWS.size():
		if ROWS[r][COL_ID] == id:
			return r
	return -1


static func id_of(row: int) -> int:
	return ROWS[row][COL_ID] if row >= 0 and row < ROWS.size() else -1


## Side `s`'s start in the character select with a new game or as a challenger: {code: the cell's code, k: the variant}.
static func new_start(s: int) -> Dictionary:
	return {"code": SIDE_START[s], "k": s}


## The code of grid cell `cell` (GRID), GRID_EMPTY for a cell outside the grid.
static func grid_code(cell: int) -> int:
	return GRID[cell] if cell >= 0 and cell < GRID.size() else GRID_EMPTY


## The grid cell of fighter `id`, -1 for one the select has no cell for (Inferno, Abyss, Night Terror and the ids outside the roster).
static func cell_of(id: int) -> int:
	return GRID.find(id) if id < GRID_RANDOM else -1


## The stage id and layout of stage-grid cell `cell` as Vector2i, (-1, -1) for a hole, the RANDOM cell or a cell outside the grid.
static func stage_of_cell(cell: int) -> Vector2i:
	if cell < 0 or cell >= STAGE_GRID.size() or STAGE_GRID[cell] == STAGE_EMPTY or STAGE_GRID[cell] == GRID_RANDOM:
		return Vector2i(-1, -1)
	return stage_of_code(STAGE_GRID[cell])


## The stage id and layout of a stage code (FUN_001e9250: a code above 0xff is stage | layout << 8).
static func stage_of_code(code: int) -> Vector2i:
	return Vector2i(code & 0xff, (code >> STAGE_LAYOUT_SHIFT) & STAGE_LAYOUT_MASK)


## The stage code of a stage id and layout (`stage_of_code`'s inverse, as the stage setters write DAT_00419688).
static func stage_code(at: Vector2i) -> int:
	return at.x | at.y << STAGE_LAYOUT_SHIFT


## The cell the pad direction `dir` (DIR_*) leads to from `cell`: the neighbour table's entry.
static func grid_step(cell: int, dir: int) -> int:
	return GRID_NEIGHBOURS[cell][dir]


## Fighter `id`'s name in capitals (sc3_profile_name_upper: TextBank's profile names, the executable's), FIGHTER <id> without
## the bank or a profile record.
static func name_of(id: int) -> String:
	var n := TextBank.shared().fighter_name(id)
	return n if n != "" else "FIGHTER %d" % id


static func has_alt_voice(id: int) -> bool:
	var r := row_of(id)
	return r >= 0 and ROWS[r][COL_ALT_VOICE] != 0


static func home_stage(id: int) -> int:
	var r := row_of(id)
	return ROWS[r][COL_HOME] if r >= 0 else -1


## The text id of a stage's name: the stage grid record's (STAGE_TEXT_IDS) of its layout's cell, else of the stage's own cell
## (layout 0: the layouts the grid does not hold share it); 0 for a stage off the grid.
static func stage_text_id(stage_id: int, layout := 0) -> int:
	var c := STAGE_GRID.find(stage_id | layout << STAGE_LAYOUT_SHIFT)
	if c < 0:
		c = STAGE_GRID.find(stage_id)
	return STAGE_TEXT_IDS[c] if c >= 0 and stage_id != GRID_RANDOM and stage_id != STAGE_EMPTY else 0


## The stage's name in English (the remake's own labels; the select draws the bank's language, SelectView2D), "stage <id>" without
## the bank or a name.
static func stage_name(stage_id: int, layout := 0) -> String:
	return TextBank.shared().text_in(stage_text_id(stage_id, layout), true, "stage %d" % stage_id)


## The variants the select offers: min(info +0x10, 6) (FUN_001e8890).
static func variants(id: int) -> int:
	var r := row_of(id)
	return mini(ROWS[r][COL_LIMIT], BLOCK) if r >= 0 else 0


## The CHAR slot of (id, k) (sc3_char_pkg_slot): half B (the other voice language) only for a fighter with an alt voice, k above
## 5 -> 0 and k above the variant limit clamped to it (sc3_player_set_fighter).  -1 for an id outside the roster.
static func char_slot(id: int, k: int, voice_b := false) -> int:
	var r := row_of(id)
	if r < 0:
		return -1
	var base := CHAR_FIRST + BLOCK * r + (OTHER_VOICE if voice_b and ROWS[r][COL_ALT_VOICE] != 0 else 0)
	return base + (0 if k > 5 else mini(k, ROWS[r][COL_LIMIT]))


## The WEAP slot of weapon index w (sc3_weapon_pkg_slot), -1 for an id outside the roster or a w outside the group's 0 .. 7 (which
## would name another fighter's package).
static func weapon_slot(id: int, w: int) -> int:
	var r := row_of(id)
	return WEAPON_FIRST + WEAPONS * r + w if r >= 0 and w >= 0 and w < WEAPONS else -1


## The weapon count of fighter `id` in the game's weapon table, 0 for an id without a record (WEAPON_COUNTS).
static func weapon_count(id: int) -> int:
	return WEAPON_COUNTS.get(id, 0)


## The weapon indices 0 .. n - 1 the select may offer fighter `id`: the table's count, never below the two costume weapons (the
## human select stores w = k & 1, so a fighter without a record still carries its costume's).
static func weapons_offered(id: int) -> int:
	return maxi(weapon_count(id), COSTUME_WEAPONS)


## The weapon index sc3_player_set_fighter gives when the select passes none: the costume's (k & 1), Olcadan's 7.
static func default_weapon(id: int, k: int) -> int:
	return RANDOM_WEAPON if id == RANDOM_ID else k & 1


## The variant word sc3_player_set_fighter stores in the fighter (+0x232e): k clamped to the fighter's limit (info +0x10); an id
## outside the roster keeps k.
static func variant_word(id: int, k: int) -> int:
	var r := row_of(id)
	return mini(k, ROWS[r][COL_LIMIT]) if r >= 0 else k


static func costume_of(k: int) -> int:
	return k & 1


## The variant k 0 .. 5 of a CHAR slot (half A or B): its offset in the row's block.
static func variant_of_slot(slot: int) -> int:
	return (slot - CHAR_FIRST) % OTHER_VOICE % BLOCK


static func colour_of(k: int) -> int:
	return k >> 1


static func variant_of(costume: int, colour: int) -> int:
	return (colour << 1) | (costume & 1)


## The resource id sc3_motion_slot looks the KH11 file up with.
static func resource_id(id: int) -> int:
	return MOTION_REMAP.get(id, id)


## The KH11 slot a bout loads for fighter `id` (sc3_motion_slot): its resource id's row s4; -1 when that row is not in the roster.
static func kh11_slot(id: int) -> int:
	var r := row_of(resource_id(id))
	return ROWS[r][COL_KH11] if r >= 0 else -1


## The KH11 slot of fighter `id` in game mode 10, the demonstration (EnbuDemo): sc3_motion_slot (B03 0x1d5f10) adds 1 to the row's
## s4 while DAT_0041971e is 10, so the fighter plays the small file after its pack, its kata (docs/04 2.2) [C code]; -1 as kh11_slot.
static func demo_slot(id: int) -> int:
	var s := kh11_slot(id)
	return s + 1 if s >= 0 else -1


## The large motion pack a roster entry plays with (kh11_slot, as a main file), 0 without one (Olcadan).  Abyss and Night Terror
## play the packs of Zasalamel and Nightmare on their own models.
static func pack_of(row: int) -> int:
	if row < 0 or row >= ROWS.size() or NO_PACK.has(ROWS[row][COL_ID]):
		return 0
	return maxi(kh11_slot(ROWS[row][COL_ID]), 0)


static func is_random(id: int) -> bool:
	return id == RANDOM_ID


## FUN_001a1568's pick for the random-fighter id: `counters` (a side's recent picks, 0xf0 bytes by fighter id, DAT_00522d20) lose
## one each call; then ids below 49 are drawn until one is in RANDOM_POOL and its counter is not above a draw of 0 .. 5; the
## pick's counter goes to 10.  `rand`: a Callable giving floats in [0, 1) (FUN_00154d68).  Returns the fighter id.
static func pick_random(counters: PackedByteArray, rand: Callable) -> int:
	for i in counters.size():
		if counters[i] > 0:
			counters[i] -= 1
	while true:
		var id := int(float(rand.call()) * 49.0)
		if RANDOM_POOL.has(id) and counters[id] <= int(float(rand.call()) * 6.0):
			counters[id] = PICK_RECENT
			return id
	return -1


## Both sides' recent picks emptied (FUN_001a1528 on each side: DAT_00522d20).
static func no_picks() -> Array:
	var out := []
	for _s in 2:
		var c := PackedByteArray()
		c.resize(PICK_IDS)
		out.append(c)
	return out


## The random fighters of a load for the sides' fighter ids `ids` (docs/04 2.2.1 "Olcadan's reload"): the load's set-up picks for
## P1, then P2 (FUN_001a8b50, a battle's; FUN_001e27c8, a round's), then each side's loader picks again before it asks for the
## files (sc3_player_load_task_update state 1, B03 0x1e28e0), so the first pick only marks its counter.  Returns each side's
## fighter, -1 for a side whose fighter is its own.  `playable` (id -> bool): a pick without its files is drawn again (a partial
## asset set; the game has them all).  [C code + capture reload_standard1.json: both picks' counters on every load]
static func load_picks(ids: Array, counters: Array, rand: Callable, playable := Callable()) -> PackedInt32Array:
	var out := PackedInt32Array([-1, -1])
	for _k in PICKS_PER_LOAD:
		for s in 2:
			if not is_random(int(ids[s])):
				continue
			for _guard in 64:
				out[s] = pick_random(counters[s], rand)
				if not playable.is_valid() or playable.call(out[s]):
					break
	return out
