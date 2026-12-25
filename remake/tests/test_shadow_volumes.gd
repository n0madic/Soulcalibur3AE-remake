extends SceneTree
## Tests of remake/engine/shadow_volumes.gd (ShadowVolumes: the fighters' shadow volumes, B03 FUN_001fc448 / FUN_001fb3a8 /
## FUN_001fbd18 / FUN_001f9eb0 / FUN_001f9200, docs/05 3 "Shadows").
##
##   godot --headless --path remake --script res://tests/test_shadow_volumes.gd
##   SC3_SHADOW_STATES=<abs paths of tools/state_capture.py extract json files, comma-separated> godot --headless ... (the same)
##
## From the code: a string's scale and bone codes, a record's volume (sizes, offset, reach, the probe slots), the floors' lower
## pick, ChkLand's easing and copied entries, the colour mix, the meshes' outlines, a volume over a flat floor and ShadowPass's
## globals (`_pass`).  With
## assets/shadow_volumes.glb: Astaroth's and Tira's records.  With SC3_SHADOW_STATES (B03 save states, the extract's `shadow`
## block): every Sdw object of a state equals the port's build of its side field by field, and every drawn volume's matrix
## equals the port's `volume` on the state's matrix array (`ARRAY_AGE`), floors, shadow direction, evaluation and camera, its
## eased start and long axis taken back from the saved ones (the start's easing is checked on its own: never above the saved
## start).  `SC3_SHADOW_VERBOSE=1` prints every volume's difference on each of the three arrays.

const ARRAY_AGE := 0                      # the volumes of a saved state stand on each fighter's current array (+0xb94), not
                                          # the previous one its picture shows (render_state.gd)
const MATRIX_TOL := 2e-4                  # float32 against the port's float64 steps
const FIELD_TOL := 1e-6
const SLOTS := 256                         # a matrix array's slots (tools/state_capture.py)

var failures := 0
var verbose := OS.get_environment("SC3_SHADOW_VERBOSE") != ""


func _initialize() -> void:
	_rows()
	_make()
	_lower()
	_colour()
	_outline()
	_chk_land()
	_flat_floor()
	_whole()
	_step_back()
	_gs_drop()
	_owner()
	_mask_level()
	await _pass()
	if ShadowVolumes.tables().is_empty():
		print("SKIP: the tables (make import copies select/shadow_volumes.glb)")
	else:
		_tables()
		for p in OS.get_environment("SC3_SHADOW_STATES").split(",", false):
			_state(p)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _near(a: float, b: float, tol := FIELD_TOL) -> bool:
	return absf(a - b) <= tol * maxf(1.0, absf(b))


func _near3(a: Vector3, b: Vector3, tol := FIELD_TOL) -> bool:
	return _near(a.x, b.x, tol) and _near(a.y, b.y, tol) and _near(a.z, b.z, tol)


func _rows() -> void:
	# letter C: scale 1.5; a bone code of 0x40 or more moves 0xc0 away from 0 (0x57 -> 0x117, -0x57 -> -0x117)
	var r := ShadowVolumes.rows({c = 0x43, r = [[10, 20, 30, 2, -4, 0, 6, 0x57], [1, 1, 1, 0, 0, 0, 0, -0x57]]})
	check(r.size() == 2, "two rows")
	check(_near(r[0][0], 0.15) and _near(r[0][1], 0.3) and _near(r[0][2], 0.45) and _near(r[0][4], -0.06)
			and _near(r[0][6], 0.09), "sizes and offsets x 0.01 x 1.5 (%s)" % [r[0]])
	check(int(r[0][3]) == 2 and int(r[0][7]) == 0x117 and int(r[1][7]) == -0x117, "kind kept, bone codes moved (%s)" % [r[1]])


func _make() -> void:
	# bone byte 11 (slot 13): probe b 0xe (f70 0.25) and d 0xe (0.125, -0.5), no c; a box record with a negative x size
	var o := ShadowVolumes.make([-0.2, 0.1, 0.3, 0.0, 0.05, 0.0, 0.0, 13.0], 1)
	check(o.side == 1 and o.slot == 13 and o.kind == 0 and o.sign == 1 and not o.far and not o.weapon and not o.limb,
			"slot, kind, sign")
	check(_near3(o.size, Vector3(0.125, 0.0625, 0.1875)) and _near3(o.offset, Vector3(0.05 + 0.125 * 0.4, 0, 0)),
			"sizes x 0.625 (x made positive), offset x + 0.4 size x (%s %s)" % [o.size, o.offset])
	check(_near(o.reach, 0.75), "reach 4 x the largest size")
	check(o.ref_b == 0xe and o.ref_c == 0 and o.ref_d == 0xe and _near(o.f70, 0.25) and _near(o.f74, 0.125)
			and _near(o.f78, -0.5), "bone byte 11's probes")
	# bone byte 0 (slot 2): c and d on 0x12; a negative code subtracts; 0x117 is slot 0x17 far, a weapon slot
	o = ShadowVolumes.make([0.1, 0.1, 0.1, 2.0, 0, 0, 0, -2.0], 0)
	check(o.sign == -1 and o.slot == 2 and o.ref_b == 0 and o.ref_c == 0x12 and o.ref_d == 0x12 and _near(o.f70, 0.45)
			and _near(o.f74, 0.3) and _near(o.f78, -1.0), "bone byte 0, negative")
	o = ShadowVolumes.make([0.1, 0.1, 0.1, 1.0, 0, 0, 0, 0x117], 0)
	check(o.far and o.slot == 0x17 and o.weapon and o.ref_b == 0xe and _near(o.f70, 0.45), "a far weapon slot (bone byte 0x15)")
	check(ShadowVolumes.make([0.1, 0.1, 0.1, 0.0, 0, 0, 0, 0x14], 0).limb, "slot 0x14 a limb")
	check(ShadowVolumes.mesh_kind(2, true) == 3 and ShadowVolumes.mesh_kind(1, true) == 4 and ShadowVolumes.mesh_kind(2, false) == 2
			and ShadowVolumes.mesh_kind(7, false) == 0 and ShadowVolumes.mesh_kind(-1, false) == 0, "the meshes of the kinds")
	check(ShadowVolumes.remaps(10, 0x14) and ShadowVolumes.remaps(0x10, 3) and ShadowVolumes.remaps(1, 0x17)
			and not ShadowVolumes.remaps(1, 3) and not ShadowVolumes.remaps(0x13, 0x16) and not ShadowVolumes.remaps(-1, 0),
			"the modes 10 / 0x10 and the phase 0x17 take the finer ones")


func _lower() -> void:
	check(ShadowVolumes.lower(0.1, 0.3) == 0.1 and ShadowVolumes.lower(0.3, 0.1) == 0.1, "the lower floor")
	check(ShadowVolumes.lower(-4.0, 0.3) == 0.3 and ShadowVolumes.lower(0.3, -5.0) == 0.3, "not a floor at or below -4")


func _colour() -> void:
	var a := Vector4(0.4, 0.2, 0.0, 0.6)
	var b := Vector4(0.0, 0.2, 0.4, 0.2)
	check(ShadowVolumes.colour(a, b).is_equal_approx(a.lerp(b, 0.75)), "toward the fainter, 3 : 1 (video mode 1)")
	check(ShadowVolumes.colour(b, a).is_equal_approx(b.lerp(a, 0.25)), "the fainter keeps 3 / 4")
	check(ShadowVolumes.colour(a, b, 2).is_equal_approx(a) and ShadowVolumes.colour(a, b, 3).is_equal_approx(b), "the copies")
	check(ShadowVolumes.colour(a, b, 0, true).is_equal_approx(b), "a fighter below -1 takes the other's")
	check(ShadowVolumes.colour(a, Vector4(0, 0, 0, 0.001), 0, false, false, 2).is_equal_approx(a), "video mode 2: faint gives way")
	check(ShadowVolumes.colour(a, b, 0, false, false, 2).is_equal_approx(a.lerp(b, 0.25)), "video mode 2: toward the stronger")


func _outline() -> void:
	check(ShadowVolumes.outline(0).size() == 4, "the box's square")
	var o := ShadowVolumes.outline(2)                # r 0.7, 3 segments per end
	check(o.size() == 8 and o[0].is_equal_approx(Vector2(-0.3, 1)) and o[3].is_equal_approx(Vector2(-0.3, -1))
			and o[4].is_equal_approx(Vector2(0.3, -1)), "kind 2's stadium (%s)" % [o])
	check(_near(o[1].x, -0.3 - sin(TAU / 6.0) * 0.7, 1e-5), "the end's arc, sin first")
	for k in ShadowVolumes.MESHES.size():                # made once per kind (gs_dropped's every volume): the same points
		check(ShadowVolumes.outline(k) == ShadowVolumes._make_outline(k) and ShadowVolumes.outline(k) == ShadowVolumes.outline(k),
				"kind %d's outline, kept" % k)
	check(ShadowVolumes.inside(2, Vector3(0, 0.5, 0)) and ShadowVolumes.inside(2, Vector3(-0.9, 0.5, 0))
			and not ShadowVolumes.inside(2, Vector3(-0.9, 0.5, 0.9)) and not ShadowVolumes.inside(2, Vector3(0, 1.1, 0)),
			"inside the prism")


## ChkLand on slots standing at x = their slot number, 1 m up: the slots of the query mask (2, 4, 9, 13, 16, 17, 20, 21) probe
## the floor, the rest take the first's; then the copies and lower picks.
func _chk_land() -> void:
	var sv := ShadowVolumes.new()
	sv.res_ids[0] = 7
	sv.floors[0] = PackedFloat32Array()
	sv.floors[0].resize(ShadowVolumes.FLOORS)
	var env := {ground = 1.0, step = {9.0: 0.5}}     # slot 9 (entry 7) on a step (a lambda copies its locals: a dictionary)
	var slot := func(i: int) -> Transform3D: return Transform3D(Basis(), Vector3(i, 1.0, 0))
	var at := func(x: float, _z: float) -> float: return float(env.ground) + float(env.step.get(x, 0.0))
	sv.chk_land(0, slot, Vector4(0, -2, 0, 0), at)
	var fl: PackedFloat32Array = sv.floors[0]
	check(fl[0] == 1.0 and fl[7] == 1.5 and fl[3] == 1.0 and fl[21] == 1.5 and fl[29] == 1.0,
			"from 0 by more than 0.2: taken; entry 3 (no query) the first's, 21 entry 7's, 22 .. 29 the first's (%s)" % [fl])
	check(fl[6] == 1.0 and fl[5] == fl[2] and fl[9] == fl[2] and fl[12] == fl[0], "entry 6 the lower of 7 and 2, the copies")
	check(sv.dirs[0].is_equal_approx(Vector4(0, -1, 0, 1)), "the direction normalized, w 1 / -y")
	env.step = {9.0: -4.5}                           # entry 7 at -3.4, then at the floor's -5
	env.ground = 1.1                                 # a step of 0.1: eased 0.85 / 0.15
	sv.chk_land(0, slot, Vector4(0, -1, 0, 0), at)
	check(_near(sv.floors[0][0], 0.85 + 0.15 * 1.1, 1e-6), "eased (%f)" % sv.floors[0][0])
	check(sv.floors[0][6] == sv.floors[0][7] and sv.floors[0][7] < 0.0, "entry 6 the lower")
	env.step = {9.0: -9.0}
	sv.chk_land(0, slot, Vector4(0, -1, 0, 0), at)
	check(sv.floors[0][7] == ShadowVolumes.FLOOR_MIN and sv.floors[0][6] == sv.floors[0][2],
			"clamped at -5, not taken as the lower (%f %f)" % [sv.floors[0][7], sv.floors[0][6]])
	sv.floors[0][0] = 1.097                          # within 0.006: taken
	sv.chk_land(0, slot, Vector4(0, -1, 0, 0), at)
	check(_near(sv.floors[0][0], 1.1), "a small step taken")
	env.step = {}
	sv.floors[0][0] = 0.997
	sv.chk_land(0, slot, Vector4(0.5, -1, 0, 0), func(x: float, _z: float) -> float: return 1.0 if x == 2.375 else 0.0)
	check(sv.floors[0][0] == 1.0, "the probe moves along the direction by 0.75 of the slot's height")


## A box under a level slot 1 m over a flat floor, the light straight down, a far camera (no depth clip): the volume starts at
## the slot (its start eased from 0) and reaches the floor's margin.
func _flat_floor() -> void:
	var sv := ShadowVolumes.new()
	sv.floors[0] = PackedFloat32Array()
	sv.floors[0].resize(ShadowVolumes.FLOORS)
	var o := ShadowVolumes.make([0.2, 0.2, 0.2, 0.0, 0, 0, 0, 2.0], 0)
	sv.objs[0] = [o]
	var slot := func(_i: int) -> Transform3D: return Transform3D(Basis(), Vector3(0, 1, 0))
	var far := Vector4(0, 0, 0, 100.0)
	sv.volume(o, slot, -1.0, far, true)
	check(o.drawn, "drawn")
	var m := o.matrix
	check(m.basis.y.x == 0.0 and m.basis.y.z == 0.0 and m.basis.y.y < 0.0, "row 1 along the light (%s)" % [m.basis.y])
	check(m.origin.y <= 1.0 and m.origin.y + m.basis.y.y < 0.0, "from the slot down past the floor (%s)" % [m])
	sv.volume(o, func(_i: int) -> Transform3D: return Transform3D(Basis(), Vector3(0, -0.2, 0)), -1.0, far, true)
	check(not o.drawn, "a slot below its floor drops the volume")
	# regression: a collapsed slot (a hidden bone's zero rows) is not drawn and does not invert its singular basis
	var axis := o.row0
	sv.volume(o, func(_i: int) -> Transform3D: return Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO),
			Vector3(0, 1, 0)), -1.0, far, true)
	check(not o.drawn and o.row0 == axis, "a collapsed slot: not drawn, the axis kept")


## The camera's cuts of a volume (`volume`'s `depth`) and WHOLE, which leaves them out: with the light toward the camera the far end
## stops short of it, with the light away a volume whose slot stands at the camera is not drawn; both are whole under WHOLE.
func _whole() -> void:
	var sv := ShadowVolumes.new()
	sv.floors[0] = PackedFloat32Array()
	sv.floors[0].resize(ShadowVolumes.FLOORS)
	var slot := func(_i: int) -> Transform3D: return Transform3D(Basis(), Vector3(0, 1, 0))
	var made := func(e_view: float, depth: Vector4) -> ShadowVolumes.Sdw:
		var o := ShadowVolumes.make([0.2, 0.2, 0.2, 0.0, 0, 0, 0, 2.0], 0)
		sv.objs[0] = [o]
		sv.volume(o, slot, e_view, depth, true)
		return o
	var down := Vector4(0, 1, 0, 0.5)                # looking up from half a metre under the floor
	var cut: ShadowVolumes.Sdw = made.call(1.0, down)
	var whole: ShadowVolumes.Sdw = made.call(1.0, ShadowVolumes.WHOLE)
	check(cut.drawn and whole.drawn and cut.matrix.basis.y.length() < whole.matrix.basis.y.length() - 0.1,
			"the arcade's volume stops before the camera (%f m of %f)" % [cut.matrix.basis.y.length(), whole.matrix.basis.y.length()])
	check(whole.matrix.origin.y + whole.matrix.basis.y.y < 0.0, "the whole one passes the floor")
	var behind := Vector4(0, 0, 0, -3.0)             # every point 3 m behind the camera
	check(not (made.call(-1.0, behind) as ShadowVolumes.Sdw).drawn and (made.call(-1.0, ShadowVolumes.WHOLE) as ShadowVolumes.Sdw).drawn,
			"a slot behind the camera: hidden in the arcade, drawn whole")


## ShadowState.step_to takes a frame's step back from the eased values it ended with (regression: render_state.gd drew the
## picture's frame with one more step on the newest frame's eased values): two frames of a box under a slot that turns and
## sinks (its axis eased, its start averaged down, its fade stepped), then the newest frame's matrix from its saved values and
## the frame before's from the values the newest step started from.
func _step_back() -> void:
	var st := ShadowState.new()
	st.ev = PackedByteArray()
	st.ev.resize(ShadowState.VIEW_TERM + 0x60)       # the view term 0
	st.depth = Vector4(0, 0, 0, 100.0)               # a far camera: no depth clip
	st.sv.floors[0] = PackedFloat32Array()
	st.sv.floors[0].resize(ShadowVolumes.FLOORS)
	var o := ShadowVolumes.make([0.2, 0.2, 0.2, 0.0, 0, 0, 0, 2.0], 0)
	st.sv.objs[0] = [o]
	var frame_a := func(_i: int) -> Transform3D: return Transform3D(Basis(Vector3(0, 0, 1), 0.3), Vector3(0, 1.0, 0))
	var frame_b := func(_i: int) -> Transform3D: return Transform3D(Basis(Vector3(0, 0, 1), 0.6), Vector3(0.1, 0.8, 0))
	st.sv.volume(o, frame_a, 0.0, st.depth, true)
	var a := {matrix = o.matrix, s = o.s, row0 = o.row0, fade = o.fade}
	st.sv.volume(o, frame_b, 0.0, st.depth, true)
	check(o.s < (a.s as float) and o.row0 != a.row0 and o.fade != a.fade, "the start sinks, the axis and the fade step")
	var p := {g = {s = o.s, row0 = o.row0, fade = o.fade, flipped = o.flipped, side = 0, shown = true}, o = o}
	var newest := o.matrix
	var r := st.step_to(p, frame_b, ShadowState.saved(p))
	check(r.drawn and _mdiff(r.matrix, newest) < 1e-5, "the newest frame's matrix from its saved values")
	check(absf(float(r.pre.s) - float(a.s)) < 1e-5 and (r.pre.row0 as Vector3).is_equal_approx(a.row0)
			and is_equal_approx(r.pre.fade, a.fade), "the values its step started from: the frame before's %s / %s" % [r.pre, a])
	var before := st.step_to(p, frame_a, r.pre)
	check(before.drawn and _mdiff(before.matrix, a.matrix) < 1e-5, "the frame before's matrix %s / %s" % [before.matrix, a.matrix])
	# the same through volumes(age) on a state whose current array is frame b's and previous one frame a's
	st.data = {fighters = [{cur = ShadowState.ARRAYS[1], arrays = [ShadowState.ARRAYS[1], ShadowState.ARRAYS[0]],
			matrices = [_array_b64(frame_b.call(0)), _array_b64(frame_a.call(0))]}], fx_camera = _far_camera(200.0)}
	st.data.merge(_far_camera(100.0))
	check(st.depth_at(0) == Vector4(0, 0, 0, 200.0) and st.depth_at(1) == Vector4(0, 0, 0, 100.0),
			"the newest frame's camera is the effects', the picture's the state's")
	st.pairs = [p]
	var v0 := st.volumes(0)
	var v1 := st.volumes(1)
	check(v0.size() == 1 and _mdiff(v0[0].matrix, newest) < 1e-5, "volumes(0): the saved frame's volume")
	check(v1.size() == 1 and _mdiff(v1[0].matrix, a.matrix) < 1e-5, "volumes(1): the frame before's volume, not one more step")
	# a fighter whose body the game does not draw has no volumes, its weapon's stay
	p.g.weapon = false
	st.data.fighters[0].shown = [0, 1]
	check(not st.body_shown(p.g) and not st.step_to(p, frame_b, ShadowState.saved(p)).drawn, "a hidden body's volume is hidden")
	p.g.weapon = true
	check(st.body_shown(p.g), "the weapon goes by its own word")
	_step_back_far(st, frame_a, frame_b)


## The same step back for a far volume, whose start goes by the fade its step began with (regression: the fade before the step was
## not handed on, c_star_1's sword stood 0.06 m off).
func _step_back_far(st: ShadowState, frame_a: Callable, frame_b: Callable) -> void:
	var o := ShadowVolumes.make([0.2, 0.2, 0.2, 0.0, 0, 0, 0, 2.0], 0)
	o.far = true
	st.sv.objs[0] = [o]
	st.sv.volume(o, frame_a, 0.0, st.depth, true)
	st.sv.volume(o, frame_b, 0.0, st.depth, true)
	var p := {g = {s = o.s, row0 = o.row0, fade = o.fade, flipped = o.flipped, side = 0, shown = true, weapon = true},
			o = o}
	var newest := o.matrix
	check(o.fade == 0.75, "a far volume's fade after two steps (%f)" % o.fade)
	var r := st.step_to(p, frame_b, ShadowState.saved(p))
	check(r.drawn and _mdiff(r.matrix, newest) < 1e-5, "a far volume's matrix from its saved values, %f off" % _mdiff(r.matrix, newest))


## An extract's view / projection of a camera that gives every point the depth `w`.
func _far_camera(w: float) -> Dictionary:
	var proj := PackedFloat32Array()
	proj.resize(16)
	proj[15] = w
	return {view = Marshalls.raw_to_base64(PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]).to_byte_array()),
			proj = Marshalls.raw_to_base64(proj.to_byte_array())}


## FUN_001fabc0's drop: a camera at the origin looking down +z (the engine view = identity), the states' focal.
func _gs_drop() -> void:
	var view := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
	var fy := 634.15
	var box := func(at: Vector3) -> Transform3D: return Transform3D(Basis().scaled(Vector3(0.1, 0.1, 0.1)), at)
	check(not ShadowVolumes.gs_dropped(box.call(Vector3(0, 0, 3)), 0, view, fy), "a volume in front of the camera is drawn")
	check(ShadowVolumes.gs_dropped(box.call(Vector3(0, 0, 0.1)), 0, view, fy), "a vertex nearer than 0.08 drops it")
	check(ShadowVolumes.gs_dropped(box.call(Vector3(10, 0, 1)), 0, view, fy), "a vertex off the guard band drops it")
	check(not ShadowVolumes.gs_dropped(box.call(Vector3(2.5, 0, 1)), 0, view, fy), "off the frame but inside the band: drawn")
	check(ShadowVolumes.gs_kept([{matrix = box.call(Vector3(0, 0, 3)), kind = 0, sign = 1},
			{matrix = box.call(Vector3(0, 0, 0.1)), kind = 1, sign = 1}], view, fy).size() == 1, "gs_kept drops the near one")
	# the box around a volume spares its vertices' tests where it lies inside every bound: never where a vertex drops it
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var spared := 0
	var dropped := 0
	var wrong := 0
	for i in 4000:
		var turn := Basis(Quaternion(rng.randfn(), rng.randfn(), rng.randfn(), rng.randfn()).normalized())
		var m := Transform3D(turn.scaled(Vector3(rng.randf_range(0.01, 1.5), rng.randf_range(0.01, 3.0), rng.randf_range(0.01, 1.5))),
				Vector3(rng.randf_range(-8, 8), rng.randf_range(-8, 8), rng.randf_range(-0.5, 6)))
		var eye := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf(), rng.randf(), rng.randf()))
		var v := PackedFloat32Array()
		for r in 4:
			var row: Vector3 = [eye.basis.x, eye.basis.y, eye.basis.z, eye.origin][r]
			v.append_array([row.x, row.y, row.z, float(r == 3)])
		var kind := i % ShadowVolumes.MESHES.size()
		var out := _vertex_out(eye * m, kind, fy)
		var kept := ShadowVolumes.box_kept(m, v, fy * ShadowVolumes.PIXEL_ASPECT, fy)
		spared += int(kept)
		dropped += int(out)
		wrong += int(kept and out) + int(ShadowVolumes.gs_dropped(m, kind, v, fy) != out)
	check(wrong == 0 and spared > 300 and dropped > 300, "the box test and the vertices agree (%d spared, %d dropped, %d wrong)" % [
			spared, dropped, wrong])


## Whether a vertex of the volume drops it, `m` in the camera's space (gs_dropped's rule, written apart from it).
func _vertex_out(m: Transform3D, kind: int, fy: float) -> bool:
	for q in ShadowVolumes.outline(kind):
		for y in 2:
			var p := m * Vector3(q.x, y, q.y)
			if p.z < ShadowVolumes.NEAR_W:
				return true
			for g: float in [2048.0 - fy * ShadowVolumes.PIXEL_ASPECT * p.x / p.z, 2048.0 - fy * p.y / p.z]:
				if g <= -1.0 / 16.0 or g >= 4096.0:
					return true
	return false


## A subtracting volume goes with the volume made just before it (FUN_001fb3a8 +0xd8, FUN_001f9eb0): hidden, and none of its
## eased values stepped, while that one is not drawn or FUN_001fabc0 dropped it on the frame before.  Regression: Tira's ring
## alone darkened a patch of its own (level 15) once the camera came near her blade (states strong_001072_d10, 001388_d2).
func _owner() -> void:
	var sv := ShadowVolumes.new()
	var adds := [0.2, 0.2, 0.2, 0.0, 0, 0, 0, 4.0]
	var subs := [0.1, 0.1, 0.1, 0.0, 0, 0, 0, -4.0]
	sv.objs[0] = ShadowVolumes.volumes_of([subs, adds, subs, adds], 0)
	var o: Array = sv.objs[0]
	check(o[0].owner == null and o[1].owner == null and o[2].owner == o[1] and o[3].owner == null,
			"a subtracting volume is the one before's, an adding one nobody's")
	sv.floors[0] = PackedFloat32Array()
	sv.floors[0].resize(ShadowVolumes.FLOORS)
	var at := {z = 5.0}
	var slot := func(_i: int) -> Transform3D: return Transform3D(Basis(), Vector3(0, 1, at.z))
	var ground := func(_x: float, _z: float) -> float: return 0.0
	var view := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
	var frame := func(body: bool) -> Array:
		var vols := sv.step(0, slot, Vector4(0, -1, 0, 0), ground, 1.0, Vector4(0, 0, 1, 0), body)
		return [vols.size(), ShadowVolumes.gs_kept(vols, view, 634.15).size()]
	check(frame.call(true) == [4, 4], "all four drawn")
	at.z = 0.1                                       # the camera inside them: the adding ones are dropped as they are drawn
	check(frame.call(true) == [4, 0], "the frame they are dropped on still steps the ring")
	var s: float = o[2].s
	at.z = 5.0
	check(frame.call(true) == [3, 3] and not o[2].drawn and o[2].s == s, "the next one hides it, its start not stepped")
	check(frame.call(true) == [4, 4], "its owner drawn again: drawn")
	check(frame.call(false) == [0, 0] and frame.call(true) == [4, 4], "the model hidden and shown again")


## ShadowPass's globals (docs/05 3 "Shadows"): every shader that holds the mask (mask_glsl) reads the frame's volumes from global
## uniforms, added before the first such shader compiles; a volume packed in five texels, a sphere holding its prism's box,
## then its inverse matrix's columns with the kind (+ SUBTRACT) in the first one's w (which reaches the product's w alone), the
## flat ones left out; hidden or at A 0 the
## count is 0; the pass that wrote them empties them as it leaves or goes, another pass's leaving keeps them.  Regression (the
## globals outlive the bout): a bout's last volumes shaded the select's previews, whose blended materials hold the mask.
func _pass() -> void:
	await process_frame                                   # the tree's root is in it from the first frame (exit_tree below)
	var glsl := ShadowPass.mask_glsl()
	var names := RenderingServer.global_shader_parameter_get_list()
	check([&"sdw_vols", &"sdw_blends", &"sdw_blended", &"sdw_count", &"sdw_colour", &"sdw_alpha"].all(func(n: StringName) -> bool: return names.has(n)),
			"the mask's globals are added with its GLSL (%s)" % [names])
	check("global uniform sampler2D sdw_vols;" in glsl and not "uniform mat4" in glsl and not "sdw_kinds" in glsl,
			"no volumes in a material's own uniforms")
	var g := ShadowPass.globals
	var holder := Node3D.new()
	root.add_child(holder)
	var a := ShadowPass.new()
	var b := ShadowPass.new()
	holder.add_child(a)
	holder.add_child(b)
	check(a.is_inside_tree(), "the passes in the tree")
	var m0 := Transform3D(Basis.from_euler(Vector3(0.1, 0.2, 0.3)).scaled(Vector3(0.5, 2.0, 0.25)), Vector3(1, 2, -3))
	var m1 := Transform3D(Basis().scaled(Vector3(2, 3, 4)), Vector3(-1, 0, 5))
	var flat := Transform3D(Basis(Vector3(1, 0, 0), Vector3.ZERO, Vector3(0, 0, 1)), Vector3.ZERO)
	var c := Vector4(0.1, 0.2, 0.3, 0.5)
	a.show_volumes([{matrix = m0, kind = 2, sign = 1}, {matrix = flat, kind = 1, sign = 1}, {matrix = m1, kind = 3, sign = -1}], c)
	check(a.visible and int(g[&"sdw_count"]) == 2, "two volumes, the flat one left out (%d)" % g[&"sdw_count"])
	check(g[&"sdw_colour"] == ShadowPass.packed(c)[0] and float(g[&"sdw_alpha"]) == 0.5, "S and A / 128")
	var f := ShadowPass.texels
	var n := ShadowPass.VOLUME_TEXELS * 4
	var off := 0
	var outside := 0
	for v in 2:
		var m: Transform3D = [m0, m1][v]
		var q := Projection(m.affine_inverse())
		for col in 4:
			for r in 4:
				var want: float = ([2, 3 + ShadowPass.SUBTRACT][v] if col == 0 and r == 3 else q[col][r])
				off += int(f[n * v + 4 + 4 * col + r] != want)
		var sphere := Vector4(f[n * v], f[n * v + 1], f[n * v + 2], f[n * v + 3])
		var centre := Vector3(sphere.x, sphere.y, sphere.z)
		off += int(not centre.is_equal_approx(m * Vector3(0, 0.5, 0)))
		for x in [-1.0, 1.0]:
			for y in [0.0, 1.0]:
				for z in [-1.0, 1.0]:
					outside += int((m * Vector3(x, y, z)).distance_squared_to(centre) > sphere.w)
	check(off == 0, "a volume's texels: its sphere's centre, its inverse matrix's columns, the kind (+ SUBTRACT) in the first one's w (%d off)" % off)
	check(outside == 0 and f[3] > 0.0, "every corner of the prism's box inside its sphere (%d out)" % outside)
	var cols := []
	for col in 4:
		cols.append(Vector4(f[4 + 4 * col], f[5 + 4 * col], f[6 + 4 * col], f[7 + 4 * col]))
	var pt := Vector3(0.3, -0.7, 1.1)
	var got := Projection(cols[0], cols[1], cols[2], cols[3]) * Vector4(pt.x, pt.y, pt.z, 1.0)
	check(Vector3(got.x, got.y, got.z).is_equal_approx(m0.affine_inverse() * pt), "the kind in w leaves the point's x, y, z")
	a.hide_volumes()
	check(not a.visible and int(g[&"sdw_count"]) == 0, "hidden: the mask empty")
	a.show_volumes([{matrix = m0, kind = 0, sign = 1}], Vector4(0.1, 0.1, 0.1, 0.0))
	check(not a.visible and int(g[&"sdw_count"]) == 0, "A 0: hidden")
	a.show_volumes([{matrix = m0, kind = 0, sign = 1}], c)
	holder.remove_child(b)
	b.free()
	check(int(g[&"sdw_count"]) == 1, "another pass's leaving keeps the volumes")
	holder.remove_child(a)
	check(int(g[&"sdw_count"]) == 0, "the pass that wrote them empties them as it leaves")
	a.show_volumes([{matrix = m0, kind = 0, sign = 1}], c)
	check(int(g[&"sdw_count"]) == 1, "out of the tree too")
	a.free()
	check(int(g[&"sdw_count"]) == 0, "and as it goes")
	holder.free()


## The mask's level (FUN_001fabc0's adds and subtracts, docs/05 3 "Shadows" "The volume's draw"): + 1 an adding volume, - 1 a
## subtracting one, wrapping at 16; MdfV-End darkens where it is not 0.
func _mask_level() -> void:
	var box := func(at: Vector3, s: float) -> Transform3D: return Transform3D(Basis().scaled(Vector3(s, s, s)), at)
	var add := {matrix = box.call(Vector3.ZERO, 1.0), kind = 0, sign = 1}
	var add2 := {matrix = box.call(Vector3(0.5, 0, 0), 1.0), kind = 0, sign = 1}
	var sub := {matrix = box.call(Vector3(0, 0.3, 0), 0.4), kind = 0, sign = -1}
	var p := Vector3(0, 0.5, 0)
	check(ShadowVolumes.mask_level([add], p) == 1, "one volume darkens")
	check(ShadowVolumes.mask_level([add, add2], p) == 2, "two volumes: level 2, darkened once")
	check(ShadowVolumes.mask_level([add, sub], p) == 0, "a subtracting volume carves its part out")
	check(ShadowVolumes.mask_level([add, add2, sub], p) == 1, "two volumes less a carved one still darken")
	check(ShadowVolumes.mask_level([sub], p) == ShadowVolumes.MASK_LEVELS - 1, "a carved volume alone wraps and darkens")
	check(ShadowVolumes.mask_level([add, sub], Vector3(0, 0.9, 0)) == 1, "outside the carved one the volume darkens")
	var many := []
	for i in ShadowVolumes.MASK_LEVELS:
		many.append(add)
	check(ShadowVolumes.mask_level(many, p) == 0, "sixteen volumes wrap to white")


## A matrix array (base64, as tools/state_capture.py extracts it: SLOTS slots) with every slot at `m` (rows = Godot's basis
## columns).
func _array_b64(m: Transform3D) -> String:
	var b := PackedByteArray()
	b.resize(0x40 * SLOTS)
	for k in SLOTS:
		var rows := [m.basis.x, m.basis.y, m.basis.z, m.origin]
		for r in 4:
			for c in 3:
				b.encode_float(0x40 * k + 16 * r + 4 * c, (rows[r] as Vector3)[c])
			b.encode_float(0x40 * k + 16 * r + 12, 1.0 if r == 3 else 0.0)
	return Marshalls.raw_to_base64(b)


func _tables() -> void:
	var t := ShadowVolumes.tables()
	var a := ShadowVolumes.records(t, 18, 18, 4)     # Astaroth: 16 of his own, then his axe's
	check(a.size() > 16 and _near(a[0][0], 0.31) and _near(a[0][1], 0.34) and int(a[0][7]) == 2, "Astaroth's first record")
	var w := ShadowVolumes.weapon_string(t, 0x23, 0)
	check(w.r.size() == 2 and int(w.r[0][7]) == 87 and int(w.r[1][7]) == -87, "Tira's ring: one volume and one carved out")
	check(ShadowVolumes.records(t, 0x13, 0x13, 0).size() == ShadowVolumes.rows(ShadowVolumes.weapon_string(t, 0x13, 0)).size(),
			"Inferno: no fighter records")


func _fields(o: ShadowVolumes.Sdw, g: Dictionary) -> String:
	var bad := []
	if not _near3(o.size, g.size) or not _near3(o.offset, g.offset):
		bad.append("size %s / %s offset %s / %s" % [o.size, g.size, o.offset, g.offset])
	if o.limb != g.limb or o.far != g.far:
		bad.append("limb %s / %s far %s / %s" % [o.limb, g.limb, o.far, g.far])
	if o.ref_b != g.ref_b or o.ref_c != g.ref_c or o.ref_d != g.ref_d:
		bad.append("probes %d %d %d / %d %d %d" % [o.ref_b, o.ref_c, o.ref_d, g.ref_b, g.ref_c, g.ref_d])
	if not (_near(o.f70, g.f70) and _near(o.f74, g.f74) and _near(o.f78, g.f78) and _near(o.reach, g.reach)):
		bad.append("f70 .. reach %f %f %f %f / %f %f %f %f" % [o.f70, o.f74, o.f78, o.reach, g.f70, g.f74, g.f78, g.reach])
	return ", ".join(bad)


static func _mdiff(a: Transform3D, b: Transform3D) -> float:
	var d := 0.0
	for v in [a.basis.x - b.basis.x, a.basis.y - b.basis.y, a.basis.z - b.basis.z, a.origin - b.origin]:
		d = maxf(d, maxf(absf(v.x), maxf(absf(v.y), absf(v.z))))
	return d


func _state(path: String) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var name := path.get_file()
	var st := ShadowState.of(data) if data is Dictionary else null
	if st == null:
		check(false, "%s: no shadow block (tools/state_capture.py extract)" % name)
		return
	# ChkLand on the state's arrays: its direction (the evaluation's +0x710 + 0x10 ch normalized, w 1 / -y) equals DAT_0042e0c0
	for side in 2:
		var chk := ShadowVolumes.new()
		var fl: PackedFloat32Array = st.sv.floors[side]
		chk.floors[side] = fl.duplicate()            # packed arrays are shared by reference
		var o := StageLights.SHADOW_DIR + 0x10 * (side + 1)
		chk.chk_land(side, st.slots(side, ARRAY_AGE), StageLights.gv(st.ev, o), func(_x: float, _z: float) -> float: return fl[0])
		check((chk.dirs[side] as Vector4).is_equal_approx(st.sv.dirs[side]),
				"%s side %d: ChkLand's direction %s, the game's %s" % [name, side, chk.dirs[side], st.sv.dirs[side]])
	# FUN_001fabc0 projects by the camera the newest volumes were built on.  Regression: the picture's, a frame older, gave another
	# drop on 5 of 3674 volumes
	var cam: Dictionary = data.get("fx_camera", data)
	var view := Marshalls.base64_to_raw(cam.view).to_float32_array()
	var fy := -Marshalls.base64_to_raw(cam.proj).decode_float(20)
	for g in st.unmatched:
		check(false, "%s: side %d slot %d kind %d sign %d: no volume of the port's build" % [name, g.side, g.slot, g.kind, g.sign])
	var fields_ok := 0
	var counts := [0, 0, 0]
	var worst := [0.0, 0.0, 0.0]
	var drawn := 0
	var above := 0
	for p in st.pairs:
		var g: Dictionary = p.g
		var bad := _fields(p.o, g)
		check(bad == "", "%s: side %d slot %d: %s" % [name, g.side, g.slot, bad])
		check(p.o.owner == st.owner_of(p), "%s: side %d slot %d: another volume's than the game's" % [name, g.side, g.slot])
		fields_ok += 1 if bad == "" else 0
		drawn += 1 if g.drawn else 0
		var line := "%s side %d slot %d kind %d:" % [name, g.side, g.slot, g.kind]
		for age in 3:
			var r := st.step_to(p, st.slots(g.side, age), ShadowState.saved(p))
			if not g.drawn:                          # hidden: the port hides it too
				if age == ARRAY_AGE:
					check(not r.drawn, "%s hidden in the game, drawn by the port" % line)
				continue
			var d := _mdiff(r.matrix, g.matrix) if r.drawn else INF
			if d <= MATRIX_TOL:
				counts[age] += 1
			worst[age] = maxf(worst[age], d)
			if age == ARRAY_AGE:
				above += 1 if r.s_above else 0
				var dropped := ShadowVolumes.gs_dropped(r.matrix, int(p.o.kind), view, fy)
				check(dropped == (float(g.gs) < 0.0), "%s the GS %s it, the port %s it" % [line, "dropped" if float(g.gs) < 0.0
						else "drew", "drops" if dropped else "draws"])
				check(r.drawn and d <= MATRIX_TOL, "%s matrix off by %f (drawn %s)\n  port %s\n  game %s" % [line, d, r.drawn,
						r.matrix, g.matrix])
			line += " age %d %.6f" % [age, d]
		if verbose:
			print(line)
	for side in 2:
		var n := st.pairs.filter(func(p: Dictionary) -> bool: return int(p.g.side) == side).size()
		check(n == st.sv.objs[side].size(), "%s side %d: %d of the port's %d volumes in the state" % [name, side, n,
				st.sv.objs[side].size()])
	check(above == 0, "%s: %d volumes whose start is above the saved one" % [name, above])
	print("%s: %d volumes, %d fields equal; %d drawn, matrices equal on the arrays of age 0 / 1 / 2: %d / %d / %d (worst %s)"
			% [name, (data.shadow.sdw as Array).size(), fields_ok, drawn, counts[0], counts[1], counts[2], worst])
