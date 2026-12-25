class_name CameraBlend
extends RefCounted
## The camera root's blend of its 8 sub-cameras (FUN_00135808 with FUN_00132770; docs/05-rendering-audio-ui.md 3.2)
## [C code; C capture: the roots of the throw captures' frames, two sub-cameras weighted, tests/test_camera_director.gd].  The root (the
## views object's +0x10) embeds a camera at +0x120 that is reset (FUN_00131f88, rates 0) and then accumulates each weighted
## sub-camera k (+0xf8 + 4 k, weight +0x8c): the eye +0x10, the smoothed target +0x100, the distances +0x60 / +0x110, the rate
## +0x74 and the projection +4 by weight; the smoothed and the goal pitch and yaw by quaternion slerp toward the sub-camera at
## its share of the weights so far (pitch and yaw in two separate slerps), the roll linearly; the view offsets +0xd0 / +0xd8 by
## weight.  The root then holds the projection +0, the eye +0x10, the target +0x20 and the distance +0xf0.
## The game blends twice a frame (FUN_0012a118): FUN_00135808 moves the eye by the root's shake +0x300 / +0x304 / +0x308 (on with
## +0x310, CameraShake), across / up / along the view, and makes the drawn view matrix (the context's +0x44c); FUN_00135bd0 blends
## again without it and leaves the root [C capture camera_shake1.json: the root's eye is the still one, the context's the moved one].
## So `blend` is the still root, which the game's logic reads, and `transform` the drawn view.

const CAM := 0x120                       # the root's own camera
const SHAKE := 0x300
const SHAKE_ON := 0x310
const SHAKE_MIN := 0.000499999966
const LINEAR := [0x10, 0x14, 0x18, 0x100, 0x104, 0x108, 0x60, 0x110, 0x74]
const RESET_ONES := [0x8, 0x18c, 0x19c]  # FUN_00131f88 (+8 by FUN_00133c18) and the angle-speed scales
const RESET_VALUES := {0x1a8: 0.5, 0x178: -0.249999017, 0x17c: 0.249989986, 0x68: 0.299999982}


static func f(x: float) -> float:
	return EeMem.f(x)


## Quaternion of (pitch, yaw, roll) in turns (FUN_001003b8) and back (FUN_001020f8): any one convention, since only the
## round trip matters [C capture: the blends of two sub-cameras equal].
static func _quat(a: Vector3) -> Quaternion:
	return Quaternion.from_euler(a * TAU)


static func _angles(q: Quaternion) -> Vector3:
	return q.get_euler() / TAU


## FUN_00135808(root): blend the sub-cameras into the root's camera; returns false without any weight.
static func blend(m: EeMem, root: int) -> bool:
	var rc := root + CAM
	_reset(m, rc)
	var weights := []
	var total := 0.0
	for k in 8:
		var sub := m.u32(root + 0xf8 + 4 * k)
		var w := m.f32(sub + 0x8c) if sub != 0 else 0.0
		weights.append(w)
		total = f(total + w)
	var acc := 0.0
	var off_x := 0.0
	var off_z := 0.0
	for k in 8:
		var sub := m.u32(root + 0xf8 + 4 * k)
		var w: float = weights[k]
		if sub == 0 or w == 0.0:
			continue
		acc = f(acc + w)
		_add(m, f(w / acc), w, rc, sub)
		off_x = f(off_x + f(f(BoutCamera._wrap_half(m.f32(sub + 0xd0)) * w) / total))
		off_z = f(off_z + f(f(BoutCamera._wrap_half(m.f32(sub + 0xd8)) * w) / total))
	m.wf(rc + 0xd0, BoutCamera.frac(off_x))
	m.wf(rc + 0xd8, BoutCamera.frac(off_z))
	for i in 3:
		m.wf(root + 0x10 + 4 * i, m.f32(rc + 0x10 + 4 * i))
		m.wf(root + 0x20 + 4 * i, m.f32(rc + 0x100 + 4 * i))
	m.wf(root, m.f32(rc + 4))
	m.wf(root + 0xf0, m.f32(rc + 0x60))
	return acc > 0.0


## FUN_00131f88 + FUN_00133ac8(0) + FUN_00133c18(1) + FUN_00133b38(0): everything 0 but the ranges, rates 0.
static func _reset(m: EeMem, rc: int) -> void:
	for o in range(0x4, 0x1b8, 4):
		m.w32(rc + o, 0)
	for o in RESET_ONES:
		m.wf(rc + o, 1.0)
	for o in RESET_VALUES:
		m.wf(rc + o, RESET_VALUES[o])
	m.w32(rc + 100, 1)
	m.w32(rc + 0x144, 1)


## FUN_00132770(t, w, root camera, sub-camera).
static func _add(m: EeMem, t: float, w: float, rc: int, sub: int) -> void:
	for base in [0x120, 0x40]:                    # the smoothed angles, then the goals
		var roll := m.f32(rc + base + 8)
		var mine := Vector3(m.f32(rc + base), m.f32(rc + base + 4), roll)
		var p := _angles(_quat(mine).slerp(_quat(Vector3(m.f32(sub + base), 0.0, 0.0)), t))
		m.wf(rc + base, f(p.x))
		mine = Vector3(f(p.x), m.f32(rc + base + 4), roll)
		var y := _angles(_quat(mine).slerp(_quat(Vector3(0.0, m.f32(sub + base + 4), 0.0)), t))
		m.wf(rc + base + 4, f(y.y))
		m.wf(rc + base + 8, f(roll + f(BoutCamera._wrap_half(m.f32(sub + base + 8)) * t)))
	for o in LINEAR:
		m.wf(rc + o, f(m.f32(rc + o) + f(m.f32(sub + o) * w)))
	m.wf(rc + 4, f(m.f32(rc + 4) + f(m.f32(sub + 4) * w)))


## How far the shake moves the drawn eye: +0x304 up, +0x300 across the view, +0x308 along it (the smoothed yaw's sine / cosine).
static func shake_offset(m: EeMem, root: int) -> Vector3:
	if not m.has(root + SHAKE_ON, 4) or m.u32(root + SHAKE_ON) == 0:
		return Vector3.ZERO
	var yaw := m.f32(root + CAM + 0x124)
	var across := m.f32(root + SHAKE)
	var up := m.f32(root + SHAKE + 4)
	var along := m.f32(root + SHAKE + 8)
	var d := Vector3.ZERO
	if absf(up) > SHAKE_MIN:
		d.y = up
	if absf(across) > SHAKE_MIN:
		d.x = f(-across * BoutCamera.sin_t(f(yaw + 0.25)))
		d.z = f(across * BoutCamera.sin_t(yaw))
	if absf(along) > SHAKE_MIN:
		d.x = f(d.x + f(-along * BoutCamera.sin_t(yaw)))
		d.z = f(d.z + f(along * BoutCamera.sin_t(f(yaw - 0.25))))
	return d


## The drawn view as a Godot camera transform (FUN_00132138): from the root's eye, moved by the shake, along the smoothed pitch / yaw,
## rolled by +0x128, each with the view offset +0xd0 / +0xd8 [C code; C capture ending_standard1.json: 115 rolled frames].
static func transform(m: EeMem, root: int) -> Transform3D:
	var rc := root + CAM
	return view_of(m.v3(root + 0x10) + shake_offset(m, root), f(m.f32(rc + 0x120) + m.f32(rc + 0xd0)), m.f32(rc + 0x124),
			f(m.f32(rc + 0x128) + m.f32(rc + 0xd8)))


## A view from `eye` along pitch / yaw (turns; FUN_00133090's sense), rolled.
static func view_of(eye: Vector3, p: float, yaw: float, roll: float) -> Transform3D:
	var cp := BoutCamera.sin_t(f(p + 0.75))
	var dir := Vector3(BoutCamera.sin_t(yaw) * cp, BoutCamera.sin_t(f(p + 0.5)), BoutCamera.sin_t(f(yaw + 0.25)) * cp)
	var t := Transform3D.IDENTITY.looking_at(dir if dir.length() > 0.0 else Vector3.FORWARD, Vector3.UP)
	t.origin = eye
	return rolled(t, roll)


## The engine's view turns by `roll` about its forward axis: y x X x Z(roll), z ahead (FUN_00132138), so against Godot's +z.
## Regression: the port rolled the picture the other way.
static func rolled(t: Transform3D, roll: float) -> Transform3D:
	return t if roll == 0.0 else Transform3D(t.basis * Basis(Vector3.BACK, -roll * TAU), t.origin)


## FUN_00136208(root): the first of the 8 sub-cameras with the largest weight +0x8c above 0, else 0.
static func heaviest(m: EeMem, root: int) -> int:
	var best := 0.0
	var k := 0
	for i in 8:
		var sub := m.u32(root + 0xf8 + 4 * i)
		var w := m.f32(sub + 0x8c) if sub != 0 else 0.0
		if best < w:
			best = w
			k = i
	return k


## FUN_00135d60(root): the sub-cameras' own eyes by their weights, never shaken.
static func weighted_eye(m: EeMem, root: int) -> Vector3:
	var out := Vector3.ZERO
	for k in 8:
		var sub := m.u32(root + 0xf8 + 4 * k)
		if sub != 0 and m.f32(sub + 0x8c) != 0.0:
			out += m.v3(sub + 0x10) * m.f32(sub + 0x8c)
	return out


## The view that tasks (the snow, the rain, the drifting grass) make themselves: from `weighted_eye` along the heaviest
## sub-camera's own goals +0x40 .. +0x48 (FUN_00136030 / FUN_00136050 / FUN_00136070), so without the shake and a blend's turn.
static func task_view(m: EeMem, root: int) -> Transform3D:
	var sub := m.u32(root + 0xf8 + 4 * heaviest(m, root))
	if sub == 0:
		return Transform3D(Basis.IDENTITY, weighted_eye(m, root))
	return view_of(weighted_eye(m, root), m.f32(sub + 0x40), m.f32(sub + 0x44), m.f32(sub + 0x48))


## The blended vertical field of view (degrees) from the root's projection +0.
static func fov(m: EeMem, root: int) -> float:
	return BoutCamera.fov_of(m.f32(root))
