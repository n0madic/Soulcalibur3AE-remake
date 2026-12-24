class_name SoundBus
extends RefCounted
## The sound engine's buses and sliders (docs/05 5.1 "The sliders"; A10 names, B03 in brackets) [C code; checked frame by frame
## on work/captures/sound_state1.json: 50 766 bus volumes of the attract, the select and a Standard bout].
## * 32 buses: a volume word each, DAT_00464a84 + 4 bus [0x464484] (`words`, static WORDS), and the volume the engine mixes with,
##   0x550f0c + 0x20 bus [0x55090c] (`vol`, written by FUN_002738b0 [0x2732f8] = value x the bus's slider).  The nuSound text
##   (B03 0x4d5293) routes them (PARENT): 3, 4 and 17 .. 31 into bus 0, 5 into 31, 6 .. 12 and 16 into 30, 13 .. 15 into 29.
##   A voice plays on the bus its PHDp entry names (+0x10, tools/se_export.py `bus`), whatever the request (its +0x1a is the voice
##   group, VoiceMix): the stage's loop voices 11, the fighters' voices 13 (14 the second side's, whose banks move on by one when
##   they are registered, SoundSE.side_up), their sounds 6 / 7 / 8 / 12 / 31, the stage's sounds 9 / 10, the system sounds 15 / 5.
##   `gain` multiplies a bus's volume by its parents' [C code: FUN_00355758 on the EE].
## * the voices themselves (`mix`, VoiceMix) and their reverb: bus 1 is the SPU2's effect, its volume `vol[REVERB]` 0.1, or the
##   stage's own share once its bank is in (FUN_002799a8 [B03], `set_reverb`; VoiceRoom plays it).
## * five sliders 0x53c608 [0x53c008] (current, step, target): FUN_00278b90 [0x2785d8] `set_slider` (target, step = (target -
##   current) / frames; frames 0 a division by zero, the EE's +-max: the next frame sets the target), FUN_00278b50 [0x278598]
##   `reset` (all 1.0), FUN_001a8eb0 [0x1a8ef0] `set123` (sliders 1 .. 3 in one frame), FUN_001a8f18 [0x1a8f58] `fight_levels`
##   (phase 2's every frame); the setters do nothing under the result lock DAT_00419d4c [0x41974c].  sc3_sound_frame
##   (FUN_00279cf8 [0x279740]) steps each slider by its step until the target is within a step (`frame`) and writes its buses:
##   word x slider x slider (FUN_002738b0 multiplies by the bus's slider FUN_00278c20 [0x278668] once more; bus 12 has none, so
##   word x slider): slider 1 the buses 13 / 14, 2 the buses 6, 7, 8, 12, 3 the buses 9 / 10, 4 the bus 11; slider 0 none
##   (the BGM's output reads it, Bgm).
## * the ramps FUN_00273a80 [0x2734c8] (`ramp`, one task a bus, FUN_00273980 [0x2733c8] its step `tasks`): the bus from a value
##   to a goal over n frames, the value also written to the bus's word for the stage's loops (FUN_0027c690: bus 11 from 0 to its
##   word over 0x78 frames, which the loop voices' mode 0 reads, StageSound).
## * at the start (sc3_sound_tables_init FUN_00279660 [0x2790a8]) every bus is word x slider, then FUN_0027dee8 [0x27d910]: the
##   buses 30 / 31 word 30 x the operator's SE level / 12 (FUN_0027df20, word 31 = word 30), the bus 29 word 29 x the voice
##   level / 12 (FUN_0027df98); FUN_00278230 [0x277c78] puts a fighter's voice level in the word 13 + side (`set_voice`).
## * the ADX streams' levels (they play on no bus): the narrator's line (FUN_00277318 [0x276d60], `narrator_vol`) at word 15 x
##   word 29 x 0.9 x the voice level / 12 and a fighter's streamed line (FUN_002770b8 [0x276b00], `line_vol`) at its voice word
##   (FUN_00278150 [0x277b98], the word 13 + side) x word 29 x 0.9 x the voice level / 12, the words as stored (no slider), each
##   in CRI's 0.1 dB (`adx_vol`, FUN_00276518 [0x275f60]) [C code]: the system sounds' chain 15 -> 29 and the voices' 13 -> 29
##   once more, x 0.9; Legend's music line (FUN_00276e48 [B03], `music_vol`) at the fixed 0.81 [C code].
## The products round toward zero as the EE's FPU does (StageAnim.chop), the sums as its add.s (StageAnim.fpu_add: the slider
## 1.0 - 0.2 / 30 steps differ from chop_add), the quotients to the nearest [C: the capture's volumes and steps bit for bit].  Not modelled: the bus 24's ramps of
## FUN_001be368 [0x1be3a8] (no voice of the port plays on bus 24).

const BUSES := 32
const SLIDERS := 5
const WORDS := [1.0, 0.09999999403953552, 0.09999999403953552, 1.0, 0.0, 1.0, 0.5999999642372131,   # DAT_00464a84: the
		0.3999999761581421, 0.3999999761581421, 0.6499999761581421, 0.5499999523162842, 0.8999999761581421,   # literals as
		0.3999999761581421, 0.699999988079071, 0.699999988079071, 0.7799999117851257, 2.0,                     # stored (0.6 =
		0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.8499999642372131, 0.7999999523162842,    # 0x3f199999)
		0.7999999523162842]
const PARENT := [-1, -1, -1, 0, 0, 31, 30, 30, 30, 30, 30, 30, 30, 29, 29, 29, 30,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
const SLIDER_OF := {6: 2, 7: 2, 8: 2, 9: 3, 10: 3, 11: 4, 13: 1, 14: 1}   # FUN_00278c20: a bus's slider, others 1.0
const SLIDER_BUSES := [[], [13, 14], [6, 7, 8, 12], [9, 10], [11]]       # sc3_sound_frame's writes
const REVERB := 1                         # the SPU2's effect
const LOOPS := 11                         # the stage's loop voices
const LOOP_FRAMES := 0x78                 # FUN_0027c690's ramp of their word
const VOICES := 13                        # + side: the fighters' voices (CHAR chunk 8's bank)
const MASTER_VOICE := 29
const MASTER_SE := 30
const MASTER_SE2 := 31
const LEVELS := 12.0                      # the operator's levels read as n / 12
const VOICE_LEVEL := 16                   # FUN_0027e2c8 [0x27dd10]: the voice index's entry 16 / 100, 0.5 without one
const VOICE_SCALE := 1.29999995           # FUN_00278150 [0x277b98]: x 1.3, ...
const VOICE_ALT := 1.09999990             # ... x 1.1 more for the second voice set (DAT_00419e40 = 1 and the fighter has one)
const FMAX := EeMem.FMAX                  # the EE FPU's result of x / 0 (+0 / 0 too: the sliders' steps at rest)
const FIGHT_S1_FAR := 1.5                 # fight_levels: slider 1 under battle rule 79 on either side
const LOCK := 0x419d4c                    # DAT_00419d4c: the result lock (RoundFlow.G_RESULT_LOCK)
const SYSTEM := 15                        # the system sounds' bus, whose word the narrator's stream takes too
const STREAM_SCALE := 0.89999998          # FUN_00276d60 / FUN_00276b00 [B03]: the streams' 0x3f666666
const ADX_MIN := -999                     # FUN_00276518 [0x275f60]: CRI's output volume, -999 .. 0 (0.1 dB)
const ADX_SCALE := 200.0                  # ... 200 log10 of the level
const LOG_SMALL := 1e-05                  # FUN_002762b8 [0x275d00]: below it log10 is LOG_FLOOR
const LOG_FLOOR := -10000.0
const MUSIC_LINE := 0.809999943            # FUN_00276e48 [B03]: Legend's music lines streamed at 0x3f4f5c28, no bus, no slider

var words := PackedFloat32Array()
var vol := PackedFloat32Array()
var current := PackedFloat32Array()
var step := PackedFloat32Array()
var target := PackedFloat32Array()
var ramps := {}                           # bus -> {value, goal, step, frames, count, word}
var mix := VoiceMix.new()                 # the voices on these buses
var voice_level := OperatorSettings.VOLUME   # DAT_00437f60 [0x437960] (OperatorSettings.G_VOLUMES[2]) as `masters` took it


func _init(se_level := OperatorSettings.VOLUME, voice_level := OperatorSettings.VOLUME) -> void:
	words.resize(BUSES)
	vol.resize(BUSES)
	for k in BUSES:
		words[k] = WORDS[k]
	current.resize(SLIDERS)
	step.resize(SLIDERS)
	target.resize(SLIDERS)
	reset()
	for k in BUSES:
		_write(k, words[k])
	masters(se_level, voice_level)


static func f(x: float) -> float:
	return EeMem.f(x)


## mul.s (rounded toward zero) and add.s / sub.s (StageAnim.fpu_add) on two float32 values.
static func mul(a: float, b: float) -> float:
	return StageAnim.chop(a * b)


static func add(a: float, b: float) -> float:
	return StageAnim.fpu_add(a, b)


## FUN_00278c20: the slider of bus `bus` (1.0 for the buses no slider governs).
func slider(bus: int) -> float:
	return current[SLIDER_OF[bus]] if SLIDER_OF.has(bus) else 1.0


## FUN_002738b0: the bus's volume `value` x its slider.
func _write(bus: int, value: float) -> void:
	if bus >= 0 and bus < BUSES:
		vol[bus] = mul(value, slider(bus))


## FUN_002799a8 [B03]: the reverb's level, `share` of 1 (SoundSE.stage_reverb) or the bus's word when below 0.
func set_reverb(share := -1.0) -> void:
	_write(REVERB, f(share) if share >= 0.0 else words[REVERB])


## FUN_0027dee8: the buses 30 / 31 from the operator's SE level, 29 from its voice level (kept for the streams, `voice_level`).
func masters(se_level: int, voice: int) -> void:
	voice_level = voice
	_write(MASTER_SE, mul(words[MASTER_SE], f(float(se_level) / LEVELS)))
	words[MASTER_SE2] = words[MASTER_SE]
	_write(MASTER_SE2, mul(words[MASTER_SE], f(float(se_level) / LEVELS)))
	_write(MASTER_VOICE, mul(words[MASTER_VOICE], f(float(voice) / LEVELS)))


## FUN_00278230(fighter, voice table): side `side`'s voice word from the voice index's entry 16 (`index`, empty: 0.5) and
## whether the fighter speaks its second voice set (`alt`).
func set_voice(side: int, index: Array, alt := false) -> void:
	var v := f(float(int(index[VOICE_LEVEL])) / 100.0) if index.size() > VOICE_LEVEL else 0.5
	if alt:
		v = mul(v, f(VOICE_ALT))
	words[VOICES + side] = mul(v, f(VOICE_SCALE))
	_write(VOICES + side, words[VOICES + side])


## FUN_00276518 [0x275f60]: a level as CRI's output volume in 0.1 dB, 200 log10 `g` cut toward zero, -999 at -100 dB or
## below (log10 -10000 under LOG_SMALL), 0 for a level above 1.  [C code]
static func adx_vol(g: float) -> int:
	var lg := LOG_FLOOR if g < LOG_SMALL else f(log(g) / log(10.0))
	var v := int(f(lg * ADX_SCALE))
	if v <= ADX_MIN - 1:
		return ADX_MIN
	return v if v < 1 else 0


## FUN_00277318 [0x276d60]: the narrator's streamed line (channel 1) at word 15 x word 29 x 0.9 x the voice level / 12, in
## 0.1 dB.  [C code]
func narrator_vol() -> int:
	return adx_vol(_stream_level(words[SYSTEM]))


## FUN_002770b8 [0x276b00]: side `side`'s streamed line (channel side + 1: the entrance, win and event lines of voice.afs) at its
## voice word (FUN_00278150 [0x277b98], the word `set_voice` wrote) x word 29 x 0.9 x the voice level / 12, in 0.1 dB.  [C code]
func line_vol(side: int) -> int:
	return adx_vol(_stream_level(words[VOICES + (side & 1)]))


## FUN_00276e48 [B03]: the narrator's line of Legend's MusicLine at the fixed level MUSIC_LINE (-1.8 dB), whatever the operator's
## levels, in 0.1 dB.  [C code]
static func music_vol() -> int:
	return adx_vol(f(MUSIC_LINE))


## The streams' product ((w x word 29) x 0.9) x (voice level / 12), mul.s by mul.s as both functions run it.
func _stream_level(w: float) -> float:
	return mul(mul(mul(w, words[MASTER_VOICE]), f(STREAM_SCALE)), f(float(voice_level) / LEVELS))


## FUN_00278b50: every slider at 1.0, no step.
func reset() -> void:
	for k in SLIDERS:
		current[k] = 1.0
		step[k] = 0.0
		target[k] = 1.0


## FUN_00278b90(value, k, frames): slider `k` toward `value` in `frames` frames; nothing under the result lock `locked`.
func set_slider(value: float, k: int, frames: int, locked := false) -> void:
	if locked or k < 0 or k >= SLIDERS:
		return
	target[k] = f(value)
	var d := add(target[k], -current[k])
	step[k] = f(d / float(frames)) if frames != 0 else (-FMAX if d < 0.0 else FMAX)


## FUN_001a8eb0(a, b, c): the sliders 1 .. 3 at once (one frame).
func set123(a: float, b: float, c: float, locked := false) -> void:
	if locked:
		return
	set_slider(a, 1, 1)
	set_slider(b, 2, 1)
	set_slider(c, 3, 1)


## FUN_001a8f18: phase 2's levels from the fighters' distance DAT_0041a660 (`dist`): the sliders 1 / 2 1.0 up to 2 m, down to
## 0.5 at 9 m (slider 1 FIGHT_S1_FAR while battle rule 79 is on either side, `far`), slider 3 0.9 up to 2 m, up to 1.0 at 6 m,
## slider 4 1.0; all at once.
func fight_levels(dist: float, far: bool, locked := false) -> void:
	if locked:
		return
	var near := 0.5
	if dist < 9.0:
		near = 1.0
		if 2.0 < dist:
			near = add(mul(f(add(7.0, -add(dist, -2.0)) / 7.0), 0.5), 0.5)
	set_slider(FIGHT_S1_FAR if far else near, 1, 0)
	set_slider(near, 2, 0)
	var ground := 1.0
	if dist < 6.0:
		ground = 0.9
		if 2.0 < dist:
			ground = add(mul(f(add(dist, -2.0) / 4.0), f(0.100000024)), f(0.9))
	set_slider(ground, 3, 0)
	set_slider(1.0, 4, 0)


## FUN_00273a80(from, to, bus, frames, word): the bus at `from` now, a task moving it to `to` over `frames` frames (one task a
## bus: a new ramp replaces the old), writing the value to the bus's word too when `word`.
func ramp(from: float, to: float, bus: int, frames: int, word := false) -> void:
	if bus < 0 or bus >= BUSES:
		return
	_write(bus, from)
	var d := add(f(to), -f(from))
	ramps[bus] = {value = f(from), goal = f(to), step = f(d / float(frames)) if frames > 0 else d, frames = frames, count = 0,
			word = word}


## FUN_0027c690's ramp of the stage's loops: the bus 11 from 0 to its word over 0x78 frames.
func loops_start() -> void:
	ramp(0.0, words[LOOPS], LOOPS, LOOP_FRAMES, true)


## The ramps' tasks (FUN_00273980), once a frame in the scene's task tree (before `frame`).
func tasks() -> void:
	for bus in ramps.keys():
		var r: Dictionary = ramps[bus]
		var n: int = r.count
		r.count = n + 1
		if n < int(r.frames):
			r.value = add(float(r.value), float(r.step))
			_write(bus, r.value)
			if r.word:
				words[bus] = r.value
		else:
			_write(bus, r.goal)
			if r.word:
				words[bus] = r.goal
			ramps.erase(bus)


## sc3_sound_frame's sliders: each moves by its step until the target is within a step, then its buses take word x slider; and
## the voices' queue (VoiceMix.frame).
func frame() -> void:
	for k in SLIDERS:
		if absf(step[k]) < absf(add(target[k], -current[k])):
			current[k] = add(current[k], step[k])
		else:
			current[k] = target[k]
		for bus in SLIDER_BUSES[k]:
			_write(bus, mul(words[bus], current[k]))
	mix.frame()


## The volume a voice on bus `bus` is heard at: its bus's volume times its parents' [L]; 1.0 for a bus out of range.
func gain(bus: int) -> float:
	if bus < 0 or bus >= BUSES:
		return 1.0
	var g := vol[bus]
	var p: int = PARENT[bus]
	while p >= 0:
		g *= vol[p]
		p = PARENT[p]
	return g
