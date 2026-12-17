extends SceneTree
## Tests of remake/engine/helper_bones.gd (FUN_001d0980, docs/formats/model.md 5.3): the Euler and quaternion helpers, each
## rule kind on a made-up skeleton, apply() overriding a baked helper pose, the converted fighters' rules (res://assets, when
## converted with extras.sc3_helpers), and with SC3_HELPER_STATES (tools/state_capture.py extract json files, comma-separated)
## every helper of the states' fighters rebuilt from the state's own matrix arrays equals the game's matrix.
##
##   godot --headless --path remake --script res://tests/test_helper_bones.gd

const TOL := 1e-4                       # the states: rotation axes / position (m); the game's float32 lands within 6e-6

var failures := 0


func _init() -> void:
	_maths()
	_kinds()
	_apply_overrides()
	_assets()
	_states()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _close(a: Basis, b: Basis, eps := 1e-5) -> bool:
	return (a.x - b.x).length() < eps and (a.y - b.y).length() < eps and (a.z - b.z).length() < eps


func _maths() -> void:
	var v := Vector3(0.05, -0.12, 0.3)
	check(HelperBones.dec(HelperBones.eul(v)).is_equal_approx(v), "dec inverts eul")
	check(_close(HelperBones.eul(Vector3(0.1, 0, 0)), Basis(Vector3.RIGHT, 0.1 * TAU)), "eul x is a turn about +X")
	check(_close(HelperBones.eul(Vector3(0, 0, 0.2)), Basis(Vector3.BACK, 0.2 * TAU)), "eul z is a turn about +Z")
	var r := HelperBones.eul(Vector3(0.0, 0.25, 0.0))              # the gimbal branch
	check(absf(HelperBones.dec(r).y - 0.25) < 1e-6, "dec's gimbal branch keeps y")
	check(absf(HelperBones.x_angle(HelperBones.eul(Vector3(0.07, 0.02, 0.03))) - 0.07) < 1e-6, "x_angle reads the x angle")
	var q := HelperBones.basis_quat(HelperBones.eul(v))
	check(q.w >= 0.0 and _close(HelperBones.quat_basis(q), HelperBones.eul(v)), "basis_quat round trip, w >= 0")
	check(HelperBones.slerp_identity(q, 0.0).is_equal_approx(Vector4(0, 0, 0, 1)) and HelperBones.slerp_identity(q, 1.0).is_equal_approx(q),
			"slerp from the identity: 0 and 1")
	var half := HelperBones.quat_basis(HelperBones.slerp_identity(HelperBones.basis_quat(Basis(Vector3.UP, 0.8)), 0.5))
	check(_close(half, Basis(Vector3.UP, 0.4)), "slerp 0.5 halves the angle")
	var raw := HelperBones.quat_basis(Vector4(0, 0, 0, 2), false)    # the engine's raw formula keeps the norm's effect
	check(_close(raw, Basis.IDENTITY), "an unnormalised (0, 0, 0, w) is still the identity")


## A skeleton of `names` (each [name, parent index]) at identity rests; returns it.
static func _skeleton(names: Array) -> Skeleton3D:
	var sk := Skeleton3D.new()
	for n in names:
		sk.add_bone(n[0])
	for i in names.size():
		sk.set_bone_parent(i, int(names[i][1]))
		sk.set_bone_rest(i, Transform3D(Basis.IDENTITY, Vector3(0.1 * i, 0, 0)))
		sk.set_bone_pose_position(i, Vector3(0.1 * i, 0, 0))
	return sk


static func _desc(rules: Array) -> Dictionary:
	var rest := {}
	for r in rules:
		for key in ["bone", "parent", "driver", "ref_a", "ref_b"]:
			if r.get(key) is String and not rest.has(r[key]):
				rest[r[key]] = {e = [0.0, 0.0, 0.0, 1.0], parent = null}
	return {rules = rules, rest = rest}


func _rule(bone: String, parent: String, kind: int, driver: String, ref_a: Variant, ref_b: Variant, wt: Vector3, q := Vector3.ZERO) -> Dictionary:
	return {bone = bone, parent = parent, kind = kind, driver = driver, ref_a = ref_a, ref_b = ref_b, wt = [wt.x, wt.y, wt.z],
			q = [q.x, q.y, q.z], t = [0.0, 0.0, 0.0]}


func _kinds() -> void:
	var w := {}                                     # filled in place: a lambda keeps the dictionary it was made with
	var world := func(nm: String) -> Transform3D: return w.get(nm, Transform3D.IDENTITY)
	# kind 4 hiji__ROT_ude__Z50: half of the driver's z angle (axis 2)
	var hb := HelperBones.new(_desc([_rule("hiji", "ude", 4, "te", null, 2, Vector3(0.5, 0, 0))]))
	w.clear()
	w.merge({ude = Transform3D.IDENTITY, te = Transform3D(HelperBones.eul(Vector3(0.04, 0.0, 0.2)), Vector3(1, 0, 0))})
	check(_close(hb.evaluate(hb.rules[0], world).basis, HelperBones.eul(Vector3(0, 0, 0.1))), "kind 4: half the hinge angle alone")
	# kind 5 PROT_X0 cancels the parent's twist, PROT_X50 keeps half of it
	for share in [0.0, 0.5]:
		hb = HelperBones.new(_desc([_rule("rt", "kata", 5, "kata", null, null, Vector3(share, 0, 0))]))
		w.clear()
		w.merge({kata = Transform3D(Basis(Vector3.RIGHT, 0.3 * TAU), Vector3.ZERO)})
		var m := hb.evaluate(hb.rules[0], world)
		check(_close(m.basis, Basis(Vector3.RIGHT, share * 0.3 * TAU)), "kind 5 X%d: %d%% of the twist kept" % [share * 100, share * 100])
	# kind 8: 40 % of the driver's rotation measured against ref_b
	hb = HelperBones.new(_desc([_rule("waki", "mune", 8, "kata", null, "mune", Vector3(0.4, 0, 0))]))
	w.clear()
	w.merge({mune = Transform3D.IDENTITY, kata = Transform3D(Basis(Vector3.UP, 1.0), Vector3.ZERO)})
	check(_close(hb.evaluate(hb.rules[0], world).basis, Basis(Vector3.UP, 0.4)), "kind 8: 40% of the driver's turn")
	# kind 9 X0: as 8, the twist about X replaced by 0 x ref_a's
	hb = HelperBones.new(_desc([_rule("shiri", "koshi", 9, "momo", "momo", "koshi", Vector3(0.5, 0, 0))]))
	w.clear()
	w.merge({koshi = Transform3D.IDENTITY, momo = Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3.ZERO)})
	check(_close(hb.evaluate(hb.rules[0], world).basis, Basis.IDENTITY), "kind 9 X0: a twist alone leaves nothing")
	# kind 7: +X aims at the driver's point q
	hb = HelperBones.new(_desc([_rule("sakotsu_rt", "mune", 7, "kata", null, "sakotsu", Vector3(0, 0, 0), Vector3(0.2, 0, 0))]))
	w.clear()
	w.merge({mune = Transform3D.IDENTITY, kata = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)), sakotsu = Transform3D.IDENTITY})
	var aim := hb.evaluate(hb.rules[0], world)
	var dir := (Vector3(0.2, 1, 0) - aim.origin).normalized()
	check(aim.basis.x.normalized().is_equal_approx(dir), "kind 7: +X at the target (%s vs %s)" % [aim.basis.x, dir])


## Regression (2026-11-28): the helpers were the clips' baked keys, and the common packs' (a5/0000, a5/0003) were baked on
## Mitsurugi's skeleton for every fighter; apply() sets every helper from the skeleton's own pose whatever the clip left.
func _apply_overrides() -> void:
	var sk := _skeleton([["koshi", -1], ["momo", 0], ["hiza", 1], ["knee", 1]])
	var hb := HelperBones.new(_desc([_rule("knee", "momo", 4, "hiza", null, 2, Vector3(0.5, 0, 0))]), sk)
	sk.set_bone_pose_rotation(2, Quaternion(Vector3.BACK, 0.4 * TAU))
	sk.set_bone_pose_rotation(3, Quaternion(Vector3.UP, 1.3))           # a baked key of another skeleton
	hb.apply()
	check(Basis(sk.get_bone_pose_rotation(3)).is_equal_approx(Basis(Vector3.BACK, 0.2 * TAU)), "apply: the knee helper from the hinge")
	check(sk.get_bone_pose_position(3).is_equal_approx(Vector3.ZERO), "apply: the bone-table translation (t)")
	sk.free()
	check(HelperBones.of({}, null) == null, "no rules: no helpers")


func _assets() -> void:
	var path := "res://assets/fighter_0008.glb"
	if not ResourceLoader.exists(path):
		print("SKIP: no %s" % path)
		return
	var node := (load(path) as PackedScene).instantiate()
	var froot: Node = node if node.has_meta("extras") else node.find_child("fighter", true, false)
	var ex: Dictionary = froot.get_meta("extras", {})
	if not ex.has("sc3_helpers"):
		print("SKIP: %s has no extras.sc3_helpers (convert it again)" % path)
		node.free()
		return
	var sk := node.find_child("Skeleton3D", true, false) as Skeleton3D
	var hb := HelperBones.of(ex, sk)
	check(hb != null and hb.rules.size() == 28, "Mitsurugi's 28 helper rules")
	var missing := []
	for r in hb.rules:
		var b := sk.find_bone(String(r.bone))
		if b < 0:
			missing.append(r.bone)
		elif not sk.get_bone_rest(b).origin.is_equal_approx(HelperBones._v3(r.t)) and int(r.kind) != HelperBones.KIND_PROT:
			missing.append("%s at %s, t %s" % [r.bone, sk.get_bone_rest(b).origin, r.t])
	check(missing.is_empty(), "every helper is a skeleton bone at its bone-table translation: %s" % [missing])
	hb.apply()
	node.free()


static func _mat(raw: PackedByteArray, o: int) -> Transform3D:
	var r := func(i: int) -> Vector3: return Vector3(raw.decode_float(o + 16 * i), raw.decode_float(o + 16 * i + 4), raw.decode_float(o + 16 * i + 8))
	return Transform3D(Basis(r.call(0), r.call(1), r.call(2)), r.call(3))


## Every helper of the states' fighters on each of their three matrix arrays, rebuilt from the array's other bones [C state:
## 3,624 helpers of the 33 states, kinds 4 / 5 / 7 / 8 / 9 within 6e-6, 2026-11-28].
func _states() -> void:
	var env := OS.get_environment("SC3_HELPER_STATES")
	if env == "":
		print("SKIP: SC3_HELPER_STATES not set")
		return
	var n := 0
	var worst := 0.0
	for path in env.split(","):
		var st: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not st is Dictionary:
			check(false, "%s: not an extract" % path)
			continue
		for f: Dictionary in st.fighters:
			var fpath := "res://assets/fighter_%04d.glb" % Roster.char_slot(int(f.id), int(f.k))
			if not ResourceLoader.exists(fpath):
				check(false, "%s: no %s" % [path.get_file(), fpath])
				continue
			var node := (load(fpath) as PackedScene).instantiate()
			var froot: Node = node if node.has_meta("extras") else node.find_child("fighter", true, false)
			var ex: Dictionary = froot.get_meta("extras", {})
			node.free()
			if not ex.has("sc3_helpers"):
				check(false, "%s has no extras.sc3_helpers" % fpath)
				continue
			var hb := HelperBones.new(ex.sc3_helpers)
			var at := {}
			var names: Array = ex.get("sc3_bone_index", [])
			for k in names.size():
				if names[k] != null:
					at[String(names[k])] = k + 2
			for i in (f.matrices as Array).size():
				var raw := Marshalls.base64_to_raw(f.matrices[i])
				var world := func(nm: String) -> Transform3D: return _mat(raw, 0x40 * int(at[nm])) if at.has(nm) else Transform3D.IDENTITY
				for r: Dictionary in hb.rules:
					var game: Transform3D = world.call(String(r.bone))
					if not at.has(String(r.bone)) or is_zero_approx(game.basis.determinant()):
						continue
					var mine := hb.evaluate(r, world)
					var dr := maxf((mine.basis.x - game.basis.x).length(), maxf((mine.basis.y - game.basis.y).length(), (mine.basis.z - game.basis.z).length()))
					var dp := (mine.origin - game.origin).length()
					worst = maxf(worst, maxf(dr, dp))
					n += 1
					if dr > TOL or dp > TOL:
						check(false, "%s P%d %s array %d: rotation %.6f, position %.6f off" % [path.get_file(), int(f.slot_id), r.bone, i, dr, dp])
	print("helpers: %d compared, worst %.7f" % [n, worst])
	check(n > 0, "the states hold helpers")
