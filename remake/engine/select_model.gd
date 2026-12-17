class_name SelectModel
extends RefCounted
## The state of the character select (docs/08 phase 4): each side's grid cell (Roster.GRID), variant k (costume = k & 1, colour = k >> 1)
## and weapon index w, the stage, and the bout they make (resolve).  The select screen (select/select.gd) is only a view of it.
## The weapon is the costume's (w = k & 1) until the SELECT WEAPON step picks another of the fighter's weapons (Roster.weapons_offered, docs/04 2.2.1).
## Rules taken from the game (docs/04 2.2.1): the files of (id, k) are Roster.char_slot's; the random-fighter id (Olcadan's cell)
## picks a fighter at the start (Roster.pick_random) whose pack he plays with on his own body (the captured words: id and CHAR
## source 0x25, resource id the pick) and whose weapon k & 1 he carries: the select's confirm (B03 0x262f18 .. 0x262fc0) stores
## w = k & 1 over the 7 sc3_player_set_fighter gives him (7 only for a roulette roll of Olcadan that has not settled; a computer-chosen
## Olcadan keeps 7); two sides on the same fighter and variant get another variant for the second
## (Roster.other_variant).  The cells are the game's (Roster.GRID, B03 0x4d2c40: 30 cells, 10 x 3, Hwang and Li Long on it,
## Inferno, Abyss and Night Terror not), the pad moves along its neighbour table, and the RANDOM cell (0xf0) rolls a fighter and a
## variant (FUN_00268728, docs/04 2.2.2).  The stage is the stage select's (states 5 / 6 of sc3_charselect_main, shown in training
## and in a versus game with the operator's STAGE SELECT on): a cursor on the stage grid (Roster.STAGE_GRID) along the same neighbour
## table, starting on its RANDOM cell, whose stage is drawn from the random stage table when the cursor comes onto it (FUN_00269818).
## The game's buttons (docs/04 2.2.2): the pad directions move the cursor, bits 0x40 / 0x4 step the variant, bit 0x200 confirms;
## there is no cancel (the remake's way back from the stage select is `unconfirm`).  The timer is the select's timer task (docs/04
## 2.2.2 "The timers"): 40 seconds from the start and again when the stage select opens, a second every 60 frames, and when it runs
## out every side still choosing confirms its cursor's cell (`step`), the stage select its stage cursor's (`stage_step`).  The
## RANDOM cell rolls its fighter and variant in the first frame a choosing cursor stands on it, again on every arrival, and the
## confirm keeps that roll (FUN_00268728, `arrive`); the select never previews it.  The one player's two picks (`second`, docs/04 2.2.2 "The side
## states"): the side picked second waits (state 2) until the player's side has chosen, then the same player's keys pick it with a
## fresh 40 seconds.  In training (`training_mode`, mode 0x1a) the second pick is the computer's side, whose cursor stays where it
## was; the Legend mode (`legend_mode`, mode 0x1b, docs/04 2.2.2 "The Legend mode's cell") is side 0's own fighter, then side 1
## "the Legend character to challenge", which takes side 0's cell and shows each fighter in its Legend record's variant
## (FUN_0025d7c0); there is no stage select (the run draws each battle's stage).  The versus incumbent's side is kept at once
## (`keep`), the Standard mode's computer side has no pick (`solo`); who drives the stage cursor is select.gd's.  The Legend panel (FUN_00269a88) shows the record of the fighter under the choosing cursor
## (`legend_code`, `legend_record`; the face cell 0x1e is SelectView2D's).  Only the files
## the viewer assets hold are offered: `dir` holds fighter_NNNN.glb (the variants), motions_NNNN.glb and stage_NNNN.glb.

const SIDES := 2
const ROLL_STEPS := 16                     # the roulette steps the variant on floor(rand x 16) times (FUN_00268728)
const TIMER_SECONDS := 40                  # the timer's count (FUN_0025fdd8, FUN_00261418, state 5 of sc3_charselect_main)
const TIMER_FRAMES := 60                   # frames a second (DAT_00398f5f: 60, 50 on PAL; FUN_002925b0)
const TIMER_BLINK := 0x10                  # FUN_002925f8: with 1 .. TIMER_BLINK_FROM seconds left the digits hide while this frame bit is set
const TIMER_BLINK_FROM := 9
const STAGE_WAIT := 121                    # state 4: frames from both fighters chosen to the stage select
const CONFIRM_FROM := 30                   # the confirm buttons are masked while +0xc4 < 0x1e (select_b03.c 410 .. 413)
const STAGE_CONFIRM_FROM := 30             # state 6 takes no confirm in its first 30 frames
## The select's interface sounds (`sounds`): sub-bank 0's entries FUN_0027c310(0, n) [B03] keys on through the wrappers
## B03 0x19f330 .. 0x19f580, by the side where the wrapper takes one (docs/04 2.2.2 "The sounds").  [C code]
const SOUND_CURSOR := [7, 0xa]             # FUN_0019f3a0(side) outside scene 7: a side's cursor onto another cell (B03 0x2625a4)
const SOUND_VARIANT := 0x10                # FUN_0019f4e8: a variant step (bit 0x40 on, 0x4 back) on a fighter cell (B03 0x262d44)
const SOUND_CONFIRM := [8, 0xb]            # FUN_0019f330(side): a fighter's, the RANDOM cell's or the stage's confirm (A / B / K /
                                           # 0x80, or the run-out's 0x200; B03 0x263288, 0x25b5e8, 0x2642b8)
const SOUND_RANDOM_G := [9, 0xc]           # FUN_0019f368(side) from FUN_0025b618: bit 0x40 on the rolled RANDOM cell (B03 0x25b62c)
const SOUND_REFUSE := 5                    # FUN_0019f580(0): a confirm on a cell code >= 0xf5 or a stage cell without its stage
const SOUND_STAGE_CURSOR := 0x1d           # FUN_0019f4b0(+0x54): any direction bit in the stage select, moved or not (B03 0x2640d0)
const STAGE_DIRECTIONS := 0x3c00           # Pad.UP | DOWN | LEFT | RIGHT: the bits the stage select's sound tests

var dir: String
var cursor := [Roster.GRID_START, Roster.GRID_START]   # per side: grid cell
var k := [0, 0]                            # per side: variant
var w := [-1, -1]                          # per side: weapon index 0..7, -1 = the costume's
var stage_cell := Roster.GRID_START        # the stage select's cursor: a stage-grid cell (its RANDOM cell at the start, state 5)
var stage_pick := Vector2i(-1, -1)         # the RANDOM stage cell's draw (stage id, layout), made when the cursor comes onto it
## The random stage draw's last picks (stage | layout << 8, B03 0x455448, 0x00ff at boot).  Only FUN_0026aa50 reads or writes it
## [C code: B03 references], so it outlives every select and bout; here it lives from the process start (the select scene and
## its model are built anew after each bout).
static var stage_history: Array = []
var counters: Array = [PackedByteArray(), PackedByteArray()]   # per side: the random pick's recent-use counters (0xf0 bytes)
var _variants := {}                        # fighter id -> variants_of(id)
var _pickable := {}                        # Vector2i(fighter id, weapon index) -> pickable(id, w)
var _stage_paths := {}                     # Vector2i(stage id, layout) -> stage_path()
var seconds := TIMER_SECONDS               # the timer task's +0x60: below 0 it has run out
var timer_frames := 0                      # +0x64: frames into the current second
var timer_running := false                 # +0x68
var confirmed := [false, false]            # per side: the fighter is chosen (the side state 7 and on)
var no_pick := [false, false]              # per side: a side without a pick (the side state 0xd: the computer's in the Standard mode)
var rolled: Array = [{}, {}]               # per side: the RANDOM cell's roll, made on the cursor's arrival ({id, k}; {} off the cell)
var fighter_frames := 0                    # frames of the character select (+0xc4)
var stage_frames := 0                      # frames since the stage select opened
var legend := {}                           # the Legend mode: fighter id -> its Legend record's variant (side 1's cells); {} outside it
var legend_table: LegendTable              # the Legend mode's table (the panel's records); null outside it
var second := -1                           # the side the one player picks second (the Legend character, training's computer); -1 none
var follow := false                        # the second pick starts on the first pick's cell (the Legend mode)
var sounds: Array[int] = []                # sub-bank 0's entries asked for since the last take_sounds (SOUND_*), in order


func _init(assets_dir := "res://assets") -> void:
	dir = assets_dir
	for s in SIDES:
		counters[s].resize(0xf0)
	if stage_history.is_empty():
		reset_stage_history()
	var cells := available_cells()
	if not cells.is_empty() and not available(Roster.GRID_START):
		cursor = [cells[0], cells[0]]
	open_stage_select()
	start_timer()


## The random stage history as at boot: RANDOM_STAGE_HISTORY empty entries.
static func reset_stage_history() -> void:
	stage_history.resize(Roster.RANDOM_STAGE_HISTORY)
	stage_history.fill(Roster.RANDOM_STAGE_NONE)


## The glb of fighter `id`'s variant `kk` ("" without it).
func fighter_path(id: int, kk: int) -> String:
	var slot := Roster.char_slot(id, kk)
	var p := "%s/fighter_%04d.glb" % [dir, slot]
	return p if slot >= 0 and ResourceLoader.exists(p) else ""


## Variants of fighter `id` with a glb (and the pack to play them; Olcadan's body has none of its own, the pick's plays it).  The
## files do not change while the model lives: looked up once.
func variants_of(id: int) -> Array:
	if _variants.has(id):
		return _variants[id]
	var out := []
	if Roster.is_random(id) or ViewerCatalog.motions_of("%s/fighter_%04d.glb" % [dir, Roster.char_slot(id, 0)], dir) != "":
		for kk in Roster.BLOCK:
			if fighter_path(id, kk) != "":
				out.append(kk)
	_variants[id] = out
	return out


## A grid cell can be picked when it holds a fighter with a playable variant; the random-fighter cell (Olcadan's) also needs a
## fighter the pick can land on, and the RANDOM cell a fighter to roll.
func available(cell: int) -> bool:
	var code := Roster.grid_code(cell)
	if code == Roster.GRID_EMPTY:
		return false
	if code == Roster.GRID_RANDOM:
		return not rollable().is_empty()
	if Roster.is_random(code):
		return not variants_of(code).is_empty() and _pool_pickable()
	return not variants_of(code).is_empty()


## The fighter on side `s`'s cell, -1 on the RANDOM cell.
func fighter_id(s: int) -> int:
	var code := Roster.grid_code(cursor[s])
	return code if code < Roster.GRID_RANDOM else -1


## The random pick can land on fighter `id` for an Olcadan carrying weapon index `w` (the costume's, k & 1 of his variant): it has
## a playable variant (the pack) and that weapon's file (every pool fighter's packages 0 / 1 exist, a partial asset set may lack one).
func pickable(id: int, w: int) -> bool:
	var key := Vector2i(id, w)
	if not _pickable.has(key):                     # the files do not change while the model lives: looked up once
		_pickable[key] = not variants_of(id).is_empty() and WeaponAttach.path_of(id, w, dir) != ""
	return _pickable[key]


## Olcadan's cell has something to play: a pool fighter with the file of one of its costume weapons.
func _pool_pickable() -> bool:
	return Roster.RANDOM_POOL.any(func(id): return range(Roster.COSTUME_WEAPONS).any(func(j): return pickable(id, j)))


func available_cells() -> Array:
	var out := []
	for c in Roster.GRID.size():
		if available(c):
			out.append(c)
	return out


## The fighters the RANDOM cell can roll: those of the grid with a playable cell, in grid order.
func rollable() -> Array:
	var out := []
	for c in Roster.GRID.size():
		var code := Roster.grid_code(c)
		if code < Roster.GRID_RANDOM:
			var ok := not variants_of(code).is_empty()
			if ok and Roster.is_random(code):
				ok = _pool_pickable()
			if ok:
				out.append(code)
	return out


## Move side `s`'s cursor one step along the grid's neighbour table (dx / dy: the pad direction, one of them non-zero), on to the
## next available cell in that direction; the variant goes back to the first the new fighter has.  A move onto another cell
## sounds the side's SOUND_CURSOR (sc3_charselect_main [B03 0x2625a4]: FUN_0019f3a0(side) once the cell differs from +0x133).
func move(s: int, dx: int, dy: int) -> void:
	if confirmed[s] or waiting(s):
		return
	var c := _walk(cursor[s], dx, dy, available)
	if c != cursor[s]:
		cursor[s] = c
		rolled[s] = {}                             # a new cell drops the RANDOM roll (select_b03.c 453 .. 466: +0xd0 .. +0xe8)
		_first_variant(s)
		sounds.append(SOUND_CURSOR[s])


## The sounds asked for since the last call (sub-bank 0's entries, SOUND_*), in order; the view keys them on.
func take_sounds() -> Array[int]:
	var out := sounds.duplicate()
	sounds.clear()
	return out


## Side `s`'s variant for the fighter on its cell: the first it has, on side 1 of the Legend mode the record's (if it has that one).
func _first_variant(s: int) -> void:
	var id := fighter_id(s)
	var v := variants_of(id) if id >= 0 else []
	k[s] = v[0] if not v.is_empty() else 0
	if s == 1 and not legend.is_empty() and v.has(legend.get(id, -1)):
		k[s] = legend[id]
	w[s] = -1


## The Legend mode (game mode 0x1b): side 1 becomes the second pick of side 0's player, its variants the records' of `table`.
func legend_mode(table: LegendTable) -> void:
	legend = {}
	legend_table = table
	for r in table.records:
		legend[r.id] = r.k
	second = 1
	follow = true
	_first_variant(1)


## The training (game mode 0x1a): the computer's side (the other than `player`'s) becomes the player's second pick.
func training_mode(player: int) -> void:
	legend = {}
	legend_table = null
	second = 1 - player
	follow = false


## The Legend mode or training off: side 1 an ordinary side again, in its fighter's first variant.
func normal_mode() -> void:
	legend = {}
	legend_table = null
	second = -1
	follow = false
	_first_variant(1)


## Side `s` waits for the other side's pick (the second pick before the player's side has chosen, the side state 2).
func waiting(s: int) -> bool:
	return s == second and not confirmed[1 - s]


## The Legend panel's code (its +0x58): the grid code under the cursor of the side still choosing (sc3_charselect_main writes the
## cell's code there in a side's state 0 every frame: side 0's, then side 1's from the first pick's confirm; it stays once both
## have chosen); -1 outside the Legend mode.
func legend_code() -> int:
	return Roster.grid_code(cursor[1 if confirmed[0] else 0]) if not legend.is_empty() else -1


## The Legend record of fighter `id` (FUN_00300708: {id, k, lv, name, ...}), {} when there is none.
func legend_record(id: int) -> Dictionary:
	return legend_table.record_of(id) if legend_table != null else {}


## The cells the cursors stand on: cell -> the sides there (a waiting side and a side without a pick have no cursor on the grid).
func cursor_cells() -> Dictionary:
	var cells := {}
	for s in SIDES:
		if not waiting(s) and not no_pick[s]:
			cells[cursor[s]] = cells.get(cursor[s], []) + [s]
	return cells


## The fighter side `s`'s preview shows: the one it stands on, none (-1) while it waits or without a pick.
func preview_id(s: int) -> int:
	return -1 if waiting(s) or no_pick[s] else fighter_id(s)


## The side the one player's keys drive (its own side, then the second pick's), else `s`.
func driven(s: int) -> int:
	return second if second >= 0 and s == 1 - second and confirmed[s] else s


## The cell one pad step (dx / dy, one of them non-zero) from `from` along the neighbour table, on to the next cell `ok` accepts;
## `from` when there is none.
func _walk(from: int, dx: int, dy: int, ok: Callable) -> int:
	var d := Roster.DIR_LEFT if dx < 0 else Roster.DIR_RIGHT if dx > 0 else Roster.DIR_UP if dy < 0 else Roster.DIR_DOWN if dy > 0 else -1
	if d < 0:
		return from
	var c := from
	for _i in Roster.GRID.size():
		c = Roster.grid_step(c, d)
		if ok.call(c):
			return c
	return from


## Side `s`'s variant stepped by `by` over the variants the fighter has (FUN_002612a8: the pad's bit 0x40 steps k & 7 forward, bit
## 0x4 backward, wrapping at the cell's variant count); the weapon goes back to the costume's.  The step sounds SOUND_VARIANT on
## every fighter cell FUN_0025b650 lets step, whatever its variant count (FUN_002612a8 flags the step before it wraps, a count of
## 1 included); on the rolled RANDOM cell bit 0x40 sounds the side's SOUND_RANDOM_G instead (FUN_00268728's FUN_0025b618) and
## 0x4 nothing.  [C code, B03 0x2612a8 / 0x25b650 / 0x268b70]
func variant(s: int, by: int) -> void:
	var id := fighter_id(s)
	if confirmed[s] or waiting(s):
		return
	if id < 0:
		if by > 0 and Roster.grid_code(cursor[s]) == Roster.GRID_RANDOM and not rolled[s].is_empty():
			sounds.append(SOUND_RANDOM_G[s])
		return
	if s == 1 and not legend.is_empty():               # FUN_0025b650: in mode 0x1b only the human's object (DAT_004197d0) steps
		return
	sounds.append(SOUND_VARIANT)
	var v := variants_of(id)
	if v.size() < 2:
		return
	k[s] = v[posmod(maxi(v.find(k[s]), 0) + by, v.size())]
	w[s] = -1


## The weapon index side `s` carries: the picked one, else the costume's (the confirm's w = k & 1, Olcadan's cell too).
func weapon_of(s: int) -> int:
	return w[s] if w[s] >= 0 else Roster.costume_of(k[s])


## The weapon indices of fighter `id` the game draws from (Roster.weapons_offered) that have a glb (three packages are missing and
## four are in an older format).
func weapons_of(id: int) -> Array:
	var out := []
	for j in Roster.weapons_offered(id):
		if WeaponAttach.path_of(id, j, dir) != "":
			out.append(j)
	return out


## Weapon of side `s` stepped by `by` among the weapons the fighter has.
func weapon(s: int, by: int) -> void:
	var id := fighter_id(s)
	if id < 0 or Roster.is_random(id) or confirmed[s]:
		return
	var have := weapons_of(id)
	if have.size() < 2:
		return
	w[s] = have[posmod(have.find(weapon_of(s)) + by, have.size())]


## The glb of `e` = (stage id, layout) ("" without it; the files do not change while the model lives: looked up once).
func stage_path(e: Vector2i) -> String:
	if not _stage_paths.has(e):
		var p := ""
		if e.x >= 0 and e.x < FightStart.STAGE_BASE.size() and e.y >= 0 and e.y < FightStart.STAGE_LAYOUTS[e.x]:
			p = "%s/stage_%04d.glb" % [dir, FightStart.STAGE_BASE[e.x] + 7 * e.y]
		_stage_paths[e] = p if p != "" and ResourceLoader.exists(p) else ""
	return _stage_paths[e]


## A stage-grid cell can be picked when its stage has a glb, the RANDOM cell when every stage of the random table has one (its
## draw can land on any of them).
func stage_available(cell: int) -> bool:
	if cell < 0 or cell >= Roster.STAGE_GRID.size():
		return false
	if Roster.STAGE_GRID[cell] == Roster.GRID_RANDOM:
		return Roster.RANDOM_STAGES.all(func(p): return stage_path(Vector2i(p[0], p[1])) != "")
	return stage_path(Roster.stage_of_cell(cell)) != ""


func available_stage_cells() -> Array:
	var out := []
	for c in Roster.STAGE_GRID.size():
		if stage_available(c):
			out.append(c)
	return out


## The stage select opens (state 5): the cursor on the RANDOM cell (the first available cell when RANDOM is not), no draw yet.
func open_stage_select() -> void:
	stage_cell = Roster.GRID_START
	stage_pick = Vector2i(-1, -1)
	stage_frames = 0
	start_timer()
	var cells := available_stage_cells()
	if not cells.is_empty() and not stage_available(stage_cell):
		stage_cell = cells[0]


## Move the stage cursor one step along the neighbour table (the stage select steps the character grid's table: sc3_stageselect_build
## hands B03 0x4d2bc8 to the cursor, which reads the pad's 0x800 / 0x2000 / 0x400 / 0x1000 bits), on to the next available cell.
## Leaving the RANDOM cell drops its draw, so coming back draws again.
func move_stage(dx: int, dy: int) -> void:
	_stage_onto(_walk(stage_cell, dx, dy, stage_available))


## The stage cursor onto cell `c`; another cell drops the RANDOM cell's draw.
func _stage_onto(c: int) -> void:
	if c != stage_cell:
		stage_cell = c
		stage_pick = Vector2i(-1, -1)


## The stage picker's pad bits `bits` (Pad.UP / DOWN / LEFT / RIGHT) in one frame: the cursor's step and SOUND_STAGE_CURSOR once
## when any direction is among them, whether the cursor moves or not (sc3_charselect_main state 6 [B03 0x2640c0]: FUN_0019f4b0 on
## `pad & 0x3c00`).  Each bit steps from the frame's cell in the order up, down, left, right, each step overwriting the last, so
## the last bit set wins (the game reads the cell once, +0x132, before the four tests).
func stage_pad(bits: int) -> void:
	if bits & STAGE_DIRECTIONS == 0:
		return
	var from := stage_cell
	var to := from
	for d in [[Pad.UP, Vector2i(0, -1)], [Pad.DOWN, Vector2i(0, 1)], [Pad.LEFT, Vector2i(-1, 0)], [Pad.RIGHT, Vector2i(1, 0)]]:
		if bits & int(d[0]):
			to = _walk(from, d[1].x, d[1].y, stage_available)
	_stage_onto(to)
	sounds.append(SOUND_STAGE_CURSOR)


## The stage taken by side `side` (the select's +0x54), a button or the run-out (its 0x200): its SOUND_CONFIRM on a cell with a
## stage or the RANDOM cell (FUN_00269818 -> FUN_0025b5b0(side, pad, 1)), SOUND_REFUSE on a cell without one (B03 0x26438c), which
## takes nothing.  Returns whether the stage is taken.
func stage_confirm(side: int) -> bool:
	if not stage_available(stage_cell):
		sounds.append(SOUND_REFUSE)
		return false
	sounds.append(SOUND_CONFIRM[side & 1])
	return true


## A random stage (FUN_0026aa50): a pair of the random stage table, floor(rand x 30), drawn again while it is one of the last four
## picks (at most four draws, the last one taken as it is); the pick goes into the history.  `rand`: floats in [0, 1) (the game's
## FUN_00155298).  Returns (stage id, layout).
func draw_stage(rand: Callable) -> Vector2i:
	var n := Roster.RANDOM_STAGES.size()
	var code := 0
	for _t in Roster.RANDOM_STAGE_TRIES:
		var p: Array = Roster.RANDOM_STAGES[mini(int(float(rand.call()) * n), n - 1)]
		code = p[0] | p[1] << Roster.STAGE_LAYOUT_SHIFT
		if not stage_history.has(code):
			break
	stage_history.pop_front()
	stage_history.append(code)
	return Roster.stage_of_code(code)


## The stage the stage select gives, (stage id, layout): the cursor's cell, on the RANDOM cell its draw (made now when the cursor
## has none yet: the game draws it when the cursor comes onto the cell and shows it, the confirm takes it, FUN_00269818).
func stage_choice(rand: Callable) -> Vector2i:
	if Roster.STAGE_GRID[stage_cell] != Roster.GRID_RANDOM:
		return Roster.stage_of_cell(stage_cell)
	if stage_pick.x < 0:
		stage_pick = draw_stage(rand)
	return stage_pick


## The RANDOM cell's roll for side `s` (FUN_00268728, which sc3_charselect_main's state 3 calls every frame a choosing side's
## cursor is on the cell, docs/04 2.2.2 "The RANDOM cell"): in the first such frame (its flag +0xd4 + 0x20 side clear) it rolls the
## fighter and variant against the opponent's fighter and writes them to the side's player object, so the fighter loads hidden
## (the preview follows the cell's code 0xf0 and draws nothing); the later frames only look for the confirm.  Moving off the cell
## clears the flag (`move`), so every arrival rolls again.
func arrive(s: int, rand: Callable, rand_int: Callable) -> void:
	if confirmed[s] or waiting(s) or no_pick[s] or fighter_id(s) >= 0 or not rolled[s].is_empty():
		return
	rolled[s] = roll(chosen_id(1 - s), rand, rand_int)


## The RANDOM cell's roulette (FUN_00268728 [B03; A10 FUN_00268d20]): a fighter drawn as floor(rand x n) among the cells' fighters
## (again while it is the fighter `avoid`, the opponent's, when the cell has one), then a variant: rand_int % the variant count,
## stepped on floor(rand x 16) times.  The game's draws: TT800 floats (`rand`) and libc rand (`rand_int`), in the order id,
## variant, steps [C: A10 0x268ed8 / 0x268f70 / 0x268f94].  Returns {id, k}; {} without a fighter to roll (no fighter files).
func roll(avoid: int, rand: Callable, rand_int: Callable) -> Dictionary:
	var pool := rollable()
	if pool.is_empty():
		return {}
	var id: int = pool[0]
	for _i in 64:
		id = pool[mini(int(float(rand.call()) * pool.size()), pool.size() - 1)]
		if id != avoid or pool.size() < 2:
			break
	var v := variants_of(id)
	var vi := int(rand_int.call()) % v.size()
	var steps := int(float(rand.call()) * ROLL_STEPS)
	return {"id": id, "k": v[(vi + steps) % v.size()]}


## The bout the choices make: {stage: glb path, sides: [{id, pick, k, w, fighter, motions, weapon}]}.  `id` is the fighter on the
## model (what the RANDOM cell rolled; Olcadan's own for his cell), `pick` the fighter whose pack and weapons it plays with (the
## same, but for Olcadan's random pick).  `rand`: floats in [0, 1) for the RANDOM cell's roulette (TT800, `roll`), `rand_int`:
## non-negative ints (FUN_00154740, libc rand) for the roulette and the mirror match's variant, `pick_rand` the random fighter's
## floats (FUN_001a1568: MT19937, FUN_00154d68) and `stage_rand` the RANDOM stage cell's (FUN_0026aa50: the MRG, FUN_00155298);
## the last two default to `rand`.
func resolve(rand: Callable, rand_int: Callable, pick_rand := Callable(), stage_rand := Callable()) -> Dictionary:
	var pr := pick_rand if pick_rand.is_valid() else rand
	var sr := stage_rand if stage_rand.is_valid() else rand
	var ids := []
	var picks := []
	var ks := []
	var ws := []
	for s in SIDES:
		var id := fighter_id(s)
		var kk: int = k[s]
		if id < 0:                                     # the RANDOM cell: a rolled fighter (not the opponent's) and variant
			var r: Dictionary = rolled[s] if not rolled[s].is_empty() else roll(ids[0] if s == 1 else chosen_id(1), rand, rand_int)
			id = r.id
			kk = r.k
		var pick := id
		if Roster.is_random(id):
			# the weapons this side may carry: its costume's, or both when the mirror rule below gives it another variant
			var need: Array = range(Roster.COSTUME_WEAPONS) if s == 1 and id == ids[0] and kk == ks[0] else [Roster.costume_of(kk)]
			var guard := 0
			while true:                                # a picked fighter without files is drawn again
				pick = Roster.pick_random(counters[s], pr)
				guard += 1
				if need.all(func(j): return pickable(pick, j)) or guard > 64:
					break
		ids.append(id)
		picks.append(pick)
		ks.append(kk)
		ws.append(w[s])
	if ids[0] == ids[1] and ks[0] == ks[1]:             # the mirror match: the second side takes another variant
		var v := variants_of(ids[1])
		var other := Roster.other_variant(ids[1], ids[0], ks[0], rand_int)
		if not v.has(other) or other == ks[0]:
			for kk in v:
				if kk != ks[0]:
					other = kk
					break
		ks[1] = other
	var sides := []
	for s in SIDES:
		sides.append(files_of(ids[s], ks[s], picks[s], ws[s]))
	return {"stage": stage_path(stage_choice(sr)), "sides": sides}


## The files fighter `id` in variant `kk` plays with: {id, pick, k, w, fighter, motions, weapon}; `pick` is the fighter whose pack
## and weapon it carries (Olcadan's random pick, else `id`), `wi` the picked weapon index (-1: the costume's, k & 1, as the confirm
## stores it, Olcadan's always).
func files_of(id: int, kk: int, pick: int, wi := -1) -> Dictionary:
	var path := fighter_path(id, kk)
	var random := Roster.is_random(id)
	if wi < 0 or random:
		wi = Roster.costume_of(kk)
	var pack_file := path                              # the file whose roster entry names the pack: the body, or the pick's first variant
	if random:
		var pv := variants_of(pick)
		pack_file = fighter_path(pick, pv[0]) if not pv.is_empty() else ""
	return {"id": id, "pick": pick, "k": kk, "w": wi, "fighter": path, "motions": ViewerCatalog.motions_of(pack_file, dir),
			"weapon": WeaponAttach.path_of(pick, wi, dir)}


## The files of fighter `id` in variant `kk` for a bout outside the select (the Legend run's opponents): a variant without a glb
## falls back to the fighter's first, Olcadan draws his random pick (Roster.pick_random on `side`'s counters) and, as the
## `computer`'s, wears its weapon 7 (sc3_player_load_task_update loads that WEAP file for him, GameFlow.load_weapon_words; the
## costume's without the file).  {} without files.
func bout_files(id: int, kk: int, side: int, rand: Callable, computer := true) -> Dictionary:
	var v := variants_of(id)
	if v.is_empty():
		return {}
	if not v.has(kk):
		kk = v[0]
	var pick := id
	if Roster.is_random(id):
		for _i in 64:
			pick = Roster.pick_random(counters[side], rand)
			if pickable(pick, Roster.costume_of(kk)):
				break
	var out := files_of(id, kk, pick)
	if computer and Roster.is_random(id) and WeaponAttach.path_of(pick, Roster.RANDOM_WEAPON, dir) != "":
		out.w = Roster.RANDOM_WEAPON
		out.weapon = WeaponAttach.path_of(pick, Roster.RANDOM_WEAPON, dir)
	return out


## The timer as the select starts it (FUN_00261418, and state 5 for the stage select): 40 seconds, running.
func start_timer() -> void:
	seconds = TIMER_SECONDS
	timer_frames = 0
	timer_running = true


## One frame of the timer task (FUN_002925b0): while it runs, a second off every TIMER_FRAMES frames.
func timer_step() -> void:
	if not timer_running:
		return
	timer_frames += 1
	if timer_frames >= TIMER_FRAMES:
		timer_frames = 0
		seconds -= 1


## The timer has run out (seconds below 0): the select forces the confirm bit 0x200 into the pad words it reads.
func timer_out() -> bool:
	return seconds < 0


## What the timer shows (FUN_002925f8): max(seconds, 0), or -1 while it blinks off (running with 1 .. 9 seconds left and frame
## bit 0x10 set: 16 frames off, 16 on, 12 off and 16 on in a second).
func timer_shown() -> int:
	return shown_seconds(seconds, timer_frames, timer_running)


## FUN_002925f8's rule for any timer task (the select's, the mode select's): the seconds `sec` shown, -1 while blinking off.
static func shown_seconds(sec: int, frames: int, running: bool) -> int:
	sec = maxi(sec, 0)
	if sec != 0 and running and sec <= TIMER_BLINK_FROM and frames & TIMER_BLINK:
		return -1
	return sec


## Side `s` confirms its cursor's cell (select_b03.c 898); on the RANDOM cell it keeps the arrival's roll (`arrive`; a confirm
## before the select's frame has rolled rolls now).  Once both sides have chosen, the timer stops (the game stops it when both side
## states reach 12, the fighters placed a few frames later).  The pick sounds the side's SOUND_CONFIRM, the run-out's forced one
## too (it ORs 0x200 into the side's pad word, B03 0x262338); a side kept (`keep`) or without a pick (`solo`) sounds nothing.
func confirm(s: int, rand: Callable, rand_int: Callable) -> void:
	if confirmed[s] or waiting(s):
		return
	if fighter_id(s) < 0 and rolled[s].is_empty():
		rolled[s] = roll(chosen_id(1 - s), rand, rand_int)
	confirmed[s] = true
	sounds.append(SOUND_CONFIRM[s])                    # FUN_0019f330(side): the button's or the run-out's (its 0x200) pick
	if second >= 0 and s == 1 - second:                # the second pick: a fresh count (the Legend mode: on the player's cell)
		if follow:
			cursor[second] = cursor[s]
			_first_variant(second)
		start_timer()
	if both_confirmed():
		timer_running = false


func both_confirmed() -> bool:
	return confirmed[0] and confirmed[1]


## The fighter side `s` stands on: the cell's, on a confirmed RANDOM cell the roll's, -1 on the RANDOM cell before the roll.
func chosen_id(s: int) -> int:
	var id := fighter_id(s)
	return int(rolled[s].id) if id < 0 and not rolled[s].is_empty() else id


## The variant side `s` stands on (the roll's on a confirmed RANDOM cell).
func chosen_k(s: int) -> int:
	return int(rolled[s].k) if fighter_id(s) < 0 and not rolled[s].is_empty() else k[s]


## Both sides back to choosing with a fresh count (the remake's way back from the stage select; the game has no cancel).
func unconfirm() -> void:
	confirmed = no_pick.duplicate()
	rolled = [{}, {}]
	start_timer()


## The select of one player `s` (sc3_charselect_main's state 3 for a side with control 0 outside the modes 8 / 0xb / 0x1a / 0x1b,
## docs/04 2.2.2 "The side states"): the other side gets the state 0xd, no pick, and counts as chosen.
func solo(s: int) -> void:
	no_pick = [s != 0, s != 1]
	confirmed[1 - s] = true
	rolled[1 - s] = {}


## A second player joins (FUN_00261418: a challenger's start in the select turns the game into a versus, docs/04 2.2.2 "The side
## states"): both sides choose again on their own pads (control 1, state 0) with a fresh 40 seconds; the one player's second pick
## and the Legend mode end (every cell's variant for that side back to its own, `+0x110 + side` = side: the side's first variant
## here [L]), a side without a pick gets one, a confirmed side picks again from its cursor (its fighter put back on its select
## stand), the RANDOM rolls go.
func versus_join() -> void:
	var was := second
	legend = {}
	legend_table = null
	second = -1
	follow = false
	if was >= 0:
		_first_variant(was)
	no_pick = [false, false]
	confirmed = [false, false]
	rolled = [{}, {}]
	start_timer()


## The versus champion keeps its fighter (sc3_charselect_main's set-up with CHARACTER CHANGE AT VS GAME and EVENT MODE off: the
## incumbent's side state 7 at once, docs/04 2.2.2 "The side states"): side `s` on fighter `id`'s cell in variant `kk`, chosen.
## False (nothing changed) when the fighter has no cell.
func keep(s: int, id: int, kk: int) -> bool:
	var cell := Roster.cell_of(id)
	if cell < 0:
		return false
	cursor[s] = cell
	k[s] = kk
	rolled[s] = {}
	confirmed[s] = true
	return true


## The files of side `s`'s choice ({} before its confirm): its fighter and variant (the roll's on the RANDOM cell), Olcadan's
## random pick drawn on the side's counters, its weapon index (the costume's unless SELECT WEAPON picked another).
func side_files(s: int, rand: Callable) -> Dictionary:
	if not confirmed[s] or no_pick[s]:
		return {}
	var id := chosen_id(s)
	if id < 0:                                         # the RANDOM cell with nothing to roll
		return {}
	var kk := chosen_k(s)
	var pick := id
	if Roster.is_random(id):
		for _i in 64:
			pick = Roster.pick_random(counters[s], rand)
			if pickable(pick, Roster.costume_of(kk)):
				break
	return files_of(id, kk, pick, w[s])


## One frame of the character select: the RANDOM rolls of the cursors that came onto the cell, the timer, then, once it has run
## out, the forced confirm of every side still choosing.  True when both sides have chosen.
func step(rand: Callable, rand_int: Callable) -> bool:
	fighter_frames += 1
	for s in SIDES:
		arrive(s, rand, rand_int)
	timer_step()
	for s in SIDES:
		if timer_out():                                # the Legend mode's first confirm restarts the count for the second pick
			confirm(s, rand, rand_int)
	return both_confirmed()


## The character select takes a confirm button (not in its first CONFIRM_FROM frames).
func confirmable() -> bool:
	return fighter_frames >= CONFIRM_FROM


## One frame of the stage select: the timer and the frame count.  True when the stage is taken: the timer has run out (the forced
## confirm takes the stage cursor's cell).
func stage_step() -> bool:
	timer_step()
	stage_frames += 1
	return timer_out()


## The stage select takes a confirm (not in its first STAGE_CONFIRM_FROM frames).
func stage_confirmable() -> bool:
	return stage_frames >= STAGE_CONFIRM_FROM
