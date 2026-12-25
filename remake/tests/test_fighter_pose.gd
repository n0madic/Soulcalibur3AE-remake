extends SceneTree
## FighterPose (remake/engine/fighter_pose.gd) against the game: with SC3_MOTION_CAPTURE=<tools/motion_capture.py json> and
## SC3_MOTIONS_DIR=<work/dvd/assets/motions> every captured frame's pose layers (fighter +0x820 players, +0x1940 layers) are posed
## on the skeleton of the fighter's own pack, placed at its position / facing, blended toward last frame by the pose blend of
## command 14 (+0x2018 slot weights, +0x2098 mask; last frame's matrices from the capture) and the world matrices of the
## matrix-array slots 0..7 (placement, root, mune1, mune2, kubi, atama, sakotsu_r, kata_r: the first 8 slots the capture
## keeps of the array fighter +0xb94 points at) are compared with the game's (with SC3_B03_IMAGE the fighters' weights give the
## look's rate).  SC3_POSE_VERBOSE=N lists the first N misses, SC3_POSE_NOLOOK=1 leaves the look out, SC3_POSE_SPLIT=1 counts
## the frames with extra layers apart.  SC3_POSE_WEAPONS=1 (a capture with the whole arrays and the weapon parent table:
## nt_ring_vm2.json, motion_world3..6.json) also compares every weapon slot in its table parent's frame (_check_weapons); a
## remapped boss poses on his own pack copy (motions_0635_39.glb).  Without the capture only the unit checks of _units() run.

const RANGES_KEY := "fighter_ranges"
const SLOTS := 8
const ARRAYS := [0x54d0, 0x94d0, 0xd4d0]  # the three matrix arrays (fighter +0xb94 / +0xb98 / +0xb9c point at them in turn)
const CUR_ARRAY := 0xb94
const BLEND_W := 0x2018
const BLEND_MASK := 0x2098
const POS_TOL := 0.001                      # metres
const ROT_TOL := 0.002                      # basis element

var failures := 0
var verbose := 0
var rigs := {}                              # pack slot -> {pose: FighterPose, place: Node3D, root: Node3D, skel, bones}
var stats := {}                             # slot -> [frames, position misses, rotation misses, worst position, worst rotation]
var errs := {}                              # slot -> [rotation errors] (distribution)
var looks := {}                             # fighter -> its FighterPose.look_state (carried over consecutive frames)
const LOOK_STATE := BoutHarness.LOOK_STATE
var hip_samples := {}
var hips := {}                              # "set:fighter" -> hip scale +0x3c4 (not captured: game root height / clip root height)
var image := PackedByteArray()              # SC3_B03_IMAGE: the fighter-info structs (weight kg at +4: the look's rate)
const IMAGE_BASE := 0x100000
const STAND_WEIGHT := 65.0
const ARM_SLOTS := [8, 9, 12, 13]           # elbows and hands (slot 7, the shoulder, is among SLOTS)
const LEG_SLOTS := [15, 16, 17, 18, 19, 20, 21, 22]    # LegIK.LEGS: hip, knee, ankle, toe right (15..18), left (19..22)
const LEG_STATE := [[0x1db0, 0x1f30], [0x1ffc, 0x200c], [0x4540, 0x4640]]   # + the toes' / ankles' smoothed pitch (pose +0xe7c ..)
const LEG_PARENT := {15: 14, 16: 15, 17: 16, 18: 17, 19: 14, 20: 19, 21: 20, 22: 21}
const LEG_SAMPLES := 31
var leg_offsets := {}                       # "set:fighter" -> slot -> [the offsets in the parent's frame]
var legs_on := OS.get_environment("SC3_POSE_LEGS") != ""
var legs_verbose := OS.get_environment("SC3_POSE_LEGS_VERBOSE").to_int()
var blend_sources := 0                      # SC3_POSE_LEGS: blend frames whose captured +0x20a0 is not the frame before's array
var weapons_on := OS.get_environment("SC3_POSE_WEAPONS") != ""
var wstats := {}                            # "fighter slot kind model" -> [position errors, rotation errors]
var walks := {}                             # the checked weapon frames by their longest joint walk (FighterPose.walk_steps)
var table_stats := [0, 0]                   # frames with the captured weapon table, of them those whose switch (WeaponTable) differs
var ranges := []                            # the capture's fighter ranges [start, end) (capture_fighter pads the rest with zeros)
var look_errs := []                         # the look's eased yaw / tilt after the step, off the game's (turns), where captured
var look_counts := 0                        # of those frames, the ones whose counters differ
const WEAPON_LAYER := 0x1cb0                # pose layer 5's pointer: the layer entry FUN_001e0440 takes when the weapon is built
const F_VARIANT := 0x232e
const F_WEAPON := 0x235a
var built := {}                             # "set:fighter" -> the layer pointer its set settles on (the set's last frame)
var unbuilt := 0                            # weapon checks skipped: the game had not built the weapon (Olcadan's first frames)
var worn := {}                              # weapon glb path -> the array slots of its joints
var absent := 0                             # weapon slots skipped: a joint the worn weapon lacks
var swung := 0                              # weapon slots skipped: a chain spring's child under the springs' weight
var spring_mix := {}                        # fighter id -> {full, partial, weights}: buki_2 under the springs, |its origin| in buki_1's frame
# --joints captures (_joint_step): the frame pair's joint-spring objects per side, the current frame's globals, the errors
const JOINT_VT := 0x4b27b8                  # B03 FUN_001cfe40's class (tools/swing_capture.py BUILDS joint_vt)
const J_VTABLE := 0x250
const G_C1 := 0x398f70                      # B03 DAT_00398f70 (the gravity's frame factor), floor DAT_004e4afc, pause DAT_004e4b00
const G_FLOOR := 0x4e4afc
const G_PAUSE := 0x4e4b00
var joint_addrs := {}                       # side -> its joint-spring objects, when both frames of the pair hold them (one layout)
var joint_globals: EeMem = null             # the pair's current frame's globals (BoutHarness.add_globals)
var joint_swings := {}                      # weapon glb path -> SwingSystem of its joints (or null)
var joint_errs := {}                        # "<fighter id> <kind>" -> [errors] (_joint_step)
var joint_frames := [0, 0, 0]               # fighter frames checked: clip branch (mode 0 / weight 0), full weight, partial weight
var blended := {}                           # bone -> partial-weight frames whose blend was checked (_joint_step)
var unblended := {}                         # bone -> partial-weight frames without a clip pose for the child
var weapons_dir := ""                       # the weapon glb files: beside SC3_MOTIONS_DIR
const ARM_PARENT := {6: 3, 7: 6, 8: 7, 9: 8, 10: 3, 11: 10, 12: 11, 13: 12}   # sakotsu, kata, hiji, te (right, left) <- parent slot
var arm_offsets := {}                       # "set:fighter" -> slot -> [the offsets in the parent's frame]


func _initialize() -> void:
	await process_frame                       # the tree is up: _blend's nodes take global transforms
	_units()
	var path := OS.get_environment("SC3_MOTION_CAPTURE")
	var dir := OS.get_environment("SC3_MOTIONS_DIR")
	if path == "" or dir == "":
		print("pose capture check skipped (SC3_MOTION_CAPTURE / SC3_MOTIONS_DIR not set)")
		print("FAILED (%d)" % failures if failures else "OK")
		quit(1 if failures else 0)
		return
	verbose = OS.get_environment("SC3_POSE_VERBOSE").to_int()
	image = FileAccess.get_file_as_bytes(OS.get_environment("SC3_B03_IMAGE")) if OS.get_environment("SC3_B03_IMAGE") != "" else PackedByteArray()
	var last := -2
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	ranges = cap[RANGES_KEY]
	var frames: Array = cap.frames
	var fs: Array = cap.fighters
	weapons_dir = dir.get_base_dir() + "/weapons"
	if weapons_on:
		var last_of := {}
		for i in frames.size():
			last_of[int(frames[i].set)] = i
		for s in last_of:
			for k in 2:
				built["%d:%d" % [s, k]] = _fighter(cap, frames[last_of[s]], k).u32(int(fs[k]) + WEAPON_LAYER)
	var steps := 0
	for i in frames.size() - 1:
		var fa: Dictionary = frames[i]
		var fb: Dictionary = frames[i + 1]
		if int(fb.counter) != int(fa.counter) + 1 or int(fa.set) != int(fb.set):
			continue
		if int(fa.set) != int(fb.set) or int(fb.counter) < last:   # another bout: the look starts over
			looks.clear()
		last = int(fb.counter)
		var tables: Array = cap.tables[int(fb.set)]
		joint_addrs.clear()
		joint_globals = null
		if fa.has("j") and fb.has("j") and int(fa.joints) == int(fb.joints):
			for k in 2:
				joint_addrs[k] = BoutHarness.joint_addrs(cap, fb)[k]
			joint_globals = EeMem.new()
			BoutHarness.add_globals(joint_globals, cap, fb)
		for k in 2:
			var pack = tables[k].packs[0][1]
			if pack == null:
				continue
			var a := _fighter(cap, fa, k)
			var b := _fighter(cap, fb, k)
			var rig := _rig(dir, int(pack), b.s16(int(fs[k]) + MotionVM.F_ID))
			if rig.is_empty():
				continue
			var opp = tables[1 - k].packs[0][1]
			var orig := _rig(dir, int(opp), _fighter(cap, fb, 1 - k).s16(int(fs[1 - k]) + MotionVM.F_ID)) if opp != null else {}
			(rig.pose as FighterPose).libs[2] = (orig.pose as FighterPose).libs[0] if not orig.is_empty() else null
			(rig.pose as FighterPose).clip_yaw[2] = (orig.pose as FighterPose).clip_yaw[0] if not orig.is_empty() else {}
			(rig.pose as FighterPose).clip_slots[2] = (orig.pose as FighterPose).clip_slots[0] if not orig.is_empty() else {}
			(rig.pose as FighterPose).clip_parents[2] = (orig.pose as FighterPose).clip_parents[0] if not orig.is_empty() else {}
			(rig.pose as FighterPose).clip_ik[2] = (orig.pose as FighterPose).clip_ik[0] if not orig.is_empty() else {}
			_check_frame(rig, int(fs[k]), a, b, int(fb.counter), k, "%d:%d" % [int(fb.set), k])
			steps += 1
	print("pose capture: %d fighter frames, hip scales %s" % [steps, hips])
	if legs_on:
		print("  leg check: %d blend frames whose captured blend source is not the frame before's array" % blend_sources)
	for s in range(SLOTS) + ARM_SLOTS + range(100, 100 + SLOTS):
		if stats.has(s):
			var st: Array = stats[s]
			print("  slot %d%s: position misses %d / %d (worst %.4f m), rotation misses %d (worst %.4f)" % [s % 100, " (pose blend)" if s >= 100 else "", st[1], st[0], st[3],
					st[2], st[4]])
	for key in errs:
		var e: Array = errs[key]
		e.sort()
		var tag := (" (legs after LegIK, blend)" if key % 1000 >= 400 else " (legs after LegIK)" if key % 1000 >= 300 else
				(" (blend)" if key % 1000 < 200 else " (layers)")) if key % 1000 >= 100 else ""
		print("  slot %d%s %s error median %.4f p90 %.4f (%d)" % [key % 100, tag, "position" if key >= 1000 else "rotation", e[e.size() / 2], e[e.size() * 9 / 10], e.size()])
	var wkeys := wstats.keys()
	wkeys.sort()
	for key in wkeys:
		var e: Array = wstats[key]
		print("  weapon %s: position median %.4f p90 %.4f, rotation median %.4f p90 %.4f (%d)" % [key, _median(e[0]),
				_pct(e[0], 0.9), _median(e[1]), _pct(e[1], 0.9), (e[0] as Array).size()])
	if weapons_on:
		print("  weapons skipped: %d frames before the weapon's build, %d slots the worn weapon lacks, %d chain links under their springs"
				% [unbuilt, absent, swung])
		_spring_report()
		_joint_report()
		var wk := walks.keys()
		wk.sort()
		print("  weapon frames by their longest joint walk: %s" % ", ".join(wk.map(func(n: int) -> String: return "%d: %d" % [n, walks[n]])))
	if not look_errs.is_empty():
		print("  look state after the step: %d frames, eased angles median %.6f p90 %.6f, counters off on %d"
				% [look_errs.size(), _median(look_errs), _pct(look_errs, 0.9), look_counts])
		# FUN_001c4eb8's state (2026-12-07): the eased angles and counters equal the game's after the step on nt_ring_vm2.json
		# (468 frames) and motion_world3.json (11,921; the counters off on one)
		check(_median(look_errs) < 1e-6 and _pct(look_errs, 0.9) < 1e-5 and look_counts * 1000 <= look_errs.size(),
				"look state after the step: median %.6f, p90 %.6f, counters off on %d of %d" % [_median(look_errs),
				_pct(look_errs, 0.9), look_counts, look_errs.size()])
	check(steps > 0, "pose capture steps")
	if table_stats[0] > 0:
		# WeaponTable (FUN_001df440's switch) against the captured tables (2026-12-06): equal but on the frames read across a
		# change of flag 0x40 (9 of 70 k frames of motion_world3..6.json and nt_ring_vm2.json)
		print("  weapon table: %d frames, %d off the switch" % table_stats)
		check(table_stats[1] * 1000 < table_stats[0], "weapon table off the switch on %d of %d frames" % [table_stats[1], table_stats[0]])
	# Every weapon slot in its table parent's frame (formats/animation.md 2.2, 2026-12-06): the port's (the table, each layer's
	# local re-expressed through its own pose, the hands' shoulders, the keep, the weapon layer of +0x2324) equals the game's
	# (the frames before the weapon's build and the joints the worn weapon lacks left out, the arms at the costume's offsets,
	# the chain links under their springs' weight left out, `_swung`); with the leg pass's lift on the locals (`_leg_lift`,
	# 2026-12-07) 0.0000 m and 0.0000 at the median and p90 on every key of nt_ring_vm2.json, motion_world3..6.json,
	# motion_joints1 / 2 / 4.json and motion_pads1.json (p90 up to 3.1 mm before: Cassandra's IK walks)
	for key in wkeys:
		if str(key).ends_with(" port"):
			var e: Array = wstats[key]
			check(_median(e[0]) < 1e-4 and _median(e[1]) < 1e-3 and _pct(e[0], 0.9) < 1e-4 and _pct(e[1], 0.9) < 1e-3,
					"weapon %s offset median %.4f m, %.4f, p90 %.4f m, %.4f" % [key, _median(e[0]), _median(e[1]), _pct(e[0], 0.9),
					_pct(e[1], 0.9)])
	# A10/B03 FUN_001c5f00 + FUN_001c4eb8 against motion_attract3 (2026-10-18): unblended frames, rotation error (basis column
	# distance) median <= 0.0006 (mune1) .. 0.001 (head), p90 0.07 .. 0.25 (the rest: frames after capture gaps, the look's
	# eased state, throws); placement exact.  On nt_ring_vm2.json (2026-12-07), its look started from the captured state
	# (LOOK_STATE), every slot's rotation median and p90 0 (its frames 2 .. 5 apart left the carried state 0.0115 off the head)
	for sl in [0, 1]:
		check(_median(errs.get(sl, [])) < 1e-4, "slot %d rotation" % sl)
	for sl in [2, 3, 4, 5]:
		check(_median(errs.get(sl, [])) < 0.003, "slot %d rotation median %.4f" % [sl, _median(errs.get(sl, []))])
	check(_median(errs.get(1000, [])) < 1e-4, "placement position")
	# the hand IK on the frames whose motion asks for it (FighterPose.hand_ik) against shake_slams1.json (2026-12-23): elbows and
	# hands equal on 790 of the 791 unblended frames; the hands' places do not hang on the costume's arm lengths
	for sl in [9, 13]:
		check(not errs.has(1000 + sl) or _median(errs[1000 + sl]) < 1e-3, "hand slot %d under the IK: position median %.4f m" % [sl, _median(errs.get(1000 + sl, []))])
	# LegIK (FUN_001de258 + FUN_001c76a8's leg part) against motion_world3 (2026-10-19): on the frames at y 0 every leg slot
	# 15 .. 22 median 0 (rotation and position), p90 <= 0.055 (the frames whose pose before the IK differs already); with the
	# look's own ankles (FighterPose.LOOK_LEGS, 2026-12-23) p90 0 on shake_slams1.json too
	if legs_on and OS.get_environment("SC3_POSE_LEGS") != "raw":
		for sl in LEG_SLOTS:
			check(_median(errs.get(300 + sl, [])) < 0.002, "leg slot %d rotation median %.4f" % [sl, _median(errs.get(300 + sl, []))])
			check(_median(errs.get(1300 + sl, [])) < 0.001, "leg slot %d position median %.4f" % [sl, _median(errs.get(1300 + sl, []))])
	for r in rigs.values():
		if r.has("scene"):
			(r.scene as Node).free()
	for p: Array in _packs.values():
		if p[0]:
			(p[0] as Node).free()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## Whether the capture holds the fighter's bytes `off` .. `off + n` (its EeMem region holds the whole object, the rest zeros).
func _captured(off: int, n: int) -> bool:
	for r in ranges:
		if off >= int(r[0]) and off + n <= int(r[1]):
			return true
	return false


## The fighter object of a frame as an EeMem region at its base (BoutHarness.capture_fighter).
func _fighter(cap: Dictionary, fr: Dictionary, k: int) -> EeMem:
	var blob := Marshalls.base64_to_raw(fr["p%d" % (k + 1)]).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	var m := EeMem.new()
	m.add(int(cap.fighters[k]), BoutHarness.capture_fighter(blob, cap[RANGES_KEY]))
	BoutHarness.add_joints(m, cap, fr)
	return m


## The skeleton of a motions glb (GLTFDocument), its node placing the fighter and a FighterPose over its clips; a remapped boss
## (fighter `id`: Abyss, Night Terror) plays the pack's copy on his own model and weapons (ViewerCatalog.boss_pack).
func _rig(dir: String, pack: int, id: int) -> Dictionary:
	var file := ViewerCatalog.boss_pack(id, pack)
	if file == "" or not FileAccess.file_exists("%s/%s" % [dir, file]):
		file = "motions_%04d.glb" % pack
	if rigs.has(file):
		return rigs[file]
	var out := {}
	var scene := FighterPose.load_glb("%s/%s" % [dir, file])
	if scene:
		var skel := scene.find_child("Skeleton3D", true, false) as Skeleton3D
		var root := scene.find_child("root_motion", true, false) as Node3D
		var ap := scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var common: Array = _shared(dir, "motions_0000.glb")
		var ivy: Array = _shared(dir, "motions_0003.glb")
		var bones: Array = []
		for n in [scene] + scene.find_children("*", "", true, false):
			var ex: Dictionary = n.get_meta("extras", {})
			if ex.has("sc3_kh11"):
				bones = ex.sc3_kh11.get("bones", [])
		if skel and root and ap and not bones.is_empty():
			out = {scene = scene, skel = skel, root = root, place = root.get_parent(), bones = bones,
					pose = FighterPose.new(skel, root, ap.get_animation_library(&""), common[1], bones)}
			var cx := _extras(common[0])
			out.pose.clip_yaw = [_extras(scene).get("sc3_clip_yaw", {}), cx.get("sc3_clip_yaw", {}), {}]
			out.pose.clip_slots = [_extras(scene).get("sc3_clip_slots", {}), cx.get("sc3_clip_slots", {}), {}]
			out.pose.clip_parents = [_extras(scene).get("sc3_clip_parents", {}), cx.get("sc3_clip_parents", {}), {}, {}, {}, {}]
			out.pose.clip_ik = [_extras(scene).get("sc3_ik", {}), cx.get("sc3_ik", {}), {}, {}, {}, {}]
			out.pose.weapon_layers = cx.get("sc3_weapon_layers", {})
			if ivy[1]:                                   # bank 4: Ivy's own moves play IVY COMMON MOTION
				out.pose.set_ivy(ivy[1], _extras(ivy[0]))
		else:
			scene.free()
	rigs[file] = out
	return out


var _packs := {}                          # shared motions glb -> [its scene, its AnimationLibrary]


## A pack every fighter plays, loaded once: motions_0000.glb (the common pack, banks 1 .. 3), motions_0003.glb (bank 4, IVY
## COMMON MOTION); [null, null] without the file.
func _shared(dir: String, file: String) -> Array:
	if not _packs.has(file):
		var scene := FighterPose.load_glb("%s/%s" % [dir, file])
		var ap: AnimationPlayer = scene.find_child("AnimationPlayer", true, false) as AnimationPlayer if scene else null
		_packs[file] = [scene, ap.get_animation_library(&"") if ap else null]
	return _packs[file]


## FighterMotion.layers() over a captured fighter.
static func layers(m: EeMem, f: int) -> Array:
	var out := []
	for l in MotionVM.PLAYERS:
		var pl := f + MotionVM.F_PLAYERS + MotionVM.PL_SIZE * l
		var lb := f + MotionVM.F_LAYERS + MotionVM.PL_SIZE * l
		if m.s16(pl + 2) == -1:
			continue
		var w := PackedFloat32Array()
		w.resize(31)
		for s in 31:
			w[s] = m.f32(lb + 0x18 + 4 * s)
		var clip := m.u16(pl + 2)
		out.append({layer = l, bank = FighterPose.bank_of(clip), clip = clip & 0x7ff, time = m.f32(lb + 8), mask = m.u64(lb + 0x10),
				weights = w, axes = Vector3(m.f32(lb + 0xa0), m.f32(lb + 0xa4), m.f32(lb + 0xa8)), yaw = m.f32(lb + 0x94)})
	return out


## An engine world matrix (row vectors) of the captured array slot.
static func game_matrix(m: EeMem, f: int, array: int, slot: int) -> Transform3D:
	var a := f + array + 0x40 * slot
	var r := func(i: int) -> Vector3: return Vector3(m.f32(a + 16 * i), m.f32(a + 16 * i + 4), m.f32(a + 16 * i + 8))
	return Transform3D(Basis(r.call(0), r.call(1), r.call(2)), r.call(3))


static func array_of(m: EeMem, f: int) -> int:
	var p := m.u32(f + CUR_ARRAY)
	for a in ARRAYS:
		if p == f + a:
			return a
	return -1


## The world transform of a node outside the tree (the product of the parents' transforms).
static func world_of(n: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _world(rig: Dictionary, slot: int) -> Transform3D:
	if slot == 0:
		return world_of(rig.place)
	if slot == 1:
		return world_of(rig.root)
	var sk: Skeleton3D = rig.skel
	var b := sk.find_bone(str(rig.bones[slot - 2]))
	return world_of(sk) * (rig.pose as FighterPose).bone_pose_global(b) if b >= 0 else Transform3D.IDENTITY


## The frame's weapon parent table: the captured one (fighter +0x1d64; counted against WeaponTable's switch), else the switch's on
## the captured style and flag.
func _table(m: EeMem, f: int) -> PackedInt32Array:
	var sw := WeaponTable.of(m, f)
	if not _captured(WeaponTable.F_TABLE, WeaponTable.COUNT):
		return sw
	var t := PackedInt32Array()
	for k in WeaponTable.COUNT:
		t.append(m.s8(f + WeaponTable.F_TABLE + k))
	table_stats[0] += 1
	if t != sw:
		table_stats[1] += 1
	return t


func _check_frame(rig: Dictionary, f: int, a: EeMem, b: EeMem, counter: int, k: int, who: String) -> void:
	var cur := array_of(b, f)
	var last := array_of(a, f)
	if cur < 0 or last < 0:
		return
	var pose: FighterPose = rig.pose
	pose.hip_scale = 1.0
	var anchor := b.u32(f + 0x20a4)
	pose.root_basis = null
	if anchor >= f and anchor < f + MotionVM.FIGHTER_SIZE:     # command 56's anchor matrix (+0x43e0)
		pose.root_basis = game_matrix(b, f, anchor - f, 0).basis
	pose.parent_table = _table(b, f)
	pose.ik_walk = _captured(FighterPose.F_IK, 4) and b.s32(f + FighterPose.F_IK) == 1
	if _captured(FighterPose.F_SIZE, 4):               # the captured fighter's: the rig is its pack's model (Olcadan plays others')
		pose.size = b.f32(f + FighterPose.F_SIZE)
	pose.use_layer(b.s16(f + WeaponTable.F_LAYER_ID))
	var nlayers := layers(b, f).size()
	if not pose.apply(layers(b, f)):
		return
	var mask := b.u64(f + BLEND_MASK)
	if _captured(GroundPass.RING_OUT, 1) and b.u8(f + GroundPass.RING_OUT) != 0:
		mask = 0                                     # rung out: no leg pass, so no pose blend (docs/10 G2), from the frame that
		# sets the flag on: the stage push's ground query sets it (StagePush.ground_query) before the ground pass
	var place: Node3D = rig.place
	place.transform = Transform3D(Basis(Vector3.UP, b.f32(f + MotionVM.F_FACING) * TAU),
			Vector3(b.f32(f + MotionVM.F_POS), b.f32(f + MotionVM.F_POS + 4), b.f32(f + MotionVM.F_POS + 8)))
	var h := (rig.root as Node3D).position.y
	if h > 0.5 and mask == 0:                       # the hip scale: the median of game / clip root heights so far
		if not hip_samples.has(who):
			hip_samples[who] = []
		var hs: Array = hip_samples[who]
		hs.append((game_matrix(b, f, cur, 1).origin.y - b.f32(f + MotionVM.F_POS + 4)) / h)
		var sorted := hs.duplicate()
		sorted.sort()
		hips[who] = sorted[sorted.size() / 2]
	pose.hip_scale = hips.get(who, 1.0)
	if legs_on:
		_leg_offsets(rig, f, b, cur, mask, who)
	pose.apply(layers(b, f))
	if weapons_on:
		_check_weapons(rig, f, a, b, cur, mask, b.s16(f + MotionVM.F_RES_ID), who, k)   # the fighter, also under a forced id
		pose.apply(layers(b, f))
	if _captured(LOOK_STATE, 0x14):              # the game's state after the frame before: one step of the look, whatever the gaps
		looks[who] = BoutHarness.look_state(a, f)
	elif not looks.has(who):
		looks[who] = {c12 = 0, c14 = 0, c18 = 0.0, c1c = 0.0, c20 = 0.0}
	pose.look_state = looks[who]
	var weight := STAND_WEIGHT
	var info := b.u32(f + 0x234c)
	if image.size() and info >= IMAGE_BASE and info - IMAGE_BASE + 6 <= image.size():
		weight = minf(float(image.decode_s16(info - IMAGE_BASE + 4)), 500.0)
	var kw := weight / STAND_WEIGHT
	if OS.get_environment("SC3_POSE_NOLOOK") == "":
		pose.look(Vector3(b.f32(f + 0x44f0), b.f32(f + 0x44f4), b.f32(f + 0x44f8)), b.u8(f + MotionVM.F_FLAGS + 0x17) != 0,
				b.f32(f + 0x2630), 0.19999999 / kw, 0.041666664 / kw)
		if _captured(LOOK_STATE, 0x14):           # the step's state against the game's after it
			var st: Dictionary = looks[who]
			look_errs.append(maxf(absf(float(st.c1c) - b.f32(f + LOOK_STATE + 0xc)), absf(float(st.c20) - b.f32(f + LOOK_STATE + 0x10))))
			if int(st.c12) != b.s16(f + LOOK_STATE + 2) or int(st.c14) != b.s16(f + LOOK_STATE + 4):
				look_counts += 1
	pose.hand_ik()
	for s: int in range(SLOTS) + ARM_SLOTS:
		if s in ARM_SLOTS and not pose.ik_walk:       # the arms the hand IK holds
			continue
		var mine := _world(rig, s)
		if (mask >> s) & 1:
			var w := b.f32(f + BLEND_W + 4 * s)
			if w > 0.0:
				mine = PoseBlend.olerp(mine, game_matrix(a, f, last, s), w)
		var game := game_matrix(b, f, cur, s)
		var dp := (mine.origin - game.origin).length()
		var dr := maxf((mine.basis.x - game.basis.x).length(), maxf((mine.basis.y - game.basis.y).length(),
				(mine.basis.z - game.basis.z).length()))
		var key: Variant = s if mask == 0 else s + 100
		if OS.get_environment("SC3_POSE_SPLIT") != "" and mask == 0 and nlayers > 1:
			key = s + 200
		var st: Array = stats.get(key, [0, 0, 0, 0.0, 0.0])
		st[0] += 1
		if dp > POS_TOL:
			st[1] += 1
		if dr > ROT_TOL:
			st[2] += 1
		st[3] = maxf(st[3], dp)
		st[4] = maxf(st[4], dr)
		stats[key] = st
		if not errs.has(key):
			errs[key] = []
			errs[key + 1000] = []
		errs[key].append(dr)
		errs[key + 1000].append(dp)
		if (dp > POS_TOL or dr > ROT_TOL) and verbose > 0:
			verbose -= 1
			print("frame %d P%d slot %d: position %s vs %s, rotation off %.4f" % [counter, k + 1, s, mine.origin, game.origin, dr])
	if legs_on and _captured(LEG_STATE[0][0], 4):
		_check_legs(rig, f, a, b, cur, last, mask, counter, k)


## The leg bones' offsets of the captured costume (its pose object's skeleton table, pose - 0x20 + 0x10 slot, not captured):
## the rig is the motion pack's model, the game poses the costume's skeleton (FUN_001c5f00 takes the clips' translations from
## the table), so the offsets in the parent's frame are measured from the game's matrices of the unblended frames (the median
## of the first LEG_SAMPLES) and set on the rig's leg bones.
func _leg_offsets(rig: Dictionary, f: int, b: EeMem, cur: int, mask: int, who: String) -> void:
	if not leg_offsets.has(who):
		leg_offsets[who] = {}
	var per: Dictionary = leg_offsets[who]
	if mask == 0:
		for s in LEG_SLOTS:
			var parent: int = LEG_PARENT[s]
			var o := (game_matrix(b, f, cur, parent).affine_inverse() * game_matrix(b, f, cur, s)).origin
			if not per.has(s):
				per[s] = []
			if (per[s] as Array).size() < LEG_SAMPLES:
				(per[s] as Array).append(o)
	var sk: Skeleton3D = rig.skel
	for s in per:
		var smp: Array = per[s]
		var bone := sk.find_bone(str(rig.bones[int(s) - 2]))
		if bone < 0 or smp.is_empty():
			continue
		sk.set_bone_pose_position(bone, _median_vec(smp))


## The arm bones' offsets of the captured costume, as `_leg_offsets` the legs': the rig is its pack's model (Olcadan plays the
## pick's pack on his own body), and the chains between the hands (FUN_001c5d58) run through these bones' table translations;
## measured on the weapon check's unblended frames and set as the rig's rests (the chains take an untracked bone's rest) for
## that check.  Returns the rests to put back.
func _arm_rests(rig: Dictionary, f: int, b: EeMem, cur: int, who: String) -> Dictionary:
	if not arm_offsets.has(who):
		arm_offsets[who] = {}
	var per: Dictionary = arm_offsets[who]
	for s in ARM_PARENT:
		if not per.has(s):
			per[s] = []
		if (per[s] as Array).size() < LEG_SAMPLES:
			(per[s] as Array).append((_bare(game_matrix(b, f, cur, ARM_PARENT[s])).affine_inverse() * game_matrix(b, f, cur, s)).origin)
	var sk: Skeleton3D = rig.skel
	var old := {}
	for s in per:
		var bone := sk.find_bone(str(rig.bones[int(s) - 2]))
		if bone >= 0:
			old[bone] = sk.get_bone_rest(bone)
			sk.set_bone_rest(bone, Transform3D((old[bone] as Transform3D).basis, _median_vec(per[s])))
	return old


## SC3_POSE_LEGS=1 (a capture with the leg state, motion_world3.json): our pose of slots 0 .. 22 (unblended) goes
## into the game's current array (the rig's leg bones at the costume's offsets, _leg_offsets), the state the leg pass carries
## comes from the frame before (the chains and plants +0x1db0 .. +0x1f30, +0x4540 .. +0x4640, the feet's smoothed pitch
## +0x1ffc .. +0x200c, the contact entries' smoothed floor heights +20), LegIK (FUN_001de258 / FUN_001c76a8) runs on a flat floor
## at 0, then the pose blend at its end (PoseBlend toward the array the captured +0x20a0 names, the frame before's), and the leg
## slots 15 .. 22 are compared with the game's (the frames under the blend apart).  SC3_POSE_LEGS=raw skips the IK,
## SC3_POSE_LEGS_VERBOSE=N lists the first N misses (with SC3_POSE_LEGS_STATE=1 the chains' targets against the game's).
func _check_legs(rig: Dictionary, f: int, a: EeMem, b: EeMem, cur: int, last: int, mask: int, counter: int, k: int) -> void:
	if absf(b.f32(f + MotionVM.F_POS + 4)) > 0.01 or absf(a.f32(f + MotionVM.F_POS + 4)) > 0.01:
		return                                       # the check's floor is flat at 0: the fighter must stand at y 0
	var game := {}
	for s in LEG_SLOTS:
		game[s] = game_matrix(b, f, cur, s)
	for s in 23:
		var mine := _world(rig, s)
		var adr := f + cur + 0x40 * s
		for i in 3:
			for c in 3:
				b.wf(adr + 16 * i + 4 * c, mine.basis[i][c])
		for c in 3:
			b.wf(adr + 48 + 4 * c, mine.origin[c])
	var state_b := EeMem.new()
	state_b.alloc(f, MotionVM.FIGHTER_SIZE)
	for r in LEG_STATE:
		for o in range(int(r[0]), int(r[1]), 4):
			state_b.w32(f + o, b.u32(f + o))
			b.w32(f + o, a.u32(f + o))
	for e in [1, 2, 4, 7]:                           # the smoothed floor heights the leg pass carries (contact entries, +20)
		var o: int = LegIK.CB + 0x18 * e + 20
		state_b.w32(f + o, b.u32(f + o))
		b.w32(f + o, a.u32(f + o))
	b.w32(f + 0x3d90, 1)                             # a model loaded (FUN_001de258's gate; outside the captured ranges)
	var vm := MotionVM.new(b)
	var leg := LegIK.new(vm, StagePush.new(vm))
	if OS.get_environment("SC3_POSE_LEGS") != "raw":
		leg.plant(f)
		leg.solve(f)
	if mask != 0:
		if b.u32(f + PoseBlend.SOURCE) != f + last:
			blend_sources += 1                       # the captured source is not the frame before's array
		b.w32(f + PoseBlend.SOURCE, f + last)
		PoseBlend.run(b, f)
	if legs_verbose > 0 and OS.get_environment("SC3_POSE_LEGS_STATE") != "":
		for ch in [6, 7]:
			var c: int = f + 0x1180 + 0xc30 + 0x30 * ch
			print("  state %d P%d chain %d: target (%.3f %.3f %.3f) w %.3f | game target (%.3f %.3f %.3f) w %.3f | cb30 %d cb31 %.3f cb13 %.3f plant %.3f game %.3f" % [counter, k + 1, ch,
				b.f32(c + 0x10), b.f32(c + 0x14), b.f32(c + 0x18), b.f32(c + 0x20), state_b.f32(c + 0x10), state_b.f32(c + 0x14), state_b.f32(c + 0x18), state_b.f32(c + 0x20),
				b.s32(f + 0x1f30 + 4 * 0x30), b.f32(f + 0x1f30 + 4 * 0x31), b.f32(f + 0x1f30 + 4 * 0x13), b.f32(f + 0x10 * ch + 0x45bc), state_b.f32(f + 0x10 * ch + 0x45bc)])
	for s in LEG_SLOTS:
		var mine := game_matrix(b, f, cur, s)
		var g: Transform3D = game[s]
		var dp := (mine.origin - g.origin).length()
		var dr := maxf((mine.basis.x - g.basis.x).length(), maxf((mine.basis.y - g.basis.y).length(), (mine.basis.z - g.basis.z).length()))
		var key: int = (400 if mask != 0 else 300) + s       # the frames under the pose blend apart
		if not errs.has(key):
			errs[key] = []
			errs[key + 1000] = []
		errs[key].append(dr)
		errs[key + 1000].append(dp)
		if (dp > 0.01 or dr > 0.05) and legs_verbose > 0:
			legs_verbose -= 1
			print("legs frame %d P%d slot %d: position %s vs %s, rotation off %.4f" % [counter, k + 1, s, mine.origin, g.origin, dr])


## The world matrices of the rig's slots 0 .. 31 as posed (placement, root, the body bones by the pack's names, buki_1 .. buki_9).
func _slot_worlds(rig: Dictionary) -> Dictionary:
	var out := {0: world_of(rig.place), 1: world_of(rig.root)}
	var sk: Skeleton3D = rig.skel
	for s in range(2, 32):
		var nm := str(rig.bones[s - 2]) if s < 23 and s - 2 < (rig.bones as Array).size() else "buki_%d" % (s - 22)
		var b := sk.find_bone(nm) if nm != "" else -1
		if b >= 0:
			out[s] = world_of(sk) * (rig.pose as FighterPose).bone_pose_global(b)
	return out


## A parent frame without its rows' scale (the weapon scale +0x3c4, the wing links' 1.15): the offsets in metres.
static func _bare(t: Transform3D) -> Transform3D:
	return Transform3D(t.basis.orthonormalized(), t.origin)


static func _rot_off(a: Basis, b: Basis) -> float:
	var x := a.orthonormalized()
	var y := b.orthonormalized()
	return maxf((x.x - y.x).length(), maxf((x.y - y.y).length(), (x.z - y.z).length()))


func _wstat(key: String, mine: Transform3D, game: Transform3D) -> void:
	if not wstats.has(key):
		wstats[key] = [[], []]
	(wstats[key][0] as Array).append((mine.origin - game.origin).length())
	(wstats[key][1] as Array).append(_rot_off(mine.basis, game.basis))


## The height the leg pass added to every weapon slot's local of the captured frame (FUN_001c76a8 [B03 0x1c7680], LegIK.solve:
## a positive correction, contact block words 0x30 / 0x31 = fighter +0x1ff0 / +0x1ff4, unless rung out): the game's weapon in
## its table parent's frame stands that much higher along the parent's y than the pose put it.  0 where the words were not
## captured.  The words are read at another time than the arrays, so on some frames they hold a neighbour frame's correction.
func _leg_lift(b: EeMem, f: int) -> float:
	if not _captured(0x1ff0, 8) or not _captured(GroundPass.RING_OUT, 1) or b.u8(f + GroundPass.RING_OUT) != 0 \
			or b.s32(f + 0x1ff0) == 0:
		return 0.0
	return maxf(b.f32(f + GroundPass.CORRECTION), 0.0)


## The array slots of the joints of the weapon the captured fighter draws (its kind-1 bones' slots + 2, extras.sc3_weapon of the
## file WeaponAttach.drawn_path names, under weapons_dir): the game writes no other weapon slot, which keeps what the array held
## (Siegfried's slot 25: metres off his root).  Empty without the file (every slot checked).  By the resource id +0x2322: a
## scripted bout forces only the fighter id +0x2320 (`motion_pads1.json`: 1 on every side, docs/09 9.3), whose weapon is not the
## one the attract's fighter draws.
func _worn(m: EeMem, f: int) -> Array:
	var path := _worn_path(m, f)
	if not worn.has(path):
		var out := []
		for bn in (BoutHarness.glb_extras(path).get("sc3_weapon", {}) as Dictionary).get("bones", []):
			if (bn as Dictionary).has("slot"):
				out.append(int(bn.slot) + 2)
		worn[path] = out
	return worn[path]


func _worn_path(m: EeMem, f: int) -> String:
	var res := m.s16(f + MotionVM.F_RES_ID)
	var slot := Roster.weapon_slot(res, m.s16(f + F_WEAPON)) if Roster.is_random(m.s16(f + MotionVM.F_ID)) \
			else Roster.weapon_slot(res, Roster.costume_of(m.s16(f + F_VARIANT)))
	return "%s/weapon_%04d.glb" % [weapons_dir, slot]


## SC3_POSE_WEAPONS=1 (a capture with the whole matrix arrays and the weapon parent table fighter +0x1d64: motion_world3..6.json,
## nt_ring_vm2.json): on the frames without the pose blend, each weapon slot in its table parent T's frame (the game's
## inv(T) x slot) against the models: `table` = the layers' pose in T's frame (the slot as the layers left it relative to T),
## `clip` = the slot kept on its clip parent P's final matrix (the game's P) at the layers' offset from P, `blend` = each
## layer's own offset from T blended by the slot's weights (the frames whose upper layers weigh the slot).
func _check_weapons(rig: Dictionary, f: int, a: EeMem, b: EeMem, cur: int, mask: int, fid: int, who: String, side: int) -> void:
	if mask != 0 or not _captured(cur + 0x40 * 31, 0x40) or not _captured(WeaponTable.F_TABLE, WeaponTable.COUNT):
		return
	if b.u32(f + WEAPON_LAYER) != built.get(who, 0):   # the weapon not built yet: its layer is still the setter's entry
		unbuilt += 1
		return
	var joints := _worn(b, f)
	var rests := _arm_rests(rig, f, b, cur, who)
	var pose: FighterPose = rig.pose
	var sk: Skeleton3D = rig.skel
	var lay := layers(b, f)
	var per := []                                   # each layer posed alone: its slots' worlds
	for L in lay:
		var one: Dictionary = (L as Dictionary).duplicate()
		per.append(_slot_worlds(rig) if pose.apply([one]) else {})
	pose.apply(lay)
	walks[pose.walk_steps] = int(walks.get(pose.walk_steps, 0)) + 1
	var held: Dictionary = pose._held.duplicate()
	var clip_par := pose._weapon_parents(lay)
	var S := _slot_worlds(rig)
	var lift := _leg_lift(b, f)
	var ports := {}                                 # weapon slot -> the port's pose in its table parent's frame ("port" below)
	for wk in 9:
		var t := b.s8(f + WeaponTable.F_TABLE + wk)
		var wb := sk.find_bone("buki_%d" % (wk + 1))
		if t >= 0 and wb >= 0 and S.has(t) and held.has(wb) and S.has(pose.slot_of[int(held[wb][0])]):
			ports[23 + wk] = [t, _bare(S[t]).affine_inverse() * (S[pose.slot_of[int(held[wb][0])]] as Transform3D) * (held[wb][1] as Transform3D)]
	_joint_step(a, b, f, side, cur, ports, lift)
	for wk in 9:
		var t := b.s8(f + WeaponTable.F_TABLE + wk)
		var s := 23 + wk
		var wb := sk.find_bone("buki_%d" % (wk + 1))
		if t < 0 or wb < 0 or not S.has(s) or not S.has(t):
			continue
		if not joints.is_empty() and not s in joints:
			absent += 1
			continue
		if _swung(b, f, s):
			swung += 1
			if t == FighterFx.WEAPON_FIRST and s == FighterFx.WEAPON_FIRST + 1 and ports.has(s) and int(ports[s][0]) == t:
				_spring_mix(b, f, cur, ports[s][1], lift)
			continue
		var gt := game_matrix(b, f, cur, t)
		var gs := game_matrix(b, f, cur, s)
		if absf(gt.basis.determinant()) < 1e-6 or absf(gs.basis.determinant()) < 1e-6:
			continue
		var game := _bare(gt).affine_inverse() * gs
		game.origin.y -= lift                        # the leg pass's lift on the local: the pose's offset (_leg_lift)
		var p := 1                                  # the clips' parent slot (the last layer naming one), else the body frame (root)
		if clip_par.get(wb, -1) >= 0:
			p = pose.slot_of[int(clip_par[wb])]
		var partial := false
		for i in range(1, lay.size()):
			var L: Dictionary = lay[i]
			var w: float = (L.weights as PackedFloat32Array)[s - 1]
			if (int(L.mask) >> (s - 1)) & 1 and w > 0.0 and w < 0.999:
				partial = true
		var kind := ("same" if p == t else "diff %d" % p) + (" partial" if partial else "") + (" ik" if pose.ik_walk else "")
		var key := "0x%x w%d T %d %s" % [fid, wk, t, kind]
		_wstat(key + " table", _bare(S[t]).affine_inverse() * S[s], game)
		if held.has(wb) and S.has(pose.slot_of[int(held[wb][0])]):   # the port's own: the weapon on its parent at the held offset
			var hs: Transform3D = S[pose.slot_of[int(held[wb][0])]]
			_wstat(key + " port", _bare(S[t]).affine_inverse() * hs * (held[wb][1] as Transform3D), game)
		elif not held.has(wb) and t == 1:               # on the root: where the layers put it
			_wstat(key + " port", _bare(S[t]).affine_inverse() * S[s], game)
		var gp := game_matrix(b, f, cur, p)
		if S.has(p) and absf(gp.basis.determinant()) > 1e-6:
			_wstat(key + " clip", _bare(gt).affine_inverse() * _bare(gp) * _bare(S[p]).affine_inverse() * S[s], game)
		if partial:
			var acc := Transform3D()
			var first := true
			for i in lay.size():
				var W: Dictionary = per[i]
				if not W.has(s) or not W.has(t):
					continue
				var loc: Transform3D = _bare(W[t]).affine_inverse() * W[s]
				var L: Dictionary = lay[i]
				var w := 1.0 if first else (L.weights as PackedFloat32Array)[s - 1]
				if not first and (not (int(L.mask) >> (s - 1)) & 1 or w <= 0.0):
					continue
				if first:
					acc = loc
				else:
					var q := acc.basis.get_rotation_quaternion().slerp(loc.basis.get_rotation_quaternion(), w)
					acc = Transform3D(Basis(q), acc.origin.lerp(loc.origin, w))
				first = false
			if not first:
				_wstat(key + " blend", acc, game)
	for bone in rests:
		(rig.skel as Skeleton3D).set_bone_rest(bone, rests[bone])


## Maxi's buki_2 (a chain spring's child on buki_1, the chain's first joint, which keeps the clip pose) under the springs'
## weight w (+0xbe4, the context's +0x24, or +0x2604, which HitReact.spring_modes writes alike; SwingSystem._chain_commit): the
## game's slot is FUN_00101938 (the clip pose, the springs' matrix, w), whose origin is linear, so in buki_1's frame the springs'
## origin is clip + (game - clip) / w.  FUN_001ced30 puts that origin on the first spring's particle, which the commit keeps at
## its length from buki_1's origin: |origin| equals the full-weight frames' |game| (the link's length).  The clip pose is the
## port's own `port_local` (the weapon on its held parent at the held offset, the "port" key of _check_weapons; equal to the
## game where w is 0); the leg pass's lift on the local comes off first (_leg_lift).  Needs no particles: any capture with
## Maxi's weapon slots.  Regression: the layers' slot (the "table" key, 4.6 mm off Maxi's buki_2 there) put the springs'
## origin 0.03 m off the link in the median and metres at the p90 (the division by w), which read as an open question.
func _spring_mix(b: EeMem, f: int, cur: int, port_local: Transform3D, lift: float) -> void:
	var at := HitReact.SPRING_WEIGHT if _captured(HitReact.SPRING_WEIGHT, 4) else HitReact.SPRING_EASED   # equal (spring_modes)
	var w := b.f32(f + at)
	var gt := game_matrix(b, f, cur, FighterFx.WEAPON_FIRST)
	var gs := game_matrix(b, f, cur, FighterFx.WEAPON_FIRST + 1)
	if absf(gt.basis.determinant()) < 1e-6 or absf(gs.basis.determinant()) < 1e-6:
		return
	var game := (_bare(gt).affine_inverse() * gs).origin - Vector3(0.0, lift, 0.0)
	var id := b.s16(f + WeaponTable.F_LAYER_ID)
	if not spring_mix.has(id):
		spring_mix[id] = {full = [], partial = [], weights = []}
	var mix: Dictionary = spring_mix[id]
	if w >= 0.9999:
		(mix.full as Array).append(game.length())
	elif w > 0.05:                                  # below, the division by w magnifies the capture's float noise
		var clip := port_local.origin
		(mix.partial as Array).append((clip + (game - clip) / w).length())
		(mix.weights as Array).append(w)


## Per chained weapon (Maxi 0x4: the link 0.2 m, Ivy 0xb: 0.175 m, SwingSystem._chain_springs): the springs' origin of the
## partial-weight frames on the link the full-weight frames show.
func _spring_report() -> void:
	for id in spring_mix:
		var full: Array = spring_mix[id].full
		var part: Array = spring_mix[id].partial
		if full.is_empty() or part.is_empty():
			continue
		var link := _median(full)
		var off := part.map(func(x: float) -> float: return absf(x - link))
		var ws: Array = spring_mix[id].weights
		print("  buki_2 of 0x%x under the springs: the link %.4f m (median of %d full-weight frames, p90 off it %.4f); %d partial-weight frames (w %.2f .. %.2f): the springs' origin off the link median %.4f p90 %.4f max %.4f m"
				% [id, link, full.size(), _pct(full.map(func(x: float) -> float: return absf(x - link)), 0.9), part.size(), ws.min(),
				ws.max(), _median(off), _pct(off, 0.9), off.max()])
		# 2026-12-07, the clip pose the port's own (the held weapon), per fighter: motion_joints1.json (Maxi 159 frames, Ivy 46)
		# and motion_joints6.json 0.0000 m median and p90 off the link (the layers' slot with both fighters' 205 frames pooled
		# gave 0.03 m median, metres at the p90)
		check(_pct(off, 0.9) < 1e-3, "buki_2 of 0x%x under the springs: the springs' origin p90 %.4f m off the link" % [id, _pct(off, 0.9)])


## --joints captures (tools/motion_capture.py, `motion_joints6.json`): the chained weapon's joint springs (Maxi's buki_1 / buki_2,
## Ivy's buki_1 .. buki_9: SwingSystem's chain springs, formats/model.md 5.6 "Chained weapons") one step from the game's state,
## through the port's _chain_force / _chain_commit: each spring's particle, new particle and velocity of the frame before, this
## frame's mode / weight (fighter +0xbdc / +0xbe4; the frame before's leave the root 0.34 m off), the game's final slots of
## this frame as the parents and, for a child, its parent spring's particle as the game left it.  Kept per spring in bone
## order (keys by the fighter id): `particle` every particle after the pass in the clip branch (mode 0 or weight 0: a child
## puts its parent's particle on its own origin), `root` the root's in the physics branch, a child's `anchor` (+0x00, in the
## parent's frame) and `tip` (its particle at its slot's tip, the blend's), `rest` (+0x20) against the record's; at full
## weight `phys` (the physics matrix against the game's slot); at a partial weight every child whose table parent is its spring
## parent (`_clip_chain`): `blend` the port's commit at the weight on its own clip pose against the game's slot (`blend end`:
## its particle against the game's) and `clip` the clip pose the game blended, recovered from its slot, the physics matrix and
## the weight (FUN_00101938 lerps the origin), against the port's.
func _joint_step(a: EeMem, b: EeMem, f: int, side: int, cur: int, ports: Dictionary, lift: float) -> void:
	var addrs: Array = joint_addrs.get(side, [])
	if addrs.is_empty() or joint_globals == null:
		return
	var at := {}                                # bone -> object
	for x in addrs:
		if b.u32(int(x) + J_VTABLE) != JOINT_VT or a.u32(int(x) + J_VTABLE) != JOINT_VT:
			return
		at[b.s16(int(x) + 0x10)] = int(x)
	var sw := _joint_swing(b, f)
	if sw == null or sw.springs.size() != at.size():
		return
	var id := "0x%x" % b.s16(f + WeaponTable.F_LAYER_ID)
	var g := joint_globals
	sw.c1 = g.f32(G_C1)
	sw._floor = g.f32(G_FLOOR)
	sw.paused = g.u32(G_PAUSE) != 0
	var mode := b.u32(f + HitReact.SPRING_MODE)
	var w := b.f32(f + HitReact.SPRING_WEIGHT)
	var physics := mode != 0 and w > SwingSystem.EPS
	sw.chain_mode = mode
	var game := {}                                  # bone -> the game's final slot, unscaled (the pass divides the weapon scale out)
	var mats := []
	mats.resize(32)
	mats.fill(Transform3D.IDENTITY)
	for bone in at:
		game[bone] = _bare(game_matrix(b, f, cur, int(bone) + 2))
		mats[bone] = game[bone]
	var v := func(m: EeMem, x: int) -> Vector3: return Vector3(m.f32(x), m.f32(x + 4), m.f32(x + 8))
	var port := {}                                  # bone -> the port's particle after the pass
	var order: Array = at.keys()
	order.sort()
	var clips := _clip_chain(game, order, sw, ports, lift)
	var kind := 0 if not physics else (1 if w >= 0.9999 else 2)
	joint_frames[kind] += 1
	for bone in order:
		var x: int = at[bone]
		var s: SwingSystem.Spring = sw.springs.filter(func(o: SwingSystem.Spring) -> bool: return o.bone == bone)[0]
		var p: SwingSystem.Spring = sw.springs[s.parent_spring] if s.parent_spring >= 0 else null
		var start := func() -> void:                # the spring as the frame before left it, its parent's particle as this one's
			s.P = v.call(a, x + 0x60)
			s.N = v.call(a, x + 0x70)
			s.V = v.call(a, x + 0x80)
			if p != null and physics:
				p.N = v.call(b, int(at[p.bone]) + 0x60)
				p.P = p.N
			sw._chain_force(s)
		start.call()
		sw.chain_weight = 1.0 if physics else w       # the physics matrix alone
		sw._chain_commit(s, mats)
		port[bone] = s.P
		if p != null and not physics:               # the clip branch puts the parent's particle on this joint's origin
			port[p.bone] = p.P
		var rest := Quaternion(b.f32(x + 0x20), b.f32(x + 0x24), b.f32(x + 0x28), b.f32(x + 0x2c))
		_jerr("rest", id, rest.angle_to(s.rest.get_rotation_quaternion()) if rest.is_normalized() else 9.0)
		if p != null and physics:
			var slot: Transform3D = game[bone]
			var phys: Transform3D = mats[bone]
			_jerr("tip", id, (v.call(b, x + 0x60) - (slot.origin + slot.basis.x * s.length)).length())
			_jerr("anchor", id, (s.t - v.call(b, x)).length())
			if kind == 1:
				_jerr("phys pos", id, (phys.origin - slot.origin).length())
				_jerr("phys rot", id, _rot_off(phys.basis, slot.basis))
			elif clips.has(bone):
				var mine: Transform3D = clips[bone]
				start.call()
				sw.chain_weight = w
				mats[bone] = mine
				sw._chain_commit(s, mats)
				_jerr("blend pos", id, ((mats[bone] as Transform3D).origin - slot.origin).length())
				_jerr("blend rot", id, _rot_off((mats[bone] as Transform3D).basis, slot.basis))
				_jerr("blend end", id, (s.P - v.call(b, x + 0x60)).length())
				_jerr("clip", id, ((slot.origin - phys.origin * w) / (1.0 - w) - mine.origin).length())
				blended[bone] = int(blended.get(bone, 0)) + 1
			else:
				unblended[bone] = int(unblended.get(bone, 0)) + 1
		mats[bone] = game[bone]                      # the next joint hangs from the game's final slot
	for bone in order:                              # the particles after the pass
		var s: SwingSystem.Spring = sw.springs.filter(func(o: SwingSystem.Spring) -> bool: return o.bone == bone)[0]
		if not physics or s.parent_spring < 0:
			_jerr("particle" if not physics else "root", id, (port[bone] - v.call(b, int(at[bone]) + 0x60)).length())


## The joints' clip pose of a frame, the matrices the evaluator leaves the pass: the root's is its final slot (its commit keeps
## it); a child hangs from its table parent's clip pose, not from the parent's blended slot, at the port's held local (`ports`:
## slot -> [table parent slot, local]), which the leg pass lifted by `lift` along the parent's y (_leg_lift).  Only the children
## whose table parent is their spring parent, up to the first that is not.
func _clip_chain(game: Dictionary, order: Array, sw: SwingSystem, ports: Dictionary, lift: float) -> Dictionary:
	var out := {}
	var done := {}                                  # bone -> its clip pose, the root's included
	for bone in order:                              # parents first
		var s: SwingSystem.Spring = sw.springs.filter(func(o: SwingSystem.Spring) -> bool: return o.bone == bone)[0]
		if s.parent_spring < 0:
			done[bone] = game[bone]
			continue
		var p: int = sw.springs[s.parent_spring].bone
		if not done.has(p) or not ports.has(bone + 2) or int(ports[bone + 2][0]) != p + 2:
			continue
		var local: Transform3D = ports[bone + 2][1]
		done[bone] = (done[p] as Transform3D) * Transform3D(local.basis.orthonormalized(), local.origin + Vector3(0.0, lift, 0.0))
		out[bone] = done[bone]
	return out


func _jerr(kind: String, id: String, e: float) -> void:
	var key := "%s %s" % [id, kind]
	if not joint_errs.has(key):
		joint_errs[key] = []
	(joint_errs[key] as Array).append(e)


## The joint springs of the weapon fighter `f` draws (its glb's extras.sc3_weapon.swing.joints at their engine bones), as a
## SwingSystem of the chained weapons' fighter id (fighter +0x2324); null for another weapon.
func _joint_swing(m: EeMem, f: int) -> SwingSystem:
	var path := _worn_path(m, f)
	var key := "%s %d" % [path, m.s16(f + WeaponTable.F_LAYER_ID)]
	if not joint_swings.has(key):
		var wx: Dictionary = BoutHarness.glb_extras(path).get("sc3_weapon", {})
		var sw: SwingSystem = null
		if not wx.is_empty() and not (wx.swing.joints as Array).is_empty():
			var ids := WeaponAttach.engine_ids(wx.bones, 0)
			var joints := []
			for rec in wx.swing.joints:
				var r: Dictionary = (rec as Dictionary).duplicate(true)
				r["bone"] = ids[int(r.bone)]
				if int(r.parent_bone) != WeaponAttach.NO_PARENT:
					r["parent_bone"] = ids[int(r.parent_bone)]
				joints.append(r)
			sw = SwingSystem.new({"springs": [], "colliders": [], "joints": joints}, m.s16(f + WeaponTable.F_LAYER_ID))
		joint_swings[key] = sw
	return joint_swings[key]


func _joint_report() -> void:
	if joint_errs.is_empty():
		return
	print("  joint springs (--joints): %d frames in the clip branch, %d at full weight, %d at a partial weight" % joint_frames)
	print("    blends checked by bone: %s; without a clip pose: %s" % [blended, unblended])
	check(unblended.is_empty(), "every child joint's blend checked at a partial weight (without a clip pose: %s)" % [unblended])
	var keys := joint_errs.keys()
	keys.sort()
	for key in keys:
		var e: Array = joint_errs[key]
		print("    %s: median %.6f p90 %.6f max %.6f (%d)" % [key, _median(e), _pct(e, 0.9), e.max(), e.size()])
		# 2026-12-07 on motion_joints6.json (Maxi vs Ivy, both sides): every key's max <= 2.5e-5 (metres; the rotations' basis
		# distance), the float32 steps of the EE's VU0 against Godot's
		check(e.max() < 1e-4, "joint springs %s: max %.6f" % [key, e.max()])


## Weapon slot `s` is a chain spring's child that the springs move after the pose this frame (SwingSystem._chain_commit: the
## clip pose blended toward the physics by the weight fighter +0x2604, HitReact.spring_modes; the chain's first joint keeps the
## clip pose): Ivy's / Aurelia's buki_2 .. buki_9, Maxi's / Li Long's buki_2 [C capture: motion_joints1.json, every key of
## both 0.0000 m with the weight 0, metres off with it on].
static func _swung(m: EeMem, f: int, s: int) -> bool:
	var id := m.s16(f + WeaponTable.F_LAYER_ID)
	if s <= 23 or not id in SwingSystem.CHAIN_IVY + SwingSystem.CHAIN_MAXI or (id == 0x51 and s > 24):
		return false
	return m.f32(f + HitReact.SPRING_EASED) > SwingSystem.EPS


static func _extras(scene: Node) -> Dictionary:
	if scene == null:
		return {}
	for n in [scene] + scene.find_children("*", "", true, false):
		var ex: Dictionary = n.get_meta("extras", {})
		if ex.has("sc3_clip_yaw") or ex.has("sc3_clip_slots") or ex.has("sc3_kh11") or ex.has("sc3_ik"):
			return ex
	return {}


static func _pct(a: Array, q: float) -> float:
	if a.is_empty():
		return INF
	var b := a.duplicate()
	b.sort()
	return b[mini(int(b.size() * q), b.size() - 1)]


## The per-component median of Vector3 samples.
static func _median_vec(smp: Array) -> Vector3:
	var med := Vector3.ZERO
	for c in 3:
		var v := []
		for o in smp:
			v.append((o as Vector3)[c])
		med[c] = _median(v)
	return med


static func _median(a: Array) -> float:
	if a.is_empty():
		return INF
	var b := a.duplicate()
	b.sort()
	return b[b.size() / 2]


## A tiny rig: place > root_motion > body > Skeleton3D {mune1 > mune2 > kubi > atama, koshi}; engine bones 0..3 and 12.
func _tiny(extra := []) -> Dictionary:
	var place := Node3D.new()
	var root := Node3D.new()
	root.name = "root_motion"
	place.add_child(root)
	var body := Node3D.new()
	root.add_child(body)
	var sk := Skeleton3D.new()
	body.add_child(sk)
	for nm in ["mune1", "mune2", "kubi", "atama", "koshi", "buki_1"] + extra:
		sk.add_bone(nm)
	sk.set_bone_parent(1, 0)
	sk.set_bone_parent(2, 1)
	sk.set_bone_parent(3, 2)
	for b in [1, 2, 3]:
		sk.set_bone_rest(b, Transform3D(Basis.IDENTITY, Vector3(0.12, 0, 0)))
		sk.set_bone_pose_position(b, Vector3(0.12, 0, 0))
	var lib := AnimationLibrary.new()
	var mk := func(name: String, qs: Dictionary, height: float) -> void:
		var a := Animation.new()
		a.length = 1.0
		var t := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(t, NodePath("fighter/root_motion"))
		a.position_track_insert_key(t, 0.0, Vector3(0, height, 0))
		for nm in qs:
			var r := a.add_track(Animation.TYPE_ROTATION_3D)
			a.track_set_path(r, NodePath("fighter/root_motion/body/Skeleton3D:" + nm))
			a.rotation_track_insert_key(r, 0.0, qs[nm])
		lib.add_animation(StringName(name), a)
	var q1 := Quaternion(Vector3.BACK, 0.3)
	var q2 := Quaternion(Vector3.BACK, 0.3 + PI)      # koshi's axes opposite mune1's, as in the models
	mk.call("clip_000", {mune1 = q1, koshi = q2, buki_1 = q1}, 1.0)
	var lib_a: Animation = lib.get_animation(&"clip_000")
	var wp := lib_a.add_track(Animation.TYPE_POSITION_3D)    # the sword held 0.5 m in front of the root
	lib_a.track_set_path(wp, NodePath("fighter/root_motion/body/Skeleton3D:buki_1"))
	lib_a.position_track_insert_key(wp, 0.0, Vector3(0, 1.0, 0.5))
	mk.call("clip_001", {mune1 = Quaternion(Vector3.BACK, -0.5), koshi = Quaternion(Vector3.RIGHT, 0.9),
			buki_1 = Quaternion(Vector3.BACK, -0.5)}, 0.8)
	var up := Quaternion(Vector3.RIGHT, PI / 2.0)      # the spine's x-y plane horizontal (z up), as the look expects
	mk.call("clip_002", {mune1 = up, koshi = up * Quaternion(Vector3.BACK, PI)}, 1.0)
	var bones := ["mune1", "mune2", "kubi", "atama", "", "", "", "", "", "", "", "", "koshi"]
	var pose := FighterPose.new(sk, root, lib, null, bones)
	return {place = place, root = root, sk = sk, pose = pose, q1 = q1, q2 = q2, lib = lib}


static func _layer(l: int, clip: int, w := 1.0) -> Dictionary:
	var ws := PackedFloat32Array()
	ws.resize(31)
	ws.fill(w)
	return {layer = l, bank = 0, clip = clip, time = 0.0, mask = 0x7fffffff, weights = ws, axes = Vector3.ONE, yaw = 0.0}


## Regression for `_joint_step`'s partial-weight check: it blended buki_2 only, so Ivy's buki_3 .. buki_9 went unchecked.  Every
## child gets a clip pose, hung from its parent's clip pose (not the game's blended slot), with the leg pass's lift on each local;
## a child on another table parent and the joints below it get none.
func _clip_chain_unit() -> void:
	var joints := []
	for i in 4:
		joints.append({"bone": 21 + i, "name": "buki_%d" % (i + 1), "parent": "buki_%d" % i if i else null,
				"parent_bone": 20 + i if i else 255, "t": [0.19, 0.0, 0.0], "rest": [0.0, 0.0, 0.0, 1.0]})
	var sw := SwingSystem.new({"springs": [], "colliders": [], "joints": joints}, 0xb)
	var turn := Basis(Vector3.BACK, PI / 2.0)                     # a link turns its child's x to y
	var game := {21: Transform3D(Basis.IDENTITY, Vector3(1.0, 2.0, 0.0)),
			22: Transform3D(Basis.IDENTITY, Vector3(9.0, 9.0, 9.0)),   # the blended slots: no parent of a clip pose
			23: Transform3D(Basis.IDENTITY, Vector3(9.0, 9.0, 9.0)), 24: Transform3D.IDENTITY}
	var ports := {24: [23, Transform3D(turn, Vector3(0.2, 0.0, 0.0))], 25: [24, Transform3D(Basis.IDENTITY, Vector3(0.3, 0.0, 0.0))],
			26: [25, Transform3D.IDENTITY]}
	var out := _clip_chain(game, [21, 22, 23, 24], sw, ports, 0.1)
	check(out.keys() == [22, 23, 24], "every child has a clip pose (%s)" % [out.keys()])
	check((out.get(22, Transform3D()) as Transform3D).origin.is_equal_approx(Vector3(1.2, 2.1, 0.0)), "buki_2 on the root, lifted")
	check((out.get(23, Transform3D()) as Transform3D).origin.is_equal_approx(Vector3(1.1, 2.4, 0.0)),
			"buki_3 on buki_2's clip pose, lifted in its frame (%s)" % [(out.get(23, Transform3D()) as Transform3D).origin])
	ports[25] = [1, ports[25][1]]                                # another table parent
	check(_clip_chain(game, [21, 22, 23, 24], sw, ports, 0.0).keys() == [22], "none from the first other parent down")


func _units() -> void:
	_clip_chain_unit()
	var r := _tiny()
	var pose: FighterPose = r.pose
	var sk: Skeleton3D = r.sk
	# the clip's base turn goes to the root's children (mune1, koshi); the root stays unturned
	pose.clip_yaw = [{"clip_000": 0.5}, {}, {}]
	pose.apply([_layer(0, 0)])
	var half := Quaternion(Vector3.UP, PI)
	check(sk.get_bone_pose_rotation(0).is_equal_approx(half * r.q1), "base turn into mune1")
	check(sk.get_bone_pose_rotation(4).is_equal_approx(half * r.q2), "base turn into koshi")
	check((r.root as Node3D).basis.is_equal_approx(Basis.IDENTITY), "root unturned")
	# regression (the viewer: the swords left behind after a turned move): the weapon bones turn with the body
	check(sk.get_bone_pose_rotation(5).is_equal_approx(half * r.q1)
			and sk.get_bone_pose_position(5).is_equal_approx(Vector3(0, 1.0, -0.5)), "the weapon turns with the body (%s)"
			% sk.get_bone_pose_position(5))
	# regression (the viewer: the sword left in the stand's place while a walk / attack layer moved the hands): the weapon
	# bones, unnamed in the fighter's bone list, are slots 23.. (buki_1 = 23) and blend with the extra layers
	check(pose.slot_of[5] == 23, "buki_1 is slot 23 (%d)" % pose.slot_of[5])
	pose.clip_yaw = [{}, {}, {}]
	pose.apply([_layer(0, 0), _layer(1, 1)])
	check(sk.get_bone_pose_rotation(5).is_equal_approx(Quaternion(Vector3.BACK, -0.5)), "the extra layer moves the weapon too")
	# regression (the viewer: the body drifting off its weapons while walking): a bone without a translation key goes back
	# to its rest offset every frame instead of keeping what last frame's smoothing / world step wrote
	sk.set_bone_pose_position(1, Vector3(5, 0, 0))
	pose.apply([_layer(0, 0)])
	check(sk.get_bone_pose_position(1).is_equal_approx(Vector3(0.12, 0, 0)), "untracked bone back at rest (%s)"
			% sk.get_bone_pose_position(1))
	# an extra layer blends only the slots its clip stores (koshi = slot 14 missing)
	pose.clip_yaw = [{}, {}, {}]
	pose.clip_slots = [{"clip_001": (1 << 1) | (1 << 2)}, {}, {}]
	pose.apply([_layer(0, 0), _layer(2, 1)])
	check(sk.get_bone_pose_rotation(0).is_equal_approx(Quaternion(Vector3.BACK, -0.5)), "extra layer sets mune1")
	check(sk.get_bone_pose_rotation(4).is_equal_approx(r.q2), "extra layer leaves koshi (not stored)")
	# hip scale on the root height, the anchored root's rotation
	pose.hip_scale = 0.96
	pose.root_basis = Basis(Vector3.RIGHT, 0.4)
	pose.apply([_layer(0, 0)])
	check(absf((r.root as Node3D).position.y - 0.96) < 1e-6, "hip scale on the root height")
	check((r.root as Node3D).basis.is_equal_approx(Basis(Vector3.RIGHT, 0.4)), "anchored root")
	# the evaluator's flags (FighterMotion.eval_flags): the scale on the whole translation, on none of it (0x10), on the height
	# alone (0x20; regression: the console's scenes stood their fighters at x / z times the hip scale)
	for want in [[FighterPose.EVAL_ROOT_KEPT, 0.96, 0.96], [FighterPose.EVAL_ROOT_UNSCALED, 1.0, 1.0], [FighterPose.EVAL_ROOT_HEIGHT, 1.0, 0.96]]:
		pose.eval_flags = want[0]
		check(pose._root_ground(_layer(0, 0), Vector3(1.0, 1.0, -2.0), 0.0).is_equal_approx(Vector3(want[1], 0.0, -2.0 * want[1])),
				"flags 0x%x: the root's x / z x %.2f" % [want[0], want[1]])
		pose.apply([_layer(0, 0)])
		check(absf((r.root as Node3D).position.y - want[2]) < 1e-6, "flags 0x%x: its height x %.2f" % [want[0], want[2]])
	pose.eval_flags = FighterPose.EVAL_ROOT_GROUND
	pose.root_basis = null
	pose.hip_scale = 1.0
	# the look: a target to the fighter's side turns mune1 about its own x and koshi back, limited to 20 degrees
	pose.clip_slots = [{}, {}, {}]
	var pl: Node3D = r.place
	pl.transform = Transform3D.IDENTITY
	pose.look_state = {c12 = 0, c14 = 0, c18 = 0.0, c1c = 0.0, c20 = 0.0}
	var before := Quaternion.IDENTITY
	var tgt := Vector3.ZERO
	for i in 60:
		pose.apply([_layer(0, 2)])
		before = sk.get_bone_pose_rotation(0)
		var head := FighterPose._world_of(sk) * pose.bone_pose_global(3)
		tgt = head.origin + head.basis.y.normalized() * 3.0       # in the head's x-y plane, level: a pure yaw (e2 = 1/4)
		pose.look(tgt, true, 1.0, 0.2, 0.0417)
	var turn := before.inverse() * sk.get_bone_pose_rotation(0)
	check(absf(turn.get_axis().dot(Vector3.RIGHT)) > 0.99, "mune1 turns about its x: %s" % turn.get_axis())
	check(turn.get_angle() <= 0.055555552 * TAU + 1e-4, "mune1's turn limited to 20 degrees: %f" % rad_to_deg(turn.get_angle()))
	check(turn.get_angle() > 0.01, "mune1 turns at all")
	check(absf(float(pose.look_state.c1c)) > 0.0, "the yaw state eases")
	pose.look(tgt, false, 1.0, 0.2, 0.0417)
	check(float(pose.look_state.c1c) == 0.0, "off zeroes the yaw state")
	(r.place as Node).free()
	_chained_weapons()
	_chain_blend()
	_weapon_blend()
	_world_slots()
	_table_weapons()
	_kept_chain()
	_joint_walks()
	_ik_walks()
	_placement_byte()
	_scaled_bones()
	_empty_slots()
	_glb_keys()
	_frame_keys()
	_root_in_vu()


## A whole frame's sample is that frame's key: the imported key times lie up to 1.4e-5 frames off, and Godot's interpolation mixed that
## share of the next key in (docs/formats/animation.md 2.3 "The pose's arithmetic").  Between frames the two keys blend; before the
## first and past the last frame the end keys stay.  Regression: past the last one a key beyond the track's end was read.
func _frame_keys() -> void:
	var a := Animation.new()
	var tp := a.add_track(Animation.TYPE_POSITION_3D)
	var tr := a.add_track(Animation.TYPE_ROTATION_3D)
	var sparse := a.add_track(Animation.TYPE_POSITION_3D)
	var n := 5
	var at := func(k: int) -> Vector3: return Vector3(3.0 * k, -7.0 * k, 100.0 * (k % 2))
	var turn := func(k: int) -> Quaternion: return Quaternion(Vector3.UP, 0.7 * k)
	for k in n:
		var t := (k + (1.3e-5 if k % 2 else -1.3e-5) * (1 if k else 0)) / FighterPose.FPS
		a.position_track_insert_key(tp, t, at.call(k))
		a.rotation_track_insert_key(tr, t, turn.call(k))
	a.position_track_insert_key(sparse, 0.0, Vector3.ZERO)
	a.position_track_insert_key(sparse, (n - 1) / FighterPose.FPS, Vector3(4, 0, 0))
	a.length = (n - 1) / FighterPose.FPS
	for k in n:
		var t := k / FighterPose.FPS
		check(FighterPose.pos_at(a, tp, t) == at.call(k) and FighterPose.rot_at(a, tr, t) == turn.call(k), "frame %d is its key: %s"
				% [k, FighterPose.pos_at(a, tp, t)])
	check(a.position_track_interpolate(tp, 2 / FighterPose.FPS) != at.call(2), "Godot's own sample is off it (else this checks nothing)")
	var mid := FighterPose.pos_at(a, tp, 1.25 / FighterPose.FPS)
	check(mid.distance_to((at.call(1) as Vector3).lerp(at.call(2), 0.25)) < 1e-4, "between two frames a blend: %s" % mid)
	check(FighterPose.rot_at(a, tr, 1.25 / FighterPose.FPS).is_equal_approx((turn.call(1) as Quaternion).slerp(turn.call(2), 0.25)), "a turn's too")
	for t: float in [-0.4, 3.7, 4.0, 4.3, 4.8, 9.0]:
		var want: Vector3 = at.call(0) if t < 0.0 else at.call(n - 1) if t >= n - 1 else (at.call(3) as Vector3).lerp(at.call(4), t - 3.0)
		var got := FighterPose.pos_at(a, tp, t / FighterPose.FPS)
		check(got.distance_to(want) < 1e-3, "at %.1f of 4 frames: %s, not %s" % [t, got, want])
		check(FighterPose.rot_at(a, tr, t / FighterPose.FPS).is_finite(), "a turn at %.1f" % t)
	check(FighterPose.pos_at(a, sparse, 2 / FighterPose.FPS).is_equal_approx(Vector3(2, 0, 0)), "a track without a key a frame: Godot's sample")


## The root node's height on the VU: the stored short x the unit, x the layer's axis scale, x the hip scale, each product cut toward
## zero; and the placement's rows, whose cosine of the turns 0 about x and z is 0x3f800001.
func _root_in_vu() -> void:
	var r := _tiny()
	var pose: FighterPose = r.pose
	pose.hip_scale = 0.96
	var h := EeMem.f(1.0)
	var layer := _layer(0, 0)
	layer.axes = Vector3(1.0, 0.7, 1.0)
	pose.apply([layer])
	var want := StageAnim.chop(StageAnim.chop(h * EeMem.f(0.7)) * EeMem.f(0.96))
	check((r.root as Node3D).position.y == want and want != EeMem.f(0.7 * 0.96), "the root's height %.9f, the VU's %.9f"
			% [(r.root as Node3D).position.y, want])
	(r.place as Node).free()
	var b := FighterRig.placement_basis(0.0)
	check(b.x.x == VuTrig.word(0x3f800002) and b.y.y == b.x.x and b.z.z == b.x.x, "the rows of no turn: %.9f" % b.y.y)
	for f: float in [0.0, 0.1, -0.37]:
		check(FighterRig.placement_basis(f).is_equal_approx(Basis(Vector3.UP, f * TAU)), "a turn of %.2f about y" % f)
	var q := FighterPose.turn_about_y(0.15)
	check(q.is_equal_approx(Quaternion(Vector3.UP, 0.15 * TAU)), "the body's turn: %s" % q)


## Regression (Night Terror's wings torn at the first link while the look turned mune2, formats/animation.md 2.4): a weapon
## bone whose clip parent is another weapon bone (the wing links, Ivy's whip) follows that bone's final pose, as the game's
## weapon slot = its parent slot's final matrix x the clip local; the parent is placed before the child whatever the order of
## extras.sc3_clip_parents.
func _chained_weapons() -> void:
	var r := _tiny(["buki_2", "buki_3"])
	var pose: FighterPose = r.pose
	var sk: Skeleton3D = r.sk
	root.add_child(r.place)                                     # in the tree: the skeleton's global poses follow
	var a := Animation.new()
	a.length = 1.0
	var keys := {mune1 = [Vector3.ZERO, Quaternion(Vector3.BACK, 0.3)],
			buki_2 = [Vector3(0.3, 1.2, 0.2), Quaternion(Vector3.RIGHT, 0.4)],
			buki_3 = [Vector3(0.3, 0.8, 0.25), Quaternion(Vector3.UP, 0.2)]}
	for nm in keys:
		var path := NodePath("fighter/root_motion/body/Skeleton3D:" + nm)
		var q := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(q, path)
		a.rotation_track_insert_key(q, 0.0, keys[nm][1])
		if nm != "mune1":
			var t := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(t, path)
			a.position_track_insert_key(t, 0.0, keys[nm][0])
	(r.lib as AnimationLibrary).add_animation(&"clip_003", a)
	check(pose.slot_of[6] == 24 and pose.slot_of[7] == 25, "buki_2 / buki_3 are slots 24 / 25")
	# buki_3 hangs on buki_2 (engine bone 22), buki_2 on mune2 (engine bone 1); the child listed first
	pose.clip_parents = [{"clip_003": {"buki_3": 22, "buki_2": 1}}, {}, {}, {}, {}, {}]
	pose.apply([_layer(0, 3)])
	sk.force_update_all_bone_transforms()
	var rel2 := sk.get_bone_global_pose(1).affine_inverse() * sk.get_bone_global_pose(6)
	var rel3 := sk.get_bone_global_pose(6).affine_inverse() * sk.get_bone_global_pose(7)
	var tip := sk.get_bone_global_pose(7).origin
	sk.set_bone_pose_rotation(1, Quaternion(Vector3.RIGHT, 0.5) * sk.get_bone_pose_rotation(1))   # the look turns mune2
	pose.place_weapons()
	var now2 := sk.get_bone_global_pose(1).affine_inverse() * sk.get_bone_global_pose(6)
	var now3 := sk.get_bone_global_pose(6).affine_inverse() * sk.get_bone_global_pose(7)
	check(now2.origin.distance_to(rel2.origin) < 1e-5, "buki_2 stays on the turned mune2 (%s vs %s)" % [now2.origin, rel2.origin])
	check(now3.origin.distance_to(rel3.origin) < 1e-5 and now3.basis.x.distance_to(rel3.basis.x) < 1e-5,
			"buki_3 stays on the moved buki_2 (%s vs %s)" % [now3.origin, rel3.origin])
	check(sk.get_bone_global_pose(7).origin.distance_to(tip) > 0.05, "the chain's end moves with mune2's turn")
	# regression (review): a joint whose last layer chains it to another joint keeps its offset from the globals, not the local on
	# a body bone that a lower layer's '<bone>_local' track left (layer 0 puts buki_2 on mune2, layer 1 on buki_1)
	var mk := func(name: String, keys2: Dictionary) -> void:
		var c := Animation.new()
		c.length = 1.0
		for nm in keys2:
			var path := NodePath(("fighter/" + nm) if nm.ends_with("_local") else ("fighter/root_motion/body/Skeleton3D:" + nm))
			var q2 := c.add_track(Animation.TYPE_ROTATION_3D)
			c.track_set_path(q2, path)
			c.rotation_track_insert_key(q2, 0.0, keys2[nm][1])
			var t2 := c.add_track(Animation.TYPE_POSITION_3D)
			c.track_set_path(t2, path)
			c.position_track_insert_key(t2, 0.0, keys2[nm][0])
		(r.lib as AnimationLibrary).add_animation(StringName(name), c)
	mk.call("clip_004", {buki_2 = [Vector3(0.3, 1.2, 0.2), Quaternion(Vector3.RIGHT, 0.4)],
			buki_2_local = [Vector3(0.5, 0, 0), Quaternion.IDENTITY]})
	mk.call("clip_005", {buki_1 = [Vector3(0.2, 1.0, 0.4), Quaternion.IDENTITY], buki_2 = [Vector3(0.2, 0.6, 0.4), Quaternion.IDENTITY]})
	pose.clip_parents = [{"clip_004": {"buki_2": 1}, "clip_005": {"buki_2": 21}}, {}, {}, {}, {}, {}]
	pose.apply([_layer(0, 4), _layer(1, 5)])
	sk.force_update_all_bone_transforms()
	var g2 := sk.get_bone_global_pose(6).origin
	pose.place_weapons()
	check(sk.get_bone_global_pose(6).origin.distance_to(g2) < 1e-5, "buki_2 chained by the top layer stays where the layers put it (%s vs %s)"
			% [sk.get_bone_global_pose(6).origin, g2])
	(r.place as Node).free()


## Regression (formats/animation.md 2.3, the open [L] of 2026-12-06): under two clips a chained joint took its offset from the
## parent joint out of the blended body-relative poses; the game blends each layer's own offset (the wing links of
## nt_ring_vm2.json: 2.7 .. 3.9 mm off before, 0 after).  Two clips with other links, the top layer at weight 0.5; the links
## carry a weapon scale (the joints' node scale), which the offset in metres is not to take.
func _chain_blend() -> void:
	var r := _tiny(["buki_2", "buki_3"])
	var pose: FighterPose = r.pose
	var sk: Skeleton3D = r.sk
	root.add_child(r.place)
	const SCALE := 1.15
	for b in [6, 7]:
		sk.set_bone_pose_scale(b, Vector3.ONE * SCALE)
	var keys := [{buki_2 = [Vector3(0.3, 1.2, 0.2), Quaternion(Vector3.RIGHT, 0.4)],
			buki_3 = [Vector3(0.3, 0.8, 0.25), Quaternion(Vector3.UP, 0.2)]},
			{buki_2 = [Vector3(0.1, 1.0, 0.4), Quaternion(Vector3.BACK, 1.0)],
			buki_3 = [Vector3(0.6, 0.9, 0.1), Quaternion(Vector3.RIGHT, -0.7)]}]
	var locals := []
	for i in 2:
		var a := Animation.new()
		a.length = 1.0
		for nm in keys[i]:
			var path := NodePath("fighter/root_motion/body/Skeleton3D:" + nm)
			var q := a.add_track(Animation.TYPE_ROTATION_3D)
			a.track_set_path(q, path)
			a.rotation_track_insert_key(q, 0.0, keys[i][nm][1])
			var t := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(t, path)
			a.position_track_insert_key(t, 0.0, keys[i][nm][0])
		(r.lib as AnimationLibrary).add_animation(StringName("clip_%03d" % (6 + i)), a)
		var g2 := Transform3D(Basis(keys[i].buki_2[1]), keys[i].buki_2[0])
		locals.append(g2.affine_inverse() * Transform3D(Basis(keys[i].buki_3[1]), keys[i].buki_3[0]))
	pose.clip_parents = [{"clip_006": {"buki_3": 22, "buki_2": 1}, "clip_007": {"buki_3": 22, "buki_2": 1}}, {}, {}, {}, {}, {}]
	pose.apply([_layer(0, 6), _layer(1, 7, 0.5)])
	sk.force_update_all_bone_transforms()
	var bare := func(t: Transform3D) -> Transform3D: return Transform3D(t.basis.orthonormalized(), t.origin)
	var old: Transform3D = bare.call(sk.get_bone_global_pose(6)).affine_inverse() * sk.get_bone_global_pose(7)   # blended poses'
	pose.place_weapons()
	var g2: Transform3D = bare.call(sk.get_bone_global_pose(6))
	var g3 := sk.get_bone_global_pose(7)
	var l0: Transform3D = locals[0]
	var l1: Transform3D = locals[1]
	var want := g2 * Transform3D(Basis(l0.basis.get_rotation_quaternion().slerp(l1.basis.get_rotation_quaternion(), 0.5)),
			l0.origin.lerp(l1.origin, 0.5))
	var got3: Basis = g3.basis.orthonormalized()
	check(g3.origin.distance_to(want.origin) < 1e-5 and got3.x.distance_to(want.basis.x) < 1e-5
			and got3.y.distance_to(want.basis.y) < 1e-5, "the chained joint takes the layers' blended offset (%s, want %s)"
			% [g3.origin, want.origin])
	check(g3.basis.get_scale().is_equal_approx(Vector3.ONE * SCALE), "the joint keeps its weapon scale (%s)" % g3.basis.get_scale())
	check((g2 * old).origin.distance_to(want.origin) > 0.01, "the blended poses' offset differs (%s vs %s)"
			% [(g2 * old).origin, want.origin])
	(r.place as Node).free()


## The weapons against the pose blend (FighterPose.finish, then PoseBlend at the leg pass's end, formats/animation.md 2.3): the
## game places a weapon slot on its parent's final matrix first, then blends it on its own toward its last matrix, as every slot
## (motion_world1..6.json, nt_ring_vm2.json); placed on the blended parent instead, it would cut the arc the parent's turn makes.
## Regression (FighterRig.put_world_slots): the slots the world step left go onto the skeleton exactly, with the fighter's node
## already where the world step left it.  The bones went in less the root's horizontal move, the node moved after them, so the
## ground pass's height change (the lift the leg pass gives the array) stood on them twice.  A slot the blend left degenerate
## keeps the bone's own axes at its origin (PoseBlend.drawable).
func _world_slots() -> void:
	var place := Node3D.new()
	root.add_child(place)
	place.position = Vector3(1.0, 0.3, 2.0)                  # the node where the world step left the fighter (lifted 0.3)
	var sk := Skeleton3D.new()
	place.add_child(sk)
	for nm in ["mune1", "mune2", "buki_1"]:
		sk.add_bone(nm)
	sk.set_bone_parent(1, 0)
	sk.set_bone_parent(2, 1)
	sk.set_bone_pose_scale(2, Vector3.ONE * 1.1)          # the weapon scale stays on its bone
	sk.set_bone_pose_rotation(1, Quaternion(Vector3.UP, 0.4))
	var q2 := Quaternion(Vector3.BACK, 0.3)
	var q3 := Quaternion(Vector3.RIGHT, -0.7)
	var q23 := Quaternion(Vector3.UP, 1.2)
	var slots := {
		2: Transform3D(Basis(q2), Vector3(1.0, 1.4, 2.0)),
		3: Transform3D(Basis(), Vector3(1.05, 1.55, 2.1)),   # cancelled rows: the bone's own axes
		23: Transform3D(Basis(q23).scaled(Vector3.ONE * 1.1), Vector3(1.4, 1.2, 2.5)),
	}
	slots[3].basis = Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	var axes3 := Basis(q2) * Basis(Quaternion(Vector3.UP, 0.4))   # mune2's own local on mune1's new axes
	var after := func(s: int) -> Transform3D: return slots.get(s, Transform3D(Basis(q3), place.position))
	FighterRig.put_world_slots(sk, ["mune1", "mune2"], after)
	for s in slots:
		var b: int = 2 if s == 23 else s - 2
		var g := sk.global_transform * sk.get_bone_global_pose(b)
		check(g.origin.distance_to(slots[s].origin) < 1e-5, "world slot %d at %s, not %s" % [s, slots[s].origin, g.origin])
		var want: Basis = axes3 if s == 3 else slots[s].basis
		check((g.basis.orthonormalized().get_rotation_quaternion().angle_to(want.orthonormalized().get_rotation_quaternion())) < 1e-4,
				"world slot %d's axes" % s)
	check(sk.get_bone_pose_scale(2).is_equal_approx(Vector3.ONE * 1.1), "the weapon keeps its pose scale")
	place.free()


func _weapon_blend() -> void:
	var r := _tiny()
	var pose: FighterPose = r.pose
	var sk: Skeleton3D = r.sk
	var place: Node3D = r.place
	root.add_child(place)
	var a := Animation.new()
	a.length = 1.0
	var path := NodePath("fighter/root_motion/body/Skeleton3D:buki_1")
	var t := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(t, path)
	a.position_track_insert_key(t, 0.0, Vector3(0.3, 1.2, 0.2))
	var q := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(q, path)
	a.rotation_track_insert_key(q, 0.0, Quaternion(Vector3.RIGHT, 0.4))
	(r.lib as AnimationLibrary).add_animation(&"clip_003", a)
	pose.clip_yaw = [{}, {}, {}]
	pose.clip_parents = [{"clip_003": {"buki_1": 1}}, {}, {}, {}, {}, {}]  # buki_1 held by mune2
	var world := func(b: int) -> Transform3D: return sk.global_transform * sk.get_bone_global_pose(b)
	pose.apply([_layer(0, 3)])
	pose.finish()                                               # last frame
	var last_p: Transform3D = world.call(1)
	var last_w: Transform3D = world.call(5)
	var rel := last_p.affine_inverse() * last_w
	pose.apply([_layer(0, 3)])
	sk.set_bone_pose_rotation(1, Quaternion(Vector3.RIGHT, 0.5) * sk.get_bone_pose_rotation(1))   # the look turns mune2
	var cur_p: Transform3D = world.call(1)
	pose.finish()
	var m := EeMem.new()                                        # the two arrays: mune2 in slot 3, buki_1 in slot 23
	var f := MotionVM.P1
	m.alloc(f, MotionVM.FIGHTER_SIZE)
	var last_arr := f + WorldStep.ARRAYS
	var cur_arr := last_arr + WorldStep.ARRAY_STRIDE
	PoseBlend.set_slot(m, last_arr, place.global_transform)    # the placement (every array has one)
	PoseBlend.set_slot(m, cur_arr, place.global_transform)
	PoseBlend.set_slot(m, last_arr + WorldStep.SLOT * 3, last_p)
	PoseBlend.set_slot(m, last_arr + WorldStep.SLOT * 23, last_w)
	PoseBlend.set_slot(m, cur_arr + WorldStep.SLOT * 3, cur_p)
	PoseBlend.set_slot(m, cur_arr + WorldStep.SLOT * 23, world.call(5))
	m.w32(f + 0xb94, cur_arr)
	m.w32(f + PoseBlend.SOURCE, last_arr)
	m.w64(f + PoseBlend.MASK, 1 << 3 | 1 << 23 | 1)
	for k in WorldStep.SLOTS:
		m.wf(f + PoseBlend.WEIGHTS + 4 * k, 0.5)
	PoseBlend.run(m, f)
	var got := PoseBlend.get_slot(m, cur_arr + WorldStep.SLOT * 23)
	var want := PoseBlend.olerp(cur_p * rel, last_w, 0.5)
	var on_blended := PoseBlend.olerp(cur_p, last_p, 0.5) * rel
	check(got.origin.distance_to(want.origin) < 1e-4 and got.basis.x.distance_to(want.basis.x) < 1e-4,
			"the weapon placed, then blended on its own (%s, want %s)" % [got.origin, want.origin])
	check(want.origin.distance_to(on_blended.origin) > 0.01, "the two orders differ here (%s vs %s)" % [want.origin, on_blended.origin])
	place.free()


## A one-key clip `name` in `lib`: {node: [position or null, rotation]}, a skeleton bone or a weapon's '<bone>_local' node.
static func _clip(lib: AnimationLibrary, name: String, keys: Dictionary) -> void:
	var a := Animation.new()
	a.length = 1.0
	for nm in keys:
		var path := NodePath(("fighter/" + nm) if String(nm).ends_with(FighterPose.LOCAL_SUFFIX)
				else ("fighter/root_motion/body/Skeleton3D:" + nm))
		if keys[nm][0] != null:
			var t := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(t, path)
			a.position_track_insert_key(t, 0.0, keys[nm][0])
		var q := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(q, path)
		a.rotation_track_insert_key(q, 0.0, keys[nm][1])
	lib.add_animation(StringName(name), a)


static func _near(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) < 1e-5 and _rot_off(a.basis, b.basis) < 1e-5


## The weapons on the fighter's table (WeaponTable, FighterPose.parent_table, formats/animation.md 2.2, FUN_001c5ed8 /
## FUN_001c5d58).  Regression (the port parented a weapon by its clip's byte: Kilik's sword 3.7 cm off te_r where his layers
## name other slots, Tira's ring on the root 4.5 cm p90, Sophitia's hands pair 8.7 cm): the table's slot is the parent and the
## clip's byte only the frame its local is in, re-expressed through the layer's own pose; a table slot of the root leaves the
## weapon in the body's frame; between the hands the chain takes the standard shoulders x the size; bytes -2 / -3 take the
## fighter's weapon layer (x the size; -3 tilts a hand's grip; no entry: the weapon on its parent slot); byte -1 keeps.
func _table_weapons() -> void:
	var r := _tiny(["kata_r", "te_r"])
	var sk: Skeleton3D = r.sk
	var lib: AnimationLibrary = r.lib
	root.add_child(r.place)
	const KATA := 6
	const TE := 7
	const BUKI := 5
	sk.set_bone_parent(KATA, 1)                                 # the right arm on mune2
	sk.set_bone_rest(KATA, Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0)))
	sk.set_bone_parent(TE, KATA)
	sk.set_bone_rest(TE, Transform3D(Basis.IDENTITY, Vector3(0.25, 0, 0)))
	var bones := ["mune1", "mune2", "kubi", "atama", "", "kata_r", "", "te_r", "", "", "", "", "koshi"]
	var pose := FighterPose.new(sk, r.root, lib, null, bones)
	check(pose.slot_of[KATA] == 7 and pose.slot_of[TE] == 9 and is_equal_approx(pose.size, 0.12 / HandIK.SIZE_REF),
			"the rig's kata_r / te_r slots and size")
	var lq := Quaternion(Vector3.RIGHT, 0.7)
	var lt := Vector3(0.1, 0.2, 0.3)
	_clip(lib, "clip_010", {mune1 = [null, Quaternion(Vector3.BACK, 0.3)], kubi = [null, Quaternion(Vector3.RIGHT, 0.5)],
			kata_r = [null, Quaternion(Vector3.UP, 0.4)], te_r = [null, Quaternion(Vector3.BACK, -0.6)],
			buki_1_local = [lt, lq]})
	_clip(lib, "clip_012", {mune1 = [null, Quaternion(Vector3.BACK, -0.4)]})
	var g := func(b: int) -> Transform3D: return sk.get_bone_global_pose(b)
	var local := Transform3D(Basis(lq), lt * pose.size)
	# the clip puts its local on mune2 (byte 3 = engine bone 1), the table on kubi (slot 4)
	pose.clip_parents = [{"clip_010": {"buki_1": 1}}, {}, {}, {}, {}, {}]
	pose.parent_table = PackedInt32Array([4])
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	var on_mune2: Transform3D = g.call(1) * local
	check(_near(g.call(BUKI), on_mune2), "the layer's local, re-expressed in kubi's frame, puts the weapon where the clip says (%s, want %s)"
			% [g.call(BUKI).origin, on_mune2.origin])
	var kubi_old: Transform3D = g.call(2)
	sk.set_bone_pose_rotation(2, Quaternion(Vector3.UP, 0.8) * sk.get_bone_pose_rotation(2))     # the look turns kubi
	pose.place_weapons()
	var want: Transform3D = g.call(2) * kubi_old.affine_inverse() * on_mune2
	check(_near(g.call(BUKI), want), "the weapon follows its table parent kubi, not the clip's mune2 (%s, want %s)"
			% [g.call(BUKI).origin, want.origin])
	check(want.origin.distance_to(on_mune2.origin) > 0.01, "kubi's turn moves the weapon here")
	# the root slot (1): the weapon stays in the body's frame where the layer's source puts it
	pose.parent_table = PackedInt32Array([1])
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	sk.set_bone_pose_rotation(2, Quaternion(Vector3.UP, 0.8) * sk.get_bone_pose_rotation(2))
	pose.place_weapons()
	check(_near(g.call(BUKI), g.call(1) * local), "a table root slot keeps the weapon on the clip's frame in the body (%s, want %s)"
			% [g.call(BUKI).origin, (g.call(1) * local).origin])
	# the chains between the hands: kata_r stands at the standard shoulder x the size, not at its own 0.3
	var a := pose.animation(0, 10)
	var tracks := pose._map(a)
	var m2 := pose._layer_pose(a, 0.0, tracks, 1, Quaternion.IDENTITY, {})
	var own := pose._layer_pose(a, 0.0, tracks, KATA, Quaternion.IDENTITY, {})
	var hands := pose._layer_pose(a, 0.0, tracks, KATA, Quaternion.IDENTITY, {}, true)
	check(own.origin.is_equal_approx(m2 * Vector3(0.3, 0, 0)) and hands.origin.is_equal_approx(m2 * (pose.size
			* (FighterPose.SHOULDERS[7] as Vector3))), "the hands' chain takes SHOULDERS x the size (%s, own %s)" % [hands.origin, own.origin])
	# bytes -2 / -3: the weapon layer of the fighter's entry, its translation x the size
	var yq := Quaternion(Vector3.UP, 0.5)
	pose.weapon_layers = {"5": {"buki_1": [9, lt.x, lt.y, lt.z, yq.x, yq.y, yq.z, yq.w, 1]}}
	pose.use_layer(5)
	pose.parent_table = PackedInt32Array([9])
	pose.clip_parents = [{"clip_010": {"buki_1": FighterPose.LAYER_TILT}}, {}, {}, {}, {}, {}]
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	want = g.call(TE) * Transform3D(Basis(FighterPose.GRIP_TILT[9] * yq), lt * pose.size)
	check(_near(g.call(BUKI), want), "byte -3 in te_r: the layer's local turned by the grip tilt (%s, want %s)" % [g.call(BUKI).origin, want.origin])
	pose.clip_parents = [{"clip_010": {"buki_1": FighterPose.LAYER}}, {}, {}, {}, {}, {}]
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	var untilted: Transform3D = g.call(TE) * Transform3D(Basis(yq), lt * pose.size)
	check(_near(g.call(BUKI), untilted), "byte -2: the layer's local as it is")
	pose.parent_table = PackedInt32Array([4])                    # the layer's te_r re-expressed in kubi's frame
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	check(_near(g.call(BUKI), untilted), "the layer's slot te_r re-expressed in the table's kubi (%s, want %s)" % [g.call(BUKI).origin, untilted.origin])
	pose.size = 1.3
	pose.use_layer(5)
	pose.parent_table = PackedInt32Array([9])
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	check(_near(g.call(BUKI), g.call(TE) * Transform3D(Basis(yq), lt * 1.3)), "the layer's translation x the wearer's size")
	pose.use_layer(6)                                            # no entry: the weapon on its table slot
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	check(_near(g.call(BUKI), g.call(TE)), "a fighter without a layer entry: the weapon on te_r itself (%s)" % g.call(BUKI).origin)
	# byte -1 at full weight keeps last frame's world matrix
	pose.size = 0.12 / HandIK.SIZE_REF
	pose.clip_parents = [{"clip_010": {"buki_1": 1}, "clip_012": {"buki_1": FighterPose.KEEP}}, {}, {}, {}, {}, {}]
	pose.apply([_layer(0, 10)])
	pose.place_weapons()
	var kept := sk.global_transform * sk.get_bone_global_pose(BUKI)
	pose.apply([_layer(0, 12)])
	pose.place_weapons()
	var now := sk.global_transform * sk.get_bone_global_pose(BUKI)
	check(_near(now, kept), "byte -1 keeps the last frame's matrix (%s, want %s)" % [now.origin, kept.origin])
	pose.apply([_layer(0, 10), _layer(1, 12, 0.5)])
	pose.place_weapons()
	check(not _near(sk.global_transform * sk.get_bone_global_pose(BUKI), kept), "an upper layer's -1 below full weight does not keep")
	(r.place as Node).free()


## Regression (byte -1 restored after the held weapons went on their parents: a joint the table chains to a kept one hung on
## the kept joint's pose before the restore): the kept weapon takes back last frame's world matrix first, so buki_2 on buki_1
## (the table rows of Ivy's whip) follows the kept buki_1 while the arm moves (formats/animation.md 2.2: the world build goes in
## slot order over the final matrices).
func _kept_chain() -> void:
	var r := _tiny(["kata_r", "te_r", "buki_2"])
	var sk: Skeleton3D = r.sk
	var lib: AnimationLibrary = r.lib
	root.add_child(r.place)
	const KATA := 6
	const TE := 7
	const BUKI := 5
	const BUKI2 := 8
	sk.set_bone_parent(KATA, 1)
	sk.set_bone_rest(KATA, Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0)))
	sk.set_bone_parent(TE, KATA)
	sk.set_bone_rest(TE, Transform3D(Basis.IDENTITY, Vector3(0.25, 0, 0)))
	var pose := FighterPose.new(sk, r.root, lib, null, ["mune1", "mune2", "kubi", "atama", "", "kata_r", "", "te_r", "", "", "", "",
			"koshi"])
	var l1 := [Vector3(0.1, 0.2, 0.0), Quaternion(Vector3.RIGHT, 0.7)]
	var l2 := [Vector3(0.0, 0.4, 0.1), Quaternion(Vector3.UP, 0.5)]
	_clip(lib, "clip_020", {kata_r = [null, Quaternion(Vector3.UP, 0.4)], buki_1_local = l1, buki_2_local = l2})
	_clip(lib, "clip_021", {kata_r = [null, Quaternion(Vector3.UP, -0.6)], buki_2_local = l2})
	pose.clip_parents = [{"clip_020": {"buki_1": 7, "buki_2": 21}, "clip_021": {"buki_1": FighterPose.KEEP, "buki_2": 21}}, {}, {},
			{}, {}, {}]
	pose.parent_table = PackedInt32Array([9, 0x17])                # buki_1 in te_r, buki_2 on buki_1
	pose.apply([_layer(0, 20)])
	pose.place_weapons()
	var kept := sk.global_transform * sk.get_bone_global_pose(BUKI)
	pose.apply([_layer(0, 21)])
	pose.place_weapons()
	var local2 := Transform3D(Basis(l2[1]), (l2[0] as Vector3) * pose.size)
	var g1 := sk.global_transform * sk.get_bone_global_pose(BUKI)
	var g2 := sk.global_transform * sk.get_bone_global_pose(BUKI2)
	check(_near(g1, kept), "byte -1: buki_1 keeps last frame's matrix (%s, want %s)" % [g1.origin, kept.origin])
	check(_near(g2, kept * local2), "buki_2 hangs on the kept buki_1 (%s, want %s)" % [g2.origin, (kept * local2).origin])
	var te := sk.global_transform * sk.get_bone_global_pose(TE)
	check(not _near(te * local2, kept * local2), "the arm moved away from the kept weapon")
	(r.place as Node).free()


## Regression (formats/animation.md 2.2, the walks through the weapon joints; FUN_001c5d58 / FUN_001c5ed8): a weapon re-expressed
## through a joint took that joint's body-relative track, baked on the exporting pack's model, or its rest where that model
## lacks it.  A walk passes a joint as the layer's own sample of it, unsized, on the bone the clip's byte names; the table slot's
## own first step is its table parent; each re-expressed weapon rewrites its sample in slot order, whatever its weight.  Maxi's
## rows (buki_1 in te_r, buki_2 on buki_1, his clips' locals on the root slot), then a chain of three under two layers.
func _joint_walks() -> void:
	var r := _tiny(["kata_r", "te_r", "buki_2", "buki_3"])
	var sk: Skeleton3D = r.sk
	var lib: AnimationLibrary = r.lib
	root.add_child(r.place)
	const KATA := 6
	const TE := 7
	const BUKI := 5
	const BUKI2 := 8
	const BUKI3 := 9
	sk.set_bone_parent(KATA, 1)
	sk.set_bone_rest(KATA, Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0)))
	sk.set_bone_parent(TE, KATA)
	sk.set_bone_rest(TE, Transform3D(Basis.IDENTITY, Vector3(0.25, 0, 0)))
	var pose := FighterPose.new(sk, r.root, lib, null, ["mune1", "mune2", "kubi", "atama", "", "kata_r", "", "te_r", "", "", "", "",
			"koshi"])
	var unsized := func(x: Transform3D) -> Transform3D: return Transform3D(x.basis, x.origin / pose.size)
	var l0 := [Vector3(0.1, 0.3, 0.2), Quaternion(Vector3.RIGHT, 0.7)]
	var l1 := [Vector3(0.0, 0.4, 0.1), Quaternion(Vector3.UP, 0.5)]
	var l2 := [Vector3(0.2, 0.0, 0.3), Quaternion(Vector3.BACK, -0.4)]
	var baked := [Vector3(5, 5, 5), Quaternion(Vector3.UP, 2.0)]     # the joints' tracks baked on another model: not walked
	_clip(lib, "clip_040", {mune1 = [null, Quaternion(Vector3.BACK, 0.3)], kata_r = [null, Quaternion(Vector3.UP, 0.4)],
			te_r = [null, Quaternion(Vector3.BACK, -0.6)], buki_1 = baked, buki_2 = baked, buki_1_local = l0, buki_2_local = l1,
			buki_3_local = l2})
	_clip(lib, "clip_041", {kata_r = [null, Quaternion(Vector3.UP, -0.5)], buki_1_local = l1, buki_2_local = l2,
			buki_3_local = l0})
	var g := func(b: int) -> Transform3D: return sk.get_bone_global_pose(b)
	var L0 := Transform3D(Basis(l0[1]), (l0[0] as Vector3) * pose.size)
	var L1 := Transform3D(Basis(l1[1]), (l1[0] as Vector3) * pose.size)
	var L2 := Transform3D(Basis(l2[1]), (l2[0] as Vector3) * pose.size)
	check(not is_equal_approx(pose.size, 1.0), "the rig's size is not 1 (a walk takes the joints' samples unsized)")
	# Maxi: buki_2 re-expressed out of the root slot into buki_1's frame, walking buki_1's sample as the slot before rewrote
	# it (in te_r's frame, unsized)
	pose.clip_parents = [{"clip_040": {"buki_1": FighterPose.ROOT_BYTE, "buki_2": FighterPose.ROOT_BYTE}}, {}, {}, {}, {}, {}]
	pose.parent_table = PackedInt32Array([9, 0x17])
	pose.apply([_layer(0, 40)])
	pose.place_weapons()
	var te: Transform3D = g.call(TE)
	var s0: Transform3D = unsized.call(te.affine_inverse() * L0)
	var want := L0 * (te * s0).affine_inverse() * L1
	check(_near(g.call(BUKI), L0), "Maxi's buki_1 where its root-slot local puts it (%s, want %s)" % [g.call(BUKI).origin, L0.origin])
	check(_near(g.call(BUKI2), want), "Maxi's buki_2 through buki_1's rewritten sample (%s, want %s)" % [g.call(BUKI2).origin,
			want.origin])
	check(want.origin.distance_to(L1.origin) > 0.005, "the unsized sample moves buki_2 off its root-slot local here")
	# three joints on the table of Ivy's whip: buki_1's local on mune2, buki_2's on te_r, buki_3's on the root slot
	pose.clip_parents = [{"clip_040": {"buki_1": 1, "buki_2": 7, "buki_3": FighterPose.ROOT_BYTE},
			"clip_041": {"buki_1": 7, "buki_2": 21, "buki_3": 22}}, {}, {}, {}, {}, {}]
	pose.parent_table = PackedInt32Array([9, 0x17, 0x18])
	pose.apply([_layer(0, 40)])
	pose.place_weapons()
	var m2: Transform3D = g.call(1)
	te = g.call(TE)
	s0 = unsized.call(te.affine_inverse() * m2 * L0)                # slot 23: mune2's frame -> te_r's
	var s1: Transform3D = unsized.call((te * s0).affine_inverse() * te * L1)   # 24: te_r's -> buki_1's (on its table parent te_r)
	var t2 := m2 * s0 * s1           # 25's table slot buki_2: on its table parent buki_1, which walks up its clip byte mune2
	check(_near(g.call(BUKI), m2 * L0), "buki_1 where its mune2 local puts it")
	check(_near(g.call(BUKI).affine_inverse() * g.call(BUKI2), (te * s0).affine_inverse() * te * L1),
			"buki_2's local in buki_1's frame through buki_1's sample on te_r")
	want = t2.affine_inverse() * L2
	var got: Transform3D = g.call(BUKI2).affine_inverse() * g.call(BUKI3)
	check(_near(got, want), "buki_3's local in buki_2's frame: buki_2's table parent first, then buki_1's clip byte (%s, want %s)"
			% [got.origin, want.origin])
	# an upper layer weighing only buki_3: its walk still takes buki_1's and buki_2's samples as its own slots rewrote them
	var ws := PackedFloat32Array()
	ws.resize(31)
	ws[25 - 1] = 1.0
	pose.apply([_layer(0, 41), {layer = 1, bank = 0, clip = 40, time = 0.0, mask = 0x7fffffff, weights = ws,
			axes = Vector3.ONE, yaw = 0.0}])
	pose.place_weapons()
	got = g.call(BUKI2).affine_inverse() * g.call(BUKI3)
	check(_near(got, want), "the upper layer's buki_3 through its own rewritten samples at weight 0 (%s, want %s)"
			% [got.origin, want.origin])
	(r.place as Node).free()


## The walks under the IK flag (fighter +0x1d60 = 1, FighterPose.ik_walk; FUN_001c5d58 with pose object +0xbe0 == 1): a walk
## that passes a shoulder (kata_r / kata_l) stands, from there up, at its sakotsu's frame x the layer's own IK target x the size,
## with the chain's rotation; the victory poses' weapon layer in te_l re-expressed into the table's te_r goes through both.
## A walk past no shoulder is the same with the flag; a layer's walks take its own clip's targets, not the layer below's.
func _ik_walks() -> void:
	var r := _tiny(["sakotsu_r", "kata_r", "te_r", "sakotsu_l", "kata_l", "te_l"])
	var sk: Skeleton3D = r.sk
	var lib: AnimationLibrary = r.lib
	root.add_child(r.place)
	const BUKI := 5
	const SAK_R := 6
	const TE_R := 8
	const SAK_L := 9
	const TE_L := 11
	for side in [[SAK_R, 1.0], [SAK_L, -1.0]]:                 # sakotsu on mune2, kata on sakotsu, te on kata
		var s: int = side[0]
		sk.set_bone_parent(s, 1)
		sk.set_bone_rest(s, Transform3D(Basis.IDENTITY, Vector3(0.05, 0.1 * float(side[1]), 0.02)))
		sk.set_bone_parent(s + 1, s)
		sk.set_bone_rest(s + 1, Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0)))
		sk.set_bone_parent(s + 2, s + 1)
		sk.set_bone_rest(s + 2, Transform3D(Basis.IDENTITY, Vector3(0.25, 0, 0)))
	var pose := FighterPose.new(sk, r.root, lib, null, ["mune1", "mune2", "kubi", "atama", "sakotsu_r", "kata_r", "", "te_r",
			"sakotsu_l", "kata_l", "", "te_l", "koshi"])
	check(pose.slot_of[SAK_R] == 6 and pose.slot_of[TE_R] == 9 and pose.slot_of[SAK_L] == 10 and pose.slot_of[TE_L] == 13,
			"the IK rig's slots")
	var lq := Quaternion(Vector3.RIGHT, 0.7)
	var lt := Vector3(0.1, 0.2, 0.3)
	var keys := {mune1 = [null, Quaternion(Vector3.BACK, 0.3)], sakotsu_r = [null, Quaternion(Vector3.UP, 0.2)],
			kata_r = [null, Quaternion(Vector3.UP, 0.4)], te_r = [null, Quaternion(Vector3.BACK, -0.6)],
			sakotsu_l = [null, Quaternion(Vector3.UP, -0.3)], kata_l = [null, Quaternion(Vector3.BACK, 0.5)],
			te_l = [null, Quaternion(Vector3.RIGHT, 0.8)], buki_1_local = [lt, lq]}
	_clip(lib, "clip_020", keys)
	_clip(lib, "clip_021", keys)
	var tg := func(tr: Vector3, tl: Vector3) -> Dictionary:
		return {step = 1, r = Marshalls.raw_to_base64(PackedFloat32Array([tr.x, tr.y, tr.z]).to_byte_array()),
				l = Marshalls.raw_to_base64(PackedFloat32Array([tl.x, tl.y, tl.z]).to_byte_array())}
	var tr := Vector3(0.4, -0.1, 0.2)
	var tl := Vector3(0.35, 0.15, -0.1)
	pose.clip_ik = [{"clip_020": tg.call(tr, tl), "clip_021": tg.call(tl, tr)}, {}, {}, {}, {}, {}]
	var g := func(b: int) -> Transform3D: return sk.get_bone_global_pose(b)
	var local := Transform3D(Basis(lq), lt * pose.size)
	# the layer's te_l (byte: engine bone 11) re-expressed into the table's te_r: both walks pass a shoulder
	pose.clip_parents = [{"clip_020": {"buki_1": 11}, "clip_021": {"buki_1": 11}}, {}, {}, {}, {}, {}]
	pose.parent_table = PackedInt32Array([9])
	pose.ik_walk = true
	pose.apply([_layer(0, 20)])
	pose.place_weapons()
	var table := Transform3D(g.call(TE_R).basis, g.call(SAK_R) * (tr * pose.size))
	var source := Transform3D(g.call(TE_L).basis, g.call(SAK_L) * (tl * pose.size))
	var want: Transform3D = g.call(TE_R) * table.affine_inverse() * source * local
	check(_near(g.call(BUKI), want), "IK: te_l's walk and te_r's stand at their sakotsu x the targets (%s, want %s)"
			% [g.call(BUKI).origin, want.origin])
	var with_ik: Transform3D = g.call(BUKI)
	pose.ik_walk = false
	pose.apply([_layer(0, 20)])
	pose.place_weapons()
	check(g.call(BUKI).origin.distance_to(with_ik.origin) > 0.01, "the flag off: the hands' shoulders instead (%s)" % g.call(BUKI).origin)
	# a layer's walks take its own clip's targets: clip 21 (the targets swapped) at full weight over clip 20 = clip 21 alone
	pose.ik_walk = true
	pose.apply([_layer(0, 21)])
	pose.place_weapons()
	var alone: Transform3D = g.call(BUKI)
	pose.apply([_layer(0, 20), _layer(1, 21)])
	pose.place_weapons()
	check(_near(g.call(BUKI), alone) and alone.origin.distance_to(with_ik.origin) > 0.01,
			"the upper layer's walks at its own targets (%s, want %s)" % [g.call(BUKI).origin, alone.origin])
	# a walk past no shoulder: mune2 into kubi, the same with the flag
	pose.clip_parents = [{"clip_020": {"buki_1": 1}}, {}, {}, {}, {}, {}]
	pose.parent_table = PackedInt32Array([4])
	pose.apply([_layer(0, 20)])
	pose.place_weapons()
	check(_near(g.call(BUKI), g.call(1) * local), "IK: a walk past no shoulder is the clip's (%s, want %s)"
			% [g.call(BUKI).origin, (g.call(1) * local).origin])
	# the walk goes up a joint's byte: a joint on te_l passes kata_l
	pose._joints = {BUKI: [TE_L, Transform3D.IDENTITY]}
	check(pose._ik_shoulder(BUKI) == 0xb and pose._ik_shoulder(TE_R) == 7 and pose._ik_shoulder(1) == -1,
			"the shoulder a walk passes, through a joint's byte")
	pose._joints.clear()
	# the targets lerp between the samples stored every `step` frames
	var two := {step = 2, r = Marshalls.raw_to_base64(PackedFloat32Array([0, 0, 0, 1, 2, 4]).to_byte_array()), l = ""}
	check(HandIK.target(two, 0, 1.0).is_equal_approx(Vector3(0.5, 1, 2)) and HandIK.target(two, 0, 9.0).is_equal_approx(Vector3(1, 2, 4))
			and HandIK.target(two, 1, 1.0) == Vector3.ZERO, "HandIK.target: lerped, held past the end, none without samples")
	(r.place as Node).free()


## Regression (a weapon of placement byte 0 took the exporter's body-relative track turned by the body: 7 clips, a5/0622 126,
## 0637 170, 0639 / 0641 449, 0652 856 / 1021 / 1096): the game turns the clip's local in the placement's frame by the inverse of
## the root's turn (B03 FUN_001c5ed8 0x1c6284, conj(slot 1's rotation)), and the walk to slot 0 composes minus the root slot's
## translation x the layer's axes x the hip scale (no turn), of which the final root slot keeps only the height, so in the
## placement's frame the weapon stands at conj(the root's turn) x the local less the root's x / z x axes x hip (second regression:
## the port took off only the height, Rock / Astaroth 0.13 / 0.14 m off the game in the median on motion_byte0_1.json's time-up stands, formats/animation.md
## 2.2).  The clip's local is the track under the clip's root
## sample (sc3_gltf: inv(root) x the local); on a table bone and on the table's root alike, under the root modes' axes (0: all,
## Rock's 0x1010; 2: the height; 3: x / z) and a root sample off the origin on every axis.
func _placement_byte() -> void:
	var r := _tiny()
	var sk: Skeleton3D = r.sk
	var lib: AnimationLibrary = r.lib
	var pose: FighterPose = r.pose
	root.add_child(r.place)
	const BUKI := 5
	var xq := Quaternion(Vector3.RIGHT, 0.6)
	var xt := Vector3(0.2, -0.3, 0.4)
	_clip(lib, "clip_030", {mune1 = [null, Quaternion.IDENTITY], kubi = [null, Quaternion(Vector3.UP, 0.5)], buki_1 = [xt, xq]})
	var a := lib.get_animation(&"clip_030")
	var root_t := Vector3(0.1, 0.9, -0.2)
	var root_q := Quaternion(Vector3.UP, 0.4)
	var tp := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(tp, NodePath("fighter/root_motion"))
	a.position_track_insert_key(tp, 0.0, root_t)
	var tq := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(tq, NodePath("fighter/root_motion"))
	a.rotation_track_insert_key(tq, 0.0, root_q)
	pose.hip_scale = 1.1
	var L := _layer(0, 30)
	L.yaw = 0.1
	var qr := Quaternion(Vector3.UP, 0.1 * TAU)
	var local := Transform3D(Basis(root_q), root_t) * Transform3D(Basis(xq), xt)
	var place: Node3D = r.place
	var in_place := func() -> Transform3D:
		return place.global_transform.affine_inverse() * sk.global_transform * sk.get_bone_global_pose(BUKI)
	pose.clip_parents = [{"clip_030": {}}, {}, {}, {}, {}, {}]  # buki_1 without a byte: the placement
	var want := Transform3D()
	for axes in [Vector3.ONE, Vector3(0, 1, 0), Vector3(1, 0, 1)]:
		L.axes = axes
		# in the placement's frame: conj(the root's turn) x the local, less the root's x / z x axes x hip (the root slot keeps
		# only its height; motion_byte0_1.json)
		var off: Vector3 = root_t * axes * pose.hip_scale
		want = Transform3D(Basis(qr.inverse() * local.basis.get_rotation_quaternion()),
				qr.inverse() * local.origin - Vector3(off.x, 0.0, off.z))
		for table in [4, 1]:                                    # kubi; the root slot
			pose.parent_table = PackedInt32Array([table])
			pose.apply([L])
			pose.place_weapons()
			var got: Transform3D = in_place.call()
			check(_near(got, want), "placement byte 0 on table slot %d, axes %s: the inverse root turn in the placement's frame less the root's x / z (%s, want %s)"
					% [table, axes, got.origin, want.origin])
		if axes == Vector3.ONE:                                 # the old reading: only the height off
			var height_only := qr.inverse() * local.origin
			check(want.origin.distance_to(height_only) > 0.1, "the root's x / z come off too")
	var body_turned := Transform3D(Basis(qr * xq), qr * xt)        # the older reading: the track turned by the body
	check(want.origin.distance_to(body_turned.origin) > 0.01, "the placement's frame is not the body's here")
	place.free()


## Regression (a bone's basis built as its rotation scaled along the parent's axes): under a non-uniform scale (command 3002's
## weapon scale vectors) a bone's pose in the skeleton's frame from the local poses (bone_pose_global) and from a layer's
## samples (_layer_pose) is the skeleton's chain of its own local poses (the rotation x the local scale).
func _scaled_bones() -> void:
	var r := _tiny()
	var sk: Skeleton3D = r.sk
	var pose: FighterPose = r.pose
	var q := Quaternion(Vector3.BACK, 0.9)
	sk.set_bone_rest(1, Transform3D(Basis(q), Vector3(0.12, 0, 0)))
	sk.set_bone_pose_rotation(1, q)
	sk.set_bone_pose_scale(1, Vector3(1.0, 1.6, 0.7))
	var want := sk.get_bone_pose(0) * sk.get_bone_pose(1) * sk.get_bone_pose(2) * sk.get_bone_pose(3)
	var same := func(x: Transform3D) -> bool:
		return x.origin.distance_to(want.origin) < 1e-5 and x.basis.x.distance_to(want.basis.x) < 1e-5 \
				and x.basis.y.distance_to(want.basis.y) < 1e-5 and x.basis.z.distance_to(want.basis.z) < 1e-5
	var got := pose.bone_pose_global(3)
	check(same.call(got), "bone_pose_global under a non-uniform scale (%s, want %s)" % [got, want])
	_clip(r.lib, "clip_030", {})
	var a := pose.animation(0, 30)
	var lp := pose._layer_pose(a, 0.0, pose._map(a), 3, Quaternion.IDENTITY, {})
	check(same.call(lp), "_layer_pose under a non-uniform scale (%s, want %s)" % [lp, want])
	(r.place as Node).free()


## An empty clip slot reads the next stored clip (B03 FUN_001c3318: the pack's offset with no size check; the export leaves the
## slot out, `frames` 0): its pose, its header's extras and its frame count; a slot with no stored clip after it stays empty
## [C code; until 2026-12-07 the port posed nothing and gave 0 frames].
func _empty_slots() -> void:
	var r := _tiny()
	var pose: FighterPose = r.pose
	_clip(r.lib, "clip_040", {})
	pose.clip_yaw = [{"clip_040": 0.25}, {}, {}]
	var c40 := (r.lib as AnimationLibrary).get_animation(&"clip_040")
	check(pose.animation(0, 3) == c40 and pose.animation(0, 35) == c40, "the empty slots 3 .. 39 read clip 40")
	check(pose.animation(0, 2) == (r.lib as AnimationLibrary).get_animation(&"clip_002"), "a stored clip reads itself")
	check(float(pose._clip_extra(pose.clip_yaw, 0, 35, 0.0)) == 0.25, "slot 35 takes clip 40's header (its base turn)")
	check(FighterPose.clip_key(r.lib, 41) == &"clip_041" and pose.animation(0, 41) == null, "no stored clip after: nothing")
	check(MotionVM.next_clip(PackedInt32Array([5, 0, 0, 7]), 1) == 3 and MotionVM.next_clip(PackedInt32Array([5, 0, 0, 7]), 0) == 0
			and MotionVM.next_clip(PackedInt32Array([5, 0]), 1) == 2, "MotionVM.next_clip: the first stored slot from i")
	(r.place as Node).free()


## Regression (motions glb baking): a clip keyed on every game frame keeps its odd frames and a track that never changes when
## loaded through FighterPose.load_glb (Godot's defaults resample at 30 fps and drop constant tracks: the root motion of the
## odd frames came out lerped, 2..5 mm off the game, docs/06-combat-logic.md 8.0); the viewer's imports use the same options and
## keep the animation optimizer off (regression: it dropped the keys under its error, the select's 15 um root steps).
func _glb_keys() -> void:
	var top := Node3D.new()
	top.name = "fighter"
	var motion := Node3D.new()
	motion.name = "root_motion"
	top.add_child(motion)
	var bone := Node3D.new()
	bone.name = "body"
	motion.add_child(bone)
	motion.owner = top
	bone.owner = top
	var a := Animation.new()
	var z := [0.003, 0.013, 0.028, 0.049]
	var tp := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(tp, NodePath("root_motion"))
	var tr := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(tr, NodePath("root_motion/body"))
	var held := Quaternion.IDENTITY                 # = the node's rest: the case the importer drops
	for i in z.size():
		a.position_track_insert_key(tp, i / FighterPose.FPS, Vector3(0.0, 1.0, z[i]))
		a.rotation_track_insert_key(tr, i / FighterPose.FPS, held)
	a.length = (z.size() - 1) / FighterPose.FPS
	var lib := AnimationLibrary.new()
	lib.add_animation(&"clip_000", a)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	top.add_child(ap)
	ap.owner = top
	ap.add_animation_library(&"", lib)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var path := OS.get_user_data_dir().path_join("test_glb_keys.glb")
	check(doc.append_from_scene(top, state) == OK and doc.write_to_filesystem(state, path) == OK, "synthetic glb written")
	top.free()
	var scene := FighterPose.load_glb(path)
	check(scene != null, "synthetic glb loads")
	if scene == null:
		return
	var back := (scene.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&"").get_animation(&"clip_000")
	var moved := range(back.get_track_count()).filter(func(i: int) -> bool: return back.track_get_type(i) == Animation.TYPE_POSITION_3D)
	for i in z.size():
		var at := back.position_track_interpolate(moved[0], i / FighterPose.FPS).z
		check(absf(at - z[i]) < 1e-6, "frame %d keeps its stored root %.3f: %.5f" % [i, z[i], at])
	var kept := false
	for i in back.get_track_count():
		kept = kept or (back.track_get_type(i) == Animation.TYPE_ROTATION_3D and str(back.track_get_path(i)).ends_with("body"))
	check(kept, "a constant track stays")
	scene.free()
	DirAccess.remove_absolute(path)
	var files := DirAccess.get_files_at("res://assets") if DirAccess.dir_exists_absolute("res://assets") else PackedStringArray()
	if files.is_empty():
		print("skip: no res://assets (make import): the imported clips' settings")
	for f in files:
		if f.ends_with(".glb.import"):
			var t := FileAccess.get_file_as_string("res://assets/" + f)
			check(t.contains("animation/fps=59.94") and t.contains("animation/remove_immutable_tracks=false")
					and t.contains('"optimizer/enabled": false'), "%s imports the clips' frames as stored" % f)
	var proj := FileAccess.get_file_as_string("res://project.godot")
	check(proj.contains('"optimizer/enabled": false'), "project.godot's importer defaults keep the animation optimizer off")
