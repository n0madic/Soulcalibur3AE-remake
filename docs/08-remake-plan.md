# 08 - Remake plan: from the documented data to a playable game

Status of knowledge is tagged **[C]** confirmed / **[L]** likely / **[H]** hypothesis, as in the other documents.
This document turns the reverse-engineering results (docs 00-07 and `formats/`) into an engineering plan. It makes
recommendations; the engine choice is the project owner's decision.

## 1. What is already usable (asset readiness matrix)

| Asset class | Source | Decoded? | Export target | Doc / tool |
|---|---|---|---|---|
| Containers (CHD, ISO, `olnk`, chunk container, AFS) | DVD | fully [C] | files on disk | `00-platform-and-media.md`, `formats/olnk.md`, `formats/chunk-container.md`, `formats/afs.md`; `olk.py`, `chunks.py`, `afs.py` |
| Textures (PS2 GS packs, swizzled, CLUT) | a2, a3/a4/a5 model blobs | fully [C] (>18,000 textures decoded) | PNG (RGBA) | `formats/gs-texture-pack.md`; `gsmem.py`, `a2_gstx.py` |
| Stage geometry + collision grid + lights + camera tracks | a4 (44 arenas) | geometry, textures, collision [C]; skinned/animated props partly | OBJ/glTF + JSON | `formats/root-a4.md`, `formats/stage-geometry.md`; `a4_parse.py` |
| Fighter models, skeleton, skin weights, weapons, hit-spheres | a5 (30 fighter blocks) | decode [C]; a few record words open (`formats/model.md` 9) | glTF (skinned) | `formats/root-a5.md`, `formats/model.md`; `a5_parse.py` |
| Skeletal animation (motion clips) | a5 KH11, a3 scenes | codec bit-exact [C] (11,901 + 1,448 clips) | glTF animation / baked keyframes | `formats/animation.md`; `a5_parse.py clip` |
| Move scripts, hit tables, camera sets | a5 KH11 chunk 0/3..7 | VM and move-script decoder [C] (2,989/2,989 scripts of one fighter, 12,136 over all 54 packs), attack record, reaction table, stun frames, camera sets [C]; a few camera key fields open | JSON frame data | `07-fighter-state-and-move-system.md`, `09-hit-resolution-and-stun.md`, `formats/motion-commands.md`; `ee_motionvm.py`, `kh11_cmds.py` |
| CPU AI scripts | a1 / `CPUDATA.BIN` | VM decoded [C] | JSON | `07-...md` section 1; `ee_movevm.py` |
| Move-list texts, UI strings (7 languages) | a1 k=1..7, a2 language files | Latin-1 languages [C]; ja/ko custom 2-byte code open | UTF-8 JSON | `formats/root-a1-data-tables.md`, `formats/root-a2.md` |
| UI sprites, fonts, portraits | a2 | [C] | PNG atlases | `formats/root-a2.md` |
| Music, voice, SFX | AFS (ADX), a2/a3/a4/a5 `mmp` (SPU2 ADPCM) | fully [C] | OGG/WAV with loop points | `formats/adx.md`, `formats/mmp.md`; `adx2wav.py`, `mmp_vag.py` |
| Lip-sync | `.lpb` in voice.afs | structure [C], vowel mapping [H] | JSON | `formats/lpb.md` |
| Game rules, tuning constants, round flow | EE code (build A10) | [C]: rules, hit types and stun (`09`), 122 move-script commands + 113 queries (`formats/motion-commands.md`); open: particle parameters, flag naming | C#/C++ reference sim | `06-combat-logic.md`, `09-hit-resolution-and-stun.md`, `data/combat_constants.csv`, `data/mscript_*.csv` |
| Engine flow, content tables, modes | EE code | see `03`-`05` (engine agent) | CSV | `03-engine-and-game-flow.md`, `04-content-tables.md`, `data/characters.csv`, `data/stages.csv` |

Not available: source code, original shaders (VU1 microcode must be re-derived: only skinned-mesh animation and effects depend on it)
and some metadata (stage themes). The B03 DVD build of the executable (`SC3AC10.BIN`) is readable offline (`01` section 6.2): the
analysis was done on A10 and B03 is compared in `10`; a PCSX2x6 save state also gives the B03 code from RAM. Costume counts are in
the fighter-info records (`04` 2.2.1); character and stage names *are* known from the executable (the profile records and the stage select records' text ids; `tools/ee_tables.py`
writes them to `data/ee_names.csv` / `ee_text_en.tsv`, out of git, and the remake reads them from the converted text bank).

## 2. Legal and distribution constraints

* Everything extracted is copyrighted (Bandai Namco). A remake can ship **code and tools**, not converted assets. Recommended model:
  the project distributes the converter (`tools/` evolved into a CLI) and the user points it at **their own** dump; the engine loads the
  converted cache. Original-asset-free builds need replacement art/audio.
* No name tables in the code or the tracked data files (the docs and comments name the fighters and stages they describe): the
  remake reads the names at run time from the text bank the converter makes from the user's executable (`text_bank.glb`,
  `tools/text_bank.py`: the profile records' capitals (`+4`), the ranking reset's ten default names and fighter 2's own literal of
  `FUN_001a2750`, and the stage names by the stage select records' text ids `+8`, `Roster.STAGE_TEXT_IDS`); the tracked tables (`data/characters.csv`, `stages.csv`, `stage_bgm.csv`, `a5_catalog.csv`) carry ids and
  text ids only.  Without the bank the remake shows `FIGHTER <id>` / `stage <id>`.  Keep trademarks out of released builds as well.
* The protection scheme is not needed for the remake and stays untouched: no tool defeats the dongle's cryptography (MagicGate /
  SECRMAN authentication, the KELF blocks of `boot.bin`, the per-dongle files), patches out or emulates the dongle check, or lets the
  game run without the user's own dongle (`01` scope statement).  The one decoding the pipeline does is the loader's own byte-stream
  obfuscation of the DVD's executable `SC3AC10.BIN` (`tools/sc3ac_crypt.py`: a 16-bit state machine whose seed the file carries and
  whose constants are in the plain `SC3LOAD`, no key of the dongle; `01` section 6.2), run offline on the user's own dump: the
  converter reads the system fonts, text banks, profile names, result screens, shadow volumes and fighter-info records from it
  (`tools/sys_font.py exe_image`), and the analysis of the B03 build (`10`) starts from it.  New tools keep to the same line.

## 3. Engine choice (recommendation)

| Option | Pros | Cons |
|---|---|---|
| **Unity (C#)** | mature skinned-mesh/animation import, Timeline/Cinemachine for the a3 event scenes, huge asset-tool ecosystem, easy deterministic C# sim in a separate assembly | licensing/telemetry concerns, heavier editor |
| **Godot 4 (C# or GDExtension)** | open source, light, glTF native, easy CLI importers | skinned-animation pipeline and large-scene performance need more manual work |
| Unreal | best visuals | overkill for a 2006 PS2 look; C++ iteration cost for a deterministic sim |
| Own (Rust + wgpu/Bevy) | full control, determinism, portable | most work: UI, animation, audio, tooling all hand-built |

Recommendation: **Godot 4 or Unity**, with the **simulation as an engine-independent library** (plain C# or Rust, fixed 60 Hz tick, integer/fixed-point
or strictly ordered float math, no engine types). The original is a fixed-step 59.94 Hz tick game [C, `06` section 1]; a deterministic core also gives
rollback netcode and replays for free.

## 4. Architecture

```
 [User's dump]  CHD/ISO ---> tools/ (Python now, later CLI) ---> Asset cache (glTF, PNG, OGG, JSON)
                                                                   |
 +----------------------+     +----------------------+            v
 | sim/  (no engine)    |<----| data/ loaders         |<--- manifest (archive, slot -> asset)
 |  fighter state, VM,  |     +----------------------+
 |  hit detection, AI,  |                |
 |  round/ring-out      |                v
 +----------+-----------+     +----------------------+
            | state snapshot  | engine layer         |
            +---------------->| render, anim playback,|
                              | audio, input, UI, FX  |
                              +----------------------+
```

* **Asset converter** (`tools/` -> `convert/`): one command per asset class, producing a manifest keyed by `(archive, slot)` since the originals have no
  file names. Preserve slot indices as stable ids.
* **Sim core**: fighter struct (`07` section 3), input ring buffer 320x12 B, move-script VM (stack bytecode, 38 native functions, ~100 command opcodes),
  hit-sphere/capsule collision with per-attack hit-zone masks, life 240.0, combo decay {1,1,.7,.49,.34,.24}, ring-out via arena triangle grid,
  AI VM (a1/CPUDATA). Constants from `data/combat_constants.csv`.
* **Presentation**: skeleton animation sampled from decoded clips at one playback frame per 1/59.94 s tick [C: `formats/animation.md` section 2], VU1-equivalent skinning replaced by GPU
  skinning, stage lights from the a4 light tables, camera system from KH11 camera sets + a4/a3 camera tracks.

## 5. Roadmap (phased; each phase ends with a runnable, verifiable result)

| Phase | Goal | Exit criterion |
|---|---|---|
| 0. Tooling hardening | Merge `tools/*.py` into one package with `convert` CLI; unit tests per format; golden hashes; reproducible `make assets` | converter processes the whole DVD with 0 errors; CI test passes - **done 2026-10 (5.1)** |
| 1. Static viewer | glTF export of 1 stage + 1 fighter (skinned, textured, weapon) + animation clip playback in the chosen engine | Mitsurugi plays clip 6 in an arena at correct scale - **done 2026-10 (5.1)** |
| 2. Sim vertical slice | Port movement, input buffer, move-script VM for **one** fighter; hit detection vs a dummy; life/damage; round timer; ring-out | two fighters trade hits with data-driven frame data; replay is deterministic - **done 2026-10-30 (5.1)** |
| 3. Complete combat | Guard, guard impact, throws/escapes, stun types, juggles, wall hits; remaining VM commands/queries; validate against A10 by comparing traces from PCSX2x6 save states (`tools/ee_ram_compare.py`) | scripted bouts produce the same hit/damage log as the original (spot-checked) - **done 2026-11-02, stages A..E (5.1)**: the conditions hold except the gaps listed there |
| 4. Content | All fighters/weapons/stages; character select; costumes/colours; stage lights/cameras | all 27-30 fighter blocks and 44 arenas playable - **done 2026-11-21 (5.1)**: all 30 roster entries, every costume, colour and weapon, and all 65 arena files run; character and stage select (5.1) |
| 5. Game flow | Attract mode, arcade ladder, versus, training, results, options; localisation | full match loop with UI - **done 2026-11-24 (5.1), but for the computer players and the statistics counters (phase 6)**: the arcade runs from the boot through the attract loop, the mode select and every mode's games, the Standard ending's scene and the staff roll, to the results and back; the "Open after phase 5" table lists what is left, every row either done, out of scope or phase 6's |
| 6. AI + audio + FX | AI VM, music/SFX/voice with loop points, hit effects, event scenes (a3) | CPU fights; audio parity - **done 2026-11-26 (5.1 "Phase 6")**: the computer players of every arcade mode, the statistics and event counters, the hit effects, the stun aura and the K.O. replay's event stream; "Open after phase 6" lists the [L] / [H] points and what no capture checks |
| 7. Polish / netplay | Rollback netcode, controller mapping, modding of data | optional |

### 5.1 Status of phases 0-2 (2026-10)

* **Engine: Godot 4** (decision of 2026-10-16). Project `remake/` (viewer `remake/viewer/viewer.gd`), assets as glTF 2.0 binaries.
* **Phase 0 done**: `tools/convert.py` + `Makefile` (`make extract / assets / verify / test`) convert the whole DVD - 65 stages, 168 distinct
  fighter packages (model + armour + weapon), 210 weapons, 58 motion packs - in about 50 s with **0 errors**; `manifest.json` holds a SHA-256 per output,
  `docs/data/golden_assets.json` the reference (two runs byte-identical). Deviation from the plan above: the scripts were **not** merged into a
  package (every document references them by path); `convert.py` is a thin orchestrator over the existing decoders. Audio stays opt-in (`--audio`).
* **Phase 1 done**: Mitsurugi (0008, katana from chunk 9, clips of 0608) plays clip 6 (knock-down, lying) and the idle clip 0 on stage 0000 and on his
  stage 0102 at the original scale (2 m ruler; `docs/samples/remake/`). Skinning is exact (`formats/model.md` 5.4).
* Found and fixed on the way: skinned positions/normals carry the weight already (old poses wrong); palettes of skeletons > 184 bones were
  dropped; rigid packets are bone-local (`node_bone`); the body frame is Y up (not -Z); un-animated bones need the authoring rest rotation
  (bone record +0x20 = rest Euler angles: bind residual of all 168 models < 1 mm); helper bones follow the engine rules (`model.md` 5.3: each
  fighter's own, evaluated after every pose by `engine/helper_bones.gd`; the motion tracks' baked keys were Mitsurugi's); weapons are placed per clip (parent bytes + slots 25.., `model.md` 5.5: Mitsurugi's scabbard on the belt).
* Spring physics of the `__SWING` bones runs in Godot (`remake/engine/swing.gd`, a one-to-one port of the EE code, `model.md` 5.6): an
  emulator capture of the arcade game (PCSX2 + PINE, `tools/swing_capture.py`) is reproduced frame by frame (99.5 % of the pairs within
  1e-4 m, median 2e-6 m); the belt rope now lies on the floor in clip 6 and the shoulder plates hang (`docs/samples/remake/*springs*`).
* The weapon springs and the stage wind (standing emitters, `remake/engine/wind.gd`, checked against the capture) run as well (`model.md` 5.5 / 5.6).
* Start placement: the fighter stands where the game puts P1 / P2 in round 1 (`remake/engine/start.gd`, `06-combat-logic.md` 2.3),
  checked against a capture (`start_attract1.json`).
* Stage animation runs in Godot (`remake/engine/stage_anim.gd`, `formats/stage-geometry.md` 3.1 / 3.2): the node streams (animation
  records, occluders, modifier programs, the `(0xd)` matrix pair), the instance motion (moving ships and seas), the gimmick clip
  players (type 0, all variants), the projectile launchers (type 6, the fire arrows of 0102), the bats (type 12, 0176 / 0183 /
  0190), the cannon splashes of 0102 (type 5 with effect type 15, the shot, its trail and the spray), the mice of 0040 / 0236
  (type 10; their sounds and smokes; the gimmick objects' sounds through FUN_0027c460: `StageAnim.sounds`) and the round-start weights of the gimmick objects, the kind-3 movers (spline paths: the eagles of
  0000 / 0014 / 0021, the river banks of 0074, the cave walls of 0310) and the skinned packets of the `(0x10)` tuples (all 361 nodes since the
  stage's springs run, 2026-12-22: the clip players' and other gimmicks' 286 before); gimmick types 7 (the clip player; its two point lights are not used)
  and 9 (0291's rings under the fighters) as well.
* Fifteen PINE captures of the arcade game (`tools/stage_capture.py`; `--force` / `--layout` put an attract bout on a chosen stage and
  layout) are replayed frame by frame (`remake/tests/test_stage_anim.gd`): node results off 0 of 87,135 (0216), 4 of 70,286 (0428),
  6 of 197,223 (0400), 1 of 313,353 (0074), 0 of 90,988 (0270), 0 of 117,174 (0014), 0 of 10,701 (0000), 0 of 121,068 (0021),
  6 of 62,484 (0028), 5 of 175,406 (0102), 0 of 118,828 (0310), 0 of 79,180 (0344), 0 of 42,458 (0508), 0 of 60,248 (0522),
  0 of 41,251 (0564): 22 of 1,587,783, all of them weight words (on 0102 the camera of a frame's first update, which the capture
  does not hold; `formats/stage-geometry.md` 3.2). The movers (25,206 steps on ten stages) and the eagles' matrix-array element -1
  (8,805 samples) are the game's bit for bit, because the port rounds as the EE does (toward zero, every VU0 / FPU operation:
  `chop`, `chop_add`, `chop_mul`; the FPU's add.s / sub.s as `fpu_add`, which keeps only the smaller operand's bits from the
  exponent difference - 1 up: the movers' t, the life rate and update, the Legend levels and EXP change, 2026-11-27).
* **Phase 2 done (2026-10-30)**: two fighters trade hits with the game's data, and a bout replays the same from the same pads.
  Against the phase's design (2026-10-30; stages A .. E): A research (the shape lists' sources, the round flow, the battle table)
  in `06` / `formats/model.md`; B1 the hit shapes (export, builder, golden); B2 the bout core (`engine/bout.gd`, the sides, the
  contact / damage / life test, the replay hash); C the rounds (`engine/round.gd`: clock, K.O., time up, ring out, restart, with
  tests); D the viewer (`viewer/fighter_rig.gd`, `--p2`, the P2 keys, `--p2-pad=` bits or a pad record file and `--record-pads=`
  (`engine/pad_record.gd`), the HUD line, `remake/README.md`, close-ups); E the free run against the game (`SC3_FREE`, the frames
  to the first difference, floors per capture). Every risk of the design has its check (`tests/test_bout.gd`: memory overlaps,
  each side's own clips, the replay hash, the unported-call list; the tick ~12 ms). Outside the phase by the design: the AI
  (phase 6), round cinematics, character select, hit sparks. The open fidelity items below are not part of the phase's checklist.
  **Design closed (2026-10-31)**: the last piece of stage D, the pad record files (`engine/pad_record.gd`, `--p2-pad=<file>`,
  `--record-pads=`, `tests/test_bout.gd` `_record_test`), is in the repository; the four free runs keep their floors (sets 15 / 5 /
  10 / 23: positions within 1 cm for 98 / 205 / 74 / 79 frames, the game's motion ids for 248 / 202 / 693 / 348; after phase 3's
  stage D: 97 / 205 / 82 / 79 and 569 / 202 / 693 / 456), and the hit test
  builds no triangles for inactive capsules (`HitTest.quad_tris`: an inactive shape of `motion_world4.json` held non-finite
  corners; no pair test reads them).
  `engine/bout.gd` (`Bout`) runs both sides (`engine/fighter_motion.gd`) in one memory model in the game's frame order (`06` 8.0:
  the attack update, each side's 1ST task with its pose, the world step, the 2ND tasks, the rounds). Ported from B03:
  * the motion-script VM with its natives, queries and gameplay commands (`motion_vm.gd`, `motion_query.gd`, `motion_cmd.gd`),
    now with the damage commands 36 .. 39 and the defender's hit class FUN_001daac0 (`09` 4);
  * the input: pads decoded into the input history, the command match;
  * the world step: body push along the push axis, which now follows the bearing (`WorldStep.track`); the stage push; the
    ground pass and legs; throws; the hit detection on the weapons' hit shapes; the defender's copy of the attacker's attack
    record; the contact pass; the hit reaction with damage, K.O. and life;
  * the collision shapes: FUN_001b8600 with the executable's body table and WEAP chunk 1 (`engine/hit_shapes.gd`,
    `formats/model.md` 7.1);
  * the battle table of the executable (knockback rows, guard-impact windows);
  * the rounds (`engine/round.gd`: clock, time up, K.O., perfect, ring out, draw, round wins, next round, match end).

  The viewer shows the bout (`viewer/fighter_rig.gd` for each fighter, `--p2=` the other one, `--p2-pad=`, a HUD line with lives, clock
  and round; `docs/samples/remake/viewer_0008_0014_stage0102_bout_*.png`). Tests: `tests/test_bout.gd` checks an A hit's
  contact, damage and reaction, a K.O., the replay hash of 120 frames, the rounds' outcomes, and the sides' own clips.
  Against the game, the attract's AI pads (`SC3_FREE` in `test_motion_vm.gd`, `motion_world2.json`, one round from its fight
  phase) drive a free-running bout: every position within 1 cm for 98 / 205 / 74 frames and every motion id for 248 / 202 / 693
  (sets 15 / 5 / 10; the check fails below these; now 97 / 205 / 82 and 569 / 202 / 693, see Phase 3 below) after the fixes this
  check found (the body point and followed point of the
  world step, the attack end's pending attack, the look weight per side, the hand IK's switch (then read as the weight +0xc30; it is the motion's IK flag +0x1d60, `formats/animation.md` 4), the frame counters, the
  weapons' translation x the fighter size +0x3c0, the guard's knockback kept (`09` 6), the body list +0x200 mapped in the
  check's loaded state; the shorter runs first broke on rounds mixed by the check itself).
  The weapons [C capture]: a weapon slot is the clip's translation in its parent's frame x pose object `+0x3c0` (the fighter size,
  `formats/animation.md` 2.3), not the raw clip value: Tira's ring blade stood 7 cm off and her attack made contact a frame
  early (set 10, frame 228); with the export scaling it set 10 follows the game's motions 424 frames instead of 72
  (`docs/samples/remake/viewer_0152_0008_stage0102_bout_weapon_size.png`). A weapon slot without a bone (`buki_2` of a
  one-weapon fighter) stands on the root slot as in the captures. Parent byte -1 is a skip mask in the sampler
  (`uStack_c0 |= 1 << (0x16 + i)`: the slot keeps its previous value) [C code]; the pack's most common placement that the export
  bakes in its place is the remake's choice for poses without the motion VM (`--vm=off`).
  Set 5's body push at frame 242 (the game pushed both fighters, the port none) was the check's own gap: its loaded state
  mapped only the hit list +0x210, so the shape phase found no body spheres; with +0x200 mapped the push equals the game's
  within 0.5 mm. Its next difference, the guard standing still after a guarded hit, was the port's (`09` 6).
  The next differences [C capture, open]: set 5 frame 358, P2's channel-0 motion 0x47 where the game has 0x4a; set 10 frame
  230, P1's reaction slide after the (now right-framed) contact (the motion ids stay equal until frame 849); set 15 frame 252,
  set 15's legs (fixed): Kilik's feet drifted 3 cm in his guard stance because the port's legs followed the look's turn of
  koshi; in the game the look turns koshi after the legs are posed and the leg IK roots the hips on the turned koshi and pulls the
  ankles back to the plant's targets (`formats/animation.md` 2.3, from `motion_world4.json`, which captures the leg chains and the
  look state). With it every body slot of both fighters matches the game to 1 mm through frame 252 (the knees too, once the
  chains turn with koshi before the solve), Yun-seong's sword to 5 mm (the weapons blend their locals on their bones), and the
  root slot blends at a cross-fade. Open [C capture]: the push at frame 253 (the game 1.6 cm, the port 0.46 cm) - on the
  captured arrays moved back by the push the nearest body spheres (the ankles, slot 21) are 2 mm apart, so the game's push is
  not explained by the final arrays; the arrays as the world step sees them (before the leg IK) are not captured. 2026-11-02, the
  push dissected [C capture; the pair's weight and radius L]: it is the shape phase, not the cylinders (the root slots are 1.14 m
  apart, the reach 0.6 m), and the only overlapping pair is the ankles (slot 21 against slot 21, radii 0.142 + 0.142, weights 0.2).
  The game's push over the mass shares (frames 252 .. 260: `+0x4390` / `+0x4394` of both fighters) implies depths 0.0031 / 0.0162 /
  0.0097 / 0.0076 / 0.0076 / 0.0083 / 0.0086 / 0.0075 / 0.0027; the port's are 0.0029 / 0.0044 / 0.0048 / 0.0064 / 0.0086 / 0.0106 /
  0.0117 / 0.0107 / 0.0094, i.e. the game's ankles are 6 cm closer than the port's at 253 (centres 0.203 m apart against 0.262 m)
  and then stay ~0.246 m apart while the port's close to 0.226 m. The port's pair distances are the same with `SC3_FREE_LEGS=off`
  and `SC3_FREE_IK=off` (its legs act after the push). Remembering the cross-fade's previous pose (`FighterPose._prev`) as the world
  step leaves it (after the push, the ground pass and the leg IK) gives 0.0030 at 252 but 0 at 253 (the game 0.0162) and was not
  adopted. So the game's pre-IK ankles differ from the port's [L]. The arrays as the push saw them can be captured after all
  [C capture, 2026-11-02]: the body spheres' shape objects (list `+0x200`) keep their world centre at `+0x30` and only the body push
  updates them, so `tools/motion_capture.py --world` reads them per frame (`body`; `motion_world5.json`, 6000 frames, and
  `motion_world6.json`, 12000 frames: the attract sequence of `motion_world4.json`, sets 4 / 9 / 13 / 18 / 23 / 28; the sequence
  of `motion_world2.json`, set 15 among it, did not come back, so frame 253 itself is not re-measured) and `SC3_FREE` compares them
  with `WorldStep.centres` (`SC3_FREE_BODY=<frame>` prints the spheres of that frame and its neighbours, `SC3_FREE_BODY_ALL=1` a
  line a frame and fighter with the root's error and every sphere's, absolute and relative to the root). Where the bout follows
  the game the port's centres equal the game's to 0.1 .. 0.5 mm (set 9, P2, frames 171 .. 205), while the final arrays differ from the
  pushed ones by 1 .. 3 mm. First results: the pose before the leg IK is right while the bout follows the game, but a kicking leg
  is far off at the kick's start: set 23 frame 170, P1's foot sphere stands at z 0.495 in the game and -0.029 in the port, while the
  game's final foot is at -0.020 and the port's final one within 1.4 cm, i.e. the game's leg IK pulls the foot back by half a
  metre and the port's foot is already near the final one before it [C capture; corrected 2026-12-07: "why: open, H: the port's
  pre-IK legs carry the plant or the cross-fade lag"]. The cause was the place of the cross-fade: the game blends at the leg
  pass's end, after the body push, the legs and the lift (`formats/animation.md` 2.3, [C code; C capture]), so the spheres the
  push reads stand on the unblended pose, while the port blended at the pose's end, before its world step. Making only the
  cross-fade's source the final matrices (`FighterPose.remember` after `apply_world_slots`) had been worse on this measure
  (frames whose root-relative sphere error is over 10 mm in the first 80 frames: set 13 68 -> 124, set 23 56 -> 133) and was not
  adopted; moving the blend itself to the leg pass's end (`PoseBlend` in `GroundPass.ground`, toward the last frame's final
  array) takes the measure from 47 to 39 (set 13 of `motion_world5.json`) and from 45 to 1 (set 23 of `motion_world6.json`), the
  median of the frames' worst sphere from 47 / 47 mm to 8 / 6 mm, and set 23's hit log now equals all three of the game's events
  (its first 1 cm position difference moves from frame 235 to 336) [C capture, 2026-12-07]. Kilik's staff (`buki_1`) was 7 cm off as well: the weapons now follow their bones' final pose (`formats/animation.md`
  2.3); his `buki_2` (parent byte -1, the skip mask) still stands 7 cm off.
  The tick of two fighters takes ~12 ms (it took 25: the memory model's region lookup is now paged, the hit test reads each
  shape once, the body push each centre once); the viewer runs at most 4 ticks a frame.
  The other fighter has its own face, fingers, mechanisms, effects (a second FighterFx) and SE sounds, and keys (I J K L,
  Y U O P), voices, lip sync and breath (StageBreath side 1). The rounds start the victory motions (winner 0x1000, loser 0x2000) in phase 5's scene (FUN_001ad970: the
  opponent hidden, the victory camera of director mode 10 on a record by the result code, mode 0xb without a winner), take the button skip of
  phase 5 and place the fighters again for the next round (`FighterMotion.place`). The K.O. replay: the game records it only in
  scenes 1 / 2 / 3 / 8 / 0xd / 0x19, not in the attract bout (scene 9); phase 5 ports it (`engine/ko_replay.gd`, `06` 2). Not in the bout, by the plan's phases:
  the AI (phase 6, table row 6: the CPU opponent is that phase's deliverable, not phase 2's);
  the attract's intro pose (motion 6 on the demo's flag 8, set only by demo code [L]).

**Phase 3 (complete combat), started 2026-10-31.** Most of the combat code is already ported: the contact pass with the guard
decision, hit reaction, damage pools, throws, wall hits and ring-out. So the phase is mostly verification against the game, plus
closing the gaps that verification finds. It has five stages:

* A: the hit log against the existing captures.
* B: research for scripted pads. B03's `sc3_ai_apply_pad` hook at 0x2356e0, the bout's frame counter, forcing the attract's
  fighters, and proof that the AI changes only the pads.
* C: the scripted-pad tool and its scenarios: guard / chip; counter / trade / clash; guard and just impacts; throw / escape;
  juggle / bounce / down hit; wall / ring-out.
* D: the fixes, each with a regression test. Command 46 BEGIN_STUN is hooked but has no handler; also ANCHOR_POSE, commit
  transition 2 under a throw, 0x7d2, and the free runs' first differences.
* E: the docs.

The phase is done when three things hold: the one-step check reproduces every game event; the free-run logs are equal up to the
first position difference; and every scenario type has its capture.

**Stage A is done (2026-10-31).** The hit log is `engine/hit_log.gd` / `tools/hit_log.py`, checked in `tests/test_motion_vm.gd`.
Results (`09` 9.1):

* One step: 66 of 68 events equal on `motion_world2` and 145 of 154 on `motion_world4`.
* The free runs: the hit log first differs only after the positions do.
* Found: the attract demo's life rule (damage scale 0, then life 1 at round frame 1357) and four missed contacts. Both go to
  stage D.

**Stage B is done (2026-10-31).** The pads are replaced in front of the CPU input step's dispatcher, not in `sc3_ai_apply_pad`:
about 60 tactic functions write the pad directly (`07` 3.3).

**Stage C is done (2026-10-31).** `tools/pad_script.py` patches the dispatcher's call to a stub that plays a pad table per fighter
during the fight phase. `motion_capture.py --pads` captures the scenarios of `tools/pad_scenarios.json`; the capture is
`motion_pads1.json` (`09` 9.2). Results:

* One step: 66 of 67 events equal. The other one is the director's life drop at fight frame 1200; the floor is in `HIT_FLOORS`.
* Covered: guard, hit, heavy / combo / down hit, impact clash, just impact, throw catch and escape.
* Found: a second attract no-damage rule, the ratio 0 at full life (`06` 3.3, `09` 9.1). Also: PCSX2x6 dies on a PINE write into
  compiled code, so the patch goes in before the first bout.
* Not covered, left to stage D's captures: clash, trade, guard impact, ground bounce, ring-out and a wall-hit reaction. The
  round-1 placement varies, so a fixed script does not reach the same edge or wall.

**Stage D is done (2026-10-31 .. 2026-11-01).** Every item the plan names is ported or measured, each with a regression test
(`tests/test_motion_vm.gd`, `tools/test_pad_script.py`):

* Command 46 BEGIN_STUN (`motion_cmd.gd`) turns the battle setup's stun level into the states 4 / 5 / 6 and starts the gauge
  words +0x26cc / +0x26c8 / +0x26bc; the per-frame gauge FUN_001e8428 (`MotionVM.stun_gauge`, after the integrate step) counts
  it down and resets the abilities on expiry (`MotionVM.ability_reset`, shared with the hit reaction). `09` 3.1 [C code]; the
  reading as a power-up of the fighter's own attacks is [H].
* Command 56 ANCHOR_POSE writes the anchor matrix the game builds (`animation.md`); checked on one clean step of
  `motion_world4.json` [L]. Query 0x7d2 is POINT_ON_GROUND, not a sound query (`06` 8.0.2): `StagePush.point_on_ground` with the
  weapon-tip table, also the toe probes 0x21 / 0x23 of the stage push's ring-out case.
* The attract director's life rules (`engine/attract_director.gd`, run by `Bout`): infinite life at the intro, P2's life 1.0 at
  fight frame 1200 (`09` 9.1). All 2 + 5 + 1 life drops of the three captures are reproduced.
* Commit transition 2 and command 43 under a throw (`MotionVM.commit_transition`, `BattleStats.thrown`): the bearing gains the
  throw clip's base turn; the throw is counted in the statistics (`06` section 12).
* Found by the one-step and free-run checks and fixed: a new attack evaluates its window at once (FUN_001b5ed0 inside
  `sc3_motion_start`, `06` 8.0: the second hit of a combo was missed); the 1ST task restarts the hit counters (`07` 6.6); the
  pose evaluator stores the root yaw in each used layer's +0x9c, which command 13 FACE(-1) turns the facing by (`06` 8.0,
  `animation.md` 2.3: after a throw or reaction clip the facing was a quarter turn off and the free runs drifted).
* Results (`09` 9.1): the one-step hit events equal 68 of 68 / 152 of 154 / 67 of 67 (`motion_world2` / `motion_world4` /
  `motion_pads1`; were 66 / 145 / 66) and 23 of 23 on the new `motion_pads3.json`; the two misses and the early contact at
  5:320 lie inside the capture check's 2 cm band [L]. The free runs follow the game's positions within 1 cm for 97 / 205 / 82 / 79
  frames and its motion ids for 569 / 202 / 693 / 456 (sets 15 / 5 / 10 of `motion_world2`, 23 of `motion_world4`; the hit log
  first differs at 159 / 249 / 167 / 176): set 15's worst position over the run is 0.14 m (was 2.15 m).
* The new capture (`09` 9.3): scenarios can place the fighters (`place`, `tools/pad_script.py`), so `motion_pads3.json` holds a wall
  contact and slam, an edge with a ring-out (round result 3) and a ground bounce.
* **Whole bouts equal** (2026-12-23, `09` 9.3): four scripted bouts at a wall (`shake_slams1.json`: slams, guards, combos) run free from the fight's first
  frame to their ends without a difference in positions, motions, lives and hits (2,544 frames, 23 hits), and after them 27 rounds more, 16 scripted and 11 of
  the computer players (`motion_pads4`, `motion_joints8`, `motion_rounds1`, `ai_attract4`, `ai_training3`, `ai_standard2`: 33,065 frames, 343 hits). On the way seven faults were found and
  fixed: the backturned flags' pause word, the pose object's size word, the legs under the look, the hand IK's gate and targets, the
  flags' snapshot, the damage ratio's stance row, the feet task's flags and contact frames. The older captures' floors above were measured
  before them; those files are no longer at hand, so the floors were left as they were.
* Not covered, by nature: guard impact 0xc / 0x12 (another fighter's stance), forced recover and the battle-rule-only types (`09` 1).
  Set 15's position floor fell 98 -> 97 with the layer yaw store, which is the 1 cm threshold, not a regression [C bisect,
  2026-11-02]: of the stage D changes only that store moves it (each other one off leaves 253, all off gives 254), the event is the
  ankles' push of frame 253 (5.1 above) with P2 about 9.9 mm off without the store and 10.1 mm with it, and the store brings the
  facing to the game's (P1 0.0354, was 0.0359).
  What stays open is in the table of stage E below.

**Stage E is done (2026-11-02).** The results are in the documents they belong to: the hit log and its checks, the scripted bouts,
walls and edges (`09` 9.1 .. 9.3), the stun gauge (`09` 3.1), the attract life rules (`06` 3.1 / 3.3, `09` 9.1), the pad hook
(`07` 3.3), the changes the checks found (`06` 8.0, `07` 6.6, `formats/animation.md` 2.3) and the corrections register of
`README.md`. The last take, the body spheres' pre-IK centres (`body`, `motion_world5.json` / `motion_world6.json`), is in 5.1 above
and in `tools/README.md`.

**Phase 3 is done (2026-11-02)**, with the gaps below. Its three conditions:

| Condition | Result | Check |
|---|---|---|
| the one-step check reproduces every game event | 68 of 68 / 152 of 154 / 67 of 67 / 23 of 23 (`motion_world2` / `motion_world4` / `motion_pads1` / `motion_pads3`); 46 events of `motion_world4` fall in steps where the game ran no world step and are not comparable; the 2 misses (23:643, 23:1120) and the port's early contact at `motion_world2` 5:320 lie inside the capture check's 2 cm hit-mask band [L] (`09` 9.1) | `HIT_FLOORS` |
| the free-run logs are equal up to the first position difference | the hit log first differs at frame 159 / 249 / 167 / 176 of sets 15 / 5 / 10 / 23, the positions at 97 / 205 / 82 / 79: the logs are equal up to the first position difference and 44 .. 97 frames beyond it; the motion ids hold for 569 / 202 / 693 / 456 frames | `FREE_FLOORS` |
| every scenario type has its capture | all but guard impact 0xc / 0x12 (needs another fighter's guard-impact stance), forced recover (2), the types 3 / 0x10 / 0x11 and the state hit 0xe (the battle-rule override, `09` 1): not capturable in the attract (`09` 9.3) | `motion_pads1` / `pads3`, `motion_world4` |

Open after phase 3, by what takes it (a phase marked [L] is a reading, not a finding):

| Item | State | Takes it |
|---|---|---|
| position differences of the free runs: 1 cm after 82 .. 735 frames (2026-12-11; 79 .. 205 at the phase's end) | **closed** 2026-12-23: 42 rounds of eleven new captures follow the game to their ends, the worst position about 1 mm off (`09` 9.3). The older captures (`motion_world2` / `4`) are no longer at hand, their floors stay as measured. Before: two measured causes, both in the pose before the leg IK (5.1 above): the ankles' push at set 15 frame 253 (the game's depth 0.0162, the port's 0.0044) and a kicking leg half a metre off at the kick's start (set 23 frame 170); blending with the final matrices is worse; `motion_world5/6` carry `body` for it, with no floor yet (the first sphere mark falls on the start transient) | continued verification |
| the wall sliding of `motion_pads3` set 1, frames 313 .. 337: the port's x up to 1 cm beyond the game's | **closed** 2026-12-23: the wall scenarios taken again follow the game to their ends (`09` 9.3) | - |
| the stun states' values at an attack's start, FUN_001e8b30, and the aura FUN_00210a50; the stun levels 1 .. 3 | **ported** 2026-11-26: FUN_001e8b30 (`MotionVM.attack_setup`, phase 6.13c) and the aura (`FighterFx.aura_step`, 6.13d); the levels 1 .. 3 come from the charge motions' scripts (opcode 20 on value 19 in motions 0x8f / 0xa1 / 0xa2 of every package) and the K.O. replay's state restore FUN_001b1d30 [C data / code; corrected 2026-11-26: "the levels have no arcade setter"]; the charge's levels and their timing equal the arcade's training tick for tick (`09` 3.1, `test_soul_charge.gd`, 2026-11-26); the aura's words, sprite groups and lights at levels 0 .. 4 equal a captured training Soul Charge (`aura_training1.json`, `formats/motion-commands.md` 5 "Stun aura"; 2026-11-26); the stun states' values (FUN_001e8b30) and the levels 5 / 6 are checked on the decompile only [corrected 2026-11-26: "no capture of the effect state leaves level 0"] | continued verification |
| the battle rules' paths (called the training mode's calls before 2026-11-22): the stun reset FUN_001d49c0 (rule 0x4b), the contact pass FUN_001d58f0 (0x32 / 0x19 / 9), the flashes of 0x15 / 0x53 (FUN_001d5550) (`MotionVM.log_unknown`) | logged, not ported; 2026-11-22: the arcade sets only the Legend mode's rules 0x1d / 0x1e (and rule 0 by the store's pass; training sets none), so every logged path is console-only; the rule store, its readers, the life rate with 0x2d / 0x2e / 0x3e / 0x53 and the local console rules 6, 0x11, 0x4e, 0x59 are ported (`engine/battle_rules.gd`, `test_legend.gd` `_rule_paths`; `formats/stage-geometry.md` 6 "What the arcade sets") | none in the arcade (a console mode only) |
| the mode-2 branch of `sc3_fighter_ready` (FUN_001eb1f0; its object at +0x22d0 is not captured) and the other logged calls (the throw damage's option factor FUN_001d5670, the ability's random damage factor FUN_001a1eb0, the ring-out in state 0x27, the statistics counter FUN_001fff48, command 38's drain display) | **closed** 2026-11-23 [C code]: `DAT_00419d02` = 2 is the loading profile (FUN_001a8b10: the battle's set-up and the next battle's reload set it, the battle task sets 1 once the files are in; live 1 in the fight), which the port runs through its battle load since 2026-11-23 (`engine/battle_load.gd`, `03` 2.4.1 "The battle load"; `HitResolve.ready`'s profile-2 branch ported, its log gone; corrected: earlier "which the port, loading before the bout, never has (the log stays as a guard)"); FUN_001d5670 is the battle rules' damage factor (1 without the console rules, `BattleRules.damage_factor`), FUN_001a1eb0 the clock factor of the ability bit 0x80000 (Legend skill 0x12, 2 - seconds left / limit, `HitReact.clock_factor`), both ported; the ring-out in state 0x27 is Night Terror's return (result 8, phases 0x1c / 0x1d, ported: `RoundFlow.ring_return`); FUN_001fff48(0xc) sets the attacker's event bit 0xc of its ability block (ported); command 38's FUN_001e93d8 is empty (8 bytes) | - |

**Phase 4 (content)**, stages A .. G (2026-11-02 .. 2026-11-21):

* **A: what a bout loads** (`04-content-tables.md` 2.2 / 2.2.1, from the B03 decompile): a fighter is the triple (id, k, w), `k` the variant of its
  CHAR block (costume = k & 1, colour = k >> 1), `w` the weapon index of its WEAP group (default: the costume's); the voice flag is the text language
  (half B = +180 = English [C]: the same flag and alt-voice gate pick the streamed voice.afs language, docs/04 2.2); Abyss and Night Terror play Zasalamel's and Nightmare's KH11 packs on their own models (exported once more on them with their own weapon layers, `formats/animation.md` 2.4), and Olcadan is the
  random-fighter id. `engine/roster.gd` (`Roster`) holds the rows, the three slot functions and the random fighter's pick (FUN_001a1568, two a load: `04`
  2.2.1 "Olcadan's reload"); `ViewerCatalog` and `tools/viewer_assets.py` follow it (`make import` copies every costume and colour, Abyss / Night Terror and Olcadan's
  body: 168 fighter files).
* **B: the smoke run** (`tests/test_content.gd`; `SC3_CONTENT=1` runs everything: every fighter file of the viewer assets against Mitsurugi on random
  pads, all 30 roster entries (since 2026-11-21 Olcadan's six bodies too, each with a random pick's pack and its weapon 7, as the battle load gives him), and every one of the 65 arena files with two Mitsurugi on its collision table and light table; the default run takes three
  fighters and three arenas, about 20 s; `SC3_CONTENT_ONLY=coverage` calls every command and query the packages' scripts use, 169 of them, on a bout).
  Result: no number leaves its range, every fighter acts, the VM logs no new port gap, and since 2026-11-21 no query is without a handler (the last one, 0xfa1, is the event clock's time window, `MotionQuery._event_window`, `test_motion_vm.gd` `_event_unit`; the queries 0x3e8 / 0x3e9, first taken for the
  effect system's slots, are the fighter's cycle counters and are ported, `MotionQuery._cycle`, `test_motion_vm.gd` `_cycle_unit`). It found one defect: a fresh bout's fighters lacked the status flag 0x1f (FUN_001d68f0 sets it, no script
  touches it), which lets gravity act on the vertical inertia, so a fighter launched twice in the air rose without end (`FighterMotion.round_init`,
  `test_bout.gd` `_gravity_test`); the captures never showed it, their fighters come from the game's memory. Six console-only arenas (stage ids 40, 41, 48 .. 51:
  a4 slots 674, 688, 750, 764, 778, 792) have no start record in the table: the game's `FUN_001aef88` does not bound the id and would read other tables' bytes, so there is nothing to port
  and they are placed with `FightStart.place(-1)` (the usual record, the fighters either side of the origin; `06` 2.3). **Render and camera checks of the arenas** (2026-11-03, same file): each
  arena glb has meshes with materials in a finite extent, and the stage's systems (node animation, texture flip-books, vertex lighting, effect objects, wind, background, screen
  filter) bind and step 30 ticks with every node's transform staying finite; the GameCamera follows the arena's bout with finite numbers in the game's ranges and no fighter
  staying out of its view for 120 ticks; and `tests/test_throw_camera.gd` (`SC3_A4_DIR`) plays all 116 a4 camera tracks frame by frame with the loop (`stage-geometry.md` 7). The smoke found ten arenas where a fighter standing idle fell at once from the standard start points. Six of them were a port defect
  (corrected 2026-11-21): the port took the highest collision polygon over the point as the start floor and stood the fighters on a polygon 14 m above the ring
  (0250 / 0257, stage 14, an arcade arena; 0442 / 0449 / 0456 / 0463, stage 26), while the game's start probe takes the first floor polygon of the (x, z) cell
  without ring-out and water (`06` 2.3; a capture of the attract bout forced onto 0250 has both roots at y = 0.004, the port's answer now: `FightStart.start_floor`
  on `StagePush.floor3`, `test_start.gd`). The viewer's other floor lookups (P2's springs, snow and rain, drifting grass, the fighters'
  dust and sprites, the breakable codes and the throw camera; P1's springs and ring-edge level took a ray 0.3 m around the feet) were
  physics rays on the highest polygon too and met the same kind-3 ring-edge polygons: on stages 14 / 26 everywhere (P2's springs held
  14 m up), on the 46 stage files with ring-edge bands at the ring's edge (corrected 2026-11-21): they now ask the game's queries on the table in each caller's mode
  (mode 0, the throw camera mode 1; `stage-geometry.md` 6, `test_viewer.gd`, `docs/samples/remake/viewer_floor_0250_p2_springs_before_after.png`). **Four arenas still drop a fighter, all of stages outside the arcade's stage grid** (neither the stage grid, the random stage table nor a fighter's home stage holds them, `04` 2.2.2; the only setter is the a3 scenes' command 4004, `04` 3.2): no floor polygon under
  P2's point (0474, stage 27), two levels (0488 / 0495, stage 28: P2 starts on a platform 11.2 m up, P1 has no floor) and a table that does not reach the start
  points (0592, stage 35): 27 and 28 are ending-scene sets (Setsuka's, Lizardman's and scene 0048's endings set them with 4004 and place their actors themselves), 35 has no setter among the paths read, and the only a3 scene the arcade plays, the Standard ending (0x4b / 0x4c), sets none of them, so no Standard, Legend, versus or training bout starts on any of them [C code; L: no ending starts a round; the demonstration (mode 10) that would read a stage record is dead code, `04` 3.2]; forced onto 35 the game drops both fighters too, who fight on at its lower bound y = -40, the port's (`light_lightning0592.json`) [C capture, 2026-12-24] (`DROP_AT_START` in `test_content.gd` keeps the list exact and fails when it changes).
* **C: Abyss, Night Terror, Olcadan**: the first two play on their models with the packs of the fighters the game remaps them to (`FighterRig` gives the bout
  their own fighter id; the donors' bones match by name: 111 of 133 / 109 of 130 nodes, the rest are spring and weapon bones); Olcadan's cell is the random pick on his own body (CHAR block 26, `fighter_0164 .. 0169`) with the pick's pack and weapon: the
  captured (computer-chosen) fighter objects hold id and CHAR source 0x25, the pick as resource id and w = 7 (20 settled states of 5 captures, `test_roster.gd` with
  `SC3_MOTION_CAPTURE`, `04` 2.2.1); `FighterRig.own_pack` / `FighterMotion._spawn` write those words, `SelectModel.resolve` builds the side, `tests/test_select_model.gd` /
  `tests/test_select.gd` check it. A human's select gives his body the cell's variant k (0 .. 5) and the pick's weapon 7, as a computer's, and every round draws another fighter
  (`04` 2.2.1 "Olcadan's reload", corrected 2026-12-23); a pick without its files (only in a partial asset set) is drawn again.
* **D: costumes, colours, voice**: every variant is a glb of its own; the fighter glb of a fighter with two voice sets also keeps the other language's
  package (`extras.sc3_sound.voice_alt`, viewer `--lang=ja|en`, English by default, the streamed lines too).
* **F: the character select** (`select/select.tscn`, state and rules in `engine/select_model.gd`, `tests/test_select_model.gd`, `tests/test_select.gd`;
  `docs/samples/remake/viewer_select_screen.png`): functional; the game's own cell grid, neighbour table, RANDOM roulette and variant step are ported (`04` 2.2.2), its buttons (a confirm group, no cancel) are decoded and the 40-second timers ported (2026-11-22, `SelectModel.step`), its animation and 2D sprites are ported (2026-11-22, `select/select_view_2d.gd`); the game's human select has no weapon step (`w = k & 1`), the weapon table that bounds the weapon step is B03 0x455588 (`04-content-tables.md` 2.2.1).
  Its second phase is the game's **stage select** (2026-11-21; states 4 .. 6 of `sc3_charselect_main`, shown in training and in versus with the operator's
  STAGE SELECT on, else the route or a random stage): a cursor on the stage grid (B03 0x4d2da8, 27 (stage, layout) codes, the layout in bits 8 .. 11) along the
  same neighbour table, starting on the RANDOM cell, which draws from the random stage table B03 0x455450 when the cursor arrives (four-pick history, at most
  four draws; `SelectModel.move_stage` / `draw_stage`, `Roster.RANDOM_STAGES`). The decode fixed the grid's layout bits: cells 20 / 28 are layout 2 (a4 0164 /
  0190), not layout 1 (`test_roster.gd`). Decoded since (`04` 2.2.2, 2026-11-21): the stage timer counts 40 real seconds, the layout step is dead code, and in versus the challenger picks the stage (the remake reads P1's keys).
* **E: the alternative weapons** (WEAP w 2 .. 7 of every fighter): the weapon is a file of its own and is put on the body when the fighter loads (design chosen
  2026-11-02 over a glb per costume / colour / weapon combination, about 2.4 GB). `fighters/fighter_NNNN.glb` is the body with `extras.sc3_mount`
  (the hands' rest, the weapon scale, the engine number the weapon's bones count from); `weapons/weapon_NNNN.glb` (233 files, one per WEAP slot) holds
  the bones, the rigid and skinned parts and `extras.sc3_weapon` (springs, mechanisms, hit shapes, sound bank, hand IK mode, env / light tables);
  `engine/weapon_attach.gd` (`WeaponAttach`) adds the bones to the fighter's `Skeleton3D`, moves the parts onto it and merges the extras into the fighter
  root's, so FighterRig, SwingSystem, WeaponMech, HitShapes and the viewer are unchanged (`formats/model.md` 5.9). Parity with the single-file export:
  58 fighters, merged extras equal, bone rests within 2e-6, skinned vertices within 5e-5 (Python) / 3e-7 (loaded in Godot); the spring captures of
  Setsuka and Raphael give the earlier numbers (worst 1.6e-6 m for the weapon spring), `test_weapon_attach.gd` checks the attach on real files. The select's
  weapon step (R / `/`, `SelectModel.weapon`), `--weapon=` / `--p2-weapon=` and `tests/test_content.gd` (`SC3_CONTENT_ONLY=weapons`: every weapon of every fighter in a short
  bout, its springs and hit shapes resolved) use it. The three missing packages (Hwang 438, Li Long 550, Amy 606) and the four old-format ones (590 / 591 /
  598 / 599) are not offered: no arcade path loads them (the human select stores `k & 1`, a computer pick draws below the weapon table's count, a computer-chosen
  Olcadan's pick takes 7; `04` 2.2.1).
* **G: closing** (2026-11-21): the stage select (stage F), the start floor (stage B: the game's probe on the collision table, six of the ten
  drop arenas were a port defect), the weapon packages no arcade path loads (stage E), and the full smoke run below.

**Phase 4 is done (2026-11-21)**, with the gaps below. Its conditions:

| Condition | Result | Check |
|---|---|---|
| every fighter block plays | the 30 roster entries (Abyss and Night Terror on the donors' packs, Olcadan on his own body with the pick's pack and weapon), every costume and colour (168 fighter files) and every weapon of each group (233 weapon files) run a bout on random pads: no number leaves its range, no port gap outside `COVERAGE_GAPS` | `SC3_CONTENT=1` (fighters, weapons, coverage) |
| every arena plays | all 65 arena files (the 27 cells of the stage grid among them) take a bout on their collision and light tables, their systems step with finite transforms, the GameCamera follows with no fighter out of its view for 120 ticks; four arenas outside the stage grid drop a fighter from the standard start points (stage B) | `SC3_CONTENT=1` (stages), `DROP_AT_START` |
| character and stage select | the game's grids, neighbour table, RANDOM roulette, variant step, stage select and random stage table; the choice reaches the bout (fighters, variants, weapons, packs, stage) | `test_roster.gd`, `test_select_model.gd`, `test_select.gd` |

Open after phase 4, by what takes it (a phase marked [L] is a reading, not a finding):

| Item | State | Takes it |
|---|---|---|
| the stage cursor's side (the challenger in versus) and a computer side's state 2 (the timers, their blink and forced confirm: ported 2026-11-22, `SelectModel.step`; the Legend mode's state 2 / control 2, the second pick from the same pad: ported 2026-11-22, `SelectModel.waiting` / `driven`) | decoded (`04` 2.2.2), ~~not ported outside the Legend mode~~ **ported** 2026-11-22 (the challenger picks the versus stage, `SelectModel`) | - |
| the select's animation and its a2 sprites | decoded 2026-11-21 (`04` 2.2.2: the a2 bundle 0037 and the backgrounds 0038 .. 0040, the cells' and cursors' frames and motion, the title, the 2D background, the preview tasks, the previews' smoke: bone emitters with three particle layers on the MOYA sheet, the 3D background: an arena-model `STG_MDL` task with its own lights); the 3D half, the smoke, the 2D sprites and the timers ported | phase 5 (game flow), in this order (2026-11-22): (1) ~~decode the select's camera and the previews' placement~~ done 2026-11-22 (`04` 2.2.2 "The camera and the preview placement", checked on a capture), (2) ~~a converter for the a2 slots 0037 / 0038 .. 0040~~ done 2026-11-22 (`select_ui.glb`, `select_motions.glb`, `select_bg_0038..0040.glb`), (3) ~~the 3D background and the previews on the select's MOTION bank~~ done 2026-11-22 (`select/select_view_3d.gd`, `engine/select_preview.gd`), (4) ~~the smoke~~ done 2026-11-22 (`engine/select_smoke.gd`, its records and emitter inits equal to the five `smoke_select` captures), (5) ~~the 2D sprites and the timers~~ done 2026-11-22 (`select/select_view_2d.gd`, `SelectModel.step`; the fonts, the SUBFACE copy, the mode window and the Legend cell not; 2026-11-22: the system fonts (`05` 4.1) and the SUBFACE copy ported, the second text engine, the window class and the Legend cell not; 2026-11-22 the window class (`05` 4.2), the second text engine (`05` 4.3: the stage name `STGNAME` and the help box's body) and the Legend panel with its cell 0x1e ported; 2026-11-22 the previews' weapon glare (GlareMan, WEAP chunk 2: `formats/model.md` 5.10, `engine/weapon_glare.gd`) ported, its fade-mode condition, WPNMDL `+0x69` and the pause not; checked on captures since 2026-11-27, `SC3_GLARE_CAPTURE`); 2026-11-28 the background's floor and wind checked live: the floor query's gates are 0 in the select and the preview stands at y = 0, the wind root's Para is the background's record and the previews' wind its emitters' (`04` 2.2.2 "The 3D background", `wind_select1.json`, `test_wind.gd`); the Legend and training selects' too (`wind_select2.json` / `wind_select3.json`); the stage select's curtain with its world map and STGNAME's dots, the stage box's "?" and the RANDOM cell's hold on the stage load ported (`04` 2.2.2 "The stage select's stage", checked against PCSX2x6 shots and `wind_select3.json`) |
| the Legend mode's cell and opponent (the human's fighter in the Legend record's variant), the Legend table's numbers | decoded (`04` 2.2.2; 2026-11-21 the record: level, wins [L], STR / DEX / VIT / LUC, EXP and its level formula, the default table, the run start, the opponents' levels and stats; ~~open: what the stats do in a bout~~ the 12 skills they set in the ability blocks and battle rules of both fighters at each round of mode 0x1b, `04` 2.2.2 "The stats in a bout", `09` 4); 2026-11-22 the remake ports the mode's bout half: `Bout.legend` (mode 0x1b's set-up FUN_001a0868: one round, 50 s, the maximum life FUN_00300340), the round set-up `FUN_00300200` at every round (`engine/legend.gd`, the skills as ability fields and as the battle rules Regeneration / Poison of `engine/battle_rules.gd`), the life rate and its puffs, the viewer's `--legend=`; not the run, the course and its opponents, EXP and the level-up in play, the result screens, the registration, the saved table or the select's Legend cell (all ported since, below); ~~no capture of a Legend bout~~ 2026-11-22 a Legend bout captured (`work/captures/legend_rules1.json`): the masks, rules, ability blocks, lives and 2 023 frames of the life rate match bit for bit (`test_legend.gd` with `SC3_LEGEND_CAPTURE`; the life update now rounds toward zero), a whole run watched (`04` 2.2.2 "A run, as the game plays it"); the round after a draw starts at the start life, as every arcade round (`06` 2.2; the port's 160 of 360 was a bug, fixed); 2026-11-22 the run decoded (`04` 2.2.2 "The run's rules": courses, groups, types, the record battles, soul points, EXP, the pool, strengthen / weaken FUN_00300be8 / FUN_00300d78) and ported: `engine/legend_table.gd` (the table, its sort, registration and save `user://legend_table.bin`), `engine/legend_run.gd` (the run, the opponents, the rows, the change kinds), `game/legend_flow.gd` (the screens, the bout in the viewer and back), the select's two picks; open: ~~the AI, the event counters FUN_002fb6d0~~ (phase 6, 2026-11-26: the AI, the statistics and the soul-point rows, `KARMANBO`), ~~the change screen's hand distribution FUN_002c4a20~~ (`legend_change.gd`), the password / 2D code (out of scope), ~~"1STA"~~ (the ranking name entry, `04` 2.2.2, 2026-11-27), ~~the screens' 2D art~~ (drawn: `legend_load.gd`, `load_help.gd`, `legend_result.gd`, `legend_change.gd`, `legend_summary.gd`, `05` 4.6; the Legend cell 0x1e and its panel ported 2026-11-22, `04` 2.2.2 "The Legend mode's cell") | ~~phase 5 (the AI, the counters with the hit code's events, the 2D screens)~~ phase 6 done |
| the a3 scenes' event commands 4006 .. 4056 and their scene player; the endings that set the stages 27, 28, 36 .. 38, 40, 41 | the commands 4004 .. 4056 decoded 2026-11-21 (`formats/motion-commands.md` 3 "scene", `formats/a3-scene-package.md` 3.3), of them the ending's and the martial-arts demos' (4006, 4008, 4013, 4014, 4017, 4032; 4042, and 5003, a no-op), 4022 / 4023 / 4050 (also KH11 commands) and the clock queries 4001 .. 4008 ported; the Standard ending's scene (0x4b / 0x4c) plays in the arcade and is ported (`03` 2.4.1 "The ending's scene"), the console's martial-arts demos a3 0xa1 / 0xa0 run in the viewer and the arcade's console attract (`formats/a3-scene-package.md` 3.3); the other endings' scenes are not played by the arcade (`04` 2.2.1, 3.2) | done for the ending; the rest has no caller |
| ~~command 4023 (all 27 packs) writes an event word read only in the battle phases 0x16 / 0x17~~; ~~4050 (`SET_WEAPON_WEIGHT`): his arcade bouts switch weight words of Lizardman's weapon file~~ | 4023 ported 2026-11-22 (`MotionCmd.event_word`, `formats/motion-commands.md` 1, 3): it writes the event block's word of its side, which only the pose step of the phases 0x16 / 0x17 reads, so nothing in a bout changes; 4050 ported 2026-11-21 (`MotionCmd.weapon_weight`): the tables of his WEAP files 464 .. 471 are empty, so his 8 calls write nothing, as in the game; they are his demonstration's, not his bouts', and leave one severed tail on with the console's weapon file (`formats/a3-scene-package.md` 3.3, 2026-12-25) | content checks (done) |
| ~~the attract demonstration's stage (mode 10: `FUN_001d45f8`, word `+4` of the fighter's record at `*0x41b21c`, -1 = the home stage), the one arcade stage path not read~~ | **closed** 2026-11-21: mode 10 is dead code (`FUN_0019f238` has no caller, the attract runs the modes 1 and 9, the pool stays zero; `03` 2.3, `04` 3.2) | - |
| the rows of 5.2 that phase 4 takes and were deferred: the soft glow's frame-alpha test (done 2026-11-28, `StageGlow.mark`, below 0x80 `marks_all` / `mark_model`), the checks of the code-only cameras against the game, ~~the 75 skinned stage nodes without an owner~~ (done 2026-12-22, the stage's springs) | deferred (5.2) | continued verification |
| the stage glb's per-triangle `sc3_ring_levels` / `sc3_surfaces` / `sc3_break_codes` and its `collision-colonly` mesh, which the runtime no longer reads (the floor lookups ask the collision table, `stage-geometry.md` 6) | kept, only `tools/test_sc3_gltf.py` checks them; dropping them changes `golden_assets.json`; measured 2026-11-21, they are worth no size work: 1.63 MB of the 440 MB of the 65 stage glb files (0.37 %; the mesh 1.54 MB, the three arrays 0.09 MB), about 0.85 MB of the 110 MB of their Godot import cache, under 80 KB of memory for the loaded stage (0578, 716 triangles); the files' bytes are in the binary chunk (372 MB), the glTF structure (26 MB), `sc3_stage_tex` (20 MB), `sc3_stage_anim` (13.5 MB) and the base64 `sc3_collision_table` (5.7 MB) | the next converter change with `make assets` |
| the weapon effects (a2 slot 5 chunk 4 `WP10`, FUN_001e04a8: per fighter and weapon index a list of ability fields, among them `+0x30`), which the arcade applies in the attract bout (mode 9) alone and only for the weapons 2 .. 7 | decoded 2026-11-22 (`09` 4), ~~not applied~~; which weapon an attract fighter carries is [L]; **ported** 2026-11-23 (`engine/weapon_effects.gd`, `tests/test_weapon_effects.gd`): of the attract's fighters only Amy's weapon 1 has a record | - |
| the coins a hit spills under battle rule 72 (FUN_002a5388, mode-2 floor; the hit sparks and command 1017), their counters and `Medal2D` HUD | decoded, not ported: only the console build's event battles (mode 0x12) and arena (`ARENASEL`, never created) load rule 72, so the arcade never spills one (`stage-geometry.md` 6 "Battle-rule pickups") | none (dead in the arcade) |

**Phase 5 (game flow)**, stages A .. I (2026-11-22 .. 2026-11-23):

* **A: the flow read from the code** (`03` 2.2 - 2.4.1, `04` 2.2.3, `05` 4.4): the scene table and each scene's length, the attract
  loop (title, rotation and Legend-boss bouts with their director, the ranking pages, the logos), the credits and the join, the mode
  select, the battle phases from the stage intro to the game over, the continue, the Standard ladder and its ending, the results,
  the rankings and both name entries, the battle HUD.
* **B: the scene manager** (`remake/engine/game_flow.gd`, `GameFlow`; `remake/game/arcade.gd` + `arcade.tscn`, the autoload that steps it
  a game frame and changes the Godot scenes; `tests/test_game_flow.gd`): boot, logos, title, the attract bouts in the viewer, the
  ranking screen, coins and credits (free play by default), the mode select with its timer, the fades.
* **C: the battle HUD** (`remake/viewer/bout_hud.gd`, from `select/hud.glb` = a2/0005 chunk 3; `tests/test_bout_hud.gd`): the frame,
  the life bars with their colour and drop chips, the round marks, the timer, the names.
* **D: the Standard mode** (`engine/standard_run.gd`; `tests/test_standard_run.gd`): the nine battles' opponents and stages, the
  run clock and score, Abyss or Night Terror last, phase 8's continue, phase 9's game over; the results' RankStan, the rankings
  (`engine/rankings.gd`, `user://rankings.bin`) and the name entry (`engine/name_entry.gd`; `tests/test_rankings.gd`).
* **E: versus** (`engine/versus_record.gd`, `GameFlow`; `tests/test_versus.gd`): the challenger's stop, the champion and its record,
  VERSUS CONTINUE?, the VS name entry, the interrupted game's resumption; the Legend run (`game/legend_flow.gd`) inside the flow.
* **F: training** (`engine/training.gd`, `viewer/training_hud.gd`; `tests/test_training.gd`): the carried clock and the time-up draw,
  the record, the CPU modes and their text, the statistics, RankTrai, the select's second pick and its prompt window (`03` 2.4.1
  "The training game").
* **G: options and localisation** (`engine/operator_settings.gd`, `Bout.match_setup`; `engine/text_bank.gd`, `tools/text_bank.py`;
  `tests/test_operator_settings.gd`, `test_text_bank.gd`): every test-menu item with its defaults, the boot's copy and the bout's
  per-mode set-up (`04` 5.1), the arcade's `--set`; the Japanese and English text banks, the Japanese glyph codes on the second text
  engine and the windows that switch to it (`04` 4.1, `05` 4.2 / 4.3).
* **H: the battle start and the K.O. replay** (`engine/round.gd` phases 6 / 7 / 4, `engine/ko_replay.gd`, `ThrowCamera.replay_start` /
  `replay_step` / `still_step`; `tests/test_bout.gd`, `test_ko_replay.gd`, `test_throw_camera.gd`, `test_viewer.gd`): the stage intro
  with the a4 track and the narrator, the entrances, the K.O. replay's ring, playback, freeze and REPLAY text, its cameras (view 1 the
  battle's type-6 GameCamera on the winner's side, checked live on `work/captures/replay_live3.json`; view 5 the pad camera, the
  AttentionCamera's eye floor of mode 3; both equal to `camera_replay1.json` on every step, 2026-12-23); Night Terror's ring-out return (phases 0x1c / 0x1d); the logged calls of phase 3 decided
  (the "Phase 3 is done" table above).
* **I: the weapon effects** (`engine/weapon_effects.gd`, `WP10`; `tests/test_weapon_effects.gd`): the ability fields of a fighter's
  (id, weapon) record in the eight modes that read them, of which the arcade has the attract bout (`09` 4).

**Phase 5's loop runs (2026-11-23)**; the finishing stages 1 .. 8 (2026-11-23 ..) close the gaps below (corrected: "Phase 5 is done", which left them to phase 7). Its condition, a full match loop with UI:

| Condition | Result | Check |
|---|---|---|
| the attract loop | boot, logos, title, the rotation and Legend-boss bouts with the director's end, the ranking pages, back to the logos | `test_game_flow.gd` |
| a player's game | coin or free play, the mode select, the character and stage select, the bouts with the HUD, the Standard ladder with continue, game over, ending and results; training to its results; the Legend run | `test_game_flow.gd`, `test_standard_run.gd`, `test_training.gd`, `test_legend.gd` |
| versus | a challenger's join in a Standard or training bout, the versus games, the champion's record, the VS ranking, the resumed game | `test_versus.gd`, `test_rankings.gd` |
| options, localisation | the operator's settings drive the bouts (clock, rounds, life rate, neutral guard) and the flow; Japanese or English by the board's area | `test_operator_settings.gd`, `test_text_bank.gd` |
| the battle's own phases | the battle load (its frames, the opponent's own-bank line, the eyelids), the stage intro and entrances, the K.O. replay (view 1 checked live) with its letterbox, narrator line and effect clears, phase 5's victory camera (its start and steps checked live on `camera_director2.json`), Night Terror's ring-out return, the battle's big texts (the round call, K.O., the results: `BattleText`, `05` 4.5, finishing 2) | `test_bout.gd`, `test_battle_load.gd`, `test_ko_replay.gd`, `test_throw_camera.gd`, `test_camera_director.gd`, `test_battle_text.gd` |

Open after phase 5's loop, by what takes it ("finishing N": the finishing stage N; "out of scope": a cabinet feature the remake leaves out, the user's decision of 2026-11-23):

| Item | State | Takes it |
|---|---|---|
| the computer players: the AI wired in (2026-11-25, phase 6 stage 6.5: brains, command VM, think, `engine/ai.gd`; the Standard and Legend levels by difficulty `DAT_0041a78c` with the continues' adjustment, the attract director's levels; `TempCpu` removed); all 69 tactics ported (2026-11-26, stage 6.6, `07` 1.10 - 1.13; the captures run only some, the rest is checked from the code); the training's CPU modes (2026-11-26, stage 6.7: the levels 1 / 2 / 4 and the STAND and RANDOM GUARD dummies, checked on `ai_training1.json`, `07` 1.14) | done; ~~open: the dummies' down + G and the combo condition of the guard's draw~~ both seen in captures (`ai_training3`, `ai_exact3`, `07` 1.14, 2026-12-23) [C capture]; the demo input (type 0x41, dead in the arcade) | - |
| the staff roll (scene 0x2f) | done (2026-11-24): `engine/staff_roll.gd` (`StaffRoll`: the script a2/0303 laid out by FUN_001ffef8 and interpreted by FUN_00200338, the picture schedule, the two slide tasks, the sprites' fades, the boxes' geometry, Start's 60-frame fade and the exit), `game/staff_view.gd`, `tools/staff_capture.py` and `select/staff_roll.glb`; equal to a captured run (96.8 s, 18846 polled records, 0 differences, the schedule's clocks exact) and to its window shots (`03` 2.4.1 "The staff roll"; `SC3_STAFF_CAPTURE`, `tests/test_staff_roll.gd`); [L] the kinds 4 / 8 / 9 / 0xb / 0xc / 0xf (absent from the shipped script) and the logo box's last float | - |
| the Standard ending (a3 0x4b / 0x4c, phase 0x19) | done (2026-11-24): `engine/ending_scene.gd` (the event block, the script's commands, the camera track on sub-camera 3, the model task's draw flag), `RoundFlow.ending_step` / `ending_starts` / `arm_ending` (the controller; the fighters' step of frame 1 runs between the first update and the first after task, `Bout._step_fighters`), the bank-3 clips (`FighterMotion.PACK_EVENT`, `FighterPose.BANK_EVENT`), the viewer's `_arm_ending` / `BoutCameras._ending_camera`, `GameFlow._ending_done` into the staff roll, the converter's `ending_0075.glb` / `ending_0076.glb`; equal to `work/captures/ending_standard1.json` frame by frame (event clock and bytes, both fighters' clip players, draw flags, the screen fade, the camera's eye; four records' reads straddle a frame) [C capture]. Every roster fighter as the human plays the scene in the port (`tests/test_ending_fighters.gd`, 2026-11-25: the human ends on clip 0x3003, the opponent on 0x3002 / 0x3004, no unported command, the whole scene with `SC3_ENDING_ALL=1`) [C code]; ~~open: that the game routes the event id 75 / 76 through the other fighters' packs the same way~~ it does in two more captured runs, Taki's 0x4b and Mitsurugi's 0x4c (`ending_abyss2.json`, `ending_nightterror1.json`, 2026-12-25) [C capture]; ~~the springs' reset at the camera track's cuts~~ ported 2026-11-27 (`EndingScene.spring_resets`, FUN_001e8f60's request) | done |
| `FUN_002fb6d0`'s statistics and event counters: the training labels and combo test (`+0x46ec` / `+0x46e8` / `+0x46d0`), the score word `+0x4e70`, the kind-0x100 statistics, Legend's event counters; the ability block's event bits of FUN_001fff48 but 0xc and 0xe (2, 3, 5 .. 8, 0xa, 0xb) | done 2026-11-26: the statistics (`engine/battle_stats.gd`, `06` section 12; the training labels, the Standard score), Legend's soul-point rows, `KARMANBO` (`engine/legend_karma.gd`, `06` 12.2, checked on `legend_karma1.json` / `legend_karma2.json`; all 18 soul-point rows of five battles on `legend_karma2.json`, `04` 2.2.2) and the ability event bits (`06` 12.1); the skill displays (`06` 12.1) ported 2026-12-25 | phase 6 (stages 6.10a / b) |
| Night Terror's flight in phase 0x1c: the port's stance takes the phase-0x1c branch (motion 0x102f, rising from under the floor and flying over the ring; the phase places him on his 6 m circle at y 0 on every frame, FUN_001aa100, fixed 2026-11-23: the port placed him on frame 0 alone and let the clip carry him into the void) | done (2026-11-24): checked on `nt_ring_vm2.json` (the fighters forced before the load: `pad_script.force_fighters_early`): the motion, value 8, the 266 frames of the phase and the body point equal the game's (x and z within 1 cm, y within 1 mm, `test_ko_replay.gd`); his ray's turn (6.7° by frame 194) is the world step's leash FUN_001e6210, which the port had but never ran, and its distance 8 m from the match reset FUN_001b0e20 (rule 0x4a), now ported (`WorldStep.leash`, `RoundFlow.leash_reset`, `06` 2 "The flight" / 8 "Position integration") [C capture + code; corrected: earlier "the step that moves his position word about 3 mm a frame off the ray" open] | done |
| the K.O. replay's leftovers: view 1's state before its reset; the standing effects' restart FUN_00211a70 | done (2026-11-24): view 1, alive from the battle's start, keeps through its reset FUN_00228810 [B03] (which writes its goals, ranges, rates, sides and the snap flags +0x228 / +0x22c, not the whole object) what the battle left, but its first replay update snaps: in `replay_live3.json` its eye, target, yaw and distance jump at phase 4's frame 1 from the battle's values to the replay's, so the port's fresh view 1 shows the same [C capture; L for the words the capture does not read]; the standing effects' restart is ported (`06` 2, `formats/motion-commands.md` 5 "1031 / 1032": the Legend aura, the eye ribbons, Abyss's inhale, with the commands 1031 / 1032 and every fighter reset; not: fighter 0x18, off the roster (1014's effect light is forgotten by `EffectLights.forget_sides`; the stun aura is ported since phase 6.13d); corrected: "not ported", "the port keeps no rank"); the letterbox, the narrator's line 0x10 / 0x11 and its second sound (entry 1 of the winner's own bank, CHAR chunk 2), the effect clears, the face set-up, the stage push probes' reset FUN_001be8a0 (also from the fighter's put; with it the water splash re-arms every placement) and the end's sound stops and its system sound 0x35 are ported (2026-11-23, `06` 2 / 8.0.2, `05` 5.3) | done |
| the battle load's leftovers (`03` 2.4.1 "The battle load"): the sound resets; the game's wait for camera slot 8 | counter 0's VS set-up is ported (2026-11-24: the stands FUN_001a7b58 and the waiting stand, `FighterMotion.put` = FUN_001e3818, the values 7 / 8, the common KH11 and its VS poses, the battle counts, the wind root's 0.2, the director's mode 4 with sub-camera 5 (`ThrowCamera.vs_start`), the light table a2/0003 in `screens.glb`, the lift to y 20, the own KH11 back at phase 6; the viewer draws the posed fighters before the picture; corrected: earlier "the dimmed light", "the pose pack DAT_0042a380's KH11 slot 2"), and with it the world's on flag DAT_00419d10 (no world step from the load to phase 7, `06` 8); the attract's bouts load too, then phase 1 (2026-11-24; corrected: earlier "the attract bouts' load" not ported, the bouts started in the fight without the demo's infinite life); the load's frames, its counter, the VS picture (FUN_001ebb38: a2/0053, 0071, 0072; `screens.glb`) and the NOW LOADING rule, the system sound 0x1c at 8, entry 1 of the opponent's own bank at 0x47 and the eyelids at 0x5b are ported (2026-11-23, `engine/battle_load.gd`, checked on `load_standard1.json` / `load_attract1.json` / `vs_load1.json`; corrected: earlier "not ported: the port has no loading screen", "~289 frames"); the copy of the picture at the load's end holds the fighters (2026-11-24: `CrossFade.older`, the render before the last, `05` 3.3), the attract's intro-to-fight copy holds the bands without the 2D lines (the credit overlay's gate, `03` 2.4 "The gate", 2026-12-25); the wait for camera slot 8 (the battle at frame 172, as in the game; `test_battle_load.gd`), the sides' sound stop at counter 0 (`FUN_0027c7e0(side, 2, 0)` [B03]: nothing to stop in the port, each bout a new viewer scene); entry 0 of phase 5's result task FUN_001f67f8 (`BattleText`'s `ResultTask`, `06` 2 "Phase 5's result task"), its system sounds 0x16 / 0x17 (`RoundFlow.key_system`, `05` 5.3) and its texts (`BattleText`, `05` 4.5) are ported; not modelled (2026-11-24, `03` 2.4.1): the render task FUN_0012ac70 and flags 0x398f51 / 0x398f5c, the draw-mode tagging [L: the port's render layers], the sound driver's mode FUN_0027d8b0 and the bus 1's FX send FUN_002799a8 (no FX model); A10's FUN_001995d0 / FUN_001cfde0 are not in B03's load; the VS screen's texts (FUN_0019fd40: the title and subtitle, the gold names with their shadows, the versus wins, the pulsing logo, the eye targets: `engine/vs_texts.gd`, `03` 2.4.1 "The VS texts", 2026-11-24, `test_vs_texts.gd`) and the picture cross-fade at the load's end and at the phases (`engine/cross_fade.gd`, `05` 3.3 "The picture cross-fade", checked on `xfade_attract1.json` .. `xfade_attract3.json`, `test_cross_fade.gd`) are ported; ~~open: the load end's copy lacks the fighters in the port~~ it holds them (`CrossFade.older`, above) | done |
| the faint picture in the black bands of an attract bout's intro (`work/captures/credit_shots3/demo_intro.png`; earlier "the stage glow's feedback: a glow stage samples the last frame's copy, so the 2D lines of the frame before show faintly, blurred and mirrored") | done (2026-11-28): it is the battle load's 60-frame X-Fade, whose copy (the VS screen with its title) shows at 1 - n / 60 to phase 1's frame 60, over the bands too; a save state 61 frames into an intro on 0014 equals the VS picture at the GS alpha 2 on 97.8 % of the top band's pixels; the port's `CrossFade` runs that task on after the 30-frame one and `CrossFadeView` draws over the bands (`test_cross_fade.gd` `_tail`) [C picture; corrected: "not ported, cosmetic: the glow's feedback"] (`05` 3.3 "Status of the open parts" (3)) | done |
| the BGM's leftovers (`05` 5.1 "The battle's BGM" / "The music outside the battle"; the battle's schedule, the victory jingle and the flow's music are ported, `engine/bgm.gd`, `GameFlow.bgm`): FUN_00304108's Legend jingles (codes 0x15 / 0x16 play 0x14d) and FUN_00197520 (mode 0x12), both unreached by the arcade's match codes (0 .. 5, 0xe, 0x10) [C code]; the select's way back from the stage select (none: the select has no cancel, `04` 2.2.2 [C code]) (the sliders, the stream's preparing frames and the frame-skip factor are ported and checked live, 2026-11-24, `SoundBus`, `Bgm.prepare_step`; the attract plays no music [C live]) | done (2026-11-24): the match end's fade, the continue's and the game over's music run in `GameFlow` (`_next_battle_music`, `_continue_music`, `_battle_phase`); what is left is not reached by the arcade [C code]: the Legend jingles, mode 0x12's answer, the select's way back, and phase 10's restart of the stage's track (the battle load clears its flag, only the console modes 8 / 0xe set a stage again inside a battle; `05` 5.1) | done |
| the REPLAY text's fixed pitch | confirmed from the code (2026-11-24, `06` 2): the system font 1 at the reset's fixed pitch, 0xffe0e0e0, right-aligned on x 600 at y 40 (FUN_00190990 / FUN_00190a00("$m") / FUN_00191018, FUN_001906e8's choice of the system font) [C code] | done |
| the battle texts' leftovers (`05` 4.5): the sprites' ordering-table layer [H], the profile's hand-kerned names (`FUN_001f0b20`), the result task's class draw in the modes 0x15 / 0x16, the phases 0x22 / 0x23 (no arcade caller found) | done 2026-11-24: the sprites over the texts (entry 0x1ffe, [C code]; `BattleText.ordered`), the kerned names from the profile records (`tools/sys_font.py`, `SysFont.profile_name`), the modes 0x15 / 0x16 and the phases 0x22 / 0x23 unreachable in B03 [C code]; the view's +0x5c not read live | done |
| the screens' 2D art: logos (a2 0x2e / 0x30 / 0x60), the title's stage and logo, the mode select's stage and window sprites, the ranking screen's a2/0118, the results' parchment | the logos, the title (`game/title_view.gd`), the mode select (`game/mode_select_view.gd`, `03` 2.4 "The mode select") and the ranking screen (`game/ranking_view.gd` over the stage's panorama, `03` 2.4 "The ranking screen") ported 2026-11-24; the results (the parchment under RankStan's / RankTrai's rows and count-up, `engine/results_screen.gd`, `03` 2.4 "RankStan") ported 2026-11-24; Legend's summary RankKarm (`engine/legend_summary.gd`: the rows' slide, the count, the Diagram, CONGRATULATIONS, the hint window) and its name entry NameEntr (`engine/legend_name_entry.gd` on a2/0030, `03` 2.4 "Legend's name entry") ported 2026-11-24; the standalone `game/legend.tscn` shows the summary as text [port] | done (8) |
| the HUD's leftovers (`05` 4.4): the kind-2 chip, `Trophy`, `Karman`, the bars' slide, the `+0x85` swap | done (2026-11-24): the combo chip of kind 2 with its smoke, the trophies (the incumbent's versus streak, fed at the round set-up and a versus match's end on the flow's records), the Legend panel (band, Lv., dots and their glow, medal, `PK`, the record's name) and the Legend flash on the trailing side (corrected: earlier the leading); the slide has no caller and `+0x85` is mode 0x12's, never set in the arcade: not ported; the current dot's colour follows the human's rounds-lost word (red unless the human lost the round, a draw included, [C code] FUN_002fc410, fixed 2026-11-24, `test_bout_hud.gd`); the best-streak table FUN_0026bf20 (the board's block 0x80: only the test menu's VS Win/Lose Information screen FUN_0026eef8 reads it [C code], so out of scope, `round.gd` `_versus_end`) | done |
| the test menu's and the coin menu's screens; the password / barcode codec of scene 0x10 (the online service's) | not ported (`--set` and the remake's own game options on F2 or the pause menu, `game/settings_menu.gd` in the game's windows and font, stand in for the game options; the coin items stay out; the remake's own pause menu on Esc, `game/pause_menu.gd`, has no counterpart in the game) | out of scope |
| PLEASE WAIT / CANNOT JOIN: the credit overlay (`03` 2.4 "The credit overlay") | done (2026-11-24): `engine/credit_prompts.gd` (the layouts, the join rule, the texts and positions); the overlay and its starts run first in the flow's frame, before the screen's step and the scene's update, as in the scene manager FUN_00192768 ([C code]; the join's dim and the challenger's window take their first step in the start's frame, `test_credit_prompts.gd`, `test_versus.gd`); the `$Q` icons 0x18 .. 0x3a are drawn (`SysFont.icon_run`), the button sprites below 0x18 (the console pad's, package 0x3d9dd0) only text 372 asks for, which no arcade code loads, so they are not drawn [L: unreached]. Compared with the game (`tools/credit_capture.py`, `SC3_CREDIT_CAPTURE`): the layout word DAT_00522af0 equals the port's in every compared frame of `credit_standard1.json` (52041: the attract, the mode select, the select, a Standard run with a lost battle and its continue, PLEASE WAIT, the ending's CANNOT JOIN, the results) and `credit_standard2.json` (7311) [C capture]; the lines, their texts and positions equal the window shots of the title (shown and hidden), an attract bout's intro over the director's bands and its two turns, the ranking, the mode select, the select, the fight's four steps, the continue, PLEASE WAIT and the ending's four steps (`credit_shots`, `credit_shots2`, `credit_shots3`) [C capture]. The blink's count is the vblank handler's (FUN_0012cfd0 [B03]), which runs on through a load's stall (the drive's time) [C code]: the arcade adds the vblanks of the time its frame loop drops (`GameFlow.stall`, `game/arcade.gd`; `test_credit_prompts.gd` `_stall`), so a scene's load moves the blink as in the game [L: Godot's own stalls stand for the drive's] | done |
| the word filter's lists (a2 0267 .. 0270) for both name entries; the name entry's sounds | ported 2026-11-24 (`engine/word_filter.gd`: FUN_002053b8's rules on the lists of `select/word_filter.glb`, read at run time; the narrator's lines 7 / 10 / 1, 9 / 0xc, 8 / 0xb and the overlay's label, line and underline, `NameEntry.lines` / `runs`, `03` 2.4 "Its draw and lines"); the text state the overlay starts from is the reset one [L] | done |
| the Legend run in the flow: scene 8 from the select's exit (`03` 2.4.1 "The Legend run"; the class 0x4bc590 the port had taken for a course screen is dead code in B03), CHALLENGER AT LEGEND, its resumption after a versus (`FUN_003011e8` / `FUN_00301050`) | ported 2026-11-24 (`GameFlow.legend_*`, `LegendRun.backup` / `restore`, `game/legend_flow.gd` under the flow; `test_legend_flow.gd` `_arcade` / `_challenge` / `_resume`, `test_legend_run.gd` `_backup_restore`); the intro (the bout's load: `LegendLoad`, `LoadHelp`) and the result screens (`LegendResult`, `LegendChange`) drawn as in the game 2026-11-24 (`05` 4.6, `test_legend_load.gd`, `test_legend_result.gd`, `test_legend_change.gd`), checked frame by frame against a captured run (`tools/legend_capture.py`, `test_legend_screens.gd`: the intro, the help windows and BATTLE RESULT on three battles; the result's wait for the victory jingle and its own pool corrected; 2026-11-24 a second run over all eight battles, `legend_screens2.json`: the change screens of strengthen and power-up equal too, strengthen / weaken's share corrected to the battles lost, `04` 2.2.2), BATTLE RESULT lies over the live victory scene from its frame 0 since 2026-12-25 (`RoundFlow.on_result_task`, `LegendFlow.over_bout`, `test_live_legend.gd` `_legend`; `05` 4.6); `FUN_00300ee0`'s bookkeeping out of scope | done |
| the run clock after a challenge, RankStan state 1's count-up [L], the LEGEND MODE / LEGEND CHARACTERS ranking pages, the ranking screen's sprites and panorama | the run clock settled from the code (2026-11-24): the stopped bout's time is dropped, the resumed battle's match reset FUN_001b1060 restoring the copy of the last decision (`04` 2.2.3 "The run clock", `test_versus.gd`; corrected: the remake kept it [H]); RankStan checked frame by frame on a cleared run (2026-11-24, `results_standard1.json`, `tools/results_capture.py`, `SC3_RESULTS_CAPTURE`: states 0 .. 3, the count-up, the tick, the Start lock; the frame time 1.0, `03` 2.4 "RankStan"); the ranking screen's six pages checked frame by frame (2026-11-24, `ranking_attract1.json`, `tools/ranking_capture.py`, `SC3_RANKING_CAPTURE`: every sprite task of the title, logo and rows, LEGEND MODE and LEGEND CHARACTERS included, `03` 2.4 "The ranking screen"); the panorama is the director's track slot (row 4); left [L]: the remake ends a goto's dim at the next scene's start, the game's new scene waits out its tail (3 frames at black), the ranking sprites' quadrant mirroring | done |
| Japanese outside the select: the arcade's text screens, the HUD's names, the stage names (Roster's English table) | English | out of scope (English only) |
| the windows' text widths by the fonts' measure, the training CPU text's arrow shadow and order | confirmed from the code (2026-11-24): a window line is measured by the system font's FUN_0011fa78 after the text reset and the window's `#F#P#z` (FUN_002cf818 / FUN_00191328, `05` 4.2); the CPU text's arrows have no shadow and lie under the text with its shadow (FUN_002f9f38, `03` 2.4.1 "Training") [C code]; ~~open: the pitch of the CPU text~~ fixed: the credit overlay before it leaves `$P0` (2026-12-25) [C code] | done |
| the bouts' life rates per LIFE BAR (80 .. 120 %: `Bout.match_setup`, FUN_001a0868 / FUN_001ea4d8) | done 2026-11-24: computed from the code (`test_operator_settings.gd`) and equal bit for bit to the game's maximum life, life rate and life of both fighters in an attract bout with the setting poked to 80 / 90 / 110 / 120 (`work/captures/life_bar1.json` 110 / 120, `life_bar2.json` 80 / 90) [C capture] | done |
| the rounds of modes 7 and 0xf (FUN_001a0868 takes them from its caller's registers; the port keeps `+0x39cc`) [L]; a reader of the match words `DAT_0041a780 .. 788` (B03 `0x41a180 ..`) | closed (2026-11-24): neither mode is ever stored in the game mode `DAT_00419d1e` (B03's 15 stores of `0x41971e`: 1, 9, 10, 0xd, the mode select's 0x1b / 1 / 0x1a and copies of the current or saved mode, `03` 2.3), so the branch is unreachable; the match words have no reader: a register-tracking scan of B03's code (lui / addiu / copies back to each access) finds the stores of `0x41a180 .. 0x41a188` in FUN_001a0868 alone and the two readers of `0x41a18c` (DIFFICULTY, FUN_002fdd30 / 0x2ffb8c) [C code; L: an access through an index or a far-set base] | done (unreachable / unread) |
| the coin settings (Start / Continue cost, Free play): the coin menu's table is not decoded | the remake is always free to play, its own choice | out of scope |
| the tests' exit: `make test-godot` fails on objects or resources a test leaves at its exit | fixed 2026-11-24: the scripts that stayed alive when GameFlow was a process's first project class (`test_mode_select_view`, `sys_font.gd` in use) were held by reference cycles among `engine/battle_text.gd`'s inner classes (the sprites and glows cast their parent to TextTask, which makes them; WinnerTask's parent cast to ResultTask, which makes it; LetterTask and WinnerTask calling `BattleText.*` statics by the class name); the children now cast to the bases TextVars / ResultVars and the helpers live in their classes; the constant cycle through GameFlow (`test_legend_name_entry`) went with the leaf `engine/pad.gd` [C: reproduced and bisected on a copy of the project]; `tests/test_load_order.gd`, `remake/README.md` "Scripts that stay alive at exit" | done |
| the tests at the same time: `make test-godot` ran its 117 processes one by one in the player's own user:// | done 2026-12-13: `tools/godot_tests.py` runs them `TEST_JOBS` at a time (default half the cores), each with an empty HOME and so a user:// of its own; by the tests' sources no two tests write the same name there (`test_sound_se`'s `se_test*/`, `test_arcade_sound`'s `arcade_sound_test/`, the `test_*` files each test removes; `user://unused_shot.png` of `test_select` and `test_legend_flow` is a guard that never writes), but `test_pause_menu` saved the mode select's sorted Legend table to the player's `legend_table.bin` (Arcade's flows take `LegendFlow.save_path`; now the test's own file), and the arcade's start reads the player's `operator.cfg`, `rankings.bin` and Legend table (the write a rename of a whole file: the table's bytes stayed the same); every test's output equal one by one in the real user:// and in its own, and in five runs 14 at a time; the wall time is `test_content.gd`'s (90 s alone; 4 at a time 146 s, 6 .. 12 104 .. 107 s, 14 109 .. 120 s) [C: runs of 2026-12-13] | `tools/test_godot_tests.py`, `test_pause_menu.gd` |

**Phase 6, part 1: the computer players (2026-11-25 .. 26).**

| Stage | Result | Check |
|---|---|---|
| 6.0 .. 6.2 | the B03 framework decoded (CPUDATA = the a1 command files), the capture `motion_capture.py --ai`, the brains' set-up (`engine/ai_brain.gd`) | `07` 1.6; `test_ai_brain.gd` |
| 6.3, 6.4 | the command VM, the pads and sensors (`engine/ai_vm.gd`), think and the situation keys (`ai_think.gd`, `ai_events.gd`) | `07` 1.7 .. 1.9; `test_ai_vm.gd`, `test_ai_think.gd` |
| 6.5 | wired in (`engine/ai.gd`, `engine/bout.gd`): the attract's, Standard's and Legend's levels; `TempCpu` removed | `test_ai.gd`, `test_standard_run.gd` |
| 6.6 | all 69 tactics (`ai_tactics.gd`, `ai_tactics_guard.gd`, `ai_tactics_moves.gd`, `ai_tactics_attacks.gd`, `ai_pick.gd`, `vu_trig.gd`); the captures run only some, the rest is checked from the code | `07` 1.10 .. 1.13; `test_ai_tactics.gd` |
| 6.7 | the training's CPU modes: the levels 1 / 2 / 4, the STAND and RANDOM GUARD dummies (`ai_dummy.gd`) | `07` 1.14; `ai_training1.json` |
| 6.8 | content (`SC3_CONTENT=1 SC3_CONTENT_ONLY=ai`): the 30 command files set up with their section and event-table pointers inside the file; every fighter and Olcadan with each pick as P1 and as P2, 2400 ticks with both brains' levels cycling 6 / 4 / 2 / 0 every 300; no number out of range and no AI gap but the data's own, the jumps out of the record of Yun-seong's and Li Long's files (`07` 1.7) | `test_content.gd` |
| 6.9 | free runs with both computer players ported (`SC3_FREE=<set> SC3_FREE_AI=1`, `ai_attract3.json`) and the whole AI step on every captured frame | below |

* **Step by step** (`07` 1.10): on all three captures every compared frame's whole brain and pad words equal the game's, but behind
  other code's draws of the shared generators (attract 72 of 5938, Standard 66 of 4445, training 21 of 1037) or on frames read torn.
  Taking in the frames whose think differs only after a tactic's update found the area keys 0x15 / 0x16 ported with the wrong
  roles of the two area words (fixed, `07` 1.9) [C].
* **Free runs** [C capture]: from the frame after the fight's first tick, set 5 keeps the game's AI pads for 29 frames, positions
  (1 cm) and motion ids for 30 and the hit log for 62; set 10 for 2 / 4 / 3 / 33; set 15 (24 frames, to the round's end) for all.
  (That capture is gone, and its floors with it; the same start on `ai_attract4` is below.) The cause of both early leaves is the generators: the free run's differ from the captured ones
  from the first compared frame, since the game's idle wait draws them on between two ticks (`03` 4.1 "Between frames"). Set 10 parts at counter 158, where the single step from the captured states needs one more TT800 draw to pick the
  game's command: the states had been read before the wait was over (`07` 1.7).
* **Whole bouts** (2026-12-23) [C capture]: with the generators' states captured at each AI step (`tools/motion_capture.py --exact`,
  `07` 1.10 "The exact captures") a free run whose sides the port's computer players drive equals the game to its end: every pad, action,
  position (0.000 m), motion id, hit and damage bit. Attract bouts: `ai_exact4` sets 4 (1,432 frames, 17 hits), 9 (993, 20) and 13
  (320, 6); two rounds of a Standard run, its computer's side: `ai_exact2` set 3, `SC3_FREE_ROUND` 2 (1,078 frames, 6 hits) and 5 (567, 3);
  all six CPU modes of the training: `ai_exact6` sets 0 .. 5 and the second rounds of 2, 3 and 4 (`SC3_FREE_ROUND=1`; 3,350 compared frames,
  45 hits). `StagePush.extents` counts the frames since a body's extent last
  grew (FUN_001bc238, `06` 8.0.2) and lets it shrink after 40. A stance that comes round again reaches its last extent within a rounding
  error, so the last bits of the pose decide the count: at frame 1003 of set 4 P2's front grew for the last time by 0.24 um, less than the
  port's float error there (1.4 um), the port saw the growth one frame early, the extent was 3.6 mm shorter 40 frames on, the wall's push
  at frame 1045 3.5 mm different and a knock-back at frame 1408 0.2 mm longer. The free runs therefore settle such a tie, the pose's end within
  5 um of the standing one, as the game did (`_take_ties`; the "growth ties" of the run's line: 175 in 38 of the 61 whole runs, 2.0 um apart at most), and only a tie: with the 40 frames made 39 or
  the count not started again they part by 3 cm .. 2 m. With it both rounds of set 4 are equal to their ends [C capture, 2026-12-24]. The pose bit for bit is possible (`formats/animation.md` 2.3
  "What the bones' rotations would take") at a price: the layers' blend and the 22 body matrices in the EE's steps take 0.42 ms a fighter with one layer, 0.93 with
  two and 1.44 with three in the release build (a trial, 2026-12-24; 4 .. 7 us in the engine's floats), on a VM tick of 7.9 ms, the look, the IK and the weapons not counted. Decided (2026-12-24): the pose stays in the
  engine's floats, since every discrete result of the 61 whole runs equals the game without it.
  A second threshold of the same kind was the edge of two floor
  polygons 7 mm apart in height: at frame 525 of `ai_exact3` set 3 P1's ankle comes down 3 um beside it, and while the push off the walls ran in the
  engine's floats (4.3 um of drift there) the port's foot stood on the lower polygon, 5.2 mm under the game's at frame 529. With the push in the EE's
  arithmetic it stands on the game's: no height of the run is 0.05 mm off [C capture, 2026-12-24]. A third: the wall's push-out needs 1 um of depth (`06` 8.0.2 "The push's arithmetic"), and a coordinate at 5 m is a multiple of
  0.48 um: at frame 1447 of `ai_standard2` set 1's last round P1's matrix slot 3 touches wall 308 in both, 1.07 um deep in the port, which puts it
  1 mm before the wall, and less than 1 um in the game, which moves it 0.07 mm. With the game's side of it taken there the round stays within
  0.06 mm of the game to its end [C capture, 2026-12-24]. The same at frame 620 of `stats_pads1` set 1: the push first
  puts the root back by the left leg (ids 0x14, the knee, and 0x23, the toe, both past wall 602), so the root stands where the leg's pose leaves it; the left side of
  P2's body (id 0x2e) then touches the wall in the game (its contact word) and stands one float step (0.95 um) before it in the port, 0.85 mm there and
  1.6 mm to the round's end. The places of the frame before are not the cause: with the game's words of both fighters at frame 619 the port's side
  still misses the wall. The pose is: the ankle's slot 21 moved by 2 um alone gives the game's root word (z 0x410a5505) and the round stays
  within 0.008 mm of the game to its end (1 um: 0.023 mm, 3 um: 0.015 mm; the other way it stays at 1.6 mm) [C capture, 2026-12-24]. In a corner the same errors add up: in `ai_exact6` set 4's second round 0.12 mm have gathered by frame 1409 (0.36 before the
  straight leg's knee of `formats/animation.md` 4 was put right), and at 1410 the back end of P2's body (id 0x2d) stands past the second wall of the corner
  184 / 179 in the game (WALL_POLY 179 [C capture]) and before it in the port, which reaches it a few frames later: 1.04 mm at 1410, 0.04 mm or less from
  1416 on, under 1 um at the end. With the game's places of both fighters taken at frame 1409 the port touches that wall too.
  Half a micrometre of noise on the posed arrays spreads that round by 0.3 .. 3 mm, once by 47 mm (four seeds), so the port's difference is
  no more than the pose's rounding makes. No motion, hit, life or pad differs in any of them, and these three rounds are the only ones of the 61 in which a fighter's place ever comes 0.5 mm or more off.
  Stepped one frame at a time from the game's own places and push state (`SC3_FREE_SYNC=1`), the 61 runs stay within 12 um of the game (median 0, 99 % of a run's steps
  within about 3 um) on every step but eight. Seven of them end at a wall's threshold: frame 620 of `stats_pads1` set 1 (0.85 mm), 496 of `shake_slams1` set 2 (0.98 mm), 1575 and
  2360 of `ai_standard2` set 1 (1.0 mm, 16 um) and 760, 1329 and 1447 of its last round (15 um, 44 um, 0.93 mm): 2 um on one fighter's place (on the ankle for 620) before the
  step turn each of them. The eighth is a 25 um step at 1602 of `ai_training3` set 4, which 2 um on P2's place, either way, bring down to 15 .. 16 um. Those runs themselves stay
  within 0.5 mm of the game but for the three rounds above [C capture, 2026-12-24]; that the pose's rounding makes the few um is [L] for all but 620, whose
  bone was named. The bones of those steps showed one more error, the lean's
  limit over a drop (`06` 8.0.6), and `ai_exact4` set 13's frames 193 .. 240, where the torso is up to 2.6 mm off: the capture lost frame 192, so the
  check hands FUN_001e6928 a camera two frames old; the places do not move [C capture, 2026-12-24]. The body spheres that lay more than 1 cm off on single frames of sets 1 .. 3 were read one to three frames late: they are
  the port's of those frames (`_settle_spheres`) [C capture, 2026-12-24]. `ai_exact3`, taken before the tool kept every tick's pads, holds four of the six (sets 1, 2, 3, 5): its set 0 lost more ticks in a row
  than the stub's ring held (16, now 32), in its set 4 a player's press fell into ticks no read settled in (851 .. 854).
* Fixed in the same stages: the pose blend of command 14 blended the bones twice where it moved the placement
  (`formats/animation.md` 2.3, `fighter_pose.gd`), and the test harness posed a free run's fighters with another fighter's
  model (`test_motion_vm.gd` loads the captured fighters' files).
* AI free runs of `ai_attract4` (2026-12-23) [C capture]: the pads part at 163, 191 and 188 in sets 0, 5 and 9 (from 157), for the same
  reason; the body push's spheres part only with the positions (167, 192, 189), so the ~2 cm seen before from the second compared
  frame are gone. On the captured pads the same three bouts follow the game to their ends (`09` 9.3).
  Since 2026-12-25 they do so with both sides driven by the port's computer players too: every pad, action, position (0.000 m), motion
  and hit of 972, 1,541 and 1,416 frames (21, 26 and 21 hits) [C capture]. The capture has no `--exact` snapshots, but every frame of it holds
  the generators as its read found them: each tick starts from the frame before's, and where the idle wait drew on behind that read and
  the step needs it (81 ticks of the 3,929) from there moved on by draws fitted to the game's own words
  (`AI_DRAWN` in `test_motion_vm.gd`: 80 ticks from the step checks, `SC3_AI_DRAWS=1` on `test_ai_vm.gd`, one, set 0's 166, whose frame was
  read inside the AI's step, from free runs; one set that gives the game's step, not the only one, `07` 1.10). So it shows the
  computer players' rules over whole bouts, not their draws; those the `--exact` captures show without any fit. The VSync counter comes from the pads' stamps, and between them keeps its lead on the frame counter: read one too high it
  turned the stage push's alternating probes (`StagePush.FRAME`) and moved both fighters 5.8 mm at a wall (set 0, frame 970).
* The tactics 0x3e .. 0x40, 0x42 and 0x43 run on five scripted bouts (2026-12-23) and equal the game (`07` 1.14); three more captures
  (`ai_rare1`, `ai_rare2`, `ai_ability3`) run every other action the arcade can start, 62 of the 69 [C capture]; `ai_attract4` ran
  0x41, `ai_training3` the dummies' down + G [C capture]. The combo condition of the guard's draw equals `ai_exact3` (`07` 1.14)
  [C capture].

**Phase 6, parts 2 and 3: the statistics counters and the hit effects (2026-11-26).**

| Stage | Result | Check |
|---|---|---|
| 6.10a / b | the statistics and event counters FUN_002fb6d0 / FUN_002fbe50 (`engine/battle_stats.gd`): the training labels and combo test, the Standard score, the kind-0x100 statistics, Legend's soul-point rows and bonus texts KARMANBO (`engine/legend_karma.gd`), the ability block's event bits | `06` 12 - 12.2; `test_battle_stats.gd` (`ai_stats1.json`), `test_legend_karma.gd` (`legend_karma1.json`, `legend_karma2.json`) |
| 6.11, 6.12 | decoded: the spark dispatcher FUN_001dc878 by contact code, the effect lights and the per-side dimming, the shock wave and the spark mesh, the trail colours, the stun aura, the K.O. replay's event stream; the design (the effect objects as Godot meshes from the code's own geometry, all 8 record types of the stream) | `formats/motion-commands.md` 5 "Hit effects", `05` 3.4, `06` 2 |
| 6.13a | the dispatcher, the code functions, the sprite bursts with their disc / annulus emitters, the floor bounce, HIT COLOR (`hit_sparks.gd`, `fighter_sprites.gd`, `stage_push.gd` `bounce`) | `test_hit_sparks.gd`; `sprite_attract3.json` (the particles) |
| 6.13b | the effect lights on the stage light list, 1011 .. 1015's one-a-side lights, the dimming of 1007 .. 1009 / 1019 and the guard codes' dim flash (`effect_lights.gd`) | `test_effect_lights.gd` |
| 6.13c | the shock wave and the spark mesh (`effect_objects.gd`), FUN_001e8648 (`MotionVM.attack_setup`) | `test_effect_objects.gd`; the motion captures unchanged |
| 6.13d | the stun aura (`FighterFx.aura_step`, the bone sets 106 .. 110), the K.O. replay's event stream (`KoReplay`: the mirrored commands, the sparks, the sound state, the voice picks, the flags, the dust, the walls; the hit test and the ground words on the restored matrices); the trail colours found unreachable | `test_fighter_fx.gd`, `test_ko_replay.gd`, `test_hit_sparks.gd`, `test_foot_steps.gd`, `test_start.gd` |
| 6.13 check | the effect state captured (`tools/sprite_capture.py`: the effect tasks, lights by their update, the dimming and the channel factors, window shots) and replayed (`test_effect_capture.gd`, `SC3_EFFECT_CAPTURE`): the lights, the dimming, the wave's and the mesh's pieces equal the game bit for bit after the port took the EE's rounding (toward zero for products and sums, the weight 0x3fa66666) [C] | `effect_attract1.json`, `effect_attract2.json`; `formats/motion-commands.md` 5 "Checked against the game" |

**Phase 6 is done (2026-11-26).** Its exit criterion: the computer fights in every arcade mode (the attract's, Standard's,
Legend's and the training's computer players, each compared frame by frame with the game's brains and pads on the captures,
5.1 part 1), audio parity (phase 5's sounds, voices and music; the K.O. replay's voice picks now replayed), the hit effects and
the counters ported; the event scenes the arcade plays are the Standard ending's (phase 5). The effect lights, the dimming and
the shock wave's and spark mesh's pieces equal the attract's captures step by step (6.13 check); the sparks' dispatch and the replay's stream follow
the code [C code]; the stun aura equals a captured training Soul Charge
[C capture], and the user judges the renders.  The final gates (2026-11-26):
`make test`; the AI captures (`SC3_AI_CAPTURE`, `SC3_STATS_CAPTURE`); the soul-point rows of Legend (`SC3_KARMA_CAPTURE`),
the stun aura (`SC3_AURA_CAPTURE`) and the ability event words (`06` 12.1); `SC3_CONTENT=1` with its `ai` part (every
command file's set-up, each fighter and Olcadan on both sides); `SC3_FREE` on sets 5 / 10 / 15 / 23 and `SC3_FREE_AI=1` on
`ai_attract3.json` 5 / 10 / 15 (gone since), all at their floors; `res://game/arcade.tscn` run headless through the logos, title, an
attract bout of two computer players and the ranking screen, and through a Standard run (title, mode select, select,
bouts against the computer with the lives falling on both sides), and in a window, with screenshots, for an attract bout
and a Standard bout of 3600 frames each (no unported AI action).

Open after phase 6, by what takes it:

| Item | State | Takes it |
|---|---|---|
| free runs of the computer players leave the game after 2 .. 33 frames | **closed** 2026-12-23: the idle wait draws the generators between the ticks, as often as the EE's spare time allows; from the states captured at each AI step whole bouts equal the game (above) [C code + capture] | done |
| the statistics' event bits 2, 4, 0x40, 0x1000 and 0x20000 (`06` 12); Legend's soul-point rows 0 .. 2 and 13 (`04` 2.2.2, `06` 12.2) | **closed** 2026-12-23: the bits rise on `stats_just1` / `stats_pads1` / `stats_slams1` / `stats_restart1` / `ai_rare2`, the statistics equal the game's on every frame; the rows 0 .. 2 equal the game's on `legend_karma2` with the captured result, clock and life [C capture] | done |
| Legend's soul-point row 13, a won ring out, and row 2 at 0, a won bout without a perfect (`04` 2.2.2) | **closed** 2026-12-23: `legend_ends1.json` wins by ring outs, by K.O.s below full life and by a time up; every row of its eight battles equals the port's [C capture] | - |
| the tactics 0x3e .. 0x40, 0x42 and 0x43 | **closed** 2026-12-23: they equal the game on five scripted bouts, every other action the arcade can start on `ai_rare1` / `ai_rare2` / `ai_ability3` (`07` 1.14) [C capture] | done |
| the guard draw's combo condition | **closed** 2026-12-23: in `ai_exact3`'s RANDOM GUARD the computer's class is 6 on 489 of 947 ticks between combos and on none of 268 inside one (`SC3_TRAINING_CAPTURE`, `07` 1.14) [C capture] | done |
| the body push's spheres up to ~2 cm off in the AI free runs | **closed** 2026-12-23: they part only with the positions (`ai_attract4`, above) [C capture] | done |
| the hit effects against the game beyond the 6.13 check: a new effect's timing in its frame, the follow lights' positions, kind 5's hue, the spark mesh after its bounces, the stun aura's levels 5 / 6 | **closed** 2026-12-24 (`formats/motion-commands.md` 5 "The rest of the check"): every task runs in the frame that makes it, the sprite groups and the weapon trails too, which the port started a frame late (fixed); the lights stand on their frame's 1010 point; no arcade call makes a kind-5 light; 26 bounces and the levels 5 / 6 equal the captures (`effect_mesh1.json`, `aura_held1.json`) [C capture, C code] | done |
| the fighters' colours under the strong hit's light at the pixel level | **checked** 2026-11-27: the light object (HSV 0.015, 1, 1) and the fighters' evaluated blocks under it equal the game on 13 channel steps of `light_attract6/7/8.json` [C capture]; on twelve PCSX2x6 save states (`tools/state_capture.py`, `tests/render_state.gd`) the game's picture shows 0.92 .. 1.00 of the red the port's light adds on the ten fighters where it reddens more than 1000 pixels (the strong light's slot 2 dropped for the picture without it; 750 P2 and 891 P2 too since the port's frame buffer holds the GS's values, `05` 3.5, 2026-11-28), each fighter drawn on its previous matrix array and fitted on its own, lit with the blocks of the picture's frame (the one before the state's) recovered from its VU1 packets (`tools/light_packets.py`) and the port's colours capped at the 5-bit frame buffer's 248 (`formats/motion-commands.md` 5) [C capture]; the game's effects are left out by their own draw records (`tools/draw_records.py`: the effect pool's records rasterized with the effect sets' textures, depth-tested on the port's fighters in the GS's Z with the records' depth scales and biases, `formats/stage-geometry.md` 3.3 "The effects' depth", which the port's effects draw too, `GsDepth`) through the render context's other camera buffer, on which the records' effects stand (the newest frame's, a frame after the picture [L]; the fighters stand on the current one) [C state], the sprite system's sprites taken back to the picture's frame from their particles (`draw_records.rewind`) [L]; 532's Astaroth's 0.55 over his legs was the shadow pass (row below) | done |
| the frame load that limits codes 1 / 9, the sub-camera types of the screen order, 1021 / 1022's second ramp, the effect vertex pool's exhaustion, the shared libc `rand` stream | **closed** 2026-12-24: the load is always 0 (4 calls); no bout has a camera of type 2 / 3; the ramp is the picture output's motion blur, asked for by the console's scenes alone; at least 132 of the pool's 284 units are free on 104 save states; every draw of the port comes from the bout's one generator (`formats/motion-commands.md` 5) [C code, C state] | done |
| the frame a delayed key-on sounds in; the task pool's exhaustion | **closed** 2026-12-24: F + d + 1, a copied sample 5 / 3 frames after its copy starts, one copy at a time (`05` 5.1 "The voices"; the port was a frame early and ran the copies side by side); at least 225 of the pool's 512 nodes were never used in 145 save states (`formats/motion-commands.md` 5) [C code, C capture, C state] | done |
| sprite 0x2a's texel-alpha scale | **closed** 2026-12-24: 0x80 on every texel, so As is the vertex alpha; no sprite of the effect sets has more (`formats/motion-commands.md` 5) [C data] | done |
| the aura's single global 1010 point; FUN_0020c0a0's argument 0x400 at sp + 0x18 | **closed** 2026-12-24: both sides share the last point and an older one goes on while something uses it (`FighterSprites.LastPoint`, `points`; the port had one a side and stopped the older ones); the callee never reads the words at sp + 0x18 / + 0x20 [C code] | done |
| the K.O. replay: the host's voice records join the last recorded frame; two voice lines of one side in one frame keep the last pick; the voice state starts at -1 | **closed** 2026-12-24: each line's record stands before its own command, as the game writes it, and the picks outlive the round (`06` 2) [C code]; ported (`KoReplay.voice`) | done |
| FUN_001be3a8 (the ring levels' volume); the wall sounds 0x12 / 0x11 and the broken pieces' 0x10 | **closed** 2026-12-24: the volume is bus 24's, on which no entry plays; the sounds are ported (`05` 5.1, 5.3) [C code, C data] | done |
| the skill displays `DispSkEx` and `DispSkil` (the entrances) | **ported** 2026-12-25 (`06` 12.1 "The skills on the screen"; corrected: earlier "none in the arcade's flow", but every Legend bout shows them), equal to a captured run | done |
| the board's statistics of mode 0xd | a console mode | none in the arcade's flow |
| the faint picture in an attract intro's bands (from phase 5; earlier "the stage glow's feedback ghost") | the load's 60-frame X-Fade, ported (2026-11-28) | done |
| the fighters' shadows (task `ShadowRS` FUN_001fcfd0, the per-fighter `Sdw%1d` objects 0x1fb890; the strong hit's light casts them while the stage is dimmed below 0.8, the shadow weight `+0x3c`) | ported 2026-11-27 (`engine/shadow_volumes.gd`, `engine/shadow_pass.gd`, the viewer and `tests/render_state.gd`; `05` 3 "Shadows"): every volume of twelve save states equals the game's instance (fields; matrices to 1.4e-6 on the current arrays, `tests/test_shadow_volumes.gd` with `SC3_SHADOW_STATES`) [C state]; the uniform 0.55 over Astaroth's legs in state 532 was their pass (his legs' median difference 45 -> 11) [C picture]; not ported: FUN_001fc758's volumes and resource 0x4a's anchors (no arcade fighter's); the remake keeps the volumes the arcade drops near the camera (2026-12-25, `--arcade-shadows` for the arcade's) | done |

**The census of the undocumented functions (2026-12-26).** After the lava splash of stage 0x11 the B03 program was searched for what no document names: the
923 functions that a function named in the port calls directly and that nothing in `remake/`, `docs/` or `tools/` named, 307 more that only a document
named, every function that makes a task, the branches on a stage id, a fighter id or a surface kind in the functions the bout reaches, and an executor in the
port for every command id of the fighters' packs [C code]. Most are the C library, the graphics and sound libraries, the test menu and the console's
modes, or run in the port under their A10 name. Commands no pack uses: 58, 1002, 1027, 1028, 2002, 2004, 2005, 2009, 2011, 2026, 2028, 5002, 5004, 5006, 5011, 5013, 5021 and
6023; used, but with nothing to do in the arcade: 62 and 2025 (subtitles: an empty function), 1021 / 1022 (the motion blur), 1030, 5023. Eleven real gaps
were left, all small and all ported the same day, each with a regression test:

| Gap | Where | Evidence |
|---|---|---|
| the life of flying debris takes a factor of the stage | `formats/stage-geometry.md` 3.1 type 8 | C code, C capture on stage id 9 alone |
| the ground's light zones | `formats/stage-geometry.md` 6 "Light zones" | C code, C capture (every step) |
| a fighter falling below the arena darkens | the same | C code, C save states |
| command 1017: the sparks, light and wave of a throw's blows | `formats/motion-commands.md` 5 "The commands 1001, 1005, 1016 and 1017" | C code, C capture |
| commands 1005, 1016, 1001: ribbons and quads, a flash, sparks at the ankles (1001: never called in a bout) | the same | C code, C capture (forced calls, the throw) |
| command 1003, the scripts' expressions (listed as ported, never run), and 1026, an expression laid over it | `formats/animation.md` 7 | C code, C capture |
| the voice ids 0x4001 / 0x4002 and the tests before the face ids | `05-rendering-audio-ui.md` 5.4 | C code, C capture |
| the training's damage numbers | `03-engine-and-game-flow.md` 2.4.1 | C code, C save states |

They went unseen because an effect command that no class took was dropped without a word; `tests/test_content.gd` (`SC3_CONTENT_ONLY=coverage`) now fails on one.
The census followed direct calls: what is reached only through a pointer table (a class' method) counted where its task is made, not on its own.

**The code behind the pointer tables (2026-12-26).** Ghidra had made no function of 1,889 pieces of the B03 code, 940 of which a table points to, so no
decompile held them: the init, update, end and draw methods of the task classes (tables 0x4b1190 .. 0x4bc800, `+0xc` / `+0x14` / `+0x1c` / `+0x24`), the
cases of 37 switches it could not follow, and the state entries of the windows and screens. They were decompiled (`tools/ghidra/SC3JumpDecomp.java`
for the switches) and sorted by what makes their class: 175 classes with a method no document named, the 37 switches, and the function tables in the data
outside the class area [C code]. One real gap was left:

| Gap | Where | Evidence |
|---|---|---|
| the ribs of Setsuka's parasol, helper bones of her weapon files: the parasol never opened | `formats/model.md` 5.3 "A weapon's helper bones" | C code, C save states (the ribs' matrices) |

The rest runs in the port under the name of its class, is part of the libraries, the test menu or the boot, or is never reached: no call and no pointer
leads to the maker, no file holds a record of the kind (the bone kinds 6 and 10, the hit shape kind 2, the gimmick type 11, the stage effect
types 16 and 64), or only the console's modes and the a3 scenes the arcade never plays use it. For the 31 makers without a
caller every kind of reference was looked for at the function's true start: calls, jumps, branches, words of the image, addresses built in two halves; none
[C code]. The limits: not every method was read. Of the 320 longer than 72 bytes that no document names, a part was settled by its class alone (its maker, the
record type that makes it, the captures its class equals); the library, test menu and console code was sorted by its callers; and "never reached" rests on
the static references of the image [L].

### 5.2 Open items after phase 1, by the phase that takes them (2026-10)

None blocks phase 2. "1+" is visual polish that needs no combat code and can run alongside phase 2; the other rows wait for the
system their phase ports. Evidence tags as in the format documents.

| Phase | Item | State | Where |
|---|---|---|---|
| 1+ | the 75 skinned nodes whose arrays no gimmick owns (cycled by the `(0xf)` tuples; their low slots are written by an unknown system: 0102, 0130, 0137, 0202, 0250, 0257, 0564, 0578, 0674) | **closed** 2026-12-22: the writer is the stage's own springs, the transform tuple `(0xb; pp, state)` (`stage-geometry.md` 3.2 "Springs"), ported and equal to 0102's save states; ~~deferred (2026-10-19)~~: only readers of the chains are found (stream tuples, VIF REF tags, the render state 0x394f60); the writer needs a write watchpoint on the chain slots, which PINE cannot set; every gimmick type is decoded and ported; the 0564 capture shows three 4-slot chains (anchors fixed, ends swinging) whose writer is not in the gimmick or spring code (`stage-geometry.md` 3.2) | `stage-geometry.md` 2.1 / 3.2 |
| 4 | the screen filters of node record kind 6: the soft glow's alpha test against the PS2 frame alpha (6 stages) | 2026-11-28: the glow is the packet's port pass for pass (`engine/stage_glow.gd`), equal to the game's pictures within about a level on 0014 / 0054 / 0291 (`tools/glow_capture.py pair`: two states of one frame, the second with the glow's FIX patched to 0; `stage-geometry.md` 3.1 type 1); the same pairs show 0428's masked glow (four spots of the floor, 8 % of the frame), drawn since 2026-11-28 through the port's mask (`StageGlow.mark`: the mask textures' raw alphas, the shadows' alpha write; equal to the game's pair, the block means' correlation 0.99, `stage-geometry.md` 3.1 "The masks"; the env passes above full alpha mark too, `StageGlow.mark_env`: 0606's fighter pass equal to its pair (0.95), the title's 0778 (`pair --title`) equal on the game's own alpha (0.999), the port's mask 1119 of its 1124 pixels and 8 more, single edge pixels [L: the GS's fixed-point raster]; 0488 / 0792 glow nothing in the game nor the port; 0764's AREF 40 through the port's mask of every alpha writer (the stage's layers, the fighters' own surfaces, the shadows), block p95 1.44 against the whole frame's 1.53, one spot under Kilik's trail open [H]); the distortion grid (type 2) is FUN_00173750's warp in its strips' triangles and FUN_00173418's mix, equal to the four haze stages' pairs pixel for pixel within the 16-bit picture's step (`compare_haze`; corrected 2026-11-28: bilinear cells), its grid stepped on the game's one libc `rand` state, every captured update equal (`glow_capture.py grid`, `StageHaze.share`); **deferred (2026-10-19)**: needs a frame dumped between two frames (VSync-synchronised), which neither PINE nor a save state gives; glow ported [L] as the environment glow, the distortion grid as a compositor effect; the frame-alpha test needs the PS2 destination alpha; 2026-10-19: a save state's GS.bin holds no frame with PCSX2x6's hardware renderer (the frame lives on the GPU), so the frame alpha needs a capture with the software renderer; with it (set 2026-10-19) GS.bin's VRAM (4 MB after a 509-byte header) holds the frame at FBP 0 (640 x 448, FBW 10, PSMCT32) but in mid-draw (a save lands inside the frame: black holes, the next frame's character over no background), so a frame-alpha study needs a capture taken between frames (a VSync-synchronised dump, not a save state) | `stage-geometry.md` 3.1 |
| 1+ | fighter: the CHAR face expression packs (22 poses over the 26 face bones, 128-id selector; `animation.md` 7) | closed (2026-10-19): the face controller FUN_001d3338 writes the layers (`engine/face_ctl.gd`), the eyes match the game (`model.md` 5.7), the mouth follows the voices' lip sync (`engine/lip_sync.gd`) | `animation.md` 7, `model.md` 5.7 |
| 1+ | verification: the VU1 skinning of the stage skinned packets (eagles) against the game | **deferred (2026-10-19)**: needs the VU1 output of a whole frame (a GS / VU1 trace at a frame boundary), not available from PINE or save states; PINE reads EE RAM only; the arrays and element -1 match, the VU1 output is unchecked (route: a save state's VU1 memory + the micro-program); 2026-10-19: save states (`stage_capture.py --savestate`) carry vu1Memory.bin and GS.bin, but only the last packets of the frame and no frame (hardware renderer) | `stage-geometry.md` 2.1 |
| 2 / 3 | stage effects started by fighters and moves: the floor dust of 6016 .. 6019, 6022, 6025 and 6026 with the smoke textures of types 32..43 is ported (`engine/fighter_fx.gd`, `motion-commands.md` 5) except its weapon-point bone sets; the breath (24) is ported (`engine/stage_breath.gd`, started by command 49; its voice plays through the voice path, `BoutViewer._breathe`); the fighters' water splash (29) is ported (`engine/stage_splash.gd`, from the stage push); the falling-water streaks of `SplashMng` (14) run by themselves (`engine/stage_cascade.gd`); the drifting grass (65) runs (`engine/stage_grass.gd`) with its pull by the `Twister` of command 5007 | ported (the flip-book strips of 0116, type 26, turned out self-running and are ported) | `stage-geometry.md` 3.1 / 3.3 |
| 2 | motion-script VM in the viewer: the world step of `06` 8 / 8.0 - body push ported (`engine/world_step.gd`, checked on `motion_world1.json`: >1 mm position steps 24 % -> 18 %, and 4.8 % / 7.3 % of the clean steps after the clip baking fix and the hit knockback FUN_001e7188, `06` 8.0 / 8.0.1), stage push FUN_001c0128 ported (`engine/stage_push.gd`, 8.0.2: clean steps over 1 mm 1.6 % / 1.8 %), ground pass FUN_001de698 ported (`engine/ground_pass.gd`, 8.0.3: inertia damping 0.8545, height correction; the foot plant and leg IK 8.0.6, every leg slot matches the game in the median on `motion_world3.json`), the masses FUN_001e6370, the throw hold / start / sync (8.0.4), the hit detection FUN_001b8d80 (8.0.5: the shapes' activity per frame needs a capture), the contact pass sc3_hit_resolve_contacts (8.0.8, `engine/hit_resolve.gd`: results within 12 of 3466 clean steps), the hit side and the 2ND task's hit reaction and tail (8.0.9, `engine/hit_react.gd`, the pose root yaw `MotionVM.pose_yaw`: the side matches in 5004 / 5007 steps, contact results in all but 1 / 4 of 5007 and 0 / 1 of 5918 steps with the frame order of 8.0 and the per-frame shape activity of `motion_world2.json`), the face controller and expressions (`engine/face_ctl.gd`, `animation.md` 7), the fingers (`engine/hand_pose.gd`, `animation.md` 2.5), the weapon mechanisms and their switch FUN_001e69d8 (`engine/weapon_mech.gd`, `formats/model.md` 5.8), the weapon slots' scale FUN_001e9258 with command 3002, the chained weapons' joint springs with their modes FUN_001e6838 (`engine/swing.gd`, `formats/model.md` 5.6), the sound effects of the SE table, the voices, their sequences and the lip sync (`engine/sound_se.gd`, `voice_seq.gd`, `lip_sync.gd`, `05` 5.3 / 5.4), with the SE ids the dispatcher remaps by the attacks and the streamed voice.afs lines, the steps' sounds and dust (`engine/foot_steps.gd`, `06` 8.0.10), the steps' grass blades (`engine/grass_pool.gd`) and the SE classes 0x1000 / 0x2000 / 0x4000 with the triple hit layer of 0x7a (`engine/sound_se.gd`) run since; the body's impact FUN_002806c0 of the commands 2018 / 2019 and the wall hit with its grass blades runs since 2026-12-24 (`engine/body_impact.gd`, `06` 8.0.2); so do its breakable walls and water splash (`engine/stage_walls.gd`, `formats/stage-geometry.md` 3.1), the effect commands 5000 .. 6027 (`engine/command_fx.gd`) and the weapon trails (1000 / 1024, `engine/weapon_trail.gd`; the sprite system FUN_0020c588 is ported for its default emitter: 1020 / 1025 kinds 0..13 / 17 and trail modes >= 8, its streaks: 1006, and its ribbons: 1018 on the 1010 follow point with its flash, 1020 kinds 14..16, its quads and 1029's bursts, `engine/fighter_sprites.gd`; `formats/motion-commands.md` 5) | VM, natives, queries, the gameplay commands and the contact window table ported (`engine/motion_vm.gd`, `motion_query.gd`, `motion_cmd.gd`, `fighter_motion.gd`); on `motion_attract3.json` the positions differed by more than 1 mm in ~24 % of the steps (mm .. cm, throws up to 0.5 m); `motion_world1.json` holds the whole matrix arrays and the shape objects; 28 % of its steps read the current array after the next pose evaluation and are not counted clean | `07` 6.5 - 6.7, `06` 8.0, `formats/model.md` 7.1 |
| 2 / 3 | hit-stop and the per-fighter physics pause it triggers | closed (2026-10-19): the pause flag +0x22c4 is the START pause of the pause controller 0x419d54, not a hit-stop; no hit path writes it (`model.md` 5.6) | `model.md` 5.6 |
| 3 | breakable debris: the combat source of the hits (FUN_002806c0, power 1) | closed (2026-10-19): FUN_002806c0 posts the hit (FUN_00170e38, power 1) only for the SE id 0x62, which the motion commands 2018 / 2019 pass [corrected 2026-12-24: read as unused; ported, `BodyImpact.breaks`]; the other shipped sources, the commands 6022 / 6025 and the stage push's wall breaks, are ported (flights, marks and the level >= 3 weights ported (`StageAnim.break_group`, viewer `--break=G`); the commands 6022 / 6025 raise their hits (`FighterFx.breaks`, the polygon's group code)) | `stage-geometry.md` 3.1 / 6 |
| 3 | stage-event blasts (`WindLBom`, `add_blast`) | closed (2026-10-19): the wall hit (the stage push's FUN_002806c0 with kind 0xf) and, since 2026-12-24, the commands 2018 / 2019 start them once per 60 frames (`06` 8.0.2) | `model.md` 5.6 |
| 3 | the game's random generators (wind sequence, random branches of the mover paths) for replays that match the game frame by frame | **deferred (2026-10-19)**: frame-by-frame alignment is not possible without porting every consumer of the shared generators in the game's call order; the six generators and the boot seeding chain are ported exactly (`engine/game_rng.gd`, `03` 4.1); the boot seed comes from the hardware timers, so matching a recorded bout needs the seed or the states read from the game, and the ported systems still draw from the port's own RNG (switching them needs the game's call order per frame); 2026-10-19: frame-by-frame alignment needs every consumer of the shared generators in the game's call order (the fighters' AI, effects, stage objects, sounds), which only a whole-game port has, so the viewer keeps per-system generators with the game's distributions; 2026-11-26: the computer players' free runs meet the same limit (5.1, phase 6): single steps from captured states equal the game, a free run leaves it where other code draws the shared generators between the AI's draws; **2026-12-23, settled**: that other code is sc3_frame's idle wait, whose draws follow the EE's spare time (`03` 4.1 "Between frames"), so no port can reproduce them from a seed; a replay needs the states read at each step, and with them the computer players' whole bouts equal the game | `model.md` 5.6, `stage-geometry.md` 3.1 |
| 4 | the bout camera: the viewer's camera is not the game's, so the occluders and camera fades show other nodes than a bout (under the game's camera the captures match) | the in-bout `GameCamera` ported (2026-10-19, `engine/bout_camera.gd`, viewer `--camera=bout`; 59 of 60 in-bout steps equal to a capture, `05` 3.1) and the attract's showcase, follow and record (round-end) slots of the director (2026-10-19, `engine/camera_director.gd`, viewer `--camera=showcase[=N]`; 3,183 of 3,224 showcase, 1,503 of 1,526 follow and 882 of 884 record-camera steps equal to a capture, `05` 3.2); the throw camera (slot type 12, started by the motion command 47, with the MotionCamera playing the fighters' KH11 chunk-2 camera tracks, decoded 2026-10-19) and the sub-camera blend ported and run by the viewer's `--camera=bout` (`engine/throw_camera.gd`, `engine/camera_blend.gd`; every step equal to scripted bouts, 2026-12-24, `05` 3.2); the round intro's "great" camera (director mode 3, slot type 2; earlier read as the round end's) ported from the code (2026-10-19, `ThrowCamera.great_start` / `great_step`) and run from every round's phase 1 in a player's bout (2026-11-23, `ThrowCamera.round_intro`; its weights and sub-camera 3's eye equal a Standard bout's captures `intro_standard1.json` / `intro_standard2.json` frame by frame, `05` 3.2 "Mode 3"); so is the round start (director mode 2: the StareCamera, camera type 4, and slot type 4) and modes 6 / 8 / 0xb (slot types 11 / 7 / 9, the StayCamera camera type 5), every step equal to a Standard run (2026-12-24, `camera_scenes1.json`); so are the track slots 14 / 16 / 17 (code only); the bout variants 0x12 / 0x13 and the event camera (command 4014: the a3 scene cameras, equal to a3/0001's chunk frame by frame; which settled the a3 record layout and cut count) too; and mode 0x10's FreeCamera (2026-10-19; type 14's loaders are dead code in A10); the stage intro and panorama play the a4 tracks frame for frame; **closed (2026-12-24)**: the throw camera, the blend and the modes 2, 3, 6, 8 and 0xb equal the game on captures of played bouts, the GameCamera's round start on `camera_rounds1.json`; the modes 0x10, 0x12 and 0x13 and mode 2's third variant are code only, as the arcade never starts them; the bout goes on behind CONTINUE?, the game over's fade and a challenger's window, under the modes 6 and 8 (2026-12-24, `03` 2.4.1, `tests/test_live_bout.gd`), and stands still under a scene's dim, which holds the display (2026-12-25, `05` 3.3) | `stage-geometry.md` 3.2 |
| 4 / 6 | lightning (`LgtSE`'s thunder ported: `StageFx.lgt_se_step`; `LgtLight` ported: `StageLights.lgt_*`, 0 mismatches on a 0592 capture); the meteor strike (22: no drawing of its own; it recolours the scene lights and places sound sources by a node the stage animation already flies) | closed (2026-10-19): the lightning itself is ported (controller, bolts with branches, clouds, glow, sparks, the weight words of type 23: `StageFx.lightning_step`); type 22 and `MeteoSun` ported (`StageFx.meteor_update`, `StageLights.meteo_*`; 0 mismatches on a 0324 capture); their sounds are played (`SoundSE.positional`, the thunder, the strike, the flip-book strips); the stage's loop voices, sound slots and type 68 `StgSnd` too (`StageSound`; `StgSnd` mode 2, the music level, is not set) | `stage-geometry.md` 3.1 / 3.3 |
| 4 | the stage lighting tables and the draw stream's lighting matrices (fighters are lit by one Godot sun; the stage is unlit, its lighting baked into the vertex colours), and which game state plays the camera tracks | decoded (65/65 lighting tables, 116/116 camera tracks; the light records as the loader FUN_0022bbc0 reads them: `root-a4.md` 4.1); the light update and the evaluation FUN_00145378 are ported (`StageLights`, one-step match with the game on capture 6: light objects, channels 0 and 2), and so is the loader (`load_table`, the stage glb's `extras.sc3_lights`; equal to the game's objects on a4/0040); the fighters' VU1 lighting runs in the viewer (`FighterLight`: programs 0 / 1 / 2 with the materials' constants, `--light=off`); the stage's own lit draws (`StageShade`: op 0xb's constants per vertex, 2026-10-31), the evaluation of channel 0 for them and the lightning's and the meteor's recolouring are ported; the viewer follows a track with `--track`; the tracks are the director's stage intro (K + 1, mode 1) and panorama (K + 3, mode 0xd), ported as its track slots (`--camera=intro=` / `--camera=panorama=`, 2026-10-19) | `stage-geometry.md` 3.2 / 7 |
| 4 | captures of the other stages with movers or gimmicks (0028, 0310, 0508, 0522, 0564; the variant-1 clip players of 0344) | closed (2026-10-19): all six captured and matched (`stage-geometry.md` 3.2; 0522 fixed the switched players' byte 5) | `tools/README.md` |
| 5 | instance flags (attract / event fades, the record 0xc bounce kick): nonzero values were never met, the setters are not found (2026-12-23: the bounce kick 0x40000000 is the camera shake's third update, `05` 3.2 "The shake"; no file has a record 0xc) | **deferred (2026-10-19)**: no writer found statically; finding one needs a write watchpoint on a live object's +0x1a, which PINE cannot set, and the flags stayed 0 in every capture; stay 0; 2026-10-19: the flags come from the draw object's +0x1a (FUN_00115b08); no constant store and no writer found among the constructors that write +0x19 / +0x1a; zero in every attract capture and save state | `stage-geometry.md` 3.2 |
| 6 | hit effects / VFX, the VU1 micro-programs of the effects (section 7 item 9) (the pulse record's sound: closed 2026-10-19, the only pulse record of the DVD, 0428's, has b2 = 0) | **ported 2026-11-26 (phases 6.13a .. d; decoded in 6.11)**: the hit effects are the spark dispatcher FUN_001dc878 [B03] (called from the hit reaction; `HitReact.on_sparks` is the hook): sprite bursts of the ported sprite system (two emitters and the hit classes' rows not ported), a shock wave and a spark mesh of their own, dynamic lights of the stage light list (ported, `engine/stage_lights.gd`) and per-side light dimming [corrected: not VU1 effect objects]; FUN_00210a50 is the stun aura | `formats/motion-commands.md` 5 "Hit effects", `05` 3.4, `06` 2 |

**§5.2 closed (2026-10-19)**: every row is ported, closed or marked **deferred** with its reason above. The deferred ones need
tools or data the project does not have yet (a write watchpoint, a frame dump between frames, a VU1 / GS trace, a played bout
with throws and round transitions) or a later phase's systems (a second fighter with hit resolution, the effects' systems).

Closed after phase 1 (2026-10-18): the second motion layer - it is the weapon layer (pose layer 5 = a5/0000 chunk 9 per fighter id),
exported for the clips with parent bytes -2 / -3 with the grip tilt of clip flag 0x1000 (`animation.md` 2.4);  stage texture animation - the texture flip-books (the draw tuple `(0x14)` turned out to be
their frame upload, not a packet flip-book) and the op-0x08 scrolls / sprite sheets / waves run in `remake/engine/stage_tex.gd`;
stage effect objects - the task / sprite runtime of the effects is decoded and the self-running types are ported in
`remake/engine/stage_fx.gd`: lens flares (4), snow / ash / embers (19), rain with splashes (27), will-o'-wisps (13), falling rocks
(21), the leaf vortex (25), wave sheets (28) and cherry blossoms (0) (`stage-geometry.md` 3.3; the others wait for their phase
below); destination-alpha blends - the `C = Ad` stage draws are env-map passes of VU1 program 3 (the microcode is disassembled,
`tools/vu_disasm.py`) and take Ad from the pass under them (`stage-geometry.md` 4.2; the 393 non-env ones stay C = As [L]).

Closed with the motion-script VM (2026-10-18): chaining / blending of motions - a motion change swaps the clips, the cross-fade is command 14 `POSE_BLEND` (a world-space blend toward the previous pose, FUN_001c73a8) and the weight ramps of command 2; both run in `FighterPose` / `MotionVM` (`animation.md` 2.3). The pose evaluator's other parts are ported and checked against a capture
(`remake/tests/test_fighter_pose.gd`): the root's body turn and the clips' base turns, the hip scale, the extra layers' slot masks,
the opponent's clips of a throw, the anchored root and the look at the opponent (spine and head, FUN_001e50b8 / FUN_001c4eb8).
The eyes' look (the face bones' eye objects, `formats/model.md` 5.7, `engine/face_pose.gd`) and the camera target of look mode 2
(`06` 8.0.7) are ported too (2026-10-18) and the eyes match the game on `eyes_attract1.json` (2026-10-19); the translation scaling of header flag 0x8000 needs no port: no clip of the packs sets
the flag. The other face bones stand at their bone-table rest pose (FUN_001d20b0, the same file). The expression layers of the face pose FUN_001cbb98 are written by the face controller FUN_001d3338 (`animation.md` 7, `engine/face_ctl.gd`, 2026-10-19). The type 16 switches 0x1395 / 0x1396 need no port either: no fighter script
issues them.

Closed while finishing phase 1 (2026-10): motion-script commands 0xfb9 / 0xfba (mover path and speed) are issued by no script, so
nothing is missing there; the eagles of 0021 (layout 1) are captured since `--layout` writes the layout beside the stage id.

## 6. Verification strategy (how to know the remake matches the original)

1. **Format parity**: every converter has a round-trip or checksum test (existing: `test_chunks.py`, `test_a4_parse.py`; add per format).
2. **Trace comparison against the emulator**: run PCSX2x6, save states at key frames (see `02` section 6 for the save-state/Ghidra procedure), read
   fighter structs from EE RAM (P1 `0x3dd980`, P2 `0x3fbb00` in build A10 [C]) and compare life/state/position per frame with the remake's sim given the
   same inputs. This is the strongest oracle available; it also identifies which build (A10/B03) is running.
3. **Data sanity checks**: damage, range, speed values against public frame data for Soul Calibur III (public sources only as hints; treat as [H]).

## 7. Open research items that block or affect the plan (priority order)

1. ~~Hit types, stun/recovery frames, hit-reaction table~~ **closed** (`09-hit-resolution-and-stun.md`; remaining: friendly names of a few hit types, `record+0x50/+0x52`).
2. ~~The ~100 command opcodes of the executor and the query ids~~ **closed** (`formats/motion-commands.md`, `data/mscript_commands.csv`, `data/mscript_queries.csv`); the effect commands 5000 .. 6027 the packs call are decoded and ported too (`engine/command_fx.gd`, `engine/fighter_fx.gd`, `formats/motion-commands.md` 5); the camera shakes of 15 .. 17 and 6022 / 6025 too (2026-12-23, `engine/camera_shake.gd`, equal to captures bit for bit on all three axes, the slams' scripts and the spark mesh's eye included, `05` 3.2 "The shake") and the naming of the 86 status flags (`data/mscript_flags.csv`).
3. ~~KH11 chunk 0 table semantics and the camera-set item format~~ **closed** (`07` 5, `09` 2, `formats/root-a5.md` 4.2; a few camera key fields open).
4. ~~Default animation slots for channels absent from a clip~~ **closed** (`formats/animation.md` 9).
5. Kanji part of the Japanese 16-bit glyph code (`idx = code>>3`; kana done, kanji order follows Unicode - `tools/ee_glyphs.py`); the Korean a2 text codes - localisation. (The A10 build supports only ja/en.)
6. ~~BGM id -> `bgm.afs` index per stage~~ **closed** (`05` section 5.2, `data/stage_bgm.csv`); the costume counts (`04` 2.2.1) and the stages the Standard and Legend routes use (`04` 2.2.3 / 2.2.2) are known too.
7. Which executable build the user's PCSX2x6 setup runs: **B03** [C] (`02` section 6.6; `01` section 6.2 shows why: the dongle's build stamp is older than the DVD's). **B03 is now readable offline**: `tools/sc3ac_crypt.py image SC3AC10.BIN b03.img` decrypts it (the loader's own 16-bit stream obfuscation, no secrets), and the functions were aligned with A10 (`02` section 6.7, `data/b03_function_map.csv`): only 14 paired functions differ, the load-time balance patches are gone.
   **Remake baseline = B03**: the rules to take from it (ring-out landing/collision guards, no move special cases, no balance patches) are in `10-b03-differences.md` section 2; add a ring-out scenario to the trace comparison.
8. ~~Operator-setting defaults (round time, life bar), in `0x437ef8..0x437f30`.~~ **closed** 2026-11-23 (`04` 5.1: the boot's copy `FUN_00203b18` and the bout's set-up `FUN_001a0868`).
9. ~~Hit effects/VFX data~~ **closed** (phase 6, `formats/motion-commands.md` 5 "Hit effects"); the VU1 microcode is reproduced where the port draws through it (skinning, the lighting programs).
