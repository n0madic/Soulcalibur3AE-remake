# 06 - Combat logic: algorithms, state machines and tuning constants (EE executable A10)

Status legend: **[C]** confirmed (code read, addresses given), **[L]** likely, **[H]** hypothesis. Struct offsets and the VMs are in `07-fighter-state-and-move-system.md`;
symbol list `docs/data/ee_symbols_combat.csv`, constants `docs/data/combat_constants.csv`. Everything here was derived statically from `sc3game_dec.bin` (load 0x00100000).
This document is incremental: sections marked *(draft)* are partial.

## 1. Global frame/tick model **[C]**
* Logic runs per video frame; all durations are in "ticks" of 1/59.94 s (`DAT_00399570` = tick multiplier 1.0 at 60 Hz, 1.1988 at 50 Hz, set up at 0x12d1d8).
  Gravity constant per tick `DAT_0039957c = 9.8 * dt = 0.1634968` (m/s^2 times frame time, PAL 0.196).
* Round timer clock struct `0x419d88`: `{ticks_per_second (0x3c), h, m, s(@0x419d94 = seconds shown), ticks, overflow, elapsed...}`; `sc3_clock_sub(clock, step)` (0x1ea810) subtracts `step` ticks per frame
  (step 1 in timed rounds, 0 when the round time setting is negative = infinite) and returns 1 when the clock passes zero; `sc3_timer_reset(seconds)` (0x1b0c80) loads it (`DAT_0041a6b4` = round time limit in seconds, negative = no limit; 10 s in the sudden death, `DAT_0041a6f4`, 2.1).
  Limits come from the operator settings block at `0x437ef8..0x437f30` (strings "ROUND TIME <STANDARD>/<VS GAME>/<TRAINING>", "LIFE BAR", "FIGHT COUNT", "DIFFICULTY LEVEL" at 0x4d53b0-0x4d5500): `DAT_00437f14/f28` = round time, `DAT_00437f18/f30 * 0.01` = the life-bar factor: FUN_001a0828 sets each fighter's maximum life
  to `factor x 240` (FUN_001ea9c0, 3.1), so the damage scale `fighter+0x3a04` is `1 / factor` **[C]**.

## 2. Battle phase state machine **[C structure, L names]**
Ported in `remake/engine/round.gd` (`RoundFlow`, 2026-10-30): the intro (length, flag DAT_00422090), the clock and time up,
the round-end decision of 2.1 without the operator / training paths with the winner / loser DAT_00419d1a / 1b (the one side
that took the round, else -1), phase 3's hold (90, 120 after a ring out, 180 with a winner), phase 5's length (FUN_001ad970:
160 frames without a winner, 355 with one, 445 with DAT_00419d1c), its end for the standard scene (the match at FIGHT COUNT
(2) rounds, else phase 10 and phase 1's frame 0, the next round's set-up FUN_001b1128: FUN_001e3d88 / FUN_001d6918 (2.2 "The
fighter's reset"), the results cleared, the life reset, the stance) and FightStart's placement; round time ROUND TIME (40 s; operator defaults, `04` 5); the victory scene of FUN_001ad970
(2.1 "The victory scene": the scene's side FUN_001e6540: motion 0x1000 with its variant +0x4270; the opponent hidden and
FUN_001e65a0: motion 0x2000; channel 1 stopped; the victory camera's record), the result code at the decision and the button
skip FUN_001b0ac0 (from phase 5's frame 10) [C code]. The K.O. replay (phase 4) does not run in the bout's scene 9 [C code, see
below]. Not ported: the other modes' endings [L].
`sc3_battle_phase_dispatch` (0x1a9110) runs `PTR_LAB_00422f90[phase]` once per frame (looping while the handler returns 1) with `_DAT_00419d2c` = frames spent in the current phase.
Phase change: `sc3_battle_set_phase(phase, arg, flag)` (0x1a8d60) sets `DAT_00419d28 = phase`, resets the phase timer to -1 (so the next frame is 0), `DAT_0041a6d0 = arg`.

| phase | handler | meaning |
|---|---|---|
| 1 | 0x1aa8d0 | round intro ("ROUND n / FIGHT" announcer): the camera director's mode 3 `0x220778(P1, 3, ..)` (the great camera, docs/05 3.2; mode 7 in the attract) [corrected 2026-11-23: earlier "spawns announce object"], duration `DAT_00419d30 = 0x78` (120 ticks; 0x9b = 155 in the special mode `DAT_00419d1c = 1..2`); then phase 2. Frame 0 also starts the round call (BATTLE n / FINAL / SUDDEN DEATH / EXTRA BATTLE, then FIGHT!!, `05` 4.5) when `DAT_00419d1c`, the result lock and mode 7 are clear |
| 2 | 0x1aae10 | **fight**: timer countdown, per-mode rules, `sc3_round_end_decide` + HUD update every frame (`0x1af948`, `0x1a8f18`) |
| 3 | 0x1abb68 | round end / KO sequence (slow-motion, result display) -> phase 5 or next; frame 0 starts the K.O. text (`05` 4.5) outside the attract's sub-modes |
| 4 | 0x1ac340 | K.O. replay [C, `03` 2.4.1] |
| 5 | 0x1ade30 | match end: the victory camera and lines, then the dispatch on the result code (next round, next battle, continue, game over, ending, versus select) [C, `03` 2.4.1] |
| 6 | 0x1a9748 (4.3 KB) | stage intro: entrance flags, the director's stage-intro camera, the narrator line at frame 40, the stage's music title; 360 frames (`DAT_00419d30 = 0x168`), Start skips; then phase 7 [C, `03` 2.4.1; corrected 2026-11-22: earlier one [L] row for the phases 4 .. 10] |
| 7 | 0x1a9cf0 | entrances: each flagged fighter's entrance motion for 240 frames, 480 in all (0x1e0), Start skips; then phase 1 [C, `03` 2.4.1] |
| 8 | 0x1ae338 | CONTINUE? countdown 10 .. 0 (90 frames a step); a start with a credit continues, the end goes to phase 9 [C, `03` 2.4.1] |
| 9 | 0x1ae640 | GAME OVER: a 30-frame fade, then scene 0x10 [C, `03` 2.4.1] |
| 0x22, 0x23 | 0x1aa590 [B03 0x1aa5d0] | frame 0 starts the K.O. text (`05` 4.5); no arcade caller found [L] |
| 10 | 0x1a93d0 | reload: loads files when a fighter needs new ones (behind the fade or the curtain, the world stopped), then goes to the phase its caller passed (between rounds, after a continue) [C, `03` 2.4.1]. Between two rounds nothing is to load: one tick at time -1, then its frame 0 sets phase 1 and returns 1, so phase 1's frame 0 runs in the same head and the world never stops [C code + capture, 2026-12-23]; with Olcadan in the bout every round reloads him as another random fighter behind the curtain (`05` 3.3 "Phase 0xa") [C code + capture, 2026-12-23] |
| 0x13,0x14,0x17,0x18 | 0x1ae7b8, 0x1ab390, 0x1ae7c0, 0x1aed78 | 0x14: the demonstration of game mode 10 (one fighter's kata; the console's attract sends it there, no arcade path does: `03` 2.3 "The demonstration on the console") [C code + console capture]; the others demo / scripted events / loading [L] |
Scene id `DAT_00419d1e` selects the game mode (1,2,0xd standard-like, 3, 4..0x1b others; `0xb` event mode, `0x12`,`0x14`,`0x1a`,`0x1b` special) and parametrises timers and rules (0x1a0828..: round time / life settings per scene, see 0x1a0a14 table).

### 2.1 Round-end decision `sc3_round_end_decide` (0x1af948) **[C]**
Inputs: per-fighter result codes `R0 = P1.result (fighter+0x39d8, = DAT_003e1358)`, `R1 = P2.result (DAT_003ff4d8)`; fighter life `L = fighter+0x3a0c` (240.0 max) and life scale `S = fighter+0x3a00`.
Result codes set by `sc3_set_round_result(fighter, code)` (0x1e5cb0; ignored if a result already exists or `DAT_00419d4a != 0`): **1** = fighter was KO'd (life below KO threshold, set in `0x1e5590`), **3** = fighter was ringed out (stage flag 0x33, set in the hit pass 0x1dacc0 and by the ground query), **4** = time up marker (both fighters), **8** = ring-out while in state 0x27, 5/6 = forced win/lose from the operator/demo path (`DAT_005237c8`).
```
round_result = 0
if R0==1 and R1==1:  round_result = 0x0A (DOUBLE K.O.)
elif R0==1 or R1==1: round_result = 1 (K.O.);   if P1.life>=239.5 or P2.life>=239.5: round_result = 2 (PERFECT K.O.);  loser flag kept, winner flag cleared
elif R0==3 and R1==3: round_result = 0x0B (DOUBLE RING OUT)  [also plays a sound via 0x26c270]
elif R0==3 or R1==3: round_result = 3 (RING OUT)
elif R0==4 and R1==4:  # time up
     if P1.life*P1.scale == P2.life*P2.scale: round_result = 0x0C (draw)
     else: round_result = 4 (TIME UP, loser = lower life*scale)
```
(Scene 7 ignores ring-out results; scenes 0x12/0x14 use `DAT_00419d4a=4` in some conditions.) Then `0x1a8d60(3,...)` enters phase 3. The score fields updated afterwards: `fighter+0x39c8` rounds won (`sc3_add_round_win` 0x1e5d48: `+=n`, calls HUD), `+0x39cc` rounds needed to win the match (`DAT_00419d..` per mode).
The end of the function (0x1b0434 .. 0x1b0710; B03 0x1b0474 .. 0x1b0750, read in the machine code, 2026-12-23) [C code], ported in `RoundFlow._decide_match`:
* **The round's sides** `DAT_00419d1a` / `1b`: the side whose opponent kept a result; when neither did (the training's time up) winner side 1, loser 0, so
  phase 3 holds 180 frames there too; after a draw that leaves one side at its needed wins that side, after any other draw none (-1).
* **Sudden death**, `DAT_0041a6f4` [B03 0x41a0f4]: a draw that brings both sides to their needed wins in the modes 1, 2 and 0xd sets it the first time: no
  winner, no match code, so phase 5 goes on to one more round. Its phase 1 takes a round off both sides' wins at frame 0 and calls SUDDEN DEATH (`05` 4.5),
  the clock has 10 s, every hit's and throw's ratio is x 4 (3.3). A second draw is decided: in versus the incumbent's side (`DAT_00419d18`) loses; in the other
  modes, and in Legend at the first such draw, the human wins (the computer when the human's `+0x3a04` is 0); the loser gives one round back. The modes 3,
  0xb, 0xf, 0x19 and 0x1a keep the drawn match.
* **The result's kind**: when the match ends in the modes 1, 2, 4, 0xd and 0x1b, `FUN_001af8d8` [B03 0x1af918] turns the results 0xa / 0xb / 0xc into 1 / 3 / 4.
* **The round number** `DAT_0041a6c8` counts up here, whenever a result was set (not in the attract's early return); its copy `DAT_00419d22`, which the round
  call and the MODE DATA records read, follows at phase 1's frame 0 (`FUN_001aef20` [B03 0x1aef60]). So phase 5 already stands on the next round's number.
HUD strings used: `TIME'S UP!!`, `DOUBLE K.O.!!`, `DOUBLE RING OUT!!`, `RING OUT!!` (0x41d666-0x41d711 and localisations at 0x4209ac..).

**Phases 2 and 3 in detail** (2026-10-30, A10 decompile) [C code]: the fight handler FUN_001aae10 skips everything while
`DAT_00419d4c != 0`; with `DAT_00419d00 == 0` and no round result (`DAT_00419d4a == 0`) the default scenes (and 6) run the
clock: `sc3_clock_sub(0x419d88, step)` with step 1 while the time limit `DAT_0041a6b4` is not negative (else 0). The clock is
`int[13]` {ticks per second 60, hours, minutes, seconds (`0x419d94`), ticks, -, elapsed, ...}: ticks -= step, elapsed += step;
a negative tick count borrows from the seconds (ticks = 60 - |t| mod 60, seconds -= (|t| + 60) / 60), the seconds from the
minutes and the minutes from the hours; it returns 1 when the hours go negative (every field cleared) or when hours, minutes and
seconds are all below 1 and the ticks not above 0. On 1 both fighters get result 4 when neither has one (time up). Then every
frame `sc3_round_end_decide` (above) and the HUD. The decision's tail (LAB_001afe20): `DAT_0041a6e8 = DAT_00419d4a`, phase 3,
the KO sound for a result-1 fighter, the per-fighter results written back (the winner's cleared: for time up the higher
`life x scale` keeps 0, a draw keeps both), and every fighter whose opponent kept a result (`aiStack[fighter +0x2358]`) has its
own result cleared and one round added (`sc3_add_round_win` FUN_001e5d48).  In an attract bout (`DAT_00419d1c` not 0) the tail
stops right after phase 3 with the winner 0 and the loser 1: the results are not written back and no round is added [C code,
2026-11-23; the port added the round and took the real winner before].  Once one side holds its rounds the result code
`DAT_00419d0e` is set (`03` 2.4.1 "The result code"; FUN_001af820 clears it with the results). The round-end handler FUN_001abb68 (phase 3) holds the
round for 0x5a = 90 frames (0x78 = 120 after a ring-out, 0xb4 = 180 when `DAT_00419d1a != -1`) and while either fighter is in a
throw (`+0x238c`); then, for a K.O. / perfect / ring out, phase 4 (FUN_001ac340) when FUN_001b2210 finds a recording to
replay (it walks the record buffer DAT_00419e1c: the K.O. replay), else phase 5 (FUN_001ade30: the flags 0x31 .. 0x34
cleared, the result task (below), the victory scene FUN_001ad970, then after DAT_00419d30 frames FUN_001ad448 decides the next round or the match's
end).  **The victory scene** (FUN_001ad970 [B03 0x1ad9b0]) [C code, 2026-11-23]: without a winner (and outside mode 0xf) the
length 160 and the director's mode 0xb; else 355 (445 with `DAT_00419d1c` set) and the scene of one side, the winner's (in
the modes 0xf / 0x1b the human side's `DAT_00419d16`, so a Legend human who lost has it too): its opponent hidden
(`FUN_001e1c28(o, 0)`; phase 1 shows both again), both placed (FUN_001aef88), its victory script 0x1000 with the variant
`+0x4270` (FUN_001e6540's argument, cleared by the motion start after the script's first run; 4 for the result codes 0xd /
0x12 / 0x17 and for the Legend human who lost, whose expression goes back to its state's by `FUN_001d40b8(f, 0, 0, 1)`, else 0),
the opponent's 0x2000 and the director's mode 10 (the victory camera, `05` 3.2) with a record id from a class: the codes 1 / 2
/ 3 / 0xe / 0xf / 0x10 class 1 when the opponent won a round, else 0; 4 / 6 class 5 when the side won a round, else 3; 0xb 7;
0xd / 0x12 / 0x17 8; 0x15 class 1 when FUN_003046c8 [B03 0x304108] returns 1, else 0 (it returns 3 without a console mode's
state block DAT_0041a7f8, FUN_003034f8, else the block's byte +0xb019; only FUN_00306738 [B03] writes the pointer; a console
code the arcade never stores; ported 2026-11-27, `RoundFlow.console_state`, the port having no block reads 3) [C code]; the others by the round result: time up 5, K.O. / perfect by the side's life / 240
(1: 2, from 0.75: 3, from 0.25: 4, below: 5), any other 2.  Class 0 takes `(frame counter DAT_00399588 & 3) + 1` (fighter
0xd: 0x13 for 2 / 3, an unsigned compare; 0xc and 0x15: 2), 1 / 6 / 7 record 5, 2 7, 3 8, 4 9, 5 10 (fighter 0x15: 9), 8 0 (the
director draws one).  A run's straight win so gets one of the records 1 .. 4, the attract's K.O. by the immortal P1 record 7
(the captured one). At its end it plays the victory jingle FUN_001ad2c0 [B03 0x1ad300] by the match code and the fighter (`05` 5.1 "The battle's
schedule"; ported 2026-11-24, `RoundFlow.victory_jingle`, its task `_jingle_step`). FUN_001ac028 is phase 0x1d, the restart after Night Terror's ring-out return (below; its frame 0 shows and resets both
fighters (FUN_001e1c28 / FUN_001e3d88 / FUN_001e1ed8), clears the results and the flags 0x31 .. 0x34, places them as for round 2,
turns the HUD on and the director to mode 4; phase 2 after 50 frames) [C code, 2026-11-23; it was read as mode 0x12's restart
before]. Slow motion, the camera and the result display of phase 3
(FUN_00278b90, the announcer) are presentation; its BGM fades (FUN_0027dba0) are ported with the other phases' (`05` 5.1 "The
battle's BGM", `RoundFlow.bgm`, 2026-11-23).

**Phase 5's result task** (2026-11-23, A10 decompile; the class's methods from the B03 image) [C code]: at phase 5's frame 0,
before the scene, sc3_phase5_handler starts FUN_001f6d10(1) unless `DAT_00419d1c` or the result lock `DAT_00419d4c` is set or
the mode is 0x1b (mode 1 adds FUN_001a3948). Its init FUN_001f8260 [B03 0x1f7d78] ends the last result task (`DAT_0042b7ac`);
for the result 10 .. 12 (double K.O., double ring out, draw) it starts the draw text FUN_001f78b8, unless the match code is
0xe / 0x13 / 0x14 and `DAT_00419d1a` names a winner; else a task of the class 0x4b32c0 [B03 0x4b2cc0: init FUN_001f67f8
[B03 0x1f6310], step FUN_001f6a68, draw FUN_001f6bc0]. That init reads `DAT_00419d13`, the copy of `DAT_00419d12` the match
reset FUN_001b0e20 [B03 0x1b0e60] takes right after the sides FUN_001af6c8 (1 with two players or none and in the modes 3 /
0xb / 0xd / 0x15 / 0x19, `07` 3.1; the copy outlives the versus match end's change of sides): set and outside
mode 0x15, "<NAME> WINS" (the text of `DAT_0042b728` with the winner's name) and FUN_0027d1b0(0, winner, 0), entry 0 of the
winner's own bank (`05` 5.3); 68 frames later (the fighter ids 2, 0x14, 0x17, 0x1a, 0x24, 0x27, 0x2b, 0x2c, 0x2e, 0x60 .. 0x7f,
0x87 .. 0x89, 0xa0 .. 0xc1, 0xee) or 53 (the others) the step keys on the system sound 0x18 = bank 0 sub 1 entry 0x2c with
delay 4, the silent dummy (`05` 5.3); else YOU WIN with the system sound 0x16 when the winner is the human `DAT_00419dd0` (in
mode 0x15 also when the winner is a human side), YOU LOSE with 0x17 when not. The key-on's frame, the init of a task created
in the same pass, runs in that frame's visit (the scheduler, `05` 4.5) [C code, 2026-11-24; earlier L]; the silent 0x18 comes in
the task's 53rd or 68th visit, 52 or 67 frames after phase 5's frame 0 [C code, 2026-11-24; corrected: earlier "53 or 68 frames
later"]. A draw (the result 10 .. 12, unless the match code 0xe / 0x13 / 0x14 names a winner) shows the letters of DRAW with the
system sound 0x1a instead. Ported: `BattleText` (`RoundFlow._result_text`; the texts, the banner FUN_001f2120 24 frames on, outside
mode 0xc, the DRAW letters, entry 0 as `own_sound`, the system sounds through `RoundFlow.key_system`; `DAT_00419d13` as
`G_NO_HUMAN_START`, copied by `battle_start`; [C code: B03 FUN_001f6310: YOU WIN when the winner's fighter is `DAT_00419dd0` or, in
mode 0x15, its `+0x22c6` is 0]; `test_battle_text.gd`, `test_ko_replay.gd`, `test_viewer.gd`).

**The K.O. replay** (2026-10-30, A10 decompile) [C code]: while DAT_00419d48 = 1 FUN_001b1eb8 records one 0x1320-byte frame
per tick (at most 480) into DAT_00419e1c; FUN_001b2158 stops the recording; phase 4 (FUN_001ac340) plays it back with
FUN_001b2500 under its own cinematic camera. FUN_001b1c08 decides per scene id DAT_00419d1e whether a round records at all:
true for 2, 3, 0xd and 0x19, conditional for 1, true for 8 unless the phase is 3, false for every other scene. The attract bout runs
scene 9 (`Bout._globals`), so nothing is recorded, FUN_001b2210 finds no recording and phase 3 goes straight to phase 5.
B03 detail (2026-11-23, `engine/ko_replay.gd`, ported) [C code]: FUN_001b1c48 [B03] records a player's battle (kind
DAT_0041971c 0) in the modes 2, 3, 0xd, 0x19, mode 1 unless a fighter is Inferno, Abyss or Night Terror (FUN_0022c100) or the
Standard demo flag DAT_0041a1f0 is set, and mode 8 but in phase 3: of the arcade's games the Standard battles but the bosses'
and no versus battle. A frame holds each side's channel motion ids, its state word (+0x3b80, the stun level +0x3a6c, the flags
0x16 / 0x32, value 4; FUN_001b1d70 writes it back; the stun levels 1 .. 3 also come from the charge motions' scripts, `09` 3.1
[corrected: "the only writer of the stun levels 1 .. 3"]), the frame's mirrored commands (sc3_cmd_exec's list: voices, camera 15 .. 17, breath, screen effects 1000 .. 1032,
sounds) and the 87 world matrices packed at 28 bytes (FUN_001c99b0). Playback (FUN_001b2540) interpolates the matrices by the
index's fraction (slerp), re-runs the commands of each new frame, hides a fighter within 0.75 m of the camera, and eases its
speed toward 0.8 a frame (0.5 while the winner holds G); it ends 2 frames before the length. Phase 4's cameras (FUN_0021fc78
with DAT_00419d48 = 3): view 1 is the battle's GameCamera in its side variant (type 6, +0x20 = 6, `05` 2) on the winner's side:
kk = +0x284 / 4 + 1/2 and the winner's +0x278 side choose mx = x1 + dx·kk or x1 + dx·(1 - kk), so the target sits three
quarters of the way from the winner to the loser, the yaw turned 1/8 [C: `work/captures/replay_live3.json`, 0.756 at frame 191]; view 5 is a fresh
AttentionCamera on the winner's pad (+0x148 1 for a human winner; pitch 0.111 - 0.153·r, yaw r, distance 2.8 + r with r
random; under the pad (FUN_001345e8) eye-height mode 3 with its floor 0.5, A / B zoom within 2 .. 3.2, the directions turn it),
and the replay weight eases (0.15 a frame) between them while the winner touches the pad. **Checked** [C capture, 2026-12-23]:
`camera_replay1.json` (`tools/camera_capture.py replay`: a Standard bout won by a K.O., the pad turning, tilting and zooming) holds the
replay's cameras; one step of the port from each frame equals the next on all 386 pairs, views 0, 1 and 5, and the weight to the bit
(`test_camera_director.gd`, `SC3_REPLAY_CAPTURE`). View 0 goes on unseen, and view 1 takes the left and right fighter from it
(`05` 3 "GameCamera"): they changed sides five times in that replay. "REPLAY" blinks on the phase time's bit 3 (B03 0x1aca48 ..: FUN_00190990, the text helpers' reset: the system font's defaults
FUN_0011fc88, `#C` 0xffe0e0e0; FUN_00190a00("$m") sets font 1; FUN_00191018("REPLAY", 600, 40) draws it right-aligned on x 600 at
y 40; FUN_001906e8 sends an ASCII text outside Japanese to the system font (FUN_0011fa78 / FUN_0011eda8), and nothing sets
`$P`, so the pitch is the reset's fixed one [C code, 2026-11-24]); a
human's Start skips it. **The replay's event stream** (phase 6.11, 2026-11-26; ported in phase 6.13d, `KoReplay` [C code; B03 addresses;
corrected: "not ported"]): beside the frames a byte ring at
0x442f48 holds the effects of the recorded ticks (writer FUN_00218d48, 0xff wraps; player FUN_00218ed0, in the playback):

| type | bytes | record -> replay |
|---|---|---|
| 0 | {side, argc, argc x s16} | a script command (FUN_00218e30), replayed mirrored (FUN_002779f0 mirrors a three-argument one) |
| 1 | {kind, side, contact, v} | a hit effect (FUN_00219048 -> FUN_00219088): kind 0 -> FUN_00212490, 1 -> c48, 2 -> 978, 4 -> d68, 5 -> ed0, 6 -> 0x213068, 7 -> 0x212320; 3 nothing (`motion-commands.md` 5) |
| 2 | 2 | FUN_00283fd8 -> FUN_002840a0: [side & 0xf \| (`+0x3a68 >= 2`) << 4 \| the opponent's `+0x238c` bit << 6], [its `+0x3b6c` nibble \| `+0x3b68` << 4]; restores `+0x3a68` as 0 / 2, the opponent's flag 0x1c, `+0x3b6c`, `+0x3b68`; written by sc3_cmd_exec for command 2000 just before its type-0 record |
| 3 | 4 | a voice (FUN_00284158 from FUN_0027b6d8 -> FUN_002841f8): [side \| sub-bank nibble << 4], the entry byte, the pitch as s16 x 1000; played back into the side's voice state (the arrays 0x464860 / 868 / 870), which FUN_0027b6d8 plays while the freeze DAT_00419838 holds instead of picking a line |
| 4 | 1 | FUN_00284290 -> FUN_002842e8: [side \| flag 0x33 << 1 \| (value 9 & 0x3f) << 2]; written for the commands 2008 and 2018 .. 2021 before their type-0 record |
| 5 | 2 | step dust (FUN_00284370 from FUN_001bcec8 / FUN_001bdba0 -> FUN_002843f0: FUN_0029dfa0 [A10 0x29e558]): [side \| (slot & 1) << 1], the surface; the record keeps only the slot's bit 0 and the playback kicks the dust at slot 0 / 1, not at the ankle (21 / 17) that kicked it [quirk] |
| 6 | 6 | a wall crack (FUN_00284460 from FUN_001c0b08 -> FUN_002844b0: FUN_0016f3f0(s16 / 1000, group), sound FUN_0027bd80(0x11, ..)): the group, 1.0 x 1000 (so 0.999 back), the sound's class byte |
| 7 | 8 | a wall break (FUN_00284518 -> FUN_00284598: FUN_0016f460(1.0, group, point s16 / 1023)): the group, the point x 1023 as three s16 (wrapping beyond 32 m) |

The playback's order in FUN_001b2540 [C code]: the frames' matrices into the current arrays, then the hit detection FUN_001b8d58
on them (no layer 6 / 7 rules) and FUN_001bec48 per fighter (with a stage table and a side byte below 2: the ground polygon
under the root's surface and words +0x2c / +0x2e into 0x425d20 / 28 / 30 and the ground point, as FUN_001bed58's start), then,
on entering frame i, the stream records of frame i + 1 in their order, then FUN_001b2518 per fighter (the weapon object
`+0x22d4`'s word +0x6a = 0x10 while value 4 is 2, else 0). The remake: `KoReplay.mirror` / `event` / `late_event` /
`play_event`, `on_restored` = `Bout._replay_restored` (`HitTest.run`, `StagePush.ground_words`), `on_event` = the viewer's
sparks (`HitSparks.replay`), dust (`FootSteps.replay`) and walls (`StageWalls.crack` / `break_at`). The voice
records [C code, 2026-12-24; corrected: "join the frame recorded last", "keep the last pick", L]: FUN_0027b6d8's pick writes the
arrays 0x464860 / 868 / 870 and FUN_00284158 the type-3 record, and only then sc3_cmd_exec mirrors the 2001 command, so each line's
record stands right before its own command, two lines of a side in one frame included; at the playback each 2001 takes the pick
the record before it left. The arrays are 0, 0, 0.0 in the image and nothing resets them: a line without a record before it would
play the last recorded one, at pitch 0 nothing before the first. The viewer picks its lines after the battle step, so
`KoReplay.voice(side, sub-bank, entry, pitch, nth)` puts the record before the side's nth 2001 of the frame; records made while the
recording stands still go into the next frame's (`_late`), and `BoutSound.voice_line` takes the nth pick (`test_ko_replay.gd` `_lines`).

**What the replay leaves live** [C code + C capture, 2026-12-25; corrected: the port held the springs and mechanisms and made no steps]: the
playback restores the matrix slots 1 .. 87 (the engine's bones 0 .. 85), no more.  Under the freeze each fighter's 1ST task (B03 0x1d7288), which
follows the phase's step, runs on them: the spring pass in **mode 1** (`formats/model.md` 5.6: hair, clothes, chains and the weapon's mechanisms swing anew
from the pose shown, at the replay's speed of one pass a tick), the ground measure, the steps and the weapon tip (8.0.10); the helper bones follow the
pose as ever.  A spring reset asked for (`+0x22a0`) waits for the 2ND task, after the replay.  `swing_replay1.json` (`tools/swing_capture.py replay`, a
Standard bout's replay by the phase's time) holds the springs of P1 under it: from each of its 14 pairs of neighbouring frames the port's step equals
the game's within 1.8e-5 m (`test_swing.gd`, `SC3_SWING_CAPTURE` with fighter_0158 / weapon_0568).  Port: `FighterRig.replay_pose` leaves the live bones,
`BoutViewer._swing_frame`, `Bout.world_step` (`FootSteps.replay_frame`); `test_viewer.gd` `_live_checks`.

**Phase 4's presentation** [C code, 2026-11-23, A10 FUN_001ac340; ported in `RoundFlow.ko_replay`]: every
frame FUN_001a1fd0 draws the letterbox, two black bands 640 x 30 at y 0 and y 418 (layer 2, depth -0.4; the skip prompt sits in
the lower one); frames 0 .. 3 set both faces up again (FUN_001d3210); frame 0, unless DAT_00419d4c is set, fades the sounds
(FUN_0027dba0(-1, 0.385, 30, 0), FUN_00278b90(0.8, 4, 20)) and, on the match's last replay (DAT_00419d0e set) when no battle rule
is set or neither side has rule 0x5a, starts the narrator task 0x1b29c0 / 0x1b29f0: its line 0x10 + (rand & 1) (voice.afs
24800 + n), then, once channel 1 (the narrator's, FUN_00277f50(1) false) is free while the phase is still 4,
FUN_0027d1b0(0, DAT_0041b310[winner], 1): entry 1 of the winner fighter's own bank (CHAR chunk 2, bank 0 sub-bank 6 + the
fighter's slot, `05` 5.3 "The fighter's own bank"); the task ends after that, or silently when the phase has left 4 [C code,
2026-11-23; corrected: earlier "FUN_0027d1b0(0, winner, 1)" with the winner's index, the argument is the fighter's pointer, and
"not exported, so not ported"; ported in `RoundFlow._replay_task` (`own_sound`, the host's `narrator_busy`: the viewer's
own narrator channel)]; the task's first run on the frame after its start is [L]; frame 0 also kills the effect tasks of the shared
groups and of both sides (FUN_00210690(pool, 0 / P1 / P2): the task lists of the effect root 0x43f830 + 4 + 4 g, g = 2 side + 4
and + 5, and the side's words DAT_00528b00 + 0x18 side; the remake: `FighterFx.clear_side`, the side's sprite groups and the
inhale's master, with 0 the inhale itself [L: the groups hold no weapon trail]), restarts the standing
effects (FUN_00211a70 [B03 0x211588], also run by phase 5's draw scene, phase 0x1d and every fighter reset FUN_001e3d88 [B03
0x1e38a0] at FUN_001d6918's end: after the effect clears FUN_0020fcd0 / FUN_00204bb0 / FUN_002109e0(side), the aura of the
computer's fighter DAT_00419dcc when the Legend rank DAT_0041a7f0 is 1 .. 4, FUN_0020c588(2, 0.4, class 0x32, 1, -1, colour 2 /
0x70 / 0x48 / 0x88, 0, 0, fighter, set 0x67, flags 0x180000), and by fighter id the eye ribbons of 0xf / 0x27 (FUN_00217de0 x 2)
and 0x26 (Abyss: FUN_00217de0 and the inhale FUN_002e6d50), and 0x18 (FUN_002139e8 x 2); ported 2026-11-24 but 0x18 (not on the
roster), 1014's effect light and the stun aura (`RoundFlow.standing` / `fighter_reset`, `FighterFx.standing`,
`engine/inhale_fx.gd`; `Bout.legend` writes the rank; `formats/motion-commands.md` 5 "1031 / 1032", the same functions as the
commands 1031 / 1032) [corrected: "not ported", "the port keeps no rank"]) and resets both fighters' stage push probes (FUN_001be8a0, `8.0.2` "The probes' reset";
ported 2026-11-23, `RoundFlow.ko_replay`). DAT_00399557 (0 from frame 0, 1 from frame 8) is the main loop's frame-skip
permission. Its end (FUN_001b1d60, then) stops the sounds [C code, 2026-11-23]: FUN_0027ce18 stops the voice group 0x1e
(FUN_00273be8), the voice stream (FUN_002775f8: the stream DAT_005294c0 when above 0, the narrator's line too, never the
BGM's stream 0; corrected 2026-11-23: earlier "every stream") and keys on the system sound 0x35 (FUN_0027ca38: bank 0
sub-bank 4); FUN_0027cd98(side, 2, 0) for both sides stops the side's groups side + 1 / 3 / 5, its stream (FUN_002775a0), its
voice sequence (FUN_00278ae0) and its lip sync (FUN_00284458). Ported as the host's stops (`RoundFlow.stop_system`, `stop_sides` ->
`BoutSound`; the groups each one stops: `05` 5.1 "The voices"), and in every phase that calls them [C code, 2026-12-24; corrected: only
phase 4's end]: FUN_0027c860 [B03; A10 FUN_0027ce18] at phase 6's end, in phase 7's frame 0 and at the ends of phases 3 and 4; FUN_0027c7e0 [A10
FUN_0027cd98] for both sides in phase 1's frame 0 and at the ends of phases 3, 4 and 0x1c; phase 0x1d's frame 0 keys on the system sound
0xe. The two states [C code, 2026-11-23]: FUN_00278ae0 (with the side's vtb loaded, +0x12c) sets all 24 slots of the
side's sequence block 0x53c698 + 0x130 side to {countdown -1, voice id 0, variant 0, fighter 0}; FUN_00284458 runs FUN_00283fd0
on both of the side's lip-sync channels (0x465d60 / 0x465e90 + 0x4c side), which puts a loaded channel (state +0x3c not 0) to
state 1 at time +0x34 = 0, as at a line's last frame; the system sound 0x35 is keyed on after the stops (`RoundFlow.key_system`,
the viewer plays it after its stop; ported 2026-11-23: its entry is the system bank's 56-sample dummy, `05` 5.3). Frame 0's BGM fade is ported (FUN_0027dba0: the level DAT_00464e40 ramping to
the target DAT_00464e44 by DAT_00464e4c a frame, `05` 5.1 "The battle's BGM", `RoundFlow.bgm`, 2026-11-23), and so are its
sliders (2026-11-24): FUN_00278b90(0.8, 4, 20) ramps slider 4, the stage's loop voices on bus 11, and FUN_001a8eb0(1, 1, 1) sets
the sliders 1 .. 3 (`05` 5.1 "The buses and sliders", `RoundFlow.SLIDER_REPLAY`; corrected: earlier "bus 11's voices are not
decoded, not ported"). Phase 5's frame 0 fades the same way (the BGM to 0.427, slider 4 to 0.8, the sliders (1, 0.8, 0.8)) and
the battle load (FUN_001a8b10 with profile 2) sets slider 4 to 0 at once (FUN_00278b90(0, 4, 1)) and the BGM's level to 0.

**Night Terror's ring-out return** (phases 0x1c / 0x1d, 2026-11-23, B03, ported in `RoundFlow.ring_return` /
`ring_restart`) [C code]: Night Terror's state 0x27 (his script, on a ring-out) gives result 8, and `sc3_round_end_decide`
then enters phase 0x1c with no round result. FUN_001aa100 places him (P1 if P1's id is 0x27, else P2) on **every frame** of the
phase 6 m along his current direction from the centre, y 0, facing the stage's centre (atan2(-x, -z)), and the opponent at
-5 m along it turned half a turn from his facing (toward him) [C code; corrected 2026-11-23: earlier "frame 0 places"]; frame 0 clears the results
(FUN_001af820: DAT_005237c8, the winner 0xff, DAT_00419d0e, the results, a negative life to 0), turns the HUD off, starts his
motion 0x1000 (FUN_001e6540(NT, 0)) and resets the opponent; the director shows view 5 alone, an AttentionCamera with pitch
-0.022222223, distance 7 and target (x, 1.5, z), its yaw dir - 0.027777776 turning by 0.1° a frame. When his value 0x28
(+0x25c4) reads 1 the phase clears the results, resets and places both by the round number, clears the value, turns the HUD on,
returns the director to view 0 and enters phase 0x1d. Nightmare's pack (0635), which Night Terror plays, holds the return in
its stance 0x1000: BATTLE_PHASE_IS 0x1c sets value 8 to 3 and, for id 0x27, flag 49 and motion 0x102f, whose clip rises from
2.2 m under the floor, flies over the ring and sets value 0x28 about 270 frames on [C data; the port, `shot_ring`: with the
per-frame placement he stays on his 6 m circle at y 0 and phase 0x1d follows]. The ring-out flag 0x33 (+0x23a3) is written
only through the flag functions (FUN_001b3870, a motion record's masks, SET_FLAG), so the motion change of frame 0 puts back the
snapshot of the motion that set it [C code]. **Live checks** (2026-11-23, `work/captures/nt_ring_out4.json`,
`nt_ring_vm1.json`) [C capture, invalid for the flight]: no natural ring-out of Night Terror was reached in an attract bout
(with `tools/pad_script.py` scenarios placing him beyond the edge: Clock Tower's ring-out wall holds him at x = 8.07, and on
stage 0, whose ring-out ground starts 8.6 m out, he is moved back to about 7.8 m during the intro), so his ring-out flag was
written by PINE at fight frame 120 of an attract bout on stage 0 forced to "Mitsurugi against Night Terror". The game gave
result 8 and phase 0x1c with no round result and placed him at (-6, 0, 0) from (-1.36, 0, 0), the opponent at (5, 0, 0.1), as
ported; but the forced ids had been written after the attract had loaded its own pair (`nt_ring_vm1`: the resource words
+0x2322 are Zasalamel 0x24 and Setsuka 0x22, the KH11 files a5 656 and 652), so "Night Terror" ran Setsuka's stance there:
her motions 0x1002 (151 frames, his 6 m circle) and 0x1001, no value 0x28, and the attract director ended the bout in this
phase. **The flight** (2026-11-24, `work/captures/nt_ring_vm2.json`, the fighters forced before the load: P2 Night Terror with the
resource word 0x27 and Nightmare's pack a5 635, P1 Mitsurugi; the flag written at fight frame 120) [C capture]: phase 0x1c from the
next frame, his value 8 = 3 and motion 0x102f (264.29 frames) at its frame 0 (the phase step runs before the fighters' tasks, so the
stance's branch runs in the same frame); his body point (the current array's slot 1) 6 m out along his ray and 2.22 m under the floor
at frame 0, 8.89 m out and rising from frame 3, 4.15 m up at frame 194, back on the 6 m circle by frame 250; the opponent's 5 m
opposite; his position word +0x4420 swings up to 3 m about the ray from frame to frame (the placement clears the clip players' root
words, so the movement adds the clip's whole root offset each frame) while the body point is smooth; his facing and root yaw follow
the ray, which turns 0.019 turns (6.7°) by frame 194; the clip's end at frame 264 sets value 0x28 and phase 0x1d follows from frame
265, the fighters at the round's start places (round 2's around the midpoint). The port matches the motion, value 8, the 266 frames
and the body point (x and z within 1 cm, y within 1 mm; `remake/tests/test_ko_replay.gd` `_ring_return_bout`, the VM check of
`remake/tests/test_motion_vm.gd` on the capture: 234 steps, no motion, value or flag difference outside the phase changes). Not the
root: the clip player's root words carry no sideways part (+0x60 x = 0 in every captured frame, the world delta +0x70 along the
facing), and the facing the placement writes equals the exact atan2 of the last frame's position (within 1e-8 turns, so
FUN_00100c28's VU0 atan is not the cause) [C capture]; the position word at the frame's end lies 6 m out plus a radial swing (3.3 ..
8.9 m) and about 3 mm (1 .. 9 mm) off the last ray, always to the same side, which the placement then follows [C capture]. **The ray
turns by the world step's leash** FUN_001e6210 (B03 0x1e5d28; "Position integration" below): the swing takes the two more than 8 m
apart, the leash pulls each toward the other, and the two are not quite opposite at the frame's end (about 0.2° off the line through
the centre in the capture), so each pull has a sideways part [C capture + code; the port, which ran no leash and left its distance 0,
follows the game's ray with it: z 0.84 m to the side at frame 194 as the game's 0.85] [corrected 2026-11-24: earlier "[H: a sideways
part of the clip's root the port drops]", then "the step of the frame that moves him sideways is not found"].

**The round intro** FUN_001aa8d0 (phase 1) [C code]: at its frame 0 the fighters are reset (FUN_001e1c28) and its length
DAT_00419d30 is set, 0x78 = 120 frames, or 0x9b = 155 with DAT_00419d1c = 1 .. 2 (the attract demo: `motion_world2.json`
reads 155); at frame 3 DAT_00422090 = 1, from length - 5 on 0 (FUN_0019e510 / FUN_0019e520; DAT_00422090 is the credit
overlay's gate, `03` 2.4 "The gate"); at the length phase 2. In the attract capture both fighters start motion 6 at the intro's frame
150 (= length - 5): their stance script does it (the VM run from the captured frame 150 starts it), on the fighter flag 8,
which only the demo scene's code sets (FUN_0028dda8 from phase 0x17's handler, FUN_0028ec00 a task method, FUN_0028fb48) [L]:
an attract-only intro pose. FUN_00220778 is the camera director's mode setup (mode 3 the great camera in a player's bout, mode 7
in the attract; `05` 3.2 "Mode 3"), not a motion start.

**The battle table** `DAT_0041a664 -> 0x426bb8` (A10; **0x4265b8** in B03, same bytes) is initialised data of the executable, not
a file: 0x00 the slow-down rates per stance class (`MotionVM.SLOW`), from 0x48 the knockback / juggle rows (0x10 per mode, and
0x90 per knockback kind 1..3 read by FUN_001e7188 at +0x6c .. +0x7c), from 0x338 the guard-impact contact windows (s16 pairs, 0x80
per group); zero from 0x440. The remake's viewer filled only the contact windows, so the knockback rows read 0 (2026-10-30).

### 2.2 Fighter reset per round **[C]**
`sc3_fighter_init_round` (0x1aee10): slot, opponent index, the screen anchor of the player's text `fighter+0x2350 = 140.0 (P1) / 500.0 (P2)`, `+0x2354 = 16.0` (pixels: the
debug / status strings `#C$P0%4s...` of FUN_0011f6c8 and FUN_00138658 are printed there; not a world position) [C].  The life is set by the round start `FUN_001b13a8` [B03 0x1b13e8] (from `FUN_001b1128`), per game mode `DAT_00419d1e` [C code]: by default the life `+0x3a0c` = the start life `+0x3a10` and the bar `+0x3a18` = 0; mode 8 also clears both fighters' wins `+0x39c8` and sets the bar to `max(+0x3a04 x 240, 0)`; mode 0xf keeps both; mode 0x12 gives the computer (`+0x22c6` = 1) `min(FUN_00198ce8(DAT_00419d22) x +0x3a04, 240)` as life and start life with the bar 0, the human the start life and the bar = the start life only while its battle count `+0x39a8` (the battle load's `FUN_001aa808`, `03` 2.4.1) is not 0.  Then the start life = the life and `+0x3a20` / `+0x4198` / `+0x41a0` = 0.  The modes 8, 0xf and 0x12 are never stored in the arcade (`03` 1), so every arcade round starts at the start life with the bar 0: in the Legend mode the maximum life (`04` 2.2.2) [C code + capture].  `sc3_life_reset` 0x1a1f00 (`min(240, 240 x scale)`) has no caller [C]; the earlier text named it as the round's reset (corrected 2026-11-22).

**The fighter's reset** `FUN_001d6918` [B03 0x1d68f0] (2026-12-12) [C code, B03 0x1d68f0 and its callees]: run through
`FUN_001e3d88` [B03 0x1e38a0], which first zeroes the frame counters `+0x4384` / `+0x4388`, by every round's set-up (phases 1, 6
and 7 at their time 0, phase 10's reload, the K.O. replay, the battle load's VS set-up) and the spawn; without the fighter-info
record `+0x234c` it stops there.  In order: the eased vectors `+0x44a0` / `+0x4460` / `+0x44c0` / `+0x44f0`, the tracked point
`+0x3b20` and the 8 points `+0x1dc0 + 0x30 k` at (0, 0, 0, 1), `+0x438c` 0, `+0x3b30` 1, the matrix `+0x43e0` the identity,
`+0x1d98 .. +0x1da4` 0, the contact block `+0x1f30 .. +0x200f`, `+0x3c04`, the loops `+0x45b4` / `+0x1e90`, the springs' reset
request (`FUN_001e8f60`, `formats/model.md` 5.6); `FUN_001d6800`: every status flag cleared through the flag setter (its side
effects too), both channels' restore masks, the opponent's deferred flags (`FUN_001b3a30`), the gauge words `+0x26a4 .. +0x26cc`,
the 14 blend channels at 0 with rate -1 but channel 13 at 1, `+0x2098` and the stun word `+0x3ad0` -1; the pose layers' yaw
`+0x94`, the world words of `FUN_001e3b00` / `FUN_001e35b8` / `FUN_001d90d0`, both channels' event lists (`FUN_001b3688`), the
guard words; the stun's reset `FUN_001e8220` (value 0x13 0, the ability block `FUN_001e85e0`, the hit level `FUN_00210918`, the
gauges `+0x26cc` / `+0x26bc` -1); status flag 0x1f; the **status values** 0xb 0, 0 / 1 1, 3 / 4 / 2 0, 7 / 8 1, 9 / 10 / 0x12 /
0x1d / 0x22 / 0x11 0 (mode 0xf), then 0x22 by the fighter id (0x31: 1, 0x98: 5, 0x29 .. 0x2c: 4) and 0x21 0 but for Tira (her
mood, `05` 5.4); the **blend channels** 4 / 3 / 5 at 1 (5: the followed point's ease) and 9 / 10 at 0, all at once; the look's
rates `+0x1d84` / `+0x1d88` from the weight; the weapon slots' scales and the first two rows of `+0x1660`, `+0x4270` 0, the byte
`+0x22c5` 0; in a running game (the profile `DAT_00419d02` 1) channel 7 the weight share (1 against an opponent not loaded) and,
with a face pack, the face set up again (`FUN_001d31e8`) on expression 1 held (0 in the battle scene 8) and `+0x3dbc` 0; both
lip-sync channels stopped (`FUN_00283ea0`), the hands on shape 0 (`FUN_001e7830`); for a
class (record byte 7) other than 6 command 48's words `+0x400c` 0.35 and `+0x4010` 1; the command budgets and the input history
emptied (`07` 6.6); the words `+0x20a4`, `+0x438c`, `+0x3a24`, `+0x3a20`, `+0x4374`, `+0x437c`, `+0x3a98`, `+0x4394`, `+0x4390`
0, `+0x3d90` 1, the s16 `+0x1d80` 0 and `DAT_005239d8` 0; `FUN_001eb338` sets the side's `DAT_00523d58` (a sliding HUD text,
`FUN_001eb3e0`) to -1; `FUN_001e3d88` then clears the side's effect groups, restarts its standing effects (2 "Phase 4's
presentation") and clears its voice sequences (`FUN_00278a68` [B03 0x2784b0]), none of the three for a class-6 fighter.  The battle load's VS set-up writes
the values 7 = 0 / 8 = 3 just before it, so they read 1 / 1 after it until the VS clips write 0 / 2 [C capture `vs_load1.json`
at the counter's 0].  **Checked** [C capture, narrow]: the status values above, the blend channels 3 .. 7, 9, 10 and 13 with
their rates, flag 0x1f and the stun word equal the game's on the three reset frames `ai_standard1.json` holds (phases 6, 7 and
1 at time 0, two fighters without a class 6 or a special value 0x22; `test_motion_vm.gd` `_reset_capture`, which spoils the
words first); the other flags (some set again at once by the motions the phase starts) and words stay C code.
The port: `FighterMotion.round_init` (`RoundFlow.fighter_reset`, `KoReplay`, the spawn; `test_motion_vm.gd` `_reset_unit`).  Not
ported: `DAT_00523d58`, the words `+6` of the objects `+0xec0` / `+0xec4`, `FUN_00148c70` (the pad library's word of the port
`+0x22c2`) [corrected 2026-12-12: earlier the port reset only the counters, flag 0x1f, value 0x21 and the budgets].

### 2.3 Start positions **[C, code + emulator]**
The fighter's world placement is `fighter+0x4420` (root position x, y, z; the floor height in a bout), `+0x4450` (a copy that the pose
update later moves to the body centre: y about 1.1 in a bout; the wind samples it) and the facing `+0x43d4` (turns, `atan2(Z.x, Z.z)` of
the root slot). All placements go through FUN_001e3818 `(x, y, z, facing, fighter)` = FUN_001e3670 (position: `+0x4420 = +0x4450 =
(x, y, z)`, `+0x3d70 = (x, y + 1.2, z)`, velocities `+0x4390/+0x4394` and the per-limb state `+0x820 + 0xb0 k` cleared) + FUN_001e3738
(facing: `+0x43d4`, `+0x43d0 = +0x43d8 = 0`, `+0x439c = facing + +0x16f4`).

**The stage start record** [C code, B03, 2026-11-03]: `FUN_001aef88` (`row = DAT_0041968c`, the stage id byte, or `0x25 + layout` for the labyrinth's layouts) returns `0x422a20 + 0x14 * row` **without bounding the id**, and the table holds 40 rows (ids 0 .. 39 and the labyrinth's 0x26 / 0x27). For the console-only arenas (stage ids 40, 41, 48 .. 51; a4 slots 674, 688, 750, 764, 778, 792, which no select cell or arcade route reaches) the game would therefore read the bytes of the tables that follow as the record (zeros for 40 / 41, 100.0 floats and an angle of 85.0 for 48 .. 51): there is no record to port, and the remake places those arenas with `FightStart.place(-1)` (the usual record: angle 0.5, centre at the origin, `DEFAULT_START`), the fighters `HALF` either side of the origin facing each other.

**Intro placement** FUN_001a7b58 (called for both fighters when the round intro is set up, FUN_001a7e30): when the fighter's intro
resources are ready (`sc3_fighter_ready(f, 1)` 0x1d60c8) the start comes from the **per-character intro table** `0x422390`:
16 bytes `{x, y, z, facing}` per (character, side), index `((id - 1) * 2 + side) * 0x10` with `id` = the resource id `+0x2322`
(ids above 0x30: `id - 0x11`; Olcadan, fighter id 0x25, uses his fighter id); otherwise a default: `x = -0.47 / +0.47`, `y = 2.15` (`12.15` when `fighter+0x2334 == 0`), `z = 0`,
facing P1 0, P2 `DAT_004c2204` (-0.0). The table rows put the two fighters 0.7-1.2 m apart at `y` 2.03-2.15 and `z` -0.13..-0.76 with
small facings (-0.42..0.38 turn); rows 0..62 (ids 1..0x30 and 0x41..0x4f) hold 42 filled rows; the rows of ids 10, 16, 19, 24, 25,
27-29, 31-33, 39-47 and 0x49 are zero. The B03 attract-demo capture
(`work/captures/wind_attract1.json`, stage 25) shows exactly these values in `+0x4450` for 110 frames of the intro: P1 (id 35)
(-0.39, 2.10, -0.21), P2 (id 23) (0.36, 2.03, -0.13) [C]; the round-start capture (`work/captures/start_attract1.json`, stage 2)
shows the default first (P2 at (0.47, 12.15, 0), then (0.47, 2.15, 0)) and the table rows of ids 36 and 6 from counter 24 on [C].

**Bout placement** FUN_001aef88 `(player = -1 both / 0 / 1, distance = -1 default / 0..3, facing offset = -1 none / 1..6)`, called by the
round set-up FUN_001b1128 (timer reset, then the placement when `DAT_00419d02 == 1`), by the phase handlers FUN_001ac028 (placed as a
later round), FUN_001aa100, FUN_001ad970 (one side at a time) and FUN_001ae338, and by the event script VM (FUN_00174e18):

```
S = stage start record (0x423020 + 0x14 * index): {f32 angle (turns), cx, cz, rx, rz}; index = stage id (DAT_00419c8c),
    stage 16 (Grand Labyrinth) layouts 1 / 2 -> rows 0x26 / 0x27
if round == 1 (DAT_0041a6c8) or game mode 7 / 8:   o = (0, 0); a = S.angle         (mode 0x12 with FUN_00198e40: a = +-0.25, fixed set-up)
else:  o = kept midpoint of the fighters (DAT_0041a650 / 658, copied from DAT_0041a640 / 648 on frame 0 of the phases 3 and 0x1c) - (cx, cz),
       clamped into the ellipse (rx, rz) (rz <= 0: the circle rx);  a = 0
a += (o != 0) ? 0.5 - atan2(o.x, o.z) : 0.5
d  = 1.7 (half distance; 1.36 when the battle kind DAT_00419d1c is 1 or 2; distance argument 0 / 1 / 2 / 3 -> 0.48 / 0.8 / 1.5 / 2.5)
for side s in (P1 = -1, P2 = +1), i = 0 / 1:
    the side's flags 0x33, 0x31, 0x32, 0x34 off (sc3_set_flag(f, n, 0, 0xf): ring out, the water, the K.O. pose, 0x34)
    x = cx + o.x + s d cos(a),  z = cz + o.z + s d sin(a)        (FUN_00100ae0(a, &sin, &cos), see model.md 5.6)
    if |x| > 30 or |z| > 30:  x = -s d, z = 0
    y = highest floor of three probes 0.1 m around (x, z) (FUN_001c2980 -> FUN_001c28d8, mode 0), 0 if below -0.5
    facing = 0.25 - a + 0.5 i + offset (1: P2 +0.25, 2: P1 +0.25, 3: P2 +0.5, 4: P1 +0.5, 5: P2 -0.25, 6: P1 -0.25)
             + 0.5 when the side's training option 0x4f is set (start with the back turned) [L]
    FUN_001e3330: the put FUN_001e3188 [A10 0x1e3670] and the facing FUN_001e3250
```

**The kept midpoint** [C code, 2026-12-23; ported: `RoundFlow.keep_midpoint`, `_place`]: the copy is made when a round is decided, so a later round, the
victory scene (the round's number is counted at the decision, 2.1, so after round 1 too; capture `ai_standard2.json`: phase 5's first places equal round 2's) and
Night Terror's restart stand around the place where the fight ended, not where the fighters moved after it; the port took the midpoint at the moment of the placement, and round 1's victory scene stood around it too.

The flags' clear in the placement itself [C code, B03 FUN_001aefc8, 2026-11-26] matters where no phase 4 / 5 runs between two
rounds (training): with flag 0x32 of a ring out left on, the stance's script takes its ring-edge branch on the round's first
frame, its point query 0x7d2 reads the last round's pose (the matrix arrays are not moved by the put) and the fighter falls
back to its ring-out spot (the port did this before `FightStart.put_side`; `tests/test_start.gd`).

Stage start table (`index: angle`, all other rows angle 0.5; centre (0, 0) except row 0x18 (Silk Road Ruin) `cz = 1.0`; `rx = 0.1`
everywhere, `rz` 0.1 or 0): 0x00 0, 0x01 -0.25, 0x02 0.375, 0x08 0.25, 0x09 0, 0x0d 0, 0x0e 0.5278, 0x0f 0.3333, 0x15 0, 0x17 0, 0x18 0,
0x1d 0, 0x1f-0x22 0, 0x27 0.25 [C]. Rows beyond 0x27 are other data: stage ids 38 and above have no start row and are not fought on [L].
So in the first round the fighters stand 3.4 m apart through the stage centre along `angle + 0.5` turn, facing each other (stage 25:
`a = 1.0`, P1 at x = -1.7 facing +x); later rounds start around the previous round's midpoint, at most 0.1 m from the centre.

The start floor [C code B03 FUN_001c2958 / FUN_001c28b0 / FUN_001bb0c8, C capture]: FUN_001c2980 (B03 FUN_001c2958) probes
(x + r, z) and (x - r/2, z -+ 0.8660254 r) with r = 0.1 and keeps the highest answer. Each probe (FUN_001c28d8, B03 FUN_001c28b0)
asks the collision table (FUN_001bb0f0, B03 FUN_001bb0c8; without a loaded table FUN_001bea68: 0 inside +-15 m, else -40): the
column of x, the cell of z in the column's floor range, then the **first** polygon of the cell's list that holds (x, z), is not
kind 3 and, in mode 0, not surface class 12 (ring-out) or 4 (water); its height is its plane under the vertical line +-100 m
(vertex 0's y when +0x1c & 0xf). No polygon: -40. So the probe is not "the highest polygon over the point": the floors of the
list come first, a higher polygon after them is not seen. The capture of the attract bout forced onto stage 14 (a4 0250, where
a polygon lies 14 m above the ring; `work/captures/drop_14_0.json`, 2026-11-21) has both roots at y = 0.004 from the bout's first
frame, the port's answer (`FightStart.start_floor` on `StagePush.floor3`).
The battle kind `DAT_00419d1c` is set by FUN_001b16c0 `(kind, ..., game mode, ...)`: 0 for normal battles (FUN_0019e9e0), 2 for the
attract bout (game mode 9, FUN_0019f0a0), 5 for the demonstration (mode 10, FUN_0019f238, which has no caller: dead in the arcade, `03` 2.3, 2026-11-21), 1 from FUN_0019ef48, 6 while the attract
scene is set up (FUN_0019b9e8) [C]; so arcade fights start 3.4 m apart and attract bouts 2.72 m.

**Emulator check** (2026-10-17, `tools/wind_capture.py` with the root position, facing, battle phase and round, B03 attract bout,
stage 2 Clock Tower, round 1, `work/captures/start_attract1.json`, 1687 frames) [C]: the placement runs when the battle phase becomes
1 (counter 127, after the character intros of phase 0); from counter 129 to the fight (phase 2 at counter 156) the fighters stand at
P1 (-0.961665, -0.02, 0.961665) facing 0.375 and P2 (0.961665, -0.02, -0.961665) facing -0.125 = the formula with `a = 0.375 + 0.5`,
`d = 1.36` and the floor y = -0.02 (equal to `remake/engine/start.gd` within 1e-6 m; P1 stood 1 mm off for the first two frames of
phase 1). Retaken 2026-12-23 with another pair (900 frames) [C capture]: both stand on the placement exactly on the phase's first
frames; then a stance can sway on its clip's root motion, P2's by up to 18 mm within the phase, so the check (`test_start.gd`)
takes the phase's first frames, not its last. This confirms the sin / cos order (swapped, P1 would stand at (+0.96, -0.96)) and the facing formula; `atan2(o.x, o.z)` of
later rounds is still from the other callers of the helper [L] (the attract demo plays one round), and the normal half distance 1.7 is
from the code only (no arcade fight was captured).

## 3. Life and damage *(draft)*
### 3.1 Life **[C]**
`life = fighter+0x3a0c` (float, 0..240.0; the engine clamps with `(240 < v) ? 240.0 : v` idiom `0x43700000`), life fraction = life/240 everywhere (AI, HUD, results).
KO threshold `+0x3a14` is 0 (`0x1a7b18`: `damage_scale * 0.0`). `+0x3a18` = displayed (lagging) life bar: moves toward `life` by 1/tick (5 while battle rule 0x53 is on for either side, 2.4 / 7.2 / 10 in some scenes) - `sc3_life_update` 0x1e5590 (below).
Damage application (`0x1e59c8`, `sc3_apply_damage_pool(fighter, percent, mode)`):
```
amount = min(pool(+0x3a20), pool_total(+0x3a24) * percent/100)
life  -= amount * damage_scale(+0x3a04)          # damage_scale = 240 / maximum life = 100 / life-bar option % (1.0 normally)
pool  -= amount;  applied_total(+0x3a2c) += amount;  share(+0x3a30) = min(1, percent/100)
fighter.hud_events(+0x3a1c) |= 1 << (opponent.hit_class == 3 ? 2 : opponent.hit_class == 0 ? 3 : 1)    # HUD event bits 1..3, 6 = heal (0x40)
                                                 # (0 at each frame's head, FUN_001eadc8; bit 0 = the ring out, 05 4.4)
```
Healing (`0x1e5be0`, `0x1e5590` case 2): `life = min(240, life + n * damage_scale)` (heal events set `+0x3a1c |= 0x40`).
The maximum life is set by FUN_001ea9c0(`max`, `fighter+0x39e0`) **[C]**: `+0x3a08` = max(0.01, `max`); `max` >= 1e6 means
infinite life (`+0x3a00` = 1, `+0x3a04` = 0), otherwise `+0x3a04` = 240 / `max` and `+0x3a00` = `max` / 240. The life itself
always runs 0..240 and the scale shrinks the damage (`+0x3a00` turns life into the "real" amount for the AI's life comparisons).
The attract demo runs with infinite life. At fight frame 1200 its director FUN_001a7538 gives P2 a maximum of 240 and life 1.0,
so P2's next hit ends the round **[C]** (`09` 9.1).

### 3.2 Base damage **[L]**
The attacker's current *attack data record* (0x58 bytes, `defender+0x3b50` points to it during the hit pass) gives `base = (s16) record[+0x3a]` (`0x1dacc0`: `+0x3a20 = +0x3a28 = float(record.s16[0x3a])`). Observed range in a5/0608: 0..80, typical 18-40 (jab 20, strong attacks 30-60) on the 240 scale. Record fields identified statistically (a5/0608, 207 records) and by code use:
| +off | meaning |
|---|---|
| 0x00 u64 | hit-zone mask: which attacker volumes may hit (bit set = zone); tested against the contact lists at `defender+0x3df0` (`0x1da030`) |
| 0x32 u16 | **attack flags** (bit0 hits standing, bit1 hits crouching, bit2 hits downed, bit3/bit4 blockable standing/crouching, 0x100 unblockable, `&0x18 == 0x18` throw-like); full table in `09` section 2 |
| 0x34 u16 | hit height / kind 1, 2, 4, 8, 0x10 (+0x20): the guard-impact pairing needs equal values |
| 0x36 / 0x38 s16 | active window start / end frame of the motion (e.g. 14..15 for a jab) |
| 0x3a s16 | **base damage** |
| 0x3c / 0x3e / 0x40 s16 | **stun frames** (literal ticks): #0 heavy/down hit (types 5, 7), #1 normal hit (types 4, 9), #2 guard (type 1); 0x42/0x44/0x46 = the same for hit class >= 2 (`09` sections 2, 3, 5) |
| 0x48 / 0x4a s16 | index into the 903-entry common reaction table (KH11 chunk 3 of a5/0000) for hit class <= 1 / >= 2 (`09` section 7) |
| 0x4c u16 | hit-effect kind (0,1,2,3,7,8,9,11) -> `fighter+0x3a54` |
| 0x4e u16 | guard/level class (`&0xfff`, 1..0x57; used by the AI sensors) |
| 0x54 u16 | attack range in mm (1900, 2200, 3200, ...) = the `B` field of the a1 command record |

### 3.3 Damage ratio `fighter+0x3a70` **[L]** (in `sc3_fighter_update_2nd` 0x1dacc0, defender = `f`, attacker = `o`)
```
r = 1.0 (x4.0 when DAT_0041a6f4, the sudden death, 2.1)
if f.hit_strength_class (+0x3a68) == 0: r = 0
elif f.u16[0x25b4]==0:                      # normal hit
    class 3,8: r *= T4ab8[ last_motion_class[slot] ]      class 4: r *= T4ae0[...]       class 5,default: r *= T4a70[class]       class 6: r *= T4a70[6]       class 7: unchanged
r *= f.+0x3a8c                                # per-hit multiplier set by hit resolution (default 1.0, 0x1da030)
if f.flag[0x23b1]: r *= 0.6
if f.+0x3a5c (juggle/combo counter) < 1:
    r *= T4a98[f.+0x3b4c]                     # hit-side/stance class (front, side, back, ...): 1.0,1.05,1.05,1.1
    if f.flag[0x2372]: r *= 1.05 ;  if f.flag[0x239a]: r *= 0.95
    if f.flag[0x2373]: r *= (motion id < 0x2372 ? 0.5/0.55 : 0.7/0.75 by f.flag[0x2377])
    r *= T4b08[ f.u16[0x25c6] ]               # combo-hit decay table: 1,1,0.7,0.49,0.34,0.24,0.24...
    if f.flag[0x23c0]: r *= 0.5
else:
    r *= table@(DAT_0041a664 + f.+0x3a5c*0x10 + 0x48);  if f.flag[0x2377]: r *= 1.05;  r *= T4aa8[f.+0x3b4c]
r *= sc3_stun_dmg_factor(f)                   # 0x1e8c08: 1/(1 + 0.4*x) (ability bit 0x8000) and 1/(1+0.8*x) (0x10000) of the DEFENDER f's ability word, x = f.+0x3a84, the stun gauge's share (09 3.1) [corrected 2026-10-31: not the attacker's move flags]
r *= o.+0x3aa0 * f.+0x3aa4 ;  r *= attacker.moveparam[+0xc] * defender.moveparam[+0x10]   (character tuning block fighter+0x26ec: floats at +0x0c, +0x10, ...; 09 4: +0x0c is the Legend skill Attack, 1 + STR's value / 100, both 1.0 outside the Legend mode)
```
In the attract bouts (`DAT_00419d1c` != 0) the same task then sets `r` = 0 while the defender's `life / 240 >= 1`, after the
knock-back group is stored and before the pools take `r` **[C code and capture]** (`09` 9.1).
final `damage = base * r * damage_scale`, applied through the pool mechanism of 3.1. KO test (precomputed): `life - base*r*scale < ko_threshold` sets `uStack_8c` -> result code 1 via `0x1e5cb0`.
Hit strength classes `f+0x3a68` come from `sc3_hit_class` (0x1daac0): 0 invulnerable, 1/2/3/4 normal states, 5 strong, **6 = defender attacking (counter hit, x1.2)**, 8 = hit-stun states (x1.4), 10 special; table in `09` section 4 [C].

### 3.4 Tables (0x4c4a38..0x4c4b5c) **[C values]**
| addr | values |
|---|---|
| 0x4c4a38 | direction nibble -> numpad: {0,6,4,0,2,3,1,0,8,9,7,...} |
| 0x4c4a48 | {0,2,3,6,1,5,9,4,7,8,...} (inverse/other mapping) |
| 0x4c4a70 | float by hit strength class 0..8: 0, 1, 1, 1, 1, 1.15, 1.2, 1.2, 1.4 |
| 0x4c4a98 | float by side/stance class: 1.0, 1.05, 1.05, 1.1 |
| 0x4c4aa8 | 1.0, 1.03, 1.03, 1.05 |
| 0x4c4ab8 | 1.0, 1.0, 1.03, 1.03, 1.03, 1.03, 1.24, 1.24, 1.2 |
| 0x4c4ae0 | 1.0, 1.0, 1.05, 1.05, 1.05, 1.05, 1.26, 1.26, 1.2 |
| 0x4c4b08 | **combo damage decay by hit number**: 1.0, 1.0, 0.7, 0.49, 0.34, 0.24, 0.24 ... (0.24 floor from the 6th hit) |
| 0x4270f0 | 6 x 32-byte hit-side rows (B03 0x426af0, the same bytes): 32 bearing buckets -> side class (0 front, 1 right, 2 left, 3 back); row = character info +0x24 (+0x26 with flag 0x13 / 0x22), 8.0.9 |

The float tables hold cut decimals, not the nearest floats: 1.2 is 0x3f999999, 1.05 0x3f866666, 1.24 0x3f9eb851 [C data]; the ratio's products (mul.s) round toward
zero as well, the share percent / 100 (div.s) to the nearest.  Port: `HitReact` (`_mul`), equal bit for bit to the captured ratios and pools (`motion_pads4.json`).

## 4. Hit resolution and guard *(superseded by `09-hit-resolution-and-stun.md`: complete hit-type table, stun clock, knock-back, reaction table; kept as the first draft)*
### 4.1 Contact pass `sc3_hit_resolve_contacts` (0x1da030) **[L]**
Called from `sc3_hit_class_task` path of the 2ND task. It reads the defender's contact list (`fighter+0x3df0`, u64 mask per contact, count at `+0x3ffc`, produced by the collision pass `0x1cb1e8`), the attacker record `defender+0x3b50` and decides per contact a code stored in `+0x3bc4+i`:
1 = hit/counter, 2, 3 = hit, 6 = guard, 9 = throw-like; plus **guard impact** detection: when both fighters' attack records have flags `(type & 0x18) != 0`, both `+0x34` flags are equal (1,2,4,8 or both 0x10), both are in an attack state (`+0x2391`), and the frame difference of the two contact timers (`+0x3b92/+0x3b94`) is < 6, the pair is flagged `+0x3a98 = 0x10` ("impact") and `sc3_guard_impact_fx` (0x1d9820) is triggered - the simultaneous-attack / guard-impact (GI) window logic [L].
### 4.2 Guard decision `sc3_guard_decide` (0x1d9838) **[L]**
`(defender, attack_flags, ...)`: the defender's guard-stance class `u16[0x258c]` (1..0x78: stand guard, crouch guard, back/side variants, mid-air...) is matched against the attack height flags: bit `0x1` high-ish, `0x2` mid, `0x8` low, `0x10` special, `0x80/0xc0...` throws; `0x100` = unblockable. A `switch(stance)` returns the reaction id (0xb stand-block, 0xc crouch-block, 0x12 low/special) or 0 = guard fails. Stances 1,0x31,0x3b guard `(flags&0xb)==9`, stances 2,0xf,0x14.. guard when `(flags&8)`, etc.

## 5. Stage geometry and ring-out **[C]**
`sc3_stage_ground_query(stage_hit, fighter, out_tri)` (0x1bab80): takes the fighter position (x,y,z = `fighter + hist*0x4000 + 0x5540/0x5544/0x5548`), finds the cell in the stage collision grid
(`stage_hit[0]`: header, short cell count at +0x1c; `stage_hit[1]`: cell table, 16-byte entries `{u16 start, u16 count, ..., u16 tri_list@+8}`; `[2]`: z-sorted edge records 0x40 bytes; `[3]`: **triangle records, 0x40 bytes**), does a binary search by Z then a point-in-triangle test in the XZ plane against each listed triangle
(vertices at floats 0,2,4,6,8,10; plane normal at +0x30..+0x38; ground height by `sc3_plane_height` 0x1bb018; attribute dword at +0x0c: `&7 == 3` = ignore, `>>3` = surface code: **0xc = void / ring-out zone** (sets fighter flag 0x33 when the fighter is below that triangle's height), **4 = water** (splash, flag 0x34), others = solid ground, returned as the ground triangle). Flag **0x32** (`fighter+0x23a2`) is set whenever *any* 0xc triangle contains the fighter's XZ position ("over the void", above or below it), cleared otherwise; flag 0x34 (`+0x23a4`) is the water flag (written once per splash: `DAT_00426a48[player]` guards the effect call `0x2ed958`). Battle start also initialises flag 0x32 from bit 14 of the per-player setup word (`0x1b1d30`; the other bits: 0..5 -> `+0x3b80`, 6..8 -> value 0x13 (stun level), 9..12 -> `+0x3a6c`, 13 -> flag 0x16, 15 -> value 4). **B03** uses flags 0x32/0x33 in two more places: no landing snap while flag 0x32 is set, no stage collision response (`0x1c7680`) once flag 0x33 is set (`02` section 6.7).
Additionally `y < -3.0` during phase 3 (KO phase) sets flag 0x33. Flag 0x33 (`fighter+0x23a3`) -> `sc3_set_round_result(fighter, 3)` = ring-out loss (see 2.1). This data is `root.olk` a4 chunk 1 ("float table" in `root-a4.md`) **[L]**.

## 6. Pad -> action pipeline (summary) **[C]**
See 07 section 3.3 (pad words), section 6 (move scripts / queries), section 1 (AI). A human move starts when a running motion's script (executed at the start of the motion and on scheduled events) evaluates input queries (`QUERY 0x24/0x25/0x20`, history ring buffer) and issues `NEXT_MOTION`/`COMMIT_TRANSITION`.
Auto-guard "neutral guard" option: operator setting "NEUTRAL GUARD" (string 0x4d5498): a human fighter's `+0x39b8` (`04` 5.1), read by the script query 0x2d in mode 1 (no direction held -> flag 0x36, `MotionQuery._guard_input`) [C code; corrected 2026-12-25: "H: flag read in the guard decision"]. Run/8-way behaviour is encoded in the common motion set (a5/0000 commands `CmdFDash`, `CmdLv1Dash`.. `CmdLv9Dash`, 8-way steps `CmdLv*Step`).

## 7. Balance patches applied at load time **[C]** (`0x1e28e8` state 3, `sc3_patch_byte` 0x1e28c0)
**Caveat [L, checked 2026-10]: none of these patches fires on the DVD data.** The expected byte values were searched at the stated offsets in every chunk of every `root.olk` a5 package (35 patch sites): 33 hold neither the old nor the new value, so the DVD data was rebuilt after the A10 code (the data stamps are 2006-04-06, the A10 build 2006-03-22) and the patch list is dead code for it. **Confirmed from the B03 code (2026-10-15): the DVD build has no patch function** (`sc3_patch_byte` and the patch tail of the state machine are removed, `02` section 6.7). The formats themselves are unchanged (all KH11 packages decode with the A10 semantics).
After loading a fighter's motion table (KH11 chunk 0 of `fighter+0x5264` package) the game patches single bytes if they still hold the old value (data fixes for the shipped build). Per fighter id (`fighter+0x2322`):
`5`: +0x320f2 0x1f->0x12; `2`: +0x2e13c 0->1, +0x2e504 0->1, +0x2ef3e 0x12->0x14, +0x2ef9a 0x23->0x1e, +0x2f050 & +0x2f056 0x14->0x17, +0x55046 & +0x563e4 0x78->0x14, +0x584a8 5->4, +0x584a9 0x78->0xb0, +0x58df7 5->0, +0x58df8 0xdc->0;
`0xd`: +0x31806,+0x3180c 0x3a->0x2e; `0x15`: +0x4ff24 0xe0->0xdf; `0x1a`: +0x2e6da 0x76->0x71, +0x648f2 6->0; `0x1e`: +0x5b315 0x16->0x13, +0x5b529 0x14->0x11; `0x22`: +0x2f780,+0x2f786,+0x2f7d8,+0x2f7de 0x14->0x12, +0x309d0 0x2a->0x21, +0x4f524 0x28->0x26;
`0xe`: +0x2d2fe 0x28->0, +0x3001e,+0x30024 0x28->0x24, +0x5205c,+0x5fe93 9->7; `0x11`: +0x59909 1->0, +0x312fe 0x78->100, +0x61e88 0x1e->0x18; `6`: +0x53a39 0x10->0x12. (Offsets are relative to chunk 0 of the character's KH11 package.)

## 8. World step and collision pipeline *(draft)* **[C structure, L details]**
One global task `sc3_world_step` (0x1dccb0, runs once per frame after both 1ST tasks) does, in order:
1. skip while a pause/hit-stop condition holds (`DAT_00419d10 == 0`, `DAT_00419e38 != 0`, fighter busy flags); `DAT_00419d10` (s16, read with `lh`)
   is the **world's on flag** [C code, 2026-11-24; corrected: earlier "a pause"]: `FUN_001dd9f0` [B03 0x1dd9d0] sets it when it is 0 and creates
   the world's three tasks (priority 0x50 `FUN_001ddbc8`, the event counters; 0x96 this step, or `FUN_001dd838` while a side has no model
   `+0x2340`; 0x15e `FUN_001ddc78`, the feet `FUN_001bcef0` once its count `+0x28` is above 2, and the HUD's life bars), each of which ends
   itself on a run that finds the flag 0; `FUN_001ddbb0` [B03 0x1ddb90] clears it.  The battle load's set-up `FUN_001a8b10` stops the world,
   `FUN_001b1128(1)` (phase 7's and phase 1's frame 0, through `FUN_001aef60(1)`) starts it in the memory profile 1, `FUN_001b1128` outside
   the profile 1 and phase 10 (`FUN_001a93d0`) when it loads files stop it, phase 0x1d starts it: between two rounds without a load it runs on [C code +
   capture `ai_standard2.json`: the flag 1 on every frame of phases 5, 10 and 1]; no world step runs in the load and the stage intro (phase 6)
   [C capture `vs_load1.json`: the flag 0 from the load to phase 6, the VS stands unmoved].  The port: `RoundFlow.world_start` /
   `world_stop` / `world_feet`, gating `Bout.world_step` (2026-11-24);
2. `0x1b8950(...)` **body vs body** test/push-out on the two fighters' body shape lists -> `uVar11`; `0x1bfaa0` -> `0x1c0128` **wall / floor / opponent push** (fighter-vs-stage using the triangle grid of section 5, fighter-vs-fighter separation). Its two outputs set fighter flag `0x26` and value `0x11` = **wall hit** (`0x1b3870(f,0x26,hit,8)`, `0x1b3cd8(f,0x11,hit,8)`) and trigger the wall-hit damage `sc3_apply_damage_pool(f, 100, 0)` with a camera shake across the view (`0x227a68`, 0.2 m to the side's hand, decay 0.9; `05-rendering-audio-ui.md` 3.2 "The shake"), all of it only under battle rule 6, which no arcade mode sets [C code: DAT_004659d0's bit test before the branch]; a re-trigger lockout of `ticks_per_second/10` ticks (6 frames) is applied (`DAT_003e2044`);
3. position integration: `0x1e60b0` (apply displacement), `0x1e6158`, `0x1e6210` (turn to face), `0x1bcce0`, `0x1de698`, `0x1be3d0`;
4. camera/ring parameters: `DAT_0041a640..48` = midpoint of the two fighters, `DAT_0041a660 = sqrt(dx^2+dz^2)` = fighter distance, `DAT_00419dd8 = atan2(dz,dx)` and the smoothed camera yaw `DAT_00419ddc` (rate-limited to +-0.027777 turns (1/36) per tick and a 0.1-turn cap);
5. **hit detection** `sc3_collision_test` (0x1b8d80) when both fighters are in a fightable state (`DAT_003e2cd4 == 5 && DAT_00400e54 == 5`), with the four "weapon trail active" flags from `0x1dcbd0(f, 6/7)`;
6. contact resolution `sc3_hit_resolve_contacts` (0x1da030) for P1 then P2 (8.0.8); the 2ND tasks then run the reaction/damage code (3.3).

`sc3_collision_test(P1 shapes, ..., P2 shapes, ...)` (0x1b8d80): each fighter owns an intrusive list of **collision shape objects** (list head `model+0x540 + ...`; node = `{u64 id_bit @+0; u16 active @+0xc; u8 flags @+0xe; u8 layer @+0xf; vtable @+0x18: +0x14 update(world), +0x1c test(other, scratch), +0x2c prepare(scratch)}`, 64-bit identity masks, up to 64 shapes per fighter).
For every active attacker shape and every active defender shape not yet hit by that layer (`hit_mask[layer] & id_bit == 0`), `test()` is called; a positive result sets `P1.hit_mask[layer_a] |= P2.id_bit` and `P2.hit_mask[layer_b] |= P1.id_bit`. The two mask arrays are copied into `fighter+0x3df0` (u64 per layer, count `+0x3ffc`).
Layers 6 and 7 are the two weapon/hand trail shapes: while they are active (flags `param_5..8`) the shape is lengthened by `0.05` per tick and shifted by `0.1` when it lags (`0x1c28d8` = swept distance). The contact masks are then matched against the 64-bit "hit-zone mask" at attack-record `+0x00` (3.2).
Skeleton/bone matrices (`model+0x80`, 0x40 bytes per bone) are produced by `0x1cb1e8` (spring-bone/cloth dynamics, `SLEEVE_R01__SWING` style bones); shapes attach to bones by index (`bone+0x12` short). The shape data itself ("HITBONE" pool) is decoded (`formats/model.md` 7.1) and ported (`remake/engine/hit_shapes.gd`): the hit shapes are WEAP chunk 1 of the fighter's weapon, the body push's spheres a static table of the executable (0x4c47e0; CHAR chunk 1 looks unused [L]).

### 8.0 World step details (2026-10-18) **[C code]**
* **Frame order** [C code; C on the captures]: the battle scene's update (`sc3_scene08_update_battle`: FUN_001b66d8, the phase
  machine of section 2 and, after the replay's record, the attack windows FUN_001b5ed0) runs before the task list (section 12 "Order
  in a frame"); then the fighters' 1ST tasks (`sc3_fighter_spawn`: priority 100 + side), the world
  task FUN_001dccb0 (priority 0x96: body push, stage push, ground pass, hit test, contact pass), the 2ND tasks (priority 200 + side)
  and the task at 0x15e (FUN_001ddc78). The contact pass therefore sees the attack windows of the previous channel frame; with the
  scene update after the tasks the capture check opened every window a frame early (contact results 29 / 29 -> 1 / 4 of 5007 steps
  on `motion_world1.json`, the window flag 0x21 46 / 49 -> 0).
  `sc3_motion_start` also runs the attack's phase update (FUN_001b5ed0, B03 0x1b5ea8) once on a new attack record, right after it
  becomes current (2026-11-01) [C code]: a window that is open at the attack's first frame has flag 0x21 up in the same tick, and
  the pending attack of the one before (`+0x3c08` / `+0x3c0c` / `+0x3c10`, FUN_0037b0c8) is dropped at once. Before, the port left
  both to the next tick's scene update, so the contact pass read the old record (`motion_world4` 9:329: the second hit of a combo
  was missed; value 2 of P1 / P2 mismatched in 86 / 97 steps, now 1 / 0; `07` 3.2).
* **The layers' yaw and the facing hand-off** [C code; C on the free runs, 2026-11-01]: the pose evaluator stores the global root
  yaw `a` in `+0x9c` of every pose layer with a slot mask (`animation.md` 2.3). Command 13 `FACE(-1)`, which the first frame of
  a motion after a throw or reaction clip runs, turns the facing by that value, so the clip's root yaw becomes facing. The port did
  not store it, so after such a motion the facing stayed a quarter turn off (`motion_world2` set 10, frame 229: P1's facing
  0.2496 against the game's -0.0004) and the free runs drifted from there. With the store set 15 follows the game's motion ids for
  569 frames (was 248) and its worst position over the run is 0.14 m (was 2.15 m).
* **The hit counters** [C code and capture]: the 1ST task restarts them every frame in which flag 0xe is off or flag 0xf on (`07` 6.6);
  `HitReact` only raises them. The one-step mismatches of `+0x3a58` fell from 34 / 28 to 2 / 0 and the free runs' first hit-log
  differences moved from 246 / 284 to 323 / 332 (sets 10 / 23).
* **Body push** FUN_001b8950(yaw = DAT_00419ddc, P1 owner `+0x3df0`, P1 array, P2 owner, P2 array): owner `+0x218` state (0 stand,
  1, 2, 3; the push factor `+0x220` grows by 0.125 a frame up to 1 while 0, drops to 0.375 when 1), `+0x21c` radius (0.3 in the
  captures), `+0x224` mass. (1) Cylinders: when the root slots' horizontal distance is below r1 + r2 and the bodies' vertical
  extents overlap (FUN_001b8810: by state, from the matrix slots' heights, FUN_001b8790 / FUN_001b87d0 = max / min over slots), both
  arrays' 32 translations move apart by `(r1 + r2 - d) x min(f1, f2)` along (sin, cos) of the yaw, shared by mass. (2) Shapes: every
  shape of the owners' list `+0x200` updates (vtable +0x14) and the deepest sphere-sphere overlap (vtable +0x24: FUN_001b9a38 =
  `(r1 + r2 - |c1 - c2|) x min(w1, w2)`, not against two-point shapes) pushes the same way, P1 by its own mass share. The list
  `+0x200` holds the 17 spheres of a table in the executable (A10 0x4c47e0), the same for every fighter; `+0x210` is a second,
  larger set built from WEAP chunk 1 of the fighter's weapon (both by FUN_001b8600, equal to a `--world` capture of the shape
  objects, `formats/model.md` 7.1): the hit detection's. Ported (`remake/engine/world_step.gd`, `WorldStep.body_push` / `push_and_follow`) and checked on
  `motion_world1.json` (`SC3_WORLD=1` in `test_motion_vm.gd`, `SC3_WORLD_TRACE=1` prints each step's moves, game vs port, and
  the deepest sphere pairs): the steps whose position differs from the game by more than 1 mm drop from 24 % to 18 %, and to
  4.8 % (P1) / 7.3 % (P2) of the clean steps once three other causes are out (2026-10-18): (a) the motions glb files were baked at
  Godot's default 30 fps on load, so every odd frame of a full-rate clip was a lerp of its neighbours (2..5 mm of root motion a
  step; `FighterPose.load_glb`, `animation.md` 2.3); (b) 28 % of the captured steps read the current matrix array after the next
  frame's pose evaluator had rewritten it (the array's root minus the previous array's root differs from the `+0x44b0` the world
  step wrote after the push), and these steps are no longer counted clean; (c) the hit knockback FUN_001e7188 was missing from the
  VM (8.0.1). The rest sits at the walls of the sets on two stages (the stage push, below) and in the shape phase while the feet
  spheres (slot 20, weight 0.2) overlap. The viewer's bout (`remake/engine/bout.gd`) pushes its two fighters with it (`--push=off`).
* **Masses** [C, 2026-10-18]: FUN_001e6370 sets the owner's `+0x224` (and the fighter's blend channel 1, `+0x2600`) every world
  step before the push: the opponent's blend channel 7 (`+0x2618`, which `sc3_fighter_task_1st` sets at its start to twice the
  fighter's share of the two weights, `2 w / (w + w_opp)`, w = fighter-info +4 in kg, FUN_001d5c60) x 1.0, 1.5 (value 0 = 5, or
  flags 0x2390 / 0x2374 without 0x2382), 0.625 (with 0x2382), 0.5625 (value 0 = 2, or flag 0x2372), 0.25 (value 0 = 6 / 7, or flag
  0x2383), x 0.1875 more with flag 0x238b, 0 in a throw (46 vs 80 kg: 0.730 / 1.270, x 0.1875 = 0.137 ...). Ported
  (`MotionVM.weight_share`, `WorldStep.mass`); 0 mismatches on the clean steps of `motion_world1.json` (the steps the game ran no
  world step in - the masses not rewritten - are not counted clean).
* **Position integration**: FUN_001e60b0 subtracts the root slot's move from the fighter's position (`+0x4390` / `+0x4394` the push,
  `+0x438c` its length summed) and ends with the feet's slide FUN_001bdbc8; FUN_001e6158 keeps the root slot's frame delta `+0x44b0`
  and its half-eased `+0x44a0`; FUN_001e6210 [B03 0x1e5d28] leashes the fighters to DAT_0041a7fc apart: on the floor (x z,
  FUN_00103190), unless either is over the void (flag 0x32, `+0x23a2`) or battle rule 0x4f is on for either side, a fighter farther
  than that moves toward the other by the overshoot x s1² / (s1² + s2²), s the x z length of `+0x44b0` (FUN_001030f8, at least
  0.0001); the world step FUN_001dccb0 runs the follow, then FUN_001e6158, then the leash, each for P1 then P2, in the throw's branch
  too [C code]. The sums of the integration FUN_001e4090, the follow, the leash, the root motion and the lerp are the EE's `add.s` / `mul.s`, which round toward
  zero: 7 m from the origin a sum loses up to half a micrometre a frame, 1 mm in 1,500 frames, and always toward the origin [C machine code + capture
  `ai_standard2.json`, 2026-12-23; port: `StageAnim.fpu_add` / `chop`, `_rounding_unit`].  The distance: 8.0 from the match reset FUN_001b0e20 [B03 0x1b0e60] (and FUN_00304520), or with rule 0x4a on either
  side the value of P1's side's rule 0x4a [C code; 8 m in the captures]. Ported 2026-11-24 (`WorldStep.leash`,
  `RoundFlow.leash_reset`; `test_motion_vm.gd` `_leash_unit`; Night Terror's flight above) [corrected 2026-11-24: the port had the
  leash in 3D and called neither it nor FUN_001e6158 from the world step, and set no distance]. FUN_001dcc38 adds an external drift
  `+0x4490 / +0x4498` (damped by 0.98) while DAT_005239f0[side] is set.
* **Ground and inertia** FUN_001de698 per fighter after the follow and the leash (8.0.3).
* **Stage push** FUN_001bfaa0 -> FUN_001c0128 per fighter (8.0.2).  **The one-sided step** FUN_001dd838 (B03 0x1dd818; the world task
  while a side has no model `+0x2340`, the demonstration's) [C code, 2026-12-10; corrected: earlier "runs only the stage push"]: for P1
  alone, skipped under `+0x22c4` or before its model is ready, the stage push from the slot-1 point (the contact flag 0x26 and value 0x11
  as the two-sided step sets them), the follow by that point's move, the slide, the root delta, `+0x23fa` = `+0x23a4`, the feet's
  measure, the ground pass (not for id 0x18 in mode 10), the body point and the followed point; then the midpoint (`G_MID`, A10 `0x41a640`) is
  its body point, the distance 0 and the raw yaw its `+0x43d4`.  The feet task `FUN_001ddc58` [B03] in the phases 0x14 / 0x15 steps
  only the human side's feet (`FUN_001bcec8` on `DAT_004197d0`, `FUN_00281778`, `FUN_001be3a8`) and returns before the statistics,
  the AI and the `+0x28` count.  Ported (`remake/engine/world_step.gd` `push_and_follow_one`, `Bout.world_step`'s solo phases), equal
  to the console's demonstrations frame for frame (`03` 2.3) [C port + capture].
* **Body point, followed point, push axis and attack records** (2026-10-30) [C code]: after the ground pass come FUN_001be3d0
  (the ring levels' ramps of sound bus 24, on which nothing plays, not ported, and the ground's light zones FUN_001bddf0, `formats/stage-geometry.md`
  6, `WorldStep.light_zones`), per fighter FUN_001debb8 (the body point `+0x4450` = the current array's
  slot 1, slot 21 while lying, `+0x25b8` = 1: the bearing of the next frame's tracking turn reads it, `WorldStep.body_point`) and
  FUN_001dec00(0) (the followed point `+0x3d70` takes back the push x 0.98 and eases toward the body point by `+0x2610`, its
  height at least 0.8 unless ringed out: `WorldStep.follow_point`); then the step writes the fighters' midpoint of the body points `+0x4450` (DAT_0041a640), their horizontal distance
  (DAT_0041a660), the bearing P1 -> P2 DAT_00419dd8 = atan2(dz, dx) in turns and the push axis DAT_00419ddc: once both fighters
  have run a frame (`+0x4384 > 0`) it eases toward the bearing by the wrapped difference x max(P1 `+0x432c` / 2 (at least 0.1),
  P2 `+0x432c` / 2), at most 1/36 turn a frame; before that it is the bearing. The next frame's body push runs along it
  (`WorldStep.track`). Then each defender takes the attacker's attack for the contact pass: `+0x3b50` the record, `+0x3b44` /
  `+0x3b54` its words, from the attacker's `+0x3b5c` / `+0x3b68` / `+0x3b60`, or while an attack is pending (`+0x3c08 != 0`)
  from `+0x3c0c` / `+0x3c08` / `+0x3c10` (`WorldStep.attack_records`). The pending attack is the one that ended after it hit:
  the attack end FUN_0037b0d8 (flags 0x22 / 0x39 / 0x23 off) keeps `+0x3b68` / `+0x3b5c` / `+0x3b60` in `+0x3c08 ..` when
  `+0x3b68 != 0` and sets `+0x3c04 = 1` (`MotionVM.attack_end`); with it the copy equals `motion_world2.json` in all but 1 / 1
  of 5918 steps (none clean; 18 / 16 before). Until 2026-10-30 neither was ported: the captures supplied
  them, and two live fighters off the x axis pushed each other sideways and hit nothing.
* The step ends with the hit detection FUN_001b8d80 (both fighters in state 5) and `sc3_hit_resolve_contacts` per fighter.
* **Its arithmetic** [C code; C capture, 2026-12-23]: add.s, sub.s, mul.s and VU0 round toward zero, div.s and sqrt.s to the nearest, a
  result below 2^-126 is a zero with its sign; the sines and cosines are FUN_00100ae0's, the lengths on the floor FUN_001030f8's
  (mula.s / madd.s). A sum of the FPU's accumulator (mula.s, adda.s, madda.s, madd.s) rounds like add.s, the smaller term cut
  to one bit below the larger one's last (`StageAnim.fpu_add`), not like the VU's [C capture, 2026-12-24: of 24 readings of the floor's
  height only this one gives the captured words]. The body push (FUN_001b8950, the spheres' overlap FUN_001b7b98), the follow, the average move `+0x44a0`, the
  impulses of a hit (FUN_001e4830) and the knockback (FUN_001e6ac0 / FUN_001e6ca0) run so in the port (`WorldStep`, `HitReact`,
  `MotionVM.knockback_push`) and give the captured words bit for bit, and so does the stage push (8.0.2 "The push's arithmetic"); the root's
  motion: `formats/animation.md` 2.2 "The root in the game's arithmetic". The push itself reads the posed arrays, which the port poses in the engine's floats, so its frames part by a
  median of 0.1 .. 0.5 um, 18 um at most. On two of `stats_pads1`'s frames that decides whether a point touches a wall: 1 mm, for one frame.
* **Its constants** [C code; C data, 2026-12-24]: the game's compiler cuts a decimal's float32 instead of rounding it: 0.1 is
  0x3dcccccc, not 0x3dcccccd. Of the decimals of up to three digits whose two readings differ, the code holds the cut word 1730 times and the
  rounded one 25 times: 0.3 (FUN_00158328, FUN_00298660), 0.4 (FUN_00279b00, FUN_002d1988), 0.6 (FUN_0037a4d0, FUN_0037a908, FUN_0037aba0), 0.67
  (FUN_001f4d18), 1.1 and 17.6 (FUN_0012c988, FUN_0013c5b8 .. FUN_0013c978: the render context's aspect), and 1.1 in the lens flare (FUN_00159f80,
  FUN_0015a340) [B03]. In the static data 1652 are cut; the 94 rounded ones that were found lie in the body's hit shapes (0x4c41f0 .. 0x4c43f8) and a
  sound library's rate tables (0x4af618 .. 0x4af8bc). Some tables are cut by more than the last bit (0.075 as 0x3d999998 in the petals' shadow, 0.2 as
  0x3e4ccccb in the sprite system's body vectors): a table's value is the image's word, never its decimal. The constants the port takes from the game hold these
  words (`remake/tests/test_game_words.gd`, with `SC3_B03_IMAGE` against the image's tables).

* **The floor's height** [C code; C capture, 2026-12-24]: the query (FUN_001bb0f0 -> `sc3_plane_height` 0x1bb018, FUN_001bb4c8 for the
  casts) crosses the segment from y = 100 to y = -100 with the polygon's plane, t = (n.a + d) / (n.a - n.b), and VU0 takes the point as
  (a - a t) + b t (FUN_00103050), so a height is a multiple of 2^-17 m, 7.6 um. The port rounded the crossing to the nearest and lay one
  step off on most frames; a foot's height over the floor against 0 starts the gravity ramp (8.0.3), which began on another frame and
  moved an idle fighter by 0.8 mm (`stats_just1`, `stats_restart1`). Now the floors under the placement and the feet of fighters
  standing still are the captured ones bit for bit: all 95,334 on 23 captures, without the feet the leg pass has put elsewhere since the query (`_floor_bits` of `test_motion_vm.gd`; `StagePush._plane_t`, `_between`). The
  edges' tests (sub.s, mul.s) and the casts' cross products (vopmula / vopmsub) run so too where a point is nearer to an edge than the
  rounding; a double decides the others.

### 8.0.2 Stage push (2026-10-18) **[C code; C on the capture]**
The fighters against the stage's collision table (`formats/stage-geometry.md` 6), which the game keeps as it is in RAM: FUN_001be820
points DAT_00426a10 at the header, +4 the column rows, +8 the cells, +0xc the polygons (FUN_001bbb48) and sets the loaded flags
DAT_00425b59 / 5a / 5b; FUN_001be708 registers the probes (0x425df0 struct): ids 32, 3, 38, 37, 20, 16, 35, 36, 33, 34, 45, 48, 47,
46, 1 (ids under 0x20 = matrix-array slots; 0x20 .. 0x2c = an offset in a slot's frame x the fighter's scale, table 0x424a90:
32 = 0.24 m in front of the head, 37 / 38 = 0.1 m up / down mune1, 33 .. 36 / 39 .. 42 = toes and heels; 45 .. 48 = the body's
back, sides and front, in the placement's frame; 0x10c = the middle of the feet slots 17 / 21) and per side the pairs (32, 0x10c),
(21, 17), (3, 15). FUN_001bfaa0 runs after the body push, before the follow:
* FUN_001bc238 measures the body's extents (ids 45 .. 48) over the toe / heel probes in the placement's frame: set after a turn of more
  than 0.11, otherwise they only grow and relax toward +-0.1 m by 1/60 a frame after 40 frames;
* the pairs (FUN_001c0b30 mode 1: from the point nearer the origin to the farther; pair 1 by the stance values, pair 0 while
  airborne) and every probe (mode 0: from last frame's point, the root from the origin) are cast through the grid columns between
  their x (FUN_001bb780: the column's second cell range, the cells between their z, the nearest polygon by FUN_001bb4c8's
  segment-triangle test, surface classes 15 and 13 skipped - 12 for pair 0 or while knocked with 0x23a1 and status flag 0x55
  clear, 15 instead of 13 while flag 0x23a2);
* on a hit: ring-out walls (class 12) stop a fighter that is not knocked away (flags 0x23a1 / 0x23a2 / 0x23a3, the training
  option) and a knocked one passes, but for one knocked with 0x23a1 alone whose Ring Out Prevention flag 0x55 is set (`09` 4:
  the wall stops it, the first time posts event 0xe and sets the flag to 2) [C code, 2026-11-22]; edge walls (13, only cast while 0x23a2) stop below 0.3 m over the floor; the wall's normal,
  polygon and class are kept (0x426410, DAT_004269a8 = the wall the queries 2000 / 2005 read, DAT_004269f0); a probe moving away
  from the wall does nothing; otherwise the move to the wall's plane, 1 mm beyond, is blended on the first pass with the push-out
  along the normal by the approach angle (`|angle| / 90` through a piecewise map with breakpoint 0.1) and moves the whole matrix array
  (FUN_001bf868; with the bodies touching, the other fighter too); a second pass repeats it. A fighter flying into a solid wall (flag
  0x2397, mune1 0.5 .. 3 m over the floor, within 60 degrees) raises the wall hit (FUN_002806c0, once a second), the slam turn
  (FUN_001bf988 [B03 0x1bf960]: value 0x11 = 2 with its back to the wall, 3 with its chest to it [corrected 2026-12-23: the two were the other way
  round]; the anchor +0x4210 tilted by the wall's slope) and breaks / cracks breakable
  walls (polygon +0x1c bits 4..7 = 2 / 1, the whole group +0x2e marked 0x200 / 0x100; a cracked wall then counts as class 12);
* the points are kept for the next frame with whether each stands over ring-out ground in three directions (FUN_001beae0), the floor
  under the root (FUN_001bf060), the slam's push-off from the wall (DAT_004269e0, 8 frames in, 32 out), the ground heights
  `+0x4374 / +0x4378` (FUN_001bed58 -> sc3_stage_ground_query: the floor under the root; ring-out ground sets flag 0x32, water above
  the root flag 0x34 and a splash; while 0x23a2 three points around the root) and a nudge of 0.025 m off a ring-out wall.
The contact (the first probe's) sets flag 0x26 and value 0x11. Ported (`remake/engine/stage_push.gd`, `StagePush`, in
`WorldStep.push_and_follow`; the stage glb carries the raw table as `extras.sc3_collision_table`); the viewer keeps both fighters
inside the ring (`docs/samples/remake/viewer_0008_stage0074_ring_edge_push_on.png` / `_off.png`). On
`motion_world1.json` (stages a4/0040, 0074, 0428, 0778; `SC3_A4_DIR` adds it to the world check) the clean steps over 1 mm drop
from 4.8 % / 7.3 % to 1.6 % / 1.8 % (P1 / P2); the rest is the shape phase of the body push. The point query FUN_00283540 (B03
0x282f88) is ported (`StagePush.point_on_ground`, 2026-10-31 **[C code]**): the fighter's point `id` (a matrix slot, the body probes
0x20 .. 0x2c, the extents 0x2d .. 0x31, 0x10c the middle of slots 21 / 17, 0x103 / 0x104 the weapon tips of FUN_00281c98: the table
at 0x424d70 by hand (0 / 1) and fighter id `+0x2324`, in the frame of slot 23 + hand, 23 + 8 hand for fighter 0xb) is over ground when the
surface class under its x / z (any polygon, FUN_001c28d8 mode 2) is not 12; with no table it always is. It decides the toe
probes 0x21 / 0x23 (slots 17 / 21) of a standing fighter (flag 0x2373 off) at a ring-out wall: the wall stops the fighter at once while the
opposite point (0x23 / 0x21) is over ring-out ground, else by the rule of the other probes; and it is the scripts' query 0x7d2
(`formats/motion-commands.md` 4; the earlier name SOUND_PLAYING was wrong). The world check no longer logs it (1 stage push entry
and 4 queries 0x7d2 in `motion_world4.json`, 2 in `motion_pads1.json`); no capture result moved with it: the hit events, the free
runs' floors and the three not clean anchor steps of `motion_world4.json` are as before. The events go to `on_effect`: the breakable walls (the stage-event queue FUN_0016c060, kind 1 crack
FUN_0016f3f0 / kind 2 break FUN_0016f460) are consumed by the wall manager of the gimmick types 1..4 (`formats/stage-geometry.md` 3.1
"Breakable walls", `remake/engine/stage_walls.gd`; the viewer hands them over, `docs/samples/remake/viewer_0008_stage0130_wall_crack_0_0.1_0.25_0.6s.png`);
the water splash goes to the splash effect (FUN_002ed958, `formats/stage-geometry.md` 3.3 "Water splash", `remake/engine/stage_splash.gd`; on the lava of stage 0x11 "Lava splash", `remake/engine/fx_lava.gd`); the
wall-hit effect is the body's impact below.

**The push's arithmetic** [C code, B03; C capture, 2026-12-24]. A probe's point is its local vector through the slot's rows on VU0 (FUN_00102f28:
((x r0 + y r1) + z r2) + r3, every step cut), the placement's inverse FUN_00100ff0 (the rows' transpose), the crossing with a wall's plane
FUN_001ba070 [B03 0x1ba048]: t = (n.c + d) / (n.c - n.e) on the FPU, c + (e - c) t as (c - c t) + e t on VU0; the push-out's length is
FUN_001030b0's square root, the shift add.s on the 32 slots. The push-out needs a depth: `|len| < 1e-6 -> len = 0.001`, the move x (len + 0.001) / len,
so a point less than 1 um past the crossing moves by twice next to nothing (and by its share of the push along the normal) and one further in
by a whole millimetre. The crossing itself is cut, so 0.95 um at x = 2 count as 1.07. The share of the slide goes by the angle between the root's
move since last frame and the wall's normal: where the root moves by a millimetre, a micrometre of its place turns that by 0.06 degrees, and
the push changes by some 0.01 .. 0.1 mm. Ported in that arithmetic (`StagePush`, `StageAnim.vu_point` / `vu_turn` / `vu_inverse`); until 2026-12-24 the
port used the engine's floats, which took the other side of the micrometre here and there. The body's back, sides and front (ids 0x2d .. 0x30) made
from the captured placement and extents equal the points the game's push stored of them bit for bit on all 135,868 fighter frames of the 22 packed
captures where the push left them; on 1,152 more the other fighter's push has moved the array since, all four points by one move
(`_point_bits` of `tests/test_motion_vm.gd`). The slam's tilt +0x4210 is FUN_00101178's rows (`VuTrig.pitch_rows`), the third of a turn of
FUN_001beae0 the rows of its angles' quaternion (`StagePush.TURN_THIRD`).

**The body's impact** FUN_002806c0 [B03 FUN_00280108] (f, set, kind << 12 | size, strength, SE id, shake, wall) [C code; C capture, 2026-12-24;
corrected: "only the wall hit reaches it in the shipped game"]: the falls, slams and throws of the scripts and the fighter that flies into
a wall.
* **Callers.** The commands 2018 (kind 1, the dust) and 2019 (kind 8, the flash) of all 27 packs, in the reactions 0x22xx / 0x23xx / 0x102x: the
  arguments are set, size, strength, [SE id, [shake]]; with 4 words (the command's own among them) there is no SE, with 5 no shake, and any other count does nothing. The wall hit
  calls it as (0x110a, 0xf064, 0x32, 0, 0, 1). The commands 2008, 2020 (kind 5) and 2021 (kind 7) are in no pack [C data], and their rows are not ported.
* **Silent** while flag 0x33 is set, and for a command while value 9 is 0x11. The K.O. replay's type-4 record of the two is written by the
  commands' cases, not by the wall's call.
* **Size and strength**: x / 100 below 100, else 1.25 + (x / 100 - 1) / 2. The size scales the particles' speed and half size, the strength the ring.
* **The point** is the root slot's, on the floor below it unless the set has the bit 0x1000. The low bits name bones (0x100 .. 0x10b), and every bone
  makes a burst **at that same point**; only the weapon tips 0x103 / 0x104 move it. So the wall hit's set 0x10a makes five bursts in one place [corrected: one].
  The resource id `+0x2322` 0x12 takes the tip 0x103 for the kinds 5 / 8, 0x17 makes one burst of a row.
* **With a burst**: on grass (surface 5, not at a wall) four blades, a WindLBom at most once per 60 frames per side, the SE by the table (the wall's 0 is
  the empty line), the shake up the picture by argument / 1000. The SE id 0x62 also hits the breakable pieces under the root with power 1 and plays the
  stage's sound 0x10 of the surface.
* **A burst** (rows of 0xc0 bytes at 0x465050 [B03 0x464a50], made by FUN_002801b0 [0x27fbf8], frame FUN_0027fb40 [0x27f588]): 8 particles, 7 at a wall, a flip
  book of the effect set a2/0000. Each starts `spread` off the point in a random direction and flies along (random cube + ring x (cos, 0, sin) of i / n + r - 1/2 turns),
  normalised, x r x speed; at a wall the ring is x 1.5 and the frame turns +Y onto the slam's normal (FUN_00100618). Nine numbers of the MT19937 a particle: the flip,
  three of the offset, the ring's r, three of the cube, the speed's r. The cell is the counter's **before** the step. The kind 8 makes two bursts of its row (4 x 4 cells,
  added) and the row 9 at x 2 and x 1.7 (smoke, blended).
* **The colour** of the rows 0 / 1 on the ground is the surface's word of the table 0x465d18 [B03 0x465718], which nothing writes: 0, so the dust **darkens** what it covers;
  at a wall it is the row's grey 0x88. Colour and alpha are bytes 0 .. 255 (the records' format 0) and the packets hold `(c + 1) x 128 >> 8`: alpha 199 goes out as
  100, the flash's (240, 136, 34) as (120, 68, 17) (`GsDepth.of_bytes`) [C code: FUN_00112028; C state: all 595 sprite packets of the six states `states_impact`].

Ported: `engine/body_impact.gd` (`BodyImpact`), `engine/hit_burst.gd` (`HitBurst`), the viewer's `_body_impact` / `_wall_impact` (`--wall-hit`), the SE in
`BoutSound`, the shake in `CameraShake`. Against the game: `commands_impact1.json` (`tools/sprite_capture.py commands --kinds impact`), all steps and draws of
2067 pairs of frames equal, and 19 bursts (152 particles) made again from the captured MT19937 state (`test_command_capture.gd`, `test_body_impact.gd`). The ground's dust is
black in the game's packets too: RGB (0, 0, 0) at the alpha of its frame, 125 at the most [C state: `states_impact`].
**The slam's motions** [C data; C capture, 2026-12-23, `shake_slams1.json`]: motion 0x2000 goes on by value 0x11 into 0x2006 / 0x2007 (2, the back:
set 0, flag 0x27 at fight frame 246, 0x2000 at 250, 0x2006 at 251, 0x2007 at 254) or 0x200e / 0x200f (3, the chest: set 1, 0x2000 at 72, 0x200e
at 73, 0x200f at 77, 0x2013 at 78).

**The probes' reset** (2026-11-23) **[C code, A10 listing]**: FUN_001be8a0(fighter) calls FUN_001bbf20(0x425df0, slot) for a slot
below 2, which zeroes the side's last points (0x425df0 + 0x310 slot, 0x31 vec4, w included), contacts (0x426518 + 0xc4 slot),
ring-out marks (0x4266a0 + 0xc4 slot), wall plane (0x426410 + 0x10 slot) and the words + 4 slot at 0x426978 (the wall angle),
0x426980, 0x426988 (the wall turn), 0x426990 / 0x426998 (the slam's kind and polygon), 0x4269d8, 0x4269e0 (the slam's push-off),
0x4269e8, 0x4269f8 and 0x426a48 (the water splash's flag: a s32 per side, FUN_001bab58 tests and sets it); and, whatever the slot,
both sides' 0x4264d0 .. 0x42650f and 0x4269b0 .. 0x4269cf. The push count 0x426510 + 4 slot stays, so the next push casts each
probe from the origin (the zeroed point). Its callers: the fighter's put FUN_001e3670 (every placement: the rounds, the victory
scene, Night Terror's return) and the K.O. replay's frame 0 (`2` "Phase 4's presentation"). The stage's set-up FUN_001be8f0 (from
FUN_001dd9f0 at every call, the world's tasks running or not: the round intro's, the later rounds', Night Terror's return)
zeroes both sides' last points, contacts, ring-out marks and push counts (FUN_001bc068 [B03 0x1bc040]); sets the music manager's
words per side (FUN_001bca58 [B03 0x1bca30]: both feet down `+0x110`, `+0x138` = 8, the hip scales `+0x190` from the pose object's
`+0x3c0 / +0x3c4`, `+0x1a0` = 1.0, `+0x1f8` = -1, `+0x158 .. +0x188` step 8, `+0x1a8`, `+0x1b0`, `+0x200` = 0, the ankles' last
positions `+0x00 .. +0x30` from slots 21 / 17 of the current matrix array) and the ring-edge levels (FUN_001bcb90: `+0x1b8` = 0,
`+0x1c0` = 3, `+0x1c8` / `+0x1d0` = 0); clears bits 8 .. 11 of every polygon's query word `+0x1c` (FUN_001bbbb0 [B03 0x1bbb88], the
breakable groups' marks); puts the breakable walls back (FUN_0016f538 -> FUN_0016de88(-1), `formats/stage-geometry.md` 3.1); clears
the flags 0x33, 0x34 and 0x32 of both fighters and both splash words [C code, B03 2026-11-27]. Ported: `RoundFlow.stage_setup` (from
`world_start`; `StagePush.stage_setup`, `FootSteps.stage_setup`, the walls through `RoundFlow.on_stage_setup`, `test_foot_steps.gd`)
[corrected 2026-11-27: "not ported"; the port set the feet words once a bout].
Ported: `StagePush.reset_side` (from `FighterMotion.put` and `RoundFlow.ko_replay`), the splash flag as the game's word
(`StagePush.splash_word`; corrected 2026-11-23: the port kept a byte at + side that nothing cleared, so a fighter splashed once
a bout) (`test_ko_replay.gd`).

### 8.0.6 Legs after the ground pass (2026-10-18) **[C code; C against the game 2026-10-19]**
**The damping before it** [C code; C capture, 2026-12-23]: FUN_001de698 [B03 0x1de678] reads the airborne flag 0x20 (`+0x2390`) once more at its
damping (x 0.8545 on the ground), after the same pass has set or cleared it: the frame that lifts a fighter more than 0.2 m over the floor keeps
the whole inertia, the frame that puts it back damps it.  The port used the flag of the pass's start, so a body knocked off the ground flew with
0.85 of the hit's speed (`motion_joints8.json` set 1; `GroundPass.ground`, `_damping_unit`).

FUN_001de698 ends with FUN_001de258 and FUN_001c76a8 on the current array (the pose object fighter +0x1180: leg chains 6 / 7 at
+0xc30 + 0x30 ch = {ankle 17 / 21, knee 16 / 20, hip 15 / 19, knee bends forward}, target +0x10, weight +0x20, the same table
DAT_004c3400 as the hand chains 0 / 1; **the hand chains 4 / 5** {hand 9 / 13, elbow 8 / 12, shoulder 7 / 11}, not flipped, B03 0x4c2e00):
* **Foot plant** (FUN_001de258, a loaded model, on the ground): the foot that moved more since last frame (+0x4590 / +0x45a0) is
  the stepping one; a foot whose sole (FUN_001c89a0: the lower of two sole points of the ankle, over the floor + the slope +0x200c)
  touches holds a plant weight `+0x461c / +0x462c` = 0.99 that falls by 0.19 a frame (0.08 below 0, down to -1) while flag 0x2376
  is set; the chain's target follows the ankle by (1 - w), so a planted foot stays where it touched; a negative weight slides the
  ankle with half the root's eased move. Airborne the chain weights decay by 0.82 a frame (or the plants restart at the ankles).
  A hit that knocks a fighter off the ground (FUN_001de628 [B03 0x1de608], `HitReact`) writes the places of its hands and ankles as the
  targets of the chains 4 .. 7 with the weight 1, so for some 20 frames all four limbs trail toward the spot where the hit found them.
* **FUN_001c76a8** [B03 0x1c7680; B03's FUN_001de678 skips it once rung out, flag 0x33, `10` G2]: the weapon slots go into their
  table parents' frames, a positive height correction lifts all 32 slots (so a weapon on a parent rises once more along the
  parent's y axis), and after the legs below they go back on their parents, then the pose blend (`engine/pose_blend.gd`, `formats/animation.md` 2.2
  "The weapons in the leg pass", 2.3) [C code; C capture 2026-12-07]; each foot's target height is its height over slot 0 plus a
  smoothed floor (its own, or toward the root's floor less 0.34 / 0.98 of the leg when the foot and the knee stand over a 0.4 m
  drop); the upper body (slots 2 .. 13) leans about the root toward a head point over a drop (at most 45 degrees, 35 against the body's tilt: the
  quaternion's sines 0x3ec3ef15 / 0x3e99f61c, of the half turns 22.5 / 17.5); the leg
  chains are solved (FUN_001c5900, `HandIK.solve`), the hand chains 4 / 5 before them; the ankles keep their pitch over the floor or turn onto it under the sole
  point (`(0.129, -0.132) x` the hip scale), clamped to -0.21 .. -0.0435 turns, smoothed by 1/4; the toes are placed again under
  the ankles (a quarter turn, offset `(0.096, -0.132)`) and pitch up within -0.44 .. -0.25 turns when their tip (0.13) is under
  the floor.
Ported (`remake/engine/leg_ik.gd`, `LegIK`, called by `GroundPass`, not for a rung-out fighter since 2026-12-07; the viewer
writes slots 2 .. 31 back to the skeleton (2 .. 22 until 2026-12-07: the weapons stayed where the pose put them),
`--legs=off`; `docs/samples/remake/viewer_0008_legs_ik_on_off.png`) for both fighters of the bout (each has a skeleton since
the stand-in opponent was replaced, so `GroundPass` no longer leaves one out). The hand chains 4 / 5 are ported since 2026-12-23 (before, the arms of a
launched fighter, motion 0x9d, went off; `_hands_unit`). The array it starts from already holds the legs turned with `koshi` by the look, the
ankles pulled back by the evaluator's own chains (`formats/animation.md` 2.3) [corrected 2026-12-23: "before the solve the leg chains turn with `koshi`"].
**Verified (2026-10-19) [C]** on `motion_world3.json` (the chains, plants and contact block captured, `tools/motion_capture.py`):
`test_fighter_pose.gd` with `SC3_POSE_LEGS=1` puts our pose into the game's current array, takes the state the pass carries from
the frame before (chains and plants, the contact entries' smoothed floor heights `+0x18 e + 0x14`, the feet's smoothed pitch pose
+0xe7c .. +0xe88) and runs `LegIK` on a flat floor: on the 4222 fighter frames at y 0 every leg slot 15 .. 22 matches the game
(median 0 in rotation and position; p90 <= 0.055 / 26 mm, the frames whose pose already differs before the IK; without the IK the
ankles and toes are 0.054 off in the median, p90 0.25). The port needed no change. Two traps of the check: the game poses the
costume's own skeleton (FUN_001c5f00 takes the clips' bone translations from the pose object's table `pose - 0x20 + 0x10 slot`,
set by FUN_001c4be0 from the model; only clips with header flag 0x8000 store translations, scaled by +0x3c0 for slots 2 .. 13 and
+0x3c4 for 14 .. 22), so a rig built from the motion pack's model has other leg lengths (the test measures the costume's offsets
from the captured matrices); and FUN_001de258 is gated by +0x3d90 (a model loaded), outside the captured ranges.


### 8.0.7 Look targets (2026-10-18) **[C code]**
FUN_001e50b8 (the 1ST task) sets the head's target (+0x4500 -> eased into +0x44f0 by 0.6, pose object +0x1d70, on +0x1d80 / +0x1d82,
flag 0x17) by value 7 and the eyes' (+0x44d0 -> +0x44c0 by 0.3, at once in the first 8 frames, copied to the spring context +0x320 =
fighter +0xee0, on = flag 0x18 and the eye objects' +0x34, `formats/model.md` 5.7) by value 8: 0 none; 1 the opponent's head (slot 5
of its current array) while free (FUN_001e4f20, a bool) / for the eyes while the opponent takes part and the fighter stands
(not in phases 6 / 7, flags 0x2373 / 0x2382 / 0x2390 / 0x2374, `+10 >> 12 != 1`); **2 the camera**: the render context's position
`DAT_00398a08 + 0x480` [L: the eye]; 3 the opponent's head while it takes part; 5 / 6 a slot (+0x4510 / +0x44e0) of the own / the
opponent's array. In the match-end window (FUN_0019e7b8 sets DAT_00419d4c, FUN_001a8898 counts DAT_0041a6d8 to 330 frames and starts
the next bout) value 1 also looks at the camera for the first FUN_001e5048 frames: 80 for the human player's fighter DAT_00419dd0 (`FUN_001af6c8`), 60 for the other
(the head not while +0x2320 = 5). Ported in `MotionVM.look_flags` (`camera_eye`, the viewer's camera position).

### 8.0.8 Contact pass (2026-10-18) **[C code; C on the capture]**
`sc3_hit_resolve_contacts` (0x1da030) runs at the world step's end for P1, then P2, whatever the hit test did. The defender `f`
returns at once unless `sc3_fighter_ready(f, 1)` (+0x5350 = 5, +0x5354 = 5 or DAT_00419e38, then phase 0x17 or +0x5360 = 5), its
class byte (+0x234c)+7 is not 5 / 6, DAT_00419d10 != 0 and +0x22c4 = 0. It sets flag 0x2a (`(+0x2371 or +0x23a6) and |+0x3b38| < 0.5`
-> the opponent's +0x3a74 = 0) and clears flag 0x24, the codes `+0x3bc4 + i` (i < +0x3ffc), `+0x3b78` = -1, `+0x3a8c` = 1, `+0x3d6c`
= 0; with +0x25b8 = 6 the result +0x3ac8 = 0 and it stops; a defender in a motion (+0x25b8 != 0) whose attack record (+0x3b50) has
+0x3a = 0 stops unless flag 0x238c and its previous result 0xf.
* **Clash / guard impact** (only while `|+0x3b38| < 0.5`): when both have a running window (+0x3b92 / +0x3b94) and the opponent's
  is at least 6 frames longer, `|opp +0x3b34| < 1/9` and +0x2586 != 0xf, it is a clash (state 1) unless both attacks guard each
  other's heights (flags & 0xb != 0xb and (a | b) & 0x18 = 0x18) or someone is airborne (flags 0x2390 / 0x2374); otherwise the
  opponent's +0x3a98 = 0x10 is taken (cleared) as a **guard impact**, or for P1 with the contact bit 19 (+0x3e88) when both attack
  with records whose flags & 0x18 != 0, windows +0x3ba2 / +0x3ba4 > 0 on both, heights +0x34 equal (1 / 2 / 4 / 8 / 0x10), nobody
  airborne and the classes +0x3b68 not 3: P1's +0x3a98 = 0x10. A guard impact gives the result 10 and the codes 2 / 5 at +0x3bc6 /
  +0x3bc8 (FUN_001d9820).
* **The guard decision**: with the attacker in its window (flags 0x238b, 0x2391, not 0x2392 / 0x23a9) the attack's id bits
  (record +0) meet the defender. Lying (flag 0x2373): 1 (guard) when the guard is held (flag 0x239a, not disabled by the ability word bit 0 or
  option 0x35) with flag 0x23a6 and meets a low (flags & 8, standing) or a special (& 0x10, crouching; FUN_001d9ff0), else 7 for flags & 4.
  Airborne: `sc3_guard_decide`, else 6 for flags & 0x40 or flag 0x2382 (not for the throws 0x81 / 0x24). Standing: `sc3_guard_decide`,
  else 1 (the guard held as above), else 4 when the attack is high (flags & 1) for a standing or mid (& 2) for a crouching defender.
  `sc3_guard_decide` (0x1d9838) maps the guard stance +0x258c (0 none) to the class 0xb (stances <= 0x56), 0xc (<= 0x74) or 0x12
  and tests the attack: 0x100 unblockable; without flags & 0x18 only the stances 0x1d, 0x22, 0x25..0x30, 0x41, 0x46 guard; per
  stance a height rule (e.g. 1 / 0x31 / 0x3b: flags & 0xb = 9, 2 / 0xf / ..: lows, 4 / 0x34 / ..: & 0xb = 0xb) and for many the
  attacker's guard windows +0x3baa / +0x3bae (high), +0x3bac / +0x3bb0 (low), +0x3b8a.. (`remake/engine/hit_resolve.gd` has the table).
* **Codes**: throw shapes (contact bits 28 / 52) of contacts 0..min(n, 18) with a pass 4..7 take +0x3b78 = the opponent's +0x3b74.
  Contacts 0..18 touched by the attack: pass 1 (guard) -> the first contact 3 (with the draw of the attacker's ability block: its
  +0x3bb8 < 4, +0x3a80 = 0, an MRG float below its +0x26ec +0x3c, the Legend skill Auto-Break (`04` 2.2.2), 0 and so never drawn true outside
  the Legend mode; then flag 0x53 on the attacker, which the defender's scripts test, and +0x3a56 = 1, the guard reaction state 0x16) or 2 (the draw failed),
  4..7 -> 1 on every contact, 0xb -> 6 on the first, 0x12 -> 9 on every; from contact 20 on a body contact (& 0x500000) without a
  pass gives 5 once, and a touched one turns a clash 1 into 2. Any pass copies the attacker's +0x3a88 to +0x3a8c.
* **Result**: a throw contact (+0x3b78 != -1) zeroes +0x3a64 and makes the clash 3; a clash 1 with a pass 4 -> 9 (+0x3a64 = 5, code 4 at
  +0x3bd8, FUN_001d9810), a clash 2 -> 8 (FUN_001d9810), no clash with a pass 4 in stance 0xf -> 9; +0x3ac8 = the pass, or 0xf when
  +0x494 != -1, else 0.
Ported: `remake/engine/hit_resolve.gd` (`HitResolve`, after HitTest in `WorldStep`; the viewer's bout runs it between its two
fighters). With the frame order of 8.0 and the hit test of 8.0.5 the result differs in 1 / 4 of 5007 steps on `motion_world1.json`
(none of them clean) and in 0 / 1 of 5918 on `motion_world2.json`; the codes in 0 / 1 of the clean ones. Not ported: the training mode (FUN_001d58f0, logged)
and the 2ND task that reads the codes.  The Legend ability's event bits run (section 12.1) [corrected 2026-11-26: earlier only 0xc and
0xe].
### 8.0.9 Hit side and hit reaction (2026-10-18) **[C code; C on the capture]**
**Hit side** `+0x3b4c` (FUN_001d92c0, the relation P1's 1ST task runs for both fighters): after the bearing `+0x3b34` the relative bearing
is `+0x3b38 = +0x3b34 - +0x16f4` (the pose root yaw, `formats/animation.md` 2.3); unless the fighter is thrown (`+0x2384` with
`+0x2586` 0, 2 or 3) `+0x4398` = row `0x4270f0 + 0x20 * info(+0x234c)+0x24` (`+0x26` with flag 0x13 or 0x22; both fighters of the capture:
row 0, row 1) and `+0x3b4c = row[min(15 - (min(int(wrap(+0x3b38) * 4096), 0x7ff) >> 7), 31)]` (`cvt.w.s` toward zero, `sra`). It is
the only writer; `+0x3b38` changes later in the frame (FUN_001e37a0 turns, the pose step adds the change of `+0x439c`), so the
captured `+0x3b38` does not give the side. On `motion_world1.json` the side matches in all but 3 / 0 of 5007 steps (P1 / P2; 543 / 457
without the root yaw); the root yaw also fixes P2's flag 0x2e (407 -> 1 steps).
**Hit reaction** (the reaction part of `sc3_fighter_task_2nd_hitreact` 0x1dacc0 .. 0x1dc700, `09` 5 / 6): the defender's hit type
`+0x3ac8` from the contact pass (8.0.8) gives the damage pool (`+0x3a20 / +0x3a24 / +0x3a28`, `sc3_apply_damage_pool`) and its ratio
`+0x3a70` (class, side `0x4c4a98[+0x3b4c]`, stance / airborne rows by DAT_00523a30[side] = the last value 0xa that was not 0, which the 1ST task keeps right
after the weight share (B03 0x1d7288; never reset) [C code; C capture: all 6,242 fighter frames of `shake_slams1.json`; the port wrote it nowhere until
2026-12-23, so a stun or airborne hit lacked its x 1.03 .. 1.26], the combo decay `0x4c4b08`, the abilities), the
KO test, the reaction motions of the reaction table (`+0x3c18`, 0x34 bytes an entry, slot `k` of hit side `s` at `e + (4k + s) * 2 + 4`)
on channels 0 / 1, the value 9, the stun clock (`+0x3a48 / +0x3a4c`), the knockback group of the attack record (`+8 + 6g`: speed,
yaw, pitch) as an impulse (FUN_001e4830) and the knockback state (FUN_001e6f20). Ported: `remake/engine/hit_react.gd` (`HitReact`,
run by the capture check with `SC3_REACT=1` after the world step, and by the viewer's bout as each fighter's 2ND task). On the capture the
reaction fields follow the contacts: with the contact pass right (8.0 / 8.0.5) the layer weights differ in 0 / 0 of 537,230
clean words on `motion_world1.json` and 0 / 0 of 618,450 on `motion_world2.json` (32 / 22 and 0 / 1 in all steps). Not ported: the
training-mode paths and the spark effects (FUN_001dc898, a hook; decoded in `formats/motion-commands.md` 5).  The statistics counters FUN_001a32f0 / 3240 / 3500 and the Legend
ability's event bits run (sections 12, 12.1).
**The 2ND task's tail** (0x1dc700 .., `HitReact.tail`, also run by the viewer after its world step): the status flags `+0x2370..`
copied to `+0x23c6` (0x56 bytes, the previous frame's flags for the queries); FUN_001d95f0: from slot 2 of the current array, flag 7 =
its y axis points down, `+0x43b0` = -atan2(z.y, |z.xz|) and `+0x43ac` = atan2(x.y, |x.xz|) (|xz| negated with flag 0x17; turns), the
previous ones in `+0x43b8 / +0x43b4`, the change's sign in `+0x43c0 / +0x43bc`, and the quarter classes `+0x43aa = ((int((+0x43b0 +
h) x 4096) >> 10) & 3) + 4`, `+0x43a8 = (int((+0x43ac + h) x 4096) >> 10) & 3` with h = 3/16 rising, 1/16 falling (queries 0x19 /
0x1a); FUN_001d9160: the stance lean of FUN_001d9108 (`+0x4358` 1 left / 2 right, frame `+0x435c`): `+0x4364 = max(sin(frame / 120
turn), 0) x 2/9` (negated for 2), the frame stepping 6 more while under 1/4 turn, over after 3/8 or once attacking; without one
`+0x4364` decays by 0.95 (0.6 attacking); `+0x2014 = +0x4364`, `+0x2010 = facing + +0x4360`; unpaused: `+0xc32 = 0`, `+0xc30` =
value 0x2b, `sc3_life_update` (0x1e5590: in phase 2 outside mode 8 the life regains the ability block's `+0x48` x `+0x3a04`, at most
240, `+0x3a1c` bit 6, and with a battle rule set (DAT_0041a1f4) FUN_001d5150's rate x `+0x3a04`: rule 0x1e adds its value (the Legend
skill Regeneration), 0x1d (Poison) subtracts its, 0x3e its own while status flag 1 (`+0x2371`) is set, 0x2d / 0x2e add value x
`+0x4198`, 0x53 subtracts phase time / (u8 DAT_0039955f x 10) + 0.5, kept above 0 under the flags 0x1c / 0x14; 0x1d and 0x3e
start a sprite puff every third frame, 0x1e every seventh (`formats/stage-geometry.md` 6, `04` 2.2.2) [C code, 2026-11-22]; in the
phases 1 / 2 / 0x1d FUN_001d5550 runs the rules 0x15 / 0x53 (FUN_001d5110), and a K.O. under rule 0x53 calls FUN_001d5880; in phases 1 / 2 / 0x1d the bar `+0x3a18` drops to the life at once, the kind of the lowest bit of `+0x3a1c` to
DAT_00523d38[side], or rises by 2.4 (phase 1), 7.2 (0x1d), 10 (mode 8 with full life), else 5 while battle rule 0x53 is on for either side or 1
[corrected 2026-11-22: not dongle options], 0 after the round; below the KO line `+0x3a14` the life becomes -1e-8 x `+0x3a04` and the round result 1 unless in state 1; phase 5 only in the
team / survival modes), the statistics FUN_001a35d8 (B03 FUN_001a3618, section 12); the task counter `+0x4388`. On `motion_world2.json` the tail's fields differ in
at most 2 of 3990 clean steps. The finger clips FUN_001e7ff8 / FUN_001c8b20 are ported in `remake/engine/hand_pose.gd`
(`formats/animation.md` 2.5). FUN_001e69d8 is ported in `remake/engine/weapon_mech.gd` (the weapon mechanics, `formats/model.md` 5.8): the script values 35 / 36
(DAT_004c4268) set the mode byte `+0x3e` (1..4; 0 leaves it) of the weapon's kind-20 `__SCISSOR_` objects (FUN_001d2d08) in the
spring context's groups `+0x30` / `+0x50` (8 each: the objects whose grandparent's index byte is 21 / 22, FUN_001ca468), values 37 /
38 (0x4c4270) the byte `+0x38` (0 / 1 / 2) of the kind-19 `__SPIN_` objects (FUN_001d2938) at `+0x28` / `+0x2c` (parent index 21 /
22). FUN_001e6838 (ported: `HitReact.spring_modes`; skipped in scene 0xb or without the weapon object +0x22d4, FUN_001e6c10) sets
the chained weapons' spring mode (spring context `+0x1c` = fighter `+0xbdc`) and weight (`+0x24` = `+0xbe4`, kept in `+0x2604`),
which their kind-1 joint springs read (`formats/model.md` 5.6 "Chained weapons"): Ivy / Aurelia (0xb / 0x4b) value 4 = 1 -> mode 1
at weight 1, = 8 -> mode 2 at weight 1, else mode 1 with the weight easing to 0 by 0.05 a frame, the weapon object's `+0x6a` =
0x10 while value 4 = 2; Maxi / Li Long (4 / 0x51) mode 1, weight 1 with value 4 = 3 or flags 0xe / 3, else easing to 0 by 0.5
(flag 0x1b) or 0.05; the others mode 0. [corrected 2026-10-19: the earlier text had flags 0x13 / 0x1e and "0.5 attacking"] **FUN_001e9258** (after the springs; ported:
`HitReact.weapon_scales`) [C code]: for Miser (resource 0x41) it clears the weapon slot `+0x4310` of the current array in mode
DAT_00419d02 = 2 (the loading profile, `03`); for the others it writes the scale vectors of the weapon slots buki_1..buki_9 (fighter `+0x1660 + 0x10 i`, which
the pose evaluator FUN_001c73a8 multiplies into the slots' axes with +0x3c4): buki_1 / buki_2 take `+0x52f0 + 0x10 i`, stepped by
`+0x5310` toward `+0x5330` (FUN_001e91f8: the step stops at the target and becomes 0), the others 1, times the ability block's
`+0x1c` (1 in the captures). Command 3002 `RAMP_WEAPON_SCALE` sets the target and step (`formats/motion-commands.md`; the
earlier port wrote the target into the step word), FUN_001d6918 starts them at 1. The viewer scales the `buki_N` bones by them. The face controller FUN_001d3338 / FUN_001d3c90 (`+0x4630`) is ported in
`remake/engine/face_ctl.gd` (`formats/animation.md` 7).
### 8.0.5 Hit detection (2026-10-18) **[C code; L on the capture]**
FUN_001b8d80 (the step's end, both fighters in state 5 at `+0x5354`) over the owners' hit shapes (`+0x210`, a list through `+0x10`;
record: `+0` u64 id bit, `+0xc` active, `+0xe` type, `+0xf` layer, `+0x18` vtable). It flips DAT_00424a84, moves every shape
(vtable +0x14, B03: sphere 0x1b9958 = A10 FUN_001b9980, centre `+0x30` = local `+0x20` x slot `+0x5c`, the last one in `+0x40`;
capsule 0x1b9b38: its two local end points `+0x20 / +0x30` x slots `+0x80 / +0x84` into the pair `+0x40 / +0x50` or `+0x60 / +0x70`
by the flip, so the capsule sweeps the quad between last frame's segment and this one's), lets the spheres of layers 6 / 7 keep
their base radius `+0x54` or grow 5 cm and drop 10 cm within 0.2 m of the floor while the fighter's attack zones miss those layers
(FUN_001dcbd0), then tests every active P1 shape against every active P2 shape whose bit its layer's mask has not got (vtable
+0x2c prepares, +0x1c tests: sphere vs sphere when the centres are nearer than the radii; capsule: the quad's two triangles,
FUN_001b7c00 in their own frame, vs a sphere, FUN_001b8378: inside within the radius of the plane, or near a corner or edge, vs
another quad's triangles, FUN_001b8070: one edge crossing the plane inside), and every P2 capsule against P1's shapes. A hit sets
the other's id bit in the mask of the shape's layer, owner `+0x000 + 8 x layer` (64 per fighter). The activity: every motion
start with an attack (FUN_001b9448) = 0xfffd | the attack's zone mask (record +0) and layer 0x13 on; a defence or no attack
(FUN_001b6598) = 0xfffd, layer 0x13 off; layer 0x14 follows flag 0x23ad every 1ST (FUN_001e9038). Ported (`remake/engine/
hit_test.gd`, `HitTest`, in `WorldStep`; the activity in `MotionVM.hit_shapes / hit_layer / hit_layer_ramp`). The shapes' centres
and radii stay as built (a PINE trace of every `+0x210` shape over 2500 frames: only the layer 6 / 7 radii and the capsules' end
points change), the activity only at motion starts. `motion_world2.json` (`motion_capture.py --world`, 6000 frames) keeps the
activity words of every shape per frame (`act`); against it the port's activity differs in 8 / 0 of ~120,000 shape steps (P1 / P2)
and the mask words in 119 / 115 of 95,760 (0.12 %). Two faults of the capture check made the earlier ~24 %: the 0x90-byte shape
copies overlap (spheres lie 0x60 apart), so the activity written into each copy was read from the previous one's bytes, and the
hit test took frame k's array pointer `+0xb94` (the current array, which turns every frame) with frame k + 1's arrays, i.e. last
frame's pose: the masks lagged by a frame. The contact resolution `sc3_hit_resolve_contacts` is ported (8.0.8), the 2ND task's hit reaction too (8.0.9).

### 8.0.4 Throws in the world step (2026-10-18) **[C code; C on the capture's two throws]**
* The motion command 26 (FUN_001b51c0, `THROW_HOLD(motion, clip)`) holds a throw when the opponent's files are in (`+0x5360` = 5,
  the load state of FUN_001e28e8, so true in any bout), it is not in a hit state (`+0x25b8` = 0) and the phase is not 10: DAT_00419e04 = the thrower, DAT_00419e0c = 0, DAT_005239d8 / dc / e0 = the thrower and the
  victim's motion and clip; the thrower stands at the victim's point and the victim at its height (an airborne victim lands: its
  flags 0x15 / 0x12 cleared through `sc3_set_opp_flag`, the deferred flags `+0x24c8 / +0x251e` of the opponent that FUN_001b3a28
  applies at the world step's start and again in the feet task, section 12.1, so none waits for the next frame unless a fighter is held); on the victim's first hold (`+0x3a60`) both turn to face each other by the throw
  clip's base turn (pose layer 2's clip, kept in `+0x43a0`), else the victim's root samples restart; the thrower's flag 0x1c rises
  with the motion: FUN_001b3aa0 sets it and ORs its bit into fighter + 0x408 c + 0x3f0, which with the channels at fighter + 8 is
  the current channel's `+0x3e8`, the restore mask FUN_001b3c50 applies when the motion ends from the snapshot `+0x3e0`
  that FUN_001b3b68 took at its start and that never holds the flag (`07` 6.5 "The flags' snapshot"), so the flag falls with the thrower's throw motion [C code; C capture: `motion_pads1.json`
  set 6, the taken throws' flag 0x1c falls on frames 359 and 893, the frames the thrower's channel-1 motion 0xd0 / 0xd4 ends].
* The next world step starts the victim's motion (FUN_001b5378: channel 1, mirrored: sc3_motion_start sets bit 15 of both clips,
  and FUN_001b5b40 takes such a clip from pack slot 8 + its bank, the victim's slot 8 being the thrower's own pack, `07` 6.5; the
  captured victim motions 0x22a8 / 0x22ac run 160 and 190 frames), counts the throw, sets value 9 = 0xd, the
  damage `+0x3a20 / 24 / 28` from the thrower's attack record (s16 +0), stops both (FUN_001e3fe8) and starts the thrower's trail.
* While either fighter holds flag 0x238c the step runs the throw sync instead of the body push: on its first step the thrower's
  root move is taken back out of its array and 1/16 of it becomes the thrower's drift `+0x4480 / +0x4488` (`+0x46e4` = 0x8000), or,
  when the thrower's attack record +0x3a is set, the victim's reversed (0x10000, DAT_0041b3ec = 1); at step 0x10 both drifts stop;
  the victim takes the thrower's height while its player +0x418 is under +0x437c. The tracking (FUN_001d92c0) then subtracts the
  throw clip's base turn from the bearing.
Ported (`MotionCmd.throw_hold`, `WorldStep.opp_flags / throw_start / throw_sync`, `MotionVM.set_opp_flag`, `MotionVM.relation`);
`motion_world1.json`'s two throws (set 13) match. The catch is the hit detection's (contact 4, the victim's motion 0x2295, `09`
9.3), so the port's bouts throw. Until 2026-11-28 the port put the flag's bit into the set mask `+0x3f0` and left pack slot 8
empty: the victim's mirrored clip had 0 frames and its motion ended the next tick, and the thrower kept flag 0x1c for good, so
FUN_001abb68 (phase 3 holds while either fighter has it) never ended an attract bout whose winner had thrown (`test_bout.gd`
`_throw_flags_test` / `_throw_test`).

### 8.0.3 Ground pass (2026-10-18) **[C code; C on the capture]**
FUN_001de698 (skipped for fighter-info byte 7 = 6): FUN_001c8f68 fills the pose object's contact block (fighter +0x1f30, eight
entries of y, floor, touching, kind, y over slot 0) from the slots of DAT_004c3288 = 0 (placement), 17 / 21 (the feet: ankle or toe,
whichever stands lower over its floor), 1 (the root, floor = the highest of three points 0.1 m around it), 5 (0.15 m before the
head), 16 / 20 (knees, kind -1), 3 (mune2 with the midpoint to slot 4); an entry touches within 0.25 m (0.2 airborne). The
correction `+0x1ff4` (= `+0x4354`) is, airborne, the floor of the entry with the least clearance below the root, on the ground a
quarter of the way from the placement's height to the floors of the two lowest touching entries. A negative correction (or a
landing state) runs the gravity ramp FUN_001d5c88 (`+0x4380` += 0.001 up to 0.006; flag 0x20 below -0.2); otherwise the position's y
takes it and the ramp and y speeds clear. A landing with flag 0x2373 (or the +0x3e8 bit 4 / 0x2390 cases on the ground) slows the
inertia by 0.7; on the ground (no 0x2390 / 0x2374) the inertia `+0x4470 / +0x4478` is damped by `+0x25fc` = 0x3f5abfff (0.8545; 0.91
with flag 0x2373). Ported (`remake/engine/ground_pass.gd`, `GroundPass`, in `WorldStep`, floors from `StagePush.floor_at`): on
`motion_world1.json` the inertia mismatches drop from 269 / 295 to 4 / 5 clean steps (P1 / P2 x) and y from - to 8 / 13; the
correction itself differs by about 1 mm in ~3 % of the steps (the game reads the placement's height of one correction earlier).
Not ported: the slope descent `+0x4198` (with DAT_0041a7f4, logged). The legs after the pass: 8.0.6.

**The landing** (2026-12-09) **[C code and disassembly; C on the captures: the one-step check's flag 0x15 mismatches 13 -> 6 over eight captures, none left on `motion_world1` / `4` / `pads3` / `world3` / `world6`, no field worse]**: the next frame's 1ST task
(FUN_001d72b0, B03 0x1d7288, after the pad and the floor cache, before FUN_001e7b20 and the relation) ends the airborne state flag
0x15 (`+0x2385`). It lies behind the task's early returns [C code, B03 0x1d7288]: in the select's scene (DAT_0041ad08
[0x41a708] = 0xb) the task steps the flags and the motions and returns before it, and it returns as well while
`sc3_fighter_ready(f, 1)` fails or the memory profile DAT_00419d02 [0x419702] is 3 (mode 0x12's, `03` 2.4.1 "The memory profile"); a fighter held by the
pause controller (`+0x22c4`) leaves the task right after its input flag 0x1e. Ported 2026-12-23: `MotionVM.fighter_step`, the select's part `_select_step` (flag
deltas, both channels, the blend channels, the speed scale, the movement, the pose step), `MotionVM.ready`; the select's previews run under the scene
word 0xb (`_step_gates_unit`). With the flag set, `+0x4484 + +0x4474 <= 0` and (B03, `10` G1) flag 0x32 not 1, it walks the probe list
DAT_00429ac8 [B03] = 5, 1, 0x15, 0x11, -1 through FUN_001c9770 [B03 0x1c9748] (B03 0x1d79a0 .. 0x1d79b0: a0 = fighter + 0x1f30,
a1 = the list's word; the touching words of contact entries 4, 3, 2, 1 that this pass wrote, the same test as query 0x57); the
first that touches lands the fighter: `+0x4424` takes the ground height `+0x4374`
(FUN_001bed58's, 8.0.2) when it is less than 2 m away, flags 0x12 and 0x15 clear (with 0x15 the anchor `+0x20a4`) and FUN_001df368
restarts the previous root samples (`+0x60`) of clip players 0..3. Flag 0x15 rises with ANCHOR_POSE (command 56, FUN_001e8498)
and hit type 5 with `+0x45a` = 1. While it is up the root slot does not move the fighter (FUN_001df050) and this pass corrects it as
airborne: the entry with the least clearance, an ankle or a toe, goes to the floor, so the placement lies a sole's height (8 .. 25
cm) under it. The remake lacked the landing (`MotionVM.land`, ported 2026-12-09): after the first ANCHOR_POSE a fighter stood on
the spot with its feet through the floor (`motion_world2.json` set 5 run free on the captured pads: P2 from frame ~612; fighter-frames
with a sole or a toe tip more than 5 cm under the floor 1156 before the port, 95 after, the game 101, 92 of them the same; sets 10 /
15 unchanged at 141 / 29 against the game's 144 / 29; `test_bout.gd` `_landing_test`, `test_motion_vm.gd` `_landing_unit`).

### 8.0.1 Hit knockback (2026-10-18) **[C code; C on the capture]**
The hit reaction (`sc3_fighter_task_2nd_hitreact`, by the reaction kind `+0x3acc`: 1 -> kind 2, 5 / 6 -> kind 1, 7 -> kind 3) starts
a knockback with FUN_001e6f20: `+0x3ad8` = kind, the push `+0x3ae0 / +0x3ae8` = 0, the factors `+0x3af0 / +0x3af4 / +0x3af8` = 1,
value 0xd = 1 / 5 / 7. Every frame of `sc3_fighter_task_1st` (FUN_001e7188, between FUN_001e6490 and the integration FUN_001e4090,
which adds the push to x / z) then:
* ends it (kind, push, `+0x3af4`, value 0xd = 0) in the states 0x11 / 0x12, with flag `0x23bf`, for kind 1 off every airborne flag
  (`0x2382`, `0x2390`, `0x2374`), for kind 2 without flag `0x237f`, for kind 3 at value 0x14 = 9 (or 0 on the ground);
* decays the push by `+0x3af4`;
* by value 0xd: 1 -> 2 once `+0x3ac0` reached the row's frame count and `+0x3ab4` x the row's rise factor exceeds the y speed
  `+0x4474`; 2 -> 3 at the first impulse that moves; 3 tilts the anchor matrix `+0x43e0` (set by command 56, `formats/motion-commands.md` 3; FUN_001e6e10: Euler (x, y) of the table
  DAT_0042a218 by the stick `+0x22f8 & 0xf`, about the axes of **the drawn view** `*(DAT_00398a08 + 0x44c)`, the render context's view matrix as the
  frame before's camera left it: the player rolls a launched body on the screen [corrected 2026-12-23: "the scene matrix", which the port
  took for the identity]; port: `MotionVM.view`, `knockback_turn`) and
  pushes; 5 / 7 push with the hit's impulse `+0x2304` until one moves (-> 6 / 8, the index kept in `+0x3adc`) or the frames run out;
* counts `+0x3ac0 / +0x3ac4` while flag `0x237e`.

The impulse FUN_001e6fa8 adds `speed x +0x3af0` along (its turn + the camera's yaw DAT_00419dd8, + 1/2 for side 2, + 1/2 with flag
`0x239f`) and caps the length (kind 1: the impulse's factor x `+0x3af8` x the stance class's base at row `+0x54 + 0x10 x +0x3a5c`;
else the row's cap `+0x70` x `+0x3af8`); a moving push decays `+0x3af0 / +0x3af4 / +0x3af8` by the row's `+0x74 / +0x78 / +0x7c`;
with `+0x39d8` set it halves the push instead. The rows (DAT_0041a664 -> 0x426bb8, 0x90 bytes per kind): `+0x68` frames (4 for
kinds 1..3), `+0x6c` rise (kind 1: 0.59), `+0x70` cap (kind 2: 0.01, kind 3: 0.02), impulses (turn, speed, cap factor) at `+0x80 + 0xc
x index` (running on into the next kind's row). Ported (`MotionVM.knockback`); on `motion_world1.json` the push and the factors match
the game on every clean step but one, and since 2026-12-23 (`knockback_push` in the EE's arithmetic, 8.0) they equal it bit for bit on
every clean step of the captures, the 84 frames on which the stick pushes a launched body among them (`ai_ability3` set 9, `ai_astaroth` 1,
`ai_rare1` 9) [C capture]. The start is the hit reaction's `HitReact._knockback` (`remake/engine/hit_react.gd`,
FUN_001e6f20), run in the viewer's bout.
* **The hit's spin** [C code; C capture, 2026-12-23]: FUN_001e8388 [B03 0x1e7ea0] leaves a knockback group's speed / 100 in `+0x3afc` and an axis in
  `+0x3b00`: (the hit height's direction, table B03 0x429d00, in the attacker's placement) x (the attacker's facing).  The table's entries without
  a direction hold (0, 1e-6), not 0, so the axis keeps a length of 1e-6 and the speed stays (only below 1e-7 both are cleared).  FUN_001e4090
  [B03 0x1e3ba8] then turns the anchor matrix `+0x43e0` by speed / 72 turns a frame about the axis, in the placement's frame, and fades the speed by
  0.985; flag 0x47 (`+0x23b7`) drops the anchor `+0x20a4` instead.  In `motion_joints8.json` set 1 the captured anchor turns by exactly this on each of the
  14 frames before the stick moves (0.000 degrees off).  Port: `MotionVM._spin` (`_spin_unit`); before, a launched body did not turn over.
* The camera's midpoint `DAT_0041a640`, distance `DAT_0041a660`, yaw `DAT_00419dd8` and its smoothed `DAT_00419ddc` (rate limited to
  1/36 turn a frame, scaled by both fighters' `+0x1cac` / `+0x2c` factors) close the step.

### 8.0.10 Steps on the floor and the weapon tip (2026-10-19, 2026-12-25) **[C code, C capture]**
The music manager 0x425be0 also follows the feet (A10):
* **FUN_001bcce0** (the world step, after the follow and the leash, before the ground pass): per side the ankles' heights over
  the fighter's position `slot 21 / 17 .y - (+0x4424) - 0.13 x +0x194` (the hip scale +0x3c4, set with the body scale by
  FUN_001bca58 in every round's stage set-up, `8.0.2` "The probes' reset") at `+0x100 + side x 8`, the root's height over its floor at `+0x130 + side x 4`, the ankles'
  origins at `+0x00 / +0x10 + side x 0x20` and their moves since last frame at `+0x40 / +0x50`.
* **FUN_001bce30** (foot k): with the resource's thresholds DAT_00425a98[id] = (lift, land) mm ((15, 10) for most; 5: (65, 62),
  14: (35, 30), 18 / 32: (25, 20), 34 / 39: (35, 30), 35: (30, 25)): above the lift the state `+0x110 + side x 8 + 4 k` becomes 4
  (returns 3 when it was 1), under the land it becomes 1 (returns 2 when it was 4: a landing), in between it stays.
* **FUN_001bcef0** (after the world task, both fighters): FUN_001bf060 for the root (the surface DAT_00425d20[side]) and the
  ankles 0x15 / 0x11 (their floors, surfaces `+0x120 + side x 8 + 4 k`); while flag 0x16 is set, 0x13 clear and the body probe
  0x25 (0.1 m to one side of slot 2) is over 0.3 m above the floors of both ankles (probe 0x26 on the other side only tells which of the
  two is the higher, a word nothing here reads) [corrected 2026-12-25: "both body probes 0x25 / 0x26 are over 0.3 m", which lost the
  steps of a fighter lying on that side], a landing plays the step FUN_0027b040(foot,
  surface, 0x5e) - the stage bank's entry `19 surface + (frames since the side's last step < 8)` (DASH / DASH2), or with value
  10 = 1 `19 surface + foot + 1` - and, when the ankle is within 0.3 m of its floor, kicks the floor dust FUN_0029e558 (on grass,
  surface 5, also the particle pool "Grass" FUN_002813a8 every other frame: 16 blades of the pool kind 4 (task FUN_0027ebf0 /
  FUN_0027eda8, config DAT_00465350: life 120 frames, speed up to 0.01 m a frame along `normalize(random + (0, 0.2, 0))`, gravity
  -0.00015, the stage wind x 1.8, alpha 196, UV entries 2 / 3 of the sprite byte +0x68 = 0x25 of the list +0x34; the same pool
  for the hits on grass, FUN_002806c0, 8.0.2); flag 0x12 is kept at `+0x170 + side x 4`. On stage 15 from
  layout 8 the slots of DAT_00425b98[(frame / 2) % 5] (hands, elbows, knees, head) under 0.18 m over surface 10 and feet on it kick
  dust too. FUN_002811b8 (the grass under a rising foot) is empty, FUN_00284928 a link-cabinet message.
* **FUN_001bdbc8** (the follow FUN_001e60b0 after the push): `DAT_00425bc0[side]` sums the pushed distance `+0x438c`; past 0.4 m
  (not in water, flag 0x34) the slots 17, 21 (and 5, 1, 9 on surface 7) kick dust and SE 0x67 (SE_SLIDE, volume 0.6) plays once
  (DAT_00425b90[side]) until the fighter stops (`+0x438c < 0.01`).
* **FUN_0029e558** (the dust at a slot): floor point under the slot; velocity `+0x4520 - the slot's move since last frame`, `s =
  0.625 + weight / 400` (kg, at most 400), `n = int(|v| s / 0.035) + 1` smokes of FUN_0029f158 (size `0.1 s` x 0.75 each, life 60,
  velocity `v s` x 0.625 each, turned by up to +-1/16 turn after the first; alpha 0.6 for one, 0.8 for two, x 0.75 each).
  "Last frame" is the previous matrix array (`+0xb98`), whatever ran in between [C code, 2026-12-24].
* **Command 2007** FUN_00280750 [B03] [C code, C data, 2026-12-24; corrected: unnamed]: the same dust at the eight slots 1, 5, 9, 13, 16, 17, 20, 21
  (0x4d5a78 [B03]) on the surface under the root. One pack uses it, a5/0633 (motions 0x141, 0x148, 0x170, 0x171, 0x179, 0x181, 0x203, 0x214, 0x26c .. 0x271). A script
  runs before its frame's pose, so its "last frame" is one further back (`FootSteps.script_dust`).
* **FUN_00281d30** [B03 0x281778] (the feet task, both fighters' steps first, then both weapons) [C code, C capture, 2026-12-25; before
  only named, the port had none of it]: the **weapon's tip**, the point of hand 0 of the table DAT_00424d70 [B03 0x424770] (a vector by the
  resource id `+0x2322`, 0x30 at most) in slot 23's frame, is kept a frame at 0x53c910 + 16 x side.  While the fighter's attack is active
  (flag 0x1b, `+0x238b`): a tip under 0.35 m goes onto the floor below it (FUN_001bf720 writes the height and returns the surface), and on
  grass (5) it throws up four blades of the pool "Grass", more than 10 frames after the last ones (DAT_00465cc0[side]); and for the four
  longest arms, those of the resource ids 0xb Ivy, 0xc Kilik, 0x11 Nightmare and 0x12 Astaroth, the segment from slot 23 to the tip is cast against the walls of the
  grid column of the tip a frame ago (surface class 15 passed): a hit on another class than 12 (ring out) and 14 strikes the sweat's drops
  (FUN_002aad18 [B03 0x2aa760], command 6002's class) in orange (1, 0.75, 0), speed -0.05, life 15, at the wall **every frame**, and plays SE 0x32 (Ivy: SE_SCRAPE_METAL), 0x34
  (Kilik: SE_SCRAPE_WOOD) or 0x33 (SE_SCRAPE_METAL2) at volume 1 when the last touch (DAT_00465cb8[side]) is more than 10 frames old.
* **Under the K.O. replay** the feet task stops (its test of the freeze DAT_00419e38 comes after the statistics), and each fighter's own 1ST task
  (B03 0x1d7288) runs FUN_001bcce0, FUN_001bcef0 and FUN_00281d30 for it on the matrices the playback restored: the steps sound, kick dust
  and the tips spark once more live, besides the recorded dust (type 5 of `2` "The K.O. replay") [C code, 2026-12-25; corrected: the port
  had no steps in the replay].
* **Checked** [C capture, 2026-12-25]: the foot words of six `--world` captures, 36,782 pairs of neighbouring frames, equal the port's
  (the moves bit for bit: VU0 subtractions; the heights FPU sums cut toward zero; every contact state), and in `tip_wall.sc3cap`,
  `tip_grass.sc3cap` and `tip_staff.sc3cap` (scripted bouts of Nightmare and Astaroth by the wall of stage 23 and on the grass of stage 0, Ivy and Kilik by that wall, `tools/pad_scenarios.json`) the last tip bit for bit and
  the frames of the blades and of the wall on all 8,388 pairs, with 162 frames in the wall, 19 of its sounds and 18 times blades (`test_foot_steps.gd`, `SC3_STEPS_CAPTURE` +
  `SC3_A4_DIR`).
Ported: `remake/engine/foot_steps.gd` (`FootSteps`, run by `WorldStep` from `Bout.world_step`; the viewer plays the steps
on the stage bank and spawns the dust with `FighterFx.spawn`) and the grass blades: the pool "Grass" (FUN_0027f408(4), init
FUN_0027ebf0 copying the row 0x465350, frame FUN_0027eda8, end FUN_0027efe0) draws through the effect manager's texture list
PTR_DAT_0043f830 + 0x34 (FUN_00206118 marks sprite 0x25 of it), the effect set a2/0000: sprite 37, the 32 x 32 soft-dot texture
(the burst rows of DAT_00465050 name sprite 0x24 = the 8 x 4 smoke sheet the same way) [C code]; the UV table 0x53df30 (read live
from a save state of 0522) holds per cell four corners of an 8 x 4 grid's bottom row (cell k: u k / 8 .. (k + 1) / 8, v 0.75 .. 1),
and a blade takes cell 2 or 3 [C]. A landing on grass (FUN_001bcef0, in the landing branch: the ankle within 0.3 m of the floor)
spawns one blade on odd frames (DAT_00399590 & 1) at the ankle lowered by the lift threshold DAT_00425a98[resource id] mm;
FUN_002806c0's hits on grass four. Per blade: velocity `normalize((r - 0.5) x 3 + (0, 0.2, 0)) x 0.01 r`, gravity -0.00015 a
frame, life 120 frames, white at alpha 196 in bytes (128 and 98 of the packets' 128, as the bursts' of 8.0.2), the stage wind x 1.8 at the blade added to its position, its height `0.1 cos(phase)` with the
phase advancing by `2 |wind|` (the flutter) and its spin by `cos(2 |wind|)` turns; 16 particles, the oldest spawn reused.
Ported (2026-10-19): `remake/engine/grass_pool.gd` (`GrassPool`), FootSteps' `grass` events, the viewer's quads (draw type 5: half
0.5 x scale 0.1, turned counter-clockwise by the spin) [C code].

### 8.1 Visual side effect: attack wind **[C]**
Every attack blows a wind gust once, on the frame its status flag 0x21 (inside the active window `rec+0x36..0x38`) turns on
(FUN_001b5ed0 -> FUN_001e8190): strength from the attack record's knock-back speeds of groups 0, 1 and 5 (`(max + 100, at most 300)
/ 15`, 6.7..20), life 6 frames per unit, direction by the hit kind (`rec+0x34 & 0xf`) and the attacker's facing, starting at the
hand, foot, weapon or root slot the attack flags select.  It moves along the facing and pushes the spring bones of everyone in its
wake (cloth, hair, weapon tassels); the hit-effect code adds radial blasts (`WindLBom`).  Formulas, an emulator capture and the port:
`formats/model.md` 5.6 "Stage wind".
The **ring edge** is marked in the stage collision: polygons in bands at the edge carry a level 1..3 (`stage-geometry.md` 6) that
FUN_001bcbf0 copies to the fighter standing on them (`DAT_00425d98[side]`); the music manager plays the danger music from it and the
`WindRing` emitter blows an updraft of `0.25 x level` on that fighter **[C]**.

## 9. CPU opponent (AI) pipeline *(draft)* **[C structure]**
Per frame: `sc3_ai_think` (0x22e1c8 [B03 0x22dce0]) -> events -> tactic -> command record (07 section 1) -> pad (`0x251758`). The B03
code of each step: `07` 1.6 (the framework and its tables), 1.7 (the command VM), 1.8 (think), 1.9 (the situation keys).
1. **Level**: `brain+0x15fc` = AI skill level 0..6. Its default comes from `0x2318a8` [B03 `FUN_002313c0`, C code], the last call of the
   full reset `FUN_0022d6d0` (9.9); it switches on the stored game mode `DAT_00419d1e` [B03 `DAT_0041971e`, `03`] and returns early when
   `DAT_0041971c` is set, in mode 0xf, or while the level tables are not loaded (`DAT_0044f3c8`, set by the boot loader `FUN_001d4168`
   with `FUN_002318a0` / `FUN_002318b0`, which reads the tables from chunk 0xc of `DAT_0041aa24`): mode 0 / 0xc: level 0; mode 1
   (Standard): level = `+0x1604` = clamp(battle - 1, 0, 6) (`DAT_00419d20` [B03 0x419720] = the battle number); mode 2 with the
   sub-mode `DAT_00419d24` [B03 0x419724] = 0xb..0x10: per-battle byte tables (`DAT_0044fa2c..0x44fa58` [B03 0x44f42c..0x44f458], the
   "arcade level"/"timeattack_* level" tables named at 0x4cfad8); modes 0xb / 0x12: tables indexed by the difficulty `DAT_00437ef8` [B03
   0x4378f8]; any other mode keeps the level. It ends with the two setters (9.8). **In the arcade only mode 1 reaches a case, and the bout
   start overwrites it** with the Standard tables (9.8, 9.9); the attract (mode 9) keeps the director's levels (item 7). The earlier
   reading "training: operator setting `DAT_00437ef8`" is wrong: the training sets its levels itself (9.10) [C code, corrected 2026-11-25].
   Effective level `L = clamp(level + adjust, 0, 6)` (`0x22dfe0`), `adjust = +1/-1` from `0x22df30` when the *displayed life* of the fighter is below 50% in situations 6/7 (rubber-banding).
2. **Moods** (`brain+0x1610 .. +0x1630`) [C code, B03 `07` 1.8; corrected 2026-11-25]: only in Standard (mode 1) and Legend (0x1b).
   Every frame think keeps the running mean `+0x162c` of the life difference `d = self.life x self.scale - opp.life x opp.scale`
   over rate x 5 frames (`DAT_00398f5f` = 60: 300 frames, 5 seconds) and its deviation `+0x1630`; the mood itself does not read d. It comes from the two life ratios (life / 240, moved by 0.25
   for each round won more than the opponent) against the seeded bounds `+0x161c` / `+0x1620` (9.9) and from the round clock's seconds
   (`DAT_00419d94` [B03 0x419794]) against `+0x1624` / `+0x1628`: seven rows give the moods 1 .. 7 (`+0x1614`). A new mood draws its
   limit `+0x1618` = 300 + `sc3_ai_rand(300)` frames and a tactic from its row (e.g. mood 1: 0xd, 0xc, 4) for `sc3_ai_set_tactic`
   (`0x22ce50` [B03 0x22c968]), which also points `+0x28` at the tactic's event table; when the count `+0x1610` reaches the limit,
   the mood and the tactic go back to 0.
3. **Event table** (a1 section 2 at `brain+0x28`; section 5's sub-tables at `brain+0x2c`): u16 entries at `+8`, u16 pairs an entry at
   `+10`, entries of 0x12 bytes from `+0x10`: `{s16 key; (u8 action, u8 weight) x pairs}`. Each think step scans the entries in order
   and takes the **first whose key holds**: `sc3_ai_event_query(h, fighter, key)` (0x242910 [B03 0x242428]; h = the side's words
   `0x452ee8 + side x 0x14` [B03 0x4528e8]; keys 1 .. 0x83, each with its recogniser in `07` 1.9 [C code, corrected 2026-11-25]: for
   example 3 = the opponent's attack reaches, answering 1 .. 4 by its sensors 0x15 / 0x10; 0x3c / 0x3d = own flag 0x4c / 0x4d by
   distance band; 0x4a .. 0x69 = the frame advantage in a window, with `sc3_ai_rand` draws). The keys 3, 4, 0x72, 1, 2, 0x3c / 0x3d
   and 0x83 are also asked outside the scan and start their actions at once (`07` 1.8).
4. **Action choice** [C code, B03 `07` 1.8; corrected 2026-11-25]: only when a key matched, the action is 0 or ended and no command
   runs. `S = sum(weights) + e0 + e1 + e2` where the level-dependent fallback weights are `e0 = {80,30,25,10,0,0,0}[L]` (action 0x44),
   `e1 = {10,15,5,0,...}[L]` (action 0x45) (both 0 for the keys 0x1f..0x26) and `e2` (`0x22f728` [B03 `FUN_0022f240`]: 50, 50, 60, 75,
   100, 100, 100 by L, action 0x25) only when the opponent's attack reaches and the side's move memory (`0x452f30` [B03 0x452930])
   holds its motion with a count of at least 15 - L; x3 against the opponent's value 0x16 0xd / 0xf, 0 against value 0x16 0x10 / 0x11 or
   value 0x2a 0xe and for many keys. The move memory (32 entries a side: stamp, motion, count, value 0x16) is filled by `sc3_phase2_fight`'s tick `FUN_00242978`
   [B03] before the fighters' tasks: the opponent's motion gains 5, 2 or 1 when its flag 0x22, 0x39 or 0x23 rises (`07` 1.9). `r =
   sc3_ai_rand(S)` walks the cumulative weights to pick the action (u8 id 1..0x45 = *technique/tactic number*); past the pairs a
   **second draw** `sc3_ai_rand(e0 + e1 + e2)` picks 0x44 (`< e0`), 0x45 (`< e0 + e1`) or 0x25 (and sets `+0x1a30`). `0x243f78(brain, action, key)` [B03 `FUN_00243a90`, its overrides and 69-entry table in `07` 1.6] then starts the tactic: tactic functions (0x238000-0x24fa90) choose a command record index and run the VM.  The actions 1 .. 0x1d are one command tactic: a timing gate, then the picker filters the commands by their state, stance, range and speed and section 4's tactic masks and draws by section 4's weights (`07` 1.10) [C code + capture, corrected 2026-11-25].
5. **The guard block** [C code, B03 `07` 1.8; corrected 2026-11-25]: only on the frame own flag 0xe rises (`brain+0x1568` holds the
   flag as last seen) think reads the opponent: its sensor 0x18 (an attack starting) with own flag 0xf clear, own value 9 set, the
   action older than one frame and own value 0x2c not 0x14 adds `L / 2 + sc3_ai_rand(2)` to the counter `+0x1508` while it is below 6;
   else its sensor 0x15 with own flag 0xf clear sets `+0x1504` = 3 once the action ran 5 frames; then its value 0x2a 0xe adds 2 to
   `+0x150c` (below 0x14). These are counters, not delays: the full reset clears them, and the update of the actions 0x22, 0x24 and
   0x3a (B03 0x2483f0, A10 0x2488d8; `sc3_ai_guard_update`, formerly misnamed `sc3_charselect_update`: `FUN_0024f1e0` calls it for those
   three actions) counts `+0x1504` / `+0x1508` / `+0x150c` down; `FUN_00247fd0` (their start) and `FUN_0024c578` (action 0x42) read them.
`0x22c728(n)` [B03 0x22c240] = AI random in [0, n). Sensors: 07 sections 1.3 and 1.7.
6. **What the AI changes besides the pads** **[C code]** (B03 call tree of the CPU input step, 07 3.3):
   * In the fight phase (`DAT_00419d28` = 2) `sc3_ai_think` edits the **opponent's** script values (`+0x2574 + 2 x index`) for
     three characters: Siegfried (id 7) in motion1 0xf0 / 0xf1, value 0x2a 0x10 -> 0x12; Cassandra (0x17) in motion1 0x15c,
     value 0x16 8 -> 6 (`+0x430` < 38) or 0x23; Voldo (5) in motion1 0x11c / 0x11f, value 0x2a 0x12 -> 0. The port's think
     does the same (`AiThink`, `07` 1.8); a bout without the AI (a replayed capture's pads) can differ there.
   * The AI draws random numbers from the shared generators: FUN_0022c6b0 [B03 0x22c1c8] and `sc3_ai_rand` (0x22c728 [0x22c240]) rotate
     through Park-Miller, TT800, taus88 and MT19937 (one draw per call, the generator index at `0x44c300` / `0x44c304` [B03 0x44bd00 /
     0x44bd04]; index 0 MT, 1 Park-Miller, 2 TT800, 3 taus88, `07` 1.6), and `sc3_ai_vm_step` (0x236068 [0x235b80]) draws the libc `rand`
     float (0x154d30, state at B03 0x4b0590); the bout start's mood seeding draws it four times per brain (9.9). The motion VM's RANDOM draws taus88 and MT
     (`remake/engine/game_rng.gd`), so in the game the AI's draws shift the streams the motion VM reads. A port run without the AI
     keeps its own streams and drifts from the game's after the AI's first draw [L consequence].
   * Its other writes go to the brain (`0x44c328 + slot x 0x1ad8` [B03 0x44bd28]), which only the AI, the mode set-up and the character
     select read.
7. **The attract demo's director** FUN_001a7538 sets both brains' levels (`+0x15fc` and `+0x1604`) to 3 at the fight's start
   (phase time 0), 4 at 300 and 5 at 720; at 900 it keeps P1 at 5 and puts P2 back to 3 (FUN_0022cd88 / FUN_0022ce00 [B03 0x22c8a0 /
   0x22c918]) [C code + capture: `ai_attract3.json` shows these four steps in every bout, `07` 1.6]; its life rule: 3.1 and
   `09` 9.1.
8. **The operator's difficulty** [C code + data, 2026-11-22; A10, B03 in brackets]: the bout set-up `FUN_001a0828` [0x1a0868]
   clears `DAT_0041a78c` [0x41a18c] and copies DIFFICULTY LEVEL <STANDARD> (`DAT_00437ef8`) into it in its default branch (the
   Standard mode 1, the attract bout 9 and the modes the arcade never stores), DIFFICULTY LEVEL <LEGEND> (`DAT_00437efc`) in the
   Legend mode 0x1b, and leaves 0 in versus (3, 0xd), training (0x1a) and the modes 7, 8, 0xf: 0 .. 5 = EASY, NORMAL, HARD, VERY HARD, ULTRA HARD,
   EXTREMELY HARD (default NORMAL, `04` 5.1).  Its only readers set up the computer's brain (`0x44c328 + side x 0x1ad8`, the side
   `DAT_00419d15`) at a bout start: the Standard mode's `FUN_002fe2f0` [0x2fdd30] indexes two byte tables with stage - 1 + 11 x
   difficulty (the stage `DAT_0041a6dc`; past stage 8 the index is the stage + 1 when `DAT_0041a7ef` is 0x27 and the stage when it is
   0x26, [L] the final opponent's id), the Legend mode's `FUN_00300118` [0x2ffb58] two tables with battle - 1 + 8 x difficulty (the
   battle `DAT_00419d20`); the first value goes through FUN_0022cd88 [0x22c8a0] into the skill level `brain+0x15fc` (clamped to
   0 .. 6; in the Standard mode below EXTREMELY HARD less `brain+0x1a10`, at most 2), the second through FUN_0022ce00 [0x22c918]
   into `brain+0x1604` (0 .. 6), then `sc3_ai_set_tactic`.  The tables (rows = difficulty 0 .. 5):

   | table | A10 [B03] | EASY | NORMAL | HARD | VERY HARD | ULTRA HARD | EXTREMELY HARD |
   |---|---|---|---|---|---|---|---|
   | Standard, level | 0x482880 [0x482280] | 0 0 0 1 1 1 2 2 2 2 2 | 0 0 1 1 2 2 3 3 3 3 3 | 1 1 2 2 3 3 3 3 3 3 3 | 2 3 3 3 4 4 4 4 4 4 4 | 3 4 4 4 5 5 5 5 5 5 5 | 4 5 5 5 5 5 5 5 5 5 5 |
   | Standard, `+0x1604` | 0x4828c8 [0x4822c8] | 0 0 1 1 1 1 1 2 2 2 2 | 0 0 1 1 1 2 2 3 2 3 3 | 1 1 2 2 2 3 3 3 3 4 4 | 2 2 3 3 3 3 4 4 4 4 4 | 3 3 4 4 4 4 4 4 4 4 4 | 4 4 5 5 5 5 5 5 5 5 5 |
   | Legend, level | 0x483068 [0x482a68] | 0 0 0 1 3 1 1 2 | 0 0 1 1 3 2 2 3 | 1 1 2 2 3 3 3 3 | 2 3 3 3 4 4 4 4 | 3 4 4 4 5 4 4 5 | 4 5 5 5 5 5 5 5 |
   | Legend, `+0x1604` | 0x483098 [0x482a98] | 0 0 1 1 3 1 1 2 | 0 1 1 2 3 2 2 3 | 1 2 2 2 4 2 2 3 | 2 3 3 3 4 3 3 4 | 3 4 4 4 4 4 4 4 | 4 5 5 5 5 5 5 5 |

   The Legend tables peak at battle 5, the target Legend (`04` 2.2.2).

   **The Standard adjustment `+0x1a10`** [C code, B03, 2026-11-25]: `sc3_set_game_mode` (a new game, and a challenger's versus)
   calls `FUN_00231368` for both brains (`+0x15d4`, `+0x1a10`, `+0x1a08` = 0); a continue (`FUN_0019ea20` in phase 8) calls
   `FUN_00231378` on the brain of the continuing player's opponent (`+0x2358`): `+0x1a10` + 1, at most 2; a won match
   (`FUN_001ad488`, the match code `DAT_0041970e` 3) clears the computer's in the modes 1 and 0x1b.  The resumption after a
   versus (`FUN_001a22e0`) sets no mode, so the interrupted run goes on unadjusted.  The port: `StandardRun.adjust`,
   `Bout.set_cpu_run`, `AiBrain.standard_levels` / `legend_levels` (`remake/tests/test_ai.gd`; the tables checked against the
   image).

   **The two setters** [C code, B03]: `FUN_0022c8a0(b, L)` stores `+0x15fc = clamp(L + adj, 0, 6)`, `adj = max(-b+0x1a10, -2)` in mode 1
   when the difficulty `DAT_004378f8` is not 5 (EXTREMELY HARD), else 0; `FUN_0022c918(b, v)` stores `+0x1604 = clamp(v, 0, 6)` and calls
   `FUN_002355f0`; `sc3_ai_set_tactic(b, t)` (0x22c968) calls `FUN_00235400` and `FUN_00237b18(side)` and stores `+0x160c = t`.
9. **The bout start** [C code, B03, 2026-11-25]. `sc3_phase2_fight` calls `FUN_0019f9c0(f)` for each fighter, P1 first, on the first
   tick of every round's fight (phase 2, phase time 0) [C capture]: `FUN_0022d6d0(b)` (the full
   reset, ending with `FUN_002313c0` (item 1) and `sc3_ai_set_tactic(b, 0)`), then `FUN_0022d8a8(b)` (the mood seeding: clears the
   request words `+0x15f0 / +0x15f4`, `+0x1654` and many state words, `FUN_00233d48` (`07` 1.6), `FUN_00236b30`; `+0x162c` = own life x
   scale - the opponent's (`+0x3a0c x +0x3a00` of `+0x10` and `+0x14`), then four libc draws r (`FUN_00154d30`): `+0x161c = r x 0.05 + 0.4`,
   `+0x1620 = r x 0.1 + 0.6`, `+0x1624 = 15 - int(r x 5)`, `+0x1628 = int(r x 5) + 16`; the constants are the words 0x3d4ccccc,
   0x3ecccccc, 0x3dcccccc and 0x3f199999 (0.049999997, 0.39999998, 0.099999994, 0.59999996), and the products and sums round toward
   zero as the EE's FPU does: rounded to the nearest, `+0x161c / +0x1620` come out one bit high on some draws [C capture: the five
   seedings of `ai_attract3.json` (counter 157 of each bout) and `ai_standard1.json` (counter 122 of rounds 1 and 2) equal the port
   (`remake/engine/ai_brain.gd`) bit for bit, P2's four draws right after P1's, after 111 .. 1506 other libc draws on that tick]), then by the mode `DAT_0041971e`: 1 (Standard)
   -> `FUN_002fdd30` and 0x1b (Legend) -> `FUN_002ffb58`, each only for the computer's fighter `DAT_004197cc` (item 8); 0xb draws the
   level from `DAT_0041a1e0` +- 1 (random 0..5 when it is -1) and 0x12 from the opponent's `+0x39c8` through `FUN_001991e8`, both console
   modes the arcade never stores (the writers of `DAT_0041971e` on the arcade's paths store only 1, 9 (attract), 10 (the demo, dead),
   0xd, 0x1a and 0x1b [C code]; the modes themselves: `03` 2.3).
10. **Who makes a fighter a computer** [C code, B03, 2026-11-25]: the control type `+0x2318` (07 3.3) and its writers:

   | writer | sets |
   |---|---|
   | `FUN_0019ea20` (from `sc3_start_battle` and `sc3_hud_credit_prompts`) | type 1 (human), `+0x231c = 1` |
   | `FUN_001b1980` (`sc3_scene08_init_battle`) | type 2 (AI) for the fighters whose `+0x22c6` is set (`Bout.set_humans`) |
   | `FUN_001a3f58` | type 2, levels from `DAT_00421d70[DAT_0041a1f7]`, tactic 9 (the demo's hand-over) |
   | `FUN_001a3ff8` | type 0x41 (the demo input, reached only from mode 0x14: dead) |
   | `FUN_001ad1b8`, `FUN_001b1700` | type 2 / the types of a mode set-up |
   | `FUN_0028e648`, `FUN_00303370` | P1 type 1 and P2 type 2; type 2 with the levels of a record `+0x74 / +0x75 / +0x76` (no callers found) |
   | training `FUN_002f9dc8` | CPU EASY: level 1, `+0x1604` 1, type 2; NORMAL: 2 / 2; HARD: 4 / 4; STAND: type 5; RANDOM GUARD: type 0x60, both then `FUN_00237c10` / `FUN_00237c30` (`engine/training.gd`; item 11) |

   The AI also needs the ready flag `+0x3de4` (its command file loaded, `07` 1.6) and the status flag 0x1e (`+0x238e`) on the frame.
11. **The training's computer** [C code, B03; capture, 2026-11-26]: the training task applies the CPU mode at the frame 0 of every
   round's phase 1 and at each change (Start + left / right).  EASY / NORMAL / HARD run the AI at the levels 1 / 2 / 4; STAND and
   RANDOM GUARD replace it by the two dummies, whose steps (STAND: G only in the states outside standing and crouching; RANDOM GUARD: a guard
   drawn at random and pressed just before the opponent's attack turns active) are in `07` 1.14.  They are the only dummy types the arcade writes into
   `+0x2318`.

## 10. Mechanics inventory (what exists in the A10 code) *(draft)*
From the HUD/result strings (`docs/data/ee_text_en.tsv`: COUNTER, WALL HIT, GUARD BREAK, BREAK, GUARD IMPACT, JUST IMPACT, "Guard Damage", "Impact Damage", "Auto-Break/Impact/Throw Escape", "Ring Out Prevention", "Life Drain", "Stun Bonus", "Stun Recovery Bonus", "Just Ukemi Bonus", "Impact Recovery", "Max Combo Damage", "Perfect Bonus", "Time Bonus", "Counter Hit Bonus", "SOUL SMASH") and the code paths found:
* **Present**: counter hits and combo damage decay (3.3), wall hit (section 8), ring-out (sections 2.1/5), double KO / double ring-out / perfect KO / time-up draw (2.1), guard (stance-vs-height table, 4.2), **guard impact / just impact** (simultaneous-attack window logic in `0x1da030`, `fighter+0x3a98 = 0x10`, hit types 0xb/0xc/0x12 in `0x1dacc0` that reset the opponent's motion - [L]), stun / recovery ("KN_STUN"; the stun level and its gauge: `09` 3.1), life regeneration / "Life Drain" via `fighter+0x3a20..0x3a30` pools and character parameter `+0x48` (`0x1e5590`), throw / throw escape (attack ids with `&0x18`, class 1/2/3/4 throw categories in the AI sensors).
* **Not found** as game-logic features: SC4-style *Soul Gauge / Critical Edge* and armour/weapon durability (no field or strings; "SOUL POINTS"/"SOUL SMASH" belong to the Legend-mode meta game and training scoring).

## 11. Open questions (combat core)
1. ~~Hit types and stun frames~~ **closed** in `09-hit-resolution-and-stun.md` (types 0..0x12, stun clock, knock-back, reaction table); remaining detail: friendly names of a few types, `record+0x50/+0x52`.
2. ~~The command executor `0x174e18` and the query ids~~ **closed** in `formats/motion-commands.md` (122 command ids, 113 query ids, particle parameters excepted).
3. ~~Collision shape data (HITBONE pool, shape classes, radii) and the stage collision file layout~~ **closed**: the shapes in `formats/model.md` 7.1 (`a5_parse.hitbones`), the a4 chunk 1 table in `formats/stage-geometry.md` 6 (`a4_parse.parse_collision`).
4. AI: ~~mapping of `action` ids 1..0x45 to the tactic functions, the situation keys 1..0x83 and the sensor query table~~ **mapped** in `07` 1.6 (B03, 2026-11-25); the sensors 0x14 .. 0x2e and the command VM's step are decoded and ported in `07` 1.7, think in 1.8 and the recognisers of the keys 1 .. 0x83 with the fight tick's timers and move memory in 1.9 (2026-11-25); the stage's area polygon and the area words `FUN_00251210` in `07` 1.6 / 1.8 (ported, checked on the captures, 2026-11-25); the tactic functions are decoded and ported in `07` 1.10 - 1.13.
5. ~~Round clock operator defaults and the per-mode `FIGHT COUNT` -> rounds-to-win mapping~~ **closed** in `04-content-tables.md` 5.1.
6. Whether PCSX2x6 executes build A10 (this analysis) or B03 (DVD SC3AC10.BIN): **B03** (`02` section 6.6); all addresses here are A10, B03 equivalents in `data/ee_symbols_b03.csv`. See `08-remake-plan.md` section 7 for why a static B03 analysis is not worth doing.

## 12. Battle statistics (B03) **[C code, 2026-11-26]**
The fighter block `+0x46c8 .. +0x4e9b` holds what a game keeps about each fighter: the frame's damage, the combo words and event
bits, and the counters of the battles.  The training labels, the Standard score, the Legend soul points and the `KARMANBO`
messages read it.  All addresses in this section are B03; the data globals are `DAT_00419728` the phase, `DAT_00419720` the
battle number n, `DAT_0041a0dc` the run's battle, `DAT_00419722` the round, `DAT_0041971a` the winner side (-1 none).

**Order in a frame.**  The battle scene's update (`sc3_scene08_update_battle`, B03 `FUN_001a73f8`) comes first: it clears both
fighters' ability event words (`FUN_001ffab0`), runs the phase machine (`sc3_battle_phase_dispatch`, B03 0x1a9150: the phase
time `DAT_0041972c` + 1, the phase's handler, again while a handler returns 1; `sc3_phase2_fight` returns 0 also on the frame it
decides the round), the replay's record, the attack windows and the attract director.  So every task of a frame reads the phase
the frame started with.  Then the task list: the priority 0 tasks (`KARMANBO`, they read the previous frame's words), `FUN_001ddba8`
(priority 0x50) clears both fighters' move bits `+0x46e0` and damage kind `+0x46dc`; the 1ST tasks, the world step and the 2ND tasks run
the fight code, which calls the event functions below; the feet task `FUN_001ddc58` (0x15e) ORs the Legend ability events,
calls **`FUN_002fbe50`**, then runs the feet and the AI dispatcher.  The statistics run only while the world tasks exist
(`DAT_00419710`) and neither fighter is held (`+0x22c4`); the K.O. replay's freeze `DAT_00419838` stops the feet but not
`FUN_002fbe50` (its check follows the call).

**Block.**
| fighter + | what |
|---|---|
| 0x46c8 f32 | the damage the fighter dealt this frame (the opponent's pool), or the overkill |
| 0x46cc f32 / 0x46d0 | the running combo's damage and hits |
| 0x46d4 f32 / 0x46d8 | the combo a same-frame restart ended (event bit 0x20000) |
| 0x46dc | the frame's damage kind: 0x100 fight, 0x400 overkill |
| 0x46e0 | move bits: 0x2000 command 43 on an opponent held in a throw, 0x4000 command 5024 |
| 0x46e4 | combo kind: 0x8000 / 0x10000 from the world task `FUN_001dcc90` for a throw's damage, 0x100 added while in a throw |
| 0x46e8 / 0x46ec / 0x46f0 | this frame's event bits, those newly set, those newly cleared |
| 0x46f4 + 0x8c n | record n: 0 the whole game, 1 .. 12 the battles |
| 0x4e10 | the total record: the running battle plus records 1 .. n - 1 |

**Record** (0x8c bytes, 35 words).  A counter adds to record 0, record `DAT_00419720` and the total (with n = 0 record 0 gets it
twice).
| + | counter |
|---|---|
| 0x00 | actions: hits + guarded attacks + passed windows |
| 0x04 / 0x08 / 0x0c | hits; own attacks the opponent guarded; attack windows that passed (flag 0x23 rose) |
| 0x10 / 0x14 / 0x18 | throws released; just impacts; command 43 on a held opponent |
| 0x1c / 0x20 | fight frames of the 2ND task; those with a non-zero class (value 0xa, `+0x2588`) |
| 0x24 / 0x28 / 0x2c / 0x30 | frames of the classes 1 .. 3, 6 .. 8, 4, 5 |
| 0x34 .. 0x5c | rising event bits: 1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x800, 0x1000, 0x4000 in this order |
| 0x60 | attacks this fighter guarded |
| 0x64 f32 / 0x70 f32 | the greatest combo taken / dealt |
| 0x68 f32 / 0x78 f32 | damage taken / dealt |
| 0x6c f32 / 0x74 f32 | overkill taken / dealt (0x74 of the total, `+0x4e84`, is Standard's score) |
| 0x7c / 0x80 / 0x84 | rounds won, lost, drawn |
| 0x88 | only summed |

`FUN_002fb1f8` adds one record into another: 0x68, 0x6c, 0x74, 0x78 as floats, 0x64 and 0x70 keep the greater, the rest add as
integers.  `FUN_001a30e0` clears all records and the total (`sc3_set_game_mode`, `FUN_0019d430`, `FUN_00306cc8`).  A challenger
saves the human's whole block (`FUN_001a20d8`) and the resumed game gets it back (`FUN_001a22e0`).

**Event functions** (each does nothing outside phase 2, but `FUN_001a3870`).
| function | called when | writes |
|---|---|---|
| `FUN_001a3280` | the hit reaction applies a hit (neither guard nor impact) | attacker 0x04, 0x00 |
| `FUN_001a3330` | an attack is guarded (reaction type 1) | attacker 0x08, 0x00; the guard's 0x60 |
| `FUN_001a3428` | `FUN_001b5ea8`: flag 0x23 rises | 0x0c, 0x00 |
| `FUN_001a34d8` | `FUN_001b5350`: a held throw releases its damage | thrower 0x10 |
| `FUN_001a3540` | reaction type 0xb (just impact) | 0x14 |
| `FUN_001a35a8` | command 43 on a held opponent | 0x18, move bit 0x2000 |
| `FUN_002e5a68` | command 5024 (any phase) | move bit 0x4000 |
| `FUN_001a3618` | the 2ND task's end | 0x1c .. 0x30 |
| `FUN_001a3830` | the damage pool drains in the fight | attacker `+0x46c8` (sums), kind 0x100 |
| `FUN_001a3870` | the pool of a K.O.'d fighter drains after the decision | attacker `+0x46c8`, kind 0x400, the frame's first only |

**`FUN_002fbe50`** (phases 1 .. 3): `FUN_002fb430` for both fighters, then `FUN_002fb6d0` for both, and at phase 3's first frame
the round's result (winner `+0x7c`, loser `+0x80`, a draw both `+0x84`; mode 0xd also books the board's statistics,
`FUN_0026bca0` / `FUN_0026beb8`).
* `FUN_002fb430`: outside a throw (the opponent's flag 0x14 and the fighter's 0x1c off) the combo kind clears.  Fight damage adds
  to the dealt and taken records; without event bit 0x200 it starts a combo (1 hit), else it adds to it, counting a hit outside
  a throw or with kind 0x8000, and one more with kind 0x10000 on an opponent whose flag 0x20 or 0x04 was set the frame before
  (`+0x243c` / `+0x2420`) when no throw held the frame before (`+0x2430` / `+0x2438`, the same two flags); in a throw the kind
  gets 0x100.  Overkill adds to 0x74 and the opponent's 0x6c.
* `FUN_002fb6d0`: at phase 1's first frame the frame, combo and event words clear, and in round 1 also record n = `DAT_0041a0dc`
  and the total, which becomes the sum of the records 1 .. n - 1.  In phase 2 the event bits below, plus 0x400 for overkill in
  any phase; then the edges, the counters of the newly set bits, and, when bit 0x200 fell or 0x20000 rose, the greatest combo
  (record 0 takes the greater, record n and the total follow it; the opponent's 0x64 the same way).

| bit | set when (f the fighter, o its opponent) | training label |
|---|---|---|
| 1 / 4 / 2 | `FUN_002fc0e0(o)`: o impacted (flag 0x2d) alone -> 1, or 2 with o's value 0x10 0x1d / 0x22; both impacted or flag 0x10 on either -> 4 | GUARD IMPACT / BREAK / JUST IMPACT |
| 8 | o's value 9 is 0x16; with f's ability event 0xc the stored bit is cleared first, so a break that was still on counts as newly set again | GUARD BREAK |
| 0x10 | `FUN_002fc160(o)`: o's class `+0x3a68` > 1 and o without flag 0xf, f dealt fight damage, no impact, o not guard broken nor in flag 0x14, f not in flag 0x1c; true with f's ability event 6, else while f's combo has under 2 hits | COUNTER |
| 0x20 | no round result and o's value 0x29 (`+0x25c6`) non-zero | STUN |
| 0x40 | o's flag 0x41 | WALL HIT |
| 0x80 | `FUN_002fc258(o)`: kept once set; else f dealt fight damage, no impact, o without flag 0xf, and o does not already hold the bit: the round's first attack **[L name]** | - |
| 0x100 | fight damage this frame | - |
| 0x200 | `FUN_002fc310(f)`: the combo goes on: damage this frame, or the bit held while o has not recovered | - |
| 0x800 / 0x1000 | f's value 1 (`+0x2576`) 0xc / 0xb | - |
| 0x2000 / 0x4000 | the move bits 0x2000 / 0x4000 | - |
| 0x20000 | bit 0x200 held, o `+0x3a9c` bit 0 and damage this frame: the old combo is moved to `+0x46d4` / `+0x46d8` and a new one starts | - |

**Related: the attack window's own damage.**  When flag 0x21 rises, `FUN_001b5ea8` also calls the wind (`FUN_001e7ca8`) and, if
the attack record's damage `+0x3a` is above 0, sets the attacker's own pool `+0x3a20` / `+0x3a24` to its ability block's `+0x4c`
and applies it (field 0x10 of a weapon effect, stored negated; 0 in every arcade bout without such a record).

Port: `engine/battle_stats.gd` (`BattleStats`), called from `Bout.step` (the clear), `Bout.world_step` (the feet task's ability
events, 12.1, then `FUN_002fbe50`), `HitReact`, `MotionVM.attack_window`, `MotionCmd` (43, 5024) and `WorldStep.throw_start`; the block goes through a game's bouts
(`Bout.set_run` / `run_state`, `StandardRun.stats`, `Training.stats`).  The board's statistics of mode 0xd are not ported.
The bout runs the phase machine of the next frame at the end of the frame (`Bout.scene_update`), after the feet task's
statistics [corrected 2026-11-26: the port ran it between the world step and the statistics, so `FUN_002fbe50` read the next
frame's phase and booked a frame's counters one frame off at each phase change].

**Check against the game** (`work/captures/ai_stats1.json`, `tools/motion_capture.py --ai` with the statistics ranges; two
attract-length bouts of the computer players) [C capture]: the ported `FUN_002fbe50` applied to a captured frame's words gives
the next frame's block on all 4621 frames of the phases 1 .. 3, and the block does not change on the 1315 frames where the game
does not run it.  The event bits seen together there are 0x4ba8 (more captures below).
The one-step check of the motion VM (`test_motion_vm.gd`, `SC3_WORLD=1 SC3_REACT=1`) compares the block too: the only words off
are P1's record `+0x20` and `+0x24` (3 each), all on steps that are not clean (the same steps' value 0xa differs); the hit log is
equal on 70 / 70 events.  The rest is checked from the code (`tests/test_battle_stats.gd`).
On `ai_ability2.json` / `ai_ability3.json` (12.1) the ported `FUN_002fbe50` gives the next block on all 2431 and 1915 checked
frames, on a training capture of every CPU mode (`ai_training2.json`) on all 3688, on `ai_attract4`, `ai_standard2`,
`ai_training3` and the new `ai_ability3` (2026-12-23) on all 4276, 5049, 3687 and 3117; the first four captures' event bits together
are 0x6fb9 [C capture].  Four scripted captures and `ai_rare2` (2026-12-23; 5590, 3184, 588, 443 and 3996 frames, all equal)
raise the rest: 2 (`stats_just1`, the scenario `just_impact`), 4 (`stats_pads1` set 3, `counter_trade`: flag 0x2d on both), 0x40 (`stats_slams1`, the slams), 0x20000
(`stats_restart1`, `combo_restart`: a hit on the very frame the stunned opponent's script asks for the guard again, query 0x2d) and 0x1000 (`ai_rare2`) [C capture; corrected: "not seen"].  On all 19 captures of 2026-12-23 with the
block it is equal on 53,451 of 53,451 frames (2026-12-24); three more (`ai_rare1` two, `ai_cervantes` one) were read while the function ran, its frame
counters written and its events not: there the check goes on from the port's block, which the game's next frame confirms each time (`LATE_KNOWN`)
[C capture].  Left out are the pairs with a new bout's first tick
read inside it (one in `ai_ability2.json`, two in `ai_ability3.json`): the capture read the fighters inside tick 1, after its
motion update and before its statistics update, so the block still holds the previous bout's counters (the clip time is 1.0 as
on `ai_stats1.json`'s tick-1 frames, whose block is already cleared) [L].  The test finds them as frames of phase 1, time 0,
that still hold what `FUN_002fb6d0` clears then.  The one-step check's statistics differ on these steps only on
`ai_ability2.json` (its step 4:2) and `ai_ability3.json` (5:1 / 5:2).

### 12.1 Ability events **[C code + capture, 2026-11-26]**
The ability block (`fighter+0x26f0`, the pointer at `+0x26ec`; `09` 4) keeps two event words, `+0x04` this frame's and `+0x08`
pending.  `FUN_001ffa60(bit, block, pending)` sets one (A10 `FUN_001fff48`), `FUN_001ffa98` reads this frame's,
`FUN_001ffac0(bit, block, 0)` copies a pending bit into this frame's, and the scene's update clears both words at the head of every
frame (`FUN_001ffab0`).

| bit | ability (`09` 4) | raised by | when |
|---|---|---|---|
| 2 | Life Drain, on the attacker | the hit reaction (2ND task) | its share is positive and the hit not a K.O. |
| 3 | Guard Damage, on the attacker | the reaction of type 1 | its `+0x18` above 0 |
| 5 | knock-back factor, on the attacker | the reaction, before the impulse | its `+0x20` above 1 |
| 6 | Auto-Counter, on the attacker, pending | `sc3_hit_class` | its roll against `+0x24` gave class 6 |
| 7 | Counter Prevention, on the defender, pending | `sc3_fighter_task_1st` | its roll against `+0x28` lowered the class to 1 |
| 8 | the cut of Guard Damage, on the defender | the reaction of type 1 | its `+0x2c` above 0 |
| 0xa | Impact Damage, on the defender | the reaction of type 0xb | its `+0x34` above 0 |
| 0xb | Impact Recovery, on the defender | the reaction of type 0xb | its `+0x38` above 0 |
| 0xc | Auto-Break, on the attacker | the contact pass (8.0.8) | its draw against `+0x3c` succeeded |
| 0xd | Auto-Throw Escape | the feet task | its flag 0x54 fell in this frame and it has the move bit 0x2000 |
| 0xe | Ring Out Prevention | the stage push (8.0.2) | the first stop at a ring-out wall with `+0x23c5` 1 |

**The feet task** (B03 `FUN_001ddc58`, A10 0x1ddc78) starts with the points the stage's occluders keep in view: each fighter's `+0x4460` takes its body
point `+0x4450` unless flag 0x32 is on, and both go to the frame's draw list (FUN_00107928, type 9; `formats/stage-geometry.md` 3.2 "Occluder quads";
none in the phases 6 / 7, in 0x14 / 0x15 the demonstration's fighter's `+0x4450` alone) [C code; C capture, 2026-12-23; port: `WorldStep.seen_points`].
Outside the phases 0x14 / 0x15, with neither fighter held, it then applies both fighters' deferred
opponent flags (FUN_001b3a28), then gives each attacking fighter (flag 0x1b) its opponent's attack's contact frames, `+0x3b8a .. +0x3b90` into its own
`+0x3a40 .. +0x3a46`, the words of the queries 0x4b .. 0x4f and 0xbba .. 0xbbc (-1 while the other does not attack) [C code; C capture, 2026-12-23:
`shake_slams1.json`, equal on all 1,435 frames under flag 0x1b, no deferred flag pending on any of 6,308; port: `WorldStep.feet_flags`]; the byte DAT_00419719 [B03] (-1 from FUN_001b1168 [B03]) takes who
was hit first, 1 the first fighter, 0 the second, 2 both (flag 0xe).  Nothing in B03 reads it: its only references are those two writers
(FUN_001b1168, FUN_001ddc58), so it is not ported [C code, 2026-12-23]; then it raises 0xd, then for each side that
dealt fight damage to a defender that took it cleanly (`FUN_002fc498`: flag 0xe without 0xf, no impact on either, without flag
0x14, the attacker without 0x1c, no wall hit, not guard broken) turns the defender's pending 7 and the attacker's pending 6 into
events; then comes `FUN_002fbe50`.  **Readers**: `FUN_002fc160` (the COUNTER bit with event 6), `FUN_002fb6d0` (event 0xc makes the
guard break bit rise again) and the task `DispSkEx` (`FUN_002bbab8`, vtable 0x4b6b30, update `FUN_002c6da8`, one per side), which
shows the skills that acted for the bits 2, 3, 6, 7 and 0xb .. 0x10 (no caller of `FUN_001ffa60` raises 0xf or 0x10; "The skills on the
screen" below).  Port: `WeaponEffects.event` /
`promote` / `clear_events` at the same places, `BattleStats.feet_events`; the arcade's Legend bouts give the blocks their values
(`04` 2.2.2), the other modes keep them 0 but for the attract's weapon effects, so only there can a bit rise.

**The skills on the screen** (2026-12-25) [C code; B03 addresses; C capture].  Two tasks show a Legend bout's skills, neither of which
the port had:

* `DispSkEx` (task name 0x4d74d8), the skills that acted.  Phase 1 makes one watcher for each side at its frame 1, in mode 0x1b alone
  (`sc3_phase1_round_intro`: `FUN_002bbab8`, vtable 0x4b6b30), in the effects' shared group 2 (`*(0x43f230) + 0xc`), so each clear of
  that group ends both: the K.O. replay, the round's result, the next round.  The effects' master runs after the feet task (priority 500
  against 0x15e), so a watcher (`FUN_002c6da8`) reads its own frame's events: the human's fighter `DAT_004197d0` or the computer's
  `DAT_004197cc`.  An event closes the display before and makes a new one (`FUN_002bba08`, vtable 0x4b6b60) with every skill of that
  frame, for 80 frames.  The display (`FUN_002c69b0`) slides in from its side over 20 frames, 160 pixels, its alpha rising with it, rests at
  x 8 (the texts' left end) or 632 (their right end) and, once closed, goes on inwards over 6 frames, fading.  It draws
  (`FUN_002c6b48`) from y 96, 20 a row, the name `FUN_002fe1f8(row)` over a dark red bar of the name's width (`FUN_002c6f88`, 6 high, 10
  under the text's top), the rows in the order Auto-Counter (event 6), Counter Prevention (7), Guard Damage (3), Life Drain (2), Impact
  Recovery (0xb), Auto-Break (0xc), Auto-Throw Escape (0xd), Ring Out Prevention (0xe), Regeneration (0xf), Poison (0x10).
* `DispSkil` (0x4d74c8, vtable 0x4b6ec0), the skills a fighter has: the grades that BATTLE RESULT shows (`05` 4.6), here in the entrances.
  Phase 7 (`sc3_phase7_handler`) makes it with each entrance (`FUN_002bb978`) at (32, 32) for the left fighter, sliding in from the
  left, at (378, 32) for the right one, from the right, 30 a row, under the title SKILL: (text 0x6000027) and a rule, both only over at
  least one row, and ends it with the entrance.

**The effect clears** [C code]: `FUN_002101a8(pool, 0)` and the same on both fighters also run at the frame 0 of the phases 1 (before the
round's set-up, whose resets start the standing effects again), 5 and 7 (after the set-up) and on every frame of phase 6.  So the
standing effects (the Legend aura, the eyes' ribbons) are off from the stage intro to phase 1, but for the fighter whose entrance motion
restarts his own.  The port let them run.

Port: `engine/skill_display.gd` (`RoundFlow.skills`, stepped in `Bout.world_step`), `LegendResult.Skills.entrance`
(`RoundFlow.entrance_skills`), `RoundFlow._clear_effects`; the viewer's `skill_view` draws both.  **Checked**: a Legend run with every
skill's chance set to 1 (`tools/legend_capture.py capture --skills`, `work/captures/legend_skills1.json`): all 30,578 watcher states of
its five battles equal the port's, stepped frame by frame, but for 15 polls torn by the update; each of the 177 displays shows an event of its
frame and no event is missed; the entrances' 1,385 panel states equal it too, the grades from the load's stats included
(`tests/test_skill_display.gd` with `SC3_SKILL_CAPTURE`).  The places and the look equal save states of the run by eye
(`work/captures/states_skills`; the board shows the Japanese names, the port the English ones).

**Checked against the game** (`work/captures/ai_ability2.json`, `ai_ability3.json`: attract bouts during which a script writes
both fighters' ability fields after every frame, `tools/README.md`) [C capture]: the one-step check (`test_motion_vm.gd`,
`SC3_WORLD=1 SC3_REACT=1`) gives both fighters' event words `+0x04` / `+0x08` on every clean step (2043 and 1584 clean steps);
the 8 and 4 words off are on steps that are not clean.  The two captures together raise every bit of the table.  A new
`ai_ability3.sc3cap` (2026-12-23, `motion_capture.py --ability`; the first two are gone) raises 2, 3, 5 .. 8 and 0xa .. 0xd and
gives the words on all 2618 clean steps of 3969; its second bout, run free on the captured pads (`SC3_WORLD_POSES=9`), keeps both
fighters' positions and motions to its last frame (1423 frames).  The script sets
the chance fields to 1.0: a roll draws the shared MRG generator (`FUN_00155298`), which code the one-step does not run also
advances (up to ~2000 draws between two captured ticks), so a roll below 1 cannot be followed (a capture with chances of 0.5
differs in its hit classes and events).

### 12.2 `KARMANBO`: the Legend bonus texts and the combo bonus **[C code + capture, 2026-11-26]**
Three kinds of task, all of priority 0, so they run at the head of the frame and read the words the previous frame's feet task left.
The bout's reload `FUN_001a8b50` creates **`KARMANBO`** in mode 0x1b when none runs (`FUN_002fcb20`, `DAT_004821f0` 0; vtable
0x4bc448: init 0x2fcb78, update `FUN_002fcc28`); it watches the human's fighter (`DAT_004197d0`) and has the child **`MsgMan`**
(vtable 0x4bc4a8, update `FUN_002fca20`), which makes the **`text`** tasks (vtable 0x4bc478: init `FUN_002fcf08`, update
`FUN_002fd358`, draw `FUN_002fd4a8`).  `sc3_task_create` links a new child after its siblings of the same priority, so the texts run
oldest first.  In the Legend run the task and its `MsgMan` live through the battles.

**The watcher.**  At a round's phase-1 frame 0 it clears **the combo bonus counter** `FUN_00301b18` = 0x540a30 + 0x48 n, the soul
point row 9 of the battle n = `DAT_00419720` (`04` 2.2.2).  In the phases 2 and 3 it sends `MsgMan` one message for each newly set
event bit (`+0x46ec`), in the order 0x80, 1, 2, 8, 0x10, 0x20, 0x40, 0x800, 0x1000, 0x2000, 0x4000 (the kinds 7, 5, 6, 4, 1, 2, 3,
8, 9, 10, 11), then the **combo bonus** when a combo of 2 hits or more ended (bit 0x200 newly cleared, `+0x46f0`, hits `+0x46d0`) or
was restarted (bit 0x20000 newly set, the ended combo's `+0x46d8` hits 2 or more; its damage and hits are used whenever the bit is
set).  With d = trunc(damage), h = hits and e = 0, all divisions integer: past ten hits e = 10 - h and h = 10; p = (d / h) x 2 +
h^2 / 2 + e; above 3 hits p = max(p, h + (d / 3) x 2 + 1); at 2 hits p = p / 2.  The counter gains 100 p and the message of kind 0
carries 100 p as a signed halfword.

| kind | text (`FUN_002fe538` label: id) | value shown (`FUN_00301550`) | record word / soul point row |
|---|---|---|---|
| 0 | Combo Bonus (10: 0x6000084) | the bonus | the counter / 9 |
| 1 | Counter Hit (5: 0x6000021) | 300, + 100 an event, up to 1000 | +0x44 / 7 |
| 2 | Stun (4: 0x6000083) | 500 | +0x48 / 4 |
| 3 | Wall Hit (0xc: 0x6000073) | 1000, + 100, up to 1500 | +0x4c / 12 |
| 4 | Guard Break (0xb: 0x6000074) | 500, + 100, up to 1000 | +0x40 / 11 |
| 5 | Impact (8: 0x6000020) | 1000, + 200, up to 3000 | +0x34 / 5 |
| 6 | Just Impact (9: 0x6000071) | 5000, + 1000, up to 10000 | +0x38 / 6 |
| 7 | First Attack (3: 0x600001f) | 3000 | +0x50 / 3 |
| 8 | Ukemi (0xe: 0x6000075) | 200 | +0x54 / 14 |
| 9 | Just Ukemi (0xf: 0x6000085) | 3000 | +0x58 / 15 |
| 10 | Throw-escape (0x10: 0x6000070) | 1000 | +0x18 / 16 |
| 11 | Stun Recovery (0x11: 0x6000086) | 3000 | +0x5c / 17 |

A rising value is the n-th event's, n being the word of the battle's record (`+0x46f4 + 0x8c n`) that already counts it.

**`MsgMan`.**  A ring of 8 messages of {kind, value, y} (`FUN_002fc918`); a message past 8 is dropped.  Every message, dropped or
not, takes the next row: y = 154, 198, 242 in turn; the row returns to the first at a round's phase-1 frame 0 (the ring does not).
With the delay below 1 and a message queued, it tells the text tasks a message goes out, makes one `text` task (which counts that
message too) and sets the delay to 12 frames; a delay of 1 or more counts down.

**A text** (init): the name's and the value's widths in the system's small font at (0.7, 1); the place is centred on x 460 (side 0,
right) or 180 (side 1, left) less half the name's width, y less half the line height 20.  The side is 1 when the order of the
fighters on the screen (`FUN_0022c5b0`: the cross product of P1 - P2 and the camera's eye - P2 on the ground above 0) differs from the
human's side `DAT_00419716`; the kinds 8 .. 11 (ukemi, just ukemi, throw escape, stun recovery) take the other side.  The name's
target is 60 further out (right for side 0, left for side 1) and is kept inside x 16 .. 624, y inside 16 .. 432; the value's target is
the name's far end on side 0 (it starts at the near end) and the name's near target on side 1 (it starts at the far end).  **Update** (not under
the result lock `DAT_0041974c`): a message sent this frame counts; past 2 counted (its own and two newer) the 60-frame timer drops
to 0.  Every frame x = (4 x + target) x 0.19999999 and the value's x = (6 x + target) x 0.14285713; once the timer is below 1 the text
fades: both targets move 60 more, alpha x 0.79999995 a frame, a scale word `+0x9c` + 0.19999999 that the draw does not read, and the
task ends at alpha 0.049999997.  **Draw** (nothing under the result lock): a black band behind the name (y + 6 .. y + 18, across the
name's width x -0.2 / 0.3 / 0.7 / 1.2, alpha 0 / 204 a / 204 a / 0), the value's black copy at (x + 2, y + 22), the value at (x,
y + 20) and the name at (x, y) ("#Z#C#A#z$b1": depth 0.08111, white, the text's alpha, scale (0.7, 1)).

**Check against the game** (`work/captures/legend_karma1.json`, `tools/legend_capture.py --karma`: Legend battles 1 .. 3 of a run
with the Japanese board language, 12598 frames) [C capture]: the ported tasks replayed on each frame's words give the captured queue,
rows, delays, counter and texts (kind, value, side, messages, timer, positions, alpha) on all 11637 frames they run (15 texts; one
edge word was read on two frames in a row by the poll and counts once; the largest counter 5000).  `work/captures/legend_karma2.json`
(battles 1 .. 5, the fifth lost by a ring out, 22517 frames) gives the same on all 21563 frames the tasks run (36 texts, the largest
counter 7700) [C capture, 2026-11-26].  In it two statistics updates fell between two polls three times (the first poll before its
frame's update, the next after its own): the event word `+0x46e8` changes with no edge words, two of them a combo's end (0x280 ->
0x80; the first, of two hits, wrote the record's greatest combo and gave the game's combo text 3400), one the ukemi bit's end
(0x800 -> 0), and the replay rebuilds the update this frame's task read from the two
event words (`test_legend_karma.gd` `_unseen_update`; exact when the later poll's edges are 0, since the combo words change only on
damage).  A second run (the file of 2026-12-23: all eight battles won, 31524 frames, 28 texts, the largest counter 3600) equals the
port on every frame too [C capture].  Its polls missed whole ticks: the replay steps by the phase time, 37 ticks more than frames,
and leaves out 5 frames in which only the VSync counter moved; five unseen updates are rebuilt, one of them a hit's bits that came
and went between two polls (0x80, then 0x280 with 0x110 newly cleared: the later poll's own edges lead back to 0x390).  A run of player 2's
(`legend_player2.json`, `--player 2`, 2026-12-25: battles 1 .. 4, the watched fighter the one of side 1) gives the same on all 15572
frames (14 texts, the largest counter 4900) [C capture].  The widths of the Japanese names come from the capture (the game measures them proportionally with its second text
engine, `05` 4.3).  The kinds seen are 0, 1, 2, 4, 7, 8 and 11; 3, 5, 6, 9 and 10 are checked from the code only [C code].  The drawing has not been compared with a window shot of the
game.

Port: `engine/legend_karma.gd` (`LegendKarma`, one per Legend bout, stepped by `Bout.step` after the tick's counters: behaviour equal,
since nothing is queued across battles [L]), `viewer/legend_karma_hud.gd` (`LegendKarmaHud`); the counter goes to the run's soul
points with the bout's result (`LegendRun.score`, row 9).
