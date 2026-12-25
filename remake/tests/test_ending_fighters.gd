extends SceneTree
## The Standard ending with every fighter as the human (docs/03 2.4.1 "The ending's scene"): the scene's script routes the event id
## 75 / 76 through each fighter's own motion pack (query 4004 -> NEXT_MOTION 0x1161 .. 0x1163), so the clip a pack ends up on is the
## pack's, not the scene's.  Each of the roster's fighters (first costume) stands as P1 against the final opponent of the scene
## (Abyss with a3 0x4b, Night Terror with 0x4c) and the scene runs from phase 0x19's frame 0: the human must end on the scene's
## clip 0x3003 and the opponent on 0x3002 (0x4b) / 0x3004 (0x4c: Night Terror's own; a human Night Terror ends on it too), with no
## command or query the port lacks, and (the whole scene with SC3_ENDING_ALL=1) the scene must end at phase frame 742 with both
## fighters' positions finite.  The ported routes of the game's 28 fighters are the pack scripts' own [C code]; the game's are the
## same in the three captured runs (tests/test_ending.gd: Zasalamel and Taki in 0x4b, Mitsurugi in 0x4c).
##
##   godot --headless --path remake --script res://tests/test_ending_fighters.gd
##   SC3_ENDING_ALL=1 godot --headless --path remake --script res://tests/test_ending_fighters.gd     # the whole scene for each
##
## Needs the viewer assets (make import); skipped without ending_0075.glb / ending_0076.glb.

const ASSETS := "res://assets/"
const P1 := MotionVM.P1
const P2 := MotionVM.P2
const CLIP_HUMAN := 0x3003
const CLIP_COMPUTER := 0x3002             # scene 0x4b's opponent
const CLIP_NIGHT_TERROR := 0x3004         # scene 0x4c's opponent, and Night Terror as the human
const QUICK_FRAMES := 24                  # the chain 0x1000 -> .. -> 0x1162 / 0x1163 is settled in the first steps, the clips play on
const WHOLE_FRAMES := 800

var failures := 0
var holder: Node3D
var routes := {}                          # human clip -> [fighters]


func _initialize() -> void:
	for f in ["ending_0075.glb", "ending_0076.glb"]:
		if not ResourceLoader.exists(ASSETS + f):
			print("ending fighters test skipped (no %s: run make import)" % f)
			quit(0)
			return
	holder = Node3D.new()
	root.add_child(holder)
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	var whole := OS.get_environment("SC3_ENDING_ALL") == "1"
	var bh := BoutHarness.new(holder)
	var humans := PackedStringArray()
	for p in ViewerCatalog.list(ASSETS, "fighter_"):
		if Roster.variant_of_slot(ViewerCatalog.slot_of(p, "fighter_")) == 0:
			humans.append(p)
	check(humans.size() >= 27, "the roster's fighters are there (%d)" % humans.size())
	for final_id in [StandardRun.ABYSS, StandardRun.NIGHT_TERROR]:
		var scene := EndingScene.scene_of(final_id)
		var boss := "%s/fighter_%04d.glb" % [ASSETS.trim_suffix("/"), Roster.char_slot(final_id, 0)]
		if not ResourceLoader.exists(boss) or ViewerCatalog.motions_of(boss, ASSETS) == "":
			print("scene 0x%x skipped (no %s)" % [scene, boss.get_file()])
			continue
		for p in humans:
			_one(bh, scene, final_id, p, boss, whole)
			await process_frame
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func _one(bh: BoutHarness, scene: int, final_id: int, human: String, boss: String, whole: bool) -> void:
	var who := ViewerCatalog.fighter_name(human)
	var slot := ViewerCatalog.slot_of(human, "fighter_")
	var id := Roster.id_of(ViewerCatalog.block_of(slot))
	var t := bh.bout([human.get_file(), ViewerCatalog.motions_of(human, ASSETS).get_file()],
			[boss.get_file(), ViewerCatalog.motions_of(boss, ASSETS).get_file()], 2.0)
	var bt: Bout = t[0]
	var m := bt.m
	bt.set_mode(1)
	bt.legs_on = false
	bt.set_humans([true, false])
	m.w16(P1 + 0x2320, id)
	m.w16(P2 + 0x2320, final_id)
	var a := EndingScene.assets(scene)
	check(not a.is_empty(), "scene 0x%x: its assets" % scene)
	if a.is_empty():
		BoutHarness.free_bout(t)
		return
	var r := bt.round
	var e := EndingScene.new(r, scene, a.event)
	for k in 2:
		(t[1 + k] as FighterRig).set_event_clips(e.frames, a.lib, a.extras)
	r.screen = ScreenFade.new()
	bt.on_event = e.command
	r.arm_ending(e)
	r.set_phase(EndingScene.PHASE)
	var before: Dictionary = bt.vm.unknown.duplicate()
	var limit := WHOLE_FRAMES if whole else QUICK_FRAMES
	var frames := 0
	while not r.ending_over and frames < limit:
		BoutHarness.tick(t, 0, 0)
		frames += 1
	var clip := func(f: int) -> int: return m.s16(f + MotionVM.F_PLAYERS + 2) & 0xffff
	var mine: int = clip.call(P1)
	var theirs: int = clip.call(P2)
	var want_mine := CLIP_NIGHT_TERROR if id == StandardRun.NIGHT_TERROR and scene == EndingScene.SCENE_NIGHT_TERROR else CLIP_HUMAN
	var want_theirs := CLIP_NIGHT_TERROR if scene == EndingScene.SCENE_NIGHT_TERROR else CLIP_COMPUTER
	var added := {}
	for k in bt.vm.unknown:
		if not before.has(k):
			added[k] = bt.vm.unknown[k]
	if mine != want_mine or theirs != want_theirs or not added.is_empty():
		print("  %s, scene 0x%x: clips 0x%x / 0x%x, unknown %s" % [who, scene, mine, theirs, added])
	check(mine == want_mine, "%s, scene 0x%x: the human plays the scene's clip 0x%x (0x%x)" % [who, scene, want_mine, mine])
	check(theirs == want_theirs, "%s, scene 0x%x: the opponent plays 0x%x (0x%x)" % [who, scene, want_theirs, theirs])
	check(added.is_empty(), "%s, scene 0x%x: nothing the port lacks (%s)" % [who, scene, added])
	for f in [P1, P2]:
		var pos := Vector3(m.f32(f + 0x4420), m.f32(f + 0x4424), m.f32(f + 0x4428))
		check(is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z), "%s, scene 0x%x: finite position" % [who, scene])
	if whole:
		check(r.ending_over and bt.vm.gs32(RoundFlow.G_PHASE_TIME) == 742, "%s, scene 0x%x: the scene ends at 742" % [who, scene])
	routes[mine] = routes.get(mine, []) + [who]
	BoutHarness.free_bout(t)
