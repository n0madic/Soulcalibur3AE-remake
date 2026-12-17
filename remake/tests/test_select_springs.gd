extends SceneTree
## The select's previews run their 2ND task (SelectView3D._task_2nd, docs/04 2.2.2 "The previews' 2ND task"): the clip players set
## DAT_00523a20[side] every frame and the select stops the world (SelectPreview.select_globals: the memory profile 0, FUN_001ddbb0
## in the select's set-up), so sc3_fighter_task_2nd_hitreact skips the hit reaction and runs its tail: the fingers' clocks, the
## mechanisms, the face controller and the springs on the wind root at the preview's point, the spawn's reset request settling
## them at the first tail.  The background's and the previewed stage's wind records rebuild one root (the game's singleton
## WindRoot), the arcade's GameFlow.wind_root inside the flow.  Needs the viewer assets (make import).
##
##   godot --headless --path remake --script res://tests/test_select_springs.gd
##
## Regression: the select stepped only the previews' 1ST tasks (Bout.step), so their springs hung in the clip's pose, their faces,
## fingers and mechanisms stood still, and each previewed stage made a wind root of its own beside the background's.

const FRAMES := 20
const IDS := [36, 1, 2, 3, 4, 5, 6, 7, 8, 9]   # the first with springs is tested

var failures := 0


func _initialize() -> void:
	_run.call_deferred()                    # the root is in the tree from the first frame on (the rigs' poses)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	if not ResourceLoader.exists(SelectView3D.SELECT_UI) or not ResourceLoader.exists(SelectView3D._bg_path(SelectView3D.BG_STANDARD)):
		print("select springs skipped (run make import)")
		quit(0)
		return
	_flow_root()
	await _springs()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## Inside the arcade's flow the background's stage takes the flow's root, which the select's init (sc3_scene0b_init_battle_load)
## sets to the scale 1 before any battle: the live boot had no root in the logos, title and mode select (the title's 0778 has
## no wind record) and the select's root blew at 1 (docs/formats/model.md 5.6 "One root for the whole game").
## Regression: the port kept the scale 0 of a new root until a battle, so a select before the first bout had no wind.
func _flow_root() -> void:
	var gf := GameFlow.new()
	GameFlow.current = gf
	check(gf.wind_root.scale == StageWind.SCALE_NEW and gf.wind_root.sample(Vector3(0, 1, 2)) == Vector3.ZERO,
			"before the select (logos, title, mode select) the root blows nothing")
	var view := SelectView3D.new()
	check(view.ok and view.background_run.wind == gf.wind_root and gf.wind_root.para != null,
			"the background's record rebuilds the flow's wind root")
	check(gf.wind_root.scale == StageWind.SCALE_SELECT and StageWind.SCALE_SELECT == 1.0,
			"the select's init sets the root's scale to 1")
	gf.wind_root.scale = 0.2                    # a battle load's start left its scale: the next select sets 1 again
	var again := SelectView3D.new()
	check(gf.wind_root.scale == 1.0, "every select's init sets the scale")
	again.close()
	again.free()
	GameFlow.current = null
	view.close()
	view.free()


func _springs() -> void:
	var model := SelectModel.new()
	var view := SelectView3D.new()
	root.add_child(view)
	view.set_process(false)                 # the frames below are stepped one by one
	var m := view.bout.m
	check(view.bout.vm.gs16(MotionVM.G_MODE) == 0 and not view.bout.round.world_runs(),
			"the select's globals: the memory profile 0, the world stopped")
	var d: Dictionary = view.sides[0]
	for id in IDS:
		var a := model.files_of(id, 0, id)
		if a.motions == "":
			continue
		view.show_side(0, id, 0, a.w, a.fighter, a.motions, a.weapon, false)
		var until := Time.get_ticks_msec() + 120000
		while Time.get_ticks_msec() < until and not view._loaded(d):
			OS.delay_msec(5)
		if d.rig and (d.rig as FighterRig).swing:
			break
	var rig: FighterRig = d.rig
	if rig == null or rig.swing == null:
		print("select springs: no preview with springs (run make import)")
		view.close()
		root.remove_child(view)
		view.free()
		return
	var fm: FighterMotion = d.fm
	check(m.s32(fm.f + FighterMotion.F_SPRING_RESET) == 1, "the spawn's reset request waits for the first tail")
	check(rig.swing.springs.all(func(sp) -> bool: return sp.P == Vector3.ZERO), "no spring pass before the first tick")
	var count := m.s32(fm.f + 0x4388)
	var root_wind := view.background_run.wind
	for i in FRAMES:
		var want := root_wind.sample(Vector3(m.f32(fm.f + 0x4450), m.f32(fm.f + 0x4454), m.f32(fm.f + 0x4458)))
		check(SelectPreview.wind_at(root_wind, fm) == want, "the preview's wind: the root at its point +0x4450")
		view.tick()
		await process_frame
	check(m.s32(fm.f + FighterMotion.F_SPRING_RESET) == 0, "the first tail took the reset request")
	check(m.s32(fm.f + 0x4388) == count + FRAMES, "the tail ran every frame (+0x4388: %d)" % (m.s32(fm.f + 0x4388) - count))
	check(rig.swing.springs.any(func(sp) -> bool: return sp.P != Vector3.ZERO), "the springs ran (their particles placed)")
	# Regression: FighterRig.pose() left the helper bones for the viewer's world slots' pass, which the select does not run, so
	# the previews' helper bones never moved.  pose() sets them (FighterRig.defer_helpers is the viewer's): posing them again
	# from the last pose changes nothing.
	check(rig.helpers != null and not rig.helpers_due, "the preview has helper bones, none left due")
	var poses := func() -> Array:
		var out := []
		for i in rig.skeleton.get_bone_count():
			out.append(rig.skeleton.get_bone_pose(i))
		return out
	var drawn: Array = poses.call()
	rig.helper_frame()
	check(poses.call() == drawn, "the preview's helper bones stand as its last pose sets them")
	check(root_wind.scale == StageWind.SCALE_BATTLE and root_wind.para != null,
			"outside the flow the background's root blows at the bout's scale")
	var cells := model.available_stage_cells().filter(func(c: int) -> bool: return Roster.STAGE_GRID[c] != Roster.GRID_RANDOM)
	if not cells.is_empty():
		var e := Roster.stage_of_cell(cells[0])
		view.show_stage(e, model.stage_path(e))
		var until := Time.get_ticks_msec() + 120000
		while Time.get_ticks_msec() < until and not view._stage_loaded():
			OS.delay_msec(5)
		var run: StageRun = view.stage.get("run")
		check(run != null and run.wind == root_wind and not run.step_wind,
				"the previewed stage's record rebuilds the background's root, which the background steps")
		var p := Vector3(0.5, 0.0, 0.5)
		check(view._spring_floor(p) == run.floors.floor_at(p.x, p.z)[0], "the springs' floor: the previewed stage's table")
		view.hide_stage()
	check(view._spring_floor(Vector3(0.5, 0.0, 0.5)) == view.background_run.floors.floor_at(0.5, 0.5)[0],
			"the springs' floor without a previewed stage: the flat fallback")
	# the select's floor gates read 0 in every mode's fighter select (wind_select1 .. 3.json, docs/04 2.2.2 "Checked live"):
	# FUN_001bea40's flat 0 inside +-15 m
	for q in [Vector3(0.5, 0.0, 0.5), Vector3(-0.31, 0.0, 1.31), Vector3(14.0, 0.0, -14.0)]:
		check(view._spring_floor(q) == 0.0, "the select's floor at %s is the flat 0 (%f)" % [q, view._spring_floor(q)])
	view.close()
	root.remove_child(view)
	view.free()
