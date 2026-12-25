extends SceneTree
## Tests of remake/engine/sound_bus.gd (the sound engine's buses and sliders, docs/05 5.1 "The sliders") and of the phases'
## slider levels (RoundFlow._sliders, GameFlow's menus).
##
##   godot --headless --path remake --script res://tests/test_sound_bus.gd
##
## With SC3_SOUND_CAPTURE=<absolute path of work/captures/sound_state1.json> (the attract, the join, the mode select, the select
## and a Standard bout, each frame's sliders 0x53c008 [B03], the words of the buses 6 .. 14 and the 32 bus volumes) every
## captured slider bus is checked against word x slider x slider (bus 12: word x slider), every slider of two frames in a row
## whose target and step stayed against one step of `frame`, and the bus 11's word during the battle load's end's ramp against
## `loops_start` / `tasks` frame by frame.

var failures := 0


func _init() -> void:
	_start()
	_sliders()
	_fight_levels()
	_ramp()
	_voice()
	_gain()
	_streams()
	_phases()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func f(x: float) -> float:
	return EeMem.f(x)


func _start() -> void:
	var b := SoundBus.new()
	check(b.vol[6] == f(0.5999999642372131) and b.vol[11] == f(0.8999999761581421) and b.vol[12] == f(0.3999999761581421),
			"every bus starts at its word x 1.0 (the literals as stored: 0.6 = 0x3f199999)")
	check(b.vol[30] == SoundBus.mul(f(SoundBus.WORDS[30]), f(7.0 / 12.0)) and b.vol[31] == b.vol[30], "the buses 30 / 31: word 30 x the SE level 7 / 12")
	check(is_equal_approx(b.vol[29], 0.49583327), "the bus 29: word 29 x the voice level 7 / 12 (%f, the game's 0.49583327)" % b.vol[29])
	check(SoundBus.new(12, 0).vol[29] == 0.0 and SoundBus.new(12, 0).vol[30] == f(SoundBus.WORDS[30]), "the operator's levels 12 / 0")


func _sliders() -> void:
	var b := SoundBus.new()
	var s08 := RoundFlow.SLIDER_08
	b.set_slider(s08, 4, 20)
	check(is_equal_approx(b.step[4], -0.01) and b.target[4] == f(s08), "0.8 in 20 frames: a step of -0.01")
	for i in 19:
		b.frame()
	check(b.current[4] > 0.8 and b.current[4] < 0.82, "19 frames on: one step left (%f)" % b.current[4])
	b.frame()
	check(b.current[4] != f(s08) and b.current[4] - s08 < 1e-6, "20 steps of add.s end a hair above the target (%.9f)" % b.current[4])
	b.frame()
	check(b.current[4] == f(s08) and b.vol[11] == SoundBus.mul(SoundBus.mul(f(SoundBus.WORDS[11]), s08), s08),
			"then the target; the bus 11 = word x s4 x s4 (%f, %f)" % [b.current[4], b.vol[11]])
	b.set_slider(0.0, 4, 0)
	check(b.current[4] == f(s08) and is_equal_approx(b.step[4], -SoundBus.FMAX), "frames 0: the EE's -max, nothing moves yet (%s, %s)" % [b.current[4], b.step[4]])
	b.frame()
	check(b.current[4] == 0.0 and b.vol[11] == 0.0, "the next frame sets the target")
	b.set_slider(0.5, 2, 1)
	b.frame()
	check(b.vol[12] == SoundBus.mul(f(SoundBus.WORDS[12]), 0.5) and b.vol[6] == SoundBus.mul(SoundBus.mul(f(SoundBus.WORDS[6]), 0.5), 0.5),
			"bus 12 has no slider of its own: word x s2")
	b.set_slider(1.0, 4, 1, true)
	b.set123(0.0, 0.0, 0.0, true)
	b.frame()
	check(b.current[4] == 0.0 and b.current[1] == 1.0, "nothing under the result lock")
	b.set123(0.0, 0.5, 0.25)
	b.frame()
	check(b.current[1] == 0.0 and b.current[2] == 0.5 and b.current[3] == 0.25, "set123: the sliders 1 .. 3 in a frame")
	check(b.vol[13] == 0.0 and b.vol[9] == SoundBus.mul(SoundBus.mul(f(SoundBus.WORDS[9]), 0.25), 0.25), "slider 1: the buses 13 / 14, 3: 9 / 10")
	b.reset()
	check(b.current == PackedFloat32Array([1, 1, 1, 1, 1]) and b.step == PackedFloat32Array([0, 0, 0, 0, 0]), "reset: all 1.0")


func _fight_levels() -> void:
	var b := SoundBus.new()
	var cases := [[1.0, false, 1.0, 1.0, 0.9], [5.5, false, 0.75, 0.75, 0.9875], [10.0, false, 0.5, 0.5, 1.0],
		[2.0, true, 1.5, 1.0, 0.9], [7.0, false, f(f(f(f(7.0 - 5.0) / 7.0) * 0.5) + 0.5), 0, 1.0]]
	for c in cases:
		b.reset()
		b.fight_levels(float(c[0]), bool(c[1]))
		b.frame()
		var s2: float = c[3] if float(c[3]) != 0.0 else float(c[2])
		check(is_equal_approx(b.current[1], float(c[2])) and is_equal_approx(b.current[2], s2)
				and is_equal_approx(b.current[3], float(c[4])) and b.current[4] == 1.0,
				"fight_levels(%s): %s" % [c, b.current])
	b.reset()
	b.fight_levels(1.0, false, true)
	b.frame()
	check(b.current[3] == 1.0, "fight_levels: nothing under the result lock")


func _ramp() -> void:
	var b := SoundBus.new()
	b.loops_start()
	check(b.vol[11] == 0.0 and b.words[11] == f(SoundBus.WORDS[11]), "the loops' ramp: the bus at 0 now, the word kept until its first step")
	b.tasks()
	b.frame()
	check(is_equal_approx(b.words[11], 0.0075) and b.vol[11] == b.words[11], "a step of 0.9 / 120 a frame (the game's 0.0075 at the first sample: %.9f)" % b.words[11])
	for i in 120:
		b.tasks()
	check(b.ramps.is_empty() and b.words[11] == f(SoundBus.WORDS[11]), "120 steps, then the goal and the task's end")
	b.ramp(1.0, 0.0, 6, 0)
	b.tasks()
	check(b.vol[6] == 0.0 and b.ramps.is_empty(), "frames 0: the goal at the first step")


func _voice() -> void:
	var b := SoundBus.new()
	var idx := []
	idx.resize(64)
	idx.fill(0)
	idx[SoundBus.VOICE_LEVEL] = 50
	b.set_voice(0, idx)
	b.set_voice(1, idx, true)
	check(b.words[13] == f(0.65), "50 / 100 x 1.3: the game's 0.65 (%.9f)" % b.words[13])
	check(is_equal_approx(b.words[14], 0.715), "the second voice set x 1.1 more (%f)" % b.words[14])
	b.set_voice(0, [])
	check(is_equal_approx(b.words[13], 0.65), "no voice table: 0.5")


func _gain() -> void:
	var b := SoundBus.new()
	check(is_equal_approx(b.gain(6), 0.6 * b.vol[30]), "bus 6 -> 30 -> 0 (%f)" % b.gain(6))
	check(is_equal_approx(b.gain(5), b.vol[31]) and is_equal_approx(b.gain(13), b.vol[13] * b.vol[29]), "bus 5 -> 31, 13 -> 29")
	check(b.gain(-1) == 1.0 and b.gain(99) == 1.0, "no bus: 1.0")


## The ADX streams' levels (FUN_00276d60 / FUN_00276b00 [B03]) in 0.1 dB.  Regression: the port played the narrator's and the
## fighters' streamed lines at 0 dB, some 9 dB above the game, so the round call's BATTLE n / FIGHT!! (the system bank on the
## bus 15) sounded quieter than the narrator's line before it.
func _streams() -> void:
	var b := SoundBus.new()
	check(b.narrator_vol() == -91, "the narrator's line at the voice level 7: 0.348 -> -9.1 dB (%d)" % b.narrator_vol())
	check(absf(b.narrator_vol() / 10.0 - linear_to_db(b.gain(SoundBus.SYSTEM) * SoundBus.STREAM_SCALE)) < 0.1,
			"... the system sounds' bus 15 -> 29 x 0.9: BATTLE / FIGHT a hair above it (%.2f dB vs %.2f dB)"
			% [b.narrator_vol() / 10.0, linear_to_db(b.gain(SoundBus.SYSTEM))])
	var idx := []
	idx.resize(64)
	idx.fill(0)
	idx[SoundBus.VOICE_LEVEL] = 50
	b.set_voice(0, idx)
	b.set_voice(1, idx, true)
	check(b.line_vol(0) == -107 and b.line_vol(1) == -99 and b.line_vol(2) == b.line_vol(0),
			"a fighter's line: 0.65 -> -10.7 dB, the second voice set 0.715 -> -9.9 dB (%d, %d)" % [b.line_vol(0), b.line_vol(1)])
	b = SoundBus.new(7, 12)
	b.set_voice(0, idx)
	check(b.narrator_vol() == -44 and b.line_vol(0) == -60, "the voice level 12: -4.4 / -6.0 dB (%d, %d)" % [b.narrator_vol(), b.line_vol(0)])
	b = SoundBus.new(7, 0)
	check(b.narrator_vol() == SoundBus.ADX_MIN and b.line_vol(0) == SoundBus.ADX_MIN, "the voice level 0: silent")
	check(SoundBus.adx_vol(2.0) == 0 and SoundBus.adx_vol(1e-6) == SoundBus.ADX_MIN and SoundBus.adx_vol(0.5) == -60,
			"adx_vol: 0 above 1, -999 below 1e-5, 200 log10 cut toward zero (%d)" % SoundBus.adx_vol(0.5))
	check(SoundBus.music_vol() == -18 and SoundBus.new(0, 0).narrator_vol() == SoundBus.ADX_MIN,   # FUN_00276e48 [B03]
			"Legend's music line: 0.81 -> -1.8 dB whatever the levels (%d)" % SoundBus.music_vol())


## The phases' levels on a bout (RoundFlow): phase 6 the loops at 1.0 and the sliders 1 .. 3 at 0 in a frame, phase 7 0.8 / 0.8.
func _phases() -> void:
	var bout := Bout.new()
	var r := bout.round
	r.use_bgm(Bgm.new())
	var b := r.bgm.buses
	r._sliders(RoundFlow.SLIDER_STAGE_INTRO)
	b.frame()
	check(b.current == PackedFloat32Array([1, 0, 0, 0, 1]), "phase 6: s1 .. s3 0, s4 1.0 (%s)" % b.current)
	r._sliders(RoundFlow.SLIDER_ENTRANCES)
	b.frame()
	check(b.current[1] == 1.0 and b.current[2] == f(RoundFlow.SLIDER_08) and b.current[3] == f(RoundFlow.SLIDER_08)
			and is_equal_approx(b.current[4], 0.99),
			"phase 7: (1, 0.8, 0.8) at once, s4 toward 0.8 by 0.01 (%s)" % b.current)
	bout.dispose()


func _capture() -> void:
	var path := OS.get_environment("SC3_SOUND_CAPTURE")
	if path == "":
		print("skip: SC3_SOUND_CAPTURE not set")
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array or data.is_empty():
		check(false, "no samples in %s" % path)
		return
	var checked := 0
	var bad := 0
	var stepped := 0
	var bad_steps := 0
	var prev: Dictionary = {}
	var early := 0
	for i in data.size():
		var smp: Dictionary = data[i]
		if not smp.get("ok", false) or not smp.has("sl") or _powering_on(smp):
			prev = {}
			continue
		var b := _bus_of(smp)
		for k in range(1, SoundBus.SLIDERS):
			for bus in SoundBus.SLIDER_BUSES[k]:
				var want := f(float(smp.bus[bus]))
				var got: float = b.vol[bus]
				checked += 1
				if got != want:
					bad += 1
					if bad <= 5:
						print("  frame %d bus %d: %f, the game %f" % [smp.frame, bus, got, want])
		if not prev.is_empty() and int(smp.frame) == int(prev.frame) + 1:
			var p := _bus_of(prev)
			p.frame()
			for k in SoundBus.SLIDERS:
				if f(float(smp.sl[3 * k + 1])) != p.step[k] or f(float(smp.sl[3 * k + 2])) != p.target[k]:
					continue                                       # a new set_slider in between
				stepped += 1
				if p.current[k] != f(float(smp.sl[3 * k])):
					if _read_early(data, i, k):
						early += 1
						continue
					bad_steps += 1
					if bad_steps <= 5:
						print("  frame %d slider %d: %f, the game %f" % [smp.frame, k, p.current[k], smp.sl[3 * k]])
		prev = smp
	var ramp: Array[float] = []                                   # the bus 11's word below its own: the load's end's ramp,
	for smp in data:                                              # one value a sound frame (a frame that took two vsyncs
		if not smp.get("ok", false) or not smp.has("words"):     # repeats one)
			continue
		var w := f(float(smp.words[SoundBus.LOOPS - 6]))
		if w < f(SoundBus.WORDS[SoundBus.LOOPS]) and (ramp.is_empty() or ramp[-1] != w):
			ramp.append(w)
	var rb := SoundBus.new()
	rb.loops_start()
	var ramp_bad := 0
	for w in ramp:
		rb.tasks()
		if rb.words[SoundBus.LOOPS] != w:
			ramp_bad += 1
	rb.tasks()
	check(ramp.size() == SoundBus.LOOP_FRAMES and ramp_bad == 0 and rb.words[SoundBus.LOOPS] == f(SoundBus.WORDS[SoundBus.LOOPS]),
			"the loops' ramp: %d steps of 0x78 equal, then the word (%d off)" % [ramp.size(), ramp_bad])
	_select_exit(data)
	print("  %d bus volumes, %d slider steps, %d read before their frame's step" % [checked, stepped, early])
	check(checked > 10000 and bad == 0, "the slider buses = word x slider x slider (%d of %d off)" % [bad, checked])
	check(stepped > 10000 and bad_steps == 0, "the sliders' steps (%d of %d off)" % [bad_steps, stepped])


## The select's exit: its state 1 sets the slider 4 (0 -> 0 in 20 frames: only the step word changes) two frames after the last
## choice, so GameFlow.SELECT_EXIT_FRAMES - 2 before scene 8, as `GameFlow._select_out` does (test_game_flow.gd).
func _select_exit(data: Array) -> void:
	var at := -1
	var step := 3 * (SoundBus.SLIDERS - 1) + 1
	for i in range(1, data.size()):
		var smp: Dictionary = data[i]
		var last: Dictionary = data[i - 1]
		if not smp.has("sl") or not last.has("sl"):
			continue
		if int(smp.scene) == GameFlow.LOAD and float(last.sl[step]) != 0.0 and float(smp.sl[step]) == 0.0:
			at = int(smp.frame)
		elif int(smp.scene) == GameFlow.BATTLE and int(last.scene) == GameFlow.LOAD:
			check(at >= 0 and int(smp.frame) - at == GameFlow.SELECT_EXIT_FRAMES - 2,
					"the select's exit sets the slider 4 %d frames before scene 8" % (int(smp.frame) - at))
			return
	check(false, "no select's exit in the capture")


## The first frames of the sound engine after the power-on: every slider bus still at the reset's 1.0, the sliders not set up (0).
static func _powering_on(smp: Dictionary) -> bool:
	return smp.sl.all(func(x: float) -> bool: return x == 0.0) \
			and smp.bus.slice(6, 15).all(func(x: float) -> bool: return x == 1.0)


## Slider `k` of sample `i` read before the frame's step: it stands where the sample before has it, and the next sample, if there
## is one, holds both steps.
static func _read_early(data: Array, i: int, k: int) -> bool:
	if data[i].sl[3 * k] != data[i - 1].sl[3 * k]:
		return false
	if i + 1 == data.size():
		return true
	var after: Dictionary = data[i + 1]
	if not after.get("ok", false) or not after.has("sl") or int(after.frame) != int(data[i].frame) + 1:
		return false
	var b := SoundBus.new()
	b.current[k] = f(float(data[i].sl[3 * k]))
	b.step[k] = f(float(data[i].sl[3 * k + 1]))
	b.target[k] = f(float(data[i].sl[3 * k + 2]))
	b.frame()
	b.frame()
	return b.current[k] == f(float(after.sl[3 * k]))


## A SoundBus at sample `smp`: its sliders (current, step, target), the words of the buses 6 .. 14, the volumes written again.
func _bus_of(smp: Dictionary) -> SoundBus:
	var b := SoundBus.new()
	for k in SoundBus.SLIDERS:
		b.current[k] = f(float(smp.sl[3 * k]))
		b.step[k] = f(float(smp.sl[3 * k + 1]))
		b.target[k] = f(float(smp.sl[3 * k + 2]))
	for i in (smp.words as Array).size():
		b.words[6 + i] = f(float(smp.words[i]))
	for k in range(1, SoundBus.SLIDERS):
		for bus in SoundBus.SLIDER_BUSES[k]:
			b._write(bus, SoundBus.mul(b.words[bus], b.current[k]))
	return b
