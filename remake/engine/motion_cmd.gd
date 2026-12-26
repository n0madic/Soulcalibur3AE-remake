class_name MotionCmd
extends RefCounted
## The motion scripts' command native (natives 2 / 3 and the scheduled events, `sc3_cmd_exec` A10 0x174e18,
## docs/formats/motion-commands.md section 3) ported from the B03 code as it is written for the commands that change the
## fighter's motion state: velocities and inertia, facing and tracking, the channels' and clip players' speed / weight ramps,
## sub clips, clip yaw, the attack class and the combat words the scripts read back, the input budget, the motion length.
## Effects, sounds, camera, HUD and the hit / damage / throw logic go to MotionVM.on_effect (fighter, id, args) unchanged;
## ids >= 1000 are skipped like the game does while the frame did not change (channel +0x1a, except 1019).

## Ids the port hands to on_effect: presentation (the effect families >= 1000, camera 15..17 / 44 / 47 / 49 / 53, voices 0 /
## 62 / 65 / 70) and hit logic (36..39 damage, life, hit boxes; 52 the start placement).  40 sets a hand shape
## (FUN_001e7e78, MotionVM.hands_of), 46 begins the stun (begin_stun), 1003 / 1026 drive the face (MotionVM.faces_of).
const HOOKED := [0, 15, 16, 17, 44, 47, 49, 52, 53, 62, 65, 70]
## The ids >= 1000 the port runs itself (the rest of them go to on_effect): the face's expression and its overlay, the motion
## length, the control lock, the bone parameter, 4022's value write, 4023's event word, 4050's weapon weight word and 5024's
## statistics bit.
const RUN_ABOVE_999 := [1003, 1026, 3000, 3001, 3002, 4022, 4023, 4050, 5024]
## Command 4023's words in the event block (MotionQuery.EVENT): one s16 per side at +0x28 + 2 x side.
const EVENT_WORDS := 0x28
## The model version (byte 0 x 1000 + byte 1, a u16) above which a model file has its table of weight words at +0x44.
const MODEL_WORDS_VERSION := 9004
const MODEL_TABLE := 0x44
## The constant matrix FUN_001e8498 multiplies in last (rows (0 0 1) (1 0 0) (0 1 0)): the axes turned x -> z -> y.
const ANCHOR_AXES := [0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0]


static func exec(vm: MotionVM, f: int, argc: int, a: PackedInt32Array) -> int:
	var m := vm.m
	var id := EeMem.s16v(a[0])
	var scene := f == 0                         # an event script run with fighter 0 (sc3_mscript_start(0, ...)): the event block's
	if scene:                                   # fighter (B03 0x174e18's entry, as the query's), the zero kept for the check below
		f = m.u32(MotionVM.g(MotionQuery.EVENT) + MotionQuery.EVENT_FIGHTER)
	m.w16(f + MotionVM.F_LAST_CALL, id)
	var cur := m.u32(f + MotionVM.F_CUR)
	if not scene and vm.gs16(MotionVM.G_REPLAY) != 3 and m.s16(cur + 0x1a) != 0 and id > 999 and id != 0x3fb:
		return 0
	if vm.gs16(MotionVM.G_REPLAY) == KoReplay.RECORDING and KoReplay.MIRRORED.has(id) and vm.on_mirror.is_valid():
		vm.on_mirror.call(f, a.slice(0, argc))      # the K.O. replay's stream (FUN_00218e30, B03 0x18d0e0)
	if id >= 1000 and id not in RUN_ABOVE_999:
		_hook(vm, 0 if scene else f, id, a, argc)  # fighter 0's: the scene's commands (Bout.on_event)
		return 0
	if id in HOOKED:
		_hook(vm, 0 if scene else f, id, a, argc)
		return 0
	var o := m.u32(f + MotionVM.F_OPP)
	var cix := m.s16(cur)
	match id:
		36, 37:                                     # APPLY_DAMAGE_SELF / _OPPONENT: sc3_apply_damage_pool (FUN_001e59c8)
			HitReact.new(vm).damage_pool(f if id == 36 else o, 100 if argc == 1 else _s(a, 1))
		46:                                         # BEGIN_STUN (FUN_001e8760)
			begin_stun(vm, f)
		38:                                         # HEAL_OR_DRAIN (FUN_001e5be0); in state 0x13 only 0
			if m.s16(f + 0x2320) != 0x13 or _s(a, 1) == 0:
				heal(vm, f, _s(a, 1))
		39:                                         # FUN_001e7c80: the body shapes of layer i off for bit i of the mask
			var mask := 0 if argc == 1 else a[1] & 0xffff
			for i in 16:
				vm.body_layer(f, i, (mask >> i) & 1 == 0)
		2:                                          # clip players' weight ramp: weight -> a1 over a2 frames
			var w := EeMem.f(EeMem.half(a[1]) / 100.0)
			var mask := 3 if argc == 3 else (a[3] if argc == 4 else 0)
			for k in 2:
				if (mask >> k) & 1:
					var p := m.u32(cur + 0x88 + 4 * k)
					if vm.channel_live(p):
						var n := vm.time_expr(f, cur, a[2])
						m.w16(p + 0x18, int(n))
						m.wf(p + 0x1c, EeMem.div(StageAnim.fpu_add(w, -m.f32(p + 0x10)), n))
		3:
			pass
		4:
			_polar(vm, f, EeMem.div(_s(a, 1), 360.0), EeMem.div(_s(a, 2), 1000.0), false)
		5:
			m.wf(f + 0x4484, float(_s(a, 1)) / 1000.0)
		6:
			for k in [0, 4, 8]:
				m.wf(f + MotionVM.F_VEL + k, 0.0)
		7:
			m.wf(f + 0x4480, 0.0)
			m.wf(f + 0x4488, 0.0)
		8:
			m.wf(f + 0x4484, 0.0)
		9:
			_polar(vm, f, EeMem.div(_s(a, 1), 360.0), EeMem.div(_s(a, 2), 1000.0), true)
		10:
			m.wf(f + 0x4484, StageAnim.fpu_add(m.f32(f + 0x4484), StageAnim.chop(EeMem.div(_s(a, 1), 1000.0) * vm.tick())))
		11, 60:
			if id == 60:
				m.w32(f + 0x4338, 1)
			if argc == 1:
				return 0
			tracking(vm, f, EeMem.f(EeMem.half(a[1]) / 100.0), 0 if argc == 2 else a[2], 1 if id == 60 else 0)
		12:
			sub_clip(vm, f, cur, argc, a)
		13:
			if vm.gs32(0x5239d8) != 0:
				return 0
			var t := m.f32(f + cix * 0x160 + 0x19dc) if _s(a, 1) == -1 else float(_s(a, 1)) / 360.0
			_face(vm, f, t)
		14:
			trail(vm, f, _s(a, 1))
		18:
			m.wf(f + 0x3a50, m.f32(f + 0x3a50) + (vm.tick() if argc == 1 else float(_s(a, 1)) * vm.tick()))
		19:
			if argc == 2:
				m.wf(f + 0x434c + 4 * cix, EeMem.f(EeMem.half(a[1]) / 100.0))
			elif argc == 3:
				if a[2] & 1:
					m.wf(f + 0x434c, EeMem.f(EeMem.half(a[1]) / 100.0))
				if a[2] & 2:
					m.wf(f + 0x4350, EeMem.f(EeMem.half(a[1]) / 100.0))
		20:
			m.w32(f + 0x3b68, clampi(_s(a, 1), 0, 3))
		21:                                         # clip players' speed ramp
			var mask := a[3] if argc == 4 else (3 if argc == 3 or argc == 2 else 0)
			var tv := 0 if argc == 2 else a[2]
			for k in 2:
				if (mask >> k) & 1:
					var p := m.u32(cur + 0x88 + 4 * k)
					if vm.channel_live(p):
						vm.player_speed(f, m.s16(p), EeMem.f(EeMem.half(a[1]) / 100.0), int(vm.time_expr(f, cur, tv)))
		22:                                         # clip players' speed approach
			var factor := 0.25 if argc == 2 else EeMem.f(EeMem.half(a[2]) / 100.0)
			var mask := a[3] if argc == 4 else (3 if argc == 3 or argc == 2 else 0)
			for k in 2:
				if (mask >> k) & 1:
					var p := m.u32(cur + 0x88 + 4 * k)
					if vm.channel_live(p):
						vm.player_ease(f, m.s16(p), EeMem.f(EeMem.half(a[1]) / 100.0), factor)
		23:
			m.wf(f + 0x4470, StageAnim.chop(m.f32(f + 0x4470) * EeMem.f(0.7)))
			m.wf(f + 0x4478, StageAnim.chop(m.f32(f + 0x4478) * EeMem.f(0.7)))
			m.wf(f + 0x4474, StageAnim.chop(absf(m.f32(f + 0x4474)) * EeMem.f(0.29999998)))
		24:                                         # channels' speed ramp
			var tv := 0 if argc == 2 else a[2]
			var mask := (1 << (cix & 31)) if argc == 2 or argc == 3 else a[3]
			for k in 2:
				var c := MotionVM.ch(f, k)
				if (mask >> k) & 1 and vm.channel_live(c):
					vm.channel_speed(f, k, EeMem.f(EeMem.half(a[1]) / 100.0), int(vm.time_expr(f, c, tv)))
		25:                                         # channels' speed approach
			var factor := 0.25 if argc == 2 else EeMem.f(EeMem.half(a[2]) / 100.0)
			var mask := (1 << (cix & 31)) if argc == 2 or argc == 3 else a[3]
			for k in 2:
				var c := MotionVM.ch(f, k)
				if (mask >> k) & 1 and vm.channel_live(c):
					vm.channel_ease(f, k, EeMem.f(EeMem.half(a[1]) / 100.0), factor)
		26:                                         # THROW_HOLD (FUN_001b51c0)
			throw_hold(vm, f, a[1] if argc > 1 else 0, a[2] if argc > 2 else 0)
		27:
			consume(vm, f, argc, a)
		28:
			if vm.gs32(0x5239d8) != 0:
				return 0
			var mode := 4 if argc == 1 else _s(a, 1)
			if mode != 4:
				vm.turn(f, StageAnim.fpu_add(bearing(vm, f, mode), -m.f32(f + MotionVM.F_FACING)))
		29:
			var mask := a[3] if argc == 4 else 3
			var t := m.f32(f + cix * 0x160 + 0x19dc) if _s(a, 1) == -1 else float(_s(a, 1)) / 360.0
			for k in 2:
				if a[2] & (1 << k):
					for q in 2:
						if (mask >> q) & 1:
							m.wf(f + MotionVM.F_LAYERS + k * 0x160 + MotionVM.PL_SIZE * q + 0x94, t)
		30:
			m.w16(f + 0x3a54, a[1] | 0x10)
		31:
			for k in [0, 4, 8]:
				m.wf(f + MotionVM.F_INERTIA + k, 0.0)
		32:
			m.wf(f + 0x4470, 0.0)
			m.wf(f + 0x4478, 0.0)
		33:
			m.wf(f + 0x4474, 0.0)
		34:
			m.wf(f + 0x4474, float(_s(a, 1)) / 1000.0)
		35:
			m.wf(f + 0x4474, m.f32(f + 0x4474) + float(_s(a, 1)) / 1000.0 * vm.tick())
		41:
			turn_by(vm, f, cix, argc, a)
		42:
			m.wf(f + 0x437c, float(_s(a, 1)))
		43:                                         # THROW_HIT: the opponent's scripted reaction motion
			if m.u8(o + 0x238c) != 0:
				BattleStats.throw_escape(vm, f)
			m.w16(o + 0x494, a[1])
			m.w16(o + 0x8c, 0)
		45:
			m.w16(f + 0x3b80, a[1])
		48:
			var lim := 1.0
			if argc == 2:
				m.wf(f + 0x400c, float(_s(a, 1)) / 1000.0)
			elif argc == 3:
				lim = EeMem.f(EeMem.half(a[2]) / 100.0)
				m.wf(f + 0x400c, float(_s(a, 1)) / 1000.0)
			else:
				m.wf(f + 0x400c, 0.29999998)
			m.wf(f + 0x4010, lim)
		50:
			m.w32(f + 0x3b74, _s(a, 1))
		51:
			var mask := (1 << (cix & 31)) if argc == 1 else _s(a, 1)
			for k in 2:
				var c := MotionVM.ch(f, k)
				if (mask >> k) & 1 and vm.channel_live(c):
					vm.clear_next(c)
		54:
			ground_bounce(vm, f)
		55:                                         # GROUND_OFFSET: down by the root slot's height
			var p := m.u32(cur + 0x88)
			var r := vm.layer_root(f, m.s16(p)) if p != 0 else Vector3.ZERO
			m.wf(f + 0x4424, StageAnim.fpu_add(m.f32(f + 0x4424), -r.y))
		56:
			anchor(vm, f)
		57:                                         # INERTIA_FROM_DISPLACEMENT: 2 cm a frame x scale along the move over the
			var sc := 1.0 if argc == 1 else EeMem.div(EeMem.half(a[1]), 100.0)     # floor, whose length FUN_001030f8
			var x := m.f32(f + 0x44a0)                                                   # takes on x and z alone
			var z := m.f32(f + 0x44a8)
			var l := WorldStep.flat(x, z)
			var k := 0.0 if l == 0.0 else EeMem.div(EeMem.f(0.02), l)
			m.wf(f + 0x4470, StageAnim.chop(StageAnim.chop(x * sc) * k))
			m.wf(f + 0x4478, StageAnim.chop(StageAnim.chop(z * sc) * k))
		58:
			pass
		59:
			if a[1] & 0xffff == m.u16(f + 0x25a8):
				return 0
			var v := 1.0 if argc == 2 else EeMem.half(a[2])
			vm.set_value(f, 0x1a, a[1], 3)
			vm.set_value(f, 0x1c, 1, 3)
			vm.set_blend_channel(f, v, -1.0, 0xc)
			_hook(vm, f, id, a, argc)
		61:
			m.w32(f + 0x3dbc, _s(a, 1))
			for at in [0xec0, 0xec4]:
				var obj := m.u32(f + at)
				if obj != 0 and m.has(obj + 6, 2):
					m.w16(obj + 6, a[1])
		63:
			if m.s32(f + 0x39d8) == 0:
				m.w32(f + 0x39d8, 1 if argc - 1 < 2 and argc - 1 >= 0 else _s(a, 1))
		40:                                         # FUN_001e7e78: hand, entry, shape, [weight half / 100]
			if vm.hands_of.has(f):
				vm.hands_of[f].set_shape(f, _s(a, 1), _s(a, 2), _s(a, 3), EeMem.f(EeMem.half(a[4]) / 100.0) if argc == 5 else 1.0)
		64:
			m.wf(f + 0x466c, EeMem.f(EeMem.half(a[1]) / 100.0))
		66, 67:                                     # SET_POSITION_MODE: value 7 (self / opponent) and the point
			var who := f if id == 66 else o
			var n := 1
			var mode := _s(a, 1)
			if argc == 3:
				n = _s(a, 2)
			elif argc == 5:
				m.wf(who + 0x4500, float(_s(a, 2)) / 1000.0)
				m.wf(who + 0x4504, float(_s(a, 3)) / 1000.0)
				m.wf(who + 0x4508, float(_s(a, 4)) / 1000.0)
				mode = 4
			vm.set_value(who, 7, mode, 1)
			m.w32(f + 0x4510, n)
		68, 69:                                     # SET_MOVE_MODE: value 8 (self / opponent) and the point
			var who := f if id == 68 else o
			var n := 1
			var mode := _s(a, 1)
			if argc == 3:
				n = _s(a, 2)
			elif argc == 5:
				m.wf(who + 0x44d0, float(_s(a, 2)) / 1000.0)
				m.wf(who + 0x44d4, float(_s(a, 3)) / 1000.0)
				m.wf(who + 0x44d8, float(_s(a, 4)) / 1000.0)
				mode = 4
			vm.set_value(who, 8, mode, 1)
			m.w32(f + 0x44e0, n)
		71:
			if vm.gs32(0x5239d8) != 0:
				return 0
			_face(vm, f, StageAnim.fpu_add(m.f32(f + 0x3b38), m.f32(f + 0x43a0)))
		1003:                                       # FUN_001d40b8 by command, of a ready fighter (sc3_fighter_ready(f, 1))
			if vm.faces_of.has(f) and (not vm.ready.is_valid() or vm.ready.call(f)):
				vm.faces_of[f].expression(f, _s(a, 1), true)
		1026:                                       # FUN_001d4148: expression a1 over the face's, by a2 (half)
			if vm.faces_of.has(f):
				vm.faces_of[f].overlay(f, _s(a, 1), EeMem.half(_s(a, 2)))
		3000:
			motion_length(vm, f, a)
		3001:
			m.w32(f + 0x2338, int(_s(a, 1) != 0))
		3002:
			bone_param(vm, f, a)
		4022:
			if argc == 3:
				vm.set_value(f, a[1], a[2], 0xf)
		4023:                                       # SET_EVENT_WORD (B03 case 0xfb7, two arguments only)
			if argc == 2:
				event_word(vm, f, a[1])
		4050:
			if argc == 3:
				weapon_weight(vm, f, _s(a, 1), _s(a, 2))
		5024:                                       # FUN_002e5a68: the statistics' move bit of this frame
			BattleStats.stun_recovery(m, f)
		_:
			vm.log_unknown("command %d" % id)
	return 0


static func _s(a: PackedInt32Array, i: int) -> int:
	return EeMem.s16v(a[i]) if i < a.size() else 0


## Command 4023 (SET_EVENT_WORD, B03 sc3_cmd_exec case 0xfb7): the event block's word +0x28 + 2 x the fighter's side (+0x22c0)
## := v.  Its reader, the pose step (A10 FUN_001df448, FighterMotion.eval_flags), takes it only in the battle phases 0x16 / 0x17,
## which the arcade never enters (the console's scenes 0xa0 / 0xa1 run there), so nothing in a bout reads the word; all 27 KH11
## packs call it.
static func event_word(vm: MotionVM, f: int, v: int) -> void:
	vm.m.w16(MotionVM.g(MotionQuery.EVENT + EVENT_WORDS) + 2 * vm.m.s8(f + MotionVM.F_SLOT), v)


## Command 4050 (SET_WEAPON_WEIGHT, B03 sc3_cmd_exec case 0xfd2): in the model file of the fighter's weapon object (+0x22d4, the
## file at +0x50) of a version above 9004, the word that entry `index` of the table +0x44 {count, word pointers} points at :=
## 1.0 for flag 1, else 0.  The bound is index <= count with no lower one, so index = count takes the word after the list; a null
## entry is skipped.  The weapon files the roster wears have empty tables (FighterMotion.WEAPON_FILE_AT), so Lizardman's calls
## (his demonstration's script, pack 0632) write nothing, as in the game; on the console's weapon with the severed tails
## (extras.sc3_weapon.weights) they leave the costume's on.
static func weapon_weight(vm: MotionVM, f: int, index: int, flag: int) -> void:
	var m := vm.m
	var file := m.u32(m.u32(f + 0x22d4) + 0x50)
	if (m.u8(file) * 1000 + m.u8(file + 1)) & 0xffff <= MODEL_WORDS_VERSION:
		return
	var table := m.u32(file + MODEL_TABLE)
	if index > m.s32(table):
		return
	var word := m.u32(table + 4 * index + 4)
	if word != 0:
		m.w32(word, 0x3f800000 if flag == 1 else 0)


static func _hook(vm: MotionVM, f: int, id: int, a: PackedInt32Array, argc: int) -> void:
	if vm.on_effect.is_valid():
		vm.on_effect.call(f, id, a.slice(0, argc))


## FUN_001e5be0: life += n x the life scale +0x3a04, at most 240; the bit of the life display +0x3a1c (6 heal, 1 / 2 / 3 drain by
## the attack window and +0x3b68).  A drain also calls FUN_001e93d8 (the damage number), which is empty in A10 and B03 (8 bytes:
## jr ra), so nothing is drawn.
static func heal(vm: MotionVM, f: int, n: int) -> void:
	var m := vm.m
	var bit := 6
	if n < 0:
		bit = 2
		if m.u8(f + 0x238b) == 0:
			bit = 3
		elif m.s32(f + 0x3b68) != 3:
			bit = 3 if m.s32(f + 0x3b68) == 0 else 1
	var d := EeMem.f(float(n) * m.f32(f + 0x3a04))
	m.wf(f + 0x3a0c, minf(EeMem.f(m.f32(f + 0x3a0c) + d), 240.0))
	if d != 0.0:
		m.w32(f + 0x3a1c, m.u32(f + 0x3a1c) | 1 << bit)


## FUN_001e4720 / FUN_001e4780: script velocity x z = speed (sin, cos) of (angle + facing) (set or add).
static func _polar(vm: MotionVM, f: int, turns: float, speed: float, add: bool) -> void:
	var m := vm.m
	var sc := VuTrig.sincos(StageAnim.fpu_add(turns, m.f32(f + MotionVM.F_FACING)))
	for k in 2:
		var v := StageAnim.chop(speed * sc[k])
		m.wf(f + 0x4480 + 8 * k, StageAnim.fpu_add(m.f32(f + 0x4480 + 8 * k), v) if add else v)


## LAB_0018c5a0: turn by `t` turns (FUN_001e37a0), the yaw word (FUN_001e3778), the layers' yaw offsets cleared (FUN_001b6988).
static func _face(vm: MotionVM, f: int, t: float) -> void:
	vm.turn(f, t)
	vm.yaw_word(f)
	for l in 4:
		vm.m.wf(f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * l + 0x94, 0.0)


## FUN_001e3ab8: tracking strength +0x432c toward `s` over the time expression `t` (+0x4330 target, +0x4334 step,
## +0x4328 frames), mode +0x4338.
static func tracking(vm: MotionVM, f: int, s: float, t: int, mode: int) -> void:
	var m := vm.m
	m.w32(f + 0x4338, mode)
	if t == 0:
		m.wf(f + 0x432c, s)
		m.wf(f + 0x4334, 0.0)
		m.w32(f + 0x4328, 0)
		m.wf(f + 0x4330, s)
	else:
		var n := int(vm.time_expr(f, m.u32(f + MotionVM.F_CUR), t))
		m.wf(f + 0x4330, s)
		m.w32(f + 0x4328, n)
		m.wf(f + 0x4334, EeMem.div(StageAnim.fpu_add(s, -m.f32(f + 0x432c)), float(n)))


## START_SUB_CLIP (12): a clip on player a1 (1 = A, 2 = B) of the running channel (FUN_001b5908 from time 0): clip a2,
## [profile a3, weight a4 (half / 100), speed a5 (half / 100), first a6, last a7]; the defaults weight 1, speed 1, window -2.
static func sub_clip(vm: MotionVM, f: int, cur: int, argc: int, a: PackedInt32Array) -> void:
	var m := vm.m
	var weight := 1.0
	var speed := 1.0
	var first := -2.0
	var last := -2.0
	var profile := 0
	if argc >= 4:
		profile = _s(a, 3)
		if argc >= 5:
			weight = EeMem.f(EeMem.half(a[4]) / 100.0)
		if argc >= 6:
			speed = EeMem.f(EeMem.half(a[5]) / 100.0)
		if argc >= 7:
			first = float(_s(a, 6))
		if argc >= 8:
			last = float(_s(a, 7))
	var p := m.u32(cur + 0x84 + 4 * _s(a, 1))
	vm.player_clip(weight, speed, first, last, 0.0, f, p, _s(a, 2), profile, 0)


## THROW_HOLD (26, FUN_001b51c0): when the opponent is caught (+0x5360 = 5, +0x25b8 = 0, not in phase 10) the throw holds:
## the thrower (DAT_00419e04, also DAT_005239d8 with the victim's motion and clip for FUN_001b5378, WorldStep.throw_start) and
## a fresh step counter DAT_00419e0c; the thrower stands at the victim's point, the victim at the thrower's height (an airborne
## victim lands: flags 0x15 / 0x12 cleared, its anchor dropped); on the victim's first hold (+0x3a60) both turn to face each
## other by the throw clip's base turn (layer 2's clip, kept in +0x43a0); the thrower's flag 0x1c rises with the motion.
static func throw_hold(vm: MotionVM, f: int, motion: int, clip: int) -> void:
	var m := vm.m
	var o := m.u32(f + MotionVM.F_OPP)
	if vm.gs32(MotionVM.G_PHASE) == 10 or m.s32(o + 0x5360) != 5 or m.s16(o + 0x25b8) != 0:
		return
	m.w16(MotionVM.g(0x419e08), m.u16(f + 0x412))
	m.w32(MotionVM.g(0x419e0c), 0)
	m.w32(MotionVM.g(0x419e04), f)
	m.w32(MotionVM.g(0x5239d8), f)
	m.w32(MotionVM.g(0x5239dc), motion)
	m.w32(MotionVM.g(0x5239e0), clip)
	if m.u8(o + 0x2385) != 0:
		vm.set_opp_flag(f, 0x15, 0)
		vm.set_opp_flag(f, 0x12, 0)
		m.w32(o + 0x20a4, 0)
		m.wf(o + MotionVM.F_POS + 4, m.f32(o + 0x4374))
	m.wf(f + MotionVM.F_POS, m.f32(o + MotionVM.F_POS))
	m.wf(f + MotionVM.F_POS + 8, m.f32(o + MotionVM.F_POS + 8))
	m.wf(o + MotionVM.F_POS + 4, m.f32(f + MotionVM.F_POS + 4))
	vm.set_flag(f, 0x15, 0, 4)
	var n := m.s32(o + 0x3a60) + 1
	m.w32(o + 0x3a60, n)
	if n < 2:
		var lb := f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * 2
		var base: float = vm.root_base.call(m.u32(lb), m.s32(lb + 4)) if vm.root_base.is_valid() else 0.0
		m.wf(f + 0x43a0, base)
		vm.turn(o, MotionVM.wrap_turn(StageAnim.fpu_add(StageAnim.fpu_add(m.f32(o + 0x3b34), -base), -0.5)))
		var t := MotionVM.wrap_turn(StageAnim.fpu_add(m.f32(o + 0x43d4), -m.f32(f + 0x43a0)))
		vm.turn(f, StageAnim.fpu_add(t, -m.f32(f + 0x43d4)))
	if n >= 2 or m.u8(o + 0x2374) != 0 or m.u8(o + 0x2390) != 0:
		vm.root_restart(o)
	# FUN_001b3aa0: the bit goes to fighter + 0x408 c + 0x3f0, the current channel's +0x3e8 (channels at fighter + 8): the
	# restore mask of FUN_001b3c50, whose snapshot +0x3e0 never holds the flag (MotionVM.apply_record_flags), so the flag is taken
	# off when the thrower's motion ends (motion_pads1.json set 6: frames 359 / 893) [C code + capture].
	if vm.set_flag(f, 0x1c, 1, 4) != 0:
		var c := MotionVM.ch(f, m.s16(m.u32(f + MotionVM.F_CUR)))
		m.w64(c + MotionVM.CH_RESTORE, m.u64(c + MotionVM.CH_RESTORE) | 1 << 0x1c)


## FUN_001e3dc8 (WEAPON_TRAIL): the trail's per-slot weights +0x2018 to 1 and its fade step 1 / length (+0x433c), when the
## fighter has run a frame (+0x4384) and has a trail model (+0x3d90); +0x20a0 = the previous matrices (+0xb98).
static func trail(vm: MotionVM, f: int, length: int) -> void:
	var m := vm.m
	if m.s32(f + 0x4384) == 0 or length == 0 or m.u32(f + 0x3d90) == 0:
		m.w64(f + 0x2098, 0)
	else:
		for k in 0x20:
			m.wf(f + 0x2018 + 4 * k, 1.0)
		m.w64(f + 0x2098, 0xffffffff)
		m.wf(f + 0x433c, 1.0 / float(length))
	m.w32(f + 0x20a0, m.u32(f + 0xb98))


## CONSUME_COMMAND (27): no argument clears the input history (FUN_001d8490), one the budget of a command, two a range.
static func consume(vm: MotionVM, f: int, argc: int, a: PackedInt32Array) -> void:
	var m := vm.m
	var n := m.s32(f + 0x3994)
	if argc == 2:
		if _s(a, 1) >= 0 and _s(a, 1) < n:
			m.w16(f + 0x299c + 2 * _s(a, 1), 0)
	elif argc == 1:
		MotionVM.clear_history(m, f)
	elif argc == 3:
		var lo := mini(_s(a, 1), _s(a, 2))
		var hi := maxi(_s(a, 1), _s(a, 2))
		for k in range(lo, hi + 1):
			if k >= 0 and k < n:
				m.w16(f + 0x299c + 2 * k, 0)


## FUN_001e8608 (TURN_TO_TARGET): the facing of reference `mode` from the hips' matrix (slot 2) of the current array:
## 0 = atan2 of its x axis - 0.5, 1 = of its x axis, 2 = of its y axis, 3 = 0.5 - of its y axis (turns).
static func bearing(vm: MotionVM, f: int, mode: int) -> float:
	var m := vm.m
	var b := f + m.s32(f + 0xb90) * 0x4000 + 0x54d0 + 2 * 0x40
	var row := b + (0x10 if mode == 2 or mode == 3 else 0)
	var t := VuTrig.atan_t(m.f32(row), m.f32(row + 8))
	match mode:
		1, 2: return t
		3: return StageAnim.fpu_add(0.5, -t)
	return StageAnim.fpu_add(t, -0.5)


## FUN_001b6a10 (TURN_BY, 41): a yaw change of a1 degrees on the players of the channel in the mask (modes +0x92: 0 none,
## 1 at once, 2 over a3 frames, 3 approach with rate a3), the frames from the time expression (0 = the rest of the motion).
static func turn_by(vm: MotionVM, f: int, cix: int, argc: int, a: PackedInt32Array) -> void:
	var m := vm.m
	var t := float(_s(a, 1)) / 360.0
	var mode := 1
	var frames := 0
	var rate := 0.0
	var mask := 1 << (cix & 0xff & 31)
	if argc == 3:
		mode = _s(a, 2)
	elif argc == 4 or argc == 5:
		if argc == 5:
			mask = _s(a, 4)
		mode = _s(a, 2)
		if mode == 2:
			frames = _s(a, 3)
		elif mode == 3:
			rate = EeMem.f(EeMem.half(a[3]) / 100.0)
	for k in 2:
		if mask & (1 << k):
			_turn_players(vm, f, k, t, rate, mode, frames)


static func _turn_players(vm: MotionVM, f: int, k: int, t: float, rate: float, mode: int, frames: int) -> void:
	var m := vm.m
	var c := MotionVM.ch(f, k)
	var n := int(vm.time_expr(f, c, frames))
	if n == 0:
		n = maxi(1, int(m.f32(c + 0x10) - m.f32(c + 8)))
	for q in 2:
		var p := f + MotionVM.F_PLAYERS + k * 0x160 + MotionVM.PL_SIZE * q
		m.w16(p + 0x92, mode)
		m.wf(p + 0xa4, t)
		m.w32(p + 0x98, n)
		m.wf(p + 0xa8, m.f32(c + 8))
		match mode:
			0: m.wf(p + 0x94, 0.0)
			1: m.wf(p + 0x94, t)
			2: m.wf(p + 0x9c, EeMem.div(t, float(n)))
			3: m.wf(p + 0xa0, rate)


## GROUND_BOUNCE (54): snap up by the deepest ground contact among shapes 5, 1, 21, 17 (list 0x3dd4a0) that is positive,
## inertia y x -0.3.
const BOUNCE_SHAPES := [5, 1, 21, 17]


static func ground_bounce(vm: MotionVM, f: int) -> void:
	var m := vm.m
	var best := 0.0
	var found := false
	for s in BOUNCE_SHAPES:
		var d := MotionQuery.contact_depth(m, f, s) - _contact_top(m, f, s)
		if d > 0.0 and d > best:
			best = d
			found = true
	if found:
		m.w32(f + 0x4380, 0)
		m.wf(f + 0x4424, StageAnim.fpu_add(m.f32(f + 0x4424), best))
		m.wf(f + 0x4474, StageAnim.chop(m.f32(f + 0x4474) * EeMem.f(-0.29999998)))


## FUN_001c9868: contact depth = word +0x1c - word +0x18 of the shape's entry (the second value of FUN_001c9800's pair).
static func _contact_top(m: EeMem, f: int, s: int) -> float:
	return m.f32(f + 0x1f30 + MotionQuery.CONTACT[s] - 8) if MotionQuery.CONTACT.has(s) else 0.0


## FUN_001e8760 (B03 FUN_001e8278), BEGIN_STUN (46): the stun level +0x259a (1 .. 3, set by the charge motions' scripts)
## becomes the stunned state
## 4 .. 6 in value 0x13 and starts the gauge: levels 1 / 2 take 25 .. 119 frames by how far the running motion has played
## (share = (frame - 25) / 55; level 1 is clamped at frame 80, level 2 is not), level 3 24 frames; the blend channel 8 follows the
## share and the stun factor +0x3a84 starts at 1.  Any
## other level ends the stun: ability reset, hit level, factor 0, gauge -1 (idle; the next gauge step, MotionVM.stun_gauge,
## turns the -1 / -1 into the factor 1.0, B03 FUN_001e8428).  +0x26c8 keeps the gauge's start.
## The aura FUN_00210a50, keyed by the stun level, is FighterFx.aura_step.
static func begin_stun(vm: MotionVM, f: int) -> void:
	var m := vm.m
	var level := m.u16(f + 0x259a)
	var state := 0
	var share := 0.0
	var frames := -1
	m.wf(f + 0x3a84, 1.0)
	if level == 1 or level == 2:
		share = EeMem.f(EeMem.f(m.f32(m.u32(f + MotionVM.F_CUR) + 8) - 25.0) / 55.0)
		if level == 1:
			share = minf(share, 1.0)
		frames = int(EeMem.f(EeMem.f(share * EeMem.f(94.99999)) + EeMem.f(24.999998)))
		state = 3 + level
	elif level == 3:
		share = 1.0
		state = 6
		frames = 0x18
	else:
		vm.ability_reset(f, false)
		vm.hit_level(f)
		m.wf(f + 0x3a84, 0.0)
	vm.set_value(f, 0x13, state, 3)
	vm.set_blend_channel(f, share, -1.0, 8)
	for a in [0x26cc, 0x26c8, 0x26bc]:
		m.wf(f + a, float(frames))


## FUN_00100fa8: the upper 3 x 3 of the 4 x 4 matrix (16 floats, rows) transposed; the w column and row 3 stay.
static func mat_transpose(a: Array) -> Array:
	var o := a.duplicate()
	for i in 3:
		for j in 3:
			o[4 * i + j] = a[4 * j + i]
	return o


## FUN_00101110 (vmulax / vmadday / vmaddaz / vmadd on VU0, every product and sum rounded toward zero): row i of the result
## = (b[i][0] a0 + b[i][1] a1) + b[i][2] a2 on x y z (then a_i x y z times vf0's zeros), its w = a_i.w; row 3 is a's.
static func mat_mul3(a: Array, b: Array) -> Array:
	var o := a.duplicate()
	for i in 3:
		for c in 3:
			var acc := StageAnim.chop(a[c] * b[4 * i])
			acc = StageAnim.chop_add(acc, StageAnim.chop(a[4 + c] * b[4 * i + 1]))
			acc = StageAnim.chop_add(acc, StageAnim.chop(a[8 + c] * b[4 * i + 2]))
			o[4 * i + c] = StageAnim.chop_add(acc, a[4 * i + c] * 0.0)
		o[4 * i + 3] = StageAnim.chop_add(0.0, a[4 * i + 3])
	return o


static func _read_mat(m: EeMem, a: int) -> Array:
	var o := []
	for k in 16:
		o.append(m.f32(a + 4 * k))
	return o


## FUN_001e8498 (ANCHOR_POSE, 56): the position from the root slot's matrix (slot 1 of the current array) and the anchor
## matrix +0x43e0 (+0x20a4 points at it): slot 2's rotation times the transposed slot 0's, then the axes turned
## (ANCHOR_AXES), flag 0x15.
static func anchor(vm: MotionVM, f: int) -> void:
	var m := vm.m
	m.wf(f + 0x3afc, 0.0)
	var mats := f + m.s32(f + 0xb90) * 0x4000 + 0x54d0
	if m.s16(f + 0x2586) == 0x11:
		for k in 3:
			m.wf(f + MotionVM.F_POS + 4 * k, m.f32(mats + 0x70 + 4 * k))
		m.copy(f + 0x43e0, f + 0x4210, 0x40)
		m.w32(f + 0x20a4, f + 0x43e0)
	elif m.u8(f + 0x23b7) == 0:
		if m.u32(f + 0x20a4) == 0:
			for k in 3:
				m.wf(f + MotionVM.F_POS + 4 * k, m.f32(mats + 0x70 + 4 * k))
			var rot := mat_mul3(mat_mul3(mat_transpose(_read_mat(m, mats)), _read_mat(m, mats + 0x80)), ANCHOR_AXES)
			for k in 16:
				m.wf(f + 0x43e0 + 4 * k, rot[k])
			m.w32(f + 0x20a4, f + 0x43e0)
	else:
		m.w32(f + 0x20a4, 0)
	vm.set_flag(f, 0x15, 1, 4)


## SET_MOTION_LENGTH (3000): channel a1 (1 / 2) length = a2 frames, or its player A (-1) / B (-2) span over speed, or the
## longer of both (-3).
static func motion_length(vm: MotionVM, f: int, a: PackedInt32Array) -> void:
	var m := vm.m
	var c := MotionVM.ch(f, _s(a, 1) - 1)
	var v := _s(a, 2)
	if v == -2 or v == -1:
		var p := m.u32(c + (0x8c if v == -2 else 0x88))
		if p != 0:
			m.wf(c + 0x10, m.f32(p + 0x30) / maxf(m.f32(p + 0x40), 0.0001))
	elif v == -3:
		var la := -1.0
		var lb := -1.0
		if m.u32(c + 0x88) != 0:
			var p := m.u32(c + 0x88)
			la = m.f32(p + 0x30) / maxf(m.f32(p + 0x40), 0.0001)
		if m.u32(c + 0x8c) != 0:
			var p := m.u32(c + 0x8c)
			lb = m.f32(p + 0x30) / maxf(m.f32(p + 0x40), 0.0001)
		var mx := maxf(la, lb)
		if mx >= 0.0:
			m.wf(c + 0x10, mx)
	else:
		m.wf(c + 0x10, float(v))


## RAMP_WEAPON_SCALE (3002): the scale vector of weapon slot a1 (1 / 2 = buki_1 / buki_2; fighter +0x52f0 + 0x10 (a1 - 1)), component
## a2 (1 y, 2 z, else x), toward a3 (a half float) over a4 frames: the target +0x40, the step +0x20 = (target - value) / a4, or
## at once (value = target, step 0) when a4 < 1; FUN_001e9258 eases it (HitReact.weapon_scales).
static func bone_param(vm: MotionVM, f: int, a: PackedInt32Array) -> void:
	var m := vm.m
	var kind := _s(a, 2)
	var base := f + (_s(a, 1) - 1) * 0x10 + 0x52f0 + 4 * (kind if kind == 1 or kind == 2 else 0)
	var target := EeMem.half(a[3])
	var n := _s(a, 4)
	m.wf(base + 0x40, target)
	if n < 1:
		m.wf(base, target)
		m.wf(base + 0x20, 0.0)
	else:
		m.wf(base + 0x20, EeMem.div(StageAnim.fpu_add(target, -m.f32(base)), float(n)))
