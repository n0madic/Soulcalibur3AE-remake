class_name WeaponMech
extends RefCounted
## The weapon's mechanism bones: a port of the objects the spring context's setup FUN_001ca468 gives the WEAP bones of kinds
## 15..20 (docs/formats/model.md 5.8; A10 addresses, identical in B03), run from the helper list of sc3_collision_pass after
## the pose, and of their switch FUN_001e69d8 in the 2ND task's tail.  Every object writes its slot `parent x local`:
##   15 (FUN_001d2118 / FUN_001d21e8): the bone-table rest (Euler +0x20 x Euler +0x00 | +0x10);
##   16 (FUN_001d2310 / FUN_001d23e0, `__RANDLID_`): rest x Ry(angle), angle = +0x30 turns except the first 16 frames of every
##      300, (cos(k / 16 turn) + 1) / 2 x +0x30 on frame k (a blink: shut at k = 8);
##   17 (FUN_001d2598 / FUN_001d2698, `__STAREEYE_`): the rest, then in mode DAT_00419d02 = 1 the world x axis turned toward
##      the opponent's slot 2 (the camera in game mode 0x10 outside the battle phases 1..3, else the own head's x axis) by at
##      most 0.8 x min(+0x30, +0x34) turns;
##   19 (FUN_001d2938 / FUN_001d2a08, `__SPIN_`): rest x Rx(a), the angle a (+0x30, turns, wrapped to [0, 1)) advancing by the
##      speed v (+0x34) of mode +0x38: 1 eases v to 1.25 dt by 0.125 dt a frame, 2 accelerates by 0.3846 dt up to 3.846 dt, 0
##      coasts (v x 0.95 into mode 4 once a + 10.64 v reaches the next full turn), 4 brakes (v x 0.95) and stops at the full
##      turn, 3 and others reset;
##   20 (FUN_001d2d08 / FUN_001d2df0, `__SCISSOR_`): rest x Ry(sin(p) x +0x30 x open), the phase p (+0x30 turns, 10/19 dt a
##      frame) and the opening (+0x38, 0.6 at first) of mode +0x3e: 1 snips (open eases to 0.6 by 0.03), 2 / 3 run the phase
##      to 0 / 0.5 and open to 1 (a scissor directly under joint 21, +0x3c: back to 0 / up to 0.25 at once), 4 runs to 0.25 or
##      0.75 and stops (mode 0); 0 holds.
## The switch: the script values 35 / 36 (fighter +0x2574 + 2 i) set the scissors' mode of the joint 21 / 22 (1..4, other values
## leave it), 37 / 38 the spin's mode (0..2).  dt = DAT_0039956c (1 / 59.94).  The kind-15 / 16 rows scaling by the parent's
## weapon-slot vector (FUN_001cb178) is 1 for the weapons that have these bones (parents outside its ranges).
## The pass has taken the weapon's scale out of the parents, so a mechanism stands at its unscaled place and turns on unit axes;
## then the axes of the weapon block's first nine matrices are scaled (`late`: the bones past them stay at 1).  The skeleton's
## buki_N keep their scale, so the local poses take it out.  Every step is computed in the EE's arithmetic (StageAnim.chop,
## fpu_add, VuTrig), equal to the game's words on the captures of tools/mech_capture.py.

const MECH_DT := 0x39956c
const VALUES := [35, 36]                 # DAT_004c4268: the scissors of joint 21 / 22
const SPIN_VALUES := [37, 38]            # DAT_004c4270: the spin of joint 21 / 22
const LID_PERIOD := 299
const LID_BLINK := 16
const SPIN_COAST := 0.95
const SPIN_SLOW := [1.25, 0.12499999]    # mode 1: the speed and its step, x dt
const SPIN_FAST := [3.846154, 0.38461536]   # mode 2
const SPIN_AHEAD := [6.3950114, 10.637593]  # mode 0: the coast reaches the full turn
const CUT_RATE := 0.526315749             # 0x3f06bca1: the scissors' phase a frame, x dt
const CUT_STEP := 0.03                   # 0x3cf5c28f: the opening a frame
const CUT_OPEN := 0.59999996                    # 0x3f199999
const STARE_LIMIT := 0.79999995
const EPS := 9.999999e-13

var vm: MotionVM
var m: EeMem
var recorded := false                    # the K.O. replay's pass (mode 1): it scales the weapon slots alone, no nested bone
var objs: Array = []                     # [{bone, parent, kind, rest: Quaternion, t, a, b, side, direct, state...}]


func _init(machine: MotionVM, skeleton: Skeleton3D, records: Array) -> void:
	vm = machine
	m = machine.m
	for r in records:
		var b := skeleton.find_bone(String(r.bone))
		if b < 0:
			continue
		var o := {bone = b, parent = skeleton.find_bone(String(r.parent)) if r.parent != null else -1, kind = int(r.kind),
				rest = Quaternion(r.rot[0], r.rot[1], r.rot[2], r.rot[3]).normalized(), t = Vector3(r.t[0], r.t[1], r.t[2]),
				a = float(r.a), b = float(r.b), side = int(r.side), direct = bool(r.direct), late = bool(r.get("late", false))}
		match o.kind:
			16:
				o.count = 0
			17:
				var lim := EeMem.f(minf(o.a, o.b) * STARE_LIMIT)
				o.limit = lim
				o.cos = cos(lim * TAU)
			19:
				o.angle = 0.0
				o.speed = 0.0
				o.mode = 0
			20:
				o.phase = 0.0
				o.open = CUT_OPEN
				o.mode = 0
		objs.append(o)


## FUN_001e69d8 (the 2ND task's tail): the script values switch the scissors' and the spins' modes.
func switch(f: int) -> void:
	for side in 2:
		var v := m.u16(f + MotionVM.F_VALUES + 2 * VALUES[side])
		var w := m.u16(f + MotionVM.F_VALUES + 2 * SPIN_VALUES[side])
		for o in objs:
			if o.side != side:
				continue
			if o.kind == 20 and v >= 1 and v <= 4:
				o.mode = v
			elif o.kind == 19 and w <= 2:
				o.mode = w


## The helper-list update of every object on the skeleton (`place` its world transform; `opp_head` the opponent's slot 2,
## `camera` the camera's position).
func update(f: int, skeleton: Skeleton3D, place: Transform3D, opp_head: Vector3, camera := Vector3.ZERO) -> void:
	var dt := vm.gf(MECH_DT, 0.01668335)
	var scales := {}                                    # a mechanism's bone -> its scale in the skeleton
	for o in objs:
		var local := Transform3D(Basis(o.rest), o.t)
		var of_parent: Vector3 = scales.get(o.parent, skeleton.get_bone_pose_scale(o.parent) if o.parent >= 0 else Vector3.ONE)
		match o.kind:
			16:
				local.basis = local.basis * StageAnim.rot_y(_lid(o))
			17:
				local = _stare(f, o, skeleton, place, local, of_parent, opp_head, camera)
			19:
				local.basis = local.basis * Basis(Vector3.RIGHT, _spin(o, dt) * TAU)
			20:
				var p := _cut(o, dt)
				if p != 0.0:
					local.basis = local.basis * Basis(Vector3.UP, _mul(_mul(VuTrig.sin_t(p), o.a), o.open) * TAU)
		scales[o.bone] = Vector3.ONE if o.late or recorded else of_parent
		skeleton.set_bone_pose_position(o.bone, local.origin / of_parent)
		skeleton.set_bone_pose_rotation(o.bone, local.basis.get_rotation_quaternion())
		skeleton.set_bone_pose_scale(o.bone, scales[o.bone] / of_parent)


## FUN_001d23e0: the lid's angle (turns).
static func _lid(o: Dictionary) -> float:
	o.count += 1
	var k: int = o.count
	if k <= LID_BLINK:
		return _mul(_mul(StageAnim.fpu_add(VuTrig.cos_t(float(k & 15) * 0.0625), 1.0), 0.5), o.a)
	if k > LID_PERIOD:
		o.count = -1
	return o.a


## FUN_001d2a08: the spin's angle (turns) after this frame's step, in the EE's FPU arithmetic (it cuts, never rounds).
static func _spin(o: Dictionary, dt: float) -> float:
	var a: float = o.angle
	var v: float = o.speed
	match int(o.mode):
		0:
			if v > 0.0 and StageAnim.fpu_add(a, _mul(v, SPIN_AHEAD[0])) < 1.0 \
					and StageAnim.fpu_add(a, _mul(v, SPIN_AHEAD[1])) >= 1.0:
				o.mode = 4
				v = _mul(v, SPIN_COAST)
		1:
			v = _ease(v, _mul(dt, SPIN_SLOW[0]), _mul(dt, SPIN_SLOW[1]))
		2:
			var top := _mul(dt, SPIN_FAST[0])
			if v < top:
				v = _ease(v, top, _mul(dt, SPIN_FAST[1]))
		4:
			if v > 0.0:
				v = _mul(v, SPIN_COAST)
				var to := StageAnim.fpu_add(a, v)
				if to >= 1.0 and to <= StageAnim.fpu_add(v, 1.0):
					a = 0.0
					v = 0.0
					o.mode = 0
		_:
			a = 0.0
			v = 0.0
			o.mode = 0
	o.speed = v
	o.angle = _wrap(StageAnim.fpu_add(a, v))
	return o.angle


## FUN_001d2df0: the scissor's phase (turns) after this frame's step.
static func _cut(o: Dictionary, dt: float) -> float:
	var p: float = o.phase
	var step := _mul(dt, CUT_RATE)
	var ahead := StageAnim.fpu_add(p, step)
	match int(o.mode):
		0:
			pass
		1:
			p = _wrap(ahead)
			o.open = _ease(o.open, CUT_OPEN, CUT_STEP)
		2, 3:
			if o.direct:
				p = maxf(0.0, StageAnim.fpu_add(p, -step)) if o.mode == 2 else minf(0.25, ahead)
				o.open = 1.0
			else:
				var goal := 0.0 if o.mode == 2 else 0.5
				if p != goal:
					p = goal if p < goal and ahead >= goal else _wrap(ahead)
				o.open = _ease(o.open, 1.0, CUT_STEP) if o.open < 1.0 else 1.0
		4:
			if p == 0.25 or p == 0.75:
				o.mode = 0
			elif p < 0.25 and ahead >= 0.25:
				p = 0.25
				o.mode = 0
			elif p < 0.75 and ahead >= 0.75:
				p = 0.75
				o.mode = 0
			else:
				p = _wrap(ahead)
		_:
			p = 0.0
	o.phase = p
	return p


## The product of two float32 values on the EE's FPU (`k`: a constant of the code, the float32 next to the literal).
static func _mul(v: float, k: float) -> float:
	return StageAnim.chop(v * EeMem.f(k))


## v one `step` nearer to `goal`, which it never passes.
static func _ease(v: float, goal: float, step: float) -> float:
	var to := EeMem.f(goal)
	if v < to:
		return minf(StageAnim.fpu_add(v, EeMem.f(step)), to)
	return maxf(StageAnim.fpu_add(v, -EeMem.f(step)), to) if v > to else v


## FUN_001d2698: the stare (local pose under the parent, whose scale is taken out).
func _stare(f: int, o: Dictionary, skeleton: Skeleton3D, place: Transform3D, local: Transform3D, of_parent: Vector3,
		opp_head: Vector3, camera: Vector3) -> Transform3D:
	if vm.gs16(MotionVM.G_MODE) != 1 or o.parent < 0:
		return local
	var parent := place * skeleton.get_bone_global_pose(o.parent) * Transform3D(Basis.from_scale(Vector3.ONE / of_parent), Vector3.ZERO)
	var world := parent * local
	var v := Vector3.ZERO
	var phase := vm.gs32(MotionVM.G_PHASE)
	if (phase - 1 >= 0 and phase - 1 < 3) or vm.gs32(0x419e38) != 0:
		v = (opp_head - world.origin).normalized()
	elif vm.gs16(0x419d1e) == 0x10:
		v = (camera - world.origin).normalized()
	else:
		var head := skeleton.find_bone("atama")
		v = (place.basis * skeleton.get_bone_global_pose(head).basis).x if head >= 0 else world.basis.x
	var x := world.basis.x
	var d := maxf(x.dot(v), o.cos)
	var axis := x.cross(v)
	if axis.length_squared() < EPS:
		return local
	var ang := atan2(sqrt(absf(1.0 - d * d)), d)
	world.basis = Basis(axis.normalized(), ang) * world.basis
	return parent.affine_inverse() * world


## FUN_0012f688(x, 1): x wrapped into [0, 1).
static func _wrap(x: float) -> float:
	if x >= 0.0:
		return StageAnim.fpu_add(x, -float(int(x))) if x >= 1.0 else x
	var n := -x
	return StageAnim.fpu_add(1.0, -(StageAnim.fpu_add(n, -float(int(n))) if n >= 1.0 else n))
