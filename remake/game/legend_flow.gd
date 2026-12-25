class_name LegendFlow
extends Control
## The Legend mode's run (docs/04-content-tables.md 2.2.2 "The run's rules", docs/08 phase 5) after the select's two picks
## (select/select.gd, SelectModel.legend_mode): for each of the 8 battles the bout in the viewer (its battle load draws the Legend
## intro, both sides' levels and Diagrams, and the help window: LegendLoad, LoadHelp; Bout.legend: one round on a 50-second clock
## with both sides' skills; its BoutSetup.flow brings the result back, BoutViewer.flow_result), the BATTLE RESULT screen and the change of a beaten or winning Legend record
## (phase 5's result task RankKaBa, engine/legend_result.gd, with its change screen KaSUpDo, engine/legend_change.gd: windows,
## sprites and texts drawn over the live victory scene, docs/05 4.6: `over_bout`), after battle 8 the summary (engine/legend_summary.gd,
## LegendSummary: the count, the congratulations, the name entry and the registration, the hint; on the parchment with its
## title window, ResultsView).  The state is LegendRun's (engine/legend_run.gd), the table LegendTable's, saved after every
## change (synchronously, LegendTable.SAVE_PATH) [port: the game's table lives in the battery-backed RAM].
## Under the arcade (GameFlow.current in the Legend mode) the run is scene 8's, as in the game (docs/03 2.4.1 "The Legend run"):
## the next battle's bout waits for the dim (GameFlow.legend_intro), the bout goes through the arcade
## (GameFlow.legend_bout; its result comes back in GameFlow.legend_result), the result screens are phase 5's result task
## (FUN_002bb758) on the flow (its sounds, music lines and LEVEL UP letters are the arcade's), the next battle FUN_001acce8
## (GameFlow.legend_next), the summary scene 0x36's (GameFlow.legend_done: the flow's own LegendSummary, GameFlow.summary, drawn
## by game/results_view.gd); a challenger's window stops scene 8: the next bout waits and the result screen freezes itself
## (LegendResult's DAT_0041974c test).
## Pads: the player's (Pad: its keys and joypad; side 2's when the arcade's player is on side 2); Enter is Start too and Space
## the A button.
##
##   godot --path remake res://game/legend.tscn [--run=FIGHTER,K,TARGET] [--skip-bouts] [--screenshot=PNG --shot-frames=N]
##
## --run starts a run here (else the select's picks do), --skip-bouts gives every battle a made-up result instead of the viewer's
## bout (won on even battles; for renders and checks).
## The computer's side is the AI's (engine/ai.gd); the soul-point rows come from the bout's battle record and KARMANBO's counter
## (LegendRun.score, docs/06 12.2).
## On its own (without the arcade) the screens run without sounds, music lines or fades, which the arcade's flow owns; the summary's
## ranking name entry ("1STA": its place and cursor letter, NameEntry) runs under the arcade only.  The password scene 0x10 (the
## online service's codec) is outside the port (docs/08 "out of scope").

const SCENE := "res://game/legend.tscn"
const SELECT := "res://select/select.tscn"
const VIEWER := "res://viewer/viewer.tscn"
const ARCADE := preload("res://game/arcade.gd")
const IMAGE_ENV := "SC3_B03_IMAGE"        # the B03 image, for the default table's names (LegendTable.default_records)
const TICK := 1.0 / 59.94
## The keys besides the pad's: Enter is Start, Space the A button.
const EXTRA_KEYS := {KEY_ENTER: Pad.START, KEY_KP_ENTER: Pad.START, KEY_SPACE: Pad.A}
const BG := Color(0.05, 0.05, 0.08)
const FONT_SIZE := 24
enum State { INTRO, RESULT, SUMMARY, DONE }

static var run: LegendRun
static var table: LegendTable
static var rng: GameRng
static var out := false                   # a bout of the run is in the viewer
static var skip_bouts := false
static var save_path := LegendTable.SAVE_PATH
static var picks: Array = Roster.no_picks()   # the run's recent random fighters outside the arcade (GameFlow.pick_counters)
static var _fx := {}                      # the effect set's sprites (the LEVEL UP / CONGRATULATIONS letters on their own)
static var _fx_loaded := false

var state := State.INTRO
var frame := 0
var result: LegendResult                  # the BATTLE RESULT screen and its change screen (RESULT)
var summary: LegendSummary                # after battle 8 on its own (under the arcade: GameFlow.summary)
var results_title: GameWindow             # ... its title window (ResultsScreen.title_window, the Legend kind)
var letters: BattleText                   # this screen's texts: the result's or the summary's draws; on its own also their letters
var image: Image                          # the bout's last frame (BoutViewer.flow_result.image), null none
var overlay := false                      # phase 5's result task over the bout on the screen (`over_bout`): the viewer steps it
var won := false
var message := ""
var launcher: Callable                    # starts a bout (its BoutSetup): the viewer, or a test's
var loading := false                      # under the arcade: the next bout waits for the next battle's dim (FUN_001a60c8)
var label: Label
var still: TextureRect                    # the bout's last frame under the result screens
var art: Control                          # the result screens' windows and sprites, the summary's parchment
var results: ResultsView                  # the summary's title window, diagram and name entry on their own
var view: BattleTextView
var shot_path := ""
var shot_frames := 120
var _pad := 0                             # the next step's new pad bits
var _repeat := Pad.Repeat.new()            # the player's repeat word
var _sticks := Pad.sticks_now()           # the joypads' left sticks as last seen (Pad.press)
var _acc := 0.0


## The saved table (a missing or corrupt file: the default), the default names from the B03 image when SC3_B03_IMAGE is set.
static func load_table() -> LegendTable:
	var img := PackedByteArray()
	var path := OS.get_environment(IMAGE_ENV)
	if path != "" and FileAccess.file_exists(path):
		img = FileAccess.get_file_as_bytes(path)
	var t := LegendTable.new(img)
	t.load_from(save_path, img, now())
	return t


## The board clock's seconds (FUN_0026c660), here the system's.
static func now() -> int:
	return int(Time.get_unix_time_from_system())


## A run of fighter `id` in variant `k` against the Legend `target` (FUN_002fdfc8), then this scene.
static func begin(tree: SceneTree, id: int, k: int, target: int) -> void:
	start_run(id, k, target)
	var gf := GameFlow.current
	if gf and gf.scene == GameFlow.LOAD and gf.mode == GameFlow.MODE_LEGEND:
		gf.legend_begin(run)                           # the select's exit starts scene 8
	if tree:
		tree.change_scene_to_file(SCENE)


static func start_run(id: int, k: int, target: int) -> void:
	var gf := GameFlow.current                         # the arcade's run plays on the flow's table (the game has one, 0x482ac8)
	table = gf.legend_table if gf and gf.mode == GameFlow.MODE_LEGEND and gf.legend_table else load_table()
	rng = GameRng.new()
	rng.seed_all(Time.get_ticks_usec() & 0xfff)        # the boot's seed range (FUN_00155838)
	picks = Roster.no_picks()
	run = LegendRun.new(table, rng)
	run.start(id, k, target)
	out = false
	BoutViewer.flow_result = {}


func _ready() -> void:
	setup()


## The screen and the run's next step: the result of a bout back from the viewer, or the next battle's intro (once; a test calls it
## before the node's _ready).
func setup() -> void:
	if label != null:
		return
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.visible = not overlay
	add_child(bg)
	still = TextureRect.new()
	still.set_anchors_preset(Control.PRESET_FULL_RECT)
	still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	still.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(still)
	art = Control.new()
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.draw.connect(_draw_art)
	add_child(art)
	view = BattleTextView.new()
	add_child(view)
	label = Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	letters = BattleText.new(null)
	if not launcher.is_valid():
		launcher = _launch_viewer
	if overlay:
		return
	_args()
	var gf := _flow()
	if gf and gf.legend_run and gf.take_legend_resume():  # after a versus the champion won (GameFlow._resume)
		resume(gf.legend_run)
	elif run == null:
		message = "No Legend run: pick in the select's Legend mode (L)."
		state = State.DONE
	elif gf and not gf.legend_result.is_empty():         # the arcade's bout (GameFlow.bout_done)
		bout_done(gf.take_legend_result())
	elif out and not BoutViewer.flow_result.is_empty():
		bout_done(BoutViewer.flow_result)
	elif run.battle == 0:
		intro()
	_show()


func _args() -> void:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--run=") and run == null:
			run_arg(a.trim_prefix("--run="))
		elif a == "--skip-bouts":
			skip_bouts = true
		elif a.begins_with("--screenshot="):
			shot_path = a.trim_prefix("--screenshot=")
			Pad.unplug(get_viewport())
		elif a.begins_with("--shot-frames="):
			shot_frames = a.trim_prefix("--shot-frames=").to_int()


## --run=FIGHTER,K,TARGET: a run when the fighter has a record of its own (an id outside the table would take record 0's place at
## the registration and leave a table the next load refuses), K a variant and TARGET -1 (drawn) or a table fighter.
static func run_arg(value: String) -> bool:
	var v := value.split(",")
	var ok := v.size() == 3 and Array(v).all(func(x: String) -> bool: return x.strip_edges().is_valid_int())
	if ok:
		var id := v[0].to_int()
		var k := v[1].to_int()
		var target := v[2].to_int()
		ok = LegendTable.known(id) and k >= 0 and k < LegendRun.VARIANTS and (target == -1 or LegendTable.known(target))
		if ok:
			start_run(id, k, target)
	if not ok:
		push_warning("--run=%s: want FIGHTER,K,TARGET with a Legend table fighter, K 0 .. %d, TARGET -1 or a table fighter" % [value, LegendRun.VARIANTS - 1])
	return ok


func _process(delta: float) -> void:
	if overlay:
		return
	_acc = minf(_acc + delta, TICK * 4)
	while _acc >= TICK and is_inside_tree():
		_acc -= TICK
		step()
	if shot_path != "" and is_inside_tree():             # a launch changes the scene inside the ticks: no viewport then
		shot_frames -= 1
		if shot_frames == 0:
			get_viewport().get_texture().get_image().save_png(shot_path)
			get_tree().quit()


## The next battle: its opponent and variant (FUN_002ffc80 / FUN_002ff970), then its bout (INTRO: under the arcade once the
## picture is dark after the dim of FUN_001acce8, GameFlow.legend_intro; the bout's battle load draws the Legend intro).
func intro() -> void:
	run.next_battle()
	run.opponent_variant()
	run.backup()
	_enter(State.INTRO)
	loading = _flow() != null


## The battle a challenge stopped, again (FUN_001acce8 after FUN_001a22e0: the run restored, LegendRun.restore): its opponent
## (the course entry kept, a generated one's record drawn again) and variant, the battle-start copy, its load.
func resume(r: LegendRun) -> void:
	run = r
	table = r.table
	rng = r.rng
	out = false
	table.save(save_path)                              # the record battle's table record written back
	run.opponent()
	run.opponent_variant()
	run.backup()
	_enter(State.INTRO)
	loading = _flow() != null


func _enter(s: State) -> void:
	state = s
	frame = 0


## The battle's bout: both sides' files (an opponent variant without a glb plays the fighter's first, SelectModel.bout_files),
## a stage of the random stage table (the Legend route, docs/04 2.2.2), both sides' stats; then the launcher (the viewer, or
## under the arcade GameFlow.legend_bout).
func launch() -> void:
	if out:                                            # its bout is out (the scene changes at the frame's end)
		return
	if skip_bouts:
		out = true
		bout_done({"won": run.battle % 2 == 0, "time": 20, "life_scale": 1.0, "life": 120.0, "end": 1})
		return
	var model := SelectModel.new()
	var h := model.bout_files(run.record.id, run.record.k)
	var o := model.bout_files(run.entries[run.battle] & 0x7f, run.variants[run.battle])
	var at := model.draw_stage(rng.mrg_float)                                        # FUN_0026aa50 (the MRG)
	var stage := model.stage_path(at)
	if not SelectModel.complete(h) or not SelectModel.complete(o) or stage == "":
		message = "No files for this bout: run make import."
		push_warning("LegendFlow: " + message)
		_enter(State.DONE)
		return
	out = true
	var side := human_side()
	var s := [h, o] if side == 0 else [o, h]
	var b := BoutSetup.files(stage, s[0].fighter, s[0].motions, s[0].weapon, s[1].fighter, s[1].motions, s[1].weapon)
	b.legend = [run.record.stats.duplicate(), run.opponent_record().stats.duplicate()]
	b.humans = [side == 0, side == 1]
	b.legend_enter = run.enter[0]
	b.run = {"battle": run.battle}
	b.flow = SCENE
	b.legend_hud = hud_panel(run)
	b.legend_need = LoadHelp.need_of(run)
	launcher.call(b)


## The HUD's Legend panel (BoutHud.legend, `Karman`, docs/05 4.4 "The Legend panel"): the rank DAT_0041a1f0, both levels
## (FUN_002ff270(0 / 1, 1): the run's from its EXP, the opponent's record's or the generated one's), the record's wins (its
## `PK` trophy, FUN_002ff270(1, 0)) and name (FUN_002ffac8, the computer's HUD name) for the ranks 1 .. 4, the battles' results.
static func hud_panel(r: LegendRun) -> Dictionary:
	var o := r.opponent_record()
	var record := r.rank >= 1 and r.rank <= 4
	return {"rank": r.rank, "levels": [r.level(), int(o.get("lv", 1))], "pk": int(o.get("wins", 0)) if record else 0,
		"name": str(o.get("name", "")) if record else "", "results": r.results.duplicate()}


func _launch_viewer(p: BoutSetup) -> void:
	var gf := _flow()
	if gf:
		gf.legend_bout(p)                              # the arcade starts the viewer (its BoutSetup.flow brings it back)
		return
	if not p.draw_picks(picks, rng.mt_float):         # the battle load's random fighters (in the arcade: Arcade.bout_picked)
		push_warning("LegendFlow: no files for the random fighter (make import)")
	BoutViewer.next_bout = p
	get_tree().change_scene_to_file(VIEWER)


## The words of the battle the credit overlay reads from its load on (CreditPrompts._status): the battle DAT_00419720, the boss
## rank DAT_0041a1f0 (non-zero in a record battle: VS LEGEND!!) and FUN_001a1e18(0), the final round past battle 7.
func words() -> Dictionary:
	return {"battle": run.battle, "boss": run.rank, "final": run.battle > LegendRun.BATTLES - 1}


## The bout's result (BoutViewer.flow_result): its result task ran over the bout (`over_bout`: "scored"), the run goes on; without
## a bout (--skip-bouts, a test) the result task over the result's picture.
func bout_done(res: Dictionary) -> void:
	out = false
	BoutViewer.flow_result = {}
	if res.get("scored", false):
		_next()
		return
	image = res.get("image") as Image
	if still:
		still.texture = ImageTexture.create_from_image(image) if image else null
	_start_result(res)


## Phase 5's result task over the bout on the screen, made at the phase's frame 0 (RoundFlow.on_result_task) of the result `res`:
## these screens in the viewer's `layer`, stepped by its ticks; `done` and `end` are the phase's (RoundFlow.next_round).
## Regression: they opened after the whole victory scene, over the bout's last picture.
static func over_bout(layer: Node, res: Dictionary) -> LegendFlow:
	var f: LegendFlow = (load(SCENE) as PackedScene).instantiate()
	f.overlay = true
	layer.add_child(f)
	f.setup()                                          # (once: _ready's too)
	f._start_result(res)
	return f


## FUN_002bc650: the result task is over.
func done() -> bool:
	return result == null or result.done()


## The phase kills it (its +0xe = 4).
func end() -> void:
	_end_result()
	visible = false


## FUN_003003e8, the soul points (FUN_00301740), then the result task (RankKaBa, LegendResult: on the flow under the arcade, its
## LEVEL UP on this screen's letters on its own) with its change screen (FUN_002bf650: LegendChange).
func _start_result(res: Dictionary) -> void:
	won = res.get("won", false)
	run.finish_battle(won)
	run.score(won, res)
	var gf := _flow()
	result = LegendResult.new(run, gf, null if gf else letters)
	result.make_change = func(k: int) -> Object: return LegendChange.new(run, k, _flow())
	_enter(State.RESULT)


## One frame: the next bout's launch (it waits while a challenger's window stops the arcade's scene 8 and for the dim), the result
## screens (they test the challenger themselves), the summary; then the screen's draws.
func step() -> void:
	var gf := _flow()
	var pad := _pad
	_pad = 0
	var held := held_pad() | pad
	var rep := _repeat.step(pad, held, gf.repeat_timing if gf else Pad.REPEAT_DEFAULT)
	match state:
		State.INTRO:
			if gf and gf.challenger >= 0:
				return
			frame += 1
			if loading and gf and gf.screen.dimming:
				_show(true)
				return
			if loading and gf:
				gf.legend_intro(words())
			loading = false
			launch()
		State.RESULT:
			frame += 1
			result.step(pad, rep)
			if result.done() and not overlay:
				_result_done()
		State.SUMMARY:
			frame += 1
			summary.step(pad, held, rep)
			if results_title:
				results_title.step()                   # the window's tasks after the results task [L]
			if summary.done():
				run = null
				_to_select()
	_show(true)


## The result task's end (FUN_002bf358, phase 5 killing it): the table written after a record's change [port], then what the
## battle leads to (FUN_001ad488): the next battle or the summary.
func _result_done() -> void:
	_end_result()
	_next()


func _end_result() -> void:
	if result == null:
		return
	result.end()
	if result.change:
		table.save(save_path)
	result = null
	if still:
		still.texture = null
	image = null


## A key of the screen (the result screens, the change screen and the summary's name entry take the player's pad); `physical` its
## physical key (the pads are read by physical keys, as game/arcade.gd does; KEY_NONE: `code`).
func key(code: Key, _text := "", physical := KEY_NONE) -> void:
	match state:
		State.RESULT, State.SUMMARY:
			_pad |= pad_bits(physical if physical != KEY_NONE else code)
		State.DONE:                                    # under the arcade Esc is its pause menu's
			if code in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER] or code == KEY_ESCAPE and _flow() == null:
				_to_select()
	_show()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.pressed and not event.echo:
			key(event.keycode, char(event.unicode) if event.unicode > 0 else "", event.physical_keycode)
		return
	var p := Pad.press(event, _sticks)                 # the player's joypad
	if p.x == human_side():
		joy(p.y)


## Pad bits the player's joypad pressed (a button, the D-pad or the stick).
func joy(bits: int) -> void:
	match state:
		State.RESULT, State.SUMMARY:
			_pad |= bits
		State.DONE:
			if bits & (Pad.START | Pad.BUTTONS):
				_to_select()
	_show()


## The pad bit of key `k` (0 none): the player's keys, Enter, Space.
func pad_bits(k: Key) -> int:
	return int(Pad.KEYS[human_side()].get(k, EXTRA_KEYS.get(k, 0)))


## The player's held bits (its keys and joypad now).
func held_pad() -> int:
	var p := Pad.held(human_side(), &"legend")
	for k in EXTRA_KEYS:
		if Input.is_physical_key_pressed(k):
			p |= EXTRA_KEYS[k]
	return p


## The player's side, the human's in the run's bouts (DAT_00419716, FUN_001af708): 1 when the arcade's player is on side 2.
static func human_side() -> int:
	var gf := _flow()
	return 1 if gf and gf.player == 1 else 0


## The result screens' end (FUN_001ad488): the next battle (FUN_001acce8, GameFlow.legend_next), after battle 8 the summary (the
## results scene 0x36 under the arcade, GameFlow.legend_done; on its own here: RankKarm with its title window on the parchment).
func _next() -> void:
	var gf := _flow()
	if run.battle < LegendRun.BATTLES:
		if gf:
			gf.legend_next()
		intro()
	else:
		table.save(save_path)
		if gf:
			gf.legend_done()                           # the arcade's summary (GameFlow.summary) takes the run
			run = null
			message = ""
			state = State.DONE
			return
		summary = LegendSummary.new(run, null, letters)
		summary.save_path = save_path
		results_title = ResultsScreen.title_window(ResultsScreen.KIND_LEGEND)
		if art:
			results = ResultsView.new(self)
			add_child(results)
			move_child(results, art.get_index() + 1)
		_enter(State.SUMMARY)


## The arcade's flow while it runs this Legend run (scene 8, then the summary's scene 0x36, in the Legend mode), else null.
static func _flow() -> GameFlow:
	var gf := GameFlow.current
	var on := gf and gf.mode == GameFlow.MODE_LEGEND and gf.scene in [GameFlow.BATTLE, GameFlow.RESULTS]
	return gf if on else null


func _to_select() -> void:
	state = State.DONE
	var gf := _flow()
	if gf:                                             # [port] a run without its files ends the game (scene 0x10); not once
		if gf.scene == GameFlow.BATTLE and gf.next_scene < 0:   # the run went on to the results (legend_done's goto)
			gf.game_over()
		return
	if is_inside_tree() and ResourceLoader.exists(SELECT):
		get_tree().change_scene_to_file.call_deferred(SELECT)


## The screen's texts (the result's or the summary's draws, under their letters' on its own) and a redraw of the windows and
## sprites.  `advance`: a frame of step(), the letters' tasks run once and the draws are made anew; a key or the set-up only redraw
## what the last frame made (regression: each key event ran the letters one frame more).
func _show(advance := false) -> void:
	if label == null:
		return
	if advance:
		letters.step()
		var scene := []
		match state:
			State.RESULT:
				scene = result.draws(letters.font) if result else []
			State.SUMMARY:
				scene = summary.draws(letters.font)
		letters.draws = scene + letters.draws
		letters.take_sounds()                          # [port] no sounds on its own
		if _flow() == null and not letters.tasks.is_empty() and view.fx_sprites.is_empty():
			view.fx_sprites = _fx_sprites()
	view.show_frame(letters)
	still.visible = state == State.RESULT and still.texture != null
	art.queue_redraw()
	if results:
		results.visible = state == State.SUMMARY
		results.queue_redraw()
	label.text = _label_text()


## The effect set's sprites for the letters, once.
static func _fx_sprites() -> Dictionary:
	if not _fx_loaded:
		_fx_loaded = true
		_fx = ARCADE.fx_sprites()
	return _fx


## The result screens' windows (later-made first, ResultsView.windows [L]) and sprites over them; the summary's parchment
## (the a2 picture of the run's fighter, ResultsScreen.parchment) under ResultsView.
func _draw_art() -> void:
	var r := BoutHud.fit_rect(art.size)
	match state:
		State.RESULT:
			if result == null:                         # the phase ended it
				return
			var xf := Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position)
			var sf := SysFont.shared()
			art.draw_set_transform_matrix(xf)
			var ws := result.windows()
			ws.reverse()
			for w in ws:
				w.draw(art, sf)
			ResultsView.draw_sprites(art, xf, result.sprites(), sf)
			art.draw_set_transform_matrix(Transform2D.IDENTITY)
		State.SUMMARY:
			var tex: Texture2D = LoadScreen.pictures().get(ResultsScreen.parchment(int(summary.run.record.id)))
			if tex:
				art.draw_texture_rect(tex, r, false)


func _label_text() -> String:
	return message if state == State.DONE else ""
