extends SceneTree
## Tests of remake/engine/game_flow.gd (GameFlow: the arcade's scene manager, docs/03 2.2 - 2.4.1).
##
##   godot --headless --path remake --script res://tests/test_game_flow.gd
##
## The boot chain and the attract loop with the game's lengths (setup 180, CRI 181, Project Soul 180, title 660 frames, the ranking
## screen's 2100 / 900 frames by page, NAMCO 240, each with its goto's delay: 60 after CRI, else 30), the attract bouts (the rotation fighter on its home stage, the Legend bosses of
## ranks 3, 2, 1 on Chaos, kinds 1 / 2, the rotation skipping a fighter that cannot play and counting its laps), the join (a start
## with a credit, the coin count, free play), the mode select (the centre item first, left / right wrapping, no commit before frame
## 30, the 20-second timer committing the highlight), a game's end through scene 0x10 back to the ranking screen and the music and
## sounds outside the bouts (docs/05 5.1 "The music outside the battle") and the screen's fades over the scenes (docs/05 3.3);
## the pad's bits and keyboard maps in the leaf engine/pad.gd (Pad), which the screens' constants take instead of GameFlow's.

var failures := 0


func _initialize() -> void:
	_boot()
	_skip_setup()
	_attract()
	_rotation()
	_console_attract()
	_join()
	_event_join()
	_menu()
	_usage()
	_game_end()
	_music()
	_weapon_words()
	_music_continue()
	_music_scenes()
	_screen_fades()
	_select_curtain()
	_logos_title()
	_pad()
	await process_frame                                # the root enters the tree after _initialize returns
	_title_view()
	_arcade_exit()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)



## Pad: GameFlow's pad bits are its aliases; the two keyboard pads map the same nine bits; the screens' constants refer to Pad
## (a constant cycle through GameFlow left the scripts alive at test_legend_name_entry's exit).
func _pad() -> void:
	check([GameFlow.PAD_UP, GameFlow.PAD_DOWN, GameFlow.PAD_LEFT, GameFlow.PAD_RIGHT, GameFlow.PAD_A, GameFlow.PAD_B, GameFlow.PAD_K,
			GameFlow.PAD_G, GameFlow.PAD_START, GameFlow.PAD_BUTTONS] == [0x2000, 0x1000, 0x800, 0x400, 0x200, 0x100, 0x20, 0x40,
			0x8000, 0x3a0], "GameFlow's pad bits are Pad's")
	var bits := [Pad.UP, Pad.DOWN, Pad.LEFT, Pad.RIGHT, Pad.A, Pad.B, Pad.K, Pad.G, Pad.START]
	for keys in [Pad.P1_KEYS, Pad.P2_KEYS]:
		check(keys.size() == 9 and keys.values() == bits, "a keyboard pad maps the nine bits once (%s)" % [keys.values()])
	check(Pad.P1_KEYS[KEY_Z] == Pad.A and Pad.P1_KEYS[KEY_1] == Pad.START and Pad.P2_KEYS[KEY_Y] == Pad.A
			and Pad.P2_KEYS[KEY_2] == Pad.START, "P1: Z is A, 1 Start; P2: Y is A, 2 Start")
	check(LegendResult.PAD_START == Pad.START and LegendChange.PAD_BUTTONS == Pad.BUTTONS
			and LegendNameEntry.PAD_PRESS == [Pad.B, Pad.A], "the Legend screens take Pad's bits")

func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The sides' weapon words after a bout's load (GameFlow.load_weapon_words, docs/04 2.2.1 "Captured values"): index 0 on both
## sides from the boot, whatever the costumes; a computer's Olcadan loads weapon 7 on his side, which every later fighter there
## carries (the attract's P1).  Regression: a human's Olcadan carried the select's k & 1 with +0x235c 7; the load gives him his
## pick's weapon 7 in both words, as a computer's (reload_standard1.json).
func _weapon_words() -> void:
	var f := _flow()
	check(f.weapon_index == [0, 0], "the boot: index 0 on both sides")
	check(f.load_weapon_words([1, 0x24]) == [[0, 0], [0, 0]], "the fighters carry the sides' index, not k & 1")
	check(f.load_weapon_words([Roster.RANDOM_ID, 2]) == [[7, 7], [0, 0]], "Olcadan loads weapon 7")
	check(f.load_weapon_words([3, 4]) == [[7, 7], [0, 0]], "side 1 carries 7 from then on")
	check(f.load_weapon_words([5, Roster.RANDOM_ID]) == [[7, 7], [7, 7]] and f.weapon_index == [7, 7], "and on side 2")


func _flow() -> GameFlow:
	var r := GameRng.new()
	r.seed_all(0x123)
	return GameFlow.new(r)


const IDLE := [0, 0]


## The select's exit (FUN_00264ac8): the curtain closes (the narrator's line 13), the select waits for it closed, then the battle
## starts at once without a dim (sc3_scene_start(8, 0)); a second choice while it closes changes nothing; the battle load opens
## it (ScreenFade.stop_curtain).
func _select_curtain() -> void:
	var f := _flow()
	_until_open(f, GameFlow.TITLE)
	_press(f, 0, GameFlow.PAD_START)
	_until(f, GameFlow.MODE_SELECT)
	f.start_mode(GameFlow.MODE_VERSUS)
	_until(f, GameFlow.LOAD)
	f.take_sounds()
	f.select_done({"p1": 1, "k1": 0, "p2": 2, "k2": 0, "stage": 6})
	check(f.next_scene < 0 and f.curtain.state() != Curtain.State.CLOSING and f.bgm.status != Bgm.STOPPED,
			"the choice itself changes nothing: the exit's first frame is the next (regression: the exit began at once)")
	f.select_done({"p1": 3, "k1": 0, "p2": 4, "k2": 0, "stage": 7})
	check(f.select_exit.get("p1") == 1, "a second choice while it closes is ignored")
	f.step(PackedInt32Array(IDLE))
	check(f.curtain.state() != Curtain.State.CLOSING and not f.select_closed(), "state 0: the select's picture is copied first")
	f.step(PackedInt32Array(IDLE))
	check(f.next_scene < 0 and f.curtain.state() == Curtain.State.CLOSING and not f.select_closed(), "state 1: the curtain closes")
	check(f.take_sounds().has(Vector3i(BattleText.SOUND_SUB0, Curtain.LINE, 0)), "sub-bank 0's entry 13 (FUN_0027c8c8)")
	var n := 2 + _until(f, GameFlow.BATTLE)
	# closed at its 29th step; the select (the scene's update, before the tasks in the port [L]) sees it the frame after and the
	# battle starts the next (sc3_scene_start's delay 0)
	check(n == GameFlow.SELECT_EXIT_FRAMES and n == 32 and f.curtain.state() == Curtain.State.CLOSED and f.curtain.word == Curtain.CLOSED_WORD,
			"the battle two frames after the curtain closed (%d frames)" % n)
	check(f.screen.brightness == 1.0 and not f.screen.dimming, "sc3_scene_start(8, 0): no dim")
	check(f.take_launch().get("p2") == 2 and f.select_exit.is_empty(), "the first choice's bout")
	f.screen.stop_curtain()                           # the battle load's FUN_001f1bf8
	for _i in 40:
		f.step(PackedInt32Array(IDLE))
	check(not f.curtain.alive and f.curtain.word == Curtain.CLOSED_WORD, "the battle load opens it; a stop writes no -2")


## Steps until `scene` starts (or `limit` steps); -> the steps taken.
func _until(f: GameFlow, scene: int, limit := 10000, held := IDLE) -> int:
	for n in limit:
		if f.scene == scene and f.next_scene < 0:
			return n
		f.step(PackedInt32Array(held))
	return -1


## Steps until `scene` runs and takes a start (a logo or attract scene's fade in covers it at first: FUN_001a61f8).
func _until_open(f: GameFlow, scene: int, limit := 20000) -> int:
	var n := _until(f, scene, limit)
	while CreditPrompts.fade_busy(f.screen) and n < limit:
		f.step(PackedInt32Array(IDLE))
		n += 1
	return n


func _press(f: GameFlow, side: int, bits: int) -> void:
	var held := [0, 0]
	held[side] = bits
	f.step(PackedInt32Array(held))
	f.step(PackedInt32Array(IDLE))


func _boot() -> void:
	var f := _flow()
	var order := [GameFlow.SETUP, GameFlow.ADX, GameFlow.PSOUL, GameFlow.TITLE]
	var lengths := [0, GameFlow.SETUP_FRAMES, GameFlow.ADX_FRAMES, GameFlow.PSOUL_FRAMES]
	var delays := [0, GameFlow.FADE, GameFlow.ADX_FADE, GameFlow.FADE]   # the gotos' delays (sc3_scene_goto(.., 0x1e / 0x3c))
	for i in order.size():
		var n := _until(f, order[i])
		check(n >= 0, "boot: scene 0x%x reached" % order[i])
		if i > 0:                                             # a scene runs its length and its goto's delay, then the next starts
			var want: int = lengths[i] + delays[i] + (ScreenFade.DIM_TAIL if delays[i] > 0 else 0)
			check(absi(n - want - 2) <= 1, "boot: scene before 0x%x ran %d steps, want about %d" % [order[i], n, want])
	check(f.previous == GameFlow.PSOUL, "the title follows Project Soul")


func _attract() -> void:
	var f := _flow()
	_until(f, GameFlow.TITLE)
	var n := _until(f, GameFlow.BATTLE)
	# regression: the port counted the 660 frames from after the goto's dim, which the game's counter includes
	check(absi(n - (GameFlow.TITLE_FRAMES - GameFlow.TITLE_DIM + 2 + GameFlow.KEY_ON_FRAMES + GameFlow.FADE + ScreenFade.DIM_TAIL)) <= 1,
			"title: 660 frames with the dim before it, then the dummy sound's and the fade before the attract bout, got %d" % n)
	check(f.mode == GameFlow.MODE_ATTRACT, "the attract bout's mode is 9")
	var b := f.take_launch()
	check(b.get("kind") == "bout" and b.battle_kind == GameFlow.KIND_ROTATION, "the first attract bout is the rotation's (kind 1)")
	check(b.p1 == GameFlow.ROTATION[0] and b.p2 != b.p1, "P1 is the rotation's first fighter, P2 another")
	check(b.stage == Roster.home_stage(b.p1), "the rotation bout is fought on P1's home stage")
	check(b.k1 >= 0 and b.k1 < Roster.variants(b.p1) and b.k2 >= 0 and b.k2 < Roster.variants(b.p2), "costumes within the variants")
	check(f.take_launch().is_empty(), "a launch is taken once")
	check(f.stage_word == b.stage and f.ranking_stage() == b.stage, "the bout's stage is the ranking screen's (DAT_00419688)")
	f.bout_done({})
	n = _until(f, GameFlow.RANKING)
	check(n >= 0 and f.mode == GameFlow.MODE_NONE, "the attract bout's end -> the ranking screen")
	check(f.ranking_frames() == GameFlow.RANKING_LONG, "the first page (LEGEND CHARACTERS) runs 2100 frames")
	# regression (2026-12-22): the page waited 5 black frames more for its sheet, which the game loads during the goto's dim
	check(f.ranking_time() == 0 and f.screen.mode == ScreenFade.FROM_COLOR, "the page is set up and fades in from the dim's end")
	n = _until(f, GameFlow.NAMCO)
	check(absi(n - (GameFlow.RANKING_LONG + 1) - GameFlow.FADE - ScreenFade.DIM_TAIL - 1) <= 1,
			"the page ends past its length (counted from the set-up) and its goto's fade, got %d" % n)
	check(f.page == 1 and f.ranking_frames() == GameFlow.RANKING_SHORT, "the exit steps the page; LEGEND MODE runs 900 frames")
	n = _until(f, GameFlow.ADX)
	check(absi(n - GameFlow.NAMCO_FRAMES - GameFlow.FADE - ScreenFade.DIM_TAIL - 2) <= 1, "NAMCO's 240 frames and the fade, got %d" % n)
	_until(f, GameFlow.BATTLE)
	b = f.take_launch()
	check(b.battle_kind == GameFlow.KIND_BOSS and b.boss == 3 and b.stage == GameFlow.BOSS_STAGE, "the second bout: the rank-3 boss on Chaos")
	f.stage_word = 0x32
	check(f.ranking_stage() == 1, "a stage id past 0x19 (the title's) shows stage 1 (FUN_0019b9e8)")
	# regression: the ranking screen lost the stage's layout (after a versus on 0291, the Labyrinth's dark layout 1, it showed 0284)
	# and, with the select's files, the stage itself
	f.launch = {"kind": "bout", "picked": BoutSetup.files("res://assets/stage_0291.glb", "f", "m")}
	f.take_launch()
	check(f.stage_word == 0x110 and f.ranking_stage() == 0x110 and Roster.stage_of_code(f.ranking_stage()) == Vector2i(16, 1)
			and TitleView.stage_path(0x110) in ["", "res://assets/stage_0291.glb"], "a picked bout's stage and layout, word %x" % f.stage_word)
	f.launch = {"kind": "bout", "picked": BoutSetup.files("s", "f", "m")}
	f.take_launch()
	check(f.stage_word == 0x110, "a file of no stage leaves the word")
	f.stage_word = GameFlow.BOSS_STAGE
	var bosses := []
	for _i in 4:
		f.attract_bout()
		var l := f.take_launch()
		if l.battle_kind == GameFlow.KIND_BOSS:
			bosses.append(l.boss)
	check(bosses == [2, 1], "the bosses count 3, 2, 1: got %s" % [bosses])
	check(f.boss == 3, "after rank 1 the count starts at 3 again")



## `skip_setup` (the arcade entry's): the boot goes straight to the ADX logo, scene 2 never runs, and the rest of the boot is the same.
func _skip_setup() -> void:
	var f := _flow()
	f.skip_setup = true
	var seen := {}
	for _i in 2000:
		f.step(PackedInt32Array([0, 0]))
		seen[f.scene] = true
		if f.scene == GameFlow.TITLE:
			break
	check(not seen.has(GameFlow.SETUP), "skip_setup: the setup screen never runs")
	check(seen.has(GameFlow.ADX) and seen.has(GameFlow.PSOUL) and f.scene == GameFlow.TITLE, "skip_setup: the logos and the title follow the boot")


## The screen's fades over the scenes (ScreenFade, docs/05 3.3): the gotos' dims, the scenes' fades in, phase 9's fade out.
func _screen_fades() -> void:
	var f := _flow()
	var idle := PackedInt32Array([0, 0])
	f.step(idle)                                       # BOOT -> SETUP at once
	f.step(idle)
	check(f.scene == GameFlow.SETUP and f.screen.mode == ScreenFade.FROM_COLOR, "the setup fades in from black")
	f.step(idle)
	check(f.screen.shown == 1.0 and f.screen.brightness == 1.0, "its first frame drawn black under the full brightness")
	while f.scene == GameFlow.SETUP and f.next_scene < 0:
		f.step(idle)
	check(f.next_scene == GameFlow.ADX and f.fade == GameFlow.FADE and f.screen.dimming, "the setup's goto dims over 30 frames")
	var last := 1.0
	var falling := true
	var steps := 0
	while f.next_scene >= 0:
		f.step(idle)
		steps += 1
		if f.next_scene >= 0:
			falling = falling and (f.screen.brightness < last or f.screen.brightness == 0.0)
			last = f.screen.brightness
	check(falling and steps == GameFlow.FADE + ScreenFade.DIM_TAIL,
			"the brightness falls every frame of the goto's delay, then the black's frames (regression 2026-12-25: the scene started %d early)"
			% (GameFlow.FADE + ScreenFade.DIM_TAIL - steps))
	check(f.scene == GameFlow.ADX and f.screen.mode == ScreenFade.FROM_COLOR and f.screen.level == 1.0 and not f.screen.dimming,
			"the ADX logo fades in from black once the dim is over")
	while f.scene == GameFlow.ADX and f.next_scene < 0:
		f.step(idle)
	check(f.frame == GameFlow.ADX_FRAMES + 1 and f.fade == GameFlow.ADX_FADE, "the ADX logo's goto: past frame 0xb4, a 60-frame dim")
	while f.scene != GameFlow.TITLE:
		f.step(idle)
	check(f.screen.mode == 0 and f.screen.brightness == 0.0, "the title stays black while its stage loads")
	while f.title_time() < 1:                          # the step whose update ran the title's time 0
		f.step(idle)
	check(f.screen.mode == ScreenFade.FROM_COLOR and f.screen.color == Color(0, 0, 0) and f.screen.level == 1.0,
			"the title fades in from the dim's black the frame its stage is in")
	f.scene = GameFlow.BATTLE                          # phase 9 fades to black, then scene 0x10 fades in from it
	f.mode = GameFlow.MODE_STANDARD
	f.in_game = true
	f.phase = GameFlow.PHASE_GAME_OVER
	f.phase_frame = 0
	f.step(idle)
	check(f.screen.mode == ScreenFade.TO_COLOR and f.screen.rate == ScreenFade.f(1.0 / GameFlow.GAME_OVER_FADE), "phase 9: to black in 30 frames")
	while f.scene != GameFlow.PASSWORD:
		f.step(idle)
	check(f.screen.mode == ScreenFade.FROM_COLOR and f.screen.level == 1.0, "scene 0x10 fades in from black")


## The logos and the title (sc3_scene1d / 24 / 0d / 06 updates, docs/03 2.2): each logo's picture slot (none on the title), Project
## Soul's jingle at its frame 0, the narrator's lines at NAMCO's frame 0x1e and the title's TITLE_VOICE frames after its stage is in
## (+ 1 in English, none without SOUND IN ATTRACT MODE), the lines each scene's update draws, the title's TM bar only after 72
## frames, the copyright at most 560 wide.
func _logos_title() -> void:
	var idle := PackedInt32Array(IDLE)
	var f := _flow()
	var fonts := f.text.font.ok
	f.settings.attract_sound = true
	_until(f, GameFlow.ADX)
	check(f.picture() == 0x2e, "the CRI ADX logo is a2 slot 0x2e")
	_until(f, GameFlow.PSOUL)
	check(f.picture() == 0x60, "the Project Soul logo is a2 slot 0x60")
	f.step(idle)
	check(f.frame == 1 and f.bgm.file == Bgm.JINGLE_FILE and f.bgm.memory and is_equal_approx(f.bgm.volume, 1.0),
			"Project Soul's frame 0 plays the jingle from memory at the level 1.0")
	_until(f, GameFlow.TITLE)
	check(f.picture() == -1 and f.title_time() == 0, "the title has no picture; its time runs from the end of the dim")
	var sounds := []
	var bar_at := -1
	while f.title_time() < GameFlow.TITLE_VOICE + 20:
		var t := f.title_time()                        # the time this step's update runs at
		f.step(idle)
		sounds.append_array(f.take_sounds())
		if t == 0 and fonts:
			check(not f.scene_draws.is_empty(), "the title draws its texts from the frame its stage is in")
		if bar_at < 0 and _glyphs(f.scene_draws).any(func(r: Rect2) -> bool: return r.position.is_equal_approx(GameFlow.TITLE_BAR)):
			bar_at = t
	var line := GameFlow.VOICE_TITLE + (1 if f.settings.english() else 0)
	check(sounds.count(Vector3i(BattleText.SOUND_NARRATOR, line, 0)) == 1, "the title's narrator line 0x%x once: %s" % [line, sounds])
	if fonts:
		check(bar_at == GameFlow.TITLE_BAR_AFTER + 1, "the TM bar from the title's frame 73 on: %d" % bar_at)
		var w := f.text.font.advance(SysFont.State.new(), GameFlow.copyright_text(f.text.font, SysFont.State.new())).x
		check(w > 0.0 and w <= GameFlow.COPYRIGHT_WIDTH + 0.5, "the copyright fits 560: %.2f" % w)
		check(GameFlow.copyright_text(f.text.font, SysFont.State.new()).begins_with("$P1$z0.835821/0.835821/\\1995 "),
				"the copyright's text and scale as in the game's memory at the title: %s" % GameFlow.copyright_text(f.text.font, SysFont.State.new()))
		var drawn := _glyphs(f.scene_draws).filter(func(r: Rect2) -> bool: return absf(r.get_center().y - GameFlow.COPYRIGHT_AT.y) < 12.0)
		var left: float = drawn.map(func(r: Rect2) -> float: return r.position.x).min()
		var right: float = drawn.map(func(r: Rect2) -> float: return r.position.x).max()      # the full stop's place
		check(left > 38.0 and left < 42.0 and right > 585.0 and right < 600.0,
				"the drawn copyright is 560 wide, the logo's letter spacing not in it (%.1f .. %.1f)" % [left, right])
	else:
		print("title text checks skipped (no sys_font.glb)")
	f.goto(GameFlow.NAMCO, 0)
	_until(f, GameFlow.NAMCO)
	check(f.picture() == 0x30, "the namco logo is a2 slot 0x30")
	check(GameFlow.NAMCO in GameFlow.WIDE_PICTURES and GameFlow.PSOUL in GameFlow.WIDE_PICTURES
			and GameFlow.ADX not in GameFlow.WIDE_PICTURES and GameFlow.RESULTS not in GameFlow.WIDE_PICTURES,
			"FUN_001eab38's logos are art for a 16:9 screen, ADX's and the parchments are not")
	var src: Rect2 = BoutHud.on_screen(BoutHud.widened(Rect2(Vector2.ZERO, BoutHud.SCREEN)), Rect2(0, 0, 640, 448))[1]
	check(is_equal_approx(src.position.x, 320.0 - 320.0 / BoutHud.WIDE_ART) and is_equal_approx(src.size.x, 640.0 / BoutHud.WIDE_ART)
			and src.position.y == 0.0 and src.size.y == 448.0, "such a picture shows its middle 514 of 640 columns (%s)" % src)
	sounds = []
	for _i in GameFlow.NAMCO_VOICE + 2:
		f.step(idle)
		sounds.append_array(f.take_sounds())
	line = GameFlow.VOICE_NAMCO + (1 if f.settings.english() else 0)
	check(sounds == [Vector3i(BattleText.SOUND_NARRATOR, line, 0)], "NAMCO's narrator line 0x%x at its frame 0x1e: %s" % [line, sounds])
	if fonts:
		var rows := {}
		for r in _glyphs(f.scene_draws):
			rows[r.position.y] = true
		check(rows.size() == 2 and is_equal_approx(rows.keys().max() - rows.keys().min(), 20.0), "NAMCO's two lines 20 apart: %s" % [rows.keys()])
	f.settings.attract_sound = false                   # FUN_00277b38: silent in the scenes 6 / 0xd / 0xa / 0x24 without the setting
	f.settings.area = OperatorSettings.AREA_JAPAN
	f.goto(GameFlow.NAMCO, 0)
	_until(f, GameFlow.NAMCO)
	sounds = []
	for _i in GameFlow.NAMCO_VOICE + 2:
		f.step(idle)
		sounds.append_array(f.take_sounds())
	check(sounds.is_empty(), "no narrator line without SOUND IN ATTRACT MODE: %s" % [sounds])


## The glyphs' destination rects of the text runs among `draws` (BattleText.draws entries).
static func _glyphs(draws: Array) -> Array:
	var out := []
	for d in draws:
		if d.has("text"):
			for q in d.text.quads:
				out.append(q[0])
	return out


static func _dark(eye: Vector3, dir: Vector3) -> Array:
	var out := []
	out.resize(GameFlow.TITLE_DIM)
	out.fill(Transform3D(Basis.looking_at(dir, Vector3.UP), eye))
	return out


## The title's clouds after the dark frames' `cameras`: node 231's / 232's UV steps are the title's frames + `n231` / `n232`.
func _clouds(cameras: Array, n231: int, n232: int) -> void:
	var v := TitleView.new()
	root.add_child(v)
	v.lead(GameFlow.TITLE_LEAD, cameras)
	var seen := 0
	for want in [12, 71]:
		while v.frames < want:
			v.tick()
		for e in (v.stage.tex as StageTex).uv:
			var name := str((v.stage.anim as StageAnim).nodes[e.index].name) if e.index >= 0 else ""
			if name in ["node_0231", "node_0232"]:
				seen += 1
				var steps: float = e.v[0] / (0.03 if name == "node_0231" else 0.02) * 59.94
				check(absf(steps - (want + (n231 if name == "node_0231" else n232))) < 0.01, "%s after %d frames: %f steps" % [name, want, steps])
	check(seen == 6, "the clouds' UV animations are there (%d)" % seen)
	v.queue_free()


## The title's stage (game/title_view.gd) on the converted stage 50: its view loads, looks from TITLE_EYE at TITLE_TARGET, and
## its node animation steps.
func _title_view() -> void:
	if TitleView.stage_path() == "":
		print("title view check skipped (no stage_0778.glb: make import)")
		return
	var v := TitleView.new()
	root.add_child(v)
	check(v.ok, "the title's stage loads")
	var cam := v.camera.transform
	check(cam.origin.is_equal_approx(GameFlow.TITLE_EYE) and (-cam.basis.z).is_equal_approx((GameFlow.TITLE_TARGET - GameFlow.TITLE_EYE).normalized()),
			"the FreeCamera looks from (0, 1, 5) at (0, 1, 0)")
	# regression (2026-12-22): the clouds' UVs (node 231 at 0.03 a second, 232 at 0.02) ran 15 frames ahead of the logo's
	# animation, then never: the frames before the title show the last bout's GameCamera, and the clouds in its view step.  The
	# game's floats: 231 alone since the boot (states at 90 / 118 / 119: 104 / 132 / 133 steps, 232's 89 / 117 / 118), both or
	# none after a bout (captures: 14 or 0 at time 0; states at 12 / 71 / 127: 11 / 70 / 126)
	for t: Array in [[TitleView.dark_cameras({}), 14, -1],
			[_dark(Vector3(-0.375, 1.336, 5.06), Vector3(0.015, -0.048, -0.999)), 14, 14],
			[_dark(Vector3(0.012, 1.271, -3.879), Vector3(0.07, -0.048, 0.996)), -1, -1]]:
		_clouds(t[0], t[1], t[2])
	v.lead(GameFlow.TITLE_LEAD, TitleView.dark_cameras({}))
	check(v.frames == 0, "the stage's frames before the title are not the title's")
	check(v.camera.transform.is_equal_approx(cam), "the dark frames leave the title's camera")
	for want in [12, 71, 127]:
		while v.frames < want:
			v.tick()
		check(is_equal_approx((v.stage.anim as StageAnim).node_weight(231), {12: 0.028736, 71: 0.279355, 127: 0.636609}[want]),
				"the clouds' weight as the state's: %f" % (v.stage.anim as StageAnim).node_weight(231))
	check(v.frames == 127, "the stage steps once a tick")
	# regression (2026-11-28): StageAnim queues its animals' cries and smokes for the host, which the title (and the ranking's
	# panorama) never cleared: the queues grew for as long as the view lived; now its StageRun takes them (without the
	# arcade's flow the cry is dropped: no gate, no buses)
	var anim := v.stage.anim as StageAnim
	var run := v.stage.run as StageRun
	anim.sounds.append([0, Vector3.ZERO])
	anim.smokes.append({s = StageAnim.FLOCK_OUT_DUST, life = StageAnim.FLOCK_DUST_LIFE, p = Vector3.ZERO, v = Vector3.ZERO,
			colour = Color.WHITE})
	v.tick()
	check(anim.sounds.is_empty() and anim.smokes.is_empty() and run.dropped == 1 and run.played == 0,
			"the tick takes the stage's sound and smoke requests (dropped %d, played %d)" % [run.dropped, run.played])
	check(v.target() == GameFlow.TITLE_TARGET, "the sounds are heard toward the FreeCamera's look-at point")
	root.remove_child(v)
	v.free()


func _rotation() -> void:
	var f := _flow()
	f.can_play = func(id: int) -> bool: return id != GameFlow.ROTATION[1]
	var b := f.rotation_bout()
	check(b.p1 == GameFlow.ROTATION[0] and b.p2 != GameFlow.ROTATION[1], "P2 is never a fighter that cannot play")
	check(f.rotation == 2, "the rotation skips a fighter that cannot play: at %d" % f.rotation)
	f.rotation = GameFlow.ROTATION.size() - 1
	f.step_rotation()
	check(f.rotation == 0 and f.laps == 1, "the rotation wraps and counts a lap")


## The console's attract step 2 (GameFlow.console_attract): off, the arcade's two bouts in turn and no step 2; on, every third
## bout is step 2 in the console's order (the exhibition, then the demonstrations of 0x24, 0x23, 0x22; FUN_0019c4d8's lap at the
## wrap gives the next costumes); the exhibition steps the rotation (rand & 0xf) - 1 times (FUN_0019c2f0); both end in the NAMCO
## logo, the demonstration at once, the exhibition after its fade; both are attract games (the attract's sound, a join open).
func _console_attract() -> void:
	var f := _flow()
	check(not f.console_attract, "the console's step 2 is off by default")
	var kinds := []
	for _i in 6:
		f.attract_bout()
		var l := f.take_launch()
		kinds.append(l.battle_kind)
		check(l.mode == GameFlow.MODE_ATTRACT and not l.has("demo") and not l.has("exhibition"), "off: the arcade's bouts only")
	check(kinds == [1, 2, 1, 2, 1, 2] and f.demo_index == 0, "off: rotation and boss in turn: %s" % [kinds])
	f = _flow()
	f.console_attract = true
	var steps := []
	for i in 12:
		var rot := f.rotation
		var laps := f.laps
		var r := f.rng.copy()
		f.attract_bout()
		var l := f.take_launch()
		if i % 3 != 2:
			check(l.mode == GameFlow.MODE_ATTRACT and l.battle_kind == [1, 2][i % 3], "on: bout %d is the arcade's" % i)
			continue
		steps.append(l.p1 if l.mode == GameFlow.MODE_DEMO else -1)
		if l.mode == GameFlow.MODE_EXHIBITION:
			check(l.battle_kind == GameFlow.KIND_EXHIBITION and l.p1 == 0x0c and l.p2 == 0x0d and l.exhibition == 0xa1
					and l.stage == Roster.home_stage(0x0c) and l.k1 == laps % 2 and l.k2 == laps % 2, "the exhibition: Kilik vs Xianghua in mode 0x13 on his stage: %s" % [l])
			var n := maxi((r.rand() & 0xf) - 1, 0)
			var want := (rot + n) % GameFlow.ROTATION.size()
			check(f.rotation == want and f.laps == laps + int(rot + n >= GameFlow.ROTATION.size()),
					"the exhibition steps the rotation %d times: %d -> %d" % [n, rot, f.rotation])
		else:
			check(l.battle_kind == EnbuDemo.KIND and l.demo == l.p1 and not l.has("p2") and l.stage == EnbuDemo.stage_of(l.p1)
					and l.w1 == EnbuDemo.WEAPON
					and l.k1 == (f.demo_laps - int(f.demo_index == 0)) % 2,
					"the demonstration of 0x%x: mode 10, P1 alone, the lap's costume: %s" % [l.p1, l])
	check(steps == [-1, 0x24, 0x23, 0x22], "step 2's order: the exhibition, 0x24, 0x23, 0x22: %s" % [steps])
	check(f.demo_index == 0 and f.demo_laps == 1, "the index wraps and counts a lap")
	# the costumes of step 2: the first two in turn, as the console's laps show (console_enbu_2.json; regression: the third lap took k 2)
	f.demo_laps = 2
	f.laps = 2
	var costumes := []
	for i in 4:
		var l := f.console_step()
		costumes.append([l.k1, l.get("k2", -1)])
	check(costumes == [[0, 0], [0, -1], [0, -1], [0, -1]], "the third lap is in the first costume again: %s" % [costumes])
	check(GameFlow.console_costumes(0x0c) == 2 and GameFlow.console_costumes(0x0e) == 2, "two costumes of a fighter with more variants")
	var g := _flow()                                    # --console-attract=all: more demonstrations after the exhibition
	g.console_attract = true
	g.demo_fighters = [0x24, 0x23, 0x22, 0x01, 0x26]
	var order := []
	for _i in 7:
		var b := g.console_step()
		order.append(int(b.get("demo", -1)))
	check(order == [-1, 0x24, 0x23, 0x22, 0x01, 0x26, -1] and g.demo_index == 1 and g.demo_laps == 1,
			"all: the exhibition, then every listed demonstration, then a lap: %s" % [order])
	var h := _flow()                                    # --demo-reel: every attract bout is step 2's, each end the next at once
	h.console_attract = true
	h.demo_reel = true
	h.demo_fighters = [0x24, 0x01]
	h.attract_bout()
	var reel := []
	var between := []
	for _i in 5:
		_until(h, GameFlow.BATTLE)
		var l := h.take_launch()
		reel.append(int(l.get("demo", -1)))
		check(h.mode == int(l.mode) and h.bgm.attract, "the reel's bout %d: an attract game of its mode" % reel.size())
		h.bout_done({})
		between.append(h.next_scene)
	check(reel == [-1, 0x24, 0x01, -1, 0x24] and between.all(func(s: int) -> bool: return s == GameFlow.BATTLE)
			and h.fade == GameFlow.FADE and h.launch.get("demo", -1) == 0x01 and h.demo_laps == 2,
			"the reel: the exhibition, each demonstration, a lap, every end straight into the next bout (the sixth, 0x01, waiting): %s %s"
			% [reel, between])
	_reel_overlay()
	var b := _flow()                                    # the reel's browse (Left / Right): the piece before or after the playing one
	b.console_attract = true
	b.demo_reel = true
	b.demo_fighters = [0x24, 0x01]
	check(not b.reel_step(1), "no browse outside a piece of the reel")
	b.attract_bout()
	var browsed := []
	for by in [1, 1, 1, -1, -1, -1, -1, 0]:              # 0: the piece's own end
		_until(b, GameFlow.BATTLE)
		var l := b.take_launch()
		browsed.append([int(l.get("demo", -1)), b.demo_laps])
		check(by == 0 or b.reel_step(by), "browse %d from piece %d" % [by, browsed.size()])
		b.bout_done({})
	_until(b, GameFlow.BATTLE)
	browsed.append([int(b.take_launch().get("demo", -1)), b.demo_laps])
	check(browsed == [[-1, 0], [0x24, 0], [0x01, 1], [-1, 1], [0x01, 1], [0x24, 0], [-1, 0], [0x01, 1], [-1, 1]],
			"the browse (each piece with the lap its step left): forward over a lap, back over it, back from lap 0's exhibition to its last piece, then its own end: %s" % [browsed])
	f.weapon_index = [7, 0]
	check(f.load_weapon_words([0x24, 0x24], [EnbuDemo.WEAPON, -1]) == [[1, 1], [0, 0]]
			and f.weapon_index == [1, 0], "a set-up's own weapon word loads that WEAP file: the side's index")
	for m in [GameFlow.MODE_DEMO, GameFlow.MODE_EXHIBITION]:
		f.attract_bout()
		_until(f, GameFlow.BATTLE)
		f.take_launch()
		f.mode = m
		f._words()
		check(f.bgm.attract and CreditPrompts.rule(f, 0) == CreditPrompts.Rule.OPEN, "mode 0x%x: an attract game, a join open" % m)
		f.bout_done({})
		check(f.next_scene == GameFlow.NAMCO and f.mode == GameFlow.MODE_NONE
				and f.fade == (0 if m == GameFlow.MODE_DEMO else GameFlow.EXHIBITION_FADE),
				"mode 0x%x ends in the NAMCO logo (%x after %d)" % [m, f.next_scene, f.fade])


## The reel's pieces carry none of the credit overlay's lines (regression: PRESS P1/P2 START in turn with DEMONSTRATION, and under
## --coins CREDIT(S) n, lay over the demonstrations; the exhibition's scene has the overlay's gate off but for its load); the same
## pieces of the console's attract keep them, a start joins from the reel, and the game after it has its prompts.
func _reel_overlay() -> void:
	var texts := func(f: GameFlow) -> Array:                # the overlay's lines a frame draws, over both turns of its 64 frames
		var out := []
		for _i in 2 * (CreditPrompts.BLINK_MASK + 1):
			f.step(PackedInt32Array(IDLE))
			if not f._overlay_runs.is_empty():
				for it in f.prompts.items:
					if not out.has(it.text):
						out.append(it.text)
		return out
	var demo := TextBank.shared().text(BattleText.TEXT + CreditPrompts.T_DEMO, "")
	for free in [true, false]:
		for reel in [true, false]:
			var f := _flow()
			f.free_play = free
			f.console_attract = true
			f.demo_reel = reel
			f.demo_fighters = [0x24]
			for m in [GameFlow.MODE_EXHIBITION, GameFlow.MODE_DEMO]:
				f.attract_count = 2                             # the console's step 2, with the reel or without
				f.attract_bout()
				_until(f, GameFlow.BATTLE)
				f.take_launch()
				check(f.mode == m and f.reel_piece() == reel, "mode 0x%x: a piece of the reel: %s" % [m, reel])
				var seen: Array = texts.call(f)
				if reel:
					check(seen.is_empty(), "the reel's mode 0x%x, free play %s: no line of the overlay (%s)" % [m, free, seen])
				elif f.text.font.ok:
					check(seen.has(demo) and seen.has("PRESS P1/P2 START" if free else CreditPrompts.INSERT)
							and seen.has("CREDIT(S) 0") != free, "the console's attract, mode 0x%x, free play %s: its lines (%s)" % [m, free, seen])
			if not reel:
				continue
			f.bout_done({})
			f.step(PackedInt32Array(IDLE))
			check(f.screen.dimming and f._overlay_runs.is_empty(), "none under the dim into the next piece")
			_until(f, GameFlow.BATTLE)
			f.free_play = true
			_press(f, 0, GameFlow.PAD_START)
			check(f.in_game and f.next_scene == GameFlow.MODE_SELECT and not f.reel_piece(), "a start joins from the reel")
			_until(f, GameFlow.MODE_SELECT)
			if f.text.font.ok:
				check(not texts.call(f).is_empty(), "the joined game has its prompts")


func _join() -> void:
	var f := _flow()
	f.free_play = false
	_until_open(f, GameFlow.TITLE)
	_press(f, 0, GameFlow.PAD_START)
	check(f.next_scene < 0 and not f.in_game, "no credit: the start does nothing")
	f.step(PackedInt32Array(IDLE), PackedInt32Array([0, 2]))
	check(f.credits[1] == 2, "coins count per side")
	_press(f, 1, GameFlow.PAD_START)
	check(f.in_game and f.player == 1 and f.credits[1] == 1, "side 2's start with a credit joins and takes it")
	check(f.next_scene == GameFlow.MODE_SELECT and f.fade == GameFlow.FADE and f.fade_frame == 2,
			"the join goes to the mode select after the fade (two steps of it gone: the join's frame and the next)")
	var g := _flow()
	_until_open(g, GameFlow.RANKING, 20000)
	_press(g, 0, GameFlow.PAD_START)
	check(g.in_game and g.next_scene == GameFlow.MODE_SELECT, "free play: a start joins from the ranking screen")
	var h := _flow()
	_until(h, GameFlow.BATTLE)
	_press(h, 0, GameFlow.PAD_START)
	check(h.in_game and h.next_scene == GameFlow.MODE_SELECT, "a start joins during the attract bout")


## EVENT MODE (sc3_hud_credit_prompts): a start with a credit joins both sides (the other without a credit of its own, its
## versus record cleared) into the versus select of mode 0xd, the joiner holding the cabinet; no mode select.
func _event_join() -> void:
	var f := _flow()
	f.free_play = false
	f.event_mode = true
	f.versus[1].add_win(3)
	_until_open(f, GameFlow.TITLE)
	f.step(PackedInt32Array(IDLE), PackedInt32Array([1, 0]))
	_press(f, 0, GameFlow.PAD_START)
	check(f.in_game and f.player == 0 and f.champion == 0 and f.credits[0] == 0 and f.credits[1] == 0,
			"EVENT MODE: side 1's start takes its credit, side 2 joins free")
	check(f.mode == GameFlow.MODE_VERSUS and f.next_scene == GameFlow.LOAD and f.versus[1].wins == 0 and f.saved.is_empty(),
			"... mode 0xd and the select (sc3_start_battle(2)), the other's record cleared")
	_until(f, GameFlow.LOAD)
	var l := f.take_launch()
	check(l.kind == "select" and l.mode == GameFlow.MODE_VERSUS, "the versus select of both sides")


func _menu() -> void:
	var f := _flow()
	_until_open(f, GameFlow.TITLE)
	_press(f, 0, GameFlow.PAD_START)
	_until(f, GameFlow.MODE_SELECT)
	check(f.menu == GameFlow.MENU_START and GameFlow.MENU[f.menu] == GameFlow.MODE_STANDARD, "the centre item (STANDARD) first")
	_press(f, 0, GameFlow.PAD_RIGHT)
	check(GameFlow.MENU[f.menu] == GameFlow.MODE_TRAINING, "right -> TRAINING")
	_press(f, 0, GameFlow.PAD_RIGHT)
	check(GameFlow.MENU[f.menu] == GameFlow.MODE_LEGEND, "right wraps to LEGEND")
	_press(f, 0, GameFlow.PAD_LEFT)
	_press(f, 0, GameFlow.PAD_LEFT)
	check(GameFlow.MENU[f.menu] == GameFlow.MODE_STANDARD, "left twice -> STANDARD")
	_press(f, 0, GameFlow.PAD_A)
	check(f.next_scene < 0, "no commit before frame 30")
	_press(f, 1, GameFlow.PAD_A)
	check(f.next_scene < 0, "the other side's button does not commit")
	while f.frame < GameFlow.MENU_COMMIT:
		f.step(PackedInt32Array(IDLE))
	_press(f, 0, GameFlow.PAD_B)
	check(f.next_scene == GameFlow.LOAD and f.mode == GameFlow.MODE_STANDARD, "a button from frame 30 commits STANDARD")
	var l := f.take_launch()
	check(l.get("kind") == "select" and l.mode == GameFlow.MODE_STANDARD and l.side == 0, "the select of the mode for the player")
	var g := _flow()
	_until_open(g, GameFlow.TITLE)
	_press(g, 0, GameFlow.PAD_START)
	_until(g, GameFlow.MODE_SELECT)
	_press(g, 0, GameFlow.PAD_LEFT)
	var n := 0
	while g.next_scene < 0 and n < 2000:
		g.step(PackedInt32Array(IDLE))
		n += 1
	check(g.mode == GameFlow.MODE_LEGEND, "the timer commits the highlight (LEGEND)")
	check(absi(n - (GameFlow.MENU_SECONDS + 1) * 60) <= 3, "the timer runs 20 seconds and commits below 0: %d frames" % n)
	# FUN_001307a0 under the mode select's 20 / 12: holding right moves at the press, 20 frames later, then every 12; each move
	# sounds the narrator's line 1 (FUN_0019f3a0(0) in scene 7)
	var h := _flow()
	_until_open(h, GameFlow.TITLE)
	_press(h, 0, GameFlow.PAD_START)
	_until(h, GameFlow.MODE_SELECT)
	check(h.repeat_timing == Pad.REPEAT_MENU, "the mode select's repeat: 20 / 12 (FUN_00292c28)")
	h.take_sounds()
	var moves := []
	for i in 45:
		var was := h.menu
		h.step(PackedInt32Array([GameFlow.PAD_RIGHT, 0]))
		if h.menu != was:
			moves.append(i)
	var lines := h.take_sounds().filter(func(v: Vector3i) -> bool: return v.x == BattleText.SOUND_SUB0 and v.y == GameFlow.MENU_SOUND)
	check(moves == [0, 20, 32, 44] and lines.size() == 4, "held right: moves on frames 0, 20, 32, 44 with a line each (%s, %d)" % [moves, lines.size()])
	# regression: Start (FUN_0019ea20's FUN_0019f310(0)), the mode select's commit and a coin (FUN_002719c8) were silent
	var starts := func(g: GameFlow, n: int) -> int: return g.take_sounds().count(Vector3i(BattleText.SOUND_SUB0, n, 0))
	var j := _flow()
	_until_open(j, GameFlow.TITLE)
	j.take_sounds()
	j.step(PackedInt32Array(IDLE), PackedInt32Array([2, 0]))
	check(starts.call(j, SoundSE.SUB0_UNGATED) == 2, "a coin sound for each coin")
	_press(j, 0, GameFlow.PAD_START)
	check(starts.call(j, GameFlow.START_SOUND) == 1, "a join's Start sounds sub-bank 0's entry 0")
	_until(j, GameFlow.MODE_SELECT)
	while j.frame < GameFlow.MENU_COMMIT:
		j.step(PackedInt32Array(IDLE))
	j.take_sounds()
	_press(j, 0, GameFlow.PAD_A)
	check(j.mode == GameFlow.MENU[j.menu] and starts.call(j, GameFlow.START_SOUND) == 1, "the mode select's commit too")
	_until(j, GameFlow.LOAD)
	j.take_sounds()
	j.challenge(1)
	check(starts.call(j, GameFlow.START_SOUND) == 1, "and a challenger's Start")
	h.menu_seconds = -1
	var still := h.menu
	_press(h, 0, GameFlow.PAD_LEFT)
	check(h.menu == still, "the timer run out: no move")
	h.goto(GameFlow.TITLE, 1)
	_until(h, GameFlow.TITLE)
	check(h.repeat_timing == Pad.REPEAT_DEFAULT, "off the menus the repeat is the boot's 18 / 2.5")


## FUN_0026bb68 at the select's confirm: the player's own pick counts (RANDOM as the last row with k 0), not the computer's side
## outside versus, nor a champion's (a streak); in versus either side's.  The mode select's set-up rebuilds LEGEND CHARACTERS
## from the flow's Legend table (FUN_00293cf8 -> FUN_002baa88).
func _usage() -> void:
	var f := _flow()
	f.player = 0
	f.mode = GameFlow.MODE_STANDARD
	f.book_pick(0, 1, 2)
	f.book_pick(1, 3, 0)
	f.book_pick(0, -1, 5)
	check(f.rankings.usage[6 * 6 + 2] == 1 and f.rankings.usage[7 * 6] == 0 and f.rankings.usage[27 * 6] == 1,
			"the player's pick and RANDOM count, the other side's not")
	f.versus[0].streak = 2
	f.book_pick(0, 1, 2)
	check(f.rankings.usage[6 * 6 + 2] == 1, "a champion's pick does not count")
	f.mode = GameFlow.MODE_VERSUS
	f.book_pick(1, 3, 0)
	check(f.rankings.usage[7 * 6] == 1, "in versus the other side's pick counts")
	var t := LegendTable.new()
	f.legend_table = t
	f.goto(GameFlow.MODE_SELECT, 0)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 2:
		f.step(IDLE)
	check(f.scene == GameFlow.MODE_SELECT and f.rankings.characters[0].id == 37 and f.rankings.characters[0].name == t.records[0].name,
			"the mode select rebuilds LEGEND CHARACTERS from the table")
	# regression: a record a Legend run strengthened kept its place; the game sorts the table at the mode select and in scene 0x10
	var top: int = t.records[0].id
	t.records[3].exp = t.records[0].exp + 1000
	var up: int = t.records[3].id
	f.goto(GameFlow.MODE_SELECT, 0)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 2:
		f.step(IDLE)
	check(t.records[0].id == up and t.records[1].id == top and f.rankings.characters[0].id == up,
			"the mode select sorts the table (FUN_003013d8) before the rebuild")
	t.records[5].exp = t.records[0].exp + 1000
	up = t.records[5].id
	f.goto(GameFlow.PASSWORD, 0)
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 2:
		f.step(IDLE)
	while f.frame < f.password_frames() - GameFlow.PASSWORD_SORT:
		f.step(IDLE)
	var before: int = t.records[0].id
	f.step(IDLE)
	check(before != up and t.records[0].id == up, "scene 0x10 sorts the table five frames before its end (FUN_0019bf88)")


func _game_end() -> void:
	var f := _flow()
	_until_open(f, GameFlow.TITLE)
	_press(f, 0, GameFlow.PAD_START)
	_until(f, GameFlow.MODE_SELECT)
	f.start_mode(GameFlow.MODE_VERSUS)
	_until(f, GameFlow.LOAD)
	f.select_done({"p1": 1, "k1": 0, "p2": 2, "k2": 0, "stage": 6})
	_until(f, GameFlow.BATTLE)
	var b := f.take_launch()
	check(b.kind == "bout" and b.mode == GameFlow.MODE_VERSUS and b.p2 == 2, "the select's bout keeps the mode and the choices")
	f.bout_done({"winner": 0})
	check(f.next_scene == GameFlow.MODE_SELECT and f.champion == 0 and f.player == 0, "a versus win: the champion's mode select")
	f.game_over()                                      # phase 9's end
	f.take_sounds()
	var n := _until(f, GameFlow.PASSWORD)
	check(n >= 0, "the game ends through scene 0x10")
	var said: Array[Vector3i] = []                     # the set-up's letters at the scene's frame 3, their line at their init
	for _i in GameFlow.PASSWORD_SETUP + 3:
		f.step(PackedInt32Array(IDLE))
		said.append_array(f.take_sounds())
	check(said.has(Vector3i(BattleText.SOUND_NARRATOR, BattleText.GAME_OVER_LINE, 0))   # FUN_001f7460: a stream, not a key-on
			and not said.any(func(v: Vector3i) -> bool: return v.x == BattleText.SOUND_SUB0),
			"GAME OVER's letters: the narrator's line 2 streamed (FUN_00276d60), no sub-bank 0 entry: %s" % [said])
	n = GameFlow.PASSWORD_SETUP + 3 + _until(f, GameFlow.RANKING)
	check(absi(n - GameFlow.PASSWORD_TIMES[0] - 2 - GameFlow.FADE) <= 1, "scene 0x10's 0x13b frames, then the ranking screen: %d" % n)
	check(not f.in_game and f.player == -1, "the game is over")


## The mode select's music (track 0x62 from memory at 0.56, the track word kept), the select keeping it after the mode select and
## starting it from elsewhere, a versus win's mode select starting it again, the challenger's track and narrator line, the fade of
## sc3_start_battle after the challenger's window.
func _music() -> void:
	var f := _flow()
	_until_open(f, GameFlow.TITLE)
	check(f.bgm.file == Bgm.JINGLE_FILE and f.bgm.track == 0, "only Project Soul's jingle before the mode select")
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	var g := f.bgm
	check(f.next_scene == GameFlow.MODE_SELECT and g.file == Bgm.JINGLE_FILE, "the join's own frame starts no music")
	f.step(PackedInt32Array(IDLE))
	check(f.scene == GameFlow.TITLE and f.screen.dimming and g.loading == GameFlow.SELECT_TRACK and is_equal_approx(g.volume, GameFlow.MUSIC_LEVEL),
			"the mode select's init asks for its music on the dim's first frame (regression: after the dim): %x" % g.loading)
	check(g.buses.current[SoundBus.SLIDERS - 1] == 0.0, "... with the slider 4 at 0 (sound_state1.json: the scene word's first frame)")
	_until(f, GameFlow.MODE_SELECT)
	check(g.file == GameFlow.SELECT_TRACK and g.busy() and g.track == 0, "the mode select: 0x62 from memory, the track word kept")
	check(is_equal_approx(g.volume, GameFlow.MUSIC_LEVEL), "... at 0.56: %f" % g.volume)
	var serial := g.serial
	f.start_mode(GameFlow.MODE_VERSUS)
	_until(f, GameFlow.LOAD)
	check(g.serial == serial and g.busy(), "the select after the mode select keeps its music")
	f.select_done({"p1": 1, "k1": 0, "p2": 2, "k2": 0, "stage": 6})
	f.step(PackedInt32Array(IDLE))
	check(not g.busy(), "the select's exit stops its music (regression: it played on under the curtain)")
	_until(f, GameFlow.BATTLE)
	f.take_launch()
	g.play(0x20)                                      # the bout's stage track
	f.challenge(1)
	f.take_sounds()
	f.step(PackedInt32Array(IDLE))
	check(g.file == Bgm.CHALLENGER and g.track == Bgm.CHALLENGER and is_equal_approx(g.volume, 1.0), "a challenger: track 0x158")
	var snd := f.take_sounds()
	check(snd == [Vector3i(BattleText.SOUND_SUB0, Bgm.CHALLENGER_LINE, 0)], "... and sub-bank 0's entry 0x1a: %s" % [snd])
	g.fade(-1.0, 0.0, 10, true)
	check(g.step_size == 0.0 and is_equal_approx(g.volume, 1.0), "the result lock holds the level in the window")
	var n := 0
	while f.challenger >= 0 and n < 1000:
		f.step(PackedInt32Array(IDLE))
		n += 1
	check(f.mode == GameFlow.MODE_VERSUS and g.stop_at_end and is_equal_approx(g.step_size, -1.0 / GameFlow.START_FADE)
			and is_equal_approx(g.volume, 1.0 - 1.0 / GameFlow.START_FADE), "the versus' start fades the music out in 20 frames: %f" % g.step_size)
	f.step(PackedInt32Array(IDLE))
	check(g.step_size == 0.0 and not g.stop_at_end and is_equal_approx(g.volume, GameFlow.MUSIC_LEVEL) and g.file == Bgm.CHALLENGER,
			"... which the select's set-up drops the frame after: the window's track plays on at 0.56")
	for _i in Bgm.LOAD_FRAMES:
		f.step(PackedInt32Array(IDLE))
	check(g.file == GameFlow.SELECT_TRACK and g.track == Bgm.CHALLENGER, "... until 0x62 is in memory (music_scenes1.json)")


## Phase 8's music (FUN_001ae378): a busy stream fades to 0.343 in 30 frames, an idle one restarts the track from 0 rising in 180;
## the numbers' system sounds (count + 1); phase 9's fade out; scene 0x10's track 0x14e, time 0x13b and letters with their sounds.
func _music_continue() -> void:
	var f := _flow()
	f.player = 0
	f.in_game = true
	f.start_mode(GameFlow.MODE_STANDARD)
	_until(f, GameFlow.LOAD)
	var g := f.bgm
	check(g.file == GameFlow.SELECT_TRACK, "the select from elsewhere starts 0x62")
	f.select_done({"human": {"id": 1, "k": 0, "w": 0}})
	_until(f, GameFlow.BATTLE)
	f.take_launch()
	g.play(0x20)
	f.take_sounds()
	f.bout_done({"winner": 1, "run": {}})
	f.step(PackedInt32Array(IDLE))
	check(f.phase == GameFlow.PHASE_CONTINUE and g.file == 0x20 and is_equal_approx(g.target, GameFlow.CONTINUE_LEVEL),
		"phase 8: the track fades to 0.343: %x %f" % [g.file, g.target])
	check(is_equal_approx(g.step_size, (GameFlow.CONTINUE_LEVEL - 1.0) / GameFlow.MUSIC_FADE), "... in 30 frames")
	check(f.take_sounds() == [Vector3i(BattleText.SOUND_SYSTEM, 10, 0)], "the count's 9: system sound 10")
	if f.text.font.ok:                                          # CONTINUE? and the count, drawn in the large gold letters (regression: not drawn)
		var above := 0
		var below := 0
		for d in f.scene_draws:
			for q in d.text.quads:
				var c: Vector2 = (q[0] as Rect2).get_center()
				check(absf(c.x - 320.0) < 200.0, "phase 8: a letter near the middle (x %f)" % c.x)
				above += int(c.y < 330.0 and c.y > 270.0)
				below += int(c.y > 330.0 and c.y < 400.0)
		check(above >= 8 and below >= 1, "phase 8 draws CONTINUE? (%d letters) over the count (%d)" % [above, below])
	g.finished()
	f.step(PackedInt32Array(IDLE))
	check(g.busy() and g.file == 0x20 and is_equal_approx(g.target, GameFlow.CONTINUE_LEVEL), "an idle stream restarts the track")
	check(g.status == Bgm.READING and g.volume == 0.0, "... from 0, first prepared (no ramp in the statuses 1 / 2)")
	for _i in Bgm.PREP_READ + Bgm.PREP_DECODE:                    # the start's frame was the first of status 1
		f.step(PackedInt32Array(IDLE))
	check(g.status == Bgm.PLAYING and is_equal_approx(g.volume, GameFlow.CONTINUE_LEVEL / Bgm.RESTART_FRAMES),
		"... then rising in 180 frames: %f" % g.volume)
	var n := 0
	var numbers := []
	while f.phase == GameFlow.PHASE_CONTINUE and n < 2000:
		f.step(PackedInt32Array(IDLE))
		for s in f.take_sounds():
			numbers.append(s.y)
		n += 1
	check(numbers == [9, 8, 7, 6, 5, 4, 3, 2, 1], "the numbers 8 .. 0: %s" % [numbers])
	f.step(PackedInt32Array(IDLE))
	check(f.phase == GameFlow.PHASE_GAME_OVER and g.stop_at_end and g.target == 0.0, "phase 9 fades the music out: %f" % g.target)
	_until(f, GameFlow.PASSWORD)
	check(g.status == Bgm.STOPPED, "... and stops it: %d %f" % [g.status, g.volume])
	for _i in GameFlow.PASSWORD_SETUP + 1:
		f.step(PackedInt32Array(IDLE))
	check(f.picture() == 0x32 and LoadScreen.pictures().has(0x32) and LoadScreen.pictures().has(0x33),
			"a game over stands on a2/0050 (screens.glb has both of scene 0x10's pictures)")
	check(g.file == GameFlow.PASSWORD_TRACKS[0] and g.busy() and is_equal_approx(g.volume, GameFlow.MUSIC_LEVEL), "scene 0x10: 0x14e at 0.56")
	check(not f.text.tasks.is_empty() and f.password_frames() == 0x13b, "the letters, 0x13b frames")
	var letters := 0
	for _i in 200:
		f.step(PackedInt32Array(IDLE))
		letters += f.take_sounds().size()
	check(letters > 0, "the letters' sounds")


## A system sound keyed on in the goto's frame keeps the next scene waiting for its task (FUN_00192768; C capture
## music_scenes2.json): the title's match reset before an attract bout, unless SOUND IN ATTRACT MODE is off (its gate), and phase
## 3's end of a training game; the picture stays bright on the display meanwhile, the music goes on.  A start just after the
## title's line waits what is left of that line's (C code).  Regression: the port dimmed at once.
func _start_waits() -> void:
	for c in [["title", true, GameFlow.KEY_ON_FRAMES], ["title", false, 0], ["training", true, GameFlow.KEY_ON_FRAMES],
			["ranking", true, 0], ["reel", true, 0], ["join", true, -1], ["join", false, -1]]:   # the overlay's goto comes before the scene in its frame
		var f := _flow()
		f.settings.attract_sound = c[1]
		match c[0]:
			"title":
				_until(f, GameFlow.TITLE)
				while f.next_scene < 0:                      # its own update asks for the bout
					f.step(PackedInt32Array(IDLE))
			"training":
				f.scene = GameFlow.BATTLE
				f.mode = GameFlow.MODE_TRAINING
				f.training = Training.new(f.training_time)
				f.bgm.play_event(3)
				f.bout_done({"winner": -1})
			"ranking":
				f.goto(GameFlow.RANKING)
			"reel":                                          # the remake's own change: no sound holds it
				f.demo_reel = true
				f.demo_fighters = [0x24]
				f.attract_bout()
			"join":
				_until(f, GameFlow.TITLE)
				var line := 0                                # its line's frame (none with the sound off)
				while line < 2 * GameFlow.TITLE_VOICE:
					f.step(PackedInt32Array(IDLE))
					line += 1
				f.free_play = true
				if c[1]:
					f._key_on_task()                         # a sound of the scene's own, whose task the start's goto ends
				f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
				check(f.next_scene == GameFlow.MODE_SELECT, "%s: the start joins" % [c])
		var status := f.bgm.status
		var n := 0
		while f.screen.brightness == 1.0 and n < 20:
			check(f.screen.hold and f.next_scene >= 0 and f.fade_frame == 0, "%s: the display holds the bright picture (%d)" % [c, n])
			f.step(PackedInt32Array(IDLE))
			n += 1
		check(n == int(c[2]) + 1 and f.fade_frame == 1, "%s: the dim's first step %d frames after the goto, want %d" % [c, n, int(c[2]) + 1])
		check(c[0] != "training" or status != Bgm.STOPPED and f.bgm.file == GameFlow.RESULTS_TRACK, "%s: the results' music with the dim" % [c])


## The other scenes: scene 0x10 after a cleared run (0x14f, 600 frames), the results' 0x65, the staff roll's 0x67 at 0.525 and
## Start's 60-frame fade with the results 61 frames on.  The inits' music and sound resets fall on the dim's first frame, those of the
## updates after it (GameFlow._scene_sounds).
func _music_scenes() -> void:
	_start_waits()
	var f := _flow()
	f.player = 0
	f.in_game = true
	f.mode = GameFlow.MODE_STANDARD
	f.ending = 1
	f.goto(GameFlow.PASSWORD, 0)
	_until(f, GameFlow.PASSWORD)
	for _i in GameFlow.PASSWORD_SETUP + 1:
		f.step(PackedInt32Array(IDLE))
	check(f.picture() == 0x33, "a cleared run's scene 0x10 stands on a2/0051")
	check(f.bgm.file == GameFlow.PASSWORD_TRACKS[1] and f.password_frames() == 600, "a cleared run's scene 0x10: 0x14f, 600 frames")
	f.goto(GameFlow.RESULTS)
	f.step(PackedInt32Array(IDLE))
	check(f.scene == GameFlow.PASSWORD and f.screen.dimming and f.bgm.file == GameFlow.RESULTS_TRACK,
			"the results' music starts under the dim (regression: 19 frames later): %x" % f.bgm.file)
	var started := f.bgm.serial
	_until(f, GameFlow.RESULTS)
	check(f.bgm.serial == started, "... once")
	check(f.bgm.file == GameFlow.RESULTS_TRACK and f.bgm.track == GameFlow.RESULTS_TRACK, "the results: 0x65")
	f.staff_records = _roll_script(5, 1)                         # a roll of 300 frames and a tail of 60 (start 0), the shipped one is 5700
	f.goto(GameFlow.STAFF, 0)
	_until(f, GameFlow.STAFF)
	check(f.staff != null and f.mode == f.staff.mode, "the staff roll's object, the flow's mode")
	check(f.bgm.file == GameFlow.STAFF_TRACK and is_equal_approx(f.bgm.volume, 1.0), "the staff roll: 0x67, play's 1.0 over 0.525")
	for _i in Bgm.PREP_READ + Bgm.PREP_DECODE:                   # the stream prepared (a fade runs only once it plays)
		f.step(PackedInt32Array(IDLE))
	f.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	check(f.next_scene < 0 and f.bgm.stop_at_end, "Start fades the staff roll out")
	var n := 0
	while f.next_scene < 0 and n < 200:
		f.step(PackedInt32Array(IDLE))
		n += 1
	check(n == GameFlow.STAFF_OUT + 1 and f.next_scene == GameFlow.RESULTS, "... and goes to the results 61 frames on: %d" % n)
	check(f.bgm.status == Bgm.STOPPED, "the music stopped")
	# the roll's own end (FUN_00200338: the clock past start + length + tail): the music stops, the results follow the dim
	var g := _flow()
	g.player = 0
	g.in_game = true
	g.mode = GameFlow.MODE_STANDARD
	g.staff_records = _roll_script(5, 1)
	g.goto(GameFlow.STAFF, 0)
	_until(g, GameFlow.STAFF)
	var frames := 0
	while g.next_scene < 0 and frames < 1000:
		g.step(PackedInt32Array(IDLE))
		frames += 1
	check(frames == 361 and g.next_scene == GameFlow.RESULTS and g.fade == GameFlow.FADE, "the roll's end: the results after %d frames" % frames)
	check(g.bgm.status == Bgm.STOPPED or g.bgm.stop_at_end, "... the music stopped")
	g.step(PackedInt32Array(IDLE))
	check(g.staff.finished == StaffRoll.END_ROLL, "... the roll is over")
	for _i in GameFlow.FADE + ScreenFade.DIM_TAIL + 1:
		g.step(PackedInt32Array(IDLE))
	check(g.scene == GameFlow.RESULTS and g.staff == null, "the results drop the roll")
	# Start before the roll's start is not taken (its window opens past `start`)
	var h := _flow()
	h.player = 0
	h.in_game = true
	h.staff_records = _roll_script(5, 1, 1)
	h.goto(GameFlow.STAFF, 0)
	_until(h, GameFlow.STAFF)
	h.step(PackedInt32Array([GameFlow.PAD_START, 0]))
	h.step(PackedInt32Array(IDLE))
	check(not h.staff.skip_flag, "Start before the start of the roll is not taken")


## A script of `length` seconds, a `tail` and a `start` of seconds, no lines (the shipped one holds the credits, a2/0303).
func _roll_script(length: int, tail: int, start := 0) -> Array:
	var out := []
	for k in [[StaffRoll.KIND_START, start], [StaffRoll.KIND_LENGTH, length], [StaffRoll.KIND_TAIL, tail]]:
		out.append({kind = k[0], size = 6, value = k[1], svalue = k[1], text = "", text2 = ""})
	return out


## The arcade drops GameFlow.current when it leaves the tree (game/arcade.gd _exit_tree): a flow left in the static var outlived
## the arcade's script at the engine's exit and Godot aborted (exit code 134).
func _arcade_exit() -> void:
	var arc: Node = (load("res://game/arcade.gd") as GDScript).new()
	root.add_child(arc)
	check(arc.is_inside_tree(), "the arcade is in the tree")
	arc.start()
	check(GameFlow.current != null and GameFlow.current == arc.flow, "the arcade's start publishes its flow")
	# Regression: a pending bout started while a challenger stopped scene 8 (the next Standard battle loaded and ended at once).
	var f: GameFlow = arc.flow
	f.scene = GameFlow.BATTLE
	f.challenger = 1
	f.launch = {"kind": "bout", "picked": BoutSetup.files("s", "f", "m")}
	BoutViewer.next_bout = null
	arc._follow()
	check(not f.launch.is_empty() and BoutViewer.next_bout == null, "no bout starts while a challenger stops scene 8")
	f.launch = {}
	f.challenger = -1
	# The versus bout's incumbent (DAT_00419dd4, whose opponent the battle load voices): the champion's side, only in a versus.
	var vs := {"picked": BoutSetup.files("s", "f", "m"), "mode": GameFlow.MODE_VERSUS}
	f.champion = 1
	check(arc.bout_picked(vs).incumbent == 1, "a versus bout's incumbent is the champion's side")
	vs.mode = GameFlow.MODE_STANDARD
	check(arc.bout_picked(vs).incumbent == -1, "no incumbent outside a versus")
	vs.mode = GameFlow.MODE_VERSUS
	f.champion = -1
	check(arc.bout_picked(vs).incumbent == -1, "no incumbent without a champion")
	check(arc.bout_picked(vs).versus == f.versus, "a bout takes the flow's versus records by side")
	f.weapon_index = [7, 0]
	var olc := {"picked": BoutSetup.files("s", "res://assets/fighter_0164.glb", "m", "", "res://assets/fighter_0009.glb"),
			"mode": GameFlow.MODE_ATTRACT}
	check(arc.bout_picked(olc).weapon_words == [[7, 7], [0, 0]] and f.weapon_index == [7, 0],
			"an attract bout's words: the computer's Olcadan loads 7, Mitsurugi's costume B carries side 2's index 0")
	root.remove_child(arc)
	check(GameFlow.current == null, "the arcade's exit drops GameFlow.current")
	arc.free()
