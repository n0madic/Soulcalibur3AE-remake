extends SceneTree
## Tests of remake/engine/battle_load.gd (BattleLoad) in RoundFlow / Bout (docs/03 2.4.1 "The battle load"; A10 FUN_001a7e30's
## case 2, the loading task FUN_001eb310, sc3_fighter_ready's profile 2).
##
##   godot --headless --path remake --script res://tests/test_battle_load.gd
##
## Without assets: the load's frames (phase 0 in the profile 2, the task's state word, phase 6 at frame 172), the counter's
## requests (0x1c at 8, the opponent's own-bank entry 1 at 0x47, the eyelids at 0x5b) and their conditions, the voice's fighter
## (the computer's, the incumbent's opponent), the result lock, the stream wait, the task's kinds, the continue without a load
## and the profile-2 readiness of the contact pass; the screen's VS picture, its sprite task's frames and NOW LOADING's rule; the
## VS set-up (the stands, values, wind, draw mode, battle counts, the lift at the state word 3, the own KH11 back at phase 6, the
## waiting stand) and FighterMotion.put (FUN_001e3818); the world flag DAT_00419d10 (RoundFlow.world_start / world_stop) through
## the load, phases 6 / 7 / 10 and outside the profile 1; the screen's fades in the arcade (ScreenFade on RoundFlow.screen: the
## load waits for the dim, FUN_001a7cc8's fade from black and the VS set-up's from the colour, docs/05 3.3).
## With SC3_LOAD_CAPTURE (tools/intro_capture.py captures, comma-separated: a Standard run's first bout, an attract bout): the
## task's state word, the counter, the stage's ready count and the phase after it, frame by frame; with `--tasks` captures
## (load_tasks0344.json, load_tasks0324.json, load_tasks0074.json) the wind root's scale too.
## With assets/select_motions.glb (make import): the common KH11's VS poses of ids 36 / 21 (vs_load1.json's clips).

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const LOAD_FRAMES := 172                  # the task's state word 3 at its step 171 (the slot 8 read), seen by the scene step at 172

var failures := 0


func _initialize() -> void:
	BattleLoad.quick_screens = false                      # the game's load in every mode (the remake's quick one: test_enbu_demo)
	_timing()
	_conditions()
	_voice_target()
	_lock()
	_stream_wait()
	_kinds()
	_continue()
	_ready_profile()
	_screen()
	_fades()
	_absent()
	_vs_setup()
	_vs_wait()
	_vs_clips()
	_put()
	_world()
	for path in OS.get_environment("SC3_LOAD_CAPTURE").split(",", false):
		_capture(path)
	# regression: the model-less fighters' motion starts read their absent KH11 table (EeMem: no region at 0x1000018)
	check(EeMem.missing.is_empty(), "no read outside the memory regions: %s" % [EeMem.missing.keys().map(func(a): return "0x%x" % a)])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Two model-less fighters in a bout of `mode`, `humans` the sides a player drives, distinct own-bank slots (P1 1, P2 0).
func _pair(mode: int, humans := [true, false]) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode)
	b.set_humans(humans)
	b.legs_on = false
	b.m.w8(P1 + MotionVM.F_SLOT, 1)
	b.m.w8(P2 + MotionVM.F_SLOT, 0)
	return b


## The arcade's screen (RoundFlow.screen, GameFlow.screen): the counter holds at -1 while the next battle's dim runs
## (FUN_001a60c8), then its frame 0 fades in from black in 60 frames: FUN_001a7cc8's 30 give way to the VS set-up's own fade, as
## the brightness is not back yet.  With a loading task of a kind above 0 (a boss fights) the brightness is back at once and the
## set-up's does nothing over a share drawn 0: 30 frames.  A clear picture takes no fade.  Regression (2026-12-25): the port faded
## every load in in 30 frames.
func _fades() -> void:
	var b := _pair(1)
	var sf := ScreenFade.new()
	b.round.screen = sf
	sf.dim(30)                                        # FUN_001acce8's dim before the next battle
	b.battle_load()
	var held := 0
	while sf.dimming and held < 100:
		sf.step()                                     # GameFlow.step: the colour, then the dim, then the scenes
		sf.dim_step()
		_frame(b)
		held += 1
		check(b.vm.gs32(BattleLoad.G_COUNTER) == -1 or not sf.dimming, "the counter waits for the dim (frame %d)" % held)
	check(held == 32, "the dim's 30 frames and its hold (%d)" % held)
	check(b.vm.gs32(BattleLoad.G_COUNTER) == 0, "the frame the dim ends the counter starts")
	check(sf.mode == ScreenFade.FROM_COLOR and sf.level == 1.0 and sf.rate == -ScreenFade.f(1.0 / ScreenFade.VS_IN)
			and sf.brightness == 0.0 and sf.color == Color(0, 0, 0), "frame 0: black, from it in 60 frames (%s)"
			% [[sf.mode, sf.level, sf.rate, sf.brightness, sf.color, sf.dimming]])
	_captured_fades(sf)
	sf.step()
	check(sf.brightness == 1.0, "the fade's first step brings the brightness back")
	# FUN_001a5d38(-1, .., 2, 0x3c), FUN_001a7d08 (from black in 30, FUN_001a5ff0), then the set-up's FUN_001a5d38(-1, .., 2, 0x3c)
	# sees the share drawn 0 (+0xe0, last frame's) and the brightness 1.
	var o := _pair(1)
	o.m.w16(P2 + MotionVM.F_ID, KoReplay.BOSSES[0])
	var bs := ScreenFade.new()
	o.round.screen = bs
	bs.brightness = 0.0
	o.battle_load()
	var bn := 0
	while o.vm.gs32(BattleLoad.G_COUNTER) < 0 and bn < 5:
		_frame(o)
		bn += 1
	check(o.vm.gs32(BattleLoad.G_TASK_KIND) == BattleLoad.KIND_BOSS and bs.rate == -ScreenFade.f(1.0 / ScreenFade.LOAD_IN)
			and bs.brightness == 1.0, "a boss: from black in 30 frames, the brightness back at once (%s)" % [[bs.rate, bs.brightness]])
	o.dispose()
	var e := _pair(1)                                   # the select's exit left the curtain closed: FUN_001f1bf8 opens it
	var cs := ScreenFade.new()
	cs.curtain = Curtain.new()
	cs.curtain.start()
	while cs.curtain.state() == Curtain.State.CLOSING:
		cs.curtain.step(8)
	e.round.screen = cs
	e.battle_load()
	_frame(e)
	check(cs.curtain.stopped, "the load stops the curtain with its fade")
	e.dispose()
	var d := _pair(BattleLoad.QUIET_MODES[0])            # the fighters hidden: FUN_001a7cc8 on the first frame; the port's fighters
	var hid := ScreenFade.new()                         # are ready at once, so the set-up's fade comes in the same frame (the
	d.round.screen = hid                                # game's 20 .. 31 frames later restart it from the colour in 60)
	hid.brightness = 0.0
	d.battle_load()
	hid.step()
	_frame(d)
	check(d.vm.gs32(BattleLoad.G_COUNTER) == 0 and hid.rate == -ScreenFade.f(1.0 / ScreenFade.VS_IN) and hid.level == 1.0,
			"hidden: FUN_001a7cc8's fade at the first frame, the set-up's over it")
	d.dispose()
	b.dispose()
	var c := _pair(1)
	var lit := ScreenFade.new()
	c.round.screen = lit
	c.battle_load()
	_frame(c)
	check(lit.mode == 0 and lit.brightness == 1.0, "a clear picture: the VS set-up's fade without a colour does nothing")
	c.dispose()


## The colour's share of each load in the capture of SC3_RELOAD_CAPTURE (tools/reload_capture.py, reload_standard1.json: two of a
## Standard run's loads after a dim) from its frame 0 on against the fade `s` as the port's load left it at that frame.
func _captured_fades(s: ScreenFade) -> void:
	var path := OS.get_environment("SC3_RELOAD_CAPTURE")
	if path == "":
		print("the loads' captured fades skipped (set SC3_RELOAD_CAPTURE)")
		return
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path)).frames
	var shares := [s.level]
	var c := ScreenFade.new()
	c.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, roundi(-1.0 / s.rate))
	while c.step():
		shares.append(c.level)
	var loads := 0
	var off := 0
	for i in range(1, frames.size()):
		if int(frames[i].profile) != 2 or float(frames[i].share) != 1.0 or float(frames[i - 1].share) != 0.0:
			continue
		loads += 1
		for k in range(i, mini(i + shares.size(), frames.size())):
			var n := int(frames[k].frame - frames[i].frame)
			if not is_equal_approx(float(frames[k].share), shares[mini(n, shares.size() - 1)]):
				off += 1
	check(loads > 0 and off == 0, "the loads' fades as the game's (%d loads, %d frames off)" % [loads, off])


## EeMem.absent: a range unmapped on purpose reads 0 and `has` false without a report; a region mapped over it reads as usual,
## and a read across its end is still a miss.
func _absent() -> void:
	var m := EeMem.new()
	var before := EeMem.missing.duplicate()
	m.absent(0x7000000, 0x100)
	check(m.u32(0x7000010) == 0 and not m.has(0x7000010, 4), "an absent range reads 0, has false")
	check(EeMem.missing == before, "an absent read is not reported")
	m.alloc(0x7000020, 8)
	m.w32(0x7000020, 7)
	check(m.u32(0x7000020) == 7, "a region inside the range reads as usual")
	check(m._is_absent(0x70000fc, 4) and not m._is_absent(0x70000fe, 4), "a read across the range's end is a miss")


## One game frame (the 1ST tasks, then the world step with the phase step).
func _frame(b: Bout) -> void:
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()


## The load's frames until it ends (at most `limit`): per frame [the load still running after it, phase, phase time, profile,
## counter, task state word, own_sound, the system sounds keyed on (RoundFlow.system_ids), eyelid calls, the HUD flag, the stage
## loader's state, the wind root's scale the load leaves].
func _run(b: Bout, limit := 400) -> Array:
	var r := b.round
	var eyes := []
	r.on_eyelids = func(f: int) -> void: eyes.append(f)
	var out := []
	for n in limit:
		eyes.clear()
		_frame(b)
		var vm := b.vm
		out.append([r.loading(), r.phase(), vm.gs32(RoundFlow.G_PHASE_TIME), vm.gs16(BattleLoad.G_PROFILE),
				vm.gs32(BattleLoad.G_COUNTER), vm.gs32(BattleLoad.G_TASK), r.own_sound, r.system_ids(), eyes.duplicate(),
				vm.gs16(RoundFlow.G_HUD), vm.gs32(BattleLoad.G_STAGE_LOAD), r.load.wind if r.load else BattleLoad.RUN_WIND])
		if not r.loading():
			break
	return out


## The frames where column `k` differs from `none`: [frame, value].
func _events(rows: Array, k: int, none) -> Array:
	var out := []
	for n in rows.size():
		if rows[n][k] != none:
			out.append([n, rows[n][k]])
	return out


## A Standard battle with one player on side 0 (load_standard1.json's case): phase 0 in the profile 2 for 172 frames with the
## counter at the frame, the HUD off and the fighters shown, the task's state word 1 until 2 at frames 165 .. 170 and 3 at 171 (the
## stage loader's state 5 at 165, in the frame of the word 2 as the game's, the cameras' read 5 frames; regression: at 166, its
## stage tasks a frame late), then phase 6's frame 0 in frame 172 (the fighters hidden by it), the
## profile 1 with the counter at -1, no task, the battle start's copy of
## DAT_00419d12; nothing logged as not ported.
func _timing() -> void:
	var b := _pair(1)
	var vm := b.vm
	b.m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN_START), 7)
	b.battle_load()
	check(b.round.loading() and vm.gs16(BattleLoad.G_PROFILE) == 2 and vm.gs32(BattleLoad.G_TASK) == 1
			and vm.gs32(BattleLoad.G_TASK_KIND) == BattleLoad.KIND_PLAIN, "the load starts: profile 2, the task's state word 1, kind 0")
	var rows := _run(b)
	check(rows.size() == LOAD_FRAMES + 1, "the load ends at frame %d (%d)" % [LOAD_FRAMES, rows.size() - 1])
	var steady := true
	var hud := true
	var stage_in := -1
	for n in mini(rows.size(), LOAD_FRAMES):
		var w: Array = rows[n]
		steady = steady and w[0] and w[1] == 0 and w[2] == 0 and w[3] == 2 and w[4] == n
		steady = steady and w[5] == (2 if n >= 165 and n < 171 else 3 if n == 171 else 1)
		hud = hud and w[9] == 0
		if stage_in < 0 and w[10] == BattleLoad.STAGE_IN:
			stage_in = n
	check(stage_in == 165, "the stage loader's state 5 in the frame of the word 2, 165 (%d)" % stage_in)
	check(steady, "load frames: phase 0 at time 0, profile 2, counter = frame, the state word 1 / 2 at 165 .. 170 / 3 at 171")
	check(vm.gs32(BattleLoad.G_STAGE_LOAD) == BattleLoad.STAGE_IN, "the stage loader's state 5")
	check(hud, "the HUD off on every load frame (regression: the check was computed, never asserted)")
	var last: Array = rows[-1]
	check(not last[0] and last[1] == 6 and last[2] == 0 and last[3] == 1 and last[4] == -1 and last[5] == 0,
			"frame %d: phase 6's frame 0, profile 1, counter -1, no task (%s)" % [LOAD_FRAMES, last.slice(0, 6)])
	check(vm.gs32(BattleLoad.G_TASK_KIND) == BattleLoad.KIND_NONE, "the task's exit: kind -1")
	check(b.m.s32(P1 + RoundFlow.F_SHOWN) == 0, "phase 6's frame 0 hides the fighters")
	check(vm.gs8(RoundFlow.G_NO_HUMAN_START) == vm.gs8(RoundFlow.G_NO_HUMAN), "the battle start copies DAT_00419d12")
	check(_events(rows, 7, []) == [[8, [BattleLoad.SYSTEM_SOUND]]], "0x1c at the counter's frame 8 (%s)" % [_events(rows, 7, [])])
	check(_events(rows, 6, RoundFlow.NO_OWN_SOUND) == [[0x47, Vector2i(0, BattleLoad.VOICE_ENTRY)]],
			"the computer's (P2, slot 0) entry 1 at frame 0x47 (%s)" % [_events(rows, 6, RoundFlow.NO_OWN_SOUND)])
	check(_events(rows, 8, []) == [[0x5b, [P1, P2]]], "both fighters' eyelids at frame 0x5b (%s)" % [_events(rows, 8, [])])
	check(vm.unknown.is_empty(), "nothing logged as not ported during the load (%s)" % [vm.unknown.keys()])
	# The fighters shown during the load (FUN_001e1c28(f, 1) every frame), hidden by FUN_001a8b10(2) before.
	var s := _pair(1)
	s.round.show(P1, true)
	s.battle_load()
	check(s.m.s32(P1 + RoundFlow.F_SHOWN) == 0, "the load's start hides the fighters")
	_frame(s)
	check(s.m.s32(P1 + RoundFlow.F_SHOWN) == 1 and s.m.s32(P2 + RoundFlow.F_SHOWN) == 1, "shown from the first ready frame")
	s.dispose()
	b.dispose()


## The load as the game ran it, beside the port's (its files are in before the bout, so its counter is the task's frame; in the
## game it starts once both fighters are ready).  A read inside the tick finds the phase time -1 (sc3_battle_set_phase(0) of the
## tick, not counted yet) and the counter one on: FUN_001a7e30 counts first and puts -1 back while a fighter is not ready.
func _capture(path: String) -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var first := -1
	var after := -1
	for i in frames.size():
		if first < 0 and int(frames[i].profile) == 2 and int(frames[i].load[1]) == 1:
			first = i
		if first >= 0 and int(frames[i].profile) == 1:
			after = i
			break
	check(first >= 0 and after > first, "%s: a load" % path.get_file())
	if after < 0:
		return
	var human := int(frames[after].mode) != GameFlow.MODE_ATTRACT
	var b := _pair(int(frames[after].mode), [human, false])
	b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0 if human else GameFlow.KIND_ROTATION)
	b.battle_load()
	var rows := _run(b)
	b.dispose()
	var start := int(frames[after].frame) - LOAD_FRAMES          # the task's step 0
	if frames[after].get("whole", false):                        # the load's last tick lasts two counts of the frame counter, and a
		start = int(frames[after - 1].frame) + 1 - LOAD_FRAMES     # record read between two ticks alone sees the second only
	var seen := 0
	var off := []
	var counted := -1                                            # the frame of the counter's 0: behind its last -1
	var inside := 0
	for i in range(first, after):
		if int(frames[i].load[0]) < 0:
			counted = int(frames[i].frame) - start + 1
	for i in range(first, after):
		var fr: Dictionary = frames[i]
		var n := int(fr.frame) - start
		if n < 0 or int(fr.frame2) != int(fr.frame):
			continue
		seen += 1
		var c := int(fr.load[0])
		if _late(frames, i):
			n -= 1
		var mid := int(fr.time) == -1 and c >= 0
		inside += int(mid)
		if int(fr.load[1]) != int(rows[n][5]) or int(fr.phase) != int(rows[n][1]) or (int(fr.load[3]) == BattleLoad.STAGE_IN) != (int(rows[n][10]) == BattleLoad.STAGE_IN):
			off.append([n, fr.load, fr.phase])
		if c - int(mid) != maxi(n - counted, -1):
			off.append([n, "counter", c])
		# --tasks: the wind root's scale, the scene before's (or no root) until the VS set-up at the counter's 0
		if fr.has("wind") and fr.wind_whole and n >= counted and (fr.wind == null or absf(float(fr.wind[0]) - float(rows[n][11])) > 1e-6):
			off.append([n, "wind", fr.wind[0] if fr.wind else null, rows[n][11]])
	if frames[after].has("wind"):
		check(absf(float(frames[after].wind[0]) - BattleLoad.RUN_WIND) < 1e-6, "%s: the wind's scale 1 behind the load" % path.get_file())
	print("%s: %d load frames (%d read inside the tick), the counter from the task's frame %d, off %s" % [path.get_file(), seen, inside,
			counted, off.slice(0, 6)])
	check(seen > 150 and off.is_empty(), "%s: the load's words equal the port's (%d of %d frames off)" % [path.get_file(), off.size(), seen])
	check(int(rows[-1][1]) == int(frames[after].phase), "%s: phase %d after the load, the port's %d" % [path.get_file(), frames[after].phase, rows[-1][1]])


## Whether record `i` still shows the step before its count of the frame counter (the VSync interrupt's, FUN_0012cfd0): a step that
## ran over its VSync (the VS set-up of load_tasks0074.json) is read behind it, its count skipped, and the next step runs in what is
## left of this count, so the load's counter, one a step, is two on at the next record.
static func _late(frames: Array, i: int) -> bool:
	if i < 1 or i + 1 >= frames.size():
		return false
	return int(frames[i].frame) - int(frames[i - 1].frame) == 2 and int(frames[i + 1].frame) - int(frames[i].frame) == 1 \
			and int(frames[i].load[0]) >= 0 and int(frames[i + 1].load[0]) - int(frames[i].load[0]) == 2


## FUN_001a7e30's flags: bVar7 (a player's bout, no lock) and bVar2 for the two sounds, bVar9 for the eyelids; the attract's kind
## ends in phase 1.  [mode, battle kind DAT_00419d1c, boss on P2, DAT_0041a7f0, sounds, eyelids, the phase after, what]
func _conditions() -> void:
	var cases := [
		[1, 0, false, 0, true, true, 6, "Standard"],
		[1, 0, true, 0, true, false, 6, "Standard against a boss: voiced, not shown"],
		[1, 1, false, 0, false, true, 1, "an attract bout (kind 1): silent, phase 1"],
		[1, 5, false, 0, false, true, 6, "kind 5: silent, phase 6"],
		[7, 0, false, 0, false, false, 6, "mode 7"],
		[0x13, 0, false, 0, false, false, 6, "mode 0x13"],
		[0xd, 0, true, 0, false, false, 6, "versus with a boss (task kind 1)"],
		[0xd, 0, false, 0, true, true, 6, "versus"],
		[0x1b, 0, false, 1, false, true, 6, "Legend with DAT_0041a7f0"],
		[0x1b, 0, false, 0, true, true, 6, "Legend"],
	]
	for c in cases:
		var b := _pair(c[0], [true, true] if c[0] == 0xd else [true, false])
		b.set_incumbent(0)
		b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), c[1])
		if c[2]:
			b.m.w16(P2 + 0x2320, 0x26)
		b.m.w8(MotionVM.g(KoReplay.G_DEMO), c[3])
		b.battle_load()
		var rows := _run(b)
		var sounds := _events(rows, 7, []).size() + _events(rows, 6, RoundFlow.NO_OWN_SOUND).size()
		var eyes := _events(rows, 8, []).size()
		check(sounds == (2 if c[4] else 0), "%s: %s" % [c[7], "both sounds" if c[4] else "no sound (%d)" % sounds])
		check(eyes == (1 if c[5] else 0), "%s: %s" % [c[7], "the eyelids" if c[5] else "no eyelids"])
		check(not rows[-1][0] and rows[-1][1] == c[6], "%s: phase %d after the load (%d)" % [c[7], c[6], rows[-1][1]])
		b.dispose()


## The voice's fighter: the computer's (DAT_00419dcc) with one player; with two (DAT_00419d12 set) the incumbent's opponent
## (DAT_00419dd4 + 0x22cc), none without an incumbent.
func _voice_target() -> void:
	var none := RoundFlow.NO_OWN_SOUND
	var cases := [   # [humans, incumbent side, the slot asked (-1 none), what]
		[[false, true], -2, 1, "the player on side 1: the computer is P1 (slot 1)"],
		[[true, true], 0, 0, "versus, P1 holds the cabinet: P2's bank (slot 0)"],
		[[true, true], 1, 1, "versus, P2 holds the cabinet: P1's bank (slot 1)"],
		[[true, true], -1, -1, "versus without an incumbent: none"],
	]
	for c in cases:
		var b := _pair(0xd if c[0] == [true, true] else 1, c[0])
		if c[1] != -2:
			b.set_incumbent(c[1])
		b.battle_load()
		var got := _events(_run(b), 6, none)
		var want := [] if c[2] < 0 else [[0x47, Vector2i(c[2], BattleLoad.VOICE_ENTRY)]]
		check(got == want, "%s (%s)" % [c[3], got])
		b.dispose()


## The result lock DAT_00419d4c holds the load (the scene's end, the task's state 1 and the stage loader); cleared, the task goes on
## as after its step 163: state 2 at once, the state word 2 two frames later, 3 when the cameras' read is done 6 frames on, the end
## the frame after.
func _lock() -> void:
	var b := _pair(1)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
	b.battle_load()
	var rows := _run(b, 300)
	check(rows[-1][0] and rows[-1][1] == 0 and rows[-1][5] == 1, "300 frames under the lock: still loading, the state word 1")
	check(_events(rows, 7, []).is_empty() and _events(rows, 6, RoundFlow.NO_OWN_SOUND).is_empty(), "no sound under the lock")
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 0)
	rows = _run(b, 10)
	var words := rows.map(func(w: Array) -> int: return w[5])
	check(rows.size() == 10 and words.slice(0, 9) == [1, 1, 2, 2, 2, 2, 2, 2, 3] and not rows[9][0] and rows[9][1] == 6,
			"the lock cleared: the state words 2 / 3, phase 6 nine frames later (%s)" % [rows.map(func(w): return w.slice(0, 6))])
	b.dispose()


## The task's stream wait (Legend or Standard with DAT_0041a7f0: the counter's frame 0 starts the stream 0x17c, Bgm.play): state 1
## holds while it plays (Bgm.busy) until the scene's counter passes 0x13e; the scene steps first, so state 1 passes at frame 319
## (the counter 319), the state word 2 comes at 321, 3 at 327 (the cameras' read) and the end at 328.  A stream the host reports ended (Bgm.finished) at frame 0
## holds nothing; mode 3 plays the jingle instead.
func _stream_wait() -> void:
	for c in [[0x1b, true, 328], [1, true, 328], [0x1b, false, LOAD_FRAMES], [3, true, LOAD_FRAMES]]:
		var b := _pair(c[0])
		b.m.w8(MotionVM.g(KoReplay.G_DEMO), 1)
		b.battle_load()
		_frame(b)
		var stream: bool = c[0] != 3
		check(b.round.bgm.file == (BattleLoad.STREAM if stream else Bgm.JINGLE_FILE),
				"mode 0x%x: the %s at the counter's frame 0" % [c[0], "stream 0x17c" if stream else "jingle"])
		if not c[1]:
			b.round.bgm.finished()
		var rows := _run(b, 500)
		check(rows.size() == c[2], "mode 0x%x, stream %s: the load ends at frame %d (%d)" % [c[0], c[1], c[2], rows.size()])
		b.dispose()


## FUN_001a8b10(2)'s task kinds: 1 with a boss on either side, 2 in the modes 10 / 0x10 / 0x13, none in mode 0xf (the load ends
## at its first frame), else 0.
func _kinds() -> void:
	for c in [[1, 0x13, BattleLoad.KIND_BOSS], [1, 0, BattleLoad.KIND_PLAIN], [0x10, 0, BattleLoad.KIND_EVENT],
			[0xf, 0, BattleLoad.KIND_NONE], [0x1a, 0x27, BattleLoad.KIND_BOSS]]:
		var b := _pair(c[0])
		if c[1] != 0:
			b.m.w16(P1 + 0x2320, c[1])
		b.battle_load()
		check(b.vm.gs32(BattleLoad.G_TASK_KIND) == c[2] and b.vm.gs32(BattleLoad.G_TASK) == int(c[2] != BattleLoad.KIND_NONE),
				"mode 0x%x, P1 id 0x%x: kind %d" % c)
		if c[2] == BattleLoad.KIND_NONE:
			check(_run(b).size() == 1, "mode 0xf: no task, the load ends at its frame 0")
		b.dispose()


## A continue's reload (phase 0xa -> 7) has no load: battle_start goes to phase 7 in the profile 1.
func _continue() -> void:
	var b := _pair(1)
	b.battle_start(1)
	_frame(b)
	check(not b.round.loading() and b.round.phase() == 7 and b.vm.gs16(BattleLoad.G_PROFILE) == 1, "a continue: phase 7, no load")
	b.dispose()


## sc3_fighter_ready(f, 1) in the profile 2 (regression: it logged a gap and took profile 1's checks): the model, then Olcadan or a
## boss's load at once, else the weapon; +0x5360 and phase 0x17 do not count.
func _ready_profile() -> void:
	var b := _pair(1)
	var hr := HitResolve.new(b.vm)
	b.battle_load()
	var m := b.m
	m.w32(P1 + 0x5360, 0)
	check(hr.ready(P1), "profile 2: model and weapon in, +0x5360 ignored")
	m.w32(P1 + 0x5354, 0)
	check(not hr.ready(P1), "profile 2: the weapon not in")
	m.w16(P1 + 0x2320, Roster.RANDOM_ID)
	check(hr.ready(P1), "profile 2: Olcadan needs his model alone")
	m.w16(P1 + 0x2320, 0)
	m.w32(MotionVM.g(BattleLoad.G_TASK_KIND), BattleLoad.KIND_BOSS)
	check(hr.ready(P1), "profile 2: a boss's load needs the model alone")
	m.w32(P1 + 0x5350, 0)
	check(not hr.ready(P1), "profile 2: the model not in")
	check(b.vm.unknown.is_empty(), "profile 2 logs nothing")
	m.w32(P1 + 0x5350, 5)
	m.w32(P1 + 0x5354, 5)
	m.w16(MotionVM.g(BattleLoad.G_PROFILE), 1)
	check(not hr.ready(P1), "profile 1: +0x5360 counts")
	b.dispose()
	# Regression: the profile 2 without a BattleLoad (a world restored from a capture of the game's load) read the unmapped task
	# kind word DAT_0042a5f8 (EeMem printed "no region" on every call); it reads no task now.
	var c := _pair(1)
	var hc := HitResolve.new(c.vm)
	check(not c.m.has(MotionVM.g(BattleLoad.G_TASK_KIND), 4) and BattleLoad.task_kind_now(c.m) == BattleLoad.KIND_NONE,
			"no load: the task kind word unmapped, no task")
	c.m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_LOAD)
	check(hc.ready(P1), "profile 2 without a load: model and weapon in")
	c.m.w32(P1 + 0x5354, 0)
	check(not hc.ready(P1), "profile 2 without a load: no boss's load, the weapon counts")
	c.dispose()


## The screen (regression: a black LOADING stand-in for the sprite 0x2a): FUN_001ebb38's VS picture by mode and battle, the sprite
## task's frames (the task's first step to its exit), NOW LOADING only in state 1 of the text modes.
func _screen() -> void:
	for c in [[1, 0, BattleLoad.PICTURE], [1, 8, 0x48], [1, 9, 0x47], [1, 7, BattleLoad.PICTURE], [0xd, 9, BattleLoad.PICTURE],
			[0x1b, 0, BattleLoad.PICTURE]]:
		var b := _pair(c[0])
		b.m.w16(MotionVM.g(RoundFlow.G_BATTLE), c[1])
		b.battle_load()
		check(b.round.load.picture() == c[2], "mode 0x%x, battle %d: the picture 0x%x" % c)
		b.dispose()
	var lg := _pair(0x1b)
	lg.m.w8(MotionVM.g(KoReplay.G_DEMO), 1)
	lg.battle_load()
	check(lg.round.load.picture() == BattleLoad.PICTURE_LEGEND, "Legend with DAT_0041a7f0 set: a2/0071")
	lg.dispose()
	var s := _pair(1)
	s.battle_load()
	var shown := []
	var text := false
	var ld := s.round.load
	for n in LOAD_FRAMES + 1:
		_frame(s)
		if s.round.load == null:
			break
		shown.append(ld.showing())
		text = text or ld.loading_text()
	check(shown.size() == LOAD_FRAMES and shown.all(func(v: bool) -> bool: return v) and not ld.showing(),
			"the picture's sprite task runs on every load frame (%d) and ends with the task" % shown.size())
	check(not text, "no NOW LOADING in a Standard battle (profile 2, mode 1)")
	s.dispose()
	var t := _pair(7)
	t.battle_load()
	var states := []
	for n in 60:
		_frame(t)
		if t.round.load == null:
			break
		states.append([t.round.load.state, t.round.load.loading_text()])
	var on := states.filter(func(r: Array) -> bool: return r[1])
	check(not on.is_empty() and on.all(func(r: Array) -> bool: return r[0] == 1) and states.any(func(r: Array) -> bool: return r[0] == 0 and not r[1]),
			"mode 7: NOW LOADING in the task's state 1 only (%d of %d frames)" % [on.size(), states.size()])
	t.dispose()


## Fighter ids (+0x2320 / +0x2322) of the pair, P1 then P2, each on its own side (+0x22c0: `_pair` swaps the own-bank slots).
func _ids(b: Bout, ids: Array) -> void:
	for k in 2:
		b.m.w16(b.round.fighters[k] + MotionVM.F_ID, ids[k])
		b.m.w16(b.round.fighters[k] + MotionVM.F_RES_ID, ids[k])
		b.m.w8(b.round.fighters[k] + 0x22c0, k)


## The VS set-up (vs_load1.json: Standard, Zasalamel id 36 on P1 vs Raphael id 21 on P2): at the counter's frame 0 both stand at
## their side's row of the table (FUN_001e3818: position, body point, the followed point 1.19999993 above, the facing and the root
## yaw), the values 7 = 0 / 8 = 3 overwritten by the fighter reset FUN_001e3d88 right after (1 / 1: the VS clips then write the
## 0 / 2 of vs_load1.json, _vs_clips), the wind 0.2 and the draw mode on, a5/0000's pack in bank 2; without the host's common KH11 the
## own table stays; the human's battle is counted (the computer's not).  The task's state word 3 lifts both to y 20; at the end the
## wind is 1 and the draw mode off; phase 6's frame 0 runs the match reset: each fighter's own KH11 back (regression: the entrance
## would have run on the common table), the channels reset.
func _vs_setup() -> void:
	var b := _pair(1)
	var m := b.m
	_ids(b, [36, 21])
	var own := [m.u32(P1 + MotionVM.F_KH11), m.u32(P2 + MotionVM.F_KH11)]
	m.w8(P2 + BattleLoad.F_CPU, 1)
	b.battle_load()
	var ld := b.round.load
	_frame(b)
	check(b.vm.gs32(BattleLoad.G_COUNTER) == 0 and ld.posed and ld.wind == BattleLoad.VS_WIND, "frame 0: the set-up, wind 0.2, posed")
	var want := [Vector4(-0.479999989, 2.1099999, -0.50999999, 0.00999999978), Vector4(0.389999986, 2.06999993, -0.279999971, -0.0199999996)]
	for k in 2:
		var f: int = [P1, P2][k]
		var w: Vector4 = want[k]
		var pos := Vector3(m.f32(f + MotionVM.F_POS), m.f32(f + MotionVM.F_POS + 4), m.f32(f + MotionVM.F_POS + 8))
		check(pos == Vector3(w.x, w.y, w.z) and m.f32(f + 0x4454) == w.y and m.f32(f + MotionVM.F_FACING) == w.w,
				"side %d at its VS stand %s (%s)" % [k, w, pos])
		check(m.f32(f + 0x3d74) == EeMem.f(w.y + FighterMotion.FOLLOW_LIFT), "side %d: the followed point" % k)
		check(m.s16(f + MotionVM.F_VALUES + 14) == 1 and m.s16(f + MotionVM.F_VALUES + 16) == 1,
				"side %d: values 7 = 0 / 8 = 3, then the reset's 1 / 1" % k)
		check(m.u32(f + MotionVM.F_PACKS + 8) == FighterMotion.PACK_COMMON, "side %d: a5/0000's pack in bank 2" % k)
		check(m.u32(f + MotionVM.F_KH11) == own[k], "side %d: no common KH11 mapped, the own table stays" % k)
	check(m.s32(P1 + BattleLoad.F_BATTLES) == 1 and m.s32(P2 + BattleLoad.F_BATTLES) == 0, "the human's battle counted")
	var lifted := false
	var ended := false
	for n in 400:
		var was := b.vm.gs32(BattleLoad.G_TASK)
		_frame(b)
		if was != BattleLoad.DONE and b.vm.gs32(BattleLoad.G_TASK) == BattleLoad.DONE and b.round.loading():
			lifted = m.f32(P1 + MotionVM.F_POS + 4) == BattleLoad.LIFT and m.f32(P2 + MotionVM.F_POS + 4) == BattleLoad.LIFT
		if not b.round.loading():
			ended = true
			break
	check(lifted, "the state word 3: both lifted to y 20")
	check(ended and not ld.posed and ld.wind == BattleLoad.RUN_WIND, "the end: wind 1, the draw mode off")
	check(b.round.phase() == 6 and m.u32(P1 + MotionVM.F_KH11) == own[0] and m.u32(P2 + MotionVM.F_KH11) == own[1]
			and b.round.own_kh11.is_empty(), "phase 6's frame 0: the own KH11 tables")
	b.dispose()
	# mode 0x13: no lift
	var c := _pair(0x13)
	_ids(c, [36, 21])
	c.battle_load()
	var high := false
	for n in 400:
		_frame(c)
		high = high or c.m.f32(P1 + MotionVM.F_POS + 4) == BattleLoad.LIFT
		if not c.round.loading():
			break
	check(not high, "mode 0x13: no lift")
	c.dispose()


## FUN_001a7b58 while a fighter is not ready (the counter at -1): both placed every frame, the ready one at its stand, the other
## at the waiting stand (x 0.47 on P2, y 2.15 drawn / 12.15 hidden, facing -0); FUN_001aa808 does not count.  An id above 0x30
## takes the row id - 0x11; +0x2320 = 0x25 takes row 0x24 whatever +0x2322 says.
func _vs_wait() -> void:
	var b := _pair(1)
	var m := b.m
	_ids(b, [36, 21])
	m.w32(P2 + RoundFlow.F_READY, 0)
	b.battle_load()
	_frame(b)
	_frame(b)
	check(b.vm.gs32(BattleLoad.G_COUNTER) == -1 and not b.round.load.posed, "not ready: the counter held, no set-up")
	check(m.f32(P1 + MotionVM.F_POS) == EeMem.f(-0.479999989) and m.f32(P1 + MotionVM.F_POS + 4) == EeMem.f(2.1099999), "the ready side at its stand")
	check(m.f32(P2 + MotionVM.F_POS) == EeMem.f(BattleLoad.VS_WAIT_X) and m.f32(P2 + MotionVM.F_POS + 4) == EeMem.f(BattleLoad.VS_WAIT_HIDDEN_Y)
			and m.f32(P2 + MotionVM.F_POS + 8) == 0.0, "the other at the waiting stand (hidden: 12.15)")
	check(m.u32(P2 + MotionVM.F_FACING) == 0x80000000, "P2 waits facing -0")
	check(m.s32(P1 + BattleLoad.F_BATTLES) == 0, "no set-up, no count")
	b.round.show(P2, true)
	b.round.load.vs_place(P2)
	check(m.f32(P2 + MotionVM.F_POS + 4) == EeMem.f(BattleLoad.VS_WAIT_Y), "drawn: y 2.15")
	m.w16(P2 + MotionVM.F_ID, 0x25)
	m.w32(P2 + RoundFlow.F_READY, 1)
	b.round.load.vs_place(P2)
	check(m.f32(P2 + MotionVM.F_POS) == EeMem.f(0.459999979), "+0x2320 = 0x25: row 0x24")
	m.w16(P2 + MotionVM.F_ID, 0x32)
	m.w16(P2 + MotionVM.F_RES_ID, 0x32)
	b.round.load.vs_place(P2)
	check(m.f32(P2 + MotionVM.F_POS) == EeMem.f(0.409999996) and m.f32(P2 + MotionVM.F_POS + 8) == EeMem.f(-0.279999971), "id 0x32: row 0x21")
	b.dispose()


## With select_motions.glb: the common KH11 (map_common) at the set-up picks the VS poses of the common pack in scene 8 under the
## profile 2: Zasalamel (36) motion 4, clip 0x1402; Raphael (21) motion 5, clip 0x13e7 (vs_load1.json); the own table back at the
## end.  The women take 6 / 7 by their fighter record's female byte (query 0x59; console_enbu_2.json: Tira's 6 on clip 0x1353;
## regression: the byte was 0 for everyone).  The clip is the fighter's whatever its side (common script 2: START_SUB_CLIP by the
## resource id, query 107): a mirror match, Raphael on both sides, plays his 0x13e7 on both (not the records' own clip 0x13e1),
## motions 4 / 5 by the side (query 24), the sides' turns their stands' alone.  Skipped without the asset.
func _vs_clips() -> void:
	if not ResourceLoader.exists(SelectView3D.SELECT_MOTIONS):
		print("skip: no %s (make import): the VS poses" % SelectView3D.SELECT_MOTIONS)
		return
	var n := (load(SelectView3D.SELECT_MOTIONS) as PackedScene).instantiate()
	var kh: Dictionary = SelectView3D._root_extras(n).get("sc3_kh11", {})
	n.free()
	var b := Bout.new()
	for s in [[36, -1.0], [21, 1.0]]:
		b.add({fighter_id = s[0], resource_id = s[0], common_frames = kh.get("common_frames", [])}, Vector3(s[1], 0, 0), 0.0)
	b.set_mode(1)
	b.set_humans([true, false])
	b.legs_on = false
	b.m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	var own := b.m.u32(P1 + MotionVM.F_KH11)
	BattleLoad.map_common(b.m, Marshalls.base64_to_raw(kh.get("table", "")))
	b.battle_load()
	_frame(b)
	check(b.m.u32(P1 + MotionVM.F_KH11) == BattleLoad.COMMON_KH11_AT, "the common KH11 at the set-up")
	_frame(b)                                         # the set-up runs after the frame's motion step: its pose the next
	var got := []
	for s in b.sides:
		got.append([s.motion(0), b.m.u16(s.f + MotionVM.F_PLAYERS + 2)])
	check(got == [[4, 0x1402], [5, 0x13e7]], "the VS poses: motion 4 clip 0x1402, motion 5 clip 0x13e7 (%s)" % [got])
	var vs_values := []
	for s in b.sides:
		vs_values.append([b.m.s16(s.f + MotionVM.F_VALUES + 14), b.m.s16(s.f + MotionVM.F_VALUES + 16)])
	check(vs_values == [[0, 2], [0, 2]], "the VS poses' values 7 = 0, 8 = 2 (vs_load1.json at the counter's 0): %s" % [vs_values])
	check(b.vm.unknown.is_empty(), "the VS poses log nothing: %s" % [b.vm.unknown.keys()])
	var women := Bout.new()
	for s in [[0x23, -1.0], [0x22, 1.0]]:              # Tira, Setsuka
		women.add({fighter_id = s[0], resource_id = s[0], common_frames = kh.get("common_frames", [])}, Vector3(s[1], 0, 0), 0.0)
	women.set_mode(1)
	women.set_humans([true, false])
	women.legs_on = false
	women.m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	BattleLoad.map_common(women.m, Marshalls.base64_to_raw(kh.get("table", "")))
	women.battle_load()
	_frame(women)
	_frame(women)
	var wgot := []
	for s in women.sides:
		wgot.append([s.motion(0), women.m.u8(women.m.u32(s.f + 0x234c) + FighterInfo.FEMALE)])
	check(wgot == [[6, 1], [7, 1]] and women.m.u16(P1 + MotionVM.F_PLAYERS + 2) == 0x1353,
			"the women's VS poses: motions 6 / 7 by their female byte, Tira's clip 0x1353 (%s, clip 0x%x)" % [wgot,
			women.m.u16(P1 + MotionVM.F_PLAYERS + 2)])
	women.dispose()
	var mirror := Bout.new()
	for x in [-1.0, 1.0]:                               # Raphael (21) on both sides
		mirror.add({fighter_id = 21, resource_id = 21, common_frames = kh.get("common_frames", [])}, Vector3(x, 0, 0), 0.0)
	mirror.set_mode(1)
	mirror.set_humans([true, false])
	mirror.legs_on = false
	mirror.m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	BattleLoad.map_common(mirror.m, Marshalls.base64_to_raw(kh.get("table", "")))
	mirror.battle_load()
	_frame(mirror)
	_frame(mirror)
	var mgot := []
	for s in mirror.sides:
		mgot.append([s.motion(0), mirror.m.u16(s.f + MotionVM.F_PLAYERS + 2), mirror.m.f32(s.f + MotionVM.F_FACING)])
	var stands: Array = BattleLoad.VS_PLACES[20]          # Raphael's row (id 21 - 1)
	check(mgot == [[4, 0x13e7, (stands[0] as Vector4).w], [5, 0x13e7, (stands[1] as Vector4).w]],
			"a mirror match: Raphael's clip 0x13e7 on both sides, motions 4 / 5, each side's stand facing (%s)" % [mgot])
	mirror.dispose()
	for k in 400:
		_frame(b)
		if not b.round.loading():
			break
	check(b.m.u32(P1 + MotionVM.F_KH11) == own, "phase 6: the own KH11 back")
	b.dispose()


## FUN_001e3818 (FighterMotion.put, regression: it left the moved distance, +0x444c, the clip players' root words, +0x43a0 and the
## tracking words, and lifted the followed point by 1.2 instead of 0x3f999999): everything it clears is 0, +0x439c = facing +
## +0x16f4 unwrapped, +0x43a0 kept under a throw (+0x238c).
func _put() -> void:
	var b := _pair(1)
	var m := b.m
	for o in [0x438c, 0x444c, 0x43a0, 0x4328, 0x4334]:
		m.wf(P1 + o, 3.0)
	for p in FighterMotion.ROOT_PLAYERS:
		m.wf(P1 + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + 0x60, 2.0)
		m.wf(P1 + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + 0x78, 2.0)
	m.wf(P1 + 0x16f4, 0.25)
	FighterMotion.put(m, P1, Vector3(1.0, 0.5, -2.0), 0.375)
	var zero := true
	for o in [0x438c, 0x444c, 0x43a0, 0x4328, 0x4334]:
		zero = zero and m.f32(P1 + o) == 0.0
	for p in FighterMotion.ROOT_PLAYERS:
		zero = zero and m.f32(P1 + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + 0x60) == 0.0
		zero = zero and m.f32(P1 + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * p + 0x78) == 0.0
	check(zero, "put clears the moved distance, +0x444c, +0x43a0, the tracking and root words")
	check(m.f32(P1 + 0x3d74) == EeMem.f(0.5 + 1.19999993) and m.f32(P1 + 0x439c) == 0.625, "put: the followed point, the root yaw")
	m.w8(P1 + 0x238c, 1)
	m.wf(P1 + 0x43a0, 3.0)
	FighterMotion.put(m, P1, Vector3.ZERO, 0.0)
	check(m.f32(P1 + 0x43a0) == 3.0, "put keeps +0x43a0 under a throw")
	b.dispose()


## Regression: the world step ran through the battle load and the stage intro, so the ground pass dropped the VS stands (y 2.07)
## to the stage's floor.  The load's set-up FUN_001a8b10 stops the world (FUN_001ddbb0, DAT_00419d10 = 0); phase 7's frame 0
## starts it (FUN_001aef60(1) -> FUN_001b1128 -> FUN_001dd9f0), the feet task holding the feet for its first three runs; phase
## 10 stops it, phase 1's frame 0 starts it again; FUN_001b1128 outside the profile 1 stops it (vs_load1.json: the flag 0 from
## the load to phase 6, the stands unmoved).
func _world() -> void:
	var b := _pair(1)
	var m := b.m
	var r := b.round
	_ids(b, [36, 21])
	check(r.world_runs(), "a bare bout's world runs")
	b.battle_load()
	check(not r.world_runs(), "the load's set-up stops the world")
	var mass := P1 + WorldStep.OWNER + WorldStep.O_MASS
	m.wf(mass, 123.0)                                 # the world step's first write (push_and_follow)
	var held := true
	var stands := true
	var frames := 0
	while r.loading() and frames < 400:
		_frame(b)
		frames += 1
		held = held and not r.world_runs()
		if r.loading() and r.load.posed and b.vm.gs32(BattleLoad.G_TASK) < BattleLoad.DONE:   # (then lifted to y 20)
			stands = stands and m.f32(P1 + MotionVM.F_POS + 4) == EeMem.f(2.1099999) \
					and m.f32(P2 + MotionVM.F_POS + 4) == EeMem.f(2.06999993)
	check(held and m.f32(mass) == 123.0, "no world step in the load")
	check(stands, "the VS stands unmoved to the load's end")
	while not (r.phase() == 7 and b.vm.gs32(RoundFlow.G_PHASE_TIME) == 0) and frames < 1000:
		held = held and not r.world_runs()
		_frame(b)
		frames += 1
	check(held and m.f32(mass) == 123.0, "no world step in phase 6")
	check(r.phase() == 7 and r.world_runs() and r.world_age == 0, "phase 7's frame 0 starts the world (%d %d %s %d)" % [
			r.phase(), b.vm.gs32(RoundFlow.G_PHASE_TIME), r.world_runs(), r.world_age])
	var feet := []
	for k in 5:
		feet.append(r.world_feet())
	check(feet == [false, false, false, true, true], "the feet task's first three runs hold the feet: %s" % [feet])
	_frame(b)
	check(m.f32(mass) != 123.0, "the world step runs from phase 7's next frame")
	r.set_phase(RoundFlow.NEXT_ROUND)
	var age := r.world_age
	check(r.world_runs() and age > 0, "the world runs through phase 10")
	_frame(b)
	check(r.phase() == 1 and r.world_runs() and r.world_age >= age, "phase 1's frame 0 does not start it anew")
	m.w16(MotionVM.g(BattleLoad.G_PROFILE), BattleLoad.PROFILE_LOAD)
	r.match_reset()
	check(not r.world_runs(), "the round set-up outside the profile 1 stops the world")
	b.dispose()
