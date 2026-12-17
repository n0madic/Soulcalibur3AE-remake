extends SceneTree
## Tests of remake/engine/hand_pose.gd (the fingers: FUN_001e7d18 / FUN_001e7e78 / FUN_001e7ff8 / FUN_001c8b20,
## docs/formats/animation.md 2.5).
##
##   godot --headless --path remake --script res://tests/test_hand_pose.gd
##
## Always: synthetic clips and shapes on the motion VM's memory: the shape table picks the clips, the clocks wrap, the ease
## weights decay, the stored frames interpolate (hinges within half a turn), the left hand mirrors, shape -1 stops an entry.
## With res://assets/hands_0002.glb: 164 clips and the tables; with fighter_0008.glb its 30 finger bones.

var failures := 0


func _init() -> void:
	_synthetic()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A clip of `rows` stored frames (25 shorts each): finger k's hinges at shorts 5k + 3 / 5k + 4.
static func _clip(frames: int, flags: int, hinges: Array) -> Dictionary:
	var b := PackedByteArray()
	b.resize(50 * hinges.size())
	for r in hinges.size():
		for k in 5:
			b.encode_s16(50 * r + 10 * k + 6, int(hinges[r]))
			b.encode_s16(50 * r + 10 * k + 8, int(hinges[r]))
	return {"frames": frames, "flags": flags, "shorts": Marshalls.raw_to_base64(b)}


func _synthetic() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	var vm := MotionVM.new(m)
	var f := MotionVM.P1
	m.w16(f + 0x2322, 1)
	var table := []
	table.resize(72)
	table.fill(0)
	table[1] = 1                                            # shape 0: left clip 0, right clip 1
	var extras := {"clips": [_clip(2, 0x10404, [0x1000]), _clip(3, 0, [0, 0x4000, 0x8000])], "shapes": {"1": table}}
	var hp := HandPose.new(vm, extras)
	hp.setup(f)
	check(m.s16(f + HandPose.RECORDS + 4) == 0 and m.s16(f + HandPose.RECORDS + HandPose.HAND + 4) == 1,
		"shape 0: left clip 0, right clip 1 (resource 1)")
	check(m.s16(f + HandPose.RECORDS + HandPose.ENTRY + 4) == -1, "the second entries are off")
	var pr := f + HandPose.PLAYERS                            # hand 1's first player (group 0)
	hp.update(f)
	check(m.u64(pr + 0x10) == 0x7fff and is_equal_approx(m.f32(pr + 0x18), 1.0) and m.s32(pr + 4) == 1,
		"the right hand's player: clip 1, 15 slots at weight 1")
	check(m.f32(f + HandPose.EASE + 4 * 0x20) == 0.0, "no ease before the 10th run frame")
	m.w32(f + 0x4384, 20)
	hp.set_shape(f, 1, 0, 0, 1.0)
	hp.update(f)
	check(is_equal_approx(m.f32(f + HandPose.EASE + 4 * 0x20), 0.9), "a change eases from 1, 0.9 times less a frame")
	hp.update(f)
	hp.update(f)
	check(is_equal_approx(m.f32(f + HandPose.RECORDS + HandPose.HAND + 8), 0.0), "the clock wraps at the clip's 3 frames")
	var s := hp.sample(1, 0.5)
	check(s.size() == 15 and (s[1] as Quaternion).is_equal_approx(Quaternion(0, 0, sin(PI * 0.125), cos(PI * 0.125))),
		"half way between hinges 0 and 1/4 turn: 1/8 turn about +Z")
	check(HandPose._hinge(0x7000, -0x7000, 0.5).is_equal_approx(Quaternion(0, 0, 1, 0)), "hinges interpolate within half a turn")
	var s0 := hp.sample(0, 5.0)
	check((s0[1] as Quaternion).is_equal_approx(Quaternion(0, 0, sin(PI * 0x1000 / 65536.0), cos(PI * 0x1000 / 65536.0))),
		"a half-rate clip of one stored frame holds it")
	# the skeleton: te_r / te_l with their 15 finger bones; the left hand's rotations mirrored (x and z negated)
	var sk := Skeleton3D.new()
	var bones := {}
	for side in ["r", "l"]:
		var te := sk.get_bone_count()
		sk.add_bone("te_" + side)
		for k in 15:
			var b := sk.get_bone_count()
			sk.add_bone("f%d_%s" % [k, side])
			sk.set_bone_parent(b, te if k % 3 == 0 else b - 1)
			bones[HandPose.FINGER_FIRST + k + (0 if side == "r" else 15)] = b
	hp.update(f)                                           # the right hand's clock at 1: hinges a quarter turn
	hp.apply(f, sk, Transform3D.IDENTITY, bones)
	var r1 := sk.get_bone_pose_rotation(bones[31])
	var l1 := sk.get_bone_pose_rotation(bones[46])
	var lq: Quaternion = hp.sample(0, 0.0)[1]
	check(r1.is_equal_approx(hp.sample(1, 1.0)[1]) and l1.is_equal_approx(Quaternion(-lq.x, lq.y, -lq.z, lq.w)),
		"the right hand as sampled, the left mirrored (%s / %s)" % [r1, l1])
	hp.set_shape(f, 0, 0, -1, 0.0)
	check(m.u64(f + HandPose.PLAYERS + HandPose.GROUP + 0x10) == 0, "shape -1 stops the entry")
	sk.free()


func _real() -> void:
	var path := "res://assets/hands_0002.glb"
	if not ResourceLoader.exists(path):
		print("hand check skipped (no %s)" % path)
		return
	var s := (load(path) as PackedScene).instantiate()
	var root: Node = s if s.has_meta("extras") else s.find_child("hands", true, false)
	var hx: Dictionary = root.get_meta("extras", {}).get("sc3_hands", {}) if root else {}
	check(hx.get("clips", []).size() == 164, "164 hand clips")
	var t1: Array = hx.get("shapes", {}).get("1", [])
	check(t1.size() == 72 and int(t1[0]) == 33 and int(t1[1]) == 32, "Mitsurugi (1): shape 0 = clips 33 / 32")
	s.free()
	var fp := "res://assets/fighter_0008.glb"
	if ResourceLoader.exists(fp):
		var fs := (load(fp) as PackedScene).instantiate()
		var fr: Node = fs if fs.has_meta("extras") else fs.find_child("fighter", true, false)
		var fingers: Array = fr.get_meta("extras", {}).get("sc3_fingers", []) if fr else []
		check(fingers.size() == 30 and fingers[0] == "oya3_r" and fingers[15] == "oya3_l", "0008: the finger bones 30..59")
		fs.free()
