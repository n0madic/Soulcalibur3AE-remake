extends SceneTree
## Tests of the viewer's stage / fighter switch (engine/viewer_catalog.gd, viewer.gd switch_to; skipped without `make import`).
##
##   godot --headless --path remake --script res://tests/test_viewer_catalog.gd
##
## The catalog: names from characters.csv / stage_bgm.csv, the fighter's pack = the first KH11 file of its roster entry (not
## tools/convert.py's 608 + 2 k, which shifts after Hwang), lists in slot order, stepping wraps.
## The switch: the keys , . [ ] reload the viewer scene with the next fighter (and its pack) / stage, the camera and the
## other command-line choices kept.  Regression: the viewer could not change stage or fighter without a restart.

const DIR := "res://assets"
const VIEWER := "res://viewer/viewer.tscn"

var failures := 0
var phase := 0
var frames := 0
var first: Node
var before := {}


func _initialize() -> void:
	_catalog_checks()
	if not FileAccess.file_exists("%s/fighter_0008.glb" % DIR) or ViewerCatalog.list(DIR, "fighter_").size() < 2:
		print("switch checks skipped (run make import with two fighters)")
		_finish()
		return
	change_scene_to_file(VIEWER)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _catalog_checks() -> void:
	check(ViewerCatalog.block_of(8) == 0 and ViewerCatalog.block_of(13) == 0 and ViewerCatalog.block_of(14) == 1, "blocks of slots 8 / 13 / 14")
	check(ViewerCatalog.block_of(188) == 0 and ViewerCatalog.block_of(367) == 29 and ViewerCatalog.block_of(368) == -1, "other voice half")
	check(ViewerCatalog.block_of(74) == 11 and Roster.id_of(11) == 13, "slot 74 = roster row 11, id 13")
	check(Roster.pack_of(11) == 629 and Roster.pack_of(12) == 631, "Xianghua 629, Lizardman 631 (a5_catalog.csv)")
	check(ViewerCatalog.fighter_name("res://assets/fighter_0009.glb") == "%s (0009, costume 1, colour 0)" % Roster.name_of(1), ViewerCatalog.fighter_name("res://assets/fighter_0009.glb"))
	check(ViewerCatalog.fighter_name("res://assets/fighter_0013.glb").ends_with("costume 1, colour 2)"), "colour 2 costume 1")
	var s102 := FightStart.stage_of_slot(102)
	var s21 := FightStart.stage_of_slot(21)
	check(s21.y == 1 and ViewerCatalog.stage_name("res://assets/stage_0102.glb") == "%s (0102)" % Roster.stage_name(s102.x, s102.y),
			ViewerCatalog.stage_name("res://assets/stage_0102.glb"))
	check(ViewerCatalog.stage_name("res://assets/stage_0021.glb") == "%s (0021, layout 1)" % Roster.stage_name(s21.x, 1),
			ViewerCatalog.stage_name("res://assets/stage_0021.glb"))
	check(ViewerCatalog.motions_of("res://assets/fighter_0164.glb", DIR) == "", "Olcadan has no large pack")
	# the bosses' own copies of their donors' packs (tools/convert.py, a5_parse.boss_motions_name); regression: Night Terror played
	# Nightmare's file, exported with Nightmare's weapon layer, and his wings stood in one line ahead of him
	check(ViewerCatalog.boss_pack(0x27, 635) == "motions_0635_39.glb" and ViewerCatalog.boss_pack(0x26, 656) == "motions_0656_38.glb",
			"Night Terror's and Abyss's own packs")
	check(ViewerCatalog.boss_pack(0x11, 635) == "" and ViewerCatalog.boss_pack(0x24, 656) == "", "Nightmare and Zasalamel play their files")
	var nt := "%s/fighter_0176.glb" % DIR
	if ResourceLoader.exists("%s/motions_0635_39.glb" % DIR):
		check(ViewerCatalog.motions_of(nt, DIR) == "%s/motions_0635_39.glb" % DIR, "Night Terror plays his own copy: %s" % ViewerCatalog.motions_of(nt, DIR))
	if ResourceLoader.exists("%s/fighter_0092.glb" % DIR):
		check(ViewerCatalog.motions_of("%s/fighter_0092.glb" % DIR, DIR) == "%s/motions_0635.glb" % DIR, "Nightmare plays 0635")
	var l := PackedStringArray(["a/x_0002.glb", "a/x_0010.glb", "a/x_0031.glb"])
	check(ViewerCatalog.step(l, "a/x_0010.glb", 1) == "a/x_0031.glb" and ViewerCatalog.step(l, "a/x_0031.glb", 1) == "a/x_0002.glb", "step forward wraps")
	check(ViewerCatalog.step(l, "a/x_0002.glb", -1) == "a/x_0031.glb" and ViewerCatalog.step(l, "elsewhere", 1) == "a/x_0002.glb", "step back wraps")
	# regression: a clone without `make import` has no res://assets, whose listing printed an engine error
	check(ViewerCatalog.list("res://no_assets", "stage_").is_empty(), "a missing folder lists nothing")
	var stages := ViewerCatalog.list(DIR, "stage_")
	for i in range(1, stages.size()):
		check(ViewerCatalog.slot_of(stages[i - 1], "stage_") < ViewerCatalog.slot_of(stages[i], "stage_"), "stages in slot order")
	for f in ViewerCatalog.list(DIR, "fighter_"):
		check(ViewerCatalog.motions_of(f, DIR) != "", "every listed fighter has its pack: %s" % f)
	print("catalog: %d stages, %d fighters" % [stages.size(), ViewerCatalog.list(DIR, "fighter_").size()])


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	root.push_input(e)


func _process(_d: float) -> bool:
	if current_scene == null:
		return false
	frames += 1
	if phase == 0 and frames > 3:
		first = current_scene
		before = {"stage": first.stage_path, "fighter": first.fighter_path, "motions": first.motions_path}
		first.cam_dist = 7.5
		first.cam_yaw = 0.3
		_key(KEY_PERIOD)                                        # the next fighter
		phase = 1
		frames = 0
	elif phase == 1 and frames > 3:
		var v := current_scene
		var next := ViewerCatalog.step(ViewerCatalog.list(DIR, "fighter_"), before.fighter, 1)       # the next file: a variant of the same entry or the next entry
		check(v != first and v.fighter_path == next and v.fighter_path != before.fighter, "the next fighter loaded: %s" % v.fighter_path)
		check(v.motions_path == ViewerCatalog.motions_of(v.fighter_path, DIR), "its pack is the catalog's")
		check(v.stage_path == before.stage and is_equal_approx(v.cam_dist, 7.5) and is_equal_approx(v.cam_yaw, 0.3), "the stage and the camera stay")
		check(v.clips.size() > 0 and v.rig.fm != null, "the new fighter runs its motion scripts")
		_key(KEY_COMMA)                                         # and back
		phase = 2
		frames = 0
	elif phase == 2 and frames > 3:
		check(current_scene.fighter_path == before.fighter and current_scene.motions_path == before.motions, "previous fighter returns")
		_key(KEY_BRACKETRIGHT)                                  # the next stage
		phase = 3
		frames = 0
	elif phase == 3 and frames > 3:
		var v := current_scene
		check(v.stage_path != before.stage and v.fighter_path == before.fighter, "the next stage loaded: %s" % v.stage_path)
		check(v.fighter_pos != Vector3.ZERO or v.fighter_yaw != 0.0, "the fighter stands at the new stage's start")
		_motion_checks(v)
		_finish()
	return false


## - / = (and PageUp / PageDown) start the fighter's motion ids in table order (Shift: bank by bank) on channel 0.  Regression: in the VM
## mode the viewer had no way to browse the motions (Left / Right are the pad).
func _motion_checks(v: Node) -> void:
	var ids: PackedInt32Array = v.rig.fm.motion_ids()
	if v.motions_path.ends_with("motions_0608.glb"):              # a5/0608: banks of 497 / 568 / 1327 / 597 (docs/07 5.1)
		check(ids.size() == 2989 and ids[497] == 0x1000 and ids[2988] == 0x3000 + 596, "motion ids of 0608: %d" % ids.size())
	check(ids.size() > 1 and ids[0] == 0, "the table starts at motion 0")
	_key(KEY_PAGEDOWN)
	var a: int = v.motion_pick
	check(ids.has(a) and v.rig.fm.motion(0) & 0xffff == a, "PageDown starts a table motion: 0x%x on 0x%x" % [a, v.rig.fm.motion(0) & 0xffff])
	_key(KEY_EQUAL)                                               # = : the PageDown of keyboards without Page keys
	check(v.motion_pick == ids[ids.find(a) + 1] and v.rig.fm.motion(0) & 0xffff == v.motion_pick, "= : the next id")
	_key(KEY_MINUS)
	check(v.motion_pick == a, "- goes back")
	_key(KEY_PAGEDOWN)
	_key(KEY_PAGEUP)
	check(v.motion_pick == a, "PageDown, PageUp")
	var e := InputEventKey.new()
	e.keycode = KEY_PAGEDOWN
	e.shift_pressed = true
	e.pressed = true
	root.push_input(e)
	check(v.motion_pick == ((a >> 12) + 1) << 12 and v.rig.fm.motion(0) & 0xffff == v.motion_pick, "Shift + PageDown: the next bank 0x%x" % v.motion_pick)
	check(v.pick_motion(-1, true) == (a >> 12) << 12, "Shift + PageUp: back to the first motion of the bank")
	check(v.pick_motion(-1) == ids[-1] or (a >> 12) > 0, "PageUp from motion 0 wraps to the last id")


func _finish() -> void:
	phase = 4                                           # _process goes on while the sounds drain: no second finish
	# regression: the viewer's stage loop voices leaked at the quit; a stop in the quit's own frame left their playbacks alive too
	check(await BoutHarness.drain_sounds(self, root), "the viewer's sounds let go before the quit")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
