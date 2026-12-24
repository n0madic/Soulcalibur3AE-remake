class_name SelectPreview
extends RefCounted
## One side's 3D preview on the character select (docs/04 2.2.2 "The previews", "The camera and the preview placement"): the
## state machine of the preview task (`ｽﾓｰｸMan1` / `ｽﾓｰｸMan2`, FUN_00267d68 on +0x50: 2 reload, 0 load, 1 stand, 3 smoke flare,
## 4 fade in) with its smoke strength +0x74, its fade +0x78, the brightness of the fighter's light channel (FUN_001445d0)
## and the slide DAT_00528b28[side] (1 - the eased fade), and the placement of the side's fighter (sc3_charselect_main /
## FUN_002609f0: FUN_00265dc0 with the slide FUN_00265c50, FUN_0022c158, the facing FUN_00265f70) and its draw flags
## (FUN_001e1c20, `draw_flags`: the body and the weapon shown from state 4).  The preview fighter runs the
## common KH11 (`kh11`): its motion 0 picks the fighter's select motions 4k + 3 / 4k + 4 from bank 2, and 4k + 5 once
## +0x5254 reaches 3 (query 0x2f), which the select writes after the confirm (`select_words`).

## FUN_002609f0 / sc3_charselect_main: x = -+X_OFF - c.x, z = Z_BASE + c.z (P1 left)
const X_OFF := 0.36999997
const Z_BASE := 1.27
const EYE_Z := 2.8                        # the select camera's eye (0, 1, 2.8), looking along -z (FUN_00227240 / FUN_00133aa0)
const EYE := Vector3(0.0, 1.0, EYE_Z)
const TARGET := Vector3(0.0, 1.0, 0.0)
const PROJECTION := 617.68                # the AttentionCamera's projection distance at 448 lines (FUN_00134120)
const CHRPOS_SCALE := 0.01                # CHRPOS words are hundredths (FUN_00265dc0)
const CHRPOS_IDS := Vector2i(1, 0x54)     # the ids FUN_00265dc0 reads from CHRPOS; others take FUN_00265da0's FALLBACK
const FALLBACK := Vector3(0.0, 0.0, 0.099999994)
const SLIDE_SCALE := 3.0                  # FUN_00265dc0: FUN_00265c50(DAT_00528b28[side] x 3)
const SLIDE_Y := 0.28571427
const SLIDE_COS_MIN := 1e-05
const SLIDE_FLAT := -0.5                  # FUN_00265c50's slope when the facing's cosine is below SLIDE_COS_MIN
const FLARE_STEP := 0.083333336           # +0x74 a frame in state 3 (1/12)
const FLARE_END := 2.0                    # state 3 -> 4 once +0x74 passes it
const SMOKE_MAX := 2.25                   # FUN_0012f658's clamp of +0x74
const FADE_STEP := 0.05555556             # +0x78 a frame in state 4 (1/18)
const FADE_GATE := 0.099999994            # +0x74 falls once +0x78 passes it
const SMOKE_DROP := 0.0952381             # 2/21 a frame
const EASE_TURN := 0.75                   # the light (1 + sin(0.75 + 0.25 fade turns)) ^ 1.5 = (1 - cos(pi fade / 2)) ^ 1.5
const EASE_POWER := 1.5
## +0x5254 of the select's fighters: 2 from the select's set-up (FUN_002609f0), 3 once a confirmed side's fighter is placed
## (sc3_charselect_main side states 6 / 7); the common KH11's select motions start 4k + 5 at 3 (query 0x2f: +0x5254 >= 3).
const PLACED_CHOOSING := 2
const PLACED_CONFIRMED := 3
const F_PLACED := 0x5254
## FUN_001e1c20's words on a fighter: the body drawn (the model task +0x22d0 shows while +0x2334 is set, FUN_001e1878), the weapon
## drawn (the WPNMDL task +0x22d4 while +0x2338 is set and the weapon is in, +0x5354 = 5), and +0x233c (0 in the select).
const F_BODY_ON := 0x2334
const F_WEAPON_ON := 0x2338
const F_DRAW_3 := 0x233c
const POINT := 0x4450                     # the fighter's body point (the wind root's sample point)
const NO_WEAPON_IDS := [0x25, 0x2b, 0x2c, 0x2e]   # FUN_001e7320: in the select (FUN_001e6728) their weapon stays off

enum State { LOAD = 0, STAND = 1, RELOAD = 2, FLARE = 3, FADE = 4 }

var side := 0
var state := State.RELOAD
var smoke := 0.0                          # +0x74: the smoke's strength (the emitters' fade factor, select_smoke)
var fade := 0.0                           # +0x78
var light := 0.0                          # the factor of the fighter's light channel (FUN_001445d0, StageLights.FACTOR_FADE): the
                                          # fighter comes out of the dark opaque, its smoke added over it
var slide := 1.0                          # DAT_00528b28[side] (the task's +0x2c): 1 until the fade-in, 0 once settled
var hidden := false                       # +0x59: the side's select byte is 1 .. 5 (task flag 0x800)
var settled := false                      # +0x52: the side's select byte is 6 or more (its fighter confirmed)
var smoke_gone := false                   # state 4 with the smoke at 0: FUN_00129118 kills the task's children (the emitters)
var reloads := 0                          # +0x80: the reloads (the smoke's emitters die two reloads after their start)
var key: Variant = null                   # +0x5a / +0x5c: the fighter and variant of the last reload (FUN_00267728)
var facing := 0.0                         # the fighter's +0x43d4 as FUN_00265f70 left it (turns)
var placed := false                       # a confirmed side's fighter has been placed (side state 0xc follows)
var shown := false                        # FUN_001e1c20's argument as the task last gave it: the fighter's body and weapon drawn
var called := false                       # the task called FUN_001e1c20 this frame (states 0 / 1 / 4): its glare switch runs at once


func _init(s := 0) -> void:
	side = s


## One frame of FUN_00267d68.  loaded: the side's fighter is ready (sc3_fighter_ready(fighter, 1): model, weapon and +0x5360 in);
## model: its model is in (+0x5350 = 5), which state 0 waits for before state 1 waits for the rest; want: the fighter and variant
## the side's cursor shows (FUN_002676a0 / +0x2360); a change reloads once the old fighter is gone (the select releases it when
## the cursor moves, so it is not ready); select_byte: the side's state byte (FUN_0025faf8: 0 choosing, 7 / 8 / 0xc confirmed,
## 0xd no pick, 2 waiting); rate: DAT_00398f70.  States 0 and 1 hold the smoke at 1 and the fighter's draw flags off
## (`shown`, FUN_001e1c20(fighter, 0)); state 4 sets them to the select's flag for the side (`flag`, DAT_00528b30).  The task stays
## in state 4 once settled (the smoke at 0, the fade at 1, the slide 0) until the next reload.
func step(loaded: bool, want: Variant, select_byte: int, rate := 1.0, model := loaded, flag := true) -> void:
	hidden = select_byte >= 1 and select_byte <= 5
	settled = select_byte >= 6
	smoke_gone = false
	called = false
	if hidden:
		light = 1.0
	if loaded and state < State.RELOAD:
		state = State.FLARE
	if state != State.RELOAD and not loaded and want != key:
		state = State.RELOAD
	var s := 1.0
	match state:
		State.LOAD, State.STAND:
			if model:
				state = State.STAND
			shown = false
			called = true
			smoke = 1.0
		State.RELOAD:                            # FUN_00267728: the new fighter's key, the smoke's lists from the start (+0x84 = 0)
			key = want
			reloads += 1
			state = State.LOAD
		State.FLARE:
			smoke = clampf(StageAnim.fpu_add(smoke, StageAnim.chop(rate * FLARE_STEP)), 0.0, SMOKE_MAX)
			if not hidden:
				light = 0.0
			fade = 0.0
			if smoke > FLARE_END:
				state = State.FADE
		State.FADE:
			shown = flag
			called = true
			fade = clampf(StageAnim.fpu_add(fade, StageAnim.chop(rate * FADE_STEP)), 0.0, 1.0)
			var eased := ease_fade(fade)
			if not hidden:
				light = eased
			if fade > FADE_GATE:
				smoke = clampf(StageAnim.fpu_add(smoke, -StageAnim.chop(rate * SMOKE_DROP)), 0.0, SMOKE_MAX)
			smoke_gone = smoke == 0.0
			s = StageAnim.fpu_add(1.0, -eased)
	slide = s


## The fade-in curve of state 4: (1 + sin(EASE_TURN + fade / 4 turns)) ^ 1.5, 0 where the base is 0 (FUN_001009b8, the
## polynomial ln / exp FUN_00100e58 / FUN_00100d88 [L: their rounding]).
static func ease_fade(f: float) -> float:
	var b := StageAnim.fpu_add(EeMem.f(sin(TAU * StageAnim.fpu_add(StageAnim.chop(f * 0.25), EASE_TURN))), 1.0)
	return 0.0 if b == 0.0 else EeMem.f(exp(EASE_POWER * log(b)))


## FUN_00265c50(s3): the slide's offset for a slide amount s3 (= slide x 3) from the fighter's facing (turns, +0x43d4): z back by
## s3, y up by 0.2857 s3 and x along the slope -tan(|facing|) (P2: -|facing|), which sc3_charselect_main subtracts.
static func slide_offset(side_: int, s3: float, facing: float) -> Vector3:
	var a := absf(facing) if side_ == 0 else -absf(facing)
	var sn := EeMem.f(sin(TAU * a))
	var cs := EeMem.f(cos(TAU * a))
	var k := -EeMem.f(sn / cs) if cs >= SLIDE_COS_MIN else SLIDE_FLAT
	return Vector3(-StageAnim.chop(k * s3), StageAnim.chop(s3 * SLIDE_Y), -s3)


## The stand of `side_`'s fighter: x = -+0.37 - c.x, y = c.y, z = 1.27 + c.z, c = the fighter's CHRPOS record (`chrpos`: the
## select_ui.glb rows [id, P1 x y z, P2 x y z] by fighter id, hundredths; FALLBACK outside 1 .. 0x54 or without a record) plus
## slide_offset(slide x 3) from the facing the fighter had (`facing`, turns).
static func stand(side_: int, id: int, chrpos: Array, slide_: float, facing: float) -> Vector3:
	var c := FALLBACK
	if id >= CHRPOS_IDS.x and id <= CHRPOS_IDS.y and id < chrpos.size() and (chrpos[id] as Array).size() >= 7:
		var r: Array = chrpos[id]
		var o := 1 + 3 * side_
		c = Vector3(StageAnim.chop(float(r[o]) * CHRPOS_SCALE), StageAnim.chop(float(r[o + 1]) * CHRPOS_SCALE),
				StageAnim.chop(float(r[o + 2]) * CHRPOS_SCALE))
	var d := slide_offset(side_, StageAnim.chop(slide_ * SLIDE_SCALE), facing)
	c = Vector3(StageAnim.fpu_add(c.x, d.x), StageAnim.fpu_add(c.y, d.y), StageAnim.fpu_add(c.z, d.z))
	return Vector3(StageAnim.fpu_add(-X_OFF if side_ == 0 else X_OFF, -c.x), StageAnim.fpu_add(c.y, 0.0),
			StageAnim.fpu_add(c.z, Z_BASE))


## FUN_00265f70: the facing (turns) that turns a fighter at `pos` toward the eye, -atan2(x, 2.8 - z).
static func facing_of(pos: Vector3) -> float:
	return -EeMem.f(atan2(pos.x, StageAnim.fpu_add(EYE_Z, -pos.z)) / TAU)


## The vertical field of view (degrees) of the select camera: BoutCamera.fov_of, about 38.91.
static func fov_degrees() -> float:
	return BoutCamera.fov_of(PROJECTION)


## The motion tables of a preview fighter: the common KH11 (`select_kh11`: select_motions.glb extras.sc3_kh11, a2/0037's MOTION
## chunk 0 = a5/0000's KH11, which FUN_001e1db8 sets: the select's loader skips the fighter's own, docs/04 2.2.2), the fighter's
## own pack in bank 0 (`own_kh11`: its motions glb's sc3_kh11 frames and bone names), the select's pack in bank 2.
static func kh11(select_kh11: Dictionary, own_kh11: Dictionary, id: int, res: int, k: int, w: int) -> Dictionary:
	var kh := select_kh11.duplicate()
	kh.frames = own_kh11.get("frames", [])
	kh.select_frames = select_kh11.get("frames", [])
	kh.bones = own_kh11.get("bones", select_kh11.get("bones", []))
	kh.fighter_id = id
	kh.resource_id = res
	kh.variant = k
	kh.weapon = w
	return kh


## The select's words on a preview fighter (`fm`) each frame: the scene and +0x5254 (PLACED_CHOOSING, PLACED_CONFIRMED once the
## side's fighter is confirmed and placed).
static func select_words(fm: FighterMotion, confirmed: bool) -> void:
	fm.m.w32(MotionVM.g(MotionVM.G_SCENE), MotionVM.SCENE_SELECT)
	fm.m.w32(fm.f + F_PLACED, PLACED_CONFIRMED if confirmed else PLACED_CHOOSING)


## FUN_001e1c20(fighter, on, -1, -1) in the select scene (FUN_001e6728 holds): +0x2334 = on, +0x2338 = on but 0 for the fighter
## ids of NO_WEAPON_IDS, +0x233c = 0.  +0x2338 also turns the weapon's glare on (GlareMan, the WEAP package's chunk 2:
## WeaponGlare, run by SelectView3D._glare_frame).
static func draw_flags(fm: FighterMotion, on: bool) -> void:
	var v := int(on)
	fm.m.w32(fm.f + F_BODY_ON, v)
	fm.m.w32(fm.f + F_WEAPON_ON, 0 if fm.m.s16(fm.f + MotionVM.F_ID) in NO_WEAPON_IDS else v)
	fm.m.w32(fm.f + F_DRAW_3, 0)


## The select's globals on the previews' bout: the memory profile 0 (sc3_start_battle's fighter blocks, FUN_0019e9e0 ->
## FUN_001a8b10(0)) and the world stopped (the select's set-up FUN_0025fdd8 [B03] calls FUN_001ddbb0), so each preview's 2ND task
## skips the hit reaction and runs its tail (SelectView3D._task_2nd).  [C code, A10 0x19ec00 / 0x2604d8]
static func select_globals(bout: Bout) -> void:
	bout.m.w16(MotionVM.g(MotionVM.G_MODE), 0)
	bout.round.world_stop()


## The wind root's sample for a preview (FUN_001efc38 for the side's fighter DAT_0041b310[side]): the sum at its point +0x4450
## (the previous frame's: the root runs before the fighters' tasks), the ring-edge level 0 outside the battle (the music
## manager is off, FUN_001bca48).  [C code; L: the level]
static func wind_at(root: StageWind, fm: FighterMotion) -> Vector3:
	var m := fm.m
	return root.sample(Vector3(m.f32(fm.f + POINT), m.f32(fm.f + POINT + 4), m.f32(fm.f + POINT + 8)))


## FUN_0022c158: the select's placement of a fighter at `pos`: the position words (+0x4420 .. and +0x4450 ..), +0x3d70 = x and
## the velocities +0x438c / +0x4390 / +0x4394 zeroed.
static func put(fm: FighterMotion, pos: Vector3) -> void:
	for k in 3:
		fm.m.wf(fm.f + MotionVM.F_POS + 4 * k, pos[k])
		fm.m.wf(fm.f + 0x4450 + 4 * k, pos[k])
	fm.m.wf(fm.f + 0x3d70, pos.x)
	for o in [0x438c, 0x4390, 0x4394]:
		fm.m.wf(fm.f + o, 0.0)


## FUN_001e3250 (FighterMotion.turn) on the preview fighter.
static func turn(fm: FighterMotion, turns: float) -> void:
	FighterMotion.turn(fm.m, fm.f, turns)


## FUN_00265f70: the fighter's facing +0x43d4 = facing_of(its position words), alone (+0x439c keeps what FUN_001e3250 left).
func face_eye(fm: FighterMotion) -> void:
	facing = facing_of(fm.position())
	fm.m.wf(fm.f + MotionVM.F_FACING, facing)


## One frame of the select's placement of this side's fighter `fm` (fighter `id`, CHRPOS rows `chrpos`; `ready`:
## sc3_fighter_ready(fighter, 1), or the Legend mode's other side, FUN_0025b9d0), sc3_charselect_main by the side state
## [C disassembly, B03 0x2627f4 .. 0x262994 and the states 6 / 7]:
## * choosing (state 0): at its stand with the slide (FUN_00265dc0 reads the facing the frame found), while not ready by FUN_0022c188
##   (the facing +-0.038 turns, at once replaced: FUN_00265f70, then FUN_001e3250 with it), when ready by FUN_0022c158 and
##   FUN_001e3250 with the old facing; then FUN_00265f70 turns it toward the eye;
## * confirmed (states 6 / 7), while not ready: at its stand with the slide as it still is (the select zeroes the slide only when
##   ready), facing the eye from the position it had (FUN_00265f70 before FUN_0022c158); then FUN_00265f70 from the new one; in the
##   frame it is ready: the slide 0, at its bare stand (FUN_0022c158) keeping that facing (FUN_001e3250 with +0x43d4), +0x5254 = 3
##   (`placed`); so the walk back starts facing the eye from the last placement before, which a confirm during the slide or the
##   load leaves off the bare stand [C capture, 2026-11-22: the versus incumbent, ready two frames after its last placement at
##   (-1.0055, 0, -1.69) with the slide 1, walked from (-0.31, 0, 1.31) facing 0.0350636];
## * state 0xc (`placed`): only the select's words; its motions move it.
## A choosing frame clears `placed` (a side back from the stage select is placed again at its next confirm); reset it for a new
## fighter.
func place_fighter(fm: FighterMotion, id: int, chrpos: Array, confirmed: bool, ready := true) -> void:
	if confirmed and placed:
		select_words(fm, true)
		return
	select_words(fm, false)
	facing = fm.facing()                          # the fighter's +0x43d4 as the frame finds it (its motions may turn it)
	if not confirmed:
		placed = false
		var pos := stand(side, id, chrpos, slide, facing)
		put(fm, pos)
		if ready:
			turn(fm, facing)
		else:
			face_eye(fm)
			turn(fm, facing)
		face_eye(fm)
		return
	if not ready:
		var pos := stand(side, id, chrpos, slide, facing)
		face_eye(fm)
		put(fm, pos)
		turn(fm, facing)
	face_eye(fm)
	if ready:
		slide = 0.0
		put(fm, stand(side, id, chrpos, 0.0, facing))
		turn(fm, facing)
		select_words(fm, true)
		placed = true
