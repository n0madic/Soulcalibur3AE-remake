class_name HitReact
extends RefCounted
## The hit reaction: a port of the reaction part of sc3_fighter_task_2nd_hitreact (0x1dacc0, up to 0x1dc700; docs/09-hit-
## resolution-and-stun.md 5 / 6, docs/06-combat-logic.md 8.0.9; A10 addresses, identical in B03).  After the world step's
## contact pass (HitResolve) the defender `f` applies its hit type +0x3ac8: the damage pool (+0x3a20 / +0x3a24 / +0x3a28) and
## its ratio +0x3a70 (the class tables, the combo decay, the abilities), the KO test (+0x3a20 += 4 so the last hit kills), the
## reaction motions from the reaction table (+0x3c18, 0x34 bytes an entry: 6 slots x 4 hit sides) on channels 0 / 1, the
## state value 9, the stun clock (+0x3a48 / +0x3a4c), the knockback group of the attack record (+8 + 6 g: speed, yaw, pitch)
## as an impulse (FUN_001e4830) and the knockback state (FUN_001e6f20); the hits, guards and impacts count in the statistics
## (BattleStats); the hit sparks FUN_001dc898 run through `on_sparks` (HitSparks).  Not ported: the battle rules' paths
## (logged) and the rest of the 2ND task (the flag history, the springs, the life display).

const G_BAR_KIND := 0x523d38            # DAT_00523d38[side] (B03 0x523738): the life bar's chip kind for the HUD (BoutHud)
const HUD_BITS := 0x3a1c                # fighter: the life bar's event bits (hits 1 .. 3, heal 6, the ring out 0; low_bit)

var vm: MotionVM
var m: EeMem
var on_sparks := Callable()             # (fighter, group pointer): FUN_001dc898's spark effects per contact code (HitSparks)
var on_puff := Callable()               # (fighter, scale, bone set, time, kind, colour): the battle rules' puffs (FUN_002139e8)
var face: FaceCtl = null                # the face controller of the tail (FUN_001d3338 / FUN_001d3c90), when the fighter has one
var hands: HandPose = null              # the fingers' clocks of the tail (FUN_001e7ff8), when the fighter has them
var mech: WeaponMech = null             # the weapon mechanisms' switch of the tail (FUN_001e69d8), when the weapon has them

const CLOCK_DAMAGE := 0x80000            # the attacker's ability bit: the damage rises as the clock runs down (clock_factor)
const G_MODE_ID := 0x419d1e
const G_ACTIVE := 0x523a20              # DAT_00523a20[side]: the 2ND task works
const G_KB := 0x41a664                  # DAT_0041a664: the knockback / juggle rows
const RECORD := 0x3b50
const TABLE := 0x3c18                   # the reaction table (KH11 common chunk 3)
const ENTRY := 0x34
## The ratio tables (0x4c4a70 ..; the EE image, identical in B03): the game's compiler cut its decimals, so 1.2
## is 0x3f999999, one unit under the nearest (`_mul` takes them as single floats).
const CLASS_RATIO: Array[float] = [0.0, 1.0, 1.0, 1.0, 1.0, 1.14999998, 1.19999993, 1.19999993, 1.39999998]
const SIDE_RATIO: Array[float] = [1.0, 1.04999995, 1.04999995, 1.0999999]
const COMBO_SIDE_RATIO: Array[float] = [1.0, 1.02999997, 1.02999997, 1.04999995]
const STANCE_RATIO: Array[float] = [1.0, 1.0, 1.02999997, 1.02999997, 1.02999997, 1.02999997, 1.23999989, 1.23999989, 1.19999993]
const AIR_RATIO: Array[float] = [1.0, 1.0, 1.04999995, 1.04999995, 1.04999995, 1.04999995, 1.25999999, 1.25999999, 1.19999993]
const DECAY: Array[float] = [1.0, 1.0, 0.699999988, 0.48999998, 0.339999974, 0.239999995, 0.239999995, 0.239999995, 0.239999995, 0.239999995, 0.239999995, 0.239999995]   # DAT_004c4b08 (A10)
## DAT_0042a300: the hit-height direction (x, y) by height & 0xf (FUN_001e8388).
const HEIGHT_NONE := Vector2(0, 9.99999997e-07)     # the table's entries without a direction: a hair up, so `_direction` keeps an axis
const HEIGHT_DIR := [HEIGHT_NONE, Vector2(-1, 0), Vector2(1, 0), HEIGHT_NONE, Vector2(0, -1), Vector2(-1, -1),
		Vector2(1, -1), HEIGHT_NONE, Vector2(0, 1), Vector2(-1, 1), Vector2(1, 1), HEIGHT_NONE, HEIGHT_NONE, HEIGHT_NONE,
		HEIGHT_NONE, HEIGHT_NONE]
const SPIN := 0x3afc                      # fighter: a hit's spin (speed, then its axis, `_direction`; MotionVM._spin runs it)
const BODY_SLOTS := [9, 13, 17, 21]    # 0x4c4b68: FUN_001de628's slots (copied to +0x1e70 + 0x30 k)
const NONE := -1
const HEAVY_DAMAGE_POOL := 2400.0        # sc3_apply_damage_pool's amount under battle rule 0x59 (BattleRules.POOL_FULL)
const MOTION_DOWN := 0x2000             # the ch1 "down" motion of a KO / a scripted fall


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m


## sc3_fighter_task_2nd_hitreact for fighter `f`: the hit reaction, then the task's tail.
func task_2nd(f: int) -> void:
	if react(f):
		tail(f)


## The 2ND task's hit-reaction part for fighter `f` (0x1dacc0 .. 0x1dc700); false when the task stops before its tail.
func react(f: int) -> bool:
	var o := m.u32(f + MotionVM.F_OPP)
	var side := m.s8(f + MotionVM.F_SLOT)
	if m.s32(f + 0x2340) == 0 or vm.gs32(0x419e38) != 0:
		return false
	if not HitResolve.new(vm).ready(f) or vm.gs32(G_ACTIVE + 4 * side) == 0:
		return false
	if vm.gs16(RoundFlow.G_WORLD) == 0 or m.u8(f + 0x22c4) != 0:
		return true
	var ab_o := m.u32(o + 0x26ec)                      # the attacker's ability block (puStack_98)
	var ab := m.u32(f + 0x26ec)                        # the defender's (iStack_9c)
	if m.u8(f + 0x23a3) != 0:                          # ring out
		_round_result(f, 8 if m.s16(f + 0x2320) == 0x27 else 3)
	var t := m.s32(f + 0x3ac8)
	if m.u8(f + 0x2397) != 0 and m.u16(f + 0x2596) >= 2:
		t = 0xe
		m.w32(f + 0x3ac8, t)
	if t == 0 and m.u8(f + 0x2399) == 0 and m.u8(f + 0x23a2) != 0 \
			and (m.u8(f + 0x2384) != 0 or m.u8(f + 0x2382) != 0 or m.u8(f + 0x2374) != 0):
		var fr := m.f32(f + 0x418) if m.u8(f + 0x237e) != 0 else m.f32(f + 0x10)
		var at := m.f32(f + 0x437c)
		if at > 0.0 and at <= fr:                       # ground bounce (command 42's frame)
			t = 0xd
			m.w32(f + 0x3ac8, t)
	m.w32(f + 0x3acc, t)
	if t == 0xb and m.s32(o + 0x3ac8) != 0:            # a just impact against a hit: sparks only
		_sparks(f, m.u32(f + 0x3b5c) + 8)
		m.w32(f + 0x3acc, 0)
	if m.s32(f + 0x3ac8) != 0 and m.s32(o + 0x3ac8) == 8:
		m.w32(f + 0x3acc, 0)                           # the opponent clashed: no type of our own
		for i in maxi(m.s32(f + HitResolve.COUNT), 0):
			m.w8(f + HitResolve.CODES + i, 0)
	t = m.s32(f + 0x3acc)
	if t != 0:
		_apply(f, o, ab, ab_o, t)
	m.w32(f + 0x26d0, m.s32(f + 0x26d0) + 1 if m.u8(f + 0x237e) != 0 else -1)
	return true


## The 2ND task's tail (0x1dc700 ..): the status flags copied to +0x23c6 (0x56 bytes), the body classes (FUN_001d95f0), the
## stance lean (FUN_001d9160); unpaused the life (sc3_life_update) and +0xc30 = value 0x2b, +0xc32 = 0; the task counter
## +0x4388; with `hands` the fingers' clocks (HandPose: FUN_001e7ff8; FUN_001c8b20 poses them in the viewer), with `face` the
## face controller (FaceCtl: FUN_001d3338, after the springs FUN_001d3c90), with `mech` the weapon mechanisms' switch (WeaponMech:
## FUN_001e69d8), the chained weapons' spring modes (spring_modes: FUN_001e6838), the frame count of the statistics (BattleStats).
## Not ported here: the springs (SwingSystem in the viewer); then FUN_001e9258 (weapon_scales).
func tail(f: int) -> void:
	m.copy(f + 0x23c6, f + 0x2370, 0x56)
	body_classes(f)
	lean_step(f)
	if m.u8(f + 0x22c4) == 0:
		if hands:
			hands.update(f)
		spring_modes(f)
		if mech:
			mech.switch(f)
		m.w16(f + 0xc32, 0)
		m.w16(f + 0xc30, m.u16(f + 0x25ca))
		life_update(f)
		BattleStats.class_frame(vm, f)
	if face:
		face.update(f)
	m.w32(f + 0x4388, m.s32(f + 0x4388) + 1)
	if face and m.u8(f + 0x22c4) == 0:               # after the springs (the face pose reads the layers first)
		face.timers(f)
	weapon_scales(f)


## FUN_001e6838: the chained weapons' spring mode (spring context +0x1c = fighter +0xbdc) and weight (+0x24 = +0xbe4, kept in
## +0x2604) that the kind-1 weapon springs read (SwingSystem chain springs, FUN_001cfe40); not in scene 0xb or without a weapon
## object (+0x22d4, FUN_001e6c10).  Ivy / Aurelia (0xb / 0x4b): value 4 = 1 -> mode 1 (gravity) at weight 1, = 8 -> mode 2 at
## weight 1, else mode 1 with the weight easing to 0 by 0.05 a frame; the weapon object's +0x6a = 0x10 while value 4 = 2.
## Maxi / Li Long (4 / 0x51): mode 1, the weight 1 with value 4 = 3 or flags 0xe / 3, else easing to 0 by 0.5 (flag 0x1b) or
## 0.05.  The others: mode 0.
const SPRING_MODE := 0xbdc
const SPRING_WEIGHT := 0xbe4
const SPRING_EASED := 0x2604


func spring_modes(f: int) -> void:
	var wo := m.u32(f + 0x22d4)
	if vm.gs32(0x41ad08) == 0xb or wo == 0:
		return
	var id := m.s16(f + WeaponTable.F_LAYER_ID)
	var v := m.u16(f + MotionVM.F_VALUES + 8)
	var w := m.f32(f + SPRING_EASED)
	if id == 0xb or id == 0x4b:
		if v == 1 or v == 8:
			m.w32(f + SPRING_MODE, 1 if v == 1 else 2)
			w = 1.0
		else:
			m.w32(f + SPRING_MODE, 1)
			w = EeMem.f(w + (0.0 - w) * 0.049999997)
		m.wf(f + SPRING_EASED, w)
		m.wf(f + SPRING_WEIGHT, w)
		if m.has(wo + 0x6a, 2):
			m.w16(wo + 0x6a, 0x10 if v == 2 else 0)
	elif id == 4 or id == 0x51:
		if v == 3 or m.u8(f + MotionVM.F_FLAGS + 0xe) != 0 or m.u8(f + MotionVM.F_FLAGS + 3) != 0:
			w = 1.0
		else:
			w = EeMem.f(w + (0.0 - w) * (0.5 if m.u8(f + MotionVM.F_FLAGS + 0x1b) != 0 else 0.049999997))
		m.wf(f + SPRING_EASED, w)
		m.wf(f + SPRING_WEIGHT, w)
		m.w32(f + SPRING_MODE, 1)
	else:
		m.w32(f + SPRING_MODE, 0)


## FUN_001e9258 (after the springs): the scale vectors of the weapon slots buki_1..buki_9 (fighter +0x1660 + 0x10 i, the pose
## evaluator FUN_001c73a8 multiplies the slots' axes by them x +0x3c4): for buki_1 / buki_2 the value +0x52f0 + 0x10 i steps by
## +0x5310 toward +0x5330 (FUN_001e91f8: the step ends at the target and becomes 0; command 3002 sets them), the others 1; x the
## ability block's +0x1c.  Miser (resource 0x41) instead clears the weapon slot +0x4310 of the current array in mode 2.
func weapon_scales(f: int) -> void:
	if m.s16(f + 0x2322) == 0x41:
		if vm.gs16(0x419d02) == 2:
			var a := f + m.s32(f + 0xb90) * 0x4000 + (m.s32(f + 0x4310) - 0x17) * 0x40 + 0x5ad0
			for i in 16:
				m.w32(a + 4 * i, 0)
		return
	var ab := m.u32(f + 0x26ec)
	var k := m.f32(ab + 0x1c) if ab != 0 and m.has(ab + 0x1c, 4) else 1.0
	for i in 9:
		var out := f + FighterMotion.F_WEAPON_SCALES + 0x10 * i
		for c in 4:
			var v := 1.0
			if i < 2:
				var cur := f + 0x52f0 + 0x10 * i + 4 * c
				if c < 3:
					var step := m.f32(cur + 0x20)
					if step != 0.0:
						var x := EeMem.f(m.f32(cur) + step)
						m.wf(cur, x)
						var target := m.f32(cur + 0x40)
						if (step >= 0.0 and target <= x) or (step < 0.0 and x <= target):
							m.wf(cur, target)
							m.wf(cur + 0x20, 0.0)
				v = m.f32(cur)
			m.wf(out + 4 * c, EeMem.f(v * k))


## FUN_001d95f0: from slot 2 of the current matrix array: flag 7 = its y axis points down; +0x43b0 = -pitch of its z axis,
## +0x43ac = the pitch of its x axis (atan2(y, |xz|), the |xz| negated with flag 0x17), the previous ones in +0x43b8 / +0x43b4,
## the signs of the changes in +0x43c0 / +0x43bc; the quarter-turn classes +0x43aa = ((int((+0x43b0 + h) x 4096) >> 10) & 3) + 4
## and +0x43a8 = (int((+0x43ac + h) x 4096) >> 10) & 3, h = 3/16 rising, 1/16 falling (queries 0x19 / 0x1a).
func body_classes(f: int) -> void:
	if m.u8(f + 0x22c4) != 0:
		return
	var s2 := f + m.s32(f + 0xb90) * 0x4000 + 0x5550
	vm.set_flag(f, 7, int(m.f32(s2 + 0x14) < 0.0), 4)
	m.wf(f + 0x43b8, m.f32(f + 0x43b0))
	var b := -_pitch(f, s2 + 0x20)
	m.wf(f + 0x43b0, b)
	var h := 0.1875 if b - m.f32(f + 0x43b8) >= 0.0 else 0.0625
	m.wf(f + 0x43c0, 1.0 if h > 0.099999994 else -1.0)
	m.wf(f + 0x43b4, m.f32(f + 0x43ac))
	m.w16(f + 0x43aa, ((int(EeMem.f(m.f32(f + 0x43b0) + h) * 4096.0) >> 10) & 3) + 4)
	var a := _pitch(f, s2)
	m.wf(f + 0x43ac, a)
	h = 0.1875 if a - m.f32(f + 0x43b4) >= 0.0 else 0.0625
	m.wf(f + 0x43bc, 1.0 if h > 0.099999994 else -1.0)
	m.w16(f + 0x43a8, (int(EeMem.f(m.f32(f + 0x43ac) + h) * 4096.0) >> 10) & 3)


## atan2(row.y, |row.xz|) in turns (FUN_001030f8, FUN_00100c28); |xz| negated with flag 0x17.
func _pitch(f: int, row: int) -> float:
	var x := m.f32(row)
	var z := m.f32(row + 8)
	var l := EeMem.f(sqrt(StageAnim.fpu_add(StageAnim.chop(z * z), StageAnim.chop(x * x))))
	if m.u8(f + 0x2377) != 0:
		l = -l
	return VuTrig.atan_t(m.f32(row + 4), l)


## FUN_001d9160: the stance lean set by FUN_001d9108 (+0x4358 1 left / 2 right, frame +0x435c): its weight +0x4364 =
## max(sin(frame / 120 turns), 0) x 2/9 (negated for 2), the frame stepping by 6 more while under 1/4 turn, the lean over after
## 3/8 or while attacking (flag 0x1b); without one the weight decays by 0.95 (0.6 attacking).  +0x2014 = the weight,
## +0x2010 = the facing + the lean's angle +0x4360.
func lean_step(f: int) -> void:
	if m.u8(f + 0x22c4) != 0:
		return
	var k := m.s32(f + 0x4358)
	var i := m.s32(f + 0x435c)
	if k == 0:
		m.wf(f + 0x4364, m.f32(f + 0x4364) * (0.59999996 if m.u8(f + 0x238b) != 0 else 0.95))
	elif k > 0 and k < 3:
		var t := EeMem.f(float(i) / 120.0)
		var v := maxf(EeMem.f(sin(t * TAU)), 0.0)
		if k == 2:
			v = -v
		if t < 0.25:
			i += 6
		if t > 0.375:
			m.w32(f + 0x4358, 0)
		m.wf(f + 0x4364, v * 0.22222221)
		if m.u8(f + 0x238b) != 0:
			m.w32(f + 0x4358, 0)
	m.w32(f + 0x435c, i + 1)
	m.wf(f + 0x2014, m.f32(f + 0x4364))
	m.wf(f + 0x2010, m.f32(f + MotionVM.F_FACING) + m.f32(f + 0x4360))


## FUN_001eaa40: the lowest set bit of a fighter's hit bits +0x3a1c below bit 9, 8 with none.
static func low_bit(bits: int) -> int:
	for b in 9:
		if bits & (1 << b):
			return b
	return 8


## FUN_001eadc8 [B03 0x1ea8e0] on a fighter's life block +0x39e0, the first call of the battle scene's update
## (sc3_scene08_update_battle 0x1a73b8 [B03 0x1a73f8], P1 then P2, before FUN_001ffab0): its HUD bits dropped, so a bit
## lives from its setter to the next frame's head and the frame's life update and HUD feed read it (`ai_standard1.json`: a
## hit's bit 1 set at the end of one frame, 0 at the end of the next).  Its second half colours the life bar under battle
## rule 0x53 (FUN_002db570 [B03 0x2dafb8]), console-only like its flashes (`life_update` logs them): not ported.
## Regression: the port never cleared the bits, so every later drop of the bar took the lowest bit the fighter had ever had.
## [C code; C capture]
static func clear_hud_bits(m: EeMem, f: int) -> void:
	m.w32(f + HUD_BITS, 0)


## sc3_life_update (0x1e5590): in phase 2 (outside mode 8 and the round's end) the life +0x3a0c regains the ability block's
## +0x48 x +0x3a04 (at most 240; +0x3a1c bit 6), and with a battle rule set (DAT_0041a7f4) FUN_001d5150's rate of the side's
## rules x +0x3a04 (BattleRules.life_rate: Regeneration adds, Poison takes; the same bit); with a rule set phases 1, 2 and
## 0x1d then run FUN_001d5550 (rules 0x15 / 0x53: FUN_001d5110, not ported, logged); in phases 1, 2 and 0x1d the bar +0x3a18
## drops to the life at once (the kind of the lowest bit of +0x3a1c to DAT_00523d38[side]) or rises by 2.4 (phase 1), 7.2
## (0x1d), 10 (mode 8 with full life), else 5 (rule 0x53 on either side: DAT_00466120 / DAT_004662ac) or 1 (0 after the round),
## to at most 240; the life is held at 240 and below the KO line +0x3a14 it becomes -1e-8 x +0x3a04 and the round result 1
## (outside state 1; with rule 0x53 FUN_001d5880 follows, logged).  Phase 5 runs it in the
## team / survival modes only (not ported, logged); other phases skip it.
func life_update(f: int) -> void:
	var phase := vm.gs32(MotionVM.G_PHASE)
	var mode := vm.gs16(G_MODE_ID)
	var kind := 0
	if phase == 5:
		if mode == 6 or mode == 0xf or mode == 0x14:
			vm.log_unknown("life update in phase 5 (mode %d)" % mode)
		return
	if phase != 1 and phase != 2 and phase != 0x1d:
		return
	var rules := BattleRules.any(vm)
	if phase == 2 and mode != 8 and m.s32(f + 0x39d8) == 0:
		# add.s rounds toward zero (StageAnim.fpu_add): Regeneration's 0.04 a frame adds 0.039993 to a life of 64 .. 128
		# (work/captures/legend_rules1.json, test_legend.gd)
		var g := StageAnim.chop(m.f32(m.u32(f + 0x26ec) + 0x48) * m.f32(f + 0x3a04)) if m.has(m.u32(f + 0x26ec) + 0x48, 4) else 0.0
		m.wf(f + 0x3a0c, minf(StageAnim.fpu_add(m.f32(f + 0x3a0c), g), 240.0))
		if g != 0.0:
			m.w32(f + 0x3a1c, m.u32(f + 0x3a1c) | 0x40)
		if rules:
			var d := StageAnim.chop(BattleRules.life_rate(vm, f, on_puff) * m.f32(f + 0x3a04))
			m.wf(f + 0x3a0c, minf(StageAnim.fpu_add(m.f32(f + 0x3a0c), d), 240.0))
			if d != 0.0:
				m.w32(f + 0x3a1c, m.u32(f + 0x3a1c) | 0x40)
	var side := m.s8(f + MotionVM.F_SLOT)
	if rules and BattleRules.any_of(vm, side, BattleRules.FLASH_RULES):
		vm.log_unknown("life update: FUN_001d5550's battle rules 0x15 / 0x53 (FUN_001d5110; console-only)")
	var res := m.s32(f + 0x39d8)
	if res != 1:
		var life := m.f32(f + 0x3a0c)
		var bar := m.f32(f + 0x3a18)
		if life < bar:
			var low := low_bit(m.u32(f + 0x3a1c))
			if low == 2:
				kind = 2
			elif low < 2:
				kind = 3
			elif low == 3:
				kind = 0
			else:
				var c := m.s32(m.u32(f + MotionVM.F_OPP) + 0x3b68)
				kind = 2 if c == 3 else (0 if c == 0 else 3)
			m.wf(f + 0x3a18, life)
		elif bar < life:
			kind = 1
			var inc := 2.3999999
			if phase != 1:
				inc = 7.1999993
				if phase != 0x1d:
					if mode != 8 or life / 240.0 < 1.0:
						var timed := BattleRules.on(vm, 0, BattleRules.TIMED) or BattleRules.on(vm, 1, BattleRules.TIMED)
						inc = 5.0 if timed else 1.0
						if res != 0:
							inc = 0.0
					else:
						inc = 10.0
			m.wf(f + 0x3a18, maxf(minf(EeMem.f(bar + inc), 240.0), 0.0))
		life = minf(m.f32(f + 0x3a0c), 240.0)
		m.wf(f + 0x3a0c, life)
		if life < m.f32(f + 0x3a14):
			m.wf(f + 0x3a0c, minf(EeMem.f(m.f32(f + 0x3a04) * -1e-08), 240.0))
			if m.s16(f + 0x25b8) != 1:
				_round_result(f, 1)
			if rules and (BattleRules.on(vm, 0, BattleRules.TIMED) or BattleRules.on(vm, 1, BattleRules.TIMED)):
				vm.log_unknown("K.O. under battle rule 0x53 (FUN_001d5880; console-only)")
	var at := vm.g(G_BAR_KIND) + 4 * m.s8(f + MotionVM.F_SLOT)    # a word a side (B03 0x1e54b4: sw at 0x523738 + 4 side)
	if m.has(at, 4):
		m.w32(at, kind)


## sc3_set_round_result (0x1e5cb0).
func _round_result(f: int, r: int) -> void:
	if vm.gs16(0x419d4a) == 0 and m.s32(f + 0x39d8) == 0:
		m.w32(f + 0x39d8, r)


func _sparks(f: int, group: int) -> void:
	if on_sparks.is_valid():
		on_sparks.call(f, group)


func _rec_s16(rec: int, off: int) -> int:
	return m.s16(rec + off) if rec != 0 else 0


## The application of hit type `t` (0x1daef0 ..).
func _apply(f: int, o: int, ab: int, ab_o: int, t: int) -> void:
	var rec := m.u32(f + RECORD)
	var guard_spark := false
	if m.u8(f + 0x2384) != 0:
		vm.set_opp_flag(f, 0x1c, 0)
	if t == 0xe:
		m.wf(f + 0x3a20, StageAnim.fpu_add(_mul(m.f32(f + 0x3a28), 1.1999999), -_mul(m.f32(f + 0x3a28), m.f32(f + 0x3a30))))
	else:
		var d := float(_rec_s16(rec, 0x3a))
		m.wf(f + 0x3a2c, 0.0)
		m.wf(f + 0x3a30, 0.0)
		m.wf(f + 0x3a20, d)
		m.wf(f + 0x3a28, d)
	m.w32(f + 0x3a68, m.s32(f + 0x3a64))
	m.w32(f + 0x3a6c, maxi(m.s32(f + 0x3a64), m.s32(f + 0x3a6c)))
	match t:
		1:
			vm.set_opp_flag(f, 0x39, 1)
			BattleStats.guarded(vm, o)
			guard_spark = m.s16(f + 0x3a56) != 0
		2, 10, 0xd, 0xe, 0xf:
			pass
		8:
			vm.ability_reset(o, true)
		0xb:
			vm.set_value(f, 9, 0x14, 4)
			vm.ability_reset(o, true)
			BattleStats.just_impact(vm, f)
		0xc:
			vm.set_value(f, 9, 0x13, 4)
			vm.ability_reset(o, true)
		0x12:
			vm.set_value(f, 9, 0x17, 4)
			vm.ability_reset(o, true)
		_:
			if t == 6 and m.u8(f + 0x237e) != 0:
				m.w32(f + 0x3a5c, mini(m.s32(f + 0x3a5c) + 1, 10))
			m.w32(f + 0x3a58, m.s32(f + 0x3a58) + 1)
			var s := m.u16(f + 0x25b8)
			if s == 3 and BattleRules.any(vm) and vm.rule_on(f, BattleRules.STUN_SCRIPT):
				vm.log_unknown("hit reaction: battle rule 0x4b's command list (FUN_001d4950, A10 0x429f48; console-only rule)")
			if s == 0:
				vm.set_opp_flag(f, 0x22, 1)
			elif s != 4:
				vm.set_opp_flag(f, 0x1b, 0)
				vm.set_opp_flag(f, 0x21, 0)
			if BattleRules.any(vm) and vm.rule_on(f, BattleRules.HIT_STATE):
				vm.set_opp_flag(f, 0x1b, 0)
				vm.set_opp_flag(f, 0x21, 0)
			vm.ability_reset(o, true)
			BattleStats.hit(vm, o)
			if vm.gs32(MotionVM.G_PHASE) == 2 and vm.rng.mrg_float() < m.f32(ab + 0x44):      # FUN_00155298
				vm.set_flag(f, 0x55, 1, 4)
	_ratio(f)
	m.wf(f + 0x3a70, _mul(m.f32(f + 0x3a70), _stun_factor(f)))
	if BattleRules.any(vm):
		m.wf(f + 0x3a70, _mul(m.f32(f + 0x3a70), BattleRules.damage_factor(vm, f)))
	if m.u8(f + 0x2384) == 0 and m.u8(o + 0x2384) == 0 and m.s32(o + 0x3b60) == 0:
		var r := _mul(m.f32(f + 0x3a70), m.f32(ab_o + 0xc))
		m.wf(f + 0x3a70, _mul(r, m.f32(ab + 0x10)))
		if m.u32(ab_o) & CLOCK_DAMAGE != 0 and vm.gs32(RoundFlow.G_LIMIT) >= 1:
			m.wf(f + 0x3a70, _mul(m.f32(f + 0x3a70), clock_factor(vm)))
	var ratio := _mul(_mul(m.f32(f + 0x3a70), m.f32(o + 0x3aa0)), m.f32(f + 0x3aa4))
	m.wf(f + 0x3a70, ratio)
	var ko := false
	if vm.gs16(G_MODE_ID) != 8:
		ko = _kills(f, ratio)
	if ko:
		m.wf(f + 0x3a20, m.f32(f + 0x3a20) + 4.0)
	var held := m.u32(o + 0x3b64)
	if held != 0 and t != 8:
		m.w32(o + 0x3bbc, m.u32(held + 8))
		vm.set_flag(f, 0x21, 0, 4)
	# the reaction (0x1db618 ..): the motions, the value 9, the stun, the knockback group and scale
	var ch1 := NONE
	var ch0 := NONE
	var xz := 1.0
	var ymul := 1.0
	var mode := NONE                                # FUN_001e4830's juggle row (-2: both pushed)
	var stun := NONE
	var v9 := 1
	var group := 0
	var kb := 0.0
	var cls := m.s32(f + 0x3a68)
	var table := m.u32(f + TABLE)
	var e_lo := table + _rec_s16(rec, 0x48) * ENTRY
	var e_hi := table + (_rec_s16(rec, 0x4a) if cls > 1 else _rec_s16(rec, 0x48)) * ENTRY
	var crouch := HitResolve.new(vm)._low(f) != 0
	if m.s32(f + HitResolve.THROW_ID) != -1:
		e_lo = table + m.s32(f + HitResolve.THROW_ID) * ENTRY
		e_hi = e_lo
	match t:
		1:
			ch0 = int(crouch)
			group = 5
			ch1 = _lookup(f, e_lo, 5 if crouch else 4)
			mode = -2                               # the inertia keeps its x / z (xz 1: the case leaves the switch by
			# break, through switchD_001db7c4_caseD_3 `fVar31 = fVar36` = 1.0; the decompile's `fVar31 = 0.0` here is a compare
			# constant in the same register, not the multiplier)
			kb = 1.0
			var g := minf(StageAnim.fpu_add(-m.f32(ab + 0x2c), m.f32(ab_o + 0x18)), 1.0)    # guard damage: the attacker's +0x18 less ours +0x2c
			m.wf(f + 0x3a70, g)
			if m.f32(ab + 0x2c) > 0.0:
				WeaponEffects.event(m, f, 8)
			if m.f32(ab_o + 0x18) > 0.0:
				WeaponEffects.event(m, o, 3)
			stun = _rec_s16(rec, 0x40)
			for k in 4:
				m.w16(f + 0x3a40 + 2 * k, m.s16(o + 0x3b8a + 2 * k))
			ko = _kills(f, g)
			if not ko:
				if guard_spark:
					v9 = 0x16
					kb = 1.0
					stun = _rec_s16(rec, 0x3e)
			else:
				ch1 = MOTION_DOWN
				m.wf(f + 0x3a20, m.f32(f + 0x3a20) + 4.0)
		2:
			m.wf(f + 0x3a70, 0.0)
			kb = 0.0
			vm.set_flag(f, 0x24, 1, 4)
			vm.set_opp_flag(f, 0x21, 0)
			vm.set_opp_flag(f, 0x1b, 0)
			vm.set_opp_flag(f, 0x23, 1)
			stun = 0
			match m.u16(f + 0x2588):
				2, 4, 6:
					_lean(f, 2)
				3, 5, 7:
					_lean(f, 1)
		3, 0x10, 0x11:
			pass
		4, 5:
			ch1 = _lookup(f, e_hi, int(crouch))
			kb = 1.0
			if ch1 & 0x8000 == 0:
				v9 = 3 if crouch else 2
				ch0 = int(crouch)
				if cls < 2 and m.u16(f + 0x2576) != 0x12:
					group = 0
					stun = _rec_s16(rec, 0x3e)
				else:
					group = 2
					stun = _rec_s16(rec, 0x44)
			else:
				m.w32(f + 0x3acc, 5)
				ch1 &= ~0x8000
				ch0 = 0
				v9 = 7
				if ko:
					ymul = 1.05
					xz = 1.3499999
				xz = heavy_push(f, xz)
				if cls < 2 and m.u16(f + 0x2576) != 0x12:
					group = 1
					stun = _rec_s16(rec, 0x3c)
				else:
					group = 3
					stun = _rec_s16(rec, 0x42)
				_body_points(f)
		6:
			mode = m.s32(f + 0x3a5c)
			ch1 = MOTION_DOWN
			group = 4
			_body_points(f)
			kb = 1.0
			v9 = 0xe
		7:
			var k := 3 if m.u8(f + 0x2377) != 0 else 2
			ch0 = 0x2002 if k == 3 else 0x2001
			group = 6
			ch1 = _lookup(f, e_lo, k)
			if ko:
				ch1 = MOTION_DOWN
			kb = 1.0
			stun = _rec_s16(rec, 0x3c)
			v9 = 10
		8:
			v9 = 0xf
			ch0 = 0
			for k in 4:
				m.w16(f + 0x3a40 + 2 * k, m.s16(o + 0x3b8a + 2 * k))
			ch1 = MOTION_DOWN
			group = 0
			kb = 0.099999994
		9:
			var e := e_lo
			var k := int(crouch)
			if e_lo != e_hi:
				e = e_hi
				k = 5 if crouch else 4
			ch1 = _lookup(f, e, k)
			kb = 1.0
			stun = _rec_s16(rec, 0x3e)
			if ch1 & 0x8000 == 0:
				v9 = 3 if crouch else 2
				ch0 = int(crouch)
				group = 2
			else:
				m.w32(f + 0x3acc, 5)
				ch1 &= ~0x8000
				ch0 = 0
				v9 = 7
				group = 3
				_body_points(f)
		10:
			kb = 0.099999994
			ch0 = 0
			m.wf(f + 0x3a70, 0.0)
			ch1 = MOTION_DOWN
			v9 = 0x10
			group = 5
			for a in [0x3a4c, 0x3a48, 0x3a50]:
				m.wf(f + a, 0.0)
			for k in 4:
				m.w16(f + 0x3a40 + 2 * k, m.s16(o + 0x3b8a + 2 * k))
		0xb:                                        # just impact: the attacker takes the impact damage and is reset
			m.wf(f + 0x3a70, -m.f32(ab + 0x38))
			stun = 0
			m.wf(o + 0x3a70, m.f32(ab + 0x34))
			if m.f32(ab + 0x38) > 0.0:
				WeaponEffects.event(m, f, 0xb)
			if m.f32(ab + 0x34) > 0.0:
				WeaponEffects.event(m, f, 0xa)
			m.wf(o + 0x3a20, m.f32(f + 0x3a28))
			m.wf(o + 0x3a24, m.f32(f + 0x3a28))
			damage_pool(o, int(m.f32(o + 0x3a70) * 100.0))
			vm.set_value(o, 0x10, m.u16(f + 0x258c), 4)
			vm.motion_start(0.0, o, 0, 0, -1, -1, 0, 0)
			vm.motion_start(0.0, o, 1, MOTION_DOWN, -1, -1, 0, 0)
			kb = 0.0
		0xc, 0x12:
			if t == 0x12:
				m.w32(f + 0x3d6c, 1)
			stun = 0
			kb = 0.0
			m.wf(f + 0x3a70, 0.5)
		0xd, 0xe:
			m.wf(f + 0x3a70, 0.0)
			if t == 0xd:
				vm.set_flag(f, 0x29, 1, 4)
				vm.set_flag(f, 0x12, 1, 4)
			v9 = 0xe if t == 0xd else 0x11
			vm.set_flag(f, 0x14 if t == 0xd else 0x27, 0, 4)
			ch1 = MOTION_DOWN
			stun = 0
			kb = -1.0
		0xf:                                        # the throw's scripted reaction (command 43)
			ch0 = m.s16(f + 0x8c)
			ch1 = m.s16(f + 0x494)
			m.w16(f + 0x8c, -1)
			m.w16(f + 0x494, -1)
	vm.set_flag(f, 0x46, int(ko), 4)
	var gp := rec + group * 6 + 8 if rec != 0 else 0
	if m.s32(f + HitResolve.THROW_ID) != -1:
		kb = 0.0
	m.w32(f + 0x3ad0, group)
	m.w32(o + 0x3b70, group)
	m.w32(f + 0x3ad4, gp)
	m.w32(o + 0x3b7c, gp)
	if vm.gs16(0x419d1c) != 0 and m.f32(f + 0x3a0c) / 240.0 >= 1.0:
		m.wf(f + 0x3a70, 0.0)
	t = m.s32(f + 0x3acc)
	if t != 0xe:
		var pool := _mul(m.f32(f + 0x3a20), m.f32(f + 0x3a70))
		m.wf(f + 0x3a24, pool)
		m.wf(f + 0x3a20, pool)
		if t == 1 or t == 0xb:
			damage_pool(f, 100)
		var steal := _mul(m.f32(f + 0x3a20), m.f32(ab_o + 0x14))
		if not ko and steal != 0.0:
			if steal <= 0.0:
				m.wf(o + 0x3a24, StageAnim.fpu_add(m.f32(o + 0x3a24), -steal))
				m.wf(o + 0x3a20, StageAnim.fpu_add(m.f32(o + 0x3a20), -steal))
				damage_pool(o, 100)
			else:
				var gain := _mul(steal, m.f32(o + 0x3a04))
				m.wf(o + 0x3a0c, minf(StageAnim.fpu_add(m.f32(o + 0x3a0c), gain), 240.0))
				if gain != 0.0:
					m.w32(o + 0x3a1c, m.u32(o + 0x3a1c) | 0x40)
				WeaponEffects.event(m, o, 2)
	var s2 := m.u16(f + 0x25b8)
	if vm.gs16(G_MODE_ID) == 0xf and s2 == 0 and BattleRules.any(vm) and vm.rule_on(f, BattleRules.HIT_STATE):
		s2 = 3
	if s2 != 0 and s2 != 4 and (m.u8(f + 0x238c) == 0 or m.s32(f + 0x3ac8) != 0xf):
		ch1 = NONE
		ch0 = NONE
		damage_pool(f, 100)
	if ch1 == NONE and ch0 == NONE:
		_sparks(f, gp)
		return
	m.w32(f + 0x3ac0, 0)
	if m.u8(f + 0x237e) == 0:
		m.w32(f + 0x3ac4, 0)
	vm.set_value(f, 9, v9, 4)
	vm.set_flag(f, 0xe, 1, 4)
	for c in [f + 8, f + 0x410]:                    # FUN_001b3190
		m.w16(c + 0x68, 0)
		m.w16(c + 100, -1)
	m.w16(f + 0x1d96, 1)
	if ch0 != NONE:
		vm.motion_start(0.0, f, 0, ch0, -1, -1, 0, 0)
		m.w32(f + 0x34, 1)
	vm.set_value(f, 9, v9, 4)
	if ch1 != NONE:
		vm.motion_start(0.0, f, 1, ch1, -1, -1, 0, 0)
		m.w32(f + 0x43c, 1)
	m.wf(f + 0x43a4, m.f32(f + 0x43d4))
	vm.turn(f, MotionVM.wrap_turn(StageAnim.fpu_add(m.f32(f + 0x439c), -m.f32(f + 0x43d4))))   # FUN_001e37a0
	if kb >= 0.0:                                   # without a record too (a throw's escape: `impulse` of no group)
		for k in 3 if gp != 0 else 0:               # -0x8000: inherit group 0
			if m.s16(gp + 2 * k) == -0x8000:
				m.w16(gp + 2 * k, m.s16(rec + 8 + 2 * k))
		if m.f32(ab_o + 0x20) > 1.0:
			WeaponEffects.event(m, o, 5)
		impulse(_mul(kb, m.f32(ab_o + 0x20)), f, gp, mode)
		var vy := _mul(m.f32(f + 0x4474), ymul)
		m.wf(f + 0x4470, _mul(m.f32(f + 0x4470), xz))
		m.wf(f + 0x4478, _mul(m.f32(f + 0x4478), xz))
		m.wf(f + 0x4474, vy)
		if ko and vy > 0.0 and not (BattleRules.any(vm) and vm.rule_on(f, BattleRules.KNOCKBACK)):
			var l := WorldStep.flat(m.f32(f + 0x4470), m.f32(f + 0x4478))
			var top := EeMem.f(0.06999999)
			if l > top:
				m.wf(f + 0x4470, _mul(m.f32(f + 0x4470), EeMem.div(top, l)))
				m.wf(f + 0x4478, _mul(m.f32(f + 0x4478), EeMem.div(top, l)))
	if stun != NONE:
		m.wf(f + 0x3a50, 0.0)
		m.wf(f + 0x3a48, float(stun))
		m.wf(f + 0x3a4c, float(stun))
	match m.s32(f + 0x3acc):
		1:
			m.w16(f + 0x3a54, _rec_s16(rec, 0x4c))
			_knockback(f, 2)
		4:
			m.w16(f + 0x3a54, _rec_s16(rec, 0x4c))
		5:
			m.w16(f + 0x3a54, _rec_s16(rec, 0x4c))
			if m.s16(f + 0x45a) == 1:
				m.w32(f + 0x3acc, 6)
				var a := f + m.s32(f + 0xb90) * 0x4000 + 0x5540
				for k in 3:
					m.w32(f + 0x4420 + 4 * k, m.u32(a + 4 * k))
				vm.set_flag(f, 0x15, 1, 4)
			m.wf(f + 0x4380, 0.0)
			_knockback(f, 1)
		6:
			MotionCmd.anchor(vm, f)
			_direction(f, rec)
			m.wf(f + 0x4380, 0.0)
			_knockback(f, 1)
		7:
			_knockback(f, 3)
		0xd:
			MotionCmd.anchor(vm, f)
			m.w32(f + 0x4474, m.u32(f + 0x44a4))
		0xe:
			m.w16(f + 0x3a54, _rec_s16(rec, 0x4c))
			MotionCmd.anchor(vm, f)
			m.wf(f + 0x4380, 0.0)
			for a in [0x3af0, 0x4488, 0x4484, 0x4480, 0x4478, 0x4474, 0x4470, 0x3ae8, 0x3ae4, 0x3ae0, 0x4498, 0x4494, 0x4490,
					0x4380, 0x3af8, 0x3af4]:        # FUN_001e3fe8
				m.wf(f + a, 0.0)
	_sparks(f, gp)


## FUN_001dcbb0: the motion id of slot `k` of reaction entry `e` for the hit side +0x3b4c.
func _lookup(f: int, e: int, k: int) -> int:
	var a := e + (k * 4 + m.s32(f + 0x3b4c)) * 2 + 4
	if not m.has(a, 2):
		vm.log_unknown("reaction table +0x3c18 outside the memory model")
		return NONE
	return m.u16(a)


## The damage ratio +0x3a70 (0x1db2e4 ..): the class tables, the hit's +0x3a8c, the side, the stance, the lying or the
## juggle factors and the combo decay.
func _ratio(f: int) -> void:
	var r := 4.0 if vm.gs32(0x41a6f4) != 0 else 1.0
	var cls := m.s32(f + 0x3a68)
	if cls == 0:
		m.wf(f + 0x3a70, 0.0)
		return
	if m.s16(f + 0x25b4) == 0:
		var row := vm.gs32(MotionVM.G_LAST_STANCE + 4 * m.s8(f + MotionVM.F_SLOT))
		match cls:
			3, 8:
				r = _mul(r, STANCE_RATIO[clampi(row, 0, 8)])
			4:
				r = _mul(r, AIR_RATIO[clampi(row, 0, 8)])
			7:
				pass
			_:
				r = _mul(r, CLASS_RATIO[clampi(cls, 0, 8)])
	r = _mul(r, m.f32(f + 0x3a8c))
	if m.u8(f + 0x23b1) != 0:
		r = _mul(r, 0.59999996)
	if m.s32(f + 0x3a5c) < 1:
		r = _mul(r, SIDE_RATIO[clampi(m.s32(f + 0x3b4c), 0, 3)])
		if m.u8(f + 0x2372) != 0:
			r = _mul(r, 1.05)
		if m.u8(f + 0x239a) != 0:
			r = _mul(r, 0.95)
		if m.u8(f + 0x2373) != 0:
			var mid := m.s16(f + 0x412)
			var two := m.u8(f + 0x2377) != 0
			if mid >= 0x2370 and mid < 0x2372:
				r = _mul(r, 0.54999995 if two else 0.5)
			else:
				r = _mul(r, 0.75 if two else 0.7)
		r = _mul(r, DECAY[clampi(m.u16(f + 0x25c6), 0, DECAY.size() - 1)])
		if m.u8(f + 0x23c0) != 0:
			r = _mul(r, 0.5)
	else:
		r = _mul(r, m.f32(vm.gs32(G_KB) + m.s32(f + 0x3a5c) * 0x10 + 0x48))
		if m.u8(f + 0x2377) != 0:
			r = _mul(r, 1.05)
		r = _mul(r, COMBO_SIDE_RATIO[clampi(m.s32(f + 0x3b4c), 0, 3)])
	m.wf(f + 0x3a70, r)


## FUN_001a1eb0 [FUN_001a1ef0](1, 2): the attacker's ability bit 0x80000 (the Legend skill 0x12) multiplies a hit's damage by 2 -
## seconds left / the round's limit, from 1 at the start to 2 at time up (0.5 + 1 without a limit, which the caller excludes).
static func clock_factor(vm: MotionVM) -> float:
	var limit := vm.gs32(RoundFlow.G_LIMIT)
	if limit < 0:
		return EeMem.f(EeMem.f(1.0 - 2.0) * 0.5 + 2.0)
	return EeMem.f(EeMem.f(EeMem.f(1.0 - 2.0) * EeMem.f(float(vm.gs32(RoundFlow.G_SECONDS)) / float(limit))) + 2.0)


## sc3_stun_damage_factor (0x1e8c08): the ability word's bits 0x8000 / 0x10000 scale by the stun +0x3a84.
func _stun_factor(f: int) -> float:
	var s := m.f32(f + 0x3a84)
	var w := m.u32(m.u32(f + 0x26ec))
	if s <= 0.0 or w & 0x78000 == 0:
		return 1.0
	var r := 1.0
	if w & 0x8000 != 0:
		r = EeMem.f(1.0 / StageAnim.fpu_add(_mul(s, 0.39999998), 1.0))
	if w & 0x10000 != 0:
		r = EeMem.f(1.0 / StageAnim.fpu_add(_mul(s, 0.79999995), 1.0))
	return r


## The KO test: life +0x3a0c less the pool x ratio x +0x3a04 below the KO line +0x3a14.
func _kills(f: int, ratio: float) -> bool:
	return StageAnim.fpu_add(m.f32(f + 0x3a0c), -_mul(_mul(m.f32(f + 0x3a20), ratio), m.f32(f + 0x3a04))) < m.f32(f + 0x3a14)


## a x b on the EE's FPU (mul.s: rounded toward zero), `b` taken as a single float.
static func _mul(a: float, b: float) -> float:
	return StageAnim.chop(EeMem.f(a) * EeMem.f(b))


## Battle rule 0x11 (BattleRules.HEAVY_PUSH) on a heavy hit of `f`: the horizontal push scale `xz` x the rule's value, the product
## rounding toward zero (mul.s, StageAnim.chop) on the single-precision scale; `xz` as it is without the rule.
func heavy_push(f: int, xz: float) -> float:
	if BattleRules.any(vm) and vm.rule_on(f, BattleRules.HEAVY_PUSH):
		return StageAnim.chop(EeMem.f(xz) * BattleRules.value(vm, m.s8(f + MotionVM.F_SLOT), BattleRules.HEAVY_PUSH))
	return xz


## FUN_001b5ea8 [B03] at an attack window's opening: an attack record `atk` with damage (+0x3a above 0) sets the attacker's
## own pool +0x3a20 / +0x3a24 to its ability block's field 0x10 (+0x4c: minus a weapon effect's value, 0 without one) and
## applies all of it.
func window_damage(f: int, atk: int) -> void:
	if atk == 0 or m.s16(atk + 0x3a) <= 0:
		return
	var block := m.u32(f + Legend.ABILITY)
	var own := m.u32(block + 0x4c) if block != 0 and m.has(block + 0x4c, 4) else 0
	m.w32(f + 0x3a24, own)
	m.w32(f + 0x3a20, own)
	damage_pool(f, 100)


## sc3_apply_damage_pool (0x1e59c8): `percent` of the pool +0x3a24 (at most what is left in +0x3a20) off the life +0x3a0c.
## Once the round is decided (DAT_00419d4a, RoundFlow) only the K.O.'d fighter's pool drains, into the opponent's damage
## display (FUN_001a3870: the amount x 1 / the combo decay of the hit count +0x25f7 as the frame's overkill); no life is lost.
func damage_pool(f: int, percent: int) -> void:
	var k := EeMem.f(float(percent) / 100.0)              # DIV.S rounds to the nearest [C capture: 20 % is 0x3e4ccccd]
	var left := m.f32(f + 0x3a20)
	var d := minf(_mul(m.f32(f + 0x3a24), k), left)
	if d == 0.0:
		return
	if vm.gs16(0x419d4a) != 0:
		if m.s32(f + 0x39d8) != 1:
			return
		m.wf(f + 0x3a20, StageAnim.fpu_add(left, -d))
		var decay: float = EeMem.f(1.0 / EeMem.f(DECAY[mini(m.u8(f + 0x25f7), DECAY.size() - 1)]))
		BattleStats.overkill(m, m.u32(f + MotionVM.F_OPP), StageAnim.chop(d * decay))
		return
	if vm.gs32(0x419d24) == 0x13:
		d = 480.0
	if BattleRules.any(vm) and vm.rule_on(f, BattleRules.POOL_FULL):
		d = HEAVY_DAMAGE_POOL
	var o := m.u32(f + MotionVM.F_OPP)
	var bit := 2 if m.s32(o + 0x3b68) == 3 else (3 if m.s32(o + 0x3b68) == 0 else 1)
	var lost := _mul(d, m.f32(f + 0x3a04))
	if m.f32(f + 0x3a04) == 0.0:
		lost = m.f32(f + 0x3a2c)
	else:
		m.wf(f + 0x3a0c, StageAnim.fpu_add(m.f32(f + 0x3a0c), -lost))
		if lost != 0.0:
			m.w32(f + 0x3a1c, m.u32(f + 0x3a1c) | 1 << bit)
		left = m.f32(f + 0x3a20)
		lost = m.f32(f + 0x3a2c)
	m.wf(f + 0x3a20, StageAnim.fpu_add(left, -d))
	m.wf(f + 0x3a2c, StageAnim.fpu_add(lost, d))
	m.wf(f + 0x3a30, minf(k, 1.0))                        # this call's share alone: the sum stored before it is overwritten
	if vm.gs16(G_MODE_ID) == Training.MODE and vm.on_damage.is_valid():   # B03 0x1e5688: the training task (FUN_002fa1e0)
		vm.on_damage.call(d, m.s8(f + MotionVM.F_SLOT))
	BattleStats.dealt(vm, o, d)                        # FUN_001a3830: the opponent's damage dealt in the fight phase


## FUN_001d9108: the stance lean +0x4358.. (2: right +1/12 turn, 1: left).
func _lean(f: int, k: int) -> void:
	m.w32(f + 0x4358, k)
	m.w32(f + 0x435c, 0)
	m.wf(f + 0x4360, -0.083333328 if k == 1 else 0.083333328)


## FUN_001de628: the body slots 9 / 13 / 17 / 21's positions to +0x1e70 + 0x30 k (+0x10, w = 1, +0x20 = 1).
func _body_points(f: int) -> void:
	for k in 4:
		var a: int = f + m.s32(f + 0xb90) * 0x4000 + 0x54d0 + int(BODY_SLOTS[k]) * 0x40 + 0x30
		var d := f + 0x1e70 + 0x30 * k
		for j in 3:
			m.w32(d + 0x10 + 4 * j, m.u32(a + 4 * j))
		m.wf(d + 0x1c, 1.0)
		m.wf(d + 0x20, 1.0)


## FUN_001e8388: the hit's direction +0x3b00 = (the height's direction in the attacker's frame) x (the attacker's facing)
## and its size +0x3afc = group speed / 100.
func _direction(f: int, rec: int) -> void:
	var o := m.u32(f + MotionVM.F_OPP)
	var hd: Vector2 = HEIGHT_DIR[m.u16(rec + 0x34) & 0xf] if rec != 0 else Vector2.ZERO
	var b := o + m.s32(o + 0xb90) * 0x4000 + 0x54d0
	var row := func(i: int) -> Vector3: return Vector3(m.f32(b + 16 * i), m.f32(b + 16 * i + 4), m.f32(b + 16 * i + 8))
	var v: Vector3 = row.call(0) * hd.x + row.call(1) * hd.y         # FUN_00102f60: (x, y, 0) by the slot-0 rotation
	var face := m.f32(o + 0x43d4)
	var fw := Vector3(sin(face * TAU), 0.0, cos(face * TAU))        # FUN_00100ae0: (sin, cos) of the facing [L: axis order]
	var c := v.cross(fw)
	for k in 3:
		m.wf(f + SPIN + 4 + 4 * k, c[k])
	m.wf(f + SPIN, float(m.s16(m.u32(f + 0x3ad4))) * 0.01)
	if c.length() < 9.9999994e-08:
		m.wf(f + SPIN + 0x10, 1.0)
		m.wf(f + SPIN + 4, 0.0)
		m.wf(f + SPIN + 8, 1.0)
		m.wf(f + SPIN + 0xc, 0.0)
		m.wf(f + SPIN, 0.0)


## FUN_001e6f20: the knockback state (+0x3ad8 = kind, push 0, factors 1, value 0xd = 1 / 5 / 7).
func _knockback(f: int, kind: int) -> void:
	m.wf(f + 0x3af0, 1.0)
	m.wf(f + 0x3ae0, 0.0)
	m.wf(f + 0x3af8, 1.0)
	m.wf(f + 0x3af4, 1.0)
	m.wf(f + 0x3ae8, 0.0)
	m.w32(f + 0x3ad8, kind)
	vm.set_value(f, 0xd, {1: 1, 2: 5, 3: 7}.get(kind, 0), 4)


## FUN_001e4830: the knockback impulse of group `gp` (s16 speed / 1000 x scale, yaw / 360 + the attacker's facing, pitch /
## 360) into the inertia +0x4470 (`_polar`); `mode` >= 0 lifts a downward pitch by the juggle row, -2 shares it with the attacker by the masses.
func impulse(scale: float, f: int, gp: int, mode: int) -> void:
	var o := m.u32(f + MotionVM.F_OPP)
	var pitch := EeMem.div(m.s16(gp + 4), 360.0) if gp != 0 else 0.0
	var yaw := EeMem.div(m.s16(gp + 2), 360.0) if gp != 0 else 0.0
	var speed := _mul(EeMem.div(m.s16(gp), 1000.0), scale) if gp != 0 else 0.0
	if m.s16(o + 0x25a0) == 0x21:
		yaw = StageAnim.fpu_add(VuTrig.atan_t(StageAnim.fpu_add(m.f32(o + 0x4420), -m.f32(f + 0x4420)),
				StageAnim.fpu_add(m.f32(o + 0x4428), -m.f32(f + 0x4428))), -m.f32(o + 0x43d4))
	if BattleRules.any(vm) and vm.rule_on(f, BattleRules.KNOCKBACK):
		pitch *= 0.5
		yaw = StageAnim.fpu_add(_mul(StageAnim.fpu_add(EeMem.f(0.099999994), -_mul(vm.rng.mrg_float(), 0.19999999)), yaw), yaw)   # FUN_00155298
	if m.u8(f + 0x23ba) != 0:
		yaw *= 0.03125
		speed *= 0.125
		pitch *= 0.03125
	yaw = StageAnim.fpu_add(yaw, m.f32(o + 0x43d4))
	if mode >= 0 and pitch < 0.0:
		var row := vm.gs32(G_KB) + mode * 0x10 + 0x40
		pitch = StageAnim.fpu_add(pitch, m.f32(row + 0x10))
		speed = _mul(speed, m.f32(row + 0xc))
		pitch = minf(pitch, 0.0)
	if mode == -2:
		var a: float = vm._weight(f)               # FUN_001d5c60
		var b: float = vm._weight(o)
		var d := _mul(StageAnim.fpu_add(a, -b), 0.35)
		d = minf(b, d) if d > 0.0 else -maxf(d, -a)
		b = StageAnim.fpu_add(b, d)
		a = StageAnim.fpu_add(a, -d)
		var h := minf(a, b * 0.5)
		b = StageAnim.fpu_add(b, h)
		a = StageAnim.fpu_add(a, -h)
		var s := StageAnim.fpu_add(a, b)
		_polar(EeMem.div(_mul(speed, b), s), yaw, pitch, f + 0x4470)
		if m.u8(o + 0x2390) != 0 or m.u8(o + 0x2374) != 0:
			speed *= 0.125
		_polar(EeMem.div(_mul(speed, a), s), StageAnim.fpu_add(yaw, 0.5), pitch, o + 0x4470)
		m.wf(o + 0x4474, 0.0)
	else:
		_polar(speed, yaw, pitch, f + 0x4470)
	for k in 4:
		m.w32(f + 0x3ab0 + 4 * k, m.u32(f + 0x4470 + 4 * k))


## FUN_001a4ac0: (sin yaw cos pitch, -sin pitch, cos yaw cos pitch) x speed, angles in turns.
func _polar(speed: float, yaw: float, pitch: float, out: int) -> void:
	var y := VuTrig.sincos(yaw)
	var p := VuTrig.sincos(pitch)
	m.wf(out, _mul(_mul(speed, y.x), p.y))
	m.wf(out + 4, _mul(-p.x, speed))
	m.wf(out + 8, _mul(_mul(speed, y.y), p.y))
