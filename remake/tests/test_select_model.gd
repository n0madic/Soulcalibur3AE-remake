extends SceneTree
## Tests of remake/engine/select_model.gd (SelectModel: the character select's state, docs/08 phase 4, docs/04 2.2.1).
##
##   godot --headless --path remake --script res://tests/test_select_model.gd
##
## Needs the viewer assets (make import): fighters with their packs, stages.  Checks: the cursors start on the RANDOM cell and
## move along the game's neighbour table (Roster.GRID_NEIGHBOURS) skipping the cells without files, the costume and colour steps
## stay on files that exist, a mirror match gives the second side another variant, the RANDOM cell rolls a grid fighter and a
## variant (not the opponent's fighter), the random-fighter cell resolves to a pool fighter with files, the stage select's cursor
## starts on its RANDOM cell and moves along the same table, the RANDOM stage cell draws from the random stage table avoiding the
## last four picks, the weapon step stays on the weapons that have a file (the costume's until one is picked), and the resolved
## bout names existing files; the Legend mode's two picks (side 1 waits, then takes side 0's cell, the record's variant and a fresh
## count; the run-out confirms one pick at a time) and the opponents' files (a missing variant, Olcadan's pick).  Without assets: the 40-second timer (a second every 60 frames, the blink of its last 9 seconds, the
## run-out's forced confirm of the sides still choosing, the stage select's fresh count and its first 30 frames without a confirm).

var failures := 0


func _initialize() -> void:
	_timer()
	var model := SelectModel.new()
	if model.available_cells().size() < 3 or model.available_stage_cells().size() < 3:
		print("select model checks skipped (run make import)")
		quit(0)
		return
	_cells(model)
	_starts()
	_cell_variants(SelectModel.new())
	_pads(SelectModel.new())
	_parting()
	_variants(model)
	_weapons(SelectModel.new())
	_roll(SelectModel.new())
	_roll_on_arrival(SelectModel.new())
	_stages(SelectModel.new())
	_resolve(SelectModel.new())
	_legend(SelectModel.new())
	_training(SelectModel.new())
	_solo(SelectModel.new())
	_keep(SelectModel.new())
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## The select's timer task (FUN_002925b0 / FUN_002925f8) and the confirms it forces (docs/04 2.2.2 "The timers").
func _timer() -> void:
	var m := SelectModel.new("res://no_assets")
	var rand := func(): return 0.5
	var rand_int := func(): return 7
	m.cursor = [0, 1]                                          # fighter cells: no roll at the confirm
	check(m.timer_running and m.seconds == 40 and m.timer_frames == 0, "the select starts its timer at 40 seconds")
	for _i in SelectModel.TIMER_FRAMES - 1:
		m.timer_step()
	check(m.seconds == 40 and m.timer_frames == 59, "59 frames: still 40")
	m.timer_step()
	check(m.seconds == 39 and m.timer_frames == 0, "the 60th frame takes a second off")
	# the blink: running with 1 .. 9 seconds left the digits hide while frame bit 0x10 is set
	var seen := []
	m.seconds = 9
	for f in SelectModel.TIMER_FRAMES:
		m.timer_frames = f
		seen.append(m.timer_shown())
	check(seen.slice(0, 16).all(func(v): return v == 9) and seen.slice(16, 32).all(func(v): return v == -1) \
			and seen.slice(32, 48).all(func(v): return v == 9) and seen.slice(48, 60).all(func(v): return v == -1), "9 seconds left: 16 frames on, 16 off, 16 on, 12 off")
	m.seconds = 10
	m.timer_frames = 0x10
	check(m.timer_shown() == 10, "10 seconds left: no blink")
	m.seconds = 0
	check(m.timer_shown() == 0, "0 does not blink")
	m.seconds = -1
	check(m.timer_shown() == 0, "a run-out timer shows 0")
	# the run-out: every side still choosing confirms its cursor's cell, then the timer stops
	m.unconfirm()
	check(m.seconds == 40 and m.timer_running and m.confirmed == [false, false], "unconfirm: both choosing, a fresh count")
	m.confirm(0, rand, rand_int)
	check(m.confirmed == [true, false] and m.timer_running, "one side's confirm leaves the timer running")
	var held: int = m.cursor[0]
	m.move(0, 1, 0)
	check(m.cursor[0] == held, "a confirmed side does not move")
	m.seconds = 0
	m.timer_frames = SelectModel.TIMER_FRAMES - 1
	check(not m.step(rand, rand_int) and m.confirmed == [true, true] and m.timer_running, "the run-out confirms the other side")
	# regression: the timer stopped and state 4's wait began at the last confirm; the game waits for the pick's files
	m.loaded = [true, false]
	check(not m.step(rand, rand_int) and m.stands == [true, false] and m.timer_running, "its files not in: the timer runs on")
	m.loaded = [true, true]
	var shown: int = m.timer_frames
	check(not m.step(rand, rand_int) and m.both_stand() and not m.timer_running and m.timer_frames == shown, "both stand: it stops")
	var n: int = m.fighter_frames
	check(m.step(rand, rand_int) and m.fighter_frames == n, "state 4's wait from the next frame on")
	# the stage select: its own 40 seconds, no confirm in its first 30 frames, the run-out takes the stage
	m.open_stage_select()
	check(m.seconds == 40 and m.timer_running and m.stage_frames == 0, "the stage select starts a fresh 40 seconds")
	for _i in SelectModel.STAGE_CONFIRM_FROM - 1:
		check(not m.stage_step(), "no run-out yet")
	check(not m.stage_confirmable(), "29 frames: no confirm")
	m.stage_step()
	check(m.stage_confirmable(), "the 30th frame takes the confirm")
	var frames := 0
	while not m.stage_step() and frames < 3000:
		frames += 1
	check(frames == 41 * SelectModel.TIMER_FRAMES - SelectModel.STAGE_CONFIRM_FROM - 1, "the stage select runs out after 41 x 60 frames (%d)" % frames)
	# regression: without fighter files the frame's roll of the RANDOM cell, and its confirm, indexed an empty pool
	var bare := SelectModel.new("res://no_assets")
	bare.cursor = [Roster.GRID_START, Roster.GRID_START]
	check(not bare.step(rand, rand_int) and bare.rolled == [{}, {}], "no fighter files: nothing to roll")
	bare.confirm(0, rand, rand_int)
	check(bare.confirmed[0] and bare.rolled[0].is_empty() and bare.chosen_id(0) == -1 and bare.side_files(0).is_empty(),
			"the RANDOM cell's confirm picks no fighter and no files")


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _cells(model: SelectModel) -> void:
	var cells := model.available_cells()
	check(cells.has(Roster.GRID_START), "the RANDOM cell is there")
	check(Roster.cell_of(Roster.RANDOM_ID) < 0 or model.available(Roster.cell_of(Roster.RANDOM_ID)) == (not model.variants_of(Roster.RANDOM_ID).is_empty()),
			"Olcadan's cell is available with his body (fighter_0164 .. 0169: run make import)")
	check(not cells.has(4) and not cells.has(5), "the holes are never available")
	for id in [0x13, 0x26, 0x27]:
		check(Roster.cell_of(id) < 0 and not cells.any(func(c): return Roster.grid_code(c) == id), "fighter %d has no cell in the select" % id)
	# a step follows the neighbour table, on to the next available cell
	for c in cells:
		for d in 4:
			model.cursor[0] = c
			var dx: int = [-1, 0, 1, 0][d]
			var dy: int = [0, -1, 0, 1][d]
			model.move(0, dx, dy)
			var want: int = c
			var n: int = c
			for _i in Roster.GRID.size():
				n = Roster.grid_step(n, d)
				if model.available(n):
					want = n
					break
			check(model.cursor[0] == want and model.available(model.cursor[0]), "cell %d, direction %d lands on %d (%d)" % [c, d, want, model.cursor[0]])
	# a full circle along a row visits every available cell of it once
	var row_start := Roster.cell_of(1) - Roster.cell_of(1) % Roster.GRID_COLUMNS
	var row := cells.filter(func(c): return c >= row_start and c < row_start + Roster.GRID_COLUMNS)
	model.cursor[0] = row[0]
	var seen := {}
	for i in row.size():
		model.move(0, 1, 0)
		seen[model.cursor[0]] = true
	check(seen.size() == row.size() and model.cursor[0] == row[0], "a full circle of a row visits its %d available cells once" % row.size())
	check(model.fighter_id(0) == Roster.grid_code(row[0]), "fighter_id is the cell's fighter")
	model.cursor[0] = Roster.GRID_START
	check(model.fighter_id(0) == -1 and model.k[0] == model.k[0], "the RANDOM cell holds no fighter")
	model.variant(0, 1)
	model.weapon(0, 1)
	check(model.k[0] == 0 and model.w[0] == -1, "the RANDOM cell has no variant or weapon step")


func _variants(model: SelectModel) -> void:
	var mit := Roster.cell_of(1)
	model.cursor[0] = mit
	model.k[0] = 0
	var v := model.variants_of(1)
	check(v.has(0), "Mitsurugi has variant 0")
	model.variant(0, 1)
	check(model.k[0] == v[1 % v.size()], "the next variant is the second file the fighter has (%d)" % model.k[0])
	model.variant(0, -1)
	check(model.k[0] == v[0], "the previous variant goes back")
	model.variant(0, -1)
	check(model.k[0] == v[v.size() - 1], "and wraps below the first to the last (%d)" % model.k[0])
	for i in v.size():
		model.variant(0, 1)
	check(model.k[0] == v[v.size() - 1] and v.has(model.k[0]), "a full circle forward is back where it began, on an existing file")
	model.w[0] = 3
	model.variant(0, 1)
	check(model.w[0] == -1, "a variant step goes back to the costume's weapon")
	check(model.fighter_path(1, model.k[0]) != "" and model.fighter_path(99, 0) == "", "fighter paths: found / outside the roster")


func _weapons(model: SelectModel) -> void:
	var mit := Roster.cell_of(1)
	model.cursor[0] = mit
	model.k[0] = 0
	var have := model.weapons_of(1)
	check(have == [0, 1, 2, 3, 4, 5, 6, 7], "Mitsurugi has all eight weapons: %s" % [have])
	check(model.weapon_of(0) == 0 and model.w[0] == -1, "the costume's weapon until one is picked")
	model.weapon(0, 1)
	check(model.weapon_of(0) == 1, "the step goes to the next weapon")
	model.weapon(0, -1)
	model.weapon(0, -1)
	check(model.weapon_of(0) == 7, "and wraps around: %d" % model.weapon_of(0))
	model.variant(0, 1)
	check(model.w[0] == -1 and model.weapon_of(0) == Roster.costume_of(model.k[0]), "a variant change goes back to the costume's weapon")
	model.weapon(0, 3)
	model.move(0, 1, 0)
	check(model.w[0] == -1, "so does a move to another fighter")
	# the game draws a fighter's weapon from the count of its record (Roster.WEAPON_COUNTS): Amy 6 (her package 606 does not exist),
	# Abyss 2, Night Terror 1 (the costume weapons are always offered), no record for Hwang / Inferno / Li Long
	check(model.weapons_of(48) == [0, 1, 2, 3, 4, 5], "Amy: six weapons, %s" % [model.weapons_of(48)])
	for id in [9, 0x13, 0x1e, 0x26, 0x27]:
		var w := model.weapons_of(id)
		check(w.size() <= 2 and w.has(0), "fighter %d: only the costume weapons (%s)" % [id, w])
	for id in [1, 2, 0x25]:
		check(model.weapons_of(id).size() == 8 or id == 0x25, "fighter %d: eight weapons" % id)
	model.cursor[0] = Roster.cell_of(Roster.RANDOM_ID)
	model.weapon(0, 1)
	check(model.w[0] == -1, "the random-fighter cell has no weapon step")


## The RANDOM cell (FUN_00268728): floor(rand x n) over the grid's fighters, not the opponent's, then a variant.
func _roll(model: SelectModel) -> void:
	var pool := model.rollable()
	check(pool.size() >= 3 and pool.all(func(id): return Roster.cell_of(id) >= 0 and id < Roster.GRID_RANDOM), "the roulette's pool is grid fighters (%d)" % pool.size())
	for id in [9, 0x1e]:
		check(pool.has(id) == model.available(Roster.cell_of(id)), "Hwang / Li Long (%d) are rolled when their files exist" % id)
	check(not pool.has(0x13) and not pool.has(0x26) and not pool.has(0x27), "Inferno, Abyss and Night Terror are not rolled")
	var first: int = pool[0]
	var last: int = pool[pool.size() - 1]
	var r0 := model.roll(-1, func(): return 0.0, func(): return 0)
	check(r0.id == first and r0.k == model.variants_of(first)[0], "draw 0 is the first fighter, the first variant: %s" % [r0])
	# regression: floor(rand x 16) stepped the variant; the game's loop calls the step with the bit 0x80, which steps nothing
	var draws := [0]
	var high := func() -> float:
		draws[0] += 1
		return 0.999
	var r1 := model.roll(-1, high, func(): return 1)
	var v1 := model.variants_of(last)
	check(r1.id == last and r1.k == v1[1 % v1.size()] and draws[0] == 2, "draw 0.999 is the last fighter, the variant rand %% count, the steps' draw made: %s" % [r1])
	var seq := [0.0, 0.99, 0.0]                          # the first draw is the opponent's fighter: drawn again
	var n := [0]
	var scripted := func():
		n[0] += 1
		return seq[mini(n[0] - 1, seq.size() - 1)]
	var r2 := model.roll(first, scripted, func(): return 0)
	check(r2.id == last, "the opponent's fighter is skipped: %s" % [r2])
	# resolve: P1 on the RANDOM cell against Mitsurugi gets a rolled fighter and a variant of it
	model.cursor = [Roster.GRID_START, Roster.cell_of(1)]
	var b := model.resolve(func(): return 0.0, func(): return 0)
	check(b.sides[0].id == first and b.sides[1].id == 1 and b.sides[0].fighter != "", "the RANDOM side is the rolled fighter: %s" % [b.sides[0].id])
	check(b.sides[0].w == b.sides[0].k & 1 or Roster.is_random(first), "with the costume's weapon")


## The RANDOM cell rolls in the first frame a choosing cursor stands on it (FUN_00268728's flag +0xd4, cleared by a cell change,
## select_b03.c 453 .. 466), the confirm keeps that roll and no preview shows it (the preview follows the cell's code 0xf0): a
## PCSX2x6 capture of the Standard select read the player's fighter as the rolled one from the cursor's arrival and the preview
## task on the code 0xf0 with the fighter's draw flag 0 through the confirm, and the bout was the arrival's fighter (2026-11-27).
func _roll_on_arrival(model: SelectModel) -> void:
	var pool := model.rollable()
	var first: int = pool[0]
	var last: int = pool[pool.size() - 1]
	var low := func(): return 0.0
	var high := func(): return 0.999
	var zero := func(): return 0
	model.cursor = [Roster.GRID_START, Roster.cell_of(1)]
	check(model.rolled[0].is_empty() and model.chosen_id(0) == -1, "no roll before the select's frame")
	model.step(low, zero)
	check(model.rolled[0].get("id", -1) == first and model.chosen_id(0) == first and model.rolled[1].is_empty(),
			"the arrival's frame rolls the RANDOM side only: %s" % [model.rolled])
	model.step(high, zero)
	check(model.rolled[0].id == first, "the later frames keep the roll")
	check(model.preview_id(0) == -1, "no preview of the roll while choosing")
	model.confirm(0, high, zero)
	check(model.confirmed[0] and model.rolled[0].id == first and model.chosen_id(0) == first, "the confirm keeps the arrival's roll")
	check(model.preview_id(0) == -1, "nor once confirmed")
	model.unconfirm()
	check(model.rolled[0].is_empty(), "unconfirm drops the roll")
	model.step(low, zero)
	var off := Roster.GRID_NEIGHBOURS[Roster.GRID_START][Roster.DIR_LEFT]
	model.move(0, -1, 0)
	check(model.cursor[0] != Roster.GRID_START and model.rolled[0].is_empty(), "leaving the cell drops the roll (%d -> %d)" % [Roster.GRID_START, off])
	model.move(0, 1, 0)
	if model.cursor[0] == Roster.GRID_START:
		model.step(high, func(): return 1)
		check(model.rolled[0].id == last, "coming back rolls again: %s" % [model.rolled[0]])
	else:
		check(false, "the cursor came back to the RANDOM cell (%d)" % model.cursor[0])
	# a confirm in the arrival's own frame (before the select's step) rolls then
	model.move(0, -1, 0)
	model.move(0, 1, 0)
	model.confirm(0, low, zero)
	check(model.rolled[0].get("id", -1) == first, "a confirm before the frame's roll rolls now")


func _resolve(model: SelectModel) -> void:
	SelectModel.reset_stage_history()                         # the RANDOM stage cell's draw below is the first since boot
	var mit := Roster.cell_of(1)
	var mina := Roster.cell_of(2)
	var rf := func(): return 0.5
	var ri := func(): return 4
	model.cursor = [mit, mit]
	model.k = [0, 0]
	var b := model.resolve(rf, ri)
	check(b.sides[0].id == 1 and b.sides[1].id == 1, "both sides Mitsurugi")
	check(b.sides[0].k == 0 and b.sides[1].k != 0, "the mirror match: the second side takes another variant (%d)" % b.sides[1].k)
	check(b.sides[0].fighter != "" and b.sides[1].fighter != "" and b.sides[0].fighter != b.sides[1].fighter, "two different glb files")
	check(b.sides[0].motions != "" and ResourceLoader.exists(b.sides[0].motions), "the pack of the roster entry")
	check(b.sides[0].w == 0 and b.sides[1].w == Roster.costume_of(b.sides[1].k), "the default weapon is the costume's")
	check(b.sides[0].weapon.ends_with("weapon_0368.glb") and ResourceLoader.exists(b.sides[1].weapon), "the weapon files: %s / %s" % [b.sides[0].weapon, b.sides[1].weapon])
	model.w = [3, -1]
	check(model.resolve(rf, ri).sides[0].weapon.ends_with("weapon_0371.glb"), "a picked weapon is a file of the group (j = 3)")
	model.w = [-1, -1]
	# the stage: the RANDOM stage cell's draw at the start (rand 0.5: the table's pair 15, Kunpaetku Shrine Ruin), a stage cell's own
	var want := model.stage_path(Vector2i(Roster.RANDOM_STAGES[15][0], Roster.RANDOM_STAGES[15][1]))
	check(b.stage == want and want != "", "the stage is the RANDOM stage cell's draw: %s" % b.stage)
	model.stage_cell = Roster.STAGE_GRID.find(6)
	b = model.resolve(rf, ri)
	check(b.stage.ends_with("stage_0102.glb") or not model.stage_available(model.stage_cell), "a stage cell gives its stage (Battle in the Strait): %s" % b.stage)
	model.cursor = [Roster.cell_of(Roster.RANDOM_ID), mit]
	if model.variants_of(Roster.RANDOM_ID).is_empty():
		print("random-fighter resolve checks skipped (no Olcadan body; run make import)")
	else:
		_random_cell(model, mit, ri)


## The stage select (states 5 / 6 of sc3_charselect_main, docs/04 2.2.2): the cursor starts on the RANDOM cell and steps along the
## neighbour table; the RANDOM cell draws from the random stage table (FUN_0026aa50) when the cursor comes onto it.
func _stages(model: SelectModel) -> void:
	var cells := model.available_stage_cells()
	check(model.stage_cell == Roster.GRID_START and Roster.STAGE_GRID[model.stage_cell] == Roster.GRID_RANDOM, "the stage cursor starts on the RANDOM cell")
	check(cells.size() <= 28 and not cells.has(4) and not cells.has(5), "the 27 stages and RANDOM, never the holes (%d)" % cells.size())
	for c in cells:
		for d in 4:
			model.stage_cell = c
			model.move_stage([-1, 0, 1, 0][d], [0, -1, 0, 1][d])
			var want: int = c
			var n: int = c
			for _i in Roster.GRID.size():
				n = Roster.grid_step(n, d)
				if model.stage_available(n):
					want = n
					break
			check(model.stage_cell == want, "stage cell %d, direction %d lands on %d (%d)" % [c, d, want, model.stage_cell])
	# regression: the layout-2 cells load layout 2's file (stage 9 day: a4 0164; the Palgaea shrine: 0190), not layout 1's
	for pair in [[20, "stage_0164.glb"], [28, "stage_0190.glb"]]:
		model.stage_cell = pair[0]
		var p := model.stage_path(model.stage_choice(func(): return 0.0))
		check(p.ends_with(pair[1]) or not ResourceLoader.exists("%s/%s" % [model.dir, pair[1]]), "stage cell %d loads %s: %s" % [pair[0], pair[1], p])
	check(model.stage_path(Vector2i(9, 3)) == "" and model.stage_path(Vector2i(99, 0)) == "", "no file for a layout or stage the game does not have")
	# regression: the RANDOM cell was offered when one pair of the random stage table had a file, and its draw landed on stages
	# without one; it needs them all, and without it the stage select opens on the first available cell
	var part := SelectModel.new()
	part._stage_paths[Vector2i(Roster.RANDOM_STAGES[1][0], Roster.RANDOM_STAGES[1][1])] = ""    # an asset set without stage 8
	part.open_stage_select()
	check(not part.stage_available(Roster.GRID_START) and part.stage_cell == part.available_stage_cells()[0], "RANDOM needs every random stage's file (cursor on %d)" % part.stage_cell)
	# regression: opening the stage select again kept the last cell and draw; state 5 starts on the RANDOM cell with no draw
	model.stage_cell = 25
	model.stage_pick = Vector2i(3, 0)
	model.open_stage_select()
	check(model.stage_cell == Roster.GRID_START and model.stage_pick.x < 0, "the stage select opens on RANDOM, undrawn")
	# the draw (FUN_0026aa50): floor(rand x 30) over the table, drawn again while among the last four picks, at most four draws
	SelectModel.reset_stage_history()
	var m := SelectModel.new()
	check(m.draw_stage(func(): return 0.0) == Vector2i(6, 0), "draw 0 is the table's first pair")
	check(SelectModel.stage_history == [0xff, 0xff, 0xff, 6], "the pick goes into the history: %s" % [SelectModel.stage_history])
	var seq := [0.0, 0.0, 0.5]
	var at := [0]
	var scripted := func():
		at[0] += 1
		return seq[mini(at[0] - 1, seq.size() - 1)]
	check(m.draw_stage(scripted) == Vector2i(10, 0) and at[0] == 3, "a recent pick is drawn again (%d draws)" % at[0])
	seq.assign([0.0, 0.5, 0.0, 0.5, 0.9])                     # in place: the lambda holds the array, not the variable
	at[0] = 0
	check(m.draw_stage(scripted) == Vector2i(10, 0) and at[0] == 4, "the fourth draw is taken as it is (%d draws)" % at[0])
	check(SelectModel.stage_history == [0xff, 6, 10, 10], "the history keeps the last four: %s" % [SelectModel.stage_history])
	check(m.draw_stage(func(): return 0.4) == Vector2i(10, 2), "a pair with layout 2 (stage | layout << 8 = 0x20a)")
	check(SelectModel.stage_history.back() == 0x20a, "kept as the u16 code")
	# regression: the history was the model's, so the select built anew after each bout forgot the last picks; the game's
	# (0x455448) is written only by FUN_0026aa50 and lives from boot
	var later := SelectModel.new()
	seq.assign([0.0, 0.9])
	at[0] = 0
	check(SelectModel.stage_history == [6, 10, 10, 0x20a], "a new model keeps the history: %s" % [SelectModel.stage_history])
	check(later.draw_stage(scripted) == Vector2i(25, 0) and at[0] == 2, "and a new model's draw avoids the last picks (%d draws)" % at[0])
	# the RANDOM cell draws when the cursor comes onto it and keeps the draw while it stays
	SelectModel.reset_stage_history()
	var r := SelectModel.new()
	var count := [0]
	var zero := func():
		count[0] += 1
		return 0.0
	check(r.stage_choice(zero) == Vector2i(6, 0) and count[0] == 1, "the start's draw")
	r.stage_choice(zero)
	check(count[0] == 1, "kept while the cursor stays")
	r.move_stage(1, 0)
	check(r.stage_choice(zero) == Roster.stage_of_cell(r.stage_cell) and r.stage_pick.x < 0, "another cell gives its own stage and drops the draw")
	r.move_stage(-1, 0)
	check(r.stage_cell == Roster.GRID_START and r.stage_choice(zero) == Vector2i(6, 0) and count[0] == 5, "back on RANDOM: drawn again; every draw is the recent pick, so the fourth is taken (%d draws)" % count[0])


## Regression: the random-fighter cell stood the pick's own body in; the game's bout has Olcadan's body (CHAR block 26) with the pick's
## pack (docs/04 2.2.1: the captured id 0x25, resource id the pick).  Regression: the select drew that pick itself, once a match, and
## gave him the pick's costume weapon; the battle load draws it (BoutSetup.draw_picks, test_round_reload.gd) with weapon 7.
func _random_cell(model: SelectModel, mit: int, ri: Callable) -> void:
	var olc := Roster.cell_of(Roster.RANDOM_ID)
	var draws := [0]
	var rf := func() -> float:
		draws[0] += 1
		return 0.5
	model.stage_cell = Roster.STAGE_GRID.find(6)                  # no RANDOM stage cell: its draw is not the pick's
	model.cursor = [olc, mit]
	model.k = [2, 0]
	var b := model.resolve(rf, ri)
	var s0: Dictionary = b.sides[0]
	check(s0.id == Roster.RANDOM_ID and s0.k == 2 and draws[0] == 0, "the side is Olcadan in the cell's variant, nothing drawn (%d)" % draws[0])
	check(s0.fighter == model.fighter_path(Roster.RANDOM_ID, 2) and s0.fighter.ends_with("fighter_0166.glb"), "the body is Olcadan's own, variant 2: %s" % s0.fighter)
	check(s0.w == Roster.RANDOM_WEAPON and s0.motions == "" and s0.weapon == "" and SelectModel.complete(s0),
			"weapon 7, his pack and weapon left to the battle load: %s" % [s0])
	check(not SelectModel.complete({}) and not SelectModel.complete({"id": 1, "fighter": "f", "motions": ""}), "another side without a pack is not complete")
	check(model.weapon_of(0) == Roster.RANDOM_WEAPON, "the select's index for him is 7 (%d)" % model.weapon_of(0))
	check(b.sides[1].id == 1 and b.sides[1].motions != "", "an ordinary side has its own pack")
	check(ResourceLoader.exists(b.stage), "the stage is a file: %s" % b.stage)
	model.cursor = [olc, olc]                                     # two Olcadans on the same variant: the mirror rule gives the second another
	model.k = [1, 1]
	b = model.resolve(rf, ri)
	check(b.sides[0].id == b.sides[1].id and b.sides[0].k == 1 and b.sides[1].k != 1, "the mirror match of two Olcadans: another variant (%d)" % b.sides[1].k)
	check(model.pickable(1) == not WeaponAttach.pick_files(1, model.dir).has(""), "pickable: the pack and weapon 7's file")
	check(not SelectModel.new("res://no_assets").pickable(1), "no files, no pick")


## The Legend mode (docs/04 2.2.2 "The Legend mode's cell"): the one player's two picks, side 1 in its Legend record's variant.
func _legend(model: SelectModel) -> void:
	var t := LegendTable.new()
	model.legend_mode(t)
	var mit := Roster.cell_of(1)
	check(model.waiting(1) and not model.waiting(0) and model.driven(0) == 0 and model.driven(1) == 1, "side 1 waits for the first pick")
	var c1: int = model.cursor[1]
	model.move(1, 1, 0)
	model.confirm(1, func(): return 0.5, func(): return 0)
	check(model.cursor[1] == c1 and not model.confirmed[1], "a waiting side neither moves nor confirms")
	# regression: while side 1 waited, its hidden cursor still enlarged the cell under it and its preview fighter stood there
	model.cursor[1] = mit
	check(model.cursor[0] != mit and not model.picks(1) and model.preview_id(1) == -1 and model.preview_id(0) == model.chosen_id(0),
			"a waiting side has no cursor on the grid and no preview")
	model.cursor[1] = c1                                # back, so the confirm below must bring it to side 0's cell
	model.cursor[0] = mit
	model.k[0] = 0
	for _i in 100:
		model.step(func(): return 0.5, func(): return 0)
	model.confirm(0, func(): return 0.5, func(): return 0)
	var rec_k: int = t.record_of(1).k
	var want_k: int = rec_k if model.variants_of(1).has(rec_k) else model.variants_of(1)[0]
	check(model.waiting(1) and model.cursor[1] == c1 and model.driven(0) == 1, "side 1 waits in the confirm's own frame")
	check(model.seconds == SelectModel.TIMER_SECONDS and model.timer_frames == 0 and model.timer_running, "with a fresh count at once")
	model.step(func(): return 0.5, func(): return 0)
	check(model.waiting(1), "and at its end")
	check(not model.steer(0, 0) and not model.waiting(1), "the next frame's pads find the second pick open")
	check(model.cursor[1] == mit and model.k[1] == want_k, "the second pick: side 0's cell, the record's variant (%d)" % model.k[1])
	check(model.picks(1) and model.cursor == [mit, mit] and model.preview_id(1) == 1, "then both cursors stand on the cell, side 1 previewed")
	model.variant(1, 1)
	check(model.k[1] == want_k, "side 1 keeps the record's variant")
	model.move(1, 1, 0)
	var id := model.fighter_id(1)
	if id > 0:
		var rk: int = t.record_of(id).k
		check(model.k[1] == (rk if model.variants_of(id).has(rk) else model.variants_of(id)[0]), "the next cell in its record's variant")
	var m2 := SelectModel.new()
	m2.legend_mode(t)
	m2.cursor = [mit, mit]
	var frames := (SelectModel.TIMER_SECONDS + 1) * SelectModel.TIMER_FRAMES
	for _i in frames:
		m2.step(func(): return 0.5, func(): return 0)
	check(m2.confirmed == [true, false] and m2.timer_running and m2.seconds == SelectModel.TIMER_SECONDS, "the run-out takes the first pick only")
	for _i in frames:
		m2.step(func(): return 0.5, func(): return 0)
	check(m2.both_confirmed(), "and the second at its own run-out")
	# regression: switching the Legend mode off left side 1 in its Legend record's variant
	var m3 := SelectModel.new()
	var pick := -1
	for r in t.records:
		var vs := m3.variants_of(r.id)
		if vs.has(1) and vs.has(r.k) and r.k != 1:
			pick = r.id
			break
	if pick > 0:
		m3.legend_mode(t)
		m3.cursor[1] = Roster.cell_of(pick)
		m3._onto_cell(1)
		var lk: int = m3.k[1]
		m3.normal_mode()
		check(lk == t.record_of(pick).k and m3.legend.is_empty() and m3.k[1] == 1 and not m3.waiting(1),
				"the Legend mode off: side 1 back in its own variant (%d -> %d)" % [lk, m3.k[1]])
	# regression: the opponent's start cell (Tira's) keeps the fighter object's variant, the costume B, not her record's 4
	var m4 := SelectModel.new()
	var tira := Roster.cell_of(Roster.SIDE_START[1])
	if m4.cursor[1] == tira and m4.variants_of(Roster.SIDE_START[1]).has(4):
		m4.legend_mode(t)
		check(t.record_of(Roster.SIDE_START[1]).k == 4 and m4.k[1] == 1, "the Legend select's Tira in variant 1 (%d)" % m4.k[1])
		m4.move(1, 1, 0)
		m4.cursor[1] = tira
		m4._onto_cell(1)
		check(m4.k[1] == 1, "and when the cursor comes back")
	# regression: a run of player 2 made side 1 the second pick as well, so its picks were player 1's
	var m5 := SelectModel.new()
	m5.legend_mode(t, 1)
	check(m5.second == 0 and m5.waiting(0) and not m5.waiting(1) and m5.driven(1) == 1 and m5.driven(0) == 0, "player 2: side 0 waits")
	m5.cursor[1] = mit
	m5.k[1] = 1
	check(m5.legend_code() == Roster.grid_code(mit), "the panel on player 2's cell")
	m5.confirm(1, func(): return 0.5, func(): return 0)
	m5.step(func(): return 0.5, func(): return 0)
	check(not m5.steer(0, Pad.LEFT) and m5.waiting(0), "side 0's turn in the next frame comes before side 1's, which opens it")
	m5.step(func(): return 0.5, func(): return 0)
	check(not m5.waiting(0) and m5.cursor[0] == mit and m5.k[0] == want_k and m5.driven(1) == 0,
			"its confirm opens side 0's pick on its cell, in the record's variant (%d)" % m5.k[0])
	m5.variant(0, 1)
	check(m5.k[0] == want_k, "which side 0 keeps")
	m5.confirm(0, func(): return 0.5, func(): return 0)
	check(m5.both_confirmed() and m5.chosen_id(1) == 1 and m5.chosen_id(0) == 1, "both picks from player 2's pad")
	m5.normal_mode()
	check(m5.second == -1 and m5.legend.is_empty() and not m5.waiting(0), "and off again")
	var f := model.bout_files(1, 99)
	check(not f.is_empty() and f.k == model.variants_of(1)[0] and f.fighter != "" and f.motions != "", "a missing variant plays the fighter's first")
	if not model.variants_of(Roster.RANDOM_ID).is_empty():
		var o := model.bout_files(Roster.RANDOM_ID, 0)
		check(o.w == Roster.RANDOM_WEAPON and o.motions == "" and SelectModel.complete(o), "Olcadan: his body, the pick is the battle load's (%s)" % [o])


## The Standard mode's select (SelectModel.solo): the computer's side has no pick (state 0xd): it counts as chosen, shows no cursor
## or preview, the player's confirm alone ends the fighter select, the run-out confirms only the player, and the player's files.
func _solo(model: SelectModel) -> void:
	var rand := func(): return 0.5
	var ri := func(): return 0
	model.solo(0)                                       # the player on side 0
	check(model.confirmed == [false, true] and model.no_pick == [false, true], "side 1 has no pick and counts as chosen")
	check(not model.picks(1) and model.picks(0) and model.preview_id(1) == -1, "no cursor, no preview")
	check(model.side_files(1).is_empty() and model.side_files(0).is_empty(), "no files before the confirm")
	var mit := Roster.cell_of(1)
	model.cursor[0] = mit
	model.k[0] = model.variants_of(1)[0]
	check(not model.step(rand, ri), "still choosing")
	model.confirm(0, rand, ri)
	check(model.both_confirmed() and not model.step(rand, ri) and not model.step(rand, ri) and model.step(rand, ri)
			and not model.timer_running, "the player's confirm ends the fighter select")
	var f := model.side_files(0)
	check(f.id == 1 and f.k == model.k[0] and f.fighter != "" and f.motions != "" and f.w == Roster.costume_of(f.k), "the player's files")
	model.unconfirm()
	check(model.confirmed == [false, true], "unconfirm keeps the side without a pick")
	for _i in (SelectModel.TIMER_SECONDS + 1) * SelectModel.TIMER_FRAMES + 1:
		model.step(rand, ri)
	check(model.both_confirmed() and model.rolled[1].is_empty(), "the run-out confirms the player only")


## The versus champion keeps its fighter: its side chosen at once on the cell it starts on, the other still choosing.
func _keep(model: SelectModel) -> void:
	model.start_at([Roster.new_start(0), {"code": 6, "k": 3}], 1)
	model.keep(1)
	check(model.confirmed == [false, true] and model.cursor[1] == Roster.cell_of(6) and model.k[1] == 3 and model.chosen_id(1) == 6
			and model.chosen_k(1) == 3, "side 1 kept: Xianghua 3")
	# a champion that had picked by RANDOM (its code 0xf0): the roulette's word 3, whose first roll is the pick
	var m := SelectModel.new(model.dir)
	m.start_at([{"code": Roster.GRID_RANDOM, "k": 4}, Roster.new_start(1)], 0)
	m.keep(0)
	check(m.confirmed == [false, false] and m.cursor[0] == Roster.GRID_START, "on the RANDOM cell not chosen yet")
	m.step(func(): return 0.0, func(): return 2)
	check(m.confirmed == [true, false] and m.rolled[0].get("id", -1) == m.rollable()[0] and m.timer_running,
			"its first roll is the pick (%s)" % [m.rolled[0]])
	check(m.take_sounds().is_empty(), "without a sound")


## Regression: both cursors started on the RANDOM cell.  A new game's P1 starts on Zasalamel (0x24), P2 on Tira (0x23) in
## costume B (FUN_0019e9f0; the ids of reload_standard1.json's select from its first frame), later selects where the cursors stood.
func _starts() -> void:
	var m := SelectModel.new()
	check(m.cursor == [Roster.cell_of(0x24), Roster.cell_of(0x23)] and m.cursor == [0, 9] and m.k == [0, 1],
			"a new game: Zasalamel in variant 0, Tira in 1 (%s, %s)" % [m.cursor, m.k])
	check(m.starts() == [Roster.new_start(0), Roster.new_start(1)], "and that is what is kept (%s)" % [m.starts()])
	m.start_at([{"code": 1, "k": 4}, {"code": 0x26, "k": 0}])
	check(m.cursor == [Roster.cell_of(1), Roster.GRID_START] and m.k[0] == 4, "a kept cell in its variant; a code without a cell: RANDOM")
	check(m.starts() == [{"code": 1, "k": 4}, {"code": Roster.GRID_RANDOM, "k": 0}], "kept again (%s)" % [m.starts()])
	# sc3_scene0b_init_battle_load: two players on one cell in one variant, the one without the cabinet a variant back
	for t in [[2, 0, [2, 1]], [2, 1, [1, 2]], [0, 0, [0, 1]], [0, 1, [1, 0]]]:
		m = SelectModel.new()
		m.start_at([{"code": 1, "k": t[0]}, {"code": 1, "k": t[0]}], t[1])
		check(m.k == t[2], "variant %d twice, side %d holds the cabinet: %s" % [t[0], t[1], m.k])
	# FUN_00264ac8: the second pick of one player goes back to its side's new start
	m = SelectModel.new()
	m.training_mode(0)
	m.cursor = [Roster.cell_of(1), Roster.cell_of(2)]
	m.k = [3, 2]
	check(m.starts() == [{"code": 1, "k": 3}, {"code": 0x23, "k": 2}], "training: the computer's cell is Tira's again (%s)" % [m.starts()])


## A side's pad in one frame: each direction bit steps from the frame's cell in the order up, down, left, right and the last one
## stays; the variant steps only on a frame the cursor stayed (sc3_charselect_main's side state 0, uStack_13c).
func _pads(m: SelectModel) -> void:
	var r := func(): return 0.0
	var ri := func(): return 0
	var from := Roster.cell_of(1)
	m.cursor[0] = from
	m.move(0, 1, 0)
	var right: int = m.cursor[0]
	m.cursor[0] = from
	m.move(0, 0, 1)
	var down: int = m.cursor[0]
	check(right != from and down != from and right != down, "two ways off the cell")
	m.cursor[0] = from
	m.pad(0, 0, Pad.DOWN | Pad.RIGHT, r, ri)
	check(m.cursor[0] == right, "a diagonal: the last direction alone (%d)" % m.cursor[0])
	m.cursor[0] = from
	m._onto_cell(0)
	var k: int = m.k[0]
	m.pad(0, Pad.G, Pad.RIGHT, r, ri)
	check(m.cursor[0] == right and m.cell_k[0].get(right, 0) == 0, "a moving frame steps no variant")
	m.pad(0, Pad.G, 0, r, ri)
	check(m.k[0] == m.variants_of(m.fighter_id(0))[1 % m.variants_of(m.fighter_id(0)).size()], "a still one does")
	m.cursor[0] = from
	m._onto_cell(0)
	check(m.k[0] == k, "the cell left keeps its variant")


## Regression: a move put the new cell in the fighter's first variant.  Every cell keeps the variant each side left it in, at first
## 0 for P1 and 1 for P2 (FUN_0025d7c0: the cell's bytes +0x110 / +0x111).
func _cell_variants(m: SelectModel) -> void:
	var c0: int = m.cursor[0]
	m.variant(0, 1)
	m.variant(0, 1)
	var left: int = m.k[0]
	m.move(0, 1, 0)
	check(m.cursor[0] != c0 and m.k[0] == 0, "P1's next cell in its own variant 0 (%d)" % m.k[0])
	m.move(0, -1, 0)
	check(m.cursor[0] == c0 and m.k[0] == left and left == 2, "back on the first cell: the variant it was left in (%d)" % m.k[0])
	m.move(1, 0, 1)
	check(m.fighter_id(1) >= 0 and m.k[1] == 1, "P2's next cell in variant 1 (%d)" % m.k[1])
	m.cursor[1] = c0
	m._onto_cell(1)
	check(m.k[1] == 1 and m.k[0] == 2, "the sides' variants of one cell are their own")


## Two sides never stand on one fighter in one variant (sc3_charselect_main's state 3, B03 0x262a3c .. 0x262d34).
func _parting() -> void:
	var mit := Roster.cell_of(1)
	var d: int = Roster.GRID_NEIGHBOURS[mit][Roster.DIR_RIGHT]
	var m := SelectModel.new()
	m.cursor = [d, mit]
	m.k = [0, 0]
	m.move(0, -1, 0)
	check(m.cursor[0] == mit and m.k == [1, 0], "a move onto the other's fighter and variant steps on (%s)" % [m.k])
	m.take_sounds()
	m.variant(0, -1)
	check(m.k == [5, 0] and _sounded(m), "a step back onto the other's variant goes on back, past it (%s)" % [m.k])
	m.variant(0, 1)
	check(m.k == [1, 0] and _sounded(m), "and forward past it (%s)" % [m.k])
	m._variants[1] = [0, 1]                            # two variants: the step comes back to the one it left
	m.variant(0, 1)
	check(m.k == [1, 0] and not _sounded(m), "nothing changed, no sound")
	m._variants.erase(1)
	m.confirmed[1] = true
	m.variant(0, -1)
	check(m.k == [5, 0], "a confirmed side's variant is taken too")
	m = SelectModel.new()                              # the other side's roll on RANDOM is the same fighter: the roll steps back
	m.cursor = [d, Roster.GRID_START]
	m.rolled[1] = {"id": 1, "k": 0}
	m.move(0, -1, 0)
	check(m.k[0] == 0 and m.rolled[1] == {"id": 1, "k": 5}, "the roll steps back instead (%s)" % [m.rolled[1]])
	m = SelectModel.new()
	m.solo(0)
	m.cursor = [d, mit]
	m.k = [0, 0]
	m.move(0, -1, 0)
	check(m.k[0] == 0, "not against a side without a pick")


func _sounded(m: SelectModel) -> bool:
	return m.take_sounds().has(SelectModel.SOUND_VARIANT)


## Training's select (SelectModel.training_mode, docs/04 2.2.2 "The side states"): the player's side picks first, the computer's
## waits, then the same player picks it with a fresh count on its own cursor; the player on either side.
func _training(model: SelectModel) -> void:
	var r := func(): return 0.5
	var ri := func(): return 0
	model.training_mode(1)
	check(model.second == 0 and model.waiting(0) and not model.waiting(1) and model.driven(1) == 1, "side 0 waits for P2's pick")
	var c0: int = model.cursor[0]
	model.move(0, 1, 0)
	model.confirm(0, r, ri)
	check(model.cursor[0] == c0 and not model.confirmed[0] and model.preview_id(0) == -1, "a waiting side neither moves nor confirms")
	model.move(1, 1, 0)
	var c1: int = model.cursor[1]
	for _i in 100:
		model.step(r, ri)
	model.confirm(1, r, ri)
	check(model.confirmed == [false, true] and model.driven(1) == 0 and model.waiting(0), "then P2's keys drive side 0")
	check(model.seconds == SelectModel.TIMER_SECONDS and model.timer_frames == 0 and model.timer_running, "with a fresh count")
	# side 0's turn in the loop comes before side 1's: its pick opens in the next frame, after its pad [capture select_legend2.json;
	# regression: a frame later still]
	model.step(r, ri)
	check(model.waiting(0) and not model.steer(0, 0) and model.waiting(0), "side 0 still waits at the next frame's pads")
	model.step(r, ri)
	check(not model.waiting(0) and model.opened == 0 and model.cursor[0] == c0 and model.cursor[1] == c1, "it opens, its cursor where it was")
	var id := model.fighter_id(0)
	if id >= 0 and model.variants_of(id).size() > 1:
		var k0: int = model.k[0]
		model.variant(0, 1)
		check(model.k[0] != k0, "the computer's variant steps")
	model.confirm(0, r, ri)
	for _i in 2:
		model.step(r, ri)
	check(model.both_confirmed() and not model.timer_running, "both chosen")
	var m2 := SelectModel.new()
	m2.training_mode(0)
	var frames := (SelectModel.TIMER_SECONDS + 1) * SelectModel.TIMER_FRAMES
	for _i in frames:
		m2.step(r, ri)
	check(m2.confirmed == [true, false] and m2.timer_running, "the run-out takes the player's pick only")
	for _i in frames:
		m2.step(r, ri)
	check(m2.both_confirmed(), "and the computer's at its own run-out")
	m2.normal_mode()
	check(m2.second == -1 and not m2.waiting(0) and not m2.waiting(1), "training off")
