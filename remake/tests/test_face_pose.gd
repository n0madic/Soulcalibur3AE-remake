extends SceneTree
## Tests of remake/engine/face_pose.gd (the eye objects FUN_001d1bc8 / FUN_001d1cb0, docs/formats/model.md 5.7).
##
##   godot --headless --path remake --script res://tests/test_face_pose.gd
##
## Always: a head bone with two eyes; the look turns the eyes by the clamped heading / elevation differences against the
## head's x axis, keeps the rest pose while off, mirrors and scales; the other face bones go to their rest pose; the expression
## layers blend the stored components by weight and the smoothing eases toward last frame (FUN_001cbb98); the face
## controller (remake/engine/face_ctl.gd, FUN_001d3210 / FUN_001d3338 / FUN_001d3c90) sets the layers and blinks.  With
## res://assets/fighter_0008.glb: its sc3_face holds the 26 face bones, the eyes eye_r / eye_l under atama, and 22 poses.
## With SC3_EYES_CAPTURE=<tools/eye_capture.py json> and SC3_EYES_GLB=<P1 fighter glb>,<P2 fighter glb> (the captured costumes):
## every frame after a captured one, the eyes are posed from the game's head slot, look target, flags, layers and last frame's
## eyes and compared with the game's eye slots (SC3_EYES_VERBOSE=N lists the first N misses).

const TOL := 1e-5

var failures := 0


func _process(_delta: float) -> bool:       # the root is in the tree here (skeletons update their global poses only there)
	_wrap()
	_synthetic()
	_layers()
	_controller()
	_commands()
	_real()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
	return true


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _wrap() -> void:
	check(is_equal_approx(FacePose.wrap_turn(0.75), -0.25) and is_equal_approx(FacePose.wrap_turn(-0.6), 0.4)
		and is_equal_approx(FacePose.wrap_turn(0.1), 0.1), "headings wrap into half a turn")


## A head facing +x (its x axis), eyes 0.1 m ahead of it at +-0.03 m in z, rest = identity.
func _skeleton() -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.add_bone("atama")
	sk.add_bone("eye_r")
	sk.add_bone("eye_l")
	sk.set_bone_parent(1, 0)
	sk.set_bone_parent(2, 0)
	sk.set_bone_pose_position(0, Vector3(0, 1.6, 0))
	sk.set_bone_pose_position(1, Vector3(0.1, 0, -0.03))       # the clip pose the look starts from
	sk.set_bone_pose_position(2, Vector3(0.1, 0, 0.03))
	return sk


static func _rec(bone: String, z: float) -> Dictionary:
	return {"bone": bone, "parent": "atama", "rot": [0.0, 0.0, 0.0, 1.0], "t": [0.1, 0.0, z], "scale": [1.0, 1.0, 1.0]}


func _synthetic() -> void:
	var sk := _skeleton()
	var ey := FacePose.new(sk, [_rec("eye_r", -0.03), _rec("eye_l", 0.03)])
	check(ey.eyes.size() == 2, "two eyes")
	# a target ahead, a little to +z and below: heading atan2(z, x), elevation atan2(y, |xz|) (turns), clamped
	var target := Vector3(2.1, 1.6 - 0.2, 0.2)
	sk.force_update_all_bone_transforms()
	var v := ey.look_vector(sk, Transform3D.IDENTITY, target)
	check(v.is_equal_approx(Vector3(2.0, -0.2, 0.2)), "look vector from the eyes' mean (%s)" % v)
	ey.apply(sk, Transform3D.IDENTITY, target, true, false)
	var yaw := atan2(0.2, 2.0) / TAU
	var pitch := maxf(atan2(-0.2, Vector2(2.0, 0.2).length()) / TAU, FacePose.PITCH_MIN)
	var want := Basis(StageAnim.euler(pitch, yaw, 0.0)).get_rotation_quaternion()
	check(sk.get_bone_pose_rotation(1).is_equal_approx(want), "turned by Euler(pitch, yaw, 0): %s vs %s" % [sk.get_bone_pose_rotation(1), want])
	check(sk.get_bone_pose_position(1).is_equal_approx(Vector3(0.1, 0, -0.03)), "at the rest translation")
	# far to the side: the heading clamps at 0.07 turns; above: the elevation at 0.02
	ey.apply(sk, Transform3D.IDENTITY, Vector3(0.1, 5.0, 3.0), true, false)
	want = Basis(StageAnim.euler(FacePose.PITCH_MAX, FacePose.YAW_MAX, 0.0)).get_rotation_quaternion()
	check(sk.get_bone_pose_rotation(2).is_equal_approx(want), "clamped to (0.02, 0.07) turns")
	# off: the rest pose; mirrored: x and z negated (a half turn about y); scale from the bone table
	ey.apply(sk, Transform3D.IDENTITY, target, false, false)
	check(sk.get_bone_pose_rotation(1).is_equal_approx(Quaternion.IDENTITY), "off: rest")
	ey.apply(sk, Transform3D.IDENTITY, target, false, true)
	var r: Quaternion = sk.get_bone_pose_rotation(1)
	check(absf(absf(r.y) - 1.0) < TOL, "mirror: a half turn about y (%s)" % r)
	var sc := _rec("eye_r", -0.03)
	sc.scale = [1.0, 2.0, 1.0]
	FacePose.new(sk, [sc]).apply(sk, Transform3D.IDENTITY, target, false, false)
	check(sk.get_bone_pose_scale(1).is_equal_approx(Vector3(1, 2, 1)), "the bone table's scale")
	# a face bone that is no eye: its bone-table rest pose and scale every frame, whatever the clip left
	var lid := _rec("eye_l", 0.03)
	lid.eye = false
	lid.rot = [0.0, 0.70710677, 0.0, 0.70710677]
	lid.scale = [1.0, 1.0, 0.5]
	var fp := FacePose.new(sk, [lid])
	sk.set_bone_pose_rotation(2, Quaternion(Vector3.RIGHT, 1.0))
	fp.apply(sk, Transform3D.IDENTITY, target, true, true)
	check(fp.bones.size() == 1 and sk.get_bone_pose_rotation(2).is_equal_approx(Quaternion(0, 0.70710677, 0, 0.70710677))
		and sk.get_bone_pose_scale(2).is_equal_approx(Vector3(1, 1, 0.5)), "a face bone: rest pose and scale, no look, no mirror")
	sk.free()


## FUN_001cbb98: a layer with weight w moves the components its pose stores by w (the others stay), the smoothing eases the
## result toward last frame's pose.
func _layers() -> void:
	var sk := _skeleton()
	var lid := _rec("eye_l", 0.03)
	lid.eye = false
	lid.index = 61                                         # face slot 1
	var fp := FacePose.new(sk, [lid])
	var recs := []
	for k in FaceCtl.SLOTS:
		recs.append({})
	recs[1] = {"t": [0.2, 0.0, 0.03]}                       # a translation only: the rotation stays the slot's
	fp.poses = [recs]
	var w := PackedFloat32Array()
	w.resize(FaceCtl.SLOTS)
	w[1] = 0.25
	var layer := [{pose = 0, mask = 1 << 1, weights = w}]
	fp.apply(sk, Transform3D.IDENTITY, Vector3.ZERO, false, false, layer)
	check(sk.get_bone_pose_position(2).is_equal_approx(Vector3(0.125, 0, 0.03))
		and sk.get_bone_pose_rotation(2).is_equal_approx(Quaternion.IDENTITY), "a quarter of the way to the pose's translation")
	var sm := PackedFloat32Array()
	sm.resize(FaceCtl.SLOTS)
	sm[1] = 0.7
	w[1] = 1.0
	fp.apply(sk, Transform3D.IDENTITY, Vector3.ZERO, false, false, [{pose = 0, mask = 1 << 1, weights = w}], sm)
	check(sk.get_bone_pose_position(2).is_equal_approx(Vector3(0.2 + (0.125 - 0.2) * 0.7, 0, 0.03)),
		"smoothing: 70 %% of last frame's pose (%s)" % sk.get_bone_pose_position(2))
	fp.apply(sk, Transform3D.IDENTITY, Vector3.ZERO, false, false, [{pose = 0, mask = 0, weights = w}])
	check(sk.get_bone_pose_position(2).is_equal_approx(Vector3(0.1, 0, 0.03)), "outside the mask: the rest pose")
	sk.free()


## FaceCtl on the motion VM's memory: the state's expression on layer 0, the lids by the blink, the inactive start.
func _controller() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399540), 0x60)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	m.alloc(0x01900000, 0x40)
	var f := MotionVM.P1
	m.w32(f + MotionVM.F_OPP, MotionVM.P2)
	m.w32(f + 0x234c, 0x01900000)
	m.wf(MotionVM.g(0x399570), 1.0)
	m.w32(MotionVM.g(0x41ad08), 8)
	var vm := MotionVM.new(m)
	vm.rng.seed_all(0x5a5)
	var sel := []
	for k in 128:
		sel.append(k % 22)
	sel[36] = 0x80 | 5                                      # the default expression's slot: pose 5 (bit 7 ignored)
	sel[37] = 7
	sel[11] = 9
	var fc := FaceCtl.new(vm, sel)
	m.w32(f + 0x3d90, 1)
	fc.setup(f)
	check(m.s32(f + 0x4658) == 0 and m.s32(f + FaceCtl.LAYERS + 4) == 5,
		"the state's expression 1 -> slot 36 -> pose 5; ctl[10] (+0x4658) back to 0 (%d)" % m.s32(f + FaceCtl.LAYERS + 4))
	check(m.s32(f + FaceCtl.LAYERS + 2 * FaceCtl.LAYER + 4) == 9, "the blinking lids' pose: slot 11")
	fc.update(f)                                           # +0x4388 < 2: inactive, no smoothing
	check(fc.smoothing(f)[0] == 0.0 and m.s32(f + 0x4658) == 1, "inactive at the start; the state's expression noted")
	m.w32(f + 0x4388, 5)
	fc.update(f)
	var L := fc.layers(f)
	check(fc.smoothing(f)[0] > 0.69 and fc.smoothing(f)[25] > 0.69, "active: the face eases 70 % a frame")
	check(L[0].mask & (1 << 3) != 0 and is_equal_approx(L[0].weights[3], 1.0) and L[2].mask & (1 << 3) == 0,
		"the blink waits: the lids on the expression")
	check(L[0].mask & (1 << 2) == 0 and L[0].mask & (1 << 10) == 0, "the eyes are in no layer")
	var closed := 0.0
	for i in 60:                                          # within 40 frames of wait the lids close and open again
		fc.timers(f)
		fc.update(f)
		closed = maxf(closed, fc.layers(f)[2].weights[3] if fc.layers(f)[2].mask & (1 << 3) else 0.0)
	check(is_equal_approx(closed, 1.0), "a blink closes the lids (layer 2 weight %f)" % closed)
	m.wf(f + 0x466c, 0.5)                                    # the eye openness (command 64): half shut at least
	m.wf(f + FaceCtl.CTL + 12, -5.0)
	fc.update(f)
	check(is_equal_approx(fc.layers(f)[2].weights[3], 0.5), "openness 0.5 holds the lids half shut")
	fc.expression(f, 2, true)
	check(m.s32(f + 0x4654) == 2 and m.s32(f + FaceCtl.LAYERS + 4) == 7, "command 1003: expression 2 -> slot 37 -> pose 7")
	fc.update(f)
	check(m.s32(f + FaceCtl.LAYERS + 4) == 7, "a command's expression stays")
	# regression (FUN_001d40b8, 2026-10-19): an eyelid mode id (> 0x30) applies the expression table too: 0x30 -> slot 83,
	# 0x31 .. 0x33 -> the zero words after the table (slot 0); the port only set the eyelid mode
	sel[83] = 11
	sel[0] = 3
	fc = FaceCtl.new(vm, sel)
	fc.expression(f, 0x30, true)
	check(m.s32(f + FaceCtl.LAYERS + 4) == 11, "expression 0x30: eyelid mode 1 and slot 83")
	fc.expression(f, 0x32, true)
	check(m.s32(f + FaceCtl.LAYERS + 4) == 3, "expression 0x32: slot 0 (the table's zero tail)")


## Commands 1003 and 1026 through sc3_cmd_exec (regression: no code ran them, though the notes called 1003 ported: no script ever
## changed a face).
func _commands() -> void:
	var b := BoutHarness.new_bout()
	var m := b.m
	var vm := b.vm
	var f := MotionVM.P1
	var sel := []
	for k in 128:
		sel.append(k % 22)
	var fc := FaceCtl.new(vm, sel)
	vm.faces_of[f] = fc
	m.w32(f + MotionVM.F_CUR, MotionVM.ch(f, 0))
	m.w32(f + 0x3d90, 1)
	m.w32(f + 0x4388, 5)
	fc.setup(f)
	vm.ready = func(_who: int) -> bool: return true
	MotionCmd.exec(vm, f, 2, PackedInt32Array([1003, 6]))
	check(m.s32(f + 0x4634) == FaceCtl.EXPRESSION[6] and m.s32(f + 0x4654) == 6, "1003: expression 6 by command (slot %d)" % m.s32(f + 0x4634))
	fc.update(f)
	check(m.s32(f + 0x4634) == FaceCtl.EXPRESSION[6], "... the state's expression leaves it")
	vm.ready = func(_who: int) -> bool: return false
	MotionCmd.exec(vm, f, 2, PackedInt32Array([1003, 5]))
	check(m.s32(f + 0x4654) == 6, "a fighter that is not ready: nothing")
	MotionCmd.exec(vm, f, 3, PackedInt32Array([1026, 3, 14745]))
	check(m.s32(f + 0x4660) == FaceCtl.EXPRESSION[3] and is_equal_approx(m.f32(f + 0x4664), EeMem.half(14745)),
			"1026: expression 3 over the face by %f (slot %d, %f)" % [EeMem.half(14745), m.s32(f + 0x4660), m.f32(f + 0x4664)])
	fc.update(f)
	var over: Dictionary = fc.layers(f)[4]
	check(over.mask != 0, "... layer 4 has slots")
	MotionCmd.exec(vm, f, 3, PackedInt32Array([1026, 3, 0]))
	fc.update(f)
	check(fc.layers(f)[4].mask == 0, "1026 with 0: the overlay is off")
	b.dispose()


func _real() -> void:
	var path := "res://assets/fighter_0008.glb"
	if not ResourceLoader.exists(path):
		print("fighter check skipped (no %s)" % path)
		return
	var s := (load(path) as PackedScene).instantiate()
	var root: Node = s if s.has_meta("extras") else s.find_child("fighter", true, false)
	var eyes: Array = root.get_meta("extras", {}).get("sc3_face", [])
	var names := []
	for e in eyes:
		if e.get("eye", false):
			names.append([e.bone, e.parent])
	check(eyes.size() == 26, "0008: 26 face bones (%d)" % eyes.size())
	check(names == [["eye_r", "atama"], ["eye_l", "atama"]], "0008: the eye objects of bones 62 / 70 (%s)" % [names])
	var sk := s.find_child("*", true, false) as Skeleton3D
	if sk == null:
		for n in s.find_children("*", "Skeleton3D", true, false):
			sk = n
	var ey := FacePose.new(sk, eyes)
	check(ey.eyes.size() == 2 and ey.bones.size() == 24, "0008: the eye and face bones found in the skeleton")
	var fp: Dictionary = root.get_meta("extras", {}).get("sc3_face_poses", {})
	check(fp.get("poses", []).size() == 22 and fp.get("selector", []).size() == 128, "0008: 22 expression poses and the selector")
	s.free()


const EYE_SLOTS := [64, 72]                 # eye_r / eye_l (bones 62 / 70)
const HEAD_SLOT := 5                        # atama (bone 3), the eyes' parent


static func _mat(a: PackedByteArray, slot: int) -> Transform3D:
	var o := 0x40 * slot
	var r := func(i: int) -> Vector3: return Vector3(a.decode_float(o + 16 * i), a.decode_float(o + 16 * i + 4), a.decode_float(o + 16 * i + 8))
	return Transform3D(Basis(r.call(0), r.call(1), r.call(2)), r.call(3))


static func _local(parent: Transform3D, slot: Transform3D) -> Array:
	var l := parent.affine_inverse() * slot
	var sc := l.basis.get_scale()
	return [l.basis.orthonormalized().get_rotation_quaternion(), l.origin, sc]


func _capture() -> void:
	var path := OS.get_environment("SC3_EYES_CAPTURE")
	var glbs := OS.get_environment("SC3_EYES_GLB").split(",", false)
	if path == "" or glbs.size() < 2:
		print("eye capture check skipped (SC3_EYES_CAPTURE / SC3_EYES_GLB not set)")
		return
	var verbose := OS.get_environment("SC3_EYES_VERBOSE").to_int()
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var errs := {"rot": [], "pos": [], "rot_off": []}
	for k in 2:
		var scene := FighterPose.load_glb(glbs[k])
		var ex := {}
		for n in [scene] + scene.find_children("*", "", true, false):
			if (n.get_meta("extras", {}) as Dictionary).has("sc3_face"):
				ex = n.get_meta("extras")
		scene.free()
		var recs := []
		for r in ex.get("sc3_face", []):
			if r.get("eye", false):
				recs.append(r)
		var sk := Skeleton3D.new()
		root.add_child(sk)
		sk.add_bone("atama")
		for r in recs:
			var b := sk.get_bone_count()
			sk.add_bone(String(r.bone))
			sk.set_bone_parent(b, 0)
		var fp := FacePose.new(sk, recs)
		fp.poses = ex.get("sc3_face_poses", {}).get("poses", [])
		for i in range(1, frames.size()):
			var fa: Dictionary = frames[i - 1]
			var fb: Dictionary = frames[i]
			if int(fb.c) != int(fa.c) + 1 or not fb.ok or not fa.ok:
				continue
			var a := String(fa.f[k].arr).hex_decode()
			var b := String(fb.f[k].arr).hex_decode()
			var ctx := String(fb.f[k].ctx).hex_decode()
			var fl := String(fb.f[k].fl).hex_decode()
			var mir := String(fb.f[k].mir).hex_decode()
			var head := _mat(b, HEAD_SLOT)
			sk.set_bone_pose(0, head)
			fp.prev.clear()
			for e in 2:
				var l := _local(_mat(a, HEAD_SLOT), _mat(a, EYE_SLOTS[e]))
				fp.prev[1 + e] = l
			var layers := []
			for L in 5:
				var o := 0xef0 - 0xc50 + 0x80 * L
				var w := PackedFloat32Array()
				for sl in 26:
					w.append(ctx.decode_float(o + 0x18 + 4 * sl))
				layers.append({pose = ctx.decode_s32(o + 4), mask = ctx.decode_u32(o + 0x10) & ((1 << 26) - 1), weights = w})
			var smooth := PackedFloat32Array()
			for sl in 26:
				smooth.append(ctx.decode_float(0xe58 - 0xc50 + 4 * sl))
			var tgt := Vector3(ctx.decode_float(0xee0 - 0xc50), ctx.decode_float(0xee4 - 0xc50), ctx.decode_float(0xee8 - 0xc50))
			var on := fl[0x70 + 0x18] != 0
			var mirror := mir.decode_u32(0x2c) != 0
			fp.apply(sk, Transform3D.IDENTITY, tgt, on, mirror, layers, smooth)
			for e in 2:
				var mine := head * sk.get_bone_pose(1 + e)
				var game := _mat(b, EYE_SLOTS[e])
				var dr := maxf((mine.basis.x - game.basis.x).length(), maxf((mine.basis.y - game.basis.y).length(), (mine.basis.z - game.basis.z).length()))
				var dp := (mine.origin - game.origin).length()
				(errs.rot as Array).append(dr)
				(errs.pos as Array).append(dp)
				if not on:
					(errs.rot_off as Array).append(dr)
				if dr > 0.02 and verbose > 0:
					verbose -= 1
					print("eyes frame %d P%d eye %d: rotation off %.4f, position off %.5f (on %s, mirror %s, target %s)" % [int(fb.c), k + 1, e, dr, dp, on, mirror, tgt])
		sk.free()
	for key in errs:
		var e: Array = errs[key]
		if e.is_empty():
			continue
		e.sort()
		print("  eyes %s error median %.5f p90 %.5f max %.5f (%d)" % [key, e[e.size() / 2], e[e.size() * 9 / 10], e[-1], e.size()])
	check(not (errs.rot as Array).is_empty(), "eye capture frames")
	# FUN_001d1cb0 + FUN_001cbb98 against eyes_attract1.json (2026-10-19, costumes 0021 / 0044): rotation median and p90 0
	var rot: Array = errs.rot
	check(rot[rot.size() / 2] < 1e-4 and rot[rot.size() * 9 / 10] < 1e-3, "eye rotations as the game's")
