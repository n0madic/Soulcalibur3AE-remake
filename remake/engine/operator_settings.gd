class_name OperatorSettings
extends RefCounted
## The operator's settings: the test menu's game options (docs/04 5.1: the 20-byte item records at 0x45f3e0, their value lists and
## default indices; sc3_settings_unpack FUN_00272378 [C] fills the runtime block 0x55bd48 .. 0x55bd71 with the chosen values) and
## the board's area code (DAT_00541db8 & 0x7f), which picks the language.  `write_globals` is FUN_00203b18 [B03, C code]: the boot
## (FUN_00192590) copies the block into the game's words 0x437ef8 .. 0x437f68 and the voice flag DAT_00419e40, which the bout's
## per-mode set-up FUN_001a0868 (Bout.match_setup), the continue, the select and the sound read.  `save_to` / `load_from` keep the
## settings in user://operator.cfg (the remake's stand-in for the board's backup memory).
## The coin settings (Start cost, Continue cost, Free play) are in the remake's own defaults: the coin menu's table is not decoded
## [H]; the remake starts in free play so a keyboard can play.
## BARCODE & PASSWORD is read by nothing ported (scene 0x10's codec and FUN_0029d0d8's flag for it: out of scope).  EVENT MODE's
## readers in B03 (every load of 0x55b765): the versus result code (FUN_001af988, RoundFlow.match_code, which GameFlow's versus
## end reads: `_event_versus_end`), sc3_hud_credit_prompts' join (GameFlow.event_join), sc3_charselect_main's champion keep
## (select/select.gd `keeps_champion`), the password scene and the bookkeeping counter #5 (FUN_0026bb20; out of scope).
## SOUND IN ATTRACT MODE (Bgm.allowed, SoundSE.allowed), CHALLENGER AT LEGEND (CreditPrompts) and HIT COLOR
## (HitSparks: the strong hits' spark kind 1 / 9 and light) are read.  [C code]

const DIFFICULTIES := ["EASY", "NORMAL", "HARD", "VERY HARD", "ULTRA HARD", "EXTREMELY HARD"]
const FIGHT_COUNTS := [1, 2, 3, 4, 5]
const LIFE_BARS := [80, 90, 100, 110, 120]
const ROUND_TIMES := [30, 35, 40, 45, 50, 55, 60]
const TRAINING_TIMES := [200, 250, 300, 400, 500, 600]
const HIT_COLOURS := ["NORMAL", "MILD"]
const COSTS := [1, 2, 3, 4, 5, 6, 7, 8, 9]
const AREA_JAPAN := 0                     # the board's area code whose language entry (table 0x4d5628) is 0: Japanese

# The game's copies (A10 addresses; B03 = A10 - 0x600), FUN_00203b18.
const G_VOICE_ENGLISH := 0x419e40         # DAT_00419e40: (0x55bd55 == 1), the second voice set (docs/04 2.2)
const G_DIFFICULTY := 0x437ef8            # DIFFICULTY LEVEL <STANDARD>: FUN_001a0868's computer level DAT_0041a78c
const G_DIFFICULTY_LEGEND := 0x437efc
const G_ON := 0x437f00                    # always 1
const G_NEUTRAL_GUARD := 0x437f04         # a human's fighter +0x39b8 (FUN_001a0830)
const G_CHANGE_CONTINUE := 0x437f08
const G_CHANGE_VS := 0x437f0c
const G_FIGHT_COUNT := 0x437f10           # the rounds to win (+0x39cc) of the modes without their own
const G_ROUND_TIME := 0x437f14            # the round time limit DAT_0041a6b4 (s)
const G_LIFE_BAR := 0x437f18              # the life rate (%): the maximum life and damage scale (FUN_001ea4d8)
const G_VS_FIGHT_COUNT := 0x437f20        # versus: side 0's rounds to win, +4 side 1's (the same value)
const G_VS_ROUND_TIME := 0x437f28
const G_STAGE_SELECT_VS := 0x437f2c       # versus: also FUN_001a0868's DAT_0041a780 (no reader found)
const G_VS_LIFE_BAR := 0x437f30
const G_ONE := 0x437f4c                   # 1.0
const G_RESO := 0x437f54                  # FUN_00272168: the block's last byte 0x55bd71
const G_VOLUMES := [0x437f58, 0x437f5c, 0x437f60]     # 7 each: the volume levels read as n / 12 by the sound code
const VOLUME := 7
const G_CLEARED := [0x437f34, 0x437f38, 0x437f3c, 0x437f40, 0x437f44, 0x437f48, 0x437f50, 0x437f64, 0x437f68]
const BLOCK_AT := 0x437ef0                # the words above, for a memory map
const BLOCK_SIZE := 0x80
const G_EVENT_MODE := 0x55bd65            # EVENT MODE's byte of sc3_settings_unpack's block, read raw (FUN_001af948's result code)
const G_ATTRACT_SOUND := 0x55bd63         # SOUND IN ATTRACT MODE's byte, read raw by the sound gate FUN_002780f0 (Bgm.allowed)
const G_HIT_COLOUR := 0x55bd66            # HIT COLOR's byte, read raw by FUN_00212978 [B03 FUN_00212490] (HitSparks)
const FLAGS_AT := 0x55bd60                # the block's flag bytes 0x55bd60 .. 0x55bd67, for a memory map
const FLAGS_SIZE := 8

const PATH := "user://operator.cfg"
const SECTION := "game"

var difficulty := 1                       # DIFFICULTY LEVEL <STANDARD> (0x55bd56): index into DIFFICULTIES (NORMAL)
var difficulty_legend := 1                # DIFFICULTY LEVEL <LEGEND> (0x55bd57)
var fight_count := 2                      # FIGHT COUNT <STANDARD> (0x55bd58)
var fight_count_vs := 2                   # FIGHT COUNT <VS GAME> (0x55bd59)
var life_bar := 100                       # LIFE BAR <STANDARD> (0x55bd5a), %
var life_bar_vs := 100                    # LIFE BAR <VS GAME> (0x55bd5b)
var round_time := 40                      # ROUND TIME <STANDARD> (0x55bd5c), s
var round_time_vs := 40                   # ROUND TIME <VS GAME> (0x55bd5d)
var training_time := 300                  # ROUND TIME <TRAINING> (0x55bd5e): DAT_0041a6c0 (Training.setting)
var neutral_guard := false                # NEUTRAL GUARD (0x55bd60)
var character_change := false             # CHARACTER CHANGE AT CONTINUE (0x55bd61)
var character_change_vs := false          # CHARACTER CHANGE AT VS GAME (0x55bd62)
var attract_sound := true                 # SOUND IN ATTRACT MODE (0x55bd63)
var stage_select_vs := false              # STAGE SELECT <VS GAME> (0x55bd64)
var event_mode := false                   # EVENT MODE (0x55bd65)
var hit_colour := 0                       # HIT COLOR (0x55bd66): index into HIT_COLOURS
var challenger_training := true           # CHALLENGER AT TRAINING (0x55bd67)
var challenger_legend := true             # CHALLENGER AT LEGEND (0x55bd68)
var barcode_password := true              # BARCODE & PASSWORD (0x55bd69)
var free_play := true                     # the coin menu's Free play (the remake's default, see above)
var start_cost := 1                       # coins a credit (Start cost)
var continue_cost := 1
var area := 1                             # the board's area code: AREA_JAPAN runs in Japanese, any other in English

# [property, value list (an empty list: a flag)] for load / save; the list checks a loaded value.
const ITEMS := [
	["difficulty", [0, 1, 2, 3, 4, 5]], ["difficulty_legend", [0, 1, 2, 3, 4, 5]],
	["fight_count", FIGHT_COUNTS], ["fight_count_vs", FIGHT_COUNTS], ["life_bar", LIFE_BARS], ["life_bar_vs", LIFE_BARS],
	["round_time", ROUND_TIMES], ["round_time_vs", ROUND_TIMES], ["training_time", TRAINING_TIMES],
	["neutral_guard", []], ["character_change", []], ["character_change_vs", []], ["attract_sound", []],
	["stage_select_vs", []], ["event_mode", []], ["hit_colour", [0, 1]], ["challenger_training", []],
	["challenger_legend", []], ["barcode_password", []], ["free_play", []], ["start_cost", COSTS], ["continue_cost", COSTS],
	["area", [0, 1, 2, 3, 4, 5, 6, 7]],
]


## The language: DAT_0055bd48 = the area's entry of the table 0x4d5628 (0 only for area 0), DAT_0055bd55 = (it != 0) picks the
## English text bank 0x41ed68 over the Japanese 0x41b728 and the English voice set.
func english() -> bool:
	return area != AREA_JAPAN


## FUN_00203b18 into `vm`'s memory (the words must be mapped: Bout maps them), and the bytes of the settings block read raw:
## EVENT MODE, SOUND IN ATTRACT MODE and HIT COLOR.
func write_globals(vm: MotionVM) -> void:
	var m := vm.m
	m.w8(MotionVM.g(G_EVENT_MODE), int(event_mode))
	m.w8(MotionVM.g(G_ATTRACT_SOUND), int(attract_sound))
	m.w8(MotionVM.g(G_HIT_COLOUR), hit_colour)
	m.w32(MotionVM.g(G_VOICE_ENGLISH), 1 if english() else 0)
	m.w32(MotionVM.g(G_DIFFICULTY), difficulty)
	m.w32(MotionVM.g(G_ON), 1)
	m.w32(MotionVM.g(G_NEUTRAL_GUARD), int(neutral_guard))
	m.w32(MotionVM.g(G_CHANGE_CONTINUE), int(character_change))
	m.w32(MotionVM.g(G_CHANGE_VS), int(character_change_vs))
	m.w32(MotionVM.g(G_FIGHT_COUNT), fight_count)
	m.w32(MotionVM.g(G_ROUND_TIME), round_time)
	m.w32(MotionVM.g(G_LIFE_BAR), life_bar)
	m.w32(MotionVM.g(G_VS_FIGHT_COUNT), fight_count_vs)
	m.w32(MotionVM.g(G_VS_ROUND_TIME), round_time_vs)
	m.w32(MotionVM.g(G_STAGE_SELECT_VS), int(stage_select_vs))
	m.w32(MotionVM.g(G_VS_LIFE_BAR), life_bar_vs)
	m.wf(MotionVM.g(G_ONE), 1.0)
	m.w32(MotionVM.g(G_DIFFICULTY_LEGEND), difficulty_legend)
	for a in G_CLEARED:
		m.w32(MotionVM.g(a), 0)
	m.w32(MotionVM.g(G_VS_FIGHT_COUNT) + 4, fight_count_vs)
	m.w32(MotionVM.g(G_RESO), 0)
	for a in G_VOLUMES:
		m.w32(MotionVM.g(a), VOLUME)


## The settings to `path` (ConfigFile); returns the error.
func save_to(path := PATH) -> Error:
	var c := ConfigFile.new()
	for it in ITEMS:
		c.set_value(SECTION, it[0], get(it[0]))
	return c.save(path)


## The settings from `path`: each listed value that is in its item's list (a flag: a bool); the others keep their defaults.
## Returns the file's error (ERR_FILE_NOT_FOUND without one: every default kept).
func load_from(path := PATH) -> Error:
	var c := ConfigFile.new()
	var err := c.load(path)
	if err != OK:
		return err
	for it in ITEMS:
		if not c.has_section_key(SECTION, it[0]):
			continue
		var v: Variant = c.get_value(SECTION, it[0])
		var values: Array = it[1]
		if values.is_empty():
			if v is bool:
				set(it[0], v)
		elif (v is int) and v in values:
			set(it[0], v)
	return OK


## A copy (the flow hands one to each bout).
func copy() -> OperatorSettings:
	var s := OperatorSettings.new()
	for it in ITEMS:
		s.set(it[0], get(it[0]))
	return s
