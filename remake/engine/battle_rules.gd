class_name BattleRules
extends RefCounted
## The battle rules (docs/formats/stage-geometry.md 6 "Battle-rule pickups", docs/04 2.2.2 "The stats in a bout"; A10 addresses,
## B03 functions in brackets; the EeMem holds the data at the B03 addresses, MotionVM.g): up to ten slots of (s32 id < 99,
## s32 sides, f32 value), which FUN_00286b80 [FUN_002865c8] turns into per-side lookups: the word table [side x 99 + id] holds
## the bit of the slot that carries rule `id` on that side, and the slot mask word the occupied slots of side 0 (low half) and
## side 1 (high half), so a rule is on when `mask >> 16 side & bits[side x 99 + id]` (FUN_001d50c8 [FUN_001d50a0]); its value
## sits at [side x 0x400 + that bit].  DAT_0041a7f4 says some rule is set: the fighters' code reads the table only then (the
## port called it the training flag before 2026-11-22; training sets no rule).  Setters: FUN_00302158 [FUN_00301b98] (one slot;
## the Legend skills, Legend.round_setup, the arcade's only source) and the whole lists of table 0x4c8e68 (FUN_00304bb8, not
## ported: the console's event battles, mode 0x19 and arena records).
## The fighters' readers in the port: the motion query 0x77 / 0x78 (MotionQuery), MotionVM.rule_on, the ground pass,
## the world step, the stage push, the hit code and the camera's rules 71 / 79 (BoutCamera); the life rate below
## (FUN_001d5150 [FUN_001d5128]) is the life update's (HitReact.life_update).

const G_ON := 0x41a7f4                    # DAT_0041a7f4 (s16, another variable beside it): some rule is set (FUN_00302158 sets it, FUN_003021a8 clears it)
const SLOT_MASKS := 0x465fd0              # DAT_00465fd0: the occupied slots, side 0 in the low half, side 1 in the high
const RULE_BITS := 0x465fd4               # u32 [side x 99 + id]: the bit of the slot holding rule `id` on that side, 0 none
const VALUES := 0x4662ec                  # f32 [side x 0x400 + bit]: the slot's value, indexed by its bit
const SLOT_IDS := 0x4682f0                # s32 [10]: the slots' rule ids (FUN_00286ae8), their sides (FUN_00286b00: 1 the
const SLOT_SIDES := 0x468318              # fighter `first`, 2 the fighter `second`, 0x40 both; rebuild) and values
const SLOT_VALUES := 0x468340             # (FUN_00286b18)
const SIDE_IDS := 0x53ee38                # s32 [side x 10 + slot]: FUN_00286b80's per-side copy of the ids
const G_FRAMES := 0x399588                # DAT_00399588: the frame counter (Bout.COUNTERS)
const G_PHASE_TIME := 0x419d2c            # DAT_00419d2c: frames in the battle phase (rule 0x53)
const G_RATE := 0x39955f                  # DAT_0039955f (u8): rule 0x53's divisor / 10 [L: a frames-per-second byte]
const SLOTS := 10
const IDS := 99                           # rule ids per side
const VALUES_SIDE := 0x400
const REGION_START := SLOT_MASKS          # one EeMem region from the masks to the slots' values
const REGION_END := SLOT_VALUES + 4 * SLOTS
const SIDE_IDS_SIZE := 4 * 2 * SLOTS

# the rules the life rate reads (FUN_001d5150)
const POISON := 0x1d                      # minus its value a frame (the Legend skill Poison, on the opponent's side)
const REGEN := 0x1e                       # plus its value a frame (the Legend skill Regeneration)
const SLOPE_A := 0x2d                     # plus value x the slope descent +0x4198
const SLOPE_B := 0x2e
const DRAIN_FLAGGED := 0x3e               # minus its value while status flag 1 (+0x2371) is set
const TIMED := 0x53                       # minus phase time / (DAT_0039955f x 10) + 0.5, held above 0 under flag 0x1c / 0x14

# the other rules the fighters' code reads: console-only, no arcade code sets them (only the Legend skills' POISON / REGEN
# are ever set in this build, docs/formats/stage-geometry.md 6); ported where the code is local, else logged
const KNOCKBACK := 6                      # the knockback's pitch halved, its yaw jittered +-10 %, no K.O. speed cap
const HEAVY_PUSH := 0x11                  # a heavy hit's horizontal push x its value (FUN_001daca0)
const STUN_SCRIPT := 0x4b                 # the stun gauge's reset FUN_001d49c0 and a hit's command list in state 3 (not ported, logged)
const OWN_FACTOR := 0x3c                  # damage_factor's rules (FUN_001d5648): the side's own factor
const TAKEN_FACTOR := 0x44                # the opponent's factor on what this side takes
const LOST_LIFE_FACTOR := 0x3d            # the opponent's factor, by the share of life it has lost
const AIRBORNE_FACTOR := 0x1f             # 0.01 unless the bytes +0x2390 / +0x2374, else x the value [L: the bytes' meaning]
const LAST_FACTOR := 0x4c
const AIRBORNE_LOW := 0.01                # rule 0x1f's factor off the ground (as a single: GDScript parses long literals inexactly)
const HIT_STATE := 0x4e                   # a hit clears the opponent's flags 0x1b / 0x21; in mode 0xf state 0 counts as 3
const POOL_FULL := 0x59                   # sc3_apply_damage_pool deals 2400 (HitReact.HEAVY_DAMAGE_POOL)
const CONTACT_RULES := [0x32, 0x19, 9]    # FUN_001d58f0's rules in the contact pass (not ported, logged)
const FLASH_RULES := [0x15, TIMED]        # FUN_001d5550: every fourth frame FUN_00212320's effect 9 / 0xd (not ported, logged)
const PUFF_SETS_A := [2, 3, 4, 5, 6, 7, 10, 11, 14, 15, 19]   # 0x4c4a08: the bone sets of the puffs (rand % 11)
const PUFF_SETS_B := [2, 3, 4, 5, 6, 7, 10, 11]               # 0x4c4a20 (rand & 7)
const PUFF_COLOURS_B := [96, 32, 64]                          # 0x4c4a30 (rand % 3)
const PUFF_SCALE := 0.099999994           # FUN_002139e8's arguments: scale, time, kind, colour (the sprite system)
const PUFF_TIME := 7


## The data regions, mapped where the memory model has none (a loaded capture's block covers them as it is).
static func ensure(m: EeMem) -> void:
	if not m.has(MotionVM.g(REGION_START), REGION_END - REGION_START):
		m.alloc(MotionVM.g(REGION_START), REGION_END - REGION_START)
	if not m.has(MotionVM.g(SIDE_IDS), SIDE_IDS_SIZE):
		m.alloc(MotionVM.g(SIDE_IDS), SIDE_IDS_SIZE)


## FUN_003021a8 [FUN_00301be8]: no rule set, the slots emptied (FUN_00286b30 [FUN_00286578]) and the lookups rebuilt
## (`first` / `second` as for rebuild).
static func clear(vm: MotionVM, first := 0, second := 0) -> void:
	ensure(vm.m)
	vm.m.w16(MotionVM.g(G_ON), 0)
	for i in SLOTS:
		vm.m.w32(MotionVM.g(SLOT_IDS + 4 * i), 0)
		vm.m.w32(MotionVM.g(SLOT_SIDES + 4 * i), 0)
		vm.m.w32(MotionVM.g(SLOT_VALUES + 4 * i), 0)
	rebuild(vm, first, second)


## FUN_00302158 [FUN_00301b98]: rule `id` with `value` in slot `slot` for the sides `sides`; ignored past slot 9 or id 98.
static func add(vm: MotionVM, value: float, slot: int, id: int, sides: int) -> void:
	if slot >= SLOTS or id >= IDS:
		return
	ensure(vm.m)
	vm.m.wf(MotionVM.g(SLOT_VALUES + 4 * slot), value)
	vm.m.w16(MotionVM.g(G_ON), 1)
	vm.m.w32(MotionVM.g(SLOT_IDS + 4 * slot), id)
	vm.m.w32(MotionVM.g(SLOT_SIDES + 4 * slot), sides)


## FUN_00286b80 [FUN_002865c8]: the per-side lookups from the slots.  The slots' side bit 1 (or 0x40) names the side of the
## fighter `first`, bit 2 (or 0x40) the side of `second`: the game reads the player objects DAT_00419dd0 / 0x419dcc (in the
## Legend mode the human's and the computer's fighters), the port takes them as arguments; while either is 0 the sides are
## 0 / 1.  As in the game, the pass over the side that does not hold a slot writes the slot's bit into rule 0 of the holding
## side's row (that side's copy of the id is 0), so rule 0 reads as on for every side that holds some rule.
static func rebuild(vm: MotionVM, first := 0, second := 0) -> void:
	var m := vm.m
	ensure(m)
	var side_a := 0
	var side_b := 1
	if first != 0 and second != 0:
		side_a = m.s8(first + MotionVM.F_SLOT)
		side_b = m.s8(second + MotionVM.F_SLOT)
	for k in 2 * IDS:
		m.w32(MotionVM.g(RULE_BITS + 4 * k), 0)
	for k in 2 * SLOTS:
		m.w32(MotionVM.g(SIDE_IDS + 4 * k), 0)
	for i in SLOTS:
		var id := m.s32(MotionVM.g(SLOT_IDS + 4 * i))
		var sides := m.s32(MotionVM.g(SLOT_SIDES + 4 * i))
		if sides & 1:
			m.w32(MotionVM.g(SIDE_IDS + 4 * (side_a * SLOTS + i)), id)
		if sides & 2:
			m.w32(MotionVM.g(SIDE_IDS + 4 * (side_b * SLOTS + i)), id)
	var occupied := [0, 0]
	for s in 2:
		for i in SLOTS:
			var id := m.s32(MotionVM.g(SIDE_IDS + 4 * (s * SLOTS + i)))
			if id != 0:
				occupied[s] |= 1 << i
			var sides := m.s32(MotionVM.g(SLOT_SIDES + 4 * i))
			var value := m.f32(MotionVM.g(SLOT_VALUES + 4 * i))
			if sides & 0x41:
				m.w32(MotionVM.g(RULE_BITS + 4 * (side_a * IDS + id)), 1 << i)
				m.wf(MotionVM.g(VALUES + 4 * (side_a * VALUES_SIDE + (1 << i))), value)
			if sides & 0x42:
				m.w32(MotionVM.g(RULE_BITS + 4 * (side_b * IDS + id)), 1 << i)
				m.wf(MotionVM.g(VALUES + 4 * (side_b * VALUES_SIDE + (1 << i))), value)
	m.w32(MotionVM.g(SLOT_MASKS), occupied[0] | occupied[1] << 16)


## FUN_001d50c8 [FUN_001d50a0] and the other readers: rule `id` is on for `side` (whatever DAT_0041a7f4 says).
static func on(vm: MotionVM, side: int, id: int) -> bool:
	return on_mem(vm.m, side, id)


## The same on the memory alone (BoutCamera); 0 where the memory has no table.
static func on_mem(m: EeMem, side: int, id: int) -> bool:
	return (_word(m, SLOT_MASKS) >> ((side & 1) << 4)) & _word(m, RULE_BITS + 4 * (side * IDS + id)) != 0


static func _word(m: EeMem, a10: int) -> int:
	return m.s32(MotionVM.g(a10)) if m.has(MotionVM.g(a10), 4) else 0


## The value of rule `id` on `side` (the slot its bit names; 0 for a rule that is off).
static func value(vm: MotionVM, side: int, id: int) -> float:
	return vm.gf(VALUES + 4 * (side * VALUES_SIDE + vm.gs32(RULE_BITS + 4 * (side * IDS + id))))


## Whether any rule of `ids` is on for `side`.
static func any_of(vm: MotionVM, side: int, ids: Array) -> bool:
	for id in ids:
		if on(vm, side, id):
			return true
	return false


## Some rule is set (DAT_0041a7f4).
static func any(vm: MotionVM) -> bool:
	return vm.gs16(G_ON) != 0


## FUN_001d5670 [FUN_001d5648]: the factor of the damage fighter `f` takes while some rule is set (the hits' ratio +0x3a70 and the
## throws' damage): its side's rule 0x3c sets it, the opponent's 0x44 multiplies it and its 0x3d by 1 + (value - 1) x the share of
## life the opponent has lost (life / 240); its own 0x1f gives 0.01 unless the byte +0x2390 or +0x2374 is set (then x the value),
## 0x4c multiplies it and 0x4b in hit state 3 (+0x25b8) zeroes it.  None of these is a Legend skill's rule, the arcade's only
## ones, so in the arcade it is 1 [C code].
static func damage_factor(vm: MotionVM, f: int) -> float:
	var m := vm.m
	var side := m.s8(f + MotionVM.F_SLOT)
	var o := m.u32(f + 0x22cc)
	var other := m.s8(o + MotionVM.F_SLOT)
	var k := 1.0
	if on(vm, side, OWN_FACTOR):
		k = value(vm, side, OWN_FACTOR)
	if on(vm, other, TAKEN_FACTOR):
		k = StageAnim.chop(k * value(vm, other, TAKEN_FACTOR))
	if on(vm, other, LOST_LIFE_FACTOR):
		var lost := StageAnim.chop(1.0 - EeMem.f(m.f32(o + RoundFlow.LIFE) / 240.0))
		k = StageAnim.chop(k * StageAnim.chop(StageAnim.chop(StageAnim.chop(value(vm, other, LOST_LIFE_FACTOR) - 1.0) * lost) + 1.0))
	if on(vm, side, AIRBORNE_FACTOR):
		if m.u8(f + 0x2390) == 0 and m.u8(f + 0x2374) == 0:
			k = EeMem.f(AIRBORNE_LOW)
		else:
			k = StageAnim.chop(k * value(vm, side, AIRBORNE_FACTOR))
	if on(vm, side, LAST_FACTOR):
		k = StageAnim.chop(k * value(vm, side, LAST_FACTOR))
	if on(vm, side, STUN_SCRIPT) and m.s16(f + 0x25b8) == 3:
		k = 0.0
	return k


## FUN_001d5150 [FUN_001d5128]: the life change a frame of fighter `f` from its side's rules (in life units: the life update
## multiplies it by +0x3a04).  Poison every third frame and Regeneration every seventh start a puff of the sprite system,
## FUN_002139e8 (`puff`: (fighter, scale, bone set, time, kind, colour) -> void; the draws of libc rand happen without it).
## The sums and products round toward zero as the EE's FPU does (add.s / sub.s: StageAnim.fpu_add; mul.s: StageAnim.chop), the
## quotient to the nearest.
static func life_rate(vm: MotionVM, f: int, puff := Callable()) -> float:
	var m := vm.m
	var rate := 0.0
	var frame := vm.gs32(G_FRAMES)
	var side := m.s8(f + MotionVM.F_SLOT)
	if on(vm, side, POISON):
		rate = StageAnim.fpu_add(0.0, -value(vm, side, POISON))
		if frame % 3 == 0:
			_puff(puff, f, PUFF_SETS_A[vm.rng.rand() % PUFF_SETS_A.size()], 10, 0x90)
	if on(vm, side, REGEN):
		rate = StageAnim.fpu_add(rate, value(vm, side, REGEN))
		if frame % 7 == 0:
			var set: int = PUFF_SETS_B[vm.rng.rand() & 7]
			_puff(puff, f, set, 3, PUFF_COLOURS_B[vm.rng.rand() % PUFF_COLOURS_B.size()])
	if on(vm, side, DRAIN_FLAGGED) and m.u8(f + 0x2371) != 0:
		rate = StageAnim.fpu_add(rate, -value(vm, side, DRAIN_FLAGGED))
		if frame % 3 == 0:
			_puff(puff, f, PUFF_SETS_A[vm.rng.rand() % PUFF_SETS_A.size()], 10, 0x40)
	for id in [SLOPE_A, SLOPE_B]:
		if on(vm, side, id):
			rate = StageAnim.fpu_add(rate, StageAnim.chop(value(vm, side, id) * m.f32(f + 0x4198)))
	if on(vm, side, TIMED):
		var div := float((vm.gs8(G_RATE) & 0xff) * 10)
		rate = StageAnim.fpu_add(rate, -StageAnim.fpu_add(EeMem.f(float(vm.gs32(G_PHASE_TIME)) / div), 0.5))
		if m.u8(f + 0x238c) != 0 or m.u8(f + 0x2384) != 0:
			var left := StageAnim.fpu_add(StageAnim.chop(m.f32(f + 0x3a0c) * m.f32(f + 0x3a00)), rate)
			if left <= 0.0:
				rate = StageAnim.fpu_add(StageAnim.fpu_add(rate, absf(left)), 1e-08)
	return rate


static func _puff(puff: Callable, f: int, set: int, kind: int, colour: int) -> void:
	if puff.is_valid():
		puff.call(f, PUFF_SCALE, set, PUFF_TIME, kind, colour)
