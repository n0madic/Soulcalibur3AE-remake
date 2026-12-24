extends SceneTree
## Tests of remake/engine/voice_mix.gd and voice_room.gd (the sound engine's voices, docs/05-rendering-audio-ui.md 5.1 "The voices").
##
##   godot --headless --path remake --script res://tests/test_voice_mix.gd
##
## On synthetic requests: the pan law, the voice groups' limits and priorities, the entries' chance and volume window, the
## delays in frames and in ms, the partners, the stops; a room's players at the voices' channel gains, the voices behind the
## listener and the moving ones, the release, the streamed lines; the SoundSE requests' groups, gear and delays.

const DIR := "user://voice_mix_test/"

var failures := 0


func _initialize() -> void:
	_pans()
	_groups()
	_chance()
	_delays()
	_partners()
	_stops()
	_requests()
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
	var states := []
	for k in 4:
		m.frame()
		states.append([a.state == VoiceMix.LIVE, b.state == VoiceMix.LIVE])
	check(states == [[false, false], [false, false], [true, true], [true, true]] and said == ["a"], "3 frames, and 40 ms in three steps of 16 (%s)" % [states])
	var s := m.request({stream = _tone(100, 6000)}, null)           # a 60th of a second
	m.frame()
	check(s.state == VoiceMix.OVER, "a sample past its end gives its voice back")
	m.request(_req({}, {delay = 9}), null)
	m.drop_waiting()
	check(m.waiting.is_empty(), "the stops drop the requests asleep")
	var old := m.request(_req({}, {group = 5}), null)
	var cut := m.request(_req({}, {group = 5, delay = 2, cut = true}), null)
	check(old.state == VoiceMix.OVER and cut.state == VoiceMix.WAITING, "a line into the SPU2's buffer stops the last one at once")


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
	check(m2.voices.size() == 1 and m2.queue.size() == 1 and m2.queue[0].ms == 20, "a partner of a later time waits the difference")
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
		check(v.player.playing and VoiceRoom.gains_of(v.player).distance_to(g.abs()) < 1e-5, "pan %d at %.1f: %s (%s)" % [c[0], c[1], VoiceRoom.gains_of(v.player), g])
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
	check(hall.player.bus == &"Master" and wet.player.bus == VoiceRoom.HALL, "the entries with fx play into the reverb")
	buses.set_reverb(0.25)
	room.follow()
	var fx := AudioServer.get_bus_effect(AudioServer.get_bus_index(VoiceRoom.HALL), 0) as AudioEffectReverb
	check(is_equal_approx(fx.wet, 0.25 * VoiceRoom.HALL_LEVEL), "the reverb at the bus 1's volume (%f)" % fx.wet)
	var before := buses.mix.voices.size()
	room.silence()
	check(before > 0 and buses.mix.voices.is_empty(), "a silenced room gives its voices back")
	var bare := VoiceRoom.new()                             # without buses: voices of its own, on the frame time
	root.add_child(bare)
	var w := bare.key_on({stream = l, delay = 3})
	bare._process(2.0 / 59.94)
	check(w.state == VoiceMix.WAITING, "two frames on it waits")
	bare._process(1.1 / 59.94)
	check(w.state == VoiceMix.LIVE, "the third keys it on")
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
