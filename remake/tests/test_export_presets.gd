extends SceneTree
## Tests of remake/export_presets.cfg: the presets the Makefile exports by name exist on their platforms, each packs the files the
## game reads raw and leaves the tests and add-ons out, the macOS app is signed (an unsigned arm64 binary does not start), the
## Linux and Windows pck stays beside the binary (about 2 GB), and no Android preset is runnable (regression: with one, Godot
## 4.7.2's Android export kills adb's server as each export ends, the editor setting export/android/shutdown_adb_on_exit, and a
## wireless phone dropped after every `make android*`).
##
##   godot --headless --path remake --script res://tests/test_export_presets.gd

const PRESETS := {"macOS": "macOS", "Linux": "Linux", "Windows Desktop": "Windows Desktop", "Android": "Android",
		"Android bench": "Android", "Android bench, no game": "Android", "iOS": "iOS"}
const INCLUDE_FILTER := "assets/sounds/*, assets/ai/*, assets/data/*"
const EXCLUDE_FILTER := "tests/*, addons/*"
const CODESIGN_AD_HOC := 1                     # macOS codesign/codesign: Built-in (ad-hoc only)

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
		check(cfg.get_value(section, "include_filter", "") == INCLUDE_FILTER, "preset %s packs the raw files" % name)
		check(cfg.get_value(section, "exclude_filter", "") == EXCLUDE_FILTER, "preset %s leaves tests and add-ons out" % name)
		var options := section + ".options"
		if platform == "Android":
			check(not bool(cfg.get_value(section, "runnable", false)), "Android preset %s is not runnable" % name)
		elif platform == "macOS":
			check(int(cfg.get_value(options, "codesign/codesign", 0)) == CODESIGN_AD_HOC, "preset %s signs the app" % name)
		elif platform == "Linux" or platform == "Windows Desktop":
			check(not bool(cfg.get_value(options, "binary_format/embed_pck", true)), "preset %s keeps the pck beside" % name)
	for name: String in PRESETS:
		check(found.get(name, "") == PRESETS[name], "preset %s on %s (%s)" % [name, PRESETS[name], found.get(name, "missing")])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
