class_name HandPose
extends RefCounted
## The fingers: a port of the hand system (A10 init FUN_001e7d18, shape FUN_001e7e78 = motion command 40, frame FUN_001e7ff8 in
## the 2ND task's tail, evaluation FUN_001c8b20; docs/formats/animation.md 2.5; identical in B03).  Each hand (0 left, 1 right)
## has two entries at fighter +0x41ac + 0x34 hand + 0x18 entry (+2 shape, +4 clip, +8 time, +0xc length, +0x10 speed, +0x14
## weight) playing clips of the hand pack a5/0002 (glb `extras.sc3_hands`: the table `shapes[resource id][shape x 2 + hand]`
## of the executable picks the clip) on the players fighter +0x20b0 + 0xb0 (1 - hand) + 0x58 entry (+4 clip, +8 time, +0x10
## the 15-slot mask, +0x18 the slot weights = the entry's weight a finger).  A frame: the entries' clocks run (wrapping at the
## clip's length), then FUN_001c8b20 samples both players of a hand (table 0x4c33c8: per finger an axis-angle and two hinges
## about +Z, interpolated between stored frames like the body clips; the left hand's rotations mirrored: x and z negated)
## and blends them into the finger slots by the weights, then toward the fingers of the array +0x2288 (the previous array
## when the shape last changed, relative to the current parent) by the hand's ease weights +0x2190 + 4 slot, 1 at a change and
## 0.9 times less every frame (0 while the run frame +0x4384 < 10).  The fingers keep their rest translations.

const RECORDS := 0x41ac
const HAND := 0x34
const ENTRY := 0x18
const PLAYERS := 0x20b0
const GROUP := 0xb0
const PLAYER := 0x58
const EASE := 0x2190
const PREV := 0x2288
const RES_ID := 0x2328
const SLOTS := 15
const FIRST_SLOT := [0x2f, 0x20]        # hand 0 (left): slots 0x2f..0x3d = bones 45..59; hand 1 (right): 0x20..0x2e = 30..44
const BONE_OFFSET := 2                  # matrix slot = engine bone + 2
const FINGER_FIRST := 30                # engine bones 30..59 (fighter glb extras.sc3_fingers)
const DECAY := 0.9
const EPS := 1e-06
const T16 := 1.5258789e-05

var vm: MotionVM
var m: EeMem
var clips: Array = []                   # [{frames, flags, rows: PackedByteArray (int16 x 25 a stored frame), n}]
var shapes := {}                        # resource id -> [72 clip indices]
var history: Array = [{}, {}, {}]       # world rotations of the finger slots per frame (n % 3): the three matrix arrays
var prev_ring := -1                     # +0x2288: the ring entry (array) of the frame before the last shape change


func _init(machine: MotionVM, extras: Dictionary) -> void:
	vm = machine
	m = machine.m
	for c in extras.get("clips", []):
		var rows := Marshalls.base64_to_raw(String(c.shorts))
		clips.append({frames = int(c.frames), flags = int(c.flags), rows = rows, n = rows.size() / 50})
	for k in extras.get("shapes", {}):
		shapes[int(k)] = extras.shapes[k]


func _entry(f: int, hand: int, entry: int) -> int:
	return f + RECORDS + HAND * hand + ENTRY * entry


func _player(f: int, hand: int, entry: int) -> int:
	return f + PLAYERS + GROUP * (1 - hand) + PLAYER * entry


## FUN_001c9978: the player's 15 slot weights and mask bits (5 fingers x 3 slots; below 1e-6 off).
func _weights(pl: int, w: float) -> void:
	for s in SLOTS:
		m.wf(pl + 0x18 + 4 * s, w)
	var bits := (1 << SLOTS) - 1
	m.w64(pl + 0x10, (m.u64(pl + 0x10) | bits) if w >= EPS else (m.u64(pl + 0x10) & ~bits))


## FUN_001e7d18: +0x2328 = the resource id; every hand on shape 0 at weight 1, its second entry off.
func setup(f: int) -> void:
	m.w16(f + RES_ID, m.u16(f + 0x2322))
	for hand in 2:
		m.w16(f + RECORDS - 4 + HAND * hand, hand)
		for entry in 2:
			m.w16(_entry(f, hand, entry), entry)
			m.w32(_player(f, hand, entry), 1)              # the hand pack (sc3_container_chunk(DAT_00523d30, 0))
			if entry == 0:
				set_shape(f, hand, 0, 0, 1.0)
			else:
				set_shape(f, hand, 1, -1, 0.0)


## FUN_001e7e78 (command 40: hand, entry, shape, [weight half / 100]): the entry plays the shape's clip from 0 at speed 1 and
## `weight`, the hand's ease weights restart at 1 toward the previous array; shape -1 stops the entry.
func set_shape(f: int, hand: int, entry: int, shape: int, weight: float) -> void:
	var e := _entry(f, hand, entry)
	var pl := _player(f, hand, entry)
	m.w16(e + 2, shape)
	if shape == -1:
		m.w16(e + 4, -1)
		_weights(pl, 0.0)
		return
	var table: Array = shapes.get(m.s16(f + RES_ID), [])
	var clip: int = int(table[shape * 2 + hand]) if shape * 2 + hand < table.size() and shape >= 0 else 0
	m.wf(e + 0x14, weight)
	m.w16(e + 4, clip)
	m.wf(e + 8, 0.0)
	m.wf(e + 0x10, 1.0)
	m.wf(e + 0xc, float(clips[clip].frames) if clip < clips.size() else 0.0)
	for s in SLOTS:
		m.wf(f + EASE + 4 * (FIRST_SLOT[hand] + s), 1.0)
	m.w32(f + PREV, m.u32(f + 0xb98))
	prev_ring = posmod(m.s32(f + 0x4384), 3)        # the array of the last pose step (+0x4384 counts it after apply)


## FUN_001e7ff8 (not for resource 0x3a): the entries' clocks, the players' clip / time / weights, the ease weights x 0.9.
func update(f: int) -> void:
	if m.s16(f + 0x2322) == 0x3a:
		return
	for hand in 2:
		var first: int = FIRST_SLOT[hand]
		var ease := EeMem.f(m.f32(f + EASE + 4 * first) * DECAY)
		if m.s32(f + 0x4384) < 10:
			ease = 0.0
		for entry in 2:
			var e := _entry(f, hand, entry)
			if m.s16(e + 4) == -1:
				continue
			var t := EeMem.f(m.f32(e + 8) + m.f32(e + 0x10))
			m.wf(e + 8, t)
			if m.f32(e + 0xc) <= t:
				m.wf(e + 8, EeMem.f(t - m.f32(e + 0xc)))
			var pl := _player(f, hand, entry)
			m.w32(pl + 4, m.s16(e + 4))
			m.wf(pl + 8, m.f32(e + 8))
			_weights(pl, m.f32(e + 0x14))
			for s in SLOTS:
				m.wf(f + EASE + 4 * (first + s), ease)


## A clip's 15 slot rotations at `time` (FUN_001c37b8's stored-frame interpolation, FUN_001c39c8 types 2 and 6).
func sample(clip: int, time: float) -> Array:
	var out := []
	if clip < 0 or clip >= clips.size():
		return out
	var c: Dictionary = clips[clip]
	var n := float(c.frames) + (1.0 if int(c.flags) & 0x10 else 0.0)
	var t := time
	if int(c.flags) & 4:
		t *= 0.5
		n = (n + 1.0) * 0.5
	elif int(c.flags) & 8:
		t *= 0.25
		n = (n + 3.0) * 0.25
	t = clampf(t, 0.0, n - 1.0)
	var i := int(t)
	var frac := 0.0 if n - 1.0 < float(i + 1) else t - float(i)
	var j := mini(i + 1, int(c.n) - 1) if frac > 0.0 else i
	i = mini(i, int(c.n) - 1)
	var rows: PackedByteArray = c.rows
	for k in 5:
		var a := 50 * i + 10 * k
		var b := 50 * j + 10 * k
		var q := _axis_angle(rows.decode_s16(a), rows.decode_s16(a + 2), rows.decode_s16(a + 4))
		if frac > 0.0:
			q = q.slerp(_axis_angle(rows.decode_s16(b), rows.decode_s16(b + 2), rows.decode_s16(b + 4)), frac)
		out.append(q)
		for h in 2:
			out.append(_hinge(rows.decode_s16(a + 6 + 2 * h), rows.decode_s16(b + 6 + 2 * h), frac))
	return out


## Type 2: (angle, azimuth, elevation) in 1/65536 turn -> (axis sin(pi t), cos(pi t)), axis = (cos el cos az, sin el,
## -sin az cos el) (a5_parse.quat_axis_angle).
static func _axis_angle(a: int, az: int, el: int) -> Quaternion:
	var s := sin(PI * a / 65536.0)
	var u := TAU * az / 65536.0
	var v := TAU * el / 65536.0
	return Quaternion(cos(v) * cos(u) * s, sin(v) * s, -sin(u) * cos(v) * s, cos(PI * a / 65536.0))


## Type 6: an angle about +Z, interpolated toward the next frame's within half a turn.
static func _hinge(a: int, b: int, frac: float) -> Quaternion:
	var bb := b
	while a - bb > 0x7fff:
		bb += 0x10000
	while a - bb < -0x8000:
		bb -= 0x10000
	var ang := (float(a) * (1.0 - frac) + float(bb) * frac) * T16
	return Quaternion(0.0, 0.0, sin(PI * ang), cos(PI * ang))


## FUN_001c8b20 on the skeleton: the local rotations of the finger bones (`bone_of[engine bone]` -> skeleton bone), `place` the
## skeleton's world transform.  Records the world rotations of this frame for the ease of a later shape change.
func apply(f: int, skeleton: Skeleton3D, place: Transform3D, bone_of: Dictionary) -> void:
	var frame := m.s32(f + 0x4384)
	var target: Dictionary = history[prev_ring] if prev_ring >= 0 and prev_ring != posmod(frame, 3) else {}
	var now := {}
	for hand in 2:
		var first: int = FIRST_SLOT[hand]
		var cur := []
		for s in SLOTS:
			var b: int = bone_of.get(first + s - BONE_OFFSET, -1)
			cur.append(skeleton.get_bone_rest(b).basis.get_rotation_quaternion() if b >= 0 else Quaternion.IDENTITY)
		for entry in 2:
			var pl := _player(f, hand, entry)
			var mask := m.u64(pl + 0x10)
			if mask == 0:
				continue
			var smp := sample(m.s32(pl + 4), m.f32(pl + 8))
			if smp.is_empty():
				continue
			for s in SLOTS:
				if mask & (1 << s) == 0:
					continue
				var q: Quaternion = smp[s]
				if hand == 0:
					q = Quaternion(-q.x, q.y, -q.z, q.w)
				cur[s] = (cur[s] as Quaternion).slerp(q, m.f32(pl + 0x18 + 4 * s))
		for s in SLOTS:
			var b: int = bone_of.get(first + s - BONE_OFFSET, -1)
			if b < 0:
				continue
			var w := m.f32(f + EASE + 4 * (first + s))
			var p := skeleton.get_bone_parent(b)
			if w > EPS and target.has(b) and p >= 0:
				var parent := (place.basis * skeleton.get_bone_global_pose(p).basis).get_rotation_quaternion()
				cur[s] = (cur[s] as Quaternion).slerp(parent.inverse() * (target[b] as Quaternion), w)
			skeleton.set_bone_pose_rotation(b, cur[s])
	skeleton.force_update_all_bone_transforms()
	for hand in 2:
		for s in SLOTS:
			var b: int = bone_of.get(FIRST_SLOT[hand] + s - BONE_OFFSET, -1)
			if b >= 0:
				now[b] = (place.basis * skeleton.get_bone_global_pose(b).basis).get_rotation_quaternion()
	history[posmod(frame, 3)] = now
