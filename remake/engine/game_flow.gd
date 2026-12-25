class_name GameFlow
extends RefCounted
## The arcade's scene manager (docs/03-engine-and-game-flow.md 2.2 - 2.4.1, docs/08 phase 5): the scene ids of the game's scene table
## (B03 0x41afb8, A10 0x41b5b8), each scene's length in frames, the credits and the join, the mode select, the attract loop (title,
## attract bout, ranking screen, logos) and where a game goes after its bouts.  One `step` is one frame (59.94 a second); the
## game's `sc3_scene_goto(id, delay)` is `goto`: the current scene runs `delay` more frames (its fade) and the next one starts at
## frame 0.  The view (game/arcade.gd) reads `scene` and `frame`, draws the screens, plays the bouts and the select and reports
## back (`select_done`, `bout_done`, `results_done`); what it must start is `launch` (taken once with `take_launch`).
## Pads are the game's raw bits (PAD_*): directions in screen terms, the buttons A / B / K / G, Start 0x8000.
## The Standard mode's run (StandardRun, `run`) goes through scene 8's phases: the next battle after a win, phase 8's continue
## countdown after a loss (`count`), phase 9's game over, the ending's phase 0x19, then the staff roll and the results.
## The game's music (`bgm`, Bgm: one per game, which its bouts take, RoundFlow.use_bgm) and the sounds outside a bout (`sounds`:
## the continue's numbers, the narrator's lines, the global bank's sub-bank 0 entries; the view plays them) follow the scenes (docs/05 5.1 "The music outside the
## battle"); scene 0x10's GAME OVER letters are BattleText's (`text`).  The screen's fades (`screen`, ScreenFade, docs/05 3.3): a goto
## dims the picture over its delay, each scene fades in from a colour at its frame 0, phase 9 and the staff roll's Start fade out.
## The logos' pictures (`picture`), the title's stage and camera (`title_time`, TITLE_*) and the texts the NAMCO and title updates draw
## (`scene_draws`, on the letters' font and text state) are the flow's; the view draws them (game/arcade.gd, game/title_view.gd).
## The setup screen (scene 2: the cabinet's IOP / JVS / dongle check, a wait of SETUP_FRAMES) is the game's; the port's arcade entry
## sets `skip_setup` and goes from the boot to the logos (docs/08: the cabinet's start-up is outside the port).
## The setup screen's checks (scene 2: the clock and battery errors 0x31 / 0x32), the password screen's codec (the online
## service's; scene 0x10 keeps only its length) and the operator's bookkeeping counters (FUN_0026bb20) are the cabinet's and the
## service's, outside the port (docs/08 "out of scope").

# The scene ids (docs/03 2.2).
const BOOT := 0x01
const SETUP := 0x02
const TITLE := 0x06
const MODE_SELECT := 0x07
const BATTLE := 0x08
const RANKING := 0x0a
const LOAD := 0x0b                         # the character select and the battle loader
const NAMCO := 0x0d
const PASSWORD := 0x10
const ADX := 0x1d
const PSOUL := 0x24
const STAFF := 0x2f
const RESULTS := 0x36
const NAMES := {BOOT: "BOOT", SETUP: "SETUP", TITLE: "TITLE", MODE_SELECT: "MODE SELECT", BATTLE: "BATTLE", RANKING: "RANKING",
	LOAD: "SELECT", NAMCO: "NAMCO", PASSWORD: "PASSWORD", ADX: "CRI ADX", PSOUL: "PROJECT SOUL", STAFF: "STAFF ROLL", RESULTS: "RESULTS"}

# The game modes, DAT_0041971e (docs/03 2.3).
const MODE_NONE := 0
const MODE_STANDARD := 1
const MODE_ATTRACT := 9
const MODE_VERSUS := 0xd
const MODE_TRAINING := 0x1a
const MODE_LEGEND := 0x1b
## The mode select's three items (B03 0x4686c0, left to right) and their texts (0x4686d0: the description ids, 1-based).
const MENU := [MODE_LEGEND, MODE_STANDARD, MODE_TRAINING]
const MENU_NAMES := ["LEGEND MODE", "STANDARD MODE", "TRAINING MODE"]
const VBLANK_RATE := 59.94                  # the display's vblanks a second (the game's tick, `GameFlow.stall`)
const MENU_TEXTS := [0x6000006, 0x6000004, 0x6000005]
const MENU_START := 1                      # +0xf4 = 1: the centre item (FUN_00292c28)
const MENU_SECONDS := 20                   # the timer task FUN_00292540(320, 108, 0.7, 0.7, task, 0x14): commits when it runs out
const MENU_COMMIT := 30                    # a button commits from the state's frame 30 (sc3_modeselect_update, +0xf0 >= 0x1e)
const START_SOUND := 0                     # FUN_0019f310(0) in FUN_0019ea20 (not with its third argument, the versus select's):
                                           # a player's Start (join, challenge, continue) and the mode select's commit
const MENU_SOUND := 1                      # FUN_0019f3a0(0) in scene 7: FUN_0027c310(0, 1), sub-bank 0's entry 1 on a move

# The scenes' lengths in frames (docs/03 2.2 / 2.4.1).
const SETUP_FRAMES := 180                  # scene 2's wait for the IOP / JVS / dongle
const ADX_FRAMES := 181                    # sc3_scene1d_update_adx_logo: the goto once its frame is past 0xb4
const PSOUL_FRAMES := 180
const NAMCO_FRAMES := 240
const TITLE_FRAMES := 660                  # sc3_scene06_update_title: DAT_0041a714 > 660 starts the attract bout, TITLE_DIM included
const PASSWORD_TRACKS := [0x14e, 0x14f]    # FUN_0029d128: scene 0x10's music after a game over, after a cleared run (DAT_00419d0e 5)
const PASSWORD_TIMES := [0x13b, 600]       # FUN_001ae588 [B03 0x1ae5c8]: the scene's time DAT_005231d0 [B03 0x522bd0] by the same
const PASSWORD_SETUP := 3                  # sc3_scene10_update_password [B03 0x19c158]: its frame 3 runs FUN_001ae588
const PASSWORD_SORT := 5                   # ... and DAT_005231d0 - 5 frames on sorts the Legend table (`_sort_legend`)
const RESULTS_FRAMES := 600                # a results scene without a task of its own ends here [port: RankStan / RankTrai run on
                                           # RANK_TIMERS / TRAIN_TIMERS and ResultsScreen, RankKarm in game/legend_flow.gd]
## RankStan's states 0 .. 2 (FUN_002bcdd0): [frames (+0x2c), frames before Start may cut them (+0x54)]; state 1 ends when its
## count-up (FUN_002bd150) is done, state 2 arms the name entry, state 3 is done.
const RANK_TIMERS := [[50, 30], [120, 60], [900, 120]]
const RANK_COUNT := 1
const RANK_ENTRY := 2
const RANK_TICK := 4.0                     # FUN_002bccd8's +0x70: the count-up's line 0x2b when it runs below 0, then 4 again
const RANK_LINE_COUNT := 0x2b              # sub-bank 0's entries (FUN_0027c310(0, n), _sub0_sound): the count-up's tick,
const RANK_LINE_IN := 0x29                 # ... a row starting its slide in state 0 (FUN_002bd000 / FUN_002bd9d0),
const RANK_LINE_DOWN := 0x2a               # ... a row landing (FUN_002bd0a8 / FUN_002bda78)
const RANK_DONE := 3
const TRAIN_TIMERS := [[50, 20], [900, 120]]   # RankTrai (FUN_002bdb10): its states' frames and Start locks, done in state 2
const TRAIN_ENTRY := 1                     # ... whose state 1 arms the VS name entry (FUN_001a2668)
const STAFF_OUT := 60                      # FUN_00200338: Start fades the picture and the music out in DAT_0039955f (60) frames
const RANKING_SHORT := 900                 # FUN_00285ac8: DAT_0053e834, the pages of 10 rows
const RANKING_LONG := 2100                 # 27 rows (LEGEND CHARACTERS, CHARACTER USAGE)
## FUN_00285be8's set-up waits for the goto's dim, the sheet a2/0118 (asked for on the scene's 5th frame) and the stage; both come in
## during the dim, so the set-up is the scene's first frame after it, the port's frame 0 [C capture track_ranking1.json: the panorama
## starts at DAT_0041a714 = 31 or 32 in four rankings].  From there the page task's counter (`ranking_time`) runs, the page ending when
## it is past the page's length (sc3_scene_goto(0xd, 0x1e)).  The stage's tasks have run RANKING_LEAD times then and its model has been
## drawn RANKING_SHOWN times, that frame's included (as at a fight's first frame); a stage that loads faster is ahead by more (0250 by 9).
const RANKING_LEAD := 7
const RANKING_SHOWN := 2
const RANKING_STAGE_MAX := 0x19            # FUN_0019b9e8: a last stage word whose id is above this shows stage 1
const FADE := 30                           # the scene changes' fade (sc3_scene_goto(id, 0x1e))
const KEY_ON_FRAMES := VoiceMix.COPY_BUSY  # the frames a system sound's key-on task lives (`key_on`): FUN_00274660's sleeps 4 and ends
                                           # with its sample's copy to the sound chip [C code; C capture music_scenes3.json: 5]
const RESULTS_TASK_IN := 7                 # the frames of the results' dim before their ranking task's files are in (the game loads them: 7
                                           # in legend_player2_full.json, 8 in results_standard1.json) [L]
const ADX_FADE := 0x3c                     # the ADX logo's goto (sc3_scene_goto(0x24, 0x3c))
const FADE_IN := 0x1e                      # the scenes' fades in from a colour (FUN_001a5d38(.., 2, frames), docs/05 3.3)
const FADE_IN_LONG := 0x3c                 # ... of the setup, the logos, the title and the staff roll
## The logos' pictures: each logo scene loads its a2 slot into memory profile 1 (sc3_load_olk_slot(.., 3, slot, ..)) and, the frame
## it is in, FUN_001eab38 / FUN_001eab78 [B03] put it on the screen whole: a sprite task (class 0x4c4760) at the centre (320, 224)
## of the 640 x 448 frame, scale 1, grey 1.0, which ends with its scene (FUN_001eaa80).  The view draws the slot's picture of
## screens.glb (LoadScreen.pictures).  [C code]
const LOGOS := {ADX: 0x2e, NAMCO: 0x30, PSOUL: 0x60}
## Scene 0x10's picture by DAT_00522ad8 (`password_kind`; FUN_0019bf88 [B03]): a2/0050 after a game over, a2/0051 after a cleared
## run (the kinds 2 .. 4, a2/0052, 0069 and 0070, have no caller in the arcade), put up by FUN_001eab38 as the logos' are.
const OVER_PICTURES := [0x32, 0x33]
## ... under a black band over the whole frame (sc3_scene10_update_password: FUN_001234e0(0, 0, 0.12, 640, 448, 0x88000000, 0x44)
## every frame, its alpha byte (0x88 + 1) >> 1 of the GS's 0x80), the letters over both.
const OVER_SHADE := 0x44 / 128.0
## The scenes whose picture is art for a 16:9 screen, 1.2444 times as wide about x 320 on the 4:3 one: FUN_001eab38 sets both of
## FUN_00110128's bits (+0x6f 0x80, the record's 0xc0); ADX's (FUN_001eab78 alone) has the record's only, the parchments none.
const WIDE_PICTURES := [NAMCO, PSOUL, PASSWORD]
## The NAMCO logo's lines (sc3_scene0d_update_namco_logo [B03 0x19b720], every frame of its update): the title id centred at
## (320, 380), then `$s#C$P0` and the board's serial centred at (320, 400): FUN_00272070's string, none without the dongle's
## (the port's case: its text 0x4c0c60).
const NAMCO_TTL := "$s#C$P0TTL: SOULCALIBUR $P1III"        # 0x4c0c30 [B03]
const NAMCO_TTL_AT := Vector2(320, 380)
const NAMCO_CODES := "$s#C$P0"                             # 0x4c0c50
const NAMCO_SERIAL := "S/N: 0000-0000"                     # 0x4c0c60
const NAMCO_SERIAL_AT := Vector2(320, 400)
const NAMCO_VOICE := 0x1e                  # its frame 0x1e: FUN_0019d2e0, the narrator's line VOICE_NAMCO
## The narrator's lines of the attract (FUN_0019d258(DAT_0041a768, n): DAT_004219f0[DAT_0041a768] x 4 + n, + 1 in English,
## streamed by FUN_00276d60 [B03] from voice.afs 24800 + the line; DAT_0041a768 is only ever 0 and DAT_004219f0[0] 0).  [C code]
const VOICE_NAMCO := 0x6c
const VOICE_TITLE := 0x6e
## The title (sc3_scene06_update_title [B03 0x19bb28]).  A goto's dim runs in the scene it starts, so the scene's counter
## DAT_0041a714 is TITLE_DIM at the title's own first frame (`title_time` 0, its +0x2c); at 5 it has loaded stage TITLE_STAGE
## (FUN_001e9318(0x32, ..): a4/0778, whose models are the logo, the lightning and the sky), which is in 11 frames later and runs
## TITLE_LEAD frames in the dark before the title does (TitleView.lead, under the last bout's GameCamera) [C state: both counts in six states of two runs].  The port's
## goto dims before the scene starts, so its scene's frame is the title's time.  Time 0 puts the FreeCamera
## (camera type 2) alone on sub-camera 6 (FUN_00227240 / FUN_00226b80, which restarts it: FUN_001349a8) at the eye TITLE_EYE looking at TITLE_TARGET with its angles 0, preloads the VS picture 0x35 (FUN_001eb650) and fades in from the
## colour the dim left in 60 frames; TITLE_VOICE frames later the narrator's line VOICE_TITLE.  Every frame from it on the update
## draws its texts: the reset with the grey TITLE_GREY (FUN_00190990), after TITLE_BAR_AFTER frames a `|` at TITLE_BAR
## (FUN_00190a00; 491.97 in 16:9), the namco logo of the fonts 5 / 4 (FUN_001f0ed0) and COPYRIGHT at most COPYRIGHT_WIDTH wide.
## [C code; corrected 2026-12-22: the port loaded the stage at the scene's frame 5 after the dim and started both together, the
## stage 15 frames late, the bout 25]
## The update's state 1 would fast-forward the stage's animation 120 frames (stage object +0x58 = 120, then 1) when the scene
## task's +0x50 is 1: a dead branch, the task's +0x50 being zeroed at its creation (FUN_00128b68) and no store reaching it (the
## update writes only 3 / 0 after reading 1; the stores through DAT_0041a724 or the current-task pointer write other tasks')
## [C code; L: a store through another pointer].
const TITLE_STAGE := 50
const TITLE_DIM := 31                      # DAT_0041a714 at title_time 0: the goto's dim of FADE frames
const TITLE_LEAD := 15                     # STG_MDL's updates before title_time 0
const TITLE_FLOOR := TITLE_DIM - TITLE_LEAD   # DAT_0041a714 when the title's stage and its collision table are in
const TITLE_EYE := Vector3(0, 1, 5)        # the FreeCamera's vtable +0x6c (FUN_00133b58: +0x10)
const TITLE_TARGET := Vector3(0, 1, 0)     # vtable +0x8c (FUN_00133a58: +0x50)
const TITLE_VOICE := 60                    # state 1: +0x2c >= 60.0
const TITLE_GREY := 0xffe0e0e0             # FUN_00190990: `#C` of FUN_001905d8(0xff)
const TITLE_BAR := Vector2(534, 130)
const TITLE_BAR_AFTER := 72                # +0x2c > 72.0
const TITLE_LOGO := "$n$W3$b1#z%C#c#Z$P1$M2$r12na$r2m$r1co$r1$u2@$P0$b0$s$c0"   # 0x4c7200 [B03]
const TITLE_LOGO_AT := Vector2(319, 394)   # FUN_001f0ed0(319, 394, 1, 1, 0.0852, 0, 0x393550)
const TITLE_LOGO_CODE := 9
const TITLE_LOGO_Z := 0.0850999877         # 0x3dae48e7
const COPYRIGHT := "\\1995 1998 2002 2003 2005 NAMCO LTD.,ALL RIGHTS RESERVED."   # 0x4c0b70 [B03]; the font's backslash is the (C) sign
const COPYRIGHT_AT := Vector2(320, 368)    # FUN_00190ce8(320, 368, "$P1$z%f/%f/%s")
const COPYRIGHT_WIDTH := 560.0             # its scale: min(560 / the width of "$P1%s", 1)
## The ranking screen's pages in the order of DAT_0041a08c (advanced by the scene's exit; the texts 1-based 419 .. 423 - 1).
enum Page { STANDARD, VS, USAGE, LEGEND_CHARACTERS, LEGEND_MODE }
const PAGES := [Page.LEGEND_CHARACTERS, Page.LEGEND_MODE, Page.VS, Page.LEGEND_CHARACTERS, Page.USAGE, Page.STANDARD]
const PAGE_TITLES := {Page.STANDARD: "STANDARD MODE RANKINGS", Page.VS: "VS RANKINGS", Page.USAGE: "CHARACTER USAGE",
	Page.LEGEND_CHARACTERS: "LEGEND CHARACTERS", Page.LEGEND_MODE: "LEGEND MODE RANKINGS"}

# Scene 8's phases the flow runs over a finished bout (docs/03 2.4.1).
const PHASE_BOUT := 0                      # a bout runs (or is about to)
const PHASE_CONTINUE := 8                  # FUN_001ae378: CONTINUE? and the count
const PHASE_GAME_OVER := 9                 # FUN_001ae680: a 30-frame fade, then scene 0x10
const PHASE_ENDING := 0x19                 # the ending's event control (sc3_eventctrl_task_update, the bout's: RoundFlow.ending_step), then scene 0x2f
const CONTINUE_COUNT := 10                 # FUN_001ae248: +0x39c0 = 10, +0x39c4 = 0, DAT_005231cc = 0
const CONTINUE_TEXT := 0xba                # FUN_001ae378: sc3_text_get(0x60000ba) "CONTINUE?" ...
const CONTINUE_TEXT_AT := Vector2(320, 300)   # ... FUN_0011f6c8(320, 300, "$l#C#c$P1%s" [B03 0x4c2270], -1, 0xe, text) and
const CONTINUE_NUMBER_AT := Vector2(320, 360)  # FUN_0011f6c8(320, 360, "$l#C#c$P1%d" [0x4c2280], -1, 0xe, max(count, 0)), every frame
const CONTINUE_TEXT_FORMAT := "$l#C#c$P1%s"
const CONTINUE_NUMBER_FORMAT := "$l#C#c$P1%d"
const CONTINUE_PALETTE := 0xe              # the gold of the large letters
const CONTINUE_STEP := 0x5a                # FUN_001ae260: 90 frames a count
const CONTINUE_LOCK := 10                  # DAT_005231cc: frames after a step before a button may speed the count
const CONTINUE_FAST := 8                   # a button (PAD_BUTTONS) steps the count at once below 8
const GAME_OVER_FADE := 0x1e
const CHALLENGE_FRAMES := 0x14a            # FUN_001a88d8: frames from a challenger's window's first to the versus battle's start
const JOIN_FRAMES := 0x77                  # sc3_modeselect_versus_join: the versus battle once its count is past this

# The music (docs/05 5.1 "The music outside the battle"; A10 addresses, B03 in brackets).  [C code]
const MUSIC_LEVEL := 0.559999943           # the select's track, the challenger's and scene 0x10's at this level
const SELECT_TRACK := 0x62                 # FUN_00292be8 [0x292c28] (the mode select) and the select's set-up [0x265028]: bgm.afs 98
const RESULTS_TRACK := 0x65                # ResuMana's init FUN_002bc400 [0x2bbe48]: scene 0x36's music
const STAFF_TRACK := 0x67                  # sc3_scene2f_update_staffroll [0x1ffd18]: the staff roll's, at STAFF_LEVEL
const STAFF_LEVEL := 0.524999976
const CONTINUE_LEVEL := 0.342999965        # FUN_001ae338 [0x1ae378]: phase 8 gives the track back at this level
const MUSIC_FADE := 0x1e                   # phase 8's fade when the track still plays, phase 9's and the next battle's fade out
const START_FADE := 0x14                   # sc3_start_battle [0x19d728]: the fade out on the way to the select (not from scene 7)
const SELECT_OUT_FRAMES := 0x14            # FUN_00264ac8 [B03]: the select's exit takes the slider 4 to 0 in 20 frames
const SELECT_EXIT_FRAMES := Curtain.CLOSE_STEPS + 3   # the exit's frames (`_select_out`), the one scene 8 starts in the last [C capture]
const SELECT_LEFT := 3                     # `select_exit_state` once the curtain is closed
const COUNT_CALLS := 10                    # FUN_001ae260: a count below 10 is called (the system sound count + 1) in phase 8

# The attract loop (docs/03 2.4.1 "The attract loop").
## The rotation table B03 0x4c2680 (FUN_001b1b30 clamps the index to 0 .. 26).
const ROTATION := [0x24, 0x23, 0x22, 9, 0x1e, 0x30, 1, 3, 0xb, 0x17, 0x12, 5, 0x15, 7, 0x11, 0xc, 0x16, 0xd, 4, 2, 0x1a, 6, 0x14,
	0x25, 8, 0xf, 0xe]
const BOSS_FIRST := 3                      # DAT_0041a1c0 counts the Legend bosses 3, 2, 1, 3, .. (FUN_0019d150)
const BOSS_STAGE := 0x19                   # FUN_0019f0e0's stage: Chaos
const KIND_ROTATION := 1                   # the battle kinds FUN_001b1700 stores in DAT_0041971c
const KIND_BOSS := 2
## The console's attract step 2 (`console_attract`; SLUS_212.16 FUN_0019a5b8 on DAT_004ee01c % 3 = 2, docs/03 2.3 "The
## demonstration on the console"): its index DAT_004ed9a0 (`demo_index`) 0 plays the exhibition a3 0xa1 (FUN_0019c2f0(1): game mode 0x13, battle kind 1,
## Kilik 12 vs Xianghua 13 in the costumes laps % count, Kilik's home stage; then the rotation steps (rand & 0xf) - 1 times),
## 1 .. 3 the demonstration of EnbuDemo.ATTRACT_FIGHTERS[index] (FUN_0019c510: game mode 10, the console's kind 4 (EnbuDemo.KIND),
## the costume DAT_004ed9a4 (`demo_laps`) % count); each step advances the index (FUN_0019c4d8: past 3 to 0, a lap counted).  The
## remake's `demo_fighters` holds the demonstrations after the exhibition: the console's three, or every one (EnbuDemo.all_fighters).
## Both end in the NAMCO logo, not the ranking screen (sc3_scene_goto(0xd, 0) [C code]; the exhibition's last frame holds scene
## word 0xd [C capture console_enbu_2.json]).  [C code + capture]
const MODE_DEMO := EnbuDemo.MODE
const MODE_EXHIBITION := BattleLoad.EXHIBITION_MODE
const KIND_EXHIBITION := 1
const EXHIBITION_SIDES := [0x0c, 0x0d]      # FUN_0019c2f0(1)'s immediates: Kilik, Xianghua
const EXHIBITION_FADE := 30                 # the event controller's end goes on after 30 frames (EndingScene.finish) [L: in mode 0x13]
const ATTRACT_MODES := [MODE_ATTRACT, MODE_DEMO, MODE_EXHIBITION]   # the attract's games (their battle kinds are not 0)

# The game's raw pad bits (DAT_00398490 + side x 0x34: held, +4 pressed; engine/pad.gd).
const PAD_UP := Pad.UP
const PAD_DOWN := Pad.DOWN
const PAD_LEFT := Pad.LEFT
const PAD_RIGHT := Pad.RIGHT
const PAD_A := Pad.A
const PAD_B := Pad.B
const PAD_K := Pad.K
const PAD_G := Pad.G
const PAD_START := Pad.START
const PAD_BUTTONS := Pad.BUTTONS           # the buttons that commit a menu (sc3_modeselect_update)

## The flow of the running arcade (game/arcade.gd), shared by the scenes it passes through.
static var current: GameFlow

# `text` before `settings`: Godot loads the scripts a script names in their order, and battle_text.gd loaded while
# operator_settings.gd was still loading kept both cycles' scripts at exit (4 instances leaked by a script naming GameFlow first).
var text := BattleText.new(null)           # scene 0x10's GAME OVER letters (FUN_001f7c88)
var screen := ScreenFade.new()             # the screen's dim and colour fade (FUN_001a6028 / FUN_001a5d38)
var curtain: Curtain                       # the curtain (DAT_0042b108): the select's exit, the Legend course's pick
var prompts := CreditPrompts.new()         # the credit overlay (sc3_hud_credit_prompts): its layout word DAT_00522af0
var ticks := 0                             # DAT_00398f88: the vsync count (the overlay's blink and steps), one a frame here; the game's
                                           # vblank handler FUN_0012cfd0 [B03] counts it also through a load's stall (the drive's time) [C code]:
                                           # the host adds the vblanks of the time it drops (`stall`)
var _vblank_carry := 0.0                   # the stalls' fractions of a vblank
var kind := 0                              # DAT_0041971c: the battle kind (1 / 2 the attract's bouts, 6 after the ranking's set-up)
var battle_words := {}                     # the running or last bout's words the overlay reads (CreditPrompts.words_of): they stay
                                           # after the bout, as the game's globals do, until the match reset (the ranking)
var kept_starts := [false, false]          # DAT_00522af8 / fc: the starts pressed while the overlay's gate was off (`gate`)
var select_exit := {}                      # the select's choices while its exit closes the curtain (FUN_00264ac8), {} none
var select_exit_state := 0                 # the exit's state (its object's +0x51), stepped by `_select_out`
var select_join := -1                      # a challenger's side the running select has yet to take (FUN_00261418), -1 none
var legend_words := {}                     # the Legend battle's words the credit overlay reads (`legend_intro`)
var legend_result := {}                    # the last Legend bout's result for game/legend_flow.gd (`take_legend_result`)
var legend_run: LegendRun                  # the Legend game's run (game/legend_flow.gd's, `legend_begin`), null outside it
var legend_resume := false                 # the Legend run resumes its battle (`_resume`, `take_legend_resume`)
var bgm := Bgm.new()                       # the game's music (its words are global: the bouts take this one)
var xfade := CrossFade.new()               # the picture cross-fade X-Fade (its words are global: the bouts take this one)
var wind_root := StageWind.new_root()      # WindRoot (DAT_0042a7f0), a top-level task: the views' stages share it, the bouts
                                           # leave their scale in it (BoutViewer._loading_frame)
var scene := BOOT
var previous := -1                         # DAT_0041ad10
var frame := 0                             # frames since the scene started
var next_scene := -1                       # DAT_0041ad0c: the scene a goto waits to start
var fade := 0                              # the delay of the goto that runs (its dim's frames)
var fade_frame := 0                        # its frames gone
var key_on := 0                            # the frames the key-on task of a system sound still stands in the scene manager's list
var mode := MODE_NONE
var in_game := false                       # DAT_00419708 == 2: a player's game runs (the attract does not take a start)
var player := -1                           # the side whose start began the game
var credits := PackedInt32Array([0, 0])    # per side (the board counts them per coin chute)
var settings := OperatorSettings.new()     # the operator's settings (docs/04 5.1); each bout gets them (Bout.set_settings)
var free_play: bool:                       # the operator's Credit mode 'F' (FUN_00271868)
	get:
		return settings.free_play
	set(v):
		settings.free_play = v
var coins_per_credit: int:                 # the operator's Start cost
	get:
		return settings.start_cost
	set(v):
		settings.start_cost = v
var continue_cost: int:                    # the operator's Continue cost (phase 8's continue)
	get:
		return settings.continue_cost
	set(v):
		settings.continue_cost = v
var menu := MENU_START
var menu_seconds := MENU_SECONDS
var menu_frames := 0
var attract_count := 0                     # DAT_0041a71c: even -> the rotation bout, odd -> a Legend boss's
## Off (the flow's default): the arcade's attract, a rotation bout and a Legend boss's in turn.  On: the console's step 2 as a
## third step after them (`console_step`) [H: the arcade has no such step; the console's own cycle is its movie (scene 0x1e), a
## rotation bout of mode 0xd, step 2].  game/arcade.gd turns it on in the release build, with every
## fighter's demonstration (`console_attract_of`, --console-attract[=all|off]).
var console_attract := false
var demo_index := 0                        # the console's DAT_004ed9a0 (FUN_0019c480's random start is not called: 0)
const CONSOLE_COSTUMES := 2                # console_costumes
## The demonstrations after the exhibition, by the index less one: the console's table (0x4eeaf8 [1 .. 3]); game/arcade.gd's
## --console-attract=all gives every fighter with a demonstration record (EnbuDemo.all_fighters): the console shows those only in its
## theatre (FUN_001a86a8), never in the attract [C code].
var demo_fighters: Array = EnbuDemo.ATTRACT_FIGHTERS.slice(1)
var demo_laps := 0                         # DAT_004ed9a4
## The remake's demonstration reel (game/arcade.gd --demo-reel) [H: no game path plays it]: every attract bout is step 2's next
## piece (`console_step`: the exhibition, then each of `demo_fighters`), and each piece's end starts the next at once, without the
## arcade's bouts and the scenes between them (the NAMCO logo, the logos, the title, the ranking screen); a joined game leaves it
## as ever, and the attract after the game goes on with the reel.  Left / Right browse it (`reel_step`).  Its pieces show no
## credit overlay (`overlay`: the start line, DEMONSTRATION, the credit); a start joins all the same.
var demo_reel := false
var rotation := 0                          # DAT_0041a1b8
var laps := 0                              # DAT_0041a1bc
var boss := BOSS_FIRST                     # DAT_0041a1c0
var page := 0                              # DAT_0041a08c
var stage_word := 1                        # DAT_00419688: the stage the last bout loaded, layout in bits 8 .. 11 (the ranking's background)
var launch := {}                           # what the view must start now: {"kind": "select" | "bout" | "legend", ..}
var pressed := PackedInt32Array([0, 0])    # this frame's new pad bits
var repeated := PackedInt32Array([0, 0])   # this frame's repeat word (FUN_001307a0)
var repeat_timing := Pad.REPEAT_DEFAULT
var _held := PackedInt32Array([0, 0])
var _repeats: Array[Pad.Repeat] = [Pad.Repeat.new(), Pad.Repeat.new()]
var rng: GameRng
var legend_table: LegendTable              # the attract's Legend bosses (FUN_002ff7a0: the table's ranks 1 .. 3)
var skip_setup := false                    # the boot goes on to the logos without scene 2 (the cabinet's start-up check: out of the port)
var can_play := Callable()                 # (fighter id) -> bool: FUN_001e7040(id, 2, 0), here "its files are in"
var run: StandardRun                       # the Standard run (mode 1), null outside it
var human_pick := {}                       # the select's pick of the player's side: {id, k, w, fighter, motions, weapon}
var phase := PHASE_BOUT                    # scene 8's phase over a finished bout
var phase_frame := 0
var cont := Count.new()                    # phase 8's count (+0x39c0, +0x39c4, DAT_005231cc)
var count: int:                            # its number
	get:
		return cont.count
var last_result := {}                      # the last bout's result (BoutViewer.flow_result)
var live_bout: RefCounted = null           # the Bout on the screen (the viewer's, from its set-up to its exit; untyped: naming it here
                                           # would close a cycle of scripts), null between bouts: scene 8's phases 8 and 9 and a
                                           # challenger's window run over it
var character_change: bool:                # the operator's CHARACTER CHANGE AT CONTINUE (DAT_00437f08)
	get:
		return settings.character_change
	set(v):
		settings.character_change = v
var fight_count: int:                      # the operator's FIGHT COUNT <STANDARD> (DAT_00437f10)
	get:
		return settings.fight_count
	set(v):
		settings.fight_count = v
var _coined := PackedInt32Array([0, 0])    # coins dropped this frame per side
var rankings := Rankings.new()             # the block 0x469070
var rankings_path := ""                    # where a ranked name is saved (Rankings.SAVE_PATH in the arcade; "" keeps it in memory)
var legend_save_path := ""                 # where the Legend summary saves the table (LegendFlow.save_path in the arcade; "" not saved)
var entry: NameEntry                       # the ranking name entry (FUN_001a2750, the main loop's overlay), null when none was armed
var entry_side := -1                       # whose pad it reads
var entry_record := {}                     # what it ranks (the result record FUN_002b9b78): {id, k, wins, time}
var rank_state := RANK_DONE                # RankStan's state (+0x58), its timer (+0x2c) and Start lock (+0x54)
var rank_timer := 0
var rank_lock := 0
var rank_left := 0                         # RankStan's count-up: what is left (+0x78), the shown value (+0x74), the total (+0x7c),
var rank_shown := 0                        # all in hundredths, and the tick (+0x70)
var rank_total := 0
var rank_tick := RANK_TICK
var results_title: GameWindow              # the results task's title window (ResultsScreen.title_window), null outside scene 0x36
var summary: LegendSummary                 # the Legend mode's results task RankKarm in scene 0x36, null else
var champion := -1                         # DAT_004197d4: the side holding the cabinet in a versus game
var challenger := -1                       # DAT_0041974c: the side whose start stopped the bout, while scene 8 stops it
var challenge_frame := 0
var sounds: Array[Vector3i] = []           # the sounds outside a bout since the last `take_sounds`: (BattleText.SOUND_SYSTEM /
                                           # SOUND_NARRATOR / SOUND_SUB0 / SOUND_MUSIC, id, delay) or (SOUND_GLOBAL, sub-bank, entry)
var scene_draws := []                      # this frame's texts of the scene's update (the NAMCO logo's, the title's): the text
                                           # engine's runs as BattleText.draws, before the overlay's in `text.draws`
var _overlay_runs := []                    # this frame's credit overlay runs (`overlay`, run before the scene's update)
var ending := 0                            # DAT_00522ad8 [B03 0x5224d8]: 1 after a cleared run (FUN_0019bf28(1)), 0 after a game over
var password_kind := 0                     # scene 0x10's DAT_00419d0e: 1 (5 in the game) when `ending` was set at its start
var staff: StaffRoll                       # the staff roll while scene 0x2f runs (engine/staff_roll.gd)
var staff_records: Array = []              # a script for the roll in place of the shipped one (a2/0303; the tests'), empty: the shipped
var saved := {}                            # the game a challenge interrupted (DAT_0041984c, the block 0x419860): {mode, run, human_pick,
                                           # player}; {} when none (0xd)
var versus := [VersusRecord.new(), VersusRecord.new()]   # each side's versus record (+0x51e8)
var weapon_index := [0, 0]                 # each side's +0x236e: the last WEAP-file index its fighter object loaded (0 from the boot)
var pick_counters: Array = Roster.no_picks()   # DAT_00522d20: each side's recent random fighters (Roster.load_picks): the battle
										   # loads' and the rounds' picks count on through a game's battles; FUN_001b0de0 empties
										   # both sides' at a join outside a game and at each attract bout's set-up (FUN_001b1700)
var vs_offer: Array = [null, null]         # a versus loser's VERSUS CONTINUE? count (+0x39b4, FUN_001ae248), a Count or null
var picks: Array = [{}, {}]                # the last versus select's {id, k} per side
var cursors: Array = [Roster.new_start(0), Roster.new_start(1)]   # what each side's fighter object keeps of the character select
										   # (+0x235e / +0x2360, SelectModel.starts): the next select starts there.  Both sides'
										   # new starts at a join outside a game (FUN_0019ea20: FUN_0019e9f0), a challenger's own
										   # unless it takes its VERSUS CONTINUE? offer
var stage_select_vs: bool:                 # the operator's STAGE SELECT <VS GAME> (DAT_00437f2c)
	get:
		return settings.stage_select_vs
	set(v):
		settings.stage_select_vs = v
var character_change_vs: bool:             # the operator's CHARACTER CHANGE AT VS GAME (DAT_00437f0c)
	get:
		return settings.character_change_vs
	set(v):
		settings.character_change_vs = v
var event_mode: bool:                      # the operator's EVENT MODE (0x55bd65): a join brings both sides into a versus
	get:
		return settings.event_mode
	set(v):
		settings.event_mode = v
var training: Training                     # the training game (mode 0x1a): its time and statistics, null outside it
var training_bout := {}                    # its bout's launch (the select's two picks and stage), again after a challenge
var training_time: int:                    # the operator's ROUND TIME <TRAINING> (0x55bd5e)
	get:
		return settings.training_time
	set(v):
		settings.training_time = v
var challenge_training: bool:              # the operator's CHALLENGER AT TRAINING (0x55bd67)
	get:
		return settings.challenger_training
	set(v):
		settings.challenger_training = v


## The continue's count (FUN_001ae248 / FUN_001ae260): 10, a step every 91 frames, a coin re-arms it, past the button lock a
## button below 8 steps it at once.  Phase 8 runs it for the player, the credit overlay for a versus loser.
class Count:
	var count := GameFlow.CONTINUE_COUNT
	var frames := 0                        # to the next step (+0x39c4)
	var lock := 0                          # DAT_005231cc
	var called := -1                       # this frame's step called this number (count + 1 for a count below COUNT_CALLS), -1 none

	func arm() -> void:
		count = GameFlow.CONTINUE_COUNT
		frames = 0
		lock = 0

	## One frame with the side's new pad bits and coins; true once the count ran out (below 0).
	func step(pressed: int, coined: int) -> bool:
		called = -1
		if coined > 0:
			arm()
		lock -= 1
		if lock < 0 and count < GameFlow.CONTINUE_FAST and pressed & GameFlow.PAD_BUTTONS:
			frames = 0
		frames -= 1
		if frames < 0:
			frames = GameFlow.CONTINUE_STEP
			count -= 1
			lock = GameFlow.CONTINUE_LOCK
			if count >= 0 and count < GameFlow.COUNT_CALLS:
				called = count + 1
		return count < 0


func _init(r: GameRng = null) -> void:
	rng = r
	if rng == null:
		rng = GameRng.new()
		rng.seed_all(Time.get_ticks_usec() & 0xfff)
	wind_root.share(rng)
	text.share(rng)
	curtain = Curtain.new(rng)
	screen.curtain = curtain


## The vblanks of `seconds` the host did not step frames for (a load's stall, a frame it dropped): the vblank handler counts them
## into the vsync count the overlay blinks by (FUN_0012cfd0 [B03]), so the blink goes on through a load [C code].
func stall(seconds: float) -> void:
	_vblank_carry += seconds * VBLANK_RATE
	var n := int(_vblank_carry)
	_vblank_carry -= n
	ticks += n


## One frame: the pads (held raw bits per side) and the coins dropped this frame (per side).
func step(held: PackedInt32Array, coins := PackedInt32Array([0, 0])) -> void:
	for s in 2:
		pressed[s] = held[s] & ~_held[s]
		_held[s] = held[s]
		repeated[s] = _repeats[s].step(pressed[s], held[s], repeat_timing)
		_coined[s] = coins[s]
		if coins[s] > 0:
			credits[s] += coins[s]
			for k in coins[s]:                     # FUN_002719c8 [B03], in the I/O board's poll: a coin counted
				_sub0_sound(SoundSE.SUB0_UNGATED)
	ticks += 1
	scene_draws = []
	_words()
	var asked := next_scene
	_overlay_runs = []
	if _gate_frame():                              # FUN_00192768: the overlay FUN_0019e5e8 first, before the scene's start / update
		_overlay_runs = overlay()
		_overlay_starts()
	if next_scene != asked:                        # its goto runs in the scene manager's own task: FUN_00199dc0 ends every task of
		key_on = 0                                 # the list there and then, and the next scene starts in this frame
	screen.step()                                  # the scene manager's FUN_001a5ec0, before the scene's update
	var waits := next_scene >= 0 and fade_frame == 0 and key_on > 0     # `goto`
	key_on = maxi(key_on - 1, 0)
	for _i in 0 if waits else _dim_steps():
		screen.dim_step()                          # FUN_001a60c8, which the scenes' updates call first
	if next_scene >= 0 and not waits:
		fade_frame += 1
		if fade_frame == 1:
			_words()
			_scene_sounds(next_scene)
		if not screen.dimming:
			_start(next_scene)
			_tasks()
			return
	elif next_scene < 0:
		_update()
	_tasks()
	frame += 1


## The tasks over the scenes: the curtain, the overlays and the sounds.
func _tasks() -> void:
	curtain.step(scene)
	for l in curtain.take_lines():
		_sub0_sound(l)
	_overlays()
	_sound_frame()
	if not xfade.bound:                            # the X-Fade tasks (priority 20000) and the frame's copy; a bout steps them
		xfade.step()
		xfade.frame_end()


## The words the sound code reads outside a bout (Bgm.scene / attract / attract_sound / lock): the scene DAT_0041ad08, which is the
## next one from the dim's first step on, an attract game DAT_00419d1c, SOUND IN ATTRACT MODE, the result lock DAT_00419d4c (a
## challenger's window).
func _words() -> void:
	bgm.scene = next_scene if next_scene >= 0 and fade_frame > 0 else scene
	bgm.attract = mode in ATTRACT_MODES
	bgm.attract_sound = settings.attract_sound
	bgm.lock = challenger >= 0


## sc3_sound_frame's part outside a bout (a bout steps the music it took, until its scene ends): the music's frame, the letters'
## tasks, their sounds (the narrator's streamed lines, the system sounds) and the sub-bank 0 entries the music's starts asked for.
## sc3_main calls it every frame, under a scene's dim with its held picture too [C code, B03 0x1922e0].
func _sound_frame() -> void:
	_words()
	if bgm.vm == null or live_bout != null and live_bout.round.left:
		bgm.step()
	text.step()
	text.draws = scene_draws + _overlay_runs + text.draws
	for s in text.take_sounds():
		if s.x == BattleText.SOUND_NARRATOR:
			_stream_line(s.y)
		else:
			_system_sound(s.y, s.z)
	for l in bgm.take_lines():
		_sub0_sound(l)


## FUN_0027ca38 [B03 0x27c480]: system sound `id` (`delay` frames on) behind the gate and the result lock.  [C code]  (In phase 8,
## while FUN_00332f40 reports a stream, it first stops the voice streams 1 / 2 (FUN_002775a0 [0x276fe8]): no bout's voice plays
## there in the port.)
func _system_sound(id: int, delay := 0) -> void:
	if bgm.allowed() and not bgm.locked():
		sounds.append(Vector3i(BattleText.SOUND_SYSTEM, id, delay))


## FUN_0027c8c8(0, n) [B03 0x27c310]: the global bank's sub-bank 0 entry `n` (BattleText.SOUND_SUB0, SoundSE.sub0_request), behind
## the gate FUN_00277b38 unless n is 0 / 0x1e; regression: the port played voice.afs 24800 + n, a narrator's line, for it (docs/05 5.3
## "The global bank's sub-bank 0").  [C code]
func _sub0_sound(n: int) -> void:
	if n == 0 or n == SoundSE.SUB0_UNGATED or bgm.allowed():
		sounds.append(Vector3i(BattleText.SOUND_SUB0, n, 0))


## The sounds asked for since the last call (the view plays them).
func take_sounds() -> Array[Vector3i]:
	var out := sounds.duplicate()
	sounds.clear()
	return out


## FUN_00292be8 / the select's set-up [B03 0x292c28 / 0x265028]: the track SELECT_TRACK read into memory (the task loadbgm) and
## played from there (FUN_0027d080), then the level MUSIC_LEVEL, the slider 4 (the stage's loops) at 0 and the sliders 1 .. 3 at
## 1.0 (FUN_00278b90(0, 4, 1), FUN_001a8eb0(1, 1, 1); `05` 5.1 "The sliders"), the reverb at its word (FUN_0027a038).  On `g`: the flow's Bgm, or the select's own when it runs without the flow (select/select.gd).
static func select_music(g: Bgm) -> void:
	g.play_memory(SELECT_TRACK)
	g.set_volume(MUSIC_LEVEL)
	g.buses.set_reverb()
	menu_sliders(g)


## The sliders of the menus (the mode select, the select's set-up, the Legend course after a battle): 4 at 0 in a frame, 1 .. 3
## at 1.0.
static func menu_sliders(g: Bgm) -> void:
	g.buses.set_slider(0.0, SoundBus.SLIDERS - 1, 1, g.locked())
	g.buses.set123(1.0, 1.0, 1.0, g.locked())


## What the init of scene `id` does to the music and the sounds.  The init runs in the scene's first frame, the one after the
## goto and the first of its dim; only the update waits for the dim (FUN_001a60c8) [C code FUN_00192768; C capture: the attract's
## voices stop on the match reset's frame (voices_attract1.json), the mode select's slider 4 is at 0 on the scene word's first
## frame (sound_state1.json)].  The music asked for in an update waits with it: Project Soul's jingle, scene 0x10's track, the
## staff roll's.  Regression: the port did all of it after the dim, so the results' music came 19 frames late and an attract
## bout's voices rang on under the dim.
func _scene_sounds(id: int) -> void:
	bgm.drop_load()
	match id:
		NAMCO, TITLE, RANKING:                     # FUN_0019b618, FUN_0019bad8, FUN_0019b9e8: FUN_0019a410
			_sound_reset()
		MODE_SELECT:
			select_music(bgm)
		LOAD:                                      # the select's set-up: its music unless it comes from scene 7 (or 0x30)
			if scene != MODE_SELECT:
				select_music(bgm)
		RESULTS:
			bgm.play(RESULTS_TRACK)                # ResuMana's init (FUN_002bc400 [B03 0x2bbe48])


## FUN_0019a860 (the end of sc3_match_state_reset FUN_0019a4d8, which FUN_0019a410 runs at the inits of the scenes NAMCO, TITLE
## and RANKING and at the attract bout's start FUN_0019d150; the boot's scenes 1 / 2 call it too): the stream stopped
## (FUN_0027da88), the level 1.0 (FUN_0027daa8), the sliders back at 1.0 (FUN_00278b50), the voices
## stopped (FUN_0027ce18, FUN_0027ccc0(0); the bout's are gone with it) and the reverb at its word (FUN_0027a038).  FUN_0027de98
## is not modelled [L].
func _sound_reset() -> void:
	bgm.stop()
	bgm.set_volume(1.0)
	bgm.buses.mix.stop_groups(VoiceMix.ALL_STOP + [SoundSE.SYSTEM_GROUP])
	bgm.buses.mix.drop_waiting()
	_key_on_task()
	bgm.buses.set_reverb()
	bgm.buses.reset()


## The task of FUN_0027ce18's system sound 0x35, a dummy behind its stops, which the scene's own update keys on, behind the sound's
## gate and the result lock (FUN_0027c480): the scene's goto waits for it (`key_on`).  The other system sounds have such tasks too,
## but no goto of their scenes comes that close behind them.
func _key_on_task() -> void:
	if bgm.allowed() and not bgm.locked():
		key_on = KEY_ON_FRAMES


## sc3_start_battle [B03 0x19d728]'s music: outside the mode select (scene 7) the fade out in 20 frames, the stream stopped.
func _start_battle_music() -> void:
	if scene != MODE_SELECT:
		bgm.fade(-1.0, 0.0, START_FADE, true)


## What the main loop runs over every scene: the ranking name entry (FUN_001a2750, the rows written when it takes the name; its
## narrator lines and its label / line / underline in the system font at the side's anchor, CreditPrompts.ANCHORS).  The
## versus losers' VERSUS CONTINUE? counts step in the credit overlay (CreditPrompts, its battle layout: `step_offer`).
func _overlays() -> void:
	if not (entry and entry.active() and entry_side >= 0):
		return
	entry.side = entry_side
	entry.scene = scene
	if entry.step(pressed[entry_side], _held[entry_side]):
		_write_ranks()
	for l in entry.lines:
		_sub0_sound(l)
	var st := SysFont.State.new()                      # [L: the game draws on the text state as the frame left it]
	for r in entry.runs(text.font, st, CreditPrompts.ANCHORS[entry_side], ticks):
		scene_draws.append({text = r})


## The credit overlay's frame (sc3_hud_credit_prompts for both sides, CreditPrompts) on the letters' font and text state: its runs,
## none over a piece of the remake's reel (`reel_piece`), where it steps all the same.
func overlay() -> Array:
	var runs := prompts.frame(self, text.font, text.st)
	return [] if reel_piece() else runs


## FUN_001ae260 for side `s`'s VERSUS CONTINUE? count with its pad and coins (the credit overlay's call); true once it ran out.
func step_offer(s: int) -> bool:
	return (vs_offer[s] as Count).step(pressed[s], _coined[s])


## sc3_scene_goto: the picture dims to black over `delay` frames and the next scene starts with the dim's end (its update waits for
## FUN_001a60c8: 32 calls for 30 frames, ScreenFade.DIM_TAIL past them, `_dim_steps` of them a frame); no dim without a delay
## (FUN_00199dc0), the scene starts at the next step.  `dim` false: sc3_scene_start(id, 0).  The scene manager starts it only when
## its task list is empty (FUN_00192768: its +0x30 below 1), and a system sound the last scene's own update keyed on has a task in
## that list too (FUN_002752a8 makes it a sibling of the running task): while it lives (`key_on`) the display holds the picture,
## still bright.  [C code B03; C capture music_scenes3.json: the title -> an attract bout and a training game -> its results take
## 6 frames, each with one task in the list for 5, the dummy 0x35's]  A goto from the credit overlay or a
## challenger's window waits for none (`step`) [C code; C capture music_continue1.json: starts 1, 3 and 5 frames after a number of
## the continue's count change the scene in their own frame].
func goto(id: int, delay := FADE, dim := true) -> void:
	next_scene = id
	fade = maxi(delay, 0)
	fade_frame = 0
	if live_bout != null:                          # the battle's task ends, its fighters stand under the dim
		live_bout.round.leave()
	if dim and delay > 0:
		screen.dim(delay)


## How often this frame steps the screen's dim: the update of each of the scene's tasks that waits for it calls FUN_001a60c8, so the
## mode select, with two of them (FUN_00292db0, FUN_00293da0), darkens twice as fast, and the results do from the frame on
## in which their ranking task is in (sc3_scene36_update_results and RankStan / RankTrai / RankKarm) [C code; C capture
## legend_player2_full.json: 16 frames into the mode select, 20 into the results].
func _dim_steps() -> int:
	return 2 if next_scene == MODE_SELECT or next_scene == RESULTS and fade_frame >= RESULTS_TASK_IN else 1


## sc3_scene_start.
func _start(id: int) -> void:
	previous = scene
	scene = id
	next_scene = -1
	fade = 0
	frame = 0
	select_exit = {}
	select_exit_state = 0
	select_join = -1
	text.clear()                                   # the scene's tasks end with it
	results_title = null
	summary = null
	staff = null
	_words()
	repeat_timing = Pad.REPEAT_MENU if id == MODE_SELECT or id == LOAD else Pad.REPEAT_DEFAULT
	match id:
		BOOT, SETUP, NAMCO, TITLE, RANKING:
			if id == BOOT or id == SETUP:          # their updates' FUN_0019a860; the others' runs in their inits, `_scene_sounds`
				_sound_reset()
			if id == RANKING or id == BOOT:            # sc3_match_state_reset (FUN_0019b9e8 -> FUN_0019a410; the boot's)
				battle_words = {}
				prompts.mode = CreditPrompts.ATTRACT
				kind = CreditPrompts.KIND_RANKING if id == RANKING else 0
			if id == RANKING:
				_rebuild_characters()              # the list as the game's last rebuild left it (they follow every table change)
		MODE_SELECT:
			menu = MENU_START
			menu_seconds = MENU_SECONDS
			menu_frames = 0
			_sort_legend()                         # sc3_scene07_init_modeselect (FUN_00293cf8)
		BATTLE:                                    # its init: the phase 0 (FUN_001a8b50), the overlay's gate on
			if not battle_words.is_empty():
				battle_words.phase = 0
				battle_words.gate = true
		PASSWORD:                                  # FUN_0019bf88: DAT_00419d0e by DAT_00522ad8 (its picture, OVER_PICTURES)
			password_kind = int(ending != 0)       # ... and in mode 1 a lost run's VS name entry (FUN_001a2668); a cleared run's
			                                       # was the results' (RANK_ENTRY)
			if mode == MODE_STANDARD and not password_kind and player >= 0 and not human_pick.is_empty():
				_vs_entry(player, human_pick)
		RESULTS:
			if entry and not entry.active():
				entry = null
			rank_state = rank_done()
			if ranked_results():
				_rank_init()
				_rank_state(0)
				results_title = ResultsScreen.title_window(results_kind())
			elif mode == MODE_LEGEND and legend_run:   # RankKarm (FUN_002be0c0: the title window, the count, state 0)
				results_title = ResultsScreen.title_window(results_kind())
				summary = LegendSummary.new(legend_run, self)
				summary.save_path = legend_save_path
		STAFF:
			staff = StaffRoll.new(staff_records if not staff_records.is_empty() else StaffRoll.shipped_script(), mode)
			bgm.set_volume(STAFF_LEVEL)            # once the roll's files are in (its state 0 -> 1)
			bgm.play(STAFF_TRACK)
	_fade_in(id)


## Each scene's fade in at its frame 0 (docs/05 3.3 "The screen fades"), once the goto's dim is over (the game's scenes wait it
## out, FUN_001a60c8).  Scene 8 stays dark until its battle load fades in (BattleLoad: ScreenFade.load_in / vs_in).  [C code; B03
## addresses]
func _fade_in(id: int) -> void:
	var k := ScreenFade.KEEP
	screen.end_dim()
	match id:
		SETUP:                                     # sc3_scene02_update_setup [0x19b278]: the brightness back, then from black
			screen.undim()
			screen.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, FADE_IN_LONG)
		NAMCO, ADX, PSOUL:                         # 0x19b720 / 0x19cad0 / 0x19c940 (NAMCO's white fade needs its +0x74, which
			screen.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, FADE_IN_LONG)   # its init sets to 0 and nothing else writes)
		STAFF:                                     # 0x1ffd18: from the colour the dim left (the title's once its stage is in)
			screen.start(k, k, k, ScreenFade.FROM_COLOR, FADE_IN_LONG)
		PASSWORD, RESULTS, RANKING:                # 0x19c158, 0x30a3f8 (DAT_00398f5f >> 1), 0x285be8 (its set-up)
			screen.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, FADE_IN)
		MODE_SELECT, LOAD:                         # FUN_00292fa8 (k, k, k), sc3_charselect_main 0x261900 (k, 1, 1)
			screen.start(k, k, k, ScreenFade.FROM_COLOR, FADE_IN)


func _update() -> void:
	match scene:
		BOOT:
			goto(ADX if skip_setup else SETUP, 0)
		SETUP:
			if frame >= SETUP_FRAMES:
				goto(ADX)
		ADX:
			if frame >= ADX_FRAMES:
				goto(PSOUL, ADX_FADE)
		PSOUL:
			if frame == 0:                             # its frame 0: the music's level 1.0 and the jingle (FUN_0027d4f0 / FUN_0027d1e0)
				bgm.set_volume(1.0)
				bgm.jingle(Bgm.JINGLE)
			if frame >= PSOUL_FRAMES:
				goto(TITLE)
		NAMCO:
			_namco_frame()
			if frame >= NAMCO_FRAMES:
				goto(ADX)
		TITLE:
			_title_frame()
			if frame + TITLE_DIM > TITLE_FRAMES:
				attract_bout()
		RANKING:
			if ranking_time() > ranking_frames():
				page = (page + 1) % PAGES.size()          # FUN_002864e8: the exit steps the page
				goto(NAMCO)
		MODE_SELECT:
			if challenger >= 0:
				_mode_select_join()
			else:
				_menu()
		LOAD:
			if not select_exit.is_empty():
				_select_out()
		PASSWORD:
			if frame == PASSWORD_SETUP:
				_password_setup()
			if frame == password_frames() - PASSWORD_SORT:
				_sort_legend()                         # FUN_0019bf88 [B03 0x19c158]
			if frame >= password_frames():
				_sort_legend()                         # FUN_001ae708
				end_game()
		RESULTS:
			if ranked_results():
				_rank()
			elif summary:
				_summary()
			if results_title:
				results_title.step()                   # the window's tasks after the results task [L]
			elif frame >= RESULTS_FRAMES or player >= 0 and pressed[player] & PAD_START:
				results_done()                         # [port] scene 0x36 without a results task
		STAFF:
			_staff()
		BATTLE:
			if challenger >= 0:
				_challenge_window()
				if challenge_frame == CHALLENGE_FRAMES:    # DAT_0041a0d8, 0 on the start's own frame (regression: one frame
					_start_versus()                        # early) [C code; C capture music_scenes2.json]
				else:
					challenge_frame += 1
			else:
				_battle_phase()


## DAT_00421a90, the credit overlay's gate: off, FUN_0019e5e8 draws neither side's lines and takes no start.  sc3_start_battle turns
## it off (FUN_0019e560; every way into the select goes through it) and the select's set-up on again (FUN_0019e550 in
## FUN_0025fdd8); the select's exit turns it off until scene 8's init (its `frame` 0), whose overlay still runs before it; in a
## battle it is the bout's word (RoundFlow.gate); it is on in every other scene.  [C code, B03; C capture credit_gate1.json]
func gate() -> bool:
	if next_scene == LOAD:
		return false
	match scene:
		LOAD:
			return select_exit.is_empty() and next_scene < 0
		BATTLE:
			return bool(battle_words.get("gate", true)) and not (frame == 0 and previous == LOAD)
	return true


## FUN_0019e5e8's gate for this frame: off, it only keeps the starts pressed meanwhile; on again, it presses them anew, for the
## overlay and for the frame's update after it.  A pause (DAT_00419700) draws the overlay with the gate off too.
func _gate_frame() -> bool:
	if battle_words.get("paused", false):
		return true
	var on := gate()
	for s in 2:
		if not on:
			kept_starts[s] = kept_starts[s] or pressed[s] & PAD_START != 0
		elif kept_starts[s]:
			kept_starts[s] = false
			pressed[s] |= PAD_START
	return on


## The overlay's starts (FUN_0019ea20 from FUN_0019e5e8 in the scene manager FUN_00192768, before the screen's step and the
## scene's task): a join outside a game, a challenge in one; none while a scene change runs but for an attract bout's: scene 8
## takes a start under its own dim, where the logos, the title and the ranking (CreditPrompts.FADE_SCENES) wait for its end [C
## code].
func _overlay_starts() -> void:
	var dim_in := next_scene == BATTLE and fade_frame > 0       # the scene word is the battle's from the dim's first frame on
	if next_scene >= 0 and not (dim_in and not in_game):
		return
	if not in_game:
		for s in 2:
			if pressed[s] & PAD_START and has_credit(s) and CreditPrompts.joinable(self, s, BATTLE if dim_in else scene):
				join(s)
				if event_mode:
					event_join(s)
				return
	elif challenger < 0:
		for s in 2:
			if not pressed[s] & PAD_START:
				continue
			if s == player and scene == BATTLE and phase == PHASE_CONTINUE and has_credit(s, continue_cost) and CreditPrompts.joinable(self, s):
				_continue_start()
				return
			if s != player and has_credit(s) and can_challenge(s):
				challenge(s)
				return


## Whether side `s` has the coins of a credit: `cost` coins, the Start cost when not given (free play: always).
func has_credit(s: int, cost := -1) -> bool:
	return free_play or credits[s] >= (coins_per_credit if cost < 0 else cost)


## The join of side `s` outside a game (FUN_0019ea20 with DAT_00419708 != 2): a credit taken (FUN_002716c8), the mode reset
## (sc3_set_game_mode(0, 0)), the mode select after the fade.
func join(s: int) -> void:
	_sub0_sound(START_SOUND)
	_take_credit(s)
	in_game = true
	kind = 0
	player = s
	champion = -1
	saved = {}
	versus[s].clear()
	pick_counters = Roster.no_picks()
	cursors = [Roster.new_start(0), Roster.new_start(1)]
	_set_mode(MODE_NONE)
	launch = {}
	goto(MODE_SELECT)


## sc3_hud_credit_prompts' join under EVENT MODE, after side `s`'s own (FUN_0019ea20 + FUN_002716c8): the other side joins too
## without a credit (FUN_0019ea20(other, -1, 0) in the join's frame: FUN_0019e7f8(0, 0) keeps no game from mode 0 and sets mode
## 0xd; its versus record cleared), then game mode 0xd (DAT_0041971e, sc3_set_game_mode(0xd, 0)) and sc3_start_battle(2, -1, 0):
## the music's fade and the versus select of both sides (scene 0x0b) instead of the mode select; `s` holds the cabinet
## (DAT_004197d4).  DAT_0041984c = 1 has no reader here: the versus's result code 5 skips FUN_001ad1b8 / FUN_001a22e0
## (`_event_versus_end`).  The branch also runs for a challenger's join in a game, which EVENT MODE never reaches: every join
## starts both sides' versus, which ends the game, and the setting changes only in the test menu.  [C code]
func event_join(s: int) -> void:
	var o := 1 - s
	_sub0_sound(START_SOUND)                           # the other side's FUN_0019ea20
	versus[o].clear()
	vs_offer[o] = null
	saved = {}
	champion = s
	pick_counters = Roster.no_picks()
	cursors = [Roster.new_start(0), Roster.new_start(1)]
	_set_mode(MODE_VERSUS)
	_start_battle_music()
	launch = {"kind": "select", "mode": MODE_VERSUS, "side": s}
	goto(LOAD)


func _take_credit(s: int, cost := -1) -> void:
	if not free_play:
		credits[s] -= coins_per_credit if cost < 0 else cost


## sc3_set_game_mode: the mode, and its run state from zero (it clears the fighters' clocks +0x5180 .. +0x51ac, their statistics
## blocks FUN_001a30e0 and DAT_0041a1f0).
func _set_mode(m: int) -> void:
	mode = m
	phase = PHASE_BOUT
	human_pick = {}
	run = null
	training = null
	training_bout = {}
	legend_result = {}
	legend_run = null
	legend_resume = false
	if m == MODE_STANDARD:
		run = StandardRun.new(rng.mrg_float, legend_table)
		run.fight_count = fight_count
	elif m == MODE_TRAINING:                           # FUN_0019f920 case 0x1a: the time from the setting, the block cleared
		training = Training.new(training_time)


## The mode select's state 2 (sc3_modeselect_update): while the timer runs, left / right of the repeat word move the highlight
## (wrapping), a move sounding sub-bank 0's entry 1 (FUN_0019f3a0(0)); a button (a new bit) from frame 30 or the timer's
## run-out commits it: the mode, then sc3_start_battle(2, player) -> scene 0x0b.  The timer task (FUN_002925b0) then steps.
func _menu() -> void:
	var p := pressed[player] if player >= 0 else 0
	var r := repeated[player] if player >= 0 else 0
	if menu_seconds >= 0:
		var was := menu
		if r & PAD_LEFT:
			menu = posmod(menu - 1, MENU.size())
		if r & PAD_RIGHT:
			menu = posmod(menu + 1, MENU.size())
		if menu != was:
			_sub0_sound(MENU_SOUND)
	menu_frames += 1
	if menu_frames >= 60:
		menu_frames = 0
		menu_seconds -= 1
	if frame >= MENU_COMMIT and (p & PAD_BUTTONS or menu_seconds < 0):
		_sub0_sound(START_SOUND)                       # sc3_start_battle's FUN_0019ea20 for the player's side
		start_mode(MENU[menu])


## The mode's start: the select of scene 0x0b (the Legend mode's select takes its two picks, game/legend_flow.gd runs the run).
func start_mode(m: int) -> void:
	_set_mode(m)
	launch = {"kind": "select", "mode": m, "side": player}
	goto(LOAD)


## The a2 slot of the picture on the screen: a logo (LOGOS), scene 0x10's (OVER_PICTURES), the results' parchment of the player's fighter (ResuMana
## FUN_002bbe48: DAT_004197d0 + 0x2320, ResultsScreen.parchment), -1 none.
func picture() -> int:
	if scene == RESULTS:
		if mode == MODE_LEGEND and legend_run:
			return ResultsScreen.parchment(int(legend_run.record.id))
		return ResultsScreen.parchment(int(human_pick.get("id", run.human if run else -1)))
	if scene == PASSWORD:
		return OVER_PICTURES[password_kind]
	return LOGOS.get(scene, -1)


## The title's own time (its +0x2c; the scene's frames after the goto's dim), -1 outside the title.
func title_time() -> int:
	return frame if scene == TITLE else -1


## The NAMCO logo's update after its dim (sc3_scene0d_update_namco_logo): the narrator's line at frame NAMCO_VOICE, its lines.
func _namco_frame() -> void:
	if frame == NAMCO_VOICE:
		_stream_voice(VOICE_NAMCO)
	var f := text.font
	var st := text.st
	_scene_runs(f.centred(st, NAMCO_TTL_AT, NAMCO_TTL, [CreditPrompts.WHITE]))
	_scene_runs(f.apply(st, NAMCO_CODES, [CreditPrompts.WHITE]))
	_scene_runs(f.centred(st, NAMCO_SERIAL_AT, NAMCO_SERIAL))


## The title's update once its stage is in (sc3_scene06_update_title from its state 0): the fade in, the narrator's line, the
## texts.
func _title_frame() -> void:
	var t := title_time()
	if t < 0:
		return
	if t == 0:
		screen.start(ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.FROM_COLOR, FADE_IN_LONG)
	elif t == TITLE_VOICE:
		_stream_voice(VOICE_TITLE)
	var f := text.font
	var st := text.st
	st.reset()                                     # FUN_00190990
	_scene_runs(f.apply(st, "#C", [TITLE_GREY]))
	if t > TITLE_BAR_AFTER:                        # FUN_00190a00: each line at the pen (#X#Y), then the next line 20 lower
		_scene_runs(f.apply(st, "#X#Y", [TITLE_BAR.x, TITLE_BAR.y]))
		_scene_runs(f.apply(st, "|"))
	st.reset()                                     # FUN_001f0ed0 (the colour 0x393550: white, FUN_00126f10)
	_scene_runs(f.centred(st, TITLE_LOGO_AT, TITLE_LOGO, [1.0, 1.0, Color(1, 1, 1, 1), TITLE_LOGO_CODE, TITLE_LOGO_Z]))
	_scene_runs(f.centred(st, COPYRIGHT_AT, copyright_text(f, st)))


## FUN_00191328 + FUN_0036f7a8: COPYRIGHT scaled to at most COPYRIGHT_WIDTH (its width on the state as it stands), printed with
## `%f` into "$P1$z%f/%f/%s".
static func copyright_text(f: SysFont, st: SysFont.State) -> String:
	var w := f.advance(st, "$P1%s", [COPYRIGHT]).x
	var k := minf(COPYRIGHT_WIDTH / w, 1.0) if w > 0.0 else 1.0
	return "$P1$z%.6f/%.6f/%s" % [k, k, COPYRIGHT]


func _scene_runs(runs: Array) -> void:
	for r in runs:
		scene_draws.append({text = r})


## FUN_0019d2e0 / FUN_0019d310 [B03]: the narrator's line `line` in the language of the voices (+ 1 in English), streamed; its
## FUN_00276d60 stops the system's sounds first (FUN_0027ce18).
func _stream_voice(line: int) -> void:
	_stream_line(line + (1 if settings.english() else 0))


## FUN_00276d60(n, 1) [B03] (FUN_00277318 in A10): the narrator's line `n` streamed on channel 1 under the sound engine's gate
## FUN_00277b38, at its own level (BattleText.SOUND_NARRATOR: SoundBus.narrator_vol).  [C code]
func _stream_line(n: int) -> void:
	if bgm.allowed():
		sounds.append(Vector3i(BattleText.SOUND_NARRATOR, n, 0))


## The ranking screen's length: 2100 frames for the 27-row pages, else 900.
func ranking_frames() -> int:
	return RANKING_LONG if PAGES[page] in [Page.LEGEND_CHARACTERS, Page.USAGE] else RANKING_SHORT


## The ranking page task's counter (DAT_004659cc +0x28) at this frame's update: 0 on the set-up frame, -1 outside the scene.
func ranking_time() -> int:
	return frame if scene == RANKING else -1


## FUN_0019b9e8: the ranking screen's stage code (Roster.stage_of_code), the last bout's with its layout (`stage_word`) or stage 1
## for an id past RANKING_STAGE_MAX.
func ranking_stage() -> int:
	return 1 if stage_word & 0xff > RANKING_STAGE_MAX else stage_word


## FUN_0019d150: the next attract bout: an even count the rotation fighter against a random other (FUN_0019ef88), an odd one a
## Legend boss against a random fighter (FUN_0019f0e0); scene 8 after the fade.  With `console_attract` every third is the
## console's step 2 (`console_step`), with `demo_reel` every one.
func attract_bout() -> void:
	var b := {}
	match 2 if demo_reel else attract_count % (3 if console_attract else 2):
		0:
			b = rotation_bout()
		1:
			b = boss_bout(boss)
			boss -= 1
			if boss < 1:
				boss = BOSS_FIRST
		_:
			b = console_step()
	attract_count += 1
	mode = int(b.mode)
	kind = int(b.battle_kind)
	launch = b
	_sound_reset()                                     # FUN_0019d150, which the title's own update runs: its sound holds the goto
	if demo_reel:                                      # the remake's own change waits for none
		key_on = 0
	goto(BATTLE)


## The weapon words (+0x235a, +0x235c) each side's fighter carries once its files are in, for fighters of ids `ids`: a CHAR file
## with its own weapon (chunk 9, every one) makes the load copy the side's `weapon_index` (+0x236e) into both words and build the
## weapon from the chunk (FUN_0037b208 state 0xb), and only a WEAP-file load changes that index (its state 1): Olcadan loads his
## pick's weapon 7, a human's as the computer's (sc3_player_load_task_update: FUN_001e1f90(f, 7, 1)) [C code + capture
## reload_standard1.json: both words and the index 7 in every fight of a human's Olcadan; regression: the port gave it the select's
## k & 1].  So the attract's side 1 carries 7 in every bout after an Olcadan stood there, and every other fighter's costume weapon
## with the side's index [C capture: every settled bout of the motion / AI captures, docs/04 2.2.1 "Captured values"].  `loads`: a
## set-up's own weapon word w >= 0 (FUN_001afa00's; the console's demonstration passes 1, EnbuDemo.WEAPON) has the load load WEAP
## file w: the index becomes w.
func load_weapon_words(ids: Array, loads := [-1, -1]) -> Array:
	var out := []
	for s in 2:
		if int(loads[s]) >= 0:
			weapon_index[s] = int(loads[s])
		elif Roster.is_random(int(ids[s])):
			weapon_index[s] = Roster.RANDOM_WEAPON
		out.append([weapon_index[s], weapon_index[s]])
	return out


## FUN_0019ef88(0): P1 the rotation table's fighter at DAT_0041a1b8, P2 a random other one of the table that can play (27 x a
## float draw), costumes rand % FUN_001e8890 (min(info +0x10, 6)), P1's home stage (sc3_fighter_info(P1) +0x12, the stack
## argument of FUN_001b1700), battle kind 1; then the rotation steps (FUN_0019ef10).
func rotation_bout() -> Dictionary:
	pick_counters = Roster.no_picks()
	var p1: int = ROTATION[clampi(rotation, 0, ROTATION.size() - 1)]
	var p2 := _other(p1)
	var k1 := _costume(p1)
	var k2 := _costume(p2)
	step_rotation()
	return {"kind": "bout", "mode": MODE_ATTRACT, "battle_kind": KIND_ROTATION, "p1": p1, "k1": k1, "p2": p2, "k2": k2,
		"stage": Roster.home_stage(p1)}


## FUN_0019f0e0(rank): P1 the Legend table's record of that rank (FUN_002ff7a0 / FUN_002ff970: id and variant), P2 a random
## other fighter with the costume laps % count, stage 0x19 (Chaos), battle kind 2.
func boss_bout(rank: int) -> Dictionary:
	pick_counters = Roster.no_picks()
	var p1 := 0
	var k1 := 0
	if legend_table and rank >= 1 and rank <= 3:
		p1 = legend_table.records[rank - 1].id
		k1 = legend_table.records[rank - 1].k
	else:                                                # no table: the default table's order is the rotation's [L]
		p1 = ROTATION[rank - 1]
	var p2 := _other(p1)
	var n := maxi(Roster.variants(p2), 1)
	return {"kind": "bout", "mode": MODE_ATTRACT, "battle_kind": KIND_BOSS, "p1": p1, "k1": k1, "p2": p2, "k2": laps % n,
		"stage": BOSS_STAGE, "boss": rank}


## The costumes the console's step 2 goes through: min(the fighter's variants, 2) (console FUN_001e74b0, a pminw with 2; the arcade's
## count is min(+0x10, 6)) [C code + C capture: k = 0, 1, 0 in the laps of console_enbu_2.json].
static func console_costumes(id: int) -> int:
	return clampi(Roster.variants(id), 1, CONSOLE_COSTUMES)


## The console's attract step 2 (MODE_DEMO / MODE_EXHIBITION above): the exhibition at index 0, else a demonstration; the index
## advances.  The exhibition's launch carries "exhibition" (the a3 scene), a demonstration's "demo" (its fighter, P1 alone).
func console_step() -> Dictionary:
	pick_counters = Roster.no_picks()
	var b := {}
	if demo_index == 0:                                   # FUN_0019c2f0(1)
		var p1: int = EXHIBITION_SIDES[0]
		var p2: int = EXHIBITION_SIDES[1]
		b = {"kind": "bout", "mode": MODE_EXHIBITION, "battle_kind": KIND_EXHIBITION, "p1": p1, "k1": laps % console_costumes(p1),
			"p2": p2, "k2": laps % console_costumes(p2), "stage": Roster.home_stage(p1),
			"exhibition": EndingScene.SCENE_DEMO_VERSUS}
		_demo_step()
		for _i in maxi((rng.rand() & 0xf) - 1, 0):        # FUN_00152fe8 & 0xf, less one, of FUN_0019c278
			step_rotation()
	else:                                                 # FUN_0019c510
		var id: int = demo_fighters[demo_index - 1]
		b = {"kind": "bout", "mode": MODE_DEMO, "battle_kind": EnbuDemo.KIND, "p1": id,
			"k1": demo_laps % console_costumes(id), "w1": EnbuDemo.WEAPON, "stage": EnbuDemo.stage_of(id), "demo": id}
		_demo_step()
	return b


## Whether scene 8 plays a piece of the demonstration reel (`demo_reel`): its exhibition or a demonstration, the dim into the next
## one too; not a joined game, whose mode is another from the join's frame on.
func reel_piece() -> bool:
	return demo_reel and scene == BATTLE and (mode == MODE_DEMO or mode == MODE_EXHIBITION)


## The demonstration reel's browse (game/arcade.gd's Left / Right while one of its pieces plays): the piece `by` from the playing
## one (the exhibition piece 0, the demonstrations 1 .., each lap after the last; back from lap 0's exhibition: that lap's last)
## becomes the one `console_step` takes next, and the host ends the playing piece as its own end does (`bout_done` starts the
## next).  The playing piece is the one before the index and lap `console_step` left.  False, and nothing changed, outside a
## piece of the reel or while the scene changes.
func reel_step(by: int) -> bool:
	if not reel_piece() or next_scene >= 0:
		return false
	var n := demo_fighters.size() + 1
	var at := demo_laps * n + demo_index - 1 + by
	if at < 0:
		at = posmod(at, n)
	demo_laps = at / n
	demo_index = at % n
	return true


## FUN_0019c4d8: the step-2 index past 3 (past the last of `demo_fighters`) goes back to 0 and counts a lap.
func _demo_step() -> void:
	demo_index += 1
	if demo_index > demo_fighters.size():
		demo_index = 0
		demo_laps += 1


## FUN_0019ef10: the next rotation fighter that can play; a lap counts at the wrap.
func step_rotation() -> void:
	for _i in ROTATION.size() + 1:
		rotation += 1
		if rotation > ROTATION.size() - 1:
			rotation = 0
			laps += 1
		if _playable(ROTATION[rotation]):
			return


func _other(p1: int) -> int:
	for _i in 256:
		var id: int = ROTATION[clampi(int(rng.mt_float() * 27.0), 0, ROTATION.size() - 1)]
		if id != p1 and _playable(id):
			return id
	return p1


func _costume(id: int) -> int:
	return rng.rand() % maxi(Roster.variants(id), 1)


func _playable(id: int) -> bool:
	return not can_play.is_valid() or bool(can_play.call(id))


## The launch the view must start, once.
func take_launch() -> Dictionary:
	var l := launch
	launch = {}
	var picked: BoutSetup = l.get("picked")        # a bout's files (the select's, a Legend battle's)
	var at := FightStart.stage_of_path(picked.stage) if picked else Roster.stage_of_code(l.get("stage", stage_word))
	if at.x >= 0:                                  # FUN_001e9250: the bout's stage word DAT_00419688
		stage_word = Roster.stage_code(at)
	return l


## The select's choices (scene 0x0b): the bout of the mode.  The Standard mode takes the player's pick (`bout.human`: {id, k, w,
## fighter, motions, weapon}) and starts its run (FUN_00264ac8 -> FUN_002fd9b8, the opponent, its costume and stage); the
## training takes both picks (`bout.sides`, the player's and the computer's that the player chose) and the stage, the player
## against the computer with the game's Training object.  `bout.starts`: where the cursors stood (`cursors`).  The choices wait in
## `select_exit` while the select's exit runs, from the next frame on (sc3_charselect_main sets its state 0xb): `_select_out`.
func select_done(bout: Dictionary) -> void:
	if scene != LOAD or not select_exit.is_empty():
		return
	select_exit = bout
	select_exit_state = 0
	if bout.has("starts"):
		cursors = bout.starts


## A frame of the select's exit (FUN_00264ac8, state +0x51).  0: the music stops (FUN_0027da88 [B03 0x27d4d0]) and the select's
## picture is asked for; 1, the next frame, the picture copied: the slider 4 to 0 in 20 frames and the curtain closes over it
## (DAT_0041a760 = 0, FUN_001f1b20(0x3934e0, &DAT_0041a760)); 2: once it is closed, the bout (`_select_launch`; the Legend's
## select goes on itself, LegendFlow.begin).  Regressions: the music played on until the battle load's jingle; the exit began in the
## frame of the last choice, scene 8 and the credit overlay's gate a frame early [C code; C captures music_scenes2.json: the music
## stops 31 frames before scene 8, credit_gate1.json: the gate off in the 33 frames 12644 .. 12676, the last scene 8's first].
func _select_out() -> void:
	match select_exit_state:
		0:
			bgm.stop()
			select_exit_state = 1
		1:
			bgm.buses.set_slider(0.0, SoundBus.SLIDERS - 1, SELECT_OUT_FRAMES, bgm.locked())
			curtain.start(0)
			select_exit_state = 2
		2:
			if curtain.state() != Curtain.State.CLOSING:       # FUN_001f1068() == 2, or none left
				select_exit_state = SELECT_LEFT
				if not select_exit.has("legend"):
					var bout := select_exit
					select_exit = {}
					_select_launch(bout)


## The exit's state 2 found the curtain closed, in this frame: the Legend's select starts its run (regression: it looked at the
## curtain itself, a frame before the exit's update does).
func select_closed() -> bool:
	return not select_exit.is_empty() and select_exit_state == SELECT_LEFT


## ... then the select ends and the battle starts at once (sc3_scene0b_update_battle_load: sc3_scene_start(8, 0), no dim; its
## battle load opens the curtain, BattleLoad).  The Legend mode's select goes on itself (LegendFlow.begin).
func _select_launch(bout: Dictionary) -> void:
	if mode == MODE_STANDARD and run and bout.has("human"):
		human_pick = bout.human
		run.begin(int(human_pick.id), int(human_pick.k))
		launch = standard_bout()
	elif mode == MODE_TRAINING and training:
		if bout.has("sides") and player >= 0:
			human_pick = bout.sides[player]
		training_bout = bout.merged({"kind": "bout", "mode": mode, "humans": [player == 0, player == 1], "training": training}, true)
		launch = training_bout.duplicate()
	else:
		if mode == MODE_VERSUS and bout.has("sides"):
			picks = bout.sides
		launch = bout.merged({"kind": "bout", "mode": mode}, true)
	phase = PHASE_BOUT
	goto(BATTLE, 0, false)


## The bout of the run's battle n: the player's pick on its side against the run's opponent (FUN_002fdb18), costume (FUN_002fda58)
## and stage (FUN_002fde10), with the run's clock and statistics (Bout.set_run).
func standard_bout() -> Dictionary:
	var opp := run.opponent()
	var k := run.costume()
	return {"kind": "bout", "mode": MODE_STANDARD, "human_side": player, "human": human_pick, "opponent": opp,
		"opponent_k": k, "stage": run.stage(), "battle": run.battle, "boss": run.boss,
		"run": {"clock": run.clock.duplicate(), "stats": run.stats, "battle": run.battle,
			"final": run.final_id, "adjust": run.adjust},
		"humans": [player == 0, player == 1], "ending": ending_scene()}


## The a3 scene the run's last battle ends with when the human wins it (FUN_001a7e10: DAT_0041a0a0 0x4b, 0x4c for Night Terror), 0 in
## the other battles: the bout plays it in its phase 0x19 (RoundFlow.ending_step).
func ending_scene() -> int:
	return EndingScene.scene_of(run.final_id) if run.battle >= StandardRun.BATTLES else 0


## The end of a bout (scene 8): the attract bout's end -> the ranking screen (FUN_0019b9b8(0x1e, 1)); a game's match end ->
## the mode's way on (docs/03 2.4.1 "The result code", FUN_001ad488): in the Standard mode a win the next battle, the last one the
## ending, a loss phase 8's continue; the other modes end after their match.
## A match that ended in the frame before a challenge leaves the game its statistics alone; a versus match's end goes to
## `_versus_end`; the training's match ends when its time is up (result code 5): the results (RankTrai).  Called over the bout
## still on the screen where `runs_on` says so, else by its viewer's return.
func bout_done(result: Dictionary) -> void:
	if scene != BATTLE:
		return
	last_result = result
	if challenger >= 0:                                # its viewer was leaving already: `challenge` had no bout to keep them from
		_keep_stats(result.get("run", {}))
		return
	if mode == MODE_ATTRACT:
		mode = MODE_NONE
		goto(RANKING)
		return
	if mode == MODE_DEMO or mode == MODE_EXHIBITION:     # the console's step 2: the NAMCO logo next
		var was := mode
		mode = MODE_NONE
		if demo_reel:                                    # the reel: its next piece after the scene change's fade
			attract_bout()
		else:
			goto(NAMCO, 0 if was == MODE_DEMO else EXHIBITION_FADE)
		return
	if mode == MODE_VERSUS:
		if int(result.get("code", RoundFlow.MATCH_VERSUS)) == RoundFlow.MATCH_CLEARED:
			_event_versus_end(int(result.get("winner", -1)))
		else:
			_versus_end(int(result.get("winner", -1)))
		return
	if mode == MODE_TRAINING and training and not result.is_empty():
		_key_on_task()                                   # the phase 3 that ends it has just keyed the dummy (RoundFlow.stop_system)
		goto(RESULTS)
		return
	if mode == MODE_LEGEND and not result.is_empty():  # phase 5's result task (game/legend_flow.gd), then FUN_001ad488
		legend_result = result
		launch = {"kind": "legend"}
		return
	if mode == MODE_STANDARD and run and not result.is_empty():
		match run.finish(int(result.get("winner", -1)) == player, result.get("run", {})):
			StandardRun.WIN:
				_next_battle_music()
				launch = standard_bout()
			StandardRun.LOSS:
				_set_phase(PHASE_CONTINUE)
			StandardRun.CLEARED:
				ending = 1                             # sc3_round_end_decide's FUN_0019bf28(1) with the code 5
				_ending_done()
		return
	game_over()


## Whether the finished match's way on is phase 8 or 9 (FUN_001ad488 [B03]): a lost Standard battle's continue, an EVENT MODE
## versus match's game over.  The bout then stays on the screen and goes on under them (RoundFlow.on_match_end calls
## `bout_done` at the match's end); every other end leaves it.
func runs_on(result: Dictionary) -> bool:
	if scene != BATTLE or next_scene >= 0 or challenger >= 0 or live_bout == null:
		return false
	if mode == MODE_STANDARD:
		return run != null and int(result.get("winner", -1)) != player
	return mode == MODE_VERSUS and int(result.get("code", RoundFlow.MATCH_VERSUS)) == RoundFlow.MATCH_CLEARED


## sc3_battle_set_phase over a finished bout, the one on the screen with it (RoundFlow.set_phase): phase 8 starts an X-Fade (its
## case 8; the ending's, FUN_001ad488's after its set_phase(0x19), is the bout's: RoundFlow.next_round) (docs/05 3.3 "The
## picture cross-fade").
func _set_phase(p: int) -> void:
	phase = p
	phase_frame = 0
	if live_bout != null:
		live_bout.round.set_phase(p)
	if p == PHASE_CONTINUE:
		_arm_count()
		if not xfade.bound:                            # a bout's own set_phase started it
			xfade.start()


## The cleared run's bout is over: the ending ran in it (phase 0x19, the scene's end or the human's Start) and its controller's
## last act is sc3_scene_goto(0x2f, 0x1e): the staff roll after 30 frames, the picture dimming over the bout's last frame.  The
## battle phase word stays 0x19 until the next match reset (the credit prompts read it).  A run whose bout had no scene to play
## (no ending glb: `make import`) goes the same way.  [C code]
func _ending_done() -> void:
	phase = PHASE_ENDING
	phase_frame = 0
	goto(STAFF)


## FUN_001ae248: the count at 10, its frames and the button lock at 0.
func _arm_count() -> void:
	cont.arm()


## FUN_001acca8 [B03 0x1acce8]: the next battle dims the picture (FUN_001a6028(0x1e)) and fades the music out in 30 frames and
## stops it (FUN_0027ccc0(0) [B03 0x27c708] stops the sounds: the bout's, gone in the port); its battle load fades back in
## (ScreenFade.load_in).
func _next_battle_music() -> void:
	screen.dim(MUSIC_FADE)
	bgm.fade(-1.0, 0.0, MUSIC_FADE, true)


## Scene 8's phases over a finished bout, one frame.
func _battle_phase() -> void:
	var was := phase
	match phase:
		PHASE_CONTINUE:
			_continue_music()
			_continue()
			_continue_texts()
		PHASE_GAME_OVER:
			if phase_frame == 0:                           # FUN_001ae640 [B03 0x1ae680]: the music out with the picture
				bgm.fade(-1.0, 0.0, MUSIC_FADE, true)
				screen.start(0.0, 0.0, 0.0, ScreenFade.TO_COLOR, GAME_OVER_FADE)
			if phase_frame >= GAME_OVER_FADE:              # FUN_001ae680: past its frame 0x1d, scene 0x10 after the fade
				phase = PHASE_BOUT
				game_over()
	if phase == was:                                   # a new phase starts at its frame 0 the next frame (sc3_battle_set_phase:
		phase_frame += 1                               # the timer -1, the update's increment before the handler)


## Phase 8's music (FUN_001ae338 [B03 0x1ae378]): its frame 0 gives the track back (FUN_001a6a80: from 0 to CONTINUE_LEVEL in
## 180 frames) when the stream no longer plays, else fades it to CONTINUE_LEVEL in 30 frames, then the sliders
## (FUN_00278b90(0.8, 4, 20), FUN_001a8eb0(1, 1, 1), RoundFlow.SLIDER_REPLAY's levels); every frame a stream that stopped starts
## the track again.
func _continue_music() -> void:
	if phase_frame == 0:
		if bgm.busy():
			bgm.fade(-1.0, CONTINUE_LEVEL, MUSIC_FADE, false)
		else:
			bgm.restart(CONTINUE_LEVEL)
		var s := RoundFlow.SLIDER_REPLAY
		bgm.buses.set_slider(float(s[0]), RoundFlow.SLIDER_LOOPS, int(s[1]), bgm.locked())
		bgm.buses.set123(float(s[2]), float(s[3]), float(s[4]), bgm.locked())
	if not bgm.busy():
		bgm.restart(CONTINUE_LEVEL)


## Phase 8's two texts (FUN_001ae378, drawn every frame after FUN_001ae260 stepped the count): CONTINUE? and the count (below 0: 0) in the
## large gold letters of the system font, centred at x 320, y 300 and 360 (checked on the captured screen, work/captures/credit_shots).
func _continue_texts() -> void:
	var f := text.font
	var st := text.st
	st.reset()
	_scene_runs(f.centred(st, CONTINUE_TEXT_AT, CONTINUE_TEXT_FORMAT, [-1, CONTINUE_PALETTE, text.text_of(CONTINUE_TEXT)]))
	_scene_runs(f.centred(st, CONTINUE_NUMBER_AT, CONTINUE_NUMBER_FORMAT, [-1, CONTINUE_PALETTE, maxi(cont.count, 0)]))


## Phase 8 (FUN_001ae378 / FUN_001ae260) for the loser, the player: a coin re-arms the count (FUN_00271a08); past the button lock a
## button below 8 steps it at once; it steps every 90 frames (the announcer calls each number); below 0 phase 9.  A start with a
## credit (the overlay's join FUN_0019ea20 with the offer set) continues: one more counted and the same battle again (the reload,
## phase 10 -> 7), or the select of scene 0x0b with CHARACTER CHANGE AT CONTINUE on (sc3_start_battle(2, -1, 0)):
## `_continue_start`, which the overlay runs before the scene's update (`_overlay_starts`), so the phase does not run in its frame
## [C code; regression: the phase's own update took the start, the select's dim a frame late].
func _continue() -> void:
	if player < 0:
		return
	var over := cont.step(pressed[player], _coined[player])
	if cont.called >= 0:                               # FUN_001ae260 in phase 8: the number called (the system sound count + 1)
		_system_sound(cont.called)
	if over:
		_set_phase(PHASE_GAME_OVER)


## The player's start in phase 8 (FUN_0019ea20 with the offer set).
func _continue_start() -> void:
	_sub0_sound(START_SOUND)
	_take_credit(player, continue_cost)                # the Continue cost, not the Start cost
	run.continue_run()
	versus[player].clear()                             # FUN_0019ea20 clears +0x51c0 / +0x51e8
	phase = PHASE_BOUT
	if live_bout != null:                              # FUN_0027c7e0 on both sides
		live_bout.round.stop_sides()
	if character_change:
		launch = {"kind": "select", "mode": mode, "side": player}
		_start_battle_music()
		goto(LOAD)
	else:
		launch = standard_bout()
		launch.continuing = player                     # the reload goes to phase 7: only the player enters (RoundFlow)


## The Legend run runs in scene 8 (docs/03 2.4.1 "The Legend run"; game/legend_flow.gd stands for its screens): the select's exit
## (FUN_00264ac8, the curtain closed) starts scene 8 at once (sc3_scene0b_update_battle_load: sc3_scene_start(8, 0)), as the
## Standard mode's does.  [C code; B03]  `r`: the run.
func legend_begin(r: LegendRun) -> void:
	if scene == LOAD and mode == MODE_LEGEND:
		legend_run = r
		select_exit = {}
		phase = PHASE_BOUT
		goto(BATTLE, 0, false)


## A Legend battle's load (the battle load FUN_001a7e70 at its state 0 in mode 0x1b: the intro FUN_001a6b20, both sides' Lv and
## four stats, which game/legend_flow.gd's intro shows [L: its own layout and length]); after the select's exit or a reload
## (FUN_001a8b50 sets DAT_005231b8) the picture stays dark until the viewer's battle load (BattleLoad) opens the curtain, fades in
## and plays the jingle.  The reload set phase 0, cleared the HUD flag DAT_00419818 and copied the
## battle DAT_00419720 (FUN_001a8b50) after the opponent's rank DAT_0041a1f0 (FUN_001a1318 -> FUN_002ffc80): the credit overlay
## reads no bout's words and the battle's `words` (battle, boss the rank, final FUN_001a1e18(0); CreditPrompts._status).
func legend_intro(words: Dictionary) -> void:
	battle_words = {}
	legend_words = words.duplicate()


## The statistics block of a bout a challenger stopped, kept for the game's resumed bout (FUN_001a20d8 saves the human's
## fighter block as it stands, FUN_001a22e0 puts it back).
func _keep_stats(state: Dictionary) -> void:
	if not state.has("stats"):
		return
	if mode == MODE_STANDARD and run:
		run.stats = state.stats
	elif mode == MODE_TRAINING and training:
		training.stats = state.stats


## The bout of a Legend battle (`p`: its files and the run's fields, game/legend_flow.gd).
func legend_bout(p: BoutSetup) -> void:
	if scene != BATTLE or mode != MODE_LEGEND:
		return
	launch = {"kind": "bout", "mode": MODE_LEGEND, "picked": p, "humans": p.humans if not p.humans.is_empty() else [true, false],
		"run": p.run}


## Phase 5's result task (sc3_phase5_handler in mode 0x1b with the result 3 .. 5: FUN_003003e8, FUN_00301740, FUN_002bb758 kind 2:
## BATTLE RESULT, the status points, the change screen, the name entry): the bout's result for game/legend_flow.gd, once.
func take_legend_result() -> Dictionary:
	var r := legend_result
	legend_result = {}
	return r


## The Legend run resumes the battle a challenge stopped (`_resume`), once.
func take_legend_resume() -> bool:
	var r := legend_resume
	legend_resume = false
	return r


## The result task is done and the run goes on (FUN_001ad488: the result 3, or 4 with the battle counted, then FUN_001acce8): the
## next battle's dim and music out (`_next_battle_music`); its load is the next intro (`legend_intro`).
func legend_next() -> void:
	if scene == BATTLE and mode == MODE_LEGEND:
		_next_battle_music()


## Battle 8's result task is done (the result 5, FUN_0019bf68(1)): the results scene 0x36 (FUN_001ad488, kind 2 with RankKarm:
## LegendSummary, `summary`).
func legend_done() -> void:
	if scene == BATTLE and mode == MODE_LEGEND:
		ending = 1
		goto(RESULTS)


## Phase 9 (FUN_001ae680): a 30-frame fade, then scene 0x10 after a game over (FUN_0019bf28(0): DAT_00522ad8 0).
func game_over() -> void:
	ending = 0
	goto(PASSWORD)


## FUN_001ae588 [B03 0x1ae5c8] at scene 0x10's frame 3 without a password (DAT_00469035 0: after a game over, or with the operator's
## BARCODE & PASSWORD off, which the port takes it as after a cleared run too; docs/03 "Scene 0x10's picture"): the music
## PASSWORD_TRACKS[kind] at MUSIC_LEVEL straight on the stream (FUN_00276b40: no gate), the GAME OVER letters (FUN_001f7c88,
## BattleText.game_over: the narrator's line 2) and the play-time counters (FUN_0026ba00, not ported).  [C code]
func _password_setup() -> void:
	bgm.set_volume(MUSIC_LEVEL)
	bgm.start_file(PASSWORD_TRACKS[password_kind])
	text.game_over()


## Scene 0x10's time (DAT_005231d0): the scene ends at this frame.
func password_frames() -> int:
	return PASSWORD_TIMES[password_kind]


## The staff roll (scene 0x2f, FUN_00200820 [B03 0x200338]; engine/staff_roll.gd steps its clock, script and pictures): its end stops
## the music (FUN_0027d4d0) and goes to the results (sc3_scene_goto(0x36, 0x1e), the Standard mode's; the other modes' scene 0x10 /
## 0x2e are not reached by this flow); Start fades the picture and the music out in STAFF_OUT frames (FUN_001a5d38(0, 0, 0, 1, 60),
## FUN_0027d5e8(-1, 0, 60, 1)) and goes there 61 frames on.
func _staff() -> void:
	staff.step(text.font, text.st, player >= 0 and pressed[player] & PAD_START != 0)
	_scene_runs(staff.runs)
	if staff.skipped:
		bgm.fade(-1.0, 0.0, STAFF_OUT, true)
		screen.start(0.0, 0.0, 0.0, ScreenFade.TO_COLOR, STAFF_OUT)
	match staff.finished:
		StaffRoll.END_ROLL:
			bgm.stop()
			goto(RESULTS)
		StaffRoll.END_SKIP:
			goto(RESULTS)


## Scene 0x36 shows a cleared Standard run's result (ResuMana kind 0, RankStan) or the training's (kind 1, RankTrai).
func ranked_results() -> bool:
	return mode == MODE_STANDARD and run != null or mode == MODE_TRAINING and training != null


## The Legend summary for a frame (RankKarm and its child tasks, then its draws); the scene is done in its state 7 with no ranking
## name entry pending (FUN_002bc390).
func _summary() -> void:
	summary.step(pressed[player] if player >= 0 else 0, _held[player] if player >= 0 else 0,
			repeated[player] if player >= 0 else 0)
	scene_draws.append_array(summary.draws(text.font))
	if summary.done() and not entry_pending():
		results_done()


## The results task's kind (FUN_0030a2a8): the training's, the Legend mode's, else the Standard mode's.
func results_kind() -> int:
	match mode:
		MODE_TRAINING:
			return ResultsScreen.KIND_TRAINING
		MODE_LEGEND:
			return ResultsScreen.KIND_LEGEND
	return ResultsScreen.KIND_STANDARD


## The results task's states: RankStan's three or RankTrai's two.
func _rank_timers() -> Array:
	return TRAIN_TIMERS if mode == MODE_TRAINING else RANK_TIMERS


## The state in which the results task is done.
func rank_done() -> int:
	return _rank_timers().size()


## RankStan (FUN_002bce88) / RankTrai (FUN_002bdb10) for a frame: Start cuts its state's time once the lock ran out, the timers
## count down, the next state when it is over; then the name entry's overlay (FUN_001a2750, the main loop's), the rows written
## when it takes the name; the scene is done in the last state with no entry pending (FUN_002bc390).
func _rank() -> void:
	var p := pressed[player] if player >= 0 else 0
	if rank_state < rank_done():
		if p & PAD_START and rank_lock <= 0:
			rank_timer = 0
		var was := rank_timer                          # FUN_002bcc90: +0x50, the timer before this frame's step
		rank_timer -= 1
		rank_lock = maxi(rank_lock - 1, 0)
		if rank_state == 0:
			_slide_lines(was)
		if rank_state == RANK_COUNT and mode != MODE_TRAINING:
			_count_up(p)
		elif rank_timer < 0:
			_rank_state(rank_state + 1)
	_rank_draw()
	if rank_state == rank_done() and not (entry and entry.active()):
		results_done()


## RankStan's draw (FUN_002bd270) / RankTrai's (FUN_002bdb20) after the update: the rows at their slide, every state.
func _rank_draw() -> void:
	var training_mode := mode == MODE_TRAINING
	var p := ResultsScreen.slide(rank_state, rank_timer, training_mode)
	if training_mode:
		scene_draws.append_array(ResultsScreen.training(text.font, p, training.rows()))
	else:
		scene_draws.append_array(ResultsScreen.standard(text.font, p, run, rank_shown))


## State 0's lines (FUN_002bd000 / FUN_002bd0a8, RankTrai's FUN_002bd9d0 / FUN_002bda78): each row's slide offset crossing its
## start (ResultsScreen.starts) plays line 0x29, its end (`lands`) 0x2a, as the timer passes it this frame (timer < t <= was).
func _slide_lines(was: int) -> void:
	var training := mode == MODE_TRAINING
	for k in 2:
		for t in (ResultsScreen.lands(training) if k else ResultsScreen.starts(training)):
			if float(rank_timer) < t and t <= float(was):
				_sub0_sound(RANK_LINE_DOWN if k else RANK_LINE_IN)


## RankStan's state 1 (FUN_002bd150): the clear time counts up by int(sqrt(total)) a frame (at least 1, at most what is left),
## all of it once Start is pressed with the lock run out; line 0x2b each time the tick runs below 0 (every 5 frames); state 2
## when nothing is left.  [C code]
func _count_up(p: int) -> void:
	if rank_left > 0:
		var step := rank_left
		if not (p & PAD_START and rank_lock <= 0):
			step = clampi(int(sqrt(float(rank_total))), 1, rank_left)
		rank_left -= step
		rank_shown += step
		rank_tick -= 1.0
		if rank_tick < 0.0:
			_sub0_sound(RANK_LINE_COUNT)
			rank_tick = RANK_TICK
	if rank_left == 0:
		_rank_state(RANK_ENTRY)


## RankStan's set-up (FUN_002bccd8 / FUN_002bcd28): the count-up from 0 to battle 9's record (StandardRun.lap_cs), its tick at 4.
func _rank_init() -> void:
	rank_total = run.lap_cs(StandardRun.BATTLES) if mode == MODE_STANDARD and run else 0
	rank_left = rank_total
	rank_shown = 0
	rank_tick = RANK_TICK


## FUN_002bcdd0: RankStan's state `st`; state 2 places the run (the result record FUN_002b9b78) in STANDARD and VS and arms the
## name entry with the better place when it has one (FUN_001a3010).  RankTrai's state 1 arms the VS name entry (FUN_001a2668).
func _rank_state(st: int) -> void:
	rank_state = st
	var timers := _rank_timers()
	if st >= timers.size():
		rank_timer = 0
		return
	rank_timer = timers[st][0]
	rank_lock = timers[st][1]
	if mode == MODE_TRAINING:
		if st == TRAIN_ENTRY and player >= 0:
			_vs_entry(player, human_pick)
		return
	if st != RANK_ENTRY:
		return
	var sp := rankings.standard_place(run.time_cs())
	var vp := rankings.vs_place(vs_wins())
	var m := (NameEntry.MASK_MODE if sp != Rankings.NOT_RANKED else 0) | (NameEntry.MASK_VS if vp != Rankings.NOT_RANKED else 0)
	if m == 0:
		return
	const NONE := 9999
	entry = NameEntry.new()
	entry.arm(m, mini(NONE if sp < 0 else sp, NONE if vp < 0 else vp), run.human, mode)
	entry_side = player
	entry_record = {"id": run.human, "k": run.human_k, "wins": vs_wins(), "time": run.time_cs()}


## The player's versus record's wins (+0x51e8, docs/05 4.4).
func vs_wins() -> int:
	return versus[player].wins if player >= 0 else 0


## FUN_001a3078: the taken name goes into the lists the entry was armed for (its record `entry_record`; the mode's list is
## LEGEND MODE in the Legend mode, else STANDARD), then the block is saved.
func _write_ranks() -> void:
	var r := entry_record
	if entry.mask & NameEntry.MASK_VS:
		rankings.insert_vs({"wins": r.wins, "id": r.id, "k": r.k, "name": entry.name})
	if entry.mask & NameEntry.MASK_MODE and mode == MODE_LEGEND:
		rankings.insert_legend({"value": r.exp, "id": r.id, "k": r.k, "name": entry.name})
	elif entry.mask & NameEntry.MASK_MODE:
		var t: int = r.time
		rankings.insert_standard({"id": r.id, "k": r.k, "m": t / 6000, "s": t / 100 % 60, "cs": t % 100, "name": entry.name})
	_save_rankings()


func _save_rankings() -> void:
	if rankings_path != "":
		rankings.save(rankings_path)


## FUN_001a25a8 from RankKarm's state 6 (FUN_002be378, after its hint text): the run's place in LEGEND MODE by its EXP
## (FUN_002ba500 -> FUN_002ba6d0) and in VS arm the name entry with the better one (mask bit 0 the mode's list, bit 1 VS;
## FUN_001a3010).  `exp`, `id`, `k`: the run record's +0x10, the fighter and its variant (the result record FUN_002b9b78).
func legend_rank_entry(exp: int, id: int, k: int) -> void:
	if player < 0:
		return
	var lp := rankings.legend_place(exp)
	var vp := rankings.vs_place(vs_wins())
	var m := (NameEntry.MASK_MODE if lp != Rankings.NOT_RANKED else 0) | (NameEntry.MASK_VS if vp != Rankings.NOT_RANKED else 0)
	if m == 0:
		return
	const NONE := 9999
	entry = NameEntry.new()
	entry.arm(m, mini(NONE if lp < 0 else lp, NONE if vp < 0 else vp), id, mode)
	entry_side = player
	entry_record = {"id": id, "k": k, "wins": vs_wins(), "exp": exp}


## Whether a ranking name entry still runs (the results wait for it: FUN_002bc390).
func entry_pending() -> bool:
	return entry != null and entry.active()


## FUN_003013d8, FUN_002baa88 and the backup's flag DAT_0045ecc0 |= 1 (the mode select's set-up, scene 0x10 five frames before its
## end and at its end, FUN_001ae708): the Legend table sorted by EXP (a changed record keeps its place until then), LEGEND
## CHARACTERS rebuilt from it, the table saved [port: the battery-backed RAM's write].
func _sort_legend() -> void:
	if legend_table == null:
		return
	legend_table.sort()
	_rebuild_characters()
	if legend_save_path != "":
		legend_table.save(legend_save_path)


## FUN_002baa88 on the flow's Legend table (the mode select's set-up, RankKarm's end, a registration, the ranking screen).
func _rebuild_characters() -> void:
	if legend_table:
		rankings.rebuild_characters(legend_table)


## FUN_0026bb68 from the select's confirm (FUN_00261900): side `s`'s pick (`id` -1 for the RANDOM cell, counted with k 0) counts
## in the usage when it is a player's own pick (in versus either side's; else the player's, not the computer's fighter the player
## picks in training or the Legend mode's second pick) and the side's versus record has no streak (+0x51ee: a champion's pick does
## not count) [L: in versus the game tests the streak of DAT_004197d4, taken as the champion's].
func book_pick(s: int, id: int, k: int) -> void:
	if s < 0 or s > 1 or mode != MODE_VERSUS and s != player or versus[s].streak != 0:
		return
	rankings.book_usage(id, 0 if id < 0 else k)
	_save_rankings()


## Whether side `s`'s start (with a credit) challenges now (the join FUN_0019ea20 -> FUN_0019e7f8 while a game runs): the credit
## overlay's rule (CreditPrompts.joinable: a side that does not play, its game mode taking a join (Standard but in the ending,
## versus, training with CHALLENGER AT TRAINING, Legend with CHALLENGER AT LEGEND), the battle not waiting (PLEASE WAIT)).  So a
## Standard, training or Legend bout (the Legend's load and result screens too: its run is scene 8's), the champion's mode select
## after a versus (the mode stays 0xd), not the mode select after a join (mode 0: CANNOT JOIN), and the select until its exit
## (FUN_00264ac8, whose state 0xb no longer looks for a second player: the overlay's gate keeps a start from then on for scene 8,
## `gate`).
func can_challenge(s: int) -> bool:
	if s == player or scene == LOAD and (not select_exit.is_empty() or next_scene >= 0 or select_join >= 0):
		return false
	return CreditPrompts.joinable(self, s)


## FUN_001a8898 [B03 0x1a88d8]'s first frame of a challenger's window: the stream stopped (FUN_0027da88 [0x27d4d0]), the voices
## and sounds (FUN_0027ce18 [0x27c860], FUN_0027ccc0(1) [0x27c708]: the voice groups and the waiting key-ons; the fighters' streamed
## lines play on), the bout's fighters without input under the HUD's end and its camera (RoundFlow.challenge_stop), the track
## Bgm.CHALLENGER at MUSIC_LEVEL with sub-bank 0's entry 0x1a (Bgm.CHALLENGER_LINE), and the NEW CHALLENGER!! banner (FUN_001f87d8,
## BattleText.challenger_banner).
func _challenge_window() -> void:
	if challenge_frame != 0:
		return
	bgm.stop()
	if live_bout != null:
		live_bout.round.challenge_stop()
	bgm.set_volume(MUSIC_LEVEL)
	bgm.play(Bgm.CHALLENGER)
	text.challenger_banner(scene, player)


## sc3_modeselect_versus_join [B03 0x293c08] (the mode select's state while a challenger joins; its menu stands): the banner
## at its frame 0, the versus battle once its count is past JOIN_FRAMES (sc3_start_battle(2, -1, 0)).  Not ported: the play-time
## counters (FUN_0026bb20 / FUN_0026bc78).
func _mode_select_join() -> void:
	if challenge_frame == 0:
		text.challenger_banner(scene, player)
	elif challenge_frame > JOIN_FRAMES:
		_start_versus()
		return
	challenge_frame += 1


## The challenge of side `s`: a credit taken, its offer gone; scene 8 stops the bout for 0x14a frames (FUN_001a88d8), the mode
## select waits JOIN_FRAMES (`_mode_select_join`), the select restarts as a versus pick (`_select_join`).
func challenge(s: int) -> void:
	_sub0_sound(START_SOUND)
	_take_credit(s)
	if scene == BATTLE:                                # FUN_0019e7f8(1, 0) before the lock: the sliders 1 .. 3 at 1.0
		bgm.buses.set123(1.0, 1.0, 1.0, bgm.locked())
		if live_bout != null:
			if vs_offer[s] != null:                    # FUN_0027c7e0 on both sides
				live_bout.round.stop_sides()
			_keep_stats(live_bout.run_state())         # FUN_001a20d8, before the mode changes under it; the stopped bout's clock
			live_bout.challenged(s)                    # is dropped: the resumed battle's match reset (FUN_001b1060) restores the
	challenger = s                                     # copy of the last match decision [C code]
	challenge_frame = 0
	if vs_offer[s] == null:
		cursors[s] = Roster.new_start(s)
	vs_offer[s] = null
	if scene == LOAD:
		_select_join(s)


## A challenger in the select (scene 0x0b, FUN_0019e7f8(0, 0) from the overlay's join): the game kept (`_keep_game`), the mode
## 0xd with the incumbent as the champion and no challenger's window (FUN_00261418 clears DAT_0041974c); the running select
## takes `select_join` and restarts as a versus pick (FUN_00261418: select/select.gd, SelectModel.versus_join) under the NEW
## CHALLENGER!! banner.  Not ported: the play-time counters (FUN_0026bc78 / FUN_0026bb20), the pause controller's state 2
## (FUN_001995d0(0x419754, 2): FUN_00253ea8's word DAT_004550f8 by the mode, read nowhere the port runs [L]).
func _select_join(s: int) -> void:
	_keep_game()
	if player >= 0:
		champion = player
	challenger = -1
	_set_mode(MODE_VERSUS)
	select_join = s
	text.challenger_banner(LOAD, player)


## FUN_001a20d8: the game a challenge interrupts, kept for its resumption (DAT_0041984c, the block 0x419860; {} = 0xd, none).  In
## a bout every game but the attract's; at the mode select none; in the select only a Standard run that has begun (the fighter's
## +0x3de8: the select's exit FUN_00264ac8 sets it in mode 1, the mode select's set-up clears it), so a challenge at the first
## pick of a Standard, training or Legend game ends that game.
func _keep_game() -> void:
	if not saved.is_empty() or player < 0 or mode == MODE_VERSUS or mode == MODE_NONE or scene == MODE_SELECT:
		return
	if scene == LOAD and not (mode == MODE_STANDARD and run != null and not human_pick.is_empty()):
		return
	saved = {"mode": mode, "run": run, "human_pick": human_pick, "player": player, "training": training,
		"training_bout": training_bout, "legend_run": legend_run,
		"legend_battle": legend_run.battle if legend_run else 0}   # DAT_00419854 = DAT_00419720, the loaded battle


## The versus battle (sc3_start_battle(-1, -1, 0)): the interrupted game is kept (FUN_001a20d8: its mode and the human's block),
## the player holding the cabinet is the champion, both pick in the select (scene 0x0b, mode 0xd).
func _start_versus() -> void:
	_keep_game()
	if run:                                            # sc3_set_game_mode(0xd) clears both brains' +0x1a10 (FUN_00231368)
		run.adjust = 0
	if player >= 0 and not human_pick.is_empty():      # the incumbent (DAT_004197d4) keeps the fighter it plays
		picks[player] = {"id": int(human_pick.id), "k": int(human_pick.k)}
	elif player >= 0 and mode == MODE_LEGEND and legend_run:   # the Legend run's (+0x2368 / +0x236a)
		picks[player] = {"id": int(legend_run.record.id), "k": int(legend_run.record.k)}
	if player >= 0:
		champion = player
	var c := challenger
	challenger = -1
	if live_bout != null:                              # the window's frame 0x14a: the lock off, FUN_0027c708(0)
		live_bout.challenge_over()
		live_bout.round.stop_all(true)
	_words()                                           # the lock off (FUN_001a8898: DAT_00419d4c = 0), then sc3_start_battle's fade
	_start_battle_music()
	_set_mode(MODE_VERSUS)
	player = champion if champion >= 0 else 1 - c
	launch = {"kind": "select", "mode": MODE_VERSUS, "side": c}
	goto(LOAD)


## A versus match's end (sc3_round_end_decide mode 0xd, FUN_001ad1b8): the winner's record counts the win (FUN_001e59c0), the
## loser's is cleared (FUN_001e5980) and it gets the VERSUS CONTINUE? offer; the winner may enter a VS name (FUN_001a2668).  The
## champion that kept the cabinet resumes the game it was playing (result 5, FUN_001a22e0: the same battle again); else the
## winner is the champion and picks its next game at the mode select (scene 7).  No winner keeps the champion.
func _versus_end(w: int) -> void:
	w = _versus_count(w)
	vs_offer[1 - w] = Count.new()
	if w == champion and not saved.is_empty():
		_resume()
		return
	champion = w
	saved = {}
	_set_mode(MODE_VERSUS)                             # FUN_001ad1b8 puts the mode 0xd back (its FUN_001af708 call runs in 1)
	player = w
	goto(MODE_SELECT)


## sc3_round_end_decide's versus part (mode 0xd, before the result code): the winner's win counted (FUN_001e59c0), the loser's
## record cleared (FUN_001e5980), the winner's VS name entry armed (FUN_001a2668).  No winner: the champion's.  Returns the winner.
func _versus_count(w: int) -> int:
	if w < 0:
		w = champion if champion >= 0 else 0
	var l := 1 - w
	versus[w].add_win(int(picks[l].get("id", 0)))
	versus[l].clear()
	_vs_entry(w, picks[w])
	return w


## A versus match's end under EVENT MODE (sc3_round_end_decide's result code 5 for mode 0xd): the win counted as for result 1,
## then FUN_001ad488's case 5 outside the modes 1 / 0x1a / 0x1b: phase 9, the game over; FUN_001ad1b8 does not run (no
## VERSUS CONTINUE? offer, no champion's mode select).  [C code]
func _event_versus_end(w: int) -> void:
	_versus_count(w)
	_set_phase(PHASE_GAME_OVER)


## FUN_001a22e0: the interrupted game back (its mode, run and pick) and its battle again (FUN_001acce8); a training game with
## the time it had left, 60 s at least, on the same stage (FUN_0019f688) against the same computer; a Legend run its stopped
## battle (DAT_00419720 = DAT_0041a0dc = DAT_00419854) from the state of its start (FUN_003011e8: LegendRun.restore with the
## champion's fighter, the versus pick standing for +0x2368 / +0x236a [L]) with the human's entrance again (FUN_00301c68(0, 1)),
## whose load game/legend_flow.gd runs (`legend_resume`).
func _resume() -> void:
	var sv := saved
	saved = {}
	_set_mode(sv.mode)
	run = sv.run
	human_pick = sv.human_pick
	player = sv.player
	training = sv.get("training")
	training_bout = sv.get("training_bout", {})
	if mode == MODE_STANDARD and run:
		_next_battle_music()
		launch = standard_bout()
	elif mode == MODE_TRAINING and training and not training_bout.is_empty():
		_next_battle_music()
		training.resume()
		launch = training_bout.duplicate()
	elif mode == MODE_LEGEND and sv.get("legend_run") != null:
		legend_run = sv.legend_run
		var vp: Dictionary = picks[player] if player >= 0 and player < picks.size() else {}
		var id := int(vp.get("id", -1))
		legend_run.restore(int(sv.legend_battle), id if LegendTable.known(id) else -1, int(vp.get("k", -1)))
		legend_run.enter[0] = 1
		legend_resume = true
		_next_battle_music()
		launch = {"kind": "legend"}
	else:
		game_over()


## FUN_001a2668: a VS name entry for side `s` (fighter `pick` {id, k}) when its wins place in the VS list.
func _vs_entry(s: int, pick: Dictionary) -> void:
	var vp := rankings.vs_place(versus[s].wins)
	if vp == Rankings.NOT_RANKED or entry and entry.active():
		return
	entry = NameEntry.new()
	entry.arm(NameEntry.MASK_VS, vp, int(pick.get("id", 0)), mode)
	entry_side = s
	entry_record = {"id": int(pick.get("id", 0)), "k": int(pick.get("k", 0)), "wins": versus[s].wins}


## The results scene 0x36 is done (FUN_001a2708: no name entry pending): scene 0x10.
func results_done() -> void:
	if scene == RESULTS:
		goto(PASSWORD)


## Scene 0x10's end: the game is over, the ranking screen (sc3_scene_goto(10, 0x1e)).
func end_game() -> void:
	in_game = false
	player = -1
	_set_mode(MODE_NONE)
	goto(RANKING)


## The remake's pause menu (game/pause_menu.gd) back to the title, on a fresh flow (game/arcade.gd `quit_to_title`): the title
## scene starts at once, faded in from black over FADE_IN, the picture black already in this frame (the menu left it black; the
## fade's share is drawn from its first step only).  Not the game's: the cabinet has no way out of a game in hand.
func start_title() -> void:
	_start(TITLE)
	_scene_sounds(TITLE)
	screen.start(0.0, 0.0, 0.0, ScreenFade.FROM_COLOR, FADE_IN)
	screen.shown = screen.level


## The pads' held bits taken as they are now, so a press made while the game was paused (the pause menu's, the game options')
## is not a new press of the next step.
func hold_pads(held: PackedInt32Array) -> void:
	for s in 2:
		_held[s] = held[s]
