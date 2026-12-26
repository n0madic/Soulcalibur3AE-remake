# KH11 motion-script engine commands (`CMD` native, `sc3_cmd_exec` 0x174e18)

Specification of the command layer of the move/motion scripts (build A10). The script VM itself, its 38 natives and the query function are in
`../07-fighter-state-and-move-system.md` section 6; the hit/stun consequences of the combat commands are in `../09-hit-resolution-and-stun.md`.
Data: [`../data/mscript_commands.csv`](../data/mscript_commands.csv) (122 documented ids with usage counts), [`../data/mscript_usage.csv`](../data/mscript_usage.csv)
(raw statistics of every command / query / SCHEDULE call found in the 54 KH11 packages, 12,136 scripts). Tools: `tools/kh11_cmds.py` (statistics),
`tools/mscript_commands.py` (semantic table and CSV/Markdown generation), `tools/test_kh11_cmds.py`.

Evidence tags: **C** confirmed (field writes and call targets read in the decompilation), **L** likely (semantics inferred from the callee), **H** hypothesis.

## 1. Calling convention **[C]**

* `CALL native2/native3 argc` pops `argc` values; `args[0]` is the **command id**, `args[1..]` are s16 parameters. The executor receives `(argc, args)`; the fighter is the
  script's own fighter (`F`; when `F == 0` it is the current event-scene actor). `native 25/4` = **SCHEDULE(frame, cmd, args...)**: the same command executed when the motion
  frame is reached (23 command ids are used that way: 0, 15, 16, 24, 40, 46, 49, 1000, 1003, 1004, 1006, 1007, 1008, 1010, 1012, 1014, 1018, 1019, 1024, 2000, 2001, 2015, 2025).
* Handlers dispatch with a binary decision tree on the id and then on `argc` (optional trailing parameters, e.g. `SET_CLIP_SPEED` takes 2 or 3 arguments).
  The same executor also runs the event-scene (a3) script commands (`../formats/a3-scene-package.md` 3.3: the a3 scripts are this VM's byte code)
  **[C]**: `tools/kh11_cmds.py --a3` finds 108 distinct command / query ids in the 90 scenes; 4004 `SET_STAGE` (31 calls) and 4010
  `SET_ACTOR` (31) occur only there, and query 4001 (the event clock window, 6438 calls) is the scenes' time gate.  The event commands
  4006 .. 4056 are decoded from `sc3_cmd_exec`'s cases [C code, 2026-11-21]: the "scene" table below (actors, the event block's bytes and
  words, the event camera, the event objects, fades, the picture overlay, BGM, lights, wind and captions; 4005 / 4009 / 4016 have no case).
  They run only in event scenes, which the arcade never starts (`a3-scene-package.md` 3.3), except 4022, 4023 and 4050, which the KH11
  packs call too; all three are ported (`MotionCmd`): 4050, in Lizardman's small pack 0632, his demonstration of game mode 10, which the arcade
  never starts, finds the weight tables of his arcade weapon files empty and writes nothing [corrected 2026-12-25: "runs in arcade
  bouts"], and 4023, which runs in them, writes its event word, which only the pose step of the battle phases
  0x16 / 0x17 reads (A10 FUN_001df448, the pose evaluator's flag; no reader in an arcade bout, the console's scenes run in phase 0x16:
  `animation.md` 2.2) [C code + data; 4023 ported 2026-11-22, its reader 2026-12-25].
  Not in the table: the a3 scenes' command ids 61, 64, 66, 2026, 2028, 5003, 5004, 5006, 5013, 5014, 5018 and 6021.  No scene the arcade plays (the
  ending's 0x4b / 0x4c) calls any of them, and of the exhibitions' 0xa0 / 0xa1 only 5003 (2026-12-25) [C data; corrected: "[open]"].  5003 runs, at argc 3 only (the id included), FUN_002e97b8(a, b) [B03], which moves the mode
  words +0x50 / +0x64 of the object DAT_00540964 [B03] when it exists (not ported, logged); the martial-arts demos call it as 5003 (2,
  1, 512), argc 4, so there it does nothing [C code, 2026-12-08].  Query 27 (0x1b, 18 calls in 10 scenes) is the language word, 0 in the arcade (section 4 "misc",
  2026-11-21).
* The id ranges are families: **< 100 fighter state, motion and physics**, **1000-1999 screen / effect objects**, **2000-2999 sound**, **3000-3999 channel state**,
  **4000-4999 scene objects**, **5000-5999 bone-attached emitters**, **6000-6999 particle systems**. Ids >= 1000 are skipped while the running channel's `+0x1a` word is non-zero
  and `DAT_00419d48 != 3` (an "effects muted" state [H: rollback / fast-forward]), except id 1019 (0x3fb).
* In replay-recording mode (`DAT_00419d48 == 1`) a subset of the ids (sound, effect and camera ids) is mirrored into the replay stream by `0x219318`, so a replay re-issues them.

### 1.1 Parameter encodings **[C]**

| encoding | decode |
|---|---|
| **half** | s16 holds an IEEE half float: `sign = v<0`, `m = |v| & 0x3ff`, `e = (|v| >> 10) & 0x1f`, value `= (-1)^sign * 2^(e-15) * (1 + m/1024)` (the decompiled form `((v>>10 & 31) + 0x70) << 23 | (v & 0x3ff) << 13` is the float32 re-bias). 0 is 0.0. Usually divided by 100 (percent / scale) or 1000. Example: 22080 = 100.0 |
| **time** | `< 0x6000` frames; `0x6000..0x7fff` time expressions resolved by `0x1b57e8` (`0x7800+k` current frame + k, `0x7600+k` motion length + k, `0x7a00+k` frames remaining + k); 0 = immediately |
| **deg** | degrees, divided by 360 to turns (`1.0` = full turn) |
| **/1000** | engine length / speed unit (metres or metres per tick) |
| **mask** | bit i = clip player / channel i (default 3 = both); bone-sets (effects) = index into `0x43f098` bit table of up to 0x58 bones |
| tick | `DAT_00399570` = 1.0 at 60 Hz (1.1988 at 50 Hz): per-frame increments are `value * tick` |

### 1.2 Fighter fields written by the commands (script velocities and state) **[C]**

| offset | meaning | commands |
|---|---|---|
| `+0x4480 / +0x4484 / +0x4488` | **script velocity** X / Y / Z (applied by the move integrator; zeroed by commands 6/7/8) | 4, 5, 6, 8, 9, 10 |
| `+0x4470 / +0x4474 / +0x4478` | **inertia** X / Y / Z (carried between motions; knock-back writes here) | 23, 31, 33, 34, 35, 57 |
| `+0x432c / +0x4330 / +0x4334 / +0x4328` | tracking strength: current / target / step / frames left | 11, 60 |
| `+0x3a50`, `+0x3a54` | stun elapsed counter, hit-effect kind | 18, 30 |
| `+0x3b68`, `+0x3b74`, `+0x3b78`, `+0x3b80` | attack class, forced reaction-table entry, forced entry (resolved), hit memory | 20, 50, 45 |
| `+0x437c` | frame from which a hit becomes a ground bounce | 42 |
| `+0x494 / +0x8c` | scripted reaction motion for the opponent (hit type 0xf) | 43 |
| `+0x2018 / +0x2098 / +0x433c` | pose-blend slot weights / slot mask / fade step (cross-fade from the previous pose) | 14 |
| `+0x4420.. / +0x43e0..` | anchor position / matrix | 56 |

## 2. Gameplay-relevant commands (what the sim must implement)

Facing and movement (4, 5, 6, 8, 11, 13, 23, 28, 31, 33-35, 54-57, 60, 71) define the *displacement and turning* of every move; combat commands (18, 20, 30, 36-39, 42, 43, 46, 50)
define damage release, stun, hit memory and throws; input commands (27) consume recognised inputs; animation commands (2, 12, 14, 21, 24, 25, 29, 41, 51, 3000) only change presentation timing
but 3000 changes the motion length used by the frame counters. Everything in categories `vfx`, `screen`, `sound`, `camera`, `ui` is presentation and may be replaced by engine-native equivalents.
The statistics column shows the call counts over all fighters: the top commands are 14 (pose blend at motion starts, 47.6 k), 6 (zero velocity, 13.5 k), 11 (tracking, 17.8 k), 13 (turn, 13.0 k), 4 (velocity, 4.4 k), 36 (apply damage).

Typical patterns (fighter Mitsurugi):
* attack start: `SET_ATTACK_CLASS(c)`, `SET_HIT_EFFECT(k)`, `SET_TRACKING(100%, t)`, `SET_VELOCITY_POLAR(angle, v)` + `SCHEDULE(f, ZERO_VELOCITY)`;
* hit reaction: `ADD_STUN_TIME` each frame, `APPLY_DAMAGE_SELF(75)` then `(25)`, `NEXT_MOTION(recover)` when QUERY 0x1a reports the stun over;
* throw: `THROW_HOLD`, `THROW_HIT(motion)`, scripted `APPLY_DAMAGE_OPPONENT(percent)` ticks, `SET_FORCED_REACTION(entry)`.

## 3. Command table (generated: `tools/mscript_commands.py --refresh` from its `CMDS`; edit the text there)

### physics

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 4 | `SET_VELOCITY_POLAR` | angle(deg), speed(/1000) | script velocity X/Z = speed * (sin, cos)(angle + facing) -> fighter+0x4480/+0x4488 (Y kept) | C | 4399 (27) |
| 5 | `SET_VELOCITY_Y` | v(/1000) | script velocity Y (fighter+0x4484) = v | C | 3 (1) |
| 6 | `ZERO_VELOCITY` | - | script velocity (+0x4480/+0x4484/+0x4488) = 0 | C | 13532 (53) |
| 8 | `ZERO_VELOCITY_Y` | - | script velocity Y = 0 | C | 2 (1) |
| 23 | `DAMP_INERTIA` | - | inertia X,Z *= 0.7; inertia Y = \|Y\| * 0.3 (fighter+0x4470/+0x4478/+0x4474) | C | 81 (27) |
| 31 | `ZERO_INERTIA` | - | inertia (+0x4470/+0x4474/+0x4478) = 0 | C | 382 (27) |
| 33 | `ZERO_INERTIA_Y` | - | inertia Y (+0x4474) = 0 | C | 190 (27) |
| 34 | `SET_INERTIA_Y` | v(/1000) | inertia Y = v | C | 792 (27) |
| 35 | `ADD_INERTIA_Y` | v(/1000) | inertia Y += v * tick | C | 189 (27) |
| 54 | `GROUND_BOUNCE` | - | snap to the highest ground contact (0x1c9868), +0x4424 += dist, inertia Y *= -0.3 | L | 2430 (27) |
| 55 | `GROUND_OFFSET` | - | position Y -= height of the root bone above the floor (0x1c8718) | L | 594 (27) |
| 56 | `ANCHOR_POSE` | - | anchors the root: `+0x4420` = the root slot's (slot 1) position; the anchor matrix `+0x43e0` = slot 2's rotation x slot 0's transposed, the axes turned x -> z -> y (FUN_00100fa8 / FUN_00101110; in state 0x11 a copy of `+0x4210`), `+0x20a4` points at it (the pose's anchored root), flag 0x15; ported (`MotionCmd.anchor`) | C | 108 (27) |
| 57 | `INERTIA_FROM_DISPLACEMENT` | [scale(half/100)] | inertia XZ = the last frames' move over the floor (+0x44a0 / +0x44a8, its length on x and z alone, FUN_001030f8) made 0.02 m * scale a frame; a fall's speed over the edge | C | 378 (27) |

### facing

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 11 | `SET_TRACKING` | strength(half/100), [time] | homing/tracking strength fighter+0x432c ramps to `strength` (0..1) over `time`; consumed by the turn-to-opponent update 0x1e3b40; mode +0x4338=0 | L | 17815 (51) |
| 13 | `TURN_TO_ANGLE` | deg or -1 (the clip's root yaw) | turn the fighter BY the angle (FUN_001e37a0: facing, yaw word, bearings) or by pose layer 2ch +0x9c (-1: the yaw `a` the layer's last evaluation left, `animation.md` 2.3; the facing takes over a throw / reaction clip's root yaw when the next motion starts), then the yaw word (0x1e3778) and the layers' yaw offsets cleared (0x1b6988); skipped while a throw-sync is active (DAT_005239d8) | C | 13037 (27) |
| 28 | `TURN_TO_TARGET` | [mode=4] | yaw += bearing(mode) - facing, mode 0..3 select the reference vector (0x1e8608); mode 4 = no turn; skipped during throw-sync | L | 4752 (27) |
| 41 | `TURN_BY` | deg, [mode, frames \| rate(half/100)], [channel mask] | yaw ramp on both clip players of the channels in the mask (+0x92..+0xa8, FUN_001b6a10): mode 0 off, 1 at once, 2 over `frames` (0 = the rest of the motion), 3 approach by `rate`; FUN_001b6b60 puts it into pose layer +0x98 a frame | C | 2559 (27) |
| 60 | `SET_TRACKING_MODE1` | strength(half/100), [time] | same as 11 with mode +0x4338 = 1 | L | 1512 (27) |
| 71 | `FACE_OPPONENT` | - | yaw += relative bearing to the opponent (fighter+0x3b38 + 0x43a0); skipped during throw-sync | L | 81 (27) |

### anim

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 2 | `RAMP_PLAYER_WEIGHT` | weight(half/100), time, [player mask; 3 with 3 arguments, none with 2] | the running channel's clip players in the mask: weight +0x10 ramps to the value over `time` frames (+0x18 frames, +0x1c step); FUN_001decd8 applies a step a frame and the weight profile's slot weights [corrected: not a speed] | C | 3460 (27) |
| 12 | `START_SUB_CLIP` | player (1 / 2), clip, [profile, weight(half/100), speed(half/100), first, last] | put `clip` on clip player 1 / 2 (channel +0x84 + 4 player) of the running channel from time 0 (FUN_001b5908); defaults weight 1, speed 1, window -2..-2 | C | 918 (29) |
| 14 | `POSE_BLEND` | length(frames) | cross-fade from the previous pose: slot weights +0x2018 = 1 with mask +0x2098 and fade step +0x433c = 1/length (FUN_001e3dc8, faded by FUN_001e3e58); the pose evaluator moves every slot's world matrix toward last frame's by the weight (FUN_001c73a8); needs a run frame (+0x4384) and the model part +0x3d90 [corrected: not a weapon trail] | C | 47566 (53) |
| 19 | `SET_CHANNEL_OVERRIDE` | value(half/100), [mask] | fighter+0x434c[ch] = value (per-channel animation override scalar) | L | 681 (27) |
| 21 | `RAMP_PLAYER_SPEED` | speed(half/100), [time], [player mask=3] | the running channel's clip players: speed +0x40 ramps to the value over `time` frames (FUN_001b56b8) [corrected: not a weight] | C | 3634 (27) |
| 24 | `RAMP_CHANNEL_SPEED` | speed(half/100), time, [mask] | channel+0x30 speed ramps to target over `time` (step +0x38, frames +0x40) | C | 5105 (27) |
| 25 | `EASE_CHANNEL_SPEED` | speed(half/100), factor(half/100), [mask] | channel speed target + exponential approach factor per frame (default 0.25) | L | 2929 (27) |
| 29 | `SET_CLIP_YAW` | turns/360 or -1, channel mask, [layer mask=3] | pose layers 2ch + k of the channels / layers in the masks: yaw offset +0x94 (FUN_001b69c0); -1 = pose layer 2ch +0x9c of the running channel (the sampled root yaw) | C | 3708 (27) |
| 40 | `SET_HAND_SHAPE` | hand (0 left, 1 right), entry (0 / 1), shape (-1 off), [weight(half/100)=1] | the hand entry plays clip PTR_DAT_00429be8[resource id][shape x 2 + hand] of the hand pack a5/0002 from 0 (FUN_001e7e78; `animation.md` 2.5, `remake/engine/hand_pose.gd`) [corrected: not a limb hit effect] | C | 12487 (53) |
| 51 | `CLEAR_NEXT_MOTION` | [mask] | channel+0x52..0x58 = 0xffff: drop the queued next-motion data of the channel(s) | C | 27 (9) |
| 1003 | `SET_EXPRESSION` | id | facial expression (FUN_001d40b8 by command: +0x4654 keeps it, 0 hands back to the state's FUN_001e4ca8; ids > 0x30 are eyelid modes id - 0x2f): face layer 0 on selector[DAT_00426ae8[id]] of CHAR chunk 4 (`animation.md` 7, `remake/engine/face_ctl.gd`); ported [corrected 2026-12-26: the port did not run it] [corrected: not a HUD icon] | C | 12355 (53) |
| 1026 | `OVERLAY_EXPRESSION` | id, weight(half) | face layer 4 (brows and mouth) on selector[DAT_00426ae8[id]] by the weight, `+0x4660` / `+0x4664`, until the next expression (FUN_001d4148 [B03 0x1d4120]) [corrected 2026-12-26: not a HUD icon]; ported (`FaceCtl.overlay`) | C | 108 (27) |
| 3000 | `SET_MOTION_LENGTH` | channel(1\|2), frames \| -1 (player 0) \| -2 (player 1) \| -3 (min of both) | channel+0x18 = length; -1/-2/-3 take it from the clip players' remaining length | C | 8 (2) |
| 3002 | `RAMP_WEAPON_SCALE` | slot(1 buki_1 / 2 buki_2), axis(1 y, 2 z, else x), target(half float), frames | the weapon slot's scale vector (+0x52f0 + 0x10 (slot - 1)): target +0x40, step +0x20 = (target - value) / frames (at once when frames < 1); FUN_001e9258 eases it into the weapon slot's axes | C | 186 (27) |

### combat

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 18 | `ADD_STUN_TIME` | [frames=1] | fighter+0x3a50 (stun elapsed counter) += frames * tick (extends/advances the hit-stun clock) | C | 4807 (27) |
| 20 | `SET_ATTACK_CLASS` | class 0..3 | fighter+0x3b68 = clamp(class, 0, 3): strength class of the running attack (used by guard/guard-impact rules and AI) | C | 28 (27) |
| 26 | `THROW_HOLD` | motion, clip | hold a throw while the opponent is caught (+0x5360 = 5): thrower DAT_00419e04, the motion / clip pair DAT_005239d8 / dc / e0, the thrower at the victim's point, the victim at its height (an airborne victim lands: flags 0x15 / 0x12 cleared), both facing each other on the first hold (`06-combat-logic.md` 8.0.4) | C | 339 (27) |
| 30 | `SET_HIT_EFFECT` | effect type | fighter+0x3a54 = type \| 0x10 (hit-effect kind shown when this attack hits) | C | 3834 (27) |
| 36 | `APPLY_DAMAGE_SELF` | [percent=100] | release `percent` of the fighter's damage pool (+0x3a20..) as life loss: sc3_apply_damage_pool(self, percent, 1) (executor 0x18c914; no argument = 100); used by hit-reaction scripts to spread damage over several frames; ported (`MotionCmd`, `HitReact.damage_pool`, 2026-10-30) | C | 1542 (27) |
| 37 | `APPLY_DAMAGE_OPPONENT` | [percent=100] | sc3_apply_damage_pool(opponent, percent, 1): scripted damage ticks of throws and multi-hit moves; ported | C | 888 (27) |
| 38 | `HEAL_OR_DRAIN` | amount (signed) | FUN_001e5be0: life += amount x the life scale +0x3a04 (at most 240), a bit of the life display +0x3a1c (6 heal; drain 1 / 2 / 3 by flag 0x1b and +0x3b68) [corrected 2026-10-30: in state 0x13 (+0x2320) only an amount of 0 passes, not just the negative ones are skipped]; a drain also calls FUN_001e93d8 (not ported); ported (`MotionCmd.heal`) | C | 2494 (27) |
| 39 | `SET_HITBOX_MASK` | [mask16] | FUN_001e7c80: for i = 0 .. 15 FUN_001b92f8 sets the **body** shapes (owner list `+0x200`, layers under `+0x208`) of layer i **off** when bit i is set, on when clear [corrected 2026-10-30: a bit disables; the list is the body push's, not the hit set]; no argument = 0 (all on); ported (`MotionVM.body_layer`; WorldStep reads the active body spheres) | C | 3559 (51) |
| 42 | `SET_REACTION_FRAME` | frame | fighter+0x437c = frame: from this motion frame on the hit pass may convert a hit into type 0xd (ground/wall bounce) | L | 12804 (27) |
| 43 | `THROW_HIT` | motion id, [?, ?] | throw connects: count a throw in the stats (0x1a3568) and force the opponent into the scripted reaction motion `id` (fighter+0x494 = id, hit type 0xf) | L | 870 (27) |
| 45 | `SET_HIT_MEMORY` | value | fighter+0x3b80 = value (hit-id / combo-link memory) | H | 351 (27) |
| 46 | `BEGIN_STUN` | - | starts the stun gauge [corrected 2026-10-31: not a "dizzy" state]: the stun level (value 0x13, `+0x259a`, 1..3 from the player setup word at the battle start, FUN_001b1d30) becomes the state 4 / 5 / 6 and the gauge `+0x26cc` = `+0x26c8` = `+0x26bc` starts at 25..119 frames (levels 1 / 2: (frame of the running motion - 25) / 55 x 95 + 25, level 1 at most 1 share; level 3: 24), `+0x3a84` = 1, blend channel 8 = the share; any other level ends the stun (ability reset FUN_001e8ac8, hit level FUN_00210918, `+0x3a84` = 0, gauge -1; the next step of the gauge computes -1 / -1 and leaves `+0x3a84` = 1 [C code, B03 FUN_001e8428]); the gauge runs in FUN_001e8910 (09 3.1); ported (`MotionCmd.begin_stun`) | C | 567 (27) |
| 50 | `SET_FORCED_REACTION` | chunk-3 entry index | fighter+0x3b74 = index: the opponent gets this entry of the common reaction table (KH11 chunk 3) when hit (-> +0x3b78) | C | 21 (9) |
| 68 | `SET_MOVE_MODE` | mode, [count \| x, y, z] | status value 8 = mode; with 5 args also +0x44d0..0x44d8 = (x,y,z)/1000 and mode 4; +0x44e0 = count | H | 270 (27) |
| 4022 | `SET_VALUE_ALL` | index, value | status value[index] = value for all channels (mode 0xf); a3: 126 calls in 37 scenes | C | 108 (27), a3: 126 in 37 scenes |

### input

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 27 | `CONSUME_COMMAND` | [cmd \| first, last] | 0 args: clear the whole input-history ring (0x1d8490); 1 arg: clear the cached match of command `cmd`; 2 args: clear commands first..last (cache u16[0x299c+2*i]) | C | 4317 (27) |

### camera

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 15 | `CAMERA_SHAKE_ACROSS` | amp(/1000, -1 = the decay alone), [decay(half/100)=0.5] | camera shake across the view (`05-rendering-audio-ui.md` 3.2 "The shake"; ported) + pad rumble 0x1e93d8 (empty in B03) [corrected: "type A, -1 = default"] | C | 4587 (46) |
| 16 | `CAMERA_SHAKE_UP` | amp(/1000, -1 = the decay alone), [decay(half/100)=0.65] | as 15, up (world y) | C | 18647 (47) |
| 17 | `CAMERA_SHAKE_ALONG` | amp(/1000, -1 = the decay alone), [decay(half/100)=0.5] | as 15, level along the view (positive = toward the target) | C | 328 (28) |
| 47 | `THROW_CAMERA` | [a], [a, b], [a, b, frames] | the director's throw camera: `sc3_camera_director(fighter, 5, frames (15 by default, at most 15), flags)` with flags = a (one argument) or `a << 16 \| b`; FUN_0021aad8 arms slot 3 (type 12): low half 0x8001 (0x8003: 3 in 4) plays track choice `a` of the fighter's camera sets (KH11 chunk 2), else the orbit with the flag groups (bit 0: a preset 0x4439d0); scripts use (2, -32767), (4, -32767), (97) [corrected: not a HUD popup]; ported (`engine/throw_camera.gd`, `05` 3.2), both paths equal to the game step by step (`SC3_THROW_CAPTURE`) | C | 250 (26) |
| 48 | `SET_TRACK_LIMITS` | a/1000, [b(half/100)] | fighter+0x400c = a/1000 (default 0.3), +0x4010 = b/100 (default 1.0) | H | 1087 (27) |

### sound

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 0 | `PLAY_SYSTEM_SOUND` | id (class nibble 0x1000 = positional) | play a system sound / jingle (0x27ad18); only seen scheduled with id -3 | H | 1 (1) |
| 62 | `SHOW_SUBTITLE` | text id, frames, [y=0x163] | calls the empty FUN_00283d78 (subtitle text at x 0x140; nothing in the arcade build) [corrected 2026-10-19] | C | 17016 (27) |
| 2000 | `PLAY_SE` | se id | FUN_0027b4b0: the SE table a2/0005 chunk 14 (bank 0 global, 1 the side's weapon bank, 3 the stage bank by surface) or a remapped id (`05-rendering-audio-ui.md` 5.3; ported: `SoundSE`) | C | 81980 (50) |
| 2001 | `PLAY_VOICE_LINE` | voice id, [variant=0] | FUN_0027bc90: a voice line of the side (CHAR chunk 8's voice table -> voice bank entry + variant; ids & 0x4000 the face expression; 5.4; ported) | C | 55078 (53) |
| 2013 | `PLAY_SCABBARD` | - | SE 0x9c (the scabbard) at volume 1.5 [corrected 2026-12-24: not a stop]; ported (engine/sound_se.gd) | C | 486 (27) |
| 2015 | `PLAY_VOICE_SEQUENCE` | group, [variant + 1] | FUN_00278588: a vtb voice sequence of the group (no variant: the group's cursor, then + 1), its steps play voice lines after their delays (`05-rendering-audio-ui.md` 5.4; ported: `VoiceSeq`) [corrected 2026-10-19: not a sound at a bone] | C | 44523 (27) |
| 2022 | `PLAY_SE_LOOP` | se id | FUN_0027b4b0 with the side's handle 0x53c648 + 0x24 side (2023 stops it; ported) | C | 138 (27) |
| 2023 | `STOP_SE_LOOP` | - | stops the voice of the side's handle (2022's); ported | C | 1110 (27) |
| 2025 | `SHOW_SUBTITLE_MS` | text id, ms, [y] | FUN_00283d80: the text, then the empty FUN_00283d78 for ms / 1000 / dt frames (nothing in the arcade build) [corrected 2026-10-19] | C | 1087 (27) |

### screen

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 1007 | `FADE_SCREEN_IN` | [time(frames)=12], [level(half)=0.7] | dim the side's light: ramp of its dimming value to `level` and stay (FUN_00204938 [B03 0x204450]; section 5 "Light dimming") [corrected: not a screen tint]; ported (remake/engine/effect_lights.gd) | C | 11377 (33) |
| 1008 | `FADE_SCREEN_OUT` | [time(frames)=100], [level(half)=1.0] | restore the light: ramp to `level` (FUN_00204990 [B03 0x2044a8]) [corrected: not a screen tint]; ported (remake/engine/effect_lights.gd) | C | 20460 (51) |
| 1009 | `FADE_SCREEN_RGB` | [time=12], [hold=20], [back=100], [low(half)=0.7], [high(half)=1.0] | dim flash: down to `low`, held, back to `high` (FUN_002049e8 [B03 0x204500]) [corrected: not an RGB tint]; ported (remake/engine/effect_lights.gd) | C | 81 (27) |
| 1019 | `SCREEN_FLASH` | - | kill the side's effect group 2 side + 4 (its sprite groups without flags 0x100000 and its effect lights) and restore its light dimming over 100 frames (FUN_00211ff0 [B03 0x211b08]) [corrected: not a screen flash]; ported (remake/engine/effect_lights.gd, FighterFx) | C | 10795 (47) |
| 1021 | `SCREEN_PARAM_RAMP` | [time=12], [level(half)=0.98], [c] | ramp of the side's second value (table 0x437fd0 [B03 0x4379d0]) to `level`; the largest of the five goes to DAT_003941b0 + 0x114 each frame: the picture output's motion blur (section 5 "The motion blur"); no bout of the arcade reaches it (FUN_00204580 [B03 0x204098]) | C | 108 (27) |
| 1022 | `SCREEN_PARAM_RAMP2` | [time=12] | ramp that value back to 0 (FUN_002045c0 [B03 0x2040d8]) | C | 109 (27) |
| 1030 | `SET_SCENE_TASK_WORD` | a, b, c | writes `c << 16 \| b` into word +0x28 of the task of kind 15 in the side's group, which only command 5002 makes; no pack calls 5002, so it does nothing in the arcade [corrected 2026-12-26: no overlay] | C | 27 (27) |

### vfx

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 1000 | `WEAPON_TRAIL` | slot, [time=0x7fff (to the motion end; \|0x8000 frozen), points=10 (max 14), mode=1, hue=0xff, scale(half)=1, palette=0x400, alpha entry=0] | weapon trail of slot (fighter +0x3c28 + 12 slot; FUN_00217de0 -> FUN_00218100): a band between the blade tip and base paths recorded every frame (sampler FUN_00218c50, vectors 0x440100 through the weapon matrix), B-spline smoothed, wrapped in the circular sprites 14..24 of the effect set a2/0000 with the fighter's palette and hue (HSV); modes 1 / 6 / 7 = kinds 0 / 3 / 2, 2 / 3 a second draw, >= 8 the sprite system (FUN_002139e8: 1020 kind mode - 8 on the trail slot's bone set 0x442ed8, time a2 & 0x7fff, colour a5; ported for the default-emitter kinds) [corrected: not an effect-table spawn] | C | 9478 (49) |
| 1001 | `DRAG_SPARKS` | - | sparks at the ankles, called by the script 0x3091 alone under event flag 0x24, the hit result 2 that no code of the arcade writes: 16 bursts of the sprite system's class 8 (FUN_0020c140, two particles each) in the shared group, at random points between both ankles of the current matrix array, thrown against the ankles' mean move since the previous one (FUN_00209198 [B03 0x208cb0]) [corrected 2026-12-26: not a camera point]; ported (`HitSparks.script`) | C | 27 (27) |
| 1004 | `STOP_TRAIL` | [slot] | end the weapon trail of slot (all 27 without it): the slot (fighter +0x3c28) is freed, time 0, fade -1/14; the trail retracts 2 points a frame (FUN_002164f0 / FUN_00216498) | C | 10551 (50) |
| 1005 | `SPAWN_RIBBONS` | bone-set, time(frames, < 0 = to the motion end), mode(0..2), [colour=0xc1] | FUN_002136e0: a group of the sprite system on the bones of the set (0x5a: on the 1010 point): mode 0 class 0x19 (ribbons, 5 a bone), 1 class 0x18 (quads, 0x18 a bone), 2 class 9 (1018's ribbons, 8 a bone); 0xc1 = the colour 0x7c for the modes 0 and 2, the class's own for 1 [corrected 2026-12-26: a time, not a length]; ported (`FighterFx._ribbon_set`) | C | 1500 (27) |
| 1006 | `SPAWN_BODY_SPRITES` | bone-set, time(frames), style(0..2), [colour=0xc1], [flags], [width scale(half)] | one streak a bone of the set from the sprite system FUN_0020c588 (FUN_00213868): style 0 / 1 / 2 -> class 0x12 / 0x13 / 0x32 (emitter FUN_00207da0: a camera-facing quad over the bone's vector pair, half width = the pair's w x 0x439720[fighter], ends moved out by 0.4 w; electric arcs of sprite 33 / smoke of 34 / 35, 16 cells in 28 frames, additive), colour alpha x 1 / 0.8 / 1 [corrected: not a size], colour 0x80 / 0x40 / 0xa0 for 0xc1, one bone a frame, each lives `time` frames (styles 0 / 1: alpha 4 -> 0 clamped to 1, style 2: 1 -> 0); a4 = the colour code, a5 = flags of the emitter (bit 0: width x 1.4), a6 = width scale (half; 1 without it); scripts use it in hit reactions (bank 2: (2, 30, 0, 0) on 11.5k calls) and throws, Mitsurugi's specials (92, 60, 0, 0xc1) = blue arcs on both forearms; ported (engine/fighter_sprites.gd) | C | 55962 (35) |
| 1010 | `BONE_TRACKER` | bone (\|0xf000 = point FUN_0020d368), [follow=0] | the sprite system's follow point DAT_0043f7f4 (FUN_0020fce0: a task, flags 0x380, generic vtable 0x4b1790, under the effect root 0x43f830 +0xc, no drawing [L]): the bone slot's origin (FUN_0020d340; \|0xf000: M v0 of FUN_0020d368), every frame when a2 != 0 (FUN_0020ff10), else the command frame's; set 0x5a of 1018 / FUN_0020c140 makes a particle array follow it (FUN_0020fe70) [corrected: 0x380 are task flags, not a size; its purpose was open]; ported (engine/fighter_sprites.gd) | C | 34894 (39) |
| 1011 | `SPAWN_COLOR_FX` | set, kind, colour, life | an effect light at the point of set `set` with kind `kind` (1 = flicker), one a side (FUN_00204be8 [B03 0x204700]; section 5 "Hit effects"); ported (remake/engine/effect_lights.gd) | C | 1180 (33) |
| 1012 | `SPAWN_COLOR_FX_A` | colour, life | an effect light at set 0x5a (the 1010 point), kind 0 (as 1011); ported | C | 1885 (39) |
| 1013 | `SPAWN_COLOR_FX_B` | colour, life | as 1012 with kind 1 (flicker); ported | C | 4 (3) |
| 1014 | `SPAWN_COLOR_FX_C` | colour, life | an effect light at set 0x59 (the midpoint of the bodies), kind 0; colour FUN_00207560(colour), a new one fades the side's old (as 1011) [corrected: not a VU1 object]; ported | C | 33825 (27) |
| 1015 | `SPAWN_COLOR_FX_D` | colour, life | as 1014 with kind 1 (flicker); ported | C | 247 (27) |
| 1016 | `SPAWN_FLASH` | kind(0, 1), bone-set | one mirrored flash of class 0x43f870[kind] (23 as 1018's, 0x33 = sprite 11) at the point of the set (FUN_00212088 [B03 0x211ba0]); ported (`FighterSprites.start_flash`) | C | 140 (27) |
| 1017 | `SPAWN_IMPACT_FX` | a, b | the weak (opponent's hit class +0x3a68 < 2) or strong hit effects: sparks, light, the shock wave and a class-0xd burst (FUN_00212560 [B03 0x212078]; section 5 "Hit effects"); run on the script's own frame: the point is the mean of the thrown fighter's shapes of layer b, the direction the move of the opponent's shapes of layer a, whose trail stops (FUN_00212438); ported (`HitSparks.script`); under battle rule 72 (the console modes' coin mission, never on in the arcade) also the opponent's coins (FUN_002a3ee8, `stage-geometry.md` 6 "Battle-rule pickups") | C | 788 (27) |
| 1018 | `SPAWN_FX_PAIR` | [bone-set=0x5a] | FUN_00212088 (a sprite-system flash FUN_0020c140 of class 0x43f870[0] = 23 at the 1010 point: one default-emitter particle of sprite 31, the fixed white, half size 2.56 + 0.32 r growing from 0, alpha 1 -> 0.3 over 8 .. 10 frames, drawn by draw type 22 (descriptor flags 0x4000: the quarter-sheet lens flare mirrored into 4 quadrants)) plus 8 frames of class-9 ribbons of the sprite system FUN_0020c588 (8 a bone, colour 0x80 blue, emitter FUN_00208c50: B-spline strips of sprite 30 through each particle's last 16 positions; set 0x5a = one empty bone whose array follows the 1010 point FUN_0020fe70: bolts that start 2.56 .. 5.12 m above it and close in by channel 2, jittered 0.16 m a frame); all 1792 calls have no argument [corrected: not a screen flash]; ported (engine/fighter_sprites.gd) | C | 1792 (34) |
| 1020 | `SPAWN_BONE_SPRITES` | kind(0..18), count scale(half), time(frames, < 0 = to the motion end), -, bone-set, [colour=0xc1] | sprite-system particles (FUN_002139e8 -> FUN_0020c588) on a bone set: class 0x43f930[kind], max(4, (int) (0x43f980[kind] x scale)) particles a bone, colour 0x43f9d0[kind] for 0xc1 with its alpha x 0x43fa20[kind] [corrected: not a size]; spawned along the bones' movement, rising (motion-commands.md 5); Mitsurugi's bank-0 specials with value 19 = 4 / 5: kind 0 on the weapon slot 23 = 48 flames of class 39 (sprite 26, 8 x 8 cells) until the motion's end; kinds 14..16 are the ribbons of classes 0x1b / 0x1c / 0x3b (emitter FUN_00208c50: arcs that follow the bone, falling sparks); kinds 0..17 ported (engine/fighter_sprites.gd) | C | 4638 (35) |
| 1024 | `WEAPON_TRAIL_NATURAL` | same as 1000 | 1000 with flags bit 0: natural cubic splines through the recorded points (FUN_00215e68 / FUN_002160f0, 6 points between) instead of the B-spline | C | 69 (27) |
| 1025 | `SPAWN_BONE_SPRITES_B` | kind, count scale(half), -, bone-set, time, [colour=0xc1] | as 1020 with the argument order of the bone set and time swapped and flags 0x40000 = spawned no higher than the floor (kinds 8 / 9: 0x4040000, also the floor polygon's colour, not ported) | C | 299 (27) |
| 1029 | `KO_BURSTS` | [a] | FUN_00213c80: 64 frames of sprite-system bursts at the slot origins of the command's frame, colour 8: class 0x37 (emitter FUN_00208650: 8 particles at slot 2, each 16 spikes of sprite 7 up to 0.64 .. 5.44 m long growing with channel 2) and class 0x38 (default emitter: 64 sparkles of sprite 27 at slot 14, rising 0.015 a frame); also FUN_00213b90 (the brightness word +0x410 of the render context eased to 0.2 over 60 frames after 160: the effects drawn after it darken) and DAT_0043f7e4 = 1 (FUN_0020ffc0); Mitsurugi's 0x102a issues it once with a = 64 [corrected: not "set life to 0 with fade"]; the bursts (engine/fighter_sprites.gd) and the ramp (FighterFx.brightness) ported | C | 27 (27) |
| 1031 | `CLEAR_SIDE_FX` | - | FUN_00210690 [B03 FUN_002101a8] on the fighter: the 1010 point cleared (FUN_0020fcd0), the effect tasks of the side's groups 2 side + 4 / + 5 of the effect root 0x43f830 killed (the sprite system's groups, the inhale's master) and the stun aura's words 0x528b00 + 0x18 side (FUN_002109e0); also run by the round flow's clears (with side -1: the shared groups 2 / 3), the groups' effect lights included [corrected: not an overlay control]; ported (engine/fighter_fx.gd `clear_side`, engine/effect_lights.gd `kill_side`) | C | 54 (27) |
| 1032 | `RESTART_STANDING_FX` | - | FUN_00211a70 [B03 FUN_00211588]: the standing effects' restart (the clears of 1031's 1010 point, 1014's effect light and the stun aura, then: the computer's Legend aura, class 0x32 streaks on set 0x67 held for good; the eyes' mode-3 ribbons of Yoshimitsu / Night Terror / Abyss; Abyss's inhale FUN_002e6d50); also run by every fighter reset FUN_001e3d88 and the round flow (motion-commands.md 5) [corrected: not an overlay control]; ported (engine/fighter_fx.gd `standing`, engine/inhale_fx.gd) but fighter 0x18 | C | 54 (27) |
| 2007 | `BODY_DUST` | - | FUN_00280d08 [B03 0x280750]: floor dust at the slots 1, 5, 9, 13, 16, 17, 20, 21 on the surface under the root, as a sliding foot's (`06-combat-logic.md` 8.0.10); one pack, a5/0633 [corrected 2026-12-24: not a sound]; ported (engine/foot_steps.gd `script_dust`) | C | 14 (1) |
| 2018 | `BODY_IMPACT` | bone-set, size/100, strength/100, [se id], [shake/1000] | FUN_002806c0 [B03 0x280108] with kind 1: a body's fall, slam or throw: dust bursts at the root, grass blades, a wind blast, the SE (0x62 also hits the breakable pieces), the shake (`06-combat-logic.md` 8.0.2 "The body's impact") [corrected 2026-12-24: not a sound with parameters]; ported (engine/body_impact.gd) | C | 1120 (27) |
| 2019 | `BODY_IMPACT_FLASH` | bone-set, size/100, strength/100, [se id], [shake/1000] | as 2018 with kind 8: added flashes and larger smoke [corrected 2026-12-24]; ported (engine/body_impact.gd) | C | 90 (28) |
| 5000 | `GLITTER` | bone-set, [frames=1, half size(half)=0.3, colour] | glitter from the set's first bone: a spark every 3rd frame, white and coloured, sized and turned anew each frame (B03 FUN_002dfdb0; section 5 "The effect commands 5000 .. 6015"; ported) | C | 1007 (27) |
| 5001 | `LIGHT_DOME` | bone-set, life(half), size(half), [ring height(half)=1, colour, ALPHA index] | a dome of light on the floor under each bone, white-hot to blue, with a dark disc and eleven rings (B03 FUN_002e5d28; section 5 "The effect commands 5000 .. 6015"; ported) | C | 14 (2) |
| 5007 | `TWISTER` | x, y, z (half) | the Twister (DAT_00540f70) at the point (FUN_002f1db0) and a whirl of arcs over it (`motion-commands.md` 5); it pulls the grass blades of effect type 65 (`stage-geometry.md` 3.3); event scripts only | C | - |
| 5008 | `ABYSS_AURA` | bone-set, life(half), size(half) | six added and subtracted sprites held on each bone, fading in 10 frames after its life ('abyssb', B03 FUN_002e6378; section 5 "The effect commands 5000 .. 6015"; ported) | C | 6 (1) |
| 5009 | `TWISTER_SET` | 0, active \| 1, radius factor(half) | the Twister's active byte or radius factor, every whirl's too (case 0x1391, FUN_002f1e90 [B03 FUN_002f18d8]); event scripts only | C | - |
| 5010 | `EXPLOSION` | bone-set, [not read] | at each bone of the set three bursts of smoke, two lights, a point that trails puffs and three chips (B03 FUN_002e6458 -> FUN_002f3c20; section 5 "The effect commands 5000 .. 6015"; ported) [corrected: the second argument has no reader] | C | 567 (27) |
| 5012 | `MIST` | bone-set, puff life(half), life(half), colour, [speed(half, /60)=9, size(half)=1, yaw(deg), pitch(deg)] | a puff every other frame along the bone's x turned by the two angles ('mistM', B03 FUN_002e64a8; the scripts pass the angles as halves, the case reads whole degrees: 22944 is 264 degrees; section 5 "The effect commands 5000 .. 6015"; ported) | C | 9 (1) |
| 5015 | `FRAME_WARP` | bone-set | with exactly two arguments, the id included: at each bone of the set a lens and two spreading rings that bend the picture behind them (B03 FUN_002e60c0; section 5 "The lens and the rings of 5015"; ported) [corrected: not an emitter variant] | C | 526 (27) |
| 5017 | `BEAM` | bone-set, yaw(half, deg), pitch(half, deg), time(half), speed(half, /60), half width(half), [flags 1 follow / 2 turn, colour, ALPHA index] | a band of light that runs out of each bone, turned to the camera, and narrows after its time (B03 FUN_002e65f8 -> FUN_002f7b10; section 5 "The effect commands 5000 .. 6015"; ported) | C | 176 (27) |
| 5019 | `INHALE` | bone-set, life(half), radius(half), pull(half), spread(deg), size(half), [flags=4, 2 turns(deg), colour, ALPHA index] | Abyss's inhale: 20 specks drawn into each bone, about the axis to the opponent ('inhaleM', B03 FUN_002e6798; section 5 "The effect commands 5000 .. 6015"; ported for the six arguments the scripts pass) | C | 112 (1) |
| 6000 | `SHOCK_WAVE` | bone-set, [colour, ALPHA index, thickness(half)=0.5, radius(half)=1.5, growth(half)=0, speed(half)=1/16, life(half)=20, sheet] | the hits' shock wave of six cones on the matrix of each bone, at half the alpha and whole behind ('SHEfShWa', B03 FUN_002abcc0; section 5 "The effect commands 5000 .. 6015"; ported) | C | 112 (27) |
| 6001 | `SHOCK_WAVE_B` | as 6000 | the same with the hits' own cones, clear behind (B03 FUN_002acd20; section 5 "The effect commands 5000 .. 6015"; ported) | C | 1 (1) |
| 6002 | `SWEAT` | bone-set, [colour, speed(half)=0.05, life(half)=15] | five drops, each a line, thrown off each bone with 0.075 of its movement ('SHEfSwea', B03 FUN_002aa860; section 5 "The effect commands 5000 .. 6015"; ported) | C | 1 (1) |
| 6012 | `PILLAR` | bone-set, [colour, ALPHA index, height(half)=2, rate(half), far radius(half)=1.25, rate(half), base radius(half)=0, rate(half), life(half)=60, sheet] | a ring of 13 columns on the floor under each bone, fading upwards ('SHEfPiGr', B03 FUN_002a6bb0; section 5 "The effect commands 5000 .. 6015"; ported) | C | 164 (27) |
| 6014 | `ROCKS` | bone-set, [size(half)=0.25, speed(half)=0.1, life(half)=60] | at each bone's floor six rocks that bounce and split ('SHEfRoBr'), twelve specks of dust ('SHEfRoSp') and a disc of the pillar (B03 FUN_002af0f0, FUN_002a6310, FUN_002a6bb0; section 5 "The effect commands 5000 .. 6015"; ported) | C | 16 (1) |
| 6015 | `SPARK_MESH` | bone-set, [colour, ALPHA index, size(half)=0.025, speed(half)=0.1, life(half)=40] | the hits' spark mesh, 15 sparks, at each bone ('SHEfClDs', B03 FUN_002a5740; section 5 "The effect commands 5000 .. 6015"; ported) | C | 164 (27) |
| 6016 | `BONE_DUST` | bone-set, [scale(half)=0.1, smoke life(half, frames)=60, duration(half, frames)=1, sound] | floor dust under each bone of the set (task vtable 0x4b59b8, FUN_002a30d8): a smoke of the floor surface class (FUN_0029f158, 12 classes `SmokSto`..`SmokSand`, stage textures types 32..43) on the first frame, then along the bone path while the duration lasts; optional sound id (<0x10e, 0x27b4b0) [corrected: not a generic bone effect] | C | 44710 (50) |
| 6017 | `BONE_DUST_AIR` | as 6016 | 6016's smokes at the bone itself instead of the floor under it (task vtable 0x4b27f8; section 5; ported) [corrected: "variant of 6016"] | C | 109 (28) |
| 6018 | `DUST_RING` | bone-set, [size(half)=0.3, speed(half)=0.5, smoke life(half, frames)=60, smokes=6, sound] | a ring of floor smokes at each bone of the set (two one-frame tasks, vtable 0x4b5930, FUN_002a3a18: n / 2 at half speed and n), surface class from the floor as in 6016 [corrected: not a trail] | C | 4294 (35) |
| 6019 | `DUST_RING_AIR` | as 6018 | 6018's rings at the bone itself instead of the floor under it (ring vtable 0x4b27c0; section 5; ported) [corrected: "the same code as 6018"] | C | 81 (27) |
| 6022 | `IMPACT_FX` | bone-set(\|0x8000 = weapon point), size(/100, 1..99 else none), strength(/100), [sound, shake/1000] | two rings of 3 / 6 floor smokes (life 30, speeds 0.375 / 0.625 x size, as 6018) at each bone; strength > 0 also hits the breakable stage objects at the point (FUN_001c2ad0 / FUN_00170e38; without a floor polygon a stale code that breaks nothing, `stage-geometry.md` 6); sound (<0x10d), camera shake up as command 16 with the decay 0.65 (only with all five arguments and shake > 0) and pad rumble (0x1e93d8, empty in B03) | C | 21329 (29) |
| 6025 | `IMPACT_FX_B` | as 6022 | 6022 again: the same rings, hit and shake, without its test of the resource id 0x2a and with the sound id 0x10d allowed (section 5; ported) | C | 257 (27) |
| 6026 | `BONE_LINE_DUST` | bone-set-1, bone-set-2, [scale(half)=0.1, smoke life(half, frames)=60, duration(half, frames)=1, sound] | floor smokes at rest along the line from each bone of set 2 to each of set 1 (task vtable 0x4b5968, FUN_002a3770).  The packs' one call names the same bone twice, so nothing is drawn, and its sound 0 is the empty SE_DUMMY (section 5; ported) [corrected: "effect linking two bone sets (e.g. beams)"] | C | 29 (2) |
| 6027 | `TEAR` | bone-set, [colour, ALPHA index, size(half)=0.006, tail rate(half)=0.005] | a tear falls from each bone (the scripts: the eye slots 64 / 72), runs out on the floor and leaves a stain (B03 vtables 0x4b5fb8, 0x4b6438; section 5 "The effect commands 5000 .. 6015"; ported) [corrected: "particle burst variant"] | C | 54 (27) |

### scene

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 4004 | `SET_STAGE` | code (stage OR layout << 8) | FUN_001e9738: the stage DAT_00419c8c = code & 0xff, its layout (code >> 8) & 0xf, both in DAT_00419c88 (the encoding of the random stage table); event scripts only: 31 calls in 21 a3 scenes (the endings and the last-boss entrances: stages 3, 18, 25 .. 31, 33, 34, 36 .. 38, 40, 41), none in the KH11 packs, and no a3 scene runs in the arcade (`a3-scene-package.md` 3.3) | C | - (a3: 31 in 21 scenes) |
| 4006 | `FADE_OUT` | frames, [colour 0 black / 1 white], [flag] | FUN_001a5cf8(c, c, c, 1, frames / dt): the screen fade level runs 0 -> 1 to black (0) or white (1); another colour value starts nothing; flag != 0 also stores -1 in DAT_0041ad74 (FUN_001a6820); a3: 114 calls in 38 scenes | C | - (a3: 114 in 38 scenes) |
| 4007 | `FADE_IN` | frames, [colour 0 black / 1 white] | FUN_001a5cf8(c, c, c, 2, frames / dt): the fade level runs 1 -> 0 from black / white; another colour value does nothing; a3: 102 calls in 30 scenes | C | - (a3: 102 in 30 scenes) |
| 4008 | `ACTOR_DRAW` | slot, on, [b=-1] | actor `slot` (0 / 1 the human / computer side DAT_00419d16 / DAT_00419d15 outside battle phase 0x17, else the index itself; below 4): FUN_001e1c28 [B03 FUN_001e1c20] starts no motion, it stores the actor's three draw flags +0x2334 = on (the body), +0x2338 = b (the weapon, -1: on), +0x233c = the select scene's third (-1: on; 0 when FUN_001e6c10 holds, which also zeroes b when FUN_001e7808 accepts the fighter id +0x2320) and, with a model loaded (+0x3d68), shows or hides it (FUN_00295a78 when b != 0 while DAT_00419d02 is not 2 or 3, else FUN_00295ae0); in a battle scene the fighter's model task FUN_001e1878 rewrites +0x233c = 1 each frame (modes 0, 1, 5 on); the select's previews use it too [corrected: not a motion, docs/README.md register 2026-11-24]; a3: 462 calls in 90 scenes | C | - (a3: 462 in 90 scenes) |
| 4010 | `SET_ACTOR` | slot, id, [k=-1], [w=-1] | FUN_001d6720 loads fighter `id` into an actor (slot 0 the human side DAT_00419d16, 1 the computer side DAT_00419d15, 2 / 3 the extra actors; the slot as given in battle phase 0x17) with variant k (-1: the stored DAT_0041a7e8) and weapon w (-1: sc3_player_set_fighter's default), and marks the actor in the event block (+0x20 + 2 slot: bit 0 off, bit 1 on; bit `slot` of +0x30 on); event scripts only: 31 calls in 14 a3 scenes (Abyss 38 / Night Terror 39 in the last-boss entrances), none in the KH11 packs | C | - (a3: 31 in 14 scenes) |
| 4011 | `ACTOR_PLACE` | slot, x, y, z | actor `slot` (0 / 1 the human / computer side DAT_00419d16 / DAT_00419d15 outside battle phase 0x17, else the index itself; below 4): FUN_001e3670 puts the actor at (x, y, z) (+0x4420 / +0x4450, +0x3d70 with y + 1.2), clears its velocity words and its five motion channels' offsets; a3: 13 calls in 7 scenes | C | - (a3: 13 in 7 scenes) |
| 4012 | `ACTOR_YAW` | slot, deg | actor `slot` (0 / 1 the human / computer side DAT_00419d16 / DAT_00419d15 outside battle phase 0x17, else the index itself; below 4): FUN_001e3738(deg / 360, actor): the facing +0x43d4 in turns, +0x43d0 / +0x43d8 cleared; a3: 6 calls in 5 scenes | C | - (a3: 6 in 5 scenes) |
| 4013 | `SET_EVENT_BYTE_0C` | v | the event block's byte +0xc = v (query 4002 compares it); a3: 337 calls in 85 scenes | C | - (a3: 337 in 85 scenes) |
| 4014 | `EVENT_CAMERA` | track (below 16) | FUN_00224a48 hands the camera director's event slot the track at the event block's list +0x34 [track], FUN_00224ad8 resets the camera; the event block's +0x14 = 1 and +8 = 0; ported (`remake/engine/throw_camera.gd`, the a3 camera chunk); a3: 358 calls in 90 scenes | C | - (a3: 358 in 90 scenes) |
| 4015 | `STAGE_TIME_SCALE` | percent | the stage task DAT_00419cb4: +0x58 = percent / 100 and flag 0x20 in +0x6a [L: the stage animation's time scale]; a3: 17 calls in 10 scenes | C | - (a3: 17 in 10 scenes) |
| 4016 | `NOP_4016` | a, b | sc3_cmd_exec has no case for it (no effect in this build); a3: 7 calls in 1 scene | C | - (a3: 7 in 1 scene) |
| 4017 | `EVENT_END` | - | the event block's byte +0xf = 1, the scene's end: the event controllers (A10 sc3_eventctrl_task_update 0x28e0f0, the scenes of a bout and of mode 1; FUN_0028e530, those of the modes 0xf / 0x12 / 0x13) end the scene when it is set or the human side presses START (bit 0x8000; FUN_0028e530 only in mode 0x13): the two scene tasks (block +0xd4 / +0xd8) end, FUN_0027d5e8(-1, 0, 2, 1) [L: the BGM fades] and the flow goes on (a bout's phase 0x16 to phase 1, the fight, or 0x1a after the scenes 0x49 / 0x66; mode 0x13 to scene 0xd / 0xb, mode 1 to scene 0x2f) [corrected 2026-11-21: its reader]; every scene calls it; a3: 318 calls in 90 scenes | C | - (a3: 318 in 90 scenes) |
| 4018 | `SET_FLAG_2B_ALL` | - | sc3_set_flag(channel, 0x2b, 1, mode 0xf); no script uses it | C | - |
| 4019 | `EVENT_ACTOR` | slot | the event block's +0x1c = actor[slot] (the index itself; below 0: DAT_00419dd0, the human player's fighter): the fighter the scene script's commands and queries act on (sc3_cmd_exec and sc3_mscript_query take +0x1c for fighter 0); a3: 90 calls in 28 scenes | C | - (a3: 90 in 28 scenes) |
| 4020 | `ACTOR_EVENT_MOTION` | n, [w] | on the running fighter: FUN_001b5908 starts motion n OR 0x3000 on its first channel (+0x820; flag 0x80 when w & 0x100), clears +0x840 / +0x85c / +0x4388 and resets +0x4630; the event block's word +0x20 + 2 side gets bit 0 and the word +0x28 + 2 side = w (2 without it); a3: 411 calls in 28 scenes | C | - (a3: 411 in 28 scenes) |
| 4021 | `SET_EVENT_BYTE_0E` | - | the event block's byte +0xe = 1: the scene task (A10 FUN_0028f570) clears it before each run of the script and keeps it in its +0x80, which the next frame's readiness check (FUN_0028fb48) reads: set, the scene waits (its script does not run) while an actor of the setup (event word +0x20 + 2i bit 1) is not ready, where it otherwise runs on without it, and once the loads are done the stage task DAT_00419cb4's time scale (4015) goes back to 1 (+0x58 = 1.0, flags 0x28 in +0x6a, 0x20 alone for stage codes >= 0x1a) [corrected 2026-11-21: its reader]; a3: 38 calls in 25 scenes | C | - (a3: 38 in 25 scenes) |
| 4023 | `SET_EVENT_WORD` | v | two arguments only: the event block's word +0x28 + 2 x the running fighter's side (+0x22c0) = v (4020 and 4033 write it too) [corrected 2026-11-21: not a per-player table]; its reader, the pose step (A10 FUN_001df448), takes it only in the battle phases 0x16 / 0x17 (an a3 scene before the fight, the demo) and then evaluates the pose (FUN_001c5f00) with flag 0x20 for word & 0xf = 1 (of the root slot only the float +0xbe4 takes the size factor +0x3c4), 0x10 for 2 (the root slot not scaled), 0 for 0 (the whole root slot scaled, the flag of the other phases), and not at all for 3 .. 15 (a fighter whose +0x2378 is 0 takes flag 1 in any phase) [C code, 2026-11-22]; the 27 KH11 packs call it too, so it runs in arcade bouts, where no one reads the word; a3: 9 calls in 5 scenes; ported (`MotionCmd.event_word`), its reader too (`FighterMotion.eval_flags`, for the console's scenes 0xa0 / 0xa1: the word is 1 there [C capture, 2026-12-25]) | C | 1296 (27), a3: 9 in 5 scenes |
| 4024 | `SET_EVENT_COUNTER` | v | DAT_0041a6a2 = v, the word query 4005 returns; a3: 75 calls in 45 scenes | C | - (a3: 75 in 45 scenes) |
| 4025 | `RESTART_MOVER` | v | FUN_00162598(0, v): restarts kind-3 mover 0 on the path whose byte +9 is v (stage-geometry.md 3.1); a3: 4 calls in 2 scenes | C | - (a3: 4 in 2 scenes) |
| 4026 | `MOVER_SPEED` | percent | DAT_003dcfb0 = percent / 100, the kind-3 movers' speed factor (stage-geometry.md 3.1); a3: 2 calls in 2 scenes (65) | C | - (a3: 2 in 2 scenes) |
| 4027 | `SET_OPPONENT` | slot (below 4) | the running fighter's opponent pointer +0x22cc = actor[slot] (the index itself, no side mapping); a3: 53 calls in 15 scenes | C | - (a3: 53 in 15 scenes) |
| 4028 | `EVENT_OBJ_CREATE` | object (below 8), model (below 8) | the event objects (manager at the event block's +0xdc): FUN_00290b58 ends the object slot's old task and creates an `EventObject` task of the model +0x50 [model] with its motion +0x70 [model]; a3: 62 calls in 32 scenes | C | - (a3: 62 in 32 scenes) |
| 4029 | `EVENT_OBJ_FLAG` | object, v | FUN_00290fd0: the object task's byte +0x69 = v [L: shown]; a3: 151 calls in 32 scenes | C | - (a3: 151 in 32 scenes) |
| 4030 | `EVENT_OBJ_ATTACH` | object, slot, bone | FUN_00290f28: the object follows bone `bone` of the side-mapped actor `slot`: +0xb0 [object] = (slot << 8) OR bone, -1 for a slot below 0; a3: 93 calls in 32 scenes | C | - (a3: 93 in 32 scenes) |
| 4031 | `RESTORE_ACTOR` | - | outside battle phase 0x17: FUN_001d6720 reloads the human side's actor with the stored id / k / w (DAT_0041a7e6 / e8 / ea) and sets its +0x20 bits as 4010 does (not 4010's +0x30 bit); a3: 2 calls in 2 scenes | C | - (a3: 2 in 2 scenes) |
| 4032 | `SET_EVENT_BYTE_12` | - | the event block's byte +0x12 = 1 (query 4008 reads it); no script uses it | C | - |
| 4033 | `CLEAR_EVENT_WORDS` | - | DAT_0041a6a4 = 1; for both sides the event word +0x28 + 2 side = 0 and sc3_set_flag(actor, 8, 0, 3); no script uses it | C | - |
| 4034 | `CRACK_WALLS` | v | FUN_0016f3f0(1.0, v) posts the stage-event queue's kind 1, **crack** {group v, power 1.0} (FUN_0016c060): the breakable walls of group v crack as under a wall hit (stage-geometry.md 3.1); a3: 12 calls in 10 scenes | C | - (a3: 12 in 10 scenes) |
| 4035 | `EVENT_OBJ_PLACE` | object, x, y, z | FUN_00290cf0: the object's position +0x130 = (x, y, z) (the s16 values as floats), matrix rebuilt, detached (+0xb0 = -1); a3: 8 calls in 8 scenes | C | - (a3: 8 in 8 scenes) |
| 4036 | `EVENT_OBJ_ROT_0` | object, deg | FUN_00290d60: the object's rotation component +0x140 = deg / 360 (turns), matrix rebuilt, detached; no script uses it | C | - |
| 4037 | `EVENT_OBJ_ROT_1` | object, deg | FUN_00290df8: the same for +0x144; no script uses it | C | - |
| 4038 | `EVENT_OBJ_ROT_2` | object, deg | FUN_00290e90: the same for +0x148; no script uses it | C | - |
| 4039 | `CROSSFADE` | frames | FUN_0014e368: an `X-Fade` task over frames / dt from the frame copy at DAT_0041b254; a3: 10 calls in 6 scenes | C | - (a3: 10 in 6 scenes) |
| 4040 | `SET_STAGE_WEIGHT` | index, value(half) | in the stage file DAT_00419cb8 with a version word (byte 0 x 1000 + byte 1) above 9004: the float that entry `index` of the list at +0x44 points at = value (0x3c00 = 1.0) (the model table +0x44: weight words, operands of the stage's node programs, the list the lightning writes too, stage-geometry.md 3.3); a3: 82 calls in 27 scenes | C | - (a3: 82 in 27 scenes) |
| 4041 | `EVENT_OBJ_PLAY` | object, clip, loop | FUN_00290f88: when the model slot has a motion (+0x70 [object]) the object plays `clip` (+0x160, state +0x164 = 2, time +0x15c = 0, +0x168 = loop != 0); no script uses it | C | - |
| 4042 | `BGM_PLAY` | id | at argc 2 only (the id included): FUN_0027d0f0(id) [B03 0x27cb38]: the gate, the stream started on track `id` by its second path (FUN_00276b40(id, 1) [B03 0x276588]: the file entered in CRI ADXT's list and the list started, the seamless play [L]), the level 1.0 and the current id DAT_00464e58 = id, as `play` without the CHALLENGER line; then FUN_0027daa8(0.7) [B03 0x27d4f0]: the level 0.7 without a fade [C code, 2026-12-08]; a3: 75 calls in 48 scenes; ported for the martial-arts demos (`Bgm.play_event`, `EndingScene`) | C | - (a3: 75 in 48 scenes) |
| 4043 | `TINT_MODELS` | a, b, c, [d=0.5], [e=1.0] (halves) | FUN_002f8db0 on the running fighter's model objects +0x22d0 and +0x22d4 (body, weapon): two passes over every model part's texture palettes with the five values [L: a colour treatment]; a3: 9 calls in 4 scenes | L | - (a3: 9 in 4 scenes) |
| 4044 | `PICTURE_FADE_IN` | frames | FUN_0014ea18: the overlay task (one at a time) draws the event block's picture +0xe0 with its alpha rising by 1 / (frames / dt) a frame; a3: 3 calls in 3 scenes | C | - (a3: 3 in 3 scenes) |
| 4045 | `PICTURE_FADE_OUT` | frames | FUN_0014ea40: the same with the alpha falling to 0; no script uses it | C | - |
| 4046 | `PICTURE_ALPHA` | value(half) | FUN_0014ea68: the overlay's alpha = value, no ramp; no script uses it | C | - |
| 4047 | `PICTURE_END` | - | FUN_0014ea90: ends the overlay task; no script uses it | C | - |
| 4048 | `PICTURE_COLOUR` | r, g, b (halves) | FUN_0014eaa8: the overlay's colour (DAT_0039bed8 ..), redrawn when it changes; no script uses it | C | - |
| 4049 | `SET_ACTOR_MOTION_WORD` | slot, v | actor `slot` (0 / 1 the human / computer side DAT_00419d16 / DAT_00419d15 outside battle phase 0x17, else the index itself; below 4): the actor's +0x233c = v (the third draw flag of 4008); no script uses it | C | - |
| 4050 | `SET_WEAPON_WEIGHT` | index, flag | the list of 4040 in the running fighter's weapon object (+0x22d4, its file at +0x50, version above 9004): the entry's float = 1.0 for flag 1, else 0 (the bound check lets index equal the count, one past the list) [corrected 2026-11-21: not a scene object list]; no a3 scene uses it: 8 calls in script 0 of Lizardman's small pack 0632 (indices 1 .. 4, flags 0 / 1), his demonstration of game mode 10, which the arcade never starts [corrected 2026-12-25: "run in his arcade bouts"], and there they write nothing: his arcade WEAP files 464 .. 471 (version 9014) have empty tables (count 0; of the WEAP groups only Night Terror's 592 .. 597 hold one word, entry 1 = 1.0 at file +0x100, the weight of his wings' draw nodes, `model.md` 3.2 "Modifier programs" [corrected 2026-12-22: "not a draw node's weight word"]) [corrected 2026-11-21: no weight word switches]; the console's weapons 1267 .. 1274 have the table they are for, five words: script 0 clears 1 .. 4 and sets the one of his costume and colour k = 0 / 1 / 8 / 9 (query 142), one severed tail per colour (`a3-scene-package.md` 3.3 "The tail comes off") [C data + C capture of k 0 and 1, 2026-12-25]; the other code that touches a model's +0x44 table works on the stage model (the lightning's LgtCtrl FUN_00158328, the type-9 rings) or relocates it at load (FUN_00149650 / FUN_001496c8), so Night Terror's word keeps its file value in every bout [C code, 2026-11-22]; ported (MotionCmd.weapon_weight) | C | 8 (1) |
| 4051 | `BGM_SWITCH` | id | FUN_0027d150(id): FUN_00276680(id) and the current id DAT_00464e58 = id [L: a BGM change without 4042's restart and volume]; a3: 44 calls in 23 scenes | L | - (a3: 44 in 23 scenes) |
| 4052 | `BGM_VOLUME_ZERO` | frames | FUN_0027dba0(0, -1, frames / dt): the BGM volume word set to 0 with the target kept at it, so it is silent at once [L: the volume words]; no script uses it | C | - |
| 4053 | `BGM_FADE_OUT` | frames | FUN_0027dba0(-1, 0, frames / dt): the BGM volume ramps from its current value to 0 [L]; a3: 4 calls in 3 scenes | C | - (a3: 4 in 3 scenes) |
| 4054 | `EVENT_LIGHTS` | index (below 24) | FUN_0022b770, the STAGE LIGHT loader (root-a4.md), on the light table of the event block's list +0x74 [index] when it is set: the scene's lights and fog parameters; a3: 172 calls in 25 scenes | C | - (a3: 172 in 25 scenes) |
| 4055 | `WIND_SCALE` | value(half) | WindRoot (0x42a7f0) +0x54 = clamp(value, 0, 128), the wind scale (model.md 5.6: 0.2 in the stage intro, 1 in the bout); a3: 2 calls in 2 scenes (0) | C | - (a3: 2 in 2 scenes) |
| 4056 | `CAPTION` | entry, frames, [y=355] | FUN_002907c8(entry, frames, 320, y): a text task (FUN_00290150) at (320, y) for `frames` with the text id of entry `entry` of a local list of 7 words that the function zeroes (memset) and never fills, in A10 as in B03: every entry asks text id 0 (bank 0 index 0, the first string of the language file's table 0: a button-assignment prompt in a2/0009) in the text language DAT_00419e3c [corrected 2026-11-21: the list is empty]; a3: 7 calls in 1 scene (0048, entries 0 .. 6) | C | - (a3: 7 in 1 scene) |
| 5005 | `EVENT_SHADOW_TASK` | x0, y0, z0, x1, y1, z1 (halves) | six arguments (case 0x138d): A10 FUN_002e6870 [B03 FUN_002e62b8] creates a task under the event objects' manager (the event block's +0xdc) with the manager's model slot +0x50, the start point (x0, y0, z0) and the heading atan2(x1 - x0, z1 - z0) (A10 FUN_002eb390); its init (A10 FUN_002eb3f0 [B03 FUN_002eae38], vtable 0x4bbc98) loads the model and gives it one shadow volume (FUN_001fc9e8 with the size (0.3, 2.6, 2.6, 3.0), `05-rendering-audio-ui.md` 3 "Shadows") [L: a moving scene object]; a3: 2 calls in 1 scene (0049: (0, 5, 0) to (0, 0, 0)), so never in the arcade [C code, 2026-11-27] | C | - (a3: 2 in 1 scene) |
| 5016 | `EVENT_OBJ_SHADOW` | object (below 8), x, y, z, ..., w (halves) | eight arguments (case 0x1398): A10 FUN_002ec410 [B03 FUN_002ebe58] adds one shadow volume (FUN_001fc9e8, flag 1) of the size (x, y, z, w) to event object `object` (the manager's +0x90 [object]); no script uses it [C code, 2026-11-27] | C | - |

### misc

| id | name | arguments | effect | tag | uses (packages) |
|---:|---|---|---|---|---:|
| 3 | `MARKER` | any s16 (0xdead, 0x1111, ...) | no effect; authoring tag left in the scripts | C | 921 (27) |
| 49 | `BREATH` | [duration(frames)] | the fighter exhales vapour on stages with the type-24 Breath effect: 0.4 s in a fighter script, duration x dt in an event script, unless out or in a no-breath state (`stage-geometry.md` 3.3 "Breath") | C | 216 (27) |
| 3001 | `SET_WEAPON_DRAWN` | flag | fighter+0x2338 = (flag != 0): the weapon drawn (FUN_001e1c20's weapon word; the weapon's model task WPNMDL FUN_001e1878 draws it while set); called by bands of bank-1 motions, each pack its own (0x1002 .. 0x1045, 0x1138 .. 0x1150), which no captured bout reaches (in 293,920 fighter-frames of 31 captures the weapon word is 0 under a drawn body only for Olcadan, FUN_001e1c20's rule) [corrected: not a control lock, docs/README.md register 2026-12-08]; ported (the viewer draws the weapon's meshes by it, `FighterRig.show_drawn`) | C | 513 (27) |
| 5023 | `RESET_BONE_SIZES` | [1\|2] | not an effect: puts the bone sizes +0x3c0 / +0x3c4 and the rest translations of the computer side's skeleton back to 1 (B03 FUN_001c4d38, undoing FUN_0025b820); only the motions 0x10e4 .. 0x10e6 of a3 scene 0x46 run it, which the arcade never plays; not ported [corrected: not a ring effect] | C | 81 (27) |
| 5024 | `STAT_MOVE_BIT` | - | the battle statistics' move bit of this frame, +0x46e0 \|= 0x4000 (B03 0x2e5a68): event bit 0x4000 of FUN_002fb6d0 (docs/06 section 12) | C | 324 (27) |

## 4. Query ids (`QUERY`, native 0/1; native 37 = id 8) (generated: `tools/mscript_commands.py --refresh` from its `QUERIES`; edit the text there)

`sc3_mscript_query` (0x18d130) takes `(fighter, argc, args)`; `args[0]` is the query id (decimal here; doc 07 section 6.3 uses hex), the result is the value pushed on the script stack
(booleans are 0/1). 113 ids occur in the scripts (usage counts below, all fighters). **Input queries** (0, 2, 5, 6, 32, 36, 37, 43, 44, 132, 145, 147) recognise the move inputs against the
320-entry history of doc 07 section 7; **flag/value queries** (11, 12, 28, 29, 34, 35, 95..103) read the status flag array `fighter+0x2370+i` and value array `+0x2574+2*i`
(`+0x23c6` = previous-frame copy, `+0x2472` = per-frame delta: 1 set, 0xff cleared); **time queries** (8, 26) give frame windows. Ids >= 1000 select other families (effects 1000, AI parameters 2000-2005, the event clock and scene 4001 .. 4008).

### input

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 0 | 0x0 | `TAP_COUNT_RAW_DIR` | pattern, taps, [window=10] | screen-relative direction (fighter+0x22f0, history +0x2a9c) matches `pattern` now and again `taps-1` times after neutral gaps within `window` frames (double-tap = 2) | C | 126 |
| 1 | 0x1 | `RAW_NIBBLE_ANY` | mask | (fighter+0x22f8 & mask) != 0: raw direction nibble held (bit0 fwd, bit1 back, bit2 down, bit3 up) | C | 62 |
| 2 | 0x2 | `TAP_COUNT_3D_DIR` | pattern, taps, [window=10] | same as 0 on the facing-relative 3D direction (+0x2304, history +0x2a98) | C | 1231 |
| 3 | 0x3 | `DIR16_ANY` | mask | (fighter+0x230c & mask) != 0 | C | 491 |
| 5 | 0x5 | `TAP_COUNT_BUTTONS` | pattern, taps, [window=10] | buttons held (+0x22e8, history +0x2a94) match `pattern` (0x8000 none, 0x8001 any, 0x8002 always, bits: (p>>8)&0xf all, p&0xf any) taps times | C | 17573 |
| 6 | 0x6 | `BUTTONS_PRESSED_WITHIN` | pattern, frames | OR of the pressed-edge bits (+0x22ec, history +0x2a96) over the last `frames` entries tested against `pattern` | C | 20708 |
| 32 | 0x20 | `BUTTONS_HELD_FOR` | pattern, frames | buttons held (+0x22e8) match `pattern` for `frames` consecutive frames | C | 214 |
| 36 | 0x24 | `PATTERN_ALL_HELD` | p1, p2, ... | all patterns hold on the held state: 0x1000\|d 3D dir (+0x2304), 0x2000\|d raw dir (+0x22f0), 0x3000\|m dir16 mask (+0x230c), 0x4000\|m raw nibble (+0x22f8); digit 5 any, 10 non-zero, 0 neutral | C | 70193 |
| 37 | 0x25 | `PATTERN_ALL_PRESSED` | p1, p2, ... | same on the pressed-edge fields (+0x22fc, +0x2310, +0x2314, +0x2300) | C | 118 |
| 38 | 0x26 | `RAW_DIR_PRESSED_IS` | d | pressed raw direction (+0x22fc) == d | C | 7 |
| 40 | 0x28 | `DIR_PRESSED_IS` | d | pressed 3D direction (+0x2310) == d | C | 349 |
| 43 | 0x2b | `COMMAND_STRICT` | command id | sc3_input_command_match(self, cmd, 1) (0x1d8578), strict window | C | 2555 |
| 44 | 0x2c | `COMMAND_RELAXED` | command id | sc3_input_command_match(self, cmd, 0) | C | 6994 |
| 45 | 0x2d | `GUARD_INPUT` | mode 0..2 | mode 0: flag 1 = guard held; mode 1: neutral-guard rule with flag 0x36; mode 2: 0x1e65f0; sets +0x3a9c bit | L | 12581 |
| 132 | 0x84 | `COMMAND_MODE2` | command id | sc3_input_command_match(self, cmd, 2) | C | 2 |
| 145 | 0x91 | `OPP_PATTERN_ALL_PRESSED` | p1, ... | query 37 on the opponent | C | 1 |
| 147 | 0x93 | `OPP_BUTTONS_PRESSED_WITHIN` | pattern, frames | query 6 on the opponent | C | 1 |

### time

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 8 | 0x8 | `FRAME_AT / FRAME_IN` | t \| t0, t1 | motion frame equals time-expression t (argc 2) or lies in [t0, t1] (argc 3, 0x7fff = open); tolerant of frames skipped by speed > 1 (0x1b6c10). Native 37 is the shorthand | C | 470771 |

### state

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 17 | 0x11 | `FIGHTER_ID_IS` | id | fighter id (fighter+0x2320, the id given to the spawn function) == id | C | 5867 |
| 23 | 0x17 | `SUBSTATE_IS` | v | (fighter+0x232e & 7) == v (v = 8 / 16 / 24 never match, see 04 2.2.1) | C | 1504 |
| 24 | 0x18 | `SLOT_IS` | slot | player slot (+0x22c0) == slot | C | 49 |
| 60 | 0x3c | `OPP_FIGHTER_ID_IS` | id | opponent fighter id == id | C | 2397 |
| 72 | 0x48 | `FIGHTER_CLASS_IS` | v | class of the opponent character id (two groups; inverted when opp flag +0x239c) == v | H | 2 |
| 107 | 0x6b | `RESOURCE_ID_IS` | id | resource fighter id (+0x2322, after the 0x26-0x2a base-id mapping) == id | C | 25157 |
| 117 | 0x75 | `WEAPON_IS` | v | weapon id (+0x235a, spawn parameter 5) == v | C | 216 |
| 133 | 0x85 | `CLASS_IS` | v | the class byte +7 of the fighter's info record (+0x234c, `04` 2.3; FUN_001b1bf8 = B03 0x1b1c38: lw / jr / lb 7) == v; every one of the scripts' uses asks 8 (a console-mode class), false for every arcade fighter (2, the bosses too) [corrected 2026-12-11: earlier "0x1b1bf8() == v (battle sub-phase)", L] | C | 488 |
| 134 | 0x86 | `OPP_CLASS_IS` | v | same for the opponent; no script uses it | C | - |
| 142 | 0x8e | `SECONDARY_STATE_IS` | id | fighter+0x232e == id: the costume and colour number k the fighter was loaded with (`04-content-tables.md` 2.2.1); 4 calls, all in script 0 of Lizardman's pack 0632, before command 4050 [C code + data; corrected 2026-12-25: "a stance/sub-state word; its role is unresolved"] | C | 4 |
| 2000 | 0x7d0 | `WALL_CLASS_IS` | v | surface class (word +0xc >> 3) of the wall polygon the stage push touched last (DAT_004269a8[slot], 0x1bfc38) == v | C | 234 |
| 2001 | 0x7d1 | `WALL_ANGLE_IN` | lo, hi | lo <= the move's bearing against that wall's normal (degrees - 180, DAT_00426978[slot], 0x1bfc90) <= hi | C | 198 |
| 2002 | 0x7d2 | `POINT_ON_GROUND` | point id | FUN_00283540 [corrected 2026-10-31: not "sound playing"]: the fighter's point `id` (0..0x1f a matrix slot, 0x20..0x2c a body probe, 0x2d..0x31 the extents, 0x10c the middle of slots 21 / 17, 0x103 / 0x104 a weapon tip) is over ground: the surface class under it (any polygon, FUN_001c28d8 mode 2) is not 12 (ring-out), and always without a stage table; ported (`StagePush.point_on_ground`) | C | 537 |
| 2003 | 0x7d3 | `WALL_TURN_IN` | lo, hi | lo <= the wall normal's bearing off the facing (degrees, DAT_00426988[slot], 0x1bfce8) <= hi | C | 459 |
| 2004 | 0x7d4 | `WALL_CRACKED` | - | a breakable wall cracked under the fighter (the crack frame DAT_004269f8[slot] != 0, 0x1bfd10) | C | 108 |
| 2005 | 0x7d5 | `WALL_KIND` | - | that wall polygon's kind (word +0xc & 7): 1 -> 2, 5 -> 1, else 0 (0x1bfd30) | C | 220 |
| 3006 | 0xbbe | `FIGHTER_CLASS_IS_SELF` | v | same as 72 for this fighter | H | 108 |
| 4006 | 0xfa6 | `FIGHTER_ID_IN_LIST` | [id1, id2...] | fighter id in the list (no arg: returns the id) | C | 10665 |
| 4009 | 0xfa9 | `OPP_FIGHTER_ID_IN_LIST` | [id1, id2...] | same for the opponent | C | 1269 |

### flags

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 11 | 0xb | `FLAG_SET` | index | self.flag[index] (fighter+0x2370+index) | C | 17915 |
| 12 | 0xc | `FLAG_CLEAR` | index | !self.flag[index] | C | 17010 |
| 28 | 0x1c | `OPP_FLAG_SET` | index | opp.flag[index] | C | 4843 |
| 29 | 0x1d | `OPP_FLAG_CLEAR` | index | !opp.flag[index] | C | 1630 |
| 34 | 0x22 | `VALUE_IS` | index, v | self.value[index] (u16 at +0x2574+2*index) == v | C | 16805 |
| 35 | 0x23 | `OPP_VALUE_IS` | index, v | opp.value[index] == v | C | 2356 |
| 81 | 0x51 | `FLAG_2396` | - | byte +0x2396 | C | 40 |
| 95 | 0x5f | `PREV_FLAG_SET` | index | previous-frame copy flag (+0x23c6+index) | C | 257 |
| 97 | 0x61 | `OPP_PREV_FLAG_SET` | index | same for the opponent | C | 11 |
| 98 | 0x62 | `OPP_PREV_FLAG_CLEAR` | index | opp previous flag == 0 | C | 57 |
| 102 | 0x66 | `FLAG_RISING` | index | flag delta (+0x2472+index) == 1: set this frame | C | 324 |
| 103 | 0x67 | `FLAG_FALLING` | index | flag delta == -1: cleared this frame | C | 491 |

### combat

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 26 | 0x1a | `STUN_WINDOW` | [a, [b]] | stun clock test: 0 args stun > 0; 1 arg a in [stun, previous stun) or a == 0x7fff; 2 args a <= stun <= b | C | 2268 |
| 42 | 0x2a | `HIT_SIDE_TEST` | v | tests the hit side class (+0x3b4c) of the contact | H | 5099 |
| 48 | 0x30 | `OPP_ATTACK_KIND_IS` | kind | the opponent's current attack record +0x34 == kind (uses +0x3b58 while comboed) | C | 3025 |
| 49 | 0x31 | `ATTACK_KIND_IS` | kind | own current attack record +0x34 == kind | C | 1890 |
| 51 | 0x33 | `ATTACK_FLAGS_AND` | mask | own attack record +0x32 & mask | C | 3029 |
| 53 | 0x35 | `OPP_HIT_CLASS_IS` | [c1, c2...] | opponent hit-strength class (+0x3a68) in the list, or >= 2 without arguments | C | 68 |
| 73 | 0x49 | `CONTACT_VALUE_3B8A` | [v] | recorded contact value +0x3b8a: no arg = >= 0 flag, with arg == v (guard-impact timing data) | L | 864 |
| 74 | 0x4a | `CONTACT_VALUE_3B8C` | [v] | same for +0x3b8c | L | 888 |
| 75 | 0x4b | `CONTACT_VALUE_3A40` | [v] | same for +0x3a40, the opponent's +0x3b8a while this fighter attacks (`06-combat-logic.md` 12.1 "The feet task") | L | 1108 |
| 76 | 0x4c | `CONTACT_VALUE_3A42` | [v] | same for +0x3a42, the opponent's +0x3b8c then | L | 1216 |
| 78 | 0x4e | `CONTACT_DELTA` | [v] | +0x3a42 - +0x3b8a (> 0 or == v) | L | 270 |
| 3002 | 0xbba | `CONTACT_VALUE_3A44` | [v] | recorded contact value +0x3a44, the opponent's +0x3b8e then (query 0x4b) | L | 1 |
| 3003 | 0xbbb | `CONTACT_VALUE_3A46` | [v] | recorded contact value +0x3a46, the opponent's +0x3b90 then (query 0x4b) | L | 79 |
| 3005 | 0xbbd | `ATTACK_DAMAGE_AT_LEAST` | damage | damage of the attack that hit (record +0x3b50 +0x3a, else *(+0x3b54)) >= value [corrected: at least] | C | 3 |

### geometry

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 19 | 0x13 | `OPP_BEARING_IN_ARC` | from_deg, to_deg | bearing to the opponent (+0x3b34, turns) lies in the arc [from, to] with wrap-around | C | 7762 |
| 20 | 0x14 | `DISTANCE_IN` | min_mm, max_mm | distance to the opponent (+0x3b30) within [min, max]/1000 (0x7fff = open) | C | 2929 |
| 30 | 0x1e | `GROUND_DISTANCE_BELOW` | bone, [margin/1000] | false while rising (inertia Y + script Y > 0); true when the height of the bone over the floor (mode 0, FUN_001c28d8) is below -margin (0x1b6858; one height a bone and frame, +0x4018) | C | 5973 |
| 66 | 0x42 | `REL_BEARING_IN_ARC` | from, to | relative bearing +0x3b38 in arc (see 19) | C | 2042 |
| 68 | 0x44 | `BODY_X_TILT_IS` | v | fighter+0x43a8 == v: the quarter class 0..3 of the pitch of slot 2's x axis (FUN_001d95f0 in the 2ND task, hysteresis 3/16 / 1/16 turn) | C | 1863 |
| 69 | 0x45 | `BODY_Z_TILT_IS` | v | fighter+0x43aa == v: the quarter class 4..7 of the negated pitch of slot 2's z axis (FUN_001d95f0) | C | 3834 |
| 87 | 0x57 | `BONE_ON_GROUND` | bone | ground contact of a collision shape / bone (0x1c9770), false while rising | L | 21951 |
| 93 | 0x5d | `OPP_BEARING_FROM_OPP_IN_ARC` | from, to | bearing +0x3b34 of the opponent in the arc | C | 117 |

### anim

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 9 | 0x9 | `CLIP_ENDED` | - | channel word +0x24 (1 once the clip passed its end) | L | 62513 |
| 14 | 0xe | `CLIP_IS` | clip id | current clip id (channel +2) == id | L | 10686 |
| 16 | 0x10 | `MOTION_STARTING` | - | channel +0x26: 1 while the motion's start script runs (sc3_motion_start; the scripts run every frame) | C | 62569 |
| 18 | 0x12 | `OTHER_CHANNEL_ACTIVE` | - | the other motion channel is playing a motion | C | 14604 |
| 31 | 0x1f | `MOTION_RESTARTED` | - | channel +0x1e: the motion was started again while it ran | C | 701 |
| 46 | 0x2e | `CHANNEL_SPEED_SIGN` | v (0 / 1 / -1) | the running channel's speed +0x30 is 0 / > 0 / < 0 | C | 317 |
| 65 | 0x41 | `NEXT_MOTION_PENDING` | - | a next motion is queued on the channel (+0x64 / +0x52 != -1) | L | 4055 |
| 84 | 0x54 | `MOTION_ENDING` | - | channel +0x28: 1 while the ending motion's script runs (FUN_001b45d8) | C | 62571 |
| 143 | 0x8f | `NEXT_MOTION_QUEUED` | [mask] | channel(s) in mask have +0x52 != -1 (queued next motion) | C | 31 |

### round

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 25 | 0x19 | `ROUND_DECIDED` | - | a round result is set / the fighter is KO by life*scale < 0 | L | 298 |
| 58 | 0x3a | `MATCH_POINT` | - | both fighters one round from the match (rounds won +0x39c8 >= needed +0x39cc - 1, FUN_001a1dd8); 0 in scenes 6 / 8 [corrected: not a random] | C | 486 |
| 64 | 0x40 | `ALIVE` | - | life >= KO threshold | C | 413 |
| 111 | 0x6f | `LIFE_BELOW_OPP` | - | self life*scale < opponent life*scale | C | 2 |
| 123 | 0x7b | `LIFE_AT_LEAST` | percent | life >= percent * 240 / 100 | C | 140 |
| 124 | 0x7c | `ROUND_RESULT_IS` | group | round result code (+0x39d8) in group: 1 {1,2,10 win-type}, 3 {3, 0xb ring-out}, 4 {4, 0xc time up}, else exact | L | 14 |
| 126 | 0x7e | `CLOCK_ELAPSED_GE` | seconds | round clock elapsed >= seconds | L | 2 |

### scene

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 13 | 0xd | `SCENE_IS` | id | DAT_0041ad08 == id (event-scene / mode id) | C | 8 |
| 21 | 0x15 | `BATTLE_PHASE_IS` | phase | DAT_00419d28 == phase | C | 1996 |
| 22 | 0x16 | `IS_FOCUS_PLAYER` | - | player slot (+0x22c0) == DAT_00419d1a | L | 27 |
| 91 | 0x5b | `PAUSE_FLAG` | v | DAT_00419e40 != 0 (v != 0) / == 0 | L | 6974 |
| 92 | 0x5c | `GAME_SCENE_IS` | id | DAT_00419d1e == id (game mode scene, doc 03) | C | 271 |
| 115 | 0x73 | `STAGE_IS` | id | stage id (DAT_00419c8c) == id | C | 536 |
| 122 | 0x7a | `NTSC_IS` | [v=1] | DAT_00399558 == v (0 = 60 Hz / 1 = 50 Hz mode) | C | 750 |
| 4001 | 0xfa1 | `EVENT_TIME_WINDOW` | t, [t2] | FUN_002906f0 on the event clock (A10 0x41a890: +0 now, +4 the previous step, 1/300 s = 5 a frame): the step covers frame t, lo < 5t <= hi with lo / hi the two clocks in order; with t2 it overlaps t .. t2 (5t <= hi and lo < 5 t2); 0x7fff is an open bound; the block stays 0 in a bout, so only t = 0x7fff holds there; the a3 scripts' time gate (6438 calls in 90 scenes); ported (`MotionQuery._event_window`) [corrected: not an object query] | C | 12397 |
| 4002 | 0xfa2 | `EVENT_BYTE_0C` | [v] | the event block's byte +0xc (== v), the byte command 4013 sets | C | - |
| 4003 | 0xfa3 | `EVENT_TIME_WINDOW_B` | t, [t2] | the same window as 4001 | C | - |
| 4004 | 0xfa4 | `EVENT_SCENE_SLOT` | [v] | DAT_0041a6a0 (== v): the a3 scene slot the battle load plays instead of a stage when it is 0x40 or more (FUN_00199238); scene 8's init (FUN_001a7138) sets 0xffff outside modes 0xf / 0x13, which the arcade never stores | C | 2700 |
| 4005 | 0xfa5 | `EVENT_COUNTER` | - | DAT_0041a6a2, the word command 4024 sets [corrected 2026-11-21: named COUNTER_41A6A2, H] | C | 6156 |
| 4007 | 0xfa7 | `EVENT_TIME_FRAMES` | - | the event clock in frames: +0 / 5 truncated toward zero, as s16; a3: 50 calls in 2 scenes | C | - (a3: 50 in 2 scenes) |
| 4008 | 0xfa8 | `EVENT_BYTE_12` | - | the event block's byte +0x12 (argc 1 only, else 0), the byte command 4032 sets | C | - |

### rules

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 119 | 0x77 | `BATTLE_RULE` | id | battle rule `id` on the fighter's side (the word [side x 99 + id] of DAT_00465fd4 under the side's slot mask DAT_00465fd0, formats/stage-geometry.md 6; read only while DAT_0041a7f4 says a rule is set, else false) [corrected: not a training option] | C | 11988 |
| 120 | 0x78 | `OPP_BATTLE_RULE` | id | the same on the opponent's side | C | - |

### vfx

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 1000 | 0x3e8 | `CYCLE_A` | - | 0x213e60 (B03 0x213978): the fighter's cycle counter 1 .. n (n = 3 / 2 / 1 by the byte table B03 0x43f470, capped at 2 for class byte 3 or an id above 0x27 on a resource below it), stepped once per VSync count (the stamp is the query's) - not an effect slot's state; `MotionQuery._cycle` | C | 82 |
| 1001 | 0x3e9 | `CYCLE_B` | - | 0x213fb8 (B03 0x213ad0): the same with the table B03 0x43f4d0 (4 / 3 / 1) and 1 off the limit for class byte 3 | C | 82 |

### script

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 85 | 0x55 | `LAST_RESULT` | - | DAT_00423994 (result of the previous script op) | L | 785 |

### misc

| id | hex | name | arguments | meaning | tag | uses |
|---:|---:|---|---|---|---|---:|
| 27 | 0x1b | `LANGUAGE_SET` | - | the language word (A10 0x419d7c, B03 0x41977c, an s16) != 0; sc3_main_pre_init (A10 0x192360) stores 0 and nothing else writes it, so the arcade answers 0; a3: 18 calls in 10 scenes, each before a scene's fade-in (4007 over 60 / 120 frames): != 0 adds a 1-frame fade-in from the other colour and runs the scene's own 2 frames later, 0 runs it at once; ported (`MotionQuery.LANGUAGE`) | C | - (a3: 18 in 10 scenes) |
| 47 | 0x2f | `ROUND_STATE_GE3` | - | !( +0x5254 < 3 ) | H | 768 |
| 62 | 0x3e | `IS_HUMAN_PAD` | - | fighter+0x22c6 == 1 | L | 818 |
| 70 | 0x46 | `FLOAT_43BC_POSITIVE` | - | fighter+0x43bc > 0 | H | 1134 |
| 89 | 0x59 | `FEMALE_IS` | v | the female byte +6 of the fighter's info record (+0x234c, `04` 2.3) == v; the common motion 0 picks its VS pose 4 / 5 by it, 6 / 7 for 1 (`03` 2.3 "The load") [corrected 2026-12-10: earlier "byte 6 of the character package header", H] | C | 394 |
| 90 | 0x5a | `OPP_FEMALE_IS` | v | same for the opponent | C | 114 |
| 101 | 0x65 | `WORD_4270_IS` | v | fighter+0x4270 == v | H | 351 |
| 116 | 0x74 | `BYTE_23B6` | - | returns byte +0x23b6 | H | 108 |
| 121 | 0x79 | `ALWAYS_FALSE` | - | placeholder id: the handler returns 0 | C | 54 |
| 125 | 0x7d | `WORD_51E8_IS` | v | fighter+0x51e8 == v | H | 83 |
| 127 | 0x7f | `RANDOM_PERCENT` | percent | random(0..1) <= percent / 100 (0x154d68) | L | 35 |
| 128 | 0x80 | `FIGHTER_SIGN_1E140` | v | sign bit tests of the words at +0x1e140 (v 0 = >= 0, 1 = < 0) | H | 16 |
| 130 | 0x82 | `FIGHTER_SIGN_1E13C` | v | same for +0x1e13c | H | 8 |
| 135 | 0x87 | `WORD_2348_IS` | v | fighter+0x2348 == v | H | 351 |

## 5. Notes on the effect families

* **5000 / 6000 series** share one template: `a1` = **bone set** (`0x20d130` builds an iterator over a bit set of up to 0x58 bones from the table at `0x43f098`, `0x20d218` yields the
  next bone, `0x20d2c0` the count), then a colour code resolved by `0x2076b8` (`0xfe` = default; values 0..0xff index the table `PTR_DAT_0043a498`, negative = fixed colours at `0x439630`),
  an index of the ALPHA table B03 `0x439e50`, half-float sizes and speeds, and for some a sheet (FUN_0029d258). Each selected bone spawns one or more scheduler tasks
  (`0x128bb0`) whose vtable identifies the effect class. Every command of the two families that a motion pack of the arcade calls is
  specified below ("The effect commands 5000 .. 6015" with 6027; 6016 .. 6019, 6022, 6025 and 6026 here) [corrected: "the exact
  particle parameters are not specified"; `a3` is the ALPHA index, not a particle kind].
* **6016 `BONE_DUST`** [C code; the first update runs in the pass that makes the task, `sc3_task_run`, "The effect commands 5000 .. 6015"]: one task per bone of the set (vtable 0x4b59b8, update
  FUN_002a30d8; arguments scale `s` = 0.1, smoke life `L` = 60 frames, duration `D` = 1 frame by default). The bone set's numbers are
  **matrix-array slots** (fighter +0xb94 / +0xb98 = this / last frame's world matrices; slot b + 2 = body bone b, so 17 / 21 are the
  ankles `ashi_r` / `ashi_l`, set 96 = both; sets 0x58..0x72 come from the table 0x43f098, `remake/engine/fighter_fx.gd` SET_TABLE;
  bit 0x8000 = a point along the weapon, FUN_0020d368). Every frame while D > 0: p / q = the slot's position this / last frame put at
  `floor + s / 2` (FUN_0037f560 / FUN_0037f7c0; with no floor under one it takes the other's height, none under both = nothing,
  FUN_0037f4a0); `d = (q - p)^`, `dir = -0.75 x` the slot's x axis; the first frame makes one smoke at p with velocity `(d + dir) s`,
  later frames up to 10 along p -> q every `0.075 L s'` m (`s' = s (0.625 + 0.75 r)`) where there is a floor (FUN_0037fa20). The
  smoke (FUN_0029f158, at most 20 alive, DAT_00469638) takes the class of the floor polygon's surface (FUN_001bf720: polygon byte +0xc
  >> 3; 0 stone .. 11 sand, none -> wood) and is made only when the stage has that class's texture record (types 32..43,
  DAT_0046963c + 4 k, published by the record's task FUN_0037eb90): a world billboard (draw type 5, `(Cs - Cd) As + Cd`, a random
  texture of the record, random turn and mirror) of half size s that grows 0.025 s a frame, turns 0.001 (+ a spin 0 or -(0.5..1) x
  0.005), takes the stage wind x (1 - sin(life / L / 4 turn)) / 8, sinks (v.y -= 0.00025 down to -0.01), is damped x 0.9, stays over
  the floor and fades with alpha sin(life / L / 4 turn); its start velocity is horizontal, reversed, of length min(|v| / 2, s / 2).
  **A smoke's init and first update run in the pass that makes it** [C capture `commands_forced7.json`,
  `commands_forced9.json`, `commands_forced10.json`: of 189 smokes first seen beside a dust or ring task 158 have lost one frame of their
  life, 31 two (the read before was two updates back), none is whole] [corrected: the next frame, L], as those of the fighters' steps; the stage animals' dust
  (FUN_00169918) is made after the effects' pass and moves from the next frame on [C capture].
  On stage id 19 (0344) wood and metal floors take wet classes (`SmokWoWa` / `SmokMeWa`): life L / 4, length min(0.075, 0.75 |v|),
  shrinking size `s + 0.025 s (L + life / 2)`, no wind. The dispatcher (`sc3_cmd_exec` case 0x1780, B03) makes none for the
  resource id `+0x2320` 0x2a and, in scene 0x2d (`DAT_0041a708`, a console-only scene), none while the fighter's body is not drawn
  (its `+0x22d0` object's `+0x69` != 1) [C code, 2026-12-08]; neither reaches the arcade (0x2a is no id of its roster), and the port
  has neither. The scripts issue it at foot contacts (Mitsurugi: the step of his A / B
  attacks, landings): `docs/samples/remake/viewer_0008_stage0216_bone_fx_dust_on_off.png` (0.25 s / 0.5 s, on / off).
  The sound is the **last** argument, a5 of the full call (0 .. 0x10d, FUN_0027b4b0) [C code]; the port read the word after it, so the
  dust of 6016 made no sound until 2026-12-22.
* **6017 `BONE_DUST_AIR`** (case 0x1781; 109 calls, 29 different) [C code + capture]: 6016's task and update with other places (vtable
  B03 0x4b21f8, B03 addresses here): p / q = the slot's own position this / last frame (FUN_00379c70, FUN_00379e78), at any height, and the
  later smokes need no floor under them (0x37a080 answers 1).  The floor still decides at the task's two points (FUN_00379bb0): none
  under both = nothing, none under one = it takes the other's height.  The surface class is that of the floor below, the arguments and
  the sound are 6016's.  Equal to the game on `commands_forced7.json` and `commands_forced9.json` (places, speeds, the tasks' fields);
  `docs/samples/remake/fx_6017_6019_6025_dust.png` (6017 at the hand, 6019 at slot 14, a metre up, 6025 on the floor; with, without, difference x 4).
* **6026 `BONE_LINE_DUST`** (case 0x178a; 29 calls in the packs 0620 and 0635) [C code + capture]: a task for every pair of a bone of
  the sets a1 and a2 (B03: vtable 0x4b5368, update FUN_002a31b8).  Every frame while D > 0 it lays up to 10 smokes at rest from a2's bone to
  a1's, both at `floor + s / 2`, every `0.0375 L s'` m, `s'` as above, where there is a floor.  The packs have one call,
  `(6026, 23, 0x8017, 12902, 20352, 15360, 0)`: both sets name slot 23, the way between them is 0 and the loop makes **no smoke**
  (two tasks in `commands_forced7.json`, none made one), and its sound 0 is `SE_DUMMY`, 7 ms of samples below 75 of 32768.  So **6026 has no
  visible or audible effect in the arcade**.  The port runs it all the same (`FighterFx.LINE_FX`).
* **6018 `DUST_RING`, 6019 `DUST_RING_AIR`, 6022 / 6025 `IMPACT_FX`** [C code]: per bone of the set two ring tasks (vtable 0x4b5930, update FUN_002a3a18)
  that run one frame: at the bone's floor point (FUN_003800b0: y = floor + size / 2; surface class of the floor) `n` smokes (the
  6016 smoke above) of size `size (1.75 - k)` and life `L`, `k = 0.75 + 0.25 r`, along a circle: angle `r0 + i / n + (r - 0.5) / 8`
  turns, velocity `speed k` along it (FUN_00100ae0 sin / cos), which the smoke's init turns into a horizontal pull of length
  min(|v| / 2, size / 2) back across the point. 6018: size a2 (0.3), speed a3 (0.5; the inner ring at half),
  life a4 (60), n a5 (6; the inner ring n / 2), sound a6. **6019** (81 calls) is 6018 but for its rings' class: vtable B03 0x4b21c0,
  whose FUN_0037a088 [B03] gives the bone's own position where 6018's FUN_003800b0 [A10] puts it on the floor [C code + capture: the smokes of
  `commands_forced10.json` start at the bones] [corrected: "the same code"; the port laid 6019's rings on the floor]. 6022: size a2 / 100 only for 1..99 (100 = no dust), the rings' speeds
  0.375 / 0.625 x size, life 30, n 3 / 6; a3 / 100 > 0 also hits the breakable stage pieces: at the set's first bone (the current array
  as the case finds it: last frame's matrix, this frame's when a hit reaction ran the script after the poses, "The matrices" below; y 0)
  FUN_001c2ad0 finds the polygon and FUN_00170e38 posts a hit of power a3 / 100 on the group code `surface + 32 x
  word` (`stage-geometry.md` 6; ported: `FighterFx.breaks` -> `StageAnim.break_group`), a4 a sound (0 .. 0x10c), a5 / 1000 a camera shake (0x227ae0, up,
  with command 16's own decay 0.65; only with all five arguments and a5 > 0; `05-rendering-audio-ui.md` 3.2 "The shake"; ported, `CameraShake`) and a pad rumble (0x1e93d8, in B03 the empty FUN_001e8ef0). **6025** (case 0x1789, 257 calls)
  is 6022's code without the test of the resource id `+0x2320` 0x2a, which no arcade fighter has, and with the sound id 0x10d
  allowed too [C code]. **Bit 0x8000 sets** (FUN_0020d368): the low byte names one bone; weapon bones 23..31 are read through the fighter's row
  of table 0x43fd38 (a slot, mostly the bone itself; resource ids 7 / 17 / 27 / 35 / 36 / 38 / 39 / 70 differ); the point along the
  weapon the function also computes is overwritten by the slot's origin in these callers [C code].
  Mitsurugi's landing 0x1018: `docs/samples/remake/viewer_0008_stage0216_dust_ring_0x1018_0_2s_0_35s_0_6s_off.png`.
* **1000 / 1024 `WEAPON_TRAIL`, 1004 `STOP_TRAIL`** [C code; L where marked; ported, `remake/engine/weapon_trail.gd`]: the weapon
  trails. The only effect commands of Mitsurugi's A / B attacks without a hit (viewer probe over A, B, 6A, 6B, 2A, 2B, 4A, 4B, 8A,
  8B, A+B, K) are `(1000, 0)` at the swing's start, `(1004, 0)` at its end (2B: `(1024, 0)`) and the 6016 dust; 1006 / 1010 / 1014 /
  1020 sit in the hit reactions (bank 2), throws and specials.
  * Arguments (executor case 1000, 0x176378; 1024 the same with flags bit 0): a1 slot 0..26, a2 time (0x7fff = to the motion's end,
    running channel `+0x10 - +8`; bit 0x8000 = frozen: flags 8, to the attack's end `+0x3b5c -> +0x38` + 1 (slots 0x14 / 0x17: + 2),
    fade -1/24), a3 points (< 0: 10, at most 14), a4 mode (-1 / 0 -> 1), a5 hue (0xff = the fighter's, table 0x439ae0 in
    sextants; < 0xc0 = a5 / 32; 0xc0 / 0xc1 = white), a6 half scale (multiplies only the vertex alpha; 0 when given as 0), a7 palette
    (0x400 = the fighter's, table 0x439ea0; above 0x16 -> 0xd; FUN_002077f8), a8 ALPHA entry (the u64 at 0x43a450 + 8 a8, B03 0x439e50;
    fighters 0x26 / 0x27 with mode 0 take 5; no script passes a8, so 0 and 5 are the entries reached [C data: none of the 9495
    commands 1000 / 1024 of the KH11 packages has 9 arguments]). FUN_00217de0: slot 1 needs table 0x43a260[resource] >= 2; mode -1 / 0 is 2 for slots 0x14 / 0x17 (flags
    4) and resource 0x23; mode >= 8 hands the command to the sprite system (FUN_002139e8, below); jump table 0x4cf2e0: 1 / 6 / 7 ->
    FUN_00218100 with kinds 0 / 3 (half scale, white) / 2, 2 / 3 -> FUN_00217560 (kind 1 with a second draw task 0x2178d0: the ribbon, below),
    4 / 5 hang.
  * Tasks: per slot a sampler (FUN_00218c50, fighter +0x3c24 + 12 slot; update FUN_00218f00, first run FUN_00218ec8 with last
    frame's matrices +0xb98) records every frame into rings of 16 (+0x94, newest at +0x92 going down) the tip and the base: the two
    vectors at 0x440100 + 0x20 x 0x442780[0x442998[res][x]] through the world matrix of matrix-array slot m, (x, m) =
    0x43fd38[res][slot] (FUN_0020a378 / FUN_0020a698; Mitsurugi slot 0: m = 23 `buki_1`, tip (0.95, 0, 0.072), base (0.079, 0,
    -0.037)); slots >= 9 and resources 0xb / 0x4b use other samplers: those of the slots 10 .. 26 (FUN_00218768 [B03]: the matrix slot of
    0x442edc [B03] and the vector pair of 0x442b48 [B03], resource-independent; 0x19 / 0x1a are the eyes, matrix slots 64 / 72)
    are ported [C code, 2026-11-24]; the two-matrix samplers too [C code, 2026-11-27]: FUN_0020a2f8 [B03] takes a tip slot, a
    base slot and their vectors (a missing vector reads the slot's origin: FUN_0020a370 / 0x20a438 / 0x20a5f8 / 0x20a7b8).
    Resources 0xb / 0x4b (Ivy, Aurelia) sample every slot below 10 as tip = slot 0x1f x the row's tip, base = slot 0x1d x its
    base (slot 9 on the row of x = 0, slot 0's: 81, tip (0.2, 0, 0), base (-0.2, 0, 0)).  Slot 9 of the other resources asks
    FUN_001cc0e8 (fighter +0xbc0: the CHAR chains with flagged springs, `+0x4a` > 0) for the first spring whose flags `+0x3e`
    hold 2 (tip) and 1 (base) and passes their `+0x10`, the bone's index byte (FUN_001cf9a8 [B03] copies record +0x3e), as the
    matrix slots: the array holds the bone of index k at slot k + 2, so the sampler follows the origins of the bones two indices
    lower; only Lizardman's models flag both (SHIPPO10 2 / SHIPPO01 1: slots 137 / 90 in model 0080 = SHIPPO08 and the thigh
    helper `comaneci_l`), and only his pack 631 starts slot 9 (3 calls); without both springs no sampler is made and the
    command does nothing.  The sprite system's weapon bones (FUN_0020ce80 [B03]) read the table without these cases.
    **Checked against the game** [C capture, 2026-11-27]: `tools/trail_capture.py` on eight attract bouts forced to Ivy vs
    Lizardman (`trail_attract1.json`, 720 s) reads every sampler task (FUN_00218768's 0x380 bytes in the effect task list: matrix
    slots +0x60 / +0x64, vector pointers +0x68 / +0x6c, record function +0x80, ring head +0x92, rings +0x94) and its slots'
    matrices in the three matrix arrays (fighter + 0x54d0 + 0x4000 i); `tests/test_trail_capture.gd` (`SC3_TRAIL_CAPTURE`) builds
    the port's sampler of each resource and slot seen (Ivy 11/0 and 11/20, Lizardman 14/0, 14/1, 14/20 and 14/23): its slots and
    vectors are the game's, and its record of the captured matrices gives every new ring entry (9106, to 2e-4): Ivy's two
    matrices (FUN_0020a7b8) and the single matrix (FUN_0020a1b0).  A record reads the array of +0xb90 (7754) or, polled after the
    next frame's switch of +0xb90 and before its samplers, the one before (1352), never the next (a record that two arrays with
    equal matrices give counts as the first of these; corrected 2026-11-27: earlier 7750 / 1356, the test took the arrays in
    index order).  A new task's run state +0xe is
    2 until its first run, its ring head 0 and its rings the records of the pool record's last task (they are not cleared); the
    first run records twice, last frame's array then this frame's (78 first runs equal).  The third ring +0x200 (FUN_0020a1b0: the
    matrix's row 1; FUN_0020a7b8: the two origins' midpoint) is written and never read: both calls of the curve builder
    FUN_00218b38 (B03 0x216b28, 0x216c50) pass t0 = 0 [C disassembly], so the port keeps none.  Slot 9 did not run in these
    bouts (the AI started none of the motions below); its matrix slots are FUN_001cc0e8's on the live fighter: 137 / 90 for
    Lizardman (variant 0), none for Ivy, as the port's `bone_springs` of their body glb files (`trail_attract2.json`, 200 s,
    which also has the fighters' `springs`: 2339 records and 15 first runs equal).  **Slot 9 runs in pack 631's motion 0x136**
    (commands 1000 / 1004 with slot 9; 0x145 and 0x153 too, which 0x144 and 0x152 always go on to): the attacks 0x10f / 0x110 /
    0x112 / 0x113, **the back-turned B and K** [C scripts, 2026-11-27; corrected: earlier "the ground attacks", L]: bank 3's
    subroutines 0x309a .. 0x309c, 0x30ac .. 0x30b1, 0x30ea and 0x31e5 start the twelve back-turned attacks 0x10e .. 0x119 while
    the opponent stands behind (query 19 on the bearing `+0x3b34`, or query 66 on the relative bearing `+0x3b38`: 90 .. 180 or
    180 .. 270 degrees; in 0x30ac also the flags 10 and 47 set and the other channel idle, query 18) on an A / B / K press (query 6
    with 1 / 2 / 4, the pairs 0x300 / 0x500 counting as A, 0x600 as B, 0xc00 as K): 0x10e / 0x10f / 0x110 on the 90 .. 180 side,
    0x111 / 0x112 / 0x113 on the 180 .. 270 side, six higher with down held (query 36, 0x4004: bit 2 of the raw nibble); 0x306c
    instead carries a running attack of the A / B / K group (its clip, query 14) over to the back-turned attack of its button once
    the relative bearing has turned into those arcs.  Those B / K attacks go on to 0x136 when the
    fighter id is 14 (query 17), B and K are held (query 5, 0x600) and the direction is neutral (query 36, 0x1000) [C scripts,
    2026-11-27].  `trail_attract3.json` (900 s, nine attract bouts forced to Ivy vs Lizardman, P2's pads scripted by
    `tools/pad_scenarios.json` `lizard_slot9`: B, then B+K held, over and over) caught it: 9 slot-9 samplers of resource 14,
    their slots 137 / 90 and vectors the port's, 222 records and a first run equal through the two-matrix recorder FUN_0020a7b8,
    beside 6744 records of the other slots [C capture, 2026-11-27; corrected: earlier "L for slot 9's records, its recorder seen
    only on Ivy's slots"].  `trail_attract4.json` (480 s, four bouts, 2026-12-22) gives 3943 records, 54
    of Lizardman's slot 9 among them, and 38 first runs, all equal (the tasks; the frame's edge rule is in the drawing, "The frame's edge" below).
    **Resource 0x4b (Aurelia) is not reachable in the arcade** [C data + code, 2026-11-27]: the trail resource `+0x2324` is the
    fighter id but for FUN_001d5fa8's three remaps (0x28 -> 0x54, 0x29 -> 0x46, 0x2a -> 0x17: none gives 0x4b), and the id 0x4b,
    a console "Chronicles" fighter (`04` 2.2), is in none of the arcade's sources: the select's grid, Olcadan's random pick (ids
    below 49), the attract's rotation table 0x4c2680, the Standard courses 0x482210, the Legend courses 0x4829e0 and their 47
    groups 0x482768 (a scan of the B03 image: roster ids, Amy 0x30 and the bosses 0x13 / 0x25 .. 0x27 only), the Legend table
    (filled from the roster at run time) and the boss bouts.  So of the two-matrix resources only Ivy's runs; the port takes 0x4b
    down the same code (`WeaponTrail.TWO_MATRIX_RESOURCES`), checked through Ivy's slots: every slot below 10 of the resource
    samples the matrix slots 0x1f / 0x1d through the same recorder FUN_0020a7b8, only its row's vectors differ, so slot 0's
    records (the captures above) check the path.
    The master (FUN_00216368, fighter +0x3c28 + 12
    slot, update FUN_00216e58) is reused by a later command on the slot (FUN_00216b68: time, scale, alpha 1, fade -1/14, points,
    flags, colours; its point count n goes on). A frame: n moves one toward the points while time > 0, else drops by 2; with
    n >= 3 the geometry is rebuilt; time -= tick (not with flags 0x10); once time <= 0 the slot is free and alpha += fade until n < 1
    or alpha <= 0 ends the task; a frozen trail keeps its geometry. 1004 (FUN_002164f0 / FUN_00216498 for all) frees the slot, time
    0, fade -1/14. New tasks run in the command's frame [C capture, 2026-12-24: `trail_attract4.json` lists a sampler that has not run (task state 2) for 4.5 ms in the median, polled every 4 ms, then with its two first records; corrected: "from the frame after the command", L].
  * Geometry: rim A = the uniform cubic B-spline (weights FUN_00215c00 at 0x528c00, 9 points a segment, 10 on the last) of the
    tips `[h, h, h+1 .. h+n-1, h+n-1]` plus the last control point (FUN_00219020 / FUN_00215cc0); centre B = the same of
    `lerp(tip, base, 1 - (k / (n + 1))^3)` (FUN_002190e0), so the band covers the blade at the head and narrows onto the tip path at
    the tail. Flags bit 0 (1024): natural cubic splines through the n points (FUN_00215e68 tridiagonal solve, FUN_002160f0, 7 points
    a segment and the last) [C code; C state: a frozen trail of 10 points in `s0250_300`, both edges within 0.7e-6 m]. FUN_00218558 writes a triangle strip of pairs (B, UV (0.5, 0.5), colour c1 -> c3) and (A, UV
    `((sin 2 pi s + 1) / 2, (1 - cos 2 pi s) / 2)`, colour c0 -> c2), s = A's arc length 0..1 (FUN_00216d70): the circular
    sprites, whose notch is at the top, wrap around the trail. c0..c3 (head rim, head centre, tail rim, tail centre) = HSV
    (FUN_0011b098: hue in sextants, saturation toward white, value) of the kind's table (FUN_00217380 at 0x528e40: kind 0
    (0, .8, .8, 1), (0, .7, .7, .9), (0, .5, .5, .4), (0, .2, 0, 0)) with the hue code's hue; alpha x scale x the fade.
  * Ribbon (modes 2 / 3: kind 1 with its own draw task, B03 FUN_00217078 / FUN_002173e8 / FUN_00217548 / FUN_00218070) [C code,
    2026-11-24; ported, `WeaponTrail.ribbon_sides` / `strip`; corrected: "not ported"]: the tips' curve only (the master's
    update FUN_00216970 rebuilds it into the task's +0x4500), taken into view space, its arc length normalised (FUN_00216888);
    the half width ramps from 0 by w / k over the k leading points whose arc length is below 0.1, then down by w / (n - k - 1);
    each point's offset is the view-space segment direction turned a quarter turn about the view axis and normalised
    (FUN_00213d40: kept below 1e-7; the sprite system's quarter turn, below) times the width, averaged with the previous
    segment's; side A = p - e with the circle's UV of its arc length, side B = p + e with UV (0.5, 0.5); colours, alpha and
    texture as the band's (kind 1). The half width w (FUN_002178f8): mode 2 0.04 (0.02 on the eye slots 0x19 / 0x1a; 0.08 for
    resource 0x23 when its mode came from -1 / 0), mode 3 0.025 (0.005 on the eyes: the standing trails of 1032, section 5
    "1031 / 1032").
  * Texture: the EFFECT pool's texture set (DAT_0041b0cc = a2/0000, `root-a2.md`; [L] for the loader, which is not traced): kind ->
    0x442e88 + 16 kind = {sprite 14 / 14 / 15 / 17..24 (8 fire frames, no palette) / 16}; sprite id = trailer index, so a2/0000
    descriptor id - 1 (the 8 frames 17..24 are exactly its fire descriptors 16..23) [C]; the palette is added to TEX0.CBP (PSMT4,
    FUN_002065c0 / FUN_00119240): the 14 CLUTs of the pack run red, orange, yellow, .. cyan (6), .. grey (12), beige (13): Mitsurugi 0 red, Taki 6 cyan [C]. Draw type 9 (task
    flags 0x389), context 2, ALPHA_2 = the u64 at 0x43a450 + 8 entry (B03 0x439e50: `lui 0x44; ld -0x61b0 + 8 a8` in FUN_002161a0, the same load
    in FUN_00218100), written into the draw header +0: 0x48, 0x42, 0x89, 0x09, 0x49, 0x44, 0x01, 0x54, 0x2a for entries 0 .. 8;
    entry 0 = 0x48 = Cs As + Cd and entry 5 = 0x44 = (Cs - Cd) As + Cd, As = the texel's alpha x the vertex alpha [C code +
    states: every trail of the 30 strong-hit save states draws with 0x48, Night Terror's mode-0 bands with 0x44; corrected:
    "the u64 at 0x43a3d0 + 4 entry: 0x6c with FIX 0x6c, Cs x 108 / 128 + Cd" [L], read off Ghidra's decompilation, which
    showed the load as `+ entry * 4 + 0x80` on a UTF-16 string label]. FUN_00218558 puts alpha x scale x fade into the vertex
    alpha only (the colour stays), and FUN_00113388 takes colour and alpha x 128 capped at 255, so a trail dims as its alpha
    fades (a frozen one over its 24 or 48 frames) and scale a6 (0.1 .. 100 in the scripts) changes its brightness; the
    texels are opaque (0x80) [L]. Not ported: the hit colours (flags 2: fighter +0x3b80 picks 0x442df8 / 0x442e28 /
    0x442e58 and starts FUN_002139e8 / FUN_002136e0 sprite trails, FUN_00216768; decoded under "Hit effects" below, in B03
    addresses).  Flags bit 4 (slots 0x14 / 0x17 at mode -1 / 0) only picks the sampler task's list (FUN_00218768 [B03]:
    FUN_00210330's first argument 2 x side + 4 + bit, so the update order) [C code]. Mode >= 8 (FUN_00217de0,
    after the slot-1 gate) is FUN_002139e8 with kind mode - 8, scale 1, the bone set 0x442ed8[slot] (resource 0x1b: 0x442f48,
    0x23: 0x442fb8; resources 0xb / 0x4b turn set 23 into 31), time a2 & 0x7fff (0x7fff = to the motion's end) and colour a5
    (0xc1: the kind's) [C code; ported with the sprite system below].
    `docs/samples/remake/viewer_0008_stage0102_weapon_trail_b_a_0_15s_0_2s_0_25s_off.png` (B then A at 0.15 / 0.2 / 0.25 s and
    without effects).
* **Sprite system FUN_0020c588** (1006, 1020 / 1025 via FUN_002139e8, 1018, 1000 mode >= 8, the trails' hit colours) [C code
  for the default emitter, the streaks and the ribbons; L where marked; ported for 1020 / 1025 kinds 0..17, the trails' modes >= 8,
  1006, 1010 and 1018's ribbons, `remake/engine/fighter_sprites.gd`]: `(duration, alpha factor, class, count per bone, sprite descriptor (-1 = the class's),
  colour, extra parameters, ..., fighter, bone set, flags, p12, p13)`. Under the effect root (0x43f830 + 4 + 4 i) it starts three
  sibling tasks: the group (FUN_0020e718, flags 0x380, update FUN_0020e7d8) with the bone set's iterator (FUN_0020d130 / FUN_0020d218:
  a slot below 0x58, else the table 0x43f098, round robin), the particle array (FUN_0020d7a0: a pool of count x bones particles of
  0x1a0 bytes, newest first, FUN_0020d550; update FUN_0020d8d8, or FUN_0020dd90 with class flag 0x200000) and the class's emitter:
  classes 9 / 0x19 / 0x1a / 0x1b / 0x1c / 0x3a / 0x3b FUN_00208c50, 0x12 / 0x13 / 0x30 / 0x31 / 0x32 FUN_00207da0, 0x18 / 0x1d
  FUN_0020f648, 0x37 FUN_00208650, the others FUN_0020eef0 (draw FUN_0020f1e8, draw type 5 = the world billboards of
  `stage-geometry.md` 3.3, ALPHA 0x48 = Cs As + Cd; 0x44 for sprites 0x24 / 0x25). Class table 0x43e270, 62 entries of 0x50 bytes:
  +0x00 the spawn template (FUN_0020b308 / FUN_0020b200: offset r0 + r1 r, a random direction `(cube r - offset)^` from +0x10 /
  +0x20, speed +0x30 + +0x34 r), +0x04 the emission channel (copied to group +0x40, value and rate to +0xf0 by the init 0x20e7a0),
  +0x08 the rate, +0x10 / +0x1c / +0x20 / +0x2c the size callback (FUN_0020af00 -> 0x20b088: half size `a + c r`, depth scale
  `b + d r`), +0x30 / +0x34 the life scale `s = l0 + l1 r`, +0x38 the channel block, +0x3c the force block, +0x40 the sprite
  descriptor (0x43ddd0 + 16 i when the call's index >= 0), +0x48 the flags (or-ed with the call's) [corrected: +0x40 is not a
  colour table, and the second argument multiplies the colour's alpha (`colour +0xc *= p2`), not a size].
  * Group frame (FUN_0020e7d8): after an optional delay (+0x104), flags 1 spawn `(int) (rate x emission channel)` particles
    (FUN_0020e978); the emission channel steps (FUN_0020b388 with 1 / dt); flags 4 end it once `count` particles were made,
    flags 8 subtract 1 from the duration (+0xf8; 1020: a3 frames, < 0 the running channel's length - frame, <= 0 -> 1); at <= 0 the
    group ends and its particles live out.
  * Spawn (FUN_0020e978, n at least 1): `s` (flags 0x20: duration x 0.01), a pool particle (none free: the frame's spawning stops),
    its channels (FUN_00209438: 8 x (value, rate) = (block +0, block +4 / s), but a wrapping or bouncing channel 5 keeps its rate;
    flags 0x1000 add r to channel 4), the next bone of the set; flags 0x8040: the bone's vector pair (FUN_0020d368: weapon bones
    23..31 through the trail table 0x43fd38 / 0x442998 / 0x442780 / 0x440100, the tip and base of the trail, the others the pointer
    table 0x4433a0) through this and last frame's matrices (+0xb94 / +0xb98), each lerped from the first vector by `t = 0.1 + 0.4 r`
    (one r), the point `lerp(now, last, (i + 1/2) / n)`; flags 0x40000 take the floor height under it when lower (FUN_001c28d8),
    0x4000000 also the floor polygon's colour for the sprite (FUN_001bf528 / FUN_0020f1c0); unless flags 0x200, a point whose
    squared move since last frame (FUN_00103158, no square root) is below 0.2, i.e. that moved less than 0.447 m, ends the frame's
    spawning after this particle [corrected: not 0.2 m; checked in the disassembly at 0x20ed24]. With the array's target (+0x24,
    the 1010 point of set 0x5a) the point is the target's +0x50 (flags 0x8040 or a frozen target; a following target without
    them spawns at 0 and the sprite adds the point, FUN_0020f1e8). Then FUN_0020b308 (velocity and offset, flags 0x10: a quarter
    of them reversed; flags 0x80: velocity = group +0xe0), all 16 ring entries (+0x60) set to the point, and the size callback.
  * Particle frame (FUN_0020d8d8): the channels step (FUN_002094c8 -> FUN_0020b388: `x = v + rate dt` in [min, max] of block +0 /
    +8, clamped (rate 0), wrapped (block +0x80 bits) or bounced (+0x84 bits, rate negated)); channel 0 (the life: 100 at -1 / s,
    so `100 s` frames) <= 0 kills the particle; `p += (v + F) dt`, `v x= drag^dt` with `F = force x (0.6 + 0.4 r) + (0x439620 = 0)
    x block +0x14` and one r a frame for the whole array (FUN_002071e0 / FUN_002072a0); the positions go into a ring of 16 with the
    array's head (+0x14).
  * Sprite (FUN_0020f1e8 / FUN_0020f580; 0x50-byte records, `stage-geometry.md` 3.3): a new particle (+0x10 = 1) takes its half
    size (+0x30 / +0x34), depth scale (+0x38: the record's Z scale, `stage-geometry.md` 3.3 "The effects' depth", and the
    sort key; 1.2 on the hit glow's records of the twelve save states below, else 1.0), visibility and flips (descriptor +0xe: bit 0x8000
    = bits 1 / 2 at random, else the low bits) and a variant (`rand % +6` when +6 >= 2); every frame `cell = variant +0xa +
    (int) (variant +0xc x channel 5)`, scale x / y = channels 1 / 2, turn = channel 4, alpha = channel 6 (at most 1 with flags
    0x2000000) x the colour's alpha, the position the ring's head. Descriptor `{+0 UV table, +4 sprite id of the EFFECT set a2/0000,
    +6 variants, +8 palette (-1), +0xa first cell, +0xc cells, +0xe flags}`; the UV tables are grids (0x43ab20 8 x 8, 0x43a720 4 x 4,
    0x43a620 2 x 2, 0x43c820 8 x 4, 0x43a560 the whole texture) [C]. Flags bit 24 sorts the packets by depth: FUN_0020f0a0
    copies it to the draw record's +0xa, and FUN_00110d30 sends each sprite through the packet function 0x392490[+0xa & 3]
    (0 FUN_00113190 straight into the frame's chain, 1 FUN_0010d868 the ordering table, 2 / 3 FUN_0010dcc0 at a given
    bucket) with the key `+0x38 / w`; FUN_0010d868 drops a key outside 0 .. 12.5 and links the packet in front of bucket
    `min(key x 0.12, 1) x DAT_004e5334` (8168: one layer, `0x1fea / 1 - 2`, in all twelve save states [C state]), and
    FUN_0010e498 chains the buckets upward, so the farther sprites draw first and, within a bucket, the last sent first
    [C code; ported within a group: `FighterSprites.sort_order`].
  * Colour (FUN_002076b8 + FUN_0011aed0): code < 0xc0 = hue code / 32 sextants, 0xc0 / 0xc1 saturation 0, 0xff the fighter's hue
    (0x439ae0), with 0x43f5d0 = (h 0, s 0.78, v 1.5, a 2) (FUN_0020ca20), rgb clamped to 1, alpha to 2; negative codes take the
    fixed colours 0x439630 (FUN_00207328), codes above 0xff the table 0x438630 (not ported). Vertex colour 128 = 1 and alpha x 128
    clamped to 255 (vf26), so `alpha 2` is As ~ 2 on the opaque texels [L].
  * 1020 `(kind, count scale, time, -, bone set, [colour])` (case 0x3fc, 6 / 7 arguments): class 0x43f930[kind] (kinds 0..18: 39,
    40, 41, 42, 31, 32, 33, 34, 43, 35, 46, 45, 44, 57, 27, 28, 59, 47, 36), `max(4, (int) (0x43f980[kind] x scale))` particles a
    bone (48 for kinds 0..11, 24, 4, 16, 16, 4, 4, 4), alpha factor 0x43fa20[kind] (0.7 for kinds 8 / 9, 0.4 for 13 / 17; kind 17 0.5
    while fighter +0x232e == 0), colour 0x43f9d0[kind] for 0xc1 (8, 0xc0, 4, 0xc1, ...). 1025 (case 0x401): kind a1, scale a2, the
    set a4, time a5, colour a6, flags 0x40000 (kinds 8 / 9: 0x4040000). The ported classes (default emitter, flags within 0x1, 0x4,
    0x8, 0x10, 0x20, 0x40, 0x200, 0x1000, 0x40000, 0x1000000, 0x2000000): 31..35 / 39..43 (flags 0x1001049; flames of sprite 26 = 8 x 8
    cells in 6 variant rows, sparkles of sprite 27, embers of sprite 36 (mixed, ALPHA 0x44); channel block 0x43d0a8: life, frame 0 -> 0.9999 over the
    life, or 0x43d130 with alpha 1 -> 0; force (0, 0.02, 0) x (0.6 .. 1) a frame, drag 0.978, no start velocity, offset 0.064 + 0.016 r;
    life scale 0.08 + 0.14 r = 8 .. 22 frames), 45 / 46 / 47 (0x3001049: wisps of sprite 28 4 x 4, channel 5 wrapping every 28
    frames, alpha 4 -> 0 clamped to 1), 44 (0x1001249: sparkles moving out at 0.032 + 0.032 r, drag 0.8, emission 1 -> 0.4 in 3
    frames, no slow-point rule) and 57 (0x3001049, sprite 26, a 0.004 rise). Mitsurugi (package 0608) issues `1020 (0, 1.0, -1, 3,
    23)` at the start of 26 bank-0 specials (0x129, 0x12e, ..., 0x1eb) when value 19 is 4 or 5: rising flames on the outer half of
    the blade (10 .. 50 % from the tip) until the motion's end; kinds 4 / 6 / 10 / 11 / 12 / 14 in others.
    `docs/samples/remake/viewer_0008_stage0216_sprites_1020_motion0x129_v19_0_1s_0_2s_0_4s_off.png`: Mitsurugi's 0x129 started
    with value 19 = 4 (a scratch driver; the viewer has no option for the values) at 0.1 / 0.2 / 0.4 s and without effects.
  * **Streaks** (emitter FUN_00207da0 of classes 0x12 / 0x13 / 0x30 / 0x31 / 0x32; task flags 0x289 = draw type 9, init
    FUN_00207f80 / FUN_00208028, frame FUN_002080f8 / FUN_00208428) [C code; ported]: the particle supplies only its bone (+0x12),
    cell and alpha; its position, velocity and force are unused. A particle's first frame sets its variant and draws nothing; every
    later frame draws one quad over the bone's vector pair (FUN_0020d368) through this frame's matrix (+0xb94): P0 = M v0, P1 = M v1,
    half width `w` = the first vector's w (body slots: 0x4433a0 entry +0xc x 0x439720[fighter +0x2320], 0.6 .. 1.1, 0.95 for
    id 1, the viewer's Mitsurugi; weapon bones 23..31: the trail row's 0x44010c + 0x20 row, no fighter factor) x the emitter's scale
    (+0xfc) x 1.4 with its flags bit 0 (+0xf8). In the camera frame (0x398a08 +0x44c): `d = (P0 - P1)^ 0.4 w`, P1 -= d, P0 += d; when
    the screen part (x, y) of P0 - P1 is shorter than 2 w both ends take the middle's depth, P1 / P0 move down / up by w and the axis
    is (0, w, 0); `n = (axis x (0, 0, 1))^ w`; corners P1 - n, P1 + n, P0 - n, P0 + n with UV corners 0 .. 3 of the cell (the UV
    tables list a cell's corners as (u0, v0), (u1, v0), (u0, v1), (u1, v1)); vectors shorter than 1e-7 draw nothing (FUN_00214228).
    The record (FUN_00207f80): ALPHA 0x48 = Cs As + Cd, the sprite of the descriptor, +0x1d = 2: drawn through the projection
    (0x398a08 +0x454) only, since the corners are already in the camera frame; +0x1f = 8 and +0x28 = 0.5 (-0.5 with flags bit 0)
    draw it at the depth of w - 0.5 (w + 0.5) [C code: FUN_00113388 0x113828 .. 0x1138c8, `stage-geometry.md` 3.3 "The effects'
    depth"; corrected: "not decoded", H], a little in front of (behind) the bone vectors; ported (`GsDepth`). Vertex colour = the colour block, vertex alpha =
    channel 6 (at most 1 with class flags 0x2000000) x the colour's alpha (up to 2 on the opaque texels of sprites 33..35 [L]).
    Classes (flags 0x3001025: emit, counted, life = duration x 0.01, phase, sort, alpha clamp; rate 1, emission 1 -> one particle a
    frame, the next bone of the set each, `count x bones` in all; spawn template 0x43d8e0 = zeros, force 0x4393e0 = 0, drag 1):
    0x12 / 0x30 descriptor 0x43e070 (sprite 33: electric arcs, 4 x 4 cells), 0x13 / 0x31 0x43e080 (sprite 34: smoke), 0x32 0x43e090
    (sprite 35: faint smoke); channel blocks 0x43d5f8 (0x12 / 0x13: alpha 4 -> 0 over the life, clamped to 1, so full for 3/4 of
    it) and 0x43d680 (0x30 .. 0x32: alpha 1 -> 0); channel 5 wraps 0 -> 0.9999 at 1/28 a frame = 16 cells in 28 frames; channel 0
    gives `duration` frames of life. 0x31 comes from FUN_00210a50 (16 frames, alpha 0.8 / 0.4, colours 0x78 / 0x48 / 0x38), 0x32 also from FUN_00211a70 (2 frames,
    alpha 0.4, colour 2 / 0x70 / 0x48 / 0x88 by the Legend rank, set 0x67, flags 0x180000 and the emitter block {0, 1.5}: one
    streak a bone at 1.5 x width held for good, section "1031 / 1032" [corrected: "colour 0x88" alone]); no caller of 0x30 was
    found. The call flags 0x80000 hold the channels 0 (the life) and 6 of every particle (FUN_0020d3f0 [B03] passes the mask 0x41
    to FUN_00208fe0 [B03], which then skips them), so such particles never die; 0x100000 puts the group in the side's second
    effect group (2 side + 5) [C code, 2026-11-24; ported, `FighterSprites.F_ETERNAL` / `F_GROUP_B`].
  * **1006** (case 0x3ee, FUN_00213868) [C code; ported]: `(bone set, time, style, [colour], [flags], [width scale])` = one streak a
    bone of class 0x12 / 0x13 / 0x32 for style 0 / 1 / 2 (alpha factor 1 / 0.8 / 1; colour 0x80 blue / 0x40 green / 0xa0 magenta
    for 0xc1, which 3 arguments imply), `time` frames each; the executor passes `{a5, 1.0}` (5 arguments) or `{a5, half a6}` (6) as
    the emitter's flags / scale (FUN_00207da0 copies them to +0xf8 / +0xfc), none for fewer (0, 1). The scripts' 55,962 calls are
    mostly `(2 / 5 / 14, 30, 0, 0)` in the hit reactions (red arcs on the matrix slots 2 / 5 / 14) and `(92, 60, 0, 0xc1)` in
    Mitsurugi's specials with value 19 = 4 / 5 (blue arcs on both forearms, slots 8 / 12):
    `docs/samples/remake/viewer_0008_stage0216_streaks_1006_motion0x129_v19_0_1s_0_25s_0_5s_off.png` (0x129 at 0.1 / 0.25 / 0.5 s and
    without effects; the arcs straddle the forearms and the depth test hides their inner half; the depth path above pulls them 0.5 m forward).
  * **Ribbons** (emitter FUN_00208c50 of classes 9 / 0x19 .. 0x1c / 0x3a / 0x3b; task flags 0x89 = draw type 9, init
    FUN_00208e00 / FUN_00208e88, frame FUN_00208ef8) [C code; ported, `remake/engine/fighter_sprites.gd`]: every particle keeps a
    ring of its last 16 positions (+0x60, 16 bytes each, up to the velocity +0x160); the spawn sets all 16 to its point. A frame of
    the array (FUN_0020d8d8) first moves the shared head (+0x14) down by one (`new = (old - 1) & 15`; with flags 0x400000 a `new`
    of 0 is not stored: the head stays at 1 and flags 0x2000 are set, while ring[0] is still written from ring[1]) [corrected: not
    "stops at slot 0"], then per particle, after the channels: with flags 0x8000 `ring[new] = lerp(ring[old], P, channel 2)` with
    P = the target's point (+0x24 -> +0x50) or `lerp(M v1, M v0, channel 3)` of the particle's bone (FUN_0020d368, this frame's
    matrix); without it `ring[new] = ring[old] + (v + F) dt` (v = 0 with flags 0x2000) and `v x= drag`; afterwards flags 0x4000
    add `0.32 r - 0.16` to each axis of ring[OLD] (under 0x8000 otherwise flags 0x10000: `0.08 r - 0.04`), so the head is exact and
    the trail behind it jagged [C, checked in the disassembly at 0x20db28]. The channel blocks hold 8 x 16 bytes {bound 0, rate,
    bound 1, a lookup table for channels 5 / 6 (block +0x5c / +0x6c, null in every ported class)} plus the wrap / bounce masks.
    The draw (FUN_00208ef8, per particle after its first frame, which only picks the variant): FUN_00214c20 copies `[h, h, h + 1 ..
    h + 15, h + 15]` from the head h, FUN_00215cc0 runs the trails' uniform cubic B-spline over its 15 segments with the weight
    table 0x528c00[+0xa8] (FUN_00215c00: table k = k + 2 points from t = 0 to 1, a segment takes k + 1 of them, the last k + 2):
    +0xa8 = 0 (classes 9 / 0x19 / 0x1b / 0x3b: the 17 knots) or 2 (0x1a / 0x1c / 0x3a: 47 points). FUN_00214cb8 takes the points
    into the camera frame (0x398a08 +0x44c), turns each step `d = c[i + 1] - c[i]` a quarter turn about z (FUN_001013e8 (0.25):
    rows (cos, sin, 0) / (-sin, cos, 0), `(x, y, z) -> (-y, x, z)` in the engine's frame; z kept, so a step along the view widens
    along the view too), normalises it (FUN_00214228: not below 1e-7) and scales it by the half size +0x180 (size callback `a + c r`
    of the class); the sides `c - d` / `c + d` of the step's two points, an inner point the average of its two steps. FUN_00214ef0
    writes the - side's arc length 0 .. 1 into its w; FUN_00215788 writes the pairs (+ side, UV the cell's centre; - side, UV
    `(u0 + du (sin s + 1) / 2, v0 + dv (1 - cos s) / 2)` with s the arc length in turns), both with alpha `A (1 - i / n)` (pair
    i of n, the last A / n) [corrected: not "to 0"], A = channel 6 x the colour's alpha (no 0x2000000 clamp), and an ADC flag on
    the first pair; ALPHA 0x48 = Cs As + Cd, +0x1d = 2 (camera-frame vertices, drawn through the projection), +0x28 = 1. The
    descriptor 0x43dfe0 (classes 9, 0x19, 0x1b, 0x1c, 0x3a, 0x3b) is sprite 30 of a2/0000 with the whole texture (UV table
    0x43a560): the circular trail ring with a notch at the top, so the strip shows a thin bright filament between the + edge (the
    dark centre) and the - edge (the dark rim) that fades out at both ends; 0x43dfa0 (class 0x1a) names sprite id 0, which the pack
    has not (not drawn). Classes (0x43e270; force 0x439400 = (0, -0.15, 0) drag 0.985 unless noted):
    9 (0x100c009: emit, timed, jitter, follow, sort; rate 3, half 0.08 + 0.08 r, life 0.06 + 0.04 r = 6 .. 10 frames, spawn
    0x43d9e0: 2.56 .. 5.12 m along `(0.008 r - 0.004, r, 0.008 r - 0.004)^`, nearly straight up; channels 0x43d460: channel 2 and 3
    rise 0 -> 1 over the life, alpha 1), 0x19 (as 9, spawn 0x43dc60 in any direction, half 0.12 + 0.12 r, life 0.12 + 0.12 r),
    0x1a (as 0x19, half 0.02 + 0.02 r, life 0.24 + 0.24 r, table 2), 0x1b (spawn 0x43dca0: 0.16 .. 0.24 m in any direction,
    rate 2, half 0.12 + 0.12 r, life 0.08 + 0.32 r; channels 0x43d4e8: channel 2 = 1, so the head sits on the bone point that slides
    from v1 to v0 over the life), 0x1c (0x1018009: fine jitter, table 2, half 0.04 + 0.04 r), 0x3a (0x1008005: counted, no jitter,
    rate 8 with the falling emission 0x43ddb0, spawn 0x43dae0 with speed 0.2 + 0.1 r, force 0x4394e0 = (0, -0.1, 0) drag 0.95,
    channels 0x43d130, table 2) and 0x3b (0x1004049: on the bones, no follow: free particles of speed 0.048 + 0.096 r (spawn
    0x43d920) that sink 0.09 .. 0.15 m a frame with a jagged trail; half 0.06 + 0.06 r, life 8 .. 16 frames). 1020 kinds 14 / 15 /
    16 are classes 27 = 0x1b / 28 = 0x1c / 59 = 0x3b (`(14, 1.0, 385, 0, 12, 0x90)` in Mitsurugi's 0x1156 / 0x1159: magenta arcs
    round the forearm, `docs/samples/remake/viewer_0008_stage0102_ribbons_1020_kind14_motion0x1156_t10_t30_t60_off.png`, frames 10
    / 30 / 60 and without effects).
  * **1010** (case 0x3f2, 2 .. 6 arguments, FUN_0020fce0 (fighter, a1, a2 or 0, 0, 0)) [C code; ported]: a task (flags 0x380 =
    no drawing [L], under the effect root 0x43f830 + 0xc, update FUN_0020ff10) that holds a point (+0x50) and becomes the follow
    point DAT_0043f7f4 (cleared by FUN_0020fcd0 with the effect roots): a1 without bits 0xf000 = the slot FUN_0020d340 (a set
    above 0x57: the word +2 of its table entry, 0x58 .. 0x5a -> 0) through the sampler FUN_0020a378 without vectors (callback
    0x20a3f0: the matrix's translation), with them M v0 of FUN_0020d368; plus the offset +0x90 (0 here). a2 != 0 (+0xb4) updates it
    every frame (FUN_0020fe98), else it is taken once at the command (the matrices of the frame before the pose). FUN_0020fe70 /
    FUN_0020fe60 hand it to a particle array (refcount +0x60; the task ends at 0 once it is no longer the current point). The
    scripts' 34,894 calls are mostly `(89)` (slot 0, once), `(9, 1)` / `(9)` and `(14, 1)` / `(14)`.
  * **1018** (case 0x3fa, 1 / 2 arguments; all 1,792 calls have none) [C code; ribbons ported]: FUN_00212088 (1.0, fighter, 0, set,
    0) and FUN_0020c588 (8 frames, alpha 1, class 9, 8 a bone, descriptor -1, colour 0x80, extra 0, point 0, fighter, set; the
    stack arguments flags / p12 / p13 = 0) with the set a1 = 0x5a by default. Set 0x5a is one empty bone (table 0x43f098: count 1,
    no slot; the iterator gives -1) and makes the array's target the 1010 point (FUN_0020fe70); without a 1010 point the spawn
    reads the vector table at -1 (garbage; the remake starts nothing). So 1018 after `1010 (9)` (Mitsurugi's 0x129 in a later branch of
    its script) drops blue bolts onto slot 9's point: 3 a frame until the 8 are out, each from 2.56 .. 5.12 m above, its head
    closing in by channel 2 (0 -> 1 over 6 .. 10 frames), the trail jittered 0.16 m a frame:
    `docs/samples/remake/viewer_0008_stage0102_ribbons_1018_motion0x129_1010_9_at_t20_t25_t27_t29_off.png` (the pair `1010 (9)` +
    `1018` injected at frame 20 of 0x129 with value 19 = 4 (a scratch driver; the viewer's run of 0x129 does not reach that
    branch), frames 25 / 27 / 29 and without effects). FUN_00212088 also runs FUN_0020c140 (a point-based sibling of FUN_0020c588:
    no bone set, pool = count, colour = the fixed table 0x439630 entry or the class's +0x44 used as is, the second argument the
    size scale instead of an alpha factor; set 0x5a: the 1010 point as the target, else FUN_00215988's point of the set, and
    nothing when set 0x5a has no 1010 point) with class 0x43f870[0] = 23 [C code; ported]: one default-emitter particle
    (0x1001005: counted, random turn, sort; spawn 0x43da20 = 0.064 .. 0.08 m off, channels 0x43d1b8: scale 1 / 2 grow 0 -> 1 and
    alpha falls 1 -> 0.3 over 8 .. 10 frames, no force) of half size 2.56 + 0.32 r in the white of entry 0 (FUN_00207328 writes
    (1, 1, 1, 1) there at the start). Its descriptor 0x43e0d0 (sprite 31, the whole texture) carries flags 0x4000, which make
    FUN_0020f0a0 set the task flags to 0x396 (else 0x385; class 0x36: 0x388): draw type 22 = FUN_001167e0 (the renderer table
    0x392628[flags & 0x1f]), a world billboard of 9 vertices (two strips of 6 with ADC breaks) whose corners take UV corner 0, the
    edge midpoints corners 1 / 2 and the centre corner 3, so sprite 31 - a quarter of a lens flare with its hot spot in the
    (u1, v1) corner, 64 x 64, TW / TH 64, CLAMP - shows as the whole flare mirrored about the point [C code; the flips +0x4d
    permute the corner sets]. A frozen 1010 point (`1010 (9)`, as in 0x129) puts it there, a live one spawns it at 0 and the
    sprite adds the point every frame (FUN_0020f1e8): a rainbow halo round the hand,
    `docs/samples/remake/viewer_0008_stage0102_flash_1018_class23_motion0x129_1010_9_at_t20_t22_t24_t26_off.png` (frames 22 / 24
    / 26 and without effects) [corrected: "not ported, the quarter sheet would sit 2.56 m off the point"].
  * **Point source**: a FUN_0020c588 / FUN_0020c140 call with a point (p8) clears the call's flags 0x40 and gives the group the
    point source +0xb0 (FUN_002095b0: the point and a second one; with only the point the callback 0x2097e0 copies it), without
    a point and outside set 0x5a the default (0, 100, 0) of 0x43f5e0; classes without flags 0x8040 spawn there (FUN_0020e978)
    [C code; ported for a point].
  * **Quads** (emitter FUN_0020f648 of classes 0x18 / 0x1d (FUN_0020c588) and 5 (FUN_0020c140); task flags 0x89, init FUN_0020f7f0 /
    FUN_0020f878, frame FUN_0020f948) [C code; ported for 0x18 / 0x1d]: the ring kept like the ribbons; each particle after its
    first frame draws one quad (4 vertices, the first two with ADC) from ring[head + 3] (3 frames back) to ring[head]: in the
    camera frame d = quarter(head - old, half size +0x180) (FUN_0020fbc0, the same quarter turn as the ribbons), corners old - d,
    old + d, head - d, head + d with UV corners 0 .. 3 of the cell (the defaults (0, 0) .. (1, 1) without a UV table), alpha
    channel 6 x the colour's alpha on all four, ALPHA 0x48. Classes 0x18 (as 0x19 with life 0.12 + 0.08 r) and 0x1d (as 0x1c
    without the fine jitter, flags 0x100c009) use descriptor 0x43e0c0: sprite 29 through the UV table 0x43a5a0 (the left half: one
    of its two streaks, thin at the old end); they come only from the stun effect FUN_00210a50 (2026-10-19 [C code]: keyed by the fighter's stun level +0x259a
    (`09-hit-resolution-and-stun.md` 3.1: levels 1..3 from the charge motions' scripts (and the K.O. replay's restore), 4..6 after BEGIN_STUN [corrected: not the battle setup, not the restore alone]): a new level ends the old pieces; levels 1 / 2 / 3 (colours 0x78 / 0x48
    / 0x38, hues code / 32) start the 1010 follow point on slot 23, an effect light FUN_00204d48 (kind 2, linked by FUN_00144c98 into the
    light list 0x39bb70) [corrected: not a VU1 aura object], 16 sparks of class 0x18 and 3 of class 0x3d on set 9, then
    class-0x31 streaks along the sets 0x60, 0x5f, 0x5e, 0xe, 2, 0x5b, 0x5c (level 1 every 3 frames to frame 18; level 2 from
    0x5e every 8 to 32; level 3 0x60 / 0x5f at 2 and 10); levels 4 / 5 / 6 a single streak on the resource's set 0x43a350[id]
    (none for fighter 0x19), set 0x72 and the sprite trail of kind 10 on set 0x5d [corrected: "the 1020 kind 0x5d"]; details
    and the port in section 5 "Stun aura"), which the sprite system's root task runs for
    both players every frame (its update FUN_002103e0, below) [corrected: not "a callback"; not a hit spark], class 5 (0x1020005: life = time x 0.01, descriptor 0x43de50 = sprite 8) only from
    FUN_00212e60 (0x1dcae4 / 0x219664): none from the motion scripts.
  * **Bursts** (emitter FUN_00208650 of class 0x37 (FUN_0020c588) and 0x26 (FUN_0020c140); task flags 0x89, init FUN_00208810 /
    FUN_00208898, frame FUN_00208980) [C code; ported for 0x37]: at the init every pool slot gets 16 directions (FUN_00214488
    (0.4, 0.6): (1, 0, 0) turned by three random angles in turns (FUN_00101638), w = 0.4 + 0.6 r); every particle (also on its
    first frame) draws 16 triangles (FUN_00214fc0): M = scale (half size +0x184 x channel 2) x the rotation of its velocity read
    as three angles (FUN_00214688 with 0x43a520 = no turn, 0x43a530 = no offset, 0x43a550 = 1) at the ring's head; tip_k = dir_k
    M; d = quarter(head - tip_k, w_k x channel 2 x 0.2) in the camera frame; vertices head (UV the cell's centre), tip - d (the
    cell's circle at 0 turn) and tip + d (at 0.1 turn), alpha channel 6 x the colour's alpha, ALPHA 0x48. Class 0x37 (0x1003009:
    flags 0x2000, so the particle stays where it spawned and its velocity only turns the spikes; spawn 0x43da60: no offset, speed
    1 in a random direction; half 0.64 + 4.8 r, life 4 .. 36 frames, channels 0x43d708: channel 2 0 -> 1, alpha 1 -> 0, descriptor
    0x43df30 = sprite 7, a soft disc): golden starbursts up to 5.44 m. **1029** (case 0x405, any arguments: Mitsurugi's 0x102a
    has `(64)`) = FUN_00213c80: FUN_0020c588 (64 frames, alpha 1, class 0x37, 8, colour 8, point = slot 2's origin by FUN_00215988,
    set 0) and (64, 1, class 0x38, 64, colour 8, slot 14's origin) - class 0x38 is a default-emitter class (0x1001009, sprite 27 of
    descriptor 0x43e160, spawn 0x43dd20, force 0x4395e0 = (0, 0.015, 0) drag 0.978, life 32 .. 96 frames) - plus the **brightness
    ramp** FUN_00213b90 [B03 FUN_002136a8 / FUN_002136f0; C code, 2026-12-24]: a task of the side's effect group 2 side + 4 that waits 160
    frames, then writes the render context's `+0x410` (`root-a4.md` 4.1 "The brightness word") every frame, 1 (1 - x) + 0.2 x with x + 1/60
    a frame up to 1, and goes on until the group is killed (1019, 1031, a reset); the frame's end sets the word back to 1, so only
    the effects whose tasks run after it darken [C states: sprites of one frame at 1 beside others at the ramp's value, and with
    several ramps each at the last one's before it, `draw_records.brightness_words`], where the port (`FighterFx.brightness`)
    darkens all [port]; and DAT_0043f7e4 = 1
    (FUN_0020ffc0) [corrected: not "set life to 0 with fade"].  Every pack has one script with 1029, a bank-1 motion with the clip
    0x3002, which no script and no constant of the code starts [L: not reached in the arcade]:
    `docs/samples/remake/viewer_0008_stage0102_bursts_1029_motion0x129_at_t20_t24_t30_t45_t70.png` (injected at frame 20 of 0x129).
  * **FUN_0020dd90** (the array update of flags 0x200000, FUN_0020d7a0) [C code; not reached]: a staged particle (+0x19a): 0
    waits until its bone is DAT_0043f7e0 or DAT_0043f7e4 = 1, then leaves with a random velocity (template 0x43d920, cap
    DAT_0043f7f0 = (1 - FUN_001a7b38 (fighter)) x 192 counted by DAT_0043f7ec); 1 falls 0.07 a frame to y 0.2; 2 lies on the floor
    scattered +-7 m round the fighters' midpoint and creeps up 0.03 a frame; 3 flies back to its bone (lerp by channel 3) and dies,
    DAT_0043f7e4 = 0 when the last has. No class carries 0x200000 and no call site passes it (the stack flags of every FUN_0020c588
    / FUN_0020c140 / FUN_002139e8 call are 0, 0x40000, 0x4040000, 0x100000 or 0x180000 (FUN_00211a70's aura) [corrected: without the last]), so it does not run in A10 / B03 [L]; FUN_00212158
    (fighter id 0x13, DAT_0043f7e0 = -1, jump table 0x4cf150) has no reference in either build.
  * Not ported: the emitters' classes 5 / 0x26 (FUN_0020c140 only from other systems), kind 18 (class 36: flags 0x41, no time
    limit), the point source without a point (0, 100, 0), the fixed / table colours but entry 0, the floor
    colour, kind 17's +0x232e alpha and the
    sorted sprites' order across groups (the port orders each group's, `sort_order`; the order shows only on the mixing
    sprites 0x24 / 0x25, the others add); the bursts' 16 directions are drawn per particle (the game: per pool slot at the init). The axis
    order of FUN_00101638 is Rz Ry Rx [C, `model.md` 5.1]. A new group runs **in the frame that makes it**: array, group, sprites in this order [C capture, 2026-12-24;
    corrected: "the start on the next frame", L]: a group is read without a particle only between its making and its run (17 of the 95 aura groups; of 498 new arrays 80), a
    group that makes all its particles at once is gone at the first read, and a newborn particle's channels stand at their start. The quarter turn of the ribbons / quads / bursts is `(x, y) -> (-y, x)` in the engine's camera frame (x
    left, y up, z forward: the captured view matrices of `light_attract6.json` are rotations, det +1, with the fighters at +z
    and world up at +y) = `(x, y) -> (y, -x)` in Godot's [C capture + code; corrected: was L]. 1011..1015 (FUN_00204be8)
    keep one effect light per player (0x528a38, "Hit effects" below).
  * **Root task and timing** (FUN_00210170, flags 0x80, update FUN_002103e0) [C code]: every frame it copies the frame's dt
    DAT_00399570 (vsyncs of the frame x 1.0, x 1.1988 in PAL) to the sprite root +0x3c, sets the flags 0x400 (pause the subtree)
    while FUN_001997d8(0x419d54) holds, and runs FUN_00210a50 for the two hit queues of 0x41b310. Each player's roots (update
    0x2105c8) set the flags 0x800 (skip) unless the fighter's +0x22d0 object has +0x69 set. The channels step by `rate x dt`
    and the motion by `(v + F) dt` with `drag^dt`, while the ring's head moves by one an update.
  * **Capture** (`tools/sprite_capture.py`, `work/captures/sprite_attract1..3.json`, three attract bouts of 1,400 .. 1,800
    frames; `remake/tests/test_fighter_fx.gd`, SC3_SPRITE_CAPTURE) [C capture]: the array step FUN_0020d8d8 as ported matches the
    game in all 10,886 particle steps checked, with no failure. That covers the 8 channels, the head moving by one, flags
    0x8000 with the 1010 point (51 steps) and with a bone (1,526: `lerp(M v1, M v0, channel 3)` with the fighter's own
    resource row of 0x440100), the free motion `old + (v + F) dt` with one F = force x k per array (k in 0.6 .. 1), the
    jitter bounds of 0x4000 / 0x10000 and the drag. The classes it covers:
    - ported: 0x9, 0x12, 0x18, 0x19, 0x1b, 0x2d, 0x22, 0x30;
    - not ported, checked with their captured blocks: 0x2, 0x5, 0x6, 0xb, 0xd, 0x15, 0x25, 0x3d.

    The follow targets match as of the same frame (frame N+1 vs N: the 1010 point 51 / 0, the matrices 1,526 / 5), so the 1010
    point task and the pose run before the particle arrays [corrected: was L]. Pairs are clocked by the array's head, because the fighter counter
    is not in step: the head moves by 0 (paused, flags 0x800) or 2 between reads as often as by 1.

    Excluded from the check:
    - held heads (0x400000);
    - reused records;
    - class 5's floor bounce (flags 0x20000, FUN_001bfda8: v.y reflected, no drag; not ported);
    - frames read inside an array's update, which PINE allows: the head is written first, the particles after, and the EE can
      stay stopped there for a whole PINE call.

    **1018 / 1029 and the kinds no bout showed** [C capture + states, 2026-12-25; corrected: "checked since on forced calls
    (`SC3_COMMAND_CAPTURE`)", which holds none of them]: no attract bout calls them, so `work/captures/sprite_forced1.json`
    (`sprite_capture.py capture --force work/dvd/ex/a5 --calls ...`: attract bouts whose scripts are rewritten to call 1018, 1029 and 1020 / 1025
    with the other kinds) runs through the same check: 209,701 particle steps without a failure (0x9 3,187, 1029's 0x37 18,784 and
    0x38 179,173, the classes 0x6, 0x17, 0x1e, 0x33, 0x34, 0x12, 0x1b, 0x15, 0xd, 0xb, 0x5, 0x2, 0x19, 0x3b, 0x2c, 0x1f, 0x22 and
    0xc* too), 7,018 new particles within their class's life, size and speed, 1018's flash one particle of the flags 0x1001005 on
    the 1010 point, its ribbons 8 on set 0x5a, and 45 brightness words under 1, each one of 1029's ramp. What they draw: the save
    states `work/captures/states_flash/g_0..5` (`SC3_DRAW_STATES`): the flash's 13 draws of type 22 are their records, 12 vertices
    each within 0.09 pixel, GS Z, UV corners and colour equal (`draw_records.newest_mirrored`); the 1,438 sprites of 1029's class
    0x38 and the others on the screen are their packets; the 183 bursts' 8,784 vertices, which the game writes in the camera's
    frame, are the port's `burst_triangles` of the same particles within 4 um (`test_fighter_fx.gd` `_state_bursts`).
* **1031 / 1032** (cases 0x407 / 0x408, no arguments) [C code, 2026-11-24; ported, `FighterFx.clear_side` / `standing`,
  `engine/inhale_fx.gd`; corrected: "overlay control" H]. Both also run from the round flow (`06-combat-logic.md` 2: phase 4's
  frame 0, phase 5's draw, phase 0x1d) and from every fighter reset FUN_001e3d88 [B03 0x1e38a0] (FUN_001d6918's end:
  the round set-up, the K.O. replay's start, the battle load, the special motions 0x1000 / 0x2000).
  * **1031** = FUN_00210690 [B03 FUN_002101a8] on the fighter: FUN_0020fcd0 (the 1010 point cleared), the effect tasks of the
    side's groups 2 side + 4 / + 5 of the effect root 0x43f830 killed (side -1 without a fighter: the shared groups 2 / 3), and
    FUN_002109e0 (the stun aura's words 0x528b00 + 0x18 side). The groups hold the sprite system's groups; the weapon trails'
    masters live in the fighter's slots and are not in them [L]. They also hold the side's effect lights (section 5 "Effect
    lights": a light's group is 2 side + 4 / + 5 by its kind), the stun aura's endless one (life -5) included, so 1031 ends
    them (their end clears the aura's handle) [C code; ported, `EffectLights` command 1031; until 2026-11-26 the port's
    command reached only FighterFx, which forgot the aura's handle and left its light lit].
  * **1032** = FUN_00211a70 [B03 FUN_00211588], the standing effects' restart: FUN_0020fcd0, FUN_00204bb0 (1014's effect
    light per player 0x528a38) and FUN_002109e0; then, with the effect pool and the fighter's object:
    - the computer's fighter (DAT_00419dcc) in a Legend bout with the opponent's rank DAT_0041a7f0 1 .. 4 gets the aura
      FUN_0020c588(2, 0.4, class 0x32, 1, -1, colour 2 / 0x70 / 0x48 / 0x88, 0, 0, fighter, set 0x67, flags 0x180000,
      {0, 1.5}): one streak of faint smoke a bone of the set (11 bones), held for good (flags 0x80000, above);
    - by the fighter id (+0x2320): Yoshimitsu (0xf) and Night Terror (0x27) the trails of the eye slots 0x19 / 0x1a, Abyss
      (0x26) that of 0x1a, each FUN_00217de0(1.0, fighter, slot, time 5, points 14, mode 3, hue 0, flags 0x10, palette 0x400,
      entry 0): the mode-3 ribbon, half width 0.005, held at its last points (flags 0x10, no time count);
    - Abyss (0x26) also the inhale FUN_002e6d50 [B03 FUN_002e6798](-1, fighter, 1, block): a master `inhaleM` (vtable
      0x4bc2f8 [B03], in the side's group 2 side + 5) wakes one of the 15 particles of its child `inhale` (vtable 0x4bc328
      [B03], in the shared group 2) every 2 frames; a particle wakes at matrix slot 3's origin with the radius
      0.8 (0.75 + 0.25 r), the turns a = 0.5 r and b = r; each frame age += 1, alpha = min(age x 0.1, 1), k = max(0.05 / r^2 x
      0.1, 0), r -= k + 0.01, b += (k + 0.01) x 0.2, the sprite at the slot's origin + (r, 0, 0) turned about z by a, then about x
      by b; it sleeps at r <= 0. The sprites: a2/0000's texture index 7, ALPHA 0x48, colour (1, 0.7, 0.65), half size 0.025,
      depth scale 1.01 [L: not modelled], drawn (draw type 3) only while the fighter is shown. 1031 kills the master, so the
      child ends once its particles sleep; the shared groups' clear ends the child at once;
    - fighter 0x18 (not on the roster): FUN_002139e8 on the sets 0x5f / 0x5b (not ported).
  The restart also forgets 1014's effect light (FUN_00204bb0 [B03 0x2046c8], `EffectLights.forget_sides`) and the stun aura
  (FUN_002109e0 [B03 0x2104f8], `FighterFx.aura_forget`).
* Commands 15-17 (the camera shake across the view, up and along it: `05-rendering-audio-ui.md` 3.2 "The shake") also trigger pad rumble (`0x1e93d8`, in B03 the empty
  FUN_001e8ef0); 49 vibrates explicitly.  Argument -1 is no default amplitude: it stores the decay alone [C code] [corrected].
* Ids in the 4000s and 3002 mostly belong to the event-scene side and are only sparsely used by fighters (a few hundred calls).
* The **1000 series** commands 1007..1009, 1019, 1021, 1022 write per-side ramps (below, "Light dimming", "The motion blur") [corrected: not a screen tint].

### Hit effects, effect lights and light dimming (phase 6.11)

Addresses are B03 (A10 in brackets).  All [C code, 2026-11-26] unless marked.  Ported (phase 6.13a): the dispatcher, the
code functions, the bursts with their disc and annulus emitters, the floor bounce and HIT COLOR (`remake/engine/hit_sparks.gd`,
`fighter_sprites.gd`, `stage_push.gd` `bounce`); 6.13b: the lights and the dimming (`effect_lights.gd`); 6.13c: the shock
wave and the spark mesh (`effect_objects.gd`) and FUN_001e8648 (`MotionVM.attack_setup`); 6.13d: the stun aura
(`FighterFx.aura_step`) and the replay records (`HitSparks.on_replay` into `KoReplay.event`, played back by
`HitSparks.replay`; `06` 2 "The replay's event stream"); the trail colours are unreachable (section 5 "Trail colours")
[corrected: "phase 6.13d (the port hands them on as requests)"].

**Spark dispatcher** FUN_001dc878 [0x1dc898], called by the fighter's 2ND task (hit reaction) with the group's parameters
`p0 / 1000`, `p1 / 360`, `p2 / 360` (passed on to the contact helper).  The fighter's 19 contact bytes `+0x3bc4 + c` are
visited in an order picked by the attacker's contact record `+0x3b50` and the screen order FUN_001a6560 [0x1a6520]
(the camera's left / right, FUN_0022c5b0: P1 left of the line from P2 toward the eye on the floor plane; 0 when the
heaviest sub-camera, FUN_00136290(0x394040), is of type 2 / 3, the free and the player-watch cameras.  No bout of the arcade
has such a camera: of all the calls that make a sub-camera (FUN_00227240 [B03], its type argument) none passes 3, and 2 comes
from the director's mode 0x10, the title's scene and FUN_00292fa8 alone, so the port takes the type 0 [C code, 2026-12-24;
corrected: L]):

| record `+0x34` bit 3 | screen order == own side | table | order of c |
|---|---|---|---|
| no record | - | 0x429ae0 | 20, 3, 6, 14, 12, 7, 15, 13, 2, 8, 10, 4, 9, 11, 5, 0, 16, 17, 18 |
| set | yes | 0x429ae0 | (as above) |
| set | no | 0x429af8 | 20, 3, 7, 15, 13, 6, 14, 12, 2, 9, 11, 5, 8, 10, 4, 0, 16, 17, 18 |
| clear | yes | 0x429b10 | 20, 0, 2, 3, 8, 10, 4, 9, 11, 5, 12, 14, 6, 13, 15, 7, 16, 17, 18 |
| clear | no | 0x429b28 | 20, 0, 2, 3, 9, 11, 5, 8, 10, 4, 13, 15, 7, 12, 14, 6, 16, 17, 18 |

Every call computes the contact point and direction with FUN_00211d30 [0x212218]: the point is the mean of the
defender's hit shapes (`+0x3df0 + 0x210` list) of layer c (FUN_001b9620: spheres `+0x30`, capsules and triangles the middle
of the end-point pair DAT_00424484 [0x424a84] picks); the direction is the move (this frame's mean minus last frame's,
spheres `+0x40`, the other pair) of the attacker's shapes of the layer the contact bits `+0x3df0 + 8 c` name (0x100000 ->
0x14 .. 0x4000000 -> 0x1a, 0x20000 -> 0x11, 0x40000 -> 0x12), with no such bit the defender's own shapes of layer c;
reversed (last minus this) for codes 2 / 3 / 4 and colour 9 of codes 6 / 7 [corrected: not a trail stop]; normalised,
or random `2r - 1` per axis when shorter than 1e-7 (FUN_00213d98).  Only codes 1 / 9 pass the trail flag: the bits
0x300000 / 0xc00000 / 0x20000 / 0x40000 stop the attacker's trail 0 / 1 / 0x14 / 0x17 (FUN_00215e28: flag 8, time 8,
fade -1/48 and the slot pointer `+0x3c28 + 12 slot` cleared: the trail follows the weapon 8 more frames, then FUN_00216970
[0x216e58] stops rebuilding it and it hangs where it is, fading out over 48 frames, about 0.9 s in all; the next strike
starts a new trail in the freed slot).  In mode 0x1b the first effect of codes 1 / 9 / 6 / 7 also runs
FUN_002fc550 [Legend's contact point, 0x482200, for a fighter that is not the human].

**By contact code** (sparks: `FUN_00208e10` kind; lights: `FUN_00204860`, life 16 frames, colour HSV with the hue in
sixths; replay kind: the K.O. replay's record):

| code | function | effects | light(s) | replay |
|---|---|---|---|---|
| 1, 9 | FUN_00212490 [0x212978] | at most n calls a dispatch (n by the frame load FUN_00213ba0: >= 1 -> 1, >= 0.9 -> 2, >= 0.8 -> 3, else 4; the load is FUN_00148818 x 16.67, the sum of the five words 0x39b7c8 + 0x90 k [B03], which the code only clears and saves: 0 on all 104 save states, so n is always 4 [C code, C state, 2026-12-24; corrected: "the last frame's GS / DMA time", L]); in a combo (`+0x237e`, `+0x3a58 >= 2`) only the first.  Weak (`+0x3a68 < 2` and `+0x3d6c == 0`): kind 0; strong: shock wave FUN_002ab300, kind 1 (HIT COLOR NORMAL, `DAT_0055b766` [0x55bd66] == 0, the operator setting `OperatorSettings.G_HIT_COLOUR`) or 9 (MILD), sound 0x30.  Both, every call: a class-0xd burst of 2 particles (in a combo 1 while `+0x3a58 < 4`, none from 4), colour 0xd (weak) / 0xc (strong).  Sparks, lights, wave and the sound only on the first call.  Fighter id 0x31: also the spark mesh (bone set `0x43f2c0[c]`, life 60, sound 0xf2) | weak 0x5284a0 (0.65, 1, 1, 1); strong 0x5284b0 (0.015, 1, 1, 1) / MILD 0x5284c0 (4.3, 1, 1, 1) | 0 |
| 2 | FUN_00212c48 [0x213130] | reversed; kind 3 | 0x528460 (3.8, .75, .765, 1) | 1 |
| 4 | FUN_00212d68 [0x213250] | reversed; class 6 x 1, class 7 x 16 | 0x528470 (0, 0, 1, 1) | 4 |
| 3 (a guard broken by Auto-Break, `+0x272c` [C capture, 2026-12-23]) | FUN_00212ed0 [0x2133b8] | reversed; spark mesh FUN_002a5740; class 0x34 x 1, 0x35 x 16 | 0x528480 (4.8, .75, .765, 1) | 5 |
| 5 | FUN_00213068 [0x213550] | kind 3 | 0x528490 (3, 1, 1, 1) | 6 |
| 6, 7 | FUN_00212978 [0x212e60] (extra argument v = the opponent's `+0x2594`) | v 0: nothing.  Colour 9 (light 0x5284d0, reversed) when `v - 0x31 > 0x25` unsigned, else 10 (0x5284e0); sound 0x1c, burst scale 0.7222.  v in {0x1d, 0x22, 0x25..0x30, 0x41, 0x46}: colour 11 (light 0x5284f0), scale 0.9, sound 0x1d and the side's dim flash (below: 12, 20, 100, 0.7, 1.0).  Then class 0x26 x 2, 0x25 x 3 (that colour and scale), 0xb x 3, 5 x 16 | 0x5284d0 (2.5, 1, 1, 1), 0x5284e0 (3, 1, 1, 1), 0x5284f0 (0, 1, 1, 1); kind 1 (flicker) | 2 |

Code 8 and other codes draw nothing.  `FUN_00208e10` (table 0x4ce8e0): kind 0 -> class 2 x 1; 1 -> 0x15 x 1; 9 -> 0x16
x 1; 2, 3 -> class 0xb x 3 and 5 x 12; 4..8 nothing.  The light colour words are written at start-up by FUN_00213bd0 and
by the functions themselves on their first call.  A further effect, FUN_00212320 [0x212808] (the battle rules 0x15 /
0x53 on every fourth frame, FUN_001d50e8; contact 9 or 0xd): a random direction, kind 0, light 0x528450 (0.65, 1, 1, 1),
replay kind 7 - console rules only (ported as `HitSparks.flash`, no caller in the arcade's port).  The replay column's records
are {kind, the fighter's slot byte, the contact, v as s16}; the playback calls the same function with the record's fighter,
contact and v, which re-runs its sparks, lights and sounds (the frame load of codes 1 / 9 included) [C code].  `DAT_0041a1f4`'s damage numbers (FUN_002a3930) are dead in the arcade [L: only
ever written 0].

**The sprite bursts** FUN_0020bc58 [0x20c140] (scale, size, class, count, descriptor, colour, direction, point, ...,
fighter) use the sprite system's class table 0x43dc70 (A10 0x43e270).  Emitters of the hit classes: default
FUN_0020ea08 (2, 6, 7, 0x15..0x17, 0x34, 0x35; flags 0x1001005), quads FUN_0020f160 (5: 0x1020005, with the floor
bounce), ribbons FUN_00208768 (0xd, 0xe: 0x1400005, B-spline table `+0xa8` = 2), bursts FUN_00208168 (0x26: 0x1003005),
discs and annuli (below); the class rows, their channels, forces, spawn boxes and descriptors are ported
(`remake/engine/fighter_sprites.gd` CLASSES, the image check of `test_fighter_fx.gd`).  The colour argument indexes the 15
fixed colours 0x439030 [0x439630] (16 bytes each; -1: the class's `+0x44` entry: class 7 -> 7, 0xb -> 2, 0x1a -> 4,
0x18 / 0x1d -> 8, the others 0); no HSV and no alpha scale, and the fixed colours reach 2, so the vertex colours carry
rgb / 2 and alpha / 2 (the port's `gain`).  The scale multiplies the size callback's four terms (FUN_0020aa18 [0x20af00]:
half size and depth); the direction goes to the group's `+0xe0` and biases each spawn (FUN_0020ad18 / FUN_0020ae20
[0x20b200 / 0x20b308]: d = cube r - offset + direction, normalised unless shorter than 1e-7; flags 0x80 copy it into the
velocity); the point is the group's source (none: the 1010 follow point).  [C code, ported]
* **FUN_0020c5d0** (class 0xb, 0x1003005; update FUN_0020c888): per particle a disc of 16 triangles (rim k, centre,
  rim k + 1): the 16 points of the list 0x528448 [0x528a48] (made once at the boot by FUN_0020c5a8 [0x20ca90]: (0, 1, 0)
  turned about z by k / 16 turn, FUN_00214338, x `0.3 + 0.7 r`) scaled by half size x channel 2, turned about z by
  channel 4 and then by the velocity read as three angles (FUN_0020ba88 [0x20bf70] with FUN_00101638: Rz Ry Rx),
  scaled per axis by 0x43f000 (= 1), around the ring head; centre UV the cell's centre, rim UV on the cell's
  circle at the angle of the list's next entry (`+0x1c`; the last entry's is the word after the list's
  0x100 heap bytes, 0 in all 58 save states read (every folder of `work/captures`) [C capture; corrected 2026-12-25: "a heap word [H: the
  port takes 1]", a turn off and so the same UV]; the 16 radii are the same in those states too, `0.3 + 0.7 r` of taus88 seeded with the prime
  397 (`../03-engine-and-game-flow.md` 4.1, the boot's chain) after 423355 draws, which no other prime of the chain gives: the emulator boots
  the same way each time, a board's list differs from boot to boot, and the port makes one of its own); alpha channel 6 x the colour's alpha; ALPHA 0x48.
* **FUN_00207358** (class 0x25, 0x1001005; update FUN_002075d8): per particle an annulus of 32 segments: (0, 0, 1)
  turned about x by the polar angles `0.1 ch` and `0.1 ch + 0.025` turn (ch = channel 2; FUN_00214070 [0x214558]), then
  about z by k / 32, moved by (0, 0, -1) and scaled by the half size, turned to the burst's direction (FUN_00214400
  [0x2148e8]: pitch `-atan2(y, |xz|)`, yaw `atan2(x, z)`, kept in the group's `+0xa0`) at the head (FUN_002141a0
  [0x214688]); a strip of 33 pairs, inner UV the cell's centre, outer UV the cell's circle at k / 32; ALPHA 0x48.

**The floor bounce** (array flags 0x20000, class 5; FUN_0020d3f0's move): a particle starts with one bounce (`+0x194` =
1).  After the move and the jitter of the old head FUN_001bfd80 [0x1bfda8] casts the segment from the old head to the new
one through the grid columns from old's to new's (FUN_001bb758 with both cell ranges, surface class 15 skipped): no hit,
or a hit on a ring-out (12) or class-14 polygon, answers 0 and the velocity takes the drag as usual; a hit answers 1 with
the point, and the velocity becomes the step reflected about the polygon's normal (`+0x30`, FUN_001ba690), the head the
point + that velocity, no drag; without the push table (`DAT_00425b5b`) the answer is -1, a hit without a turn.  Every hit
spends `+0x194`; a hit with none left ends the particle.  [C code; C on `sprite_attract3.json`: 52 bounces of class 5,
the point on the step and the step's length kept, `test_fighter_fx.gd`; ported as `StagePush.bounce`]

**The shock wave** FUN_002ab300 (fighter, point, direction; task `SHEfShWa`, class 0x4b6228): the direction is turned
into the frame facing the opponent (d = opponent - fighter, `+0x4420`; yaw `atan2(-d.z, d.x)`; the rows of the turn about
y by `1 - (yaw + 1/2)`, FUN_001012b0), its pitch `atan2(y, z)` clamped away from the horizontal (below -0.375 -> -0.375,
within +-0.125 -> 0.125, above 0.375 -> 0.375); the wave's matrix is Euler (pitch, yaw + 1/2, 0) (FUN_00101638) at the
point moved 0.25 along the turned direction.  The move is made **in the caller's point** [quirk]: codes 1 / 9 then start
their sparks, light, sound and class-0xd burst there, not at the contact point.  Parameters: white with alpha 0.5, ALPHA
0x48, radius 0.75, growth 0.2 a frame, speed 0.01 along its x axis, thickness 0.5 (clamped to [0, 0.75]), life 10 frames,
sprite 0x2a (NORMAL) / 0x30 (MILD).  Its init FUN_002acd20 makes six pieces (`SHEfSWSO`): one of each draw class 0x4b6138
(the cone up) / 0x4b6048 (the cone down) on the wave's matrix, and four whose rotation is the wave's after a turn of
+-0.03125 about x / z (FUN_00101110: the tilt in the local frame) with radius and growth x 0.75 and half the alpha.
* A piece's init FUN_002add58 takes 10 vertices of 0x40 bytes (st, position, float RGBA colour, unused) from the effect
  vertex pool (FUN_0020b140; none free: the piece ends at once.  The pool, 0x43f230 + 0x44 [B03], holds 581 632 bytes in
  284 units of 2 KB, compacts itself once a frame when no run is long enough (FUN_0020b400), and at least 132 units are free on
  all 104 save states: it does not run out, and the port has no limit [C code, C state, 2026-12-24]); FUN_002adf58
  sets st (1, 1), position (0, 0, 0, 1), the colour, the UVs (thickness >= 0.25: FUN_002ae198, else FUN_002ae0a8) and
  alpha 0 on the back vertices 1, 2, 8, 9 (FUN_002ae8f8 / 2ae8d0).
* Update FUN_002ae2c8: life -= dt (none left: it ends), the translation += (speed, 0, 0) through the rotation, radius +=
  growth, then the shape (FUN_002ae600 / 2aef20 by class; thickness < 0.25: FUN_002ae448 for both classes, the cone not
  flipped) and the alpha of vertices 0 and 3 .. 7 = alpha x `(1 - sin(left / total x 0.25 + 0.25))` (FUN_002ae9b0 /
  2ae920): 0.42 at the first draw, 0 after ten frames.
* The draw (task flags 0x309: draw type 9, FUN_00113388): one GS triangle fan (record `+0x5b` = 0x0d, PRIM 5 with
  Gouraud) of the 10 vertices through the piece's matrix (`+0x6d` = 1, `+0x60` -> `+0x80`) and the view-projection,
  textured with the sprite, ALPHA 0x48 = `Cs As + Cd`.  With k = tan(1/4 - t/2 turn) (0 for the wave's t = 0.5) and r
  the radius: vertex 0 the tip (0, 0.05, 0) (the cone down -0.05, its rim +0.025), the rim at y -0.025: 1 and 9 at
  (-0.1 r, 0), 2 (r k - 0.05 r, r), 3 (r k, r), 4 (r, r), 5 (r, 0), 6 (r, -r), 7 (r k, -r), 8 (r k - 0.05 r, -r) (x, z);
  UVs (1, 1) on the tip and the back points, (k', 0) on 2, 3, 7, 8 (k' = 1 - k), (0, 0) on 4 and 6, (0, 1) on 5: the
  sprite's sheet with its (1, 1) corner at the tip, mirrored over the front half square, the back sliver fading to 0.
  The thin path puts 3 = 4 at (r, r k') and 6 = 7 at (r, -r k') with UVs (0, k); no hit takes it.
* [C code, 2026-11-26; ported in `remake/engine/effect_objects.gd`, `test_effect_objects.gd`; the moved point in
  `hit_sparks.gd`, `test_hit_sparks.gd`; the pieces' update C on `effect_attract1/2.json` ("Checked against the game"
  below).  Timing: the first update in the frame that makes the piece, then drawn [C code: the task runner's rule; C capture, 2026-12-24: no piece of
  `effect_attract3.json` is first seen at its full clock 10; corrected: L].]

**The spark mesh** FUN_002a5740 (task `SHEfSpMe`, class 0x4b5df8; from code 3, FUN_00212ed0): at the point, base
velocity = direction x -0.0005, written **into the caller's direction** [quirk]: the code's bursts 0x34 / 0x35 that
follow get the scaled direction; sprite 0x2f, ALPHA 0x48, white, size 0.025, speed 0.1, life 40.  Its init FUN_002a5858
blends the camera root once more with the shake for the view's axes, which leaves the shaken eye and target in it until the next
frame's blend (`05-rendering-audio-ui.md` 3.2 "The shake") [C code + capture, 2026-12-23], and makes 15 pieces (`SHEfSMMe`, class 0x4b5dc8, task flags 0x305: draw type 5, world billboards on the UV table 0x43a020
[0x43a620], 2 x 2 cells): f = `0.25 r + 0.75`; offset `(r - 0.5) x 0.4` per axis; velocity (sin, `3 r - 1`, cos) of
i / 15 turns normalised x speed x f plus the base; size x f; turn rate `(0.5 r + 0.5) x 0.1`; life x `(0.5 r + 0.5)`;
cell `rand & 3`; then each piece's init FUN_002a5f10 a random turn.  A piece (FUN_002a5f50): life -= dt (none left: it
ends), turn += rate, vy -= 0.003, position += velocity; under the floor (FUN_001c28b0 + size) with vy <= 0 it bounces:
rate x 0.8, vy = -vy x `(0.875 r + 0.25)`, y = that floor.  r is libc `rand` (FUN_00154d30 / FUN_00154740), in the port the
bout's generator (`BoutViewer`, `03` 4.1 "Who draws what").  FUN_00212490 [0x212978] has an inline variant for a defender of fighter
id 0x31 (the same class with an owner: a bone of the set `0x43f2c0[c]`, life 60, size 0.07, speed 0.051, ALPHA 0x44);
no arcade fighter has that id (`docs/04` 2.2.1), so the port logs it and draws nothing.  [C code, 2026-11-26; ported in
`effect_objects.gd`, `test_effect_objects.gd`; the pieces' update C on `effect_attract1.json`, below]

**Effect lights** FUN_00204860 [0x204d48] (point, colour, life, kind, owner, one-a-side flag, handle; the float argument
of the calls is unused [C disasm]; no point: the 1010 follow object `DAT_0043f1f4` [0x43f7f4], none -> no light): a task
(flags 0x380, class 0x4cb958, update FUN_00204c48 [0x205130], end FUN_00204fb0 [0x205498]) of the effect group 2 side + 4
(kinds 0..2) / 2 side + 5 (kinds 3..5) of its owner's side, without an owner of the shared groups 2 / 3 (the hit sparks pass
none; scene 0x2d always the shared ones), whose object at task +0x50 is a **dynamic light** of the stage light list
(`PTR_DAT_0039b570`, linked by FUN_00144c98, the list `engine/stage_lights.gd` ports; a failed link, no free list node,
ends the task at its first update) [corrected: not a VU1 effect object].  A reset of the list (FUN_00144a58, a light table switch such as the VS set-up's) only unlinks the light: the task runs on unseen and ends [C code]; the port's lights keep their own object for that (`EffectLights.linked`).  The light object (offsets of the 0xf0-byte light,
task - 0x50): kind +0x35 = 8 (point; kind 5: 5, ambient, key byte +0x34 = 0x80), priority +0x37 = 3 (0x39b5a0; kind 5: 6,
0x39b59a: the table 0x39b590 has a stride of 2), +0x36 = ~group, flags +0x48 = 1 / +0x49 = 2 / +0x4a = 1, +0x38 = 1.3,
shadow weight +0x3c = 1.3 (kind 3: 2.0, kind 4: 0), intensity +0x44, range +0x4c = `0x437b88[kind]` = 6, 6, 6, 2, 1, +0x50
= 1, diffuse group +0x58 = 2 (kind 4: the parity of the live kind-4 count DAT_0043f1e8), attenuation row +0x5c = 2 (kind 3:
0), position +0x90 (w 1), colour HSV +0xa0 (hue in sixths; the saturation and value kept at task +0x174 / +0x178), bit 49
of +8 on (kinds above 2: off).  Channels 0x80000006 (the fighters; kind 2 with an owner: 0x80000002 / 4 by its side; kind 5:
0x80000007).  Life > 0 in frames, < 0 a level 1 decaying by `0x437b6c[-life]` = 0.875, 0.90625, 0.9375, 0.96875, 1 (-5:
kept until faded or killed), 0 (-6).  No caller passes life 0 (its remaining / total would be 0 / 0, on the EE the largest float for its one frame; `EffectLights` computes the same, `EeMem.FMAX`): the 1011 .. 1015 calls of every a5 and a3
script give 16 .. 200 or -1 .. -4, the hit sparks 16, the stun aura -5 [C data, 2026-11-26, `tools/kh11_cmds.py`'s call walk].  Update FUN_00204c48: a message word 1 (task +0x28, FUN_002102e8) ends it; kinds
above 2 with an owner are on while its model object (+0x22d0) is drawn (+0x69), without one they stay off; the position
follows the follow object's +0x50 while its +0x64 is set; kind 1 flickers on the frames with bit 2 of its count (saturation
0, value doubled; kind 4: bit 4), kind 5 drifts its hue by `6 / ((8 r + 8) 60)` sixths (taus88 FUN_001551c0); intensity
+0x44 = remaining / total or the level, x the render context's +0x410 (DAT_00398408 [0x398a08]; FUN_001447e8 sets it to
the largest `+0xcc` factor of a mask when the list's +0x14c is set, 1029's FUN_00213b90 eases it to 0.2; 1 in a bout otherwise
[C code: the mask holds the channels 1 and 2, whose factors stay 1; C state, 93 save states of bouts]);
kinds other than 3 / 4 take the shadow weight 1.3 x the level only while channel 0's factor (`+0x8c`, FUN_001444f8
(0x80000001)) is below 0.8, else 0, and the evaluation lets only a light of weight > 0 cast the fighters' shadow (the
dominant light): so a hit's light colours the fighters but takes their shadow only while the stage is dimmed; the dimming
itself passes these lights by (+0x48 != 0).  It ends when the level falls to 0.001 or the frames run out; the end unlinks
it (FUN_00144f48), clears a one-a-side slot that still holds it, the kind-4 count and the caller's handle (+0x188).
FUN_00204820 [0x204d08] makes a light fade: decay rate 0 (a framed one first takes level = remaining / total, life -1), so
it shows that level one more frame and ends.  FUN_0020d8a8 / FUN_0020e490's kind-4 lights (colour 0x43f1d0, life 12, at
most 16) sit on the sprite path of class flag 0x200000, which no call passes.  [C code; ported, `remake/engine/effect_lights.gd`,
`tests/test_effect_lights.gd`; the update C on `effect_attract1/2.json`, "Checked against the game" below]

**Light dimming** (per side, 0x437ac0 + 0x2c x side, four entries; init FUN_002043f0 by `sc3_mscript_reset`: value and
high 1.0, low 0.7, times 12 / 20 / 100):

| call | effect |
|---|---|
| 1007 (FUN_00204450 (time 12, level 0.7)) | ramp the value to `level` over `time` frames and stay |
| 1008 (FUN_002044a8 (time 100, level 1.0)) | the same toward `level` (restore) |
| 1009 (FUN_00204500 (12, 20, 100, 0.7, 1.0)) | `time` down to `low`, held `hold`, back over `back` to `high`; also contact codes 6 / 7 |
| 1019 (FUN_00211b08) | kills the side's effect group 2 side + 4 (FUN_00210280) and restores over 100 frames |

The entry is 11 words: state, next state, value, high, low, step, hold left, down, hold and back times.  FUN_00204568
steps it (state 2 down, 3 hold, 1 back, 0 rest; ramps by `step x dt`): down stops on low exactly (the frame that passes
it returns low), takes the next state (1009: hold; 1007: rest), the hold time and the step `(high - low) / back`; hold
counts down and then goes back; back stops on high exactly and rests.  1007 / 1008 / 1009 read their arguments by count
(1007: none -> (12, 0.7), one -> (a1, 0.7), two -> (a1, half a2); 1008 likewise with (100, 1.0); 1009: a1 .. a5 with the
defaults 12, 20, 100, 0.7, 1.0); a time of 0 or less counts as 1.  sc3_mscript_reset [0x1b7108] (the round set-up
FUN_001b13a8 for each fighter and phase 0x1c's restart FUN_001aa100, before FUN_001e3d88) resets all four entries;
FUN_0028f1f8 resets the first two.  Every drawn frame FUN_0020fff8 [0x2104e0] (a draw callback of the effect root; not
while FUN_001997d8(0x419754) = the pause controller's word | either fighter's hit-stop byte +0x22c5) takes the minimum v
of the ready fighters' entries (each stepped; a fighter not ready, sc3_fighter_ready(f, 1), does not step) and sets the
light list's channel factors (FUN_00144570, list `+0x8c + 4 ch`): channel 0 (the stage) = v, channels 1 / 2 (the
fighters) = sin(v x 0.25 turns).  [C code; ported, `remake/engine/effect_lights.gd`; C on `effect_attract2.json`]  So Mitsurugi's
specials darken the stage to 0.7 and the fighters to 0.89.  A second ramp table 0x4379d0 (0x30 each, entries 0..3 by
side and 4 global): 1021 (FUN_00204098: time 12, level 0.98) and 1022 (FUN_002040d8: back to 0 over 12 frames);
FUN_00204028 writes the maximum to `DAT_00393bb0 + 0x114` every frame, the picture output's motion blur (next).

**The motion blur** (2026-12-24, B03 addresses) [C code]: the word `+0x114` of the render context (0x393a00) is read by the
functions that copy the finished frame into the shown picture: FUN_0013e0e8, FUN_0013f868, FUN_00140390, FUN_00140a00 and
FUN_00141928, picked from the tables 0x399c00 .. 0x399c48 in sc3_display_flip (0x141fc8) and FUN_00142108 by the context's
`+0xe8` and the video mode `+0xea` (2 / 2, FUN_00140a00, on all 93 states that hold them [C state]).  f = the larger of `+0x114`
and `+0x118` (only ever written 0), at least 0.375 sin(min(`+0x11c`, 1) / 4 turn), less DAT_0039b9b0 x 0.0104, in 0 .. 1; `+0x11c`
rises by 0.5 on a frame that comes late and falls by 0.05 a frame (0 on all the states).  Below 0.03125 the frame is copied
as it is (FUN_0013ee80), else it is drawn over the picture shown last with ALPHA 0x44 and As = 128 (1 - f (1 - f / 2)): each picture keeps
a share of the one before.  Who asks for it [C data]: 1021 stands in four motions of the KH11 packs, all reached through
command 0x103f when the query 4004 gives 71 or 107 (the console's story scenes), and in the a3 scenes 0004, 0007, 0011, 0013,
0017, 0018, 0022, 0026 and 0104, not in the ending nor the exhibitions; 1022 alone (motion 0x1c0 of pack 0635) ramps 0 to 0.
So the arcade never blurs but on a late frame, and there is nothing to port.

**Effect commands 1011..1017**: 1011 (set, kind, colour, life) and 1012..1015 (colour, life; sets 0x5a / 0x5a / 0x59 /
0x59, kinds 0 / 1 / 0 / 1) = FUN_00204700: an effect
light (owner the fighter, one-a-side flag) at FUN_002154a0 [0x215988]'s point (set & 0xfff 0x59: the midpoint of both
fighters' slot 1 origins (`+0xb94 + 0x70`, the opponent +0x22cc's), FUN_00103080 at 0.5; 0: slot 14's origin at the
floor's height FUN_001c28b0; 0x5a: the 1010 point, none without it; else the origin of FUN_0020ce58's slot (a slot below
0x58, a table set's first), with bit 0xf000 M v0 of FUN_0020ce80) with colour FUN_00207078 [0x207560] (base null: below
0xc0 the hue code / 32 sixths, saturation 1; 0xc0 / 0xc1 white; 0xfe hue 0; 0xff the fighter's hue 0x4394e0 [0x439ae0]
(`WeaponTrail.HUES`), white without one; 0xc2 .. 0xfd hue 0; negative codes a fixed colour of 0x439030, above 0xff the
table 0x438030, neither seen in the scripts); one a side (0x528438[side]: the previous one faded, FUN_00204820), and
FUN_002046c8 (the standing effects' restart) clears the four slots without touching their lights.  1019 (FUN_00211b08)
kills the side's effect group 2 side + 4 (FUN_00210280: its tasks, so the effect lights of kinds 0..2 with that owner and
the sprite system's groups without flags 0x100000; the 1010 point lives in the shared group 2) and restores its dimming
over 100 frames.  [C code; ported: `remake/engine/effect_lights.gd`, `FighterFx.set_point`, `FighterSprites.clear_group`]

**The commands 1001, 1005, 1016 and 1017** [C code, B03; C capture, below; 2026-12-26; the port ran none of them before]:
* **1017** (FUN_00212078, 788 uses: the blows of throws and grabs, which make no contact record) is the code-1 effects without the
  dispatcher.  FUN_00211f50 finds their place as the script runs: the point is the mean of the shapes of layer b of the command's
  opponent, the thrown fighter, the direction the mean of the fighter's own shapes of layer a less the frame before's (shorter than the
  least length: a random one), and the layers 0x14 / 0x16 / 0x11 / 0x12 stop that fighter's trail 0 / 1 / 0x14 / 0x17.  Then weak
  (`+0x3a68 < 2` of the thrown one) kind 0 and light 0x5284a0, strong the wave, kind 1 / 9 and 0x5284b0 / c0, and a class-0xd burst of 2
  (colour 0xd / 0xc).  No sound and no combo test; the K.O. replay repeats the command itself, not a hit record.
* **1001** (FUN_00208cb0, 27 uses, one in each fighter's script 0x3091 under event flag 0x24, with sound 42).  One call raises
  the flag (B03 0x1dba3c, on the hit result `+0x3acc` = 2), and that result never comes: the contact pass and the hit reaction store
  only 0, 1, 4 .. 0xf and 0x12 there, so no bout shows it [C code: every flag setter's call and every store to `+0x3ac8` / `+0x3acc` in
  the machine code, 2026-12-26]: 16 bursts of class 8, two particles each, at random points between the ankles (slots 17 / 21 of the current array), thrown against the ankles' mean move since the previous array.  Both go to the
  shared group, `HitSparks.script`.
* **1005** (FUN_002131f8, 1500 uses; 4 or 5 arguments, else nothing): a group on the bones of set a1 (0x5a: one empty bone on the 1010
  point, as 1018's: the bolt on bone 3 of a lying fighter in the motions 0x2328 / 0x2329, which command 26 of the 2A+B throw of pack
  0635 (Nightmare's and Night Terror's), 0x176 .. 0x17d by the angle the victim lies at, gives it [C code, C data, C capture]) for a2 frames (below
  0: to the motion's end); mode a3 = 0 the ribbons of class 0x19, 5 a bone, 1 the quads of class 0x18, 0x18 a bone, 2 the ribbons of
  class 9, 8 a bone; the colour a4, for 0xc1 (or without it) 0x7c in the modes 0 and 2 and the class's own in 1.
  `FighterFx._ribbon_set`.
* **1016** (FUN_00211ba0, 140 uses): the mirrored flash of 1018 without its ribbons, class `0x43f270[a1]` at the point of set a2: 23
  or, for a1 = 1, 0x33 (sprite 11).  `FighterSprites.start_flash`.
The port's numbers equal the image's tables (`test_fighter_fx.gd`, `test_hit_sparks.gd` with `SC3_B03_IMAGE`).  Against the
game [C capture, 2026-12-26; `work/captures/sprite_throw1.json`, `tools/sprite_capture.py capture --pads
tools/pad_scenarios.json:throw_camera`, Mitsurugi's A+G]: counted from the throw's first streaks (motion 0xcf) a light comes at frame
4 and the blows at 6, 30 and 54, each with four particle arrays and two lights; a bout of the port with the same throw makes as many
in the same frames.  Every step of the arrays of the classes 2, 0xd and 0x12 (753, `SC3_SPRITE_CAPTURE`) and of the lights (204,
`SC3_EFFECT_CAPTURE`) equals the port's.

What the calls start is compared too [C capture, 2026-12-26; `test_fighter_fx.gd` with `SC3_SCRIPT_FX_CAPTURE`, captures of
`tools/sprite_capture.py capture --script`, which holds each frame's motions, whole matrix arrays, hit shapes and faces]:
* 1017 (`sprite_throw2.json`, the scenario `throw_camera`): on six blows of both sides the light stands on the port's point within 3 mm
  (the shapes the frame before left), and every ribbon lies in the spawn rule about it and the port's direction, in colour 0xd.  All six
  are weak: a strong blow's wave, kind and colour 0xc stay [C code].
* 1005: the bolt (`sprite_bolt1.json`, the scenario `nm_bolt`: 1005 on frame 61 of the victim's 0x2328, mode 2) and the throw's own two
  mode-0 groups; modes 1 and 2 on a point and on bones by forced calls (`sprite_calls1.json`): class, bones or point, count, time, flags and
  colour of 121 groups, and 62,452 steps of the arrays of both captures, equal the port's.
* 1016: both classes, on the point and on slot 23, their particles within the spawn rule.
* 1001, forced: every particle of 51 frames lies between the ankles along their move, by the port's rule.

**Checked against the game** (2026-11-26, phase 6.13's close).  `tools/sprite_capture.py capture` reads, besides the sprite
system, every live hit-effect task of the pool each frame (the wave's pieces and the spark mesh's by their class, the effect
lights by their update FUN_00204c48: their class is the tasks' shared base class B03 0x4b1190 [0x4b1790], which every plain
task carries, so the class alone does not tell a light [C]), each task twice around its data (vertices / sprite record), the
dimming entries and the channel factors; `test_effect_capture.gd` (`SC3_EFFECT_CAPTURE`) loads the port from one frame's
task bytes, steps it as many updates as the task's clock moved and compares the next frame.  Attract runs
`effect_attract1.json` (3000 frames; the task and its data then read apart: offsets tolerated) and `effect_attract2.json`
(each task read twice, a torn read marked): the lights' intensity, shadow weight, colour, position, enable bit, level,
frames left and flicker count on 265 / 709 frame pairs, the dimming on 46 / 179 pairs (+ 43 that took a restore between the
reads) and the channel factors on every clean frame, the wave pieces' clock, radius and translation on 135 / 54 pairs and
their ten vertices and alphas on 18, the spark mesh's pieces (clock, position, velocity, turn) on 397 pairs of the first run
(bounce frames apart): all equal, bit for bit [C].  What the capture fixed in the port:
* **The EE's rounding** [C]: the products and sums round toward zero (as `StageAnim.chop` / `fpu_add`), the quotients to
  nearest: a decaying level is `chop(level x rate)` (0x3f1c7cd6 -> 0x3f0dd121 -> 0x3f008585 at 0.90625), a framed level
  `left / total` to nearest; the shadow weight is `chop(level x 1.29999995)` (the constant is the float 0x3fa66666, not
  1.3); a ramp's step `(to - from) / time` takes the difference toward zero, the value `value + chop(step x dt)`, so 1008's
  restore from 0.5 in 10 frames ends one frame late (0.99999994 after ten); the wave's radius `radius + growth` toward zero
  (0.75 + 0.2: 0x3f733333, 0x3f933333, 0x3faccccc ...), the tilted pieces' growth `0.2 x 0.75` = 0x3e199999.
* **Scripts that send 1008 every frame** [C]: some moves restore the dimming on each frame of a stretch, so its step is
  re-aimed each frame ((1 - value) / back, then one step); a PINE read lands before or after that frame's command, the test
  searches the orders.
* **The one-a-side lights**: the new light is made before the old one fades (FUN_00204700 -> FUN_00204820); a light that
  1019's group kill or a message ends between two reads vanishes early and is counted apart [L: the commands are not
  captured].
* **A wave piece's last frame** [C]: at left 0 the piece hands its ten vertices back to the pool (its pointer `+0x5c`
  changes) and draws nothing; the port's alphas there are 0.
* **The strong hit's light** [C]: HSV (0.015, 1, 1) at 0x5284b0, as `HitSparks.LIGHT_STRONG`.  The fighters' evaluation of
  it equals the game: 7 channel-2 and 6 channel-1 steps of `light_attract6/7/8.json` under it give the game's blocks
  (`formats/root-a4.md` 4.1) [C capture, 2026-11-27]. In them the light lands in one slot with R up to about 6 and G / B
  near 0, while the other slots and the ambient keep theirs, so program 1's clamp (255 / 128) saturates red on the lit
  side only and the shadowed side keeps its colours. **The port's pixels equal the game's** [C capture, 2026-11-27]:
  `tools/state_capture.py capture` saves PCSX2x6 states 2 .. 10 frames after a strong light appears in the attract on stage
  20 (a4/0358, no screen filter), `extract` takes from the state's EE memory both fighters' three whole matrix arrays (256
  slots each: the large skeletons go past slot 127, `07` +0x54d0), the render context's two camera buffers, the evaluated
  light, the strong lights (level `+0x44`, position `+0x90`), their effect tasks' counters (the light object - 0x50:
  `+0x154` level, `+0x158` rate, `+0x15c` frames left, `+0x160` total), the frame step dt (B03 0x398f70, 1.0), the shadow
  pass's objects (`05` 3 "Shadows"), the effects' draw records and the light blocks the picture was drawn with (both below),
  and `remake/tests/render_state.gd` draws the port's fighters on them (the costume weapon, below; the env passes; the culled
  tables' back faces, `formats/model.md` 2.2 "Back-face culling"; the helper bones the game collapses stay collapsed; the
  shadow pass) with and without that light, each fighter alone in a flat colour with the state's stage in front of it where
  the stage hides it (a few: 1003 P2 about 115 of its 17,600 pixels, 750 P1 about 90; an edge pixel mixing a fighter with the
  stage counts for neither side; the stage stands on the state's own node-stream outputs: `extract --a4-dir` reads, at the
  file offsets of the a4 file whose footer the stage file's model blob holds (`stage_capture.layout`, `a4_parse.node_streams`),
  every node's world matrix and weight word and every matrix array's current element and elements (`stage_nodes`), and
  `render_state.gd` puts them in a `StageAnim` and applies it) and each fighter pixel's view depth [C, 2026-11-28: the stage
  covers 8 .. 268 fighter pixels of a state's 10,000 .. 87,000 on the previous array; corrected: at its node rest matrices,
  every node drawn, 0102's hidden nodes (weight 0 in the state: 41 .. 45 of them, among them the skinned node_0124, a blended
  sheet over half the picture) covered the whole picture of states 198 and 370, which compared nothing; they now compare
  both fighters (198 P1 fit 9.0 on 9,324 pixels, P2 250 pixels at both fighters' placement; 370 fits 5.1 / 7.1); the
  state's node matrices are the state's frame's and the picture the frame before, so the nodes that moved between the two
  stand where the picture's frame drew them: C state, 2026-11-28, `It is the frame before`, below; corrected: L, the state's
  matrices for every node]; `compare` places each fighter on the state's picture
  (`Screenshot.png`) on its own (the flat pictures cut it out) without the picture's overlays (white texts and sparks grown
  by 9 pixels, and the game's effects where they stand in front of the fighters, below).  **The picture shows each fighter
  on its previous array** (`+0xb98`): each fighter's ring of three arrays turns on its own, so the two current arrays differ
  in 9 of 12 states, and the previous ones fit best (the test checks it on every fighter whose red it compares).
  **It is the frame before the state's, lit with that frame's blocks** [C state, 2026-11-27]: the VU1 packet buffers
  alternate frame by frame and a state holds two frames' lit fighter packets (`formats/root-a4.md` 4.1 "Into VU1": one
  UNPACK of 19 qwords a lit node, its model-view-projection, its light matrix = the block's directions in the node's frame,
  its four colours = block x the material's diffuse, its ambient): the picture's, on each fighter's previous array and the
  render context's current camera buffer (`+0x448`, the one its pointers name), and the newest frame's, on the current
  arrays and the other buffer, lit with the state's evaluated blocks.  In all twelve states every fighter packet is one of
  the two (49 .. 70 a frame, the same number in both), 1003 too [C; corrected: "1003 fits the other buffer better", L].
  `tools/light_packets.py` pairs the two frames' packets node by node and recovers the picture's blocks from the state's
  (`picture_blocks`: directions, colours, ambient, program 1's fourth slot, program 2's specular colour and, through the
  half vector's inverse, its direction); run back from the picture's frame to the newest, the recovery returns the state's
  blocks within 2e-7 in all twelve states (the method's error).  **The stage's nodes** [C state, 2026-11-28]: a stage
  block sends its node's world x the frame's view-projection (no scene matrix) at VU1 0x1ad, in the lit layout's UNPACK or
  an unlit one of 15 qwords (`0x6c0f81ad`), each frame's packets in its own buffer, among the packets only that frame can
  have drawn (its fighter packets, and the stage packets equal to a node's world x that frame's VP alone).  The newest
  frame's equal the state's node worlds x the newest camera (30 .. 59 nodes drawn a state); the picture's frame drew most of
  them at the same worlds and the rest elsewhere: 3 .. 10 nodes of 0020 a state (turning parts, rows 1.3e-4 .. 5.2e-3 off,
  translations 0.042 at most), 12 .. 16 of 0102 (the rocking ships: every node of one world moved as one, rows 5.5e-4 ..
  1.9e-3, translations 1e-3 .. 0.044), each node's blocks at one matrix.  `light_packets.picture_nodes` finds them (the
  newest frame's nodes whose world x the picture's VP no packet of the picture's buffer holds, the nearest packet matrix of
  that buffer within 0.01 / 0.1, nearest pairs first, a world group once) and the extract keeps their worlds (`stage_nodes`
  `picture`), which `render_state.gd` puts on the stage (and `tests/test_stage_tex.gd` its sea blocks: the two ranking
  states, without fighters, 14 / 15 nodes moved, the ships and the sea's nodes 72 / 74 / 75 of their world, and the sea's
  blocks still in and out of view as the game drew them); of all 21 states one node found none, 912's node 73 (world 23104):
  its second block's sphere is in view of the newest camera and out of view of the picture's (op 6, `stage-geometry.md`
  3.3), so the picture's frame did not draw it.  The fighters' comparison does not move: six states rendered with and
  without those worlds (198, 370, 759, 404, 476, 532) give the same pictures but 532's side pictures (34 stage pixels at a
  fighter's edge, counted for neither side) and the same fits and colours.  A pair whose first packet's directions are not the
  state's is another draw's packet of the same layout (one or two a side in six states, 0.9 and more off where the lit
  ones are 2e-7 at most) and is left out; 404 / 750 P2's specular words are in no pair and stay the state's.  The render
  takes those blocks (the extract's `picture_light`) [corrected: the state's blocks with the light scaled to the picture's
  frame, `_earlier`, and aimed from the drawn array, `_aimed`].  **The picture has 5 bits a channel**: every channel tops
  out at 248 and 46% of the values are multiples of 8: the frame's end copy, `(X + DIMX + 6) >> 3` (docs/05 3.5), which `compare` puts
  the port's colours through as its mean over the dither, `SHOWN` (2 for black, X + 1.75 between, 248 at the top) [C picture;
  corrected 2026-12-24: only the top was applied, so a port 1 .. 2 levels too bright read as equal].  **The game's effects** [C state]: the
  state's effect pool holds the effects' draw records (the newest frame's, a frame after the picture [L], below);
  `tools/draw_records.py` rasterizes them with the effect
  sets' textures through the other camera buffer (`fx_camera`: every visible sprite keeps that camera's w, written by its
  draw), the picture's frame from the game's own packets (below), and tests them against the port's fighters' depth in the GS's Z (`stage-geometry.md` 3.3 "The effects' depth": the
  records' depth scales and w biases), so the pixels where the game drew an effect in front of a fighter are left out.  Inferno's flames,
  which the port's pictures draw (`render_state.gd`'s `_flames_`), are no effect left out: their packets leave the mask and what they add
  goes onto the port's fighters and stage (`without_flames`, 2026-12-24; before, the flames before a fighter counted as his error).
  **Results** (`tools/test_state_capture.py`, `SC3_STATE_RENDER` with `SC3_A4_DIR`; 2026-12-22: 58 states, 46 of 24 stages, one or two an
  attract bout forced to the stage, at the bout's frames 300 and 900, and 4 more of 0750, `work/captures/states_stages`, and 8 states at strong hits,
  `states_strong`; each cell the mean difference on a side's pixels after its placement and mean colour are taken off / the
  largest of the three channels' median differences, in 8-bit levels; "-" a fighter off the screen or under the overlays; the share
  = the median of (game - without) / (port - without) on R over the pixels the strong hit's light reddens) [C picture]:

  | stage | frame 300: P1, P2, stage | frame 900: P1, P2, stage |
  |---|---|---|
  | 0014 | 2.8 / 2, 4.5 / 3, 2.4 / 2 | 2.2 / 2, 3.0 / 2, 3.0 / 2 |
  | 0021 | 2.8 / 2, 3.1 / 2, 2.6 / 2 | 5.0 / 2, 4.8 / 3, 2.7 / 2 |
  | 0028 | 2.8 / 2, 2.6 / 2, 2.9 / 2 | 3.1 / 3, 2.5 / 2, 3.2 / 2 |
  | 0074 | 2.8 / 2, 3.9 / 3, 3.0 / 2 | 3.2 / 2 (345 px), -, 2.7 / 2 |
  | 0102 | 3.0 / 2, 4.8 / 2, 2.3 / 2 | 3.0 / 2, 3.2 / 2, 2.8 / 2 |
  | 0130 | 3.0 / 2, 4.4 / 4 (199 px), 2.5 / 2 | 2.8 / 3 (118 px), 3.3 / 2, 2.7 / 2 |
  | 0202 | 3.0 / 2, 4.2 / 3, 2.6 / 2 | -, 3.4 / 2, 2.5 / 2 |
  | 0216 | 2.9 / 2, 3.3 / 2, 3.4 / 2 | 2.7 / 2, 5.5 / 3, 3.4 / 2 |
  | 0250 | 4.0 / 2, 3.5 / 2, 2.4 / 2 | 2.5 / 2, 3.7 / 2, 2.5 / 2 |
  | 0291 | 2.9 / 2, 3.2 / 3, 2.3 / 1 | 2.6 / 2, 2.3 / 2, 2.3 / 1 |
  | 0298 | 2.5 / 2, 2.6 / 2, 2.6 / 2 | 2.7 / 3, 2.7 / 2, 3.1 / 2 |
  | 0310 | 4.5 / 3, 2.7 / 2, 2.7 / 2 | 2.8 / 2, 2.7 / 3, 2.4 / 2 |
  | 0324 | 2.4 / 2, 5.2 / 2, 2.4 / 2 | not saved |
  | 0372 | 3.0 / 2, 2.7 / 2, 2.6 / 2 | 2.8 / 2, 2.4 / 2, 2.8 / 2 |
  | 0400 | 2.9 / 2, 2.4 / 2, 3.0 / 2 | 2.7 / 2, 2.4 / 2, 2.9 / 2 |
  | 0428 | 2.8 / 2, 2.5 / 2, 5.5 / 3 | not saved |
  | 0442 | 3.3 / 2, -, 2.4 / 2 | -, -, 2.4 / 2 |
  | 0449 | 4.2 / 3, 2.7 / 2, 2.5 / 1 | -, -, 2.8 / 2 |
  | 0564 | 5.7 / 3 (324 px), 3.2 / 2, 2.2 / 2 | -, -, 2.9 / 2 |
  | 0578 | 3.2 / 2, 4.0 / 3, 2.6 / 2 | 2.7 / 2, 4.4 / 3, 2.5 / 2 |
  | 0660 | 2.4 / 2, 2.9 / 2, 2.5 / 2 | 5.4 / 3 (185 px), 3.6 / 2, 2.9 / 2 |
  | 0674 | 3.2 / 2, 3.2 / 2, 2.8 / 2 | 2.8 / 2, 2.7 / 2, 2.5 / 2 |
  | 0750 | 3.4 / 2, 3.7 / 2, 2.3 / 0 | 2.4 / 2, 3.4 / 2, 2.4 / 0 |
  | 0792 | 5.4 / 3, 2.9 / 2, 2.9 / 2 | -, 3.3 / 2, 2.0 / 3 |

  | strong hit | P1 | P2 | stage | reddened pixels / share |
  |---|---|---|---|---|
  | 000305_d2 | 2.9 / 3 | 3.1 / 2 | 2.6 / 2 | - |
  | 000416_d6 | 4.6 / 3 | 3.8 / 2 | 2.8 / 2 | P1 352 / 1.01 |
  | 000485_d2 | 3.3 / 2 | 2.3 / 2 (240 px) | 4.0 / 3 | P1 244 / 1.00, P2 226 / 1.00 |
  | 000969_d6 | 3.6 / 2 | 4.6 / 3 | 2.5 / 2 | P1 257 / 1.00, P2 187 / 1.00 |
  | 001014_d10 | 3.5 / 3 (336 px) | 3.0 / 2 | 4.0 / 2 | P1 314 / 1.00, P2 499 / 1.00 |
  | 001056_d6 | 1.1 / 3 (3 px) | 2.6 / 2 | 3.4 / 2 | - |
  | 001072_d10 | 5.5 / 2 | 2.6 / 2 | 3.0 / 2 | P1 2068 / 1.00, P2 5079 / 1.00 |
  | 001388_d2 | 2.7 / 2 | 2.3 / 2 | 2.8 / 2 | P1 457 / 1.00, P2 12361 / 1.00 |

  Four more states of 0750, at frame 192 with its clouds in view (`s0750_192`): 6.0 / 3, 2.6 / 2, 2.5 / 1; at 600, 960 and 1200
  (`s0750b_*`): 2.6 / 2, 5.5 / 3, 2.4 / 0; 3.2 / 2, 2.7 / 2 (243 px), 2.4 / 0; 3.1 / 2, 5.0 / 2, 2.3 / 0.
  Every fighter fits best on its previous array.  The picture itself has 5 bits a channel, so 2 .. 3 of a median are its own step: every
  fighter's and every stage's median is 3 at most, but 4 on the 199 pixels of 0130's P2 at 300 and on the 118 of 0137's P2 at 900
  (62 states with 0137's and 0257's, all measured again on 2026-12-22 after the last changes of the renderer).  **A camera neither buffer holds any
  more** (0750 at 900: both were written over before the save): `light_packets.picture_viewproj` takes it from the packets, whose
  model-view-projections on the previous arrays give it [corrected 2026-12-22: "`camera_lost`", its medians 4 on both fighters, now 2; no
  state of the 58 has lost it].  0298 at 900, whose P1 behind Night Terror's wing had been
  8 / 5 / 3 levels (R / G / B) darker than the game's, was the length of the skinned normals (`model.md` 5.4 "The lit normal")
  [corrected 2026-12-22: "**Not explained** [open]", its medians 8, and "but for the three haze stages (0310, 0324, 0400)", up to 11].  The strong hit's red is 1.00 .. 1.02 of the
  port's.  What the measure had to learn for it (all [C state], 2026-12-22):
  * **The state's camera pointers can be late**: in `strong_000305_d2`, `strong_001388_d2` and `s0324_300` the save fell between
    the frame's last packets and the turn of the context's pointers (+0x448 / +0x44c / +0x454), which still name the newest
    frame's buffer; the picture's camera is the other buffer.  The packets say which (`light_packets.pointers_late`: the fighters'
    model-view-projections on the previous arrays), and the extract swaps the two.  Read as before, 305 fitted at 14.6 with medians
    of 33.
  * **The haze bends the picture** (0310, 0324, 0400): `state_capture.haze_packet` keeps the grid's packet of the picture's frame, the
    one before the task's newest, and `composite` draws it over the port's stage and fighters as the GS does (`glow_capture.haze`): 0310 at
    300 P2 9.9 / 11 -> 2.7 / 2, 0400's fighters 7.3 .. 9.7 / 5 .. 6 -> 2.4 .. 2.9 / 2.
  * **The stage has the picture's frame's light too**: `light_packets.picture_stage_light` recovers channel 0's block from the lit packets
    of the stage's nodes as `picture_blocks` does the fighters', and the brightness from the materials of full ambient (their
    packets hold it alone).  A strong hit's dimming moves the stage's brightness by up to 5 % a frame: `strong_000416_d6` 0.9199 in the picture, 0.8799 a frame on, its
    stage 4.1 / 4 -> 2.8 / 2.  A fighter whose packets do not tell its brightness keeps the newest (`kept`).
  * **The soft glow lies over the fighters too**, and it blurs the game's effects with the scene: `glowed` runs the glow's packet
    model on the port's scene with the effects' added colours, and `with_glow` adds what it changes to the fighters.
  * **Vertices written over since the picture**: where a packet of the picture's frame lost some (`lost`, below), nobody knows what it
    drew, so the newest frame's records join the mask (`effects`): 0310 at 900 P2's 5,554 pixels, half of them under a trail,
    13.3 / 11 -> 2,108 at 8.7 / 8 (the haze modelled: 2.7 / 3).
  * **The reset table's stale packets**: the packet buffers also hold older frames' packets that still point into the same
    table.  For the newest frame only the packets on its linked slots' chains count (`_chain`); of the picture's table nothing is
    linked any more, so its mask may hold a few older effects: it covers more, never less.
  * **A sprite's float colour is clamped to 0 .. 255 before the near fade** (0324's embers with alpha -0.05 go out with 0), and
    a sprite of draw types 3 and 5 with a corner outside the GS's coordinates 0 .. 4095 has no packet at all (0291's and 0298's
    fireflies and one of 0310's embers beside the eye).
  * **Some draws take the frame buffer as their texture** (the lens and the rings of 5015, below).

  The older measurements, on states that are gone (`states`, `states3`, `states_nt1`), follow as they were written; their numbers
  hold the port of their dates.  The first twelve, six and three states (2026-11-27 .. 12-06):
  (fit = the placed fighter's mean difference with each side's mean colour taken off, the share as above):

  | state | P1 fit | P1 red pixels / share | P2 fit | P2 red pixels / share |
  |---|---|---|---|---|
  | 307 | 8.9 | 473 / 1.00 | 4.2 | 7447 / 1.00 |
  | 476 | - (0 pixels) |  | 4.6 | 248 / 0.96 |
  | 532 | 14.2 | 4 / 0.79 | 6.5 | 2016 / 1.00 |
  | 798 | 18.1 | 1660 / 0.92 | 4.3 | 5931 / 1.00 |
  | 891 | 8.9 (56 pixels, placed) |  | 8.6 | 1545 / 1.00 |
  | 1003 | - (0 pixels) |  | 5.9 | 1146 / 1.00 |
  | 247 | 7.0 | 5249 / 1.00 | 11.5 | 4022 / 1.00 |
  | 404 | - (0 pixels) |  | 10.6 | 2 / 0.77 |
  | 563 | 7.1 | 98 / 1.06 | 13.1 (211 pixels, placed) | 1 / 1.59 |
  | 750 | 5.4 (249 pixels, placed) | 7 / 1.02 | 10.2 | 1740 / 0.93 |
  | 912 | 11.4 | 246 / 0.86 | 38.7 (3 pixels, placed; left out) | 3 / - |
  | 1245 | 11.3 |  | 12.8 (223 pixels, placed, nudged) | 171 / 1.00 |
  | 232 (Tira, `states3`) | 6.5 | 3 / 1.11 | 14.0 | 704 / 1.00 |
  | 450 | 13.7 | 15 / 0.59 | 17.2 | 24 / 0.90 |
  | 574 | - (0 pixels) |  | 10.3 | 502 / 0.94 |
  | 928 | 9.8 (29 pixels, placed) | 11 / 1.06 | 14.5 (452 pixels, placed) | 106 / 1.00 |
  | 1211 | 15.0 | 1237 / 1.00 | 10.3 | 2994 / 1.00 |
  | 1316 | 13.5 | 27 / 0.83 | 6.8 | 1632 / 1.00 |

  (2026-11-28, with the picture's frame from its packets, the picture's camera and the fighters' textures without mip levels,
  `formats/model.md` 2.2 "Texture filter"; the sum of the fits 354.0 -> 358.7 against Godot's mipmaps, the red shares of
  247 P1 0.99 -> 1.00 and 1211 P1 0.98 -> 1.00.)  **The attract's PROFILE panel** [C code + state, 2026-11-28]: six of
  the states (750, 798, 891, 912, 928, 1003) show the attract's profile panel over the bout (`09` 9.1 "The PROFILE panel":
  the name, a line, the reading and three rows of labels and values, sliding in and out); the extract reads its task off
  the state (`state_capture.profile_panel`: the task whose update is B03 0x1eb8d8, or PROFILEK's 0x1ebed0, its id, state, slides
  and the language byte) and `panel_mask` leaves the boxes its texts cover at those slides out like the other overlays.  Before, the panel's
  white texts and line counted as the fighters' pixels [corrected: "912 P2 (median R 15) and 1245 P2 (G 14.5) fail, each
  about 250 pixels left at the fringes of the white overlays (their own white clothes)"]: 912 P2 stood behind the name (262
  pixels, fit 24.7); without the panel 3 pixels are left, beside it at P1's cape's edge (the port's P2 where the game shows
  the cape), whose fit at both fighters' placement, 38.7, is over `FIT_MAX`: left out.  750 P2 had 136 of its reddened
  pixels under the panel's rows, the game's text over them: its red share 0.98 -> 0.93 (medians [1, 2, 3] -> [3, 3, 4]);
  912 P1 521 -> 246 reddened pixels (1.00 -> 0.86); 891 P1 and 1003 P1 had been fitted on the panel (fits 5.9 / 15.8): 56
  pixels placed and none; 928 P2 keeps 452 pixels, placed.  **The nudge** [C picture, 2026-11-28]: a placed fighter
  of at least `NUDGE_PIXELS` (100) pixels keeps both fighters' scale and moves the offset by up to `NUDGE_MAX`, one picture
  pixel, in steps of 0.5 and 0.25, to fit its own pixels (`state_capture.nudge`; fewer pixels cannot fit two parameters
  either).  1245 P2 (no panel; 244 -> 223 pixels at the new offset) fits 0.75 pixel left of both fighters' offset, (319.25,
  239.75), and its medians go [6, 14.5, 11] -> [2, 7, 5]; the other placed sides keep both fighters' offset.
  The last six (2026-11-28) are Tira against Tira on stage 20 (`state_capture.py capture --fighters 0x23,0x23 --force 20`,
  `work/captures/states3`): her rings' subtracting shadow volumes (`05` 3 "Shadows") on both sides; the three fighters with
  more than 1000 reddened pixels show 0.98 .. 1.00 of the port's red [C state].

  (2026-11-28, with the port's frame buffer in the GS's values, `05` 3.5 "The frame buffer's values".)  On the ten fighters
  with more than 1000 reddened pixels the game shows 0.92 .. 1.00 of the red the port's light adds, 750 P2 and 891 P2
  included [C picture] (nine since the PROFILE panel is left out, above: 0.92 .. 1.00, 750 P2 0.93).  **750 P2 (Rock)**: 881 of its reddened pixels lie on his cape's
  lower fringe (a5 0050 draw 55, texture +0x2290, blended, op 1 arg 0x41: table 2's B 27, drawn on both sides), seen from
  behind over his back; the 0x40 rule had culled that draw, so the fringe's back was not drawn and its pixels, dark skin
  (53, 22, 19) without it, were not reddened (1,450 pixels, 0.97).  Two layers of the band overlap there (its pixels blended
  are redder than either drawn alone), and the port showed (144, 90, 79) against the game's (124, 75, 66) (the share 0.74)
  while Godot blended them in linear values; the GS blends its 8-bit values (as the 0102 seas, `stage-geometry.md` 4.1
  "Frame background") [C picture, 2026-11-28]: since every shader writes the frame buffer's values and `GammaFrame` decodes
  the frame once after the transparent pass, 750 P2's reddened medians go [8, 4, 4] / share 0.84 -> [2, 2, 3] / 0.97 ([3, 3, 4] / 0.93 without the panel's pixels),
  891 P2's [-5, -4, -3] / 1.13 -> [0, 1, 0] / 1.00 (the shared light slot below was not its cause: it is compared again), and
  25 of the 33 fits of the eighteen states come closer, 3 stay (the sum 367.9 -> 353.5; 476 P2 7.3 -> 4.6, 891 P2 11.1 ->
  8.8, 1245 P1 13.9 -> 11.3, 574 P2 12.3 -> 10.3); 798 P1 goes 14.1 -> 17.0 (its non-red pixels, already brighter than the
  game's, gain on each channel: its additive layers add more in the GS's values) and 1245 P2 (242 pixels, placed) 12.9 ->
  16.4 [corrected: "750 P2 is open", "891 P2's red is not compared (its slot shared with a fresh effect light)"].
  Not the cause of 750's difference before: the cull (no cull on
  any of his materials: the same 2137 pixels, 0.85), his springs or his helper bones from the neighbouring matrix arrays
  (the springs: fit 44.5 / 29.0; the kind-7 aims from the older array pass 750 but break the others, 563 P2 13.4 -> 53.5,
  247 P2 11.6 -> 19.3), the shadows (the state's 36 volumes equal the port's; they darken elsewhere), the whole fighter's
  array (ages 0 / 2: fit 27.1 / 43.7). every fighter that fits within 16 is compared on all its pixels, and a fighter with fewer than 500 pixels
  outside the overlays (`FIT_PIXELS`), which cannot place the frame on its own, is measured at the placement of both fighters'
  pixels ("placed"): every side's median differences are within 13 a channel (912 P2's 3 pixels beside the PROFILE panel
  are left out over `FIT_MAX` 25, as a side that fits that badly on its own placement) [C picture, 2026-11-27; 2026-11-28
  the panel left out and the nudge, above].  **The strong light's
  slot** [C code: `EffectLights` gives it group 2, `+0x58`]: the evaluation adds the lights of a group into its slot's main
  light (`StageLights._slots`), so the strong light lands in slot 2 (block `+0x80`) with any other light of group 2; in 891
  (P1 (4.59, 2.81, 0)), 798 P2 and 532 P2 such a light shares it, and the "without" picture drops slot 2 on every channel
  with a strong light (`render_state.gd` `_without_strong`) [corrected: it dropped the colours of the strong light's hue only,
  which found no slot on those sides, so they had no reddened pixels and "891's red share is not measured (its sides'
  reddened pixels sit under the masked effects)"]; 891 P1's slot reddens none of its 552 compared pixels.  With the shadow
  pass, the picture's blocks and the layers' draw order the former outliers fit: 532 P2 (Astaroth) 18.9 -> 6.1 (his legs'
  uniform 0.55 was the shadow pass, `05` 3 "Shadows", the rest his shin's fur fringe, a blended draw that End darkens too
  [C state 532: the game shows 0.53 .. 0.56 of the port's unshaded fringe, the mask's levels 1 .. 3 on 242 of its 292 pixels,
  `05` 3 "Shadows"; the old reading "his shin fur flaps, which no volume covers" was L]), 798 P2 23.4 -> 4.9, 247 P1 17.7 -> 6.7, 1003 P1 23.2 -> 15.8
  (the shadow volume over its hip took the newest frame's eased values; `ShadowState.volumes` steps them back to the picture's
  frame), 750 P2 between 11.9 and 12.3 from one load to the next -> 11.88 every time (`formats/model.md` 2.2 "Draw order"); the
  states the effects covered (750, 404, 891) compare now that the effects are masked by their records.  **The draw sections'
  late layers** (`formats/model.md` 2.2 "Draw sections": a fighter's blended draws of the sections 1 / 2 without z writes,
  after the stage) [C state, 2026-11-27]: against the same pictures with those layers drawn with the depth pre-pass, the
  pixels that change come closer to the game (mean |game - port| on R: 307 P2 138 -> 72 over 17 pixels, 532 P2 33 -> 12 over
  38, 798 P2 36 -> 28 over 182); the fits above move by up to 0.35 (307 P2 4.37 -> 4.52, 532 P2 5.64 -> 5.78, 798 P2 4.85 ->
  5.00, 891 P1 7.86 -> 7.70, 891 P2 10.82 -> 11.17, 1003 P2 6.22 -> 6.29) with the fighters' masks: the port picture's alpha
  (where `place` counts a fighter pixel, alpha 255) changes on 64 .. 214 pixels at the layers' semi-transparent edges, which
  enter or leave the measured set.
  **The draw records are the newest frame's** [L; corrected: "the state's effect pool holds the picture's effects' draw
  records"]: their sprites keep the other camera buffer's w, the newest frame's, and 891's hit glow (sprite class 0x2,
  constant size and alpha, a flip-book of the fx sprite 2 whose cell is (int) (8 x channel 5)) is 2 frames old in the state
  (its life channel 71.83 = 100 - 2 x 14.08 at the life scale 0.071) with cell 2 in its record, so the picture drew it with
  cell 1, whose halo is brighter (radius 24 .. 40 texels: 42 levels against 32).  **The picture's frame is the game's own packets** [C code + the eighteen states, 2026-11-28; corrected: the
  sprites, pieces, ribbons and trails "taken back to the picture's frame" from the newest frame's records (`rewind`,
  `rewind_piece`, `rewind_ribbon`, `rewind_trail`), and "Not rewound: a trail at its full point count while its time runs
  (12 of the 18 states' 20 trails) and 750's follow / jitter ribbon; their masks stay the newest frame's"]: the effects build
  their GS packets in the scratchpad (FUN_0010f388) and send them to one of two alternating main-RAM buffers, each chained
  through its own ordering table of 8192 DMA-next slots (B03 0x746200 and 0x766240).  The newest frame's table is linked
  (43 .. 137 slots in use); the other one is already reset for the next frame (its first slot alone points on) and its
  packets, the picture's frame's, are still in memory.  `draw_records.picture_strips` finds them: FUN_00113388's chunks (at
  most 156 vertices, each next chunk repeating the last two; the texture's registers by a DMA ref to the set's descriptor
  or in a DMA cnt, DMA cnt 3 [A+D ALPHA_2 = header +0 (0x2a when 0), a UV filler], DMA next to its slot [GIF PACKED, NREG 3
  ST / RGBAQ / XYZF2, PRIM header +0xb | 0x54, 0x254 in context 2], per vertex s / w, t / w, 1 / w, the colour x 128 as
  bytes, ftoi4 x / y, Z << 4 and ADC at bit 15) and FUN_00110d30's sprites (the texture's registers, DMA next QWC 13 [GIF
  PACKED, NLOOP 1, NREG 12: NOP, NOP, A+D ALPHA_2, RGBAQ, ST / XYZF2 of the four corners]); a context-1 draw (the stage's
  textures of the floor dust) blends by its descriptor's ALPHA_1 (0x44).  **Its texture is a descriptor of the stage file's
  texture pack** [C: the 21 states, 2026-11-28; corrected: "drawn untextured"]: the DMA ref of a context-1 packet and the draw
  header's +0x14 of those records (+0x1c 1: a descriptor) point into the stage file's model blob (B03 0x4196b8 = A10
  DAT_00419cb8, its header words absolute: word 9 the texture pack, word 13 the footer, `a4_parse.parse_header`), at the
  descriptors the effect objects of types 32..43 hand the dust (`stage-geometry.md` 3.1; 0358: descriptors 1 (PSMT8, the
  smoke sprites) and 2 (PSMT4, the triangles)), their bytes the file's but TBP / CBP moved by the slot's base (+0x200 blocks
  on 0358).  `draw_records.stage_file` / `stage_texture` give them as ['stage', offset in the blob], `load_stage_pack` decodes
  them from the a4 file whose footer holds the extract's stamp (`state_capture.py compare --a4-dir`, SC3_A4_DIR): every
  record (39 .. 52 a state on 0358, 8 .. 15 on 0102, untextured before) and every context-1 packet draws textured
  (`test_every_draw_has_its_texture`), but for packets the next frame's packets wrote into: 476's one sprite (its A+D slot
  holds a descriptor's GIF tag and chunk tags follow; no longer taken, the slot must be ALPHA_2's) and one chunk each of 532
  and 404 (vertices where its texture prologue's DMA tag was: `torn`, its texture unknown).  The fighters' comparison measures
  a few more pixels with the textured masks (307 P1 1001 -> 1056, 1211 P2 8259 -> 8414), the medians as before.  Every packet of the newest table is a record's
  (278 sprites: corners within the ftoi4 step, Z within 1, the colour bytes equal; `test_the_newest_sprite_packets_are_the_records`),
  so `picture(back=True)` (`state_capture.py compare`) draws the reset table's packets as the GS took them, but for
  vertices written over since.  **A chunk's vertices written over since the picture** [C code + the 25 states,
  2026-12-06; corrected: every vertex of the reset table's chunks drawn "as the GS took them"]: FUN_00113388 writes a vertex
  it draws as ST = (s / w, t / w, 1 / w, 0) (`vsubw.w`) with w at least 0.08 (`$f18` = 0x3da3d70a), the colour `vftoi0`
  within 0 .. 255 (vf25 / vf26, B03 0x391f80), x / y below 0x10000 (the guard band's PPACH test) and XYZF2's fourth word 0 or
  ADC (vf24.w = 0x8000) (B03 0x1134f0 .. 0x113538, the loops 0x1136f8 .. 0x1137c8 and 0x113800 .. 0x1138e8); a vertex it kills
  is written otherwise (behind the near plane s / t unscaled, the colour as floats, the vertex before's XYZF2: 750's trail),
  but it kills the next two as well, so no triangle the GS draws holds one.  In the four states of `states_nt1` (Night Terror
  against Yoshimitsu on stage 20) packets written since (DMA next tags, GIF A+D tags and A+D writes of XYOFFSET_2,
  SCISSOR_2, FRAME_2, ZBUF_2, TEXA, TEXFLUSH, ALPHA_2: the same sequence of words in each state; the next frame's [L], not
  on the reset table's chain, which holds its first packet alone) lie inside 22 of the reset table's chunks (the glare's
  strips, fx sprite 14's chunks, six three-vertex dust chunks of 1448), between vertices left whole.  `draw_records.drawn_vertex` tells a vertex that is not FUN_00113388's for a drawn one, and `picture(back=True)`
  draws no triangle that holds one (`lost`: 13 / 172 / 240 / 221 triangles in 607 / 978 / 1227 / 1448; in the 21 older
  states only the triangle of 532's and of 404's torn chunk; 648 of the 25 states' 31,530 chunk triangles).  Drawn before, a GIF tag in an ST slot
  gave t / q = 1.3e15 and a DMA tag in XYZF2 a vertex at frame x -1728, and `_raster`'s integer cast of the UVs overflowed
  (GameStates under `-W error`; `test_vertices_the_next_frame_wrote_over_draw_nothing`).  What the picture drew there is lost
  with them; a vertex of foreign words that meets every test would still be drawn [H: none seen].  The step-back
  rebuilds stay as checks of the port's model against them: every shock wave piece (96) and weapon trail (24 of 24, for a
  trail at its full count one of its candidates) of the 21 states (the 18 and 0102's three) and every ribbon (71: the
  picture's view bit for bit in every state, below) equal the picture's chunks per vertex (x / y within the ftoi4 step, Z within 1, colour
  within 1; `test_the_rewinds_are_the_pictures_packets`); the sprites' step back is gone (it lost the particles that died
  this frame).  **A jittered ribbon** (flags 0x4000, or 0x10000 under 0x8000) [C: 0102 / 198, 2026-11-28; corrected: "the
  eight corners of the jitter's cube", one shift for every particle, which matched no strip (3.2 px off at the best)]: each
  particle's old head moves by its own draw of the generator anywhere in the cube, so the state alone has no frame before;
  `draw_records.ribbon_fit` fits each particle's shift on its own vertices of the picture's strip (x / y and Z in their
  steps; Gauss-Newton from the centre and the half corners): 198's three particles at (0.17, 0.70, -0.61), (0.63, -0.38,
  -0.30), (0.63, -0.63, 0.05) of the half range 0.16 draw the strip within the ftoi4 step and Z 1.  That strip also holds a
  fourth particle past the state's three: the oldest, which died in this frame's step (its record gone); the check takes the
  live particles' blocks first (`_strip_with_dead`).  **A lost oldest point** [C: 0102 / 750, 2026-11-28; corrected: "a
  particle under 16 frames old still holds [the spawn point] in ring[h + 15]", which under a jitter holds at 14 frames
  only]: the spawn fills the 16 slots and each step writes one, so at age a the ring keeps 15 - a exact copies of the spawn
  point behind the jittered one at ring[h + a] (the first step's old head); the frame before's oldest point (ring[h] then)
  is gone at 16 frames, and at 15 under a jitter (its one copy left jittered, within the cube of ring[h + 15])
  (`draw_records.ribbon_ages` / `lost_oldest`).  `ribbon_fit` then fits that point with the particle's shift (from the
  frame before's last segment carried on, `oldest_guess`): 750's ribbon (flags 0x100c009, k 0) of five particles 4, 14, 15,
  16 and 17 frames old, three of them with lost points, draws the picture's strip with every vertex in its cell.  The plain
  least squares centre each vertex on its truncated value and left 16's tail 1.26 steps off; the descent on the cells'
  centres and then on the distance outside the cells (`_fit_cells`) puts every vertex inside.  **A held head** [C: 0102 /
  759, 2026-11-28] (flags 0x400000 with 0x2000 and the head at 1): 0x2000 is set when `new` would be 0, the frame after the
  head reached 1, so the head stood at 1 the frame before too and the ring is the frame before's but for ring[0] = ring[1]
  + k F dt, this frame's draw k (0.6 .. 1) of the array's force (only its y in 0102's class); `draw_records.held_fit` fits
  the ratio of the frame before's k to this one's (within 0.6 .. 1 / 0.6) on the strip's tail: 759's two ribbons, 34 frames
  old, at 0.99 and 1.01, their strips from slot 1 the picture's but for their last segments before.  One of the two strips
  carries a particle that died in this frame's step drawn first (the dead particle sits where the array's list had it:
  each particle draws its own life), and its draw of 188 vertices is cut into chunks of 156 and 34 (`draw_records.chunks`),
  so the check joins a draw's chunks by their two repeated vertices (`_draws`) and places the live particles' strips among
  the dead ones in their order (`_placements`).  **A frozen trail** (flags 8) whose time had run out when the step
  began keeps its band while its sampler goes on (0102 / 759: the sampler 5 slots on), so its records are not the rings'
  band; the rebuild check leaves it out (`trail_kept`), the rewind takes the band as it is.  A frozen **ribbon** (modes 2 / 3) keeps its
  curve alone: its sides are turned to the camera anew every frame, also 42 and 24 frames after its freeze, when the sampler's 16 points have
  all been written over (`trail_overwritten`, `trail_curve`: `c_beam_1`, `c_tear_stain_0` of `states_commands`, records and packets equal)
  [C state, 2026-12-24].  **A held trail** (flags 0x10, the eye
  ribbons: 14 points, no time taken off) and **a natural one** (flags 1) rewind as the others do [C state, 2026-12-22; corrected: both were
  left out]: the 41 eye ribbons of the 58 states a frame back, at their full count, are the picture's packets.  **A sprite started anew after
  the frame's draws** (a stage's drops, a hit's sparks) has a record of no packet: the draw writes each record's w into its offset's w
  (`+0x1c`), and that one's place has another (`draw_records.sprite_moved`; 10 of the 58 states' records against 949 with their packet).
  The draw records: a default emitter's record k is particle k of its array's chain (the array's `+0x2c` names the emitter
  task; position = ring[head], half `+0x180`, scales = channels 1 / 2, turn = channel 4, cell = the variant's first + (int)
  (cells x channel 5), alpha = channel 6 x the colour's), and the array's update moves the head down one slot a frame (head
  = -age & 15 from 0 at the spawn) [C code].  With the glow a frame back 891 P2's
  red goes from 1717 pixels at [-8, -5, -4] / 1.22 to 1487 at [-6, -4, -3] / 1.17 (1633 at [-5, -4, -3] / 1.13 with the draw
  sections' late layers, below): its slot 2 holds the strong light and the light of a second hit two frames
  earlier (the picture's block 5.71 R, the state's 5.23; every node's packet the same block to 2.5e-7), and the game showed
  -10 on R in the 449 reddened pixels under that hit's glow's faint quad (texels (3, 2, 1): its own add, and the
  unreddened pixels there match without it, [-2, 0, 1]) and -4 / 1.09 in the other 1038.  The cause was Godot's linear
  blends: with the frame buffer in the GS's values (`05` 3.5) it shows [0, 1, 0] / 1.00 on 1680 pixels and is compared
  [C picture, 2026-11-28; corrected: "not compared (`SHARED_SLOT`) ... the cause is not found", H].
  **The picture's camera** [C: the 21 states, 2026-11-28; corrected: the context's view word, then "No matrix of EE RAM
  gives those five view-projections ... counted, not checked"]: the current camera buffer's view-projection (+0x448) is its
  view x projection as the VU0 multiplies them (each product and sum truncated, `draw_records.vu_product`) bit for bit in 16
  states; in 247 / 404 / 532 / 798 / 1211 the view word (+0x44c) already holds the next frame's view (the other buffer's)
  while the view-projection is still the picture's (13 .. 44 apart: every strip 0.5 .. 2.3 px off through the view word, on
  the packets through the view-projection).  One camera buffer's second view (+0x80; `state_capture.CTX_ROT`) keeps the
  picture's rotation rows: with them `vu_product` gives the view-projection's rows 0 .. 2 bit for bit (buffer +0 in 247 /
  532 / 798, +0x1c0 in 404 / 1211; in the other 16 states both buffers' +0x80 rotation rows equal the view's).  Its row 3
  is not the picture's translation; the view-projection fixes that only up to a run of float32 steps (6 .. 413 a
  component: a step of tx or ty below the truncation of tz x 2048 is lost), tz being its w.  Any of them gives the
  view-projection bit for bit, so the extract's `picture_view` (`draw_records.picture_view`) is the view word where it
  gives the view-projection, else that rotation with the translation of the run nearest the float64 solve (within one step
  of it in the five), else viewproj x proj^-1 (within about 1e-6, `picture_view_exact` false: no state now).  The 15
  camera-frame ribbons of the five, which need the view bit for bit (their sides normalise steps of a few ulps), equal the
  picture's chunks on every view of the run tried (271 ribbon and view pairs); the true translation within the run stays unknown and
  changes nothing measured (the nine fighters' fits sum 97.63 on the float64 view, 97.61 on this one).  `render_state.gd`'s fighters and shadows, the light recovery's eye (`light_packets`) and the overlays'
  projection (`frame_point`) take `picture_view`: the picture's fighter packets of those five (49 .. 70 lit nodes each) carry
  the MVP = the previous array's slot x the view-projection (`light_packets.owned`), and none matches the view word x the
  projection [C packets, 2026-11-28].  Against the view word the fits of their nine fighters move both ways (sum 98.2 ->
  96.7: 798 P1 20.2 -> 18.0, 247 P2 12.3 -> 11.5, 532 P1 12.2 -> 13.6): the fit's placement takes up most of a camera's
  small change.
  **The sprites' near fade and the biased loop** [C disassembly + packets, 2026-11-28; corrected: "Not ported: ... the
  renderers' near fade"]: FUN_00110d30's unbiased loop multiplies a float colour's alpha, after its clamp to 255 (`vmini`
  by 0x391f80), by w below w = 1 (B03 0x110f60 `vmulx.w vf1,vf1,vf2`, vf2.x = w; FUN_001167e0's at 0x116a34; FUN_00112028,
  draw type 3, has none): 798's sprite at w 0.938 has alpha 56 where its record gives 59.7.  **Draw type 3's packet** [C code + state,
  2026-12-22]: FUN_00112028's records are type 5's, but a sprite is not turned (axis-aligned on the screen) and goes out as one
  GS sprite of two corners: 7 qwords, REGS 0x42421e = A+D (ALPHA_2), RGBAQ, ST, XYZF top left, ST, XYZF bottom right, one Z.
  On `s0428_300` the hit's sparks (task 0x797d80, fx sprite 7, 15 records, 10 shown) equal their packets within 1/16 pixel and
  one Z step, but for one record at alpha 0 that was shown again after the frame's draws (its w word is older than its place).
  `tools/draw_records.py` draws the type since then (`WORLD_SPRITES`, `picture_strips`); before, the sparks counted as fighter
  or stage pixels in the comparison with the pictures.  Its loop with +0x1f set (the
  weapon glare's flash) leaves the context's aspect factors +0x388 / +0x38c (1.1, 1.0267) out of the corners (0x111508 ..
  0x111510 against 0x111104 / 0x111108): 476's flash packet is 1 / 1.1 x 1 / 1.0267 of the quad with them.  Both are
  ported (`StageFx.billboards`' `near_fade` for the sprite system, the floor dust and the spark mesh, not the inhale's draw
  type 3; `WeaponGlare.flash_quads`; `GsDepth.CONTEXT_ASPECT` / `NEAR_FADE`).  On 1003 P1 (1005 pixels, fit 15.7, medians [11, 7, 5]) the picture's
  packets as the mask leave the numbers as they were, and so does the texture without mip levels (15.8, [10, 7, 5];
  the fur's pattern sharper, as in the game): its differences lie on the fur texture's detail and the legs' outline, of
  both signs [C picture; the cause H: the pose's sub-pixel placement against the sharp texture (the fit's 2D placement);
  corrected: "the texture's sampling", H, now ported (`formats/model.md` 2.2 "Texture filter"); corrected: "the residual is the ribbons'", L;
  earlier "the newest frame's shock-wave pieces (fx sprite 42) and the glare touch it", L, and "darker than the game within
  about 11 picture pixels of the effects' mask", H].  **The
  attract draws the costume weapon** although the fighter's `+0x235a` reads 7 (`04` 2.2.2: the CHAR file's chunk 9 builds
  the weapon and `+0x235a` takes the last WEAP-file index); with it the fits of 307 / 1245 fall from 21.6 / 69.8 to 11.2 /
  14.8 [C picture].  The save state's VRAM (`GS.bin`: a 509-byte header, then the 4 MB) sets both FRAME registers to FBP 0,
  PSMCT32, 640 wide, alpha written; PCSX2x6's hardware renderer keeps the frame buffers on the GPU, so its local memory holds
  them black.  The older render at a fixed 60 fps (`docs/samples/remake/viewer_0008_stage0102_strong_light_game_vs_port.png`)
  shows the same, by eye.
**The rest of the check** [C capture, 2026-12-24; corrected: these four stood as "not checked"].  A light that follows the 1010 point stands
on the point of its own frame: 103 of 118 light-frames equal the point read with the pool, the other 15 were read a step apart, and
the captures taken since read the point with the effects (`point`).  The spark mesh's 26 bounces (`effect_mesh1.json`: `capture --pads
tools/pad_scenarios.json:auto_break`, and `aura_held1.json`) keep to `r x 0.875 + 0.25` with r a whole number of 1 / 32768, x 0.8 on the turn and
the floor of the stage's table under each (`SC3_EFFECT_STAGE`, 0400).  A new wave: "Timing" above.  Kind 5's lights, with their hue drift, are never made in
the arcade: the direct calls of FUN_00204860 pass the kinds 0, 1, 2 and 4, and the scripts' 1011 only 0 (1156 calls) and 1 (24) [C code, C data].
The task pool never runs out in the arcade: its 512 nodes are given out last freed first (`sc3_task_create` takes the head `+0x14`, FUN_00128ed8
puts a freed one there), so a node whose task table `+0x4c` is still 0 was never needed since the start: 225 or more stand untouched in each of 145 save
states (attract, Standard, versus, the select, every forced effect command); at most 232 tasks live at once [C code, C state].

**A texture's own alpha** [C data, 2026-12-24]: every sprite of the effect sets a2/0000 and a2/0006 has GS alpha of at most 0x80 (TCC 1, MODULATE), so
none scales As above the vertex alpha; 0x21, 0x2a and 0x30 hold 0x80 on every texel, their As is the vertex alpha [corrected: 0x2a's scale L / H].

**Trail colours** (FUN_00216280 [0x216768], flags bit 1, command 45's value `+0x3b80`, read again when it changes): -1
-> index 0 else bit 0x4000 cleared; with bit 0x4000 and value 19 (`+0x259a`) = 4 the "charged" look (index 10, colour
record 3, alpha 0xc1, a sprite trail FUN_00213500(0.4, ...) and FUN_002131f8 on the slot's bone set, sound 0x51); else
the index minus 16 when above 15, colour record 0 / 1 (flags bit 2) below 4, 2 below 6, else 4, a sprite trail from 8
on (FUN_00213500(1.0, set, 2, 0xe, 0x80, 0x100100)), and table index + 1.  Bone sets: 0x4428d8 (fighter resource 0x1b:
0x442948, 0x23: 0x4429b8; resources 0xb / 0x4b turn set 0x17 into 0x1f).  Brightness 0x4427f8 (flags bit 2: 0x442828)
= .8, 1, 1.2, 1.4, 1.6, .7, .8 .. .8, .5 / .8, .81, .82, .83, .84, .7, .8 .. .8, .5; scale 0x442858 = 1, 1, 1, 1, 1, .6,
.5, .6, .5, .4, 1; colour records 0x442888 (16 bytes each).  These are the "hit colour" tables of section 5's trails
[corrected: not the HIT COLOR option's].  Unreachable in the game [C disasm, 2026-11-26]: the trail start FUN_002178f8's
flags argument (t2) is zero at both of sc3_cmd_exec's calls (1000 / 1024 at B03 0x1765c4, 1004 at 0x17855c) and 0x10 at
the standing effects' (eye trails), so no trail ever has flags bit 1 and FUN_00216280 never runs; not ported.

**Stun aura** FUN_00210568 [0x210a50] (per side, 0x528500 + 0x18 side: the level shown, three group handles, a frame count,
the light handle; run by the sprite system's root task FUN_002103e0 for both fighters every frame but while
FUN_001997d8(0x419754)) by value 19 (section 5 "Quads", `09` 3.1) [C code, 2026-11-26]: a new level releases the three groups
(FUN_00210530: flags 0x80000 / 0x100 cleared, so they run out; 0x100000 stays), fades the light (FUN_00204820) and restarts
the count.  Levels 1 / 2 / 3 (colour code 0x78 / 0x48 / 0x38), on the first frame: the 1010 follow point on slot 0x17, an
effect light at it (FUN_00204860: life -5, held until faded, kind 2, the fighter; its end clears the handle), 16 particles
a bone of class 0x18 (time 2, alpha 0.6) and 3 of class 0x3d (time 6, alpha 0.7) on set 9, both endless (flags 0x100100);
then one class-0x31 streak a bone at a time (time 16, alpha 0.8 / 0.4 / 0.4, held: 0x180000), each releasing the last:
level 1 the sets 0x60, 0x5f, 0x5e, 0xe, 2, 0x5b, 0x5c at frames 0, 3 .. 18, level 2 0x5e, 0xe, 2, 0x5b, 0x5c at 0, 8 .. 32,
level 3 0x60 / 0x5f at 2 / 10; the last one stays held.  Levels 4 / 5 / 6, the same colours, on the first frame only: a
streak on the set of the s16 table B03 0x439d50 [0x43a350] by resource id (64 entries; the resources from 64 read the next
table's bytes; none for fighter 0x19), one on set 0x72 with the streak block {1, 1.4} (x 1.4 twice) and the sprite trail
FUN_00213500 of kind 10 on set 0x5d (scale 0.5, time 2, endless).  Levels 0, 8, 9: nothing.  The bone sets 106 .. 110 of
the table 0x43f098 [B03 0x43ea98] (u16 count, s16 first, 96-bit mask): 106 the weapon slots 24 .. 31, 107 {9, 13, 23},
108 {9, 13, 23, 24}, 109 {9, 13, 23 .. 25}, 110 {9, 13, 24 .. 31}.  The game's 1010 point is one global (DAT_0043f1f4)
[C code]: every 1010 of either fighter makes a task of its own (FUN_0020f7f8, step FUN_0020fa28) and the global names the last;
a task goes on while its use count `+0x60` is above 0, so the effects started on an older point keep following it.  The words per side: the level, the three groups' array handles
(the class-0x18 sparks, the streak, the class-0x3d sparks), the count as a float and the light's object (task + 0x50).  A
streak's group ends once it has emitted its particles; its array then holds no group (+0x28 = 0) [C capture].  Ported:
`FighterFx.aura_step` (the point shared by both sides since 2026-12-24, `FighterSprites.LastPoint`; before, one a side).  **Checked against the game** [C capture, 2026-11-26]:
`aura_training1.json`, a Soul Charge of P1 in the arcade's training (`tools/sprite_capture.py`, whose frames keep the
words), 898 clean frames over the levels 0 .. 4; `test_fighter_fx.gd` (`SC3_AURA_CAPTURE`) runs the port on the captured
levels: it counts the same frames, makes and drops its groups on the same frames with the game's class (the group task's
copy of the class row), bone set, limit, time and endless / held / group-B bits (70 groups against their group task, 21
streaks that had emitted all their particles against their array and the particles' bones) and 13 lights with the game's
kind, life, owner, hue, saturation and value.  Taken again on 2026-12-23 (`sprite_capture.py capture --charge`, 869 clean frames,
50 groups, 20 emitted streaks, 12 lights): the same; a frame can be read before its aura's step, so the test counts the game's
steps by the other side's count, which no level change resets.  The first capture also replays in the sprite system's particle steps (11615)
and in the effect lights and the shock wave (`SC3_SPRITE_CAPTURE`, `SC3_EFFECT_CAPTURE`).  The levels 5 / 6 [C capture, 2026-12-24]: `aura_held1.json`
(`capture --aura 5,6`: value 19 held through PINE), 955 clean frames, 45 groups, no light, 0 differences.  In both captures a group has made as many
particles at its first listing as the port's (17 of 95 were read before their first run).  Fighter 0x19
and the other resources' sets follow the code [C code] (`_stun_aura`) [corrected: "value 1 .. 18, value 2 colour 0x48"
only; "no capture reaches a level"].

**Attack set-up** FUN_001e8648 [0x1e8b30] (every motion start with an attack; value 19 = v): v 4: `+0x3a78` 2,
`+0x3a7c` 7, `+0x3a88` 1.1 (the word 0x3f8ccccc), `+0x3a74` = (`+0x3bb6` > 0), `+0x3a80` = (not `+0x3a74` and `+0x3bb8` > 0); v 5: 1, 5, 1.1,
`+0x3a74` = (`+0x3bb6` > 1), `+0x3a80` = (not `+0x3a74` and `+0x3bb8` > 1); v 6: 1, 5, 1.1, 0, 0; else 0, 1, 0, 1.0
(`+0x3a74`, `+0x3a78`, `+0x3a7c`, `+0x3a88`; `+0x3a80` 0).  Ported: `MotionVM.attack_setup` (phase 6.13c).

**The lens and the rings of 5015** [C code + state, 2026-12-22; corrected: "emitter variant", H] (B03 addresses): with two
arguments (the id included) FUN_002e60c0 runs for each bone of the set and makes two tasks of the shared effect group 2, both
draw type 9 with ALPHA 0x44 (Cs As + Cd (1 - As)), a w bias of -0.001 (`+0x78`), and the **frame buffer itself** as their texture
(`+0x64` = the word +0xc of the picture's context, one of the sets 0x39f290 / 0x39f640 / 0x39fa50 by the frame's size):
* **The lens** (FUN_002e4d80, class 0x4bbab8) at the bone's place on the matrices the command's case reads, the frame before's
  [C code + capture]: a fan (record `+0x5b` 0x0d) of 24 vertices, the centre
  and 22 steps of 1/22 turn on (0.6 cos, 0.5 sin, 0), turned to the camera each frame (FUN_00100fa8 on the view); white, alpha 1
  at the centre and 0 on the rim.  Each frame the centre's alpha a falls by 0.0125 (80 frames), and each vertex's UV is the
  frame's pixel under the point (1 - a / 2) x the vertex: the picture behind magnified up to twice, back to 1 as it fades.
* **The rings** (FUN_002e5298, class 0x4bba88): a countdown task (FUN_002e4bc8, class 0x4bbae8, 2 frames, following the bone)
  makes two, the first at once with the thickness t = 1/4, the second after 4 frames with 1/8.  A ring is 72 vertices in two
  bands of 18 pairs (record `+0x5b` 8) on (cos, 0.5 sin, 0) of 1/17 turn a pair: the even ones on the ring with alpha a, the odd ones
  with alpha 0 at (1 + t) x the ring in the first band and (1 - t / 2) x in the second; a random turn (libc `rand`), a radius
  from 0 growing by a speed of 0.45 less 0.04 a frame, never below 0.02; a falls by 0.025 a frame (40 frames).  The even UVs
  are the frame's pixel under the vertex, the odd ones under (1 - 0.175 a) x it in the first band and (1 + 0.175 a) x it in the
  second.  The colour takes the frame's own tint back out: (1 / (1 + the context's +0xd0 .. +0xd8)) x (1 - its +0xdc).
On the state `s0310_900` (three lenses, six rings) every vertex's UV follows from its place by these rules within 0.001 pixel
of the 1024 x 512 frame.
* **Its clocks** [C code]: the countdown stands before the lens in the group; it makes the rings in its third pass, and they run
  their first update in that pass, so a lens of n updates has rings of n - 2 and n - 6 (the state's three sets).
* **What they read** [C state]: the texture is the displayed buffer, the **previous picture with its HUD**; the UV is a pixel of
  the GS's 640 x 448, as the fraction (x / 639, y / 447) of that picture.
* **Where they draw** [C code + state]: sort mode 2, the bucket 0x1fea, after every effect and the glow or haze (0x1fe9) and before
  the HUD (from 0x1ff2 on), the last task first; the -0.001 at `+0x78` is a Z scale, not a w bias [corrected above], and being
  negative it puts them before everything.  The outer band is the ellipse's point + t (cos, sin), the inner one - t / 2 (cos, sin).
* **The tint** is the lens flare's: the context's `+0xd0 .. +0xdc` that `stage-geometry.md` 3.1 found no reader for.
Ported: `remake/engine/frame_warp.gd` (`FrameWarp`), drawn over the 3D frame by `remake/viewer/frame_warp_view.gd`;
`tests/test_command_fx.gd` holds every vertex, alpha and pixel read of the state's nine shapes (`SC3_DRAW_STATES`).

**The effect commands 5000 .. 6015** [C code, 2026-12-22] (B03 addresses; the calls and packs in section 3's table).

*Checked against the game* [C capture].  The attract's bouts call almost none of them (seven minutes gave hit waves alone), so
`tools/sprite_capture.py commands --force` has `tools/force_commands.py` rewrite the constant arguments of both fighters' motion scripts in
RAM to every call of the packs in turn, every eighth site (with every site rewritten the game hangs), and keeps the tasks'
memory, the data they point to and both fighters' matrices (`commands_forced3.json` .. `commands_forced5.json`, 1739 frames of attract
bouts; `commands_forced6.json`, 230 frames with 6001 alone, `--ids 6001`).  `remake/tests/test_command_capture.gd` (`SC3_COMMAND_CAPTURE`) starts the port's task from one read and steps it to the
next: place, speed, turn, size, colour and alpha of every task of 5000, 5001, 5008, 5010, 5012, 5015, 5017, 5019, 6000, 6001, 6002, 6012, 6014 and
6015, and the vertices of the cones and pillars, equal the game's on every step compared (what a libc `rand` draws in a step apart: a
bounce's direction, a smoke's jump; pairs of reads with a bounce among several updates, and four with a record read inside its own
update, left out); the fields a command sets for good equal the port's for one of the forced calls; and the
places of 5000, 5008, 5010, 5012, 5015, 6000, 6001 and 6002 lie on the matrices given below (a wave taken back along its axis to its birth:
1012 cones of 6000 and 6 of 6001 on the bone the frame's own array has).  6001's wave is the hits' own class; its life of 180 frames
tells it from theirs (10).  With `SC3_B03_IMAGE` too the port draws the captured task's own state, and its sheets, texture coordinates,
colours, ALPHA, Z scales and vertices equal the task's draw header and records on every read compared (the beam's shape needs the camera, which
the captures have not).

6017, 6019 and 6025 .. 6027 are checked the same way on `commands_forced7.json` .. `commands_forced10.json` (2220 frames; `--ids`, `--kinds`): 6027's
tears and stains step by step from their making to their end, the dust tasks' fields, and each smoke of theirs step by step from its start on the
task's place (but for the wind of a hit's blast, up to 0.025 m a frame, which the capture has not).  6016, 6018 and 6022 make the same smokes in every bout.

What reaches the screen is checked on 23 save states taken while the forced commands ran (`work/captures/states_commands`, extracted by
`tools/state_capture.py`; `SC3_COMMAND_STATES` on the same test) [C state]: the port draws each live task through the state's camera, and

* the shells and discs of 5001's domes (21) and its rings (95), 5017's beam (3) and every draw of types 9 and 20 stand in the ordering-table slot of the
  game's packet, with its place, texture coordinates, colour and Z scale; each state holds as many packets of draw type 20 (40 in all)
  as the port draws, the triangles cut at the frame's edge included;
* 5000's sprites (332) are sprite packets of the frame within 0.1 pixels, and 6002's lines (634, every line of the 15 frames) have the
  packets' ends, colours, alphas and slots;
* on eight more states with 6027 alone (`c_tear_*`), the tears' 15 lines and 5 discs are untextured packets of the frame, slot, ALPHA 0x49 and
  alphas equal, a disc's rim within 0.18 pixels; the alpha kept in the task is (1 - (d - 5) / 10) to the number of frames it was drawn.

5007 and 5009 (the Twister), which no motion pack calls, are checked on calls put into the scripts' place by hand
(`tools/sprite_capture.py commands --calls`, `work/captures/commands_twister1.json`: attract bouts, the first on stage 0522, 243 whirls) [C capture]:
73,183 pairs of an arc a frame or more apart equal in shape, frame, size, turn, alpha and drawn records, a whirl's place, size and switch in every
pair, its five new arcs from the state of `rand` in the 56 frames whose arcs were read whole, and 0522's grass under the pull.

*The task runner* (`sc3_task_run` 0x128500).  A task's init (vtable `+0xc`) and, unless the init ended it, its first update
(`+0x14`) run in the same pass; a task appended to a list during its pass runs in that pass too; a task that ends in its update is
not drawn that frame.  A task made by another task (`sc3_task_create` with the current task) stands right behind it, and **a parent's
end ends its children** (FUN_00129028).  The effect root's groups run in order: the shared group 2 before the sides' groups
2 side + 4, so what a side's task puts in the shared group first runs a frame later; FUN_002101a8 (every reset of a side, 1031) ends
a side's groups and leaves the shared one.

*The matrices.*  A case reads its fighter's current array `+0xb94`, a task's init and update this frame's.  A fighter's step (P1's
script and pose, then P2's) runs its scripts before its pose, so what a case reads of a bone itself is **last frame's** matrix (5000's and
5010's place, 5015's lens [C code + capture]; 5017's frame, 5019's direction [C code]), and P2's 5019 finds P1's bone of **this** frame
[C code].  A hit reaction starts its motions (channel 0's is the stand 0 or the crouch 1) and ends the old ones after both poses
(`HitReact.task_2nd`) [C code]: a command that runs after the pose reads **this frame's** matrices [C capture: `commands_forced3.json` frame
382, 5010's three smokes on the pose of the frame that made them; that a reaction ran it is L: P1's channel 0 is at 0 then and
turns to 157 the frame after].  So does the K.O. replay's stream, after the frame's matrices are restored.

*The draws.*  Sprites (draw types 3 and 5, 5 with the near fade), strips and fans (types 9, FUN_00113388, and 20, FUN_00113f40: the domes'
shells and discs and the beam) and 6002's lines, all in the ordering table (sort mode 1), through the effect set a2/0000's sheets.  The colours are
floats, 1 = 0x80, clamped at 255 / 128; a line's (FUN_00121d50) are colour x 255 and alpha x 128.

*A strip's bucket* [C code + C state].  Slot int(min(0.12 key, 1) x 8168); FUN_0010d868 drops a key outside 0 .. 12.5.  The key is one over a mean depth,
but both the count and the sum of the depths start at -1 (`vsubw.xyzw vf20,vf0,vf0`: vf0's 0 less its w of 1), so
for n vertices of the depths w and the Z scale z (header +0x28)

    type 20:  key = (n - 1) / (sum w - 1)
    type 9:   key = (n - 1) / (sum w - 1 + (n - 1) z)

and header +0x2c keeps 1 / key (-1: not drawn).  Only the vertices in front of w 0.08 and inside the GS's coordinates 0 .. 4096 count.  A line's key is
the mean of its ends' 1 / w.

*The frame's edge* [C code + C state].  A vertex behind w 0.08 or outside 0 .. 4096 pixels (the frame's middle is 2048) is **lost**: it and the two
vertices after it draw no triangle, in a strip and in a fan alike.  Type 9 leaves it at that.  Type 20 then draws, for every lost vertex, the
triangles of three neighbouring records around it, **as a strip's even when the records are a fan**, cut by FUN_00108390 at w 0.0808 and at
2040 pixels from the middle, each a packet of its own (PRIM 0x25d, a fan) in the slot of the mean 1 / w of its corners.
A fan about a lost **first** vertex goes on from its third triangle [C code; none of the 57 type-9 fans of the save states has one].  Off the
coordinates but in front of w 0.08 the vertex is written whole (0x1137b8 after the `ppach` test: its s, t, 1 / w and colour) and the
packet takes 16 bits of its X and Y, so the triangles lie about the point 4096 pixels round (`GsDepth.wrapped`, in the port and in
`tools/draw_records.py`).  Behind w 0.08 (0x113754) its place is not computed: the packet gets what VU0's vf5 holds, with a world matrix the first
row of the matrix FUN_00101098 has just multiplied (0x10109c; the allocator FUN_001131e8 between them and all it calls do not touch VU0), the low 16
bits of two floats, another pixel every frame; its colour is then the low bytes of four floats too (the branch jumps over the
`vftoi0`) and its Q 1.  No value of the scene stands behind that corner, and it is rare: none of the 206 fans that the memory of the
saved states holds has a lost first vertex [C state, 2026-12-22].  The port leaves those triangles out by choice, in draw type 20 all
but the cut ones (`tests/test_command_fx.gd`, `test_effect_objects.gd`).  A sprite (types 3, 5 and 22: FUN_00112028, FUN_00110d30,
FUN_001167e0, the same `ppach` test) with one corner off the coordinates has **no packet at all**: 20 of the 352 glitter sprites of
the 15 states.  The rule holds for every effect that goes through these functions, so the port has it in their shaders (`GsDepth.SPAN`,
`gs_lost`: the billboards, the trails, streaks, petals, rain and lightning, the glare, the select's smoke) and on the CPU (`FxDraw`, the shock
wave's fans, the glare's flash); `tests/render_frame_edge.gd` with a display.
"Sheet p12" is the sheet with its CLUT base moved by 12 (FUN_00119240).  The ALPHA table B03 0x439e50 by index: 0x48 (add), 0x42
(subtract), 0x89, 9, 0x49 (Cd As + Cd: the frame behind lit up), 0x44 (mix), 1, 0x54, 0x2a; the packs pass 0, 1 and, 6027, 4.  Floor = FUN_001c28b0 under the point; r = a libc `rand` in 0 .. 1.

* **5000 glitter** (FUN_002dfdb0, FUN_002dfe48, FUN_002e00c8): on the set's **first** bone alone, for `frames` frames, min((min(frames + 2, 62)) / 3, 30)
  slots.  Every third frame a free slot takes the velocity 0.8 (r - 0.5) on each axis and a life of 0.5 + r / 2 **seconds**.  Each
  frame: life -= dt / 60, the point += (vx / 10, vy / 100, vz / 10), vy += 0.1, vx, vz x 0.9, a new turn, a new mix of the colour with white, a
  new size.  Two added sprites a spark: sheet 6 white, half size = size x r x life, and sheet 7 coloured, size x life; Z scale 1.25.
* **5001 dome** (FUN_002e5d28; argc 4 .. 7): two domes with the centre on the floor, k = 0.85.  The outer grows from size / 2 to
  size, its colour from the command's x (1, 0.6, 0.3) with alpha 2 to its blue x (0, 0, 1) with alpha 0; the inner from size / 4 to
  size / 2, (1, 0.6, 0.3, 1.5) to (0, 0, 1, 0).  With t = age / life the radius is the sizes' mix by 1 - (1 - t)^3 over 2 k, the colour's
  by t^2.  Each draws a **shell** (sheet 0x27, a quarter of a disc: a fan of a square of the diagonal 2 radius folded on the floor point: the near
  half lies toward the eye, the far half stands square to it; Z scale 1.2 + (2 k radius - 1) / 4; two more records at the back vertex' mirror
  are flagged off (+0xc) but count in the shell's bucket, and since they are records like the others, type 20 draws them where it cuts the shell, with texture coordinates
  nobody writes: the set-up FUN_002e2490 fills the first six records of a block of the pool (FUN_0020b140, which clears nothing) and
  the updates write no texture coordinates: all eight records' colours (FUN_002e2628), the places of 1, 5, 6 and 7 (FUN_002e2708), so the two hold what the block held before [C code].  The 16 living shells
  of the save states have 6 different pairs in the first and 14 in the second (`SC3_COMMAND_STATES` prints them), (0.5, 0.5) the commonest in the first, 9 of 16 [C state,
  2026-12-22].  There is no right value to port: the port gives both the sheet's middle); the outer also a **dark disc** (sheet 0x10 p12,
  subtracted, alpha x 0.5, 2 k radius wide) and the **rings**: a strip of 7 pairs over a quarter turn (outer edge raised by
  height / 4 (1 / (2 i + 1)), eleven times: once level and ten times at random turns and heights on the sphere, (0.8, 0.8, 1), alpha
  x 0.25 + 0.5 of the dome's, clear at both ends, turning by -0.05 a frame, 0.85 x 1.2 radius wide and 0.85 x 0.8 high.  When the dome is over they
  fade by 0.02 a frame while they spread by a quarter of alpha^2 and turn by 0.04 (1 - alpha)^2 more.
* **5008 aura** (FUN_002e6378, FUN_002f10f8; argc 4 only): six sprites of the shared group held on the bone by a task of the side's
  group, by the rows of 0x4d87b8: sheets 0x1e / 7 / 0x1e / 7 / 0x1e / 6, subtracted but the two of sheet 7, each with the keys (a, b, period, kind)
  of its turn, half size (x the command's) and alpha.  FUN_002f16b0's kinds bend the phase x = t / period mod 1: 0 a; 1 x; 2 there
  and back; 3 1 - (1 - x)^2; 4 the two together; 5 a cosine there and back; 6 r.  They have no size until the holder's first update (a frame
  later) and go out over 10 frames after its last.  Z scale 1.05.
* **5010 explosion** (FUN_002f3c20; the second argument has no reader): nine tasks at the bone's place, Z scale 1.01.  Three bursts
  (FUN_002f4df8: speed, size, delay, step, life, count, sheet): (0.07, 1, 5, 0.125, 13, 10, smoke 0x28 mixed), (0.03, 1, 0, 0, 13, 5,
  flash 0x29 added), (0.1, 0.75, 8, 0.125, 13, 12, smoke), a life r x 5 longer; a bit starts 5 steps along a random direction and grows to
  half its size by 1 - (1 - t)^3, alpha 1 - t^3.  Two lights (sheet 6, sizes 1.5 white and 1 (2, 1, 0), growing by 1.5 over 10 + 5 r
  frames).  A point (speed 0.15, life 20 (1 + r), gravity 0.002) that lays a puff every other frame, and three chips (sheet 0x2f, speed 0.2, life 60,
  gravity 0.003); both bounce at half their fall, from the height **floor - y** where they went under it [C code: the sign is the game's].
  Its flame variant FUN_002f4088 is not reached: the case passes variant 0.
* **5012 mist** (FUN_002e64a8, FUN_002f6608, FUN_002f6318; argc 5 .. 9): an emitter in the side's group for `life` frames; every other frame one
  puff of int(puff life / 2) slots leaves the bone along its x axis turned by rotY(yaw) rotZ(pitch), +- 0.25 on each axis (not
  normalised).  A puff's speed and half size grow linearly from 0 to `speed` / 60 and size / 2 over its life and its alpha falls from 1; sheet 0x28,
  the first cell of 4 x 2, mixed, Z scale 1.02.  The case reads the angles as whole degrees; the one pack that
  calls it (0633) passes halves (22944, 18688), which make 264 and -32 degrees [C code + data].
* **5017 beam** (FUN_002e65f8, FUN_002f7b10, FUN_002f7da8, FUN_002f7e80; argc 7 .. 10): rotY(yaw) rotZ(pitch) (speed / 60, 0, 0) a frame in the bone's
  frame, which with flag 1 follows its place and with 2 its turn.  A strip of 8 (sheet 7, alpha doubled, Z scale 1.05) between the start and
  the end, flat in the camera's view: `half width` past both ends, its middle cut at the sheet's half.  The start's w (+0xcc) is never set and stays
  0, so the view matrix only **turns** both ends (the vertices are moved in the world by the turned offsets): the band's direction and its middle's texture
  coordinate are those of the line seen from the world's origin, not from the camera, and the band seldom runs along the beam it
  stands for [C code + C state: three beams, their eight vertices equal].  When the far end lies inside the
  near one (0.725 of the widths over their depths) a disc, and then the beam's time stands still.  After its time the half width
  falls by 0.05 a frame.
* **5019 inhale** (FUN_002e6798, FUN_002f8b60; argc 7 .. 12): the standing inhale (above, FUN_00211588) with 20 specks, a life,
  the radius, pull, spread (degrees / 720 turns) and size of the command, in the side's group 2 side + 4; its specks keep the centre they woke at (follow
  only with the flags 1), and with 4, the default, their axis x points from the bone to the opponent's slot 3.  The packs pass six
  arguments; the angles, colour and ALPHA behind them are not ported.
* **6000 / 6001 shock wave** (FUN_002abcc0, FUN_002acd20): the hits' six cones ("The shock wave" above) on the bone's matrix with
  the command's numbers.  6000 takes half the colour's alpha and has its own two classes (0x4b61b0, 0x4b60c0), whose back
  vertices share the alpha of the front.  6001, in one script, is a flame of sheet 0x2b that flies 0.46 m a frame for 180 frames.
* **6002 sweat** (FUN_002aa860, FUN_002aadc0, FUN_002aaf28; argc 2 .. 5): five drops, direction random, speed and life x (1 + r) / 2,
  plus 0.075 of the bone's movement in the frame; gravity 0.0025.  Each is an untextured line of the GS (one pixel, ALPHA 0x44) from the
  drop, white with alpha sin(half a turn x what is left), to three steps behind it, the colour with alpha 0.
* **6012 pillar** (FUN_002a6bb0, FUN_002a7330, FUN_002a7450; argc 2 .. 12): 13 columns about the upright axis at the floor under the
  bone, a pair of vertices each: the low one on the base radius with the colour's alpha x sin(quarter turn x what is left), the high one
  on the far radius, alpha 0, its height off by up to 1/16 anew each frame; height and radii grow by their rates; it turns by
  (r - 0.5) / 16 a frame.
* **6014 rocks** (FUN_002af0f0, FUN_002af7b0; FUN_002a6310, FUN_002a6890; argc 2 .. 5; one script, set 0x8017): three tasks at the
  floor, all mixed and white.  *Rocks* (sheet 0x2e): six a sixth of a turn apart, size x (0.6875 or 0.375 + 0.3125 r), thrown up at
  0.8 speed (1.375 - that), gravity 0.00275; one that comes down leaves again in a random upward direction at 3/8 of its speed, and
  one faster than 0.2, or than 0.01 one time in three, halves its drawn size and throws off another of half its size at half its speed.
  *Dust* (sheet 0x24, 8 x 4 cells in the order of its life): twelve specks of 0.75 size, + 0.005 a frame, spreading over the floor with a drag of
  0.95; each is drawn at its place **plus its speed**, a step ahead of its record (FUN_002a69d0, FUN_00110d30) [C code + capture].  *A disc*: 6012's pillar with the polar sheet 0x26 (class 0x4b5f20), life / 2.
* **5007 / 5009 the Twister** (B03 FUN_002f17f8, FUN_002f18d8; argc exactly 4 and 3; only a scene the arcade never starts): one manager
  'TwisterM' (DAT_00540970: the last call's point `+0x50`, active `+0x60`, radius factor `+0x64`, the frame of the last 5009 `+0x68`), which
  pulls the grass (`stage-geometry.md` 3.3), and **a whirl a call** (vtable 0x4bbf68, FUN_002f19e8, FUN_002f1a10): size `+0x60` 1, switch
  `+0x6c` 1, both taken from the manager in the frame of a 5009 alone (a whirl made later starts afresh), and it never ends by itself: the
  shared effects' clear ends manager and whirls.  Each frame a whirl with a size and its switch on draws a radius `R = size x (r + 0.5)`, turns
  the two spirals all whirls share (DAT_004803b4, DAT_004803b8, + 0.01 turn a whirl) and throws five **arcs** at a height `h = 10 r`:
  at the point + `(sin(h / 4 + t1), 0, sin(h / 4 + t2)) x h / 10` and h up, r of a size `R / 2 + y x size / 2`, on the leaning rows (1, 1, 0),
  (1, -0.2 cos1, 0), (0, -0.2 cos2, 1).  An arc ('DOMEWAV', FUN_002e3db0, FUN_002e3f20, FUN_002e4150, which nothing else makes) is a jagged quarter ring
  of 5001's shape with its axis along the frame's **x** (x and y of the ring's vertices swapped), turned about it, 0.25 high, sheet 0x10, colour (0.8, 0.8, 1), ALPHA 0x48, w bias 1.05: a frame its alpha (from 0.5) x 0.87, its
  size + 0.02, its turn - 0.05; it ends under 0.05, after 16 drawn frames [C code + capture].
* **6015 spark mesh** (FUN_002a5740 with no base velocity): the hits' ("The spark mesh" above) with the command's colour, ALPHA, size, speed and life.
* **6027 the tear** (case 0x178b; FUN_002a8cf0, FUN_002a9150, FUN_002a9460; argc 2 .. 6) [C code + capture + state]: a drop in the shared
  group 2 at each bone of the set.  Every pack that has it calls it twice, `(6027, 72 | 64, 192, 4, 5144, 4120)`: the eye slots, white, ALPHA
  index 4 = 0x49, size 0.00099945, rate 0.0005.  Defaults: size `+0x88` 0.006, rate `+0x90` 0.005, colour (0, 0.5, 1) with argc 2, ALPHA 0x44
  up to argc 3; the tail `+0x8c` starts at 0.0185.  *Falling*: the tail grows by the rate, the speed `+0x60` by -0.002 along y, then the place `+0x50`
  moves; the first step below the floor puts it on the floor (`+0x94` = 1) and makes the stain.  *On the floor*: the tail shrinks by 2.5
  rates, the size grows by 0.001; a tail below 0 ends it.  *Drawn* each frame, both parts without a texture in the ordering table: a disc
  (FUN_00123e68, FUN_00123a98: twelve triangles about the centre, alpha 0 there, the colour on the rim, a radius of size x the context's `+0x380` / w
  pixels both ways; none for a size below 0.001, so the packs' tear has its disc on the floor alone), then a line from the place back along the
  speed over the tail's length, alpha 0 at its end (FUN_00121e70).  Between the two the colour's alpha is multiplied, **for good**, by
  1 - (d - 5) / 10 for a distance d of 5 .. 15 m to the cameras' weighted eye (FUN_00135d60, unshaken; 0 beyond), so a tear seen from afar
  fades frame after frame [corrected 2026-12-25: "the camera's eye"; the port took the drawn view's].
* **6027's stain** (class B03 0x4b6438: FUN_002b2a80, FUN_002b2e50): sheet 0x26 flat on the floor + 0.001, four corners, half size 2 x the drop's at
  the landing, + 0.002 a frame, for 60 frames, alpha = the colour's x sin(left / 60 / 2 turns); the drop's colour and ALPHA.
  In the viewer (`--motion=0x11c8`, frames 480 on) it brightens the boards under the eye: `docs/samples/remake/fx_6027_tear_0x11c8.png`.

**Ported**: `remake/engine/command_fx.gd` (`CommandFx`: one host for both fighters, its three groups, the dispatch) with a task class per
effect (`fx_star.gd`, `fx_dome.gd`, `fx_swarm.gd`, `fx_blast.gd`, `fx_beam.gd`, `fx_inhale.gd`, `fx_shapes.gd`, `fx_rocks.gd`,
`fx_sweat.gd`, `fx_tear.gd` on `fx_task.gd`), drawn in the table's order by `fx_draw.gd`; `tests/test_command_fx.gd`.  The K.O. replay runs the mirrored commands
again (06 2 "The replay's event stream") after it wrote the frame's matrices (FUN_001b2540), so there a case reads its own frame's
(`Source.seen`).  5007 and 5009, the scenes' Twister, run in the same host (`fx_twister.gd`, `CommandFx.twister`, which `StageGrass` reads).  **Left out**, each because no
motion pack of the arcade reaches it: 5002, 5011, 5016, 5020 .. 5022, 6003 .. 6011, 6013, 6020, 6023, 6024 and 6028 .. 6030 have no call in the KH11 packs or the a3
scenes; 5003 .. 5006, 5013, 5014 and 5018 are called by a3 scenes only, none of which the arcade or the port plays but 5003
in the two exhibitions, with a count its case ignores; 5023 is called by the packs but is no effect: FUN_001c4d38 puts the
bone sizes of the computer side's skeleton (`+0x3c0`, `+0x3c4`) and its rest translations back to 1, which FUN_0025b820 set for the
fighter, and its three motions 0x10e4 .. 0x10e6 are played only by script 0x1047, which 0x103f calls when the event scene (query
4004) is 0x46, a scene the arcade never starts.

## 6. Open points

* Names of the `vfx`/`screen`/`sound` commands tagged H and of the queries tagged H are descriptive; their parameter lists are documented only as far as the executor reads them.
* Every command of the 5000 / 6000 series that the
  packs call is ported (section 5) and equal to forced captures of the game task by task, 5007 / 5009 of the scenes too; what the tasks draw equals the
  captures' draw records, and for 5000 / 5001 / 5015 / 5017 / 6002 / 6027 the frame's packets and ordering-table slots on save states too.
* The sprite system FUN_0020c588 is ported for its default emitter (1020 / 1025 kinds 0..13 and 17, trail modes >= 8), its
  streaks (FUN_00207da0: 1006), its ribbons (FUN_00208c50: 1018 on the 1010 point, 1020 kinds 14..16), 1018's mirrored flash
  (FUN_0020c140, class 23, draw type 22), its quads (FUN_0020f648, classes 0x18 / 0x1d) and bursts (FUN_00208650: 1029); the
  array update FUN_0020dd90 is decoded and not reached, the depth of the sprites (+0x38) and streaks (+0x1f / +0x28) is ported (`GsDepth`, `stage-geometry.md` 3.3),
  and the emulator captures check the particles' motion (section 5, Capture), class 5's floor bounces among it (79 in `sprite_attract3.json`), and the save
  states' packets their drawing ("The strong hit's light") [corrected 2026-12-24: "not their drawing", "nor class 5's floor bounce"]; 1018 / 1029, in no
  attract bout, are checked on forced calls, their particles (`SC3_SPRITE_CAPTURE` on `sprite_forced1.json`) and their drawing
  (`SC3_DRAW_STATES` on `states_flash`). The descriptors 0x43e100 (sprite 26 through the 4 x 4 table) and 0x43e160
  (sprite 27, a 2 x 2 sheet, through the 4 x 4 table) cut cells that do not match their sheets: so the image's rows have it, which the port's equal
  (`SC3_B03_IMAGE`) [C data; corrected: H]. The trails' hit colours (flags 2) are unreachable (section 5 "Trail colours") [corrected: "open"].
* ~~The camera shakes' own open ends: command 17 and the slams' scripts not captured, the eye the spark mesh leaves shaken~~ closed 2026-12-23
  (`05-rendering-audio-ui.md` 3.2 "The shake", `09-hit-resolution-and-stun.md` 9.3).
* The flag array (86 entries) and value array (45 entries) need a naming pass; their usage frequencies per script are in `../data/mscript_flags.csv`.
