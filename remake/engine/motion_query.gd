class_name MotionQuery
extends RefCounted
## The motion scripts' query native (natives 0 / 1 / 37, `sc3_mscript_query` A10 0x18d130, docs/formats/motion-commands.md
## section 4) ported from the B03 code as it is written: args[0] = query id, the result is the value the script pushes.
## Fighter fields are read from the MotionVM's EeMem at the engine's offsets (fighter `f`, its opponent at +0x22cc); what
## lives outside the fighters (AI brain, event scenes, effect slots, sounds) reads the globals the memory model holds or
## answers 0 and is logged once (MotionVM.unknown).  `a` holds the arguments after the call's own (the global argument buffer
## 0x424a58, or an event slot): queries 37 / 52 / 53 / 54 / 55 / 145 read one entry past argc, as the game does.

const H_START := 0x2a94                   # input history: 320 entries of 12 bytes (docs/07 section 7.1)
const H_LAST := 0x3988
const H_INDEX := 0x2a8c
const H_COUNT := 320


static func query(vm: MotionVM, f: int, argc: int, a: PackedInt32Array) -> int:
	var m := vm.m
	var id := a[0] & 0xffff
	if f == 0:                            # an event script run with fighter 0 (sc3_mscript_start(0, ...)): the event block's fighter
		f = m.u32(MotionVM.g(EVENT) + EVENT_FIGHTER)
	var o := m.u32(f + MotionVM.F_OPP)
	m.w16(f + MotionVM.F_LAST_CALL, id)
	var cur := m.u32(f + MotionVM.F_CUR)
	match id:
		0x00:
			return _tap_count(m, f, argc, a, 0x22f0, 0x2a9c)
		0x01:
			return int(m.u16(f + 0x22f8) & _u(a, 1) != 0)
		0x02:
			return _tap_count(m, f, argc, a, 0x2304, 0x2a98)
		0x03:
			return int(m.u16(f + 0x230c) & _u(a, 1) != 0)
		0x04:
			return EeMem.s16v(m.u16(f + 0x22dc) & _u(a, 1))
		0x05:
			return _tap_buttons(m, f, argc, a)
		0x06:
			return _pressed_within(m, f, argc, a)
		0x07:
			return 0
		0x08:
			return _frame_query(vm, f, argc, a)
		0x09:
			return m.s16(cur + 0x24)
		0x0a:
			for k in 2:
				var p := m.u32(cur + 0x88 + 4 * k)
				if vm.channel_live(p) and m.s16(p + 0xa) == 0:
					return 0
			return 1
		0x0b:
			return m.u8(f + MotionVM.F_FLAGS + _s(a, 1))
		0x0c:
			return int(m.u8(f + MotionVM.F_FLAGS + _s(a, 1)) == 0)
		0x0d:
			return int(_s(a, 1) == vm.gs32(0x41ad08))
		0x0e:
			return int(m.u16(cur + 2) == _u(a, 1))
		0x0f:
			return int(m.u16(cur) == _u(a, 1) >> 1)
		0x10:
			return m.s16(cur + 0x26)
		0x11:
			return int(m.s16(f + MotionVM.F_ID) == _s(a, 1))
		0x12:
			return int(vm.channel_live(m.u32(f + MotionVM.F_OTHER)))
		0x13:
			return _arc(_s(a, 1), _s(a, 2), m.f32(f + 0x3b34))
		0x14:
			if _s(a, 1) != 0x7fff and m.f32(f + 0x3b30) < float(_s(a, 1)) / 1000.0:
				return 0
			if _u(a, 2) != 0x7fff and float(_s(a, 2)) / 1000.0 < m.f32(f + 0x3b30):
				return 0
			return 1
		0x15:
			return int(_s(a, 1) == vm.gs32(MotionVM.G_PHASE))
		0x16:
			return int(m.s8(f + MotionVM.F_SLOT) == vm.gs8(0x419d1a))
		0x17:
			return int(_s(a, 1) == m.u16(f + 0x232e) & 7)
		0x18:
			return int(_s(a, 1) == m.s8(f + MotionVM.F_SLOT))
		0x19:
			if m.s16(f + 0x25b8) != 1:
				return int(m.s32(f + 0x39d8) != 0)
			var ph := vm.gs32(MotionVM.G_PHASE)
			if ph < 8 and ph > 5:
				return 0
			if m.f32(f + 0x3a0c) * m.f32(f + 0x3a00) >= 0.0 and m.s32(f + 0x39d8) == 0:
				return 0
			return 1
		0x1a:
			return _stun_window(m, f, argc, a)
		0x1b:
			return int(vm.gs16(LANGUAGE) != 0)
		0x1c:
			return m.u8(o + MotionVM.F_FLAGS + _s(a, 1))
		0x1d:
			return int(m.u8(o + MotionVM.F_FLAGS + _s(a, 1)) == 0)
		0x1e:
			if m.f32(f + 0x4484) + m.f32(f + 0x4474) > 0.0:
				return 0
			var margin := 0.0 if argc == 2 else float(_s(a, 2)) / 1000.0
			return int(bone_floor(vm, f, _s(a, 1)) < -margin)
		0x1f:
			return m.s16(cur + 0x1e)
		0x20:
			return _held_for(m, f, a)
		0x21:
			return 0
		0x22:
			return int(m.u16(f + MotionVM.F_VALUES + 2 * _s(a, 1)) == _s(a, 2))
		0x23:
			return int(m.u16(o + MotionVM.F_VALUES + 2 * _s(a, 1)) == _s(a, 2))
		0x24:
			return _patterns(m, f, argc - 1, a, [0x2304, 0x22f0, 0x230c, 0x22f8])
		0x25:
			return _patterns(m, f, argc, a, [0x2310, 0x22fc, 0x2314, 0x2300])
		0x26:
			return _dir_query(m, f + 0x22fc, argc, a)
		0x27:
			return int(m.u16(f + 0x2300) & _u(a, 1) != 0)
		0x28:
			return _dir_query(m, f + 0x2310, argc, a)
		0x29:
			return int(m.u16(f + 0x2314) & _u(a, 1) != 0)
		0x2a:
			var side := m.s32(o + 0x3b4c)
			match _s(a, 1):
				0: return int(side == 0)
				1: return int(side == 1)
				2: return int(side == 3)
				3: return int(side == 2)
			return 0
		0x2b:
			return command_match(vm, f, _s(a, 1), 1)
		0x2c:
			return command_match(vm, f, _s(a, 1), 0)
		0x2d:
			return _guard_input(vm, f, argc, a)
		0x2e:
			var sp := m.f32(cur + 0x30)
			match _s(a, 1):
				0: return int(sp == 0.0)
				-1: return int(sp < 0.0)
				1: return int(sp > 0.0)
			return 0
		0x2f:
			return int(not m.s32(f + 0x5254) < 3)
		0x30:
			var r := _attack_of(m, o, m.u32(f + 0x3b50))
			return int(r != 0 and m.u16(r + 0x34) == _u(a, 1))
		0x31:
			var r := _attack_of(m, f, m.u32(f + MotionVM.F_ATTACK))
			return int(r != 0 and m.u16(r + 0x34) == _u(a, 1))
		0x32:
			var r := m.u32(f + MotionVM.F_ATTACK)
			return EeMem.s16v(m.u16(r + 0x32) & _u(a, 1)) if r != 0 else 0
		0x33:
			var r := m.u32(f + 0x3b50)
			return EeMem.s16v(m.u16(r + 0x32) & _u(a, 1)) if r != 0 else 0
		0x34:
			return _in_list(m.s32(f + 0x3a68), argc, a, true)
		0x35:
			return _in_list(m.s32(o + 0x3a68), argc, a, true)
		0x36:
			return _in_list(m.s32(f + 0x3a6c), argc, a, true)
		0x37:
			return _in_list(m.s32(o + 0x3a6c), argc, a, true)
		0x38:
			return int(vm.gs8(0x419d12) == 0)
		0x39:
			return int(_s(a, 1) == vm.gs16(0x419d22))
		0x3a:
			return match_point(vm, 0)
		0x3b:
			return vm.gs32(0x419d14)
		0x3c:
			return int(m.s16(o + MotionVM.F_ID) == _s(a, 1))
		0x3d:
			return int(f == vm.gs32(MotionVM.G_INCUMBENT))
		0x3e:
			return int(m.u8(f + 0x22c6) == 1)
		0x3f:
			return int(m.s16(f + MotionVM.F_ID) == m.s16(o + MotionVM.F_ID))
		0x40:
			return int(m.f32(f + 0x3a14) <= m.f32(f + 0x3a0c))
		0x41:
			return int(m.s16(cur + 0x64) != -1 or m.s16(cur + 0x52) != -1)
		0x42:
			return _arc(_s(a, 1), _s(a, 2), m.f32(f + 0x3b38))
		0x43:
			return int(_s(a, 1) == vm.gs32(0x419d7c))
		0x44:
			return int(m.u16(f + 0x43a8) == _s(a, 1))
		0x45:
			return int(m.u16(f + 0x43aa) == _s(a, 1))
		0x46:
			return int(m.f32(f + 0x43bc) > 0.0)
		0x47:
			return int(m.f32(f + 0x43c0) > 0.0)
		0x48:
			return int(_fighter_class(m, o) == _s(a, 1))
		0x49:
			return _contact(m.s16(f + 0x3b8a), argc, a)
		0x4a:
			return _contact(m.s16(f + 0x3b8c), argc, a)
		0x4b:
			return _contact(m.s16(f + 0x3a40), argc, a)
		0x4c:
			return _contact(m.s16(f + 0x3a42), argc, a)
		0x4d:
			return _delta(m.s16(f + 0x3a40) - m.s16(f + 0x3b8a), argc, a)
		0x4e:
			return _delta(m.s16(f + 0x3a42) - m.s16(f + 0x3b8a), argc, a)
		0x4f:
			return _delta(m.s16(f + 0x3a42) - m.s16(f + 0x3b8c), argc, a)
		0x50:
			var w := m.f32(f + 0x2018) if m.u64(f + 0x2098) & 1 else 0.0
			return int(w > 0.01)
		0x51:
			return m.u8(f + 0x2396)
		0x52:
			return int(m.s32(f + 0x22f0) != m.s32(f + 0x22f4))
		0x53:
			return int(m.s32(f + 0x2304) != m.s32(f + 0x2308))
		0x54:
			return m.s16(cur + 0x28)
		0x55:
			return EeMem.s16v(vm.timed)
		0x56:
			var lim := 0.0 if _s(a, 1) == 0 else EeMem.half(a[1])
			return int(lim <= m.f32(f + 0x4474))
		0x57:
			if m.f32(f + 0x4484) + m.f32(f + 0x4474) > 0.0:
				return 0
			if m.u8(f + 0x23a2) != 0 and m.u8(f + 0x23ab) != 0:
				if contact_depth(m, f, _s(a, 1)) > -0.5:
					return 0
			return int(contact(m, f, _s(a, 1)))
		0x58:
			return int(_s(a, 1) == vm.gs16(0x419d20))
		0x59:
			return int(_s(a, 1) == m.s8(m.u32(f + 0x234c) + 6))
		0x5a:
			return int(_s(a, 1) == m.s8(m.u32(o + 0x234c) + 6))
		0x5b:
			return int(vm.gs32(0x419e40) != 0) if _s(a, 1) != 0 else int(vm.gs32(0x419e40) == 0)
		0x5c:
			return int(_s(a, 1) == vm.gs16(0x419d1e))
		0x5d:
			return _arc(_s(a, 1), _s(a, 2), m.f32(o + 0x3b34))
		0x5e:
			return int(not m.s32(f + 0x3bc0) < _s(a, 1))
		0x5f:
			return m.u8(f + 0x23c6 + _s(a, 1))
		0x60:
			return int(m.u8(f + 0x23c6 + _s(a, 1)) == 0)
		0x61:
			return m.u8(o + 0x23c6 + _s(a, 1))
		0x62:
			return int(m.u8(o + 0x23c6 + _s(a, 1)) == 0)
		0x63:
			return int(float(_s(a, 1)) / 100.0 <= m.f32(f + 0x3a34))
		0x64:
			return int(float(_s(a, 1)) / 100.0 <= m.f32(o + 0x3a34))
		0x65:
			return int(m.s32(f + 0x4270) == _s(a, 1))
		0x66:
			return int(m.s8(f + MotionVM.F_FLAGS_DELTA + _s(a, 1)) == 1)
		0x67:
			return int(m.s8(f + MotionVM.F_FLAGS_DELTA + _s(a, 1)) == -1)
		0x68:
			return int(m.s8(o + MotionVM.F_FLAGS_DELTA + _s(a, 1)) == 1)
		0x69:
			return int(m.s8(o + MotionVM.F_FLAGS_DELTA + _s(a, 1)) == -1)
		0x6a:
			return int(vm.gs8(0x419d0e) == 3)
		0x6b:
			return int(m.s16(f + MotionVM.F_RES_ID) == _s(a, 1))
		0x6c:
			return EeMem.s16v(vm.gs32(0x41a6f4))
		0x6d:
			var v := vm.gs8(0x419d0e)
			if v == 0:
				return 0
			return int(v == 5) if v > 3 else 1
		0x6e:
			var v := vm.gs8(0x419d0e)
			return int(v == 4 or v == 6)
		0x6f, 0x72:
			return int(_life(m, o) < _life(m, f))
		0x70, 0x71:
			return int(_life(m, f) < _life(m, o))
		0x73:
			return int(_s(a, 1) == vm.gs32(0x419c8c))
		0x74:
			return m.u8(f + 0x23b6)
		0x75:
			return int(m.s16(f + 0x235a) == _s(a, 1))
		0x76:
			return int(m.s16(o + 0x235a) == _s(a, 1))
		0x77:
			return _rule(vm, m.s8(f + MotionVM.F_SLOT), _s(a, 1))
		0x78:
			return _rule(vm, m.s8(o + MotionVM.F_SLOT), _s(a, 1))
		0x79:
			return 0
		0x7a:
			var want := _s(a, 1) if argc == 2 else 1
			return int(vm.gs8(0x399558) == want)
		0x7b:
			return int(float(_s(a, 1)) * 240.0 * 0.01 <= m.f32(f + 0x3a0c))
		0x7c:
			var r := m.s32(o + 0x39d8)
			match _s(a, 1):
				3: return int(r == 3 or r == 0xb)
				1: return int(r == 1 or r == 2 or r == 10)
				4: return int(r == 4 or r == 0xc)
			return int(r == _s(a, 1))
		0x7d:
			return int(m.s16(f + 0x51e8) == _s(a, 1))
		0x7e:
			var d := vm.gs32(0x419d88)
			return int(not (MotionVM._tdiv(vm.gs32(0x419da0), d) if d != 0 else 0) < _s(a, 1))
		0x7f:
			return int(vm.rng.mt_float() <= float(_s(a, 1)) / 100.0)
		0x80:
			return _sign(m.s32(f + 0x1e140), _s(a, 1))
		0x81:
			return _sign(m.s32(o + 0x1e140), _s(a, 1))
		0x82:
			return _sign(m.s32(f + 0x1e13c), _s(a, 1))
		0x83:
			return _sign(m.s32(o + 0x1e13c), _s(a, 1))
		0x84:
			return command_match(vm, f, _s(a, 1), 2)
		0x85:
			return int(m.u8(m.u32(f + 0x234c) + 7) == _s(a, 1))
		0x86:
			return int(m.u8(m.u32(o + 0x234c) + 7) == _s(a, 1))
		0x87:
			return int(m.s32(f + 0x2348) == _s(a, 1))
		0x88:
			return int(m.s32(o + 0x2348) == _s(a, 1))
		0x89:
			return int(m.u16(o + 0x232e) & 7 == _s(a, 1))
		0x8a:
			return int(m.s16(o + MotionVM.F_RES_ID) == _s(a, 1))
		0x8b:
			return int(m.s32(f + 0x1e13c) >= 0)
		0x8c:
			return int(m.s32(f + 0x1e13c) < 0)
		0x8d:
			return 0
		0x8e:
			return int(m.s16(f + 0x232e) == _s(a, 1))
		0x8f:
			var mask := _s(a, 1)
			if argc == 1:
				mask = 1 << (m.s16(cur) & 31)
			for k in 2:
				var c := MotionVM.ch(f, k)
				if (mask >> k) & 1 and vm.channel_live(c) and m.s16(c + 0x52) != -1:
					return 1
			return 0
		0x90:
			return _patterns(m, o, argc - 1, a, [0x2304, 0x22f0, 0x230c, 0x22f8])
		0x91:
			return _patterns(m, o, argc, a, [0x2310, 0x22fc, 0x2314, 0x2300])
		0x92:
			return _tap_buttons(m, o, argc, a)
		0x93:
			return _pressed_within(m, o, argc, a)
		0x3e8:
			return _cycle(vm, f, 0)
		0x3e9:
			return _cycle(vm, f, 1)
		0xfa0, 0x1388, 0x1770:
			vm.log_unknown("query 0x%x (effect slots, FUN_00213e60 / FUN_00213fb8)" % id)
			return 0
		0x7d0:
			return int(_s(a, 1) == wall_word(vm, f))
		0x7d1:
			var v := int(vm.gf(0x426978 + 4 * m.s8(f + MotionVM.F_SLOT)))
			return int(_s(a, 1) <= v and v <= _s(a, 2))
		0x7d2:                                      # FUN_00283540: the fighter's point (argument 1) is over ground, not ring-out
			if vm.point_ground.is_valid():
				return int(vm.point_ground.call(f, _u(a, 1)))
			vm.log_unknown("query 0x7d2 (the point over ground: no stage push attached)")
			return 0
		0x7d3:
			var v := int(vm.gf(0x426988 + 4 * m.s8(f + MotionVM.F_SLOT)))
			return int(_s(a, 1) <= v and v <= _s(a, 2))
		0x7d4:
			return int(vm.gs32(0x4269f8 + 4 * m.s8(f + MotionVM.F_SLOT)) != 0)
		0x7d5:
			var v := wall_word(vm, f, true)
			return 2 if v == 1 else int(v == 5)
		0xbb8:
			return _contact(m.s16(f + 0x3b8e), argc, a)
		0xbb9:
			return _contact(m.s16(f + 0x3b90), argc, a)
		0xbba:
			return _contact(m.s16(f + 0x3a44), argc, a)
		0xbbb:
			return _contact(m.s16(f + 0x3a46), argc, a)
		0xbbc:
			return _delta(m.s16(f + 0x3a40) - m.s16(f + 0x3b8c), argc, a)
		0xbbd:
			if argc != 2:
				return 0
			var dmg := 0
			var r := m.u32(f + 0x3b50)
			if r == 0:
				if m.u32(f + 0x3b54) == 0:
					return 0
				dmg = m.s16(m.u32(f + 0x3b54))
			else:
				dmg = m.s16(r + 0x3a)
			return int(not dmg < _s(a, 1))
		0xbbe:
			return int(_fighter_class(m, f) == _s(a, 1))
		0xfa1, 0xfa3:
			return _event_window(vm.gs32(EVENT), vm.gs32(EVENT + EVENT_PREV), argc, a)
		0xfa2:
			var phase := vm.gs8(EVENT + EVENT_PHASE) & 0xff
			if argc == 1:
				return phase
			return int(_s(a, 1) == phase) if argc == 2 else 0
		0xfa7:
			return EeMem.s16v(int(vm.gs32(EVENT) / EVENT_TICK))
		0xfa8:
			return vm.gs8(EVENT + EVENT_FLAG) & 0xff if argc == 1 else 0
		0xfa4:
			if argc == 1:
				return vm.gs16(0x41a6a0)
			return int(_s(a, 1) == vm.gs16(0x41a6a0)) if argc == 2 else 0
		0xfa5:
			return vm.gs16(0x41a6a2)
		0xfa6:
			return _id_list(m.s16(f + MotionVM.F_ID), argc, a)
		0xfa9:
			return _id_list(m.s16(o + MotionVM.F_ID), argc, a)
	vm.log_unknown("query 0x%x" % id)
	return 0


## Query 0x1b: the language word (A10 0x419d7c, B03 0x41977c, an s16: `lh`), != 0.  sc3_main_pre_init (A10 0x192360) stores 0 and
## nothing else writes it, so the query is 0 in the arcade: the a3 scenes' other branch adds a 1-frame fade of the other colour.
const LANGUAGE := 0x419d7c

## The event clock (A10 0x41a890, B03 DAT_0041a290, returned by A10 FUN_00290660 / B03 0x2900a8): +0 the clock now and +4
## the clock of the previous step in 1/300 s units (5 per frame at 60 Hz: +0xd holds the step, (int)(frame time x 300 + 0.5)),
## +0xc a phase byte, +0x10 the running flag, +0x12 a flag byte, +0x1c the fighter a script run with fighter 0 acts on.  The
## event scenes' init (A10 FUN_0028ec00) sets +0 = 0, +4 = -1, the bytes 0; their step (A10 FUN_0028ff58) copies +0 to +4 and adds
## +0xd to +0 only while +0x10 is 1 and the game is not paused.  No scene runs in a bout: the block stays 0 there, so 0xfa1 / 0xfa3
## hold only for the open bound 0x7fff.  [C code]
const EVENT := 0x41a890
const EVENT_PREV := 4
const EVENT_PHASE := 0xc
const EVENT_FLAG := 0x12
const EVENT_FIGHTER := 0x1c               # the query's fighter when called with 0 (B03 0x18d130's entry: FUN_002900a8()+0x1c) [C code]
const EVENT_TICK := 5                     # clock units per script frame: the scripts' times are frames
const EVENT_OPEN := 0x7fff                # an open bound of the window


## Queries 0xfa1 / 0xfa3 (A10 FUN_002906f0, B03 0x290138): does the script time t = args[1] frames (x 5 clock units) fall in
## the step from the previous clock to now, lo < 5t <= hi with lo / hi the two clocks in order?  With two times (argc 3) the step
## must overlap the span args[1] .. args[2]: 5 args[1] <= hi and lo < 5 args[2].  0x7fff is an open bound (always true).  [C code]
static func _event_window(now: int, prev: int, argc: int, a: PackedInt32Array) -> int:
	var lo := mini(now, prev)
	var hi := maxi(now, prev)
	var t := _s(a, 1)
	if argc == 2:
		return int((lo < t * EVENT_TICK and t * EVENT_TICK <= hi) or t == EVENT_OPEN)
	if argc != 3:
		return 0
	var t2 := _s(a, 2)
	return int((t == EVENT_OPEN or t * EVENT_TICK <= hi) and (t2 == EVENT_OPEN or lo < t2 * EVENT_TICK))


static func _s(a: PackedInt32Array, i: int) -> int:
	return EeMem.s16v(a[i]) if i < a.size() else 0


static func _u(a: PackedInt32Array, i: int) -> int:
	return a[i] & 0xffff if i < a.size() else 0


## The numpad / value test of the patterns (low 12 bits): 5 any, 0 neutral, 10 not neutral, else equal.
static func dir_match(v: int, p: int) -> bool:
	p &= 0xfff
	if p == 5:
		return true
	if p == 0:
		return v == 0
	if p == 10:
		return v != 0
	return v == p


## A button pattern: 0x8000 none, 0x8001 any, 0x8002 always; (p >> 8) & 0xf all held, p & 0xf at least one.
static func btn_match(v: int, p: int) -> bool:
	p &= 0xffff
	if p == 0x8001:
		return v & 0xf != 0
	if p == 0x8000:
		return v & 0xf == 0
	if p == 0x8002:
		return true
	var all := (p & 0xf00) >> 8
	if all != 0 and v & all != all:
		return false
	if p & 0xf != 0 and v & p == 0:
		return false
	return true


static func _dir_query(m: EeMem, at: int, argc: int, a: PackedInt32Array) -> int:
	return int(dir_match(m.u16(at), _u(a, 1))) if argc == 2 else 0


## Queries 0x24 / 0x25 / 0x90 / 0x91: `n` patterns from a[1] on (0x1000 + d facing-relative direction, 0x2000 + d raw
## direction, 0x3000 + m 16-bit direction mask, 0x4000 + m raw nibble; other kinds pass).  at = [3D dir, raw dir, dir16, nibble].
static func _patterns(m: EeMem, f: int, n: int, a: PackedInt32Array, at: Array) -> int:
	for k in n:
		var p := _u(a, k + 1)
		match p & 0xf000:
			0x1000:
				if not dir_match(m.u16(f + at[0]), p):
					return 0
			0x2000:
				if not dir_match(m.u16(f + at[1]), p):
					return 0
			0x3000:
				if m.u16(f + at[2]) & p == 0:
					return 0
			0x4000:
				if m.u16(f + at[3]) & p == 0:
					return 0
	return 1


## Queries 0 / 2: the direction (raw +0x22f0 / facing-relative +0x2304, history +8 / +4) matches now and again taps - 1
## times after a neutral gap within the window (a[3], 10 with 3 arguments).
static func _tap_count(m: EeMem, f: int, argc: int, a: PackedInt32Array, now: int, hist: int) -> int:
	var window := _s(a, 3)
	if argc == 2:
		return int(dir_match(m.u16(f + now), _u(a, 1)))
	if argc == 1:
		return 0
	if argc == 3:
		window = 10
	if not dir_match(m.u16(f + now), _u(a, 1)):
		return 0
	if window < 2:
		return 0
	var gap := false
	var taps := 1
	var n := 1
	var i := m.s32(f + H_INDEX) - 2
	while true:
		if i < 0:
			i = H_COUNT - 1
		var v := m.u16(f + hist + i * 0xc)
		if gap:
			if dir_match(v, _u(a, 1)):
				taps += 1
				if _s(a, 2) <= taps:
					return 1
				gap = false
		elif v == 0:
			gap = true
		n += 1
		if window <= n:
			return 0
		i -= 1
	return 0


## Queries 5 / 0x92: the same for the held buttons (history +0), a neutral gap = no button.
static func _tap_buttons(m: EeMem, f: int, argc: int, a: PackedInt32Array) -> int:
	var window := _s(a, 3)
	var held := m.u16(f + 0x22e8)
	if argc == 2:
		return int(btn_match(held, _u(a, 1)))
	if argc == 3:
		window = 10
	if not btn_match(held, _u(a, 1)):
		return 0
	if window < 2:
		return 0
	var gap := false
	var taps := 1
	var n := 1
	var i := m.s32(f + H_INDEX) - 2
	while true:
		if i < 0:
			i = H_COUNT - 1
		var v := m.u16(f + H_START + i * 0xc)
		if gap:
			if btn_match(v, _u(a, 1)):
				taps += 1
				if _u(a, 2) <= taps:
					return 1
				gap = false
		elif v & 0xf == 0:
			gap = true
		n += 1
		if window <= n:
			return 0
		i -= 1
	return 0


## Queries 6 / 0x93: OR of the pressed edges over the last a[2] history entries (the current word with argc < 3).
static func _pressed_within(m: EeMem, f: int, argc: int, a: PackedInt32Array) -> int:
	var acc := 0
	if argc - 1 < 2:
		acc = m.u16(f + 0x22ec)
	else:
		var i := m.s32(f + H_INDEX)
		for k in _u(a, 2):
			acc |= m.u16(f + H_START + 2 + i * 0xc)
			i -= 1
			if i < 0:
				i = H_COUNT - 1
	return int(btn_match(acc, _u(a, 1)))


## Query 0x20: the buttons held now and in the a[2] - 1 entries before.
static func _held_for(m: EeMem, f: int, a: PackedInt32Array) -> int:
	if not btn_match(m.u16(f + 0x22e8), _u(a, 1)):
		return 0
	if _u(a, 2) < 2:
		return 1
	var n := 1
	var i := m.s32(f + H_INDEX) - 2
	while true:
		if i < 0:
			i = H_COUNT - 1
		if not btn_match(m.u16(f + H_START + i * 0xc), _u(a, 1)):
			return 0
		n += 1
		if _u(a, 2) <= n:
			return 1
		i -= 1
	return 0


## Query 8 (and native 37): the motion frame equals the time a[1] (argc 2) or lies in a[1]..a[2] (argc 3, 0x7fff open);
## a step of more than one frame tests every frame it passed (FUN_001b6c10).
static func _frame_query(vm: MotionVM, f: int, argc: int, a: PackedInt32Array) -> int:
	var m := vm.m
	var cur := m.u32(f + MotionVM.F_CUR)
	var d := m.s16(cur + 0x1c)
	var fr := m.f32(cur + 8)
	if absi(d) < 2:
		return _frame_at(vm, f, fr, argc, a)
	var step := 1.0
	if d > 0:
		fr = EeMem.f(fr - float(d - 1))
	else:
		step = -1.0
		fr = EeMem.f(fr + float(d + 1))
	var r := 0
	for k in absi(d):
		r = EeMem.s16v(r | _frame_at(vm, f, fr, argc, a))
		fr = EeMem.f(fr + step)
	return r


static func _frame_at(vm: MotionVM, f: int, fr: float, argc: int, a: PackedInt32Array) -> int:
	var cur := vm.m.u32(f + MotionVM.F_CUR)
	var at := EeMem.s16v(int(fr))
	var t1 := EeMem.s16v(int(vm.time_expr(f, cur, _s(a, 1))))
	var t2 := EeMem.s16v(int(vm.time_expr(f, cur, _s(a, 2))))
	if argc == 2:
		return int(t1 == at or _s(a, 1) == 0x7fff)
	if argc == 3:
		var lo := _s(a, 1) == 0x7fff or t1 <= at
		var hi := _s(a, 2) == 0x7fff or at <= t2
		return int(lo and hi)
	return 0


## Query 0x1a: the stun clock (+0x3a48, previous +0x3a4c).
static func _stun_window(m: EeMem, f: int, argc: int, a: PackedInt32Array) -> int:
	var now := m.f32(f + 0x3a48)
	var was := m.f32(f + 0x3a4c)
	var open := _u(a, 1) == 0x7fff
	if argc == 2:
		var t := float(_s(a, 1))
		if now == was and t == now:
			return 1
		if now <= t and t < was:
			return 1
		return int(open)
	if argc == 1:
		return int(now > 0.0)
	if argc != 3:
		return 0
	if _s(a, 1) == _s(a, 2):
		var t := float(_s(a, 2))
		if now == was and t == now:
			return 1
		if now <= t and t < was:
			return 1
		if open:
			return 1
	var lo := open or float(_s(a, 1)) <= now
	var hi := _s(a, 2) == 0x7fff or now <= float(_s(a, 2))
	return int(lo and hi)


## Bearing arcs (queries 0x13 / 0x42 / 0x5d): `v` lies in [from, to] degrees (turns, FUN_001a4a40 wrapped, the arc may
## cross the wrap).
static func _arc(from: int, to: int, v: float) -> int:
	var lo := wrap_turn(float(from) / 360.0)
	var hi := wrap_turn(float(to) / 360.0)
	var x := wrap_turn(v)
	if hi < lo:
		hi += 1.0
	if x < lo:
		x += 1.0
	return int(lo <= x and x <= hi)


## FUN_001a4a40: an angle in turns wrapped to -0.5 .. 0.5.
static func wrap_turn(v: float) -> float:
	var r := fmod(v, 1.0)
	if v > 0.0:
		if r > 0.5:
			r -= 1.0
	elif r < -0.5:
		r += 1.0
	return EeMem.f(r)


static func _contact(v: int, argc: int, a: PackedInt32Array) -> int:
	if argc == 1:
		return int(v != -1)
	return int(v == _s(a, 1)) if argc == 2 else 0


static func _delta(d: int, argc: int, a: PackedInt32Array) -> int:
	if argc == 1:
		return int(d > 0)
	return int(d == _s(a, 1)) if argc == 2 else 0


## Queries 0x34..0x37: the value in the list a[1..argc] (one entry past the arguments, as the game reads them), or >= 2
## without a list.
static func _in_list(v: int, argc: int, a: PackedInt32Array, _past: bool) -> int:
	if argc == 1:
		return int(v >= 2)
	for k in argc:
		if v == _s(a, k + 1):
			return 1
	return 0


static func _id_list(v: int, argc: int, a: PackedInt32Array) -> int:
	if argc == 1:
		return v
	for k in range(1, argc):
		if v == _s(a, k):
			return 1
	return 0


static func _sign(v: int, want: int) -> int:
	if want == 0:
		return int(v >= 0)
	return int(v < 0) if want == 1 else 0


static func _life(m: EeMem, f: int) -> float:
	return m.f32(f + 0x3a0c) * m.f32(f + 0x3a00)


## Queries 0x30 / 0x31: the attack record in effect (the one that hit while flag 0xe, the comboed one with 0x2d / 0x10).
static func _attack_of(m: EeMem, f: int, plain: int) -> int:
	if m.u8(f + 0x237e) == 0:
		return plain
	if m.u8(f + 0x239d) == 0:
		return m.u32(f + 0x3b58) if m.u8(f + 0x2380) != 0 else 0
	return m.u32(f + 0x3b58)


## Queries 0x48 / 0xbbe: the class of the resource fighter id (two groups), inverted by flag 0x2c.
static func _fighter_class(m: EeMem, f: int) -> int:
	var c := 0
	if m.u16(f + MotionVM.F_RES_ID) in [2, 3, 6, 9, 0xb, 0xc, 0xd, 0x15, 0x17, 0x1a, 0x23, 0x30, 0x31, 0x42, 0x44, 0x45, 0x46, 0x47,
			0x4b, 0x4c, 0x4e, 0x54]:
		c = 1
	if m.u8(f + 0x239c) != 0:
		c = 1 - c
	return c


## Queries 0x77 / 0x78 (`BATTLE_RULE`, `OPP_BATTLE_RULE`): rule `id` on the fighter's / the opponent's side, 0 while no rule is set
## (DAT_0041a7f4).  The rule table holds 4-byte words (BattleRules; before 2026-11-22 the port read bytes at side x 99 + id).
static func _rule(vm: MotionVM, side: int, id: int) -> int:
	if not BattleRules.any(vm):
		return 0
	return int(BattleRules.on(vm, side, id))


## FUN_001a1dd8 (query 0x3a): both fighters one round from the match (P1 and P2 rounds won +0x39c8 >= needed +0x39cc - 1),
## except in scenes 6 / 8 (0x1b: DAT_00419d20 > 7).
static func match_point(vm: MotionVM, which: int) -> int:
	var s := vm.gs32(0x419e48) if which != 0 else vm.gs16(0x419d1e)
	if s == 8 or s == 6:
		return 0
	if s == 0x1b:
		return int(vm.gs16(0x419d20) > 7)
	var m := vm.m
	return int(m.s32(MotionVM.P1 + 0x39cc) - 1 <= m.s32(MotionVM.P1 + 0x39c8)
			and m.s32(MotionVM.P2 + 0x39cc) - 1 <= m.s32(MotionVM.P2 + 0x39c8))


## FUN_001bfc38 / FUN_001bfd30: the wall the stage push touched last (StagePush.WALL_POLY = DAT_004269a8[slot], a polygon of
## the collision table DAT_00426a1c, 0x40 bytes): its first attribute word +0xc >> 3 (the surface class) / & 7 (the kind).
static func wall_word(vm: MotionVM, f: int, low := false) -> int:
	var m := vm.m
	var i := vm.gs32(0x4269a8 + 4 * m.s8(f + MotionVM.F_SLOT))
	var tbl := vm.gs32(0x426a10)
	var recs := vm.gs32(0x426a1c)
	if i < 0 or tbl == 0 or not m.has(tbl + 0x1e, 2) or i >= m.s16(tbl + 0x1e) or not m.has(recs + i * 0x40 + 0xc, 4):
		if tbl != 0 and not m.has(tbl + 0x1e, 2):
			vm.log_unknown("wall polygon (the collision table DAT_00426a10 outside the memory model)")
		return -1 if low else 0
	var w := m.u32(recs + i * 0x40 + 0xc)
	return w & 7 if low else (w & 0xff) >> 3


## Query 0x2d: guard input (mode 0: flag 1 = G held; mode 1: the neutral guard flag 0x36; mode 2: FUN_001e65f0).
static func _guard_input(vm: MotionVM, f: int, argc: int, a: PackedInt32Array) -> int:
	var m := vm.m
	var mode := _u(a, 1) if argc - 1 > 0 else 0
	m.w32(f + 0x3a9c, m.u32(f + 0x3a9c) | 1 << (mode & 31))
	if mode == 1:
		if m.s32(f + 0x39b8) == 0 or m.u8(f + 0x22c6) != 0:
			return 0
		var d := m.u16(f + 0x230c)
		var v := int(d & 0x3008 == 0 and d & 0x3004 == 0)
		vm.set_flag(f, 0x36, v, 4)
		vm.set_flag(f, 1, 0, 4)
		return v
	if mode == 2:
		guard_mode2(vm, f)
		return 0
	if mode != 0:
		return 0
	var v := int(m.u16(f + 0x22e8) & 8 != 0)
	vm.set_flag(f, 1, v, 4)
	return v


## FUN_001e65f0 (query 0x2d mode 2): flag 0x3c, then flag 0x35 (guarding) from G held, the down / back nibble and the hit
## word +0x3a54 bits, flag 0x36 (guard impact window) under bits 1 / 2, flag 1 off.
static func guard_mode2(vm: MotionVM, f: int) -> void:
	var m := vm.m
	if m.u8(f + 0x23ac) != 0:
		return
	vm.set_flag(f, 0x3c, 1, 4)
	var bits := m.u16(f + 0x3a54)
	var g := (m.s32(f + 0x22e8) >> 3) & 1
	var low := m.u32(f + 0x22f8) & 0x4004 != 0
	var ready := bits & 4 != 0 or m.s32(f + 0x3a68) <= 1
	var v := 0
	if m.s16(f + 0x2586) == 0x16:
		v = m.u8(f + 0x2372)
	elif bits & 8 == 0 and m.u8(f + 0x237f) != 0:
		v = int(low)
	else:
		v = m.u8(f + 0x2372)
		if g != 0 and ready:
			var w := v if low else 0
			if bits & 1:
				v = w
			if bits & 2 and low:
				v = 1
	vm.set_flag(f, 0x35, v, 4)
	if bits & 3:
		if m.u8(f + 0x23a5) == 0:
			if (bits ^ 1) & 1:
				return
		elif bits & 2 == 0:
			return
		if g != 0 and ready:
			if m.u8(f + 0x2452) == 0 and vm.on_effect.is_valid():
				vm.on_effect.call(f, -2, PackedInt32Array([2]))     # FUN_00281b58: the guard-impact sound
			vm.set_flag(f, 0x36, 1, 4)
	vm.set_flag(f, 1, 0, 4)


## FUN_001b6858 (query 0x1e): height of bone slot `slot` over the floor, cached per frame at +0x4018 + 0xc slot (cleared by
## FUN_001b6828 at the task start); the floor (FUN_001c28d8) comes from MotionVM.floor_height.
static func bone_floor(vm: MotionVM, f: int, slot: int) -> float:
	var m := vm.m
	var e := f + 0x4018 + slot * 0xc
	if m.s32(e) == 0:
		var mat := f + m.s32(f + 0xb90) * 0x4000 + slot * 0x40 + 0x54d0
		var x := m.f32(mat + 0x30) if m.has(mat + 0x30, 12) else 0.0
		var z := m.f32(mat + 0x38) if m.has(mat + 0x30, 12) else 0.0
		var fl: float = vm.floor_height.call(x, z) if vm.floor_height.is_valid() else 0.0
		m.wf(e + 8, fl)
		m.w32(e, 1)
		m.wf(e + 4, (m.f32(mat + 0x34) if m.has(mat + 0x30, 12) else 0.0) - fl)
	return m.f32(e + 4)


## Queries 0x3e8 / 0x3e9 (A10 FUN_00213e60 / FUN_00213fb8, B03 0x213978 / 0x213ad0): a cycle 1 .. n a script asks for the next step of,
## one counter byte per key (the fighter's resource id, but 0x25 for Olcadan and 0x27 for Night Terror; 0x60 keys) and one frame
## stamp per query: the counter moves on only when the system's VSync count (DAT_00398f90) differs from the stamp, so the second
## asker of a frame, or one asking twice, reads what the first left (FUN_00213938 / FUN_00213a90 reset the counters to 0xf and the
## stamp to 0 at a bout's start; 0xf + 1 is above every limit, the first step is 1).  Query 0x3e8 caps the limit at 2 for a fighter
## id above 0x27 with a resource id below 0x28 and for the package class byte (+0x234c + 7, FUN_001b1c38) 3; 0x3e9 takes 1 off the
## limit for class 3 instead.  The limits are the byte tables at B03 0x43f470 / 0x43f4d0 (3 or 4 for the fighters, 0 for an id with
## no cycle, where the step is always 1).  [C code; the scripts' use of the value is theirs: 82 uses each in the 27 packs.]
const CYCLE_AT := [0x528b30, 0x528b98]               # A10 addresses of the counters (0x60 bytes), the stamp follows (+0x60)
const CYCLE_STAMP := 0x60
const CYCLE_KEYS := 0x60
const CYCLE_VSYNC := 0x399590
const CYCLE_RESET := 0xf
const CYCLE_LIMITS := [
	[
		0, 3, 3, 3, 3, 3, 3, 3, 3, 2, 0, 3, 3, 3, 3, 3, 0, 3, 3, 0, 3, 3, 3, 3,
		0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 2, 2, 2, 2, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0,
		3, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 3, 3, 3, 3, 3, 3,
		3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	],
	[
		0, 4, 4, 4, 4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 0, 4, 4, 0, 4, 4, 4, 4,
		0, 0, 4, 0, 0, 0, 4, 0, 0, 0, 4, 4, 4, 4, 4, 3, 0, 0, 0, 0, 0, 0, 0, 0,
		4, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 4, 4, 4, 4, 4, 4, 4,
		4, 4, 4, 4, 4, 4, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4, 0, 0, 0, 0, 0, 0, 0, 0,
	],
]


static func _cycle(vm: MotionVM, f: int, which: int) -> int:
	var m := vm.m
	var base := MotionVM.g(CYCLE_AT[which])
	if not m.has(base, CYCLE_STAMP + 4):               # a memory model without the effect system's globals: the reset state
		m.alloc(base, CYCLE_STAMP + 4)
		for i in CYCLE_KEYS:
			m.w8(base + i, CYCLE_RESET)
	var id := m.s16(f + 0x2320)
	var res := m.s16(f + 0x2322)
	var key := 0x27 if id == 0x27 else 0x25 if id == 0x25 else res
	if key < 0 or key >= CYCLE_KEYS:
		vm.log_unknown("query 0x%x (cycle key %d outside the 0x60 counters)" % [0x3e8 + which, key])
		return 0
	var cur := m.u8(base + key)
	var vsync := m.u32(MotionVM.g(CYCLE_VSYNC)) if m.has(MotionVM.g(CYCLE_VSYNC), 4) else 0
	if m.u32(base + CYCLE_STAMP) == vsync:
		return cur
	var lim: int = CYCLE_LIMITS[which][key]
	var pkg := m.u32(f + 0x234c)
	var cls := m.u8(pkg + 7) if pkg != 0 else 0
	cur += 1
	if which == 0:
		if id > 0x27 and res < 0x28 and lim > 2:
			lim = 2
		if cls == 3 and lim > 2:
			lim = 2
	elif cls == 3:
		lim -= 1
	if lim < cur:
		cur = 1
	m.w32(base + CYCLE_STAMP, vsync)
	m.w8(base + key, cur)
	return cur


## FUN_001c9770 / FUN_001c9800 (queries 0x57): the collision pass's ground contact of shape `s` (fighter + 0x1f30).
const CONTACT := {1: 0x50, 5: 0x68, 0x10: 0x80, 0x11: 0x20, 0x14: 0x98, 0x15: 0x38}


static func contact(m: EeMem, f: int, s: int) -> bool:
	return CONTACT.has(s) and m.s32(f + 0x1f30 + CONTACT[s]) != 0


static func contact_depth(m: EeMem, f: int, s: int) -> float:
	return m.f32(f + 0x1f30 + CONTACT[s] - 4) if CONTACT.has(s) else 0.0


## sc3_input_command_match (FUN_001d8578; queries 0x2b / 0x2c / 0x84): command `cmd` of the common table (+0x3998 entries
## {first step, steps}, +0x399c steps {window, hold, pattern A, pattern B}) against the input history from the newest entry back,
## steps newest first, within the frames left since the command was last consumed (+0x299c); mode 1 also wants the first
## step's patterns on every entry passed, mode 2 holds a step for its window.  Cached per frame at +0x2744 + 0x78 mode.
static func command_match(vm: MotionVM, f: int, cmd: int, mode: int) -> int:
	var m := vm.m
	var cache := f + mode * 0x78 + cmd + 0x2744
	if m.s8(cache) != -1:
		return m.s8(cache)
	var def := m.u32(f + 0x3998) + cmd * 8
	if not m.has(def, 4):
		vm.log_unknown("input command table (fighter +0x3998) outside the memory model")
		return 0
	var steps := m.u16(def + 2)
	var st := m.u32(f + 0x399c) + m.u16(def) * 8
	var p := f + m.s32(f + H_INDEX) * 0xc + H_START
	var budget := m.s16(f + 0x299c + 2 * cmd)
	m.w8(cache, 0)
	var first_a := m.u16(st + 4)
	var first_b := m.u16(st + 6)
	var window := m.s16(st)
	var k := 0
	if steps == 0:
		m.w8(cache, 1)
		return 1
	while true:
		if mode != 2:
			window = m.s16(st)
		if window < 1:
			return 0
		var pa := m.u16(st + 4)
		var pb := m.u16(st + 6)
		var found := false
		while true:
			if p < f + H_START:
				p = f + H_LAST
			if _entry(m, p, pa) and _entry(m, p, pb):
				found = true
				break
			if mode == 1 and not (_entry(m, p, first_a) and _entry(m, p, first_b)):
				return 0
			budget -= 1
			if budget < 1:
				return 0
			window -= 1
			p -= 0xc
			if window < 1:
				return 0
		if mode == 2:
			var held := true
			while true:
				if p < f + H_START:
					p = f + H_LAST
				if not (_entry(m, p, pa) and _entry(m, p, pb)):
					break
				budget -= 1
				if budget < 1:
					return 0
				window -= 1
				p -= 0xc
				if window < 1:
					return 0
		else:
			first_a = pa
			first_b = pb
			var hold := m.s16(st + 2)
			while hold > 0:
				if p < f + H_START:
					p = f + H_LAST
				if not (_entry(m, p, pa) and _entry(m, p, pb)):
					return 0
				budget -= 1
				if budget < 1:
					return 0
				hold -= 1
				p -= 0xc
		k += 1
		st += 8
		if k >= steps:
			m.w8(cache, 1)
			return 1
	return 0


## One history entry against a step pattern (0 = no condition).
static func _entry(m: EeMem, p: int, pat: int) -> bool:
	if pat == 0:
		return true
	match pat & 0xf000:
		0x2000:
			return dir_match(m.u16(p + 8), pat)
		0x1000:
			return dir_match(m.u16(p + 4), pat)
		0x3000:
			return m.u16(p + 6) & pat != 0
		0x4000:
			return m.u16(p + 10) & pat != 0
	return btn_match(m.u16(p), pat)
