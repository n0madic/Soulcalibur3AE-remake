extends SceneTree
## Tests of remake/engine/audio_file.gd (AudioFile): the streamed audio's export copies (addons/sc3_export).
##
##   godot --headless --path remake --script res://tests/test_audio_file.gd
##
## Without assets (the WAV files are written here): a looped WAV's QOA copy keeps read_wav's loop (the smpl end + 1) and
## length, plays through its loop as the PCM file does within QOA's error, a line without a loop stays without one, and the
## readers take the export's `.res` copy before the WAV file, and either alone.  The sealed loops (AudioFile.seal_loop): the
## mixer plays a loop as the same frames written out one pass after another, its frame at loop_end inside the data, a loop
## ending on the data's end too (regression: Godot 4.7.2's mixer read the frame at loop_end, one past such a buffer, and the
## phone faulted in the AudioTrack thread; every SE bank's looped sample ends there).

const RATE := 24000
const FRAMES := 12000
const LOOP_BEGIN := 2000
const SMPL_END := 9999                       # adx2wav's smpl end: the loop's last sample

var failures := 0
var dir := OS.get_user_data_dir().path_join("test_audio_file")


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_loop()
	_loop_to_end()
	_no_loop()
	_readers()
	_seal()
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A 16-bit stereo WAV of FRAMES samples of a 432 Hz tone, with an smpl loop LOOP_BEGIN..`smpl_end` when `looped` (the tone
## seamless over both loops, 144 and 180 periods, as a game track loops: QOA encodes a jump at the seam with a large error).
func _write_wav(path: String, looped: bool, smpl_end := SMPL_END) -> void:
	var data := PackedByteArray()
	data.resize(FRAMES * 4)
	for i in FRAMES:
		var v := int(sin(TAU * 432.0 * i / RATE) * 12000.0)
		data.encode_s16(4 * i, v)
		data.encode_s16(4 * i + 2, -v)
	var fmt := PackedByteArray()
	fmt.resize(16)
	fmt.encode_u16(0, 1); fmt.encode_u16(2, 2); fmt.encode_u32(4, RATE); fmt.encode_u32(8, RATE * 4)
	fmt.encode_u16(12, 4); fmt.encode_u16(14, 16)
	var chunks := [["fmt ", fmt]]
	if looped:
		var smpl := PackedByteArray()
		smpl.resize(60)
		smpl.encode_u32(28, 1)
		smpl.encode_u32(44, LOOP_BEGIN)
		smpl.encode_u32(48, smpl_end)
		chunks.append(["smpl", smpl])
	chunks.append(["data", data])
	var body := "WAVE".to_ascii_buffer()
	for c in chunks:
		var h := PackedByteArray()
		h.resize(4)
		h.encode_u32(0, (c[1] as PackedByteArray).size())
		body.append_array((c[0] as String).to_ascii_buffer() + h + c[1])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(body.size())
	f.store_buffer(body)
	f.close()


## `seconds` of the stream's left channel from its start.
func _mix(st: AudioStreamWAV, seconds: float) -> PackedFloat32Array:
	var pb := st.instantiate_playback()
	pb.start(0.0)
	var out := PackedFloat32Array()
	for v in pb.mix_audio(1.0, int(seconds * RATE)):
		out.append(v.x)
	return out


## The BGM's case: the QOA copy loops where read_wav loops (smpl end + 1) and sounds as the PCM file through the loop.
func _loop() -> void:
	var path := dir.path_join("bgm_001.wav")
	_write_wav(path, true)
	var pcm := AudioFile.read_wav(path)
	var qoa := AudioFile.compressed(path)
	check(pcm != null and pcm.loop_begin == LOOP_BEGIN and pcm.loop_end == SMPL_END + 1 and pcm.data.size() == 4 * (SMPL_END + 2)
			and pcm.data.decode_s32(4 * (SMPL_END + 1)) == pcm.data.decode_s32(4 * LOOP_BEGIN),
			"read_wav: the loop 2000..10000, the data cut after its frame at 10000, the frame at 2000")
	check(qoa != null and qoa.format == AudioStreamWAV.FORMAT_QOA, "compressed: QOA")
	if pcm == null or qoa == null:
		return
	check(qoa.loop_mode == AudioStreamWAV.LOOP_FORWARD and qoa.loop_begin == pcm.loop_begin and qoa.loop_end == pcm.loop_end,
			"the QOA copy's loop is read_wav's: %d..%d" % [qoa.loop_begin, qoa.loop_end])
	check(is_equal_approx(qoa.get_length(), pcm.get_length()), "the same length: %f / %f" % [qoa.get_length(), pcm.get_length()])
	check(qoa.data.size() * 4 < pcm.data.size(), "QOA under a quarter of the PCM: %d / %d" % [qoa.data.size(), pcm.data.size()])
	var a := _mix(pcm, 1.0)                      # 24000 samples: past the loop's end (10000) and once more through it
	var b := _mix(qoa, 1.0)
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, absf(a[i] - b[i]))
	check(a.size() == b.size() and worst < 0.02, "the QOA copy plays as the PCM file through its loop: max error %f" % worst)


## A loop to the file's last sample (bgm_000's): read_wav's loop ends on the data's end, so its frame at loop_end is appended
## (the frame at loop_begin), the QOA copy holds it too, and both play the loop as the frames written out pass after pass.
func _loop_to_end() -> void:
	var path := dir.path_join("bgm_002.wav")
	_write_wav(path, true, FRAMES - 1)
	var pcm := AudioFile.read_wav(path)
	var qoa := AudioFile.compressed(path)
	check(pcm != null and pcm.loop_begin == LOOP_BEGIN and pcm.loop_end == FRAMES and pcm.data.size() == 4 * (FRAMES + 1)
			and pcm.data.decode_s32(4 * FRAMES) == pcm.data.decode_s32(4 * LOOP_BEGIN),
			"read_wav: the loop 2000..12000, its frame at 12000 the frame at 2000")
	check(qoa != null and qoa.loop_begin == LOOP_BEGIN and qoa.loop_end == FRAMES
			and is_equal_approx(qoa.get_length(), (FRAMES + 1) / float(RATE)), "the QOA copy holds the sealed frame")
	if pcm == null or qoa == null:
		return
	var unrolled := _unrolled(pcm, 3)
	check(_worst(_mix(pcm, 1.0), _mix(unrolled, 1.0)) < 1e-6, "the PCM loop plays as its frames written out")
	check(_worst(_mix(qoa, 1.0), _mix(unrolled, 1.0)) < 0.02, "the QOA copy too, within QOA's error")


## The loop of `st` written out: its frames up to loop_end, then `passes` times loop_begin .. loop_end - 1, no loop.
static func _unrolled(st: AudioStreamWAV, passes: int) -> AudioStreamWAV:
	var size := (2 if st.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if st.stereo else 1)
	var data := st.data.slice(0, st.loop_end * size)
	for p in passes:
		data.append_array(st.data.slice(st.loop_begin * size, st.loop_end * size))
	var out := st.duplicate() as AudioStreamWAV
	out.loop_mode = AudioStreamWAV.LOOP_DISABLED
	out.data = data
	return out


static func _worst(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	if a.size() != b.size():
		return INF
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, absf(a[i] - b[i]))
	return worst


## seal_loop on its own: 8 / 16 bits, mono / stereo, the loop's end inside the data (the frames after it cut) and at its end
## (the frame appended), past the end (clamped), a loop with no frame to begin on (played once), a stream without a loop.
func _seal() -> void:
	for bits in [8, 16]:
		for stereo in [false, true]:
			for end in [700, 1000, 1200]:
				var st := AudioStreamWAV.new()
				st.format = AudioStreamWAV.FORMAT_16_BITS if bits == 16 else AudioStreamWAV.FORMAT_8_BITS
				st.stereo = stereo
				st.mix_rate = RATE
				var size: int = bits / 8 * (2 if stereo else 1)
				var data := PackedByteArray()
				data.resize(1000 * size)
				for i in data.size():
					data[i] = (i * 7 + 3) % 251
				st.data = data
				st.loop_mode = AudioStreamWAV.LOOP_FORWARD
				st.loop_begin = 100
				st.loop_end = end
				var raw := st.data
				AudioFile.seal_loop(st)
				var what := "%d-bit %s, loop 100..%d: " % [bits, "stereo" if stereo else "mono", end]
				var e := mini(int(end), 1000)
				check(st.loop_mode == AudioStreamWAV.LOOP_FORWARD and st.loop_begin == 100 and st.loop_end == e,
						what + "the loop kept (end %d)" % st.loop_end)
				check(st.data.size() == (e + 1) * size, what + "%d frames" % (st.data.size() / size))
				check(st.data.slice(e * size, (e + 1) * size) == raw.slice(100 * size, 101 * size), what + "the frame at loop_end")
				check(st.data.slice(0, e * size) == raw.slice(0, e * size), what + "the frames before it untouched")
				check(_worst(_mix(st, 0.3), _mix(_unrolled(st, 8), 0.3)) < 1e-6, what + "it plays as its frames written out")
	var bad := AudioStreamWAV.new()
	bad.format = AudioStreamWAV.FORMAT_16_BITS
	bad.data = PackedByteArray([0, 0, 1, 0, 2, 0, 3, 0])
	bad.loop_mode = AudioStreamWAV.LOOP_FORWARD
	bad.loop_begin = 6
	bad.loop_end = 9
	AudioFile.seal_loop(bad)
	check(bad.loop_mode == AudioStreamWAV.LOOP_DISABLED and bad.data.size() == 8, "a loop beginning past the data: played once")
	var once := AudioStreamWAV.new()
	once.format = AudioStreamWAV.FORMAT_16_BITS
	once.data = PackedByteArray([0, 0, 1, 0])
	AudioFile.seal_loop(once)
	check(once.loop_mode == AudioStreamWAV.LOOP_DISABLED and once.data.size() == 4, "no loop: nothing changes")


## A voice line: no smpl chunk, no loop in either.
func _no_loop() -> void:
	var path := dir.path_join("voice_00001.wav")
	_write_wav(path, false)
	var qoa := AudioFile.compressed(path)
	check(qoa != null and qoa.loop_mode == AudioStreamWAV.LOOP_DISABLED, "a line without smpl stays without a loop")


## The readers: the export's `.res` copy first, the WAV file alone, the copy alone, neither.
func _readers() -> void:
	var path := dir.path_join("voice_00003.wav")
	_write_wav(path, false)
	check(AudioFile.exists(path) and AudioFile.load_stream(path).format == AudioStreamWAV.FORMAT_16_BITS, "the WAV file alone")
	check(ResourceSaver.save(AudioFile.compressed(path), AudioFile.packed_path(path)) == OK, "the copy saves")
	check(AudioFile.packed_path(path).ends_with("voice_00003.res"), "the copy beside the WAV file")
	check(AudioFile.load_stream(path).format == AudioStreamWAV.FORMAT_QOA, "the copy before the WAV file")
	DirAccess.remove_absolute(path)
	check(AudioFile.exists(path) and AudioFile.load_stream(path) != null, "the copy alone (an export)")
	DirAccess.remove_absolute(AudioFile.packed_path(path))
	check(not AudioFile.exists(path) and AudioFile.load_stream(path) == null, "neither: no stream")
