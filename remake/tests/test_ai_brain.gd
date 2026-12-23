extends SceneTree
## Tests of remake/engine/ai_brain.gd (the computer players' brains: the command file's load and set-up, the resets, the level
## setters; docs/07-fighter-state-and-move-system.md 1.6, docs/06-combat-logic.md 9) on a synthetic command file, and with
## SC3_AI_CAPTURE=<absolute path of a tools/motion_capture.py --ai json>[,<another>] (`ai_attract3.json`, `ai_standard1.json`;
## `ai_training1.json` starts after the load and adds only what it holds) against the game: the match reset FUN_00231700
## where a new bout's counter starts, the load and set-up chain where a fighter's ready flag comes up, and the mood seeding
## at the fight's start, each on the captured frame before it and compared with the next.  The command files are the viewer's
## (`make import`: res://assets/ai/cmd_NNNN.bin).
##
##   SC3_AI_CAPTURE=$PWD/work/captures/ai_attract3.json godot --headless --path remake --script res://tests/test_ai_brain.gd

const CMD_AT := 0x1e00000
const MOOD_SEARCH := 6000                 # libc draws searched for the mood seeding (other code draws ~900 .. 1500 a tick before it)
const READY := 0x3de4
const AI_GLOBAL_A10 := 0x44c300           # the capture's AI range (A10; tools/motion_capture.py AI_GLOBAL)
const LIBC_A10 := 0x4b0b90

var failures := 0
var captured := {"setup": 0, "mood": 0}      # over every capture: one that starts after the load holds neither


func _init() -> void:
	_load_and_setup()
	_levels()
	_mode_levels()
	_tactic_and_input()
	_mood()
	_bout_start()
	_capture_layout()
	var paths := OS.get_environment("SC3_AI_CAPTURE").split(",", false)
	for path in paths:
		_capture(path)
	if not paths.is_empty():
		check(captured.setup > 0 and captured.mood > 0, "no capture holds a set-up and a mood seeding")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A bout's memory with two fighters facing each other (sides 0 / 1, resource ids 1 / 2, type 2) and the AI's globals.
func _machine() -> AiBrain:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	var vm := MotionVM.new(m)
	var ai := AiBrain.new(vm)
	ai.map_globals()
	ai.set_fighters(MotionVM.P1, MotionVM.P2)
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		m.w8(f + AiBrain.F_SIDE, k)
		m.w32(f + AiBrain.F_OPP, [MotionVM.P2, MotionVM.P1][k])
		m.w16(f + AiBrain.F_RESOURCE, k + 1)
		m.w32(f + AiBrain.F_TYPE, 2)
	return ai


## A command file: 7 sections (formats/root-a1-data-tables.md 3) at 0x30 .. 0x230; section 1 starts with its count (3),
## section 5 is a container of two sub-tables; 0x230 bytes in all.
static func _file() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(0x230)
	b.encode_u32(0, 7)
	var offs := [0x30, 0x70, 0x100, 0x140, 0x180, 0x1c0, 0x200, 0x230]
	for i in offs.size():
		b.encode_u32(4 + 4 * i, offs[i])
	b.encode_u32(0x70, 3)
	b.encode_u32(0x1c0, 2)                # section 5: two sub-tables at +0x10 / +0x20
	b.encode_u32(0x1c4, 0x10)
	b.encode_u32(0x1c8, 0x20)
	return b


func _load_and_setup() -> void:
	var ai := _machine()
	var m := ai.m
	var f := MotionVM.P2
	var b := AiBrain.brain(1)
	check(b == 0x44d800, "the second brain at 0x44d800 (%x)" % b)
	for o in [0x15fc, 0x1658, 0x1528, 0x1504]:
		m.w32(b + o, 7)                   # a last bout's words
	m.w32(b + 0x1604, 5)
	m.w32(f + 0x2574 + 2 * AiBrain.V_AI_INPUT, 9)
	ai.load(f, CMD_AT, _file())
	check(m.u32(f + AiBrain.F_CMD) == CMD_AT and m.u32(f + READY) == 1, "the buffer and the ready flag")
	check(m.u32(b + 0x10) == f and m.u32(b + 0x14) == MotionVM.P1, "the brain's fighter and opponent")
	check(m.u32(b + 0x828) == CMD_AT + 0x30 and m.u32(b + 0x1438) == 0x10 and m.u32(b + 0x840) == 1, "section 0: base, words")
	check(m.u32(b + 0x40) == CMD_AT + 0x74 and m.u32(b + 0x10a8) == 3, "section 1: entries after the count")
	check(m.u32(b + 0x28) == CMD_AT + 0x100 and m.u32(b + 0x2c) == CMD_AT + 0x1c0 and m.u32(b + 0x3c) == CMD_AT + 0x180,
			"sections 2, 5 and 4")
	# regression: the loader passes the sector-rounded size on (0x230 -> 0x800; slot 184's 152624 bytes gave 0x5800 in the game)
	check(m.u32(b + 0x858) == 0x800 and m.u32(b + 0x860) == 1, "the size word: whole sectors & 0xffff (%x)" % m.u32(b + 0x858))
	check(m.u32(b + 0x15fc) == 0 and m.u32(b + 0x1604) == 5, "the init clears the level, keeps the second one")
	check(m.u32(b + 0x1658) == 0 and m.u32(b + 0x1528) == 0 and m.u32(b + 0x1504) == 0 and m.u32(b + 0x1524) == 2,
			"the full reset's words")
	check(m.s32(b + 0x171c) == -1 and m.s32(b + 0x1720) == -1, "the init's -1 words")
	check(m.u32(AiBrain.SIDE_FIGHTERS + AiBrain.SIDE_FIGHTER_SIZE) == f, "the side's fighter word")
	check(m.u16(f + 0x2574 + 2 * AiBrain.V_AI_INPUT) == 0, "set_tactic(0) clears status value 0x1d")
	# without a resource id the game requests no file: the buffer is set, the brain not
	var ai2 := _machine()
	ai2.m.w16(f + AiBrain.F_RESOURCE, -1)
	ai2.load(f, CMD_AT, _file())
	check(ai2.m.u32(f + AiBrain.F_CMD) == CMD_AT and ai2.m.u32(f + READY) == 0 and ai2.m.u32(b + 0x828) == 0,
			"no resource id: no load")
	# a second load at the same address replaces the file
	var other := _file()
	other.encode_u32(0x70, 5)
	ai.load(f, CMD_AT, other)
	check(m.u32(b + 0x10a8) == 5, "a reload at the same address reads the new file")
	# a buffer inside another region would read that region's bytes: logged, no set-up
	var ai3 := _machine()
	ai3.m.alloc(CMD_AT - 0x100, 0x1000)
	ai3.load(f, CMD_AT, _file())
	check(ai3.unknown.get("command buffer inside a mapped region", 0) == 1 and ai3.m.u32(f + READY) == 0,
			"a buffer inside a mapped region is logged, not set up")


func _levels() -> void:
	var ai := _machine()
	var m := ai.m
	var b := AiBrain.brain(0)
	ai.set_level(b, 9)
	check(m.s32(b + 0x15fc) == 6, "the level clamps at 6")
	ai.set_level(b, -3)
	check(m.s32(b + 0x15fc) == 0, "the level clamps at 0")
	ai.set_level2(b, 8)
	check(m.s32(b + 0x1604) == 6 and m.s32(b + 0x884) == 6, "the second level and its copy clamp at 6")
	ai.set_level2(b, -1)
	check(m.s32(b + 0x1604) == 0 and m.s32(b + 0x884) == 0, "the second level clamps at 0")
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	m.w32(b + AiBrain.B_LEVEL_ADJUST, 1)
	ai.set_level(b, 4)
	check(m.s32(b + 0x15fc) == 3, "Standard: the level less +0x1a10")
	m.w32(b + AiBrain.B_LEVEL_ADJUST, 5)
	ai.set_level(b, 4)
	check(m.s32(b + 0x15fc) == 2, "Standard: at most 2 less")
	m.w32(MotionVM.g(OperatorSettings.G_DIFFICULTY), AiBrain.DIFFICULTY_TOP)
	ai.set_level(b, 4)
	check(m.s32(b + 0x15fc) == 4, "Standard at EXTREMELY HARD: no adjustment")
	m.w32(MotionVM.g(OperatorSettings.G_DIFFICULTY), 1)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 0x1b)
	ai.set_level(b, 4)
	check(m.s32(b + 0x15fc) == 4, "Legend: no adjustment")


func _mode_levels() -> void:
	var ai := _machine()
	var m := ai.m
	var b := AiBrain.brain(0)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	m.w16(MotionVM.g(Bout.G_BATTLE), 4)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 3 and m.s32(b + 0x1604) == 3 and m.s32(b + 0x884) == 3, "Standard battle 4: levels 3 / 3")
	m.w16(MotionVM.g(Bout.G_BATTLE), 12)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 6 and m.s32(b + 0x1604) == 6, "Standard battle 12: clamped to 6")
	m.w16(MotionVM.g(Bout.G_BATTLE), 4)
	m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 1)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 6, "the attract's battles keep their levels")
	m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 0)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 0 and m.s32(b + 0x1604) == 6, "mode 0: level 0, the second level kept")
	m.w32(b + 0x15fc, 9)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 9)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 6, "another mode: the setters clamp the stored levels")
	m.w32(b + 0x15fc, 9)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 0xf)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 9, "mode 0xf returns at once")
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 0)
	m.w32(AiBrain.LEVEL_TABLES, 0)
	ai.mode_levels(b)
	check(m.s32(b + 0x15fc) == 9, "before the boot loaded the level tables nothing changes")
	m.w32(AiBrain.LEVEL_TABLES, 1)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 0x12)
	ai.mode_levels(b)
	check(ai.unknown.has("levels mode 18"), "the console modes' tables are logged as not ported")


func _tactic_and_input() -> void:
	var ai := _machine()
	var m := ai.m
	var f := MotionVM.P1
	var b := AiBrain.brain(0)
	ai.load(f, CMD_AT, _file())
	ai.set_tactic(b, 2)
	check(m.u32(b + 0x28) == CMD_AT + 0x1c0 + 0x20 and m.u32(b + 0x160c) == 2, "tactic 2: sub-table 1 of section 5")
	ai.set_tactic(b, 0x10)
	check(m.u32(b + 0x28) == CMD_AT + 0x1e0 and m.u32(b + 0x160c) == 0x10, "tactic 0x10 keeps the event table")
	ai.set_tactic(b, 0)
	check(m.u32(b + 0x28) == CMD_AT + 0x100, "tactic 0: section 2")
	m.w32(b + 0x10b8, 1)
	m.w16(f + 0x2574 + 2 * AiBrain.V_AI_INPUT, 3)
	m.w32(f + AiBrain.F_TYPE, AiBrain.DUMMY_KEEP)
	ai.input_reset(0)
	check(m.u32(b + 0x10b8) == 1 and m.u16(f + 0x2574 + 2 * AiBrain.V_AI_INPUT) == 3, "type 0x2b keeps the VM and the value")
	# a dummy type resets the side's dummy object (FUN_00237138 / FUN_00237008) and keeps the VM
	ai.match_reset(f)
	var d := m.u32(AiBrain.side_object(0) + 0xc0)
	m.w32(b + 0x10b8, 1)
	m.w8(f + AiDummy.F_FLAG_E, 1)
	for c in [[AiBrain.DUMMY_GUARD, AiBrain.DUMMY_TABLE_GUARD, AiDummy.D_STUN, 0],
			[AiBrain.DUMMY_STAND, AiBrain.DUMMY_TABLE_STAND, AiDummy.D_DRAW, 7]]:
		for o in [0, 4, 0x28, 0x30, 0x34, 0x40, 0x44, 0x4c, 0x54]:
			m.w32(d + o, 7)
		m.w32(f + AiBrain.F_TYPE, c[0])
		ai.input_reset(0)
		check(m.u32(d + AiDummy.D_TABLE) == c[1] and m.u32(d + AiDummy.D_FIGHTER) == f
				and m.u32(d + AiDummy.D_OPPONENT) == m.u32(f + AiBrain.F_OPP), "type 0x%x: its table and fighters" % c[0])
		check(m.u32(d) == c[3] and m.u32(d + 4) == c[3], "type 0x%x: the pad history's words %d" % [c[0], c[3]])
		var other: int = AiDummy.D_DRAW + AiDummy.D_STUN - c[2]
		check(m.u32(d + c[2]) == 1 and [other, 0x34, 0x40, 0x44, 0x4c, 0x54].all(func(o: int) -> bool: return m.u32(d + o) == 0),
				"type 0x%x: the flag-e byte seen, the other words cleared" % c[0])
		check(m.u32(b + 0x10b8) == 1 and ai.unknown.is_empty(), "type 0x%x keeps the VM (%s)" % [c[0], ai.unknown])
	m.w32(f + AiBrain.F_TYPE, 6)
	ai.input_reset(0)
	check(ai.unknown.has("dummy table of type 0x6"), "a dummy type the arcade never writes is logged (%s)" % [ai.unknown])
	m.w32(f + AiBrain.F_TYPE, 1)
	ai.input_reset(0)
	check(m.u32(b + 0x10b8) == 0 and m.u16(f + 0x2574 + 2 * AiBrain.V_AI_INPUT) == 0, "a human's side: the VM and the value cleared")


## The mood seeding on libc seed 2 (srand), own life 200 x 1.0 against 240 x 0.9: the words as the EE rounds them (toward zero,
## computed independently: 0x161c / 0x1620 one bit below the nearest float32).
func _mood() -> void:
	var ai := _machine()
	var m := ai.m
	var b := AiBrain.brain(0)
	ai.match_reset(MotionVM.P1)
	m.wf(MotionVM.P1 + AiBrain.F_LIFE, 200.0)
	m.wf(MotionVM.P1 + AiBrain.F_LIFE_SCALE, 1.0)
	m.wf(MotionVM.P2 + AiBrain.F_LIFE, 240.0)
	m.wf(MotionVM.P2 + AiBrain.F_LIFE_SCALE, 0.9)
	ai.vm.rng.srand(2)
	ai.mood_seed(b)
	check(m.u32(b + 0x161c) == 0x3ee1ab98 and m.u32(b + 0x1620) == 0x3f211698, "mood words rounded toward zero (%x %x)" % [
			m.u32(b + 0x161c), m.u32(b + 0x1620)])
	check(m.s32(b + 0x1624) == 12 and m.s32(b + 0x1628) == 20, "mood clocks 12 / 20 (%d %d)" % [m.s32(b + 0x1624), m.s32(b + 0x1628)])
	check(m.u32(b + 0x162c) == 0xc17ffff0, "the life difference (%x)" % m.u32(b + 0x162c))
	var o := AiBrain.side_object(0)
	check(m.u32(o + 0xc0) == o + 0x50 and m.u32(o + 0xac) == 0x4b4668 and m.u32(o + 0x60) == MotionVM.P1
			and m.u32(o + 0x64) == MotionVM.P2, "the side object's dummy after the match reset")


## FUN_0019f9c0: the full reset (its words, the mode's levels, tactic 0), then the mood seeding's four libc draws; a console
## mode's levels are logged.
func _bout_start() -> void:
	var ai := _machine()
	var m := ai.m
	var f := MotionVM.P1
	var b := AiBrain.brain(0)
	ai.load(f, CMD_AT, _file())
	m.wf(f + AiBrain.F_LIFE_SCALE, 1.0)
	m.wf(MotionVM.P2 + AiBrain.F_LIFE_SCALE, 1.0)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	m.w16(MotionVM.g(Bout.G_BATTLE), 3)
	for o in [0x1524, 0x1658, 0x15cc, 0x160c]:
		m.w32(b + o, 7)                   # the last round's words
	m.w16(b + AiBrain.B_KEY, 0x42)
	m.w32(b + 0x28, 0)
	ai.vm.rng.srand(2)
	var probe := GameRng.new()
	probe.srand(2)
	for i in 4:
		probe.rand()
	ai.bout_start(f)
	check(m.u32(b + 0x1524) == 2 and m.u32(b + 0x1658) == 0 and m.u32(b + 0x15cc) == 0 and m.u16(b + AiBrain.B_KEY) == 0,
			"bout start: the full reset's words")
	check(m.s32(b + 0x15fc) == 2 and m.s32(b + 0x1604) == 2, "bout start: Standard battle 3's levels")
	check(m.u32(b + 0x160c) == 0 and m.u32(b + 0x28) == CMD_AT + 0x100, "bout start: tactic 0, section 2")
	check(m.s32(b + 0x1624) >= 11 and m.s32(b + 0x1624) <= 15 and m.s32(b + 0x1628) >= 16 and m.s32(b + 0x1628) <= 20,
			"bout start: the mood clocks")
	check(ai.vm.rng.libc == probe.libc, "bout start: four libc draws")
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 0xb)
	ai.bout_start(f)
	check(ai.unknown.get("bout start mode 11", 0) == 1, "bout start: a console mode's levels are logged")


## Regression: a capture's fighter ranges need not ascend (motion_capture.py --ai appends +0x3de0 .. +0x3df0 after the matrix
## arrays); BoutHarness.capture_fighter places each one at its offset and keeps the ranges above it.
func _capture_layout() -> void:
	var ranges := [[0x0, 0x8], [0x4250, 0x4258], [0x3de0, 0x3de8]]
	var blob := PackedByteArray()
	for v in [1, 2, 3]:
		var w := PackedByteArray()
		w.resize(8)
		w.encode_u32(0, v)
		blob.append_array(w)
	var f := BoutHarness.capture_fighter(blob, ranges)
	check(f.size() == MotionVM.FIGHTER_SIZE and f.decode_u32(0) == 1 and f.decode_u32(0x4250) == 2
			and f.decode_u32(0x3de0) == 3, "an unsorted capture's fighter keeps every range at its offset")


# --- against captures --------------------------------------------------------------------------------------------------------

func _unz(s: String) -> PackedByteArray:
	return Marshalls.base64_to_raw(s).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)


## The position of a fighter offset / a global (A10) in a captured block (its ranges back to back), -1 when not captured.
static func _pos(ranges: Array, a: int) -> int:
	var pos := 0
	for r in ranges:
		if a >= int(r[0]) and a < int(r[1]):
			return pos + a - int(r[0])
		pos += int(r[1]) - int(r[0])
	return -1


## The frame's memory (`blocks`: the unpacked p1, p2, g): both fighters, the globals at their B03 addresses, the libc state.
func _frame_mem(cap: Dictionary, blocks: Array) -> AiBrain:
	var m := EeMem.new()
	for k in 2:
		m.add(int(cap.fighters[k]), BoutHarness.capture_fighter(blocks[k], cap.fighter_ranges))
	var gb: PackedByteArray = blocks[2]
	var gpos := 0
	for r in cap.global_ranges:
		var n := int(r[1]) - int(r[0])
		m.add(int(r[0]) + int(cap.data_shift), gb.slice(gpos, gpos + n))
		gpos += n
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	var ai := AiBrain.new(MotionVM.new(m))
	ai.map_globals()
	ai.set_fighters(int(cap.fighters[0]), int(cap.fighters[1]))
	ai.vm.rng.libc = m.u64(LIBC_A10 + int(cap.data_shift))
	return ai


func _blocks(fr: Dictionary) -> Array:
	return [_unz(fr.p1), _unz(fr.p2), _unz(fr.g)]


## The words of `size` bytes at `a` where the two memories differ (offsets from `a`).
static func _diff(x: EeMem, y: EeMem, a: int, size: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for o in range(0, size, 4):
		if x.u32(a + o) != y.u32(a + o):
			out.append(o)
	return out


func _report(what: String, d: PackedInt32Array, x: EeMem, y: EeMem, a: int) -> void:
	var s := PackedStringArray()
	for o in d.slice(0, 12):
		s.append("%x: port %x game %x" % [o, x.u32(a + o), y.u32(a + o)])
	check(d.is_empty(), "%s: %d words differ: %s" % [what, d.size(), ", ".join(s)])


func _capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	if cap.is_empty() or not cap.has("ai"):
		check(false, "%s: not a motion_capture.py --ai capture" % path)
		return
	var frames: Array = cap.frames
	var name := path.get_file()
	var seen := {"reset": 0, "missed": 0, "setup": 0, "mood": 0}
	var files := {}
	var ready_at := _pos(cap.fighter_ranges, READY)
	var mood_at := _pos(cap.global_ranges, AI_GLOBAL_A10 + AiBrain.BRAIN_SIZE * 0 + (AiBrain.BRAINS - AiBrain.AI_INDEX) + 0x161c)
	var prev := _blocks(frames[0])
	for i in range(1, frames.size()):
		var a: Dictionary = frames[i - 1]
		var z: Dictionary = frames[i]
		var cur := _blocks(z)
		var consecutive := int(z.counter) == int(a.counter) + 1 or int(z.counter) == 0
		var rose := []
		var fell := []
		for k in 2:
			var r0 := (prev[k] as PackedByteArray).decode_u32(ready_at)
			var r1 := (cur[k] as PackedByteArray).decode_u32(ready_at)
			if r0 == 0 and r1 == 1:
				rose.append(k)
			elif r0 == 1 and r1 == 0 and int(z.counter) == 0:
				fell.append(k)
		var mood := (prev[2] as PackedByteArray).decode_u32(mood_at) != (cur[2] as PackedByteArray).decode_u32(mood_at)
		if consecutive and (not rose.is_empty() or not fell.is_empty() or mood):
			var what := "%s frame %d" % [name, i]
			if not fell.is_empty():
				seen.missed += int(_check_reset(_frame_mem(cap, prev), _frame_mem(cap, cur), cap, fell, what))
				seen.reset += 1
			if not rose.is_empty():
				_check_setup(_frame_mem(cap, prev), _frame_mem(cap, cur), cap, z, rose, files, what)
				seen.setup += 1
			if mood:
				_check_mood(_frame_mem(cap, prev), _frame_mem(cap, cur), what)
				seen.mood += 1
		prev = cur
	print("%s: %d match resets (%d after a tick the capture missed), %d set-ups, %d mood seedings checked" % [name, seen.reset,
			seen.missed, seen.setup, seen.mood])
	captured.setup += seen.setup
	captured.mood += seen.mood


## FUN_00231700 for the fighters whose ready flag fell at a new bout's counter 0: the brains and the side objects.  When think's
## idle count, which the reset keeps, moved between the frames, the old bout ran a tick more than the capture holds (true): the
## reset then runs on the game's own words after it and must change none.
func _check_reset(before: AiBrain, after: AiBrain, cap: Dictionary, sides: Array, what: String) -> bool:
	var missed := sides.any(func(k: int) -> bool:
		var at := AiBrain.brain(k) + AiThink.B_IDLE
		return before.m.u32(at) != after.m.u32(at))
	if missed:
		for r in [[AiBrain.brain(0), AiBrain.BRAIN_SIZE], [AiBrain.brain(1), AiBrain.BRAIN_SIZE],
				[AiBrain.SIDES, AiBrain.MOVE_MEMORY - AiBrain.SIDES]]:
			for o in range(0, r[1], 4):
				before.m.w32(r[0] + o, after.m.u32(r[0] + o))
	for k in sides:
		before.match_reset(int(cap.fighters[k]))
	for k in sides:
		_report("%s match reset brain %d" % [what, k], _diff(before.m, after.m, AiBrain.brain(k), AiBrain.BRAIN_SIZE),
				before.m, after.m, AiBrain.brain(k))
	_report("%s match reset side objects" % what, _diff(before.m, after.m, AiBrain.SIDES, AiBrain.MOVE_MEMORY - AiBrain.SIDES),
			before.m, after.m, AiBrain.SIDES)
	return missed


## The load and set-up chain for the fighters whose ready flag came up, their command files at the captured addresses: the whole
## brain, the move memory, the side words, the ready flag and status value 0x1d.
func _check_setup(before: AiBrain, after: AiBrain, cap: Dictionary, z: Dictionary, sides: Array, files: Dictionary,
		what: String) -> void:
	var tables: Array = cap.tables[int(z.set)]
	for k in sides:
		var c: Dictionary = tables[k].cmd
		if not c.exact:
			check(false, "%s: P%d's command file was not matched" % [what, k + 1])
			return
		var slot := int(c.a1)
		if not files.has(slot):
			files[slot] = FileAccess.get_file_as_bytes("res://assets/ai/cmd_%04d.bin" % slot)
		var file: PackedByteArray = files[slot]
		if file.is_empty():
			check(false, "%s: res://assets/ai/cmd_%04d.bin missing (make import)" % [what, slot])
			return
		var f := int(cap.fighters[k])
		check(before.m.s16(f + AiBrain.F_RESOURCE) * 8 == slot, "%s: P%d's resource id x 8 = its a1 slot" % [what, k + 1])
		before.load(f, int(c.addr), file)
	for k in sides:
		var f := int(cap.fighters[k])
		_report("%s set-up brain %d" % [what, k], _diff(before.m, after.m, AiBrain.brain(k), AiBrain.BRAIN_SIZE),
				before.m, after.m, AiBrain.brain(k))
		check(before.m.u32(f + READY) == 1, "%s: P%d ready" % [what, k + 1])
		var v := f + 0x2574 + 2 * AiBrain.V_AI_INPUT
		check(before.m.u16(v) == after.m.u16(v), "%s: P%d status value 0x1d" % [what, k + 1])
	_report("%s set-up side words and move memory" % what, _diff(before.m, after.m, AiBrain.SIDE_FIGHTERS,
			AiBrain.SIDES_END - AiBrain.SIDE_FIGHTERS - 0x38), before.m, after.m, AiBrain.SIDE_FIGHTERS)


## The mood seeding at each round's fight start (phase 2, phase time 0): P1's four draws found among the libc draws after the previous frame's state, P2's
## the four right after them (FUN_0019f9c0 for P1, then P2); the five words of each brain as the game wrote them.
func _check_mood(before: AiBrain, after: AiBrain, what: String) -> void:
	var words := [0x161c, 0x1620, 0x1624, 0x1628, 0x162c]
	var found := -1
	var rng := before.vm.rng
	for k in MOOD_SEARCH:
		var s := rng.libc
		before.mood_seed(AiBrain.brain(0))
		var ok := true
		for o in words:
			ok = ok and before.m.u32(AiBrain.brain(0) + o) == after.m.u32(AiBrain.brain(0) + o)
		if ok:
			found = k
			break
		rng.libc = s
		rng.rand()
	check(found >= 0, "%s: P1's mood seeding not among %d draws after the frame's libc state" % [what, MOOD_SEARCH])
	if found < 0:
		return
	before.mood_seed(AiBrain.brain(1))
	for o in words:
		check(before.m.u32(AiBrain.brain(1) + o) == after.m.u32(AiBrain.brain(1) + o), "%s: P2's mood word %x right after P1's (port %x game %x)" % [
				what, o, before.m.u32(AiBrain.brain(1) + o), after.m.u32(AiBrain.brain(1) + o)])
	print("%s: mood seeding after %d other libc draws" % [what, found])
