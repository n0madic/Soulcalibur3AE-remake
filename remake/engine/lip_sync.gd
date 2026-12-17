class_name LipSync
extends RefCounted
## The mouth of a speaking fighter: a port of the lip-sync channel of a side (A10 DAT_00465d60 + 0x4c side; FUN_00283e60 load,
## FUN_00283f50 start, FUN_00283ff0 sample, read through FUN_002844c8 by the face controller FUN_001d3338).  The voice
## package's multi-line lpb (CHAR chunk 8, fighter glb `extras.sc3_sound.lips`): per group (= voice sub-bank 0 / 1) the lines
## (= the bank's entries) {first frame, frames} over 60 Hz frames {s8 mouth shape, u16 level}.  A voice key-on (FUN_0027bc90 ->
## FUN_00273c78 -> FUN_00284318) starts its line at time 4 with the voice's pitch as rate; every sample reads frame
## first + int(time): shape % 5, level / 65535 (0..1), then time += rate, and the line ends (state 1) once time reaches its
## frames.  Not ported: the second channel 0x465e90 (groups past the file's, the event voices) and the costume check +0x2332.

const START := 4.0

var lines: Array = []                   # [[[first, frames]]] per group
var shapes := PackedByteArray()
var levels := PackedByteArray()
var state := 0                          # +0x3c: 2 speaking, 1 done
var group := 0
var line := 0
var time := 0.0
var rate := 1.0


func _init(desc: Dictionary) -> void:
	lines = desc.get("lines", [])
	shapes = Marshalls.base64_to_raw(String(desc.get("shapes", "")))
	levels = Marshalls.base64_to_raw(String(desc.get("levels", "")))


## FUN_00283f50: line `l` of group `g` at `speed` (x DAT_00399570, frames a tick).
func start(g: int, l: int, speed: float, frames_per_tick := 1.0) -> void:
	if g < 0 or g >= lines.size() or l < 0 or l >= (lines[g] as Array).size():
		return
	group = g
	line = l
	time = START
	rate = EeMem.f(speed * frames_per_tick)
	state = 2


## FUN_00283fd0, the side's sound stop's part on the channel (FUN_0027cd98 -> FUN_00284458 on both of the side's channels: the
## K.O. replay's end, RoundFlow.sounds_stop): a loaded channel (state not 0) to state 1 at time 0, as at a line's last frame,
## so the mouth closes with the stopped voice.  [C code]
func stop() -> void:
	if state != 0:
		state = 1
		time = 0.0


## FUN_00283ff0 (through FUN_002844c8): [shape 0..4, level 0..1], [0, 0.0] when silent.
func sample() -> Array:
	if state != 2:
		return [0, 0.0]
	var rec: Array = lines[group][line]
	var k := int(rec[0]) + int(time)
	var out := [0, 0.0]
	if k >= 0 and k < shapes.size():
		out = [shapes.decode_s8(k) % 5, clampf(float(levels.decode_u16(2 * k)) / 65535.0, 0.0, 1.0)]   # C's % on an s8
	time = EeMem.f(time + rate)
	if time >= float(rec[1]):
		state = 1
		time = 0.0
	return out
