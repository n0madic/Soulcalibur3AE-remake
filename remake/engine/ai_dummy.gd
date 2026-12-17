class_name AiDummy
extends RefCounted
## The training dummies' step (docs/07-fighter-state-and-move-system.md 1.14; B03 FUN_002370a8, a virtual call on the side's
## dummy object with the table at +0x5c).  The arcade's training writes two of the dummy control types: CPU STAND (5,
## FUN_00237d18) and CPU RANDOM GUARD (0x60, FUN_0023e0b8).  The tables of the other types belong to values of `+0x2318` that
## no code of the arcade writes: they are not ported.

const D_FIGHTER := 0x10
const D_OPPONENT := 0x14
const D_DRAW := 0x28                      # stand: the flag-e byte last seen; guard: the draw (0 / 1)
const D_STUN := 0x30                      # guard: the flag-e byte last seen
const D_RISE := 0x4c                      # set to 1 when the flag-e byte rises (no reader found)
const D_TABLE := 0x5c
const F_FLAG_E := AiTactics.F_FLAG_E
const F_VALUE_0 := AiTactics.F_VALUES
const F_ATTACK := MotionVM.F_ATTACK
const F_CLOCK := AiThink.F_CH1_CLOCK
const REC_ACTIVE := 0x36                  # s16: the attack record's first active frame
const FRAME_STEP := AiTactics.FRAME_STEP  # DAT_00398f70
const PAD_GUARD := 0x40
const PAD_LOW_GUARD := 0x1040             # down + G


## The step of the dummy object `d`; false when its table is none of the ported ones.
static func step(cmd: AiVm, d: int) -> bool:
	match cmd.m.u32(d + D_TABLE):
		AiBrain.DUMMY_TABLE_STAND:
			_stand(cmd, d)
		AiBrain.DUMMY_TABLE_GUARD:
			_guard(cmd, d)
		_:
			return false
	return true


## FUN_00237d18: G while the fighter neither stands nor crouches (sensor 3 false) with status value 0 set, else nothing.
static func _stand(cmd: AiVm, d: int) -> void:
	var m := cmd.m
	var f := m.u32(d + D_FIGHTER)
	var guard: bool = cmd.query(d, f, 3) == 0 and m.u16(f + F_VALUE_0) != 0
	cmd.set_fighter_pad(d, f, PAD_GUARD if guard else 0)
	_stun_edge(m, d, f, D_DRAW)


## FUN_0023e0b8: G on sensor 7.  Else, until the opponent's attack is within 2 frames of its first active frame (3 with a
## frame step above 1), a draw sc3_ai_rand(2) a frame and nothing pressed; from there on, after a draw of 1, G against the
## opponent's sensors 0x17 / 0x1a, down + G against 0x18, G against 0x19; otherwise the pad words keep.
static func _guard(cmd: AiVm, d: int) -> void:
	var m := cmd.m
	var f := m.u32(d + D_FIGHTER)
	var o := m.u32(d + D_OPPONENT)
	if cmd.query(d, f, 7) != 0:
		cmd.set_fighter_pad(d, f, PAD_GUARD)
	else:
		var rec := m.u32(o + F_ATTACK)
		var before := 3 if FRAME_STEP > 1.0 else 2
		if rec == 0 or AiThink._cvt_w(m.f32(o + F_CLOCK)) < m.s16(rec + REC_ACTIVE) - before:
			m.w32(d + D_DRAW, cmd.vm.rng.ai_rand(2))
			cmd.set_fighter_pad(d, f, 0)
		elif m.u32(d + D_DRAW) != 0:
			if cmd.query(d, o, 0x17) != 0 or cmd.query(d, o, 0x1a) != 0:
				cmd.set_fighter_pad(d, f, PAD_GUARD)
			elif cmd.query(d, o, 0x18) != 0:
				cmd.set_fighter_pad(d, f, PAD_LOW_GUARD)
			elif cmd.query(d, o, 0x19) != 0:
				cmd.set_fighter_pad(d, f, PAD_GUARD)
	_stun_edge(m, d, f, D_STUN)


## The steps' common tail (while DAT_004528e0 is 0: no store of it was found): the flag-e byte kept at `at`, its rise noted.
static func _stun_edge(m: EeMem, d: int, f: int, at: int) -> void:
	var e := m.u8(f + F_FLAG_E)
	if e != 0 and m.u32(d + at) == 0:
		m.w32(d + D_RISE, 1)
	m.w32(d + at, e)
