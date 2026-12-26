extends SceneTree
## Tests of the training mode (game mode 0x1a, docs/03 2.4.1 "Training"): remake/engine/training.gd (Training: the time, the
## statistics block 0x4821b0, the task FUN_002fa430), its rules in remake/engine/round.gd (the carried clock, the time-up draw 0xc
## that ends the match, the human's record), remake/engine/bout.gd (set_match / set_training, the damage pool's hook, the run
## clocks of the boot) and the game flow's training game (GameFlow: its select, bout, challenge and resumption, RankTrai;
## game/arcade.gd's results text).  With SC3_TRAINING_CAPTURE (tools/motion_capture.py --ai --training, ai_exact3.json): the
## computer's hit class in RANDOM GUARD, drawn between the human's combos alone.
##
##   godot --headless --path remake --script res://tests/test_training.gd

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const START := Training.PAD_START
const RIGHT := Training.PAD_RIGHT
const LEFT := Training.PAD_LEFT

var failures := 0


func _initialize() -> void:
	_setting()
	_set_up()
	_time_up()
	_match_end()
	_record()
	_cpu_modes()
	_ko_time()
	_damage()
	_score()
	_labels()
	_flow_bout()
	_flow_challenge()
	_flow_results()
	if OS.get_environment("SC3_TRAINING_CAPTURE") != "":
		_drawn_classes(OS.get_environment("SC3_TRAINING_CAPTURE"))
	else:
		print("capture check skipped (SC3_TRAINING_CAPTURE not set)")
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## FUN_002f9bf0 in the game (docs/07 1.14): the task TRAINI draws the computer's class (6 or none) at a tick's head while the
## human's combo damage (its +0x60) is 0, so the class +0x3a64 of a tick inside a combo is never 6, and half the others' are.  The
## damage of the combo is followed as Training does: from a tick with damage on, until a tick whose head finds the combo over.
func _drawn_classes(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var seen := {false: 0, true: 0}                  # in a combo -> ticks
	var six := {false: 0, true: 0}                   # ... of them with class 6
	var combo := true                                # not known yet: from the first tick whose head finds no combo on
	var known := false
	var last := {}
	for fr: Dictionary in cap.frames:
		var m := BoutHarness.frame_mem(cap, fr)
		if m.s32(P2 + AiBrain.F_TYPE) != AiBrain.DUMMY_GUARD:
			last = {}
			continue
		if last.is_empty() or int(fr.counter) != int(last.counter) + 1:
			known = false
		elif known:
			seen[combo] += 1
			six[combo] += int(m.s32(P2 + 0x3a64) == 6)
		if not last.is_empty() and not BattleStats.combo_running(last.vm, P1):
			combo = false
			known = true
		combo = combo or m.s32(P1 + BattleStats.DAMAGE_KIND) == BattleStats.KIND_FIGHT   # not a K.O.'d body's: it takes none
		last = {"counter": fr.counter, "vm": MotionVM.new(m)}
	print("%s: RANDOM GUARD's class 6 on %d of %d ticks between combos, %d of %d inside one" % [path.get_file(), six[false],
			seen[false], six[true], seen[true]])
	check(seen[true] > 50 and six[true] == 0, "no class is drawn while the combo goes on")
	check(absf(float(six[false]) / maxi(seen[false], 1) - 0.5) < 0.1, "and one of two between them")


## Both fighters' slots and opponents on a bare Bout.
func _pair(b: Bout) -> void:
	for k in 2:
		var f: int = [P1, P2][k]
		b.m.w32(f + MotionVM.F_OPP, [P2, P1][k])
		b.m.w8(f + MotionVM.F_SLOT, k)
		b.m.w8(f + 0x2358, 1 - k)


## A bare training bout: P1 the human (unless `human` is 1), `seconds` left.
func _bout(seconds := 300, human := 0) -> Bout:
	var b := BoutHarness.new_bout()
	_pair(b)
	b.set_mode(Training.MODE)
	b.set_humans([human == 0, human == 1])
	var t := Training.new()
	t.seconds = seconds
	b.set_training(t)
	return b


func _setting() -> void:
	check(Training.new(150).seconds == 300 and Training.new(250).seconds == 250, "a setting below 200 is 300")
	var t := Training.new()
	t.seconds = 20
	t.resume()
	check(t.seconds == 60, "a resumed game has 60 s at least")
	t.seconds = 120
	t.resume()
	check(t.seconds == 120, "or what it had")
	check(t.ko == Training.KO_NONE and t.ko_text() == "--'--\"--", "no K.O. time yet")


func _set_up() -> void:
	var b := _bout(250)
	var vm := b.vm
	check(vm.gs32(RoundFlow.G_LIMIT) == 250 and b.round.seconds() == 250, "the round time is the time left")
	check(b.m.s32(P1 + RoundFlow.NEEDED) == Training.ROUNDS and b.m.s32(P2 + RoundFlow.NEEDED) == Training.ROUNDS, "999999 rounds")
	check(vm.gs32(Training.G_TIME) == 250, "DAT_0041a0c0")
	check(b.training.cpu_mode == Training.CPU_EASY and vm.on_damage.is_valid(), "the task: EASY, the damage hook")


func _time_up() -> void:
	var b := _bout(2)
	var r := b.round
	var vm := b.vm
	r.set_phase(2)
	for _i in 60:
		r.step()
	check(vm.gs32(RoundFlow.G_LIMIT) == 1 and vm.gs32(Training.G_TIME) == 1, "the seconds left carry every frame (%d)" % vm.gs32(RoundFlow.G_LIMIT))
	for _i in 59:
		r.step()
	check(r.phase() == 2 and vm.gs32(RoundFlow.G_LIMIT) == 0, "the last second")
	b.m.w32(P2 + RoundFlow.RESULT, 1)                  # a K.O. on the run-out's frame is time up too
	r.step()
	check(vm.gs16(RoundFlow.G_RESULT) == RoundFlow.DRAW and r.phase() == 3, "time up: the draw 0xc (%d)" % vm.gs16(RoundFlow.G_RESULT))
	check(b.m.s32(P1 + RoundFlow.RESULT) == 0 and b.m.s32(P2 + RoundFlow.RESULT) == 0, "no one keeps a result")
	check(b.m.s16(P1 + RoundFlow.WINS) == 0 and b.m.s16(P2 + RoundFlow.WINS) == 0 and vm.gs8(RoundFlow.G_WINNER) == 1,
			"no round won, the round's winner side 1 all the same (side 0 did not take it: B03 0x1b0490)")
	# outside training a time up compares the life
	var o := BoutHarness.new_bout()
	_pair(o)
	o.set_mode(GameFlow.MODE_STANDARD)
	o.set_match(1, 2)
	o.round.set_phase(2)
	for f in [P1, P2]:
		o.m.wf(f + RoundFlow.LIFE_SCALE, 1.0)
	o.m.wf(P1 + RoundFlow.LIFE, 100.0)
	o.m.wf(P2 + RoundFlow.LIFE, 200.0)
	for _i in 120:
		o.round.step()
	check(o.vm.gs16(RoundFlow.G_RESULT) == 4 and o.m.s16(P2 + RoundFlow.WINS) == 1, "Standard: the time-up round to the healthier")


func _match_end() -> void:
	var b := _bout(1)
	var r := b.round
	r.set_phase(2)
	var n := 0
	while not r.match_over and n < 1000:
		r.step()
		n += 1
	check(r.match_over and r.winner == -1, "the time-up draw ends the match without a winner (%d frames)" % n)
	check(n == 60 + RoundFlow.HOLD_WINNER + 2 and r.phase() == 3, "at phase 3's end, without phase 5 (sc3_phase3_round_end: scene 0x36) (%d)" % n)


func _record() -> void:
	var b := _bout(300, 1)                             # P2 the human
	var r := b.round
	var t := b.training
	r.set_phase(2)
	b.m.w32(P1 + RoundFlow.RESULT, 1)                  # the computer knocked out
	r.step()
	check(b.m.s16(P2 + RoundFlow.RECORD_WINS) == 1 and b.m.s16(P2 + RoundFlow.WINS) == 1, "the human's round: +0x51c0")
	t.step(PackedInt32Array([0, 0]))
	check(t.wins == 1 and t.losses == 0, "the block's win (%d / %d)" % [t.wins, t.losses])
	t.step(PackedInt32Array([0, 0]))
	check(t.wins == 1, "counted once a round")
	var c := _bout(300, 1)
	c.round.set_phase(2)
	c.m.w32(P2 + RoundFlow.RESULT, 1)
	c.round.step()
	c.training.step(PackedInt32Array([0, 0]))
	check(c.m.s16(P2 + RoundFlow.RECORD_LOSSES) == 1 and c.training.losses == 1, "the human knocked out: a loss")
	var d := _bout()
	d.round.set_phase(2)
	d.m.w32(P1 + RoundFlow.RESULT, 1)
	d.m.w32(P2 + RoundFlow.RESULT, 1)
	d.round.step()
	d.training.step(PackedInt32Array([0, 0]))
	check(d.vm.gs16(RoundFlow.G_RESULT) == 0xa and d.m.s16(P1 + RoundFlow.RECORD_DRAWS) == 1 and d.training.draws == 1,
		"a double K.O.: a draw")


func _cpu_modes() -> void:
	var b := _bout()
	var t := b.training
	b.round.set_phase(2)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 50)
	var out := t.step(PackedInt32Array([START | RIGHT | 0x200, 0]))
	check(t.cpu_mode == Training.CPU_NORMAL and t.flash == Training.FLASH, "Start + right: NORMAL, the flash")
	check(out[0] == START | 0x200, "the lever is taken out while Start is held (%x)" % out[0])
	t.step(PackedInt32Array([START | RIGHT, 0]))
	check(t.cpu_mode == Training.CPU_NORMAL, "a held lever steps once")
	t.step(PackedInt32Array([START, 0]))
	t.step(PackedInt32Array([START | LEFT, 0]))
	t.step(PackedInt32Array([START, 0]))
	t.step(PackedInt32Array([START | LEFT, 0]))
	check(t.cpu_mode == Training.CPU_RANDOM_GUARD, "left from EASY: RANDOM GUARD")
	check(t.moves == 3, "each change asks for the cursor sound (regression: none did) (%d)" % t.moves)
	out = t.step(PackedInt32Array([RIGHT, 0]))
	check(t.cpu_mode == Training.CPU_RANDOM_GUARD and out[0] == RIGHT, "without Start the lever moves the fighter")
	var seen := {}
	for _i in 40:
		t.step(PackedInt32Array([0, 0]))
		seen[b.m.s32(P2 + 0x3db0)] = true
	check(seen.has(1) and seen.has(6) and seen.size() == 2, "RANDOM GUARD: the computer's hit class 6 or none at random %s" % [seen.keys()])
	seen.clear()
	for _i in 40:
		t.combo = 5.0                                    # a running combo: FUN_002f9bf0 draws no class
		t.step(PackedInt32Array([0, 0]))
		seen[b.m.s32(P2 + 0x3db0)] = true
	check(seen.keys() == [1], "no draw while the human's combo runs %s" % [seen.keys()])
	t.change_mode(1)
	t.step(PackedInt32Array([0, 0]))
	check(b.m.s32(P2 + 0x3db0) == 1, "else none")
	var frames := t.frames
	t.step(PackedInt32Array([0, 0]))
	check(t.frames == frames + 1 and t.mode_frames[Training.CPU_EASY] > 0, "phase 2 counts the frames per mode")
	b.round.set_phase(1)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 10)
	t.step(PackedInt32Array([START | RIGHT, 0]))
	check(t.cpu_mode == Training.CPU_EASY and t.frames == frames + 1, "not in the intro's first 31 frames, no count")
	b.round.set_phase(2)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
	t.step(PackedInt32Array([START, 0]))
	t.step(PackedInt32Array([START | RIGHT, 0]))
	check(t.cpu_mode == Training.CPU_EASY, "nor during a challenger's stop")
	var f0 := t.flash
	t.step(PackedInt32Array([0, 0]))
	check(t.flash == maxi(f0 - 1, 0), "the flash runs down")


func _ko_time() -> void:
	var b := _bout()
	var t := b.training
	var m := b.m
	m.w32(P1 + RoundFlow.RUN_CLOCK, 60)
	m.w32(P1 + 0x5184, 1)
	m.w32(P1 + 0x5188, 12)
	m.w32(P1 + 0x518c, 30)
	m.w32(P2 + RoundFlow.RESULT, 1)
	b.round.set_phase(3)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	t.step(PackedInt32Array([0, 0]))
	check(t.ko == [1, 12, 50] and t.ko_text() == "01'12\"50", "the quickest K.O. time %s" % [t.ko])
	m.w32(P1 + 0x5184, 0)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 1)
	t.step(PackedInt32Array([0, 0]))
	check(t.ko == [1, 12, 50], "only at phase 3's frame 0")
	m.w32(P1 + 0x5184, 2)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	t.step(PackedInt32Array([0, 0]))
	check(t.ko == [1, 12, 50], "a slower one does not replace it")
	m.w32(P1 + 0x5184, 0)
	m.w32(P1 + 0x5190, 1)
	t.step(PackedInt32Array([0, 0]))
	check(t.ko == [0, 12, 99], "the overflow word: 99 hundredths %s" % [t.ko])
	b.round.set_phase(1)
	m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 0)
	t.step(PackedInt32Array([0, 0]))
	check(m.s32(P1 + 0x5188) == 0 and m.s32(P1 + 0x5190) == 0 and m.s32(P1 + RoundFlow.RUN_CLOCK) == 60, "a round's intro clears the clock")


func _damage() -> void:
	var b := _bout()
	var t := b.training
	var m := b.m
	b.round.set_phase(2)
	m.wf(P2 + 0x3a04, 1.0)
	m.wf(P2 + 0x3a0c, 240.0)
	m.wf(P2 + 0x3a20, 100.0)
	m.wf(P2 + 0x3a24, 10.4)
	var hr := HitReact.new(b.vm)
	hr.damage_pool(P2, 100)
	m.wf(P2 + 0x3a24, 20.3)
	hr.damage_pool(P2, 100)
	check(t.damage == 31 and is_equal_approx(t.combo, 30.7), "the computer's damage: Total Damage 31, the combo (%d, %f)" % [t.damage, t.combo])
	m.wf(P1 + 0x3a04, 1.0)
	m.wf(P1 + 0x3a0c, 240.0)
	m.wf(P1 + 0x3a20, 10.0)
	m.wf(P1 + 0x3a24, 5.6)
	hr.damage_pool(P1, 100)
	check(t.received == 6, "the human's: Damage Received (%d)" % t.received)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), 5)
	m.w32(P1 + BattleStats.DAMAGE_KIND, 0)             # FUN_001ddba8's clear (BattleStats.frame_start) after the task
	t.step(PackedInt32Array([0, 0]))
	check(t.max_combo == 31 and t.combo == 0.0, "the combo over: its damage the maximum (%d)" % t.max_combo)
	t.on_damage(4.0, 1)
	t.step(PackedInt32Array([0, 0]))
	check(t.max_combo == 31 and t.damage == 35, "a smaller combo keeps it")
	var s := BoutHarness.new_bout()
	s.set_mode(GameFlow.MODE_STANDARD)
	_pair(s)
	var u := Training.new()
	u.begin_bout(s.vm)
	s.vm.on_damage = u.on_damage
	s.m.wf(P2 + 0x3a04, 1.0)
	s.m.wf(P2 + 0x3a20, 30.0)
	s.m.wf(P2 + 0x3a24, 10.0)
	HitReact.new(s.vm).damage_pool(P2, 100)
	check(u.damage == 0, "not outside mode 0x1a")
	_numbers()
	_numbers_game()


## The numbers of four save states of the arcade's training (work/captures/states_training, 2026-12-26; the computer on the right): a
## hit's [frame, x, speed, alpha] and the combo's [frame, y, alpha] after so many updates.
const GAME_HITS := [[2, 459.5, -9.0, 255], [4, 477.0, -8.0, 255], [7, 499.5, -6.5, 255], [11, 522.5, -4.5, 255], [35, 560.5, -1.0, 85]]
const GAME_TOTALS := [[11, 139.0, 255], [51, 99.0, 45]]


func _numbers_game() -> void:
	var t := _bout(300, 0).training
	t.hits.append({"value": 22, "percent": 100, "x": Training.NUMBER_X[1], "y": 114.0, "dir": -1.0, "speed": Training.HIT_SPEED, "frame": 0, "alpha": 0xff})
	t.total = {"value": 30, "x": Training.NUMBER_X[1], "y": Training.TOTAL_Y, "frame": 0, "alpha": 0xff}
	for k in range(1, 52):
		t.step_numbers()
		for g: Array in GAME_HITS:
			if g[0] == k:
				var h: Dictionary = t.hits[0]
				check([h.frame, h.x, h.speed, h.alpha] == g, "a hit's number after %d frames: the game's (%s)" % [k, h])
		for g: Array in GAME_TOTALS:
			if g[0] == k:
				check([t.total.frame, t.total.y, t.total.alpha] == g, "the combo's after %d frames: the game's (%s)" % [k, t.total])


## The damage numbers over the fighters (regression: the training showed none; B03 FUN_00251c30 / FUN_00251a80, FUN_00251dd0 /
## FUN_0037c860): one a hit on the computer, in three rows in turn, on the computer's side of the picture and
## outward, and the combo's from its second hit on.
func _numbers() -> void:
	for human in 2:
		var b := _bout(300, human)
		var t := b.training
		var m := b.m
		var com: int = [P2, P1][human]
		t.eye = func() -> Vector3: return Vector3(0, 0, 5)
		for f in [P1, P2]:
			m.wf(f + BoutCamera.F_BODY, -1.0 if f == P1 else 1.0)       # seen from +z: P1 on the left
			m.wf(f + BoutCamera.F_BODY + 8, 0.0)
		m.wf(com + 0x3a70, 1.0)
		m.w8(com + MotionVM.F_FLAGS + 0x14, 0)
		t.on_damage(4.0, human)
		check(t.hits.is_empty() and t.total.is_empty(), "the human's damage shows no number")
		t.on_damage(10.4, 1 - human)
		check(t.hits.size() == 1 and t.total.is_empty(), "a first hit: its own number alone")
		m.wf(com + 0x3a70, 1.25)
		t.on_damage(20.6, 1 - human)
		var draws := t.step_numbers()
		check(draws.size() == 3 and draws.map(func(d: Dictionary) -> int: return d.value) == [10, 21, 31], "the second: the combo's too (%s)" % [draws])
		var x: float = Training.NUMBER_X[1 - human]
		check(draws[0].x == x and draws[0].y == 114.0 and draws[1].y == 146.0 and draws[2].y == 150.0, "human on side %d: over the computer from x %.0f, a row each" % [human, x])
		check(draws[0].colour == 0xff00ffff and draws[1].colour == 0xff0000ff, "yellow, red from 120 %% on (%x, %x)" % [draws[0].colour, draws[1].colour])
		check(draws[2].scale == 1.0 and draws[2].colour == 0xffffcccc and draws[2].palette == 8, "the combo's at full size")
		var out := -1.0 if human else 1.0
		draws = t.step_numbers()
		check(draws[0].x == x + 10.0 * out, "it moves 10 px outward first (%f)" % draws[0].x)
		for k in 3:
			draws = t.step_numbers()
		check(draws[0].colour == 0xffffffff and draws[2].scale == Training.TOTAL_SCALE and draws[2].y == 146.0, "white every other 4 frames; the combo's shrunk, rising")
		m.w8(com + MotionVM.F_FLAGS + 0x14, 1)
		t.on_damage(1.0, 1 - human)
		check(t.hits[2].percent == 100 and t.hits[2].y == 178.0, "flag 0x14: scale 1; the third row")
		check(t.total.value == 32 and t.total.frame == 0, "each hit starts the combo's anew")
		for k in 40:
			draws = t.step_numbers()
		check(t.hits.is_empty() and draws.size() == 1 and draws[0].colour >> 24 & 0xff == 255 - 10 * 9, "36 frames a hit's; the combo's fades after 30 (%s)" % [draws])
		for k in 20:
			draws = t.step_numbers()
		check(draws.is_empty() and t.total.is_empty(), "and goes")
		t.on_damage(1.0, 1 - human)
		m.w16(MotionVM.g(MotionVM.G_REPLAY), KoReplay.PLAYING)
		check(t.step_numbers().is_empty() and t.hits.is_empty() and t.hit_row == 1, "the K.O. replay ends them")
		m.w16(MotionVM.g(MotionVM.G_REPLAY), 0)


func _score() -> void:
	var t := Training.new()
	t.frames = 100
	t.mode_frames = PackedInt32Array([100, 0, 0, 0, 0])
	t.damage = 1000
	t.wins = 2
	check(t.compute_score(0) == 107, "(120 + 20) x (2/3 + 0.1): %d" % t.compute_score(0))
	t.mode_frames = PackedInt32Array([0, 0, 100, 0, 0])
	t.impacts = 3
	t.just = 1
	check(t.compute_score(0) == mini(int((120 + 20 + 45) * (5.0 / 3.0 + 0.1)), 9999), "HARD x 5/3, impacts x 9: %d" % t.compute_score(0))
	t.mode_frames = PackedInt32Array([0, 0, 0, 100, 0])
	check(t.compute_score(0) == int(185 * 0.1), "STAND counts nothing: %d" % t.compute_score(0))
	t.setting = 600
	check(t.compute_score(0) == int(185 * 0.1 * 0.5), "x 300 / the setting")
	t.damage = 99999
	t.mode_frames = PackedInt32Array([0, 0, 100, 0, 0])
	check(t.compute_score(0) == Training.SCORE_MAX, "at most 9999")
	check(Training.new().compute_score(0) == 0, "no frames: 0")
	var b := _bout(1)
	b.round.set_phase(2)
	b.m.w32(P1 + BattleStats.TOTAL + BattleStats.R_GUARDS, 7)     # the human's guards of the game
	var n := 0
	while not (b.round.phase() == 3 and b.vm.gs32(RoundFlow.G_PHASE_TIME) == 0) and n < 200:
		b.training.step(PackedInt32Array([0, 0]))
		b.round.step()
		n += 1
	b.training.damage = 500
	b.training.step(PackedInt32Array([0, 0]))
	check(b.training.score == b.training.compute_score(7) and b.training.score > b.training.compute_score(0),
			"the time-up's phase 3 scores with the guards (%d)" % b.training.score)


func _labels() -> void:
	var b := _bout()
	var t := b.training
	b.round.set_phase(2)
	b.m.w32(P1 + 0x46ec, 2)
	t.step(PackedInt32Array([0, 0]))
	check(t.impacts == 1 and t.just == 1, "a just impact counts both")
	check(t.labels.size() == 1 and t.labels[0].label == 7 and Training.label_text(t.labels[0]) == "JUST IMPACT", "its label")
	b.m.w32(P1 + 0x46ec, 1 | 0x10)
	t.step(PackedInt32Array([0, 0]))
	check(t.impacts == 2 and t.just == 1 and t.queue.size() == 2, "a guard impact and a counter queued")
	b.m.w32(P1 + 0x46ec, 0)
	for _i in Training.LABEL_GAP:
		t.step(PackedInt32Array([0, 0]))
	check(t.labels.size() == 2 and t.labels[1].label == 6, "the next one 30 frames later")
	for _i in 12:
		t.step(PackedInt32Array([0, 0]))
	check(t.labels.size() == 1 and t.labels[0].label == 6, "and it ends the older one, which fades out")
	check(Training.label_text({"label": 0, "value": 42}) == "COMBO DAMAGE  42", "COMBO DAMAGE %3d")
	_label_motion()


## FUN_002faee0's motion: a label is drawn where it was, then eases from off screen to its side's x; fading on the right side it
## moves left by its text's growth; a challenger's stop draws nothing; the labels run in every phase.
func _label_motion() -> void:
	var k: float = Training.LABEL_EASE
	for side in 2:
		var b := _bout(300, side)
		var t := b.training
		t.measure = func(_s: String, scale: float) -> float: return 10.0 * scale
		t.queue = [[7, 0]]
		t._messages(false)
		var l: Dictionary = t.labels[0]
		check(l.draw == {"x": Training.LABEL_START[side], "alpha": 1.0, "scale": 1.0}, "side %d: drawn at its start" % side)
		check(l.x == EeMem.f((2.0 * Training.LABEL_START[side] + Training.LABEL_TARGET[side]) * k),
				"side %d: and eases to its x (%f)" % [side, l.x])
		l.left = 1
		t._messages(false)
		check(l.fading and l.target == Training.LABEL_FADE_TARGET[side] and l.alpha == 1.0, "its life over, it fades")
		var x: float = l.x
		t._messages(false)
		var eased := EeMem.f(EeMem.f(EeMem.f(x + x) + Training.LABEL_FADE_TARGET[side]) * k)
		var shift := EeMem.f(EeMem.f(10.0 * l.scale) - 10.0) if side == 1 else 0.0
		check(l.x == EeMem.f(eased - shift) and l.draw.x == x, "side %d: the right side keeps its edge (%f)" % [side, l.x])
		check(l.alpha == EeMem.f(Training.LABEL_FADE) and l.scale == EeMem.f(1.0 + Training.LABEL_GROW), "dimmer and larger")
		t._messages(true)
		check(l.draw.is_empty() and l.alpha == EeMem.f(Training.LABEL_FADE), "a stop: not drawn, not moved")
		b.round.set_phase(4)
		x = l.x
		t.step(PackedInt32Array([0, 0]))
		check(l.x != x, "the labels move outside the fight's phases")


const IDLE := [0, 0]


func _fstep(f: GameFlow, pads := IDLE, n := 1) -> void:
	for _i in n:
		f.step(PackedInt32Array(pads))


## A training game of side `side` in its bout (free play).
func _training(side := 0) -> GameFlow:
	var r := GameRng.new()
	r.seed_all(0x31)
	var f := GameFlow.new(r)
	f.training_time = 240
	f.player = side
	f.in_game = true
	f.start_mode(GameFlow.MODE_TRAINING)
	_fstep(f, IDLE, GameFlow.FADE + ScreenFade.DIM_TAIL + 1)
	var l := f.take_launch()
	check(l.kind == "select" and l.mode == GameFlow.MODE_TRAINING and l.side == side, "the training's select")
	f.select_done({"picked": BoutSetup.files("s", "", ""), "sides": [{"id": 1, "k": 0}, {"id": 6, "k": 2}]})
	_fstep(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)   # the select's exit closes the curtain
	return f


func _flow_bout() -> void:
	var f := _training(1)
	check(f.training != null and f.training.seconds == 240 and f.training.setting == 240, "the game's time from the setting")
	var l := f.take_launch()
	check(l.kind == "bout" and l.mode == GameFlow.MODE_TRAINING and l.humans == [false, true] and l.training == f.training,
		"the player against the computer, the Training passed on %s" % [l.get("humans")])
	check(f.human_pick.id == 6 and l.picked.stage == "s", "the player's pick")
	var b := BoutHarness.new_bout()
	_pair(b)
	b.set_mode(l.mode)
	b.set_humans(l.humans)
	b.set_training(l.training)
	check(b.vm.gs32(RoundFlow.G_LIMIT) == 240 and b.training.human() == P2, "the bout's clock and human")
	b.round.set_phase(2)
	for _i in 150:
		b.round.step()
	check(f.training.seconds == 237, "the time the bout left (%d)" % f.training.seconds)
	f.bout_done({"winner": -1})
	check(f.next_scene == GameFlow.RESULTS and f.key_on == GameFlow.KEY_ON_FRAMES, "the match's end: the results, behind the dummy sound's task")
	var g := GameFlow.new(GameRng.new())
	g.training_time = 100
	g.player = 0
	g.in_game = true
	g.start_mode(GameFlow.MODE_TRAINING)
	check(g.training.seconds == 300, "a setting below 200 gives 300")
	g.start_mode(GameFlow.MODE_STANDARD)
	check(g.training == null, "no Training outside the mode")


func _flow_challenge() -> void:
	var f := _training(0)
	f.take_launch()
	check(f.can_challenge(1) and not f.can_challenge(0), "CHALLENGER AT TRAINING: the other side may challenge")
	f.training.seconds = 25
	_fstep(f, [0, GameFlow.PAD_START])
	check(f.challenger == 1, "side 1's start stops the bout")
	f.bout_done({"winner": -1})
	check(f.scene == GameFlow.BATTLE and f.next_scene < 0, "the stopped bout's end changes nothing")
	_fstep(f, IDLE, GameFlow.CHALLENGE_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL + 2)
	check(f.mode == GameFlow.MODE_VERSUS and f.saved.mode == GameFlow.MODE_TRAINING and f.saved.training != null, "the game kept")
	check(f.picks[0].id == 1, "the player keeps its fighter")
	f.select_done({"picked": BoutSetup.files("x", "", ""), "humans": [true, true], "sides": [{"id": 1, "k": 0}, {"id": 9, "k": 0}]})
	_fstep(f, IDLE, GameFlow.SELECT_EXIT_FRAMES + 1)   # the select's exit closes the curtain
	f.take_launch()
	f.bout_done({"winner": 0})
	check(f.mode == GameFlow.MODE_TRAINING and f.training != null and f.training.seconds == 60, "resumed with 60 s at least")
	var l := f.take_launch()
	check(l.kind == "bout" and l.training == f.training and l.picked.stage == "s" and l.humans == [true, false],
		"the same bout again %s" % [(l.get("picked") as BoutSetup).stage])
	var g := _training(0)
	g.challenge_training = false
	check(not g.can_challenge(1), "CHALLENGER AT TRAINING off")


func _flow_results() -> void:
	var f := _training(0)
	f.take_launch()
	f.versus[0].wins = 1
	f.training.damage = 1234
	f.training.wins = 3
	f.training.ko = [0, 41, 7]
	f.bout_done({"winner": -1})
	_fstep(f, IDLE, GameFlow.KEY_ON_FRAMES)
	check(f.fade_frame == 0 and f.screen.brightness == 1.0, "the dummy sound's task first")
	var dim := 0
	while f.next_scene == GameFlow.RESULTS or f.next_scene < 0 and f.scene != GameFlow.RESULTS and dim < 100:
		_fstep(f)
		dim += 1
	check(dim == 20, "the results' dim: 20 frames, two steps in each once RankTrai's files are in (%d)" % dim)
	check(f.scene == GameFlow.RESULTS and f.ranked_results() and f.rank_state == 0 and f.entry == null, "RankTrai's state 0")
	var arc: GDScript = load("res://game/arcade.gd")
	var text: String = arc.results_text(f)
	check(text.contains("Total Damage") and text.contains("1234") and text.contains("00'41\"07") and text.contains("3/0/0"),
		"the six rows: %s" % text)
	for _i in GameFlow.TRAIN_TIMERS[0][0]:
		_fstep(f)
	check(f.rank_state == 0, "state 0: 50 frames")
	_fstep(f)
	check(f.rank_state == GameFlow.TRAIN_ENTRY and f.entry != null and f.entry.mask == NameEntry.MASK_VS, "state 1 arms the VS name entry")
	check(f.entry_record.id == 1 and f.entry_record.wins == 1, "for the player's fighter and wins")
	f.entry = null
	_fstep(f, [GameFlow.PAD_START, 0])
	check(f.rank_state == GameFlow.TRAIN_ENTRY, "Start is locked for 120 frames")
	_fstep(f, IDLE, GameFlow.TRAIN_TIMERS[1][1])
	_fstep(f, [GameFlow.PAD_START, 0])
	_fstep(f)
	check(f.rank_state == 2 and f.next_scene == GameFlow.PASSWORD, "then Start cuts it: done in state 2, scene 0x10")
