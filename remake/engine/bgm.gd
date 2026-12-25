class_name Bgm
extends RefCounted
## The background music (docs/05 5.1 "The BGM"): one stream (the sound engine's first ADX handle DAT_0045f9c0 [B03 0x45f3c0])
## that plays a bgm.afs file or, for the battle load's jingle, the ADX clip of a2 slot 5 chunk 11 from memory (sc3_onmembgm),
## and its level DAT_00464e40 (0 .. 2), which a fade (FUN_0027dba0) moves toward DAT_00464e44 by DAT_00464e4c a frame.  Ported from A10 (B03
## in brackets): the stage's track `play_stage` FUN_0027cec8 [0x27c910], a track `play` FUN_0027cfe0 [0x27ca28], a track loaded
## into memory `play_memory` FUN_0027d080 [0x27cac8], the event scripts' track `play_event` FUN_0027d0f0 [0x27cb38], the stream's own start `start_file` FUN_00276b40 [0x276588], the jingle
## `jingle` FUN_0027d798 [0x27d1e0], the level `set_volume` FUN_0027daa8 [0x27d4f0] and its fade `fade` FUN_0027dba0
## [0x27d5e8], the last track's restart `restart` FUN_001a6a80 [0x1a6ac0], the gate `allowed` FUN_002780f0 [0x277b38], the frame's
## step FUN_00276850 [0x276298] (`step`) and the level's output FUN_002765a0 / FUN_00276518 [0x275fe8 / 0x275f60] (`out_vol`,
## ADXT_SetOutVol's 0.1 dB units).  [C code]
## The words are this object's, float32 like the EE's; the host plays `file` (restarting it when `serial` changes) at
## `out_vol() / 10` dB and reports a file's end (`finished`: the stream's status PLAYEND).  One object serves a whole game (the
## game's words are global): the arcade's (GameFlow.bgm), which a bout under it takes for its own (RoundFlow.use_bgm: `vm` then
## reads the bout's memory and the bout steps it), or a stand-alone bout's.  Outside a bout (`vm` null) the gate, the result lock
## and the operator's level are the flow's words `scene`, `attract`, `attract_sound`, `lock` and `level`.  A start first prepares
## the stream (CRI ADXT's statuses 1, reading, and 2, decoding the header; no ramp, `busy` already): a file of bgm.afs PREP_READ
## frames in 1 and PREP_DECODE in 2, one in memory (`play_memory`, the jingle) PREP_MEMORY and PREP_DECODE, then 3, playing
## [C capture music_scenes2.json; the DVD's read time decides them on the board, L].  `play_memory`'s file is first read whole
## (LOAD_FRAMES), while the stream plays on.  The ramp's
## frame-skip factor DAT_0039955a + 1 [B03 0x398f5a] is 1 (the port's fixed step; live 0 throughout that capture) [C].  The slider
## FUN_00278be8(0) [B03 0x278630] of the output is 1.0: no code sets slider 0 (FUN_00278b90's callers [B03 0x2785d8] set the
## sliders 1 .. 4, FUN_00278b50 resets all five to 1.0) [C code].  The sound engine's buses and sliders ride on this object
## (`buses`, SoundBus): they are sc3_sound_frame's too and global, so `step` runs their frame as well.

const G_LEVEL: int = OperatorSettings.G_VOLUMES[0]   # DAT_00437f58 [B03 0x437958]: the operator's volume level, read as n / 12
const MASTER := 0.79999995                # DAT_00464a80 [B03 0x464480]: the static master word 0x3f4ccccc
const LEVELS := 12.0
const LEVEL_DEFAULT := OperatorSettings.VOLUME   # where the level word is not mapped
const EPS := 1e-06                        # a step at most this is none
const VOLUME_MAX := 2.0                   # FUN_0027daa8 / FUN_0027db58 / FUN_0027db18 clamp to 0 .. 2, the fade's ends to 1
const FADE_MAX := 1.0
const STAGE_RANDOM_ABOVE := 0x1e          # play_stage: a stage id above it plays a random one of 1 .. 0x1d
const STAGE_RANDOM := 0x1d
const STAGE_DEFAULT := 5                  # ... stage 0 the track of stage 5, but the word 0 the file 0x1b
const STAGE_ZERO_FILE := 0x1b
const STAGE_FILES := 3                    # bgm.afs index 3 n (docs/05 5.2)
const JINGLE := 0x149                     # jingle(): the battle load's jingle (a2 slot 5 chunk 11, sc3_onmembgm(chunk, -2))
const JINGLE_FILE := -2                   # `file` while the jingle plays
const NONE := -1
const STOPPED := 0                        # the stream's status (FUN_00337a78, CRI ADXT): stopped, ...
const READING := 1                        # ... reading the file's start, ...
const DECODING := 2                       # ... decoding its header, ...
const PLAYING := 3                        # ... playing (the only status the fade ramps in), ...
const PLAYEND := 5                        # ... played to its end
const CHALLENGER := 0x158                 # FUN_0027cfe0: this track also keys on CHALLENGER_LINE ...
const CHALLENGER_LINE := 0x1a             # ... (FUN_0027c8c8(0, 0x1a) [B03 0x27c310]: the global bank's sub-bank 0 entry 0x1a, gated)
const PREP_READ := 4                      # the frames a start of bgm.afs reads (status 1), ...
const PREP_DECODE := 3                    # ... then decodes (status 2)
const PREP_MEMORY := 1                    # ... the same of a file in memory: PREP_MEMORY frames in status 1, PREP_DECODE in 2
const PREP_DECODE_OVER := 1               # ... and in 2 when it cuts off a playing stream (the select's track over a challenger's
                                          # window's) [C capture music_scenes1.json, music_scenes2.json; why: H]
const LOAD_FRAMES := 5                    # the frames the task loadbgm reads track 0x62 (`play_memory`): the drive's time, 5 in eight of
                                          # fourteen captured reads, else 3 or 4 [C capture, docs/05 5.1 "The track's read"]
const RESTART_FRAMES := 0xb4              # FUN_001a6a80: the restarted track rises from 0 in 180 frames

var vm: MotionVM                          # the bout whose memory holds the gate's, the lock's and the level's words; null outside one
var rng := GameRng.seeded(0)               # the draws outside a bout
var m: EeMem
var scene := -1                           # outside a bout: DAT_0041ad08 [B03 0x41a708], the scene (GameFlow.scene)
var attract := false                      # ... DAT_00419d1c [B03 0x41971c]: an attract bout
var attract_sound := true                 # ... DAT_0055bd63 [B03 0x55b763]: SOUND IN ATTRACT MODE (OperatorSettings.attract_sound)
var lock := false                         # ... DAT_00419d4c [B03 0x41974c]: the result lock (a challenger's window, GameFlow)
var level := LEVEL_DEFAULT                # ... DAT_00437f58: the operator's volume level (OperatorSettings.volumes[0])
var volume := 0.0                         # DAT_00464e40 [B03 0x464840]
var target := 0.0                         # DAT_00464e44: the fade's goal
var previous := 0.0                       # DAT_00464e48: the level before the last fade (no reader ported)
var step_size := 0.0                      # DAT_00464e4c: the fade's step a frame, 0 none
var stop_at_end := false                  # DAT_00464e50: the fade stops the stream at its goal
var track := 0                            # DAT_00464e58: the last track `play` / `play_stage` started (FUN_0027ca98)
var file := NONE                          # what the stream plays: a bgm.afs index, JINGLE_FILE, NONE
var status := STOPPED
var prepare := 0                          # the frames the stream has been in the status READING / DECODING
var memory := false                       # the file plays from memory (no read)
var over := false                         # `play_memory`'s start cut off a playing stream
var loading := NONE                       # the file the task loadbgm reads into memory for `play_memory`, NONE without one
var load_frame := 0                       # ... its frames gone
var serial := 0                           # +1 at each start: the host restarts its player
var lines: Array[int] = []                # the sub-bank 0 entries the starts asked for (CHALLENGER_LINE), drained by `take_lines`
var buses := SoundBus.new()               # the sound engine's buses and sliders (the operator's levels: the port's default 7)


func _init(machine: MotionVM = null) -> void:
	bind(machine)


## The bout whose memory the words are read from (null: the flow's words).
func bind(machine: MotionVM) -> void:
	vm = machine
	m = machine.m if machine else null


## FUN_002780f0: the sound engine's gate (SoundSE.allowed in a bout; outside, the same rule on the flow's words).
func allowed() -> bool:
	if vm:
		return SoundSE.allowed(vm)
	return not attract and scene not in SoundSE.QUIET_SCENES or attract_sound


## DAT_00419d4c, the result lock.
func locked() -> bool:
	return vm.gs32(RoundFlow.G_RESULT_LOCK) != 0 if vm else lock


## FUN_0027cec8(word): the stage's track (the stage word DAT_00419c88, docs/05 5.2) at the level 1.0; a random track draws
## MT19937's int % 0x1d (unsigned: A10 0x27cef4 / 0x27cf00 `divu`) from the bout's generator, outside a bout from `rng`.
func play_stage(word: int) -> void:
	if not allowed():
		return
	var n := word & 0xff
	if n > STAGE_RANDOM_ABOVE:
		n = ((vm.rng if vm else rng).mt_int() % STAGE_RANDOM) + 1
	if n == 0:
		n = STAGE_DEFAULT
	var f := STAGE_ZERO_FILE if word == 0 else n * STAGE_FILES
	_start(f)
	track = f
	_level(1.0)


## FUN_0027cfe0(id): the bgm.afs file `id` at the level 1.0 (CHALLENGER also asks for sub-bank 0's CHALLENGER_LINE first).
func play(id: int) -> void:
	if not allowed():
		return
	if id == CHALLENGER:
		lines.append(CHALLENGER_LINE)
	_start(id)
	track = id
	_level(1.0)


## FUN_0027d0f0(id) [B03 0x27cb38], the event scripts' 4042 (the martial-arts demos' BGM 45): `play` without the CHALLENGER
## line, the stream started on its seamless path (FUN_00276588(id, 1): the file entered in the stream's list and that list
## started, CRI ADXT's seamless play [L], a file not looping on its own then plays again [H]; the port plays the file as `play`).
func play_event(id: int) -> void:
	if not allowed():
		return
	_start(id)
	track = id
	_level(1.0)


## FUN_0027d060(buffer, id, 0) [B03 0x27caa8] and FUN_0027d080(buffer, id) [0x27cac8]: the task loadbgm reads the bgm.afs file
## `id` into memory and a second task (0x276908) starts it from there (sc3_onmembgm) once it is in, LOAD_FRAMES on; until then
## the stream plays what it played, at the level 1.0 at once and without its fade.  `track` stays.  The tasks end with their
## scene (`drop_load`).  Regression: the port cut the old music at once.  The port plays the file itself.
## [C code; C capture music_scenes2.json]
func play_memory(id: int) -> void:
	if not allowed():
		return
	loading = id
	load_frame = 0
	_level(1.0)


## The scene that asked for `play_memory` ends, its tasks with it.
func drop_load() -> void:
	loading = NONE


## FUN_00276b40(file, 0) [B03 0x276588] called directly (phase 5's victory jingle FUN_001b2b20, scene 0x10's FUN_001ae588): the
## stream on `f`, no gate, the level and `track` kept.
func start_file(f: int) -> void:
	_start(f)


## FUN_001a6a80(to) [B03 0x1a6ac0]: the last track (FUN_0027ca98: `track`) again from the level 0 rising to `to` in 180 frames.
func restart(to: float) -> void:
	play(track)
	set_volume(0.0)
	fade(0.0, to, RESTART_FRAMES, false)


## FUN_0027d798(id): the jingle (id JINGLE) from memory, any other id the file 0; the level and `track` stay.
func jingle(id: int) -> void:
	if allowed():
		_start(JINGLE_FILE if id == JINGLE else 0, id == JINGLE)


## FUN_0027daa8: the level, clamped to 0 .. 2, without a fade.
func set_volume(v: float) -> void:
	_level(v)


## FUN_0027dba0(from, to, frames, stop): from `from` (>= 0, at most 1) or the level toward `to` (< 0: the level; at most 1) in
## `frames` frames, the stream stopped at the goal with `stop`.  Nothing (but the previous level) while the result lock
## DAT_00419d4c is set.  A step of at most EPS sets the goal at once.
func fade(from: float, to: float, frames: int, stop: bool) -> void:
	previous = volume
	if locked():
		return
	if from >= 0.0:
		volume = EeMem.f(minf(from, FADE_MAX))
	target = volume if to < 0.0 else EeMem.f(minf(to, FADE_MAX))
	step_size = EeMem.f(SoundBus.add(target, -volume) / float(frames))
	if absf(step_size) <= EPS:
		volume = target
		step_size = 0.0
	stop_at_end = stop


## The sub-bank 0 entries (GameFlow._sub0_sound) the starts asked for since the last call.
func take_lines() -> Array[int]:
	var out := lines.duplicate()
	lines.clear()
	return out


## sc3_sound_frame once a frame: the buses' ramp tasks (FUN_00273980, in the scene's task tree before it [L]), the music's level
## (`level_step`) and the sliders (SoundBus.frame, after FUN_00276850 in sc3_sound_frame).
func step() -> void:
	buses.tasks()
	load_step()
	prepare_step()
	level_step()
	buses.frame()


## The read of `play_memory`'s file, the call's own frame the first, then its start.
func load_step() -> void:
	if loading == NONE:
		return
	load_frame += 1
	if load_frame > LOAD_FRAMES:
		var cuts := status == PLAYING
		_start(loading, true)
		over = cuts
		loading = NONE


## The stream's preparing statuses: READING for PREP_READ frames (PREP_MEMORY from memory; the start's own frame the first), then
## DECODING for PREP_DECODE (PREP_DECODE_OVER from memory over a playing stream), then PLAYING, whose first frame already ramps [L].
func prepare_step() -> void:
	if status != READING and status != DECODING:
		return
	prepare += 1
	if status == READING and prepare > (PREP_MEMORY if memory else PREP_READ):
		status = DECODING
		prepare = 1
	elif status == DECODING and prepare > (PREP_DECODE_OVER if over else PREP_DECODE):
		status = PLAYING


## FUN_00276850's level part: while the stream plays the fade steps (FUN_0027db18: clamped to 0 .. 2) and at its goal ends,
## stopping the stream if it was asked to.
func level_step() -> void:
	if status != PLAYING or absf(step_size) <= EPS:
		return
	volume = clampf(SoundBus.add(volume, step_size), 0.0, VOLUME_MAX)   # the EE's add.s [C capture music_scenes2.json]
	if (step_size > 0.0 and target <= volume) or (step_size < 0.0 and volume <= target):
		step_size = 0.0
		volume = target
		if stop_at_end:
			stop()


## FUN_00337988 on the stream.
func stop() -> void:
	status = STOPPED


## The host: the stream played its file to the end (a file without a loop), or has no file.
func finished() -> void:
	if busy():
		status = PLAYEND


## FUN_00277f50(0): the stream is busy (statuses 1 .. 4).
func busy() -> bool:
	return status >= READING and status <= PLAYING


## FUN_002765a0 / FUN_00276518: the stream's output volume in 0.1 dB, -999 .. 0 (SoundBus.adx_vol), of the level x the
## operator's level / 12 x the master word (x the slider 0, 1.0).
func out_vol() -> int:
	var lv := level
	if vm:
		lv = vm.gs32(G_LEVEL) if m.has(MotionVM.g(G_LEVEL), 4) else LEVEL_DEFAULT
	return SoundBus.adx_vol(EeMem.f(EeMem.f(volume * EeMem.f(lv / LEVELS)) * MASTER))


## FUN_00276b40(file, 0): the stream stopped and started on `file` (from memory: `mem`), first prepared.
func _start(f: int, mem := false) -> void:
	file = f
	memory = mem
	over = false
	status = READING
	prepare = 0
	serial += 1


## FUN_0027db58(v, 2) / FUN_0027daa8(v): the level clamped to 0 .. 2, no fade, no stop.
func _level(v: float) -> void:
	volume = EeMem.f(clampf(v, 0.0, VOLUME_MAX))
	step_size = 0.0
	stop_at_end = false
