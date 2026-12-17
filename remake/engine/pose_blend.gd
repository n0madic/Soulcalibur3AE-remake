class_name PoseBlend
extends RefCounted
## The pose blend of command 14 (formats/animation.md 2.3; B03 addresses): FUN_001c7380, as the leg pass FUN_001c7680 ends with
## it (its one call with a source), on the fighter's current matrix array in the MotionVM memory model.  While fighter +0x2098
## masks slots, each slot's world matrix moves toward the one of the array +0x20a0 points at by its weight +0x2018 + 4 s.
## +0x20a0 is the previous frame's array: FUN_001e3970 (every frame) and FUN_001e38e0 (the command's start) copy +0xb98 into it
## after FUN_001df400 turned the arrays (MotionVM.next_array).  So the blend runs in the world step's ground pass, after the
## body push, the stage push, the follow, the leash, the lift, the lean and the legs, toward the last frame's final matrices,
## and not at all once rung out (GroundPass, docs/10 G2) [C code; C capture: the body push's spheres stand on the unblended
## pose, 0.0000 m median and p90 on the 42,741 body spheres of the blend frames of motion_world5 / 6.json].  The weapon slots
## 23 .. 31 are blended without their rows' scale (FUN_001023a8 on both arrays) and scaled again after it (the tail: +0x3c4 x
## their scale vectors, which the leg pass's own scaling left in the rows, LegIK._weapons_world).

const MASK := 0x2098                      # pose object +0xf18: u64 slot mask
const WEIGHTS := 0x2018                   # pose object +0xe98: 32 weights
const SOURCE := 0x20a0                    # pose object +0xf20: the array to blend toward
const ROW_MIN := 9.999998e-16             # a lerped placement row shorter than this (squared) takes the slerp (FUN_001030d8)
const FLAT := 1e-6                        # a blended basis with a smaller determinant is degenerate (drawable)
const WEAPON := 23


## FUN_001c7380 on fighter `f`'s current array (+0xb94).
static func run(m: EeMem, f: int) -> void:
	var cur := m.u32(f + 0xb94)
	var src := m.u32(f + SOURCE)
	var mask := m.u64(f + MASK)
	var size := WorldStep.SLOT * WorldStep.SLOTS
	if src == 0 or mask == 0 or not m.has(src, size) or not m.has(cur, size):
		return                                        # the tail alone: the weapon rows keep their scale
	var last: Array[Transform3D] = []
	for s in WorldStep.SLOTS:
		last.append(get_slot(m, src + WorldStep.SLOT * s))
	var rows: Array[Vector3] = []
	for k in WeaponTable.COUNT:
		var a := cur + WorldStep.SLOT * (WEAPON + k)
		var t := get_slot(m, a)
		rows.append(t.basis.get_scale())
		set_slot(m, a, _bare(t))
		last[WEAPON + k] = _bare(last[WEAPON + k])
	if mask & 1:
		set_slot(m, cur, placement(get_slot(m, cur), last[0], m.f32(f + WEIGHTS)))
	for s in range(1, WorldStep.SLOTS):
		if (mask >> s) & 1:
			var a := cur + WorldStep.SLOT * s
			set_slot(m, a, olerp(get_slot(m, a), last[s], m.f32(f + WEIGHTS + 4 * s)))
	for k in WeaponTable.COUNT:
		var a := cur + WorldStep.SLOT * (WEAPON + k)
		var t := get_slot(m, a)
		var r := rows[k]
		set_slot(m, a, Transform3D(Basis(t.basis.x * r.x, t.basis.y * r.y, t.basis.z * r.z), t.origin))


## FUN_00101938: x and y rows lerped, z = x cross y, y = z cross x, normalised; the origin lerped.  (A row that cancels stays
## zero, as the VU's normalise of a zero vector: the slot is degenerate for that frame.)  `a`'s rows keep their lengths.
static func olerp(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	var x := a.basis.x.lerp(b.basis.x, w).normalized()
	var y := a.basis.y.lerp(b.basis.y, w)
	var z := x.cross(y).normalized()
	y = z.cross(x).normalized()
	var sc := a.basis.get_scale()
	return Transform3D(Basis(x * sc.x, y * sc.y, z * sc.z), a.origin.lerp(b.origin, w))


## FUN_001c7380 on the placement (slot 0): where the lerped x or y row vanishes (opposite rows at weight 1/2: a half turn of the
## facing under a blend) the two rotations are slerped (FUN_001004a0 / FUN_001006f0, rebuilt by FUN_00101dd0) and the origin
## lerped; otherwise as every slot (olerp).
static func placement(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	if a.basis.x.lerp(b.basis.x, w).length_squared() >= ROW_MIN and a.basis.y.lerp(b.basis.y, w).length_squared() >= ROW_MIN:
		return olerp(a, b, w)
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)
	return Transform3D(Basis(q).scaled_local(a.basis.get_scale()), a.origin.lerp(b.origin, w))


## A slot's matrix as a Godot node or bone can hold it: a degenerate blended slot (its rows cancelled) keeps `frame`'s axes at
## its own origin for that frame (the game draws it flat; the next blend starts from the array, which keeps it).
static func drawable(t: Transform3D, frame: Transform3D) -> Transform3D:
	return t if absf(t.basis.determinant()) > FLAT else Transform3D(frame.basis, t.origin)


## FUN_001023a8: the rows without their scale.
static func _bare(t: Transform3D) -> Transform3D:
	return Transform3D(Basis(t.basis.x.normalized(), t.basis.y.normalized(), t.basis.z.normalized()), t.origin)


## An array slot (rows x, y, z, origin at `a`) <-> Transform3D (basis columns = rows).
static func get_slot(m: EeMem, a: int) -> Transform3D:
	return m.xf(a)


static func set_slot(m: EeMem, a: int, t: Transform3D) -> void:
	m.put_xf(a, t, true)
