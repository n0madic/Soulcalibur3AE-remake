extends SceneTree
## Tests of remake/engine/bgm.gd (Bgm) and its calls from the battle (docs/05 5.1 "The battle's BGM"; A10 FUN_0027cec8,
## FUN_0027cfe0, FUN_0027d798, FUN_0027daa8, FUN_0027dba0, FUN_00276850, FUN_002765a0, FUN_002780f0).
##
##   godot --headless --path remake --script res://tests/test_bgm.gd
##
## Without assets: the output volume, the level's clamps, the fade and its lock, the ramp (only while the stream plays, its stop at
## the goal), the stage's track and the other starts, the gate, and the levels a Standard battle sets from its load to the fight,
## at the round's end, the K.O. replay and phase 5, the attract bout's silence and the load's stream case.

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const LOAD_FRAMES := 172                  # BattleLoad: the load ends (phase 6's frame 0) at this frame

var failures := 0


func _initialize() -> void:
	_out_vol()
	_levels()
	_fade()
	_ramp()
	_starts()
	_gate()
	_battle()
	_phases()
	_attract()
	_stream()
	_jingle()
	_shared()
	_smpl()
	_prepare()
	check(EeMem.missing.is_empty(), "no read outside the memory regions: %s" % [EeMem.missing.keys().map(func(a): return "0x%x" % a)])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Two model-less fighters in a bout of `mode` with one player on side 0, on stage `stage`.
func _pair(mode := GameFlow.MODE_STANDARD, stage := 4) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode)
	b.set_humans([true, false])
	b.set_stage(stage)
	b.legs_on = false
	return b


## The stream past its preparing statuses (Bgm.prepare_step) without a frame of the rest.
static func _ready(g: Bgm) -> void:
	while g.status == Bgm.READING or g.status == Bgm.DECODING:
		g.prepare_step()


## One game frame (the 1ST tasks, then the world step with the phase step).
func _frame(b: Bout) -> void:
	b.step(PackedInt32Array([0, 0]), [])
	b.world_step()


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 1e-6


## FUN_002765a0 / FUN_00276518: level x 7 / 12 x 0.8 in 0.1 dB, truncated toward zero, -999 below -99.9 dB and for 0.
func _out_vol() -> void:
	var b := _pair()
	var g := b.round.bgm
	for c in [[1.0, -66], [0.629999936, -106], [0.559999943, -116], [0.426999956, -140], [0.384999931, -149],
			[0.468999952, -131], [0.300999969, -170], [2.0, -5], [0.0, -999], [1e-6, -999]]:
		g.volume = c[0]
		check(g.out_vol() == c[1], "the level %s: %d (%d)" % [c[0], c[1], g.out_vol()])
	b.m.w32(MotionVM.g(OperatorSettings.G_VOLUMES[0]), 12)
	g.volume = 1.0
	check(g.out_vol() == -19, "the operator's level 12: -1.9 dB (%d)" % g.out_vol())
	b.m.w32(MotionVM.g(OperatorSettings.G_VOLUMES[0]), 0)
	check(g.out_vol() == -999, "the operator's level 0: silent (%d)" % g.out_vol())
	b.dispose()


## FUN_0027daa8: the level clamped to 0 .. 2, the fade's step and stop flag cleared.
func _levels() -> void:
	var b := _pair()
	var g := b.round.bgm
	g.step_size = 0.1
	g.stop_at_end = true
	g.set_volume(3.0)
	check(g.volume == 2.0 and g.step_size == 0.0 and not g.stop_at_end, "set_volume(3): 2, no fade, no stop")
	g.set_volume(-1.0)
	check(g.volume == 0.0, "set_volume(-1): 0")
	g.set_volume(0.63)
	check(g.volume == EeMem.f(0.63), "set_volume(0.63): float32")
	b.dispose()


## FUN_0027dba0: `from` >= 0 sets the level (at most 1), `to` < 0 is the level (no fade), the step (goal - level) / frames, a step
## of at most 1e-6 the goal at once; nothing but the previous level under the result lock DAT_00419d4c.
func _fade() -> void:
	var b := _pair()
	var g := b.round.bgm
	g.set_volume(0.5)
	g.fade(1.5, 0.25, 10, true)
	check(g.volume == 1.0 and g.target == 0.25 and _near(g.step_size, -0.075) and g.stop_at_end and g.previous == 0.5,
			"fade(1.5, 0.25, 10, stop): from 1, step -0.075 (%s %s %s)" % [g.volume, g.target, g.step_size])
	g.fade(-1.0, -1.0, 30, false)
	check(g.volume == 1.0 and g.target == 1.0 and g.step_size == 0.0 and not g.stop_at_end, "fade(-1, -1): no step, the goal the level")
	g.set_volume(0.5)
	g.fade(-1.0, 0.50002, 30, false)
	check(g.step_size == 0.0 and g.volume == EeMem.f(0.50002), "a step of at most 1e-6: the goal at once (%s)" % g.volume)
	g.set_volume(0.2)
	g.fade(-1.0, 5.0, 4, false)
	check(g.target == 1.0 and _near(g.step_size, 0.2), "the goal at most 1 (%s, %s)" % [g.target, g.step_size])
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
	g.set_volume(0.3)
	g.fade(0.9, 0.0, 10, true)
	check(g.volume == EeMem.f(0.3) and g.step_size == 0.0 and not g.stop_at_end and g.previous == EeMem.f(0.3),
			"under the result lock: nothing but the previous level")
	b.dispose()


## FUN_00276850: the fade steps only while the stream plays, reaches its goal exactly, then stops the stream if asked to.
func _ramp() -> void:
	var b := _pair()
	var g := b.round.bgm
	g.set_volume(0.384999931)
	g.fade(-1.0, 0.468999952, 30, false)
	for n in 5:
		g.step()
	check(g.volume == EeMem.f(0.384999931), "stopped: no ramp")
	g.play(3)
	_ready(g)
	g.set_volume(0.384999931)
	g.fade(-1.0, 0.468999952, 30, false)
	var frames := 0
	while g.step_size != 0.0 and frames < 100:
		g.step()
		frames += 1
	check(frames >= 30 and frames <= 31 and g.volume == EeMem.f(0.468999952) and g.busy(),
			"0.385 -> 0.469 in 30 frames: %d frames, %s" % [frames, g.volume])
	g.fade(-1.0, 0.0, 30, true)
	for n in 31:
		g.step()
	check(g.volume == 0.0 and g.status == Bgm.STOPPED and not g.busy(), "a fade to 0 with stop: the stream stopped at its goal")
	g.play(3)
	g.fade(-1.0, 0.5, 10, false)
	g.finished()
	g.step()
	check(g.volume == 1.0 and g.status == Bgm.PLAYEND and not g.busy(), "played to its end: no ramp, not busy")
	g.play(3)
	_ready(g)
	g.set_volume(1.9)
	g.step_size = 0.5
	g.target = 3.0
	g.step()
	check(g.volume == 2.0 and g.step_size == 0.5, "the ramp clamps the level at 2 (FUN_0027db18)")
	b.dispose()


## FUN_0027cec8 (3 n of the stage id's byte; > 0x1e a random 1 .. 0x1d, 0 the track of stage 5, the word 0 the file 0x1b),
## FUN_0027cfe0 (a file), both at the level 1.0 with the track word; FUN_0027d798 (the jingle, else the file 0) keeps both.
func _starts() -> void:
	var b := _pair()
	var g := b.round.bgm
	for c in [[1, 3], [4, 12], [0x105, 15], [0x100, 15], [0, 0x1b], [0x1e, 0x5a], [0x1f, -1], [0x2ff, -1]]:
		g.set_volume(0.2)
		var s := g.serial
		var before := b.vm.rng.copy()
		g.play_stage(c[0])
		var want: int = c[1] if c[1] >= 0 else (before.mt_int() % 0x1d + 1) * 3   # MT19937 % 0x1d, then 3 n
		check(g.file == want and g.track == want and g.volume == 1.0 and g.serial == s + 1 and g.busy(),
				"play_stage(0x%x): file %d (%d), level 1" % [c[0], want, g.file])
		check(before.same_state(b.vm.rng), "play_stage(0x%x): %s" % [c[0], "no draw" if c[1] >= 0 else
				"the random stage draws one MT19937 int from the bout's generator"])
	g.play_stage(7)                        # the track word 21 the jingles keep
	g.set_volume(0.63)
	g.jingle(Bgm.JINGLE)
	check(g.file == Bgm.JINGLE_FILE and g.track == 21 and g.volume == EeMem.f(0.63), "the jingle: from memory, level and track kept")
	g.jingle(0x150)
	check(g.file == 0 and g.track == 21, "another jingle id: the file 0")
	g.set_volume(0.56)
	g.play(0x17c)
	check(g.file == 0x17c and g.track == 0x17c and g.volume == 1.0, "play(0x17c): level 1")
	b.dispose()


## FUN_002780f0: a player's bout outside the scenes 6 / 0xd / 10 / 0x24, else SOUND IN ATTRACT MODE (OperatorSettings).
func _gate() -> void:
	var b := _pair()
	var g := b.round.bgm
	check(g.allowed(), "a player's battle: allowed")
	b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 1)
	check(g.allowed(), "an attract bout with SOUND IN ATTRACT MODE (the default): allowed")
	var s := OperatorSettings.new()
	s.attract_sound = false
	s.write_globals(b.vm)
	check(not g.allowed(), "an attract bout without SOUND IN ATTRACT MODE: not allowed")
	g.play_stage(4)
	check(g.file == Bgm.NONE and not g.busy(), "not allowed: nothing starts")
	b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0)
	for scene in [6, 0xd, 10, 0x24]:
		b.m.w32(MotionVM.g(MotionVM.G_SCENE), scene)
		check(not g.allowed(), "scene 0x%x without SOUND IN ATTRACT MODE: not allowed" % scene)
	b.m.w32(MotionVM.g(MotionVM.G_SCENE), 8)
	check(g.allowed(), "scene 8: allowed")
	b.dispose()


## A Standard battle from its load: level 0, the jingle at 0.63 at the counter's frame 0, the stage's track then phase 6's 0.56 at
## the load's end, phase 7's fade to 0.427, phase 1's to 0.385 and phase 2's to 0.469, each in 30 frames.
func _battle() -> void:
	var b := _pair(GameFlow.MODE_STANDARD, 4)
	var g := b.round.bgm
	g.set_volume(1.0)
	b.battle_load()
	check(g.volume == 0.0 and g.file == Bgm.NONE, "the load's set-up: level 0, nothing plays")
	_frame(b)
	check(g.file == Bgm.JINGLE_FILE and g.volume == EeMem.f(0.629999936), "the counter's frame 0: the jingle at 0.63 (%s)" % g.volume)
	for n in LOAD_FRAMES - 1:
		_frame(b)
	check(b.round.loading() and g.file == Bgm.JINGLE_FILE, "the jingle through the load")
	_frame(b)
	check(not b.round.loading() and b.round.phase() == 6 and g.file == 12 and g.track == 12 and g.volume == EeMem.f(0.559999943),
			"the load's end: the stage 4's track 12, phase 6's level 0.56 (%s, %s)" % [g.file, g.volume])
	var levels := {}
	for n in 2000:
		_frame(b)
		var p := b.round.phase()
		if p != 6 and b.vm.gs32(RoundFlow.G_PHASE_TIME) == 0 and not levels.has(p):
			levels[p] = [g.target, g.step_size]
		if p == 2 and b.vm.gs32(RoundFlow.G_PHASE_TIME) == 31:
			break
	check(levels.keys() == [7, 1, 2], "phases 7, 1, 2 after the stage intro (%s)" % [levels.keys()])
	for c in [[7, 0.426999956, 0.559999943], [1, 0.384999931, 0.426999956], [2, 0.468999952, 0.384999931]]:
		var got: Array = levels.get(c[0], [0.0, 0.0])
		check(got[0] == EeMem.f(c[1]) and _near(got[1], (c[1] - c[2]) / 30.0),
				"phase %d's frame 0: the fade to %s in 30 frames (%s)" % [c[0], c[1], got])
	check(g.volume == EeMem.f(0.468999952) and g.step_size == 0.0 and g.busy(), "the fight at 0.469 (%s)" % g.volume)
	b.dispose()


## Phases 3, 4, 5 at their frame 0 (without the result lock) and phase 3's frame 0x50: the level set to 0.385 and kept.
func _phases() -> void:
	var b := _pair()
	var g := b.round.bgm
	var r := b.round
	g.play_stage(4)
	g.set_volume(0.468999952)
	r.set_phase(3)
	_frame(b)
	check(g.target == EeMem.f(0.300999969) and _near(g.step_size, (0.300999969 - 0.468999952) / 30.0), "phase 3: the fade to 0.301")
	while b.vm.gs32(RoundFlow.G_PHASE_TIME) < RoundFlow.BGM_ROUND_END_AT and r.phase() == 3:
		_frame(b)
	check(r.phase() == 3 and g.volume == EeMem.f(0.384999931) and g.step_size == 0.0, "phase 3's frame 0x50: 0.385 at once (%s)" % g.volume)
	r.set_phase(4)
	g.set_volume(0.3)
	_frame(b)
	check(g.target == EeMem.f(0.384999931), "phase 4's frame 0: the fade to 0.385 (%s)" % g.target)
	r.set_phase(5)
	g.set_volume(0.3)
	_frame(b)
	check(g.target == EeMem.f(0.426999956), "phase 5's frame 0: the fade to 0.427 (%s)" % g.target)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), 1)
	g.set_volume(0.3)
	r.set_phase(2)
	_frame(b)
	check(g.volume == EeMem.f(0.3) and g.step_size == 0.0, "under the result lock the fight's fade does nothing")
	b.dispose()


## An attract bout (DAT_00419d1c 1): no jingle (not loud), the load's end goes to phase 1 without the stage's track, and phase 1
## fades nothing.
func _attract() -> void:
	var b := _pair()
	var g := b.round.bgm
	b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 1)
	b.battle_load()
	for n in LOAD_FRAMES + 3:
		_frame(b)
	check(b.round.phase() == 1 and g.file == Bgm.NONE and g.volume == 0.0 and g.step_size == 0.0,
			"the attract's load: silent, phase 1 (%d, %d)" % [b.round.phase(), g.file])
	b.dispose()


## The load's stream case (Legend / Standard with DAT_0041a7f0): the stream 0x17c at the level 1.0 (FUN_0027cfe0 after the 0.56),
## which the task's state 1 waits for.
func _stream() -> void:
	var b := _pair(GameFlow.MODE_LEGEND)
	var g := b.round.bgm
	b.m.w8(MotionVM.g(KoReplay.G_DEMO), 1)
	b.battle_load()
	_frame(b)
	check(g.file == BattleLoad.STREAM and g.volume == 1.0 and g.busy(), "Legend with DAT_0041a7f0: the stream 0x17c at 1.0")
	b.dispose()


## AudioFile.read_wav: a 16-bit mono WAV of 8 samples with an adx2wav smpl loop 2..5 (the ADX loop 2..6) loops 4 samples, the
## sample at the smpl end included (regression: Godot's loop_end took the smpl end as the first sample after the loop).
func _smpl() -> void:
	var path := OS.get_user_data_dir().path_join("test_bgm_smpl.wav")
	var data := PackedByteArray()
	data.resize(16)
	for i in 8:
		data.encode_s16(2 * i, (i + 1) * 1000)
	var fmt := PackedByteArray()
	fmt.resize(16)
	fmt.encode_u16(0, 1); fmt.encode_u16(2, 1); fmt.encode_u32(4, 44100); fmt.encode_u32(8, 88200); fmt.encode_u16(12, 2); fmt.encode_u16(14, 16)
	var smpl := PackedByteArray()
	smpl.resize(60)
	smpl.fill(0)
	smpl.encode_u32(28, 1)
	smpl.encode_u32(44, 2)
	smpl.encode_u32(48, 5)
	var body := "WAVE".to_ascii_buffer()
	for c in [["fmt ", fmt], ["smpl", smpl], ["data", data]]:
		var h := PackedByteArray()
		h.resize(4)
		h.encode_u32(0, (c[1] as PackedByteArray).size())
		body.append_array((c[0] as String).to_ascii_buffer() + h + c[1])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(body.size())
	f.store_buffer(body)
	f.close()
	var st := AudioFile.read_wav(path)
	check(st != null and st.loop_mode == AudioStreamWAV.LOOP_FORWARD and st.loop_begin == 2 and st.loop_end == 6,
			"the smpl loop 2..5 plays 2..5: loop_end 6 (%s)" % (st.loop_end if st else "no file"))
	var pb := st.instantiate_playback()
	pb.start(0.0)
	var out: PackedVector2Array = pb.mix_audio(1.0, 24)
	var seen := []
	for v in out.slice(12):
		seen.append(int(round(v.x * 32768.0)))
	check(seen.slice(0, 4) == seen.slice(4, 8) and seen.slice(0, 4) != seen.slice(1, 5), "a 4-sample loop period: %s" % [seen])
	DirAccess.remove_absolute(path)


## Phase 5 at the match's end (FUN_001ad970's FUN_001ad2c0 / FUN_001b2b20 [B03 0x1ad300 / 0x1b2b60]): the jingle by the match code at
## 0.56 straight on the stream (`track` kept); its task gives the track back from 0 to 0.343 in 180 frames once the jingle ended or
## the phase left 5, when a computer beat the one human in mode 1; nothing in an attract bout, under the result lock or for code 0.
func _jingle() -> void:
	for c in [[0, RoundFlow.MATCH_WIN, RoundFlow.JINGLE_WIN, 0], [1, RoundFlow.MATCH_LOSS, RoundFlow.JINGLE_OTHER, 1],
			[1, RoundFlow.MATCH_VERSUS, RoundFlow.JINGLE_LOSE, 1], [0, RoundFlow.MATCH_VERSUS, RoundFlow.JINGLE_WIN, 0]]:
		var b := _pair()
		var g := b.round.bgm
		var r := b.round
		g.play_stage(4)
		b.m.w8(MotionVM.g(RoundFlow.G_WINNER), c[0])
		b.m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), c[1])
		r.set_phase(5)
		_frame(b)
		check(g.file == c[2] and g.volume == EeMem.f(RoundFlow.JINGLE_LEVEL) and g.step_size == 0.0 and g.track == 12
				and r.jingle_task == c[3], "code %d, winner side %d: jingle 0x%x (0x%x), task %d (%d)" % [c[1], c[0], c[2], g.file,
				c[3], r.jingle_task])
		_frame(b)
		check(r.jingle_task == c[3] and g.file == c[2], "the task waits while the jingle plays")
		g.finished()
		_frame(b)
		check(r.jingle_task == -1, "the jingle's end ends the task")
		if c[3] == 1:
			check(g.file == 12 and g.status == Bgm.READING and g.volume == 0.0 and g.target == EeMem.f(RoundFlow.JINGLE_BACK)
					and _near(g.step_size, RoundFlow.JINGLE_BACK / 180.0),
					"the track back from 0 toward 0.343 in 180 frames, first prepared (%s)" % g.volume)
			for _i in Bgm.PREP_READ + Bgm.PREP_DECODE:
				_frame(b)
			check(g.status == Bgm.PLAYING and g.volume == g.step_size, "... its first step once it plays (%s)" % g.volume)
		else:
			check(g.file == c[2] and not g.busy(), "no track back")
		b.dispose()
	var b := _pair()
	var g := b.round.bgm
	var r := b.round
	g.play_stage(4)
	b.m.w8(MotionVM.g(RoundFlow.G_WINNER), 1)
	b.m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), RoundFlow.MATCH_LOSS)
	r.set_phase(5)
	_frame(b)
	r.set_phase(8)
	_frame(b)
	check(r.jingle_task == -1 and g.file == 12, "the phase left 5 while the jingle plays: the track back")
	for k in 3:
		g.play_stage(4)
		r.set_phase(5)
		b.m.w8(MotionVM.g(RoundFlow.G_MATCH_CODE), [0, 3, 3][k])
		b.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), int(k == 1))
		b.m.w32(MotionVM.g(RoundFlow.G_RESULT_LOCK), int(k == 2))
		_frame(b)
		check(g.file == 12 and r.jingle_task == -1, ["code 0", "an attract bout", "the result lock"][k] + ": no jingle")
	b.dispose()


## The game's Bgm outside a bout (GameFlow.bgm): the flow's words gate it (the quiet scenes, an attract game without SOUND IN
## ATTRACT MODE), lock its fades (a challenger's window) and set its level; a bout takes it (RoundFlow.use_bgm) and gives it back.
func _shared() -> void:
	var g := Bgm.new()
	g.scene = 7
	check(g.allowed(), "the mode select: allowed")
	g.scene = 6
	g.attract_sound = false
	check(not g.allowed(), "the title without SOUND IN ATTRACT MODE: not allowed")
	g.attract_sound = true
	check(g.allowed(), "the title with it: allowed")
	g.scene = 8
	g.attract = true
	g.attract_sound = false
	check(not g.allowed(), "an attract bout without it: not allowed")
	g.attract = false
	g.file = 7
	g.play_memory(0x62)
	check(g.file == 7 and g.loading == 0x62 and g.volume == 1.0, "play_memory: the old file plays on at 1.0 while the read runs")
	for _i in Bgm.LOAD_FRAMES + 1:
		g.step()
	check(g.file == 0x62 and g.memory and g.loading == Bgm.NONE and g.track == 0, "... then the file, the track word kept")
	g.lock = true
	g.set_volume(0.5)
	g.fade(-1.0, 0.0, 30, true)
	check(g.step_size == 0.0 and not g.stop_at_end, "the lock: no fade")
	g.lock = false
	g.level = 12
	g.set_volume(1.0)
	check(g.out_vol() == -19, "the flow's operator level 12 (%d)" % g.out_vol())
	g.play(Bgm.CHALLENGER)
	check(g.take_lines() == [Bgm.CHALLENGER_LINE] and g.take_lines().is_empty(), "0x158 asks for the narrator's line 0x1a once")
	var b := _pair()
	b.round.use_bgm(g)
	check(b.round.bgm == g and g.vm == b.vm, "a bout takes the game's Bgm")
	_ready(g)
	g.fade(-1.0, 0.0, 10, false)
	var v := g.volume
	_frame(b)
	check(g.volume < v, "the bout steps it")
	g.bind(null)
	check(g.vm == null and g.m == null, "and gives it back")
	b.dispose()


## The stream's preparing statuses (CRI ADXT 1 / 2, live music_scenes1.json): a file of bgm.afs 4 frames reading (the start's own
## frame the first), 3 decoding, then playing; a file in memory 1 and 3, after the 5 frames of its read, 1 and 1 where it cuts off a
## playing stream (regression: 3 there too); busy all along, no ramp before PLAYING; the player starts the file once it plays.
func _prepare() -> void:
	var g := Bgm.new()
	g.play(3)
	g.fade(-1.0, 0.5, 10, false)
	var seen := []
	for i in 9:
		g.step()
		seen.append(g.status)
		check(g.busy(), "busy while preparing (frame %d)" % i)
	check(seen == [1, 1, 1, 1, 2, 2, 2, 3, 3], "bgm.afs: 4 frames of 1, 3 of 2, then 3 (%s)" % [seen])
	check(_near(g.volume, 1.0 - 2.0 * (0.5 / 10.0)), "the fade ramps from the first frame of 3 only (%f)" % g.volume)
	var was := g.serial
	g.play_memory(4)
	seen = []
	for i in 11:
		g.step()
		seen.append(g.status)
		check((g.serial == was) == (i < Bgm.LOAD_FRAMES), "the old file until the read is over (frame %d)" % i)
	check(seen == [3, 3, 3, 3, 3, 1, 2, 3, 3, 3, 3], "from memory over a playing stream: the read's 5 frames, 1 frame of 1, 1 of 2, then 3 (%s)" % [seen])
	g.stop()
	g.play_memory(4)
	seen = []
	for i in 11:
		g.step()
		seen.append(g.status)
	check(seen == [0, 0, 0, 0, 0, 1, 2, 2, 2, 3, 3], "after a stop: 3 frames of 2 (%s)" % [seen])
	g.play_memory(5)
	g.drop_load()
	for i in 11:
		g.step()
	check(g.file == 4 and g.status == Bgm.PLAYING, "a read ends with its scene")
	g.stop()
	g.jingle(Bgm.JINGLE)
	seen = []
	for i in 5:
		g.step()
		seen.append(g.status)
	check(seen == [1, 2, 2, 2, 3] and g.memory, "the load's jingle plays from memory at once (%s)" % [seen])
	g.play(5)
	g.finished()
	check(g.status == Bgm.PLAYEND and not g.busy(), "a missing file ends the start while it prepares")
	var pl := BgmPlayer.new()
	pl.enabled = false
	g.play(6)
	pl.sync(g)
	check(g.status == Bgm.PLAYEND and not pl.started, "the player without the sound ends the start at once")
	pl.free()
