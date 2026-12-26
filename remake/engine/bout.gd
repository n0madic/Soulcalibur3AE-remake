class_name Bout
extends RefCounted
## The fighters of a bout in one EE memory model (EeMem) and one motion-script VM (MotionVM), frame by frame in the game's
## order (docs/06-combat-logic.md 8.0): the battle scene's attack update (sc3_scene08_update_battle), then each fighter's 1ST
## task (MotionVM.fighter_step with its pose evaluation FUN_001df448 -> the viewer's FighterPose, priority 100 + side), the
## world task FUN_001dccb0 (WorldStep: masses, body push, stage push, ground pass, hit detection HitTest, contact pass
## HitResolve) and each fighter's 2ND task (HitReact: the hit reaction, damage, life, the tail), priority 200 + side, then the
## battle phases (RoundFlow: the clock, the round's end, the next round).  The
## sides are FighterMotion objects (`add`), P1 then P2.
## The memory holds the globals of battle phase 2 at 60 Hz and the battle table of the executable (BATTLE); the clip libraries
## are found by the pack addresses the VM passes (FighterMotion.PACK_OWN + side, PACK_COMMON).

const BATTLE_AT := 0x426bb8               # DAT_0041a664 -> the battle table (A10 address; B03 0x4265b8, MotionVM.g)
## The battle table (B03 0x4265b8, 0x440 bytes as u32 words; docs/06-combat-logic.md 2.1): 0x00 the slow-down rates per stance
## class, from 0x48 the knockback / juggle rows (0x10 per mode, 0x90 per knockback kind 1..3), from 0x338 the guard-impact
## contact windows (s16 pairs, 0x80 per group).
const BATTLE := [
	0xbd23d70a, 0x00000000, 0xbcf5c28f, 0x3ccccccc, 0x3b83126d, 0x3dcccccc, 0x3b83126d, 0x3dcccccc,
	0x3c656040, 0x3dcccccc, 0x3c656040, 0x3dcccccc, 0x3c8b4394, 0x3e333333, 0x3c8b4394, 0x3e333333,
	0x3ca3d70a, 0x3e800000, 0x3f800000, 0x3f800000, 0x00000000, 0x00000000, 0x3f4ccccc, 0x3f666666,
	0x3c638e38, 0x3f63d70a, 0x3f23d70a, 0x3f4ccccc, 0x3ce38e38, 0x3f6b851e, 0x3f028f5c, 0x3f333333,
	0x3daaaaaa, 0x3f70a3d7, 0x3ed1eb85, 0x3f199999, 0x3de38e38, 0x3f7ae147, 0x3ea8f5c2, 0x3f000000,
	0x3e0e38e3, 0x3f800000, 0x3ea8f5c2, 0x3ecccccc, 0x3e2aaaaa, 0x3f800000, 0x3ea8f5c2, 0x3e999999,
	0x3e2aaaaa, 0x3f800000, 0x3ea8f5c2, 0x3e4ccccc, 0x3e2aaaaa, 0x3f800000, 0x3ea8f5c2, 0x3dcccccc,
	0x3e2aaaaa, 0x3f800000, 0x3ea8f5c2, 0x3dcccccc, 0x3e2aaaaa, 0x3f800000, 0x00000004, 0x3f170a3d,
	0x3d4ccccc, 0x3f800000, 0x3f7d70a3, 0x3f7d70a3, 0x00000000, 0x00000000, 0x00000000, 0xbec00000,
	0x3cbc6a7e, 0x3dc28f5c, 0x3f000000, 0x3c656040, 0x3d23d70a, 0x3ec00000, 0x3cbc6a7e, 0x3dc28f5c,
	0xbe816c16, 0x3cd4fdf2, 0x3dcac083, 0x00000000, 0x3ca3d70a, 0x00000000, 0x3e816c16, 0x3cd4fdf2,
	0x3dcac083, 0xbe800000, 0x3c83126d, 0x3da3d70a, 0x00000000, 0x3b83126d, 0x3c54fdf3, 0x3e800000,
	0x3c83126d, 0x3da3d70a, 0x00000004, 0x00000000, 0x3c23d70a, 0x3f800000, 0x3f800000, 0x3f800000,
	0x00000000, 0x00000000, 0x00000000, 0xbf000000, 0x00000000, 0x00000000, 0x3f000000, 0x00000000,
	0x00000000, 0x3f000000, 0x00000000, 0x00000000, 0xbf000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x3f000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000004, 0x00000000,
	0x3ca3d70a, 0x3f800000, 0x3f800000, 0x3f800000, 0x00000000, 0x00000000, 0x00000000, 0xbec00000,
	0x00000000, 0x00000000, 0x3f000000, 0x00000000, 0x00000000, 0x3ec00000, 0x00000000, 0x00000000,
	0xbe800000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x3e800000, 0x00000000,
	0x00000000, 0xbe71c71c, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x3e71c71c,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00010001, 0x00000000, 0x00010001, 0x00000000, 0x00010001, 0x00000000, 0x00010002, 0x00000000,
	0x00020002, 0x00000000, 0x00020002, 0x00000000, 0x00020002, 0x00000000, 0x00020002, 0x00000000,
	0x00020002, 0x00000000, 0x00020002, 0x00000000, 0x00020002, 0x00000000, 0x00020002, 0x00000000,
	0x00020002, 0x00000000, 0x00030002, 0x00000000, 0x00040003, 0x00000000, 0x00000000, 0x00000000,
	0x00010000, 0x00000000, 0x00020001, 0x00000000, 0x00020001, 0x00000000, 0x00020002, 0x00000000,
	0x00030002, 0x00000000, 0x00030003, 0x00000000, 0x00030003, 0x00000000, 0x00030003, 0x00000000,
	0x00030003, 0x00000000, 0x00030003, 0x00000000, 0x00030003, 0x00000000, 0x00030003, 0x00000000,
	0x00030003, 0x00000000, 0x00030003, 0x00000000, 0x00040003, 0x00000000, 0x00000000, 0x00000000,
]

var m: EeMem
var vm: MotionVM
var sides: Array = []                     # FighterMotion by side (0 = P1)
var world: WorldStep = null
var stage_table := PackedByteArray()      # stage glb extras.sc3_collision_table: with it the world step runs the stage push
var posed := 0                           # bit s: side s's step and pose of this frame are done (a command's matrices, CommandFx.Source)
var stage_events := Callable()            # StagePush.on_effect (kind, fighter, args)
var legs_on := true                       # the ground pass's legs (LegIK)
var round: RoundFlow                      # the battle phases: clock, round end, next round (RoundFlow)
var director: AttractDirector             # the attract demo's life rules (docs/09 9.1); idle unless DAT_00419d1c is 1 .. 2
var _poses: Array = []                   # the pose callables of this tick's step (`_step_fighters`)
var _ready_test: HitResolve = null       # `_fighter_ready`'s before the world exists
var on_attack := Callable()              # (fighter, attack record): an active window opens, its gust (FUN_001e8190)
var on_script_sparks := Callable()       # (fighter, args): HitSparks.SCRIPT_COMMANDS, on the matrices and shapes they find
var on_event := Callable()               # (id, args) -> void: the commands of an a3 scene's script (fighter 0; EndingScene.command)
var pack_map := {}                        # pack address -> [side, 0 own / 1 common] for a bout over a loaded state
var floors: StagePush = null              # a stage push already set up (a loaded state's), else made from stage_table
var seen: Array[Vector3] = []             # this frame's points the stage's occluders keep in view (WorldStep.seen_points)
var hits := HitLog.new()                  # the hit log: every frame's hit types and life changes (docs/09 section 9.1)
var training: Training = null             # the training task (mode 0x1a), stepped at each frame's start
var karma: LegendKarma = null             # KARMANBO, a Legend bout's bonus texts (`legend`), stepped at each frame's start
var ai: Ai = null                         # the computer players (`enable_ai`); null leaves every side to its pad


## Without `machine` a fresh bout (the battle globals, both sides added with `add`); with one, a bout over that loaded state
## (an emulator capture: its fighters bound with FighterMotion.bind, its packs in pack_map; the battle table where missing).
func _init(machine: MotionVM = null) -> void:
	if machine != null:
		vm = machine
		m = machine.m
		m.add_under(MotionVM.g(BATTLE_AT), battle_bytes())
		boot_clocks(m)
		_callables()
		round = RoundFlow.new(vm, RoundFlow.ROUND_TIME, RoundFlow.FIGHT_COUNT, false)
		vm.on_mirror = round.replay.mirror
		_round_hooks()
		director = AttractDirector.new(vm)
		return
	m = EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(MotionVM.G_PADS), 2 * MotionVM.PAD_STRIDE)   # the pads' words, a port per side (read_pad)
	m.alloc(MotionVM.g(0x399540), 0x64)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.alloc(MotionVM.g(0x423300), 0x424c00 - 0x423300)
	m.alloc(MotionVM.g(0x5239c0), 0x80)
	m.alloc(MotionVM.g(HitReact.G_BAR_KIND), 8)
	m.alloc(MotionVM.g(WorldStep.THROW_SIDE), 4)       # written by the world step's throw, read by the AI's tactics
	m.alloc(MotionVM.g(OperatorSettings.BLOCK_AT), OperatorSettings.BLOCK_SIZE)
	m.alloc(MotionVM.g(OperatorSettings.FLAGS_AT), OperatorSettings.FLAGS_SIZE)
	m.add(MotionVM.g(BATTLE_AT), battle_bytes())
	vm = MotionVM.new(m)
	_callables()
	vm.rng.seed_all(0x5a5)
	_globals()
	round = RoundFlow.new(vm)
	vm.on_mirror = round.replay.mirror                # the K.O. replay's command stream (sc3_cmd_exec's mirror)
	_round_hooks()
	director = AttractDirector.new(vm)


## The round's hook into the sides: phase 5's FUN_001d40b8(f, 0, 0, 1) on the fighter's face controller (HitReact.face).
func _round_hooks() -> void:
	round.step_fighters = _step_fighters
	round.on_face = func(fi: int) -> void:
		var face := _face(fi)
		if face != null:
			face.expression(fi, 0, true)
	round.on_face_setup = func(fi: int) -> void:
		var face := _face(fi)
		if face != null:
			face.setup(fi)
	round.on_eyelids = func(fi: int) -> void:          # FUN_001d4168(f, 0): the battle load's eyelids
		var face := _face(fi)
		if face != null:
			face.blink_mode(fi, 0)


## The face control of fighter `fi`'s side, null without one.
func _face(fi: int) -> FaceCtl:
	var s = side_of(fi)
	return s.task_2nd.face if s != null and s.task_2nd != null else null


## BATTLE as the executable's bytes (little-endian words).
static func battle_bytes() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(4 * BATTLE.size())
	for i in BATTLE.size():
		t.encode_u32(4 * i, BATTLE[i])
	return t


## The VM's hooks: the commands' effects to their side (an attack window's opening costs the attacker its record's damage,
## HitReact.window_damage), the clips' root motion and turns from the side's libraries.
func _callables() -> void:
	vm.on_effect = func(fi: int, id: int, args: PackedInt32Array) -> void:
		CameraShake.command(m, fi, id, args)              # either side's, a scene's too: one shake for the bout
		var s = side_of(fi)
		if s != null:
			if id == -3 and on_attack.is_valid():
				on_attack.call(fi, args[0])
			if id == -3 and s.task_2nd != null:
				s.task_2nd.window_damage(fi, args[0])
			if id in HitSparks.SCRIPT_COMMANDS and on_script_sparks.is_valid():
				on_script_sparks.call(fi, args)
			if id == FootSteps.SCRIPT_DUST and world != null and world.feet != null:
				world.feet.script_dust(fi, posed >> (m.u8(fi + 0x22c0) & 1) & 1 != 0)
			s.effects.append([fi, id, args, s.times(fi), posed])
		elif fi == 0 and on_event.is_valid():
			on_event.call(id, args)                   # an a3 scene's script (EndingScene) runs on fighter 0
	vm.ready = _fighter_ready
	vm.root_keys = func(pack: int, idx: int) -> RootKeys:
		var lib := _lib(pack)
		var nm := FighterPose.clip_key(lib, idx)
		if lib == null or not lib.has_animation(nm):
			return null
		var ik: Dictionary = _pack_side(pack).clip_ik[_lib_index(pack)]
		return RootKeys.of(lib.get_animation(nm), ik.get(String(nm), {}))
	vm.root_base = func(pack: int, idx: int) -> float:
		var s = _pack_side(pack)
		var i := _lib_index(pack)
		return float((s.clip_yaw[i] as Dictionary).get(FighterPose.clip_key(_lib(pack), idx), 0.0)) \
				if s != null and i < s.clip_yaw.size() else 0.0


## The bout is done: the references that make it a cycle go (its sides hold it, FighterMotion.bout; the VM's hooks and the
## round's Legend set-up are lambdas over it; the VM holds the fingers' HandPose and the face's FaceCtl, which hold the VM), so it frees with its sides, their clips and its memory once its holders drop it.
## Without this a bout never freed (a select preview per cursor move, a viewer per Legend battle).
func dispose() -> void:
	sides.clear()
	vm.on_effect = Callable()
	vm.on_mirror = Callable()
	vm.ready = Callable()
	vm.root_keys = Callable()
	vm.root_base = Callable()
	on_event = Callable()
	_poses = []
	vm.hands_of.clear()                                 # HandPose.vm: the fingers' players hold the VM
	vm.faces_of.clear()                                 # FaceCtl.vm: the face controllers too
	round.release()
	stage_events = Callable()
	world = null
	_ready_test = null


## The globals the motion system reads, as in battle phase 2 at 60 Hz (docs/07 section 2); both 2ND tasks work
## (DAT_00523a20[side]) and the world runs (DAT_00419d10, RoundFlow.world_start).
func _globals() -> void:
	m.wf(MotionVM.g(0x399570), 1.0)
	m.wf(MotionVM.g(0x399574), 1.0)
	m.wf(MotionVM.g(0x39956c), 0.01668335)
	m.wf(MotionVM.g(0x39957c), 0.1634968)
	m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	m.w32(MotionVM.g(0x41ad08), 8)                     # the battle scene (FUN_001e4ca8's expressions)
	m.w16(MotionVM.g(MotionVM.G_MODE), 1)
	m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	m.w16(MotionVM.g(0x419d1e), 9)
	m.w16(MotionVM.g(0x419d20), 1)
	m.w32(MotionVM.g(0x41a664), MotionVM.g(BATTLE_AT))
	m.w16(MotionVM.g(RoundFlow.G_WORLD), 1)
	for side in 2:
		m.w32(MotionVM.g(HitReact.G_ACTIVE) + 4 * side, 1)
	for f in [MotionVM.P1, MotionVM.P2]:               # FUN_00192590 (the boot): the run clocks' ticks a second (DAT_00419780)
		m.w32(f + RoundFlow.RUN_CLOCK, StandardRun.TICKS)
	OperatorSettings.new().write_globals(vm)           # the boot's FUN_00203b18: the default settings (set_settings)


## The boot's run clock rate (FUN_00192590: +0x517c = 60 on both fighters, never 0 after it) where a loaded state lacks it: the
## motion captures do not hold +0x517c, and the fight phase ticks the human's clock in the attract's mode 1 too (sc3_phase2_fight
## with DAT_00419d12 = 0), which divides by that word (sc3_clock_add).
static func boot_clocks(mem: EeMem) -> void:
	for f in [MotionVM.P1, MotionVM.P2]:
		if mem.has(f + RoundFlow.RUN_CLOCK, 4) and mem.s32(f + RoundFlow.RUN_CLOCK) == 0:
			mem.w32(f + RoundFlow.RUN_CLOCK, StandardRun.TICKS)


## A fighter for the next side (P1, then P2): its KH11 tables and clip libraries, standing at `pos` facing `facing` (turns).
func add(kh11: Dictionary, pos: Vector3, facing: float, own: AnimationLibrary = null,
		common: AnimationLibrary = null) -> FighterMotion:
	return FighterMotion.new(kh11, pos, facing, self, own, common)


## Side `side` without a fighter, as the console's game mode 10 leaves P2 (EnbuDemo; capture console_enbu_2.json: its id 0, its
## +0x2340 0): no model (+0x2340 = 0, +0x5350 = 0, so neither its 1ST task nor its 2ND task's reaction runs: `loaded`, HitReact),
## nothing drawn (RoundFlow.show), and the world's task the one-sided FUN_001dd838 (`world_step`, WorldStep.push_and_follow_one).
## The port keeps the side's object and files (the round and the viewer hold two fighters); the absence is in these words.
func absent(side: int) -> void:
	var s = sides[side]
	s.loaded = false
	m.w32(s.f + BattleLoad.F_LOADED, 0)
	m.w32(s.f + 0x5350, 0)
	m.w8(s.f + 0x22c6, SIDE_NONE)
	round.show(s.f, false)


const SIDE_NONE := 2                       # fighter +0x22c6: 0 a player's, 1 the computer's, 2 none (the console's mode 10, FUN_001afa00)
## The phases whose feet task (FUN_001ddc58 [B03]) runs only the human's fighter DAT_00419dd0 (its feet FUN_001bcef0 and
## FUN_00281778) and the ring levels, then returns before the statistics, the AI and its count +0x28: the demonstration (0x14)
## and mode 0x10's phase 0x15.  [C code]
const SOLO_FEET_PHASES := [0x14, 0x15]


## Whether a side has no model (+0x2340 0): FUN_001dd9f0 then makes the one-sided world task FUN_001dd838.  [C code]
func one_sided() -> bool:
	for f in round.fighters:
		if m.s32(f + BattleLoad.F_LOADED) == 0:
			return true
	return false


## Side `side`'s fighter spawned again (sc3_fighter_spawn on its zeroed object, as `add` sets it up) in its place among the sides:
## a select preview's new fighter.  The other side's opponent pointer (+0x22cc) still holds this object.  The sides before it
## must exist (`side` <= sides.size()).
func respawn(side: int, kh11: Dictionary, pos: Vector3, facing: float, own: AnimationLibrary = null,
		common: AnimationLibrary = null) -> FighterMotion:
	assert(side <= sides.size(), "Bout.respawn: side %d before side %d" % [side, sides.size()])
	m.alloc(MotionVM.P1 if side == 0 else MotionVM.P2, MotionVM.FIGHTER_SIZE)
	var fm := FighterMotion.new()
	fm.spawn(self, side, kh11, pos, facing, own, common)
	return fm


func side_of(fi: int):
	for s in sides:
		if s.f == fi:
			return s
	return null


func _pack_side(pack: int):
	if pack_map.has(pack):
		var k: int = pack_map[pack][0]
		return sides[k] if k < sides.size() else null
	if pack == FighterMotion.PACK_COMMON or pack == FighterMotion.PACK_IVY:   # a shared pack: the first side that holds its clips
		var li := _lib_index(pack)
		for s in sides:
			if s.libs.size() > li and s.libs[li] != null:
				return s
		return sides[0] if not sides.is_empty() else null
	var base := FighterMotion.PACK_OWN
	if pack >= FighterMotion.PACK_EVENT:
		base = FighterMotion.PACK_EVENT
	elif pack >= FighterMotion.PACK_SELECT:
		base = FighterMotion.PACK_SELECT
	var k := (pack - base) / FighterMotion.PACK_SIDE
	return sides[k] if k >= 0 and k < sides.size() else null


func _lib(pack: int) -> AnimationLibrary:
	var s = _pack_side(pack)
	var i := _lib_index(pack)
	return null if s == null or i >= s.libs.size() else s.libs[i]


func _lib_index(pack: int) -> int:
	if pack_map.has(pack):
		return pack_map[pack][1]
	if pack == FighterMotion.PACK_COMMON:
		return 1
	if pack == FighterMotion.PACK_IVY:
		return FighterMotion.BANK_IVY
	return 3 if pack >= FighterMotion.PACK_EVENT else (2 if pack >= FighterMotion.PACK_SELECT else 0)


## The 1ST tasks: the pads (raw bits, FighterMotion.PAD_*, per side), the battle scene's attack update, then per side the
## fighter's motion part and `poses[side]` (the pose evaluation: it returns `slot(s) -> Transform3D`, the world matrix of
## matrix-array slot s) written to the fighter's next matrix array.
func step(pads: PackedInt32Array, poses: Array) -> void:
	posed = 0
	for s in sides:                                     # the scene update's first call (HitReact.clear_hud_bits); here, as the
		HitReact.clear_hud_bits(m, s.f)                 # HUD reads them after scene_update, which the port runs at the tick's end
	tick_counters()
	_model_words()                                           # in place for the round's stage set-up (RoundFlow.stage_setup)
	if karma:                                           # KARMANBO (priority 0): on the last tick's statistics
		karma.step(vm)
	if training:                                        # the task TRAINI (priority 0) before the fighters read their pads
		pads = training.step(pads)
	for s in sides:
		s.effects.clear()
		if not s.loaded:
			continue
		var by_ai := ai_side(s.side)
		if not by_ai:                                   # the AI writes its side's pad words in the feet task (Ai.feet_step)
			s.set_pad(pads[s.side] if s.side < pads.size() else 0)
		if s.side < 2:                                  # FUN_001b0b00's Start (the battle start's skip)
			round.start_held[s.side] = s.side < pads.size() and pads[s.side] & RoundFlow.PAD_START != 0
		if not by_ai and m.u32(s.f + 0x22dc) & (FighterMotion.PAD_A | FighterMotion.PAD_B | FighterMotion.PAD_K | FighterMotion.PAD_G):
			round.skip_pressed = true                   # a player's pressed button (FUN_001b0ac0 reads the pads [L])
	vm.battle_update()
	if sides.size() == 2 and round.world_runs():        # the world's first task (priority 0x50), before the 1ST tasks
		BattleStats.frame_start(vm, round.fighters[0], round.fighters[1])
	_poses = poses
	if not round.ending_starts():                       # the ending's frame 1 steps them after the event's update (RoundFlow.ending_step)
		_step_fighters()


## The pose objects' words from the sides' models (FUN_001c4a48 [B03 0x1c4a20]): the size +0x3c0 (the probe points on the body,
## StagePush.point), the hip scale +0x3c4 (LegIK's sole points), both copied by the stage set-up (FootSteps.stage_setup), and the
## IK chains' lengths (LegIK).
func _model_words() -> void:
	for s in sides:
		m.wf(s.f + FighterPose.F_SIZE, s.size)
		m.wf(s.f + 0x1180 + 0x3c4, s.hip_scale)
		if not s.chain_lengths.is_empty():
			LegIK.set_lengths(m, s.f, s.chain_lengths)


## The fighters' 1ST tasks: each loaded side's step and its pose's matrix arrays.
func _step_fighters() -> void:
	var frozen := round.frozen()
	for s in sides:
		if not s.loaded:                                # FUN_001e4bd0: no model, no 1ST task
			continue
		if frozen:                                      # the K.O. replay's freeze: the 1ST task's weight share alone
			vm.weight_share(s.f)
			vm.last_stance(s.f)
			continue
		vm.fighter_step(s.f, round.takes_input(s.f, _fighter_ready))
		if s.side < _poses.size() and _poses[s.side] is Callable and (_poses[s.side] as Callable).is_valid():
			s.write_arrays(_poses[s.side].call())
		posed |= 1 << s.side


## sc3_fighter_ready(f, 1) for the 1ST tasks' input flag (RoundFlow.takes_input): the world's HitResolve, before the world's
## first step (`world_step` makes it) one of its own.
func _fighter_ready(f: int) -> bool:
	if world != null:
		return world.resolve.ready(f)
	if _ready_test == null:
		_ready_test = HitResolve.new(vm)
	return _ready_test.ready(f)


## The Legend mode's bout (game mode 0x1b; FUN_001a0828 [FUN_001a0868], docs/04 2.2.2 "The stats in a bout"): one round to
## win, the 50-second clock, each fighter's maximum life from its side's Life skill (Legend.max_life) and the skills of the round
## set-up (Legend.round_setup) now and at every next round (RoundFlow.on_round, FUN_001b1128).  `stats`: [the human's, the
## computer's] STR, DEX, VIT, LUC (PackedByteArray); `human`: the human's side; `rank`: the opponent's rank 1 .. 4 of the Legend
## table (DAT_0041a7f0, FUN_002ffc80; LegendRun.rank), 0 for none (the computer's aura, RoundFlow.aura_of).  After both `add`s.
## FUN_001a0828 also copies DIFFICULTY LEVEL <LEGEND> (DAT_00437efc) into DAT_0041a78c (`match_setup`), which the computer
## brain's set-up FUN_00300118 reads (AiBrain.legend_levels, docs/06 9.8).
func legend(stats: Array, human := 0, rank := 0) -> void:
	var h := round.fighters[human]
	var c := round.fighters[1 - human]
	m.w16(MotionVM.g(HitReact.G_MODE_ID), Legend.MODE)
	m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), rank)
	m.w32(MotionVM.g(RoundFlow.G_LIMIT), Legend.CLOCK)
	for f in round.fighters:
		m.w32(f + RoundFlow.NEEDED, Legend.ROUNDS)
	round.timer_reset()
	Legend.max_life(vm, h, stats[0])
	Legend.max_life(vm, c, stats[1])
	round.on_round = func() -> void: Legend.round_setup(vm, h, c, stats)
	round.legend_stats = stats
	round.on_round.call()
	karma = LegendKarma.new(h)                          # FUN_002fcb20, at the battle's start


## The clock and rounds alone: the round time limit `seconds` (G_LIMIT, the clock reloaded) and the rounds each fighter needs to
## win (a test's or the training's shortcut; match_setup is the game's whole set-up).
func set_match(seconds: int, rounds: int) -> void:
	m.w32(MotionVM.g(RoundFlow.G_LIMIT), seconds)
	for f in round.fighters:
		m.w32(f + RoundFlow.NEEDED, rounds)
	round.timer_reset()


## The operator's settings `s` in the game's words (FUN_00203b18; the boot wrote the defaults); match_setup reads them.
func set_settings(s: OperatorSettings) -> void:
	s.write_globals(vm)


## FUN_001a0868 [A10 FUN_001a0828] (docs/04 5.1), at a battle's start after the sides (FUN_001b0e60: FUN_001af708, then this;
## also at a mode's start and when a challenger joins): for both fighters FUN_001a0830 (+0x39b8 = NEUTRAL GUARD for a human,
## unless mode 7; 0 else), then by the game mode the round time limit, the rounds to win (+0x39cc, a human's and the computer's)
## and the life rate:
##   modes 3 / 0xd (versus): ROUND TIME / LIFE BAR <VS GAME>, side 0's and side 1's FIGHT COUNT <VS GAME>, DAT_0041a780 = STAGE SELECT;
##   7: no limit, the rate -1; 8: one round each, no limit, DAT_0041a780 = DAT_0041a784 = 1; 0xf: no limit;
##   0x1a (training): the time left DAT_0041a6c0 (Training.G_TIME), 999999 rounds, DAT_0041a780 = 1;
##   0x1b (Legend): 50 s, one round, DAT_0041a78c = DIFFICULTY <LEGEND>, the life left to FUN_00300340 (Bout.legend);
##   every other (Standard 1, the attract 9, ...): ROUND TIME / FIGHT COUNT / LIFE BAR <STANDARD>, DAT_0041a78c = DIFFICULTY.
## Modes 7 and 0xf take their rounds from registers the caller left [C code]: the port keeps +0x39cc as it is; neither mode
## is ever stored in DAT_00419d1e [B03 0x41971e] (docs/03 2.3), so the branch is unreachable.  Outside mode 0x1b
## each fighter's maximum life is rate x 240 (FUN_001ea4d8, AttractDirector.set_max_life: the damage scale +0x3a04 = 1 / rate) and
## its start life +0x3a10 = min(max x scale, 240): a lower LIFE BAR scales the damage up, the bar stays full.  The rate (cvt.s.w,
## mul.s by 0.01f) and both products (mul.s, B03 0x1a0954 / 0x1a0af0 / 0x1a0b04) round toward zero (StageAnim.chop).  Last
## DAT_0041a6e4 = the two fighters' rounds to win.  The life +0x3a0c is the start life's (the round set-up's FUN_001b13e8 copy,
## RoundFlow.round_life: the bout starts in its fight phase).  After set_mode, set_humans and set_settings; the training's after
## set_training (the game's order: the task's start, then this).
const NEUTRAL_GUARD := 0x39b8
const G_ROUNDS_TOTAL := 0x41a6e4
const G_LEVEL := 0x41a78c                 # the computer's difficulty (AiBrain.standard_levels / legend_levels, docs/06 9.8)
const G_MATCH_WORDS := [0x41a780, 0x41a784, 0x41a788]   # set here, no reader in B03 (docs/08 5.1; DAT_0041a780 .. 0x41a788)
const NO_LIMIT := -1
const MATCH_LIFE := 240.0
const RATE_UNIT := 0.01
const MODE_7 := 7                          # a console mode the arcade never stores (docs/03 2.3): no guard word, the rate -1
const G_RUN_COPY := 0x41a6f0              # DAT_0041a0f0 [B03]: written beside MotionVM.G_RUN_BATTLES, no reader found
const RUN_ENDLESS := 9999                 # FUN_001a0818: the run's battles with two humans (or none) and in the modes 3, 0xd, 0x19
const RUN_LENGTHS := {1: 9, 3: RUN_ENDLESS, 0xd: RUN_ENDLESS, 0x12: 12, 0x19: RUN_ENDLESS, 0x1b: 8}   # FUN_0019f920's table 0x4c1200


func match_setup() -> void:
	run_length()
	var mode := vm.gs16(HitReact.G_MODE_ID)
	for f in round.fighters:
		var human := m.u8(f + 0x22c6) == 0 and mode != MODE_7
		m.w32(f + NEUTRAL_GUARD, vm.gs32(OperatorSettings.G_NEUTRAL_GUARD) if human else 0)
	var words := [0, 0, 0]
	var level := 0
	var limit := NO_LIMIT
	var rate := 1.0
	var rounds := []                      # [a human's, the computer's], or [side 0's, side 1's] in versus; [] keeps them
	var by_side := false
	match mode:
		3, 0xd:
			limit = vm.gs32(OperatorSettings.G_VS_ROUND_TIME)
			words[0] = vm.gs32(OperatorSettings.G_STAGE_SELECT_VS)
			rate = _rate(OperatorSettings.G_VS_LIFE_BAR)
			rounds = [vm.gs32(OperatorSettings.G_VS_FIGHT_COUNT), vm.gs32(OperatorSettings.G_VS_FIGHT_COUNT + 4)]
			by_side = true
		7:
			rate = -1.0
		8:
			rounds = [1, 1]
			words = [1, 1, 0]
		0xf:
			pass
		Training.MODE:
			rounds = [Training.ROUNDS, Training.ROUNDS]
			limit = vm.gs32(Training.G_TIME)
			words[0] = 1
		Legend.MODE:
			limit = Legend.CLOCK
			rounds = [Legend.ROUNDS, Legend.ROUNDS]
			level = vm.gs32(OperatorSettings.G_DIFFICULTY_LEGEND)
		_:
			limit = vm.gs32(OperatorSettings.G_ROUND_TIME)
			level = vm.gs32(OperatorSettings.G_DIFFICULTY)
			rate = _rate(OperatorSettings.G_LIFE_BAR)
			var n := vm.gs32(OperatorSettings.G_FIGHT_COUNT)
			rounds = [n, n]
	m.w32(MotionVM.g(RoundFlow.G_LIMIT), limit)
	for k in 3:
		m.w32(MotionVM.g(G_MATCH_WORDS[k]), words[k])
	m.w32(MotionVM.g(G_LEVEL), level)
	for k in 2:
		var f := round.fighters[k]
		if not rounds.is_empty():
			m.w32(f + RoundFlow.NEEDED, rounds[k] if by_side else rounds[0 if m.u8(f + 0x22c6) == 0 else 1])
		if mode == Legend.MODE:
			continue
		var mx := StageAnim.chop(rate * MATCH_LIFE)
		AttractDirector.set_max_life(m, f, mx)
		var life := minf(StageAnim.chop(mx * m.f32(f + AttractDirector.DAMAGE_SCALE)), MATCH_LIFE)
		m.wf(f + RoundFlow.LIFE_START, life)
		m.wf(f + RoundFlow.LIFE, life)
	m.w32(MotionVM.g(G_ROUNDS_TOTAL), m.s32(round.fighters[0] + RoundFlow.NEEDED) + m.s32(round.fighters[1] + RoundFlow.NEEDED))
	round.timer_reset()


## FUN_0019f920 [B03] (sc3_set_game_mode, just before FUN_001a0868): the run's battles DAT_0041a0e0 (MotionVM.G_RUN_BATTLES, the
## voice's tension, MotionVM.match_tension) and its copy: RUN_ENDLESS while DAT_00419d12 is set (FUN_001a0818), else by the mode
## (RUN_LENGTHS); every other mode keeps the value before, here the bout's own memory's (0, as the boot leaves it in the game,
## where a mode before carries it on: no mode that keeps it reads it with a battle past the tension's 5 (training's 1)).  [C code,
## B03 0x19f920 / 0x1a0818 and the jump table 0x4c1200, 2026-12-12; checked: 9 in ai_standard1.json's Standard bout, 0 in the
## training and attract captures after the boot]
func run_length() -> void:
	var n := -1
	if vm.gs8(RoundFlow.G_NO_HUMAN) != 0:
		n = RUN_ENDLESS
	else:
		n = RUN_LENGTHS.get(vm.gs16(HitReact.G_MODE_ID), -1)
	if n >= 0:
		m.w32(MotionVM.g(MotionVM.G_RUN_BATTLES), n)
		m.w32(MotionVM.g(G_RUN_COPY), n)


## A LIFE BAR word (%) as the rate: cvt.s.w, then mul.s by 0.01f.
func _rate(g: int) -> float:
	return StageAnim.chop(float(vm.gs32(g)) * EeMem.f(RATE_UNIT))


## A training bout (game mode 0x1a, after `set_mode` and `set_humans`): FUN_001a0868 case 0x1a (the game's time left as the round
## time, 999999 rounds to win), the time in DAT_0041a0c0, the task started (Training.begin_bout) and fed by the damage pool.
func set_training(t: Training) -> void:
	training = t
	set_match(t.seconds, Training.ROUNDS)
	m.w32(MotionVM.g(Training.G_TIME), t.seconds)
	t.ai = ai
	set_stats(t.stats)
	t.begin_bout(vm)
	vm.on_damage = t.on_damage


## The bout's stage (FUN_001e9738): DAT_00419c88 = id | layout << 8, DAT_00419c8c the id (motion query 0x73, the music title of
## the stage intro, the steps' grass on 15, the "great" cameras), DAT_00419c90 the layout.
const G_STAGE_WORD := 0x419c88
const G_LAYOUT := 0x419c90


func set_stage(id: int, layout := 0) -> void:
	m.w32(MotionVM.g(G_STAGE_WORD), (id & 0xff) | layout << 8)
	m.w32(MotionVM.g(RoundFlow.G_STAGE), id)
	m.w32(MotionVM.g(G_LAYOUT), layout)


## A game's bout starts with the stage intro and the entrances (RoundFlow.battle_start; `continuing`: after a continue, the side
## that continued, which alone enters).  After `set_mode`, `set_humans` and `match_setup`.
func battle_start(continuing := -1) -> void:
	round.battle_start(continuing)


## A game's new battle starts with its load (RoundFlow.battle_load, BattleLoad), which goes on to the battle start; a continue's
## reload goes to `battle_start` at once.  After `set_mode`, `set_humans`, `set_incumbent` and `match_setup`.
func battle_load() -> void:
	round.battle_load()


## The incumbent DAT_00419dd4: the player who holds the cabinet (FUN_001ad178: the versus winner), side `side`'s fighter, 0 for
## none, and its side DAT_00419d18 (the join FUN_0019ea20 [B03], FUN_001ad178).  `set_humans` sets both with one player; with two
## (versus) the flow knows them (GameFlow.player).  After `set_humans`.
func set_incumbent(side: int) -> void:
	m.w32(MotionVM.g(MotionVM.G_INCUMBENT), round.fighters[side] if side == 0 or side == 1 else 0)
	if side == 0 or side == 1:
		m.w8(MotionVM.g(G_PLAYER_SIDE), side)


## The flow's versus records (VersusRecord, one a side, null for none) into the fighters' memory (+0x51e8): the HUD's trophy
## (RoundFlow.trophy_feed) and the scripts' query of the wins read them, the versus end changes them (RoundFlow._versus_end).
func set_versus(records: Array) -> void:
	for k in mini(records.size(), 2):
		if records[k] is VersusRecord:
			(records[k] as VersusRecord).write(m, round.fighters[k])


## The game mode DAT_00419d1e and the battle kind DAT_00419d1c of a bout of the game flow (FUN_001b16c0 / FUN_001b1700, docs/03
## 2.3): mode 9 with kind 1 (the rotation bout) or 2 (a Legend boss's) for the attract bouts, whose longer intro, closer start and
## director (AttractDirector) follow the kind; a player's mode with kind 0 for the others.  (A bare Bout keeps mode 9 and kind 0,
## the captured bouts' state.)
func set_mode(mode: int, kind := 0) -> void:
	m.w16(MotionVM.g(HitReact.G_MODE_ID), mode)
	m.w8(MotionVM.g(RoundFlow.G_SPECIAL), kind)
	round.skip_intro()


## FUN_001af6c8 [B03 FUN_001af708] for the flow's sides (`humans`: per side, true where a player drives it): `+0x22c6` 0 for a
## player and 1 for the computer; with one player the pointers DAT_00419dd0 (MotionVM.G_HUMAN) / 0x419dcc to its fighter and the
## other, the incumbent DAT_00419dd4 and the sides 0x419d15 / 0x419d16 / 0x419d18, DAT_00419d12 = 0; with two players or none, or in
## the modes 3 / 0xb / 0xd / 0x15 / 0x19, DAT_00419d12 = 1 and the pointers 0 (the sides 0xff).  After `set_mode`.
const G_COMPUTER_SIDE := 0x419d15
const G_HUMAN_SIDE := 0x419d16
const G_PLAYER_SIDE := 0x419d18
const NO_HUMAN_MODES := [3, 0xb, 0xd, 0x15, 0x19]


## FUN_001b16c0's sides of an attract bout (mode 9, docs/03 2.3): `+0x22c6` 1 on P1 and 2 on P2; and the attract's Legend boss
## bout's rank DAT_0041a7f0 (FUN_0019f0e0: 3, 2, 1 in turn, P1 the Legend table's record of that rank; 0 in the rotation bout,
## the match reset's) with that record (`record`: LegendTable's dict) for the director's PROFILEK panel (ProfilePanel).  After
## `set_humans`.
func attract_sides(rank := 0, record := {}) -> void:
	m.w8(round.fighters[0] + AttractDirector.F_SIDE, 1)
	m.w8(round.fighters[1] + AttractDirector.F_SIDE, 2)
	m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), rank)
	director.legend_record = record


## Side `s` joins as a challenger while this bout runs (FUN_0019ea20 -> FUN_0019e7f8(1, 0) [B03], from the overlay before the
## scene's task): a player's side from now on, the result lock on (every phase reads it), the game mode 0xd with its match set-up
## (both lives full again, the HUD off by then) and both sides to enter.  The game it interrupts is kept before it (GameFlow).
## Not ported, without a reader in what follows: the human's run clock copied to the computer's side, its bit +0x39bc 0x8000 and
## the pause controller's reset.  [C code]
func challenged(s: int) -> void:
	m.w8(round.fighters[s] + RoundFlow.F_SIDE_KIND, 0)
	if m.u8(round.fighters[1 - s] + RoundFlow.F_SIDE_KIND) == 0:   # FUN_001e6758
		m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN), 1)
	m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), RoundFlow.VERSUS_MODE)
	match_setup()
	for f in round.fighters:
		m.w32(f + RoundFlow.F_ENTER, 1)


## The end of the challenger's window (FUN_001a88d8 [B03] at its frame 0x14a): the lock off, both sides players' (FUN_001af708).
func challenge_over() -> void:
	m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 0)
	set_humans([true, true])


## The computer players of this bout (Ai.start): the match reset and both sides' command files, then the AI drives every side
## `humans` does not mark (its pad words from the feet task; `step` leaves them).  `files` (side -> bytes) stands in for the
## viewer's assets/ai files.  Call it once the fighters are in (after `add`) and before the round's fight phase.
func enable_ai(humans: Array, files := {}) -> void:
	ai = Ai.new(vm)
	ai.start(round.fighters[0], round.fighters[1], humans, files)
	round.ai = ai
	director.ai = ai
	if training:                                      # the CPU mode on the computer's side (Training.apply_mode)
		training.ai = ai
		training.apply_mode()


## The Standard run's words the computer's brain reads (FUN_002fdd30, FUN_0022c8a0): the final opponent DAT_0041a1ef and the
## computer brain's level adjustment `+0x1a10` the continues raised (StandardRun.adjust).  After `enable_ai` and `set_humans`.
func set_cpu_run(final_id: int, adjust: int) -> void:
	m.w8(MotionVM.g(AiBrain.G_FINAL), final_id)
	var side := vm.gs8(G_COMPUTER_SIDE)
	if side >= 0 and side < 2:
		m.w32(AiBrain.brain(side) + AiBrain.B_LEVEL_ADJUST, adjust)


## True when the AI drives side `side` (enable_ai).
func ai_side(side: int) -> bool:
	return ai != null and side < 2 and not ai.humans[side]


## The players' sides (`players`: per side, true where a pad drives it) read their pads as the game's: control type 1
## (FUN_001b1700), so their directions are the screen's, `eye()` the view camera's eye (MotionVM.view_eye).  Without an eye the
## sides stay as at a round's start.  The other sides keep type 2, whose directions are relative to the opponent.  Call it once
## the fighters are in (after `add`).
func player_pads(players: Array, eye := Callable()) -> void:
	vm.view_eye = eye
	for k in 2:
		if players[k]:
			m.w32(round.fighters[k] + AiBrain.F_TYPE, Ai.TYPE_HUMAN)


func set_humans(humans: Array) -> void:
	for k in 2:
		m.w8(round.fighters[k] + 0x22c6, 0 if humans[k] else 1)
	var one := bool(humans[0]) != bool(humans[1])
	if not one or vm.gs16(HitReact.G_MODE_ID) in NO_HUMAN_MODES:
		m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN), 1)
		m.w8(MotionVM.g(G_COMPUTER_SIDE), 0xff)
		m.w8(MotionVM.g(G_HUMAN_SIDE), 0xff)
		m.w32(MotionVM.g(MotionVM.G_COMPUTER), 0)
		m.w32(MotionVM.g(MotionVM.G_HUMAN), 0)
		return
	var h := 0 if humans[0] else 1
	m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN), 0)
	m.w8(MotionVM.g(G_COMPUTER_SIDE), 1 - h)
	m.w8(MotionVM.g(G_HUMAN_SIDE), h)
	m.w8(MotionVM.g(G_PLAYER_SIDE), h)
	m.w32(MotionVM.g(MotionVM.G_COMPUTER), round.fighters[1 - h])
	m.w32(MotionVM.g(MotionVM.G_HUMAN), round.fighters[h])
	m.w32(MotionVM.g(MotionVM.G_INCUMBENT), round.fighters[h])


const G_BATTLE := 0x419d20                # DAT_00419d20 (s16): the battle counter, the run's battle n (DAT_0041a6dc)


## The run's state at a bout's start (StandardRun): the human's clock (`clock`: StandardRun's seven words at +0x517c) and its
## statistics block of the game's earlier bouts (`stats`: BattleStats.read_block, empty in a new game), battle `n`.  After
## `set_humans`; without a human player nothing but the battle n is written.
func set_run(clock: PackedInt32Array, stats: PackedByteArray, n: int) -> void:
	set_battle(n)
	var h := vm.gs32(MotionVM.G_HUMAN)
	if h == 0:
		return
	for k in clock.size():
		m.w32(h + RoundFlow.RUN_CLOCK + 4 * k, clock[k])
	set_stats(stats)


## The human's statistics block of the game's earlier bouts into its fighter (the game keeps it there; FUN_001a22e0 puts it back
## after a challenge).  After `set_humans`.
func set_stats(stats: PackedByteArray) -> void:
	var h := vm.gs32(MotionVM.G_HUMAN)
	if h != 0:
		BattleStats.write_block(m, h, stats)


## The run's battle n in the battle counter DAT_00419720, which the match's result code reads (RoundFlow.match_code: 5 at the
## last battle), and DAT_0041a0dc (the Legend run: LegendRun.battle, 1 .. 8), which the computer's levels read.
func set_battle(n: int) -> void:
	m.w16(MotionVM.g(G_BATTLE), n)
	m.w32(MotionVM.g(AiBrain.G_RUN_BATTLE), n)


## The human's run clock (+0x517c: StandardRun's seven words), empty without a human player.
func run_clock() -> PackedInt32Array:
	var c := PackedInt32Array()
	var h := vm.gs32(MotionVM.G_HUMAN)
	if h != 0:
		for k in StandardRun.CLOCK_WORDS:
			c.append(m.s32(h + RoundFlow.RUN_CLOCK + 4 * k))
	return c


## The human's run clock and statistics block after the bout ({} without a human player).
func run_state() -> Dictionary:
	var c := run_clock()
	if c.is_empty():
		return {}
	return {"clock": c, "stats": BattleStats.read_block(m, vm.gs32(MotionVM.G_HUMAN))}


## The system's frame counters (DAT_00399588 / 0x39958c the frames, DAT_00399590 the VSync count with its halves, quarters and
## eighths and sixteenths at 0x399594 / 0x399598 / 0x39959c / 0x3995a0; FUN_0012fd70 [B03]): one each a tick [L: the game's
## VSync count also gains a dropped frame].
const COUNTERS := 0x399588


func tick_counters() -> void:
	var c := MotionVM.g(COUNTERS)
	if not m.has(c, 0x18):
		return
	m.w32(c, m.u32(c) + 1)
	m.w32(c + 4, m.u32(c + 4) + 1)
	var v := m.u32(c + 8) + 1
	m.w32(c + 8, v)
	m.w32(c + 12, v >> 1)
	m.w32(c + 16, v >> 2)
	m.w32(c + 20, v >> 3)
	if m.has(c + 24, 4):                     # (outside the captures' ranges)
		m.w32(c + 24, v >> 4)            # BoutCamera.COUNT_16


## FUN_001b2540 on the restored matrices: the hit detection FUN_001b8d58 with no layer 6 / 7 rules (whatever the states), the
## light zones (FUN_001be3a8), then FUN_001bec48 per fighter (StagePush.ground_words).
func _replay_restored() -> void:
	var f1 := round.replay.fighters[0]
	var f2 := round.replay.fighters[1]
	if world.hits:
		world.hits.run(f1 + WorldStep.OWNER, m.u32(f1 + 0xb94), f2 + WorldStep.OWNER, m.u32(f2 + 0xb94), [false, false, false, false])
	world.light_zones(f1, f2)
	if world.stage:
		world.stage.ground_words(f1)
		world.stage.ground_words(f2)


## The world task and the 2ND tasks: the shapes and positions move (WorldStep.push_and_follow with the hit detection and the
## contact pass), then each fighter's hit reaction and tail (HitReact.task_2nd), then the feet task FUN_001ddc58 (the statistics,
## the steps on the floor, the AI).  The phase machine closes the tick: the game runs it at the head of the next one, in the
## scene's update before every task (sc3_scene08_update_battle FUN_001a73f8 [B03]), so the feet task reads this tick's round
## words.  The end of the tick goes to the hit log.
func world_step() -> void:
	if world == null:
		_world()
	_model_words()
	var feet := false                                   # the feet task runs its fighters' part this frame
	var world_ran := round.world_runs()
	var solo := round.phase() in SOLO_FEET_PHASES
	if not round.frozen():                              # the world task, the 2ND tasks and the feet stop under the freeze
		var runs := round.world_runs()                  # the world's tasks live while DAT_00419d10 is set (RoundFlow.world_start)
		var one := one_sided()
		if runs:
			if one:                                     # FUN_001dd838: P1 alone (the demonstration)
				world.push_and_follow_one(MotionVM.P1)
			else:
				world.push_and_follow(MotionVM.P1, MotionVM.P2)
		for s in sides:
			s.task_2nd.task_2nd(s.f)
		feet = runs and (solo or round.world_feet())
		if feet and world.feet != null:                 # FUN_001bcef0 in the feet task after the world task
			var human := vm.gs32(MotionVM.G_HUMAN)
			var walkers := sides.filter(func(s: FighterMotion) -> bool: return not solo or s.f == human)
			for s in walkers:
				world.feet.contacts(s.f)
			for s in walkers:
				world.feet.weapon(s.f)
			world.feet.tick(walkers.map(func(s: FighterMotion) -> int: return s.f))
		if feet and solo:
			world.light_zones(MotionVM.P1, MotionVM.P2)     # the solo feet's own FUN_001be3d0
	seen.clear()
	if sides.size() == 2:
		if world_ran:
			seen = WorldStep.seen_points(vm, round.phase(), round.fighters[0], round.fighters[1])
		if world_ran and not solo:                      # the feet task's flags, events and statistics (also under the freeze),
			WorldStep.feet_flags(vm, round.fighters[0], round.fighters[1])   # then
			BattleStats.feet_events(vm, round.fighters[0], round.fighters[1])
			BattleStats.frame_end(vm, round.fighters[0], round.fighters[1])
		if feet and ai != null and not solo:            # its dispatcher (FUN_001ddc58: this order)
			ai.feet_step(world.resolve.ready)
		if round.skills != null:                        # the effects' master (priority 500) behind the feet task: this frame's
			round.skills.step()                         # ability events, which the scene's update clears
		scene_update()
		if round.frozen() and world.feet != null:       # the K.O. replay: the 1ST tasks on the matrices its step restored
			world.feet.replay_frame(sides.map(func(s: FighterMotion) -> int: return s.f))
	for s in sides:
		hits.record(s.side, m.region(s.f))


## The head of the next tick, the scene's update before its tasks: both fighters' ability events dropped (FUN_001ffab0), the
## phase machine, scene 8's replay record (FUN_001b1ef8) and the attract director.  (Its attack windows are `step`'s
## battle_update.)
func scene_update() -> void:
	for f in round.fighters:
		WeaponEffects.clear_events(vm.m, f)
	round.step()
	round.replay.record()                               # after the phase step
	director.step()                                     # after the phase timer's step (docs/09 9.1)


func _world() -> void:
	world = WorldStep.new(vm)
	for s in sides:
		m.wf(s.f + WorldStep.OWNER + WorldStep.O_RADIUS, FighterMotion.BODY_RADIUS)
		m.wf(s.f + WorldStep.OWNER + WorldStep.O_RAMP, 1.0)
	if floors != null:
		world.stage = floors
	else:
		floors = StagePush.new(vm)
		if not stage_table.is_empty():
			world.stage = floors
			world.stage.load_table(stage_table, FighterMotion.STAGE_TABLE_AT)
	floors.on_effect = stage_events
	vm.point_ground = floors.point_on_ground
	vm.floor_height = floors.height_at                 # query 0x1e: a bone's height over the stage's floor
	world.ground = GroundPass.new(vm, floors)
	if not legs_on:
		world.ground.legs = null
	world.feet = FootSteps.new(vm, floors)
	world.feet_of = sides.map(func(s): return s.f)
	world.hits = HitTest.new(vm, floors)
	world.resolve = HitResolve.new(vm)
	floors.on_replay = round.replay.event              # the K.O. replay's stream: the walls' and the dust's records,
	world.feet.on_replay = round.replay.event          # and the playback's steps on the restored matrices
	round.replay.on_restored = _replay_restored
