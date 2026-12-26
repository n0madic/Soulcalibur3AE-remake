class_name LightZones
extends RefCounted
## The level of the fighters' lights that the stage's ground and a fall set (docs/formats/stage-geometry.md 6 "Light zones",
## docs/formats/root-a4.md 4.1): the evaluator's factor +0x10c of a fighter's channel (StageLights.FACTOR_LEVEL).  The world step
## moves it by the ground polygon's light nibble (`step`, FUN_001bddf0), the wind root lowers it for a fighter far below the
## arena (`fall`, FUN_001f0648), later in the frame.  [C code; C data; C save states]

const MGR := StagePush.MUSIC_LEVELS       # the struct 0x425be0, + 4 x side:
const LEVEL := 0x1a0                      # f32: the level, 1 at the stage set-up (FootSteps.stage_setup)
const ARRIVED := 0x1a8                    # the first of a zone's two ramps is over
const LAST := 0x1b0                       # the last zone but 0: what the eye comes back from
const ZONE := 0x1c8                       # the polygon's nibble, word +0xc bits 12..15 (StagePush._ring_levels; 15 keeps it)
const BEFORE := 0x200                     # the zone of the step before
const SIZE := 0x208

const DARK := 1
const BRIGHT := 2

## 0x425390 + 0x24 x (stage id & 31): the levels {normal, dark, bright, overshoot out of the dark, the dark's rest, undershoot out
## of the bright, the bright's rest} and the divisors of a frame's step on the way to an extreme and to a rest.
const LEVELS := [1.0, 0.5, 1.75, 1.1999999, 0.9, 0.79999995, 1.25, 10.0, 100.0]
const STAGE_LEVELS := {19: {1: 0.84999996}, 24: {1: 0.9, 4: 0.90999997}}        # the rows that differ, by index
enum {NORMAL, LOW, HIGH, OVER, LOW_REST, UNDER, HIGH_REST, FAST, SLOW}
const NEAR := 0.0099999998                # an extreme is reached within this

## FUN_001f0648's fall: {depth below the arena where it starts, where it ends, the most it takes off the level} by stage id.
const FALL := {depth = 2.0, floor = 10.0, most = 0.5}
const FALL_WHOLE := {depth = 2.0, floor = 10.0, most = 1.0}
const FALL_NEAR := {depth = 1.0, floor = 7.6499996, most = 0.95}
const FALL_SHALLOW := {depth = 0.19999999, floor = 1.0, most = 1.0}
const WHOLE_STAGES := [2, 8, 13, 14, 15, 18, 19, 20, 21, 23, 25]
const NEAR_STAGES := [3, 4, 9, 10, 11, 12, 16, 22]
const SHALLOW_STAGE := Vector2i(0x10, 1)  # stage id and layout


static func levels(stage_id: int) -> Array:
	var row := LEVELS.duplicate()
	var own: Dictionary = STAGE_LEVELS.get(stage_id & 0x1f, {})
	for k in own:
		row[k] = own[k]
	return row


## FUN_001bddf0 for the fighter of `side`: into a zone the level runs to its extreme by a tenth of the way a frame, then rests by
## a hundredth towards the zone's rest; back on common ground it overshoots the other way first, then goes to 1.
static func step(m: EeMem, side: int, stage_id: int) -> void:
	var at := MotionVM.g(MGR) + 4 * side
	var zone := m.s32(at + ZONE)
	if m.s32(at + BEFORE) != zone:
		m.w32(at + ARRIVED, 0)
	var row := levels(stage_id)
	var from := m.s32(at + LAST)
	if zone == DARK:
		_ramp(m, at, row, row[LOW], row[LOW_REST], row[LOW], row[LOW_REST])
		m.w32(at + LAST, DARK)
	elif zone == BRIGHT:
		_ramp(m, at, row, row[HIGH], row[HIGH_REST], row[HIGH_REST], row[HIGH])
		m.w32(at + LAST, BRIGHT)
	elif from == DARK:
		_ramp(m, at, row, row[OVER], row[NORMAL], row[NORMAL], row[HIGH])
	elif from == BRIGHT:
		_ramp(m, at, row, row[UNDER], row[NORMAL], row[UNDER], row[HIGH])
	m.w32(at + BEFORE, zone)


## One frame of the ramp to `extreme`, then, once there, of the one to `rest` within `low` .. `high`.
static func _ramp(m: EeMem, at: int, row: Array, extreme: float, rest: float, low: float, high: float) -> void:
	var first := m.s32(at + ARRIVED) == 0
	var v := m.f32(at + LEVEL)
	var way := StageAnim.fpu_add(EeMem.f(extreme if first else rest), -v)
	v = StageAnim.fpu_add(v, EeMem.f(way / (row[FAST] if first else row[SLOW])))
	v = clampf(v, row[LOW] if first else low, row[HIGH] if first else high)
	m.wf(at + LEVEL, v)
	if first and absf(StageAnim.fpu_add(m.f32(at + LEVEL), -EeMem.f(extreme))) < NEAR:
		m.w32(at + ARRIVED, 1)


## The factor +0x10c of the lights of the fighter of `side` at the frame's end: the zone's level, or the fall's in its place.
static func level(m: EeMem, side: int, body_y: float) -> float:
	var lit := fall(body_y, m.s32(MotionVM.g(RoundFlow.G_STAGE)), m.s32(MotionVM.g(Bout.G_LAYOUT)))
	return lit if lit >= 0.0 else m.f32(MotionVM.g(MGR) + 4 * side + LEVEL)


## FUN_001f0648: the level of a fighter whose body point (+0x4454) is at the height `y`, or -1 where the fall leaves the level.
static func fall(y: float, stage_id: int, layout: int) -> float:
	var row := FALL
	if Vector2i(stage_id, layout) == SHALLOW_STAGE:
		row = FALL_SHALLOW
	elif stage_id in WHOLE_STAGES:
		row = FALL_WHOLE
	elif stage_id in NEAR_STAGES:
		row = FALL_NEAR
	var top := -EeMem.f(row.depth)
	if y >= top:
		return -1.0
	var share := EeMem.f(1.0 / StageAnim.fpu_add(EeMem.f(row.floor), top))
	return StageAnim.fpu_add(1.0, -clampf(StageAnim.chop(StageAnim.fpu_add(top, -y) * share), 0.0, EeMem.f(row.most)))
