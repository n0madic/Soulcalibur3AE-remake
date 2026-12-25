class_name FighterMotion
extends RefCounted
## One fighter of a bout (Bout: one EE memory model and motion-script VM, remake/engine/motion_vm.gd) set up the way the game
## sets it up: its KH11 motion table (motions glb `extras.sc3_kh11.table`), the common input command table (`commands`) and
## reaction table (`reactions`), the clip packs of the banks (bank 0 the fighter's own pack, 1..3 a5/0000's, 4 a5/0003's:
## `frames` / `common_frames` / `ivy_frames`).  Bout.add makes it, as side 0 (P1) or 1 (P2); Bout steps both sides.  The pose layers it leaves
## (FighterPose) and the position / facing place the model.  The fields set in
## `_spawn` are those sc3_fighter_spawn (0x1d6280), FUN_001b3f18, FUN_001c47e8 and the round start leave for the motion
## system (the values of a round-start capture, tools/motion_capture.py), the rest of the 0x1e180-byte object stays 0.

const KH11_AT := 0x01000000              # where the KH11 tables are mapped (outside the fighters and globals), KH11_SIDE per side
const KH11_SIDE := 0x00400000
const COMMANDS_AT := 0x01800000           # the common input command table (a5/0000 chunk 6), shared
const REACTIONS_AT := 0x01880000          # the reaction table (a5/0000 chunk 3: u32 count + 0x34-byte entries), shared
const PARAMS_AT := 0x01900000             # the fighter-info record per side (+0x234c): FighterInfo.record of its id
## `eval_flags` by the event block's word of the side in the scenes' phases (FUN_001df448).
const EVENT_FLAGS := [FighterPose.EVAL_ROOT_KEPT, FighterPose.EVAL_ROOT_HEIGHT, FighterPose.EVAL_ROOT_UNSCALED]
const F_SCENE_FLAG := MotionVM.F_FLAGS + 8  # +0x2378: the a3 scene's flag 8 (EndingScene.FLAG_SCENE): no root motion, `eval_flags` 0
const PARAMS_SIDE := 0x40
const WEAPON_AT := 0x01910000             # a zeroed weapon object per side (+0x22d4: FUN_001e6c10 needs one, FUN_001e6838 writes +0x6a)
## The head of the weapon's model file per side, the object's +0x50 (command 4050, MotionCmd.weapon_weight): version 9014 and
## the table of weight words +0x44 at WEAPON_FILE_TABLE, empty for every arcade weapon.  Of the WEAP groups 368 .. 607 the 227 files of version 9014
## have an empty table, Night Terror's 592 .. 597 one word (entry 1, 1.0) and 590 / 591 / 598 / 599 (version 9000) none
## (formats/motion-commands.md 4050); no script but Lizardman's calls 4050 and no other code touches a weapon's table (the
## other writers work on the stage model), so Night Terror's word keeps its file value and the empty table is every weapon's here,
## but for the console's files with the four severed tails (tools/console_assets.py; extras.sc3_weapon.weights): their words 1 .. 4,
## of which the script 0 of his demonstration's pack leaves the one of the costume on (`words_off`).
const WEAPON_FILE_AT := 0x01918000
const WEAPON_FILE_VERSION := [9, 14]      # bytes 0, 1: 1000 x 9 + 14
const WEAPON_FILE_TABLE := 0x48
const WEAPON_FILE_WORDS := 0x80           # .. and the words themselves
const SHAPES_AT := 0x01920000             # the collision shape objects (HitShapes), SHAPES_SIDE bytes per side
const SHAPES_SIDE := 0x4000
const PACK_OWN := 0x02000000              # pack addresses: keys the VM passes back (only compared, never read); PACK_SIDE per side
const PACK_SIDE := 0x10000
const PACK_COMMON := 0x02100000
const BANK_MIRROR := 8                    # a clip id with bit 15 (mirrored) reads pack slot 8 + its bank (FUN_001b5b40)
const PACK_SELECT := 0x02200000           # the select's MOTION pack in bank 2 (kh11 `select_frames`), PACK_SIDE per side
const PACK_EVENT := 0x02400000            # an a3 scene's MOTION chunk in bank 3 (FUN_001e2ed8(f, 3, chunk 1): EndingScene), PACK_SIDE per side
const PACK_IVY := 0x02300000              # bank 4 of every fighter: chunk 1 of DAT_00429d88, a5/0003 "IVY COMMON MOTION" (kh11 `ivy_frames`)
const BANK_IVY := 4
const BANK_MIRRORED := 5                  # the mirrored slots 8 .. 12 hold the opponent's banks 0 .. 4, 13 .. 15 none (as 5 .. 7)
const STAND := 0.945                      # body point height over the floor (+0x4454 at a round start)
const FLAG_GRAVITY := 0x1f                # status flag (+0x238f): gravity acts on the vertical inertia
const F_SPRING_RESET := 0x22a0            # the springs' reset request (FUN_001e8f60 sets it, the 2nd task takes it: `take_spring_reset`)
const F_WEAPON_SCALES := 0x1660       # the weapon slots' scale vectors, 0x10 a slot (FUN_001e9258)
const RESET_SLOTS := [0x1dc0, 0x1df0, 0x1e20, 0x1e50, 0x1e80, 0x1eb0, 0x1ee0, 0x1f10]   # round_init: 8 points (0, 0, 0, 1)
const CONTACT_BYTES := 0xe0               # round_init: the contact block +0x1f30 .. +0x200f (0xc0 memset, then +0xc0 .. +0xdc)
const RESET_VALUES := [[0xb, 0], [0, 1], [1, 1], [3, 0], [4, 0], [2, 0], [7, 1], [8, 1], [9, 0], [10, 0], [0x12, 0], [0x1d, 0],
		[0x22, 0], [0x11, 0]]                    # round_init: FUN_001d6918's status values, in its order
const RESET_CHANNELS := [[4, 1.0], [3, 1.0], [5, 1.0], [9, 0.0], [10, 0.0]]   # ... and blend channels (at once)
const MOOD_KIND := {0x31: 1, 0x98: 5}     # ... value 0x22 of these fighters (0x29 .. 0x2c: 4)
const CLASS_NO_EFFECTS := 6               # the fighter-info byte 7 (FUN_001b1c38) whose reset skips the effects
const G_HELD := 0x5239d8                  # DAT_005233d8 [B03]: FUN_001b5188 clears it at every reset
const LOOK_WEIGHT := 65.0
const LOOK_WEIGHT_MAX := 500.0
const LOOK_RATE := 0.19999999
const LOOK_STEP := 0.041666664
## Raw pad bits (docs/07 section 3.2): up, down, back, forward, A, B, K, G.
const PAD_UP := 0x2000
const PAD_DOWN := 0x1000
const PAD_BACK := 0x0800
const PAD_FORWARD := 0x0400
const PAD_A := 0x0200
const PAD_B := 0x0100
const PAD_K := 0x0020
const PAD_G := 0x0040

var bout: Bout
var side := 0
var vm: MotionVM
var m: EeMem
var f := MotionVM.P1
var effects: Array = []                  # [fighter, id, args, times, Bout.posed] of the commands the port hands on (this tick)
var libs: Array = [null, null, null, null, null]   # [the fighter's clips (bank 0), the common clips (banks 1..3), the select's (bank 2), an a3
                                                 # scene's (bank 3), IVY COMMON MOTION's (bank 4)]
var clip_yaw: Array = [{}, {}, {}, {}, {}]   # [own, common, select, scene, Ivy's common] motions glb extras.sc3_clip_yaw (MotionVM.root_base)
var clip_ik: Array = [{}, {}, {}, {}, {}]    # the same banks' extras.sc3_ik, here for each clip's `step` and unit (RootKeys)
## The fighter's model is loaded (+0x5350 = 5): its 1ST task runs (FUN_001e4bd0 returns at once otherwise; Bout.step skips it).
## A select preview's side waiting for its files stands as the opponent, placed by the select but not stepped.
var loaded := true
var _last_pad := 0


## kh11: motions glb extras.sc3_kh11 (with `select_frames`: a select preview's, SelectPreview.kh11: bank 2 = the select's
## MOTION pack); pos / facing: the start placement (facing in turns); into: the bout this fighter joins as its next side; own /
## common: the AnimationLibraries of the fighter's motions glb and of motions_0000.glb (root motion).  Without `into` an
## unbound object for `bind`.
func _init(kh11: Dictionary = {}, pos := Vector3.ZERO, facing := 0.0, into: Bout = null, own: AnimationLibrary = null,
		common: AnimationLibrary = null) -> void:
	if into != null:
		spawn(into, into.sides.size(), kh11, pos, facing, own, common)


## sc3_fighter_spawn's set-up of side `slot` (0 P1, 1 P2) of `into` (its object as it stands: Bout.respawn zeroes it first), in
## that side's place among the bout's sides; the arguments as `_init`'s.
func spawn(into: Bout, slot: int, kh11: Dictionary, pos: Vector3, facing: float, own: AnimationLibrary = null,
		common: AnimationLibrary = null) -> void:
	bind(into, MotionVM.P1 if slot == 0 else MotionVM.P2, own, common, slot)
	_map_pack(kh11)
	for t in [[COMMANDS_AT, "commands"], [REACTIONS_AT, "reactions"]]:   # shared: the first side's stay (the other's point there)
		var raw := Marshalls.base64_to_raw(kh11.get(t[1], ""))
		if not raw.is_empty() and not m.has(t[0], 4):
			m.add(t[0], raw)
	alloc_weapon(m, side, kh11.get("weapon_weights", []))
	vm.packs[PACK_COMMON] = PackedInt32Array(kh11.get("common_frames", []))
	if kh11.has("ivy_frames"):                    # one pack of the whole bout (DAT_00429d88): a side without it keeps the other's
		vm.packs[PACK_IVY] = PackedInt32Array(kh11.ivy_frames)
	var fid := int(kh11.get("fighter_id", 0)) if kh11.get("fighter_id") != null else 0
	var res := int(kh11.get("resource_id", fid))               # Olcadan's differs: the random pick (FighterRig.own_pack)
	m.add(PARAMS_AT + PARAMS_SIDE * side, info_record(fid))
	_spawn(f, MotionVM.P2 if side == 0 else MotionVM.P1, side, fid, res, pos, MotionQuery.wrap_turn(facing))
	if kh11.has("variant"):
		set_loadout(int(kh11.variant), int(kh11.get("weapon", 0)))
	if kh11.has("weapon_words"):                  # a flow's bout: the side's last WEAP-file index (GameFlow.load_weapon_words)
		m.w16(f + 0x235a, int(kh11.weapon_words[0]))
		m.w16(f + 0x235c, int(kh11.weapon_words[1]))
	WeaponEffects.init_block(vm, f, m.s16(f + MotionVM.F_RES_ID), m.s16(f + 0x235a))   # the weapon loader's FUN_001e04a8
	if kh11.has("select_frames"):                 # sc3_fighter_spawn while the select runs: bank 2 = chunk 1 of DAT_00429d84
		vm.packs[PACK_SELECT + PACK_SIDE * side] = PackedInt32Array(kh11.select_frames)
		m.w32(f + MotionVM.F_PACKS + 8, PACK_SELECT + PACK_SIDE * side)
	vm.motion_start(0.0, f, 0, 0, -1, -1, 0, 1)
	vm.motion_start(0.0, f, 1, -1, -1, -1, 0, 1)


## The side's motion pack `kh11`: its KH11 table and its clips' lengths (bank 0, which is the opponent's bank 8 too).
func _map_pack(kh11: Dictionary) -> void:
	var table := Marshalls.base64_to_raw(kh11.get("table", ""))
	m.add(KH11_AT + KH11_SIDE * side, table)
	if table.is_empty():                           # a fighter without its KH11 data (the tests' model-less ones): read as absent
		m.absent(KH11_AT + KH11_SIDE * side, KH11_SIDE)
	vm.packs[PACK_OWN + PACK_SIDE * side] = PackedInt32Array(kh11.get("frames", []))


## The random fighter's next files on this fighter as it stands (phase 0xa's loads, RoundFlow.reload; docs/04 2.2.1 "Olcadan's
## reload"): the pick's resource ids (FUN_001d5fa8, +0x2326 by the pick FUN_001a1568), the weapon object anew (FUN_001e27c8,
## which also zeroes the weapon's bone context +0xbc4 .. +0xc2f, no words of the port's), the weapon index 7 (the loader's state
## 1; +0x235c keeps its own) and its ability block, the motion pack `kh11` (FighterRig.pack_for) with its clips `own`.  Its round
## wins, its life and what else the object holds stay: Bout.respawn zeroes them.  [C code + capture reload_standard1.json]
func new_files(kh11: Dictionary, own: AnimationLibrary) -> void:
	_map_pack(kh11)
	libs[0] = own
	_resource(vm, f, int(kh11.get("resource_id", kh11.get("fighter_id", 0))))
	alloc_weapon(m, side, kh11.get("weapon_weights", []))
	m.w16(f + 0x235a, Roster.RANDOM_WEAPON)
	WeaponEffects.init_block(vm, f, m.s16(f + MotionVM.F_RES_ID), Roster.RANDOM_WEAPON)


## FUN_001d5fa8 and its callers' +0x2326: the resource id `res` (the pack's and weapons' fighter) in its three words and in the
## status value 0x1a, which command 59 compares, value 0x1c 0.  Not ported: the ids 0x28 .. 0x2a, whose +0x2324 is another's
## (no such file in the port).  [C code]
static func _resource(machine: MotionVM, fi: int, res: int) -> void:
	for a in [MotionVM.F_RES_ID, WeaponTable.F_LAYER_ID, 0x2326]:
		machine.m.w16(fi + a, res)
	machine.set_value(fi, 0x1a, res, 4)
	machine.set_value(fi, 0x1c, 0, 4)


## This object as fighter `fi` of `into` as it stands (a spawned fighter, or a loaded state's: Bout(vm)), as side `slot` (the
## next side by default; an existing side's place is taken over).
func bind(into: Bout, fi: int, own: AnimationLibrary = null, common: AnimationLibrary = null, slot := -1) -> void:
	bout = into
	side = bout.sides.size() if slot < 0 else slot
	f = fi
	if side < bout.sides.size():
		bout.sides[side] = self
	else:
		bout.sides.append(self)
	m = bout.m
	vm = bout.vm
	libs = [own, common, null, null, null]
	task_2nd = HitReact.new(vm)


## The weapon object of `side` (zeroed) and the head of its model file at the object's +0x50 (WEAPON_FILE_AT: the version and
## the table of weight words, one entry per `weights`, null for a null pointer; empty by default); returns the object's address.
static func alloc_weapon(mem: EeMem, side: int, weights := []) -> int:
	var obj := WEAPON_AT + 0x100 * side
	var file := WEAPON_FILE_AT + 0x100 * side
	mem.alloc(obj, 0x100)
	mem.alloc(file, 0x100)
	mem.w8(file, WEAPON_FILE_VERSION[0])
	mem.w8(file + 1, WEAPON_FILE_VERSION[1])
	mem.w32(file + MotionCmd.MODEL_TABLE, file + WEAPON_FILE_TABLE)
	mem.w32(file + WEAPON_FILE_TABLE, weights.size())
	for i in weights.size():
		if weights[i] != null:
			mem.w32(file + WEAPON_FILE_TABLE + 4 + 4 * i, file + WEAPON_FILE_WORDS + 4 * i)
			mem.wf(file + WEAPON_FILE_WORDS + 4 * i, weights[i])
	mem.w32(obj + 0x50, file)
	return obj


## The entries of the table of weight words in fighter `fi`'s weapon file whose word is 0, as bits (FighterRig.show_drawn); 0 for a
## fighter without the port's weapon object (a loaded state's).
static func words_off(mem: EeMem, fi: int) -> int:
	var file := WEAPON_FILE_AT + 0x100 * int(fi != MotionVM.P1)
	if not mem.has(file, 0x100):
		return 0
	var off := 0
	for i in mem.s32(file + WEAPON_FILE_TABLE):
		if mem.u32(file + WEAPON_FILE_TABLE + 4 + 4 * i) != 0 and mem.f32(file + WEAPON_FILE_WORDS + 4 * i) == 0.0:
			off |= 1 << i
	return off


## sc3_player_set_fighter's words for the fighter's variant and weapon: the variant k (+0x232e, at most the fighter's limit; the
## scripts' SUBSTATE_IS asks for its low three bits) and the weapon index w (+0x235a / +0x235c; WEAPON_IS, 216 uses in 27 packs).
## The setter gives Olcadan 7 in both words whatever it is passed; the select's confirm stores its own w (k & 1) in +0x235a, which
## every load of his files sets back to 7 (docs/04 2.2.1 "Olcadan's reload").  The captures and loaded states carry the game's own
## words; a bout built from files writes them here, and a flow's bout then the side's last WEAP-file index (the pack table's
## `weapon_words`, GameFlow.load_weapon_words).
func set_loadout(k: int, w: int) -> void:
	var id := m.s16(f + MotionVM.F_ID)
	m.w16(f + 0x232e, Roster.variant_word(id, k))
	m.w16(f + 0x235a, w)
	m.w16(f + 0x235c, Roster.RANDOM_WEAPON if id == Roster.RANDOM_ID else w)


func _spawn(fi: int, o: int, slot: int, fid: int, res: int, pos: Vector3, facing: float) -> void:
	m.w8(fi + 0x22c0, slot)
	m.w8(fi + 0x22c1, slot + 1)
	m.w8(fi + 0x22c2, slot)                        # its pad port (sc3_fighter_init_round)
	m.w8(fi + 0x22c7, 1 - slot)                    # the screen side as the round starts: P1 on the left (read_pad)
	m.w8(fi + 0x2358, 1 - slot)                    # the opponent's side (the round-end decision's index)
	m.w32(fi + MotionVM.F_OPP, o)
	m.w32(fi + 0x2318, 2)                          # decoded like a CPU pad (2 turn steps); Bout.player_pads makes a player
	m.w16(fi + MotionVM.F_ID, fid)
	_resource(vm, fi, res)                             # sc3_player_set_fighter
	m.w16(fi + 0x232a, fid)                            # the id the CHAR package and the voices come from (+0x232c): Olcadan's own
	m.w16(fi + 0x232c, fid)
	m.w32(fi + 0x2340, 1)
	m.w32(fi + RoundFlow.F_READY, 1)               # sc3_fighter_ready: the files are in (the port loads a fighter at once)
	for a in [RoundFlow.F_SHOWN, RoundFlow.F_WEAPON_SHOWN, RoundFlow.F_SHOWN_3]:   # FUN_001e1c20(f, 1) as phase 1 leaves it
		m.w32(fi + a, 1)
	m.w32(fi + 0x234c, PARAMS_AT + PARAMS_SIDE * slot)
	Legend.reset_block(m, fi + WeaponEffects.BLOCK)   # sc3_fighter_init_round: FUN_001e04a8(f, 1, 0), the ability block's reset
	m.w32(fi + Legend.ABILITY, fi + WeaponEffects.BLOCK)
	m.w32(fi + 0x22d4, WEAPON_AT + 0x100 * (slot & 1))
	for i in 2:                                    # FUN_001d6918: the weapon slots' scale vectors at 1, no ramp
		for c in 4:
			m.wf(fi + 0x52f0 + 0x10 * i + 4 * c, 1.0)
			m.wf(fi + 0x5310 + 0x10 * i + 4 * c, 1.0 if c == 3 else 0.0)
			m.wf(fi + 0x5330 + 0x10 * i + 4 * c, 1.0)
	for i in 9:
		for c in 4:
			m.wf(fi + F_WEAPON_SCALES + 0x10 * i + 4 * c, 1.0)
	for i in 14:                                   # blend channels: no ramp
		m.wf(fi + 0x2634 + 4 * i, -1.0)
	for a in [0x2608, 0x260c, 0x2630, 0x3a00, 0x3a04, 0x3a38, 0x3aa0, 0x3aa4, 0x3aa8, 0x4348, 0x434c, 0x4350]:
		m.wf(fi + a, 1.0)
	m.wf(fi + 0x3a0c, 240.0)
	m.wf(fi + 0x3a10, 240.0)
	m.wf(fi + AttractDirector.MAX_LIFE, AttractDirector.FULL)   # FUN_001a0868's at LIFE BAR 100 %, which every battle of the game
	# passes (sc3_set_game_mode) and its scales above are; a bout without Bout.match_setup keeps it (MotionVM.life_tension divides by it)
	m.w32(fi + 0x3a68, 1)
	m.w32(fi + 0x3a6c, 1)
	m.w16(fi + 0x3a54, 0x10)
	for a in [0x3b70, 0x3b74, 0x3b78]:
		m.w32(fi + a, -1)
	var c6 := COMMANDS_AT
	if m.has(c6, 12):
		m.w32(fi + 0x3994, m.u32(c6))
		m.w32(fi + 0x3998, c6 + m.u32(c6 + 4))
		m.w32(fi + 0x399c, c6 + m.u32(c6 + 8))
	if m.has(REACTIONS_AT, 4):                     # the KH11 loader: chunk 3's count and entries (09 section 7)
		m.w32(fi + 0x3c14, m.u32(REACTIONS_AT))
		m.w32(fi + HitReact.TABLE, REACTIONS_AT + 4)
	m.w32(fi + MotionVM.F_KH11, KH11_AT + KH11_SIDE * slot)
	m.w32(fi + MotionVM.F_PACKS, PACK_OWN + PACK_SIDE * slot)
	for b in range(1, 4):
		m.w32(fi + MotionVM.F_PACKS + 4 * b, PACK_COMMON)
	# Bank 4 is IVY COMMON MOTION for every fighter (sc3_fighter_spawn: FUN_001e33c0(f, 4, chunk 1 of DAT_00429d88)); Ivy's own
	# moves play its clips (0x4000 ..).  Banks 8 .. 12 (a mirrored clip, bit 15: sc3_motion_start's mirror, the throws' victim)
	# are the opponent's banks 0 .. 4: its own pack, the common one three times and IVY COMMON MOTION; 5 .. 7 and 13 .. 15 hold
	# none [C: every attract bout read live, 2026-11-28; slots 8 / 9 also motion_world1.json].  Their writer is the opponent's
	# load, sc3_player_load_task_update [A10 0x1e28e8, B03 0x1e28e0] state 3: once its model is in it sets its bank 0 and copies
	# its slots 0 .. 4 into this fighter's 8 .. 12 (and 16 .. 20 into 24 .. 28) [C code].  An a3 scene's later bank 3
	# (FighterMotion.set_event_pack) leaves slot 11 the common pack; the select (scene 0xb) never reaches state 3, and the bouts'
	# bank 2 is the common pack again (the select's exit restores DAT_00429d84, B03 0x264a80).  Without slot 8 the victim's clip
	# had 0 frames and its motion ended at once, the thrower's flag 0x1c was never taken back and phase 3 never ended.
	m.w32(fi + MotionVM.F_PACKS + 4 * BANK_IVY, PACK_IVY)
	m.w32(fi + MotionVM.F_PACKS + 4 * BANK_MIRROR, PACK_OWN + PACK_SIDE * (1 - slot))
	for b in range(1, BANK_MIRRORED):
		m.w32(fi + MotionVM.F_PACKS + 4 * (BANK_MIRROR + b), PACK_IVY if b == BANK_IVY else PACK_COMMON)
	for l in 5:                                    # FUN_001c47e8: the pose layers' axis scales
		for k in 3:
			m.wf(fi + MotionVM.F_LAYERS + MotionVM.PL_SIZE * l + 0xa0 + 4 * k, 1.0)
	m.wf(fi + MotionVM.F_FACING, facing)
	m.wf(fi + 0x439c, facing)
	for k in 3:
		m.wf(fi + MotionVM.F_POS + 4 * k, pos[k])
		m.wf(fi + 0x4450 + 4 * k, pos[k] + (STAND if k == 1 else 0.0))
		m.wf(fi + 0x3b20 + 4 * k, pos[k])
	m.w32(fi + 0x3d90, 1)                          # the loaded model's parts (only tested for 0 by the ported code)
	for a in [0x3db0, 0x3db4, 0x3db8, 0x3dc0, 0x5174]:   # FUN_0019a4d8 (the fighters' init): 1; +0x3db0 = 1 = no hit-class
		m.w32(fi + a, 1)                              # override (FUN_001daac0 computes the class)
	round_init(vm, fi)
	m.w32(fi + 0x5350, 5)
	m.w32(fi + 0x5354, 5)
	m.w32(fi + 0x5360, 5)
	vm.init_channels(fi)


## FUN_001e3d88's frame counters +0x4384 / +0x4388, then the fighter's reset FUN_001d6918 [B03 0x1d68f0] (every round start, the
## K.O. replay's, the spawn), nothing more without the fighter-info record +0x234c, in the game's order: the eased vectors and
## points at (0, 0, 0, 1) (the tracked point +0x3b20 too), the matrix +0x43e0 the identity, the 8 points +0x1dc0 + 0x30 k, the
## contact block +0x1f30 .. +0x200f (GroundPass), the springs' reset request; FUN_001d6800: every status flag cleared through set_flag
## (its side effects included), both channels' restore masks, the opponent's deferred flags (FUN_001b3a30), the gauge words
## +0x26a4 .. +0x26cc, every blend channel at 0 (channel 13 at 1), +0x2098 and the stun word +0x3ad0 -1; the pose layers'
## yaw +0x94 (FUN_001b6960), the world words (FUN_001e3b00, FUN_001e35b8, FUN_001d90d0), both channels' event lists
## (MotionVM.clear_events), the guard words (FUN_001e6818), the stun's (FUN_001e8220: value 0x13 0, MotionVM.ability_reset,
## the hit level FUN_00210918 (MotionVM.hit_level), the gauges +0x26cc / +0x26bc -1); flag 0x1f (gravity, set by no script:
## a launched fighter without it never comes back down, MotionVM.integrate), the status values 0xb 0, 0 / 1 1, 3 / 4 / 2 0,
## 7 / 8 1, 9 / 10 / 0x12 / 0x1d / 0x22 / 0x11 0, the blend channels 4 / 3 / 5 1 (5: the followed point's ease,
## WorldStep.follow_point) and 9 / 10 0, value 0x22 by the fighter (0x31: 1, 0x98: 5, 0x29 .. 0x2c: 4), value 0x21 0 but
## for Tira (her mood, MotionVM.tira_mood); the look's rates +0x1d84 / +0x1d88 by the weight (look_params computes the same),
## the weapon slots' scales; in a running game (the profile DAT_00419d02 1) blend channel 7 the weight share (1 against an
## opponent not loaded) and, with a face pack, the face set up again (FaceCtl.setup) on expression 1 held (0, the state's, in the
## battle scene 8) and command 61's mirror off; the side's lip-sync channels stopped (FUN_00283ea0, FaceCtl.stop_lips), the
## hands on shape 0 (FUN_001e7830, HandPose.setup); for a class (record byte 7) other than 6 command 48's words; at its end
## the command budgets and the input history emptied (MotionVM.clear_budgets / clear_history: no input of the round before,
## or of the time before the K.O. replay, is found again; docs/07 6.6), the run words below and DAT_005239d8 0.  The effect
## clear, the standing effects and the voice sequences' clear of the class check are the round's (RoundFlow.fighter_reset).
## Not ported: FUN_001eb338's DAT_00523d58 [B03 0x523758] (a side's sliding HUD text, FUN_001eb3e0, no reader in the port),
## the words +6 of the objects +0xec0 / +0xec4, FUN_00148c70 (the pad library's word of the port +0x22c2).  [C code, B03
## 0x1d68f0 and its callees, 2026-12-12; checked: the status values, blend channels and their rates, flag 0x1f and the stun word
## equal the game's on the three reset frames of ai_standard1.json (phases 6, 7 and 1 at time 0, test_motion_vm.gd
## _reset_capture)]
static func round_init(vm: MotionVM, fi: int) -> void:
	var m := vm.m
	m.w32(fi + 0x4384, 0)
	m.w32(fi + 0x4388, 0)
	var info := m.u32(fi + 0x234c)
	if info == 0:
		return
	for a in [0x44a0, 0x4460, 0x44c0, 0x44f0, 0x3b20] + RESET_SLOTS:
		for k in 3:
			m.wf(fi + a + 4 * k, 0.0)
		m.wf(fi + a + 0xc, 1.0)
	m.w32(fi + 0x438c, 0)
	m.wf(fi + 0x3b30, 1.0)
	for k in 16:                                   # FUN_00100f08
		m.wf(fi + 0x43e0 + 4 * k, 1.0 if k % 5 == 0 else 0.0)
	for a in [0x1d98, 0x1d9c, 0x1da0, 0x1da4]:
		m.w32(fi + a, 0)
	for a in range(GroundPass.CONTACTS, GroundPass.CONTACTS + CONTACT_BYTES, 4):   # FUN_001c9720 + FUN_001c9700
		m.w32(fi + a, 0)
	m.w32(fi + 0x3c04, 0)
	for k in 4:
		m.w32(fi + 0x45b4 + 0x10 * k, 0)
		m.w32(fi + 0x1e90 + 0x30 * k, 0)
	m.w32(fi + F_SPRING_RESET, 1)                  # FUN_001e8f60
	_clear_state(vm, fi)                           # FUN_001d6800
	for k in 4:                                    # FUN_001b6960
		m.w32(fi + MotionVM.F_LAYERS + MotionVM.PL_SIZE * k + 0x94, 0)
	for a in [0x3af0, 0x4488, 0x4484, 0x4480, 0x4478, 0x4474, 0x4470, 0x3ae8, 0x3ae4, 0x3ae0, 0x4498, 0x4494, 0x4490, 0x4380,
			0x3af8, 0x3af4,                        # FUN_001e3b00
			0x4328, 0x4334, 0x4330, 0x432c,        # FUN_001e35b8
			0x2014, 0x4358, 0x435c, 0x4364, 0x2010]:   # FUN_001d90d0
		m.w32(fi + a, 0)
	m.w64(fi + 0x2098, 0)                          # FUN_001e38d8
	for c in 2:                                    # FUN_001b3688
		vm.clear_events(MotionVM.ch(fi, c))
	m.w32(fi + 0x3a34, 0)                          # FUN_001e6818
	m.w32(fi + 0x3a3c, 0)
	vm.set_value(fi, 0x13, 0, 4)                   # FUN_001e8220
	vm.ability_reset(fi, false)
	vm.hit_level(fi)
	m.wf(fi + 0x26cc, -1.0)
	m.wf(fi + 0x26bc, -1.0)
	vm.set_flag(fi, FLAG_GRAVITY, 1, 0xf)
	for iv in RESET_VALUES:
		vm.set_value(fi, iv[0], iv[1], 0xf)
	for ic in RESET_CHANNELS:
		vm.set_blend_channel(fi, ic[1], -1.0, ic[0])
	var id := m.s16(fi + MotionVM.F_ID)
	if MOOD_KIND.has(id):
		vm.set_value(fi, 0x22, MOOD_KIND[id], 0xf)
	elif id >= 0x29 and id <= 0x2c:
		vm.set_value(fi, 0x22, 4, 0xf)
	if id != MotionVM.TIRA:                        # B03 0x1d6d44: Tira keeps her mood
		vm.set_value(fi, MotionVM.V_MOOD, 0, 0xf)
	var w := EeMem.div(minf(float(m.s16(info + 4)), LOOK_WEIGHT_MAX), LOOK_WEIGHT)
	m.wf(fi + 0x1d84, EeMem.div(EeMem.f(LOOK_RATE), w))
	m.wf(fi + 0x1d88, EeMem.div(EeMem.f(LOOK_STEP), w))
	for i in 2:                                    # the weapon slots' scale vectors at 1, no ramp; the first two rows of +0x1660
		for c in 4:
			m.wf(fi + 0x52f0 + 0x10 * i + 4 * c, 1.0)
			m.wf(fi + 0x5310 + 0x10 * i + 4 * c, 1.0 if c == 3 else 0.0)
			m.wf(fi + 0x5330 + 0x10 * i + 4 * c, 1.0)
			m.wf(fi + F_WEAPON_SCALES + 0x10 * i + 4 * c, 1.0)
	m.w32(fi + 0x4270, 0)
	m.w8(fi + 0x22c5, 0)
	var face: FaceCtl = vm.faces_of.get(fi)
	if vm.gs16(MotionVM.G_MODE) == 1:
		var o := m.u32(fi + MotionVM.F_OPP)
		if o != 0 and m.s32(o + 0x2340) != 0:
			vm.weight_share(fi)
		else:
			vm.set_blend_channel(fi, 1.0, -1.0, 7)
		if m.u32(fi + FaceCtl.PACK) != 0:
			if face:
				face.setup(fi)
				face.expression(fi, 0 if vm.gs32(MotionVM.G_SCENE) == RoundFlow.SCENE_BATTLE else 1, true)
			m.w32(fi + 0x3dbc, 0)
	if face:                                       # FUN_00283ea0
		face.stop_lips()
	if vm.hands_of.has(fi):                        # FUN_001e7830
		vm.hands_of[fi].setup(fi)
	if m.u8(info + 7) != CLASS_NO_EFFECTS:
		m.wf(fi + 0x400c, EeMem.f(0.35))           # command 48's words
		m.wf(fi + 0x4010, 1.0)
	MotionVM.clear_budgets(m, fi)                   # FUN_001d8528 / FUN_001d8470
	MotionVM.clear_history(m, fi)
	for a in [0x20a4, 0x438c, 0x3a24, 0x3a20, 0x4374, 0x437c, 0x3a98, 0x4394, 0x4390]:
		m.w32(fi + a, 0)
	m.w32(fi + 0x3d90, 1)
	m.w16(fi + 0x1d80, 0)
	if m.has(MotionVM.g(G_HELD), 4):               # FUN_001b5188
		m.w32(MotionVM.g(G_HELD), 0)


## FUN_001d6800 [B03] (the fighter's reset): the status flags, restore masks, deferred flags of the opponent, gauge words and
## blend channels cleared.
static func _clear_state(vm: MotionVM, fi: int) -> void:
	var m := vm.m
	for i in MotionVM.FLAGS:
		vm.set_flag(fi, i, 0, 0xf)
	for c in 2:
		m.w64(MotionVM.ch(fi, c) + MotionVM.CH_RESTORE, 0)
	var o := m.u32(fi + MotionVM.F_OPP)
	if o != 0:                                     # FUN_001b3a30
		for i in MotionVM.FLAGS:
			m.w8(o + 0x24c8 + i, 0)
	for k in 11:
		m.w32(fi + 0x26a4 + 4 * k, 0)
	for i in 14:
		m.wf(fi + MotionVM.F_BLEND + 4 * i, 0.0)
		m.wf(fi + 0x2634 + 4 * i, -1.0)
	m.wf(fi + 0x2630, 1.0)
	m.w64(fi + 0x2098, 0)                          # FUN_001e38d8
	m.w32(fi + 0x3ad0, -1)


## The springs' part of sc3_fighter_task_2nd_hitreact [A10 0x1dacc0]: a reset request (+0x22a0, set by the fighter's reset
## FUN_001d6918 at every round start and the K.O. replay's, and by the event scene at its camera cuts, EndingScene) zeroes every
## spring's states (FUN_001cfe08 on each spring list) and is cleared, and that frame runs 10 collision passes instead of 1
## (SwingSystem.settle; the host runs the passes).  True when a request was taken.  [C code]
func take_spring_reset() -> bool:
	if not spring_reset_pending():
		return false
	m.w32(f + F_SPRING_RESET, 0)
	return true


func spring_reset_pending() -> bool:
	return m.s32(f + F_SPRING_RESET) != 0


## FUN_001e3818 [B03 0x1e3330] (x, y, z, facing): FUN_001e3670 [B03 0x1e3188] puts the position and body point (+0x4420,
## +0x4450) and the followed point (+0x3d70, y + FOLLOW_LIFT), clears the moved distance +0x438c, the push +0x4390 / +0x4394,
## +0x444c (FUN_001e3858), the side's stage push probes (FUN_001be8a0, StagePush.reset_side) and the root words +0x60 .. +0x78
## of the clip players 0 .. 4 (+0x820 + 0xb0 k); FUN_001e3738 the facing (`turn`).  The port wraps the callers' facing first
## (FightStart.place's run past half a turn) [L: the game stores it as passed].  Not ported: FUN_001e3670's FUN_001cfde0 on
## each item of the list +0xbcc.  [C code, B03 disassembly]
func place(pos: Vector3, turns: float) -> void:
	put(m, f, pos, turns)


## FUN_001e2ed8(f, 3, chunk 1 of the scene's file): an a3 scene's MOTION chunk is the fighter's bank 3 (its clips 0x3000 ..: the
## clip lengths in `frames`, the pose clips in `lib` with the root extras sc3_clip_yaw and sc3_ik), the pack pointer +0x427c + 12.
func set_event_pack(frames: PackedInt32Array, lib: AnimationLibrary, yaw: Dictionary, ik := {}) -> void:
	vm.packs[PACK_EVENT + PACK_SIDE * side] = frames
	m.w32(f + MotionVM.F_PACKS + 12, PACK_EVENT + PACK_SIDE * side)
	libs[3] = lib
	while clip_yaw.size() < 4:                          # a host that set the base turns of the own and common banks only
		clip_yaw.append({})
	clip_yaw[3] = yaw
	clip_ik[3] = ik


const FOLLOW_LIFT := 1.19999993           # 0x3f999999: the followed point's height over the position
const ROOT_PLAYERS := 5                   # the clip players whose root words FUN_001e3670 clears


## The same on fighter `fi` of memory `mem` (the round phases place a fighter of their own, RoundFlow.ring_return; the battle
## load's VS stand, BattleLoad.vs_place).
static func put(mem: EeMem, fi: int, pos: Vector3, turns: float) -> void:
	for k in 3:
		mem.wf(fi + MotionVM.F_POS + 4 * k, pos[k])
		mem.wf(fi + 0x4450 + 4 * k, pos[k])
		mem.wf(fi + 0x3d70 + 4 * k, EeMem.f(pos[k] + FOLLOW_LIFT) if k == 1 else pos[k])
	for o in [0x438c, 0x4390, 0x4394, 0x444c]:
		mem.wf(fi + o, 0.0)
	StagePush.reset_side(mem, fi)
	for p in ROOT_PLAYERS:
		var pl := fi + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p
		for o in [0x60, 0x64, 0x68, 0x70, 0x74, 0x78]:
			mem.wf(pl + o, 0.0)
	turn(mem, fi, MotionQuery.wrap_turn(turns))


## FUN_001e3738 [B03 0x1e3250]: the facing +0x43d4 = `turns` with +0x43d0 / +0x43d8 zeroed, the root yaw +0x439c = facing +
## +0x16f4 and +0x43a0 zeroed unless +0x238c is set (FUN_001e3778, MotionVM.yaw_word), the tracking words +0x4328 .. +0x4334
## zeroed (FUN_001e3aa0).  [C code]
static func turn(mem: EeMem, fi: int, turns: float) -> void:
	mem.wf(fi + MotionVM.F_FACING, turns)
	mem.wf(fi + 0x43d0, 0.0)
	mem.wf(fi + 0x43d8, 0.0)
	mem.wf(fi + 0x439c, EeMem.f(mem.f32(fi + MotionVM.F_FACING) + mem.f32(fi + 0x16f4)))
	if mem.u8(fi + 0x238c) == 0:
		mem.wf(fi + 0x43a0, 0.0)
	for o in [0x4328, 0x432c, 0x4330, 0x4334]:
		mem.w32(fi + o, 0)


## The pad words of this tick: held now (+0x22d8), pressed (+0x22dc), released (+0x22e4), and the same in the pad table for
## a player's read_pad.
func set_pad(pad: int) -> void:
	var pressed := (pad ^ _last_pad) & pad
	var released := (pad ^ _last_pad) & _last_pad
	m.w32(f + 0x22dc, pressed)
	m.w32(f + 0x22e4, released)
	m.w32(f + 0x22d8, pad)
	var at := MotionVM.g(MotionVM.G_PADS) + MotionVM.PAD_STRIDE * m.s8(f + 0x22c2)
	if m.has(at, 16):
		m.w32(at, pad)
		m.w32(at + 4, pressed)
		m.w32(at + 8, released)
	_last_pad = pad


## The pose evaluation's matrix array (FUN_001df448): the array the pose step made current (+0xb94, MotionVM.next_array) takes
## the 32 slots of `slot_world(slot) -> Transform3D` (world space), unblended: the blend runs at the leg pass's end (PoseBlend).
func write_arrays(slot_world: Callable) -> void:
	var arr := m.u32(f + 0xb94)
	for s in WorldStep.SLOTS:
		var t: Transform3D = slot_world.call(s)
		m.put_xf(arr + WorldStep.SLOT * s, t, false)


## Start motion `id` on channel 0 at once (the viewer's --motion).
func start(id: int) -> void:
	vm.motion_start(0.0, f, 0, id, -1, -1, 0, 1)


## The face controller (fighter +0x4630, FUN_001d3210) on the selector of the fighter's CHAR chunk 4 (extras.sc3_face_poses).
func face_ctl(selector: Array) -> void:
	task_2nd.face = FaceCtl.new(vm, selector)
	m.w32(f + FaceCtl.PACK, 1)                          # the face pack is loaded
	task_2nd.face.setup(f)
	vm.faces_of[f] = task_2nd.face


## The fingers (HandPose, FUN_001e7d18) on the hand pack (motions/hands_0002.glb extras.sc3_hands).
func hand_ctl(extras: Dictionary) -> void:
	task_2nd.hands = HandPose.new(vm, extras)
	vm.hands_of[f] = task_2nd.hands
	task_2nd.hands.setup(f)


## The fighter's collision shape lists (HitShapes: the body set and the hit detection's set from `weapon` = fighter glb
## extras.sc3_hit_shapes, WEAP chunk 1).
func hit_shapes(weapon: PackedByteArray) -> void:
	HitShapes.setup(m, f, weapon, SHAPES_AT + SHAPES_SIDE * m.u8(f + 0x22c0))


## The weapon's mechanism bones (WeaponMech, fighter glb extras.sc3_mech) on `skeleton`.
func mech_ctl(skeleton: Skeleton3D, records: Array) -> WeaponMech:
	task_2nd.mech = WeaponMech.new(vm, skeleton, records)
	return task_2nd.mech


## The weapon slots' scale vectors (fighter +0x1660 + 0x10 i, FUN_001e9258) for buki_1 .. buki_9.
func weapon_scales() -> Array:
	var out := []
	for i in 9:
		var a := f + F_WEAPON_SCALES + 0x10 * i
		out.append(Vector3(m.f32(a), m.f32(a + 4), m.f32(a + 8)))
	return out


## The opponent's matrix-array slot 2 (the stare's target, FUN_001d2698), from its current array.
func opp_slot2() -> Vector3:
	var o := m.u32(f + MotionVM.F_OPP)
	if o == 0 or not m.has(o + 0xb90, 4):
		return Vector3.ZERO
	var a := o + WorldStep.ARRAYS + m.s32(o + 0xb90) * WorldStep.ARRAY_STRIDE + WorldStep.SLOT * 2 + 0x30
	return Vector3(m.f32(a), m.f32(a + 4), m.f32(a + 8)) if m.has(a, 12) else Vector3.ZERO


const BODY_RADIUS := 0.29999998           # owner +0x21c in the captures
const STAGE_TABLE_AT := 0x01c00000        # where the stage's collision table is mapped (free EE memory)

var task_2nd: HitReact
var size := 1.0                           # FighterPose.size (pose object +0x3c0)
var hip_scale := 1.0                      # FighterPose.hip_scale (pose object +0x3c4)
var chain_lengths := PackedFloat32Array() # FighterPose.chain_lengths (pose object +0xc34 / +0xc38 + 0x30 x chain), empty: no model


## The matrix-array slot s of the fighter after the world step (the legs of LegIK), world space.
func slot_after(s: int) -> Transform3D:
	var w := bout.world
	return Transform3D(w.slot_basis(f, s), w.slot_pos(f, s)) if w != null else Transform3D.IDENTITY


## The side's fighter-info record (+0x234c): the game's record of fighter `fid` (FighterInfo, sc3_player_set_fighter on +0x2320),
## PARAMS_SIDE bytes.  An id without one (the tests' model-less fighters; the game would point at 0) gets a zero record with the
## look's default weight.  Regression: the port built the record from two tables, the weight and the female byte, the rest 0: the
## class byte 0 (phase 6's narrator never gave the computer its own line) and the hit-side rows +0x24 / +0x26 0 (row 0 where the
## game takes row 1, and row 0 for Taki's, Siegfried's, Ivy's, Nightmare's and Cervantes's own rows 2 .. 5).
static func info_record(fid: int) -> PackedByteArray:
	var r := FighterInfo.record(fid)
	if r.is_empty():
		r.resize(FighterInfo.SIZE)
		r.encode_u16(FighterInfo.WEIGHT, int(LOOK_WEIGHT))
	r.resize(PARAMS_SIDE)
	return r


## The look of this frame for FighterPose.look (pose object +0xbf0 .. +0xc0c): target, on, scale, rate, max step.
func look_params() -> Dictionary:
	var info := m.u32(f + 0x234c)                    # the character parameters (FUN_001d6918 reads the weight at +4)
	var w := float(m.s16(info + 4)) if m.has(info + 4, 2) and m.s16(info + 4) > 0 else LOOK_WEIGHT
	var k := minf(w, LOOK_WEIGHT_MAX) / LOOK_WEIGHT
	return {target = Vector3(m.f32(f + 0x1d70), m.f32(f + 0x1d74), m.f32(f + 0x1d78)), on = m.s16(f + 0x1d80) > 0,
			scale = m.f32(f + 0x1d8c), rate = LOOK_RATE / k, step = LOOK_STEP / k}


## The eyes' look of this frame for FacePose: the eased target (+0x44c0, copied to the spring context +0x320 by
## FUN_001e50b8), on (flag 0x18 -> the eye objects' +0x34) and the mirror of command 61 (+0x3dbc -> +0x36).
func eye_params() -> Dictionary:
	return {target = Vector3(m.f32(f + 0x44c0), m.f32(f + 0x44c4), m.f32(f + 0x44c8)),
			on = m.u8(f + MotionVM.F_FLAGS + 0x18) != 0, mirror = m.s32(f + 0x3dbc) != 0}


## The pose evaluator's flags (FUN_001df448 [B03 FUN_001df440] -> FUN_001c5f00's third argument) for FighterPose.eval_flags: 1
## while the scene flag 8 (+0x2378) is clear (the root slot's x / z zeroed: root motion FUN_001df050 carries them, and the same
## flag stops it), else 0 (an a3 scene's fighters, EndingScene: the root slot keeps its whole translation).  In the battle phases
## 0x16 / 0x17, the console's scenes (EndingScene.event_words), the event block's word of the side (+0x28 + 2 side) & 0xf picks
## 0x20 (1), 0x10 (2) or 0 (0); past 2 the game does not evaluate the pose (no scene the port plays has such a word: logged).
## [C code; C capture: the console's scene 0xa0 has the word 1]
func eval_flags() -> int:
	if m.u8(f + F_SCENE_FLAG) == 0:
		return FighterPose.EVAL_ROOT_GROUND
	if not EndingScene.event_words(m):
		return FighterPose.EVAL_ROOT_KEPT
	var word := m.u16(MotionVM.g(MotionQuery.EVENT + MotionCmd.EVENT_WORDS) + 2 * m.s8(f + MotionVM.F_SLOT)) & 0xf
	if word >= EVENT_FLAGS.size():
		vm.log_unknown("event word %d (no pose evaluation)" % word)
		return FighterPose.EVAL_ROOT_KEPT
	return EVENT_FLAGS[word]


## The anchored root's rotation (fighter +0x20a4 -> +0x43e0, command 56) for FighterPose.root_basis, null when free.
func root_basis():
	var a := m.u32(f + 0x20a4)
	if a == 0 or not m.has(a, 0x30):
		return null
	return Basis(Vector3(m.f32(a), m.f32(a + 4), m.f32(a + 8)), Vector3(m.f32(a + 16), m.f32(a + 20), m.f32(a + 24)),
			Vector3(m.f32(a + 32), m.f32(a + 36), m.f32(a + 40)))


## The weapon slots' parent table of this frame (FUN_001df448 writes it before the evaluation) for FighterPose.parent_table.
func weapon_table() -> PackedInt32Array:
	return WeaponTable.step(m, f)


## The IK flag of this frame (fighter +0x1d60, the pose step's) for FighterPose.ik_walk.
func ik_walk() -> bool:
	return m.s32(f + FighterPose.F_IK) == 1


## The weapon layer's entry for FighterPose.use_layer: +0x2324 as the weapon loader FUN_001dffa8 finds it when it builds the
## weapon (FUN_001e0448 [B03 0x1e0440] points pose layer 5 at that entry of a5/0000 chunk 9), so the remapped bosses' own ids
## and Olcadan's pick (formats/animation.md 2.4).  The port builds the weapon at the spawn, after the pick.
func weapon_layer_id() -> int:
	return m.s16(f + WeaponTable.F_LAYER_ID)


func position() -> Vector3:
	return Vector3(m.f32(f + 0x4420), m.f32(f + 0x4424), m.f32(f + 0x4428))


func facing() -> float:
	return m.f32(f + MotionVM.F_FACING)


## At a command: the running channel's frame and length (+0x4254 -> +8 / +0x10, FUN_001b67a8 / FUN_001b67b8) and the attack's
## end frame (+0x3b5c -> +0x38, FUN_001b67f8; -1 without an attack): the time codes of the effect commands (FighterFx).
func times(fi: int) -> Vector3:
	var c := m.u32(fi + MotionVM.F_CUR)
	var atk := m.u32(fi + MotionVM.F_ATTACK)
	return Vector3(m.f32(c + 8) if c else 0.0, m.f32(c + 0x10) if c else 0.0, float(m.s16(atk + 0x38)) if atk else -1.0)


## Every motion id of the fighter's KH11 table in order: bank << 12 | index for each bank's u16 count (header +0x18 + 4 bank:
## { u16 base; u16 count }, docs/07 5.1).
func motion_ids() -> PackedInt32Array:
	var t := m.u32(f + MotionVM.F_KH11)
	var out := PackedInt32Array()
	for b in 4:
		for i in m.u16(t + 0x1a + 4 * b):
			out.append(b << 12 | i)
	return out


func motion(c := 0) -> int:
	return m.s16(MotionVM.ch(f, c) + 2)


func frame(c := 0) -> float:
	return m.f32(MotionVM.ch(f, c) + 8)


## The live pose layers: [{layer, bank (clip id >> 12), clip (index), time (frames), mask (u64 slot bits), weights (31
## floats: slot s at s - 1), axes, yaw (+0x94, turns: the body's turn about the root)}], layer order (layer 0 sets, the others
## blend).
func layers() -> Array:
	var out := []
	for l in MotionVM.PLAYERS:
		var pl := f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * l
		var lb := f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * l
		if not vm.channel_live(pl):
			continue
		var mask := m.u64(lb + 0x10)
		var w := m.f32s(lb + 0x18, 31)
		var clip := m.u16(pl + 2)
		out.append({layer = l, bank = FighterPose.bank_of(clip), clip = clip & 0x7ff, time = m.f32(lb + 8), mask = mask, weights = w,
				axes = Vector3(m.f32(lb + 0xa0), m.f32(lb + 0xa4), m.f32(lb + 0xa8)), yaw = m.f32(lb + 0x94), turn = m.f32(lb + 0x98)})
	return out
