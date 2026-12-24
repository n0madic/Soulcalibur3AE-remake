extends SceneTree
## Tests of remake/engine/battle_stats.gd (BattleStats: FUN_001ddba8, FUN_002fbe50 / FUN_002fb6d0 and the event functions;
## docs/06-combat-logic.md section 12), the places that call it and the block's way through a game's bouts (Bout.set_run /
## run_state, StandardRun, GameFlow), all from the code on bare bouts.  With SC3_STATS_CAPTURE=<tools/motion_capture.py --ai
## captures with the statistics block, comma-separated> the ported FUN_001a3618 and FUN_002fbe50 run on every captured frame
## and give the game's statistics (SC3_STATS_VERBOSE=N prints the first N frames off).
##
##   godot --headless --path remake --script res://tests/test_battle_stats.gd

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const ATTACK := 0x1e00000                  # free memory for an attack record
const CHANNEL := 0x1e01000                 # ... and a motion channel
const HELD := 0x22c4                       # fighter: held (a pause, a hit stop)
## The record words the event functions write as the fight happens (hits .. class frames, then the guards); the rest are
## FUN_002fb6d0's, FUN_002fb430's and the round's, which the check recomputes.
const HOOK_WORDS := [0x00, 0x04, 0x08, 0x0c, 0x10, 0x14, 0x18, 0x60]
## Frame pairs per capture with a frame read before its round start (_read_before_round_start), left out of the check: a new
## bout's first tick in ai_ability2 (one) and ai_ability3 (two frames of it), docs/06 section 12.
const EARLY_KNOWN := {"ai_ability2.json": 1, "ai_ability3.json": 2}
## Frames per capture read while FUN_002fbe50 ran (_read_inside_stats): the counters written, the events not yet.  The check goes on
## from the port's result there, which the game's next frame must confirm.
const LATE_KNOWN := {"ai_cervantes.json": 1, "ai_rare1.json": 2}

var failures := 0


func _initialize() -> void:
	_counters()
	_damage()
	_events()
	_rounds()
	_hooks()
	_carry()
	_flow()
	_tick_order()
	_ability_events()
	_late_unit()
	var paths := OS.get_environment("SC3_STATS_CAPTURE")
	if paths == "":
		print("capture check skipped (SC3_STATS_CAPTURE not set)")
	for p in paths.split(",", false):
		_capture(p)
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A bare bout in the fight phase: the two fighters each other's opponent, battle `n`, round 1.
func _bout(n := 2) -> Bout:
	var b := BoutHarness.new_bout()
	for k in 2:
		var f: int = [P1, P2][k]
		b.m.w32(f + MotionVM.F_OPP, [P2, P1][k])
		b.m.w8(f + MotionVM.F_SLOT, k)
		b.m.w32(f + Legend.ABILITY, f + WeaponEffects.BLOCK)
	b.set_battle(n)
	b.m.w16(MotionVM.g(RoundFlow.G_ROUND_SHOWN), 1)
	_phase(b, 2, 1)
	return b


func _phase(b: Bout, phase: int, time: int) -> void:
	b.m.w32(MotionVM.g(MotionVM.G_PHASE), phase)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), time)


## The word `off` of fighter `f`'s records: record 0, battle `n`'s and the total.
func _words(b: Bout, f: int, off: int, n := 2) -> Array:
	var at := f + BattleStats.RECORDS + off
	return [b.m.u32(at), b.m.u32(at + BattleStats.RECORD_SIZE * n), b.m.u32(f + BattleStats.TOTAL + off)]


func _floats(b: Bout, f: int, off: int, n := 2) -> Array:
	var at := f + BattleStats.RECORDS + off
	return [b.m.f32(at), b.m.f32(at + BattleStats.RECORD_SIZE * n), b.m.f32(f + BattleStats.TOTAL + off)]


func _counters() -> void:
	var b := _bout()
	var vm := b.vm
	BattleStats.hit(vm, P1)
	BattleStats.guarded(vm, P1)
	BattleStats.passed(vm, P1)
	BattleStats.thrown(vm, P1)
	BattleStats.just_impact(vm, P1)
	check(_words(b, P1, BattleStats.R_ACTIONS) == [3, 3, 3], "a hit, a guarded and a passed attack are actions")
	check(_words(b, P1, BattleStats.R_HITS) == [1, 1, 1] and _words(b, P1, BattleStats.R_GUARDED) == [1, 1, 1]
			and _words(b, P1, BattleStats.R_PASSED) == [1, 1, 1], "each in its own word")
	check(_words(b, P2, BattleStats.R_GUARDS) == [1, 1, 1] and _words(b, P2, BattleStats.R_ACTIONS) == [0, 0, 0],
			"the other side's guard, not its action")
	check(_words(b, P1, BattleStats.R_THROWS) == [1, 1, 1] and _words(b, P1, BattleStats.R_JUST) == [1, 1, 1], "throw, just impact")
	b.m.w16(P1 + 0x2588, 0)
	BattleStats.class_frame(vm, P1)
	for k in [1, 4, 5, 7]:
		b.m.w16(P1 + 0x2588, k)
		BattleStats.class_frame(vm, P1)
	check(_words(b, P1, BattleStats.R_FRAMES)[0] == 5 and _words(b, P1, BattleStats.R_CLASSED)[0] == 4, "frames and classed ones")
	check([_words(b, P1, 0x24)[0], _words(b, P1, 0x28)[0], _words(b, P1, 0x2c)[0], _words(b, P1, 0x30)[0]] == [1, 1, 1, 1],
			"the classes 1-3, 6-8, 4 and 5")
	_phase(b, 3, 1)
	BattleStats.hit(vm, P1)
	BattleStats.throw_escape(vm, P1)
	check(_words(b, P1, BattleStats.R_HITS) == [1, 1, 1] and b.m.u32(P1 + BattleStats.MOVE_BITS) == 0, "nothing outside the fight")
	var z := _bout(0)                                  # battle 0: record 0 counts twice, as in the game
	BattleStats.hit(z.vm, P1)
	check(z.m.u32(P1 + BattleStats.RECORDS + BattleStats.R_HITS) == 2, "battle 0 is record 0")


func _damage() -> void:
	var b := _bout()
	var m := b.m
	var vm := b.vm
	BattleStats.dealt(vm, P1, 10.0)
	BattleStats.dealt(vm, P1, 2.0)
	BattleStats.overkill(m, P1, 99.0)
	check(m.f32(P1 + BattleStats.DAMAGE) == 12.0 and m.u32(P1 + BattleStats.DAMAGE_KIND) == BattleStats.KIND_FIGHT,
			"the frame's damage sums; the overkill only starts a frame")
	BattleStats.frame_end(vm, P1, P2)
	check(_floats(b, P1, BattleStats.R_DAMAGE) == [12.0, 12.0, 12.0], "damage dealt")
	check(_floats(b, P2, BattleStats.R_DAMAGE_TAKEN) == [12.0, 12.0, 12.0], "damage taken")
	check(m.u32(P1 + BattleStats.COMBO_HITS) == 1 and m.f32(P1 + BattleStats.COMBO_DAMAGE) == 12.0, "a combo starts")
	var on := BattleStats.E_FIGHT | BattleStats.E_COMBO | BattleStats.E_FIRST_ATTACK
	check(m.u32(P1 + BattleStats.EVENTS) == on and m.u32(P1 + BattleStats.EVENTS_ON) == on,
			"the damage, combo and first attack bits rise")
	# The next hit while the opponent still reels (+0x25cc) joins the combo.
	m.w16(P2 + 0x25cc, 1)
	BattleStats.frame_start(vm, P1, P2)
	check(m.u32(P1 + BattleStats.DAMAGE_KIND) == 0, "FUN_001ddba8 clears the kind")
	BattleStats.dealt(vm, P1, 3.0)
	BattleStats.frame_end(vm, P1, P2)
	check(m.u32(P1 + BattleStats.COMBO_HITS) == 2 and m.f32(P1 + BattleStats.COMBO_DAMAGE) == 15.0, "two hits")
	# It ends when the opponent recovers: the greatest combo of both sides.
	m.w16(P2 + 0x25cc, 0)
	BattleStats.frame_start(vm, P1, P2)
	BattleStats.frame_end(vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS_OFF) & BattleStats.E_COMBO != 0, "the combo ends")
	check(_floats(b, P1, BattleStats.R_COMBO) == [15.0, 15.0, 15.0], "the greatest combo")
	check(_floats(b, P2, BattleStats.R_COMBO_TAKEN) == [15.0, 15.0, 15.0], "and taken")
	BattleStats.dealt(vm, P2, 1.0)                     # the other side's first damage of the round
	BattleStats.frame_end(vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS) & BattleStats.E_FIRST_ATTACK != 0
			and m.u32(P2 + BattleStats.EVENTS) & BattleStats.E_FIRST_ATTACK == 0, "the first attack stays with the first")
	check(_words(b, P1, 0x50) == [1, 1, 1] and _words(b, P2, 0x50) == [0, 0, 0], "counted once")
	m.w32(P2 + BattleStats.DAMAGE_KIND, 0)
	# A hit on a recovered opponent (+0x3a9c bit 0) ends one combo and starts the next in the same frame.
	BattleStats.dealt(vm, P1, 20.0)
	BattleStats.frame_end(vm, P1, P2)
	m.w16(P2 + 0x25cc, 1)
	m.w32(P2 + 0x3a9c, 1)
	BattleStats.frame_start(vm, P1, P2)
	BattleStats.dealt(vm, P1, 4.0)
	BattleStats.frame_end(vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS_ON) & BattleStats.E_RESTART != 0, "the restart bit")
	check(m.f32(P1 + BattleStats.PREV_DAMAGE) == 20.0 and m.u32(P1 + BattleStats.PREV_HITS) == 1, "the combo it ended")
	check(m.f32(P1 + BattleStats.COMBO_DAMAGE) == 4.0 and m.u32(P1 + BattleStats.COMBO_HITS) == 1, "the new one")
	check(_floats(b, P1, BattleStats.R_COMBO) == [20.0, 20.0, 20.0], "the ended combo is the greatest")
	# The overkill adds to its words; a held fighter stops the clear and the count.
	var before: float = _floats(b, P1, BattleStats.R_OVERKILL)[2]
	BattleStats.frame_start(vm, P1, P2)
	_phase(b, 3, 1)
	BattleStats.overkill(m, P1, 2.5)
	m.w8(P2 + 0x22c4, 1)
	BattleStats.frame_end(vm, P1, P2)
	BattleStats.frame_start(vm, P1, P2)
	check(_floats(b, P1, BattleStats.R_OVERKILL)[2] == before and m.u32(P1 + BattleStats.DAMAGE_KIND) != 0, "held: nothing")
	m.w8(P2 + 0x22c4, 0)
	BattleStats.frame_end(vm, P1, P2)
	check(_floats(b, P1, BattleStats.R_OVERKILL) == [2.5, 2.5, 2.5], "the overkill")
	check(_floats(b, P2, BattleStats.R_OVERKILL_TAKEN) == [2.5, 2.5, 2.5], "the overkill taken")


func _events() -> void:
	var b := _bout()
	var m := b.m
	m.w16(P1 + 0x2576, 0xc)                            # value 1: the ukemi bit 0x800
	for _i in 3:
		BattleStats.frame_end(b.vm, P1, P2)
	check(_words(b, P1, 0x54) == [1, 1, 1], "a bit counts when it rises")
	m.w16(P1 + 0x2576, 0)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS_OFF) == BattleStats.E_UKEMI, "and falls")
	BattleStats.stun_recovery(m, P1)
	BattleStats.frame_end(b.vm, P1, P2)
	check(_words(b, P1, 0x5c) == [1, 1, 1], "command 5024")
	# The impact predicate on the opponent: flag 0x2d alone is a guard impact, with value 14 0x1d a just impact.
	m.w32(P1 + BattleStats.MOVE_BITS, 0)
	m.w8(P2 + 0x239d, 1)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS) == BattleStats.E_GUARD_IMPACT, "guard impact")
	m.w16(P2 + 0x2594, 0x1d)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS) == BattleStats.E_JUST_IMPACT, "just impact")
	check(_words(b, P1, 0x34) == [1, 1, 1] and _words(b, P1, 0x38) == [1, 1, 1], "each counted once")
	# The bits no capture raises [C code]: a break (both with flag 0x2d, or either with flag 0x10), the opponent's wall hit
	# (its flag 0x41), the just ukemi (value 1 0xb).
	m.w8(P2 + 0x239d, 0)
	m.w16(P2 + 0x2594, 0)
	for flags in [[P1 + 0x239d, P2 + 0x239d], [P1 + 0x2380], [P2 + 0x2380]]:
		BattleStats.frame_end(b.vm, P1, P2)
		for a in flags:
			m.w8(a, 1)
		BattleStats.frame_end(b.vm, P1, P2)
		check(m.u32(P1 + BattleStats.EVENTS) == BattleStats.E_BREAK, "a break: %s" % [flags])
		for a in flags:
			m.w8(a, 0)
	check(_words(b, P1, 0x3c) == [3, 3, 3], "each break counted")
	m.w8(P2 + 0x23b1, 1)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS) == BattleStats.E_WALL_HIT and m.u32(P2 + BattleStats.EVENTS) == 0,
			"the opponent's wall hit")
	m.w8(P2 + 0x23b1, 0)
	m.w16(P1 + 0x2576, 0xb)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(P1 + BattleStats.EVENTS) == BattleStats.E_JUST_UKEMI, "the just ukemi")
	check(_words(b, P1, 0x4c) == [1, 1, 1] and _words(b, P1, 0x58) == [1, 1, 1], "wall hit and just ukemi counted")


func _rounds() -> void:
	var b := _bout(3)
	var m := b.m
	var rec := func(n: int, off: int) -> int: return P1 + BattleStats.RECORDS + BattleStats.RECORD_SIZE * n + off
	for n in [1, 2, 3]:
		m.w32(rec.call(n, BattleStats.R_HITS), 10 * n)
		m.wf(rec.call(n, BattleStats.R_OVERKILL), float(n))
		m.wf(rec.call(n, BattleStats.R_COMBO), float(4 - n))
	m.w32(P1 + BattleStats.TOTAL + BattleStats.R_HITS, 999)
	m.w32(P1 + BattleStats.EVENTS, 0x200)
	m.w32(P1 + BattleStats.COMBO_HITS, 5)
	m.w16(MotionVM.g(RoundFlow.G_ROUND_SHOWN), 2)
	_phase(b, 1, 0)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(P1 + BattleStats.COMBO_HITS) == 0 and m.u32(P1 + BattleStats.EVENTS) == 0, "a round's start clears the words")
	check(m.u32(rec.call(3, BattleStats.R_HITS)) == 30, "round 2 keeps the records")
	m.w16(MotionVM.g(RoundFlow.G_ROUND_SHOWN), 1)
	BattleStats.frame_end(b.vm, P1, P2)
	check(m.u32(rec.call(3, BattleStats.R_HITS)) == 0, "round 1 clears battle 3's record")
	check(m.u32(P1 + BattleStats.TOTAL + BattleStats.R_HITS) == 30 and m.f32(P1 + BattleStats.TOTAL + BattleStats.R_OVERKILL) == 3.0
			and m.f32(P1 + BattleStats.TOTAL + BattleStats.R_COMBO) == 3.0, "the total: the records 1 .. 2, the combo the greater")
	# Phase 3's first frame: the round's result.
	for e in [[0, 0x7c, 0x80], [1, 0x80, 0x7c], [-1, 0x84, 0x84]]:
		var r := _bout()
		r.m.w8(MotionVM.g(RoundFlow.G_WINNER), e[0])
		_phase(r, 3, 0)
		BattleStats.frame_end(r.vm, P1, P2)
		_phase(r, 3, 1)
		BattleStats.frame_end(r.vm, P1, P2)
		check(_words(r, P1, e[1]) == [1, 1, 1] and _words(r, P2, e[2]) == [1, 1, 1], "winner %d" % e[0])


## The engine's calls: command 5024, an attack window passing, its opening's own damage and the damage pool.
func _hooks() -> void:
	var b := _bout()
	var m := b.m
	var vm := b.vm
	m.alloc(ATTACK, 0x80)
	m.alloc(CHANNEL, 0x100)
	m.w32(P1 + MotionVM.F_CUR, CHANNEL)
	MotionCmd.exec(vm, P1, 1, PackedInt32Array([5024]))
	check(m.u32(P1 + BattleStats.MOVE_BITS) == BattleStats.MOVE_STUN_RECOVERY, "command 5024 sets the move bit")
	# The window: frames 2 .. 3 active; after it flag 0x23 rises once.
	m.w16(ATTACK + 0x36, 2)
	m.w16(ATTACK + 0x38, 3)
	m.w16(ATTACK + 0x4e, -1)
	m.w8(P1 + 0x238b, 1)
	m.w32(P1 + MotionVM.F_ATTACK, ATTACK)
	m.w32(P1 + 0x3b64, CHANNEL)
	for t in [1.0, 2.0, 5.0, 6.0]:
		m.wf(CHANNEL + 8, t)                           # the clip's frame and the one before
		m.wf(CHANNEL + 0xc, t - 1.0)
		vm.attack_window(P1)
	check(_words(b, P1, BattleStats.R_PASSED) == [1, 1, 1], "one attack window passed (%s)" % [_words(b, P1, 0x0c)])
	# An attack record with damage costs the attacker its own pool: the block's field +0x4c, 0 without a weapon effect.
	var hr := HitReact.new(vm)
	m.wf(P1 + 0x3a20, 50.0)
	m.wf(P1 + 0x3a24, 50.0)
	hr.window_damage(P1, ATTACK)
	check(m.f32(P1 + 0x3a20) == 50.0, "no damage in the record: the pool stays")
	m.w16(ATTACK + 0x3a, 5)
	m.wf(P1 + 0x3a04, 1.0)
	m.wf(P1 + 0x3a0c, 240.0)
	hr.window_damage(P1, ATTACK)
	check(m.f32(P1 + 0x3a20) == 0.0 and m.f32(P1 + 0x3a0c) == 240.0, "an empty block: the pool cleared, no life lost")
	m.wf(P1 + WeaponEffects.BLOCK + 0x4c, 7.0)
	hr.window_damage(P1, ATTACK)
	check(m.f32(P1 + 0x3a0c) == 233.0 and m.f32(P2 + BattleStats.DAMAGE) == 7.0, "the field's damage, counted for the other side")


## A game's bouts: the block goes out with the run's state and into the next bout, whose round 1 sums the earlier battles.
func _carry() -> void:
	var run := StandardRun.new(func() -> float: return 0.0)
	run.begin(1, 0)
	var first := _standard(run)
	_overkill(first, 4.0)
	check(run.finish(true, first.run_state()) == StandardRun.WIN and run.score == 4.0, "battle 1's score (%f)" % run.score)
	var second := _standard(run)
	check(second.m.f32(P1 + BattleStats.TOTAL + BattleStats.R_OVERKILL) == 4.0, "the next bout starts with it")
	_overkill(second, 3.0)
	check(run.finish(false, second.run_state()) == StandardRun.LOSS and run.score == 7.0, "a lost battle's too (%f)" % run.score)
	run.continue_run()
	var again := _standard(run)
	check(again.m.f32(P1 + BattleStats.TOTAL + BattleStats.R_OVERKILL) == 4.0, "a continue's round 1 drops the lost battle's")
	check(again.m.f32(P1 + BattleStats.RECORDS + BattleStats.R_OVERKILL) == 7.0, "the whole game's record keeps it")
	var t := Training.new()
	t.stats = first.run_state().stats
	var tr := _bout()
	tr.set_mode(Training.MODE)
	tr.set_humans([true, false])
	tr.set_training(t)
	check(tr.m.f32(P1 + BattleStats.TOTAL + BattleStats.R_OVERKILL) == 4.0, "a resumed training's block")


## A bout of the run's battle at round 1's intro, as the flow starts it.
func _standard(run: StandardRun) -> Bout:
	var b := _bout(run.battle)
	b.set_mode(GameFlow.MODE_STANDARD)
	b.set_humans([true, false])
	b.set_run(run.clock, run.stats, run.battle)
	_phase(b, 1, 0)
	BattleStats.frame_start(b.vm, P1, P2)              # the frame words the block carried go first, as in the game
	BattleStats.frame_end(b.vm, P1, P2)
	return b


func _overkill(b: Bout, d: float) -> void:
	_phase(b, 3, 1)
	BattleStats.frame_start(b.vm, P1, P2)
	BattleStats.overkill(b.m, P1, d)
	BattleStats.frame_end(b.vm, P1, P2)


## A challenger stops a bout: the game keeps the human's block (FUN_001a20d8), not the clock.
func _flow() -> void:
	var block := PackedByteArray()
	block.resize(BattleStats.END - BattleStats.BASE)
	block.encode_u32(0x80, 42)
	var rng := GameRng.new()
	rng.seed_all(1)
	var f := GameFlow.new(rng)
	f.scene = GameFlow.BATTLE
	f.mode = GameFlow.MODE_STANDARD
	f.run = StandardRun.new(func() -> float: return 0.0)
	f.challenger = 1
	var clock := StandardRun.new_clock()
	clock[StandardRun.C_SECONDS] = 9
	f.bout_done({"winner": -1, "run": {"clock": clock, "stats": block}})
	check(f.run.stats == block and f.run.clock[StandardRun.C_SECONDS] == 0 and f.run.battle == 1, "the block alone is kept")
	f.mode = GameFlow.MODE_TRAINING
	f.training = Training.new()
	f.bout_done({"winner": -1, "run": {"clock": clock, "stats": block}})
	check(f.training.stats == block, "in training too")


# --- against captures --------------------------------------------------------------------------------------------------------

## The feet task reads a tick's round words before the phase machine moves on (Bout.world_step; docs/06 section 12): the
## knockout tick's damage raises its fight events, and the round's win counts in phase 3's first frame, one tick later.
func _tick_order() -> void:
	var b := Bout.new()
	b.legs_on = false                                   # bare fighters have no leg chains
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	var m := b.m
	b.set_battle(2)
	b.step(PackedInt32Array(), [])
	b.world_step()
	check(b.round.phase() == 2 and b.round.world_runs(), "a bare bout fights with the world running")
	for f in [P1, P2]:
		m.wf(f + RoundFlow.LIFE, 100.0)
	b.step(PackedInt32Array(), [])
	BattleStats.dealt(b.vm, P1, 5.0)                    # the knockout hit, as the 2ND task deals it
	m.w32(P2 + RoundFlow.RESULT, 1)
	WeaponEffects.event(m, P1, 8)
	b.world_step()
	check(m.u32(P1 + WeaponEffects.BLOCK + WeaponEffects.EVENTS) == 0, "the next tick's head drops the ability events")
	check(b.round.phase() == 3, "the phase machine decides the round (phase %d)" % b.round.phase())
	var events := m.u32(P1 + BattleStats.EVENTS)
	check(events & BattleStats.E_FIGHT != 0, "the knockout tick's events are the fight's (0x%x)" % events)
	var wins := m.u32(P1 + BattleStats.TOTAL + BattleStats.R_WINS)
	for k in 2:
		b.step(PackedInt32Array(), [])
		b.world_step()
		var now := m.u32(P1 + BattleStats.TOTAL + BattleStats.R_WINS)
		check(now == wins + k, "tick %d of phase 3: %d round wins counted" % [k, now - wins])
	b.dispose()


## The ability event bits (FUN_001ffa60 / FUN_001ffac0): the pending bits of the hit class and of the 1ST task count only
## when the feet task sees the hit land, command 43 gives 0xd once flag 0x54 falls, the guard and the life steal of the hit
## reaction set theirs, and the scene's update drops both words.
func _ability_events() -> void:
	var b := _bout()
	var m := b.m
	var vm := b.vm
	var bits := func(f: int, off := WeaponEffects.EVENTS) -> int: return m.u32(f + WeaponEffects.BLOCK + off)
	# The hit class's counter roll: pending 6 on the attacker (the defender's class asks the attacker's chance).
	m.w32(P1 + 0x3db0, 1)
	m.w16(P2 + 0x3b8a, -1)
	m.w16(P2 + 0x3b8e, -1)
	m.w32(P2 + 0x3a78, 1)
	m.wf(P2 + WeaponEffects.BLOCK + 0x24, 2.0)           # the draw always passes
	check(vm.hit_class(P1) == 6 and bits.call(P2, WeaponEffects.PENDING) == 1 << 6 and bits.call(P2) == 0,
			"the counter chance: class 6, the attacker's event 6 pending")
	WeaponEffects.event(m, P1, 7, true)
	WeaponEffects.event(m, P1, 3, true)
	BattleStats.feet_events(vm, P1, P2)
	check(bits.call(P1) == 0 and bits.call(P2) == 0, "no damage: nothing promoted")
	m.w32(P2 + BattleStats.DAMAGE_KIND, BattleStats.KIND_FIGHT)
	m.w8(P1 + 0x237e, 1)
	m.w8(P1 + 0x237f, 1)
	BattleStats.feet_events(vm, P1, P2)
	check(bits.call(P1) == 0 and bits.call(P2) == 0, "a comboed defender: nothing promoted")
	m.w8(P1 + 0x237f, 0)
	m.w8(P1 + HELD, 1)
	BattleStats.feet_events(vm, P1, P2)
	m.w8(P1 + HELD, 0)
	_phase(b, 0x14, 1)
	BattleStats.feet_events(vm, P1, P2)
	check(bits.call(P1) == 0 and bits.call(P2) == 0, "nothing while held, or in the phases 0x14 / 0x15")
	_phase(b, 2, 1)
	BattleStats.feet_events(vm, P1, P2)
	check(bits.call(P1) == 1 << 7 and bits.call(P2) == 1 << 6, "the defender's 7 and the attacker's 6 (%x %x)" % [bits.call(P1),
			bits.call(P2)])
	m.w32(P2 + BattleStats.DAMAGE_KIND, 0)
	# Command 43: flag 0x54 on in the frame before, off now.
	m.w32(P1 + BattleStats.MOVE_BITS, BattleStats.MOVE_THROW_ESCAPE)
	BattleStats.feet_events(vm, P1, P2)
	check(bits.call(P1) & 1 << 0xd == 0, "flag 0x54 was off before: no 0xd")
	m.w8(P1 + 0x2470, 1)
	BattleStats.feet_events(vm, P1, P2)
	check(bits.call(P1) & 1 << 0xd != 0, "flag 0x54 fell: 0xd")
	WeaponEffects.clear_events(m, P1)
	check(bits.call(P1) == 0 and bits.call(P1, WeaponEffects.PENDING) == 0, "the clear drops both words")
	# The guard (reaction type 1) and a hit, under armour (+0x25b8 1: no motions): the guard's bits 8 (own) and 3 (the
	# attacker's), the hit's life steal bit 2 (the guard empties the pool before it, as in the game).
	var table := 0x1e02000
	m.alloc(table, 0x1000)
	var hr := HitReact.new(vm)
	for k in 2:
		var f: int = [P1, P2][k]
		WeaponEffects.clear_events(m, f)
		m.wf(f + 0x3a04, 1.0)
		m.wf(f + 0x3a0c, 240.0)
		for off in [0xc, 0x10, 0x1c]:
			m.wf(f + WeaponEffects.BLOCK + off, 1.0)
		m.wf(f + 0x3aa0, 1.0)
		m.wf(f + 0x3aa4, 1.0)
	m.w32(P1 + HitReact.TABLE, table)
	m.w16(P1 + 0x25b8, 1)
	m.w32(P1 + 0x3acc, 1)
	m.w32(P1 + HitResolve.THROW_ID, -1)
	m.wf(P1 + WeaponEffects.BLOCK + 0x2c, 0.1)           # the guard's own factor
	m.wf(P2 + WeaponEffects.BLOCK + 0x18, 0.6)           # the attacker's guard damage
	m.wf(P2 + WeaponEffects.BLOCK + 0x14, 0.5)           # ... and life steal
	m.wf(P2 + 0x3a0c, 100.0)
	var rec := 0x1e03000
	m.alloc(rec, 0x80)
	m.w16(rec + 0x3a, 20)
	m.w32(P1 + HitReact.RECORD, rec)
	hr._apply(P1, P2, P1 + WeaponEffects.BLOCK, P2 + WeaponEffects.BLOCK, 1)
	check(bits.call(P1) == 1 << 8 and bits.call(P2) == 1 << 3, "guarded: 8 own, 3 the attacker's (%x %x)" % [bits.call(P1),
			bits.call(P2)])
	for f in [P1, P2]:
		WeaponEffects.clear_events(m, f)
	m.w32(P1 + 0x3acc, 3)
	m.w32(P1 + 0x3a64, 2)                                # a plain hit's class, and the class ratio's factor
	m.wf(P1 + 0x3a8c, 1.0)
	hr._apply(P1, P2, P1 + WeaponEffects.BLOCK, P2 + WeaponEffects.BLOCK, 3)
	check(bits.call(P1) == 0 and bits.call(P2) == 1 << 2 and m.f32(P2 + 0x3a0c) > 100.0,
			"a hit: the attacker's 2, its life up (%x %x, %f)" % [bits.call(P1), bits.call(P2), m.f32(P2 + 0x3a0c)])


## The input of tick k's FUN_001a3618 and FUN_002fbe50 from the captured frame k and the one before: the words those two write
## go back to frame k - 1's values; what the tick wrote before them (the frame's damage, its kind and move bits, the event
## functions' record words, the throw's combo kind) stays frame k's.
func _before_stats(now: EeMem, was: EeMem, f: int) -> void:
	for a in [BattleStats.COMBO_DAMAGE, BattleStats.COMBO_HITS, BattleStats.PREV_DAMAGE, BattleStats.PREV_HITS,
			BattleStats.EVENTS, BattleStats.EVENTS_ON, BattleStats.EVENTS_OFF]:
		now.w32(f + a, was.u32(f + a))
	var in_fight := now.s32(MotionVM.g(MotionVM.G_PHASE)) == 2
	for k in BattleStats.BATTLE_RECORDS + 2:
		for i in BattleStats.RECORD_WORDS:
			var at := f + BattleStats.RECORDS + BattleStats.RECORD_SIZE * k + 4 * i
			if not (in_fight and 4 * i in HOOK_WORDS):
				now.w32(at, was.u32(at))
	# FUN_001dcc90 writes the combo kind on a throw's first held frame; FUN_002fb430 adds 0x100 or clears it
	var frames_at := MotionVM.g(WorldStep.THROW_FRAMES)
	var started := now.s32(frames_at) == 1 and was.s32(frames_at) != 1
	if started and now.u32(MotionVM.g(WorldStep.THROWER)) == f:
		now.w32(f + BattleStats.COMBO_KIND, now.u32(f + BattleStats.COMBO_KIND) & ~BattleStats.IN_THROW)
	else:
		now.w32(f + BattleStats.COMBO_KIND, was.u32(f + BattleStats.COMBO_KIND))


## The statistics words of fighter `f` that differ between the two memories (offsets into the fighter).
func _stats_diff(x: EeMem, y: EeMem, f: int, skip: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for o in range(BattleStats.BASE, BattleStats.END, 4):
		if not o in skip and x.u32(f + o) != y.u32(f + o):
			out.append("+%x game %x port %x" % [o, y.u32(f + o), x.u32(f + o)])
	return out


## True when frame `game` was read while FUN_002fbe50 ran: every word that is not the port's (`now`) is the frame before's (`was`) still.
func _read_inside_stats(now: EeMem, game: EeMem, was: EeMem) -> bool:
	for f in [P1, P2]:
		for o in range(BattleStats.BASE, BattleStats.END, 4):
			if now.u32(f + o) != game.u32(f + o) and game.u32(f + o) != was.u32(f + o):
				return false
	return true


## regression: three frames (LATE_KNOWN) read inside the statistics counted as the port's errors
func _late_unit() -> void:
	var mems := range(3).map(func(_i: int) -> EeMem: return _bout().vm.m)          # the port's frame, the game's, the one before
	for m: EeMem in mems:
		for f in [P1, P2]:
			for o in range(BattleStats.BASE, BattleStats.END, 4):
				m.w32(f + o, 0)
	mems[0].w32(P1 + BattleStats.EVENTS, 8)
	mems[0].w32(P1 + BattleStats.RECORDS, 1)
	mems[1].w32(P1 + BattleStats.RECORDS, 1)
	check(_read_inside_stats(mems[0], mems[1], mems[2]), "the events not written yet: read inside the statistics")
	mems[1].w32(P1 + BattleStats.EVENTS, 4)
	check(not _read_inside_stats(mems[0], mems[1], mems[2]), "other events than the port's: an error")


## True when captured frame `fr` was read inside its tick before FUN_002fb6d0: phase 1's first frame of a running world
## whose block still holds what that function clears then.
func _read_before_round_start(cap: Dictionary, fr: Dictionary) -> bool:
	var game := BoutHarness.frame_mem(cap, fr)
	var vm := MotionVM.new(game)
	if vm.gs32(MotionVM.G_PHASE) != 1 or vm.gs32(RoundFlow.G_PHASE_TIME) != 0 or vm.gs16(RoundFlow.G_WORLD) == 0:
		return false
	var cleared := BoutHarness.frame_mem(cap, fr)
	for f in [P1, P2]:
		BattleStats._round_start(MotionVM.new(cleared), f)
	return not (_stats_diff(cleared, game, P1, []) + _stats_diff(cleared, game, P2, [])).is_empty()


func _capture(path: String) -> void:
	var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var name := path.get_file()
	if not cap is Dictionary or not (cap as Dictionary).has("ai") or not (cap.fighter_ranges as Array).any(
			func(r: Array) -> bool: return int(r[0]) <= BattleStats.BASE and int(r[1]) >= BattleStats.END):
		check(false, "%s: not a motion_capture.py --ai capture with the statistics block" % path)
		return
	var verbose := OS.get_environment("SC3_STATS_VERBOSE").to_int()
	var frames: Array = cap.frames
	var n := {"ran": 0, "equal": 0, "events": 0, "idle": 0, "same": 0, "early": 0, "late": 0}
	var phases := {}
	var seen := 0                                      # event bits that rose in the capture
	var shown := 0
	var was := BoutHarness.frame_mem(cap, frames[0])
	var late := false                                  # the frame before was read inside its statistics: `was` is the port's
	for i in range(1, frames.size()):
		var unproven := late
		late = false
		var ran_equal := false
		var now := BoutHarness.frame_mem(cap, frames[i])
		var next := (int(frames[i].counter) == int(frames[i - 1].counter) + 1 and int(frames[i].set) == int(frames[i - 1].set))
		var early := next and (_read_before_round_start(cap, frames[i - 1]) or _read_before_round_start(cap, frames[i]))
		n.early += int(early)
		if next and not early:
			var game := BoutHarness.frame_mem(cap, frames[i])
			var vm := MotionVM.new(now)
			var phase := vm.gs32(MotionVM.G_PHASE)
			var held := now.u8(P1 + HELD) != 0 or now.u8(P2 + HELD) != 0
			if vm.gs16(RoundFlow.G_WORLD) != 0 and not held and phase >= 1 and phase <= 3:
				for f in [P1, P2]:
					_before_stats(now, was, f)
				for f in [P1, P2]:
					BattleStats.class_frame(vm, f)
				BattleStats.frame_end(vm, P1, P2)
				var diff := PackedStringArray()
				for f in [P1, P2]:
					for d in _stats_diff(now, game, f, []):
						diff.append("P%d %s" % [1 if f == P1 else 2, d])
					seen |= game.u32(f + BattleStats.EVENTS_ON)
				late = not diff.is_empty() and not unproven and _read_inside_stats(now, game, was)
				if late:
					n.late += 1
					was = now
					continue
				ran_equal = diff.is_empty()
				n.ran += 1
				n.equal += int(diff.is_empty())
				phases[phase] = int(phases.get(phase, 0)) + 1
				if not diff.is_empty() and shown < verbose:
					shown += 1
					print("%s frame %d (counter %d, phase %d, time %d): %s" % [name, i, int(frames[i].counter), phase,
							vm.gs32(RoundFlow.G_PHASE_TIME), ", ".join(diff.slice(0, 8))])
			else:
				# neither runs: only the frame's words and the event functions' record words may change
				var skip := [BattleStats.DAMAGE, BattleStats.DAMAGE_KIND, BattleStats.MOVE_BITS]
				for k in BattleStats.BATTLE_RECORDS + 2:
					for o in HOOK_WORDS:
						skip.append(BattleStats.RECORDS + BattleStats.RECORD_SIZE * k + o)
				var diff := PackedStringArray()
				for f in [P1, P2]:
					for d in _stats_diff(was, game, f, skip):
						diff.append("P%d %s" % [1 if f == P1 else 2, d])
				n.idle += 1
				n.same += int(diff.is_empty())
				if not diff.is_empty() and shown < verbose:
					shown += 1
					print("%s frame %d (counter %d, phase %d, idle): %s" % [name, i, int(frames[i].counter), phase,
							", ".join(diff.slice(0, 8))])
		if unproven:
			check(ran_equal, "%s frame %d: the game's next frame confirms the port's statistics of one read inside them" % [name, i])
		was = BoutHarness.frame_mem(cap, frames[i])
	print("%s: FUN_002fbe50 equal on %d of %d frames (phases %s, event bits seen 0x%x); idle frames unchanged %d of %d; " % [
			name, n.equal, n.ran, phases, seen, n.same, n.idle] + "%d pairs read before a round start, left out; %d frames read inside their statistics" % [n.early, n.late])
	check(not late and n.late <= int(LATE_KNOWN.get(name, 0)), "%s: %d frames read inside their statistics" % [name, n.late])
	check(n.early <= int(EARLY_KNOWN.get(name, 0)), "%s: %d pairs read before a round start" % [name, n.early])
	check(n.ran > 0 and n.equal == n.ran, "%s: every frame's statistics" % name)
	check(n.same == n.idle, "%s: no change outside the statistics' frames" % name)
