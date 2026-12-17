class_name Legend
extends RefCounted
## The Legend mode's numbers (docs/04 2.2.2 "The Legend record" and "The stats in a bout", docs/09 4; A10 addresses, B03
## functions in brackets), ported from the code: the level of an EXP total, the skills the four stats give and what the round
## set-up FUN_003007c0 [FUN_00300200] makes of them: each side's skill mask, the fields of both fighters' ability blocks
## (+0x26ec) and the battle rules of Regeneration and Poison (BattleRules).  Side 0 is the human (the run record), side 1 the
## computer (its opponent's record); a side's stats are the record's bytes +6 .. +9, STR, DEX, VIT, LUC (FUN_002ff790
## [FUN_002ff1d0], unsigned).
## The bout set-up's mode-0x1b branch (FUN_001a0828 [FUN_001a0868]: one round to win, the 50-second clock, the maximum life
## `max_life` instead of the LIFE BAR option) runs in Bout.legend, the round set-up at every round through RoundFlow.on_round.
## The mode's run is LegendRun and LegendTable's, its screens game/legend_flow.gd's; the bout's bonus texts LegendKarma's.

const STR := 0
const DEX := 1
const VIT := 2
const LUC := 3
const STAT_MAX := 200
## 0x482ee0 [0x4828e0]: the skill values, row r for the stat 10 r, column c a skill's (FUN_002ff468 picks the row); 0xff none.
const SKILL_TABLE := [
	[0, 0, 255, 0, 255, 0, 255, 255, 255, 255, 255, 255],
	[8, 5, 255, 5, 255, 4, 255, 255, 255, 255, 10, 10],
	[16, 10, 255, 10, 255, 8, 10, 255, 255, 10, 12, 13],
	[24, 15, 255, 15, 20, 12, 13, 255, 255, 12, 13, 16],
	[32, 20, 255, 20, 23, 16, 16, 255, 255, 14, 14, 18],
	[40, 25, 20, 25, 25, 20, 20, 255, 255, 15, 15, 20],
	[44, 30, 23, 27, 26, 23, 24, 10, 255, 16, 17, 23],
	[48, 35, 25, 29, 27, 26, 28, 12, 10, 17, 19, 26],
	[52, 40, 27, 31, 28, 29, 32, 14, 12, 18, 21, 29],
	[56, 45, 29, 33, 29, 32, 36, 16, 14, 19, 22, 32],
	[60, 50, 30, 35, 30, 35, 40, 18, 15, 20, 23, 35],
	[64, 60, 32, 35, 31, 36, 41, 19, 16, 21, 24, 36],
	[68, 70, 34, 36, 32, 37, 42, 20, 17, 22, 25, 37],
	[72, 80, 36, 36, 33, 38, 43, 21, 18, 23, 26, 38],
	[76, 90, 38, 37, 34, 39, 44, 23, 20, 24, 27, 39],
	[80, 100, 40, 37, 35, 40, 45, 25, 22, 25, 28, 40],
	[84, 110, 42, 38, 36, 42, 46, 28, 24, 26, 29, 41],
	[88, 120, 44, 38, 37, 44, 47, 31, 26, 27, 30, 42],
	[92, 130, 46, 39, 38, 46, 48, 34, 29, 28, 31, 43],
	[96, 140, 48, 39, 39, 48, 49, 37, 32, 29, 32, 44],
	[100, 150, 50, 40, 40, 50, 50, 40, 35, 30, 33, 45],
]
const NONE := 0xff
const SKILL_TABLE_AT := 0x482ee0
# FUN_002ff558 [FUN_002fef98]: the skills each of its groups 0 .. 4 sets in the mask (FUN_00300770 runs all five)
const GROUP_DEX := [3, 10, 8]             # 0x4d98e8 (group 1): Guard Damage, Auto-Throw Escape, Impact Recovery
const GROUP_LUC := [9, 2, 15]             # 0x4d98f0 (group 3): Auto-Break, Counter Prevention, Regeneration
const GROUP_ALL := [19, 11, 4, 1]         # 0x4d98f8 (every group): Poison, Ring Out Prevention, Life Drain, Auto-Counter
const GROUPS := 5
const AUTO_COUNTER := 1
const COUNTER_PREVENTION := 2
const GUARD_DAMAGE := 3
const LIFE_DRAIN := 4
const IMPACT_RECOVERY := 8
const AUTO_BREAK := 9
const AUTO_THROW_ESCAPE := 10
const RING_OUT_PREVENTION := 0xb
const REGENERATION := 0xf
const POISON := 0x13
const ATTACK := 0x14                      # value 100 + the table's: the mask's bit above 100
const LIFE := 0x15
const SKILLS := 0x16                      # FUN_003007c0 walks the mask's bits 0 .. 0x15
## FUN_003004a0 [FUN_002ffee0]: the ability-block field each skill writes (FUN_001ffc18); Regeneration and Poison add battle
## rules instead, Life is the bout set-up's maximum life, the other named skills (5, 6, 7, 0xc .. 0xe, 0x10 .. 0x12) write nothing.
const FIELDS := {AUTO_COUNTER: 6, COUNTER_PREVENTION: 7, GUARD_DAMAGE: 3, LIFE_DRAIN: 2, IMPACT_RECOVERY: 0xb, AUTO_BREAK: 0xc,
		AUTO_THROW_ESCAPE: 0xd, RING_OUT_PREVENTION: 0xe, ATTACK: 0}
const G_MASKS := 0x54101c                 # DAT_0054101c / 0x541024: the human's / the computer's skill mask (u32)
const MASK_STEP := 8
const ABILITY := 0x26ec                   # fighter: its ability block (a pointer to +0x26f0)
const BLOCK_FIELDS := 0x0c                # block: field n at +0x0c + 4 n (n 0 .. 0x10), the flag word at +0
const BLOCK_SIZE := 0x50
const BLOCK_ONES := [0x0c, 0x10, 0x1c, 0x20]   # FUN_001ffb08's 1.0 fields (attack / defence ratio, weapon scale, impulse)
const THOUSANDTH := 0.0009999999310821295      # FUN_001ff530's 0x3a83126e
const SIXTIETH := 0.01666666567325592          # 0x3c888888
const FLAG_EPSILON := 9.99999997475e-07        # FUN_001ffc18's 0x358637bd
const FLAG_FIELDS := {0x11: 0x100000, 0x12: 0x80000}
const LEVEL_MAX := 999
const POINTS_PER_LEVEL := 1.25
const MODE := 0x1b                        # DAT_00419d1e: the Legend mode's game mode
const ROUNDS := 1                         # FUN_001a0828's mode 0x1b: rounds to win (+0x39cc) and the clock (DAT_0041a6b4, s)
const CLOCK := 50


## FUN_002fedd0 [FUN_002fe810]: the EXP level `n` needs, trunc(1000 (5 n^2 / 66 - n (n - 50) / 30)) in single precision;
## 0 below 2.  The difference and the x 1000 (sub.s / mul.s) round toward zero as the EE's FPU does (StageAnim.fpu_add / chop), the
## quotients to the nearest (write_field): E(33) = 101199, not the 101200 of round-to-nearest.
static func level_exp(n: int) -> int:
	if n < 2:
		return 0
	var x := float(n)
	var a := EeMem.f(StageAnim.chop(x * x * 5.0) / 66.0)
	var b := EeMem.f(StageAnim.chop(x * StageAnim.fpu_add(x, -50.0)) / 30.0)
	return int(StageAnim.chop(StageAnim.fpu_add(a, -b) * 1000.0))


## FUN_002fed80 [FUN_002fe7c0]: the level of an EXP total, the largest n below 999 with level_exp(n) <= exp (1 below level
## 2), and 999 from E(998) on (the game's loop stops at 998).
static func level(exp: int) -> int:
	for n in range(2, LEVEL_MAX):
		if exp < level_exp(n):
			return n - 1
	return LEVEL_MAX


## FUN_00300c58 [FUN_00300698]: the stat points a level-up from `old_level` to the level of `exp` grants (a byte).
static func level_points(exp: int, old_level: int) -> int:
	return int(EeMem.f(float(level(exp) - old_level) * POINTS_PER_LEVEL)) & 0xff


## FUN_002feff0 [FUN_002fea30]: skill `skill`'s value at the stats `stats` (STR, DEX, VIT, LUC); 0 for an unnamed skill or when
## a two-stat skill's minimums fail.  Attack and Life add 100.
static func skill_value(skill: int, stats: PackedByteArray) -> int:
	var s := stats[STR]
	var d := stats[DEX]
	var v := stats[VIT]
	var l := stats[LUC]
	match skill:
		AUTO_COUNTER:
			return _at((s + d) / 2, 0xb) if s > 1 and d > 0x13 else 0
		COUNTER_PREVENTION:
			return _at(l, 6)
		GUARD_DAMAGE:
			return _at(d, 2)
		LIFE_DRAIN:
			return _at((v + d) / 2, 10) if v > 0xb and d > 0x13 else 0
		IMPACT_RECOVERY:
			return _at(d, 4)
		AUTO_BREAK:
			return _at(l, 5)
		AUTO_THROW_ESCAPE:
			return _at(d, 3)
		RING_OUT_PREVENTION:
			return _at((v + l) / 2, 9) if v > 9 and l > 0x1d else 0
		REGENERATION:
			return _at(l, 7)
		POISON:
			return _at((s + l) / 2, 8) if s > 0x13 and l > 0x13 else 0
		ATTACK:
			return _at(s, 0) + 100
		LIFE:
			return _at(v, 1) + 100
	return 0


## FUN_002ff468 [FUN_002feea8]: the table row of a stat (clamped to 1 .. 200).
static func _row(stat: int) -> Array:
	return SKILL_TABLE[clampi(stat, 1, STAT_MAX) / 10]


## FUN_002fef58 [FUN_002fe998] on column `col`: 0 outside 1 .. 200 or where the row has none, the row's byte at 1 and 200,
## else the byte plus trunc((next row's - this row's) / 10 x (stat mod 10)).
static func _at(stat: int, col: int) -> int:
	var a: int = _row(stat)[col]
	var b: int = _row(stat + 10)[col]
	if stat < 1 or stat > STAT_MAX or a == NONE:
		return 0
	if stat == 1 or stat == STAT_MAX:
		return a
	return int(EeMem.f(EeMem.f(float(b - a) / 10.0) * float(stat % 10))) + a


## FUN_002ff558 [FUN_002fef98]: group `group` of a side's skill mask: bit k set while skill k's value is above 0 (Attack and
## Life: above 100), else cleared.
static func mask_group(mask: int, stats: PackedByteArray, group: int) -> int:
	var list: Array = []
	match group:
		0:
			mask = _bit(mask, ATTACK, skill_value(ATTACK, stats) > 100)
		1:
			list = GROUP_DEX
		2:
			mask = _bit(mask, LIFE, skill_value(LIFE, stats) > 100)
		3:
			list = GROUP_LUC
	for k in list + GROUP_ALL:
		mask = _bit(mask, k, skill_value(k, stats) > 0)
	return mask


static func _bit(mask: int, k: int, on: bool) -> int:
	return mask | (1 << k) if on else mask & ~(1 << k)


## FUN_00300770 [FUN_003001b0]: the side's mask through the five groups.
static func skill_mask(mask: int, stats: PackedByteArray) -> int:
	for g in GROUPS:
		mask = mask_group(mask, stats, g)
	return mask


## FUN_00300900 [FUN_00300340], the maximum life of fighter `f` in mode 0x1b (FUN_001a0828, instead of the LIFE BAR option):
## the Life skill's value / 100 x 240 at the stats `stats` (FUN_001ea9c0, AttractDirector.set_max_life), the round's start
## life +0x3a10 and the life +0x3a0c both min(max x scale, 240), the life bar +0x3a18 max(scale x 0, 0) = 0 (it fills in the
## intro).  The game picks the stats record by `f`+0x22c6 (the computer's); the port takes them.  Returns the maximum.
## Both products (mul.s, B03 0x300390 / 0x3003a8) round toward zero (StageAnim.chop): the default Legends' Life 108 gives the
## maximum 259.19998 and the start life 239.99998.
static func max_life(vm: MotionVM, f: int, stats: PackedByteArray) -> float:
	var m := vm.m
	var mx := StageAnim.chop(EeMem.f(float(skill_value(LIFE, stats)) / 100.0) * AttractDirector.FULL)
	AttractDirector.set_max_life(m, f, mx)
	var life := minf(StageAnim.chop(mx * m.f32(f + AttractDirector.DAMAGE_SCALE)), AttractDirector.FULL)
	m.wf(f + RoundFlow.LIFE_START, life)
	m.wf(f + RoundFlow.LIFE, life)
	m.wf(f + 0x3a18, maxf(EeMem.f(m.f32(f + AttractDirector.DAMAGE_SCALE) * 0.0), 0.0))
	return mx


## FUN_003007c0 [FUN_00300200], the round set-up of mode 0x1b (FUN_001b1128): both fighters' ability blocks back to their
## reset values, the computer's mask cleared and both masks rebuilt from `stats` ([human's, computer's]), the battle rules
## cleared, every skill of each mask applied (FUN_003004a0), the rules rebuilt.
static func round_setup(vm: MotionVM, human: int, computer: int, stats: Array) -> void:
	var m := vm.m
	reset_block(m, m.u32(human + ABILITY))
	reset_block(m, m.u32(computer + ABILITY))
	if not m.has(MotionVM.g(G_MASKS), 2 * MASK_STEP):
		m.alloc(MotionVM.g(G_MASKS), 2 * MASK_STEP)
	m.w32(MotionVM.g(G_MASKS + MASK_STEP), 0)
	for side in 2:
		var at := MotionVM.g(G_MASKS + MASK_STEP * side)
		m.w32(at, skill_mask(m.u32(at), stats[side]))
	BattleRules.clear(vm, human, computer)
	for side in 2:
		var mask := m.u32(MotionVM.g(G_MASKS + MASK_STEP * side))
		for k in SKILLS:
			if mask & (1 << k):
				apply_skill(vm, k, side, human if side == 0 else computer, stats[side])
	BattleRules.rebuild(vm, human, computer)


## FUN_003004a0 [FUN_002ffee0]: skill `k` of side `side` (fighter `f`) at value / 100: its field of the fighter's block, or
## Regeneration as rule 0x1e on its own side (slot 0 / 1) and Poison as rule 0x1d on the other side (slot 2 / 3), value / 10.
static func apply_skill(vm: MotionVM, k: int, side: int, f: int, stats: PackedByteArray) -> void:
	var v := EeMem.f(float(skill_value(k, stats)) / 100.0)
	if FIELDS.has(k):
		write_field(vm, v, FIELDS[k], vm.m.u32(f + ABILITY))
	elif k == REGENERATION:
		BattleRules.add(vm, EeMem.f(v / 10.0), 0 if side == 0 else 1, BattleRules.REGEN, 1 if side == 0 else 2)
	elif k == POISON:
		BattleRules.add(vm, EeMem.f(v / 10.0), 2 if side == 0 else 3, BattleRules.POISON, 2 if side == 0 else 1)


## FUN_001ffb08 [FUN_001ff620]: an ability block's reset (the flag word and every field 0 but the four ratios at 1.0).
static func reset_block(m: EeMem, block: int) -> void:
	for off in range(0, BLOCK_SIZE, 4):
		m.w32(block + off, 0)
	for off in BLOCK_ONES:
		m.wf(block + off, 1.0)


## FUN_001ffc18 [FUN_001ff730]: field `n` of the block at `block` := `value`: the flags 0x11 / 0x12 set while |value| >= 1e-6
## (else cleared); the others through the record decoder FUN_001ff530 [FUN_001ff048] as one record of the bit n with the
## value in thousandths (trunc(value x 1000) as an s16): field n = s16 x 0.001, field 1 its inverse (0 for 0), field 0xf
## s16 x (the tick multiplier x 1/60), field 0x10 minus the s16.  (The decoder's event bits go to a local the caller drops.)
## The products round toward zero, as the EE's FPU (StageAnim.chop), the quotients to the nearest: STR 20's Attack 1.16 is
## the s16 1159 and the field 1.159, STR 5's 1.04 the field 1.039, DEX 10's Auto-Throw Escape 0.05 the s16 50 and the field
## 0.049999993, LUC 200's Auto-Break 0.5 the field 0.49999994 (work/captures/legend_rules1.json, test_legend.gd).
static func write_field(vm: MotionVM, value: float, n: int, block: int) -> void:
	var m := vm.m
	if FLAG_FIELDS.has(n):
		var bit: int = FLAG_FIELDS[n]
		m.w32(block, m.u32(block) | bit if absf(value) >= FLAG_EPSILON else m.u32(block) & ~bit)
		return
	store_field(vm, n, EeMem.s16v(int(StageAnim.chop(value * 1000.0))), block)


## FUN_001ff530 [FUN_001ff048]'s store of a record's s16 `raw` as field `n` (0 .. 0x10) of the block at `block` (the weapon
## effects' records too, WeaponEffects.decode).
static func store_field(vm: MotionVM, n: int, raw: int, block: int) -> void:
	var m := vm.m
	var at := block + BLOCK_FIELDS + 4 * n
	match n:
		1:
			m.wf(at, 0.0 if raw == 0 else EeMem.f(1.0 / StageAnim.chop(float(raw) * THOUSANDTH)))
		0xf:
			m.wf(at, StageAnim.chop(float(raw) * StageAnim.chop(vm.tick() * SIXTIETH)))
		0x10:
			m.wf(at, float(-raw))
		_:
			if n >= 0 and n < 0x10:
				m.wf(at, StageAnim.chop(float(raw) * THOUSANDTH))
