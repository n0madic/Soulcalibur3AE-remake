extends SceneTree
## Tests of remake/engine/select_preview.gd (SelectPreview: the select's preview task, placement and motions, docs/04 2.2.2).
##
##   godot --headless --path remake --script res://tests/test_select_preview.gd
##
## Placement: the captured Zasalamel preview (id 36, CHRPOS P1 (-6, 0, 4)) stood at (-0.31, 0, 1.31) facing 0.032647 turns; the
## slide moves a new preview back, up and outward and is gone at slide 0; an id outside 1 .. 0x54 takes FUN_00265da0's z 0.1.
## The confirm path by the side states (choosing, confirmed while not ready, ready, 0xc) against the versus incumbent's capture;
## FUN_001e1c20's draw words; the stage select's camera turn and stage fade.  The state machine against a captured cycle, word
## for word: the smoke 1 while loading, its 12 rises in state 3 and 24 frames of state 4 with the fade and the slide (1 - the
## eased fade), the fighter hidden while the smoke flares; state 1 between the model and the weapon.  With the viewer assets
## (select_motions.glb): the common KH11's motion 0 picks each fighter's select motion 4k + 3 as the game did (a PCSX2x6
## capture of the select, 2026-11-22: 36 0x6f, 1 0xf, 3 0x17, 5 0x1f, 11 0x2b, 18 0x3f, 23 0x4f, 35 0x6b), +0x5254 = 3 starts
## 4k + 5, and Zasalamel's confirmed walk follows the Standard select's capture frame by frame.  Regression: bank 2 of a preview
## is the select's pack (with the common pack's clips in bank 2, fighters 5 and 11 fell from their select motion back to 0 in
## the first tick).  With the select files, the previews' threaded loads and their shared bout (each the other's opponent), and
## the smoke of a load: where it gathers, the flare it waits for, the light the fighter comes out of the dark with, the RANDOM cell.

const CAPTURED := {36: 0x6f, 1: 0xf, 3: 0x17, 5: 0x1f, 11: 0x2b, 18: 0x3f, 23: 0x4f, 35: 0x6b}
## Regression: a confirmed side's fighter is placed once and then moved by its motions (side state 0xc places nothing; pinned to its
## stand, the remake showed a close-up of the legs).  The Standard select's Zasalamel (PCSX2x6, 2026-11-22), confirmed on its
## settled preview: [frame after the confirmed placement, x, z] of its walk back in 4k + 5 (0x71) to 4k + 6 (0x72), facing
## 0.0326454 turns (the eye seen from the last chosen position, which its select motion had moved by 15 um off the stand: the
## capture does not say how long the preview had stood, WALK_SETTLE is the first count of select-motion frames whose position
## gives that facing).  Every row within WALK_TOL; in 0x72 the fighter creeps on by 15 um a frame, z -0.641047 .. -0.641215 over
## frames 119 .. 130 (WALK_CREEP).  Regression: the viewer's imports dropped the clips' keys under the animation optimizer's error
## (clip 77's root steps of 62.5 um every 4 frames came out as one key: the remake's fighter stood in 0x72, and its select motion
## stood still, the walk 0.6 mm off).
const WALK := [[0, -0.316425, 1.282801], [10, -0.455865, 0.78623], [20, -0.609484, 0.27582], [30, -0.716685, -0.098313],
		[40, -0.755903, -0.288053], [50, -0.794509, -0.471472], [60, -0.820426, -0.591139], [70, -0.832172, -0.642383],
		[80, -0.8337, -0.646661], [100, -0.832606, -0.641399], [110, -0.832517, -0.64097], [119, -0.832533, -0.641047]]
const WALK_FACING := 0.0326454
const WALK_TOL := 0.000005
const WALK_SETTLE := 66
const WALK_CREEP := [119, 130, -0.641215 - -0.641047]
const WALK_FRAMES := 131
const CLIP_77_STEP := [8, -0.0001875]     # select_motions.glb clip_077: its root z key at frame 8 (a step of 62.5 um from frame 4)
const ZASALAMEL := [36, -6, 0, 4, 0, 0, 4]
## Regression: the versus incumbent's Zasalamel (PCSX2x6, 2026-11-22), confirmed while its fighter loaded with the slide at 1: the
## frame found it facing 0.0362579, placed it at (-1.0055187, 0.8571428, -1.6900001) facing 0.0350636 (still slid: the select zeroes the
## slide only when ready), and in the frame it was ready at (-0.31, 0, 1.31) keeping 0.0350636 (the remake turned it toward the eye
## from the bare stand, 0.032647, so its walk went 3 cm off).
const INCUMBENT_FACING_IN := 0.0362579
const INCUMBENT_AT := Vector3(-1.0055187, 0.8571428, -1.6900001)
const INCUMBENT_FACING := 0.0350636

var failures := 0


## Counts the engine's errors (Logger): the previews' loads must log none.
class ErrorCount extends Logger:
	var lines: Array = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		lines.append("%s:%d %s %s" % [file.get_file(), line, code, rationale])


func _initialize() -> void:
	_placement()
	_confirm_path()
	_draw_flags()
	_stage_camera()
	_cycle()
	_state1()
	_banks()
	_motions()
	_backgrounds()
	_backdrop()
	var errors := ErrorCount.new()
	OS.add_logger(errors)
	_stage_sky()
	_stage_held()
	_threaded()
	_roll_load()
	_random_preview()
	await _gathering()
	await _stage_fade()
	OS.remove_logger(errors)
	# regression: headless, the loader threads' texture allocations raced the main thread's on the dummy renderer's RID owner
	# (not thread-safe): now and then a queued texture init met a freed RID ("Parameter "t" is null") or a texture leaked at exit
	check(errors.lines.is_empty(), "the previews' loads log no engine error: %s" % [errors.lines.slice(0, 3)])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _chrpos() -> Array:
	var rows := []
	rows.resize(85)
	for i in 85:
		rows[i] = [i, 0, 0, 0, 0, 0, 0]
	rows[36] = ZASALAMEL
	return rows


func _placement() -> void:
	var rows := _chrpos()
	var p := SelectPreview.stand(0, 36, rows, 0.0, 0.0)
	check(p.is_equal_approx(Vector3(-0.31, 0.0, 1.31)), "Zasalamel's stand %s" % p)
	var f := SelectPreview.facing_of(p)
	check(absf(f - 0.032647) < 2e-6, "Zasalamel's facing %f turns" % f)
	var p2 := SelectPreview.stand(1, 36, rows, 0.0, 0.0)
	check(p2.is_equal_approx(Vector3(0.37, 0.0, 1.31)), "P2's stand mirrors the bare offset with its own record %s" % p2)
	check(SelectPreview.facing_of(p2) < 0.0, "P2 turns the other way")
	var s1 := SelectPreview.stand(0, 36, rows, 1.0, f)
	check(s1.z < p.z - 2.9 and s1.y > 0.8 and s1.x < p.x, "slide 1 puts the preview back, up and outward %s" % s1)
	var s2 := SelectPreview.stand(1, 36, rows, 1.0, SelectPreview.facing_of(p2))
	check(s2.x > p2.x, "P2's slide goes outward to the right %s" % s2)
	check(SelectPreview.stand(0, 0x55, rows, 0.0, 0.0).is_equal_approx(Vector3(-0.37, 0.0, 1.37)), "an id past 0x54 takes z 0.1")
	# every save state's projection: x' = -679.448 x + 2048 z, y' = -634.151 y + 2048 z, 2 atan(224 / 634.151) = 38.909 degrees
	# (regression: 2 atan(224 / 617.68) = 39.87 left out the render context's y factor 1.0267, a 2.7 % smaller picture)
	check(absf(SelectPreview.fov_degrees() - 38.909) < 0.002, "the camera's vertical field %f" % SelectPreview.fov_degrees())


func _confirm_path() -> void:
	var rows := _chrpos()
	var b := Bout.new()
	var fm := b.add({}, Vector3.ZERO, 0.0)
	var p := SelectPreview.new(0)
	p.slide = 1.0
	SelectPreview.turn(fm, INCUMBENT_FACING_IN)
	p.place_fighter(fm, 36, rows, true, false)
	var at := fm.position()
	check(at.distance_to(INCUMBENT_AT) < 2e-6 and absf(fm.facing() - INCUMBENT_FACING) < 2e-7 and not p.placed,
			"confirmed, not ready: still slid at %s facing %.7f (the game's %s, %.7f)" % [at, fm.facing(), INCUMBENT_AT, INCUMBENT_FACING])
	check(fm.m.s32(fm.f + SelectPreview.F_PLACED) == SelectPreview.PLACED_CHOOSING, "+0x5254 stays 2 until the fighter is ready")
	p.place_fighter(fm, 36, rows, true, true)
	check(fm.position().is_equal_approx(Vector3(-0.31, 0.0, 1.31)) and absf(fm.facing() - INCUMBENT_FACING) < 2e-7 and p.placed
			and p.slide == 0.0, "ready: at the bare stand %s keeping %.7f (the game's 0.0350636)" % [fm.position(), fm.facing()])
	check(absf(fm.m.f32(fm.f + 0x439c) - INCUMBENT_FACING) < 2e-7 and fm.m.s32(fm.f + SelectPreview.F_PLACED) == SelectPreview.PLACED_CONFIRMED,
			"+0x439c follows the kept facing, +0x5254 = 3")
	var before := fm.position()
	p.place_fighter(fm, 36, rows, true, true)
	check(fm.position() == before, "state 0xc places nothing")
	# regression: back from the stage select (SelectModel.unconfirm, the same fighter) the side chooses again, so its next confirm
	# places it once more and +0x5254 waits for that frame (`placed` stayed set and the confirm skipped the placement)
	p.place_fighter(fm, 36, rows, false, true)
	check(not p.placed and fm.m.s32(fm.f + SelectPreview.F_PLACED) == SelectPreview.PLACED_CHOOSING, "choosing again clears `placed`")
	fm.place(Vector3(0.5, 0.0, 0.5), 0.0)              # its motions moved it meanwhile
	p.place_fighter(fm, 36, rows, true, true)
	check(p.placed and fm.position().is_equal_approx(Vector3(-0.31, 0.0, 1.31)), "the next confirm places it again %s" % fm.position())
	var q := SelectPreview.new(1)                  # choosing: the facing toward the eye from the new position, at once
	var g := b.add({}, Vector3.ZERO, 0.0)
	q.slide = 0.0
	q.place_fighter(g, 36, rows, false, false)
	check(absf(g.facing() - SelectPreview.facing_of(g.position())) < 1e-7 and g.facing() < 0.0, "P2 choosing faces the eye %f" % g.facing())
	b.dispose()


## FUN_001e1c20 in the select: the body and weapon words, Olcadan's weapon off; the stage select (state 6) and the load states clear them.
func _draw_flags() -> void:
	var b := Bout.new()
	var fm := b.add({fighter_id = 36}, Vector3.ZERO, 0.0)
	fm.m.w16(fm.f + MotionVM.F_ID, 36)
	SelectPreview.draw_flags(fm, true)
	check(fm.m.s32(fm.f + SelectPreview.F_BODY_ON) == 1 and fm.m.s32(fm.f + SelectPreview.F_WEAPON_ON) == 1 and fm.m.s32(fm.f + SelectPreview.F_DRAW_3) == 0,
			"on: body and weapon drawn, +0x233c 0")
	fm.m.w16(fm.f + MotionVM.F_ID, Roster.RANDOM_ID)
	SelectPreview.draw_flags(fm, true)
	check(fm.m.s32(fm.f + SelectPreview.F_BODY_ON) == 1 and fm.m.s32(fm.f + SelectPreview.F_WEAPON_ON) == 0, "Olcadan (0x25): no weapon in the select")
	SelectPreview.draw_flags(fm, false)
	check(fm.m.s32(fm.f + SelectPreview.F_BODY_ON) == 0 and fm.m.s32(fm.f + SelectPreview.F_WEAPON_ON) == 0, "off: neither")
	b.dispose()
	var p := SelectPreview.new(0)
	p.step(false, [36, 0], 0)                      # reload
	p.step(false, [36, 0], 0)
	check(p.state == SelectPreview.State.LOAD and not p.shown, "loading: the draw flags off")
	for t in 40:
		p.step(true, [36, 0], 0, 1.0, true, false)
	check(p.state == SelectPreview.State.FADE and not p.shown, "state 4 takes the select's flag (0: the stage select, the Legend computer side)")
	p.step(true, [36, 0], 0, 1.0, true, true)
	check(p.shown, "state 4 with the flag 1: drawn")


## The stage select's camera (sc3_charselect_main state 6): the yaw from B03 0x4d2270 - 0.024 on a move and while the stage loads,
## then 0.0002 turns a frame but on stages 4 and 0x11; -0.024 alone from stage 0x1a and for the code 0x109; the light's fade.
func _stage_camera() -> void:
	check(absf(SelectView3D.stage_yaw(Vector2i(1, 0), 0.3, true) - 0.726) < 1e-6, "stage 1: 0.75 - 0.024")
	check(absf(SelectView3D.stage_yaw(Vector2i(9, 0), 0.3, true) - 0.876) < 1e-6, "stage 9 layout 0: 0.9 - 0.024")
	check(SelectView3D.stage_yaw(Vector2i(9, 1), 0.3, true) == SelectView3D.YAW_OFFSET, "code 0x109: -0.024 alone")
	check(SelectView3D.stage_yaw(Vector2i(0x1a, 0), 0.3, true) == SelectView3D.YAW_OFFSET, "stage 0x1a: past the table")
	check(absf(SelectView3D.stage_yaw(Vector2i(1, 0), 0.5, false) - 0.5002) < 1e-6, "loaded and resting: +0.0002")
	check(SelectView3D.stage_yaw(Vector2i(4, 0), 0.5, false) == 0.5 and SelectView3D.stage_yaw(Vector2i(0x11, 0), 0.5, false) == 0.5,
			"stages 4 and 0x11 stand still")
	check(SelectView3D.stage_light(SelectView3D.FADE_START) == 0.0 and SelectView3D.stage_light(0.0) == 0.0, "the light is 0 below +0x2c 0")
	check(absf(SelectView3D.stage_light(1.0) - 1.0) < 1e-6 and absf(SelectView3D.stage_light(0.5) - (1.0 - cos(PI / 4.0))) < 1e-6,
			"1 - cos(pi f / 2)")
	var frames := 0                                 # from FADE_START: 6 frames to 0, 60 more to 1
	var f := SelectView3D.FADE_START
	while SelectView3D.stage_light(f) < 1.0 and frames < 200:
		f = clampf(EeMem.f(f + SelectView3D.FADE_STEP), -1.0, 1.0)
		frames += 1
	check(frames >= 65 and frames <= 67, "the stage fades in over %d frames" % frames)


## State 1 (the model in, the weapon not yet): state 0 waits for the model, state 1 for the rest, then the flare; the smoke at 1 in both.
func _state1() -> void:
	var p := SelectPreview.new(0)
	p.step(false, [5, 0], 0)                         # reload
	check(not p.called, "state 2 calls no FUN_001e1c20 (no glare switch)")
	p.step(false, [5, 0], 0, 1.0, false)
	check(p.state == SelectPreview.State.LOAD and p.smoke == 1.0, "state 0 until the model is in")
	check(p.called, "state 0 calls FUN_001e1c20(fighter, 0): the glare's switch at once")
	p.step(false, [5, 0], 0, 1.0, true)
	check(p.state == SelectPreview.State.STAND and p.smoke == 1.0, "the model in: state 1")
	p.step(false, [5, 0], 0, 1.0, true)
	check(p.state == SelectPreview.State.STAND, "state 1 holds while the weapon loads")
	check(p.called, "state 1 calls FUN_001e1c20 too")
	p.step(true, [5, 0], 0, 1.0, true)
	check(p.state == SelectPreview.State.FLARE, "ready: the flare")
	p.step(true, [5, 0], 0, 1.0, true)
	check(p.state == SelectPreview.State.FLARE and not p.called, "state 3 calls no FUN_001e1c20")


## The preview task's words of a capture of the select (smoke_select5.json, side 0, the same at 6.5 s, 9.9 s and 18.4 s): +0x74
## in state 3, then +0x74, +0x78 and the slide +0x2c in state 4 (docs/04 2.2.2 "The previews").
const FLARE := [1.08333325, 1.16666651, 1.24999976, 1.33333302, 1.41666627, 1.49999952, 1.58333278, 1.66666603, 1.74999928,
	1.83333254, 1.91666579, 1.99999905]
const FADE := [[2.0833323, 0.0, 1.0], [2.0833323, 0.0555555597, 0.999765277], [1.98809421, 0.111111119, 0.99812752],
	[1.89285612, 0.166666672, 0.99371022], [1.79761803, 0.222222224, 0.985190034], [1.70237994, 0.277777761, 0.971321642],
	[1.60714185, 0.333333313, 0.950961947], [1.51190376, 0.388888866, 0.923092246], [1.41666567, 0.444444418, 0.886838198],
	[1.32142758, 0.49999997, 0.841487586], [1.22618949, 0.555555522, 0.786504209], [1.1309514, 0.611111045, 0.721540868],
	[1.03571332, 0.666666567, 0.646446764], [0.940475225, 0.72222209, 0.561272919], [0.845237136, 0.777777612, 0.466273963],
	[0.749999046, 0.833333135, 0.361903965], [0.654760957, 0.888888657, 0.248814464], [0.559522867, 0.94444418, 0.127842903],
	[0.464284778, 0.999999702, 1.01327896e-06], [0.369046688, 1.0, 0.0], [0.273808599, 1.0, 0.0], [0.178570509, 1.0, 0.0],
	[0.0833324119, 1.0, 0.0], [0.0, 1.0, 0.0]]
const EASE_TOL := 3e-6                    # the slide's sine and power (the VU polynomial, FUN_00100e58 / d88 [L])


func _cycle() -> void:
	var p := SelectPreview.new(0)
	var key := [36, 0]
	for i in 3:                                       # loading: state 2, then 0 with the smoke at 1
		p.step(false, key, 0)
	check(p.state == SelectPreview.State.LOAD and p.smoke == 1.0 and p.reloads == 1, "loading holds the smoke at 1")
	for i in FLARE.size():
		p.step(true, key, 0)
		check(p.state == SelectPreview.State.FLARE and p.smoke == EeMem.f(FLARE[i]), "flare %d: +0x74 %.9f (the game's %.9f)" % [i, p.smoke, FLARE[i]])
		check(p.light == 0.0 and p.slide == 1.0, "hidden and back while the smoke flares")
	for i in FADE.size():
		p.step(true, key, 0)
		var w: Array = FADE[i]
		check(p.state == SelectPreview.State.FADE and p.smoke == EeMem.f(w[0]) and p.fade == EeMem.f(w[1]),
				"fade %d: +0x74 %.9f +0x78 %.9f (the game's %.9f %.9f)" % [i, p.smoke, p.fade, w[0], w[1]])
		check(absf(p.slide - w[2]) <= EASE_TOL, "fade %d: slide %.9f (the game's %.9f)" % [i, p.slide, w[2]])
		check(p.called == (i > 0), "fade %d: state 4 calls FUN_001e1c20 with the select's flag (row 0 still ran state 3)" % i)
	check(p.smoke_gone and p.light == 1.0 and p.slide == 0.0, "settled: shown, at its stand, the smoke's emitters killed")
	p.step(true, key, 0)
	check(p.state == SelectPreview.State.FADE and p.smoke == 0.0, "the task stays in state 4 once settled")
	p.step(false, [1, 0], 0)
	check(p.state == SelectPreview.State.LOAD and p.reloads == 2 and p.key == [1, 0], "another fighter reloads")
	p.step(false, [1, 0], 0)
	check(p.state == SelectPreview.State.LOAD, "its load is waited for, not restarted")
	check(absf(SelectPreview.ease_fade(0.5) - pow(1.0 - cos(PI * 0.25), 1.5)) < 1e-5, "the eased fade")
	var h := SelectPreview.new(1)
	h.step(true, key, 2)
	check(h.hidden and not h.settled, "a waiting side (state 2) is hidden")
	h.step(true, key, 0xc)
	check(h.settled and not h.hidden, "a confirmed side (0xc) is settled")


func _banks() -> void:
	var b := Bout.new()
	check(b._lib_index(FighterMotion.PACK_SELECT + FighterMotion.PACK_SIDE) == 2, "the select pack's root motion comes from libs[2]")
	check(b._lib_index(FighterMotion.PACK_COMMON) == 1 and b._lib_index(FighterMotion.PACK_OWN) == 0, "own / common packs")
	b.dispose()


func _motions() -> void:
	if not ResourceLoader.exists(SelectView3D.SELECT_MOTIONS):
		print("select preview motions skipped (run make import)")
		return
	var n := (load(SelectView3D.SELECT_MOTIONS) as PackedScene).instantiate()
	var extras: Dictionary = SelectView3D._root_extras(n)
	var kh: Dictionary = extras.get("sc3_kh11", {})
	var ik: Dictionary = extras.get("sc3_ik", {})
	var lib := (n.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&"")
	n.free()
	if kh.is_empty():
		check(false, "select_motions.glb carries sc3_kh11 (re-export it)")
		return
	var rows := _chrpos()
	for id in CAPTURED:
		var b := Bout.new()
		var fm := b.add(SelectPreview.kh11(kh, {}, id, id, 0, 0), Vector3.ZERO, 0.0)
		fm.libs[2] = lib                              # bank 2's clips: the root motion of the confirmed motions
		fm.clip_ik[2] = ik
		_opponent(b, kh, id)
		var p := SelectPreview.new(0)
		p.slide = 0.0
		for t in 6:
			p.place_fighter(fm, id, rows, false)
			b.step(PackedInt32Array([0, 0]), [])
		check(fm.motion(0) == CAPTURED[id], "fighter %d plays select motion %x (the game's %x)" % [id, fm.motion(0), CAPTURED[id]])
		for t in 3:                                    # confirmed: placed once (side states 6 / 7), then moved by its motions
			p.place_fighter(fm, id, rows, true)
			b.step(PackedInt32Array([0, 0]), [])
		check(fm.motion(0) == CAPTURED[id] + 2, "fighter %d confirmed plays %x (4k + 5)" % [id, fm.motion(0)])
		if id == ZASALAMEL[0]:
			_walk(kh, lib, ik, rows)
		check(b.vm.unknown.is_empty(), "fighter %d: no unported script calls %s" % [id, b.vm.unknown.keys()])
		b.dispose()


## The other preview, P1's opponent (+0x22cc), as the select always has it (SelectView3D: a side whose files are not in stands as
## a fighter object without its model, not stepped).  Regression: with P2's object never spawned, P1's hit class read the
## opponent's ability block +0x26ec = 0 and its word at address 0 (EeMem: no region at 0x0).
func _opponent(b: Bout, kh: Dictionary, id: int) -> void:
	var o := b.add(SelectPreview.kh11(kh, {}, id, id, 0, 0), Vector3.ZERO, 0.5)
	o.loaded = false


## The confirmed walk back against the Standard capture, frame by frame (WALK): chosen on the settled preview, confirmed, walked.
func _walk(kh: Dictionary, lib: AnimationLibrary, ik: Dictionary, rows: Array) -> void:
	var b := Bout.new()
	var fm := b.add(SelectPreview.kh11(kh, {}, 36, 36, 0, 0), Vector3.ZERO, 0.0)
	fm.libs[2] = lib
	fm.clip_ik[2] = ik
	_opponent(b, kh, 36)
	var p := SelectPreview.new(0)
	p.slide = 0.0
	for t in WALK_SETTLE:
		p.place_fighter(fm, 36, rows, false)
		b.step(PackedInt32Array([0, 0]), [])
	var at := {}
	for t in WALK_FRAMES:
		p.place_fighter(fm, 36, rows, true)
		b.step(PackedInt32Array([0, 0]), [])
		at[t] = fm.position()
	check(absf(fm.facing() - WALK_FACING) < 1e-6, "Zasalamel walks facing %.7f (the game's %.7f)" % [fm.facing(), WALK_FACING])
	check(fm.motion(0) == CAPTURED[36] + 3, "Zasalamel confirmed ends in %x (4k + 6, the game's 0x72)" % fm.motion(0))
	for r in WALK:
		var v: Vector3 = at[int(r[0])]
		var d := Vector2(v.x, v.z).distance_to(Vector2(r[1], r[2]))
		check(d < (1e-6 if r[0] == 0 else WALK_TOL) and v.y == 0.0, "walk frame %d at %s (the game's (%s, %s)): %.4f mm off" % [r[0], v, r[1], r[2], d * 1000.0])
	var creep: float = at[int(WALK_CREEP[1])].z - at[int(WALK_CREEP[0])].z
	check(absf(creep - float(WALK_CREEP[2])) < 2e-6, "0x72 creeps %.7f over frames %d .. %d (the game's %.7f)" % [
			creep, WALK_CREEP[0], WALK_CREEP[1], WALK_CREEP[2]])
	var clip := lib.get_animation(&"clip_077")
	var root := clip.position_track_interpolate(clip.find_track(^"fighter/root_motion", Animation.TYPE_POSITION_3D),
			CLIP_77_STEP[0] / FighterPose.FPS).z
	check(absf(root - float(CLIP_77_STEP[1])) < 1e-7, "the imported clip 77 keeps its root key at frame %d: %.7f (stored %.7f)" % [
			CLIP_77_STEP[0], root, CLIP_77_STEP[1]])
	b.dispose()


## Regression: every mesh of the select's backgrounds lies inside the camera's far plane (0038's opaque sky plane stands at
## z -3004.2, 3 007 m from the eye; with the far plane at 3 000 only the near clouds were drawn, over black).
func _backgrounds() -> void:
	for bg in [38, 39, 40]:
		var path := SelectView3D._bg_path(bg)
		if not ResourceLoader.exists(path):
			print("select background %d skipped (run make import)" % bg)
			continue
		var n := (load(path) as PackedScene).instantiate()
		var far := 0.0
		for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
			var box := _global(mi) * mi.get_aabb()
			for i in 8:
				far = maxf(far, (SelectPreview.EYE - box.get_endpoint(i)).z)
		n.free()
		check(far > 0.0 and far < SelectView3D.FAR, "background %d: farthest point %.1f m along the view, the far plane %.0f" % [bg, far, SelectView3D.FAR])


## Regression: the backgrounds' sheets ended inside windows wider than 4:3 (which show more 3D at the sides, ScreenFit) over the
## black frame background: 0038's far layers (the sky plane and node 4's layers 3 000 m off) 5 px from a 16:9 window's left edge
## and 29 from its right, 0039's fog band on the horizon at x 52 and 2522 of a 2560 x 1080 window, and 0040's sloping sky's
## sides rose off the horizon from 16:9 on.  SelectView3D.mirror_backdrop gives each sheet of BACKDROPS its mirror image beyond
## its group's ends: a sheet mirrored about its own ends goes on from them without a gap up to a 32:9 window's edges on every
## row of the screen it shows, 0038's node 4 mirrors about its sky layer's ends, the images keep their layers' attributes, face
## the camera as their layers do and lie beyond the 4:3 frame's edges, and they show only while the stage select is off (its
## turned camera could see them in the frame).
const BACKDROP_COPIES := {38: 4, 39: 1, 40: 5}
const WIDE := [16.0 / 9.0, 21.0 / 9.0, 32.0 / 9.0]
const BACKDROP_ROWS := 24                 # the screen rows a sheet's continuation is checked on
const MIRROR_TOL := 1e-3                  # m: a float32's rounding of the reflected x (up to 5 554 m)
const SPAN_TOL := 1e-5                    # the screen's u: two triangles' cuts of a row that meet
const NEAR_DEPTH := 0.05                  # m: a triangle with a vertex nearer the eye's plane is left out (0040's sheet runs over it)


func _backdrop() -> void:
	if not ResourceLoader.exists(SelectView3D.SELECT_UI) or not ResourceLoader.exists(SelectView3D.SELECT_MOTIONS):
		print("select backdrop skipped (run make import)")
		return
	var eye := SelectPreview.EYE
	var t := tan(deg_to_rad(SelectPreview.fov_degrees()) * 0.5)
	var edge: float = t * WIDE.max()                   # the widest window's half width on the screen (u = x / depth)
	for bg in [38, 39, 40]:
		if not ResourceLoader.exists(SelectView3D._bg_path(bg)):
			continue
		var view := SelectView3D.new(bg)
		root.add_child(view)
		var copies := view.backdrop
		check(copies.size() == BACKDROP_COPIES[bg], "background %d: %d mirrored sheets" % [bg, copies.size()])
		for w in copies:
			var a := _source(w)
			var b := w.mesh.surface_get_arrays(0)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var m: PackedVector3Array = b[Mesh.ARRAY_VERTEX]
			var n := v.size()
			var placed := m.size() == 2 * n
			for i in n if placed else 0:
				placed = placed and m[i].x <= v[i].x and m[n + i].x >= v[i].x \
						and m[i].y == v[i].y and m[i].z == v[i].z and m[n + i].y == v[i].y and m[n + i].z == v[i].z
			var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] + a[Mesh.ARRAY_TEX_UV]
			var col: PackedColorArray = a[Mesh.ARRAY_COLOR] + a[Mesh.ARRAY_COLOR]
			check(placed and b[Mesh.ARRAY_TEX_UV] == uv and b[Mesh.ARRAY_COLOR] == col,
					"%s: its layer reflected to its left and right, y and z, UVs and colours kept" % w.name)
			var outside := true
			for p in m:
				outside = outside and absf(p.x - eye.x) >= (eye.z - p.z) * t * 4.0 / 3.0
			check(outside, "%s lies beyond the 4:3 frame's edges" % w.name)
			var facing := true
			var ia: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var ib: PackedInt32Array = b[Mesh.ARRAY_INDEX]
			for k in range(0, ib.size(), 3):
				var j := k % ia.size()
				facing = facing and signf(_facing(m[ib[k]], m[ib[k + 1]], m[ib[k + 2]])) == signf(_facing(v[ia[j]], v[ia[j + 1]], v[ia[j + 2]]))
			check(facing and ib.size() == 2 * ia.size(), "%s faces the camera as its layer does" % w.name)
		var sheets: Dictionary = SelectView3D.BACKDROPS.get(bg, {})
		for node_name: String in sheets:
			var node := view.viewport.find_child(node_name, true, false) as MeshInstance3D
			for group: Array in sheets[node_name]:
				var parts := group.map(func(k: int) -> Array: return SelectView3D._drawn_at(node, k))
				if parts.size() > 1:
					_group_ends(parts, bg, node_name)
				else:
					_goes_on(parts[0], bg, eye, edge)
		view.stage_on = true
		view._backdrop_frame()
		check(copies.all(func(w: MeshInstance3D) -> bool: return not w.visible), "background %d: the images hide in the stage select" % bg)
		view.stage_on = false
		view._backdrop_frame()
		check(copies.all(func(w: MeshInstance3D) -> bool: return w.visible), "background %d: the images show in the fighter select" % bg)
		view.close()
		root.remove_child(view)
		view.free()


## A group mirrored as one picture at one depth (0038's node 4): each of its layers' images reflected about the group's least and
## greatest x.
func _group_ends(parts: Array, bg: int, node_name: String) -> void:
	var lo := INF
	var hi := -INF
	for at: Array in parts:
		for p: Vector3 in (at[0].mesh as ArrayMesh).surface_get_arrays(at[1])[Mesh.ARRAY_VERTEX]:
			lo = minf(lo, p.x)
			hi = maxf(hi, p.x)
	for at: Array in parts:
		var w := _image(at)
		var v: PackedVector3Array = (at[0].mesh as ArrayMesh).surface_get_arrays(at[1])[Mesh.ARRAY_VERTEX]
		var m: PackedVector3Array = w.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] if w else PackedVector3Array()
		var n := v.size()
		var about := m.size() == 2 * n
		for i in n if about else 0:
			about = about and absf(m[i].x - (2.0 * lo - v[i].x)) < MIRROR_TOL and absf(m[n + i].x - (2.0 * hi - v[i].x)) < MIRROR_TOL
		check(about, "background %d %s: %s reflected about its group's ends x %.2f and %.2f" % [bg, node_name, at[0].name, lo, hi])


## A sheet mirrored about its own ends goes on from them: on every row of the screen it crosses, its image and it cover the
## screen from where it ends out to the widest window's edges (`edge`), with no gap at the seam.
func _goes_on(at: Array, bg: int, eye: Vector3, edge: float) -> void:
	var w := _image(at)
	if w == null:
		check(false, "background %d: %s has its mirror image" % [bg, at[0].name])
		return
	var xf := _global(at[0])
	var own := _screen((at[0].mesh as ArrayMesh).surface_get_arrays(at[1]), xf, eye)
	var both := own + _screen(w.mesh.surface_get_arrays(0), xf, eye)
	var t := tan(deg_to_rad(SelectPreview.fov_degrees()) * 0.5)
	var missed := []
	var rows := 0
	for r in BACKDROP_ROWS:
		var v := t * (2.0 * (r + 0.5) / BACKDROP_ROWS - 1.0)
		var spans := _row(own, v)
		if spans.is_empty():
			continue
		rows += 1
		var cover := _row(both, v)
		for gap in [[-edge, spans[0][0]], [spans[-1][1], edge]]:
			if gap[0] < gap[1] and not cover.any(func(c: Array) -> bool: return c[0] <= gap[0] + SPAN_TOL and c[1] >= gap[1] - SPAN_TOL):
				missed.append("v %.3f u %.3f .. %.3f" % [v, gap[0], gap[1]])
	check(rows > 0 and missed.is_empty(), "background %d %s: the sheet goes on to a %.2f:1 window's edges on its %d rows (missed %s)" % [
			bg, at[0].name, WIDE.max(), rows, missed.slice(0, 3)])


## The mirror image of the surface `at` draws ([instance, surface], SelectView3D._drawn_at), null without one.
static func _image(at: Array) -> MeshInstance3D:
	return (at[0] as Node).get_node_or_null("%s_mirror_%d" % [at[0].name, at[1]]) as MeshInstance3D


## A surface's triangles on the select camera's screen (it looks along -z from `eye`): u = x / depth, v = y / depth from the eye,
## through the node's placement `xf`; the triangles reaching the eye's plane left out.
static func _screen(a: Array, xf: Transform3D, eye: Vector3) -> Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var out := []
	for k in range(0, idx.size(), 3):
		var q := []
		for e in 3:
			var p := xf * v[idx[k + e]] - eye
			if -p.z < NEAR_DEPTH:
				break
			q.append(Vector2(p.x, p.y) / -p.z)
		if q.size() == 3:
			out.append(q)
	return out


## The u ranges where screen row `v` crosses the screen triangles `tris`, merged where they meet: [[u0, u1], ...] in order.
static func _row(tris: Array, v: float) -> Array:
	var spans := []
	for q: Array in tris:
		var us := []
		for e in 3:
			var a: Vector2 = q[e]
			var b: Vector2 = q[(e + 1) % 3]
			if (a.y - v) * (b.y - v) > 0.0:
				continue
			if a.y == b.y:
				us.append_array([a.x, b.x])
			else:
				us.append(lerpf(a.x, b.x, (v - a.y) / (b.y - a.y)))
		if not us.is_empty():
			spans.append([us.min(), us.max()])
	spans.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	var out := []
	for sp: Array in spans:
		if not out.is_empty() and sp[0] <= out[-1][1] + SPAN_TOL:
			out[-1][1] = maxf(out[-1][1], sp[1])
		else:
			out.append(sp.duplicate())
	return out


## A mirror image's layer surface: its index (the image's name) and arrays.
static func _surface(w: MeshInstance3D) -> int:
	return String(w.name).get_slice("_mirror_", 1).to_int()


static func _source(w: MeshInstance3D) -> Array:
	return ((w.get_parent() as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(_surface(w))


## The z of a triangle's normal (its facing along the view axis).
static func _facing(a: Vector3, b: Vector3, c: Vector3) -> float:
	return (b - a).cross(c - a).z


## Regression: the previews' threaded loads (SelectView3D).  A preview the cursor left before its files came in never fetched its
## requests, so Godot kept their tasks and resources for good; and the fetched resources were dropped at once, so the rig's load
## read the files again on the main thread.  Each request is now fetched once and the shown preview holds its files.
func _threaded() -> void:
	var model := SelectModel.new()
	var a := model.files_of(36, 0)
	var b := model.files_of(1, 0)
	if a.motions == "" or b.motions == "" or not ResourceLoader.exists(SelectView3D.SELECT_UI):
		print("select preview loads skipped (run make import)")
		return
	var view := SelectView3D.new()
	root.add_child(view)
	check(not view.threaded, "a headless view loads on the main thread (the dummy renderer's texture owner is not thread-safe)")
	check(view.viewport.mesh_lod_threshold == 0.0, "the select's view draws no mesh LOD (test_draw_layers.gd _no_lod)")
	view.show_side(0, 36, 0, a.w, a.fighter, a.motions, a.weapon, false)
	view.show_side(0, 1, 0, b.w, b.fighter, b.motions, b.weapon, false)   # the cursor moves on before the first files are in
	var d: Dictionary = view.sides[0]
	var until := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < until:
		view.release_stale()
		if view._loaded(d) and view._stale.is_empty():
			break
		OS.delay_msec(5)
	check(d.rig != null and d.loading.is_empty(), "the second preview is built and its requests are fetched")
	if d.rig:                                          # regression: the env passes drew the env map on the model's UVs (black metal)
		var rig: FighterRig = d.rig
		var unbound := FighterRig.env_unbound(rig.node, rig.extras)
		check(rig.env != null and not (rig.extras.get("sc3_env", []) as Array).is_empty() and unbound.is_empty(),
				"the preview's env passes run their shader (unbound: %s)" % [unbound])
	for p in [a.fighter, a.motions, a.weapon]:
		if p != "":
			check(view._status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE,
					"the left preview's request for %s is fetched" % p.get_file())
	check(ResourceLoader.has_cached(b.fighter) and ResourceLoader.has_cached(b.motions) and d.res.size() >= 2,
			"the shown preview holds its files (the rig's loads hit the cache)")
	check(d.fm.loaded and view.bout.sides[0] == d.fm and not (view.sides[1].fm as FighterMotion).loaded,
			"the shown preview is side 0 of the previews' bout, side 1 a fighter object without its model")
	var f1: FighterMotion = view.sides[1].fm
	check(d.fm.m.u32(d.fm.f + MotionVM.F_OPP) == f1.f and f1.m.u32(f1.f + MotionVM.F_OPP) == d.fm.f,
			"each preview's fighter is the other's opponent (+0x22cc)")
	var missed := EeMem.missing.duplicate()
	for t in 30:                                       # regression: the opponent reads (+0x26ec of hit_class) went to address 0
		view.bout.step(PackedInt32Array([0, 0]), [null, null])   # (the view's tick needs the tree's next frame for its poses)
	check(EeMem.missing == missed, "the previews read no address outside the fighter objects: %s" % [EeMem.missing])
	f1 = null                                          # (it holds the bout, which must free on close below)
	var gone: WeakRef = weakref(d.fm)
	var bout: WeakRef = weakref(view.bout)
	view.show_side(0, 36, 0, a.w, a.fighter, a.motions, a.weapon, false)   # the cursor moves on: side 0 spawned again
	check(gone.get_ref() == null and not d.fm.loaded, "a left preview's fighter frees with its clips")
	view.show_side(1, 36, 0, a.w, a.fighter, a.motions, a.weapon, false)   # still loading when the view goes
	view.close()                                       # what leaving the tree does (_exit_tree)
	check(bout.get_ref() == null, "the previews' bout frees on close (Bout.dispose: else it kept the fighters' clips for good)")
	check(view._stale.is_empty() and d.res.is_empty() and (view.sides[1] as Dictionary).loading.is_empty(),
			"closing drops the previews: stale %s, held %d" % [view._stale, d.res.size()])
	for p in [a.fighter, a.motions, a.weapon, b.fighter, b.motions, b.weapon]:
		if p != "":
			check(view._status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and not view._sync.has(p),
					"closing fetches the request for %s" % p.get_file())
	check(not view.ok, "a closed view is off (its bout is gone)")
	view.show_side(0, 36, 0, a.w, a.fighter, a.motions, a.weapon, false)   # regression: after close this called Bout.respawn on null
	view.tick()
	root.remove_child(view)
	view.free()


## The RANDOM cell's roll loads hidden into the side's player object (SelectView3D.load_roll, FUN_00268728): its requests are
## counted against the side, ready (sc3_fighter_ready) once none is loading, handed to `_stale` when the cursor leaves the cell and
## fetched there; the preview stays without a rig.
func _roll_load() -> void:
	var model := SelectModel.new()
	var a := model.files_of(1, 0)
	if a.motions == "" or not ResourceLoader.exists(SelectView3D.SELECT_UI):
		print("select roll loads skipped (run make import)")
		return
	var view := SelectView3D.new()
	root.add_child(view)
	var paths := [a.fighter, a.motions, a.weapon]
	view.show_side(0, -1, 0, 0, "", "", "", false)       # the RANDOM cell: no preview
	view.load_roll(0, paths)
	var d: Dictionary = view.sides[0]
	check(d.roll.size() == paths.filter(func(p): return p != "").size() and view.roll_ready(0) and d.rig == null,
			"the roll's files are requested for the side and in, the preview without a rig (%s)" % [d.roll])
	view.load_roll(0, paths)
	check(d.roll.size() == paths.filter(func(p): return p != "").size(), "the same roll asks for nothing more")
	view.load_roll(0, [])
	check(d.roll.is_empty() and view.roll_ready(0), "off the cell the roll goes")
	view.release_stale()
	for p in paths:
		if p != "":
			check(view._status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE, "the left roll's request for %s is fetched" % p.get_file())
	view.load_roll(1, paths)
	view.close()
	check(view._stale.is_empty() and (view.sides[1] as Dictionary).roll.is_empty() and view._sync.is_empty(),
			"closing fetches the roll's requests")
	root.remove_child(view)
	view.free()


## Regression: Olcadan's preview wears no weapon (the select draws none for him, SelectPreview.NO_WEAPON_IDS, and his body has
## no weapon package): the rig asked for his costume's and logged "no default weapon file" at every visit of the cell.
func _random_preview() -> void:
	var model := SelectModel.new()
	var path := model.fighter_path(Roster.RANDOM_ID, 2)
	if path == "" or not ResourceLoader.exists(SelectView3D.SELECT_UI):
		print("select Olcadan preview skipped (run make import)")
		return
	var view := SelectView3D.new()
	root.add_child(view)
	view.show_side(0, Roster.RANDOM_ID, 2, 0, path, ViewerCatalog.motions_of(path, model.dir),
			WeaponAttach.path_of(Roster.RANDOM_ID, 0, model.dir), false)
	var d: Dictionary = view.sides[0]
	var until := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < until and not view._loaded(d):
		OS.delay_msec(5)
	check(d.rig != null, "Olcadan's preview is built")
	view.close()                                       # (no _exit_tree inside _initialize: the bout holds the fighters' clips)
	root.remove_child(view)
	view.free()


## The smoke while a preview loads [C capture `smoke_select6.json`: fighters 0x24 and 0x17 on side 0]: its emitters gather on the new
## fighter's own skeleton in its select clip's first frames at the slide's far end, each fading in over 12 frames, and the load
## outlasts them.  GATHERED: per fighter the raw box place of the emitter on bone 2 when the flare starts.
## Regressions: a load without bones drew no smoke at the first previews and, after a cursor move, left the new emitters on the last
## fighter's bones near the camera (a white screen); a load over before the emitters had faded in flared a thin cloud; the
## fighter came in see-through (FUN_001445d0's word taken for an alpha: it is the light channel's factor, FACTOR_FADE); the
## RANDOM cell cut the smoke off at once, and going back to the same fighter did not load it anew.
const GATHERED := {0x24: Vector3(-0.93708, 1.636, -1.69022), 0x17: Vector3(-0.97523, 1.65649, -1.40818)}
const GATHERED_TOL := 0.002
const F_COUNTER := 0x4388                 # the fighter's frames since its reset


func _gathering() -> void:
	var model := SelectModel.new()
	var files := [model.files_of(0x24, 0), model.files_of(0x17, 0)]
	if not ResourceLoader.exists(SelectView3D.SELECT_UI) \
			or files.any(func(a: Dictionary) -> bool: return a.get("fighter", "") == "" or not ResourceLoader.exists(a.fighter)):
		print("select smoke gathering skipped (run make import)")
		return
	await process_frame                                 # the root is in the tree from here on
	var view := SelectView3D.new()
	root.add_child(view)
	view.set_process(false)
	var d: Dictionary = view.sides[0]
	var p: SelectPreview = d.preview
	var sd: SelectSmoke.SideList = view.smoke.sides[0]
	for n in 2:
		var id: int = [0x24, 0x17][n]
		var a: Dictionary = files[n]
		view.show_side(0, id, 0, a.w, a.fighter, a.motions, a.weapon, false)
		var before := p.reloads
		var frames := 0
		while frames < 2000 and (p.reloads == before or p.state != SelectPreview.State.FLARE):
			view.tick()
			await process_frame
			frames += 1
			if d.rig and p.state != SelectPreview.State.FADE:
				check(not (d.rig as FighterRig).node.visible, "0x%x hidden while it loads (state %d, frame %d)" % [id, p.state, frames])
		check(p.reloads == before + 1 and p.state == SelectPreview.State.FLARE and d.rig != null, "0x%x: one reload, in after %d frames" % [id, frames])
		var own := sd.emitters.filter(func(e: SelectSmoke.Emitter) -> bool: return e.start == p.reloads)
		check(own.size() == sd.emitters.size() or n == 1, "0x%x: the first list has no old emitters" % id)
		check(own.size() > 15 and own.all(func(e: SelectSmoke.Emitter) -> bool: return e.matrix and e.fade == 1.0),
				"0x%x flares from a full cloud (%d emitters)" % [id, own.size()])
		check(view.smoke.count() > 200, "0x%x: its smoke is drawn (%d)" % [id, view.smoke.count()])
		check(own.all(func(e: SelectSmoke.Emitter) -> bool: return e.raw.origin.z < -0.5), "0x%x: every emitter at the slide's far end" % id)
		var hips := own.filter(func(e: SelectSmoke.Emitter) -> bool: return e.bone == 2)
		check(not hips.is_empty() and (hips[0].raw.origin as Vector3).distance_to(GATHERED[id]) < GATHERED_TOL,
				"0x%x: bone 2's emitter stands at %s, the game's at %s" % [id, hips[0].raw.origin if hips else null, GATHERED[id]])
		var counter: int = (d.fm as FighterMotion).m.s32((d.fm as FighterMotion).f + F_COUNTER)
		check(counter <= 2, "0x%x starts its clip anew once it is in (counter %d)" % [id, counter])
		var node: Node3D = (d.rig as FighterRig).node
		var last := -1.0
		while frames < 2100 and p.light < 1.0:
			view.tick()
			await process_frame
			frames += 1
			if p.state != SelectPreview.State.FADE or p.fade <= 0.0:
				continue
			check(node.visible and p.light > last, "0x%x comes in (light %f)" % [id, p.light])
			last = p.light
			check(StageLights.gf(view.lights.ev, StageLights.FACTOR_FADE + 4) == EeMem.f(p.light), "its light channel's factor")
			check(absf(FighterLight.brightness(view.lights.ev, 1) - p.light) < 1e-5, "its brightness %f" % p.light)
			check(node.find_children("*", "GeometryInstance3D", true, false).all(
					func(g: Node) -> bool: return (g as GeometryInstance3D).transparency == 0.0), "opaque while it comes in")
		check(last == 1.0, "0x%x ends in full light (%f)" % [id, last])
		for i in 60:
			view.tick()
			await process_frame
		check(sd.emitters.is_empty(), "0x%x: the settled preview keeps no emitter (%d)" % [id, sd.emitters.size()])
	# the RANDOM cell's code 0xf0: a reload with an empty list
	var reloads := p.reloads
	view.show_side(0, 0x24, 0, files[0].w, files[0].fighter, files[0].motions, files[0].weapon, false)
	for i in 2000:
		view.tick()
		await process_frame
		if p.state == SelectPreview.State.FLARE:
			break
	view.show_side(0, Roster.GRID_RANDOM, 0, 0, "", "", "", false)
	view.tick()
	await process_frame
	check(p.reloads == reloads + 2 and not sd.emitters.is_empty() and sd.emitters.all(func(e: SelectSmoke.Emitter) -> bool: return e.detached),
			"the RANDOM cell reloads an empty list: the smoke is let go, not cut (%d)" % sd.emitters.size())
	for i in 40:
		view.tick()
		await process_frame
	check(sd.emitters.is_empty(), "and fades out")
	view.show_side(0, 0x24, 0, files[0].w, files[0].fighter, files[0].motions, files[0].weapon, false)
	for i in 5:
		view.tick()
		await process_frame
	check(p.reloads == reloads + 3 and not sd.emitters.is_empty(), "back on the same fighter: loaded anew")
	view.show_side(0, -1, 0, 0, "", "", "", false)
	view.tick()
	check(sd.emitters.is_empty(), "a side without a player keeps no smoke")
	view.close()
	root.remove_child(view)
	view.free()
	await process_frame


## Regression: a stage the stage select's cursor left kept its sky bound to the environment (no longer following the camera) until
## the next stage was in; dropping the stage binds the select's own sky again.
func _stage_sky() -> void:
	var model := SelectModel.new()
	var cells := model.available_stage_cells().filter(func(c: int) -> bool: return Roster.STAGE_GRID[c] != Roster.GRID_RANDOM)
	if cells.size() < 2 or not ResourceLoader.exists(SelectView3D.SELECT_UI):
		print("select stage sky skipped (run make import)")
		return
	var e1 := Roster.stage_of_cell(cells[0])
	var e2 := Roster.stage_of_cell(cells[1])
	var view := SelectView3D.new()
	root.add_child(view)
	view.show_stage(e1, model.stage_path(e1))
	var until := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < until and not view._stage_loaded():
		OS.delay_msec(5)
	var env := view.world_env.environment
	var bg: StageBackground = view.stage.get("bg")
	check(bg != null and env.sky != null and env.sky.sky_material == bg.material, "the loaded stage %s binds its sky" % e1)
	view.show_stage(e2, model.stage_path(e2))
	check(view.background != null and env.sky.sky_material == view.background.material,
			"the cursor moves on: the select's sky again while %s loads" % e2)
	view.close()                                       # (_exit_tree's: the view is not in the tree yet in _initialize)
	check(env.sky.sky_material == view.background.material and view._stale.is_empty(), "closing keeps the select's sky, fetches the request")
	root.remove_child(view)
	view.free()


## The stage select's stage comes in dark and opaque by channel 0's fade factor (FUN_001445d0), and its effects by the render
## context's word, which is that factor at the last frame's end (work/captures/states_stage_select: 0x393fe0 and 0x393f54 a frame
## behind it).  Regression: the whole stage came in transparent; then its effects, the mice's dust on 0040's dark floor, shone in full.
func _stage_fade() -> void:
	var model := SelectModel.new()
	var cells := model.available_stage_cells().filter(func(c: int) -> bool: return Roster.STAGE_GRID[c] != Roster.GRID_RANDOM)
	if cells.is_empty() or not ResourceLoader.exists(SelectView3D.SELECT_UI):
		print("select stage fade skipped (run make import)")
		return
	var e := Roster.stage_of_cell(cells[0])
	var view := SelectView3D.new()
	root.add_child(view)
	view.set_process(false)
	view.tick()
	view.tick()
	check(GsDepth.brightness == 1.0, "the fighter select's effects at full strength")
	view.show_stage(e, model.stage_path(e))
	var last := 1.0                                    # the factor at the last frame's end
	var mid := 0
	for i in 3000:
		view.tick()
		await process_frame
		check(GsDepth.brightness == last, "the effects follow a frame behind (%f, %f)" % [GsDepth.brightness, last])
		var light: float = view.stage.light
		last = StageLights.gf(view.lights.ev, StageLights.FACTOR_FADE)
		check(last == EeMem.f(light), "channel 0's factor is the stage's light (%f, %f)" % [last, light])
		if view.stage.get("root") == null:
			check(light == 0.0, "dark while it loads")
			continue
		var node: Node3D = view.stage.root
		check(node.visible == (light > 0.0), "drawn from the first light on (%f)" % light)
		if light > 0.0 and light < 1.0:
			mid += 1
			check(StageLights.gf((view.stage.lights as StageLights).ev, StageLights.FACTOR_FADE) == last, "its own light list's factor too")
			if mid == 10:
				# (but for the nodes its own animation fades, StageAnim)
				check(node.find_children("node_*", "GeometryInstance3D", true, false).any(
						func(g: Node) -> bool: return (g as GeometryInstance3D).transparency == 0.0), "opaque while it comes in")
		if light == 1.0:
			break
	check(mid > 30 and view.stage.light == 1.0, "a fade of %d frames to full light" % mid)
	view.hide_stage()
	view.tick()
	view.show_stage(e, model.stage_path(e))
	view.tick()
	view.tick()
	check(GsDepth.brightness == 0.0, "a stage that loads: no light for its effects")
	root.remove_child(view)
	check(GsDepth.brightness == 1.0, "the word is 1 again after the select")
	view.free()
	await process_frame


## Regression: the port put the stage select's RANDOM draw in like a stage cell's; the game's help box holds the loader
## (DAT_00455400 = 1), so the stage never goes in, the curtain stays up and the wind stays the background's (wind_select3.json).
func _stage_held() -> void:
	var model := SelectModel.new()
	var cells := model.available_stage_cells().filter(func(c: int) -> bool: return Roster.STAGE_GRID[c] != Roster.GRID_RANDOM)
	if cells.is_empty() or not ResourceLoader.exists(SelectView3D.SELECT_UI):
		print("select stage hold skipped (run make import)")
		return
	var e := Roster.stage_of_cell(cells[0])
	var view := SelectView3D.new()
	root.add_child(view)
	var wind: StageWind = view.background_run.wind if view.background_run else null
	var para: Variant = wind.para if wind else null
	view.show_stage(e, model.stage_path(e), true)
	var until := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < until and view._status(view.stage.path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		OS.delay_msec(5)
	for i in 30:
		view.stage_step()
	check(not view.stage_in() and view.stage.get("root") == null and view.curtain == 1.0,
			"the held draw %s stays out, the curtain up (%f)" % [e, view.curtain])
	check(wind == null or wind.para == para, "the wind stays the background's (no rebuild from the stage's record)")
	view.show_stage(e, model.stage_path(e))           # the same stage on a stage cell: a move, put in once loaded
	until = Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < until and not view._stage_loaded():
		OS.delay_msec(5)
	check(view.stage_in() and view.stage.get("root") != null, "unheld, it goes in")
	view.close()
	root.remove_child(view)
	view.free()


## A node's transform in its scene (it is not in the tree).
static func _global(n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t
