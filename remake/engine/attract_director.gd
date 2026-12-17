class_name AttractDirector
extends RefCounted
## The attract demo's director (A10 FUN_001a7538, B03 FUN_001a7578; docs/09 9.1), a task that runs while the demo sub-mode
## DAT_00419d1c is 1 or 2.  Ported as far as it touches the fighters' life: in the intro (phase 1, frame 0) both fighters'
## maximum life becomes 1e6 (damage scale 0, "infinite life"), at fight frame 1200 P2's becomes 240 and its life
## min(240, scale) = 1.0, so P2's next hit is a K.O.  The game runs it after the phase timer's step: the frame whose timer is
## 1200 already shows the new life (checked on every demo bout of motion_world2 / motion_world4).
## The demo's end [C code, B03 FUN_001a7578, 2026-11-22]: in every phase, once the phase timer DAT_0041972c reaches 2400 or P1 is
## rung out (fighter +0x23a3), the director calls FUN_0019b9b8(0x1e, 1), the ranking scene 0x0a after the fade (`over`; the game
## flow's GameFlow.bout_done); in phase 5 the timer jumps from frame 443 to 2400, so the bout ends with the victory scene.
## The camera [C code; C capture camera_director2.json, both bouts]: phase 1 and phase 2 run the director's mode 7 at their frame 0
## (the showcase, ThrowCamera.showcase_start) and this task asks the showcase's sub-modes through DAT_005237b4 (REQUESTS); in
## phase 1 it draws two opaque black bands 640 x 64 at y 0 and 384 every frame (FUN_00123608, colour 0xff000000: `bands`).
## The brains' levels [C code + capture ai_attract3.json]: at phase 2's frames 0 / 300 / 720 / 900 both brains' levels
## (FUN_0022c8a0 / FUN_0022c918, LEVELS), after the fight start's reset of the same frame; without the bout's AI nothing.
## The profile panels [C code A10 0x1a7538]: with the request 6 (phase 2's frame 480) a PROFILE task on P2 for 300 frames, with
## the request 8 (phase 5's frame 0) the earlier task killed and one on P1 for 600 (FUN_001ebcb0 [B03 0x1eb7c8]: PROFILEK with
## the Legend rank set and the fighter's +0x22c6 1, ProfilePanel); phase 1's frame 0 forgets the task (DAT_005237c4 = 0).  The
## task is the director's child: its update runs after this one, from the frame that makes it (`panel`).
## Not ported: the life bar's colour FUN_001ea6c0.

const INFINITE_LIFE := 1e6                # FUN_001ea4d8's "no limit": the maximum life from which the scale is 0
const DROP_FRAME := 1200                  # phase 2's frame of the life drop (0x4b0)
const MAX_LIFE := 0x3a08                  # fighter: the maximum life, the life per 240 (+0x3a00) and its inverse the damage scale
const LIFE_PER_UNIT := 0x3a00
const DAMAGE_SCALE := 0x3a04
const LIFE := 0x3a0c
const FULL := 240.0
const MIN_MAX_LIFE := 0.01
const END_FRAME := 0x960                  # the phase timer's frame that ends the demo (2400)
const VICTORY_JUMP := 0x1bb               # phase 5's frame from which the timer jumps to END_FRAME (443)
const RING_OUT := 0x23a3                  # fighter: rung out (s8)
## The showcase's requests (CameraDirector.REQUEST) by phase: [phase frame, sub-mode]: the intro's arena sweep 5, the fight's
## free shots -1, P2's slow turn 6, the free shots, P1's slow turn 7, the victory's 8.
const REQUESTS := {1: [[0, 5]], 2: [[0, -1], [0x1e0, 6], [0x2d0, -1], [900, 7]], 5: [[0, 8]]}
const LEVELS := {0: [3, 3], 0x12c: [4, 4], 0x2d0: [5, 5], 900: [5, 3]}   # phase 2's frame -> P1's, P2's level
const BANDS := [Rect2(0, 0, 640, 64), Rect2(0, 384, 640, 64)]   # phase 1's bands on the 640 x 448 screen
## The profile panels by phase: [phase frame, side, frames] (FUN_001ebcb0's fighter and hold).
const PANELS := {2: [[0x1e0, 1, 300]], 5: [[0, 0, 600]]}
const F_SIDE := 0x22c6                    # fighter: 1 for PROFILEK (P1 of every attract bout, FUN_001b16c0; Bout.attract_sides)
const PROFILEK_SIDE := 1

var vm: MotionVM
var m: EeMem
var fighters := PackedInt32Array([MotionVM.P1, MotionVM.P2])
var over := false                         # the demo has ended (FUN_0019b9b8)
var bands := false                        # phase 1's BANDS drawn this frame
var ai: Ai = null                         # the bout's computer players (Bout.enable_ai), whose levels it sets
var panel: ProfilePanel = null            # the live profile task (DAT_005237c4), null once it is dead
var legend_record := {}                   # the Legend table's record of the boss bout's rank (PROFILEK; Bout.attract_sides)


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m


## One frame (after RoundFlow.step has counted the phase timer).
func step() -> void:
	bands = false
	if not RoundFlow.in_demo(vm):
		return
	var phase := vm.gs32(RoundFlow.G_PHASE)
	var t := vm.gs32(RoundFlow.G_PHASE_TIME)
	for r: Array in REQUESTS.get(phase, []):
		if t == r[0]:
			CameraDirector.set_request(m, r[1])
	bands = phase == 1
	if phase == 1 and t == 0:
		panel = null
		for f in fighters:
			set_max_life(m, f, INFINITE_LIFE)
	elif phase == 2 and t == DROP_FRAME:
		var p2 := fighters[1]
		set_max_life(m, p2, FULL)
		var scale := m.f32(p2 + DAMAGE_SCALE)
		m.wf(p2 + LIFE, FULL if FULL < scale else scale)
	elif phase == 5 and t == VICTORY_JUMP:
		m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), END_FRAME)
	if phase == 2 and ai != null and LEVELS.has(t):
		for side in 2:
			var b := AiBrain.brain(side)
			ai.brains.set_level(b, LEVELS[t][side])
			ai.brains.set_level2(b, LEVELS[t][side])
	for q: Array in PANELS.get(phase, []):
		if t == q[0]:
			panel = make_panel(fighters[q[1]], q[2])     # the earlier task killed (+0xe = 4; its destructor clears the pointer)
	if m.s8(fighters[0] + RING_OUT) != 0 or vm.gs32(RoundFlow.G_PHASE_TIME) >= END_FRAME:
		over = true
	if panel:                                         # the child task's update
		panel.step()
		if panel.dead:
			panel = null


## FUN_001ebcb0(fighter `f`, `frames`): PROFILEK when the Legend rank DAT_0041a7f0 is set and `f`'s +0x22c6 is 1, else PROFILE.
func make_panel(f: int, frames: int) -> ProfilePanel:
	var rank := vm.gs8(RoundFlow.G_LEGEND_RANK)
	var k := rank != 0 and m.u8(f + F_SIDE) == PROFILEK_SIDE
	return ProfilePanel.new(m.s16(f + MotionVM.F_ID), frames, k, rank, legend_record if k else {})


## FUN_001ea4d8 (the maximum life of fighter `f`): at least 0.01; from 1e6 on the scale is 0 and the life per 240 is 1, else
## the scale is 240 / max and the life per 240 max / 240.  (The life bar's colour FUN_001ea6c0 is display.)  The Legend mode's
## bout set-up calls it too (Legend.max_life).
static func set_max_life(mem: EeMem, f: int, max_life: float) -> void:
	var mx := max_life if max_life >= MIN_MAX_LIFE else MIN_MAX_LIFE
	mem.wf(f + MAX_LIFE, mx)
	if mx >= INFINITE_LIFE:
		mem.wf(f + LIFE_PER_UNIT, 1.0)
		mem.wf(f + DAMAGE_SCALE, 0.0)
	else:
		mem.wf(f + DAMAGE_SCALE, EeMem.f(FULL / mx))
		mem.wf(f + LIFE_PER_UNIT, EeMem.f(mx / FULL))
