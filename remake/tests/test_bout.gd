extends SceneTree
## Tests of remake/engine/bout.gd (Bout: two live fighters in one memory model, docs/06-combat-logic.md 8.0) with
## remake/viewer/fighter_rig.gd (their models and poses).
##
##   godot --headless --path remake --script res://tests/test_bout.gd
##
## Needs the viewer assets (make import): fighter_0008 / motions_0608 (Mitsurugi), fighter_0014 / motions_0610 (Mina),
## motions_0000.  Checks: an A attack at close range hits the other fighter (contact pass, damage, life, a reaction motion of
## bank 2), the bout replays the same from the same pads (the whole fighter objects equal tick by tick), and two different
## fighters each take their own clips (the pack addresses per side).

const ASSETS := "res://assets/"
const DASH := 0x38                          # the forward dash (CmdFDash: forward, neutral, forward) of the test fighter

var failures := 0
var holder: Node3D
var harness: BoutHarness


func _initialize() -> void:
	_dispose_test()
	_input_flag_test()
	_loaded_clock_test()
	_throw_flags_test()
	_record_flags_test()
	_side_flags_test()
	_last_stance_test()
	_feet_flags_test()
	_seen_points_test()
	_ivy_bank_test()
	for p in ["fighter_0008.glb", "motions_0608.glb", "fighter_0014.glb", "motions_0610.glb", "motions_0000.glb"]:
		if not ResourceLoader.exists(ASSETS + p):
			print("bout test skipped (no %s; run make import)" % p if failures == 0 else "FAILED (%d)" % failures)
			quit(1 if failures else 0)
			return
	holder = Node3D.new()
	root.add_child(holder)
	harness = BoutHarness.new(holder)
	process_frame.connect(_run, CONNECT_ONE_SHOT)       # the rigs' transforms need the scene tree running


func _run() -> void:
	_hit_test()
	_replay_test()
	_sides_test()
	_round_test()
	_sudden_death_test()
	_victory_test()
	_battle_start_test()
	_ko_test()
	_ko_input_test()
	_guard_test()
	_weapon_bone_test()
	_look_legs_test()
	_hand_ik_test()
	_record_test()
	_player_pads_test()
	_voice_test()
	_gravity_test()
	_landing_test()
	_slam_kind_test()
	_own_pack_test()
	_loadout_test()
	_donor_pack_test()
	_wing_links_test()
	_ivy_moves_test()
	_throw_test()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Regression (needs no assets): a bout and its sides hold each other (Bout.sides / FighterMotion.bout, the VM's hooks and the
## Legend round set-up are lambdas over the bout), so a dropped bout never freed, nor the fighters' clips it held: one a select
## preview per cursor move, one a viewer per Legend battle.  Bout.dispose breaks the cycles; it also drops the VM's fingers and
## faces (MotionVM.hands_of <-> HandPose.vm, MotionVM.faces_of <-> FaceCtl.vm), the viewer's bout stayed with them.
func _dispose_test() -> void:
	var refs := _dropped_bout()
	check(refs.all(func(r: WeakRef) -> bool: return r.get_ref() == null),
			"a disposed bout frees with its sides, VM and round: alive %s" % [refs.map(func(r: WeakRef) -> bool: return r.get_ref() != null)])


func _dropped_bout() -> Array:
	var b := Bout.new()
	b.add({}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 2), 0.5)
	b.legend([PackedByteArray([20, 1, 1, 200]), PackedByteArray([5, 10, 10, 1])])
	(b.sides[0] as FighterMotion).hand_ctl({})
	(b.sides[0] as FighterMotion).face_ctl([])
	b.step(PackedInt32Array([0, 0]), [])
	var refs := [weakref(b), weakref(b.sides[0]), weakref(b.sides[1]), weakref(b.vm), weakref(b.round),
			weakref(b.vm.hands_of[MotionVM.P1]), weakref(b.vm.faces_of[MotionVM.P1])]
	b.dispose()
	return refs


## RoundFlow.takes_input (sc3_fighter_task_1st's status flag 0x1e, needs no assets) by scene, memory profile and phase: the
## fight and the round-end hold give it to a fighter without a round result, off the void and above its K.O. line, unless the
## round is time up or the draw; the victory to a player's winning side, the entrances to the side entering, the a3 scenes to a
## player's side past frame 2; the battle load to both once they are in (not in Standard against a boss); the result lock to
## none.
func _input_flag_test() -> void:
	var b := Bout.new()
	b.add({}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 2), 0.5)
	var r := b.round
	var m := b.m
	var p := [MotionVM.P1, MotionVM.P2]
	var in_ := [true]                                  # the lambda holds the array (GDScript captures locals by value)
	var ready := func(_f: int) -> bool: return in_[0]
	var both := func() -> Array: return [r.takes_input(p[0], ready), r.takes_input(p[1], ready)]
	var g := func(a: int, v: int, size := 4) -> void:
		match size:
			1: m.w8(MotionVM.g(a), v)
			2: m.w16(MotionVM.g(a), v)
			_: m.w32(MotionVM.g(a), v)
	for f in p:
		m.w8(f + RoundFlow.F_SIDE_KIND, 0)
	r.set_phase(2)
	check(both.call() == [true, true], "the fight: both take input")
	r.set_phase(3)
	m.w32(p[1] + RoundFlow.RESULT, 1)
	check(both.call() == [true, false], "the round-end hold after a K.O.: the winner keeps its pad, the loser none")
	g.call(RoundFlow.G_RESULT, 4, 2)
	check(both.call() == [false, false], "time up: no pad")
	g.call(RoundFlow.G_RESULT, RoundFlow.DRAW, 2)
	check(both.call() == [false, false], "the draw: no pad")
	g.call(RoundFlow.G_RESULT, 1, 2)
	m.w8(p[0] + RoundFlow.F_OVER_VOID, 1)
	check(both.call() == [false, false], "over a ring-out void: no pad")
	m.w8(p[0] + RoundFlow.F_OVER_VOID, 0)
	m.wf(p[0] + RoundFlow.KO_LINE, 10.0)
	m.wf(p[0] + RoundFlow.LIFE, 5.0)
	check(both.call() == [false, false], "below the K.O. line: no pad")
	m.wf(p[0] + RoundFlow.LIFE, 10.0)
	g.call(RoundFlow.G_RESULT_LOCK, 1)
	check(both.call() == [false, false], "the result lock: no pad")
	g.call(RoundFlow.G_RESULT_LOCK, 0)
	check(both.call() == [true, false], "at the K.O. line: the pad")
	r.set_phase(5)
	g.call(RoundFlow.G_WINNER, 0, 1)
	check(both.call() == [true, false], "the victory: the winner's player")
	m.w8(p[0] + RoundFlow.F_SIDE_KIND, 1)
	check(both.call() == [false, false], "the victory: not the computer's winner")
	m.w8(p[0] + RoundFlow.F_SIDE_KIND, 0)
	r.set_phase(7)
	g.call(RoundFlow.G_ENTER_NEXT, 1)
	check(both.call() == [false, true], "the entrances: the side entering")
	r.set_phase(0x19)
	g.call(RoundFlow.G_PHASE_TIME, RoundFlow.SCENE_INPUT_AFTER)
	check(both.call() == [false, false], "the ending's scene: none to frame 2")
	g.call(RoundFlow.G_PHASE_TIME, RoundFlow.SCENE_INPUT_AFTER + 1)
	check(both.call() == [true, true], "the ending's scene: a player's side after frame 2")
	for ph in [1, 4, 6, 0xa]:
		r.set_phase(ph)
		check(both.call() == [false, false], "phase 0x%x: no pad" % ph)
	g.call(MotionVM.G_MODE, BattleLoad.PROFILE_LOAD, 2)
	g.call(HitReact.G_MODE_ID, GameFlow.MODE_STANDARD, 2)
	check(both.call() == [true, true], "the battle load: both once they are in")
	m.w16(p[1] + MotionVM.F_ID, KoReplay.BOSSES[1])
	check(both.call() == [false, false], "the battle load of a Standard boss: none")
	g.call(HitReact.G_MODE_ID, GameFlow.MODE_VERSUS, 2)
	check(both.call() == [true, true], "the battle load of a versus boss: both")
	in_[0] = false
	check(both.call() == [false, false], "the battle load: none before the fighters are in")
	g.call(MotionVM.G_SCENE, RoundFlow.SCENE_NO_INPUT)
	check(both.call() == [false, false], "scene 0x26: none")
	g.call(MotionVM.G_SCENE, 0xb)
	check(both.call() == [true, true], "another scene: both")
	_input_clear_test(b)
	b.dispose()


## RoundFlow.input_clear (FUN_001aba88, phase 3's frame 0): the fighters without a pad in the hold lose their history and budgets
## (every fighter after a time up, a double K.O. / ring out or a draw; else the one with a result), the K.O.'s winner keeps them.
func _input_clear_test(b: Bout) -> void:
	var m := b.m
	var r := b.round
	var p := [MotionVM.P1, MotionVM.P2]
	var fill := func() -> void:
		for f in p:
			m.w32(f + 0x2a8c, 7)
			m.w32(f + 0x2a90, 99)
			m.w16(f + 0x2a94 + 7 * 0xc, 0x40)
			m.w16(f + 0x299c, 50)
			m.w16(f + 0x299c + 2 * 0x77, 60)
			b.vm.set_flag(f, 0x1e, 1, 4)
	var kept := func() -> Array:
		var out := []
		for f in p:
			out.append(m.s32(f + 0x2a90) != 0 or m.s32(f + 0x2a8c) != 0 or m.u16(f + 0x2a94 + 7 * 0xc) != 0
					or m.u16(f + 0x299c) != 0 or m.u16(f + 0x299c + 2 * 0x77) != 0 or m.u8(f + MotionVM.F_FLAGS + 0x1e) != 0)
		return out
	for res in RoundFlow.INPUT_CLEAR_RESULTS:
		fill.call()
		m.w16(MotionVM.g(RoundFlow.G_RESULT), res)
		for f in p:
			m.w32(f + RoundFlow.RESULT, 0)
		r.input_clear()
		check(kept.call() == [false, false], "result 0x%x: both histories, budgets and flags 0x1e emptied" % res)
	for res in [1, 2, 3]:
		fill.call()
		m.w16(MotionVM.g(RoundFlow.G_RESULT), res)
		m.w32(p[0] + RoundFlow.RESULT, 0)
		m.w32(p[1] + RoundFlow.RESULT, res)
		r.input_clear()
		check(kept.call() == [true, false], "result %d: the winner keeps its input, the loser's emptied" % res)
	m.w16(MotionVM.g(RoundFlow.G_RESULT), 0)
	for f in p:
		m.w32(f + RoundFlow.RESULT, 0)
	fill.call()                                            # the fighter's reset FUN_001d6918 (round start, K.O. replay) ends
	FighterMotion.round_init(b.vm, p[0])                   # with both clears (motion_world1.json: the winner's at phase 5's start)
	check(m.s32(p[0] + 0x2a90) == 0 and m.s32(p[0] + 0x2a8c) == 0 and m.u16(p[0] + 0x2a94 + 7 * 0xc) == 0
			and m.u16(p[0] + 0x299c) == 0 and m.u16(p[0] + 0x299c + 2 * 0x77) == 0 and m.s32(p[1] + 0x2a90) == 99,
			"the fighter's reset empties its own history and budgets")


## After a K.O. the winner keeps its pad through the round-end hold (phase 3): its pad is read and pushed into the input history
## each frame, so a key let go leaves no press behind.  Regression: the port took every pad away outside the fight phase, so
## the history stopped at the K.O.'s last frame and the input matchers found the last press there again every frame (the winner
## went on repeating it, as if the key stuck).
func _ko_input_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 1.2)
	var bout: Bout = t[0]
	var m := bout.m
	var p1 := MotionVM.P1
	for k in 30:
		_tick(t, 0, 0)
	m.wf(MotionVM.P2 + RoundFlow.LIFE, 5.0)
	m.wf(MotionVM.P2 + 0x3a18, 5.0)
	var k := 0
	while bout.round.phase() != 3 and k < 60:
		_tick(t, FighterMotion.PAD_A, 0)
		k += 1
	_tick(t, FighterMotion.PAD_A, 0)
	check(bout.round.phase() == 3 and m.u8(p1 + Ai.F_INPUT) == 1 and m.u8(MotionVM.P2 + Ai.F_INPUT) == 0,
			"the round-end hold: the winner takes input, the loser not (phase %d, flags %d / %d)" % [bout.round.phase(),
			m.u8(p1 + Ai.F_INPUT), m.u8(MotionVM.P2 + Ai.F_INPUT)])
	var pushed := m.s32(p1 + 0x2a90)
	for n in 5:
		_tick(t, FighterMotion.PAD_FORWARD, 0)
	check(m.s32(p1 + 0x2a90) == pushed + 5 and m.u32(p1 + 0x2304) != 0,
			"the winner's pad goes on into its history (%d entries, direction %d)" % [m.s32(p1 + 0x2a90) - pushed, m.u32(p1 + 0x2304)])
	_tick(t, 0, 0)
	var e := p1 + MotionQuery.H_START + m.s32(p1 + MotionQuery.H_INDEX) * 0xc
	var newest := [m.u16(e), m.u16(e + 2), m.u16(e + 4)]
	check(bout.round.phase() == 3 and newest == [0, 0, 0], "the key let go: the newest history entry is empty (%s)" % [newest])
	_free(t)
	_ko_taps_test()


## The symptom of the same regression: forward tapped up to a K.O. and let go, the winner finishes its step and stands.  With the
## history stopped at the K.O. the dash command (forward, neutral, forward) matched there on every frame: the winner dashed
## again every 31 frames, 3.6 m in the 170 frames after the K.O.
func _ko_taps_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 1.2)
	var bout: Bout = t[0]
	var m := bout.m
	var p1 := MotionVM.P1
	for k in 30:
		_tick(t, 0, 0)
	for k in 40:                                        # forward tapped: two ticks held, two not
		_tick(t, FighterMotion.PAD_FORWARD if k % 4 < 2 else 0, 0)
	m.wf(MotionVM.P2 + RoundFlow.LIFE, -1.0)             # P2 below its K.O. line: the life update's K.O.
	_tick(t, FighterMotion.PAD_FORWARD, 0)
	var x := m.f32(p1 + 0x4450)
	var motion := m.s16(MotionVM.ch(p1, 0) + 2)
	var changes := []
	for k in 170:
		_tick(t, 0, 0)
		var id := m.s16(MotionVM.ch(p1, 0) + 2)
		if id != motion:
			changes.append("%d: 0x%x" % [k, id])
			motion = id
	var moved := absf(m.f32(p1 + 0x4450) - x)
	check(bout.round.phase() == 3 and motion == 0 and changes.size() <= 2 and moved < 1.0,
			"forward let go at the K.O.: the winner stands (phase %d, motions %s, %.2f m)" % [bout.round.phase(), changes, moved])
	_free(t)
	_timeup_taps_test()


## Regression: after a time up neither fighter takes input (flag 0x1e), so the history stands still, and a dash tapped into the
## time up was found there again by the command matcher: the fighter dashed on through the round-end hold (0x38 every 31 frames,
## 3.6 m).  The game empties both histories and all budgets on phase 3's frame 0 (RoundFlow.input_clear, FUN_001aba88): the dash
## ends and the time-up stand follows (capture `timeup_taps1.json`, docs/07 6.6).
func _timeup_taps_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 1.2)
	var bout: Bout = t[0]
	var m := bout.m
	var p1 := MotionVM.P1
	for k in 30:
		_tick(t, 0, 0)
	var c := MotionVM.g(RoundFlow.CLOCK)                 # 40 ticks left on the clock, which runs (a limit)
	for k in range(1, 4):
		m.w32(c + 4 * k, 0)
	m.w32(c + 16, 40)
	m.w32(MotionVM.g(RoundFlow.G_LIMIT), 40)
	var k := 0
	while bout.round.phase() == 2 and k < 120:             # forward tapped into the time up: two ticks held, two not
		_tick(t, FighterMotion.PAD_FORWARD if k % 4 < 2 else 0, 0)
		k += 1
	var dashes := 0
	var motion := m.s16(MotionVM.ch(p1, 0) + 2)
	check(bout.round.phase() == 3 and bout.vm.gs16(RoundFlow.G_RESULT) == RoundFlow.DRAW and motion == DASH,
			"forward tapped to the time up, lives equal: the draw (phase %d, result 0x%x, motion 0x%x)" % [bout.round.phase(),
			bout.vm.gs16(RoundFlow.G_RESULT), motion])
	_tick(t, 0, 0)
	var budget := 0                                        # the largest budget (the clear runs at the tick's end here)
	for f in [p1, MotionVM.P2]:
		for n in 0x78:
			budget = maxi(budget, m.u16(f + 0x299c + 2 * n))
	check(m.s32(p1 + 0x2a90) == 0 and m.s32(MotionVM.P2 + 0x2a90) == 0 and budget == 0,
			"phase 3's frame 0 empties both histories and the budgets (%d / %d entries, budgets up to %d)" % [m.s32(p1 + 0x2a90),
			m.s32(MotionVM.P2 + 0x2a90), budget])
	var x := m.f32(p1 + 0x4450)
	var changes := []
	for n in 88:                                           # the draw's hold: 90 frames
		_tick(t, 0, 0)
		var id := m.s16(MotionVM.ch(p1, 0) + 2)
		if id != motion:
			changes.append("%d: 0x%x" % [n, id])
			dashes += int(id == DASH)
			motion = id
	var moved := absf(m.f32(p1 + 0x4450) - x)
	check(bout.round.phase() == 3 and dashes == 0 and motion != DASH and moved < 1.0,
			"the dash tapped into the time up is not found again (motions %s, %.2f m)" % [changes, moved])
	_free(t)


## Regression (needs no assets): pack slot 4 stayed empty, so Ivy's own moves, whose clips are bank 4's (0x4000 .., a5/0003 IVY
## COMMON MOTION, which sc3_fighter_spawn gives every fighter), had 0 frames and ended at once; and the mirrored slots 10 .. 12
## (the opponent's banks 2 .. 4) were empty too.  The table read live in every attract bout: 0 own, 1 .. 3 common, 4 Ivy's
## common, 8 .. 12 the opponent's 0 .. 4, the rest 0.
func _ivy_bank_test() -> void:
	var b := Bout.new()
	b.add({ivy_frames = [190, 190, 62, 56]}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 1), 0.5)
	var m := b.m
	for side in 2:
		var f := MotionVM.P1 if side == 0 else MotionVM.P2
		var want := [FighterMotion.PACK_OWN + FighterMotion.PACK_SIDE * side, FighterMotion.PACK_COMMON, FighterMotion.PACK_COMMON,
				FighterMotion.PACK_COMMON, FighterMotion.PACK_IVY, 0, 0, 0,
				FighterMotion.PACK_OWN + FighterMotion.PACK_SIDE * (1 - side), FighterMotion.PACK_COMMON, FighterMotion.PACK_COMMON,
				FighterMotion.PACK_COMMON, FighterMotion.PACK_IVY, 0, 0, 0]
		var got := []
		for k in 16:
			got.append(m.u32(f + MotionVM.F_PACKS + 4 * k))
		check(got == want, "side %d's pack table %s is the game's %s" % [side, got, want])
	check(b.vm.clip_frames(MotionVM.P1, 0x4002) == 62 and b.vm.clip_frames(MotionVM.P2, 0x4003) == 56
			and b.vm.clip_frames(MotionVM.P2, EeMem.s16v(0xc001)) == 190, "bank 4's clips (and mirrored, 12) have their frames")
	check(FighterPose.bank_of(0x4001) == FighterPose.BANK_IVY and FighterPose.bank_of(0xc001) == FighterPose.BANK_IVY
			and FighterPose.bank_of(0xa001) == 1 and FighterPose.bank_of(0xb001) == 1 and FighterPose.bank_of(0x5000) == FighterPose.BANK_NONE
			and FighterPose.bank_of(0xd000) == FighterPose.BANK_NONE and FighterPose.bank_of(0x8002) == FighterPose.BANK_OPP,
			"the pose's bank of a clip id: 4 / 12 Ivy's common, 10 / 11 the common pack, 5 .. 7 / 13 .. 15 none")
	# regression: a mirrored clip of bank 2 / 3 (slots 10 / 11, the opponent's load's copy of its common banks) read the select's
	# or an a3 scene's pack while one was loaded (bank_of gave 2 / 3, lib_index libs[3] / libs[4])
	var skel := Skeleton3D.new()
	var fp := FighterPose.new(skel, null, AnimationLibrary.new(), AnimationLibrary.new(), [])
	fp.libs[3] = AnimationLibrary.new()
	fp.libs[4] = AnimationLibrary.new()
	check(fp.lib_index(FighterPose.bank_of(0xa001)) == 1 and fp.lib_index(FighterPose.bank_of(0xb001)) == 1
			and fp.lib_index(FighterPose.bank_of(0x2001)) == 3 and fp.lib_index(FighterPose.bank_of(0x3001)) == 4,
			"with the select's and an a3 scene's packs in: banks 2 / 3 read them, the mirrored 10 / 11 the common pack")
	skel.free()
	b.dispose()


## Regression (needs no assets): attract bouts never left phase 3 after a throw.  THROW_HOLD put the thrower's flag 0x1c into
## its channel's set mask (+0x3f0) where FUN_001b3aa0 writes the restore mask (+0x3e8: fighter + 0x408 c + 0x3f0), so the
## flag outlived the throw and FUN_001abb68's hold never ended; and the victim's mirrored clip (bit 15) read pack slot 8, which
## no set-up wrote, so its motion had 0 frames and ended the next tick (docs/06 8.0.4).
func _throw_flags_test() -> void:
	var b := Bout.new()
	b.add({}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 1), 0.5)
	var m := b.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var packs := p1 + MotionVM.F_PACKS + 4 * FighterMotion.BANK_MIRROR
	check(m.u32(packs) == FighterMotion.PACK_OWN + FighterMotion.PACK_SIDE and m.u32(packs + 4) == FighterMotion.PACK_COMMON
			and m.u32(p2 + MotionVM.F_PACKS + 4 * FighterMotion.BANK_MIRROR) == FighterMotion.PACK_OWN,
			"pack slots 8 / 9: the opponent's own pack and the common one")
	b.vm.packs[FighterMotion.PACK_OWN + FighterMotion.PACK_SIDE] = PackedInt32Array([10, 20, 30])
	b.vm.packs[FighterMotion.PACK_COMMON] = PackedInt32Array([7, 8])
	check(b.vm.clip_frames(p1, EeMem.s16v(0x8002)) == 30 and b.vm.clip_frames(p1, EeMem.s16v(0x9001)) == 8,
			"a mirrored clip's frames come from the opponent's pack (bank 8) or the common one (bank 9)")
	check(FighterPose.bank_of(0x8002) == FighterPose.BANK_OPP and FighterPose.bank_of(0x9001) == 1 and FighterPose.bank_of(0x2005) == 2
			and FighterPose.bank_of(0x0003) == 0, "the pose's bank of a clip id: 8 the opponent's, 9 the common pack")
	var c := MotionVM.ch(p1, 1)
	m.w16(c + 2, 0x112)                                   # the thrower's motion runs on channel 1
	m.w32(p1 + MotionVM.F_CUR, c)
	b.vm.apply_record_flags(p1, c)                        # its start: the flags' snapshot (0x1c off)
	MotionCmd.throw_hold(b.vm, p1, 0x245c, 0x338)
	check(m.u8(p1 + MotionVM.F_FLAGS + 0x1c) == 1 and (m.u64(c + MotionVM.CH_RESTORE) >> 0x1c) & 1 == 1
			and (m.u64(c + 0x3f0) >> 0x1c) & 1 == 0, "THROW_HOLD raises flag 0x1c and marks it in the channel's restore mask")
	b.vm.restore_record_flags(p1, c)                      # the throw motion ends (FUN_001b3c50)
	check(m.u8(p1 + MotionVM.F_FLAGS + 0x1c) == 0, "the thrower's flag 0x1c falls with its motion")
	b.dispose()


## Regression with the assets: a throw from the pads (Mitsurugi's A+G at close range, the motion_pads1 scenario) holds the
## victim in its thrown motion for more than a tick and the thrower's flag 0x1c falls again when its throw motion ends.
func _throw_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 0.9)
	var m := (t[0] as Bout).m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	for k in 30:
		_tick(t, 0, 0)
	var held := 0
	var rose := -1
	var fell := -1
	var victim := -1
	for k in 400:
		_tick(t, FighterMotion.PAD_A | FighterMotion.PAD_G if k < 3 else 0, 0)
		var thrown := m.u8(p1 + MotionVM.F_FLAGS + 0x1c) != 0
		if thrown and rose < 0:
			rose = k
			victim = m.s16(MotionVM.ch(p2, 1) + 2)
		if rose >= 0 and fell < 0:
			if not thrown:
				fell = k
			elif m.s16(MotionVM.ch(p2, 1) + 2) == victim:
				held += 1
	print("A+G at 0.9 m: flag 0x1c from tick %d to %d, victim motion 0x%x held %d ticks" % [rose, fell, victim, held])
	check(rose >= 0, "Mitsurugi's A+G catches the opponent (flag 0x1c)")
	check(held > 30, "the victim stays in its thrown motion (%d ticks)" % held)
	check(fell > rose, "the thrower's flag 0x1c falls after the throw (tick %d)" % fell)
	_free(t)


func _bout(a: Array, b: Array, d: float) -> Array:
	return harness.bout(a, b, d)


func _tick(t: Array, p1: int, p2: int) -> void:
	BoutHarness.tick(t, p1, p2)


func _free(t: Array) -> void:
	BoutHarness.free_bout(t)


func _hit_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 1.2)
	var bout: Bout = t[0]
	bout.stage_table = BoutHarness.stage_table("stage_0102.glb")     # with the stage push (its globals must survive FootSteps)
	var m := bout.m
	var p2 := MotionVM.P2
	for k in 30:                                            # both stand
		_tick(t, 0, 0)
	check(m.f32(p2 + 0x3a0c) == 240.0, "full life before the attack")
	var hit_at := -1
	var react := -1
	var hud := BoutHud.new()                                # the HUD reads the bout after each tick, as the viewer's
	hud.step(bout.vm, bout.round.fighters)
	var drop_bits := -1                                     # P2's HUD bits on the tick its bar drops
	var drop_marks := 0                                     # the HUD's chips, stored length and recoverable chips then
	m.wf(p2 + RoundFlow.BAR, m.f32(p2 + 0x3a0c))            # the bar full, as after the intro the harness skips (it fills from 0)
	hud.step(bout.vm, bout.round.fighters)
	var posed := {}                                         # Bout.posed of the scripts' commands: [side, mask] -> their number
	for k in 90:
		var bar := m.f32(p2 + RoundFlow.BAR)
		_tick(t, FighterMotion.PAD_A if k < 3 else 0, 0)
		hud.step(bout.vm, bout.round.fighters)
		if drop_bits < 0 and m.f32(p2 + RoundFlow.BAR) < bar:
			drop_bits = m.u32(p2 + HitReact.HUD_BITS)
			drop_marks = hud.chips.size() + hud.keeps.size() + int(hud.stored[1] > 0.0)
		for s in bout.sides:
			for e in s.effects:
				posed[[s.side, e[4]]] = int(posed.get([s.side, e[4]], 0)) + 1
				check(e[4] != 3 or m.s32(p2 + HitResolve.RESULT) != 0, "a command after both poses comes with the hit (tick %d)" % k)
		if hit_at < 0 and m.s32(p2 + HitResolve.RESULT) != 0:
			hit_at = k
		var r1 := m.s16(MotionVM.ch(p2, 1) + 2)              # the reaction runs on channel 1 (HitReact: entry slots 0 / 1)
		if react < 0 and r1 != -1 and (r1 >> 12) == 2:
			react = r1
	print("A at 1.2 m: contact at tick %d (result %d), P2 life %.2f, reaction motion 0x%x, unported %s" % [hit_at,
			m.s32(p2 + HitResolve.RESULT), m.f32(p2 + 0x3a0c), react, bout.vm.unknown.keys()])
	check(hit_at >= 0, "P1's A reaches P2 (contact pass)")
	check(m.f32(p2 + 0x3a0c) < 240.0, "the hit takes P2's life")
	check(react >= 0x2000, "P2 plays a reaction motion of bank 2")
	# regression: the reaction starts its scripts after the frame's poses, whose matrices their commands read (commands_forced3.json,
	# frame 382); the port gave every command the frame before's
	check(int(posed.get([0, 0], 0)) > 0, "P1's step runs its script before both poses (%s)" % posed)
	check(int(posed.get([1, 3], 0)) > 0, "P2's reaction runs its script after both (%s)" % posed)
	check(not posed.has([0, 1]) and not posed.has([0, 2]) and not posed.has([1, 0]) and not posed.has([1, 2]),
			"P2's step comes after P1's pose (%s)" % posed)
	check(m.f32(MotionVM.P1 + 0x3a0c) == 240.0, "P1 keeps its life")
	check(drop_bits > 0 and drop_marks > 0, "the hit's bit stands on the tick the bar drops (ai_standard1.json), so the HUD "
			+ "marks the loss (bits 0x%x, %d chips / keeps)" % [drop_bits, drop_marks])
	check(m.u32(p2 + HitReact.HUD_BITS) == 0, "and does not stay after the hit (HitReact.clear_hud_bits at each tick's head)")
	hud.free()
	var p2_hits := bout.hits.entries.filter(func(e): return int(e.side) == 1 and int(e.type) != 0)
	check(not p2_hits.is_empty() and bout.hits.entries.all(func(e): return int(e.side) == 1),
			"the hit log holds P2's hit and nothing of P1 (%d entries)" % bout.hits.entries.size())
	var ov: Array = bout.m.overlaps()
	check(ov.is_empty(), "no region of the bout's memory hides another (%s)" % [ov.map(func(p): return "0x%x / 0x%x" % [p[0], p[1]])])
	_free(t)


## The same pads give the same bout: the fighter objects equal at every tick (the pose, the VM, the world step, the 2ND task).
func _replay_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var pads := []
	for k in 120:
		var a := FighterMotion.PAD_FORWARD if k < 30 else (FighterMotion.PAD_A if k % 20 < 2 else 0)
		var b := FighterMotion.PAD_B if k % 25 < 2 else (FighterMotion.PAD_G if k > 60 else 0)
		pads.append([a, b])
	var runs := []
	for run in 2:
		var t := _bout(mitsu, mitsu, 2.0)
		var bout: Bout = t[0]
		var hashes := PackedStringArray()
		for p in pads:
			_tick(t, p[0], p[1])
			var h := HashingContext.new()
			h.start(HashingContext.HASH_SHA256)
			h.update(bout.m.region(MotionVM.P1))
			h.update(bout.m.region(MotionVM.P2))
			hashes.append(h.finish().hex_encode())
		runs.append(hashes)
		_free(t)
	var first := -1
	for k in pads.size():
		if runs[0][k] != runs[1][k]:
			first = k
			break
	check(first < 0, "the replay equals the first run (first difference at tick %d)" % first)


## Mitsurugi against Mina: each side's root motion and base turn come from its own pack.
func _sides_test() -> void:
	var t := _bout(["fighter_0008.glb", "motions_0608.glb"], ["fighter_0014.glb", "motions_0610.glb"], 3.0)
	var bout: Bout = t[0]
	check(bout._lib(FighterMotion.PACK_OWN) == (t[1] as FighterRig).lib, "P1's pack is its own clips")
	check(bout._lib(FighterMotion.PACK_OWN + FighterMotion.PACK_SIDE) == (t[2] as FighterRig).lib, "P2's pack is its own clips")
	check(bout._lib(FighterMotion.PACK_COMMON) == FighterRig.common().lib, "the common pack")
	check(bout.m.u32(MotionVM.P1 + MotionVM.F_KH11) != bout.m.u32(MotionVM.P2 + MotionVM.F_KH11), "a KH11 table per side")
	check(bout.m.u16(MotionVM.P2 + MotionVM.F_ID) == 2 and bout.m.u16(MotionVM.P1 + MotionVM.F_ID) == 1, "the fighter ids")
	# regression: each side re-mapped the shared command / reaction tables, so a side without them (an older motions glb)
	# replaced the first side's tables with nothing
	var lone := Bout.new()
	var kx: Dictionary = (t[1] as FighterRig).kh11.duplicate()
	lone.add(kx, Vector3(-1, 0, 0), 0.25)
	kx.erase("reactions")
	kx.erase("commands")
	lone.add(kx, Vector3(1, 0, 0), 0.75)
	var tbl := lone.m.u32(MotionVM.P1 + HitReact.TABLE)
	check(tbl != 0 and lone.m.has(tbl, 0x34) and lone.m.has(FighterMotion.COMMANDS_AT, 4), "the first side keeps the shared tables")
	lone.dispose()
	# regression: the look's rate took P1's weight for both sides (and none in a loaded state: a division by zero, NaN heads)
	var l1: Dictionary = (t[1] as FighterRig).fm.look_params()
	var l2: Dictionary = (t[2] as FighterRig).fm.look_params()
	check(is_equal_approx(l1.rate, FighterMotion.LOOK_RATE * 65.0 / 70.0) and is_equal_approx(l2.rate, FighterMotion.LOOK_RATE * 65.0 / 48.0),
			"each side's look rate by its own weight (Mitsurugi 70, Mina 48 kg): %.4f / %.4f" % [l1.rate, l2.rate])
	# the other fighter's breath (StageBreath side 1) takes its mouth from its own face bones and its own state
	var r2 := t[2] as FighterRig
	var face: Array = r2.extras.get("sc3_face", [])
	if not face.is_empty():
		var rec: Dictionary = face[0]
		var b := r2.skeleton.find_bone(String(rec.bone))
		var want := r2.skeleton.global_transform * r2.skeleton.get_bone_global_pose(b)
		check(b >= 0 and r2.face_slot(int(rec.index) + 2).origin.distance_to(want.origin) < 1e-5, "P2's face slot is its face bone")
		# regression: the special trail samplers' eyes (matrix slots 64 / 72) are face bones, not a weapon slot's root fallback
		for r in face:
			if int(r.index) + 2 > FighterFx.WEAPON_LAST:
				var fb := r2.skeleton.find_bone(String(r.bone))
				var fw := r2.skeleton.global_transform * r2.skeleton.get_bone_global_pose(fb)
				check(r2.slot_world(int(r.index) + 2).origin.distance_to(fw.origin) < 1e-5, "slot %d: face bone %s" % [int(r.index) + 2, r.bone])
				break
	check(r2.slot_world(0x7fff).is_equal_approx(r2.slot_world(1)), "a slot past the face bones: the root's, no recursion")
	check(r2.state() == [bout.m.s16(MotionVM.P2 + 0x2320), bout.m.s16(MotionVM.P2 + 0x232e)], "P2's breath state is its own")
	for k in 60:
		_tick(t, FighterMotion.PAD_FORWARD, FighterMotion.PAD_FORWARD)
	var x1: float = bout.m.f32(MotionVM.P1 + 0x4420)
	var x2: float = bout.m.f32(MotionVM.P2 + 0x4420)
	print("walking toward each other for 60 ticks: P1 x %.3f, P2 x %.3f" % [x1, x2])
	check(x1 > -1.5 and x2 < 1.5 and x2 - x1 > 0.4, "both walk forward and the body push keeps them apart")
	_free(t)


## RoundFlow (docs/06-combat-logic.md 2 / 2.1) on the phases alone: the clock, the round-end decision and the rounds.
## Regression (needs no assets): a bout over a loaded state whose fighters lack the run clock's rate (+0x517c, which the motion
## captures do not hold) divided by zero at the first fight frame of an attract bout in mode 1 with DAT_00419d12 = 0 (SC3_FREE);
## Bout.boot_clocks gives it the boot's 60 and keeps a captured one.
func _loaded_clock_test() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	m.w32(MotionVM.P2 + RoundFlow.RUN_CLOCK, 30)
	var vm := MotionVM.new(m)
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	m.w32(MotionVM.g(MotionVM.G_HUMAN), MotionVM.P1)
	var bout := Bout.new(vm)
	check(m.s32(MotionVM.P1 + RoundFlow.RUN_CLOCK) == StandardRun.TICKS, "a loaded state without the run clock's rate takes the boot's 60")
	check(m.s32(MotionVM.P2 + RoundFlow.RUN_CLOCK) == 30, "a loaded state's own run clock rate stays")
	bout.round.run_clock()
	check(m.s32(MotionVM.P1 + RoundFlow.RUN_CLOCK + 16) == 1, "the loaded bout's run clock ticks (%d)" % m.s32(MotionVM.P1 + RoundFlow.RUN_CLOCK + 16))
	bout.dispose()


## sc3_round_end_decide's match end after a draw (B03 0x1b0474 .. 0x1b06dc).  Both sides hold their rounds: Standard and versus play
## one more round, the sudden death (10 seconds, a round off both sides' wins at its phase 1, the damage x4 of
## test_hit_react.gd); its draw the human wins, versus' the side that does not hold the cabinet; Legend's first draw the human.  One side
## holds them: the match is its, the result one-sided.  Regression: the port ended the drawn match for P2 with no result code.
func _sudden_death_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	# [mode, humans, incumbent side, the wins before the draw, a sudden death first, the winner, the result code]
	for c in [[1, [true, false], 0, [1, 1], true, 0, RoundFlow.MATCH_WIN], [1, [false, true], 1, [1, 1], true, 1, RoundFlow.MATCH_WIN],
			[0xd, [true, true], 0, [1, 1], true, 1, RoundFlow.MATCH_VERSUS], [0xd, [true, true], 1, [1, 1], true, 0, RoundFlow.MATCH_VERSUS],
			[RoundFlow.MODE_LEGEND, [true, false], 0, [1, 1], false, 0, RoundFlow.MATCH_WIN],
			[1, [true, false], 0, [0, 1], false, 1, RoundFlow.MATCH_LOSS], [1, [true, false], 0, [1, 0], false, 0, RoundFlow.MATCH_WIN]]:
		var t := _bout(mitsu, mitsu, 3.0)
		var b: Bout = t[0]
		var r := b.round
		var m := b.m
		var what := "mode 0x%x, humans %s, wins %s" % [c[0], c[1], c[3]]
		m.w16(MotionVM.g(HitReact.G_MODE_ID), c[0])
		b.set_humans(c[1])
		b.set_incumbent(c[2])
		m.w16(p1 + RoundFlow.WINS, c[3][0])
		m.w16(p2 + RoundFlow.WINS, c[3][1])
		var sudden := MotionVM.g(BattleText.G_SUDDEN)
		if c[4]:
			_double_ko(r)
			check(m.s32(sudden) == 1 and r.vm.gs8(RoundFlow.G_WINNER) == -1 and r.vm.gs8(RoundFlow.G_MATCH_CODE) == 0
					and m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 0xa, "%s: a sudden death, no winner, no code" % what)
			_steps_in(r, 3)
			_steps_in(r, 5)
			check(not r.match_over and r.phase() == RoundFlow.NEXT_ROUND, "%s: one more round" % what)
			r.step()
			check(r.phase() == 1 and r.seconds() == RoundFlow.SUDDEN_TIME and m.s16(p1 + RoundFlow.WINS) == 1
					and m.s16(p2 + RoundFlow.WINS) == 1, "%s: its 10 seconds, a round off both sides" % what)
			_steps_in(r, 1)
		_double_ko(r)
		check(r.vm.gs8(RoundFlow.G_WINNER) == c[5] and r.vm.gs8(RoundFlow.G_LOSER) == 1 - int(c[5])
				and r.vm.gs8(RoundFlow.G_MATCH_CODE) == c[6] and m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 1,
				"%s: the draw to side %d with the code %d, a one-sided K.O. (%d, %d, %d)" % [what, c[5], c[6],
				r.vm.gs8(RoundFlow.G_WINNER), r.vm.gs8(RoundFlow.G_MATCH_CODE), m.s16(MotionVM.g(RoundFlow.G_RESULT))])
		_steps_in(r, 3)
		_steps_in(r, 4)
		_steps_in(r, 5)
		check(r.match_over and r.winner == c[5], "%s: the match over for side %d (%d)" % [what, c[5], r.winner])
		r.match_reset()
		check(m.s32(sudden) == 0, "the match reset ends the sudden death")
		_free(t)


## Both fighters' K.O. in the fight phase, decided by the next frame.
func _double_ko(r: RoundFlow) -> void:
	for f in r.fighters:
		r.m.w32(f + RoundFlow.RESULT, 1)
	r.step()


func _round_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	var bout: Bout = t[0]
	var r := bout.round
	var m := bout.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	check(r.phase() == 2 and r.seconds() == 40, "the fight phase with the default 40 s")
	r.step()
	check(r.seconds() == 39, "the first frame borrows a second (39 s and 59 ticks: %d)" % r.seconds())
	for k in 59:
		r.step()
	check(r.seconds() == 39 and m.s32(MotionVM.g(RoundFlow.CLOCK) + 16) == 0, "60 frames take one second")
	for k in 40 * 60:
		if r.phase() != 2:
			break
		r.step()
	check(m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 0xc and r.phase() == 3, "time up at equal life: a draw (0xc)")
	check(m.s16(p1 + RoundFlow.WINS) == 1 and m.s16(p2 + RoundFlow.WINS) == 1, "a draw gives both a round")
	check(r.vm.gs8(RoundFlow.G_WINNER) == -1, "a draw has no winner")
	var n3 := _steps_in(r, 3)
	var n5 := _steps_in(r, 5)
	check(r.victory_view == RoundFlow.VIEW_DRAW, "a draw's phase 5: the director's mode 0xb (%d)" % r.victory_view)
	check(n3 == RoundFlow.HOLD + 2 and n5 == RoundFlow.NEXT_DRAW + 1, "a draw holds phase 3 until its timer passes 90 (the -1 frame included) and phase 5 for 160 (%d, %d)" % [n3, n5])
	# phase 10: one tick with the old round's state (C capture ai_standard2.json / ai_training3.json: time -1, the result still
	# set, the round's number already the next one's), then the set-up and phase 1's frame 0 in one frame (regression: the port
	# set the round up a tick early, in phase 5's last frame)
	check(r.phase() == RoundFlow.NEXT_ROUND and r.vm.gs32(RoundFlow.G_PHASE_TIME) == -1 and r.seconds() == 0
			and m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 0xc and m.s32(MotionVM.g(RoundFlow.G_ROUND)) == 2
			and r.vm.gs16(RoundFlow.G_ROUND_SHOWN) == 1, "phase 10 holds the old round for a tick")
	r.world_age = RoundFlow.WORLD_AGE_MAX
	r.step()
	check(r.phase() == 1 and r.vm.gs32(RoundFlow.G_PHASE_TIME) == 0 and r.seconds() == 40
			and m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 0 and r.vm.gs16(RoundFlow.G_ROUND_SHOWN) == 2,
			"round 2: phase 1's frame 0, the round set up, the clock reset")
	check(r.world_runs() and r.world_age == RoundFlow.WORLD_AGE_MAX, "the world runs on between the rounds")
	var n1 := _steps_in(r, 1)
	check(r.phase() == 2 and n1 == RoundFlow.INTRO, "the intro leads to the fight after 120 frames (%d)" % n1)
	# time up with less life: the other fighter's round
	m.wf(p1 + RoundFlow.LIFE, 100.0)
	m.w32(p1 + RoundFlow.RESULT, 4)
	m.w32(p2 + RoundFlow.RESULT, 4)
	r.step()
	check(m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 4 and m.s16(p2 + RoundFlow.WINS) == 2 and m.s16(p1 + RoundFlow.WINS) == 1,
			"time up: the fighter with more life x scale takes the round")
	check(m.s32(p1 + RoundFlow.RESULT) == 4 and m.s32(p2 + RoundFlow.RESULT) == 0, "the loser keeps its result")
	check(r.vm.gs8(RoundFlow.G_WINNER) == 1 and r.vm.gs8(RoundFlow.G_LOSER) == 0, "P2 won the round")
	n3 = _steps_in(r, 3)
	r.step()                                            # phase 5's frame 0: FUN_001ad970's victory scripts
	check(m.s16(MotionVM.ch(p2, 0) + 2) & 0xffff == 0x1000 and m.s16(MotionVM.ch(p1, 0) + 2) & 0xffff == 0x2000
			and m.s16(MotionVM.ch(p2, 1) + 2) == -1, "the winner plays 0x1000, the loser 0x2000, channel 1 stopped")
	check(r.victory_view == RoundFlow.VIEW_VICTORY and r.victory_fighter == p2 and r.victory_record == 10,
			"time up: the victory camera on the winner with record 10 (%d, %d)" % [r.victory_view, r.victory_record])
	check(m.s32(p1 + RoundFlow.F_SHOWN) == 0 and m.s32(p2 + RoundFlow.F_SHOWN) == 1, "the loser is hidden (FUN_001e1c28(o, 0))")
	check(r.vm.gs8(RoundFlow.G_MATCH_CODE) == 0, "mode 9 leaves the result code 0")
	n5 = _steps_in(r, 5) + 1
	check(n3 == RoundFlow.HOLD_WINNER + 2 and n5 == RoundFlow.NEXT_WINNER + 1, "with a winner 180 and 355 frames (%d, %d)" % [n3, n5])
	check(r.match_over and r.winner == 1, "two rounds won end the match")
	# FUN_001b0ac0: a button after 10 frames of phase 5 ends its wait
	var sk := _bout(mitsu, mitsu, 3.0)
	var ru: RoundFlow = (sk[0] as Bout).round
	(sk[0] as Bout).m.w32(p2 + RoundFlow.RESULT, 1)
	ru.step()
	_steps_in(ru, 3)
	for k in RoundFlow.SKIP_AFTER + 1:
		ru.step()
	ru.skip_pressed = true
	ru.step()
	check(ru.phase() == RoundFlow.NEXT_ROUND, "a button skips the victory wait (phase %d)" % ru.phase())
	_free(sk)
	_free(t)
	# K.O., perfect and ring out on fresh bouts: [P2's result, P1's life, P2's life, the round result]
	for c in [[1, 200.0, 0.0, 1], [1, 240.0, 0.0, 2], [3, 200.0, 150.0, 3]]:
		var u := _bout(mitsu, mitsu, 3.0)
		var b: Bout = u[0]
		b.m.w32(p2 + RoundFlow.RESULT, c[0])
		b.m.wf(p1 + RoundFlow.LIFE, c[1])
		b.m.wf(p2 + RoundFlow.LIFE, c[2])
		b.round.step()
		check(b.m.s16(MotionVM.g(RoundFlow.G_RESULT)) == c[3] and b.m.s16(p1 + RoundFlow.WINS) == 1
				and b.m.s16(p2 + RoundFlow.WINS) == 0, "P2 result %d: round result %d, P1's round" % [c[0], c[3]])
		_free(u)


## The battle start (docs/03 2.4.1, RoundFlow.battle_start): phase 6 the stage intro (360 frames, both hidden, the flags, the
## music title, the narrator at frame 40, the human's skip prompt past frame 20), phase 7 the entrances (P1 then P2, each shown
## alone with 0x1000 for 240 frames, the director's turn at its frame 1), phase 1 with both drawn and the HUD, then the fight;
## the human's Start skips both phases and the computer's does not; after a continue only that side enters; Legend and mode 0x13.
## Phase 5's scene (FUN_001ad970) and the match's result code (FUN_001af948; regression: the code was never written, the loser
## stayed drawn, the camera kept the bout's views and an attract bout's decision went on to the round wins): the camera records
## by the result code, the round result and the winner's life; the codes by mode; a Standard match's end; a Legend human's
## lost scene; the attract bout's early stop.
func _victory_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	var b: Bout = t[0]
	var r := b.round
	var m := b.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var code := MotionVM.g(RoundFlow.G_MATCH_CODE)
	for c in [[1, 240.0, 7], [1, 200.0, 8], [2, 100.0, 9], [1, 30.0, 10], [3, 50.0, 7], [4, 50.0, 10], [0xc, 50.0, 7]]:
		m.w16(MotionVM.g(RoundFlow.G_RESULT), c[0])
		m.wf(p1 + RoundFlow.LIFE, c[1])
		check(r.victory_record_id(p1, p2) == c[2], "code 0, round result %d, life %d: record %d (%d)" % [c[0], c[1], c[2],
				r.victory_record_id(p1, p2)])
	var id := m.s16(p1 + 0x2322)
	m.w8(code, RoundFlow.MATCH_WIN)
	m.w16(p2 + RoundFlow.WINS, 0)
	m.w32(MotionVM.g(RoundFlow.G_FRAMES), 6)
	check(r.victory_record_id(p1, p2) == 3, "a straight run win: record (frames & 3) + 1")
	m.w16(p1 + 0x2322, 0xd)
	check(r.victory_record_id(p1, p2) == 0x13, "fighter 0xd: record 0x13 for the draws 2 / 3")
	m.w16(p1 + 0x2322, 0xc)
	check(r.victory_record_id(p1, p2) == 2, "fighter 0xc: record 2")
	m.w16(p1 + 0x2322, id)
	m.w16(p2 + RoundFlow.WINS, 1)
	check(r.victory_record_id(p1, p2) == 5, "the opponent took a round: record 5")
	m.w8(code, RoundFlow.MATCH_LOSS)
	m.w16(p1 + RoundFlow.WINS, 1)
	check(r.victory_record_id(p1, p2) == 10, "the computer's match won: record 10")
	m.w16(p1 + RoundFlow.WINS, 0)
	check(r.victory_record_id(p1, p2) == 8, "code 4 without a round: record 8")
	m.w8(code, 0x15)                                      # a console code: the class by FUN_003046c8 (RoundFlow.console_state)
	m.w32(MotionVM.g(RoundFlow.G_FRAMES), 6)
	check(r.console_state() == 3 and r.victory_record_id(p1, p2) == 3,
			"code 0x15 without the console's block: class 0, record (frames & 3) + 1 (%d)" % r.victory_record_id(p1, p2))
	var blk := 0x1f80000                                  # a made-up console block: count 1, state byte 1 -> class 1
	m.alloc(blk, 0xb020)
	if not m.has(MotionVM.g(RoundFlow.G_CONSOLE_STATE), 4):
		m.alloc(MotionVM.g(RoundFlow.G_CONSOLE_STATE), 4)
	m.w32(MotionVM.g(RoundFlow.G_CONSOLE_STATE), blk)
	m.w16(blk + RoundFlow.CONSOLE_COUNT, 1)
	m.w8(blk + RoundFlow.CONSOLE_BYTE, 1)
	check(r.console_state() == 1 and r.victory_record_id(p1, p2) == 5, "code 0x15 with state 1: class 1, record 5")
	m.w8(blk + RoundFlow.CONSOLE_BYTE, 2)
	check(r.victory_record_id(p1, p2) == 3, "code 0x15 with state 2: class 0")
	m.w32(MotionVM.g(RoundFlow.G_CONSOLE_STATE), 0)
	m.w8(code, 0xd)
	check(r.victory_record_id(p1, p2) == 0, "code 0xd: record 0 (the director draws one)")
	check(r.victory_variant(0, 0) == RoundFlow.VARIANT_LOST, "code 0xd: the victory variant 4")
	b.set_humans([true, false])
	var mode := MotionVM.g(HitReact.G_MODE_ID)
	var battle := MotionVM.g(RoundFlow.G_BATTLE)
	m.w16(mode, 1)
	m.w16(battle, 3)
	check(r.match_code(0) == RoundFlow.MATCH_WIN and r.match_code(1) == RoundFlow.MATCH_LOSS, "Standard: 3 for the human, 4 else")
	m.w16(battle, 9)
	check(r.match_code(0) == RoundFlow.MATCH_CLEARED and r.match_code(1) == RoundFlow.MATCH_LOSS, "the last battle: 5 won, 4 lost")
	m.w16(mode, RoundFlow.MODE_LEGEND)
	m.w16(battle, 2)
	check(r.match_code(1) == RoundFlow.MATCH_LOSS and r.match_code(0) == RoundFlow.MATCH_WIN, "Legend before its last battle: 4 / 3")
	m.w16(battle, 8)
	check(r.match_code(1) == RoundFlow.MATCH_CLEARED, "Legend's last battle: 5 whoever won")
	for c in [[0xd, RoundFlow.MATCH_VERSUS], [RoundFlow.MODE_TRAINING, RoundFlow.MATCH_CLEARED], [0xb, 0x10], [3, 0xe], [9, 0]]:
		m.w16(mode, c[0])
		check(r.match_code(0) == c[1], "mode %d: code %d (%d)" % [c[0], c[1], r.match_code(0)])
	var ops := OperatorSettings.new()
	ops.event_mode = true
	b.set_settings(ops)
	m.w16(mode, 0xd)
	check(r.match_code(0) == RoundFlow.MATCH_CLEARED, "versus under the operator's EVENT MODE: code 5 (%d)" % r.match_code(0))
	b.set_settings(OperatorSettings.new())
	check(r.match_code(0) == RoundFlow.MATCH_VERSUS, "versus without EVENT MODE: code 1")
	_free(t)
	# a Standard match's last round: the code at the decision, the scene on the human's win
	var u := _bout(mitsu, mitsu, 3.0)
	b = u[0]
	r = b.round
	m = b.m
	b.set_humans([true, false])
	m.w16(MotionVM.g(HitReact.G_MODE_ID), 1)
	for f in [p1, p2]:
		m.w32(f + RoundFlow.NEEDED, 1)
	m.w32(p2 + RoundFlow.RESULT, 1)
	m.wf(p1 + RoundFlow.LIFE, 200.0)
	m.wf(p2 + RoundFlow.LIFE, 0.0)
	r.step()
	check(r.vm.gs8(RoundFlow.G_MATCH_CODE) == RoundFlow.MATCH_WIN, "the human's match won in battle 1: code 3 (%d)"
			% r.vm.gs8(RoundFlow.G_MATCH_CODE))
	_steps_in(r, 3)
	_steps_in(r, 4)
	r.step()
	var n := r.vm.gs32(RoundFlow.G_FRAMES) & 3
	check(r.phase() == 5 and r.victory_view == RoundFlow.VIEW_VICTORY and r.victory_fighter == p1 and r.victory_record == n + 1,
			"a straight win's scene on the human with record %d (%d)" % [n + 1, r.victory_record])
	check(m.s32(p2 + RoundFlow.F_SHOWN) == 0 and r.victory_variant(0, 0) == 0, "the loser hidden, the variant 0")
	_free(u)
	# Legend: the human lost, the scene is still the human's (variant 4), the winner hidden
	var v := _bout(mitsu, mitsu, 3.0)
	b = v[0]
	r = b.round
	m = b.m
	b.set_humans([true, false])
	m.w16(MotionVM.g(HitReact.G_MODE_ID), RoundFlow.MODE_LEGEND)
	for f in [p1, p2]:
		m.w32(f + RoundFlow.NEEDED, 1)
	m.w32(p1 + RoundFlow.RESULT, 1)
	m.wf(p1 + RoundFlow.LIFE, 0.0)
	m.wf(p2 + RoundFlow.LIFE, 200.0)
	r.step()
	_steps_in(r, 3)
	_steps_in(r, 4)
	r.step()
	check(r.vm.gs8(RoundFlow.G_WINNER) == 1 and r.victory_fighter == p1 and r.victory_variant(0, 1) == RoundFlow.VARIANT_LOST
			and r.victory_variant(1, 1) == 0 and m.s16(MotionVM.ch(p1, 0) + 2) & 0xffff == 0x1000
			and m.s16(MotionVM.ch(p2, 0) + 2) & 0xffff == 0x2000,
			"Legend: the human who lost plays 0x1000 with the variant 4, the winner 0x2000")
	check(m.s32(p2 + RoundFlow.F_SHOWN) == 0 and r.victory_record == 8, "the winner hidden; code 4 without a round: record 8 (%d)"
			% r.victory_record)
	_free(v)
	# the attract bout (kind 2): the decision stops after the round result, winner P1, no round won, the results kept
	var w := _bout(mitsu, mitsu, 3.0)
	b = w[0]
	r = b.round
	m = b.m
	b.set_mode(9, 2)
	m.w32(p1 + RoundFlow.RESULT, 1)
	m.wf(p1 + RoundFlow.LIFE, 0.0)
	m.wf(p2 + RoundFlow.LIFE, 200.0)
	r.step()
	check(r.phase() == 3 and m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 1 and r.vm.gs8(RoundFlow.G_WINNER) == 0
			and r.vm.gs8(RoundFlow.G_LOSER) == 1, "the attract's decision: winner 0 / loser 1 whoever won")
	check(m.s16(p1 + RoundFlow.WINS) == 0 and m.s16(p2 + RoundFlow.WINS) == 0 and m.s32(p1 + RoundFlow.RESULT) == 1,
			"no round won and the results kept")
	_free(w)


func _battle_start_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	var bout: Bout = t[0]
	var r := bout.round
	var m := bout.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	var shown := func(f: int) -> bool: return m.s32(f + RoundFlow.F_SHOWN) != 0
	check(shown.call(p1) and shown.call(p2) and m.s32(p1 + RoundFlow.F_READY) == 1, "a loaded fighter is drawn and ready")
	bout.set_mode(1)
	bout.set_humans([true, false])
	bout.set_stage(3, 1)
	check(m.s32(MotionVM.g(Bout.G_STAGE_WORD)) == 0x103 and r.vm.gs32(RoundFlow.G_STAGE) == 3, "the stage words (id | layout << 8)")
	bout.battle_start()
	check(r.phase() == 6, "a game's bout starts with the stage intro")
	var stops := []                                          # regression: the phases' ends and starts let the sounds before them ring on
	var step := [0]
	r.on_system_sounds = func() -> void: stops.append([step[0], "system"])
	r.on_side_sounds = func(f: int) -> void: stops.append([step[0], r.fighters.find(f)])
	r.step()
	check(not shown.call(p1) and not shown.call(p2) and m.s16(MotionVM.g(RoundFlow.G_HUD)) == 0, "frame 0 hides both and the HUD")
	check(m.s32(p1 + RoundFlow.F_ENTER) == 1 and m.s32(p2 + RoundFlow.F_ENTER) == 1, "mode 1: both have to enter")
	check(r.music_title == RoundFlow.MUSIC_TITLES[3], "the stage's music title (0x%x)" % r.music_title)
	r.step()
	check(m.s32(p1 + RoundFlow.F_ENTER) == -1 and m.s32(p2 + RoundFlow.F_ENTER) == 1, "frame 1: the first flag at 1 becomes -1")
	var lines := []
	var prompt_at := -1
	var n6 := 2
	while r.phase() == 6 and n6 < 1000:
		step[0] = n6
		r.step()
		if r.narrator >= 0:
			lines.append([r.vm.gs32(RoundFlow.G_PHASE_TIME), r.narrator])
		if r.skip_prompt and prompt_at < 0:
			prompt_at = r.vm.gs32(RoundFlow.G_PHASE_TIME)
		n6 += 1
	check(lines.size() == 1 and lines[0][0] == RoundFlow.NARRATOR_AT and lines[0][1] >= RoundFlow.NARRATOR_GENERIC
			and lines[0][1] < 0x80, "one narrator line at frame 40 (%s)" % [lines])
	check(prompt_at == RoundFlow.STAGE_INTRO_WAIT + 1, "the skip prompt from frame 21 (%d)" % prompt_at)
	check(n6 == RoundFlow.STAGE_INTRO + 1 and r.phase() == 7, "360 frames of stage intro (%d)" % n6)
	check(stops == [[n6 - 1, "system"]], "its last frame alone stops the system's sounds (%s)" % [stops])
	stops.clear()
	step[0] = 0
	r.step()
	check(stops == [[0, "system"]], "phase 7's frame 0 does too (%s)" % [stops])
	check(shown.call(p1) and not shown.call(p2) and m.s16(MotionVM.ch(p1, 0) + 2) & 0xffff == 0x1000,
			"phase 7: P1 enters alone with 0x1000")
	r.step()
	check(r.entering == p1, "the director turns to P1 at its frame 1")
	var p2_in := -1
	var n7 := 2
	while r.phase() == 7 and n7 < 1000:
		step[0] = n7
		r.step()
		if r.entering == p2:
			p2_in = r.vm.gs32(RoundFlow.G_PHASE_TIME)
			check(not shown.call(p1) and shown.call(p2) and m.s16(MotionVM.ch(p2, 0) + 2) & 0xffff == 0x1000
					and m.s32(p1 + RoundFlow.F_ENTER) == 0, "then P2 alone with 0x1000, P1's flag 0")
		n7 += 1
	check(p2_in == RoundFlow.ENTRANCE + 1, "P2's entrance from frame 240 (%d)" % p2_in)
	check(n7 == RoundFlow.ENTRANCES + 1 and r.phase() == 1, "480 frames of entrances (%d)" % n7)
	check(stops.size() == 1, "nothing stops while they enter (%s)" % [stops])
	stops.clear()
	step[0] = 0
	r.step()
	check(stops == [[0, 0], [0, 1]], "phase 1's frame 0 stops both sides' sounds (%s)" % [stops])
	check(shown.call(p1) and shown.call(p2) and m.s16(MotionVM.g(RoundFlow.G_HUD)) == 1,
			"phase 1: both drawn, the HUD, round 1 set up")
	check(_steps_in(r, 1) == RoundFlow.INTRO and r.phase() == 2, "then the round intro and the fight")
	_free(t)
	# the human's Start (Bout.step's pad) skips phase 6 past frame 20 and phase 7 past frame 10; the computer's does not
	var sk := _bout(mitsu, mitsu, 3.0)
	var bs: Bout = sk[0]
	bs.set_mode(1)
	bs.set_humans([true, false])
	bs.battle_start()
	for k in 30:
		_tick(sk, 0, RoundFlow.PAD_START)
	check(bs.round.phase() == 6, "the computer side's Start does not skip")
	_tick(sk, RoundFlow.PAD_START, 0)
	check(bs.round.phase() == 7, "the human's Start skips the stage intro (phase %d)" % bs.round.phase())
	for k in RoundFlow.SKIP_AFTER:
		_tick(sk, 0, 0)
	_tick(sk, RoundFlow.PAD_START, 0)
	check(bs.round.phase() == 1 and bs.m.s32(p1 + RoundFlow.F_ENTER) == 0 and bs.m.s32(p2 + RoundFlow.F_ENTER) == 0,
			"and the entrances, both flags 0 (phase %d)" % bs.round.phase())
	_free(sk)
	# after a continue: phase 7 at once, only the continuing side enters
	var c := _bout(mitsu, mitsu, 3.0)
	var bc: Bout = c[0]
	bc.set_mode(1)
	bc.set_humans([false, true])
	bc.battle_start(1)
	check(bc.round.phase() == 7, "a continue reloads into the entrances")
	bc.round.step()
	check(bc.m.s32(p2 + RoundFlow.F_SHOWN) != 0 and bc.m.s32(p1 + RoundFlow.F_SHOWN) == 0
			and bc.m.s16(MotionVM.ch(p2, 0) + 2) & 0xffff == 0x1000 and bc.m.s32(p1 + RoundFlow.F_ENTER) == 0,
			"only the continuing P2 enters")
	_free(c)
	# Legend: the human's flag from the run (0 after its first battle), the computer's 1; mode 0x13: nobody enters
	for case in [[Legend.MODE, 0, [0, 1]], [Legend.MODE, 1, [1, 1]], [RoundFlow.MODE_NO_ENTRANCE, 1, [0, 0]]]:
		var u := _bout(mitsu, mitsu, 3.0)
		var b: Bout = u[0]
		b.set_mode(case[0])
		b.set_humans([true, false])
		b.round.legend_enter = case[1]
		b.battle_start()
		b.round.step()
		var want: Array = case[2]
		check(b.m.s32(p1 + RoundFlow.F_ENTER) == want[0] and b.m.s32(p2 + RoundFlow.F_ENTER) == want[1],
				"mode 0x%x, run flag %d: the flags %s" % [case[0], case[1], [b.m.s32(p1 + RoundFlow.F_ENTER), b.m.s32(p2 + RoundFlow.F_ENTER)]])
		_free(u)


## A real K.O.: P2 with 5 life left takes P1's A; its 2ND task's life update sets result 1 and the round ends in a K.O.
func _ko_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 1.2)
	var bout: Bout = t[0]
	var m := bout.m
	for k in 30:
		_tick(t, 0, 0)
	m.wf(MotionVM.P2 + RoundFlow.LIFE, 5.0)
	m.wf(MotionVM.P2 + 0x3a18, 5.0)
	for k in 60:
		_tick(t, FighterMotion.PAD_A if k < 3 else 0, 0)
	print("K.O.: P2 life %.2f, result %d, round result %d, phase %d" % [m.f32(MotionVM.P2 + RoundFlow.LIFE),
			m.s32(MotionVM.P2 + RoundFlow.RESULT), m.s16(MotionVM.g(RoundFlow.G_RESULT)), bout.round.phase()])
	check(m.s16(MotionVM.g(RoundFlow.G_RESULT)) == 2 and m.s16(MotionVM.P1 + RoundFlow.WINS) == 1,
			"the hit K.O.s P2: P1's round, perfect (P1's life is full)")
	_free(t)


## A guarded hit pushes the guard back (regression: the guard reaction multiplied the knockback's x / z by 0, so the guard
## stood still where the game slides it back by +0x3ab0, motion_world2.json set 5 frame 246; FUN_001dacc0's guard case leaves
## its switch through `fVar31 = fVar36` = 1).
func _guard_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 1.2)
	var m := (t[0] as Bout).m
	var p2 := MotionVM.P2
	for k in 30:
		_tick(t, 0, FighterMotion.PAD_G)
	var seen := false
	for k in 40:
		_tick(t, FighterMotion.PAD_A if k < 3 else 0, FighterMotion.PAD_G)
		if m.s32(p2 + 0x3acc) == 1 and not seen:
			seen = true
			var v := Vector2(m.f32(p2 + 0x4470), m.f32(p2 + 0x4478))
			var kb := Vector2(m.f32(p2 + 0x3ab0), m.f32(p2 + 0x3ab8))
			check(kb.length() > 0.0 and v.distance_to(kb) < 1e-6, "the guard keeps the knockback's x / z: %s vs %s" % [v, kb])
	check(seen, "P2 guards P1's A (reaction type 1)")
	check(m.f32(p2 + 0x3a0c) == 240.0 or m.f32(p2 + 0x3a0c) > 230.0, "a guarded A takes little or no life")
	_free(t)


## A weapon on a body bone follows that bone's final pose (regression: Kilik's staff stood 7 cm off his hands, which the hand IK
## moves after the layers, motion_world2.json set 15; the game's weapon slot = the final parent slot x the clip local): turn
## te_r after the layers as the IK does and FighterPose.place_weapons carries the sword with it.
func _weapon_bone_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	for k in 5:
		_tick(t, 0, 0)
	var r := t[1] as FighterRig
	var sk := r.skeleton
	var hand := sk.find_bone("te_r")
	var sword := sk.find_bone("buki_1")
	r.pose()
	sk.force_update_all_bone_transforms()
	var rel := sk.get_bone_global_pose(hand).affine_inverse() * sk.get_bone_global_pose(sword)
	check(r.pose_eval._held.has(sword), "the stance names buki_1's body bone (extras.sc3_clip_parents)")
	r.pose_eval.apply(r.fm.layers())
	sk.set_bone_pose_rotation(hand, Quaternion(Vector3.UP, 0.6) * sk.get_bone_pose_rotation(hand))   # the IK turns the hand
	r.pose_eval.place_weapons()
	sk.force_update_all_bone_transforms()
	var now := sk.get_bone_global_pose(hand).affine_inverse() * sk.get_bone_global_pose(sword)
	check(now.origin.distance_to(rel.origin) < 1e-4, "the sword stays in the turned hand (%s vs %s)" % [now.origin, rel.origin])
	_free(t)


## Regression (a free run of shake_slams1.json drifted a few mm a second: the port kept the whole legs under the look): the look
## turns koshi, the legs hang on it, and the evaluator's own chains 2 / 3 pull each ankle back to where the layers put it: the
## hips and knees move, the ankles and the feet under them stay (FighterPose.LOOK_LEGS, FUN_001c5f00).
func _look_legs_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	for k in 5:
		_tick(t, 0, 0)
	var r := t[1] as FighterRig
	var sk := r.skeleton
	var pe := r.pose_eval
	pe.apply(r.fm.layers())
	var at := func(slot: int) -> Transform3D: return pe.bone_pose_global(pe.bone_of_slot[slot])
	var was := {}
	for s in range(14, 23):
		was[s] = at.call(s)
	pe.look_state = {c12 = 0, c14 = 0, c18 = 0.0, c1c = 0.0, c20 = 0.0}
	pe.look(r.node.global_position + r.node.global_basis.x * 3.0 + Vector3(0, 1.5, 0), true, 1.0, 1.0, 1.0)
	var turn := Quaternion((was[14] as Transform3D).basis.orthonormalized()).angle_to(Quaternion((at.call(14) as Transform3D).basis.orthonormalized()))
	check(turn > 0.01, "the look turns koshi (%f)" % turn)
	for ids: Array in FighterPose.LOOK_LEGS:
		var moved: Array = ids.map(func(s: int) -> float: return (at.call(s) as Transform3D).origin.distance_to((was[s] as Transform3D).origin))
		check(moved[0] < 1e-3, "the ankle %d goes back where the layers put it (%f m off)" % [ids[0], moved[0]])
		check(moved[1] > 1e-3 and moved[2] > 1e-3, "the knee and the hip %s turn with koshi (%s)" % [ids.slice(1), moved.slice(1)])
	_free(t)


## Regression (the port ran the hand IK by the weapon's count of kind-1 bones, on the shown clip's targets): it runs for any
## weapon while the motion's IK flag is on (fighter +0x1d60, FighterPose.ik_walk) and brings the hands to the layers' blended
## targets x the size in the frames of the sakotsu bones as the look left them (FighterPose.hand_ik, FUN_001c5f00's end).
func _hand_ik_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	for k in 5:
		_tick(t, 0, 0)
	var r := t[1] as FighterRig
	var pe := r.pose_eval
	var origin := func(slot: int) -> Vector3: return pe.bone_pose_global(pe.bone_of_slot[slot]).origin
	pe.ik_walk = false
	pe.apply(r.fm.layers())
	var open := [origin.call(9), origin.call(13)]
	pe.hand_ik()
	check(origin.call(9) == open[0] and origin.call(13) == open[1], "without the IK flag the hands stay")
	pe.ik_walk = true
	var layers: Array = r.fm.layers()
	pe.apply(layers)
	var first: Dictionary = pe._ik_targets(layers[0], pe.animation(layers[0].bank, layers[0].clip))
	check(pe._hand_targets.size() == 2 and pe._hand_targets[0] == first[7] and pe._hand_targets[1] == first[0xb],
			"the first layer's targets as they are")
	pe._hand_targets.assign([first[7] * 0.9, first[0xb] * 0.9])
	pe.look_state = {c12 = 0, c14 = 0, c18 = 0.0, c1c = 0.0, c20 = 0.0}
	pe.look(r.node.global_position + r.node.global_basis.x * 3.0 + Vector3(0, 1.5, 0), true, 1.0, 1.0, 1.0)
	pe.hand_ik()
	for k in 2:
		var clavicle := pe.bone_pose_global(pe.bone_of_slot[[6, 10][k]])
		var d: float = (clavicle * (pe._hand_targets[k] * pe.size)).distance_to(origin.call([9, 13][k]))
		check(d < 1e-3, "the hand %d on its target after the look (%f m off)" % [k, d])
	# an upper layer moves a target by the weight of the hand's slot, where its mask and its clip have the slot
	var up := {mask = 1 << 8, weights = PackedFloat32Array()}
	up.weights.resize(31)
	up.weights[8] = 0.25
	up.weights[12] = 0.5
	pe._hand_targets.assign([Vector3.ZERO, Vector3.ZERO])
	pe._mix_hand_targets(up, {7: Vector3(1, 2, 4), 0xb: Vector3(8, 8, 8)}, (1 << 9) | (1 << 13), false)
	check(pe._hand_targets[0] == Vector3(0.25, 0.5, 1.0) and pe._hand_targets[1] == Vector3.ZERO,
			"an upper layer blends the target of a hand its mask holds only (%s)" % [pe._hand_targets])
	pe._mix_hand_targets(up, {7: Vector3(1, 2, 4), 0xb: Vector3(8, 8, 8)}, 1 << 13, false)
	check(pe._hand_targets[0] == Vector3(0.25, 0.5, 1.0), "and not one its clip does not store")
	_free(t)


## Two fighters without files, for the checks of the engine's words (needs no assets).
func _bare_bout() -> Bout:
	var b := Bout.new()
	b.add({}, Vector3.ZERO, 0.0)
	b.add({}, Vector3(0, 0, 2), 0.5)
	return b


## Regression (the port put the flags back that a motion found on): the game's snapshot keeps flag 0x3f alone, so the motion's end
## takes every touched flag off (MotionVM.apply_record_flags, FUN_001b3b68 / FUN_001b3c50), and the ground pass's test of the
## snapshot's bit 4 never holds.
func _record_flags_test() -> void:
	var b := _bare_bout()
	var m := b.m
	var p1 := MotionVM.P1
	var c := MotionVM.ch(p1, 0)
	m.w16(c + 2, 0x100)
	for last in [0, 1]:
		for i in 0x40:
			m.w8(p1 + MotionVM.F_FLAGS + i, 0)
		for i in [4, 0x15, 0x16]:
			m.w8(p1 + MotionVM.F_FLAGS + i, 1)
		m.w8(p1 + MotionVM.F_FLAGS + 0x3f, last)
		m.w64(c + 0x3f0, (1 << 0x15) | (1 << 0x30))         # sets 0x15 (already on) and 0x30
		m.w64(c + 0x3f8, 1 << 0x16)                         # clears 0x16
		b.vm.apply_record_flags(p1, c)
		check(m.u64(c + MotionVM.CH_SNAPSHOT) == (-(1 << 31) if last else 0), "the snapshot keeps flag 0x3f alone (%x)" % m.u64(c + MotionVM.CH_SNAPSHOT))
		var on := func(i: int) -> int: return m.u8(p1 + MotionVM.F_FLAGS + i)
		check([on.call(4), on.call(0x15), on.call(0x16), on.call(0x30)] == [1, 1, 0, 1], "the masks set and clear their flags")
		b.vm.restore_record_flags(p1, c)
		check([on.call(4), on.call(0x15), on.call(0x16), on.call(0x30)] == [1, 0, 0, last],
				"the motion's end puts back flag 0x3f's bits, not what each flag was (%s)" % [[on.call(4), on.call(0x15), on.call(0x16), on.call(0x30)]])
	b.dispose()


## Regression: the pause word is a halfword, and the port read the memory profile beside it too (1 in a running bout), so the
## backturned flags 0xa / 0x2f never moved (MotionVM.side_flags, FUN_001e3930).
func _side_flags_test() -> void:
	var b := _bare_bout()
	var m := b.m
	var p1 := MotionVM.P1
	m.w16(MotionVM.g(MotionVM.G_MODE), 1)
	for turned in [true, false]:
		m.wf(p1 + 0x43a0, 0.0)
		m.wf(p1 + 0x3b34, 0.4 if turned else 0.1)
		m.wf(p1 + 0x3b38, 0.4 if turned else 0.1)
		b.vm.side_flags(p1)
		check(m.u8(p1 + 0x237a) == int(turned) and m.u8(p1 + 0x239f) == int(turned), "backturned %s in a running bout" % turned)
	m.w16(MotionVM.g(RoundFlow.G_PAUSED), 1)
	m.wf(p1 + 0x3b34, 0.4)
	b.vm.side_flags(p1)
	check(m.u8(p1 + 0x237a) == 0, "a pause keeps the flags")
	b.dispose()


## Regression: nothing wrote DAT_00523a30, so a hit on a stunned or airborne fighter lacked its stance's share of the damage
## (MotionVM.last_stance, the 1ST task; HitReact._ratio).
func _last_stance_test() -> void:
	var b := _bare_bout()
	var m := b.m
	var at := MotionVM.g(MotionVM.G_LAST_STANCE)
	for s in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][s]
		for v in [6, 0]:
			m.w16(f + 0x2588, v)
			b.vm.last_stance(f)
			check(m.s32(at + 4 * s) == 6, "P%d's last stance after value 0xa = %d: %d" % [s + 1, v, m.s32(at + 4 * s)])
		var ratio := func(cls: int, row: int) -> float:
			m.w32(at + 4 * s, row)
			m.w32(f + 0x3a68, cls)
			m.w16(f + 0x25b4, 0)
			m.wf(f + 0x3a8c, 1.0)
			HitReact.new(b.vm)._ratio(f)
			return m.f32(f + 0x3a70)
		for k in [[3, 5, 1.03], [4, 5, 1.05], [3, 6, 1.24], [4, 6, 1.26], [4, 8, 1.2], [8, 8, 1.2]]:
			var got: float = ratio.call(k[0], k[1]) / ratio.call(k[0], 0)
			check(absf(got - k[2]) < 1e-5, "P%d class %d after stance %d: x %f (%f)" % [s + 1, k[0], k[1], got, k[2]])
	b.dispose()


## The points the stage's occluders keep in view (WorldStep.seen_points): both body points through +0x4460, which flag 0x32 holds;
## none in the phases 6 / 7; the demonstration's fighter's own body point.
func _seen_points_test() -> void:
	var b := _bare_bout()
	var m := b.m
	var fs := [MotionVM.P1, MotionVM.P2]
	var at := [Vector3(1, 2, 3), Vector3(4, 5, 6)]
	var put := func(by: Vector3) -> void:
		for s in 2:
			m.put_v3(fs[s] + 0x4450, at[s] + by)
	var seen := func(phase: int) -> Array: return WorldStep.seen_points(b.vm, phase, fs[0], fs[1])
	put.call(Vector3.ZERO)
	check(seen.call(2) == at, "the fight: both body points (%s)" % [seen.call(2)])
	m.w8(fs[1] + WorldStep.F_SEEN_HELD, 1)
	put.call(Vector3.ONE)
	check(seen.call(2) == [at[0] + Vector3.ONE, at[1]], "flag 0x32 holds P2's point (%s)" % [seen.call(2)])
	m.w8(fs[1] + WorldStep.F_SEEN_HELD, 0)
	for phase in [6, 7]:
		check(seen.call(phase).is_empty(), "phase %d: none" % phase)
	m.w32(MotionVM.g(MotionVM.G_HUMAN), fs[1])
	check(seen.call(0x14) == [at[1] + Vector3.ONE], "the demonstration: its fighter's (%s)" % [seen.call(0x14)])
	b.dispose()


## Regression: a flag set on the opponent took effect a frame late, and an attacker's scripts never read the frames of the
## other's attack (WorldStep.feet_flags, the head of the feet task FUN_001ddc78).
func _feet_flags_test() -> void:
	var b := _bare_bout()
	var m := b.m
	var p1 := MotionVM.P1
	var p2 := MotionVM.P2
	for held in [true, false]:
		m.w8(p2 + 0x22c4, int(held))
		m.w8(p2 + MotionVM.F_FLAGS + 0x2e, 0)
		b.vm.set_opp_flag(p1, 0x2e, 1)
		m.w8(p1 + 0x238b, 1)                                # P1 attacks, P2 does not
		m.w8(p2 + 0x238b, 0)
		for k in 4:
			m.w16(p1 + 0x3a40 + 2 * k, 0x77)
			m.w16(p2 + 0x3a40 + 2 * k, 0x77)
			m.w16(p2 + 0x3b8a + 2 * k, 10 + k)
			m.w16(p1 + 0x3b8a + 2 * k, 20 + k)
		WorldStep.feet_flags(b.vm, p1, p2)
		var words := func(f: int) -> Array: return range(4).map(func(k: int) -> int: return m.u16(f + 0x3a40 + 2 * k))
		check(m.u8(p2 + MotionVM.F_FLAGS + 0x2e) == int(not held), "the flag on the opponent %s in the same frame" % ("waits" if held else "is on"))
		check(words.call(p1) == ([0x77, 0x77, 0x77, 0x77] if held else [10, 11, 12, 13]), "the attacker has the other's contact frames (%s)" % [words.call(p1)])
		check(words.call(p2) == [0x77, 0x77, 0x77, 0x77], "the other keeps its words")
	b.dispose()


## A pad record (PadRecord, the bout's only outside input) written and read back drives the same bout: P2 from the file's second
## words gives the same fighter objects as P2 from the pads that were recorded.
func _record_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var rec := PadRecord.new()
	for k in 90:
		rec.add(PackedInt32Array([FighterMotion.PAD_FORWARD if k < 20 else 0, FighterMotion.PAD_A if k % 30 < 2 else 0]))
	var path := "user://pad_record_test.txt"
	check(rec.save(path), "the record is written")
	var back := PadRecord.load_file(path)
	check(back.ticks.size() == 90 and back.pad(1, 0) == FighterMotion.PAD_A and back.pad(0, 5) == FighterMotion.PAD_FORWARD
			and back.pad(1, 500) == 0, "read back: both sides per tick, 0 past the end")
	var hashes := []
	for source in [rec, back]:
		var t := _bout(mitsu, mitsu, 2.0)
		for k in 90:
			_tick(t, source.pad(0, k), source.pad(1, k))
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update((t[0] as Bout).m.region(MotionVM.P1))
		h.update((t[0] as Bout).m.region(MotionVM.P2))
		hashes.append(h.finish().hex_encode())
		_free(t)
	check(hashes[0] == hashes[1], "the bout from the file equals the bout from the recorded pads")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Regression: players read their pads in the screen's directions (Bout.player_pads, control type 1).  One screen word for both
## sides: as the round starts it is P1's way toward the opponent and P2's way back; with the view from behind, the other way
## round.  A type-1 fighter whose words did not come back from the pad table would stand still.
func _player_pads_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	for c in [[Callable(), 8, 2], [func() -> Vector3: return Vector3(0, 1, -5), 2, 8]]:
		var t := _bout(mitsu, mitsu, 2.0)
		var b: Bout = t[0]
		var line := b.m.f32(MotionVM.P2 + 0x4450) - b.m.f32(MotionVM.P1 + 0x4450)
		b.player_pads([true, true], c[0])
		for k in 5:
			_tick(t, FighterMotion.PAD_FORWARD, FighterMotion.PAD_FORWARD)
		var got := [b.m.u32(MotionVM.P1 + 0x2304), b.m.u32(MotionVM.P2 + 0x2304)]
		check(got == [c[1], c[2]] and b.m.u32(MotionVM.P2 + 0x22d8) == FighterMotion.PAD_FORWARD,
				"screen right for both: digits %d / %d (%s), the fighters %.1f m apart along x" % [c[1], c[2], got, line])
		_free(t)


## Steps the round flow while it stays in `phase` (at most 1000 frames); the number of steps it took.
func _steps_in(r: RoundFlow, phase: int) -> int:
	var n := 0
	while r.phase() == phase and n < 1000 and not r.match_over:
		r.step()
		n += 1
	return n


## The voice language of a fighter glb: half A's voices by default, the second voice set (voice_alt) in English, nothing to pick
## for a fighter with one voice.
func _voice_test() -> void:
	var a := {"voice": "a", "voice_index": [1], "voice_groups": [[0, 1]], "voice_seqs": [[[0, 1, 2]]], "lips": {"lines": []}}
	var two := {"sc3_sound": a.merged({"weapon": "w", "voice_alt": {"voice": "b", "voice_index": [2], "voice_groups": [], "voice_seqs": []}})}
	var ja := FighterRig.sound_extras(two, false)
	var en := FighterRig.sound_extras(two, true)
	check(ja.voice == "a" and ja.has("lips") and ja.weapon == "w", "the Japanese voices are half A's")
	check(en.voice == "b" and en.voice_index == [2] and en.weapon == "w" and not en.has("voice_alt"), "English: the second voice set, the weapon bank stays")
	check(not en.has("lips"), "English: no lips of half A's voices")
	var one := {"sc3_sound": a}
	check(FighterRig.sound_extras(one, true).voice == "a" and FighterRig.sound_extras({}, true).is_empty(), "one voice set: the same for both languages")


## Regression: a fresh bout's fighters had no status flag 0x1f (set by FUN_001d68f0's round init and by no script), so gravity never
## pulled the vertical inertia of a launch down: a fighter hit upward rose forever (found by the content smoke run, Zasalamel and
## Nightmare hit twice in the air).  A fighter thrown up from 0.8 m with the launch's inertia is back on the floor 200 ticks later.
func _gravity_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	var bout: Bout = t[0]
	bout.stage_table = BoutHarness.stage_table("stage_0102.glb")
	var m := bout.m
	var p1 := MotionVM.P1
	check(m.u8(p1 + MotionVM.F_FLAGS + FighterMotion.FLAG_GRAVITY) == 1 and m.u8(MotionVM.P2 + MotionVM.F_FLAGS + FighterMotion.FLAG_GRAVITY) == 1,
			"a new bout's fighters have the gravity flag")
	for k in 20:
		_tick(t, 0, 0)
	m.wf(p1 + 0x4424, m.f32(p1 + 0x4424) + 0.8)
	m.wf(p1 + 0x4474, 0.093)
	var top := 0.0
	for k in 200:
		_tick(t, 0, 0)
		top = maxf(top, m.f32(p1 + 0x4424))
	var y := m.f32(p1 + 0x4424)
	print("thrown up from 0.8 m: top %.2f, after 200 ticks %.3f" % [top, y])
	check(top > 1.0 and top < 10.0 and y < 0.2, "the launch comes back down (top %.2f, y %.3f)" % [top, y])
	_bone_floor_checks(bout)
	_free(t)


## Regression (ai_training3.json set 1, frame 788): the bout gave query 0x1e (a bone lower than a margin over the floor) no floor,
## so it measured every bone from height 0 and a script's branch came a frame late on a floor 12 mm high.  Off the stage the
## floor is StagePush.NONE: a bone 0.5 m up is 40.5 m over it, not lower than 1 m.
func _bone_floor_checks(bout: Bout) -> void:
	var m := bout.m
	var f := MotionVM.P1
	var slot := f + WorldStep.ARRAYS + m.s32(f + 0xb90) * 0x4000 + WorldStep.SLOT
	var ask := PackedInt32Array([0x1e, 1, -1000])
	for at: Array in [[m.f32(slot + 0x30), 1], [500.0, 0]]:
		m.w32(f + 0x4018 + 0xc, 0)                           # the frame's cache of slot 1's height
		m.wf(f + 0x4474, 0.0)
		m.wf(f + 0x4484, 0.0)
		m.wf(slot + 0x30, at[0])
		m.wf(slot + 0x34, 0.5)
		var fl: float = bout.floors.height_at(at[0], m.f32(slot + 0x38))
		check(MotionQuery.query(bout.vm, f, 3, ask) == at[1] and m.f32(f + 0x4018 + 0xc + 8) == fl,
				"query 0x1e at x %.1f measures from the stage's floor %.3f" % [at[0], fl])


## Regression: the 1ST task's landing (MotionVM.land) was not ported, so status flag 0x15 (set by ANCHOR_POSE and some hits)
## stayed up for good: the fighter lost its root motion and the ground pass corrected it as airborne, pulling an ankle to the
## floor (the feet sank through it, 8 .. 25 cm).  A standing fighter with the flag lands at the next tick and walks on the floor.
func _landing_test() -> void:
	var mitsu := ["fighter_0008.glb", "motions_0608.glb"]
	var t := _bout(mitsu, mitsu, 3.0)
	var bout: Bout = t[0]
	bout.stage_table = BoutHarness.stage_table("stage_0102.glb")
	var m := bout.m
	var p1 := MotionVM.P1
	for k in 20:
		_tick(t, 0, 0)
	bout.vm.set_flag(p1, 0x15, 1, 4)
	var x0 := Vector3(m.f32(p1 + 0x4420), 0.0, m.f32(p1 + 0x4428))
	var low := INF
	var off := 0.0
	for k in 60:
		_tick(t, FighterMotion.PAD_FORWARD, 0)
		if k >= 5:
			off = maxf(off, absf(m.f32(p1 + 0x4424) - m.f32(p1 + 0x4374)))
			var a := p1 + 0x54d0 + m.s32(p1 + 0xb90) * 0x4000
			for s in [17, 21]:
				low = minf(low, m.f32(a + 0x40 * s + 0x34) - m.f32(p1 + 0x4374))
	var walked := Vector3(m.f32(p1 + 0x4420), 0.0, m.f32(p1 + 0x4428)).distance_to(x0)
	print("flag 0x15 on a standing fighter: landed %s, walked %.2f m, placement off the ground <= %.3f, lowest ankle %.3f" % [
			m.u8(p1 + MotionVM.F_FLAGS + 0x15) == 0, walked, off, low])
	check(m.u8(p1 + MotionVM.F_FLAGS + 0x15) == 0, "the flag drops (the fighter lands)")
	check(walked > 0.3, "the fighter walks again (%.2f m)" % walked)
	check(off < 0.01 and low > 0.03, "it stands on the floor (placement %.3f off, lowest ankle %.3f over it)" % [off, low])
	_free(t)


## Regression: the pose object's size word (+0x3c0, fighter +0x1540) was never written in a live bout, so every probe point off its
## slot (StagePush.point, ids 0x20 .. 0x2c on that scale) fell onto the slot, the body's forward was zero and each wall slam gave
## the kind 2: the reactions of a fighter thrown chest first (0x200e, 0x200f) never played.
func _slam_kind_test() -> void:
	var t := _bout(["fighter_0008.glb", "motions_0608.glb"], ["fighter_0014.glb", "motions_0610.glb"], 3.0)
	var bout: Bout = t[0]
	bout.stage_table = BoutHarness.stage_table("stage_0102.glb")
	var m := bout.m
	for k in 20:
		_tick(t, 0, 0)
	var push: StagePush = bout.world.stage
	for s in 2:
		var f: int = [MotionVM.P1, MotionVM.P2][s]
		var size: float = (t[1 + s] as FighterRig).pose_eval.size
		check(size > 0.5 and is_equal_approx(m.f32(f + FighterPose.F_SIZE), size), "P%d's size word %f (its model's %f)" % [s + 1,
				m.f32(f + FighterPose.F_SIZE), size])
		var pose: FighterPose = (t[1 + s] as FighterRig).pose_eval
		for ch in 8:                                 # the IK chains' lengths, the leg pass's 4 .. 7 the evaluator's
			var ids: Array = (FighterPose.HAND_CHAINS + FighterPose.LOOK_LEGS)[ch & 3]
			for i in 2:
				var b := pose._slot_bone(ids[i])
				var want := HandIK.length(pose.skeleton.get_bone_rest(b).origin)
				var got := m.f32(f + LegIK.POSE + LegIK.CHAINS + LegIK.CHAIN * ch + [LegIK.L_END, LegIK.L_MID][i])
				check(want > 0.1 and got == want, "P%d's chain %d length %d: %.7f (its model's %.7f)" % [s + 1, ch, i, got, want])
		push.forward(f)
		var chest := m.v3(StagePush.g(StagePush.FORWARD) + 0x10 * s)
		var yaw := m.f32(f + 0x43d4) * TAU
		var facing := Vector3(sin(yaw), 0.0, cos(yaw))
		check(absf(chest.length() - 1.0) < 1e-4 and chest.dot(facing) > 0.2, "P%d's forward %s along its facing %s" % [s + 1, chest, facing])
		for kind in [2, 3]:
			m.wf(f + 0x43d4, yaw / TAU)
			m.put_v3(StagePush.g(StagePush.WALL) + 0x10 * s, facing if kind == 2 else -facing)   # the normal, into the arena
			var got := push.slam(f)
			var after := m.f32(f + 0x43d4) * TAU
			check(got == kind and m.s32(StagePush.g(StagePush.SLAM_KIND) + 4 * s) == kind, "P%d slammed %s first: kind %d (%d)" % [
					s + 1, "back" if kind == 2 else "chest", kind, got])
			check(Vector3(sin(after), 0.0, cos(after)).dot(facing) > 0.999, "and it keeps that side to the wall")
		m.wf(f + 0x43d4, yaw / TAU)
	_free(t)


## Ivy's own move 0x101 plays a clip of bank 4 (IVY COMMON MOTION, motions_0003.glb): its player has the clip's frames and the
## pose its animation (regression: the empty slot 4 gave the clip 0 frames, a window of none, and the pose had no clips of that bank).
func _ivy_moves_test() -> void:
	for p in ["fighter_0062.glb", "motions_0625.glb", "motions_0003.glb"]:
		if not ResourceLoader.exists(ASSETS + p):
			print("Ivy's bank-4 checks skipped (no %s; run make import)" % p)
			return
	var t := _bout(["fighter_0062.glb", "motions_0625.glb"], ["fighter_0008.glb", "motions_0608.glb"], 3.0)
	var bout: Bout = t[0]
	var rig: FighterRig = t[1]
	var f := MotionVM.P1
	check((rig.kh11.get("ivy_frames", []) as Array).size() == 71, "Ivy's pack table carries bank 4's 71 clip lengths")
	_tick(t, 0, 0)
	bout.vm.motion_start(0.0, f, 0, 0x101, -1, -1, 0, 1)
	var ivy := []
	for L in rig.fm.layers():
		if L.bank == FighterPose.BANK_IVY:
			ivy.append(L)
	check(not ivy.is_empty(), "move 0x101 plays a clip of bank 4")
	for L in ivy:
		var pl := f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * int(L.layer)
		check(bout.vm.clip_frames(f, (FighterMotion.BANK_IVY << 12) | int(L.clip)) == 65 and bout.m.f32(pl + 0x24) == 65.0
				and bout.m.f32(pl + 0x30) > 0.0 and rig.pose_eval.animation(FighterPose.BANK_IVY, int(L.clip)) != null,
				"bank 4's clip %d: 65 frames, its player's window %.1f, its animation" % [L.clip, bout.m.f32(pl + 0x30)])
	_free(t)


## Abyss and Night Terror play the KH11 packs of Zasalamel and Nightmare (Roster.kh11_slot, docs/04 2.2): the bout's fighters keep their own ids
## (and weights) on the donors' packs, whose `fighter_id` is Zasalamel's and Nightmare's.
func _donor_pack_test() -> void:
	for p in ["fighter_0170.glb", "motions_0656.glb", "fighter_0176.glb", "motions_0635.glb"]:
		if not ResourceLoader.exists(ASSETS + p):
			print("donor pack checks skipped (no %s; run make import)" % p)
			return
	var t := _bout(["fighter_0170.glb", "motions_0656.glb"], ["fighter_0176.glb", "motions_0635.glb"], 3.0)
	var bout: Bout = t[0]
	var m := bout.m
	check((t[1] as FighterRig).kh11.fighter_id == 0x26 and (t[2] as FighterRig).kh11.fighter_id == 0x27, "the rigs' pack tables carry the fighters' own ids")
	check(m.u16(MotionVM.P1 + MotionVM.F_ID) == 0x26 and m.u16(MotionVM.P2 + MotionVM.F_ID) == 0x27, "Abyss is 0x26 and Night Terror 0x27 in the bout")
	check(m.u16(FighterMotion.PARAMS_AT + 4) == 100 and m.u16(FighterMotion.PARAMS_AT + FighterMotion.PARAMS_SIDE + 4) == 150, "their weights (100 / 150 kg)")
	for k in 60:
		_tick(t, FighterMotion.PAD_FORWARD, 0)
	check(is_finite((t[1] as FighterRig).fm.position().x) and (t[1] as FighterRig).fm.motion(0) != -1, "Abyss walks on Zasalamel's pack")
	_free(t)


## Regression (Night Terror's wings torn at the first link with the look on: 0.603 / 0.631 m instead of 0.583 m, formats/animation.md
## 2.3 / 2.4): the chained weapon joints (his wing links buki_3 / buki_4 and buki_6 / buki_7 on the wing roots on mune2, Ivy's whip
## buki_2 .. buki_9 on buki_1 in her hand) follow their parents when the look and the hand IK move them, as the game's weapon slots
## chain each link to its parent's final matrix.
func _wing_links_test() -> void:
	var t := _chain_test(["fighter_0176.glb", "motions_0635_39.glb"], ["buki_2", "buki_3", "buki_4"], ["buki_5", "buki_6", "buki_7"])
	if t.is_empty():
		return
	var a: float = t[3]["buki_3"]
	var b: float = t[3]["buki_6"]
	check(absf(a - b) < 1e-3, "both first wing links alike (%f / %f m)" % [a, b])
	_free(t)
	t = _chain_test(["fighter_0062.glb", "motions_0625.glb"], ["buki_1", "buki_2", "buki_3", "buki_4", "buki_5", "buki_6", "buki_7", "buki_8", "buki_9"])
	if not t.is_empty():
		_free(t)


## A bout of `files` against Mitsurugi, a few ticks in; P1's pose: the layers, then the look (turned to the side) and the hand IK
## and place_weapons: each joint of `chains` (lists of parent, child, ...) keeps its offset from its parent, the first joint moves.
## Returns [bout, P1, P2, {joint: link length}] or [] without the files.
func _chain_test(files: Array, chain_a: Array, chain_b := []) -> Array:
	for p in files:
		if not ResourceLoader.exists(ASSETS + p):
			print("chained joint checks skipped (no %s; run make import)" % p)
			return []
	var t := _bout(files, ["fighter_0008.glb", "motions_0608.glb"], 3.0)
	for k in 5:
		_tick(t, 0, 0)
	var r := t[1] as FighterRig
	var sk := r.skeleton
	var pe := r.pose_eval
	var pairs := []
	for c in [chain_a, chain_b]:
		for i in range(1, c.size()):
			pairs.append([sk.find_bone(c[i - 1]), sk.find_bone(c[i]), c[i]])
	var rel := func(pr: Array) -> Transform3D:
		return sk.get_bone_global_pose(pr[0]).affine_inverse() * sk.get_bone_global_pose(pr[1])
	pe.apply(r.fm.layers())
	sk.force_update_all_bone_transforms()
	var before := []
	var lengths := {}
	for pr in pairs:
		check(pe._held.has(pr[1]), "%s names its parent joint (extras.sc3_clip_parents)" % pr[2])
		before.append(rel.call(pr))
		lengths[pr[2]] = sk.get_bone_global_pose(pr[0]).origin.distance_to(sk.get_bone_global_pose(pr[1]).origin)
	var root := sk.find_bone(chain_a[0])
	var r0 := sk.get_bone_global_pose(root).origin
	pe.look_state = {c12 = 0, c14 = 0, c18 = 0.0, c1c = 0.0, c20 = 0.0}
	pe.look(r.node.global_position + r.node.global_basis.x * 3.0 + Vector3(0, 1.5, 0), true, 1.0, 1.0, 1.0)
	pe.hand_ik()
	pe.place_weapons()
	check(sk.get_bone_global_pose(root).origin.distance_to(r0) > 0.01, "the look moves %s" % chain_a[0])
	for i in pairs.size():
		var d := (rel.call(pairs[i]) as Transform3D).origin.distance_to((before[i] as Transform3D).origin)
		check(d < 1e-4, "%s stays on its parent after the look and the hand IK (%f m off)" % [pairs[i][2], d])
	return t + [lengths]


## Regression: the viewer's P1 kept the donor pack's fighter id for Abyss / Night Terror (only FighterRig, P2, overrode it): both go
## through FighterRig.own_pack, which names the roster entry's own id and leaves an empty table (a motions glb without scripts) empty.
func _own_pack_test() -> void:
	var donor := {"fighter_id": 0x24, "table": "AAAA"}
	var abyss := FighterRig.own_pack(donor, "res://assets/fighter_0170.glb")
	check(int(abyss.fighter_id) == 0x26 and abyss.table == "AAAA" and int(donor.fighter_id) == 0x24, "Abyss on Zasalamel's table is 0x26; the glb's table is untouched")
	check(int(FighterRig.own_pack({"fighter_id": 0x13}, "res://assets/fighter_0074.glb").fighter_id) == 0xd, "Xianghua's own id on a foreign table")
	check(FighterRig.own_pack({"fighter_id": 0xd}, "res://assets/fighter_0074.glb").fighter_id == 0xd, "the matching id stays")
	check(FighterRig.own_pack({}, "res://assets/fighter_0170.glb").is_empty(), "no table: no scripts, still empty")
	check(int(FighterRig.own_pack(donor, "res://assets/notafighter.glb").fighter_id) == 0x24, "outside the roster: as it is")


## Regression: a bout built from files left +0x232e (the variant k) and +0x235a (the weapon index w) at 0, so the scripts' SUBSTATE_IS /
## WEAPON_IS (216 uses in 27 packs) always took the costume-A branch; sc3_player_set_fighter stores both.
func _loadout_test() -> void:
	check(WeaponAttach.index_of("res://assets/weapon_0371.glb") == 3 and WeaponAttach.index_of("res://assets/weapon_0368.glb") == 0
			and WeaponAttach.index_of("res://assets/weapon_0375.glb") == 7 and WeaponAttach.index_of("res://assets/x.glb") == -1,
			"the weapon index of a weapon file (WEAP 368 + 8 r + j)")
	check(WeaponAttach.loadout_of("res://assets/fighter_0009.glb") == [1, 1] and WeaponAttach.loadout_of("res://assets/fighter_0012.glb") == [4, 0],
			"the default loadout: the variant of the file and the costume's weapon")
	check(WeaponAttach.loadout_of("res://assets/fighter_0009.glb", "res://assets/weapon_0371.glb") == [1, 3] and WeaponAttach.loadout_of("nope.glb") == [0, 0],
			"a given weapon file sets w; a path outside the roster is [0, 0]")
	check(Roster.variant_word(0x13, 5) == 1 and Roster.variant_word(1, 5) == 5 and Roster.variant_word(0x99, 7) == 7, "k is clamped to the fighter's limit")
	check(FighterRig.with_loadout({}, "res://assets/fighter_0009.glb").is_empty()
			and int(FighterRig.with_loadout({"fighter_id": 1}, "res://assets/fighter_0009.glb").variant) == 1, "the table gains the loadout; an empty one stays empty")
	check(WeaponAttach.loadout_of("res://assets/fighter_0400.glb") == [0, 0], "a slot outside the fighter blocks is [0, 0]")
	var abyss := FighterRig.pack_for({"fighter_id": 0x24, "table": "AAAA"}, "res://assets/fighter_0170.glb")
	check(int(abyss.fighter_id) == 0x26 and int(abyss.variant) == 0 and int(abyss.weapon) == 0, "pack_for: Abyss's own id and its loadout on the donor table")
	var olc := FighterRig.pack_for({"fighter_id": 1, "table": "AAAA"}, "res://assets/fighter_0164.glb")
	check(int(olc.fighter_id) == Roster.RANDOM_ID and int(olc.resource_id) == 1 and not abyss.has("resource_id")
			and not FighterRig.pack_for({"fighter_id": 1, "table": "AAAA"}, "res://assets/fighter_0009.glb").has("resource_id"),
			"pack_for: Olcadan's own id with the pick as the resource id; Abyss and the others keep one id")
	for p in ["fighter_0009.glb", "fighter_0012.glb", "motions_0608.glb", "weapon_0371.glb"]:
		if not ResourceLoader.exists(ASSETS + p):
			print("loadout bout checks skipped (no %s; run make import)" % p)
			return
	var t := _bout(["fighter_0009.glb", "motions_0608.glb"], ["fighter_0012.glb", "motions_0608.glb", "weapon_0371.glb"], 3.0)
	var bout: Bout = t[0]
	var m := bout.m
	check(m.s16(MotionVM.P1 + 0x232e) == 1 and m.s16(MotionVM.P1 + 0x235a) == 1 and m.s16(MotionVM.P1 + 0x235c) == 1, "P1: costume B, its weapon w = 1")
	check(m.s16(MotionVM.P2 + 0x232e) == 4 and m.s16(MotionVM.P2 + 0x235a) == 3, "P2: colour 2 of costume A, weapon w = 3")
	var q := func(f: int, id: int, v: int) -> int: return MotionQuery.query(bout.vm, f, 2, PackedInt32Array([id, v]))
	check(q.call(MotionVM.P1, 0x75, 1) == 1 and q.call(MotionVM.P1, 0x75, 0) == 0 and q.call(MotionVM.P2, 0x75, 3) == 1, "WEAPON_IS sees the weapon index")
	check(q.call(MotionVM.P1, 0x76, 3) == 1 and q.call(MotionVM.P2, 0x76, 1) == 1, "and the opponent's (query 0x76)")
	check(q.call(MotionVM.P1, 0x17, 1) == 1 and q.call(MotionVM.P2, 0x17, 4) == 1 and q.call(MotionVM.P2, 0x17, 0) == 0, "SUBSTATE_IS sees k & 7")
	_free(t)
	# a flow's bout: the side's last WEAP-file index in both words (GameFlow.load_weapon_words), the variant as the file says
	var bt := Bout.new()
	var r1 := FighterRig.new(ASSETS + "fighter_0009.glb", ASSETS + "motions_0608.glb", harness.holder, false)
	var r2 := FighterRig.new(ASSETS + "fighter_0012.glb", ASSETS + "motions_0608.glb", harness.holder, false)
	r1.kh11["weapon_words"] = [7, 7]
	r2.kh11["weapon_words"] = [0, 0]
	r1.join(bt, Vector3(-1.5, 0, 0), TAU * 0.25)
	r2.join(bt, Vector3(1.5, 0, 0), TAU * 0.75)
	check(bt.m.s16(MotionVM.P1 + 0x235a) == 7 and bt.m.s16(MotionVM.P1 + 0x235c) == 7 and bt.m.s16(MotionVM.P1 + 0x232e) == 1
			and bt.m.s16(MotionVM.P2 + 0x235a) == 0 and bt.m.s16(MotionVM.P2 + 0x235c) == 0, "the flow's weapon words reach the fighters")
	_free([bt, r1, r2])
	if not ResourceLoader.exists(ASSETS + "fighter_0164.glb"):
		print("Olcadan bout checks skipped (no fighter_0164.glb; run make import)")
		return
	var o := _bout(["fighter_0164.glb", "motions_0608.glb", "weapon_0375.glb"], ["fighter_0009.glb", "motions_0608.glb"], 3.0)   # the pick's weapon 7
	var ob: Bout = o[0]
	var om := ob.m
	var own := MotionVM.P1
	check([om.s16(own + 0x2320), om.s16(own + 0x232a), om.s16(own + 0x232c)] == [0x25, 0x25, 0x25], "Olcadan: his id and the CHAR source are his own")
	check([om.s16(own + 0x2322), om.s16(own + 0x2324), om.s16(own + 0x2326)] == [1, 1, 1], "Olcadan: the resource id words are the pick's (Mitsurugi's pack)")
	check(om.s16(own + 0x232e) == 0 and om.s16(own + 0x235a) == 7 and om.s16(own + 0x235c) == 7, "Olcadan: variant 0, weapon 7")
	var oq := func(f: int, id: int, v: int) -> int: return MotionQuery.query(ob.vm, f, 2, PackedInt32Array([id, v]))
	check(oq.call(own, 0x11, 0x25) == 1 and oq.call(own, 0x6b, 1) == 1 and oq.call(own, 0x11, 1) == 0, "FIGHTER_IS asks the id, the resource query the pick")
	check([om.s16(MotionVM.P2 + 0x2320), om.s16(MotionVM.P2 + 0x2322), om.s16(MotionVM.P2 + 0x232c)] == [1, 1, 1], "an ordinary fighter (Mitsurugi, costume B) keeps one id")
	_free(o)
