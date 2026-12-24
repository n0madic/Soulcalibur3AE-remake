extends SceneTree
## HandIK (remake/engine/hand_ik.gd, FUN_001c5900): synthetic chains, and with SC3_IK_FIGHTER / SC3_IK_MOTIONS (res:// paths of a
## fighter whose weapon has one kind-1 bone and its motion pack) the hands reach the clip targets in the viewer's skeleton.

var failed := 0


var frames := 0


func _init() -> void:
	_synthetic()
	_straight()


func _process(_delta: float) -> bool:
	frames += 1
	if frames < 2:                      # the fighter and its AnimationPlayer must be inside the tree
		if frames == 1:
			_real_setup()
		return false
	_real()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)
	return true


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


func _synthetic() -> void:
	# shoulder at the origin, upper arm 0.3 along +x, forearm 0.25 along +x, the elbow's z axis as the bend plane normal
	var root := Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var mid := Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0))
	var end := Transform3D(Basis(Vector3.UP, 0.3), Vector3(0.55, 0, 0))
	var target := Vector3(0.3, 0.2, 0.0)
	var out := HandIK.solve(root, mid, end, target, 1.0, 0.25, 0.3)
	var r: Transform3D = out[0]
	var m: Transform3D = out[1]
	var e: Transform3D = out[2]
	check(e.origin.distance_to(target) < 1e-5, "the hand reaches a reachable target (%s)" % e.origin)
	check(absf(m.origin.distance_to(r.origin) - 0.3) < 1e-5 and absf(e.origin.distance_to(m.origin) - 0.25) < 1e-5, "segment lengths kept")
	check(r.origin == Vector3.ZERO and r.basis.x.dot((m.origin - r.origin).normalized()) > 0.99999, "the upper arm points at the elbow")
	check(e.basis.is_equal_approx(end.basis), "arms (flip 0): the hand keeps its world rotation")
	check(absf(m.origin.z) < 1e-6, "the elbow stays in the plane normal to the elbow's z axis")
	var far := HandIK.solve(root, mid, end, Vector3(2, 0.5, 0), 1.0, 0.25, 0.3)
	check(absf((far[2] as Transform3D).origin.length() - 0.55) < 1e-5, "out of reach: the arm stretches to 0.55 toward the target")
	var half := HandIK.solve(root, mid, end, target, 0.0, 0.25, 0.3)
	check((half[2] as Transform3D).origin.distance_to(end.origin) < 1e-5, "weight 0: the target is the hand itself")
	var leg := HandIK.solve(root, mid, end, target, 1.0, 0.25, 0.3, true)
	var keep := mid.affine_inverse() * end
	check(((leg[1] as Transform3D).affine_inverse() * (leg[2] as Transform3D)).basis.is_equal_approx(keep.basis), "flip: the end keeps its rotation under the mid")


## Regression: the chain's bend ran in doubles on the lengths between the posed joints.  The game takes the model's lengths and the
## EE's rounding, which a straight limb's root magnifies: a leg out of its foot's reach still bends by 244 um (shin 0.462 m,
## thigh 0.484 m) or 173 um (0.4032 / 0.4224), the knee's place on the captured frames (ai_exact6.json); the port had 119 and 0.
func _straight() -> void:
	for c: Array in [[0.46199998, 0.48400003, 244.1], [0.40319997, 0.4224, 172.6]]:
		var shin := HandIK.length(Vector3(c[0], 0, 0))
		var thigh := HandIK.length(Vector3(c[1], 0, 0))
		check(absf(shin - c[0]) < 1e-7 and absf(thigh - c[1]) < 1e-7, "the lengths of the bind translations (%.8f, %.8f)" % [shin, thigh])
		var hip := Transform3D(Basis(Vector3.BACK, -0.25 * TAU), Vector3.ZERO)
		var knee := Transform3D(hip.basis, Vector3(0, -c[1], 0))
		var ankle := Transform3D(hip.basis, Vector3(0, -c[0] - c[1], 0))
		var out := HandIK.solve(hip, knee, ankle, Vector3(0, -1.5, 0), 1.0, shin, thigh, true)
		var bend := Vector2(out[1].origin.x, out[1].origin.z).length() * 1e6
		check(absf(bend - c[2]) < 0.2, "a leg of %.4f + %.4f m out of reach bends by %.1f um (the game %.1f)" % [c[0], c[1], bend, c[2]])
		check(absf((out[2] as Transform3D).origin.length() - c[0] - c[1]) < 1e-6, "its ankle at the leg's whole length")


var fighter: Node
var player: AnimationPlayer
var targets := {}
var ik := {}


func _real_setup() -> void:
	var fp := OS.get_environment("SC3_IK_FIGHTER")
	var mp := OS.get_environment("SC3_IK_MOTIONS")
	if fp == "" or mp == "":
		return
	fighter = (load(fp) as PackedScene).instantiate()
	root.add_child(fighter)
	var froot: Node = fighter if fighter.name == "fighter" else fighter.find_child("fighter", true, false)
	ik = froot.get_meta("extras", {}).get("sc3_ik", {})
	var motions := (load(mp) as PackedScene).instantiate()
	var src := motions.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var mroot: Node = motions if motions.has_meta("extras") else motions.find_child("fighter", true, false)
	targets = mroot.get_meta("extras", {}).get("sc3_ik", {})
	player = AnimationPlayer.new()
	fighter.add_child(player)
	player.root_node = NodePath("..")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.add_animation_library(&"", src.get_animation_library(&"").duplicate(true))
	motions.free()


func _real() -> void:
	if fighter == null:
		print("real IK test skipped (set SC3_IK_FIGHTER and SC3_IK_MOTIONS)")
		return
	check(int(ik.get("mode", 0)) == 1, "the fighter's weapon has one kind-1 bone")
	var sk := fighter.find_child("Skeleton3D", true, false) as Skeleton3D
	var worst_fk := 0.0
	var worst_ik := 0.0
	var n := 0
	for clip in targets.keys().slice(0, 40):
		player.play(clip)
		player.advance(0.0)
		sk.force_update_all_bone_transforms()
		var v := Marshalls.base64_to_raw(targets[clip].l).to_float32_array()
		var ids := []
		for name in HandIK.CHAINS[1]:
			ids.append(sk.find_bone(name))
		var target: Vector3 = sk.get_bone_global_pose(ids[3]) * (Vector3(v[0], v[1], v[2]) * float(ik.size))
		var hand := sk.get_bone_global_pose(ids[0])
		var out := HandIK.solve(sk.get_bone_global_pose(ids[2]), sk.get_bone_global_pose(ids[1]), hand, target, 1.0,
				sk.get_bone_rest(ids[0]).origin.length(), sk.get_bone_rest(ids[1]).origin.length())
		var reach := sk.get_bone_rest(ids[0]).origin.length() + sk.get_bone_rest(ids[1]).origin.length()
		if target.distance_to(sk.get_bone_global_pose(ids[2]).origin) < reach:
			worst_ik = maxf(worst_ik, (out[2] as Transform3D).origin.distance_to(target))
			n += 1
		worst_fk = maxf(worst_fk, hand.origin.distance_to(target))
	print("left hand vs its target over %d clips: forward kinematics up to %.3f m, IK %.5f m" % [n, worst_fk, worst_ik])
	check(n > 0 and worst_ik < 1e-3, "the IK puts the left hand on its target")
	check(worst_fk < 0.1, "the targets lie within centimetres of the forward-kinematics hands (%.3f m)" % worst_fk)
