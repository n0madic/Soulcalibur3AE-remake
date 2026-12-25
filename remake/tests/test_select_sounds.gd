extends SceneTree
## The character select's sounds (docs/04 2.2.2 "The sounds"): sub-bank 0's interface entries that sc3_charselect_main keys on
## (SelectModel.sounds: the cursor 7 / 0xa, the variant step 0x10, the confirm 8 / 0xb, the rolled RANDOM cell's 9 / 0xc, the stage
## cursor 0x1d on any direction, the refuse 5), the scene's routing through the flow's gate (GameFlow._sub0_sound), and the
## previews' voice line: the confirmed motion 4k + 5's command 2001 keyed on from the side's voice bank (SelectView3D._voice_lines).
##
##   godot --headless --path remake --script res://tests/test_select_sounds.gd
##
## Regression: the remake's select was silent: the model asked for no sound and the previews dropped their commands 2001;
## run on its own (select.tscn without the arcade's flow) it had no music either.
## The voice-variant shift of FUN_0027bc90 runs without assets; the rest needs the viewer assets (make import).

const SELECT_SCRIPT := "res://select/select.gd"
const SELECT := "res://select/select.tscn"
const MUSIC_FRAMES := 20                   # the stream's preparing frames (its read Bgm.LOAD_FRAMES too) and some
const VOICE_FIGHTER := 36                  # Zasalamel: his confirm clip asks for line 0x1008, variant 1 (docs/04 2.2.2 "The sounds")
const VOICE_ID := 0x1008
const VOICE_VARIANT := 1
const VOICE_FRAMES := 90                   # the line comes ~45 frames into the confirm clip

var failures := 0
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _rand() -> float:
	return _rng.randf()


func _rand_int() -> int:
	return _rng.randi() & 0x7fffffff


func _run() -> void:
	_voice_variant()
	var probe := SelectModel.new()
	if probe.available_cells().size() < 3 or probe.available_stage_cells().size() < 3:
		print("select sound checks without assets only (run make import)" if failures == 0 else "FAILED (%d)" % failures)
		quit(1 if failures else 0)
		return
	_cursor(SelectModel.new())
	_variant(SelectModel.new())
	_random_cell(SelectModel.new())
	_confirm(SelectModel.new())
	_quiet_picks(SelectModel.new())
	_second_pick(SelectModel.new())
	_stage(SelectModel.new())
	_flow_routing()
	await _preview_voice()
	await _standalone_music()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## FUN_0027bc90 [B03 0x27b6d8]: line 0x1008's variant below 6 moves on by 6, one above 0xb by 2, when the fighter's +0x25b6 is
## 1 (6 .. 0xb stay).
func _voice_variant() -> void:
	for t in [[0x1008, 0, 1, 6], [0x1008, 5, 1, 11], [0x1008, 6, 1, 6], [0x1008, 0xb, 1, 0xb], [0x1008, 0xc, 1, 0xe], [0x1008, 3, 0, 3],
			[0x1008, 3, 2, 3], [0x1007, 3, 1, 3], [1, 0, 1, 0]]:
		var got := SoundSE.voice_variant(t[0], t[1], t[2])
		check(got == t[3], "voice_variant(0x%x, %d, shift %d) = %d (%d)" % [t[0], t[1], t[2], t[3], got])


## A fighter cell with variants next to `from` for side `s`: the first step off the RANDOM cell that lands on one.
func _onto_fighter(model: SelectModel, s: int) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		model.cursor[s] = Roster.GRID_START
		model.move(s, d.x, d.y)
		if model.fighter_id(s) >= 0:
			model.take_sounds()
			return true
	return false


## B03 0x2625a4: FUN_0019f3a0(side) once the cell differs (7 for P1, 0xa for P2 outside the mode select's scene 7); a side that
## cannot move (confirmed) sounds nothing.
func _cursor(model: SelectModel) -> void:
	for s in 2:
		model.cursor[s] = Roster.GRID_START
		model.move(s, 1, 0)
		var moved: bool = model.cursor[s] != Roster.GRID_START
		check(moved and _eq(model.take_sounds(), [SelectModel.SOUND_CURSOR[s]]),
				"side %d: a move onto another cell sounds %d" % [s, SelectModel.SOUND_CURSOR[s]])
	check(SelectModel.SOUND_CURSOR == [7, 0xa], "the cursor sounds 7 / 0xa")
	model.confirmed[0] = true
	model.move(0, 1, 0)
	check(model.take_sounds().is_empty(), "a confirmed side's cursor stays and sounds nothing")


## B03 0x262d44: FUN_0019f4e8's 0x10 on every step FUN_0025b650 lets through, forward or back, a single variant included; in the
## Legend mode side 1 (the computer's record) does not step and sounds nothing.
func _variant(model: SelectModel) -> void:
	if not _onto_fighter(model, 0):
		check(false, "a fighter cell beside the RANDOM cell")
		return
	model.variant(0, 1)
	model.variant(0, -1)
	check(_eq(model.take_sounds(), [SelectModel.SOUND_VARIANT, SelectModel.SOUND_VARIANT]),
			"the variant steps sound 0x10 each")
	var id := model.fighter_id(0)
	model._variants[id] = [0]                          # a fighter with one variant: the step does not wrap, still sounds
	model.variant(0, 1)
	check(_eq(model.take_sounds(), [SelectModel.SOUND_VARIANT]) and model.k[0] == 0,
			"one variant: the step sounds 0x10 and keeps the variant")
	var lg := SelectModel.new()
	lg.legend_mode(LegendTable.new())
	lg.confirmed[0] = true                             # its pick is open
	if _onto_fighter(lg, 1):
		lg.variant(1, 1)
		check(not lg.waiting(1) and lg.take_sounds().is_empty(), "the Legend mode's side 1 steps nothing and sounds nothing")


## FUN_00268728's FUN_0025b618 [B03 0x25b62c]: bit 0x40 on the rolled RANDOM cell sounds the side's 9 / 0xc; before the roll and
## for bit 0x4 nothing.
func _random_cell(model: SelectModel) -> void:
	for s in 2:
		model.cursor[s] = Roster.GRID_START
		check(Roster.grid_code(Roster.GRID_START) == Roster.GRID_RANDOM, "the RANDOM cell")
		model.variant(s, 1)
		check(model.take_sounds().is_empty(), "side %d: bit 0x40 before the roll sounds nothing" % s)
		model.arrive(s, _rand, _rand_int)
		model.variant(s, -1)
		check(model.take_sounds().is_empty(), "side %d: bit 0x4 on the rolled cell sounds nothing" % s)
		model.variant(s, 1)
		check(_eq(model.take_sounds(), [SelectModel.SOUND_RANDOM_G[s]]),
				"side %d: bit 0x40 on the rolled cell sounds %d" % [s, SelectModel.SOUND_RANDOM_G[s]])


## FUN_0019f330(side) [B03 0x263288]: the confirm sounds 8 / 0xb once; the timer's run-out ORs 0x200 into the pads of the sides
## still choosing, so its forced confirm sounds too.
func _confirm(model: SelectModel) -> void:
	model.start_timer()
	model.confirm(0, _rand, _rand_int)
	model.confirm(0, _rand, _rand_int)
	check(_eq(model.take_sounds(), [SelectModel.SOUND_CONFIRM[0]]), "P1's confirm sounds 8 once")
	model.seconds = -1                                 # the run-out
	model.step(_rand, _rand_int)
	var got := model.take_sounds()
	check(got.size() == 1 and got[0] == SelectModel.SOUND_CONFIRM[1], "the run-out's forced confirm of P2 sounds 0xb (%s)" % [got])


## A side kept by the versus champion (its state 7 at once) and the side without a pick (0xd) sound nothing.
func _quiet_picks(model: SelectModel) -> void:
	model.keep(0)
	model.solo(0)
	check(model.take_sounds().is_empty(), "keep and solo sound nothing")


## The sound's side is the select's side being picked (sc3_charselect_main passes its side loop's index, `0x44(sp)`, to the
## wrappers at 0x2625a4 and 0x263288), not the pad's owner: training's player moving and confirming the computer's side sounds
## P2's 0xa / 0xb.
func _second_pick(model: SelectModel) -> void:
	model.training_mode(0)
	model.confirm(0, _rand, _rand_int)
	check(_eq(model.take_sounds(), [SelectModel.SOUND_CONFIRM[0]]), "training: the player's own pick sounds 8")
	var s := model.second
	check(s == 1, "training: the second pick is side 1 (%d)" % s)
	model.step(_rand, _rand_int)
	model.step(_rand, _rand_int)                       # the second pick opens the frame after the confirm
	var at: int = model.cursor[s]
	model.move(s, 1, 0)
	check(model.cursor[s] != at and _eq(model.take_sounds(), [SelectModel.SOUND_CURSOR[s]]),
			"training: the computer's cursor sounds its side's 0xa")
	model.confirm(s, _rand, _rand_int)
	check(_eq(model.take_sounds(), [SelectModel.SOUND_CONFIRM[s]]), "training: the computer's pick sounds its side's 0xb")


## The stage select [B03 0x2640d0 / 0x2642b8 / 0x26438c]: 0x1d once for any direction bit, moved or not (the last bit wins the
## step), nothing for a frame without one; the confirm sounds the picker's 8 / 0xb, a cell without its stage 5 and takes nothing.
func _stage(model: SelectModel) -> void:
	model.stage_pad(Pad.A | Pad.B)
	check(model.take_sounds().is_empty(), "the stage select: buttons alone sound no cursor")
	model.stage_cell = Roster.GRID_START
	model.stage_pad(Pad.RIGHT)
	var right: int = model.stage_cell
	check(_eq(model.take_sounds(), [SelectModel.SOUND_STAGE_CURSOR]), "a stage step sounds 0x1d")
	model.stage_cell = Roster.GRID_START
	model.stage_pad(Pad.LEFT | Pad.RIGHT)
	check(model.stage_cell == right and _eq(model.take_sounds(), [SelectModel.SOUND_STAGE_CURSOR]),
			"two directions: the last bit's step, one 0x1d")
	var still := _stage_stay(model)
	if still.x >= 0:
		model.stage_cell = still.x
		model.stage_pad(still.y)
		check(model.stage_cell == still.x and _eq(model.take_sounds(), [SelectModel.SOUND_STAGE_CURSOR]),
				"a direction that does not move still sounds 0x1d")
	var hole := range(Roster.STAGE_GRID.size()).filter(func(c: int) -> bool: return not model.stage_available(c))
	if not hole.is_empty():
		model.stage_cell = hole[0]
		check(model.stage_confirm(0) == false and _eq(model.take_sounds(), [SelectModel.SOUND_REFUSE]),
				"a cell without its stage refuses with 5 and takes nothing")
	model.stage_cell = right
	check(model.stage_confirm(1) and _eq(model.take_sounds(), [SelectModel.SOUND_CONFIRM[1]]),
			"the stage's confirm by P2 sounds 0xb")


## A stage cell and a direction bit whose step finds no other available cell (Vector2i(cell, bit)), (-1, 0) when every step moves.
func _stage_stay(model: SelectModel) -> Vector2i:
	for c in model.available_stage_cells():
		for d in [[Pad.UP, Vector2i(0, -1)], [Pad.DOWN, Vector2i(0, 1)], [Pad.LEFT, Vector2i(-1, 0)], [Pad.RIGHT, Vector2i(1, 0)]]:
			if model._walk(c, d[1].x, d[1].y, model.stage_available) == c:
				return Vector2i(c, d[0])
	return Vector2i(-1, 0)


## Under the arcade's flow the scene's keys go through GameFlow._sub0_sound (the gate FUN_00277b38) into the flow's sounds; once
## the flow has left the select's scene (0x0b) the select's sounds are dropped.
func _flow_routing() -> void:
	var s := GDScript.new()
	s.source_code = "extends \"%s\"\nfunc _refresh() -> void:\n\tpass\n" % SELECT_SCRIPT
	if s.reload() != OK:
		check(false, "the quiet subclass of select.gd compiles")
		return
	var sc: Control = s.new()
	var gf := GameFlow.new()
	gf.scene = GameFlow.LOAD
	gf.bgm.scene = GameFlow.LOAD
	gf.mode = GameFlow.MODE_VERSUS
	GameFlow.current = gf
	sc.model.normal_mode()
	sc.model.cursor = [Roster.GRID_START, Roster.GRID_START]
	gf.take_sounds()
	sc._input(_key(KEY_RIGHT))
	sc._input(_key(KEY_L))
	check(_eq(gf.take_sounds(), [Vector3i(BattleText.SOUND_SUB0, 7, 0), Vector3i(BattleText.SOUND_SUB0, 0xa, 0)]),
			"P1's and P2's cursor keys sound 7 and 0xa through the flow")
	check(sc.model.sounds.is_empty(), "the scene took the model's sounds")
	gf.bgm.attract = true
	gf.bgm.attract_sound = false
	sc._input(_key(KEY_LEFT))
	check(gf.take_sounds().is_empty(), "the closed gate keys nothing")
	gf.bgm.attract = false
	gf.scene = GameFlow.BATTLE                         # the flow has left the select's scene
	sc._input(_key(KEY_LEFT))
	check(gf.take_sounds().is_empty() and sc.model.sounds.is_empty(), "outside the select's scene its sounds are dropped")
	GameFlow.current = null
	sc.free()


## Typed and untyped arrays compared element by element.
func _eq(got: Array, want: Array) -> bool:
	return got.size() == want.size() and range(got.size()).all(func(i: int) -> bool: return got[i] == want[i])


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


## The preview's confirm clip (4k + 5) asks for its voice line by command 2001 (Zasalamel: 0x1008, variant 1); the view keys it
## on from the side's voice bank (FUN_001e1680's registration on the CHAR load) past the gate, and a closed gate keys nothing.
func _preview_voice() -> void:
	var model := SelectModel.new()
	var a := model.files_of(VOICE_FIGHTER, 0)
	if a.motions == "":
		print("select preview voice: no Zasalamel (run make import)")
		return
	for gate in [true, false]:
		var view := SelectView3D.new()
		root.add_child(view)
		view.set_process(false)
		if view.sound == null:
			print("select preview voice: no SE tables (run make import)")
			root.remove_child(view)
			view.free()
			return
		view.allowed = func() -> bool: return gate
		var d: Dictionary = view.sides[0]
		view.show_side(0, VOICE_FIGHTER, 0, a.w, a.fighter, a.motions, a.weapon, true)
		var until := Time.get_ticks_msec() + 120000
		while Time.get_ticks_msec() < until and not view._loaded(d):
			OS.delay_msec(5)
		var want := view.sound.voice_request(VOICE_ID, VOICE_VARIANT, 0)
		check(not want.is_empty() and want.stream != null, "Zasalamel's bank holds line 0x1008 variant 1")
		var at := -1
		var line: VoiceMix.Voice = null
		var most := 0
		var asked := 0                                 # the frames whose commands hold a 2001
		for i in VOICE_FRAMES:
			view.tick()
			await process_frame
			if (d.fm as FighterMotion).effects.any(func(e: Array) -> bool: return int(e[1]) == SelectView3D.VOICE_LINE):
				asked += 1
			most = maxi(most, view.room.sounding().size())
			if at < 0 and not view.room.sounding().is_empty():
				at = i
				line = view.room.sounding()[0]
		check(asked == 1, "the confirm clip asks for its line once (%d frames)" % asked)
		if gate:
			check(at > 0 and line.req.stream == want.get("stream"), "the confirm clip keys on line 0x1008 variant 1 (frame %d)" % at)
			check(line.volume == 1.0 and is_equal_approx(float(line.req.pitch), 1.0) and int(line.req.pan) < 0 and int(line.req.pan) >= -SoundSE.SCREEN_PAN,
					"the line at pitch 1, the volume 1 and the pan of P1's side of the screen (%s)" % [line.req.pan])
			check(most == 1, "the other side says nothing (%d voices)" % most)
		else:
			check(at < 0, "a closed gate keys no line")
		var held := BoutHarness.playbacks(view)
		view.close()
		root.remove_child(view)
		view.free()
		check(await BoutHarness.released(self, held), "the preview's sounds let go")


## The select on its own (no flow) plays the flow's set-up of its music on a Bgm of its own (GameFlow.select_music: track 0x62
## from memory at 0.56, the menus' sliders), fades it to 0.35 at the stage select, and stops it when it leaves the tree; the
## next select's Bgm restarts the player under the root.
func _standalone_music() -> void:
	var player: BgmPlayer = null
	for round in 2:
		var sc: Control = load(SELECT).instantiate()
		root.add_child(sc)
		sc.set_process(false)                          # the frames below are stepped one by one
		var g: Bgm = sc._bgm
		check(g != null and g.loading == GameFlow.SELECT_TRACK and is_equal_approx(g.volume, GameFlow.MUSIC_LEVEL),
				"on its own the select starts track 0x62 from memory at 0.56 (select %d)" % round)
		check(g != null and g.buses.target[SoundBus.SLIDERS - 1] == 0.0, "the menus' slider 4 at 0 (the stage loops silent)")
		for _i in MUSIC_FRAMES:
			sc._tick()
			await process_frame
		var own: ArcadeSound = root.get_node_or_null(sc.SOUND_NODE)
		check(own != null and own == sc._sound, "the select's sounds play on the ArcadeSound under the root")
		if own == null:
			sc.queue_free()
			return
		check(player == null or own.bgm_player == player, "a later select reuses that player")
		player = own.bgm_player
		check(g.status == Bgm.PLAYING and g.file == GameFlow.SELECT_TRACK and g.memory and player.serial == g.serial, "the stream plays, the player on its start")
		if FileAccess.file_exists(player.audio_dir + "bgm_%03d.wav" % GameFlow.SELECT_TRACK):
			check(player.started and player.stream != null, "the player plays bgm_098.wav")
		check(sc._music() == g and (sc.view == null or sc.view.buses == g.buses and sc.view.music == g),
				"the previews' lines and the previewed stage's sounds follow the select's Bgm")
		if round == 0 and not sc.model.available_stage_cells().is_empty():
			sc.model.confirmed = [true, true]
			sc.stage_select()
			check(is_equal_approx(g.target, sc.STAGE_MUSIC_LEVEL) and g.step_size < 0.0
					and g.buses.target[SoundBus.SLIDERS - 1] == 1.0, "the stage select fades the music to 0.35, the stage loops back")
		var held := BoutHarness.playbacks(root)
		root.remove_child(sc)
		check(g.status == Bgm.STOPPED and not player.playing, "leaving the tree stops the select's music")
		sc.free()
		# regression: the quit a frame after this stop left the music's AudioStreamWAV / AudioStreamPlaybackWAV alive at the exit
		check(await BoutHarness.released(self, held), "the select's music and sounds let go once it has left")
