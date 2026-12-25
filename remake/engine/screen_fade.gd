class_name ScreenFade
extends RefCounted
## The screen's two fades (docs/05 3.3 "The screen fades", B03 addresses): the picture's brightness and a full-screen colour over
## everything.  [C code]
##
## * The colour (`start` = FUN_001a5d38, `step` = FUN_001a5ec0, the scene manager FUN_00192768 every frame): a quad of `color`
##   whose share `level` (DAT_0041a74c) moves by `rate` (DAT_0041a748, 1 / frames) a frame; mode (DAT_0041a738) 1 fades to the
##   colour (from 0, or from where it is when no colour is passed), 2 from it (from 1); the sums round as the EE's add.s.  The share the renderer draws (+0xe0 of
##   DAT_00393bb0, `shown`) is the one before the step.  Past either end the mode holds 2 more frames, then ends (a fade to the
##   colour sets `done`, DAT_0041a73c).  Mode 2 puts the brightness back to 1 every frame it runs.
## * The brightness (`dim` = FUN_001a6028, from sc3_scene_goto's delay and the next battle's reload; `dim_step` = FUN_001a60c8,
##   which the scenes' updates call first and wait on): DAT_0041a75c (and +0x54 of DAT_00393bb0, the factor of the whole picture)
##   from its value (at most 1, at least 0.001) down by value / frames a frame; below 0 it holds 0 with the colour black for 3
##   frames, then ends.  It clears the colour's fade.  A dim of more than one frame holds the display (`hold`): FUN_0010ef68 sends
##   no frame out while DAT_00398f5c is set, so the last picture alone darkens and the tasks go on unseen [C capture, 2026-12-25].
## The port draws the brightness as black at 1 - `brightness` and the colour over it, over the held picture under `hold` (game/arcade.gd).  Not ported: the draw
## state words FUN_001a6840 / FUN_001a6870 / FUN_001a68a8 (DAT_0041a774, DAT_00523140..: the GS frame copy of the white fade).
## The picture cross-fade X-Fade (the intro's last frame blended over the new one at an attract bout's cut, and the other phases'): CrossFade
## (docs/05 3.3 "The picture cross-fade"), drawn by game/arcade.gd over the curtain and under these fades.

const KEEP := -1.0                        # a colour argument below 0: the colour stays (FUN_001a5d38's param_1 < 0)
const TO_COLOR := 1
const FROM_COLOR := 2
const HOLD := 2                           # the colour's frames past an end (DAT_0041a740 > 2)
const DIM_HOLD := 3                       # the brightness's frames at 0 (DAT_0041a744 < 3)
const DIM_TAIL := DIM_HOLD - 1            # ... of which these come after the dim's own frames (a dim of 30 ends at its 32nd step)
const DIM_MIN := 0.000999999931           # 0x3a83126e: the brightness a dim starts from at least
const LOAD_IN := 0x1e                     # FUN_001a7d08's fade in from black
const VS_IN := 0x3c                       # the battle load's VS set-up: from the colour in 60 frames

var color := Color(0, 0, 0)               # +0xb0 .. +0xb8 of DAT_00393bb0
var level := 0.0                          # DAT_0041a74c
var shown := 0.0                          # +0xe0: the share drawn this frame
var rate := 0.0                           # DAT_0041a748
var mode := 0                             # DAT_0041a738
var count := 0                            # DAT_0041a740
var done := false                         # DAT_0041a73c: a fade to the colour ended
var white := 0                            # DAT_0041a778: 2 for a fade to white (the GS copy's draw), 1 under a dim, else 0
var brightness := 1.0                     # DAT_0041a75c (+0x54)
var dimming := false                      # DAT_00421d88
var hold := false                         # DAT_00398f5c as a dim of more than one frame sets it: no new picture is shown until it is over
var dim_rate := 0.0                       # DAT_00421d8c
var dim_count := 0                        # DAT_0041a744
var curtain: Curtain                      # the game's curtain (GameFlow.curtain), which a battle load opens; null outside the arcade


static func f(x: float) -> float:
	return EeMem.f(x)


## FUN_001a5d38(r, g, b, mode, frames): a colour fade.  `r` < 0 keeps the colour (and a fade to it goes on from its share);
## mode 2 does nothing when nothing covers the picture (share 0, brightness 1).  frames 0 = one frame.
func start(r: float, g: float, b: float, fade_mode: int, frames: int) -> void:
	if r >= 0.0:
		color = Color(r, g, b)
	elif fade_mode == FROM_COLOR and shown == 0.0 and brightness == 1.0:
		return
	done = false
	count = 0
	rate = 1.0 if frames == 0 else f(1.0 / frames)
	mode = fade_mode
	if fade_mode == TO_COLOR:
		if r >= 0.0:
			level = 0.0
			white = 2 if r == 1.0 else 0
	elif fade_mode == FROM_COLOR:
		rate = -rate
		level = 1.0


## FUN_001a5ec0: one frame of the colour's fade (the scene manager, every frame); true while it runs.
func step() -> bool:
	shown = level
	if mode == 0:
		return false
	if mode == FROM_COLOR:
		brightness = 1.0
	level = StageAnim.fpu_add(level, rate)         # add.s on the EE's FPU (toward zero)
	if level <= 0.0:
		level = 0.0
		count += 1
		if count > HOLD:
			mode = 0
			rate = 0.0
			return false
	if level > 1.0:
		level = 1.0
		count += 1
		if count > HOLD:
			rate = 0.0
			done = true
			mode = 0
			return false
	return true


## FUN_001a5fc8: the colour's fade stops where it is.
func stop() -> void:
	rate = 0.0
	mode = 0


## FUN_001a5d20: no colour.
func clear() -> void:
	level = 0.0
	mode = 0


## FUN_001a6028(frames): the picture dims to black over `frames` frames (sc3_scene_goto's delay; FUN_00199dc0 passes at least 1).
func dim(frames: int) -> void:
	var b := clampf(brightness, DIM_MIN, 1.0)
	brightness = b
	white = 1
	dimming = true
	dim_rate = f(-b / maxi(frames, 1))
	dim_count = 0
	stop()
	if frames > 1:
		hold = true


## FUN_001a60c8: one frame of the dim; true while it runs (the scenes wait on it).
func dim_step() -> bool:
	if not dimming:
		return false
	brightness = StageAnim.fpu_add(brightness, dim_rate)
	if brightness >= 0.0:
		return true
	brightness = 0.0
	color = Color(0, 0, 0)
	dim_count += 1
	if dim_count < DIM_HOLD:
		return true
	dimming = false
	dim_rate = 0.0
	hold = false
	return false


## The dim over at once, black: a scene that starts without waiting it out (GameFlow.start_title, the remake's own way there).
func end_dim() -> void:
	if not dimming:
		return
	brightness = 0.0
	color = Color(0, 0, 0)
	dimming = false
	dim_rate = 0.0
	hold = false


## FUN_001a7d08 [A10 0x1a7cc8]'s fade (the battle load calls it with its music): a dimmed picture fades in from black in
## LOAD_IN frames; with a loading task of a kind above 0 (`tasked`: FUN_001ead08, a boss fights or a mode 10 / 0x10 / 0x13) the
## brightness is back at once (FUN_001a5ff0), so that the VS set-up's `vs_in` in the same frame does nothing; else that starts
## over, VS_IN frames, and the brightness comes back with the fade's first step.  [C code; C capture reload_standard1.json]
func load_in(tasked: bool) -> void:
	if brightness <= 0.0:
		start(0.0, 0.0, 0.0, FROM_COLOR, LOAD_IN)
		if tasked:
			undim()


## The battle load's VS set-up (FUN_001a7e70 [A10 0x1a7e30] at its counter's frame 0): from the colour in VS_IN frames.
func vs_in() -> void:
	start(KEEP, KEEP, KEEP, FROM_COLOR, VS_IN)


## FUN_001f1bf8: the curtain, if any, opens without its word.
func stop_curtain() -> void:
	if curtain:
		curtain.stop()


## FUN_001a5ff0: the full picture, no dim.
func undim() -> void:
	brightness = 1.0
	dimming = false
	dim_rate = 0.0
	hold = false


## The black over the picture (1 - brightness) and the colour's share drawn this frame.
func black() -> float:
	return clampf(1.0 - brightness, 0.0, 1.0)
