extends SceneTree
## Tests of remake/game/arcade_sound.gd (ArcadeSound: the sounds the flow asks for outside a bout, docs/05 5.1 / 5.3).
##
##   godot --headless --path remake --script res://tests/test_arcade_sound.gd
##
## On synthetic banks and voice.afs lines in user://: FUN_0027c8c8's sub-bank 0 entry keys on from the global bank at its bus's
## gain, not the narrator's voice.afs line of the same number (regression); the narrator's streamed line (FUN_00276d60: GAME OVER's
## 2) plays on the narrator's channel at SoundBus.narrator_vol, 3 dB down on each speaker (regression: a one-channel stream came at
## its full level on both); Legend's music line (FUN_00276e48) there at SoundBus.music_vol; the pause menu's sounds have a room of
## their own, whose voices run while the game's stand.

const DIR := "user://arcade_sound_test/"
const RATE := 22050

var failures := 0


func _initialize() -> void:
	_setup()
	var a := ArcadeSound.new()
	root.add_child(a)
	await process_frame                                 # its _ready (its players) once the tree runs
	a.sound = SoundSE.new(DIR)
	a.sound.audio_dir = DIR + "audio/"
	a.bgm_player.enabled = false
	var r := GameRng.new()
	r.seed_all(0x123)
	var flow := GameFlow.new(r)
	_sub0(a, flow)
	_narrator(a, flow)
	_music(a, flow)
	_menu(a, flow)
	# The audio server lets a stopped playback go only after its mix thread's next step: two frames after the stop were too few
	# in a headless run and the quit left their AudioStreamWAV / AudioStreamPlaybackWAV alive at the exit (regression).
	check(await BoutHarness.drain_sounds(self, a), "the sounds let go before the quit")
	a.queue_free()
	await process_frame
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: " + what)


## se_global: sub-bank 0's 0x39 entries on bus 5 (each entry's first sample its number), the system bank 3 (its entries' first
## samples 64 + their number, so a system sound of the same number is told apart); voice.afs's
## narrator lines 2, 0x1a and 0x102 as WAV files (first sample 1000 + the line).
func _setup() -> void:
	DirAccess.make_dir_recursive_absolute(DIR + "audio/")
	var pcm := PackedByteArray()
	pcm.resize(2 * 128)
	for i in 128:
		pcm.encode_s16(2 * i, i)
	var f := FileAccess.open(DIR + "se_global.pcm", FileAccess.WRITE)
	f.store_buffer(pcm)
	f.close()
	var b0 := []
	for k in SoundSE.SUB0_ENTRIES:
		b0.append({"off": k, "n": 2, "rate": RATE, "loop": -1, "bus": 5})
	var b3 := []
	for k in SoundSE.SYSTEM_IDS:
		b3.append({"off": 64 + k, "n": 2, "rate": RATE, "loop": -1, "bus": 15})
	f = FileAccess.open(DIR + "se_global.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"source": "test", "banks": [b0, [], [], b3]}))
	f.close()
	for line in [BattleText.GAME_OVER_LINE, Bgm.CHALLENGER_LINE, LegendResult.MUSIC_LINE]:
		_wav(DIR + "audio/voice_%05d.wav" % (SoundSE.NARRATOR_AT + line), 1000 + line)


## A one-channel 16-bit WAV of 32 samples, the first `first`.
static func _wav(path: String, first: int) -> void:
	var data := PackedByteArray()
	data.resize(64)
	data.encode_s16(0, first)
	var h := PackedByteArray()
	h.resize(44)
	h.encode_u32(0, 0x46464952)                         # "RIFF"
	h.encode_u32(4, 36 + data.size())
	h.encode_u32(8, 0x45564157)                         # "WAVE"
	h.encode_u32(12, 0x20746d66)                        # "fmt "
	h.encode_u32(16, 16)
	h.encode_u16(20, 1)
	h.encode_u16(22, 1)
	h.encode_u32(24, RATE)
	h.encode_u32(28, RATE * 2)
	h.encode_u16(32, 2)
	h.encode_u16(34, 16)
	h.encode_u32(36, 0x61746164)                        # "data"
	h.encode_u32(40, data.size())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(h + data)
	f.close()


static func _first(stream: AudioStream) -> int:
	var st := stream as AudioStreamWAV
	return st.data.decode_s16(0) if st and st.data.size() >= 2 else -1


## The level of the streamed line on the narrator's channel, dB (centred: each channel VoiceRoom.STREAM_CENTRE of it).
static func _line_db(a: ArcadeSound) -> float:
	var g := VoiceRoom.gains_of(a.room.channel(ArcadeSound.NARRATOR))
	return linear_to_db(g.x / VoiceRoom.STREAM_CENTRE) if is_equal_approx(g.x, g.y) else INF


## FUN_0027c8c8(0, 0x1a), the challenger's: sub-bank 0's entry 0x1a as a voice at bus 5's gain; regression: the port
## played voice.afs 24800 + 0x1a on the narrator's channel at 0 dB.
func _sub0(a: ArcadeSound, flow: GameFlow) -> void:
	flow.sounds.assign([Vector3i(BattleText.SOUND_SUB0, Bgm.CHALLENGER_LINE, 0)])
	a.frame(flow)
	var on := a.room.sounding()
	check(on.size() == 1 and _first(on[0].req.stream) == Bgm.CHALLENGER_LINE, "0x1a: sub-bank 0's entry 0x1a keyed on (%d voices)" % on.size())
	var want := VoiceMix.channels(flow.bgm.buses.gain(5), VoiceMix.PAN_CENTRE)
	check(on.size() == 1 and VoiceRoom.gains_of(on[0].player).distance_to(want) < 2.0 / VoiceMix.PAN_TOP, "... centred at bus 5's gain (%s)" % want)
	check(not a.room.streaming(ArcadeSound.NARRATOR), "... and no narrator's line on the narrator's channel")


## FUN_00276d60(2, 1), GAME OVER's letters: voice.afs 24802 on the narrator's channel at the stream level.
func _narrator(a: ArcadeSound, flow: GameFlow) -> void:
	flow.sounds.assign([Vector3i(BattleText.SOUND_NARRATOR, BattleText.GAME_OVER_LINE, 0)])
	a.frame(flow)
	var db := flow.bgm.buses.narrator_vol() / 10.0
	var line := _first(a.room.channel(ArcadeSound.NARRATOR).stream)
	check(line == 1000 + BattleText.GAME_OVER_LINE and absf(_line_db(a) - db) < 1e-4,
			"GAME OVER's line 2: voice.afs 24802 at %.1f dB (%d, %.1f)" % [db, line, _line_db(a)])


## FUN_00276e48(0x102), Legend's level-up line: voice.afs 25058 on the narrator's channel at 0.81, -1.8 dB.
func _music(a: ArcadeSound, flow: GameFlow) -> void:
	flow.sounds.assign([Vector3i(BattleText.SOUND_MUSIC, LegendResult.MUSIC_LINE, 0)])
	a.frame(flow)
	var line := _first(a.room.channel(ArcadeSound.NARRATOR).stream)
	check(line == 1000 + LegendResult.MUSIC_LINE and absf(_line_db(a) + 1.8) < 1e-4,
			"the music line 0x102 at -1.8 dB (%d, %.1f)" % [line, _line_db(a)])


## The pause menu's sound beside the game's voices: neither takes the other's place nor waits for the paused frame.
func _menu(a: ArcadeSound, flow: GameFlow) -> void:
	var before := flow.bgm.buses.mix.voices.size()
	a.ui_sound(7, flow.bgm.buses)
	var on := a.ui_room.sounding()
	check(on.size() == 1 and _first(on[0].req.stream) == 7 and on[0].player.playing and a.ui_room.can_process(), "the menu's entry 7 sounds")
	check(flow.bgm.buses.mix.voices.size() == before, "... in its own room, not among the game's voices")
