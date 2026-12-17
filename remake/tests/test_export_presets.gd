extends SceneTree
## Tests of remake/export_presets.cfg: the presets the Makefile exports by name exist on their platforms, and no Android preset
## is runnable (regression: with one, Godot 4.7.2's Android export kills adb's server as each export ends, the editor setting
## export/android/shutdown_adb_on_exit, and a wireless phone dropped after every `make android*`).
##
##   godot --headless --path remake --script res://tests/test_export_presets.gd

const PRESETS := {"Desktop pack": "macOS", "Android": "Android", "Android bench": "Android", "Android bench, no game": "Android",
		"iOS": "iOS"}

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _initialize() -> void:
	var cfg := ConfigFile.new()
	check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	var found := {}
	for section in cfg.get_sections():
		if not section.begins_with("preset.") or section.ends_with(".options"):
			continue
		var name := str(cfg.get_value(section, "name", ""))
		var platform := str(cfg.get_value(section, "platform", ""))
		found[name] = platform
		if platform == "Android":
			check(not bool(cfg.get_value(section, "runnable", false)), "Android preset %s is not runnable" % name)
	for name: String in PRESETS:
		check(found.get(name, "") == PRESETS[name], "preset %s on %s (%s)" % [name, PRESETS[name], found.get(name, "missing")])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
