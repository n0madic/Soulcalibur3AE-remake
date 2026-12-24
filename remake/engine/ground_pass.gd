class_name GroundPass
extends RefCounted
## The ground pass of the world step (FUN_001de698 per fighter after the follow and the leash; docs/06-combat-logic.md 8.0.3;
## A10 addresses) on the MotionVM memory model: the feet probes against the floor (FUN_001c8f68 on the pose object's contact
## block fighter +0x1f30) give a height correction (+0x1ff4, +0x4354) the position's y takes; landing or a ground contact
## below the feet runs the gravity ramp (FUN_001d5c88) and may slow the inertia by 0.7; on the ground the inertia +0x4470 /
## +0x4478 is damped by +0x25fc (0.8545, 0.91 with flag 0x2373).  The floor is the stage push's (StagePush.floor_at: the
## collision table, or the +-15 m default without one).  Then the legs (LegIK: FUN_001de258, then FUN_001c76a8 unless rung
## out) and the pose blend that ends the leg pass (PoseBlend).  Not ported: the slope descent +0x4198 of DAT_0041a7f4 (logged).

const CONTACTS := 0x1f30                  # 8 entries of 6 floats: y, floor, touching (int), kind (int), y over slot 0, -
const CORRECTION := 0x1ff4                # contact block + 0xc4: the height correction (block word 0x31)
const SLOPE := 0x200c                     # contact block word 0x37: added to every floor
const FEET_SLOTS := [0, 17, 21, 1, 5, 16, 20, 3]   # DAT_004c3288: the probe slot of each entry
const DAMP_GROUND := 0x3f5abfff           # +0x25fc: 0.8545
const DAMP_STANCE := 0x3f68f5c2           # 0.91 with flag 0x2373
const LAND_SLOW := 0.7
const REACH := 0.39999998
const RING_OUT := 0x23a3                  # status flag 0x33

var vm: MotionVM
var m: EeMem
var floor_src: StagePush
var legs: LegIK                           # FUN_001de258 / FUN_001c76a8 after the pass (null: off; the blend still runs)
var blend := true                         # false: the arrays are a capture's final ones, already blended (the world check)


func _init(machine: MotionVM, floors: StagePush) -> void:
	vm = machine
	m = machine.m
	floor_src = floors
	legs = LegIK.new(machine, floors)


func _floor(x: float, z: float) -> float:
	return floor_src.floor_at(x, z, 0)[0]


func _slot(f: int, s: int) -> Transform3D:
	return floor_src.xf(f, s)


## FUN_001de698.
func ground(f: int) -> void:
	var info := m.u32(f + 0x234c)
	if info != 0 and m.has(info + 7) and m.u8(info + 7) == 6:
		return
	var air2390 := m.u8(f + 0x2390)
	var air2382 := m.u8(f + 0x2382)
	var air2385 := m.u8(f + 0x2385)
	var low2374 := m.u8(f + 0x2374)
	var st := m.u16(f + 0x2586)
	var air := air2390 | air2382 | air2385
	if st > 0x10 and st < 0x13:
		air |= 1
	if not BattleRules.any(vm):
		m.wf(f + 0x4198, 0.0)
	else:
		vm.log_unknown("ground pass: the slope descent +0x4198 (DAT_0041a7f4)")
	var slope := m.f32(f + 0x4198)
	var mode := int(air != 0)
	if low2374 != 0 or m.u8(f + 0x2384) != 0:
		mode |= 2
	if m.u8(f + 0x23b4) != 0:
		mode |= 4
	m.wf(f + 0x419c, -slope)
	feet(f, mode)
	m.wf(f + SLOPE, -slope)
	var h := m.f32(f + CORRECTION)
	if m.u8(f + 0x23a2) != 0 and m.u8(f + 0x2399) == 0 and air2385 == 0 and low2374 != 0:
		h = maxf(h, 0.0)
	m.wf(f + 0x4354, h)
	var slowed := false
	var landing := false
	var lands := 0
	if air2382 != 0:
		lands = air2382
		if air2390 != 0:
			landing = st == 0xe
	var bounce := lands != 0 and air2390 != 0 and air2385 != 0
	if h < 0.0 or landing or bounce:
		gravity(f)
		if h < -0.19999999:
			vm.set_flag(f, 0x20, 1, 4)
		if m.u8(f + 0x2373) != 0:
			vm.set_flag(f, 0x20, 0, 4)
			if m.u8(f + 0x2383) == 0 and air2382 == 0:
				slowed = true
				_scale_inertia(f, LAND_SLOW)
	else:
		var y := m.f32(f + MotionVM.F_POS + 4)
		if m.u8(f + RING_OUT) == 0 or h <= 0.0:
			m.wf(f + MotionVM.F_POS + 4, y + h)
		if (air2390 == 0 and (m.u64(f + 0x3e8) >> 4) & 1 != 0) or air2390 != 0:
			if air2382 == 0:
				slowed = true
				_scale_inertia(f, LAND_SLOW)
		vm.set_flag(f, 0x20, 0, 4)
		if air2382 == 0:
			m.wf(f + 0x4380, 0.0)
			m.wf(f + 0x4484, 0.0)
			m.wf(f + 0x4474, 0.0)
	m.wf(f + 0x4354, h)
	# the airborne flag 0x20 as this pass left it (the code reads +0x2390 again): the frame that lifts the fighter above 0.2 m
	# damps no more, the one that puts them back down does
	if not slowed and m.u8(f + 0x2390) == 0 and low2374 == 0:
		m.w32(f + 0x25fc, DAMP_STANCE if m.u8(f + 0x2373) != 0 else DAMP_GROUND)
		var side := m.s8(f + MotionVM.F_SLOT)
		if BattleRules.on(vm, side, 5) and vm.gs32(0x5239f0 + 4 * side) != 0:     # battle rule 5
			m.wf(f + 0x4470, 0.0)
			m.wf(f + 0x4478, 0.0)
		_scale_inertia(f, m.f32(f + 0x25fc))
	if legs != null:
		legs.plant(f)
	if m.u8(f + RING_OUT) == 0:                      # B03 FUN_001de678: no leg pass once rung out (docs/10 G2), so no blend
		if legs != null:
			legs.solve(f)
		if blend:
			PoseBlend.run(m, f)                      # the leg pass's end: FUN_001c7380 toward +0x20a0 (also without the legs)


func _scale_inertia(f: int, k: float) -> void:
	m.wf(f + 0x4470, StageAnim.chop(m.f32(f + 0x4470) * EeMem.f(k)))
	m.wf(f + 0x4478, StageAnim.chop(m.f32(f + 0x4478) * EeMem.f(k)))


## FUN_001d5c88: the gravity ramp +0x4380 grows by 0.001 a frame up to 0.006 (0.002 / 0.012 under battle rule 0xf while
## some rule is set).
func gravity(f: int) -> void:
	var step := 0.00099999993
	var top := 0.0059999996
	if BattleRules.any(vm) and vm.rule_on(f, 0xf):
		step = 0.0019999999
		top = 0.011999999
	if vm.gs8(0x399562) != 0:
		step *= vm.gf(0x399570, 1.0)
	m.wf(f + 0x4380, minf(m.f32(f + 0x4380) + step, top))


## FUN_001c8f68: the eight contact entries (FEET_SLOTS: placement, the two feet - ankle or toe, whichever stands lower over its
## floor -, the root with three floors 0.1 m around it, a point 0.15 m before the head, the knees, mune2 - with the midpoint of
## slots 3 / 4 -) and the correction of the placement's height toward the floor: airborne (mode 1) the entry nearest above its
## floor, on the ground a quarter of the way to the floors of the two lowest touching entries.
func feet(f: int, mode: int) -> void:
	var p := f + CONTACTS
	var m_low := mode & ~4
	var add := m.f32(p + 4 * 0x37)
	m.wf(p + 4 * 0x31, 0.0)
	m.w32(p + 4 * 0x32, m_low)
	var base_y := _slot(f, 0).origin.y
	for i in 8:
		var e := p + 0x18 * i
		var t := _slot(f, FEET_SLOTS[i])
		var y := t.origin.y
		var fl := 0.0
		var kind := 0
		match i:
			1, 2:
				var a := _slot(f, 17 if i == 1 else 21).origin
				var b := _slot(f, 18 if i == 1 else 22).origin
				var hb := _floor(b.x, b.z) + add
				var ha := _floor(a.x, a.z) + add
				var db := b.y - hb
				var da := a.y - ha
				fl = ha
				y = a.y
				if db >= 0.0:
					if da >= 0.0 and absf(ha - hb) >= REACH and ha < hb:
						fl = hb
						y = b.y
				elif da < 0.0 and db > da:
					fl = hb
					y = b.y
				kind = 1
			3:
				var d := Vector3(t.basis.x.x, 0.0, t.basis.x.z)
				d = d.normalized() * 0.099999994 if d.length() > 0.0 else d
				var o := t.origin
				var h1 := _floor(o.x + d.x, o.z + d.z) + add
				var h2 := _floor(o.x + d.x * -0.5 + d.z * 0.8660254, o.z + d.x * -0.8660254 + d.z * -0.5) + add
				var h3 := _floor(o.x + d.x * -0.5 + d.z * -0.8660254, o.z + d.x * 0.8660254 + d.z * -0.5) + add
				fl = maxf(maxf(h1, h2), h3)
			4:
				var q := t * Vector3(0.0, 0.0, 0.14999999)
				fl = _floor(q.x, q.z) + add
				y = q.y
				kind = 1
			5, 6, 7:
				if m_low == 1 or m.s32(p + 4 * 0x14) == 0:
					fl = m.f32(p + 4 * 0x13)
				elif i == 7:
					var o4 := _slot(f, 4).origin
					fl = _floor(StageAnim.fpu_add(t.origin.x, o4.x) * 0.5, StageAnim.fpu_add(t.origin.z, o4.z) * 0.5) + add
				else:
					fl = _floor(t.origin.x, t.origin.z) + add
				kind = -1
			_:
				fl = _floor(t.origin.x, t.origin.z) + add
		m.wf(e, y)
		m.wf(e + 4, fl)
		m.w32(e + 12, kind)
		var touch := 0
		if m_low == 0:
			touch = int(y - 0.24999997 <= fl)
		else:
			touch = int(not (fl <= y - 0.19999997))
		m.w32(e + 8, touch)
		if i != 0:
			m.wf(e + 16, t.origin.y - base_y)
	var f1 := m.f32(p + 4 * 7)
	var f2 := m.f32(p + 4 * 0xd)
	if absf(f1 - f2) > REACH:
		if f1 - f2 > 0.0:
			if m.f32(p + 4) - f1 < REACH:
				m.wf(p + 4 * 0xd, f1)
		elif m.f32(p + 4) - f2 < REACH:
			m.wf(p + 4 * 7, f2)
	elif m.s32(p + 4 * 0x14) == 0 and m.f32(p + 4 * 0x13) - f1 > REACH:
		m.wf(p + 4 * 7, m.f32(p + 4 * 0x13))
		m.wf(p + 4 * 0xd, m.f32(p + 4 * 0x13))
	var lo := p
	var hi := p
	if mode & 4 == 0:
		if m_low == 1:
			var best := 0
			for i in range(1, 8):
				var e := p + 0x18 * i
				if m.f32(e) <= m.f32(p + 4 * 0x12):
					if best == 0 or m.f32(best) - m.f32(best + 4) > m.f32(e) - m.f32(e + 4):
						best = e
			lo = best if best != 0 else p
			hi = lo
		else:
			var e3 := p + 0x18 * 3
			lo = p + 0x18 * 2
			hi = p + 0x18
			if m.f32(hi) <= m.f32(lo):
				var t := lo
				lo = hi
				hi = t
			for i in range(3, 8):
				var e := p + 0x18 * i
				if m.s32(e + 8) == 0 or m.s32(e + 12) < 0:
					continue
				if m.s32(e + 12) == 0:
					if m.s32(lo + 12) > 0 or m.f32(e) < m.f32(lo):
						hi = lo
						lo = e
					elif m.s32(hi + 12) > 0 or m.f32(e) < m.f32(hi):
						hi = e
				elif m.f32(e) < m.f32(lo) and m.s32(lo + 12) > 0:
					hi = lo
					lo = e
				elif m.f32(e) < m.f32(hi) and m.s32(hi + 12) > 0:
					hi = e
			if hi == e3 or (lo != e3 and m.s32(p + 4 * 0x14) != 0):
				hi = lo
				lo = e3
	var corr := 0.0
	if m_low == 1 or mode & 4 != 0:
		corr = m.f32(lo + 4) - m.f32(lo)
	else:
		var u := int(m.s32(lo + 12) > 0) | (2 if m.s32(hi + 12) > 0 else 0)
		var y0 := m.f32(p)
		if u == 2:
			corr = m.f32(lo + 4) - y0
		elif u < 2:
			corr = m.f32(hi + 4) - y0
		else:
			corr = minf(m.f32(lo + 4) - y0, m.f32(hi + 4) - y0)
		corr *= 0.25
	m.wf(p + 4 * 0x31, corr)
	m.w32(p + 4 * 0x30, 1)
