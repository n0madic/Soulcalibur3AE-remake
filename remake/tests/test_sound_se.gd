extends SceneTree
## Tests of remake/engine/sound_se.gd (FUN_0027b4b0's table path, FUN_0027e5d8, FUN_0027c3f0; docs/05-rendering-audio-ui.md 5.3).
##
##   godot --headless --path remake --script res://tests/test_sound_se.gd
##
## Always: a synthetic table and banks in user://: the table's bank 0 / 1 / 3 rows resolve to the global, the side's weapon
## and the stage bank, the stage's surface sounds move by 19 x the surface class, the dummy entry and the remapped ids give
## nothing, a loop entry loops (sealed, AudioFile.seal_loop: regression, the mixer read one frame past a looped sample's
## data); the system sounds (FUN_0027ca38) on its bank 3.  With res://assets/sounds (tools/se_export.py): 270
## SE ids, SE_SWING_KICK_L in the global bank, the system sounds 0x1c / 0x35.

var failures := 0


func _init() -> void:
	_synthetic()
	_voices()
	_char()
	_system()
	_sub0()
	_lips()
	_battle_line()
	_streamed()
	_mix()
	_triple()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## 0x7a against a requester of hit-strength class 2: the opponent's hit sound twice at 0.8 panned -64 / +64, then line 0x1f
## (0x20 for an opponent of class 5); class 1: the sound alone.
func _triple() -> void:
	var dir := "user://se_triple/"
	DirAccess.make_dir_recursive_absolute(dir)
	var table := []
	for k in 0x100:
		table.append([0, 1, k % 0x2c, "SE_%d" % k])
	var f := FileAccess.open(dir + "se_table.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(table))
	f.close()
	var g := []
	for k in 0x2d:
		g.append({"off": k, "n": 4, "rate": 12000, "loop": -1})
	_write(dir, "se_global", [[], g], 64)
	var se := SoundSE.new(dir)
	var n: int = SoundSE.HIT_BY_CLASS[0][0]
	var one := se.request(0x7a, 0, 0, {hit_class = 1, opp = {cls = 0, sub = 0, side = 1}})
	check(one.size() == 1 and one[0].name == "SE_%d" % n and not one[0].has("pan"), "class 1: one sound")
	var three := se.request(0x7a, 0, 0, {hit_class = 2, opp = {cls = 0, sub = 0, side = 1}})
	check(three.size() == 3 and three[0].pan == -64 and three[1].pan == 64 and is_equal_approx(three[0].volume, 0.8)
			and three[0].name == "SE_%d" % n and three[2].name == "SE_31" and not three[2].has("pan"), "class 2: three layers (%s)" % [three.map(func(r): return r.name)])
	var twice := se.request(SoundSE.TWICE, 0)                 # FUN_00274c20
	check(twice.size() == 2 and twice.map(func(r: Dictionary) -> int: return r.pan) == [-64, 64]
			and twice[1].delay == 3 and VoiceMix.request_cents(twice[0].pitch) == 0 and VoiceMix.request_cents(twice[1].pitch) == -100
			and not twice[0].has("group"), "SE 0x23 on the left, then 3 frames later and 100 cents down on the right (%s)" % [twice])
	var five := se.request(0x7a, 0, 0, {hit_class = 2, opp = {cls = 5, sub = 0, side = 1}})
	check(five.size() == 3 and five[2].name == "SE_32", "an opponent of class 5: line 0x20 in the middle")


## FUN_0027c460's mix: a point ahead of the camera: pan 0, pitch 1.1; behind it: pitch 0.9 and the pan 128 wrapped to -128;
## to the sides: +-64 and pitch 1; volume 3 / sqrt(distance to the target).
func _mix() -> void:
	var eye := Vector3(0, 1, 5)
	var tgt := Vector3(0, 1, 0)
	var a := SoundSE.stage_mix(Vector3(0, 1, -100), eye, tgt)
	check(a.pan == 0 and absf(a.pitch - 1.1) < 1e-6 and absf(a.volume - 0.3) < 1e-6, "ahead: %s" % [a])
	var b := SoundSE.stage_mix(Vector3(0, 1, 9), eye, tgt)
	check(b.pan == -128 and absf(b.pitch - 0.9) < 1e-6 and absf(b.volume - 1.0) < 1e-6, "behind: %s" % [b])
	var c := SoundSE.stage_mix(Vector3(-10, 1, 5), eye, tgt)
	var d := SoundSE.stage_mix(Vector3(10, 1, 5), eye, tgt)
	check(absi(c.pan) == 64 and d.pan == -c.pan and absf(c.pitch - 1.0) < 1e-6, "to the sides: %s %s" % [c, d])


static func _write(dir: String, name: String, banks: Array, samples: int) -> void:
	var pcm := PackedByteArray()
	pcm.resize(2 * samples)
	for i in samples:
		pcm.encode_s16(2 * i, i)
	var f := FileAccess.open(dir + name + ".pcm", FileAccess.WRITE)
	f.store_buffer(pcm)
	f.close()
	f = FileAccess.open(dir + name + ".json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"source": "test", "banks": banks}))
	f.close()


func _synthetic() -> void:
	var dir := "user://se_test/"
	DirAccess.make_dir_recursive_absolute(dir)
	var table := [[0, 1, 0, "SE_A"], [1, 0, 1, "SE_W"], [3, 0, 2, "SE_STEP"], [0, 1, 0x2c, "SE_DUMMY"], [3, 0, 200, "SE_FIXED"]]
	var f := FileAccess.open(dir + "se_table.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(table))
	f.close()
	var g := []
	for k in 0x2d:
		g.append({"off": k, "n": 4, "rate": 12000, "loop": -1, "vol": 80})
	_write(dir, "se_global", [[], g], 64)
	_write(dir, "se_weap", [[{"off": 0, "n": 8, "rate": 24000, "loop": -1}, {"off": 8, "n": 8, "rate": 24000, "loop": 2}]], 16)
	var st := []
	for k in 210:
		st.append({"off": k % 30, "n": 2, "rate": 48000, "loop": -1})
	_write(dir, "se_stage", [st], 32)
	var se := SoundSE.new(dir)
	check(se.ready(), "the table loads")
	se.weapon = ["se_weap", ""]
	se.stage = "se_stage"
	var a: Dictionary = se.request(0, 0)[0]
	check(not a.is_empty() and a.name == "SE_A" and (a.stream as AudioStreamWAV).mix_rate == 12000 and (a.stream as AudioStreamWAV).data.size() == 8,
		"bank 0 sub 1: the global bank's entry")
	var w: Dictionary = se.request(1, 0)[0]
	check(not w.is_empty() and (w.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD and (w.stream as AudioStreamWAV).loop_begin == 2,
		"bank 1: side 0's weapon bank, a looping entry")
	var ws := w.stream as AudioStreamWAV
	check(ws.loop_end == 8 and ws.data.size() == 18 and ws.data.decode_s16(16) == ws.data.decode_s16(4),
		"its loop ends on the sample's end: the frame at loop_end (the mixer reads it) appended, the frame at loop_begin")
	check(se.request(1, 1).is_empty(), "side 1 has no weapon bank")
	check(se.request(0x3000 | 3, 0)[0].index == 3, "class 0x3000: a stage-bank entry")
	check(se.request(0x63, 0, 2)[0].index == 2 * 19 + 6 and se.request(0x63, 0, 2, {value10 = 1})[0].index == 2 * 19 + 1,
		"0x63: the stage's fall sound by surface (19 s + 6; 19 s + 1 with value 10 = 1)")
	var s: Dictionary = se.request(2, 0, 3)[0]
	check(not s.is_empty() and s.index == 2 + 3 * 0x13, "the stage's surface sound moves by 19 x the class")
	check(se.request(4, 0, 3)[0].index == 200, "stage indices from 0xbe on do not move")
	check(se.request(3, 0).is_empty(), "bank 0 sub 1 index 0x2c is silent")
	check(se.request(0x1000, 1) == [{stop = 1}] and se.request(0x2000, 0) == [{stop = -1}] and se.request(0x4005, 0).is_empty()
			and se.unported.is_empty(), "the classes: 0x1000 stops the side, 0x2000 everything, 0x4000 nothing")
	check(not se.stage_request(0xc6).is_empty(), "FUN_0027c3f0: a stage-bank entry")
	check(se.surface_request(SoundSE.SOUND_WALL, 3).index == 3 * 0x13 + 0x12 and se.surface_request(SoundSE.SOUND_BREAK, 0).index == 0x10
			and se.surface_request(0x13, 3).is_empty() and se.surface_request(0xf, 3).is_empty()
			and se.surface_request(SoundSE.SOUND_WALL, 31).is_empty(), "FUN_0027c338: 0x10 .. 0x12 of a surface class, others nothing")


## FUN_0027e138 and the voice sequences (FUN_00278588 / FUN_00277fa8).
func _voices() -> void:
	var dir := "user://se_test/"
	_write(dir, "se_voice", [[{"off": 0, "n": 4, "rate": 22050, "loop": -1}, {"off": 4, "n": 4, "rate": 22050, "loop": -1},
			{"off": 8, "n": 4, "rate": 22050, "loop": -1}], [{"off": 12, "n": 4, "rate": 22050, "loop": -1}]], 16)
	var se := SoundSE.new(dir)
	se.voice[0] = "se_voice"
	var idx := []
	idx.resize(64)
	idx.fill(-1)
	idx[2] = 1
	idx[8] = 0x1000
	idx[13] = 0
	se.voice_index[0] = idx
	check(se.voice_request(2, 1, 0).index == 2 and se.voice_request(2, 1, 0).sub == 0, "line 2 variant 1: bank 0 entry 1 + 1")
	check(se.voice_request(8, 0, 0).sub == 1, "a 0x1000 entry: the second voice bank")
	check(se.voice_request(5, 2, 0).index == 0, "a -1 line plays line 13's entry, variant 0")
	check(se.voice_request(2, 5, 0).is_empty(), "past the bank's entries: nothing")
	check(se.voice_request(0x100d, 0, 0).is_empty(), "ids from 0x100d on are not table lines")
	var vs := VoiceSeq.new([[0, 3], [3, 0]], [[[0, 2, 0]], [[0, 2, 1], [5, 0x4000, 6]], [[2, 2, 2]]])
	vs.request(0, -1)
	check(vs.tick() == [[2, 0]], "variant -1: the cursor's sequence, due after the frame with delay 0")
	vs.request(0, -1)
	var due := vs.tick()
	for k in 5:
		due += vs.tick()
	check(due == [[2, 1], [0x4000, 6]], "the next sequence: its two steps, 5 frames apart (%s)" % [due])
	vs.request(0, -1)
	vs.request(0, -1)
	check(vs.groups[0][1] == 1, "the cursor wraps at the count")
	var running := vs.slots.filter(func(sl): return sl.count != -1).size()
	vs.request(1, -1)
	check(vs.slots.filter(func(sl): return sl.count != -1).size() == running and running == 2, "an empty group plays nothing")
	check(vs.tick() == [[2, 0]] and vs.tick().is_empty() and vs.tick() == [[2, 2]], "delay 0 next frame, delay 2 two frames on")
	# Regression: the K.O. replay's end (FUN_0027cd98) left the running sequences to key their lines into phase 5.
	vs.request(0, 1)
	vs.stop()
	var late := []
	for k in 8:
		late += vs.tick()
	check(late.is_empty() and vs.slots.all(func(sl): return sl.count == -1), "stop: no slot runs, no line comes due (%s)" % [late])
	vs.request(0, 1)
	vs.stop()
	check(vs.slots.all(func(sl): return sl.count == -1 and sl.id == 0 and sl.variant == 0), "stop: every slot {-1, 0, 0} (FUN_00278ae0)")


## FUN_0027d1b0: entry n of the fighter's own bank (CHAR chunk 2: bank 0 of its file, the engine's bank 0 sub-bank 6 + the
## fighter's slot), the K.O. replay's second narrator sound (entry 1); nothing past the entries or without the side's bank.
func _char() -> void:
	var dir := "user://se_test/"
	_write(dir, "se_char", [[{"off": 0, "n": 4, "rate": 22050, "loop": -1}, {"off": 4, "n": 6, "rate": 22050, "loop": -1},
			{"off": 10, "n": 2, "rate": 22050, "loop": -1}]], 12)
	var se := SoundSE.new(dir)
	se.char_bank[1] = "se_char"
	var r := se.char_request(1, 1)
	check(not r.is_empty() and r.bank == 0 and r.sub == 7 and r.index == 1 and (r.stream as AudioStreamWAV).data.size() == 12,
			"side 1: entry 1 of its own bank (engine sub-bank 7, 6 samples)")
	check(se.char_request(3, 1).sub == 7, "the slot's low bit picks the side")
	check(se.char_request(0, 1).is_empty(), "side 0 has no bank of its own")
	check(se.char_request(1, 3).is_empty() and se.char_request(1, -1).is_empty(), "past the bank's three entries: nothing")


## FUN_0027ca38 (regression: the system sounds had no bank, the engine's sub-bank 4 = a2/0001's bank 3 by FUN_00279258): id ->
## `se_global`'s bank 3 entry id; 0x18 the silent sub-bank 1 entry 0x2c 4 frames later; nothing from 0x36; the entries
## themselves (FUN_00275860), the global bank's entries (FUN_0027d318) and FUN_0027cb20's numbers.
func _system() -> void:
	var dir := "user://se_test_sys/"
	DirAccess.make_dir_recursive_absolute(dir)
	var b1 := []
	for k in 0x2d:
		b1.append({"off": 0, "n": 2, "rate": 7992, "loop": -1})
	var b3 := []
	for k in SoundSE.SYSTEM_IDS:
		b3.append({"off": k, "n": 3, "rate": 19992, "loop": -1})
	_write(dir, "se_global", [[], b1, [], b3], 64)
	var se := SoundSE.new(dir)
	var r := se.system_request(0x1c)
	check(not r.is_empty() and r.bank == 0 and r.sub == 4 and r.index == 0x1c and r.delay == 0 and r.copy == VoiceMix.COPY_BANK
			and (r.stream as AudioStreamWAV).mix_rate == 19992 and (r.stream as AudioStreamWAV).data.decode_s16(0) == 0x1c,
			"0x1c: bank 3's entry 0x1c (engine sub-bank 4)")
	check(se.system_request(0x35, 2).index == 0x35 and se.system_request(0x35, 2).delay == 2, "0x35: the last id, its delay kept")
	var d := se.system_request(0x18, 1)
	check(not d.is_empty() and d.sub == 1 and d.index == 0x2c and d.delay == 5 and not d.has("copy") and (d.stream as AudioStreamWAV).mix_rate == 7992,
			"0x18: sub-bank 1's dummy 0x2c, 4 frames later")
	check(se.system_request(0x36).is_empty() and se.system_request(-1).is_empty(), "nothing from 0x36")
	check(SoundSE.new("user://se_test_none/").system_request(0x1c).is_empty(), "nothing without the bank")
	var e := se.entry_request(0x2d, 7)
	check(not e.is_empty() and e.sub == 4 and e.index == 0x2d and e.delay == 7 and e.copy == VoiceMix.COPY_BANK and se.entry_request(SoundSE.SYSTEM_IDS).is_empty(),
			"FUN_00275860(0, 4, entry, delay): the system bank's entry itself, nothing past it")
	var g := se.global_request(1, 0x2c)                 # FUN_0027d318 (Legend's name entry): sub-banks 0 .. 2 of a2/0001
	check(not g.is_empty() and g.bank == 0 and g.sub == 1 and g.index == 0x2c and (g.stream as AudioStreamWAV).mix_rate == 7992
			and se.global_request(1, 0x2d).is_empty() and se.global_request(0, 0).is_empty() and se.global_request(1, -1).is_empty()
			and se.global_request(-1, 0).is_empty() and se.global_request(SoundSE.SYSTEM_BANK, 0x1c).is_empty(),
			"FUN_0027d318(sub, entry): the global bank's entry, nothing past a sub-bank's entries or from the system bank")
	# FUN_0027cb20: the narrator's numbers on the system bank (tens + ones with DAT_00464da8's gap)
	var cases := [[1, [Vector2i(2, 9)]], [10, [Vector2i(11, 9)]], [11, [Vector2i(0x1d, 9)]], [20, [Vector2i(0x26, 9)]],
			[21, [Vector2i(0x26, 9), Vector2i(2, 9 + 0x17)]], [35, [Vector2i(0x27, 9), Vector2i(6, 9 + 0x16)]],
			[30, [Vector2i(0x27, 9)]], [40, [Vector2i(0x28, 9)]], [99, [Vector2i(0x2d, 9), Vector2i(10, 9 + 0x1a)]],
			[90, [Vector2i(0x2d, 9)]], [100, []], [-1, []]]
	for c in cases:
		check(SoundSE.number_keys(c[0], 9) == c[1], "number %d -> %s (%s)" % [c[0], c[1], SoundSE.number_keys(c[0], 9)])


## FUN_0027c8c8(0, n) [B03 0x27c310] (regression: the port played voice.afs 24800 + n, a narrator's line, for it): the global
## bank's sub-bank 0 entry n below 0x39 on the entry's own bus, entry 0x1e on bus 0; nothing from 0x39 or without the entry.
func _sub0() -> void:
	var dir := "user://se_test_sub0/"
	DirAccess.make_dir_recursive_absolute(dir)
	var b0 := []
	for k in SoundSE.SUB0_ENTRIES + 1:                  # one past the function's entries: the bank's own count does not widen it
		b0.append({"off": k, "n": 2, "rate": 22050, "loop": -1, "bus": 12 if k == 0x24 else 5})
	_write(dir, "se_global", [b0], 64)
	var se := SoundSE.new(dir)
	var r := se.sub0_request(0x1a)                      # the challenger's
	check(not r.is_empty() and r.bank == 0 and r.sub == 0 and r.index == 0x1a and r.bus == 5 and not r.has("delay") and not r.has("group")
			and (r.stream as AudioStreamWAV).mix_rate == 22050 and (r.stream as AudioStreamWAV).data.decode_s16(0) == 0x1a,
			"0x1a: sub-bank 0's entry 0x1a on its own bus 5 (%s)" % [r])
	check(se.sub0_request(0x24).bus == 12, "0x24: its own bus 12")
	var u := se.sub0_request(SoundSE.SUB0_UNGATED)
	check(u.bus == 5 and u.group == SoundSE.SUB0_GROUP, "0x1e: the voice group 0 in place of the entry's, its own bus (%s)" % [u])
	check(se.sub0_request(0).index == 0 and se.sub0_request(0x38).index == 0x38, "0 .. 0x38 key on")
	check(se.sub0_request(SoundSE.SUB0_ENTRIES).is_empty() and se.sub0_request(-1).is_empty(), "nothing from 0x39 (nor below 0)")
	check(SoundSE.new("user://se_test_none/").sub0_request(0x1a).is_empty(), "nothing without the bank")


## LipSync (FUN_00283f50 / FUN_00283ff0): a line starts at frame first + 4, steps by the rate, ends at its frames.
func _lips() -> void:
	var sh := PackedByteArray()
	var lv := PackedByteArray()
	for k in 20:
		sh.append(k % 7)
		lv.append_array(PackedByteArray([0, 0]))
		lv.encode_u16(2 * k, 1000 * k)
	var ls := LipSync.new({"lines": [[[0, 6]], [[10, 8]]], "shapes": Marshalls.raw_to_base64(sh), "levels": Marshalls.raw_to_base64(lv)})
	check(ls.sample() == [0, 0.0], "silent before a line")
	ls.start(1, 0, 1.0)
	var a := ls.sample()
	check(a[0] == (14 % 7) % 5 and is_equal_approx(a[1], 14000.0 / 65535.0), "frame first + 4 = 14 (%s)" % [a])
	var n := 1
	while ls.state == 2 and n < 20:
		ls.sample()
		n += 1
	check(n == 4 and ls.state == 1 and ls.sample() == [0, 0.0], "ends when the time (4 + n) reaches 8 frames (%d)" % n)
	ls.start(2, 0, 1.0)
	check(ls.state == 1, "a group past the file's: not started")
	# Regression: the K.O. replay's end (FUN_0027cd98) left the mouth moving after the voice was stopped.
	ls.start(1, 0, 1.0)
	ls.sample()
	ls.stop()
	check(ls.state == 1 and ls.sample() == [0, 0.0], "stop: the line ends, the mouth closes")
	ls.time = 3.0                                       # FUN_00283fd0: any loaded state (here 1) to state 1 at time 0
	ls.stop()
	check(ls.state == 1 and ls.time == 0.0, "stop on state 1: time 0")
	var idle := LipSync.new({})
	idle.time = 2.0
	idle.stop()
	check(idle.state == 0 and idle.time == 2.0, "stop on state 0 (nothing loaded): untouched")


## FUN_0027bc90's battle picks (SoundSE.battle_line, B03 0x27b6d8): in a running battle's phases 2 / 3 a fighter with the
## result 1 or 2 says 0x100c variant 0, with 3 the same but nothing below the root y -2, with 4 the line asked; outside them, or in
## the load's profile, the line asked; the lines 2, 3, 5 (not 4) become line 6 with the mouth's shape while the side's lip sync
## speaks above the level 0.01, the first channel before the second, and the sample moves that channel's time on.
func _battle_line() -> void:
	var m := EeMem.new()
	var f := MotionVM.P1
	m.alloc(f, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x41b000 - 0x419c80)
	var vm := MotionVM.new(m)
	m.w16(MotionVM.g(MotionVM.G_MODE), SoundSE.PROFILE_RUN)
	m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	check(SoundSE.battle_line(vm, f, 0x1008, 3, []) == Vector2i(0x1008, 3), "no result: the line asked")
	for r in [1, 2]:
		m.w32(f + SoundSE.F_RESULT, r)
		check(SoundSE.battle_line(vm, f, 0x1008, 3, []) == Vector2i(SoundSE.LINE_DOWN, 0)
				and SoundSE.battle_line(vm, f, 2, 1, []) == Vector2i(SoundSE.LINE_DOWN, 0), "result %d: 0x100c variant 0" % r)
	m.w32(f + SoundSE.F_RESULT, 3)
	m.wf(f + SoundSE.F_ROOT_Y, -1.5)
	check(SoundSE.battle_line(vm, f, 1, 0, []) == Vector2i(SoundSE.LINE_DOWN, 0), "a ring out above y -2: 0x100c")
	m.wf(f + SoundSE.F_ROOT_Y, -2.5)
	check(SoundSE.battle_line(vm, f, 1, 0, []) == SoundSE.LINE_SILENT, "... below it: no line")
	m.w32(MotionVM.g(MotionVM.G_PHASE), 3)
	check(SoundSE.battle_line(vm, f, 1, 0, []) == SoundSE.LINE_SILENT, "phase 3 (the round-end hold) too")
	m.w32(f + SoundSE.F_RESULT, 4)
	check(SoundSE.battle_line(vm, f, 1, 0, []) == Vector2i(1, 0), "result 4 (time up): the line asked")
	m.w32(f + SoundSE.F_RESULT, 1)
	m.w32(MotionVM.g(MotionVM.G_PHASE), 5)
	check(SoundSE.battle_line(vm, f, 1, 0, []) == Vector2i(1, 0), "phase 5: the line asked")
	m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	m.w16(MotionVM.g(MotionVM.G_MODE), 2)
	check(SoundSE.battle_line(vm, f, 1, 0, []) == Vector2i(1, 0), "the load's profile 2: the line asked")
	m.w16(MotionVM.g(MotionVM.G_MODE), SoundSE.PROFILE_RUN)
	m.w32(f + SoundSE.F_RESULT, 0)
	var sh := PackedByteArray()
	var lv := PackedByteArray()
	for k in 20:
		sh.append(k % 7)
		lv.append_array(PackedByteArray([0, 0]))
		lv.encode_u16(2 * k, 1000 * k)
	var desc := {"lines": [[[0, 12]]], "shapes": Marshalls.raw_to_base64(sh), "levels": Marshalls.raw_to_base64(lv)}
	var a := LipSync.new(desc)
	var b := LipSync.new(desc)
	check(SoundSE.battle_line(vm, f, 2, 1, [a, b]) == Vector2i(2, 1), "no mouth speaking: line 2 as asked")
	b.start(0, 0, 1.0)
	var t := b.time
	check(SoundSE.battle_line(vm, f, 3, 0, [a, b]) == Vector2i(SoundSE.LINE_MOUTH, 4 % 7 % 5) and b.time == t + 1.0,
			"the second channel speaking: line 3 -> 6 with its shape, its time on by one (%s)" % [b.time])
	a.start(0, 0, 1.0)
	a.time = 6.0
	check(SoundSE.battle_line(vm, f, 5, 0, [a, b]) == Vector2i(SoundSE.LINE_MOUTH, 6 % 7 % 5) and a.time == 7.0 and b.time == t + 1.0,
			"the first channel before the second (line 5)")
	check(SoundSE.battle_line(vm, f, 4, 0, [a, b]) == Vector2i(4, 0) and SoundSE.battle_line(vm, f, 0x1008, 2, [a, b]) == Vector2i(0x1008, 2)
			and a.time == 7.0, "line 4 and the others: as asked, no sample")
	a.time = 0.0                                          # frame 0: level 0, not above 0.01
	check(SoundSE.battle_line(vm, f, 2, 7, [a, b]) == Vector2i(2, 7) and a.time == 1.0 and b.time == t + 1.0,
			"a closed mouth (level 0): the line asked, the first channel sampled, not the second")
	m.w32(f + SoundSE.F_RESULT, 1)
	a.time = 6.0
	check(SoundSE.battle_line(vm, f, 2, 0, [a, b]) == Vector2i(SoundSE.LINE_DOWN, 0) and a.time == 6.0,
			"the result before the mouth: 0x100c, no sample")


## The streamed lines (FUN_00277068 / FUN_00276200): with SC3_AUDIO_DIR (convert.py --audio), character 1's first entrance
## line is voice.afs 401 with its lip sync from 400.
func _streamed() -> void:
	var se := SoundSE.new("user://se_test/")
	check(se.stream_line(0x2011, 0, 1).is_empty() and se.stream_line(0x200e, 0, 10).is_empty(), "other ids / characters: nothing")
	if OS.get_environment("SC3_AUDIO_DIR") == "":
		print("streamed voice check skipped (SC3_AUDIO_DIR not set)")
		return
	var r := se.stream_line(0x200e, 0, 1)
	check(not r.is_empty() and r.index == 401 and (r.stream as AudioStreamWAV) != null and not (r.lips as Dictionary).is_empty(),
		"0x200e variant 0 of character 1: voice.afs 401 and its lip sync")
	check(se.stream_line(0x200f, 1, 1).get("index", 0) == (200 + 0x33) * 2 + 1, "0x200f: + 0x32 lines (win)")


func _real() -> void:
	var se := SoundSE.new()
	if not se.ready():
		print("sound check skipped (no res://assets/sounds)")
		return
	check(se.table.size() == 270 and se.table[1][3] == "SE_SWING_KICK_L", "270 SE ids")
	var r: Array = se.request(1, 0)
	check(r.size() == 1 and (r[0].stream as AudioStreamWAV).data.size() > 1000, "SE_SWING_KICK_L from the global bank")
	se.weapon[0] = "se_90cd3b8deb"                    # Voldo's weapon bank (fighter_0032.glb extras.sc3_sound.weapon)
	check(_name(se.request(0x6c, 0, 0, {cls = 4, span = 2})) == se.table[5][3], "0x6c: class 4, span 2 -> DAT_00464b60 -> id 5")
	check(_name(se.request(0x6c, 0)) == se.table[0x75][3], "0x6c without an attack record: id 0x75")
	check(_name(se.request(0x71, 0)) == se.table[5][3], "0x71 -> id 5")
	check(se.request(0xe7, 0).size() == 2, "0xe7: the global entry 0x30, then its own line")
	var sys := se.system_request(0x1c)                 # a2/0001 bank 3 entry 0x1c: 11,816 samples at 19,992 Hz; 0x35 the 56-sample dummy
	check(not sys.is_empty() and (sys.stream as AudioStreamWAV).data.size() == 2 * 11816 and (sys.stream as AudioStreamWAV).mix_rate == 19992
			and se.system_request(0x35).stream.data.size() == 2 * 56, "the system bank: 0x1c plays, 0x35 is the 56-sample dummy")
	var s0 := se.sub0_request(0x1a)                    # a2/0001 bank 0: 57 entries on bus 5, 0x24 on bus 12 (FUN_0027c8c8)
	check(not s0.is_empty() and s0.bus == 5 and se.sub0_request(0x24).bus == 12 and se.sub0_request(0x38).index == 0x38
			and se.sub0_request(SoundSE.SUB0_UNGATED).group == SoundSE.SUB0_GROUP, "sub-bank 0: 0x1a on bus 5, 0x24 on 12, 0x38 the last")
	check(int(sys.get("bus", -1)) in [5, 15] and int(r[0].get("bus", -1)) >= 0,
			"the requests carry their PHDp bus (system %d, SE_SWING_KICK_L %d; docs/05 5.1 \"The buses and sliders\")" % [sys.get("bus", -1),
			r[0].get("bus", -1)])
	if ResourceLoader.exists("res://assets/fighter_0008.glb"):   # Mitsurugi's own bank (CHAR chunk 2): entry 1 is 21,588 samples at 19,992 Hz
		var inst := (load("res://assets/fighter_0008.glb") as PackedScene).instantiate()
		var fr: Node = inst if inst.has_meta("extras") else inst.find_child("fighter", true, false)
		var bank := String(fr.get_meta("extras", {}).get("sc3_sound", {}).get("char", "")) if fr else ""
		se.char_bank[0] = bank
		var c := se.char_request(0, 1)
		check(bank != "" and not c.is_empty() and (c.stream as AudioStreamWAV).data.size() == 2 * 21588 and (c.stream as AudioStreamWAV).mix_rate == 19992,
				"fighter_0008.glb names its own bank; entry 1 plays (%s)" % bank)
		check(se.char_request(0, 2).stream.data.size() == 2 * 56 and se.char_request(0, 3).is_empty(), "entry 2 is the 56-sample dummy, no entry 3")
		var sx: Dictionary = fr.get_meta("extras", {}).get("sc3_sound", {}) if fr else {}
		se.voice[0] = String(sx.get("voice", ""))
		se.voice_index[0] = sx.get("voice_index", [])
		var ix: Array = se.voice_index[0]
		var mouth := range(5).all(func(v: int) -> bool: return not se.voice_request(SoundSE.LINE_MOUTH, v, 0).is_empty())
		check(ix.size() > SoundSE.LINE_DOWN & 0xfff and int(ix[SoundSE.LINE_DOWN & 0xfff]) != -1 and int(ix[SoundSE.LINE_MOUTH]) != -1
				and not se.voice_request(SoundSE.LINE_DOWN, 0, 0).is_empty() and mouth,
				"the battle picks' lines are Mitsurugi's own: 0x100c variant 0 and line 6 with the mouth's shapes 0 .. 4")
		inst.free()


static func _name(r: Array) -> String:
	return String(r[r.size() - 1].get("name", "")) if not r.is_empty() else ""
