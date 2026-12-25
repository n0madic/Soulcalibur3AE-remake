class_name SwingSystem
extends RefCounted
## Spring physics of the `__SWING` bones: a port of the EE engine (docs/formats/model.md 5.6; A10 addresses, identical in B03).
##
## Matrices: the EE stores row vectors (rows = axes, row 3 = origin, world = local * parent); here every matrix is a Godot
## Transform3D with basis columns = those rows and origin = row 3, so `parent * local` and `T * point` mean the same thing.
## Angles are in turns.  Bone matrices are passed as an Array[Transform3D] indexed by the engine bone index.
##
## Per frame: `step(mats, wind, floor_y)` = one sc3_collision_pass (0x1cb1e8) for the fighter's chains, then the chains of
## its weapon (records marked `weapon`, model.md 5.5); `reset()` + 10 calls = the engine's reset (fighter + 0x22a0, FUN_001cfe08).
## The engine runs the pass on matrices of `buki_N` divided by the weapon's scale (the fighter's `weapon_scale`) and scales
## them back afterwards; `step` does the same with the matrices it is given.  It then scales the axes of the weapon's nested bones
## too, the first nine of its block (`Spring.late`: the others stay at 1), and leaves their origins: the pass three frames later
## reads them so (`frame`), and `write_back` gives the skeleton's bones both.

const EPS := 1e-6
const NONE := 0xff
const BODY_LIMIT := 0x15            # centrifugal term only for springs whose parent is a body bone (FUN_001cf040)
const SETTLE_PASSES := 10           # the passes of the frame that takes a reset request
const WEAPON_SLOTS := [21, 30]      # buki_1..buki_9: their scale is taken out for the pass and put back (0x1cb1e8)


class Spring:
	var bone: int
	var name: String
	var parent: int                 # engine bone index (0xff = none)
	var t: Vector3
	var rest: Basis                 # E: rest rotation (+0x20)
	var length: float               # L (+0x00)
	var radius: float
	var k: float
	var damp: float
	var mode_a: int
	var mode_b: int
	var ext_mode: int               # +0x3f: 0 plain, 1 point collisions, 2 sweeps + second force mode
	var weight_a: float
	var weight_b: float
	var wind_on: bool
	var wind_weight: float
	var flags: int
	var weapon := false              # a spring of the fighter's weapon (context + 0x14 chains)
	var late := false                # ... past the nine matrices the pass scales (WeaponAttach.SCALED_BONES)
	var chain := false               # a kind-1 weapon joint of a chained weapon (FUN_001cfe40, vtable 0x4b2db8)
	var el_lim := Vector2.ZERO
	var az_lim := Vector2.ZERO
	var link_names: Array = []
	var coll_names: Array = []
	# run-time state (the spring object)
	var links: Array = []           # [[spring index, rest length]], deduplicated by the chain builder
	var colls: Array = []           # collider indices (contacts may add more, at most 4)
	var cache: Array = []           # per collider: 5 collider-local points: [0] particle, [1 + m] midpoint to link m
	var parent_spring := -1
	var chain_index := 0
	var P := Vector3.ZERO           # +0x60 particle
	var N := Vector3.ZERO           # +0x70 new particle
	var V := Vector3.ZERO           # +0x80 velocity
	var state_step := 0             # +0x53
	var state_commit := 0           # +0x52


class Collider:
	var bone: int
	var name: String
	var parent: int
	var kind: int                   # 12 ellipsoid, 13 plane, 18 capsule
	var local: Transform3D
	var shape := Vector3.ZERO       # inverse radii (12), normal (13), (half length, radius, 0) (18)
	var world := Transform3D.IDENTITY
	var inverse := Transform3D.IDENTITY


class Chain:
	var members: Array = []         # spring indices in bone order
	var prev := Transform3D.IDENTITY  # parent matrix of the previous pass (+0x00)
	var flagged := false            # +0x4b: a member has flags & 3
	var weapon := false              # weapon chain: run after the fighter's, without the +0x4b branch
	# The solver's tables, set once the chains are built (_index_chains), so a pass allocates nothing per chain: the members'
	# springs, each member's anchor particle (the chain index of its parent spring, -1 = a bone), the particles x and the
	# collider counts before the contacts (both rewritten every pass).
	var refs: Array = []
	var anchor := PackedInt32Array()
	var x: Array = []
	var ncoll := PackedInt32Array()


var springs: Array = []
var colliders: Array = []
var chains: Array = []
var c1 := 1.0
var bone_count := 0
var ctx70 := 0                      # fighter + 0xbc0 + 0x70: selects frozen (3) / active (1) for flagged chains
var chain_mode := 0                 # fighter + 0xbc0 + 0x1c (FUN_001e6838): 0 the chain springs follow the clip, 1 with gravity
var chain_weight := 0.0             # fighter + 0xbc0 + 0x24: the share of the chain springs' physics over the clip pose
var _desc := {}
var paused := false                 # DAT_004e5100
var stage := false                  # a stage's springs (FUN_001d0958): the pass without the centrifugal term and the weapon slots
# per pass globals (0x55bcf0 .. 0x55bd28)
var _wind := Vector3.ZERO
var _wind_n := Vector3.ZERO
var _cf_on := false
var _cf_origin := Vector3.ZERO
var _cf_axis := Vector3.ZERO
var _cf_angle := 0.0
var _floor := 0.0
var _hit := Hit.new()               # the collider tests' result (_sweep, _point_test), reused: a test allocates nothing


func _init(desc: Dictionary, fighter_id := -1) -> void:
	_desc = desc
	c1 = float(desc.get("c1", 1.0))
	var spring_of := {}
	var coll_of := {}
	for d in desc.get("colliders", []):
		var c := Collider.new()
		c.bone = int(d["bone"])
		c.name = d["name"]
		c.parent = int(d["parent_bone"])
		c.kind = int(d["kind"])
		var t := _v3(d["t"])
		var rot := Basis.IDENTITY
		if d.has("rot"):
			rot = Basis(_quat(d["rot"]))
		c.local = Transform3D(rot, t)
		if c.kind == 12:
			c.shape = _v3(d["inv_radii"])
		elif c.kind == 13:
			c.shape = _v3(d["normal"])
		else:
			c.shape = Vector3(float(d["capsule"][0]), float(d["capsule"][1]), 0.0)
		coll_of[c.name] = colliders.size()
		colliders.append(c)
		bone_count = maxi(bone_count, c.bone + 1)
	for d in desc.get("springs", []):
		var s := Spring.new()
		s.bone = int(d["bone"])
		s.name = d["name"]
		s.parent = int(d["parent_bone"])
		s.t = _v3(d["t"])
		s.rest = Basis(_quat(d["rest"]))
		s.length = float(d["length"])
		s.radius = float(d["radius"])
		s.k = float(d["k"])
		s.damp = float(d["damp"])
		s.mode_a = int(d["mode_a"])
		s.mode_b = int(d["mode_b"])
		s.ext_mode = int(d["ext_mode"])
		s.weight_a = float(d["weight_a"])
		s.weight_b = float(d["weight_b"])
		s.wind_on = bool(d["wind"])
		s.wind_weight = float(d["wind_weight"])
		s.flags = int(d["flags"])
		s.weapon = bool(d.get("weapon", false))
		s.late = bool(d.get("late", false))
		s.el_lim = Vector2(float(d["el_limits"][0]), float(d["el_limits"][1]))
		s.az_lim = Vector2(float(d["az_limits"][0]), float(d["az_limits"][1]))
		s.link_names = d["links"]
		s.coll_names = d["colliders"]
		spring_of[s.name] = springs.size()
		springs.append(s)
		bone_count = maxi(bone_count, s.bone + 1)
	_chain_springs(desc.get("joints", []), fighter_id, spring_of)
	for s in springs:
		for n in s.coll_names:
			if coll_of.has(n):
				s.colls.append(coll_of[n])
				s.cache.append(_empty_cache())
	_build_chains(spring_of)


## FUN_001ca468 case 1 / FUN_001cfe40: for the fighters 4 / 0xb / 0x4b / 0x51 the weapon's kind-1 joints are springs (Li Long
## 0x51 only buki_1 / buki_2) of the subclass 0x4b2db8: the spring init FUN_001cf9d0 on the joint's record (no colliders, links
## or wind), then L (+0x90), k (+0x34, the gravity), the damping and weight A (+0x38 / +0x44) and the limits (+0x240: elevation
## -0.25 .. 0.25, azimuth -0.5 .. 0.5 turns): Ivy / Aurelia 0.175 m, 0.02, 0.75; Maxi / Li Long 0.2 m (buki_1) or 0.5 m,
## 0.01, 0.95.
const CHAIN_IVY := [0xb, 0x4b]
const CHAIN_MAXI := [4, 0x51]


func _chain_springs(joints: Array, fighter_id: int, spring_of: Dictionary) -> void:
	if fighter_id not in CHAIN_IVY + CHAIN_MAXI:
		return
	var ivy := fighter_id in CHAIN_IVY
	for d in joints:
		var bone := int(d["bone"])
		if fighter_id == 0x51 and bone > 22:
			continue
		var s := Spring.new()
		s.bone = bone
		s.name = d["name"]
		s.parent = int(d["parent_bone"])
		s.t = _v3(d["t"])
		s.rest = Basis(_quat(d["rest"]))
		s.length = 0.17499999 if ivy else (0.19999999 if bone == 21 else 0.5)
		s.radius = 0.0
		s.k = 0.02 if ivy else 0.0099999998
		s.damp = 0.75 if ivy else 0.94999999
		s.weight_a = s.damp
		s.mode_b = 3
		s.wind_on = false
		s.weapon = true
		s.chain = true
		s.el_lim = Vector2(-0.25, 0.25)
		s.az_lim = Vector2(-0.5, 0.5)
		spring_of[s.name] = springs.size()
		springs.append(s)
		bone_count = maxi(bone_count, s.bone + 1)


## FUN_001ca468 / FUN_001cfd48: chains = connected components of "parent is a spring" and the link lists, in bone order.
## The weapon's springs are built by a second call (weapon id >= 0) into their own list, which the pass runs after the
## fighter's; there every spring takes the "parent may be a spring" branch, a CHAR spring only when its parent is > 0x1d.
func _build_chains(spring_of: Dictionary) -> void:
	var by_bone := {}
	for i in springs.size():
		by_bone[springs[i].bone] = i
	var order: Array = by_bone.keys()
	order.sort()
	var group := {}                 # spring index -> group id
	var next_id := 0
	for b in order:
		var i: int = by_bone[b]
		var s: Spring = springs[i]
		var link_idx: Array = []
		for n in s.link_names:
			if spring_of.has(n):
				link_idx.append(spring_of[n])
		if not group.has(i):
			if s.weapon or s.parent > 0x1d:     # the parent may be a spring
				if by_bone.has(s.parent) and group.has(by_bone[s.parent]):
					group[i] = group[by_bone[s.parent]]
				else:
					group[i] = next_id
					next_id += 1
			else:
				var found := false
				for j in link_idx:
					if group.has(j):
						group[i] = group[j]
						found = true
						break
				if not found:
					group[i] = next_id
					next_id += 1
		var g: int = group[i]
		for j in link_idx:          # FUN_001cfd48: merge the link's group into this one
			if group.has(j) and group[j] != g:
				var old: int = group[j]
				for x in group.keys():
					if group[x] == old:
						group[x] = g
			group[j] = g
			s.links.append([j, 0.0])
		if by_bone.has(s.parent):
			s.parent_spring = by_bone[s.parent]
	for weapon_list in [false, true]:    # context + 0xc, then context + 0x14
		for g in next_id:
			var ch := _make_chain(g, weapon_list, order, by_bone, group)
			if not ch.members.is_empty():
				chains.append(ch)
	_index_chains()


## The chains' solver tables (Chain.refs / anchor / x / ncoll) from their members.  The links are read where they are used:
## tests replace a spring's links after the build (test_swing.gd _inject).
func _index_chains() -> void:
	for ch: Chain in chains:
		ch.refs.clear()
		ch.anchor.clear()
		for i in ch.members:
			var s: Spring = springs[i]
			ch.refs.append(s)
			ch.anchor.append(springs[s.parent_spring].chain_index if s.parent_spring >= 0 else -1)
		ch.x.resize(ch.members.size())
		ch.ncoll.resize(ch.members.size())


## Members of group g (in bone order) of the fighter's or of the weapon's springs.
func _make_chain(g: int, weapon_list: bool, order: Array, by_bone: Dictionary, group: Dictionary) -> Chain:
	var ch := Chain.new()
	ch.weapon = weapon_list
	for b in order:
		var i: int = by_bone[b]
		var s: Spring = springs[i]
		if group[i] != g or s.weapon != weapon_list:
			continue
		s.chain_index = ch.members.size()
		ch.members.append(i)
		if s.flags & 3:
			ch.flagged = true
		for l in s.links:           # keep each link pair once, at the member that comes first
			var o: Spring = springs[l[0]]
			var m := 0
			while m < o.links.size():   # the engine fills the hole with the last entry and checks it again
				if o.links[m][0] == i:
					o.links[m] = o.links[o.links.size() - 1]
					o.links.remove_at(o.links.size() - 1)
				else:
					m += 1
	return ch


## A reset request's (fighter +0x22a0) first half: FUN_001cfe08 on every chain of the fighter's list (+0xbcc, context + 0xc), whose
## springs re-initialise on the next pass.  The weapon's chains (+0xbd4, context + 0x14) are not in that list and swing on: they
## initialise once, on the first pass after the weapon's load.  [C code, sc3_fighter_task_2nd_hitreact B03 0x1daca0; C capture:
## the console's scene 0xa0, whose severed tail, weapon springs, runs on through the requests of the camera's cuts]
func reset() -> void:
	for s in springs:
		if s.weapon:
			continue
		s.state_step = 0
		s.state_commit = 0


## The EE keeps three bone-matrix arrays and rotates them every frame (fighter + 0xb94); the pose evaluator does not write
## the spring bones, so before a pass their slots hold what was committed three frames earlier (verified on the emulator
## capture, model.md 5.6).  `mats` holds this frame's pose of the other bones; the spring bones are filled in, `passes`
## physics passes run on the same array (10 after a reset), the result is kept for three frames later.  `recorded`: `step`'s.
const RING := 3
var _ring: Array = range(RING).map(func(_i: int) -> Dictionary: return {})
var _slot := 0


func frame(mats: Array, wind: Vector3, floor_y: float, passes := 1, recorded := false) -> void:
	var buf: Dictionary = _ring[_slot]
	for s in springs:               # bone order: a spring parent is filled before its children
		if s.chain:                 # the evaluator writes the weapon joints: this frame's clip pose
			continue
		mats[s.bone] = buf[s.bone] if buf.has(s.bone) else _rest_world(s, mats)
	for i in passes:
		step(mats, wind, floor_y, recorded)
	for s in springs:
		buf[s.bone] = mats[s.bone]
	_slot = (_slot + 1) % _ring.size()


## Reset request (fighter + 0x22a0): every spring restarts at its rest, then 10 passes in the same frame.
func settle(mats: Array, wind: Vector3, floor_y: float) -> void:
	reset()
	frame(mats, wind, floor_y, SETTLE_PASSES)


## The pass's spring matrices `mats` (engine bone -> world) written back into `skeleton` as local poses; `bones`: engine bone ->
## skeleton bone, `g`: the skeleton's global transform.  A bone hanging from its spring parent in the skeleton is read in that
## parent's new matrix; any other in its skeleton parent's pose, or in the skeleton's frame for a bone at the skeleton's top
## level: the weapon joints, which WeaponAttach.placed_bones puts there whatever their spring parent (Ivy's buki_2 .. on buki_1).
## The nested weapon springs' axes hold the scale `step` left on them.
func write_back(skeleton: Skeleton3D, bones: Dictionary, mats: Array, g: Transform3D) -> void:
	for s in springs:
		if not bones.has(s.bone) or s.parent == NONE:
			continue
		var b: int = bones[s.bone]
		var sp := skeleton.get_bone_parent(b)
		var parent: Transform3D
		if sp >= 0 and sp == bones.get(s.parent, -1):
			parent = mats[s.parent]
		else:
			parent = g * (skeleton.get_bone_global_pose(sp) if sp >= 0 else Transform3D.IDENTITY)
		var local: Transform3D = parent.affine_inverse() * mats[s.bone]
		if s.weapon and not s.chain and sp >= 0:
			skeleton.set_bone_pose_scale(b, (mats[s.bone] as Transform3D).basis.get_scale() / parent.basis.get_scale())
		skeleton.set_bone_pose_position(b, local.origin)
		skeleton.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())


## One sc3_collision_pass for this fighter's springs: colliders, then every chain (centrifugal term, integrate, solve,
## commit).  `mats` (engine bone index -> world) must hold the pose of this frame; the spring bones are written into it.  On a
## K.O. replay's `recorded` pose the pass (mode 1) puts the scale back on the weapon's slots alone, not on its nested bones.
func step(mats: Array, wind: Vector3, floor_y: float, recorded := false) -> void:
	_floor = floor_y
	_wind = wind
	if wind.length_squared() < EPS:
		_wind = Vector3.ZERO
		_wind_n = Vector3.ZERO
	else:
		_wind_n = wind.normalized()
	var scaled := {}                # 0x102488 / 0x102440: axis lengths of the weapon slots, divided out
	for i in range(WEAPON_SLOTS[0], 0 if stage else mini(WEAPON_SLOTS[1], mats.size())):
		var m: Transform3D = mats[i]
		var sc := Vector3(m.basis.x.length(), m.basis.y.length(), m.basis.z.length())
		if sc.x > EPS and sc.y > EPS and sc.z > EPS and not sc.is_equal_approx(Vector3.ONE):
			scaled[i] = sc
			mats[i] = _on_axes(m, Vector3.ONE / sc)
	for c in colliders:             # FUN_001ccb98
		c.world = mats[c.parent] * c.local if c.parent != NONE else c.local
		c.inverse = _rigid_inverse(c.world)
	for ch in chains:
		_chain_pass(ch, mats)
	for i in scaled:
		var m: Transform3D = mats[i]
		var sc: Vector3 = scaled[i]
		mats[i] = _on_axes(m, sc)
	if recorded or not scaled.has(WEAPON_SLOTS[0]):
		return
	for s in springs:               # the rest of the block's first nine matrices: buki_1's scale (DAT_0055b650)
		if s.weapon and not s.chain and not s.late:
			mats[s.bone] = _on_axes(mats[s.bone], scaled[WEAPON_SLOTS[0]])


## 0x102440: `m` with its axes times the scale `sc`, its origin kept.
static func _on_axes(m: Transform3D, sc: Vector3) -> Transform3D:
	return Transform3D(Basis(m.basis.x * sc.x, m.basis.y * sc.y, m.basis.z * sc.z), m.origin)


func _chain_pass(ch: Chain, mats: Array) -> void:
	var first: Spring = ch.refs[0]
	if ch.flagged and not ch.weapon and first.state_commit != 0:     # the weapon loop has no +0x4b branch
		var mode := 1 if ctx70 == 0 else 3
		if first.state_commit == mode:
			for idx in range(1, ch.refs.size()):
				var o: Spring = ch.refs[idx]
				if o.state_commit != mode:
					o.state_commit = mode
					o.state_step = mode
					if mode == 3:
						break
		else:
			first.state_commit = mode
			first.state_step = mode
			if mode != 3:
				for idx in range(1, ch.refs.size()):
					var o: Spring = ch.refs[idx]
					if o.state_commit != mode:
						o.state_commit = mode
						o.state_step = mode
	# centrifugal term from the rotation of the chain's parent bone since the previous pass (a chained weapon's root joint has
	# no parent bone in the weapon; its force FUN_001cffe0 has no centrifugal term)
	_cf_on = false
	if first.parent != NONE and not stage:
		var pw: Transform3D = mats[first.parent]
		var q := _matrix_quat(pw.basis * ch.prev.basis.transposed())
		_cf_origin = pw.origin
		_cf_axis = Vector3(q.x, q.y, q.z)
		_cf_angle = absf(2.0 * _atan2_turns(sqrt(absf(1.0 - q.w * q.w)), q.w))
		_cf_on = not (absf(_cf_angle) < EPS or _cf_axis.length_squared() < EPS)
		ch.prev = pw
	for s: Spring in ch.refs:
		if s.chain:
			_chain_force(s)
			continue
		match s.state_step:
			1: _integrate(s, mats)
			2: _follow(s, mats)
			3:
				if not paused:
					_init_spring(s, mats, false)
			_: _init_spring(s, mats, true)
	_solve(ch, mats)


# --- spring states ----------------------------------------------------------------------------------------------------

func _rest_world(s: Spring, mats: Array) -> Transform3D:
	var m := Transform3D(s.rest, s.t)
	return mats[s.parent] * m if s.parent != NONE else m


## FUN_001cf7c8 (init) / FUN_001cf6c8 (state 3): the bone at its rest, the particle at its tip.
func _init_spring(s: Spring, mats: Array, change_state: bool) -> void:
	var m := _rest_world(s, mats)
	mats[s.bone] = m
	s.P = m * Vector3(s.length, 0, 0)
	s.N = s.P
	s.V = Vector3.ZERO
	if change_state:
		s.state_step = 2 if s.k < EPS else 1


## FUN_001cf040.  Unlike init, follow and commit it has no test for a missing parent: with NONE the wind and the modes
## 2 / 4 / 5 read the matrix 255, past the fighter's matrix array (model.md 5.6).  Only NUNOa2 of the fighters 0016 / 0018
## has no parent and nothing is skinned to it, so the port reads the identity there.
func _integrate(s: Spring, mats: Array) -> void:
	if paused:
		return
	var pw: Transform3D = mats[s.parent] if s.parent != NONE else Transform3D.IDENTITY
	var d := s.V * s.damp
	if _cf_on and s.parent < BODY_LIMIT:
		var c := s.P - _cf_origin
		var b := _cf_axis.cross(c).cross(_cf_axis).normalized()
		d += b * (b.dot(c) * _cf_angle)
	if s.wind_on:
		var b: Vector3
		if s.parent_spring < 0:
			b = s.P - pw * s.t
		else:
			b = s.P - springs[s.parent_spring].P
		if b.length_squared() > EPS:
			b = b.normalized()
			var f := minf(absf(_wind_n.dot(b)), 1.0)
			d += _wind * ((1.0 - f) * s.wind_weight)
	var two := s.ext_mode != 0
	for it in (2 if two else 1):
		var mode := s.mode_a if it == 0 else s.mode_b
		var sv := s.k
		if two:
			sv *= s.weight_a if it == 0 else s.weight_b
		sv *= c1
		match mode:
			0: d += Vector3(0, -sv, 0)
			1: d += Vector3(0, sv, 0)
			2: d += pw.basis.x * sv
			4: d += (pw.basis * s.rest).x * sv
			5:
				var m := pw * Transform3D(s.rest, s.t)
				var c := m.basis.x * s.length + m.origin - s.P
				if sv < c.length():
					c = c.normalized() * sv
				d += c
	s.N = s.P + d
	if s.parent_spring >= 0:
		var p: Spring = springs[s.parent_spring]
		var e := s.P - p.P
		var l2 := e.length_squared()
		if l2 > EPS:
			p.N += e * sqrt(d.length_squared() / l2)


func _anchor_of(s: Spring, mats: Array) -> Vector3:
	if s.parent_spring >= 0:
		return springs[s.parent_spring].N
	if s.parent == NONE:
		return s.t
	return mats[s.parent] * s.t


## FUN_001cf538 (k = 0): keep the direction of link 0.
func _follow(s: Spring, mats: Array) -> void:
	if paused:
		return
	var o: Spring = springs[s.links[0][0]]
	s.N = (o.N - _anchor_of(o, mats)).normalized() * s.length + _anchor_of(s, mats)


## FUN_001cf8c8: link rest lengths and the collider-local copies of the particle.
func _measure(s: Spring) -> void:
	for l in s.links:
		l[1] = s.P.distance_to(springs[l[0]].P)
	for k in s.colls.size():
		s.cache[k][0] = colliders[s.colls[k]].inverse * s.P
	s.state_commit = 2 if s.k < EPS else 1


## FUN_001ced30.
func _commit(s: Spring, mats: Array) -> void:
	var m := _rest_world(s, mats)
	var minv := _rigid_inverse(m)
	var o := m.origin
	s.N = o + (s.N - o).normalized() * s.length
	if not paused:
		if s.N.y < _floor:
			s.N.y = _floor
		var l := minv * s.N
		var el := _atan2_turns(-l.z, sqrt(l.x * l.x + l.y * l.y))
		var az := _atan2_turns(l.y, l.x)
		var clamped := false
		if el < s.el_lim.x or s.el_lim.y < el:
			clamped = true
			el = s.el_lim.x if el < s.el_lim.x else s.el_lim.y
		if az < s.az_lim.x or s.az_lim.y < az:
			clamped = true
			az = s.az_lim.x if az < s.az_lim.x else s.az_lim.y
		if clamped:
			s.N = m * _direction(el, az)
	var w := Transform3D(_shortest_arc(m.basis.x, s.N - o) * m.basis, o)
	mats[s.bone] = w
	if not paused:
		s.N = w.basis.x * s.length + w.origin
		s.V = s.N - s.P
		s.P = s.N
		for k in s.colls.size():
			s.cache[k][0] = colliders[s.colls[k]].inverse * s.P


func _commit_state(s: Spring, mats: Array) -> void:
	if s.chain:
		_chain_commit(s, mats)
		return
	match s.state_commit:
		1: _commit(s, mats)
		2:
			_follow(s, mats)
			_commit(s, mats)
			s.P = s.N
		3: s.P = s.N
		_: _measure(s)


## FUN_001cffe0 (the chain springs' +0x14): N = P + V x damping, plus (0, -k, 0) x c1 in mode 1 (no centrifugal term, no
## wind: +0x50 = 0, no push on the parent spring).
func _chain_force(s: Spring) -> void:
	if paused:
		return
	var d := s.V * s.damp
	if chain_mode == 1:
		d.y -= s.k * c1
	s.N = s.P + d


## FUN_001d01b0 (the chain springs' +0x1c, their measure never runs so the solve leaves N as it is): in mode 0 or at weight
## <= 1e-6 the joint keeps the clip pose (its parent spring's particle goes to its origin) and the particle sits at the tip
## (L along x); else the root's particle is put back at L from the joint, a child is anchored at its parent spring's
## particle (t := parent^-1 x N_parent), committed like a spring (FUN_001ced30) and blended with the clip pose by the weight
## (FUN_001d01b0 -> FUN_00101938: clip at 0, physics at 1), its particle at the blended tip.  V = N - P, P = N.
func _chain_commit(s: Spring, mats: Array) -> void:
	var slot: Transform3D = mats[s.bone]
	if chain_mode == 0 or chain_weight <= EPS:
		if s.bone != 21 and s.parent_spring >= 0:
			var p: Spring = springs[s.parent_spring]
			p.N = slot.origin
			p.P = p.N
		s.N = slot * Vector3(s.length, 0, 0)
		s.V = s.N - s.P
		s.P = s.N
		return
	var old := s.P
	if s.parent_spring < 0:
		var o := slot.origin
		s.N = o + (s.N - o).normalized() * s.length
	else:
		var clip := slot
		s.t = _rigid_inverse(mats[s.parent]) * springs[s.parent_spring].N
		_commit(s, mats)
		var w: Transform3D = PoseBlend.olerp(clip, mats[s.bone], chain_weight)
		mats[s.bone] = w
		s.N = w.origin + w.basis.x * s.length
	s.V = s.N - old
	s.P = s.N


# --- chain solver (FUN_001cd468) --------------------------------------------------------------------------------------

func _solve(ch: Chain, mats: Array) -> void:
	if paused:
		return
	var refs := ch.refs
	var n := refs.size()
	var x := ch.x
	var anchor := ch.anchor         # chain index of the anchor particle, -1 = a bone
	var unmeasured := false
	for idx in n:
		var s: Spring = refs[idx]
		x[idx] = s.N
		if unmeasured or s.state_commit == 0:
			unmeasured = true
			continue
		var a := _anchor_x(ch, idx, x, anchor, mats)
		x[idx] = _project(a, x[idx], s.length)
	var ncoll0 := ch.ncoll
	for idx in n:
		var s: Spring = refs[idx]
		ncoll0[idx] = s.colls.size()
	if not unmeasured:
		_link_pass(ch, x, anchor, mats)
		for idx in n:
			var s: Spring = refs[idx]
			var a := _anchor_x(ch, idx, x, anchor, mats)
			if s.k >= EPS:
				x[idx] = _project(a, x[idx], s.length)
				for k in s.colls.size():
					_collide_particle(ch, idx, k, a, x, anchor, mats)
			else:
				var j: int = springs[s.links[0][0]].chain_index
				x[idx] = x[j] - _anchor_x(ch, j, x, anchor, mats) + a
		_link_pass(ch, x, anchor, mats)
		for idx in n:
			var s: Spring = refs[idx]
			if s.ext_mode == 1:
				continue
			for k in ncoll0[idx]:
				for m in s.links.size():
					_collide_edge(ch, idx, k, m, x, anchor, mats)
	for idx in n:
		var s: Spring = refs[idx]
		s.N = x[idx]
		_commit_state(s, mats)
		x[idx] = s.N
	for idx in n:
		var s: Spring = refs[idx]
		for k in s.colls.size():
			var inv: Transform3D = colliders[s.colls[k]].inverse
			for m in s.links.size():
				var j: int = springs[s.links[m][0]].chain_index
				s.cache[k][1 + m] = inv * (x[idx] * 0.5 + x[j] * 0.5)


func _anchor_x(ch: Chain, idx: int, x: Array, anchor: PackedInt32Array, mats: Array) -> Vector3:
	var a := anchor[idx]
	if a >= 0:
		return x[a]
	return _anchor_of(ch.refs[idx], mats)


static func _project(a: Vector3, p: Vector3, length: float) -> Vector3:
	return a + (p - a) * (length / (p - a).length())


func _link_pass(ch: Chain, x: Array, anchor: PackedInt32Array, mats: Array) -> void:
	var refs := ch.refs
	for idx in refs.size():
		var s: Spring = refs[idx]
		for l in s.links:
			var j: int = springs[l[0]].chain_index
			var r: float = l[1]
			var d: Vector3 = x[idx] - x[j]
			var dd := d.length_squared()
			if r * r < dd:
				var f := 0.5 - 0.5 * r / sqrt(dd)
				x[idx] -= d * f
				x[j] += d * f
				x[idx] = _project(_anchor_x(ch, idx, x, anchor, mats), x[idx], s.length)
				var o: Spring = refs[j]
				x[j] = _project(_anchor_x(ch, j, x, anchor, mats), x[j], o.length)


func _collide_particle(ch: Chain, idx: int, k: int, a: Vector3, x: Array, anchor: PackedInt32Array, mats: Array) -> void:
	var s: Spring = ch.refs[idx]
	var c: Collider = colliders[s.colls[k]]
	if s.ext_mode == 1:
		var tip: Vector3 = a + (x[idx] - a).normalized() * s.radius
		var r := _point_test(c, tip)
		if r.hit:
			x[idx] = _project(a, tip + r.push, s.length)
		return
	var prev: Vector3 = c.world * s.cache[k][0]
	var mid := _project(a, prev * 0.5 + x[idx] * 0.5, s.length)
	var r := _sweep(c, a, mid, prev)
	if (r.bits & 1) != 0 and anchor[idx] >= 0:        # the anchor particle starts inside: it collides too from now on
		var p: Spring = ch.refs[anchor[idx]]
		if not p.colls.has(s.colls[k]) and p.colls.size() < 4:
			p.colls.append(s.colls[k])
			p.cache.append(_empty_cache())
	if r.bits == 0 or r.t0 <= EPS or 0.999999 <= r.t0:
		var r2 := _sweep(c, a, x[idx], prev)
		if r2.bits != 0 and EPS < r2.t0 and r2.t0 < 0.999999:
			x[idx] = _project(_anchor_x(ch, idx, x, anchor, mats), x[idx] + r2.push, s.length)
	else:
		x[idx] = _project(_anchor_x(ch, idx, x, anchor, mats), mid + r.push, s.length)


func _collide_edge(ch: Chain, idx: int, k: int, m: int, x: Array, anchor: PackedInt32Array, mats: Array) -> void:
	var s: Spring = ch.refs[idx]
	var c: Collider = colliders[s.colls[k]]
	var j: int = springs[s.links[m][0]].chain_index
	var o: Spring = ch.refs[j]
	var amid := _anchor_x(ch, idx, x, anchor, mats) * 0.5 + _anchor_x(ch, j, x, anchor, mats) * 0.5
	var prev: Vector3 = c.world * s.cache[k][1 + m]
	var cur: Vector3 = x[idx] * 0.5 + x[j] * 0.5
	var half: Vector3 = (prev + cur) * 0.5
	var r := _sweep(c, amid, half, prev)
	var push: Vector3
	if r.bits == 0 or r.t0 <= EPS or 1.0 <= r.t0:
		r = _sweep(c, amid, cur, prev)
		if r.bits == 0 or r.t0 <= EPS or 1.0 <= r.t0:
			return
		push = r.push
	else:
		push = r.push + half - cur
	x[idx] = _project(_anchor_x(ch, idx, x, anchor, mats), x[idx] + push, s.length)
	x[j] = _project(_anchor_x(ch, j, x, anchor, mats), x[j] + push, o.length)


# --- collider tests -----------------------------------------------------------------------------------------------------

class Hit:
	var bits := 0
	var hit := false
	var t0 := 0.0
	var t1 := 0.0
	var push := Vector3.ZERO


## `out` cleared for a new test (a new Hit without one): the system's tests write into its one `_hit`, the static ones a new
## Hit unless given one.
static func _fresh(out: Hit) -> Hit:
	if out == null:
		return Hit.new()
	out.bits = 0
	out.hit = false
	out.t0 = 0.0
	out.t1 = 0.0
	out.push = Vector3.ZERO
	return out


## FUN_001cd2a8: is point p inside the collider; push = the way out (world).  The result is the system's `_hit`.
func _point_test(c: Collider, p: Vector3) -> Hit:
	var h := _fresh(_hit)
	if c.kind == 12:
		var l := (c.inverse * p) * c.shape
		if l.length_squared() >= 1.0:
			return h
		h.hit = true
		h.push = c.world.basis * ((l.normalized() - l) / c.shape)
	elif c.kind == 13:
		var f := (c.inverse * p).dot(c.shape)
		if f >= 0.0:
			return h
		h.hit = true
		h.push = c.world.basis * (c.shape * -f)
	else:
		var a := c.world.origin + c.world.basis.x * c.shape.x
		var b := c.world.origin - c.world.basis.x * c.shape.x
		return _capsule(c.shape.y, a, b, p, _hit)
	return h


## FUN_001cc7c0: point p against the capsule a-b of radius r.
static func _capsule(r: float, a: Vector3, b: Vector3, p: Vector3, out: Hit = null) -> Hit:
	var h := _fresh(out)
	var v := p - a
	var d := b - a
	var f := v.dot(d)
	var dd := d.length_squared()
	if dd < 9.999999e-13:
		return h
	var disc := f * f - dd * (v.length_squared() - r * r)
	if disc < 0.0:
		return h
	var tc := f / dd
	var s := sqrt(disc) / dd
	if 0.0 <= tc + s and tc - s <= 1.0:
		h.hit = true
		var t := clampf(tc, 0.0, 1.0)
		var e := p - (a + d * t)
		h.push = e * maxf(r / e.length() - 1.0, 0.0)
	return h


## FUN_001cd068: the segment s-e against the collider; ref = a point of the previous frame (world), sets the push side.  The
## result is the system's `_hit`.
func _sweep(c: Collider, s: Vector3, e: Vector3, ref: Vector3) -> Hit:
	if c.kind == 12:
		var hs := _segment_sphere(c.inverse * s, c.inverse * e, c.shape, c.inverse * ref, _hit)
		if hs.bits != 0:
			hs.push = c.world.basis * hs.push
		return hs
	var h := _fresh(_hit)
	if c.kind == 13:
		var n := c.shape
		var l := c.inverse * e
		var f := l.dot(n)
		if f < 0.0:
			var p := l + n * -f
			var sl := c.inverse * s
			var dir := n.cross((p - sl).cross(n)).normalized()
			p = _advance(sl.distance_squared_to(l), p, sl, dir)
			h.push = c.world.basis * (p - l)
			h.bits = 7
			h.t0 = 0.5
			h.t1 = 0.5
	return h


## FUN_001cc6e8: move p along dir until |p - s|^2 = d2.
static func _advance(d2: float, p: Vector3, s: Vector3, dir: Vector3) -> Vector3:
	var v := p - s
	var f := dir.dot(v)
	var disc := f * f - v.length_squared() + d2
	if disc >= 0.0:
		p += dir * (sqrt(disc) - f)
	return p


## FUN_001ccc18: segment s-e against the unit sphere of the inverse-radius space (all collider-local); bit 0 / 1 = start /
## end inside, bit 2 = the line meets the sphere; t0 / t1 = entry / exit; push (local) moves the end out of the sphere
## within the plane of the segment and the reference point.
static func _segment_sphere(s: Vector3, e: Vector3, ir: Vector3, ref: Vector3, out: Hit = null) -> Hit:
	var h := _fresh(out)
	var a := s * ir
	var b := e * ir
	var bits := 0
	if a.length_squared() < 1.0:
		bits |= 1
	if b.length_squared() < 1.0:
		bits |= 2
	var d := b - a
	var dd := d.length_squared()
	var ad := d.dot(a)
	var disc := ad * ad - dd * (a.length_squared() - 1.0)
	if not (EPS <= dd and 0.0 <= disc):
		return h
	h.bits = bits | 4
	var sq := sqrt(disc)
	h.t0 = (-ad - sq) / dd
	h.t1 = (sq - ad) / dd
	var rf := ref * ir
	var c1 := (rf - a).cross(d)
	var n: Vector3
	if c1.length_squared() >= EPS:
		n = c1 / c1.length()
	else:
		var c2 := b.cross(d)
		n = c2 / c2.length()
	var u := d.cross(n).normalized()
	var v := n.cross(u)
	var bm := Vector3(v.dot(b), n.dot(b), u.dot(b))
	var py := bm.y
	var pz := bm.z if _same_sign(bm.z, u.dot(rf)) else 0.0
	if -1.0 < bm.x:
		var f := py * py + pz * pz
		var sc := 1.0 / sqrt(f) if 0.0 <= bm.x else sqrt((1.0 - bm.x * bm.x) / f)
		py = py * sc - bm.y
		pz = pz * sc - bm.z
		h.push = (n * py + u * pz) / ir
	return h


static func _same_sign(a: float, b: float) -> bool:
	return (a < 0.0 or (a == 0.0 and 1.0 / a < 0.0)) == (b < 0.0 or (b == 0.0 and 1.0 / b < 0.0))


# --- maths --------------------------------------------------------------------------------------------------------------

## FUN_00100ff0.
static func _rigid_inverse(m: Transform3D) -> Transform3D:
	var b := m.basis.transposed()
	return Transform3D(b, -(b * m.origin))


## FUN_001004a0: the quaternion of a matrix, as the engine computes it (no orthonormalisation: the chain's parent matrices carry a
## scale error of about 1e-5, which Basis.get_quaternion refuses with an error and an identity result).  `b` holds the engine's
## rows as its axes (b.x = row 0), the output is (x, y, z, w).
static func _matrix_quat(b: Basis) -> Quaternion:
	var m0 := b.x.x
	var m1 := b.x.y
	var m2 := b.x.z
	var m4 := b.y.x
	var m5 := b.y.y
	var m6 := b.y.z
	var m8 := b.z.x
	var m9 := b.z.y
	var m10 := b.z.z
	var t := m10 + m0 + m5
	var k: float
	if t >= 0.0:
		k = 0.25 / sqrt(t * 0.25 + 0.25)
		return Quaternion((m6 - m9) * k, (m8 - m2) * k, (m1 - m4) * k, 0.25 / k)
	var r := 0.25 - t * 0.25
	if m5 < m0:
		if m10 < m0:
			k = 0.25 / sqrt(m0 * 0.5 + r)
			return Quaternion(0.25 / k, (m4 + m1) * k, (m8 + m2) * k, (m6 - m9) * k)
	elif m10 < m5:
		k = 0.25 / sqrt(m5 * 0.5 + r)
		return Quaternion((m4 + m1) * k, 0.25 / k, (m9 + m6) * k, (m8 - m2) * k)
	k = 0.25 / sqrt(m10 * 0.5 + r)
	return Quaternion((m8 + m2) * k, (m9 + m6) * k, 0.25 / k, (m1 - m4) * k)


## FUN_00100618: the shortest rotation that turns a into b.
static func _shortest_arc(a: Vector3, b: Vector3) -> Basis:
	var inv := 1.0 / (a.length() * b.length())
	var c := a.dot(b) * inv
	var n := a.cross(b) * inv
	var s2 := 2.0 + 2.0 * c
	if s2 <= 0.0:
		return Basis(Quaternion(0, 0, 1, 0))
	var r := 1.0 / sqrt(s2)
	return Basis(Quaternion(n.x * r, n.y * r, n.z * r, sqrt(s2) * 0.5))


## FUN_001031c0: unit direction of elevation el / azimuth az (turns).
static func _direction(el: float, az: float) -> Vector3:
	var ce := cos(el * TAU)
	return Vector3(cos(az * TAU) * ce, sin(az * TAU) * ce, -sin(el * TAU))


static func _atan2_turns(y: float, x: float) -> float:
	return atan2(y, x) / TAU


static func _empty_cache() -> Array:
	return [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _quat(a: Array) -> Quaternion:
	return Quaternion(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
