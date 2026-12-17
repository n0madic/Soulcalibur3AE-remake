class_name BgmPlayer
extends AudioStreamPlayer
## The BGM's stream channel (Bgm, docs/05 5.1): `sync` after a frame's code plays what the Bgm object asks for.  A new start
## (Bgm.serial) plays its file from the beginning once the stream is prepared (Bgm.status PLAYING), a stop stops it, and every frame the player takes the level (Bgm.out_vol: 0.1
## dB); a file that ran out (no loop: the jingle, the stream 0x17c, the victory jingles) or is missing ends the stream
## (Bgm.finished; a missing file as the stream's error status, not busy [L]).  The files: `audio_dir`'s bgm_NNN.wav (the bgm.afs
## index) and JINGLE_WAV (convert.py --audio), loaded at the start (the stream's preparing frames are Bgm's); the bgm_NNN.wav loops
## come from their smpl chunk (`AudioFile.read_wav`; an export's QOA copies, `AudioFile.load_stream`).  Without the sound (`enabled` off: --sound=off or no converted banks) no file plays and every start
## ends at once, as a missing file (regression: the stream stayed busy, so the load's stream case waited for the counter's 0x13e).
## The viewer keeps one for a stand-alone bout's Bgm, the arcade one for the game's (GameFlow.bgm).

const JINGLE_WAV := "jingle.wav"           # convert.py --audio: a2 slot 5 chunk 11 (Bgm.JINGLE)

var started := false                       # the current start's file plays (the stream reached PLAYING)
var audio_dir := "res://assets/audio/"
var enabled := true
var serial := 0                            # the Bgm.serial whose start the player last took
static var warned := false                 # one warning about a missing BGM file a run


## The player after a frame of `g`.
func sync(g: Bgm) -> void:
	if g.serial != serial:
		serial = g.serial
		started = false
		stop()
		stream = stream_of(g.file) if enabled else null
		if stream == null:
			g.finished()
	if stream == null:
		return
	volume_db = g.out_vol() / 10.0
	if g.status == Bgm.STOPPED and playing:
		stop()
	elif g.status == Bgm.PLAYING and not started:
		started = true
		play()
	elif g.status == Bgm.PLAYING and not playing:
		g.finished()


## The BGM file `file` (Bgm.file) of `audio_dir`, null when missing (one warning a run).
func stream_of(file: int) -> AudioStreamWAV:
	var path := audio_dir + (JINGLE_WAV if file == Bgm.JINGLE_FILE else "bgm_%03d.wav" % file)
	if file == Bgm.NONE or not AudioFile.exists(path):
		if not warned:
			warned = true
			push_warning("BGM: no %s (convert.py --audio); the music stays silent" % path)
		return null
	return AudioFile.load_stream(path)
