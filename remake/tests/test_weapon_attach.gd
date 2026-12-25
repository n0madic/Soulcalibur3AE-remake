extends SceneTree
## Tests of remake/engine/weapon_attach.gd (WeaponAttach: a weapon glb put on a body-only fighter glb, docs/formats/model.md 5.9).
##
##   godot --headless --path remake --script res://tests/test_weapon_attach.gd
##
## Always: the engine numbers of the weapon bones, the extras merge and the bones' rests on hand-made data, the default weapon of a
## fighter file.  With the viewer assets (make import; fighters 0008 Mitsurugi, 0062 Ivy, 0119 Raphael, 0074 Xianghua, 0032
## Voldo and their weapons): the bones, parts and extras on the real skeletons, a second attach refused, the weapon of another
## slot of the group instead of the costume's.

var failures := 0


func _initialize() -> void:
	_ids()
	_merge()
	_placement()
	_paths()
	_words()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A weapon part under a weight word (WORD) is drawn while the word is not 0 (FighterRig.show_drawn's `off`), whatever the draw flags
## do in between.  Regression: the four severed tails of the console's weapon all drew.
func _words() -> void:
	var node := Node3D.new()
	var parts := {}
	for e: Array in [["body", false, -1], ["axe", true, -1], ["tail1", true, 1], ["tail2", true, 2]]:
		var mi := MeshInstance3D.new()
		mi.name = e[0]
		if e[1]:
			mi.set_meta(WeaponAttach.PART, true)
		if e[2] >= 0:
			mi.set_meta(WeaponAttach.WORD, e[2])
		node.add_child(mi)
		parts[e[0]] = mi
	var shown := func() -> Array: return parts.keys().filter(func(k: String) -> bool: return parts[k].visible)
	for e: Array in [[true, true, 0, ["body", "axe", "tail1", "tail2"]], [true, true, 1 << 2, ["body", "axe", "tail1"]],
			[false, true, 1 << 2, ["axe", "tail1"]], [true, false, 1 << 1, ["body"]], [true, true, 1 << 1, ["body", "axe", "tail2"]]]:
		FighterRig.show_drawn(node, e[0], e[1], e[2])
		check(shown.call() == e[3] and node.visible, "body %s, weapon %s, words off %d: %s drawn" % [e[0], e[1], e[2], shown.call()])
	FighterRig.show_drawn(node, false, false, 1 << 1)
	check(not node.visible and not FighterRig.body_drawn(node), "hidden with a word off")
	node.free()


## buki_1 (kind 1, slot 21) > KEN1__SWING (spring) > a second spring; a chained kind-1 bone (slot 22) below buki_1.
func _weapon() -> Dictionary:
	var bones := [
		{i = 0, name = "buki_1", parent = -1, slot = 21, t = [0.0, 0.0, 0.0], q = [0.0, 0.0, 0.0, 1.0]},
		{i = 1, name = "KEN1__SWING", parent = 0, t = [0.5, 0.0, 0.0], q = [0.0, 0.0, sin(PI / 4), cos(PI / 4)]},
		{i = 2, name = "S2__SWING", parent = 1, t = [0.2, 0.0, 0.0], q = [0.0, 0.0, 0.0, 1.0]},
		{i = 3, name = "buki_2", parent = 0, slot = 22, t = [0.0, 1.0, 0.0], q = [0.0, 0.0, 0.0, 1.0]},
	]
	var spring := {name = "KEN1__SWING", bone = 1, parent = "buki_1", parent_bone = 0, weapon = true}
	var second := {name = "S2__SWING", bone = 2, parent = "KEN1__SWING", parent_bone = 1, weapon = true}
	var joint := {bone = 3, name = "buki_2", parent = "buki_1", parent_bone = 0, t = [0.0, 1.0, 0.0], rest = [0.0, 0.0, 0.0, 1.0]}
	var root := {bone = 0, name = "buki_1", parent = null, parent_bone = 0xff, t = [0.0, 0.0, 0.0], rest = [0.0, 0.0, 0.0, 1.0]}
	return {bones = bones, rigid = {}, ik_mode = 2, swing = {springs = [spring, second], colliders = [], joints = [root, joint]},
			hit_shapes = "AAA=", sound = "se_weapon", mech = [{bone = "HA1__SPIN_"}], env = [{material = "weapon_env_1"}],
			glare = [{type = 0, part = {bone = "buki_1", points = []}}],
			light = {weapon_tex_1 = {op = 1}}}


func _body() -> Dictionary:
	return {sc3_mount = {base = 28, scale = 1.5, hands = {r = {t = [1.0, 2.0, 3.0], q = [0.0, 0.0, 0.0, 1.0]},
				l = {t = [-1.0, 2.0, 3.0], q = [0.0, 0.0, 0.0, 1.0]}}},
			sc3_swing = {hz = 60, c1 = 1.0, ck = 2.0, springs = [{name = "SLEEVE", bone = 5, parent_bone = 0}], colliders = [], joints = []},
			sc3_ik = {size = 1.0}, sc3_sound = {voice = "se_voice"}, sc3_env = [{material = "fighter_env_1"}],
			sc3_light = {materials = {body_tex_1 = {op = 0}}}}


func _ids() -> void:
	var ids := WeaponAttach.engine_ids(_weapon().bones, 28)
	check(ids == {0: 21, 1: 29, 2: 30, 3: 22}, "kind 1 keeps its slot, the others count from the base: %s" % ids)
	# Raphael 0119: highest CHAR bone index 156, base 157, KEN1__SWING is WEAP bone 1 -> 158 (the emulator capture)
	check(WeaponAttach.engine_ids([{i = 0, slot = 21}, {i = 1}], 157)[1] == 158, "Raphael's KEN1__SWING is bone 158")


func _merge() -> void:
	var body := _body()
	var ex := WeaponAttach.merged_extras(body, _weapon())
	var sp: Array = ex.sc3_swing.springs
	check(sp.size() == 3 and sp[0].name == "SLEEVE" and sp[1].name == "KEN1__SWING" and sp[2].name == "S2__SWING", "the body's springs first, then the weapon's")
	check(sp[1].bone == 29 and sp[1].parent_bone == 21 and sp[2].bone == 30 and sp[2].parent_bone == 29, "spring bones get engine numbers")
	var j: Array = ex.sc3_swing.joints
	check(j.size() == 2 and j[0].bone == 21 and j[0].parent_bone == 0xff and j[1].bone == 22 and j[1].parent_bone == 21, "joints too, the root keeps 0xff")
	check(ex.sc3_ik.mode == 2 and ex.sc3_ik.size == 1.0, "the weapon's kind-1 count is the IK mode")
	check(ex.sc3_hit_shapes == "AAA=" and ex.sc3_mech.size() == 1 and ex.sc3_sound.weapon == "se_weapon" and ex.sc3_sound.voice == "se_voice",
			"hit shapes, mechanisms, the weapon's bank beside the voice")
	check(ex.sc3_glare.size() == 1 and ex.sc3_glare[0].part.bone == "buki_1", "the glare records pass through")
	check(ex.sc3_env.size() == 2 and ex.sc3_env[0].material == "fighter_env_1" and ex.sc3_env[1].material == "weapon_env_1", "env passes: the body's, then the weapon's")
	check(ex.sc3_light.materials.has("body_tex_1") and ex.sc3_light.materials.has("weapon_tex_1"), "light constants of both")
	check(body.sc3_swing.springs.size() == 1 and not body.sc3_ik.has("mode") and body.sc3_env.size() == 1 and not body.sc3_sound.has("weapon"),
			"the body's own extras stay as they were")
	var plain := _weapon()                                   # a weapon without springs, parts or banks, on a body without any
	plain.swing = {springs = [], colliders = [], joints = []}
	for key in ["hit_shapes", "sound", "mech", "env", "glare"]:
		plain.erase(key)
	var nb := _body()
	nb.sc3_swing.springs = []
	nb.erase("sc3_env")
	var e2 := WeaponAttach.merged_extras(nb, plain)
	check(not e2.has("sc3_swing") and not e2.has("sc3_mech") and not e2.has("sc3_hit_shapes") and not e2.has("sc3_env") and not e2.has("sc3_glare"),
			"nothing to simulate or add: no keys")
	check(not e2.sc3_sound.has("weapon"), "no bank: none named")


func _placement() -> void:
	var placed := WeaponAttach.placed_bones(_body().sc3_mount, _weapon())
	var by := {}
	for p in placed:
		by[p.name] = p
	var s := Vector3.ONE * 1.5
	check(placed.size() == 4 and by.buki_1.parent == "" and by.buki_2.parent == "", "the kind-1 bones are top level")
	check(by.buki_1.rest.origin.is_equal_approx(Vector3(1, 2, 3)) and by.buki_1.rest.basis.get_scale().is_equal_approx(s), "buki_1 in te_r with the weapon scale")
	check(by.buki_2.rest.origin.is_equal_approx(Vector3(1, 3, 3)), "the chained buki_2 rests at buki_1's rest times its local (0, 1, 0), unscaled")
	check(by.KEN1__SWING.parent == "buki_1" and by.KEN1__SWING.rest.origin.is_equal_approx(Vector3(0.5, 0, 0)), "a spring hangs below its WEAP parent at (t, q)")
	check(by.KEN1__SWING.rest.basis.get_scale().is_equal_approx(Vector3.ONE) and absf(by.KEN1__SWING.rest.basis.x.y - 1.0) < 1e-6, "springs take no scale; their rest is the quarter turn")
	var order := placed.map(func(p): return p.name)
	check(order.find("buki_1") < order.find("KEN1__SWING") and order.find("KEN1__SWING") < order.find("S2__SWING"), "parents first")
	var second := _weapon()
	second.bones[0].slot = 22                                 # slot 22 alone: te_l
	var l := WeaponAttach.placed_bones(_body().sc3_mount, second)
	check(l[0].rest.origin.is_equal_approx(Vector3(-1, 2, 3)), "a kind-1 root of slot 22 sits in te_l")


func _paths() -> void:
	var dir := "res://assets"
	check(WeaponAttach.default_path("%s/fighter_0008.glb" % dir, dir).ends_with("weapon_0368.glb") or not ResourceLoader.exists("%s/weapon_0368.glb" % dir),
			"Mitsurugi costume A: weapon 0368")
	check(WeaponAttach.default_path("res://x/fighter_0099.glb", "res://nowhere") == "", "no file: no path")
	check(WeaponAttach.default_path("res://x/fighter_0007.glb") == "" and WeaponAttach.default_path("res://x/notafighter.glb") == "", "outside the CHAR slots: none")
	# the costume's weapon is the group's j = k & 1; the other voice half is the same block
	check(WeaponAttach.path_of(1, 1, "res://nowhere") == "", "a missing directory: none")
	check(Roster.weapon_slot(1, 1) == 369 and Roster.weapon_slot(2, 0) == 376, "slots 368 + 8 r + j")
	# the drawn weapon: an ordinary fighter's costume package whatever w says; the random fighter's the pick's index w
	# (regression: a state of 0764 drew Olcadan's own costume weapon, a square shield, where the game drew the pick's,
	# Cassandra's weapon 7, slot 535)
	check(WeaponAttach.drawn_path(1, 1, 7, "%s/fighter_0008.glb" % dir, dir) == WeaponAttach.default_path("%s/fighter_0008.glb" % dir, dir),
			"an ordinary fighter: the costume's own weapon, w not looked at")
	check(WeaponAttach.drawn_path(Roster.RANDOM_ID, 0x17, 7, "%s/fighter_0164.glb" % dir, dir) == WeaponAttach.path_of(0x17, 7, dir)
			and Roster.weapon_slot(0x17, 7) == 535, "Olcadan: the pick's WEAP file, index w (Cassandra's 7: slot 535)")


func _real() -> void:
	var dir := "res://assets"
	if not ResourceLoader.exists("%s/fighter_0008.glb" % dir) or WeaponAttach.default_path("%s/fighter_0008.glb" % dir) == "":
		print("weapon attach checks on real files skipped (run make import)")
		return
	_mitsurugi(dir)
	_costume_b(dir)
	for combo in [["fighter_0119", "weapon_0513"], ["fighter_0062", "weapon_0440"], ["fighter_0074", "weapon_0456"], ["fighter_0032", "weapon_0400"]]:
		if ResourceLoader.exists("%s/%s.glb" % [dir, combo[0]]) and ResourceLoader.exists("%s/%s.glb" % [dir, combo[1]]):
			_combo(dir, combo[0], combo[1])


func _fighter(path: String) -> Node:
	return (load(path) as PackedScene).instantiate()


func _extras(scene: Node) -> Dictionary:
	var froot: Node = scene if scene.has_meta("extras") else scene.find_child("fighter", true, false)
	return froot.get_meta("extras", {})


func _mitsurugi(dir: String) -> void:
	var s := _fighter("%s/fighter_0008.glb" % dir)
	check(_extras(s).has("sc3_mount") and not _extras(s).has("sc3_mech") and not _extras(s).has("sc3_hit_shapes"), "the fighter file is the body: a mount, no weapon extras")
	var sk := s.find_child("Skeleton3D", true, false) as Skeleton3D
	var n := sk.get_bone_count()
	check(sk.find_bone("buki_1") < 0, "the body skeleton has no buki_1")
	check(WeaponAttach.attach_default(s, "%s/fighter_0008.glb" % dir), "the default weapon attaches")
	check(sk.get_bone_count() == n + 2, "two weapon bones added (%d -> %d)" % [n, sk.get_bone_count()])
	var b1 := sk.find_bone("buki_1")
	var b2 := sk.find_bone("buki_2")
	check(b1 >= 0 and b2 >= 0 and sk.get_bone_parent(b1) < 0 and sk.get_bone_parent(b2) < 0, "the kind-1 bones are top level")
	var mount: Dictionary = _extras(s).sc3_mount
	check(sk.get_bone_rest(b1).origin.is_equal_approx(Vector3(mount.hands.r.t[0], mount.hands.r.t[1], mount.hands.r.t[2])), "buki_1 rests in te_r")
	check(sk.get_bone_rest(b2).origin.is_equal_approx(Vector3(mount.hands.l.t[0], mount.hands.l.t[1], mount.hands.l.t[2])), "buki_2 rests in te_l")
	var parts := {}
	for c in sk.get_children():
		if c is BoneAttachment3D:
			parts[(c as BoneAttachment3D).bone_name] = c.get_child_count()
	check(parts.get("buki_1", 0) >= 1 and parts.get("buki_2", 0) >= 1, "the rigid parts follow their bones: %s" % parts)
	var ex := _extras(s)
	check(ex.sc3_ik.mode == 2 and ex.has("sc3_hit_shapes") and ex.sc3_sound.has("weapon") and ex.sc3_sound.has("voice"), "IK mode, hit shapes and the bank are merged")
	var placed := WeaponAttach.placed_bones(mount, _weapon())
	check(WeaponAttach.first_taken(sk, placed) == "buki_1", "a second attach would be refused: the bones exist")
	check(WeaponAttach.first_taken(s.find_child("Skeleton3D", true, false) as Skeleton3D, []) == "", "nothing placed, nothing taken")
	s.free()


## The costume B file takes weapon j = 1; a weapon of another slot of the group replaces it.
func _costume_b(dir: String) -> void:
	if not ResourceLoader.exists("%s/fighter_0009.glb" % dir) or not ResourceLoader.exists("%s/weapon_0371.glb" % dir):
		return
	check(WeaponAttach.default_path("%s/fighter_0009.glb" % dir).ends_with("weapon_0369.glb"), "costume B: weapon 0369")
	var s := _fighter("%s/fighter_0008.glb" % dir)
	check(WeaponAttach.attach(s, "%s/weapon_0371.glb" % dir), "an alternative weapon (j = 3) attaches")
	var sk := s.find_child("Skeleton3D", true, false) as Skeleton3D
	check(sk.find_bone("buki_1") >= 0, "its bones are there")
	s.free()


func _combo(dir: String, fighter: String, weapon: String) -> void:
	var s := _fighter("%s/%s.glb" % [dir, fighter])
	check(WeaponAttach.attach(s, "%s/%s.glb" % [dir, weapon]), "%s takes %s" % [fighter, weapon])
	var sk := s.find_child("Skeleton3D", true, false) as Skeleton3D
	var ex := _extras(s)
	var w := (load("%s/%s.glb" % [dir, weapon]) as PackedScene).instantiate()
	var wx := {}
	for n in w.find_children("*", "", true, false):
		if (n.get_meta("extras", {}) as Dictionary).has("sc3_weapon"):
			wx = n.get_meta("extras").sc3_weapon
	w.free()
	for b in wx.bones:
		var i := sk.find_bone(String(b.name))
		check(i >= 0, "%s: bone %s is in the skeleton" % [weapon, b.name])
		if i >= 0 and b.has("slot"):
			check(sk.get_bone_parent(i) < 0, "%s: %s is top level" % [weapon, b.name])
	for list in [ex.get("sc3_swing", {}).get("springs", []), ex.get("sc3_swing", {}).get("colliders", [])]:
		for d in list:
			if d.get("weapon", false):
				check(sk.find_bone(String(d.name)) >= 0, "%s: spring %s resolves" % [weapon, d.name])
	if wx.has("skinned"):
		var mi: MeshInstance3D = null
		for c in sk.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).name == String(wx.skinned):
				mi = c
		check(mi != null and mi.skin != null and mi.skin.get_bind_count() == wx.bones.size(), "%s: the skinned part sits on the skeleton with its skin" % weapon)
		if mi != null:
			var names := {}
			for k in mi.skin.get_bind_count():
				names[mi.skin.get_bind_name(k)] = true
			check(wx.bones.all(func(b): return names.has(String(b.name))), "%s: its skin binds the weapon's bones by name" % weapon)
	if fighter == "fighter_0119":
		var spr: Array = ex.sc3_swing.springs.filter(func(d): return d.get("weapon", false))
		check(spr.size() == 1 and spr[0].name == "KEN1__SWING" and int(spr[0].bone) == 158 and int(spr[0].parent_bone) == 21, "Raphael: KEN1__SWING is bone 158 below buki_1 (21)")
		check(ex.sc3_ik.mode == 1, "one kind-1 bone: the hand IK runs")
		check(absf(sk.get_bone_rest(sk.find_bone("buki_1")).basis.get_scale().x - 1.03) < 1e-5, "the weapon scale 1.03 on buki_1")
	if fighter == "fighter_0062":
		var chain := true
		for k in range(1, 10):
			var i := sk.find_bone("buki_%d" % k)
			chain = chain and i >= 0 and sk.get_bone_parent(i) < 0
		check(chain, "Ivy: nine top level kind-1 bones")
		var r2 := sk.get_bone_rest(sk.find_bone("buki_2"))
		var r1 := sk.get_bone_rest(sk.find_bone("buki_1"))
		check(r2.origin.distance_to(r1.origin) > 0.1 and r2.origin.distance_to(r1.origin) < 0.5, "buki_2 rests along the chain beside buki_1")
	if fighter == "fighter_0032":
		check(ex.get("sc3_mech", []).size() >= 6 and ex.sc3_ik.mode == 2, "Voldo: the mechanisms and two kind-1 bones")
	s.free()
