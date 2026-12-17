extends SceneTree
## Tests of remake/engine/weapon_mech.gd (the weapon mechanisms: FUN_001d21e8 / FUN_001d23e0 / FUN_001d2698 / FUN_001d2a08 /
## FUN_001d2df0 and the switch FUN_001e69d8, docs/formats/model.md 5.8).
##
##   godot --headless --path remake --script res://tests/test_weapon_mech.gd
##
## Always: a synthetic skeleton with one bone of each kind: the lid blinks (shut on frame 8 of every 300), the spin modes
## (accelerate, ease, coast to a stop at the full turn), the scissor modes (snip, open, stop at a quarter), the switch by the
## values 35..38, the stare turns toward the opponent within its limit.  With res://assets/fighter_0032.glb (Voldo, weapon
## 0400): its sc3_mech holds two spins and four scissors, grouped by the joints buki_1 / buki_2.

const DT := 0.01668335

var failures := 0


func _process(_delta: float) -> bool:      # skeletons update their global poses only inside the tree
	_switch_and_modes()
	_stare()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
	return true


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _vm() -> MotionVM:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x399500), 0x100)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	m.wf(MotionVM.g(WeaponMech.MECH_DT), DT)
	return MotionVM.new(m)


static func _rec(bone: String, kind: int, parent: String, a := 0.0, b := 0.0, side := -1) -> Dictionary:
	return {"bone": bone, "kind": kind, "parent": parent, "rot": [0.0, 0.0, 0.0, 1.0], "t": [0.1, 0.0, 0.0], "a": a, "b": b,
			"side": side, "direct": false}


func _skeleton(names: Array) -> Skeleton3D:
	var sk := Skeleton3D.new()
	root.add_child(sk)
	sk.add_bone("buki_1")
	for n in names:
		var i := sk.get_bone_count()
		sk.add_bone(n)
		sk.set_bone_parent(i, 0)
	return sk


func _switch_and_modes() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	var sk := _skeleton(["lid", "spin", "cut", "fixed"])
	var wm := WeaponMech.new(vm, sk, [_rec("lid", 16, "buki_1", 0.05), _rec("spin", 19, "buki_1", 0.0, 0.0, 0),
			_rec("cut", 20, "buki_1", 0.0556, 0.0, 0), _rec("fixed", 15, "buki_1")])
	check(wm.objs.size() == 4, "four mechanism objects")
	var lid: Dictionary = wm.objs[0]
	var spin: Dictionary = wm.objs[1]
	var cut: Dictionary = wm.objs[2]
	# the lid: frame 1 almost open, frame 8 shut, frame 16 and later open (0.05 turns about y)
	var angles := []
	for k in 20:
		wm.update(f, sk, Transform3D.IDENTITY, Vector3.ZERO)
		angles.append(sk.get_bone_pose_rotation(1).get_angle() / TAU)
	check(absf(angles[7]) < 1e-6 and absf(angles[15] - 0.05) < 1e-5 and absf(angles[19] - 0.05) < 1e-5,
		"the lid shuts on frame 8 and stays open from frame 16 (%s)" % [angles.slice(6, 9)])
	check(sk.get_bone_pose_position(4).is_equal_approx(Vector3(0.1, 0, 0)) and sk.get_bone_pose_rotation(4).is_equal_approx(Quaternion.IDENTITY),
		"kind 15 at its rest")
	for k in 280:
		wm.update(f, sk, Transform3D.IDENTITY, Vector3.ZERO)
	check(lid.count == -1, "the lid's counter restarts after frame 299 (%d)" % lid.count)
	# the switch: values 37 = 2 (spin fast), 35 = 1 (snip)
	vm.m.w16(f + MotionVM.F_VALUES + 2 * 37, 2)
	vm.m.w16(f + MotionVM.F_VALUES + 2 * 35, 1)
	wm.switch(f)
	check(spin.mode == 2 and cut.mode == 1, "values 37 / 35 switch the spin and the scissor of joint 21")
	vm.m.w16(f + MotionVM.F_VALUES + 2 * 35, 7)
	wm.switch(f)
	check(cut.mode == 1, "a scissor value outside 1..4 leaves the mode")
	for k in 12:
		wm.update(f, sk, Transform3D.IDENTITY, Vector3.ZERO)
	check(is_equal_approx(spin.speed, EeMem.f(DT * WeaponMech.SPIN_FAST[0])), "mode 2 accelerates to 3.846 dt in 10 frames (%f)" % spin.speed)
	check(is_equal_approx(cut.phase, EeMem.f(12.0 * EeMem.f(DT * WeaponMech.CUT_RATE))) or absf(cut.phase - 12.0 * DT * WeaponMech.CUT_RATE) < 1e-5,
		"the scissor's phase runs 10/19 dt a frame")
	var want := sin(cut.phase * TAU) * 0.0556 * WeaponMech.CUT_OPEN
	check(absf(sk.get_bone_pose_rotation(3).get_angle() / TAU - absf(want)) < 1e-5, "the scissor turns sin(p) x 0.0556 x 0.6 turns")
	# coast: mode 0 keeps the speed until the full turn comes within 10.64 v, then brakes and stops at angle 0
	vm.m.w16(f + MotionVM.F_VALUES + 2 * 37, 0)
	wm.switch(f)
	var stopped := false
	for k in 400:
		wm.update(f, sk, Transform3D.IDENTITY, Vector3.ZERO)
		if spin.mode == 0 and spin.speed == 0.0:
			stopped = true
			break
	check(stopped and spin.angle == 0.0, "the spin coasts and stops at the full turn (mode %d, a %f)" % [spin.mode, spin.angle])
	# scissor mode 4: runs to a quarter and stops
	cut.mode = 4
	for k in 200:
		wm.update(f, sk, Transform3D.IDENTITY, Vector3.ZERO)
	check(cut.mode == 0 and (cut.phase == 0.25 or cut.phase == 0.75), "mode 4 stops the scissor at 0.25 / 0.75 (%f)" % cut.phase)
	check(WeaponMech._wrap(1.25) == 0.25 and is_equal_approx(WeaponMech._wrap(-0.25), 0.75), "FUN_0012f688 wraps into [0, 1)")
	sk.free()


## The stare (fighting, phase 2): the bone's x axis turns toward the opponent's slot 2, by at most 0.8 x min(a, b) turns.
func _stare() -> void:
	var vm := _vm()
	var f := MotionVM.P1
	vm.m.w16(MotionVM.g(MotionVM.G_MODE), 1)
	vm.m.w32(MotionVM.g(MotionVM.G_PHASE), 2)
	var sk := _skeleton(["eye"])
	var wm := WeaponMech.new(vm, sk, [_rec("eye", 17, "buki_1", 0.0833, 0.0833)])
	wm.update(f, sk, Transform3D.IDENTITY, Vector3(1.1, 0.0, 0.05))     # nearly ahead: turned fully onto it
	var x := sk.get_bone_global_pose(1).basis.x
	check(x.normalized().is_equal_approx(Vector3(1.0, 0.0, 0.05).normalized()), "the eye looks at a target within its limit (%s)" % x)
	wm.update(f, sk, Transform3D.IDENTITY, Vector3(0.1, 0.0, 3.0))      # to the side: limited to 0.8 x 0.0833 turns
	x = sk.get_bone_global_pose(1).basis.x
	check(absf(acos(clampf(x.normalized().x, -1.0, 1.0)) / TAU - 0.0833 * 0.79999995) < 1e-4, "the stare's limit (%f)" % (acos(x.normalized().x) / TAU))
	vm.m.w16(MotionVM.g(MotionVM.G_MODE), 2)
	wm.update(f, sk, Transform3D.IDENTITY, Vector3(0.1, 0.0, 3.0))
	check(sk.get_bone_pose_rotation(1).is_equal_approx(Quaternion.IDENTITY), "no stare outside mode 1")
	sk.free()


func _real() -> void:
	var path := "res://assets/fighter_0032.glb"
	if not ResourceLoader.exists(path):
		print("weapon mechanism check skipped (no %s)" % path)
		return
	var s := (load(path) as PackedScene).instantiate()
	check(WeaponAttach.attach_default(s, path), "0032 takes its weapon (0400)")
	var fr: Node = s if (s.get_meta("extras", {}) as Dictionary).has("sc3_mech") else null
	if fr == null:
		for n in s.find_children("*", "", true, false):
			if (n.get_meta("extras", {}) as Dictionary).has("sc3_mech"):
				fr = n
	var mech: Array = fr.get_meta("extras", {}).get("sc3_mech", []) if fr else []
	var kinds := {}
	for r in mech:
		kinds[int(r.kind)] = int(kinds.get(int(r.kind), 0)) + 1
	check(kinds.get(19, 0) == 2 and kinds.get(20, 0) == 4, "0032: two spins, four scissors (%s)" % kinds)
	check(mech.all(func(r): return int(r.side) == (0 if String(r.bone).begins_with("HA1") else 1)), "grouped by buki_1 / buki_2")
	s.free()
