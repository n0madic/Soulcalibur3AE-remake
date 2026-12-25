extends SceneTree
## The viewer's command line (viewer/viewer_args.gd, ViewerArgs) on a viewer outside the tree; `default_files` on the viewer
## assets where they are (`make import`), skipped without them.
##
##   godot --headless --path remake --script res://tests/test_viewer_args.gd
##
## Regression: the flags were an `elif` chain in BoutViewer._ready that ignored a misspelled flag or a wrong form (`--swing=on`)
## without a word and could not run without a viewer in the tree.  Every flag of FLAGS must change the bout or the viewer
## (SAMPLES, `_every_flag_works`), and every flag literal the other scenes read must be in OTHER_FLAGS (`_other_scenes`).

const VIEWER := "res://viewer/viewer.gd"
## The scenes besides the viewer that read the same command line.
const OTHER_SCENES := ["res://game/arcade.gd", "res://select/select.gd", "res://game/legend_flow.gd"]
## One use of every flag of ViewerArgs.FLAGS that changes something from the defaults.
const SAMPLES := {
	"--stage": "--stage=res://s.glb", "--fighter": "--fighter=res://f.glb", "--motions": "--motions=res://m.glb",
	"--weapon": "--weapon=res://w.glb", "--p2": "--p2=res://p.glb", "--p2-motions": "--p2-motions=res://pm.glb",
	"--p2-weapon": "--p2-weapon=res://pw.glb", "--legend": "--legend=20,1,1,200", "--exhibition": "--exhibition",
	"--demo": "--demo", "--training": "--training",
	"--clip": "--clip=clip_006", "--time": "--time=0.5", "--yaw": "--yaw=0.6", "--pitch": "--pitch=0.1", "--dist": "--dist=2.5",
	"--height": "--height=0.8", "--pos": "--pos=1,2", "--phase": "--phase=1", "--p2-pad": "--p2-pad=0x200",
	"--record-pads": "--record-pads=user://pads.bin", "--side": "--side=2", "--track": "--track=res://t.csv",
	"--camera": "--camera=bout", "--break": "--break=1", "--wall": "--wall=1", "--breath": "--breath=2",
	"--wall-break": "--wall-break=1", "--value": "--value=4,1", "--voice": "--voice=3,1", "--lang": "--lang=ja",
	"--mech": "--mech=1,2", "--stage-time": "--stage-time=2", "--motion": "--motion=0x1c", "--pad": "--pad=right,a",
	"--pad-frames": "--pad-frames=4", "--screenshot": "--screenshot=user://s.png", "--shot-frames": "--shot-frames=3",
	"--swing": "--swing=off", "--wind": "--wind=off", "--env": "--env=off", "--light": "--light=off", "--grass": "--grass=off",
	"--cascade": "--cascade=off", "--hands": "--hands=off", "--sound": "--sound=off", "--glare": "--glare=off",
	"--face": "--face=off", "--eyes": "--eyes=off", "--ik": "--ik=off", "--filter": "--filter=off",
	"--stage-anim": "--stage-anim=off", "--attacks": "--attacks=off", "--vm": "--vm=off", "--fx": "--fx=off",
	"--look": "--look=off", "--push": "--push=off", "--legs": "--legs=off",
	"--splash": "--splash", "--wall-hit": "--wall-hit", "--twister": "--twister", "--enbu": "--enbu", "--expression": "--expression",
	"--arcade-shadows": "--arcade-shadows",
}

var failures := 0


## The viewer's warnings (Logger): `parse`'s, which start with "viewer: ".
class Warnings extends Logger:
	var lines: Array = []

	func _log_error(_function: String, _file: String, _line: int, code: String, _rationale: String, _editor_notify: bool,
			_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if code.begins_with("viewer: "):
			lines.append(code)


func _init() -> void:
	_every_flag_works()
	_bout_flags()
	_viewer_values()
	_problems()
	_other_scenes()
	_default_files()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## `args` parsed on a fresh viewer: [the BoutSetup, the viewer, the problems]; the caller frees the viewer.
func _parse(args: Array) -> Array:
	var v: BoutViewer = load(VIEWER).new()
	var problems := []
	var s := ViewerArgs.parse(PackedStringArray(args), v, problems)
	return [s, v, problems]


## The script variables of `o` (deep copies of its containers), and those of the viewer's cameras and sound.
static func _state(o: Object) -> Dictionary:
	var out := {}
	for p in o.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var x: Variant = o.get(p.name)
			out[p.name] = x.duplicate(true) if x is Array or x is Dictionary else x
	if o is BoutViewer:
		out["cameras"] = _state((o as BoutViewer).cameras)
		out["audio"] = _state((o as BoutViewer).audio)
	return out


func _every_flag_works() -> void:
	var names := ViewerArgs.FLAGS.keys()
	names.sort()
	var sampled := SAMPLES.keys()
	sampled.sort()
	check(names == sampled, "SAMPLES has one use of every flag of FLAGS")
	var bare := _state(BoutSetup.new())
	for name in SAMPLES:
		var v: BoutViewer = load(VIEWER).new()
		var before := _state(v)
		var problems := []
		var s := ViewerArgs.parse(PackedStringArray([SAMPLES[name]]), v, problems)
		check(problems.is_empty(), "%s parses without a problem: %s" % [SAMPLES[name], problems])
		check(_state(s) != bare or _state(v) != before, "%s changes the bout or the viewer" % SAMPLES[name])
		v.free()
	for a in ViewerArgs.OTHER_FLAGS:
		check(not ViewerArgs.FLAGS.has(a), "%s is the viewer's or another scene's, not both lists'" % a)


## The flags of the bout fill the BoutSetup, not the viewer.
func _bout_flags() -> void:
	var r := _parse(["--stage=res://s.glb", "--fighter=res://f.glb", "--motions=res://m.glb", "--weapon=res://w.glb", "--p2=res://p.glb",
		"--p2-motions=res://pm.glb", "--p2-weapon=res://pw.glb", "--legend=20,1,1,200:5,10,10,0"])
	var s: BoutSetup = r[0]
	var v: BoutViewer = r[1]
	check([s.stage, s.fighter, s.motions, s.weapon, s.p2, s.p2_motions, s.p2_weapon] == ["res://s.glb", "res://f.glb",
			"res://m.glb", "res://w.glb", "res://p.glb", "res://pm.glb", "res://pw.glb"], "the file flags go to the bout")
	check(v.stage_path == BoutViewer.STAGE and v.p2_path == "", "the file flags leave the viewer's members to _apply_setup")
	check(s.legend == [PackedByteArray([20, 1, 1, 200]), PackedByteArray([5, 10, 10, 1])], "--legend=: both sides' stats")
	v.free()
	r = _parse(["--legend", "--exhibition", "--demo"])
	s = r[0]
	check(s.legend.is_empty() and r[2].is_empty(), "a bare --legend is the select's: no stats, no problem")
	check(s.exhibition == EndingScene.SCENE_DEMO_VERSUS and s.demo == EnbuDemo.ATTRACT_FIGHTERS[1], "bare --exhibition / --demo: the defaults")
	r[1].free()
	r = _parse(["--exhibition=0xa0", "--demo=35"])
	check(r[0].exhibition == 0xa0 and r[0].demo == 35, "--exhibition=0xa0 / --demo=35: hexadecimal and decimal")
	r[1].free()
	r = _parse(["--exhibition=", "--demo="])
	check(r[0].exhibition == EndingScene.SCENE_DEMO_VERSUS and r[0].demo == EnbuDemo.ATTRACT_FIGHTERS[1],
			"an empty --exhibition= / --demo= as the bare flag")
	r[1].free()
	r = _parse(["--training"])
	s = r[0]
	check(s.training != null and s.training.setting == Training.SETTING and s.mode == Training.MODE and s.humans == [true, false],
			"--training: the game's Training at ROUND TIME <TRAINING>, training mode, the computer on side 1")
	r[1].free()
	r = _parse(["--training=250"])
	check(r[0].training.setting == 250 and r[0].training.seconds == 250, "--training=250: 250 s")
	r[1].free()


## The viewer's options and their forms.
func _viewer_values() -> void:
	var r := _parse(["--side=2", "--pos=1,2", "--camera=showcase=3", "--motion=0x1c", "--p2-pad=512", "--mech=3,4", "--expression=5",
		"--enbu=0xb", "--pad=right,a", "--lang=en", "--value=4,1", "--value=5,2", "--voice=3,1", "--time=0.5"])
	var v: BoutViewer = r[1]
	check(r[2].is_empty(), "no problem: %s" % [r[2]])
	check(v.side == 1 and v.fighter_pos == Vector3(1, 0, 2) and v.pos_given, "--side=2: side 1; --pos=x,z on the floor")
	check(v.cameras.showcase_request == 3 and v.start_motion == 0x1c and v.p2_pad == 512 and v.mech_values == [3, 4],
			"--camera=showcase=3, --motion=0x1c, --p2-pad=512, --mech=S,P")
	check(v.expression_id == 5 and v.enbu_id == 0xb and v.pad_hold == FighterMotion.PAD_FORWARD | FighterMotion.PAD_A,
			"--expression=5, --enbu=0xb, --pad=right,a")
	check(v.audio.english and v.forced_values == {4: 1, 5: 2} and v.voice_at == [3, 1] and is_equal_approx(v.seek_time, 0.5),
			"--lang=en, --value twice, --voice=I,V, --time")
	v.free()
	r = _parse(["--side=5", "--pos=1,2,3", "--camera=showcase", "--p2-pad=0x200", "--mech=off", "--expression", "--enbu",
		"--camera=panorama=res://t.csv"])
	v = r[1]
	check(v.side == 1 and v.fighter_pos == Vector3(1, 2, 3) and v.cameras.showcase_request == -1 and v.p2_pad == 0x200,
			"--side clamped to P2, --pos=x,y,z, a bare showcase request, a hexadecimal --p2-pad")
	check(v.mech_off and v.mech_values.is_empty() and v.expression_id == 0 and v.enbu_id == 0, "--mech=off, bare --expression / --enbu")
	check(v.cameras.intro_panorama and v.cameras.intro_path == "res://t.csv", "--camera=panorama=<file>")
	v.free()
	r = _parse(["--camera=intro=res://i.csv", "--lang=ja", "--side=1"])
	v = r[1]
	check(not v.cameras.intro_panorama and v.cameras.intro_path == "res://i.csv" and not v.audio.english and v.side == 0,
			"--camera=intro=<file>, --lang=ja, --side=1")
	v.free()
	# Regression: String.get_slice(",", 1) of a value without a comma is the whole value, so --voice=3 played variant 3,
	# --value=4 held value 4 at 4 and --mech=3 spun at 3; the missing second number is 0.
	r = _parse(["--voice=3", "--value=4", "--mech=3"])
	v = r[1]
	check(r[2].is_empty() and v.voice_at == [3, 0] and v.forced_values == {4: 0} and v.mech_values == [3, 0],
			"one number: the second 0 (%s, %s, %s)" % [v.voice_at, v.forced_values, v.mech_values])
	v.free()
	var w: BoutViewer = load(VIEWER).new()             # a test's own setting survives a line that does not name it
	w.vm_on = false
	w.side = 1
	ViewerArgs.parse(PackedStringArray(["--swing=off"]), w)
	check(not w.vm_on and w.side == 1 and not w.swing_on, "the members a line does not name keep their values")
	w.free()


## A flag that is no scene's, or the viewer's in another form, is warned about and left out; another scene's flag is left to it.
func _problems() -> void:
	var line := ["--swing=on", "--splash=1", "--stage", "--nope=1", "--camera=sideways", "--pos=1", "--coins=3", "--cursor=2",
		"--legend", "--pad=a,zz,yy", "--training-side=1"]
	var want := ["--swing=on", "--splash=1", "--stage", "--nope=1", "--camera=sideways", "--pos=1", "--pad=a,zz,yy"]
	var warnings := Warnings.new()
	OS.add_logger(warnings)
	var r := _parse(line)
	var v: BoutViewer = r[1]
	check(r[2] == want, "the problems, in order, each flag once (--pad with two unknown inputs too): %s" % [r[2]])
	check(v.swing_on and not v.splash_at and r[0].stage == "" and not v.pos_given and not v.cameras.bout_cam_on,
			"a flag in a wrong form changes nothing")
	check(r[0].training == null and r[0].mode == -1, "the select's --training-side=1 is no training bout of the viewer's")
	check(v.pad_hold == FighterMotion.PAD_A, "--pad= keeps the inputs it knows")
	v.free()
	# Regression: each viewer load of the arcade's game parses the same line again and warned again at every bout.
	var first := warnings.lines.size()
	r = _parse(line)
	OS.remove_logger(warnings)
	check(first == want.size() and warnings.lines.size() == first and r[2] == want,
			"one warning per flag in the process (%d, then %d more), the problems listed again: %s"
			% [first, warnings.lines.size() - first, warnings.lines])
	r[1].free()


## Every flag the other scenes read is the viewer's (shared) or in OTHER_FLAGS, and OTHER_FLAGS holds no other.
func _other_scenes() -> void:
	var re := RegEx.create_from_string("\"(--[a-z0-9-]+)")
	var seen := {}
	for path in OTHER_SCENES:
		var f := FileAccess.open(path, FileAccess.READ)
		check(f != null, "%s readable" % path)
		if f == null:
			continue
		for line in f.get_as_text().split("\n"):
			if line.strip_edges().begins_with("#"):
				continue
			for m in re.search_all(line):
				seen[m.get_string(1)] = true
	var others := []
	for name in seen:
		if not ViewerArgs.FLAGS.has(name):
			others.append(name)
	others.sort()
	var listed := ViewerArgs.OTHER_FLAGS.duplicate()
	listed.sort()
	check(not seen.is_empty() and others == listed, "OTHER_FLAGS is what the other scenes read: %s vs %s" % [others, listed])


## The command line's files that the flags leave unset: an exhibition's or a demonstration's, else the defaults.
func _default_files() -> void:
	var s := BoutSetup.new()
	ViewerArgs.default_files(s)
	check(s.stage == BoutViewer.STAGE and s.fighter == BoutViewer.FIGHTER and s.motions == ViewerArgs.cli_motions(BoutViewer.FIGHTER, ""),
			"no flags: the default stage, fighter and its pack")
	var demo := EnbuDemo.ATTRACT_FIGHTERS[1]
	var fs := EnbuDemo.files(demo)
	if fs.is_empty():
		print("demonstration files skipped (make import)")
	else:
		s = BoutSetup.new()
		s.demo = demo
		ViewerArgs.default_files(s)
		check(s.fighter == fs.fighter and s.motions == fs.motions and s.weapon == fs.weapon and s.stage == fs.stage,
				"--demo: the demonstration's fighter, small pack, weapon and stage")
		s = BoutSetup.new()
		s.demo = demo
		s.fighter = BoutViewer.FIGHTER
		ViewerArgs.default_files(s)
		check(s.fighter == BoutViewer.FIGHTER and s.weapon == "" and s.motions == fs.motions and s.stage == fs.stage,
				"--demo --fighter: the named fighter on its costume's weapon, the demonstration's pack and stage")
		s = BoutSetup.new()
		s.demo = demo
		s.motions = "res://m.glb"
		s.weapon = "res://w.glb"
		ViewerArgs.default_files(s)
		check(s.fighter == fs.fighter and s.weapon == "res://w.glb" and s.motions == "res://m.glb", "--demo --motions --weapon keep theirs")
	var ex := EndingScene.exhibition_files(EndingScene.SCENE_DEMO_VERSUS)
	if ex.is_empty() or ex.fighter == "" or ex.p2 == "" or ex.stage == "":
		print("exhibition files skipped (make import)")
		return
	s = BoutSetup.new()
	s.exhibition = EndingScene.SCENE_DEMO_VERSUS
	ViewerArgs.default_files(s)
	check(s.fighter == ex.fighter and s.p2 == ex.p2 and s.stage == ex.stage and s.motions == ViewerArgs.cli_motions(ex.fighter, ""),
			"--exhibition: the scene's fighters and stage, P1's own pack")
	s = BoutSetup.new()
	s.exhibition = EndingScene.SCENE_DEMO_VERSUS
	s.fighter = BoutViewer.FIGHTER
	ViewerArgs.default_files(s)
	check(s.fighter == BoutViewer.FIGHTER and s.p2 == ex.p2 and s.stage == ex.stage, "--exhibition --fighter: the named fighter")
