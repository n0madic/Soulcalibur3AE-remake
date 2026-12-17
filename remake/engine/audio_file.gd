class_name AudioFile
## The streamed audio of `convert.py --audio` (res://assets/audio: bgm_NNN.wav, jingle.wav, voice_NNNNN.wav), read at run time,
## not imported.  In the project a line is its WAV file; an export packs instead a compressed copy beside it, `<name>.res`
## (addons/sc3_export: an AudioStreamWAV in QOA with the loop already set as `read_wav` sets it), so every reader asks here
## rather than FileAccess.

const PACKED_EXT := ".res"
const QOA := {"compress/mode": 2}          # ResourceImporterWAV's compress/mode: 2 = QOA


## The export's copy of the WAV file `wav_path`.
static func packed_path(wav_path: String) -> String:
	return wav_path.get_basename() + PACKED_EXT


## The line `wav_path` is there, as its WAV file or its export's copy.
static func exists(wav_path: String) -> bool:
	return FileAccess.file_exists(wav_path) or FileAccess.file_exists(packed_path(wav_path))


## The stream of `wav_path` (its export's copy first), null when neither file is there.
static func load_stream(wav_path: String) -> AudioStreamWAV:
	var packed := packed_path(wav_path)
	if FileAccess.file_exists(packed):
		return ResourceLoader.load(packed, "AudioStreamWAV", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
	if not FileAccess.file_exists(wav_path):
		return null
	return read_wav(wav_path)


## The WAV file `path` with its smpl loop.  The RIFF chunk's end is the loop's last sample (adx2wav writes the ADX loop end - 1, the
## ADX end being the first sample after the loop: bgm_000's 4800-sample file loops 0..4799), Godot reads it as loop_end, its first
## sample after the loop, so the loop gets that sample back (regression: every pass of a BGM loop was one sample short).  Only the
## BGM files loop; the voice lines have no smpl chunk.
static func read_wav(path: String) -> AudioStreamWAV:
	var st := AudioStreamWAV.load_from_file(path)
	if st != null and st.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		var frames := st.data.size() / (4 if st.stereo else 2)
		st.loop_end = mini(st.loop_end + 1, frames)
		seal_loop(st)
	return st


## A forward loop as Godot 4.7.2's mixer plays it (AudioStreamPlaybackWAV::_mix_internal): the frames loop_begin + 1 ..
## loop_end, the frame AT loop_end read too (the importer keeps loop_end below the frame count), from data with no padding.
## A loop that ends on the data's end (loop_end = the frame count: every SE bank's looped sample, bgm_000's) read one frame
## past the buffer, garbage on the desktop and a fault on Android, where scudo puts a guard page right after a large buffer
## (regression: the phone's bout died in the AudioTrack thread).  Sealed, the data ends at the frame at loop_end, which holds
## the frame at loop_begin: the mixer reads within the data and plays loop_begin .. loop_end - 1 over and over.  The frames after
## the loop, never played, go (a frame of the loop's start written over them in the middle of the data would be a spike that
## QOA encodes badly); a loop with no frame to begin on plays once.  PCM only (8 / 16 bits, mono or stereo).
static func seal_loop(st: AudioStreamWAV) -> void:
	if st == null or st.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		return
	if st.format != AudioStreamWAV.FORMAT_16_BITS and st.format != AudioStreamWAV.FORMAT_8_BITS:
		return
	var size := (2 if st.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if st.stereo else 1)
	var data := st.data
	var frames := data.size() / size
	var begin := st.loop_begin
	var end := mini(st.loop_end, frames)
	if st.loop_mode != AudioStreamWAV.LOOP_FORWARD or begin < 0 or end <= begin:
		push_warning("AudioFile: loop %d..%d (mode %d) on %d frames does not play: played once" % [
				st.loop_begin, st.loop_end, st.loop_mode, frames])
		st.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return
	var sealed := data.slice(0, end * size)
	sealed.append_array(data.slice(begin * size, (begin + 1) * size))
	st.data = sealed
	st.loop_end = end


## The export's copy of the WAV file `path`: QOA (about a fifth of the 16-bit PCM) of `read_wav`'s sealed data, its loop the
## one `read_wav` gives (the QOA stream's data holds no sample count to take the loop's end from).  Null when the file does not
## read.
static func compressed(path: String) -> AudioStreamWAV:
	var pcm := read_wav(path)
	if pcm == null:
		return null
	if pcm.format != AudioStreamWAV.FORMAT_16_BITS:
		push_error("AudioFile: %s is not 16-bit PCM" % path)
		return null
	var st := AudioStreamWAV.load_from_buffer(wav_bytes(pcm), QOA)
	if st == null:
		return null
	st.loop_mode = pcm.loop_mode
	st.loop_begin = pcm.loop_begin
	st.loop_end = pcm.loop_end
	return st


## The 16-bit PCM stream `st` as a WAV file's bytes (no smpl chunk: the loop stays on the stream).
static func wav_bytes(st: AudioStreamWAV) -> PackedByteArray:
	var channels := 2 if st.stereo else 1
	var data := st.data
	var head := PackedByteArray()
	head.resize(44)
	head.encode_u32(0, 0x46464952)                 # "RIFF"
	head.encode_u32(4, 36 + data.size())
	head.encode_u32(8, 0x45564157)                 # "WAVE"
	head.encode_u32(12, 0x20746d66)                # "fmt "
	head.encode_u32(16, 16)
	head.encode_u16(20, 1)                         # PCM
	head.encode_u16(22, channels)
	head.encode_u32(24, st.mix_rate)
	head.encode_u32(28, st.mix_rate * 2 * channels)
	head.encode_u16(32, 2 * channels)
	head.encode_u16(34, 16)
	head.encode_u32(36, 0x61746164)                # "data"
	head.encode_u32(40, data.size())
	return head + data
