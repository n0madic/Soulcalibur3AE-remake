extends SceneTree
## Tests of remake/engine/swing.gd (the EE spring physics port, docs/formats/model.md 5.6).
##
##   godot --headless --path remake --script res://tests/test_swing.gd
##
## Always: unit tests on hand-made data.  With SC3_SWING_FIGHTER=<fighter_NNNN.glb>, SC3_SWING_WEAPON=<its weapon_NNNN.glb> and
## SC3_SWING_CAPTURE=<swing_capture.py JSON> of the same fighter: the chain builder against the chains in RAM and the one-step test:
## from the spring state of frame n and the pose of frame n+1, one pass must reproduce the springs of frame n+1.  A capture of a
## chained weapon (Maxi, Ivy: the layout's `fighter_id` and joint springs, model.md 5.6 "Chained weapons") steps the joint springs
## too, on frame n+1's mode and weight (`joint_ctl`), where its matrices after the pass give their clip pose back (`_joint_cases`).

const CONSOLE := "SLUS"                  # the build of a capture of the console's executable
const STEP_TOL := 1e-4              # metres; the EE computes in float32
const SYNC_TOL := 2e-5              # committed spring vs its bone matrix within one pass (float32 rounding)

var failures := 0


func _init() -> void:
	_unit_tests()
	_chain_weapon()
	_solver_tables()
	var glb := OS.get_environment("SC3_SWING_FIGHTER")
	var cap := OS.get_environment("SC3_SWING_CAPTURE")
	var weapon := OS.get_environment("SC3_SWING_WEAPON")
	if glb != "" and cap != "" and weapon != "":
		_capture_tests(glb, weapon, cap)
	else:
		print("capture tests skipped (set SC3_SWING_FIGHTER, SC3_SWING_WEAPON and SC3_SWING_CAPTURE)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near(a: Vector3, b: Vector3, tol: float) -> bool:
	return a.distance_to(b) <= tol


# --- unit tests -----------------------------------------------------------------------------------------------------------

## The solver's tables (SwingSystem._index_chains: each chain's member springs and their anchors, fixed once built) and the one
## Hit the collider tests reuse (SwingSystem._hit): a test after a hit starts clear, the static tests return a Hit of their own.
func _solver_tables() -> void:
	var desc := {"springs": [
		_spring("A", 40, 1, ["B"]), _spring("B", 41, 1, ["A"]), _spring("C", 42, 40), _spring("D", 43, 2)], "colliders": []}
	var sys := SwingSystem.new(desc)
	for ch: SwingSystem.Chain in sys.chains:
		var n := ch.members.size()
		var ok := ch.refs.size() == n and ch.anchor.size() == n and ch.x.size() == n and ch.ncoll.size() == n
		for i in n:
			var s: SwingSystem.Spring = sys.springs[ch.members[i]]
			ok = ok and ch.refs[i] == s and ch.anchor[i] == (sys.springs[s.parent_spring].chain_index if s.parent_spring >= 0 else -1)
		check(ok, "chain %s: its tables" % [ch.members])
	check(sys.chains[0].anchor == PackedInt32Array([-1, -1, 0]), "C anchored at A's particle (%s)" % sys.chains[0].anchor)
	desc = {"springs": [_spring("S", 40, 1, [], ["E"])], "colliders": [
		{"name": "E", "bone": 50, "parent_bone": 0xff, "kind": 12, "t": [0.0, 0.0, 0.0], "inv_radii": [1.0, 1.0, 1.0]}]}
	sys = SwingSystem.new(desc)
	sys.step(_mats(), Vector3.ZERO, -10.0)          # the colliders' world and inverse
	var c: SwingSystem.Collider = sys.colliders[0]
	var h := sys._sweep(c, Vector3(0, 0.5, -2), Vector3(0, 0.5, 0), Vector3(0, 2, 0))
	check(h.bits == 6 and near(Vector3(0, 0.5, 0) + h.push, Vector3(0, 1, 0), 1e-6), "sweep into the sphere (%d)" % h.bits)
	h = sys._sweep(c, Vector3(0, 3, -2), Vector3(0, 3, 2), Vector3(0, 4, 0))
	check(h.bits == 0 and h.t0 == 0.0 and h.t1 == 0.0 and h.push == Vector3.ZERO and not h.hit, "a sweep's miss after a hit is clear")
	h = sys._point_test(c, Vector3(0, 0.5, 0))
	check(h.hit and h.push != Vector3.ZERO, "point in the sphere")
	h = sys._point_test(c, Vector3(0, 3, 0))
	check(not h.hit and h.push == Vector3.ZERO and h.bits == 0, "a point test's miss after a hit is clear")
	var a := SwingSystem._segment_sphere(Vector3(-2, 0, 0), Vector3(2, 0, 0), Vector3.ONE, Vector3(0, 1, 0))
	var b := SwingSystem._segment_sphere(Vector3(-2, 0, 0), Vector3(2, 0, 0), Vector3.ONE, Vector3(0, 1, 0))
	check(a != b and a != sys._hit and SwingSystem._capsule(0.5, Vector3.ZERO, Vector3.ONE, Vector3.ZERO) != sys._hit,
			"the static tests' own Hits")


func _spring(name: String, bone: int, parent: int, links := [], colls := [], extra := {}) -> Dictionary:
	var d := {"name": name, "bone": bone, "parent_bone": parent, "t": [0.1, 0.0, 0.0], "rest": [0.0, 0.0, 0.0, 1.0],
		"length": 0.2, "radius": 0.2, "k": 0.01, "damp": 0.9, "mode_a": 0, "mode_b": 3, "ext_mode": 0, "weight_a": 1.0,
		"weight_b": 0.0, "wind": false, "wind_weight": 1.0, "flags": 0, "el_limits": [-0.25, 0.25], "az_limits": [-0.5, 0.5],
		"links": links, "colliders": colls}
	d.merge(extra, true)
	return d


func _mats(n := 64) -> Array:
	var m: Array = []
	for i in n:
		m.append(Transform3D.IDENTITY)
	return m


## FUN_001004a0: the matrix -> quaternion of the centrifugal setup equals Basis.get_quaternion on rotations (all four branches: the
## trace and each axis dominant) and, unlike it, takes the slightly scaled matrices of the chain's parent bone (the regression: a
## scale error of 1e-5 made get_quaternion log an error per frame and return the identity, which switched the centrifugal term off).
func _matrix_quat_tests() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var branches := {}
	for i in 400:
		var axis := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var b := Basis(axis, rng.randf_range(0.0, PI))
		var q := SwingSystem._matrix_quat(b)
		var want := b.get_rotation_quaternion()
		branches[int(b.x.x + b.y.y + b.z.z >= 0.0) * 4 + (0 if b.x.x < b.y.y or b.z.z >= b.x.x else 1)] = true
		check(absf(q.dot(want)) > 1.0 - 1e-6 and q.is_normalized(), "matrix -> quaternion %s vs %s" % [q, want])
	check(branches.size() >= 3, "the random rotations reach the branches of FUN_001004a0 (%d)" % branches.size())
	for k in 3:                                           # a half turn about each axis: the trace is -1, that axis dominates
		var axis2 := Vector3.ZERO
		axis2[k] = 1.0
		var q2 := SwingSystem._matrix_quat(Basis(axis2, PI))
		check(absf(Vector3(q2.x, q2.y, q2.z)[k]) > 0.999 and absf(q2.w) < 1e-6, "half turn about axis %d: %s" % [k, q2])
	var scaled := Basis(Vector3(0.999989, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 0.999985))
	var qs := SwingSystem._matrix_quat(scaled)
	check(qs.is_finite() and absf(qs.w - 1.0) < 1e-4 and Vector3(qs.x, qs.y, qs.z).length() < 1e-4, "a scaled matrix: %s" % qs)


func _unit_tests() -> void:
	_matrix_quat_tests()
	# regression: swing_joints_ivy3.json reads 8..1579, then 0..7 of the next round; keyed by counter alone the next round's 7
	# was stepped into the first round's 8
	var rk := _run_keys([8, 9, 1579, 0, 7, 0])
	check(rk[1] == rk[0] + 1 and rk[4] + 1 != rk[0] and rk[3] >> 32 == 1 and rk[5] >> 32 == 2 and rk[4] & 0xffffffff == 7,
		"a round per run: %s" % [rk])
	_committed_joints()
	# shortest arc turns a onto b
	var r := SwingSystem._shortest_arc(Vector3(1, 0, 0), Vector3(0, 2, 0))
	check(near(r * Vector3(1, 0, 0), Vector3(0, 1, 0), 1e-6), "shortest arc")
	# direction from elevation / azimuth in turns (FUN_001031c0)
	check(near(SwingSystem._direction(0.0, 0.25), Vector3(0, 1, 0), 1e-6), "direction az")
	check(near(SwingSystem._direction(0.25, 0.0), Vector3(0, 0, -1), 1e-6), "direction el")
	# segment through the unit sphere: entry / exit parameters, both ends outside
	var h := SwingSystem._segment_sphere(Vector3(-2, 0, 0), Vector3(2, 0, 0), Vector3.ONE, Vector3(0, 1, 0))
	check(h.bits == 4 and absf(h.t0 - 0.25) < 1e-6 and absf(h.t1 - 0.75) < 1e-6, "segment vs sphere %s" % [[h.bits, h.t0, h.t1]])
	# the push moves an end inside the sphere onto its surface on the side of the reference point
	h = SwingSystem._segment_sphere(Vector3(0, 0.5, -2), Vector3(0, 0.5, 0.0), Vector3.ONE, Vector3(0, 2, 0))
	check(h.bits == 6 and near(Vector3(0, 0.5, 0.0) + h.push, Vector3(0, 1, 0), 1e-6), "sphere push %s" % h.push)
	# capsule (FUN_001cc7c0)
	h = SwingSystem._capsule(0.5, Vector3(-1, 0, 0), Vector3(1, 0, 0), Vector3(0.2, 0.3, 0))
	check(h.hit and near(Vector3(0.2, 0.3, 0) + h.push, Vector3(0.2, 0.5, 0), 1e-6), "capsule push")

	# chains: a parent-child pair, a linked pair (link kept once, at the first member) and a lone spring
	var desc := {"springs": [
		_spring("A", 40, 1, ["B"]), _spring("B", 41, 1, ["A"]), _spring("C", 42, 40), _spring("D", 43, 2)], "colliders": []}
	var sys := SwingSystem.new(desc)
	check(sys.chains.size() == 2, "chain count %d" % sys.chains.size())
	check(sys.chains[0].members == [0, 1, 2], "chain members %s" % [sys.chains[0].members])
	check(sys.springs[0].links.size() == 1 and sys.springs[1].links.is_empty(), "link dedupe")
	check(sys.springs[2].parent_spring == 0, "parent spring")

	# init, measure, then gravity (mode 0) with the length kept and the floor respected
	desc = {"springs": [_spring("S", 40, 1, [], [], {"k": 0.05, "damp": 1.0})], "colliders": []}
	sys = SwingSystem.new(desc)
	var mats := _mats()
	sys.step(mats, Vector3.ZERO, -10.0)
	var s: SwingSystem.Spring = sys.springs[0]
	check(s.state_step == 1 and s.state_commit == 1 and near(s.P, Vector3(0.3, 0, 0), 1e-6), "init + measure %s" % s.P)
	for i in 50:
		sys.step(mats, Vector3.ZERO, -10.0)
	check(absf(s.P.distance_to(Vector3(0.1, 0, 0)) - 0.2) < 1e-6, "length kept")
	check(s.P.y < -0.1, "hangs down %s" % s.P)
	check(near(mats[40].origin, Vector3(0.1, 0, 0), 1e-6) and near(mats[40] * Vector3(0.2, 0, 0), s.P, 1e-6), "bone follows particle")
	desc = {"springs": [_spring("S", 40, 1, [], [], {"k": 0.05, "damp": 1.0})], "colliders": []}
	sys = SwingSystem.new(desc)
	mats = _mats()
	for i in 50:
		sys.step(mats, Vector3.ZERO, -0.05)
	# the floor clamps N before the length projection (FUN_001ced30), so the tip may dip slightly below it
	check(sys.springs[0].P.y > -0.06 and sys.springs[0].P.y < -0.045, "floor %s" % sys.springs[0].P)
	# frame(): the spring slots of the matrix array hold what was committed three frames earlier (triple buffering)
	desc = {"springs": [_spring("S", 40, 1, [], [], {"k": 0.05, "damp": 1.0})], "colliders": []}
	sys = SwingSystem.new(desc)
	var seen: Array = []
	for i in 6:
		mats = _mats()
		mats[1] = Transform3D(Basis.IDENTITY, Vector3(0.01 * i, 0, 0))
		sys.frame(mats, Vector3.ZERO, -10.0)
		seen.append(mats[40])
	var fill: Dictionary = sys._ring[sys._slot]
	check(fill[40] == seen[3], "triple buffer")
	# angle limits: elevation clamped to +-0.05 turn around the rest direction
	desc = {"springs": [_spring("S", 40, 1, [], [], {"k": 0.05, "damp": 1.0, "el_limits": [-0.05, 0.05], "az_limits": [-0.05, 0.05]})],
		"colliders": []}
	sys = SwingSystem.new(desc)
	mats = _mats()
	mats[1] = Transform3D(Basis(Vector3(0, 0, 1), PI / 2), Vector3.ZERO)        # rest X axis points along +Y: gravity pulls against it
	for i in 100:
		sys.step(mats, Vector3.ZERO, -10.0)
	var l: Vector3 = (mats[1] * Transform3D(Basis.IDENTITY, Vector3(0.1, 0, 0))).affine_inverse() * sys.springs[0].P
	check(absf(SwingSystem._atan2_turns(-l.z, Vector2(l.x, l.y).length())) <= 0.05 + 1e-6 and
		absf(SwingSystem._atan2_turns(l.y, l.x)) <= 0.05 + 1e-6, "angle limits %s" % l)
	# regression: a spring without a parent (NUNOa2 of the fighters 0016 / 0018) with the wind term: the integrator indexed
	# mats[255] and stopped; the wind weight now comes from the particle's direction from `t` (identity parent)
	desc = {"springs": [_spring("S", 40, SwingSystem.NONE, [], [], {"k": 0.05, "damp": 1.0, "wind": true})], "colliders": []}
	sys = SwingSystem.new(desc)
	mats = _mats()
	for i in 2:                                                  # init + measure at t + (L, 0, 0), then one integration
		sys.step(mats, Vector3(0, 0, 0.01), -10.0)
	var anchor := Vector3(0.1, 0, 0)
	var want := anchor + (Vector3(0.3, -0.05, 0.01) - anchor).normalized() * 0.2     # P + gravity + the whole wind
	check(near(sys.springs[0].P, want, 1e-6), "parentless spring integrates %s, want %s" % [sys.springs[0].P, want])
	_weapon_tests()


## Springs of the fighter's weapon (model.md 5.5): own chain list after the fighter's, the weapon grouping rule of
## FUN_001ca468, no +0x4b branch in the weapon loop of the pass.
func _weapon_tests() -> void:
	var w := {"weapon": true}
	# regression: the weapon scale (buki_N axes of length s) must not leak into the pass (0x1cb1e8 divides it out)
	var one := {"springs": [_spring("W", 200, 21, [], [], w)], "colliders": []}
	var plain := SwingSystem.new(one)
	var big := SwingSystem.new(one)
	var m1 := _mats(256)
	var m2 := _mats(256)
	m1[21] = Transform3D(Basis.from_euler(Vector3(0.3, 0.2, 0.1)), Vector3(0.1, 1.0, 0.2))
	m2[21] = Transform3D((m1[21] as Transform3D).basis.scaled_local(Vector3.ONE * 1.0476), (m1[21] as Transform3D).origin)
	for i in 3:
		plain.step(m1, Vector3.ZERO, -10.0)
		big.step(m2, Vector3.ZERO, -10.0)
	check(near(plain.springs[0].P, big.springs[0].P, 1e-6) and near((m1[200] as Transform3D).origin, (m2[200] as Transform3D).origin, 1e-6),
		"weapon scale divided out %s %s" % [plain.springs[0].P, big.springs[0].P])
	check(absf((m2[21] as Transform3D).basis.x.length() - 1.0476) < 1e-5, "weapon scale put back")
	# regression: weapon springs had no chains (their parts never moved); a weapon chain hangs from buki_1 (bone 21)
	var desc := {"springs": [_spring("A", 40, 1), _spring("W1", 200, 21, [], [], w), _spring("W2", 201, 200, [], [], w),
		_spring("B", 41, 2)], "colliders": []}
	var sys := SwingSystem.new(desc)
	var got: Array = []
	for ch in sys.chains:
		got.append([ch.weapon, ch.members])
	check(got == [[false, [0]], [false, [3]], [true, [1, 2]]], "weapon chains last %s" % [got])
	check(sys.springs[2].parent_spring == 1, "weapon parent spring")
	# grouping: a CHAR spring whose parent is <= 0x1d joins an earlier link's group; a weapon spring always opens its own
	# group, into which the link's group is merged, so that chain comes after the ones grouped in between
	for weapon in [false, true]:
		var e := {"weapon": weapon}
		desc = {"springs": [_spring("P1", 60, 5, [], [], e), _spring("Q", 61, 5, [], [], e), _spring("P2", 62, 5, ["P1"], [], e)],
			"colliders": []}
		sys = SwingSystem.new(desc)
		var order: Array = []
		for ch in sys.chains:
			order.append(ch.members)
		check(order == ([[1], [0, 2]] if weapon else [[0, 2], [1]]), "grouping rule (weapon %s): %s" % [weapon, order])
	# frozen chains (flags & 3, context + 0x70 != 0) exist only in the fighter's loop: the weapon spring keeps moving
	var tips: Array = []
	for weapon in [false, true]:
		desc = {"springs": [_spring("S", 200, 21, [], [], {"k": 0.05, "damp": 1.0, "flags": 1, "weapon": weapon})], "colliders": []}
		sys = SwingSystem.new(desc)
		sys.ctx70 = 1
		var mats := _mats(256)
		for i in 20:
			sys.step(mats, Vector3.ZERO, -10.0)
		tips.append(sys.springs[0].P)
	check(near(tips[0], Vector3(0.3, 0, 0), 1e-6) and tips[1].y < -0.05, "no frozen weapon chains %s" % [tips])
	_nested_scale()
	_weapon_reset()


## The springs of a scaled weapon hang at the pass's places, whose links no scale stretches; the bones of the block's first nine
## matrices take the weapon's scale on their axes, a `late` one stays at 1 (regression: write_back read the nested bones' offsets
## through the scaled buki_1, so the chains of the weapons 0456 / 0457 / 0462 / 0463 came out 7 % short).  The matrices the pass
## leaves hold those axes, and so do the ones it finds in the array three frames later (regression: the ring kept them at 1, so a
## nested spring's target stood a bone length off, not that times the scale, and the console's severed tail settled in another
## shape); a recorded pose's pass leaves every nested bone at 1.
func _nested_scale() -> void:
	var scale := Vector3.ONE * 0.931
	var names := ["buki_1", "W1", "W2", "W3"]
	var springs := []
	for i in 3:
		springs.append(_spring(names[i + 1], 200 + i, 21 if i == 0 else 199 + i, [], [], {"weapon": true, "late": i == 2}))
	var sw := SwingSystem.new({"springs": springs, "colliders": []})
	var sk := Skeleton3D.new()
	var bones := {}
	for i in 4:
		sk.add_bone(names[i])
		if i > 0:
			sk.set_bone_parent(i, i - 1)
		bones[21 if i == 0 else 199 + i] = i
	sk.set_bone_pose_scale(0, scale)
	var g := Transform3D(Basis(Vector3.UP, 0.7), Vector3(-1.7, 0.2, 0.3))
	for n in 5:
		var mats := _mats(256)
		mats[21] = g * sk.get_bone_pose(0)
		sw.frame(mats, Vector3.ZERO, -10.0)
		sw.write_back(sk, bones, mats, g)
		var got: Transform3D = mats[21]                    # a skeleton outside the tree keeps no global poses
		for i in 3:
			got = got * sk.get_bone_pose(i + 1)
			var want: Transform3D = mats[200 + i]
			var axes := Vector3.ONE if i == 2 else scale
			check(near(got.origin, want.origin, 1e-5) and near(got.basis.x, want.basis.x, 1e-5) and near(got.basis.y, want.basis.y, 1e-5),
					"frame %d: %s at the pass's matrix (%s, want %s)" % [n, names[i + 1], got, want])
			check(near(want.basis.get_scale(), axes, 1e-5) and near((sw._ring[n % SwingSystem.RING][200 + i] as Transform3D).basis.get_scale(), axes, 1e-5),
					"frame %d: %s's axes %s in the array and in the ring (%s)" % [n, names[i + 1], axes, want.basis.get_scale()])
	var recorded := _mats(256)
	recorded[21] = g * sk.get_bone_pose(0)
	sw.frame(recorded, Vector3.ZERO, -10.0, 1, true)
	for i in 3:
		check(near((recorded[200 + i] as Transform3D).basis.get_scale(), Vector3.ONE, 1e-5), "recorded: %s's axes at 1" % names[i + 1])
	check(near((recorded[21] as Transform3D).basis.get_scale(), scale, 1e-5), "recorded: buki_1 has its scale back")
	sk.free()


## A reset request re-initialises the fighter's own chains alone (FUN_001cfde0 on +0xbcc): the weapon's swing on (regression:
## `reset` took both, so the severed tail of the scene 0xa0 stood up again at every camera cut).
func _weapon_reset() -> void:
	var sw := SwingSystem.new({"springs": [_spring("S", 40, 1, [], [], {"k": 0.05}), _spring("W", 200, 21, [], [], {"k": 0.05, "weapon": true})],
		"colliders": []})
	for i in 20:
		sw.frame(_mats(256), Vector3.ZERO, -10.0)
	var before := [sw.springs[0].P, sw.springs[1].P]
	check(before.all(func(p: Vector3) -> bool: return p.y < -1e-3), "both hang after 20 frames (%s)" % [before])
	sw.reset()
	check(sw.springs[0].state_step == 0 and sw.springs[1].state_step != 0, "the reset takes the body's spring, not the weapon's")
	sw.frame(_mats(256), Vector3.ZERO, -10.0)
	check(sw.springs[1].P.distance_to(before[1]) < 0.5 * absf(before[1].y), "the weapon's spring goes on (%s after %s)" % [sw.springs[1].P, before[1]])
	check(sw.springs[0].P.distance_to(before[0]) > 0.5 * absf(before[0].y), "the body's starts anew (%s after %s)" % [sw.springs[0].P, before[0]])


# --- capture tests --------------------------------------------------------------------------------------------------------

func _read_glb_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.seek(12)
	var n := f.get_32()
	f.get_32()
	return JSON.parse_string(f.get_buffer(n).get_string_from_utf8())


## The spring records of the fighter glb `path` with the weapon glb `wpath` (the body glb holds the body's, the weapon glb the
## weapon's with WEAP bone indices; WeaponAttach.merged_extras gives the engine numbers).
func _swing_desc(path: String, wpath: String) -> Dictionary:
	var body := _root_extras(path)
	var wx: Dictionary = _root_extras(wpath).get("sc3_weapon", {})
	if not body.has("sc3_swing") or wx.is_empty():
		return {}
	return WeaponAttach.merged_extras(body, wx).get("sc3_swing", {})


## The extras of the first node of the glb at `path` that has any (the root node's).
func _root_extras(path: String) -> Dictionary:
	for n in _read_glb_json(path).get("nodes", []):
		if n.has("extras"):
			return n["extras"]
	return {}


func _vec(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


func _mat(b: PackedByteArray, o: int) -> Transform3D:
	return Transform3D(Basis(_vec(b, o), _vec(b, o + 16), _vec(b, o + 32)), _vec(b, o + 48))


class Frame:
	var counter: int
	var wind: Vector3
	var floor_y: float
	var pause: int
	var joint_mode := 0              # the joint springs' mode and weight of this frame's pass (spring context +0x1c / +0x24)
	var joint_weight := 0.0
	var mats: Array                 # synced matrix buffer: engine bone -> Transform3D
	var buffer: int                 # its address
	var springs := {}               # object address -> raw bytes
	var chains := {}
	var colliders := {}


## Frames whose springs and matrices all belong to one committed physics pass.  `bones` = spring bones with a record.  A
## sample read in the middle of a pass (some chains committed, the others still at the previous frame; P == N holds for
## both) has no array that fits every spring and is dropped.
func _load_capture(cap: Dictionary, bones: Dictionary) -> Dictionary:
	var lay: Dictionary = cap["layout"]
	var frames := {}
	var joints := {}                # the joint springs' objects (model.md 5.6 "Chained weapons")
	for a in lay.get("joints", []):
		joints[int(a)] = true
	var counters: Array = cap["frames"].map(func(fr): return int(fr["counter"]))
	var keys := _run_keys(counters)
	for k in cap["frames"].size():
		var fr: Dictionary = cap["frames"][k]
		var b: Dictionary = fr["blocks"]
		var f := Frame.new()
		f.counter = counters[k]
		f.wind = _vec(Marshalls.base64_to_raw(b["wind"]), 0)
		f.floor_y = Marshalls.base64_to_raw(b["floor"]).decode_float(0)
		f.pause = -1                # the fighter's own pause byte (fighter + 0x22c4); -1 = not captured
		if b.has("fstate"):
			f.pause = Marshalls.base64_to_raw(b["fstate"])[0x24]
		elif b.has("fighter"):
			f.pause = Marshalls.base64_to_raw(b["fighter"])[0x22c4]
		if b.has("joint_ctl"):
			var ctl := Marshalls.base64_to_raw(b["joint_ctl"])
			f.joint_mode = ctl.decode_u32(0)
			f.joint_weight = ctl.decode_float(8)
		for a in lay["springs"]:
			f.springs[int(a)] = Marshalls.base64_to_raw(b["spring_%x" % int(a)])
		for a in lay["chains"]:
			f.chains[int(a)] = Marshalls.base64_to_raw(b["chain_%x" % int(a)])
		for a in lay["colliders"]:
			f.colliders[int(a)] = Marshalls.base64_to_raw(b["collider_%x" % int(a)])
		var bufs: Array = lay["matrix_buffers"]
		var ptr := Marshalls.base64_to_raw(b["matptr"]).decode_u32(0)
		var cur := maxi(bufs.find(float(ptr)), 0)
		# a sample between two passes: every spring sits in the array the pointer selects.  If only the previous array fits,
		# the sample was read after the pointer rotation and the counter increment but before the pass (a frame early).
		var addr := int(bufs[cur])
		var raw := Marshalls.base64_to_raw(b["matrices_%x" % addr])
		if _committed(f, raw, bones, joints):
			f.buffer = addr
			f.mats = []
			for i in raw.size() / 64:
				f.mats.append(_mat(raw, i * 64))
		if f.mats != null and not f.mats.is_empty():
			frames[keys[k]] = f
	return {"layout": lay, "frames": frames, "total": cap["frames"].size()}


## The frames' keys in a capture's order: the counter in its run, a run per round (the counter `+0x4388` restarts every
## round, `swing_capture.runs`), so that key + 1 is the next frame of the same round.
static func _run_keys(counters: Array) -> Array:
	var out := []
	var run := 0
	for i in counters.size():
		if i > 0 and counters[i] < counters[i - 1]:
			run += 1
		out.append((run << 32) | int(counters[i]))
	return out


func _committed(f: Frame, raw: PackedByteArray, bones: Dictionary, joints: Dictionary) -> bool:
	if f.pause > 0:                 # a paused pass commits nothing
		return false
	for a in f.springs:
		var o: PackedByteArray = f.springs[a]
		var bone := o.decode_s16(0x10)
		if o[0x52] != 1 or not bones.has(bone):
			continue
		var m := _mat(raw, bone * 64)     # weapon springs: axes scaled by the weapon's scale after the pass (model.md 5.6)
		if (m.origin + m.basis.x.normalized() * o.decode_float(0x90)).distance_to(_vec(o, 0x60)) > SYNC_TOL:
			return false
	# the joints' commit (FUN_001d01b0) in its physics branch leaves every joint but the root at its blended tip: an array read
	# before or during it, the objects after (`swing_capture.joints_off`; swing_joints_ivy3.json frames 251, 543), is no pass
	if f.joint_mode == 0 or f.joint_weight <= SwingSystem.EPS:
		return true
	for a in joints:
		var o: PackedByteArray = f.springs[a]
		if not joints.has(o.decode_u32(0x30)):      # the root: its matrix stays the clip's
			continue
		var m := _mat(raw, o.decode_s16(0x10) * 64)
		if (m.origin + m.basis.x.normalized() * o.decode_float(0x90)).distance_to(_vec(o, 0x60)) > SYNC_TOL:
			return false
	return true


## Regression for `_committed` on the joint springs: swing_joints_ivy3.json frame 251 holds the matrix array of before the joints'
## commit (frame 543: during it) with their objects of after; seen through the plain springs only it passed, and the joints
## stepped from it were 1.18 m off.  Two joints, the root's particle off its X axis (its matrix stays the clip's), the child at
## its tip origin + L X.
func _committed_joints() -> void:
	const J1 := 0x820100
	const J2 := 0x820400
	var joint := func(bone: int, parent: int, p: Vector3, length: float) -> PackedByteArray:
		var o := PackedByteArray()
		o.resize(0x270)
		o.encode_s16(0x10, bone)
		o.encode_u32(0x30, parent)
		for i in 3:
			o.encode_float(0x60 + 4 * i, p[i])
		o.encode_float(0x90, length)
		return o
	var raw := PackedByteArray()
	raw.resize(64 * 24)
	var put := func(bone: int, x: Vector3, origin: Vector3) -> void:
		var rows := [x, Vector3(0, 1, 0).cross(x).normalized() if absf(x.y) < 0.9 else Vector3(0, 0, 1), Vector3.ZERO, origin]
		rows[2] = (rows[0] as Vector3).cross(rows[1])
		for r in 4:
			for i in 3:
				raw.encode_float(bone * 64 + 16 * r + 4 * i, (rows[r] as Vector3)[i])
	put.call(21, Vector3(1, 0, 0), Vector3(0, 1, 0))
	put.call(22, Vector3(1, 0, 0), Vector3(0.1, 0.6, 0))
	var f := Frame.new()
	f.pause = 0
	f.joint_mode = 1
	f.joint_weight = 1.0
	f.springs = {J1: joint.call(21, 0, Vector3(0.5, 1.0, 0.0), 0.2), J2: joint.call(22, J1, Vector3(0.6, 0.6, 0.0), 0.5)}
	var joints := {J1: true, J2: true}
	check(_committed(f, raw, {}, joints), "joints committed: the child at its tip, the root not held to its own")
	put.call(22, Vector3(0, -1, 0), Vector3(0.1, 0.6, 0))          # buki_2's clip pose: the array read before the commit
	check(not _committed(f, raw, {}, joints), "a matrix array read before the joints' commit is no pass")
	f.joint_weight = 0.0
	check(_committed(f, raw, {}, joints), "weight 0: the clip branch leaves the clip pose")
	f.joint_weight = 1.0
	f.joint_mode = 0
	check(_committed(f, raw, {}, joints), "mode 0: the clip branch leaves the clip pose")


## Spring state of a captured frame into the port (by bone index; springs without a record are skipped).
func _inject(sys: SwingSystem, f: Frame, lay: Dictionary) -> void:
	var by_bone := {}
	for i in sys.springs.size():
		by_bone[sys.springs[i].bone] = i
	var coll_by_bone := {}
	for i in sys.colliders.size():
		coll_by_bone[sys.colliders[i].bone] = i
	var bone_of := {}
	for a in f.springs:
		bone_of[a] = f.springs[a].decode_s16(0x10)
	var cbone_of := {}
	for a in f.colliders:
		cbone_of[a] = f.colliders[a].decode_s16(0x10)
	for a in f.springs:
		var o: PackedByteArray = f.springs[a]
		if not by_bone.has(bone_of[a]):
			continue
		var s: SwingSystem.Spring = sys.springs[by_bone[bone_of[a]]]
		s.P = _vec(o, 0x60)
		s.N = _vec(o, 0x70)
		s.V = _vec(o, 0x80)
		s.state_commit = o[0x52]
		s.state_step = o[0x53]
		var nl := o.decode_s16(0x94)
		var nc := o.decode_s16(0x96)
		s.links = []
		for m in nl:
			s.links.append([by_bone[bone_of[o.decode_u32(0x98 + 8 * m)]], o.decode_float(0x9c + 8 * m)])
		s.colls = []
		s.cache = []
		for k in nc:
			var blk := 0xc0 + 0x60 * k
			s.colls.append(coll_by_bone[cbone_of[o.decode_u32(blk + 0x50)]])
			s.cache.append([_vec(o, blk), _vec(o, blk + 0x10), _vec(o, blk + 0x20), _vec(o, blk + 0x30), _vec(o, blk + 0x40)])
	for ca in f.chains:
		var c: PackedByteArray = f.chains[ca]
		var first := c.decode_u32(0x44)
		if not bone_of.has(first) or not by_bone.has(bone_of[first]):
			continue
		for ch in sys.chains:
			if ch.members[0] == by_bone[bone_of[first]]:
				ch.prev = _mat(c, 0)


## Spring bones of every chain in RAM (frame 0), in list order: the fighter's chains (context + 0xc), then the weapon's (+0x14).
func _ram_chains(cap: Dictionary) -> Array:
	var lay: Dictionary = cap["layout"]
	var b: Dictionary = cap["frames"][0]["blocks"]
	var springs := {}
	for a in lay["springs"]:
		springs[int(a)] = Marshalls.base64_to_raw(b["spring_%x" % int(a)])
	var out: Array = []
	for ca in lay["chains"]:
		var c := Marshalls.base64_to_raw(b["chain_%x" % int(ca)])
		var mem: Array = []
		var s := c.decode_u32(0x44)
		for i in c[0x48]:
			if not springs.has(s):
				break
			mem.append(springs[s].decode_s16(0x10))
			s = springs[s].decode_u32(0x14)
		out.append(mem)
	return out


func _capture_tests(glb: String, weapon: String, path: String) -> void:
	var desc := _swing_desc(glb, weapon)
	check(not desc.is_empty(), "spring records in " + glb)
	if desc.is_empty():
		return
	var cap_json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ram_chains := _ram_chains(cap_json)
	var fid := int(cap_json["layout"].get("fighter_id", -1))     # the chained weapons' joint springs by this id (+0x2324)
	var sys := SwingSystem.new(desc, fid)
	var spring_bones := {}
	for s in sys.springs:
		spring_bones[s.bone] = true
	var cap := _load_capture(cap_json, spring_bones)
	var lay: Dictionary = cap["layout"]
	var frames: Dictionary = cap["frames"]
	var keys: Array = frames.keys()
	keys.sort()
	print("capture: %d of %d frames from one committed pass" % [keys.size(), cap["total"]])
	# chain builder: membership and order of the chains in RAM, the fighter's then the weapon's (the export numbers the
	# weapon bones as the engine does, after the highest CHAR index: regression for the numbering after the table length)
	var ours: Array = []
	for ch in sys.chains:
		var mem: Array = []
		for i in ch.members:
			mem.append(sys.springs[i].bone)
		ours.append(mem)
	check(ram_chains.slice(0, ours.size()) == ours, "chains %s vs RAM %s" % [ours.slice(0, 6), ram_chains.slice(0, 6)])
	# one-step test under each hypothesis for the pre-physics matrices of the spring bones
	var stats := {}
	var bufs: Array = lay["matrix_buffers"]
	var joints := {"clip": [], "full": [], "root": [], "mode 2": []}     # "mode 2": those of the others that ran mode 2
	for hyp in ["rest", "prev", "stale"]:
		stats[hyp] = {"pairs": 0, "worst": 0.0, "over": 0, "errs": [], "weapon": []}
	var behind := false             # the console's scenes: the wind stepped in a tick without a pass and is one ahead, until a tick with two
	for n in keys:
		if not frames.has(n + 1):
			continue
		var a: Frame = frames[n]
		var b: Frame = frames[n + 1]
		# one pass between the two: b's array is the ring's next.  The K.O. replay's clock moves ahead of its array (one array read
		# under two values), the console's scenes tick it apart from the pass (no pass or two between two values)
		var turned := posmod(bufs.find(float(b.buffer)) - bufs.find(float(a.buffer)), SwingSystem.RING)
		var wind: Vector3 = a.wind if behind else b.wind
		if turned != 1:
			behind = turned == 0 and lay.get("build", "") == CONSOLE
			continue
		for hyp in stats:
			var stale: Frame = null     # the frame committed into the array frame n+1 is evaluated in, a turn of the ring before
			if hyp == "stale":
				stale = frames.get(n + 1 - SwingSystem.RING)
				if stale == null or stale.buffer != b.buffer:
					continue
			var sim := SwingSystem.new(desc, fid)
			_inject(sim, a, lay)
			var mats: Array = b.mats.duplicate()
			var buki: Transform3D = mats[21]           # scaled by the weapon scale in RAM; step divides it out
			for s in sim.springs:   # in bone order: parents first
				if s.chain:         # the evaluator writes the joints (their clip pose): b's array is it where it counts
					continue
				if hyp == "rest":
					mats[s.bone] = mats[s.parent] * Transform3D(s.rest, s.t)
				elif hyp == "prev":
					mats[s.bone] = a.mats[s.bone]
				else:
					mats[s.bone] = stale.mats[s.bone]
			sim.paused = b.pause > 0
			sim.chain_mode = b.joint_mode
			sim.chain_weight = b.joint_weight
			sim.step(mats, wind, b.floor_y)
			if not (mats[21] as Transform3D).is_equal_approx(buki):
				check(false, "the weapon scale is put back after the pass (frame %d)" % n)
			var worst := 0.0
			var worst_name := ""
			if hyp == "prev":       # the joints do not depend on the plain springs' hypothesis
				_joint_cases(sim, mats, a, b, joints)
			for s in sim.springs:
				if s.chain:
					continue
				var want: Transform3D = b.mats[s.bone]
				var e := maxf(mats[s.bone].origin.distance_to(want.origin),
					(mats[s.bone].basis.x - want.basis.x).length() * s.length)     # the weapon's scale on the axes included
				for addr in b.springs:
					if b.springs[addr].decode_s16(0x10) == s.bone:
						e = maxf(e, s.P.distance_to(_vec(b.springs[addr], 0x60)))
				if e > worst:
					worst = e
					worst_name = s.name
				if s.weapon:
					stats[hyp]["weapon"].append(e)
			var st: Dictionary = stats[hyp]
			st["pairs"] += 1
			st["worst"] = maxf(st["worst"], worst)
			st["errs"].append(worst)
			if worst > STEP_TOL:
				st["over"] += 1
				if OS.get_environment("SC3_SWING_VERBOSE") != "" and hyp == "stale":
					print("  frame %d -> %d: %s m at %s" % [a.counter, b.counter, String.num_scientific(worst), worst_name])
	var best := ""
	for hyp in stats:
		var st: Dictionary = stats[hyp]
		var errs: Array = st["errs"]
		errs.sort()
		var med: float = errs[errs.size() / 2] if not errs.is_empty() else INF
		print("hypothesis %s: %d pairs, median %s, worst %s m, %d over %s" % [hyp, st["pairs"], String.num_scientific(med),
			String.num_scientific(st["worst"]), st["over"], String.num_scientific(STEP_TOL)])
		if best == "" or (st["pairs"] > 0 and med < stats[best]["errs"][stats[best]["errs"].size() / 2]):
			best = hyp
	var bst: Dictionary = stats[best]
	print("best: ", best)
	check(bst["pairs"] > 0 and bst["over"] * 100 <= bst["pairs"], "one-step reproduction (%s): %d of %d pairs over %s m" % [
		best, bst["over"], bst["pairs"], String.num_scientific(STEP_TOL)])
	# the weapon's springs (model.md 5.5): same test, on matrices of buki_N without the weapon's scale
	var we: Array = bst["weapon"]
	var has_weapon := false
	for s in sys.springs:
		has_weapon = has_weapon or (s.weapon and not s.chain)    # the joint springs are stepped apart (_joint_cases)
	if has_weapon:
		we.sort()
		var over := we.filter(func(e): return e > STEP_TOL).size()
		print("weapon springs: %d samples, median %s, worst %s m" % [we.size(), String.num_scientific(we[we.size() / 2] if we else INF),
			String.num_scientific(we[-1] if we else INF)])
		check(not we.is_empty() and over * 100 <= we.size(), "weapon springs: %d of %d over %s m" % [over, we.size(),
			String.num_scientific(STEP_TOL)])
	var chained := false
	for s in sys.springs:
		chained = chained or s.chain
	if not chained:
		return
	var total := 0
	for key in joints:
		var es: Array = joints[key]
		es.sort()
		total += es.size()
		var over := es.filter(func(e): return e > STEP_TOL).size()
		print("joint springs (%s): %d samples, median %s, worst %s m, %d over %s" % [key, es.size(),
			String.num_scientific(es[es.size() / 2] if es else 0.0), String.num_scientific(es[-1] if es else 0.0), over,
			String.num_scientific(STEP_TOL)])
		check(over * 100 <= es.size(), "joint springs (%s): %d of %d over %s m" % [key, over, es.size(), String.num_scientific(STEP_TOL)])
	check(total > 0, "the joint springs of fighter 0x%x stepped on some pair" % fid)


## The joint springs of one pair (model.md 5.6 "Chained weapons") where the capture pins their result down.  A swing capture holds
## the matrices after the pass only, which are the joints' clip pose where the commit leaves the matrix alone: the root's always
## (its particle swings, its matrix stays the clip's) and every joint's in the clip branch (mode 0 or weight <= 1e-6).  At the full
## weight a child does not depend on its own clip pose (it hangs from its parent's particle); at a partial weight it is blended
## with it, so only the root is stepped.  Appends the errors (particle, and a stepped child's matrix; metres) to `cases`:
## "clip", "full" or "root" (the roots at a partial weight), and to "mode 2" too in that mode.
func _joint_cases(sim: SwingSystem, mats: Array, a: Frame, b: Frame, cases: Dictionary) -> void:
	var clip := b.joint_mode == 0 or b.joint_weight <= SwingSystem.EPS
	var key := "clip" if clip else ("full" if b.joint_weight >= 1.0 else "root")
	for s in sim.springs:
		if not s.chain:
			continue
		var root: bool = s.parent_spring < 0
		if key == "root" and not root:
			continue
		var e := INF                # no captured object of the bone
		for addr in b.springs:
			if b.springs[addr].decode_s16(0x10) == s.bone:
				e = s.P.distance_to(_vec(b.springs[addr], 0x60))
		if key == "full" and not root:
			var want: Transform3D = b.mats[s.bone]
			var got: Transform3D = mats[s.bone]
			e = maxf(e, maxf(got.origin.distance_to(want.origin),
				(got.basis.x.normalized() - want.basis.x.normalized()).length() * s.length))
		cases[key].append(e)
		if b.joint_mode == 2:       # the force without the gravity (only a poked value 4 = 8 gives it)
			cases["mode 2"].append(e)
		if e > STEP_TOL and OS.get_environment("SC3_SWING_VERBOSE") != "":
			print("  joint %s frame %d -> %d (%s): %s m; mode / weight %d / %.3f -> %d / %.3f" % [s.name, a.counter, b.counter, key,
				String.num_scientific(e), a.joint_mode, a.joint_weight, b.joint_mode, b.joint_weight])


## The chained weapons (FUN_001cfe40 / FUN_001cffe0 / FUN_001d01b0, model.md 5.6): Ivy's joints buki_1..buki_3 0.19 m apart
## along +x.  Mode 0: the joints keep the clip pose, the particles sit at their tips; mode 1 at weight 1: gravity bends the
## chain down; at weight 0.5 the joints are half way between the clip and the physics; fighters other than 4 / 0xb / 0x4b /
## 0x51 have no chain springs.
func _chain_weapon() -> void:
	var desc := {"c1": 1.0, "springs": [], "colliders": [], "joints": [
		{"bone": 21, "name": "buki_1", "parent": null, "parent_bone": 255, "t": [0.0, 0.0, 0.0], "rest": [0.0, 0.0, 0.0, 1.0]},
		{"bone": 22, "name": "buki_2", "parent": "buki_1", "parent_bone": 21, "t": [0.19, 0.0, 0.0], "rest": [0.0, 0.0, 0.0, 1.0]},
		{"bone": 23, "name": "buki_3", "parent": "buki_2", "parent_bone": 22, "t": [0.19, 0.0, 0.0], "rest": [0.0, 0.0, 0.0, 1.0]}]}
	check(SwingSystem.new(desc, 8).springs.is_empty(), "no chain springs for Rock (8)")
	var sw := SwingSystem.new(desc, 0xb)
	check(sw.springs.size() == 3 and sw.chains.size() == 1 and (sw.springs[0] as SwingSystem.Spring).chain, "Ivy: one chain of three joints")
	check(is_equal_approx((sw.springs[1] as SwingSystem.Spring).length, 0.175) and is_equal_approx((sw.springs[1] as SwingSystem.Spring).damp, 0.75),
		"Ivy's L 0.175, damping 0.75")
	var clip := func() -> Array:
		var mats := []
		mats.resize(24)
		mats.fill(Transform3D.IDENTITY)
		for i in 3:
			mats[21 + i] = Transform3D(Basis.IDENTITY, Vector3(0.19 * i, 1.0, 0.0))
		return mats
	var mats: Array = clip.call()
	sw.chain_mode = 0
	sw.frame(mats, Vector3.ZERO, -10.0)
	check((mats[23] as Transform3D).is_equal_approx(Transform3D(Basis.IDENTITY, Vector3(0.38, 1.0, 0.0))), "mode 0: the clip pose")
	check((sw.springs[2] as SwingSystem.Spring).P.is_equal_approx(Vector3(0.38 + 0.175, 1.0, 0.0)), "mode 0: the particle at the tip")
	sw.chain_mode = 1
	sw.chain_weight = 1.0
	for k in 30:
		mats = clip.call()
		sw.frame(mats, Vector3.ZERO, -10.0)
	var tip: Transform3D = mats[23]
	check(tip.basis.x.y < -0.2 and tip.origin.y < 1.0, "mode 1: gravity bends the chain (%s)" % tip)
	check(absf((mats[22] as Transform3D).origin.distance_to((sw.springs[0] as SwingSystem.Spring).P)) < 1e-4,
		"a joint hangs from its parent's particle")
	var phys: Transform3D = mats[23]
	sw.chain_weight = 0.5
	mats = clip.call()
	sw.frame(mats, Vector3.ZERO, -10.0)
	check((mats[23] as Transform3D).basis.x.y > phys.basis.x.y - 1e-3 and (mats[23] as Transform3D).basis.x.y < -0.01,
		"weight 0.5: between the clip and the physics (%f)" % (mats[23] as Transform3D).basis.x.y)
	# mode 2 (FUN_001e6838: Ivy's value 4 = 8, at weight 1) is the force without gravity: FUN_001cffe0 adds (0, -k x c1, 0) in
	# mode 1 only.  A pass run under the pause (DAT_004e4b00, the fighter's +0x22c4): the force returns and the solve
	# FUN_001cd468 (B03 FUN_001cd440, its whole body under `DAT_004e4b00 == 0`) runs none of the commits, so the joints keep the
	# evaluator's clip pose and their particles and velocities as they were.  The pass's rule only: the game's own pause stops
	# the whole fighter step before it (model.md 5.6).
	var swinging := func() -> SwingSystem:   # the particles at the clip's tips (mode 0), then falling for 8 frames
		var s2 := SwingSystem.new(desc, 0xb)
		s2.frame(clip.call(), Vector3.ZERO, -10.0)
		s2.chain_mode = 1
		s2.chain_weight = 1.0
		for n in 8:
			s2.frame(clip.call(), Vector3.ZERO, -10.0)
		return s2
	var two: SwingSystem = swinging.call()
	var weightless: SwingSystem = swinging.call()
	var one: SwingSystem = swinging.call()
	two.chain_mode = 2
	for sp in weightless.springs:
		(sp as SwingSystem.Spring).k = 0.0
	var m2: Array = clip.call()
	var m0: Array = clip.call()
	var m1: Array = clip.call()
	two.frame(m2, Vector3.ZERO, -10.0)
	weightless.frame(m0, Vector3.ZERO, -10.0)
	one.frame(m1, Vector3.ZERO, -10.0)
	var same := true
	for i in 3:
		same = same and (two.springs[i] as SwingSystem.Spring).P.is_equal_approx((weightless.springs[i] as SwingSystem.Spring).P) \
			and (m2[21 + i] as Transform3D).is_equal_approx(m0[21 + i])
	check(same, "mode 2: the mode-1 step without gravity")
	check(not (two.springs[2] as SwingSystem.Spring).P.is_equal_approx((one.springs[2] as SwingSystem.Spring).P),
		"mode 2 differs from mode 1 by the gravity")
	var held: SwingSystem = swinging.call()
	var before: Array = []
	for sp in held.springs:
		before.append([(sp as SwingSystem.Spring).P, (sp as SwingSystem.Spring).N, (sp as SwingSystem.Spring).V])
	held.paused = true
	var mp: Array = clip.call()
	held.frame(mp, Vector3.ZERO, -10.0)
	var kept := (before[2][2] as Vector3).length() > 1e-3          # it was swinging
	var posed := true
	for i in 3:
		var sp: SwingSystem.Spring = held.springs[i]
		kept = kept and sp.P == before[i][0] and sp.N == before[i][1] and sp.V == before[i][2]
		posed = posed and (mp[21 + i] as Transform3D).is_equal_approx((clip.call() as Array)[21 + i])
	check(kept, "paused: the joints keep their particles and velocities")
	check(posed, "paused: the joints show the clip pose (no commit)")
	held.paused = false
	held.frame(clip.call(), Vector3.ZERO, -10.0)
	check((held.springs[2] as SwingSystem.Spring).P.distance_to(before[2][0]) > 1e-3, "unpaused: the swing goes on from the kept state")
	# write_back: the weapon joints sit at the skeleton's top level (WeaponAttach.placed_bones), not below their spring parent;
	# the written poses give back the pass's matrices, the clip pose in mode 0 (a joint read in its spring parent's frame
	# was put that local away from the skeleton's origin: Ivy's sword fell apart in her stance)
	var sk := Skeleton3D.new()
	var bones := {}
	for i in 3:
		sk.add_bone("buki_%d" % (i + 1))
		bones[21 + i] = i
	var g := Transform3D(Basis(Vector3.UP, 0.7), Vector3(-1.7, 0.2, 0.3))
	for mode in [[0, 0.0], [1, 1.0]]:
		sw.chain_mode = mode[0]
		sw.chain_weight = mode[1]
		mats = clip.call()
		for i in 3:                  # the evaluator's pose
			var l: Transform3D = g.affine_inverse() * mats[21 + i]
			sk.set_bone_pose_position(i, l.origin)
			sk.set_bone_pose_rotation(i, l.basis.get_rotation_quaternion())
		sw.frame(mats, Vector3.ZERO, -10.0)
		sw.write_back(sk, bones, mats, g)
		for i in 3:                  # a top-level bone: its pose is its global pose
			var got: Transform3D = g * Transform3D(Basis(sk.get_bone_pose_rotation(i)), sk.get_bone_pose_position(i))
			var want: Transform3D = mats[21 + i]
			check(near(got.origin, want.origin, 1e-5) and near(got.basis.x, want.basis.x, 1e-5),
				"mode %d: write_back puts buki_%d at the pass's matrix (%s, want %s)" % [mode[0], i + 1, got.origin, want.origin])
	sk.free()
