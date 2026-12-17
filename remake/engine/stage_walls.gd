class_name StageWalls
extends RefCounted
## Breakable walls: a port of the manager of the gimmick types 1..4 (DAT_003dd40c, task vtable 0x4b25b0; docs/formats/
## stage-geometry.md 3.1 "Breakable walls"; A10 addresses, identical in B03).  The records register at load (FUN_0016f240 ..
## 0016f380) into a list (types 1 / 2 with u16 +6 == 0, at most 64), two group tables (type 4 -> table 0, types 1 / 2 with
## u16 +6 != 0 -> table 1: 16 groups by byte 5, at most 4 members, a round-robin index) and the clip list (type 3).  Every frame
## the manager (FUN_0016f0d8) reads the stage-event queue (FUN_0016c120): kind 1 cracks (FUN_0016f3f0: the stage push's wall
## hit on a polygon of break state 1, event command 0xfc2) -> FUN_0016e288, kind 2 breaks at a point (FUN_0016f460: break state
## 2) -> FUN_0016e668 + FUN_0016e8e0, kind 0 near a point (FUN_0016f4a0, no caller in A10 / B03) -> FUN_0016ea00.  The tasks it
## starts write the records' matrix arrays and weight words: wall pieces flying apart (FUN_0016cea0 / 0016d280, update
## FUN_0016d620), a mark at the break point (FUN_0016dba8) and a clip played once (FUN_0016d830, update FUN_0016d938).  The
## round start resets every group (FUN_001be8f0 -> FUN_0016de88(-1)).  State lives in the StageAnim it serves (mem, consts,
## arrays, rng).  Not ported: the replay stamps (DAT_00419d48 == 1, FUN_0016e1a8).

const LIST_CAP := 0x40                  # FUN_0016eea0 / 0016f058: the list and the clip list hold 64 records
const GROUPS := 16                      # FUN_0016ec08: 16 group entries a table
const GROUP_CAP := 4                    # FUN_0016ef48: 4 members a group
const FPS := 60.0                       # DAT_0039955f: the fade time +0x50 counts in 60ths
const TICK := 1.0                       # DAT_00399570 at 59.94 Hz
const SPIN := 0.099999994               # FUN_0016cea0: spin = 0.1 / weight A turns a frame (x 1 .. 1.1)
const SPEED_LO := 0.79999995            # speed x (0.8 .. 1.2)
const SPEED_RANGE := 0.39999998
const SIGN_WORD := 0x80000000           # FUN_00154758 word above this: the spin turns the other way
const NEAR_FLAG := 1                    # type 3 u16 +6: joins the near list (kind 0 events)
const REPLAY_FLAG := 2                  # type 3: a finished clip frees its slot (FUN_0016db60)
const CLIP_SOUND := 0xca                # FUN_0016d8d8 / 0016d938: on stage 7, 48 frames into a clip
const CLIP_SOUND_STAGE := 7
const CLIP_SOUND_AT := 48.0             # x DAT_0039956c, against the task time +0x2c (+= DAT_0039956c a frame)
const CLIP_DT := 1.0 / 59.94
const LOOP_FLAG := 4                    # type 3: the clip loops (FUN_0016d938)
const ELEMENT := 0x40

var anim: StageAnim:                    # the stage, held weakly: it holds these walls (StageAnim.walls), and the cycle never freed
	get:
		return _stage.get_ref()
var _stage: WeakRef
var recs: Array = []                    # every record: {type, group, flags, array, base, end, word, n, a, b, matrix, pos, ...}
var list: Array = []                    # +0x58: [slot]
var tables: Array = [[], []]            # +0x60 / +0x64: [{id, members: [slot], rr}]
var clip_list: Array = []               # +0x70: [slot]
var slots: Array = []                   # every slot {rec, task, index} of the three, by index: a task names its slot by index
                                        # (a slot and its task holding each other never freed)
var near_list: Array = []               # +0x78: indices into clip_list
var tasks: Array = []                   # running tasks in creation order
var events: Array = []                  # the stage-event queue: [kind, data] (kind 1: [group], 2: [group, point], 0: [point])


func _init(stage: StageAnim, records: Array) -> void:
	_stage = weakref(stage)
	for r in records:
		var rec := {type = int(r.type), group = int(r.group), flags = int(r.flags), array = int(r.array), base = int(r.base),
				end = int(r.end), word = int(r.weight_word), n = int(r.nbones), a = float(r.a), b = float(r.b),
				matrix = StageAnim.engine_matrix(r.matrix), time = float(r.time), speed = float(r.speed), points = r.points,
				bones = r.bones, slots = r.get("slots", []), clips = _clips(r.get("clips", [])), rest = []}
		rec.pos = (rec.matrix as Transform3D).origin
		for j in rec.n:                 # FUN_0016eea0 / 0016ef48: the rest pose (the base buffer) copied at load
			rec.rest.append(anim.mem.get(rec.base + ELEMENT * j, Transform3D.IDENTITY))
		recs.append(rec)
		_register(rec)
	reset(-1)


static func _clips(list_in: Array) -> Array:
	var out := []
	for c in list_in:
		out.append({frames = int(c.frames), flags = int(c.flags), stored = int(c.stored), slots = int(c.slots),
				poses = Marshalls.base64_to_raw(c.poses).to_float32_array()})
	return out


## FUN_0016f240 / 0016f2b0 / 0016f320 / 0016f380: the weight word at load and the manager's tables.
func _register(rec: Dictionary) -> void:
	match rec.type:
		1, 2:
			_set_weight(rec, rec.a if rec.type == 1 else 0.0)
			if rec.flags == 0:          # FUN_0016eea0
				if list.size() < LIST_CAP:
					list.append(_slot(rec))
			else:
				_join(1, rec)
		3:                              # FUN_0016f058
			if clip_list.size() < LIST_CAP:
				clip_list.append(_slot(rec))
				if rec.flags & NEAR_FLAG:
					near_list.append(clip_list.size() - 1)
		4:
			_set_weight(rec, 0.0)
			_join(0, rec)


## FUN_0016ef48: the group entry of byte 5 (a free one is claimed), at most 4 members.
func _join(t: int, rec: Dictionary) -> void:
	var table: Array = tables[t]
	var e: Dictionary = {}
	for x in table:
		if x.id == rec.group:
			e = x
			break
	if e.is_empty():
		if table.size() >= GROUPS:
			return
		e = {id = rec.group, members = [], rr = 0}
		table.append(e)
	if e.members.size() < GROUP_CAP:
		e.members.append(_slot(rec))


func _slot(rec: Dictionary) -> Dictionary:
	var slot := {rec = rec, task = null, index = slots.size()}
	slots.append(slot)
	return slot


func _set_weight(rec: Dictionary, w: float) -> void:
	if rec.word:
		anim.consts[rec.word] = [w]


## Event producers (FUN_0016f3f0 / 0016f460 / 0016f4a0): queued until the manager's next update.
func crack(group: int) -> void:
	events.append([1, [group]])


func break_at(group: int, at: Vector3) -> void:
	events.append([2, [group, at]])


func near(at: Vector3) -> void:
	events.append([0, [at]])


## One frame: FUN_0016f0d8 (kinds 1, then 2, then 0 in queue order), then the tasks.
func step(dt: float) -> void:
	for kind in [1, 2, 0]:
		for ev in events:
			if ev[0] != kind:
				continue
			match kind:
				1:
					_crack(ev[1][0])
				2:
					_break(ev[1][0], ev[1][1])
				0:
					_near(ev[1][0])
	events.clear()
	for t in tasks.duplicate():
		if not t.dead:
			_run(t, dt)
		if t.dead:
			tasks.erase(t)


func _kill(slot: Dictionary) -> void:
	if slot.task != null:
		slot.task.dead = true
	slot.task = null


## FUN_0016e288: the list's records of the group: type 1 takes weight B, type 2 flies apart; a record whose point 3i + 1 x is
## the group flies apart moved to point 3i + 2 (FUN_0016d280).
func _crack(group: int) -> void:
	for slot in list:
		var rec: Dictionary = slot.rec
		if group < 0 or group == rec.group:
			if rec.type == 1:
				_set_weight(rec, rec.b)
			elif rec.type == 2 and slot.task == null:
				slot.task = _debris(slot, rec, null, -1)
			continue
		var k := _secondary(rec, group)
		if k >= 0 and slot.task == null:
			slot.task = _debris(slot, rec, null, k)


## The index i of the record's point 3i + 1 whose x (truncated) is `group`, -1 without.
static func _secondary(rec: Dictionary, group: int) -> int:
	var pts: Array = rec.points
	for i in (pts.size() - 1) / 3:
		if int(float(pts[3 * i + 1][0])) == group:
			return i
	return -1


## FUN_0016e668 + FUN_0016e8e0: the next member of the group in table 0 puts its mark at the point, the next of table 1 flies
## apart from it; the clip records of the group start their clip.
func _break(group: int, at: Vector3) -> void:
	for t in 2:
		for e in tables[t]:
			if e.id != group:
				continue
			var mb: Dictionary = e.members[e.rr]
			_kill(mb)
			mb.task = _mark(mb, mb.rec, at) if t == 0 else _debris(mb, mb.rec, at, -1)
			e.rr = (e.rr + 1) % e.members.size()
			break
	for slot in clip_list:
		if slot.rec.group == group and slot.task == null:
			slot.task = _clip(slot, slot.rec)


## FUN_0016ea00: the near list's idle records within radius A (x and z) of the point start their clip.
func _near(at: Vector3) -> void:
	for i in near_list:
		var slot: Dictionary = clip_list[i]
		if slot.task != null:
			continue
		var rec: Dictionary = slot.rec
		var pts: Array = rec.points
		var p: Vector3 = rec.pos if pts.is_empty() else Vector3(pts[0][0], pts[0][1], pts[0][2])
		var d := p - at
		if d.x * d.x + d.z * d.z <= rec.a * rec.a:
			slot.task = _clip(slot, rec)


## FUN_0016de88: the round start (group -1) or one group: the list's type 1 back to weight A, type 2 back to its rest pose and
## hidden; the clip records rebuilt from their bone tables (FUN_0016dcf0); the members of the group tables hidden.  Group >= 0
## picks the tables' entry by index, as the game does; group -1 first ends every task of the manager (FUN_00129118).
func reset(group: int) -> void:
	if group < 0:
		for t in tasks:
			t.dead = true
		tasks.clear()
	for slot in list:
		var rec: Dictionary = slot.rec
		if group < 0 or group == rec.group or _secondary(rec, group) >= 0:
			if rec.type == 1 and (group < 0 or group == rec.group):
				_set_weight(rec, rec.a)
			else:
				_restore(rec)
				_set_weight(rec, 0.0)
			_kill(slot)
	for slot in clip_list:
		if group < 0 or group == slot.rec.group:
			_rebuild(slot.rec)
			_kill(slot)
	for table in tables:
		var picked: Array = table if group < 0 else ([table[group]] if group < table.size() else [])
		for e in picked:
			e.rr = 0
			for mb in e.members:
				_set_weight(mb.rec, 0.0)
				_kill(mb)


## FUN_0016dca8: the base buffer := the rest pose, current := base.
func _restore(rec: Dictionary) -> void:
	for j in rec.n:
		anim.mem[rec.base + ELEMENT * j] = rec.rest[j]
	anim.arrays[rec.array] = rec.base


## FUN_0016dcf0: element -1 of the base buffer := the record matrix, bone k := Euler b x Euler a with its translation, under
## its parent (0xff: element -1); current := base.
func _rebuild(rec: Dictionary) -> void:
	anim.mem[rec.base - ELEMENT] = rec.matrix
	for k in rec.bones.size():
		var b: Array = rec.bones[k]
		var local := Transform3D(StageAnim.euler(b[8], b[9], b[10]) * StageAnim.euler(b[0], b[1], b[2]), Vector3(b[4], b[5], b[6]))
		var p := int(b[12])
		var parent: Transform3D = anim.mem.get(rec.base + ELEMENT * (p if p != 0xff else -1), Transform3D.IDENTITY)
		anim.mem[rec.base + ELEMENT * k] = parent * local
	anim.arrays[rec.array] = rec.base


## The array's buffer that is not current; the task's flip index (1 = end) as FUN_0016cea0 computes it.
func _other(rec: Dictionary) -> int:
	return 1 if int(anim.arrays.get(rec.array, rec.base)) == rec.base else 0


func _buffer(rec: Dictionary, flip: int) -> int:
	return rec.end if flip else rec.base


## FUN_0016cea0 (k < 0; with a point for the members of table 1) and FUN_0016d280 (k = i: moved by point 3i + 2): weight 1,
## the rest pose copied into the other buffer, then per piece a random spin axis at 0.1 / A (1 .. 1.1) turns a frame (either
## way) and a speed `normalize(start - O + U) x +0x54 (0.8 .. 1.2)`; O = the record position, U = point 0 - O (or +z), the
## pieces start where they are (+ the point - O with a point).  FUN_0016d280 first moves the pieces by `piece x M` (M = Euler
## of point 3i + 2's second vector, translation its first - O) and takes O = that first vector, U = point 3i + 3 - O.
func _debris(slot: Dictionary, rec: Dictionary, at, k: int) -> Dictionary:
	var a := f32nz(rec.a)
	var t := {kind = 0, slot = slot.index, rec = rec, dead = false, done = false, rate = 1.0 / (FPS * rec.time),
			gravity = rec.b, alpha = 1.0, time = 0.0, flip = _other(rec), bones = []}
	_set_weight(rec, 1.0)
	var o: Vector3 = rec.pos
	var pts: Array = rec.points
	var up := Vector3(0, 0, 1)
	var shift := Vector3.ZERO
	var move := Transform3D.IDENTITY
	if k >= 0:
		var q: Array = pts[3 * k + 2]
		var anchor := Vector3(q[0], q[1], q[2])
		var turn := Vector3(q[4], q[5], q[6])
		var aim: Array = pts[3 * k + 3]
		up = Vector3(aim[0], aim[1], aim[2]) - anchor
		move = Transform3D(StageAnim.euler(turn.x, turn.y, turn.z), anchor - o)
		o = anchor
	elif not pts.is_empty():
		up = Vector3(pts[0][0], pts[0][1], pts[0][2]) - o
	if at != null:
		shift = (at as Vector3) - o
	var cur := _buffer(rec, t.flip)
	anim.arrays[rec.array] = cur
	for j in rec.n:
		var bone: Transform3D = rec.rest[j]
		if k >= 0:
			bone = bone * move
		anim.mem[cur + ELEMENT * j] = bone
		var r: GameRng = anim.rng          # MT19937, as FUN_0016cea0 / FUN_0016d280 draw: x, y, z, the spin, its sign, the speed
		var axis := Vector3(r.mt_float() - 0.5, r.mt_float() - 0.5, r.mt_float() - 0.5).normalized()
		var spin: float = TICK * SPIN / a * (r.mt_float() * 0.099999994 + 1.0)
		if r.mt_int() > SIGN_WORD:
			spin = -spin
		var start := bone.origin
		var v: Vector3 = (start - o + up).normalized() * (rec.speed * (r.mt_float() * SPEED_RANGE + SPEED_LO))
		t.bones.append({axis = axis, spin = spin, v = v, start = start + shift})
	tasks.append(t)
	return t


## FUN_0016cea0: weight A of about 0 counts as 1.
static func f32nz(x: float) -> float:
	return 1.0 if absf(x) < 1e-05 else x


## FUN_0016dba8: weight 1 and element -1's translation := (point x, the record's y, point z); it stays until replaced.
func _mark(slot: Dictionary, rec: Dictionary, at: Vector3) -> Dictionary:
	_set_weight(rec, 1.0)
	var cur := int(anim.arrays.get(rec.array, rec.base))
	var e: Transform3D = anim.mem.get(cur - ELEMENT, Transform3D.IDENTITY)
	anim.mem[cur - ELEMENT] = Transform3D(e.basis, Vector3(at.x, rec.pos.y, at.z))
	var t := {kind = 1, slot = slot.index, rec = rec, dead = false, done = false}
	tasks.append(t)
	return t


## FUN_0016d830 / 0016d8d8: the record's first clip from frame +0x50 at +0x50 frames a frame; without clips the task ends at
## once and keeps its slot.
func _clip(slot: Dictionary, rec: Dictionary) -> Dictionary:
	var t := {kind = 2, slot = slot.index, rec = rec, dead = rec.clips.is_empty(), done = false, frame = rec.time,
			rate = rec.time * TICK, flip = 0, age = 0.0, sound = anim.stage_id == CLIP_SOUND_STAGE}
	if not t.dead:
		tasks.append(t)
	return t


func _run(t: Dictionary, dt: float) -> void:
	match int(t.kind):
		0:
			_run_debris(t, dt)
		2:
			_run_clip(t)
	if t.done:                          # the end callbacks FUN_0016d7d8 / 0016db60
		t.dead = true
		if t.kind == 0:
			_set_weight(t.rec, 0.0)
		var slot: Dictionary = slots[t.slot]
		if (t.kind == 0 or t.rec.flags & REPLAY_FLAG) and is_same(slot.task, t):
			slot.task = null


## FUN_0016d620: flip the buffers; piece j := its previous matrix turned by its spin, at v t + start - (0, B t^2 / 2, 0); the
## weight falls by 1 / (60 x +0x50) a frame (the end hides the record and frees its slot).
func _run_debris(t: Dictionary, dt: float) -> void:
	var rec: Dictionary = t.rec
	var prev := _buffer(rec, t.flip)
	t.flip ^= 1
	var cur := _buffer(rec, t.flip)
	anim.arrays[rec.array] = cur
	var tm: float = t.time
	var drop: float = t.gravity * 0.5 * tm * tm
	for j in t.bones.size():
		var b: Dictionary = t.bones[j]
		var p: Vector3 = b.v * tm + b.start
		p.y -= drop
		var old: Transform3D = anim.mem.get(prev + ELEMENT * j, Transform3D.IDENTITY)
		anim.mem[cur + ELEMENT * j] = Transform3D(old.basis * Basis(Quaternion(b.axis, b.spin * TAU)), p)
	t.alpha -= t.rate
	if t.alpha <= 0.0:
		t.alpha = 0.0
		t.done = true
	_set_weight(rec, t.alpha)
	t.time = tm + dt


## FUN_0016d938: ends when the reset freed its slot; flip the buffers, at the clip end loop (flag 4) or finish (no sample),
## sample the clip into the current buffer (FUN_001c2c58) and advance.
func _run_clip(t: Dictionary) -> void:
	var rec: Dictionary = t.rec
	if not is_same(slots[t.slot].task, t):
		t.dead = true
		return
	t.flip ^= 1
	var cur := _buffer(rec, t.flip)
	anim.arrays[rec.array] = cur
	var c: Dictionary = rec.clips[0]
	var last := float(int(c.frames) - 1)
	if t.frame >= last:
		if not rec.flags & LOOP_FLAG:
			t.done = true
			return
		while t.frame >= last:
			t.frame = StageAnim.f32(t.frame - last)
	anim._sample(c, t.frame, cur, rec.slots)
	t.frame = StageAnim.f32(t.frame + t.rate)
	if t.sound:                         # at point 0, or the array's element 0
		t.age = StageAnim.f32(t.age + StageAnim.f32(CLIP_DT))
		if StageAnim.f32(StageAnim.f32(CLIP_DT) * CLIP_SOUND_AT) <= t.age:
			var pts: Array = rec.points
			var at: Vector3 = Vector3(pts[0][0], pts[0][1], pts[0][2]) if not pts.is_empty() else \
					(anim.mem.get(cur, Transform3D.IDENTITY) as Transform3D).origin
			anim.sounds.append([CLIP_SOUND, at])
			t.sound = false
