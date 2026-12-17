class_name AiVm
extends RefCounted
## The computer players' command VM (docs/07-fighter-state-and-move-system.md 1.1 .. 1.6): the step over a command record of the
## command file's section 0, its tokens, the virtual pad it feeds the fighter, the sensors its conditions read and the fighter
## queries behind them, ported from B03 on the brains of `AiBrain` (0x44bd28 + side x 0x1ad8):
##
## * `step(b)` sc3_ai_step (0x235878) and `step2(b)` FUN_00235a88 (the second record +0x82c): the token loop, the INPUT timer;
## * `vm_step(b, rec, n)` sc3_ai_vm_step (0x235b80): one token;
## * `apply_pad` / `set_input` (0x2356e0 / 0x235580), `set_fighter_pad` sc3_set_fighter_pad (0x251270);
## * `clear_sensors` / `refresh_sensors` (0x235590 / 0x235618), `query` sc3_fighter_query (0x251358, all 47 entries);
## * `select` / `run` / `stop` (FUN_00233c08 / FUN_00233bf0 / FUN_00233c00): the command the think part starts (docs/07 1.6).
##
## The VM also prints each token into the brain's text buffer `+0x1444` (0x80 bytes, sprintf / strcat over what is there; the
## print itself FUN_00234dd8 is empty in B03): the port writes the same bytes, so a brain compares byte for byte with the game's.
## A token the game would run forever in place (a class-4 token other than ATB / ATK / RESERVE_*: none in the a1 files) ends the
## loop after LOOP_MAX runs, counted in the brains' `unknown`.

const PAST_RECORD := "ERROR COMMAND past section 0 (word %d)"   # a shipped jump out of the data, docs/07 1.7
const LOOP_MAX := 0x1000                  # runs of one step's token loop before the port cuts it (the game would hang)

# brain words (docs/07 1.1 .. 1.4)
const B_FIGHTER := AiBrain.B_FIGHTER
const B_OPPONENT := AiBrain.B_OPPONENT
const B_BOUND := 0x30                     # FUN_00233d88 sets it, FUN_00233d48 clears it: the sensors refresh only then
const B_COMMANDS := AiBrain.B_COMMANDS    # section 1's entries (0x30 bytes: the name at +4 from it, the record's start at +2)
const B_WAIT := 0x44                      # FUN_00235788's countdown
const B_DRIVEN := 0x81c                   # FUN_00236b38 / FUN_00236b48 around the dummies' steps (FUN_00236ea8 / FUN_00236f28)
const B_STATE := 0x824                    # 0 the next token, 1 an INPUT running, 2 run the token loop again
const B_REC := AiBrain.B_SECT0            # the records (section 0) and their lengths in words
const B_REC2 := 0x82c
const B_LEVEL_VAR := AiBrain.B_LEVEL2_COPY   # the integer variable of IF (type 0x6000c): the second level's copy (FUN_002355f0)
const B_CMD := 0x10ac
const B_RUN := 0x10b0                     # 0 stopped, 1 running, 2 (driven) finished, waiting for the motion's end
const B_CALC := 0x10b4                    # CALC's operands 0x10b4, 0x10c4, 0x10c8, 0x10cc
const B_STARTED := 0x10b8
const B_DONE := 0x10bc                    # END
const B_REVERSE := 0x10c0
const B_PAD := 0x10d0                     # the INPUT's pad word and its frames (float)
const B_FRAMES := 0x10d4
const B_COMBO := 0x10d8                   # ATB's first word
const B_HELD := 0x10dc
const B_IF := 0x10e0                      # IF: condition, offset +0x10e4, operand type +0x10e8, value +0x10ec
const B_GOTO := 0x10f0
const B_RAND := 0x10f4                    # RAND: threshold, offset +0x10f8
const B_ATK := 0x10fc                     # ATK: power, range +0x1100, speed +0x1104, direction bits +0x1108
const B_RESERVE := 0x1434                 # RESERVE_NOWAIT 1 / RESERVE_WAIT 0
const B_WORDS := AiBrain.B_SECT0_WORDS
const B_WORDS2 := 0x143c
const B_PC := 0x1440
const B_TEXT := 0x1444
const TEXT_SIZE := 0x80

# the sensors (sc3_ai_refresh_sensors; IF conditions 0x60007 .. 0x60012 read them)
const S_FLAG39 := 0x868                   # |= query(own, 0x12): own flag 0x39, held until the sensors clear (IF 0x60007)
const S_HIT := 0x86c                      # query(own, 0xe) (IF 0x60008)
const S_CLASS := 0x870                    # query(own, 0x11) (IF 0x60009)
const S_OPP_CLASS := 0x874                # query(opp, 0x13) (IF 0x6000b)
const S_OPP_FLAG14 := 0x878               # the opponent's flag 0x14 (+0x2384) (IF 0x60010)
const S_SECTOR := 0x88c                   # FUN_00233b10: the opponent's bearing in eighths (IF type 0x6000e)
const S_OPP_FLAG20 := 0x888               # query(opp, 0xa)
const S_VALUE13 := 0x890                  # own status value 0x13 (IF 0x60011 / 0x60012: 4 / 5)
const S_DIST := 0x894                     # own +0x3b30, the distance (IF type 0x6000d)

# the fighter (docs/07 3.2)
const F_PAD := 0x22d8                     # the pad word, its presses +0x22dc and releases +0x22e4 (docs/07 3.3)
const F_PRESS := 0x22dc
const F_RELEASE := 0x22e4
const F_CH1_CLOCK := 0x430                # channel 1 (+0x410): the clock +0x20, the frames +0x10, the pending motion +0x64
const F_CH1 := 0x410
const F_PENDING := 0x474
const F_CLASS := 0x3a68                   # the hit class (docs/09 4)
const F_DIST := 0x3b30
const F_BEARING := 0x3b34
const F_PREV13 := 0x25e1                  # the previous frame's low byte of status value 0x13 (+0x25ce + 0x13)
const F_3BB6 := 0x3bb6
const F_3BB8 := 0x3bb8                    # s16

# KH11 records: the attack data's index +0x3c of a motion record; the attack record's flags +0x32, window +0x36 / +0x38 and id +0x4e
const R_ATTACK := 0x3c
const A_FLAGS := 0x32
const A_FIRST := 0x36
const A_LAST := 0x38
const A_ID := 0x4e

const VSYNC := 0x399590                   # A10 (B03 DAT_00398f90): the frame count sc3_set_fighter_pad stamps (Bout.COUNTERS + 8)
const IF_SCALE := 0x3a83126e              # IF type 0x6000d: value x 0.001 (the float word)
const RAND_SCALE := 100.0
const WINDOW_LEAD := 6.0                  # sensor 0xd: the attack window's start less 6 frames
const SECTORS := 8

# sensor tables (the jump tables 0x4d1820 / 0x4d1850 / 0x4d1880 / 0x4d1a20 and FUN_00235788's 0x4cfe80, read from the image)
const CLASS_LOW := [0, 1, 2, 7]           # sensor 0x11 (classes >= 9 count too); sensor 0x13 is the other classes below 9
const FLAGS_15 := [0x41, 0x49, 0x6d]
const FLAGS_16 := [0x1b, 0x43, 0x47, 0x4b, 0x5b, 0x6f, 0x7f]
const FLAGS_18 := [3, 0x13, 0x37]
const FLAGS_1D := [0x43, 0x5b, 0x7f]
const FLAGS_1F := [0x41, 3, 0x43, 0x47]   # the flags & 0x5b
const MOTIONS_2A := [6, 8, 9, 0x10, 0x11, 0x12, 0x13, 0x14, 0x18, 0x25, 0x28, 0x31, 0x40, 0x41, 0x48, 0x49, 0x4c, 0x4d, 0x58,
		0x62, 0x63, 0x64, 0x65, 0x66, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78]
const MOTIONS_WAIT := [6, 8, 9, 0xa, 0xb, 0x10, 0x11, 0x12, 0x13, 0x14, 0x18, 0x20, 0x22, 0x23, 0x24, 0x25, 0x28, 0x31, 0x33,
		0x34, 0x38, 0x39, 0x3a, 0x3c, 0x3d, 0x40, 0x41, 0x48, 0x49, 0x4c, 0x4d, 0x58, 0x62, 0x63, 0x64, 0x65, 0x66, 0x70, 0x71,
		0x72, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78]
const WAIT_DRAW := 0x10                   # FUN_00235788: sc3_ai_rand(16) + 5 frames
const WAIT_MIN := 5
const REG_FRAME := 5                      # sc3_mscript_reg_get(f, 5)

# INPUT masks -> pad bits (0x236100 .. 0x2361f8) and their names; ATK's direction bits
const INPUT_NAMES := ["_W", "_1", "_2", "_3", "_4", "_5", "_6", "_7", "_8", "_9", "_A", "_B", "_K", "_G", "_NOGUARD "]
const INPUT_PAD := [0, 0x1800, 0x1000, 0x1400, 0x800, 0, 0x400, 0x2800, 0x2000, 0x2400, 0x200, 0x100, 0x20, 0x40, 0]
const DIR_NAMES := ["0", "1", "2", "3", "4", "5", "6", "7", "S", "U", "M", "L", "D", "G"]

# sc3_fighter_query's simple cases: status value 0's value, the flag, the attack flags' sets and masks, status value 3's value
const VALUE0_SENSORS := {4: 2, 5: 4, 9: 5, 0x25: 6, 0x26: 7}
const FLAG_SENSORS := {6: 2, 7: 3, 8: 6, 0xa: 0x20, 0xc: 0x23, 0x12: 0x39, 0x24: 0xa}
const ATTACK_SETS := {0x15: FLAGS_15, 0x16: FLAGS_16, 0x17: FLAGS_15 + FLAGS_16, 0x18: FLAGS_18, 0x1d: FLAGS_1D}
const ATTACK_MASKS := {0x1a: 0x80, 0x1b: 0x81, 0x1c: 0x82}
const MOTION_SENSORS := {0x2b: 0x20, 0x2c: 0x22, 0x2d: 0x23, 0x2e: 0x25}
# IF's sensor conditions and the sensor each reads
const IF_SENSORS := {0x60007: S_FLAG39, 0x60008: S_HIT, 0x60009: S_CLASS, 0x6000b: S_OPP_CLASS, 0x60010: S_OPP_FLAG14}

var ai: AiBrain
var vm: MotionVM
var m: EeMem


func _init(brains: AiBrain) -> void:
	ai = brains
	vm = brains.vm
	m = brains.m


## A path the port cuts: counted in the brains' `unknown`.
func _gap(name: String) -> void:
	ai._gap(name)


## ================================================================================================ the step

## sc3_ai_step: 0 while the command runs, 1 when it ended (END, or the end of the record).  Undriven (the AI's own step) it stops
## the command when status value 9 is set without flag 0xf; in RESERVE_WAIT it holds while the fighter's pending motion is an
## attack (its record's attack index set): the pad word less the guard bit goes on and the record does not move.
func step(b: int) -> int:
	if m.u32(b + B_DRIVEN) == 0:
		var run := m.u32(b + B_RUN)
		if run == 0:
			return 0
		if run == 2:
			if motion_wait(b) != 0:
				m.w32(b + B_RUN, 0)
			return 0
		var f := m.u32(b + B_FIGHTER)
		if m.u16(f + MotionVM.F_VALUES + 2 * 9) != 0 and m.u8(f + MotionVM.F_FLAGS + 0xf) == 0:
			m.w32(b + B_HELD, 0)
			m.w32(b + B_RUN, 0)
			return 0
	refresh_sensors(b)
	if m.u32(b + B_RESERVE) == 0:
		var f := m.u32(b + B_FIGHTER)
		var id := m.s16(f + F_PENDING)
		var rec := vm.record(f, id) if id != -1 else 0
		if rec != 0 and m.s32(rec + R_ATTACK) != -1:
			var pad := m.u32(b + B_PAD) & ~0x40
			m.w32(b + B_PAD, pad)
			set_fighter_pad(AiBrain.side_object(m.s8(f + MotionVM.F_SLOT)), f, pad)
			return 0
	return _run(b, B_REC, B_WORDS)


## FUN_00235a88: the token loop on the second record (+0x82c, +0x143c words), without the sensors and the reserve wait.
func step2(b: int) -> int:
	return _run(b, B_REC2, B_WORDS2)


## The token loop shared by sc3_ai_step and FUN_00235a88: the VM's tokens until one does not ask to run again, then a running
## INPUT's pad; the record's word `n` past the last wraps to 0.
func _run(b: int, rec_at: int, words_at: int) -> int:
	if m.u32(b + B_DONE) == 1:
		m.w32(b + B_RUN, 0 if m.u32(b + B_DRIVEN) == 0 else 2)
		return 1
	var state := m.u32(b + B_STATE)
	if state == 0:
		var loops := 0
		while true:
			vm_step(b, m.u32(b + rec_at), m.u32(b + words_at))
			if m.u32(b + B_STATE) != 2:
				break
			loops += 1
			if loops >= LOOP_MAX:
				_gap("command loop without end")
				m.w32(b + B_STATE, 0)
				break
		if m.u32(b + B_STATE) == 0:
			var done := m.u32(b + B_DONE)
			if done == 1:
				m.w32(b + B_PC, 0)
				return 1
			var n := m.u32(b + words_at)
			m.w32(b + B_PC, m.u32(b + B_PC) + 1 if m.u32(b + B_PC) < ((n - 1) & GameRng.M32) else 0)
			return done
	elif state != 1:
		return m.u32(b + B_DONE)
	apply_pad(b)
	if m.f32(b + B_FRAMES) < 0.5:
		m.w32(b + B_STATE, 0)
		m.w32(b + B_PC, m.u32(b + B_PC) + 1)
	return m.u32(b + B_DONE)


## FUN_00235788 (a driven command's end, `+0x10b0` 2): 0 while the fighter is held (flag 0x1c); a countdown `+0x44` started from
## sc3_ai_rand(16) + 5 in the motions of MOTIONS_WAIT (status value 3), 1 when it runs out; in the other motions 1 once channel 1's
## clock reaches its frame count less script register 5 less 1.
func motion_wait(b: int) -> int:
	var f := m.u32(b + B_FIGHTER)
	if m.u8(f + MotionVM.F_FLAGS + 0x1c) != 0:
		return 0
	var c := m.s32(b + B_WAIT)
	if c != 0:
		m.w32(b + B_WAIT, c - 1)
		if c - 1 > 0:
			return 0
		m.w32(b + B_WAIT, 0)
		return 1
	if MOTIONS_WAIT.has(m.u16(f + MotionVM.F_VALUES + 2 * 3)):
		m.w32(b + B_WAIT, vm.rng.ai_rand(WAIT_DRAW) + WAIT_MIN)
		return 0
	m.w32(b + B_WAIT, 0)
	var reg := m.s16(MotionVM.g(MotionVM.G_REGS) + (m.s8(f + MotionVM.F_SLOT) * 0x100 + REG_FRAME) * 2)
	var end := GameRng.w32(int(m.f32(f + F_CH1 + 0x10)) - reg - 1)
	return 1 if float(end) <= m.f32(f + F_CH1_CLOCK) else 0


## ================================================================================================ the tokens

## sc3_ai_vm_step: the token at the pc of record `rec` (`n` words); a handler leaves the pc on its last operand (docs/07 1.1) and
## asks for another run (state 2) unless the token waits (INPUT, state 1) or ends the run (state 0: END, CALC, REVERSE, an
## unknown token, which the step then passes).  Every token clears the fighter's press word +0x22dc first.
func vm_step(b: int, rec: int, n: int) -> void:
	if rec == 0:
		return
	m.w32(b + B_STATE, 0)
	var tok := m.u32(rec + m.u32(b + B_PC) * 4)
	m.w32(m.u32(b + B_FIGHTER) + F_PRESS, 0)
	var cls := tok & 0xffff0000
	match cls:
		0x40000:
			_header(b, rec, n, tok)
		0x10000:
			_input(b, rec, tok)
		0x50000:
			_op(b, rec, n, tok)
		0x80000:
			_text(b, "command no = %08x" % tok)
			_next(b, n)
		_:
			_text(b, "ERROR COMMAND!(%08x)" % tok)
			# past section 0 the word is whatever follows it in memory: the game's own case (a shipped command's jump out of
			# the data, PAST_RECORD), where the step then wraps the pc to 0 as after any unknown token
			_gap("ERROR COMMAND %08x" % tok if m.u32(b + B_PC) < n else PAST_RECORD % m.u32(b + B_PC))


## The pc's next word, or 0 past the record's last but one (state 2).
func _next(b: int, n: int) -> void:
	var pc := m.u32(b + B_PC)
	m.w32(b + B_PC, 0 if ((n - 1) & GameRng.M32) <= pc else pc + 1)
	m.w32(b + B_STATE, 2)


## FUN_00233e60 (and e80 / ea0): the next word.
func _fetch(b: int, rec: int) -> int:
	var pc := m.u32(b + B_PC) + 1
	m.w32(b + B_PC, pc)
	return m.u32(rec + pc * 4)


func _jump(b: int, pc: int) -> void:
	m.w32(b + B_PC, pc & GameRng.M32)
	m.w32(b + B_STATE, 2)


## Class 4: ATB (the header words: the first one and the last before the next token of class 4 .. 7 or above), ATK (four words
## and the first body token: the pc stays on it), RESERVE_NOWAIT / RESERVE_WAIT (they pass the next word too); another class-4
## token runs again in place (the game hangs: counted).
func _header(b: int, rec: int, n: int, tok: int) -> void:
	match tok:
		0x40002:
			for o in [B_ATK, B_ATK + 4, B_ATK + 8, B_ATK + 12]:
				m.w32(b + o, _fetch(b, rec))
			_fetch(b, rec)
			# "ATK:power=%x range=%7.3fm" and "  speed=%x" are printed over each other and cleared: only the directions stay
			_text_clear(b)
			_text(b, "  dir=")
			var d := m.u32(b + B_ATK + 12)
			for i in DIR_NAMES.size():
				if d & (1 << i):
					_text_add(b, DIR_NAMES[i])
			m.w32(b + B_STATE, 2)
		0x40001:
			m.w32(b + B_COMBO, _fetch(b, rec))
			# the last word before the next token; the game prints a stale stack word when there is none (its next token's
			# print in the same run covers the text).  The game reads on through whatever memory follows; the port stops where
			# its memory ends (it reads 0 there, for ever)
			var last := 0
			while true:
				var word := rec + (m.u32(b + B_PC) + 1) * 4
				if not m.has(word, 4):
					_gap("ATB without a next token")
					break
				if m.u32(word) & 0x40000 != 0:
					break
				last = _fetch(b, rec)
			_text(b, "ATB:combo=%x yarare=%x" % [m.u32(b + B_COMBO), last])
			_next(b, n)
		0x40004, 0x40005:
			m.w32(b + B_RESERVE, 1 if tok == 0x40004 else 0)
			_text(b, "RESERVE_NOWAIT:" if tok == 0x40004 else "RESERVE_WAIT:")
			var pc := m.u32(b + B_PC)
			m.w32(b + B_PC, pc + 1)
			if pc + 1 < ((n - 1) & GameRng.M32):
				_jump(b, pc + 2)
			else:
				_jump(b, 0)
		_:
			m.w32(b + B_STATE, 2)


## INPUT (class 1): the mask's pad word and its frames (the next word, as a float) for apply_pad; the text "_6_A time=  3.0".
func _input(b: int, rec: int, tok: int) -> void:
	_text_clear(b)
	var pad := 0
	for i in INPUT_NAMES.size():
		if tok & (1 << i):
			pad |= INPUT_PAD[i]
			_text_add(b, INPUT_NAMES[i])
	var frames := float(m.s32(rec + (m.u32(b + B_PC) + 1) * 4))
	m.w32(b + B_PC, m.u32(b + B_PC) + 1)                  # FUN_00233ec0
	set_input(b, frames, pad)
	_text_add(b, " time=%5.1f" % m.f32(b + B_FRAMES))
	m.w32(b + B_STATE, 1)


## Class 5: START, IF, GOTO, CALC, END, RAND, REVERSE (docs/07 1.1); another opcode does nothing (state 0).
func _op(b: int, rec: int, n: int, tok: int) -> void:
	match tok:
		0x50001:
			var name := m.u32(b + B_COMMANDS) + m.u32(b + B_CMD) * 0x30 + 4
			_text(b, "[%s]" % _cstr(name))
			_text(b, "start!")
			m.w32(b + B_STARTED, 1)
			clear_sensors(b)
			m.w32(b + B_RESERVE, 0)
			var pc := m.u32(b + B_PC)
			m.w32(b + B_PC, pc + 1 if pc < ((n - 1) & GameRng.M32) else 0)
			m.w32(b + B_RUN, 1)
			m.w32(b + B_STATE, 2)
		0x50002:
			_if(b, rec)
		0x50003:
			var off := _fetch(b, rec)
			m.w32(b + B_GOTO, off)
			_text(b, "goto -> %d" % EeMem.s32v(off))
			var pc := m.u32(b + B_PC)
			if ((n - 1) & GameRng.M32) <= pc:
				m.w32(b + B_STATE, 2)
			else:
				_jump(b, pc + off)
		0x50004:
			m.w32(b + B_CALC + 0x18, _fetch(b, rec))
			m.w32(b + B_CALC, _fetch(b, rec))
			m.w32(b + B_CALC + 0x10, _fetch(b, rec))
			m.w32(b + B_CALC + 0x14, _fetch(b, rec))
			_text(b, "calc : %08x= %08x %08x %08x" % [m.u32(b + B_CALC), m.u32(b + B_CALC + 0x10), m.u32(b + B_CALC + 0x18),
					m.u32(b + B_CALC + 0x14)])
		0x50005:
			_text(b, "end!")
			m.w32(b + B_DONE, 1)
			m.w32(b + B_RUN, 0)
		0x50006:
			m.w32(b + B_RAND, _fetch(b, rec))
			m.w32(b + B_RAND + 4, _fetch(b, rec))
			_text(b, "RAND : %d ->%d" % [m.s32(b + B_RAND), m.s32(b + B_RAND + 4)])
			var r := StageAnim.chop(vm.rng.libc_float() * RAND_SCALE)       # mul.s; below 2^31, cvt.w.s truncates
			var pc := m.u32(b + B_PC)
			if int(r) < m.u32(b + B_RAND):
				if ((n - 1) & GameRng.M32) <= pc:
					m.w32(b + B_STATE, 2)
				else:
					_jump(b, pc + m.u32(b + B_RAND + 4))
			else:
				_jump(b, pc + 1)
		0x50007:
			_text(b, "_REVERSE")
			m.w32(b + B_REVERSE, 1)


## IF cond, type, value, offset: the jump to pc + offset when the condition holds, else the next word.  The comparisons read
## the level variable (type 0x6000c), the distance against value x 0.001 (0x6000d) or the bearing's bit (0x6000e, == / != only);
## the conditions on the sensors (0x60007 .. 0x60012) clear them when they jump.  An operand type a comparison does not know runs
## again from the offset word (state 2).
func _if(b: int, rec: int) -> void:
	var cond := _fetch(b, rec)
	m.w32(b + B_IF, cond)
	m.w32(b + B_IF + 8, _fetch(b, rec))
	m.w32(b + B_IF + 12, _fetch(b, rec))
	m.w32(b + B_IF + 4, _fetch(b, rec))
	var type := m.u32(b + B_IF + 8)
	var value := m.s32(b + B_IF + 12)
	_text(b, "if %08x %d %d->%d" % [cond, EeMem.s32v(type), value, m.s32(b + B_IF + 4)])
	var pc := m.u32(b + B_PC)
	var to := pc + m.u32(b + B_IF + 4)
	var take: int                             # 1 jump, 0 next, -1 run again
	match cond:
		0x60001, 0x60002, 0x60003, 0x60004:
			take = _compare(b, cond, type, value)
		0x60005, 0x60006:
			if type == 0x6000e:
				var v := m.u32(b + B_IF + 12) & 0xfff8ffff
				m.w32(b + B_IF + 12, v)
				var bit := (1 << (m.u32(b + S_SECTOR) & 0x1f)) & v != 0
				take = int(bit == (cond == 0x60005))
			else:
				take = _compare(b, cond, type, value)
		0x60007, 0x60008, 0x60009, 0x6000b, 0x60010:
			var s: int = IF_SENSORS[cond]
			take = 2 if m.u32(b + s) != 0 else 0
		0x60011, 0x60012:
			take = 2 if m.u32(b + S_VALUE13) == (4 if cond == 0x60011 else 5) else 0
		0x6000f:
			take = int(vm.gs8(MotionVM.G_PALFIX) != 0)
		_:
			take = -1
	match take:
		2:
			m.w32(b + B_PC, to & GameRng.M32)
			clear_sensors(b)
			m.w32(b + B_STATE, 2)
		1:
			_jump(b, to)
		0:
			_jump(b, pc + 1)
		_:
			m.w32(b + B_STATE, 2)


## The comparisons of IF 0x60001 .. 0x60006 on the level variable or the distance: 1 / 0, -1 for another operand type.
func _compare(b: int, cond: int, type: int, value: int) -> int:
	var x: float
	var y: float
	if type == 0x6000c:
		x = float(m.s32(b + B_LEVEL_VAR))
		y = float(value)
	elif type == 0x6000d:
		x = m.f32(b + S_DIST)
		y = StageAnim.chop(float(value) * AiThink._bits(IF_SCALE))
	else:
		return -1
	match cond:
		0x60001:
			return int(x > y)
		0x60002:
			return int(x >= y)
		0x60003:
			return int(x < y)
		0x60004:
			return int(x <= y)
		0x60005:
			return int(x == y)
	return int(x != y)


## ================================================================================================ the pad

## sc3_ai_set_input.
func set_input(b: int, frames: float, pad: int) -> void:
	m.wf(b + B_FRAMES, frames)
	m.w32(b + B_PAD, pad)


## sc3_ai_apply_pad: the INPUT's pad word to the fighter, a frame (DAT_00399570, 1.0 at 60 Hz) off its frames.
func apply_pad(b: int) -> void:
	var f := m.u32(b + B_FIGHTER)
	set_fighter_pad(AiBrain.side_object(m.s8(f + MotionVM.F_SLOT)), f, m.u32(b + B_PAD))
	m.wf(b + B_FRAMES, StageAnim.fpu_add(m.f32(b + B_FRAMES), -vm.tick()))


## sc3_set_fighter_pad (`o` the side object 0x452740 + side x 0xd0): the fighter's pad word, its presses and releases against the
## side's last pad `o +8`; that last pad is cleared when the side's frame stamp `o + side x 4` is older than the last frame, and
## rebuilt from the fighter's words when the pad was already set this frame (pad | releases, less presses: the frame before).
func set_fighter_pad(o: int, f: int, pad: int) -> void:
	var frame := m.u32(MotionVM.g(VSYNC))
	var at := o + m.s8(f + MotionVM.F_SLOT) * 4
	if (m.u32(at) + 1) & GameRng.M32 != frame:
		m.w32(o + 8, 0)
	var old: int
	if m.u32(at) == frame:
		old = (m.u32(f + F_PAD) | m.u32(f + F_RELEASE)) & ~m.u32(f + F_PRESS) & GameRng.M32
		m.w32(o + 8, old)
	else:
		old = m.u32(o + 8)
	pad &= GameRng.M32
	m.w32(o + 8, pad)
	var x := pad ^ old
	m.w32(f + F_PAD, pad)
	m.w32(f + F_PRESS, x & pad)
	m.w32(f + F_RELEASE, x & old)
	m.w32(at, frame)


## ================================================================================================ the commands

## FUN_00233c08 + FUN_00233bd0: command `i` of section 1, the pc at its record's start (the entry before's end word).
func select(b: int, i: int) -> void:
	m.w32(b + B_CMD, i)
	m.w32(b + B_PC, m.u16(m.u32(b + B_COMMANDS) + i * 0x30 + 2))


## FUN_00233bf0 / FUN_00233c00.
func run(b: int) -> void:
	m.w32(b + B_RUN, 1)


func stop(b: int) -> void:
	m.w32(b + B_RUN, 0)


## ================================================================================================ the sensors

## sc3_ai_clear_sensors.
func clear_sensors(b: int) -> void:
	for o in [S_DIST, S_HIT, S_CLASS, S_OPP_FLAG20, S_FLAG39, S_OPP_CLASS, S_OPP_FLAG14, S_VALUE13, S_SECTOR]:
		m.w32(b + o, 0)


## sc3_ai_refresh_sensors (while the brain is bound, `+0x30`).
func refresh_sensors(b: int) -> void:
	if m.u32(b + B_BOUND) == 0:
		return
	var f := m.u32(b + B_FIGHTER)
	var o := m.u32(b + B_OPPONENT)
	m.w32(b + S_FLAG39, m.u32(b + S_FLAG39) | query(b, f, 0x12))
	m.w32(b + S_HIT, query(b, f, 0xe))
	m.w32(b + S_OPP_CLASS, query(b, o, 0x13))
	m.w32(b + S_CLASS, query(b, f, 0x11))
	m.w32(b + S_OPP_FLAG14, m.u8(o + MotionVM.F_FLAGS + 0x14))
	m.w32(b + S_OPP_FLAG20, query(b, o, 0xa))
	m.w32(b + S_SECTOR, sector(f))                                       # FUN_00233b10
	m.w32(b + S_DIST, m.u32(f + F_DIST))                                 # FUN_00233bc0 (the word)
	m.w32(b + S_VALUE13, m.u16(f + MotionVM.F_VALUES + 2 * 0x13))


## FUN_00233b78 (FUN_00233b10 on the brain's fighter): the bearing +0x3b34 (turns) as x = -bearing left, 1 - bearing right, in
## eighths centred on 0: 0 below 1/16, i for x below i / 8 + 1/16 (i = 1 .. 7), else 0.
func sector(f: int) -> int:
	var x := m.f32(f + F_BEARING)
	x = -x if x < 0.0 else StageAnim.fpu_add(1.0, -x)
	if x < 0.0625:
		return 0
	for i in range(1, SECTORS):
		if x < float(i) * 0.125 + 0.0625:
			return i
	return 0


func _flag(f: int, n: int) -> bool:
	return m.u8(f + MotionVM.F_FLAGS + n) != 0


func _value(f: int, n: int) -> int:
	return m.u16(f + MotionVM.F_VALUES + 2 * n)


## The attack record's flags (+0x32), -1 without one.
func _attack_flags(f: int) -> int:
	var a := m.u32(f + MotionVM.F_ATTACK)
	return m.u16(a + A_FLAGS) if a != 0 else -1


## sc3_fighter_query (the inline cases of the jump table 0x4d1760, read from the listing): sensor `idx` of fighter `f` (o its
## opponent): 0 / 1; 0 for idx >= 0x2f and for 0x21 .. 0x23 / 0x27 .. 0x29.  `v n` = status value n (+0x2574 + 2n), `flag n` =
## +0x2370 + n, the attack record +0x3b5c (sensors on it are 0 without one).
func query(b: int, f: int, idx: int) -> int:
	var o := m.u32(f + MotionVM.F_OPP)
	match idx:
		0:
			return 1
		1:
			return int(_value(f, 0) == 1 and not _flag(f, 3) and _value(f, 1) != 4)
		2:
			return int(_value(f, 0) == 3)
		3:
			return int((_value(f, 0) == 1 or _value(f, 0) == 3) and _value(f, 1) != 4)
		4, 5, 9, 0x25, 0x26:
			return int(_value(f, 0) == VALUE0_SENSORS[idx])
		6, 7, 8, 0xa, 0xc, 0x12, 0x24:
			return int(_flag(f, FLAG_SENSORS[idx]))
		0xb:
			return int(_flag(f, 0x1b) and _flag(f, 0))
		0xd:
			return _window(f)
		0xe:
			return int(_flag(f, 0x22) and not _flag(o, 3))
		0xf, 0x10:
			var a := m.u32(f + MotionVM.F_ATTACK)
			if a == 0:
				return 0
			var id := m.u16(a + A_ID) & 0xfff
			var low := id < 0x10 or (id >= 0x20 and id < 0x30)
			var high := (id >= 0x10 and id < 0x20) or (id >= 0x30 and id < 0x40)
			return int(low if idx == 0xf else high)
		0x11:
			if not _flag(f, 0x22) or _flag(o, 3):
				return 0
			var c := m.u32(o + F_CLASS)
			return int(c >= 9 or CLASS_LOW.has(c))
		0x13:
			var c := m.u32(f + F_CLASS)
			return int(c < 9 and not CLASS_LOW.has(c))
		0x14:
			return int(_value(f, 1) == 2 and _value(f, 0xf) != 0)
		0x15, 0x16, 0x17, 0x18, 0x1d:
			var k := _attack_flags(f)
			return int(k >= 0 and (ATTACK_SETS[idx] as Array).has(k))
		0x19:
			return int(_attack_flags(f) == 0x24)
		0x1a, 0x1b, 0x1c:
			var k := _attack_flags(f)
			var mask: int = ATTACK_MASKS[idx]
			return int(k >= 0 and (k & mask != 0 if idx == 0x1a else k & mask == mask))
		0x1e:
			return int(_attack_flags(f) == 0x1b)
		0x1f:
			return _guard_down(f)
		0x20:
			return _guard_up(b, f)
		0x2a:
			var v := _value(m.u32(b + B_FIGHTER), 3) - 6
			return int(v >= 0 and v < 0x73 and MOTIONS_2A.has(v + 6))
		0x2b, 0x2c, 0x2d, 0x2e:
			return int(_value(f, 3) == MOTION_SENSORS[idx])
	return 0


## Sensor 0xd: without an attack record flag 0x21; with one 0 once channel 1's clock is past the window's end (+0x38), 1 past
## its start (+0x36) less 6 frames, else flag 0x21.
func _window(f: int) -> int:
	var lit := int(_flag(f, 0x21))
	var a := m.u32(f + MotionVM.F_ATTACK)
	if a == 0:
		return lit
	var clock := m.f32(f + F_CH1_CLOCK)
	if float(m.s16(a + A_LAST)) < clock:
		return 0
	if StageAnim.fpu_add(float(m.s16(a + A_FIRST)), -WINDOW_LEAD) < clock:
		return 1
	return lit


## Sensor 0x1f (0x251870): with an attack record, its flags & 0x5b in FLAGS_1F, or the previous value 0x13 5 with +0x3bb6 2 / 3
## or 4 with +0x3bb6 1 .. 3; then status value 0x16 2, or 0x2b with the previous value 0x13 4.
func _guard_down(f: int) -> int:
	var k := _attack_flags(f)
	if k < 0:
		return 0
	var r := FLAGS_1F.has(k & 0x5b)
	var s := m.u8(f + F_PREV13)
	var g := m.u16(f + F_3BB6)
	if s == 5:
		r = r or g == 2 or g == 3
	elif s == 4:
		r = r or (g >= 1 and g <= 3)
	var st := _value(f, 0x16)
	if st == 0x2b:
		r = r or s == 4
	elif st == 2:
		r = true
	return int(r)


## Sensor 0x20 (0x251948): 0 when sensor 0x1f holds; else +0x3bb8 >= 4, or >= 2 with the previous value 0x13 5, or > 0 with it 4;
## then status value 0x16 1, or 0x2b with the previous value 0x13 not 4.
func _guard_up(b: int, f: int) -> int:
	if query(b, f, 0x1f) != 0:
		return 0
	var h := m.s16(f + F_3BB8)
	var s := m.u8(f + F_PREV13)
	var r := false
	if h >= 4:
		r = true
	elif s == 5:
		r = h >= 2
	elif s == 4:
		r = h > 0
	var st := _value(f, 0x16)
	if st == 0x2b:
		r = r or s != 4
	elif st == 1:
		r = true
	return int(r)


## ================================================================================================ the text buffer

## sprintf into +0x1444: the text and its NUL from the start, the bytes after it kept.
func _text(b: int, s: String) -> void:
	var bytes := s.to_ascii_buffer()
	for i in bytes.size():
		m.w8(b + B_TEXT + i, bytes[i])
	m.w8(b + B_TEXT + bytes.size(), 0)


## strcat onto +0x1444.
func _text_add(b: int, s: String) -> void:
	var at := 0
	while m.u8(b + B_TEXT + at) != 0:
		at += 1
	var bytes := s.to_ascii_buffer()
	for i in bytes.size():
		m.w8(b + B_TEXT + at + i, bytes[i])
	m.w8(b + B_TEXT + at + bytes.size(), 0)


## FUN_00233de0: the 0x80 bytes cleared.
func _text_clear(b: int) -> void:
	for i in range(0, TEXT_SIZE, 4):
		m.w32(b + B_TEXT + i, 0)


## The NUL-terminated string at `a`.
func _cstr(a: int) -> String:
	var bytes := PackedByteArray()
	while m.u8(a + bytes.size()) != 0:
		bytes.append(m.u8(a + bytes.size()))
	return bytes.get_string_from_ascii()
