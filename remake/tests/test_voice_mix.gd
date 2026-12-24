extends SceneTree
## Tests of remake/engine/voice_mix.gd and voice_room.gd (the sound engine's voices, docs/05-rendering-audio-ui.md 5.1 "The voices").
##
##   godot --headless --path remake --script res://tests/test_voice_mix.gd
##
## On synthetic requests: the pan law, the voice groups' limits and priorities, the entries' chance and volume window, the
## delays in frames and in ms, the partners, the stops; a room's players at the voices' channel gains, the voices behind the
## listener and the moving ones, the release, the streamed lines; the SoundSE requests' groups, gear and delays.
## SC3_VOICE_CAPTURE=<absolute paths of tools/sound_capture.py voices json files, comma-separated>: every key-on that slept in the
## game (work/captures/voices_attract1.json, voices_standard1.json), asked for in the same frames, sounds in the game's frame.

const DIR := "user://voice_mix_test/"
const VOL_TABLE := "res://assets/sounds/vol_table.json"
const WORD := 1.01 / VoiceMix.PAN_TOP      # a channel's word cut to an integer

var failures := 0


func _initialize() -> void:
	_pans()
	_surround()
	_words()
	_effect()
	_groups()
	_chance()
	_delays()
	_partners()
	_stops()
	_requests()
	for path in OS.get_environment("SC3_VOICE_CAPTURE").split(",", false):
		_captured(path)
	await process_frame
	_room()
	_streams()
	print("FAILED (%d)" % failures if failures else "OK")
	await process_frame
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: " + what)


static func _tone(frames := 1000, rate := 1000) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(2 * frames)
	for i in frames:
		pcm.encode_s16(2 * i, (i % 200) - 100)
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = rate
	st.data = pcm
	return st


static func _req(own := {}, more := {}) -> Dictionary:
	return {stream = _tone(), own = own}.merged(more, true)


## FUN_003586c8: a pan word's two gains, the left one inverted behind the listener; regression: a sound's pan was a place in
## Godot's 3D world and none was inverted.
func _pans() -> void:
	var c := VoiceMix.channels(1.0, 64)
	check(absf(c.x - sqrt(0.5)) < 0.02 and absf(c.y - sqrt(0.5)) < 0.02, "64: the centre at -3 dB a channel (%s)" % c)
	check(VoiceMix.channels(1.0, 0).is_equal_approx(Vector2(1.0, 0.0)) and VoiceMix.channels(0.5, 127).is_equal_approx(Vector2(0.0, 0.5)), "0 left, 127 right")
	var b := VoiceMix.channels(1.0, -64)
	check(b.x < 0.0 and b.y > 0.0 and absf(b.x + c.x) < 1e-6 and absf(b.y - c.y) < 1e-6, "-64: behind, the left channel inverted (%s)" % b)
	check(VoiceMix.channels(1.5, 0).x == 1.0 and VoiceMix.channels(1.5, 64).x > 1.0 / sqrt(2.0), "each channel held to the top on its own")
	check([0, 127, 128, 191, -127, -128, -191].map(VoiceMix.wrap_pan) == [0, 127, -126, -63, -127, 126, 63], "FUN_00358b80's wrap (%s)"
			% [[0, 127, 128, 191, -127, -128, -191].map(VoiceMix.wrap_pan)])
	check(VoiceMix.crosses(-10, 10) and VoiceMix.crosses(10, -10) and not VoiceMix.crosses(-100, 100) and not VoiceMix.crosses(20, 10),
			"a pan that goes behind past the left side turns the phase, past the right side not")
	var m := VoiceMix.new()
	var v := m.request(_req(), null)
	v.move(1.0, -54)
	var before := v.gains(null)
	v.move(1.0, -74)
	var after := v.gains(null)
	check(before.distance_to(after) < 0.3 and v.flip, "... so the sound goes on without a step (%s, %s)" % [before, after])


## FUN_00358870: where the pan words of the surround entries sound, as the save states' voices do [C state: s0014_300, s0014_900 and
## s0021_300's loops: pan word -> its place]; regression: every voice took its pan word as it is.
func _surround() -> void:
	var got := {}
	var want := {-158: -119, -31: -48, 11: -22, -18: -42, 109: -110, 64: 64, 42: 0, 85: 127, 0: -30}
	for p: int in want:
		got[p] = VoiceMix.surround_pan(p)
	check(got == want, "the surround's places %s, not %s" % [got, want])
	var m := VoiceMix.new()
	for c: Array in [[{}, 1], [{kind = 13}, 1], [{kind = 8}, 1], [{kind = 4}, 0], [{kind = 5}, 0]]:
		var v := m.request(_req((c[0] as Dictionary).merged({pan = 11})), null)
		check(v.heard_pan() == (11 if c[1] else -22), "%s: pan 11 at %d" % [c[0], v.heard_pan()])


## FUN_00355758: the first words at once, a new level at most STEP a frame nearer, through zero where the sign turns;
## regression: a loop that moved jumped to its new level.
func _words() -> void:
	var m := VoiceMix.new()
	var v := m.request(_req({pan = 0}), null)
	check(v.follow(null, m.now(), true) == Vector2(1.0, 0.0), "the first level at once")
	v.move(0.0, 0)
	check(v.follow(null, m.now()) == Vector2(1.0, 0.0), "nothing moves within a frame")
	m.frame()
	check(v.follow(null, m.now()).is_equal_approx(Vector2(1.0 - VoiceMix.STEP / VoiceMix.PAN_TOP, 0.0)), "a frame: one step (%s)" % v.words)
	for k in 3:
		m.frame()
	v.follow(null, m.now())
	check(v.words.x == int(VoiceMix.PAN_TOP) - 4 * VoiceMix.STEP, "three more: three steps (%s)" % v.words)
	for k in 28:
		m.frame()
	check(v.follow(null, m.now()) == Vector2.ZERO, "silent after 32 (%s)" % v.words)


## FUN_00358788: the reverb's output by the volume table; with the game's own the effect volume registers of the save states
## [C state]; regression: the bus 1's level itself was the gain, 17 dB too loud at the default 0.1.
func _effect() -> void:
	var was := VoiceMix.curve
	VoiceMix.curve = PackedByteArray()
	check(VoiceMix.effect_gain(0.5) == 0.0, "silent without the table")
	var t := PackedByteArray()
	for i in 256:
		t.append(i / 2)
	VoiceMix.curve = t
	check(absf(VoiceMix.effect_gain(0.5) - 63 / 255.0 * sqrt(0.5)) < 0.01 and VoiceMix.effect_gain(0.0) == 0.0, "by the table, -3 dB (%f)" % VoiceMix.effect_gain(0.5))
	if FileAccess.file_exists(VOL_TABLE):
		VoiceMix.curve = PackedByteArray(JSON.parse_string(FileAccess.get_file_as_string(VOL_TABLE)) as Array)
		var got := [0.0, 0.1, 0.2, 0.3, 0.4, 0.6, 0.7].map(func(l: float) -> int: return roundi(VoiceMix.effect_gain(EeMem.f(l)) * VoiceMix.FX_TOP))
		check(got == [0, 0x1c6, 0x2d6, 0x442, 0x663, 0xf9d, 0x17c7], "the registers %s" % [got])
	VoiceMix.curve = was


## A group takes its POLYPHONY voices: past them the lowest priority, the oldest of equal ones, gives way, unless it is above the
## new one's; a group the engine's text leaves out is silent.
func _groups() -> void:
	var m := VoiceMix.new()
	var on := []
	for k in 6:
		on.append(m.request(_req({prio = 50}, {group = 1}), null))
	check(m.voices.size() == 5 and on[0].state == VoiceMix.OVER and on[5].state == VoiceMix.LIVE, "group 1: five voices, the oldest cut (%d)" % m.voices.size())
	var low := m.request(_req({prio = 20}, {group = 1}), null)
	check(not low.accepted() and m.voices.size() == 5, "a lower priority stays silent")
	on[3].prio = 40
	m.request(_req({prio = 50}, {group = 1}), null)
	check(on[3].state == VoiceMix.OVER and on[1].state == VoiceMix.LIVE, "the lowest priority goes before the oldest")
	check(not m.request(_req({}, {group = 7}), null).accepted(), "group 7 has no voices")
	check(m.request(_req({}, {entry_group = 5}), null).group == 5 and m.request(_req({}, {entry_group = 5, group = 6}), null).group == 6, "the entry's group unless the request names one")
	for k in 60:
		m.request(_req({}, {group = 0}), null)
	check(m.voices.size() == VoiceMix.VOICES, "48 voices in all (%d)" % m.voices.size())


## FUN_00355390: the entry's chance on the engine's own shift register and its window of volumes.
func _chance() -> void:
	var m := VoiceMix.new()
	check([m.rand(), m.rand(), m.rand()] == [0x4000 ^ 0x80, 0x2040, 0x1020], "FUN_00358480's register from 1")
	m = VoiceMix.new()
	var ref := VoiceMix.new()
	var hits := 0
	for k in 400:
		var want := 30 > ref.rand() % 100
		var v := m.request(_req({prob = 30}), null)
		check(v.accepted() == want, "try %d: 30 percent on the register's draw" % k)
		hits += int(v.accepted())
	check(hits > 80 and hits < 160, "about 30 percent of 400 (%d)" % hits)
	m = VoiceMix.new()
	var at := func(volume: float) -> bool: return m.request(_req({vmin = 0.2, vmax = 0.6}, {volume = volume}), null).accepted()
	check(not at.call(0.1) and at.call(0.2) and at.call(0.59) and not at.call(0.6) and not at.call(1.5), "the window 0.2 .. 0.6")
	check(m.request(_req({vmin = 0.2, vmax = 1.0}, {volume = 1.5}), null).accepted(), "a full window's top takes a volume above 1")
	var v := m.request(_req({level = 64, pan = 0, cents = 1200}, {volume = 0.5, pan = 127, pitch = 2.0, bus = 13}), null)
	check(absf(v.level - 64.0 / 127.0) < 1e-6 and v.pan == 127 and absf(v.pitch - 4.0) < 0.01 and absf(v.gains(null).y - 0.5 * 64.0 / 127.0) < 1e-3,
			"level, pan and pitch: the entry's with the request's (%s, %d, %.3f)" % [v.level, v.pan, v.pitch])


## A request's frames (a task asleep), an entry's ms (the engine's queue, 16 a frame), a sample's end.
func _delays() -> void:
	var m := VoiceMix.new()
	var said := []
	var a := m.request(_req({}, {delay = 3, then = func() -> void: said.append("a")}), null)
	var b := m.request(_req({delay = 40}), null)
	check(a.state == VoiceMix.WAITING and b.state == VoiceMix.QUEUED and a.accepted() and said.is_empty(), "both wait")
	var early := m.request(_req({}, {delay = 3, early = true}), null)
	var states := []
	for k in 4:
		m.frame()
		states.append([a, early, b].map(func(v: VoiceMix.Voice) -> bool: return v.state == VoiceMix.LIVE))
	check(states == [[false, false, false], [false, false, true], [false, true, true], [true, true, true]] and said == ["a"],
			"a delay of 3 sounds in the fourth frame after the request's (the voice sequences' in the third), 40 ms in the second (%s)" % [states])
	var s := m.request({stream = _tone(100, 6000)}, null)           # a 60th of a second
	m.frame()
	check(s.state == VoiceMix.OVER, "a sample past its end gives its voice back")
	m.request(_req({}, {delay = 9}), null)
	m.drop_waiting()
	check(m.waiting.is_empty(), "the stops drop the requests asleep")
	for k in VoiceMix.SLEEPERS:
		m.request(_req({}, {delay = 9}), null)
	check(not m.request(_req({}, {delay = 9}), null).accepted() and m.request(_req(), null).accepted(), "16 requests asleep at most")
	_copies()


## The samples copied to the SPU2 first; the frames are those of the captured key-ons (`_captured`).
func _copies() -> void:
	var m := VoiceMix.new()
	var old := m.request(_req({}, {group = 5}), null)
	var line := m.request(_req({}, {group = 5, copy = VoiceMix.COPY_LINE}), null)
	check(old.state == VoiceMix.OVER and line.state == VoiceMix.WAITING, "a line's copy stops the last one at once")
	check(_on(m, [line]) == [3], "... and it sounds in the third frame")
	m = VoiceMix.new()
	var first := m.request(_req({}, {copy = VoiceMix.COPY_BANK}), null)
	m.frame()
	var second := m.request(_req({}, {copy = VoiceMix.COPY_BANK}), null)
	check(_on(m, [first, second]) == [4, 9], "a bank's sample takes five frames, one that meets its copy starts its own behind it (%s)" % [_on(m, [first, second])])
	m = VoiceMix.new()
	var early := m.request(_req({}, {group = 5, copy = VoiceMix.COPY_LINE, early = true}), null)
	var late := m.request(_req({}, {delay = 36, copy = VoiceMix.COPY_BANK}), null)
	var got := _on(m, [early, late], 60)
	check(got == [2, 42], "the voice sequences' line in the second frame; a delay of 36 sleeps 37 frames, then copies (%s)" % [got])
	m = VoiceMix.new()
	var held := m.request(_req({}, {group = 5}), null)
	m.request(_req({}, {copy = VoiceMix.COPY_BANK}), null)
	m.request(_req({}, {group = 5, copy = VoiceMix.COPY_LINE}), null)
	check(held.state == VoiceMix.LIVE, "a line behind a copy lets the last one sound on until its own copy starts")
	for k in VoiceMix.COPY_BUSY:
		m.frame()
	check(held.state == VoiceMix.OVER, "... then stops it")


const KEY_ON := 0x274df0                  # the tasks of the key-ons asleep: FUN_00274f08's, ...
const COPIED := 0x2741a0                  # ... a copied sample's, ...
const LEAST := {"voices_attract1.json": 32, "voices_standard1.json": 26}   # the key-ons compared at least
const SLOW_COPY := {"voices_standard1.json": [1533]}   # the frames of requests whose copy waited for the select's files
const FIRST_SUB := [0, 8, 13, 18]         # the engine's number of a bank's first sub-bank (a voice's +0x4e)
const DUMMY := Vector3i(0, 4, 0x35)       # over within a frame: the capture seldom sees its voice


## The captured requests asked for again in their frames: [frame made, task, frames it first shows, (bank, sub-bank, entry)].
func _captured(path: String) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames := _whole(d.frames)
	var made := {}                                         # index of the capture's frame -> its requests
	var before := {}                                       # the slots' tasks a frame earlier: slot -> [task, id, frames, request]
	var ended := []                                        # the requests of the KEY_ON tasks gone since
	for i in frames.size():
		var now := {}
		for slot: String in frames[i].tasks:
			var t := (frames[i].tasks[slot][1] as String).hex_decode()
			now[slot] = [t.decode_u32(0x14), t.decode_u32(0x34), t.decode_s16(0x26), Vector3i(t.decode_s32(0x50), t.decode_s32(0x54), t.decode_s32(0x58))]
		var row := before.values().filter(func(b: Array) -> bool: return not now.values().any(func(n: Array) -> bool: return n[0] == b[0] and n[1] == b[1]))
		ended = row.filter(func(b: Array) -> bool: return b[0] == KEY_ON).map(func(b: Array) -> Vector3i: return b[3])
		for n: Array in now.values():
			if before.values().any(func(b: Array) -> bool: return n[0] == b[0] and n[1] == b[1]) or (n[0] == COPIED and n[3] in ended):
				continue
			made.get_or_add(i, []).append(n)
		before = now
	var m := VoiceMix.new()
	var asked := []                                        # [index, request, voice, index it sounds at]
	for i in frames.size():
		m.frame()
		for a: Array in asked:
			if a[3] < 0 and a[2].state == VoiceMix.LIVE:
				a[3] = i
		for n: Array in made.get(i, []):
			var line: bool = n[3].x in [1, 2] and n[3].y == 4
			var copy := VoiceMix.COPY_LINE if line else VoiceMix.COPY_BANK if n[3].x == 0 and n[3].y >= 4 else 0
			var full := copy if n[0] == COPIED else int(n[2])
			var early: bool = n[0] == COPIED and n[2] == full - 1
			var wait: int = 0 if n[0] == COPIED else n[2]
			if n[0] == KEY_ON and copy and frames[i].engine.hex_decode().decode_u32(8) != 0 and n[2] <= 1:
				early = n[2] == 0
				wait = 0                                      # asked for without a delay: the copy before it held it up
			asked.append([i, n[3], m.request(_req({}, {group = 0, delay = wait, copy = copy, early = early}), null), -1, n])
	var off := []
	var same := 0
	var used := {}
	for a: Array in asked:
		var at := -1 if a[1] == DUMMY else _sounds_at(frames, a[0], a[1], used)
		if at < 0 or a[2].state == VoiceMix.WAITING or int(frames[a[0]].frame) in SLOW_COPY.get(path.get_file(), []):
			continue                                        # dropped by a stop or by its group, a missing frame, the capture's end
		if a[3] == at:
			same += 1
		else:
			off.append([frames[a[0]].frame, a[1], a[3] - a[0], at - a[0], a[4][2]])
	print("%s: %d of %d key-ons asleep compared, %d in the game's frame" % [path.get_file(), same + off.size(), asked.size(), same])
	check(off.is_empty() and same >= int(LEAST.get(path.get_file(), 1)), "every one sounds in the game's frame (%s)" % [off.slice(0, 12)])


## The capture's finished frames: in one read before its sound frame no voice's clock has moved (a slow frame at a round's start).
static func _whole(frames: Array) -> Array:
	var live := {}
	var out := []
	for f: Dictionary in frames:
		if (f.voices as Dictionary).is_empty() and not live.is_empty():
			continue
		for k: String in f.voices:
			if (f.voices[k] as String).hex_decode()[1] != 0:
				live[k] = true
			else:
				live.erase(k)
		out.append(f)
	return out


## The first index after `from`, over 100 frames without a gap, with a new voice of the request `req` that no other took (`used`,
## the voices' serials); -1 without one.
static func _sounds_at(frames: Array, from: int, req: Vector3i, used: Dictionary) -> int:
	var before := (frames[from].voices as Dictionary).values().map(func(h: String) -> int: return h.hex_decode().decode_u32(0x50))
	for i in range(from + 1, mini(from + 100, frames.size())):
		if frames[i].frame > frames[i - 1].frame + 2:
			return -1
		for k: String in frames[i].voices:
			var v := (frames[i].voices[k] as String).hex_decode()
			var serial := v.decode_u32(0x50)
			if v[1] == 2 and v.decode_u16(0x4c) == req.z and v.decode_u16(0x4e) == FIRST_SUB[req.x] + req.y and not used.has(serial) and not serial in before:
				used[serial] = true
				return i
	return -1


## The `frame` calls after which each of `vs` sounds, over `n` of them (-1 never).
static func _on(m: VoiceMix, vs: Array, n := 12) -> Array:
	var out := vs.map(func(v: VoiceMix.Voice) -> int: return 0 if v.state == VoiceMix.LIVE else -1)
	for k in n:
		m.frame()
		for i in vs.size():
			if out[i] < 0 and vs[i].state == VoiceMix.LIVE:
				out[i] = k + 1
	return out


## The bank `se_t.json` of the entries `own`, each of 1000 samples.
static func _bank(own: Array) -> SoundSE:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(DIR + "se_t.pcm", FileAccess.WRITE)
	f.store_buffer(_tone().data)
	f.close()
	var sub := own.map(func(e: Dictionary) -> Dictionary: return {off = 0, n = 1000, rate = 1000, loop = -1, bus = 9}.merged(e, true))
	f = FileAccess.open(DIR + "se_t.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({source = "test", banks = [sub]}))
	f.close()
	return SoundSE.new(DIR)


## FUN_0035c4a0: the partner always (0), after a sound alone (2) or in the place of one left out (3), in its own group.
func _partners() -> void:
	for c in [[0, 100, 2], [2, 100, 2], [2, 0, 0], [3, 100, 1], [3, 0, 1], [1, 100, 1]]:
		var se := _bank([{link = 1, mode = c[0], prob = c[1], group = 0}, {group = 10}])
		var m := VoiceMix.new()
		var r := se._entry("se_t", 0, 0, 3, 0).merged({volume = 0.5, group = 1})
		var v := m.request(r, null)
		check(m.voices.size() == c[2], "mode %d at %d percent: %d voices" % [c[0], c[1], m.voices.size()])
		if c[2] == 2:
			check(m.voices[1].group == 10 and m.voices[1].volume == 0.5 and m.voices[1].chain == v.chain, "the partner in its own group at the request's volume")
			m.stop(v)
			check(m.voices.is_empty(), "the handle stops both")
	var late := _bank([{link = 1, mode = 0}, {delay = 20}])
	var m2 := VoiceMix.new()
	m2.request(late._entry("se_t", 0, 0, 3, 0), null)
	check(m2.voices.size() == 1 and m2.queue.size() == 1 and m2.queue[0].ms == 20 - VoiceMix.FRAME_MS, "a partner of a later time waits the difference")
	m2.stop_groups([0])
	check(m2.voices.is_empty() and m2.queue.is_empty(), "the group's stop drops it with the first one")


func _stops() -> void:
	var m := VoiceMix.new()
	var on := [1, 3, 5, 2, 4, 6, 30, 31].map(func(g: int) -> VoiceMix.Voice: return m.request(_req({}, {group = g}), null))
	m.stop_groups([1, 3, 5])
	check(on.map(func(v: VoiceMix.Voice) -> bool: return v.state == VoiceMix.LIVE) == [false, false, false, true, true, true, true, true], "side 0's stop leaves the other side's")
	m.stop_groups(VoiceMix.ALL_STOP)
	check(m.voices.size() == 1 and m.voices[0].group == 30, "FUN_0027c708 leaves the system's")


## SoundSE's requests as FUN_00274f08 gets them.
func _requests() -> void:
	check(SoundSE.side_up(0) == Vector2i.ZERO and SoundSE.side_up(1) == Vector2i(1, 1) and SoundSE.side_up(1, true) == Vector2i(1, 0), "the second side's banks move on by one")
	check([-1.0, 0.0, 160.0, 320.0, 480.0, 640.0, 641.0].map(SoundSE.fighter_pan) == [-25, -25, -12, 0, 12, 25, 25], "a fighter's pan by its x on the screen (%s)"
			% [[-1.0, 0.0, 160.0, 320.0, 480.0, 640.0, 641.0].map(SoundSE.fighter_pan)])
	var se := _bank([{group = 3, bus = 6}, {group = 3, bus = 6}, {group = 3, bus = 6}, {group = 3, bus = 6}])
	se.stage = "se_t"
	se.gear = [["se_t", ""], ["se_t", "se_t"]]
	var one := se.step_requests(0, 3, 1, 5, -7)
	check(one.map(func(r: Dictionary) -> Array: return [r.index, r.group, r.pan, r.get("volume", 1.0), r.bus]) == [[3, 1, -7, 1.0, 6], [1, 3, -7, SoundSE.GEAR_VOLUME, 6]],
			"P1's step on grass: the stage's entry in group 1, the gear's entry 1 in group 3 (%s)" % [one])
	var two := se.step_requests(1, 3, 0, 2, 0)
	check(two.map(func(r: Dictionary) -> Array: return [r.index, r.group, r.bus]) == [[3, 2, 6], [0, 4, 7], [0, 4, 7], [2, 4, 7], [2, 4, 7]],
			"P2's on wood: both pieces of its gear, entry 0 and entry 2, a bus on")
	check(se.step_requests(1, -1, 0, 5, 0).size() == 2, "without a stage entry the gear alone")


## The room's players sound a voice's two channel gains; behind the listener a two-channel copy, a moving loop the four sign
## pairs; a stopped voice fades over its release, a cut one ends.
func _room() -> void:
	var room := VoiceRoom.new()
	root.add_child(room)
	var buses := SoundBus.new()
	room.buses = buses
	var l := _tone()
	for c in [[64, 1.0], [0, 0.4], [127, 0.8], [30, 1.0], [-64, 1.0], [-20, 0.7]]:
		var v := room.key_on({stream = l, own = {pan = c[0], release = 0.0}, volume = c[1], bus = 5})
		var g := v.gains(buses)
		check(v.player.playing and VoiceRoom.gains_of(v.player).distance_to(g.abs()) < 2.0 * WORD, "pan %d at %.1f: %s (%s)" % [c[0], c[1], VoiceRoom.gains_of(v.player), g])
		var st := v.player.stream as AudioStreamWAV
		check(st == l if c[0] >= 0 else st.stereo and st.data.decode_s16(4) == -l.data.decode_s16(2) and st.data.decode_s16(6) == l.data.decode_s16(2),
				"... its own sample, or behind with the left channel inverted")
		room.mix().stop(v)
		check(not room.sounding().has(v), "stopped")
	var loop := room.key_on({stream = l, own = {}, moving = true, group = VoiceMix.LOOPS})
	var all := loop.player.stream as AudioStreamSynchronized
	var heard := func() -> Array: return range(4).filter(func(k: int) -> bool: return all.get_sync_stream_volume(k) == 0.0)
	check(all.stream_count == 4 and heard.call() == [0], "a loop voice in front: as it is (%s)" % [heard.call()])
	loop.move(1.0, -20)
	loop.move(1.0, -70)
	room.follow()
	check(heard.call() == [0], "... still in front, a step a frame away")
	for k in 64:
		buses.mix.frame()
	room.follow()
	check(heard.call() == [2], "gone behind past the left side: turned, so the right channel alone is inverted (%s)" % [heard.call()])
	var fade := room.key_on({stream = l, own = {release = 100.0}})
	var p := fade.player
	room.mix().stop(fade)
	check(p.playing and room._fades.has(p), "a stopped voice goes on through its release")
	room._process(0.05)
	check(absf(p.volume_db - linear_to_db(0.5 * (VoiceMix.channels(1.0, 64).x + VoiceMix.channels(1.0, 64).y))) < 0.01, "... falling (%.2f dB)" % p.volume_db)
	room._process(0.06)
	check(not p.playing and not room._fades.has(p), "... to its end")
	var hall := room.key_on({stream = l, own = {fx = 0}})
	var wet := room.key_on({stream = l, own = {fx = 127}})
	check(hall.player.bus == &"Master" and wet.player.bus == HallRoom.BUS, "the entries with fx play into the reverb")
	var part := room.key_on({stream = l, own = {fx = 100}})
	var second: VoiceMix.Voice = room.mix().voices.back()
	check(part.player.bus == &"Master" and second != part and second.chain == part.chain and second.player.bus == HallRoom.BUS
			and second.gains(buses).is_equal_approx(part.gains(buses) * (100.0 / 127.0)), "one with a part of it takes a second voice there")
	buses.set_reverb(0.25)
	room.follow()
	var echoes := HallRoom.new()
	echoes.set_level(0.25)
	check(is_equal_approx(db_to_linear(echoes.volume_db), 0.25) and AudioServer.get_bus_effect_count(AudioServer.get_bus_index(HallRoom.BUS)) == 0,
			"the reverb at its gain, no player of it where nobody hears one")
	echoes.free()
	var before := buses.mix.voices.size()
	room.silence()
	check(before > 0 and buses.mix.voices.is_empty(), "a silenced room gives its voices back")
	var bare := VoiceRoom.new()                             # without buses: voices of its own, on the frame time
	root.add_child(bare)
	var w := bare.key_on({stream = l, delay = 3})
	bare._process(3.0 / 59.94)
	check(w.state == VoiceMix.WAITING, "three frames on it waits")
	bare._process(1.1 / 59.94)
	check(w.state == VoiceMix.LIVE, "the fourth keys it on")
	for r: VoiceRoom in [room, bare]:
		r.silence()
		root.remove_child(r)
		r.free()


## A one-channel ADX stream: 180 / 255 of its level on each speaker; regression: a centred line came 3 dB too loud.
func _streams() -> void:
	var room := VoiceRoom.new()
	root.add_child(room)
	var p := room.stream("line", _tone(), -60)
	var want := db_to_linear(-6.0) * 180.0 / 255.0
	check(room.streaming("line") and VoiceRoom.gains_of(p).is_equal_approx(Vector2(want, want)), "-6 dB, %.4f a channel (%s)" % [want, VoiceRoom.gains_of(p)])
	check(room.stream("line", _tone(), 0) == p and room.sounding().is_empty(), "a new line cuts the old; none is a voice")
	room.stop_stream("line")
	check(not room.streaming("line"), "stopped")
	root.remove_child(room)
	room.free()
