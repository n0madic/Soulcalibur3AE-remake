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
## With SC3_MECH_CAPTURE=<tools/mech_capture.py jsons, comma-separated>: every mechanism object of the captured bouts one tick at a
## time from the game's words of the tick before (state bit for bit, matrix within MATRIX_OFF / STARE_OFF); SC3_MECH_VERBOSE=N prints the first N
## differences.

const DT := 0.01668335
const MATRIX_OFF := 5e-6                   # a captured matrix's words: the EE's quaternion products cut their bits, Godot's round
const STARE_OFF := 3e-5                    # ... a stare's: its axis and angle lose more bits where the eye looks at the target or away
const EARLY_OFF := 1e-5                    # a mechanism further from its place under the parent was read before the pass
const CLASSES := {0x4b28a8: 15, 0x4b2888: 16, 0x4b2868: 17, 0x4b2848: 19, 0x4b2828: 20}   # an object's +0x18 -> the bone kind

var failures := 0


func _process(_delta: float) -> bool:      # skeletons update their global poses only inside the tree
	_switch_and_modes()
	_stare()
	_scaled()
	_cuts()
	_real()
	for p in OS.get_environment("SC3_MECH_CAPTURE").split(",", false):
		_capture(p)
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


## A weapon scaled by 1.05 (Voldo's): the pass runs without the scale, so the nested bones stand at their unscaled offsets, and it
## scales the axes of the block's first nine matrices again (regression: the offsets were scaled with the hand's bone, and the bones
## past the ninth drawn at the scale).
func _scaled() -> void:
	var scale := Vector3.ONE * 1.05
	var sk := _skeleton(["spin", "cut", "far"])
	sk.set_bone_parent(2, 1)
	sk.set_bone_parent(3, 1)
	sk.set_bone_pose_scale(0, scale)
	var wm := WeaponMech.new(_vm(), sk, [_rec("spin", 19, "buki_1", 0.0, 0.0, 0), _rec("cut", 20, "spin", 0.05, 0.0, 0),
			_rec("far", 20, "spin", 0.05, 0.0, 0).merged({"late": true})])
	wm.update(MotionVM.P1, sk, Transform3D.IDENTITY, Vector3.ZERO)
	for want in [[1, 0.1, scale], [2, 0.2, scale], [3, 0.2, Vector3.ONE]]:
		var t := sk.get_bone_global_pose(want[0])
		check(absf(t.origin.length() - want[1]) < 1e-6, "%s %.3f m from the hand's bone (%s)" % [sk.get_bone_name(want[0]), want[1], t.origin])
		check(t.basis.get_scale().is_equal_approx(want[2]), "%s at the scale %s (%s)" % [sk.get_bone_name(want[0]), want[2], t.basis.get_scale()])
	sk.free()


## One captured step of a braking spin (mech_attract2.json): the EE's FPU cuts the bits a rounding port gets wrong.
func _cuts() -> void:
	var sk := _skeleton(["spin"])
	var wm := WeaponMech.new(_vm(), sk, [_rec("spin", 19, "buki_1", 0.0, 0.0, 0)])
	var spin: Dictionary = wm.objs[0]
	spin.merge({angle = EeMem.f(0.43154072761536), speed = EeMem.f(0.06416672468185), mode = 4}, true)
	wm.update(MotionVM.P1, sk, Transform3D.IDENTITY, Vector3.ZERO)
	check(spin.speed == EeMem.f(0.06095838546753) and spin.angle == EeMem.f(0.49249911308289),
			"the speed and the angle of the game's step (%s, %s)" % [spin.speed, spin.angle])
	sk.free()


## A captured mechanism object (0x40 bytes) as a record of `WeaponMech`; `side` from the addresses the switch writes through.
static func _object(o: PackedByteArray, addr: int, fighter: Dictionary) -> Dictionary:
	var kind: int = CLASSES[o.decode_u32(0x18)]
	var side := -1
	for k in 2:
		if int(fighter.spins[k]) == addr:
			side = k
		for j in 8:
			if int(fighter.scissors[8 * k + j]) == addr:
				side = k
	var at := 0x34 if kind == 20 else 0x30
	return {"bone": "bone", "kind": kind, "parent": "buki_1", "rot": [o.decode_float(0x20), o.decode_float(0x24), o.decode_float(0x28),
			o.decode_float(0x2c)], "t": [o.decode_float(0), o.decode_float(4), o.decode_float(8)], "a": o.decode_float(at), "b": 0.0,
			"side": side, "direct": kind == 20 and o.decode_s16(0x3c) != 0,
			"late": o.decode_s16(0x10) - int(fighter.get("block", o.decode_s16(0x10))) >= WeaponAttach.SCALED_BONES}


## The words of the object's state: {field: value}.
static func _state(o: PackedByteArray) -> Dictionary:
	match CLASSES[o.decode_u32(0x18)]:
		16:
			return {count = o.decode_s32(0x34)}
		17:
			return {limit = o.decode_float(0x30), cos = o.decode_float(0x34)}
		19:
			return {angle = o.decode_float(0x30), speed = o.decode_float(0x34), mode = o.decode_s32(0x38)}
		20:
			return {phase = o.decode_float(0x30), open = o.decode_float(0x38), mode = o.decode_s16(0x3e)}
	return {}


static func _matrix(text: String) -> Transform3D:
	var b := Marshalls.base64_to_raw(text)
	var row := func(k: int) -> Vector3: return Vector3(b.decode_float(16 * k), b.decode_float(16 * k + 4), b.decode_float(16 * k + 8))
	return Transform3D(Basis(row.call(0), row.call(1), row.call(2)), row.call(3))


func _capture(path: String) -> void:
	var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not cap is Dictionary or not (cap as Dictionary).has("frames"):
		check(false, "%s: not a tools/mech_capture.py capture" % path)
		return
	var vm := _vm()
	var sk := _skeleton(["bone", "atama"])
	sk.set_bone_parent(2, -1)
	var shown := OS.get_environment("SC3_MECH_VERBOSE").to_int()
	var n := {}                                                     # kind -> [steps, states equal, matrices equal, moving]
	var worst := 0.0
	var modes := {}
	var early := 0                                                 # objects read before the tick's pass wrote them
	var late := 0                                                  # ... whose script value changed between its switch and the read
	for i in range(1, cap.frames.size()):
		var fr: Dictionary = cap.frames[i]
		var was: Dictionary = cap.frames[i - 1]
		if int(fr.counter) != int(was.counter) + 1 or int(fr.bout) != int(was.bout):
			continue
		vm.m.w16(MotionVM.g(MotionVM.G_MODE), int(fr.mode))
		vm.m.w16(MotionVM.g(0x419d1e), int(fr.game_mode))
		vm.m.w32(MotionVM.g(MotionVM.G_PHASE), int(fr.phase))
		vm.m.w32(MotionVM.g(0x419e38), int(fr.stare))
		vm.m.w32(MotionVM.g(WeaponMech.MECH_DT), int(fr.dt))
		var eye := Marshalls.base64_to_raw(fr.eye)
		for s in 2:
			var me: Dictionary = fr.fighters[s]
			if me.addrs != was.fighters[s].addrs:
				continue
			for j in me.addrs.size():
				var o := Marshalls.base64_to_raw(me.objects[j])
				var old := Marshalls.base64_to_raw(was.fighters[s].objects[j])
				var rec := _object(o, int(me.addrs[j]), me)
				var kind: int = rec.kind
				var wm := WeaponMech.new(vm, sk, [rec])
				var obj: Dictionary = wm.objs[0]
				obj.rest = Quaternion(rec.rot[0], rec.rot[1], rec.rot[2], rec.rot[3])
				obj.merge(_state(old), true)
				var place := _matrix(me.slots[j][1])                # the parent as drawn: the pass ran on it at scale 1
				var axes := place.basis.get_scale()
				sk.set_bone_pose_scale(0, axes)
				place.basis = place.basis * Basis.from_scale(Vector3.ONE / axes)
				sk.set_bone_pose_rotation(2, (place.basis.inverse() * _matrix(me.head).basis).get_rotation_quaternion())
				var game := _matrix(me.slots[j][0])
				if (place * obj.t).distance_to(game.origin) > EARLY_OFF:       # still the slot of three ticks ago
					early += 1
					continue
				var want := _state(o)
				var same := false
				for values in [me.values, was.fighters[s].values]:              # the second: --poke wrote after the tick's switch
					if values == was.fighters[s].values and values != me.values:
						late += 1
					obj.merge(_state(old), true)
					for k in 4:
						vm.m.w16(MotionVM.P1 + MotionVM.F_VALUES + 2 * (35 + k), int(values[k]))
					wm.switch(MotionVM.P1)
					for k in SwingSystem.SETTLE_PASSES if int(fr.counter) == 1 else 1:   # the round's reset request
						wm.update(MotionVM.P1, sk, place, _matrix(fr.fighters[1 - s].target).origin,
								Vector3(eye.decode_float(0), eye.decode_float(4), eye.decode_float(8)))
					same = want.keys().all(func(w: String) -> bool: return obj[w] == want[w])
					if same or me.values == was.fighters[s].values:
						break
				var got := place * sk.get_bone_global_pose(1)
				var off := 0.0
				for r in 3:
					off = maxf(off, (got.basis[r] - game.basis[r]).abs()[(got.basis[r] - game.basis[r]).abs().max_axis_index()])
				off = maxf(off, (got.origin - game.origin).length())
				var bound := (STARE_OFF if kind == 17 else MATRIX_OFF) + axes[axes.max_axis_index()] - axes[axes.min_axis_index()]
				var row: Array = n.get_or_add(kind, [0, 0, 0, 0])
				row[0] += 1
				row[1] += int(same)
				row[2] += int(off <= bound)
				row[3] += int(want != _state(old))
				worst = maxf(worst, off)
				if kind >= 19:
					modes[[kind, want.mode]] = int(modes.get([kind, want.mode], 0)) + 1
				if (not same or off > bound) and shown > 0:
					shown -= 1
					print("  counter %d P%d object %d kind %d values %s: was %s game %s port %s, matrix off %s" % [int(fr.counter), s + 1, j, kind,
							me.values, _state(old), want, want.keys().map(func(w: String) -> Variant: return obj[w]), off])
	print("%s: steps, equal states, equal matrices, state changes by kind %s; modes %s; worst matrix %s; read early %d, poked late %d" % [
			path.get_file(), n, modes, worst, early, late])
	check(not n.is_empty(), "%s: mechanisms in the capture" % path.get_file())
	for kind in n:
		check(n[kind][1] == n[kind][0] and n[kind][2] == n[kind][0], "%s: kind %d every step (%s)" % [path.get_file(), kind, n[kind]])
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
