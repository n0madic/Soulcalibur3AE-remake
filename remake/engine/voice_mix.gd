class_name VoiceMix
extends RefCounted
## The sound engine's 48 voices (B03 addresses; docs/05-rendering-audio-ui.md 5.1 "The voices") [C code]: which key-ons sound,
## at what level, pan and pitch, and what they cut.  It holds no player: a VoiceRoom plays what it lets through.
## * A request (FUN_00274f08, SoundSE's dictionaries: `stream`, `own` the bank entry's fields of tools/se_export.py, `volume`, `pan`,
##   `pitch`, `group`, `delay` in frames) with a delay waits as a task asleep (`waiting`), which the stops drop (FUN_00275668).
##   The task is made as a sibling of the running one at the priority 1, so before it in the tree: it is first visited a frame later,
##   and the sound starts in the frame F + delay + 1 of a request in F (`early`: the running task's own priority is not above 1, the
##   voice sequences' task: F + delay).
## * A bank whose samples stay in the EE's or the IOP's memory (`copy`: COPY_BANK, bank 0's sub-banks 4 .. 7, FUN_00274660;
##   COPY_LINE, a side's second voice bank, sc3_se_keyon_iop) copies the sample to the SPU2 first: five frames, three for a line,
##   whose group stops as the copy starts.  One copy runs at a time, COPY_BUSY frames; a request it meets waits asleep for its end.
## * The key-on (FUN_00359420, FUN_00355390): an entry's own `delay` in ms waits in the engine's queue, 16 ms a frame
##   (FUN_0035c130); the entry sounds in `prob` percent of the cases and inside its window of request volumes (`vmin`, `vmax`);
##   the voice group takes POLYPHONY voices (the nuSound text at 0x4d5293; a group without a line there is silent) and all of
##   them 48: a full group gives up its voice of the lowest priority, the oldest of equal ones, unless that is above the new
##   one's, which then stays silent (FUN_00354d08).
## * The level is (`level` + a random part) / 127 x the request's volume x the buses (SoundBus.gain); the pan word the entry's
##   less 64 off the centre plus the request's (`channels`); the pitch 2 ^ ((the entry's cents + the request's) / 1200).  The random parts come
##   from the engine's own shift register (`rand`, FUN_00358480).
## * The game's output is surround (mode 2 of FUN_0035a890): an entry without KIND_DIRECT (the stages' loops, steps and falls among
##   them) takes its pan word through FUN_00358870's bends (`surround_pan`): the sides sound from behind, the middle third fills the front.
## * A sounding voice's channels go to a new level by STEP a frame at most (FUN_00355758; `Voice.follow`).
## * An entry's `fx` of FX_WHOLE plays it through the reverb; less keys on a second voice there, at that share of the level.
## * After an entry its partner (`link`) keys on with the same volume, pan and pitch in its own group: always (`mode` 0), only
##   when this one sounded (2) or only when it did not (3) (FUN_0035c4a0).
## The frames from a request to its key-on equal the game's on two captures (tools/sound_capture.py voices); the level, the pan and
## both channels' words equal those of the voices that sound in 145 save states (tools/spu_state.py), but for a bus on the move [C state].

enum { DROPPED, WAITING, QUEUED, LIVE, OVER }

const VOICES := 48
const POLYPHONY := {0: 48, 1: 5, 2: 5, 3: 7, 4: 7, 5: 1, 6: 1, 10: 1, 29: 4, 30: 1, 31: 16}
const LOOPS := 31                         # the group of the stage's loop voices
const ALL_STOP := [1, 2, 3, 4, 5, 6, 10, LOOPS]   # FUN_0027c708
const FRAME_MS := 16                      # FUN_0035c130's step: dt x 1000 cut to an integer
const FRAME_RATE := 59.94
const QUEUE := 64
const SLEEPERS := 16                      # FUN_00275628: the requests that wait at once at most
const COPY_BANK := 4                      # a request's `copy`: the frames FUN_00274660's task sleeps ...
const COPY_LINE := 2                      # ... and sc3_se_keyon_iop's
const COPY_BUSY := 5                      # frames from the start of a copy to the next one's, at the earliest [C capture]
const FX_WHOLE := 127                     # an entry's `fx`: the voice itself plays through the reverb; 0 it does not
const LINKS := 16                         # FUN_0035c4a0: a chain keys on 15 partners at once at most
const CENTS := 3986.314                   # FUN_00274f08: 1200 / log10(2)
const PAN_CENTRE := 64
const PAN_STEPS := 126.0
const PAN_TOP := 16383.0
const STEP := 528                         # of PAN_TOP a frame (DAT_004e496c, FUN_00356988: 0x8000 / the frames in a second)
const KIND := 12                          # most entries' `kind`
const KIND_DIRECT := 8                    # its bit: the pan word as it is
const FX_TOP := 32767.0                   # the SPU2's effect volume
const CURVE_TOP := 255.0
const FLAG_CENTS := 1                     # the random cents / level take either sign
const FLAG_LEVEL := 2


## One key-on: a handle on the voice and, by `chain`, on its partners.
class Voice:
	extends RefCounted
	var state := DROPPED
	var req := {}
	var room: Node = null                 # its VoiceRoom
	var player: AudioStreamPlayer2D = null
	var frames := 0                       # WAITING: frames before the key-on, or before the copy it needs may start
	var copy := 0                         # ... COPY_BANK / COPY_LINE until its copy starts
	var ms := 0                           # QUEUED: ms before it
	var chain := 0                        # the key-on's serial, its partners' too: the lower the older
	var group := 0
	var prio := 0
	var bus := -1
	var level := 1.0                      # the entry's
	var volume := 1.0                     # the request's
	var wet := false                      # it plays through the reverb ...
	var send := 1.0                       # ... at this share of its level
	var entry_pan := PAN_CENTRE
	var pan := PAN_CENTRE                 # the pan word, not wrapped
	var flip := false                     # both channels inverted (FUN_003581d8)
	var direct := true                    # the pan word goes without the surround's bends
	var words := Vector2i.ZERO            # the channels' words now, 0 .. PAN_TOP, signed
	var at := 0                           # ... in this frame of the mix's
	var pitch := 1.0
	var left := INF                       # LIVE: frames before its sample ends

	## The key-on went out: it sounds, or waits to.
	func accepted() -> bool:
		return state != DROPPED

	## The live voice moved (the stage's loops, FUN_002793a0): the request's volume and pan anew.
	func move(to_volume: float, to_pan: int) -> void:
		volume = to_volume
		var was := pan
		pan = entry_pan + to_pan
		if VoiceMix.crosses(pan, was):
			flip = not flip

	## The pan word its channels take.
	func heard_pan() -> int:
		return pan if direct else VoiceMix.surround_pan(pan)

	## The signed gains its channels go to, 1.0 the SPU2's top.
	func gains(buses: SoundBus) -> Vector2:
		var g := VoiceMix.channels(level * volume * send * (buses.gain(bus) if buses else 1.0), heard_pan())
		return -g if flip else g

	## The gains they have in the mix's frame `now`: the first ones at once, then STEP a frame nearer to `gains`.
	func follow(buses: SoundBus, now: int, first := false) -> Vector2:
		var g := gains(buses) * PAN_TOP
		var to := Vector2i(int(g.x), int(g.y))
		var most := STEP * (now - at)
		words = to if first else words + (to - words).clampi(-most, most)
		at = now
		return Vector2(words) / PAN_TOP


static var curve := PackedByteArray()     # the effect volumes' table by level (`effect_gain`): SoundSE reads it

var voices: Array[Voice] = []             # the live ones
var waiting: Array[Voice] = []
var queue: Array[Voice] = []
var _lfsr := 1
var _serial := 0
var _now := 0                             # frames run
var _copied := 0                          # the frame a new copy may start in


## FUN_00358480: the engine's 15-bit shift register.
func rand() -> int:
	_lfsr = ((_lfsr >> 1) | (_lfsr & 1) << 14) ^ (_lfsr & 1) << 7
	return _lfsr


## FUN_00358a30 / FUN_003585a8: 0 .. n - 1, either sign when `signed`; no draw for n = 0.
func _spread(n: int, signed: bool) -> int:
	if n == 0:
		return 0
	var r := rand() % n
	if signed and rand() & 1 == 0:
		return -r
	return r


## FUN_00358b80: a pan word in -127 .. 127 (below 0 behind).
static func wrap_pan(p: int) -> int:
	var v := p % 255
	if v > 127:
		return v - 254
	return v + 254 if v < -127 else v


## FUN_003580c0's table 0x4af318: the sine of a quarter turn in 126 steps, the middle value twice.
static func _sine(i: int) -> float:
	return int(PAN_TOP * sin(PI * 0.5 * float(i if i < PAN_CENTRE else i - 1) / PAN_STEPS)) / PAN_TOP


## FUN_003586c8: the left and right gains of a voice at `volume` and the pan word `pan`: 0 left, 64 the centre at -3 dB a
## channel, 127 right; behind (below 0) the left channel is inverted.  Each is held to the SPU2's top on its own.
static func channels(volume: float, pan: int) -> Vector2:
	var p := wrap_pan(pan)
	var l := _sine(127 - absi(p)) * (-1.0 if p < 0 else 1.0)
	return Vector2(clampf(l * volume, -1.0, 1.0), clampf(_sine(absi(p)) * volume, -1.0, 1.0))


## FUN_00358870: the pan word of a surround entry, bent between five places: the middle (42 .. 85) is stretched over the whole
## front, the front's sides and the back take the rest behind.
static func surround_pan(pan: int) -> int:
	var p := wrap_pan(pan)
	var b := [85, 141, 127, 168]                          # from, to; their new places
	if p >= -14 and p < 42:
		b = [-14, 42, -41, 0]
	elif p >= 42 and p < 86:
		b = [42, 85, 0, 127]
	elif p >= -113 and p < -13:
		b = [-113, -14, -86, -41]
	elif p < 0:
		p += 254
	p = ((b[3] - b[2]) * p + b[1] * b[2] - b[0] * b[3]) / (b[1] - b[0])
	return p - 254 if p > 127 else p


## FUN_003561f8 -> FUN_00358788: the gain of the reverb's output for the bus 1's `level`: the volume table's byte (a2/0005 chunk 13,
## `curve` [C state: the effect volume registers of 145 save states]) at the centre, -3 dB a channel; silent without the table.
static func effect_gain(level: float) -> float:
	if curve.size() <= int(CURVE_TOP):
		return 0.0
	var v := curve[int(maxf(level, 0.0) * CURVE_TOP)] / CURVE_TOP if level <= 1.0 else level
	return minf(int(int(_sine(PAN_CENTRE) * PAN_TOP) * FX_TOP * v / PAN_TOP), FX_TOP) / FX_TOP


## FUN_003581d8: a moving pan went between the front and the back past the left side, where the left channel alone sounds: both
## channels are inverted so it goes on without a step.
static func crosses(pan: int, was: int) -> bool:
	var a := wrap_pan(pan)
	var b := wrap_pan(was)
	if b >= 0 and b < 64:
		return a < 0 and a > -64
	return b < 0 and b > -64 and a >= 0 and a < 64


## FUN_00274f08: the key-on of `req` for `room` (a VoiceRoom), asked for after the frame's `frame`.
func request(req: Dictionary, room: Node) -> Voice:
	var v := Voice.new()
	v.req = req
	v.room = room
	v.copy = int(req.get("copy", 0))
	v.frames = int(req.get("delay", 0))
	if v.frames == 0 and v.copy != 0 and _now < _copied:
		v.frames = 1
	if v.frames == 0 and v.copy == 0:
		_key(v)
	elif waiting.size() < SLEEPERS:
		v.state = WAITING
		waiting.append(v)
		if v.frames == 0:
			_copy(v, req.get("early", false))
		elif not req.get("early", false):
			v.frames += 1
	return v


## FUN_00274660 / sc3_se_keyon_iop: the copy of `v`'s sample starts and the frames to the key-on count.  `early`: the copy's task is
## visited in this frame already.  A bank's sound then finds its copy still on the way in the fourth frame, so it takes five either way.
func _copy(v: Voice, early: bool) -> void:
	v.frames = COPY_BUSY if v.copy == COPY_BANK else (COPY_LINE if early else COPY_LINE + 1)
	if v.copy == COPY_LINE:
		stop_groups([_group(v.req)])
	v.copy = 0
	_copied = _now + COPY_BUSY


## FUN_00353370 -> FUN_00359420 with a new serial, then the request's `then` (FUN_002736c0: a line's lip sync), sounding or not.
func _key(v: Voice) -> void:
	_serial += 1
	v.chain = _serial
	v.ms = int(_own(v.req).get("delay", 0))
	_chain(v, 0)
	var then: Variant = v.req.get("then")
	if then is Callable and (then as Callable).is_valid():
		(then as Callable).call()


## FUN_00359420 past the serial: into the queue while `ms` is left, else the voice and its partner.
func _chain(v: Voice, depth: int) -> void:
	if v.ms != 0:
		v.ms -= FRAME_MS                                   # the engine's step comes after the frame's requests (sc3_sound_frame)
		if v.ms > 0:
			if queue.size() < QUEUE:
				v.state = QUEUED
				queue.append(v)
			return
		v.ms = 0
	var own := _own(v.req)
	var fx := int(own.get("fx", FX_WHOLE))
	v.wet = fx == FX_WHOLE
	var on := _sound(v)
	if on and fx > 0 and fx < FX_WHOLE:                   # a second voice of the same request into the reverb
		var w := Voice.new()
		w.req = v.req
		w.room = v.room
		w.chain = v.chain
		w.wet = true
		w.send = fx / float(FX_WHOLE)
		_sound(w)
	var link := int(own.get("link", -1))
	var mode := int(own.get("mode", 0))
	if link < 0 or depth + 1 >= LINKS or not v.req.has("se") or not (mode == 0 or (mode == 2 and on) or (mode == 3 and not on)):
		return
	var next: Dictionary = (v.req.se as SoundSE).partner(v.req, link)
	if next.is_empty():
		return
	var p := Voice.new()
	p.req = next
	p.room = v.room
	p.chain = v.chain
	p.ms = int(_own(next).get("delay", 0)) - int(own.get("delay", 0))
	_chain(p, depth + 1)


## FUN_00355390: whether the voice sounds; it then plays.
func _sound(v: Voice) -> bool:
	v.state = DROPPED
	var own := _own(v.req)
	v.volume = float(v.req.get("volume", 1.0))
	if int(own.get("prob", 100)) <= rand() % 100:
		return false
	var top := float(own.get("vmax", 1.0))
	if not (v.volume > 1.0 and top >= 1.0) and ((top < 1.0 and top <= v.volume) or v.volume < float(own.get("vmin", 0.0))):
		return false
	v.group = _group(v.req)
	v.prio = int(own.get("prio", 80))
	if not _allocate(v.group, v.prio):
		return false
	var flags := int(own.get("flags", 0))
	v.level = clampf((int(own.get("level", 127)) + _spread(int(own.get("rlevel", 0)), flags & FLAG_LEVEL != 0)) / 127.0, 0.0, 1.0)
	v.entry_pan = int(own.get("pan", PAN_CENTRE)) + _spread(int(own.get("rpan", 0)), true)
	var cents := int(own.get("cents", 0)) + _spread(int(own.get("rcents", 0)), flags & FLAG_CENTS != 0)
	v.pan = v.entry_pan + int(v.req.get("pan", 0))
	v.pitch = pow(2.0, (cents + request_cents(float(v.req.get("pitch", 1.0)))) / 1200.0)
	v.bus = int(v.req.get("bus", -1))
	v.direct = int(own.get("kind", KIND)) & KIND_DIRECT != 0
	v.left = _frames(v.req.get("stream"), v.pitch)
	v.state = LIVE
	voices.append(v)
	if is_instance_valid(v.room):
		v.room.play(v)
	return true


## The request's pitch in whole cents (FUN_00274f08).
static func request_cents(pitch: float) -> int:
	return int(log(pitch) / log(10.0) * CENTS) if pitch > 0.0 else 0


## The game frames a one-shot sample lasts at `pitch`; a loop's never end.
static func _frames(stream: Variant, pitch: float) -> float:
	var st := stream as AudioStreamWAV
	if st == null:
		return 0.0
	return INF if st.loop_mode != AudioStreamWAV.LOOP_DISABLED else st.get_length() / pitch * FRAME_RATE


static func _own(req: Dictionary) -> Dictionary:
	return req.get("own", {})


## The request's group, else its entry's (a request with 0xffff), else 0.
static func _group(req: Dictionary) -> int:
	var g := int(req.get("group", -1))
	return g if g >= 0 else maxi(int(req.get("entry_group", 0)), 0)


## FUN_00354d08: room for a voice of `group` at the priority `prio`, a voice cut for it if need be; false: none.
func _allocate(group: int, prio: int) -> bool:
	var most := int(POLYPHONY.get(group, 0))
	if most <= 0:
		return false
	var rivals := voices.filter(func(v: Voice) -> bool: return v.group == group)
	if rivals.size() < most:
		if voices.size() < VOICES:
			return true
		rivals = voices
	var victim: Voice = null
	for v: Voice in rivals:
		if victim == null or v.prio < victim.prio or (v.prio == victim.prio and v.chain < victim.chain):
			victim = v
	if victim.prio > prio:
		return false
	_end(victim, true)
	return true


## `v` gives its voice back: its player cut, or left to its release.
func _end(v: Voice, cut: bool) -> void:
	v.state = OVER
	voices.erase(v)
	if is_instance_valid(v.room):
		v.room.stop(v, cut)


## FUN_00359618: the handle's voices and its partners' stopped, waiting ones dropped.
func stop(v: Voice) -> void:
	if v.state == WAITING:
		waiting.erase(v)
		v.state = DROPPED
	elif v.chain > 0:
		_stop_chain(v.chain)


func _stop_chain(chain: int) -> void:
	for v in voices.duplicate():
		if v.chain == chain:
			_end(v, false)
	for v in queue.duplicate():
		if v.chain == chain:
			v.state = DROPPED
			queue.erase(v)


## FUN_00359700 a group: its voices keyed off, with the partners that still wait for them.
func stop_groups(groups: Array) -> void:
	for v in voices.duplicate():
		if v.state == LIVE and v.group in groups:
			_end(v, false)
			for q in queue.duplicate():
				if q.chain == v.chain:
					q.state = DROPPED
					queue.erase(q)


## FUN_00275668, after the stops of FUN_0027c708 / FUN_0027c7e0: every request still asleep, whosever, is dropped.
func drop_waiting() -> void:
	for v in waiting:
		v.state = DROPPED
	waiting.clear()


## The frame the mix is in (`Voice.follow`).
func now() -> int:
	return _now


## `room` goes: its voices and requests with it.
func forget(room: Node) -> void:
	for list: Array[Voice] in [voices, waiting, queue]:
		for v in list.duplicate():
			if v.room == room:
				v.state = OVER
				list.erase(v)


## Once a game frame, before its requests (SoundBus.frame): the samples' ends, the engine's queue, the requests asleep.
func frame() -> void:
	_now += 1
	for v in voices.duplicate():
		v.left -= 1.0
		if v.left <= 0.0:
			v.state = OVER
			voices.erase(v)
	for v in queue.duplicate():
		v.ms -= FRAME_MS
		if v.ms < 1:
			queue.erase(v)
			v.ms = 0
			_chain(v, 0)
	for v in waiting.duplicate():
		v.frames -= 1
		if v.frames > 0:
			continue
		if v.copy == 0:
			waiting.erase(v)
			_key(v)
		elif _now >= _copied:
			_copy(v, true)
