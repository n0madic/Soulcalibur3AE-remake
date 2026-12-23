class_name Ai
extends RefCounted
## The computer players in a bout (docs/07-fighter-state-and-move-system.md 1.6 and 3.3, docs/06-combat-logic.md 9): the brains
## (AiBrain), the command VM (AiVm), think (AiThink) and the situation keys (AiEvents) on the bout's EeMem, run where the game
## runs them (B03):
## * `start(humans)`: sc3_match_state_reset's FUN_00231700 for both fighters, then each side's command file (the a1 slot
##   resource id x 8, the viewer's res://assets/ai/cmd_NNNN.bin) loaded at CMD_AT + side x CMD_SIDE and the loader task's set-up
##   chain (AiBrain.load).  The game loads both sides' files, a human's too (its brain's mood seeding draws libc like the
##   computer's); `humans` marks the sides a player drives.
## * `fight_start()` sc3_phase2_fight's first tick (phase time 0): FUN_0019f9c0 for P1 then P2 (the full reset with the stage's
##   area polygon, the mood seeding), then FUN_00242940 (AiEvents.reset); `fight_tick()` its FUN_00242978 (AiEvents.tick) on each
##   tick, the first included, while the pause controller's word 0x419d74 is 0 (FUN_001997d0; always 0 in the arcade, whose
##   controller state is only 0 or 4: the first tick's FUN_001995d0(.., 3) resets it, no delay, docs/07 1.9), skipped under the
##   result lock (RoundFlow.fight's order).
## * `feet_step()` the AI half of the feet task FUN_001ddc58 (Bout.world_step, after the feet's contacts): where the task runs
##   the feet (the world's tasks live, the freeze DAT_00419838 is 0, its count +0x28 above 2: RoundFlow.world_feet), outside the
##   phases 0x14 / 0x15, with neither fighter held (+0x22c4), both ready (sc3_fighter_ready(f, 1), HitResolve.ready) and the
##   memory profile DAT_00419d02 not 2, each fighter whose status flag 0x1e (+0x238e) is set goes through the dispatcher
##   `control` (FUN_00237a00 -> FUN_00237a48), P1 first.  A human's control type is 1 where Bout.player_pads wrote it and 2
##   where it did not (a bare Bout), so the dispatcher reads the `humans` sides as the game's type 1 (no input).
## The training dummies' types run AiDummy (docs/07 1.14); the dispatcher's paths not ported (the demo input 0x41, the dummy
## tables of types the arcade never writes) and the AI's own gaps are counted in `unknown` (AiBrain's: name -> calls); a side
## without its command file counts a gap and gets no input from the AI.

const CMD_AT := 0x1d00000                 # the command files' buffers (the game's +0x3de0; free memory in the port's map:
                                           # the common KH11 runs from 0x1a00000, the stage table from 0x1c00000)
const CMD_SIDE := 0x40000                 # the largest a1 command file is 0x286f0 bytes
const CMD_PATH := "res://assets/ai/cmd_%04d.bin"
const SLOTS_PER_ID := 8                   # the a1 slot of a resource id (docs/07 1.6)
const FILE_FRAMES := 6                    # phase 1's frame a reloaded side's file is in (the disc's time: 6, 6 and 5 in the capture
                                          # reload_standard1.json)
const LAST_TYPE := 0x30                   # the side object's last control type (+0x30 + side x 4), the word two slots on cleared
const G_PROFILE := MotionVM.G_MODE        # DAT_00419d02: the memory profile, 2 while a battle loads
const PROFILE_LOAD := 2
const G_PAUSE := BoutCamera.PAUSE         # the pause controller 0x419d54's +0x20 (FUN_001997d0)
const F_HELD := 0x22c4                    # the feet task runs nothing while a fighter's byte is set
const F_INPUT := 0x238e                   # status flag 0x1e: the fighter takes input this frame (MotionVM.pad_frame)
const F_PADS := [0x22d8, 0x22dc, 0x22e8, 0x22ec]   # type 4 copies the opponent's
const PHASES_OFF := [0x14, 0x15]         # the feet task's phases without the fighters' part
const TYPE_HUMAN := 1
const TYPE_AI := 2
const AI_TYPES := [0x2e, 0x40]            # 2 and 0x2e .. 0x40: FUN_00231650
const TYPE_COPY := 4
const TYPE_DEMO := 0x41
const NO_INPUT := [0, 1, 3, 0x2a, 0x2d]
const DUMMY_TYPES := [AiBrain.DUMMY_STAND, AiBrain.DUMMY_GUARD]   # the dummy types the arcade writes

var brains: AiBrain
var cmd: AiVm
var think: AiThink
var vm: MotionVM
var m: EeMem
var humans := [false, false]
var loaded := [false, false]              # the side has its command file (else the dispatcher gives it no input)
var coming := [0, 0]                      # the bytes of a side's file that `load_missing` asked for, 0 once it is in (`file_in`)
var unknown: Dictionary:
	get:
		return brains.unknown


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m
	brains = AiBrain.new(vm)
	brains.map_globals()
	cmd = AiVm.new(brains)
	think = AiThink.new(cmd)
	think.map_globals()


## The match's start for both fighters (P1, P2 at the bout's fighter table): the match reset, then each side's command file and
## set-up.  `files` (side -> PackedByteArray) stands in for the viewer's files (a test's); a side without one reads CMD_PATH.
func start(p1: int, p2: int, human_sides: Array, files := {}) -> void:
	humans = human_sides.duplicate()
	brains.set_fighters(p1, p2)
	for f in [p1, p2]:
		brains.match_reset(f)
	for side in 2:
		load_side(side, files.get(side, PackedByteArray()))
		if loaded[side] and not humans[side]:
			m.w32(brains_fighter(side) + AiBrain.F_TYPE, TYPE_AI)   # FUN_001b1980: type 2 for the computer's fighters


## Side `side`'s fighter object (the brains' table).
func brains_fighter(side: int) -> int:
	return m.u32(AiBrain.FIGHTERS + 4 * side)


## FUN_001aa788 [B03] on side `side`: its brain set up and the command file of its fighter's resource id (`file`, or CMD_PATH's)
## loaded, the word +0x26d8 at 1.  The set-up runs once the file has `arrived`, or at `file_in`.
func load_side(side: int, file := PackedByteArray(), arrived := true) -> void:
	var f := brains_fighter(side)
	var res := m.s16(f + AiBrain.F_RESOURCE)
	if file.is_empty() and res >= 0:
		var path := CMD_PATH % (res * SLOTS_PER_ID)
		if FileAccess.file_exists(path):
			file = FileAccess.get_file_as_bytes(path)
	m.w32(f + RoundFlow.F_AI_SET, 1)
	loaded[side] = not file.is_empty()
	if loaded[side]:
		brains.load(f, CMD_AT + side * CMD_SIDE, file, arrived)
		coming[side] = 0 if arrived else file.size()
	else:
		brains._gap("command file of resource %d" % res)


## FUN_001aa7c8 [B03] at phase 1's frame 0: the sides whose word +0x26d8 a reload zeroed (RoundFlow.reload), P1 first unless it
## is a player's (+0x22c6 0).  Regression: Olcadan's new fighter would be played by the command file of the round before.
func load_missing() -> void:
	for side in ([1, 0] if m.u8(brains_fighter(0) + RoundFlow.F_SIDE_KIND) == 0 else [0, 1]):
		var f := brains_fighter(side)
		if m.has(f + RoundFlow.F_AI_SET, 4) and m.s32(f + RoundFlow.F_AI_SET) == 0:
			load_side(side, PackedByteArray(), false)


## Phase 1's frame FILE_FRAMES: the files `load_missing` asked for are in; their set-up makes the brains ready (+0x3de4).
func file_in() -> void:
	for side in 2:
		if coming[side] > 0:
			brains.setup(brains_fighter(side), coming[side])
			coming[side] = 0


## sc3_phase2_fight's first tick: FUN_0019f9c0 for P1 then P2, then FUN_00242940.  The game always has both files in; a side the
## port left without one is skipped (its reset would read the tactics table of no file).
func fight_start() -> void:
	for side in 2:
		if loaded[side]:
			brains.bout_start(m.u32(AiBrain.FIGHTERS + 4 * side))
	AiEvents.reset(brains)


## sc3_phase2_fight's FUN_00242978 while the pause controller's word is 0.
func fight_tick() -> void:
	if not m.has(MotionVM.g(G_PAUSE), 4) or vm.gs32(G_PAUSE) == 0:
		AiEvents.tick(brains)


## FUN_001ddc58's AI half (see the header), where the feet task runs the feet; `ready` = sc3_fighter_ready(f, 1) of a fighter.
func feet_step(ready: Callable) -> void:
	if vm.gs32(MotionVM.G_PHASE) in PHASES_OFF:
		return
	var p1 := m.u32(AiBrain.FIGHTERS)
	var p2 := m.u32(AiBrain.FIGHTERS + 4)
	if m.u8(p1 + F_HELD) != 0 or m.u8(p2 + F_HELD) != 0:
		return
	if not ready.call(p1) or not ready.call(p2) or vm.gs16(G_PROFILE) == PROFILE_LOAD:
		return
	for f in [p1, p2]:
		if m.u8(f + F_INPUT) != 0:
			control(f)


## FUN_00237a48's first step: the side object's last type (its neighbour word two slots on cleared when the type changes);
## returns the type the dispatch goes by.
func note_type(f: int) -> int:
	var side := m.s8(f + AiBrain.F_SIDE)
	var last := AiBrain.side_object(side) + LAST_TYPE + side * 4
	var t := m.s32(f + AiBrain.F_TYPE)
	if side < 2 and humans[side]:
		t = TYPE_HUMAN                    # a bare Bout leaves type 2 on a human (see the header)
	if m.s32(last) != t:
		m.w32(last + 8, 0)
	m.w32(last, t)
	return t


## FUN_00237a00 / FUN_00237a48: the side object's last type (note_type), then by the control type: none (0, 1, 3, 0x2a, 0x2d,
## and the port's human sides), the AI step FUN_00231650 (2, 0x2e .. 0x40), the opponent's pad words copied (4), the demo input
## FUN_001a4510 (0x41), the training dummies FUN_002370a8 (the rest).
func control(f: int) -> void:
	var side := m.s8(f + AiBrain.F_SIDE)
	var t := note_type(f)
	if t in NO_INPUT:
		return
	if t == TYPE_AI or (t >= AI_TYPES[0] and t <= AI_TYPES[1]):
		if side < 2 and not loaded[side]:
			return
		think.step(f)
	elif t == TYPE_COPY:
		var o := m.u32(f + AiBrain.F_OPP)
		for a in F_PADS:
			m.w32(f + a, m.u32(o + a))
	elif t == TYPE_DEMO:
		brains._gap("demo input FUN_001a4510")
	elif not (t in DUMMY_TYPES and AiDummy.step(cmd, m.u32(AiBrain.side_object(side) + 0xc0))):
		brains._gap("dummy type 0x%x" % t)
