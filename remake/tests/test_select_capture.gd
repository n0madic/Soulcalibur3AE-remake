extends SceneTree
## The character select's rules (SelectModel, SelectView2D's cells; docs/04-content-tables.md 2.2.2) frame by frame against
## tools/select_capture.py's captures of the game:
##
##   SC3_SELECT_CAPTURE=$PWD/work/captures/select_versus1.json \
##       godot --headless --path remake --script res://tests/test_select_capture.gd
##
## Each pair of consecutive frames is one step on its own: the model and the view take the first frame's words, one input a side (none,
## a direction, a variant step or a confirm, of those the capture's pads wrote in the last LATE frames) is played as the select
## plays it, then the frame (SelectModel.step, SelectView2D._cells_step and the cursors' clocks), and every word `_words` lists
## must be the second frame's.  A RANDOM roll takes the captured fighter and variant (its draws are the bout generators', not
## captured), which must be one the roulette can give.  SC3_SELECT_VERBOSE=N prints the first N steps off.
##
## The weapon words are the select's k & 1 while a preview's files load; then the load puts the side's last WEAP-file index
## (+0x236e, 0 from the boot) into them, as GameFlow.load_weapon_words does for the bout, also counted and checked (`settled`).
##
## A capture with `--join` (select_join1.json .. select_join3.json) also checks the frame in which the other player joins
## (`_joined`: SelectModel.versus_join and the frames after it).
##
## A hand-made select, the port's own frames written as a capture's, plays through the same check first (`_self_check`): it must
## pass as it is and fail with one word changed, so the check itself is tested without a capture.

const LATE := 40                           # frames a written press can act later (the pads' task reads it a frame on; the tool's reads lag)
const CHOSEN := [7, 0xc]                   # the side states of a side that has chosen (confirmed, placed)
const NO_PICK := 0xd
const WAITS := 2
const CHOOSES := 0
const DIRS := [Pad.LEFT, Pad.RIGHT, Pad.UP, Pad.DOWN]
const CELL_K := 2                          # the places in a captured cell (the capture's `cell_fields`)
const CELL_FACE := 4
const CELL_STATE := 5
const CELL_CLOCK := 6
const ASKED := 1
const MODE_VERSUS := 0xd
const JOIN_FRAMES := 6                     # frames after a join compared
const LOADED := 5                          # a preview's load state +0x5350: its files are in
const SELECTING := 3                       # the main task's +0x56 in the character select
const STATE_WAIT := 4                      # both sides chosen, before the stage select (5, 6)
const MODE_LEGEND := 0x1b
const SECOND_PICK := 2                    # a side's control word (+0x5e + side): the other side's pad picks it
const MODE_TRAINING := 0x1a

var failures := 0
var verbose := OS.get_environment("SC3_SELECT_VERBOSE").to_int()


func _initialize() -> void:
	_self_check()
	var caps := OS.get_environment("SC3_SELECT_CAPTURE")
	if caps == "":
		print("no SC3_SELECT_CAPTURE: the capture's check skipped")
	for path in caps.split(",", false):
		_capture(path)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _ints(a: Array) -> Array:
	return a.map(func(x: float) -> int: return int(x))


## The model and the view on frame `f`.
static func _load(f: Dictionary, m: SelectModel, v: SelectView2D) -> void:
	var states := _ints(f.states)
	for s in 2:
		m.cell_k[s] = {}
		for c in f.cells.size():
			if f.cells[c] != null:
				m.cell_k[s][c] = int(f.cells[c][CELL_K][s])
		m.cursor[s] = int(f.cursors[s].cell)
		m.confirmed[s] = CHOSEN.has(states[s]) or states[s] == NO_PICK
		m.no_pick[s] = states[s] == NO_PICK
		var p: Dictionary = f.fighters[s]
		var on_random := Roster.grid_code(m.cursor[s]) == Roster.GRID_RANDOM
		m.k[s] = 0 if on_random else int(p.variant)
		m.w[s] = -1
		m.rolled[s] = {"id": int(f.roll[s]), "k": int(p.k)} if int(f.roll[s]) != 0 else {}
		v.cursor_t[s] = float(f.cursors[s].clock)
		v._at[s] = int(f.cursors[s].was)
		v._chose[s] = not m.confirmed[s]                       # (it was choosing in the last frame)
	m.seconds = int(f.timer[0])
	m.timer_frames = int(f.timer[1])
	m.timer_running = int(f.timer[2]) != 0
	m.stands = states.map(func(x: int) -> bool: return x == CHOSEN[1] or x == NO_PICK)
	m._chosen_now = [false, false]
	m.fighter_frames = int(f.frames)
	m.opening = int(m.second >= 0 and m.confirmed[1 - m.second] and int(f.control[m.second]) == 0)
	m.take_sounds()
	v.cell_state = {}
	v.cell_face = {}
	for c in f.cells.size():
		if f.cells[c] == null:
			continue
		v.cell_state[c] = int(f.cells[c][CELL_STATE])
		v.cell_face[c] = int(f.cells[c][CELL_FACE])
		if v.cell_state[c] in [SelectView2D.PULSING, SelectView2D.COPYING]:
			v.cell_t = float(f.cells[c][CELL_CLOCK])
	if f.get("copy") != null:
		v.subface_t = float(f.copy[1])


## Frame `f` as `_words` gives it: per side the cursor's cell, the variant, the fighter and variant its object loads, the weapon,
## the cursor's clock and whether it has chosen; the timer; per cell the variants, the state and the face; the shared cell's clocks.
static func _game_words(f: Dictionary) -> Dictionary:
	var out := {}
	for s in 2:
		var p: Dictionary = f.fighters[s]
		var state := int(f.states[s])
		var random := Roster.grid_code(int(f.cursors[s].cell)) == Roster.GRID_RANDOM
		out["cell%d" % s] = int(f.cursors[s].cell)
		out["chosen%d" % s] = CHOSEN.has(state) or state == NO_PICK
		out["clock%d" % s] = float(f.cursors[s].clock)
		if state != NO_PICK and state != WAITS:
			out["variant%d" % s] = [int(p.k) if random else int(p.variant), int(p.k)]
			out["fighter%d" % s] = int(p.id)
			if not int(p.model) in [ASKED, LOADED]:            # (asked for: the frame Olcadan's 7 is not in yet)
				out["weapon%d" % s] = int(p.w)
	out["timer"] = _ints(f.timer)
	for c in f.cells.size():
		if f.cells[c] == null:
			continue
		var random := Roster.grid_code(c) == Roster.GRID_RANDOM
		out["k%d" % c] = _ints(f.cells[c][CELL_K]) if not random else []      # (the RANDOM cell's bytes hold its roll)
		out["state%d" % c] = int(f.cells[c][CELL_STATE])
		out["face%d" % c] = int(f.cells[c][CELL_FACE]) if not random else 0
		if out["state%d" % c] in [SelectView2D.PULSING, SelectView2D.COPYING]:
			out["pulse"] = float(f.cells[c][CELL_CLOCK])
	if f.get("copy") != null:
		out["copy"] = float(f.copy[1])
	return out


## The port's words, those of `like` (the game's frame).
static func _words(m: SelectModel, v: SelectView2D, like: Dictionary) -> Dictionary:
	var out := {}
	for s in 2:
		out["cell%d" % s] = m.cursor[s]
		out["chosen%d" % s] = m.confirmed[s]
		out["clock%d" % s] = v.cursor_t[s]
		if like.has("variant%d" % s):
			out["variant%d" % s] = [m.chosen_k(s), m.chosen_k(s)]
			out["fighter%d" % s] = m.chosen_id(s)
		if like.has("weapon%d" % s):
			out["weapon%d" % s] = Roster.default_weapon(m.chosen_id(s), m.chosen_k(s))
	out["timer"] = [m.seconds, m.timer_frames, int(m.timer_running)]
	for c in Roster.GRID.size():
		if not like.has("k%d" % c):
			continue
		var random := Roster.grid_code(c) == Roster.GRID_RANDOM
		out["k%d" % c] = [int(m.cell_k[0].get(c, 0)), int(m.cell_k[1].get(c, 1))] if not random else []
		var state := int(v.cell_state.get(c, SelectView2D.SMALL))
		out["state%d" % c] = SelectView2D.PULSING if state == SelectView2D.COPYING else state   # (the cell's task has run)
		out["face%d" % c] = int(v.cell_face.get(c, 0)) if not random else 0
	if like.has("pulse"):
		out["pulse"] = v.cell_t
	if like.has("copy"):
		out["copy"] = v.subface_t
	return out


static func _diff(a: Dictionary, b: Dictionary) -> Array:
	var out := []
	for w in b:
		var same: bool = is_equal_approx(a[w], b[w]) if b[w] is float else a.get(w) == b[w]
		if not same:
			out.append("%s %s, the game's %s" % [w, a.get(w), b[w]])
	return out


## The select's frame with the pads' bits `bits` per side, `g` the frame that follows (its rolls).
static func _step(m: SelectModel, v: SelectView2D, bits: Array, g: Dictionary) -> bool:
	for s in 2:
		var b := int(bits[s])
		m.pad(m.driven(s) if m.second >= 0 else s, b, b, g_rand(m, g), g_rand_int(m, g))
	m.step(g_rand(m, g), g_rand_int(m, g))
	v._cells_step()
	for s in 2:
		v.cursor_t[s] = SelectView2D._pulse_step(v.cursor_t[s])
	return true


## The draws that roll the fighter and the variant of the captured frame `g`, side 0's roll first.
static func g_rand(m: SelectModel, g: Dictionary) -> Callable:
	return func() -> float:
		for s in 2:
			if m.rolled[s].is_empty() and int(g.roll[s]) != 0:
				return (m.rollable().find(int(g.roll[s])) + 0.5) / m.rollable().size()
		return 0.0


static func g_rand_int(m: SelectModel, g: Dictionary) -> Callable:
	return func() -> int:
		for s in 2:
			if m.rolled[s].is_empty() and int(g.roll[s]) != 0:
				return m.variants_of(int(g.roll[s])).find(int(g.fighters[s].k))
		return 0


## P1's cursor clock went one step on from `a` to `b`: one update between the two reads.
static func _one_step(a: float, b: float) -> bool:
	return is_equal_approx(SelectView2D._pulse_step(a), b)


func _capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var stats := _steps(cap)
	print("%s: %s" % [path.get_file(), stats])
	check(stats.steps > 100 and stats.off == 0, "%s: every step the game's (%d of %d off)" % [path.get_file(), stats.off, stats.steps])
	check(stats.windows == 0, "%s: the windows on the half without the player (%d frames off)" % [path.get_file(), stats.windows])
	if cap.get("join", "") != "":
		_joined(cap, path.get_file())
	check(stats.unsettled == 0, "%s: a loaded preview's weapon words are the side's WEAP-file index" % path.get_file())
	var bout: Array = cap.get("bout", [])
	if not bout.is_empty():
		var sides: Array = bout.back().fighters
		for s in 2:
			var p: Dictionary = sides[s]
			check(int(p.w) == int(p.slot_w) and int(p.pick_w) == int(p.slot_w),
					"%s: in the fight too (side %d: k %d, w %d, index %d)" % [path.get_file(), s, p.k, p.w, p.slot_w])


## The other player joins (FUN_00261418): the last frame of the one player's select through SelectModel.versus_join, then idle
## frames against the versus select's.  The timer, set to 40 by the join, counts the frames since.
func _joined(cap: Dictionary, file: String) -> void:
	var frames: Array = cap.frames
	var k := 1
	while k < frames.size() and (int(frames[k].mode) != MODE_VERSUS or int(frames[k - 1].mode) == MODE_VERSUS):
		k += 1
	if k + JOIN_FRAMES >= frames.size():
		check(false, "%s: no join" % file)
		return
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	_mode(m, frames[k - 1])
	_load(frames[k - 1], m, v)
	var j := k - 1                                     # in the stage select its cursor is the picking side's: the fighters'
	while int(frames[j].state) > STATE_WAIT:           # cells from before it
		j -= 1
	for s in 2:
		m.cursor[s] = int(frames[j].cursors[s].cell)
	m.versus_join()
	v._cells_step()
	for s in 2:
		v.cursor_t[s] = SelectView2D._pulse_step(v.cursor_t[s])
	var at := 1
	var off := []
	for i in range(k + 1, k + JOIN_FRAMES):           # (the select's own frame, 1 after the join, is read inside its update)
		var g: Dictionary = frames[i]
		while at < int(g.timer[1]):
			_step(m, v, [0, 0], g)
			at += 1
		var want := _game_words(g)
		for d in _diff(_words(m, v, want), want):
			off.append("frame %d: %s" % [g.frame, d])
		check(m.no_pick == [false, false] and _ints(g.control) == [1, 1], "%s: both on their own pads" % file)
	check(v.pulsing_cell() == _pulsing(frames[k + JOIN_FRAMES - 1]), "%s: the shared cell" % file)
	check(off.is_empty(), "%s: the join in state %d as the game's: %s" % [file, frames[k - 1].state, off.slice(0, 6)])
	print("  the join in state %d: %d frames compared, %d words off" % [frames[k - 1].state, JOIN_FRAMES - 1, off.size()])
	v.free()


## The captured frame's pulsing cell, -1 for none.
static func _pulsing(f: Dictionary) -> int:
	for c in f.cells.size():
		if f.cells[c] != null and int(f.cells[c][CELL_STATE]) in [SelectView2D.PULSING, SelectView2D.COPYING]:
			return c
	return -1


## Frame `n` of a select the port plays, as the capture tool writes it.
static func _frame(n: int, m: SelectModel, v: SelectView2D) -> Dictionary:
	var out := {"frame": n, "state": SELECTING, "mode": 0, "frames": m.fighter_frames, "human": 0,
		"timer": [m.seconds, m.timer_frames, int(m.timer_running)], "roll": [0, 0], "states": [], "cursors": [], "fighters": [],
		"cells": [], "copy": null}
	for s in 2:
		out.states.append(CHOSEN[0] if m.confirmed[s] else CHOOSES)
		out.cursors.append({"cell": m.cursor[s], "was": v._at[s], "clock": v.cursor_t[s]})
		out.fighters.append({"id": m.chosen_id(s), "k": m.chosen_k(s), "variant": m.chosen_k(s), "w": m.weapon_of(s), "model": 1})
	for c in Roster.GRID.size():
		if Roster.grid_code(c) == Roster.GRID_EMPTY:
			out.cells.append(null)
			continue
		var cell := [0, 0, 0, 0, 0, 0, 0]
		cell[CELL_K] = [int(m.cell_k[0].get(c, 0)), int(m.cell_k[1].get(c, 1))]
		cell[CELL_FACE] = int(v.cell_face.get(c, 0))
		cell[CELL_STATE] = SelectView2D.PULSING if v.cell_state.get(c, 0) == SelectView2D.COPYING else int(v.cell_state.get(c, SelectView2D.SMALL))
		cell[CELL_CLOCK] = v.cell_t
		out.cells.append(cell)
		if cell[CELL_STATE] == SelectView2D.PULSING:
			out.copy = [c, v.subface_t, 0]
	return out


func _self_check() -> void:
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	var none := func() -> float: return 0.0
	var none_int := func() -> int: return 0
	var cap := {"pads": [], "frames": []}
	# side 0 to its right neighbour, a variant on, back and onto side 1's cell; side 1 a variant back
	var plays := {5: [Pad.RIGHT, 0], 20: [Pad.G, 0], 35: [Pad.LEFT, Pad.PREV], 50: [0, Pad.G]}
	for n in 200:
		var bits: Array = plays.get(n, [0, 0])
		if n == 60:
			bits = [_way(m, m.cursor[0], m.cursor[1]), 0]
		elif n > 60 and n % 15 == 0 and m.cursor[0] != m.cursor[1] and n < 180:
			bits = [_way(m, m.cursor[0], m.cursor[1]), 0]
		for s in 2:
			m.pad(s, int(bits[s]), int(bits[s]), none, none_int)
		m.step(none, none_int)
		v._cells_step()
		for s in 2:
			v.cursor_t[s] = SelectView2D._pulse_step(v.cursor_t[s])
		if bits != [0, 0]:
			cap.pads.append([n, bits[0], bits[1]])
		cap.frames.append(_frame(n, m, v))
	v.free()
	var stats := _steps(cap)
	check(stats.steps > 150 and stats.off == 0 and stats.moves > 2 and stats.variants > 1 and stats.shared > 5,
			"the hand-made select passes its own check: %s" % stats)
	cap.frames[100].fighters[1].k = int(cap.frames[100].fighters[1].k) + 1
	check(_steps(cap).off >= 1, "a wrong variant is seen")


## The direction that brings a cursor from cell `a` nearest to cell `b` on the grid.
static func _way(m: SelectModel, a: int, b: int) -> int:
	var best := 0
	var left := 1e9
	for bits: int in DIRS:
		var c := m._steered(a, bits, m.available)
		var d: float = SelectView2D.CELL_POS[c].distance_to(SelectView2D.CELL_POS[b])
		if c != a and d < left:
			left = d
			best = bits
	return best


## Every step of a capture through the port: the counts of the steps, the inputs played, and those off.
func _steps(cap: Dictionary) -> Dictionary:
	var frames: Array = cap.frames
	var m := SelectModel.new()
	var v := SelectView2D.new(m)
	var writes: Array = cap.pads
	var stats := {"steps": 0, "torn": 0, "off": 0, "moves": 0, "variants": 0, "confirms": 0, "rolls": 0, "both": 0, "shared": 0,
		"settled": 0, "unsettled": 0, "windows": 0}
	var torn := {}
	for i in range(1, frames.size()):
		if frames[i].cursors.has(null) or frames[i - 1].cursors.has(null):
			continue
		if int(frames[i].frame) != int(frames[i - 1].frame) + 1 or not _one_step(float(frames[i - 1].cursors[0].clock), float(frames[i].cursors[0].clock)):
			torn[i] = true
	var stale := false                                     # the Legend mode's opponent object, not drawn: unset until its cursor moves
	var first := 0                                         # the first write that can still act
	var shown := 0
	for i in range(1, frames.size()):
		var f: Dictionary = frames[i - 1]
		var g: Dictionary = frames[i]
		if int(g.frame) != int(f.frame) + 1 or int(f.state) != SELECTING or int(g.state) != SELECTING or int(f.mode) != int(g.mode):
			continue
		if f.cursors.has(null) or g.cursors.has(null) or f.states.has(float(NO_PICK)) != g.states.has(float(NO_PICK)):
			continue                                           # (the set-up's second frame gives Standard's computer its state)
		var o := 1 - int(g.human)
		if int(g.mode) == MODE_LEGEND:
			if int(f.control[o]) != SECOND_PICK:
				stale = int(g.control[o]) == SECOND_PICK
			elif int(f.cursors[o].cell) != int(g.cursors[o].cell) and int(g.fighters[o].id) == int(g.fighters[o].code):
				stale = false                                  # (the opening's own cell and code reach the object's id later)
		if torn.has(i) or torn.has(i - 1):
			stats.torn += 1                                    # one of the two was read before or in its frame's update
			continue
		if f.get("timer_set", false):
			f.timer[0] = 40.0
		while first < writes.size() and int(writes[first][0]) < int(g.frame) - LATE:
			first += 1
		var may := [[0], [0]]
		for j in range(first, writes.size()):
			if int(writes[j][0]) > int(g.frame):
				break
			for s in 2:
				var bits := int(writes[j][1 + s])
				if bits != 0 and not may[s].has(bits):
					may[s].append(bits)
		_mode(m, f)
		_windows(g, stats)
		var want := _game_words(g)
		if stale:
			for word in ["variant", "fighter", "weapon"]:
				want.erase("%s%d" % [word, o])
		var best := []
		var used := []
		for a in may[0]:
			for b in may[1]:
				_load(f, m, v)
				m.loaded = _ints(g.states).map(func(x: int) -> bool: return x == CHOSEN[1])
				_step(m, v, [a, b], g)
				var off := _diff(_words(m, v, want), want)
				if used.is_empty() or off.size() < best.size():
					best = off
					used = [a, b]
				if best.is_empty():
					break
			if best.is_empty():
				break
		stats.steps += 1
		stats.off += int(not best.is_empty())
		for s in 2:
			stats.moves += int(used[s] & SelectModel.STAGE_DIRECTIONS != 0)
			stats.variants += int(used[s] & (Pad.G | Pad.PREV) != 0)
			stats.confirms += int(used[s] & Pad.BUTTONS != 0)
			stats.rolls += int(int(f.roll[s]) == 0 and int(g.roll[s]) != 0)
		stats.both += int(used[0] != 0 and used[1] != 0)
		stats.shared += int(want.has("pulse"))
		for s in 2:
			var was: Dictionary = f.fighters[s]
			var p: Dictionary = g.fighters[s]
			if p.has("slot_w") and int(was.model) == LOADED and int(p.model) == LOADED:
				var w := [int(p.slot_w)]
				if Roster.is_random(int(p.id)):
					w.append(Roster.RANDOM_WEAPON)                 # his own 7 comes back a frame or two after the load
				if int(was.w) in w:
					stats.settled += 1
					stats.unsettled += int(not int(p.w) in w or p.pick_w != p.w)
		if not best.is_empty() and shown < verbose:
			shown += 1
			print("frame %d, pads %s of %s: %s" % [int(g.frame), used, may, best])
	v.free()
	return stats


## The Legend mode's window, prompt and panel at the view's x, y (a capture with `windows`; None without one).
static func _windows(f: Dictionary, stats: Dictionary) -> void:
	if int(f.mode) != MODE_LEGEND:
		return
	var o := 1 - int(f.human)
	var at := Vector2(SelectView2D.MODE_X[o], SelectView2D.MODE_Y_LEGEND)
	var want := [at, at, SelectView2D.legend_panel_rect(o).position]
	for i in (f.get("windows", []) as Array).size():
		var w: Variant = f.windows[i]
		stats.windows += int(w != null and Vector2(w[0], w[1]) != want[i])


## The model in the frame's game mode: training's and the Legend mode's second pick (control byte 2's side), Standard's side
## without a pick from the side states.
static func _mode(m: SelectModel, f: Dictionary) -> void:
	var mode := int(f.mode)
	if mode == MODE_TRAINING and m.second < 0:
		m.training_mode(int(f.human))
	elif mode == MODE_LEGEND and m.second < 0:
		m.legend_mode(LegendTable.new(), int(f.human))
	elif mode != MODE_TRAINING and mode != MODE_LEGEND and m.second >= 0:
		m.normal_mode()
