class_name FaceCtl
extends RefCounted
## The face controller: a port of the fighter's expression object +0x4630 (A10 init FUN_001d3210, frame FUN_001d3338 in the
## 2ND task's tail, timers FUN_001d3c90 at its end, expression FUN_001d40b8 / FUN_001d3e60, eyelids FUN_001d3fc0, the state's
## expression FUN_001e4ca8 / FUN_001e4c90; docs/formats/animation.md 7, docs/formats/model.md 5.7; identical in B03).  It drives
## the five face layers fighter +0xef0 + 0x80 k (pose object context +0x2a0 of FUN_001cbb98: +4 the clip = selector byte
## (fighter +0x4304) & 0x7f, +8 time, +0x10 the 26-bit mask of face slots 62..87, +0x18 their weights) and the smoothing weights
## +0xe58 (0.7 a slot: the face eases 70 % toward last frame's pose, 0.5 in the DAT_00419d02 = 2 mode, 0 while inactive):
## layer 0 the expression (selector[DAT_00426ae8[id]], id from the fighter's state or command 1003), layer 1 selector[0] on the
## brows by the voice's mouth weight x 0.1, layer 2 the closed eyelids (selector[DAT_00426aa8[mode]]) by the blink value, never
## less than 1 - the eye openness +0x466c (command 64, FUN_001e5068), layer 3 the voice's mouth shape (selector[16 + 0x16]),
## layer 4 selector[+0x4660] by +0x4664 (command 1026, `overlay`).  The blink: a value climbing 0.2 a frame (mode 1; 0.1 for the one-shot modes 2 / 3) from a
## random wait -(8 .. 40) to 1.5 and back, once more below 0.2 when the double-blink bit is drawn (taus88, FUN_00154ad8 / 1551c0).
## The lip sync FUN_002844c8 reads the side's channel (LipSync, started by the voices).

const CTL := 0x4630                     # the object: [0] fighter, [1] expression, [2] blink mode, [3] blink value, [4] speed,
                                        # [5] double blinks, [6] wait, [7] inactive, [8] keep, [9] command expression,
                                        # [10] state expression, [11] brow factor, [12] layer 4 selector, [13] / [14] its weight
                                        # now / applied, [15] eye openness
const LAYERS := 0xef0
const LAYER := 0x80
const SLOTS := 26                       # face slots 62..87 = face bones 60..85
const SMOOTH := 0xe58
const PACK := 0x4300
const SELECTOR := 0x4304
const PREV_ARRAY := 0x1170
## DAT_00426aa8 / 0x426ac8: the eyelid pose's selector slot and the blink speed by mode; DAT_00426ae8: expression id -> selector.
const LID_POSE := [36, 11, 12, 13, 11, 12, 13, 0]
const BLINK_SPEED := [0.0, 0.19999999, 0.099999994, 0.099999994, 0.0, 0.0, 0.0, 0.0]
const EXPRESSION := [36, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61,
		62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83]
## The face slot groups (slot - 62) FUN_001d3338 weights.
const LIDS := [3, 4, 11, 12]                                   # mabuta_up / mabuta_un
const BROWS := [0, 1, 8, 9]                                    # miken / mayu
const MOUTH := [5, 6, 7, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25]   # hoho, bikon, chobo, the mouth, the tongue
const EPS := 1e-06

var vm: MotionVM
var m: EeMem
var selector := PackedByteArray()       # fighter +0x4304's 128 bytes (glb extras.sc3_face_poses.selector)
var lips: LipSync = null                # the side's lip-sync channel (the voices, viewer)
var lips_b: LipSync = null              # the second channel (0x465e90: the streamed lines)


func _init(machine: MotionVM, select: Array) -> void:
	vm = machine
	m = machine.m
	for b in select:
		selector.append(int(b))


func _i(f: int, k: int) -> int:
	return m.s32(f + CTL + 4 * k)


func _f(f: int, k: int) -> float:
	return m.f32(f + CTL + 4 * k)


func _wi(f: int, k: int, v: int) -> void:
	m.w32(f + CTL + 4 * k, v)


func _wf(f: int, k: int, v: float) -> void:
	m.wf(f + CTL + 4 * k, v)


## FUN_001d31d8: the clip of selector slot `k` (0 without a selector).
func pose(k: int) -> int:
	return selector[k] & 0x7f if k >= 0 and k < selector.size() else 0


## The layer's weight of face slot `s`: mask bit and weight (FUN_001d3338's loops: below 1e-6 the bit is cleared).
func _weight(f: int, layer: int, s: int, w: float) -> void:
	var a := f + LAYERS + LAYER * layer
	if w < EPS:
		m.w64(a + 0x10, m.u64(a + 0x10) & ~(1 << s))
	else:
		m.w64(a + 0x10, m.u64(a + 0x10) | (1 << s))
		m.wf(a + 0x18 + 4 * s, w)


## FUN_001d3210: the layers on the face pack (+0x4300), clip 0, no slots; no smoothing; the state's expression unless kept.
func setup(f: int) -> void:
	_wi(f, 0, f)
	for k in 5:
		var a := f + LAYERS + LAYER * k
		m.w32(a, m.u32(f + PACK))
		m.w32(a + 4, 0)
		m.wf(a + 8, 0.0)
		for s in SLOTS:
			_weight(f, k, s, 0.0)
	for s in SLOTS:
		m.wf(f + SMOOTH + 4 * s, 0.0)
	if _i(f, 8) == 0:
		expression(f, 0, true)
		_wi(f, 10, 0)
		blink_mode(f, 1)
	_wi(f, 7, -1)
	_wf(f, 15, 1.0)
	_wf(f, 14, 1.0)


## FUN_001d40b8: expression `id` (command 1003 with `by_command`: +0x4654 keeps it, 0 hands back to the state's); ids above
## 0x30 also set the eyelid mode id - 0x2f, and every id applies the table DAT_00426ae8[id] (49 entries; the three zero words
## after it give 0x31 .. 0x33 slot 0, from 0x34 on the game reads other data: not applied here).
const EXPRESSION_TAIL := 0x33            # DAT_00426ae8 + 4 x 0x31 .. 0x33: 0


func expression(f: int, id: int, by_command: bool) -> void:
	var set := true
	if by_command:
		if m.s32(f + 0x4654) != 0 and id == 0:
			m.w32(f + 0x4658, 0)
		m.w32(f + 0x4654, id)
		if id == 0:
			id = state_expression(f)
		else:
			set = false
	if set:
		m.w32(f + 0x4658, id)
	if id > 0x30:
		blink_mode(f, id - 0x2f)
	if id >= 0 and id < EXPRESSION.size():
		_expression(f, EXPRESSION[id])
	elif id >= EXPRESSION.size() and id <= EXPRESSION_TAIL:
		_expression(f, 0)


## FUN_001d4148 [B03 0x1d4120] (command 1026): layer 4 on expression `id`'s selector slot (DAT_00426ae8) by the weight `w`, on the
## brows and the mouth (`update`), until the next expression puts it back to 0 (`_expression`).
func overlay(f: int, id: int, w: float) -> void:
	_wf(f, 13, w)
	_wi(f, 12, EXPRESSION[id] if id >= 0 and id < EXPRESSION.size() else 0)


## FUN_001d3e60: layer 0 on selector slot `k`, the brow factor 0.1, layer 4 back to slot 0x24 at weight 0; the slots 0x28 /
## 0x2b close the eyes for good (mode 0), 0x35 / 0x37 with the fighter down after the round (+0x39b4, flag 0x13) mode 4, else
## the blink restarts unless it runs (modes 1..3).
func _expression(f: int, k: int) -> void:
	_wf(f, 11, 0.099999994)
	_wi(f, 12, 0x24)
	_wi(f, 1, k)
	_wf(f, 13, 0.0)
	m.w32(f + LAYERS + 4, pose(k))
	m.wf(f + LAYERS + 8, 0.0)
	if k == 0x28 or k == 0x2b:
		blink_mode(f, 0)
		return
	if (k == 0x35 or k == 0x37) and m.s32(f + 0x39b4) != 0 and m.u8(f + 0x2373) != 0:
		blink_mode(f, 4)
		return
	var mode := _i(f, 2)
	if mode == 0 or mode > 3:
		blink_mode(f, 1)


## FUN_001d3fc0: eyelid mode `mode` (0 shut, 1 blinking, 2 / 3 one blink, 4+ shut at 1.0): its speed, the double-blink bit, the
## wait -(8 .. 40) (the value starts there, at 0 for 2 / 3), layer 2 on the mode's lid pose.
func blink_mode(f: int, mode: int) -> void:
	_wi(f, 2, mode)
	_wf(f, 4, BLINK_SPEED[clampi(mode, 0, 7)])
	_wi(f, 5, vm.rng.taus_int() & 1)
	if mode < 4:
		var wait := -EeMem.f(vm.rng.taus_float() * 32.0 + 8.0)
		_wf(f, 3, 0.0 if mode == 2 or mode == 3 else wait)
		_wf(f, 6, wait)
	else:
		_wf(f, 6, 0.0)
		_wf(f, 3, 1.0)
	m.w32(f + LAYERS + LAYER * 2 + 4, pose(LID_POSE[clampi(mode, 0, 7)]))


## FUN_001e4ca8: the expression of the fighter's state (outside the battle scene 8: FUN_001e4c90, 6 for fighter id 3 else 1).
func state_expression(f: int) -> int:
	var dflt := 6 if m.s16(f + 0x2320) == 3 else 1
	if vm.gs32(0x41ad08) != 8:
		return dflt
	var who := f
	if vm.gs16(0x419d02) == 2:
		who = m.u32(f + MotionVM.F_OPP)
	else:
		if m.s32(f + 0x39b4) == 0 and (m.s32(f + 0x39d8) == 1 or m.s32(f + 0x39d8) == 3):
			return 5
		if BattleRules.any(vm):                         # FUN_001d50c8 / FUN_001d5080: the own side's Poison, Regeneration
			if vm.rule_on(f, BattleRules.POISON):
				return 3
			if vm.rule_on(f, BattleRules.REGEN):
				return 2
			if vm.rule_on(f, BattleRules.TIMED):
				return 4
		if m.u8(f + 0x2373) != 0:
			if m.s32(f + 0x39b4) != 0 or m.s32(f + 0x39d8) != 0:
				return 0x12 if m.s8(m.u32(f + 0x234c) + 6) == 1 else 0x14
			match m.s16(f + 0x2320):
				0xd, 0x16:
					return 3
				0xb:
					return 4
				0x17:
					return 0xe
		if vm.gs32(MotionVM.G_PHASE) == 9 and f == vm.gs32(MotionVM.G_HUMAN):
			return 5
		if m.u8(f + 0x238b) != 0:
			return 6
		if m.u8(f + 0x237f) != 0:
			return 3
		if m.u8(f + 0x237e) != 0:
			return 5
		who = m.u32(f + MotionVM.F_OPP)
	if who != 0 and m.s32(who + 0x39d8) != 0:
		match m.s16(f + 0x2320):
			3, 0xd, 0x17, 0x1a, 0x23:
				return 2
			6, 0x16:
				return 4
	if m.s16(f + 0x2320) == 0x23:
		match m.s16(f + 0x25b6):
			0:
				return 0x27
			1:
				return 0x26
	return dflt


## FUN_001d3338: one frame of the controller (the 2ND task's tail).
func update(f: int) -> void:
	if _i(f, 9) == 0:
		var id := state_expression(f)
		if id != _i(f, 10):
			expression(f, id, false)
			_wi(f, 10, id)
	var inactive := 1 if m.u32(f + 0x3d90) == 0 or (_i(f, 8) == 0 and m.s32(f + 0x4388) < 2) else 0
	if inactive != _i(f, 7):
		if inactive == 0:
			var w := 0.5 if vm.gs16(0x419d02) == 2 else 0.69999999
			for s in SLOTS:
				m.wf(f + SMOOTH + 4 * s, w)
		else:
			for k in 5:
				var a := f + LAYERS + LAYER * k
				m.w64(a + 0x10, m.u64(a + 0x10) & ~((1 << SLOTS) - 1))
			for s in SLOTS:
				m.wf(f + SMOOTH + 4 * s, 0.0)
	m.w32(f + PREV_ARRAY, m.u32(f + 0xb98))
	if inactive != 0:
		_wf(f, 3, 0.0)
		_wf(f, 14, 1.0)
		_wf(f, 13, 0.0)
	var lid := maxf(minf(maxf(_f(f, 3), 0.0), 1.0), 1.0 - _f(f, 15))
	for s in LIDS:
		_weight(f, 0, s, 1.0 - lid)
		_weight(f, 2, s, lid)
	var mouth := lip_sync(f)
	var brow := EeMem.f(mouth[1] * _f(f, 11))
	m.w32(f + LAYERS + LAYER + 4, pose(0))
	for s in BROWS:
		_weight(f, 0, s, 1.0 - brow)
		_weight(f, 1, s, brow)
	m.w32(f + LAYERS + LAYER * 3 + 4, pose(int(mouth[0]) + 0x16))
	for s in MOUTH:
		_weight(f, 0, s, 1.0 - mouth[1])
		_weight(f, 3, s, mouth[1])
	var w4 := _f(f, 13)
	if w4 != _f(f, 14):
		m.w32(f + LAYERS + LAYER * 4 + 4, pose(_i(f, 12)))
		m.wf(f + LAYERS + LAYER * 4 + 8, 0.0)
		for s in BROWS + MOUTH:
			_weight(f, 4, s, w4)
		_wf(f, 14, w4)
	_wi(f, 7, inactive)


## FUN_002844c8: the mouth shape and weight of the fighter's voice (its lip-sync channel, LipSync), [0, 0.0] when silent.
func lip_sync(_f_: int) -> Array:
	if lips and lips.state == 2:
		return lips.sample()
	if lips_b and lips_b.state == 2:
		return lips_b.sample()
	return [0, 0.0]


## Both of the side's lip-sync channels stopped (LipSync.stop: FUN_00283a18 [B03] from the fighter's reset FUN_00283ea0, FUN_00284458
## from the side's sound stop): the mouth closes.
func stop_lips() -> void:
	for ls in [lips, lips_b]:
		if ls:
			(ls as LipSync).stop()


## FUN_001d3c90: the layers' clocks (one-frame clips: back to 0 past frame 1) and the blink.
func timers(f: int) -> void:
	if _i(f, 7) != 0:
		return
	var dt := vm.m.f32(MotionVM.g(0x399570)) if vm.m.has(MotionVM.g(0x399570), 4) else 1.0
	for k in 5:
		var a := f + LAYERS + LAYER * k
		var t := EeMem.f(m.f32(a + 8) + dt)
		m.wf(a + 8, 0.0 if t > 1.0 else t)
	var mode := _i(f, 2)
	if mode == 0:
		return
	var step := EeMem.f(_f(f, 4) * dt)
	var v := EeMem.f(_f(f, 3) + step)
	if v > 1.5:
		_wf(f, 4, -_f(f, 4))
		v = EeMem.f(1.5 - (v - 1.5))
		_wf(f, 6, -EeMem.f(vm.rng.taus_float() * 32.0 + 8.0))
	var low := _f(f, 6)
	if mode == 1 and _i(f, 5) >= 1 and step < 0.0 and v < 0.19999999:
		v = EeMem.f(0.19999999 - v + 0.19999999)
		_wi(f, 5, _i(f, 5) - 1)
		_wf(f, 4, -_f(f, 4))
	if v < low:
		_wf(f, 4, -_f(f, 4))
		if mode == 2 or mode == 3:
			blink_mode(f, 1)
			return
		var double := vm.rng.taus_int() & 1
		_wf(f, 3, EeMem.f(low - (v - low)))
		_wi(f, 5, double)
	else:
		_wf(f, 3, v)


## The face layers for FacePose: [{pose (clip index), mask (26 bits), weights}] and the smoothing weight of every slot.
func layers(f: int) -> Array:
	var out := []
	for k in 5:
		var a := f + LAYERS + LAYER * k
		var w := m.f32s(a + 0x18, SLOTS)
		out.append({pose = m.s32(a + 4), mask = m.u64(a + 0x10) & ((1 << SLOTS) - 1), weights = w})
	return out


func smoothing(f: int) -> PackedFloat32Array:
	var w := PackedFloat32Array()
	for s in SLOTS:
		w.append(m.f32(f + SMOOTH + 4 * s))
	return w
