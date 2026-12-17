class_name BattleStats
extends RefCounted
## The fighters' battle statistics (+0x46c8 .. +0x4e9c; B03 addresses, docs/06-combat-logic.md section 12): the frame's damage
## display and move bits, the combo words and event bits of FUN_002fb6d0, and the counters of the records (record 0 the whole
## game, record n the battle n = DAT_00419720, and the run's total, the records 1 .. n - 1 plus the running battle).  The hit
## reaction, attack, throw and motion-script code call the event functions as it happens; the task FUN_001ddba8 (priority
## 0x50, before the 1ST tasks) clears the frame's words, and the feet task (priority 0x15e) runs FUN_002fbe50 after the
## frame's fight code.  Both run while the world runs and neither fighter is held (+0x22c4).

const BASE := 0x46c8
const END := 0x4e9c
const DAMAGE := 0x46c8                    # f32: the damage this fighter dealt this frame (the opponent's pool)
const COMBO_DAMAGE := 0x46cc              # f32
const COMBO_HITS := 0x46d0
const PREV_DAMAGE := 0x46d4               # the combo before one restarted by this frame's damage (event bit RESTART)
const PREV_HITS := 0x46d8
const DAMAGE_KIND := 0x46dc               # KIND_FIGHT / KIND_OVERKILL
const MOVE_BITS := 0x46e0                 # MOVE_THROW_ESCAPE / MOVE_STUN_RECOVERY, named by their KARMANBO bonuses
const COMBO_KIND := 0x46e4                # THROW_FIRST / THROW_AFTER (the world task FUN_001dcc90), | IN_THROW
const EVENTS := 0x46e8                    # this frame's event bits
const EVENTS_ON := 0x46ec                 # the bits newly set
const EVENTS_OFF := 0x46f0                # the bits newly cleared
const RECORDS := 0x46f4                   # record n at +0x46f4 + 0x8c n, n 0 .. 12
const RECORD_SIZE := 0x8c
const BATTLE_RECORDS := 12
const TOTAL := 0x4e10

const KIND_FIGHT := 0x100
const KIND_OVERKILL := 0x400
const MOVE_THROW_ESCAPE := 0x2000         # command 43 on an opponent already held in a throw (FUN_001a35a8)
const MOVE_STUN_RECOVERY := 0x4000        # command 5024 (FUN_002e5a68)
const THROW_FIRST := 0x8000               # COMBO_KIND values the world task writes for a throw's damage
const THROW_AFTER := 0x10000
const IN_THROW := 0x100

# The record's words (byte offsets).
const R_ACTIONS := 0x00                   # the hits, the guarded and the passed windows together
const R_HITS := 0x04
const R_GUARDED := 0x08                   # own attacks the opponent guarded
const R_PASSED := 0x0c                    # attack windows that passed without connecting
const R_THROWS := 0x10
const R_JUST := 0x14                      # own just impacts (the reaction's type 0xb)
const R_THROW_ESCAPES := 0x18
const R_FRAMES := 0x1c                    # fight frames (the 2ND task's), then those with a value-0xa class
const R_CLASSED := 0x20
const R_CLASS_OFFSETS := {1: 0x24, 2: 0x24, 3: 0x24, 4: 0x2c, 5: 0x30, 6: 0x28, 7: 0x28, 8: 0x28}
const R_GUARDS := 0x60                    # attacks this fighter guarded
const R_COMBO_TAKEN := 0x64               # f32: the opponent's greatest combo damage
const R_DAMAGE_TAKEN := 0x68              # f32
const R_OVERKILL_TAKEN := 0x6c            # f32
const R_COMBO := 0x70                     # f32: the greatest combo damage
const R_OVERKILL := 0x74                  # f32: Standard's score
const R_DAMAGE := 0x78                    # f32
const R_WINS := 0x7c                      # rounds won, lost and drawn
const R_LOSSES := 0x80
const R_DRAWS := 0x84
const RECORD_WORDS := 35
const FLOAT_SUMS := [0x68, 0x6c, 0x74, 0x78]    # FUN_002fb1f8: these words add as floats, the next two keep the maximum,
const FLOAT_MAXIMA := [0x64, 0x70]              # the rest add as integers

# The event bits of FUN_002fb6d0 (docs/06 section 12: the predicates); the names are the bonuses KARMANBO shows for them
# (LegendKarma), ukemi and just ukemi for the value 1 states 0xc and 0xb.
const E_GUARD_IMPACT := 1
const E_JUST_IMPACT := 2
const E_BREAK := 4
const E_GUARD_BREAK := 8
const E_COUNTER := 0x10
const E_STUN := 0x20
const E_WALL_HIT := 0x40
const E_FIRST_ATTACK := 0x80              # the round's first fight damage (FUN_002fc258)
const E_FIGHT := 0x100
const E_COMBO := 0x200
const E_OVERKILL := 0x400
const E_UKEMI := 0x800
const E_JUST_UKEMI := 0x1000
const E_THROW_ESCAPE := 0x2000
const E_STUN_RECOVERY := 0x4000
const E_RESTART := 0x20000                # the combo ended and the next one began with this frame's damage
## The counted event bits: bit -> record word (the bits 0x100, 0x200, 0x400 and 0x2000 are not counted).
const EVENT_OFFSETS := {E_GUARD_IMPACT: 0x34, E_JUST_IMPACT: 0x38, E_BREAK: 0x3c, E_GUARD_BREAK: 0x40, E_COUNTER: 0x44,
		E_STUN: 0x48, E_WALL_HIT: 0x4c, E_FIRST_ATTACK: 0x50, E_UKEMI: 0x54, E_JUST_UKEMI: 0x58, E_STUN_RECOVERY: 0x5c}
const ABILITY := 0x26ec                   # fighter: its ability block, +4 the frame's event bits (FUN_001ffa98)
const MODE_RANKED := 0xd                  # FUN_002fbe50 adds board statistics (FUN_0026bca0 / 0026beb8): not ported


## FUN_001a30e0 (a new game): every record and the total cleared (FUN_001a3148).
static func clear(m: EeMem, f: int) -> void:
	for k in BATTLE_RECORDS + 2:                     # records 0 .. 12 and the total after them
		clear_record(m, f + RECORDS + RECORD_SIZE * k)


static func clear_record(m: EeMem, at: int) -> void:
	for i in RECORD_WORDS:
		m.w32(at + 4 * i, 0)


## `f`'s statistics block, the bytes +0x46c8 .. +0x4e9b a game keeps through its bouts (FUN_001a20d8 copies the same).
static func read_block(m: EeMem, f: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(END - BASE)
	for i in range(0, END - BASE, 4):
		b.encode_u32(i, m.u32(f + BASE + i))
	return b


## A block of `read_block` into fighter `f`; an empty one (a new game) writes nothing.
static func write_block(m: EeMem, f: int, b: PackedByteArray) -> void:
	for i in range(0, mini(b.size(), END - BASE), 4):
		m.w32(f + BASE + i, b.decode_u32(i))


## The total record's overkill (+0x4e84) of a block, Standard's score; 0 of an empty one.
static func score_of(b: PackedByteArray) -> float:
	return b.decode_float(TOTAL + R_OVERKILL - BASE) if b.size() == END - BASE else 0.0


static func _opp(m: EeMem, f: int) -> int:
	return m.u32(f + MotionVM.F_OPP)


static func _fighting(vm: MotionVM) -> bool:
	return vm.gs32(MotionVM.G_PHASE) == 2


## The record words a counter of `f` writes: record 0, record n (DAT_00419720; with n = 0 record 0 twice, as in the game) and
## the total.
static func _words(vm: MotionVM, f: int, off: int) -> PackedInt64Array:
	var n := vm.gs16(MotionVM.G_STAT_MODE)
	return PackedInt64Array([f + RECORDS + off, f + RECORDS + RECORD_SIZE * n + off, f + TOTAL + off])


static func _count(vm: MotionVM, f: int, off: int) -> void:
	for a in _words(vm, f, off):
		vm.m.w32(a, vm.m.u32(a) + 1)


static func _sum(vm: MotionVM, f: int, off: int, d: float) -> void:
	for a in _words(vm, f, off):
		vm.m.wf(a, StageAnim.fpu_add(vm.m.f32(a), d))


## FUN_001a3280: the hit reaction applied a hit (neither a guard nor an impact) from attacker `a`.
static func hit(vm: MotionVM, a: int) -> void:
	if _fighting(vm):
		_count(vm, a, R_HITS)
		_count(vm, a, R_ACTIONS)


## FUN_001a3330: attacker `a`'s attack was guarded.
static func guarded(vm: MotionVM, a: int) -> void:
	if _fighting(vm):
		_count(vm, a, R_GUARDED)
		_count(vm, _opp(vm.m, a), R_GUARDS)
		_count(vm, a, R_ACTIONS)


## FUN_001a3428: `f`'s attack window passed without connecting (its flag 0x23 rose, FUN_001b5ea8).
static func passed(vm: MotionVM, f: int) -> void:
	if _fighting(vm):
		_count(vm, f, R_PASSED)
		_count(vm, f, R_ACTIONS)


## FUN_001a34d8: thrower `t`'s held throw released its damage (FUN_001b5350).
static func thrown(vm: MotionVM, t: int) -> void:
	if _fighting(vm):
		_count(vm, t, R_THROWS)


## FUN_001a3540: `f`'s just impact (the reaction's type 0xb).
static func just_impact(vm: MotionVM, f: int) -> void:
	if _fighting(vm):
		_count(vm, f, R_JUST)


## FUN_001a35a8: command 43 of `f` on an opponent already held in a throw.
static func throw_escape(vm: MotionVM, f: int) -> void:
	if _fighting(vm):
		_count(vm, f, R_THROW_ESCAPES)
		vm.m.w32(f + MOVE_BITS, vm.m.u32(f + MOVE_BITS) | MOVE_THROW_ESCAPE)


## FUN_001a3618: `f`'s 2ND task frame (unheld), by the class of its value 0xa (+0x2588).
static func class_frame(vm: MotionVM, f: int) -> void:
	if not _fighting(vm):
		return
	_count(vm, f, R_FRAMES)
	var k := vm.m.s16(f + 0x2588)
	if k == 0:
		return
	_count(vm, f, R_CLASSED)
	if R_CLASS_OFFSETS.has(k):
		_count(vm, f, R_CLASS_OFFSETS[k])


## FUN_001a3830: attacker `a`'s damage `d` this frame (the opponent's damage pool in the fight phase).
static func dealt(vm: MotionVM, a: int, d: float) -> void:
	if not _fighting(vm):
		return
	var m := vm.m
	if m.s32(a + DAMAGE_KIND) == 0:
		m.wf(a + DAMAGE, d)
		m.w32(a + DAMAGE_KIND, KIND_FIGHT)
	else:
		m.wf(a + DAMAGE, StageAnim.fpu_add(m.f32(a + DAMAGE), d))


## FUN_001a3870: the overkill `d` into attacker `a`'s display, the frame's first only.
static func overkill(m: EeMem, a: int, d: float) -> void:
	if m.s32(a + DAMAGE_KIND) == 0:
		m.wf(a + DAMAGE, d)
		m.w32(a + DAMAGE_KIND, KIND_OVERKILL)


## FUN_002e5a68: command 5024's move bit.
static func stun_recovery(m: EeMem, f: int) -> void:
	m.w32(f + MOVE_BITS, m.u32(f + MOVE_BITS) | MOVE_STUN_RECOVERY)


static func _held(m: EeMem, p1: int, p2: int) -> bool:
	return m.u8(p1 + 0x22c4) != 0 or m.u8(p2 + 0x22c4) != 0


## FUN_001ddba8 at the frame's start: the damage kinds and move bits of both clear (FUN_002fc0d0).
static func frame_start(vm: MotionVM, p1: int, p2: int) -> void:
	if _held(vm.m, p1, p2):
		return
	for f in [p1, p2]:
		vm.m.w32(f + MOVE_BITS, 0)
		vm.m.w32(f + DAMAGE_KIND, 0)


## The feet task's ability events, before FUN_002fbe50 (outside the phases 0x14 / 0x15, neither fighter held): 0xd on a fighter
## whose flag 0x54 fell in this frame with its command-43 move bit; then, for each side that dealt fight damage to a defender
## that took it cleanly, the defender's pending 7 and the attacker's pending 6 count.
static func feet_events(vm: MotionVM, p1: int, p2: int) -> void:
	var m := vm.m
	var phase := vm.gs32(MotionVM.G_PHASE)
	if _held(m, p1, p2) or phase == 0x14 or phase == 0x15:
		return
	for f in [p1, p2]:
		if m.u8(f + 0x23c4) == 0 and m.u8(f + 0x2470) == 1 and m.u32(f + MOVE_BITS) & MOVE_THROW_ESCAPE != 0:
			WeaponEffects.event(m, f, 0xd)
	for sides in [[p2, p1], [p1, p2]]:                    # attacker, defender
		if fight_damage(m, sides[0]) and _clean_hit(m, sides[1]):
			WeaponEffects.promote(m, sides[1], 7)
			WeaponEffects.promote(m, sides[0], 6)


## FUN_002fc498 on defender `f`: hit (flag 0xe) and not comboed (flag 0xf), no impact on either, not in flag 0x14, the
## attacker holding no throw (flag 0x1c), no wall hit (flag 0x41) and not guard broken (value 9 0x16).
static func _clean_hit(m: EeMem, f: int) -> bool:
	var o := _opp(m, f)
	return m.u8(f + 0x237e) != 0 and m.u8(f + 0x237f) == 0 and impact(m, f) < 2 and impact(m, o) < 2 \
			and m.u8(f + 0x2384) == 0 and m.u8(o + 0x238c) == 0 and m.u8(f + 0x23b1) == 0 and m.s16(f + 0x2586) != 0x16


## FUN_002fbe50 from the feet task, in the phases 1 .. 3: both fighters' damage statistics (FUN_002fb430), then both events
## (FUN_002fb6d0), and at phase 3's first frame the round's win, loss or draw.
static func frame_end(vm: MotionVM, p1: int, p2: int) -> void:
	var phase := vm.gs32(MotionVM.G_PHASE)
	if _held(vm.m, p1, p2) or phase < 1 or phase > 3:
		return
	for f in [p1, p2]:
		damage_stats(vm, f)
	for f in [p1, p2]:
		update(vm, f)
	if phase == 3 and vm.gs32(RoundFlow.G_PHASE_TIME) == 0:
		_round_result(vm, [p1, p2])


## FUN_002fb430: `f`'s damage of this frame into the records of both and the combo.
static func damage_stats(vm: MotionVM, f: int) -> void:
	var m := vm.m
	var o := _opp(m, f)
	var in_throw := m.u8(o + 0x2384) != 0 or m.u8(f + 0x238c) != 0     # the opponent's flag 0x14, the fighter's 0x1c
	var was_thrown := m.u8(o + 0x2430) != 0 or m.u8(f + 0x2438) != 0   # the same two the frame before
	if not in_throw:
		m.w32(f + COMBO_KIND, 0)
	if fight_damage(m, f):
		var d := m.f32(f + DAMAGE)
		_sum(vm, f, R_DAMAGE, d)
		_sum(vm, o, R_DAMAGE_TAKEN, d)
		if m.u32(f + EVENTS) & E_COMBO == 0:
			m.w32(f + COMBO_HITS, 1)
			m.wf(f + COMBO_DAMAGE, d)
		else:
			m.wf(f + COMBO_DAMAGE, StageAnim.fpu_add(m.f32(f + COMBO_DAMAGE), d))
			var kind := m.u32(f + COMBO_KIND)
			if not in_throw or kind == THROW_FIRST:
				m.w32(f + COMBO_HITS, m.u32(f + COMBO_HITS) + 1)
			if kind == THROW_AFTER and (m.u8(o + 0x243c) != 0 or m.u8(o + 0x2420) != 0) and not was_thrown:
				m.w32(f + COMBO_HITS, m.u32(f + COMBO_HITS) + 1)
		if in_throw:
			m.w32(f + COMBO_KIND, m.u32(f + COMBO_KIND) | IN_THROW)
	if m.u32(f + DAMAGE_KIND) & KIND_OVERKILL != 0:
		var d := m.f32(f + DAMAGE)
		_sum(vm, f, R_OVERKILL, d)
		_sum(vm, o, R_OVERKILL_TAKEN, d)


## FUN_002fb6d0: at phase 1's first frame the combo and event words clear, and in round 1 battle n's record (n = DAT_0041a0dc)
## and the total, which becomes the sum of the records 1 .. n - 1; then the frame's event bits, their edges, the counters of the
## newly set ones and the greatest combo.
static func update(vm: MotionVM, f: int) -> void:
	var m := vm.m
	var o := _opp(m, f)
	var phase := vm.gs32(MotionVM.G_PHASE)
	if phase == 1 and vm.gs32(RoundFlow.G_PHASE_TIME) == 0:
		_round_start(vm, f)
	var bits := _event_bits(vm, f, o) if phase == 2 else 0
	if m.u32(f + DAMAGE_KIND) & KIND_OVERKILL != 0:
		bits |= E_OVERKILL
	var old := m.u32(f + EVENTS)
	m.w32(f + EVENTS, bits)
	var changed := old ^ bits
	var on := changed & bits
	m.w32(f + EVENTS_OFF, changed & old)
	m.w32(f + EVENTS_ON, on)
	for bit in EVENT_OFFSETS:
		if on & int(bit) != 0:
			_count(vm, f, EVENT_OFFSETS[bit])
	if m.u32(f + EVENTS_OFF) & E_COMBO != 0 or on & E_RESTART != 0:
		_best_combo(vm, f, o, m.f32(f + (PREV_DAMAGE if on & E_RESTART != 0 else COMBO_DAMAGE)))


static func _round_start(vm: MotionVM, f: int) -> void:
	var m := vm.m
	for a in [COMBO_KIND, DAMAGE, PREV_DAMAGE, COMBO_DAMAGE, EVENTS_OFF, EVENTS_ON, EVENTS, DAMAGE_KIND, PREV_HITS,
			COMBO_HITS]:
		m.w32(f + a, 0)
	if vm.gs16(RoundFlow.G_ROUND_SHOWN) != 1:
		return
	var n := vm.gs32(AiBrain.G_RUN_BATTLE)
	clear_record(m, f + RECORDS + RECORD_SIZE * n)
	clear_record(m, f + TOTAL)
	for b in range(1, n):
		add_record(m, f + TOTAL, f + RECORDS + RECORD_SIZE * b)


## FUN_002fb1f8: record `src` added into `dst` (the last word 0x88 as an integer).
static func add_record(m: EeMem, dst: int, src: int) -> void:
	for i in RECORD_WORDS:
		var off := 4 * i
		if FLOAT_SUMS.has(off):
			m.wf(dst + off, StageAnim.fpu_add(m.f32(dst + off), m.f32(src + off)))
		elif FLOAT_MAXIMA.has(off):
			m.wf(dst + off, maxf(m.f32(dst + off), m.f32(src + off)))
		else:
			m.w32(dst + off, m.u32(dst + off) + m.u32(src + off))


static func _event_bits(vm: MotionVM, f: int, o: int) -> int:
	var m := vm.m
	var bits := 0
	match impact(m, o):
		2:
			bits = E_GUARD_IMPACT
		1:
			bits = E_BREAK
		3:
			bits = E_JUST_IMPACT
	match ukemi(m, f):
		1:
			bits |= E_UKEMI
		2:
			bits |= E_JUST_UKEMI
	if m.u32(f + MOVE_BITS) & MOVE_THROW_ESCAPE != 0:
		bits |= E_THROW_ESCAPE
	if counter(vm, o):
		bits |= E_COUNTER
	if vm.gs16(RoundFlow.G_RESULT) == 0 and m.s16(o + 0x25c6) != 0:       # FUN_002fc220
		bits |= E_STUN
	if m.s16(o + 0x2586) == 0x16:                                         # FUN_002fc240
		bits |= E_GUARD_BREAK
		if ability_event(m, f, 0xc):                                      # its Auto-Break acted: the bit rises again
			m.w32(f + EVENTS, m.u32(f + EVENTS) & ~E_GUARD_BREAK)
	if m.u8(o + 0x23b1) != 0:                                             # FUN_002fc250
		bits |= E_WALL_HIT
	if m.u32(f + MOVE_BITS) & MOVE_STUN_RECOVERY != 0:
		bits |= E_STUN_RECOVERY
	if first_attack(m, o):
		bits |= E_FIRST_ATTACK
	if fight_damage(m, f):
		bits |= E_FIGHT
	if combo_running(vm, f):
		bits |= E_COMBO
		if m.u32(f + EVENTS) & E_COMBO != 0 and m.u32(o + 0x3a9c) & 1 != 0 and fight_damage(m, f):
			bits |= E_COMBO | E_RESTART
			var total := m.f32(f + COMBO_DAMAGE)
			var hits := m.u32(f + COMBO_HITS)
			var d := m.f32(f + DAMAGE)
			m.wf(f + COMBO_DAMAGE, d)
			m.w32(f + COMBO_HITS, 1)
			m.w32(f + PREV_HITS, hits - 1)
			m.wf(f + PREV_DAMAGE, StageAnim.fpu_add(total, -d))
	return bits


## The greatest combo (a combo ended): `f`'s record 0 takes `v` when greater, record n and the total follow it; the opponent's
## record 0 takes `f`'s value as the combo taken, its record n and total follow.
static func _best_combo(vm: MotionVM, f: int, o: int, v: float) -> void:
	var m := vm.m
	var words := _words(vm, f, R_COMBO)
	m.wf(words[0], maxf(m.f32(words[0]), v))
	var best := m.f32(words[0])
	m.wf(words[1], maxf(m.f32(words[1]), best))
	m.wf(words[2], maxf(m.f32(words[2]), best))
	var taken := _words(vm, o, R_COMBO_TAKEN)
	m.wf(taken[0], best)
	m.wf(taken[1], maxf(m.f32(taken[1]), best))
	m.wf(taken[2], maxf(m.f32(taken[2]), best))


## FUN_002fbe50 at phase 3's first frame: a draw (no winner, DAT_0041971a -1) counts for both; else the winner's rounds won and
## the other's lost.
static func _round_result(vm: MotionVM, fighters: Array) -> void:
	var w := vm.gs8(RoundFlow.G_WINNER)
	var winner: int = fighters[w & 1] if w != -1 else fighters[0]
	var loser := _opp(vm.m, winner)
	_count(vm, winner, R_DRAWS if w == -1 else R_WINS)
	_count(vm, loser, R_DRAWS if w == -1 else R_LOSSES)


## FUN_002fc0e0 on fighter `p`: 1 with flag 0x10 on either, 3 / 2 when `p` alone has flag 0x2d (impacted) with value 0x10 0x1d or
## 0x22 / another value, 1 when both have it, else 0.
static func impact(m: EeMem, p: int) -> int:
	var q := _opp(m, p)
	if m.u8(p + 0x2380) != 0 or m.u8(q + 0x2380) != 0:
		return 1
	if m.u8(p + 0x239d) == 0:
		return 0
	if m.u8(q + 0x239d) != 0:
		return 1
	var v := m.s16(p + 0x2594)
	return 3 if v == 0x1d or v == 0x22 else 2


## FUN_002fc138: 1 with `f`'s value 1 (+0x2576) 0xc (ukemi), 2 with 0xb (just ukemi), else 0.
static func ukemi(m: EeMem, f: int) -> int:
	var v := m.s16(f + 0x2576)
	return 1 if v == 0xc else (2 if v == 0xb else 0)


## FUN_002fc300: `f` dealt fight damage this frame.
static func fight_damage(m: EeMem, f: int) -> bool:
	return m.u32(f + DAMAGE_KIND) & KIND_FIGHT != 0


## FUN_001ffa98: event bit `bit` of `f`'s ability block this frame.
static func ability_event(m: EeMem, f: int, bit: int) -> bool:
	var block := m.u32(f + ABILITY)
	return block != 0 and m.has(block + 4, 4) and m.u32(block + 4) & (1 << bit) != 0


## FUN_002fc160 on the opponent `p` of a fighter: the fighter's hit countered `p` (its class +0x3a68 above 1, not comboed 0x237f),
## the fighter's damage this frame, no impact on either, `p` not guard broken (value 9 0x16) nor in flag 0x14, the fighter not
## holding a throw (flag 0x1c); then true with the fighter's ability event 6, else while the fighter's combo has under 2 hits.
static func counter(vm: MotionVM, p: int) -> bool:
	var m := vm.m
	if m.s32(p + 0x3a68) <= 1 or m.u8(p + 0x237f) != 0:
		return false
	var a := _opp(m, p)
	if not fight_damage(m, a) or impact(m, p) >= 2 or impact(m, a) >= 2:
		return false
	if m.s16(p + 0x2586) == 0x16 or m.u8(p + 0x2384) != 0 or m.u8(a + 0x238c) != 0:
		return false
	return ability_event(m, a, 6) or m.u32(a + COMBO_HITS) < 2


## FUN_002fc258 on the opponent `p`: true while the fighter (p's opponent) keeps the first attack bit 0x80; else with the
## fighter's damage this frame, unless `p` has the bit without it newly (+0x46e8 / +0x46ec as one word & 0x8000000080 == 0x80),
## `p` not 0x237f and no impact on either.  So the side that damages first keeps it for the round's fight.
static func first_attack(m: EeMem, p: int) -> bool:
	var a := _opp(m, p)
	if m.u32(a + EVENTS) & E_FIRST_ATTACK != 0:
		return true
	var on := m.u32(a + DAMAGE_KIND) & KIND_FIGHT != 0
	if on and m.u32(p + EVENTS) & E_FIRST_ATTACK != 0 and m.u32(p + EVENTS_ON) & E_FIRST_ATTACK == 0:
		on = false
	return on and m.u8(p + 0x237f) == 0 and impact(m, p) < 2 and impact(m, a) < 2


## FUN_002fc310: `f`'s combo goes on - in the fight phase, with damage this frame or with the combo bit while the opponent has not
## recovered: its reaction still locks it (the checks of its +0x3a54 / +0x23a5 / +0x3a68 / +0x25cc / +0x3a9c, the flags 0x14 /
## 0x04 / 0x20), it is not free of `f`'s value 17 / flag 0x22, and the round is not its (+0x39d8 0).
static func combo_running(vm: MotionVM, f: int) -> bool:
	var m := vm.m
	if vm.gs32(MotionVM.G_PHASE) != 2:
		return false
	if m.s32(f + DAMAGE_KIND) != 0:
		return true
	if m.u32(f + EVENTS) & E_COMBO == 0:
		return false
	var o := _opp(m, f)
	var u := m.u16(o + 0x3a54)
	var hit_kind := (u & 2 != 0 and m.u8(o + 0x23a5) != 0) or (u & 1 != 0 and m.u8(o + 0x23a5) == 0)
	var free := hit_kind and (u & 4 != 0 or m.s32(o + 0x3a68) < 2)
	free = free or m.s16(o + 0x25cc) == 0
	if m.u32(o + 0x3a9c) & 1 != 0:
		free = true
	if m.u8(o + 0x2384) != 0:
		free = false
	if m.u8(o + 0x2374) != 0 or m.u8(o + 0x2390) != 0:
		free = false
	if ukemi(m, o) != 0 and m.s16(f + 0x2592) != 0:
		free = false
	if m.s16(f + 0x2592) == 0 or m.u8(f + 0x2392) == 0:
		if m.u8(f + 0x25dd) != 0 and m.u8(f + 0x243e) != 0:
			free = false
	else:
		free = false
	return not free and m.s32(o + 0x39d8) == 0
