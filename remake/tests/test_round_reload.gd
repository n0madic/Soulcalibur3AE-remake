extends SceneTree
## Phase 0xa's reload of a random fighter behind the curtain (RoundFlow.reload, docs/05 3.3 "Phase 0xa"; the picks
## Roster.load_picks and BoutSetup.draw_picks, docs/04 2.2.1 "Olcadan's reload"), from the game's code, and the viewer's new model
## (BoutViewer._reload_side).
##
##   godot --headless --path remake --script res://tests/test_round_reload.gd
##   SC3_RELOAD_CAPTURE=<absolute path of work/captures/reload_standard1.json>   the phase frame by frame against the game
##
## Regression: Olcadan kept one fighter's moves and weapon for a whole match, drawn at the select; the game draws another at every
## battle load and before every round, and closes the curtain over the change.

const ASSETS := "res://assets/"
const P1 := MotionVM.P1
const P2 := MotionVM.P2
const OLCADAN := ASSETS + "fighter_0164.glb"
const GLOW_STAGE := ASSETS + "stage_0428.glb"        # a soft glow with an AREF: the fighters' surfaces are marked (StageGlow.marks)
const WORD := 2                                      # the places of `_state`'s curtain word and curtain
const CURTAIN := 4
const FILE_IN := [8, 13]                             # ... and each side's command file in: the disc's time, a frame early in one reload
const CURTAIN_END := 31                              # phase 1's frames until the curtain is gone (the capture's 30, and one more)
const ACTION_TICKS := 600                            # the next round's fight, for its brain's actions
const FIGHT_TICKS := 1500                            # at most to a fight: the load, the stage intro, the entrances and the round's

var failures := 0
var calls := []


func _initialize() -> void:
	_picks()
	_no_host()
	_timeline()
	_covered()
	if FileAccess.file_exists(Ai.CMD_PATH % (5 * Ai.SLOTS_PER_ID)):
		_command_files()
	else:
		print("the command files skipped (run make import)")
	var cap := OS.get_environment("SC3_RELOAD_CAPTURE")
	if cap != "":
		_capture(cap)
	if FileAccess.file_exists(OLCADAN) and FileAccess.file_exists(GLOW_STAGE):
		_draw_picks()
		await _viewer()
		await _computers()
		await _shadows()
	else:
		print("the viewer's reload skipped (run make import)")
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Floats that make pick_random take the fighters `ids` in turn, whatever their counters (a new one's is 0).
static func scripted(ids: Array) -> Callable:
	var seq := []
	for id in ids:
		seq.append_array([(float(id) + 0.5) / 49.0, 0.99])
	var n := [0]
	return func() -> float:
		n[0] += 1
		return seq[(n[0] - 1) % seq.size()]


static func set_of(counters: PackedByteArray) -> Array:
	var out := []
	for i in counters.size():
		if counters[i]:
			out.append([i, counters[i]])
	return out


func _picks() -> void:
	var c := Roster.no_picks()
	check(c.size() == 2 and c[0].size() == Roster.PICK_IDS and set_of(c[0]).is_empty() and set_of(c[1]).is_empty(), "no picks at first")
	var ids := [Roster.RANDOM_ID, Roster.RANDOM_ID]
	check(Array(Roster.load_picks(ids, c, scripted([1, 2, 3, 4]))) == [3, 4], "two picks a side, P1 before P2, the later ones play")
	check(set_of(c[0]) == [[1, 9], [3, 10]] and set_of(c[1]) == [[2, 9], [4, 10]], "both picks count as recent (%s %s)" % [set_of(c[0]), set_of(c[1])])
	check(Array(Roster.load_picks([5, 1], c, scripted([6]))) == [-1, -1] and set_of(c[0]) == [[1, 9], [3, 10]], "other fighters draw nothing")
	var only := func(id: int) -> bool: return id in [6, 7]
	check(Array(Roster.load_picks([Roster.RANDOM_ID, 1], Roster.no_picks(), scripted([1, 6, 2, 7]), only)) == [7, -1], "a pick without files is drawn again")


func _bout(id1: int, id2: int) -> Bout:
	var b := BoutHarness.new_bout()
	b.add({"fighter_id": id1, "resource_id": 1}, Vector3(-1, 0, 0), 0.25, null, null)
	b.add({"fighter_id": id2, "resource_id": 2}, Vector3(1, 0, 0), 0.75, null, null)
	b.m.w32(P1 + RoundFlow.F_AI_SET, 1)
	b.m.w32(P2 + RoundFlow.F_AI_SET, 1)
	return b


## A bout whose host takes the new files, at phase 0xa's time -1.
func _reloading(id1: int, id2: int) -> Bout:
	var b := _bout(id1, id2)
	calls = []
	b.round.on_reload = func(sides: Array) -> void: calls.append(["files", sides.duplicate(), b.vm.gs32(RoundFlow.G_PHASE_TIME)])
	b.round.on_side_sounds = func(f: int) -> void: calls.append(["sounds", f])
	b.round.on_shadows = func() -> void: calls.append(["shadows"])
	b.round.world_start()
	b.round.set_phase(RoundFlow.NEXT_ROUND)
	return b


static func _time(b: Bout) -> int:
	return b.vm.gs32(RoundFlow.G_PHASE_TIME)


func _no_host() -> void:
	var b := _bout(Roster.RANDOM_ID, 1)
	b.round.set_phase(RoundFlow.NEXT_ROUND)
	b.round.step()
	check(b.round.phase() == 1 and _time(b) == 0 and b.round.own_curtain == null, "without a host's files: phase 1's frame 0 at once")
	b = _reloading(5, 1)
	b.round.step()
	check(b.round.phase() == 1 and _time(b) == 0 and calls == [["sounds", P1], ["sounds", P2]] and b.round.own_curtain == null,
			"no random fighter: the same, phase 1's frame 0 stopping both sides' sounds (%s)" % [calls])


func _timeline() -> void:
	var b := _reloading(1, Roster.RANDOM_ID)
	var m := b.m
	var r := b.round
	m.w16(P1 + RoundFlow.WINS, 1)
	m.w32(P1 + RoundFlow.RESULT, 5)
	r.step()
	var c := r.own_curtain
	check(r.phase() == RoundFlow.NEXT_ROUND and _time(b) == 0 and c != null and c.word == 0 and c.copy_armed and c.state() == Curtain.State.CLOSING
			and c.frames == 0 and r.world_runs(), "frame 0: the curtain starts, NOW LOADING armed, the world runs on")
	check(c.take_lines() == [Curtain.LINE], "with its sound")
	for k in Curtain.CLOSE_STEPS - 1:
		r.step()
	check(_time(b) == Curtain.CLOSE_STEPS - 1 and c.state() == Curtain.State.CLOSING and r.world_runs() and calls.is_empty(), "it closes")
	r.step()
	check(_time(b) == RoundFlow.RELOAD_CLOSED and not r.world_runs() and c.word == Curtain.CLOSED_WORD, "closed: the time 9998, the world stopped")
	check(calls == [["shadows"], ["sounds", P1], ["sounds", P2]] and m.s16(MotionVM.ch(P1, 0) + 2) == -1 and m.s16(MotionVM.ch(P2, 0) + 2) == -1
			and m.s32(P1 + RoundFlow.RESULT) == 5, "both sides' sounds stopped, both fighters' motions ended, the results still set")
	calls.clear()
	r.step()
	check(calls == [["files", [false, true], RoundFlow.RELOAD_AT]], "the next frame asks for the random side's files (%s)" % [calls])
	check(m.s32(P2 + RoundFlow.F_WEAPON_IN) == 1 and m.s32(P2 + RoundFlow.F_FILES_IN) == 7 and m.s32(P2 + RoundFlow.F_READY) == 0
			and m.s32(P2 + RoundFlow.F_AI_SET) == 0, "its words wait")
	check(m.s32(P1 + RoundFlow.F_WEAPON_IN) == 5 and m.s32(P1 + RoundFlow.F_FILES_IN) == 5 and m.s32(P1 + RoundFlow.F_AI_SET) == 1, "the other's stay")
	check(m.s32(P1 + RoundFlow.RESULT) == 0 and m.s32(P2 + RoundFlow.RESULT) == 0 and m.s16(P1 + RoundFlow.WINS) == 1, "the results cleared, the wins kept")
	var n := 0
	while r.phase() == RoundFlow.NEXT_ROUND and n < 100:
		r.step()
		n += 1
	check(n == RoundFlow.RELOAD_IN - RoundFlow.RELOAD_AT + 1 and r.phase() == 1 and _time(b) == 0, "phase 1's frame 0 the frame after the files (%d)" % n)
	check(c.word == 1 and c.state() == Curtain.State.CLOSED and r.world_runs() and r.xfade.tasks.is_empty(), "the curtain told to open, no cross-fade under it")
	check(calls.slice(1) == [["shadows"], ["sounds", P1], ["sounds", P2]], "the files asked for once, the shadows built again on them (%s)" % [calls])
	for k in CURTAIN_END:
		r.step()
	check(not c.alive and c.word == Curtain.OPEN_WORD, "the curtain gone in phase 1")
	r.set_phase(RoundFlow.NEXT_ROUND)
	r.on_reload = Callable()
	r.step()
	check(r.phase() == 1 and c.word == Curtain.CLOSED_WORD, "nothing to load: the word -1")
	b.dispose()
	check(not r.on_reload.is_valid() and not r.on_side_sounds.is_valid() and not r.on_shadows.is_valid(), "the bout's end cuts the links")


## The computer's side after a reload: its brain set up again on the command file of the new resource fighter at phase 1's frame 0
## (FUN_001aa7c8), the other side's left alone.
func _command_files() -> void:
	var b := _reloading(1, Roster.RANDOM_ID)
	b.set_humans([true, false])
	b.enable_ai([true, false])
	var at := [Ai.CMD_AT, Ai.CMD_AT + Ai.CMD_SIDE]
	var file := func(res: int) -> PackedByteArray: return FileAccess.get_file_as_bytes(Ai.CMD_PATH % (res * Ai.SLOTS_PER_ID))
	check(b.m.region(at[1]) == file.call(2) and file.call(2) != file.call(5), "the first round's command file")
	b.round.on_reload = func(_sides: Array) -> void: b.m.w16(P2 + MotionVM.F_RES_ID, 5)
	b.ai.brains.unknown.clear()
	b.m.w32(P1 + AiBrain.F_READY, 7)                      # (kept, as its brain is not set up again)
	while b.round.phase() == RoundFlow.NEXT_ROUND:
		check(b.m.region(at[1]) == file.call(2), "no command file before phase 1")
		b.round.step()
		if b.m.s32(P2 + RoundFlow.F_AI_SET) == 0:
			check(b.m.s32(P2 + AiBrain.F_READY) == 0, "the brain waits")
	var br := AiBrain.brain(1)
	check(b.m.region(at[1]) == file.call(5) and b.m.s32(P2 + RoundFlow.F_AI_SET) == 1, "phase 1 asks for the new fighter's command file")
	for k in Ai.FILE_FRAMES:
		check(_time(b) == k and b.m.s32(P2 + AiBrain.F_READY) == 0 and b.m.s32(br + AiBrain.B_SECT0_ON) == 0, "frame %d: not in yet" % k)
		b.round.step()
	check(b.m.s32(P2 + AiBrain.F_READY) == 1 and b.m.s32(br + AiBrain.B_SECT0_ON) == 1 and b.ai.coming == [0, 0], "in at frame 6: its brain is set up")
	check(b.m.region(at[0]) == file.call(1) and b.m.s32(P1 + AiBrain.F_READY) == 7, "the other side's brain stays")
	check(b.m.s32(P2 + AiBrain.F_TYPE) == Ai.TYPE_AI and b.ai.unknown.is_empty(), "still the computer's (%s)" % [b.ai.unknown])
	b.dispose()


## A colour over the whole picture (DAT_0041a74c 1) stands for the curtain and fades at the end.
func _covered() -> void:
	var b := _reloading(Roster.RANDOM_ID, Roster.RANDOM_ID)
	var r := b.round
	var s := ScreenFade.new()
	s.curtain = Curtain.new(b.vm.rng)
	s.level = 1.0
	s.step()                                             # shown
	r.screen = s
	r.step()
	check(_time(b) == RoundFlow.RELOAD_CLOSED and not s.curtain.alive, "a covered picture: closed at frame 0, no curtain")
	r.step()
	check(calls.back() == ["files", [true, true], RoundFlow.RELOAD_AT], "both sides' files")
	calls.clear()
	for k in RoundFlow.RELOAD_IN - RoundFlow.RELOAD_AT + 1:
		r.step()
	check(r.phase() == 1 and s.curtain.word == 0, "phase 1, the curtain's word untouched")
	check(calls == [["shadows"], ["shadows"], ["sounds", P1], ["sounds", P2]], "the shadows built again with each side's files (%s)" % [calls])
	s.step()
	check(s.level < 1.0, "the colour fades (%f)" % s.level)
	r.screen = null


## What the capture holds of a frame, of the port's bout `b`: the phase, its time, the curtain's word, the world, the curtain, then
## per side the weapon's and the pack's file in, the AI's two words (its file asked for / in) and from the files' request on the
## result.
func _state(b: Bout) -> Array:
	var c := b.round.own_curtain
	var reload := b.round.phase() == RoundFlow.NEXT_ROUND
	var out := [b.round.phase(), _time(b), c.word if c else null, b.round.world_runs(), [c.frames, int(c.opening), c.stage] if c and c.alive else null]
	for f in b.round.fighters:
		out.append_array([b.m.s32(f + RoundFlow.F_WEAPON_IN) == RoundFlow.FILES_IN, b.m.s32(f + RoundFlow.F_FILES_IN) == RoundFlow.FILES_IN,
				b.m.s32(f + RoundFlow.F_AI_SET) if reload or b.ai else null, b.m.s32(f + AiBrain.F_READY) if reload or b.ai else null,
				b.m.s32(f + RoundFlow.RESULT) if reload and _time(b) >= RoundFlow.RELOAD_AT else null])
	return out


## The same of the captured frame `g`; `with_ai`: the port's bout has its brains.
static func _game_state(g: Dictionary, with_ai: bool) -> Array:
	var reload := int(g.phase) == RoundFlow.NEXT_ROUND
	var out := [int(g.phase), int(g.time), int(g.word), int(g.world) != 0,
			(g.curtain as Array).map(func(x: float) -> int: return int(x)) if g.curtain != null else null]
	for h in g.fighters:
		out.append_array([int(h.weapon) == RoundFlow.FILES_IN, int(h.pack) == RoundFlow.FILES_IN, int(h.ai_set) if reload or with_ai else null,
				int(h.ai_ready) if reload or with_ai else null, int(h.result) if reload and int(g.time) >= RoundFlow.RELOAD_AT else null])
	return out


## Every phase 0xa of the capture to the end of its curtain, a frame of the port's bout for each of the game's (`_state`), and what
## its two picks leave in the counters.  A poll that ran into the next frame holds words of both frames: each word then is the
## frame's or the next one's, on the frame counter that puts the fewest of them there; one reload at least has none.
func _capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap.frames
	var segments := 0
	var exact := 0
	var picks := 0
	for i in range(1, frames.size()):
		var f0: Dictionary = frames[i]
		if int(f0.phase) != RoundFlow.NEXT_ROUND or int(f0.time) != 0:
			continue
		segments += 1
		var ids: Array = f0.fighters.map(func(f: Dictionary) -> int: return int(f.id))
		var b := _reloading(ids[0], ids[1])
		if FileAccess.file_exists(Ai.CMD_PATH % (5 * Ai.SLOTS_PER_ID)):
			b.set_humans(f0.fighters.map(func(f: Dictionary) -> bool: return int(f.kind) == 0))
			b.enable_ai([true, false])
		var port := [_state(b)]                              # before the phase's frame 0, then after each frame
		for k in 2 * CURTAIN_END + RoundFlow.RELOAD_IN - RoundFlow.RELOAD_CLOSED + 8:
			b.round.step()
			port.append(_state(b))
		var polls := []
		for j in range(i, frames.size()):
			var g: Dictionary = frames[j]
			if int(g.phase) != RoundFlow.NEXT_ROUND and not (int(g.phase) == 1 and int(g.time) < CURTAIN_END):
				break
			polls.append([int(g.frame) - int(f0.frame), _game_state(g, b.ai != null)])
			if int(g.time) == RoundFlow.RELOAD_AT and int(g.phase) == RoundFlow.NEXT_ROUND:
				picks += int(_same_picks(frames[j - 1], g, ids))
		var best := [polls.size() + 1, []]
		for shift in 2:                                       # the first poll itself may be one of the next frame's
			var torn := 0
			var off := []
			for p in polls:
				var a: Array = port[p[0] + 1 - shift]
				var z: Array = port[p[0] + 2 - shift]
				if p[1] == a:
					continue
				torn += int(range(a.size()).any(func(w: int) -> bool: return p[1][w] != a[w] and not FILE_IN.has(w)))
				var made: bool = p[1][CURTAIN] == null and port[maxi(p[0] - shift, 0)][CURTAIN] == null   # read before its frame made it
				var gone: bool = a[CURTAIN] != null and z[CURTAIN] == null                                # ... or as its last one ends it
				for w in a.size():
					if p[1][w] != a[w] and p[1][w] != z[w] and not (w == WORD and a[w] == null) and not (w == CURTAIN and (made or gone)):
						off.append([p[0], w, p[1], a, z])
			if off.size() < best[1].size() or torn < best[0] and off.size() == best[1].size() or shift == 0:
				best = [torn, off]
		exact += int(best[0] == 0)
		check(best[1].is_empty() and polls.size() > 2 * CURTAIN_END, "the reload at frame %d equals the game's (%d polls, %d torn, %d off: %s)" % [
				int(f0.frame), polls.size(), best[0], best[1].size(), best[1].slice(0, 3)])
		print("the reload at frame %d: %d polls, %d torn" % [int(f0.frame), polls.size(), best[0]])
	check(segments > 0 and exact > 0, "a reload without a torn poll (%d of %d)" % [exact, segments])
	check(picks == segments, "the picks' counters of %d reloads equal (%d)" % [segments, picks])


## The counters of frame `b` are what two picks make of frame `a`'s, the second one the fighter the side then plays.
func _same_picks(a: Dictionary, b: Dictionary, ids: Array) -> bool:
	var counters := Roster.no_picks()
	var order := []
	for s in 2:
		for e in a.counters[s]:
			counters[s][int(e[0])] = int(e[1])
		var new: Array = (b.counters[s] as Array).filter(func(e: Array) -> bool: return int(e[1]) >= 9)
		new.sort_custom(func(x: Array, y: Array) -> bool: return x[1] < y[1])   # 9 the first pick, 10 the last
		order.append(new.map(func(e: Array) -> int: return int(e[0])))
	var seq := []
	for k in Roster.PICKS_PER_LOAD:
		for s in 2:
			if Roster.is_random(ids[s]):
				seq.append(order[s][k])
	var got := Roster.load_picks(ids, counters, scripted(seq))
	for s in 2:
		var want: Array = (b.counters[s] as Array).map(func(e: Array) -> Array: return [int(e[0]), int(e[1])])
		if set_of(counters[s]) != want or got[s] != (int(b.fighters[s].res) if Roster.is_random(ids[s]) else -1):
			check(false, "the picks at frame %d: side %d %s, the game's %s" % [int(b.frame), s, set_of(counters[s]), want])
			return false
	return true


## The battle load's pick (BoutSetup.draw_picks): his pack and weapon 7 on the side he stands on, the other side's kept.
func _draw_picks() -> void:
	var b := BoutSetup.files("s", ASSETS + "fighter_0008.glb", "m1", "w1", OLCADAN, "", "")
	var c := Roster.no_picks()
	check(b.ids() == [1, Roster.RANDOM_ID], "the sides' ids by their files (%s)" % [b.ids()])
	check(b.draw_picks(c, scripted([3, 2])) and b.motions == "m1" and b.weapon == "w1", "Mitsurugi's side keeps its files")
	check([b.p2_motions, b.p2_weapon] == WeaponAttach.pick_files(2), "Olcadan's gets the pick's (%s %s)" % [b.p2_motions, b.p2_weapon])
	check(set_of(c[0]).is_empty() and set_of(c[1]) == [[2, 10], [3, 9]], "on side 2's counters")
	b.demo = Roster.RANDOM_ID
	check(b.draw_picks(c, scripted([4, 5])) and [b.p2_motions, b.p2_weapon] == WeaponAttach.pick_files(2), "a demonstration draws none")


## Two Olcadans in the viewer through a round's end: both get a new model in the old one's place on the same fighter objects, with
## another pick's pack, weapon 7, clips, hit shapes, springs, lights and glow marks, and the next round runs on them.
func _viewer() -> void:
	var s := BoutSetup.files(GLOW_STAGE, OLCADAN, "", "", OLCADAN, "", "")
	s.draw_picks(Roster.no_picks(), scripted([1, 2, 0xb, 5]))
	BoutViewer.next_bout = s
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	await process_frame                                  # its _ready (the test starts before the tree does)
	w.set_process(false)                    # again: _ready turns it on
	for k in 5:
		w._process(BoutViewer.FRAME)
	var m := w.bout.m
	var old := w.rigs.duplicate()
	var nodes := [w.rigs[0].node, w.rigs[1].node]
	var fms := [w.rigs[0].fm, w.rigs[1].fm]
	var faces := [fms[0].task_2nd.face, fms[1].task_2nd.face]
	check(m.s16(P1 + MotionVM.F_RES_ID) == 0xb and m.s16(P2 + MotionVM.F_RES_ID) == 5, "the load's picks")
	var marks := w.stage_glow.marks.size() if w.stage_glow else 0
	m.w16(P2 + RoundFlow.WINS, 1)
	w.bout.round.set_phase(RoundFlow.NEXT_ROUND)
	var n := 0
	while w.bout.round.phase() == RoundFlow.NEXT_ROUND and n < 200:
		w._process(BoutViewer.FRAME)
		n += 1
	check(w.bout.round.phase() == 1 and n == Curtain.CLOSE_STEPS + 1 + RoundFlow.RELOAD_IN - RoundFlow.RELOAD_CLOSED + 1, "the reload's frames (%d)" % n)
	check(w.curtain_view != null and w.curtain_view.curtain == w.bout.round.own_curtain and w.curtain_view.curtain.alive, "the curtain is drawn")
	for k in 2:
		var r: FighterRig = w.rigs[k]
		var res := m.s16(r.fm.f + MotionVM.F_RES_ID)
		check(r != old[k] and not is_instance_valid(nodes[k]) and r.node.is_inside_tree() and r.fm == fms[k] and r.side == k, "side %d: a new model on the same fighter" % k)
		check(res != [0xb, 5][k] and Roster.RANDOM_POOL.has(res) and w.pick_counters[k][res] == Roster.PICK_RECENT, "side %d: another pick (0x%x)" % [k, res])
		check(int(r.kh11.resource_id) == res and int(r.kh11.fighter_id) == Roster.RANDOM_ID and r.fm.libs[0] == r.lib
				and m.s16(r.fm.f + WeaponTable.F_LAYER_ID) == res, "side %d: his pack" % k)
		check(m.s16(r.fm.f + 0x235a) == 7 and m.s16(r.fm.f + 0x235c) == 7, "side %d: weapon 7 in both words" % k)
		check(r.pose_eval.libs[2] == w.rigs[1 - k].lib, "side %d: the other's new clips for a throw" % k)
		check(r.fm.task_2nd.face == faces[k] and (r.face_pose != null) == (old[k].face_pose != null), "side %d: the same face controller" % k)
		check((r.light != null) == (old[k].light != null) and (r.swing != null) and r.defer_helpers, "side %d: lit, with springs" % k)
	check(w.rig == w.rigs[w.side] and w.player.get_parent() == w.rig.node, "the command line's fighter follows")
	check(m.s16(P2 + RoundFlow.WINS) == 1, "the round wins stay")
	if w.stage_glow:
		var owners := [w.rigs[0].env, w.rigs[1].env, w.rigs[0].light, w.rigs[1].light, w.stage_tex, null]
		check(marks > 0 and w.stage_glow.marks.all(func(e: Dictionary) -> bool: return owners.has(e.get("owner"))), "no glow mark of the old models")
	for k in RoundFlow.INTRO + 60:
		w._process(BoutViewer.FRAME)
	for k in 2:
		var res := m.s16(w.rigs[k].fm.f + MotionVM.F_RES_ID)
		check(w.shadow_built[k][1] == res and w.shadows.res_ids[k] == res, "side %d: the shadow volumes of the pick (%s)" % [k, w.shadow_built[k]])
	check(w.bout.round.phase() == 2 and not w.bout.round.own_curtain.alive, "the next round's fight")
	check(w.bout.vm.unknown.is_empty(), "no unknown words in the new packs (%s)" % [w.bout.vm.unknown])
	check(await BoutHarness.drain_sounds(self, w), "the sounds let go")
	w.queue_free()
	BoutViewer.next_bout = null
	await process_frame


## A Standard bout of two Olcadans, the second one the computer's, through a reload: its side stays the computer's, on the command
## file of its new pick, and starts actions in the next round.
func _computers() -> void:
	var s := BoutSetup.files(ASSETS + "stage_0102.glb", OLCADAN, "", "", OLCADAN, "", "")
	s.flow = LegendFlow.SCENE                            # (no flow runs in the test)
	s.mode = GameFlow.MODE_STANDARD
	s.humans = [true, false]
	s.run = {"battle": 1}                                # (its level comes from the battle)
	s.draw_picks(Roster.no_picks(), scripted([1, 2, 0xb, 5]))
	BoutViewer.next_bout = s
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	await process_frame
	var b := w.bout
	var fight := func() -> void:                         # to the round's fight
		var n := 0
		while (b.round.phase() != 2 or _time(b) < 1) and n < FIGHT_TICKS:
			w._process(BoutViewer.FRAME)
			n += 1
	fight.call()
	var file := func(k: int) -> PackedByteArray:
		return FileAccess.get_file_as_bytes(Ai.CMD_PATH % (b.m.s16(b.round.fighters[k] + MotionVM.F_RES_ID) * Ai.SLOTS_PER_ID))
	var first := [file.call(0), file.call(1)]
	check(b.round.phase() == 2 and b.ai != null and b.ai.loaded == [true, true] and b.ai_side(1), "the computer's side fights")
	b.round.set_phase(RoundFlow.NEXT_ROUND)
	fight.call()
	var actions := {}
	for t in ACTION_TICKS:
		w._process(BoutViewer.FRAME)
		actions[b.m.s32(AiBrain.brain(1) + AiThink.B_ACTION)] = true
	for k in 2:
		var f: int = b.round.fighters[k]
		check(b.m.region(Ai.CMD_AT + k * Ai.CMD_SIDE) == file.call(k) and file.call(k) != first[k], "side %d: its new pick's command file" % k)
		check(b.m.s32(f + AiBrain.F_READY) == 1, "side %d: its brain is ready" % k)
	check(b.m.s32(P2 + AiBrain.F_TYPE) == Ai.TYPE_AI and actions.size() >= 3, "still the computer's, its brain starts actions (%s)" % [actions.keys()])
	check(b.ai.unknown.is_empty(), "no AI gap (%s)" % [b.ai.unknown])
	check(await BoutHarness.drain_sounds(self, w), "the sounds let go")
	w.queue_free()
	BoutViewer.next_bout = null
	await process_frame


## The shadow volumes through a reload of side 2 alone (ShadowRS's restart, RoundFlow.on_shadows): the side that keeps its fighter
## gets new ones too; a phase of a round without a reload builds nothing.
func _shadows() -> void:
	var one := SelectModel.new().bout_files(1, 0)
	var s := BoutSetup.files(ASSETS + "stage_0102.glb", one.fighter, one.motions, one.weapon, OLCADAN, "", "")
	s.draw_picks(Roster.no_picks(), scripted([2, 0xb]))
	BoutViewer.next_bout = s
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	await process_frame
	for k in 5:
		w._process(BoutViewer.FRAME)
	var r := w.bout.round
	var objs: Array = w.shadows.objs.duplicate()
	check(not objs[0].is_empty() and not objs[1].is_empty() and r.phase() != RoundFlow.NEXT_ROUND, "both sides' volumes")
	r.set_phase(1)
	for k in RoundFlow.INTRO:
		w._process(BoutViewer.FRAME)
	check(is_same(objs[0], w.shadows.objs[0]) and is_same(objs[1], w.shadows.objs[1]), "a new round without a reload keeps them")
	var seen := []
	r.set_phase(RoundFlow.NEXT_ROUND)
	while r.phase() == RoundFlow.NEXT_ROUND and seen.size() < 200:
		w._process(BoutViewer.FRAME)
		var fresh := [not is_same(objs[0], w.shadows.objs[0]), not is_same(objs[1], w.shadows.objs[1])]
		objs = w.shadows.objs.duplicate()
		seen.append(fresh)
	var at := range(seen.size()).filter(func(k: int) -> bool: return seen[k][0])
	check(at.size() == 2 and at.all(func(k: int) -> bool: return seen[k][1]), "the reload: both sides' anew, twice (%s)" % [at])
	check(w.shadow_built[0][0] == 1 and w.shadow_built[1][1] == w.bout.m.s16(P2 + MotionVM.F_RES_ID), "on the fighters that stand there (%s)" % [w.shadow_built])
	check(await BoutHarness.drain_sounds(self, w), "the sounds let go")
	w.queue_free()
	BoutViewer.next_bout = null
	await process_frame
