class_name CrossFade
extends RefCounted
## The picture cross-fade X-Fade (docs/05 3.3 "The picture cross-fade"; FUN_0014e368, the same address in A10 and B03): the
## picture is copied once and the copy is drawn over the next frames with an alpha falling from 1 to 0.  [C code; the frames and
## the copies C capture xfade_attract1.json .. xfade_attract3.json, tools/xfade_capture.py]
##
## * `start` = FUN_0014e368(frames, DAT_0041ac54 the CROSSFADE pool): only while a cross-fade runs (DAT_0039b8d0) or the
##   renderer's copy state (+0xef of DAT_00393bb4) is idle (0) or done (0xff); it creates the task "X-Fade" (priority 20000,
##   after the battle task: one started by a phase change inits in the same frame) with its frames (+200).
## * Its init FUN_0014e208 sets the busy flag DAT_0039b8d0 and the display hold DAT_00398f5c (the frame is not shown: FUN_0010ef68
##   keeps the last one up, sc3_frame skips its clear FUN_0012c718), saves the renderer's +0xe8 and the frame pacing DAT_00398f57;
##   in the same pass the first update FUN_0014e1c0 asks for the copy (+0xef = 5) and turns the pacing off.  The end of sc3_frame
##   (FUN_0012f0d0) stores the frame buffer (+8 of the renderer, 640 x 448 PSMCT24) into the pool and sets +0xef = 0xff.
## * The next frame FUN_0014e030 sees the copy: the hold off, a sprite of the copy on the task (FUN_001293c8(task, 0x44, ...):
##   640 x 448 at (0, 0), depth 0.0811, after the 2D texts' order entries; colour 1, alpha 1) and the elapsed frames +0xc0 at 1.
## * FUN_0014df88 each frame after: elapsed += DAT_00398f70 (1 with the pacing off), alpha +0x9c = 1 - elapsed / frames while
##   elapsed <= frames (28/30 .. 0 after the first 1), then the task ends (+0x25); its end FUN_0014e260 restores +0xe8 and the
##   pacing (when still 0) and clears the busy flag, also while another X-Fade runs.
## What the copy holds: the picture last shown, the 2D texts included (the battle load's VS screen at a bout's start, the fight
## with DEMONSTRATION and CREDIT(S) at phase 5) [C capture]; at an attract bout's cut from its intro to the fight it held the
## intro's 3D and black bands without the texts [C capture xfade_attract3.json; why: H, the port copies the picture shown].
## The callers: sc3_battle_set_phase (RoundFlow.set_phase), each entrance (RoundFlow.entrances), Night Terror's return
## (RoundFlow.ring_return), the battle load's end (BattleLoad, `LOAD_FRAMES`), the continue and the Standard ending
## (GameFlow); FUN_00225388 [A10 FUN_00225870] at a format-0 camera track's cut after a type-2 record in the views' mode 7
## (ThrowCamera._play_keys); FUN_00309f10's 10 frames (a console screen's task, no reference to its creator) and the scene
## event 4039 (only a3 scenes the arcade does not play) never run [C code].  FUN_0014e2b8 (an external alpha) has no caller in
## the arcade's flow [L].  The copy and the sprites are the host's (viewer/cross_fade_view.gd): `on_copy` takes the picture,
## `hold` shows it alone, `alphas` are the sprites.

const FRAMES := 30.0                     # 0x41f00000
const LOAD_FRAMES := 60.0                # 0x42700000: the battle load's end (FUN_001eae28's state 3)
const COPY_IDLE := 0                     # renderer +0xef: no copy asked for yet
const COPY_ASKED := 5                    # FUN_0014e1c0
const COPY_DONE := -1                    # 0xff: FUN_0012f0d0 stored the frame
const STEP := 1.0                        # DAT_00398f70: the frame step (1 with the pacing off)
const COLOUR_SCALE := 128.0              # FUN_00110128's vf27.y: the render context's +0x384 = clamp(brightness +0x410 x 128, 0, 128)
const COLOUR_MAX := 255.0                # its vf26 (0x391f80)

enum Stage { NEW, WAIT, FADE, DONE }

var copy_state := COPY_IDLE              # +0xef of the renderer
var busy := false                        # DAT_0039b8d0
var hold := false                        # DAT_00398f5c (only the X-Fade's share of it): the frame is not shown
var copy_now := false                    # the frame just stepped ends with the copy (FUN_0012f0d0's store)
var copies := 0                          # the copies made so far
var tasks: Array[Dictionary] = []        # {stage, frames, elapsed, alpha}
var bound := false                       # a running bout steps it (RoundFlow.use_xfade), else its owner (GameFlow)
var on_copy := Callable()                # () -> void: the host takes the copy (CrossFadeView: the picture last shown)
var bands_only := false                  # the next copy holds the intro's black bands but none of the 2D lines drawn in them: an attract
										 # bout's cut from the intro to the fight, in all 6 captured copies (xfade_attract3 / 4); why: H; cleared by the copy
var older := false                       # the next copy is the picture before the last one (the host keeps the last two while it is set):
										 # the game's render shows the battle load's lift (BattleLoad state 2, count 2) a frame after its
										 # word, the port's in the same frame [L]; frame_end clears it


## FUN_0014e368: a cross-fade of `frames` frames; false when the renderer's copy is busy for another (+0xef 5 with no X-Fade).
func start(frames := FRAMES) -> bool:
	if not (busy or copy_state == COPY_IDLE or copy_state == COPY_DONE):
		return false
	tasks.append({"stage": Stage.NEW, "frames": frames, "elapsed": 0.0, "alpha": 0.0})
	return true


## One pass of the task list over the X-Fade tasks.
func step() -> void:
	for t in tasks:
		match t.stage:
			Stage.NEW:                       # FUN_0014e208, then FUN_0014e1c0 in the same pass
				busy = true
				hold = true
				copy_state = COPY_ASKED
				t.stage = Stage.WAIT
			Stage.WAIT:                      # FUN_0014e030
				if copy_state == COPY_DONE:
					hold = false
					t.elapsed = 1.0
					t.alpha = 1.0
					t.stage = Stage.FADE
			Stage.FADE:                      # FUN_0014df88
				t.elapsed += STEP
				if t.elapsed <= t.frames:
					t.alpha = 1.0 - t.elapsed / t.frames
				else:
					t.stage = Stage.DONE
	var keep: Array[Dictionary] = []
	for t in tasks:
		if t.stage != Stage.DONE:
			keep.append(t)
	if keep.size() < tasks.size():
		busy = false                         # FUN_0014e260
	tasks = keep


## The end of the frame (sc3_frame after the flip, FUN_0012f0d0): an asked copy is made.
func frame_end() -> void:
	copy_now = copy_state == COPY_ASKED
	if copy_now:
		copy_state = COPY_DONE
		copies += 1
		if on_copy.is_valid():
			on_copy.call()
		older = false
		bands_only = false


## The sprites drawn this frame: each fading task's alpha (+0x9c: the inline sprite record's A, `gs_alpha` packs it).
func alphas() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for t in tasks:
		if t.stage == Stage.FADE:
			out.append(t.alpha)
	return out


## The GS alpha (in units of 1.0 = 0x80) a sprite of alpha `a` draws with: the generic sprite routine FUN_00110128 (the draw
## table 0x392028 entry 2, the X-Fade task's +0xc) packs the record's RGBA (+0x20 .. +0x2c; the task's +0x90 .. +0x9c, its inline
## record at +0x70) as VFTOI0(min(max(c x vf27.y, 0), 255)): x 128, truncated.  ALPHA_2 0x44 then mixes (Cs - Cd) A >> 7 + Cd.
## [C code: B03 0x110350 vmuly, 0x1103bc vftoi0; the render context's brightness +0x410 = 1 and +0x384 = 128 in the save states, docs/05 3.3]
static func gs_alpha(a: float) -> float:
	return floorf(clampf(a * COLOUR_SCALE, 0.0, COLOUR_MAX)) / COLOUR_SCALE


## Every task gone.
func clear() -> void:
	tasks.clear()
	busy = false
	hold = false
	copy_now = false
