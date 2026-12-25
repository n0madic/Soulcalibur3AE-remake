extends SceneTree
## Tests of remake/engine/skill_display.gd (DispSkEx, the names of a Legend bout's skills that acted), of the entrances' panel of
## skills (DispSkil: LegendResult.Skills.entrance) and of the effect clears of the phases 1, 5, 6 and 7 (docs/06 12.1).
##
##   godot --headless --path remake --script res://tests/test_skill_display.gd
##   SC3_SKILL_CAPTURE=<absolute path of work/captures/legend_skills1.json> godot ... (tools/legend_capture.py capture --skills)
##
## With the capture (a Legend run with every skill's chance at 1), the watchers and their displays step frame by frame: a frame
## whose watcher made a display gets the ability events its polls saw with that display's rows (one must fit), any other frame
## none, and every state the frame's polls saw must be the port's before or behind the frame's step; every event with a name that
## two frames' polls hold must have made a display.  A poll reads a watcher and its displays one after the other, so the two may
## stand a step apart, and the update can run while one is read, so each word is the port's before or behind the step; a poll whose
## walk down the task list broke off or met a display still being made is torn and counted apart (`TORN_MOST`).  The entrances' panels: place, title, fighter, timer and grades from the load's stats.
##
## Regression: neither display was in the port, and the standing effects (the Legend aura, the eye ribbons) ran on through the
## stage intro and the entrances, where the game clears them.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const STATS := [[20, 1, 1, 200], [5, 10, 10, 1]]
const EPS := 1e-4
const PLACE_SLACK := 0.001                # px and alpha: the game's single-precision places
const G_BATTLE := 3                       # the capture's globals (tools/legend_capture.py decode_g)
const G_PHASE := 4
const G_COUNTER := 1                      # the battle task's frames: a vsync without a tick leaves it
const G_TIME := 5
const LOAD_STATS := 3                     # a load's state: the sides' stats from here on, four each
const DISPLAYS_LEAST := 80                # displays of a side that the capture shows at least
const TORN_MOST := 0.002                  # the torn polls' share of the states at most
const SHOW := 4                           # differences printed

var failures := 0


func _initialize() -> void:
	_events()
	_timeline()
	_replaced()
	_sides()
	_draws()
	_phases()
	_entrances()
	_clears()
	_capture()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)


func _font() -> SysFont:
	return SysFont.shared()


func _bout(mode := Legend.MODE) -> Bout:
	var b := BoutHarness.new_bout()
	b.add({}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 2), 0.5)
	b.set_mode(mode)
	b.set_humans([true, false])
	b.set_incumbent(0)
	b.match_setup()
	if mode == Legend.MODE:
		b.legend([PackedByteArray(STATS[0]), PackedByteArray(STATS[1])])
	return b


func _event(b: Bout, f: int, bits: Array) -> void:
	WeaponEffects.clear_events(b.m, f)
	for bit: int in bits:
		WeaponEffects.event(b.m, f, bit)


## Every event's row and name, by the skill each belongs to; the other bits show nothing.
func _events() -> void:
	var b := _bout()
	var named := []
	for bit in 0x14:
		var w := SkillDisplay.Watcher.new()
		_event(b, P1, [bit])
		w.step(b.m, P1)
		if w.shown != null:
			named.append(bit)
	check(named == [2, 3, 6, 7, 0xb, 0xc, 0xd, 0xe, 0xf, 0x10], "the events with a name (%s)" % [named])


## One event: the name slides in over 20 frames, stands until the watcher's 80 are over and slides on inwards over 6.
func _timeline() -> void:
	var b := _bout()
	var w := SkillDisplay.Watcher.new()
	_event(b, P1, [6])
	w.step(b.m, P1)
	var d := w.shown
	check(w.timer == 80.0 and d.state == SkillDisplay.IN and d.timer == 19.0 and absf(d.x + 144.0) < EPS and absf(d.alpha - 0.05) < EPS,
			"frame 0: the display's first step, 19 frames out at x -144, alpha 0.05 (%s %s %s)" % [d.timer, d.x, d.alpha])
	_event(b, P1, [])
	var rest_at := -1
	var out_at := -1
	var gone_at := -1
	for k in range(1, 120):
		w.step(b.m, P1)
		if rest_at < 0 and d.state == SkillDisplay.STAND:
			rest_at = k
			check(d.x == 8.0, "at rest at x 8 (%s)" % d.x)
		if out_at < 0 and d.state == SkillDisplay.OUT:
			out_at = k
			check(w.shown == null and d.timer == 5.0 and absf(d.x - (8.0 + 160.0 / 6.0)) < EPS and absf(d.alpha - 5.0 / 6.0) < EPS,
					"it goes on inwards, fading (%s %s %s)" % [d.timer, d.x, d.alpha])
		if gone_at < 0 and w.displays.is_empty():
			gone_at = k
	check([rest_at, out_at, gone_at] == [20, 81, 87], "at rest from frame 20, out from 81, gone at 87 (%s)" % [[rest_at, out_at, gone_at]])


## A second event closes the first display and holds its own 80 frames; an event in the frame the hold ends too.
func _replaced() -> void:
	var b := _bout()
	var w := SkillDisplay.Watcher.new()
	_event(b, P1, [6])
	w.step(b.m, P1)
	var first := w.shown
	_event(b, P1, [])
	for _k in 9:
		w.step(b.m, P1)
	_event(b, P1, [3, 0xc])
	w.step(b.m, P1)
	check(first.state == SkillDisplay.OUT and w.shown != first and w.displays.size() == 2 and w.timer == 80.0,
			"a new event closes the display before it, which fades from its place at once")
	check(w.shown.names.map(func(n: Array) -> int: return n[0]) == [0x600000f, 0x6000011], "two skills of one frame in the rows' order")
	_event(b, P1, [3])
	w.step(b.m, P1)
	check(w.displays.size() == 3 and first.timer == 4.0, "an event every frame makes a display every frame, the first closed once (%s)" % first.timer)


## The human's fighter and the computer's have a watcher each, whatever their sides.
func _sides() -> void:
	var b := _bout()
	var s := SkillDisplay.new(b.vm)
	check(b.vm.gs32(MotionVM.G_HUMAN) == P1 and b.vm.gs32(MotionVM.G_COMPUTER) == P2, "the bout's human and computer")
	_event(b, P1, [])
	_event(b, P2, [0xd])
	s.step()
	check((s.watchers[0] as SkillDisplay.Watcher).displays.is_empty() and (s.watchers[1] as SkillDisplay.Watcher).shown.slot == 1,
			"the computer's skill on the right")
	check(absf((s.watchers[1] as SkillDisplay.Watcher).shown.x - 784.0) < EPS, "from x 784")
	b.m.w32(MotionVM.g(MotionVM.G_HUMAN), 0)
	b.m.w32(MotionVM.g(MotionVM.G_COMPUTER), 0)
	s.step()                                            # (none: no fighter to read)


## The names: the left ones begin at x, the right ones end there, 20 pixels apart, each over its bar, on the display's alpha.
func _draws() -> void:
	var b := _bout()
	var s := SkillDisplay.new(b.vm)
	check(s.draws(_font()).is_empty(), "nothing without an event")
	_event(b, P1, [6, 3])
	_event(b, P2, [0xe])
	s.step()
	_event(b, P1, [])
	_event(b, P2, [])
	for _k in 30:
		s.step()
	var bars := []
	var names := []                                     # each name's glyphs' bounds
	for d: Dictionary in s.draws(_font()):
		if not d.has("text"):
			bars.append(d)
		elif not d.text.quads.is_empty():
			names.append(_bounds(d.text.quads))
	check(names.size() == 3 and not bars.is_empty() and bars.size() % 3 == 0, "three names, a bar under each (%d %d)" % [names.size(), bars.size()])
	check(absf(names[0].position.x - 8.0) < 4.0 and absf(names[1].position.x - 8.0) < 4.0 and absf(names[2].end.x - 632.0) < 16.0
			and absf(names[1].position.y - names[0].position.y - 20.0) < 4.0, "their places (%s)" % [names])
	check(not BattleText.order(s.draws(_font()))[0].has("text"), "the bars lie under the texts")


## Phase 1's frame 1 makes the watchers in the Legend mode alone; the clears of the shared group end them.
func _phases() -> void:
	for mode in [Legend.MODE, GameFlow.MODE_STANDARD]:
		var b := _bout(mode)
		var r := b.round
		r.set_phase(1)
		r.step()
		check(r.skills == null, "none at phase 1's frame 0 (mode 0x%x)" % mode)
		r.step()
		check((r.skills != null) == (mode == Legend.MODE), "the Legend mode's from frame 1 on (mode 0x%x)" % mode)
	var c := _bout()
	c.round.skills = SkillDisplay.new(c.vm)
	c.round._clear_effects()
	check(c.round.skills == null, "a clear of the shared effects ends them")
	c.round.skills = SkillDisplay.new(c.vm)
	c.round.release()
	check(c.round.skills == null, "and the round's release")


## Phase 7: each entering fighter's own skills, at his side of the screen, until his entrance ends.
func _entrances() -> void:
	var s := LegendResult.Skills.entrance(PackedByteArray([1, 39, 1, 1]), 0)
	check(s.at == Vector2(32, 32) and s.gap == 30.0 and s.titled and s.t == 20.0, "the left panel at (32, 32), 30 a row")
	check(LegendResult.Skills.entrance(PackedByteArray([1, 39, 1, 1]), 1).at == Vector2(378, 32), "the right one at (378, 32)")
	var x0 := _least_x(s.draws(_font()))
	for _k in 20:
		s.step()
	var x1 := _least_x(s.draws(_font()))
	check(s.t == 0.0 and x0 < x1 and absf(x1 - x0 - 320.0) < 0.01, "the left one slides in from the left, 320 pixels (%s -> %s)" % [x0, x1])
	var none := LegendResult.Skills.entrance(PackedByteArray([1, 1, 1, 1]), 0)
	check(_least_x(none.draws(_font())) == INF, "no title without a skill")
	var b := _bout()
	var r := b.round
	for f in r.fighters:
		b.m.w32(f + RoundFlow.F_ENTER, 1)
	r.set_phase(7)
	var seen := []
	var last: Object = null
	for k in RoundFlow.ENTRANCES + 2:
		r.step()
		if r.entrance_skills != last:
			last = r.entrance_skills
			seen.append([k, r.entrance_skills.at.x if r.entrance_skills else -1.0, r.entrance_skills.own if r.entrance_skills else null])
		if r.phase() != 7:
			break
	check(seen.size() >= 3 and seen[0] == [0, 32.0, PackedByteArray(STATS[0])], "the human's panel with his entrance (%s)" % [seen])
	check(seen.any(func(e: Array) -> bool: return e[1] == 378.0 and e[2] == PackedByteArray(STATS[1])), "then the computer's (%s)" % [seen])
	check(r.entrance_skills == null, "none behind the entrances")


func _bounds(quads: Array) -> Rect2:
	var r: Rect2 = quads[0][0]
	for q in quads:
		r = r.merge(q[0])
	return r


func _least_x(draws: Array) -> float:
	var x := INF
	for d: Dictionary in draws:
		if d.has("text") and not d.text.quads.is_empty():
			x = minf(x, _bounds(d.text.quads).position.x)
	return x


## FUN_002101a8 on the shared groups and both sides: every frame of phase 6 and the frame 0 of the phases 1, 5 and 7, and in phase 1
## before the round set-up, whose fighters' resets start the standing effects again.
func _clears() -> void:
	for c in [[6, 3, 3], [7, 3, 1], [1, 3, 1]]:
		var b := _bout()
		var r := b.round
		var shared := []
		var log := []
		var at := [0]
		r.on_effects_clear = func(f: int) -> void:
			log.append(["clear", f])
			if f == 0:
				shared.append(at[0])
		r.on_standing = func(f: int) -> void: log.append(["standing", f])
		for f in r.fighters:
			b.m.w32(f + RoundFlow.F_ENTER, 1)
		r.set_phase(c[0])
		for k in c[1]:
			at[0] = k
			r.step()
			if k == 0 and c[0] == 1:
				check(log[0] == ["clear", 0] and log.back()[0] == "standing", "phase 1 clears, then the resets restart the standing effects (%s)" % [log])
			if k == 0 and c[0] == 7:
				var n := log.find(["clear", 0])
				check(log.slice(n, n + 3) == [["clear", 0], ["clear", P1], ["clear", P2]] and log.slice(n + 3).all(
						func(e: Array) -> bool: return e[1] == P1), "phase 7 clears after the set-up; then the one entering alone (%s)" % [log])
		check(shared.size() == c[2], "phase %d clears the shared group %d times in %d frames (%s)" % [c[0], c[2], c[1], shared])


# ---- the capture ---------------------------------------------------------------------------------------------------

func _capture() -> void:
	var path := OS.get_environment("SC3_SKILL_CAPTURE")
	if path == "":
		print("capture check skipped (SC3_SKILL_CAPTURE not set)")
		return
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	_capture_panels(frames)
	for side in 2:
		_capture_side(frames, side)


## Phase 7's panels: each frame's states are the port's before and behind the frame's step.
func _capture_panels(frames: Array) -> void:
	var stats := []
	var panel: LegendResult.Skills = null
	var bad := []
	var seen := 0
	var graded := 0
	var at := 0                                            # the phase's time of the last frame seen
	for i in frames.size():
		var f: Dictionary = frames[i]
		if not (f.get("load", []) as Array).is_empty():
			var l: Array = f.load.back()
			stats = [PackedByteArray(l.slice(LOAD_STATS, LOAD_STATS + 4)), PackedByteArray(l.slice(LOAD_STATS + 4, LOAD_STATS + 8))]
		if int(f.g[G_PHASE]) != 7 or not f.has("panel"):
			panel = null
			continue
		var last: Array = f.panel.back()
		var slot := int(last[4])                           # the capture's human is player 1
		var time := int(f.g[G_TIME])
		if panel == null or panel.at.x != float(last[0]):  # an entrance's first frame makes its panel and steps it
			panel = LegendResult.Skills.entrance(stats[slot], slot)
			at = time / RoundFlow.ENTRANCE * RoundFlow.ENTRANCE - 1
		var allowed := [panel.t]
		while at < time:
			panel.step()
			allowed.append(panel.t)
			at += 1
		for p: Array in f.panel:
			seen += 1
			graded += int((p[6] as Array).any(func(g: float) -> bool: return g != 0.0))
			if Vector2(p[0], p[1]) != panel.at or p[2] != panel.gap or (p[3] != 0.0) != panel.titled or not allowed.has(p[5]) \
					or PackedInt32Array(p[6]) != panel.grades:
				bad.append([f.frame, p, panel.at, allowed, panel.grades])
	for b in bad.slice(0, SHOW):
		print("panel: ", b)
	print("the entrances' panels: %d states (%d with grades), %d off" % [seen, graded, bad.size()])
	check(bad.is_empty() and graded > 0, "the entrances' panels equal the game's")


## The rows of `d`, a display.
static func _rows(d: SkillDisplay.Display) -> Array:
	var rows := []
	for e: Array in SkillDisplay.EVENTS.values():
		if d.names.any(func(n: Array) -> bool: return n[0] == e[1]):
			rows.append(e[0])
	rows.sort()
	return rows


## The bits of an ability event word with a name, and their rows.
static func _named(word: int) -> Array:
	return SkillDisplay.EVENTS.keys().filter(func(b: int) -> bool: return word & 1 << b != 0)


static func _rows_of(bits: Array) -> Array:
	var rows := bits.map(func(b: int) -> int: return SkillDisplay.EVENTS[b][0])
	rows.sort()
	return rows


## A watcher's displays in the capture's words.
static func _words(w: SkillDisplay.Watcher) -> Array:
	return w.displays.map(func(d: SkillDisplay.Display) -> Array:
		return [d.slot, d.state, d.timer, d.x, SkillDisplay.TOP, d.alpha, _rows(d)])


static func _same(game: Array, port: Array) -> bool:
	if game.size() != port.size():
		return false
	for k in game.size():
		var g: Array = game[k]
		var p: Array = port[k]
		if int(g[0]) != p[0] or int(g[2]) != p[1] or g[3] != p[2] or absf(g[4] - p[3]) > PLACE_SLACK or g[5] != p[4] \
				or absf(g[6] - p[5]) > PLACE_SLACK or (g[7] as Array).map(func(r: float) -> int: return int(r)) != p[6]:
			return false
	return true


## Whether each word of the game's displays is the port's before or behind the step (a poll read while the update ran).
static func _between(game: Array, before: Array, after: Array) -> bool:
	if game.size() != before.size() or game.size() != after.size():
		return false
	for k in game.size():
		var rows: Array = (game[k][7] as Array).map(func(r: float) -> int: return int(r))
		var words := [int(game[k][0]), int(game[k][2]), game[k][3], game[k][4], game[k][5], game[k][6]]
		for q in words.size():
			if absf(words[q] - before[k][q]) > PLACE_SLACK and absf(words[q] - after[k][q]) > PLACE_SLACK:
				return false
		if rows != before[k][6] and rows != after[k][6]:
			return false
	return true


func _capture_side(frames: Array, side: int) -> void:
	var b := _bout()
	var f := P1 if side == 0 else P2
	var w: SkillDisplay.Watcher = null
	var n := {"states": 0, "displays": 0, "events": 0, "missed": 0, "unexplained": 0, "off": 0, "torn": 0, "gaps": 0}
	var last_made := -1
	for i in frames.size():
		var fr: Dictionary = frames[i]
		if not fr.has("skills"):
			w = null
			continue
		var next: Dictionary = frames[i + 1] if i + 1 < frames.size() and int(frames[i + 1].frame) == int(fr.frame) + 1 else {}
		var states: Array = fr.skills.map(func(s: Array) -> Array: return _live(s[side], side))
		var ticks := int(fr.g[G_COUNTER]) - int(frames[i - 1].g[G_COUNTER]) if i > 0 else 0
		if w == null or ticks > 1:
			n.gaps += int(w != null)
			w = _watcher_from(states.back(), side)          # (the first state, or behind frames no poll saw)
			continue
		var before := [w.timer, _words(w)]
		var made := func(s: Array) -> bool:                # a display after its first step that the frame before did not end with
			var first := func(g: Array) -> bool: return g[2] == SkillDisplay.IN and g[3] == SkillDisplay.SLIDE_IN - 1.0
			if s[1].is_empty() or not first.call(s[1].back()):
				return false
			var held: bool = w.shown != null and w.shown.state == SkillDisplay.IN and w.shown.timer == SkillDisplay.SLIDE_IN - 1.0
			return not held or s[1].size() > 1 and s[1][-2][2] == SkillDisplay.OUT and s[1][-2][3] == SkillDisplay.SLIDE_OUT - 1.0 \
					and not _same(s[1], before[1])
		var fresh: Array = states.filter(made)
		if fresh.is_empty() and next.has("skills") and _same(states.back()[1], before[1]):   # no poll behind this frame's step
			fresh = [_live(next.skills[0][side], side)].filter(made)
		var bits := []
		if not fresh.is_empty():
			var rows: Array = (fresh.back()[1].back()[7] as Array).map(func(r: float) -> int: return int(r))
			var polls: Array = fr.events + (next.events.slice(0, 1) if next.has("events") else [])
			var fit := polls.map(func(e: Array) -> Array: return _named(int(e[side][0]))).filter(
					func(e: Array) -> bool: return _rows_of(e) == rows)
			n.unexplained += int(fit.is_empty())
			if fit.is_empty():
				fit = [SkillDisplay.EVENTS.keys().filter(func(e: int) -> bool: return rows.has(SkillDisplay.EVENTS[e][0]))]
			bits = fit[0]
			n.displays += 1
			last_made = i
		_event(b, f, bits)
		if ticks == 1:
			w.step(b.m, f)
		var after := [w.timer, _words(w)]
		if ticks == 1 and next.has("events"):              # an event at this frame's end that the next frame's start still holds
			var end := _named(int(fr.events.back()[side][0]))
			if not end.is_empty() and end == _named(int(next.events[0][side][0])):
				n.events += 1
				if last_made != i:
					n.missed += 1
		var bad := []
		for s: Array in states:
			n.states += 1
			var timed: bool = [before[0], after[0]].has(s[0][1])
			var going: Array = before[1].filter(func(d: Array) -> bool: return not (d[1] == SkillDisplay.OUT and d[2] == 0.0))
			if timed and (_same(s[1], before[1]) or _same(s[1], going) or _same(s[1], after[1]) or _between(s[1], going, after[1])):
				continue
			if (timed or s[0][1] == before[0] - 1.0) and (s[1].is_empty() or s[1].any(func(g: Array) -> bool: return g[2] == SkillDisplay.IN and g[3] == 0.0 and g[4] == 0.0)):
				n.torn += 1
			else:
				bad.append(s)
		if not bad.is_empty():
			n.off += 1
			if n.off <= SHOW:
				print("side %d frame %d time %d: game %s, port %s -> %s (events %s)" % [side, fr.frame, fr.g[G_TIME], bad, before, after,
						fr.events.map(func(e: Array) -> Array: return _named(int(e[side][0])))])
			w = _watcher_from(states.back(), side)
	print("side %d: %s" % [side, n])
	check(n.off == 0 and n.missed == 0 and n.unexplained == 0 and n.displays >= DISPLAYS_LEAST and n.torn <= n.states * TORN_MOST, "side %d: the watcher and its displays equal the game's" % side)


## A state's watcher and its displays, without the ones its walk read while they were being removed: over (the game's task manager
## unlinks a killed task at the frame's end) or the other side's (a list that changed under the walk).
static func _live(s: Array, side: int) -> Array:
	return [s[0], (s[1] as Array).filter(func(g: Array) -> bool:
			return int(g[0]) == side and not (g[2] == SkillDisplay.OUT and g[3] < 0.0))]


## The port's watcher in the state `s` of the capture.
func _watcher_from(s: Array, side: int) -> SkillDisplay.Watcher:
	var w := SkillDisplay.Watcher.new()
	w.timer = s[0][1]
	for g: Array in s[1]:
		var d := SkillDisplay.Display.new()
		d.slot = int(g[0])
		d.state = int(g[2])
		d.timer = g[3]
		d.x = g[4]
		d.alpha = g[6]
		for e: Array in SkillDisplay.EVENTS.values():
			if (g[7] as Array).has(float(e[0])):
				d.names.append(e.slice(1))
		w.displays.append(d)
		if d.state != SkillDisplay.OUT:
			w.shown = d
	return w
