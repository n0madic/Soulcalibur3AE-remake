extends SceneTree
## Tests of the operator's settings (docs/04 5.1): remake/engine/operator_settings.gd (the defaults, the language, the file, the
## boot's copy FUN_00203b18), remake/engine/bout.gd's match_setup (FUN_001a0868 per game mode: the clock, the rounds, the
## neutral guard FUN_001a0830 and the life rate FUN_001ea4d8) and the game flow's settings (GameFlow.settings).
##
##   godot --headless --path remake --script res://tests/test_operator_settings.gd

const P1 := MotionVM.P1
const P2 := MotionVM.P2
const TMP := "user://test_operator.cfg"

var failures := 0


func _initialize() -> void:
	_defaults()
	_file()
	_globals()
	_standard()
	_life_rates()
	_versus()
	_special_modes()
	_training()
	_legend()
	_flow()
	_parse()
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _bits(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


## A bout in game mode `mode`, P1 the human unless `humans` says otherwise, with settings `s` (the defaults when null).
func _bout(mode: int, humans := [true, false], s: OperatorSettings = null) -> Bout:
	var b := BoutHarness.new_bout()
	b.set_mode(mode)
	b.set_humans(humans)
	if s:
		b.set_settings(s)
	return b


func _defaults() -> void:
	var s := OperatorSettings.new()
	check(OperatorSettings.DIFFICULTIES[s.difficulty] == "NORMAL" and OperatorSettings.DIFFICULTIES[s.difficulty_legend] == "NORMAL",
		"difficulty NORMAL")
	check(s.fight_count == 2 and s.fight_count_vs == 2 and s.life_bar == 100 and s.life_bar_vs == 100, "2 rounds, 100 %")
	check(s.round_time == 40 and s.round_time_vs == 40 and s.training_time == 300, "40 s, training 300 s")
	check(not s.neutral_guard and not s.character_change and not s.character_change_vs and s.attract_sound
		and not s.stage_select_vs and not s.event_mode and s.hit_colour == 0, "the switches' defaults")
	check(s.challenger_training and s.challenger_legend and s.barcode_password, "challengers and passwords on")
	check(s.english(), "an export board runs in English")
	s.area = OperatorSettings.AREA_JAPAN
	check(not s.english(), "area 0 runs in Japanese")


func _file() -> void:
	var s := OperatorSettings.new()
	s.round_time = 60
	s.life_bar_vs = 80
	s.neutral_guard = true
	s.area = 0
	check(s.save_to(TMP) == OK, "saved")
	var t := OperatorSettings.new()
	check(t.load_from(TMP) == OK, "loaded")
	check(t.round_time == 60 and t.life_bar_vs == 80 and t.neutral_guard and t.area == 0 and t.fight_count == 2,
		"the saved values back, the others the defaults")
	var c := ConfigFile.new()
	c.set_value(OperatorSettings.SECTION, "round_time", 41)
	c.set_value(OperatorSettings.SECTION, "fight_count", 5)
	c.set_value(OperatorSettings.SECTION, "neutral_guard", 1)
	c.save(TMP)
	var u := OperatorSettings.new()
	u.load_from(TMP)
	check(u.round_time == 40 and u.fight_count == 5 and not u.neutral_guard, "a value outside its list keeps the default")
	check(OperatorSettings.new().load_from("user://no_such_operator.cfg") == ERR_FILE_NOT_FOUND, "no file: the defaults")
	var d := s.copy()
	check(d != s and d.round_time == 60 and d.neutral_guard and d.area == 0, "a copy")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))


func _globals() -> void:
	var b := BoutHarness.new_bout()
	var vm := b.vm
	check(vm.gs32(OperatorSettings.G_ROUND_TIME) == 40 and vm.gs32(OperatorSettings.G_FIGHT_COUNT) == 2
		and vm.gs32(OperatorSettings.G_LIFE_BAR) == 100 and vm.gs32(OperatorSettings.G_ON) == 1, "the boot copies the defaults")
	var s := OperatorSettings.new()
	s.difficulty = 4
	s.difficulty_legend = 5
	s.fight_count_vs = 4
	s.round_time_vs = 55
	s.life_bar_vs = 110
	s.stage_select_vs = true
	s.neutral_guard = true
	s.area = 0
	b.set_settings(s)
	check(vm.gs32(OperatorSettings.G_DIFFICULTY) == 4 and vm.gs32(OperatorSettings.G_DIFFICULTY_LEGEND) == 5, "the levels")
	check(vm.gs32(OperatorSettings.G_VS_FIGHT_COUNT) == 4 and vm.gs32(OperatorSettings.G_VS_FIGHT_COUNT + 4) == 4,
		"versus: both sides' rounds")
	check(vm.gs32(OperatorSettings.G_VS_ROUND_TIME) == 55 and vm.gs32(OperatorSettings.G_VS_LIFE_BAR) == 110
		and vm.gs32(OperatorSettings.G_STAGE_SELECT_VS) == 1 and vm.gs32(OperatorSettings.G_NEUTRAL_GUARD) == 1, "versus words")
	check(vm.gs32(OperatorSettings.G_VOICE_ENGLISH) == 0, "area 0: the Japanese voice set")
	check(vm.m.f32(MotionVM.g(OperatorSettings.G_ONE)) == 1.0 and vm.gs32(OperatorSettings.G_VOLUMES[2]) == 7, "the fixed words")


func _standard() -> void:
	var b := _bout(GameFlow.MODE_STANDARD)
	b.m.w32(MotionVM.g(RoundFlow.G_LIMIT), 99)
	b.match_setup()
	var m := b.m
	check(b.vm.gs32(RoundFlow.G_LIMIT) == 40 and m.s32(P1 + RoundFlow.NEEDED) == 2 and m.s32(P2 + RoundFlow.NEEDED) == 2,
		"Standard: 40 s, 2 rounds")
	check(b.vm.gs32(Bout.G_ROUNDS_TOTAL) == 4 and b.vm.gs32(Bout.G_LEVEL) == 1, "the rounds' total, the level NORMAL")
	check(m.s32(P1 + Bout.NEUTRAL_GUARD) == 0 and m.s32(P2 + Bout.NEUTRAL_GUARD) == 0, "NEUTRAL GUARD off")
	# LIFE BAR 100: 100 x 0.01f rounds toward zero to 0.99999994, so the maximum is 239.99998 and the scale 1.0000001.
	check(_bits(m.f32(P1 + AttractDirector.MAX_LIFE)) == 0x436fffff and _bits(m.f32(P1 + AttractDirector.DAMAGE_SCALE)) == 0x3f800001,
		"100 %%: max %s scale %s" % [m.f32(P1 + AttractDirector.MAX_LIFE), m.f32(P1 + AttractDirector.DAMAGE_SCALE)])
	check(m.f32(P1 + RoundFlow.LIFE_START) == 240.0 and m.f32(P1 + RoundFlow.LIFE) == 240.0, "the start life 240")
	var s := OperatorSettings.new()
	s.round_time = 60
	s.fight_count = 3
	s.neutral_guard = true
	var c := _bout(GameFlow.MODE_STANDARD, [false, true], s)
	c.match_setup()
	check(c.vm.gs32(RoundFlow.G_LIMIT) == 60 and c.m.s32(P1 + RoundFlow.NEEDED) == 3 and c.m.s32(P2 + RoundFlow.NEEDED) == 3,
		"the settings' 60 s and 3 rounds")
	check(c.m.s32(P1 + Bout.NEUTRAL_GUARD) == 0 and c.m.s32(P2 + Bout.NEUTRAL_GUARD) == 1, "NEUTRAL GUARD for the human alone")
	var a := _bout(GameFlow.MODE_ATTRACT, [false, false], s)
	a.match_setup()
	check(a.vm.gs32(RoundFlow.G_LIMIT) == 60 and a.m.s32(P1 + Bout.NEUTRAL_GUARD) == 0, "the attract takes the Standard words")


## LIFE BAR 80 .. 120: the maximum life, damage scale and start life bit for bit (the rate and the products rounded toward zero,
## the scale 240 / max to the nearest; values computed off-line from the instructions of B03 0x1a0868 / 0x1ea4d8).
func _life_rates() -> void:
	var want := {80: [0x433fffff, 0x3fa00001, 0x43700000], 90: [0x4357ffff, 0x3f8e38e4, 0x436fffff],
		110: [0x4383ffff, 0x3f68ba30, 0x436fffff], 120: [0x438fffff, 0x3f555557, 0x43700000]}
	for pct in want:
		var s := OperatorSettings.new()
		s.life_bar = pct
		var b := _bout(GameFlow.MODE_STANDARD, [true, false], s)
		b.match_setup()
		for f in [P1, P2]:
			var got := [_bits(b.m.f32(f + AttractDirector.MAX_LIFE)), _bits(b.m.f32(f + AttractDirector.DAMAGE_SCALE)),
				_bits(b.m.f32(f + RoundFlow.LIFE_START))]
			check(got == want[pct], "LIFE BAR %d: %s" % [pct, got.map(func(v: int) -> String: return "%08x" % v)])
	var s := OperatorSettings.new()
	s.life_bar = 80
	var b := _bout(GameFlow.MODE_STANDARD, [true, false], s)
	b.match_setup()
	b.m.wf(P1 + RoundFlow.LIFE, 100.0)
	b.round.round_life(P1)
	check(b.m.f32(P1 + RoundFlow.LIFE) == 240.0, "the next round starts at the start life")


func _versus() -> void:
	var s := OperatorSettings.new()
	s.fight_count = 5
	s.round_time = 30
	s.fight_count_vs = 3
	s.round_time_vs = 45
	s.life_bar_vs = 120
	s.stage_select_vs = true
	var b := _bout(GameFlow.MODE_VERSUS, [true, true], s)
	b.m.w32(MotionVM.g(OperatorSettings.G_VS_FIGHT_COUNT) + 4, 1)          # a handicap word (FUN_00203b18 copies the same)
	b.match_setup()
	check(b.vm.gs32(RoundFlow.G_LIMIT) == 45 and b.m.s32(P1 + RoundFlow.NEEDED) == 3 and b.m.s32(P2 + RoundFlow.NEEDED) == 1,
		"versus: ROUND TIME <VS GAME>, each side's rounds")
	check(b.vm.gs32(Bout.G_MATCH_WORDS[0]) == 1 and b.vm.gs32(Bout.G_ROUNDS_TOTAL) == 4 and b.vm.gs32(Bout.G_LEVEL) == 0,
		"versus: DAT_0041a780 = STAGE SELECT, no level")
	check(_bits(b.m.f32(P2 + AttractDirector.DAMAGE_SCALE)) == 0x3f555557, "versus: LIFE BAR <VS GAME>")


func _special_modes() -> void:
	var b := _bout(RoundFlow.MODE_NO_CLOCK)
	b.match_setup()
	check(b.vm.gs32(RoundFlow.G_LIMIT) == -1 and b.m.s32(P1 + RoundFlow.NEEDED) == 1 and b.m.s32(P2 + RoundFlow.NEEDED) == 1,
		"mode 8: one round, no limit")
	check(b.vm.gs32(Bout.G_MATCH_WORDS[0]) == 1 and b.vm.gs32(Bout.G_MATCH_WORDS[1]) == 1, "mode 8's words")
	check(b.m.f32(P1 + AttractDirector.DAMAGE_SCALE) == 1.0 and b.m.f32(P1 + RoundFlow.LIFE_START) == 240.0, "mode 8: rate 1")
	var s := OperatorSettings.new()
	s.neutral_guard = true
	var c := _bout(Bout.MODE_7, [true, false], s)
	for f in [P1, P2]:
		c.m.w32(f + RoundFlow.NEEDED, 7)
	c.match_setup()
	check(c.m.s32(P1 + Bout.NEUTRAL_GUARD) == 0 and c.m.s32(P1 + RoundFlow.NEEDED) == 7 and c.vm.gs32(RoundFlow.G_LIMIT) == -1,
		"mode 7: no guard word, the rounds kept, no limit")
	check(c.m.f32(P1 + AttractDirector.MAX_LIFE) == EeMem.f(AttractDirector.MIN_MAX_LIFE)
		and c.m.f32(P1 + RoundFlow.LIFE_START) < 0.0, "mode 7: the rate -1 (max 0.01, a negative start life)")
	var d := _bout(RoundFlow.MODE_KEEP_LIFE)
	d.match_setup()
	check(d.vm.gs32(RoundFlow.G_LIMIT) == -1 and d.m.s32(P1 + RoundFlow.NEEDED) == RoundFlow.FIGHT_COUNT, "mode 0xf: no limit")


func _training() -> void:
	var b := _bout(Training.MODE)
	var t := Training.new(250)
	b.set_training(t)
	b.match_setup()
	check(b.vm.gs32(RoundFlow.G_LIMIT) == 250 and b.m.s32(P1 + RoundFlow.NEEDED) == Training.ROUNDS
		and b.m.s32(P2 + RoundFlow.NEEDED) == Training.ROUNDS, "training: the time left, 999999 rounds")
	check(b.vm.gs32(Bout.G_MATCH_WORDS[0]) == 1 and b.m.f32(P1 + AttractDirector.DAMAGE_SCALE) == 1.0, "training: rate 1")


func _legend() -> void:
	var s := OperatorSettings.new()
	s.difficulty_legend = 3
	var b := _bout(Legend.MODE, [true, false], s)
	b.m.wf(P1 + AttractDirector.DAMAGE_SCALE, 0.5)
	b.match_setup()
	check(b.vm.gs32(RoundFlow.G_LIMIT) == Legend.CLOCK and b.m.s32(P2 + RoundFlow.NEEDED) == Legend.ROUNDS
		and b.vm.gs32(Bout.G_LEVEL) == 3, "Legend: 50 s, one round, DIFFICULTY <LEGEND>")
	check(b.m.f32(P1 + AttractDirector.DAMAGE_SCALE) == 0.5, "Legend: the life is FUN_00300340's (Bout.legend)")


func _flow() -> void:
	var r := GameRng.new()
	r.seed_all(1)
	var f := GameFlow.new(r)
	f.fight_count = 4
	f.free_play = false
	f.training_time = 500
	f.challenge_training = false
	f.stage_select_vs = true
	check(f.settings.fight_count == 4 and not f.settings.free_play and f.settings.training_time == 500
		and not f.settings.challenger_training and f.settings.stage_select_vs, "the flow's options are the settings'")
	f.settings.start_cost = 2
	check(f.coins_per_credit == 2, "the Start cost")


## Regression: --set took a flag as on only for the literal "on" (yes / 1 turned it off) and a number item through to_int()
## (difficulty=hard saved EASY); now a malformed value is refused (game/arcade.gd parse_option).
func _parse() -> void:
	var arc: GDScript = load("res://game/arcade.gd")
	check(arc.parse_option("neutral_guard=on") == {"name": "neutral_guard", "value": true}, "a flag on")
	check(arc.parse_option("neutral_guard=1") == {"name": "neutral_guard", "value": true}, "a flag on as 1")
	check(arc.parse_option("free_play=OFF") == {"name": "free_play", "value": false}, "a flag off, any case")
	check(arc.parse_option("neutral_guard=yes").is_empty(), "a flag's other value refused")
	check(arc.parse_option("round_time=60") == {"name": "round_time", "value": 60}, "a number of its list")
	check(arc.parse_option("difficulty=hard").is_empty(), "a non-number refused, not 0")
	check(arc.parse_option("round_time=41").is_empty(), "a number outside its list refused")
	check(arc.parse_option("no_such=1").is_empty() and arc.parse_option("round_time").is_empty(), "no such item, no value")
