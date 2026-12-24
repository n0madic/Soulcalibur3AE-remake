class_name Curtain
extends RefCounted
## The curtain (docs/05 3.3 "The curtain"; class 0x4b2ff0 [B03]: FUN_001f1b20 creates it, init FUN_001f10d0, the steps
## FUN_001f1230 (closing) and FUN_001f1410 (waiting, opening), draw FUN_001f1678; the one alive is DAT_0042b108).  Twenty bands of
## the screen's height sweep in from the left, each with its own pace and a soft wavy edge, until all cover the screen; then the
## curtain waits, closed, until its caller's word DAT_0041a760 (`word`) asks for the opening or a battle load stops it
## (FUN_001f1bf8, `stop`), and the bands sweep on to the right and uncover the screen.  The arcade runs it at the select's exit
## (FUN_00264ac8: the battle starts once it is closed), the Legend course's pick (FUN_00306cc8) and phase 0xa's loads
## (FUN_001a9410, RoundFlow.reload).  [C code; B03 addresses; phase 0xa's steps equal capture reload_standard1.json]
##
## The word: the caller sets it to 0 before the start; closed, the curtain writes -1 (unless it was stopped or the word changed
## since the start); the caller's n > 0 opens it after n frames; open, the curtain writes -2; -999 (FUN_001f1be8) ends it.
## Not ported: the second rectangle each band draws in draw context 2 (FUN_00120970(2), FUN_00123608 at depth -0.49: the GS
## frame copy's target [L]), the end after 13 frames of DAT_00419728 in 1 .. 2 (FUN_001f1080, a state the arcade never takes
## [L]) and DAT_00398f5c (the loading flag past 30 frames of the wait).

enum State { NONE, CLOSING, CLOSED, HOLD, OPENING }   # FUN_001f1028's answers 0 .. 4

const BANDS := 20
const SCREEN := Vector2(640, 448)
const BACK := -200.0                      # the closing bands' left end
const FAR := 840.0                        # a band past it is past the screen with its edge (640 + EDGE)
const EDGE := 200.0                       # the soft edge's longest reach
const SPEED := 30.0                       # +0x120: DAT_00398f70 (1.0 a frame) x 30 ...
const SWING := 40.0                       # +0x124: ... + x 40 x sin(phase) x (MT 0.75 + 0.25) a frame
const PHASE_STEP := 0.024999999           # the bands' phases (turns): 0, 0.025, .. closing, 0.5, 0.525, .. opening
const OPEN_PHASE := 0.5
const CLOSE_STEPS := 29                   # band 0 (phase 0) moves exactly SPEED a step: past FAR at step int(FAR / SPEED) + 1
const COLOR: Color = SysFont.RUNTIME_COLOURS[0]   # the runtime colour table 0x3934e0's entry 0 (FUN_00126f10)
const LOADING_AT := 30.0                  # NOW LOADING (FUN_00192280(608, 400, 0)) past the wait's frame 30 with the copy word
const LOADING_LATE := 180.0               # armed (DAT_0041a774, FUN_001a6860: phase 0xa), else past its frame 180
const LINE := 0xd                         # FUN_0027c8c8(0, 0xd) [B03 0x27c310]: the global bank's sub-bank 0 entry 13 at the start ...
const LINE_AGAIN := 0x12                  # ... and at the opening when the curtain waited more than 18 frames
const CANCEL := -999                      # FUN_001f1be8: the word that ends it
const CLOSED_WORD := -1
const OPEN_WORD := -2
const END_SCENES := [5, 0x37, 6]          # DAT_0041a708: the scenes in which it ends at once (6 the title)

var alive := false
var word := 0                             # DAT_0041a760, the callers' word
var start_word := 0                       # +0x110
var pos := PackedFloat32Array()           # +0xa0: the bands' positions
var opening := false                      # +0x108: the opening step (FUN_001f1410) and its drawing
var stage := 0                            # +0x128: 0 the wait, 1 the hold, 2 the opening
var frames := 0                           # +0x28
var waited := 0.0                         # +0x138
var stopped := false                      # +0x130 (FUN_001f1bf8)
var changed := false                      # +0x134: the word changed while it closed
var sleep := 0                            # +0x26: the hold's frames
var waves := PackedFloat32Array([0, 0, 0])   # +0x114 / +0x118 / +0x11c: the edge's three phase steps (turns a row)
var copy_armed := false                   # DAT_0041a774 == 1 (the white fade's copy word, FUN_001a6860 / FUN_001a6870)
var lines: Array[int] = []                # the sub-bank 0 entries asked for since the last `take_lines`
var rng: GameRng


func _init(r: GameRng = null) -> void:
	rng = r if r else GameRng.new()


static func f(x: float) -> float:
	return EeMem.f(x)


## FUN_001f1b20 (the colour 0x3934e0, the word DAT_0041a760) and its init FUN_001f10d0: a curtain alive ends (DAT_0042b108's
## +0xe = 4) and a new one starts closing with sub-bank 0's entry 13 and its edge's random phase steps (FUN_00154d30).  The
## callers set the word to 0 first.
func start(w := 0) -> void:
	word = w
	start_word = w
	alive = true
	pos = PackedFloat32Array()
	pos.resize(BANDS)
	opening = false
	stage = 0
	frames = 0
	waited = 0.0
	stopped = false
	changed = false
	sleep = 0
	lines.append(LINE)
	waves[0] = f(rng.libc_float() * 0.02 + 0.000999999931)
	waves[1] = f(rng.libc_float() * 0.02 * 7.0 + 0.00299999979)
	waves[2] = f(rng.libc_float() * 0.0999999940 + 0.0999999940)


## FUN_001f1bf8: the caller (a battle load) needs the screen: the curtain opens without waiting for the word.
func stop() -> void:
	if alive:
		stopped = true


## FUN_001f1c18: it ends at once.
func kill() -> void:
	alive = false


## FUN_001f1028 (FUN_001f1068): what it does now.
func state() -> State:
	if not alive:
		return State.NONE
	if not opening:
		return State.CLOSING
	return State.OPENING if stage == 2 else State.HOLD if stage == 1 else State.CLOSED


## One frame of its task in scene `scene` (DAT_0041a708).
func step(scene: int) -> void:
	if not alive:
		return
	if opening:
		_open(scene)
	else:
		_close(scene)


## FUN_001f1230: the bands move right; once all are past FAR they start again from 0 for the opening (closed: the word -1).
func _close(scene: int) -> void:
	if word != start_word:
		changed = true
	if word == CANCEL or scene in END_SCENES:
		alive = false
		return
	if _move(0.0, 0.0) <= FAR:
		return
	pos.fill(0.0)
	opening = true
	frames = 0
	if not stopped and word >= 0 and not changed:
		word = CLOSED_WORD


## FUN_001f1410: closed it waits (counting `waited`) for the word n > 0 or a stop, holds n frames (a stop none), then the bands
## move right again, uncovering the screen from the left; once all are past FAR it ends (open: the word -2).
func _open(scene: int) -> void:
	if word == CANCEL or scene in END_SCENES:
		alive = false
		return
	frames += 1
	if stage == 0:
		if not stopped and word < 1:
			waited += 1.0
			return
		sleep = 0 if stopped else word
		copy_armed = false                              # FUN_001a6840
		stage = 1
		return
	if sleep > 0:                                       # [L: the task header's +0x26 counts the hold down]
		sleep -= 1
		if sleep > 0:
			return
	if stage == 1 and frames > LINE_AGAIN:
		lines.append(LINE)
	waited = 0.0
	stage = 2
	if _move(OPEN_PHASE, 1.0) <= FAR:
		return
	if not stopped:
		word = OPEN_WORD
	alive = false


## The bands' step: each + SPEED + SWING x (sin(phase) + lift) x (MT 0.75 + 0.25), the phase 0.025 turns on a band; the lowest
## position after it.
func _move(phase: float, lift: float) -> float:
	var lo := 8192.0
	for i in BANDS:
		var s := StageAnim.sin_t(phase)
		phase = f(phase + PHASE_STEP)
		var r := rng.mt_float()
		pos[i] = f(pos[i] + SPEED + SWING * (s + lift) * (r * 0.75 + 0.25))
		lo = minf(lo, pos[i])
	return lo


## Whether NOW LOADING shows this frame (FUN_001f1678: the wait past LOADING_AT frames with the copy word armed, else past
## LOADING_LATE).
func loading() -> bool:
	return alive and opening and stage == 0 and waited > LOADING_AT and (copy_armed or waited > LOADING_LATE)


## The sub-bank 0 entries (GameFlow._sub0_sound) asked for since the last call.
func take_lines() -> Array[int]:
	var out := lines.duplicate()
	lines.clear()
	return out


## FUN_001f1678's geometry in the 640 x 448 frame: per band [the covered rectangle, its edge's rows], each row [the opaque end
## (x, y), the clear end x].  Closing, the rectangle runs from BACK to BACK + the position and the edge on to the right; opening,
## from the position to FAR and the edge back to the left.  The rows' reach ((sin a + sin b / 2 + sin c / 2) / 4 + 1/2) x EDGE
## comes from three phases that start at the steps mod 1 and add them on every row, the same every frame; a band of h rows draws
## h - 1 of them.
func bands() -> Array:
	var out := []
	if not alive:
		return out
	var a := fmod(waves[1], 1.0)
	var b := fmod(waves[2], 1.0)
	var c := fmod(waves[0], 1.0)
	var top := 0
	for i in BANDS:
		var bottom := int(SCREEN.y) * (i + 1) / BANDS
		var h := bottom - top
		var p := minf(pos[i], FAR)
		var rect: Rect2
		var x0: float
		var dir: float
		if opening:
			rect = Rect2(p, top, FAR - p, h)
			x0 = p + 1.0
			dir = -1.0
		else:
			rect = Rect2(BACK, top, p, h)
			x0 = BACK + p - 1.0
			dir = 1.0
		var edge := []
		for y in range(top, top + h - 1):
			a = f(fmod(a + waves[0], 1.0))
			b = f(fmod(b + waves[1], 1.0))
			c = f(fmod(c + waves[2], 1.0))
			var reach := ((StageAnim.sin_t(a) + StageAnim.sin_t(b) * 0.5 + StageAnim.sin_t(c) * 0.5) * 0.25 + 0.5) * EDGE
			edge.append([Vector2(x0, y), x0 + dir * (1.0 + reach)])   # the rectangle's end + the reach
		out.append([rect, edge])
		top = bottom
	return out
