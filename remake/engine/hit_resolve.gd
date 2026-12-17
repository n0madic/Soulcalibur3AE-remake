class_name HitResolve
extends RefCounted
## The contact pass: a port of sc3_hit_resolve_contacts (0x1da030) and the guard decision sc3_guard_decide (0x1d9838)
## (docs/06-combat-logic.md 8.0.8; A10 addresses, identical in B03).  After the hit detection (HitTest, FUN_001b8d80) the
## world step runs it for P1, then P2: the defender `f` reads its contact masks (+0x3df0, u64 per shape layer, count
## +0x3ffc) against the attacker's current attack record (`+0x3b50` of f: the opponent's attack, its id bits at +0, flags
## +0x32, height +0x34) and writes a code per contact (+0x3bc4 + i: 1 hit, 3 guard (2 when the guard-damage draw fails), 5 a
## body contact past layer 19, 6 just impact, 9 special impact), the pass result +0x3ac8 = the hit type of
## docs/09-hit-resolution-and-stun.md 5 (1 guard, 4 hit, 6 combo hit, 7 down hit, 8 clash, 9 trade, 10 guard-impact clash, 0xb /
## 0xc / 0x12 impacts; 0xf / 0 without one) and the throw contact +0x3b78.  The 2ND task reads them (not ported).

var vm: MotionVM
var m: EeMem

const G_MODE_ID := 0x419d1e             # DAT_00419d1e: the game mode (0xf: ...)
const CONTACTS := 0x3df0
const COUNT := 0x3ffc
const CODES := 0x3bc4
const RESULT := 0x3ac8
const THROW_ID := 0x3b78
const THROW_MASK := 0x0010000010000000  # contact bits 28 / 52: the throw shapes
const BODY_MASK := ~0x0010000010000000      # 0xffefffffefffffff: all but the throw bits
const LAYER_BODY := 0x13                 # contacts from layer 19 on are body contacts (code 5)
const CLASH_FRAMES := 6                  # the two attacks' windows within 6 frames: a clash (guard impact window)


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m


## sc3_fighter_ready(f, 1) (0x1d60c8): the model in (+0x5350 = 5), then by the memory profile DAT_00419d02 that FUN_001a8b10
## sets (2 while a battle loads, BattleLoad; 1 once it runs).  In profile 2 Olcadan (id 0x25) needs his model task's state
## (+0x22d0 -> +0x28 >= 4), a boss's load (FUN_001eb1f0 = 1) nothing more, any other fighter the model task's state and the
## weapon (+0x5354 = 5); the port's model task is in with its model, so Olcadan's and the boss's case are true.  In profile 1
## the weapon (or DAT_00419e38 set) and, but in phase 0x17, +0x5360.
func ready(f: int) -> bool:
	if m.s32(f + 0x5350) != 5:
		return false
	if vm.gs16(MotionVM.G_MODE) == BattleLoad.PROFILE_LOAD:            # Olcadan: Roster.RANDOM_ID
		return m.s16(f + 0x2320) == Roster.RANDOM_ID or BattleLoad.task_kind_now(m) == BattleLoad.KIND_BOSS \
				or m.s32(f + 0x5354) == 5
	if m.s32(f + 0x5354) != 5 and vm.gs32(0x419e38) == 0:
		return false
	if vm.gs32(MotionVM.G_PHASE) == 0x17:
		return true
	return m.s32(f + 0x5360) == 5


## FUN_001d9ff0 / FUN_001da010: the crouch flag (+0x23a5 while +0x23ac, else +0x2372).
func _low(f: int) -> int:
	return m.u8(f + 0x23a5) if m.u8(f + 0x23ac) != 0 else m.u8(f + 0x2372)


## sc3_hit_resolve_contacts (0x1da030).
func resolve(f: int) -> void:
	if not ready(f):
		return
	var cls := m.u8(m.u32(f + 0x234c) + 7)           # FUN_001b1bf8
	if cls > 4 and cls < 7:
		return
	if vm.gs16(RoundFlow.G_WORLD) == 0 or m.u8(f + 0x22c4) != 0:
		return
	var o := m.u32(f + MotionVM.F_OPP)
	var near := absf(m.f32(f + 0x3b38)) < 0.5
	m.w16(f + 0x3a56, 0)
	var f2a := 0
	if (m.u8(f + 0x2371) != 0 or m.u8(f + 0x23a6) != 0) and near:
		f2a = int(m.u32(o + 0x3a74) == 0)
	vm.set_flag(f, 0x2a, f2a, 4)
	vm.set_flag(f, 0x24, 0, 4)
	for i in maxi(m.s32(f + COUNT), 0):                  # FUN_001d97d8
		m.w8(f + CODES + i, 0)
	m.w32(f + THROW_ID, -1)
	m.wf(f + 0x3a8c, 1.0)
	m.w32(f + 0x3d6c, 0)
	var st := m.u16(f + 0x25b8)
	if st == 6:
		m.w32(f + RESULT, 0)
		return
	var rec := m.u32(f + 0x3b50)
	var code := 0                                       # $21 (lVar15)
	var clash := 0                                      # 0($sp)
	if BattleRules.any(vm) and BattleRules.any_of(vm, m.s8(f + MotionVM.F_SLOT), BattleRules.CONTACT_RULES):
		vm.log_unknown("contact pass: FUN_001d58f0's battle rules 0x32 / 0x19 / 9 (console-only)")
	var s := st
	if vm.gs16(G_MODE_ID) == 0xf and s == 0 and BattleRules.any(vm) and vm.rule_on(f, BattleRules.HIT_STATE):
		s = 3
	if s != 0 and rec != 0 and m.s16(rec + 0x3a) == 0:
		if m.u8(f + 0x238c) == 0 or m.s32(f + RESULT) != 0xf:
			return
	var thrown := 0
	if near and code == 0:
		thrown = m.u32(f + 0x3e88) & 0x80000            # 8($sp): the contact mask's bit 19
		var own := [m.s16(f + 0x3b92), m.s16(f + 0x3b94)]
		var opp := [m.s16(o + 0x3b92), m.s16(o + 0x3b94)]
		var test_gi := true
		if (own[0] > 0 or own[1] > 0) and (opp[0] > 0 or opp[1] > 0) \
				and maxi(opp[0], opp[1]) - maxi(own[0], own[1]) >= CLASH_FRAMES \
				and absf(m.f32(o + 0x3b34)) < 0.111111104 and m.u16(f + 0x2586) != 0xf:
			test_gi = false                              # 0x1da2e4: a clash, or nothing
			var a := m.u16(m.u32(f + 0x3b5c) + 0x32)
			var b := m.u16(rec + 0x32)
			var both := a & 0xb != 0xb and b & 0xb != 0xb and (a | b) & 0x18 == 0x18
			var air := m.u8(f + 0x2390) | m.u8(o + 0x2374) | m.u8(o + 0x2390) | m.u8(f + 0x2374)
			if not both and air == 0:
				clash = 1
		if test_gi and _impact(f, o, rec, thrown):
			code = 10
			m.w8(f + 0x3bc6, 2)                          # FUN_001d9820
			m.w8(f + 0x3bc8, 5)
	if code == 0:
		var r := _contacts(f, o, rec, clash)
		code = r[0]
		clash = r[1]
	_finish(f, code, clash, thrown)


## The guard-impact test after the clash check (0x1da34c .. 0x1da4ec): the opponent's +0x3a98 = 0x10 (its impact) is taken;
## else P1 with the bit-19 contact while both attack with matching heights (or both 0x10) within their windows.
func _impact(f: int, o: int, rec: int, thrown: int) -> bool:
	if m.s32(o + 0x3a98) == 0x10:
		m.w32(o + 0x3a98, 0)
		return true
	if m.s8(f + MotionVM.F_SLOT) != 0 or thrown == 0 or rec == 0 or m.u32(f + 0x3b5c) == 0:
		return false
	var own := m.u32(f + 0x3b5c)
	var ok := true
	if m.s32(f + 0x3b68) != 3:
		ok = m.s32(o + 0x3b68) != 3
	var win := (m.s16(f + 0x3ba2) >= 1 and m.s16(o + 0x3ba2) >= 1) or (m.s16(f + 0x3ba4) >= 1 and m.s16(o + 0x3ba4) >= 1)
	var attacking := m.u8(f + 0x2391) != 0 and m.u8(o + 0x2391) != 0
	var hs := m.u16(own + 0x32) & 0x18 != 0 and m.u16(rec + 0x32) & 0x18 != 0
	if not (ok and win and attacking and hs):
		return false
	var a := m.u16(own + 0x32)
	var b := m.u16(rec + 0x32)
	if a & 0xb != 0xb and b & 0xb != 0xb and (a | b) & 0x18 == 0x18:
		return false
	if m.u8(f + 0x2390) != 0 or m.u8(o + 0x2374) != 0 or m.u8(o + 0x2390) != 0 or m.u8(f + 0x2374) != 0:
		return false
	var h := m.u16(own + 0x34)
	if not h in [1, 2, 4, 8, 0x10] or m.u16(rec + 0x34) != h:
		return false
	m.w32(f + 0x3a98, 0x10)
	return true


## The contact codes (0x1da4f4 .. 0x1da9a8): the guard decision and the per-contact codes.  Returns [code, clash].
func _contacts(f: int, o: int, rec: int, clash: int) -> Array:
	var guard := m.u8(f + 0x239a) != 0 and m.u32(m.u32(f + 0x26ec)) & 1 == 0 and not vm.rule_on(f, 0x35)   # guard held, not disabled
	var air := m.u8(f + 0x2390) | m.u8(f + 0x2374)
	var low_hit := m.u8(f + 0x2373)
	var crouch := _low(f)
	var crouch2 := _low(f)
	var mask := 0
	if m.u8(o + 0x238b) != 0 and m.u8(o + 0x2392) == 0 and m.u8(o + 0x23a9) == 0 and m.u8(o + 0x2391) != 0 and rec != 0:
		mask = m.u64(rec)
	if mask == 0:
		return [0, clash]
	var flags := m.u16(rec + 0x32)
	var g := 0
	if low_hit != 0:
		var guard_low := guard and m.u8(f + 0x23a6) != 0
		if guard_low and ((crouch == 0 and flags & 8 != 0) or (crouch != 0 and flags & 0x10 != 0)):
			g = 1
		elif flags & 4 != 0:
			g = 7
	elif air != 0:
		g = guard_decide(f, flags, m.u16(rec + 0x34))
		if g == 0 and flags != 0x81 and flags != 0x24 and (flags & 0x40 != 0 or m.u8(f + 0x2382) != 0):
			g = 6
	else:
		g = guard_decide(f, flags, m.u16(rec + 0x34))
		if g == 0:
			if guard and ((crouch == 0 and flags & 8 != 0) or (crouch != 0 and flags & 0x10 != 0)):
				g = 1
			elif crouch2 == 0:
				if flags & 1 != 0:
					g = 4
			elif flags & 2 != 0:
				g = 4
	if g == 0:
		return [0, clash]
	var code := 0
	var n := m.s32(f + COUNT)
	if mask & THROW_MASK != 0 and (not guard or crouch != 0) and g != 6 and ((g >= 4 and g < 7) or g == 7):
		for k in mini(n, 0x12) + 1:
			if m.u64(f + CONTACTS + 8 * k) & mask & THROW_MASK != 0:
				m.w32(f + THROW_ID, m.u32(o + 0x3b74))
				code = g
	var set := false
	for i in maxi(n, 0):
		var c := m.u64(f + CONTACTS + 8 * i)
		var hit := c & mask & BODY_MASK
		if i < LAYER_BODY:
			if hit != 0:
				m.w32(f + THROW_ID, -1)
				code = g
				match g:
					1:
						if not set:
							var draw := false
							var miss := false
							if m.s16(o + 0x3bb8) < 4 and m.s16(o + 0x3a80) == 0 and (not BattleRules.any(vm) or not vm.rule_on(f, 0x36)):
								draw = true
								miss = vm.rng.mrg_float() >= m.f32(m.u32(o + 0x26ec) + 0x3c)     # FUN_00155298
							if miss:
								m.w8(f + CODES + i, 2)
							else:
								m.w8(f + CODES + i, 3)
								m.w16(f + 0x3a56, 1)
								if draw:
									vm.set_flag(o, 0x53, 1, 4)
									WeaponEffects.event(m, o, 0xc)
							set = true
					4, 5, 6, 7:
						m.w8(f + CODES + i, 1)
					0xb:
						if not set:
							m.w8(f + CODES + i, 6)
							set = true
					0x12:
						m.w8(f + CODES + i, 9)
		else:
			if i != LAYER_BODY and not guard and code == 0 and c & 0x500000 != 0 and not set:
				m.w8(f + CODES + i, 5)
				set = true
			if hit != 0 and clash == 1:
				clash = 2
		if code != 0:
			m.wf(f + 0x3a8c, m.f32(o + 0x3a88))
	return [code, clash]


## The pass's end (0x1da9a8 ..): a throw contact makes a clash 3; the clash codes 8 / 9 and the result +0x3ac8.
func _finish(f: int, code: int, clash: int, thrown: int) -> void:
	if m.s32(f + THROW_ID) != -1:
		m.w32(f + 0x3a64, 0)
		clash = 3
	if code == 0 and thrown != 0 and clash == 1:
		clash = 2
	if clash == 1:
		if code == 4:
			m.w32(f + 0x3a64, 5)
			code = 9
			m.w8(f + 0x3bd8, 4)                          # FUN_001d9810
	elif clash == 0:
		if code == 4 and m.u16(f + 0x2586) == 0xf:
			code = 9
			m.w32(f + 0x3a64, 5)
	elif clash == 2:
		code = 8
		m.w8(f + 0x3bd8, 4)
	if code == 0:
		code = 0xf if m.s16(f + 0x494) != -1 else 0
	m.w32(f + RESULT, code)


## sc3_guard_decide (0x1d9838): the guard class of the defender's guard stance +0x258c against the attack's flags (bits 1
## high, 2 mid, 8 low, 0x10 special, 0x100 unblockable; 0x81 / 0xc1 throws) and height: 0xb (stances up to 0x56), 0xc (up to
## 0x74), 0x12 (above), 0 when the stance does not guard it.  The guard windows of the attacker (+0x3baa / +0x3bae high,
## +0x3bac / +0x3bb0 low, +0x3b8a / +0x3b8e / +0x3b8c / +0x3b90) gate some stances.
func guard_decide(f: int, flags: int, height: int) -> int:
	var o := m.u32(f + MotionVM.F_OPP)
	var stance := m.u16(f + 0x258c)
	var throw := flags == 0x81 or flags == 0xc1
	var opp_flag := m.u8(o + 0x23bb) != 0
	if stance == 0 or flags & 0x100 != 0:
		return 0
	var nt := not throw or opp_flag                     # !bVar4 || bVar3
	var tb := throw and opp_flag                        # bVar4 && bVar3 (its negation is !bVar4 || !bVar3)
	if nt and flags & 0x18 == 0 and not stance in [0x1d, 0x22, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e,
			0x2f, 0x30, 0x41, 0x46]:
		return 0
	var cls := 0xb if stance <= 0x56 else (0xc if stance <= 0x74 else 0x12)
	var hi := m.s16(o + 0x3baa) < 0 and m.s16(o + 0x3bae) < 0      # no high window
	var lo := m.s16(o + 0x3bac) < 0 and m.s16(o + 0x3bb0) < 0      # no low window
	match stance:
		1, 0x31, 0x3b:
			return 0 if flags & 0xb != 9 and nt else cls
		2, 0xf, 0x14, 0x15, 0x19, 0x1a, 0x1b, 0x1c, 0x32, 0x3a, 0x3d, 0x3e, 0x3f, 0x40:
			return 0 if flags & 8 == 0 and nt else cls
		3, 0x33, 0x68:
			return 0 if (flags & 1 == 0 or flags & 0x18 == 0) and nt else cls
		4, 0x34, 0x3c, 0x5a, 100, 0x77, 0x26:
			return cls if flags & 0xb == 0xb else 0
		5, 0x1e, 0x1f, 0x20, 0x21, 0x35, 0x42, 0x43, 0x44, 0x45, 0x5b, 0x62:
			return cls if flags & 2 != 0 and flags & 0x18 != 0 else 0
		6, 0x36, 0x5c, 0x65, 0x78, 0x27:
			return cls if flags & 0x18 == 0x10 or flags & 0x5b == 0x1b else 0
		7, 0x17, 0x37:
			return 0 if hi and nt else cls
		8, 0x18, 0x38:
			return 0 if lo and nt else cls
		9, 0x39:
			return 0 if m.s16(o + 0x3b8e) < 0 and m.s16(o + 0x3b90) < 0 and nt else cls
		10, 0x16:
			return 0 if (flags & 0xb != 9 or hi) and nt else cls
		0xb:
			return cls if flags & 0xb == 0xb and not hi else 0
		0xc:
			return cls if (flags & 0x18 == 0x10 or flags & 0x5b == 0x1b) and not hi else 0
		0xd, 0x10:
			return 0 if (flags & 8 == 0 or hi) and nt else cls
		0xe, 0x11:
			return cls if flags & 2 != 0 and flags & 0x18 != 0 and not hi else 0
		0x12:
			return 0 if (flags & 8 == 0 or lo) and nt else cls
		0x13:
			if flags & 2 == 0 or flags & 0x18 == 0:
				return 0
			return 0 if m.s16(o + 0x3bac) < 0 and m.s16(o + 0x3bb0) < 0 else cls
		0x1d, 0x30, 0x41:
			if flags & 8 == 0 and nt and not tb:
				return cls if flags & 0x59 == 0x41 else 0
			return cls
		0x22, 0x46:
			if flags & 2 == 0 or flags & 0x18 == 0:
				return cls if flags & 0x1a == 2 else 0
			return cls
		0x23, 0x47:
			return 0 if m.s16(o + 0x3baa) < 0 and nt else cls
		0x24, 0x48:
			return 0 if m.s16(o + 0x3bac) < 0 and nt else cls
		0x25:
			return 0 if flags & 0xb != 9 and nt and not tb else cls
		0x28:
			if (flags & 1 == 0 or flags & 0x18 == 0) and nt and not tb:
				return cls if flags & 0x59 != 0x41 and flags & 0x1a == 2 else (cls if flags & 0x59 == 0x41 else 0)
			return cls
		0x29:
			if (flags & 8 == 0 or hi) and nt and not tb:
				return 0 if flags & 0x59 != 0x41 or hi else cls
			return cls
		0x2a:
			if (flags & 2 == 0 or flags & 0x18 == 0 or hi) and not tb:
				return 0 if flags & 0x1a != 2 or (m.s16(o + 0x3b8a) < 0 and m.s16(o + 0x3b8e) < 0) else cls
			return cls
		0x2b:
			if hi and nt and not tb:
				if flags & 0x18 != 0 or flags & 3 == 0 or (m.s16(o + 0x3b8a) < 0 and m.s16(o + 0x3b8e) < 0):
					return 0
			return cls
		0x2c:
			if lo and nt and not tb:
				if flags & 0x18 != 0 or flags & 3 == 0 or (m.s16(o + 0x3b8c) < 0 and m.s16(o + 0x3b90) < 0):
					return 0
			return cls
		0x2d:
			return 0 if m.s16(o + 0x3b8e) < 0 and m.s16(o + 0x3b90) < 0 and nt and not tb else cls
		0x2e:
			if m.s16(o + 0x3baa) < 0 and nt and not tb:
				if flags & 0x18 != 0 or flags & 3 == 0 or m.s16(o + 0x3b8a) < 0:
					return 0
			return cls
		0x2f:
			if m.s16(o + 0x3bac) < 0 and nt and not tb:
				if flags & 0x18 != 0 or flags & 3 == 0 or m.s16(o + 0x3b8c) < 0:
					return 0
			return cls
		0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x4f, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73, 0x74:
			return cls
		0x57, 99, 0x76:
			return cls if flags & 0xb == 9 else 0
		0x58, 0x61, 0x75:
			return cls if flags & 8 != 0 else 0
		0x59:
			return cls if flags & 1 != 0 and flags & 0x18 != 0 else 0
		0x5d:
			return 0 if hi else cls
		0x5e:
			return 0 if lo else cls
		0x5f:
			return cls if m.s32(o + 0x3b68) == 3 else 0
		0x60:
			if flags & 8 == 0:
				return 0
			return cls if height & 0x10 != 0 else 0
		0x66:
			return 0 if m.s16(o + 0x3baa) < 0 else cls
		0x67:
			return 0 if m.s16(o + 0x3bac) < 0 else cls
	return 0
