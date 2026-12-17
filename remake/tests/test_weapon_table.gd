extends SceneTree
## Tests of remake/engine/weapon_table.gd (WeaponTable: the pose step's weapon parent table, B03 FUN_001df440, formats/animation.md
## 2.2).
##
##   godot --headless --path remake --script res://tests/test_weapon_table.gd
##
## The switch's rows (the default, a hand style by status flag 0x40, Night Terror's chain, Ivy's whip, a style without a case),
## the style word it reads (+0x2322, Night Terror's +0x2324) and the step's write into fighter +0x1d64.  The rows against the
## game: test_fighter_pose.gd with SC3_POSE_WEAPONS (the captured tables).  With SC3_MOTIONS_DIR=work/dvd/assets/motions every
## clip of every motions glb under every fighter's weapon layer and table: no re-expression walk (FUN_001c5d58) ends on a
## negative byte (formats/animation.md 2.2).

const F := 0x100000

var failures := 0


func _initialize() -> void:
	_rows()
	_step()
	_data_walks()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _row(head: Array) -> PackedInt32Array:
	var t := PackedInt32Array(head)
	while t.size() < WeaponTable.COUNT:
		t.append(WeaponTable.ROOT)
	return t


func _rows() -> void:
	check(WeaponTable.parents(1, false) == _row([9, 0xe]), "Mitsurugi: te_r, koshi, the rest on the root (%s)" % WeaponTable.parents(1, false))
	check(WeaponTable.parents(0x99, true) == WeaponTable.parents(1, false), "a style without a case takes the default")
	check(WeaponTable.parents(7, true) == _row([9, 0xe]) and WeaponTable.parents(7, false) == _row([0xd, 0xe]),
			"style 7: buki_1 in te_r while flag 0x40 is set, else in te_l")
	check(WeaponTable.parents(1, true) == WeaponTable.parents(1, false), "flag 0x40 moves nothing on the other styles")
	check(WeaponTable.parents(0xb, false) == _row([9, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e]),
			"Ivy's whip: a chain from te_r through the joints")
	check(WeaponTable.parents(0x27, false) == _row([0xd, 3, 0x18, 0x19, 3, 0x1b, 0x1c, 1, 1]),
			"Night Terror: the wings on mune2, their links chained")


func _step() -> void:
	var m := EeMem.new()
	m.alloc(F, MotionVM.FIGHTER_SIZE)
	# Night Terror: FUN_001d5fa8 writes his own id into both resource words (only the KH11 lookup maps 0x27 to Nightmare's
	# 0x11) [C capture: nt_ring_vm2.json]; the switch reads +0x2324 for him
	m.w16(F + MotionVM.F_ID, WeaponTable.NIGHT_TERROR)
	m.w16(F + MotionVM.F_RES_ID, WeaponTable.NIGHT_TERROR)
	m.w16(F + WeaponTable.F_LAYER_ID, WeaponTable.NIGHT_TERROR)
	var t := WeaponTable.step(m, F)
	check(t == WeaponTable.parents(WeaponTable.NIGHT_TERROR, false), "Night Terror's table by +0x2324 (%s)" % t)
	# Abyss: his own id 0x26 in both words, not Zasalamel's 0x24 (the default row): buki_1 in te_r alone
	m.w16(F + MotionVM.F_ID, 0x26)
	m.w16(F + MotionVM.F_RES_ID, 0x26)
	m.w16(F + WeaponTable.F_LAYER_ID, 0x26)
	check(WeaponTable.step(m, F) == _row([WeaponTable.RIGHT]), "Abyss: row 0x26 by his own +0x2322")
	m.w16(F + MotionVM.F_ID, WeaponTable.NIGHT_TERROR)
	m.w16(F + MotionVM.F_RES_ID, WeaponTable.NIGHT_TERROR)
	m.w16(F + WeaponTable.F_LAYER_ID, WeaponTable.NIGHT_TERROR)
	t = WeaponTable.step(m, F)
	var got := PackedInt32Array()
	for k in WeaponTable.COUNT:
		got.append(m.s8(F + WeaponTable.F_TABLE + k))
	check(got == t, "the step writes the table into +0x1d64 (%s)" % got)
	# Nightmare himself: the resource id +0x2322, buki_1 by flag 0x40
	m.w16(F + MotionVM.F_ID, 0x11)
	m.w16(F + MotionVM.F_RES_ID, 0x11)
	m.w16(F + WeaponTable.F_LAYER_ID, 0x11)
	check(WeaponTable.step(m, F)[0] == WeaponTable.LEFT, "flag 0x40 clear: buki_1 in te_l")
	m.w8(F + MotionVM.F_FLAGS + WeaponTable.FLAG_HAND, 1)
	check(WeaponTable.step(m, F)[0] == WeaponTable.RIGHT and m.s8(F + WeaponTable.F_TABLE) == WeaponTable.RIGHT,
			"flag 0x40 set: buki_1 in te_r")
	# Olcadan: the pick's style (+0x2322), not his id
	m.w16(F + MotionVM.F_ID, 0x25)
	m.w16(F + MotionVM.F_RES_ID, 0x1e)
	m.w16(F + WeaponTable.F_LAYER_ID, 0x1e)
	check(WeaponTable.step(m, F) == WeaponTable.parents(0x1e, false), "Olcadan plays the pick's table")


## The walks of FUN_001c5ed8's re-expressions over the shipped clips (SC3_MOTIONS_DIR): for every weapon layer of the common set
## (extras.sc3_weapon_layers, the bytes -2 / -3 it answers) and its fighter's table, each clip's weapon slot whose byte differs from
## its table slot is walked up from the byte, and a joint table slot's own walk from its table parent; a walk that reaches a joint
## goes on up that joint's byte (FUN_001c5d58).  None of them reaches a negative byte, so FighterPose's end of such a walk is never
## taken [C data, 2026-12-07: none of 658,596 joint steps over the 12,820 clips of the motions glbs and 59 layers].
func _data_walks() -> void:
	var dir := OS.get_environment("SC3_MOTIONS_DIR")
	if dir == "":
		return
	var layers: Dictionary = BoutHarness.glb_extras("%s/motions_0000.glb" % dir).get("sc3_weapon_layers", {})
	check(not layers.is_empty(), "motions_0000.glb carries the weapon layers")
	var clips := []                                  # [file:clip, the nine slot bytes before the layer's]
	for n in DirAccess.get_files_at(dir):
		if not (n.begins_with("motions_") and n.ends_with(".glb")):
			continue
		var ex := BoutHarness.glb_extras("%s/%s" % [dir, n])
		var bones: Array = ex.get("sc3_kh11", {}).get("bones", [])
		for c in ex.get("sc3_clip_parents", {}):
			var par: Dictionary = ex.sc3_clip_parents[c]
			var b := PackedInt32Array()
			for k in WeaponTable.COUNT:
				var nm: String = bones[21 + k] if bones.size() > 21 + k else "buki_%d" % (k + 1)
				var v := int(par.get(nm, par.get("buki_%d" % (k + 1), 0x7f)))
				b.append(0 if v == 0x7f else WeaponTable.ROOT if v == FighterPose.ROOT_BYTE else v if v < 0 else v + 2)
			clips.append(["%s:%s" % [n, c], b])
	var walks := 0
	var bad := []
	for fid in layers:
		var lb := PackedInt32Array()
		for k in WeaponTable.COUNT:
			var e: Array = (layers[fid] as Dictionary).get("buki_%d" % (k + 1), [])
			lb.append(int(e[0]) if not e.is_empty() else FighterPose.LAYER_TILT)
		for right in [false, true]:
			var t := WeaponTable.parents(int(fid), right)
			for cl in clips:
				var b: PackedInt32Array = (cl[1] as PackedInt32Array).duplicate()
				for k in WeaponTable.COUNT:
					if b[k] == FighterPose.LAYER or b[k] == FighterPose.LAYER_TILT:
						b[k] = lb[k]
				for k in WeaponTable.COUNT:
					if b[k] < 0 or t[k] < 0 or b[k] == t[k]:
						continue
					for from in [b[k], t[t[k] - 23] if t[k] >= 23 else 0]:
						var s: int = from
						var steps := 0
						while s >= 23 and steps <= WeaponTable.COUNT:   # a cycle in the bytes would never end (none)
							walks += 1
							steps += 1
							s = b[s - 23]
						if s < 0 or steps > WeaponTable.COUNT:
							bad.append("%s fighter %s slot %d" % [cl[0], fid, 23 + k])
	print("re-expression walks through a joint: %d over %d clips, ending on a negative byte: %d" % [walks, clips.size(), bad.size()])
	check(walks > 0 and bad.is_empty(), "no walk ends on a negative byte or cycles (%s)" % [bad.slice(0, 5)])
