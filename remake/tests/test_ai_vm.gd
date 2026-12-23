extends SceneTree
## Tests of remake/engine/ai_vm.gd (the computer players' command VM: its tokens, the INPUT pad, the sensors and the fighter
## queries; docs/07-fighter-state-and-move-system.md 1.1 .. 1.6) and of GameRng's AI rotation (FUN_0022c1c8) on hand-made
## command records, and with SC3_AI_CAPTURE=<absolute paths of tools/motion_capture.py --ai captures, comma-separated> and
## SC3_A5_DIR=<work/dvd/ex/a5> (the fighters' KH11 tables: the reserve wait reads the pending motion's record) against the game:
## each fight-phase frame (sc3_ai_think steps only in phase 2) where a brain's command runs, the brain, its side object, the pad
## words and the generators of frame k with the fighters of frame k + 1 (the motion step before the AI's in the tick), the level
## variable +0x884 of frame k + 1 (written outside the VM) and the tick's VSync counter (_tick_vsync), one sc3_ai_step, compared
## with frame k + 1: the VM's words, sensors and text, the side's pad stamp and last pad, the fighter's pad words.  A step off the
## game counts as equal when its RAND matches with libc moved on by some of the tick's own draws (other code draws first now and
## then), as think's (stage 6.4) when think started a command or the VM's words did not move; the rest must stay within
## OFF_FLOORS.  Think (engine/ai_think.gd, docs/07 1.8) on each frame of a ready AI side whose phase was 2 before and after the
## tick, on the same memory: the words it writes before its key scan (THINK_WORDS: the event table, the tactic, the mood, the
## situation bits and the opponent's motion words), the idle count when the game started no action, and the side's area copy,
## against frame k + 1; the situation keys are AiEvents', the area words AiArea's on the captured stage's polygon, the tactics do
## nothing (6.6).  A frame off counts as explained (_think_cause) when a tactic's update set +0x16c4 (6.6), when only a new mood's
## limit and tactic differ and the game's are one of its draws (other code of the tick drew the generators first), or when the
## capture read the brain before think ran or in the middle of it; a frame with words, key or action off that none of these
## explains counts as behind other draws when one generator moved on 1 .. DRAWN_SEARCH draws, or those of DRAWN_KNOWN, gives all
## of them; the rest must
## stay within THINK_FLOORS.  On the frames whose
## words are the game's, the key +0x1a24 and the action +0x151c think leaves must be the game's but where the port skipped a
## tactic's update (6.6: the update may end the action, think then chooses anew).  Where every thinking side's words before the
## key scan are the game's, the sides' whole AI steps with the ported tactics (_full_diff: both on one memory, as the game runs
## them) must give frame k + 1's brain and pad words wherever the actions that ran are ported, but behind other draws of the
## generators (up to DRAWN_SEARCH of one, or those of DRAWN_KNOWN).  Each fight tick, FUN_00242978 (AiEvents.tick:
## the flag timers and the move memory) on frame k's words and fighters (sc3_phase2_fight runs it before the fighters' tasks), on
## the phase's first tick after FUN_00242940 (AiEvents.reset), must give frame k + 1's words.  The command files are the viewer's
## (`make import`: res://assets/ai/cmd_NNNN.bin).  SC3_AI_VERBOSE=N prints the first N steps off the game, and the first N
## think, key and tick frames off.
##
##   SC3_AI_CAPTURE=$PWD/work/captures/ai_attract3.json SC3_A5_DIR=$PWD/work/dvd/ex/a5 \
##       godot --headless --path remake --script res://tests/test_ai_vm.gd

const CMD_AT := 0x1e00000
const KH11_AT := 0x1f00000
const VM_WORDS := [[0x81c, 0x8a0], [0x10ac, 0x110c], [0x1434, 0x14c4]]   # the brain words the VM step writes (text included)
const READY := 0x3de4
const INPUT_FLAG := 0x238e
const PAD_WORDS := [0x22d8, 0x22dc, 0x22e4]
const FULL_PAD_WORDS := [0x22d8, 0x22dc, 0x22e8, 0x22ec]
const DRAWN_GENERATORS := ["mt_int", "pm_int", "tt_int", "taus_int", "rand"]   # rand: the VM's RAND (libc)
const DRAWN_SEARCH := 48
const VBLANK := "vblank"                   # _full_diff's `drawn`: the tick's VSync counter moved on, no draw
# full-think frames behind more draws than _drawn_by searches, per capture (frame -> generator -> draws): one generator past
# DRAWN_SEARCH, or several at once (pairs up to 32 x 32 searched, or random offsets below 3000 around the one that gives the
# game's new wait `+0x14f4`, the generators not needed then dropped: too slow to repeat here).  Standard's ticks draw 800 ..
# 2900 words a generator around the AI's step; where several generators are listed, the offsets are one set that gives the
# game's state, not the only one: they are the idle wait's draws after the capture's read (docs/07 1.7).  ai_cervantes 826: MT was seeded anew between the frames; the seed 823 is the one whose
# words frame 826 holds, 1885 draws on, and the AI's draw is its 1883rd; 1080 the same with the seed 701, 1485 draws on and
# the 1482nd [C]; ai_rare2 972: frame 971's Park-Miller word was read after tick 972's draws (it is frame 972's, 3282 draws past
# frame 970's), and the AI's draw is the 1700th from frame 970's word, `pm_state` [C]
const DRAWN_KNOWN := {"ai_attract3.json": {611: {"tt_int": 55}, 649: {"taus_int": 49}, 1039: {"pm_int": 1361, "tt_int": 17},
		3152: {"pm_int": 3, "tt_int": 1}, 3386: {"pm_int": 1, "tt_int": 27}},
		"ai_standard1.json": {1282: {"mt_int": 1871}, 1711: {"pm_int": 242, "tt_int": 2670},
		2011: {"mt_int": 95, "taus_int": 2697}, 4773: {"mt_int": 608, "taus_int": 2474}, 4818: {"mt_int": 54},
		4901: {"mt_int": 2275, "pm_int": 1458, "tt_int": 644}, 5015: {"tt_int": 270}, 5135: {"taus_int": 350},
		5168: {"mt_int": 568, "pm_int": 1500}, 5289: {"mt_int": 174, "tt_int": 1258, "taus_int": 2024},
		5310: {"mt_int": 1106, "pm_int": 2663}, 5632: {"taus_int": 720, "tt_int": 4}, 5633: {"mt_int": 1088, "pm_int": 21},
		5681: {"tt_int": 2, "taus_int": 23}, 5755: {"pm_int": 546}, 5757: {"tt_int": 104}, 5804: {"mt_int": 695},
		5851: {"tt_int": 370}},
		"ai_training1.json": {167: {"pm_int": 394, "tt_int": 1104, "taus_int": 1704},
		228: {"mt_int": 1437, "pm_int": 2325, "taus_int": 1354}, 323: {"tt_int": 1902},
		742: {"tt_int": 1427, "taus_int": 2508}},
		"ai_training2.json": {192: {"mt_int": 1732, "pm_int": 898, "tt_int": 608},
		677: {"pm_int": 1636, "taus_int": 1454}, 707: {"tt_int": 591},
		745: {"mt_int": 2588, "pm_int": 403, "taus_int": 1511}, 797: {"tt_int": 159, "taus_int": 2640}},
		"ai_attract4.json": {218: {"mt_int": 230, "pm_int": 2}, 4068: {"tt_int": 649, "taus_int": 1},
		4767: {"pm_int": 1484, "tt_int": 16}},
		"ai_training3.json": {419: {"mt_int": 2, "pm_int": 1, "tt_int": 2},
		3546: {"mt_int": 24, "pm_int": 2, "tt_int": 17, "taus_int": 476}},
		"ai_astaroth.json": {328: {"mt_int": 18, "taus_int": 229}, 669: {"mt_int": 818, "taus_int": 818}},
		"ai_nightmare.json": {458: {"mt_int": 64, "tt_int": 4}, 486: {"mt_int": 1, "pm_int": 365, "tt_int": 1, "taus_int": 9},
		1235: {"mt_int": 147, "pm_int": 3, "tt_int": 21}},
		"ai_cervantes.json": {339: {"taus_int": 721}, 394: {"pm_int": 1877, "taus_int": 11}, 798: {"mt_int": 105, "pm_int": 3},
		826: {"mt_seed": 823, "mt_int": 1882}, 918: {"mt_int": 5, "taus_int": 1628}, 1022: {"tt_int": 1482},
		1080: {"mt_seed": 701, "mt_int": 1481, "pm_int": 1}, 1279: {"pm_int": 1904, "tt_int": 22}, 1307: {"taus_int": 2475}},
		"ai_hwang.json": {492: {"pm_int": 146, "tt_int": 11, "taus_int": 17}},
		"ai_rare1.json": {429: {"tt_int": 22, "taus_int": 3}, 1137: {"pm_int": 2, "tt_int": 6}, 1372: {"tt_int": 5, "taus_int": 1},
		3123: {"mt_int": 42, "pm_int": 38}, 5850: {"tt_int": 1, "taus_int": 1}},
		"ai_rare2.json": {213: {"tt_int": 1220, "taus_int": 10}, 218: {"tt_int": 7, "taus_int": 1243},
		299: {"mt_int": 15, "taus_int": 1913}, 882: {"tt_int": 1, "taus_int": 2}, 883: {"mt_int": 6, "tt_int": 372},
		972: {"pm_state": 1292753744, "pm_int": 1699}, 1170: {"tt_int": 15, "taus_int": 1}, 1171: {"tt_int": 229, "taus_int": 11},
		1227: {"mt_int": 2, "tt_int": 5}}}
# full-think frames read torn, per capture; those of the captures on disk are checked to be reads inside a tick (_inside_tick, docs/07
# 1.7), what each holds follows from the words: ai_standard1 945 and 1126 were read inside the pick (the candidate list half
# filtered, +0x80c 93 / 16 after FUN_00233f80 / FUN_00243140, 0 / 3 of its float draws made; frame 1127 holds the port's wait);
# 1142 / 1143 the VM's words half written (frame 1142 read mid-tick, as in OFF_FLOORS); 5758 starts from frame 5757's taus88 words read torn (the third word one
# step past the other two): from the consistent state it equals the game (taus word 407, pm 7); ai_training1 110 holds the pad
# frame 111's step wrote, 367 .. 370 were read inside the tick (367: think's idle count moved but not the action's time, frame
# 368 holds the new action the port starts; 369 / 370 from the VM's words so read)
# ai_training2 107 / 108, 195 / 196 and 207 / 208: frames read inside the tick (the action's time +0x1520 stands still, then
# moves by 2; 107's idle count moved without it)
# ai_training3 115 / 116: 115 read inside the VM's first step (its text half written; behind 2009 TT800 draws all but the text
# equals the game); 166 / 167: 166 read inside the tactic's start (its request word +0x15f0 and state +0x1548 are not yet those
# of the pad 0x1040, which frame 167 holds without a press: the tick of 166 had written it)
# the scripted bouts of the special keys: frames read inside think or the update, the frame after each holding the rest
# (ai_astaroth 183, 194, 196, 231, ai_nightmare 291, 514, 701, ai_cervantes 226, 262, 608, 913, 1052, ai_hwang 182, 248,
# ai_xianghua 236): the action's time or its counters stand still and then move by 2, the VM's text is half written, or the
# pad is not yet the request's (ai_nightmare 701, ai_hwang 248: all but the pad equals the game behind 17 TT800 draws);
# ai_astaroth 196 equals the game but for the counters +0x1574 .. +0x157c behind pm 1, tt 1506 and taus 2 draws
# ai_rare1 277 / 278 (P1's VM text half written, P2's action time stands still, then moves by 2), 408 / 409 (the request +0x15f0
# without its pad, the state +0x1548 not yet the one frame 409 holds), 1383 / 1384 (the counter +0x1594 not yet drawn: frame 1384
# holds the port's 7 less one), 1429 / 1430 (frame 1430 holds the direction and state the port has a frame before), 1432 / 1433 (1432
# read between two actions of one tick: the port goes on from its 0x41 to the 0x24 that frame 1433 names as the last one)
# ai_ability3 279 / 280 (read inside the pick: the candidate list half filtered), 339 (the state +0x1524 and the pad not yet those of
# frame 340), 430 / 431 (the action's time stands still, then moves by 2)
# ai_rare2 1481 / 1482 (1481 read inside the VM's step: its text cleared, not yet written) and 3223 / 3224 (3223 read before the
# update: the counter +0x157c stands still, then moves by 2)
const TORN_KNOWN := {"ai_standard1.json": [945, 1126, 1142, 1143, 5758], "ai_training1.json": [110, 367, 369, 370],
		"ai_training2.json": [107, 108, 195, 196, 207, 208], "ai_training3.json": [115, 116, 166, 167],
		"ai_astaroth.json": [183, 184, 194, 195, 196, 197, 231, 232], "ai_nightmare.json": [291, 292, 514, 515, 701, 702],
		"ai_cervantes.json": [226, 227, 262, 608, 913, 1052, 1053], "ai_hwang.json": [182, 183, 248], "ai_xianghua.json": [236, 237],
		"ai_rare1.json": [277, 278, 408, 409, 1383, 1384, 1429, 1430, 1432, 1433],
		"ai_ability3.json": [279, 280, 339, 430, 431], "ai_rare2.json": [1481, 1482, 3223, 3224]}
# the brain words the tactic's update counts: a frame read between think's words and the update keeps frame k's values, and the
# next frame then holds two updates
const UPDATE_WORDS := [AiThink.B_TIME, AiTactics.B_GATE_OUT]
const FIGHT_PHASE := 2
const SCRIPT_AI := 0xffff                  # pad_script.py's AI_PAD
const DUMMY_AT := 0x50                      # the dummy object in a side object ...
const DUMMY_POINTER := 0xc0                 # ... and the pointer to it
# dummy frames off the game only in RANDOM GUARD's draw (D_DRAW), per capture: the idle wait goes on drawing the generators after the
# capture has read them (docs/07 1.7); none on an --exact capture
const DRAW_FLOORS := {"ai_training1.json": 75, "ai_training2.json": 120, "ai_training3.json": 62}
# steps off the game that neither a libc position nor think explains, per capture: ai_attract3 frame 2913 P1 (the side's last
# pad and stamp equal, the fighter's pad words +0x22d8 / dc / e4 zero: read inside the next tick, whose sc3_fighter_task_1st had
# cleared them, its input gate off), ai_standard1 frame 1143 P2 (frame 1142 read mid-tick: its text "ATK:power=25003 yarare=45" is
# ATK's sprintf half written over ATB's), ai_training1 369 / 370 / 383 / 3479 (frames read inside the tick, as TORN_KNOWN's:
# 382 / 3479 hold the action's time of the frame before), ai_training2 196 (read inside the tick as TORN_KNOWN's: the VM's
# text half written), ai_attract4 44 / 47 / 50 (the frames before them were read before P2's AI step: the action's time stands
# still, then moves by 2), ai_training3 116 (from frame 115's half-written words, TORN_KNOWN), ai_cervantes 608 / 1053 and
# ai_nightmare 515 (the frames before them read inside the VM's step: its text half written), ai_rare1 277, 294, 1405, 1503 (both
# sides) and 1524 (277 read inside P1's step; the frames before the others read before the step: the action's time stands still,
# then moves by two steps), ai_rare2 191 (both sides), 200, 204 and 224 (as ai_rare1's others) and 1481 / 1482 (TORN_KNOWN's)
const OFF_FLOORS := {"ai_attract3.json": 1, "ai_standard1.json": 1, "ai_training1.json": 4, "ai_training2.json": 1,
		"ai_attract4.json": 3, "ai_training3.json": 1, "ai_cervantes.json": 2, "ai_nightmare.json": 1, "ai_rare1.json": 6,
		"ai_rare2.json": 7}
const FRAME_STATE := 0x39954d              # A10 data, s8: 0xff / 0xfe once the tick is over, the VSync handler counts it to 0
const IDLE_VSYNC := 0x3db688               # the VSync counter of the idle wait's last re-seeding (FUN_00155520)
const LIBC_SEARCH := 4000                  # libc draws counted in a tick (other code draws ~600 .. 1300 a tick)
# the brain words think writes before its key scan: the area values and distances, the event table, the tactic, the mood's
# count, mood, limit, ratios, clock bounds, mean and deviation, the situation bits, the opponent's motion flags and words
const THINK_WORDS := [0x18, 0x1c, 0x20, 0x24, 0x28, 0x160c, 0x1610, 0x1614, 0x1618, 0x161c, 0x1620, 0x1624, 0x1628, 0x162c, 0x1630, 0x1638, 0x163c, 0x16a0,
		0x16c4, 0x171c, 0x1720, 0x1724]
# think frames off the game, per capture: ai_rare1 1608 (frame 1607 read before think: over the polls 1606 .. 1609 the idle count
# and the action's time move as far as the phase clock, 8, but by 2 where the clock moves by 3 and by 2 where it moves by 1); ai_rare2 200 and 224 the same (frames 199 and 223 read before think)
const THINK_FLOORS := {"ai_rare1.json": 1, "ai_rare2.json": 2}
const MOOD_DRAWN := [0x28, 0x160c, 0x1618] # a new mood's drawn words: its tactic's event table, the tactic, the limit
const TACTIC_SET := 0x16c4                 # the tactic updates FUN_00247cd0 / 7eb8 / 9c68, FUN_0024ae48 / bfa8 / cca0 / e4c8 set it too
const TICK_WORDS := AiBrain.MOVE_MEMORY + AiEvents.MOVES_LAST_23 + 8 - AiEvents.TIMERS   # FUN_00242978's words from TIMERS on

var failures := 0


func _init() -> void:
	_tokens()
	_if_and_rand()
	_odd_tokens()
	_reserve_wait()
	_driven_wait()
	_pad()
	_sensors()
	_rotation()
	_missing_files()
	for path in OS.get_environment("SC3_AI_CAPTURE").split(",", false):
		_capture(path)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Think as the capture check runs it: the tactics neither start nor update (6.6); `updated` counts the updates it skipped.
class Replay extends AiThink:
	var updated := 0

	func tactic_start(_b: int, _action: int) -> void:
		pass

	func tactic_update(_b: int, _action: int) -> int:
		updated += 1
		return 0


## A bout's memory (AiBrain's globals, the frame counters at 60 Hz) with two AI fighters facing each other.
func _machine() -> AiVm:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.wf(MotionVM.g(MotionVM.G_TICK), 1.0)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.alloc(MotionVM.g(0x423a40), 0x400)
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	var ai := AiBrain.new(MotionVM.new(m))
	ai.map_globals()
	ai.set_fighters(MotionVM.P1, MotionVM.P2)
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		m.w8(f + MotionVM.F_SLOT, k)
		m.w32(f + MotionVM.F_OPP, [MotionVM.P2, MotionVM.P1][k])
		m.w16(f + AiBrain.F_RESOURCE, k + 1)
		m.w32(f + AiBrain.F_TYPE, 2)
		m.w16(f + AiVm.F_PENDING, 0xffff)
	return AiVm.new(ai)


## A command file whose section 0 is `tokens` (one command, "cmd_00_TEST"), loaded for P1 and started: bound, running, pc 0.
func _command(v: AiVm, tokens: Array) -> int:
	var s0 := PackedByteArray()
	s0.resize(tokens.size() * 4)
	for i in tokens.size():
		s0.encode_u32(4 * i, int(tokens[i]) & 0xffffffff)
	var s1 := PackedByteArray()
	s1.resize(8 + 0x30)
	s1.encode_u32(0, 1)
	s1.encode_u32(8 + 0x20, 0)
	var name := "cmd_00_TEST".to_ascii_buffer()
	for i in name.size():
		s1[8 + i] = name[i]
	var empty := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	var sections := [s0, s1, empty, empty, empty, PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]), empty]
	var file := PackedByteArray()
	file.resize(0x30)
	file.encode_u32(0, 7)
	var off := 0x30
	for i in sections.size():
		file.encode_u32(4 + 4 * i, off)
		file.append_array(sections[i])
		off += (sections[i] as PackedByteArray).size()
	file.encode_u32(4 + 4 * 7, off)
	var b := AiBrain.brain(0)
	v.ai.load(MotionVM.P1, CMD_AT, file)
	v.m.w32(b + AiVm.B_BOUND, 1)             # FUN_00233d88 at the command's start (FUN_00244b80)
	v.select(b, 0)
	v.run(b)
	return b


func _text(v: AiVm, b: int) -> PackedByteArray:
	var t := PackedByteArray()
	for i in AiVm.TEXT_SIZE:
		t.append(v.m.u8(b + AiVm.B_TEXT + i))
	return t


func _text_is(v: AiVm, b: int, parts: Array) -> bool:
	var want := PackedByteArray()
	for p in parts:
		want.append_array((p as String).to_ascii_buffer())
		want.append(0)
	var have := _text(v, b)
	return have.slice(0, want.size()) == want


## ID, START, ATB, ATK and the first INPUT in one step (the header tokens run again at once); the INPUT's pad for its frames, the
## IF on the level variable, the next INPUT, END; the text buffer as the game leaves it (the ATB / ATK texts covered, the last
## INPUT's text under "end!").
func _tokens() -> void:
	for level in [3, 1]:
		var v := _machine()
		var m := v.m
		var b := _command(v, [0x80000, 0x50001, 0x40001, 0x20003, 0x40002, 14, 1800, 10, 0x70281,
				0x10441, 3, 0x50002, 0x60001, 0x6000c, 2, 3, 0x50005, 0, 0x10001, 2, 0x50005, 0])
		m.w32(b + AiVm.B_LEVEL_VAR, level)
		var f := MotionVM.P1
		m.w32(MotionVM.g(AiVm.VSYNC), 100)
		check(v.step(b) == 0 and m.u32(b + AiVm.B_PC) == 10 and m.u32(b + AiVm.B_STATE) == 1, "the header and the first INPUT in one step (pc %d)" % m.u32(b + AiVm.B_PC))
		check(m.u32(b + AiVm.B_STARTED) == 1 and m.u32(b + AiVm.B_COMBO) == 0x20003 and m.u32(b + AiVm.B_ATK) == 14
				and m.u32(b + AiVm.B_ATK + 12) == 0x70281, "START, ATB and ATK's words")
		check(m.u32(f + AiVm.F_PAD) == 0x600 and m.u32(f + AiVm.F_PRESS) == 0x600 and m.f32(b + AiVm.B_FRAMES) == 2.0,
				"INPUT _W_6_A: pad 0x600, pressed, 2 frames left")
		check(_text_is(v, b, ["_W_6_A time=  3.0"]) and _text(v, b)[18] == 0, "the INPUT's text over a cleared buffer")
		m.w32(MotionVM.g(AiVm.VSYNC), 101)
		v.step(b)
		check(m.u32(f + AiVm.F_PRESS) == 0 and m.u32(f + AiVm.F_PAD) == 0x600, "held: no press on the next frame")
		m.w32(MotionVM.g(AiVm.VSYNC), 102)
		v.step(b)
		check(m.u32(b + AiVm.B_STATE) == 0 and m.u32(b + AiVm.B_PC) == 11, "the INPUT's frames run out: the next token")
		m.w32(MotionVM.g(AiVm.VSYNC), 103)
		var r := v.step(b)
		if level == 3:
			check(r == 0 and m.u32(b + AiVm.B_PC) == 19 and m.u32(f + AiVm.F_PAD) == 0 and m.u32(f + AiVm.F_RELEASE) == 0x600,
					"IF level 3 > 2 jumps to the W INPUT (pc %d), the pad released" % m.u32(b + AiVm.B_PC))
			check(_text_is(v, b, ["_W time=  2.0"]), "the W INPUT's text")
			m.w32(MotionVM.g(AiVm.VSYNC), 104)
			v.step(b)
			m.w32(MotionVM.g(AiVm.VSYNC), 105)
			r = v.step(b)
			check(r == 1 and m.u32(b + AiVm.B_RUN) == 0 and m.u32(b + AiVm.B_DONE) == 1 and m.u32(b + AiVm.B_PC) == 0,
					"END: the step returns 1, stopped, pc 0")
			check(_text_is(v, b, ["end!", "me=  2.0"]), "\"end!\" over the INPUT's text (the game's residue)")
			check(v.step(b) == 0, "a stopped command steps no more")
		else:
			check(r == 1 and m.u32(b + AiVm.B_PC) == 0 and m.u32(b + AiVm.B_RUN) == 0, "IF level 1 > 2 falls through to END")
			check(_text_is(v, b, ["end!", "060001 393228 2->3"]), "\"end!\" over the IF's text")


## IF on the distance (value x 0.001) and on the bearing's bit, a sensor condition (it clears the sensors), GOTO, RAND on the
## libc draw, REVERSE, CALC.
func _if_and_rand() -> void:
	var v := _machine()
	var m := v.m
	var f := MotionVM.P1
	var o := MotionVM.P2
	# 0 IF dist >= 1.5 -> 6 | 6 IF sector bit 2 (the value's tag bits dropped) -> 12 | 12 IF sensor 0xe -> 18 | 18 GOTO -> 21 |
	# 21 REVERSE (the run ends) | 22 CALC | 27 RAND 50 -> 32 END, else 30 INPUT
	var b := _command(v, [0x50002, 0x60002, 0x6000d, 1500, 2, 0x50005,
			0x50002, 0x60005, 0x6000e, 0x70004, 2, 0x50005,
			0x50002, 0x60008, 0, 0, 2, 0x50005,
			0x50003, 2, 0x50005,
			0x50007, 0x50004, 1, 2, 3, 4, 0x50006, 50, 3, 0x10001, 1, 0x50005, 0])
	m.wf(f + AiVm.F_DIST, 1.5)
	m.wf(f + AiVm.F_BEARING, -0.25)          # x = 0.25: sector 2
	m.w8(f + MotionVM.F_FLAGS + 0x22, 1)      # sensor 0xe: own flag 0x22, the opponent without flag 3
	v.step(b)
	check(m.u32(b + AiVm.S_SECTOR) == 0 and m.u32(b + AiVm.S_DIST) == 0 and m.u32(b + AiVm.B_PC) == 22
			and m.u32(b + AiVm.B_REVERSE) == 1, "IF dist >= 1.5, IF sector bit 2, IF sensor 0xe (clears the sensors), GOTO, REVERSE (pc %d)" % m.u32(b + AiVm.B_PC))
	check(m.u32(b + AiVm.B_GOTO) == 2, "GOTO's offset")
	check(_text_is(v, b, ["_REVERSE"]), "REVERSE's text")
	v.step(b)
	check(m.u32(b + AiVm.B_CALC) == 2 and m.u32(b + AiVm.B_CALC + 0x18) == 1 and m.u32(b + AiVm.B_CALC + 0x10) == 3
			and m.u32(b + AiVm.B_CALC + 0x14) == 4 and m.u32(b + AiVm.B_PC) == 27, "CALC's four words, no run again (pc %d)" % m.u32(b + AiVm.B_PC))
	check(_text_is(v, b, ["calc : 00000002= 00000003 00000001 00000004"]), "CALC's text")
	var probe := GameRng.new()
	var seen := {}
	for seed in range(1, 13):
		m.w32(b + AiVm.B_PC, 27)
		m.w32(b + AiVm.B_RUN, 1)
		m.w32(b + AiVm.B_DONE, 0)
		m.w32(b + AiVm.B_STATE, 0)
		v.vm.rng.srand(seed)
		probe.srand(seed)
		var jump := int(StageAnim.chop(probe.libc_float() * 100.0)) < 50
		seen[jump] = true
		var r := v.step(b)
		check(r == int(jump) and v.vm.rng.libc == probe.libc and m.u32(b + AiVm.B_PC) == (0 if jump else 32),
				"RAND 50 on seed %d: %s" % [seed, "END" if jump else "the INPUT"])
	check(seen.size() == 2, "the seeds draw both RAND outcomes")
	# the bit test writes the value back without its tag bits 16..18
	b = _command(v, [0x50002, 0x60005, 0x6000e, 0x70004, 2, 0x50005, 0x50005, 0])
	v.step(b)
	check(m.u32(b + AiVm.B_IF + 12) == 4 and m.u32(b + AiVm.B_DONE) == 1 and m.u32(b + AiVm.B_PC) == 0,
			"the bit test drops the value's tag bits (0x70004 -> 4) and jumps to the END")
	m.w8(o + MotionVM.F_FLAGS + 3, 1)
	check(v.query(b, f, 0xe) == 0, "sensor 0xe: not while the opponent has flag 3")


## An unknown token's error text (the step passes it), the ID token, RESERVE_NOWAIT passing a word, an endless class-4 token cut.
func _odd_tokens() -> void:
	var v := _machine()
	var m := v.m
	var b := _command(v, [5, 0x40004, 0x12345, 0x10001, 2, 0x50005])
	v.step(b)
	check(_text_is(v, b, ["ERROR COMMAND!(00000005)"]) and m.u32(b + AiVm.B_PC) == 1, "an unknown token: its text, passed")
	v.step(b)
	check(m.u32(b + AiVm.B_RESERVE) == 1 and m.u32(b + AiVm.B_PC) == 4 and m.u32(b + AiVm.B_STATE) == 1,
			"RESERVE_NOWAIT passes the next word, then the INPUT (pc %d)" % m.u32(b + AiVm.B_PC))
	# a GOTO out of the record (as Yun-seong's cmd_0208 word 2763): the word read there is no token, its gap names the
	# command, and the step wraps the pc to 0
	var g := _machine()
	var j := _command(g, [0x50003, 100, 0x50005, 0])
	g.step(j)
	check(g.ai.unknown == {AiVm.PAST_RECORD % 101: 1} and g.m.u32(j + AiVm.B_PC) == 0,
			"a jump past the record: its own gap, the pc back at 0 (%s, pc %d)" % [g.ai.unknown, g.m.u32(j + AiVm.B_PC)])
	var w := _machine()
	var c := _command(w, [0x40003, 0x50005])
	w.step(c)
	check(w.ai.unknown.get("command loop without end", 0) == 1, "an endless class-4 token is cut and logged")
	# regression: ATB's operands running to the end of the memory (no later token) stop the scan there, logged; before, the
	# port read 0 past the region for ever
	var u := _machine()
	var at := 0x1d00000
	u.m.alloc(at, 12)
	for i in 3:
		u.m.w32(at + 4 * i, [0x40001, 0x20003, 5][i])
	var bu := AiBrain.brain(0)
	u.m.w32(bu + AiVm.B_FIGHTER, MotionVM.P1)
	u.vm_step(bu, at, 3)
	check(u.ai.unknown.get("ATB without a next token", 0) == 1 and u.m.u32(bu + AiVm.B_COMBO) == 0x20003
			and _text_is(u, bu, ["ATB:combo=20003 yarare=5"]) and u.m.u32(bu + AiVm.B_PC) == 0,
			"ATB at the memory's end: the scan stops, the last operand printed, logged")


## RESERVE_WAIT (the default) holds the record while the fighter's pending motion is an attack: the pad less the guard bit goes
## on; status value 9 without flag 0xf stops the command.
func _reserve_wait() -> void:
	var v := _machine()
	var m := v.m
	var f := MotionVM.P1
	var b := _command(v, [0x10041, 5, 0x50005])
	m.alloc(KH11_AT, 0x400)
	m.w32(f + MotionVM.F_KH11, KH11_AT)
	m.w16(KH11_AT + 0x18 + 4 * 1, 2)           # bank 1 starts at record 2
	m.w16(f + AiVm.F_PENDING, 0x1001)          # bank 1, record 1 -> record 3
	m.w32(KH11_AT + 0x28 + 3 * 0x40 + AiVm.R_ATTACK, 7)
	m.w32(b + AiVm.B_PAD, 0x640)
	v.step(b)
	check(m.u32(b + AiVm.B_PC) == 0 and m.u32(b + AiVm.B_PAD) == 0x600 and m.u32(f + AiVm.F_PAD) == 0x600,
			"a pending attack holds the record, the pad goes on without the guard bit")
	m.w32(KH11_AT + 0x28 + 3 * 0x40 + AiVm.R_ATTACK, -1)
	v.step(b)
	check(m.u32(b + AiVm.B_PC) == 1 and m.u32(f + AiVm.F_PAD) == 0x400, "without an attack the INPUT runs (pad 0x400)")
	m.w16(f + MotionVM.F_VALUES + 2 * 9, 1)
	m.w32(b + AiVm.B_HELD, 1)
	check(v.step(b) == 0 and m.u32(b + AiVm.B_RUN) == 0 and m.u32(b + AiVm.B_HELD) == 0, "status value 9 stops the command")


## A driven command that ended (`+0x10b0` 2) waits on the undriven step: a countdown from sc3_ai_rand(16) + 5 in the listed
## motions, else channel 1's clock against its frames less script register 5.
func _driven_wait() -> void:
	var v := _machine()
	var m := v.m
	var f := MotionVM.P1
	var b := _command(v, [0x50005, 0])
	m.w32(b + AiVm.B_DRIVEN, 1)
	check(v.step(b) == 1 and m.u32(b + AiVm.B_RUN) == 0, "a driven command's END")
	check(v.step(b) == 1 and m.u32(b + AiVm.B_RUN) == 2, "the next driven step leaves it waiting (2)")
	m.w32(b + AiVm.B_DRIVEN, 0)
	m.w16(f + MotionVM.F_VALUES + 2 * 3, 8)
	v.vm.rng.seed_all(0x123)
	var probe := GameRng.new()
	probe.seed_all(0x123)
	var n := probe.ai_rand(16) + 5
	v.step(b)
	check(m.s32(b + AiVm.B_WAIT) == n and m.u32(b + AiVm.B_RUN) == 2, "the countdown from sc3_ai_rand(16) + 5 (%d)" % n)
	for i in n - 1:
		v.step(b)
	check(m.u32(b + AiVm.B_RUN) == 2, "still waiting one frame before the end")
	v.step(b)
	check(m.u32(b + AiVm.B_RUN) == 0 and m.s32(b + AiVm.B_WAIT) == 0, "the countdown ends the wait")
	m.w32(b + AiVm.B_RUN, 2)
	m.w16(f + MotionVM.F_VALUES + 2 * 3, 7)
	m.wf(f + AiVm.F_CH1 + 0x10, 30.0)
	m.w16(MotionVM.g(MotionVM.G_REGS) + 2 * AiVm.REG_FRAME, 4)
	m.wf(f + AiVm.F_CH1_CLOCK, 24.0)
	v.step(b)
	check(m.u32(b + AiVm.B_RUN) == 2, "clock 24 < 30 - 4 - 1")
	m.wf(f + AiVm.F_CH1_CLOCK, 25.0)
	v.step(b)
	check(m.u32(b + AiVm.B_RUN) == 0, "clock 25 reaches 30 - 4 - 1")
	m.w32(b + AiVm.B_RUN, 2)
	m.w8(f + MotionVM.F_FLAGS + 0x1c, 1)
	v.step(b)
	check(m.u32(b + AiVm.B_RUN) == 2, "flag 0x1c holds the wait")


## sc3_set_fighter_pad: presses and releases against the side's last pad, a stale stamp clears it, a second pad in one frame
## starts from the frame before.
func _pad() -> void:
	var v := _machine()
	var m := v.m
	var f := MotionVM.P2
	var o := AiBrain.side_object(1)
	m.w32(MotionVM.g(AiVm.VSYNC), 100)
	m.w32(o + 4, 99)
	m.w32(o + 8, 0x200)
	v.set_fighter_pad(o, f, 0x600)
	check(m.u32(f + AiVm.F_PAD) == 0x600 and m.u32(f + AiVm.F_PRESS) == 0x400 and m.u32(f + AiVm.F_RELEASE) == 0
			and m.u32(o + 4) == 100 and m.u32(o + 8) == 0x600, "the side's stamp at +4 x side, the edges against the last pad")
	v.set_fighter_pad(o, f, 0x100)
	check(m.u32(f + AiVm.F_PRESS) == 0x100 and m.u32(f + AiVm.F_RELEASE) == 0x200, "a second pad in the frame: edges against 0x200")
	m.w32(MotionVM.g(AiVm.VSYNC), 150)
	v.set_fighter_pad(o, f, 0x100)
	check(m.u32(f + AiVm.F_PRESS) == 0x100 and m.u32(f + AiVm.F_RELEASE) == 0, "a stale stamp: the last pad cleared")
	check(m.u32(AiBrain.side_object(0)) == 0, "side 1 leaves side 0's stamp alone")


## The fighter queries as decoded from the listing (docs/07 1.6) and the bearing's sectors.
func _sensors() -> void:
	var v := _machine()
	var m := v.m
	var f := MotionVM.P1
	var o := MotionVM.P2
	var b := AiBrain.brain(0)
	var vals := func(v0: int, v1: int) -> void:
		m.w16(f + MotionVM.F_VALUES, v0)
		m.w16(f + MotionVM.F_VALUES + 2, v1)
	vals.call(1, 0)
	check(v.query(b, f, 1) == 1 and v.query(b, f, 3) == 1 and v.query(b, f, 2) == 0, "value 0 1: sensors 1 and 3")
	vals.call(1, 4)
	check(v.query(b, f, 1) == 0 and v.query(b, f, 3) == 0, "value 1 4 clears sensors 1 and 3")
	vals.call(3, 0)
	check(v.query(b, f, 2) == 1 and v.query(b, f, 3) == 1 and v.query(b, f, 1) == 0, "value 0 3: sensors 2 and 3")
	for p in [[4, 2], [5, 4], [9, 5], [0x25, 6], [0x26, 7]]:
		vals.call(p[1], 0)
		check(v.query(b, f, p[0]) == 1, "sensor %x: value 0 = %d" % p)
	check(v.query(b, f, 0) == 1 and v.query(b, f, 0x21) == 0 and v.query(b, f, 0x2f) == 0, "sensors 0, 0x21, 0x2f")
	m.w8(f + MotionVM.F_FLAGS + 0x1b, 1)
	check(v.query(b, f, 0xb) == 0, "sensor 0xb wants flag 0 too")
	m.w8(f + MotionVM.F_FLAGS, 1)
	check(v.query(b, f, 0xb) == 1, "sensor 0xb: flags 0x1b and 0")
	# the attack record (+0x3b5c): id +0x4e, flags +0x32, window +0x36 / +0x38
	var a := KH11_AT
	m.alloc(a, 0x100)
	m.w32(f + MotionVM.F_ATTACK, a)
	for p in [[0x05, 1, 0], [0x15, 0, 1], [0x25, 1, 0], [0x35, 0, 1], [0x45, 0, 0], [0x1025, 1, 0]]:
		m.w16(a + AiVm.A_ID, p[0])
		check(v.query(b, f, 0xf) == p[1] and v.query(b, f, 0x10) == p[2], "attack id %x: sensors 0xf / 0x10" % p[0])
	for p in [[0x41, [0x15, 0x17]], [0x6f, [0x16, 0x17]], [0x7f, [0x16, 0x17, 0x1d]], [0x13, [0x18]],
			[0x24, [0x19]], [0x1b, [0x16, 0x17, 0x1e]], [0x81, [0x1a, 0x1b]], [0x83, [0x1a, 0x1b, 0x1c]]]:
		m.w16(a + AiVm.A_FLAGS, p[0])
		for idx in [0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e]:
			check(v.query(b, f, idx) == int((p[1] as Array).has(idx)), "attack flags %x: sensor %x" % [p[0], idx])
	m.w16(a + AiVm.A_FIRST, 10)
	m.w16(a + AiVm.A_LAST, 14)
	m.w8(f + MotionVM.F_FLAGS + 0x21, 1)
	for p in [[3.0, 1], [4.5, 1], [5.0, 1], [15.0, 0]]:
		m.wf(f + AiVm.F_CH1_CLOCK, p[0])
		check(v.query(b, f, 0xd) == p[1], "sensor 0xd at clock %.1f" % p[0])
	m.w8(f + MotionVM.F_FLAGS + 0x21, 0)
	m.wf(f + AiVm.F_CH1_CLOCK, 3.0)
	check(v.query(b, f, 0xd) == 0, "sensor 0xd before the lead: flag 0x21")
	m.wf(f + AiVm.F_CH1_CLOCK, 4.5)
	check(v.query(b, f, 0xd) == 1, "sensor 0xd within 6 frames of the window")
	# hit classes
	m.w8(f + MotionVM.F_FLAGS + 0x22, 1)
	for c in range(0, 11):
		m.w32(o + AiVm.F_CLASS, c)
		m.w32(f + AiVm.F_CLASS, c)
		check(v.query(b, f, 0x11) == int(c >= 9 or c in [0, 1, 2, 7]) and v.query(b, f, 0x13) == int(c in [3, 4, 5, 6, 8]),
				"hit class %d: sensors 0x11 / 0x13" % c)
	# 0x1f / 0x20: the flags & 0x5b, the previous value 0x13 with +0x3bb6 / +0x3bb8, status value 0x16
	m.w16(a + AiVm.A_FLAGS, 0x5f)             # & 0x5b = 0x5b: not listed
	m.w8(f + AiVm.F_PREV13, 0)
	m.w16(f + MotionVM.F_VALUES + 2 * 0x16, 0)
	check(v.query(b, f, 0x1f) == 0 and v.query(b, f, 0x20) == 0, "sensors 0x1f / 0x20 off")
	m.w16(a + AiVm.A_FLAGS, 0x47)             # & 0x5b = 0x43
	check(v.query(b, f, 0x1f) == 1 and v.query(b, f, 0x20) == 0, "flags 0x47: sensor 0x1f, so not 0x20")
	m.w16(a + AiVm.A_FLAGS, 0x5f)
	m.w8(f + AiVm.F_PREV13, 4)
	m.w16(f + AiVm.F_3BB6, 2)
	check(v.query(b, f, 0x1f) == 1, "sensor 0x1f: previous value 0x13 4 with +0x3bb6 2")
	m.w16(f + AiVm.F_3BB6, 0)
	m.w16(f + AiVm.F_3BB8, 1)
	check(v.query(b, f, 0x1f) == 0 and v.query(b, f, 0x20) == 1, "sensor 0x20: previous 4 with +0x3bb8 1")
	m.w8(f + AiVm.F_PREV13, 5)
	check(v.query(b, f, 0x20) == 0, "sensor 0x20: previous 5 wants +0x3bb8 >= 2")
	m.w16(f + MotionVM.F_VALUES + 2 * 0x16, 1)
	check(v.query(b, f, 0x20) == 1, "sensor 0x20: status value 0x16 1")
	m.w16(f + MotionVM.F_VALUES + 2 * 0x16, 2)
	check(v.query(b, f, 0x1f) == 1, "sensor 0x1f: status value 0x16 2")
	m.w32(f + MotionVM.F_ATTACK, 0)
	check(v.query(b, f, 0x1f) == 0, "sensor 0x1f needs an attack record")
	# value 3 (the motion class) of the brain's own fighter for 0x2a, of f for 0x2b .. 0x2e
	m.w32(b + AiVm.B_FIGHTER, f)
	for p in [[6, 1], [7, 0], [0x23, 0], [0x25, 1], [0x78, 1], [0x79, 0], [2, 0]]:
		m.w16(f + MotionVM.F_VALUES + 6, p[0])
		check(v.query(b, o, 0x2a) == p[1], "sensor 0x2a: the brain's fighter in motion class %x" % p[0])
	m.w16(f + MotionVM.F_VALUES + 6, 0x22)
	check(v.query(b, f, 0x2c) == 1 and v.query(b, f, 0x2b) == 0, "sensors 0x2b / 0x2c")
	for p in [[0.0, 0], [0.03, 0], [-0.03, 0], [0.25, 6], [-0.25, 2], [-0.5, 4], [0.9, 1], [-0.07, 1]]:
		m.wf(f + AiVm.F_BEARING, p[0])
		check(v.sector(f) == p[1], "bearing %.2f: sector %d (got %d)" % [p[0], p[1], v.sector(f)])


## FUN_0022c1c8 and sc3_ai_rand each rotate their own counter over Park-Miller, TT800, taus88 and MT; read_state takes the
## states from memory.
func _rotation() -> void:
	var r := GameRng.new()
	r.seed_all(0x345)
	var p := GameRng.new()
	p.seed_all(0x345)
	var want := [p.pm_float(), p.tt_float(), p.taus_float(), p.mt_float(), p.pm_float()]
	var ok := true
	for i in 5:
		ok = ok and r.ai_float() == want[i]
	check(ok and r.ai_float_turn == 1 and r.ai_turn == 0, "FUN_0022c1c8: PM, TT800, taus88, MT, PM on its own counter")
	var m := EeMem.new()
	m.alloc(AiBrain.AI_INDEX, 8)
	m.w32(AiBrain.AI_INDEX, 2)
	m.w32(AiBrain.AI_INDEX + 4, 3)
	m.alloc(MotionVM.g(GameRng.AT_LIBC), 8)
	m.w64(MotionVM.g(GameRng.AT_LIBC), 0x123456789)
	m.alloc(MotionVM.g(GameRng.AT_PM), 4)
	m.w32(MotionVM.g(GameRng.AT_PM), 77)
	var s := GameRng.new()
	s.read_state(m)
	check(s.ai_float_turn == 2 and s.ai_turn == 3 and s.libc == 0x123456789 and s.pm == 77 and s.tti == GameRng.TT_N,
			"read_state: the indices, libc and PM read, TT800 (not mapped) kept")


## Regression: a capture frame whose files are missing (here the KH11 table) is "missing" for the tick check and [] for think,
## never "equal" (before, _tick_diff returned [] and the frame counted as equal either way).
func _missing_files() -> void:
	var cap := {"fighter_ranges": [], "fighters": [MotionVM.P1, MotionVM.P2], "data_shift": -0x600, "global_ranges": []}
	var table := {"kh11": [KH11_AT, 9999], "cmd": {"exact": true, "a1": 0, "addr": CMD_AT}}
	var frame := [PackedByteArray(), PackedByteArray(), PackedByteArray()]
	var files := {"k9999": PackedByteArray()}
	for before in [true, false]:
		check(_tick_diff(cap, frame, frame, [table, table], files, "", before, false) == PackedStringArray(["missing"]),
				"a tick without its files is missing, not equal (before %s)" % before)
	check(_think_diff(cap, frame, frame, [table, table], files, "", 0).is_empty(), "think without its files compares nothing")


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


func _chunk0(path: String) -> PackedByteArray:
	var b := FileAccess.get_file_as_bytes(path)
	return b.slice(b.decode_u32(4), b.decode_u32(8)) if b.size() >= 12 else PackedByteArray()


## Frame k + 1's memory (the fighters, the globals at their B03 addresses) with frame k's brains, side objects, pad words and
## generator states, the bout's KH11 tables and command files; null when a file is missing.
func _step_mem(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String) -> AiVm:
	var m := EeMem.new()
	for k in 2:
		var f := BoutHarness.capture_fighter(cur[k], cap.fighter_ranges)
		var was := BoutHarness.capture_fighter(prev[k], cap.fighter_ranges)
		for o in PAD_WORDS:
			f.encode_u32(o, was.decode_u32(o))
		m.add(int(cap.fighters[k]), f)
	var shift := int(cap.data_shift)
	var gb: PackedByteArray = cur[2]
	var gprev: PackedByteArray = prev[2]
	var gpos := 0
	for r in cap.global_ranges:
		var n := int(r[1]) - int(r[0])
		var at := int(r[0]) + shift
		var blk := gb.slice(gpos, gpos + n)
		for side in 2:                           # frame k's brain and side object
			for span in [[AiBrain.brain(side), AiBrain.BRAIN_SIZE], [AiBrain.side_object(side), AiBrain.SIDE_SIZE]]:
				var lo: int = maxi(at, span[0]) - at
				var hi: int = mini(at + n, span[0] + span[1]) - at
				if lo < hi:
					blk = blk.slice(0, lo) + gprev.slice(gpos + lo, gpos + hi) + blk.slice(hi)
		m.add(at, blk)
		gpos += n
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	for k in 2:
		var t: Dictionary = tables[k]
		var key := "k%d" % int(t.kh11[1])
		if not files.has(key):
			files[key] = _chunk0("%s/%04d.bin" % [a5, int(t.kh11[1])])
		if (files[key] as PackedByteArray).is_empty():
			return null
		if not m.has(int(t.kh11[0])):
			m.add(int(t.kh11[0]), files[key])
		var c: Dictionary = t.cmd
		if not c.exact:
			return null
		if not m.has(int(c.addr)):
			var file := BoutHarness.command_file(c, files)
			if file.is_empty():
				return null
			m.add(int(c.addr), file)
	m.w32(MotionVM.g(AiVm.VSYNC), _tick_vsync(cap, gprev, gb) if prev.size() < 4 else gprev.decode_u32(_pos(cap.global_ranges, AiVm.VSYNC)))
	if not m.has(AiBrain.FIGHTERS):
		m.alloc(AiBrain.FIGHTERS, 8)
	var ai := AiBrain.new(MotionVM.new(m))
	ai.set_fighters(int(cap.fighters[0]), int(cap.fighters[1]))
	var v := AiVm.new(ai)
	# the generators as frame k left them: the AI draws before the rest of tick k + 1 (the capture holds their states after it)
	v.vm.rng.read_state(_globals_mem(cap, gprev))
	return v


## The captured globals `g` at their B03 addresses.
static func _globals_mem(cap: Dictionary, g: PackedByteArray) -> EeMem:
	var m := EeMem.new()
	var gpos := 0
	for r in cap.global_ranges:
		var n := int(r[1]) - int(r[0])
		m.add(int(r[0]) + int(cap.data_shift), g.slice(gpos, gpos + n))
		gpos += n
	return m


## Frame k (`prev`) as side k's AI step of the next tick found it, in a capture of motion_capture.py --exact: its globals with the
## generators' states and the VSync counter of that step's own snapshot `snap` (`rng1` / `rng2` of frame k + 1, `rng_ranges` back
## to back); a fourth element marks it.
func _at_step(cap: Dictionary, prev: Array, snap: String) -> Array:
	var words := _unz(snap)
	var g: PackedByteArray = (prev[2] as PackedByteArray).duplicate()
	var from := 0
	for r in cap.rng_ranges:
		var at := _pos(cap.global_ranges, int(r[0]) - int(cap.data_shift))
		for o in range(0, int(r[1]) - int(r[0]), 4):
			g.encode_u32(at + o, words.decode_u32(from + o))
		from += int(r[1]) - int(r[0])
	return [prev[0], prev[1], g, true]


## Whether the globals `g` were read inside a tick: sc3_frame neither waited for its frame time (the idle wait FUN_00155520 stores
## the VSync counter) nor for the VSync behind it (the frame state below 0).  tools/motion_capture.py keeps no such frame since
## 2026-12-23 (`tick_done`).
static func _inside_tick(cap: Dictionary, g: PackedByteArray) -> bool:
	return (g.decode_s8(_pos(cap.global_ranges, FRAME_STATE)) >= 0
			and g.decode_u32(_pos(cap.global_ranges, IDLE_VSYNC)) != g.decode_u32(_pos(cap.global_ranges, AiVm.VSYNC)))


## The generators whose states differ.
static func _rng_diff(port: GameRng, game: GameRng) -> PackedStringArray:
	var out := PackedStringArray()
	for w in ["libc", "mti", "mt", "pm", "tti", "tt", "taus", "mrg", "ai_turn", "ai_float_turn"]:
		if port.get(w) != game.get(w):
			out.append("generator %s off after the side before" % w)
	return out


## The bytes of `size` at `a` where the two memories differ (offsets from `a`, by word).
static func _diff(x: EeMem, y: EeMem, a: int, size: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for o in range(0, size, 4):
		if x.u32(a + o) != y.u32(a + o):
			out.append(o)
	return out


## Think's work in the tick (stage 6.4) that explains a step off the game on side k: "think_start" when it started a command
## (FUN_00244b80: another index, or the game's pc on its command's first word, which a step always leaves), "think_same" when
## the game's VM words did not move (think held the step back, or started the same command again and its first step ended
## where the last one had: the frame stamp tells only that a pad call ran), else "".
static func _think_kind(gp: PackedByteArray, gc: PackedByteArray, k: int, brain_at: int, want: AiVm) -> String:
	var bp := brain_at + k * AiBrain.BRAIN_SIZE
	var b := AiBrain.brain(k)
	var first := want.m.u16(want.m.u32(b + AiVm.B_COMMANDS) + want.m.u32(b + AiVm.B_CMD) * 0x30 + 2)
	if gc.decode_u32(bp + AiVm.B_CMD) != gp.decode_u32(bp + AiVm.B_CMD) or (gc.decode_u32(bp + AiVm.B_PC) == first
			and gc.decode_u32(bp + AiVm.B_DONE) == 0):
		return "think_start"
	for span in VM_WORDS:
		for o in range(span[0], span[1], 4):
			if gc.decode_u32(bp + o) != gp.decode_u32(bp + o):
				return ""
	return "think_same"


## The VSync counter tick k + 1 ran on.  The capture reads the counter 0 or 1 vblank after the tick (ai_attract3: always 1,
## ai_standard1: mostly 0): the tick's value is the frame stamp a side's pad call wrote in it (sc3_set_fighter_pad: both sides
## step in the same tick), else the counter less one (no pad call to check against then).
static func _tick_vsync(cap: Dictionary, gp: PackedByteArray, gc: PackedByteArray) -> int:
	var stamp := _pad_stamp(cap, gp, gc)
	return stamp if stamp >= 0 else gc.decode_u32(_pos(cap.global_ranges, AiVm.VSYNC)) - 1


## The frame stamp a side's pad call wrote in tick k + 1, -1 when none did.
static func _pad_stamp(cap: Dictionary, gp: PackedByteArray, gc: PackedByteArray) -> int:
	var at := _pos(cap.global_ranges, AiBrain.SIDES - int(cap.data_shift))
	for k in 2:
		var stamp := at + k * AiBrain.SIDE_SIZE + k * 4
		if gc.decode_u32(stamp) != gp.decode_u32(stamp):
			return gc.decode_u32(stamp)
	return -1


## The libc draws from frame k's seed to frame k + 1's (the tick's own draws; 0 when more than LIBC_SEARCH).
static func _libc_draws(gp: PackedByteArray, gc: PackedByteArray, at: int) -> int:
	var r := GameRng.new()
	r.libc = gp.decode_u64(at)
	var goal := gc.decode_u64(at)
	for n in LIBC_SEARCH:
		if r.libc == goal:
			return n
		r.rand()
	return 0


## Side k's step on frame k + 1's memory against the game: [] when equal, else ["libc" when the step drew libc, "-" otherwise,
## the differences...].  `draws` >= 0 moves libc on that many draws first.  The level variable +0x884 is the game's of frame k + 1
## (FUN_0022c918 writes it outside the VM: the attract's levels by phase time, think's corrections).
func _step_diff(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String, want: AiVm, k: int,
		draws: int) -> PackedStringArray:
	var v := _step_mem(cap, prev, cur, tables, files, a5)
	var b := AiBrain.brain(k)
	v.m.w32(b + AiVm.B_LEVEL_VAR, want.m.u32(b + AiVm.B_LEVEL_VAR))
	for n in maxi(draws, 0):
		v.vm.rng.rand()
	var libc := v.vm.rng.libc
	v.step(b)
	var d := PackedStringArray()
	for span in VM_WORDS:
		for o in _diff(v.m, want.m, b + span[0], span[1] - span[0]):
			d.append("b+%x port %x game %x" % [span[0] + o, v.m.u32(b + span[0] + o), want.m.u32(b + span[0] + o)])
	var so := AiBrain.side_object(k)
	for o in _diff(v.m, want.m, so, 0xc):
		d.append("side+%x port %x game %x" % [o, v.m.u32(so + o), want.m.u32(so + o)])
	var f := int(cap.fighters[k])
	for o in PAD_WORDS:
		if v.m.u32(f + o) != want.m.u32(f + o):
			d.append("f+%x port %x game %x" % [o, v.m.u32(f + o), want.m.u32(f + o)])
	if not d.is_empty():
		d.insert(0, "libc" if v.vm.rng.libc != libc else "-")
	return d


## Side k's think (FUN_00231650's clear and sc3_ai_think) on frame k + 1's memory with frame k's brain, its area copy and
## generators, against the game's frame k + 1: THINK_WORDS, the idle count +0x1528 when the game's is not 0 (no start), the area
## copy FUN_00242110; [differences, key differences], each [] when equal, the differences led by "drawn" when only a new mood's
## MOOD_DRAWN words differ and the game's are a draw of that mood: the limit 300 .. 599, a tactic of its list, the tactic's event
## table; [] when a file is missing (_step_mem: nothing compared).
func _think_diff(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String,
		k: int, drawn := {}) -> Array:
	var v := _step_mem(cap, prev, cur, tables, files, a5)
	var d := PackedStringArray()
	if v == null:
		return []
	_draw_first(v, drawn)
	var b := AiBrain.brain(k)
	var shift := int(cap.data_shift)
	var gp: PackedByteArray = prev[2]
	var gc: PackedByteArray = cur[2]
	var bat := _pos(cap.global_ranges, b - shift)
	var h := AiBrain.SIDE_FIGHTERS + k * AiBrain.SIDE_FIGHTER_SIZE
	var hat := _pos(cap.global_ranges, h - shift)
	for i in 4:
		v.m.w32(h + 4 + 4 * i, gp.decode_u32(hat + 4 + 4 * i))
	var t := Replay.new(v)
	t.map_globals()
	AiArea.build(v.m, AiArea.key_of(v.vm))
	t.clear(b)
	t.think(b)
	var words := []
	for o in THINK_WORDS:
		if v.m.u32(b + o) != gc.decode_u32(bat + o):
			d.append("b+%x port %x game %x" % [o, v.m.u32(b + o), gc.decode_u32(bat + o)])
			words.append(o)
	var idle := gc.decode_u32(bat + AiThink.B_IDLE)
	if idle != 0 and v.m.u32(b + AiThink.B_IDLE) != idle:
		d.append("b+%x port %x game %x" % [AiThink.B_IDLE, v.m.u32(b + AiThink.B_IDLE), idle])
	for i in 4:
		if v.m.u32(h + 4 + 4 * i) != gc.decode_u32(hat + 4 + 4 * i):
			d.append("side fighter +%x port %x game %x" % [4 + 4 * i, v.m.u32(h + 4 + 4 * i), gc.decode_u32(hat + 4 + 4 * i)])
	var mood := gc.decode_u32(bat + AiThink.B_MOOD)
	var tactic := gc.decode_u32(bat + AiBrain.B_TACTIC)
	var limit := gc.decode_u32(bat + AiThink.B_MOOD_LIMIT)
	if (not words.is_empty() and words.size() == d.size() and words.all(func(o: int) -> bool: return o in MOOD_DRAWN)
			and mood > 0 and mood < AiThink.MOOD_TACTICS.size() and tactic in AiThink.MOOD_TACTICS[mood]
			and limit >= AiThink.MOOD_FRAMES and limit < 2 * AiThink.MOOD_FRAMES
			and gc.decode_u32(bat + AiBrain.B_EVENTS) == v.ai.chunk(v.m.u32(b + AiBrain.B_TACTICS), tactic - 1)):
		d.insert(0, "drawn")
	var keys := PackedStringArray()
	for w in [[AiBrain.B_KEY, "key"], [AiThink.B_ACTION, "action"]]:
		if v.m.u16(b + w[0]) != gc.decode_u16(bat + w[0]):
			keys.append("%s port %x game %x" % [w[1], v.m.u16(b + w[0]), gc.decode_u16(bat + w[0])])
	if not keys.is_empty():
		keys.insert(0, "update" if t.updated > 0 else "-")
	return [d, keys]


## FUN_00242978 (the flag timers and the move memory, AiEvents.tick) on frame k's words with the fighters of frame k (`before`:
## the tick runs before the fighters' update) or k + 1 and the tick's VSync, on the phase's first tick (`first`) after FUN_00242940
## (AiEvents.reset), against frame k + 1: [] when equal, ["vblank"] when equal with the VSync counter as captured (no pad stamp
## tells the tick's VSync, and the capture may read the counter in the tick's own vblank: _tick_vsync), ["missing"] when a file
## is missing (_step_mem: nothing compared), else the differences, led by "idle" when the game's words did not move (the phase's
## start delay).
func _tick_diff(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String, before: bool,
		first: bool) -> PackedStringArray:
	var d := PackedStringArray()
	var v := _step_mem(cap, prev, prev if before else cur, tables, files, a5)
	if v == null:
		return PackedStringArray(["missing"])
	var gp: PackedByteArray = prev[2]
	var gc: PackedByteArray = cur[2]
	var at := _pos(cap.global_ranges, AiEvents.TIMERS - int(cap.data_shift))
	var stamp := _pad_stamp(cap, gp, gc)
	var lags := [0] if stamp >= 0 or first else [0, 1]
	var vsync := stamp if stamp >= 0 else gc.decode_u32(_pos(cap.global_ranges, AiVm.VSYNC)) - 1
	for lag in lags:
		for o in range(0, TICK_WORDS, 4):
			v.m.w32(AiEvents.TIMERS + o, gp.decode_u32(at + o))
		v.m.w32(MotionVM.g(AiVm.VSYNC), vsync + lag)
		if first:
			AiEvents.reset(v.ai)
		AiEvents.tick(v.ai)                          # the first tick runs it too, after the reset
		var e := PackedStringArray()
		for o in range(0, TICK_WORDS, 4):
			if v.m.u32(AiEvents.TIMERS + o) != gc.decode_u32(at + o):
				e.append("+%x port %x game %x" % [o, v.m.u32(AiEvents.TIMERS + o), gc.decode_u32(at + o)])
		if e.is_empty():
			return PackedStringArray() if lag == 0 else PackedStringArray(["vblank"])
		if lag == 0:
			d = e
	if gp.slice(at, at + TICK_WORDS) == gc.slice(at, at + TICK_WORDS):
		d.insert(0, "idle")
	return d


## Think with the ported tactics (6.6): FUN_00231650's steps of the thinking sides, P1 first, on frame k + 1's memory with
## frame k's brains, area copies, pad words and generators, against the game's frame k + 1.  The fighter task before the step
## decodes the pad word of frame k into the button words +0x22e8 / +0x22ec (FighterMotion's read_pad); the levels +0x884,
## +0x15fc and +0x1604 are the game's (the attract's schedule writes them outside think).  Per side {"skip": action} when an
## action not ported ran, else {"diff", "action"}; {} when a file is missing.  `steps`: each side's frame k as its own step found it
## (_at_step): the generators the first side leaves must be the ones the second starts from.
func _full_diff(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String,
		sides: Array, drawn := {}, steps := []) -> Dictionary:
	var v := _step_mem(cap, prev, cur, tables, files, a5)
	if v == null:
		return {}
	_draw_first(v, drawn)
	var gp: PackedByteArray = prev[2]
	var gc: PackedByteArray = cur[2]
	var shift := int(cap.data_shift)
	for k in 2:
		var f := int(cap.fighters[k])
		var was := BoutHarness.capture_fighter(prev[k], cap.fighter_ranges)
		for o in FULL_PAD_WORDS:
			v.m.w32(f + o, was.decode_u32(o))
		var ctrl := was.decode_u32(0x2318)
		v.m.w32(f + 0x22e8, MotionVM.decode_buttons(ctrl, was.decode_u8(0x22c2), was.decode_u32(0x22d8)))
		v.m.w32(f + 0x22ec, MotionVM.decode_buttons(ctrl, was.decode_u8(0x22c2), was.decode_u32(0x22dc)))
		var h := AiBrain.SIDE_FIGHTERS + k * AiBrain.SIDE_FIGHTER_SIZE
		var hat := _pos(cap.global_ranges, h - shift)
		for i in 4:
			v.m.w32(h + 4 + 4 * i, gp.decode_u32(hat + 4 + 4 * i))
		var b := AiBrain.brain(k)
		var bat := _pos(cap.global_ranges, b - shift)
		for o in [AiVm.B_LEVEL_VAR, AiBrain.B_LEVEL, AiBrain.B_LEVEL2]:
			v.m.w32(b + o, gc.decode_u32(bat + o))
	var t := AiThink.new(v)
	t.map_globals()
	AiArea.build(v.m, AiArea.key_of(v.vm))
	var out := {}
	for k in sides:
		var b := AiBrain.brain(k)
		var f := int(cap.fighters[k])
		var before := v.ai.unknown.duplicate()
		var d := PackedStringArray()
		if not steps.is_empty():
			var own := GameRng.new()
			own.read_state(_globals_mem(cap, steps[k][2]))
			d = _rng_diff(v.vm.rng, own)
			v.vm.rng.read_state(_globals_mem(cap, steps[k][2]))
		t.step(f)
		var skip := ""
		for name in v.ai.unknown:
			if (name as String).begins_with("tactic ") and v.ai.unknown[name] != before.get(name, 0):
				skip = name
		if skip != "":
			out[k] = {"skip": skip}
			continue
		var bat := _pos(cap.global_ranges, b - shift)
		var now := BoutHarness.capture_fighter(cur[k], cap.fighter_ranges)
		for o in range(0, AiBrain.BRAIN_SIZE, 4):
			if v.m.u32(b + o) != gc.decode_u32(bat + o):
				d.append("b+%x port %x game %x (was %x)" % [o, v.m.u32(b + o), gc.decode_u32(bat + o), gp.decode_u32(bat + o)])
		for o in FULL_PAD_WORDS:
			if v.m.u32(f + o) != now.decode_u32(o):
				d.append("f+%x port %x game %x" % [o, v.m.u32(f + o), now.decode_u32(o)])
		out[k] = {"diff": d, "action": gc.decode_u16(bat + AiThink.B_ACTION)}
	return out


## Side k's training dummy (control types 5 / 0x60, AiDummy) against the game's frame k + 1: [] when equal, ["idle"] when the
## game ran no step (its pad stamp and words unmoved), ["missing"] without the frame's files.  Before it in the tick the training
## task draws sc3_ai_rand once in RANDOM GUARD while no combo runs (FUN_002f9bf0; the combo word is not captured): the game's
## AI turn counter tells whether it did, the tick's draws being the task's (0 / 1) and the dummy's.
func _dummy_diff(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String, k: int,
		reset: bool) -> PackedStringArray:
	var first := _dummy_run(cap, prev, cur, tables, files, a5, k, reset, 0)
	if first[1] < 0:
		return first[0]
	var at := _pos(cap.global_ranges, GameRng.AT_AI_TURNS + 4 - int(cap.data_shift))   # sc3_ai_rand's counter
	var advanced: int = (cur[2] as PackedByteArray).decode_u32(at) - (prev[2] as PackedByteArray).decode_u32(at)
	var before: int = (advanced - int(first[1])) & 3
	if before > 1:
		return PackedStringArray(["%d draws before the dummy" % before])
	return first[0] if before == 0 else _dummy_run(cap, prev, cur, tables, files, a5, k, reset, before)[0]


## One run of _dummy_diff on frame k + 1's memory with frame k's side object (the dummy at +0x50), pad words and generators
## moved on `before` draws of sc3_ai_rand, `reset` first the mode change's input reset (FUN_00237b18): [differences, the
## draws of the dummy's step, -1 when it did not run].  The tick's VSync is the dummy's pad stamp when it wrote one.
func _dummy_run(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String, k: int,
		reset: bool, before: int) -> Array:
	var v := _step_mem(cap, prev, cur, tables, files, a5)
	if v == null:
		return [PackedStringArray(["missing"]), -1]
	var gp: PackedByteArray = prev[2]
	var gc: PackedByteArray = cur[2]
	var so := AiBrain.side_object(k)
	var at := _pos(cap.global_ranges, so - int(cap.data_shift))
	var stamp := at + DUMMY_AT + k * 4
	var ran := gc.decode_u32(stamp) != gp.decode_u32(stamp)
	if ran:
		v.m.w32(MotionVM.g(AiVm.VSYNC), gc.decode_u32(stamp))
	var f := int(cap.fighters[k])
	var was := BoutHarness.capture_fighter(prev[k], cap.fighter_ranges)
	var now := BoutHarness.capture_fighter(cur[k], cap.fighter_ranges)
	if not ran and PAD_WORDS.all(func(o: int) -> bool: return now.decode_u32(o) == was.decode_u32(o)):
		return [PackedStringArray(["idle"]), -1]
	if reset:
		v.ai.input_reset(k)
	for n in before:
		v.vm.rng.ai_rand(2)
	var turn := v.vm.rng.ai_turn
	var d := v.m.u32(so + DUMMY_POINTER)
	var out := PackedStringArray()
	if not AiDummy.step(v, d):
		out.append("table 0x%x" % v.m.u32(d + AiDummy.D_TABLE))
	for o in range(DUMMY_AT, DUMMY_POINTER + 4, 4):
		if v.m.u32(so + o) != gc.decode_u32(at + o):
			out.append("side+%x port %x game %x (was %x)" % [o, v.m.u32(so + o), gc.decode_u32(at + o), gp.decode_u32(at + o)])
	for o in PAD_WORDS:
		if v.m.u32(f + o) != now.decode_u32(o):
			out.append("f+%x port %x game %x" % [o, v.m.u32(f + o), now.decode_u32(o)])
	return [out, (v.vm.rng.ai_turn - turn) & 3]


## Side k's probes (AiTactics.probe_edges) against the brain's words the game's frame k + 1 left.
func _probe_diff(cap: Dictionary, prev: Array, cur: Array, tables: Array, files: Dictionary, a5: String, k: int) -> PackedStringArray:
	var v := _step_mem(cap, prev, cur, tables, files, a5)
	if v == null:
		return PackedStringArray(["missing files"])
	var t := AiThink.new(v)
	t.map_globals()
	AiArea.build(v.m, AiArea.key_of(v.vm))
	var b := AiBrain.brain(k)
	v.m.w32(b + AiTactics.B_PROBED, 0)
	AiTactics.probe_edges(t, b)
	var gc: PackedByteArray = cur[2]
	var bat := _pos(cap.global_ranges, b - int(cap.data_shift))
	var words := range(AiTactics.B_PROBES, AiTactics.B_PROBES + 0x20, 4)
	words.append(AiTactics.B_SAFE)
	var out := PackedStringArray()
	for o in words:
		if v.m.u32(b + o) != gc.decode_u32(bat + o):
			out.append("b+%x port %x game %x" % [o, v.m.u32(b + o), gc.decode_u32(bat + o)])
	return out


## Whether a full step differs only in the update's counted words (UPDATE_WORDS) as a frame read between think's words and the
## update does: the game's words are frame k's, or (`late`, the frame after such a one) past the port's.
static func _update_only(cap: Dictionary, prev: Array, cur: Array, k: int, d: PackedStringArray, late: bool) -> bool:
	var bat := _pos(cap.global_ranges, AiBrain.brain(k) - int(cap.data_shift))
	var gp: PackedByteArray = prev[2]
	var gc: PackedByteArray = cur[2]
	for line in d:
		if not line.begins_with("b+"):
			return false
		var o := line.substr(2, line.find(" ") - 2).hex_to_int()
		if not o in UPDATE_WORDS or (not late and gc.decode_u32(bat + o) != gp.decode_u32(bat + o)):
			return false
	return not d.is_empty()


## Other code drew these generators first: {generator: draws}; "mt_seed" gives the seed sc3_frame's waiting loop put into MT19937
## between the frames (docs/03 4.1), "mt_int" then counts from it.
static func _draw_first(v: AiVm, drawn: Dictionary) -> void:
	if drawn.has("mt_seed"):
		v.vm.rng.mt_seed(drawn.mt_seed)
	if drawn.has("pm_state"):
		v.vm.rng.pm = drawn.pm_state
	for g in drawn:
		if g == "mt_seed" or g == "pm_state":
			continue
		if g == VBLANK:
			var at := MotionVM.g(AiVm.VSYNC)
			v.m.w32(at, v.m.u32(at) + int(drawn[g]))
			continue
		for n in drawn[g]:
			v.vm.rng.call(g)


## The generator that explains a comparison off the game: with it moved on 1 .. DRAWN_SEARCH draws first (other code of the
## tick drew it before think) `equal` ({generator: draws} -> bool) holds; "" when none does.
static func _drawn_by(equal: Callable) -> String:
	for g in DRAWN_GENERATORS:
		for n in range(1, DRAWN_SEARCH + 1):
			if equal.call({g: n}):
				return "%s x %d" % [g, n]
	return ""


## Side `k`'s pad in fight frame `time` of set `at` comes from a pad script (tools/pad_script.py; `pads`: per scenario its sets and both
## tables, SCRIPT_AI the frames left to the AI): its AI does not run.
static func _scripted(cap: Dictionary, at: int, k: int, time: int) -> bool:
	for p in cap.get("pads", []):
		var table: Array = p.tables[k]
		if at >= int(p.sets[0]) and at <= int(p.sets[1]) and time >= 0 and time < table.size() and int(table[time]) != SCRIPT_AI:
			return true
	return false


## Think's words, idle count and side words equal to the game, and its key and action too or after a tactic's update
## (_think_diff).
static func _think_equal(both: Array) -> bool:
	return (not both.is_empty() and (both[0] as PackedStringArray).is_empty()
			and ((both[1] as PackedStringArray).is_empty() or both[1][0] == "update"))


## Side k's full step (_full_diff) equal to the game.
static func _full_equal(res: Dictionary, k: int) -> bool:
	var r: Dictionary = res.get(k, {})
	return r.has("diff") and (r.diff as PackedStringArray).is_empty()


## Why a think frame is off the game when the port explains it, "" else: "tactic" when the only difference is +0x16c4 that a
## tactic's update set (stage 6.6); "drawn" (_think_diff); "early" when the capture read the brain before think ran (its idle
## count and, in the mood modes (`moods`), mood count as frame k left them) or the frame after it (`early`: the last frame was
## read early); "mid" when it read frame k in the middle of think (between its idle count and the action's start: frame
## k + 1's action is new, frame k's in its history, the idle count 1), or frame k + 1 itself there: only the idle count off, one
## step on, the action and its time still frame k's (every update moves the time), and the frame after (`gn`, empty without one)
## holds the new action at idle count 1.
static func _think_cause(gp: PackedByteArray, gc: PackedByteArray, gn: PackedByteArray, bat: int, d: PackedStringArray, early: bool,
		moods: bool) -> String:
	if d[0] == "drawn":
		return "drawn"
	if d.size() == 1 and d[0].begins_with("b+%x port 0 game 1" % TACTIC_SET):
		return "tactic"
	var idle := gc.decode_u32(bat + AiThink.B_IDLE)
	if early or (idle != 0 and idle == gp.decode_u32(bat + AiThink.B_IDLE) and (not moods
			or gc.decode_u32(bat + AiThink.B_MOOD_COUNT) == gp.decode_u32(bat + AiThink.B_MOOD_COUNT))):
		return "early"
	if (idle == 1 and gc.decode_u16(bat + AiThink.B_ACTION) != gp.decode_u16(bat + AiThink.B_ACTION)
			and gc.decode_u16(bat + AiThink.B_HISTORY) == gp.decode_u16(bat + AiThink.B_ACTION)):
		return "mid"
	var action := gc.decode_u16(bat + AiThink.B_ACTION)
	if (d.size() == 1 and d[0].begins_with("b+%x port 0 " % AiThink.B_IDLE) and not gn.is_empty()
			and idle == gp.decode_u32(bat + AiThink.B_IDLE) + 1 and action == gp.decode_u16(bat + AiThink.B_ACTION)
			and gc.decode_u32(bat + AiThink.B_TIME) == gp.decode_u32(bat + AiThink.B_TIME)
			and gn.decode_u32(bat + AiThink.B_IDLE) == 1 and gn.decode_u16(bat + AiThink.B_ACTION) != action
			and gn.decode_u16(bat + AiThink.B_HISTORY) == action):
		return "mid"
	return ""


func _capture(path: String) -> void:
	var a5 := OS.get_environment("SC3_A5_DIR")
	if a5 == "":
		print("capture check skipped (SC3_A5_DIR not set)")
		return
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	if cap.is_empty() or not cap.has("ai"):
		check(false, "%s: not a motion_capture.py --ai capture" % path)
		return
	var verbose := int(OS.get_environment("SC3_AI_VERBOSE")) if OS.get_environment("SC3_AI_VERBOSE") != "" else 0
	var frames: Array = cap.frames
	var name := path.get_file()
	var ready_at := _pos(cap.fighter_ranges, READY)
	var input_at := _pos(cap.fighter_ranges, INPUT_FLAG)
	var type_at := _pos(cap.fighter_ranges, AiBrain.F_TYPE)
	var run_at := _pos(cap.global_ranges, AiBrain.AI_INDEX - int(cap.data_shift)) + AiBrain.BRAINS - AiBrain.AI_INDEX + AiVm.B_RUN
	var phase_at := _pos(cap.global_ranges, RoundFlow.G_PHASE)
	var mode_at := _pos(cap.global_ranges, HitReact.G_MODE_ID)
	var files := {}
	var stats := {"steps": 0, "equal": 0, "libc": 0, "libc_max": 0, "think_start": 0, "think_same": 0, "think_pad": 0,
			"missing": 0}
	var thinks := {"frames": 0, "equal": 0, "behind": 0, "drawn": 0, "tactic": 0, "early": 0, "mid": 0, "off": 0, "seeded": 0,
			"missing": 0}
	var think_shown := 0
	var keyed := {"frames": 0, "equal": 0, "update": 0, "off": 0}
	var full := {"frames": 0, "equal": 0, "vblank": 0, "drawn": 0, "early": 0, "torn": 0, "skipped": 0, "skips": {}, "tactics": {}}
	var full_early := [false, false]           # the side's last full frame read before its update
	var probes := {"frames": 0, "equal": 0}
	var dummies := {"frames": 0, "equal": 0, "drawn": 0, "reset": 0, "idle": 0, "off": 0, "types": {}, "pads": {}}
	var full_shown := 0
	var key_shown := 0
	var ticks := {"frames": 0, "reset": 0, "both": 0, "before": 0, "vblank": 0, "after": 0, "idle": 0, "off": 0, "missing": 0}
	var time_at := _pos(cap.global_ranges, BattleRules.G_PHASE_TIME)
	var tick_shown := 0
	var early := [false, false]                # the side's last think frame read before think ran
	var brain_at := _pos(cap.global_ranges, AiBrain.BRAINS - int(cap.data_shift))
	var libc_at := _pos(cap.global_ranges, GameRng.AT_LIBC)
	var shown := 0
	var exact: bool = cap.has("rng_ranges")    # each AI step's own generators: nothing may be explained by other draws or a torn read
	var unseen := 0                            # a thinking side without its snapshot
	var prev := [_unz(frames[0].p1), _unz(frames[0].p2), _unz(frames[0].g)]
	for i in range(1, frames.size()):
		var a: Dictionary = frames[i - 1]
		var z: Dictionary = frames[i]
		var cur := [_unz(z.p1), _unz(z.p2), _unz(z.g)]
		var torn := not exact and (_inside_tick(cap, prev[2]) or _inside_tick(cap, cur[2]))
		var steps := [prev, prev]
		for k in 2:
			if exact and z.has("rng%d" % (k + 1)):
				steps[k] = _at_step(cap, prev, z["rng%d" % (k + 1)])
		# the training dummies' steps: any phase, with the status flag 0x1e; a mode change resets the dummy first
		if int(z.counter) == int(a.counter) + 1 and int(z.set) == int(a.set):
			for k in 2:
				var pf: PackedByteArray = prev[k]
				var cf: PackedByteArray = cur[k]
				var t := cf.decode_u32(type_at)
				if not t in Ai.DUMMY_TYPES or cf.decode_u8(input_at) == 0:
					continue
				var change := pf.decode_u32(type_at) != t
				var dd := _dummy_diff(cap, steps[k], cur, cap.tables[int(z.set)], files, a5, k, change)
				if dd == PackedStringArray(["missing"]):
					stats.missing += 1
				elif dd == PackedStringArray(["idle"]):
					dummies.idle += 1
				else:
					dummies.frames += 1
					dummies.reset += int(change)
					dummies.types["0x%x" % t] = int(dummies.types.get("0x%x" % t, 0)) + 1
					var pad := "0x%x" % BoutHarness.capture_fighter(cur[k], cap.fighter_ranges).decode_u32(PAD_WORDS[0])
					dummies.pads[pad] = int(dummies.pads.get(pad, 0)) + 1
					if dd.is_empty():
						dummies.equal += 1
					elif t == AiBrain.DUMMY_GUARD and dd.size() == 1 and dd[0].begins_with("side+%x " % (DUMMY_AT + AiDummy.D_DRAW)):
						dummies.drawn += 1
					else:
						dummies.off += 1
						if dummies.off <= verbose:
							print("%s frame %d P%d dummy 0x%x: %s" % [name, i, k + 1, t, ", ".join(dd.slice(0, 10))])
		var sides := []
		var thinking := []
		var checked := []
		# sc3_ai_think steps the command only in the fight phase (DAT_00419728 2)
		if (int(z.counter) == int(a.counter) + 1 and int(z.set) == int(a.set)
				and (cur[2] as PackedByteArray).decode_u32(phase_at) == FIGHT_PHASE):
			for k in 2:
				var pf: PackedByteArray = prev[k]
				var cf: PackedByteArray = cur[k]
				var gp: PackedByteArray = prev[2]
				if _scripted(cap, int(z.set), k, (cur[2] as PackedByteArray).decode_s32(time_at)):
					continue
				if pf.decode_u32(ready_at) == 1 and cf.decode_u8(input_at) != 0 and cf.decode_u32(type_at) == 2:
					thinking.append(k)
					if gp.decode_u32(run_at + k * AiBrain.BRAIN_SIZE) != 0:
						sides.append(k)
		# think only on frames whose phase was 2 before the tick too (DAT_00419728 is read in the tick), not on the fight's first
		# tick, whose sc3_phase2_fight seeds the moods (FUN_0022d8a8, AiBrain.bout_start) before think: test_ai_brain checks it
		if (prev[2] as PackedByteArray).decode_u32(phase_at) != FIGHT_PHASE:
			thinking.clear()
		for k in range(2):
			if not k in thinking:
				early[k] = false
				continue
			var tables: Array = cap.tables[int(z.set)]
			var bat := _pos(cap.global_ranges, AiBrain.brain(k) - int(cap.data_shift))
			var gp: PackedByteArray = prev[2]
			var gc: PackedByteArray = cur[2]
			if gp.slice(bat + AiThink.B_MOOD_LOW, bat + AiThink.B_LIFE_AVG) != gc.slice(bat + AiThink.B_MOOD_LOW, bat + AiThink.B_LIFE_AVG):
				thinks.seeded += 1
				early[k] = false
				continue
			unseen += int(exact and (steps[k] as Array).size() < 4)
			var both := _think_diff(cap, steps[k], cur, tables, files, a5, k)
			if both.is_empty():
				thinks.missing += 1
				continue
			var d: PackedStringArray = both[0]
			var kd: PackedStringArray = both[1]
			thinks.frames += 1
			var mode := gc.decode_u16(mode_at)
			var follows: bool = i + 1 < frames.size() and int(frames[i + 1].counter) == int(z.counter) + 1
			var gn := _unz(frames[i + 1].g) if follows and not d.is_empty() else PackedByteArray()
			var cause := "" if d.is_empty() else _think_cause(gp, gc, gn, bat, d, early[k],
					mode == AiThink.MODE_STANDARD or mode == AiThink.MODE_LEGEND)
			if exact and cause != "tactic":
				cause = ""
			early[k] = cause == "early" and not early[k]
			# words, key or action off that nothing else explains: behind other draws of one generator, or DRAWN_KNOWN's
			var known: Dictionary = DRAWN_KNOWN.get(name, {}).get(i, {})
			var equals := func(drawn: Dictionary) -> bool:
				return _think_equal(_think_diff(cap, prev, cur, tables, files, a5, k, drawn))
			if cause == "" and not exact and not _think_equal(both) and ((not known.is_empty() and equals.call(known)) or _drawn_by(equals) != ""):
				thinks.behind += 1
				checked.append(k)                       # the full step is checked behind the draws as well
				continue
			# a tactic's update before the key scan changes only the key and action: the full step runs it, so it is checked there
			if d.is_empty() and (kd.is_empty() or kd[0] == "update"):
				checked.append(k)
			if d.is_empty():
				thinks.equal += 1
				# the key and action only where the words before the key scan are the game's
				keyed.frames += 1
				if kd.is_empty():
					keyed.equal += 1
				elif kd[0] == "update":
					keyed.update += 1
				else:
					keyed.off += 1
					if key_shown < verbose:
						key_shown += 1
						print("%s frame %d P%d key: %s" % [name, i, k + 1, ", ".join(kd.slice(1))])
			elif cause != "":
				thinks[cause] += 1
			else:
				thinks.off += 1
				check(torn, "%s frame %d P%d: think off the game on frames read whole" % [name, i, k + 1])
				if think_shown < verbose:
					think_shown += 1
					print("%s frame %d P%d think: %s" % [name, i, k + 1, ", ".join(d.slice(0, 10))])
		# the ring-edge probes FUN_00230768 of a frame whose think ran them (+0x1718), on frame k + 1's positions
		for k in thinking:
			var bat := _pos(cap.global_ranges, AiBrain.brain(k) - int(cap.data_shift))
			var gc: PackedByteArray = cur[2]
			if gc.decode_u32(bat + AiTactics.B_PROBED) != 0:
				var off := _probe_diff(cap, prev, cur, cap.tables[int(z.set)], files, a5, k)
				probes.frames += 1
				probes.equal += int(off.is_empty())
				if not off.is_empty() and probes.frames - probes.equal <= verbose:
					print("%s frame %d P%d probes: %s" % [name, i, k + 1, ", ".join(off)])
		# the thinking sides' steps with the tactics, where every side's words before the key scan are the game's
		var whole := [false, false]                 # the side's full step gives the game's frame
		if not thinking.is_empty() and checked == thinking:
			var tables: Array = cap.tables[int(z.set)]
			var res := _full_diff(cap, steps[thinking[0]], cur, tables, files, a5, thinking, {}, steps if exact else [])
			for k in res:
				var r: Dictionary = res[k]
				var late: bool = full_early[k]
				full_early[k] = false
				if r.has("skip"):
					full.skipped += 1
					full.skips[r.skip] = int(full.skips.get(r.skip, 0)) + 1
					continue
				full.frames += 1
				if r.action >= 0x1e:                    # the tactics' frames, for the coverage line
					var id := "0x%x" % r.action
					full.tactics[id] = int(full.tactics.get(id, 0)) + 1
				if (r.diff as PackedStringArray).is_empty():
					full.equal += 1
					whole[k] = true
					continue
				if not exact and i in TORN_KNOWN.get(name, []):
					full.torn += 1
					check(torn, "%s frame %d P%d: TORN_KNOWN, but read whole" % [name, i, k + 1])
					continue
				if not exact and _update_only(cap, prev, cur, k, r.diff, late):
					full.early += 1
					full_early[k] = not late
					check(torn, "%s frame %d P%d: read before the update, but whole" % [name, i, k + 1])
					continue
				# no pad stamp tells the tick's VSync: the capture may have read the counter in the tick's own vblank (_tick_vsync)
				if (not exact and _pad_stamp(cap, prev[2], cur[2]) < 0
						and _full_equal(_full_diff(cap, prev, cur, tables, files, a5, thinking, {VBLANK: 1}), k)):
					full.vblank += 1
					whole[k] = true
					continue
				var draws: Dictionary = DRAWN_KNOWN.get(name, {}).get(i, {})
				var known: Dictionary = {} if draws.is_empty() else _full_diff(cap, prev, cur, tables, files, a5, thinking, draws).get(k, {})
				if ((known.has("diff") and (known.diff as PackedStringArray).is_empty())
						or not exact and _drawn_by(func(more: Dictionary) -> bool:
							return _full_equal(_full_diff(cap, prev, cur, tables, files, a5, thinking, more), k)) != ""):
					full.drawn += 1
					whole[k] = true
					continue
				if full_shown < verbose:
					full_shown += 1
					print("%s frame %d P%d full (action %x): %s" % [name, i, k + 1, r.action,
							", ".join((r.diff as PackedStringArray).slice(0, 14))])
		# FUN_00242978 in each fight tick, on the phase's first after FUN_00242940 (the reset)
		if (int(z.counter) == int(a.counter) + 1 and int(z.set) == int(a.set)
				and (prev[2] as PackedByteArray).decode_u32(phase_at) == FIGHT_PHASE
				and (cur[2] as PackedByteArray).decode_u32(phase_at) == FIGHT_PHASE):
			var tables: Array = cap.tables[int(z.set)]
			var first := (cur[2] as PackedByteArray).decode_s32(time_at) == 0
			var db := _tick_diff(cap, prev, cur, tables, files, a5, true, first)
			var da := _tick_diff(cap, prev, cur, tables, files, a5, false, first)
			if db == PackedStringArray(["missing"]) or da == PackedStringArray(["missing"]):
				ticks.missing += 1
				continue
			ticks.frames += 1
			if first:
				ticks.reset += 1
				check(db.is_empty(), "%s frame %d: FUN_00242940 on the phase's first tick: %s" % [name, i, ", ".join(db)])
			elif db.is_empty() and da.is_empty():
				ticks.both += 1
			elif db.is_empty() or db[0] == "vblank":
				ticks.before += 1
				ticks.vblank += int(not db.is_empty())
			elif da.is_empty() or da[0] == "vblank":
				ticks.after += 1
			elif db[0] == "idle":
				ticks.idle += 1
			else:
				ticks.off += 1
				if tick_shown < verbose:
					tick_shown += 1
					print("%s frame %d tick: before %s; after %s" % [name, i, ", ".join(db.slice(0, 6)), ", ".join(da.slice(0, 6))])
		if not sides.is_empty():
			var tables: Array = cap.tables[int(z.set)]
			var want := _step_mem(cap, cur, cur, tables, files, a5)
			if want == null:
				stats.missing += 1
			else:
				for k in sides:
					var d := _step_diff(cap, steps[k], cur, tables, files, a5, want, k, -1)
					stats.steps += 1
					if d.is_empty():
						stats.equal += 1
						continue
					# a RAND drew libc behind other code of the tick: the draw among the frame's own draws
					var found := -1
					if d[0] == "libc" and not exact:
						var total := _libc_draws(prev[2], cur[2], libc_at)
						for n in range(1, total + 1):
							if _step_diff(cap, prev, cur, tables, files, a5, want, k, n).is_empty():
								found = n
								break
					if found > 0:
						stats.libc += 1
						stats.libc_max = maxi(stats.libc_max, found)
						continue
					var kind := "think_pad" if whole[k] else _think_kind(prev[2], cur[2], k, brain_at, want)
					if kind != "":
						stats[kind] += 1
						continue
					check(torn, "%s frame %d P%d: a step off the game on frames read whole" % [name, i, k + 1])
					if shown < verbose:
						shown += 1
						print("%s frame %d P%d: %s" % [name, i, k + 1, ", ".join(d.slice(1, 11))])
		prev = cur
	var off: int = stats.steps - stats.equal - stats.libc - stats.think_start - stats.think_same - stats.think_pad
	print(("%s: %d AI steps, %d equal to the game, %d more with the RAND's libc draw behind up to %d other draws; think (6.4) "
			+ "explains %d (%d command starts, %d with the VM's words unmoved, %d in the full step alone); %d off; %d frames without "
			+ "the files")
			% [name, stats.steps, stats.equal, stats.libc, stats.libc_max,
			stats.think_start + stats.think_same + stats.think_pad, stats.think_start, stats.think_same, stats.think_pad, off,
			stats.missing])
	print(("%s: think on %d frames, %d equal to the game, %d more (key and action too) behind other draws of a generator; "
			+ "explained: %d moods drawn behind other draws, %d +0x16c4 of a tactic (6.6), %d read before think (or the frame "
			+ "after), %d after a frame read mid-think; %d off; %d moods seeded; %d frames without the files") % [name,
			thinks.frames, thinks.equal, thinks.behind, thinks.drawn, thinks.tactic, thinks.early, thinks.mid, thinks.off,
			thinks.seeded, thinks.missing])
	print(("%s: think's key and action on %d of those frames, %d equal to the game, %d after an update the port skipped (6.6); "
			+ "%d off") % [name, keyed.frames, keyed.equal, keyed.update, keyed.off])
	print("%s: the ring-edge probes of %d frames, %d equal to the game" % [name, probes.frames, probes.equal])
	check((probes.frames > 0 or dummies.frames > 0) and probes.equal == probes.frames, "%s: %d of %d ring-edge probes off the game"
			% [name, probes.frames - probes.equal, probes.frames])
	var full_off: int = full.frames - full.equal - full.vblank - full.drawn - full.early - full.torn
	print("%s: think with the ported tactics on %d frames, %d equal to the game (%d more with the VSync counter as captured), "
			% [name, full.frames, full.equal, full.vblank] + "%d behind other draws of a generator, " % full.drawn + "%d read before the update (or the frame after), %d read torn; "
			% [full.early, full.torn] + "%d off; %d with an action not ported (%s)" % [full_off, full.skipped, full.skips])
	print("%s: of those the tactics (action: frames) %s" % [name, full.tactics])
	print(("%s: FUN_00242978 on %d fight ticks (%d first ticks: FUN_00242940): %d equal either way, %d on frame k's fighters "
			+ "only (%d with the VSync counter as captured), %d on frame k + 1's only, %d not run (the start delay); %d off; %d ticks "
			+ "without the files") % [name, ticks.frames, ticks.reset, ticks.both, ticks.before, ticks.vblank, ticks.after, ticks.idle,
			ticks.off, ticks.missing])
	if dummies.frames > 0 or dummies.idle > 0:
		print("%s: the training dummies on %d frames (%s; %d with a mode change's reset first; the game's pads %s), %d equal to "
				% [name, dummies.frames, dummies.types, dummies.reset, dummies.pads, dummies.equal]
				+ "the game, %d off only in the draw, %d off; %d without a step" % [dummies.drawn, dummies.off, dummies.idle])
		check(dummies.off == 0, "%s: %d of %d dummy frames off the game" % [name, dummies.off, dummies.frames])
		check(dummies.drawn <= int(DRAW_FLOORS.get(name, 0)), "%s: %d dummy frames off in the draw (floor %d)" % [name,
				dummies.drawn, int(DRAW_FLOORS.get(name, 0))])
	check(thinks.frames > 0, "%s: no think frame captured" % name)
	if exact:
		print("%s: every AI step from its own generators' states; %d thinking sides without them" % [name, unseen])
		check(unseen == 0, "%s: %d thinking sides without their generators' snapshot" % [name, unseen])
	check(thinks.off <= int(THINK_FLOORS.get(name, 0)), "%s: %d think frames off the game (floor %d)" % [name, thinks.off,
			int(THINK_FLOORS.get(name, 0))])
	check(keyed.frames > 0 and keyed.off == 0, "%s: %d of %d think frames with another key or action" % [name, keyed.off,
			keyed.frames])
	check(full.frames > 0 and full_off == 0, "%s: %d of %d think frames with the tactics off the game" % [name, full_off,
			full.frames])
	check(ticks.frames > ticks.reset and ticks.off == 0 and ticks.after == 0,
			"%s: FUN_00242978 off on %d of %d ticks, %d on frame k + 1's fighters" % [name, ticks.off, ticks.frames, ticks.after])
	check(stats.steps > 0, "%s: no running command captured" % name)
	check(off <= int(OFF_FLOORS.get(name, 0)), "%s: %d steps off the game (floor %d)" % [name, off, int(OFF_FLOORS.get(name, 0))])
