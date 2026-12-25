class_name RoundFlow
extends RefCounted
## The rounds of a bout on the battle phase state machine (docs/06-combat-logic.md 2 / 2.1), after each frame's 2ND tasks
## (Bout.world_step).  Ported from A10: the intro FUN_001aa8d0 (its length 120 / 155 frames, the intro flag DAT_00422090), the
## fight phase FUN_001aae10 for the standard scenes (the round clock sc3_clock_sub FUN_001ea810 at 0x419d88; time up = result
## 4 for both), the round-end decision sc3_round_end_decide FUN_001af948 (the path without the operator / training options:
## K.O., perfect, double K.O., ring out, double ring out, time up, draw; the round wins sc3_add_round_win FUN_001e5d48; the
## winner / loser DAT_00419d1a / 1b), the round-end hold of FUN_001abb68 (phase 3: 90 frames, 120 after a ring out, 180 with
## a winner, longer while a fighter is in a throw), phase 5's length (FUN_001ade30 / FUN_001ad970: 160 frames, 355 with a
## winner) and its end FUN_001ad448 for the standard scene (the match ends at `rounds` wins, else phase 10 loads the next
## round: FighterMotion.round_init, the life reset, the stance; `place` puts the fighters, FightStart docs/06 2.3).  The K.O.
## results come from the fighters' 2ND tasks (HitReact.life_update: 1, the ring-out flag 0x33: 3).  Phase 5 starts the victory
## motions of FUN_001ad970 and takes the button skip FUN_001b0ac0.  The K.O. replay (`KoReplay`, B03 addresses): phase 1's
## frame 1 starts the recording, phase 3's frame 90 stops it, a K.O., perfect or ring out ends phase 3 in phase 4 when there is
## a replay (Standard but the bosses, every versus battle: FUN_001b1c48), which plays it under the freeze DAT_00419838 before
## phase 5 (sc3_phase4_handler 0x1ac380, `ko_replay`).  Training (mode 0x1a, B03
## sc3_phase2_fight / sc3_round_end_decide): the clock's seconds carry into the next round's limit and the game's time left every
## fight frame, its run-out is time up for both whatever their results, a time up both share is the draw 0xc, which ends the match
## without a winner, and the K.O. rounds count in the human's record +0x51c0 / +0x51c2 / +0x51c4; its rounds end without phase 5
## (sc3_phase3_round_end: phase 10, the next round, unless the draw ends the training).  Phase 5's scene (FUN_001ad970,
## `victory`) picks the side, its variant and the victory camera's record (the host's ThrowCamera.victory_start); the match's
## result code DAT_00419d0e is set at the decision (`match_code`).  A game's new battle first loads in phase 0 (`battle_load`,
## BattleLoad) before phase 6.  The phases' frame 0 set or fade the BGM's level (`bgm`, Bgm, the BGM_ constants; docs/05 5.1
## "The battle's BGM") and the sound engine's sliders (`bgm.buses`, SoundBus, the SLIDER_ constants; phase 2 also every frame),
## which step after them each frame.  Not ported [L]: the other modes' endings; slow motion, announcer
## and HUD are presentation.  The BGM of the match's end (FUN_001acca8's fade, phase 8's continue FUN_001ae338, phase 9's
## FUN_001ae640) runs in the flow (`GameFlow._next_battle_music`, `_continue_music`, `_battle_phase`).  Phase 10's restart of the
## stage's track (FUN_001e97e0, the flag of the stage set FUN_001e9738) is not ported, as the arcade never reaches it: the battle
## load clears the flag (FUN_001e97f0 at B03 0x1a874c) and only phase 10's timer 9999 sets a stage again (FUN_001a9250: the
## console modes 8 / 0xe, docs/05 5.1) [C code].

const CLOCK := 0x419d88                   # int[13]: ticks per second, hours, minutes, seconds (0x419d94), ticks, -, elapsed ..
const G_SECONDS := 0x419d94
const G_LIMIT := 0x41a6b4                 # the round time limit in seconds (negative: none)
const LEASH_DEFAULT := 8.0                # 0x41000000: the leash's distance (WorldStep.leash) the match reset sets
const LEASH_RULE := 0x4a                  # battle rule 0x4a on either side: P1's side's value instead
const G_PHASE := 0x419d28
const G_PHASE_TIME := 0x419d2c            # frames in the phase (-1 right after a change)
const G_HOLD := 0x419d30                  # the phase's length where a handler sets one
const G_PAUSED := 0x419d00                # DAT_00419d00 (u16, beside the mode 0x419d02): the clock stops while set
const G_RESULT := 0x419d4a                # the round result (u16): 1 K.O., 2 perfect, 3 ring out, 4 time up, 0xa double K.O.,
const G_RESULT_LOCK := 0x419d4c           # 0xb double ring out, 0xc draw; DAT_00419d4c skips the fight phase
const G_RESULT_COPY := 0x41a6e8
const G_ROUND := 0x41a6c8                 # the round number (1 ..)
const G_KEPT_MID := 0x41a650              # DAT_0041a650 .. 0x41a65f [B03 0x41a050]: the midpoint the later rounds start around
const G_LEGEND_RANK := 0x41a7f0           # DAT_0041a7f0 [B03 0x41a1f0] (u8): the Legend opponent's rank 1 .. 4 (FUN_002ffc80), 0 else
## FUN_00211a70 [B03 0x211588]: the colour code of the computer's aura (FUN_0020c0a0, FighterFx.standing) by that rank.
const AURA_COLOURS := {1: 2, 2: 0x70, 3: 0x48, 4: 0x88}
const RESULT := 0x39d8                    # fighter: its round result
const RESULT_RING_OUT := 3                # ... rung out (the ring-out flag 0x33); Night Terror's is RING_RESULT
const HUD_BIT_RING_OUT := 1               # the ring out's bit of the HUD bits (HitReact.HUD_BITS): a jolting kind-3 chip
const WINS := 0x39c8                      # fighter: rounds won (s16), +0x39d0 the total
const NEEDED := 0x39cc                    # fighter: rounds needed to win the match
const LIFE := 0x3a0c
const LIFE_START := 0x3a10
const LIFE_SCALE := 0x3a00
const BAR := 0x3a18                       # fighter: the displayed life bar (lags the life)
const MODE_NO_CLOCK := 8                  # DAT_00419d1e values FUN_001b13a8 tells apart, none stored by the arcade (docs/03 1):
                                          # 8 a clockless one-round mode (FUN_001a0828), 0xf, 0x12 the console's missions
const MODE_KEEP_LIFE := 0xf
const MODE_MISSION := 0x12
const G_MODE_DATA := 0x41b21c             # the MODE DATA pool's address (docs/03); its record DAT_00419d22
const G_ROUND_SHOWN := 0x419d22          # DAT_00419d22 (s16): the round's copy (the battle set-up FUN_001a8b50 and the next
                                          # round's FUN_001aef60 [B03] copy DAT_0041a6c8); the round call's n, the MODE DATA record
const MISSION_RECORD := 0x334
const MISSION_LIFE_BACK := 0x328          # the record's byte +0xc, indexed from 1
const INTRO := 0x78                       # phase 1's length (DAT_00419d30, FUN_001aa8d0); 0x9b with DAT_00419d1c = 1 .. 2
const INTRO_SPECIAL := 0x9b
const G_SPECIAL := 0x419d1c               # DAT_00419d1c (s8): 1 .. 2 the attract demo's longer intro
const G_HUD := 0x419e18                   # B03 DAT_00419818 (s16): the battle HUD shown (scene 8 FUN_002df9c8) and its life bars fed
const G_WORLD := 0x419d10                 # DAT_00419d10 (s16, read with lh): the world tasks run (`world_start` / `world_stop`)
const WORLD_FEET_AFTER := 2               # the feet task (B03 FUN_001ddc58) runs the feet once its count +0x28 is above this
const WORLD_AGE_MAX := 0x10000            # ... the count stops here
const G_GATE := 0x422090                  # DAT_00422090 [B03 0x421a90], the credit overlay's gate (`gate`, GameFlow.gate)
const GATE_ON_AT := 3                     # ... on at this frame of the phases 1 and 6, ...
const GATE_OFF_TAIL := 5                  # ... off in this many last frames of the intro
const HOLD := 0x5a                        # phase 3: 90 frames, 120 after a ring out, 180 with a winner (FUN_001abb68)
const HOLD_RING_OUT := 0x78
const HOLD_WINNER := 0xb4
const CONTINUE := 8                       # phase 8, the continue, and 9, the game over (GameFlow.PHASE_CONTINUE / PHASE_GAME_OVER; no
const GAME_OVER := 9                      # reference to GameFlow here)
const NEXT_DRAW := 0xa0                   # phase 5 (FUN_001ad970): 160 frames without a winner, 355 with one (445 with
const NEXT_WINNER := 0x163                # DAT_00419d1c set): the victory motions
const NEXT_WINNER_SPECIAL := 0x1bd
const G_WINNER := 0x419d1a                # DAT_00419d1a / 0x419d1b (s8): the round's winner / loser side, -1 none
const G_LOSER := 0x419d1b
const G_NO_HUMAN := 0x419d12              # DAT_00419d12 (s8): 1 with two humans or none (FUN_001af6c8, Bout.set_humans)
const G_NO_HUMAN_START := 0x419d13        # DAT_00419d13 (s8): G_NO_HUMAN as the match reset FUN_001b0e20 copied it (battle_start)
const RUN_CLOCK := 0x517c                 # fighter: the run clock (StandardRun's words: ticks a second, hours, minutes, seconds,
                                          # ticks, overflow, elapsed), the human's ticking in the fight phase (sc3_clock_add)
const CLOCK_ALWAYS := [6, 0xe, 0x1a]      # the fight phase's modes that tick it without the DAT_00419d12 test
const CLOCK_NEVER := [MODE_NO_CLOCK, MODE_MISSION, 0x19]
const ROUND_TIME := 40                    # operator setting ROUND TIME <STANDARD> (docs/04 5: default 40 s)
const MODE_TRAINING := 0x1a
const TIME_CARRY := [0xe, MODE_TRAINING]   # sc3_phase2_fight's modes whose clock carries over the rounds (Training.G_TIME)
const DRAW := 0xc
const RECORD_WINS := 0x51c0               # fighter (s16): the human's training record, its rounds won, drawn and lost
const RECORD_DRAWS := 0x51c2
const RECORD_LOSSES := 0x51c4
const FIGHT_COUNT := 2                    # operator setting FIGHT COUNT (default 2 rounds to win)
# The battle start (docs/03 2.4.1 "The battle start"; B03 sc3_phase6_handler 0x1a9788, sc3_phase7_handler 0x1a9d30).
const F_ENTER := 0x231c                   # fighter: still to enter (1, or -1 once phase 6 / 7 passed it; no reader tells them apart), 0 not
const F_READY := 0x3de4                   # fighter: its files are in (sc3_fighter_ready: 1); the stage intro waits for both
const F_FILES_IN := 0x5360                # fighter: 5 once its files are in (FUN_001e1ed8 needs it)
const FILES_IN := 5
const FILES_WAIT_WEAPON := 7              # ... 7 while the motion pack waits for the weapon file, 1 as the files are asked for
const FILES_ASKED := 1
const F_WEAPON_IN := 0x5354               # fighter: 5 once its weapon file is in
const F_AI_SET := 0x26d8                  # fighter: its brain is set up and its command file asked for (FUN_001aa788), 0 at a reload
const F_SHOWN := 0x2334                   # fighter: FUN_001e1c20's words, the body drawn (+0x2334), the weapon (+0x2338), +0x233c
const F_WEAPON_SHOWN := 0x2338
const F_SHOWN_3 := 0x233c
const STAGE_INTRO := 0x168                # phase 6's length (DAT_00419d30): 360 frames
const STAGE_INTRO_WAIT := 0x14            # phase 6 ends (or skips) only past its frame 20
const ENTRANCES := 0x1e0                  # phase 7's length: 480 frames
const ENTRANCE := 0xf0                    # one fighter's entrance: 240 frames (DAT_0041a284 > 0xef)
const NARRATOR_AT := 0x28                 # phase 6's frame of the narrator's line (FUN_00277318(n, 1) [B03 0x276d60]: voice.afs 24800 + n)
const NARRATOR_GENERIC := 0x16            # one of the eight generic lines, 0x16 + rand(8)
const NARRATOR_OWN := 0x1c                # the computer fighter's own pair, 0x1c + 2 id + rand(2)
const NARRATOR_NO_OWN := [9, 0x13, 0x1e, 0x30]   # Hwang, Inferno, Li Long, Amy: the generic lines (FUN_001b1c38's byte 7 aside)
const NARRATOR_GENERIC_MODES := [0xb, 0xf, 0x16]
const OWN_LINE := 2                       # the byte 7 of the fighter's record +0x234c that gives it its own pair (FUN_001b1c38)
const ENTER_MODES := [1, 3, 0xb, 0xd, 0xf, 0x12, 0x15, 0x16, 0x19]   # phase 6's frame 0: both fighters enter
const MODE_NO_ENTRANCE := 0x13            # neither enters
const MODE_LEGEND := 0x1b                 # the human's flag from the run (FUN_00301c88(0)), the computer's 1, every frame
const G_ENTER_STATE := 0x41a880           # DAT_0041a880 [B03 0x41a280]: 0 the next entrance starts, 1 one runs, 2 none left
const G_ENTER_COUNT := 0x41a884           # its frames
const G_ENTER_NEXT := 0x41a888            # the side the search starts from (FUN_001a9ce0); phase 7's side taking input
# the fighters' input (`takes_input`, status flag 0x1e)
const SCENE_BATTLE := 8                   # DAT_0041a708 [0x41ad08] (MotionVM.G_SCENE): the battle scene ...
const SCENE_NO_INPUT := 0x26              # ... and the one other scene whose fighters take no input
const F_SIDE_KIND := 0x22c6               # fighter: 0 a player's side, 1 the computer's, 2 none (Bout.SIDE_NONE)
const F_OVER_VOID := MotionVM.F_FLAGS + 0x32   # status flag 0x32 (+0x23a2): over a ring-out void triangle (docs/06 5)
const KO_LINE := 0x3a14                   # fighter: its K.O. line (HitReact._kills)
const F_OFFER := 0x39b4                   # fighter: 1 while it is offered a continue (phase 8; its face reads it, FaceCtl)
const F_STATE_TIME := 0x4388              # fighter: its frames since the last start of a special motion (`special_motion`)
const INPUT_RESULTS_OFF := [4, DRAW]      # the round results that take every pad away in phases 2 / 3: time up, the draw
const INPUT_CLEAR_RESULTS := [4, 0xa, 0xb, DRAW]   # ... whose phase 3 empties every fighter's input (`input_clear`)
const RULE_INTRO_INPUT := 0x4f            # battle rule 0x4f (console-only): input in phase 1's last INTRO_INPUT_FRAMES
const INTRO_INPUT_FRAMES := 0x3c
const SCENE_INPUT_AFTER := 2              # phases 0x16 / 0x17 / 0x19: a player's side takes input past this frame
const LOAD_BOSS_MODE := 1                 # the battle load's mode without input against a boss: Standard (GameFlow.MODE_STANDARD;
                                          # no reference to GameFlow here, see JINGLE_ONE_MODE)
const G_STAGE := 0x419c8c                 # DAT_00419c8c: the stage id (FUN_001e9738); below MUSIC_TITLES it has a music title
const MUSIC_TITLES := [0x6000168, 0x6000159, 0x600015a, 0x600015b, 0x600015c, 0x600015d, 0x600015e, 0x600015f, 0x6000160,
	0x6000168, 0x600016a, 0x600016b, 0x6000166, 0x600016c, 0x600016d, 0x600016e, 0x6000169, 0x6000170, 0x6000167, 0x6000161,
	0x6000163, 0x6000164, 0x6000165, 0x6000162, 0x600016f, 0x6000171]    # the table 0x4c26c0 [B03]: text ids by stage id
const MUSIC_TITLE_MISSION := 0x6000172    # NOTHING TO LOSE, mode 0x12's case (FUN_00198f28)
const PAD_START := 0x8000                 # the pad's Start bit FUN_001b0b00 reads (DAT_00398494 + the fighter's port +0x22c2)
const SKIP_PROMPT := 0x60000c8            # PRESS START BUTTON TO SKIP (text 199), centred at (320, 420), blinking with the frame's bit 4
const ROUND_CALL_NONE := 7                # phase 1 (sc3_phase1_round_intro [B03 0x1aa910]) calls no round in the attract's
                                          # bouts (DAT_00419d1c set), with the result lock or in mode 7
const ROUND_CALL_CONSOLE := 0x12          # ... and mode 0x12's own call FUN_001f6538 [B03 0x1f6050] is the console's
const SKIP_PROMPT_Y := 420
const SKIP_PROMPT_Y_FROZEN := 430         # FUN_001b0b00's y while DAT_00419838 is set (the K.O. replay)
# The K.O. replay's phase 4 (B03 sc3_phase4_handler 0x1ac380, docs/06 2 "The K.O. replay").
const REPLAY_HOLD := 0x92784              # DAT_00419730: the phase's length (the replay's own end comes first)
const REPLAY_IDLE := 0x3d                 # DAT_0041a12c: from this many idle frames the replay camera eases out
const REPLAY_EASE := 0.149999991          # DAT_0041a130's step toward its goal
const REPLAY_TEXT := 8                    # "REPLAY" drawn while the phase time has this bit
const REPLAY_TEXT_AT := Vector2(600, 40)  # right-aligned (FUN_00191018), the medium system font, colour 0xffe0e0e0
const REPLAY_TEXT_COLOUR := 0xffe0e0e0
const REPLAY_FACE_FRAMES := 4            # frames 0 .. 3 set both faces up (FUN_001d3210)
const REPLAY_NARRATOR := 0x10             # the replay's narrator lines 0x10 / 0x11 (task 0x1b29c0: FUN_00277318(rand & 1 + 0x10, 1))
const RULE_NO_NARRATOR := 0x5a            # a battle rule that keeps the replay's narrator silent on either side
const REPLAY_VOICE_ENTRY := 1             # the narrator task's second sound: entry 1 of the winner's own bank (FUN_0027d1b0(0, w, 1))
const NO_OWN_SOUND := Vector2i(-1, 0)     # `own_sound` without a request
const KEY_SYSTEM := 0                     # `keyons`: FUN_0027ca38(id, delay), a system sound (SoundSE.system_request)
const KEY_ENTRY := 1                      # ... FUN_00275860(bank 0, sub-bank 4, entry, delay), the system bank's entry itself
const REPLAY_END_SOUND := 0x35            # FUN_0027ce18's system sound after its stops (FUN_0027ca38(0x35, 0))
# Phase 5's result task (FUN_001f6d10 -> FUN_001f8260 -> FUN_001f67f8, BattleText's ResultTask).
const RESULT_VOICE_ENTRY := 0             # with DAT_00419d13 set: entry 0 of the winner's own bank (FUN_0027d1b0(0, w, 0))
const RESULT_DRAWS := [0xa, 0xb, 0xc]     # the result codes of the draw text (FUN_001f8260: DAT_00419d4a 10 .. 12)
const RESULT_NAMED_CODES := [0xe, 0x13, 0x14]   # match codes whose winner (DAT_00419d1a != -1) is named after a draw code too
const MODE_RESULT_SIDES := 0x15           # FUN_001f67f8: YOU WIN / YOU LOSE in this mode even with DAT_00419d13 set
const RESULT_WIN_SOUND := 0x16            # FUN_001f67f8: YOU WIN's system sound
const RESULT_LOSE_SOUND := 0x17           # ... YOU LOSE's
## FUN_001a1fd0, every frame of the replay: two black bands 640 x 30 at the top and the bottom of the 448 lines (layer 2,
## depth -0.4, FUN_00123608)
const REPLAY_BANDS := [Rect2(0, 0, 640, 30), Rect2(0, 418, 640, 30)]
const BUTTON_K := 4                       # the winner's decoded buttons (+0x22ec pressed): K turns the camera to the other side
const IDLE_BUTTONS := 7                   # held +0x22e8 & 7 (A, B, K) or & 8 (G), raw +0x22d8 & 0x3c00 (the directions): not idle
const IDLE_RAW := 0x3c00
const ROUND_FLAGS := [0x33, 0x31, 0x32, 0x34]   # ring out, the water, the K.O. pose, 0x34: off at phase 4 / 5
const RING_RETURN := 0x1c                 # phase 0x1c (FUN_001aa100): Night Terror flies back after a ring out (result 8)
const RING_RESTART := 0x1d                # phase 0x1d (FUN_001ac028): both placed again, the fight goes on after RESTART_HOLD
const RING_RESULT := 8                    # the result word of a rung-out Night Terror (the hit pass 0x1dadc0: id 0x27 and +0x23a3)
const RING_FIGHTER := 0x27                # Night Terror (+0x2320)
const RETURN_DONE := 0x25c4               # fighter: value 0x28 (+0x2574 + 2 x 0x28), 1 once his return ends (pack 0635's script)
const RETURN_NEAR := 6.0                  # he lands 6 m from the centre on his own side, the opponent 5 m on the other
const RETURN_FAR := -5.0
const RESTART_HOLD := 0x32                # phase 0x1d: the fight again at its frame 50
const RESTART_SOUND := 0xe                # ... its system sound at frame 0
const NEXT_ROUND := 10                    # phase 0xa (FUN_001a93d0 [B03 0x1a9410]): one tick between two rounds, then phase 1 at once,
                                          # or the reload of a random fighter behind the curtain (`reload`):
const RELOAD_CLOSED := 0x270e             # ... its time as the curtain has closed: 9998, and the frame after ...
const RELOAD_AT := 9999                   # ... asks for the files, which are in after these times [C capture reload_standard1.json;
const RELOAD_WEAPON := RELOAD_AT + 12     # the disc's: the weapon file's (+0x5354 = 5) and the motion pack's (+0x5360 = 5)]
const RELOAD_IN := RELOAD_AT + 23
const RELOAD_FADE := 0x1e                 # its end's fade when a colour covered the picture instead of the curtain
const SUDDEN_TIME := 10                   # the sudden death's seconds (sc3_timer_reset)
const SUDDEN_MODES := [1, 2, 0xd]         # the modes a draw both sides hold gives one more round (B03 0x1b0530)
const DRAWN_MODES := [3, 0xb, 0xf, 0x19, 0x1a]   # ... and the ones that keep it a drawn match
const RESULT_ONE_SIDED := [1, 2, 4, 0xd, 0x1b]   # FUN_001af8d8: at a match's end the round result ...
const DRAW_KINDS := {0xa: 1, 0xb: 3, 0xc: 4}     # ... of a draw becomes its one-sided kind
const BARE_MODE := 9
const RESTART_ROUND := 2                  # phase 0x1d places as a later round (DAT_0041a6c8 = 2 around FUN_001aef88)
# The match's result code (sc3_round_end_decide FUN_001af948, docs/03 2.4.1 "The result code") and phase 5's scene (FUN_001ad970).
const G_MATCH_CODE := 0x419d0e            # DAT_00419d0e (s8): 0 until a side holds its rounds (FUN_001af820 clears it)
const G_HUMAN_SIDE := 0x419d16            # DAT_00419d16 (s8): the one human side, -1 none (Bout.set_humans)
const G_BATTLE := 0x419d20                # DAT_00419d20 (s16): the run's battle n (Bout.set_run)
const G_FRAMES := 0x399588                # DAT_00399588: the frame counter (Bout.COUNTERS)
const STAGE_FLAGS := [0x33, 0x34, 0x32]     # the stage set-up clears them: ring out, the water, over ring-out ground (StagePush)
const G_CONSOLE_STATE := 0x41a7f8         # DAT_0041a7f8: a console mode's state block (`console_state`), null in the port
const CONSOLE_COUNT := 0xb002             # its count (s16, FUN_003034f8)
const CONSOLE_BYTE := 0xb019              # its state byte (FUN_003046c8; FUN_00304108's jingle pick)
const MATCH_WIN := 3                      # a human's match won (5 after the run's last battle: RUN_BATTLES), 4 lost
const MATCH_LOSS := 4
const MATCH_CLEARED := 5
const MATCH_VERSUS := 1
const RESULT_CODES := [MATCH_WIN, MATCH_LOSS, MATCH_CLEARED]   # phase 5's result task (sc3_phase5_handler)
const VERSUS_MODE := 0xd
const TROPHY_MODES := [1, 3, 0xb, 0xd, 0x12, 0x19, 0x1a, 0x1b]   # FUN_001b1168 [B03]'s FUN_001e5ba8 (the incumbent's record)
const RUN_BATTLES := {1: 9, 2: 9, 4: 9, MODE_LEGEND: 8}   # DAT_0041a6e0 by mode (StandardRun / LegendRun.BATTLES)
const SCENE_HUMAN_MODES := [0xf, MODE_LEGEND]   # phase 5's scene is the human side's (DAT_00419d16), not the winner's
const VARIANT_CODES := [0xd, 0x12, 0x17]  # result codes whose victory script takes the variant 4 (+0x4270)
const VARIANT_LOST := 4                   # the variant of a Legend human who lost (and of VARIANT_CODES)
const VIEW_VICTORY := 10                  # phase 5's director modes: 10 the victory camera (ThrowCamera.victory_start),
const VIEW_DRAW := 0xb                    # 0xb without a winner (ThrowCamera.drift_start)
const BGM_FADE := 0x1e                    # the phases' BGM levels (Bgm.fade(-1, level, frames) at their frame 0): 30 frames ...
const BGM_STAGE_INTRO := 0.559999943      # phase 6: set at once (sc3_phase6_handler)
const BGM_ENTRANCES := 0.426999956        # phase 7
const BGM_INTRO := 0.384999931            # phase 1 in a player's bout without the result lock
const BGM_FIGHT := 0.468999952            # phase 2
const BGM_ROUND_END := 0.300999969        # phase 3, ...
const BGM_ROUND_END_BACK := 0.384999931   # ... at its frame 0x50 set (without the lock) and faded to in 60 frames
const BGM_ROUND_END_AT := 0x50
const BGM_ROUND_END_FADE := 0x3c
const BGM_REPLAY := 0.384999931           # phase 4 without the lock
const BGM_RESULT := 0.426999956           # phase 5 without the lock
const SLIDER_LOOPS := 4                   # the phases' sliders (FUN_00278b90(level, 4, frames) and FUN_001a8eb0(a, b, c) at their
const SLIDER_08 := 0.799999952316284      # frame 0, SoundBus; docs/05 5.1 "The sliders"; the literals 0x3f4ccccc / 0x3f666666): ...
const SLIDER_09 := 0.899999976158142
const SLIDER_STAGE_INTRO := [1.0, 1, 0.0, 0.0, 0.0]                    # ... [slider 4's level and frames, sliders 1 .. 3]:
const SLIDER_ENTRANCES := [SLIDER_08, 20, 1.0, SLIDER_08, SLIDER_08]   # phase 6, 7, ...
const SLIDER_INTRO := [SLIDER_09, 20, 1.0, 1.0, 1.0]                   # ... 1 (with its BGM fade), ...
const SLIDER_FIGHT := [SLIDER_09, 30, 1.0, 1.0, 1.0]                   # ... 2 (then FUN_001a8f18 every frame, fight_levels), ...
const SLIDER_REPLAY := [SLIDER_08, 20, 1.0, 1.0, 1.0]                  # ... 4 and ...
const SLIDER_RESULT := [SLIDER_08, 20, 1.0, SLIDER_08, SLIDER_08]      # ... 5 without the lock
const SLIDER_ROUND_END := SLIDER_08       # phase 3: slider 4 to 0.8 in 30 frames, then all four to 1.0 in 30; at 0x50 4 to 0.8
const SLIDER_ROUND_END_FRAMES := 0x1e
const RULE_FAR := 79                      # fight_levels' slider 1 at 1.5 while this battle rule is on either side
const JINGLE_LEVEL := 0.559999943         # FUN_001b2b20 [B03 0x1b2b60]: phase 5's victory jingle at this level, ...
const JINGLE_WIN := 0x14a                 # ... the jingles (bgm.afs) by the match code (FUN_001ad2c0 [B03 0x1ad300]): a side won,
const JINGLE_LOSE := 0x14c                # ... the one human lost (the codes of JINGLE_WIN with another winner),
const JINGLE_OTHER := 0x14d               # ... the codes 4 / 6 / 0x12 / 0x17 (a human's match lost, ...),
const JINGLE_CLEARED := 0x14b             # ... 5 (a run cleared: the scene never asks for it)
const JINGLE_CODES := [1, 2, 3, 4, 6, 0xb, 0xd, 0xf, 0x10, 0x11, 0x12, 0x15, 0x17]   # FUN_001ad970's codes that start one
const JINGLE_BACK := 0.342999965          # FUN_001b2a88's restart: the last track from 0 to this level (FUN_001a6a80)
const JINGLE_BACK_MODES := [3, 0xf, 0x14, 0x19, 0x1b]   # the modes whose jingle always gives the track back (mode 1: a human lost)
const JINGLE_ONE_MODE := 1                # ... and the Standard mode (GameFlow.MODE_STANDARD) when one human lost (no reference to
                                          # GameFlow here: game_flow.gd -> bgm.gd -> round.gd -> game_flow.gd leaked the scripts at exit)
const JINGLE_WAIT_PHASES := [5, 0x13]     # the jingle's task waits for its end while the phase is one of these

var vm: MotionVM
var m: EeMem
var fighters := PackedInt32Array([MotionVM.P1, MotionVM.P2])
var place := Callable()                   # (round number, kept midpoint Vector2) -> void: both fighters' placement (`_place`)
var on_round := Callable()                # () -> void: the mode's round set-up at the next round (FUN_001b1128: Legend.round_setup)
var trophy := PackedInt32Array([0, 0])    # the HUD's trophy counts by side (the Trophy tasks' +0x104, `trophy_feed`; BoutHud draws them)
var match_over := false
var ending: EndingScene                   # the Standard ending the viewer armed for the run's last battle (`arm_ending`), else null
var demo: EnbuDemo                        # game mode 10's demonstration (phase 0x14) the host armed, else null
var step_fighters := Callable()             # the host's one fighter step (Bout._step_fighters), for the ending's frame 1
var ending_over := false                  # the ending ran to its end (the flow goes to the staff roll)
var skip_pressed := false                 # a button pressed this frame (the viewer's / Bout's pads): FUN_001b0ac0's skip
const SKIP_AFTER := 10
var winner := -1                          # the side that won the match, -1 none yet
var start_held := [false, false]          # per side, Start held this frame (Bout.step from the pads): FUN_001b0b00's skip
var legend_enter := 1                     # FUN_00301c88(0), DAT_00540cdc: the Legend human enters (the run's first battle, LegendRun)
var world_age := WORLD_AGE_MAX            # the feet task's count +0x28: 0 from `world_start` (a bare bout's world runs at once)
var narrator := -1                        # the narrator's line this frame (voice.afs 24800 + n), -1 none: the host plays it
var narrator_busy := Callable()           # () -> bool: the narrator's channel still plays its line (FUN_00277f50(1); the host's)
var replay_task := false                  # phase 4: the narrator task (FUN_001b29f0) waits for its line to end
var own_sound := NO_OWN_SOUND             # this frame's key-on of a fighter's own bank (FUN_0027d1b0): (slot, entry), slot -1 none
var keyons: Array[Vector3i] = []          # this frame's key-ons on the system bank, in order: (KEY_SYSTEM id | KEY_ENTRY entry,
                                          # delay in frames); the battle load's 0x1c, the K.O. replay end's 0x35, the results' sounds
var load: BattleLoad                      # the battle load while it runs (`battle_load`), else null
var load_vs: VsTexts                      # the VS texts of this frame's load step (also the step that ends the load), else null
var own_kh11 := {}                        # fighter -> its own KH11 table while the battle load's VS set-up runs the common one
                                          # (BattleLoad._vs_setup; FUN_001e1ed8 brings it back: `restart_fighter`)
var on_eyelids := Callable()              # (fighter) -> void: FUN_001d4168(f, 0), the eyelids shut (FaceCtl.blink_mode(f, 0))
var music_title := 0                      # phase 6: the text id of the music title drawn this frame, 0 none
var skip_prompt := false                  # phase 6 / 7: PRESS START BUTTON TO SKIP drawn this frame
var entering := 0                         # phase 7: the fighter whose entrance camera starts this frame (director mode 2), 0 none
var rand_int: Callable                    # (n) -> int: FUN_00154740 (libc rand) % n, the narrators' draws (A10 0x1a9a24 /
                                          # 0x1a9a48, 0x1b29c8) on the bout's generator
var replay: KoReplay                      # the K.O. replay's ring and playback
var replay_target := 0                    # phase 4: DAT_0041a128, the side the replay camera follows (K swaps it)
var replay_idle := 0                      # DAT_0041a12c: frames without the winner's buttons or directions
var replay_weight := 0.0                  # DAT_0041a130: the replay camera's (view 5) weight, the GameCamera's 1 - it
var replay_text := false                  # phase 4: "REPLAY" drawn this frame
var ring_fighter := 0                     # phase 0x1c: the returning fighter (the host's camera turns about him)
var replay_eye := Vector3.ZERO            # the camera's eye (the host's): the replay hides a fighter too close to it
var bgm: Bgm                              # the background music's level and track (FUN_0027dba0 & co.)
var ai: Ai = null                         # the computer players (Bout.enable_ai): their fight start and event tick
var screen: ScreenFade                    # the game's screen fades (GameFlow.screen) in a bout of the arcade, else null
var xfade := CrossFade.new()              # the picture cross-fade X-Fade (GameFlow.xfade in a bout of the arcade): the bout steps it
var jingle_task := -1                     # phase 5's victory jingle task (FUN_001b2b20): -1 none, else its flag +0x50 (1: the track
                                          # comes back at its end)
var legend_stats: Array = []               # a Legend bout's stats: [the human's, the computer's] (Bout.legend)
var skills: SkillDisplay = null            # DispSkEx, a Legend bout's names of the skills that acted (Bout.world_step steps it)
var entrance_skills: LegendResult.Skills = null   # DispSkil, a Legend bout's panel of the entering fighter's skills
var text: BattleText                      # the battle's big texts (the round call, K.O., the results) and their sounds
var victory_view := 0                     # phase 5: the director's mode its frame 0 set (VIEW_VICTORY / VIEW_DRAW), 0 none: the host's
var victory_fighter := 0                  # VIEW_VICTORY's fighter and camera record (FUN_00220778(fighter, 10, 0, id, 0))
var victory_record := 0
var on_face := Callable()                 # (fighter) -> void: FUN_001d40b8(f, 0, 0, 1), its expression back to its state's
var on_face_setup := Callable()           # (fighter) -> void: FUN_001d3210, the face control set up again (FaceCtl.setup)
var on_effects_clear := Callable()        # (fighter, 0 the shared groups) -> void: FUN_00210690, the side's effect tasks killed
var on_standing := Callable()             # (fighter) -> void: FUN_00211a70 [B03 0x211588], the side's FighterFx.standing
var on_voices_clear := Callable()         # (fighter) -> void: FUN_00278a68 [B03 0x2784b0], the side's voice sequences cleared
var on_stage_setup := Callable()          # () -> void: FUN_0016f538, the breakable walls back (the host's StageWalls.reset(-1))
var on_loops := Callable()                # () -> void: FUN_0027c690 keys the stage's loop voices on (the host's players, `loops_start`)
var on_reload := Callable()               # (sides: Array of bool) -> void: phase 0xa's new files (`reload`): the host picks a random
                                          # fighter for each marked side and puts his pack and weapon on the side's fighter;
                                          # without it (a bare Bout, a captured memory) the round goes on at once
var on_shadows := Callable()              # () -> void: ShadowRS (sc3_shadowrs_task_create): both sides' shadow volumes built anew
var on_result_task := Callable()          # () -> Object: phase 5's result task in the Legend mode (`_start_result_task`), the host's: an
                                          # object with done() and end(), which the host steps
var result_task: Object                   # DAT_005231bc: the running one, else null
var on_match_end := Callable()            # () -> bool: phase 5's end with the match decided (`next_round`): the arcade's flow may keep
                                          # the bout on in phase 8 or 9 (GameFlow.bout_done over a bout on screen), then true
var circled := 0                          # phase 8: the loser its frame 0 set the director's mode 6 on, 0 none (the host's camera)
var watched := 0                          # a challenger's window: the player its frame 0 set the director's mode 8 on, 0 none
var left := false                         # the scene's task is gone (`leave`): no phase runs under the next scene's dim
var on_system_sounds := Callable()        # () -> void: FUN_0027c860's stops, the voice group 0x1e and the narrator's stream
var on_all_sounds := Callable()           # (streams: bool) -> void: FUN_0027c708's stops (`stop_all`)
var on_side_sounds := Callable()          # (fighter) -> void: FUN_0027c7e0(side, 2, 0), the side's sounds, voices and lips stopped
var reloading := [false, false]           # the sides whose files phase 0xa loads (its state word DAT_00422d6c is 0 while one does)
var own_curtain: Curtain = null           # phase 0xa's curtain outside the arcade (`curtain`)
var on_script_reset := Callable()         # () -> void: sc3_mscript_reset [B03 0x1b70e0]'s FUN_002043f0 x 4 (EffectLights.reset_dims)
var letterbox := false                    # phase 4: REPLAY_BANDS drawn this frame (FUN_001a1fd0)


## reset false: over a loaded state (its clock, phase and round as they are).
func _init(machine: MotionVM, seconds := ROUND_TIME, rounds := FIGHT_COUNT, reset := true) -> void:
	vm = machine
	m = machine.m
	replay = KoReplay.new(machine)
	replay.on_reset = fighter_reset
	bgm = Bgm.new(machine)
	text = BattleText.new(machine, fighters)
	rand_int = func(n: int) -> int: return machine.rng.rand() % n
	if not reset:
		return
	leash_reset()
	m.w32(MotionVM.g(G_LIMIT), seconds)
	m.w32(MotionVM.g(G_ROUND), 1)
	m.w16(MotionVM.g(G_ROUND_SHOWN), 1)
	for f in fighters:
		m.w32(f + NEEDED, rounds)
	timer_reset()
	set_phase(2)
	skip_intro()


## sc3_battle_set_phase (FUN_001a8d60 [B03 0x1a8da0]): the phase and its frame counter at -1, the freeze DAT_00419838 off, and
## its cross-fades (FUN_0014e368(30), CrossFade): phase 1 without the curtain (FUN_001f1068() == 0), phase 2 in a bout of the
## attract (the kind DAT_0041971c not 0), the phases 4, 5, 8 and 0x1d (0x13 too, a console path; 4 and 0x1f also turn the frame
## pacing DAT_00398f57 off, which the fixed step has no use for).  Phase 9 ends both sides' offers (FUN_001ae370).  Its other
## cases (10 FUN_0019e560, 0x17 FUN_001a6860) have no reader in the port's phases.  [C code; the cross-fades' frames C capture
## xfade_attract1.json: phase 1 frame 0, phase 2 and phase 5 of the attract's bouts]
func set_phase(p: int) -> void:
	m.w32(MotionVM.g(G_PHASE), p)
	m.w32(MotionVM.g(G_PHASE_TIME), -1)
	if m.has(MotionVM.g(MotionVM.G_FREEZE), 4):
		m.w32(MotionVM.g(MotionVM.G_FREEZE), 0)
	match p:
		1:
			if not curtained():
				xfade.start()
		2:
			if m.has(MotionVM.g(G_SPECIAL), 1) and vm.gs8(G_SPECIAL) != 0:
				xfade.start()
		4, 5, CONTINUE, 0x13, RING_RESTART, 0x1f:
			xfade.start()
		GAME_OVER:
			for f in fighters:
				m.w32(f + F_OFFER, 0)
		NEXT_ROUND:
			gate(false)


## FUN_0019e510 / FUN_0019e520 [B03 0x19e550 / 0x19e560]: the credit overlay's gate, which GameFlow.gate reads.  Off, the overlay
## draws no lines and keeps the starts pressed meanwhile: from the load's phase 2 (BattleLoad) to the frame 3 of phase 6 or 1, in
## the intro's last 5 frames up to the fight's first, and in phase 0xa.  [C code; C capture credit_gate1.json]
func gate(on: bool) -> void:
	var a := MotionVM.g(G_GATE)
	if not m.has(a, 4):
		m.alloc(a, 4)
	m.w32(a, int(on))


## The freeze DAT_00419838 (phase 4): the fighters' tasks only copy their matrices, the world task stops.
func frozen() -> bool:
	return m.has(MotionVM.g(MotionVM.G_FREEZE), 4) and vm.gs32(MotionVM.G_FREEZE) != 0


func phase() -> int:
	return vm.gs32(G_PHASE)


## sc3_fighter_task_1st's status flag 0x1e (B03 0x1d7504 .. 0x1d7788): fighter `f` takes input this frame (MotionVM.pad_frame:
## else its pad is cleared and no history entry pushed).  In the battle scene (DAT_0041a708 = 8), by the memory profile
## DAT_00419d02: in profile 1 by the phase:
##   1 (the intro): battle rule 0x4f on its side (console-only) in the phase's last INTRO_INPUT_FRAMES;
##   2 / 3 (the fight, the round-end hold): no round result of its own (+0x39d8), not over a ring-out void (flag 0x32) and its
##     life not below its K.O. line (+0x3a14), unless the round's result is time up or the draw (INPUT_RESULTS_OFF): after a K.O.
##     or a ring out the winner keeps its pad to the end of phase 3;
##   5 (the victory): the winner's side (DAT_00419d1a) where a player plays it (+0x22c6 = 0);
##   7 (the entrances): the side entering (FUN_001a9c88 [B03 0x1a9cc8]: DAT_0041a888);
##   0x16 / 0x17 / 0x19 (the a3 scenes): a player's side past the phase's frame 2;
##   no other phase;
## in profile 2 (the battle load) once both fighters are in (sc3_fighter_ready(f, 1), `ready`): in Standard unless a boss fights
## (FUN_0022c5e8 [B03 0x22c100], KoReplay.BOSSES), in mode 0x14 while DAT_00419d24 is 1, in every other mode; nothing under the result lock
## DAT_00419d4c.  Every other scene but 0x26 takes input.  Left out: phases 2 / 3 take a player's input away under the pause
## controller's state 4 with DAT_004550e8 [B03] set, and an inactive fighter still pushes a history entry in that state; the state
## is 4 only in mode 0x10, which the arcade never stores (docs/03 2.4).  [C code; the captures' flag 0x1e equal on every frame of
## the phases 0 .. 3 and 5 (tests/test_ai.gd `_input_capture`); phase 7 consistent, the phase-5 player, the a3 scenes, rule 0x4f,
## mode 0x14 and the other scenes from the code only; docs/07 6.6]
func takes_input(f: int, ready: Callable) -> bool:
	var scene := vm.gs32(MotionVM.G_SCENE)
	if scene != SCENE_BATTLE:
		return scene != SCENE_NO_INPUT
	var on := false
	match vm.gs16(MotionVM.G_MODE):
		BattleLoad.PROFILE_RUN:
			var side := m.s8(f + MotionVM.F_SLOT)
			match phase():
				1:
					on = BattleRules.on(vm, side, RULE_INTRO_INPUT) \
							and vm.gs32(G_PHASE_TIME) >= vm.gs32(G_HOLD) - INTRO_INPUT_FRAMES
				2, 3:
					on = m.s32(f + RESULT) == 0 and m.u8(f + F_OVER_VOID) == 0 and not m.f32(f + LIFE) < m.f32(f + KO_LINE) \
							and not vm.gs16(G_RESULT) in INPUT_RESULTS_OFF
				5:
					on = vm.gs8(G_WINNER) == side and m.u8(f + F_SIDE_KIND) == 0
				7:
					on = vm.gs32(G_ENTER_NEXT) == side
				0x16, 0x17, 0x19:
					on = m.u8(f + F_SIDE_KIND) == 0 and vm.gs32(G_PHASE_TIME) > SCENE_INPUT_AFTER
		BattleLoad.PROFILE_LOAD:
			if ready.call(fighters[0]) and ready.call(fighters[1]):
				match vm.gs16(HitReact.G_MODE_ID):
					LOAD_BOSS_MODE:
						on = not (m.s16(fighters[0] + MotionVM.F_ID) in KoReplay.BOSSES
								or m.s16(fighters[1] + MotionVM.F_ID) in KoReplay.BOSSES)
					BattleLoad.TEXT_MODE_IF:
						on = vm.gs32(BattleLoad.G_TEXT_IF) == 1
					_:
						on = true
	return on and vm.gs32(G_RESULT_LOCK) == 0


func seconds() -> int:
	return vm.gs32(G_SECONDS)


## sc3_timer_reset (FUN_001b0c80) with the default limit: the clock at the limit's seconds, the sudden death's at SUDDEN_TIME.
func timer_reset() -> void:
	var c := MotionVM.g(CLOCK)
	m.w32(c, 0x3c)
	for k in range(1, 13):
		m.w32(c + 4 * k, 0)
	var s := SUDDEN_TIME if vm.gs32(BattleText.G_SUDDEN) != 0 else vm.gs32(G_LIMIT)
	m.w32(c + 0x24, s)                          # DAT_00419dac: the loaded value
	m.w32(MotionVM.g(G_SECONDS), s)


## FUN_0027ca38(id, delay)'s own gate: nothing for an id from SoundSE.SYSTEM_IDS or while the result lock DAT_00419d4c is set;
## else the key-on (KEY_SYSTEM, id, delay) joins `keyons`, which the host plays from the system bank (SoundSE.system_request)
## after the frame, `delay` frames later (FUN_00275860: a key-on task asleep for `delay` frames, +0x25 = 5;
## the frame it wakes in: L).  The sound engine's gate FUN_002780f0 is the host's (SoundSE.allowed, on every key-on).  Not
## ported: in phase 8 (the continue) a system sound with the BGM's stream busy stops the streams 0 and 1 first (FUN_00277250,
## FUN_002775a0); the port's continue runs outside the bout (GameFlow).  [C code]
func key_system(id: int, delay := 0) -> void:
	if id >= 0 and id < SoundSE.SYSTEM_IDS and vm.gs32(G_RESULT_LOCK) == 0:
		keyons.append(Vector3i(KEY_SYSTEM, id, delay))


## FUN_0027ce18 [B03 0x27c860] at a phase's end or start: the voice group 0x1e (the system bank, the fighters' own) and the voice
## stream stopped (FUN_002775f8: the stream DAT_005294c0 [B03 0x528ec0] when above 0, never the BGM's stream 0) and the system
## sound 0x35 (REPLAY_END_SOUND, a dummy of 56 samples) keyed on behind them.
func stop_system() -> void:
	if on_system_sounds.is_valid():
		on_system_sounds.call()
	key_system(REPLAY_END_SOUND)


## FUN_0027ccc0(!streams) [B03 0x27c708]: every voice group of the bout, the stage's loops with them, and every key-on still
## asleep, this frame's too; with `streams` (the argument 0) both sides' streamed lines and voice sequences as well.
func stop_all(streams: bool) -> void:
	if on_all_sounds.is_valid():
		on_all_sounds.call(streams)
	keyons.clear()


## FUN_0027cd98(k, 2, 0) [B03 0x27c7e0] for both sides: each one's voice groups, stream, voice sequence and lip sync (the host's), and
## every key-on still asleep, this frame's system sounds with them.
func stop_sides() -> void:
	for f in fighters:
		if on_side_sounds.is_valid():
			on_side_sounds.call(f)
	keyons.clear()


## The system sounds this frame keys on (KEY_SYSTEM ids of `keyons`), in order.
func system_ids() -> Array:
	var out := []
	for k in keyons:
		if k.x == KEY_SYSTEM:
			out.append(k.y)
	return out


## One frame of the phase machine (sc3_battle_phase_dispatch FUN_001a9110), the head of the next tick (Bout.scene_update, after
## this tick's tasks); while a battle loads, the load
## step first (BattleLoad: phase 0 until the load's end sets phase 6, whose frame 0 then runs in the same frame).
func step() -> void:
	narrator = -1
	own_sound = NO_OWN_SOUND
	keyons.clear()
	music_title = 0
	skip_prompt = false
	entering = 0
	replay_text = false
	letterbox = false
	load_vs = load.vs if load != null else null
	if own_curtain != null:                             # the curtain's task runs before the battle's (the arcade's: GameFlow)
		own_curtain.step(vm.gs32(MotionVM.G_SCENE))
	if not left:
		if load != null and load.step():
			load = null
		while _phase_frame():
			pass
		_replay_task()
		_jingle_step()
	text.step()                                         # the texts' tasks, children of the battle task [L: after the replay's]
	if entrance_skills != null:
		entrance_skills.step()
	_text_sounds()
	xfade.step()                                        # the X-Fade tasks (priority 20000): after the battle task's phase [C capture]
	xfade.frame_end()
	bgm.step()                                          # sc3_sound_frame's FUN_00276850, after the scene's tasks [L]


## One pass of the dispatcher's loop: the phase's time counted, its handler run.  True when the handler asks for another pass
## in the same frame (returns 1): phase 10's, whose phase 1 so runs its frame 0 at once.
func _phase_frame() -> bool:
	m.w32(MotionVM.g(G_PHASE_TIME), vm.gs32(G_PHASE_TIME) + 1)
	match phase():
		NEXT_ROUND:
			return reload()
		6:
			stage_intro()
		7:
			entrances()
		1:
			intro()
		2:
			fight()
		3:
			round_end()
		4:
			ko_replay()
		5:
			next_round()
		CONTINUE:                                        # GAME_OVER moves nothing of the bout (its fade is GameFlow's)
			continue_stand()
		RING_RETURN:
			ring_return()
		RING_RESTART:
			ring_restart()
		EndingScene.PHASE:
			ending_step()
		EnbuDemo.PHASE:
			demo_step()
	return false


## The curtain phase 0xa closes: the game's (ScreenFade.curtain) in the arcade, else one of the round's own on the bout's
## generators, made at the first reload (the host draws it and plays its lines).
func curtain() -> Curtain:
	if _the_curtain() == null:
		own_curtain = Curtain.new(vm.rng)
	return _the_curtain()


## The curtain there is (`curtain` makes one), null for none.
func _the_curtain() -> Curtain:
	return screen.curtain if screen != null and screen.curtain != null else own_curtain


## FUN_001f1068 [B03]: a curtain covers the picture or moves over it.
func curtained() -> bool:
	return _the_curtain() != null and _the_curtain().state() != Curtain.State.NONE


## Whether side `k` gets new files before the next round (FUN_001e88c0 [B03]): the random-fighter id 0x25 (its other cases, the
## id 0x18 and the console's modes 6, 0xf, 0x12 and 0x14, have no file or no way in here), with a host that can load them.
func needs_reload(k: int) -> bool:
	return on_reload.is_valid() and Roster.is_random(m.s16(fighters[k] + MotionVM.F_ID))


## Phase 0xa (FUN_001a9410 [B03], docs/05 3.3 "Phase 0xa"), true once the next phase runs in the same frame.  Frame 0 without a
## fighter to load for goes on to phase 1 at once (the curtain's word -1); else the curtain starts closing (its word 0, NOW LOADING
## armed) unless a colour already covers the picture.  Once it is closed (or that colour full) the world stops, both fighters'
## motion channels, effects and sounds end, both are reset and the time jumps to RELOAD_CLOSED; the frame after, the sides'
## new files are asked for (`on_reload`; FUN_001a9290) and both results cleared; with both fighters ready (sc3_fighter_ready)
## the word 1 opens the curtain and phase 1 begins behind it.  The game's loads take RELOAD_WEAPON / RELOAD_IN; the port's host
## puts the files on at once, the words that hold the fighter back (+0x5354, +0x5360, the AI's +0x3de4 / +0x26d8) follow the
## game's times (`_loader`; the command file's: Ai.load_missing / file_in in phase 1).  The next phase 7 (the continue's) is
## GameFlow's here; the branches for 0x13 and 0x14 are dead code (docs/05 3.3 "Phase 0xa").  [C code + capture reload_standard1.json, tests/test_round_reload.gd]
func reload() -> bool:
	var t := vm.gs32(G_PHASE_TIME)
	if t == 0:
		reloading = [needs_reload(0), needs_reload(1)]
		if not reloading[0] and not reloading[1]:
			if _the_curtain() != null:
				_the_curtain().word = Curtain.CLOSED_WORD
			gate(true)
			set_phase(1)
			return true
		if _share() <= 0.0:
			curtain().copy_armed = true                   # FUN_001a6860
			curtain().start(0)
	elif t == RELOAD_AT:
		on_reload.call(reloading)
		for k in 2:
			if reloading[k]:                              # FUN_001e27c8, then the loader's state 1
				m.w32(fighters[k] + F_WEAPON_IN, FILES_ASKED)
				m.w32(fighters[k] + F_FILES_IN, FILES_WAIT_WEAPON)
				m.w32(fighters[k] + F_READY, 0)
				m.w32(fighters[k] + F_AI_SET, 0)
			m.w32(fighters[k] + RESULT, 0)
	if t < RELOAD_AT and (_share() >= 1.0 or curtain().state() == Curtain.State.CLOSED):
		_restart_shadows()
		world_stop()
		for f in fighters:                                # FUN_001b6d28
			for c in 2:
				vm.reset_channel(MotionVM.ch(f, c))
		_clear_effects()
		stop_sides()
		for f in fighters:                                # FUN_001d68f0 (the frame counters fighter_reset also zeroes: phase 1 does)
			fighter_reset(f)
		m.w32(MotionVM.g(G_PHASE_TIME), RELOAD_CLOSED)
	if t > RELOAD_AT and vm.ready.call(fighters[0]) and vm.ready.call(fighters[1]):
		reloading = [false, false]
		if _share() > 0.0:
			screen.start(ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.KEEP, ScreenFade.FROM_COLOR, RELOAD_FADE)
		else:
			curtain().word = 1
		gate(true)
		set_phase(1)
		return true
	_loader(t)
	return false


## The colour's share over the picture (DAT_0041a74c), 0 outside the arcade.
func _share() -> float:
	return screen.level if screen != null else 0.0


## The loads' tasks of phase 0xa after the battle's (sc3_player_load_task_update [B03 0x1e28e0], the weapon's): each side's files
## in at the captured times, then its state 3's stance (FUN_001e1ed0(f, 0)) and draw words (FUN_001e1c20(f, 1)).
func _loader(t: int) -> void:
	for k in 2:
		if not reloading[k]:
			continue
		var f := fighters[k]
		if t == RELOAD_WEAPON:
			m.w32(f + F_WEAPON_IN, FILES_IN)
		elif t == RELOAD_IN:
			m.w32(f + F_FILES_IN, FILES_IN)
			stance(f)
			show(f, true)
			_restart_shadows()


## FUN_001fcac0 and sc3_shadowrs_task_create [B03]: ShadowRS ends the volumes of both sides and builds them again on the fighters
## as they stand, ChkLand's floors from the start: as the curtain has closed, and with each side's new files in (the loader's state
## 3), so the side that keeps its fighter starts the round on new floors too.  [C code]
func _restart_shadows() -> void:
	if on_shadows.is_valid():
		on_shadows.call()


## The round's links out, cut when its bout is freed (Bout.dispose): the host's callbacks, the battle load (it holds the round),
## the big texts' tasks (they link both ways).  Here, not in Bout: bout.gd naming BattleText (round.text) made Godot keep the
## scripts of the bout's cycle at exit (12 instances leaked by a script that loads Bout first).
func release() -> void:
	on_round = Callable()
	on_face = Callable()
	on_face_setup = Callable()
	on_effects_clear = Callable()
	on_standing = Callable()
	on_voices_clear = Callable()
	on_script_reset = Callable()
	on_reload = Callable()
	on_shadows = Callable()
	on_side_sounds = Callable()
	on_all_sounds = Callable()
	on_system_sounds = Callable()
	on_match_end = Callable()
	on_result_task = Callable()
	result_task = null
	skills = null
	entrance_skills = null
	on_eyelids = Callable()
	step_fighters = Callable()
	load = null
	ending = null                                       # the scene holds the round
	demo = null
	narrator_busy = Callable()
	replay.host_sink = Callable()
	replay.on_reset = Callable()
	text.clear()
	xfade.bound = false


## FUN_0027c690 [B03 0x27c0d8] (the battle load's end, the demonstration's frame 0): the stage's loop voices keyed on from their
## start (the host's, `on_loops`) and the bus 11 ramped from 0 to its word over 0x78 frames (SoundBus.loops_start).  Before it
## the voices are off: none plays through the load (docs/05 5.1 "The buses and sliders").  [C code]
func loops_start() -> void:
	if on_loops.is_valid():
		on_loops.call()
	bgm.buses.loops_start()


## The game's BGM `g` (GameFlow.bgm) for this bout's: it reads this bout's memory and the bout steps it.
func use_bgm(g: Bgm) -> void:
	bgm = g
	g.bind(vm)


## The game's cross-fade `x` (GameFlow.xfade) for this bout's: the bout steps it while it runs (`release` gives it back).
func use_xfade(x: CrossFade) -> void:
	xfade = x
	x.bound = true


## A phase's sliders (FUN_00278b90(level, 4, frames) and FUN_001a8eb0(a, b, c)): `s` = [level, frames, a, b, c]; nothing under
## the result lock.
func _sliders(s: Array) -> void:
	var lk := bgm.locked()
	bgm.buses.set_slider(float(s[0]), SLIDER_LOOPS, int(s[1]), lk)
	bgm.buses.set123(float(s[2]), float(s[3]), float(s[4]), lk)


## FUN_001aa910's condition for the HUD: a player's battle (kind DAT_00419d1c 0) without the result lock DAT_00419d4c.
func hud_allowed() -> bool:
	return vm.gs8(G_SPECIAL) == 0 and vm.gs32(G_RESULT_LOCK) == 0


## A bare bout (the viewer's, the tests', the attract's [L]) starts round 1 in phase 2: the stage intro, the entrances and the
## round's intro before it (phases 6, 7 and 1, `06` 2) run only after `battle_start` (a game's bout).  The HUD flag of the
## skipped intro's frame 0 is set here instead, and again once the bout's battle kind is known (Bout.set_mode).
func skip_intro() -> void:
	m.w16(MotionVM.g(G_HUD), 1 if hud_allowed() else 0)


## The battle load of a game's new battle (docs/03 2.4.1 "The battle load"; FUN_001a8b10(2) from the scene's set-up and the next
## battle FUN_001acca8): phase 0 in the memory profile 2 until the load's end goes to phase 6 (`battle_start`).  A continue's
## reload (phase 0xa) has none.
func battle_load() -> void:
	load = BattleLoad.new(self)


## The battle load runs (the host shows its loading screen).
func loading() -> bool:
	return load != null


## The battle start of a game's bout (docs/03 2.4.1 "The battle start"): phase 6, the stage intro, then phase 7's entrances and
## phase 1's round intro, whose frame 0 sets round 1 up (FUN_001aef60(1)).  After a continue (`continuing`: the side that
## continued) the reload goes to phase 7 at once (phase 0xa -> 7) with only that side to enter.  It stands for the match reset
## FUN_001b0e20 [B03 0x1b0e60] too, as far as its copy DAT_00419d13 = DAT_00419d12 (`G_NO_HUMAN_START`, right after the sides
## FUN_001af6c8: after `Bout.set_humans`) goes, which keeps the battle's start through the sides' later changes (the versus
## match end's FUN_001ad1b8); the reset's other parts are `Bout.match_setup` and the round set-up.  [C code; that a continue's
## reload copies it as well: L]
func battle_start(continuing := -1) -> void:
	m.w8(MotionVM.g(G_NO_HUMAN_START), vm.gs8(G_NO_HUMAN))
	if continuing < 0:
		set_phase(6)
		return
	for k in 2:
		m.w32(fighters[k] + F_ENTER, 1 if k == continuing else 0)
	set_phase(7)


## FUN_001e1c20(fighter, on, weapon, -1) in a bout: the body (+0x2334) and +0x233c drawn or not, the weapon (+0x2338) = `weapon`,
## -1 taking `on` (the a3 command 4008's third argument: 0xa0's side 1 keeps its weapon drawn when its body goes; the select's
## case is SelectPreview).
func show(f: int, on: bool, weapon := -1) -> void:
	draw_words(m, f, on, weapon)
	vm.glare_switch[f] = WeaponGlare.immediate_on(vm, f)     # and its GlareMan switch, at once


## FUN_001e1c20's three words alone (a camera director without a round behind it).
static func draw_words(mem: EeMem, f: int, on: bool, weapon := -1) -> void:
	mem.w32(f + F_SHOWN, int(on))
	mem.w32(f + F_WEAPON_SHOWN, int(on) if weapon == -1 else weapon)
	mem.w32(f + F_SHOWN_3, int(on))


## The fighter's model tasks' (FUN_001e1878, priorities 550 .. 601, every frame after the cameras) third draw word in a battle
## scene: 1 while the model is there and the memory profile is 0, 1 or 5 on (not a battle's load), whatever FUN_001e1c20 left.
## The shadow pass reads it (which channel's colour, ShadowVolumes.colour).  Regression: the port kept FUN_001e1c20's 0 on a
## hidden fighter (the loser of the victory scene, one at the K.O. replay's camera), and the other's shadow took a wrong tone.
static func model_word(mem: EeMem, f: int, profile: int) -> void:
	mem.w32(f + F_SHOWN_3, int(mem.s32(f + BattleLoad.F_LOADED) != 0 and (profile < 2 or profile >= 5)))


## FUN_001e6058 / FUN_001e60b8 [A10 FUN_001e6540 / FUN_001e65a0]: FUN_001e38a0 (the frame counters +0x4384 / +0x4388 and the
## fighter's reset FUN_001d68f0, FighterMotion.round_init), the variant +0x4270 for 0x1000 (FUN_001e6540's second argument),
## motion `id` on channel 0 and channel 1 stopped.  0x1000 is the entrance (phase 7) and the winner's victory (phase 5), 0x2000
## the loser's: one script tells them apart by the battle phase.
func special_motion(f: int, id: int, variant := 0) -> void:
	fighter_reset(f)
	if id == 0x1000:
		m.w32(f + 0x4270, variant)
	vm.motion_start(0.0, f, 0, id, -1, -1, 0, 1)
	vm.reset_channel(MotionVM.ch(f, 1))


## sc3_phase6_handler: the stage intro.  Frame 0 runs the match reset (`match_reset`), hides both fighters (FUN_001e1c20(f, 0))
## and the HUD and starts the director's mode 1 (the a4 camera track, the host's); frame 1 turns the first flag still at 1 to -1; frame 3 the intro flag; frame 40 the
## narrator; every frame the stage's music title.  Past frame 20, with both fighters ready and no stop, a human side's Start skips
## to twice the length; at the length (360) phase 7 and `stop_system`.  Not ported [L]: the shadow and fade globals, the camera
## views' set-up FUN_00223ca0 and the per-fighter set-up FUN_001aa788 of frame 4 (FUN_00236bf0).
func stage_intro() -> void:
	var t := vm.gs32(G_PHASE_TIME)
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode in ENTER_MODES:
		if t == 0:
			for f in fighters:
				m.w32(f + F_ENTER, 1)
	elif mode == MODE_NO_ENTRANCE:
		if t == 0:
			for f in fighters:
				m.w32(f + F_ENTER, 0)
	elif mode == MODE_LEGEND:
		var h := vm.gs32(MotionVM.G_HUMAN)
		var c := vm.gs32(MotionVM.G_COMPUTER)
		if h != 0 and c != 0:
			m.w32(h + F_ENTER, legend_enter)
			m.w32(c + F_ENTER, 1)
	match t:
		0:
			bgm.set_volume(BGM_STAGE_INTRO)
			_sliders(SLIDER_STAGE_INTRO)
			match_reset()                               # FUN_001aeef8
			m.w16(MotionVM.g(G_HUD), 0)
			for f in fighters:
				show(f, false)
			m.w32(MotionVM.g(G_HOLD), STAGE_INTRO)
		1:
			if m.s32(fighters[0] + F_ENTER) == 1:
				m.w32(fighters[0] + F_ENTER, -1)
			elif m.s32(fighters[1] + F_ENTER) == 1:
				m.w32(fighters[1] + F_ENTER, -1)
		GATE_ON_AT:
			gate(true)
		NARRATOR_AT:
			narrator = narrator_line()
	var stage := vm.gs32(G_STAGE) & 0xff
	if stage < MUSIC_TITLES.size():
		music_title = MUSIC_TITLE_MISSION if mode == MODE_MISSION else MUSIC_TITLES[stage]
	_clear_effects()                                    # FUN_002101a8 x 3 [B03], every frame: no standing effects either
	var hold := vm.gs32(G_HOLD)
	if vm.gs32(G_RESULT_LOCK) != 0 or t <= STAGE_INTRO_WAIT or not ready():
		return
	for k in 2:
		_skip(k, hold * 2)
	if vm.gs32(G_PHASE_TIME) >= hold:
		set_phase(7)
		stop_system()


## Phase 6's narrator line at frame 40 (B03 0x1a99e0): the computer fighter's (DAT_00419dcc) own pair 0x1c + 2 id + rand(2) when
## the byte 7 of its record is 2 and it is not Hwang, Inferno, Li Long or Amy; else one of the eight generic lines, as always with
## DAT_00419d12 set (two humans or none) and in the modes 0xb / 0xf / 0x16.
func narrator_line() -> int:
	var c := vm.gs32(MotionVM.G_COMPUTER)
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var generic := vm.gs8(G_NO_HUMAN) != 0 or mode in NARRATOR_GENERIC_MODES or c == 0
	if not generic:
		var rec := m.u32(c + 0x234c)
		generic = not m.has(rec + 7, 1) or m.u8(rec + 7) != OWN_LINE or m.s16(c + 0x2320) in NARRATOR_NO_OWN
	if generic:
		return NARRATOR_GENERIC + (int(rand_int.call(0x10000)) & 7)
	return m.s16(c + 0x2320) * 2 + NARRATOR_OWN + (int(rand_int.call(0x10000)) & 1)


## Both fighters ready (+0x3de4 = 1; Bout.add sets it, the port loads a fighter at once).
func ready() -> bool:
	for f in fighters:
		if m.s32(f + F_READY) != 1:
			return false
	return true


## sc3_phase7_handler: the entrances, 480 frames.  The fighters still to enter come one after the other from side 0
## (FUN_001a9ce0): each is shown with the other hidden, plays its entrance (FUN_001e6058(f, 0): `special_motion` 0x1000) and the
## director turns to it at its frame 1 (mode 2, `entering`); after 240 frames its flag is 0 and the next one enters; with none
## left the counter jumps to the length.  A human side's Start clears both flags.  At 480 phase 1.  Frame 0 fades the BGM to
## BGM_ENTRANCES with the sliders SLIDER_ENTRANCES and sets the round up (FUN_001aef60(1)), which starts the world
## (`world_start`).  Each entrance's start cross-fades (FUN_0014e368(30), CrossFade) and, in the Legend mode, shows the panel of
## the fighter's skills (DispSkil, `entrance_skills`: LegendResult.Skills) until it ends.  [C code]
func entrances() -> void:
	var t := vm.gs32(G_PHASE_TIME)
	if t == 0:
		bgm.fade(-1.0, BGM_ENTRANCES, BGM_FADE, false)
		_sliders(SLIDER_ENTRANCES)
		stop_system()
		_round_setup(true)                                   # FUN_001aef60(1): the world runs from here
		_clear_effects()                                     # FUN_002101a8 x 3 [B03]: the standing effects too, until phase 1
		m.w32(MotionVM.g(G_ENTER_STATE), 0)
		m.w32(MotionVM.g(G_ENTER_NEXT), 1 if m.s32(fighters[0] + F_ENTER) == 0 else 0)
		m.w32(MotionVM.g(G_ENTER_COUNT), 0)
		m.w16(MotionVM.g(G_HUD), 0)
		for f in fighters:
			if m.s32(f + F_ENTER) == 1:
				m.w32(f + F_ENTER, -1)
		m.w32(MotionVM.g(G_HOLD), ENTRANCES)
	var f := next_entrant(vm.gs32(G_ENTER_NEXT))
	if f == 0:
		m.w32(MotionVM.g(G_ENTER_STATE), 2)
	var state := vm.gs32(G_ENTER_STATE)
	if state == 2:
		entrance_skills = null
		m.w32(MotionVM.g(G_PHASE_TIME), vm.gs32(G_HOLD))
	elif state == 0 or state == 1:
		if state == 0:
			xfade.start()
			m.w32(MotionVM.g(G_ENTER_COUNT), 0)
			show(f, true)
			show(m.u32(f + MotionVM.F_OPP), false)
			m.w32(MotionVM.g(G_ENTER_STATE), 1)
			special_motion(f, 0x1000)
			m.wf(f + 0x4198, 0.0)
			m.wf(f + 0x41a0, 0.0)
			entrance_skills = null
			if vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND and not legend_stats.is_empty():   # DAT_005231c4
				var slot := m.s8(f + MotionVM.F_SLOT)
				entrance_skills = LegendResult.Skills.entrance(legend_stats[int(slot != vm.gs8(G_HUMAN_SIDE))], slot)
		if vm.gs32(G_ENTER_COUNT) == 1:
			entering = f
		m.w32(MotionVM.g(G_ENTER_COUNT), vm.gs32(G_ENTER_COUNT) + 1)
		if vm.gs32(G_ENTER_COUNT) >= ENTRANCE:
			m.w32(f + F_ENTER, 0)
			m.w32(MotionVM.g(G_ENTER_COUNT), 0)
			m.w32(MotionVM.g(G_ENTER_NEXT), vm.gs32(G_ENTER_NEXT) + 1)
			m.w32(MotionVM.g(G_ENTER_STATE), 0)
			entrance_skills = null
	if vm.gs32(G_RESULT_LOCK) != 0:
		return
	if _skip(0, vm.gs32(G_HOLD)) or _skip(1, vm.gs32(G_HOLD)):
		for g in fighters:
			m.w32(g + F_ENTER, 0)
	if vm.gs32(G_PHASE_TIME) >= ENTRANCES:
		entrance_skills = null
		set_phase(1)


## FUN_001a9ce0: from side `k`, the first fighter whose flag is not 0; 0 for none.
func next_entrant(k: int) -> int:
	while k < 2:
		if m.s32(fighters[k] + F_ENTER) != 0:
			return fighters[k]
		k += 1
	return 0


## FUN_001b0b00(fighter, &phase time, `limit`, 1): only a human side (+0x22c6 = 0), from frame 10 below `limit`, with no stop: the
## prompt drawn (`skip_prompt`) and, with Start held, the phase time at `limit`.  True on the skip.  (Mode 0xd's case of a
## player's own incumbent side is the console's.)
func _skip(k: int, limit: int) -> bool:
	var t := vm.gs32(G_PHASE_TIME)
	if m.u8(fighters[k] + 0x22c6) != 0 or t < SKIP_AFTER or t >= limit or vm.gs32(G_RESULT_LOCK) != 0:
		return false
	skip_prompt = true
	if not start_held[k]:
		return false
	m.w32(MotionVM.g(G_PHASE_TIME), limit)
	return true


## FUN_001b1128 [B03 0x1b1168] (phase 1's frame 0 after the battle start: sc3_phase1_round_intro: FUN_001e38a0 on both,
## FUN_001aef60(1); phase 7's frame 0 the same; the match reset with 0), as `next_round` does it for the later rounds: both
## fighters reset, the camera shake ended; outside the memory profile 1 the world stops (FUN_001ddbb0) and nothing more; else the clock, the placement
## FUN_001aefc8, with `start` (its argument) the world's start (`world_start`), the mode's round set-up.  [C code]
func _round_setup(start := false) -> void:
	for f in fighters:
		reset_fighter(f)
	clear_results()
	CameraShake.stop(m)
	if vm.gs16(MotionVM.G_MODE) != BattleLoad.PROFILE_RUN:
		world_stop()
		return
	if start:
		world_start()
	_place(vm.gs32(G_ROUND))
	timer_reset()
	if vm.gs16(HitReact.G_MODE_ID) in TROPHY_MODES:
		trophy_feed(vm.gs32(MotionVM.G_INCUMBENT))
	if on_round.is_valid():
		on_round.call()


## FUN_001e5aa8 [B03]: the HUD's trophy counts (FUN_002dfd38) both 0, then the side of fighter `f` (+0x22c0, FUN_002dfd68) its
## versus streak +0x51ee (FUN_002dfd98; the loop over the first min(streak, 7) beaten ids before it, FUN_002dfd70, counts into
## the same word the streak then replaces); nothing without a fighter (DAT_00419dd4 0).  The round set-up feeds the incumbent's
## in the modes TROPHY_MODES, the versus end the winner's (FUN_001e59c0).  [C code]
func trophy_feed(f: int) -> void:
	if f == 0:
		return
	trophy = PackedInt32Array([0, 0])
	trophy[m.s8(f + MotionVM.F_SLOT) & 1] = VersusRecord.streak_at(m, f)


## FUN_001aeef8 [B03 0x1aef38]: the match reset FUN_001b0e20 as far as the port has it there (its other parts: `battle_start`'s
## DAT_00419d13 copy, Bout.match_setup): the round set-up FUN_001b1128(0) of the round DAT_00419d20, both fighters reset
## (FUN_001b13a8: in the profile 1 FUN_001e1ed8, their own KH11 back after the battle load's VS set-up), placed, the clock and
## the mode's part (on_round); phase 6's frame 0 (and the attract's load end) runs it, phase 7's frame 0 and, for round 1, phase
## 1's then again with the world's start (FUN_001aef60(1)).  It ends a sudden death.  [C code; C capture vs_load1.json: phase 6's first frame has each fighter's own KH11 and its round-1 place]
func match_reset() -> void:
	m.w32(MotionVM.g(BattleText.G_SUDDEN), 0)
	m.w8(MotionVM.g(BattleText.G_EXTRA), 0)
	leash_reset()
	_round_setup()


## FUN_001b0e20 [B03 0x1b0e60]'s leash distance DAT_0041a7fc (WorldStep.leash, FUN_001e6210): LEASH_DEFAULT, or with battle rule
## 0x4a on either side the value of P1's side's rule 0x4a, as the rules stand at the match reset (before the round set-up's;
## the arcade sets no rule 0x4a).  A bout made with `reset` sets it too: every game bout runs the match reset.  [C code]
func leash_reset() -> void:
	var d := LEASH_DEFAULT
	if BattleRules.on(vm, 0, LEASH_RULE) or BattleRules.on(vm, 1, LEASH_RULE):
		d = BattleRules.value(vm, m.s8(MotionVM.P1 + MotionVM.F_SLOT), LEASH_RULE)
	m.wf(MotionVM.g(WorldStep.LEASH), d)


## FUN_001dd9f0 [B03 0x1dd9d0]: with the world stopped, DAT_00419d10 = 1 and the world's three tasks anew (priority 0x50:
## FUN_001ddbc8, the statistics' frame start FUN_002fc0f0, BattleStats.frame_start in Bout.step; 0x96: the world step FUN_001dccb0, or FUN_001dd838 when a side has
## no model (+0x2340), Bout.world_step; 0x15e: FUN_001ddc78, the feet FUN_001bcef0 and the HUD's life bars, whose count +0x28
## holds the feet for its first runs: `world_age`).  Each task ends itself on a run that finds the flag 0.  The stage set-up
## runs at every call, the tasks running or not (`stage_setup`).  [C code; that a task made by the scene's phase step first runs
## a frame later: L]
func world_start() -> void:
	if vm.gs16(G_WORLD) == 0:
		m.w16(MotionVM.g(G_WORLD), 1)
		world_age = 0
	stage_setup()


## FUN_001be8f0 [B03 0x1be8c8](P1, P2), the stage's set-up of every FUN_001dd9f0 (docs/06 8.0.2 "The probes' reset"): both sides'
## probe points, contacts, ring-out marks and push counts (FUN_001bc068), the music manager's foot and ring-edge words with the
## hip scales and the ankles' positions (FUN_001bca58 + FUN_001bcb90, FootSteps.stage_setup), the polygons' query bits
## (FUN_001bbbb0; both in StagePush.stage_setup), the breakable walls back (FUN_0016f538 -> FUN_0016de88(-1): `on_stage_setup`,
## the host's StageWalls.reset), the fighters' flags 0x33, 0x34 and 0x32 off (sc3_set_flag(f, i, 0, 8)) and both splash words.
## [C code]
func stage_setup() -> void:
	StagePush.map_globals(m)
	StagePush.stage_setup(m)
	FootSteps.stage_setup(m, fighters[0], fighters[1])
	if on_stage_setup.is_valid():
		on_stage_setup.call()
	for f in fighters:
		if m.has(f + MotionVM.F_FLAGS + 0x34, 1):
			for i in STAGE_FLAGS:
				vm.set_flag(f, i, 0, 8)


## FUN_001ddbb0 [B03 0x1ddb90]: DAT_00419d10 = 0, the world's tasks end (the battle load's set-up FUN_001a8b10, phase 10
## FUN_001a93d0 when it loads files behind the curtain, FUN_001b1128 outside the profile 1); between two rounds without a load it
## runs on.  [C code + capture ai_standard2.json]
func world_stop() -> void:
	m.w16(MotionVM.g(G_WORLD), 0)


## The world's tasks this frame (Bout.world_step): the world step while DAT_00419d10 is set; true when the feet task runs the
## feet too (its count above WORLD_FEET_AFTER), which it counts.
func world_runs() -> bool:
	return vm.gs16(G_WORLD) != 0


func world_feet() -> bool:
	var on := world_age > WORLD_FEET_AFTER
	world_age = mini(world_age + 1, WORLD_AGE_MAX)
	return on


## True while the attract demo's sub-mode DAT_00419d1c is 1 .. 2: the longer intro and the director's life rules (AttractDirector).
static func in_demo(machine: MotionVM) -> bool:
	var sp := machine.gs8(G_SPECIAL)
	return sp >= 1 and sp <= 2


## FUN_001aa8d0 as far as the fight's timing goes: at frame 0 the length (DAT_00419d30) and, outside the attract bouts, the HUD
## flag G_HUD (FUN_001aa910), at frame 3 the intro flag DAT_00422090 on, from the length - 5 off, at the length phase 2.  The
## fighters' reset, the announcer and the camera of its frame 0 are next_round's / presentation.
func intro() -> void:
	var t := vm.gs32(G_PHASE_TIME)
	if t == 0:
		if ai != null:
			ai.load_missing()                             # FUN_001aa7c8: the command file of a side phase 0xa reloaded
		stop_sides()
		_clear_effects()                                  # FUN_002101a8 x 3 [B03]; the round set-up restarts the standing effects
		m.w16(MotionVM.g(G_ROUND_SHOWN), vm.gs32(G_ROUND))   # FUN_001aef60(1)
		_round_setup(true)
		for f in fighters:                                # FUN_001e1c20(f, 1): both drawn again
			show(f, true)
		m.w32(MotionVM.g(G_HOLD), INTRO_SPECIAL if in_demo(vm) else INTRO)
		var md := vm.gs16(HitReact.G_MODE_ID)
		if vm.gs8(G_SPECIAL) == 0 and vm.gs32(G_RESULT_LOCK) == 0 and md != ROUND_CALL_NONE and md != ROUND_CALL_CONSOLE:
			text.round_call()                             # FUN_001f61d8 [B03 0x1f5cf0]: the round call (BattleText)
		if hud_allowed():                                 # FUN_001aa910: no HUD in the attract bouts
			m.w16(MotionVM.g(G_HUD), 1)
			bgm.fade(-1.0, BGM_INTRO, BGM_FADE, false)
			_sliders(SLIDER_INTRO)
		if vm.gs32(BattleText.G_SUDDEN) != 0 or vm.gs8(BattleText.G_EXTRA) != 0:   # the sudden death: a round off both sides'
			for f in fighters:
				add_round_win(f, -1)
	elif t == 1:
		if vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND:
			skills = SkillDisplay.new(vm)                 # FUN_002bbab8 x 2
		replay.start()                                    # FUN_001b1e50
	elif t == Ai.FILE_FRAMES and ai != null:
		ai.file_in()                                      # ... in (the loader's task FUN_00234df0)
	var hold := vm.gs32(G_HOLD)
	if t == GATE_ON_AT:
		gate(true)
	if t >= hold - GATE_OFF_TAIL:
		gate(false)
	if t >= hold:
		set_phase(2)


## FUN_001aae10 for the standard scenes: the clock runs while nothing paused it and no round result is set; when it passes
## zero, both fighters without a result get 4 (time up); then the round-end decision.  In the modes 0xe / 0x1a (B03 0x1ab1f8) the
## run-out gives both 4 whatever their results, and the seconds left become the limit (G_LIMIT, the next round's clock) and the
## game's time left (Training.G_TIME).
func fight() -> void:
	if vm.gs32(G_PHASE_TIME) == 0:
		gate(true)
		bgm.fade(-1.0, BGM_FIGHT, BGM_FADE, false)
		_sliders(SLIDER_FIGHT)
		if ai != null:                                  # the block's end: FUN_0019f9c0 for both fighters, FUN_00242940
			ai.fight_start()
	if vm.gs32(G_RESULT_LOCK) != 0:
		return
	if ai != null:                                      # FUN_00242978 unless the pause controller holds (Ai.fight_tick)
		ai.fight_tick()
	if vm.gs16(G_PAUSED) == 0 and vm.gs16(G_RESULT) == 0:
		run_clock()
		var out := clock_sub(1 if vm.gs32(G_LIMIT) >= 0 else 0)
		if vm.gs16(HitReact.G_MODE_ID) in TIME_CARRY:
			if out:
				m.w32(fighters[0] + RESULT, 4)
				m.w32(fighters[1] + RESULT, 4)
			m.w32(MotionVM.g(G_LIMIT), seconds())
			m.w32(MotionVM.g(Training.G_TIME), seconds())
		elif out:
			if m.s32(fighters[0] + RESULT) == 0 and m.s32(fighters[1] + RESULT) == 0:
				m.w32(fighters[0] + RESULT, 4)
				m.w32(fighters[1] + RESULT, 4)
	decide()
	bgm.buses.fight_levels(vm.gf(WorldStep.G_DIST), BattleRules.on(vm, 0, RULE_FAR) or BattleRules.on(vm, 1, RULE_FAR),
			bgm.locked())                           # FUN_001a8f18 [B03 0x1a8f58]


## FUN_001aae10's run clock (B03 0x1aae50): a tick on the human player's fighter's clock (DAT_00419dd0 +0x517c) in the modes 6 /
## 0xe / 0x1a, and in the others but 8 / 0x12 / 0x19 while DAT_00419d12 is 0 (one human; the attract and a versus game tick none).
func run_clock() -> void:
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var h := vm.gs32(MotionVM.G_HUMAN)
	if h == 0 or mode in CLOCK_NEVER or vm.gs8(G_NO_HUMAN) != 0 and not mode in CLOCK_ALWAYS:
		return
	clock_add(m, h + RUN_CLOCK, 1)


## sc3_clock_add (B03 0x1ea2a8): `n` ticks onto the clock struct at `at` (ticks a second, hours, minutes, seconds, ticks, overflow);
## at 100 minutes it stops at 99:59 and 99 ticks with the overflow word set.  True on that overflow.
static func clock_add(mem: EeMem, at: int, n: int) -> bool:
	var per := mem.s32(at)
	var t := mem.s32(at + 16) + n
	var s := mem.s32(at + 12) + GameRng.tdiv(t, per)
	mem.w32(at + 16, GameRng.tmod(t, per))
	var mi := mem.s32(at + 8) + GameRng.tdiv(s, 0x3c)
	mem.w32(at + 12, GameRng.tmod(s, 0x3c))
	mem.w32(at + 8, mi)
	if mi < 100:
		return false
	mem.w32(at + 16, 99)
	mem.w32(at + 20, 1)
	mem.w32(at + 12, 0x3b)
	mem.w32(at + 8, 99)
	return true


## sc3_clock_sub (FUN_001ea810): `step` ticks off the clock; true when it runs out.
func clock_sub(step: int) -> bool:
	if step == 0:
		return false
	var c := MotionVM.g(CLOCK)
	var per := m.s32(c)
	var t := m.s32(c + 16) - step
	m.w32(c + 16, t)
	m.w32(c + 24, m.s32(c + 24) + maxi(step, 1))
	if t < 0:
		var a := -t
		m.w32(c + 16, per - a % per)
		var s := m.s32(c + 12) - (a + per) / per
		m.w32(c + 12, s)
		if s < 0:
			a = -s
			m.w32(c + 12, 0x3c - a % 0x3c)
			var mi := m.s32(c + 8) - (a + 0x3c) / 0x3c
			m.w32(c + 8, mi)
			if mi < 0:
				a = -mi
				m.w32(c + 8, 0x3c - a % 0x3c)
				var h := m.s32(c + 4) - (a + 0x3c) / 0x3c
				m.w32(c + 4, h)
				if h < 0:
					for k in range(1, 13):
						m.w32(c + 4 * k, 0)
					return true
	return m.s32(c + 4) < 1 and m.s32(c + 8) < 1 and m.s32(c + 12) < 1 and m.s32(c + 16) <= 0


## sc3_round_end_decide (FUN_001af948) without the operator / training paths: the round result from the fighters' results,
## the loser's result kept, phase 3, one round to the fighter whose opponent kept a result.
func decide() -> void:
	if vm.gs16(G_RESULT) != 0 or vm.gs32(G_RESULT_LOCK) != 0:
		return
	var r := [m.s32(fighters[0] + RESULT), m.s32(fighters[1] + RESULT)]
	var res := 0
	var training := vm.gs16(HitReact.G_MODE_ID) == MODE_TRAINING
	if training and r[0] == 4 and r[1] == 4:           # the training's time up: a draw, no one keeps a result
		res = DRAW
		r = [0, 0]
	elif r[0] == 1 or r[1] == 1:
		if r[0] == 1 and r[1] == 1:
			res = 0xa
		else:
			res = 2 if m.f32(fighters[0] + LIFE) >= 239.5 or m.f32(fighters[1] + LIFE) >= 239.5 else 1
			r[1 if r[0] == 1 else 0] = 0
	elif r[0] == 3 or r[1] == 3:
		if r[0] == 3 and r[1] == 3:
			res = 0xb
		else:
			res = 3
			r[1 if r[0] == 3 else 0] = 0
	elif r[0] == 4 and r[1] == 4:
		var l1 := m.f32(fighters[0] + LIFE) * m.f32(fighters[0] + LIFE_SCALE)
		var l2 := m.f32(fighters[1] + LIFE) * m.f32(fighters[1] + LIFE_SCALE)
		if l1 == l2:
			res = 0xc
		else:
			res = 4
			r = [4, 0] if l1 < l2 else [0, 4]
	else:
		if r[0] == RING_RESULT or r[1] == RING_RESULT:
			set_phase(RING_RETURN)
		return
	m.w16(MotionVM.g(G_RESULT), res)
	m.w32(MotionVM.g(G_RESULT_COPY), res)
	set_phase(3)
	if vm.gs8(G_SPECIAL) != 0:                         # an attract bout: the decision stops here, winner P1 (0x1afe20)
		m.w8(MotionVM.g(G_WINNER), 0)
		m.w8(MotionVM.g(G_LOSER), 1)
		return
	for k in 2:
		m.w32(fighters[k] + RESULT, r[k])
	var won := [false, false]
	for k in 2:
		var f := fighters[k]
		if r[m.u8(f + 0x2358) & 1] != 0:               # its opponent lost: the round is its
			won[k] = true
			m.w32(f + RESULT, 0)
			add_round_win(f, 1)
	if training and res != DRAW:
		_training_record(won)
	_decide_match(won, res)
	m.w32(MotionVM.g(G_ROUND), vm.gs32(G_ROUND) + 1)   # the round's number now: the victory scene places as a later round


## sc3_add_round_win (FUN_001e5d48 [B03 0x1e5860]): `n` rounds on (or off) the fighter's wins and its total (the HUD's marks
## follow the word, BoutHud).
func add_round_win(f: int, n: int) -> void:
	m.w16(f + WINS, m.s16(f + WINS) + n)
	m.w32(f + 0x39d0, m.s32(f + 0x39d0) + n)


## Whether side `k` has the rounds the match needs.
func _holds(k: int) -> bool:
	return m.s16(fighters[k] + WINS) >= m.s32(fighters[k] + NEEDED)


## The side that holds its rounds, -1 for none or both (a draw).
func match_winner() -> int:
	return -1 if _holds(0) == _holds(1) else 0 if _holds(0) else 1


## sc3_round_end_decide's end (B03 0x1b0474 ..) for the sides `won` that took the round of the result `res`: the round's winner
## and loser, side 1 when side 0 did not take it; after a draw none, or the one side the draw gave its last round.  No side holds
## its rounds (in training they do at the time up alone, both): nothing more.  Both hold them:
##   the modes SUDDEN_MODES the first time: no winner, G_SUDDEN on, no result code, so another round follows, the sudden death
##   (SUDDEN_TIME seconds, damage x4, SUDDEN DEATH called, a round off both sides' wins at its phase 1);
##   the modes DRAWN_MODES keep the drawn match;
##   versus' second draw: the incumbent's side loses; every other mode's (Standard's second, Legend's first): the human wins (the
##   computer when the human's life scale +0x3a04 is 0); the loser gives the round back.
## Then the match's result code (`match_code`), before which FUN_001af8d8 [B03 0x1af918] turns the result of a draw into its
## one-sided kind in the modes RESULT_ONE_SIDED: so a double K.O. that ends the match is called K.O. and replayed.  [C code;
## regression: the port went to phase 5 without a winner and ended the match for P2]
func _decide_match(won: Array, res: int) -> void:
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var held := [res == DRAW, res == DRAW] if mode == MODE_TRAINING else [_holds(0), _holds(1)]
	var w := -1
	if not won[0] or not won[1]:
		w = 0 if won[0] else 1
	elif held[0] != held[1]:
		w = 0 if held[0] else 1
	var both: bool = held[0] and held[1]
	if both and vm.gs32(BattleText.G_SUDDEN) == 0 and (mode in SUDDEN_MODES or _bare()):
		m.w32(MotionVM.g(BattleText.G_SUDDEN), 1)
		_round_sides(-1)
		return
	if both and not mode in DRAWN_MODES:
		both = false
		if mode == VERSUS_MODE or _bare():
			w = 1 - (vm.gs8(Bout.G_PLAYER_SIDE) & 1)
		else:
			w = vm.gs8(G_HUMAN_SIDE)
			if w < 0 or m.f32(fighters[w] + 0x3a04) == 0.0:
				w = vm.gs8(Bout.G_COMPUTER_SIDE)
			w = maxi(w, 0)
		m.w32(fighters[w] + BattleLoad.F_BATTLES, 1)
		m.w32(fighters[w] + RESULT, 0)
		add_round_win(fighters[1 - w], -1)
	_round_sides(w)
	if not held[0] and not held[1]:
		return
	if mode in RESULT_ONE_SIDED:
		m.w16(MotionVM.g(G_RESULT), DRAW_KINDS.get(res, res))
	m.w8(MotionVM.g(G_MATCH_CODE), match_code(w))
	if mode == VERSUS_MODE and not both:
		_versus_end(w)


func _round_sides(w: int) -> void:
	m.w8(MotionVM.g(G_WINNER), w & 0xff)
	m.w8(MotionVM.g(G_LOSER), (1 - w if w >= 0 else -1) & 0xff)


## A bare Bout (the viewer without the flow: mode 9 with the kind 0, a state the game's bouts never have): it ends its matches
## as versus does.
func _bare() -> bool:
	return vm.gs16(HitReact.G_MODE_ID) == BARE_MODE and vm.gs8(G_SPECIAL) == 0


## sc3_round_end_decide's versus end (mode 0xd, B03 0x1b0xxx after LAB_001b06dc, outside a drawn match): the winner's record
## counts the win (FUN_001e5a88 -> FUN_001e59c0, which feeds the HUD's trophy), the loser's is cleared (FUN_001e5980).  The
## flow keeps the records between bouts and does the same (GameFlow._versus_end, with the VS name entry FUN_001a2668).
## The incumbent loser's best streak FUN_0026bf20(0x80, ..) goes into the board's bookkeeping (the block at 0x80: +0x240 +
## 0x86 x the fighter), which only the test menu's VS Win/Lose Information screen FUN_0026eef8 [B03] reads: a cabinet feature,
## out of the port's scope (docs/08 5.1).  [C code]
func _versus_end(w: int) -> void:
	VersusRecord.add_win_at(m, fighters[w])
	trophy_feed(fighters[w])
	VersusRecord.clear_at(m, fighters[1 - w])


## sc3_round_end_decide's result code once one side holds its rounds (0x1b04a0 .., docs/03 2.4.1), for the winner's side `w`:
## the modes 1 / 2 / 4 a loss (4) when the winner is not the human's fighter (DAT_00419dd0), else a win (3), cleared (5) when the
## run's battle n + 1 passes its battles DAT_0041a6e0; Legend 3 or 4 the same way and 5 at its last battle whoever won; versus
## 0xd 1 (5 under EVENT MODE); 0xb 0x10; 3 / 0x19 0xe; training 0x1a 5; the other modes 0.  A draw that both sides hold comes
## here with the side `_decide_match` gave it.  The flows write the battle n (Bout.set_run / set_battle), the operator's settings
## EVENT MODE (Bout.set_settings).
func match_code(w: int) -> int:
	var mode := vm.gs16(HitReact.G_MODE_ID)
	match mode:
		1, 2, 4:
			if fighters[w] != vm.gs32(MotionVM.G_HUMAN):
				return MATCH_LOSS
			return MATCH_CLEARED if vm.gs16(G_BATTLE) + 1 > RUN_BATTLES[mode] else MATCH_WIN
		MODE_LEGEND:
			if vm.gs16(G_BATTLE) + 1 > RUN_BATTLES[mode]:
				return MATCH_CLEARED
			return MATCH_WIN if fighters[w] == vm.gs32(MotionVM.G_HUMAN) else MATCH_LOSS
		0xd:
			return MATCH_CLEARED if vm.gs8(OperatorSettings.G_EVENT_MODE) != 0 else MATCH_VERSUS
		0xb:
			return 0x10
		3, 0x19:
			return 0xe
		MODE_TRAINING:
			return MATCH_CLEARED
	return 0


## sc3_round_end_decide in training (B03 0x1b03f0 ..): the round in the human's record, a draw when both sides took it, else
## a win when the human's side took it and a loss when the other did.
func _training_record(won: Array) -> void:
	var h := vm.gs32(MotionVM.G_HUMAN)
	if h == 0:
		return
	if won[0] and won[1]:
		m.w16(h + RECORD_DRAWS, m.s16(h + RECORD_DRAWS) + 1)
		return
	for k in 2:
		if won[k]:
			var a := RECORD_WINS if fighters[k] == h else RECORD_LOSSES
			m.w16(h + a, m.s16(h + a) + 1)


## FUN_001aba88 [B03 0x1abac8] (phase 3's frame 0): each fighter without its pad in the round-end hold (`takes_input`: every
## fighter after a time up, a double K.O., a double ring out or a draw, else the one with a result of its own, the loser) loses
## flag 0x1e, its command budgets (MotionVM.clear_budgets) and its input history (MotionVM.clear_history), so the motion
## scripts' command matcher cannot find its last inputs again in the history that stands still from here.  The winner of a K.O.
## or a ring out keeps all three.  [C code; C capture `timeup_taps1.json` (tools/pad_scenarios.json `timeup_dash_repeat`):
## P1 taps a dash into the time up, both histories and all budgets are empty on phase 3's frame 0, the dash ends and the stand
## 0x1010 follows (without the clear the port dashed again, 0.9 m); docs/07 6.6]
func input_clear() -> void:
	var all := vm.gs16(G_RESULT) in INPUT_CLEAR_RESULTS
	for f in fighters:
		if all or m.s32(f + RESULT) != 0:
			vm.set_flag(f, 0x1e, 0, 4)
			MotionVM.clear_budgets(m, f)
			MotionVM.clear_history(m, f)


## FUN_001e5cd8 [B03 0x1e57f0] (phase 3's frame 0, after input_clear, P1 then P2): a fighter with a round result of its own
## calls FUN_002dfd28 [B03] on the HUD, an empty function in A10 and B03; a rung-out one (RESULT_RING_OUT; Night Terror's
## RING_RESULT flies back) has its life bar emptied and, while the HUD is shown (G_HUD), the ring out's bit set, so the HUD's
## feed breaks the rest of the bar off as a jolting chip (BoutHud.chip_kind, `_chip`).  [C code; C capture: the bar 0 from
## phase 3's frame 0 on in motion_pads3.json set 0 (42.8 -> 0), motion_attract1.json and motion_attract3.json set 15
## (240 -> 0), all attract bouts, whose HUD is off, and with the HUD on, the bit too, in legend_ring_words.json; a free run of motion_pads3.json set 0
## from fight frame 640 (test_motion_vm.gd, SC3_FREE_DIFF=804) holds the game's bar and bits there, 42.8 for 0 without it]
func ring_out_bars() -> void:
	for f in fighters:
		if m.s32(f + RESULT) != RESULT_RING_OUT:
			continue
		if vm.gs16(G_HUD) != 0:
			m.w32(f + HitReact.HUD_BITS, m.u32(f + HitReact.HUD_BITS) | HUD_BIT_RING_OUT)
		m.wf(f + BAR, 0.0)


## sc3_phase3_round_end (B03 0x1abba8): frame 90 stops the K.O. replay's recording (FUN_001b2198); the hold is 90 frames, 120
## after a ring out, 180 with a winner, and not while a fighter is in a throw; then training (mode 0x1a) ends the match on its draw
## (scene 0x36) and else loads the next round at once (phase 10), and the other modes go to phase 4 when the round result is
## 1 .. 3 and the replay has frames (FUN_001b2250), else to phase 5.  (Mode 8 / 0xe's phase 10 and mode 0x12's phase 0x1d are the
## console's.)
func round_end() -> void:
	match vm.gs32(G_PHASE_TIME):
		0:
			bgm.fade(-1.0, BGM_ROUND_END, BGM_FADE, false)
			bgm.buses.set_slider(SLIDER_ROUND_END, SLIDER_LOOPS, SLIDER_ROUND_END_FRAMES, bgm.locked())
			for k in range(1, SoundBus.SLIDERS):
				bgm.buses.set_slider(1.0, k, SLIDER_ROUND_END_FRAMES, bgm.locked())
			if vm.gs8(G_SPECIAL) == 0:
				text.ko_text()                            # FUN_001f6fd0 [B03 0x1f6ae8]: the K.O. text
			input_clear()
			ring_out_bars()
			keep_midpoint()
			# frame 0's FUN_001995d0(0x419754, 6) and FUN_00255658 [B03] close the pause controller's menus: the arcade opens
			# none (its stack count DAT_004550e8 stays 0, docs/05 4.6), so both leave everything as it is [C code]
		BGM_ROUND_END_AT:
			if vm.gs32(G_RESULT_LOCK) == 0:
				bgm.set_volume(BGM_ROUND_END_BACK)
			bgm.fade(-1.0, BGM_ROUND_END_BACK, BGM_ROUND_END_FADE, false)
			bgm.buses.set_slider(SLIDER_ROUND_END, SLIDER_LOOPS, SLIDER_ROUND_END_FRAMES, bgm.locked())
	if vm.gs32(G_PHASE_TIME) == 0x5a:
		replay.stop()
	var hold := HOLD
	if m.s32(fighters[0] + RESULT) == RESULT_RING_OUT or m.s32(fighters[1] + RESULT) == RESULT_RING_OUT:
		hold = HOLD_RING_OUT
	elif vm.gs8(G_WINNER) != -1:
		hold = HOLD_WINNER
	if vm.gs32(G_PHASE_TIME) <= hold or m.u8(fighters[0] + 0x238c) != 0 or m.u8(fighters[1] + 0x238c) != 0:
		return
	stop_system()
	stop_sides()
	var res := vm.gs16(G_RESULT)
	if vm.gs16(HitReact.G_MODE_ID) == MODE_TRAINING:
		if res == DRAW:
			match_over = true                          # the time is up: the match ends, no one won (result code 5)
			winner = -1
		else:
			set_phase(NEXT_ROUND)
		return
	if res >= 1 and res <= 3 and replay.find() > 0:
		set_phase(4)
	else:
		set_phase(5)


## sc3_phase4_handler (B03 0x1ac380): the K.O. replay.  The winner (DAT_0041971a's fighter) leads; every frame draws the
## letterbox (`letterbox`, REPLAY_BANDS); frame 0 sets the length, the HUD off, without the result lock the narrator's line 0x10 /
## 0x11 on the match's last replay (DAT_00419d0e set, `replay_narration`), the effect tasks of both sides killed
## (`on_effects_clear`) and their standing effects restarted (FUN_00211a70, `standing`), the replay camera's side to the winner's
## and its weight 0, the round flags off and the freeze on; frames
## 0 .. 3 set both faces up (`on_face_setup`); each frame the playback steps (KoReplay.play_step, slowed while the winner holds
## G), the winner's pad is read, its K turns the camera to the other side, the camera's weight eases (0.15 a frame) to 1 while
## the winner touches a button or direction or for 60 frames after, then to 0; "REPLAY" blinks with the phase time's bit 3; a
## human side's Start skips it (FUN_001b0b00); at the length or the replay's end the replay is idle, both fighters shown, the
## flags off, phase 5.  The cameras' own part (view 5's AttentionCamera on the winner's pad, view 1's GameCamera on the winner) is
## the host's (`replay_target`, `replay_weight`).  Frame 0 also resets both fighters' stage push probes (FUN_001be8a0,
## StagePush.reset_side); the end stops the sounds (`stop_system`, `stop_sides`).  Frame 0 fades the BGM to BGM_REPLAY
## (FUN_0027dba0(-1, 0.385, 30), `bgm`) and sets the sliders SLIDER_REPLAY, both without the result lock.  DAT_00399557 [B03
## 0x398f57] is the main loop's frame-skip permission (0 from frame 0, 1 from frame 8), which the port's fixed step has no use for.
## The narrator task goes on in `_replay_task`.
func ko_replay() -> void:
	var t := vm.gs32(G_PHASE_TIME)
	var w := fighters[maxi(vm.gs8(G_WINNER), 0)]
	letterbox = true
	if t == 0:
		m.w16(MotionVM.g(G_HUD), 0)
		bgm.fade(-1.0, BGM_REPLAY, BGM_FADE, false)     # under the result lock nothing (FUN_0027dba0's own test)
		_sliders(SLIDER_REPLAY)
		if vm.gs32(G_RESULT_LOCK) == 0 and vm.gs8(G_MATCH_CODE) != 0 and replay_narration():
			narrator = REPLAY_NARRATOR + (int(rand_int.call(0x10000)) & 1)
			replay_task = true
		_clear_effects()
		for f in fighters:                              # FUN_00211a70(pool, 0 / P1 / P2): the standing effects again
			standing(f)
		for f in fighters:
			StagePush.reset_side(m, f)
		m.w32(MotionVM.g(G_HOLD), REPLAY_HOLD)
		replay_idle = 0
		replay_target = maxi(vm.gs8(G_WINNER), 0)
		replay_weight = 0.0
		_round_flags_off()
		m.w32(MotionVM.g(MotionVM.G_FREEZE), 1)
	if t < REPLAY_FACE_FRAMES and on_face_setup.is_valid():
		for f in fighters:
			on_face_setup.call(f)
	var more := replay.play_step(m.u32(w + 0x22e8) & KoReplay.BUTTON_G != 0, replay_eye)
	vm.read_pad(w)                                     # sc3_fighter_read_pad(winner, 0)
	if m.u32(w + 0x22ec) & BUTTON_K:
		replay_target = 1 - replay_target
	var goal := 1.0
	if m.u32(w + 0x22e8) & (IDLE_BUTTONS | KoReplay.BUTTON_G) == 0 and m.u32(w + 0x22d8) & IDLE_RAW == 0:
		replay_idle += 1
		goal = 1.0 if replay_idle < REPLAY_IDLE else 0.0
	else:
		replay_idle = 0
	replay_weight = StageAnim.fpu_add(replay_weight, StageAnim.chop(StageAnim.fpu_add(goal, -replay_weight) * EeMem.f(REPLAY_EASE)))
	replay_text = t & REPLAY_TEXT != 0
	var hold := vm.gs32(G_HOLD)
	if vm.gs32(G_RESULT_LOCK) == 0:
		for k in 2:
			_skip(k, hold)
	if vm.gs32(G_PHASE_TIME) < hold and more:
		return
	replay.finish()
	stop_system()
	stop_sides()
	for f in fighters:
		show(f, true)
	_round_flags_off()
	set_phase(5)


## The replay's narrator task after its line (FUN_001b29f0, every frame from the one after its start): while the phase is still 4
## and the narrator's channel plays (`narrator_busy`, FUN_00277f50(1)) it waits; once the channel is free in phase 4 it keys on entry
## REPLAY_VOICE_ENTRY of the winner's own bank (`own_sound`: FUN_0027d1b0(0, winner, 1)); either way it ends, and
## a phase other than 4 ends it silently.  A host without a narrator channel (no `narrator_busy`, no audio) sounds it one frame
## after the line.  [C code]  Its first run being the frame after the start: [L].
func _replay_task() -> void:
	if not replay_task:
		return
	if phase() != 4:
		replay_task = false
		return
	if vm.gs32(G_PHASE_TIME) < 1 or (narrator_busy.is_valid() and bool(narrator_busy.call())):
		return
	own_sound = Vector2i(own_slot(maxi(vm.gs8(G_WINNER), 0)), REPLAY_VOICE_ENTRY)
	replay_task = false


## The own bank of side `k`'s fighter: the engine's sub-bank 6 + its slot +0x22c0 & 1 (FUN_0027d1b0).
func own_slot(k: int) -> int:
	return m.s8(fighters[k] + MotionVM.F_SLOT) & 1


## The replay's narrator task is started unless some battle rule is set and rule 0x5a is on for either side (FUN_001ac340).
func replay_narration() -> bool:
	return not BattleRules.any(vm) or not (BattleRules.on(vm, 0, RULE_NO_NARRATOR) or BattleRules.on(vm, 1, RULE_NO_NARRATOR))


## FUN_00210690(pool, 0 / P1 / P2): the effect tasks of the shared groups and of each side's (the host's, `on_effects_clear`).
func _clear_effects() -> void:
	skills = null                                       # DispSkEx's watchers stand in the shared group
	if on_effects_clear.is_valid():
		for f in [0, fighters[0], fighters[1]]:
			on_effects_clear.call(f)


## FUN_00211a70 [B03 0x211588]'s aura on fighter `f`: the colour code AURA_COLOURS of the Legend opponent's rank G_LEGEND_RANK
## on the computer's fighter (DAT_00419dcc), else -1.  [C code, 2026-11-24]
func aura_of(f: int) -> int:
	if f == 0 or f != vm.gs32(MotionVM.G_COMPUTER):
		return -1
	return AURA_COLOURS.get(vm.gs8(G_LEGEND_RANK), -1)


## FUN_00211a70 [B03 0x211588] on fighter `f`, the standing effects' restart (FighterFx.standing, the host's); with 0 its
## clears alone, which touch nothing the port keeps.
func standing(f: int) -> void:
	if f != 0 and on_standing.is_valid():
		on_standing.call(f)


## FUN_001e3d88 [B03 0x1e38a0]: the frame counters and the fighter's reset FUN_001d6918 [B03 0x1d68f0] (FighterMotion.round_init),
## whose end clears the side's effect groups (FUN_00210690), restarts its standing effects (`standing`) and clears the side's
## voice sequences (FUN_00278a68, `on_voices_clear`).  The game skips these for a fighter whose class byte (+0x234c + 7,
## FUN_001b1c38) is 6, the first two without the effect pool (DAT_0041b0a8 = -1) and the restart without the fighter's object
## +0x22d0; none of these holds for a bout's fighter [L].  [C code, 2026-11-24 / 2026-12-12]
func fighter_reset(f: int) -> void:
	FighterMotion.round_init(vm, f)
	if on_effects_clear.is_valid():
		on_effects_clear.call(f)
	standing(f)
	if on_voices_clear.is_valid():
		on_voices_clear.call(f)


## The flags 0x33 / 0x31 / 0x32 / 0x34 off on both fighters (phase 4's frame 0 and end, phase 5's frame 0).
func _round_flags_off() -> void:
	for f in fighters:
		for fl in ROUND_FLAGS:
			vm.set_flag(f, fl, 0, 0xf)


## The skip prompt's y: lower while the freeze is on (FUN_001b0b00).
func skip_prompt_y() -> int:
	return SKIP_PROMPT_Y_FROZEN if frozen() else SKIP_PROMPT_Y


## Phase 5 (FUN_001ade30): at its frame 0 the ring-out / water flags off, the result task (`_result_text`) and the length
## (FUN_001ad970: the victory motions' time, `victory`); from its frame 10 a button ends the wait (FUN_001b0ac0); at its end
## (FUN_001ad448, the standard scene) the match ends at `rounds` wins, else the next round.  A challenger's stop (the result lock)
## lets the frame 0 run (its fades and sliders locked) and then holds the phase: no skip and no end.  While the Legend mode's
## result task runs (`result_task`) the phase does nothing else; the frame it is done in ends it (its +0xe = 4) and goes on to the
## skip and the length.  [C code: B03 0x1ade70; C capture legend_screens2.json: BATTLE RESULT from the phase's frame 0]
func next_round() -> void:
	var t := vm.gs32(G_PHASE_TIME)
	if t == 0:
		m.w16(MotionVM.g(G_HUD), 0)                      # FUN_001ade70: the HUD off until the next round's intro
		_clear_effects()                                 # FUN_002101a8 x 3 [B03]
		_round_flags_off()
		bgm.fade(-1.0, BGM_RESULT, BGM_FADE, false)
		_sliders(SLIDER_RESULT)
		_result_text()
		_start_result_task()
		victory()
	if vm.gs32(G_RESULT_LOCK) != 0:
		skip_pressed = false
		return
	if result_task != null:                          # FUN_002bc650
		if not result_task.done():
			skip_pressed = false
			return
		result_task.end()
		result_task = null
	if t >= SKIP_AFTER and t < vm.gs32(G_HOLD) and skip_pressed:   # FUN_001b0ac0: a button ends the wait
		m.w32(MotionVM.g(G_PHASE_TIME), vm.gs32(G_HOLD))
		t = vm.gs32(G_HOLD)
	skip_pressed = false
	if t < vm.gs32(G_HOLD):
		return
	var won := match_winner()                            # -1 (a draw both sides hold): the sudden death's round
	if won >= 0:
		match_over = true
		winner = won
	if match_over and ending != null and winner == vm.gs8(G_HUMAN_SIDE):
		match_over = false                               # the run's last battle won: FUN_001ad488's ending, then the match end
		set_phase(EndingScene.PHASE)
		xfade.start()
		return
	if match_over:
		if on_match_end.is_valid() and on_match_end.call():
			match_over = false                              # the flow runs its phase 8 / 9 over the bout
		return
	set_phase(NEXT_ROUND)


## Phase 5's result task at its frame 0 (sc3_phase5_handler): in the Legend mode, outside the special bouts (DAT_0041971c) and
## without a challenger's lock, once a side won the match (the codes 3 .. 5): the battle counted and scored (FUN_003003e8,
## FUN_00301740), then BATTLE RESULT (FUN_002bb758 kind 2), all the host's.  [C code]
func _start_result_task() -> void:
	if vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND and vm.gs8(G_SPECIAL) == 0 and vm.gs32(G_RESULT_LOCK) == 0 \
			and vm.gs8(G_MATCH_CODE) in RESULT_CODES and on_result_task.is_valid():
		result_task = on_result_task.call()


## Phase 8's frame 0 on the bout (FUN_001ae378 [B03]; the count, the texts and the music are GameFlow's): a loser over a ring-out
## void has both fighters placed again, the camera circles the loser (the director's mode 6: `circled`), the HUD goes off, the
## loser holds the continue's offer and both are drawn, the one the victory scene hid too; they stay in motion under it.
## [C code; C capture camera_scenes1.json]
func continue_stand() -> void:
	if vm.gs32(G_PHASE_TIME) != 0:
		return
	circled = fighters[1 - winner if winner >= 0 else maxi(vm.gs8(G_HUMAN_SIDE), 0)]   # DAT_0041a0f8
	if m.u8(circled + F_OVER_VOID) != 0:
		_place(vm.gs32(G_ROUND))
	m.w16(MotionVM.g(G_HUD), 0)
	for f in fighters:
		m.w32(f + F_OFFER, int(f == circled))
		m.w32(f + F_STATE_TIME, 0)
		show(f, true)


## The first frame of a challenger's window on the bout (FUN_001a88d8 [B03], after Bout.challenged's lock; the track and the banner
## are GameFlow's): both sides lose their input (flag 0x1e, the command budgets, the history), the HUD goes off and, in the fight
## or its hold, the camera watches the player that held the cabinet unless it hangs over a void (the director's mode 8:
## `watched`).  The phases run on under the lock, which each one reads itself.  [C code; C capture camera_scenes1.json]
func challenge_stop() -> void:
	stop_system()
	stop_all(false)
	for f in fighters:
		vm.set_flag(f, 0x1e, 0, 4)
		MotionVM.clear_budgets(m, f)
		MotionVM.clear_history(m, f)
	var f := vm.gs32(MotionVM.G_INCUMBENT)
	if vm.gs16(MotionVM.G_MODE) == BattleLoad.PROFILE_RUN and phase() in [2, 3] and f != 0 and m.u8(f + F_OVER_VOID) == 0:
		watched = f
	m.w16(MotionVM.g(G_HUD), 0)


## sc3_scene_goto on the battle (FUN_00199dc0 [B03] ends its task): nothing of the bout runs any more, the fighters neither (their
## frame counters stand from the goto on), while the held picture dims to the next scene (ScreenFade.hold).  The host stops its
## ticks with it.  [C capture dim_attract1.json]
func leave() -> void:
	left = true


## The Standard ending for the run's last battle (the a3 scene `ending`, EndingScene): the match's end then plays it in phase 0x19
## when the human wins (FUN_001ad488, the result code 5 in mode 1) instead of ending the bout.
func arm_ending(e: EndingScene) -> void:
	ending = e
	ending_over = false


## Game mode 10's demonstration for phase 0x14 (the host arms it before the battle load ends: BattleLoad sends mode 10 there).
func arm_demo(d: EnbuDemo) -> void:
	demo = d


## Phase 0x14 (FUN_001ab3d0 [B03]): the armed demonstration's frame (EnbuDemo.step); its end ends the match for the host's flow
## (the game's next scene, the NAMCO logo: GameFlow.bout_done).  Without one the phase holds.
func demo_step() -> void:
	if demo == null or demo.over:
		return
	demo.step(vm.gs32(G_PHASE_TIME))
	if demo.over:
		match_over = true


## Phase 0x19 (sc3_eventctrl_task_update FUN_0028db38, docs/03 2.4.1 "The ending"): frame 0 the music stops and the bus 4 slider
## goes to 0.9 (EndingScene.frame0); frame 1 creates the event control and the scene's first frame runs in the same pass
## (`EndingScene.start`); from frame 1 the controller's update and after task run each frame, the controller itself first: from
## frame 2 an ended scene (+0xf, 4017) or the human side's Start ends the phase (the music fades out in 2 frames; the staff roll
## follows in 30: the host's `ending_over`).  [C code; frames C capture ending_standard1.json]
func ending_step() -> void:
	if ending_over:                                     # the phase's end ran: a host still stepping the round runs no more of it
		return                                          # (regression: a skipped scene went on once Start was let go)
	var t := vm.gs32(G_PHASE_TIME)
	if t == 0:
		m.w16(MotionVM.g(G_HUD), 0)
		ending.frame0()
		return
	if t >= 2:
		var h := maxi(vm.gs8(G_HUMAN_SIDE), 0)
		if ending.ended() or start_held[h]:
			ending.skipped = not ending.ended()
			ending.finish()
			ending_over = true
			match_over = true
			return
	if t == 1:
		ending.start()
		if step_fighters.is_valid():                    # the fighters' 1ST tasks run after the event's update in this frame
			step_fighters.call()
	else:
		ending.update()
	ending.after()


## Whether the coming `step` is the ending's frame 1: the host's fighter step of that frame waits for `ending_step`, which runs it
## after the event control's init and update (the controller and the event's update task run before the fighters, priority 0,
## the after task after them, 0x15e: the scene's first motion chain sees the first update's clock window, query 4001(0) of the
## motion scripts; with the fighters first it would miss it and the clips 0x3002 / 0x3003 would never start).
func ending_starts() -> bool:
	return ending != null and phase() == EndingScene.PHASE and vm.gs32(G_PHASE_TIME) == 0


## Phase 5's result task at its frame 0, before the scene (sc3_phase5_handler: FUN_001f6d10(1) [B03 0x1f6828] unless
## DAT_00419d1c or the result lock DAT_00419d4c is set or the mode is 0x1b; mode 1's FUN_001a3948 is not ported): BattleText's
## ResultTask, whose init FUN_001f8260 [B03 0x1f7d78] ends the last result task (DAT_0042b7ac) and, for a draw (the result 10 ..
## 12, unless the match code is in RESULT_NAMED_CODES with a winner), starts the DRAW letters (FUN_001f78b8, with the system
## sound 0x1a); else the task of the class 0x4b32c0 [B03 0x4b2cc0], whose init FUN_001f67f8 [B03 0x1f6310] picks the text by
## DAT_00419d13 (`G_NO_HUMAN_START`): set (at the battle's start two players or none, or a mode of Bout.NO_HUMAN_MODES, versus
## 0xd among them) and the mode not MODE_RESULT_SIDES, it keys on entry RESULT_VOICE_ENTRY of the winner's own bank
## (`own_sound`, FUN_0027d1b0(0, winner, 0)) with "<NAME> WINS!!", and in its 53rd or 68th visit (52 / 67 frames later, by the
## winner's fighter id) its step FUN_001f6a68 keys on the system sound 0x18 (FUN_0027ca38: bank 0 sub 1 entry 0x2c with delay 4, the silent dummy,
## docs/05 5.3); else YOU WIN!! with the system sound 0x16 (`key_system`) when the winner is the human DAT_00419dd0 or, in mode
## MODE_RESULT_SIDES, a player's side (+0x22c6 = 0), else YOU LOSE!! with 0x17; 24 frames on, the banner (FUN_001f2120).  The
## task is a child of the battle task, so its init runs in this frame's visit (`text.step`).  [C code]  A winner side -1 (the
## game reads the word before DAT_0041b310) keys on nothing [L].
func _result_text() -> void:
	if vm.gs8(G_SPECIAL) != 0 or vm.gs32(G_RESULT_LOCK) != 0 or vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND:
		return
	text.result()


## The texts' key-ons of this frame (BattleText.sounds) into the round's: the system bank's through `key_system`, the numbers'
## entries (FUN_0027c568: SoundSE.number_keys), the narrator's line, the winner's own bank.
func _text_sounds() -> void:
	for s in text.take_sounds():
		match s.x:
			BattleText.SOUND_SYSTEM:
				key_system(s.y, s.z)
			BattleText.SOUND_NUMBER:
				if vm.gs32(G_RESULT_LOCK) == 0:
					for e in SoundSE.number_keys(s.y, s.z):
						keyons.append(Vector3i(KEY_ENTRY, e.x, e.y))
			BattleText.SOUND_NARRATOR:
				narrator = s.y
			BattleText.SOUND_OWN:
				own_sound = Vector2i(own_slot(s.y), s.z)


## FUN_001ad970 [B03 0x1ad9b0], phase 5's scene.  Without a winner (outside mode 0xf) the length 160 and the director's mode
## 0xb (`victory_view` VIEW_DRAW, the host's), each side's effect groups cleared (FUN_00210690) and both standing effects
## restarted (FUN_00211a70, `standing`).  Else the length
## 355 (445 in an attract bout) and the scene of one side, the winner's (in the modes 0xf / 0x1b the human side's,
## DAT_00419d16): `victory_scene`.  Then, in a player's bout without the result lock, the victory jingle (`victory_jingle`).
func victory() -> void:
	var w := vm.gs8(G_WINNER)
	var mode := vm.gs16(HitReact.G_MODE_ID)
	victory_view = 0
	var f := 0                                          # the jingle's fighter: the winner's (mode 0xf without one the
	                                                    # computer's DAT_00419dcc), 0 for a draw
	if w == -1 and mode != 0xf:
		victory_view = VIEW_DRAW
		m.w32(MotionVM.g(G_HOLD), NEXT_DRAW)
		for fi in fighters:                             # FUN_00210690 on each side, then FUN_00211a70 on both
			if on_effects_clear.is_valid():
				on_effects_clear.call(fi)
		for fi in fighters:
			standing(fi)
	else:
		m.w32(MotionVM.g(G_HOLD), NEXT_WINNER if vm.gs8(G_SPECIAL) == 0 else NEXT_WINNER_SPECIAL)
		var human := vm.gs8(G_HUMAN_SIDE)
		for k in 2:
			if (k == human) if mode in SCENE_HUMAN_MODES else (k == w):
				victory_scene(k, w)
		f = fighters[w] if w >= 0 else vm.gs32(MotionVM.G_COMPUTER)
	if vm.gs8(G_SPECIAL) == 0 and vm.gs32(G_RESULT_LOCK) == 0 and vm.gs8(G_MATCH_CODE) in JINGLE_CODES:
		victory_jingle(f)


## FUN_001ad2c0(f, -1) [B03 0x1ad300], the end of FUN_001ad970 in a player's bout without the result lock for the match codes
## JINGLE_CODES: the jingle by the code (JINGLE_OTHER for 4 / 6 / 0x12 / 0x17, else JINGLE_WIN, or JINGLE_LOSE when one human
## plays and the fighter `f` is not his) and whether the track comes back after it (mode 1: a computer won; the modes
## JINGLE_BACK_MODES always); FUN_001b2b20 [B03 0x1b2b60] plays it at JINGLE_LEVEL straight on the stream (no gate, `track`
## kept) and starts its task (`jingle_task`).  The codes 0x15 / 0x16 (FUN_00304108 on the console's state DAT_0041a1f8 + 0xb019:
## 1 0x155, 0 0x156, 2 0x154) and mode 0x12's FUN_00197520 are console paths: B03 stores the match code DAT_0041970e only as 0 ..
## 5, 0xe and 0x10 (every assignment in the image), so the arcade never reaches them; they play JINGLE_OTHER here.  [C code]
func victory_jingle(f: int) -> int:
	var one_human := vm.gs8(G_NO_HUMAN) == 0
	var id := JINGLE_WIN
	match vm.gs8(G_MATCH_CODE):
		0:
			return -1
		4, 6, 0x12, 0x15, 0x16, 0x17:
			id = JINGLE_OTHER
		5:
			id = JINGLE_CLEARED
		_:
			if one_human and f != vm.gs32(MotionVM.G_HUMAN):
				id = JINGLE_LOSE
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var back := mode in JINGLE_BACK_MODES or mode == JINGLE_ONE_MODE and one_human and f != vm.gs32(MotionVM.G_HUMAN)
	bgm.set_volume(JINGLE_LEVEL)
	bgm.start_file(id)
	jingle_task = int(back)                             # created by the phase code: `step` visits it this frame
	return id


## FUN_001b2a88 [B03 0x1b2ac8], the jingle task's step: once the stream is no longer busy or the phase left JINGLE_WAIT_PHASES,
## the track comes back with the flag (FUN_001a6a80(JINGLE_BACK): from 0 in 180 frames) and the task ends.
func _jingle_step() -> void:
	if jingle_task < 0:
		return
	if bgm.busy() and phase() in JINGLE_WAIT_PHASES:
		return
	if jingle_task == 1:
		bgm.restart(JINGLE_BACK)
	jingle_task = -1


## FUN_001ad970's scene of side `k` (`w` the winner's side): its opponent hidden (FUN_001e1c28(o, 0); phase 1 shows both
## again), both placed again (FUN_001aef88, `_place`: the decision has counted the round, so around the kept midpoint after round 1 too), the side's fighter on its victory script (FUN_001e6540, motion 0x1000 with
## the variant +0x4270: 4 for the result codes 0xd / 0x12 / 0x17 and for a Legend human who lost, whose expression goes back
## to its state's, FUN_001d40b8(f, 0, 0, 1), `on_face`; else 0) and the opponent on 0x2000 (FUN_001e65a0), both
## `special_motion`; the director's mode 10 on the fighter with the record `victory_record_id` (`victory_view` VIEW_VICTORY,
## the host's ThrowCamera.victory_start).
func victory_scene(k: int, w: int) -> void:
	var f := fighters[k]
	var o := fighters[1 - k]
	var variant := victory_variant(k, w)
	if vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND and k != w and on_face.is_valid():
		on_face.call(f)
	var id := victory_record_id(f, o)
	show(o, false)
	_place(vm.gs32(G_ROUND))
	special_motion(f, 0x1000, variant)
	special_motion(o, 0x2000)
	victory_view = VIEW_VICTORY
	victory_fighter = f
	victory_record = id


## FUN_001ad970's victory variant for side `k`'s script (FUN_001e6540's argument, +0x4270, which the motion start clears
## once the script's first run has read it): 4 for the result codes 0xd / 0x12 / 0x17 and for a Legend side that lost, else 0.
func victory_variant(k: int, w: int) -> int:
	if vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND and k != w:
		return VARIANT_LOST
	return VARIANT_LOST if vm.gs8(G_MATCH_CODE) in VARIANT_CODES else 0


## FUN_001ad970's camera record for the scene's fighter `f` (its opponent `o`), from a class by the result code DAT_00419d0e:
## 1 / 2 / 3 / 0xe / 0xf / 0x10 class 1 when the opponent won a round, else 0; 4 / 6 class 5 when `f` won a round, else 3; 0xb
## 7; 0xd / 0x12 / 0x17 8; the others by the round result: 4 (time up) class 5, 1 / 2 (K.O., perfect) by `f`'s life / 240 (1:
## 2, from 0.75: 3, from 0.25: 4, below: 5), any other 2.  The record by the class: 0 a draw (frame counter & 3) + 1 (fighter
## 0xd: 0x13 for the draws 2 / 3; 0xc and 0x15: 2), 1 / 6 / 7 5, 2 7, 3 8, 4 9, 5 10 (fighter 0x15: 9), 8 0 (the director draws
## one).  The code 0x15 (a console path: B03 stores the match code only as 0 .. 5, 0xe and 0x10) takes class 1 when
## `console_state` is 1, else 0.  [C code]
func victory_record_id(f: int, o: int) -> int:
	var c := 2
	match vm.gs8(G_MATCH_CODE):
		1, 2, 3, 0xe, 0xf, 0x10:
			c = int(m.s16(o + WINS) != 0)
		4, 6:
			c = 5 if m.s16(f + WINS) != 0 else 3
		0xb:
			c = 7
		0xd, 0x12, 0x17:
			c = 8
		0x15:
			c = int(console_state() == 1)
		_:
			var res := vm.gs16(G_RESULT)
			if res == 4:
				c = 5
			elif res == 1 or res == 2:
				var r := EeMem.f(m.f32(f + LIFE) / 240.0)
				c = 2 if r >= 1.0 else 3 if r >= 0.75 else 4 if r >= 0.25 else 5
	var id := m.s16(f + 0x2322)
	match c:
		0:
			var n := vm.gs32(G_FRAMES) & 3
			if id == 0xd and n >= 2:
				return 0x13
			if id == 0xc or id == 0x15:
				return 2
			return n + 1
		1, 6, 7:
			return 5
		2:
			return 7
		3:
			return 8
		4:
			return 9
		5:
			return 9 if id == 0x15 else 10
	return 0


## FUN_003046c8 [B03 0x304108, `victory_jingle`'s pick too]: 3 without the console's state block (FUN_003034f8: DAT_0041a7f8 null or
## its count +0xb002 below 1), else its byte +0xb019.  Only FUN_00306738 [B03], a vtable entry (0x4bc5a4) of a console class, writes the
## pointer and the port has no such block, so it reads 3 here [C code; L: the block's state in the arcade].
func console_state() -> int:
	var st := vm.gs32(G_CONSOLE_STATE)
	if st == 0 or not m.has(st + CONSOLE_COUNT, 2) or m.s16(st + CONSOLE_COUNT) < 1:
		return 3
	return m.u8(st + CONSOLE_BYTE)


## The fighter at a round's start (phase 10 FUN_001a93d0: FUN_001d6918 as far as the bout uses it, FighterMotion.round_init;
## the life of FUN_001b13a8 [B03 FUN_001b13e8], which FUN_001b1128 runs for both fighters at every round's set-up (round_life);
## FUN_001e1ed8 the stance motion on channel 0, nothing on channel 1): no result, no damage pool or knockback.  (sc3_life_reset
## FUN_001a1f00, which an earlier port followed here, has no caller in A10 or B03.)
func reset_fighter(f: int) -> void:
	script_reset()
	restart_fighter(f)
	round_life(f)


## sc3_mscript_reset [B03 0x1b70e0] (FUN_001b13a8 and phase 0x1c's restart, before FUN_001e3d88): of what it resets the port
## keeps the light dimming's four entries (FUN_002043f0, the host's `on_script_reset`).
func script_reset() -> void:
	if on_script_reset.is_valid():
		on_script_reset.call()


## The same without the round's life (FUN_001e3d88 / FUN_001d6918 / FUN_001e1ed8(f, 0), the phases 0x1c / 0x1d).  FUN_001e1ed8
## [B03 0x1e1ed0], with the fighter's files in (+0x5360 = 5): its own KH11 (chunk 0 of its file, +0x5264's +0x24; here the table
## `own_kh11` kept, else the table it runs), both channels reset (FUN_001b4020) and the motions 0 / -1.  [C code]
func restart_fighter(f: int) -> void:
	fighter_reset(f)
	m.w32(f + RESULT, 0)
	for a in [0x3a20, 0x3a24, 0x3a28, 0x3a2c, 0x3a30, 0x3ae0, 0x3ae8]:
		m.wf(f + a, 0.0)
	m.w32(f + 0x3ad8, 0)
	stance(f)


## FUN_001e1ed0(f, 0) [B03]: see `restart_fighter`.
func stance(f: int) -> void:
	if m.s32(f + F_FILES_IN) != FILES_IN:
		return
	if own_kh11.has(f):
		m.w32(f + MotionVM.F_KH11, own_kh11[f])
		own_kh11.erase(f)
	for c in 2:
		vm.reset_channel(MotionVM.ch(f, c))
	vm.motion_start(0.0, f, 0, 0, -1, -1, 0, 1)
	vm.motion_start(0.0, f, 1, -1, -1, -1, 0, 1)


## Phase 0x1c (FUN_001aa100 [B03 0x1aa140]): Night Terror, rung out (result 8), flies back.  Every frame places him 6 m from
## the centre along his direction from it, facing it, and the opponent 5 m on the other side facing him (FUN_001e3818, y 0: his
## clip moves him along that circle at most); frame 0 clears the results (FUN_001af820), hides the HUD, starts his motion 0x1000
## (FUN_001e6540(f, 0): pack 0635's stance takes the return in this phase, BATTLE_PHASE_IS 0x1c and id 0x27: SET_VALUE(8, 3),
## flag 49, NEXT_MOTION 0x102f, whose clip rises from 2.2 m under the floor, flies over the ring and sets value 0x28 about 270
## frames on) and resets the opponent to its stance; the host's camera turns about him (ThrowCamera.ring_return_start /
## _step).  Once his value 0x28 is 1 (the script's SET_VALUE(0x28, 1)) both are reset, placed for the round (FUN_001aef88),
## the value cleared, the HUD back, phase 0x1d.  The round is not decided: he is not out.  Frame 0 ends with a cross-fade
## (FUN_0014e368(30), CrossFade) [C code].  Not ported [L]: the sound call FUN_0027cd98 and the effect clears.
## [C capture `nt_ring_vm2.json`, the fighters forced before the load: motion 0x102f and value 8 = 3 from frame 0, the clip's end
## at frame 264, phase 0x1d from frame 265 (266 frames, as the port); his body point's x and y as the port's frame by frame
## (`tests/test_ko_replay.gd` `_ring_return_bout`).]  His ray turns while he flies (0.019 turns by frame 194: his hips 0.85 m
## to the side; the facing and root yaw follow the ray) by the world step's leash (WorldStep.leash, 8 m): the clip's radial
## swing takes the two past 8 m apart, and the leash pulls each toward the other, who is not quite opposite him (about 0.2°
## off), so each pull has a sideways part, about 3 mm a frame, always to one side [C capture + code; regression: the port ran
## no leash and set no distance, docs/06 2 "The flight"].
func ring_return() -> void:
	var k := 0 if m.s16(fighters[0] + 0x2320) == RING_FIGHTER else 1
	var nt := fighters[k]
	var o := fighters[1 - k]
	ring_fighter = nt
	var at := Vector3(m.f32(nt + MotionVM.F_POS), 0.0, m.f32(nt + MotionVM.F_POS + 8))
	var yaw := FightStart.atan2_turns(-at.x, -at.z)
	var dir := at.normalized() if at.length_squared() > 0.0 else Vector3.ZERO
	FighterMotion.put(m, nt, Vector3(EeMem.f(dir.x * RETURN_NEAR), 0.0, EeMem.f(dir.z * RETURN_NEAR)), yaw)
	FighterMotion.put(m, o, Vector3(EeMem.f(dir.x * RETURN_FAR), 0.0, EeMem.f(dir.z * RETURN_FAR)), EeMem.f(yaw + 0.5))
	if vm.gs32(G_PHASE_TIME) == 0:
		keep_midpoint()
		clear_results()
		m.w16(MotionVM.g(G_HUD), 0)
		special_motion(nt, 0x1000)
		restart_fighter(o)
		xfade.start()
		return
	if m.u16(nt + RETURN_DONE) != 1:
		return
	clear_results()
	for f in fighters:
		fighter_reset(f)
	stop_sides()
	_clear_effects()
	_place(vm.gs32(G_ROUND))
	for f in fighters:
		script_reset()
		restart_fighter(f)
	m.w16(nt + RETURN_DONE, 0)
	if vm.gs32(G_RESULT_LOCK) == 0:
		m.w16(MotionVM.g(G_HUD), 1)
	set_phase(RING_RESTART)


## Phase 0x1d (FUN_001ac028 [B03 0x1ac068]): frame 0 shows both, resets them to their stance, clears the results and the round
## flags 0x31 .. 0x34 and places them as a later round (round 2 around the midpoint phase 0x1c's frame 0 kept); the HUD back (the host's cameras: director
## mode 4, the bout's views again), clears the effect groups and restarts both fighters' standing effects (FUN_00210690 x 3,
## FUN_00211a70 x 2) and keys the system sound RESTART_SOUND on; frame 50 the fight.
func ring_restart() -> void:
	var t := vm.gs32(G_PHASE_TIME)
	if t == 0:
		for f in fighters:
			show(f, true)
			restart_fighter(f)
		world_start()                                   # FUN_001dd9f0
		clear_results()
		_round_flags_off()
		_place(RESTART_ROUND)
		key_system(RESTART_SOUND)                         # FUN_0027c480(0xe, 0) [B03], not under the result lock
		if vm.gs32(G_RESULT_LOCK) == 0:
			m.w16(MotionVM.g(G_HUD), 1)
		_clear_effects()                                # FUN_00210690 x 3, then FUN_00211a70 on both
		for f in fighters:
			standing(f)
	elif t == RESTART_HOLD:
		ring_fighter = 0
		set_phase(2)


## FUN_001af820: the round's results cleared (the forced result DAT_005237c8, the winner side, DAT_00419d0e, both fighters'
## result words, the result and its copy); a life whose product with its scale +0x3a00 is negative becomes 0.
func clear_results() -> void:
	m.w8(MotionVM.g(G_WINNER), 0xff)
	m.w8(MotionVM.g(G_MATCH_CODE), 0)
	m.w16(MotionVM.g(G_RESULT), 0)
	m.w32(MotionVM.g(G_RESULT_COPY), 0)
	for f in fighters:
		m.w32(f + RESULT, 0)
		if m.f32(f + LIFE) * m.f32(f + LIFE_SCALE) < 0.0:
			m.wf(f + LIFE, 0.0)


## The copies DAT_0041a640 -> 0x41a650 and 0x41a648 -> 0x41a658 [A10] of the frames 0 of the phases 3 and 0x1c: the fighters'
## midpoint as the last world step left it, which the placement of every later round reads (`_place`).  [C code]
func keep_midpoint() -> void:
	for k in 4:
		m.w32(MotionVM.g(G_KEPT_MID) + 4 * k, m.u32(MotionVM.g(WorldStep.G_MID) + 4 * k))


## FUN_001aef88 with the arguments (-1, -1, -1) as round `r`: both fighters through the host's `place`, which gets the kept
## midpoint (round 1 stands on the stage's start record, a later one around it).  [C code]
func _place(r: int) -> void:
	if place.is_valid():
		var at := MotionVM.g(G_KEPT_MID)
		place.call(r, Vector2(m.f32(at), m.f32(at + 8)))


## FUN_001b13a8's life words: the life +0x3a0c becomes the round's start life +0x3a10, which the bout's set-up wrote once
## (FUN_001a0828: min(max x scale, 240), Legend.max_life; so a 360 maximum starts every round at 240) and the bar +0x3a18 0 (it
## fills in the intro, HitReact.life_update), as in every arcade mode; mode 8 clears both fighters' round wins and fills the bar to 240 x scale
## at once; mode 0xf keeps the life; mode 0x12 gives a computer side (+0x22c6 = 1) the byte of its MODE DATA record (FUN_00198ce8,
## DAT_00419d22's record) x scale and keeps the human's bar full only once the side has a battle counted (+0x39a8, the battle
## load's count BattleLoad.F_BATTLES; at its first battle the bar fills in the intro).  Then the start life is the life, and
## +0x3a20 / +0x4198 / +0x41a0 are cleared.
func round_life(f: int) -> void:
	var start := m.f32(f + LIFE_START)
	var scale := m.f32(f + AttractDirector.DAMAGE_SCALE)
	match vm.gs16(HitReact.G_MODE_ID):
		MODE_NO_CLOCK:
			m.w16(f + WINS, 0)
			m.w16(m.u32(f + MotionVM.F_OPP) + WINS, 0)
			m.wf(f + LIFE, start)
			m.wf(f + BAR, maxf(EeMem.f(scale * AttractDirector.FULL), 0.0))
		MODE_KEEP_LIFE:
			pass
		MODE_MISSION:
			if m.u8(f + 0x22c6) == 1:
				var life := minf(EeMem.f(_mission_life() * scale), AttractDirector.FULL)
				m.wf(f + LIFE, life)
				m.wf(f + BAR, 0.0)
			else:
				m.wf(f + BAR, start)
				m.wf(f + LIFE, start)
				if m.s32(f + BattleLoad.F_BATTLES) == 0:
					m.wf(f + BAR, 0.0)
		_:
			m.wf(f + BAR, 0.0)
			m.wf(f + LIFE, start)
	m.wf(f + LIFE_START, m.f32(f + LIFE))
	for a in [0x3a20, 0x4198, 0x41a0]:
		m.wf(f + a, 0.0)


## FUN_00198ce8(DAT_00419d22): the byte at +0xc of the MODE DATA pool's (*0x41b21c) record DAT_00419d22 - 1 (0x334 bytes each,
## the round's copy indexes it);
## 0 where the pool is not mapped (the arcade's pool stays zero, docs/03).
func _mission_life() -> float:
	if not m.has(MotionVM.g(G_MODE_DATA), 4):
		return 0.0
	var a := m.u32(MotionVM.g(G_MODE_DATA)) + vm.gs16(G_ROUND_SHOWN) * MISSION_RECORD - MISSION_LIFE_BACK
	return float(m.u8(a)) if m.has(a, 1) else 0.0
