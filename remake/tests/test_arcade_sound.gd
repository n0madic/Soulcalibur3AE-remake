extends SceneTree
## Tests of remake/game/arcade_sound.gd (ArcadeSound: the sounds the flow asks for outside a bout, docs/05 5.1 / 5.3).
##
##   godot --headless --path remake --script res://tests/test_arcade_sound.gd
##
## On synthetic banks and voice.afs lines in user://: FUN_0027c8c8's sub-bank 0 entry keys on from the global bank at its bus's
## gain, not the narrator's voice.afs line of the same number (regression); the narrator's streamed line (FUN_00276d60: GAME OVER's
## 2) plays on the narrator's channel at SoundBus.narrator_vol; Legend's music line (FUN_00276e48) there at SoundBus.music_vol.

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


static func _first(p: AudioStreamPlayer) -> int:
	var st := p.stream as AudioStreamWAV
	return st.data.decode_s16(0) if st and st.data.size() >= 2 else -1


## FUN_0027c8c8(0, 0x1a), the challenger's: sub-bank 0's entry 0x1a on a pool player at bus 5's gain; regression: the port
## played voice.afs 24800 + 0x1a on the narrator's channel at 0 dB.
func _sub0(a: ArcadeSound, flow: GameFlow) -> void:
	flow.sounds.assign([Vector3i(BattleText.SOUND_SUB0, Bgm.CHALLENGER_LINE, 0)])
	a.frame(flow)
	var p: AudioStreamPlayer = null
	for q in a._players:
		if q.stream != null:
			p = q
	check(p != null and _first(p) == Bgm.CHALLENGER_LINE, "0x1a: sub-bank 0's entry 0x1a keyed on (%d)" % (_first(p) if p else -1))
	var db := linear_to_db(flow.bgm.buses.gain(5))
	check(p != null and is_equal_approx(p.volume_db, db), "... at bus 5's gain, %.2f dB (%.2f)" % [db, p.volume_db if p else 0.0])
	check(a.narrator_player.stream == null, "... and no narrator's line on the narrator's channel")


## FUN_00276d60(2, 1), GAME OVER's letters: voice.afs 24802 on the narrator's channel at the stream level.
func _narrator(a: ArcadeSound, flow: GameFlow) -> void:
	flow.sounds.assign([Vector3i(BattleText.SOUND_NARRATOR, BattleText.GAME_OVER_LINE, 0)])
	a.frame(flow)
	var db := flow.bgm.buses.narrator_vol() / 10.0
	check(_first(a.narrator_player) == 1000 + BattleText.GAME_OVER_LINE and is_equal_approx(a.narrator_player.volume_db, db),
			"GAME OVER's line 2: voice.afs 24802 at %.1f dB (%d, %.1f)" % [db, _first(a.narrator_player), a.narrator_player.volume_db])


## FUN_00276e48(0x102), Legend's level-up line: voice.afs 25058 on the narrator's channel at 0.81, -1.8 dB.
func _music(a: ArcadeSound, flow: GameFlow) -> void:
	flow.sounds.assign([Vector3i(BattleText.SOUND_MUSIC, LegendResult.MUSIC_LINE, 0)])
	a.frame(flow)
	check(_first(a.narrator_player) == 1000 + LegendResult.MUSIC_LINE and is_equal_approx(a.narrator_player.volume_db, -1.8),
			"the music line 0x102 at -1.8 dB (%d, %.1f)" % [_first(a.narrator_player), a.narrator_player.volume_db])
