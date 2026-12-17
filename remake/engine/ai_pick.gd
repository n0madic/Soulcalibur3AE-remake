class_name AiPick
extends RefCounted
## The command picker of the computer players (docs/07-fighter-state-and-move-system.md 1.10; B03): FUN_00243740 and its filters
## on the brain's candidate list `+0x48` (u16 command indices, the count `+0x80c`, a backup `+0x428`), the weights and tactic
## masks of the command file's section 4 (rows of 8 bytes, 0x1f0 a block) and the command entries of section 1 (0x30 bytes
## from `+0x40`).  FUN_00244b80 (`select`) starts the picked command in the VM.

const B_LIST := 0x48                      # the candidates, u16
const B_BACKUP := 0x428                   # their copy before a filter that may empty the list
const B_COUNT := 0x80c                    # u16
const B_LOADED := AiBrain.B_SECT0_ON      # FUN_002354b0: the command file is in
const B_CACHE_ON := 0x1a34                # the frame's picked command (cleared by think): on, command, the picker's argument
const B_CACHE_CMD := 0x1a38
const B_CACHE_KEY := 0x1a3c
const B_TACTIC_ARG := 0x152c              # s16: the action's frame limit (FUN_00243320), -1 none, 100 and more the opponent's

const BLOCK := 0x1f0                      # rows of a weight block
const ROW := 8                            # u16 weight, pad, u32 tactic mask
const ENTRY := 0x30                       # a command entry, from B_COMMANDS
const E_RANGE := 0x28                     # u16: the command's range in mm
const E_STATE := 0x2a                     # u16: the states it needs (0: standing)
const E_STANCE := 0x2c                    # u16: the stance (status value 3) it belongs to, 0 none
const E_RANK := 0x2e                      # u8: the rank tactic 0x10 keeps the best of
const E_TIME := 0x2f                      # u8: the frames it needs, 0 never limited to

const F_OPP_ATTACKS := 0x3b5c             # the opponent's word the frame limit reads
const F_STUN := 0x3a48                    # float: the stun left
const F_FLAG_4 := MotionVM.F_FLAGS + 4
const F_FLAG_20 := MotionVM.F_FLAGS + 0x20
const F_FLAG_3 := MotionVM.F_FLAGS + 3

const NO_LIMIT := 200                     # FUN_00230538 without an attack
const KEY_ONLY := 0x45                    # the argument that skips the filters after the stance
const ACTION_RANKED := 0x10               # the action that keeps the best ranked commands from level 3 on
const ID_VOLDO := 5
const ID_NIGHT_TERROR := 0x27             # resource ids (docs/04 2.2.1)
## FUN_00233f38 / FUN_00235748: the status value 3 that are stances.
const STANCES := [6, 8, 9, 0x10, 0x11, 0x12, 0x13, 0x14, 0x18, 0x23, 0x25, 0x28, 0x31, 0x40, 0x41, 0x48, 0x49, 0x4c, 0x4d, 0x58,
		0x62, 0x63, 0x64, 0x65, 0x66, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78]


## FUN_00244b80: FUN_00243740 with the action; a command (index above 0, or 0 itself) is bound and started in the VM and the
## second pad word turned on, else the action ends.  1 when a command started.
static func select(t: AiThink, b: int, action: int) -> int:
	var m := t.m
	var c := -1
	if m.u32(b + B_LOADED) != 0:
		c = pick(t, b, action)
	if c < 0:
		m.w32(b + AiThink.B_END_A, 0)
		m.w32(b + AiThink.B_SECOND, 0)
		m.w32(b + AiThink.B_STATE, 2)
		return 0
	t.ai.bind(b, m.u32(b + AiThink.B_FIGHTER))
	start_command(m, b, c)
	m.w32(b + AiThink.B_SECOND, 1)
	m.w32(b + AiThink.B_END_A, 1)
	return 1


## FUN_00233c08 + FUN_00233bd0 + FUN_00233bf0: the command `c` runs from its record's first word (section 1's start offset).
static func start_command(m: EeMem, b: int, c: int) -> void:
	m.w32(b + AiVm.B_CMD, c)
	m.w32(b + AiVm.B_PC, m.u16(m.u32(b + AiBrain.B_COMMANDS) + c * ENTRY + 2))
	m.w32(b + AiVm.B_RUN, 1)


## FUN_00243740: the command for `arg` (the action, or 0x45), -1 when none fits, 0 when the closing sensor 0x2a is set.  A pick
## is kept for the frame (`+0x1a34 .. +0x1a3c`).  The filters: the commands with a weight, the state mask and the stance of the
## own fighter, then (but for 0x45) the tactic's mask, the range against the distance (jittered by a draw below level 3), the
## frame limit and tactic 0x10's rank; the weighted draw closes.
static func pick(t: AiThink, b: int, arg: int) -> int:
	var m := t.m
	if m.u32(b + B_LOADED) == 0:
		return -1
	arg &= 0xffff
	if m.u32(b + B_CACHE_ON) == 1 and m.u16(b + B_CACHE_KEY) == arg and m.u32(b + B_CACHE_CMD) != 0:
		return m.s32(b + B_CACHE_CMD)
	all_weighted(t, b)
	var own_state := states(t, b)
	by_state(t, b, own_state[0], own_state[1])
	if arg == KEY_ONLY:
		return _closing_draw(t, b)
	var mask := opponent_state(t, b)
	by_tactic(t, b)
	var own := m.u32(b + AiThink.B_FIGHTER)
	var dist := m.f32(own + AiThink.F_DIST)
	var first := t.vm.rng.ai_float()
	var lv := t.level(b)
	if AiThink._mul(float(5 - lv), AiThink._bits(0x3d4ccccc)) < first and t.level(b) < 3:
		var scale := t.vm.rng.ai_float()
		var second := t.vm.rng.ai_float()
		var k := AiThink._mul(float(5 - t.level(b)), 0.5)
		dist = AiThink._add(dist, AiThink._add(AiThink._mul(AiThink._mul(second, k), scale), scale))
	by_range(t, b, dist, mask)
	var limit := frames_left(t, b) - 1
	var opp := m.u32(b + AiThink.B_OPPONENT)
	if AiEvents._live(m, opp + AiThink.F_CH1):
		limit = AiEvents.frames(t, opp, opp + AiThink.F_CH1) - AiThink._cvt_w(m.f32(own + F_STUN))
	var v := m.s16(b + B_TACTIC_ARG)
	if v >= 0:
		if v < 100:
			limit = v
		if limit >= 9:
			by_time(t, b, limit)
	if t.action(b) == ACTION_RANKED:
		lv = t.level(b)
		if lv >= 3:
			best(t, b, 8 if lv == 3 else 6)
	var closing := false
	if m.u16(b + B_COUNT) == 0 and t.cmd.query(b, own, 0x24) != 0 and m.s16(own + AiThink.F_RESOURCE) != ID_VOLDO:
		closing = true
	elif t.cmd.query(b, own, 0x2a) != 0 and m.s16(own + AiThink.F_RESOURCE) != ID_NIGHT_TERROR:
		closing = true
	else:
		closing = m.u8(own + F_FLAG_3) != 0
	if closing:
		if t.cmd.query(b, own, 0x2a) == 0:
			return 0
		all_weighted(t, b)
		by_state(t, b, own_state[0], own_state[1])
		return _closing_draw(t, b)
	var c := draw(t, b)
	if c == 0:
		return -1
	if c > 0:
		m.w16(b + B_CACHE_KEY, arg)
		m.w32(b + B_CACHE_ON, 1)
		m.w32(b + B_CACHE_CMD, c)
	return c


## The draw of the paths without a cache: -1 for command 0.
static func _closing_draw(t: AiThink, b: int) -> int:
	var c := draw(t, b)
	return -1 if c == 0 else c


## The candidates.
static func list(m: EeMem, b: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in m.u16(b + B_COUNT):
		out.append(m.u16(b + B_LIST + 2 * i))
	return out


## Keeps the candidates `keep` accepts, in order.
static func _filter(m: EeMem, b: int, keep: Callable) -> void:
	var n := 0
	for c in list(m, b):
		if keep.call(c):
			m.w16(b + B_LIST + 2 * n, c)
			n += 1
	m.w16(b + B_COUNT, n)


## The weight row of command `c` in block `block`: its address.
static func row(m: EeMem, b: int, block: int, c: int) -> int:
	return m.u32(b + AiBrain.B_SECT4) + (block * BLOCK + c) * ROW


static func entry(m: EeMem, b: int, c: int) -> int:
	return m.u32(b + AiBrain.B_COMMANDS) + c * ENTRY


## FUN_00233f80: every command with a weight in the IF variable's block `+0x884`.
static func all_weighted(t: AiThink, b: int) -> void:
	var m := t.m
	var block := m.s32(b + AiBrain.B_LEVEL2_COPY)
	var n := 0
	for c in m.u32(b + AiBrain.B_NCMD):
		if m.u16(row(m, b, block, c)) != 0:
			m.w16(b + B_LIST + 2 * n, c)
			n += 1
	m.w16(b + B_COUNT, n)


## FUN_00233f38: the fighter's status value 3 when it is a stance, else 0.
static func stance(m: EeMem, f: int) -> int:
	var v := m.u16(f + MotionVM.F_VALUES + 2 * AiThink.V_STATE)
	return v if v in STANCES else 0


## FUN_0022d0a8: [the state mask, the stance] of the own fighter from its stance and the sensors 6, 0x24, 9, 0x25, 0x26 and 7.
## (Its branch for a stance 0x30, mask 4, cannot be reached: FUN_00233f38 never returns 0x30.)
static func states(t: AiThink, b: int) -> PackedInt32Array:
	var own := t.m.u32(b + AiThink.B_FIGHTER)
	var s := stance(t.m, own)
	if s != 0:
		return PackedInt32Array([0, s])
	var q := func(i: int) -> bool: return t.cmd.query(b, own, i) != 0
	var mask := 0
	if q.call(6) and q.call(0x24):
		mask = 0xc
	elif q.call(6):
		mask = 1
	elif q.call(0x24):
		mask = 0xc
	elif q.call(9):
		mask = 2
	elif q.call(0x25):
		mask = 0x101 if q.call(0x24) else 0x41
	elif q.call(0x26):
		mask = 0x201 if q.call(0x24) else 0x81
	elif q.call(7):
		mask = 1
	return PackedInt32Array([mask, 0])


## FUN_0022d228: the opponent's state for the range filter: 1 / 2 / 0x20 by the sensors 6 / 9 / 7, 0x10 while its flag 0x20
## or 4 is set (the last that holds).
static func opponent_state(t: AiThink, b: int) -> int:
	var o := t.m.u32(b + AiThink.B_OPPONENT)
	var s := 0
	for pair in [[6, 1], [9, 2], [7, 0x20]]:
		if t.cmd.query(b, o, pair[0]) != 0:
			s = pair[1]
	if t.m.u8(o + F_FLAG_20) != 0 or t.m.u8(o + F_FLAG_4) != 0:
		s = 0x10
	return s


## FUN_00234350 + FUN_00233ff8: the commands of the state mask (mask 0: those that need no state; else those sharing a bit, and
## every command while the own fighter holds a stance) and then those of the stance `s`.
static func by_state(t: AiThink, b: int, mask: int, s: int) -> void:
	var m := t.m
	if m.u16(b + B_COUNT) == 0:
		return
	var own := m.u32(b + AiThink.B_FIGHTER)
	_filter(m, b, func(c: int) -> bool:
		var need := m.u16(entry(m, b, c) + E_STATE)
		if mask == 0:
			return need == 0
		return need & mask != 0 or stance(m, own) != 0)
	_filter(m, b, func(c: int) -> bool: return m.u16(entry(m, b, c) + E_STANCE) == s)


## FUN_00243140: the commands whose tactic mask in the second level's block `+0x1604` has the action's bit `+0x14ec` (the list
## is copied to the backup first).
static func by_tactic(t: AiThink, b: int) -> void:
	var m := t.m
	if m.u16(b + B_COUNT) == 0:
		return
	_backup(m, b)
	var block := m.s32(AiBrain.brain(m.s8(m.u32(b + AiThink.B_FIGHTER) + AiThink.F_SIDE)) + AiBrain.B_LEVEL2)
	var bit := m.u32(b + AiThink.B_TACTIC_BIT)
	_filter(m, b, func(c: int) -> bool: return m.u32(row(m, b, block, c) + 4) & bit != 0)


static func _backup(m: EeMem, b: int) -> void:
	for i in m.u16(b + B_COUNT):
		m.w16(b + B_BACKUP + 2 * i, m.u16(b + B_LIST + 2 * i))


## FUN_00234590: the commands whose range fits `dist` (the own distance `+0x3b30`): the first pass takes ranges above it against an opponent
## in state 0x10 / 0x20, ranges within 1.0 of it from 4.0 on, and below 4.0 those within 0.5 (above 1.5 or above the distance, else
## on a draw below 0.01) or, with both up to 3.0, above it; each of up to 4 more passes (only in a stance) widens to +- (1 + 2
## pass).  The distance first grows by the opponent's state (values 0x10 / 0xa), the move memory's key 0x2a and Siegfried's and
## others' far motions.  A kept list spends the memory's 0x2a count.
static func by_range(t: AiThink, b: int, dist: float, state: int) -> void:
	var m := t.m
	var all := m.u16(b + B_COUNT)
	if all == 0:
		return
	_backup(m, b)
	var o := m.u32(b + AiThink.B_OPPONENT)
	var own := m.u32(b + AiThink.B_FIGHTER)
	var va := m.u16(o + MotionVM.F_VALUES + 2 * AiThink.V_A)
	if m.u16(o + MotionVM.F_VALUES + 2 * 0x10) == 0 and va >= 6:
		if va < 8:
			dist = AiThink._add(dist, AiThink._bits(0x3f4ccccc) if dist < 2.0 else 3.5)
		elif va == 8:
			dist = AiThink._add(dist, 1.0 if dist < 2.0 else 2.0)
	if memory_spent(m, own, 6):
		dist = AiThink._add(dist, 1.5)
	var special := AiEvents._special(m, o)
	var v2a := m.u16(o + MotionVM.F_VALUES + 2 * AiThink.V_2A)
	if v2a == 0x10 or special:
		dist = AiThink._add(dist, 0.75)
		if v2a == 0x10 and special:
			dist = AiThink._add(dist, AiThink._bits(0x3e999999))
	var widen := 0.0
	var pass_n := 0
	while true:
		_filter(m, b, func(c: int) -> bool:
			var r := AiThink._mul(float(m.u16(entry(m, b, c) + E_RANGE)), AiThink._bits(0x3a83126e))
			var diff := absf(AiThink._add(r, -dist))
			if pass_n != 0:
				return diff <= AiThink._add(widen, 1.0)
			if state == 0x20 or state == 0x10:
				return dist < r
			if not dist < 4.0:
				return diff <= 1.0
			if 0.5 < diff:
				return dist <= 3.0 and r <= 3.0 and dist < r
			if 1.5 < r or dist < r:
				return true
			return t.vm.rng.ai_float() < AiThink._bits(0x3c23d70a))
		if m.u16(b + B_COUNT) != 0:
			if memory_spent(m, own, 6):
				spend_memory(m, own)
			return
		if stance(m, own) == 0 or pass_n >= 4:
			return
		m.w16(b + B_COUNT, all)
		for i in all:
			m.w16(b + B_LIST + 2 * i, m.u16(b + B_BACKUP + 2 * i))
		pass_n += 1
		widen = AiThink._add(widen, 2.0)


## FUN_002429b0(0x452930, f, n): the first entry of f's move memory with the key 0x2a has a count of at least n.
static func memory_spent(m: EeMem, f: int, n: int) -> bool:
	var base := AiBrain.MOVE_MEMORY + m.s8(f + AiThink.F_SIDE) * AiThink.MOVES_PER_SIDE
	for i in AiThink.MOVES:
		if m.u32(base + i * 0xc + 8) == 0x2a:
			return m.u16(base + i * 0xc + 6) >= n
	return false


## FUN_00242a48: every 0x2a entry of f's move memory loses 2.
static func spend_memory(m: EeMem, f: int) -> void:
	var base := AiBrain.MOVE_MEMORY + m.s8(f + AiThink.F_SIDE) * AiThink.MOVES_PER_SIDE
	for i in AiThink.MOVES:
		if m.u32(base + i * 0xc + 8) == 0x2a:
			m.w16(base + i * 0xc + 6, (m.u16(base + i * 0xc + 6) - 2) & 0xffff)


## FUN_00230538: the frames the opponent's channel 1 has left while its word `+0x3b5c` is set, else 200.
static func frames_left(t: AiThink, b: int) -> int:
	var m := t.m
	var o := m.u32(m.u32(b + AiThink.B_FIGHTER) + AiThink.F_OPP)
	if m.u32(o + F_OPP_ATTACKS) == 0:
		return NO_LIMIT
	return AiEvents.frames(t, o, o + AiThink.F_CH1)


## FUN_00234080: the commands that need at most `limit` frames (and a count at all).
static func by_time(t: AiThink, b: int, limit: int) -> void:
	var m := t.m
	_filter(m, b, func(c: int) -> bool:
		var n := m.u8(entry(m, b, c) + E_TIME)
		return n != 0 and n <= limit)


## FUN_00234190: the `n` (at most 16) best ranked commands, best first, earlier ones first among equals; the ranks of 0 and
## command 0 drop out.
static func best(t: AiThink, b: int, n: int) -> void:
	var m := t.m
	var count := m.u16(b + B_COUNT)
	if count == 0:
		return
	n = mini(mini(n, 16), count)
	var ids := PackedInt32Array()
	var ranks := PackedInt32Array()
	ids.resize(16)
	ranks.resize(16)
	for c in list(m, b):
		var r := m.u8(entry(m, b, c) + E_RANK)
		for k in n:
			if ranks[k] < r:
				for j in range(n - 1, k, -1):
					ids[j] = ids[j - 1]
					ranks[j] = ranks[j - 1]
				ids[k] = c
				ranks[k] = r
				break
	var kept := 0
	for k in n:
		if ids[k] != 0 and ranks[k] != 0:
			m.w16(b + B_LIST + 2 * kept, ids[k])
			kept += 1
	m.w16(b + B_COUNT, kept)


## FUN_00234b80: the candidate a draw over the weights (block `+0x884`) picks, -1 without candidates.
static func draw(t: AiThink, b: int) -> int:
	var m := t.m
	var c := list(m, b)
	if c.is_empty():
		return -1
	var block := m.s32(b + AiBrain.B_LEVEL2_COPY)
	var total := 0
	for i in c:
		total += m.u16(row(m, b, block, i))
	var r := t.vm.rng.ai_rand(total)
	var acc := 0
	for i in c:
		acc += m.u16(row(m, b, block, i))
		if r < acc:
			return i
	return -1
