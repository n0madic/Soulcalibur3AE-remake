class_name WorldStep
extends RefCounted
## The battle's world step after both fighters' 1ST tasks (FUN_001dccb0, docs/06-combat-logic.md 8 / 8.0; A10 addresses), on
## the MotionVM memory model: the fighters at MotionVM.P1 / P2, their matrix arrays at +0x54d0 + 0x4000 x (+0xb90), the collision
## owner at +0x3df0.  Ported: the body push FUN_001b8950 (cylinders on the root slots, then the deepest sphere overlap of the
## shape lists), the move it gives the position (FUN_001e60b0), the root slot's frame delta (FUN_001e6158), the leash
## (FUN_001e6210), the external drift (FUN_001dcc38), the body point (FUN_001debb8) and the camera's midpoint / distance / yaw.
## With `stage` (StagePush on the stage's collision table) the stage push FUN_001bfaa0 runs between the body push and the
## follow, its contacts setting flag 0x26 / value 0x11; with `ground` the ground pass FUN_001de698 after the follow (GroundPass:
## height correction, inertia damping); while a throw holds, its sync (throw_sync) instead of the body push; with `hits` the hit
## detection FUN_001b8d80 (HitTest) and with `resolve` the contact pass sc3_hit_resolve_contacts for P1, then P2 (HitResolve)
## at the end.

const ARRAYS := 0x54d0
const ARRAY_STRIDE := 0x4000
const SLOT := 0x40
const SLOTS := 32
const OWNER := 0x3df0
const O_STATE := 0x218
const O_RADIUS := 0x21c
const O_RAMP := 0x220
const O_MASS := 0x224
const RAMP_STEP := 0.125
const RAMP_HIT := 0.375                   # 0x3ec00000 while the state is 1
const STAND_DROP := 0.99999994            # state 0: the bottom is slot 0's height - 1
const LEASH := 0x41a7fc                   # DAT_0041a7fc: the fighters' greatest distance
const LEASH_RULE := 0x4f                  # battle rule 0x4f of either side turns the leash off
const LEASH_MIN_SPEED := 0.0001           # 0x38d1b717: the least root speed of the leash's shares
const G_YAW := 0x419ddc                   # DAT_00419ddc: the camera's smoothed yaw (the push axis)
const G_YAW_RAW := 0x419dd8
const TRACK_STEP := 0.027777776           # the push axis's largest turn a frame (1/36)
const G_MID := 0x41a640
const G_DIST := 0x41a660
const DRIFT := 0x5239f0                   # DAT_005239f0[side]: the external drift is on
const DRIFT_DAMP := 0.97999996
const YAW_RATE := 0.027777776             # 1/36 turn a frame at most
const YAW_GAIN_MIN := 0.099999994

var vm: MotionVM
var m: EeMem
## Shape lists per fighter: [{center: Vector3 (slot frame), radius, weight, slot}] (the owner's +0x200 list, spheres only).
var bodies := {}
## Fighter -> {the sphere's place in the owner's list: its world centre} as the last body push saw it (before its shift and the
## leg IK); the game's shape objects keep the same at +0x30 (`body` of a `--world` capture since motion_world5.json, docs/08 5.1).
var centres := {}
var stage: StagePush = null
## The ground pass (FUN_001de698) after the follow; its floors come from `stage` (or the default floor without a table).
var ground: GroundPass = null
## The feet (FootSteps: FUN_001bdbc8 in the follow, FUN_001bcce0 before the ground pass) of the fighters in `feet_of`.
var feet: FootSteps = null
var feet_of: Array = []
## The hit detection (FUN_001b8d80) at the step's end while both fighters are in state 5 (+0x5354).
var hits: HitTest = null
var resolve: HitResolve = null


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m


func array_of(f: int) -> int:
	return f + ARRAYS + m.s32(f + 0xb90) * ARRAY_STRIDE


func slot_pos(f: int, s: int) -> Vector3:
	return m.v3(array_of(f) + SLOT * s + 0x30)


func slot_basis(f: int, s: int) -> Basis:
	var a := array_of(f) + SLOT * s
	return Basis(m.v3(a), m.v3(a + 16), m.v3(a + 32))


## Move every slot's translation of fighter f's current array by (dx, dz), add.s.
func shift(f: int, dx: float, dz: float) -> void:
	shift_array(m, array_of(f), dx, dz)


## The 32 slots of the array at `a` moved on the floor (add.s).
static func shift_array(m: EeMem, a: int, dx: float, dz: float) -> void:
	for s in SLOTS:
		m.wf(a + SLOT * s + 0x30, StageAnim.fpu_add(m.f32(a + SLOT * s + 0x30), dx))
		m.wf(a + SLOT * s + 0x38, StageAnim.fpu_add(m.f32(a + SLOT * s + 0x38), dz))


## FUN_001b8790 / FUN_001b87d0: the highest / lowest height over slots 2..22.
func _extreme(f: int, high: bool) -> float:
	var v := slot_pos(f, 2).y
	for s in range(3, 23):
		var y := slot_pos(f, s).y
		v = maxf(v, y) if high else minf(v, y)
	return v


## FUN_001b8810: the body's vertical extent [top, bottom] by the owner's state.
func extent(f: int) -> Vector2:
	var hi := 0.0
	var lo := 0.0
	match m.s32(f + OWNER + O_STATE):
		0:
			hi = _extreme(f, true)
			lo = slot_pos(f, 0).y - STAND_DROP
		1:
			hi = _extreme(f, true)
			lo = minf(minf(slot_pos(f, 16).y, slot_pos(f, 20).y), slot_pos(f, 15).y)
		2:
			hi = slot_pos(f, 3).y
			lo = _extreme(f, false)
		3:
			hi = _extreme(f, true)
			lo = slot_pos(f, 15).y
	return Vector2(maxf(hi, lo), minf(hi, lo))


## FUN_001b8950: push the two bodies apart along the yaw (turns), on the EE's FPU; returns true when the cylinders pushed.
func body_push(f1: int, f2: int, yaw: float) -> bool:
	var o1 := f1 + OWNER
	var o2 := f2 + OWNER
	for o in [o1, o2]:
		if m.s32(o + O_STATE) == 0:
			m.wf(o + O_RAMP, minf(StageAnim.fpu_add(m.f32(o + O_RAMP), RAMP_STEP), 1.0))
	var pushed := false
	var p1 := slot_pos(f1, 1)
	var p2 := slot_pos(f2, 1)
	var dx := StageAnim.fpu_add(p1.x, -p2.x)
	var dz := StageAnim.fpu_add(p1.z, -p2.z)
	var reach := StageAnim.fpu_add(m.f32(o1 + O_RADIUS), m.f32(o2 + O_RADIUS))
	var d2 := StageAnim.fpu_add(StageAnim.chop(dx * dx), StageAnim.chop(dz * dz))
	var dir := VuTrig.sincos(yaw)                              # (z, x) of the push axis
	var both := StageAnim.fpu_add(m.f32(o1 + O_MASS), m.f32(o2 + O_MASS))
	var share1 := EeMem.div(m.f32(o1 + O_MASS), both)          # each by its own mass share (as the code)
	var share2 := EeMem.div(m.f32(o2 + O_MASS), both)
	if d2 < StageAnim.chop(reach * reach):
		var e1 := extent(f1)
		var e2 := extent(f2)
		if not (e1.x <= e2.y or e2.x <= e1.y):
			var k := StageAnim.chop(StageAnim.fpu_add(reach, -EeMem.f(sqrt(d2))) * minf(m.f32(o1 + O_RAMP), m.f32(o2 + O_RAMP)))
			var kx := StageAnim.chop(dir.y * k)
			var kz := StageAnim.chop(dir.x * k)
			shift(f1, -StageAnim.chop(kx * share1), -StageAnim.chop(kz * share1))
			shift(f2, StageAnim.chop(kx * share2), StageAnim.chop(kz * share2))
			pushed = true
	for o in [o1, o2]:
		if m.s32(o + O_STATE) == 1:
			m.wf(o + O_RAMP, RAMP_HIT)
	var depth := _deepest(f1, f2)
	if depth > 0.0:
		var ex := StageAnim.chop(dir.y * depth)
		var ez := StageAnim.chop(dir.x * depth)
		var ex1 := StageAnim.chop(ex * share1)
		var ez1 := StageAnim.chop(ez * share1)
		shift(f1, -ex1, -ez1)
		shift(f2, StageAnim.fpu_add(ex, -ex1), StageAnim.fpu_add(ez, -ez1))
		pushed = true
	return pushed


## The shape phase: the deepest sphere-sphere overlap (r1 + r2 - |c1 - c2|) x min(w1, w2) (FUN_001b9a38 / FUN_001b7b98).
func _deepest(f1: int, f2: int) -> float:
	var best := 0.0
	var l1 := body_spheres(f1)
	var l2 := body_spheres(f2)
	var c1 := _centres(f1, l1)
	var c2 := _centres(f2, l2)
	for i in l1.size():
		var a: Dictionary = l1[i]
		var ca: Vector3 = c1[i]
		for j in l2.size():
			var b: Dictionary = l2[j]
			var cb: Vector3 = c2[j]
			var r: float = a.radius + b.radius
			if ca.distance_squared_to(cb) < r * r * NEAR:
				best = maxf(best, StageAnim.chop(_overlap(ca, cb, StageAnim.fpu_add(a.radius, b.radius)) * minf(a.weight, b.weight)))
	return best


const NEAR := 1.0001                      # the pairs the engine's floats may tell apart otherwise go through _overlap


## FUN_001b7b98: r - |a - b|, 0 when apart.
static func _overlap(a: Vector3, b: Vector3, r: float) -> float:
	var x := StageAnim.fpu_add(a.x, -b.x)
	var y := StageAnim.fpu_add(a.y, -b.y)
	var z := StageAnim.fpu_add(a.z, -b.z)
	var d2 := StageAnim.chop_add(StageAnim.chop_add(StageAnim.chop(x * x), StageAnim.chop(y * y)), StageAnim.chop(z * z))   # mula.s / madd.s
	return StageAnim.fpu_add(r, -EeMem.f(sqrt(d2))) if d2 < StageAnim.chop(r * r) else 0.0


## The world centres of fighter `f`'s active body spheres `list`, kept in `centres` by their place in the owner's list.
func _centres(f: int, list: Array) -> Array:
	var out := []
	var kept := {}
	for i in list.size():
		var c := _center(f, list[i])
		out.append(c)
		kept[(list[i] as Dictionary).get("index", i)] = c
	centres[f] = kept
	return out


## The fighter's active body spheres: `bodies[f]` when given, else the owner's list +0x200 (HitShapes; command 39 switches
## its layers).
func body_spheres(f: int) -> Array:
	if bodies.has(f):
		return bodies[f]
	var out := []
	var s := m.u32(f + OWNER + 0x200)
	var n := 0
	while s != 0 and m.has(s, 0x60):
		if m.u8(s + 0xe) == 0 and m.u16(s + 0xc) != 0:
			out.append({center = m.v3(s + 0x20), radius = m.f32(s + 0x50),
					weight = m.f32(s + 0x58), slot = m.u32(s + 0x5c), index = n})
		n += 1
		s = m.u32(s + 0x10)
	return out


## FUN_001b9980: a sphere's centre = its local centre x the slot's matrix (FUN_00102f28, on the VU).
func _center(f: int, sh: Dictionary) -> Vector3:
	return StageAnim.vu_point(m.xf(array_of(f) + SLOT * int(sh.slot)), sh.center)


## FUN_001e60b0: the fighter's position follows the root slot's move (old - new subtracted), +0x4390 / +0x4394 keep it,
## +0x438c sums its length.
func follow(f: int, moved_x: float, moved_z: float) -> void:
	m.wf(f + 0x4390, moved_x)
	m.wf(f + 0x4394, moved_z)
	m.wf(f + MotionVM.F_POS, StageAnim.fpu_add(m.f32(f + MotionVM.F_POS), -EeMem.f(moved_x)))
	m.wf(f + MotionVM.F_POS + 8, StageAnim.fpu_add(m.f32(f + MotionVM.F_POS + 8), -EeMem.f(moved_z)))
	m.wf(f + 0x438c, StageAnim.fpu_add(m.f32(f + 0x438c), flat(EeMem.f(moved_x), EeMem.f(moved_z))))


## FUN_001030f8: the x z length on the EE's FPU (mula.s / madd.s: chop_add; SQRT.S rounds to the nearest).
static func flat(x: float, z: float) -> float:
	return EeMem.f(sqrt(StageAnim.chop_add(StageAnim.chop(x * x), StageAnim.chop(z * z))))


## FUN_001e6210 [B03 0x1e5d28]: keep the fighters within DAT_0041a7fc (8 m in the captures) of each other on the floor (x z,
## FUN_00103190): unless either is over the void (flag 0x32) or either side has battle rule 0x4f, a fighter farther than that
## moves toward the other by the overshoot x its share, its root speed squared over both (FUN_001030f8: the x z length of
## +0x44b0, at least 0.0001).  The world step runs it for P1, then for P2 on the positions as they stand.  [C code]
func leash(f: int) -> void:
	var o := m.u32(f + MotionVM.F_OPP)
	var dx := StageAnim.fpu_add(m.f32(f + MotionVM.F_POS), -m.f32(o + MotionVM.F_POS))
	var dz := StageAnim.fpu_add(m.f32(f + MotionVM.F_POS + 8), -m.f32(o + MotionVM.F_POS + 8))
	var d := flat(dx, dz)
	var limit := m.f32(MotionVM.g(LEASH))
	if BattleRules.on(vm, 0, LEASH_RULE) or BattleRules.on(vm, 1, LEASH_RULE):
		return
	if m.u8(f + 0x23a2) != 0 or m.u8(o + 0x23a2) != 0 or d <= limit:
		return
	var s1 := _speed(f)
	var s2 := _speed(o)
	var share := EeMem.f(s1 * s1 / (s1 * s1 + s2 * s2))
	var way := VuTrig.sincos(VuTrig.atan_t(dx, dz))
	var k := StageAnim.chop(StageAnim.fpu_add(d, -limit) * share)
	m.wf(f + MotionVM.F_POS + 8, StageAnim.fpu_add(m.f32(f + MotionVM.F_POS + 8), -StageAnim.chop(k * way.y)))
	m.wf(f + MotionVM.F_POS, StageAnim.fpu_add(m.f32(f + MotionVM.F_POS), -StageAnim.chop(k * way.x)))


## The feet's slide (FUN_001bdbc8), which the follow FUN_001e60b0 calls last, for a fighter with feet.
func _slide(f: int) -> void:
	if feet != null and f in feet_of:
		feet.slide(f)


## The leash's root speed: the x z length of +0x44b0 (FUN_001030f8), at least LEASH_MIN_SPEED.
func _speed(f: int) -> float:
	var v := flat(m.f32(f + 0x44b0), m.f32(f + 0x44b8))
	return v if v > LEASH_MIN_SPEED else LEASH_MIN_SPEED


## FUN_001e6158: the root slot's move this frame (+0x44b0) and its half-eased average (+0x44a0; the drift +0x4490 copies it
## while the side's drift is off).
func root_delta(f: int) -> void:
	var now := slot_pos(f, 1)
	var prev_ptr := m.u32(f + 0xb98)
	var prev := Vector3(m.f32(prev_ptr + 0x70), m.f32(prev_ptr + 0x74), m.f32(prev_ptr + 0x78)) if m.has(prev_ptr + 0x70, 12) else now
	for k in 3:
		var d := StageAnim.fpu_add(now[k], -prev[k])
		var was := m.f32(f + 0x44a0 + 4 * k)
		m.wf(f + 0x44b0 + 4 * k, d)
		m.wf(f + 0x44a0 + 4 * k, StageAnim.fpu_add(was, StageAnim.chop(StageAnim.fpu_add(d, -was) * 0.5)))
	if vm.gs32(DRIFT + 4 * m.s8(f + MotionVM.F_SLOT)) == 0:
		m.wf(f + 0x4498, m.f32(f + 0x44a8))
		m.wf(f + 0x4490, m.f32(f + 0x44a0))


## FUN_001e6370: the mass a fighter pushes with (owner +0x224, set every world step before the push): the opponent's blend
## channel 7 (+0x2618: twice its share of the weights, MotionVM.weight_share) x 1.0, 1.5 (value 0 = 5, or airborne flags 0x2390 / 0x2374 without 0x2382), 0.625 (airborne with 0x2382),
## 0.5625 (value 0 = 2, or flag 0x2372), 0.25 (value 0 = 6 / 7, or flag 0x2383), x 0.1875 more with flag 0x238b; 0 in a throw.
## The result also goes to the fighter's blend channel 1 (+0x2600).
func mass(f: int) -> float:
	var o := m.u32(f + MotionVM.F_OPP)
	if m.u8(f + 0x238c) != 0 or m.u8(o + 0x238c) != 0:
		return 0.0
	var v := m.u16(f + MotionVM.F_VALUES)
	var k := 1.0
	if v == 5:
		k = 1.5
	elif v == 6 or v == 7:
		k = 0.25
	elif v == 2:
		k = 0.5625
	elif m.u8(f + 0x2390) != 0 or m.u8(f + 0x2374) != 0:
		k = 0.625 if m.u8(f + 0x2382) != 0 else 1.5
	elif m.u8(f + 0x2383) != 0:
		k = 0.25
	elif m.u8(f + 0x2372) != 0:
		k = 0.5625
	if m.u8(f + 0x238b) != 0:
		k *= 0.1875
	var w := EeMem.f(k * m.f32(o + MotionVM.F_BLEND + 4 * 7))
	vm.set_blend_channel(f, w, -1.0, 1)
	return w


const THROWER := 0x419e04                # DAT_00419e04: the fighter whose throw holds (command 26, FUN_001b51c0)
const THROW_FRAMES := 0x419e0c           # DAT_00419e0c: the throw's world steps
const THROW_SIDE := 0x41b3ec             # DAT_0041b3ec: 0 the thrower carries the momentum, 1 the victim


## FUN_001dccb0's throw branch (instead of the body push while either fighter holds flag 0x238c): on the throw's first step
## the thrower's root move (FUN_001e6158) is taken back out of its array, and 1/16 of it becomes the drift +0x4480 / +0x4488 of
## the thrower (`+0x46e4` = 0x8000) or, reversed, of the victim when the thrower's attack record +0x3a is set (0x10000); at
## step 0x10 both drifts stop.  The victim's height follows the thrower's while its player +0x418 is under +0x437c.
func throw_sync() -> void:
	var t := m.u32(MotionVM.g(THROWER))
	if t == 0 or not m.has(t + MotionVM.F_OPP, 4):
		vm.log_unknown("world step: a throw without its thrower (DAT_00419e04)")
		return
	var v := m.u32(t + MotionVM.F_OPP)
	var n := m.s32(MotionVM.g(THROW_FRAMES))
	if n == 0:
		root_delta(t)
		var cur := m.u32(t + 0xb94)
		m.wf(cur + 0x70, StageAnim.fpu_add(m.f32(cur + 0x70), -m.f32(t + 0x44b0)))
		m.wf(cur + 0x78, StageAnim.fpu_add(m.f32(cur + 0x78), -m.f32(t + 0x44b8)))
		var own := true
		var atk := m.u32(t + 0x3b58)
		if atk != 0:
			own = m.s16(atk + 0x3a) == 0
		if own:
			m.wf(t + 0x4480, m.f32(t + 0x44b0) * 0.0625)
			m.wf(t + 0x4488, m.f32(t + 0x44b8) * 0.0625)
			m.w32(MotionVM.g(THROW_SIDE), 0)
			m.w32(t + 0x46e4, 0x8000)
		else:
			m.wf(v + 0x4480, -m.f32(t + 0x44b0) * 0.0625)
			m.wf(v + 0x4488, -m.f32(t + 0x44b8) * 0.0625)
			m.w32(MotionVM.g(THROW_SIDE), 1)
			m.w32(t + 0x46e4, 0x10000)
	elif n == 0x10:
		for fi in [t, v]:
			m.wf(fi + 0x4480, 0.0)
			m.wf(fi + 0x4488, 0.0)
	if m.f32(v + 0x418) < m.f32(v + 0x437c):
		m.wf(v + MotionVM.F_POS + 4, m.f32(t + MotionVM.F_POS + 4))
	m.w32(MotionVM.g(THROW_FRAMES), n + 1)


## FUN_001b3a28: the flags the other fighter set on this one's opponent (MotionVM.set_opp_flag) take effect.
static func opp_flags(on: MotionVM, f: int) -> void:
	var mem := on.m
	var o := mem.u32(f + MotionVM.F_OPP)
	for i in 0x56:
		if mem.u8(o + 0x24c8 + i) != 0:
			on.set_flag(o, i, mem.u8(o + 0x251e + i), 0xf)
			mem.w8(o + 0x24c8 + i, 0)


const F_SEEN := 0x4460                    # the point of the fighter the stage's occluders keep in view (vec4)
const F_SEEN_HELD := 0x23a2               # flag 0x32: the point stays where it is
const NO_SEEN_PHASES := [6, 7]            # the stage intro and the entrances hand over none
const DEMO_PHASES := [0x14, 0x15]         # the demonstration: its one fighter's body point


## The very start of the feet task FUN_001ddc78 [B03 0x1ddc58], held fighters included: the points it hands to the frame's draw
## list (FUN_00107928, entries of type 9), between which and the camera the stage's occluder quads hide the stage
## (StageAnim.targets): both fighters' +0x4460 = their body points +0x4450, left alone under flag 0x32 [C code; C capture: the
## two pointers in the render context of 62 save states, +0x4460 on 6304 of 6308 frames of shake_slams1.json, 4 read torn].
static func seen_points(on: MotionVM, phase: int, f1: int, f2: int) -> Array[Vector3]:
	var mem := on.m
	if phase in NO_SEEN_PHASES:
		return []
	if phase in DEMO_PHASES:
		return [mem.v3(on.gs32(MotionVM.G_HUMAN) + 0x4450)]
	var out: Array[Vector3] = []
	for f: int in [f1, f2]:
		if mem.u8(f + F_SEEN_HELD) == 0:
			mem.copy(f + F_SEEN, f + 0x4450, 16)
		out.append(mem.v3(f + F_SEEN))
	return out


## The head of the feet task FUN_001ddc78 [B03 0x1ddc58] (neither fighter held): the flags each 2ND task set on its opponent
## take effect in this frame, not in the next one; then an attacking fighter (flag 0x1b) takes the contact frames of its
## opponent's attack (+0x3b8a .. +0x3b90, -1 without one) into +0x3a40 .. +0x3a46, the words the queries 0x4b .. 0x4f and
## 0xbba .. 0xbbc of its script read, which a hit writes too [C code; C capture: shake_slams1.json, equal on its 1435 frames
## under flag 0x1b, no deferred flag pending at the end of any frame].
static func feet_flags(on: MotionVM, f1: int, f2: int) -> void:
	var mem := on.m
	if BattleStats.held(mem, f1, f2):
		return
	opp_flags(on, f1)
	opp_flags(on, f2)
	for f in [f1, f2]:
		if mem.u8(f + 0x238b) != 0:
			var o := mem.u32(f + MotionVM.F_OPP)
			for k in 4:
				mem.w16(f + 0x3a40 + 2 * k, mem.u16(o + 0x3b8a + 2 * k))


## FUN_001b5378: a held throw (DAT_005239d8 = the thrower, MotionCmd.throw_hold) starts the victim's motion on channel 1
## (the thrower's motion and clip, mirrored), counts the throw (FUN_001a3498), puts the victim in value 9 = 0xd, sets its
## damage +0x3a20 / +0x3a24 / +0x3a28 from the thrower's attack record (+0x3b60, s16 +0; x4 in DAT_0041a6f4's mode), stops
## both (FUN_001e3fe8) and starts the thrower's weapon trail for 8 frames.
func throw_start() -> void:
	var t := vm.gs32(0x5239d8)
	if t == 0 or not m.has(t + MotionVM.F_OPP, 4):
		return
	m.w32(MotionVM.g(0x5239d8), 0)
	var v := m.u32(t + MotionVM.F_OPP)
	vm.motion_start(0.0, v, 1, vm.gs32(0x5239dc), vm.gs32(0x5239e0), -1, 1, 0)
	BattleStats.thrown(vm, t)                          # FUN_001a3498
	vm.set_value(v, 9, 0xd, 4)
	var dmg := 0.0
	var atk := m.u32(t + 0x3b60)
	if atk != 0 and m.has(atk, 2):
		dmg = float(m.s16(atk))
		if BattleRules.any(vm):
			dmg = StageAnim.chop(dmg * BattleRules.damage_factor(vm, v))
	if vm.gs32(0x41a6f4) != 0:
		dmg *= 4.0
	for a in [0x3a20, 0x3a28, 0x3a24]:
		m.wf(v + a, dmg)
	m.wf(v + 0x3a2c, 0.0)
	m.wf(v + 0x3a30, 0.0)
	for fi in [t, v]:                                  # FUN_001e3fe8
		for a in [0x3af0, 0x4488, 0x4484, 0x4480, 0x4478, 0x4474, 0x4470, 0x3ae8, 0x3ae4, 0x3ae0, 0x4498, 0x4494, 0x4490,
				0x4380, 0x3af8, 0x3af4]:
			m.wf(fi + a, 0.0)
	MotionCmd.trail(vm, t, 8)


## FUN_001debb8: the body point +0x4450 = the current matrix array's slot 1 (slot 21 in state +0x25b8 = 1, lying).
func body_point(f: int) -> void:
	var a := f + ARRAYS + m.s32(f + 0xb90) * ARRAY_STRIDE + SLOT * (21 if m.s16(f + 0x25b8) == 1 else 1) + 0x30
	for k in 3:
		m.w32(f + 0x4450 + 4 * k, m.u32(a + 4 * k))


## FUN_001dec00(0, f): the followed point +0x3d70 (the look's and the cameras' target) takes back the push +0x4390 / +0x4394
## (x 0.98) and eases toward the body point by +0x2610; its height too unless ringed out (flag 0x33), at least 0.8.  Not while
## lying (+0x25b8 = 1: relation() moves it).
func follow_point(f: int) -> void:
	if m.s16(f + 0x25b8) == 1:
		return
	var k := m.f32(f + 0x2610)
	var x := EeMem.f(m.f32(f + 0x3d70) - EeMem.f(m.f32(f + 0x4390) * 0.97999996))
	var z := EeMem.f(m.f32(f + 0x3d78) - EeMem.f(m.f32(f + 0x4394) * 0.97999996))
	m.wf(f + 0x3d70, EeMem.f(x + EeMem.f((m.f32(f + 0x4450) - x) * k)))
	m.wf(f + 0x3d78, EeMem.f(z + EeMem.f((m.f32(f + 0x4458) - z) * k)))
	if m.u8(f + 0x23a3) == 0:
		var y := m.f32(f + 0x3d74)
		m.wf(f + 0x3d74, maxf(EeMem.f(y + EeMem.f((m.f32(f + 0x4454) - y) * k)), 0.79999995))


## FUN_001dccb0 after the ground pass (A10 0x1dd4c0 ..): the fighters' midpoint (of their body points +0x4450) DAT_0041a640,
## their horizontal distance DAT_0041a660, the bearing P1 -> P2 DAT_00419dd8 = atan2(dz, dx) in turns and the push axis
## DAT_00419ddc easing toward it once both fighters have run a frame (+0x4384 > 0): by the wrapped difference times the larger
## of the two tracking strengths +0x432c / 2 (P1's at least 0.1), at most 1/36 turn a frame; before that it jumps to the
## bearing.  The next frame's body push runs along it.
func track(f1: int, f2: int) -> void:
	var a := Vector3(m.f32(f1 + 0x4450), m.f32(f1 + 0x4454), m.f32(f1 + 0x4458))
	var b := Vector3(m.f32(f2 + 0x4450), m.f32(f2 + 0x4454), m.f32(f2 + 0x4458))
	var dx := StageAnim.fpu_add(b.x, -a.x)
	var dz := StageAnim.fpu_add(b.z, -a.z)
	for k in 3:
		m.wf(MotionVM.g(G_MID) + 4 * k, EeMem.f(StageAnim.fpu_add(a[k], b[k]) * 0.5))
	m.wf(MotionVM.g(G_DIST), flat(dx, dz))
	var raw := VuTrig.atan_t(dz, dx)
	m.wf(MotionVM.g(G_YAW_RAW), raw)
	var yaw := raw
	if m.s32(f1 + 0x4384) > 0 and m.s32(f2 + 0x4384) > 0:
		var d := MotionVM.wrap_turn(StageAnim.fpu_add(raw, -m.f32(MotionVM.g(G_YAW))))
		var k1 := maxf(EeMem.f(m.f32(f1 + 0x432c) * 0.5), 0.099999994)
		var k2 := EeMem.f(m.f32(f2 + 0x432c) * 0.5)
		d = clampf(StageAnim.chop(d * maxf(k1, k2)), -TRACK_STEP, TRACK_STEP)
		yaw = MotionVM.wrap_turn(StageAnim.fpu_add(m.f32(MotionVM.g(G_YAW)), EeMem.f(d)))
	m.wf(MotionVM.g(G_YAW), yaw)


## FUN_001dccb0 before the hit detection (A10 0x1dd630 ..): the defender `f` takes the attacker `o`'s attack for the contact
## pass, +0x3b50 the record, +0x3b44 / +0x3b54 its two words: the running attack (+0x3b5c / +0x3b68 / +0x3b60) or, while one is
## pending (+0x3c08 != 0), the pending one (+0x3c0c / +0x3c08 / +0x3c10).
func attack_records(f: int, o: int) -> void:
	var pending := m.u32(o + 0x3c08) != 0
	m.w32(f + 0x3b50, m.u32(o + (0x3c0c if pending else 0x3b5c)))
	m.w32(f + 0x3b44, m.u32(o + (0x3c08 if pending else 0x3b68)))
	m.w32(f + 0x3b54, m.u32(o + (0x3c10 if pending else 0x3b60)))


## The world task while a side has no model (FUN_001dd838 [B03 0x1dd818]; FUN_001dd9f0 makes it instead of FUN_001dccb0 when
## P1's or P2's +0x2340 is 0: the demonstration, game mode 10): fighter `f` alone, unless busy (+0x22c4) or not ready
## (sc3_fighter_ready(f, 1)): its stage push (FUN_001c0128(f, 0), its first wall contact flag 0x26 / value 0x11, no battle
## rule's test), the follow of its root slot's move with the feet's slide (FUN_001e60b0), the root speed (FUN_001e6158),
## +0x23fa = +0x23a4, the feet's measure (FUN_001bcce0), the ground pass (FUN_001de698; not for the id 0x18 in mode 10), the body
## and followed points; the midpoint DAT_0041a640 is its body point, the distance DAT_0041a660 0 and the bearing DAT_00419dd8 its
## facing +0x43d4.  No body push, leash, hit detection or contact pass.  [C code]
func push_and_follow_one(f: int) -> void:
	if m.u8(f + 0x22c4) != 0 or not (resolve if resolve != null else HitResolve.new(vm)).ready(f):
		return
	var r := slot_pos(f, 1)
	if stage != null:
		var contact := stage.fighter(f, false)
		vm.set_flag(f, 0x26, int(contact != 0), 8)
		vm.set_value(f, 0x11, contact, 8)
	var n := slot_pos(f, 1)
	follow(f, StageAnim.fpu_add(r.x, -n.x), StageAnim.fpu_add(r.z, -n.z))
	_slide(f)
	root_delta(f)
	m.w8(f + 0x23fa, m.u8(f + 0x23a4))
	if feet != null and f in feet_of:
		feet.measure(f)
	if ground != null and not (m.s16(f + MotionVM.F_ID) == ONE_SIDED_NO_GROUND and vm.gs16(HitReact.G_MODE_ID) == EnbuDemo.MODE):
		ground.ground(f)
	light_zone(f)
	body_point(f)
	follow_point(f)
	for k in 3:
		m.w32(MotionVM.g(G_MID) + 4 * k, m.u32(f + 0x4450 + 4 * k))
	m.wf(MotionVM.g(G_DIST), 0.0)
	m.w32(MotionVM.g(G_YAW_RAW), m.u32(f + 0x43d4))


## FUN_001be3d0 after the ground pass: the light zones of the fighters that have a model.  Not ported: its ramps of sound bus 24 on
## the ring levels, on which nothing plays (docs/05 5.1).
func light_zones(f1: int, f2: int) -> void:
	for f in [f1, f2]:
		if m.s32(f + BattleLoad.F_LOADED) != 0:
			light_zone(f)


## FUN_001bddf0: the light level of the ground under `f` (LightZones).
func light_zone(f: int) -> void:
	if m.has(MotionVM.g(LightZones.MGR), LightZones.SIZE):
		LightZones.step(m, m.s8(f + 0x22c0) & 1, vm.gs32(RoundFlow.G_STAGE))


const ONE_SIDED_NO_GROUND := 0x18         # FUN_001dd838: this fighter id skips the ground pass in game mode 10


## The body push part of FUN_001dccb0 for both fighters: masses, push, stage push, then the positions follow their root
## slots, the root speeds and the leash, and the ground pass runs.
func push_and_follow(f1: int, f2: int) -> void:
	opp_flags(vm, f1)
	opp_flags(vm, f2)
	throw_start()
	m.wf(f1 + OWNER + O_MASS, mass(f1))
	m.wf(f2 + OWNER + O_MASS, mass(f2))
	var r1 := slot_pos(f1, 1)
	var r2 := slot_pos(f2, 1)
	var pushed := false
	if m.u8(f1 + 0x238c) != 0 or m.u8(f2 + 0x238c) != 0:
		throw_sync()
		pushed = true
	else:
		pushed = body_push(f1, f2, m.f32(MotionVM.g(G_YAW)))
	if stage != null:
		var contacts: Array = stage.push_both(f1, f2, pushed)
		for k in 2:
			var f: int = [f1, f2][k]
			if not vm.rule_on(f, 6):                        # battle rule 6's wall (BattleRules)
				vm.set_flag(f, 0x26, int(contacts[k] != 0), 8)
				vm.set_value(f, 0x11, contacts[k], 8)
			else:
				vm.log_unknown("world step: the training wall counter (DAT_003e2044)")
	var n1 := slot_pos(f1, 1)
	var n2 := slot_pos(f2, 1)
	follow(f1, StageAnim.fpu_add(r1.x, -n1.x), StageAnim.fpu_add(r1.z, -n1.z))               # each follow ends with the feet's slide (FUN_001bdbc8)
	_slide(f1)
	follow(f2, StageAnim.fpu_add(r2.x, -n2.x), StageAnim.fpu_add(r2.z, -n2.z))
	_slide(f2)
	root_delta(f1)                                     # FUN_001e6158 and the leash FUN_001e6210, each P1 then P2 (FUN_001dccb0)
	root_delta(f2)
	leash(f1)
	leash(f2)
	if feet != null:                                   # FUN_001bcce0 before the ground pass
		for f in [f1, f2]:
			if f in feet_of:
				feet.measure(f)
	if ground != null:
		ground.ground(f1)
		ground.ground(f2)
	light_zones(f1, f2)
	for f in [f1, f2]:
		body_point(f)
		follow_point(f)
	track(f1, f2)
	attack_records(f1, f2)
	attack_records(f2, f1)
	if hits != null and m.s32(f1 + 0x5354) == 5 and m.s32(f2 + 0x5354) == 5:
		hits.run(f1 + OWNER, m.u32(f1 + 0xb94), f2 + OWNER, m.u32(f2 + 0xb94),
				[hits.low_attack(f1, 6), hits.low_attack(f1, 7), hits.low_attack(f2, 6), hits.low_attack(f2, 7)])
	if resolve != null:                                 # FUN_001dccb0's end: P1, then P2, whatever their states
		resolve.resolve(f1)
		resolve.resolve(f2)
