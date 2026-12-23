class_name AiBrain
extends RefCounted
## The computer players' brains (docs/07-fighter-state-and-move-system.md 1.6, docs/06-combat-logic.md 9): their memory, the
## command file's load and set-up, the resets and the level setters, ported as the game runs them (B03) on the bout's EeMem at the
## game's addresses: the brains 0x44bd28 + side x 0x1ad8, the per-side objects 0x452740 + side x 0xd0 (the pad history and the
## dispatcher's state), the per-side fighter words 0x4528e8 + side x 0x14 and the move memory 0x452930.  The AI's addresses here
## are B03 ones, as docs/07 1.6 names them; the shared globals go through MotionVM.g (A10 constants).
##
## * `match_reset(f)` FUN_00231700 (from sc3_match_state_reset, each fighter at a match's start).
## * `load(f, at, file)` FUN_00236bf0: the brain's init, `+0x3de0` = the buffer, the COMLOAD request, and the loader task
##   FUN_00234df0's set-up chain (`setup`) ending with the ready flag `+0x3de4`.  The game runs the chain when the file has arrived
##   (a bout's tick 5 in the attract, its tick 9 in a Standard bout: docs/07 1.6); the port has the file at once.  The AI step also
##   waits for the status flag 0x1e (`+0x238e`), set from the fight's start, so the earlier flag changes no step.
## * `bout_start(f)` FUN_0019f9c0 (sc3_phase2_fight): the full reset FUN_0022d6d0 and the mood seeding FUN_0022d8a8.
## * The level setters FUN_0022c8a0 / FUN_0022c918, the mode's levels FUN_002313c0 and sc3_ai_set_tactic.
## The products and sums round as the EE's FPU does (StageAnim.chop / fpu_add); the libc draws are the bout's (`vm.rng`).
## Paths the port does not run yet are counted in `unknown` (name -> calls) and leave the state as it is.

const BRAINS := 0x44bd28                  # brain of side s: BRAINS + s x BRAIN_SIZE
const BRAIN_SIZE := 0x1ad8
const AI_INDEX := GameRng.AT_AI_TURNS     # FUN_0022c1c8's and sc3_ai_rand's generator indices (0x44bd00 / 0x44bd04), the brains after
const AI_END := 0x44f2e0
const SIDES := 0x452740                   # per-side object: +0x10 the fighter, +0x30 + 4 s the last control type, +0x50 the dummy
const SIDE_SIZE := 0xd0
const SIDE_FIGHTERS := 0x4528e8           # per-side fighter word (FUN_00242800), 0x14 bytes a side
const SIDE_FIGHTER_SIZE := 0x14
const MOVE_MEMORY := 0x452930             # docs/06 9.4: 2 sides x 32 entries of 12 bytes, then the words +0x300 .. +0x314
const SIDES_END := 0x452c80
const LEVEL_TABLES := 0x44f3c8            # 1 once the boot loaded the level tables (FUN_002318a0), their pointers after it
const LEVEL_TABLES_SIZE := 0x100
const FIGHTERS := 0x41ad10                # DAT_0041ad10[side]: the fighter objects (A10 0x41b310, CameraDirector.FIGHTER_TABLE)

const F_SIDE := 0x22c0                    # s8
const F_OPP := 0x22cc
const F_TYPE := 0x2318                    # the control type (docs/07 3.3): 1 a human, 2 the AI, ...
const F_RESOURCE := 0x2322                # s16: the resource id (docs/04 2.2.1), the command file's a1 slot / 8
const F_CMD := 0x3de0                     # the command file's buffer
const F_READY := 0x3de4                   # the AI ready flag (FUN_00231650 runs the step only when it is set)
const F_LIFE_SCALE := 0x3a00
const F_LIFE := 0x3a0c
const V_AI_INPUT := 0x1d                  # the status value FUN_00237b18 clears (sc3_set_value(f, 0x1d, 0, 4))

const B_FIGHTER := 0x10
const B_OPPONENT := 0x14
const B_EVENTS := 0x28                    # the event table: section 2, or a sub-table of section 5 (the tactic)
const B_TACTICS := 0x2c                   # section 5
const B_SECT4 := 0x3c
const B_COMMANDS := 0x40                  # section 1's entries (its first dword + 4)
const B_SECT0 := 0x828
const B_SECT0_ON := 0x840                 # COMLOAD clears it, the set-up sets it
const B_FILE_SIZE := 0x858                # the loaded size (whole sectors) & 0xffff
const B_LEVEL2_COPY := 0x884              # FUN_002355f0: the second level, 0 .. 12
const B_NCMD := 0x10a8
const B_SECT0_WORDS := 0x1438
const B_LEVEL := 0x15fc                   # the skill level 0 .. 6
const B_LEVEL2 := 0x1604                  # the second level 0 .. 6
const B_TACTIC := 0x160c
const B_LEVEL_ADJUST := 0x1a10            # FUN_0022c8a0 lowers the Standard mode's level by it (at most 2)
const B_KEY := 0x1a24                     # s16

const SECTOR := 0x800                     # the loader reads whole sectors: the size the task passes on
const LEVEL_MAX := 6
const LEVEL2_COPY_MAX := 12
const ADJUST_MIN := -2
const ADJUST_MAX := 2                     # FUN_00231378: a continue adds one to `+0x1a10`, at most 2
const MODE_LEGEND := Legend.MODE
const G_FINAL := 0x41a7ef                 # DAT_0041a1ef [A10 0x41a7ef] (u8): the Standard run's final opponent
const G_RUN_BATTLE := 0x41a6dc            # DAT_0041a0dc [A10 0x41a6dc]: the run's battle, 1-based (Bout.set_battle)
## The computer's levels at a bout's start (docs/06 9.8; the images' bytes, `test_ai_brain.gd` with SC3_B03_IMAGE), rows by
## the difficulty 0 .. 5: Standard 0x482280 (level) / 0x4822c8 (`+0x1604`) by battle - 1, past battle 8 by the final opponent
## (FUN_002fdd30); Legend 0x482a68 / 0x482a98 by battle - 1 (FUN_002ffb58).
const STANDARD_LEVELS := [
	[0, 0, 0, 1, 1, 1, 2, 2, 2, 2, 2], [0, 0, 1, 1, 2, 2, 3, 3, 3, 3, 3], [1, 1, 2, 2, 3, 3, 3, 3, 3, 3, 3],
	[2, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4], [3, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5], [4, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5]]
const STANDARD_LEVELS2 := [
	[0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2], [0, 0, 1, 1, 1, 2, 2, 3, 2, 3, 3], [1, 1, 2, 2, 2, 3, 3, 3, 3, 4, 4],
	[2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 4], [3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4], [4, 4, 5, 5, 5, 5, 5, 5, 5, 5, 5]]
const LEGEND_LEVELS := [
	[0, 0, 0, 1, 3, 1, 1, 2], [0, 0, 1, 1, 3, 2, 2, 3], [1, 1, 2, 2, 3, 3, 3, 3], [2, 3, 3, 3, 4, 4, 4, 4],
	[3, 4, 4, 4, 5, 4, 4, 5], [4, 5, 5, 5, 5, 5, 5, 5]]
const LEGEND_LEVELS2 := [
	[0, 0, 1, 1, 3, 1, 1, 2], [0, 1, 1, 2, 3, 2, 2, 3], [1, 2, 2, 2, 4, 2, 2, 3], [2, 3, 3, 3, 4, 3, 3, 4],
	[3, 4, 4, 4, 4, 4, 4, 4], [4, 5, 5, 5, 5, 5, 5, 5]]
const STANDARD_FINAL_FROM := 9            # from this battle on the final opponent picks the column
const FINAL_ABYSS := 0x26                 # ... Abyss: the battle's own
const FINAL_NIGHT_TERROR := 0x27          # ... Night Terror: the battle + 1; others battle - 1
const DIFFICULTY_TOP := 5                 # EXTREMELY HARD: no Standard adjustment
const MODE_STANDARD := 1
const MODE_ARCADE_TABLES := 2             # console modes the arcade never stores (docs/06 9.9): not ported
const MODE_SKIP := 0xf
const DUMMY_KEEP := 0x2b                  # FUN_00237b18: the control type it leaves alone
const AI_TYPES_MAX := 3                   # FUN_00237b18: types below it (human, AI) reset the VM; the others the dummy
const DUMMY_STAND := 5                    # the training's CPU STAND control type ...
const DUMMY_GUARD := 0x60                 # ... and CPU RANDOM GUARD (FUN_002f9dc8)
const DUMMY_TABLE_STAND := 0x4b4668       # FUN_00237138: the default behaviour table (type 5 and its group) ...
const DUMMY_TABLE_GUARD := 0x4b3b28       # ... and type 0x60's
# the mood seeding's constants (the words of the code: 0x3d4ccccc, 0x3ecccccc, 0x3dcccccc, 0x3f199999, 5.0)
const MOOD_A_SCALE := 0.049999997
const MOOD_A_BASE := 0.39999998
const MOOD_B_SCALE := 0.099999994
const MOOD_B_BASE := 0.59999996
const MOOD_SPAN := 5.0
const MOOD_C := 0xf
const MOOD_D := 0x10

var vm: MotionVM
var m: EeMem
var unknown := {}                         # the paths not ported: name -> calls


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m


## A path the port does not run: counted in `unknown`.
func _gap(name: String) -> void:
	unknown[name] = unknown.get(name, 0) + 1


## The AI's memory where the bout has none (a capture brings its own): the indices and brains, the per-side objects and words and
## the move memory, the level tables' flag (1: the boot loaded them) and the fighter table.
func map_globals() -> void:
	if not m.has(AI_INDEX, AI_END - AI_INDEX):
		m.alloc(AI_INDEX, AI_END - AI_INDEX)
	if not m.has(SIDES, SIDES_END - SIDES):
		m.alloc(SIDES, SIDES_END - SIDES)
	if not m.has(LEVEL_TABLES, 4):
		m.alloc(LEVEL_TABLES, LEVEL_TABLES_SIZE)
		m.w32(LEVEL_TABLES, 1)
	if not m.has(FIGHTERS, 8):
		m.alloc(FIGHTERS, 8)


## The fighter table DAT_0041ad10 (the bout's two fighters by side).
func set_fighters(p1: int, p2: int) -> void:
	m.w32(FIGHTERS, p1)
	m.w32(FIGHTERS + 4, p2)


static func brain(side: int) -> int:
	return BRAINS + side * BRAIN_SIZE


static func side_object(side: int) -> int:
	return SIDES + side * SIDE_SIZE


func side_of(f: int) -> int:
	return m.s8(f + F_SIDE)


func brain_of(f: int) -> int:
	return brain(side_of(f))


## FUN_00231700: the brain's init, the side object's reset and its fighter, the side's fighter word (sides 0 and 1 only).
func match_reset(f: int) -> void:
	var s := side_of(f)
	if s >= 2:
		return
	init_brain(brain(s), f)
	var o := side_object(s)
	m.w32(o + 0x38, 0)                    # FUN_00236f90
	m.w32(o + 0x34, 0)
	m.w32(o + 0x30, 0)
	m.w32(o + 0x3c, 0)
	_side_dummy(o)
	m.w32(o + 0x10, f)                    # FUN_00237088
	_dummy_fighter(m.u32(o + 0xc0), f)
	m.w32(SIDE_FIGHTERS + s * SIDE_FIGHTER_SIZE, f)


## FUN_00236fc0: the dummy object at +0x50 (FUN_00251260 clears its first two words) with the default behaviour table 0x4b4668.
func _side_dummy(o: int) -> void:
	var d := o + 0x50
	m.w32(o + 0xc0, d)
	m.w32(d, 0)
	m.w32(d + 4, 0)
	m.w32(o + 0xac, DUMMY_TABLE_STAND)


## FUN_00237ce0: the dummy's fighter and its opponent.
func _dummy_fighter(d: int, f: int) -> void:
	m.w32(d + 0x10, f)
	m.w32(d + 0x14, m.u32(f + F_OPP))


## FUN_0022d5a0: the brain's fighter and opponent, the request, state and level words cleared, the two 30-entry arrays
## +0x1738 / +0x18a0 cleared, `+0x171c` / `+0x1720` = -1.
func init_brain(b: int, f: int) -> void:
	m.w32(b + B_FIGHTER, f)
	m.w32(b + B_TACTIC, 0)
	m.w32(b + B_OPPONENT, m.u32(f + F_OPP))
	for o in [0x15f4, 0x15f0, 0x15ec, 0x1638, 0x163c, 0x164c, 0x15f8, 0x16a0, 0x16c4, 0x16d4, 0x16c8, 0x16cc, 0x16d0, 0x1678,
			0x167c, 0x16bc, 0x15e4, 0x1654, 0x1658, 0x1688, 0x1690, 0x1660, 0x172c, 0x1730, 0x16e8, 0x16e4, 0x814, 0x1694]:
		m.w32(b + o, 0)
	for o in range(0x1530, 0x1548, 4):
		m.w32(b + o, 0)
	_clear_arrays(b)
	m.w32(b + 0x1600, 0)
	m.w32(b + 0x171c, -1)
	m.w32(b + 0x1734, 0)
	m.w32(b + 0x1730, 0)
	m.w32(b + 0x172c, 0)
	m.w32(b + 0x1728, 0)
	m.w32(b + 0x1720, -1)
	m.w32(b + B_LEVEL, 0)


## The two arrays of 30 entries of three words (+0x1738 .. +0x18a0, +0x18a0 .. +0x1a08) FUN_0022d5a0 and FUN_0022d6d0 clear.
func _clear_arrays(b: int) -> void:
	for o in range(0x1738, 0x1a08, 4):
		m.w32(b + o, 0)


## FUN_00236bf0 + FUN_00236d70 + sc3_ai_comload + the loader task's status 1 (FUN_00234df0): `file` (the a1 command file, slot
## fighter id x 8) mapped at `at` (replacing what is mapped there), the fighter's buffer pointer at it, the brain set up and the
## ready flag set; without a resource id (`+0x2322` < 0) the game requests no file.  The game reads the file in whole sectors and
## passes the sector-rounded size on (`+0x858`).  A buffer inside a region mapped at another base would stay hidden under it
## (EeMem.add replaces only the same base): counted in `unknown`, no set-up.
func load(f: int, at: int, file: PackedByteArray, arrived := true) -> void:
	var b := brain_of(f)
	init_brain(b, f)
	m.w32(f + F_CMD, at)
	if m.s16(f + F_RESOURCE) < 0:
		return
	if m.has(at) and m.region(at).is_empty():
		_gap("command buffer inside a mapped region")
		return
	m.add(at, file)
	m.w32(b + B_SECT0_ON, 0)              # sc3_ai_comload
	if arrived:
		setup(f, file.size())


## The loader task FUN_00234df0 on status 1 (the file of `size` bytes arrived, whole sectors read; the arena's commit FUN_001a5ba0
## has no port: the file is mapped).
func setup(f: int, size: int) -> void:
	var b := brain_of(f)
	m.w32(b + B_FILE_SIZE, ((size + SECTOR - 1) / SECTOR * SECTOR) & 0xffff)   # FUN_00235130
	m.w32(b + 0x860, 1)
	bind(b, f)
	full_reset(b)
	var cmd := m.u32(f + F_CMD)
	m.w32(b + B_SECT0_WORDS, GameRng.tdiv(chunk_size(cmd, 0), 4))    # FUN_00235280
	m.w32(b + B_SECT0_ON, 1)
	m.w32(b + B_SECT0, chunk(cmd, 0))
	var s1 := chunk(cmd, 1)                           # FUN_00235320
	m.w32(b + B_COMMANDS, s1 + 4)
	m.w32(b + B_NCMD, m.u32(s1))
	m.w32(b + B_SECT4, chunk(cmd, 4))                 # FUN_00235460
	vm_clear(b)                                       # FUN_00233d48
	m.w32(b + B_EVENTS, chunk(cmd, 2))                # FUN_00235380
	m.w32(b + B_TACTICS, chunk(cmd, 5))               # FUN_002353c0
	m.w32(SIDE_FIGHTERS + side_of(f) * SIDE_FIGHTER_SIZE, f)
	m.w32(f + F_READY, 1)


## FUN_00233d88: brain b bound to fighter f and its opponent, the command VM's position and sensors cleared (the set-up and a
## tactic's command start).
func bind(b: int, f: int) -> void:
	m.w32(b + B_FIGHTER, f)
	m.w32(b + 0x30, 1)
	m.w32(b + B_OPPONENT, m.u32(f + F_OPP))
	for o in [0x1440, 0x820, 0x824, 0x10bc, 0x10dc]:
		m.w32(b + o, 0)
	for o in range(0x14c4, 0x14e4, 4):
		m.w32(b + o, 0)


## sc3_container_chunk: the address of chunk `i` of the container at `c` (u32 count, u32 offsets from the container).  An index
## past the count is the game's error path (FUN_0036e1a8): not ported, counted, 0.
func chunk(c: int, i: int) -> int:
	if i >= m.s32(c):
		_gap("chunk past the count")
		return 0
	return (c + m.u32(c + 4 + 4 * i)) & 0xffffffff


## FUN_001a5ca8: chunk `i`'s size (the next offset less its own).
func chunk_size(c: int, i: int) -> int:
	return m.s32(c + 8 + 4 * i) - m.s32(c + 4 + 4 * i)


## FUN_00233d48 (with FUN_00234dd0): the command VM's state words cleared.
func vm_clear(b: int) -> void:
	for o in [0x10c0, 0x1440, 0x820, 0x10ac, 0x30, 0x824, 0x10b8, 0x10bc, 0x10b0, 0x34]:
		m.w32(b + o, 0)


## FUN_0022d6d0: the full reset (the bout's start and the set-up).  The stage's area polygon FUN_001fd588 (AiArea at 0x527470,
## read only by the AI's ring-edge senses), the move memory cleared (FUN_00242b70), the brain's request, tactic-history and state
## words, the arrays, then the mode's levels FUN_002313c0 and sc3_ai_set_tactic(b, 0).
func full_reset(b: int) -> void:
	AiArea.build(m, AiArea.key_of(vm))
	clear_move_memory()
	m.w32(b + 0x1658, 0)                              # FUN_0022dbb0
	m.w32(b + 0x15ec, 0)
	m.w32(b + 0x15f0, 0)
	m.w32(b + 0x1654, 0)
	m.w32(b + 0x1524, 2)                              # FUN_00243380
	m.w32(b + 0x1504, 0)                              # FUN_00243060
	m.w32(b + 0x1508, 0)                              # FUN_00243010
	m.w32(b + 0x150c, 0)                              # FUN_002430b0
	for o in [0x15d4, 0x1528, 0x15cc, 0x1648]:
		m.w32(b + o, 0)
	m.w16(b + B_KEY, 0)
	for o in [0x1a14, 0x16b0, 0x16b8, 0x16a8, 0x16ac, 0x15b4, 0x15ac, 0x15b8, 0x15bc, 0x15f4, 0x15f0, 0x1638, 0x163c, 0x1650,
			0x1654, 0x1660, 0x1664, 0x1674, 0x16a0, 0x16c4, 0x16d4, 0x16c8, 0x16cc, 0x16d0, 0x1678, 0x167c, 0x44, 0x16ec, 0x1670,
			0x16dc, 0x1688, 0x1694, 0x168c]:
		m.w32(b + o, 0)
	m.w32(b + 0x10dc, 0)                              # FUN_00236b30
	for o in [0x172c, 0x1730, 0x16e8, 0x16e4]:
		m.w32(b + o, 0)
	_clear_arrays(b)
	for o in [0x1730, 0x172c, 0x1728]:
		m.w32(b + o, 0)
	mode_levels(b)
	set_tactic(b, 0)


## FUN_00242b70(0x452930): both sides' 32 move-memory entries (u32, u16, u16, u32) and the words +0x300 .. +0x314 cleared.
func clear_move_memory() -> void:
	for o in range(0, 0x318, 4):
		m.w32(MOVE_MEMORY + o, 0)


## FUN_0022d8a8: the mood seeding at a bout's start.  The request and state words cleared, the VM's (FUN_00233d48), `+0x162c` =
## own life x scale less the opponent's, then four libc draws r: `+0x161c` = r x 0.05 + 0.4, `+0x1620` = r x 0.1 + 0.6,
## `+0x1624` = 15 - int(r x 5), `+0x1628` = int(r x 5) + 16 (mul.s / add.s / sub.s as the EE rounds them; cvt.w.s toward zero).
func mood_seed(b: int) -> void:
	for o in [0x15f4, 0x15f0, 0x1638, 0x163c, 0x1650, 0x1654, 0x16a0]:
		m.w32(b + o, 0)
	vm_clear(b)
	m.w32(b + 0x10dc, 0)                              # FUN_00236b30
	m.w32(b + 0x1528, 0)
	m.w32(b + 0x1610, 0)
	var own := m.u32(b + B_FIGHTER)
	var opp := m.u32(b + B_OPPONENT)
	var a := StageAnim.chop(m.f32(own + F_LIFE) * m.f32(own + F_LIFE_SCALE))
	var c := StageAnim.chop(m.f32(opp + F_LIFE) * m.f32(opp + F_LIFE_SCALE))
	m.wf(b + 0x162c, StageAnim.fpu_add(a, -c))
	m.wf(b + 0x161c, StageAnim.fpu_add(StageAnim.chop(vm.rng.libc_float() * EeMem.f(MOOD_A_SCALE)), EeMem.f(MOOD_A_BASE)))
	m.wf(b + 0x1620, StageAnim.fpu_add(StageAnim.chop(vm.rng.libc_float() * EeMem.f(MOOD_B_SCALE)), EeMem.f(MOOD_B_BASE)))
	m.w32(b + 0x1624, MOOD_C - int(StageAnim.chop(vm.rng.libc_float() * MOOD_SPAN)))
	var r := vm.rng.libc_float()
	for o in [0x15cc, 0x1648, 0x1a14, 0x16b8, 0x16a8, 0x16ac, 0x15b4, 0x15ac, 0x15b8]:
		m.w32(b + o, 0)
	m.w32(b + 0x1628, int(StageAnim.chop(r * MOOD_SPAN)) + MOOD_D)
	for o in [0x15bc, 0x15f0, 0x1638, 0x163c, 0x1650, 0x1654, 0x1660, 0x1664, 0x1674, 0x16a0, 0x16c4, 0x16d4, 0x16c8, 0x16cc,
			0x16d0, 0x1678, 0x167c, 0x44, 0x16ec, 0x1670, 0x16dc, 0x1688, 0x1694, 0x168c]:
		m.w32(b + o, 0)
	m.w32(b + 0x10dc, 0)                              # FUN_00236b30


## FUN_0019f9c0 (sc3_phase2_fight, each fighter at the fight's start): the full reset and the mood seeding, then the mode's
## levels for the computer's fighter DAT_004197cc: Standard FUN_002fdd30, Legend FUN_002ffb58; the console modes 0xb / 0x12
## the arcade never stores are counted in `unknown`.
func bout_start(f: int) -> void:
	var b := brain_of(f)
	full_reset(b)
	mood_seed(b)
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode == 0xb or mode == 0x12:
		_gap("bout start mode %d" % mode)
	elif f == vm.gs32(MotionVM.G_COMPUTER):
		if mode == MODE_STANDARD:
			standard_levels()
		elif mode == MODE_LEGEND:
			legend_levels()


## FUN_002fdd30: the computer side's (DAT_00419d15) levels by the battle and the difficulty DAT_0041a78c, past battle 8 by the
## final opponent, then tactic 0.
func standard_levels() -> void:
	var n := vm.gs32(G_RUN_BATTLE)
	var column := n - 1
	if n >= STANDARD_FINAL_FROM:
		var final_id := vm.gs8(G_FINAL)
		if final_id == FINAL_NIGHT_TERROR:
			column = n + 1
		elif final_id == FINAL_ABYSS:
			column = n
	_run_levels(STANDARD_LEVELS, STANDARD_LEVELS2, column)


## FUN_002ffb58: the computer side's levels by the battle (DAT_00419720) and the difficulty, then tactic 0.
func legend_levels() -> void:
	_run_levels(LEGEND_LEVELS, LEGEND_LEVELS2, vm.gs16(Bout.G_BATTLE) - 1)


func _run_levels(levels: Array, levels2: Array, column: int) -> void:
	var side := vm.gs8(Bout.G_COMPUTER_SIDE)
	var d := vm.gs32(Bout.G_LEVEL)
	if side < 0 or side > 1 or d < 0 or d >= levels.size() or column < 0 or column >= levels[d].size():
		_gap("levels side %d difficulty %d column %d" % [side, d, column])
		return
	var b := brain(side)
	set_level(b, levels[d][column])
	set_level2(b, levels2[d][column])
	set_tactic(b, 0)


## FUN_002313c0: the level by the stored game mode, at the full reset.  It returns at once in a battle of another kind
## (DAT_0041971c set: the attract), in mode 0xf and before the boot loaded the level tables; mode 0 / 0xc: level 0; Standard
## (1): both levels clamp(battle - 1, 0, 6); the modes 2, 0xb and 0x12 read tables the arcade never reaches (docs/06 9.1: not
## ported, counted, the levels kept); then the two setters on the stored levels.
func mode_levels(b: int) -> void:
	if vm.gs16(RoundFlow.G_SPECIAL) != 0:
		return
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode == MODE_SKIP or m.u32(LEVEL_TABLES) == 0:
		return
	match mode:
		0, 0xc:
			m.w32(b + B_LEVEL, 0)
		MODE_STANDARD:
			var v := clampi(vm.gs16(Bout.G_BATTLE) - 1, 0, LEVEL_MAX)
			m.w32(b + B_LEVEL, v)
			m.w32(b + B_LEVEL2, v)
		MODE_ARCADE_TABLES, 0xb, 0x12:
			_gap("levels mode %d" % mode)
	set_level(b, m.s32(b + B_LEVEL))
	set_level2(b, m.s32(b + B_LEVEL2))


## FUN_0022c8a0: `+0x15fc` = clamp(level + adjust, 0, 6); the adjust is max(-`+0x1a10`, -2) in the Standard mode below
## EXTREMELY HARD (DAT_004378f8), else 0.
func set_level(b: int, level: int) -> void:
	var adjust := 0
	if vm.gs16(HitReact.G_MODE_ID) == MODE_STANDARD and vm.gs32(OperatorSettings.G_DIFFICULTY) != DIFFICULTY_TOP:
		adjust = maxi(-m.s32(b + B_LEVEL_ADJUST), ADJUST_MIN)
	m.w32(b + B_LEVEL, clampi(GameRng.w32(level + adjust), 0, LEVEL_MAX))


## FUN_0022c918 (with FUN_002355f0): `+0x1604` = clamp(v, 0, 6), its copy `+0x884` (clamped to 0 .. 12).
func set_level2(b: int, v: int) -> void:
	var c := clampi(v, 0, LEVEL_MAX)
	m.w32(b + B_LEVEL2_COPY, clampi(c, 0, LEVEL2_COPY_MAX))
	m.w32(b + B_LEVEL2, c)


## sc3_ai_set_tactic: the event table (FUN_00235400: tactic 0 section 2, 1 .. 15 sub-table t - 1 of section 5, others keep it),
## the side's input reset FUN_00237b18, `+0x160c` = t.
func set_tactic(b: int, t: int) -> void:
	if t >= 0 and t < 0x10:
		var f := m.u32(b + B_FIGHTER)
		if t == 0:
			m.w32(b + B_EVENTS, chunk(m.u32(f + F_CMD), 2))
		else:
			m.w32(b + B_EVENTS, chunk(m.u32(b + B_TACTICS), t - 1))
	input_reset(m.s8(m.u32(b + B_FIGHTER) + F_SIDE))
	m.w32(b + B_TACTIC, t)


## FUN_00237b18: for a human's or the AI's side (type < 3) the VM's state cleared and status value 0x1d set to 0; type 0x2b
## keeps everything; the other types (the training dummies, docs/07 1.14) reset the side's dummy object.
func input_reset(side: int) -> void:
	var f := m.u32(FIGHTERS + 4 * side)
	var t := m.u32(f + F_TYPE)
	if t < AI_TYPES_MAX:
		vm_clear(brain(side))
		vm.set_value(f, V_AI_INPUT, 0, 4)
	elif t != DUMMY_KEEP:
		_dummy_reset(side, f)


## FUN_00237138 (the dummy's behaviour table by the control type; type 0x60 also clears the pad history's frame words) and
## FUN_00237008 (its fighter, its words and the table's own reset).  The tables of the types the arcade never writes are not
## ported (counted).
func _dummy_reset(side: int, f: int) -> void:
	var d := m.u32(side_object(side) + 0xc0)
	if d == 0:
		return
	var t := m.s32(f + F_TYPE)
	if t != DUMMY_STAND and t != DUMMY_GUARD:
		_gap("dummy table of type 0x%x" % t)
		return
	if t == DUMMY_GUARD:
		m.w32(d, 0)
		m.w32(d + 4, 0)
	m.w32(d + AiDummy.D_TABLE, DUMMY_TABLE_STAND if t == DUMMY_STAND else DUMMY_TABLE_GUARD)
	_dummy_fighter(d, f)
	for o in [0x28, 0x30, 0x34]:
		m.w32(d + o, 0)
	m.w32(d + (AiDummy.D_DRAW if t == DUMMY_STAND else AiDummy.D_STUN), m.u8(f + AiDummy.F_FLAG_E))
	for o in [0x54, 0x44, 0x40, 0x4c]:                 # FUN_0023acb0 / FUN_0023aca8 between them
		m.w32(d + o, 0)
