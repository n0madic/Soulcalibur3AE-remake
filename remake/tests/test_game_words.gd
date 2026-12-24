extends SceneTree
## The port's constants against the game's words: a constant whose comment begins with the word it stands for (`# 0x3f38e219`,
## a float32) holds that very float.
##
##   godot --headless --path remake --script res://tests/test_game_words.gd
##
## Regression: 0.72222221 for 0x3f38e219 (the sixth hit spark's scale), 0.0852 for 0x3dae48e7 (the title logo's depth),
## -0.010889999 for 0xbc32674d (the splash sheets' fall) and 1.99 for 0x3fff0000 (the doubled colours), and some twenty that
## missed their word by the last bit.  The knockback's tilts and the frozen breath's directions were rounded decimals: with
## SC3_B03_IMAGE=work/ghidra/b03/sc3game_B03.bin (absolute path) they are compared with the image's tables.

const DIRS := ["res://engine", "res://game", "res://select", "res://viewer"]
const LEAST := 40                           # constants the scan must find, else its pattern broke
const BASE := 0x100000                      # the image's address
const KB_TILT := 0x429c18                   # B03: 16 x (x, y) turns, FUN_001e6928
const KB_STRIDE := 8
const BREATH := 0x3dc610                    # B03: {point, direction, ...} of the frozen breath, 0x30 each
const BREATH_STRIDE := 0x30

var failures := 0


func _initialize() -> void:
	_comments()
	_tables()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func _comments() -> void:
	var line := RegEx.create_from_string("(?m)^\\s*const (\\w+) := (-?[0-9.]+(?:e-?[0-9]+)?) +# 0x([0-9a-f]{8})\\b")
	var seen := 0
	for dir: String in DIRS:
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() != "gd":
				continue
			for r in line.search_all(FileAccess.get_file_as_string(dir.path_join(file))):
				if not r.get_string(2).contains("."):
					continue                                # an integer: the word itself
				seen += 1
				var word := r.get_string(3).hex_to_int()
				check(_bits(r.get_string(2).to_float()) == word, "%s %s is %s, 0x%08x is %.9f" % [file, r.get_string(1), r.get_string(2),
						word, VuTrig.word(word)])
	check(seen >= LEAST, "%d constants with their words" % seen)


func _tables() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path.is_empty():
		print("table check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	if img.size() < KB_TILT - BASE + MotionVM.KB_TILT.size() * KB_STRIDE:
		check(false, "the image at %s" % path)
		return
	for i in MotionVM.KB_TILT.size():
		for k in 2:
			check(_bits(MotionVM.KB_TILT[i][k]) == img.decode_u32(KB_TILT - BASE + i * KB_STRIDE + 4 * k), "the knockback's tilt %d.%d" % [i, k])
	var points: Array = StageBreath.SPECIAL[0].points
	for i in points.size():
		var dir: Vector3 = points[i][1]
		for k in 3:
			check(_bits(dir[k]) == img.decode_u32(BREATH - BASE + 0x10 + i * BREATH_STRIDE + 4 * k), "the breath's direction %d.%d" % [i, k])


func _bits(v: float) -> int:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_float(0, v)
	return b.decode_u32(0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)
