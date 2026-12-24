class_name EffectLights
extends RefCounted
## The effect lights and the fighters' light dimming (docs/formats/motion-commands.md 5 "Effect lights" / "Light dimming";
## B03 addresses, A10 in brackets; [C code] unless marked):
## * FUN_00204860 [0x204d48] (`create`): an effect task of the effect group 2 side + 4 (kinds 0..2) / 2 side + 5 (kinds 3..5)
##   of its owner fighter, or of the shared groups 2 / 3 without one (always the shared ones in scene 0x2d), whose object
##   (task +0x50) is a light of the stage light list (StageLights, linked by FUN_00144c98).  Kinds 0..4 a point light (light
##   kind 8, priority 3 = 0x39b5a0; flags +0x48 = 1, so the channel factor of the dimming passes it by; range 0x437b88[kind]
##   = 6, 6, 6, 2, 1; attenuation row 2, kind 3 row 0; shadow weight +0x3c 1.3, kind 3 2.0, kind 4 0; diffuse group 2, kind
##   4 the parity of the live kind-4 lights DAT_0043f1e8) on the fighters' channels 0x80000006 (kind 2 with an owner: its
##   side's 0x80000002 / 0x80000004); kind 5 an ambient (key byte 0x80, priority 6 = 0x39b59a) on 0x80000007.  Kinds above 2
##   start off; with an owner they are on while its model object (+0x22d0) is drawn (+0x69), without one they stay off.
##   Position: the point, or (none given) the 1010 follow point DAT_0043f1f4 [0x43f7f4] (none: no light), followed while its
##   +0x64 is set.  Colour HSV, the hue in sixths.  Life > 0: frames; < 0: a level 1 decaying by 0x437b6c[-life] = .875,
##   .90625, .9375, .96875 a frame (-5: 1, kept until something fades or kills it).
## * FUN_00204c48 [0x205130] (`step`, every frame): a message 1 (+0x28, FUN_002102e8) ends it; kind 1 flickers (the frames
##   with bit 2 of its count: saturation 0, value doubled; kind 4 bit 4), kind 5 drifts its hue by 6 / ((8 r + 8) 60) sixths
##   (taus88, FUN_001551c0); the intensity +0x44 = the level (frames left / total, or the decay level) x the render
##   context's +0x410 (`brightness`: 1 but for 1029's ramp, FighterFx.brightness); kinds 0..2 and 5 take the shadow weight 1.3 x the
##   level only while channel 0's factor is below 0.8 (the stage dimmed: the effect light then casts the fighters' shadow),
##   else 0.  It ends when the level falls to 0.001 or the frames run out.
## * FUN_00204fb0 [0x205498] (the end): the light off its channels (FUN_00144f48), a one-a-side slot that still holds it
##   cleared, the kind-4 count back, the caller's handle (+0x188, `on_end`) cleared.  FUN_00204820 [0x204d08] (`fade`): the
##   light keeps its level one more frame, then ends.
## * FUN_00204700 [0x204be8] (commands 1011 .. 1015, `command`): a light at the point of the command's set (FUN_002154a0,
##   FighterFx.set_point; set 0x5a without a 1010 point: none), colour FUN_00207078 of the code (`hsv_of`), one a side
##   (0x528438: a new one fades the old); FUN_002046c8 (the standing effects' restart) forgets them (`forget_sides`).
## * 1031 (case 0x407: FUN_002101a8 [B03] on the command's fighter, as the round flow's clears) ends the lights of the side's
##   groups 2 side + 4 / + 5 (scene 0x2d: the shared 2 / 3) through FUN_00210280 (`kill_side`), the stun aura's endless one
##   included, whose handle FighterFx.clear_side forgets.
## * The dimming (`dims`): per side an entry (0x437ac0 + 0x2c side; FUN_002043f0 from sc3_mscript_reset: value and high 1,
##   low 0.7, times 12 / 20 / 100) that 1007 (FUN_00204450), 1008 (FUN_002044a8), 1009 and the guard codes 6 / 7
##   (FUN_00204500) and 1019 (FUN_00211b08, which also kills the side's group 2 side + 4) ramp and FUN_00204568 steps.
##   FUN_0020fff8 [0x2104e0] (a draw callback of the effect root) every drawn frame while nothing holds (FUN_001997d8(0x419754):
##   the pause or either fighter's hit-stop +0x22c5): v = the least of the ready fighters' entries (each stepped), the light
##   list's channel factor (FUN_00144570, +0x8c) of channel 0 = v and of channels 1 / 2 = sin(v / 4 turn).
## Not ported: 1021 / 1022's second ramp (0x4379d0: FUN_00204028 writes its largest to DAT_00393bb0 + 0x114, the picture output's
## motion blur, which only the console's scenes ask for: motion-commands.md 5 "The motion blur"); the sprite emitters' kind-4 lights (FUN_0020d8a8 / FUN_0020e490 [0x20dd90 / 0x20e978]) sit on the path of
## the class flag 0x200000, which no call passes.

const RANGES := [6.0, 6.0, 6.0, 2.0, 1.0, 6.0]            # 0x437b88 [0x438188]
## 0x437b6c[-life] [0x43816c]: life -5 (the stun aura's) keeps its level, -6 ends at once; further on the table runs into RANGES.
const DECAYS := [0.0, 0.875, 0.90625, 0.9375, 0.96875, 1.0, 0.0]
const WEIGHT := 1.2999999523162842                        # 0x3fa66666 (float32: the products' factor)
const WEIGHT_3 := 2.0
const DIM_LIMIT := 0.79999995                             # channel 0's factor below which kinds 0..2 / 5 weigh
const END_LEVEL := 0.0009999999
const KIND_FLICKER := 1
const KIND_SIDE := 2                                      # with an owner: on its side's channel only
const KIND_STRONG := 3
const KIND_FLICKER_4 := 4
const KIND_AMBIENT := 5
const LIGHT_POINT := 8                                    # StageLights kinds
const LIGHT_AMBIENT := 5
const PRIO_POINT := 3                                     # 0x39b5a0 (0x39b590 + 2 x 8)
const PRIO_AMBIENT := 6                                   # 0x39b59a (+ 2 x 5)
const KEY_AMBIENT := 0x80                                 # +0x34
const GROUP := 2                                          # +0x58 of kinds 0..3
const FIGHTERS := 0x80000006
const SIDE_MASKS := [0x80000002, 0x80000004]
const ALL := 0x80000007
const STAGE := 0x80000001
const ENABLE := 2                                         # object +8 bit 49 (+0xe bit 1): the request the update copies
const SCENE_SHARED := 0x2d                                # DAT_0041a708 [0x41ad08]: the effect lights in the shared groups
const SHARED_GROUP := 2                                   # the effect groups (PTR_DAT_0043f230 + 4 + 4 g)
const SIDE_GROUP := 4
const HUE_SIXTHS := 6.0
const CODE_HUE := 0.03125                                 # FUN_00207078: codes below 0xc0 are hues in 32nds of a sixth
const CODE_WHITE := [0xc0, 0xc1]
const CODE_FIXED_HUE := 0xfe
const CODE_OWN := 0xff                                    # the fighter's hue 0x4394e0 [0x439ae0] (WeaponTrail.HUES)
## The dimming entry (0x2c bytes): state, next state, value, high, low, step, hold left, down, hold, back.
const D_STATE := 0
const D_NEXT := 1
const D_VALUE := 2
const D_HIGH := 3
const D_LOW := 4
const D_STEP := 5
const D_LEFT := 6
const D_DOWN := 7
const D_HOLD := 8
const D_BACK := 9
const REST := 0
const BACK := 1
const DOWN := 2
const HOLD := 3
const DIM_HIGH := 1.0
const DIM_LOW := 0.7                                      # 0x3f333333
const DIM_TIMES := [12.0, 20.0, 100.0]                    # down, hold, back
const RESTORE_TIME := 100.0                               # 1008's default and 1019's
const SIDES := 2
const SLOTS := 4                                          # 0x528438's entries (FUN_002046c8 clears 4)
const TICK := 1.0                                         # the effect root's +0x3c at 60 Hz
## The commands (MotionVM effect ids).
const CMD_DIM := 1007
const CMD_RESTORE := 1008
const CMD_FLASH := 1009
const CMD_LIGHT := 1011
const CMD_LIGHT_FOLLOW := 1012
const CMD_LIGHT_FOLLOW_FLICKER := 1013
const CMD_LIGHT_MIDDLE := 1014
const CMD_LIGHT_MIDDLE_FLICKER := 1015
const CMD_KILL := 1019
const CMD_CLEAR := 1031
const COMMANDS := [CMD_DIM, CMD_RESTORE, CMD_FLASH, CMD_LIGHT, CMD_LIGHT_FOLLOW, CMD_LIGHT_FOLLOW_FLICKER, CMD_LIGHT_MIDDLE,
		CMD_LIGHT_MIDDLE_FLICKER, CMD_KILL, CMD_CLEAR]
const SET_FOLLOW := 0x5a
const SET_MIDDLE := 0x59


## An effect light's task (the fields past the light object, task +0x140 ..).
class Light:
	extends RefCounted
	var li := -1                       # the light object: StageLights.lights[li] ...
	var gen := 0                       # ... while StageLights.generation is this (a table switch's reset unlinks it)
	var obj: PackedByteArray           # the light object itself (the task's own, written on after an unlink)
	var kind := 0                      # +0x140
	var life := 0                      # +0x144
	var level := 0.0                   # +0x154: the decay's level (life < 0)
	var rate := 0.0                    # +0x158
	var left := 0.0                    # +0x15c: frames left (life > 0)
	var total := 0.0                   # +0x160
	var follow: FighterSprites.Follow  # +0x164: the 1010 point it follows
	var owner := 0                     # +0x180: the fighter or 0
	var one := false                   # +0x14c: 1011 .. 1015's light of its side
	var group := 0                     # the effect group (2 side + 4 / + 5, the shared 2 / 3)
	var mask := 0                      # +0x150
	var sat := 0.0                     # +0x174 / +0x178: the colour's saturation and value
	var val := 0.0
	var count := 0                     # +0x18c
	var message := 0                   # +0x28: 1 ends it (FUN_002102e8)
	var on_end := Callable()           # +0x188: the caller's handle, cleared at the end
	var ended := false


var lights: StageLights
var m: EeMem
var tasks: Array[Light] = []          # in creation order (the effect groups' order [L])
var dims: Array[PackedFloat32Array] = []
var sides: Array = [null, null, null, null]   # 0x528438: the one-a-side lights of 1011 .. 1015
var count_4 := 0                      # DAT_0043f1e8: the live kind-4 lights
var brightness := 1.0                 # the render context's +0x410 (GsDepth.brightness, the host's)
var shown := Callable()               # (owner) -> bool: its model object (+0x22d0) drawn (+0x69)
var ready := Callable()               # (fighter) -> bool: sc3_fighter_ready(f, 1) (none: ready)
var rng := GameRng.seeded(0)          # taus88 (kind 5's hue): the host's (BoutViewer)


func _init(list: StageLights, mem: EeMem = null) -> void:
	lights = list
	m = mem
	for s in SIDES:
		dims.append(new_dim())


## FUN_002043f0 (sc3_mscript_reset): an entry at rest at 1.
static func new_dim() -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(11)
	d[D_VALUE] = DIM_HIGH
	d[D_HIGH] = DIM_HIGH
	d[D_LOW] = DIM_LOW
	d[D_DOWN] = DIM_TIMES[0]
	d[D_HOLD] = DIM_TIMES[1]
	d[D_BACK] = DIM_TIMES[2]
	return d


## FUN_002043f0 on both sides (sc3_mscript_reset).
func reset_dims() -> void:
	for s in SIDES:
		dims[s] = new_dim()


## FUN_00204450 (1007): ramp to `level` over `time` frames and stay.  Returns whether it goes up.
static func dim_to(d: PackedFloat32Array, time: float, level: float) -> bool:
	if time <= 0.0:
		time = 1.0
	d[D_NEXT] = REST
	d[D_LOW] = level
	d[D_DOWN] = time
	d[D_STATE] = DOWN
	d[D_STEP] = ramp(level, d[D_VALUE], time)
	return d[D_VALUE] <= level


## FUN_002044a8 (1008, 1019): ramp back to `level` over `time` frames.  Returns whether it goes down.
static func restore(d: PackedFloat32Array, time: float, level: float) -> bool:
	if time <= 0.0:
		time = 1.0
	d[D_HIGH] = level
	d[D_BACK] = time
	d[D_STATE] = BACK
	d[D_STEP] = ramp(level, d[D_VALUE], time)
	return level <= d[D_VALUE]


## FUN_00204500 (1009, codes 6 / 7): down to `low` over `down`, held `hold`, back to `high` over `back` frames.
static func flash(d: PackedFloat32Array, down: float, hold: float, back: float, low: float, high: float) -> void:
	d[D_STATE] = DOWN
	d[D_NEXT] = HOLD
	d[D_HIGH] = high
	d[D_LOW] = low
	if down <= 0.0:
		down = 1.0
	if back <= 0.0:
		back = 1.0
	d[D_BACK] = back
	d[D_DOWN] = down
	d[D_HOLD] = hold
	d[D_STEP] = ramp(low, d[D_VALUE], down)


## A ramp's step (to - from) / time: sub.s toward zero, div.s to nearest (PCSX2's rounding modes; effect_attract2.json's
## re-aimed ramps match only so).
static func ramp(to: float, from: float, time: float) -> float:
	return StageAnim.f32(StageAnim.fpu_add(to, -from) / time)


## FUN_00204568: one step of an entry (`dt` the effect root's +0x3c); returns the value.  The value moves by add.s of the
## step x dt (mul.s), both toward zero.
static func dim_step(d: PackedFloat32Array, dt := TICK) -> float:
	match int(d[D_STATE]):
		DOWN:
			var step := d[D_STEP]
			var low := d[D_LOW]
			d[D_VALUE] = StageAnim.fpu_add(d[D_VALUE], StageAnim.chop(step * dt))
			var v := d[D_VALUE]
			if (step < 0.0 and v > low) or (step >= 0.0 and v < low):
				return v
			d[D_STATE] = d[D_NEXT]
			d[D_LEFT] = d[D_HOLD]
			d[D_STEP] = ramp(d[D_HIGH], low, d[D_BACK])
			d[D_VALUE] = low
		HOLD:
			d[D_LEFT] = StageAnim.fpu_add(d[D_LEFT], -dt)
			if d[D_LEFT] <= 0.0:
				d[D_STATE] = BACK
		BACK:
			var step := d[D_STEP]
			var high := d[D_HIGH]
			d[D_VALUE] = StageAnim.fpu_add(d[D_VALUE], StageAnim.chop(step * dt))
			var v := d[D_VALUE]
			if (step >= 0.0 and v < high) or (step < 0.0 and v > high):
				return v
			d[D_STATE] = REST
			d[D_VALUE] = high
	return d[D_VALUE]


## FUN_00207078 (base null, the fighter id `fighter_id`): the HSV of colour code `code`: below 0xc0 a hue of code / 32
## sixths, 0xc0 / 0xc1 white, 0xfe hue 0, 0xff the fighter's hue (white without a fighter), 0xc2 .. 0xfd hue 0.  The
## negative codes (a fixed colour of 0x439030) and those above 0xff (0x438030) are not seen in the scripts [L]: hue 0.
static func hsv_of(code: int, fighter_id := -1) -> Vector4:
	var c := Vector4(0.0, 1.0, 1.0, 1.0)
	if code < 0 or code > 0xff or code == CODE_FIXED_HUE:
		return c
	if code in CODE_WHITE or (code == CODE_OWN and fighter_id < 0):
		c.y = 0.0
	elif code == CODE_OWN:
		c.x = WeaponTrail.HUES[fighter_id] if fighter_id < WeaponTrail.HUES.size() else 0.0
	elif code < 0xc1:
		c.x = code * CODE_HUE
	return c


## FUN_00204860: an effect light of kind `kind` at `point` (a Vector3, or null for the 1010 point `follow`; none: no light),
## colour `hsv`, life `life`, owner fighter `owner` (0 none), `one` for 1011 .. 1015's light.  Returns it or null.
func create(point: Variant, hsv: Vector4, life: int, kind: int, owner := 0, follow: FighterSprites.Follow = null,
		one := false, on_end := Callable()) -> Light:
	if kind != KIND_AMBIENT and point == null and follow == null:
		return null                                       # FUN_0020f988: no 1010 point
	var t := Light.new()
	var big := kind > KIND_SIDE
	var side := m.s8(owner + MotionVM.F_SLOT) if owner != 0 else -1
	t.group = (int(big) + SHARED_GROUP) if scene() == SCENE_SHARED else side * 2 + int(big) + SIDE_GROUP
	t.kind = kind
	t.life = life
	if life < 0:
		t.level = 1.0
		t.rate = DECAYS[-life] if -life < DECAYS.size() else 0.0
	else:
		t.left = float(life)
		t.total = float(life)
	if kind != KIND_AMBIENT and point == null:
		t.follow = follow
	t.on_end = on_end
	t.one = one
	t.sat = hsv.y
	t.val = hsv.z
	var l := StageLights.new_light()
	StageLights.sv(l, 0xa0, hsv)
	l.encode_u16(0x4a, 1)
	l[0x48] = 1
	StageLights.sf(l, 0x38, WEIGHT)
	var mask := FIGHTERS
	if kind == KIND_AMBIENT:
		StageLights.sf(l, 0x3c, WEIGHT)
		l[0x37] = PRIO_AMBIENT
		l[0x35] = LIGHT_AMBIENT
		l[0x34] = KEY_AMBIENT
		StageLights.sf(l, 0x44, 1.0)
		l[0xe] |= ENABLE
		mask = ALL
	else:
		var grp := GROUP
		var att := 2
		var w := WEIGHT
		if kind == KIND_FLICKER_4:
			w = 0.0
			grp = count_4 & 1
			count_4 += 1
		elif kind == KIND_STRONG:
			w = WEIGHT_3
			att = 0
		l[0x36] = (~grp) & 0xff
		l[0x37] = PRIO_POINT
		l[0x35] = LIGHT_POINT
		l.encode_s32(0x58, grp)
		l[0x49] = 2
		StageLights.sf(l, 0x44, 1.0)
		var at: Vector3 = point if point != null else follow.point
		StageLights.sv(l, 0x90, Vector4(at.x, at.y, at.z, 1.0))
		StageLights.sf(l, 0x4c, RANGES[kind] if kind < RANGES.size() else 0.0)
		l.encode_s32(0x5c, att)
		l.encode_s32(0x50, 1)
		l[0xe] |= ENABLE
		StageLights.sf(l, 0x3c, w)
		if owner != 0 and kind == KIND_SIDE:
			mask = SIDE_MASKS[side] if side >= 0 and side < SIDES else FIGHTERS
	t.li = lights.add_light(l, mask)
	t.gen = lights.generation
	t.obj = l
	if big:
		l[0xe] &= ~ENABLE
	t.mask = mask
	t.owner = owner
	tasks.append(t)
	return t


## FUN_00204820: the light ends after one more frame at its level.
static func fade(t: Light) -> void:
	if t.life < 0:
		t.rate = 0.0
		return
	t.rate = 0.0
	t.life = -1
	t.level = t.left / t.total


## FUN_00204700 (1011 .. 1015): a light of `owner` at `point` (null: the 1010 point `follow`), colour code `code`, one a side.
func side_light(owner: int, point: Variant, follow: FighterSprites.Follow, code: int, life: int, kind: int,
		fighter_id := -1) -> Light:
	if point == null and follow == null:
		return null
	var t := create(point, hsv_of(code, fighter_id), life, kind, owner, follow, true)
	var side := m.s8(owner + MotionVM.F_SLOT)
	if side < 0 or side >= SLOTS:
		return t
	var old: Light = sides[side]
	if old != null:
		fade(old)
	sides[side] = t
	return t


## FUN_002046c8: the one-a-side slots forgotten (their lights run on).
func forget_sides() -> void:
	for k in SLOTS:
		sides[k] = null


## FUN_00210280 / FUN_002101a8 on an effect group: its lights end now (their end runs).
func kill_group(group: int) -> void:
	for t in tasks:
		if t.group == group and not t.ended:
			_end(t)
	_sweep()


## The groups of side `side` (2 side + 4 / + 5), -1 the shared 2 / 3.
func kill_side(side: int, both := true) -> void:
	var g := side * 2 + SIDE_GROUP if side >= 0 else SHARED_GROUP
	kill_group(g)
	if both:
		kill_group(g + 1)


func clear() -> void:
	for t in tasks:
		if not t.ended:
			_end(t)
	tasks.clear()
	forget_sides()


## A motion command of fighter `f` (args[0] the id; `point` the set's point by FighterFx.set_point for 1011 .. 1015, `follow`
## its side's 1010 point).  Returns true when it is one of COMMANDS.
func command(f: int, args: PackedInt32Array, point: Variant = null, follow: FighterSprites.Follow = null,
		fighter_id := -1) -> bool:
	if args.is_empty() or int(args[0]) not in COMMANDS:
		return false
	var n := args.size()
	var side := m.s8(f + MotionVM.F_SLOT)
	var d: PackedFloat32Array = dims[side] if side >= 0 and side < SIDES else PackedFloat32Array()
	match int(args[0]):
		CMD_DIM:
			if n <= 3 and not d.is_empty():
				dim_to(d, float(args[1]) if n > 1 else DIM_TIMES[0], EeMem.half(args[2]) if n > 2 else DIM_LOW)
		CMD_RESTORE:
			if n <= 3 and not d.is_empty():
				restore(d, float(args[1]) if n > 1 else RESTORE_TIME, EeMem.half(args[2]) if n > 2 else DIM_HIGH)
		CMD_FLASH:
			if n <= 6 and not d.is_empty():
				flash(d, float(args[1]) if n > 1 else DIM_TIMES[0], float(args[2]) if n > 2 else DIM_TIMES[1],
						float(args[3]) if n > 3 else DIM_TIMES[2], EeMem.half(args[4]) if n > 4 else DIM_LOW,
						EeMem.half(args[5]) if n > 5 else DIM_HIGH)
		CMD_LIGHT:
			if n > 4:
				side_light(f, point, follow, args[3], args[4], args[2], fighter_id)
		CMD_LIGHT_FOLLOW, CMD_LIGHT_FOLLOW_FLICKER, CMD_LIGHT_MIDDLE, CMD_LIGHT_MIDDLE_FLICKER:
			if n > 2:
				var flicker := int(args[0]) in [CMD_LIGHT_FOLLOW_FLICKER, CMD_LIGHT_MIDDLE_FLICKER]
				side_light(f, point, follow, args[1], args[2], KIND_FLICKER if flicker else 0, fighter_id)
		CMD_KILL:
			if scene() == SCENE_SHARED:
				kill_group(SHARED_GROUP)
			elif side >= 0:
				kill_group(side * 2 + SIDE_GROUP)
			if not d.is_empty():
				restore(d, RESTORE_TIME, DIM_HIGH)
		CMD_CLEAR:                                  # FUN_002101a8: both groups of the side, scene 0x2d the shared ones
			kill_side(-1 if scene() == SCENE_SHARED else side)
	return true


## The set of a command (1011's a1; 1012 / 1013 0x5a; 1014 / 1015 0x59), -1 for the others.
static func command_set(args: PackedInt32Array) -> int:
	if args.is_empty():
		return -1
	match int(args[0]):
		CMD_LIGHT:
			return args[1] if args.size() > 1 else -1
		CMD_LIGHT_FOLLOW, CMD_LIGHT_FOLLOW_FLICKER:
			return SET_FOLLOW
		CMD_LIGHT_MIDDLE, CMD_LIGHT_MIDDLE_FLICKER:
			return SET_MIDDLE
	return -1


## One frame: the light tasks (FUN_00204c48), then the dimming's factors (FUN_0020fff8).
func step(dt := TICK) -> void:
	for t in tasks:
		if not t.ended:
			_update(t, dt)
	_sweep()
	factors(dt)


## DAT_0041a708 [0x41ad08]: the scene word (8 in a bout).
func scene() -> int:
	var at := MotionVM.g(MotionVM.G_SCENE)
	return m.s32(at) if m.has(at, 4) else 0


## FUN_001997d8(0x419754): the pause controller's word (+0x20) or either fighter's hit-stop byte (+0x22c5).
func held() -> bool:
	var at := MotionVM.g(BoutCamera.PAUSE)
	if m.has(at, 4) and m.u32(at) != 0:
		return true
	for f in [MotionVM.P1, MotionVM.P2]:
		if m.has(f + ThrowCamera.F_HITSTOP, 1) and m.u8(f + ThrowCamera.F_HITSTOP) != 0:
			return true
	return false


## FUN_0020fff8: the least of the ready fighters' entries on channel 0, its quarter-turn sine on the fighters' channels.
func factors(dt := TICK) -> void:
	if held():
		return
	var v := 1.0
	for s in SIDES:
		var f: int = m.u32(AiBrain.FIGHTERS + 4 * s) if m.has(AiBrain.FIGHTERS, 8) else [MotionVM.P1, MotionVM.P2][s]
		if f != 0 and (not ready.is_valid() or ready.call(f)):
			var e := dim_step(dims[s], dt)
			if e < v:
				v = e
	lights.set_factor(v, STAGE)
	lights.set_factor(StageLights.sin_t(v * 0.25), FIGHTERS)


## FUN_00204c48.
func _update(t: Light, dt: float) -> void:
	if t.message == 1:
		_end(t)
		return
	var l: PackedByteArray = lights.lights[t.li] if linked(t) else t.obj
	if t.kind > KIND_SIDE and t.owner != 0:
		if shown.is_valid() and shown.call(t.owner):
			l[0xe] |= ENABLE
		else:
			l[0xe] &= ~ENABLE
	if t.follow != null and t.follow.ready:
		var p := t.follow.point
		var o := StageLights.gv(l, 0x90)
		StageLights.sv(l, 0x90, Vector4(p.x, p.y, p.z, o.w))
	if t.kind == KIND_AMBIENT:
		var r := rng.taus_float()
		StageLights.sf(l, 0xa0, _fmod(StageLights.gf(l, 0xa0) + HUE_SIXTHS / ((r * 8.0 + 8.0) * 60.0), HUE_SIXTHS))
	if t.kind == KIND_FLICKER or t.kind == KIND_FLICKER_4:
		var bit := 2 if t.kind == KIND_FLICKER else 4
		if t.count & bit:
			StageLights.sf(l, 0xa4, 0.0)
			StageLights.sf(l, 0xa8, t.val + t.val)
		else:
			StageLights.sf(l, 0xa4, t.sat)
			StageLights.sf(l, 0xa8, t.val)
		t.count += 1
	var weighs := t.kind != KIND_STRONG and t.kind != KIND_FLICKER_4
	var dimmed := StageLights.gf(lights.ev, 0x8c) < DIM_LIMIT       # FUN_001444f8(0x80000001) = channel 0
	if t.life < 0:                              # the products round toward zero (the EE's FPU), as the capture's decays
		var lv := t.level
		StageLights.sf(l, 0x44, StageAnim.chop(lv * brightness))
		if weighs:
			StageLights.sf(l, 0x3c, StageAnim.chop(lv * WEIGHT) if dimmed else 0.0)
		lv = StageAnim.chop(lv * t.rate)
		if END_LEVEL < lv:
			t.level = lv
			return
	else:
		var left := t.left
		# the quotient to nearest (PCSX2's division rounding; the capture's); life 0: the EE's 0 / 0, the largest float
		var lv := StageAnim.f32(left / t.total) if t.total != 0.0 else EeMem.FMAX
		StageLights.sf(l, 0x44, StageAnim.chop(lv * brightness))
		if weighs:
			StageLights.sf(l, 0x3c, StageAnim.chop(lv * WEIGHT) if dimmed else 0.0)
		t.left = left - dt
		if 0.0 < t.left:
			return
	_end(t)


## FUN_0012f688: positive fmod.
static func _fmod(x: float, y: float) -> float:
	var r := fmod(x, y)
	return r + y if r < 0.0 else r


## The light of `t` is still in the list: no reset (FUN_00144a58, a light table switch such as the VS set-up's) came after
## its add.  The game's task keeps its own light object, which the reset only unlinks: it runs on and ends unseen.
func linked(t: Light) -> bool:
	return t.gen == lights.generation


## FUN_00204fb0.
func _end(t: Light) -> void:
	t.ended = true
	if t.one and t.owner != 0:
		var side := m.s8(t.owner + MotionVM.F_SLOT)
		if side >= 0 and side < SLOTS and sides[side] == t:
			sides[side] = null
	if linked(t):
		lights.remove_light(t.li, t.mask)
	if t.kind == KIND_FLICKER_4:
		count_4 -= 1
	if t.on_end.is_valid():
		t.on_end.call(t)


func _sweep() -> void:
	var live: Array[Light] = []
	for t in tasks:
		if not t.ended:
			live.append(t)
	tasks = live
