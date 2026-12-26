class_name HelperBones
extends RefCounted
## The helper bones (FUN_001d0980 [B03 0x1d0958], one update per helper bone in bone-table order after the body's pose; the
## transform stream's tuple (0xb, p, q) and sc3_collision_pass's second step run it, docs/formats/model.md 5.3): each sets its
## bone from the world matrices of others by its rule, kinds 4 (`__ROT_`: a share of one Euler angle of the driver), 5
## (`__PROT_X`: keep a share of the parent's twist), 7 (`__CONST_`: aim +X at a point of the driver), 8 and 9 (`__SLERP_`: a share
## of the driver's rotation, 9 with the twist of ref_a).  The rules and the rest rotations E come from the fighter glb's
## extras.sc3_helpers (tools/sc3_gltf.py `helper_rules`); the code follows a5_parse.pose_frames, which lands on the fitted
## authoring frames (model.md 5.3).  Notation as there, column vectors (a Godot Basis is the engine matrix transposed back):
## rel(x, f) = E_x^T W[f]^T W[x], dec / Eul the engine's Euler angles in turns (FUN_00101e48 / FUN_00101638), xangle
## FUN_001d0aa8.  The port derives every helper from the fighter's own pose: the motion packs' baked helper keys follow the
## skeleton they were exported on (the common packs a5/0000 and a5/0003 on Mitsurugi's, whose rules are not the fighter's).
##
## A weapon's own helper bones (the ribs of Setsuka's parasol, kind 4 on its hinge buki_3) follow the fighter's in `rules`
## (WeaponAttach.merged_extras: `weapon`, `late`).  sc3_collision_pass runs them on weapon slots whose scale it took out, so they
## stand at unscaled offsets, and gives their axes buki_1's scale afterwards (model.md 5.6 "Weapon scale").

const EPS := 1e-6
const KIND_ROT := 4
const KIND_PROT := 5
const KIND_CONST := 7
const KIND_SLERP := 8
const KIND_SLERP_X := 9

var rules: Array = []                     # extras.sc3_helpers.rules, bone-table order
var rest := {}                            # bone name -> {e: Basis E, parent: String ("" for none)}
var skeleton: Skeleton3D
var _index := {}                          # bone name -> Skeleton3D bone
var _rule_of := {}                        # helper bone name -> rule
var _done := {}                           # this pass: helper bone name -> its world (skeleton space)
var _first_weapon := -1                   # buki_1, whose scale the weapon's helper bones take
var _recorded := false                    # this pass: apply's `recorded`


func _init(desc: Dictionary, skel: Skeleton3D = null) -> void:
	rules = desc.get("rules", [])
	var r: Dictionary = desc.get("rest", {})
	for nm in r:
		var q: Array = r[nm].e
		var p: Variant = r[nm].get("parent")
		rest[nm] = {e = Basis(Quaternion(float(q[0]), float(q[1]), float(q[2]), float(q[3]))), parent = String(p) if p != null else ""}
	for rule in rules:
		_rule_of[String(rule.bone)] = rule
	skeleton = skel
	if skel:
		_first_weapon = skel.find_bone("buki_1")
		for rule in rules:
			for key in ["bone", "parent", "driver", "ref_a", "ref_b"]:
				var v: Variant = rule.get(key)
				if v is String and not _index.has(v):
					_index[v] = skel.find_bone(v)
		for nm in rest:
			if not _index.has(nm):
				_index[nm] = skel.find_bone(nm)
			if rest[nm].parent != "" and not _index.has(rest[nm].parent):
				_index[rest[nm].parent] = skel.find_bone(rest[nm].parent)


## The helpers of a fighter glb's extras on its skeleton, null without rules.
static func of(extras: Dictionary, skel: Skeleton3D) -> HelperBones:
	var d: Dictionary = extras.get("sc3_helpers", {})
	return HelperBones.new(d, skel) if not (d.get("rules", []) as Array).is_empty() and skel else null


## Set every helper bone of the skeleton from the pose it holds now (its body bones final: after the look, the IK, the blend
## and the world step's legs).  `recorded`: the pose of a K.O. replay, whose pass leaves a weapon's nested bones at scale 1.
func apply(recorded := false) -> void:
	_done.clear()
	_recorded = recorded
	for rule in rules:
		_world(String(rule.bone))


## A bone's world (skeleton space) this pass: a helper's by its rule, else the skeleton's pose.
func _world(nm: String) -> Transform3D:
	if _done.has(nm):
		return _done[nm]
	if _rule_of.has(nm):
		var rule: Dictionary = _rule_of[nm]
		var m := evaluate(rule, _world)
		_done[nm] = m
		var b: int = _index.get(nm, -1)
		if b >= 0:
			var p := skeleton.get_bone_parent(b)
			var parent := _pose_global(p) if p >= 0 else Transform3D.IDENTITY
			var scale := Vector3.ONE
			if rule.get("weapon", false):
				scale = _lengths(parent.basis)
				parent = unit_axes(parent)
				var keep := _recorded or bool(rule.late) or _first_weapon < 0
				skeleton.set_bone_pose_scale(b, (Vector3.ONE if keep else skeleton.get_bone_pose_scale(_first_weapon)) / scale)
			var local := parent.affine_inverse() * m
			skeleton.set_bone_pose_position(b, local.origin / scale)
			skeleton.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())
		return m
	return _pose_global(_index.get(nm, -1))


## A bone's pose in the skeleton's frame from the local poses (FighterPose.bone_pose_global; identity for none).
func _pose_global(b: int) -> Transform3D:
	var t := Transform3D.IDENTITY
	while b >= 0:
		t = Transform3D(Basis(skeleton.get_bone_pose_rotation(b)).scaled_local(skeleton.get_bone_pose_scale(b)),
				skeleton.get_bone_pose_position(b)) * t
		b = skeleton.get_bone_parent(b)
	return t


## The world matrix of a helper by its rule; `world` (bone name -> Transform3D) gives the other bones' (their frame is the
## result's).  A weapon's rule reads them without their scale and gives the matrix on unit axes.
func evaluate(rule: Dictionary, world: Callable) -> Transform3D:
	if rule.get("weapon", false):
		var scaled := world
		world = func(b: String) -> Transform3D: return unit_axes(scaled.call(b))
	var nm := String(rule.bone)
	var e: Basis = rest[nm].e if rest.has(nm) else Basis.IDENTITY
	var pn: Variant = rule.get("parent")
	var P: Transform3D = world.call(String(pn)) if pn != null else Transform3D.IDENTITY
	var t := _v3(rule.t)
	var wt := _v3(rule.wt)
	match int(rule.kind):
		KIND_ROT:
			var d := String(rule.driver)
			var ang := dec(rel(d, _parent_of(d), world))
			var share := Vector3.ZERO
			share[int(rule.ref_b)] = wt.x
			return P * Transform3D(e * eul(ang * share), t)
		KIND_PROT:
			var C := rel(String(pn), _parent_of(String(pn)), world)
			var v := C.x                                  # C X
			var f := clampf(v.x * 0.5, -0.5, 0.5)
			var s := sqrt(0.5 - f)
			var q := Vector4(0.0, v.z * s, -v.y * s, sqrt(f + 0.5))
			if absf(v.y) < EPS and absf(v.z) < EPS:
				q = Vector4(0.0, 0.0, -1.0, 0.0) if v.x <= 0.0 else Vector4(0.0, 0.0, 0.0, 1.0)
			var T := quat_basis(q, false) * C             # FUN_001d14e0's unnormalised swing removal
			var tw := -(1.0 - wt.x) * turns(_m(T, 2, 1), _m(T, 2, 2))
			return P * Transform3D(e * eul(Vector3(tw, 0.0, 0.0)), e * t)
		KIND_SLERP, KIND_SLERP_X:
			var rb: Variant = rule.get("ref_b")
			var R := quat_basis(slerp_identity(basis_quat(rel(String(rule.driver), String(rb) if rb != null else "", world)), wt.x))
			if int(rule.kind) == KIND_SLERP_X:
				var a := String(rule.ref_a)
				var ang := dec(R)
				ang.x = -wt.y * x_angle(rel(a, _parent_of(a), world).transposed())
				R = eul(ang)
			return P * Transform3D(e * R, t)
		KIND_CONST:
			var p0 := P.basis * t + P.origin
			var md: Transform3D = world.call(String(rule.driver))
			var dv := md.basis * _v3(rule.q) + md.origin - p0
			dv /= maxf(dv.length(), 1e-12)
			var A := P.basis * e
			var dl := A.transposed() * dv
			var z := turns(dl.y, dl.x)
			var h := dl.x / cos(TAU * z) if absf(dl.y) < absf(dl.x) else dl.y / sin(TAU * z)
			var a := String(rule.ref_b)
			var x := wt.x * x_angle(rel(a, _parent_of(a), world).transposed())
			return Transform3D(A * eul(Vector3(x, turns(-dl.z, h), z)), p0)
	return P * Transform3D(e, t)


static func _lengths(b: Basis) -> Vector3:
	return Vector3(b.x.length(), b.y.length(), b.z.length())


## `m` with its axes at length 1, its origin kept (0x102488 / 0x102440).
static func unit_axes(m: Transform3D) -> Transform3D:
	return Transform3D(Basis(m.basis.x.normalized(), m.basis.y.normalized(), m.basis.z.normalized()), m.origin)


func _parent_of(nm: String) -> String:
	return rest[nm].parent if rest.has(nm) else ""


## rel(x, f) = E_x^T W[f]^T W[x] (rotation parts; f "" is the body frame).
func rel(x: String, f: String, world: Callable) -> Basis:
	var e: Basis = rest[x].e if rest.has(x) else Basis.IDENTITY
	var pf: Basis = (world.call(f) as Transform3D).basis if f != "" else Basis.IDENTITY
	return e.transposed() * (pf.transposed() * (world.call(x) as Transform3D).basis)


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


## Element (row i, column j) of the matrix a Basis holds (its columns are Basis.x / y / z).
static func _m(b: Basis, i: int, j: int) -> float:
	return b[j][i]


## The matrix of rows r0, r1, r2.
static func rows(r0: Vector3, r1: Vector3, r2: Vector3) -> Basis:
	return Basis(Vector3(r0.x, r1.x, r2.x), Vector3(r0.y, r1.y, r2.y), Vector3(r0.z, r1.z, r2.z))


static func turns(y: float, x: float) -> float:
	return atan2(y, x) / TAU


## FUN_00101638: Euler angles in turns (x, y, z) -> Rz(z) Ry(y) Rx(x).
static func eul(v: Vector3) -> Basis:
	var cx := cos(TAU * v.x)
	var cy := cos(TAU * v.y)
	var cz := cos(TAU * v.z)
	var sx := sin(TAU * v.x)
	var sy := sin(TAU * v.y)
	var sz := sin(TAU * v.z)
	return rows(Vector3(cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx),
			Vector3(sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx),
			Vector3(-sy, cy * sx, cy * cx))


## FUN_00101e48: the inverse of `eul` with the engine's branches.
static func dec(r: Basis) -> Vector3:
	var r00 := _m(r, 0, 0)
	var r10 := _m(r, 1, 0)
	if absf(r00) < EPS and absf(r10) < EPS:           # gimbal
		return Vector3(turns(-_m(r, 1, 2), _m(r, 1, 1)), 0.25 if _m(r, 2, 0) < 0.0 else -0.25, 0.0)
	var z := turns(r10, r00)
	var h := r00 / cos(TAU * z) if absf(r10) < absf(r00) else r10 / sin(TAU * z)
	return Vector3(turns(_m(r, 2, 1), _m(r, 2, 2)), turns(-_m(r, 2, 0), h), z)


## FUN_001d0aa8: the x Euler angle of a relative rotation, with the gimbal branch.
static func x_angle(x: Basis) -> float:
	if absf(_m(x, 0, 0)) >= EPS or absf(_m(x, 1, 0)) >= EPS:
		return turns(_m(x, 2, 1), _m(x, 2, 2))
	return turns(-_m(x, 1, 2), _m(x, 1, 1))


## A quaternion (x, y, z, w) as a matrix; `normalize` false keeps the engine's raw formula (FUN_00101dd0).
static func quat_basis(q: Vector4, normalize := true) -> Basis:
	if normalize:
		q = q.normalized()
	var x := q.x
	var y := q.y
	var z := q.z
	var w := q.w
	return rows(Vector3(1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y - z * w), 2.0 * (x * z + y * w)),
			Vector3(2.0 * (x * y + z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z - x * w)),
			Vector3(2.0 * (x * z - y * w), 2.0 * (y * z + x * w), 1.0 - 2.0 * (x * x + y * y)))


## A rotation matrix as a unit quaternion (x, y, z, w) with w >= 0 (a5_parse.mats_to_quats: the largest of the four candidates).
static func basis_quat(r: Basis) -> Vector4:
	var m00 := _m(r, 0, 0)
	var m11 := _m(r, 1, 1)
	var m22 := _m(r, 2, 2)
	var cand := [1.0 + m00 + m11 + m22, 1.0 + m00 - m11 - m22, 1.0 - m00 + m11 - m22, 1.0 - m00 - m11 + m22]
	var k := 0
	for i in range(1, 4):
		if cand[i] > cand[k]:
			k = i
	var s := 2.0 * sqrt(maxf(cand[k], 1e-30))
	var d21 := _m(r, 2, 1) - _m(r, 1, 2)
	var d02 := _m(r, 0, 2) - _m(r, 2, 0)
	var d10 := _m(r, 1, 0) - _m(r, 0, 1)
	var s01 := _m(r, 0, 1) + _m(r, 1, 0)
	var s02 := _m(r, 0, 2) + _m(r, 2, 0)
	var s12 := _m(r, 1, 2) + _m(r, 2, 1)
	var q: Vector4
	match k:
		0:
			q = Vector4(d21 / s, d02 / s, d10 / s, 0.25 * s)
		1:
			q = Vector4(0.25 * s, s01 / s, s02 / s, d21 / s)
		2:
			q = Vector4(s01 / s, 0.25 * s, s12 / s, d02 / s)
		_:
			q = Vector4(s02 / s, s12 / s, 0.25 * s, d10 / s)
	q = q.normalized()
	return -q if q.w < 0.0 else q


## FUN_001006f0 from the identity to `q` at `t` (shortest arc; a lerp below sin 1e-6), normalised.
static func slerp_identity(q: Vector4, t: float) -> Vector4:
	if q.w < 0.0:
		q = -q
	var th := acos(clampf(q.w, -1.0, 1.0))
	var s := sin(th)
	var out: Vector4
	if s < EPS:
		out = Vector4(t * q.x, t * q.y, t * q.z, 1.0 - t + t * q.w)
	else:
		var a := sin((1.0 - t) * th) / s
		var b := sin(t * th) / s
		out = Vector4(b * q.x, b * q.y, b * q.z, b * q.w + a)
	return out.normalized()
