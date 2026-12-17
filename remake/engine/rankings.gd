class_name Rankings
extends RefCounted
## The rankings (the block 0x469070, docs/03-engine-and-game-flow.md 2.4.1 "The rankings"; B03 addresses): STANDARD at +0x08 (ten
## rows by clear time), VS at +0xa8 (ten rows by wins), LEGEND MODE at +0x148 (ten rows by the run's EXP) and LEGEND CHARACTERS
## at +0x210 (the 27 Legend records by EXP), saved in SAVE_PATH as the four lists in the game's rows after a magic, followed by
## the character usage counts (the bookkeeping block 0x455980 +0x34: 28 x 6 u16, kept here by the port).  A STANDARD row is
## {id, k, m, s, cs, name}: the fighter, its variant and the clear time as minutes / seconds / hundredths; a VS row {wins, id, k,
## name}; a LEGEND MODE row {value, id, k, lv, name}; a LEGEND CHARACTERS row {serial, exp, lv, id, k, name}.

const ROWS := 10
const ROW_SIZE := 16
const NAME_LEN := 10                       # a NUL follows
const STANDARD_NAME := 5                   # row bytes: id, k, m, s, cs, name
const VS_NAME := 4                         # row bytes: u16 wins, id, k, name
const LEGEND_ROW := 20                     # +0x148: u32 value, id, k, lv, name (+7), NUL
const LEGEND_NAME := 7
const CHARACTERS := 27                     # +0x210: u32 serial, u32 exp, u16 lv, id, k, name (+0xc), NUL, pad
const CHARACTER_ROW := 24
const CHARACTER_NAME := 0xc
const USAGE_ROWS := 28                     # 0x455980 +0x34: the 27 roster places and RANDOM (FUN_0026bb68), 6 variants each
const USAGE_VARIANTS := 6
const USAGE_MAX := 0xff00
const USAGE_RANDOM := 27
const BLOCK_SIZE := 2 * ROWS * ROW_SIZE + ROWS * LEGEND_ROW + CHARACTERS * CHARACTER_ROW + USAGE_ROWS * USAGE_VARIANTS * 2
const SAVE_PATH := "user://rankings.bin"
const SAVE_MAGIC := 0x52334353             # "SC3R"
const NOT_RANKED := -1
## The reset FUN_002b9c68: sc3_rank_name_list (STANDARD: these fighters and names, 20 .. 29 minutes, k 0), FUN_002b9f10 (VS:
## the same fighters and names with DEFAULT_WINS) and FUN_002ba118 (LEGEND MODE: the same with 10000 .. 1000 and levels 10 .. 1).
## The rows' names are sc3_rank_name_list's literals (`default_name`).
const DEFAULT_IDS := [0x24, 0x23, 0x22, 9, 0x1e, 0x30, 1, 3, 0xb, 0x17]
const DEFAULT_MINUTES := 20
const DEFAULT_WINS := [5, 4, 4, 3, 3, 2, 2, 1, 1, 1]
const DEFAULT_LEGEND_TOP := 10000          # row i: 10000 - 1000 i, level 10 - i
const DEFAULT_LEGEND_STEP := 1000
## The roster order of the LEGEND CHARACTERS reset (FUN_002ba3c8: DAT_004d7480, level 40 - row, the EXP of that level, the
## fighter's name) and of the usage counts (DAT_004c26a0: FUN_001b1bd8 / FUN_001b1b60; the CHARACTER USAGE page's DAT_004d5d18).
const ROSTER := [36, 35, 34, 9, 30, 48, 1, 3, 11, 23, 18, 5, 21, 7, 17, 12, 22, 13, 4, 2, 26, 6, 20, 37, 8, 15, 14]
const DEFAULT_CHARACTER_LV := 40

var standard: Array = []
var vs: Array = []
var legend: Array = []
var characters: Array = []
var usage := PackedInt32Array()            # USAGE_ROWS x USAGE_VARIANTS


func _init() -> void:
	reset()


func reset() -> void:
	standard = []
	vs = []
	legend = []
	characters = []
	for i in ROWS:
		standard.append({"id": DEFAULT_IDS[i], "k": 0, "m": DEFAULT_MINUTES + i, "s": 0, "cs": 0, "name": default_name(i)})
		vs.append({"wins": DEFAULT_WINS[i], "id": DEFAULT_IDS[i], "k": 0, "name": default_name(i)})
		legend.append({"value": DEFAULT_LEGEND_TOP - DEFAULT_LEGEND_STEP * i, "id": DEFAULT_IDS[i], "k": 0, "lv": ROWS - i,
			"name": default_name(i)})
	for i in CHARACTERS:
		var lv := DEFAULT_CHARACTER_LV - i
		characters.append({"serial": 0, "exp": Legend.level_exp(lv), "lv": lv, "id": ROSTER[i], "k": 0, "name": fighter_name(ROSTER[i])})
	usage = PackedInt32Array()
	usage.resize(USAGE_ROWS * USAGE_VARIANTS)


## sc3_profile_name_upper(id, 0) as the rankings use it: the fighter's name in capitals (the profile record's +4, Roster.name_of),
## fighter 2's own literal (FUN_002ba3c8, FUN_001a2750; NameEntry.mina_name).
static func fighter_name(id: int) -> String:
	return NameEntry.mina_name() if id == NameEntry.MINA else _clip(Roster.name_of(id))


## Default row i's name: sc3_rank_name_list's literal (TextBank.rank_defaults: the executable's), else DEFAULT_IDS[i]'s name.
static func default_name(i: int) -> String:
	var d := TextBank.shared().rank_defaults()
	return d[i] if i < d.size() else Roster.name_of(DEFAULT_IDS[i])


## A time in hundredths (minutes x 6000 + seconds x 100 + hundredths, as FUN_002ba588 compares them).
static func time_of(r: Dictionary) -> int:
	return int(r.m) * 6000 + int(r.s) * 100 + int(r.cs)


## FUN_002ba588: the STANDARD place of a clear time in hundredths, the first row that is not faster (an equal time goes before
## it), NOT_RANKED after the tenth.
func standard_place(time_cs: int) -> int:
	for i in ROWS:
		if time_cs <= time_of(standard[i]):
			return i
	return NOT_RANKED


## FUN_002ba660: the VS place of a win count, the first row with no more wins.
func vs_place(wins: int) -> int:
	for i in ROWS:
		if int(vs[i].wins) <= wins:
			return i
	return NOT_RANKED


## FUN_002ba780: `r` ({id, k, m, s, cs, name}) goes in at its place, the rows below shift down and the tenth drops out; returns
## the place (NOT_RANKED: nothing changed).
func insert_standard(r: Dictionary) -> int:
	var at := standard_place(time_of(r))
	if at != NOT_RANKED:
		_insert(standard, at, {"id": r.id, "k": r.k, "m": r.m, "s": r.s, "cs": r.cs, "name": _clip(r.name)})
	return at


## FUN_002ba880: the same for a VS row ({wins, id, k, name}).
func insert_vs(r: Dictionary) -> int:
	var at := vs_place(r.wins)
	if at != NOT_RANKED:
		_insert(vs, at, {"wins": r.wins, "id": r.id, "k": r.k, "name": _clip(r.name)})
	return at


## FUN_002ba6d0: the LEGEND MODE place of a run's EXP (the result record's +0x24, the run record's +0x10), the first row whose
## value is not above it (unsigned).
func legend_place(value: int) -> int:
	for i in ROWS:
		if int(legend[i].value) <= value:
			return i
	return NOT_RANKED


## FUN_002ba970: a LEGEND MODE row ({value, id, k, name}; its level FUN_002fe7c0 of the value) at its place.
func insert_legend(r: Dictionary) -> int:
	var at := legend_place(r.value)
	if at != NOT_RANKED:
		_insert(legend, at, {"value": r.value, "id": r.id, "k": r.k, "lv": Legend.level(r.value) & 0xff, "name": _clip(r.name)})
	return at


## FUN_002baa88: each LEGEND CHARACTERS row again from its fighter's Legend record (serial +0xc, EXP +0x10, Lv, variant, name;
## FUN_00300708 -> FUN_002ffc08, record 0 for a fighter not in the table), then a bubble sort by EXP, the larger first, ties
## keeping their order.
func rebuild_characters(table: LegendTable) -> void:
	for i in CHARACTERS:
		var c: Dictionary = characters[i]
		var at := table.index_of(int(c.id))
		var rec: Dictionary = table.records[at if at >= 0 else 0]
		characters[i] = {"serial": rec.serial, "exp": rec.exp, "lv": rec.lv, "id": rec.id, "k": rec.k, "name": _clip(rec.name)}
	for i in CHARACTERS:
		for j in range(CHARACTERS - 1, i, -1):
			if int(characters[j - 1].exp) < int(characters[j].exp):
				var t: Dictionary = characters[j - 1]
				characters[j - 1] = characters[j]
				characters[j] = t


## FUN_0026bb68: a confirmed pick counts once for its fighter's roster place (RANDOM's: the last row) and variant, at most 0xff00.
func book_usage(id: int, k: int) -> void:
	var row := USAGE_RANDOM if id < 0 else ROSTER.find(id)
	if row < 0 or k < 0 or k >= USAGE_VARIANTS:
		return
	var at := row * USAGE_VARIANTS + k
	usage[at] = mini(usage[at] + 1, USAGE_MAX)


## FUN_00284758 -> FUN_0026c3b0: the CHARACTER USAGE page's row `place`: {id, k, rate}, the fighters (RANDOM not) by their share
## of all the picks in percent, the larger first, ties in roster order; k the variant picked most (the first of equals).  With no
## picks at all the game leaves the shares unset (stack memory); the port takes 0 for all [L].
func usage_row(place: int) -> Dictionary:
	var sums := []
	var total := 0
	for i in CHARACTERS:
		var n := 0
		for k in USAGE_VARIANTS:
			n += usage[i * USAGE_VARIANTS + k]
		sums.append(n)
		total += n
	var rates := []
	for i in CHARACTERS:
		rates.append(0.0 if total == 0 else EeMem.f(EeMem.f(float(sums[i]) * 100.0) / float(total)))
	var pick := -1
	for i in CHARACTERS:
		var rank := 0
		for j in CHARACTERS:
			if j != i and (rates[i] < rates[j] or rates[i] == rates[j] and j < i):
				rank += 1
		if rank == place:
			pick = i
			break
	if pick < 0:
		return {"id": ROSTER[clampi(place, 0, CHARACTERS - 1)], "k": 0, "rate": 0.0}
	var best := 0
	for k in USAGE_VARIANTS:
		if usage[pick * USAGE_VARIANTS + best] < usage[pick * USAGE_VARIANTS + k]:
			best = k
	return {"id": ROSTER[pick], "k": best, "rate": rates[pick]}


static func _insert(rows: Array, at: int, r: Dictionary) -> void:
	rows.insert(at, r)
	rows.resize(ROWS)


static func _clip(name: String) -> String:
	return name.left(NAME_LEN)


## The lists in the game's rows: STANDARD (id, k, m, s, cs, name, NUL), VS (u16 wins, id, k, name, NUL, a pad byte), LEGEND MODE
## (u32 value, id, k, lv, name, NUL, pad), LEGEND CHARACTERS (u32 serial, u32 exp, u16 lv, id, k, name, NUL, pad), then the
## usage counts (u16).
func to_bytes() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(BLOCK_SIZE)
	for i in ROWS:
		var r: Dictionary = standard[i]
		var at := i * ROW_SIZE
		for j in 5:
			b[at + j] = int(r[["id", "k", "m", "s", "cs"][j]]) & 0xff
		_put_name(b, at + STANDARD_NAME, r.name)
		var v: Dictionary = vs[i]
		at = (ROWS + i) * ROW_SIZE
		b.encode_u16(at, int(v.wins) & 0xffff)
		b[at + 2] = int(v.id) & 0xff
		b[at + 3] = int(v.k) & 0xff
		_put_name(b, at + VS_NAME, v.name)
		var l: Dictionary = legend[i]
		at = _legend_at(i)
		b.encode_u32(at, int(l.value) & 0xffffffff)
		b[at + 4] = int(l.id) & 0xff
		b[at + 5] = int(l.k) & 0xff
		b[at + 6] = int(l.lv) & 0xff
		_put_name(b, at + LEGEND_NAME, l.name)
	for i in CHARACTERS:
		var c: Dictionary = characters[i]
		var at := _character_at(i)
		b.encode_u32(at, int(c.serial) & 0xffffffff)
		b.encode_u32(at + 4, int(c.exp) & 0xffffffff)
		b.encode_u16(at + 8, int(c.lv) & 0xffff)
		b[at + 10] = int(c.id) & 0xff
		b[at + 11] = int(c.k) & 0xff
		_put_name(b, at + CHARACTER_NAME, c.name)
	for i in usage.size():
		b.encode_u16(_usage_at() + 2 * i, usage[i])
	return b


## The lists back from `to_bytes`; false (and nothing changed) when the block has another size.
func from_bytes(b: PackedByteArray) -> bool:
	if b.size() != BLOCK_SIZE:
		return false
	var st := []
	var v := []
	var lg := []
	for i in ROWS:
		var at := i * ROW_SIZE
		st.append({"id": b[at], "k": b[at + 1], "m": b[at + 2], "s": b[at + 3], "cs": b[at + 4],
			"name": _get_name(b, at + STANDARD_NAME)})
		at = (ROWS + i) * ROW_SIZE
		v.append({"wins": b.decode_u16(at), "id": b[at + 2], "k": b[at + 3], "name": _get_name(b, at + VS_NAME)})
		at = _legend_at(i)
		lg.append({"value": b.decode_u32(at), "id": b[at + 4], "k": b[at + 5], "lv": b[at + 6], "name": _get_name(b, at + LEGEND_NAME)})
	var ch := []
	for i in CHARACTERS:
		var at := _character_at(i)
		ch.append({"serial": b.decode_u32(at), "exp": b.decode_u32(at + 4), "lv": b.decode_u16(at + 8), "id": b[at + 10],
			"k": b[at + 11], "name": _get_name(b, at + CHARACTER_NAME)})
	var u := PackedInt32Array()
	u.resize(USAGE_ROWS * USAGE_VARIANTS)
	for i in u.size():
		u[i] = b.decode_u16(_usage_at() + 2 * i)
	standard = st
	vs = v
	legend = lg
	characters = ch
	usage = u
	return true


static func _legend_at(i: int) -> int:
	return 2 * ROWS * ROW_SIZE + i * LEGEND_ROW


static func _character_at(i: int) -> int:
	return 2 * ROWS * ROW_SIZE + ROWS * LEGEND_ROW + i * CHARACTER_ROW


static func _usage_at() -> int:
	return _character_at(CHARACTERS)


static func _put_name(b: PackedByteArray, at: int, name: String) -> void:
	var n := name.to_ascii_buffer()
	for i in mini(n.size(), NAME_LEN):
		b[at + i] = n[i]


static func _get_name(b: PackedByteArray, at: int) -> String:
	var n := b.slice(at, at + NAME_LEN)
	var end := n.find(0)
	return (n if end < 0 else n.slice(0, end)).get_string_from_ascii()


func save(path := SAVE_PATH) -> bool:
	return SaveFile.write(path, SAVE_MAGIC, to_bytes(), "Rankings")


## Loads `path`; a missing or foreign file leaves the default lists (as a bad battery resets them, docs/03 6).
func load_from(path := SAVE_PATH) -> bool:
	reset()
	return from_bytes(SaveFile.read(path, SAVE_MAGIC, BLOCK_SIZE, "Rankings"))
