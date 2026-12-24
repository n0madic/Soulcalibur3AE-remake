class_name AiThink
extends RefCounted
## The computer players' think part (docs/07-fighter-state-and-move-system.md 1.8), ported from B03 on the brains of `AiBrain`:
## * `step(f)` FUN_00231650: the frame's clear FUN_0022d868 (`clear`), `think`, and when think returns 0 the pad words of
##   FUN_00230090 (`pad`) with their presses;
## * `think(b)` sc3_ai_think (0x22dce0): the opponent's value fixups, the mood timers, the idle count, the situation words, the scan
##   of the tactic's event table, the special keys 3 / 4 / 0x72 / 1 / 2 / 0x3c / 0x3d / 0x83, the guard counters, the tactic's update
##   and the weighted choice of the next action (`choose`);
## * `start(b, action, key)` FUN_00243a90: the action's overrides, then the start table 0x4d0be0 (the starts of the actions
##   1 .. 0x1d whole, of the others the history shift FUN_002432a8 they all begin with);
## * the helpers it calls: FUN_00231300, FUN_00230ee0, FUN_00242110, the level FUN_0022daf8 / FUN_0022da48, the fallback weights
##   FUN_0022f0f0 / FUN_0022f1a0 / FUN_0022f240, the attack range FUN_002509a0 (with FUN_00250928's table and FUN_00250958), the move
##   memory FUN_00242af8, FUN_00251318, the tactic words FUN_00243020 / 3068 / 30c0 / 3128 / 3138 / 32a8 / 3320 / 3380 / 33c0;
## * the situation keys sc3_ai_event_query (`event`: AiEvents, docs/07 1.9).
## * the area words FUN_00251210 (`area`) on the stage's area polygon (AiArea).
## The tactics' own starts (`tactic_start`) and updates (`tactic_update`) run AiTactics: all 69 actions are ported
## (test_ai_tactics.gd `_all_ported`); an action AiTactics does not answer counts its calls in the brains' `unknown` and its
## update ends it at once (FUN_0022dbb0) without input.
## Float work rounds as the emulated EE's FPU does (products StageAnim.chop, sums fpu_add, quotients to the nearest); the AI's
## draws are the bout's (`vm.rng`).

# the brain (b = AiBrain.brain(side))
const B_FIGHTER := AiBrain.B_FIGHTER
const B_OPPONENT := AiBrain.B_OPPONENT
const B_AREA := 0x18                      # FUN_00251210: own / opponent area words, then their outputs +0x20 / +0x24
const B_EVENTS := AiBrain.B_EVENTS        # the tactic's event table: u16 keys +8, u16 pairs a key +10, entries of 0x12 at +0x10
const B_TACTIC_BIT := 0x14ec              # FUN_00243128 / FUN_00243320 (FUN_0024f4a0 of the action)
const B_TACTIC_ID := 0x14f0               # s16, FUN_00243320
const B_COUNT_A := 0x1504                 # FUN_00243068 sets it (the guard counters, think's guard block)
const B_COUNT_B := 0x1508                 # FUN_00243020 adds while below 6
const B_COUNT_C := 0x150c                 # FUN_002430c0 adds while below 0x14
const B_HISTORY := 0x1510                 # the last action, its time and state (FUN_002432a8 shifts +0x151c .. +0x1524 here)
const B_ACTION := 0x151c                  # the current action (u16 written as a word)
const B_TIME := 0x1520                    # float: the action's time (FUN_002433a0 adds a frame)
const B_STATE := 0x1524                   # 2: the action has ended (FUN_00243380)
const B_IDLE := 0x1528                    # frames since the last start: past 0xf0 think ends the action
const B_TACTIC_ARG := 0x152c              # s16, FUN_00243138
const B_GUARD_SEEN := 0x1568              # think's guard block: own flag 0xe as it last saw it
const B_START_A := 0x156c                 # FUN_00244b70 clears it
const B_START_B := 0x1574                 # FUN_00243630 clears +0x1574 / +0x1578 / +0x157c
const B_DIRS := 0x15ec                    # direction bits for FUN_00230090 (1 up, 2 down, 4 / 8 the sides)
const B_REQUEST := 0x15f0                 # the request bits FUN_00230090 maps to the pad
const B_MOOD_COUNT := 0x1610              # frames in the mood; its limit +0x1618
const B_MOOD := 0x1614                    # the mood 0 .. 7
const B_MOOD_LIMIT := 0x1618
const B_MOOD_LOW := 0x161c                # float: the life ratio below which a side counts as low (seeded 0.4 .. 0.45)
const B_MOOD_HIGH := 0x1620               # float: the ratio above which it counts as high (0.6 .. 0.7)
const B_MOOD_SOON := 0x1624               # the round clock's seconds below which the round ends soon (10 .. 15)
const B_MOOD_LATE := 0x1628               # the seconds above which it is early (16 .. 20)
const B_LIFE_AVG := 0x162c                # float: the life difference's running mean over 5 seconds
const B_LIFE_DEV := 0x1630                # float: the difference less the mean
const B_SIT_OPP := 0x1638                 # FUN_00230ee0: the opponent's situation bits
const B_SIT_OWN := 0x163c                 # the own fighter's
const B_SECOND := 0x1654                  # FUN_00230090 builds the second pad word only while it is set
const B_END_A := 0x1658
const B_COUNT_10 := 0x165c                # action 0x10's count, drawn by the level at its start
const B_OPP_NEW := 0x16a0                 # FUN_00231300: the opponent's motion changed or restarted
const B_OPP_DOWN := 0x16c4                # the opponent's flag 0x39 seen without a new motion
const B_OPP_MOTION := 0x171c              # FUN_00231300: the opponent's motion, its last one +0x1720 and clock +0x1724
const B_LAST_MOTION := 0x1720
const B_LAST_CLOCK := 0x1724
const B_FALLBACK := 0x1a30                # 1 when the choice fell to the fallback 0x25
const B_KEY16 := 0x1a3c                   # s16

const CLEARED := [0x15f4, 0x15f0, 0x1638, 0x163c, 0x1650, 0x1654, 0x16a0, 0x1718, 0x1680, 0x1684, 0x1a30, 0x1a34, 0x1a38]

# the fighter
const F_SIDE := AiBrain.F_SIDE
const F_OPP := AiBrain.F_OPP
const F_PAD := AiVm.F_PAD                 # the pad word and its presses; the second word +0x22e8 and its presses +0x22ec
const F_PRESS := AiVm.F_PRESS
const F_PAD2 := 0x22e8
const F_PRESS2 := 0x22ec
const F_CHAR := 0x2320                    # s16: the character id
const F_RESOURCE := AiBrain.F_RESOURCE
const F_FLAGS := MotionVM.F_FLAGS
const F_VALUES := MotionVM.F_VALUES
const F_CH1 := AiVm.F_CH1                 # channel 1: its motion +0x412 (s16), its clock +0x430
const F_CH1_MOTION := 0x412
const F_CH1_CLOCK := AiVm.F_CH1_CLOCK
const F_WINS := 0x39c8                    # s16: rounds won
const F_LIFE_SCALE := AiBrain.F_LIFE_SCALE
const F_LIFE := AiBrain.F_LIFE
const F_LIFE_TOP := 0x3a14
const F_LIFE_SHOWN := 0x3a18              # the life bar's value (FUN_0022da48)
const F_DIST := AiVm.F_DIST
const F_BEARING := AiVm.F_BEARING
const F_ATTACK := MotionVM.F_ATTACK
const F_PLACE := 0x4450                   # the position FUN_001030f8 / FUN_001fd378 read (x, y, z)
const F_READY := AiBrain.F_READY

const V_STATE := 3                        # status values: +0x257a, +0x2586, +0x2588, +0x25a0, +0x25c8, +0x25cc
const V_9 := 9
const V_A := 0xa
const V_16 := 0x16
const V_2A := 0x2a
const V_2C := 0x2c
const FL_3 := 3                           # status flags: +0x2373, +0x237e, +0x237f, +0x23a3, +0x23a9
const FL_E := 0xe
const FL_F := 0xf
const FL_33 := 0x33
const FL_39 := 0x39

# the attack record (KH11)
const A_LAST := AiVm.A_LAST               # s16: its last frame
const A_RANGE := 0x50                     # four s8: the near bearing window (+0x50 / +0x51), the far one (+0x52 / +0x53)
const A_REACH := 0x54                     # s16: the reach x 1000
const A_ID := AiVm.A_ID

# globals (A10, MotionVM.g)
const G_SECONDS := 0x419d94               # the round clock's seconds (RoundFlow.CLOCK + 0xc)
const OPP_BEARING := 0x453650             # B03 DAT_00453650[side]: FUN_002509a0's copy of the opponent's bearing
const OPP_MOTION := 0x453658              # B03 DAT_00453658[side] (u16): its copy of the opponent's motion
const RANGE_TABLE := {                    # B03 DAT_004534f8 (image data), FUN_00250928: the resource id's reach, 0.5 for the others
	0xc: 0x3f266666, 0xf: 0x3f266666, 0x12: 0x3f266666, 0x24: 0x3f266666, 0x26: 0x3f333333, 0x27: 0x3f4ccccc, 0x43: 0x3f199999,
	0x44: 0x3f0ccccc, 0x45: 0x3f199999, 0x4a: 0x3f199999, 0x4c: 0x3f199999, 0x51: 0x3f0ccccc}
const RANGE_IDS := 0x54
const RANGE_DEFAULT := 0.5

const FIGHT := 2
const MODE_STANDARD := 1
const MODE_LEGEND := 0x1b
const MOOD_FRAMES := 300                  # a mood's least frames; sc3_ai_rand(300) more
const LIFE_FULL := 240.0
const WIN_SHIFT := 0.25                   # each round won ahead moves the ratios by this
const IDLE_MAX := 0xf0
const LEVEL_MAX := 6
const KEY_FIRST := 0x10                   # the event table's first entry, ENTRY bytes each
const ENTRY := 0x12
const RUSH_CLOCK := 14.0                  # key 1 only while the opponent's motion is younger
const CHAR_VOLDO := 5
const CHAR_SIEGFRIED := 7
const CHAR_IVY := 0xb
const CHAR_YOSHIMITSU := 0xf
const CHAR_CASSANDRA := 0x17
const HOLD := [0x43, 0x3d, 0x30, 0x32, 0x31, 0x33]    # the actions the keys 3 / 4 do not break
const SPENT := [0x30, 0x31, 0x32, 0x33]
const BUSY_3 := [0x2a, 0x2e, 0x2f, 0x3e, 0x3f, 0x40]   # FUN_0022dbe0: the actions key 3 keeps
const BUSY_4 := [0x25, 0x26, 0x2a, 0x2e, 0x2f, 0x41, 0x42]   # FUN_0022dc60: the actions key 4 keeps
const MOOD_TACTICS := [[], [0xd, 0xc, 4], [3, 1, 9], [3, 1, 9], [8, 4, 0xb], [4, 0xb, 0xc], [3, 1], [5, 6, 8, 0xb]]
const FALLBACK_A := [80, 30, 25, 10]      # FUN_0022f0f0 by the level (action 0x44)
const FALLBACK_B := [10, 15, 5]           # FUN_0022f1a0 (action 0x45)
const SEEN_WEIGHT := [50, 50, 60, 75, 100, 100, 100]   # FUN_0022f240 by the level (action 0x25)
const SEEN_COUNT := 0xf                   # the move memory's count must reach SEEN_COUNT - level
const SEEN_NONE := [0x1, 0x2, 0x3, 0x4, 0x5, 0x6, 0x9, 0xa, 0xb, 0xc, 0xd, 0xe, 0xf, 0x12, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d,
	0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x32, 0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x4a, 0x4b,
	0x51, 0x52, 0x53, 0x54, 0x5a, 0x5b, 0x5c, 0x5d, 0x61, 0x62, 0x63, 0x64, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x72]
const MOVES_PER_SIDE := 0x180             # the move memory AiBrain.MOVE_MEMORY: 32 entries of 12 bytes a side
const MOVES := 32
const COUNT_10 := [[6, 5], [5, 4], [4, 4], [3, 4], [2, 4]]  # action 0x10's start by the level: max(base - sc3_ai_rand(n), 0)
const ACTION_LAST := 0x45
const FALLBACK_ACTIONS := [0x44, 0x45, 0x25]
# FUN_00230090: the request bits to pad words, in the order it tests them (each sets the word; the first four drop the directions)
const REQUEST_MOVES := [[0x2000, 0x440], [0x8000, 0x840], [0x4000, 0x1440], [0x10000, 0x1840]]
const DIR_PAD := [[2, 0x1000], [1, 0x2000], [4, 0x400], [8, 0x800]]
const REQUEST_PADS := [[0x40, 0x40], [0x80, 0x1040], [0x40000, 0x2040], [0x80000, 0x1040], [0x20000, 0x40], [0x100000, 0x840]]
const REQUEST_ONLY := [[0x200000, 0x200], [0x400000, 0x100]]
const REQUEST_LAST := [[0x10, 0x2040], [0x800000, 0x2440]]
const SECOND_PAD := [[0x100, 1], [0x200, 2], [0x400, 4], [0x800, 8]]
# FUN_00230ee0: [sensor, bits] on the opponent into +0x1638, then on the own fighter into +0x163c
const SIT_OPP := [[0x15, 0x600], [0x17, 0x1200], [0x16, 0xa00], [0x18, 0x2200], [0x1a, 0x200200], [0x1f, 0x10200], [1, 1], [3, 2],
	[2, 0x11], [4, 4], [6, 8], [5, 0x14], [0xc, 0x20000], [7, 0x80], [0x12, 0x40000], [0xd, 0x80000]]
const SIT_OWN := [[2, 0x11], [5, 0x14], [0x12, 0x40000], [7, 0x80], [0x2a, 0x100000]]
const SIT_LIFE_GAP := 0x400000          # the opponent below its life top +0x3a14, or its flag 0x33

var ai: AiBrain
var cmd: AiVm
var vm: MotionVM
var m: EeMem


func _init(command_vm: AiVm) -> void:
	cmd = command_vm
	ai = command_vm.ai
	vm = command_vm.vm
	m = command_vm.m


## The AI's words outside the brains' block (FUN_002509a0's copies) where the bout's memory has none.
func map_globals() -> void:
	if not m.has(OPP_BEARING, 0xc):
		m.alloc(OPP_BEARING, 0xc)


func _gap(name: String) -> void:
	ai._gap(name)


## ================================================================================================ the hooks (later stages)

## sc3_ai_event_query(0x4528e8 + side x 0x14, own fighter, key): whether situation `key` holds (AiEvents.query).
func event(b: int, key: int) -> int:
	var f := m.u32(b + B_FIGHTER)
	return AiEvents.query(self, AiBrain.SIDE_FIGHTERS + m.s8(f + F_SIDE) * AiBrain.SIDE_FIGHTER_SIZE, f, key)


## FUN_00251210: the area values +0x18 / +0x1c of the own fighter's and its opponent's positions (FUN_001fd378 on the stage's
## polygon, AiArea), their distances to the edge into +0x20 / +0x24 (kept while the position lies outside).  Without the polygon
## (no full reset ran) it counts a gap and leaves the words.
func area(b: int) -> void:
	if not m.has(AiArea.AT, AiArea.SIZE):
		_gap("area polygon not built")
		return
	var f := m.u32(b + B_FIGHTER)
	m.wf(b + B_AREA, AiArea.distance(m, f + F_PLACE, b + B_AREA + 8))
	m.wf(b + B_AREA + 4, AiArea.distance(m, m.u32(f + F_OPP) + F_PLACE, b + B_AREA + 0xc))


## The tactic function the start table runs after FUN_002432a8 for the actions 0x1e .. 0x45 (docs/07 1.6's table, AiTactics).
func tactic_start(b: int, action: int) -> void:
	if not AiTactics.start(self, b, action):
		_gap("tactic start 0x%x" % action)


## FUN_0024f1e0's tactic update for an action 1 .. 0x45 (AiTactics; docs/07 1.8's table).  The stand-in of an action not ported
## ends it (FUN_0022dbb0) and returns 0: think's step then writes the pad of the cleared requests (none).
func tactic_update(b: int, action: int) -> int:
	var r := AiTactics.update(self, b, action)
	if r == AiTactics.NOT_PORTED:
		_gap("tactic update 0x%x" % action)
		end_action(b)
		return 0
	return r


## ================================================================================================ the step

## FUN_00231650 (the CPU input step's AI branch, docs/07 1.6): when the fighter's command file is ready (`+0x3de4`) the frame's
## clear, think, and when think returns 0 the pad words FUN_00230090 builds, with their presses (bits new against the last word).
func step(f: int) -> void:
	if m.u32(f + F_READY) == 0:
		return
	var b := AiBrain.brain(m.s8(f + F_SIDE))
	clear(b)
	if think(b) != 0:
		return
	var w := pad(b)
	var old := m.u32(f + F_PAD)
	var old2 := m.u32(f + F_PAD2)
	m.w32(f + F_PAD, w[0])
	m.w32(f + F_PAD2, w[1])
	m.w32(f + F_PRESS, (w[0] ^ old) & w[0])
	m.w32(f + F_PRESS2, (w[1] ^ old2) & w[1])


## FUN_0022d868: the words think rebuilds every frame.
func clear(b: int) -> void:
	m.w16(b + B_KEY16, 0)
	for o in CLEARED:
		m.w32(b + o, 0)


## FUN_00230090: the pad words of the brain's requests `+0x15f0` and directions `+0x15ec` (docs/07 1.6's table); the second word
## from the request bits 0x100 .. 0x800 while `+0x1654` is set.
func pad(b: int) -> PackedInt32Array:
	var req := m.u32(b + B_REQUEST)
	var dirs := m.u32(b + B_DIRS)
	var w := 0
	var w2 := 0
	for r in REQUEST_MOVES:
		if req & r[0]:
			dirs = 0
			w = r[1]
			m.w32(b + B_SECOND, 0)
	for d in DIR_PAD:
		if dirs & d[0]:
			w |= d[1]
	for r in REQUEST_PADS:
		if req & r[0]:
			w = r[1]
	for r in REQUEST_ONLY:
		if req == r[0]:
			w = r[1]
	for r in REQUEST_LAST:
		if req & r[0]:
			w = r[1]
	if m.u32(b + B_SECOND) != 0:
		for r in SECOND_PAD:
			if req & r[0]:
				w2 |= r[1]
	return PackedInt32Array([w, w2])


## ================================================================================================ think

## sc3_ai_think: 0 outside the fight phase (the requests cleared) and when the tactic's update returns 0, 1 when the ended action's
## command still ran and think stepped it (sc3_ai_step).  The event table's counts are read before the mood may change the table
## (the game reads the new table's entries with the old counts).
func think(b: int) -> int:
	var tbl := m.u32(b + B_EVENTS)
	var keys := m.u16(tbl + 8)
	var pairs := m.u16(tbl + 10)
	if vm.gs32(MotionVM.G_PHASE) != FIGHT:
		m.w32(b + B_DIRS, 0)
		m.w32(b + B_REQUEST, 0)
		return 0
	var own := m.u32(b + B_FIGHTER)
	fixups(m.u32(b + B_OPPONENT))
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode == MODE_STANDARD or mode == MODE_LEGEND:
		mood(b)
	var idle := (m.u32(b + B_IDLE) + 1) & 0xffffffff
	m.w32(b + B_IDLE, idle)
	if idle > IDLE_MAX:
		end_action(b)
		m.w32(b + B_IDLE, 0)
	area(b)
	opponent_motion(b)
	situation(b)
	copy_area(b)
	var o := m.u32(b + B_OPPONENT)
	if m.u8(o + F_FLAGS + FL_39) == 1 and m.u32(b + B_OPP_NEW) == 0:
		m.w32(b + B_OPP_DOWN, 1)
	var key := 0
	var idx := 0
	var matched := false
	for i in keys:
		var k := m.s16(m.u32(b + B_EVENTS) + KEY_FIRST + i * ENTRY)
		if event(b, k) != 0:
			key = k
			idx = i
			matched = true
			break
	# key 3 (Yoshimitsu's motions 0x161 / 0x15b and Ivy's 0x177 / 0x192 / 0x18e count as answer 2) and key 4 start their
	# actions unless the current action is one of HOLD or busy
	var answer := 0
	var oc := m.s16(o + F_CHAR)
	var om := m.s16(o + F_CH1_MOTION)
	if oc == CHAR_YOSHIMITSU and (om == 0x161 or om == 0x15b):
		answer = 2
	if oc == CHAR_IVY and (om == 0x177 or om == 0x192 or om == 0x18e):
		answer = 2
	var q := event(b, 3)
	if answer == 0:
		answer = q
	if not _busy_3(b, action(b)) and answer != 0 and not HOLD.has(action(b)):
		match answer:
			2:
				end_action(b)
				start(b, 0x3e, 3)
			1, 3:
				end_action(b)
				start(b, 0x3f, 3)
			4:
				end_action(b)
				start(b, 0x40, 3)
	answer = event(b, 4)
	if not _busy_4(b, action(b)) and answer != 0 and not HOLD.has(action(b)):
		match answer:
			1, 2:
				end_action(b)
				start(b, 0x41, 4)
			3, 4:
				end_action(b)
				start(b, 0x42, 4)
	answer = event(b, 0x72)
	if action(b) != 0x43 and answer != 0 and not HOLD.has(action(b)):
		end_action(b)
		start(b, 0x43, 0x72)
	var clock := m.f32(o + F_CH1_CLOCK)
	var special := false
	if action(b) == 0x34 or event(b, 1) == 0 or RUSH_CLOCK <= clock:
		if action(b) != 0x3d and event(b, 2) != 0:
			end_action(b)
			matched = true
			special = true
			start(b, 0x3d, 2)
		elif action(b) != 0x3d and not SPENT.has(action(b)):
			if event(b, 0x3c) != 0 or event(b, 0x3d) != 0:
				matched = true
				key = 0x3c if event(b, 0x3c) != 0 else 0x3d
				idx = _key_index(b, keys, key, idx)
				end_action(b)
				if m.u8(own + F_FLAGS + FL_3) != 0:
					start(b, 0x30 if vm.rng.ai_rand(3) == 1 else 0x32, 0x3d)
					special = true
			elif event(b, 0x83) != 0:
				matched = true
				end_action(b)
				key = 0x3c
				idx = _key_index(b, keys, key, idx)
	else:
		end_action(b)
		matched = true
		special = true
		start(b, 0x34, 1)
	if not special:
		_guard(b)
	var ret := 0
	if state(b) == 2:
		if running(b):
			cmd.step(b)
			return 1
	else:
		ret = update(b)
	var a := action(b)
	if ((a > 0x1d and a < 0x37) or (a > 0x38 and a < 0x42)) and cmd.query(b, own, 0x2a) != 0 and not running(b):
		end_action(b)
	if not matched:
		return ret
	if action(b) != 0 and state(b) != 2:
		return ret
	if running(b):
		return ret
	var v2c := m.u16(own + F_VALUES + 2 * V_2C)
	if (v2c == 7 or v2c == 10) and ((key - 0x3c) & 0xffff) >= 2 and key != 0x83:
		return ret
	return choose(b, idx, key, pairs)


## The choice at the end of sc3_ai_think: the pairs (action, weight) of event entry `idx` and the fallback weights of FUN_0022f0f0
## (0x44), FUN_0022f1a0 (0x45) and FUN_0022f240 (0x25); one draw over the sum, a second over the fallbacks when the first lands past
## the pairs; the action starts with `key` and its update runs.
func choose(b: int, idx: int, key: int, pairs: int) -> int:
	var at := m.u32(b + B_EVENTS) + KEY_FIRST + idx * ENTRY
	var total := 0
	for i in pairs:
		total = (total + m.u8(at + 3 + 2 * i)) & 0xffff
	var e1 := fallback_a(b, key)
	var e2 := fallback_b(b, key)
	var extra := e1 + e2 + fallback_seen(b, key)
	var r := vm.rng.ai_rand((total + extra) & 0xffff)
	var picked := -1
	var acc := 0
	for i in pairs:
		acc = (acc + m.u8(at + 3 + 2 * i)) & 0xffff
		if r < acc:
			picked = m.u8(at + 2 + 2 * i)
			break
	if picked >= 0:
		m.w32(b + B_FALLBACK, 0)
	else:
		var r2 := vm.rng.ai_rand(extra)
		if r2 < e1:
			picked = FALLBACK_ACTIONS[0]
		elif r2 < e1 + e2:
			picked = FALLBACK_ACTIONS[1]
		else:
			picked = FALLBACK_ACTIONS[2]
			m.w32(b + B_FALLBACK, 1)
	start(b, picked, key)
	var ret := update(b)
	m.w32(b + B_IDLE, 0)
	return ret


## The index of the first event entry with `key`, `fallback` when there is none (the search think does for the keys 0x3c / 0x3d).
func _key_index(b: int, keys: int, key: int, fallback: int) -> int:
	for i in keys:
		if m.s16(m.u32(b + B_EVENTS) + KEY_FIRST + i * ENTRY) == key:
			return i
	return fallback


## Think's guard block (from LAB_0022ecfc): when own flag 0xe rises (`+0x1568` was 0) it reads the opponent: an attack starting
## (sensor 0x18) with own flag 0xf clear, the action timed past 1 (FUN_002433c0) and own value 0x2c not 0x14 adds level / 2 +
## sc3_ai_rand(2) to the counter `+0x1508`; otherwise sensor 0x15 with flag 0xf clear sets `+0x1504` to 3 once the action ran over 5
## frames; the opponent's value 0x2a 0xe adds 2 to `+0x150c` past 5 frames.  `+0x1568` keeps the flag.
func _guard(b: int) -> void:
	var own := m.u32(b + B_FIGHTER)
	var flag := m.u8(own + F_FLAGS + FL_E)
	if m.u32(b + B_GUARD_SEEN) != 0 or flag != 1:
		m.w32(b + B_GUARD_SEEN, flag)
		return
	var opp := m.u32(b + B_OPPONENT)
	if (cmd.query(b, opp, 0x18) != 0 and m.u8(own + F_FLAGS + FL_F) == 0 and timed(b, -1) != 0
			and m.u16(own + F_VALUES + 2 * V_2C) != 0x14):
		count_b(b, level(b) / 2 + vm.rng.ai_rand(2))
	elif cmd.query(b, opp, 0x15) != 0 and m.u8(own + F_FLAGS + FL_F) == 0 and m.f32(b + B_TIME) > 5.0:
		m.w32(b + B_COUNT_A, 3)                                          # FUN_00243068
	if m.u16(opp + F_VALUES + 2 * V_2A) == 0xe and m.f32(b + B_TIME) > 5.0:
		if m.s32(b + B_COUNT_C) < 0x14:                                  # FUN_002430c0
			m.w32(b + B_COUNT_C, m.s32(b + B_COUNT_C) + 2)
	m.w32(b + B_GUARD_SEEN, flag)


## The value fixups at think's start (docs/06 9 item 6): Siegfried in motion 0xf0 / 0xf1 with value 0x2a 0x10 -> 0x12; Cassandra in
## motion 0x15c with value 0x16 8 -> 6 below clock 38, else 0x23; Voldo in motion 0x11c / 0x11f with value 0x2a 0x12 -> 0.
func fixups(o: int) -> void:
	var c := m.s16(o + F_CHAR)
	var mo := m.s16(o + F_CH1_MOTION)
	if c == CHAR_SIEGFRIED and (mo == 0xf0 or mo == 0xf1) and m.u16(o + F_VALUES + 2 * V_2A) == 0x10:
		m.w16(o + F_VALUES + 2 * V_2A, 0x12)
	if c == CHAR_CASSANDRA and mo == 0x15c and m.u16(o + F_VALUES + 2 * V_16) == 8:
		m.w16(o + F_VALUES + 2 * V_16, 6 if m.f32(o + F_CH1_CLOCK) < 38.0 else 0x23)
	if c == CHAR_VOLDO and (mo == 0x11c or mo == 0x11f) and m.u16(o + F_VALUES + 2 * V_2A) == 0x12:
		m.w16(o + F_VALUES + 2 * V_2A, 0)


## The mood timers (Standard and Legend only): the life difference's mean and deviation, both sides' life ratios (shifted by 0.25
## a round won ahead), the mood's renewal after its frames, and the moods 1 .. 7 by the ratios against `+0x161c` / `+0x1620` and the
## round clock against `+0x1624` / `+0x1628`; a new mood draws its frames (300 + sc3_ai_rand(300)) and its tactic.
func mood(b: int) -> void:
	var own := m.u32(b + B_FIGHTER)
	var opp := m.u32(b + B_OPPONENT)
	m.w32(b + B_MOOD_COUNT, m.s32(b + B_MOOD_COUNT) + 1)
	var secs := vm.gs32(G_SECONDS)
	var span := _mul(float(vm.gs8(BattleRules.G_RATE) & 0xff), 5.0)
	var diff := _add(_mul(m.f32(own + F_LIFE), m.f32(own + F_LIFE_SCALE)),
			-_mul(m.f32(opp + F_LIFE), m.f32(opp + F_LIFE_SCALE)))
	var avg := _mul(_add(_mul(m.f32(b + B_LIFE_AVG), _add(span, -1.0)), diff), _div(1.0, span))
	var them := _div(m.f32(opp + F_LIFE), LIFE_FULL)
	var us := _div(m.f32(own + F_LIFE), LIFE_FULL)
	m.wf(b + B_LIFE_AVG, avg)
	m.wf(b + B_LIFE_DEV, _add(diff, -avg))
	var wo := m.s16(own + F_WINS)
	var wt := m.s16(opp + F_WINS)
	if wt < wo:
		var d := _mul(float(wo - wt), WIN_SHIFT)
		them = _add(them, -d)
		us = _add(us, d)
	if m.u64(MotionVM.g(MotionVM.G_PHASE)) == 1:        # the phase and its time as one doubleword: never 1 in the fight
		_mood_reset(b)
	if m.s32(b + B_MOOD_COUNT) >= m.s32(b + B_MOOD_LIMIT):
		_mood_reset(b)
	var high := m.f32(b + B_MOOD_HIGH)
	var low := m.f32(b + B_MOOD_LOW)
	var soon := secs < m.s32(b + B_MOOD_SOON)
	var early := m.s32(b + B_MOOD_LATE) < secs
	if high < us:
		if high < them and soon:
			_mood_set(b, 1)
		if them < low and early:
			_mood_set(b, 2)
		if them < low and soon:
			_mood_set(b, 3)
	if us < low:
		if high < them and early:
			_mood_set(b, 4)
		if high < them and soon:
			_mood_set(b, 5)
		if them < low and early:
			_mood_set(b, 6)
		if them < low and soon:
			_mood_set(b, 7)


func _mood_reset(b: int) -> void:
	ai.set_tactic(b, 0)
	m.w32(b + B_MOOD, 0)
	m.w32(b + B_MOOD_COUNT, 0)
	m.w32(b + B_MOOD_LIMIT, MOOD_FRAMES)


func _mood_set(b: int, s: int) -> void:
	if m.s32(b + B_MOOD) == s:
		return
	m.w32(b + B_MOOD, s)
	m.w32(b + B_MOOD_COUNT, 0)
	m.w32(b + B_MOOD_LIMIT, vm.rng.ai_rand(MOOD_FRAMES) + MOOD_FRAMES)
	var tactics: Array = MOOD_TACTICS[s]
	var t := vm.rng.ai_rand(tactics.size())
	if t >= 0 and t < tactics.size():
		ai.set_tactic(b, tactics[t])


## FUN_00231300: the opponent's motion `+0x171c`; `+0x16a0` = 1 when it is not the one of the last frame or its clock went back.
func opponent_motion(b: int) -> void:
	var o := m.u32(b + B_OPPONENT)
	var mo := m.s16(o + F_CH1_MOTION)
	m.w32(b + B_OPP_MOTION, mo)
	if not (mo == m.s32(b + B_LAST_MOTION) and m.f32(b + B_LAST_CLOCK) <= m.f32(o + F_CH1_CLOCK)):
		m.w32(b + B_OPP_NEW, 1)
	m.w32(b + B_LAST_MOTION, m.u32(b + B_OPP_MOTION))
	m.w32(b + B_LAST_CLOCK, m.u32(o + F_CH1_CLOCK))


## FUN_00230ee0: the situation bits of the sensors (SIT_OPP into `+0x1638`, SIT_OWN or-ed into `+0x163c`); 0x400000 when the
## opponent's life is below its top `+0x3a14` or its flag 0x33 is set.
func situation(b: int) -> void:
	var o := m.u32(b + B_OPPONENT)
	var own := m.u32(b + B_FIGHTER)
	var bits := 0
	for s in SIT_OPP:
		if cmd.query(b, o, s[0]) != 0:
			bits |= s[1]
	m.w32(b + B_SIT_OPP, bits)
	for s in SIT_OWN:
		if cmd.query(b, own, s[0]) != 0:
			m.w32(b + B_SIT_OWN, m.u32(b + B_SIT_OWN) | s[1])
	if not (m.f32(o + F_LIFE_TOP) <= m.f32(o + F_LIFE)) or m.u8(o + F_FLAGS + FL_33) != 0:
		m.w32(b + B_SIT_OPP, m.u32(b + B_SIT_OPP) | SIT_LIFE_GAP)


## FUN_00242110 (on the side's fighter word 0x4528e8 + side x 0x14): its words +4 .. +0x10 = the brain's area words +0x18 .. +0x24.
func copy_area(b: int) -> void:
	var side := m.s8(m.u32(b + B_FIGHTER) + F_SIDE)
	var h := AiBrain.SIDE_FIGHTERS + side * AiBrain.SIDE_FIGHTER_SIZE
	for k in 4:
		m.w32(h + 4 + 4 * k, m.u32(AiBrain.brain(side) + B_AREA + 4 * k))


## ================================================================================================ the action words

## FUN_00243390.
func action(b: int) -> int:
	return m.u16(b + B_ACTION)


## FUN_00243398.
func state(b: int) -> int:
	return m.s32(b + B_STATE)


## FUN_00236af8: the command VM's run word `+0x10b0` (0 stopped).
func running(b: int) -> bool:
	return m.u32(b + AiVm.B_RUN) != 0


## FUN_0022dbb0: the requests and the second word cleared, the action ended (FUN_00243380).
func end_action(b: int) -> void:
	m.w32(b + B_END_A, 0)
	m.w32(b + B_DIRS, 0)
	m.w32(b + B_REQUEST, 0)
	m.w32(b + B_SECOND, 0)
	m.w32(b + B_STATE, 2)


## FUN_002432a8: the history shift (`+0x1510 .. +0x1518` <- `+0x151c .. +0x1524`), the new action, its time and state cleared.
func history(b: int, a: int) -> void:
	m.w64(b + B_HISTORY, m.u64(b + B_ACTION))
	m.w32(b + B_HISTORY + 8, m.u32(b + B_STATE))
	m.w32(b + B_ACTION, a & 0xffff)
	m.w32(b + B_STATE, 0)
	m.w32(b + B_TIME, 0)


## FUN_00243320: `+0x14ec` = FUN_0024f4a0(a) (1 << (a - 1) for 1 .. 0x1c, else 1), `+0x152c` = arg, `+0x14f0` = a.
func tactic_id(b: int, a: int, arg: int) -> void:
	m.w32(b + B_TACTIC_BIT, 1 << (a - 1) if a >= 1 and a <= 0x1c else 1)
	m.w16(b + B_TACTIC_ARG, arg)
	m.w16(b + B_TACTIC_ID, a)


## FUN_00243020.
func count_b(b: int, n: int) -> void:
	if m.s32(b + B_COUNT_B) < 6:
		m.w32(b + B_COUNT_B, m.s32(b + B_COUNT_B) + n)


## FUN_002433c0: 1 when the fighter is held (FUN_00251318) and the action's time is past n (n < 0 counts as 1).
func timed(b: int, n: int) -> int:
	if n < 0:
		n = 1
	return int(held(m.u32(b + B_FIGHTER)) != 0 and float(n) < m.f32(b + B_TIME))


## FUN_00251318: status value 9 set without flag 0xf.
func held(f: int) -> int:
	return int(m.u16(f + F_VALUES + 2 * V_9) != 0 and m.u8(f + F_FLAGS + FL_F) == 0)


## FUN_0022dbe0 / FUN_0022dc60 (on the brain's fighter): 1 while the command runs or the action is one keys 3 / 4 keep.
func _busy_3(b: int, a: int) -> bool:
	return running(b) or a in BUSY_3


func _busy_4(b: int, a: int) -> bool:
	return running(b) or a in BUSY_4


## FUN_0024f1e0: the current action's update (`tactic_update`); for no action or one past 0x45 FUN_00243380, 0.
func update(b: int) -> int:
	var a := action(b)
	if a < 1 or a > ACTION_LAST:
		m.w32(b + B_STATE, 2)
		return 0
	return tactic_update(b, a)


## ================================================================================================ the start

## FUN_00243a90: the key `+0x1a24`, `+0x1528` and `+0x165c` cleared, the overrides, then the start table 0x4d0be0[action - 1].
## Against an opponent in value 0x16 0xd / 0xf or value 3 0x4d an action 1 .. 0x1d closer than 2.0, or 0x24 on the keys 5 / 6 or
## farther than 1.0 from Yoshimitsu in motion 0x26c / 0x26f (case 2), may become 0x24 / 0x37 / 0x38 (FUN_0022c1c8 draws; 0x38 when
## the own position's distance from the centre reaches 2h + 1.5, never in case 2); against Ivy in motion 0x1d7 / 0x204 / 0x1dd
## the keys 0x71 / 100 turn an action 1 .. 0x1d into 0x20 on a draw below 0.5.
func start(b: int, action_id: int, key: int) -> void:
	var a := action_id & 0xffff
	key &= 0xffff
	m.w32(b + B_IDLE, 0)
	var o := m.u32(b + B_OPPONENT)
	var own := m.u32(b + B_FIGHTER)
	m.w16(b + AiBrain.B_KEY, key)
	m.w32(b + B_COUNT_10, 0)
	var swap := 0
	var v16 := m.u16(o + F_VALUES + 2 * V_16)
	if v16 == 0xf or v16 == 0xd or m.u16(o + F_VALUES + 2 * V_STATE) == 0x4d:
		if ((a - 1) & 0xffff) < 0x1d and m.f32(own + F_DIST) < 2.0:
			swap = 1
		if a == 0x24:
			if ((key - 5) & 0xffff) < 2:
				swap = 1
			elif 1.0 < m.f32(own + F_DIST) and m.s16(o + F_CHAR) == CHAR_YOSHIMITSU:
				var mo := m.s16(o + F_CH1_MOTION)
				if mo == 0x26c or mo == 0x26f:
					swap = 2
	if swap != 0:
		if 0.5 < vm.rng.ai_float():
			var g := flat_length(own + F_PLACE)
			var h := vm.rng.ai_float()
			a = 0x37
			if not (g < _add(_add(h, h), 1.5)) and swap != 2:
				a = 0x38
		else:
			a = 0x24
	var mo2 := m.s16(o + F_CH1_MOTION)
	if (m.s16(o + F_CHAR) == CHAR_IVY and (mo2 == 0x1d7 or mo2 == 0x204 or mo2 == 0x1dd) and (key == 0x71 or key == 100)
			and ((a - 1) & 0xffff) < 0x1d):
		if vm.rng.ai_float() < 0.5:
			a = 0x20
	if a >= 1 and a <= ACTION_LAST:
		_start_table(b, a)


## The start table's handlers: 1 .. 0x1d FUN_00243268(b, a, 1 << (a - 1)) (whose FUN_00243320 rewrites `+0x14ec`), FUN_002432a8,
## FUN_00244b70 (`+0x156c` = 0, its 0 into `+0x1654`), FUN_00243630; 0x10 also FUN_00243320(b, 0x10, 9999) and the count
## `+0x165c` drawn by the level (COUNT_10, 0 from level 5).  0x1e .. 0x45: FUN_002432a8, then the tactic's own start but for 0x1f
## and 0x2c, which have none.
func _start_table(b: int, a: int) -> void:
	if a <= 0x1d:
		m.w32(b + B_TACTIC_BIT, 1 << (a - 1))
		tactic_id(b, a, -1)
		history(b, a)
		if a == 0x10:
			tactic_id(b, 0x10, 9999)
		m.w32(b + B_START_A, 0)
		m.w32(b + B_SECOND, 0)
		for k in 3:
			m.w32(b + B_START_B + 4 * k, 0)
		if a == 0x10:
			var lv := level(b)
			var n := 0
			if lv < COUNT_10.size():
				n = maxi(COUNT_10[lv][0] - vm.rng.ai_rand(COUNT_10[lv][1]), 0)
			m.w32(b + B_COUNT_10, n)
		return
	history(b, a)
	if a != 0x1f and a != 0x2c:
		tactic_start(b, a)


## ================================================================================================ the level and the fallbacks

## FUN_0022daf8: the effective level clamp(`+0x15fc` + FUN_0022da48, 0, 6); FUN_0022da48: +1 in tactic 6 and -1 in tactic 7 while
## the own life bar shows below half.
func level(b: int) -> int:
	var adj := 0
	var t := m.s32(b + AiBrain.B_TACTIC)
	if (t == 6 or t == 7) and _div(m.f32(m.u32(b + B_FIGHTER) + F_LIFE_SHOWN), LIFE_FULL) < 0.5:
		adj = 1 if t == 6 else -1
	return clampi(GameRng.w32(m.s32(b + AiBrain.B_LEVEL) + adj), 0, LEVEL_MAX)


## FUN_0022f0f0: action 0x44's weight by the level, 0 for the keys 0x1f .. 0x26.
func fallback_a(b: int, key: int) -> int:
	var lv := level(b)
	if (key & 0xffff) > 0x1e and (key & 0xffff) < 0x27:
		return 0
	return FALLBACK_A[lv] if lv < FALLBACK_A.size() else 0


## FUN_0022f1a0: action 0x45's.
func fallback_b(b: int, key: int) -> int:
	var lv := level(b)
	if (key & 0xffff) > 0x1e and (key & 0xffff) < 0x27:
		return 0
	return FALLBACK_B[lv] if lv < FALLBACK_B.size() else 0


## FUN_0022f240: action 0x25's weight: 0 against value 0x16 0x10 / 0x11 or value 0x2a 0xe; with the opponent's motion live, in
## range (FUN_002509a0 1) and seen at least 15 - level times (the move memory) SEEN_WEIGHT by the level, x 3 against value 0x16
## 0xd / 0xf; 0 for the keys of SEEN_NONE.
func fallback_seen(b: int, key: int) -> int:
	var o := m.u32(b + B_OPPONENT)
	var v16 := m.u16(o + F_VALUES + 2 * V_16)
	if v16 == 0x10 or v16 == 0x11 or m.u16(o + F_VALUES + 2 * V_2A) == 0xe:
		return 0
	var w := 0
	if AiEvents._live(m, o + F_CH1):
		var mo := m.s16(o + F_CH1_MOTION)
		var own := m.u32(b + B_FIGHTER)
		if in_range(own) != 1:
			return 0
		var lv := level(b)
		if seen(own, mo, SEEN_COUNT - lv):
			w = SEEN_WEIGHT[lv]
	v16 = m.u16(o + F_VALUES + 2 * V_16)
	if v16 == 0xf or v16 == 0xd:
		w *= 3
	if SEEN_NONE.has(key & 0xffff):
		w = 0
	return w


## FUN_00242af8(0x452930, f, motion, n): whether f's side remembers `motion` (s16 +4 of its 32 entries) with a count (u16 +6) of at
## least n.
func seen(f: int, motion: int, n: int) -> bool:
	var base := AiBrain.MOVE_MEMORY + m.s8(f + F_SIDE) * MOVES_PER_SIDE
	for i in MOVES:
		if m.s16(base + i * 0xc + 4) == motion and m.u16(base + i * 0xc + 6) >= n:
			return true
	return false


## FUN_00250928: the reach of resource id `id`.
static func reach(id: int) -> float:
	if id - 1 >= 0 and id - 1 < RANGE_IDS and RANGE_TABLE.has(id):
		return _bits(RANGE_TABLE[id])
	return RANGE_DEFAULT


## FUN_00250958.
static func spread(a: int, b: int) -> int:
	var d := a - b
	if a >= 0 or b >= 0:
		if a < 1:
			return 0
		if b < 1:
			return a + b if b < 0 else 0
	return absi(d)


## FUN_002509a0(f, out): whether the opponent's attack reaches f: 0 against the opponent's value 0x16 9 with value 3 8, or in own
## value 0x16 0x23; it stores the opponent's bearing and motion for the side (DAT_00453650 / DAT_00453658), then -1 without an
## attack record, a live channel or once the motion's clock passed the record's last frame; -2 for a record without bearing windows
## (+0x50 .. +0x53: 0x8181, both 0, or the reach +0x54 0 / -1), a missing window copied from the other (the record is written);
## 0 out of reach ((distance - FUN_00250928(own id)) x 1000 above the reach); then 1 when the bearing is inside the window
## (near below 2000: the near and far windows' outer bounds, widened by 1/120 when they span less than 4 and own value 0xa is not
## 4 .. 7; farther: the far window, widened by 1/72 x (3000 - d) / 1000 below 3000, or by 1/120 when it spans less than 4, neither
## in value 0xa 4 .. 7 or against an opponent's attack id 0x10 .. 0x1f / 0x30 .. 0x3f), else -3.  `out` (an address) takes the
## motion.
func in_range(f: int, out := 0) -> int:
	if f == 0:
		return 0
	var o := m.u32(f + F_OPP)
	if m.u16(o + F_VALUES + 2 * V_16) == 9 and m.u16(o + F_VALUES + 2 * V_STATE) == 8:
		return 0
	if m.u16(f + F_VALUES + 2 * V_16) == 0x23:
		return 0
	var side := m.s8(f + F_SIDE)
	var rec := m.u32(o + F_ATTACK)
	var mo := m.u16(o + F_CH1_MOTION)
	m.w32(OPP_BEARING + 4 * side, m.u32(o + F_BEARING))
	m.w16(OPP_MOTION + 2 * side, mo)
	if rec == 0 or not AiEvents._live(m, o + F_CH1):
		return -1
	if float(m.s16(rec + A_LAST)) < m.f32(o + F_CH1_CLOCK):
		return -1
	var d := _cvt_w(_mul(_add(m.f32(f + F_DIST), -reach(m.s16(f + F_RESOURCE))), 1000.0))
	if out != 0:
		m.w16(out, mo)
	var near := m.u16(rec + A_RANGE)
	var far := m.u16(rec + A_RANGE + 2)
	if near == 0x8181 or far == 0x8181 or m.s16(rec + A_REACH) == -1 or (near == 0 and far == 0) or m.s16(rec + A_REACH) == 0:
		return -2
	if near == 0:
		m.w8(rec + A_RANGE, m.u8(rec + A_RANGE + 2))
		m.w8(rec + A_RANGE + 1, m.u8(rec + A_RANGE + 3))
	elif far == 0:
		m.w8(rec + A_RANGE + 2, m.u8(rec + A_RANGE))
		m.w8(rec + A_RANGE + 3, m.u8(rec + A_RANGE + 1))
	var v_a := m.u16(f + F_VALUES + 2 * V_A)
	var turning := v_a >= 4 and v_a < 8
	var mid := false
	var orec := m.u32(o + F_ATTACK)
	if orec != 0:
		var id := m.u16(orec + A_ID) & 0xfff
		mid = (id >= 0x10 and id < 0x20) or (id >= 0x30 and id < 0x40)
	var lo := mini(mini(m.s8(rec + A_RANGE), m.s8(rec + A_RANGE + 2)), -1)
	var hi := maxi(maxi(m.s8(rec + A_RANGE + 1), m.s8(rec + A_RANGE + 3)), 1)
	var fb := m.f32(OPP_BEARING + 4 * side)
	var lead := 0.0
	if m.s16(rec + A_REACH) < d:
		return 0
	if d < 2000:
		if spread(hi, lo) < 4 and not turning:
			lead = NEAR_LEAD
		if not (_add(_mul(float(lo), BEARING_STEP), -lead) < fb):
			return -3
		return 1 if fb < _add(_mul(float(hi), BEARING_STEP), lead) else -3
	if not turning and not mid:
		if d < 3000:
			lead = _mul(_div(_add(1000.0, -float(d - 2000)), 1000.0), FAR_LEAD)
		elif spread(hi, lo) < 4:
			lead = NEAR_LEAD
	var lo2 := mini(m.s8(rec + A_RANGE + 2), -1)
	var hi2 := maxi(m.s8(rec + A_RANGE + 3), 1)
	if _add(_mul(float(lo2), BEARING_STEP), -lead) < fb and fb < _add(_mul(float(hi2), BEARING_STEP), lead):
		return 1
	return -3


const BEARING_STEP := 0.0078125           # the windows' unit, 1/128 turn
const NEAR_LEAD := 0.00833333283662796    # the word 0x3c088888 (1/120 chopped)
const FAR_LEAD := 0.0138888880610466      # 0x3c638e38 (1/72)


## FUN_001030f8: the length of a vector's x / z (mula.s / madd.s, sqrt.s to the nearest as `_div`).
func flat_length(v: int) -> float:
	var x := m.f32(v)
	var z := m.f32(v + 8)
	return EeMem.f(sqrt(StageAnim.chop_add(StageAnim.chop(x * x), StageAnim.chop(z * z))))


## ================================================================================================ float helpers

static func _bits(u: int) -> float:
	var p := PackedByteArray()
	p.resize(4)
	p.encode_u32(0, u)
	return p.decode_float(0)


static func _mul(a: float, b: float) -> float:
	return StageAnim.chop(a * b)


## div.s: to the nearest float32 (the emulator's quotients and square roots round to the nearest, its divide rounding mode, while
## its products and sums chop, as BattleRules / Legend found; the mood's mean +0x162c equals the game's on every frame of
## ai_standard1.json only so, the area distances of AiArea too).  x / 0 is the largest float: a channel standing still (rate 0) could give a NaN.
static func _div(a: float, b: float) -> float:
	return EeMem.div(a, b)


static func _add(a: float, b: float) -> float:
	return StageAnim.fpu_add(a, b)


## cvt.w.s: toward zero, clamped to int32.
static func _cvt_w(x: float) -> int:
	if is_nan(x):
		return 0x7fffffff
	return int(clampf(x, -2147483648.0, 2147483647.0))
