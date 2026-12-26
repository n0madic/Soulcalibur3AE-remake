class_name MotionVM
extends RefCounted
## The fighters' motion system (docs/07-fighter-state-and-move-system.md section 6, docs/formats/animation.md 2.3,
## docs/formats/motion-commands.md), ported from the B03 code as it is written: the motion-script byte-code machine
## (`sc3_mscript_run` A10 0x1b71e8) with its 38 natives (table 0x4239a8), the two motion channels of a fighter (fighter + 8 +
## 0x408 ch: `sc3_motion_start` 0x1b4710, `sc3_motion_step` 0x1b41e0, the next-motion / pending-transition logic, the
## 16-slot event queue), the clip players (fighter + 0x820 + 0xb0 p) and their pose layers (fighter + 0x1940 + 0xb0 p), and the
## motion part of the fighter's 1ST task (`sc3_fighter_task_1st` 0x1d72b0: flag deltas, both channels' steps, blend channels,
## the speed scale, the movement integration FUN_001e4090, the layer weight ramps and the root motion of FUN_001df448).
## The state lives in an EeMem at the engine's addresses (fighter P1 0x3dd380, P2 0x3fb500 in B03); queries and commands are
## in MotionQuery / MotionCmd.  What the port does not run (hit resolution, AI, effects, sounds, camera) is either a hook
## (`on_effect`: every effect / sound / camera command with its arguments) or documented where it is skipped.

const SHIFT := -0x600                     # B03 data address = A10 - 0x600
const P1 := 0x3dd380                      # the fighter objects (B03; A10 0x3dd980 / 0x3fbb00)
const P2 := 0x3fb500
const FIGHTER_SIZE := 0x1e180
# fighter fields (docs/07 section 3.2)
const F_CH := 0x8                         # channel ch at fighter + 8 + 0x408 ch
const CH_SIZE := 0x408
const CH_SNAPSHOT := 0x3e0                # channel: the flags' snapshot as the motion started (FUN_001b3b68), in fact the last flag's
const CH_RESTORE := 0x3e8                 # channel: the flags put back from the snapshot when the motion ends (FUN_001b3c50)
const SNAPSHOT_FLAG := 0x3f               # the one flag CH_SNAPSHOT keeps (apply_record_flags)
const F_PLAYERS := 0x820                  # clip player p at fighter + 0x820 + 0xb0 p (p = 2 ch + layer of the record)
const F_LAYERS := 0x1940                  # pose layer p at fighter + 0x1940 + 0xb0 p (FUN_001c5f00)
const PL_SIZE := 0xb0
const PLAYERS := 5
const BODY_BONES := 21                    # bones 0..20 = rotation slots 2..22 (animation.md 4)
const F_SLOT := 0x22c0
const F_OPP := 0x22cc
const F_ID := 0x2320
const F_RES_ID := 0x2322
const F_FLAGS := 0x2370                   # u8[0x56] status flags; +0x241c previous frame, +0x2472 delta (1 set, 0xff cleared)
const F_FLAGS_PREV := 0x241c
const F_FLAGS_DELTA := 0x2472
const FLAGS := 0x56
const F_VALUES := 0x2574                  # u16[0x2d] status values; +0x25ce low bytes of the previous frame
const TIRA := 0x23                        # fighter id (+0x2320) of Tira, whose status value V_MOOD is her mood
const V_MOOD := 0x21                      # status value 0x21 (+0x25b6): Tira's mood 0 / 1 (face 0x27 / 0x26, voice 0x1008's variants)
const F_MOOD_CLOCK := 0x1e130             # FUN_001e7b20: Tira's frames since her last switch (written by nothing else)
const MOOD_HOLD := 0x1e                   # ... which switches only past this many
const FLAG_LYING := 3                     # status flag 3: the fighter lies on the floor
const F_BLEND := 0x25fc                   # 14 blend channels: value, +0x38 rate, +0x70 target (sc3_set_blend_channel)
const CH_VOICE := 6                       # blend channel 6 (+0x2614): the voice pitch's rise (voice_tension, SoundSE.voice_pitch)
const G_RUN_BATTLES := 0x41a6e0           # DAT_0041a0e0 [B03] (s32): the run's battles (Bout.run_length, FUN_0019f920)
const TENSION_ROUND_MODES := [1, 3, 0xd, 0x12, 0x19]   # FUN_001e7368's jump table 0x4c3ee0: the modes whose round counts
const TENSION_FULL_PHASES := [2, 3, 10]   # FUN_001e7638's table 0x4c3fa0: the phases at the full weight, ...
const TENSION_LOW_PHASES := [5, 7, 8, 9]  # ... these at TENSION_LOW, the others at 0
const TENSION_LOW := 0.29999998211860657   # 0x3e999999 (the float's exact value: the products round toward zero)
const TENSION_STEP := 0.2749999761581421   # 0x3e8ccccc: a late battle's or a won versus match's step
const TENSION_CLOCK := 0.09999999403953552  # 0x3dcccccc: the last 20 seconds' share
const TENSION_SECONDS := 20
const F_ATTACK := 0x3b5c                  # current attack record (KH11 + 0x10 table, 0x58 bytes)
const F_CUR := 0x4254                     # running channel, other channel, their indices, mask, motion id of the script
const F_OTHER := 0x4258
const F_CUR_IX := 0x425c
const F_OTHER_IX := 0x4260
const F_CUR_MASK := 0x4264
const F_SCRIPT_ID := 0x426c
const F_LAST_CALL := 0x426e
const F_KH11 := 0x4274
const F_PACKS := 0x427c                   # clip pack per bank (motion id >> 12; 1..3 = a5/0000's pack in a bout, 4 = a5/0003's)
const F_FACING := 0x43d4
const F_POS := 0x4420
const F_INERTIA := 0x4470
const F_VEL := 0x4480
const KH11_RECORDS := 0x28
const RECORD_SIZE := 0x40
const EVENTS := 16
const EVENT_SIZE := 0x24
# globals (A10 addresses; read at + SHIFT)
const G_TICK := 0x399570                  # frames per tick (1.0 at 60 Hz)
const G_TICK2 := 0x399574
const G_PALFIX := 0x399562
const G_PHASE := 0x419d28                 # battle phase (2 = fighting)
const G_MODE := 0x419d02
const G_STAT_MODE := 0x419d20             # DAT_00419d20 (s16; B03 DAT_00419720): the stage / battle counter, which indexes the fighter's statistics (+0x470c + 140 x it)
const G_SCENE := 0x41ad08
const SCENE_SELECT := 0xb                 # ... the fighter select (query 0x0d, FUN_001e1db8)
const SPIN_STEP := 0.013888888            # turns a frame per unit of the hit's spin (`_spin`)
const SPIN_FADE := 0.98499995
const PROFILE_NONE := 3                   # G_MODE: the memory profile of game mode 0x12's scenes
const G_REPLAY := 0x419d48                 # DAT_00419d48 (s16; B03 DAT_00419748): the K.O. replay state (KoReplay), G_RESULT beside it
const G_FREEZE := 0x419e38                 # DAT_00419e38 (B03 DAT_00419838): the K.O. replay's freeze (RoundFlow.frozen)
const G_REGS := 0x423a40                  # u16[256] script registers per player slot (0x200 bytes)
const G_PADS := 0x398a90                   # the pad table (B03 0x398490): held, pressed, released, repeat of a port
const PAD_STRIDE := 0xd0                   # bytes a port (+0x22c2) in it
const G_LAST_STANCE := 0x523a30            # s32 per side: the fighter's last value 0xa that was not 0 (last_stance)
const G_NEAR := 0x523a10                   # s32 per side: nearer than 0.3 m to the tracked point (relation)
const STACK := 0x400                      # the value stack (0x42424c / 0x424258): u16 ring
const BUDGET := 200000                    # byte-code ops per script run before the run is cut (the game would hang)

var m: EeMem
var stack := PackedInt32Array()
var sp := 0
var fp := 0
var abort := 0                            # DAT_00424a78
var timed := 0                            # DAT_00423994: inside CALL_SCRIPT_TIMED
var timed_at := -1.0                      # DAT_00423998
var timed_flag := 0                       # DAT_0042399c
var now_check := 0                        # DAT_004239a0: a next motion without delay was set
var reg_base := 0                         # DAT_00424240
var packs := {}                           # clip pack address -> PackedInt32Array of clip frame counts (0 = empty)
var rng: GameRng                          # the game's generators (taus88 / MRG / MT draws of RANDOM, motion starts)
var on_effect := Callable()               # (fighter, cmd id, args) for the commands the port does not run
var on_mirror := Callable()               # (fighter, args): a command for the K.O. replay's stream (KoReplay.mirror)
var camera_eye := Vector3.ZERO            # the render context's camera position (DAT_00398a08 + 0x480): look mode 2's target
var view_eye := Callable()                # () -> Vector3: the view camera's eye (DAT_00445230 + 0x10), for the screen sides (read_pad)
var glare_switch := {}                    # fighter -> FUN_001e1c20's GlareMan switch this tick (WeaponGlare.immediate_on), for the viewer
var unknown := {}                         # "query 0x.." / "native .." -> count (logged once)
var ops := 0
var class_after_script := false
var argbuf := PackedInt32Array()          # DAT_00424a58: the natives' argument buffer (16 s16; entries past argc stay stale)
var floor_height := Callable()            # (x, z) -> the stage floor under a point (FUN_001c28d8), for query 0x1e
var point_ground := Callable()            # (fighter, point id) -> whether the point is over ground (StagePush.point_on_ground), query 0x7d2
var on_damage := Callable()               # (damage, side): the training task's FUN_002fa1e0 from the damage pool (Training.on_damage)
var trace := false                       # print every native call (tests)
var clear_floor := true                   # FUN_001b6828 at the task start (the capture check keeps the heights the game cached)


func _init(mem: EeMem = null) -> void:
	m = mem if mem else EeMem.new()
	stack.resize(STACK)
	argbuf.resize(16)
	rng = GameRng.new()


## 0x4270f0 (B03 0x426af0, the same bytes): the hit-side rows, 32 bearing buckets each (FUN_001d92c0).
const SIDE_TABLE_AT := 0x4270f0
const SIDE_TABLE := [
	[3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3, 3],
	[3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3, 3],
	[3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3],
	[3, 3, 3, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3, 3, 3, 3],
	[3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3],
	[3, 3, 3, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3, 3, 3, 3],
]


static func g(a10: int) -> int:
	return a10 + SHIFT


## A global word, 0 where the memory model has none (the viewer's globals region covers what the code reads).
func gs32(a10: int) -> int:
	return m.s32(g(a10)) if m.has(g(a10), 4) else 0


func gs16(a10: int) -> int:
	return m.s16(g(a10)) if m.has(g(a10), 2) else 0


func gs8(a10: int) -> int:
	return m.s8(g(a10)) if m.has(g(a10), 1) else 0


func gf(a10: int, fallback := 0.0) -> float:
	return m.f32(g(a10)) if m.has(g(a10), 4) else fallback


func tick() -> float:
	return gf(G_TICK, 1.0)


static var _warned := {}


func log_unknown(what: String) -> void:
	if not _warned.has(what):
		_warned[what] = true
		print("MotionVM: %s not ported" % what)
	unknown[what] = unknown.get(what, 0) + 1


static func ch(f: int, c: int) -> int:
	return f + F_CH + CH_SIZE * c


func ch_index(c: int) -> int:
	return m.s16(c)


## ================================================================================================ script machine

## sc3_motion_script_ptr (0x1b5798): the script of motion `id` (0 = none).
func script_ptr(f: int, id: int) -> int:
	var t := m.u32(f + F_KH11)
	if t == 0 or id == -1:
		return 0
	id &= 0xffffffff
	var rec := record(f, id)
	if not m.has(rec + 0x38, 4):
		return 0
	var off := m.s32(rec + 0x38)
	return 0 if off == -1 else t + off


## The motion record of `id` (KH11 chunk 0: bank base of id >> 12, + id & 0x7ff).
func record(f: int, id: int) -> int:
	var t := m.u32(f + F_KH11)
	return t + (m.u16(t + ((id & 0xf000) >> 10) + 0x18) + (id & 0x7ff)) * RECORD_SIZE + KH11_RECORDS


## sc3_mscript_start (0x1b7ac8).
func mscript_start(f: int, script: int) -> int:
	if script == 0:
		return 0
	abort = 0
	reg_base = g(G_REGS) + (m.s8(f + F_SLOT) * 0x200 if f != 0 else 0)
	return run(f, script)


func _push(v: int) -> void:
	sp = (sp - 1) & (STACK - 1)
	stack[sp] = v & 0xffff


func _pop() -> int:
	var v := EeMem.s16v(stack[sp])
	sp = (sp + 1) & (STACK - 1)
	return v


func _enter(n: int) -> void:                 # FUN_001b6ff8
	if n > 0:
		_push(fp)
		sp = (sp - n) & (STACK - 1)
		fp = sp


func _leave(n: int) -> void:                 # FUN_001b7048
	if n > 0:
		sp = (sp + n) & (STACK - 1)
		fp = _pop() & 0xffff


func _var(v: int) -> int:
	if v < 0x100:
		return m.s16(reg_base + 2 * v)
	return EeMem.s16v(stack[(fp + v - 0x100) & (STACK - 1)])


func _set_var(v: int, x: int) -> void:
	if v < 0x100:
		m.w16(reg_base + 2 * v, x)
	else:
		stack[(fp + v - 0x100) & (STACK - 1)] = x & 0xffff


static func _tdiv(a: int, b: int) -> int:
	if b == 0:
		return 0
	var q := absi(a) / absi(b)
	return q if (a < 0) == (b < 0) else -q


static func _tmod(a: int, b: int) -> int:
	return a - _tdiv(a, b) * b if b != 0 else 0


## The ops with a big-endian 16-bit immediate (bit op of the mask; none above 0x2a).
const IMM_OPS := 1 << 1 | 1 << 3 | 1 << 4 | 1 << 9 | 1 << 0xa | 1 << 0xb | 1 << 0x12 | 1 << 0x13 | 1 << 0x19 | 1 << 0x1a | \
		1 << 0x1b | 1 << 0x1c | 1 << 0x1d | 1 << 0x1e | 1 << 0x25 | 1 << 0x28 | 1 << 0x29 | 1 << 0x2a


## sc3_mscript_run (0x1b71e8): `op = byte & 0x7f`, bit 7 pushes the op's result; big-endian immediates; jumps are offsets
## from the script start.  Returns the s16 of RET_POP / ABORT_POP (0 otherwise).
func run(f: int, base: int) -> int:
	var pc := 0
	var r := 0
	var ret := 0
	var nloc := 0
	var steps := 0
	var ri := m.region_of(base)                     # the script's region: its bytes read straight (again after each native)
	var code: PackedByteArray = m.datas[ri] if ri >= 0 else PackedByteArray()
	var at: int = base - m.bases[ri] if ri >= 0 else 0
	while true:
		steps += 1
		ops += 1
		if steps > BUDGET:
			log_unknown("script 0x%x: op budget" % base)
			_leave(nloc)
			return 0
		var o := at + pc
		var near := ri >= 0 and o >= 0 and o + 3 <= code.size()
		var b := code[o] if near else m.u8(base + pc)
		var op := b & 0x7f
		var imm := 0
		if op <= 0x2a and (IMM_OPS >> op) & 1 != 0:
			imm = code[o + 1] << 8 | code[o + 2] if near else m.u8(base + pc + 1) << 8 | m.u8(base + pc + 2)
		match op:
			1:
				nloc = imm
				pc += 3
				_enter(nloc)
			2, 6:
				_leave(nloc)
				return EeMem.s16v(ret)
			3, 4, 0x2a:
				pc = imm
				r = imm
			5:
				ret = _pop()
				_leave(nloc)
				return EeMem.s16v(ret)
			7, 8:
				if op == 7:
					ret = _pop()
				abort = -1
				_leave(nloc)
				return EeMem.s16v(ret)
			9, 0xb:
				r = imm
				pc += 3
			0xa:
				r = _var(imm)
				pc += 3
			0xc, 0xd, 0xe, 0xf, 0x10, 0x14, 0x15, 0x17, 0x18, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24:
				var a := _pop()
				var bb := _pop()
				match op:
					0xc: r = bb + a
					0xd: r = bb - a
					0xe: r = bb * a
					0xf: r = _tdiv(bb, a)
					0x10: r = _tmod(bb, a)
					0x14: r = bb & a
					0x15: r = bb | a
					0x17: r = EeMem.s32v(bb << (a & 31))
					0x18: r = bb >> (a & 31)
					0x1f: r = int(bb == a)
					0x20: r = int(bb != a)
					0x21: r = int(bb < a)
					0x22: r = int(bb <= a)
					0x23: r = int(bb > a)
					0x24: r = int(bb >= a)
				pc += 1
			0x11:
				r = -_pop()
				pc += 1
			0x16:
				r = int(_pop() == 0)
				pc += 1
			0x12, 0x13:
				r = _var(imm)
				_set_var(imm, r + (1 if op == 0x12 else -1))
				pc += 3
			0x19:
				r = _pop()
				_set_var(imm, r)
				pc += 3
			0x1a, 0x1b, 0x1c, 0x1d, 0x1e:
				var a := _pop()
				var v := _var(imm)
				match op:
					0x1a: v += a
					0x1b: v -= a
					0x1c: v *= a
					0x1d: v = _tdiv(v, a)
					0x1e: v = _tmod(v, a)
				_set_var(imm, v)
				pc += 3
			0x25:
				var native := imm >> 8
				var argc := imm & 0xff
				for k in range(argc - 1, -1, -1):
					argbuf[k & 0xf] = _pop()
				r = call_native(f, native, argc, argbuf.duplicate())
				ri = m.region_of(base)
				code = m.datas[ri] if ri >= 0 else PackedByteArray()
				at = base - m.bases[ri] if ri >= 0 else 0
				if trace:
					print("    %x %s native %d %s -> %d" % [base, "P1" if f == P1 else "P2", native, argbuf.slice(0, argc), r])
				pc += 3
				if abort != 0:
					ret = r
					_leave(nloc)
					return EeMem.s16v(ret)
			0x26:
				_push(r)
				pc += 1
			0x27:
				r = _pop()
				pc += 1
			0x28, 0x29:
				var c := _pop()
				r = imm
				pc = imm if (c == 0) == (op == 0x28) else pc + 3
			_:                                   # 0, 0x2b..0x3c: no operation
				pc += 1
		if b & 0x80:
			_push(r)
	return 0


## The native table (0x4239a8).
func call_native(f: int, n: int, argc: int, a: PackedInt32Array) -> int:
	match n:
		0, 1:
			return MotionQuery.query(self, f, argc, a)
		2, 3:
			return MotionCmd.exec(self, f, argc, a)
		4, 25:
			return native_schedule(f, argc, a)
		5:
			return next_motion(f, argc, a, m.s32(f + F_CUR_IX))
		6:
			return next_motion(f, argc, a, 0)
		7:
			return next_motion(f, argc, a, 1)
		8:
			return next_motion(f, argc, a, m.s32(f + F_OTHER_IX))
		9, 10:
			return set_flag(f, a[0], 1 if n == 9 else 0, m.s32(f + F_CUR_MASK))
		12:
			return native_set_blend(f, argc, a)
		13:
			call_script(f, a)
			return 0
		21:
			return call_script_timed(f, argc, a)
		14:
			return end_motion(f, m.u32(f + F_CUR), argc, a)
		15:
			return end_motion(f, ch(f, 0), argc, a)
		16:
			return end_motion(f, ch(f, 1), argc, a)
		17:
			return end_motion(f, m.u32(f + F_OTHER), argc, a)
		20:
			return set_value(f, a[0], a[1], m.s32(f + F_CUR_MASK))
		22:
			return commit_transition(f, argc, a)
		23:
			return latch_pending(f)
		24:
			return restore_pending(f)
		26:
			clear_pending(m.u32(f + F_CUR))
			return 1
		27, 31:
			return set_reg(m.u32(f + F_CUR), a)
		28, 32:
			return set_reg(ch(f, 0), a)
		29, 33:
			return set_reg(ch(f, 1), a)
		30, 34:
			return set_reg(m.u32(f + F_OTHER), a)
		35:
			if argc == 1:                       # sc3_native_random: uniform 0 .. args[0] (taus88 float)
				return int(EeMem.f(rng.taus_float() * float(a[0] + 1) * 0.99999))
			return EeMem.s16v(rng.taus_int())
		37:                                     # FUN_001b6d88: query 8 with the arguments behind it (a stack copy)
			var q := PackedInt32Array([8])
			q.append_array(a.slice(0, argc))
			q.resize(17)
			return MotionQuery.query(self, f, argc + 1, q)
		11, 18, 19, 36:
			return 0
	log_unknown("native %d" % n)
	return 0


## FUN_001b3588: channel scratch word u16[0x54 + 2 i] = v (natives 27..34).
func set_reg(c: int, a: PackedInt32Array) -> int:
	m.w16(c + 0x54 + 2 * a[0], a[1])
	return 1


## sc3_native_call_script (0x1b3080): run motion id's script inline, the script id word set to it meanwhile.
func call_script(f: int, a: PackedInt32Array) -> void:
	var id := a[0]
	var sc := script_ptr(f, id)
	var keep := m.u16(f + F_SCRIPT_ID)
	m.w16(f + F_SCRIPT_ID, id)
	mscript_start(f, sc)
	m.w16(f + F_SCRIPT_ID, keep)


## FUN_001b30d8: CALL_SCRIPT with a time: next motions set inside go to the pending block (or keep their delay).
func call_script_timed(f: int, argc: int, a: PackedInt32Array) -> int:
	timed_at = -1.0
	timed_flag = 0
	timed = 1
	if argc > 1:
		if a[1] == -2:
			timed_flag = 1
		else:
			timed_at = time_expr(f, m.u32(f + F_CUR), a[1])
	call_script(f, a)
	timed = 0
	return 0


## sc3_native_schedule (0x1b3730): put (frame, cmd args) into the first free slot of the running channel's queue unless the
## same entry is there already.
func native_schedule(f: int, argc: int, a: PackedInt32Array) -> int:
	var n := argc - 1
	if n >= 0x11:
		return 0
	var q := m.u32(f + F_CUR) + 0x19c
	var free := 0
	for i in EVENTS:
		var e := q + EVENT_SIZE * i
		if m.s16(e) != -1 or free != 0:
			if m.s16(e) == a[0] and m.s8(e + 2) == n:
				var same := true
				for k in range(1, n + 1):
					if m.s16(e + 2 + 2 * k) != EeMem.s16v(a[k]):
						same = false
						break
				if same:
					return 0
		else:
			free = e
	if free == 0:
		return 0
	m.w16(free, a[0])
	m.w8(free + 2, n)
	m.w8(free + 3, 0)
	for k in range(1, n + 1):
		m.w16(free + 2 + 2 * k, a[k])
	return 1


## sc3_event_queue_run (0x1b3680): fire the entries whose frame the channel reached (once each).
func event_queue_run(f: int, c: int) -> void:
	for i in EVENTS:
		var e := c + 0x19c + EVENT_SIZE * i
		if m.s16(e) != -1 and m.u8(e + 3) == 0 and m.s16(e) <= int(m.f32(c + 8)):
			m.w8(e + 3, 1)
			var n := m.s8(e + 2)
			var args := PackedInt32Array()
			for k in 16:
				args.append(m.s16(e + 4 + 2 * k))
			MotionCmd.exec(self, f, n, args)


## FUN_001b3648: empty the queue.
func clear_events(c: int) -> void:
	for i in EVENTS:
		m.w16(c + 0x19c + EVENT_SIZE * i, 0xffff)


## sc3_time_expr (0x1b57e8): frame arguments < 0x6000 are frames; 0x7400 + k start + k, 0x7600 + k length + k, 0x7800 + k
## frame + k, 0x7a00 + k remaining + k, 0x7c00 + k frame + speed + k, 0x7e00 + k stun clock + k; 0x6000..0x6c00 the same
## on the other channel (+ 0x1000).
func time_expr(f: int, c: int, v: int) -> float:
	if v < 0x6000:
		return float(v)
	var i1 := v + 0x100
	var i2 := v
	if v < 0x6c01:
		i2 = v + 0x1000
		c = ch(f, 1 - m.s16(c))
		i1 = v + 0x1100
	var fr := m.f32(c + 8)
	match i1 >> 9:
		0x3a: return EeMem.f(m.f32(c + 0x14) + float(i2 - 0x7400))
		0x3b: return EeMem.f(m.f32(c + 0x10) + float(i2 - 0x7600))
		0x3c: return EeMem.f(fr + float(i2 - 0x7800))
		0x3d: return EeMem.f(m.f32(c + 0x10) - fr + float(i2 - 0x7a00))
		0x3e: return EeMem.f(fr + m.f32(c + 0x30) + float(i2 - 0x7c00))
		0x3f: return EeMem.f(m.f32(f + 0x3a48) + float(i2 - 0x7e00))
	return 0.0


## ================================================================================================ flags and values

## sc3_set_flag (0x1b3870).
func set_flag(f: int, i: int, v: int, mode: int) -> int:
	m.w8(f + F_FLAGS + i, v)
	if i == 0x15 and v == 0:
		m.w32(f + 0x20a4, 0)
	if i - 0xf >= 0 and i - 0xf < 6 or i == 0x2d or i == 0x41:
		var was := m.u8(f + 0x237e)
		var any := m.u8(f + 0x237f) | m.u8(f + 0x23b1) | m.u8(f + 0x2383) | m.u8(f + 0x239d) | m.u8(f + 0x2381) \
				| m.u8(f + 0x2384) | m.u8(f + 0x2380) | m.u8(f + 0x2382)
		set_flag(f, 0xe, any, 4)
		if any == 0 and was != 0:
			if m.s16(f + 0x2586) != 0x16:
				set_value(f, 9, 0, 4)
			m.w32(f + 0x3ad0, -1)
		return 1
	if i == 0x33 and v != 0 and m.u8(f + 0x2399) == 0:
		m.w32(f + 0x437c, m.u32(f + 0x418))
		return 1
	if i == 0x32 and v == 0:
		set_flag(f, 0x29, 0, 4)
		set_flag(f, 0x3b, 0, 4)
	return 1


## sc3_set_value (0x1b3cd8).
func set_value(f: int, i: int, v: int, mode: int) -> int:
	if i == 9:
		if m.s16(f + 0x2586) != 0x16 or v != 0 or mode != 2:
			m.w16(f + F_VALUES + 2 * i, v)
	elif i == 10:
		m.w16(f + 0x2598, m.u16(f + 0x2588))
		m.w16(f + F_VALUES + 2 * i, v)
	else:
		m.w16(f + F_VALUES + 2 * i, v)
	return 1


## sc3_set_opp_flag (0x1b39d0): flag i of the opponent, deferred to the next FUN_001b3a28 (WorldStep.opp_flags): the
## world step's head or the feet task at the frame's end (WorldStep.feet_flags).
func set_opp_flag(f: int, i: int, v: int) -> void:
	var o := m.u32(f + F_OPP)
	m.w8(o + 0x24c8 + i, 1)
	m.w8(o + 0x251e + i, v)


## FUN_001a4a40: an angle in turns wrapped to -0.5 .. 0.5.
static func wrap_turn(x: float) -> float:
	var v := fmod(x, 1.0)
	if x > 0.0:
		return v - 1.0 if v > 0.5 else v
	return v + 1.0 if v < -0.5 else v


## sc3_set_blend_channel (0x1b3d68) / sc3_apply_blend_channels (0x1b3da0).
func set_blend_channel(f: int, value: float, rate: float, i: int) -> int:
	var b := f + 4 * i
	m.wf(b + 0x2634, rate)
	if rate >= 0.0:
		m.wf(b + 0x266c, value)
	else:
		m.wf(b + F_BLEND, value)
	return 1


func apply_blend_channels(f: int) -> void:
	for i in 14:
		var b := f + 4 * i
		var rate := m.f32(b + 0x2634)
		if rate >= 0.0:
			var v := m.f32(b + F_BLEND)
			m.wf(b + F_BLEND, _ease(v, m.f32(b + 0x266c), rate))


## sc3_native_set_blend (0x1b3df8): SET_BLEND(channel, value(half / 100) [, rate(half / 100, clamped 0..1)]).
func native_set_blend(f: int, argc: int, a: PackedInt32Array) -> int:
	var rate := -1.0
	if not (argc < 3 and argc >= 0):
		rate = clampf(EeMem.f(EeMem.half(a[2]) / 100.0), 0.0, 1.0)
	return set_blend_channel(f, EeMem.f(EeMem.half(a[1]) / 100.0), rate, a[0])


## FUN_001b3b68: at a motion start, the record's set / clear masks (+0x20 / +0x28 into channel +0x3f0 / +0x3f8) go into the
## restore mask +0x3e8 and set / clear their flags; FUN_001b3c50 puts the snapshot +0x3e0 back when the motion ends.  The
## snapshot is meant to hold all 64 flags, but its loop stores each flag's `(s32)(flag << (i & 31))` over the last one instead of
## or-ing it in, so only flag 0x3f's is left: 0, or bits 31 .. 63 [C machine code, B03 0x1b3c0c / 0x1b3c1c; C capture:
## shake_slams1.json, 0 on 12,491 of 12,616 channels, 0xffffffff80000000 on the others].  The motion's end so takes the touched
## flags off, whatever they were before, and the ground pass's test of the snapshot's bit 4 (GroundPass.ground) never holds.
func apply_record_flags(f: int, c: int) -> void:
	if not channel_live(c):
		return
	var setm := m.u64(c + 0x3f0)
	var clr := m.u64(c + 0x3f8)
	m.w64(c + CH_RESTORE, setm | clr)
	var snap := 0
	for i in 64:
		if i == SNAPSHOT_FLAG:
			snap = -(1 << 31) if m.u8(f + F_FLAGS + i) & 1 else 0
		if (setm >> i) & 1:
			set_flag(f, i, 1, 3)
		if (clr >> i) & 1:
			set_flag(f, i, 0, 3)
	m.w64(c + CH_SNAPSHOT, snap)


func restore_record_flags(f: int, c: int) -> void:
	if not channel_live(c):
		return
	var snap := m.u64(c + CH_SNAPSHOT)
	var mask := m.u64(c + CH_RESTORE)
	for i in 64:
		if (mask >> i) & 1:
			m.w8(f + F_FLAGS + i, (snap >> i) & 1)


## FUN_001b54a8: a channel / player is live when it is set and its motion / clip id is not -1.
func channel_live(c: int) -> bool:
	return c != 0 and m.s16(c + 2) != -1


## ================================================================================================ channels

## FUN_001b3f18 (sc3_fighter_spawn): the two channels, their players (0, 1 / 2, 3) and empty queues.
func init_channels(f: int) -> void:
	for c in 2:
		var cb := ch(f, c)
		m.w16(cb, c)
		m.w32(cb + 0x88, f + F_PLAYERS + PL_SIZE * 2 * c)
		m.w16(f + F_PLAYERS + PL_SIZE * 2 * c, 2 * c)
		m.w32(cb + 0x8c, f + F_PLAYERS + PL_SIZE * (2 * c + 1))
		m.w16(f + F_PLAYERS + PL_SIZE * (2 * c + 1), 2 * c + 1)
		reset_channel(cb)
		clear_events(cb)
	m.w16(f + 0xaf6, 0xffff)
	m.w16(f + 0x996, 1)
	m.w16(f + 0xae2, 0xffff)
	m.w16(f + 0x8e6, 0)
	m.w16(f + 0x836, 0)
	m.w16(f + 0xa46, 1)


## FUN_001b4020.
func reset_channel(c: int) -> void:
	var pa := m.u32(c + 0x88)
	m.w16(c + 0x28, 0)
	m.w16(c + 0x26, 0)
	m.w16(c + 0x84, 0xffff)
	m.w16(c + 0x74, 0xffff)
	m.w16(c + 0x64, 0xffff)
	m.w16(c + 0x52, 0xffff)
	m.w16(c + 2, 0xffff)
	m.w32(c + 0x2c, 0)
	m.w16(c + 0x78, 0)
	m.w16(c + 0x68, 0)
	m.w32(c + 0x400, 0)
	if pa != 0:
		m.w16(m.u32(c + 0x8c) + 2, 0xffff)
		m.w16(pa + 2, 0xffff)


## FUN_001b3190 / FUN_001b46f8.
func clear_pending(c: int) -> void:
	m.w16(c + 0x68, 0)
	m.w16(c + 0x64, 0xffff)


func clear_next(c: int) -> void:
	m.w16(c + 0x54, 0xffff)
	m.w16(c + 0x52, 0xffff)
	m.w16(c + 0x58, 0xffff)
	m.w16(c + 0x56, 0xffff)


## Natives 23 / 24 (0x1b3350 / 0x1b3390): latch the pending block (+0x64..+0x70) into +0x74..+0x7c and back; the restore
## writes +0x6c into +0x7c again (the game's code, the blend is not restored).
func latch_pending(f: int) -> int:
	var c := m.u32(f + F_CUR)
	if m.s16(c + 0x64) == -1:
		return 0
	m.w16(c + 0x74, m.u16(c + 0x64))
	m.wf(c + 0x7c, m.f32(c + 0x6c))
	m.w16(c + 0x78, m.u16(c + 0x68))
	m.w16(c + 0x76, m.u16(c + 0x66))
	return 1


func restore_pending(f: int) -> int:
	var c := m.u32(f + F_CUR)
	if m.s16(c + 0x74) == -1:
		return 0
	m.w16(c + 0x64, m.u16(c + 0x74))
	m.wf(c + 0x7c, m.f32(c + 0x6c))
	m.w16(c + 0x68, m.u16(c + 0x78))
	m.w16(c + 0x66, m.u16(c + 0x76))
	return 1


func _set_context(f: int, c: int) -> void:
	var ix := m.s16(c)
	m.w32(f + F_CUR, c)
	m.w32(f + F_CUR_IX, ix)
	m.w32(f + F_CUR_MASK, 1 << (ix & 31))
	m.w16(f + F_SCRIPT_ID, m.u16(c + 2))
	m.w32(f + F_OTHER_IX, 1 - ix)
	m.w32(f + F_OTHER, ch(f, 1 - ix))


func _save_context(f: int) -> Array:
	return [m.u32(f + F_CUR), m.u32(f + F_OTHER), m.u32(f + F_CUR_IX), m.u32(f + F_OTHER_IX), m.u32(f + F_CUR_MASK),
			m.u16(f + F_SCRIPT_ID)]


func _restore_context(f: int, s: Array) -> void:
	m.w32(f + F_CUR, s[0])
	m.w32(f + F_OTHER, s[1])
	m.w32(f + F_CUR_IX, s[2])
	m.w32(f + F_OTHER_IX, s[3])
	m.w32(f + F_CUR_MASK, s[4])
	m.w16(f + F_SCRIPT_ID, s[5])


## sc3_native_next_motion (0x1b2de8): NEXT_MOTION(id [, blend [, delay]]) for channel `cix` (natives 5..8).
func next_motion(f: int, argc: int, a: PackedInt32Array, cix: int) -> int:
	var c := ch(f, cix)
	var cur := m.u32(f + F_CUR)
	var id := 0
	var blend := 0.0
	var delay := 0.0
	if argc == 3:
		delay = time_expr(f, c, a[2])
		if int(delay) <= int(m.f32(cur + 8)):
			delay = 0.0
	if argc == 2 or argc == 3:
		blend = time_expr(f, c, a[1])
	if argc >= 1 and argc <= 3:
		id = a[0]
	if timed != 0:
		if timed_at >= 0.0:
			delay = timed_at
			if int(timed_at) <= int(m.f32(cur + 8)):
				delay = 0.0
		if timed_at < 0.0:
			m.w16(cur + 0x64, id)
			m.w16(cur + 0x66, cix)
			m.wf(cur + 0x6c, blend)
			m.wf(cur + 0x70, timed_at)
			m.w16(cur + 0x68, timed_flag)
			return 1
	if delay == 0.0:
		now_check = 1
	m.w16(c + 0x52, id)
	m.wf(c + 0x60, delay)
	m.wf(c + 0x5c, blend)
	m.w16(c + 0x4e, m.u16(cur))
	return 1


## sc3_native_commit_transition (0x1b31c0): start the pending motion unless a round result is pending.  Mode 2 under a throw
## (flag 0x238c) first adds the base turn of the clip pose layer 2 plays (FUN_001c3318 on +0x1aa0: header +0x10 & 0xf000 / 65536)
## to the bearing +0x3b34, the amount FUN_001d92c0 takes off again every frame.
func commit_transition(f: int, argc: int, a: PackedInt32Array) -> int:
	var c := m.u32(f + F_CUR)
	var id := m.s16(c + 0x64)
	if id == -1:
		return 0
	if m.s32(f + 0x39d8) != 0:
		clear_pending(c)
		return 0
	var mode := a[0] if argc != 0 else 0
	var target := m.s16(c + 0x66)
	if mode == 2:
		if m.u8(f + 0x238c) != 0:                 # under a throw the bearing gains the throw clip's base turn (pose layer 2)
			var lb := f + F_LAYERS + PL_SIZE * 2
			var base: float = root_base.call(m.u32(lb), m.s32(lb + 4)) if root_base.is_valid() else 0.0
			m.wf(f + 0x3b34, EeMem.f(m.f32(f + 0x3b34) + base))
		if m.s16(c) == target:
			motion_start(m.f32(c + 0x6c), f, m.s16(c), id, -1, -1, 0, 0)
			clear_pending(c)
		else:
			motion_start(m.f32(c + 0x6c), f, target, id, -1, -1, 0, 0)
			end_channel(f, c)
	else:
		motion_start(m.f32(c + 0x6c), f, target, id, -1, -1, 0, 0)
		clear_pending(c)
	m.w32(ch(f, m.s16(c + 0x66)) + 0x2c, 1)
	return 1


## FUN_001b3458: END_MOTION [frame] (natives 14..17): at once, or at the frame through the next-motion marker -3.
func end_motion(f: int, c: int, argc: int, a: PackedInt32Array) -> int:
	if argc > 0 and a[0] > 0:
		if a[0] <= int(m.f32(c + 8)):
			end_channel(f, c)
			return 1
		next_motion(f, 3, PackedInt32Array([-3, 0, a[0]]), m.s16(c))
		return 1
	end_channel(f, c)
	return 1


## FUN_001b33d0: end the channel's motion (its end script, its record flags back, the channel cleared, scripts aborted).
func end_channel(f: int, c: int) -> void:
	if (m.u32(f + F_ATTACK) != 0 or m.u32(f + 0x3b60) != 0) and m.u32(f + 0x3b64) == c:
		attack_end(f)
	clear_events(c)
	end_script(f, c)
	restore_record_flags(f, c)
	reset_channel(c)
	abort = -1


## FUN_001b45d8: the ending motion's script once more with channel +0x28 = 1 (query 84).
func end_script(f: int, c: int) -> void:
	if not channel_live(c) or m.s16(c + 0x26) != 0:
		return
	var keep := _save_context(f)
	_set_context(f, c)
	var sc := script_ptr(f, m.s16(c + 2))
	m.w16(c + 0x48, 0)
	m.w16(c + 0x28, 1)
	mscript_start(f, sc)
	m.w16(c + 0x28, 0)
	_restore_context(f, keep)


## FUN_0037b0d8 (B03 0x37ab18): the attack ends.  FUN_001b6550: an opponent in state 5 with value 0xc gets value 9 = 0; the
## flags 0x22 / 0x39 / 0x23 off; an attack that hit (+0x3b68) stays pending for the opponent's contact pass (+0x3c08 / +0x3c0c /
## +0x3c10 = +0x3b68 / +0x3b5c / +0x3b60, which the world step hands it, WorldStep.attack_records); +0x3c04 = 1 (the battle
## update's settle drops it).
func attack_end(f: int) -> void:
	var o := m.u32(f + F_OPP)
	if m.s16(o + F_RES_ID) == 5 and m.s16(o + 0x2586) == 0xc:
		set_value(o, 9, 0, 4)
	set_flag(f, 0x22, 0, 4)
	set_flag(f, 0x39, 0, 4)
	set_flag(f, 0x23, 0, 4)
	if m.s32(f + 0x3b68) != 0:
		m.w32(f + 0x3c08, m.u32(f + 0x3b68))
		m.w32(f + 0x3c0c, m.u32(f + F_ATTACK))
		m.w32(f + 0x3c10, m.u32(f + 0x3b60))
	m.w32(f + 0x3c04, 1)


## The fighters' part of sc3_scene08_update_battle (0x1a73b8, after both fighters' tasks): the attack state settles
## (FUN_001b66d8) and, unless the fighter is paused (+0x22c4), the attack's window (FUN_001b5ed0).
func battle_update() -> void:
	for f in [P1, P2]:
		if m.has(f + 0x3c04, 4):
			settle_attack(f)
	for f in [P1, P2]:
		if m.has(f + 0x22c4) and m.u8(f + 0x22c4) == 0:
			attack_window(f)


## FUN_001b66d8: +0x3c04 = 1 drops the attack (FUN_001b6598), 2 (a new attack) clears flags 0x22 / 0x39 / 0x23.
func settle_attack(f: int) -> void:
	match m.s32(f + 0x3c04):
		1:
			no_attack(f)
			m.w32(f + 0x3c04, 0)
		2:
			set_flag(f, 0x22, 0, 4)
			set_flag(f, 0x39, 0, 4)
			set_flag(f, 0x23, 0, 4)
			for a in [0x3c08, 0x3c04, 0x3c0c, 0x3c10]:
				m.w32(f + a, 0)


## FUN_001b5ed0: the attack's phase (value 2: 1 before the active window +0x36..+0x38, 2 in it (flag 0x21), 3 after (flag 0x23);
## none under flags 0x22 / 0x39) by the frame of its channel (+0x3b64), then the guard-impact contact windows +0x3b82..+0x3bb8
## from its level word +0x4e (4 groups of 16 levels, windows from the table at DAT_0041a664 + 0x338 / 0x3b8 / 0x438 / 0x4b8,
## widened by the character flags **(+0x26ec) 0x8 / 0x10 / 0x20 / 0x40).  The damage pool of the window's opening is hit
## logic (on_effect -3, Bout); its passing counts in the statistics.
func attack_window(f: int) -> void:
	var a := m.u32(f + F_ATTACK)
	var c := m.u32(f + 0x3b64)
	if m.u8(f + 0x238b) == 0:
		set_value(f, 2, 0, 4)
		hit_level(f)
	else:
		var was21 := m.u8(f + 0x2391)
		var was23 := m.u8(f + 0x2393)
		set_flag(f, 0x21, 0, 4)
		set_flag(f, 0x23, 0, 4)
		if a != 0:
			var fr := int(m.f32(c + 8))
			if fr < m.s16(a + 0x36):
				set_value(f, 2, 1, 4)
			elif fr <= m.s16(a + 0x38) or m.f32(c + 0xc) < float(m.s16(a + 0x36)):
				set_flag(f, 0x21, 1, 4)
				set_value(f, 2, 2, 4)
			else:
				set_flag(f, 0x23, 1, 4)
				set_value(f, 2, 3, 4)
			if m.u8(f + 0x2392) != 0 or m.u8(f + 0x23a9) != 0:
				set_flag(f, 0x21, 0, 4)
				set_flag(f, 0x23, 0, 4)
			if was21 == 0 and m.u8(f + 0x2391) != 0 and on_effect.is_valid():
				on_effect.call(f, -3, PackedInt32Array([a]))   # FUN_001e8190 + the damage pool: the window opens
			if was23 == 0 and m.u8(f + 0x2393) != 0:
				BattleStats.passed(self, f)
	for k in range(0x3b82, 0x3bb6, 2):
		m.w16(f + k, 0xffff)
	m.w16(f + 0x3bb6, 0)
	m.w16(f + 0x3bb8, 0)
	if a == 0 or m.s16(a + 0x4e) == -1:
		return
	var lvl := m.u16(a + 0x4e)
	var idx := lvl & 0x7ff
	var guarded := m.u8(f + 0x2392) != 0 or m.u8(f + 0x23a9) != 0
	var cf := m.u32(m.u32(f + 0x26ec)) if m.has(m.u32(f + 0x26ec), 4) else 0
	var fr := int(m.f32(c + 8))
	var tbl := gs32(0x41a664)
	m.w16(f + 0x3bb6, lvl >> 14)
	m.w16(f + 0x3bb8, (lvl & 0x3800) >> 11)
	var group := idx >> 4
	if group > 3:
		return
	var i := idx & 0xf
	var lo_adj := 0
	var hi_adj := 0
	if group == 0 or group == 2:
		if cf & 0x20:
			lo_adj = -4
			hi_adj = 2
		if cf & 0x40:
			lo_adj += 2
			hi_adj -= 2
	else:
		if cf & 8:
			lo_adj = -4
		if cf & 0x10:
			lo_adj += 3
			hi_adj = -3
	var row: int = tbl + i * 8 + [0x338, 0x3b8, 0x438, 0x4b8][group]
	var lo := mini(0, lo_adj + (m.s16(row) if m.has(row, 4) else 0))
	var hi := maxi(0, hi_adj + (m.s16(row + 2) if m.has(row, 4) else 0))
	var v := i
	if i != 0:
		v = mini(15, (i + m.u16(f + 0x3a7c)) & 0xffff)
	var start := m.s16(a + 0x36)
	var end := m.s16(a + 0x38)
	var at: Array = [[0x3b82, 0x3b8a, -1, 0x3b92, [0x3b9a, 0x3baa, 0x3ba2]], [0x3b84, 0x3b8c, 0x3bb2, 0x3b94, [0x3bac, 0x3ba4, 0x3b9c]],
			[0x3b86, 0x3b8e, -1, 0x3b96, [0x3b9e, 0x3bae, 0x3ba6]], [0x3b88, 0x3b90, 0x3bb4, 0x3b98, [0x3bb0, 0x3ba8, 0x3ba0]]][group]
	m.w16(f + at[0], idx if group == 0 else i)
	m.w16(f + at[1], v)
	if not guarded:
		if at[2] != -1:
			m.w16(f + at[2], v)
		if start + lo <= fr and fr <= start + hi:
			m.w16(f + at[3], v)
		if start <= fr and fr <= end:
			for w in at[4]:
				m.w16(f + w, v)


## FUN_00210918: the hit level +0x3b80 of the attack (+0x4e & ~0x4000 plus the guard bonus +0x3a7c, 15 / 31 at most) with
## bit 0x4000 when the level has it or +0x3a74 says so, unless channel 1 plays no bank-1 motion and flag 0x1b is off.
func hit_level(f: int) -> void:
	var a := m.u32(f + F_ATTACK)
	var lvl := -1
	if a != 0 and m.s16(a + 0x4e) != -1 and m.u8(f + 0x2392) == 0 and m.u8(f + 0x23a9) == 0:
		lvl = m.s16(a + 0x4e)
	if lvl == -1:
		lvl = 0
	var hi := lvl & 0x4000 != 0 or m.s32(f + 0x3a74) != 0
	var cap := 0x1f if (lvl & ~0x4000) > 0xf else 0xf
	if ((m.s16(f + 0x412) & 0xf000) >> 12) != 1 and m.u8(f + 0x238b) == 0:
		hi = false
	var v := mini(cap, EeMem.s16v((lvl & ~0x4000) + m.u16(f + 0x3a7c)))
	m.w16(f + 0x3b80, v | (0x4000 if hi else 0))


## FUN_001e8ac8 (B03 FUN_001e85e0): the ability state back to its start (the hit level bonus, the guard window count, the
## damage factor, the stun value); `keep` skips it when the ability word has bits 0x7fe00.
func ability_reset(f: int, keep: bool) -> void:
	if not keep or m.u32(m.u32(f + 0x26ec)) & 0x7fe00 == 0:
		m.w32(f + 0x3a74, 0)
		m.w32(f + 0x3a7c, 0)
		m.w16(f + 0x3a80, 0)
		m.wf(f + 0x3a88, 1.0)
		m.w32(f + 0x3a78, 1)
		set_value(f, 0x13, 0, 4)


## FUN_001e8b30 (B03 FUN_001e8648; every motion start with an attack, docs/09 3.1 "Uses" (1)): the attack's values by the stun
## state, value 0x13 (u16 +0x259a): 4: the hit level bonus +0x3a7c 7, the count +0x3a78 2, the damage factor +0x3a88 1.1
## (STUN_FACTOR: the immediate 0x3f8ccccc, one ulp below the float nearest 1.1),
## +0x3a74 = (+0x3bb6 > 0) and +0x3a80 = (not +0x3a74 and +0x3bb8 > 0); 5: 5, 1, 1.1 with "> 1"; 6: 5, 1, 1.1, both 0; any
## other value: 0, 1, 1.0, both 0.
func attack_setup(f: int) -> void:
	var v := m.u16(f + 0x259a)
	var count := 1
	var bonus := 0
	var factor := 1.0
	var lim := -1                                   # the window counters' bound (none: +0x3a74 / +0x3a80 stay 0)
	if v == 4:
		count = 2
		bonus = 7
		factor = STUN_FACTOR
		lim = 0
	elif v == 5 or v == 6:
		bonus = 5
		factor = STUN_FACTOR
		lim = 1 if v == 5 else -1
	var hi := 0
	var guard := 0
	if lim >= 0:
		hi = int(m.s16(f + 0x3bb6) > lim)
		if hi == 0:
			guard = int(m.s16(f + 0x3bb8) > lim)
	m.w16(f + 0x3a80, guard)
	m.w32(f + 0x3a74, hi)
	m.w32(f + 0x3a78, count)
	m.w32(f + 0x3a7c, bonus)
	m.wf(f + 0x3a88, factor)


## Battle rule `id` on the fighter's own side (BattleRules.on; the port called the rules training options before 2026-11-22).
func rule_on(f: int, id: int) -> bool:
	return BattleRules.on(self, m.s8(f + F_SLOT), id)


## FUN_001e8910 (B03 FUN_001e8428), the 1ST task's stun gauge: +0x26cc counts down by the frame step and +0x26bc follows it,
## unless an attack runs free (flag 0x238b on; 0x238c, 0x2393 off; byte +0x2493 >= 0), which skips both the follow and the
## expiry; +0x3a84 = +0x26bc / +0x26c8 (the stun factor of the damage; +0x26c8 is the gauge BEGIN_STUN started with, 0 in a fresh
## fighter: factor 0; after BEGIN_STUN at another level the idle gauge is -1 / -1 and the factor 1.0, as the game computes it);
## the counter running out while +0x26bc is above 0 ends the stun (ability reset, hit level).  While the stun level +0x259a is
## 1..3 the ability bits 0x80 / 0x100 give the life back / take it.
func stun_gauge(f: int) -> void:
	var gauge := m.f32(f + 0x26cc)
	if gauge > 0.0:
		m.wf(f + 0x26cc, maxf(EeMem.f(gauge - gf(0x399570, 1.0)), 0.0))
	var start: float                                         # +0x26c8 while the attack runs free, else +0x26bc
	if m.u8(f + 0x238b) != 0 and m.u8(f + 0x238c) == 0 and m.u8(f + 0x2393) == 0 and m.s8(f + 0x2493) >= 0:
		start = m.f32(f + 0x26c8)
	else:
		start = m.f32(f + 0x26bc)
		gauge = m.f32(f + 0x26cc)
		if start > 0.0 and gauge <= 0.0:
			ability_reset(f, false)
			hit_level(f)
		m.wf(f + 0x26bc, gauge)
		start = m.f32(f + 0x26c8)
	if start == 0.0:
		m.wf(f + 0x3a84, 0.0)
	else:
		var r := EeMem.f(m.f32(f + 0x26bc) / start)
		m.wf(f + 0x3a84, r if r >= 0.0 else 0.0)
	var level := m.u16(f + 0x259a)
	if level == 0 or level >= 4:
		return
	var ab := m.u32(m.u32(f + 0x26ec))
	if ab & 0x80 != 0:
		_stun_life(f, EeMem.f(m.f32(f + 0x3a04) * EeMem.f(0.39999998)), 0x40)
		ab = m.u32(m.u32(f + 0x26ec))
	if ab & 0x100 != 0:
		_stun_life(f, EeMem.f(m.f32(f + 0x3a04) * EeMem.f(-0.19999999)), 0x10)


## The life +d at most 240, bit `bit` of the life display +0x3a1c when it changed.
func _stun_life(f: int, d: float, bit: int) -> void:
	m.wf(f + 0x3a0c, minf(EeMem.f(m.f32(f + 0x3a0c) + d), 240.0))
	if d != 0.0:
		m.w32(f + 0x3a1c, m.u32(f + 0x3a1c) | bit)


## FUN_001b9448: every hit shape (owner +0x210 list) is active where its layer's bit of `mask` is set.
func hit_shapes(f: int, mask: int) -> void:
	var s := m.u32(f + 0x3df0 + 0x210)
	while s != 0 and m.has(s, 0x10):
		m.w16(s + 0xc, (mask >> m.u8(s + 0xf)) & 1)
		s = m.u32(s + 0x10)


## FUN_001b92f8: the body shapes (owner list +0x200) of one layer on / off (layers under the owner's count +0x208).
func body_layer(f: int, layer: int, on: bool) -> void:
	if layer >= m.s32(f + 0x3df0 + 0x208):
		return
	var s := m.u32(f + 0x3df0 + 0x200)
	while s != 0 and m.has(s, 0x10):
		if m.u8(s + 0xf) == layer:
			m.w16(s + 0xc, int(on))
		s = m.u32(s + 0x10)


## FUN_001b93f0: the hit shapes of one layer on / off (layers under the owner's count +0x20c).
func hit_layer(f: int, layer: int, on: bool) -> void:
	if layer >= m.s32(f + 0x3df0 + 0x20c):
		return
	var s := m.u32(f + 0x3df0 + 0x210)
	while s != 0 and m.has(s, 0x10):
		if m.u8(s + 0xf) == layer:
			m.w16(s + 0xc, int(on))
		s = m.u32(s + 0x10)


## The hit shapes' layers of a fighter without an attack: 0xfffd (the body but layer 1; 0x6f0c0 with battle rule 0xc
## while DAT_00419d0a).  Only in a running battle (DAT_00419d10) and state 5 (+0x5354) are they switched.
func hit_idle_mask(f: int) -> int:
	if gs16(0x419d0a) != 0 and rule_on(f, 0xc):
		return 0x6f0c0
	return 0xfffd


func hit_live(f: int) -> bool:
	return gs16(RoundFlow.G_WORLD) != 0 and m.s32(f + 0x5354) == 5


## FUN_001e9038 (sc3_fighter_task_1st, before the pose): layer 0x14's hit shapes follow flag 0x23ad (not with 0x238b): on, the
## blend channel 8's ramp +0x2624 rises by 0.001 to 0.05 while layer 0x14 hits (owner mask of layer 20 & 0xfffd), else falls
## to -0.01, +0x2620 accumulates it within 0 .. 1 into player 1's +0xe / +0x10 / +0x18; off, channels 9 / 10 clear.
func hit_layer_ramp(f: int) -> void:
	if gs16(RoundFlow.G_WORLD) == 0 or m.u8(f + 0x22c4) != 0 or m.s32(f + 0x5354) != 5:
		return
	if m.u8(f + 0x238b) != 0 or m.u8(f + 0x23ad) == 0:
		if m.u8(f + 0x238b) == 0:
			hit_layer(f, 0x14, false)
		set_blend_channel(f, 0.0, -1.0, 9)
		set_blend_channel(f, 0.0, -1.0, 10)
		return
	var r := m.f32(f + 0x2624)
	if m.u64(f + 0x3e90) & 0xfffd == 0:
		r = maxf(StageAnim.fpu_add(r, -0.00099999993), -0.0099999998)
	else:
		r = minf(StageAnim.fpu_add(r, 0.00099999993), 0.049999997)
	m.wf(f + 0x2624, r)
	var v := clampf(StageAnim.fpu_add(m.f32(f + 0x2620), r), 0.0, 1.0)
	m.wf(f + 0x2620, v)
	m.w16(f + 0x8de, 0xc)
	m.wf(f + 0x8e0, v)
	m.w16(f + 0x8e8, 1)
	hit_layer(f, 0x14, true)


## FUN_001b6598: no attack (flags 0x1b 0x22 0x39 0x23 0x21 off, class / record cleared).
func no_attack(f: int) -> void:
	for i in [0x1b, 0x22, 0x39, 0x23, 0x21]:
		set_flag(f, i, 0, 4)
	m.w32(f + 0x3b68, 0)
	m.w32(f + 0x3b6c, 0)
	m.w32(f + 0x3b74, -1)
	m.w32(f + 0x3b70, -1)
	m.w32(f + F_ATTACK, 0)
	m.w32(f + 0x3b60, 0)
	var o := m.u32(f + F_OPP)
	if m.s16(o + F_RES_ID) == 5 and m.s16(o + 0x2586) == 0xc:
		set_value(o, 9, 0, 4)
	m.w32(f + 0x3c10, 0)
	m.w32(f + 0x3c08, 0)
	m.w32(f + 0x3c0c, 0)
	if hit_live(f):
		hit_shapes(f, hit_idle_mask(f))
		hit_layer(f, 0x13, false)


## FUN_001b55b8 / FUN_001b5650: channel speed ramp over `frames` / exponential approach with `factor`.
func channel_speed(f: int, cix: int, speed: float, frames: int) -> void:
	var c := ch(f, cix)
	if not channel_live(c):
		return
	if frames < 1:
		m.wf(c + 0x34, speed)
		m.wf(c + 0x30, speed)
		m.wf(c + 0x40, 0.0)
	else:
		m.wf(c + 0x34, speed)
		m.wf(c + 0x40, float(frames))
		m.wf(c + 0x38, EeMem.div(StageAnim.fpu_add(speed, -m.f32(c + 0x30)), float(frames)))
	m.wf(c + 0x3c, 0.0)


func channel_ease(f: int, cix: int, speed: float, factor: float) -> void:
	var c := ch(f, cix)
	if channel_live(c):
		m.wf(c + 0x34, speed)
		m.wf(c + 0x3c, factor)
		m.wf(c + 0x40, 0.0)


## FUN_001b56b8 / FUN_001b5738: the same for clip player p.
func player_speed(f: int, p: int, speed: float, frames: int) -> void:
	var pl := f + F_PLAYERS + PL_SIZE * p
	if not channel_live(pl):
		return
	if frames < 1:
		m.wf(pl + 0x44, speed)
		m.wf(pl + 0x40, speed)
		m.wf(pl + 0x50, 0.0)
	else:
		m.wf(pl + 0x44, speed)
		m.wf(pl + 0x50, float(frames))
		m.wf(pl + 0x48, EeMem.div(StageAnim.fpu_add(speed, -m.f32(pl + 0x40)), float(frames)))
	m.wf(pl + 0x4c, 0.0)


func player_ease(f: int, p: int, speed: float, factor: float) -> void:
	var pl := f + F_PLAYERS + PL_SIZE * p
	if channel_live(pl):
		m.wf(pl + 0x44, speed)
		m.wf(pl + 0x4c, factor)
		m.wf(pl + 0x50, 0.0)


## Clip frames of `clip` (bank nibble << 12 | index) through the fighter's pack table (FUN_001c3340: the clip header's u16).
func clip_frames(f: int, clip: int) -> int:
	var pk := m.u32(f + F_PACKS + ((clip & 0xf000) >> 10))
	var fr: PackedInt32Array = packs.get(pk, PackedInt32Array())
	var i := next_clip(fr, clip & 0x7ff)
	return fr[i] if i < fr.size() else 0


## The slot whose data clip `i` of a pack reads (B03 FUN_001c3318: the pack's offset, no size check): an empty slot's offset is
## the next clip's, so it reads the first non-empty slot after it (`frames` 0 = empty: every stored clip has 1 .. 1751 frames).
## Past the list stays past (the caller's clip 0 or nothing); no shipped pack ends on an empty slot.
static func next_clip(frames: PackedInt32Array, i: int) -> int:
	while i < frames.size() and frames[i] == 0:
		i += 1
	return i


## FUN_001b5b40: pose layer `l` samples `clip` from time `t` (the pack of its bank, index & 0x7ff; out of range -> 0).
func layer_clip(f: int, l: int, clip: int, t: float, reset: bool) -> void:
	var lb := f + F_LAYERS + PL_SIZE * l
	m.w32(lb + 4, 0 if clip == -1 else clip & 0x7ff)
	var pk := m.u32(f + F_PACKS + ((clip & 0xf000) >> 10))
	m.wf(lb + 8, t)
	m.w32(lb, pk)
	var n: PackedInt32Array = packs.get(pk, PackedInt32Array())
	if n.size() <= m.s32(lb + 4):
		m.w32(lb + 4, 0)
	if reset:
		m.w32(lb + 0x94, 0)


## FUN_001b5908: a clip on player `pl` (the record's clip A / B, or START_SUB_CLIP): its window, speed, weight and the
## per-slot weights of its profile (FUN_001b5c28), root mode (pose layer +0xa0..+0xa8: 1 none, 2 y only, 3 x z only).
func player_clip(weight: float, speed: float, first: float, last: float, t: float, f: int, pl: int, clip: int, profile: int,
		flags: int) -> bool:
	m.w16(pl + 2, clip)
	if clip == -1:
		return false
	var l := m.s16(pl)
	var lb := f + F_LAYERS + PL_SIZE * l
	layer_clip(f, l, clip, first, true)
	var frames := float(clip_frames(f, clip))
	m.wf(pl + 0x24, frames)
	m.wf(pl + 0x2c, minf(frames, last) if last > 0.0 else frames)
	if first == 0.0:
		m.w16(pl + 0x28, 0)
		m.w16(pl + 0x2a, 0)
	else:
		m.wf(pl + 0x28, first)
	m.wf(pl + 0x30, StageAnim.fpu_add(m.f32(pl + 0x2c), -maxf(m.f32(pl + 0x28), 0.0)))
	player_speed(f, l, speed, 0)
	m.w16(pl + 0xe, profile)
	m.wf(pl + 0x10, weight)
	m.w16(pl + 0x18, 0)
	m.wf(pl + 0x20, StageAnim.fpu_add(m.f32(pl + 0x28), StageAnim.chop(EeMem.f(t) * EeMem.f(speed))))
	slot_weights(f, l, weight, profile)
	var mode := flags & 0xf
	m.w16(pl + 0xc, mode)
	var axes := [1.0, 1.0, 1.0]
	match mode:
		1: axes = [0.0, 0.0, 0.0]
		2: axes = [0.0, 1.0, 0.0]
		3: axes = [1.0, 0.0, 1.0]
	for k in 3:
		m.wf(lb + 0xa0 + 4 * k, axes[k])
	m.w16(pl + 0x14, 1 if flags & 0x80 else 0)
	m.w16(pl + 0xa, 0)
	m.w16(pl + 0x92, 0)
	return true


## The weight profiles (A10 0x423378, 17 rows of 23 percentages: entry k = slot k, slot 0 unused; record +0x06 / START_SUB_CLIP
## pick a row): 0 the whole body, 1..6 / 8..12 / 15 / 16 the upper body to differing degrees, 7 the root and legs, 13 / 14 the
## right / left arm.
const PROFILES := [
	[100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100],
	[0, 0, 40, 85, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 10, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 85, 95, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 40, 40, 30, 20, 20, 30, 20, 20, 20],
	[0, 0, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 80, 60, 30, 40, 40, 60, 40, 40, 40],
	[0, 25, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 50, 30, 30, 30, 30, 30, 30, 30, 30],
	[0, 0, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 80, 60, 40, 40, 40, 0, 0, 0, 0],
	[0, 0, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 80, 0, 0, 0, 0, 60, 40, 40, 40],
	[100, 100, 20, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 100, 100, 100, 100, 100, 100, 100, 100, 100],
	[0, 0, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 20, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 75, 95, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 10, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 75, 95, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 20, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 45, 55, 100, 100, 60, 70, 80, 100, 60, 70, 80, 100, 20, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 5, 5, 0, 0, 100, 100, 100, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 5, 5, 0, 0, 0, 0, 0, 0, 100, 100, 100, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 0, 20, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 10, 0, 0, 0, 0, 0, 0, 0, 0],
	[0, 0, 0, 20, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0],
]

## FUN_001b5c28: slot weights 1..23 = profile[k] / 100 x w (w > 1 lerps the profile toward 1), >= 0.99 -> 1; slots 24..32
## take the layer's +0x38 when its mask has bit 8, else 0.
func slot_weights(f: int, l: int, w: float, profile: int) -> void:
	var lb := f + F_LAYERS + PL_SIZE * l
	var over := 0.0
	if w > 1.0:
		over = StageAnim.fpu_add(w, -1.0)
		w = 1.0
	else:
		w = maxf(w, 0.0)
	for k in 0x17:
		var row: Array = PROFILES[profile] if profile >= 0 and profile < PROFILES.size() else PROFILES[0]
		var p := EeMem.f(float(row[k]) / 100.0)
		if over > 0.0:
			p = StageAnim.fpu_add(p, StageAnim.chop(StageAnim.fpu_add(1.0, -p) * over))
		else:
			p = StageAnim.chop(p * w)
		if p >= 0.98999995:
			p = 1.0
		slot_weight(lb, k, p)
	var rest := m.f32(lb + 0x38) if m.u64(lb + 0x10) & 0x100 else 0.0
	for k in range(0x17, 0x20):
		slot_weight(lb, k, rest)


## FUN_001c8ea0: weight of slot s (s - 1 indexes the array; the mask bit follows weight >= 1e-6).
func slot_weight(lb: int, s: int, w: float) -> void:
	if s - 1 < 0:
		return
	m.wf(lb + 0x18 + 4 * (s - 1), w)
	var mask := m.u64(lb + 0x10)
	if w < 1e-06:
		m.w64(lb + 0x10, mask & ~(1 << (s - 1)))
	else:
		m.w64(lb + 0x10, mask | 1 << (s - 1))


## sc3_motion_start (0x1b4710): channel `cix` starts motion `id` at time `t` (the clips' windows of record +0x00 / +0x10,
## length +0x34, channel speed +0x30, the flag masks +0x20 / +0x28, the attack +0x3c), then runs the motion's script once
## with channel +0x26 = 1 (query 16).  clip_a / clip_b override the record's clips (-1 = the record's), `mirror` sets bit
## 0x8000 of both, `force` skips the same-motion test.
func motion_start(t: float, f: int, cix: int, id: int, clip_a: int, clip_b: int, mirror: int, force: int) -> void:
	var c := ch(f, cix)
	var pl := m.u32(c + 0x88)
	var restart := 0
	if force == 0:
		if id == m.s16(c + 2):
			m.w16(c + 0x1e, 1)
		else:
			m.w16(c + 0x1e, 0)
			var thrown := m.u8(f + 0x2374)
			end_script(f, c)
			if thrown != 0 and m.u8(f + 0x2374) != 0:
				set_flag(f, 0x20, 1, 4)
	else:
		m.w16(c + 0x1e, 0)
	m.w16(c + 2, id)
	m.w16(c + 0x48, 0)
	m.w32(c + 0x404, 0)
	clear_next(c)
	if m.s16(c + 0x68) == 0:
		clear_pending(c)
	clear_events(c)
	if id == -1:
		return
	var t0 := m.u32(f + F_KH11)
	var rec := record(f, id)
	var other := ch(f, 1 - cix)
	var other_rec := 0
	if m.u16(other + 2) != 0xffff:
		other_rec = record(f, m.s16(other + 2))
	m.wf(c + 8, t)
	m.w16(c + 0x1a, 0)
	m.w16(c + 0x1c, 0)
	m.wf(c + 0x14, t)
	if m.f32(rec + 0x30) >= 0.0:
		channel_speed(f, cix, EeMem.f(m.f32(rec + 0x30) / 100.0), 0)
	m.w32(c + 4, 0)
	m.w16(c + 0x24, 0)
	restore_record_flags(f, c)
	set_flag(f, 0x16, 1, 4)
	set_flag(f, 0x37, 1, 4)
	set_flag(f, 0x38, 1, 4)
	set_flag(f, 0x2b, 0, 4)
	m.copy(c + 0x3f0, rec + 0x20, 8)
	m.copy(c + 0x3f8, rec + 0x28, 8)
	apply_record_flags(f, c)
	m.wf(f + 0x434c + 4 * cix, 1.0)
	m.w16(c + 0x4a, 0)
	var clips := [clip_a, clip_b]
	var minlen := 0.0
	var fit := 0
	for k in 2:
		var cr := rec + 0x10 * k
		var clip: int = m.s16(cr) if clips[k] == -1 else clips[k]
		var flags := m.u8(cr + 7)
		if mirror != 0:
			clip |= 0x8000
		clips[k] = clip
		if not _weapon_set(f):
			pass
		else:
			flags |= 0x80
		var p := pl + PL_SIZE * k
		if player_clip(EeMem.f(m.f32(cr + 8) / 100.0), EeMem.f(m.f32(cr + 0xc) / 100.0), float(m.s16(cr + 2)), float(m.s16(cr + 4)),
				t, f, p, EeMem.s16v(clip), m.s8(cr + 6), flags):
			if m.f32(cr + 0xc) == -2.0:
				fit |= 1 << k
			else:
				var span := m.f32(p + 0x30) / maxf(m.f32(p + 0x40), 0.0001)
				minlen = maxf(minlen, span)
		if flags & 0xf:
			m.w16(c + 0x4a, flags & 0xf)
	if m.s16(rec + 0x34) == -2:
		m.wf(c + 0x10, minlen)
	else:
		m.wf(c + 0x10, float(m.s16(rec + 0x34)))
	var length := m.f32(c + 0x10)
	for k in 2:                                      # clips with speed -2 stretch over the motion's length
		if fit & (1 << k):
			var cr := rec + 0x10 * k
			var p := pl + PL_SIZE * k
			var flags := m.u8(cr + 7)
			if _weapon_set(f):
				flags |= 0x80
			player_clip(EeMem.f(m.f32(cr + 8) / 100.0), EeMem.f(m.f32(p + 0x30) / (length if length > 1e-06 else 1e-06)),
					float(m.s16(cr + 2)), float(m.s16(cr + 4)), t, f, p, EeMem.s16v(clips[k]), m.s8(cr + 6), flags)
	class_after_script = false
	_start_attack(f, c, rec, other_rec)
	if gs32(G_FREEZE) != 0:
		return
	m.w16(c + 0x26, 1)
	m.w16(c + 0x48, 0)
	if m.s16(c + 2) < 0 and m.s16(c + 2) > -3:
		m.w16(c + 0x26, 0)
	else:
		_set_context(f, c)
		mscript_start(f, script_ptr(f, m.s16(c + 2)))
		if class_after_script:
			match m.s16(f + F_VALUES + 8):
				1, 2, 4, 7: m.w32(f + 0x3b6c, 1)
				5: m.w32(f + 0x3b6c, 2)
				6: m.w32(f + 0x3b6c, 3)
				_: m.w32(f + 0x3b6c, 0)
		m.w16(c + 0x26, 0)
	frame_mark(f, cix)
	m.w32(f + 0x4270, 0)


## Resource ids 0x40..0x54 put bit 0x80 on the record's clip flags (player +0x14 = 1).
func _weapon_set(f: int) -> bool:
	return ((m.u16(f + F_RES_ID) - 0x40) & 0xffff) <= 0x14


## The attack part of sc3_motion_start: the record's attack (+0x3c; bit 0x1000 = the defence array) becomes fighter +0x3b5c
## and sets the attack class +0x3b68 (docs/07 section 3.2); the other channel's attack keeps it.  The attack's window is
## evaluated at once (attack_window = FUN_001b5ed0), then the stun state's attack values (attack_setup, FUN_001e8b30) and the
## hit level again (FUN_00210918, also when the attack runs free and attack_window skipped it); the opponent's random flags
## (FUN_00155298 draws) are hit logic.
func _start_attack(f: int, c: int, rec: int, other_rec: int) -> void:
	var keep := -1
	if other_rec != 0:
		keep = m.s32(other_rec + 0x3c)
	if other_rec == 0:
		m.w32(f + 0x20a4, 0)
	if keep != -1:
		return
	var atk := m.u32(rec + 0x3c)
	var cur := m.u32(f + F_ATTACK)
	if cur == 0:
		no_attack(f)
	else:
		var start := float(m.s16(cur + 0x36))
		if start <= m.f32(c + 0xc) or (m.s16(cur + 0x36) == m.s16(cur + 0x38) and start != m.f32(c + 0x60)):
			attack_end(f)
		else:
			no_attack(f)
	if atk == 0xffffffff:
		m.w32(f + 0x3bc0, 0)
		return
	m.copy(f + 0x3b10, f + 0x4450, 16)
	m.w32(f + 0x3bc0, m.s32(f + 0x3bc0) + 1)
	m.w32(f + 0x3c04, 2)
	m.w32(f + 0x3b64, c)
	var t := m.u32(f + F_KH11)
	if atk & 0x1000 == 0:
		set_flag(f, 0x1b, 1, 4)
		var a := t + m.s32(t + 0x10) + atk * 0x58
		m.w32(f + 0x3b60, 0)
		m.w32(f + F_ATTACK, a)
		m.w32(f + 0x3b58, a)
		var in_window := m.u8(f + 0x2391)
		var guard := m.u8(f + 0x2393)
		attack_window(f)                            # FUN_001b5ed0 on the new attack: its window may be open at its first frame
		if m.u8(f + 0x2391) != 0:                   # the window is open already (FUN_0037b0c8 and the guard flags off)
			m.w32(f + 0x3c10, 0)
			m.w32(f + 0x3c08, 0)
			m.w32(f + 0x3c0c, 0)
			set_flag(f, 0x22, 0, 4)
			set_flag(f, 0x39, 0, 4)
			set_flag(f, 0x23, 0, 4)
			m.w32(f + 0x3c04, 0)
		set_flag(f, 0x21, in_window | m.u8(f + 0x2391), 4)
		set_flag(f, 0x23, guard | m.u8(f + 0x2393), 4)
		attack_setup(f)
		hit_level(f)
		if hit_live(f):                              # FUN_001b9448: the attack's zones join the active layers
			hit_shapes(f, hit_idle_mask(f) | m.u64(a))
		var cls: Array = attack_class(f, a)
		m.w32(f + 0x3b68, cls[0])
		m.w32(f + 0x3b6c, cls[1])
		class_after_script = cls[2]
		if m.s32(f + 0x5354) == 5:
			hit_layer(f, 0x13, true)
	else:
		m.w32(f + F_ATTACK, 0)
		m.w32(f + 0x3b60, t + m.s32(t + 0x14) + (atk & 0xffffefff) * 2)
		if hit_live(f):
			hit_shapes(f, hit_idle_mask(f))
			hit_layer(f, 0x13, false)
		if gs32(G_PHASE) == 2:
			_opp_chance(f, 0x40, 0x54)
	_opp_chance(f, 0x30, 0x51)


## FUN_00155298 (the MRG float): the opponent's flag `flag` when the draw is below the float at its ability block +0x26ec + off
## (docs/09 4: +0x40 / flag 0x54 the throw victim's automatic escape, +0x30 / flag 0x51 the standing guard's automatic impact).
func _opp_chance(f: int, off: int, flag: int) -> void:
	var r := rng.mrg_float()
	var o := m.u32(f + F_OPP)
	var tbl := m.u32(o + 0x26ec) if o != 0 else 0
	if tbl != 0 and m.has(tbl + off, 4):
		if r < m.f32(tbl + off):
			set_flag(o, flag, 1, 4)


## The attack class of sc3_motion_start (docs/07 section 3.2) from the record's hit-zone mask (+0x00, FUN_001b6770): 3 without
## a weapon zone (mask & 0xf00000 == 0; +0x3b6c = 5 when mask & 0xc6f0c0 else 4), else 2 when the level (+0x4e & 0xbfff,
## none under flags 0x22 / 0x39) is >= 0x10, 1 below; 4 for a kind-0x10 thrust (+0x34 & 0x10) with group-0 yaw 0 and |pitch| <
## 20.  +0x3b6c: 0 for resource ids 4 / 9 / 0x1e / 0xb / 0x16, (mask & 0x300000) == 0 for the others; 0x1c (Lizardman) with
## weapon 0xb takes class 1.  -> [class, +0x3b6c, the value-4 table after the script (ids 0xb / 0x16)].
func attack_class(f: int, a: int) -> Array:
	var mask := m.u32(a)
	if mask & 0xf00000 == 0:
		return [3, 5 if mask & 0xc6f0c0 else 4, false]
	var lvl := -1
	if m.s16(a + 0x4e) != -1 and m.u8(f + 0x2392) == 0 and m.u8(f + 0x23a9) == 0:
		lvl = EeMem.s16v(m.u16(a + 0x4e) & 0xbfff)
	var cls := 1 if lvl < 0x10 else 2
	if m.u16(a + 0x34) & 0x10 and m.s16(a + 0xa) == 0 and absi(m.s16(a + 0xc)) < 0x14:
		cls = 4
	match m.u16(f + F_RES_ID):
		4, 9, 0x1e:
			return [cls, 0, false]
		0xb, 0x16:
			return [cls, 0, true]
		0x1c:
			if m.s16(f + 0x235a) == 0xb:
				return [1, 0, false]
			return [cls, 0, false]
	return [cls, int(mask & 0x300000 == 0), false]


## FUN_001df3a0: the frames the script saw (channel +0x20, players +0x3c).
func frame_mark(f: int, cix: int) -> void:
	var c := ch(f, cix)
	if m.s16(c + 2) == -1:
		return
	m.wf(c + 0x20, m.f32(c + 8))
	for k in 2:
		var p := m.u32(c + 0x88 + 4 * k)
		if p != 0:
			m.wf(p + 0x3c, m.f32(p + 0x20))


## sc3_motion_pending_transition (0x1b4078): start the channel's next motion once the reference channel reached its delay
## (-3 ends the channel); the alternative ids +0x54 / +0x56 / +0x58 replace it under flags 0x39 / 0x22 (and a strong hit).
func pending_transition(f: int, c: int) -> void:
	if m.s16(c + 0x52) == -1:
		return
	if m.s16(c + 0x54) != -1 and m.u8(f + 0x23a9) != 0:
		m.w16(c + 0x52, m.u16(c + 0x54))
	if m.s16(c + 0x56) != -1 and m.u8(f + 0x2392) != 0:
		m.w16(c + 0x52, m.u16(c + 0x56))
	if m.s16(c + 0x58) != -1 and m.u8(f + 0x2392) != 0 and m.s32(m.u32(f + F_OPP) + 0x3a68) > 1:
		m.w16(c + 0x52, m.u16(c + 0x58))
	var r := ch(f, m.s16(c + 0x4e))
	var fr := m.f32(r + 8)
	if m.s16(c) == 1 and m.s16(r) == 0:
		fr = m.f32(r + 0x20)
	if m.f32(c + 0x60) <= fr:
		if m.s16(c + 0x52) == -3:
			end_channel(f, c)
			return
		motion_start(m.f32(c + 0x5c), f, m.s16(c), m.s16(c + 0x52), -1, -1, 0, 0)
		m.w32(c + 0x2c, 1)


## sc3_motion_step (0x1b41e0, B03: without A10's Yun-seong / Nightmare cases): pending transition, event queue, the motion's
## script (every frame), the frame advance (FUN_001b54c8) and, when the motion passed its end, the step again (16 deep at most;
## then channel 0 falls back to motion 0 and channel 1 ends).
func motion_step(f: int, cix: int) -> void:
	var c := ch(f, cix)
	var depth := m.s16(c + 0x4c) + 1
	m.w16(c + 0x4c, depth)
	if depth > 0x10:
		if cix == 0:
			motion_start(0.0, f, 0, 0, -1, -1, 0, 0)
		else:
			end_channel(f, c)
		return
	_set_context(f, c)
	pending_transition(f, c)
	event_queue_run(f, c)
	var id := m.s16(c + 2)
	if id >= 0 or id < -2:
		var sc := script_ptr(f, id)
		m.w16(c + 0x48, 1)
		timed = 0
		now_check = 0
		mscript_start(f, sc)
		if now_check != 0:
			pending_transition(f, c)
	frame_mark(f, cix)
	history(f, cix, m.s32(c + 4))
	if m.s32(c + 0x2c) != 0 and m.s16(c + 0x48) == 0:
		commit_script(f, cix)
	m.wf(f + 0x41a4, tick())                         # DAT_00399562 (PAL compensation) is 0 at 60 Hz
	if advance(f, cix):
		motion_step(f, cix)


## sc3_motion_commit_script (0x1b4518): the new motion's script once more in the frame it started.
func commit_script(f: int, cix: int) -> void:
	var c := ch(f, cix)
	_set_context(f, c)
	var id := m.s16(c + 2)
	if id >= 0 or id < -2:
		m.w16(c + 0x48, 1)
		mscript_start(f, script_ptr(f, id))


## FUN_001b5e10: the channel's 32-entry history of (motion, frame, player tick, tick count).
func history(f: int, cix: int, ticks: int) -> void:
	var b := f + CH_SIZE * cix
	var i := m.s32(b + 0x9c)
	var h := b + 0xa4 + 2 * i
	m.w16(h, m.u16(b + 10))
	m.w16(h + 0xc0, ticks)
	if m.s16(b + 10) == -1:
		m.w16(h + 0x40, 0)
	else:
		m.w16(h + 0x40, int(m.f32(b + 0x10)))
		m.w16(h + 0x80, m.u16(b + 0x408))
	m.w32(b + 0x98, m.s32(b + 0x98) + 1)
	i += 1
	m.w32(b + 0x9c, 0 if i > 0x1f else i)


## FUN_001b54c8: advance the channel and its players unless the motion was (re)started this step; true when it passed its end.
func advance(f: int, cix: int) -> bool:
	var c := ch(f, cix)
	if m.s16(c + 0x48) == 0 or gs32(0x5239d8) != 0 or m.s16(c + 2) == -1:
		return false
	speed_scale(f)
	var ended := advance_channel(f, c)
	for k in 2:
		var p := m.u32(c + 0x88 + 4 * k)
		if p != 0:
			if m.s16(p + 2) == -1:
				m.wf(p + 0x20, 0.0)
			else:
				advance_player(f, c, p)
	return ended


## FUN_001e6d10: the fighter's speed scale +0x3a38: 1 outside battle phase 2; in it the slow-down +0x3a34 ramps by the
## stance class's rate (value 10, table SLOW at 0x426bb8 through DAT_0041a664) while neither hit (flag 0xe) nor thrown, and
## +0x3a38 = (1 - +0x3a34 x the class's depth) x +0x3aa8 while value 0 is 5 and value 1 is 1.
const SLOW := [[-0.04, 0.0], [-0.03, 0.024999999], [0.0039999993, 0.099999994], [0.0039999993, 0.099999994],
		[0.013999999, 0.099999994], [0.013999999, 0.099999994], [0.016999997, 0.175], [0.016999997, 0.175], [0.02, 0.25]]


func speed_scale(f: int) -> void:
	if gs32(G_PHASE) != 2:
		m.wf(f + 0x3a34, 0.0)
		m.wf(f + 0x3a38, 1.0)
		return
	var v := m.u16(f + 0x2588)
	var row: Array = SLOW[v] if v < SLOW.size() else [0.0, 0.0]
	if m.u8(f + 0x238b) == 0 and m.u8(f + 0x237e) == 0 and m.u8(f + 0x238c) == 0:
		m.wf(f + 0x3a34, clampf(StageAnim.fpu_add(m.f32(f + 0x3a34), EeMem.f(row[0])), 0.0, 1.0))
	else:
		m.wf(f + 0x3a34, 0.0)
	if m.s16(f + F_VALUES) == 5 and v != 0 and m.s16(f + F_VALUES + 2) == 1:
		m.wf(f + 0x3a38, StageAnim.chop(StageAnim.fpu_add(1.0, -StageAnim.chop(m.f32(f + 0x3a34) * EeMem.f(row[1]))) * m.f32(f + 0x3aa8)))
	else:
		m.wf(f + 0x3a38, 1.0)


## FUN_0037aa90 (B03 0x37a4d0): the channel's frame += speed x scale (the speed ramp of +0x30..+0x40 first); passing the
## length clamps to it and returns true; +0x1a = the integer frame did not change, +0x1c = the integer step.  On the EE's FPU, whose
## sums round toward zero: a clash's slow-down of 0.2 a frame takes six frames to the next whole one, not five (0.99999994 after
## five) [C capture: motion_pads4.json set 1].
func advance_channel(f: int, c: int) -> bool:
	var fr := m.f32(c + 8)
	m.wf(c + 0xc, fr)
	if m.f32(c + 0x40) > 0.0:
		var n := m.f32(c + 0x40) - 1.0
		m.wf(c + 0x40, n)
		m.wf(c + 0x30, StageAnim.fpu_add(m.f32(c + 0x30), m.f32(c + 0x38)))
		if n <= 0.0:
			m.wf(c + 0x30, m.f32(c + 0x34))
	elif m.f32(c + 0x3c) > 0.0:
		var s := m.f32(c + 0x30)
		m.wf(c + 0x30, _ease(s, m.f32(c + 0x34), m.f32(c + 0x3c)))
	var step := StageAnim.chop(m.f32(c + 0x30) * m.f32(f + 0x3a38))
	if m.s8(f + F_SLOT) != 0 and m.u8(f + 0x238c) != 0 and gs32(0x419e0c) == 0:
		step = 0.0
	var nf := StageAnim.fpu_add(fr, step)
	var length := m.f32(c + 0x10)
	if fr < length and length < StageAnim.fpu_add(nf, step):
		nf = length
	m.wf(c + 8, nf)
	m.w16(c + 0x1c, int(nf) - int(m.f32(c + 0xc)))
	m.w32(c + 4, m.s32(c + 4) + 1)
	m.w32(c + 0x400, m.s32(c + 0x400) + 1)
	if length < nf:
		m.wf(c + 8, length)
		m.w16(c + 0x24, 1)
		m.w16(c + 0x1a, 0 if gs16(G_MODE) == 2 else 1)
		return true
	m.w16(c + 0x1a, 0 if gs16(G_MODE) == 2 else int(int(nf) == int(m.f32(c + 0xc))))
	return false


## FUN_0037aec8 (B03 0x37a908): the player's frame += speed x channel speed x scales; at its end it wraps (loop flag +8) or
## holds, +0xa = 1.
func advance_player(f: int, c: int, p: int) -> void:
	var fr := m.f32(p + 0x20)
	m.wf(p + 0x38, fr)
	if m.f32(p + 0x50) > 0.0:
		m.wf(p + 0x40, StageAnim.fpu_add(m.f32(p + 0x40), m.f32(p + 0x48)))
		var n := StageAnim.fpu_add(m.f32(p + 0x50), -tick())
		m.wf(p + 0x50, n)
		if n <= 0.0:
			m.wf(p + 0x40, m.f32(p + 0x44))
	elif m.f32(p + 0x4c) > 0.0:
		var s := m.f32(p + 0x40)
		m.wf(p + 0x40, _ease(s, m.f32(p + 0x44), m.f32(p + 0x4c)))
	m.w32(p + 4, m.s32(p + 4) + 1)
	var step := StageAnim.chop(StageAnim.chop(StageAnim.chop(m.f32(p + 0x40) * m.f32(f + 0x41a4)) * m.f32(c + 0x30)) * m.f32(f + 0x3a38))
	fr = StageAnim.fpu_add(fr, step)
	m.wf(p + 0x20, fr)
	if m.f32(p + 0x2c) <= fr:
		m.w16(p + 0xa, 1)
		if m.s16(p + 8) == 0:
			m.wf(p + 0x20, m.f32(p + 0x2c))
		else:
			m.wf(p + 0x20, StageAnim.fpu_add(fr, -m.f32(p + 0x30)))


## v + (target - v) x k on the EE's FPU.
static func _ease(v: float, target: float, k: float) -> float:
	return StageAnim.fpu_add(v, StageAnim.chop(StageAnim.fpu_add(target, -v) * k))


## ================================================================================================ the fighter's frame

## The 1ST task's reset of the hit counters right after the side and bearing flags (FUN_001d72b0, B03 0x1d7288): without the hit
## state (flag 0xe off) or while recovering (flag 0xf) the throw count +0x3a60 and the combo +0x3a5c / hit count +0x3a58 restart,
## the hit class +0x3a68 and its maximum +0x3a6c go back to 1; otherwise without the airborne flag 0x14 only the throw count.
func hit_counters(f: int) -> void:
	if m.u8(f + 0x237e) == 0 or m.u8(f + 0x237f) != 0:
		m.w32(f + 0x3a60, 0)
		m.w32(f + 0x3a68, 1)
		m.w32(f + 0x3a5c, 0)
		m.w32(f + 0x3a58, 0)
		m.w32(f + 0x3a6c, 1)
	elif m.u8(f + 0x2384) == 0:
		m.w32(f + 0x3a60, 0)


## The 1ST task's first store after the weight share (B03 0x1d7288): DAT_00523a30[side] keeps the last value 0xa (+0x2588, the
## kind of motion) that was not 0; the damage ratio of a stun or an airborne hit takes its row from it (HitReact._ratio)
## [C code; C capture: shake_slams1.json, every frame].
func last_stance(f: int) -> void:
	var at := g(G_LAST_STANCE) + 4 * m.s8(f + F_SLOT)
	if m.u16(f + 0x2588) != 0 and m.has(at, 4):
		m.w32(at, m.u16(f + 0x2588))


## The rest of the 1ST task in the select's scene (B03 0x1d7288, DAT_0041ad08 = 0xb): the flag deltas, both channels, the blend
## channels, the speed scale, the movement and the pose step alone.  No landing, relation, stun, guard, knock-back or hit class,
## and the look weight +0x2630 stays as the motions left it.
func _select_step(f: int) -> void:
	m.w16(f + 0x50, 1)
	m.w16(f + 0x458, 1)
	flag_deltas(f)
	m.w16(f + 0x54, 0)
	motion_step(f, 0)
	m.w16(f + 0x45c, 0)
	motion_step(f, 1)
	apply_blend_channels(f)
	move_scale(f)
	integrate(f)
	pose_step(f)


## The motion part of sc3_fighter_task_1st (0x1d72b0) for one fighter in a bout, in the task's order: the value snapshot,
## the side / bearing flags and the hit counters' reset (hit_counters), the input (pad_frame: the raw pad words decoded and pushed into the history while `active`, flag 0x1e), the floor cache cleared (FUN_001b6828), the landing (land), the fighters' relation (FUN_001d92c0,
## P1's task does it for both), the flag deltas, both channels' steps, the stun clock (FUN_001e9400), the blend channels, the
## speed scale +0x4348 (FUN_001e4b38), the guard state (FUN_001e6490), the movement (FUN_001e4090), then the pose step
## (FUN_001df448).  The pad read is the viewer's; the AI (Ai), the stage collision (StagePush), the hit tests (HitTest) and the pose evaluation (FighterPose) run outside it.
## The task's early returns: a held fighter (+0x22c4, the pause controller's) after its input flag 0x1e, the select's scene after
## the pad (`_select_step`), then one that is not ready (sc3_fighter_ready(f, 1), `ready`; unset: always) and the memory profile 3.
func fighter_step(f: int, active := true) -> void:
	weight_share(f)
	last_stance(f)
	value_snapshot(f)
	side_flags(f)
	bearing_flags(f)
	hit_counters(f)
	if m.has(f + 0x22c4) and m.u8(f + 0x22c4) != 0:
		set_flag(f, 0x1e, int(active), 4)
		return
	m.w32(f + 0x3a9c, 0)
	pad_frame(f, active)
	if clear_floor:
		for k in 32:
			m.w32(f + 0x4018 + 0xc * k, 0)
	if gs32(G_SCENE) == SCENE_SELECT:
		_select_step(f)
		return
	if gs16(G_MODE) == PROFILE_NONE or ready.is_valid() and not ready.call(f):
		return
	land(f)
	voice_tension(f)
	tira_mood(f)
	if m.s8(f + F_SLOT) == 0:
		relation(f)
		var o := m.u32(f + F_OPP)
		if o != 0 and m.has(o + 0x4458, 4):
			relation(o)
	m.w16(f + 0x50, 1)
	m.w16(f + 0x458, 1)
	set_flag(f, 0x35, 0, 4)
	set_flag(f, 0x3c, 0, 4)
	m.w8(f + 0x23c7, m.u8(f + 0x2371) | m.u8(f + 0x23a6))
	m.wf(f + 0x2630, 1.0)
	m.w8(f + 0x23e2, m.u8(f + 0x238c))
	flag_deltas(f)
	set_flag(f, 1, 0, 4)
	set_flag(f, 0x36, 0, 4)
	m.w16(f + 0x54, 0)
	motion_step(f, 0)
	m.w16(f + 0x45c, 0)
	motion_step(f, 1)
	stun_clock(f)
	apply_blend_channels(f)
	move_scale(f)
	guard_state(f)
	knockback(f)
	integrate(f)
	if not BattleRules.any(self) or not rule_on(f, BattleRules.STUN_SCRIPT):
		stun_gauge(f)
	else:
		log_unknown("FUN_001d49c0 (the stun reset of battle rule 0x4b; console-only)")
	m.w32(f + 0x3a64, hit_class(f))
	var ab := m.u32(f + 0x26ec)                         # an ability's chance to lower the class (FUN_00155298 roll)
	if m.s32(f + 0x3a64) > 1 and m.has(ab + 0x28, 4) and m.f32(ab + 0x28) > 0.0 and rng.mrg_float() < m.f32(ab + 0x28):
		m.w32(f + 0x3a64, 1)
		WeaponEffects.event(m, f, 7, true)
	hit_layer_ramp(f)
	pose_step(f)


## FUN_001e7b20's first part [B03 0x1e7638] (sc3_fighter_task_1st, every frame after the landing, B03 0x1d7a24), for every
## fighter: blend channel CH_VOICE, which only the voice key-on reads (its pitch min(1 + it / 8, 1.05), B03 0x27bb14), to
## min(match + own tension, 1) at once (rate -1) in a running player's battle (the battle kind DAT_00419d1c 0, the profile 1),
## else 0.  Both parts scale by the phase: 1 in the phases 2, 3 and 10, TENSION_LOW in 5, 7, 8 and 9, else 0.  The products and
## sums round toward zero (mul.s, add.s), the quotients to the nearest.  [C code, B03 0x1e7638 / 0x1e7368 / 0x1e7578 and the
## jump tables 0x4c3ee0 / 0x4c3f50 / 0x4c3fa0, 2026-12-12; checked: channel 6 equals the game bit for bit on every step of
## ai_standard1.json (11 678, battle 1) and ai_training1 / 2.json (14 800, run 0), a step the 1ST task ran before a hit of that
## frame on its fighters' last life; the frame 0 of the phases a fighter's reset clears it on (FUN_001d6800) reads 0.  So the
## round, life and clock parts and the phase scale are checked; the run's share (0 on every captured step) and the versus
## part, on the versus records +0x51e8, are C code alone]
func voice_tension(f: int) -> void:
	var v := 0.0
	if gs16(KoReplay.G_KIND) == 0 and gs16(G_MODE) == 1:
		var phase := gs32(G_PHASE)
		var s := 1.0 if phase in TENSION_FULL_PHASES else (TENSION_LOW if phase in TENSION_LOW_PHASES else 0.0)
		v = StageAnim.fpu_add(match_tension(f, s), life_tension(f, s))
	set_blend_channel(f, minf(v, 1.0), -1.0, CH_VOICE)


## FUN_001e7850 [B03 0x1e7368]: the match's tension x `s`: in the modes TENSION_ROUND_MODES the round DAT_00419d22 / 8 / the
## two fighters' rounds to win DAT_0041a6e4; then with one human (DAT_00419d12 0) the run's battle n past 5 (past 2 in the
## modes 4 and 6) as a share of the run's battles past it DAT_0041a0e0, x TENSION_STEP (x 0.5 in mode 6; the modes 8 and 0xf:
## 0 for the whole), else the other side's versus wins over this side's (+0x51e8, at most 16) x TENSION_STEP / 16.
func match_tension(f: int, s: float) -> float:
	var mode := gs16(HitReact.G_MODE_ID)
	var a := 0.0
	if mode in TENSION_ROUND_MODES:
		a = EeMem.div(StageAnim.chop(float(gs16(RoundFlow.G_ROUND_SHOWN)) * 0.125), float(gs32(Bout.G_ROUNDS_TOTAL)))
	var b: float
	if gs8(RoundFlow.G_NO_HUMAN) != 0:
		var o := m.u32(f + F_OPP)
		var wins := VersusRecord.AT + VersusRecord.WINS
		var d := maxi(0, m.s16(o + wins) - m.s16(f + wins)) if o != 0 else 0
		b = StageAnim.chop(StageAnim.chop(minf(float(d), 16.0) * TENSION_STEP) * 0.0625)
	elif mode == 8 or mode == 0xf:
		return StageAnim.chop(0.0 * s)
	else:
		var past := 2 if mode == 4 or mode == 6 else 5
		var n := float(maxi(0, gs16(RoundFlow.G_BATTLE) - past))
		var of := float(gs32(G_RUN_BATTLES) - past)
		b = StageAnim.chop(EeMem.div(n, of) * 0.5) if mode == 6 else EeMem.div(StageAnim.chop(n * TENSION_STEP), of)
	return StageAnim.chop(StageAnim.fpu_add(a, b) * s)


## FUN_001e7a60 [B03 0x1e7578]: this fighter's tension x `s`: how far its life (+0x3a0c x its scale +0x3a00) is behind the other's,
## at most the larger maximum life +0x3a08 and over it, x 0.25; with a round time limit DAT_0041a6b4 also the seconds below 20
## (DAT_00419d94) x TENSION_CLOCK / 20.
func life_tension(f: int, s: float) -> float:
	var o := m.u32(f + F_OPP)
	if o == 0:
		return 0.0
	var mx := maxf(m.f32(f + AttractDirector.MAX_LIFE), m.f32(o + AttractDirector.MAX_LIFE))
	var d := StageAnim.fpu_add(StageAnim.chop(m.f32(o + RoundFlow.LIFE) * m.f32(o + RoundFlow.LIFE_SCALE)),
			-StageAnim.chop(m.f32(f + RoundFlow.LIFE) * m.f32(f + RoundFlow.LIFE_SCALE)))
	var r := EeMem.div(StageAnim.chop(maxf(0.0, minf(mx, d)) * 0.25), mx)
	if gs32(RoundFlow.G_LIMIT) > 0:
		var left := float(maxi(0, TENSION_SECONDS - gs32(RoundFlow.G_SECONDS)))
		r = StageAnim.fpu_add(r, EeMem.div(StageAnim.chop(left * TENSION_CLOCK), float(TENSION_SECONDS)))
	return StageAnim.chop(r * s)


## FUN_001e7b20 [B03 0x1e7638] (sc3_fighter_task_1st, every frame after the landing, B03 0x1d7a24): Tira (id TIRA) counts her
## frames in F_MOOD_CLOCK and, once more than MOOD_HOLD have passed, switches her mood when she has just come to lie (the delta
## byte of status flag 3 is 1: the byte the flag deltas wrote last frame, as they run later in this task), V_MOOD to 1 from 0 and
## else to 0, and starts the count again.  Her scripts set the mood too: the common motion 0's 50 % roll (query 0x7f) for her
## resource id 35, her select confirm clip 109 (0 in costume 0, else 1), the KH11 packs' motion 0x322e (a switch, for her id
## only), her own packs' motions; the round start keeps it (FighterMotion.round_init).  The function's first part, the voice's
## tension, runs before it for every fighter (voice_tension).  [C code, B03 decompile and disassembly, 2026-12-12; checked: value
## 0x21 equals the game on every compared step of the 13 motion captures with Tira that were run (about 40 switches by this
## rule, some in the same frame as a script's), the clock carried by the check; the 30-frame hold is not exercised by them]
func tira_mood(f: int) -> void:
	if m.s16(f + F_ID) != TIRA:
		return
	var t := m.s32(f + F_MOOD_CLOCK) + 1
	m.w32(f + F_MOOD_CLOCK, t)
	if m.s8(f + F_FLAGS_DELTA + FLAG_LYING) == 1 and t > MOOD_HOLD:
		set_value(f, V_MOOD, int(m.s16(f + F_VALUES + 2 * V_MOOD) == 0), 4)
		m.w32(f + F_MOOD_CLOCK, 0)


## The 1ST task's landing (FUN_001d72b0, B03 0x1d7288 + 0x1c9748): an airborne fighter (flag 0x15) not rising (+0x4484 +
## +0x4474 <= 0) and not over a ring-out void (flag 0x32 != 1, B03 only: docs/10 G1) lands as soon as one of the ground pass's
## probes LAND_PROBES touches (the contact block's words of the frame before): the position's y takes the ground height +0x4374
## when it is within 2 m, flags 0x12 / 0x15 drop (and with 0x15 the anchor +0x20a4) and the root samples restart (FUN_001df368).
## Until then the fighter has no root motion (root_motion) and the ground pass corrects it as airborne: its lowest probe, an
## ankle, to the floor.  Flag 0x15 rises with ANCHOR_POSE (command 56) and hit type 5 with +0x45a = 1 (HitReact).
const LAND_PROBES := [5, 1, 0x15, 0x11]          # DAT_00429ac8 [B03]: the head's front point, the root, the right / left foot


func land(f: int) -> void:
	if m.u8(f + 0x2385) == 0 or not (m.f32(f + 0x4484) + m.f32(f + 0x4474) <= 0.0) or m.u8(f + 0x23a2) == 1:
		return
	if not LAND_PROBES.any(func(s: int) -> bool: return MotionQuery.contact(m, f, s)):
		return
	var d := m.f32(f + 0x4374) - m.f32(f + F_POS + 4)
	if absf(d) < 2.0:
		m.wf(f + F_POS + 4, m.f32(f + F_POS + 4) + d)
	set_flag(f, 0x12, 0, 4)
	set_flag(f, 0x15, 0, 4)
	root_restart(f)


## FUN_001df368: the previous root sample (+0x60) of clip players 0..3 restarts at 0 (not player 4).
func root_restart(f: int) -> void:
	for p in 4:
		for k in 3:
			m.wf(f + F_PLAYERS + PL_SIZE * p + 0x60 + 4 * k, 0.0)


## sc3_hit_class FUN_001daac0 (docs/09-hit-resolution-and-stun.md 4): the defender `f`'s hit-strength class for this frame
## (+0x3a64, the damage table's row at a hit): the override +0x3db0 unless it is 1; 8 in a guard stance (value 10 = 6 .. 8);
## 6 (counter) with value 0x1a, an ability bit, or in the attack window (flag 0x1b) of a motion with an attack while not
## guarding / clashing; 4 airborne (flag 0x15) and 3 in another stance (value 10 > 1) unless the opponent's contact timers
## +0x3b8a / +0x3b8e are both negative; then 2, or 1 / 10 when the opponent's +0x3a78 is 1 (the opponent's ability roll
## against +0x24 gives 6; value 0x12 = 0 or > 0x56: 1).
func hit_class(f: int) -> int:
	if m.s32(f + 0x3db0) != 1:
		return m.s32(f + 0x3db0)
	var v := m.u16(f + 0x2588)
	if v > 5 and v < 9:
		return 8
	if m.s16(f + 0x259a) != 0:
		return 6
	var o := m.u32(f + F_OPP)
	if m.u8(f + 0x237e) == 0:
		if m.u32(m.u32(f + 0x26ec)) & 4 != 0 or m.u32(m.u32(o + 0x26ec)) & 2 != 0:
			return 6
	if m.u8(f + 0x238b) != 0 and m.u8(f + 0x2393) == 0 and m.u8(f + 0x23a9) == 0 and m.u8(f + 0x2392) == 0:
		for c in 2:
			var id := m.s16(ch(f, c) + 2)
			if id != -1 and m.s32(record(f, id) + 0x3c) != -1:
				return 6
	if m.s16(o + 0x3b8a) >= 0 or m.s16(o + 0x3b8e) >= 0:
		if m.u8(f + 0x2375) != 0:
			return 4
		if v > 1:
			return 3
	if m.s32(o + 0x3a78) != 1:
		return 2
	var ab := m.u32(o + 0x26ec)
	if m.f32(ab + 0x24) > 0.0 and rng.mrg_float() < m.f32(ab + 0x24):
		WeaponEffects.event(m, o, 6, true)
		return 6
	var u := m.u16(f + 0x258c)
	return 1 if u == 0 or u > 0x56 else 10


## FUN_0037bcb8: flags 0xb / 0x2e = the bearing / the relative bearing is negative (the opponent on the right).
func bearing_flags(f: int) -> void:
	set_flag(f, 0xb, 1 if m.f32(f + 0x3b34) < 0.0 else 0, 4)
	set_flag(f, 0x2e, 1 if m.f32(f + 0x3b38) < 0.0 else 0, 4)


## The input part of sc3_fighter_task_1st: flag 0x1e = `active` (the fighter takes input, RoundFlow.takes_input); a human pad
## (+0x2318 < 2) or an inactive fighter has its pad cleared (sc3_fighter_clear_pad); FUN_0037b748 (the input matches of the
## frame unknown, the budgets + 1 up to 0x7fff); an active fighter decodes its raw pad (sc3_fighter_read_pad: the AI or the
## viewer wrote +0x22d8 held / +0x22dc pressed) and pushes it into the input history (sc3_fighter_pad_aux).
func pad_frame(f: int, active: bool) -> void:
	set_flag(f, 0x1e, int(active), 4)
	if m.u32(f + 0x2318) < 2 or not active:
		m.w32(f + 0x22dc, 0)
		m.w32(f + 0x22d8, 0)
		m.w32(f + 0x22e4, 0)
		clear_pad(f)
	for k in 0x78:
		m.w8(f + 0x2744 + k, 0xff)
		m.w8(f + 0x27bc + k, 0xff)
		m.w8(f + 0x2834 + k, 0xff)
		var b := m.s16(f + 0x299c + 2 * k)
		if b < 0x7fff:
			m.w16(f + 0x299c + 2 * k, b + 1)
	if active:
		read_pad(f)
		push_history(f)


## sc3_fighter_clear_pad (0x1d7fa8): the decoded pad words to 0 (the raw directions kept as the previous ones).
func clear_pad(f: int) -> void:
	m.w32(f + 0x22f4, m.u32(f + 0x22f0))
	m.w32(f + 0x2308, m.u32(f + 0x2304))
	for a in [0x22e8, 0x230c, 0x2304, 0x22f8, 0x22f0, 0x2314, 0x2310, 0x2300, 0x22fc, 0x22ec]:
		m.w32(f + a, 0)


## Pad direction tables (0x4c4a38 / 0x4c4a48 / 0x4c4a58): the direction nibble ((pad & 0x3c00) >> 10) as a numpad digit,
## one step of the turn that makes the screen numpad facing-relative, the 16-bit direction codes of the digits.
const NIBBLE_DIR := [0, 6, 4, 0, 2, 3, 1, 0, 8, 9, 7, 0, 0, 0, 0, 0]
const TURN_DIR := [0, 2, 3, 6, 1, 5, 9, 4, 7, 8]
const DIR16 := [0, 0x4006, 0x4004, 0x4005, 0x4002, 0, 0x4001, 0x400a, 0x4008, 0x4009]


## sc3_fighter_read_pad (0x1d8080) with argument 0: a player (+0x2318 < 2) first takes its port's words of the pad table
## (+0x22c2; the others keep the words the AI left).  Then raw nibbles +0x22f8 / +0x2300, screen digits +0x22f0 / +0x22fc, the
## facing-relative digits +0x2304 / +0x2310, their codes +0x230c / +0x2314 and flag 0x1a = 6 steps.  The turn is 2 steps, or 6
## for a player whose side byte +0x22c7 is 0 (on the screen's right); the other way round while backturned (flag 0x2f under
## flag 0x30, else 0xa).  A player's byte is 1 while it is on the screen's left (FUN_001a6560 == its side), kept while the two
## are nearer than 0.3 m (G_NEAR); the others' byte is FUN_0022c5b0(opponent, self), which turns nothing.  Without a view eye
## the byte stays (a bout's start: P1 on the left).  The buttons of the raw pad: the computers' types by pad_buttons, the
## players' (PLAYER_TYPES, the switch's default) by player_buttons, which keeps the direction bits.
func read_pad(f: int) -> void:
	var ctrl := m.u32(f + 0x2318)
	if ctrl == 0x41:
		return
	if ctrl < 2:
		var at := g(G_PADS) + PAD_STRIDE * m.s8(f + 0x22c2)
		if m.has(at, 16):
			var k := 0
			for a in [0x22d8, 0x22dc, 0x22e4, 0x22e0]:
				m.w32(f + a, m.u32(at + k))
				k += 4
	var nib := (m.u32(f + 0x22d8) & 0x3c00) >> 10
	var pnib := (m.u32(f + 0x22dc) & 0x3c00) >> 10
	var d: int = NIBBLE_DIR[nib]
	var pd: int = NIBBLE_DIR[pnib]
	m.w32(f + 0x2300, pnib)
	m.w32(f + 0x22f8, nib)
	m.w32(f + 0x22f0, d)
	m.w32(f + 0x22fc, pd)
	var steps := 0
	var cp := m.u32(f + 0x234c)
	if cp == 0 or not m.has(cp + 7) or m.u8(cp + 7) != 6:
		var n := 2
		var o := m.u32(f + F_OPP)
		var sees := view_eye.is_valid() and o != 0
		if ctrl <= 1:
			var side := m.s8(f + F_SLOT)
			if sees and gs32(G_NEAR + 4 * side) == 0:
				# FUN_001a6560: the side on the screen's left (its free and player-watch cameras, which give 0, are not here)
				var left := screen_order(f, o) if side == 0 else screen_order(o, f)
				m.w8(f + 0x22c7, int(left == side))
			n = 2 if m.u8(f + 0x22c7) != 0 else 6
		elif sees:
			m.w8(f + 0x22c7, screen_order(o, f))
		var away := m.u8(f + 0x239f) if m.u8(f + 0x23a0) != 0 else m.u8(f + 0x237a)
		steps = n
		if away != 0:
			steps = 6 if n != 6 else 2
		set_flag(f, 0x1a, int(steps == 6), 4)
	for k in steps:
		d = TURN_DIR[d]
		pd = TURN_DIR[pd]
	m.w32(f + 0x230c, DIR16[d])
	m.w32(f + 0x2314, DIR16[pd])
	m.w32(f + 0x2304, d)
	m.w32(f + 0x2310, pd)
	if ctrl == 0 or ctrl == 0x2d:
		for a in [0x22e8, 0x22ec, 0x22f8, 0x22f0, 0x2300, 0x22fc, 0x2304, 0x230c, 0x2310, 0x2314]:
			m.w32(f + a, 0)
	else:
		var port := m.u8(f + 0x22c2)
		m.w32(f + 0x22e8, decode_buttons(ctrl, port, m.u32(f + 0x22d8)))
		m.w32(f + 0x22ec, decode_buttons(ctrl, port, m.u32(f + 0x22dc)))


## FUN_0022c5b0: the view eye's side of the floor line from `b` to `a` (their +0x4450 / +0x4458); for (P1, P2) 0 while P1 is on
## the screen's left.
func screen_order(a: int, b: int) -> int:
	var eye: Vector3 = view_eye.call()
	var x := m.f32(b + 0x4450)
	var z := m.f32(b + 0x4458)
	return int((m.f32(a + 0x4450) - x) * (eye.z - z) - (m.f32(a + 0x4458) - z) * (eye.x - x) > 0.0)


## sc3_pad_remap_buttons (A10 0x1fda98, B03 0x1fd5b0): a player's decoded word: the raw word's Start and direction bits as they
## are, and the buttons by the port's 12 assignments (0x55b730: the masks 0x42ef18, the values 0x42ef48).  FUN_001fd670 sets
## them to one default for both ports and nothing calls the function that would change them (FUN_001fd630) [C code].  So a
## player's history words hold 0x400 .. 0x2000 too, which button patterns with an "all of" part can match (MotionQuery.btn_match).
const PLAYER_TYPES := [1, 4, 0x1e, 0x1f, 0x28, 0x29]    # +0x2318: read_pad's switch sends these to its default
const LAST_AI_TYPE := 99
const PLAYER_KEPT := 0xbc00
const PLAYER_REMAP := {0x10: 7, 0x20: 4, 0x40: 8, 0x80: 4, 0x100: 2, 0x200: 1, 0x400000: 1, 0x800000: 1, 0x1000000: 2, 0x2000000: 2}


static func player_buttons(port: int, p: int) -> int:
	if port > 1:
		return 0
	var b := p & PLAYER_KEPT
	for bit in PLAYER_REMAP:
		if p & bit:
			b |= PLAYER_REMAP[bit]
	return b


## read_pad's switch on the control type `ctrl` (+0x2318): which of the two decodes the raw word `p`.
static func decode_buttons(ctrl: int, port: int, p: int) -> int:
	return player_buttons(port, p) if ctrl in PLAYER_TYPES or ctrl > LAST_AI_TYPE else pad_buttons(p)


## sc3_pad_to_buttons (A10 0x1d7ff8, B03 0x1d7fd8): a computer's: A 0x200 -> 1, B 0x100 -> 2, K 0x80 / 0x20 -> 4, G 0x40 -> 8,
## 0x8000 -> 0x10.
static func pad_buttons(p: int) -> int:
	var b := 1 if p & 0x200 else 0
	if p & 0x100:
		b |= 2
	if p & 0xa0:
		b |= 4
	if p & 0x40:
		b |= 8
	if p & 0x8000:
		b |= 0x10
	return b


## FUN_001d8490 [B03 0x1d8470]: the input history empty (its index, count and 320 entries to 0).  Its callers: the fighter's
## reset FUN_001d6918 (FighterMotion.round_init), the round set-up FUN_001b13a8, phase 0x1c's restart, phase 3's frame 0
## (RoundFlow.input_clear), a challenger's window FUN_001a8898 and CONSUME_COMMAND without an argument (docs/07 6.6).
static func clear_history(mem: EeMem, f: int) -> void:
	mem.w32(f + 0x2a8c, 0)
	mem.w32(f + 0x2a90, 0)
	for k in 320 * 6:
		mem.w16(f + 0x2a94 + 2 * k, 0)


## FUN_001d8548 [B03 0x1d8528]: the 120 command budgets +0x299c to 0 (the reset FUN_001d6918, phase 3's frame 0, a challenger's
## window).
static func clear_budgets(mem: EeMem, f: int) -> void:
	for k in 0x78:
		mem.w16(f + 0x299c + 2 * k, 0)


## sc3_fighter_pad_aux (0x1d84d0): the decoded words into the next of the 320 history entries.
func push_history(f: int) -> void:
	var i := m.s32(f + 0x2a8c) + 1
	m.w32(f + 0x2a8c, 0 if i > 0x13f else i)
	m.w32(f + 0x2a90, m.s32(f + 0x2a90) + 1)
	var e := f + m.s32(f + 0x2a8c) * 0xc + 0x2a94
	var at := [0x22e8, 0x22ec, 0x2304, 0x230c, 0x22f0, 0x22f8]
	for k in 6:
		m.w16(e + 2 * k, m.u16(f + at[k]))


## sc3_fighter_task_1st's start (a loaded fighter, +0x2340): blend channel 7 = twice the fighter's share of the two weights
## (FUN_001d5c60: fighter-info +4 in kg, 1 without the info), the opponent's mass base in the body push (WorldStep.mass).
func weight_share(f: int) -> void:
	if m.s32(f + 0x2340) == 0:
		return
	var w1 := _weight(f)
	var w2 := _weight(m.u32(f + F_OPP))
	set_blend_channel(f, EeMem.f((w1 + w1) / (w1 + w2)), -1.0, 7)


func _weight(f: int) -> float:
	var info := m.u32(f + 0x234c)
	return float(m.s16(info + 4)) if info != 0 and m.has(info + 4, 2) else 1.0


## FUN_001e6490: value 0xb and the guard mode +0x4008 from value 8 (+0x258a).
func guard_state(f: int) -> void:
	var v := m.u16(f + 0x258a)
	var mode := 1
	if v == 5:
		mode = 0
	elif v == 6:
		mode = 1
	elif v == 7:
		mode = 2
	elif v == 8:
		mode = 3
	elif m.s16(f + 0x25b8) != 1:
		if m.u8(f + 0x2390) == 0 and m.u8(f + 0x2374) == 0:
			set_value(f, 0xb, 1, 4)
			mode = 0
		else:
			set_value(f, 0xb, 2, 4)
			mode = 1
	m.w32(f + 0x4008, mode)


## The knockback rows (DAT_0041a664 -> 0x426bb8, KB_ROW bytes per kind 1..3): +0x68 s32 frames before the slide may start
## (kind 1) or the push gives up (kinds 2 / 3), +0x6c the rise factor of kind 1, +0x70 the speed cap of kinds 2 / 3, +0x74 /
## +0x78 / +0x7c the decays of +0x3af0 / +0x3af4 / +0x3af8; the impulses (turn, speed, cap factor) at +0x80 + 0xc x the hit's
## index (+0x2304; they run on into the next kind's row); kind 1's cap base at +0x54 + 0x10 x the stance class +0x3a5c.
const KB_ROW := 0x90
const KB_FRAMES := 0x68
const KB_IMPULSE := 0x80
const KB_IMPULSE_SIZE := 0xc
const KB_CAP1 := 0x54
## DAT_0042a218: the knockback's tilt (x, y turns) by the hit direction (+0x22f8 & 0xf), FUN_001e6e10.
const KB_TILT := [[0.0, 0.0], [0.0, 0.0229999982], [0.0, -0.0229999982], [0.0, 0.0],
	[-0.0229999982, 0.0], [-0.0159999989, 0.0159999989], [-0.0159999989, -0.0159999989], [0.0, 0.0],
	[0.0229999982, 0.0], [0.0159999989, 0.0159999989], [0.0159999989, -0.0159999989], [0.0, 0.0],
	[0.0, 0.0], [-0.0277777761, 0.0], [0.0, -0.111111104], [0.0, 0.111111104]]


## FUN_001e7188 (sc3_fighter_task_1st, before the integration): the hit knockback the hit reaction starts (FUN_001e6f20:
## +0x3ad8 = kind 1..3, value 0xd = 1 / 5 / 7, +0x3af0 / +0x3af4 / +0x3af8 = 1).  It ends (kind, push, value 0xd = 0) in the
## states 0x11 / 0x12, with flag 0x23bf, kind 1 off the ground flags (0x2382 / 0x2390 / 0x2374), kind 2 without 0x237f, kind 3
## at value 0x14 (+0x25a6) 9 or 0 on the ground.  The push +0x3ae0 / +0x3ae8 (added to x / z by the integration) decays by
## +0x3af4; value 0xd: 1 -> 2 once +0x3ac0 reaches the row's frames and the rise +0x3ab4 x row +0x6c exceeds the y speed,
## 2 -> 3 at the first impulse, 3 tilts the anchor (FUN_001e6e10) and pushes; 5 / 7 push with the hit's impulse until one
## gives speed (-> 6 / 8 keeping the index in +0x3adc) or the frames run out.  +0x3ac0 / +0x3ac4 count while flag 0x237e.
func knockback(f: int) -> void:
	var kind := m.s32(f + 0x3ad8)
	var row := gs32(0x41a664) + KB_ROW * kind
	var st := m.u16(f + 0x2586)
	if (st > 0x10 and st < 0x13) or m.u8(f + 0x23bf) != 0:
		_knockback_end(f)
		return
	match kind:
		0:
			return
		1:
			if m.u8(f + 0x2382) == 0 and m.u8(f + 0x2390) == 0 and m.u8(f + 0x2374) == 0:
				_knockback_end(f)
		2:
			if m.u8(f + 0x237f) == 0:
				_knockback_end(f)
		3:
			var v := m.s16(f + 0x25a6)
			if v == 9 or (v == 0 and m.u8(f + 0x2383) == 0):
				_knockback_end(f)
	var k := m.f32(f + 0x3af4)
	m.wf(f + 0x3ae0, StageAnim.chop(m.f32(f + 0x3ae0) * k))
	m.wf(f + 0x3ae8, StageAnim.chop(m.f32(f + 0x3ae8) * k))
	var frames_out := m.s32(f + 0x3ac0) >= m.s32(row + KB_FRAMES)
	match m.u16(f + 0x258e):
		1:
			if frames_out and StageAnim.chop(m.f32(f + 0x3ab4) * m.f32(row + 0x6c)) > m.f32(f + 0x4474):
				set_value(f, 0xd, 2, 4)
		2:
			if knockback_push(f, m.s32(f + 0x3ad8), m.s32(f + 0x2304)):
				set_value(f, 0xd, 3, 4)
		3:
			knockback_turn(f)
			knockback_push(f, m.s32(f + 0x3ad8), m.s32(f + 0x2304))
		5, 7:
			if knockback_push(f, m.s32(f + 0x3ad8), m.s32(f + 0x2304)):
				set_value(f, 0xd, m.u16(f + 0x258e) + 1, 4)
				m.w32(f + 0x3adc, m.s32(f + 0x2304))
			elif frames_out:
				_knockback_end(f)
		6, 8:
			knockback_push(f, m.s32(f + 0x3ad8), m.s32(f + 0x3adc))
	if m.u8(f + 0x237e) != 0:
		m.w32(f + 0x3ac0, m.s32(f + 0x3ac0) + 1)
		m.w32(f + 0x3ac4, m.s32(f + 0x3ac4) + 1)


func _knockback_end(f: int) -> void:
	m.w32(f + 0x3ad8, 0)
	m.wf(f + 0x3ae0, 0.0)
	m.wf(f + 0x3af4, 0.0)
	m.wf(f + 0x3ae8, 0.0)
	set_value(f, 0xd, 0, 4)


## FUN_001e6fa8: impulse `idx` of the kind's row adds speed x +0x3af0 along (its turn + the camera's yaw DAT_00419dd8, half a
## turn more for side 2 and with flag 0x239f) to the push, which is capped (kind 1: the impulse's factor x +0x3af8 x the stance
## class's base; else the row's cap x +0x3af8); a push that moves decays +0x3af0 / +0x3af4 / +0x3af8 by the row.  Returns
## whether it moves.  While +0x39d8 is set the push halves instead.  On the EE's FPU, sine and cosine FUN_00100ae0 (B03 0x1e6ac0).
func knockback_push(f: int, kind: int, idx: int) -> bool:
	if m.s32(f + 0x39d8) != 0:
		m.wf(f + 0x3ae0, StageAnim.chop(m.f32(f + 0x3ae0) * 0.5))
		m.wf(f + 0x3ae8, StageAnim.chop(m.f32(f + 0x3ae8) * 0.5))
		return false
	var tbl := gs32(0x41a664)
	var row := tbl + KB_ROW * kind
	var imp := row + KB_IMPULSE + KB_IMPULSE_SIZE * idx
	var speed := StageAnim.chop(m.f32(imp + 4) * m.f32(f + 0x3af0))
	var turn := StageAnim.fpu_add(m.f32(imp), gf(0x419dd8))
	if m.s8(f + F_SLOT) != 0:
		turn = StageAnim.fpu_add(turn, 0.5)
	if m.u8(f + 0x239f) != 0:
		turn = StageAnim.fpu_add(turn, 0.5)
	var sc := VuTrig.sincos(turn)
	var x := StageAnim.fpu_add(m.f32(f + 0x3ae0), StageAnim.chop(speed * sc.y))
	var z := StageAnim.fpu_add(m.f32(f + 0x3ae8), StageAnim.chop(speed * sc.x))
	m.wf(f + 0x3ae0, x)
	m.wf(f + 0x3ae8, z)
	var length := WorldStep.flat(x, z)
	var b := m.f32(f + 0x3af8)
	var cap := 0.0
	if kind == 1:
		cap = StageAnim.chop(StageAnim.chop(m.f32(imp + 8) * b) * m.f32(tbl + KB_CAP1 + 0x10 * m.s32(f + 0x3a5c)))
	else:
		cap = StageAnim.chop(m.f32(row + 0x70) * b)
	if cap < length:
		var r := EeMem.div(cap, length)
		m.wf(f + 0x3ae0, StageAnim.chop(x * r))
		m.wf(f + 0x3ae8, StageAnim.chop(z * r))
	if length == 0.0:
		return false
	m.wf(f + 0x3af0, StageAnim.chop(m.f32(f + 0x3af0) * m.f32(row + 0x74)))
	m.wf(f + 0x3af4, StageAnim.chop(m.f32(f + 0x3af4) * m.f32(row + 0x78)))
	m.wf(f + 0x3af8, StageAnim.chop(b * m.f32(row + 0x7c)))
	return true


## FUN_001e6e10 [B03 0x1e6928]: the stick turns a launched body on the screen: the anchor matrix +0x43e0 tilts by
## KB_TILT[+0x22f8 & 0xf] (Euler x, y) about the axes of the drawn view (`view`: the render context's +0x44c, the frame before's
## camera with its shake), in the frame of the placement (matrix-array slot 0), its row 3 the placement's.
func knockback_turn(f: int) -> void:
	var t: Array = KB_TILT[m.u32(f + 0x22f8) & 0xf]
	_turn_anchor(f, view.basis.transposed() * StageAnim.euler(t[0], t[1], 0.0) * view.basis)


## The anchor matrix +0x43e0 turned by `turn` (a world rotation) in the frame of the placement: slot 0's transpose x turn x
## slot 0 x the anchor (FUN_00101110's row 3 is its first factor's).
func _turn_anchor(f: int, turn: Basis) -> void:
	var a := matrix_at(f + 0x54d0 + m.s32(f + 0xb90) * 0x4000)
	put_matrix(f + 0x43e0, Transform3D(a.basis.transposed() * turn * a.basis * matrix_at(f + 0x43e0).basis, a.origin))


## An engine row-vector 4x4 in memory <-> Transform3D (basis columns = rows, translation = row 3).
func matrix_at(a: int) -> Transform3D:
	var row := func(i: int) -> Vector3: return Vector3(m.f32(a + 16 * i), m.f32(a + 16 * i + 4), m.f32(a + 16 * i + 8))
	return Transform3D(Basis(row.call(0), row.call(1), row.call(2)), row.call(3))


func put_matrix(a: int, t: Transform3D) -> void:
	for i in 3:
		_put3(a + 16 * i, t.basis[i])
	_put3(a + 48, t.origin)


## FUN_001d92c0: the point the fighter tracks (+0x3b20, eased toward the opponent's body point +0x4450 at +0x2608 x opponent
## +0x260c), its distance +0x3b30 and bearing +0x3b34 (kept when nearer than 0.3 m), the relative bearing +0x3b38, then the
## tracking turn (FUN_001e3b40); under a throw the bearing loses the throw clip's base turn; DAT_00523a10[side] = nearer than
## 0.3 m.  Unless thrown (+0x2384 with +0x2586 0, 2 or 3) the hit-side class +0x3b4c (0 front, 1 right, 2 left, 3 back) is
## the bucket `min(15 - (min(int(wrap(+0x3b38) x 4096), 0x7ff) >> 7), 31)` of the row (+0x4398) of table 0x4270f0 picked by the
## character info +0x24 (+0x26 with flag 0x13 or 0x22).  In the EE's arithmetic (rounded toward zero, the arc tangent
## FUN_00100c28): two fighters exactly on a line then bear on each other by +-2^-26, whose sign sets the flags 0xb / 0x2e.
func relation(f: int) -> void:
	var o := m.u32(f + F_OPP)
	if o == 0:
		return
	var k := StageAnim.chop(m.f32(f + 0x2608) * m.f32(o + 0x260c))
	var tgt := Vector3(m.f32(o + 0x4450), m.f32(o + 0x4454), m.f32(o + 0x4458))
	if m.s16(o + 0x25b8) == 1:
		var mats := o + m.s32(o + 0xb90) * 0x4000
		tgt = Vector3(m.f32(mats + 0x5a40), m.f32(mats + 0x5a44), m.f32(mats + 0x5a48))
		k *= 0.5
		m.wf(o + 0x3d70, m.f32(o + 0x3d70) + (tgt.x - m.f32(o + 0x3d70)) * 0.19999999)
		m.wf(o + 0x3d74, 4.0)
		m.wf(o + 0x3d78, m.f32(o + 0x3d78) + (tgt.z - m.f32(o + 0x3d78)) * 0.19999999)
	for i in 3:
		var v := m.f32(f + 0x3b20 + 4 * i)
		m.wf(f + 0x3b20 + 4 * i, StageAnim.fpu_add(v, StageAnim.chop(StageAnim.fpu_add(tgt[i], -v) * k)))
	var dz := StageAnim.fpu_add(m.f32(f + 0x3b28), -m.f32(f + 0x4458))
	var dx := StageAnim.fpu_add(m.f32(f + 0x3b20), -m.f32(f + 0x4450))
	m.wf(f + 0x3b30, sqrt(StageAnim.fpu_add(StageAnim.chop(dx * dx), StageAnim.chop(dz * dz))))   # SQRT.S to the nearest
	var b := MotionQuery.wrap_turn(StageAnim.fpu_add(VuTrig.atan_t(dx, dz), -m.f32(f + F_FACING)))
	if m.u8(f + 0x238c) != 0:                       # under a throw: less the throw clip's base turn (pose layer 2)
		var lb := f + F_LAYERS + PL_SIZE * 2
		b = StageAnim.fpu_add(b, -(root_base.call(m.u32(lb), m.s32(lb + 4)) if root_base.is_valid() else 0.0))
	var near := g(G_NEAR) + 4 * m.s8(f + F_SLOT)
	if m.has(near, 4):
		m.w32(near, int(m.f32(f + 0x3b30) <= 0.29999998))
	if m.f32(f + 0x3b30) > 0.29999998:
		m.wf(f + 0x3b34, b)
	m.wf(f + 0x3b38, StageAnim.fpu_add(m.f32(f + 0x3b34), -m.f32(f + 0x16f4)))
	var thrown := m.u16(f + 0x2586)
	if m.u8(f + 0x2384) == 0 or not (thrown == 0 or thrown == 2 or thrown == 3):
		var info := m.u32(f + 0x234c)
		var row := 0
		if m.has(info + 0x24, 4):
			row = m.s16(info + (0x26 if m.u8(f + 0x2373) != 0 or m.u8(f + 0x2382) != 0 else 0x24))
		m.w32(f + 0x4398, g(SIDE_TABLE_AT) + row * 0x20)
		var q := int(MotionQuery.wrap_turn(m.f32(f + 0x3b38)) * 4096.0)  # cvt.w.s: toward zero
		var bucket := mini(0xf - (mini(q, 0x7ff) >> 7), 0x1f)            # pminw / sra / pminw
		m.w32(f + 0x3b4c, SIDE_TABLE[clampi(row, 0, SIDE_TABLE.size() - 1)][bucket])
	track(f)


## FUN_001e3b40: the tracking turn: toward the bearing (+0.5 when backturned by flag 0xa unless 0x28) by at most 1/6 turn a
## frame (1/90 in state +0x25b8 = 1, 1/36 with flag 0x1b there) times the tracking strength +0x432c (ramped by +0x4334 over
## +0x4328 frames), mode +0x4338: 0 limits the scaled angle, 1 scales the limit, else no turn.
func track(f: int) -> void:
	var t := m.f32(f + 0x3b34)
	if m.u8(f + 0x2398) == 0 and m.u8(f + 0x237a) != 0:
		t = StageAnim.fpu_add(t, 0.5)
	var w := MotionQuery.wrap_turn(EeMem.f(t))
	if m.u8(f + 0x238c) != 0 and m.u8(f + 0x2384) == 0:
		return
	m.wf(f + 0x3b3c, MotionQuery.wrap_turn(w))
	if m.s32(f + 0x4328) < 1:
		m.wf(f + 0x432c, m.f32(f + 0x4330))
	else:
		m.wf(f + 0x432c, clampf(StageAnim.fpu_add(m.f32(f + 0x432c), m.f32(f + 0x4334)), 0.0, 1.0))
		m.w32(f + 0x4328, m.s32(f + 0x4328) - 1)
	var s := m.f32(f + 0x432c)
	var sv := s
	var a := m.u32(f + F_ATTACK)
	if a != 0 and m.u16(a + 0x34) & 0x20 and m.u8(f + 0x23a9) != 0:
		sv = maxf(s, 0.19999999)
	var lim := 0.16666666
	if m.s16(f + 0x25b8) == 1:
		lim = 0.027777776 if m.u8(f + 0x238b) != 0 else 0.01111111
	var mode := m.s32(f + 0x4338)
	var x := m.f32(f + 0x3b3c)
	var out := 0.0
	if mode == 0:
		x = StageAnim.chop(x * sv)
		out = minf(lim, x) if x >= 0.0 else maxf(-lim, x)
	elif mode == 1:
		lim = StageAnim.chop(EeMem.f(lim) * s)
		out = minf(lim, x) if x >= 0.0 else maxf(-lim, x)
	m.wf(f + 0x3b40, out)
	turn(f, m.f32(f + 0x3b40))
	yaw_word(f)


## FUN_001e37a0: turn by `t` turns: the facing +0x43d4 and +0x439c gain it, the bearings +0x3b34 / +0x3b38 lose it (wrapped),
## then the side flags (FUN_001e3930).
func turn(f: int, t: float) -> void:
	var d := MotionQuery.wrap_turn(t)
	for a in [F_FACING, 0x439c]:
		m.wf(f + a, MotionQuery.wrap_turn(StageAnim.fpu_add(m.f32(f + a), d)))
	for a in [0x3b34, 0x3b38]:
		m.wf(f + a, MotionQuery.wrap_turn(StageAnim.fpu_add(m.f32(f + a), -d)))
	side_flags(f)


## FUN_001c5f00's root yaw: per pose layer with a slot mask (+0x10) whose clip stores the root slot (FUN_001c39c8 channel
## type 0x13), a = wrap(the clip's base turn + the sampled yaw) and b = wrap(a + the layer's +0x94) (DAT_00426aa0 / aa4);
## layer 0 sets them, a higher layer blends them by its slot-1 weight +0x18 (each unwrapped toward the
## new value: a by more than 1/2 or down to -1/2, b by more than 1/2 or below -1/2), a layer without slot 1 in its mask puts back
## the pair from before it; the pose object (fighter +0x1180) keeps
## them at +0x570 / +0x574 = fighter +0x16f0 / +0x16f4 (the root yaw of FUN_001e3778 and FUN_001d92c0).  Every layer with a
## slot mask also stores the global a in its +0x9c after its sampling, before the blend (FUN_001c5f00, B03 0x1c5ed8): command 13
## FACE(-1) reads it when a motion starts, so the facing takes over the yaw the last clip left (motion_world2 set 10 frame 229);
## regression: the port kept the blended yaw, and a fighter thrown down turned on the ground while the throw's clip faded (motion_pads4 set 3 frames
## 850 .. 863).
func pose_yaw(f: int) -> void:
	for l in PLAYERS:
		var lb := f + F_LAYERS + PL_SIZE * l
		var mask := m.u64(lb + 0x10)
		if mask == 0 or not root_keys.is_valid():
			continue
		var keys: RootKeys = root_keys.call(m.u32(lb), m.s32(lb + 4))
		if keys == null:
			m.wf(lb + 0x9c, pose_yaws.x)               # a layer in use keeps the global yaw a, sampled or not
			continue
		var base: float = root_base.call(m.u32(lb), m.s32(lb + 4)) if root_base.is_valid() else 0.0
		var a := keys.yaw_at(m.f32(lb + 8), base)
		var b := RootKeys.wrap_round(StageAnim.fpu_add(a, m.f32(lb + 0x94)))
		m.wf(lb + 0x9c, a)                              # command 13 FACE(-1) turns by it (motion_cmd.gd)
		if l > 0 and mask & 1 == 0:                     # layer 0 is not masked
			continue
		if l > 0:
			var w := m.f32(lb + 0x18)
			var pa := pose_yaws.x
			var da := StageAnim.fpu_add(pa, -a)
			if da > 0.5:
				pa = StageAnim.fpu_add(pa, -1.0)
			elif da <= -0.5:
				pa = StageAnim.fpu_add(pa, 1.0)
			var pb := pose_yaws.y
			var db := StageAnim.fpu_add(pb, -b)
			if db > 0.5:
				pb = StageAnim.fpu_add(pb, -1.0)
			elif db < -0.5:
				pb = StageAnim.fpu_add(pb, 1.0)
			var rest := StageAnim.fpu_add(1.0, -w)
			a = RootKeys.wrap_round(StageAnim.fpu_add(StageAnim.chop(a * w), StageAnim.chop(pa * rest)))
			b = RootKeys.wrap_round(StageAnim.fpu_add(StageAnim.chop(b * w), StageAnim.chop(pb * rest)))
		pose_yaws = Vector2(a, b)
	m.wf(f + 0x16f0, pose_yaws.x)
	m.wf(f + 0x16f4, pose_yaws.y)


## FUN_001e3778: +0x439c = facing + the root yaw (+0x16f4); +0x43a0 = 0 unless under a throw.
func yaw_word(f: int) -> void:
	m.wf(f + 0x439c, StageAnim.fpu_add(m.f32(f + F_FACING), m.f32(f + 0x16f4)))
	if m.u8(f + 0x238c) == 0:
		m.wf(f + 0x43a0, 0.0)


## FUN_001e3930: flags 0xa / 0x2f = the opponent more than a quarter turn off the facing / the relative bearing.
func side_flags(f: int) -> void:
	if gs16(RoundFlow.G_PAUSED) != 0:              # a halfword (`lh`): the memory profile G_MODE, 1 in a running bout, lies beside it
		return
	var thrown := m.u8(f + 0x238c)
	var skip := m.u8(f + 0x2438) != 0 if thrown == 0 else m.f32(f + 0x420) - m.f32(f + 0x418) < 5.0
	if skip:
		return
	var b := MotionQuery.wrap_turn(StageAnim.fpu_add(m.f32(f + 0x3b34), m.f32(f + 0x43a0)))
	set_flag(f, 10, 1 if absf(b) > 0.25 else 0, 4)
	b = MotionQuery.wrap_turn(StageAnim.fpu_add(m.f32(f + 0x3b38), m.f32(f + 0x43a0)))
	set_flag(f, 0x2f, 1 if absf(b) > 0.25 else 0, 4)
	if thrown != 0:
		set_flag(f, 10, m.u8(f + 0x239f), 4)
	if m.s16(f + 0x25b8) == 1:
		set_flag(f, 10, 0, 4)
		set_flag(f, 0x2f, 0, 4)


## The root slot of pose layer l at its time (FUN_001c8718 for one layer, before the facing): the clip's sample turned by its
## base turn and the layer's yaw offset +0x98 (+0x94 turns the body (FighterPose), not the translation) and scaled by the
## layer's axis mask (+0xa0..+0xa8).  The turn by the pose object's angles +0x4c0 .. is one by 0
## (root_motion clears them first), which is not quite the identity (VuTrig.turn_y).
func layer_root(f: int, l: int) -> Vector3:
	if l < 0 or not root_keys.is_valid():
		return Vector3.ZERO
	var lb := f + F_LAYERS + PL_SIZE * l
	var keys: RootKeys = root_keys.call(m.u32(lb), m.s32(lb + 4))
	if keys == null:
		return Vector3.ZERO
	var base: float = root_base.call(m.u32(lb), m.s32(lb + 4)) if root_base.is_valid() else 0.0
	var s := keys.pos_at(m.f32(lb + 8), StageAnim.fpu_add(base, m.f32(lb + 0x98)))
	return VuTrig.rows_mul(VuTrig.euler_rows(Vector3.ZERO), Vector3(s.x * m.f32(lb + 0xa0), s.y * m.f32(lb + 0xa4), s.z * m.f32(lb + 0xa8)))


## The previous-frame copy and delta of the status flags (1 set, 0xff cleared) and the values' low bytes.
func flag_deltas(f: int) -> void:
	for i in FLAGS:
		var now := m.u8(f + F_FLAGS + i)
		var was := m.u8(f + F_FLAGS_PREV + i)
		m.w8(f + F_FLAGS_DELTA + i, 0 if was == now else (0xff if now == 0 else 1))
		m.w8(f + F_FLAGS_PREV + i, now)


func value_snapshot(f: int) -> void:
	for i in 0x2d:
		m.w8(f + 0x25ce + i, m.u8(f + F_VALUES + 2 * i))


## FUN_001e9400.
func stun_clock(f: int) -> void:
	var s := m.f32(f + 0x3a48)
	if s > 0.0:
		m.wf(f + 0x3a4c, s)
		m.wf(f + 0x3a48, maxf(s - m.f32(f + 0x3a50), 0.0))
	m.wf(f + 0x3a50, 0.0)


## FUN_001e4b38: +0x4348 (the inertia / root motion scale) eases toward 1, slower while the fighters are close in phases 2..3.
func move_scale(f: int) -> void:
	if gs32(G_SCENE) != SCENE_SELECT:
		if gs16(G_MODE) == 2:
			m.wf(f + 0x4348, 0.0)
			for l in 4:
				for k in 3:
					m.wf(f + F_LAYERS + PL_SIZE * l + 0xa0 + 4 * k, 0.0)
			return
		var ph := gs32(G_PHASE)
		if ph < 4 and ph > 1:
			var s := 1.0
			if m.u8(f + 0x2376) != 0 and m.u8(f + 0x2375) == 0:
				var d := clampf(m.f32(f + 0x3b30), 1.0, 1.3)
				s = EeMem.f(1.0 - ((0.29999995 - (d - 1.0)) * 0.100000024) / 0.29999995)
			if m.u8(f + 0x237e) == 0:
				var v := EeMem.f(m.f32(f + 0x4348) + (s - m.f32(f + 0x4348)) * 0.5)
				m.wf(f + 0x4348, v)
				if v < 0.98999995:
					return
	m.wf(f + 0x4348, 1.0)


## integrate's constants: 0x3f666666, 0x3f4ccccc, 0x3f199999, 0x3f7fbe76, 0xbf199999.
static var WATER_DAMP := StageAnim.f32(0.9)
static var WATER_FALL := EeMem.f(0.79999995)
static var FLOAT_FALL := EeMem.f(0.59999996)
static var RISE_MAX := EeMem.f(0.99899995)
static var FALL_MAX := EeMem.f(-0.59999996)


## FUN_001e4090 without the training-mode and drift terms: x z += inertia x scale + script velocity + push (+0x3ae0); y +=
## (inertia y + script y) clamped to -0.6 .. 0.999 per tick, gravity into inertia y while flag 0x1f; the water case
## (flag 0x34) damps; positions are clamped to +-100 / -40 .. 20.  Before the move the hit's spin turns the anchor (`_spin`).
## The sums and products round toward zero as the EE's FPU does (0x1e4008 .. 0x1e4130): on a coordinate of 7 m a sum loses up to
## 0.5 um a frame, which the nearest value does not, and a bout of 1500 frames was a millimetre off (ai_standard2.json).
func integrate(f: int) -> void:
	var t := tick()
	_spin(f)
	if m.u8(f + 0x23a4) != 0:
		m.wf(f + 0x4470, StageAnim.chop(m.f32(f + 0x4470) * WATER_DAMP))
		m.wf(f + 0x4478, StageAnim.chop(m.f32(f + 0x4478) * WATER_DAMP))
		m.wf(f + 0x4474, StageAnim.chop(StageAnim.fpu_add(m.f32(f + 0x4474), -m.f32(f + 0x4380)) * WATER_FALL))
		for k in [0, 4, 8]:                             # VU0: FUN_00102eb0, FUN_00102df0
			m.wf(f + F_POS + k, StageAnim.chop_add(m.f32(f + F_POS + k), StageAnim.chop(m.f32(f + F_INERTIA + k) * t)))
	else:
		var sc := m.f32(f + 0x4348)
		for k in [0, 8]:
			var v := StageAnim.fpu_add(StageAnim.chop(m.f32(f + F_INERTIA + k) * sc), m.f32(f + 0x4480 + k))
			v = StageAnim.fpu_add(v, m.f32(f + 0x3ae0 + k))
			m.wf(f + F_POS + k, StageAnim.fpu_add(m.f32(f + F_POS + k), v))
		var iy := m.f32(f + 0x4474)
		var vy := StageAnim.fpu_add(iy, m.f32(f + 0x4484))
		var st := m.s16(f + 0x2586)
		if st != 0x11:
			if st == 0x12:
				m.wf(f + 0x4424, StageAnim.fpu_add(m.f32(f + 0x4424), StageAnim.chop(vy * t)))
				if m.u8(f + 0x238f) != 0:
					var g := StageAnim.chop(StageAnim.chop(m.f32(f + 0x4380) * FLOAT_FALL) * t)
					m.wf(f + 0x4474, StageAnim.fpu_add(iy, -g))
			else:
				vy = minf(vy, RISE_MAX) if vy > 0.0 else maxf(vy, FALL_MAX)
				m.wf(f + 0x4424, StageAnim.fpu_add(m.f32(f + 0x4424), StageAnim.chop(vy * t)))
				if m.u8(f + 0x238f) != 0:
					m.wf(f + 0x4474, StageAnim.fpu_add(iy, StageAnim.chop(-m.f32(f + 0x4380) * t)))
	m.wf(f + 0x4420, clampf(m.f32(f + 0x4420), -100.0, 100.0))
	m.wf(f + 0x4428, clampf(m.f32(f + 0x4428), -100.0, 100.0))
	m.wf(f + 0x4424, clampf(m.f32(f + 0x4424), -40.0, 20.0))


## FUN_001e4090 [B03 0x1e3ba8], its first part: flag 0x47 drops the anchor (+0x20a4); else a hit's spin +0x3afc (the knockback
## group's speed / 100, HitReact._direction) turns the anchor matrix +0x43e0 by speed / 72 turns about the axis +0x3b00 in the
## frame of the placement (matrix-array slot 0), its row 3 the placement's, and fades by 0.985 a frame.
func _spin(f: int) -> void:
	if m.u8(f + F_FLAGS + 0x47) != 0:
		m.w32(f + 0x20a4, 0)
		return
	var speed := m.f32(f + HitReact.SPIN)
	if speed <= 0.0:
		return
	var axis := Vector3(m.f32(f + HitReact.SPIN + 4), m.f32(f + HitReact.SPIN + 8), m.f32(f + HitReact.SPIN + 12))
	_turn_anchor(f, Basis(axis / axis.length(), speed * SPIN_STEP * TAU))
	m.wf(f + HitReact.SPIN, speed * SPIN_FADE)


## FUN_001df448's motion part: the players' weight ramps (FUN_001decd8: pose layer clip and time, the weight of slot 1
## for root mode 1), their yaw ramps (FUN_001b6b60), the lerp toward +0x4440 (FUN_001e3888), the motion-started marks cleared,
## the root slot's displacement into the position (FUN_001df050, `root_delta`), the frame counter +0x4384.
func pose_step(f: int) -> void:
	next_array(f)
	var any := false
	for p in PLAYERS:
		any = weight_ramp(f, p) or any
	m.w16(f + 0x834, 1 if any else 0)
	for p in PLAYERS:
		yaw_ramp(f, p)
		root_motion(f, p)
	lerp_position(f)
	m.w32(f + 0x43c, 0)
	m.w32(f + 0x34, 0)
	m.w32(f + FighterPose.F_IK, m.s16(f + 0x834))
	trail_fade(f)
	look_flags(f)
	if m.s16(f + 0x2582) == 1:                       # FUN_001e5068
		var v := 0.5 if m.u8(f + 0x2373) != 0 else 1.0
		m.wf(f + 0x466c, 0.7 if m.u8(m.u32(f + F_OPP) + 0x2373) != 0 else v)
	pose_yaw(f)                                      # FUN_001c5f00 (the pose evaluation)
	var was := m.f32(f + 0x439c)                     # after the pose: the yaw word again, the relative bearing follows it
	yaw_word(f)
	m.wf(f + 0x3b38, MotionQuery.wrap_turn(StageAnim.fpu_add(m.f32(f + 0x3b38), StageAnim.fpu_add(m.f32(f + 0x439c), -was))))
	m.w32(f + 0x4384, m.s32(f + 0x4384) + 1)


## FUN_001df400 [B03] at the head of the pose step FUN_001df440: the previous array +0xb98 = the current one, the next of the
## three becomes current (+0xb90 its index, +0xb94 it); the pose evaluation fills it (FighterMotion.write_arrays).  Before the
## blend's fade (trail_fade), so +0x20a0 names the last frame's array, which the blend at the leg pass's end moves toward.
func next_array(f: int) -> void:
	var k := (m.s32(f + 0xb90) + 1) % 3
	m.w32(f + 0xb98, m.u32(f + 0xb94))
	m.w32(f + 0xb90, k)
	m.w32(f + 0xb94, f + MATRIX_ARRAYS + 0x4000 * k)


## FUN_001e3e58: the pose blend's weights fade by +0x433c a frame (all slots the same), off below 1e-6; +0x20a0 = the
## previous matrices (PoseBlend's source).
func trail_fade(f: int) -> void:
	if m.u32(f + 0x3d90) == 0 or m.u32(f + 0x3db4) == 0:
		m.w64(f + 0x2098, 0)
	else:
		var w := m.f32(f + 0x2018) if m.u64(f + 0x2098) & 1 else 0.0
		w = maxf(StageAnim.fpu_add(w, -m.f32(f + 0x433c)), 0.0)
		if w >= 1e-06:
			for k in 0x20:
				m.wf(f + 0x2018 + 4 * k, w)
			m.w64(f + 0x2098, 0xffffffff)
		else:
			m.w64(f + 0x2098, 0)
	m.w32(f + 0x20a0, m.u32(f + 0xb98))


## FUN_001e50b8: the head's and the eyes' look targets (values 7 / 8, FighterPose.look).  Value 7: 0 none, 1 when free
## (FUN_001e4f20), 3 while the opponent is active, 5 / 6 a slot of the own / the opponent's matrix array (+0x4510), 2 the
## camera (`camera_eye`, the render context +0x480; value 1 too in the first 80 / 60 frames of the match-end window
## DAT_00419d4c for the human player's fighter DAT_00419dd0 / the other, the head unless +0x2320 = 5), others keep the target; the target defaults to the opponent's head (slot 5 of its current array,
## fighter +0xb90); +0x44f0 eases toward it by 0.6 (at once on the first frame) and goes to the pose object (+0x1d70; +0x1d80 /
## +0x1d82 = on, +0x1d8c = blend channel 13), flag 0x17 = on.  Value 8 the same for the eyes (+0x44d0 -> +0x44c0 by 0.3, at once
## in the first 8 frames; +0xee0, flag 0x18; 1: while both stand free).
func look_flags(f: int) -> void:
	if m.s32(f + 0x5350) != 5:
		return
	if m.u32(f + 0x3d90) == 0 or m.u32(f + 0x3db8) == 0:
		m.w16(f + 0x1d82, 0)
		m.w16(f + 0x1d80, 0)
		return
	var o := m.u32(f + F_OPP)
	var head := _slot_pos(o, LOOK_HEAD_SLOT)
	m.w16(f + 0x1d80, 1)
	m.wf(f + 0x1d8c, m.f32(f + 0x2630))
	m.w16(f + 0x1d82, 1)
	var on := 1
	var target := f + 0x4500
	match m.u16(f + 0x2582):
		0:
			on = 0
			_put3(target, head)
		1:
			on = 1 if _free(f) else 0
			_put3(target, head)
			if m.s16(f + 0x2320) != 5 and _camera_window(f):
				_put3(target, camera_eye)
		2:
			_put3(target, camera_eye)
		3:
			if m.s32(o + 0x2340) == 0:
				on = 0
			else:
				_put3(target, head)
		5:
			_put3(target, _slot_pos(f, m.s32(f + 0x4510)))
		6:
			_put3(target, _slot_pos(o, m.s32(f + 0x4510)))
	m.w16(f + 0x1d80, on)
	m.w16(f + 0x1d82, on)
	set_flag(f, 0x17, on, 4)
	_ease4(f + 0x44f0, target, 1.0 if m.s32(f + 0x4384) == 0 else LOOK_EASE)
	for k in 4:
		m.w32(f + 0x1d70 + 4 * k, m.u32(f + 0x44f0 + 4 * k))
	var eyes := 1
	var et := f + 0x44d0
	match m.u16(f + 0x2584):
		0:
			eyes = 0
		1:
			eyes = 0
			if m.s32(o + 0x2340) != 0:
				if gs32(G_SCENE) != SCENE_SELECT:
					var ph := gs32(G_PHASE)
					if not (ph < 8 and ph > 5) and m.u8(f + 0x2373) == 0 and m.u8(f + 0x2382) == 0 and m.u8(f + 0x2390) == 0 \
							and m.u8(f + 0x2374) == 0:
						eyes = int((m.u16(f + 10) >> 12) != 1)
				_put3(et, head)
				if _camera_window(f):
					_put3(et, camera_eye)
		2:
			_put3(et, camera_eye)
		3:
			if m.s32(o + 0x2340) != 0:
				_put3(et, head)
			else:
				eyes = 0
		5:
			_put3(et, _slot_pos(f, m.s32(f + 0x44e0)))
		6:
			_put3(et, _slot_pos(o, m.s32(f + 0x44e0)))
	set_flag(f, 0x18, eyes, 4)
	_ease4(f + 0x44c0, et, 1.0 if m.s32(f + 0x4384) < 8 else LOOK_EYES_EASE)


## The match-end window (FUN_0019e7b8 sets DAT_00419d4c, FUN_001a8898 counts DAT_0041a6d8 to 330 frames): the first
## FUN_001e5048 frames (0x50 for the human player's fighter DAT_00419dd0, 0x3c for the other) the looks of value 1 go to the
## camera.
func _camera_window(f: int) -> bool:
	return gs32(G_END_LOOK) != 0 and gs32(G_END_FRAME) < (LOOK_HUMAN if gs32(G_HUMAN) == f else LOOK_OTHER)


const G_END_LOOK := 0x419d4c
const G_END_FRAME := 0x41a6d8
const G_HUMAN := 0x419dd0                 # DAT_00419dd0: the one human player's fighter, 0 with two or none (FUN_001af6c8)
const G_COMPUTER := 0x419dcc              # DAT_00419dcc: the computer's fighter beside it
const G_INCUMBENT := 0x419dd4             # DAT_00419dd4: the player who held the cabinet (the versus winner, FUN_001ad178)
const LOOK_HUMAN := 0x50
const LOOK_OTHER := 0x3c
const LOOK_HEAD_SLOT := 5
const LOOK_EASE := 0.59999996             # 0x3f199999
const LOOK_EYES_EASE := 0.29999998        # 0x3e999999
const STUN_FACTOR := 1.0999999046325684    # 0x3f8ccccc: attack_setup's damage factor of the stun states 4 .. 6
const MATRIX_ARRAYS := 0x54d0              # fighter + 0x54d0 + 0x4000 k: the three matrix arrays, k = +0xb90


## The translation of matrix-array slot `s` in fighter `fi`'s current array.
func _slot_pos(fi: int, s: int) -> Vector3:
	var a := fi + MATRIX_ARRAYS + m.s32(fi + 0xb90) * 0x4000 + 0x40 * s + 0x30
	return Vector3(m.f32(a), m.f32(a + 4), m.f32(a + 8))


func _put3(a: int, v: Vector3) -> void:
	for k in 3:
		m.wf(a + 4 * k, v[k])


## FUN_00103080: a := (a - a k) + b k over the four floats (VU0 ACC steps).
func _ease4(a: int, b: int, k: float) -> void:
	for i in 4:
		var x := m.f32(a + 4 * i)
		m.wf(a + 4 * i, EeMem.f(EeMem.f(x - EeMem.f(x * k)) + EeMem.f(m.f32(b + 4 * i) * k)))


## FUN_001e4f20: the fighter stands free (no hit, throw, guard impact, special state; not in a bank-1 motion).
func _free(f: int) -> bool:
	if gs32(G_SCENE) == SCENE_SELECT or gs16(G_MODE) == 2:
		return false
	var ph := gs32(G_PHASE)
	if ph >= 6 and (ph < 8 or (ph < 0x16 and ph > 0x13)):
		return false
	for i in [0x2373, 0x238b, 0x2393, 0x23a9, 0x238c, 0x2382, 0x2379, 0x2390, 0x2374, 0x237e]:
		if m.u8(f + i) != 0:
			return false
	if m.u16(f + 0x257a) in [8, 9, 0x10, 0x11, 0x12, 0x13, 0x18]:
		return false
	return (m.u16(f + 10) >> 12) != 1


## FUN_001decd8.
func weight_ramp(f: int, p: int) -> bool:
	var pl := f + F_PLAYERS + PL_SIZE * p
	var lb := f + F_LAYERS + PL_SIZE * p
	if not channel_live(pl):
		m.w64(lb + 0x10, 0)                          # FUN_001c8f08(0, layer): the layer off
		return false
	layer_clip(f, m.s16(pl), m.s16(pl + 2), m.f32(pl + 0x3c), false)
	if m.s16(pl + 0x18) > 0:
		m.w16(pl + 0x18, m.s16(pl + 0x18) - 1)
		m.wf(pl + 0x10, clampf(StageAnim.fpu_add(m.f32(pl + 0x10), m.f32(pl + 0x1c)), 0.0, 2.0))
		slot_weights(f, p, m.f32(pl + 0x10), m.s16(pl + 0xe))
	var not_root := (m.u16(pl + 0xc) & 0xf) != 1
	if m.u8(f + 0x2385) == 0:
		if not not_root:
			slot_weight(lb, 1, m.f32(pl + 0x10))
	elif not_root:
		slot_weight(lb, 1, 0.0)
	return m.s16(pl + 0x14) == 1


## FUN_001b6b60: the player's yaw offset (mode +0x92: 0 none, 1 set, 2 over +0x98 frames, 3 approach with rate +0xa0) into
## the pose layer's +0x98.
func yaw_ramp(f: int, p: int) -> void:
	var pl := f + F_PLAYERS + PL_SIZE * p
	var mode := m.s16(pl + 0x92)
	var v := m.f32(pl + 0x94)
	if mode == 0:
		v = 0.0
		m.wf(pl + 0x94, 0.0)
	elif mode == 2:
		var n := m.s32(pl + 0x98) - 1
		m.w32(pl + 0x98, n)
		v = m.f32(pl + 0xa4) if n < 0 else StageAnim.fpu_add(v, m.f32(pl + 0x9c))
		m.wf(pl + 0x94, v)
	elif mode == 3:
		v = StageAnim.fpu_add(v, StageAnim.chop(StageAnim.fpu_add(m.f32(pl + 0xa4), -v) * m.f32(pl + 0xa0)))
		m.wf(pl + 0x94, v)
	m.wf(f + F_LAYERS + PL_SIZE * p + 0x98, m.f32(pl + 0x94))


## FUN_001e3888.
func lerp_position(f: int) -> void:
	var k := m.f32(f + 0x444c)
	if k > 0.0:
		for a in [0, 4, 8]:
			var x := m.f32(f + F_POS + a)
			m.wf(f + F_POS + a, StageAnim.fpu_add(x, StageAnim.chop(StageAnim.fpu_add(m.f32(f + 0x4440 + a), -x) * k)))
		var dx := StageAnim.fpu_add(m.f32(f + 0x4440), -m.f32(f + 0x4420))
		var dz := StageAnim.fpu_add(m.f32(f + 0x4448), -m.f32(f + 0x4428))
		if StageAnim.chop(sqrt(StageAnim.fpu_add(StageAnim.chop(dx * dx), StageAnim.chop(dz * dz)))) < 0.0009999999:
			m.wf(f + 0x444c, 0.0)


## The root slot's stored keys of a clip: (pack address, clip index) -> RootKeys, null when the clip does not store the slot.
var root_keys := Callable()
var ready := Callable()                  # (fighter) -> bool: sc3_fighter_ready(f, 1) (Bout: HitResolve.ready)
var view := Transform3D.IDENTITY         # the drawn camera's engine view matrix (StageTex.engine_view) of the frame before
var hands_of := {}                      # fighter -> HandPose (command 40, the 2ND task's FUN_001e7ff8), when it has one
var faces_of := {}                      # fighter -> FaceCtl (the fighter's reset, FighterMotion.round_init), when it has one
var pose_yaws := Vector2.ZERO           # DAT_00426aa0 / DAT_00426aa4: one pair for both fighters (the last evaluation's)
## The clip's base turn in turns (header +0x10 & 0xf000 / 65536, motions glb extras.sc3_clip_yaw): (pack address, clip index)
## -> float; the root translation turns by it plus the layer's +0x98 (FUN_001c39c8 channel type 0x13).
var root_base := Callable()


## FUN_001df050: the root slot of a live player moves the fighter: its sample (layer_root) x +0x4348 x +0x434c[the player's
## channel +0x16], minus the previous sample (player +0x60), weighted by the product of (1 - w) of the layers above it (slot-1
## weights), turned by the facing (+0x43d0..+0x43d8), added to x z; player +0x70 keeps the delta.  When the
## channel started a motion this step the previous sample restarts (0 at frame 0, else the new sample, the last delta x tick
## added once more).  The arithmetic is the VU's and the FPU's, step for step.
func root_motion(f: int, p: int) -> void:
	var pl := f + F_PLAYERS + PL_SIZE * p
	var lb := f + F_LAYERS + PL_SIZE * p
	if m.s16(f + F_RES_ID) == 0x3a or m.u8(f + 0x2378) != 0 or m.u8(f + 0x2385) != 0:
		return
	if m.s32(f + 0x3a60) >= 2 and gs32(0x5239d8) != 0:
		return
	if not channel_live(pl) or m.s32(f + 0x4384) <= 0:
		for k in 3:
			m.wf(pl + 0x60 + 4 * k, 0.0)
		return
	var w := m.f32(lb + 0x18) if m.u64(lb + 0x10) & 1 else 0.0
	for q in range(p + 1, PLAYERS):
		var lq := f + F_LAYERS + PL_SIZE * q
		w = StageAnim.chop(w * StageAnim.fpu_add(1.0, -(m.f32(lq + 0x18) if m.u64(lq + 0x10) & 1 else 0.0)))
	var cix := m.s16(pl + 0x16)
	var s := layer_root(f, p)
	for a in [0x4348, 0x434c + 4 * cix]:
		for k in 3:
			s[k] = StageAnim.chop(s[k] * m.f32(f + a))
	if cix != -1 and m.s32(ch(f, cix) + 0x2c) != 0:
		if m.f32(pl + 0x3c) == 0.0:
			for k in 3:
				m.wf(pl + 0x60 + 4 * k, 0.0)
		else:
			for k in 3:
				m.wf(pl + 0x60 + 4 * k, s[k])
			m.wf(f + 0x4420, StageAnim.fpu_add(m.f32(f + 0x4420), StageAnim.chop(m.f32(pl + 0x70) * tick())))
			m.wf(f + 0x4428, StageAnim.fpu_add(m.f32(f + 0x4428), StageAnim.chop(m.f32(pl + 0x78) * tick())))
	var d := Vector3.ZERO
	for k in 3:
		d[k] = StageAnim.chop(StageAnim.chop_add(s[k], -m.f32(pl + 0x60 + 4 * k)) * w)
	var world := VuTrig.rows_mul(VuTrig.euler_rows(Vector3(m.f32(f + 0x43d0), m.f32(f + F_FACING), m.f32(f + 0x43d8))), d)
	if gs32(0x5239f0 + 4 * m.s8(f + F_SLOT)) == 0:
		m.wf(f + 0x4420, StageAnim.fpu_add(m.f32(f + 0x4420), world.x))
		m.wf(f + 0x4428, StageAnim.fpu_add(m.f32(f + 0x4428), world.z))
	else:
		log_unknown("root motion in training drift (FUN_001defc8)")
	for k in 3:
		m.wf(pl + 0x70 + 4 * k, world[k])
		m.wf(pl + 0x60 + 4 * k, s[k])
