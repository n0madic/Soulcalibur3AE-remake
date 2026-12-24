class_name CameraShake
extends RefCounted
## The camera shake the motion scripts start (commands 15 / 16 / 17, the sixth argument of 6022 / 6025 and of 2018 / 2019), ported from the B03 code
## op by op and equal to the game's captures bit for bit (docs/05-rendering-audio-ui.md 3.2 "The shake").  One shake for the whole
## bout: its state lies in the camera views object (CameraDirector.VIEWS) and each update writes the root's +0x300 / +0x304 / +0x308
## (across, up, along), which move the drawn view (CameraBlend.transform) whatever sub-camera holds it, not the eye the logic reads.
##
## A start (FUN_00227580 / FUN_002275f8 / FUN_00227670, an axis each) only sets the axis' decay and its pending amplitude (3/4 of the
## asked one); the next update (`step`, FUN_002276e8, once a frame before the root's blend) takes all three pending ones, so a new
## shake ends the other axes', then turns the sign and decays on every second frame of the frame counter.  No random draw.
## Three effect tasks blend the root with the shake once more for the view's axes and leave the moved eye and target in it until the
## next frame's blend: the spark mesh's init (B03 FUN_002a5858: BoutCameras.shake_blend) and two the arcade never starts (commands
## 6004 / 6013, FUN_002b1288 / FUN_002b1a30).

const AXES := 3                          # 0 across the view (command 15), 1 up (16, 6022, 6025), 2 along it (17)
const CURRENT := 0x70                    # one float per axis (the fourth, 1.0, is never read)
const PENDING := 0x80
const ON := 0x90
const HELD := 0x98                       # updates since the last turn (written, not read)
const PARITY := 0x9c                     # the counter's bit 0 that holds the sign (0: no writer)
const INVERT := 0xa0                     # holds it on the other bit
const INVERT_ASKED := 0xa4               # a new INVERT (+0xa8) for the next update; no arcade writer
const INVERT_NEXT := 0xa8
const DECAY := 0xb0
const FRESH := 0xc0                      # pending amplitudes wait
const STEPS := 0xc4
const WRITTEN := 0xc8                    # STEPS at the last write into the root
const STATE_END := 0xd0

const ROOT_FIRST := 0x314                # the root's word of the third update of a shake alone (the view matrix' +0xc sign)
const START_SHARE := 0.75
const DECAY_ONLY := -1.0                 # an amplitude below it: the axis' decay alone
const ONLY_DECAY_ARG := -1               # commands 15 .. 17 pass -100 for it
static var STOP_MIN := EeMem.f(0.0069999998)      # an amplitude up to it stops the shake (0x3be56041)
static var END_MIN := EeMem.f(CameraBlend.SHAKE_MIN)      # 0x3a03126e: a smaller one is over
static var DECAY_POWER := EeMem.f(1.1999999)      # 0x3f999999: 60 / 50 (the 50 Hz path decays by the factor itself)

const IDS := {15: 0, 16: 1, 17: 2}       # command -> axis
const IMPACTS := [6022, 6025]            # their argument 5 / 1000 (up), the decay of command 16
const IMPACT_ARGS := 6
const UP := 1
## Command 6022 does nothing for the fighter id 0x2a (no arcade fighter).
const NO_IMPACT_ID := 0x2a
static var DECAYS := [EeMem.f(0.5), EeMem.f(0.65), EeMem.f(0.5)]     # DAT_004197f8 / _fc / _800: a command without its own


static func at() -> int:
	return CameraDirector.g(CameraDirector.VIEWS)


## The views object with the shake's state in `m`, made (reset) when the bout has none yet.
static func ready(m: EeMem) -> int:
	var v := at()
	if not m.has(v, STATE_END):
		m.alloc(v, STATE_END)
		reset(m)
	return v


## FUN_00227b00 (the views' creation): everything 0 but the fourth components; PARITY, STEPS and WRITTEN stay.
static func reset(m: EeMem) -> void:
	var v := at()
	for o in [CURRENT, PENDING, DECAY]:
		for i in AXES:
			m.w32(v + o + 4 * i, 0)
		m.wf(v + o + 4 * AXES, 1.0)
	for o in [ON, HELD, INVERT, INVERT_ASKED, INVERT_NEXT, FRESH]:
		m.w32(v + o, 0)


## FUN_00227580 (axis 0), FUN_002275f8 (1), FUN_00227670 (2).  A weaker shake than the axis' current amplitude is dropped, one
## at most STOP_MIN ends every axis at the next update.
static func start(m: EeMem, axis: int, amplitude: float, decay: float) -> void:
	var v := ready(m)
	var i := 4 * axis
	if amplitude < DECAY_ONLY:
		m.wf(v + DECAY + i, decay)
		return
	if absf(amplitude) <= STOP_MIN:
		m.w32(v + ON, 0)
		return
	if absf(amplitude) < absf(m.f32(v + CURRENT + i)):
		return
	m.wf(v + DECAY + i, decay)
	m.w32(v + STEPS, 0)
	m.w32(v + FRESH, 1)
	m.w32(v + ON, 1)
	m.wf(v + PENDING + i, StageAnim.chop(amplitude * START_SHARE))


## The round set-up's stop (FUN_001b1168: FUN_002275f8 with the amplitude 0).
static func stop(m: EeMem) -> void:
	start(m, UP, 0.0, 0.0)


## A script command of fighter `f` (0: a scene's script), args[0] = its id (MotionVM.on_effect): 15 / 16 / 17 (amplitude / 1000
## in metres, -1 = the decay alone; [the decay in percent, a half float]), 6022 / 6025 and a body's impact 2018 / 2019 (BodyImpact) with
## all six arguments.
static func command(m: EeMem, f: int, id: int, args: PackedInt32Array) -> void:
	if IDS.has(id):
		var axis: int = IDS[id]
		if args.size() < 2:
			return
		var a := EeMem.s16v(args[1])
		var decay := 0.0
		if args.size() == 2:
			decay = DECAYS[axis]
		elif args.size() == 3:
			decay = EeMem.div(EeMem.half(args[2]), 100.0)
		start(m, axis, -100.0 if a == ONLY_DECAY_ARG else EeMem.div(float(a), 1000.0), decay)
	elif id in IMPACTS and args.size() == IMPACT_ARGS:
		if id == IMPACTS[0] and f != 0 and m.s16(f + MotionVM.F_ID) == NO_IMPACT_ID:
			return
		var a := EeMem.s16v(args[5])
		if a > 0:
			start(m, UP, EeMem.div(float(a), 1000.0), DECAYS[UP])
	elif BodyImpact.shake(args) > 0 and (f == 0 or not BodyImpact.silent(m, f)):
		start(m, UP, EeMem.f(BodyImpact.shake(args) * EeMem.f(0.0009999999)), DECAYS[UP])


## FUN_002276e8: one frame's update, `count` the frame counter DAT_00399590 of the frame drawn; into the camera root (+0x10).  Its
## pause (FUN_001997d0) and its 50 Hz path (DAT_00399562) never come in the arcade; DAT_0039955b, which would toggle INVERT every
## frame, is 0 there.
static func step(m: EeMem, count: int) -> void:
	var v := ready(m)
	var root := m.u32(v + 0x10)
	if m.u32(v + INVERT_ASKED) != 0:
		m.w32(v + INVERT_ASKED, 0)
		m.w32(v + INVERT, m.u32(v + INVERT_NEXT))
	if m.u32(v + ON) == 0:
		m.w32(root + CameraBlend.SHAKE_ON, 0)
		m.w32(root + ROOT_FIRST, 0)
		return
	if m.u32(v + FRESH) != 0:
		for i in AXES + 1:
			m.w32(v + CURRENT + 4 * i, m.u32(v + PENDING + 4 * i))
		for i in AXES:
			m.w32(v + PENDING + 4 * i, 0)
		m.w32(v + FRESH, 0)
		m.w32(v + STEPS, 0)
	var n := m.s32(v + STEPS)
	if n < 2:
		m.w32(v + HELD, 1)
	elif ((count & 1) != m.s32(v + PARITY)) == (m.u32(v + INVERT) == 0):
		for i in AXES:
			var o := v + CURRENT + 4 * i
			m.wf(o, StageAnim.chop(-m.f32(o) * _factor(m.f32(v + DECAY + 4 * i))))
		m.w32(v + HELD, 0)
	var least := 0.0
	for i in AXES:
		least = maxf(least, absf(m.f32(v + CURRENT + 4 * i)))
	if n != 2:
		m.w32(root + ROOT_FIRST, 0)
	elif least > END_MIN:
		m.w32(root + ROOT_FIRST, 1)
	m.w32(v + STEPS, n + 1)
	m.w32(v + HELD, m.s32(v + HELD) + 1)
	if least < END_MIN:
		m.w32(v + ON, 0)
		m.w32(v + WRITTEN, -1)
		m.w32(v + STEPS, 0)
		m.w32(v + FRESH, 0)
	if m.u32(v + ON) == 0 or m.s32(v + WRITTEN) == m.s32(v + STEPS):
		m.w32(root + CameraBlend.SHAKE_ON, 0)
		m.w32(root + ROOT_FIRST, 0)
		return
	m.w32(root + CameraBlend.SHAKE_ON, 1)
	for i in AXES:
		var o := v + CURRENT + 4 * i
		if absf(m.f32(o)) <= END_MIN:
			m.w32(o, 0)
		m.wf(root + CameraBlend.SHAKE + 4 * i, m.f32(o))
	m.w32(v + WRITTEN, m.s32(v + STEPS))


## The decay of a turn: decay ^ 1.2 (a factor meant for 50 frames a second at 60), 0 for 0.
static func _factor(decay: float) -> float:
	return 0.0 if decay == 0.0 else ee_exp(StageAnim.chop(ee_ln(decay) * DECAY_POWER))


# The EE library's ln and exp (float32 bits of their constants).
const LN_ROOT := 0x3fb504f3              # sqrt 2
const LN_2 := 0x3eb17218                 # ln 2 / 2: the exponents count twice
const LN_C1 := 0x3f80000c
const LN_C3 := 0x3eaa884f
const LN_C5 := 0x3e58ce4f
const EXP_SCALE := 0x4038aa3b            # 2 / ln 2
const EXP_N2 := 0x3ddb69a1
const EXP_N4 := 0x3a1bde40
const EXP_D2 := 0x3cc2fbda
const EXP_HALF_STEP := 0x3504f3          # sqrt 2's mantissa: an odd half exponent


static func _bits(b: int) -> float:
	var d := PackedByteArray()
	d.resize(4)
	d.encode_u32(0, b)
	return d.decode_float(0)


static func _mul(a: float, b: float) -> float:
	return StageAnim.chop(a * b)


## FUN_00100e58: ln x (adda.s / madd.s sums).
static func ee_ln(x: float) -> float:
	var d := PackedFloat32Array([x]).to_byte_array().decode_u32(0)
	var m := _bits((d & 0x7fffff) | 0x3f800000)
	var q := EeMem.div(StageAnim.fpu_add(m, -_bits(LN_ROOT)), StageAnim.fpu_add(m, _bits(LN_ROOT)))
	var e := _mul(float(((d & 0x7f800000) >> 22) - 0xfd), _bits(LN_2))
	var q2 := _mul(q, q)
	var t := StageAnim.chop_add(_bits(LN_C3), _mul(q2, _bits(LN_C5)))
	t = StageAnim.chop_add(_bits(LN_C1), _mul(t, q2))
	return StageAnim.chop_add(e, _mul(StageAnim.fpu_add(q, q), t))


## FUN_00100d88: e ^ x.
static func ee_exp(x: float) -> float:
	var n := int(_mul(x, _bits(EXP_SCALE)))
	var r := StageAnim.chop_add(x, -_mul(float(n), _bits(LN_2)))
	var r2 := _mul(r, r)
	var den := StageAnim.fpu_add(1.0, _mul(r2, _bits(EXP_D2)))
	var num := StageAnim.chop_add(_mul(_bits(EXP_N4), _mul(r2, r2)), _mul(r2, _bits(EXP_N2)))
	num = StageAnim.chop_add(num, 1.0)
	var s := StageAnim.fpu_add(_mul(-0.5, r), EeMem.div(num, den))
	s = StageAnim.fpu_add(EeMem.div(r, s), 1.0)
	var odd := n & 1
	@warning_ignore("integer_division")
	var scale := (((n - odd) / 2 + 0x7f) << 23) | (EXP_HALF_STEP if odd else 0)
	return _mul(_bits(scale), s)
