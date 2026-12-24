class_name VoiceRoom
extends Node
## Plays the voices VoiceMix lets through at their two channel gains, and the streamed lines (ADX) on channels of their own
## (docs/05-rendering-audio-ui.md 5.1 "The voices").  Each voice is an AudioStreamPlayer2D in a view of the room's own, whose
## panning is linear in the place across it, unfiltered: any pair of gains is a place and a level.  A voice behind the listener
## has one channel inverted, which no player does: it plays a two-channel copy of its sample (SoundSE.behind); a loop that moves
## plays the four sign pairs side by side and hears one (SoundSE.moving).
## The reverb: the entries that ask for it (`fx`) play into the SPU2's effect of the bus 1, the library's Hall preset at the
## bus's volume; here Godot's reverb on the bus HALL, fitted to the preset's response (REVERB) [the level and the decay follow the
## preset's coefficients, the echoes are not its own].

const HALL := "VoiceHall"
## Godot's reverb against the Hall preset (libsd.irx's table through the SPU2's network): both fall by 30 dB in 1.1 s and by 60 in
## 1.9 .. 2.0; at HALL_LEVEL the spectra agree within 1 dB from 125 Hz to 8 kHz.  The preset's first echo comes after 41 ms, here
## after 25; both channels are apart in both.
const REVERB := {room_size = 0.78, damping = 1.0, spread = 1.0, hipass = 0.0, predelay_msec = 40.0, predelay_feedback = 0.0, dry = 1.0}
const HALL_LEVEL := 0.343
const VIEW := 2                           # the view's pixels a side
const SILENT := 1e-5
const SILENT_DB := -100.0
const STREAM_CENTRE := 180.0 / 255.0      # a one-channel ADX stream at the centre (cri_adxi.irx's pan table), each channel
const ENDLESS := 1e9

var buses: SoundBus = null                # the host's (Bgm.buses); without: every bus at 1.0 and voices of the room's own
var apart := false                        # voices of its own beside the buses' (the pause menu's, while the game stands)
var _own := VoiceMix.new()
var _ticks := 0.0                         # of `_own`: the part of a game frame since its last
var _view: SubViewport
var _players: Array[AudioStreamPlayer2D] = []
var _heard := {}                          # player -> VoiceMix.Voice
var _fades := {}                          # player -> [s left, s in all, its volume_db]
var _channels := {}                       # name -> player of a streamed line


func _init() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(VIEW, VIEW)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.audio_listener_enable_2d = true
	add_child(_view)


func _exit_tree() -> void:
	mix().forget(self)
	_own.forget(self)
	_heard.clear()
	_fades.clear()


## The voices the room's key-ons share: the buses' (every room on the game's Bgm), else its own.
func mix() -> VoiceMix:
	return buses.mix if buses and not apart else _own


## Keys `req` (SoundSE's request) on: the handle, whose `accepted` tells whether it sounds or waits to.
func key_on(req: Dictionary) -> VoiceMix.Voice:
	return mix().request(req, self)


## VoiceMix's voice starts.
func play(v: VoiceMix.Voice) -> void:
	var p := _take()
	if v.req.get("moving", false):
		p.stream = SoundSE.moving(v.req)
	else:
		p.stream = SoundSE.behind(v.req) if VoiceMix.wrap_pan(v.pan) < 0 else v.req.get("stream")
	p.pitch_scale = v.pitch
	p.bus = _hall() if int(v.req.get("own", {}).get("fx", 127)) > 0 else &"Master"
	v.player = p
	_heard[p] = v
	_place(p, v)
	p.play()


## VoiceMix's voice ends: at once when another takes its place (`cut`), else over the entry's release.
func stop(v: VoiceMix.Voice, cut: bool) -> void:
	var p := v.player
	v.player = null
	if p == null or not is_instance_valid(p) or _heard.get(p) != v:
		return
	_heard.erase(p)
	var release := 0.0 if cut else float(v.req.get("own", {}).get("release", SoundSE.RELEASE)) / 1000.0
	if release <= 0.0 or not p.playing:
		p.stop()
	else:
		_fades[p] = [release, release, p.volume_db]


## Every sound of the room cut, the streamed lines too.
func silence() -> void:
	mix().forget(self)
	for p in _players + _channels.values():
		p.stop()
	_heard.clear()
	_fades.clear()


func _take() -> AudioStreamPlayer2D:
	for p in _players:
		if not p.playing and not _fades.has(p):
			_heard.erase(p)
			return p
	var p := _new_player()
	_players.append(p)
	return p


func _new_player() -> AudioStreamPlayer2D:
	var p := AudioStreamPlayer2D.new()
	p.attenuation = 0.0                                   # no fall with the distance: the place is the pan alone
	p.max_distance = ENDLESS
	p.panning_strength = 1.0 / float(ProjectSettings.get_setting("audio/general/2d_panning_strength", 0.5))
	p.area_mask = 0
	_view.add_child(p)
	return p


## The player's place and level for the channel gains `l`, `r` (>= 0): its panning gives the right channel the share x / VIEW
## off the middle + 1/2 of the level, the left one the rest.
static func _set_gains(p: AudioStreamPlayer2D, l: float, r: float) -> void:
	var sum := l + r
	p.volume_db = linear_to_db(sum) if sum > SILENT else SILENT_DB
	if sum > SILENT:
		p.position = Vector2(VIEW * (2.0 * (r / sum - 0.5) + 0.5), VIEW * 0.5)


## The channel gains a player is set to.
static func gains_of(p: AudioStreamPlayer2D) -> Vector2:
	var sum := db_to_linear(p.volume_db) if p.volume_db > SILENT_DB else 0.0
	var right := (p.position.x / VIEW - 0.5) * 0.5 + 0.5
	return Vector2(1.0 - right, right) * sum


func _place(p: AudioStreamPlayer2D, v: VoiceMix.Voice) -> void:
	var g := v.gains(buses)
	_set_gains(p, absf(g.x), absf(g.y))
	var all := p.stream as AudioStreamSynchronized
	if all:
		var on := (1 if g.x < 0.0 else 0) + (2 if g.y < 0.0 else 0)
		for k in all.stream_count:
			all.set_sync_stream_volume(k, 0.0 if k == on else SILENT_DB)


## The playing voices at their buses' level now, and the reverb at its bus's: once a frame.
func follow() -> void:
	for p: AudioStreamPlayer2D in _heard.keys():
		if p.playing:
			_place(p, _heard[p])
		else:
			_heard.erase(p)
	if buses:
		set_reverb(buses.vol[SoundBus.REVERB])


func _process(delta: float) -> void:
	follow()
	if mix() == _own:                                      # no SoundBus.frame steps them
		_ticks += delta * VoiceMix.FRAME_RATE
		while _ticks >= 1.0:
			_ticks -= 1.0
			_own.frame()
	for p: AudioStreamPlayer2D in _fades.keys():
		var f: Array = _fades[p]
		f[0] = float(f[0]) - delta
		if f[0] <= 0.0 or not p.playing:
			p.stop()
			_fades.erase(p)
		else:
			p.volume_db = float(f[2]) + linear_to_db(float(f[0]) / float(f[1]))


## The voices that sound the sample `stream` (null: any).
func sounding(stream: AudioStream = null) -> Array[VoiceMix.Voice]:
	var out: Array[VoiceMix.Voice] = []
	for v in mix().voices:
		if v.room == self and (stream == null or v.req.get("stream") == stream):
			out.append(v)
	return out


# --- the streamed lines ---------------------------------------------------------------------------------------------------------

## A voice.afs line on the channel `name` (a new one cuts the old) at CRI's output volume `vol` in 0.1 dB, on no bus and
## without reverb, centred: STREAM_CENTRE each channel.
func stream(name: String, st: AudioStream, vol := 0) -> AudioStreamPlayer2D:
	var p := channel(name)
	p.stream = st
	var g := db_to_linear(vol / 10.0) * STREAM_CENTRE
	_set_gains(p, g, g)
	p.play()
	return p


func channel(name: String) -> AudioStreamPlayer2D:
	if not _channels.has(name):
		_channels[name] = _new_player()
	return _channels[name]


func streaming(name: String) -> bool:
	return _channels.has(name) and (_channels[name] as AudioStreamPlayer2D).playing


func stop_stream(name: String) -> void:
	if _channels.has(name):
		(_channels[name] as AudioStreamPlayer2D).stop()


# --- the reverb -------------------------------------------------------------------------------------------------------------------

## The audio bus of the voices with reverb, made at the first use.
static func _hall() -> StringName:
	if AudioServer.get_bus_index(HALL) < 0:
		var k := AudioServer.bus_count
		AudioServer.add_bus(k)
		AudioServer.set_bus_name(k, HALL)
		AudioServer.set_bus_send(k, &"Master")
		var fx := AudioEffectReverb.new()
		for key: String in REVERB:
			fx.set(key, REVERB[key])
		fx.wet = SoundBus.WORDS[SoundBus.REVERB] * HALL_LEVEL
		AudioServer.add_bus_effect(k, fx)
	return HALL


## The bus 1's volume on the reverb.
static func set_reverb(level: float) -> void:
	var k := AudioServer.get_bus_index(HALL)
	if k < 0:
		return
	var fx := AudioServer.get_bus_effect(k, 0) as AudioEffectReverb
	var wet := level * HALL_LEVEL
	if not is_equal_approx(fx.wet, wet):
		fx.wet = wet
