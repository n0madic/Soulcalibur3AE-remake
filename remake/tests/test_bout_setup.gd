extends SceneTree
## BoutSetup (engine/bout_setup.gd), the viewer's bout from the command line and a scene's handoff; needs no assets.
##
##   godot --headless --path remake --script res://tests/test_bout_setup.gd
##
## Regression: the handoff was the untyped dictionary BoutViewer.picked, read key by key with defaults, so a misspelled key was
## dropped without a word; and the rule "a key the handoff lacks keeps the command line's" lived in the order of two blocks of
## BoutViewer._ready (a fighter or stage switch lost --training's computer side and clock when it broke).  Every field below is in
## one group of `resolve`: a new field without a group fails `_groups`.

var failures := 0

## The fields a handoff always gives (its files, its flow's state, a switch's camera): the command line's never come through.
const FROM_HANDOFF := ["stage", "fighter", "motions", "weapon", "p2_weapon", "weapon_words", "flow", "battle_kind", "run",
	"settings", "ending", "boss", "boss_record", "continuing", "incumbent", "versus", "legend_enter", "legend_need", "legend_hud",
	"stage_id", "has_camera", "cam_yaw", "cam_pitch", "cam_dist", "cam_height", "cam_pan"]
## The kind of bout: a handoff that leaves it unset keeps the command line's.
const KEEP_CLI := ["p2", "p2_motions", "mode", "humans", "legend", "exhibition", "demo", "training"]


func _init() -> void:
	_groups()
	_files()
	_copy()
	_resolve_without_handoff()
	_resolve_keeps_the_kind()
	_resolve_takes_the_handoff()
	_resolve_flow_is_whole()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The script variables of `o`, by name.
static func _fields(o: Object) -> Dictionary:
	var out := {}
	for p in o.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p.name] = o.get(p.name)
	return out


## A value of field `name` unlike its default (`d`).
static func _other(name: String, d: Variant) -> Variant:
	if name == "training":
		return Training.new(250)
	if name == "settings":
		return OperatorSettings.new()
	match typeof(d):
		TYPE_STRING:
			return "res://%s.glb" % name
		TYPE_INT:
			return d + 7
		TYPE_FLOAT:
			return d + 0.5
		TYPE_BOOL:
			return not d
		TYPE_ARRAY:
			return [name]
		TYPE_DICTIONARY:
			return {name: 1}
		TYPE_VECTOR3:
			return d + Vector3(1, 2, 3)
	return null


## Every field is in one group, and every value _other makes differs from the default.
func _groups() -> void:
	var names := _fields(BoutSetup.new()).keys()
	var grouped := FROM_HANDOFF + KEEP_CLI
	for name in names:
		check(grouped.count(name) == 1, "field %s is in one group of resolve (FROM_HANDOFF or KEEP_CLI)" % name)
	for name in grouped:
		check(names.has(name), "group field %s is a field of BoutSetup" % name)
	var d := _fields(BoutSetup.new())
	for name in names:
		var o: Variant = _other(name, d[name])
		check(o != null and o != d[name], "a test value of %s unlike its default" % name)


func _files() -> void:
	var s := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb", "res://w.glb", "res://p.glb", "res://pm.glb", "res://pw.glb")
	check([s.stage, s.fighter, s.motions, s.weapon, s.p2, s.p2_motions, s.p2_weapon]
			== ["res://s.glb", "res://f.glb", "res://m.glb", "res://w.glb", "res://p.glb", "res://pm.glb", "res://pw.glb"],
			"files() sets the seven files")
	var bare := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb")
	var d := _fields(BoutSetup.new())
	var f := _fields(bare)
	for name in d:
		if not name in ["stage", "fighter", "motions"]:
			check(f[name] == d[name], "files() leaves %s at its default" % name)
	check(d.mode == -1 and d.demo == -1 and d.training == null and d.humans.is_empty() and d.continuing == -1 and d.legend_enter == 1,
			"the unset values: mode -1 (GameFlow.MODE_NONE is a mode), demo -1, no training, no humans")


## copy(): equal fields, its own arrays and dictionaries, the same Training and OperatorSettings.
func _copy() -> void:
	var s := BoutSetup.new()
	var d := _fields(s)
	for name in d:
		s.set(name, _other(name, d[name]))
	var c := s.copy()
	var a := _fields(s)
	check(_fields(c) == a, "a copy has every field of the original")
	check(c.training == s.training and c.settings == s.settings, "the flow's Training and settings are shared")
	var before := {}                                    # the original's containers as they were (a's are the same objects)
	for name in a:
		if a[name] is Array or a[name] is Dictionary:
			before[name] = a[name].duplicate(true)
		if a[name] is Array:
			(c.get(name) as Array).append(1)
		elif a[name] is Dictionary:
			(c.get(name) as Dictionary)["x"] = 1
	for name in before:
		check(s.get(name) == before[name], "the copy's %s is its own (the original unchanged)" % name)


func _resolve_without_handoff() -> void:
	var cli := BoutSetup.new()
	check(BoutSetup.resolve(cli, null) == cli, "no handoff: the command line's bout itself")


## A handoff that names only its files (a fighter / stage switch, the select) keeps the command line's kind of bout.
func _resolve_keeps_the_kind() -> void:
	var cli := BoutSetup.new()
	var d := _fields(cli)
	for name in d:
		cli.set(name, _other(name, d[name]))
	var handoff := BoutSetup.files("res://s2.glb", "res://f2.glb", "res://m2.glb")
	var s := BoutSetup.resolve(cli, handoff)
	check(s != handoff and s != cli, "the result is a copy")
	for name in KEEP_CLI:
		check(s.get(name) == cli.get(name), "an unset %s keeps the command line's" % name)
	for name in FROM_HANDOFF:
		check(s.get(name) == handoff.get(name), "%s is the handoff's (%s), not the command line's" % [name, s.get(name)])
	s.versus.append(1)
	s.run["x"] = 1
	check(handoff.versus.is_empty() and handoff.run.is_empty(), "the result's arrays and dictionaries are not the handoff's")


## A handoff that sets the kind of bout (a flow's) replaces the command line's; GameFlow.MODE_NONE (0) and false sides count.
func _resolve_takes_the_handoff() -> void:
	var c := BoutSetup.new()
	c.training = Training.new()
	c.mode = Training.MODE
	c.humans = [true, false]
	c.legend = ViewerArgs.legend_stats("20,1,1,200")
	c.p2 = "res://cli_p2.glb"
	var h := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb", "", "res://h_p2.glb")
	h.mode = GameFlow.MODE_NONE
	h.humans = [false, false]
	h.training = Training.new(250)
	h.legend = ViewerArgs.legend_stats("5,5,5,5")
	var s := BoutSetup.resolve(c, h)
	check(s.mode == GameFlow.MODE_NONE and s.humans == [false, false] and s.training == h.training and s.legend == h.legend
			and s.p2 == "res://h_p2.glb", "a flow's mode (MODE_NONE too), sides, training, stats and P2 replace the command line's")


## Regression: a flow's bout (the arcade's game, the Legend run) took the command line's kind of bout where its handoff left it
## unset, so `--training` made an attract bout a training bout and `--legend=` gave every arcade bout Legend stats.
func _resolve_flow_is_whole() -> void:
	var cli := BoutSetup.new()
	var d := _fields(cli)
	for name in KEEP_CLI:
		cli.set(name, _other(name, d[name]))
	var h := BoutSetup.files("res://s.glb", "res://f.glb", "res://m.glb")
	h.flow = "res://game/arcade.tscn"
	var s := BoutSetup.resolve(cli, h)
	for name in KEEP_CLI:
		check(s.get(name) == d[name], "a flow's bout leaves %s as the flow set it (%s), not the command line's" % [name, s.get(name)])
