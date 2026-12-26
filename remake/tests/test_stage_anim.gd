extends SceneTree
## Tests of remake/engine/stage_anim.gd (the stage node streams, docs/formats/stage-geometry.md 3.2).
##
##   godot --headless --path remake --script res://tests/test_stage_anim.gd
##
## Always: synthetic records / programs / occluders against hand-computed values.  With the stage glbs of `make import`
## (res://assets/stage_*.glb): the transform stream without its programs puts every node exactly at the rest matrix the export
## baked it at, and with them the ships of 0102 rock while the deck under the start points stays put.
## With SC3_STAGE_CAPTURE=<tools/stage_capture.py JSON> and SC3_STAGE_GLB=<res:// path of the captured stage's glb>: for every
## pair of consecutive frames the port starts from the game's state of the first (animation records, stored matrices, occluder
## values) and runs one frame with the second frame's dt, camera, targets and instance flags; its world matrices and weights
## must match the game's within CAP_POS / CAP_ROT / CAP_WEIGHT.  The stage ticks out of phase with the P1 counter (1 or 2
## node-stream updates between two counters): the port steps until its records equal the game's; of two updates the first
## takes the camera, clip rows and targets of the first frame (the camera of that update is not captured), and at most
## CAP_OFF_SHARE of the results may be off (screen-test quads at the clip boundary, weights near a switch).  Matrices,
## constants and matrix arrays the gimmick objects write (stage-geometry.md 3.1) are inputs, like the camera.  References:
## work/captures/stage_0216.json (all 185 nodes exact), stage_0428.json (floating platform, instance motion, breakable debris
## in double-buffered arrays), stage_0400.json (20 billboard nodes, breakables at their round-start weights), stage_0074.json
## (the raft: records 3 in the frame of the (0xd) pair, and the kind-3 mover against the game's registry, `_mover_capture`),
## stage_0102.json (the rocking ships on the instance motion; the fire arrows' and cannon splashes' arrays as inputs; pairs read
## between the instance motion's task and the node streams count apart).  SC3_STAGE_VERBOSE=1 lists, per node and per counter,
## the results off.
## With SC3_SPRING_STATES=<tools/state_capture.py extract --a4-dir JSON files, comma-separated> of stages with springs (0102's
## sails ..): one pass of the stage's springs from the state's arrays of the two frames before must give its newest one
## (`_spring_state`).
## With SC3_DEBRIS_CAPTURE=<tools/sprite_capture.py commands JSON files, comma-separated> the breakables' flying pieces
## (`_debris_capture`).

const TOL := 1e-4
const DT := 1.0 / 60.0
const CAP_POS := 1e-3                # m, plus CAP_REL of the distance from the origin (float32 at hundreds of metres)
const CAP_ROT := 1e-4                # basis rows, relative to their length
const CAP_REL := 1e-5
const CAP_WEIGHT := 1e-4
const EXT_FRAME := 1                 # the external inputs of frame k + 1 (the better fit of the two)
const MAT := 100                    # matrix / weight-word / world-matrix / store addresses of the synthetic node
const WEIGHT := 200
const WORLD := 300
const STORE := 500
const PP := 600                      # matrix-array header: current element STORE
const WORD := 700                    # a weight word read through a pointer operand
const SPRING_TOL := 5e-4             # m: a spring's tip against the state's (up to 24 m from its root, float32 positions)
const PAIR_M := 1500                 # a (0xd) matrix pair {M, M^-1}

var failures := 0


func _init() -> void:
	_conversions()
	_rotation_and_matrix_op()
	_timed_weight_and_distance()
	_occluder_switch()
	_camera_zone_and_angle()
	_rocking()
	_billboard_and_store()
	_sections_and_round_weights()
	_clip_player()
	_movers()
	_launchers()
	_bats()
	_waves()
	_flock()
	_flock_smokes()
	_switched()
	_marks()
	_debris()
	_walls()
	_gimmick_sounds()
	_skinning()
	_skinned_overrides()
	_unseen_skins()
	_written_once()
	_table_order()
	_springs()
	_unknown_record()
	_real_stages()
	var states := OS.get_environment("SC3_SPRING_STATES")
	if states != "":
		for path in states.split(","):
			_spring_state(path.strip_edges())
	else:
		print("spring states skipped (set SC3_SPRING_STATES)")
	var cap := OS.get_environment("SC3_STAGE_CAPTURE")
	if cap != "":
		_capture_tests(cap, OS.get_environment("SC3_STAGE_GLB"))
	else:
		print("capture test skipped (set SC3_STAGE_CAPTURE and SC3_STAGE_GLB)")
	if OS.get_environment("SC3_DEBRIS_CAPTURE") != "":
		for path in OS.get_environment("SC3_DEBRIS_CAPTURE").split(","):
			_debris_capture(path)
	else:
		print("debris capture skipped (set SC3_DEBRIS_CAPTURE)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near_t(a: Transform3D, b: Transform3D, tol := TOL) -> bool:
	return a.basis.x.distance_to(b.basis.x) < tol and a.basis.y.distance_to(b.basis.y) < tol \
		and a.basis.z.distance_to(b.basis.z) < tol and a.origin.distance_to(b.origin) < tol


## Record bytes: header {op, out, b2, b3}, floats at byte offsets.
static func rec(op: int, size: int, out := 0, b2 := 0, b3 := 0, floats := {}) -> PackedByteArray:
	var r := PackedByteArray()
	r.resize(size)
	r[0] = op
	r[1] = out
	r[2] = b2
	r[3] = b3
	for o in floats:
		r.encode_float(o, floats[o])
	return r


static func rows(t: Transform3D) -> Array:
	var b := t.basis
	return [b.x.x, b.x.y, b.x.z, 0.0, b.y.x, b.y.y, b.y.z, 0.0, b.z.x, b.z.y, b.z.z, 0.0, t.origin.x, t.origin.y, t.origin.z, 1.0]


## extras.sc3_stage_anim with one node (world WORLD, weight WEIGHT, rest `rest`) and one animation.
static func extras(stream: Array, records: Array, channels: Array, programs: Array, rest := Transform3D.IDENTITY,
		occluders := []) -> Dictionary:
	var r := PackedByteArray()
	for x in records:
		r.append_array(x)
	r.append(0)
	return {"stream": stream, "mats": {str(MAT): rows(rest)}, "programs": programs,
		"anims": [{"channels": channels, "records": Marshalls.raw_to_base64(r)}], "occluders": occluders,
		"nodes": [{"name": "node_0000", "world": WORLD, "weight": WEIGHT, "rest": rows(rest)}]}


## The node of `extras`: [1] (3, MAT) program 0 (0xa) (6).
const NODE := [[1], [3, MAT], [19, 0, 0], [10, WEIGHT], [6, WORLD]]


## Gimmick type 6 (0102's fire arrows): a launch point every (s0.y + s1.y (r - 0.5)) x 360 s starts an arrow on the 3-point
## natural spline start -> mid -> target; it lands after two segments of |target - start| / 2 / speed and sticks; slots pair the
## arrow (slot s) with its flame (s + 1).
func _launchers() -> void:
	var path := {pts = [Vector3.ZERO, Vector3(5, 4, 0), Vector3(10, 0, 0)], chords = [Vector3(5, 4, 0), Vector3(5, -4, 0)],
			curves = [Vector3.ZERO, Vector3(0, -2, 0), Vector3.ZERO], dur = 0.5, t = 0.0, count = 0, prev = Vector3.ZERO}
	var t := StageAnim._path_step(path, 0.25)
	check(t.origin.y > 2.0 and t.origin.x > 2.0 and t.origin.x < 5.0, "first segment rises (%s)" % t.origin)
	check(t.basis.z.is_equal_approx(t.origin.normalized()), "faces its motion")
	for i in 3:
		t = StageAnim._path_step(path, 0.25)
	check(path.count == 1 and is_equal_approx(path.t, 0.5) and t.origin.is_equal_approx(Vector3(10, 0, 0)), "stops at the target (%s)" % t.origin)
	var pts := []
	for p in [[0, 0, 0, 1, 0.056, 0.008, 0.0, 0], [5, 4, 0, 1, 0.028, 0.006, 0.0, 0], [10, 0, 0, 1, 0, 0, 0, 0]]:
		pts.append(p)
	var bone := [0.0, -0.25, 0.0, 1.0, 1.0, 0.0, -0.314, 1.0, 0.0, 0.0, 0.0, 0.0]
	var a := StageAnim.new({"launchers": [{"group": 10, "nbones": 2, "flag": 0, "array": 0x100, "weight_word": 0x200,
			"points": pts, "bones": [bone, bone]}], "arrays": {"256": 0x300}})
	var g: Dictionary = a.launch_groups[10]
	check(g.slots.size() == 1 and g.launchers.size() == 1 and a.consts[0x200][0] == 1.0, "one slot pair, one launch point, weight 1")
	# FUN_0015fde0 zeroes the idle pair (0102: the arrows stood at their file pose by the fighters' start until launched)
	var zero := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
	check(a.mem.get(0x300) == zero and a.mem.get(0x340) == zero, "idle arrow and flame zeroed at load")
	var iv: float = g.launchers[0].interval
	check(iv >= (0.008 - 0.003) * 360.0 - 1e-4 and iv <= (0.008 + 0.003) * 360.0 + 1e-4, "launch interval %f" % iv)
	var cam := Transform3D(Basis.IDENTITY, Vector3(5, 2, 20))            # looking along -z at the path
	var flew := false
	for i in int((iv + 2.0) * 60.0):
		a._run_launchers(1.0 / 60.0, cam)
		flew = flew or g.slots[0].state == 2
	check(flew and g.slots[0].state == 4, "launched, flew and stuck (state %d)" % g.slots[0].state)
	var arrow: Transform3D = a.mem[0x300]
	check(arrow.origin.distance_to(Vector3(10, 0, 0)) < 1e-3 and (a.mem[0x340] as Transform3D).basis.get_scale().x < 0.7, "stuck at the target with the small flame")
	# FUN_00160498 state 4 applies the bone orientation to the saved (already oriented) flight matrix once more: the shaft (mesh +x)
	# lies horizontal across the flight line (here along x), the flame (mesh -z) stands upright
	var shaft := arrow.basis.x.normalized()
	check(absf(shaft.y) < 1e-3 and absf(shaft.x) < 1e-3, "stuck shaft horizontal, across the flight (%s)" % shaft)
	var up := -(a.mem[0x340] as Transform3D).basis.z.normalized()
	check(up.is_equal_approx(Vector3.UP), "stuck flame upright (%s)" % up)



## Gimmick type 12 (FUN_00161328 / FUN_00161688): a candidate range shrinks into the radius, the wing clip is baked at
## K = (64 n + 240) / (16 n) poses, a flying bat writes weight 1 and its poses into the two buffers in turn.
func _bats() -> void:
	var cam_frame := Transform3D.IDENTITY
	var r: Array = StageAnim.bat_range(cam_frame, Vector3(0, 0, 1), 10.0, 5.0, 15.0)
	check(r[0] and r[1] == 5.0 and r[2] == 9.0, "range shrinks to the radius: %s" % [r])
	r = StageAnim.bat_range(cam_frame, Vector3(0, 0, 1), 6.0, 5.0, 15.0)
	check(not r[0], "no room within 6 m: %s" % [r])
	var poses := PackedFloat32Array()
	for f in 4:                                                         # one bone, translation x = frame, identity rotation
		poses.append_array(PackedFloat32Array([f, 0, 0, 0, 0, 0, 1]))
	var clip := {"frames": 4, "flags": 0, "stored": 4, "slots": 1, "poses": Marshalls.raw_to_base64(poses.to_byte_array())}
	var a := StageAnim.new({"bats": [{"array": 0x100, "base": 0x300, "end": 0x400, "weight_word": 0x200, "nbones": 1,
			"a": 5.0, "b": 0.0, "rate": 1.0, "bones": [[0, -1]], "clips": [clip],
			"points": [[30, 2, 0, 0, 0, 0, 0, 0], [0, 3, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0]]}]})
	var bt: Dictionary = a.bats[0]
	check(bt.baked.size() == 19 and is_equal_approx(bt.step, 4.0 / 19.0), "19 baked poses for one bone (%d)" % bt.baked.size())
	check(is_equal_approx((bt.baked[10][0] as Transform3D).origin.x, 10 * 4.0 / 19.0), "pose 10 sampled at 10 x 4 / 19 frames")
	check(a.consts[0x200][0] == 0.0, "weight 0 at load")
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))              # looking along -z
	var bufs := {}
	for i in 30:
		a._run_bat(bt, 1.0 / 60.0, cam)
		bufs[a.arrays[0x100]] = true
	check(bt.state == 1 and a.consts[0x200][0] == 1.0 and bufs.size() == 2, "flying, weight 1, both buffers used")
	var at: Vector3 = (a.mem[a.arrays[0x100]] as Transform3D).origin
	check(at.z < -4.0 and at.y >= 1.9 and at.y <= 3.1, "ahead of the camera between the two heights (%s)" % at)
	bt.t = bt.dur + 1.0                                                   # past its end, looking away: gone
	a._run_bat(bt, 1.0 / 60.0, Transform3D(Basis(Vector3.UP, PI), cam.origin))
	check(bt.state == 0 and a.consts[0x200][0] == 0.0, "past its end out of view: idle, weight 0")



## 0102's cannon splashes (FUN_00168350 and the pieces of slots 0..3): the curves start and end at 0, a shot flies to the target
## in front of the camera, the splash runs about 2.6 s and leaves every weight at 0.
func _waves() -> void:
	check(StageAnim.ring_weight(0.0) == 0.0 and StageAnim.ring_weight(1.0) == 0.0 and StageAnim.ring_weight(0.025) > 1.9,
		"ring pulse 0 -> 2 -> 0")
	var c0 := StageAnim.column_curves(0.0, 1.33, 1.0)
	var c1 := StageAnim.column_curves(1.0, 1.33, 1.0)
	var cm := StageAnim.column_curves(0.25, 1.33, 1.0)
	check(c0.f14 == 0.0 and c0.weight == 0.0 and absf(c1.weight) < 1e-6 and is_equal_approx(c1.s, 1.33), "column: 0 at both ends, wider at the end")
	check(is_equal_approx(cm.f14, 1.0) and is_equal_approx(cm.weight, 1.0), "column: full height and weight at q = 0.5")
	var r0 := StageAnim.rings_curve(0.0, 3.0, 24.0, 2.46, 6.0)
	var rk := StageAnim.rings_curve(0.123, 3.0, 24.0, 2.46, 6.0)
	var r1 := StageAnim.rings_curve(1.0, 3.0, 24.0, 2.46, 6.0)
	check(r0.h == 0.0 and absf(rk.h - 24.0) < 1e-3 and absf(r1.h) < 1e-4 and absf(r1.s - 6.0) < 1e-4 and absf(r1.weight) < 1e-6,
		"rings: rise to 24 m at 0.123, sink to 0 at radius 6")
	check(StageAnim.splash_delayed(0.1, 0.5) == 0.0 and is_equal_approx(StageAnim.splash_delayed(0.75, 0.5), 0.5), "delayed progress")
	var bone := [0.0, 0.0, 0.25, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]
	var pts := [[-100, 5, 100, 1, 0.139, 0, 0, 0], [-50, 50, 50, 1, 0, 0, 0, 0], [0, -6, -40, 1, 0, 0, 0, 0]]
	var a := StageAnim.new({"waves": {"points": pts, "records": [
			{"slot": 0, "array": 0x100, "base": 0x200, "end": 0x240, "weight_word": 0x10, "nbones": 0, "a": 0.1, "b": 0.2,
					"points": [], "bones": []},
			{"slot": 1, "array": 0x300, "base": 0x400, "end": 0x500, "weight_word": 0x14, "nbones": 3, "a": 0.0, "b": 0.0,
					"points": [], "bones": [bone, bone, bone]},
			{"slot": 3, "array": 0x600, "base": 0x700, "end": 0x800, "weight_word": 0x18, "nbones": 5, "a": 0.0, "b": 0.0,
					"points": [], "bones": [bone, bone, bone, bone, bone]}]}})
	var w: Dictionary = a.waves
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 2, 0))          # looking along -z at the target
	var g := a.rng.copy()
	a._run_waves(DT, cam)
	check(w.state == 1 and w.shot != null and w.timer >= 6.0 and w.timer <= 12.0, "shot started, next interval 6..12 frames")
	for i in 3:                                                        # FUN_00168350: the pick, the target's jitter x and z
		g.taus_float()
	for i in 3:                                                        # FUN_00155de0: the path's speed and its two jitters
		g.tt_float()
	check(w.timer == w.t0 + (w.t1 - w.t0) * g.mrg_float() and a.rng.same_state(g),
			"the shot: three taus88 draws, three TT800, the next interval on MRG")
	var flight: float = 2.0 * w.shot.dur
	var frames := 0
	while w.state == 1 and frames < 2000:
		a._run_waves(DT, cam)
		frames += 1
	check(w.state == 2 and absf(frames * DT - flight) < 2.0 * DT, "lands after its two path segments (%d frames, %.2f s)" % [frames, flight])
	check(w.at.distance_to(Vector3(0, -6, -40)) < 1e-3 and w.tasks.size() == 3, "splash at the target, three pieces")
	var peak := 0.0
	var bufs := {}
	frames = 0
	while w.state == 2 and frames < 400:
		a._run_waves(DT, cam)
		peak = maxf(peak, a.consts[0x14][0])
		bufs[a.arrays[0x300]] = true
		frames += 1
	check(frames > 150 and frames < 175 and peak > 0.9 and bufs.size() == 2, "splash of %d frames, column weight up to %.2f, both buffers" % [frames, peak])
	check(a.consts[0x10][0] == 0.0 and absf(a.consts[0x14][0]) < 1e-6 and absf(a.consts[0x18][0]) < 1e-6, "every weight 0 at the end")
	var top: Transform3D = a.mem[0x400 + 0x80] if a.arrays[0x300] == 0x500 else a.mem[0x500 + 0x80]
	check(top.origin.distance_to(Vector3(0, -6, -40)) < 1e-3 and top.basis.x.length() < 1e-3, "column top back at the water, height 0")



## Gimmick type 10 (FUN_00169918 / FUN_001695d0 / FUN_00101938): the blend, the pose script, the wander circle and the scare by a
## fighter's foot.
func _flock() -> void:
	var a := Transform3D(Basis.IDENTITY, Vector3(1, 0, 0))
	var b := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(3, 0, 0))
	check(StageAnim.mat_blend(0.0, a, b).is_equal_approx(a) and StageAnim.mat_blend(1.0, a, b).is_equal_approx(b), "blend: a at 0, b at 1")
	var h := StageAnim.mat_blend(0.5, a, b)
	check(absf(h.basis.x.length() - 1.0) < 1e-5 and h.basis.x.is_equal_approx(Vector3(1, 0, -1).normalized()) and h.origin == Vector3(2, 0, 0),
		"blend: rows renormalised halfway (%s)" % h)
	var poses := PackedFloat32Array()
	for f in 7:
		poses.append_array(PackedFloat32Array([0, 0, f * 0.01, 0, 0, 0, 1]))
	var clip := {"frames": 7, "flags": 0, "stored": 7, "slots": 1, "poses": Marshalls.raw_to_base64(poses.to_byte_array())}
	var st := StageAnim.new({"flock": [{"array": 0x100, "base": 0x200, "end": 0x240, "nbones": 1, "a": 0.0, "b": 0.0,
			"points": [[0, 0, 0, 1, 0, 0, 0, 0], [3.0, 0, 0, 1, 0, 0, 0, 0]], "bones": [[0, -1]], "clips": [clip]}]})
	var an: Dictionary = st.flock[0]
	check(an.radius == 3.0 and an.pos.length() <= 3.0 * 0.95 + 1e-4 and is_equal_approx(an.base_speed, 0.04), "circle of radius 3, table speed 0.04")
	an.script = StageAnim.SCRIPT_WALK
	an.sp = 6
	var seen := []
	for i in 5:
		an.t = 1.0
		st._animal_pose(an)
		seen.append(an.pose)
	check(seen == [5, 0, 5, 4, 5], "pose script: 0xfd restarts at byte 1 with pose 4 - 4 = 0 (%s)" % [seen])
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 6))
	var far := 0.0
	for i in 2000:
		st._run_animal(an, cam)
		far = maxf(far, an.pos.length())
	check(far < 3.0 + 0.5, "wanders within its circle (farthest %.2f m)" % far)
	var foot := Transform3D(Basis.IDENTITY, an.pos + an.dir * 0.2)
	st.fighters = [{body = an.pos + an.dir * 1.0, id = -1, active = true, bones = [foot, foot, foot, foot]}]
	an.state = 0
	an.bump = 0.0
	st.flock_frame = an.index                                           # a deciding frame (same parity as the index)
	st._run_animal(an, cam)
	check(an.state == 4 and an.bump > 0.0 and an.script == StageAnim.SCRIPT_RUN, "a foot within 0.33 m scares it (state %d)" % an.state)



## FUN_00169918's smokes (`smokes`, one a frame): a scare's puff (feet 0.07, weapons 0.09, life 90, pink, with the cry), the bump's
## dust (0.1, life 60, white, with the cry), the way back's (0.08, life 60, no cry) only when nothing else puffed; each at the
## animal with its last step (+0xa0) as the velocity.
func _flock_smokes() -> void:
	var fl := PackedFloat32Array([0, 0, 0, 0, 0, 0, 1])
	var fclip := {"frames": 1, "flags": 0, "stored": 1, "slots": 1, "poses": Marshalls.raw_to_base64(fl.to_byte_array())}
	var rec := {"array": 0x100, "base": 0x200, "end": 0x240, "nbones": 1, "a": 0.0, "b": 0.0,
			"points": [[0, 0, 0, 1, 0, 0, 0, 0], [3.0, 0, 0, 1, 0, 0, 0, 0]], "bones": [[0, -1]], "clips": [fclip]}
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 6))
	var none := Transform3D(Basis.IDENTITY, Vector3(50, 0, 50))
	for k in [0, 2]:                                   # a foot, then a weapon (its point (0.5, 0, 0))
		var st := StageAnim.new({"flock": [rec]})
		var an: Dictionary = st.flock[0]
		st._run_animal(an, cam)                        # a step, so the velocity is set
		st.smokes.clear()
		st.sounds.clear()
		var last: Vector3 = an.step
		var at: Vector3 = an.pos
		var bones := [none, none, none, none]
		bones[k] = Transform3D(Basis.IDENTITY, an.pos + an.dir * 0.1 - (Vector3(0.5, 0, 0) if k >= 2 else Vector3.ZERO))
		st.fighters = [{body = an.pos + an.dir * 1.0, id = -1, active = true, bones = bones}]
		an.state = 0
		an.bump = 0.0
		st.flock_frame = an.index
		st._run_animal(an, cam)
		var sm: Dictionary = st.smokes[0] if st.smokes.size() == 1 else {}
		check(not sm.is_empty() and sm.s == StageAnim.FLOCK_PECK_DUST[k] and sm.life == StageAnim.FLOCK_PECK_LIFE
				and sm.colour == StageAnim.FLOCK_PECK_COLOUR and sm.p == at and sm.v == last and st.sounds.size() == 1,
				"slot %d: a scare puffs %.2f pink for 90 frames at the animal with its last step and cries (%s)" % [k, StageAnim.FLOCK_PECK_DUST[k], [sm]])
	# two animals bump
	var two := StageAnim.new({"flock": [rec, rec]})
	var a0: Dictionary = two.flock[1]                  # load index 0 (the list is newest first)
	var a1: Dictionary = two.flock[0]
	for an in [a0, a1]:
		an.state = 0
		an.bump = 0.0
		an.wander = 1.0
		an.follow = -1.0
	a0.pos = Vector3(0, 0, 0)
	a0.dir = Vector3(0, 0, 1)
	a0.step = Vector3(0, 0, 0.02)
	a1.pos = Vector3(0, 0, 0.1)
	a1.dir = Vector3(0, 0, -1)
	two.flock_frame = 0
	two._run_animal(a0, cam)
	var bump: Dictionary = two.smokes[0] if two.smokes.size() == 1 else {}
	check(not bump.is_empty() and bump.s == StageAnim.FLOCK_BUMP_DUST and bump.life == StageAnim.FLOCK_DUST_LIFE
			and bump.colour == Color.WHITE and bump.v == Vector3(0, 0, 0.02) and two.sounds.size() == 1,
			"a bump raises white dust 0.1 for 60 frames with the cry (%s)" % [bump])
	# the way back into the circle
	var out := StageAnim.new({"flock": [rec]})
	var ao: Dictionary = out.flock[0]
	ao.pos = Vector3(3.5, 0, 0)
	ao.state = 0
	out.flock_frame = ao.index + 1                     # not a deciding frame
	out._run_animal(ao, cam)
	var back: Dictionary = out.smokes[0] if out.smokes.size() == 1 else {}
	check(not back.is_empty() and back.s == StageAnim.FLOCK_OUT_DUST and back.colour == StageAnim.FLOCK_OUT_COLOUR
			and out.sounds.is_empty() and ao.state == 1, "heading back puffs 0.08 without a cry (%s)" % [back])
	out.smokes.clear()
	out._run_animal(ao, cam)
	check(out.smokes.is_empty(), "already heading back: no more smokes")
	# a scare outside the circle: one smoke, the scare's
	var both := StageAnim.new({"flock": [rec]})
	var ab: Dictionary = both.flock[0]
	ab.pos = Vector3(3.2, 0, 0)
	ab.dir = Vector3(1, 0, 0)
	ab.state = 0
	ab.bump = 0.0
	var foot := Transform3D(Basis.IDENTITY, ab.pos + ab.dir * 0.1)
	both.fighters = [{body = ab.pos + ab.dir * 1.0, id = -1, active = true, bones = [foot, none, none, none]}]
	both.flock_frame = ab.index
	both._run_animal(ab, cam)
	check(both.smokes.size() == 1 and both.smokes[0].colour == StageAnim.FLOCK_PECK_COLOUR, "a scare and the way back: the scare's smoke only")


## The gimmick objects' FUN_0027c460 requests (`sounds`): a single record's arrow sounds 0xca once within 6 m of the eye and
## 0xcc where it sticks; a bat with a sound slot cries 0xce at most every 0.75 s and gives its slots back when it lands; the
## cannon splash sounds 0xce at its landing point; a scared animal 0xca (0xd0 on stage 0xd); a wall clip on stage 7 0xca on
## its 49th frame (48 x dt summed in float32).
func _gimmick_sounds() -> void:
	# point 0's second z x 360 = the least time stuck (0.5 s), the draw adds up to 0.3 s
	var pts := [[0, 0, 0, 1, 0.056, 0.008, 0.5 / 360.0, 0], [5, 4, 0, 1, 0.028, 0.006, 0.0, 0], [10, 0, 0, 1, 0, 0, 0, 0]]
	var bone := [0.0, -0.25, 0.0, 1.0, 1.0, 0.0, -0.314, 1.0, 0.0, 0.0, 0.0, 0.0]
	var a := StageAnim.new({"launchers": [{"group": 0xff, "nbones": 1, "flag": 0, "array": 0x100, "weight_word": 0x200,
			"points": pts, "bones": [bone]}], "arrays": {"256": 0x340}})
	var g: Dictionary = a.launch_groups[0xff]
	var cam := Transform3D(Basis.IDENTITY, Vector3(5, 2, 3))
	var heard := []
	for i in int((float(g.launchers[0].interval) + 2.0) * 60.0):
		a._run_launchers(1.0 / 60.0, cam)
		for e in a.sounds:
			heard.append([e[0], int(g.slots[0].state)])
		a.sounds.clear()
	check(heard.size() >= 2 and heard[0] == [0xca, 2] and heard[1] == [0xcc, 4], "arrow: 0xca in flight, then 0xcc stuck (%s)" % [heard])
	# bats
	var poses := PackedFloat32Array([0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 1])
	var clip := {"frames": 2, "flags": 0, "stored": 2, "slots": 1, "poses": Marshalls.raw_to_base64(poses.to_byte_array())}
	var b := StageAnim.new({"bats": [{"array": 0x100, "base": 0x300, "end": 0x400, "weight_word": 0x200, "nbones": 1,
			"a": 0.5, "b": 0.0, "rate": 1.0, "bones": [[0, -1]], "clips": [clip],
			"points": [[30, 2, 0, 0, 0, 0, 0, 0], [0, 3, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0]]}]}, 5)
	var bt: Dictionary = b.bats[0]
	var bcam := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))
	var cries: Array[int] = []
	for i in 600:
		b._run_bat(bt, 1.0 / 60.0, bcam)
		if i == 0:
			check(bt.state == 1 and bt.slot0 == 0 and bt.slot1 == 0 and b.bat_slots == [[1, 0, 0, 0], [1, 0, 0, 0]], "a flight takes a slot of each pool")
		for e in b.sounds:
			check(e[0] == 0xce, "a bat cries 0xce")
			cries.append(i)
		b.sounds.clear()
	var gaps_ok := true
	for k in cries.size() - 1:
		gaps_ok = gaps_ok and cries[k + 1] - cries[k] >= 45
	check(cries.size() >= 3 and gaps_ok, "cries at least 0.75 s apart (%s)" % [cries])
	bt.t = bt.dur + 1.0
	b._run_bat(bt, 1.0 / 60.0, Transform3D(Basis(Vector3.UP, PI), bcam.origin))
	check(bt.state == 0 and b.bat_slots == [[0, 0, 0, 0], [0, 0, 0, 0]], "landing gives the slots back")
	# cannon splash
	var wpts := [[-100, 5, 100, 1, 0.139, 0, 0, 0], [-50, 50, 50, 1, 0, 0, 0, 0], [0, -6, -40, 1, 0, 0, 0, 0]]
	var w := StageAnim.new({"waves": {"points": wpts, "records": [{"slot": 0, "array": 0x100, "base": 0x200, "end": 0x240,
			"weight_word": 0x10, "nbones": 0, "a": 0.1, "b": 0.2, "points": [], "bones": []}]}})
	var landed := []
	for i in 600:
		w._run_waves(DT, Transform3D(Basis.IDENTITY, Vector3(0, 2, 0)))
		landed += w.sounds
		w.sounds.clear()
		if w.waves.state == 2:
			break
	check(landed.size() == 1 and landed[0][0] == 0xce and (landed[0][1] as Vector3).distance_to(Vector3(0, -6, -40)) < 1e-3,
			"the splash sounds 0xce where the shot lands (%s)" % [landed])
	# a scared animal
	for stage in [2, 0xd]:
		var fl := PackedFloat32Array([0, 0, 0, 0, 0, 0, 1])
		var fclip := {"frames": 1, "flags": 0, "stored": 1, "slots": 1, "poses": Marshalls.raw_to_base64(fl.to_byte_array())}
		var st := StageAnim.new({"flock": [{"array": 0x100, "base": 0x200, "end": 0x240, "nbones": 1, "a": 0.0, "b": 0.0,
				"points": [[0, 0, 0, 1, 0, 0, 0, 0], [3.0, 0, 0, 1, 0, 0, 0, 0]], "bones": [[0, -1]], "clips": [fclip]}]})
		st.stage_id = stage
		var an: Dictionary = st.flock[0]
		var foot := Transform3D(Basis.IDENTITY, an.pos + an.dir * 0.2)
		st.fighters = [{body = an.pos + an.dir * 1.0, id = -1, active = true, bones = [foot, foot, foot, foot]}]
		st.flock_frame = an.index
		st._run_animal(an, Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 6)))
		check(st.sounds.size() == 1 and st.sounds[0][0] == (0xd0 if stage == 0xd else 0xca) and (st.sounds[0][1] as Vector3).distance_to(an.pos) < 0.1,
				"stage %d: the scared animal cries (%s)" % [stage, st.sounds])
	# a looping wall clip on stage 7
	var cl := PackedFloat32Array()
	for f in 3:
		cl.append_array([0.0, float(f), 0.0, 0.0, 0.0, 0.0, 1.0])
	var r3 := {"type": 3, "group": 3, "flags": 4, "array": 0x5000, "base": 0x5100, "end": 0x5200, "weight_word": 0x28, "nbones": 1,
			"a": 1.0, "b": 0.0, "matrix": rows(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))), "time": 1.0, "speed": 4.0,
			"points": [], "bones": [[0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0xff]], "slots": [[0, -1]],
			"clips": [{"frames": 3, "flags": 0, "stored": 3, "slots": 1, "poses": Marshalls.raw_to_base64(cl.to_byte_array())}]}
	for stage in [7, 6]:
		var ws := StageAnim.new({"walls": [r3], "mats": {"20736": rows(Transform3D.IDENTITY), "20480": rows(Transform3D.IDENTITY)},
				"consts": {"40": [0.0]}})
		ws.stage_id = stage
		ws.walls.break_at(3, Vector3.ZERO)
		var when := []
		for f in 80:
			ws.step(DT, Transform3D.IDENTITY)
			for e in ws.sounds:
				when.append([f + 1, e[0]])
			ws.sounds.clear()
		check(when == ([[49, 0xca]] if stage == 7 else []), "stage %d: the wall clip's sound (%s)" % [stage, when])


## A stage on `ex` whose walls crack group 1 and break group 3, run one frame and dropped (in a function of its own: its
## locals, the loop's included, go with it): [a weak reference to a RefCounted put on every wall record, the tasks running].
func _drop_running_walls(ex: Dictionary) -> Array:
	var busy := StageAnim.new(ex, 3)
	var probe := RefCounted.new()
	for r in busy.walls.recs:
		r.probe = probe
	busy.walls.crack(1)
	busy.walls.break_at(3, Vector3.ZERO)
	busy.step(DT, Transform3D.IDENTITY)
	return [weakref(probe), busy.walls.tasks.size()]


## Gimmick type 16 (FUN_0028ada8): a clip player that only plays while switched on by its id (byte 5).
func _switched() -> void:
	var poses := PackedFloat32Array()
	for f in 4:
		poses.append_array(PackedFloat32Array([f, 0, 0, 0, 0, 0, 1]))
	var clip := {"frames": 4, "flags": 0, "stored": 4, "slots": 1, "poses": Marshalls.raw_to_base64(poses.to_byte_array())}
	var a := StageAnim.new({"players": [{"array": 0x100, "base": 0x200, "end": 0x240, "variant": 3, "mover": 0, "rate": 60.0,
			"frame0": 0.0, "radius": 0.0, "weight_word": 0x10, "matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
			"bones": [[0, -1]], "clips": [clip], "switched": true}], "arrays": {"256": 0x200}})
	var pl: Dictionary = a.players[0]
	for i in 10:
		a.step(DT, Transform3D.IDENTITY)
	check(pl.frame == 0.0 and a.arrays[0x100] == 0x200, "off: no frame advance, no buffer flip")
	a.switch_players(2, true)
	a.step(DT, Transform3D.IDENTITY)
	check(not pl.on and pl.frame == 0.0, "another id leaves it off")
	a.switch_players(3, true)
	for i in 2:
		a.step(DT, Transform3D.IDENTITY)
	check(pl.on and pl.frame > 1.9, "switched on: plays (frame %.2f)" % pl.frame)
	a.seek_players(3, -1.0)
	check(pl.frame == 4.0, "seek with a negative frame: the clip's frame count")
	a.switch_players(3, false)
	var f: float = pl.frame
	a.step(DT, Transform3D.IDENTITY)
	check(pl.frame == f, "switched off again")
	# regression (0522 capture): byte 5 of a switched player is its id, not the variant: id 2 does not ride a mover
	var b := StageAnim.new({"players": [{"array": 0x100, "base": 0x200, "end": 0x240, "variant": 2, "mover": 0, "rate": 60.0,
			"frame0": 0.0, "radius": 0.0, "weight_word": 0x10, "matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 3, 0, 0, 1],
			"bones": [[0, -1]], "clips": [clip], "switched": true}], "arrays": {"256": 0x200}})
	b.movers = [{id = 0, target = 0x900}]
	b.mem[0x900] = Transform3D(Basis.IDENTITY, Vector3(50, 0, 0))
	b.mem[0x240 - 0x40] = Transform3D.IDENTITY
	b.switch_players(2, true)
	b._run_player(b.players[0], DT)
	check((b.mem[0x240 - 0x40] as Transform3D).origin == Vector3.ZERO, "a switched player with id 2 leaves element -1 alone")



## Gimmick type 9 (FUN_00170fd0): element pairs at the two fighters' roots; an absent fighter's elements and word go to 0.
func _marks() -> void:
	var a := StageAnim.new({"marks": [{"array": 0x100, "pairs": 2, "height": 0.25, "words": [0x20, 0x24]}], "arrays": {"256": 0x200}})
	a.fighters = [{root = Vector3(1, 0, 2), body = Vector3(1, 1.1, 2), id = -1, active = true, bones = []}]
	a.step(DT, Transform3D.IDENTITY)
	var p1: Transform3D = a.mem[0x200 + 0x80]
	var p2: Transform3D = a.mem[0x200 + 0xc0]
	check(p1.origin == Vector3(1, 0.25, 2) and p1.basis.x.x == 1.0 and a.consts[0x20][0] == 1.0, "fighter 1's pair element at its root")
	check(p2.basis.x.x == 0.0 and p2.basis.y.y == 0.0 and a.consts[0x24][0] == 0.0, "no fighter 2: scale 0, word 0")



## Gimmick type 8 (FUN_00170760 and the debris tasks): a hit breaks the next piece of each level, the pieces fly and fade,
## level 1 bounces on its floor, level >= 3 takes weight b within its radius, a round reset hides everything again.
func _debris() -> void:
	var bone := [0.0, 0.0, 0.0, 1.0, 0.2, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]
	var rec := func(level: int, word: int, arr: int, a: float, b: float) -> Dictionary:
		return {"group": 0, "level": level, "array": arr, "base": arr + 0x100, "end": arr + 0x200, "weight_word": word,
				"nbones": 2 if level < 2 else 0, "a": a, "b": b, "pos": [0, 0, 0], "time": 0.5, "speed": 3.0, "points": [],
				"bones": [bone, bone] if level < 2 else []}
	var st := StageAnim.new({"breakables": [rec.call(0, 0x10, 0x1000, 0.0, 9.8), rec.call(0, 0x14, 0x2000, 0.0, 9.8),
			rec.call(1, 0x18, 0x3000, 0.0, 9.8), rec.call(2, 0x1c, 0x4000, 0.0, 0.0), rec.call(3, 0x20, 0x5000, 0.25, 0.75)]})
	check(st.consts[0x10][0] == 0.0 and st.consts[0x20][0] == 0.25, "pieces hidden at load, level 3 at weight a")
	check(st.break_group(0, Vector3(0, 1, 0)), "a hit breaks")
	check(st.breakables.debris.size() == 3 and st.consts[0x10][0] == 1.0 and st.consts[0x14][0] == 0.0, "one piece per level, the first of level 0")
	check(st.consts[0x20][0] == 0.75, "level 3 within its radius: weight b")
	st.break_group(0, Vector3(0, 1, 0))
	check(st.consts[0x14][0] == 1.0, "the next hit breaks the next level-0 piece")
	var low := 10.0
	for f in 120:
		st.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 3)))
		var lv1: Dictionary = st.breakables.groups[0].levels[1][0]
		if lv1.task != null:
			for b in lv1.task.bones:
				low = minf(low, (b.start as Vector3).y)
	check(st.consts[0x10][0] == 0.0, "level 0 faded out after its time")
	check(low >= -1e-4, "level 1 never sinks below its floor (%f)" % low)
	# regression: a bounce left the piece turning on at 0.8 of its spin.  The game multiplies the old turn's own xyz, not its unit axis, by
	# the sines, so the piece all but stops (debris_s09.json, the first piece: 0.0292 -> 0.00002) and its quaternion shrinks
	var before := Quaternion(Vector3(0.0, 0.95063, 0.31033).normalized(), 0.00933112762868 * TAU)
	var after := StageAnim.bounce_spin(before, 0.00933112762868, 0.00933112762868 * 0.79999995)
	check(after.y > 1.8e-5 and after.y < 2.0e-5 and absf(after.z - after.y * 0.31033 / 0.95063) < 1e-9 and absf(after.w - 0.999725) < 1e-6,
			"a bounce all but stops the piece's turn (%s)" % after)
	var skew := StageAnim._quat_rows(Quaternion(0.0, 0.3, 0.0, 0.9))
	check(skew.is_equal_approx(Basis(Vector3(0.82, 0.0, -0.54), Vector3.UP, Vector3(0.54, 0.0, 0.82))), "a shrunk quaternion's rows as they are (%s)" % skew)
	var unit := Quaternion(Vector3(1, 2, 3).normalized(), 0.7)
	check(StageAnim._quat_rows(unit).is_equal_approx(Basis(unit)), "a unit one's are the rotation")
	st.reset_breakables()
	check(st.breakables.debris.is_empty() and st.consts[0x20][0] == 0.25 and st.consts[0x1c][0] == 0.0, "round reset")
	# regression: the stages of FUN_0016f5c0 shorten their pieces' life and delay (stage_0428.json: 1 / 0.75 of the record's rate)
	for c in [[1, 0, 1.0], [9, 0, 0.59999996], [0xa, 0, 0.79999995], [0xa, 1, 0.75], [0x11, 0, 0.75], [0x12, 1, 0.75], [0x19, 0, 0.75]]:
		var late: Dictionary = rec.call(1, 0x10, 0x1000, 0.0, 9.8)
		late["points"] = [[0.0, 1.0, 0.0, 1.0], [0.4, 0.0, 0.0, 1.0]]
		var short := StageAnim.new({"breakables": [late]})
		short.stage_id = c[0]
		short.stage_layout = c[1]
		short.break_group(0, Vector3(0, 1, 0), 2.0)
		var t: Dictionary = short.breakables.debris[0]
		check(is_equal_approx(t.rate, 1.0 / 59.94 / (0.5 * c[2] * 2.0)) and is_equal_approx(t.delay, 0.4 * c[2] * 2.0),
				"stage %d layout %d: the pieces live %s of their time (rate %s, delay %s)" % [c[0], c[1], c[2], t.rate, t.delay])


## SC3_DEBRIS_CAPTURE = tools/sprite_capture.py `commands --kinds debris_air,debris_floor,debris_mark` captures, comma-separated: the
## flying pieces of levels 0 and 1 (the tasks FUN_0016f648 makes, B03 steps 0x16fb48 / 0x16fda0).  Each task's rate and, while it
## still counts down, its first delay against the piece's record in the stage's glb by `debris_life`; and between two frames the port's
## step (`_run_debris`) from the game's state: every bone's speed, spin, turn, start, bounces and clock, the alpha, delay and clock.
const DEBRIS_LEVELS := {"debris_air": 0, "debris_floor": 1}
const DEBRIS_T := {flip = 0x28, time = 0x2c, rate = 0x5c, alpha = 0x60, delay = 0x64, power = 0x68, gravity = 0x6c, spin = 0x70, n = 0x74, floor = 0x80}
const DEBRIS_B := {v = 0x0, spin = 0x10, q = 0x20, start = 0x30, spin_a = 0x50, bounces = 0x58, tb = 0x5c}
const DEBRIS_BONE := 0x60
const DEBRIS_R := {n = 0x2, time = 0x50, speed = 0x54}
const DEBRIS_TOL := 2e-5                      # relative to 1 or the value: the port steps in Godot's floats


func _debris_capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var name := path.get_file()
	var pieces := {}                             # [id, layout] -> the stage's records
	var last := {}                               # task -> [counter, its bytes, its bones]
	var n := {tasks = {}, stages = {}, steps = 0, bounced = 0, delays = 0}
	var bad: Array = []
	for fr: Dictionary in cap.frames:
		var now := {}
		var key := Vector2i(int(fr.stage[0]), int(fr.stage[1]))
		for e: Dictionary in fr.effects:
			if e.torn or not DEBRIS_LEVELS.has(e.kind):
				continue
			var t := Marshalls.base64_to_raw(e.bytes)
			var rec := Marshalls.base64_to_raw(e.data[0])
			var bones := Marshalls.base64_to_raw(e.data[1])
			var id := "%x:%x" % [int(e.addr), t.decode_u32(0x34)]
			now[id] = [int(fr.counter), t, bones]
			var rate := StageAnim.debris_life(key.x, key.y) * rec.decode_float(DEBRIS_R.time) * t.decode_float(DEBRIS_T.power)
			if absf(t.decode_float(DEBRIS_T.rate) * rate * 59.94 - 1.0) > DEBRIS_TOL:
				bad.append("%d %s stage %s: rate %f, the record's %f" % [fr.counter, e.kind, key, t.decode_float(DEBRIS_T.rate), 1.0 / 59.94 / rate])
			if not n.tasks.has(id):
				n.stages[key] = int(n.stages.get(key, 0)) + 1
				if not pieces.has(key):
					pieces[key] = _debris_records(key)
				n.delays += _debris_delay(t, bones, rec, DEBRIS_LEVELS[e.kind], key, pieces[key], bad)
			n.tasks[id] = true
			if last.has(id) and int(last[id][0]) == int(fr.counter) - 1:
				_debris_pair(last[id], now[id], DEBRIS_LEVELS[e.kind], "%d %s" % [fr.counter, e.kind], n, bad)
		last = now
	print("debris %s: %d tasks, by stage %s, %d first delays, %d steps, %d bounces" % [name, n.tasks.size(), n.stages, n.delays, n.steps, n.bounced])
	for line in bad.slice(0, 20):
		print("  ", line)
	check(n.steps > 0 and n.delays > 0, "%s: pieces fly" % name)
	check(bad.is_empty(), "%s: the pieces fly as in the game (%d differences)" % [name, bad.size()])


## The breakable records of the viewer's glb of a stage, [] without one.
func _debris_records(key: Vector2i) -> Array:
	for f in DirAccess.get_files_at("res://assets"):
		if f.begins_with("stage_") and f.ends_with(".glb.import") and FightStart.stage_of_path(f.trim_suffix(".import")) == key:
			var scene := (load("res://assets/" + f.trim_suffix(".import")) as PackedScene).instantiate()
			var root: Node = scene if scene.has_meta("extras") else scene.find_child("stage", true, false)
			var out: Array = (root.get_meta("extras", {}) as Dictionary).get("sc3_stage_anim", {}).get("breakables", []) if root else []
			scene.free()
			return out
	return []


## 1 when the first delay of the task `t` (what is left of it and the clock: a floor piece's is each bone's, from its last bounce) was
## compared with its record's.
func _debris_delay(t: PackedByteArray, bones: PackedByteArray, rec: PackedByteArray, level: int, key: Vector2i, records: Array,
		bad: Array) -> int:
	var first := _debris_bone(bones, 0)
	var since: float = t.decode_float(DEBRIS_T.time) if level == 0 else first.tb
	if t.decode_float(DEBRIS_T.delay) <= 0.0 or level == 1 and first.bounces > 0:
		return 0
	var delay := t.decode_float(DEBRIS_T.delay) + since
	var factor := StageAnim.debris_life(key.x, key.y) * t.decode_float(DEBRIS_T.power)
	var is_same := func(r: Dictionary) -> bool:
		return int(r.level) == level and int(r.nbones) == rec[DEBRIS_R.n] and is_equal_approx(r.time, rec.decode_float(DEBRIS_R.time)) \
				and is_equal_approx(r.speed, rec.decode_float(DEBRIS_R.speed))
	var same := records.filter(is_same)
	if same.is_empty() or not same.any(func(r: Dictionary) -> bool: return r.points.size() > 1 and absf(float(r.points[1][0]) * factor - delay) < 1e-3):
		bad.append("stage %s level %d: a first delay of %f, the records' x %f %s" % [key, level, delay, factor,
				same.map(func(r: Dictionary) -> float: return r.points[1][0] if r.points.size() > 1 else 0.0)])
	return 1


func _debris_pair(a: Array, b: Array, level: int, at: String, n: Dictionary, bad: Array) -> void:
	var ta: PackedByteArray = a[1]
	var tb: PackedByteArray = b[1]
	# the updates between them, by the delay, then the alpha: none while the bout stands still, several where P1's counter waits
	var updates := roundi((ta.decode_float(DEBRIS_T.delay) - tb.decode_float(DEBRIS_T.delay)) * 59.94) + \
			roundi((ta.decode_float(DEBRIS_T.alpha) - tb.decode_float(DEBRIS_T.alpha)) / ta.decode_float(DEBRIS_T.rate))
	if updates == 0:
		return
	var st := StageAnim.new({})
	var count := ta.decode_s32(DEBRIS_T.n)
	var piece := {array = 0x100, base = 0x1000, end = 0x2000, word = 0x20, level = level, task = null}
	var t := {piece = piece, level = level, alpha = ta.decode_float(DEBRIS_T.alpha), delay = ta.decode_float(DEBRIS_T.delay),
			rate = ta.decode_float(DEBRIS_T.rate), gravity = ta.decode_float(DEBRIS_T.gravity), power = ta.decode_float(DEBRIS_T.power),
			floor = ta.decode_float(DEBRIS_T.floor), flip = 0, time = ta.decode_float(DEBRIS_T.time), done = false, bones = []}
	for j in count:
		t.bones.append(_debris_bone(a[2], j))
	st.breakables = {groups = {}, solid = [], debris = [t]}
	for k in updates:
		st._run_debris(1.0 / 59.94, Transform3D.IDENTITY)
	n.steps += updates
	var same := func(x: float, y: float) -> bool: return absf(x - y) <= DEBRIS_TOL * maxf(1.0, absf(y))
	if not same.call(t.alpha, tb.decode_float(DEBRIS_T.alpha)) or not same.call(t.delay, tb.decode_float(DEBRIS_T.delay)):
		bad.append("%s: alpha %f delay %f, the game's %f %f" % [at, t.alpha, t.delay, tb.decode_float(DEBRIS_T.alpha), tb.decode_float(DEBRIS_T.delay)])
	for j in count:
		var want := _debris_bone(b[2], j)
		var got: Dictionary = t.bones[j]
		var off: Array = []
		for k: String in ["v", "start"]:
			if (got[k] as Vector3).distance_to(want[k]) > DEBRIS_TOL * maxf(1.0, (want[k] as Vector3).length()):
				off.append([k, got[k], want[k]])
		for k: String in ["q", "spin"]:
			var x: Quaternion = got[k]
			var y: Quaternion = want[k]
			if (x - y).length() > DEBRIS_TOL:
				off.append([k, x, y])
		if got.bounces != want.bounces or not same.call(got.tb, want.tb) and level == 1 or not same.call(got.spin_a, want.spin_a):
			off.append(["bounces", got.bounces, want.bounces, got.tb, want.tb, got.spin_a, want.spin_a])
		if want.bounces != (_debris_bone(a[2], j).bounces):
			n.bounced += 1
		if not off.is_empty():
			bad.append("%s bone %d after %d bounces: %s" % [at, j, _debris_bone(a[2], j).bounces, off])


func _debris_bone(b: PackedByteArray, j: int) -> Dictionary:
	var o := DEBRIS_BONE * j
	var f := func(at: int) -> float: return b.decode_float(o + at)
	var v := func(at: int) -> Vector3: return Vector3(f.call(at), f.call(at + 4), f.call(at + 8))
	var q := func(at: int) -> Quaternion: return Quaternion(f.call(at), f.call(at + 4), f.call(at + 8), f.call(at + 12))
	return {v = v.call(DEBRIS_B.v), spin = q.call(DEBRIS_B.spin), q = q.call(DEBRIS_B.q), start = v.call(DEBRIS_B.start),
			spin_a = f.call(DEBRIS_B.spin_a),
			bounces = b.decode_s32(o + DEBRIS_B.bounces), tb = f.call(DEBRIS_B.tb)}


## Gimmick types 1..4 (StageWalls, the manager DAT_003dd40c): a crack hides the intact wall (weight B) and sends the pieces
## flying from the record position (+ point 0) at 0.8 .. 1.2 x +0x54, fading over +0x50 s; a crack on a record's secondary
## group (point 3i + 1 x) moves the pieces by point 3i + 2 first; a break puts the next mark of table 0 at the point and sends
## table 1's next member off from it, and starts the group's clips; the round reset restores everything.
func _walls() -> void:
	var rest_a := Transform3D(Basis.IDENTITY, Vector3(0.5, 1, 0))
	var rest_b := Transform3D(Basis.IDENTITY, Vector3(-0.5, 1, 0))
	var at := func(p: Vector3) -> Array:
		return rows(Transform3D(Basis.IDENTITY, p))
	var rec := func(type: int, group: int, flags: int, word: int, arr: int, n: int, pts: Array) -> Dictionary:
		return {"type": type, "group": group, "flags": flags, "array": arr, "base": arr + 0x100, "end": arr + 0x200,
				"weight_word": word, "nbones": n, "a": 5.0 if type == 2 else 1.0, "b": 9.8 if type == 2 else 0.0,
				"matrix": at.call(Vector3(0, 1, 0)), "time": 0.5 if type == 2 else 1.0, "speed": 4.0, "points": pts, "bones": []}
	var clip := PackedFloat32Array()
	for f in 3:                                          # one bone slot: f m over element -1
		clip.append_array([0.0, float(f), 0.0, 0.0, 0.0, 0.0, 1.0])
	var r3: Dictionary = rec.call(3, 3, 2, 0x28, 0x5000, 1, [])
	r3["bones"] = [[0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, 0.25, 0.0, 0.0, 0xff]]
	r3["slots"] = [[0, -1]]
	r3["clips"] = [{"frames": 3, "flags": 0, "stored": 3, "slots": 1, "poses": Marshalls.raw_to_base64(clip.to_byte_array())}]
	var second := [[0.0, 0.0, 1.0, 1.0, 0, 0, 0, 0], [7.0, 0, 0, 0, 0, 0, 0, 0], [2.0, 0.0, 0.0, 1.0, 0.0, 0.25, 0.0, 0.0],
			[2.0, 1.0, 0.0, 1.0, 0, 0, 0, 0]]
	var recs := [rec.call(1, 1, 0, 0x10, 0x1000, 0, []), rec.call(2, 1, 0, 0x14, 0x2000, 2, [[0.0, 1.0, 1.0, 1.0, 0, 0, 0, 0]]),
			rec.call(2, 2, 0, 0x18, 0x3000, 2, second), rec.call(4, 3, 0, 0x20, 0x4000, 0, []),
			rec.call(4, 3, 0, 0x24, 0x4400, 0, []), rec.call(2, 3, 1, 0x2c, 0x6000, 2, []), r3]
	var mats := {}
	for r in recs:
		for k in [-1, 0, 1]:
			mats[str(int(r.base) + 0x40 * k)] = rows([Transform3D.IDENTITY, rest_a, rest_b][k + 1])
			mats[str(int(r.end) + 0x40 * k)] = rows([Transform3D.IDENTITY, rest_a, rest_b][k + 1])
	var consts := {}
	for wd in [0x10, 0x14, 0x18, 0x20, 0x24, 0x28, 0x2c]:
		consts[str(wd)] = [0.5]
	var st := StageAnim.new({"walls": recs, "mats": mats, "consts": consts}, 3)
	var wl := st.walls
	# regression: the walls held their stage (StageWalls.anim) as it held them, so no stage with walls ever freed
	var dropped := StageAnim.new({"walls": recs, "mats": mats, "consts": consts}, 3)
	var gone: WeakRef = weakref(dropped)
	dropped = null
	check(gone.get_ref() == null, "a stage with walls frees when dropped")
	# regression: a running task and its slot held each other (slot.task, the task's slot), so the records of walls that
	# broke and were not reset never freed (and Godot's variant pools reported pages in use at exit)
	var held: Array = _drop_running_walls({"walls": recs, "mats": mats, "consts": consts})
	check(held[1] >= 3 and (held[0] as WeakRef).get_ref() == null, "running wall tasks free with their stage (%d tasks)" % held[1])
	check(wl.list.size() == 3 and wl.tables[0].size() == 1 and wl.tables[0][0].members.size() == 2 and wl.tables[1].size() == 1
		and wl.clip_list.size() == 1, "registration: list, group tables, clip list")
	check(st.consts[0x10][0] == 1.0 and st.consts[0x14][0] == 0.0 and st.consts[0x20][0] == 0.0 and st.consts[0x28][0] == 0.5,
		"load: intact wall A, pieces and marks hidden, clip record kept")
	var r3_rest: Transform3D = st.mem[0x5100]
	check(near_t(st.mem[0x5100 - 0x40], Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
		and near_t(r3_rest, Transform3D(StageAnim.euler(0, 0.25, 0), Vector3(0, 1.5, 0))), "the clip record rebuilt from its bone table")
	var gm := st.rng.copy()
	wl.crack(1)
	st.step(DT, Transform3D.IDENTITY)
	check(st.consts[0x10][0] == 0.0, "a crack hides the intact wall (weight B)")
	for j in 2:
		gm.mt_float(); gm.mt_float(); gm.mt_float(); gm.mt_float(); gm.mt_int(); gm.mt_float()
	check(st.rng.same_state(gm), "each flying bone draws its axis, spin, the spin's sign word and speed on MT (FUN_0016d280)")
	check(is_equal_approx(st.consts[0x14][0], 1.0 - 1.0 / 30.0) and st.arrays[0x2000] == 0x2100, "pieces: weight 1 - 1 / (60 x 0.5), two flips")
	check((st.mem[0x2100] as Transform3D).origin.is_equal_approx(rest_a.origin), "frame 0: the piece where it was (turned once)")
	st.step(DT, Transform3D.IDENTITY)
	var p: Vector3 = (st.mem[0x2200] as Transform3D).origin
	var dir := (Vector3(0.5, 0, 0) + Vector3(0, 0, 1)).normalized()
	var v := (p - rest_a.origin + Vector3(0, 9.8 * 0.5 * DT * DT, 0)) / DT
	check(v.normalized().distance_to(dir) < 1e-3 and v.length() > 4.0 * 0.79 and v.length() < 4.0 * 1.21,
		"the piece flies along normalize(start - O + point 0 - O) (%s)" % v)
	var b0: Basis = (st.mem[0x2200] as Transform3D).basis
	check(not b0.is_equal_approx(Basis.IDENTITY) and is_equal_approx(b0.determinant(), 1.0), "and spins")
	for f in 40:
		st.step(DT, Transform3D.IDENTITY)
	check(st.consts[0x14][0] == 0.0 and wl.tasks.is_empty() and wl.list[1].task == null, "faded out, slot free")
	wl.crack(7)                                           # group 7 = point 1 x of the record of group 2
	st.step(DT, Transform3D.IDENTITY)
	var moved: Transform3D = st.mem[0x3100]
	check(moved.origin.is_equal_approx(Vector3(2.5, 0, 0)) and absf(moved.basis.z.dot(Vector3.RIGHT)) > 0.95,
		"secondary group: moved by point 2 (a quarter turn about y, %s)" % moved)
	var pt := Vector3(3, 0, 4)
	wl.break_at(3, pt)
	st.step(DT, Transform3D.IDENTITY)
	check(st.consts[0x20][0] == 1.0 and (st.mem[0x4100 - 0x40] as Transform3D).origin == Vector3(3, 1, 4), "break: mark 1 at the point, record height")
	check((st.mem[0x6100] as Transform3D).origin.is_equal_approx(rest_a.origin + pt - Vector3(0, 1, 0)), "table 1: the piece starts shifted by the point")
	check(st.arrays[0x5000] == 0x5200 and near_t(st.mem[0x5200], Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)), 1e-5), "the clip starts (frame 1 x 1)")
	wl.break_at(3, pt + Vector3(1, 0, 0))
	st.step(DT, Transform3D.IDENTITY)
	check(st.consts[0x24][0] == 1.0 and (st.mem[0x4500 - 0x40] as Transform3D).origin == Vector3(4, 1, 4), "the next break: mark 2")
	check(wl.clip_list[0].task == null and st.arrays[0x5000] == 0x5100, "the clip ended at its last frame (flipped, not sampled) and freed its slot (flag 2)")
	wl.reset(-1)
	check(wl.tasks.is_empty() and st.consts[0x10][0] == 1.0 and st.consts[0x18][0] == 0.0 and st.consts[0x20][0] == 0.0
		and st.arrays[0x3000] == 0x3100 and near_t(st.mem[0x3100], rest_a), "round reset")
	# the real walls: every group cracks and breaks, the pieces come down and fade, nothing stays running
	for name in ["stage_0130", "stage_0202", "stage_0116"]:
		var path := "res://assets/%s.glb" % name
		if not FileAccess.file_exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
		var a := StageAnim.new(root.get_meta("extras", {}).get("sc3_stage_anim", {}), 1)
		scene.free()
		check(a.walls != null, "%s: wall records exported" % name)
		if a.walls == null:
			continue
		var groups := {}
		for r in a.walls.recs:
			groups[r.group] = true
		for g in groups:
			a.walls.crack(g)
			a.walls.break_at(g, Vector3.ZERO)
		var started := a.walls.events.size()
		var finite := true
		for f in 300:
			a.step(DT, Transform3D.IDENTITY)
			for r in a.walls.recs:
				for j in r.n:
					finite = finite and (a.mem[int(a.arrays.get(r.array, r.base)) + 0x40 * j] as Transform3D).origin.is_finite()
		var debris := 0
		for t in a.walls.tasks:
			debris += 1 if t.kind == 0 else 0
		print("%s: %d wall records, %d groups, %d events, %d tasks left" % [name, a.walls.recs.size(), groups.size(), started, a.walls.tasks.size()])
		check(finite and debris == 0, "%s: pieces finite, all flights over after 5 s" % name)


func _conversions() -> void:
	# FUN_00101638 = Rz Ry Rx (a5_parse.euler_turns): row 2 of the column matrix is (-sy, cy sx, cy cx)
	var x := 0.1
	var y := 0.2
	var z := 0.3
	var b := StageAnim.euler(x, y, z)
	var cx := cos(x * TAU)
	var sx := sin(x * TAU)
	var cy := cos(y * TAU)
	var sy := sin(y * TAU)
	check(Vector3(b.x.z, b.y.z, b.z.z).distance_to(Vector3(-sy, cy * sx, cy * cx)) < 1e-6, "euler = Rz Ry Rx")
	check(StageAnim.rot_y(0.3).is_equal_approx(StageAnim.euler(0, 0.3, 0)), "rot_y = euler(0, a, 0)")
	var t := StageAnim.engine_matrix([1, 0, 0, 0, 0, 2, 0, 0, 0, 0, 3, 0, 4, 5, 6, 1])
	check(t * Vector3(1, 1, 1) == Vector3(5, 7, 9), "row-vector matrix: p x M = (x, 2 y, 3 z) + (4, 5, 6)")
	# the EE rounds toward zero (the movers): 1 / 3 -> 0x3eaaaaaa, not the nearest 0x3eaaaaab; the rest of a sum counts
	check(StageAnim.chop(1.0 / 3.0) == 0.3333333134651184 and StageAnim.chop(-1.0 / 3.0) == -0.3333333134651184,
		"chop: 1 / 3 rounds toward zero")
	check(StageAnim.chop(0.5) == 0.5 and StageAnim.chop_add(1.0, 2.0) == 3.0, "chop: exact results stay")
	check(StageAnim.chop_add(1.0, -1e-20) == 0.9999999403953552 and StageAnim.chop_add(-1.0, 1e-20) == -0.9999999403953552,
		"chop_add: a rest below the double's precision still rounds toward zero")
	check(StageAnim.chop_add(1.0, 1e-20) == 1.0, "chop_add: a rest away from zero is dropped")
	_fpu_sums()
	# FUN_00101098 of an eagle of 0014: T = identity with 1.355e-20 at row 3 z; the tiny term pulls the translation one ulp
	# toward zero (Godot's product, rounded to nearest, keeps 37.5)
	var tv := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)), Vector3(0, 0, 37.5))
	var tt := Transform3D(Basis.IDENTITY, Vector3(0, 0, 1.3552527156068805e-20))
	check(StageAnim.chop_mul(tv, tt).origin == Vector3(0, 0, 37.499996185302734) and (tv * tt).origin.z == 37.5,
		"chop_mul: T x V rounds toward zero term by term")
	check(StageAnim.chop_mul(tv, Transform3D.IDENTITY) == tv, "chop_mul: identity")


## fpu_add against FPU_ADD_SUB written out word by word.  Regression: its fast path took a sum of two terms of one sign as the caller's
## doubles, and yaw_rows(0.1) went one step off; both terms are float32 first, a constant's double too.
func _fpu_sums() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var off := 0
	for i in 20000:
		var a := rng.randf_range(-1.0, 1.0) * pow(2.0, rng.randi_range(-6, 6))
		var b := rng.randf_range(-1.0, 1.0) * pow(2.0, rng.randi_range(-30, 6))
		if i % 3 != 0:                               # doubles (randf_range's values are float32, as most callers' terms are)
			a /= 3.0
			b /= 3.0
		off += int(var_to_bytes(StageAnim.fpu_add(a, b)) != var_to_bytes(_fpu_sum(a, b)))
	check(off == 0, "fpu_add gives FPU_ADD_SUB's words (%d of 20000 off)" % off)
	check(StageAnim.fpu_add(0.1, 0.0) == StageAnim.f32(0.1), "a double term is taken as float32 first")


static func _fpu_sum(a: float, b: float) -> float:
	var ab := PackedFloat32Array([a, b]).to_byte_array()
	var w := [ab.decode_u32(0), ab.decode_u32(4)]
	var d: int = ((w[0] >> 23) & 0xff) - ((w[1] >> 23) & 0xff)
	var small := 1 if d > 0 else 0                 # the term with the smaller exponent
	if absi(d) >= 25:
		w[small] &= 0x80000000
	elif absi(d) > 1:
		w[small] &= (0xffffffff << (absi(d) - 1)) & 0xffffffff
	ab.encode_u32(0, w[0])
	ab.encode_u32(4, w[1])
	var x := ab.decode_float(0)
	var y := ab.decode_float(4)
	var s := x + y                                   # two float32 30 binades apart at most: exact in a double
	var out := StageAnim.f32(s)
	if absf(out) > absf(s):
		var o := PackedFloat32Array([out]).to_byte_array()
		o.encode_u32(0, o.decode_u32(0) - 1)
		out = o.decode_float(0)
	return out


## Record 4 turns a matrix channel about y at +4 turns / s; op 0x41 applies it in the node's local frame (M x current).
func _rotation_and_matrix_op() -> void:
	var rest := Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))
	var a := StageAnim.new(extras([[18, 0]] + NODE, [rec(4, 0x10, 0, 0, 0, {4: 0.25})], [0, 0, 1], [[[0x41, 0, 0, 0]]], rest))
	check(near_t(a.node_transform(0), Transform3D.IDENTITY), "at rest before the first frame")
	for i in 60:
		a.step(DT, Transform3D.IDENTITY)
	var w: Transform3D = a.world[WORLD]
	check(near_t(w, Transform3D(StageAnim.rot_y(0.25), Vector3(1, 2, 3))), "quarter turn after 1 s, in place: %s" % w)
	check(is_equal_approx(a.node_weight(0), 1.0), "no weight op: weight 1")


## Record 0x12 (timed float) drives the weight (op 3 from 2.0), op 0xc2 caps it by the camera distance.
func _timed_weight_and_distance() -> void:
	var timed := rec(0x12, 0x30, 0, 0, 0, {0xc: 10.0, 0x10: 0.0, 0x14: 1.0, 0x20: 1.0, 0x24: 2.0, 0x28: 5.0, 0x2c: 6.0})
	var prog := [[3, 0, 0, 0], [0xc2, 0, 0, 0, 0.0, 1.0, 1.0, 2.0, 10.0, 20.0]]
	var a := StageAnim.new(extras([[18, 0]] + NODE, [timed], [1, 0, 0], [prog]))
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	check(a.node_weight(0) == 0.0, "t = 0: value 0 -> weight 0 (%f)" % a.node_weight(0))
	while a.anims[0].rec.decode_float(8) < 1.5 - DT / 2:
		a.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	a.step(0.0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	check(absf(a.node_weight(0) - 0.5) < 1e-3, "t = 1.5: half way up the cosine ramp (%f)" % a.node_weight(0))
	while a.anims[0].rec.decode_float(8) < 3.0:
		a.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	check(is_equal_approx(a.node_weight(0), 1.0), "t = 3: value 1, camera 5 m away: weight 1")
	a.step(0.0, Transform3D(Basis.IDENTITY, Vector3(0, 0, 15)))
	check(absf(a.node_weight(0) - 0.5) < 1e-5, "camera 15 m away: op 0xc2 ramp 10..20 m -> 0.5 (%f)" % a.node_weight(0))


## Occluder quad (identity: the plane y = 0, |x|, |z| <= 0.5) between the camera and the target -> record 1 hides the node.
func _occluder_switch() -> void:
	var q := PackedByteArray()
	q.resize(StageAnim.OCC_QUAD)
	for k in 16:
		q.encode_float(4 * k, 1.0 if k % 5 == 0 else 0.0)
	q.encode_float(0x44, -1.0)
	q.encode_float(0x48, -0.5)
	var switch := rec(1, 0x10, 0, 1, 1)
	switch[5] = 0
	var a := StageAnim.new(extras([[2, 0], [18, 0]] + NODE, [switch], [1, 0, 0], [[[1, 0, 0, 0]]], Transform3D.IDENTITY,
		[{"n": 1, "quads": Marshalls.raw_to_base64(q)}]))
	var cam := Transform3D(Basis.IDENTITY, Vector3(0, -5, 0))
	a.step(DT, cam, [], [Vector3(0, 5, 0)])
	check(a.occ_values[0] == 1.0 and a.node_weight(0) == 0.0, "target behind the quad: hidden (%s, %f)" % [a.occ_values, a.node_weight(0)])
	a.step(DT, cam, [], [Vector3(3, 5, 0)])
	check(a.occ_values[0] == -1.0 and a.node_weight(0) == 1.0, "line misses the quad: shown")
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 5, 0)), [], [Vector3(0, -5, 0)])
	check(a.occ_values[0] == -1.0, "camera in front of the plane: no test")


## Record 8 (camera zone: one plane, identity -> y of the camera) and record 3 (direction vs the camera's view direction).
func _camera_zone_and_angle() -> void:
	var zone := rec(8, 0x50, 0, 1, 0)
	zone[4] = 1
	for k in 16:
		zone.encode_float(0x10 + 4 * k, 1.0 if k % 5 == 0 else 0.0)
	var angle := rec(3, 0x20, 1, 0, 0, {8: 0.5, 0xc: -0.5, 0x18: 1.0})          # direction (0, 0, 1)
	var a := StageAnim.new(extras([[18, 0]], [zone, angle], [2, 0, 0], []))
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	check(a.ch_f[0] == 1.0, "camera on the positive side: zone value 1")
	check(a.ch_f[1] == 0.0, "camera looks along -z, direction +z: dot -1 -> 0")
	a.step(DT, Transform3D(Basis(Vector3.UP, PI), Vector3(0, -1, 0)))
	check(a.ch_f[0] == 0.0, "camera below the plane: zone value 0")
	check(a.ch_f[1] == 1.0, "camera turned round: dot 1 -> 1")

	# after a (0xd) pair {M, M^-1} (M = half a turn about y): record 3 takes its direction x M^-1 and record 8 the camera x M
	# (0074 against the game: the river banks of the raft fade by the camera direction in the pair's frame)
	var x := extras([[13, PAIR_M], [18, 0]], [zone, angle], [2, 0, 0], [])
	var m := Transform3D(Basis(Vector3.UP, PI), Vector3(0, -2, 0))
	x.mats[str(PAIR_M)] = rows(m)
	x.mats[str(PAIR_M + 0x40)] = rows(m.affine_inverse())
	a = StageAnim.new(x)
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	check(a.ch_f[1] == 1.0, "pair: the direction x M^-1 is -z, along the camera: 1")
	check(a.ch_f[0] == 0.0, "pair: the camera x M is at y = -1: zone value 0 (%f)" % a.ch_f[0])


## Record 9 with fixed rates (byte 2 set): the matrix of a frame uses the phases of the frame before.
func _rocking() -> void:
	var rock := rec(9, 0x50, 0, 1, 0, {4: 1.0, 8: 1.0, 0x44: 0.008, 0x48: 0.004, 0x4c: 0.006})
	var a := StageAnim.new(extras([[18, 0]], [rock], [0, 0, 1], []))
	a.step(DT, Transform3D.IDENTITY)
	check(near_t(a.ch_m[0], Transform3D.IDENTITY), "first frame: phases 0")
	a.step(DT, Transform3D.IDENTITY)
	var c: Array = StageAnim.ROCK_C
	var want := Transform3D(StageAnim.euler(StageAnim.sin_t(c[1]) * 0.008, StageAnim.sin_t(c[2]) * 0.004,
		StageAnim.sin_t(c[3]) * 0.006), Vector3(0, StageAnim.sin_t(c[0]) * StageAnim.ROCK_LIFT, 0))
	check(near_t(a.ch_m[0], want, 1e-6), "second frame: drift of one frame (%s)" % a.ch_m[0])


## A gimmick clip player (stage-geometry.md 3.1, type 0) over the array at PP (buffers A = BUF_A, B = BUF_B, element -1 before
## each): it flips buffers, samples bone 0 = (q | t) x element -1 and bone 1 under bone 0, blends stored frames, wraps into
## the next clip; a node loading bone 1 moves with it.
const BUF_A := 900
const BUF_B := 1100


static func player_clip(frames: int, turns: Array) -> Dictionary:
	var p := PackedFloat32Array()
	for a in turns:                                       # 2 bone slots per frame: bone 0 turns about y, bone 1 sits 1 m up
		var q := Quaternion(Vector3.UP, float(a) * TAU)
		p.append_array([0.0, 0.0, 0.0, q.x, q.y, q.z, q.w, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0])
	return {"frames": frames, "flags": 0, "stored": turns.size(), "slots": 2,
		"poses": Marshalls.raw_to_base64(p.to_byte_array())}


func _clip_player() -> void:
	var stream := [[1], [12, PP, 1], [10, WEIGHT], [6, WORLD]]
	var x := extras(stream, [], [0, 0, 0], [])
	var shift := Transform3D(Basis.IDENTITY, Vector3(5, 0, 0))
	x.mats = {str(BUF_A - 0x40): rows(shift), str(BUF_B - 0x40): rows(shift)}
	x["arrays"] = {str(PP): BUF_A}
	x["players"] = [{"array": PP, "base": BUF_A, "end": BUF_B, "variant": 0, "rate": 60.0, "frame0": 0.0, "radius": 0.0,
		"weight_word": WORD, "matrix": rows(Transform3D.IDENTITY), "bones": [[0, -1], [1, 0]],
		"clips": [player_clip(3, [0.0, 0.25, 0.5]), player_clip(2, [0.5, 0.5])]}]
	var a := StageAnim.new(x)
	a.step(DT, Transform3D.IDENTITY)
	check(a.arrays[PP] == BUF_B, "the first frame flips to buffer B")
	var w: Transform3D = a.world[WORLD]
	check(near_t(w, Transform3D(Basis.IDENTITY, Vector3(5, 1, 0))), "frame 0: bone 1 one metre over element -1 (%s)" % w)
	a.step(DT, Transform3D.IDENTITY)
	check(a.arrays[PP] == BUF_A and near_t(a.mem[BUF_A], Transform3D(Basis(Vector3.UP, TAU / 4), Vector3(5, 0, 0))),
		"frame 1 in buffer A: a quarter turn")
	a.players[0].rate = 30.0
	a.players[0].frame = 0.5
	a.step(DT, Transform3D.IDENTITY)
	check(near_t(a.mem[BUF_B], Transform3D(Basis(Vector3.UP, TAU / 8), Vector3(5, 0, 0)), 1e-5), "frame 0.5: slerp to 1/8 turn")
	a.players[0].frame = 2.25
	a.step(DT, Transform3D.IDENTITY)
	check(a.players[0].clip == 1 and is_equal_approx(a.players[0].frame, 0.25 + 0.5), "past the last frame: wrapped into clip 1")
	check(near_t(a.mem[BUF_A], Transform3D(Basis(Vector3.UP, PI), Vector3(5, 0, 0)), 1e-5), "clip 1 holds half a turn")
	# variant 4 plays once and stops flipping; the view test writes the weight word
	x.players[0]["variant"] = 4
	x.players[0]["radius"] = 1.0
	x["consts"] = {str(WORD): [0.5]}
	a = StageAnim.new(x)
	a.players[0].frame = 2.0
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(5, 0, -10)))         # 10 m away, looking away from it (-z): out of view
	check(a.players[0].done and a.consts[WORD][0] == 0.0, "variant 4 holds its last frame; camera facing away: weight 0")
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(5, 0, 10)))          # 10 m away, looking at it
	check(a.arrays[PP] == BUF_B and a.consts[WORD][0] == 1.0, "no more flips; in view: weight 1")
	# regression 2026-12-25: the view test's place is the weighted eye (FUN_00135d60), only its direction the drawn view's
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(5, 0, 10)), [], [], true, Vector3(5, 0, -10))
	check(a.consts[WORD][0] == 0.0 and a.task_eye == Vector3(5, 0, -10) and a.cam_pos == Vector3(5, 0, 10), "behind the tasks' own eye: weight 0")


## A kind-3 mover (stage-geometry.md 3.1, FUN_00162718) on straight segments (curve terms 0): path 0 runs (0, 0, 0) ->
## (10, 0, 0) -> (10, 0, 10) and hands over to path 1 (fixed entry), path 1 runs back to the origin and returns to path 0 by
## its loop count; t steps by speed 0.5 x path 1.0 x point rate 0.25 = 1/8 per frame.  A clip player of variant 2 rides it.
const MOVER_T := 1300                # target matrix of the mover
const WORD2 := 704                   # weight word of path 1
const MOVER_DT := 1.0 / 59.94        # one engine frame


static func mover_path(pts: Array, words: Array, kind: int, to: int) -> Dictionary:
	var points := []
	var chords := []
	var curves := []
	for i in pts.size():
		var p: Vector3 = pts[i]
		var c: Vector3 = p - pts[i - 1] if i > 0 else Vector3.ZERO
		points.append_array([p.x, p.y, p.z, 0.25])
		chords.append_array([c.x, c.y, c.z, 0.0])
		curves.append_array([0.0, 0.0, 0.0, 0.0])
	return {"first": 0, "segments": pts.size() - 1, "speed": 1.0, "points": points, "chords": chords, "curves": curves,
		"words": words, "branches": [{"kind": kind, "paths": [to]}]}


func _movers() -> void:
	var x := extras([], [], [0, 0, 0], [])
	x.mats = {str(MOVER_T): rows(Transform3D.IDENTITY), str(BUF_A - 0x40): rows(Transform3D.IDENTITY),
		str(BUF_B - 0x40): rows(Transform3D.IDENTITY)}
	x["consts"] = {str(WORD): [0.5], str(WORD2): [0.5]}
	x["arrays"] = {str(PP): BUF_A}
	x["movers"] = [{"id": 2, "flags": 0x87, "speed": 0.5, "target": MOVER_T, "start": 0, "paths": [
		mover_path([Vector3.ZERO, Vector3(10, 0, 0), Vector3(10, 0, 10)], [WORD], -1, 1),
		mover_path([Vector3(10, 0, 10), Vector3.ZERO], [WORD2], 0, 0)]}]
	x["players"] = [{"array": PP, "base": BUF_A, "end": BUF_B, "variant": 2, "mover": 2, "rate": 0.0, "frame0": 0.0,
		"radius": 0.0, "weight_word": 0, "matrix": rows(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))), "bones": [],
		"clips": [player_clip(2, [0.0, 0.0])]}]
	var a := StageAnim.new(x)
	var mv: Dictionary = a.movers[0]
	check(mv.t == 0.125 and a.consts[WORD][0] == 1.0 and a.consts[WORD2][0] == 0.0,
		"stage load: one frame on path 0, its word 1, the other path's word 0")
	a.step(MOVER_DT, Transform3D.IDENTITY)
	var m: Transform3D = a.mem[MOVER_T]
	check(near_t(m, Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(1.25, 0, 0))),
		"t = 1/8 of segment 0; rows (up x d, d x (up x d), d), d = back along the motion (%s)" % m)
	check(near_t(a.mem[BUF_B - 0x40], m * Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))),
		"variant 2: element -1 := record matrix x the mover's matrix")
	for k in 7:
		a.step(MOVER_DT, Transform3D.IDENTITY)
	m = a.mem[MOVER_T]
	check(near_t(m, Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(10, 0, 0))),
		"segment 1 starts at the second point, still facing +x (%s)" % m)
	a.step(MOVER_DT, Transform3D.IDENTITY)
	check(near_t(a.mem[MOVER_T], Transform3D(Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3(0, 0, -1)), Vector3(10, 0, 1.25))),
		"along +z: turned a quarter (%s)" % a.mem[MOVER_T])
	for k in 7:
		a.step(MOVER_DT, Transform3D.IDENTITY)
	check(mv.path == 1 and mv.loops == 0 and a.consts[WORD][0] == 0.0 and a.consts[WORD2][0] == 1.0,
		"past the last segment: fixed entry -> path 1; the words follow the path")
	check(near_t(a.mem[MOVER_T], Transform3D(a.mem[MOVER_T].basis, Vector3(10, 0, 10))), "path 1 starts at its first point")
	for k in 8:
		a.step(MOVER_DT, Transform3D.IDENTITY)
	check(mv.path == 0 and mv.loops == 1 and a.consts[WORD][0] == 1.0, "back on the start path by the loop count: loop 1")
	x.players[0]["variant"] = 3                    # variant 3 needs the scene's instance motion: element -1 stays
	a = StageAnim.new(x)
	a.mem[BUF_B - 0x40] = Transform3D(Basis.IDENTITY, Vector3(7, 7, 7))
	a.step(MOVER_DT, Transform3D.IDENTITY)
	check(a.mem[BUF_B - 0x40].origin == Vector3(7, 7, 7), "variant 3 without an instance motion leaves element -1")


## Skinned packets (stage-geometry.md 2.1): vertex = sum (p_i, w_i) x A[palette[k_i]] over the array's current buffer, p_i stored
## x its weight.
func _skinning() -> void:
	var x := extras([], [], [0, 0, 0], [])
	x.mats = {str(BUF_A): rows(Transform3D(Basis.IDENTITY, Vector3(10, 0, 0))), str(BUF_A + 0x40): rows(Transform3D(Basis(Vector3.UP, TAU / 4)))}
	x["arrays"] = {str(PP): BUF_A}
	var infl := PackedFloat32Array([1.0, 1, 0, 0, 0.5, 0.5, 0, 0, 0.5, 0, 0.5, 0])     # (w, x, y, z) per influence
	x.nodes[0]["skin"] = {"array": PP, "palette": [1, 0], "surfaces": [{
		"counts": Marshalls.raw_to_base64(PackedByteArray([1, 2])), "slots": Marshalls.raw_to_base64(PackedByteArray([0, 0, 1])),
		"infl": Marshalls.raw_to_base64(infl.to_byte_array()),
		"uv": Marshalls.raw_to_base64(PackedFloat32Array([0, 0, 1, 0]).to_byte_array()),
		"col": Marshalls.raw_to_base64(PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1]).to_byte_array()),
		"uv2": Marshalls.raw_to_base64(PackedFloat32Array([3, 1, 3, 1]).to_byte_array()),
		"nrm": Marshalls.raw_to_base64(PackedFloat32Array([0, 0, 2, 0.5, 0, 0, 0.5, 0, 0]).to_byte_array()),
		"tris": Marshalls.raw_to_base64(PackedInt32Array([0, 1, 0]).to_byte_array())}]}
	var a := StageAnim.new(x)
	var pos: PackedVector3Array = a.skin_positions(0)[0]
	check(pos[0].distance_to(Vector3(0, 0, -1)) < TOL, "one influence: palette entry 0 = element 1 turns (1, 0, 0) to %s" % pos[0])
	check(pos[1].distance_to(Vector3(5, 0.5, -0.5)) < TOL, "two halves: (0, 0, -1) / 2 + (10, 1, 0) / 2 = %s" % pos[1])
	# the normals the lit draws read: rotated, not moved, summed over the influences, and their lengths as they are in the light
	# state's fraction (an env pass's in its place).  Regressions: a skinned draw had none, its light state and env pass were
	# left out; the lengths were lost, so a vertex between two bones was too bright
	var nrm: Dictionary = a.skin_normals(0)[0]
	check(nrm.nrm[0].distance_to(Vector3(1, 0, 0)) < TOL and nrm.nrm[1].distance_to(Vector3(1, 0, -1).normalized()) < TOL,
			"the skinned normals (%s)" % [nrm.nrm])
	check(nrm.uv2[0].distance_to(Vector2(3.25, 1)) < TOL and nrm.uv2[1].distance_to(Vector2(3 + (sqrt(0.5) - 1) / 4, 1)) < TOL,
			"their lengths 2 and 0.71 in the light state 3 (%s)" % [nrm.uv2])
	x.nodes[0].skin.surfaces[0]["env"] = true
	var ev: PackedVector2Array = StageAnim.new(x).skin_normals(0)[0].uv2
	check(ev[0].distance_to(Vector2(2, 1)) < TOL, "an env pass's vector factor is the length itself (%s)" % [ev])
	x.nodes[0].skin.surfaces[0].erase("env")
	x.nodes[0].skin.surfaces[0].erase("nrm")
	check((StageAnim.new(x).skin_normals(0)[0].nrm as PackedVector3Array).is_empty(), "none where no draw reads them")
	a.arrays[PP] = BUF_A + 0x40                      # the other buffer: entry 0 -> BUF_A + 0x80, not loaded (identity)
	check(a.skin_positions(0)[0][0].distance_to(Vector3(1, 0, 0)) < TOL, "the palette follows the array's current buffer")


## A record of `extras.sc3_stage_anim.springs`: 1 m long under `parent` at `t`.
static func spring(bone: int, parent: int, t: Array, damp := 0.9) -> Dictionary:
	return {"bone": bone, "name": "S%d" % bone, "parent_bone": parent, "t": t, "rest": [0, 0, 0, 1], "length": 1.0, "radius": 1.0,
		"k": 0.01, "damp": damp, "mode_a": 0, "mode_b": 3, "ext_mode": 0, "weight_a": 1.0, "weight_b": 0.0, "wind": true,
		"wind_weight": 1.0, "flags": 0, "weapon": true, "el_limits": [-0.25, 0.25], "az_limits": [-0.5, 0.5], "links": [],
		"colliders": []}


## The stage's springs (stage-geometry.md 3.2 "Springs"): the stream's [15] steps the array through its three buffers, [17] stores
## the parent, [11] runs the fighters' solver on it: a chain of two hangs from element 2.  Regression: neither tuple was
## exported, 0102's sails and the hanging nodes of eight more stages were not drawn.
func _springs() -> void:
	var bufs := [STORE, STORE + 0xc0, STORE + 0x180]
	var x := extras([[15, 0], [1], [3, MAT], [17, PP, 2], [11, 0]], [], [0, 0, 0], [], Transform3D(Basis.IDENTITY, Vector3(0, 10, 0)))
	x["arrays"] = {str(PP): STORE}
	for b in bufs:
		for i in 2:
			x.mats[str(b + 0x40 * i)] = range(16).map(func(_k: int) -> float: return 0.0)
		x.mats[str(b + 0x80)] = rows(Transform3D(Basis.IDENTITY, Vector3(0, 10, 0)))
	x["springs"] = [{"array": PP, "buffers": bufs, "count": 3, "c1": 1.0, "springs": [spring(0, 2, [1, 0, 0]), spring(1, 0, [1, 0, 0])],
		"colliders": []}]
	var a := StageAnim.new(x)
	var at := func(b: int, i: int) -> Transform3D: return a.mem[bufs[b] + 0x40 * i]
	check(at.call(0, 0).origin.is_equal_approx(Vector3(1, 10, 0)) and at.call(0, 1).origin.is_equal_approx(Vector3(2, 10, 0)),
			"the load stands the chain at its rest (%s, %s)" % [at.call(0, 0).origin, at.call(0, 1).origin])
	a.step(DT, Transform3D.IDENTITY)
	check(int(a.arrays[PP]) == bufs[1] and at.call(1, 1).origin.y < 10.0 and at.call(0, 1).origin.y == 10.0,
			"a frame goes to the next buffer and the chain sinks there (%s)" % at.call(1, 1).origin)
	a.step(0.0, Transform3D.IDENTITY)
	check(int(a.arrays[PP]) == bufs[1], "a stopped clock keeps the array and the springs")
	for f in 600:
		a.step(DT, Transform3D.IDENTITY)
	var cur := bufs.find(int(a.arrays[PP]))
	var tip: Vector3 = at.call(cur, 1) * Vector3.RIGHT
	check(cur == 601 % 3 and tip.distance_to(Vector3(1, 8, 0)) < 0.05, "it comes to hang below its anchor (%s)" % tip)
	a.wind = Vector3(0, 0, 0.005)
	for f in 600:
		a.step(DT, Transform3D.IDENTITY)
	tip = at.call(bufs.find(int(a.arrays[PP])), 1) * Vector3.RIGHT
	check(tip.z > 0.2 and tip.y > 8.0, "the wind swings it (%s)" % tip)
	# no centrifugal term (FUN_001d0958 clears it): a turning parent moves the chain as one whose matrix of the frame before is
	# unknown does, and an element in a fighter's weapon slots keeps its scale
	var sim: SwingSystem = a.springs[0].sim
	check(sim.stage and not sim._cf_on, "the solver's stage pass")
	var mats := range(23).map(func(i: int) -> Transform3D: return Transform3D(Basis.IDENTITY if i != 22 else Basis.from_scale(Vector3(2, 2, 2)),
			Vector3(0, 10, 0)))
	var low := SwingSystem.new({"c1": 1.0, "springs": [spring(0, 22, [1, 0, 0])]})
	low.stage = true
	low.step(mats, Vector3.ZERO, StageAnim.SPRING_FLOOR)
	check((mats[0] as Transform3D).origin.is_equal_approx(Vector3(2, 10, 0)), "element 22's scale stays (%s)" % mats[0].origin)


## One pass of a state's stage springs (`path`: the extract, its stage_nodes): every spring starts at the picture's frame's matrix
## and the velocity from the frame before it, and in the state's wind its tip must land where the state's newest array has it.
func _spring_state(path: String) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var nodes: Dictionary = data.get("stage_nodes", {})
	var glb := "res://assets/stage_%04d.glb" % int(nodes.get("slot", -1))
	if (nodes.get("previous", {}) as Dictionary).is_empty() or not ResourceLoader.exists(glb):
		check(false, "%s: no stage springs in the state, or no %s" % [path.get_file(), glb])
		return
	var root := (load(glb) as PackedScene).instantiate()
	var stage: Node = root if root.name == "stage" else root.find_child("stage", true, false)
	var a := StageAnim.new(stage.get_meta("extras").sc3_stage_anim)
	root.free()
	for lo in nodes.mem:
		var f := Marshalls.base64_to_raw(nodes.mem[lo]).to_float32_array()
		for k in f.size() / 16:
			a.mem[int(lo) + 0x40 * k] = StageAnim.engine_matrix(Array(f.slice(16 * k, 16 * k + 16)))
	for sp: Dictionary in a.springs:
		var n: int = (sp.buffers as Array).size()
		var now := (sp.buffers as Array).map(func(b: Variant) -> int: return int(b)).find(int(nodes.arrays[str(sp.array)]))
		var tip := func(s: SwingSystem.Spring, back: int) -> Vector3:
			return (a.mem[int(sp.buffers[posmod(now - back, n)]) + 0x40 * s.bone] as Transform3D) * Vector3(s.length, 0, 0)
		var sim: SwingSystem = sp.sim
		var game := []
		var moved := 0.0
		for s: SwingSystem.Spring in sim.springs:
			game.append(tip.call(s, 0))
			s.P = tip.call(s, 1)
			s.N = s.P
			s.V = s.P - tip.call(s, 2)
			s.state_step = 1
			s.state_commit = 1
			moved = maxf(moved, s.P.distance_to(game.back()))
		a.arrays[sp.array] = int(sp.buffers[now])
		a.wind = Vector3(nodes.wind[0], nodes.wind[1], nodes.wind[2])
		a._run_springs(sp)
		var worst := 0.0
		for i in sim.springs.size():
			worst = maxf(worst, (tip.call(sim.springs[i], 0) as Vector3).distance_to(game[i]))
		print("%s: %d springs, the farthest moved %.4f m, the worst tip %.6f m off" % [path.get_file(), sim.springs.size(), moved, worst])
		check(moved > 0.0 and worst < SPRING_TOL, "%s: the state's own pass" % path.get_file())


## Regression (2026-12-21): a skinned node's mesh is rebuilt on its instance every frame, and MeshInstance3D cuts its surface
## overrides to the surfaces the mesh has as each one comes back, so from the second frame on every surface but the first lost
## the lit material (StageShade; 0488's banner poles, 0660's sword).  The overrides are the instance's own: one changed between
## two frames stays changed, a surface without one keeps none.
func _skinned_overrides() -> void:
	var x := extras([], [], [0, 0, 0], [])
	var tri := PackedFloat32Array([1, 0, 0, 0, 1, 1, 0, 0, 1, 0, 1, 0])           # three vertices, one influence each
	var surface := {"counts": Marshalls.raw_to_base64(PackedByteArray([1, 1, 1])), "slots": Marshalls.raw_to_base64(PackedByteArray([0, 0, 0])),
		"infl": Marshalls.raw_to_base64(tri.to_byte_array()), "uv": Marshalls.raw_to_base64(PackedFloat32Array([0, 0, 1, 0, 0, 1]).to_byte_array()),
		"col": Marshalls.raw_to_base64(PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]).to_byte_array()),
		"uv2": Marshalls.raw_to_base64(PackedFloat32Array([4, 1, 4, 1, 4, 1]).to_byte_array()),
		"tris": Marshalls.raw_to_base64(PackedInt32Array([0, 1, 2]).to_byte_array())}
	x.nodes[0]["skin"] = {"array": PP, "palette": [0], "surfaces": [surface, surface, surface, surface]}
	var mi := MeshInstance3D.new()
	mi.name = x.nodes[0].name
	var file := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	for s in 4:
		file.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		file.surface_set_material(s, StandardMaterial3D.new())
	mi.mesh = file
	var root := Node3D.new()
	root.add_child(mi)
	var a := StageAnim.new(x)
	a.bind(root)
	var lit: Array = [ShaderMaterial.new(), ShaderMaterial.new(), null, ShaderMaterial.new()]
	for s in 4:
		mi.set_surface_override_material(s, lit[s])
	var wears := func() -> bool: return mi.get_surface_override_material_count() == 4 and range(4).all(
			func(s: int) -> bool: return mi.get_surface_override_material(s) == lit[s])
	for f in 3:
		a.apply()
		check(mi.mesh != file and mi.mesh.get_surface_count() == 4 and wears.call(),
				"frame %d: the rebuilt skinned mesh keeps its instance's overrides" % (f + 1))
		check(mi.mesh.surface_get_arrays(3)[Mesh.ARRAY_TEX_UV2] == PackedVector2Array([Vector2(4, 1), Vector2(4, 1), Vector2(4, 1)]),
				"the light state and the culling flag of its draws ride on it")
	lit[1] = ShaderMaterial.new()
	lit[3] = null
	mi.set_surface_override_material(1, lit[1])
	mi.set_surface_override_material(3, null)
	a.apply()
	check(wears.call(), "an override changed between two frames stays changed")
	a.rest()
	check(mi.mesh == file and wears.call(), "rest(): the imported mesh back under the same overrides")
	root.free()


## A skinned node none of whose vertices can be in the view is hidden and keeps its last mesh; it comes back with the first frame
## that can show it, on that frame's vertices.  Without a frustum every one is built.
func _unseen_skins() -> void:
	var x := extras([], [], [0, 0, 0], [])
	x.nodes[0]["skin"] = {"array": PP, "palette": [0, 1], "surfaces": [_two_bones()]}
	var mi := MeshInstance3D.new()
	mi.name = x.nodes[0].name
	var file := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	file.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	file.surface_set_material(0, StandardMaterial3D.new())
	mi.mesh = file
	var root := Node3D.new()
	root.add_child(mi)
	var a := StageAnim.new(x)
	a.bind(root)
	var cur := int(a.arrays.get(PP, 0))
	var put := func(left: Vector3, right: Vector3) -> void:
		a.mem[cur] = Transform3D(Basis.IDENTITY, left)
		a.mem[cur + 0x40] = Transform3D(Basis.IDENTITY, right)
	var first := func() -> Vector3: return mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX][0]
	put.call(Vector3(50, 0, 0), Vector3(50, 0, 0))
	a.apply()
	check(mi.visible and first.call() == Vector3(50, 0, 0), "no frustum: every skinned node built")
	# the half space x < 10 seen: the plane's normal points out of the view
	a.frustum = [Plane(Vector3(0, 0, 1), 100.0), Plane(Vector3(1, 0, 0), 10.0)]
	put.call(Vector3(60, 0, 0), Vector3(60, 0, 0))
	a.apply()
	check(not mi.visible and first.call() == Vector3(50, 0, 0), "out of the view: hidden, not rebuilt")
	put.call(Vector3(60, 0, 0), Vector3(-60, 0, 0))
	check(not a.skin_unseen(0), "a bone on either side of the plane: its middle may show")
	put.call(Vector3(12, 0, 0), Vector3(12, 0, 0))
	check(not a.skin_unseen(0), "the vertices' reach from their bones counts (%s)" % a.nodes[0].skin.reach)
	a.apply()
	check(mi.visible and first.call() == Vector3(12, 0, 0), "back in the view with its own frame's vertices")
	root.free()


## Three vertices: one on bone 0, one on bone 1, 3 m off it, one half on each.
static func _two_bones() -> Dictionary:
	var infl := PackedFloat32Array([1, 0, 0, 0, 1, -3, 0, 0, 0.5, 0, 0.5, 0, 0.5, 0, 0.5, 0])
	return {"counts": Marshalls.raw_to_base64(PackedByteArray([1, 1, 2])), "slots": Marshalls.raw_to_base64(PackedByteArray([0, 1, 0, 1])),
		"infl": Marshalls.raw_to_base64(infl.to_byte_array()), "uv": Marshalls.raw_to_base64(PackedFloat32Array([0, 0, 1, 0, 0, 1]).to_byte_array()),
		"col": Marshalls.raw_to_base64(PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]).to_byte_array()),
		"uv2": Marshalls.raw_to_base64(PackedFloat32Array([4, 1, 4, 1, 4, 1]).to_byte_array()),
		"tris": Marshalls.raw_to_base64(PackedInt32Array([0, 1, 2]).to_byte_array())}


## `apply` leaves a node alone that stands where it put it, moves one that moved, and writes them all again after `rest`.
func _written_once() -> void:
	var x := extras([], [], [0, 0, 0], [])
	var mi := MeshInstance3D.new()
	mi.name = x.nodes[0].name
	var root := Node3D.new()
	root.add_child(mi)
	var a := StageAnim.new(x)
	a.bind(root)
	var at := int(a.nodes[0].world)
	a.world[at] = Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))
	a.apply()
	check(mi.transform == a.node_transform(0), "placed")
	mi.position.x = 7.0                                    # another's write stays while the node stands still
	a.apply()
	check(mi.position.x == 7.0, "not written twice")
	a.world[at] = Transform3D(Basis.IDENTITY, Vector3(1, 2, 4))
	a.apply()
	check(mi.transform == a.node_transform(0), "a node that moved is placed again")
	a.rest()
	check(mi.transform == Transform3D.IDENTITY, "at rest")
	a.apply()
	check(mi.transform == a.node_transform(0), "and placed again after it, though it did not move")
	root.free()


## A section-2 node's triangles (0564's ropes) draw in the effects' ordering table's order for the frame's camera (TableSort);
## another node's in the strips'.  With the glb's turn of the triangles.
func _table_order() -> void:
	var infl := PackedFloat32Array()
	for z in [0.0, 1.0, -1.0]:
		infl.append_array([1, 0, 0, z, 1, 1, 0, z, 1, 0, 1, z])
	var nine := PackedByteArray()
	nine.resize(9)
	var ones := nine.duplicate()
	ones.fill(1)
	var zeros := PackedFloat32Array()
	zeros.resize(36)
	for section in [1, 2]:
		var x := extras([], [], [0, 0, 0], [])
		x.nodes[0]["section"] = section
		x.nodes[0]["skin"] = {"array": PP, "palette": [0], "surfaces": [{"counts": Marshalls.raw_to_base64(ones),
			"slots": Marshalls.raw_to_base64(nine), "infl": Marshalls.raw_to_base64(infl.to_byte_array()),
			"uv": Marshalls.raw_to_base64(zeros.to_byte_array()), "col": Marshalls.raw_to_base64(zeros.to_byte_array()),
			"uv2": Marshalls.raw_to_base64(zeros.to_byte_array()),
			"tris": Marshalls.raw_to_base64(PackedInt32Array(range(9)).to_byte_array())}]}
		var mi := MeshInstance3D.new()
		mi.name = x.nodes[0].name
		var file := ArrayMesh.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		file.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mi.mesh = file
		var root := Node3D.new()
		root.add_child(mi)
		var a := StageAnim.new(x)
		a.bind(root)
		var strips := PackedInt32Array([2, 1, 0, 5, 4, 3, 8, 7, 6])
		for view in [[Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)), PackedInt32Array([8, 7, 6, 2, 1, 0, 5, 4, 3])],
				[Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -5)), PackedInt32Array([5, 4, 3, 2, 1, 0, 8, 7, 6])]]:
			a.step(1.0 / 59.94, view[0])
			a.apply()
			var got: PackedInt32Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
			check(got == (view[1] if section == 2 else strips), "section %d from %s: %s" % [section, view[0].origin, got])
		root.free()


## Op 0xc0 turns the node's z axis to the camera; (0x11) stores the current matrix into element 1 of the array at PP, (0xc)
## loads it back through the array's current-element pointer.
func _billboard_and_store() -> void:
	var stream := [[1], [3, MAT], [19, 0, 0], [17, PP, 1], [4], [12, PP, 1], [10, WEIGHT], [6, WORLD]]
	var x := extras(stream, [], [0, 0, 0], [[[0xc0, 0, 0, 0]]], Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)))
	x["arrays"] = {str(PP): STORE}
	var a := StageAnim.new(x)
	a.step(DT, Transform3D(Basis.IDENTITY, Vector3(3, 0, 0)))
	var w: Transform3D = a.world[WORLD]
	check(w.basis.z.distance_to(Vector3(1, 0, 0)) < TOL and w.basis.y.distance_to(Vector3.UP) < TOL,
		"billboard faces the camera, stored and reloaded: %s" % w)


## FUN_00104960: a negative weight is drawn (as |w|) in section 0 of the draw stream and skipped in the others; the weight
## words of the gimmick objects start from their round-start values (a4_parse.round_weights), not from the file.
func _sections_and_round_weights() -> void:
	var x := extras(NODE, [], [0, 0, 0], [[[3, 1, 0, 0, WORD]]])      # weight := min(2.0, *WORD); negative stays negative
	x["consts"] = {str(WORD): [-0.25]}
	var a := StageAnim.new(x)
	a.step(DT, Transform3D.IDENTITY)
	check(a.node_weight(0) == -0.25 and a.node_drawn(0), "negative weight in section 0: drawn (%f)" % a.node_weight(0))
	x.nodes[0]["section"] = 1
	a = StageAnim.new(x)
	a.step(DT, Transform3D.IDENTITY)
	check(not a.node_drawn(0), "negative weight in section 1 (the blended layers): skipped")
	x.nodes[0]["section"] = 0
	x["round_weights"] = {str(WORD): 0.0}
	a = StageAnim.new(x)
	a.step(DT, Transform3D.IDENTITY)
	check(a.node_weight(0) == 0.0 and not a.node_drawn(0), "the round-start weight word 0 hides the debris node")
	check(x.consts[str(WORD)][0] == -0.25, "the extras keep the file value")


## An unknown record disables itself and ends the frame's evaluation (FUN_00105ae0 default case).
func _unknown_record() -> void:
	var a := StageAnim.new(extras([[18, 0]], [rec(0x20, 0x10), rec(6, 0x20, 0, 0, 0, {4: 0.0, 8: 0.0})], [1, 0, 0], []))
	a.step(DT, Transform3D.IDENTITY)
	check(a.anims[0].rec[0] == 0 and a.warnings == 1 and a.ch_f[0] == 0.0, "unknown record disabled, the rest skipped")


func _real_stages() -> void:
	var found := 0
	for name in ["stage_0102", "stage_0000", "stage_0014", "stage_0040", "stage_0074", "stage_0428", "stage_0564", "stage_0606"]:
		var path := "res://assets/%s.glb" % name
		if not FileAccess.file_exists(path):
			continue
		found += 1
		var scene := (load(path) as PackedScene).instantiate()
		var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
		var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_anim", {})
		# without the programs the stream reproduces the rest matrices the export baked the nodes at
		var still := StageAnim.new(ex)
		for i in still.programs.size():
			still.programs[i] = []
		var players := still.players.duplicate()          # the clip players move their arrays: off as well
		still.players.clear()
		still.flock.clear()                              # and the animals
		still.step(0.0, Transform3D.IDENTITY)
		var off := 0
		for i in still.nodes.size():
			if not near_t(still.node_transform(i), Transform3D.IDENTITY, 1e-3):
				off += 1
		check(off == 0, "%s: %d of %d nodes off their rest matrix" % [name, off, still.nodes.size()])
		var a := StageAnim.new(ex, 1)
		var cam := Transform3D.IDENTITY.looking_at(Vector3(-1.7, 1, 0) - Vector3(-1.7, 1.5, 3.4), Vector3.UP)
		cam.origin = Vector3(-1.7, 1.5, 3.4)
		var moved := 0
		var hidden := 0
		for f in 120:
			a.step(DT, cam, [], [Vector3(-1.7, 1, 0), Vector3(1.7, 1, 0)])
		for i in a.nodes.size():
			if not near_t(a.node_transform(i), Transform3D.IDENTITY, 1e-3):
				moved += 1
			if a.node_weight(i) == 0.0:
				hidden += 1
		print("%s: %d nodes, %d moved, %d hidden after 2 s, %d warnings" % [name, a.nodes.size(), moved, hidden, a.warnings])
		check(a.warnings == 0, "%s: no unknown records or program ops" % name)
		if name == "stage_0102":
			check(moved > 0, "0102: the ships rock")
		var skinned := 0
		var skin_off := 0.0
		var file_pose := ex.duplicate()
		file_pose.erase("launchers")                         # they zero their idle arrows at load (FUN_0015fde0)
		var bound := StageAnim.new(file_pose)
		bound.bind(root)
		for i in bound.nodes.size():
			if bound.nodes[i].skin != null and not (bound.nodes[i].skin.parts as Array).is_empty():
				skinned += 1
				# the imported mesh (baked at the file pose) and the skinned vertices cover the same points
				var pos := bound.skin_positions(i)
				var src: Mesh = bound.nodes[i].skin.parts[0].src          # not split here: the node's own mesh holds them all
				for sf in pos.size():
					var a_box := AABB((pos[sf] as PackedVector3Array)[0], Vector3.ZERO)
					for p in pos[sf]:
						a_box = a_box.expand(p)
					var b_box := src.surface_get_arrays(sf)[Mesh.ARRAY_VERTEX] as PackedVector3Array
					var bb := AABB(b_box[0], Vector3.ZERO)
					for p in b_box:
						bb = bb.expand(p)
					skin_off = maxf(skin_off, maxf(a_box.position.distance_to(bb.position), a_box.end.distance_to(bb.end)))
		if name in ["stage_0000", "stage_0014"]:
			_check_eagles(name, a, bound, skinned)
		if name == "stage_0074":
			# the mover's path words: 1 on its current path, 0 on the paths it has not reached (hiding the nodes they weigh)
			var on := 0
			var off_words := 0
			for p in a.movers[0].paths:
				for w in p.words:
					if a.consts.has(int(w)):
						if a.consts[int(w)][0] == 1.0:
							on += 1
						else:
							off_words += 1
			check(a.movers.size() == 1 and on > 0 and off_words > 0, "0074: the mover's path words (%d on, %d off)" % [on, off_words])
		if name == "stage_0102":
			check(skinned == 25, "0102: the fire arrows (type 6), the splash pieces (type 5) and the ten sails on the springs (%d)" % skinned)
		if name in ["stage_0102", "stage_0564"]:
			_check_unseen(name, bound)
		if name == "stage_0564":
			check(skinned == 6, "0564: the three sails on the springs and the three ropes of section 2 (%d)" % skinned)
		if skinned:
			print("%s: %d skinned nodes, bounds of the skinned vertices vs the imported mesh at the file pose: %.5f m" % [name, skinned, skin_off])
			check(skin_off < 1e-3, "%s: the skinned meshes match their baked pose (%f m)" % [name, skin_off])
		if name == "stage_0606":
			check(skinned == 2, "0606: the two curtains are skinned over their clip players")
			var sway := 0.0
			for i in a.nodes.size():
				if a.nodes[i].skin != null:
					var now: PackedVector3Array = a.skin_positions(i)[0]
					var then: PackedVector3Array = bound.skin_positions(i)[0]
					for v in now.size():
						sway = maxf(sway, now[v].distance_to(then[v]))
			check(sway > 0.01, "0606: the curtains sway after 2 s (%f m)" % sway)
		if name == "stage_0564":
			# the file's arrays hold frame 0 of the clips: sampling it reproduces them (export and runtime conventions)
			var worst := 0.0
			for pl in players:
				var before := {}
				for bone in pl.bones:
					before[int(bone[0])] = still.mem[int(pl.base) + 0x40 * int(bone[0])]
				still._sample(pl.clips[0], 0.0, int(pl.base), pl.bones)
				for k in before:
					var d: Transform3D = still.mem[int(pl.base) + 0x40 * k]
					worst = maxf(worst, (d.origin - (before[k] as Transform3D).origin).length())
			check(players.size() == 16 and worst < 2e-3, "0564: 16 players reproduce their file pose (%f m)" % worst)
			check(moved > 0, "0564: the clip players move their nodes")
		scene.free()
	if found == 0:
		print("real-stage tests skipped (run make import)")


## The eagles of 0000 (clip players of variant 2) / 0014 (variant 3): skinned over arrays whose element -1 rides a kind-3
## mover; after 2 s they have flown off their file pose (at the origin), on 0000 to their movers' paths.
## `skin_unseen` from cameras round the ring against the vertices themselves: it hides no node with a vertex in the view, and most
## of those without.
func _check_unseen(name: String, a: StageAnim) -> void:
	var skins := range(a.nodes.size()).filter(func(i: int) -> bool: return a.nodes[i].skin != null and not (a.nodes[i].skin.parts as Array).is_empty())
	var hidden := 0
	var unseen := 0
	var wrong := 0
	for n in 12:
		var eye := Vector3(sin(TAU * n / 12.0) * 5.0, 1.5, cos(TAU * n / 12.0) * 5.0)
		var view := Transform3D(Basis.looking_at(-eye), eye)
		a.frustum = []
		for side: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:      # half tangents 0.42 / 0.3
			var out := view.basis * Vector3(side.x, side.y, 0.42 if side.x != 0.0 else 0.3).normalized()
			a.frustum.append(Plane(out, eye))
		for i in skins:
			var pos := a.skin_positions(i)
			var out: bool = a.frustum.any(func(p: Plane) -> bool: return pos.all(func(ps: PackedVector3Array) -> bool:
				return Array(ps).all(func(v: Vector3) -> bool: return p.distance_to(v) > 0.0)))
			var hides := a.skin_unseen(i)
			unseen += int(out)
			hidden += int(hides)
			wrong += int(hides and not out)
	a.frustum = []
	print("%s: %d of %d skinned nodes unseen from 12 cameras, %d hidden" % [name, unseen, 12 * skins.size(), hidden])
	check(wrong == 0 and hidden > 0 and hidden > 0.1 * unseen, "%s: %d nodes hidden with a vertex in the view" % [name, wrong])


func _check_eagles(name: String, a: StageAnim, bound: StageAnim, skinned: int) -> void:
	var targets := []
	for mv in a.movers:
		targets.append((a.mem[int(mv.target)] as Transform3D).origin)
	var flown := 0
	var worst := 0.0
	for i in a.nodes.size():
		if a.nodes[i].skin == null:
			continue
		var now: PackedVector3Array = a.skin_positions(i)[0]
		var then: PackedVector3Array = bound.skin_positions(i)[0]
		var c := Vector3.ZERO
		var c0 := Vector3.ZERO
		for v in now.size():
			c += now[v] / now.size()
			c0 += then[v] / now.size()
		if c.distance_to(c0) > 1.0:
			flown += 1
		var d := INF
		for t in targets:
			d = minf(d, c.distance_to(t))
		worst = maxf(worst, d)
	check(skinned == 3 and flown == skinned, "%s: %d of %d eagles flew off their file pose" % [name, flown, skinned])
	if name == "stage_0000":
		check(worst < 3.0, "0000: every eagle flies at its mover (%f m)" % worst)


const MAX_STEPS := 3
const CAP_OFF_SHARE := 0.001
const MOTION_TORN_SHARE := 0.01


## Animation records equal up to float32 rounding (word by word: raw equality or a relative float difference).
static func _records_close(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != b.size():
		return false
	for o in range(0, a.size() - 3, 4):
		if a.decode_u32(o) != b.decode_u32(o):
			var x := a.decode_float(o)
			var y := b.decode_float(o)
			if not (absf(x - y) <= 1e-5 * maxf(1.0, absf(y))):
				return false
	return true


static func _floats(b: PackedByteArray) -> Array:
	var out := []
	for k in b.size() / 4:
		out.append(b.decode_float(4 * k))
	return out


## The engine camera of a captured frame as a Godot camera transform (looking along -z): position +0x30, view direction
## +0x40 of the render context, up = column 1 of the view matrix.
static func _capture_camera(ctx: PackedByteArray, view: PackedByteArray) -> Transform3D:
	var pos := Vector3(ctx.decode_float(0x30), ctx.decode_float(0x34), ctx.decode_float(0x38))
	var fwd := Vector3(ctx.decode_float(0x40), ctx.decode_float(0x44), ctx.decode_float(0x48)).normalized()
	var up := Vector3(view.decode_float(4), view.decode_float(0x14), view.decode_float(0x24))
	var x := up.cross(-fwd).normalized()
	return Transform3D(Basis(x, (-fwd).cross(x).normalized(), -fwd), pos)


## Camera, clip rows (when captured) and occluder targets of a captured frame.
static func _frame_inputs(b: Dictionary) -> Dictionary:
	var cam_raw := Marshalls.base64_to_raw(b.camera)
	var inp := {"camera": _capture_camera(Marshalls.base64_to_raw(b.ctx), cam_raw), "targets": []}
	for t in 4:
		if b.has("target%d" % t):
			var tb := Marshalls.base64_to_raw(b["target%d" % t])
			inp.targets.append(Vector3(tb.decode_float(0), tb.decode_float(4), tb.decode_float(8)))
	if b.has("clip"):
		var cl := _floats(Marshalls.base64_to_raw(b.clip))
		var cc := _floats(Marshalls.base64_to_raw(b.clip_c))
		inp["view"] = StageAnim.engine_matrix(_floats(cam_raw))
		inp["clip_rows"] = [Vector4(cl[0], cl[1], cl[2], cl[3]), Vector4(cl[4], cl[5], cl[6], cl[7]), Vector4(cl[8], cl[9], cl[10], cl[11])]
		inp["clip_c"] = Vector3(cc[0], cc[1], cc[2])
	return inp


static func _step_frame(a: StageAnim, dt: float, inp: Dictionary) -> void:
	if inp.has("view"):
		a.view = inp.view
		a.clip_rows = inp.clip_rows
		a.clip_c = inp.clip_c
	a.step(dt, inp.camera, [], inp.targets)


## The state a stage update changes, to run a frame pair again with other inputs.
static func _snapshot(a: StageAnim) -> Dictionary:
	return {"anims": a.anims.map(func(x): return (x.rec as PackedByteArray).duplicate()),
		"motions": a.motions.map(func(x): return (x.rec as PackedByteArray).duplicate()),
		"occ": a.occluders.map(func(o): return (o.v as PackedFloat32Array).duplicate()), "occ_values": a.occ_values.duplicate(),
		"mem": a.mem.duplicate(), "arrays": a.arrays.duplicate(), "world": a.world.duplicate(), "weights": a.weights.duplicate(),
		"rng": a.rng.copy()}


static func _restore(a: StageAnim, s: Dictionary) -> void:
	for i in a.anims.size():
		a.anims[i].rec = (s.anims[i] as PackedByteArray).duplicate()
	for i in a.motions.size():
		a.motions[i].rec = (s.motions[i] as PackedByteArray).duplicate()
	for i in a.occluders.size():
		a.occluders[i].v = (s.occ[i] as PackedFloat32Array).duplicate()
	a.occ_values = a.occluders[0].v if a.occluders.size() else (s.occ_values as PackedFloat32Array).duplicate()
	a.mem = s.mem.duplicate()
	a.arrays = s.arrays.duplicate()
	a.world = s.world.duplicate()
	a.weights = s.weights.duplicate()
	a.rng = (s.rng as GameRng).copy()


func _capture_tests(path: String, glb: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not FileAccess.file_exists(glb):
		check(false, "SC3_STAGE_GLB %s missing (stage slot %04d)" % [glb, int(cap.slot)])
		return
	var scene := (load(glb) as PackedScene).instantiate()
	var root: Node = scene if scene.name == "stage" else scene.find_child("stage", true, false)
	var ex: Dictionary = root.get_meta("extras", {}).get("sc3_stage_anim", {})
	scene.free()
	var frames: Array = cap.frames
	var stored := {}                          # matrix arrays the stream itself writes (0x11)
	for e in ex.stream:
		if int(e[0]) == 17:
			stored[int(e[1])] = true
	var lay: Dictionary = cap.layout
	var pairs := 0
	var worst_pos := 0.0
	var worst_rot := 0.0
	var bad_weights := 0
	var bad_nodes := {}
	var worst_motion := 0.0
	var occ_bad := {}
	var unsynced := 0
	var two_step_off := 0
	var results := 0
	var bad_results := 0
	var step_hist := {}
	var verbose := OS.get_environment("SC3_STAGE_VERBOSE") != ""     # per node: results off, first and last counter
	var node_log := {}
	var counter_log := {}                                          # per counter with results off: updates, dt, how many
	var motion_torn := 0
	for f in frames.size() - 1:
		if int(frames[f + 1].counter) != int(frames[f].counter) + 1 or int(frames[f + 1].base) != int(frames[f].base):
			continue
		var b0: Dictionary = frames[f].blocks
		var b1: Dictionary = frames[f + 1].blocks
		if b0.has("records") and b0.records == b1.records and not _outputs_changed(lay, b0, b1):
			continue                    # no node-stream update between the two counters (the stage ticks out of phase)
		var a := StageAnim.new(ex)
		a.players.clear()                   # the matrix arrays and weight words the gimmicks write are inputs of the capture
		a.movers.clear()
		a.launch_groups.clear()             # 0102's fire arrows and cannon splashes overwrote the captured arrays (node 58 / 125 / 126)
		a.waves.clear()
		a.bats.clear()
		a.marks.clear()
		a.flock.clear()
		if b0.has("records"):
			a.anims[0].rec = Marshalls.base64_to_raw(b0.records)
		for pp in lay.get("arrays", {}):           # matrix arrays: the stream's own (0x11) state of frame k, others' of frame k + 1
			var ba: Dictionary = b0 if stored.has(int(pp)) else b1
			var cur_el := Marshalls.base64_to_raw(ba["ap%s" % pp]).decode_u32(0) - int(frames[f].base)
			a.arrays[int(pp)] = cur_el
			var lo := int(lay.arrays[pp][0])
			var els := _floats(Marshalls.base64_to_raw(ba["ar%s" % pp]))
			for e in els.size() / 16:
				a.mem[lo + 0x40 * e] = StageAnim.engine_matrix(els.slice(16 * e, 16 * e + 16))
		for mi in a.motions.size():
			if b0.has("mrec%d" % mi):
				a.motions[mi].rec = Marshalls.base64_to_raw(b0["mrec%d" % mi])
				var pair := _floats(Marshalls.base64_to_raw(b0["pair%d" % mi]))
				a.mem[a.motions[mi].pair] = StageAnim.engine_matrix(pair.slice(0, 16))
				a.mem[a.motions[mi].pair + StageAnim.PAIR_INVERSE] = StageAnim.engine_matrix(pair.slice(16, 32))
		if b0.has("occ"):
			var v := PackedFloat32Array(_floats(Marshalls.base64_to_raw(b0.occ)))
			a.occluders[0].v = v
			a.occ_values = v
		var ents := Marshalls.base64_to_raw(b1.entries)
		for e in ents.size() / 8:
			if ents.decode_u32(8 * e) == int(frames[f + 1].base):
				a.flags = ents[8 * e + 7]
		var ctx := Marshalls.base64_to_raw(b1.ctx)
		# matrices / constants other engine systems write (inputs like the camera); EXT_FRAME 0 = the values of frame k
		var bx: Dictionary = b0 if EXT_FRAME == 0 else b1
		for xa in lay.get("ext_mats", []):
			if bx.has("xm%d" % int(xa)):
				a.mem[int(xa)] = StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(bx["xm%d" % int(xa)])))
		for xa in lay.get("ext_consts", {}):
			if bx.has("xc%s" % xa):
				a.consts[int(xa)] = _floats(Marshalls.base64_to_raw(bx["xc%s" % xa]))
		# the stage ticks out of phase with the P1 counter: 1 or 2 node-stream updates lie between two counters; step until the
		# port's records match the game's (its records carry every timer).  Of two updates the first takes frame k's camera,
		# clip rows and targets (0428: 10 results off against 11 with frame k + 1's).
		var want := Marshalls.base64_to_raw(b1.records) if b1.has("records") else PackedByteArray()
		var dt := ctx.decode_float(0x2c)
		var in1 := _frame_inputs(b1)
		var snap := _snapshot(a)
		_step_frame(a, dt, in1)
		var steps := 1
		if not want.is_empty() and not _records_close(a.anims[0].rec, want):
			_restore(a, snap)
			_step_frame(a, dt, _frame_inputs(b0))
			_step_frame(a, dt, in1)
			steps = 2
			while not _records_close(a.anims[0].rec, want) and steps < MAX_STEPS:
				_step_frame(a, dt, in1)
				steps += 1
		if not want.is_empty() and not _records_close(a.anims[0].rec, want):
			unsynced += 1
			continue
		# the instance motion is its own task (priority -0x7d00): a sample read between its update and the node streams' holds
		# a motion one step ahead of / behind the streams (0102 counters 480 / 481: 2 steps then 0), so the nodes on its pair
		# cannot match; such pairs count apart
		var torn := false
		for mi in a.motions.size():
			if b1.has("mrec%d" % mi) and not _records_close(a.motions[mi].rec, Marshalls.base64_to_raw(b1["mrec%d" % mi])):
				torn = true
		if torn:
			motion_torn += 1
			continue
		step_hist[steps] = step_hist.get(steps, 0) + 1
		pairs += 1
		if b1.has("occ"):
			var g_occ := _floats(Marshalls.base64_to_raw(b1.occ))
			for qi in g_occ.size():
				if absf(g_occ[qi] - a.occ_values[qi]) > CAP_WEIGHT and not occ_bad.has(qi) and steps == 1:
					occ_bad[qi] = "counter %d quad %d (flags %d): game %.4f port %.4f" % [int(frames[f + 1].counter), qi,
						a.occluders[0].flags[qi], g_occ[qi], a.occ_values[qi]]
		for mi in a.motions.size():
			if b1.has("pair%d" % mi):
				var game_m := StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(b1["pair%d" % mi])).slice(0, 16))
				var port_m: Transform3D = a.mem[a.motions[mi].pair]
				worst_motion = maxf(worst_motion, maxf(game_m.origin.distance_to(port_m.origin),
					(game_m.basis.x - port_m.basis.x).length() + (game_m.basis.y - port_m.basis.y).length()))
		for n in lay.nodes:
			var i := int(n.index)
			var game := StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(b1["w%d" % i])))
			var port: Transform3D = a.world.get(int(n.world), Transform3D.IDENTITY)
			var dp := game.origin.distance_to(port.origin)
			var dr := maxf(maxf((game.basis.x - port.basis.x).length(), (game.basis.y - port.basis.y).length()),
				(game.basis.z - port.basis.z).length())
			var gw := Marshalls.base64_to_raw(b1["k%d" % i]).decode_float(0)
			var pw: float = a.weights.get(int(n.weight), 1.0)
			var scale := maxf(1.0, maxf(game.basis.x.length(), maxf(game.basis.y.length(), game.basis.z.length())))
			dr /= scale
			var pos_tol := CAP_POS + CAP_REL * game.origin.length()
			worst_pos = maxf(worst_pos, dp / pos_tol * CAP_POS)
			worst_rot = maxf(worst_rot, dr)
			if absf(gw - pw) > CAP_WEIGHT:
				bad_weights += 1
			var err := maxf(dp / pos_tol, maxf(dr / CAP_ROT, absf(gw - pw) / CAP_WEIGHT))
			results += 1
			if err > 1.0 and steps > 1:
				two_step_off += 1
			if err > 1.0:
				bad_results += 1
			if err > 1.0 and err > bad_nodes.get(i, [0.0])[0]:
				bad_nodes[i] = [err, "counter %d node %d: game w %.4f port %.4f, d pos %.5f (at %.0f m), d rot %.5f" % [
					int(frames[f + 1].counter), i, gw, pw, dp, game.origin.length(), dr]]
			if err > 1.0 and verbose:
				var v: Array = node_log.get_or_add(i, [0, int(frames[f + 1].counter), 0])
				v[0] += 1
				v[2] = int(frames[f + 1].counter)
				counter_log["%d: %d updates, dt %.6f" % [int(frames[f + 1].counter), steps, dt]] = \
						counter_log.get("%d: %d updates, dt %.6f" % [int(frames[f + 1].counter), steps, dt], 0) + 1
	print("stage %04d: %d frame pairs, %d nodes; worst position %.6f m (relative), rotation %.6f; %d weight mismatches, %d nodes off; instance motion %.6f" % [
		int(cap.slot), pairs, lay.nodes.size(), worst_pos, worst_rot, bad_weights, bad_nodes.size(), worst_motion])
	print("  updates per counter step %s, %d pairs whose records the port does not reach; %d node results off after two updates" % [
		step_hist, unsynced, two_step_off])
	check(unsynced == 0, "the port reproduces the game's animation records")
	print("  %d pairs read between the instance motion's update and the node streams'" % motion_torn)
	check(motion_torn <= pairs * MOTION_TORN_SHARE, "the instance motion steps with the node streams (%d pairs apart)" % motion_torn)
	print("  occluder quads off: %d" % occ_bad.size())
	for qi in occ_bad:
		print("  ", occ_bad[qi])
	var worst := bad_nodes.keys()
	worst.sort_custom(func(x, y): return bad_nodes[x][0] > bad_nodes[y][0])
	for i in worst.slice(0, 12):
		print("  ", bad_nodes[i][1])
	check(pairs > 0, "the capture holds consecutive frames")
	# a few results in a frame whose camera the game used out of phase (screen-test quads at the clip boundary) are tolerated
	print("  %d of %d node results off" % [bad_results, results])
	for c in counter_log:
		print("  counter %s: %d results off" % [c, counter_log[c]])
	for i in node_log:
		print("  node %d (section %d): %d results off, counters %d..%d" % [i, int(lay.nodes.filter(func(n): return int(n.index) == i)[0].get("section", -1)) if lay.nodes.any(func(n): return int(n.index) == i) else -1,
			node_log[i][0], node_log[i][1], node_log[i][2]])
	check(bad_results <= results * CAP_OFF_SHARE, "the nodes match the game (%d of %d results off)" % [bad_results, results])
	if not lay.get("movers", []).is_empty():
		_mover_capture(cap, ex)


## A node world matrix or weight differs between two frames (records without timers, 0270: they stay equal).
static func _outputs_changed(lay: Dictionary, b0: Dictionary, b1: Dictionary) -> bool:
	for n in lay.nodes:
		var i := int(n.index)
		if b0["w%d" % i] != b1["w%d" % i] or b0["k%d" % i] != b1["k%d" % i]:
			return true
	return false


## The kind-3 movers against the game (stage-geometry.md 3.1): from the registry entry of frame k (path, segment, loop count,
## t, previous position) the port steps until it reaches frame k + 1's entry (1 or 2 task updates lie between two counters)
## and its target matrix must equal the game's; the clip players of variant 2 / 3 must hold element -1 = T x V (x M^-1) with
## the game's mover matrix V (and instance motion) of that frame.
const MOVER_ENTRY := 0x30
const CAP_T := 1e-6


static func _mover_state(reg: PackedByteArray, i: int, base: int, paths: Array) -> Dictionary:
	var o := MOVER_ENTRY * i
	return {"path": paths.find(float(reg.decode_u32(o + 4) - base)), "seg": reg.decode_u16(o + 0xc), "loops": reg.decode_u16(o + 0xe),
		"t": reg.decode_float(o + 0x10), "prev": Vector3(reg.decode_float(o + 0x20), reg.decode_float(o + 0x24), reg.decode_float(o + 0x28))}


func _mover_capture(cap: Dictionary, ex: Dictionary) -> void:
	var lay: Dictionary = cap.layout
	var frames: Array = cap.frames
	var a := StageAnim.new(ex)
	var pairs := 0
	var unsynced := 0
	var worst_pos := 0.0
	var worst_rot := 0.0
	var worst_t := 0.0
	var steps_hist := {}
	var player_n := 0
	var player_worst := 0.0
	for f in frames.size() - 1:
		if int(frames[f + 1].counter) != int(frames[f].counter) + 1 or int(frames[f + 1].base) != int(frames[f].base):
			continue
		var b0: Dictionary = frames[f].blocks
		var b1: Dictionary = frames[f + 1].blocks
		if not b0.has("movers") or b0.movers == b1.movers:
			continue
		var base := int(frames[f].base)
		var r0 := Marshalls.base64_to_raw(b0.movers)
		var r1 := Marshalls.base64_to_raw(b1.movers)
		var fdt := Marshalls.base64_to_raw(b1.frame_dt).decode_float(0)
		for i in lay.movers.size():
			var mv: Dictionary = a.movers[i]
			var paths: Array = lay.movers[i].paths
			var s0 := _mover_state(r0, i, base, paths)
			var s1 := _mover_state(r1, i, base, paths)
			mv.path = s0.path
			mv.seg = s0.seg
			mv.loops = s0.loops
			mv.t = s0.t
			mv.prev = s0.prev
			a.mem[int(mv.target)] = StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(b0["mt%d" % i])).slice(0, 16))
			var steps := 0
			while steps < MAX_STEPS and not (mv.path == s1.path and mv.seg == s1.seg and absf(mv.t - s1.t) <= CAP_T):
				a._run_mover(mv, fdt)
				steps += 1
			if not (mv.path == s1.path and mv.seg == s1.seg and absf(mv.t - s1.t) <= CAP_T):
				unsynced += 1
				if unsynced <= 5:
					print("  mover %d counter %d: game path %d seg %d t %.7f, port path %d seg %d t %.7f" % [i,
						int(frames[f + 1].counter), s1.path, s1.seg, s1.t, mv.path, mv.seg, mv.t])
				continue
			steps_hist[steps] = steps_hist.get(steps, 0) + 1
			pairs += 1
			worst_t = maxf(worst_t, absf(mv.t - s1.t))
			var game := StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(b1["mt%d" % i])).slice(0, 16))
			var port: Transform3D = a.mem[int(mv.target)]
			worst_pos = maxf(worst_pos, game.origin.distance_to(port.origin) / maxf(1.0, game.origin.length()))
			worst_rot = maxf(worst_rot, maxf((game.basis.x - port.basis.x).length(), maxf((game.basis.y - port.basis.y).length(),
				(game.basis.z - port.basis.z).length())))
		# the clip players riding the movers: element -1 of the current buffer (arrays are read once: a torn read is possible)
		for pl in a.players:
			if pl.switched or not int(pl.variant) in [StageAnim.PLAYER_MOVER, StageAnim.PLAYER_BOTH] or not b1.has("ap%d" % int(pl.array)):
				continue
			var k := -1
			for i in lay.movers.size():
				if int(a.movers[i].id) == int(pl.mover):
					k = i
					break
			if k < 0:
				continue
			var v := StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(b1["mt%d" % k])).slice(0, 16))
			var want := StageAnim.chop_mul(v, pl.matrix)
			if int(pl.variant) == StageAnim.PLAYER_BOTH:
				if not b1.has("pair0"):
					continue
				want = StageAnim.chop_mul(StageAnim.engine_matrix(_floats(Marshalls.base64_to_raw(b1.pair0)).slice(16, 32)), want)
			var cur := Marshalls.base64_to_raw(b1["ap%d" % int(pl.array)]).decode_u32(0) - base
			var lo := int(lay.arrays[str(int(pl.array))][0])
			var els := _floats(Marshalls.base64_to_raw(b1["ar%d" % int(pl.array)]))
			var e := (cur - 0x40 - lo) / 0x40
			var got := StageAnim.engine_matrix(els.slice(16 * e, 16 * e + 16))
			player_n += 1
			player_worst = maxf(player_worst, got.origin.distance_to(want.origin) / maxf(1.0, want.origin.length()))
	print("stage %04d movers: %d mover steps compared (updates per counter %s), %d unsynced; worst t %.9f, position %.9f (relative), rotation %.9f; %d player elements -1, worst %.9f" % [
		int(cap.slot), pairs, steps_hist, unsynced, worst_t, worst_pos, worst_rot, player_n, player_worst])
	check(pairs > 0 and unsynced == 0, "the movers reach the game's registry state")
	check(worst_t == 0.0 and worst_pos == 0.0 and worst_rot == 0.0, "the mover t and matrices match the game bit for bit (rounding toward zero)")
	check(player_worst == 0.0, "the clip players riding the movers hold the game's element -1 bit for bit (%d)" % player_n)

