class_name HallRoom
extends AudioStreamPlayer
## The reverb of the voices that ask for it (VoiceRoom's bus HALL): what the bus plays goes through HallReverb on a thread of its own
## and out of this player, one for the whole program, at the gain of the bus 1's level (VoiceMix.effect_gain).  The way there and
## back takes time (the driver mixes whole chunks, the thread looks for them every POLL), and the reverb's first echo comes only
## 41 ms after its sound: HallReverb gives its echoes LEAD early and the player holds them back as long, so they sound when the
## SPU2's do.
## It sleeps while no such voice sounds and the last tail is over; an underrun starts it afresh with MORE held back, the echoes
## that much late, for a driver whose chunks are longer than LEAD leaves room for.
## A movie's sound (--write-movie) is mixed frame by frame between the program's frames, on the Dummy driver: the reverb then works
## in `_process`, without the thread.

const BUS := "VoiceHall"
const LEAD := 0.040                       # s: below HallReverb.FIRST_ECHO
const PREROLL := 128                      # frames a playback resamples ahead of the first pushed ones (AudioStreamPlaybackResampled)
const LOOKAHEAD := 64                     # mixed frames the server holds every playback back (AudioServer LOOKAHEAD_BUFFER_SIZE)
const POLL := 1500                        # us between the thread's looks at the bus
const LEAST := 128                        # frames worth a block
const MORE := 0.01                        # s
const HELD := 0.25                        # s: what the capture and the player can hold
const DUMMY := "Dummy"                    # the driver nobody hears (headless), but for a movie
const MOVIE := &"movie"                   # the feature of a program that writes one
const SILENT_DB := -80.0

static var _one: HallRoom = null

var restarts := 0                         # after underruns
var _held := LEAD                         # s the player holds a frame back
var _capture: AudioEffectCapture
var _reverb: HallReverb
var _step := 1                            # mixed frames in one of the reverb's, on a device of 96 kHz and more
var _playback: AudioStreamGeneratorPlayback
var _lost := 0                            # frames the capture had dropped before
var _thread := Thread.new()
var _wake := Semaphore.new()
var _busy := Mutex.new()                  # one block's work, against a fresh start
var _quit := false
var _asked := false                       # a voice of the bus sounded before the player stood in the tree
var _on := false                          # the thread's: a playback to fill
var _over := false                        # the thread's word: the tail is over
var _late := false                        # and: the player ran dry
var _quiet := 0                           # the reverb's frames since the bus was last heard or a voice asked for it


## The bus of the voices with reverb, made at the first use with the player of their echoes, and that player awake.
static func bus() -> StringName:
	_make_bus()
	if heard():
		_room().wake()
	return BUS


## Whether anybody gets to hear the mix.
static func heard() -> bool:
	return AudioServer.get_driver_name() != DUMMY or OS.has_feature(MOVIE)


static func _make_bus() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		var k := AudioServer.bus_count
		AudioServer.add_bus(k)
		AudioServer.set_bus_name(k, BUS)
		AudioServer.set_bus_send(k, &"Master")


## The one player, put under the tree's root at the end of the frame that first asks for it.
static func _room() -> HallRoom:
	if not is_instance_valid(_one):
		_one = HallRoom.new()
		_one.set_level(VoiceMix.effect_gain(SoundBus.WORDS[SoundBus.REVERB]))
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_one)
	return _one


## The reverb's gain, every frame of a host.
static func set_reverb(level: float) -> void:
	if heard():
		_room().set_level(level)


func set_level(level: float) -> void:
	volume_db = linear_to_db(level) if level > 0.0 else SILENT_DB


func _init() -> void:
	name = "HallRoom"
	process_mode = Node.PROCESS_MODE_ALWAYS
	var mixed := AudioServer.get_mix_rate()
	_step = maxi(roundi(mixed / (2.0 * HallReverb.RATE)), 1)
	_reverb = HallReverb.new(mixed / _step, LEAD)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
	gen.mix_rate = 2.0 * _reverb.rate
	gen.buffer_length = HELD
	stream = gen
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = HELD


func _enter_tree() -> void:
	_make_bus()
	AudioServer.add_bus_effect(AudioServer.get_bus_index(BUS), _capture)
	_quit = false
	if not OS.has_feature(MOVIE):
		_thread.start(_work)
	if _asked:
		_begin()


func _exit_tree() -> void:
	_quit = true
	_wake.post()
	if _thread.is_started():
		_thread.wait_to_finish()
	stop()
	var k := AudioServer.get_bus_index(BUS)
	for i in AudioServer.get_bus_effect_count(k):
		if AudioServer.get_bus_effect(k, i) == _capture:
			AudioServer.remove_bus_effect(k, i)
			break


## The player filled from now on, if it is not: a voice of the bus starts.
func wake() -> void:
	_busy.lock()                              # a block under way has its say about the tail first
	_quiet = 0
	_over = false
	_busy.unlock()
	_asked = true
	if not _on and is_inside_tree():
		_begin()


## The capture and the playback begin with the same chunk of the mix: a frame of the bus is pushed LEAD after its own place.
func _begin() -> void:
	_busy.lock()
	_reverb.clear()
	AudioServer.lock()
	play()
	_playback = get_stream_playback()
	var ahead := PackedVector2Array()
	ahead.resize(roundi(_held * 2.0 * _reverb.rate) - PREROLL - LOOKAHEAD / _step)
	_playback.push_buffer(ahead)
	_capture.clear_buffer()
	_lost = _capture.get_discarded_frames()
	AudioServer.unlock()
	_late = false
	_asked = false
	_on = true
	_busy.unlock()
	_wake.post()


func _process(_delta: float) -> void:
	if _on and not _thread.is_started() and _capture.get_frames_available() >= 2 * _step:
		_block()
	if _on and _late:
		_on = false
		restarts += 1
		_held = minf(_held + MORE, HELD / 2.0)
		stop()
		_begin()
	elif _on and _over:
		_on = false
		stop()


# --- the thread -------------------------------------------------------------------------------------------------------------------

func _work() -> void:
	while not _quit:
		if not _on or _late or _over:
			if _on:
				OS.delay_usec(POLL)               # the main thread's turn
			else:
				_wake.wait()
			continue
		if _capture.get_frames_available() < LEAST * _step:
			OS.delay_usec(POLL)
			continue
		_block()


## What the bus has played since the last block, through the reverb and to the player.
func _block() -> void:
	_busy.lock()
	var ready := _capture.get_frames_available() / (2 * _step) * 2
	var dry := _capture.get_buffer(ready * _step)
	_quiet = _quiet + ready if dry.count(Vector2.ZERO) == dry.size() else 0
	_playback.push_buffer(_reverb.process(thin(dry, _step)))
	if _playback.get_skips() > 0 or _capture.get_discarded_frames() > _lost:
		_late = true
	elif _quiet > HallReverb.TAIL * 2.0 * _reverb.rate:
		_over = true
	_busy.unlock()


## Every `step` frames as one: their mean.
static func thin(frames: PackedVector2Array, step: int) -> PackedVector2Array:
	if step == 1:
		return frames
	var out := PackedVector2Array()
	out.resize(frames.size() / step)
	if step == 2:
		for i in out.size():
			out[i] = (frames[2 * i] + frames[2 * i + 1]) * 0.5
		return out
	for i in out.size():
		var sum := Vector2.ZERO
		for k in step:
			sum += frames[step * i + k]
		out[i] = sum / step
	return out
