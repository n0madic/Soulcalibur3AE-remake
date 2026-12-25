extends CanvasLayer
## The arcade (docs/08 phase 5): the autoload `Arcade` that runs the game's scene manager (GameFlow, engine/game_flow.gd) over the
## remake's scenes.  It is idle until the entry scene res://game/arcade.tscn runs; then it steps the flow once a game frame in
## whatever scene is current, reads both players' pads (keys and joypads) and coins, changes the Godot scene when the flow's scene needs one (the
## character select for scene 0x0b, the viewer for a bout of scene 8, the entry scene for the screens of the others), and draws
## the screens of the scenes without a Godot scene of their own (the logos' pictures, the title's stage on a TitleView and the
## texts of the flow's `scene_draws`, the mode select, the ranking screen's pages of Rankings on a RankingView over the last
## bout's stage under the panorama, a cleared run's results with the ranking name entry), scene 8's phases over the bout's viewer,
## which runs on under them (the continue's count, the game over's fade, a challenger's stop), a ranking name entry
## running outside the results, the curtain and the scene changes' fade.  The game's music and the sounds outside a bout play on
## an ArcadeSound (game/arcade_sound.gd), the flow's letters (GameFlow.text: the credit overlay's lines CreditPrompts, the GAME
## OVER letters, NEW CHALLENGER!!) on a BattleTextView; each frame of a bout gives the flow its words (CreditPrompts.words_of).  The rankings are kept in Rankings.SAVE_PATH, the operator's settings (OperatorSettings, each bout gets a copy)
## in OperatorSettings.PATH.
##
##   godot --path remake res://game/arcade.tscn [-- --coins] [--title] [--set=ITEM=VALUE] [--console-attract[=all|off]] [--demo-reel] [--now-loading] [--touch] [--arcade-shot=PNG --shot-frames=N]
##
## The game's pads (Pad): P1 arrows, Z X C V = A B K G, 1 = Start; P2 I K J L, Y U O P, 2 = Start; or a joypad per side.  Keys
## 5 / 6 = coin; F2 opens the game options (SettingsMenu, game/settings_menu.gd: the operator's settings, the game paused; on a
## desktop the start shows a few seconds of SettingsHint, game/settings_hint.gd, to say so); Esc the pause menu (PauseMenu,
## game/pause_menu.gd: continue, the game options, a fresh game at the title, or quit).  On a touch screen the touch controls
## (TouchView, game/touch_view.gd, on a layer of their own) play P1 and their pause button opens the pause menu, which then has
## DEVICE OPTIONS too (DeviceSettings, user://device.cfg); --touch gives a desktop the touch controls on the mouse's touches.
## A joypad's Back and Android's Back are Esc (`escape`); on a phone the game pauses when the app leaves the screen or loses the
## focus (`left_screen`; not yet checked on a phone).  The picture's shape on the screen is ScreenFit's (game/screen_fit.gd: a window
## narrower than 4:3 letterboxed, DEVICE OPTIONS' FRAME 4:3 and 3D SCALE).  The select and the bout read the
## same pads, with keys of their own besides.  --coins turns free play off (a credit per coin), --title starts at the title screen (no logos), --set changes an operator setting and saves it (e.g.
## --set=round_time=60, --set=neutral_guard=on, --set=area=0 for Japanese), --console-attract adds the console's attract step 2 as the
## console plays it (the exhibition a3 0xa1 and the demonstrations of Zasalamel, Tira and Setsuka, game mode 10,
## GameFlow.console_attract), --console-attract=all with every fighter's demonstration (25, not the console's three),
## --console-attract=off leaves it out; without any the release build plays all of them and a debug build none
## (console_attract_of); --demo-reel plays the exhibition and the 25 demonstrations one after the other from the start, with no
## other attract bout and no logo, title or ranking screen between them (GameFlow.demo_reel; Left / Right end the piece for the
## one before / after it, GameFlow.reel_step; no PRESS START, DEMONSTRATION or credit line over them, GameFlow.overlay, and no
## start-up hint; a join plays a game as ever); --now-loading keeps the console's load
## screen (the VS picture with NOW LOADING, about 2.9 s) before them, which the remake skips (BattleLoad.quick_screens);
## --arcade-shot saves the window after N frames and quits.
## The mode select draws its stage (a TitleView of ModeSelectView.STAGE) and its sprites and windows (ModeSelectView), the
## ranking screen the last bout's stage (a TitleView of GameFlow.ranking_stage, TitleView.play_panorama) and its page
## (RankingView); the results their fighter's parchment (GameFlow.picture, a2 0x15c ..) under the flow's texts (ResultsScreen);
## without their assets each falls back to text.

const ENTRY := "res://game/arcade.tscn"
const SELECT := "res://select/select.tscn"
const VIEWER := "res://viewer/viewer.tscn"
const LEGEND := "res://game/legend.tscn"
const FX_PACK := "res://assets/fx_0000.glb"   # the effect set (a2/0000): the letters' banner sprites
const TICK := 1.0 / 59.94
const MAX_STEPS := 4                       # game frames per rendered frame at most
const LAYER := 100
const RENDER_PROBLEM_LAYER := 128          # over every menu and overlay
const PLAYBACK_PHASES := [6, 7, 0x19]      # a bout's stage intro, entrances, ending (RoundFlow.phase): Start skips them, `touch_playback`
const COIN_KEYS := {KEY_5: 0, KEY_6: 1}
const REEL_KEYS := {KEY_LEFT: -1, KEY_RIGHT: 1}   # --demo-reel's browse: the piece before / after (GameFlow.reel_step)
const BG := Color(0.03, 0.03, 0.05)
const TEXT_COLOR := Color(0.92, 0.9, 0.85)
const HIGHLIGHT := Color(1.0, 0.82, 0.35)
const RANKING_ROWS := 10                   # the ranking's text without its art: a short page's rows (RankingView.TOP_SHORT + 1)
const MONO := ["Menlo", "DejaVu Sans Mono", "Consolas", "Courier New", "monospace"]
const FLAG_ON := ["on", "true", "1"]           # --set's flag values
const FLAG_OFF := ["off", "false", "0"]

var flow: GameFlow                         # null: idle
var _acc := 0.0
var _coins := PackedInt32Array([0, 0])
var _bg: ColorRect
var _still: TextureRect                    # the last bout's frame behind scene 8's phases where no bout runs on under them
var _held: TextureRect                     # the picture the display holds under a dim (`_hold`), over everything but the fades
var _held_black := 0.0                     # the black already in it
var _held_dimmed := false                  # a dim held it last frame
var _last: Image                           # the picture of the bout `_change` leaves (null: none taken)
var _drew_bout := false                    # `_render` set this frame's covers with a bout's viewer on screen
var _title: TitleView                      # the title's (or the mode select's) stage while the scene runs
var _modes: ModeSelectView                 # the mode select's sprites and windows while scene 7 runs
var _rank: RankingView                     # the ranking screen's page while scene 0x0a runs (from its set-up)
var _results: ResultsView                  # the results' windows while scene 0x36 runs
var _staff: StaffView                      # the staff roll's pictures and boxes while scene 0x2f runs
var _art: Control                          # the scenes' pictures (GameFlow.picture) on the 4:3 frame
var _picture := -1
var _screen: Label
var _credits: Label
var _fade: ColorRect                       # the colour's fade (ScreenFade.color x shown)
var _dim: ColorRect                        # the brightness (black at ScreenFade.black())
var _text: BattleTextView                  # the flow's letters (GameFlow.text)
var _curtain: CurtainView                  # the flow's curtain (GameFlow.curtain), over the letters, under the fades
var _xfade: CrossFadeView                  # the flow's cross-fade (GameFlow.xfade), over the curtain, under the fades
var _sound: ArcadeSound
var _menu: SettingsMenu                    # the game options while open (F2)
var _hint: SettingsHint                    # "PRESS F2 FOR GAME OPTIONS" for a few seconds from the start, over everything (desktops; not the reel's)
var device := DeviceSettings.new()         # the device's own settings (the touch controls')
var touch: TouchView                       # the touch controls on a touch screen, else null
var _pause: PauseMenu                      # the pause menu while open (Esc)
var screen_fit: ScreenFit                  # the picture's shape on the screen (from the start)
var pause_on_focus_out := OS.has_feature("mobile")   # the app's leaving the screen pauses the game (desktops' windows lose the
                                                     # focus all the time: a shot or a bench run from a shell would stop)
var _shown: Image
var _drawn_black := 0.0                    # the black over the last frame's picture (`_render`)
var grab := Callable()                     # () -> Image: the last picture drawn, a test's
var _render_problem: Control               # RenderCheck's reason over everything, the game stopped (null: none)
var _shot := ""
var _shot_frames := 120


func _ready() -> void:
	layer = LAYER
	_bg = ColorRect.new()
	_bg.color = BG
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_still = TextureRect.new()
	_still.set_anchors_preset(Control.PRESET_FULL_RECT)
	_still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_still.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_still.modulate = Color(0.55, 0.55, 0.55)
	_still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_still)
	_held = _still.duplicate() as TextureRect
	_held.modulate = Color.WHITE
	_held.visible = false
	add_child(_held)
	_art = Control.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.draw.connect(_draw_art)
	add_child(_art)
	_screen = _label(28, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(MONO)
	_screen.add_theme_font_override("font", mono)
	_credits = _label(20, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_BOTTOM)
	_credits.offset_bottom = -24
	_fade = _cover()
	_dim = _cover()                                       # the brightness scales the whole picture, the colour too [L]
	visible = false


func _cover() -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(0, 0, 0, 0)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


func _label(size: int, h: HorizontalAlignment, v: VerticalAlignment) -> Label:
	var l := Label.new()
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 32)
	l.horizontal_alignment = h
	l.vertical_alignment = v
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", TEXT_COLOR)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


## The arcade's start (the entry scene's first run): a new flow, the Legend table for the attract's bosses, a fighter can play
## when its files are in (FUN_001e7040's role here); `args` the command line's (the tests give their own), `debug` the build's.
func start(args := OS.get_cmdline_user_args(), debug := OS.is_debug_build()) -> void:
	var r := GameRng.new()
	r.seed_all(Time.get_ticks_usec() & 0xfff)              # the boot's seed range (FUN_00155838)
	flow = _new_flow(r)
	flow.settings.load_from()
	TextBank.shared().english = flow.settings.english()     # the texts' language (DAT_0055bd55)
	var step2 := console_attract_of(args, debug)
	flow.console_attract = step2 != Step2.OFF
	if step2 == Step2.ALL or step2 == Step2.REEL:
		flow.demo_fighters = EnbuDemo.all_fighters()
	flow.demo_reel = step2 == Step2.REEL
	BattleLoad.quick_screens = not args.has("--now-loading")   # the demonstrations' and the exhibition's load screen kept
	for a in args:
		if a == "--coins":
			flow.free_play = false
		elif a.begins_with("--set="):
			_set_option(a.trim_prefix("--set="))
		elif a == "--title":
			flow.goto(GameFlow.TITLE, 1)                    # (a dim's black to fade in from)
		elif a.begins_with("--arcade-shot="):
			_shot = a.trim_prefix("--arcade-shot=")
		elif a.begins_with("--shot-frames="):
			_shot_frames = a.trim_prefix("--shot-frames=").to_int()
		elif a == "--touch":                                # a desktop's touch screen: the mouse's touches
			DeviceSettings.touch_screen = true
			Input.emulate_touch_from_mouse = true
	if flow.demo_reel:                                      # straight into the reel's first piece: no logos, no title (after the
		flow.attract_bout()                                 # flags; regression: --title's scene replaced it and the exhibition was lost)
	if _sound == null:
		_sound = ArcadeSound.new()
		add_child(_sound)
	if _text == null:
		_text = BattleTextView.new()
		_text.fx_sprites = fx_sprites()
		add_child(_text)
		move_child(_text, _fade.get_index())              # over the screens, under the fade
	if _curtain == null:
		_curtain = CurtainView.new()
		add_child(_curtain)
		move_child(_curtain, _fade.get_index())
	if _xfade == null:
		_xfade = CrossFadeView.new()
		add_child(_xfade)
		move_child(_xfade, _fade.get_index())
	move_child(_held, _fade.get_index())
	_bind_views()
	if _hint == null and DeviceSettings.keyboard and not flow.demo_reel:   # it names a key: the desktops' only; the reel shows no text
		_hint = SettingsHint.new()
		add_child(_hint)                                  # last: over the fades, the screens' own fade-ins leave it alone
	device.load_from()
	if screen_fit == null:                                # FRAME and 3D SCALE where DEVICE OPTIONS can change them
		screen_fit = ScreenFit.new(device if DeviceSettings.touch_screen else DeviceSettings.new())
		add_child(screen_fit)
		move_child(screen_fit, _dim.get_index() + 1)     # over the screens and the fades, under the menus and the hint
	if touch == null and DeviceSettings.touch_screen:
		_add_touch()
	visible = true


## The touch controls on a layer of their own under the tree's root (this layer hides itself between the flow's screens), their
## pause button opening the pause menu (`escape`), the open menu's items and rows left to it (`_menu_hit`).
func _add_touch() -> void:
	var top := CanvasLayer.new()
	top.layer = TouchView.LAYER
	top.process_mode = Node.PROCESS_MODE_ALWAYS
	touch = TouchView.new(device)
	touch.pause_pressed.connect(escape)
	touch.menu_hit = _menu_hit
	top.add_child(touch)
	RenderingServer.frame_pre_draw.connect(_touch_share)
	get_tree().root.add_child.call_deferred(top)


## A new flow on the saved Legend table and rankings (the start's, and the pause menu's way back to the title), the current one.
func _new_flow(r: GameRng) -> GameFlow:
	var f := GameFlow.new(r)
	f.skip_setup = true                                     # the cabinet's start-up check is not part of the port
	GameFlow.current = f
	f.legend_table = LegendFlow.load_table()
	f.rankings.load_from()
	f.rankings_path = Rankings.SAVE_PATH
	f.legend_save_path = LegendFlow.save_path
	var model := SelectModel.new()
	f.can_play = func(id: int) -> bool: return not model.variants_of(id).is_empty()
	return f


## The views that draw the flow's own objects (its curtain, its cross-fade) on the current flow.
func _bind_views() -> void:
	_curtain.curtain = flow.curtain
	_xfade.bind(flow.xfade)


## The effect set's sprites ({} without fx_0000.glb).
static func fx_sprites() -> Dictionary:
	if not ResourceLoader.exists(FX_PACK):
		return {}
	var pk := (load(FX_PACK) as PackedScene).instantiate()
	var sprites: Dictionary = WeaponTrail.load_pack(FighterFx.fx_pack(pk))[0]
	pk.free()
	return sprites


## --set=ITEM=VALUE: an operator setting (OperatorSettings.ITEMS: its property name; a number, or on / off) changed and saved in
## user://operator.cfg, as the test menu would.  The test menu's screens (the item records at 0x45f3e0, docs/04 5.1) are the
## cabinet's and outside the port (docs/08 "out of scope").
func _set_option(arg: String) -> void:
	var o := parse_option(arg)
	if o.is_empty():
		return
	flow.settings.set(o.name, o.value)
	flow.settings.save_to()
	TextBank.shared().english = flow.settings.english()


## ITEM=VALUE as {name, value}: a flag takes on / true / 1 or off / false / 0, the others an integer of their list; {} (with a
## warning) for anything else.
static func parse_option(arg: String) -> Dictionary:
	var kv := arg.split("=")
	var it: Array = []
	for i in OperatorSettings.ITEMS:
		if kv.size() == 2 and i[0] == kv[0]:
			it = i
	if it.is_empty():
		push_warning("Arcade: --set=%s: no such operator setting" % arg)
		return {}
	var values: Array = it[1]
	var t := kv[1].to_lower()
	if values.is_empty():
		if t in FLAG_ON or t in FLAG_OFF:
			return {"name": kv[0], "value": t in FLAG_ON}
		push_warning("Arcade: --set=%s: a flag is on or off" % arg)
		return {}
	if t.is_valid_int() and t.to_int() in values:
		return {"name": kv[0], "value": t.to_int()}
	push_warning("Arcade: --set=%s: not one of %s" % [arg, values])
	return {}


func _process(delta: float) -> void:
	_check_render()
	if flow == null:
		var cur := get_tree().current_scene
		if cur == null or cur.scene_file_path != ENTRY:
			return
		start()
	var want := _acc + delta
	_acc = minf(want, TICK * MAX_STEPS)
	flow.stall(want - _acc)                           # the time dropped (a load's stall): the vblank handler counts it all the same
	while _acc >= TICK:
		_acc -= TICK
		var cur := get_tree().current_scene
		if flow.scene == GameFlow.BATTLE and cur is BoutViewer and (cur as BoutViewer).bout:
			flow.battle_words = CreditPrompts.words_of((cur as BoutViewer).bout)   # the bout's globals for the credit overlay
		flow.step(_pads(), _coins)
		_coins = PackedInt32Array([0, 0])
		_follow()
		_title_frame()
		_results_frame()
		_staff_frame()
		_sound.frame(flow)
		if _hint:
			_hint.step()
	_touch_frame()
	_render()
	_viewer_left.call_deferred()                      # after every scene's own frame
	if _shot != "":
		_shot_frames -= 1
		if _shot_frames == 0:
			get_viewport().get_texture().get_image().save_png(_shot)
			get_tree().quit()


## The device cannot draw the port's picture (RenderCheck: not Forward+, or an effect without a device or its shader): say why on
## the screen and stop the game, instead of running it on a wrong picture.
func _check_render() -> void:
	if _render_problem == null:
		var why := RenderCheck.problem()
		if why != "":
			show_render_problem(why)


func show_render_problem(why: String) -> void:
	var top := CanvasLayer.new()
	top.layer = RENDER_PROBLEM_LAYER
	top.process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	top.add_child(bg)
	var text := Label.new()
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 48)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_font_size_override("font_size", 28)
	text.add_theme_color_override("font_color", TEXT_COLOR)
	text.text = RenderCheck.message(why)
	bg.add_child(text)
	get_tree().root.add_child(top)                    # not under this layer, which hides itself between the flow's screens
	_render_problem = bg
	get_tree().paused = true


## The text on the screen for a device that cannot draw the game, "" when it can (tests).
func render_problem_text() -> String:
	return (_render_problem.get_child(0) as Label).text if _render_problem else ""


## The flow's static reference must not outlive the autoload: GameFlow.current holds the flow and with it the can_play lambda, a
## function of this script.  Left to the scripts' teardown at the engine's exit it was freed after this script and Godot aborted
## ("recursive_mutex lock failed", exit code 134) [L: clearing it alone ends the abort].
func _exit_tree() -> void:
	if GameFlow.current == flow:
		GameFlow.current = null


## Android's Back (quit_on_go_back off) and, on a phone, the app's leaving the screen; both come while the tree is paused too.
## Both deferred: SceneTree passes the application's notifications down with propagate_notification, every node busy with its
## children while it runs, so the pause menu's add_child would fail there (the tree paused under a menu outside it).
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			go_back.call_deferred()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:   # TouchView's too
			if pause_on_focus_out:
				left_screen.call_deferred()


## Android's Back: Esc's step (`escape`); over a device that cannot draw the game (RenderCheck's screen) the app's end, as
## nothing else is left to do there.
func go_back() -> void:
	if _render_problem != null:
		get_tree().quit()
	elif flow != null:
		escape()


## The app left the screen (home, a call, the notification shade, another app over it): the pause menu, so the game stands when
## it comes back, unless a menu is open already or the game does not run.
func left_screen() -> void:
	if flow != null and _render_problem == null and _menu == null and _pause == null:
		open_pause()


func _input(event: InputEvent) -> void:
	if flow == null:
		return
	if Pad.back_pressed(event):                       # the menus take it themselves while open (the tree paused)
		escape()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if COIN_KEYS.has(event.physical_keycode):
		_coins[COIN_KEYS[event.physical_keycode]] += 1
	elif event.physical_keycode == SettingsMenu.OPEN_KEY:
		open_settings()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == PauseMenu.OPEN_KEY:
		open_pause()
		get_viewport().set_input_as_handled()
	elif flow.demo_reel and REEL_KEYS.has(event.physical_keycode):   # the reel's browse: the piece before / after this one now
		var cur := get_tree().current_scene
		if cur is BoutViewer and (cur as BoutViewer).flow_scene != "" and flow.reel_step(REEL_KEYS[event.physical_keycode]):
			(cur as BoutViewer)._flow_return()        # its end, as the piece's own (GameFlow.bout_done starts the chosen one)


## What runs, for the touch controls: no player in the game or a cut scene (`touch_playback`), a bout (the macros), the
## character select (its L / R).
func _touch_frame() -> void:
	if touch == null:
		return
	var cur := get_tree().current_scene
	var v := cur as BoutViewer
	var phase := v.bout.round.phase() if v != null and v.bout != null else -1
	touch.playback = touch_playback(flow, phase)
	touch.fight = v != null and not _over_bout() and (v.bout == null or v.bout.round.result_task == null)
	touch.select = cur != null and cur.scene_file_path == SELECT


## The touch controls show only START and the pause button: nobody plays (the logos, the title, the attract, the rankings), the
## staff roll, a bout (its RoundFlow phase `phase`, -1 none) in a cut scene that only Start skips (the stage intro, the
## entrances, the ending: PLAYBACK_PHASES; the K.O. replay's K turns its camera, so it keeps them all).
static func touch_playback(f: GameFlow, phase := -1) -> bool:
	return f.player < 0 or f.scene == GameFlow.STAFF or phase in PLAYBACK_PHASES


## The game options (SettingsMenu) on the flow's settings, the tree paused while they are open; the open menu when there is one.
func open_settings() -> SettingsMenu:
	if _menu != null:
		return _menu
	if _hint:
		_hint.finish()
	_menu = SettingsMenu.new(flow.settings)
	_menu.play_sound = func(n: int) -> void: _sound.ui_sound(n, flow.bgm.buses)
	_menu.closed.connect(func() -> void:
		_menu = null
		_resync())
	add_child(_menu)
	_menu.open(get_tree())
	return _menu


## The pause menu (PauseMenu, Esc) over everything, the tree paused while it is open; the open menu when there is one.
func open_pause() -> PauseMenu:
	if _pause != null:
		return _pause
	if _hint:
		_hint.finish()
	_pause = PauseMenu.new(device if DeviceSettings.touch_screen else null)
	_pause.play_sound = func(n: int) -> void: _sound.ui_sound(n, flow.bgm.buses)
	_pause.settings = flow.settings
	_pause.chosen.connect(_paused_choice)
	add_child(_pause)
	_pause.open(get_tree())
	return _pause


## The pause menu's choice (with the tree still paused): the game goes on, a fresh game at the title, or the end.
func _paused_choice(item: int) -> void:
	_pause = null
	match item:
		PauseMenu.TITLE:
			quit_to_title()
		PauseMenu.QUIT:
			get_tree().quit()
	_resync()


## A press made while the tree was paused is no new press of the flow's next frame, a touch made in a menu none of the game's
## readers' (TouchLatch.restart: they polled last before it).
func _resync() -> void:
	Pad.touch.restart()
	if flow:
		flow.hold_pads(_pads())


## Esc's step for the touch controls' pause button, Android's Back and a joypad's Back: the pause menu; in an open menu its step
## back (the options left, the pause menu's CONTINUE).
func escape() -> void:
	if _menu != null:
		_menu.leave()
	elif _pause != null:
		_pause.back()
	else:
		open_pause()


## A touch at `at` (viewport pixels) is the open menu's, not the touch controls' stick: a pause item, an options row.
func _menu_hit(at: Vector2) -> bool:
	if _menu != null:
		return _menu.claims(at)
	return _pause != null and _pause.claims(at)


## The pause menu's RETURN TO TITLE (the remake's: the game has no way out of a game in hand): the game in hand dropped with its
## Godot scene and sounds, a fresh flow (`_new_flow`) on the same operator settings, credits and attract options starts the
## title, faded in from black.  The Legend table and the rankings come back as saved (a Legend run's table is saved at its end).
func quit_to_title() -> void:
	var old := flow
	BoutViewer.next_bout = null
	BoutViewer.flow_result = {}                       # a bout's result left behind would end the next scene 8 at once (`_follow`)
	flow = _new_flow(old.rng)
	flow.settings = old.settings
	flow.credits = old.credits
	flow.console_attract = old.console_attract
	flow.demo_fighters = old.demo_fighters
	flow.demo_reel = old.demo_reel
	_bind_views()
	for v in [_title, _modes, _rank, _results, _staff]:   # the screens' views hold the old flow's objects: made anew
		if v:
			(v as Node).queue_free()
	_title = null
	_modes = null
	_rank = null
	_results = null
	_staff = null
	_sound.stop_all(flow.bgm)
	_coins = PackedInt32Array([0, 0])
	flow.start_title()
	var cur := get_tree().current_scene
	if cur == null or cur.scene_file_path != ENTRY:
		get_tree().change_scene_to_file(ENTRY)
	_render()                                         # this frame's covers: black over the frame the bout's viewer left.
	# Regression: the menu goes and the viewer leaves in this frame while the arcade, paused, still had a bout's covers (the
	# dark background hidden): the frame showed the engine's grey clear colour, held while the title's stage loaded.


## Both sides' held pad bits from the keys, the joypads and the touch controls (the flow's own reading of them, Pad.held).
func _pads() -> PackedInt32Array:
	return PackedInt32Array([Pad.held(0, &"flow"), Pad.held(1, &"flow")])


## Scene 8 runs its phases 8 / 9 or a challenger's window: over the bout's viewer (GameFlow.live_bout), else over the last
## bout's picture.
func _over_bout() -> bool:
	return flow.scene == GameFlow.BATTLE and (flow.phase != GameFlow.PHASE_BOUT or flow.challenger >= 0)


## The Godot scene the flow's scene needs: a bout's return (BoutViewer.flow_result), the select or the viewer once their scene
## has started (after the fade), the entry scene for every other.
func _follow() -> void:
	if flow.next_scene >= 0:
		return
	var cur := get_tree().current_scene
	var path := cur.scene_file_path if cur else ""
	match flow.scene:
		GameFlow.BATTLE:
			if path == ENTRY and not BoutViewer.flow_result.is_empty():
				var res := BoutViewer.flow_result
				BoutViewer.flow_result = {}
				flow.bout_done(res)
			elif not flow.launch.is_empty() and flow.challenger < 0:     # no bout starts while a challenger stops scene 8
				var l := flow.take_launch()
				if l.kind == "legend":                      # a Legend bout's result: its result screens (phase 5)
					_change(LEGEND)
				else:
					_bout(l)
		GameFlow.LOAD:
			if not flow.launch.is_empty():
				_select(flow.take_launch())
		_:
			if path != ENTRY:                          # the Legend's summary is scene 0x36's (GameFlow.summary)
				_change(ENTRY)


## The Godot scene `path` from the next frame on.  A bout on the screen leaves its camera (BoutViewer.park_camera) and, within
## scene 8 (a continue's new load), its last picture for the frame between (`_viewer_left`).
func _change(path: String) -> void:
	var v := get_tree().current_scene as BoutViewer
	if v != null and v.bout != null and v.flow_scene != "":
		v.park_camera()
		_last = v.last_picture() if flow.scene == GameFlow.BATTLE else null
	get_tree().change_scene_to_file.call_deferred(path)


## The console's attract step 2 (GameFlow.console_attract): off; the console's (the exhibition and its three demonstrations);
## all, every fighter's demonstration after the exhibition (EnbuDemo.all_fighters, GameFlow.demo_fighters); reel, all of them
## back to back from the start, no other attract bout and no scene between them (GameFlow.demo_reel).
enum Step2 { OFF, CONSOLE, ALL, REEL }


## The attract's step 2 (Step2): every fighter's demonstrations (ALL) in the release build (the export template, the remake's own
## launch), off in a debug one (the editor, the tests: the arcade's attract alone), unless --console-attract (the console's three),
## --console-attract=all, --demo-reel (REEL) or --console-attract=off says otherwise; the last of them counts.
static func console_attract_of(args: PackedStringArray, debug: bool) -> int:
	var out := Step2.OFF if debug else Step2.ALL
	for a in args:
		match a:
			"--console-attract":
				out = Step2.CONSOLE
			"--console-attract=all":
				out = Step2.ALL
			"--console-attract=off":
				out = Step2.OFF
			"--demo-reel":
				out = Step2.REEL
	return out


## The mode's select (scene 0x0b): select/select.gd reads GameFlow.current's mode and player; the Legend mode's select runs the
## Legend run.
func _select(_l: Dictionary) -> void:
	_change(SELECT)


## A bout of scene 8 in the viewer (`bout_picked`); the viewer comes back here.
func _bout(l: Dictionary) -> void:
	var p := bout_picked(l)
	if p == null:
		flow.bout_done({})
		return
	BoutViewer.next_bout = p
	BoutViewer.flow_result = {}
	_change(VIEWER)


## The viewer's bout of launch `l`: the select's ready files ("picked"), else the files of both fighters and the stage (the
## attract bouts; a variant without a glb plays the fighter's first), with the flow's mode, sides and settings; the battle load
## picks Olcadan's fighter anew for every bout (BoutSetup.draw_picks on the flow's counters); null without files.
func bout_picked(l: Dictionary) -> BoutSetup:
	var picked: BoutSetup = l.get("picked")
	var p: BoutSetup
	if picked:
		p = picked.copy()                               # the launch's own stays as it is (a training's bout launches again)
	elif l.has("demo"):                                 # the console's demonstration: P1's files alone (EnbuDemo.files)
		var fs := EnbuDemo.files(int(l.demo), int(l.get("k1", 0)))
		if fs.is_empty():
			push_warning("Arcade: no files for the demonstration %s (make import)" % [l])
			return null
		p = BoutSetup.files(fs.stage, fs.fighter, fs.motions, fs.weapon)
		p.demo = int(l.demo)
	elif l.has("human"):
		p = _run_files(l)
		if p == null:
			return null
	else:
		var model := SelectModel.new()
		var a := model.bout_files(l.p1, l.k1)
		var b := model.bout_files(l.p2, l.k2)
		var stage := model.stage_path(Vector2i(l.stage, 0))
		if not SelectModel.complete(a) or not SelectModel.complete(b) or stage == "":
			push_warning("Arcade: no files for the bout %s (make import)" % [l])
			return null
		p = BoutSetup.files(stage, a.fighter, a.motions, a.weapon, b.fighter, b.motions, b.weapon)
	if not p.draw_picks(flow.pick_counters, flow.rng.mt_float):
		push_warning("Arcade: no files for the random fighter of %s (make import)" % [l])
		return null
	p.flow = ENTRY
	p.mode = l.get("mode", GameFlow.MODE_NONE)
	p.battle_kind = l.get("battle_kind", 0)
	if int(l.get("boss", 0)) != 0:                        # the attract's Legend boss bout: its rank and record (PROFILEK)
		p.boss = int(l.boss)
		if flow.legend_table and p.boss <= flow.legend_table.records.size():
			p.boss_record = flow.legend_table.records[p.boss - 1].duplicate()
	p.humans = l.get("humans", [false, false] if p.mode in [GameFlow.MODE_ATTRACT, GameFlow.MODE_EXHIBITION, GameFlow.MODE_DEMO]
			else [true, true])
	if l.has("run"):
		p.run = l.run
	if l.get("ending", 0) != 0:                           # the run's last battle: its ending scene (the bout plays it after the win)
		p.ending = l.ending
	if l.has("training"):
		p.training = l.training
	if l.has("exhibition"):                               # the console's exhibition: its a3 scene on the bout (EndingScene)
		p.exhibition = l.exhibition
	if l.has("continuing"):                               # after a continue: the side that alone enters
		p.continuing = l.continuing
	if p.mode == GameFlow.MODE_VERSUS and flow.champion >= 0:   # the side holding the cabinet (DAT_00419dd4): the battle load
		p.incumbent = flow.champion                       # voices its opponent
	p.settings = flow.settings.copy()
	p.versus = flow.versus                                # each side's versus record (+0x51e8: the HUD's trophy)
	p.weapon_words = flow.load_weapon_words(p.ids(), [int(l.get("w1", -1)), int(l.get("w2", -1))])   # the sides' +0x235a /
	# +0x235c after the load (a demonstration's set-up loads its WEAP file 1)
	return p


## A Standard battle's files: the player's pick (the select's) on its side, the run's opponent in its costume (a variant without a
## glb plays the fighter's first) and the run's stage.  null without files.
func _run_files(l: Dictionary) -> BoutSetup:
	var model := SelectModel.new()
	var hs: int = l.human_side
	var o := model.bout_files(l.opponent, l.opponent_k)
	var stage := model.stage_path(Vector2i(l.stage, 0))
	var h: Dictionary = l.human
	if not SelectModel.complete(o) or stage == "" or not SelectModel.complete(h):
		push_warning("Arcade: no files for the battle %s (make import)" % [l])
		return null
	var sides := [h, o] if hs == 0 else [o, h]
	return BoutSetup.files(stage, sides[0].fighter, sides[0].motions, sides[0].weapon, sides[1].fighter, sides[1].motions,
		sides[1].weapon)


func _render() -> void:
	var cur := get_tree().current_scene
	_drew_bout = cur is BoutViewer
	var legend := cur != null and cur.scene_file_path == LEGEND      # its screens stand (frozen under a challenger's window)
	var over_bout := _over_bout() and not legend and not cur is BoutViewer   # (a bout on the screen runs on under them)
	var on_screen := (flow.scene not in [GameFlow.BATTLE, GameFlow.LOAD] or over_bout) and not legend
	# scene 8 between bouts (a bout's end, the next one's start: the entry scene, no viewer) dims the background, not the
	# engine's grey clear colour; regression: every attract bout's end, and the demonstration reel's gaps, showed grey
	var between := flow.scene == GameFlow.BATTLE and not legend and not cur is BoutViewer
	_bg.visible = on_screen or between
	_screen.visible = on_screen
	var pic := flow.picture() if on_screen else -1
	if pic != _picture:
		_picture = pic
		_art.queue_redraw()
	var art := LoadScreen.pictures().has(pic) or flow.scene == GameFlow.TITLE and _title != null and _title.ok \
			or flow.scene == GameFlow.MODE_SELECT and _modes != null and _modes.ok \
			or flow.scene == GameFlow.RANKING and _rank != null and _rank.ok \
			or flow.scene == GameFlow.STAFF and StaffView.available()
	_screen.text = screen_text(flow) if on_screen and not art else ""
	var img: Image = flow.last_result.get("image") if over_bout else null
	if img != _shown:
		_shown = img
		_still.texture = ImageTexture.create_from_image(img) if img else null
	_still.visible = over_bout and _still.texture != null
	_credits.text = entry_text(flow)
	_text.show_frame(flow.text)
	_curtain.show_frame()
	var sf := flow.screen
	_hold(sf, between)
	_fade.color = Color(sf.color, 0.0 if _held.visible else clampf(sf.shown, 0.0, 1.0))   # (a held picture has it)
	var lit := 1.0 - sf.black()
	_dim.color = Color(0, 0, 0, 1.0 - minf(lit / maxf(1.0 - _held_black, ScreenFade.DIM_MIN), 1.0) if _held.visible else 1.0 - lit)
	_touch_share()


## How much of an older picture, the controls in it, the screen shows (TouchView.old_share); again right before the frame is
## drawn: a bout's cross-fade steps after this node.
func _touch_share() -> void:
	if touch != null and _xfade != null:
		touch.old_share = 1.0 - _dim.color.a if _held.visible else _xfade.share()


## The display's hold (ScreenFade.hold, DAT_00398f5c [B03]): from a dim's start the last picture drawn stays up and darkens, the
## scene that made it running on unseen (its sounds go on) [C capture dim_attract1.json], and over scene 8 without a bout on the
## screen (`between`: a viewer gone, the next one or the Legend run's scene not there yet) the last bout's.  Without a picture (a
## headless run) the scene or the dark background shows as it is.
func _hold(sf: ScreenFade, between: bool) -> void:
	if sf.hold and _held.texture == null:
		_hold_picture(_picture_now(), _drawn_black)
	elif not sf.hold and (not between or _held_dimmed):      # the dim's end: black, then what the next scene draws
		_held.visible = false
		_held.texture = null
	_held_dimmed = sf.hold
	if not sf.hold:
		_drawn_black = sf.black()


func _hold_picture(img: Image, black: float) -> void:
	if img == null or img.is_empty():
		return
	_held.texture = ImageTexture.create_from_image(img)
	_held.visible = true
	_held_black = black


## The last picture drawn, null where there is none (a headless run; tests put their own `grab` in).
func _picture_now() -> Image:
	if grab.is_valid():
		return grab.call()
	return null if DisplayServer.get_name() == "headless" else get_viewport().get_texture().get_image()


## The frame's end: a bout's viewer that left the tree in this frame (BoutViewer._flow_return from its own frame, after this
## autoload's `_render` set the covers with the bout on screen, or by `_change`) leaves the frame no scene to draw.  Its last
## picture (`_last`, or the result's image) holds the frame, unless the display holds one already (`_hold`), else (a
## headless run takes no picture) the dark background.  Regression: that frame showed the engine's grey clear colour at every bout's end (the attract's, a won Standard
## battle's before the next VS screen; tests/test_arcade_frame.gd).
func _viewer_left() -> void:
	if not _drew_bout or not is_inside_tree() or get_tree().current_scene is BoutViewer:
		return
	var img: Image = _last if _last else BoutViewer.flow_result.get("image")
	_last = null
	if _held.texture == null:
		_hold_picture(img, _drawn_black)
	_bg.visible = _bg.visible or _held.texture == null


## The title's stage (TitleView) from the title's start, led by TITLE_LEAD frames, then stepped once a game frame (GameFlow.title_time);
## the mode select's stage 49, led by ModeSelectView.LEAD, and its ModeSelectView from its set-up (the scene's first frame: the
## port's loads take none), stepped once a game frame after it; the ranking screen's stage (GameFlow.ranking_stage) under the panorama and its
## RankingView from its set-up (GameFlow.ranking_time 0: FUN_00285be8's first frame; the stage led by RANKING_LEAD), stepped once a game frame after it; each
## dropped with its scene.
func _title_frame() -> void:
	var ranking := flow.scene == GameFlow.RANKING
	var id := GameFlow.TITLE_STAGE if flow.scene == GameFlow.TITLE else ModeSelectView.STAGE if flow.scene == GameFlow.MODE_SELECT \
			else flow.ranking_stage() if ranking else -1
	if _title and (_title.stage_id != id or _title.panorama != ranking):
		_title.queue_free()
		_title = null
	if _modes and flow.scene != GameFlow.MODE_SELECT:
		_modes.queue_free()
		_modes = null
	if _rank and not ranking:
		_rank.queue_free()
		_rank = null
	if id < 0:
		return
	if ranking:
		if _title == null:
			_title = TitleView.new("", id)
			add_child(_title)
			move_child(_title, _bg.get_index() + 1)
			_title.lead(GameFlow.RANKING_LEAD, [], GameFlow.RANKING_SHOWN)
			_title.play_panorama()
		if _rank == null:
			_rank = RankingView.new(flow.page, flow.rankings)
			add_child(_rank)
			move_child(_rank, _title.get_index() + 1)
		elif flow.ranking_time() > 0:
			_title.tick()
			_rank.tick()
			if flow.ranking_time() == flow.ranking_frames() + 1 and _title.ok and not BoutViewer.parked.is_empty():
				BoutViewer.parked.eye = _title.track_eye()   # the views' at the next scene's start: which side the GameCamera takes
		_title.visible = _title.ok
		_rank.visible = _rank.ok
		return
	if _title == null:
		_title = TitleView.new("", id)
		add_child(_title)
		move_child(_title, _bg.get_index() + 1)
		if flow.scene == GameFlow.TITLE:
			_title.lead(GameFlow.TITLE_LEAD, TitleView.dark_cameras(BoutViewer.parked))
		else:
			_title.lead(ModeSelectView.LEAD)
	if flow.scene == GameFlow.MODE_SELECT:
		if _modes == null:
			_modes = ModeSelectView.new(flow.menu, champion(flow), flow.training_time)
			add_child(_modes)
			move_child(_modes, _title.get_index() + 1)
		else:
			_modes.tick(flow.menu, flow.menu_seconds, SelectModel.shown_seconds(flow.menu_seconds, flow.menu_frames, true))
		_modes.queue_redraw()
		_title.tick()
		_title.visible = _title.ok
		return
	if flow.title_time() > 0:                      # its updates run so far (0: the scene's start, before its first)
		_title.tick()
	_title.visible = _title.ok and flow.title_time() > 0


## The results' view (ResultsView) while scene 0x36 runs, over the parchment, redrawn each game frame; dropped with the scene.
func _results_frame() -> void:
	var on := flow.scene == GameFlow.RESULTS and flow.next_scene < 0
	if _results and not on:
		_results.queue_free()
		_results = null
	if not on:
		return
	if _results == null:
		_results = ResultsView.new(flow)
		add_child(_results)
		move_child(_results, _art.get_index() + 1)
	_results.queue_redraw()


## The staff roll's view (StaffView) while scene 0x2f runs, redrawn each game frame; dropped with the scene.
func _staff_frame() -> void:
	var on := flow.scene == GameFlow.STAFF and flow.staff != null
	if _staff and not on:
		_staff.queue_free()
		_staff = null
	if not on:
		return
	if _staff == null:
		_staff = StaffView.new(flow)
		add_child(_staff)
		move_child(_staff, _art.get_index() + 1)
	_staff.queue_redraw()


## The Legend table's first record (the mode select's panel, DAT_00482ac8), {} without a table.
static func champion(f: GameFlow) -> Dictionary:
	if f.legend_table == null or f.legend_table.records.is_empty():
		return {}
	return f.legend_table.records[0]


## The scene's picture (GameFlow.picture, screens.glb) on the 640 x 448 frame centred in the window (as the battle load's).
func _draw_art() -> void:
	var tex: Texture2D = LoadScreen.pictures().get(_picture)
	if tex:
		var r := BoutHud.fit_rect(_art.size)
		BoutHud.draw_picture(_art, tex, r, flow.scene in GameFlow.WIDE_PICTURES)
		if flow.scene == GameFlow.PASSWORD:
			_art.draw_rect(r, Color(0, 0, 0, GameFlow.OVER_SHADE))


## The screen of a scene without a Godot scene of its own (the logos' and the title's without their art).
static func screen_text(f: GameFlow) -> String:
	match f.scene:
		GameFlow.SETUP:
			return "SETUP %3d\nTTL: SOULCALIBUR III" % mini(f.frame * 100 / GameFlow.SETUP_FRAMES, 100)
		GameFlow.ADX, GameFlow.PSOUL, GameFlow.NAMCO:
			return GameFlow.NAMES[f.scene]
		GameFlow.TITLE:                                     # the copyright is the scene's text (GameFlow.scene_draws)
			return "SOULCALIBUR III\nARCADE EDITION"
		GameFlow.MODE_SELECT:
			var items := []
			for i in GameFlow.MENU.size():
				items.append(("[ %s ]" if i == f.menu else "  %s  ") % GameFlow.MENU_NAMES[i])
			return "SELECT MODE\n\n%s\n\n%d" % ["     ".join(items), maxi(f.menu_seconds, 0)]
		GameFlow.RANKING:
			return ranking_text(f)
		GameFlow.PASSWORD:                                  # the letters (GameFlow.text) spell GAME OVER
			return ""
		GameFlow.RESULTS:
			return results_text(f)
		GameFlow.STAFF:                                     # without staff_roll.glb the roll ends at once (StaffRoll.assets)
			return "STAFF ROLL"
		GameFlow.BATTLE:
			if f.challenger >= 0:                           # NEW CHALLENGER!! is the flow's banner (GameFlow.text)
				return ""
	return ""


## The ranking screen's page as text (without its art, RankingView not ok): the title and the first rows (place, name, fighter
## and the page's value: level, soul points, wins, usage rate or clear time; RankingView.page_row).
static func ranking_text(f: GameFlow) -> String:
	var pg: int = GameFlow.PAGES[f.page]
	var lines := [GameFlow.PAGE_TITLES[pg], ""]
	for i in RANKING_ROWS:
		var r := RankingView.page_row(f.rankings, f.page, i)
		var value := ""
		match pg:
			GameFlow.Page.LEGEND_CHARACTERS:
				value = "Lv.%d" % r.lv
			GameFlow.Page.LEGEND_MODE:
				value = "%d SOUL POINTS" % r.value
			GameFlow.Page.VS:
				value = "%d WINS" % mini(r.wins, 999)
			GameFlow.Page.USAGE:
				var rate: float = r.rate
				value = "RATE: %2d.%02d%%" % [int(rate), int(EeMem.f(rate * 100.0)) % 100]
			_:
				value = "%02d'%02d\"%02d" % [r.m, r.s, r.cs]
		var name: String = Roster.name_of(r.id) if pg == GameFlow.Page.USAGE else r.name
		lines.append("%4s  %-11s  %-12s  %s" % ["%d%s" % [i + 1, RankingView.suffix(i)], name.left(11), _fighter(r.id), value])
	return "\n".join(lines)


static func _fighter(id: int) -> String:
	return Roster.name_of(id).left(12)


## The results (scene 0x36) as text: a cleared Standard run's fighter and clear time, or the training's six rows (RankTrai,
## FUN_002bdc30: texts 0x6000060 .. 65 and their values).  The parchment's art (ResultsScreen) stands for it.
static func results_text(f: GameFlow) -> String:
	if not f.ranked_results():
		return "RESULTS"
	var lines := ["RESULTS", ""]
	if f.mode == GameFlow.MODE_TRAINING:
		for r in f.training.rows():
			lines.append("%-22s%14s" % r)
	else:
		lines.append("%s   CLEAR TIME %s" % [_fighter(f.run.human), f.run.time_text()])
	return "\n".join(lines)


## The ranking name entry's overlay as text (its banner and line) over any scene while the system font is missing; with the font
## the flow draws it (NameEntry.runs in GameFlow.text).
static func entry_text(f: GameFlow) -> String:
	var e := f.entry
	if e and e.active() and not f.text.font.ok:
		return "%s\n%s" % [e.banner(), e.line()]
	return ""
