extends SceneTree
## The weapon trails' samplers (remake/engine/weapon_trail.gd: WeaponTrail.trail_sampler and Sampler.record; docs/formats/
## motion-commands.md 5) against the game:
##   SC3_TRAIL_CAPTURE=<absolute path of a tools/trail_capture.py json> godot --headless --path remake --script res://tests/test_trail_capture.gd
## For every sampler task of the capture (FUN_00218768: the fighter's trail resource +0x2324 and the trail slot), the port's
## sampler of that resource and slot (slot 9: the springs of the fighter's body glb, `bone_springs`) must name the game's
## matrix slots (+0x60 / +0x64; a single-matrix sampler reads both points through +0x60) and vectors (+0x68 / +0x6c, a null
## pointer: the slot's origin), and its record of the captured matrices must give the ring's newest tip and base (+0x94, head
## +0x92).  The poll reads the three matrix arrays (fighter + 0x54d0 + 0x4000 i); the newest record must match the array of
## +0xb90 or, when the poll fell between the next frame's switch of +0xb90 and its samplers, the one before.  A sampler task
## new at an address (absent from the last poll, or its run state +0xe still 2) is a new identity: until its first run its
## ring head and rings are the older task's.  A capture with the fighters' `springs` (FUN_001cc0e8's tip / base for slot 9)
## checks `bone_springs` of each fighter's body glb against them.  Without SC3_TRAIL_CAPTURE the test checks nothing.

const S_SLOT_A := 0x60
const S_SLOT_B := 0x64
const S_VEC_A := 0x68
const S_VEC_B := 0x6c
const S_TRAIL_SLOT := 0x90
const S_RING_HEAD := 0x92
const T_STATE := 0xe                                    # the task's run state byte (sc3_task_run)
const T_NEW := 2                                        # created, not run yet: its rings still hold an older task's records
const RING := 16
const BASES := 0x100
const POS_TOL := 2e-4
const VEC_TOL := 1e-6

var failures := 0


func _initialize() -> void:
	_capture()
	print("OK" if failures == 0 else "FAILED (%d)" % failures)
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: " + what)


func _capture() -> void:
	var path := OS.get_environment("SC3_TRAIL_CAPTURE")
	if path == "":
		print("trail capture: SC3_TRAIL_CAPTURE not set, nothing checked")
		return
	var cap = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(cap is Dictionary and cap.has("frames"), "SC3_TRAIL_CAPTURE: %s holds a trail capture" % path)
	if not cap is Dictionary:
		return
	var springs := {}                                   # fighter slot -> bone_springs of its body glb
	var made := {}                                      # "res/slot" -> checked samplers
	var records := {}                                   # "res/slot" -> records checked
	var arrays := {}                                    # array index - +0xb90 (mod 3) of the matching array -> records
	var off := {}
	var last := {}                                      # sampler identity -> ring head of the last poll
	var present := {}                                   # identities of the last kept poll
	var fresh := {}                                     # identity -> ring head of its poll before the first run
	var firsts := {}                                    # "res/slot" -> first runs checked
	var spring_checks := {}                             # "id/variant" -> the game's slot-9 springs, checked once
	for fr in cap.frames:
		for fw in fr.fighters:
			if fw == null or not (fw as Dictionary).has("springs"):
				continue
			var body := Roster.char_slot(int(fw.id), Roster.costume_of(int(fw.variant)))
			var sk := "%d/%d" % [int(fw.id), int(fw.variant)]
			if spring_checks.has(sk):
				continue
			if not springs.has(body):
				springs[body] = _springs(body)
			var game := [int(fw.springs[0]), int(fw.springs[1])]
			spring_checks[sk] = game
			check(springs[body] == game, "slot 9's springs of fighter %s (body %04d): port %s, game %s (FUN_001cc0e8)" % [
					sk, body, springs[body], game])
		var here := {}
		for e in fr.samplers:
			var id := "%d/%d/%d" % [int(e.side), int(e.slot), int(e.addr)]
			here[id] = true
			var h := Marshalls.base64_to_raw(e.head)
			# a task new at that address (absent from the last poll, or not run yet) starts its own identity: its ring head
			# and rings hold the last task's records until its first run
			if not present.has(id) or h[T_STATE] == T_NEW:
				last.erase(id)
				fresh.erase(id)
			if not bool(e.clean):
				continue
			if h[T_STATE] == T_NEW:
				fresh[id] = h.decode_u16(S_RING_HEAD)
				continue
			var side := int(e.side)
			var fw: Dictionary = fr.fighters[side]
			var res := int(fw.trail_res)
			var slot := h.decode_u16(S_TRAIL_SLOT)
			check(slot == int(e.slot), "the task's slot +0x90 is its table entry's (%d, %d)" % [slot, int(e.slot)])
			var key := "%d/%d" % [res, slot]
			var sp: Array = [-1, -1]
			if slot == WeaponTrail.BONE_SLOT:
				var body := Roster.char_slot(int(fw.id), Roster.costume_of(int(fw.variant)))
				if not springs.has(body):
					springs[body] = _springs(body)
				sp = springs[body]
			var s := WeaponTrail.trail_sampler(res, slot, sp)
			var ga := h.decode_u32(S_SLOT_A)
			var two := res in WeaponTrail.TWO_MATRIX_RESOURCES and slot <= WeaponTrail.BONE_SLOT or slot == WeaponTrail.BONE_SLOT
			var gb := h.decode_u32(S_SLOT_B) if two else ga
			var va := _vec(e, "vec_a")
			var vb := _vec(e, "vec_b")
			if not made.has(id + "/" + key):
				made[id + "/" + key] = true
				made[key] = int(made.get(key, 0)) + 1
				if s == null:
					_off(off, key, "the port makes no sampler where the game has one")
					continue
				if s.matrix_slot != ga or s.base_matrix_slot() != gb:
					_off(off, key, "slots: port %d / %d, game %d / %d" % [s.matrix_slot, s.base_matrix_slot(), ga, gb])
				if (s.tip_local - va).length() > VEC_TOL or (s.base_local - vb).length() > VEC_TOL:
					_off(off, key, "vectors: port %s / %s, game %s / %s" % [s.tip_local, s.base_local, va, vb])
			if s == null:
				continue
			var head := h.decode_u16(S_RING_HEAD)
			var moved: bool = last.has(id) and ((int(last[id]) - head) & (RING - 1)) == 1
			# FUN_00218ec8: the first run records last frame's matrices (+0xb98), then the update this frame's: two records
			var first_run: bool = fresh.has(id) and ((int(fresh[id]) - head) & (RING - 1)) == 2
			fresh.erase(id)
			last[id] = head
			if not (moved or first_run) or not e.has("rings"):
				continue
			var rings := Marshalls.base64_to_raw(e.rings)
			var cur := Marshalls.base64_to_raw(fr.arrays[side]).decode_u32(0)
			var hit := -1
			for rel_try in [0, 2, 1]:                       # +0xb90's array, the one before, the next: two arrays can hold
				var i := posmod(int(cur) + rel_try, 3)       # equal matrices (regression: trail_attract3's two records that
				if _records(e, s, two, rings, head, i):      # the array before gives too read as the next by index order)
					hit = i
					break
			if hit < 0:
				_off(off, key, "record: no matrix array gives the ring's tip %s / base %s" % [_v3(rings, 0x10 * head),
						_v3(rings, BASES + 0x10 * head)])
				continue
			if first_run:
				if _records(e, s, two, rings, (head + 1) & (RING - 1), posmod(hit - 1, 3)):
					firsts[key] = int(firsts.get(key, 0)) + 1
				else:
					_off(off, key, "first run: its first record is not the array before the second's")
				continue
			records[key] = int(records.get(key, 0)) + 1
			var rel := posmod(hit - int(cur), 3)
			arrays[rel] = int(arrays.get(rel, 0)) + 1
		present = here
	var kinds := {}
	for k: String in made:
		if k.count("/") == 1:
			kinds[k] = made[k]
	print("trail capture: samplers %s, records %s, first runs %s, matching array - +0xb90 %s, off %s, slot 9's springs %s" % [
			kinds, records, firsts, arrays, off, spring_checks])
	check(not records.is_empty(), "the capture holds records one frame apart")
	# the record reads the array of +0xb90 (0), or the one before when the poll fell after the next frame's switch of
	# +0xb90 and before its samplers ran (2); never the next one
	check(not arrays.has(1) and int(arrays.get(0, 0)) > int(arrays.get(2, 0)),
			"every record read the array of +0xb90 or, polled after the next frame's switch, the one before (%s)" % [arrays])
	check(off.is_empty(), "every sampler and record equals the game's (%s)" % [off])


## Whether the record of matrix array `i` (the sampler's slots there: a single-matrix sampler leaves +0x64 unset) gives the
## ring's tip and base at index `at`.
func _records(e: Dictionary, s: WeaponTrail.Sampler, two: bool, rings: PackedByteArray, at: int, i: int) -> bool:
	var ms: Array = e.matrices[i]
	var mbs = ms[1] if two else ms[0]
	if ms[0] == null or mbs == null:
		return false
	var probe := WeaponTrail.Sampler.new(s.matrix_slot, s.tip_local, s.base_local)
	probe.record(_matrix(Marshalls.base64_to_raw(ms[0])), _matrix(Marshalls.base64_to_raw(mbs)))
	return (probe.tips[probe.head] - _v3(rings, 0x10 * at)).length() <= POS_TOL \
			and (probe.bases[probe.head] - _v3(rings, BASES + 0x10 * at)).length() <= POS_TOL


func _off(off: Dictionary, key: String, what: String) -> void:
	if not off.has(key):
		print("  %s: %s" % [key, what])
	off[key] = int(off.get(key, 0)) + 1


## The springs flagged 2 / 1 of the body glb `fighter_NNNN` (WeaponTrail.bone_springs of its extras.sc3_swing).
func _springs(body: int) -> Array:
	var p := "res://assets/fighter_%04d.glb" % body
	if not ResourceLoader.exists(p):
		print("  no %s: slot 9 without springs" % p)
		return [-1, -1]
	var n := (load(p) as PackedScene).instantiate()
	var root: Node = n if n.has_meta("extras") else n.find_child("fighter", true, false)
	var out := WeaponTrail.bone_springs(root.get_meta("extras", {}).get("sc3_swing", {}).get("springs", []) if root else [])
	n.free()
	return out


func _vec(e: Dictionary, name: String) -> Vector3:
	return _v3(Marshalls.base64_to_raw(e[name]), 0) if e.has(name) else Vector3.ZERO


static func _v3(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


## An engine row matrix (p' = x r0 + y r1 + z r2 + r3) as a Transform3D (basis columns = rows).
static func _matrix(b: PackedByteArray) -> Transform3D:
	return Transform3D(_v3(b, 0), _v3(b, 0x10), _v3(b, 0x20), _v3(b, 0x30))
