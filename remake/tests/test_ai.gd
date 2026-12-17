extends SceneTree
## Tests of remake/engine/ai.gd (Ai: the computer players wired into a bout, docs/07-fighter-state-and-move-system.md 1.6 / 3.3):
## the dispatcher FUN_00237a48 (the side object's last type, the opponent's pad copy of type 4, the paths not ported), the feet
## task's gate FUN_001ddc58, and, with the viewer assets (make import: fighter_0008 / motions_0608, assets/ai/cmd_0008.bin), a
## bout of two computer players and one of a player against the computer.  With SC3_AI_CAPTURE=<absolute paths of
## tools/motion_capture.py --ai captures, comma-separated> the dispatcher's own words (the side object's last type and the word
## two slots on) of every captured frame come out as the game's (the AI step and the dummies it calls: test_ai_vm).
##
##   godot --headless --path remake --script res://tests/test_ai.gd

const ASSETS := "res://assets/"
const SENTINEL := -5                      # a last-type word no dispatcher run leaves

var failures := 0
var holder: Node3D
var harness: BoutHarness


func _initialize() -> void:
	_dispatch_test()
	_feet_gate_test()
	_fight_hooks_test()
	_standard_levels_test()
	_legend_levels_test()
	_director_levels_test()
	_training_modes_test()
	_stand_dummy_test()
	_guard_dummy_test()
	_buffers_test()
	_image_tables_test()
	for p in OS.get_environment("SC3_AI_CAPTURE").split(",", false):
		_capture(p)
	for p in ["fighter_0008.glb", "motions_0608.glb", "ai/cmd_0008.bin"]:
		if not FileAccess.file_exists(ASSETS + p) and not ResourceLoader.exists(ASSETS + p):
			print("AI bout test skipped (no %s; run make import)" % p)
			print("FAILED (%d)" % failures if failures else "OK")
			quit(1 if failures else 0)
			return
	holder = Node3D.new()
	root.add_child(holder)
	harness = BoutHarness.new(holder)
	process_frame.connect(_run, CONNECT_ONE_SHOT)       # the rigs' transforms need the scene tree running


func _run() -> void:
	_cpu_bout_test()
	_human_bout_test()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A bare bout of two fighters and its Ai started: without command files (fighter id 0: no cmd_0000.bin) unless `files` gives them.
func _bare(humans := [false, false], files := {}) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.enable_ai(humans, files)
	return b


## The smallest command file the set-up takes: a container of six empty chunks (section 1 with no commands).
func _tiny_file() -> PackedByteArray:
	var n := 6
	var head := 4 + 4 * (n + 1)
	var out := PackedByteArray()
	out.resize(head + 4 * n)
	out.encode_u32(0, n)
	for i in n + 1:
		out.encode_u32(4 + 4 * i, head + 4 * i)
	return out


func _last(b: Bout, side: int) -> int:
	return b.m.s32(AiBrain.side_object(side) + Ai.LAST_TYPE + side * 4)


## The dispatcher's first step (Ai.note_type) on each captured fight-phase frame (phase 2 before and after the tick), from the
## frame before's side object, for every fighter that took input (flag 0x1e) with neither held; a human side as the port keeps
## it (type 2).  Outside the fight the feet task's other conditions (sc3_fighter_ready, the world task's count) are not
## captured: _feet_gate_test checks that gate from the code.
func _capture(path: String) -> void:
	var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var name := path.get_file()
	if not cap is Dictionary or not (cap as Dictionary).has("ai"):
		check(false, "%s: not a motion_capture.py --ai capture" % path)
		return
	var frames: Array = cap.frames
	var n := {"ran": 0, "equal": 0, "types": {}}
	var shown := 0
	var was := BoutHarness.frame_mem(cap, frames[0])
	for i in range(1, frames.size()):
		var now := BoutHarness.frame_mem(cap, frames[i])
		var next := (int(frames[i].counter) == int(frames[i - 1].counter) + 1 and int(frames[i].set) == int(frames[i - 1].set))
		var phase := MotionVM.g(MotionVM.G_PHASE)
		if (next and was.s32(phase) == 2 and now.s32(phase) == 2
				and now.u8(MotionVM.P1 + Ai.F_HELD) == 0 and now.u8(MotionVM.P2 + Ai.F_HELD) == 0):
			for side in 2:
				var f: int = [MotionVM.P1, MotionVM.P2][side]
				if now.u8(f + Ai.F_INPUT) == 0:
					continue
				var port := BoutHarness.frame_mem(cap, frames[i])
				var ai := Ai.new(MotionVM.new(port))
				var so := AiBrain.side_object(side)
				for o in range(0, AiBrain.SIDE_SIZE, 4):
					port.w32(so + o, was.u32(so + o))
				var t := port.s32(f + AiBrain.F_TYPE)
				ai.humans[side] = t == Ai.TYPE_HUMAN
				if ai.humans[side]:
					port.w32(f + AiBrain.F_TYPE, Ai.TYPE_AI)
				ai.note_type(f)
				var at := so + Ai.LAST_TYPE + side * 4
				var same := port.u32(at) == now.u32(at) and port.u32(at + 8) == now.u32(at + 8)
				n.ran += 1
				n.equal += int(same)
				n.types["0x%x" % t] = int(n.types.get("0x%x" % t, 0)) + 1
				if not same and shown < 5:
					shown += 1
					print("%s frame %d P%d type %x: last %x / %x, game %x / %x" % [name, i, side + 1, t, port.u32(at),
							port.u32(at + 8), now.u32(at), now.u32(at + 8)])
		was = now
	print("%s: the dispatcher's words on %d fighter frames (control types %s), %d equal to the game" % [name, n.ran, n.types,
			n.equal])
	check(n.ran > 0 and n.equal == n.ran, "%s: the dispatcher's words on every frame" % name)
	_input_capture(cap, name)


## RoundFlow.takes_input (sc3_fighter_task_1st's status flag 0x1e, which picks the fighters the dispatcher runs) on every
## captured frame of INPUT_PHASES gives the game's flag: on the frame's globals (the phase step runs before the fighters' tasks)
## and the fighter's round result, void flag and life of the frame before (its 2ND task and the world step write them after its
## 1ST task).  ai_attract3.json's K.O.s hold the winner's input through phase 3.  Phase 7 is left out: its side DAT_0041a888
## is not captured.
const INPUT_PHASES := [0, 1, 2, 3, 5]
const INPUT_WORDS := [[RoundFlow.RESULT, 4], [RoundFlow.F_OVER_VOID, 1], [RoundFlow.LIFE, 4]]


func _input_capture(cap: Dictionary, name: String) -> void:
	var frames: Array = cap.frames
	var n := {"ran": 0, "equal": 0, "hold": 0}
	var shown := 0
	var was := BoutHarness.frame_mem(cap, frames[0])
	for i in range(1, frames.size()):
		var now := BoutHarness.frame_mem(cap, frames[i])
		var next := int(frames[i].counter) == int(frames[i - 1].counter) + 1 and int(frames[i].set) == int(frames[i - 1].set)
		var ph := now.s32(MotionVM.g(MotionVM.G_PHASE))
		if next and ph in INPUT_PHASES and now.has(MotionVM.g(MotionVM.G_SCENE), 4):
			var vm := MotionVM.new(now)
			var r := RoundFlow.new(vm, RoundFlow.ROUND_TIME, RoundFlow.FIGHT_COUNT, false)
			var resolve := HitResolve.new(vm)             # held: a Callable keeps no RefCounted alive
			var ready := resolve.ready
			for f in [MotionVM.P1, MotionVM.P2]:
				var kept := []
				for w in INPUT_WORDS:                   # the frame before's words, the frame's own kept for the next step
					kept.append(_word(now, f + int(w[0]), int(w[1])))
					_put(now, f + int(w[0]), int(w[1]), _word(was, f + int(w[0]), int(w[1])))
				var got := int(r.takes_input(f, ready))
				for k in INPUT_WORDS.size():
					_put(now, f + int(INPUT_WORDS[k][0]), int(INPUT_WORDS[k][1]), kept[k])
				var game := now.u8(f + Ai.F_INPUT)
				n.ran += 1
				n.equal += int(got == game)
				n.hold += int(ph == 3 and game == 1)
				if got != game and shown < 5:
					shown += 1
					print("%s frame %d phase %d (time %d) P%d: input %d, game %d" % [name, i, ph,
							now.s32(MotionVM.g(RoundFlow.G_PHASE_TIME)), 1 if f == MotionVM.P1 else 2, got, game])
		was = now
	print("%s: the input flag on %d fighter frames (%d of the round-end hold with input), %d equal to the game" % [name, n.ran,
			n.hold, n.equal])
	check(n.ran > 0 and n.equal == n.ran, "%s: the input flag on every frame" % name)


func _word(mem: EeMem, a: int, size: int) -> int:
	return mem.u8(a) if size == 1 else mem.u32(a)


func _put(mem: EeMem, a: int, size: int, v: int) -> void:
	if size == 1:
		mem.w8(a, v)
	else:
		mem.w32(a, v)


func _dispatch_test() -> void:
	var b := _bare()
	var ai := b.ai
	var m := b.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	check(not ai.loaded[0] and not ai.loaded[1] and ai.unknown.get("command file of resource 0", 0) == 2,
			"no command file: both sides counted, none loaded (%s)" % [ai.unknown])
	check(m.u32(AiBrain.FIGHTERS) == p1 and m.u32(AiBrain.FIGHTERS + 4) == p2, "the fighter table holds both fighters")
	# type 4: the opponent's four pad words; the word two slots on cleared when the type changes
	var last := AiBrain.side_object(0) + Ai.LAST_TYPE
	m.w32(last + 8, 77)
	m.w32(p1 + AiBrain.F_TYPE, Ai.TYPE_COPY)
	for k in Ai.F_PADS.size():
		m.w32(p2 + Ai.F_PADS[k], 0x100 + k)
		m.w32(p1 + Ai.F_PADS[k], 0)
	ai.control(p1)
	check(Ai.F_PADS.all(func(a: int) -> bool: return m.u32(p1 + a) == m.u32(p2 + a)), "type 4 copies the opponent's pad words")
	check(_last(b, 0) == Ai.TYPE_COPY and m.s32(last + 8) == 0, "the new type is kept and the word two slots on cleared")
	m.w32(last + 8, 77)
	ai.control(p1)
	check(m.s32(last + 8) == 77, "the same type leaves that word")
	# the paths not ported: the demo input, and a dummy type the arcade never writes (the object keeps the default table)
	m.w32(p1 + AiBrain.F_TYPE, Ai.TYPE_DEMO)
	ai.control(p1)
	m.w32(p1 + AiBrain.F_TYPE, 6)
	ai.control(p1)
	check(ai.unknown.get("demo input FUN_001a4510", 0) == 1 and ai.unknown.get("dummy type 0x6", 0) == 1,
			"the demo input and an unwritten dummy type are counted (%s)" % [ai.unknown])
	var gaps := ai.unknown.duplicate()
	for t in Ai.DUMMY_TYPES:
		m.w32(p1 + AiBrain.F_TYPE, t)
		ai.control(p1)
		check(ai.unknown == gaps and _last(b, 0) == t, "type %d runs its dummy (%s)" % [t, ai.unknown])
	for t in Ai.NO_INPUT:
		m.w32(p1 + AiBrain.F_TYPE, t)
		var before := ai.unknown.duplicate()
		ai.control(p1)
		check(ai.unknown == before and _last(b, 0) == t, "type %d: no input, kept as the last type" % t)
	# type 2 on a side without its file: no think (no gap of think's)
	m.w32(p1 + AiBrain.F_TYPE, Ai.TYPE_AI)
	var before2 := ai.unknown.duplicate()
	ai.control(p1)
	check(ai.unknown == before2 and _last(b, 0) == Ai.TYPE_AI, "type 2 without a command file runs nothing")
	b.dispose()
	# a human's side reads as the game's type 1 (the port keeps its type 2)
	var h := _bare([true, false])
	check(h.m.s32(p1 + AiBrain.F_TYPE) == Ai.TYPE_AI, "the port keeps a human's control type 2")
	h.ai.control(p1)
	check(_last(h, 0) == Ai.TYPE_HUMAN, "the dispatcher records a human's side as type 1 (%d)" % _last(h, 0))
	check(h.ai_side(1) and not h.ai_side(0), "the AI drives the side `humans` leaves")
	h.dispose()


## FUN_001ddc58's gate: phases 0x14 / 0x15, a held fighter, a fighter not ready, the memory profile 2, the status flag 0x1e.
func _feet_gate_test() -> void:
	var b := _bare()
	var ai := b.ai
	var m := b.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var yes := func(_f: int) -> bool: return true
	var cases := [
		["the fight", func() -> void: pass, yes, true],
		["phase 0x14", func() -> void: m.w32(MotionVM.g(MotionVM.G_PHASE), 0x14), yes, false],
		["a held fighter", func() -> void: m.w8(p2 + Ai.F_HELD, 1), yes, false],
		["the memory profile 2", func() -> void: m.w16(MotionVM.g(Ai.G_PROFILE), Ai.PROFILE_LOAD), yes, false],
		["P2 not ready", func() -> void: pass, func(f: int) -> bool: return f != p2, false],
	]
	for c in cases:
		var phase := m.s32(MotionVM.g(MotionVM.G_PHASE))
		var profile := m.s16(MotionVM.g(Ai.G_PROFILE))
		m.w32(AiBrain.side_object(0) + Ai.LAST_TYPE, SENTINEL)
		m.w32(AiBrain.side_object(1) + Ai.LAST_TYPE + 4, SENTINEL)
		m.w32(p1 + AiBrain.F_TYPE, 3)
		m.w32(p2 + AiBrain.F_TYPE, 3)
		m.w8(p1 + Ai.F_INPUT, 1)
		m.w8(p2 + Ai.F_INPUT, 1)
		(c[1] as Callable).call()
		ai.feet_step(c[2])
		var ran: bool = c[3]
		check((_last(b, 0) == 3 and _last(b, 1) == 3) == ran and (_last(b, 0) == SENTINEL) == not ran,
				"%s: the dispatcher %s (%d, %d)" % [c[0], "runs" if ran else "does not run", _last(b, 0), _last(b, 1)])
		m.w32(MotionVM.g(MotionVM.G_PHASE), phase)
		m.w16(MotionVM.g(Ai.G_PROFILE), profile)
		m.w8(p2 + Ai.F_HELD, 0)
	m.w32(AiBrain.side_object(0) + Ai.LAST_TYPE, SENTINEL)
	m.w32(AiBrain.side_object(1) + Ai.LAST_TYPE + 4, SENTINEL)
	m.w8(p1 + Ai.F_INPUT, 0)
	ai.feet_step(yes)
	check(_last(b, 0) == SENTINEL and _last(b, 1) == 3, "the status flag 0x1e picks the fighters")
	b.dispose()


## sc3_phase2_fight's AI calls: the first tick seeds both brains' moods (four libc draws each).
func _fight_hooks_test() -> void:
	var b := _bare([false, false], {0: _tiny_file(), 1: _tiny_file()})
	var m := b.m
	check(b.ai.loaded[0] and b.ai.loaded[1] and b.ai.unknown.is_empty(), "the given files load (%s)" % [b.ai.unknown])
	var draws := b.vm.rng.libc
	check(b.round.phase() == 2 and m.s32(MotionVM.g(RoundFlow.G_PHASE_TIME)) == -1, "a bare bout's fight phase starts next tick")
	b.round.step()
	for side in 2:
		var br := AiBrain.brain(side)
		var c := m.s32(br + 0x1624)
		var d := m.s32(br + 0x1628)
		check(c >= AiBrain.MOOD_C - 4 and c <= AiBrain.MOOD_C and d >= AiBrain.MOOD_D and d <= AiBrain.MOOD_D + 4
				and m.f32(br + 0x161c) >= 0.39 and m.f32(br + 0x161c) <= 0.45,
				"side %d's moods seeded at the fight's first tick (%d, %d, %f)" % [side, c, d, m.f32(br + 0x161c)])
	check(b.vm.rng.libc != draws, "the seeding drew from libc")
	b.dispose()


## A bare bout in game mode `mode` (battle kind `kind`), P1 a human unless `demo`, at difficulty `d` (both operator words)
## and run battle `n`, its AI started on tiny files.
func _levels_bout(mode: int, d: int, n: int, kind := 0) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode, kind)
	var s := OperatorSettings.new()
	s.difficulty = d
	s.difficulty_legend = d
	b.set_settings(s)
	b.set_humans([kind == 0, false])
	b.set_battle(n)
	b.match_setup()
	b.enable_ai([kind == 0, false], {0: _tiny_file(), 1: _tiny_file()})
	b.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), -1)
	return b


func _level(b: Bout, side: int) -> Vector2i:
	var br := AiBrain.brain(side)
	return Vector2i(b.m.s32(br + AiBrain.B_LEVEL), b.m.s32(br + AiBrain.B_LEVEL2))


## FUN_002fdd30 at the fight's first tick for the computer's fighter, FUN_0022c8a0's adjustment below EXTREMELY HARD.
func _standard_levels_test() -> void:
	var cases := [
		# difficulty, battle, final, adjust -> computer's (level, level2)
		[1, 3, 0x26, 0, Vector2i(AiBrain.STANDARD_LEVELS[1][2], AiBrain.STANDARD_LEVELS2[1][2])],
		[3, 2, 0x26, 2, Vector2i(AiBrain.STANDARD_LEVELS[3][1] - 2, AiBrain.STANDARD_LEVELS2[3][1])],
		[5, 2, 0x26, 2, Vector2i(AiBrain.STANDARD_LEVELS[5][1], AiBrain.STANDARD_LEVELS2[5][1])],
		[2, 9, 0x27, 0, Vector2i(AiBrain.STANDARD_LEVELS[2][10], AiBrain.STANDARD_LEVELS2[2][10])],
		[0, 9, 0x26, 0, Vector2i(AiBrain.STANDARD_LEVELS[0][9], AiBrain.STANDARD_LEVELS2[0][9])],
		[4, 9, 0x20, 0, Vector2i(AiBrain.STANDARD_LEVELS[4][8], AiBrain.STANDARD_LEVELS2[4][8])],
		[0, 1, 0x26, 2, Vector2i(0, AiBrain.STANDARD_LEVELS2[0][0])],
	]
	for c in cases:
		var b := _levels_bout(AiBrain.MODE_STANDARD, c[0], c[1])
		b.set_cpu_run(c[2], c[3])
		b.round.step()
		check(_level(b, 1) == c[4], "Standard difficulty %d battle %d final 0x%x adjust %d: %s, got %s" % [c[0], c[1], c[2],
				c[3], c[4], _level(b, 1)])
		check(b.m.s32(AiBrain.brain(1) + AiBrain.B_TACTIC) == 0, "the levels end with tactic 0")
		# the human's brain keeps FUN_002313c0's clamp(battle - 1, 0, 6), its level adjusted by its own +0x1a10 (0)
		var own := clampi(c[1] - 1, 0, 6)
		check(_level(b, 0) == Vector2i(own, own), "the human's brain keeps the battle's level %d, got %s" % [own, _level(b, 0)])
		check(b.ai.unknown.is_empty(), "no gap (%s)" % [b.ai.unknown])
		b.dispose()


func _legend_levels_test() -> void:
	for c in [[1, 5], [3, 1], [0, 8]]:
		var b := _levels_bout(Legend.MODE, c[0], c[1])
		b.round.step()
		var want := Vector2i(AiBrain.LEGEND_LEVELS[c[0]][c[1] - 1], AiBrain.LEGEND_LEVELS2[c[0]][c[1] - 1])
		check(_level(b, 1) == want, "Legend difficulty %d battle %d: %s, got %s" % [c[0], c[1], want, _level(b, 1)])
		b.dispose()


## The attract director's levels at phase 2's frames (docs/06 9.7; ai_attract3.json shows the four steps).
func _director_levels_test() -> void:
	var b := _levels_bout(9, 1, 1, 1)
	check(b.director.ai == b.ai, "the director sets the bout's brains")
	for t in [0, 0x12c, 0x2d0, 900]:
		b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), t)
		b.director.step()
		var want: Array = AttractDirector.LEVELS[t]
		for side in 2:
			check(_level(b, side) == Vector2i(want[side], want[side]), "demo frame %d side %d: level %d, got %s" % [t, side,
					want[side], _level(b, side)])
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 901)
	b.director.step()
	check(_level(b, 1) == Vector2i(3, 3), "other frames set nothing")
	b.dispose()


## The training's CPU mode on the computer's side (FUN_002f9dc8): EASY / NORMAL / HARD the AI at levels 1 / 2 / 4, STAND and
## RANDOM GUARD the dummy types 5 / 0x60 on their tables, the human's type kept.  A mode change (Start + right) applies it, and
## so does the first frame of a round's phase 1.
func _training_modes_test() -> void:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	_pair(b)
	b.set_mode(Training.MODE)
	b.set_humans([true, false])
	b.set_training(Training.new())
	b.enable_ai([true, false], {0: _tiny_file(), 1: _tiny_file()})
	var m := b.m
	var t := b.training
	var br := AiBrain.brain(1)
	var d := m.u32(AiBrain.side_object(1) + 0xc0)
	var type := func() -> int: return m.s32(MotionVM.P2 + AiBrain.F_TYPE)
	check(t.ai == b.ai, "the bout hands the training its AI")
	check(_level(b, 1) == Vector2i(1, 1) and type.call() == Ai.TYPE_AI, "EASY once the AI is in: %s type %d" % [_level(b, 1),
			type.call()])
	b.round.set_phase(2)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 50)
	for c in [[Training.CPU_NORMAL, Ai.TYPE_AI, 2, 0], [Training.CPU_HARD, Ai.TYPE_AI, 4, 0],
			[Training.CPU_STAND, AiBrain.DUMMY_STAND, 4, AiBrain.DUMMY_TABLE_STAND],
			[Training.CPU_RANDOM_GUARD, AiBrain.DUMMY_GUARD, 4, AiBrain.DUMMY_TABLE_GUARD],
			[Training.CPU_EASY, Ai.TYPE_AI, 1, 0]]:
		t.step(PackedInt32Array([Training.PAD_START | Training.PAD_RIGHT, 0]))
		t.step(PackedInt32Array([0, 0]))
		check(t.cpu_mode == c[0] and type.call() == c[1], "CPU mode %d: type %d, got mode %d type %d" % [c[0], c[1],
				t.cpu_mode, type.call()])
		check(_level(b, 1) == Vector2i(c[2], c[2]), "CPU mode %d: level %d, got %s" % [c[0], c[2], _level(b, 1)])
		if c[3] != 0:
			check(m.u32(d + AiDummy.D_TABLE) == c[3] and m.u32(d + AiDummy.D_FIGHTER) == MotionVM.P2
					and m.u32(d + AiDummy.D_OPPONENT) == MotionVM.P1, "CPU mode %d: the dummy's table and fighters" % c[0])
			b.ai.control(MotionVM.P2)
		check(m.s32(MotionVM.P1 + AiBrain.F_TYPE) == Ai.TYPE_AI, "CPU mode %d: the human's type kept" % c[0])
	check(b.ai.unknown.is_empty(), "no gap (%s)" % [b.ai.unknown])
	# the round's phase 1, frame 0, applies the mode again
	b.ai.brains.set_level(br, 5)
	m.w32(MotionVM.P2 + AiBrain.F_TYPE, 3)
	b.round.set_phase(1)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	t.step(PackedInt32Array([0, 0]))
	check(_level(b, 1) == Vector2i(1, 1) and type.call() == Ai.TYPE_AI, "phase 1 frame 0: %s type %d" % [_level(b, 1),
			type.call()])
	b.dispose()


## Both fighters' slots and opponents on a bare bout (a game bout's `add` of whole fighters sets them).
func _pair(b: Bout) -> void:
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		b.m.w32(f + MotionVM.F_OPP, [MotionVM.P2, MotionVM.P1][k])
		b.m.w8(f + MotionVM.F_SLOT, k)


## A bare bout with P2 the dummy of control type `t`: [bout, its dummy object].
func _dummy_bout(t: int) -> Array:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	_pair(b)
	b.enable_ai([true, false], {0: _tiny_file(), 1: _tiny_file()})
	b.m.w32(MotionVM.P2 + AiBrain.F_TYPE, t)
	b.ai.brains.input_reset(1)
	return [b, b.m.u32(AiBrain.side_object(1) + 0xc0)]


## FUN_00237d18: G while the dummy neither stands nor crouches with status value 0 set; a rise of the flag-e byte noted.
func _stand_dummy_test() -> void:
	var made := _dummy_bout(AiBrain.DUMMY_STAND)
	var b: Bout = made[0]
	var d: int = made[1]
	var m := b.m
	var f := MotionVM.P2
	# value 0, value 1 -> the pad
	for c in [[0, 0, 0], [1, 0, 0], [3, 0, 0], [2, 0, AiDummy.PAD_GUARD], [3, 4, AiDummy.PAD_GUARD],
			[1, 4, AiDummy.PAD_GUARD], [5, 0, AiDummy.PAD_GUARD]]:
		m.w16(f + AiDummy.F_VALUE_0, c[0])
		m.w16(f + AiDummy.F_VALUE_0 + 2, c[1])
		m.w32(f + AiVm.F_PAD, 0x999)
		b.ai.control(f)
		check(m.u32(f + AiVm.F_PAD) == c[2], "stand: values %d / %d press 0x%x, got 0x%x" % [c[0], c[1], c[2],
				m.u32(f + AiVm.F_PAD)])
	check(m.u32(d + AiDummy.D_RISE) == 0 and m.u32(d + AiDummy.D_DRAW) == 0, "no flag e: no rise")
	m.w8(f + AiDummy.F_FLAG_E, 1)
	b.ai.control(f)
	check(m.u32(d + AiDummy.D_RISE) == 1 and m.u32(d + AiDummy.D_DRAW) == 1, "the flag-e byte's rise is noted and kept")
	m.w32(d + AiDummy.D_RISE, 0)
	b.ai.control(f)
	check(m.u32(d + AiDummy.D_RISE) == 0, "only the rise")
	b.ai.brains.input_reset(1)
	check(m.u32(d + AiDummy.D_DRAW) == 1 and m.u32(d + AiDummy.D_RISE) == 0, "the reset takes the flag-e byte as seen")
	check(b.ai.unknown.is_empty(), "no gap (%s)" % [b.ai.unknown])
	b.dispose()


## FUN_0023e0b8: G on sensor 7 (flag 3); before the opponent's attack is 2 frames from its first active frame a draw a frame and
## nothing pressed; from there on the guard by the attack's sensors after a draw of 1, else the pad kept.
func _guard_dummy_test() -> void:
	var made := _dummy_bout(AiBrain.DUMMY_GUARD)
	var b: Bout = made[0]
	var d: int = made[1]
	var m := b.m
	var f := MotionVM.P2
	var o := MotionVM.P1
	var rng := b.vm.rng
	var record := 0x1e20000
	m.alloc(record, 0x100)
	m.w16(record + AiDummy.REC_ACTIVE, 20)
	m.w8(f + MotionVM.F_FLAGS + 3, 1)
	var turn := rng.ai_turn
	b.ai.control(f)
	check(m.u32(f + AiVm.F_PAD) == AiDummy.PAD_GUARD and rng.ai_turn == turn, "sensor 7: G, no draw")
	m.w8(f + MotionVM.F_FLAGS + 3, 0)
	# no attack record, then one not yet late: a draw, nothing pressed
	for c in [[0, 30.0], [record, 17.9]]:
		m.w32(o + AiDummy.F_ATTACK, c[0])
		m.wf(o + AiDummy.F_CLOCK, c[1])
		m.w32(d + AiDummy.D_DRAW, 7)
		m.w32(f + AiVm.F_PAD, 0x999)
		turn = rng.ai_turn
		b.ai.control(f)
		check(rng.ai_turn == (turn + 1) & 3 and m.u32(d + AiDummy.D_DRAW) in [0, 1] and m.u32(f + AiVm.F_PAD) == 0,
				"early (record 0x%x): a draw of 2, nothing pressed (draw %d)" % [c[0], m.u32(d + AiDummy.D_DRAW)])
	# late (the clock's integer part at end - 2): by the attack's flags, only after a draw of 1
	m.w32(o + AiDummy.F_ATTACK, record)
	m.wf(o + AiDummy.F_CLOCK, 18.0)
	var cases := [[AiVm.FLAGS_15[0], AiDummy.PAD_GUARD], [AiVm.FLAGS_16[0], AiDummy.PAD_GUARD], [0x80, AiDummy.PAD_GUARD],
			[AiVm.FLAGS_18[0], AiDummy.PAD_LOW_GUARD], [0x24, AiDummy.PAD_GUARD], [0, 0x999]]
	for c in cases:
		m.w16(record + 0x32, c[0])
		for draw in [1, 0]:
			m.w32(d + AiDummy.D_DRAW, draw)
			m.w32(f + AiVm.F_PAD, 0x999)
			turn = rng.ai_turn
			b.ai.control(f)
			var want: int = c[1] if draw == 1 else 0x999
			check(m.u32(f + AiVm.F_PAD) == want and rng.ai_turn == turn, "late, flags 0x%x, draw %d: pad 0x%x, got 0x%x" % [c[0],
					draw, want, m.u32(f + AiVm.F_PAD)])
	check(b.ai.unknown.is_empty(), "no gap (%s)" % [b.ai.unknown])
	b.dispose()


## Regression: the command buffers sat on the common KH11's base (0x1a00000), so loading P1's file replaced the common
## motions of a game bout (the viewer's battle load read outside memory).  The host maps the common KH11 first.
func _buffers_test() -> void:
	var b := Bout.new()
	var common := PackedByteArray()
	common.resize(0x1d0000)                              # past its largest read (0x1bc2458)
	common.fill(0x5a)
	BattleLoad.map_common(b.m, common)
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.enable_ai([false, false], {0: _tiny_file(), 1: _tiny_file()})
	var at := BattleLoad.COMMON_KH11_AT
	check(b.ai.loaded[0] and b.ai.loaded[1], "both files load beside the common KH11 (%s)" % [b.ai.unknown])
	check(b.m.u32(at) == 0x5a5a5a5a and b.m.u32(at + common.size() - 4) == 0x5a5a5a5a, "the common KH11 is untouched")
	check(b.m.overlaps().is_empty(), "no region hides another")
	b.dispose()


## The level tables against the B03 image (opt-in SC3_B03_IMAGE).
func _image_tables_test() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "":
		return
	var img := FileAccess.get_file_as_bytes(path)
	check(not img.is_empty(), "the image %s reads" % path)
	if img.is_empty():
		return
	for t in [[0x482280, AiBrain.STANDARD_LEVELS], [0x4822c8, AiBrain.STANDARD_LEVELS2], [0x482a68, AiBrain.LEGEND_LEVELS],
			[0x482a98, AiBrain.LEGEND_LEVELS2]]:
		var rows: Array = t[1]
		var at: int = t[0] - 0x100000
		for d in rows.size():
			var want := PackedByteArray(rows[d])
			var got := img.slice(at, at + want.size())
			check(got == want, "table 0x%x row %d equals the image (%s / %s)" % [t[0], d, got, want])
			at += want.size()


const VIEWER_PAD := 0x40000000            # a pad bit no AI word has: it must never reach a side the AI drives


func _cpu_bout_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := harness.bout(mitsu, mitsu, 3.0)
	var bout: Bout = t[0]
	var m := bout.m
	EeMem.missing.clear()
	bout.enable_ai([false, false])
	check(bout.ai.loaded[0] and bout.ai.loaded[1], "both command files load (cmd_0008.bin)")
	check(m.s32(MotionVM.P1 + AiBrain.F_READY) == 1 and m.s32(MotionVM.P2 + AiBrain.F_READY) == 1, "both brains set up and ready")
	var actions := [{}, {}]
	var viewer_pad := false
	var pressed := [0, 0]
	for k in 900:
		BoutHarness.tick(t, VIEWER_PAD, VIEWER_PAD)     # ignored: the AI drives both sides
		for s in 2:
			var f: int = [MotionVM.P1, MotionVM.P2][s]
			actions[s][m.s32(AiBrain.brain(s) + AiThink.B_ACTION)] = true
			var pad := m.u32(f + 0x22d8)
			pressed[s] += int(pad != 0)
			if pad & VIEWER_PAD != 0:
				viewer_pad = true
	print("CPU vs CPU, 900 ticks: actions %s / %s, phase %d, AI gaps %s" % [actions[0].keys(), actions[1].keys(),
			bout.round.phase(), bout.ai.unknown])
	check(actions[0].size() > 1 and actions[1].size() > 1, "think picks actions on both sides")
	check(not viewer_pad, "the viewer's pad never reaches a side the AI drives")
	check(_last(bout, 0) == Ai.TYPE_AI and _last(bout, 1) == Ai.TYPE_AI, "the dispatcher ran both sides as type 2")
	check(pressed[0] > 0 and pressed[1] > 0, "the ported tactics press buttons on both sides (%s frames)" % [pressed])
	var ov: Array = m.overlaps()
	check(ov.is_empty(), "no region of the bout's memory hides another (%s)" % [ov.map(func(p): return "0x%x / 0x%x" % [p[0], p[1]])])
	check(m.has(MotionVM.g(WorldStep.THROW_SIDE), 4), "the throw's side word DAT_0041adec has a region")
	check(EeMem.missing.is_empty(), "no word outside the bout's memory is touched (pages %s)" % [EeMem.missing.keys()])
	BoutHarness.free_bout(t)


func _human_bout_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := harness.bout(mitsu, mitsu, 3.0)
	var bout: Bout = t[0]
	var m := bout.m
	bout.enable_ai([true, false])
	var kept := true
	for k in 300:
		var pad := FighterMotion.PAD_FORWARD if k % 40 < 20 else 0
		BoutHarness.tick(t, pad, 0)
		if m.u32(MotionVM.P1 + 0x22d8) != pad and m.u8(MotionVM.P1 + Ai.F_INPUT) != 0:
			kept = false
	check(kept, "the player's side keeps the player's pad")
	check(_last(bout, 0) == Ai.TYPE_HUMAN and _last(bout, 1) == Ai.TYPE_AI, "the dispatcher saw a human P1 and an AI P2 (%d, %d)" % [
			_last(bout, 0), _last(bout, 1)])
	BoutHarness.free_bout(t)
