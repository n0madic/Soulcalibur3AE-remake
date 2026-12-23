extends SceneTree
## Tests of remake/engine/legend.gd and battle_rules.gd (Legend, BattleRules; docs/04 2.2.2 "The Legend record" and "The stats
## in a bout", docs/formats/stage-geometry.md 6, docs/09 4).
##
##   godot --headless --path remake --script res://tests/test_legend.gd
##
## Needs no assets.  Checks: the level formula against the documented E(2) / E(50) and the default table's level 50; the skill
## values against the documented examples (the default table's Legends, all stats 100, a run's start, the two-stat minimums, the
## interpolation, the stat range); the round set-up's masks, ability fields and the Regeneration / Poison rules on the right
## sides, again on the next round and with the human on P2; the Legend bout (Bout.legend: game mode 0x1b, one round, the
## 50-second clock, the maximum life from the Life skill, the round set-up now and again at the next round); the rule store's lookups, the slots' side bits and the game's rule-0
## quirk; the life update's rate and puffs from the rules; queries 0x77 / 0x78 on the 4-byte rule words (regression: the port
## read bytes at side x 99 + id, so a set rule read as off).  SC3_B03_IMAGE (work/ghidra/b03/sc3game_B03.bin) also compares
## the ported tables with the B03 image.

const IMAGE_BASE := 0x100000
const DEFAULT_STATS := [17, 16, 16, 16]          # the default table's Legends (B03 0x4d8eb0): STR 17, DEX / VIT / LUC 16
const ALL_100 := [100, 100, 100, 100]
const RUN_START := [1, 1, 1, 1]                  # FUN_002fe588's run record
const FIELD_TOLERANCE := 0.0015                  # the fields are s16 thousandths
const MOTION_IDS := 0x800                        # a bank's id range (MotionVM.record: id & 0x7ff)
const HIT_STEP := -1.0                           # a captured life step below this is a hit, not the rules' rate

var failures := 0


func _initialize() -> void:
	_levels()
	_skills()
	_rules()
	_round_setup()
	_bout()
	_round_life()
	_rule_paths()
	_damage_factors()
	_life()
	_query()
	_image()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _stats(v: Array) -> PackedByteArray:
	return PackedByteArray(v)


func _vm() -> MotionVM:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	m.w32(MotionVM.P1 + MotionVM.F_OPP, MotionVM.P2)
	m.w32(MotionVM.P2 + MotionVM.F_OPP, MotionVM.P1)
	for k in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][k]
		m.w8(f + MotionVM.F_SLOT, k)
		m.w32(f + Legend.ABILITY, f + 0x26f0)
		Legend.reset_block(m, f + 0x26f0)
	return MotionVM.new(m)


func _field(vm: MotionVM, f: int, n: int) -> float:
	return vm.m.f32(vm.m.u32(f + Legend.ABILITY) + Legend.BLOCK_FIELDS + 4 * n)


func _levels() -> void:
	check(Legend.level_exp(1) == 0 and Legend.level_exp(2) == 3503 and Legend.level_exp(50) == 189393,
			"E(2) = 3503, E(50) = 189393 (docs/04): %d, %d" % [Legend.level_exp(2), Legend.level_exp(50)])
	check(Legend.level(0) == 1 and Legend.level(3502) == 1 and Legend.level(3503) == 2, "level 1 below E(2), 2 from it")
	check(Legend.level(189392) == 49 and Legend.level(189393) == 50, "level 50 from E(50)")
	check(Legend.level(189400) == 50 and Legend.level(192000) == 50, "the default table's EXP 189400 .. 192000 is level 50")
	check(Legend.level(100000000) == Legend.LEVEL_MAX, "the level stops at 999")
	# regression: sub.s / mul.s of FUN_002fe810 round toward zero (round-to-nearest gave E(33) = 101200, an EXP 101199 level 32)
	check(Legend.level_exp(33) == 101199 and Legend.level(101199) == 33 and Legend.level(101198) == 32,
			"E(33) = 101199 with the EE's chopped difference and product: %d" % Legend.level_exp(33))
	check(Legend.level(Legend.level_exp(998)) == Legend.LEVEL_MAX and Legend.level(Legend.level_exp(998) - 1) == 997,
			"999 from E(998) on (FUN_002fe7c0 stops at 998)")
	check(Legend.level_points(189393, 1) == 61, "49 levels give trunc(49 x 1.25) = 61 points: %d" % Legend.level_points(189393, 1))


func _skills() -> void:
	var d := _stats(DEFAULT_STATS)
	var want := {Legend.ATTACK: 113, Legend.LIFE: 108, Legend.AUTO_BREAK: 6, Legend.AUTO_THROW_ESCAPE: 8}
	for k in Legend.SKILLS:
		check(Legend.skill_value(k, d) == want.get(k, 0), "default Legend, skill %d: %d (docs/04: Attack 1.13, Life 259.2, Auto-Break 6 %%, Auto-Throw Escape 8 %%)" % [k, Legend.skill_value(k, d)])
	check(Legend.skill_mask(0, d) == (1 << Legend.ATTACK) | (1 << Legend.LIFE) | (1 << Legend.AUTO_BREAK) | (1 << Legend.AUTO_THROW_ESCAPE),
			"default Legend: four skills in the mask")
	var a := _stats(ALL_100)
	var all := {Legend.ATTACK: 160, Legend.LIFE: 150, Legend.AUTO_COUNTER: 35, Legend.COUNTER_PREVENTION: 40, Legend.GUARD_DAMAGE: 30,
			Legend.LIFE_DRAIN: 23, Legend.IMPACT_RECOVERY: 30, Legend.AUTO_BREAK: 35, Legend.AUTO_THROW_ESCAPE: 35,
			Legend.RING_OUT_PREVENTION: 20, Legend.REGENERATION: 18, Legend.POISON: 15}
	for k in Legend.SKILLS:
		check(Legend.skill_value(k, a) == all.get(k, 0), "all stats 100, skill %d: %d (docs/04's examples)" % [k, Legend.skill_value(k, a)])
	var mask := 0
	for k in all:
		mask |= 1 << k
	check(Legend.skill_mask(0, a) == mask, "all stats 100: the twelve skills")
	var r := _stats(RUN_START)
	check(Legend.skill_value(Legend.ATTACK, r) == 100 and Legend.skill_value(Legend.LIFE, r) == 100 and Legend.skill_mask(0, r) == 0,
			"a run's start: Attack and Life 100 (1.0), no skill in the mask")
	check(Legend.skill_value(Legend.AUTO_COUNTER, _stats([1, 100, 100, 100])) == 0, "Auto-Counter needs STR >= 2")
	check(Legend.skill_value(Legend.AUTO_COUNTER, _stats([2, 20, 1, 1])) == 10, "Auto-Counter at STR 2 / DEX 20: the mean 11, 10")
	check(Legend.skill_value(Legend.POISON, _stats([19, 1, 1, 200])) == 0 and Legend.skill_value(Legend.POISON, _stats([20, 1, 1, 120])) == 10
			and Legend.skill_value(Legend.POISON, _stats([60, 1, 1, 60])) == 0, "Poison needs STR and LUC >= 20 and starts at the mean 70")
	check(Legend.skill_value(Legend.RING_OUT_PREVENTION, _stats([1, 1, 10, 29])) == 0, "Ring Out Prevention needs LUC >= 30")
	check(Legend.skill_value(Legend.GUARD_DAMAGE, _stats([1, 55, 1, 1])) == 21, "DEX 55: 20 + trunc(3 / 10 x 5) = 21")
	check(Legend.skill_value(Legend.GUARD_DAMAGE, _stats([1, 49, 1, 1])) == 0, "below DEX 50 the column has none")
	check(Legend.skill_value(Legend.ATTACK, _stats([200, 1, 1, 1])) == 200 and Legend.skill_value(Legend.ATTACK, _stats([0, 1, 1, 1])) == 100
			and Legend.skill_value(Legend.ATTACK, _stats([255, 1, 1, 1])) == 100, "STR 200: the last row; 0 and 255 are out of range")


func _rules() -> void:
	var vm := _vm()
	BattleRules.clear(vm)
	check(not BattleRules.any(vm) and not BattleRules.on(vm, 0, BattleRules.REGEN), "cleared: no rule")
	BattleRules.add(vm, 0.018, 0, BattleRules.REGEN, 1)
	BattleRules.add(vm, 0.015, 2, BattleRules.POISON, 2)
	BattleRules.add(vm, 1.0, 10, 5, 1)                         # past slot 9: ignored
	BattleRules.add(vm, 1.0, 5, 99, 1)                         # id 99: ignored
	BattleRules.rebuild(vm)
	check(BattleRules.any(vm), "a rule set raises DAT_0041a7f4")
	check(BattleRules.on(vm, 0, BattleRules.REGEN) and not BattleRules.on(vm, 1, BattleRules.REGEN), "rule 0x1e on side 0 (bit 1)")
	check(BattleRules.on(vm, 1, BattleRules.POISON) and not BattleRules.on(vm, 0, BattleRules.POISON), "rule 0x1d on side 1 (bit 2)")
	check(is_equal_approx(BattleRules.value(vm, 0, BattleRules.REGEN), 0.018) and is_equal_approx(BattleRules.value(vm, 1, BattleRules.POISON), 0.015),
			"the values by the slots' bits")
	check(vm.gs32(BattleRules.SLOT_MASKS) == 1 | (4 << 16), "occupied: slot 0 on side 0, slot 2 on side 1: %x" % vm.gs32(BattleRules.SLOT_MASKS))
	check(BattleRules.on(vm, 0, 0) and BattleRules.on(vm, 1, 0), "the game's quirk: rule 0 reads on for each side that holds a rule")
	check(vm.gs32(BattleRules.SLOT_IDS + 4 * 5) == 0, "the ignored slots stay empty")
	BattleRules.rebuild(vm, MotionVM.P2, MotionVM.P1)
	check(BattleRules.on(vm, 1, BattleRules.REGEN) and BattleRules.on(vm, 0, BattleRules.POISON), "bit 1 names the first fighter's side (P2 here)")
	# the camera's zoom-out rules 71 / 79 (BoutCamera.RULE_FAR1 / 2) read the words the port took for cabinet input bits
	BattleRules.add(vm, 1.0, 3, BoutCamera.RULE_FAR1, 2)
	BattleRules.rebuild(vm)
	check(BattleRules.on_mem(vm.m, 1, BoutCamera.RULE_FAR1) and not BattleRules.on_mem(vm.m, 0, BoutCamera.RULE_FAR1)
			and vm.gs32(0x46627c) == 8 and vm.gs32(BattleRules.SLOT_MASKS) >> 16 & 8 != 0,
			"rule 71 on side 1: word 0x46627c holds slot 3's bit (the camera's old PAD_FAR1[1])")
	check(not BattleRules.on_mem(EeMem.new(), 0, BoutCamera.RULE_FAR2), "no rule table in the memory: off")
	BattleRules.clear(vm)
	check(not BattleRules.any(vm) and not BattleRules.on(vm, 0, BattleRules.REGEN) and not BattleRules.on(vm, 1, 0), "cleared again")


func _round_setup() -> void:
	var vm := _vm()
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var stats := [_stats(ALL_100), _stats(DEFAULT_STATS)]
	vm.m.wf(vm.m.u32(p2 + Legend.ABILITY) + 0x30, 0.5)                     # a stale field: the set-up resets the block
	Legend.round_setup(vm, p1, p2, stats)
	var human := {0: 1.6, 6: 0.35, 7: 0.40, 3: 0.30, 2: 0.23, 0xb: 0.30, 0xc: 0.35, 0xd: 0.35, 0xe: 0.20,
			1: 1.0, 4: 1.0, 5: 1.0, 9: 0.0, 0xa: 0.0, 0xf: 0.0, 0x10: 0.0}
	for n in human:
		check(absf(_field(vm, p1, n) - human[n]) < FIELD_TOLERANCE, "human (all 100), field %d: %f, want %f" % [n, _field(vm, p1, n), human[n]])
	var computer := {0: 1.13, 0xc: 0.06, 0xd: 0.08, 6: 0.0, 7: 0.0, 3: 0.0, 2: 0.0, 0xe: 0.0, 9: 0.0, 1: 1.0}
	for n in computer:
		check(absf(_field(vm, p2, n) - computer[n]) < FIELD_TOLERANCE, "computer (default), field %d: %f, want %f" % [n, _field(vm, p2, n), computer[n]])
	check(_field(vm, p1, 0) == StageAnim.chop(1600.0 * Legend.THOUSANDTH), "the field is the s16 1600 x 0.001 (FUN_001ff530): %.9f" % _field(vm, p1, 0))
	check(vm.gs32(Legend.G_MASKS) == Legend.skill_mask(0, stats[0]) and vm.gs32(Legend.G_MASKS + Legend.MASK_STEP) == Legend.skill_mask(0, stats[1]),
			"the two masks in DAT_0054101c / 0x541024")
	check(BattleRules.on(vm, 0, BattleRules.REGEN) and not BattleRules.on(vm, 1, BattleRules.REGEN), "the human's Regeneration on its own side")
	check(BattleRules.on(vm, 1, BattleRules.POISON) and not BattleRules.on(vm, 0, BattleRules.POISON), "the human's Poison on the computer's side")
	check(absf(BattleRules.value(vm, 0, BattleRules.REGEN) - 0.018) < 1e-6 and absf(BattleRules.value(vm, 1, BattleRules.POISON) - 0.015) < 1e-6,
			"Regeneration 0.018, Poison 0.015 a frame")
	check(vm.gs32(BattleRules.SLOT_IDS) == BattleRules.REGEN and vm.gs32(BattleRules.SLOT_IDS + 8) == BattleRules.POISON,
			"the human's rules in slots 0 and 2")
	# the next round: the same blocks and rules, nothing left over
	vm.m.wf(vm.m.u32(p2 + Legend.ABILITY) + 0x30, 0.5)
	Legend.round_setup(vm, p1, p2, stats)
	check(_field(vm, p2, 9) == 0.0 and absf(_field(vm, p2, 0) - 1.13) < FIELD_TOLERANCE, "the next round resets the block before the skills")
	check(vm.gs32(BattleRules.SLOT_MASKS) == 1 | (4 << 16), "the next round: the same two slots")
	# the human on P2
	var vm2 := _vm()
	Legend.round_setup(vm2, p2, p1, stats)
	check(absf(_field(vm2, p2, 0) - 1.6) < FIELD_TOLERANCE and absf(_field(vm2, p1, 0) - 1.13) < FIELD_TOLERANCE, "the human's block is P2's")
	check(BattleRules.on(vm2, 1, BattleRules.REGEN) and BattleRules.on(vm2, 0, BattleRules.POISON), "the rules follow the human to side 1")


## A KH11 table of MOTION_IDS records without scripts (+0x38 = -1): the round's stance starts find a record and run nothing.
func _empty_kh11() -> Dictionary:
	var table := PackedByteArray()
	table.resize(MotionVM.KH11_RECORDS + MOTION_IDS * MotionVM.RECORD_SIZE)
	for i in MOTION_IDS:
		table.encode_s32(MotionVM.KH11_RECORDS + i * MotionVM.RECORD_SIZE + 0x38, -1)
	return {"table": Marshalls.raw_to_base64(table)}


## Bout.legend (FUN_001a0828's mode 0x1b, FUN_00300900, FUN_001b1128) on a bout without assets.
func _bout() -> void:
	var bout := Bout.new()
	var kh11 := _empty_kh11()
	bout.add(kh11, Vector3(-1.2, 0, 0), 0.25)
	bout.add(kh11, Vector3(1.2, 0, 0), 0.75)
	var m := bout.m
	var vm := bout.vm
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var stats := [_stats(ALL_100), _stats(DEFAULT_STATS)]
	bout.legend(stats)
	check(vm.gs16(HitReact.G_MODE_ID) == Legend.MODE, "game mode 0x1b")
	check(m.s32(p1 + RoundFlow.NEEDED) == 1 and m.s32(p2 + RoundFlow.NEEDED) == 1, "one round to win")
	check(vm.gs32(RoundFlow.G_LIMIT) == 50 and bout.round.seconds() == 50, "the 50-second clock (%d)" % bout.round.seconds())
	check(m.f32(p1 + AttractDirector.MAX_LIFE) == 360.0 and m.f32(p1 + AttractDirector.DAMAGE_SCALE) == EeMem.f(240.0 / 360.0)
			and m.f32(p1 + AttractDirector.LIFE_PER_UNIT) == 1.5, "the human (VIT 100, Life 150): maximum 360, scale 2/3")
	# regression: the products of FUN_00300340 round toward zero (round-to-nearest gave 259.20001 and a start life of 240.0)
	var want_max := StageAnim.chop(EeMem.f(1.08) * 240.0)
	check(want_max < 259.2 and m.f32(p2 + AttractDirector.MAX_LIFE) == want_max
			and m.f32(p2 + AttractDirector.LIFE_PER_UNIT) == EeMem.f(want_max / 240.0),
			"the computer (VIT 16, Life 108): maximum 259.19998 (%.6f)" % m.f32(p2 + AttractDirector.MAX_LIFE))
	var want_start := StageAnim.chop(want_max * m.f32(p2 + AttractDirector.DAMAGE_SCALE))
	check(want_start < 240.0 and m.f32(p2 + RoundFlow.LIFE_START) == want_start and m.f32(p2 + RoundFlow.LIFE) == want_start,
			"its start life chopped below 240: %.6f" % m.f32(p2 + RoundFlow.LIFE_START))
	check(m.f32(p1 + RoundFlow.LIFE) == 240.0 and m.f32(p1 + RoundFlow.LIFE_START) == 240.0, "the human: full life 240")
	for f in [p1, p2]:
		check(m.f32(f + 0x3a18) == 0.0, "the bar empty (0x%x)" % f)
	check(BattleRules.any(vm) and BattleRules.on(vm, 0, BattleRules.REGEN) and BattleRules.on(vm, 1, BattleRules.POISON),
			"the round set-up ran: the human's Regeneration and Poison")
	check(absf(_field(vm, p1, 0) - 1.6) < FIELD_TOLERANCE, "the human's Attack field")
	# the next round (a draw: no winner) runs the set-up again through RoundFlow.on_round
	BattleRules.clear(vm)
	m.wf(m.u32(p1 + Legend.ABILITY) + Legend.BLOCK_FIELDS, 1.0)
	m.w32(MotionVM.g(RoundFlow.G_PHASE), 5)
	m.w8(MotionVM.g(RoundFlow.G_WINNER), -1)
	m.w32(MotionVM.g(RoundFlow.G_HOLD), RoundFlow.NEXT_DRAW)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), RoundFlow.NEXT_DRAW)
	vm.m.w32(MotionVM.g(RoundFlow.G_ROUND), 2)            # (the decision counts the round)
	bout.round.next_round()
	bout.round.step()                                     # phase 10's end, phase 1's frame 0
	check(vm.gs16(RoundFlow.G_ROUND_SHOWN) == 2 and bout.round.phase() == 1, "the next round starts")
	check(BattleRules.on(vm, 0, BattleRules.REGEN) and absf(_field(vm, p1, 0) - 1.6) < FIELD_TOLERANCE, "the next round's set-up")
	check(bout.round.seconds() == 50, "the next round's clock at 50")
	check(m.f32(p1 + RoundFlow.LIFE) == 240.0 and m.f32(p1 + RoundFlow.LIFE_START) == 240.0 and m.f32(p1 + RoundFlow.BAR) == 0.0,
			"the next round starts at the start life 240, not 240 x scale (FUN_001b13a8): %.3f" % m.f32(p1 + RoundFlow.LIFE))
	# the human on P2
	var b2 := Bout.new()
	b2.add(kh11, Vector3(-1.2, 0, 0), 0.25)
	b2.add(kh11, Vector3(1.2, 0, 0), 0.75)
	b2.legend(stats, 1)
	check(b2.m.f32(p2 + AttractDirector.MAX_LIFE) == 360.0 and b2.m.f32(p1 + AttractDirector.MAX_LIFE) == want_max,
			"the human's maximum on P2")
	check(BattleRules.on(b2.vm, 1, BattleRules.REGEN) and BattleRules.on(b2.vm, 0, BattleRules.POISON), "the rules follow the human")
	bout.dispose()
	b2.dispose()


## RoundFlow.round_life (FUN_001b13a8's modes) on a bare memory: start life 200, scale 2/3.
func _round_life() -> void:
	for mode in [9, RoundFlow.MODE_NO_CLOCK, RoundFlow.MODE_KEEP_LIFE, RoundFlow.MODE_MISSION]:
		var vm := _vm()
		var round := RoundFlow.new(vm)
		var m := vm.m
		var p1 := MotionVM.P1
		var p2 := MotionVM.P2
		m.w16(MotionVM.g(HitReact.G_MODE_ID), mode)
		for f in [p1, p2]:
			m.wf(f + AttractDirector.DAMAGE_SCALE, EeMem.f(240.0 / 360.0))
			m.wf(f + RoundFlow.LIFE_START, 200.0)
			m.wf(f + RoundFlow.LIFE, 17.0)
			m.wf(f + RoundFlow.BAR, 17.0)
			m.wf(f + 0x4198, 3.0)
			m.w16(f + RoundFlow.WINS, 1)
		m.w8(p1 + 0x22c6, 1)
		round.round_life(p1)
		var life := m.f32(p1 + RoundFlow.LIFE)
		var bar := m.f32(p1 + RoundFlow.BAR)
		match mode:
			9:
				check(life == 200.0 and bar == 0.0 and m.f32(p1 + 0x4198) == 0.0, "mode 9: the start life, the bar empty")
			RoundFlow.MODE_NO_CLOCK:
				check(life == 200.0 and bar == 160.0 and m.s16(p1 + RoundFlow.WINS) == 0 and m.s16(p2 + RoundFlow.WINS) == 0,
						"mode 8: the bar at 240 x scale, both fighters' wins cleared")
			RoundFlow.MODE_KEEP_LIFE:
				check(life == 17.0 and bar == 17.0 and m.f32(p1 + RoundFlow.LIFE_START) == 17.0, "mode 0xf: the life kept")
			RoundFlow.MODE_MISSION:
				check(life == 0.0 and bar == 0.0, "mode 0x12: the computer's life from the (unmapped) MODE DATA record")
				round.round_life(p2)
				check(m.f32(p2 + RoundFlow.LIFE) == 200.0 and m.f32(p2 + RoundFlow.BAR) == 0.0, "mode 0x12: the human's bar only after a won round")


## The fighters' readers of the rules under the Legend skills (FUN_001e4ca8's expression) and a console-only rule (0x59).
func _rule_paths() -> void:
	var vm := _vm()
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	vm.m.w32(MotionVM.g(0x41ad08), 8)                  # the battle scene
	var face := FaceCtl.new(vm, [])
	var plain := [face.state_expression(p1), face.state_expression(p2)]
	Legend.round_setup(vm, p1, p2, [_stats(ALL_100), _stats(DEFAULT_STATS)])
	check(face.state_expression(p1) == 2 and face.state_expression(p2) == 3 and plain == [1, 1],
			"the faces: Regeneration 2 on the human, Poison 3 on the computer (FUN_001d5080 / FUN_001d50c8), 1 without rules")
	var react := HitReact.new(vm)
	for rule in [false, true]:
		vm.m.wf(p1 + 0x3a20, 30.0)
		vm.m.wf(p1 + 0x3a24, 30.0)
		vm.m.wf(p1 + 0x3a2c, 0.0)
		if rule:
			BattleRules.add(vm, 1.0, 5, BattleRules.POOL_FULL, 1)
			BattleRules.rebuild(vm, p1, p2)
		react.damage_pool(p1, 100)
		check(vm.m.f32(p1 + 0x3a2c) == (HitReact.HEAVY_DAMAGE_POOL if rule else 30.0),
				"the damage pool deals %s (rule 0x59 %s)" % [vm.m.f32(p1 + 0x3a2c), rule])
	# regression: rule 0x11's push product rounds toward zero (mul.s); 1.3499999 x 1.2 is 1.62 to the nearest, 1.6199999 chopped
	const KO_PUSH := 1.3499999
	check(react.heavy_push(p1, KO_PUSH) == KO_PUSH, "no rule 0x11: the push as it is")
	BattleRules.add(vm, 1.2, 6, BattleRules.HEAVY_PUSH, 1)
	BattleRules.rebuild(vm, p1, p2)
	var push := react.heavy_push(p1, KO_PUSH)
	var exact := EeMem.f(KO_PUSH) * EeMem.f(1.2)       # two singles: the double product is exact
	check(push == StageAnim.chop(exact) and push != EeMem.f(exact),
			"rule 0x11 at 1.2: the heavy hit's push %.9f, chopped (not round-to-nearest)" % push)


## FUN_001d5670 [FUN_001d5648] and FUN_001a1eb0 [FUN_001a1ef0] (regression: both were logged as port gaps and left the damage
## as it was): the rule damage factor of the hits and throws, and the clock factor of the ability bit 0x80000 (Legend skill 0x12).
func _damage_factors() -> void:
	var vm := _vm()
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	BattleRules.clear(vm, p1, p2)
	BattleRules.add(vm, 1.0, 0, 0x1d, 0x40)                  # the arcade's two rules: no factor
	BattleRules.add(vm, 1.0, 1, 0x1e, 0x40)
	BattleRules.rebuild(vm, p1, p2)
	check(BattleRules.damage_factor(vm, p1) == 1.0 and BattleRules.damage_factor(vm, p2) == 1.0, "the arcade's rules 0x1d / 0x1e: 1")
	BattleRules.add(vm, 1.5, 2, BattleRules.OWN_FACTOR, 1)
	BattleRules.rebuild(vm, p1, p2)
	check(BattleRules.damage_factor(vm, p1) == 1.5 and BattleRules.damage_factor(vm, p2) == 1.0, "rule 0x3c on the first side: 1.5")
	BattleRules.add(vm, 2.0, 3, BattleRules.TAKEN_FACTOR, 2)
	BattleRules.rebuild(vm, p1, p2)
	check(BattleRules.damage_factor(vm, p1) == 3.0, "the opponent's rule 0x44 multiplies it: 3")
	vm.m.wf(p2 + RoundFlow.LIFE, 120.0)
	BattleRules.add(vm, 3.0, 4, BattleRules.LOST_LIFE_FACTOR, 2)
	BattleRules.rebuild(vm, p1, p2)
	check(BattleRules.damage_factor(vm, p1) == 6.0, "the opponent's rule 0x3d at half life: x (1 + 2 x 0.5) = 6, %f"
			% BattleRules.damage_factor(vm, p1))
	BattleRules.add(vm, 0.5, 5, BattleRules.AIRBORNE_FACTOR, 1)
	BattleRules.rebuild(vm, p1, p2)
	check(BattleRules.damage_factor(vm, p1) == EeMem.f(0.01), "rule 0x1f without the bytes +0x2390 / +0x2374: the single 0.01")
	vm.m.w8(p1 + 0x2390, 1)
	check(BattleRules.damage_factor(vm, p1) == 3.0, "rule 0x1f with +0x2390: x 0.5 = 3")
	BattleRules.add(vm, 1.0, 6, BattleRules.STUN_SCRIPT, 1)
	BattleRules.rebuild(vm, p1, p2)
	vm.m.w16(p1 + 0x25b8, 3)
	check(BattleRules.damage_factor(vm, p1) == 0.0, "rule 0x4b in hit state 3: 0")
	for c in [[50, 25, 1.5], [50, 50, 1.0], [50, 0, 2.0], [-1, 10, 1.5]]:
		vm.m.w32(MotionVM.g(RoundFlow.G_LIMIT), c[0])
		vm.m.w32(MotionVM.g(RoundFlow.G_SECONDS), c[1])
		check(HitReact.clock_factor(vm) == c[2], "the clock factor at %d of %d seconds: %f" % [c[1], c[0], HitReact.clock_factor(vm)])


func _life() -> void:
	var vm := _vm()
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	Legend.round_setup(vm, p1, p2, [_stats(ALL_100), _stats(DEFAULT_STATS)])
	vm.m.w32(MotionVM.g(BattleRules.G_FRAMES), 1)
	var puffs := []
	var puff := func(f: int, scale: float, set: int, time: int, kind: int, colour: int) -> void: puffs.append([f, scale, set, time, kind, colour])
	check(absf(BattleRules.life_rate(vm, p1, puff) - 0.018) < 1e-6 and absf(BattleRules.life_rate(vm, p2, puff) + 0.015) < 1e-6,
			"the rate: +0.018 on the human (Regeneration), -0.015 on the computer (Poison)")
	check(puffs.is_empty(), "no puff on frame 1")
	vm.m.w32(MotionVM.g(BattleRules.G_FRAMES), 21)
	BattleRules.life_rate(vm, p1, puff)
	BattleRules.life_rate(vm, p2, puff)
	check(puffs.size() == 2, "frame 21: one puff each (every 7th frame, every 3rd)")
	if puffs.size() == 2:
		check(puffs[0][0] == p1 and puffs[0][4] == 3 and BattleRules.PUFF_SETS_B.has(puffs[0][2]) and BattleRules.PUFF_COLOURS_B.has(puffs[0][5])
				and puffs[0][3] == 7 and is_equal_approx(puffs[0][1], 0.1), "Regeneration's puff: kind 3, 7 frames, scale 0.1: %s" % [puffs[0]])
		check(puffs[1][0] == p2 and puffs[1][4] == 10 and puffs[1][5] == 0x90 and BattleRules.PUFF_SETS_A.has(puffs[1][2]),
				"Poison's puff: kind 10, colour 0x90: %s" % [puffs[1]])
	# the life update in the fight phase
	vm.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	vm.m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	var hr := HitReact.new(vm)
	for f in [p1, p2]:
		vm.m.wf(f + 0x3a04, 1.0)
		vm.m.wf(f + 0x3a0c, 100.0)
		vm.m.wf(f + 0x3a18, 100.0)
		vm.m.w32(f + 0x3a1c, 0)
		hr.life_update(f)
	check(vm.m.f32(p1 + 0x3a0c) == EeMem.f(100.0 + EeMem.f(0.018)) and vm.m.u32(p1 + 0x3a1c) & 0x40 != 0,
			"the life update adds the rate x +0x3a04 and sets bit 6: %f" % vm.m.f32(p1 + 0x3a0c))
	check(absf(vm.m.f32(p2 + 0x3a0c) - 99.985) < 1e-4, "Poison takes 0.015: %f" % vm.m.f32(p2 + 0x3a0c))
	BattleRules.clear(vm, p1, p2)
	vm.m.wf(p1 + 0x3a0c, 100.0)
	vm.m.w32(p1 + 0x3a1c, 0)
	hr.life_update(p1)
	check(vm.m.f32(p1 + 0x3a0c) == 100.0 and vm.m.u32(p1 + 0x3a1c) & 0x40 == 0, "no rule: the life stays")
	# regression: a side under both rules (the computer's own Regeneration 0.002, the human's Poison 0.013) sums them with the
	# EE's rounding toward zero; round-to-nearest gave -0.0109999999 instead of -0.0109999990
	var regen := EeMem.f(EeMem.f(2.0 / 100.0) / 10.0)
	var poison := EeMem.f(EeMem.f(13.0 / 100.0) / 10.0)
	BattleRules.add(vm, regen, 1, BattleRules.REGEN, 1)
	BattleRules.add(vm, poison, 2, BattleRules.POISON, 1)
	BattleRules.rebuild(vm, p1, p2)
	var both := BattleRules.life_rate(vm, p1)
	check(both == StageAnim.chop_add(-poison, regen) and both != EeMem.f(regen - poison),
			"Regeneration and Poison on one side: %.12f, chopped %.12f" % [both, StageAnim.chop_add(-poison, regen)])
	check(vm.unknown.is_empty(), "no port gap logged: %s" % [vm.unknown.keys()])


## Regression: queries 0x77 / 0x78 read the rule table's 4-byte words (B03 0x18e358: (&DAT_004659d4)[side * 99 + id]).
func _query() -> void:
	var vm := _vm()
	var p1 := MotionVM.P1
	check(MotionQuery.query(vm, p1, 2, PackedInt32Array([0x77, BattleRules.REGEN])) == 0, "no rule set: 0")
	Legend.round_setup(vm, p1, MotionVM.P2, [_stats(ALL_100), _stats(DEFAULT_STATS)])
	check(MotionQuery.query(vm, p1, 2, PackedInt32Array([0x77, BattleRules.REGEN])) == 1, "0x77: Regeneration on the fighter's side")
	check(MotionQuery.query(vm, p1, 2, PackedInt32Array([0x77, BattleRules.POISON])) == 0, "0x77: no Poison on the fighter's side")
	check(MotionQuery.query(vm, p1, 2, PackedInt32Array([0x78, BattleRules.POISON])) == 1, "0x78: Poison on the opponent's side")
	check(MotionQuery.query(vm, MotionVM.P2, 2, PackedInt32Array([0x77, BattleRules.POISON])) == 1, "0x77 from the computer: its Poison")


func _image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path.is_empty():
		print("Legend table check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	if img.is_empty():
		check(false, "SC3_B03_IMAGE unreadable: " + path)
		return
	var at := func(a10: int) -> int: return a10 + MotionVM.SHIFT - IMAGE_BASE
	var ok := true
	for r in Legend.SKILL_TABLE.size():
		for c in 12:
			ok = ok and img[at.call(Legend.SKILL_TABLE_AT) + 12 * r + c] == Legend.SKILL_TABLE[r][c]
	check(ok, "the skill table equals B03 0x4828e0")
	for e in [[0x4d98e8, Legend.GROUP_DEX], [0x4d98f0, Legend.GROUP_LUC], [0x4d98f8, Legend.GROUP_ALL]]:
		var got := []
		for i in e[1].size():
			got.append(img[at.call(e[0]) + i])
		check(got == e[1], "the mask list at A10 0x%x: %s" % [e[0], got])
	for e in [[0x4c4a08, BattleRules.PUFF_SETS_A], [0x4c4a20, BattleRules.PUFF_SETS_B], [0x4c4a30, BattleRules.PUFF_COLOURS_B]]:
		var got := []
		for i in e[1].size():
			got.append(img.decode_s16(at.call(e[0]) + 2 * i))
		check(got == e[1], "the puff table at A10 0x%x: %s" % [e[0], got])


## A Legend bout of the game (SC3_LEGEND_CAPTURE = work/captures/legend_rules1.json, a PINE sample of battle 4 with the run
## record set to STR 20 / DEX 1 / VIT 1 / LUC 200, docs/04 2.2.2): the bout and round set-up from the captured stats against
## the game's masks, rule tables, slots, ability blocks and maximum lives, then the life update of the fight phase frame by
## frame against the captured lives.  A step of the capture is the rate (exact), two rates (the PINE batch read the lives
## after the next update), none (before it), or a hit (below HIT_STEP); anything else fails.
func _capture() -> void:
	var path := OS.get_environment("SC3_LEGEND_CAPTURE")
	if path.is_empty():
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		check(false, "SC3_LEGEND_CAPTURE unreadable or not a capture (an absolute path?): " + path)
		return
	var cap: Dictionary = parsed
	var vm := _vm()
	var m := vm.m
	var fs := [MotionVM.P1, MotionVM.P2]
	var stats := [_stats(cap.stats[0]), _stats(cap.stats[1])]
	for k in 2:
		var c: Dictionary = cap.fighters[k]
		m.w8(fs[k] + 0x22c6, int(c.ctl))
		Legend.max_life(vm, fs[k], stats[k])
		for pair in [[0x3a00, "scale"], [0x3a04, "dscale"], [0x3a08, "maxl"], [0x3a10, "start"]]:
			check(m.f32(fs[k] + pair[0]) == EeMem.f(float(c[pair[1]])), "capture: side %d %s %.9f, game %.9f" % [k, pair[1], m.f32(fs[k] + pair[0]), c[pair[1]]])
	Legend.round_setup(vm, fs[0], fs[1], stats)
	for k in 2:
		check(m.u32(MotionVM.g(Legend.G_MASKS + Legend.MASK_STEP * k)) == int(cap.masks[k]),
				"capture: side %d skill mask 0x%x, game 0x%x" % [k, m.u32(MotionVM.g(Legend.G_MASKS + Legend.MASK_STEP * k)), int(cap.masks[k])])
		var block := PackedByteArray()
		for i in Legend.BLOCK_SIZE:
			block.append(m.u8(m.u32(fs[k] + Legend.ABILITY) + i))
		check(block.hex_encode() == str(cap.fighters[k].ability), "capture: side %d ability block\n  port %s\n  game %s" % [k, block.hex_encode(), cap.fighters[k].ability])
	for side in 2:
		for id in BattleRules.IDS:
			var want := int(cap.rules.get("%d:0x%x" % [side, id], 0))
			var got := m.u32(MotionVM.g(BattleRules.RULE_BITS + 4 * (side * BattleRules.IDS + id)))
			check(got == want, "capture: rule word [%d x 99 + 0x%x] %d, game %d" % [side, id, got, want])
	for i in BattleRules.SLOTS:
		check(m.s32(MotionVM.g(BattleRules.SLOT_IDS + 4 * i)) == int(cap.slot_ids[i]) and m.s32(MotionVM.g(BattleRules.SLOT_SIDES + 4 * i)) == int(cap.slot_sides[i])
				and m.f32(MotionVM.g(BattleRules.SLOT_VALUES + 4 * i)) == EeMem.f(float(cap.slot_values[i])), "capture: slot %d" % i)
	check(m.u32(MotionVM.g(BattleRules.SLOT_MASKS)) == int(cap.slot_masks) and vm.gs32(BattleRules.G_ON) == int(cap.on), "capture: slot masks, DAT_0041a7f4")
	for key in cap.values:
		var side := int(str(key).split(":")[0])
		var id := str(key).split(":")[1].hex_to_int()
		check(BattleRules.value(vm, side, id) == EeMem.f(float(cap.values[key])), "capture: value of %s %.9f, game %.9f" % [key, BattleRules.value(vm, side, id), cap.values[key]])
	# the life update, frame by frame
	vm.m.w16(MotionVM.g(HitReact.G_MODE_ID), Legend.MODE)
	vm.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	var hr := HitReact.new(vm)
	var counts := {"rate": 0, "torn": 0, "hit": 0}
	var frames: Array = cap.frames
	for j in range(1, frames.size()):
		var a: Array = frames[j - 1]
		var b: Array = frames[j]
		if int(b[0]) != int(a[0]) + 1 or int(a[1]) != 2 or int(b[1]) != 2:
			continue
		for k in 2:
			var before := EeMem.f(float(a[2 + k]))
			var after := EeMem.f(float(b[2 + k]))
			m.w32(MotionVM.g(BattleRules.G_FRAMES), int(b[0]))
			m.wf(fs[k] + 0x3a0c, before)
			m.wf(fs[k] + 0x3a18, before)
			hr.life_update(fs[k])
			var once := m.f32(fs[k] + 0x3a0c)
			hr.life_update(fs[k])
			var twice := m.f32(fs[k] + 0x3a0c)
			if after == once:
				counts.rate += 1
			elif after == before or after == twice:
				counts.torn += 1
			elif after - before < HIT_STEP:
				counts.hit += 1
			else:
				check(false, "capture: frame %d side %d life %.6f -> %.6f, port %.6f" % [b[0], k, before, after, once])
	check(counts.rate > counts.torn and counts.rate > 0, "capture: the rate on most frames %s" % [counts])
	print("legend capture: ", counts)
