extends SceneTree
## The port's constants against the game's words: a constant whose comment begins with the word it stands for (`# 0x3f38e219`,
## a float32) holds that very float.
##
##   godot --headless --path remake --script res://tests/test_game_words.gd
##
## Regression: 0.72222221 for 0x3f38e219 (the sixth hit spark's scale), 0.0852 for 0x3dae48e7 (the title logo's depth),
## -0.010889999 for 0xbc32674d (the splash sheets' fall) and 1.99 for 0x3fff0000 (the doubled colours), and some twenty that
## missed their word by the last bit.  The knockback's tilts and the frozen breath's directions were rounded decimals: with
## SC3_B03_IMAGE=work/ghidra/b03/sc3game_B03.bin (absolute path) they are compared with the image's tables.  The game's compiler
## cuts a decimal's float32 where Godot rounds it (0.1 is 0x3dcccccc there, 0x3dcccccd here), and some tables lie further off
## (0.075 is 0x3d999998 in the petals' shadow): the tables of `_tables` hold the image's own words.  A text whose comment begins
## with its address (`# 0x4c0b70`) is the image's string there: the title's copyright had been typed from the screen, with other
## signs and blanks and without its full stop.

const DIRS := ["res://engine", "res://game", "res://select", "res://viewer"]
const LEAST := 40                           # constants the scan must find, else its pattern broke
const LEAST_TEXTS := 90                     # ... and the texts with their addresses
const BASE := 0x100000                      # the image's address
const KB_TILT := 0x429c18                   # B03: 16 x (x, y) turns, FUN_001e6928
const SLOW := 0x4265b8                      # 9 x (depth, rate), FUN_001e6d10
const BREATH := 0x3dc610                    # {point, direction, -, slot, ...} of the frozen breath, 0x30 each: 2, then 3
const GRASS := 0x464d50                     # the grass blades' row of the sprite configs
const STARTS := 0x422a20                    # 40 x (x, y, z, w, h), 0x14 each
const PROBES := 0x424490                    # 13 x {x, y, z, 1, slot, side, -, -}
const EXTENTS := 0x4246d0                   # 4 x 3 sides x (x, y, z, 1): side 0's points, 0x30 apart, FUN_001bbf20
const TIPS := 0x424770                       # {hand, fighter id}: 2 x 0x31 x 16 bytes, the weapon's reach
const FIGHTER_WIDTH := 0x439120              # the sprite system's width per fighter id
const PETAL := 0x3dc9d0                     # the corners, 0x40 apart
const PETAL_SHADOW := 0x3dca80
const LEAF := 0x3dc740
const SHADOW_CURVE := 0x4be0f8
const LIFE_STOPS := 0x4c4738

var failures := 0


func _initialize() -> void:
	_comments()
	_rounded()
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


## The few decimals the game holds rounded where its compiler cuts the others: they stay the plain decimals.
func _rounded() -> void:
	check(_bits(GsDepth.CONTEXT_ASPECT.x) == 0x3f8ccccd, "the context's x factor is 0x3f8ccccd in every save state")
	check(_bits(StageFx.WIDE) == 0x3f8ccccd, "the flare's width factor, FUN_00159f80 / FUN_0015a340")
	check(_bits(WeaponGlare.SET_FALL) == 0x3e99999a, "the glare's fall, FUN_00298660")


## Every text constant with an address against the image's zero-ended string there (Latin-1, as the port reads the game's bytes).
func _texts(img: PackedByteArray) -> void:
	var line := RegEx.create_from_string("(?m)^\\s*const (\\w+) := (\"(?:[^\"\\\\]|\\\\.)*\") *# (?:\\.\\.\\. )?(?:B03 )?0x([0-9a-f]{6})\\b")
	var seen := 0
	for dir: String in DIRS:
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() != "gd":
				continue
			for r in line.search_all(FileAccess.get_file_as_string(dir.path_join(file))):
				var at := r.get_string(3).hex_to_int() - BASE
				if at < 0 or at >= img.size():
					continue
				seen += 1
				var end := at
				while img[end] != 0:
					end += 1
				var text: String = str_to_var(r.get_string(2))
				var own := PackedByteArray()
				for i in text.length():
					own.append(text.unicode_at(i))
				check(own == img.slice(at, end), "%s %s is %s, the image's %s" % [file, r.get_string(1), text,
						img.slice(at, end).get_string_from_ascii()])
	check(seen >= LEAST_TEXTS, "%d texts with their addresses" % seen)


func _tables() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path.is_empty():
		print("table check skipped (SC3_B03_IMAGE not set)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	if img.size() < SHADOW_CURVE - BASE:
		check(false, "the image at %s" % path)
		return
	_texts(img)
	_row(img, KB_TILT, _flat(MotionVM.KB_TILT), "the knockback's tilts")
	_row(img, SLOW, _flat(MotionVM.SLOW), "the slow-down's depths and rates")
	var at := BREATH
	for case: Dictionary in StageBreath.SPECIAL:
		for p: Array in case.points:
			_row(img, at, _flat([p[0]]), "the breath's point at 0x%x" % at)
			_row(img, at + 0x10, _flat([p[1]]), "the breath's direction at 0x%x" % at)
			check(img.decode_u32(at + 0x24 - BASE) == p[2], "the breath's slot at 0x%x" % at)
			at += 0x30
	_row(img, GRASS + 0x30, _flat([GrassPool.LIFT]), "the blades' lift")
	_row(img, GRASS + 0x40, _flat([GrassPool.GRAVITY]), "the blades' gravity")
	_row(img, GRASS + 0x50, [GrassPool.SPEED, GrassPool.SCALE, GrassPool.HALF], "the blades' speed, scale and size")
	_row(img, GRASS + 0xa8, [GrassPool.WIND, GrassPool.RATE], "the blades' wind and phase rate")
	_row(img, STARTS, _flat(FightStart.STAGE_START), "the stages' starts")
	for i in StagePush.PROBE_OFFSETS.size():
		var o: Array = StagePush.PROBE_OFFSETS[i]
		_row(img, PROBES + 0x20 * i, o.slice(0, 3), "the wall probe %d" % i)
		check(img.decode_u32(PROBES + 0x20 * i + 0x10 - BASE) == o[3] and img.decode_u32(PROBES + 0x20 * i + 0x14 - BASE) == o[4],
				"the wall probe %d's slot and side" % i)
	for t: Array in StagePush.TIPS_SET:
		_row(img, TIPS + 0x10 * (0x31 * t[0] + t[1]), t.slice(2), "the weapon tip of hand %d, fighter %d" % [t[0], t[1]])
	_row(img, FIGHTER_WIDTH, FighterSprites.FIGHTER_WIDTH, "the fighters' widths")
	_corners(img, EXTENTS, 0x30, StagePush.EXTENT_DEFAULTS, "the push extents")
	_corners(img, PETAL, 0x40, Petals.CORNERS, "the petal")
	_corners(img, PETAL_SHADOW, 0x10, Petals.SHADOW_CORNERS, "the petal's shadow")
	_corners(img, LEAF, 0x40, StageFx.LEAF, "the leaf")
	_row(img, SHADOW_CURVE, StageLights.SHADOW_CURVE, "the shadow's curve")
	_row(img, LIFE_STOPS, BoutHud.LIFE_STOPS, "the life bar's stops")


func _corners(img: PackedByteArray, at: int, stride: int, points: Array, what: String) -> void:
	for i in points.size():
		_row(img, at + i * stride, _flat([points[i]]), "%s, point %d" % [what, i])


## The numbers of `values` one after the other: rows and vectors taken apart.
func _flat(values: Array) -> Array:
	var out := []
	for v: Variant in values:
		if v is Vector3:
			out.append_array([v.x, v.y, v.z])
		elif v is Array:
			out.append_array(_flat(v))
		else:
			out.append(v)
	return out


func _row(img: PackedByteArray, at: int, values: Array, what: String) -> void:
	for i in values.size():
		var word := img.decode_u32(at - BASE + 4 * i)
		check(_bits(values[i]) == word, "%s, word %d: %.9f, 0x%08x is %.9f" % [what, i, values[i], word, VuTrig.word(word)])


func _bits(v: float) -> int:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_float(0, v)
	return b.decode_u32(0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)
