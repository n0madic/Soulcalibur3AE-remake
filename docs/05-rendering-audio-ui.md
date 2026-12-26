# 05 - Rendering, audio, UI, localisation (EE executable, build A10)

Static analysis of `sc3game_dec.bin` (see doc 03 for method and tags). **[C]** confirmed, **[L]** likely, **[H]** hypothesis.
Addresses are EE addresses of the A10 image; function names (`sc3_*`) are in `docs/data/ee_symbols_engine.csv`.
This document describes *what the engine does* so the remake can reproduce the look; it does not try to explain every GS register write.

---------------------------------------------------------------------------------------------------

## 1. Video output and frame pacing

* Logical screen **640 x 448** (all UI pictures in a2 are 640x448; HUD code positions text with `640.0 - w - 16`, `448.0 - h - 16`, `FUN_00190ce8(0x43a00000 = 320.0, y, ...)` centres at x = 320) [C].
  The display is **NTSC 59.94 Hz, interlaced, drawn in frame/field mode** (`DAT_003941b4[0x75] == 2` = frame mode; `DAT_003995ab` toggles the field each frame; 525 lines, 480 visible, `DAT_00399584 = 0x20d`) with an alternative 50 Hz table (`DAT_00399558 == 1`, 625 lines) and a progressive/VGA-style
  path selected by `DAT_0039bfa8 == 1` (`FUN_0013a7c0`/`FUN_00141fc8` choose between the display-setup function tables at `0x39a210`, `0x39a220`, `0x39a230`, `0x39a240`). [C for the constants, L for the field semantics]
* **Frame loop** (`sc3_frame`, `0x12db20`, doc 03 1.1): swap the packet double buffer (`FUN_00148438`: `DAT_0039bd86 ^= 1`, structure at `0x39bd60 + 0x90*n`), set GS context registers through GIF packets built at the scratchpad cursor `0x70000000`, then **for each of up to five view contexts** (`DAT_00399553 < 5`; view blocks of 0xe70 bytes at `0x3945d0`, flags `+9`/`+8` = active 3D / 2D) select the camera (`FUN_0012ab18(view)`), run the task tree for that view (`sc3_task_run`, `FUN_00128500`) and finish it
  (`FUN_0012a928/ad00`); then flush DMA (`FUN_0010f6d8`, `FUN_0010fa88`), wait for the GS `FINISH`/vsync (`REG_GS_CSR = 0x100`), and flip the display buffer with the field-dependent `FUN_00142108` (calls the table functions above). Late frames are detected with the TIMER0/HBLANK counter (`DAT_00398a04`, `DAT_0039bfcc`) and the frame is repeated or the time-step is scaled (`DAT_003995b4`, `DAT_003995b8 = target/actual`). [C structure, L details]
* Update rate: one logic step per field at 59.94 Hz; `DAT_00399560` (1 normally) can stretch a step over several fields (30 Hz mode) [C].
* VBLANK interrupt handler `0x150648` only services CRI ADX (`FUN_00332a00`); there is **no game logic in interrupts** [C].

## 2. Display lists, DMA and VU1

* All draw data is a **linked list of GIF/VIF packets** built in two 128 KiB-class buffers (`DAT_004e5354 + n*0x20000`, descriptor ring in scratchpad `DAT_70000008[2]`) and sent through DMA channel 1 (VIF1); the ring toggles with `DAT_70000004 ^= 1` and is kicked by `FUN_0010cdd0` (`sc3_dma_send`).
  `FUN_0010eb70` initialises the ring (`GIF tag 0x1000000000008001`-style A+D headers, `GS_IMR = 0x7c00`) [C].
* **VU1 microcode** lives in the data area at `0x38ca18-0x392000` as VIF `MPG` uploads (`0x4a......`); `tools/vu_disasm.py` lists the
  uploads and disassembles them (`dis work/ghidra/a10/sc3game_A10.bin 38ca90 933 990`: the stage env-map program,
  `formats/stage-geometry.md` 4.2):

| set | address | content | selected by |
|---|---|---|---|
| A | `0x38ca90` (MPG blocks of 256 instr. at VU1 addr 0/256/512/768 + a 153-instruction tail at 1024; length word `0x24ff`) | main model/stage pipeline, variant with flag `0x40000` | `FUN_00109f90(view, flags)` writes the pointer `DAT_70000384` and the length `DAT_70000388 = 0x24ff >> 4` |
| B | `0x38ef90` (5 x 256 + 72 instr.; length `0x2a7f`) | alternative pipeline (flag clear): different lighting/skinning combination | same |
| C | `0x391a0c` (172 instr. at addr 0) | small utility program (sprites/2D?) | `0x100890` |
(VU0 macro instructions appear in the vector code: `lqc2/sqc2/vadd` in animation/matrix helpers `0x100258...`.) The microprograms implement the vertex streams described in `formats/model.md` (positions + weights, normals, uv + bone index, colour); [L].

* GS memory use: frame buffers at FBP words `0x6c00` / `0x7200` (`FUN_0012cbd8(0, 0x6c00, 0x7200, ...)`), offscreen render-target templates are the stripped `256x192` / `128x96` packs of a2 slots 33/34 [L].
* Per-surface-type effect handles (`BGEFSStH/PeH/WoH/SoH/WaH/GrH/WiH/MeH/CaH/IcH/LaH/SaH` and the smoke/ripple effect tasks `SmokSton, SmokPebb, SmokWoWa, SmokWood, SmokSoil, SmokWate, SmokGraa, SmokWire, SmokMeWa, SmokMeta, SmokCarp, SmokIce, SmokLava, SmokSand, SHEfSpMe, SHEfSMMe, SHEfCDSm, SHEfShWa, SHEfSaFD, ...`)
  are chosen by the floor material under a fighter's feet (stone / pebble / wood / soil / water / grass / wire / metal / carpet / ice / lava / sand) [L] (`0x29e078-0x2b2600`).

## 3. Scene composition

* **Lighting**: per-stage light tables (a4 container chunk 2, task `STAGE LIGHT`, `FUN_001e9cdc`) and per-character light data (`LIGHT DATA`, a5/a3 lighting tables, `FUN_001e3584`); character lights `huLight` / background lights `bgLight` (task names at 0x4c01a8 / 0x4c01a0, used by gimmick type 7's two lights; light list object 0x39bb70 with channel bit masks, `stage-geometry.md` 3.1 type 7), weapon glare `GlareMan` (`0x1e0110`), global fade constants `0x3dbe76c7`, `0x3dab1c42`, `0x3da82409` pushed with `FUN_00131880/88` before each view. [L]
* **Shadows** (B03 addresses, 2026-11-27; ported): the fighters cast **modifier volumes** ("MdfV", strings 0x4c75d0 ..
  `MdfV-C2S`, `MdfV-End`, `MdfV-Stt`), not a render-target picture (corrected: earlier "blob/projected shadows rendered into a render
  target [L]") [C code].  `FUN_001f9e28` creates the pass task `MdfV-Stt` (class 0x8000, priority 10000, update 0x1f9d40, draw
  0x1f9698) unless `DAT_0042b242` is set; `ShadowRS` (`sc3_shadowrs_task_create` 0x1fcae8, vtable 0x4b3050, created from 0x1a87b4 /
  0x1a9548 / 0x1e2e54 while `DAT_0042e110` = 1, then 2) restarts it: when the count of volume objects `DAT_0042b240` (each one's
  init 0x1f8c48 adds 1, its end 0x1f8c70 takes 1) is 0 it clears `DAT_0042b242`, calls `FUN_001f9e28(0)` and builds both sides'
  volumes (`FUN_001fc9a0(side)` -> `FUN_001fc448(fighter +0x22d0, +0x22c0)`).  `FUN_001fc448` makes a `DmyStopr` object and a
  `ChkLand` task (vtable 0x4b3080) on the fighter's model and copies the fighter's volume records (0x20 bytes each, from tables picked
  by the fighter `+0x2320` / `+0x2322` / `+0x232e`: `FUN_001fc1a8`, `FUN_001fc240`, `FUN_001fc2f8`) to 0x526c70 + 0x400 x side; per
  record (its `+0xc` a kind 0 .. 4, the game modes 10 / 0x10 and the battle phase 0x17 swapping 2 / 1 for the rounder 3 / 4: the demonstration's, mode 10 [C code +
  the console's shots, 2026-12-25]) `FUN_001fb3a8` makes one volume object
  `Sdw<side + 1>` (class 0x8012, vtable 0x4b1190, draw callback `+0x1c` = `FUN_001f9eb0`).  The meshes are built once
  (`FUN_001f9110`): spheres by `FUN_001f8d90(radius, buffer, segments)` = (0.2, 0x523bf0, 6), (0.75, 0x524a70, 6), (0.7, 0x5258f0, 3),
  (0.5, 0x526170, 2) and a quad `FUN_001f8cc8(0x42e080, ..., 0x5267f0, 0x12, 4)`; kinds 0 .. 4 take 0x5267f0 / 0x526170 / 0x5258f0 /
  0x524a70 / 0x523bf0.  Every frame `FUN_001f9eb0` places its volume on its bone's matrix and stretches it along the shadow direction
  of the fighter's light channel (the evaluator's `+0x710 + 0x10 ch`, `formats/root-a4.md` 4.1) down to the floor under it
  (`FUN_001fbc80`: `FUN_001c28b0` at the bone's point moved by the direction x 0.75 of its height, at least -5) and past it, and
  drops it when the bone is more than 0.15 below that floor.  **The records** [C code]: `FUN_001fc1a8(id, k)` picks the fighter's
  string from the pointer table 0x42d358 (4 per fighter id below 0x50, k & 7 above 3 -> 0; ids from 0x50 take id 10 for a
  fighter-info byte 6 of 1, else 0), `FUN_001fc240(w, 8 if +0x232e = 1)` the weapon's from 0x42d858 (9 per weapon below 0x28; above
  0x2f a list at 0x42ddf8 of 0x20-byte rows); a string not starting with 'A' .. 'Z' falls back to the table's first.  The string:
  byte 0 the scale letter (s = 1 + (c - 'A') / 4), byte 3 the record count, then 8-byte records from byte 4: three unsigned sizes
  (x 0.01 s), the kind (signed), three signed offsets (x 0.01 s) and the bone (signed; |b| >= 0x40 maps to +-(|b| + 0xc0)), copied
  as 0x20-byte float rows (`FUN_001fc2f8`); 0x2b / 0x2c and 0x13 take no fighter rows.  `FUN_001fb3a8` scales the sizes by 0.625
  and adds 0.4 x size x to the offset's x.  The remake reads the strings from the user's executable
  (`tools/viewer_assets.py --smoke-tables`, `assets/data/smoke_tables.json`).  **The pass** [C code, GS registers]: `MdfV-Stt` (priority 10000, draw
  `FUN_001f9698`) sets context 2 to the 16-bit mask buffer (FRAME_2 FBP 0x168, PSMCT16S, 640 wide), the scene's z buffer
  (ZBUF_2 ZBP 0xd2, PSMZ24, no write) with z test always, fills it white with alpha 0x80 by ten 64-pixel strips, then z test
  GEQUAL with the alpha bit masked for the volumes; its update (`FUN_001f9d40`) makes `MdfV-C2S` (priority 20000, draw
  `FUN_001f9b08`: ten 64 x 448 sprites copy the mask buffer, read as a PSMZ16S texture (TEX0_2 TBP0 0x2d00 = page 0x168, TEXA
  0x80 / 0x80, alpha test GREATER 2), into the buffer FBP 0x1ae, PSMCT16S) and `MdfV-End` (priority 20001, draw `FUN_001f9200`:
  FRAME_2 back to FBP 0 PSMCT32, ALPHA_2 0x44 = (Cs - Cd) As + Cd, one untextured screen sprite (PRIM 0x346) in the shadow colour
  at z 0xfffe, z test GEQUAL on ZBUF_2 = FBP 0x1ae read as PSMZ16S, no z write) [C code; corrected: "End: one sprite textured
  from 0x1ae"].  ALPHA_2 blends the RGB alone: End writes its A into the frame's alpha of every shadowed pixel, which the soft glow's
  alpha test of the stages with AREF above 0x80 reads, so no shadowed pixel glows there (`formats/stage-geometry.md` 3.1 "The
  masks") [C code + picture: 0428's pair].  The GS's z formats order a page's blocks differently (block XOR 24: x XOR 32, y XOR 16 within each 64 x 64
  page), and the copy's reading as z and End's z test undo each other, so End tests each pixel against its own mask value:
  it draws where the value is below 0xffff, i.e. wherever the mask is not white.  The colour is the evaluator's smoothed shadow colour `+0x1510 + 0x10 ch` of the
  fighters' channels 1 / 2 (masks 0x80000002 / 0x80000004; with `DAT_0042b243 & 3` = 2 / 3 (one side's `+0x233c` 0: a side without its model, as the model tasks write the word every frame whether the fighter is drawn or not, `formats/model.md` 5.10 [corrected 2026-12-23: "one side hidden"])
  channel 1's is copied to 2 / 2's to 1, and a fighter below `+0x4454` takes the other's), then mixed 3 : 1 toward the fainter
  one while the video mode `DAT_00398f60` is below 2, else toward the stronger [C code, 2026-11-27; corrected: "toward the one
  of the larger alpha"], w its alpha; `FUN_0011aa20` packs it for the sprite (each channel min(trunc(c x 255), 255), A =
  min(trunc(w x 128), 255)) [C code].  `DAT_0042b243` (set by `MdfV-Stt` each frame): 1 on,
  4 off (`DAT_00398f5b`, or no volume drawn), 0x10 with `DAT_00398f69`.  On save state 532 the pass is on with 43 volume objects,
  the channels' shadow colours are (0.048, 0.014, 0) at alpha 0.522 / 0.475 and their shadow directions (0.011, -0.973, -0.229) /
  (-0.057, -0.991, -0.092) [C state]: a pixel inside a volume keeps about 0.5 of its colour, as Astaroth's legs do there (0.54 ..
  0.57, `formats/motion-commands.md` 5 "The strong hit's light") [C picture, below].  The strong hit's light casts the volumes
  while the stage is dimmed below 0.8 (3.4, the shadow weight `+0x3c`).
  **The volumes** [C code]: kind 0 is a box, kinds 1 .. 4 a stadium outline in x / z (`FUN_001f8d90`: ends of x radius r, z radius
  1, n segments a half turn) extruded along y 0 .. 1, each placed by its instance (`Sdw` task + 0x50: +0x0 0x42 for a subtracting
  volume (ALPHA 0x42) else 0x48, +0x1d shown, +0x1e drawn, +0x30 size, +0x40 offset, +0x60 the eased start, +0x64 slot, +0x67
  side, +0x68 & 0x10 the weapon's, +0x69 kind, +0x6a flipped, +0x88 / +0x8c the volume it goes with and that task's id, +0x90 the
  fade, +0xa0 the eased long axis, +0xf0 the matrix).  Its depth test uses the camera depth, column 3 of the product `+0x448`
  points at while the frame is made: the newest frame's camera, which in a save state is the buffer the effects' records stand
  on (`fx_camera`), not the picture's [C state, 2026-12-22: every drawn volume of 42 states; corrected: "the product `+0x448`
  points at is two frames old in a state saved before the frame's camera update"].  **A subtracting volume goes with the volume
  made just before it** [C code + state, 2026-12-22]: FUN_001fb3a8 keeps the task before a 0x42 one when it is a volume too
  (+0x88, its id +0x8c), and FUN_001f9eb0 hides it, without a step of its eased values, while that one is gone, not drawn, or
  was dropped (`+0x2c` -1) when it was drawn last; so Tira's ring goes on the frame after her blade's volume comes too near the
  camera, instead of darkening its own patch (states `strong_001072_d10`, `001388_d2`; the other three with a ring draw both).  A pixel inside two volumes is darkened once (the mask is a
  union) [C state 532]; a subtracting volume (a negative bone record, Tira's ring of resource 0x23) counts -1 (below) and so
  carves its part out of one adding volume, while alone it wraps to level 15 and darkens [C state 232 of `states3`, 2026-11-28:
  on the picture's frame's mask buffer the 84 inner fighter pixels where one adding volume and the ring hold the point read
  level 0 (not darkened), the 18 the ring alone holds level 15, both as the port counts them; corrected: "carves its part
  out", L].
  **The volume's draw** [C code: B03 FUN_001fabc0, draw type 0x12 of the task table B03 0x392028 (0x11 FUN_001faf48)]: each
  vertex of the strip is projected by the product `+0x448` names and goes by its triangle's screen winding (the cross product
  of the strip's last two edges, alternating with the strip's parity) into one of two GIF packets of the same length (the other
  takes a dummy vertex that draws nothing there), the colour (0x10, 0x10, 0x10, 0x80): the negative winding with ALPHA 0x42
  (Cd - Cs As), the other with 0x48 (Cs As + Cd), the two swapped for a subtracting volume (its `+0x0` 0x42); the packets go
  straight to the frame's chain (`+0xa` 0) or into the ordering table (FUN_0010d868, key 0.1).  **A vertex whose clip w is
  below 0.08, or whose `ftoi4` x / y leaves 16 bits (the GS's guard band: x / y outside 0 .. 4095.9 about the frame's centre
  2048), drops the whole volume** (`+0x2c` -1, else 1).  **So a leg's shadow breaks off at the foot in the arcade** [C code +
  C state, 2026-12-25]: under a low, near camera with the shadow falling toward it (a player's bout on 0414) the thigh's and the
  shin's volumes reach past the camera's bounds and go as a whole, while the foot's short one stays, a round spot under the
  shoe: P1's in the game's own picture `states_shadow/t0414_380` (his shin's volume, slot 20, dropped).  In 147 save states
  the game dropped 249 of 5131 drawn volumes, 33 of them of thighs and shins, and `ShadowVolumes.gs_dropped` drops the same ones
  on the camera the newest volumes were built on (the picture's, a frame older, differs on 5).  **The remake leaves the volumes
  whole**, its own choice: no drop, and no shortening or hiding near the camera (`ShadowVolumes.WHOLE`);
  `--arcade-shadows` brings the arcade's cuts back.  The mask's wrap at 16 (below) is not reached by it: at most 12 whole volumes
  lie over a floor point of the picture (every 8th pixel of the 147 states) [C state].  **The mask's level** [C code]: the mask starts white (5 bits a
  channel, 248) and each drawn face in front of the scene's point adds or subtracts 16 with COLCLAMP off, so it holds 248 +
  16 n modulo 256; a volume whose front faces add and back faces subtract (seen from outside) changes n by +1 where it holds
  the point and leaves it where the point lies in front of or behind it, a subtracting volume by -1; a kept volume never holds
  the camera (one of its vertices would lie nearer than 0.08), so n = (adding volumes holding the point) - (subtracting ones)
  and End darkens where n modulo 16 is not 0.  **The saved mask** [C state, 2026-11-27; corrected: "its decode (PSMCT16S) shows
  regular holes; PCSX2x6's hardware renderer keeps its targets on the GPU, so the local memory's copy is probably partial or
  of another moment", H]: a save state's `GS.bin` holds the GS's local memory from byte **425** (4 MB; 509 bytes besides it,
  the registers before and 84 bytes after), not 509 as read before: at 425 the frame buffer FBP 0x8c (PSMCT16, 640 wide)
  is the game's picture pixel for pixel and the mask buffer (FBP 0x168, PSMCT16S) is white (0xffff) with the 5-bit levels
  1, 3, 5, .. (n = 1 .. 6, front faces adding) on its rows 320 .. 447; the rows above it hold the next frame's texture uploads
  (blocks 0x2c40 ..).  Against the port's count on the picture's frame (each volume stepped back to the previous matrix
  array, `ShadowState.volumes(1)`, on the fighters' depth pictures of `render_state.gd`, which then held their blended layers
  of sections 1 / 2 and the alpha-tested ones' holes too and no back faces: not measured again, formats/model.md 2.2 "Draw sections"): state 532's fighter pixels of
  those rows agree on 0.986 of 846 (the count equal on 0.975), state 1003's on 0.863 of 3682 (0.812): the port darkens 462
  pixels the game leaves white, 403 of them inside one volume of side 1 (kind 2, at (0.48, 0.30, 1.63)) that both darken
  on 525 others, as if that volume ended sooner in the game: measured with the camera of the wrong frame for the newest step
  (above), as the 34 volumes "up to 1.12 m off" below; the state is gone, and no state taken since shows such a volume [L: that camera alone];
  other array ages and shifts of the mask by up to 3 pixels agree less.
  **Checked against the game** [C state, 2026-11-27]: in twelve PCSX2x6 save states of the attract (`tools/state_capture.py`,
  `remake/tests/test_shadow_volumes.gd` with `SC3_SHADOW_STATES`) every one of the 36 volumes of each state matches the port's
  build (fields equal) and each drawn one's matrix equals the port's to 1.4e-6 on the fighters' current matrix arrays and the
  render context's current camera; ChkLand's directions equal `DAT_0042e0c0`.  **On the 42 states of 2026-12-22** (18 stages
  and 8 strong hits, `motion-commands.md` 5 "Results") all volumes match, the drawn ones to 2.9e-6 on the newest frame's
  camera (on the picture's, 10 states had 34 volumes up to 1.12 m off where the camera cuts them), the hidden ones hidden.  So do the six states of `work/captures/states3`
  (Tira against Tira on stage 20, `state_capture.py capture --fighters 0x23,0x23 --force 20`), each with the two rings of
  resource 0x23 (kind 2, slot 23, ALPHA 0x42); on 232's picture frame the port's level (each volume on the previous array,
  drawn last over the blended layers) equals the mask buffer's on 0.946 of the 8756 fighter pixels of rows 320 .. 447 and the
  mask's on / off on 0.985 (in the 1473 pixels a ring holds: 0.967, 0.835 with the rings left out) [C state].  On state 532 the shadows take the port's Astaroth legs from a median difference of
  [45, 22, 16] to [11, 5, 4].  **End darkens the blended draws too, on the opaque scene's mask** [C state 532 / 750,
  2026-11-27; corrected: "the rest of their red sits on his shin fur flaps, which no volume covers", L]: what was left there
  is a fur fringe over his left shin (a BLEND material, ALPHA 0x44, TEST 0x5002d), 0.53 .. 0.56 of the port's colour on
  every channel in the game's picture, the shadow's factor; the state's mask buffer holds levels 1 .. 3 on 242 of its 292
  pixels and the shin behind the fringe lies inside the port's volumes, but the port drew its blended materials after the
  pass (Godot's transparent pass follows the screen pass, whose screen texture holds the opaque scene only), so they were
  never darkened.  Which point decides the pictures do not settle (the draw list does, below) [corrected: "darkening each blended fragment where
  its own point lies in a volume overshoots on state 750 (the fit 11.9 -> 12.3, the red share 0.99 -> 0.91)", measured while
  Godot stacked Rock's layers in no fixed order, `formats/model.md` 2.2 "Draw order"]: with the layers in the draw order,
  darkening each blended fragment where its own point lies in a volume gives 750 P2 the fit 11.89 and the red share 0.987,
  darkening it where the opaque scene behind it is 11.88 and 0.987, 532 P2 6.12 and 6.11.  The port darkens where the z buffer's
  point is: End comes after every fighter draw and its mask is the z buffer's, which the fighters' late blended draws do not change
  [C state, the twelve save states, 2026-11-27, `tools/model_list.py`; corrected: "the fighters' ZBUF for these draws is not
  decoded", L]: the blended materials of the fighters' draw section 1 are drawn in buffer set 1, after the stage, under
  ZBUF_1 with ZMSK 1, and End, in the last piece of the GIF list, follows set 1 [C code + C state, 2026-12-22]; **section 2 and the effects
  go out after End**, in the ordering table, and take no shadow (`formats/model.md` 2.2 "The frame's three lists") [corrected
  2026-12-22: "sections 1 / 2", the port darkened section 2 as well]; a section-0 blend (Rock's face) writes z
  with the opaque scene, so its own point decides (`sdw_own`: the nearest z writer's at the pixel); a stage's
  section-0 blend the same (`stage-geometry.md` 3.2 "Draw sections") [2026-12-22], and with it **every layer drawn over it**: the
  mask is one for the pixel, taken on the z buffer End finds [C code + C picture, 2026-12-25; corrected: the port tested a stage's
  layers without z at the opaque scene behind them, which on a half-transparent floor is the ground below it].  A fighter's own
  section-0 blends (Rock's six files and 0176) likewise: they are drawn once more in the opaque scene of a frame that casts
  shadows (`FighterLight.EARLY_Z`, `formats/model.md` 2.2), so Godot's depth texture holds their z, for the late layers over them
  and the surfaces under them alike [C code + C picture, 2026-12-25; corrected: "a late layer over such an edge still takes the
  opaque point behind it, about 50 pixels of a view", and the surfaces under the blend took their own].  On the 31 save states
  with Rock it moves five pictures, all toward the game: 0428 (`states_stages/s0428_300`) lost a dark sheet of 131 pixels beside the
  claw-like ornament at the end of his braid (0055's draws +0x2610) that the game does not show, the mean difference there 9.9 -> 4.8 levels, 0028 29.4 -> 25.0 on 82, the other three 9 pixels.
  **Port**: `engine/shadow_volumes.gd` (`ShadowVolumes`: the records `extras.sc3_shadow_volumes` of `tools/shadow_volumes.py`,
  ChkLand, the volumes, the colour) and `engine/shadow_pass.gd` (`ShadowPass`: one screen pass after the opaque scene, a pixel's
  depth point tested against the volumes' prisms, darkened by (S - D) A / 128 + D in the frame buffer's gamma values); the
  viewer and `remake/tests/render_state.gd` draw them; a pixel is darkened where `ShadowVolumes.mask_level` is not 0 (the
  shader counts the same, `test_shadow_volumes.gd`).  The fighters' blended materials (`FighterLight.SHADED`: blend, add,
  sub) shade themselves where the pass shades the scene behind them (`sdw_masked`, the nearer of two depths: Godot's depth
  texture, which holds the opaque scene alone, and `StageUnder`'s picture of the stage's draws that write their z among the
  blended ones, the section-0 blends and the opaque draws after them, drawn once more as their view distance in the frames
  that cast a shadow and show one of them; 20 of the 65 stages have such draws besides their env passes; every
  shader that holds `ShadowPass.mask_glsl` reads the frame's volumes, colour and A from the global uniforms the pass sets once
  a frame): a blend of the shaded colour over the shaded frame is End's (S - D) A + D
  of the blend's result, an added or subtracted colour takes the factor 1 - A, and a `Cd x As` layer over the shaded frame adds
  S A (1 - As), End's colour being laid once over the finished pixel (`StageShade.MUL_SHADE`, `StageTex.MUL_SHADE`) [corrected
  2026-12-25: "mul is left as it is"; 204 draw nodes of 31 stages and env passes of 16 fighter files].  **Checked** on three save
  states of an attract bout forced to stage 0414 (`work/captures/states_stages/s0414_300`, `_900`, `_1500`): its carpets are
  half-transparent section-0 draws under a layer of light and a `Cd x As` light map; on the 4,300 shadowed floor pixels of the first
  the game's mean is [79.4, 62.5, 48.8], the port's was [89.7, 64.8, 49.1] and is [79.2, 59.8, 46.0], the median difference [5, 3, 3]
  -> [2, 2, 2] levels (what is left there above 12 levels is a flash of the game's effects, which the picture leaves out); drawn case
  by case by `tests/render_shadow_floor.gd` (with a display).  So do the layers the game draws before End that Godot draws after the pass [C state, 2026-11-28; corrected: "the
  stage's transparent surfaces and the fighters' env passes are not shaded"]: the additive env passes of the fighters
  (section 0) and of the stage (`StageTex`, 1 - A of their gamma colour under the mask) and the stage's
  transparent surfaces (its blended section, buffer set 0: `StageShade.shade_kind`, blend / add / sub as
  the fighters'); the opaque env passes and the alpha-tested surfaces are in the opaque scene the pass shades.  On the twelve
  save states the fighters' env passes under the mask move every fit they touch toward the game and none away (798 P2 5.00 ->
  4.89, 891 P1 7.70 -> 7.48, 891 P2 11.12 -> 11.00, 247 P1 7.16 -> 6.99, 404 P2 11.79 -> 11.45, 532 P2 5.79 -> 5.77; the stage
  is the state's picture there, so its layers are checked by the code alone, `tests/test_stage_shade.gd`).  Not ported: FUN_001fbc80's path without ChkLand, FUN_001fc758's volumes
  (B03 code: reached through FUN_001fc9e8 by FUN_0028f848, which builds a fighter's rows (FUN_001fc1a8 / FUN_001fc240, its
  `+0x235a` weapon) into the list of another object (`+0x60 + 4 side`) and is called from the demo scene's code (FUN_0028e648 =
  A10 FUN_0028ec00, FUN_0028f9a0, FUN_0037d0f0), by an event object's set-up FUN_002eae38 (one volume, its own size and
  offset) and by a command of `sc3_cmd_exec` (0x18a6b8, through FUN_002ebe58, on an object of the event context's table
  `+0xdc +0x90`) [C code, 2026-11-27; corrected: "no fighter's"]; **the arcade never reaches them** [C code + C data,
  2026-11-27; corrected: "whether the arcade's ending scene reaches them is not traced"]: the event control's init FUN_0028e648
  builds the rows only for an event id below 0x40 (`DAT_0041a0a0`; the arcade's ending scenes are 0x4b / 0x4c, which take the
  other branch) and the after task FUN_0028f9a0 only in battle phase 0x17 (the ending runs in 0x19, docs/03 2.4.1); FUN_0037d0f0
  has no caller and no pointer in the image; FUN_002eae38 is the init (vtable 0x4bbc98, constructor FUN_002eadd8) of the task
  FUN_002e62b8 creates for command **5005** (`sc3_cmd_exec` case 0x138d, seven arguments), and FUN_002ebe58 runs for command
  **5016** (case 0x1398, nine arguments): of the a3 scripts only scene 0x31 (0049) calls 5005 (twice, `5005(0, 17664, 0, 0, 0, 0)`)
  and no script, KH11 pack or a3 scene, calls 5016 (`tools/kh11_cmds.py` walkers); no arcade bout or ending plays scene 0049),
  resource 0x4a's anchor slots, the fighter ids from 0x50.  FUN_001fabc0's drop is ported
  (`ShadowVolumes.gs_dropped` / `gs_kept`: the viewer and `render_state.gd`; in the twelve states it drops none, as the game,
  whose instances all read `+0x2c` 1, `test_shadow_volumes.gd`).
* **Cloth / hair / wind**: `WindRoot` (`0x1efb10`) sums the wind emitters `WindPara`, `WindSpot`, `WindShok`, `WindRing`, `WindLBom` (code `0x1ed010-0x1ef5c8`) into one wind vector per fighter (`fighter + 0xc40`) that the spring physics of every `__SWING` bone with the wind term uses; the standing `WindPara` / `WindRing` come from the stage's wind object, `EnbuWind` adds gusts in two modes. Decoded in `formats/model.md` 5.6 [C].
* **Stage effect tasks** (created per stage, names are real strings): `Lghtning`, `LgtCloud`, `Spark`, `LgtSE`, `LgtSuper`, `LgtCtrl`, `LgtLight` (lightning storm stage), `SunGlow`, `Flare`, `LFCtrl` (lens flare), `raftctrl`, `spray`, `spray2`, `Shibuki`, `Splash`, `Ripple`, `PoleBig/PoleSmal` (water), `FallCtrl`, `rocks`, `Breath`, `VrtxCtrl/VrtxPtcl` (vortex), `StgSnd`, `factrl`, `traject`, `farrow` (flying arrows), `BatCtrl` (bats), `Spline`, `RideCtrl`, `Sakura` (petals), `Kuroko` (kabuki stagehands), `Chandeli` (chandelier), `Houdan`/`Taihou` (cannon shells, strait stage), `Mouse`, `SubAmbBg/SubAmbHu`, `MeteoSun` (`0x156968-0x16b6b4`, name table `0x4bfe80-0x4c0290`). Each is a task with its own update/draw (`FUN_00156968...`).
* **Camera system**: camera types are named in `0x445c30` (`GameCamera, AttentionCamera, FreeCamera, PlayerWatchCam, StareCamera, StayCamera, GreatCamera, UnknownCamera`; the first set is the in-game/debug camera list) and `0x4cf458-0x4cf4f8` (`CenterCamera, KanseiCamera` (spectate / Kansei = Observing), `SaiseiCamera` (replay), `StayCamera, MotionCamera`; camera director states `StageIntro`, `ThrowMotion`, `Ranking`, `StgMotionMon`, `GRCMEND`).
  The camera director `FUN_00220778(player, mode, ...)` (`sc3_camera_director`, 6 KB) is a switch over modes 0-0xc (0 clear, 1 stage intro, 2 round start / pose, 3 random "great" camera chosen through the jump table at `0x4cf5c0` (6 variants, picked with `FUN_0022c728(n)` = rand), 4 throw, 5 follow, 6/7 player watch/stare, 8 hit-stop zoom, 10 victory, ...) and keeps eight camera slots at `0x443a70` and view objects at `0x445820`.
  Pre-authored camera paths come from a4 (the two `camera track` files at slot+1/+3 of each stage) and from a5 (`TCAM<hex id>` blocks per fighter, see `formats/root-a5.md`); the code reads them as spline keyframes (`Spline` task). [L]
* **HUD / battle UI tasks** (scene 8): `Life`, `Point`, `Frame`, `Timer`, `Name`, `Trophy`, `Karman` (the Legend panel: level, battle dots, medal; 4.4) [corrected 2026-11-22: earlier "life/guard/soul gauge frames"], `Medal2D` (the coin counters of battle rule 72, which the arcade never sets, `formats/stage-geometry.md` 6), win-mark and round banners drawn from a2 UI packs; special event overlays `SLIP OUT`, `SOUL SMASH`, `EARTHQUAKE`, `BLAST CHASE` (text 414-417). Result and level-up screens: `Diagram`, `ResuMana`, `KaStUpDo`, `DispSkil`, `EffeLeve`, `EffeStUp`, `EffeCong`, `ResuText`, `RankMana` (no caller in B03), `RankStan/RankVS/RankKarm/RankTrai/RankKaBa`, `NameEntr` (+ `NaEn*` key sprites; the rankings and both name entries: `03` 2.4.1).
  Select screens use the strings `CHRSELE`, `RETRY`, `S.SELECT`, `SITUATION`, `DEMOPICT` (`0x445d1c-0x446140`) and 30 stage cells named by `STG%03x`/`%d` (`0x4d29d0`) built by `FUN_0025dbb8`.

### 3.1 The bout camera (2026-10-19) [C code; C capture where marked]

**Structure.** The views object 0x445820 holds the camera root (+0x10, `DAT_00445830`) whose 8 sub-cameras (+0xf8 + 4 k,
FUN_00135598) are blended by their weights +0x8c every frame (FUN_00135808: FUN_00132770 slerps the orientation, sums eye
+0x10 and the other fields by weight, FUN_00132138 builds the view matrix). A sub-camera is created by type (FUN_00227230,
jump table 0x4cf670: 0 `GameCamera` vtable 0x4b3dc8, 1 `AttentionCamera` 0x4b18b0, ..., 7 `MotionCamera` 0x4b3a08; the names at
0x445c30; each case stores its float argument f12 as the new camera's weight +0x8c, which the base init FUN_00131f88 leaves alone
[C code, 2026-11-23]: 0 in the modes 1 and 4, so mode 4's MotionCamera on sub-camera 2 starts unweighted, and mode 1's stage
intro gets its weight 1 from the set-up FUN_00224188, whose first call is FUN_00227068(0x445820, 3): sub-camera 3, the track's
MotionCamera, 1 and the others 0 [C code, 2026-11-23; C capture `intro_standard1.json`, a Standard bout's start
(`tools/intro_capture.py`, `tests/test_throw_camera.gd` `SC3_INTRO_CAPTURE`): phase 6 holds sub-camera 3, a MotionCamera, alone at weight 1 for its
360 frames, and phase 2's mode 4 weights neither its MotionCamera nor its AttentionCamera]); the director
(`sc3_camera_director`, mode `DAT_00445808`) moves the weights (FUN_00227068: one slot 1, the others 0). In a capture of the
attract (`camera_attract1.json`, 2,400 frames) the director's modes 7 (slot 3, an `AttentionCamera`), 10 and 4 (slot 5) held the
weight 2,384 frames and the `GameCamera` (slot 0, mode 0) 16 [C capture].

**Camera object** (FUN_00131f88 base init; setters FUN_001339xx / getters FUN_00133cxx..dxx): +4 the projection distance
(617.68 for the GameCamera), +0x10 eye, +0x40 / +0x44 / +0x48
pitch / yaw / roll (turns), +0x50..+0x58 target, +0x60 distance, +0x68 the eye's minimum height (mode +100: 1 none, 2 the
height itself, the eye set on it; any other (0, the K.O. replay's 3) the stage under last frame's eye, at least 0, plus +0x68,
the eye eased up to it [C code, 2026-11-23; "mode 2" alone before]), +0x74..+0x7c
smoothing rates, +0x100..+0x108 / +0x110 / +0x120..+0x128 the smoothed target / distance / angles, +0x178 / +0x17c the pitch
range (-0.25, 0.25), +0x1a8 / +0x1ac the distance range.  The base init's exact words [C code + capture, 2026-11-23]: +0x110 = 0
(the smoothed distance starts at 0, not at the distance), +0x68 = 0x3e999999 (0.3), +0x178 / +0x17c = 0xbe7fffbe / 0x3e7ffd60
(just inside -0.25 / 0.25), +0x1a8 = 0.5; with FUN_00134120's +0x60 = 3, +0x1c0 / +0x1c4 = 0.01 and +0x148 = 1 they are
`CameraDirector.fresh_camera` (0x2f0 bytes); the directors' callers of FUN_00134028 pass the eye floor 0.55 as 0x3f0ccccc
(0.549999952, `CameraDirector.EYE_FLOOR`). **The projection** [C code + capture, 2026-11-28]: FUN_001079d8 (A10) takes the distance from the render context +0xe38 (the
camera's +4) with the frame size +0xe44 / +0xe48 (640 x 448), the factors +0xe30 / +0xe34 (1.1 / 1.0266667 = 1.1 x 14 / 15, the 448
lines shown at 4:3) and near / far +0xe5c / +0xe60 (0.08 / 10000); its cull planes are `normalize(+-pr, 0, (640 / 1.1) / 2)` and
`normalize(0, +-pr, (448 / 1.0267) / 2)` and its projection's focals `pr x 1.1` / `pr x 1.0267`: every save state's matrix holds
x' = -679.448 x + 2048 z, y' = -634.151 y + 2048 z for 617.68, so the vertical field is 2 atan(224 / 634.15) = **38.91 degrees** and
the horizontal one 4:3 of it. [Corrected: this said 2 atan(224 / 617.68) = 39.9 degrees [L]; the port drew the bouts, the select
and the title 2.7 % smaller (`BoutCamera.fov_of`, `Y_FACTOR`).] The port keeps the vertical field and widens the horizontal one to
its window. **The pixel grid** [C code + picture, 2026-11-28]: the GS draws and samples the pixel (i, j) at the integer point (i, j)
of the projection (XYOFFSET puts the centre (320, 224) on 2048 - XYOFFSET) and the display shows it over [i, i + 1), where Godot's
rasterizer samples a pixel at its centre; `BoutCamera.set_gs_fov` moves the frustum by half a game pixel right and down
(`GS_PIXEL_SHIFT`, a frustum camera of the same field), so the port's frame is the GS's: the edges, the glow's alpha marks and
the haze's grid (`stage-geometry.md` 3.1 types 1 / 2); the game's own screen tests (`gs_screen`) and the 2D layers' centre
(`screen_centre`) take the shift off (`tests/test_gs_view.gd`) [corrected: the port's frame lay half a pixel up and left of the
GS's, 0778's glow mask off by 0.5 .. 0.75 of a pixel at every edge].
The base FUN_00132b20 smooths the goals into the +0x1xx values at the
rates and clamps the pitch; FUN_00133090 puts the eye at `target - d (sin y cos(p + 1/2), sin(p + 1/2), cos y cos(p + 1/2))`.

**GameCamera** (init FUN_00228cf8, update FUN_002291d8 -> FUN_00132b20; all rates 1): it orders the fighters left / right as the
camera root's eye sees them (FUN_00229090, FUN_0022ca98; a GameCamera of another kind, `+0x20` not 0, takes the order of view 0's
instead [C code + capture `camera_replay1.json`]), follows each one's camera point +0x3d70 at the rates +0x2e0 / +0x2e4
(rising by 0.1 a frame while anything moves, falling by 0.0765; while the low byte of DAT_003995a0, the count of every 16th VSync, is
0, for 256 VSyncs out of 4,096, as if something moved [C code + capture: the count equals VSync >> 4 on 52 frames of `camera_bout2.json`, and beside two standing fighters a save state has the rate 0;
corrected 2026-12-22: the port left the count at 0, so its camera always followed at the full rate, beside standing fighters too]), aims at their midpoint (eased by +0x1e0 / +0x1e8 that grow by
0.02 a frame up to 0.375 while it lags more than 0.03), sets the distance goal `max(3.2 x the larger fighter scale +0x1544,
(gap + sin(1/4 - gap / 28) under 7 m) x 1.3078) x min(scale, 1.02)` within `[3.765 scale, 10.765]` (18.765 / 30 while battle rule 71 /
79 is on for either side, `formats/stage-geometry.md` 6 [corrected 2026-11-22: not cabinet zoom bits]; rule 71 also keeps the follow
rates rising as if something moved) and steps toward it by `0.1765` (out) / `0.0625` (in) of the error a frame, at most 0.2 out; the
target height `1.08 + (gap - 3)^2 / 4.5^2 + 0.2 x height spread + max(min(heights) - 2, 0)` eased, plus a lift
`clamp((gap - 4) / 5 x 0.8, 0, 0.8)`; the yaw turns toward the fighters' line seen side on (`atan2(dx, dz) - 1/4`) by at
most a speed that grows by 1/180 turn a frame up to 1/45, `(|diff| - 0.05)^2 x 6` a frame; a fighter's +0x23a2 starts a slow
swing around; the pitch `0.00765 - atan2(0.8 height spread, distance) / turn` (max 0.001) eased, plus the ring-edge levels'
pull-up (DAT_00425d98[side], read only while a stage's collision table is loaded, DAT_00425b59), at least -0.0765; the eye is kept 0.765 above the floor. Ported: `remake/engine/bout_camera.gd`
(`BoutCamera`, `tests/test_bout_camera.gd`), the viewer's `--camera=bout` (the bout's other fighter as P2;
`docs/samples/remake/viewer_0008_stage0102_orbit_vs_bout_camera.png`: the viewer's orbit and the GameCamera).
**Checked against the game** [C capture, 2026-12-22]: `tools/camera_capture.py --only-game --vsync` (`camera_rounds1.json`: the frames
of the attract in which this camera has the weight, one bout's start among them): from each frame's camera object, fighters and
globals the port gives the next frame's object in all 289 pairs within 1e-6 (target, angles, distance, the smoothed values, the
follow rates and points; 286 of them by one update, 3 at the bout's start as below; 2 more pairs left out, the object read in the
middle of its update), and FUN_00133090 gives the captured eye in all 1,204 clean frames.  **A bout's start**: P1's counter stands
at 0 for 25 VSyncs while the fighters are set up, and the camera runs on; on the sixth of them the director has started it anew
(FUN_00227068 -> the init through the vtable +0xd8) and stepped it once; on two frames the fighters are placed after the camera's
step, which saw them where they stood before.  The camera also runs without weight under the
attract's showcase, so `camera_director3.json` / `camera_director4.json` (3.2) hold it in whole fights: 5,115 of 5,115 steps equal, the
fighters' order on the screen taken from the eye the frame before left.  The course +0x44 is the smoothed +0x124 folded into one turn;
the smoothed one counts whole turns on.  [corrected: "between counters 0 and 1 the rates fall ... with a step not found" L: a capture that steps on that
counter leaves these frames out; and "59 of 60 pairs", the last spanning two updates: the test ran three, its two went on from
the state its first try had written];
of the director's other cameras the attract's showcase, follow and record slots, the throw camera with its track player and orbits,
the blend between sub-cameras, the entrances' StareCamera and the cameras of a drawn round, of CONTINUE? and of a challenger's window
are ported and checked step by step (3.2) [C capture, 2026-12-24; corrected: "ported from the code only", "its intro / stare cameras
and its mode switches are not"].

### 3.2 The director's slots: the attract showcase (2026-10-19) [C code; C capture where marked]

**Slots.** The director keeps 8 slots at 0x443a70 (A10): the type of slot k at +4 k, its object at +0x30 + 0x340 k (vtable at
object +0x14), the object pointers at +0x1d70 (FUN_00219eb0). FUN_00219a40 gives a type its vtable (types 1..0x11; 5 =
0x4b38f0 update FUN_0021b138, 6 = 0x4b38d8 FUN_0021c868, 8 = 0x4b38a8 FUN_0021bc68, 12 = 0x4b3830 FUN_0021e230) and sets the
object's active word +0x10 = 1. A slot drives one sub-camera of the views object (the views' vtable +0x2c: root +0xf8 + 4 k).
In a capture of the attract (`camera_director1.json`, 3,000 frames) [C capture]: mode 7 = types (slot 3: 6, slot 7: 5) with
sub-camera 3 weighted 1; mode 10 = slot 5 type 8 with sub-camera 5; mode 4 = slot 3 type 12 (the throw camera FUN_0021e818 /
FUN_0021e370, a flag-driven script) with sub-camera 5; the others hold 0. The sub-cameras are `AttentionCamera`s (vtable
0x4b18b0; init FUN_00134120: rates 1, range 0.5 .. 250, distance 3, +0x1c0 / +0x1c4 = 0.01, +0x148 = 1; mode +100 = 1, so no
eye floor); their update FUN_001344d0 is the base FUN_00132b20, but for the K.O. replay (DAT_00419d48 = 3: FUN_001345e8 turns a view whose
+0x148 is set by its pad block +0x1cc, `06` 2 "The K.O. replay") [C code, 2026-11-23; read as a debug free camera before].
The battle's set-up FUN_0021fc78 also gives view 1 a GameCamera of type 6 (vtable 0x4b36d8, the side variant: the target
three quarters of the way from the side's fighter to the other), the replay's still camera [C capture `replay_live3.json`,
`camera_replay1.json`: `06` 2 "The K.O. replay"].

**Type 6, the showcase** (FUN_0021c868, on sub-camera 3). Object: +0 a frame counter, +0x18 / +0x1c / +0x20 the pitch / yaw
/ distance goals, +0x24 the rate, +0x28 the frame limit, +0x2c the sub-mode, +0x30..+0x38 the smoothed target. A frame (not
while paused): the request DAT_005237b4 (FUN_001a7a20; -1 = none) is the wanted sub-mode; in sub-modes < 5 the counter counts
and past the limit restarts with a random sub-mode (sc3_ai_rand(3), FUN_0021d410); a wanted sub-mode other than the current one
enters it (FUN_0021d148). Sub-modes (A10 jump table 0x4cf400):

| Sub-mode | Entry (FUN_0021d148) | Each frame: the point the target follows |
|---|---|---|
| 0 / 1 / 2 (free) | FUN_0021d068: pitch `0.12 r - 0.0051`, yaw `frac(camera yaw + r)`, distance `5 + 2 r'`, rate 1, limit `90 + rand(160)` (r = FUN_00155298, r' = FUN_00154d30) | the fighters' midpoint / P1 / P2 at height 1.2; rate 0.033 |
| 3 / 4 | close-up: pitch -1/72, distance 2.5, limit 60, target at the fighter's body, height 1.3 | that fighter at 1.3; yaw goal `fold(facing -/+ 2 (60 - counter) / 360)`, distance 2, rate 0.2 |
| 5 | arena sweep: pitch -1/180, yaw `0.2778 - a`, distance 2, target `P1 - (cos a, sin a)` at P1's matrix slot 5 height - 0.05 (a = DAT_00419dd8, the fighters' line) | the target moves by `0.0432 s (cos a, sin a)` along the line, s = the 0.9th power of a sine ramp over 156 frames; the goals drift (yaw -0.00196 w, pitch +0.0000712 w, distance -0.00224 w); height eased toward P2's slot 5 height - 0.1 |
| 6 / 7 / 8 | slow turn: pitch 0.0694, yaw `fold(P2 facing - 1/4)` (6) / `fold(P1 facing + 1/4)` (7, 8), distance 2.5 / 3.5, rate 1 / 0.02 | P2 / P1 at 1.2 (8: at P1's matrix slot 1 height); the yaw goal turns 1/1440 a frame |
| -1 (request) | leaves sub-modes > 4 for a random free one | - |

Then the smoothed target moves 0.06 of the way to the point and becomes the camera's target (vtable +0x8c, FUN_00133a58); the
camera's pitch, yaw and distance move `(goal - value) x rate` (the pitch not upward while the camera's eye is above 3.6 m).
Last (0x21c868 [B03 0x21c380]) it shows or hides both fighters: one whose body point lies within 0.9 m (x / z) of the root's still
eye is hidden through FUN_001e1c28 (`+0x2334 / +0x2338 / +0x233c` = 0), else it is shown; in phase 5 the second fighter is hidden
whatever its place, and a drawn fighter 0x25 (Olcadan) keeps its weapon's word `+0x2338` there [C code; C capture, 2026-12-23:
`camera_director3.json` / `camera_director4.json`, the words of both fighters on all 1,794 + 3,059 steps, 299 + 472 of them hidden; corrected:
"not ported"]. Ported: `CameraDirector._fighters_drawn`. The requests come from the attract director FUN_001a7538 [B03
0x1a7578] (`09` 9.1), keyed on the phase and its frame: phase 1 frame 0 asks 5 (the arena sweep), phase 2 frame 0 -1 (the free
shots), frame 480 6 (P2's slow turn), 720 -1, 900 7 (P1's), phase 5 frame 0 8 [C code; C capture `camera_director2.json`: the
word follows that schedule on all 3,494 attract frames of both bouts].

**Mode 7, the attract's showcase** (FUN_00220778 case 7 [B03 0x220290]) [C code + capture, 2026-11-24]: the attract's bouts
(DAT_00419d1c 1 .. 2) call it at phase 1's frame 0 (instead of mode 3) and again at phase 2's frame 0 (instead of mode 4). It
clears slot 3 (FUN_002199b0), makes sub-camera 3 a fresh AttentionCamera (FUN_00227240 type 1) with +0x148 = 0 (FUN_00134080),
gives it the weight 1 and the others 0 and restarts it (FUN_00226b80: vtable +0xdc, so +0x148 is 1 again; the fader's +0x7c = 1,
the root's +100 = 0), and makes slot 3 the showcase (type 6, +0x10 = 1) initialised by FUN_0021c268: the counter 0, the sub-mode
0, the limit 180, the target (0, 0, 0), the pitch goal `0.12 r - 0.0051`, the yaw goal `camera yaw - 0.1 + 0.2 r` (the fresh
camera's yaw is 0), the distance `4 + 2 r'` and the rate `0.005 + 0.05 r'` (r = FUN_00155298 twice, then r' = FUN_00154d30
twice). The request picks the sub-mode from the first step (phase 1: the sweep; phase 2: the free shot on the midpoint, whose
target glides from the origin at 0.06 a frame). Nothing else calls the director in the attract's fight and round end: phase 3
keeps the showcase (the attract has no K.O. replay), phase 5's frame 0 runs mode 10 (the victory camera on view 5; slot 3 runs
on unweighted). A command 47 still goes through case 5, which writes the mode word 4 (0x12 in game mode 0xb) whether or not
FUN_0021a5f0 arms the throw slot; in the attract it does not (DAT_00419d1c), so slot 3 stays the showcase with the mode word 4
[C capture: phase 2 frame 403 of the first bout]. Ported: `ThrowCamera.showcase_start`, `CameraDirector.showcase_init`, the
requests in `AttractDirector.REQUESTS`, the viewer's `BoutCameras._start_camera`; checked on `camera_director2.json`
and, 2026-12-22, `camera_director3.json` / `camera_director4.json` (`test_camera_director.gd`): the six starts these two hold (phases
1 / 2, three each; each rebuilt from the last clean sample before it) equal the game's slot and camera fields and weights.

**Type 5, the follow slot** (FUN_0021b138, on sub-camera 7): +0x20..+0x28 move 0.2 of the way toward the fighters' midpoint on
each axis lagging by more than 0.05; with +0x18 the camera's pitch is clamped to [0.005, 0.125] and +0x24 to [0.05, 3]; with
+0x1c and both fighters present the distance range becomes `[min(0.5 P1 +0x3b30 + 1.5, distance), max(distance, 7)]`; the
target is set to +0x20..+0x28.

**Type 8, the record camera** (FUN_0021bc68, on sub-camera 5; mode 10, the round's end): object +0x18 a camera record (the
attract's at B03 0x443124: slot 5, rates 0.06 / 0.008 / 0.015 / 0.015, start distance 5, distance goal 1.5, height adds -1 /
-0.05, start yaw offset 0.4722, pitches 0 / 0) [C capture], +0x1c the fighter, +0x20 an id. The first frame (counter 0,
FUN_0021baf8) sets the camera's distance +0x14, the target at the record's matrix slot +0 of the fighter's current array with
the height `max(slot y, slot 1 y) + lift + rec +0x1c` (lift FUN_0021bac0 = `min(opponent scale - own scale - 0.05, 0.2)`), the
yaw `facing + rec +0x24` (negated for side 2), the pitch `max(rec +0x2c, -0.02)`, and marks the slot active. Each frame: the
counter counts (not while paused), the camera gets the eye floor (+100 = 2, +0x68 = 0.55), the target moves `rate +4` of the way
to the slot (its height that sum with +0x20, at most 2, then at least 0.5), the yaw `rate +0xc` toward the facing (limit
`max(2, ...)`, never reached), the pitch `rate +0x10` toward +0x30, at most 1/360 turn a frame, the distance `rate +8` toward
+0x18 (a zero of either sign is added to the facing by side and state; 0.008 / 0.0418 more in one fighter state).
**Mode 10, the victory camera** [C code + capture, 2026-11-23]: phase 5's frame 0 (FUN_001ad970, `06` 2.1) calls
`FUN_00220778(fighter, 10, 0, id, 0)`: `DAT_00445874` = 2, the mode word 10, sub-camera 5 a fresh AttentionCamera
(FUN_00227728) with +0x148 = 0, +0x68 = 0.55 and +100 = 2, then FUN_00227068 gives it the weight 1 and the others 0 and resets
it (vtable +0xdc = FUN_00134120, which sets +0x148 = 1 again and leaves +0x68 / +100), the fader slot's +0x7c = 1, the root's
+100 = 0; slot 5 becomes type 8 (FUN_00219a40: +0x10 = 1) with +0x1c the fighter, +0x20 the id (0: `FUN_0022c728(0x12) + 1`;
above 0x13: 1), +0x18 = the table B03 0x442fb8 [A10 0x4435b8] + 0x34 id (FUN_0021bc40) and +0 = 0.  The table holds 20
records [C data]: all with the slot 5 (record 11: slot 1) and the rates 0.06 / 0.008 / 0.015 / 0.015; (start distance,
goal, height adds, yaw offset, +0x28, start / goal pitch): 0..3 (2, 1.5, -1, -0.1) with the yaw offsets 0.1111 / -0.0278 /
0.0278 / 0.1111, +0x28 0 / 0.1667 / -0.1667 / 0, record 3 the goal pitch -0.0556; 4, 12, 17, 18 (2, 1.8, -1, -0.1, 0.1111);
5 (2.5, 1.5, -0.8, -0, 0.1667, -0.0833); 6 / 7 (5, 1.5, -1, -0.05, 0.1111 / 0.4722, -0.0833); 8 (5, 3, -0.4, -0.2, 0.4722,
-0.0833, start pitch -0.1667); 9 (3, 2, -0.4, -0.2, 0, 0, -0.1111, -0.0194); 10 / 11 (2, 1.5, -1, -0.1, no yaw); 13 (2, 1.1,
-1, -0.2, 0.1111); 14 (2, 1.2, -1, -0.12, 0.1111, 0.0417); 15 (2, 1.2, -1, -0.1, 0.1111); 16 (2, 1.2, -1, -0.1, -0.0028,
0.1806); 19 (2, 1.4, -1, -0.1, -0.2222, -0.0556).  The attract's record above is record 7 (camera_director2: 886 frames of
the slot, its record always the table's at `table + 0x34 x +0x20`).  The remake: `ThrowCamera.victory_start` /
`victory_step` (the table `VICTORY_RECORDS`), `RoundFlow.victory_record_id`, the viewer's phase 5; without a winner phase 5
runs mode 0xb instead (`drift_start`).  **Checked live** (2026-11-23, `test_camera_director.gd` on `camera_director2.json`):
both captured mode-10 starts (list indexes 302 and 2491) and their next two steps equal the game word for word (the start
read lands before the camera task's first step).

**Type 12, the throw camera** (FUN_0021e230) [C code; C capture, 2026-12-24; corrected: "ported from the code only, all [L]"]: scripted
bouts of a player's side (`tools/camera_capture.py capture --pads .. --player`; `--orbits` turns the throws' tracks into orbits)
hold both paths, and `test_camera_director.gd` (`SC3_THROW_CAPTURE`) steps each frame to the next: the slot, the fader, every weight and
the cameras are equal on 898 of 898 steps of `throw_track1.json`, 1,124 of 1,124 of `throw_escape1.json`, 414 of 414 of `throw_orbit2.json`
(one more read torn) and 416 of 416 of `throw_orbit3.json`, with every start; five of the eight orbit presets came up (indexes 2, 3, 4, 6, 7),
the other three are from the table alone [C data].  The fader divides each weight by their sum without a test (FUN_0021a690
[0x21a1a8]): both weights 0 give the EE's largest float, clamped to 1 (the port left them at 0 before).  The director's mode 4
(the bout: FUN_00220778 case 4) arms it idle on slot 3 (+0x10 = 0) with a MotionCamera "ThrowMotion" on sub-camera 2 and the
GameCamera on 0; in the attract captures it returns at once (the slot-8 object +0xa4 = 0), sub-camera 5 keeping the record
camera's last view [C capture]; a 50-minute attract capture filtered for it (`tools/camera_capture.py --throw`,
2026-10-19) had no frame with the slot on: the attract's bouts never throw, so checking the throw camera needs a played
bout [C capture]. A throw's motion script starts it with command 47 [C code] (`formats/motion-commands.md`:
`sc3_camera_director(fighter, 5, frames, flags)` -> FUN_0021aad8: slot 3 active, the fader's +0xa4 = 1, +0x334 the flags,
+0x338 the thrower, DAT_004435a4 = side + 1, the start +0x328 = min(frames, 15); FUN_0021d470 sets DAT_004435ac and picks
the path: flags' low half 0x8001 (0x8003: three times in four) the track, else the orbit). The orbit's start FUN_0021d7d0:
pitch / yaw / distance / target from the GameCamera; flag bit 0 picks one of 8 presets (0x4439d0) among the bits 1..8, else
each empty flag group draws one (pitch speed 0.0001 / 0.001 / 0.00365, yaw speed 0.001 / 0.002 / 0.003765, a 0.0865-turn
offset, a pitch -0.03 / +0.08, the distance unchanged / +2 / 10, its rate 0 / 0.002 / 0.006 / 0.01, a hard cut in / out);
the distance kept in [3.5, 10.765], the pitch in [-0.03865, 0.0765]; the end is the thrower's motion length +0x420 (under 90
frames: no camera). The track's start FUN_0021d530 reads the thrower's camera sets (+0x3ddc = KH11 chunk 2,
`formats/root-a5.md` 4.2): the throw number (the flags' high half) picks a choice row, a random track of it whose record
allows the side the GameCamera keeps the thrower on (else mirrored), and its keys (format 2) play on sub-camera 2 with the
record's fade frames. The slot runs while DAT_004435ac is set and the slot-8 object (type 1, vtable 0x4b39b0, the fader
FUN_0021a690) holds +0xa4. Its +0x318 picks the path:

* 0, the orbit (FUN_0021e818) on sub-camera 3: in phase 1 and outside hit-stop (FUN_001997d8: the pause or either fighter's
  +0x22c5) the flags +0x334 move the pitch +0x2f8 by +0x2d4 (0x80000 down / 0x100000 up), swing the yaw +0x2fc by +0x2d8 a frame
  until 0.0865 turn (0x8000: 1/2 turn) past the base +0x2cc, the way chosen by which fighter the GameCamera keeps left (0x2000 /
  0x4000 inside 0x400, 0x200 / 0x800 always; 0x1000 copies the GameCamera's yaw), and ease the distance +0x300 toward +0x2d0 at
  +0x2dc (unless 0x1000000); the pitch is kept in [+0x2e0, +0x2ec]; the camera gets these and the GameCamera's target. The frame
  +4 counts by DAT_00399570.
* 1, the camera track (FUN_0021e370) on sub-camera +0x20, a MotionCamera (vtable 0x4b3a08, init FUN_0022aa18, update
  FUN_0022abd8): on its first frame FUN_00225fc8 takes the track tables from the fader (+0xa8 format 0, +0xac format 1, keys
  +0xb0) and splits the keys into segments (+0x84 the format; the table's count +4 and sizes +0xc stride 8; each segment's
  frames u16 +4); each frame the format's player (FUN_00225870: 0x18-byte keys, eye +0x20 / target +0x2c in metres;
  FUN_002252d0: 0x20-byte keys in mm, target +0x20 / eye +0x2c, fov +0x38 (radians under 15), roll +0x3c, the table's cuts
  +0x48 / +0x4a; FUN_00225c08: one segment of 0x28-byte keys in mm, its cut list, a mirror and offsets) blends the two keys
  around the frame (a cut or keys more than 1.8 m apart snap to the nearer) into the MotionCamera's +0x1e0 eye / +0x1f0 target /
  +0x210 fov / +0x238 roll, placed at the opponent's position and facing taken on the first frame (+0x50 / +0x44) less its root
  travel since (+0x60 / +0x68); FUN_00224e28 advances the frame once a game frame, holding at the end. The MotionCamera's update
  turns the keys by the facing, mirrors them, keeps the eye above DAT_00419df0 (mode DAT_00419dec), sets the projection
  `320 / tan(fov / 2)` and the angles from eye and target (FUN_00131cc0), then smooths (FUN_00132f88).
* Both share the phases +0x324: at the start frame +0x328 (if the fighter still throws, +0x238c) a cross-fade from the
  GameCamera (FUN_0021a2e8: the fader eases `1 - (cos(n / 2N turns) / 2 + 1/2)` over N frames and shares the rest by the old
  weights; a hard cut with +0x2c0); in phase 1 the GameCamera's fighter order follows the side the camera sees the thrower on
  (FUN_002197d8 -> FUN_00229060 / FUN_00229040 +0x230); 30 frames (the orbit; +0x320 the track) before the end +0x304 the fade
  back (the orbit only when the GameCamera's distance and angles already agree, else a cut at the end with +0x2c4); at the end
  the GameCamera gets weight 1 and FUN_0021e2b0 clears the throw (DAT_004435a4, the fader's +0xa4). A throw lost early fades
  the cameras back by FUN_0021a208's linear tasks (FUN_0021a0d8).

**Mode 3, the "great" cameras** (FUN_00220778 case 3, its variant table 0x4cf5c0; slot type 2, update FUN_0021b388)
[C code; C capture where marked]: the round intro's wide shot [corrected 2026-11-23: earlier "the round end's wide shots"].
Every round's phase 1 in a player's bout (sc3_phase1_round_intro A10 0x1aa8d0 with DAT_00419d1c = 0) starts it at its frame 0,
after the throw camera's end (FUN_0021e2b0) and DAT_00445874 = 1 (the fade tasks end at their targets until a camera track's
fade-out clears it); game mode 0xb runs FUN_00220118 [B03 0x21fc30] before it. The attract's bouts (DAT_00419d1c 1 .. 2) run
mode 7 there instead (above). Phase 1 lasts 0x78 frames, so the hand-back below ends with it; phase 2's frame 0 (A10 0x1aac60)
then sets mode 7 in the attract, FUN_00222330 [B03 0x221e48] in game mode 0xb, else mode 4. Game mode 0xb is never stored in the
arcade (`03` 1: the stores of DAT_00419d1e are 1, 9, 10, 0xd, 0x1b, 0x1a and copies), so both 0xb calls are dead code here
[C code]. Mode 4 makes only the sub-cameras 2 and 3 (each at weight 0) and leaves
sub-camera 0's weight as the fade left it. The fader is reset
(FUN_0021a508); sub-camera 3 becomes a fresh AttentionCamera alone with weight 1 (FUN_00227728 type 1, FUN_00227068) aimed at
the fighters' midpoint from across their line: the line's yaw `a = wrap(-atan2(dz, dx))` (P2 - P1, turns). The variant comes
from the stage (DAT_00419c8c through the table 0x4cf580: stages 5 / 6 / 7 draw `rand(6)`, the others `2 + rand(4)`; a nonzero
director argument keeps 2), and DAT_00419d22 = 1 overrides it with `4 + rand(2)`:

| Variant | Distance | Pitch | Yaw | Target height | Rates +0x34 / +0x38 |
|---|---|---|---|---|---|
| 0 / 1 | 20 | 0.16 | a + 0.38 / a - 0.38 | the fighters' camera points +0x3d74, halved | 0.03 / 0.03 |
| 2 / 3 | 24.8 | 0.04 | a - 0.24 (both: the code adds only for variant 4) | 1.15 | 0.025 / 0.04 |
| 4 / 5 | 22.2 | 0.04 / 0.08 | a | 1.15 | 0.025 / 0.04 |

The slot (goals +0x20 pitch 0.006, +0x24 yaw a, +0x28 roll 0; +0x48 the variant) counts its frames; for 119 frames it eases the
camera's distance toward 5.6 at +0x34, the pitch toward its goal at +0x38 and the yaw (variants 4 / 5: the roll) at +0x38, and
holds both GameCameras snapping (FUN_00229008: +0x230 = -1, +0x228 = 1). At frame 60 the GameCamera restarts (vtable +0xdc,
FUN_00228cf8), keeps P1 left (FUN_00229060) and the fader hands the view back to it over 60 frames (FUN_0021a450: fader mode 3
from sub-camera 3, the eased share `1 - (cos(n / 2N turns) / 2 + 1/2)`); the mode-3 end only frees the GameCamera
(FUN_00228fe8) and leaves the last eased shares (about 0.9993 / 0.0007) as they are. [C capture `intro_standard1.json`:
sub-camera 3 an AttentionCamera (B03 vtable 0x4b12b0) alone from phase 1's frame 0 to 59, then the GameCamera's eased share
frame by frame (0.0007 at frame 60, 0.25 at 79, 0.9993 at 118), held through phase 2's frame -1, and 0.9993 alone after mode 4;
C capture `intro_standard2.json` (2026-11-24, `intro_capture.py` with sub-camera 3's +0x40 .. +0x60 and slot 3): variant 4 on
stage 0x4c's draw, the target (0, 1.15, 0) between the fighters at x = -1.7 / 1.7, distance 22.2 and pitch 0.04 eased once at
phase 1's frame 0 (the slot's count 1: start and first step in the same frame) to 21.785 / 0.03864, then a step a frame up to
count 119 (6.4159 / 0.006264) and held at count 120; the easing is `x += (goal - x) * rate` on the EE's FPU, the difference
and sum as add.s and the product rounded toward zero (round to nearest drifts an ulp from step 10 on).] Ported:
`ThrowCamera.round_intro` / `great_start` / `great_step` (`engine/throw_camera.gd`), the viewer's phase 1 (`BoutCameras._start_camera`),
checked on synthetic worlds, the weights against `intro_standard1.json` / `intro_standard2.json` (121 of 121 frames) and
sub-camera 3's pitch, yaw, roll, target and distance against `intro_standard2.json` bit for bit (121 of 121 frames,
`tests/test_throw_camera.gd` `_round_intro_eye`); the attract's mode 7 at phase 1 / 2 is ported too (above), game mode 0xb's
calls are dead code.

**Mode 2, the round start** (FUN_00220778 case 2; ported from the code only, its arguments from the listing A10 0x2209d8 ..
0x220e14 [L]; C capture `intro_standard1.json`: phase 7's entrances hold sub-camera 3, a StareCamera (B03 vtable 0x4b35e8),
alone at weight 1 for 479 frames; its eye equals the game step by step since, `SC3_SCENES_CAPTURE`): slot 3 is cleared and sub-camera 3 becomes a fresh StareCamera (camera type 4, vtable 0x4b3be8, init
FUN_002283b0) alone with weight 1. The StareCamera's update FUN_002285d0 aims at its fighter's matrix slot +0x1c4 (mode +0x238
= 0) or moves the target against the fighter's root step +0x4390 / +0x4394 (mode 1), counts +0x230 up to +0x234 and then stops
every velocity and acceleration (+0x180 .. +0x1b4), which the base FUN_00132b20 integrates. The director's fourth argument picks
the shot (the fighter's facing f, side s, +0x25b8 = 1 the "alt" case):

| Arg | Setup | Shot |
|---|---|---|
| 0 | FUN_0021f138: slot 3 of the fighter, 240 frames, rates +0x78 / +0x7c 0.6 | wide: yaw f - 3/16 (s = 1: f + 3/16 + 0.0293), pitch -1/16 (s = 1: 0.0305), 3 m, turning 0.000488 a frame (s = 1: -0.000488), zooming in 0.006 a frame; alt: yaw f -/+ 0.0434, pitch -1/18, 10 m, turning 0.0000977 |
| 1 | FUN_0021f340, following the root | close-up: the fighters' midpoint 0.45 m to the side (`(cos y, sin y) x 0.45`, s = 1: -0.45) at the lower body height, yaw y = f -/+ 0.02875, pitch -0.01125, 1.54 m |
| 2 | FUN_0021f340 without a fighter, slot 3 of type 4 | rising: the midpoint, yaw f -/+ 0.04875, 1.44 m, pitching up 0.000244 a frame; slot type 4 (FUN_0021b078) sets the target offset +0xe0 .. +0xe8 to its +0x20 .. +0x28, the height rising from -0.765 by 0.00765 a frame to 2 |

FUN_0021f138 also stores bounds +0x1d0 / +0x1d4 / +0x1e0 / +0x1e4 that no ported update reads. Ported: `ThrowCamera.round_start`
/ `stare_step` / `rise_step` (`engine/throw_camera.gd`), checked on synthetic worlds (`tests/test_throw_camera.gd`).

**Modes 6 / 8 / 0xb and the other track slots** (6, 8 and 0xb equal the game, "Checked against the game" below; the others from the code only [L]): mode 6 (slot type 11, FUN_0021c508 /
init FUN_0021c430) circles a fighter on a fresh AttentionCamera: target at its matrix slot 5 (height at least 0.6, the first
frame slot 1's), 2.5 m, then the yaw turns 1/600 turn a frame, the pitch `0.04 + 0.0001 t - 0.01 sin(t / 256 turns)` (within
+-0.49), the distance `3 + 2 sin(t / 1024 turns)`, the target creeping 0.001 a frame to the head. Mode 8 (slot type 7,
FUN_0021b880 / FUN_0021b600) watches a fighter from a StayCamera (camera type 5, vtable 0x4b3af8: FUN_00228a18 only turns the
camera from its set eye toward its target): the eye starts 10 m out along the fighters' line (DAT_00419dd8, + 1/2 for side 0)
at the head's height + 0.1 (at least 1.5) and 0.7 m to a random side, closing in 0.0327 a frame; the target eases 0.0165 a
frame to the head; a fighter with +0x23a3 hands the watch to its opponent. Mode 0xb (slot type 9, FUN_0021c340 / FUN_0021c1f8)
copies the GameCamera's view and lets its pitch climb 0.0001 a frame (when neither fighter has +0x23a2) while the eye is under
3 m. The track slots 14 (mode 0xe, format 2, once), 17 (mode 0xf, waits for the fader's +0x9c and does not advance itself) and
16 (mode 0x11, keeps its placement) run the same players as types 3 / 13. Their tables: type 17 is the **event camera**: the
motion command 4014 (A10 0x1891f8: FUN_00224a48 + FUN_00224ad8) plays camera n < 16 of the event object DAT_0041a890 +0x34
(the a3 scene's camera chunks 2 .. 17 [L: the table's filler not traced]) as format 1 from +0x88, the event advancing the
frame; this decides the a3 record layout [C code]: target (+0x00), eye (+0x0c) in mm, fov (radians), roll (radians, negated:
turns = -r / 2 pi), and the u16 at +0x48 is the cut count with the cuts after it (`formats/a3-scene-package.md` 5; the port
plays a3/0001 chunk 2 frame by frame, `SC3_A3_DIR`). Type 16 (mode 0x11, FUN_00224b48 / FUN_0021af28) plays the fighter's
first camera-set track (KH11 chunk 2 item 2, format 2) at its place +0x4420 and facing, without cuts. Type 14's loaders
(FUN_00224838 / FUN_00224888 / FUN_00224c68 / FUN_00224cc8) have no call and no pointer anywhere in A10 [C: scanned]: unused
code, so mode 0xe never gets a table in this build. The StayCamera's init
FUN_00228800: P1 at +0x1c4, target (0, 1.5, 0), 10 m, eye (0, 1, -3), +0x148 = 1. Modes 0x12 / 0x13 vary mode 4: both free
the GameCameras and arm the idle throw slot; 0x12 (mode 5 in game mode 0xb) freezes the GameCamera's view into an
AttentionCamera on sub-camera 7 without moving a weight, 0x13 gives sub-camera 5 alone the point (-0.6, 1.2, 0). Ported:
`ThrowCamera.spin_start` / `spin_step`, `watch_start` / `watch_step` / `stay_step`, `drift_start` / `drift_step`,
`track_slot(o, type)`, `setup_event_track`, `setup_fighter_track`, `bout_variant`, `free_screen` / `free_step` (mode 0x10:
the AttentionCamera on sub-camera 5 at (0, 1.5, 0) from 5 m, a MotionCamera on 3, and the FreeCamera, camera type 2 (init
FUN_001349a8, debug control FUN_00134b68 when FUN_001354b8's two flags are set, then FUN_00132f88), alone on 6 through
FUN_00226f70: with the pad's button 0x80 off it orbits (zoom speed from the right stick squared or buttons 0x100 / 0x200,
turns from the left stick or buttons 0x400 / 0x800 / 0x1000 / 0x2000, the target 5 m ahead), with it on it flies at a
speed growing 0.005 a frame to 0.05 (0.25 with button 4)); synthetic tests in `tests/test_throw_camera.gd`.
**Checked against the game** [C capture, 2026-12-24]: `tools/camera_capture.py scenes` drives one Standard run through the
entrances (mode 2, variant 0, P1 then P2, and P1 alone after a continue), a drawn round's phase 5 (mode 0xb), CONTINUE? (mode 6, phase 8)
and a challenger's window (mode 8); `test_camera_director.gd` (`SC3_SCENES_CAPTURE`) steps every frame to the next.  All starts and
steps are equal: mode 2 3 starts and 689 steps, mode 6 1 and 425, mode 8 1 and 314, mode 0xb 1 and 158 (seven steps over torn frames
left out).  The window's start ran between two reads there, so its line and height are taken from the captured slot; `camera_window1.json`
(`scenes --join`, 2026-12-25: the challenge alone, stepped on P1's counter and the camera's own count, each frame read until it is
whole) holds that first frame: the start on the captured line DAT_00419dd8 and head equals the game's, and so do the 56 steps
after it [C capture].  The side alone is always the captured one, since the game draws it by libc's rand [C code].
What the entrance showed: the StareCamera starts from the base's values, not the AttentionCamera's, so its **smoothed distance +0x110
starts at 0** and the first frames ease out from the fighter to the 3 m; the pitch's bounds are +0x1d0 = +0x1d4 and +0x1e0 =
+0x1e4; and it alone keeps the eye 0.3 above the stage's floor (its vtable calls FUN_00133090 with 1 [B03 0x37c680]).  Still from
the code alone: mode 2's variant 1 (needs `+0x23ae`), and variant 2 and the modes 0x10, 0x12 and 0x13, which the arcade never starts.

**The blend** (FUN_00135808) [C code; C capture, 2026-12-24: the roots of the throw captures' frames with two weights equal `CameraBlend.blend`;
corrected: "[L]; no capture weights two sub-cameras at once"]: the root resets its own
camera at +0x120 (FUN_00131f88, rates 0) and adds each weighted sub-camera (FUN_00132770 with its share of the weights so far):
eye, smoothed target, distances, rate and projection by weight; the pitch and then the yaw by quaternion slerp (two separate
slerps toward the sub-camera's pitch alone and yaw alone), the roll linearly; the view offsets +0xd0 / +0xd8 by weight; the
shake +0x300..+0x308 (with +0x310) moves the drawn view only ("The shake" below); the root keeps the projection +0, eye +0x10,
target +0x20, distance +0xf0.

**The view matrix** (FUN_00132138) [C code; C capture, `ending_standard1.json`: 115 rolled frames of the ending's scene, eye and
three axes]: the rotation y x X x Z(roll), z ahead, with pitch and roll each plus its view offset (+0xd0 / +0xd8).  A positive
roll turns the view about its forward axis, so against Godot's +z (`CameraBlend.rolled`) [corrected 2026-12-25: the port rolled the
picture the other way, in the ending, the exhibition and the replay's cameras; the root's own offsets were left out].

**The frame's order** (2026-12-24) [C code, B03 addresses; C capture: the throw captures' roots and slots].  From the battle load on DAT_00398f51
is 0, so FUN_0012ae08 clears DAT_00398f52 and a bout's frame runs its cameras so:
1. priority -10000, FUN_0022aa40: the pointers alone;
2. -9999, FUN_0012ab60 -> FUN_0012a118: the root is blended over the state the frame before left, whose fade tasks have moved the
   weights since its own blend; the fighters and the battle task (10 .. 300) read the eye of this one;
3. 400, the camera task FUN_0012abc8 (made by FUN_0012ac70, DAT_003939fc): FUN_0022aac0 runs the director's slots 0 .. 7, the shake
   FUN_002276e8 and the fader, slot 8; then FUN_0012a310 -> FUN_001355b8 steps every sub-camera in the order of its number, and
   FUN_0012a118 blends again: this view is drawn;
4. the fade tasks (FUN_00219d20 / FUN_00219bf0) after it, then the effects (500 on), the lights and the sound.
The stage's tasks (the loader's children: the node streams, the gimmicks, the effect objects of `stage-geometry.md` 3.1) run in
step 4 too, so they see this frame's cameras; the evaluator's light update comes after them all, at the frame's end (a stage task
that reads a light takes the frame before's: the petals' shadows, C capture `petals_0358.json`).
So a slot reads the GameCamera of the frame before (a drawn round's camera, the throw's way back), and a fade's weight reaches the
picture one frame after it is written.

*Which eye a task reads* [C code]: FUN_00135d60 and FUN_00135ea0 sum the sub-cameras' own eyes by their weights: the moved weights at
once and never the shake; FUN_00136030 / 0x136050 / 0x136070 give the heaviest sub-camera's goals +0x40 / +0x44 / +0x48 (pitch, yaw,
roll).  They serve the glare, the lightning, the fireflies, the wisps, the bats' look, the cannon splashes' target, the walls' debris,
the tear's distance fade (FUN_002a9460), the dome's shell (FUN_002e2708), the positional sounds (FUN_002793a0, FUN_0027a3c8, FUN_0027bea8)
and the petals' reach of 7 m, and with the goals the snow, the rain, the drifting grass and the view gate of the clip players.  The
drawn view (`+0x44c` of the render context, shaken) serves the node streams, the sheets, the vortices, the falling rocks, the fire
arrows, the mice, the flip-books and the petals' spawner and depth.  On the other screens DAT_00398f52 is 1: the slots run
at -10000 and the drawn blend at -9999.  Ported: `BoutCameras.begin` / `step` / `weighted_eye` (`test_viewer.gd` `_camera_order`); before,
the port stepped the GameCamera first and drew a fade's weight a frame early.  Each effect takes the eye or view of the list above
(`CameraBlend.weighted_eye` / `task_view`, `BoutCameras`) [corrected 2026-12-25: the port gave all of them the drawn view].
*A phase's camera and the fighters* (2026-12-25): the phase machine runs at the head of the frame (`FUN_001a73f8`), so in the frame a phase
sets its camera the fighters take their first step of that phase before the camera takes its own [C code; C captures: at every
demonstration's phase frame t the kata, its shake and its camera track are on their step t, `console_enbu_2.json`; in the frame of a phase's time t
the slot of its camera has had t + 1 updates, `camera_director3.json` / `camera_director4.json` in the phases 1, 2 and 5, `camera_scenes1.json` in a drawn
round's phase 5 and in phase 8].  The port runs that head at the
tick's end (`06` 12 "Order in a frame"), with the cut and the draw flags, and stepped the new camera there and then, so it stayed a frame ahead of the
fighters through the phase; now a camera started so stands on its frame 0 for one more tick (`BoutCameras._stands`): the demonstration's,
phase 5's, CONTINUE?'s and the game over's, the stage intro's, the entrances', the round intro's and the
attract's showcase.  The K.O. replay and Night Terror's return place the fighters in the phase itself and the ending steps them at its
frame 1, so theirs were right.  The port's slots count as the game's (`test_stage_clock.gd` `_showcase_clock`, `test_live_bout.gd` `_on_step`,
`test_enbu_demo.gd` `_viewer`); the round intro's weights equal the game's at each phase time of `intro_standard2.json` (121 frames,
`test_stage_clock.gd` `_round_intro_clock`) [C capture].  The entrances' camera counts in the sub-camera itself (`+0x230`): t updates
in the frame of phase 7's time t for the first entrant, t - 240 for the second, on 1,299 of the 1,306 whole frames of
`camera_scenes1.json` / `camera_scenes2.json`, the other seven read before the camera's update [C capture, 2026-12-25; corrected: "those two follow the
code alone"].  **The challenger's window is not such a phase**: the flow opens it before the bout's step, so its camera's count equals the
window's own frame counter DAT_0041a0d8 (A10 0x41a6d8) on all 274 whole frames of `camera_scenes2.json`, from its frame 2 on (its frame 1 fell
between two reads), and on the 58 of `camera_window1.json`, from its frame 1 on; both equal the phase's time since the fight's last frame, there and
on the 315 of `camera_scenes1.json`: the camera's first step is on the fighters' next one [C capture, 2026-12-25; corrected: the port held that camera for a tick too, a frame behind; `BoutCameras._stop_camera`, `test_live_bout.gd` `_window`].
The stage goes with them: its tasks (its lights and its wind record too) start in the battle load's frame of the stage load [C code], which the port runs
at a tick's end as well, so they too start in the next tick, the fighters' step of that frame (`BoutViewer.stage_due` / `stream_due`); before, the
scenery ran a frame ahead of the fighters through the bout: 0074's mover is on the game's update at every phase time of `load_tasks0074.json`,
and was one ahead [C capture], and with the camera alone held the intros of 0040 and 0250, whose tracks turn with the stage, were a frame off
the game's (`track_intro1.json`; `test_stage_clock.gd`).

**The shake** (2026-12-23) [C code, A10 addresses (B03 in brackets); C capture where marked]: one shake for the whole bout.  Its state lies in the views object
(A10 0x445820 [0x445220], `+0x10` = the camera root = the render context + 0x470), a vec4 per word group, x = across the view, y = up, z = along it: the
current amplitudes `+0x70`, the pending ones `+0x80`, on `+0x90`, a counter `+0x98` that nothing reads, the parity `+0x9c` (0, no
writer), three words `+0xa0 / +0xa4 / +0xa8` that would hold the sign on the other parity (no arcade writer, 0 in every capture), the
decays `+0xb0`, fresh `+0xc0`, the steps `+0xc4`, the step last written into the root `+0xc8`.
* **Start**: FUN_00227a68 [0x227580] (across), FUN_00227ae0 [0x2275f8] (up), FUN_00227b58 [0x227670] (along), each `(amplitude,
  decay)`: an amplitude below -1 stores the axis' decay alone; |amplitude| <= 0.007 switches the shake off; one below the axis' current
  |amplitude| is dropped; else pending := 0.75 x amplitude, decay, steps := 0, fresh and on := 1.  Metres; no random draw anywhere.
* **Update**: FUN_00227bd0 [0x2276e8], once a frame before the root's blend.  A fresh start takes all **three** pending amplitudes,
  so a shake on one axis ends the others'.  Then from the third update on, on each odd value of the frame counter
  (A10 0x399b90 [0x399590]) the amplitudes change their sign and shrink by decay^1.2 (60 / 50; decay itself at 50 Hz): each value holds two frames.
  Under 0.0005 on every axis the shake ends.  The amplitudes go to the root's `+0x300 / +0x304 / +0x308`, on to `+0x310`, and `+0x314`
  is 1 on the third update alone.  A quirk: a start on the frame after another shake's first update finds `+0xc8` = `+0xc4` = 1 and
  leaves the root still for one frame.
* **Callers the arcade reaches**: the motion commands 15 / 16 / 17 (argument / 1000, decay argument or 0.5 / 0.65 / 0.5; -1 = the
  decay alone) and 6022 / 6025 (fifth argument / 1000, up), of either fighter's scripts, the K.O. replay's
  included; the round set-up FUN_001b1128 [0x1b1168] starts one of amplitude 0, which ends any.  A later call in a frame wins if it is not
  weaker on its own axis.  **Not reached**: the wall contact of the world step (FUN_001dccb0 [0x1dcc90], 0.2 / decay 0.9) under battle rule 6, the
  earthquake of ARENAMAN (both console-only) and the commands 2008 / 2020 / 2021 of no pack.  The commands 2018 / 2019 shake it up by their
  sixth word / 1000 through FUN_002806c0 (`06` 8.0.2 "The body's impact"; ported 2026-12-24).  The wall hit's own FUN_002806c0 passes the shake 0 and starts none: every start of `shake_wall1.json`, a bout with a slam, is a script's command
  [C capture] (motion 0x246a with 16 at 30, 0x2476 with 6022's 40 and 16 at 10).  A slam shakes the picture through the reaction's scripts: the
  slam's motions 0x2006 (back to the wall: 6022 with 98, then 15 at 100), 0x200e (chest to it: 15 at 50) and 0x200f (16 at 40), and a guard
  driven along a wall calls 17 (0x21c2 / 0x21c1 at 120, 0x21b1 at 90, 0x21c0 at 60 and then 16 at 20 and 30) [C data; C capture, 2026-12-23:
  `shake_slams1.json`, sets 0, 1 and 3; corrected: "none of them captured"].
* **What it moves**: the frame's camera function FUN_0012a118 blends the root twice.  FUN_00135808 with the shake (a level move by across and
  along on the view's yaw, up on world y; eye and target together, so the view does not turn) builds the view matrix that is drawn; FUN_00135bd0
  right after it blends again without, and leaves the root's eye `+0x10`, target `+0x20` and the context's `+0x480` still.  So the
  picture shakes, and what reads the eye (the pads' screen sides, the look, the lights, the hit sparks, the victory camera, the sound's place)
  does not [C code + capture].  Every sub-camera and phase of a bout shakes alike; the select never does.
* Three effect tasks (the spark mesh's init FUN_002a5e10 [0x2a5858], FUN_002b1840 [0x2b1288], FUN_002b1fe8 [0x2b1a30]) call FUN_00135808 for the view's axes and so leave
  the moved eye and target in the root until the next frame's blend (-9999).  The last two are the commands 6004 / 6013, which no arcade script calls;
  the mesh comes from a guard broken by Auto-Break (contact code 3), command 6015 and the weapon effect MESH_FIGHTER.  Of the tasks that run in between
  (500 .. 9999, then the sound engine) the light evaluation reads the eye, the stage's sounds (FUN_0027bea8 [B03]) and the loops' mix (FUN_002793a0 [B03]) the target
  [C code; C capture, 2026-12-23: `eye_mesh1.json`, 39 frames under a shake: the root's eye is the drawn one in exactly the 4 with a guard break, still in
  the other 35].  Ported: `BoutCameras.shake_blend` (`late_eye`, `late_target`), called by `EffectObjects.on_mesh` / `FxShapes.on_mesh` [corrected 2026-12-23: "not ported"].
* The root's `+0x314` sets the sign of the view matrix' word +0xc and with it the instance flag 0x40000000 of what is drawn
  (`formats/stage-geometry.md` 3.2): the shake would kick the bounce records 0xc, of which the DVD has none [C code + data].

Ported: `remake/engine/camera_shake.gd` (`CameraShake`: the state in the bout's memory, `command` from both sides' scripts through
`MotionVM.on_effect`, `stop` in `RoundFlow`'s set-up, `step` from `BoutCameras.step`), the drawn view in `CameraBlend.transform`, the
still eye in `BoutCameras.eye`.  **Checked against the game** [C capture]: `shake_wall1.json` (`tools/motion_capture.py --world --shake`,
scenario `wall_hit`): all 10 starts of its scripts and every one of 1,118 frames' state equal; `camera_shake1.json` (an attract bout), `camera_shake2.json`
(`wall_hit`, `tools/camera_capture.py --pads`) and `camera_shake3.json` (shakes along the view, written into the state by `--start-shakes 2`'s words): all 175 updates equal bit for bit and, within 0.2 mm, in the 95 samples read without a change, the root's eye still (20 of them taken
inside the second blend, the root's own eye not yet written) and the context's drawn eye the port's moved one: this frame's in 61, the one
of the update before in 32 (the context read before its blend), 2 after a skipped frame or on a moving camera not to be told.  Since 2026-12-23 the scripts' own shakes along the view and the slams' too:
`camera_shake4.json` .. `camera_shake6.json` (runs of the scenarios `guard_along`, `slam_front` and `slam_back`) and `camera_shake7.json` /
`camera_shake7b.json` (`auto_break`), every update equal but for five samples whose shake's start fell between two reads, and `shake_slams1.json` (a motion capture of the slams and the guard): 36 of 36 starts and 3,120 of 3,121 frames' state equal, 19 of them read before the frame's update, the last in the middle
of it.  `tests/test_camera_shake.gd` (`SC3_SHAKE_CAPTURE`; `SC3_SHAKE_EYES` the guard breaks of `eye_mesh1.json`, `tools/camera_capture.py eyes`).

Ported: `remake/engine/throw_camera.gd` (`ThrowCamera`: the throw slot, the fader, the fade tasks, the MotionCamera; checked on
synthetic worlds only, `tests/test_throw_camera.gd`), `remake/engine/camera_blend.gd` (`CameraBlend`; the viewer's showcase
camera goes through it), `remake/engine/camera_director.gd` (`CameraDirector`: `showcase`, `set_mode`, `follow`, `record_step`, `camera_step` = the base and
the eye; its draws, `sc3_ai_rand`, the MRG and libc, come from the bout's generator, `GameRng`), the viewer's `--camera=showcase[=N]` (N the
request; `docs/samples/remake/viewer_0008_stage0102_showcase_free.png`, `_showcase_3.png`, `_showcase_7.png`).
**Checked against the game** [C capture]: `tools/camera_capture.py --director` (`camera_director1.json`): from each frame's slot
table, sub-cameras, fighters and globals, the showcase slot then its camera's base give the next frame's slot and camera in
2,823 of 2,848 steps within 1e-4 (all sub-modes 0..8; one step spans two ticks), 7 more are the free mode's random draws; the
other 18 are reads torn across a tick and the director re-creating the slot when the request changes (its target restarts
from 0). The follow slot: 1,840 of 1,848 steps. A second capture with the fighters' side / opponent words
(`camera_director2.json`, 3,500 frames): the showcase 3,183 of 3,224 steps, the follow slot 1,503 of 1,526, the record camera
(slot then camera) 882 of 884.  **Every step equal** (2026-12-22, `--director --settle --delay 0.006`:
the slots, cameras and fighters read twice, a frame kept only when nothing changed between; `camera_director3.json` / `camera_director4.json`,
7,270 clean frames): the showcase 4,853 of 4,853 steps and 13 new shots (their random draws), the follow slot 3,152 of
3,152, the record camera 689 of 689, the screen sides 7,614 of 7,614. The steps off in the older captures were samples read before
their own frame's update: the next pair then holds two updates, the first of them on the first sample's fighters
(`test_camera_director.gd` `STEPS`), and mixed reads. The viewer's `--camera=bout` runs the bout's cameras as mode 4 sets them (`ThrowCamera.setup_bout`, the MotionCamera at
weight 0)
through the blend, the VM's command 47 of either fighter starts the throw camera (P1's task first; P1's alone until 2026-12-23), each fighter's camera sets come from `extras.sc3_kh11.cameras`
and the MotionCamera's eye keeps above the stage floor under it (FUN_0022acb0: FUN_001c28d8 in mode 1, ring-out skipped and water
taken, at least 0, on the stage's collision table, `ThrowCamera.GROUND_MODE`; `stage-geometry.md` 6); the VM ticks the
frame counter DAT_00399590 the track advances by (`docs/samples/remake/viewer_0008_stage0102_throw_camera_0xd1_frames_24_60.png`:
fighter 0008's motion 0xd1 issues (47, 2, -32767): throw 2 picks track 3 or 4 (`Lcam01` / `Lcam02`, 191 frames), faded in from
frame 15 over 15 frames; left the fade, right the track). Every mode of the director is ported (type 14's table is never
loaded in A10). In the port's bouts the attract runs the showcase (mode 7) and phase 5 the victory camera (mode 10, the record
slot); the follow slot (type 5, sub-camera 7) runs only in `test_camera_director.gd`. The camera frame of FUN_00134b68 is
reduced to the view and level-across axes [L]; the round start (mode 2, the StareCamera, slot type 4) and modes 6 / 8 / 0xb
(slot types 11 / 7 / 9, the StayCamera) are ported and checked ("Checked against the game" above); the stage intro (mode 1, type 3) and the panorama (mode 0xd,
type 13) are ported (the a4 camera tracks K + 1 / K + 3 as track format 0, `formats/stage-geometry.md` 7; equal to the files
frame by frame), and so are the "great" cameras of mode 3 (code only; their weights checked on a capture, phase 1 above).
The tracks' transform by the render context's matrix (DAT_00398a08 +0x414; FUN_00225870 for format 0, FUN_002252d0 for format 1) runs where
the file asks for it (`ThrowCamera.scene_inverse`, 2026-12-22; `formats/stage-geometry.md` 7 "The tracks that move with the stage"). Not
ported: the view matrix FUN_00132138.

### 3.3 The screen fades (2026-11-24) [C code; B03 addresses (scene code A10 = B03 - 0x40, data A10 = B03 + 0x600); the dim and its hold compared with a capture 2026-12-25]

Two fades lie over the whole picture; neither belongs to a scene's task.

* **The brightness** (DAT_0041a75c, copied to +0x54 of DAT_00393bb0, the factor of the whole picture). FUN_001a6028(frames)
  takes it from its value (clamped to 0.001 .. 1) down by value / frames a frame, sets DAT_0041a778 = 1 and stops the colour's
  fade (FUN_001a5fc8). FUN_001a60c8 steps it. The scenes call it first in their updates and return while it runs. At or below 0 it
  holds 0 with the colour black and ends at its third call there, so a dim of 30 frames takes 32 calls. `sc3_scene_goto(id, delay)`
  dims through FUN_00199dc0, without a delay not at all, and the next scene waits for the dim's end. FUN_001a5ff0 puts the
  brightness back to 1. [C code; corrected 2026-12-25: "max(delay, 1)", and the port's scenes started 2 frames early]
* **How fast a dim runs** depends on the tasks that wait for it, each of which calls FUN_001a60c8 [C code; C capture 2026-12-25,
  the dims of `legend_player2_full.json`, `_weaken`, `legend_names1.json` / `2`]: the mode select has two of them (FUN_00292db0 and
  FUN_00293da0), so its 30 frames take 16; the results scene has one until its ranking task's files are in (7 or 8 frames), two from
  then on: 20 frames; every other scene 32.  The next battle's dim takes 32, or up to 36 where a frame of the load is late.
* **The dim holds the display** (DAT_00398f5c, the X-Fade's hold too): FUN_001a6028 with more than one frame sets it, FUN_0010ef68
  sends no new picture out while it is set, FUN_001a60c8 clears it at the dim's end over a black quad of the whole screen. So a
  scene that is left keeps its last picture on the display, darkening by 1 / 30 of the start's light a frame, whatever runs behind
  it. [C code; C capture, 2026-12-25, `dim_attract1.json` of `tools/dim_capture.py`: the ends of two attract bouts, scene 8 -> 0xa.
  The brightness stands at 1 for one more frame, then falls 0.9667 .. 0.0333, 0; the hold is 1 all along and clears with the
  dim's flag; the scene word is the next scene's from the first frame, whose task waits for the dim; the fighters' frame counters
  stand still: nothing of the bout runs after its `sc3_scene_goto`. The pictures of the states saved at brightness 0.8 and 0.3333
  are one picture times 0.421 (the brightness words' ratio 0.417), correlation 0.991 and 0.993]
  The sound does not stand still: sc3_main [B03 0x1922e0] calls sc3_sound_frame after every sc3_frame, so the sliders, the
  music's level and the voice queue run on under the held picture. [C code] (Port: `GameFlow._sound_frame` steps the bout's music
  once its scene has ended.)
* **The colour** (FUN_001a5d38(r, g, b, mode, frames)): a quad of the colour +0xb0 .. +0xb8 (r < 0 keeps the colour) whose share
  DAT_0041a74c moves by 1 / frames a frame (frames 0: one frame).
  * Mode 1 fades to the colour: from 0 when a colour is passed (white: DAT_0041a778 = 2), else from where it is.
  * Mode 2 fades from it, from 1. Without a colour, mode 2 does nothing over a clear picture (+0xe0 = 0 and +0x54 = 1).

  FUN_001a5ec0 runs from the scene manager FUN_00192768 every frame, before the scenes' tasks:
  * it copies the share to +0xe0, which the renderer draws, so the picture is one frame behind;
  * it adds the rate on the EE's add.s, toward zero: from 1 over 30 frames the share reaches 0 at the 30th step, over 60 frames at
    the 61st (3e-7 is left at the 60th);
  * mode 2 puts the brightness back to 1 every frame;
  * past either end it holds 2 more frames, then ends; a fade to the colour also sets DAT_0041a73c.

  FUN_001a5fc8 stops the fade, FUN_001a5d20 clears it. [C]

The calls (B03):

| Where | Call | When |
|---|---|---|
| setup `sc3_scene02_update_setup` 0x19b278 | FUN_001a5ff0, +0x54 = 0, then (0, 0, 0, 2, 0x3c) twice | its state 0 |
| NAMCO 0x19b720, produced-by 0x19b918, Project Soul 0x19c940, ADX 0x19cad0 | (0, 0, 0, 2, 0x3c) | frame 0. NAMCO with its +0x74 set: white (1, 1, 1, 2, 0xb4), not decoded, after a 5-frame wait |
| title 0x19bb28 | (-1, -1, -1, 2, 0x3c) | the frame its stage 50 is in (`03` 2.4 "The logos and the title") [corrected 2026-11-24: earlier "its start"] |
| password / GAME OVER 0x19c158 | (0, 0, 0, 2, 0x1e) | frame 0 |
| ranking FUN_00285be8 | (0, 0, 0, 2, 0x1e) | when +0x74 is 0 |
| mode select FUN_00292fa8 | (-1, -1, -1, 2, 0x1e) | its start |
| character select `sc3_charselect_main` 0x261900 | (-1, 1, 1, 2, 0x1e) | its start (the colour kept) |
| battle load FUN_001a7e70 (profile 2) | FUN_001a7d08 [A10 0x1a7cc8] with the jingle | the first frame while the fighters are hidden, else the counter's frame 0 (once, DAT_005231b8): if the brightness is <= 0, (0, 0, 0, 2, 0x1e), and FUN_001a5ff0 when FUN_001ead08 (DAT_00429ff8 above 0: a load with a boss, id 0x13 / 0x26 / 0x27, FUN_0022c100, or of the modes 10 / 0x10 / 0x13). The load waits on FUN_001a60c8 before its counter runs |
| battle load FUN_001a7e70 (profile 2) | (-1, -1, -1, 2, 0x3c) | the counter's frame 0: before FUN_001a7d08 when still pending, and again in the VS set-up after the director's mode 4. An ordinary bout's brightness is still 0 there, so this one starts the fade over: **60 frames**, the brightness back with its first step; with FUN_001ead08 it does nothing (+0xe0 is still 0, the brightness 1) and the 30 frames run [C code; C capture `reload_standard1.json`; corrected 2026-12-25: 30 frames for every bout, the port took FUN_001ead08 as true] |
| next battle FUN_001acce8 | FUN_001a6028(0x1e) | a won Standard battle, a resumed game |
| phase 0xa, the reload FUN_001a9410 | (-1, -1, -1, 2, 0x1e) | only when FUN_001a9210 finds files to load, a fighter of the id 0x18 or 0x25 (Olcadan's new pick, "Phase 0xa" below): at its end while the share is above 0. A load with the share at 0 runs the curtain FUN_001f1b20 instead |
| phase 9 FUN_001ae680 | (0, 0, 0, 1, 0x1e) | its frame 0, then `sc3_scene_goto(0x10, 0x1e)` |
| staff roll 0x1ffd18 | (-1, -1, -1, 2, 0x3c) | its start |
| staff roll FUN_00200338 | (0, 0, 0, 1, DAT_00398f5f = 60) | Start; also its end in mode 0 (the console) |
| results 0x30a3f8 | (0, 0, 0, 2, DAT_00398f5f >> 1) | its start |
| ARENASEL (class 0x4bc590, step 0x306cc8; no caller in B03) | (0, 0, 0, 2, 0x1e), then FUN_001a5ec0 once more itself | its state 2 (the set-up); its pick runs the curtain FUN_001f1b20. Dead code: its creator FUN_00307d08 and its poller FUN_00307d80 (which starts scene 8) have no reference (no call, no pointer); the arcade's Legend run is scene 8's (`03` 2.4.1 "The Legend run") [C code, corrected 2026-11-24: earlier "the Legend course screen"] |
| FUN_001ab3d0 (a demonstration phase, 0x78 frames before its end) | (0, 0, 0, 1, 0x78) on a button, else white | [L] |
| sc3_cmd_exec | (c, c, c, 2, n) and (0 / 1, .., 1, n) | the event commands |

The scene changes' delays: the setup goes to 0x1d with 0x1e, NAMCO (past frame 0xef) to 0x1d with 0x1e, ADX (past frame 0xb4) to
0x24 with 0x3c, Project Soul (at frame 0xb4) to 6 with 0x1e, produced-by to 0x24 with 0x1e, and the ranking screen (past its time)
to 0xd with 0x1e (and FUN_00199dc0(0x1e) again). [C]

Ported: `remake/engine/screen_fade.gd` (`ScreenFade`, the four functions and FUN_001a5d20 / FUN_001a5fc8 / FUN_001a5ff0) as
`GameFlow.screen`:
* `goto` dims over its delay (every brightness and the hold equal to the capture, `tests/test_screen_fade.gd` with
  `SC3_DIM_CAPTURE`; the Legend run's dims by the scene they lead to with `SC3_LEGEND_SCREENS_CAPTURE`), as fast as the scene's
  tasks step it (`GameFlow._dim_steps`);
* the hold (`ScreenFade.hold`, 2026-12-25): `game/arcade.gd` keeps the last picture drawn over the scenes, texts, curtain and
  cross-fade from the dim's start to its end and darkens it alone (`Arcade._hold`), and a bout's viewer runs no tick more once
  its scene is left (`RoundFlow.left`) [corrected: the port drew the next load's VS picture under the next battle's dim, and the
  fighters went on under a scene's];
* the port's next scene starts with the dim's end, its black frames included (`ScreenFade.DIM_TAIL`; the old scene stands still
  meanwhile, `GameFlow.goto`);
* every scene's fade in runs at its frame 0 (`GameFlow._fade_in`, the table above);
* scene 8 stays dark until its battle load fades in: `BattleLoad` on `RoundFlow.screen` (`ScreenFade.load_in` / `vs_in`: 60 frames,
  30 with a boss; `tests/test_battle_load.gd` with `SC3_RELOAD_CAPTURE`), whose counter waits for the dim;
* the next battle's dim (`GameFlow._next_battle_music`, between the Legend battles too: `legend_next`); the Legend battle load
  opens the curtain itself, once the dim is over;
* phase 9 and the staff roll's Start fade out;
* `game/arcade.gd` draws the colour at the share and the black of 1 - brightness over everything, the black on top (the
  brightness scales the colour quad too [L]). `tests/test_screen_fade.gd`, `tests/test_game_flow.gd` and
  `tests/test_battle_load.gd`;
* the frame a bout's viewer leaves is covered at its end (`Arcade._viewer_left`, 2026-12-11): the viewer leaves the tree from its
  own frame (`BoutViewer._flow_return`, after the arcade's, whose covers then still had the bout on screen), so that frame drew
  no scene and no cover, the engine's grey clear colour, at every bout's end (the attract's, the demonstrations', a won Standard
  battle's between YOU WIN and the next VS screen; seen on the window's frames through a magenta clear colour).  It now holds the
  bout's last picture (the result's image, or the one `Arcade._change` takes of a bout still on the screen, as the game's display keeps the bout's last frame), the dark background where
  none was taken (a headless run) [C port; `tests/test_arcade_frame.gd`];
* between a won Standard battle and the next (FUN_001acca8 [B03 0x1acce8]: the dim, then the reload in scene 8): the bout's last
  frame, held and dimmed to black over 30 frames while the dim holds the counter at -1 (what the next load draws meanwhile, its
  VS picture and texts, stays unseen), then counter 0's set-up with the fighters and the fade in from black [C code: the same
  FUN_001a6028; C capture 2026-12-25: the brightness and the hold of the dims between eight Legend battles].

The port's fighters are ready at the load's frame 0, where the game's counter starts 20 / 31 frames in. So a load whose fighters
are hidden takes FUN_001a7d08's fade and the set-up's in one frame, and the 60-frame restart from the colour does not come [L].

Not ported:
* FUN_001ab3d0 kind 0's button skip and fade-out (no kind 0 caller; its white fade at the length - 120 and the a3 scenes'
  fades, command 4006, are ported: `engine/enbu_demo.gd`, `engine/ending_scene.gd`);
* NAMCO's white fade;
* the GS frame copy of the white fade (FUN_001a6840 / FUN_001a6870 / FUN_001a68a8, DAT_0041a774, DAT_00523140 ..);

**The picture cross-fade X-Fade** (2026-11-24) [C code, FUN_0014e368, the same address in A10 and B03; C capture
`xfade_attract1.json` .. `xfade_attract3.json` (`tools/xfade_capture.py`: the task list, the renderer's copy word and the picture's reads,
frame by frame); corrected: earlier "its code is not found [H: the CROSSFADE pool ...]" and "not ported"]. The picture shown last is copied
once and the copy is drawn over the next frames with an alpha falling from 1 to 0 (`engine/cross_fade.gd` `CrossFade`; the copy and the
sprites are the host's, `viewer/cross_fade_view.gd` `CrossFadeView`).
* **Start**: FUN_0014e368(frames, DAT_0041ac54, the CROSSFADE pool) acts only while a cross-fade runs (DAT_0039b8d0) or the renderer's copy
  word (+0xef of DAT_00393bb4) is 0 (idle) or 0xff (done); it creates the task "X-Fade" (priority 20000, after the battle task, so a
  cross-fade started by a phase change inits in the same frame) with its frames at +200 (30; the battle load's end 60).
* **Init** FUN_0014e208: the busy flag DAT_0039b8d0 and the display hold DAT_00398f5c (FUN_0010ef68 keeps the last picture up and
  sc3_frame skips its clear), the renderer's +0xe8 and the frame pacing DAT_00398f57 saved; the same pass's first update FUN_0014e1c0 asks
  for the copy (+0xef = 5) and turns the pacing off; the end of sc3_frame (FUN_0012f0d0) stores the frame buffer (+8 of the renderer,
  640 x 448 PSMCT24) into the pool and sets +0xef = 0xff.
* **The frames**: FUN_0014e030 sees the copy: the hold off, a sprite of the copy on the task (FUN_001293c8(task, 0x44, ..): 640 x 448 at
  (0, 0), depth 0.0811, after the 2D texts' order entries), alpha 1, elapsed 1; FUN_0014df88 each frame after: elapsed += DAT_00398f70 (1 with
  the pacing off), alpha = 1 - elapsed / frames while elapsed <= frames, then the task ends (+0x25). Its end FUN_0014e260 restores +0xe8 and
  the pacing and clears the busy flag. FUN_0014e2b8 (an external alpha) has no caller in the arcade's flow [L].
* **What the copy holds**: the picture last shown, its 2D texts included: the battle load's VS picture, the fighters and its texts (docs/03
  2.4.1 "The VS texts") at a bout's start; the fight with DEMONSTRATION and CREDIT(S) at phase 5. At an attract bout's cut from its intro to
  the fight it holds the intro's 3D and the black bands without the 2D lines of the credit overlay (DEMONSTRATION, CREDIT(S)): in every captured
  phase-2 copy (`xfade_pictures3` / `xfade_pictures4`: six of six, kinds 1 and 2; the first capture's one was a torn read), while the copies of
  phase 1 (the load's end), 4 and 5 hold them [C capture].  The overlay's gate `DAT_00421a90` [B03] is off in the intro's last 5 frames (`03` 2.4
  "The gate"), so the picture last shown has no lines [C code + capture `credit_gate1.json`, 2026-12-25; corrected: "the mechanism ... H", and the
  port, which blanked the bands' rectangles in that copy: `CrossFade.bands_only`, gone].
* **The callers** [C code]: sc3_battle_set_phase (`RoundFlow.set_phase`: phase 1 without the curtain, phase 2 of an attract bout, 4, 5, 8, 0x13,
  0x1d, 0x1f), each entrance (`RoundFlow.entrances`), Night Terror's return (`RoundFlow.ring_return`), the battle load's end (`BattleLoad`,
  60 frames; an attract bout's load end starts it in the same frame as phase 1's 30-frame one, in either order), the continue and the
  Standard ending (`RoundFlow.next_round`, phase 0x19's start), FUN_00225388 [A10 FUN_00225870] at a format-0 camera track's cut after a type-2 record in the
  views' mode 7 (`ThrowCamera._play_keys`); FUN_00309f10's 10 frames (a console screen's task) and the scene event 4039 (a3 scenes the arcade
  does not play) never run.
* **The port**: a bout in the arcade steps the flow's `GameFlow.xfade` (`RoundFlow.use_xfade`), `game/arcade.gd` draws it over the curtain and
  under the colour fades (the viewer outside the arcade over its HUD layer, `XFADE_LAYER`). `tests/test_cross_fade.gd`: the task's frames,
  the phases' callers, the entrance, the ring return, the load end's 60 / 30 pair, the track cut, the flow's three starts and, with
  `SC3_XFADE_CAPTURE`, the capture's alphas and copy frames.
* The copy at the load's end holds the fighters (2026-11-24): the task's state-2 count 2 lifts them to y 20 and the game's render shows the
  lift a frame after its word, so the picture last shown at the next frame's copy still has them (`work/captures/vs_shots1`), while the
  port renders the lift in the same frame; `CrossFade.older` (set when the task reaches state 2, cleared by the copy) makes the host take the
  render before the last (`CrossFadeView.pick`, two renders kept while it is set) [C capture for the picture; L for the one-frame lag
  of the draw behind the word].  The capture test (`SC3_XFADE_CAPTURE`: `xfade_attract1` .. `4`, 6 + 4 + 4 + 14 fades) reads a fade's lag
  from its first fade poll's elapsed frames (a phase 5 copy that took two vsyncs leaves torn polls).
* **Status of the open parts** (2026-11-24): (1) *Why the attract intro's copy lacks the 2D lines*:
  closed 2026-12-25 (above): a copy asked for by hand (`tools/xfade_capture.py probe`: one data byte, +0xef = 5, at chosen frames, `work/captures/xfade_probe1` .. `3`)
  holds the lines (INSERT COIN / DEMONSTRATION and CREDIT(S) 0) in the middle of an intro (phase 1 frames 31 .. 147) and of the fight (phase 5), and none
  at phase 1's frame 152 [C live]: the overlay's gate goes off at frame 150 [corrected: "the condition that hides them ... is not found [H: ... flag
  `DAT_00422090`]", which is that gate's A10 address; "whether the displayed frames lose them too ... is open": they do].  FUN_0012f0d0 copies from the renderer's buffer `+8` for the copy mode 5 (`+4` for mode 1, `+0xc` for modes 2 / 3 with `DAT_00398fab`) [C code]. (2) *The one-frame
  draw lag [L]*: the picture of the load's end copy shows the fighters' lift a frame after the count's word in the captures (`vs_shots1`); the port
  keeps the render before the last for that copy alone (`CrossFade.older`); the code's reading, that a copy holds the buffer displayed before the frame
  in progress, is consistent with it but its cause (the GS draws a frame's packets while the next frame runs) is not traced to the packet kick.  (3) *The
  faint picture in an attract intro's bands* (`credit_shots3/demo_intro`, 60 vsyncs into phase 1) is the battle load's 60-frame X-Fade, not the stage glow [C
  picture, 2026-11-28; corrected: "the glow stages' feedback ghost: the glow copies the scene buffer, whose band area still holds the frame before's 2D lines,
  mirrored and blurred"]: the load's end starts it with phase 1's 30-frame one (`CrossFade.LOAD_FRAMES`); the 30-frame one's end clears the busy flag while the
  other runs on (which is why `tools/xfade_capture.py`, which drops the tasks once the flag is clear, lists none after phase 1's frame 31), and its copy, the VS
  screen with its title DEMONSTRATION at y 30, the VS logo, both fighters and their gold names, shows at 1 - n / 60 up to frame 60, over the bands like everything
  else.  A save state 61 frames into an attract intro on 0014 (its picture, `tools/glow_capture.py` `picture`, is the frame before the state's): its top band
  (rows 2 .. 59, scene black) equals the load state's VS picture at the GS alpha 2 (`(Cs x 2) >> 7`, 128 / 60 = 2.13) through the picture's rule (`glow_capture
  .to_picture`) on 97.8 % of the pixels (alpha 0: 93.7 %, 1: 94.3 %, 3: 93.1 %; [L] the rest: the copy is the load's last frame in 24 bits, the fit took the 16-bit picture of a state
  67 frames earlier); 140 frames in the band is black.
  The ghost is not mirrored (the title is the VS screen's, larger than the bottom line's DEMONSTRATION) [L: on every stage, the X-Fade owing nothing to the
  stage; only 0014 was read].  Ported as it is: the port's 60-frame task runs on after the 30-frame one (`tests/test_cross_fade.gd` `_tail`:
  alpha 1 / 60 at frame 59) and `CrossFadeView` draws over the HUD's bands (`BoutViewer.XFADE_LAYER`).  **The sprite's alpha** [C code, B03, 2026-11-28]:
  the task's +0x9c is the A of its inline sprite record (+0x70, RGBA at +0x20 .. +0x2c), and the generic sprite routine FUN_00110128 (the draw table
  0x392028's entry 2, the task's +0xc) packs a record's RGBA as `VFTOI0(min(max(c x vf27.y, 0), 255))` (0x110350 vmuly, 0x1103bc vftoi0): vf27 is the
  render context's +0x380 (FUN_0010fc48), whose y (+0x384) FUN_00129f00 / FUN_0012a438 set to `clamp(+0x410 x 128, 0, 128)`, the context's brightness
  times 128; so a sprite's A is its alpha x 128 truncated (frame 59 of 60: 2.13 -> 2, the fit above) and its RGB 1.0 -> 128 (MODULATE unchanged).  The
  port draws `CrossFade.gs_alpha` (corrected 2026-11-28: the float alpha).  The brightness is 1 [C state: the context (pointer B03 0x398408 = 0x393bd0)
  holds +0x410 = 1.0 and +0x380 = (617.68, 128, 1.1, 1.02667) in the 0014 intro state 61 frames in (`glow_0014a.p2s`), the title's pairs and the strong
  hits' states; its other writers are FUN_001447e8 (the largest fade factor `+0xcc` of a channel mask, which only the select moves below 1: `formats/root-a4.md`
  4.1 "The brightness word"; corrected 2026-12-24: "the effect dimming's mask factor .. only in a bout's fight") and 1029's FUN_00213b90 [B03 FUN_002136a8];
  never under an X-Fade [C capture, B03 PINE, 2026-11-28: `xfade_capture.py` reads +0x410 and +0x380 .. +0x38c on every poll
  (`bright`, `scale`) and counts the live X-Fade tasks where the brightness is not 1 (`xfades`); `xfade_attract5.json`, an attract
  run of 27498 polled vsyncs, four bouts and 17 fades: +0x410 = 1.0 and +0x384 = 128 on every vsync after the boot's first 230
  (0 before the context is set up), fights included, so on every fade's frame; `test_cross_fade.gd` `_brightness`]].  None of
  the three changes a compared value.

**The curtain** (2026-11-24) [C code; B03 addresses; its steps in phase 0xa equal to the capture `reload_standard1.json`, below]. Class 0x4b2ff0: FUN_001f1b20(colour, &word)
creates it (a live one, DAT_0042b108, ends first), init FUN_001f10d0, the steps FUN_001f1230 (closing) and FUN_001f1410 (waiting,
opening), the draw FUN_001f1678. The callers pass the runtime colour table 0x3934e0 (entry 0: black) and the word DAT_0041a760,
which they set to 0 first.
* **Init**: the global bank's sub-bank 0 entry 0xd (FUN_0027c8c8(0, 0xd), 5.3; corrected 2026-12-11: earlier "the narrator's
  line"); three random phase steps for the edge (+0x114 in 0.001 .. 0.021,
  +0x118 in 0.003 .. 0.143, +0x11c in 0.1 .. 0.2 turns a row); the speeds 30 (+0x120) and 40 (+0x124).
* **Closing**: 20 bands, band i moves by 30 + 40 sin(0.025 i turns) (MT x 0.75 + 0.25) a frame (band 0 exactly 30). Once the
  lowest is past 840 (640 + the edge's 200) the positions go back to 0 and the curtain is closed: it writes the word -1, unless it
  was stopped or the word changed since the start. The word -999 (FUN_001f1be8) or the scenes 5 / 0x37 / 6 end it at once.
* **Waiting** (closed): it counts the frames (+0x138) until the word is n > 0 (a hold of n frames) or FUN_001f1bf8 stopped it (no
  hold). The opening says line 0xd again after more than 18 frames, then moves the bands from the phase 0.5 + 0.025 i with
  sin + 1, so faster; once all are past 840 it ends and writes -2, unless it was stopped.
* **Draw**: band i covers the rows int(448 i / 20) .. int(448 (i + 1) / 20) of the 640 x 448 frame, a rectangle from -200 to
  -200 + its position (closing) or from its position to 840 (opening), plus one line per row but the band's last, from the
  rectangle's end outward by ((sin a + sin b / 2 + sin c / 2) / 4 + 1/2) x 200, colour to clear. The three phases start each
  frame at the steps mod 1 and add the steps on every row, so the edge stands still. Each band also draws its rectangle in draw
  context 2 (the GS frame copy's target [L]). NOW LOADING (FUN_00192280(608, 400, 0)) shows while it waits past 30 frames with
  the copy word DAT_0041a774 armed, else past 180.
* FUN_001f1028 answers 0 none, 1 closing, 2 closed, 3 holding, 4 opening.

The callers: the select's exit FUN_00264ac8 (all modes, the Legend mode's too), from the frame after the last choice on: its state 0
stops the music and asks for the select's picture; state 1, a frame later [C capture: `sound_state1.json` has the slider's step word written 30
frames before scene 8, the choice being 32 before it], takes slider 4 to 0 in 20 frames and starts a sprite of that
picture and the curtain; state 2 waits until it is closed, then starts the battle at once
(`sc3_scene_start(8, 0)`: no dim) (`GameFlow._select_out`; the port began all of it in the choice's own frame until 2026-12-25, and the Legend's select, which starts its run itself, left a frame before the others); the battle load (FUN_001a7e70 before FUN_001a7d08) stops it, so it opens over the VS picture.
ARENASEL's pick FUN_00306cc8 would start it (its state 3 waiting for the word -1, its set-up stopping it), but that class has no
caller in B03 (above); the Legend run's battles take the select's curtain and the battle load's, as the Standard mode's do.
Phase 0xa's reload starts it when the colour's share is 0, with the word -1 when nothing loads ("Phase 0xa" below).

The select's picture under the curtain is a still one [C code]: state 0 sets the display's hold (`DAT_00398f5c`) and asks for the copy of the
picture last shown (`+0xef` = 5, as the X-Fade does), state 1 ends the select's tasks (`FUN_00129118`), hides both previews (`FUN_001e1c20`: their draw words; the fighters go on unseen), lets
the hold go and draws the copy 640 x 448 (`FUN_00268c38`), over which the bands close.  In the remake the select stands still from the frame
after the last choice (`select.gd` `_left`: no step, no input, the 3D half too), which shows the same; until 2026-12-25 its previews, windows
and cursors went on under the closing curtain (`tests/test_select.gd` `_exit_stands`).  Nothing audible is lost with the hidden fighters'
steps: each of the 27 confirm clips asks for its one voice line on its frame 45 or 47 (none for id 48), and the exit starts no sooner than 121
frames after both fighters stand; the stage's loops fade by the bus, which the voices follow by themselves.  A press that takes the stage is
handed over in the select's step of its frame, so that this exit starts a frame after the choice too (it began in the choice's own).

Ported: `remake/engine/curtain.gd` (`Curtain`), `GameFlow.curtain` stepped after the scene's update (the select's exit
`_select_out` / `select_closed`, the Legend battle load `legend_intro`),
`ScreenFade.stop_curtain` from the battle load, `game/curtain_view.gd` draws it in the arcade's layer under the fades; in a
window wider than 4:3 (the remake's own) each row beside the frame takes the cover of the frame's column on its side, so the
closed curtain hides the whole picture (`CurtainView.quads`; a port fix of 2026-12-17: it covered the 4:3 frame alone, and the
select's 3D showed beside it at the select's exit).
`tests/test_curtain.gd`, `tests/test_game_flow.gd` (`_select_curtain`), `tests/test_battle_load.gd`, `tests/test_legend_flow.gd`.
The port's select sees the curtain closed the frame after it closes, since the scene's update runs before the tasks (the
game's task order is not read) [L]. Not ported: the context-2 rectangles, the select's last-frame sprite and FUN_001f1080's end
(after 13 frames of DAT_00419728 in 1 .. 2).

**Phase 0xa** (2026-12-23) [C code FUN_001a9410 [B03]; C capture `work/captures/reload_standard1.json` (`tools/reload_capture.py`: a
Standard run played as Olcadan, three reloads, the battle's words, the curtain and both fighters' file words frame by frame)].
Between two rounds the phase loads new files for a fighter that needs them (FUN_001e88c0: in the arcade Olcadan alone, who plays
another random fighter every round, `04` 2.2.1 "Olcadan's reload"); its times are the phase's (DAT_0041972c), its step DAT_00422d6c:
* **0**: step 0, the word DAT_0041a760 = 0 and the curtain starts closing, NOW LOADING armed (FUN_001a6860). Without a fighter to
  load for the word is -1 and phase 1's frame 0 follows in the same frame; with a colour over the picture (share above 0) no curtain;
* **1 .. 28**: the curtain closes over the running world (DAT_00419710 = 1);
* the frame it is closed (the word -1), or the colour full: the world stops, both fighters' motion channels, effects and voices end,
  both are reset (FUN_001d68f0) and the time jumps to **9998**;
* **9999**: the picks and the files' requests, both rounds' results cleared, the reloaded side's `+0x26d8` / `+0x3de4` (its command
  file) 0. In the capture the weapon is in (`+0x5354` = 5) at 10011 and the pack (`+0x5360` = 5) at 10022: the disc's times;
* once both fighters are ready: step 2, the word 1 (or the fade in from the colour), the world runs and phase 1's frame 0 follows
  the frame after; the curtain opens over the round's intro and is gone at its frame 30 (the word -2). That frame 0 asks for the
  command file of a side without one (`07` 1.6), in at phase 1's frame 6 (5 in the third reload: the disc's time).

The callers' other next phase is 7 (the continue: `03` 2.4.1). The function also has branches for the next phases 0x13 and 0x14, which
nothing reaches [C code + image scan, B03, 2026-12-23]: no call of sc3_battle_set_phase asks phase 0xa for 0x13 (the one user of phase 0x13,
FUN_001ad488, sets it directly), and the one call with 0x14 (FUN_001ab3d0's end, the demonstration's next costume) stands behind the byte
0x41a1ce = 1, whose only store in the executable is the 0 of sc3_match_state_reset, and behind a battle kind other than 5, the only kind that
starts phase 0x14 (`03` 2.3).
Ported: `RoundFlow.reload` on the capture's times (`_loader`), `Roster.load_picks`, `viewer.gd` `_reload` (the side's model, weapon,
pack, shadows, glow marks, camera tracks, sounds and voices anew, the curtain drawn over the bout outside the arcade too);
`tests/test_round_reload.gd` steps the three captured reloads word by word (`SC3_RELOAD_CAPTURE`) and plays two in the viewer, one of them with the computer
as Olcadan.
Its two exceptions to equality: polls that ran into the next frame, and the third reload's command file, a frame earlier than the
port's 6.
The shadow task restarts twice in a reload [C code FUN_001fcac0 / sc3_shadowrs_task_create -> FUN_001fca48 [B03]]: as the curtain has
closed (B03 0x1a9548) and once each reloaded side's files are in (the fighter loader's state 3, 0x1e2e4c). Its step ends every volume
(DAT_0042b242 = -1), waits until none is left (DAT_0042b240) and builds both sides' again (FUN_001fc9a0(0) / (1)), so the side that
keeps its fighter gets new volumes and new ChkLand floors too. A round without a reload builds nothing. Ported: `RoundFlow.on_shadows`,
the viewer's `shadow_built`; `test_round_reload.gd` `_shadows`.

### 3.4 Effect lights and light dimming (phase 6.11) [C code; B03 addresses; ported, `remake/engine/effect_lights.gd` (6.13b)]

The hit effects, the specials and several script commands change the picture through the stage's light list
(`PTR_DAT_0039b570`, `engine/stage_lights.gd`), not through a VU1 effect object or a screen tint:

* **Effect lights** FUN_00204860 [A10 0x204d48]: a dynamic light with a life, linked into the list by FUN_00144c98, on the
  fighters' channels (kind 5: every channel, ambient).  Its flags byte +0x48 = 1 keeps the dimming's factor off it, and it
  takes the fighters' shadow (weight +0x3c) only while the stage is dimmed below 0.8.
* **Light dimming** (commands 1007..1009 / 1019, hit codes 6 / 7, FUN_0020fff8): each side holds a value that ramps; every
  drawn frame the smaller one sets the list's channel factors `+0x8c + 4 ch` (the stage v, the fighters sin(v / 4 turn)).
  The evaluator and the draw methods already read these factors (`root-a4.md`, the light list).

* **The hit effects' own objects** (`remake/engine/effect_objects.gd`, 6.13c): the strong hit's shock wave is six
  textured GS triangle fans (draw type 9, FUN_00113388: 10 vertices each in the piece's own matrix, Gouraud alpha, ALPHA
  0x48 additive) that grow and fade over 10 frames; code 3's spark mesh is 15 world billboards (draw type 5) that fall
  and bounce.  Neither goes through VU1's model programs; the port draws the fans as one additive `ArrayMesh` per sprite
  and the mesh through `StageFx.billboards` [C code; the pieces' update, the effect lights and the dimming equal the
  attract's captures `effect_attract1/2.json` bit for bit, `formats/motion-commands.md` 5 "Checked against the game"].

The tables (contact codes, light colours and lives, the dimming ramps, the second ramp of 1021 / 1022, whose reader is not
found), the sprite bursts, the shock wave, the spark mesh, the trail colours and the stun aura:
`formats/motion-commands.md` 5 "Hit effects, effect lights and light dimming".

### 3.5 The frame buffer's values (2026-11-28) [C picture; ported, `remake/engine/gamma_frame.gd`]

The GS works on the values its draws write: the texture's stored 8-bit texels are modulated by the vertex colour
(`(Ct x Cf) >> 7`, clamped at 255, `formats/root-a4.md` 4.1 "Colour space"), and every blend of ALPHA_1 mixes those values with the
frame buffer's, `((A - B) x C >> 7) + D` clamped at 255; the screen shows the frame buffer as it is.  So the game's blends,
the fighters' layers, the stage's sea layers and the effects alike, mix gamma-encoded values.  **Port**: every spatial and
sky shader writes its colour as the GS's value / 255 (textures sampled undecoded, no `source_color`, no `srgb_to_linear`),
so Godot's blends (`blend_mix` / `add` / `sub` / `mul` in the RGBA16F 3D buffer) mix the values the GS mixes; `GammaFrame`,
a CompositorEffect after the transparent pass on every 3D camera (the viewer's, the title's, the select's,
`tests/render_state.gd`), clamps each pixel to 0 .. 1 (the frame buffer's 0 .. 255) and decodes it once (sRGB to linear) for
Godot's output, which encodes it back.  A colour that reaches such a shader as a uniform goes in as a `Vector3` / `Vector4`:
Godot 4.7 decodes a `Color` given to a `vec3` uniform from sRGB to linear, spatial and sky shaders alike (a probe: 0102's
background (0.27, 0.1512, 0.1952) showed (69, 39, 50) as a constant and (15, 5, 8) as a `Color` uniform under `GammaFrame`)
[C probe, 2026-11-28]; `StageBackground.gs` [corrected: it passed `Color`s, so the frame's background showed decoded twice,
0102's sea at the ranking's camera (17, 8, 11) where the game's scene buffer holds (107, 77, 88) (its display (97, 70, 80) under the
ranking page's fade from black), `stage-geometry.md` 4.1]; `FighterLight` and
`ShadowPass` pass `Vector3`s.  The stage's Cd x As draws (`__mul`) get StageShade's shader too (the texel's alpha
x the vertex alpha, `StageShade.MUL_COLOUR`; Godot's material multiplied the frame by the decoded vertex colour x texel).
Checked on the eighteen save states (`formats/motion-commands.md` 5 "The strong hit's light"): 750 P2's two overlapping
cape layers ([8, 4, 4] / share 0.84 -> [2, 2, 3] / 0.97) and 891 P2 under a second hit's faint glow ([-5, -4, -3] / 1.13 ->
[0, 1, 0] / 1.00) now match the game, and 25 of the 33 fits come closer [C picture; corrected: "the port blends in Godot's
linear values", which `remake/README.md` listed as a limitation and `stage-geometry.md` 4.1 as the 0102 sea's blue deficit].
Left as they are [L]: Godot's float buffer clamps once at the decode where the GS clamps each blend at 255 (a mix over an
added layer brighter than 255; Forward+'s 3D buffer is RGBA16F and a spatial shader cannot see its blend's result, so only a
UNORM target clamps each blend, and the Mobile renderer's RGB10_A2 keeps 2 alpha bits where the env passes blend by the
frame's alpha, `StageTex.AD_BASE` [port]), but for the clamp at 0 of the stages' subtracting layers, `StageUnder`
(`stage-geometry.md` 4.1 "Layers that read the frame") [port, 2026-12-22]; the 2D layers (the HUD, the lens flares) draw into Godot's 8-bit sRGB 2D buffer, the
frame's encoded values, as the GS's sprites do; the stage glow (`engine/stage_glow.gd`) and the haze run on the frame
buffer's values before the decoding (`GammaFrame.add_before`); `--light=off` draws the same shaders under a light of the port's own (`root-a4.md` 4.1).  **The scene's buffer** [C code + state, 2026-11-28]: the
GS draws the scene into FBP 0 as **PSMCT32** (FRAME_1 0xa0000, DTHE 0), so its blends mix 8-bit values like the port's frame;
only the frame's end copies it once into the displayed buffer FBP 0x8c (PSMCT16, DTHE 1; `stage-geometry.md` 4.1 "Frame
background"), whose dither and 5-bit rounding the port leaves out (the state comparisons put its colours through them, `state_capture.SHOWN`).  The
frame background's colours go into RGBAQ truncated (FUN_0011aa20: VMULi 255, VFTOI0), as the port's `StageBackground.gs`
does [C code + state, 2026-11-28].

**The shifts of the added layers** [C picture, 2026-12-24]: each `>> 7` cuts a fraction, so a pile of faint additive layers comes out darker than
its sum in floats. The effects' shaders (`GsDepth.funcs`: `gs_added` for ALPHA 0x48, `gs_taken` for 0x42; the sprites, strips, streaks,
waves, glare, trails, the select's smoke and `FxDraw`) compute the modulate and the blend's share in the GS's integers. Their vertex colours are
the GS's bytes: Godot keeps a mesh's COLOR in 8 bits, so the mesh stores the byte itself (`GsDepth.stored`: colour x 128 cut, at most 255) and the shader
reads it back (`gs_colour`); stored as the colour, 0.25 came back as 31 of 128 and nothing above 1 fitted [port, 2026-12-24]. A MultiMesh's
colours are floats. Under the 23 floor glows of
Inferno's flames the port was 6 / 10 / 7 levels too bright in floats (R / G / B at the patch between his feet, state `strong_001403_d6`); with the
integers the median difference is a level at most wherever the flames shine, on three states (`tools/test_flame_capture.py` `SC3_FLAME_STATES`; `tests/render_fx_layers.gd` with a display).
The stages, fighters and weapons compute in integers too (`GsDepth.BLEND_GLSL` in `StageShade`, `StageTex`, `FighterLight`) [C picture, 2026-12-24]: the lit
colour is cut at the vertices as VU1's `ftoi0` cuts it, the modulate Ct Cf >> 7 (Cf's fraction between the vertices kept; cut there too, the port's frame lay half a level under
the pictures), the fog's mix, As = At Af >> 7 and the share of an added or subtracted layer. The packets' colours are floats (102.4 = 0.8 is common), which the import cuts to
8 bits of 255: `gs_packet` gives back the whole unit within the stored step. The mix 0x44 takes the frame's colour under its shift, which no blend unit does: `GammaFrame` cuts
the frame to 8 bits before it decodes it, so one mix over a drawn colour comes out exact but for what the half floats lose (`BYTE_SLACK`: a fraction near the next level may show it).
Measured against the displayed picture as the frame's end copy makes it (`state_capture.SHOWN`: `(X + DIMX + 6) >> 3`, on average X + 1.75), the port was 1 .. 2 levels too bright in floats on every
state; in integers, on 58 states, the means of a stage's channels differ by 0.5 levels at most on 51, by 1 on 56 and by 1.5 on all, those of the 106 fighters measured by 0.5 on 68, 1 on 90,
2 on 98 and 3.6 at worst (220 pixels of a fighter), and the strong hit's red shows in shares of 0.99 .. 1.0. The comparisons before it took
the picture's colours as the scene's, so the floats' excess hid the copy's.
**The vertex colours** [C VU1 disassembly + C picture, 2026-12-24]: the GS runs RGBA (and the fog's F) over the triangle on the screen without perspective; only the
texture's S, T, Q have it. Godot interpolates every varying with perspective, so the shaders hand over colour x w and w and divide in the fragment (`GsDepth.CORNER_GLSL` `gs_w` for
the models and stages, `gs_clip_w` for the effects' strips and fans, `GsFog` for F). On 0449 at 900, the camera close to a wall of a few large triangles, the wall was up to 3 levels
too bright. What the programs and the EE do with a triangle that leaves the frame's limits: `stage-geometry.md` 3.2 "The frame's limits".
Left: the float frame does not clamp each draw to 0 .. 255 as the GS does; in the select's smoke, drawn both ways from the game's records, that only darkens the
thin wisps a little. The mixed layers never ask for it: in 145 save states no packet under ALPHA 0x44 has a vertex alpha above 0x80 [C state].

## 4. Text and fonts

* **Text pipeline**: every string is looked up through `sc3_text_get` (`FUN_001907f8(text_id, language)`) with `text_id = bank << 24 | index`; banks registered per language in `0x3dd720 + (lang*16 + bank)*4` (`FUN_00191a20`). Bank 6 = the embedded 551-string system bank (ja/en), the 8 tables of the a2 language file fill banks 0-7 (`FUN_00191a90`); language 2 falls back to 1. [C]
* **Formatting engine** (`FUN_0011eda8/0011f6c8/00190ce8/00191328...`, game-owned `vsprintf` at `0x36fd68`): inline codes begin with `$` or `#`: `$Q<n>/` button glyph n (e.g. `$Q40/` up arrow, `$Q33/$Q34/$Q35/` the three buttons), `$I<n>/` colour index, `$z sx/sy/` scale, `$l<n>` with digits kerning/letter-spacing (the kerned title strings of the profile table: `S$l4E$l1O$l4N$l3G`), `#A #Z #F` alpha / depth / font-size codes, `%s %d %f %i` printf [L]; the system-font codes as `FUN_0011cb58` reads them are in 4.1 [C code, 2026-11-22; corrected: earlier "`$P0/$P1` priority/palette", "`$m $s` alignment", "`#C` centre"].
* **Fonts**: the 1024x512 PSMT4 atlases in a2 slot 17 (Latin + kana + kanji: Japanese) and slot 18 (Latin + Hangul) with a glyph table (`FUN_00191be0` picks 0x11 or 0x12 for language 7). The 2-byte ja/ko text code is `((b0<<8)|b1) >> 3` = glyph index, `b1 & 7 == 7` always (doc 04 section 4.2; kana decoded by `tools/ee_glyphs.py`); that index is the code's page and position, and the atlas cell is `FUN_0013a0d8`'s (4.3): pages 0x10 / 0x11 from cell 0, 0x12 from 153, 0x13 (kana) from 255, 0x14 and up one after another from 425 [C code, 2026-11-22]. `FUN_001906e8` picks the engine a string goes to: **0** the system fonts (4.1); **1** the second engine (4.3) for a Japanese text (language 0) with a byte >= 0x80 or while `DAT_003dcec8` (`FUN_00190628`) is set; **2** a Korean text (language 7) with a byte >= 0x80 or a `$h`, or with `DAT_003dcec8` (`FUN_00190a00` draws nothing for it); **3** the second engine for any other text while `DAT_003dcec4` (`FUN_00190618(1)`) is on, else 0 [C code, 2026-11-22; corrected: earlier "1 = Latin, 2 = wide ja, 3 = default"]. The development host's `kanji/gt2/kanjifont.vgs` + `kanjiinfo.bin` (`HST:`, `FUN_00136b10(0, 0)`) are a2/0017's two chunks; the arcade passes those (4.3). [C]
* **Localisation**: only Japanese (area 0) and English (all other areas) exist at run time (doc 04 5.1). `COSTUME %d`, names, stage names, move names are all indexed text; **voices** have two sets (a5 CHAR A/B, doc 04 2.2). The name-entry filter lists are a2 slots 267-270. Region-dependent presentation: the unlock/`WINS` text, logos (a2 304: namco, THX, Shirogumi, digital egg, Dolby, Project Soul).

### 4.1 The system fonts (2026-11-22) [C code + data; B03 addresses]

The title, the timer, the names and the help box's title of the character select (`04` 2.2.2) and every text the engine's own
formatter draws (`FUN_0011eda8` from the top left, `FUN_0011f6c8` centred, `FUN_0011fa78` measures) use the **system fonts**, a
texture package inside the executable, not an a2 file:

* **The sheet**: the package at B03 0x3a1010 of the decrypted and NLZ-expanded `SC3AC10.BIN` (`tools/sc3ac_crypt.py`; the image
  equals `sc3game_B03.bin`), relocated by `FUN_00118d40` and uploaded by `FUN_0011be38`: a 256 x 224 PSMCT32 block (package
  +0xd80) to DBP 0x3c00, DBW 4, and sixteen 8 x 2 PSMCT32 CLUTs (+0x980 + 0x40 i) to CBP 0x3bf0 + i.  The engine samples the block
  as PSMT4 at TBP 0x3c00, TBW 8, i.e. a 512 x 896 sheet of 4-bit indices (`FUN_0011bb30` divides u by 512, v by 1024), through
  CLUT 0x3bf0 + the colour code (`$c<n>`, the TEX2 table at 0x4e4ee8, 16 a font).  The CLUT alphas run 0 .. 0x80.
* **The fonts** (`FUN_00120540`: six 28-byte records at 0x4e4e40): a character list, the line factor (+8), the sheet origin x, y
  (+0xc / +0xe), the glyph's size on the sheet (+0x10 / +0x11), the cell size (+0x12 / +0x13: the fixed pitch and the line height),
  glyphs a row (+0x14), the gaps x / y (+0x15 / +0x16), cased (+0x17: 0 maps a .. z to A .. Z's glyphs), the fallback code
  (+0x18) and the accent flag (+0x19):

  | font | code | origin | glyph | cell | a row | gap | fallback |
  |---|---|---|---|---|---|---|---|
  | 0 small | `$s` / `$t` | (0, 694) | 14 x 18 | 14 x 18 | 31 | 2 / 2 | `$` |
  | 1 medium | `$m` | (0, 460) | 20 x 24 | 20 x 24 | 23 | 2 / 2 | `$` |
  | 2 large | `$l` | (0, 0) | 49 x 45 | 49 x 45 | 10 | 1 / 1 | `-`, accents |
  | 3 kana | | (0, 813) | 20 x 24 | 20 x 24 | 23 | 2 / 2 | none |
  | 4 / 5 the namco logo | `$N` / `$n` | (241, 415) | 42 x 24 | 76 x 43 / 42 x 24 | 6 | 2 / 0 | none |

  `FUN_0011bb30` lays each list out from the origin plus the gaps, a glyph rectangle per byte code of glyph + 1 texels; font 5
  writes into font 4's table without its reset.  Then 0x9f takes 0x7f's rectangle and 0x7f takes `%`'s, a font with the accent
  flag gives 0xc0 .. 0xff the accent glyph of B03 0x3921d0, and the codes still unmapped take the fallback's.
  `PTR_DAT_00392e28` (0x392228) holds per font 256 (left offset, width) byte pairs for the proportional pitch.
* **The codes** (`FUN_0011cb58`; 2026-11-24 the whole set [C code]): a code is `$` with a literal number (`FUN_0011c8c0` /
  `FUN_0011ca28`: leading bytes 1 .. 0x20 skipped, a trailing `/` eaten), `#` with the next argument (8-byte slots, floats as
  doubles) or `%` with a pointer argument or printf (`%s`, `%d`, `%c`, `%b`); `%%`, `$$` and `##` are the characters.  Between the
  code's sign and its letter printf flags and a width may stand, read for any sign: `+` (flag 2), `0` (flag 1, then the width), the
  width (`FUN_0011c8c0`) and `.` with a precision (`%f` only); `%d` formats with `FUN_0011c308` (the width counts the sign, flag 1
  pads with zeros after the sign, else spaces before it; a number wider than the width keeps its low digits and shows `V` in the
  first place), `%s` / `#s` with `FUN_0011c780` (left-aligned and cut to the width, flag 2 right-aligned on its last characters)
  [C code, 2026-11-24; the mode select's `Lv.%3d`, `SysFont.format_int` / `format_string`].  `$s` / `$t`
  font 0, `$m` 1, `$l` 2 (`$l` followed by a digit or `-`, and `#l`, move the pen left by n x the scale instead: the kerning), `$N`
  4, `$n` 5, `$F<n>` n mod 6; `$P<n>` the pitch (0 fixed, else proportional); `$c<n>` / `#c` the colour code (the CLUT); `$b` /
  `#b` the blend byte (state +5, the GS ALPHA of the table DAT_00392f40 [B03 0x392f40]: 0 / 1 0x44 (Cs - Cd) As + Cd, 2 0x48
  Cs As + Cd, 3 0x42 Cd - Cs As, 4 0x09, 5 0x49); `$p` the ordering-table priority (0 means 2); `#C` a colour word whose bytes / 255
  become the colour (`FUN_0011ae08`; -1 white), `%C` a pointer to four floats (below 0x15 an index into the runtime table
  0x3934e0: `FUN_00126f10`'s 21 constant RGBA entries, 0 black, 1 blue, 2 red, 3 magenta, 4 green, 5 cyan, 6 yellow, 7 / 8 white,
  9 .. 20 tints up to 1.25; `SysFont.RUNTIME_COLOURS`, 2026-11-27), sent to the GS as RGBAQ = min(int(c x 128), 255) (`FUN_0011deb8`, the alpha forced to 0x80 under blend 0); `#A` the
  alpha alone; `#z sx sy` the scale (a font change resets it to 1), `#v` multiplies it; `#i` / `%i` include the argument's string
  before the rest; `#X` / `#Y` the pen, `#L` / `#R` / `#U` / `#D` move it, `#r` / `#u` by the scale, `#x` / `#y` by cells; `#M` the
  letter spacing; `#W` / `#Z` the 16:9 flags and the depth; `$Q<n>` / `#Q` an icon n of the sheet 0x3936e8 (`FUN_00127a60`), 20
  x the scale, at the pen's x + 1 and centred on the cell's height (the blend byte mapped by `FUN_0011baf8` below icon 0x18), the pen
  then moving on by 20 x sx + 2 [C code, 2026-11-24; the remake draws the icons 0x18 .. 0x3a in the text's place
  (`SysFont.icon_run`)]; the icons below 0x18 are `FUN_00128170`'s button sprites, the console pad's buttons (START, SELECT,
  the four symbols, R1 .. L3, the sticks, the cross: a PSMT4 128 x 64 sheet in the executable's package B03 0x3d9dd0, uploaded
  to TBP 0x35b6 with its CLUT at 0x35c6, cut by `FUN_00127ee0` into 6 x 3 cells of 21 x 21 from (1, 1), drawn 21 x the scale),
  which only text 372 (`$Q8/$Q6/ Change Costume`: L1 / R1) and the help box's legends of the kinds 1 .. 6 (`$Q18` .. `$Q21`,
  4.6 "The help box's legends": only the console's menus carry those kinds) ask for; no arcade code loads that text (neither its
  id 0x6000174 nor the index 372 as an immediate; nor the word 0x06000174 anywhere in the B03 image, whose data holds other ids
  so), so the remake draws none and moves the pen [C code + data, 2026-11-24; L: an id computed at run time; the legends
  2026-11-27];
  `$I<n>` / `#I` a colour of the table 0x392140 (`FUN_0011cb58` case 0x49 -> `FUN_0011b898`: 24 words read like `#C`'s, n above
  0x17 taking entry 0; 0 white, 1 0xffffb646, 2 0xff6060ff, 6 0xff20ffff the yellow of the mode select's Legend panel title,
  16 0xffff0808 blue, 17 0xff0808ff red, 23 black) [C code + data, 2026-11-24; `SysFont.INDEX_COLOURS`].
  The state is one global (DAT_00392ec0): a code changes it until
  another code or the reset `FUN_0011fc88` (the defaults `FUN_0011fc30` stored at boot: `#p#P#W$s#b#C#c#X#Y#Z` with 2, 0, 0, 0, -1,
  0, 8: font 0, colour code 0, white, the fixed pitch, blend 0, priority 2, the pen at x 8).
* **A pass** (`FUN_0011ea40`): the text's characters between codes are runs, flushed before each code (drawn by `FUN_0011e120`
  or measured by `FUN_0011e700`) with the state at that point; both end by taking the letter spacing
  off once (`FUN_0011e970`, `FUN_0011e858`).  The spacing is no word of the state but the pass' own (its local block's +0x10, 0 at the
  start): `#M` / `$M` does not last into the next text [C code; C state, 2026-12-25: the title's copyright measures 670 right after the
  namco logo's `$M2`].  `FUN_0011f6c8(x, y, text)` measures on a copy of the state and draws from (x - w / 2, y - h / 2), h the pen's drop plus
  the cell height x the scale (+0x54); `FUN_0011fa78` only measures.  **The ordering table** [C code]: priority p goes to the entry
  0x1ff3 + clamp(p - 1, 0, 3) and each packet is prepended, so a higher priority draws over a lower one and within one priority a
  later call draws behind an earlier one (the texts draw their shadow after the text).
* **The kerning** `FUN_001f0840` [B03] (the battle texts' and the results') [C code + data]: between two letters c1 c2 both 'A' ..
  'Z' (`FUN_001f0770` maps the accented 0xc0 .. 0xdf to their letters) the nibble k of the table DAT_004c7478 [B03] (26 rows of
  13 bytes: byte (c1 - 'A') x 13 + (c2 - 'A') / 2, its high nibble for an even c2 - 'A'); when k > 0, n = k + left(c1) + width(c1)
  - 0x31 - left(c2) with font 2's (left offset, width) bytes; n > 0 inserts `$l<n>` (and `/` before a digit) before c2: "BATTLE 1"
  becomes `B$l3A$l12TT$l2L$l4E 1`, "FIGHT!!" `FIGH$l3T!!`, "DRAW" `D$l4RA$l7W` (`tests/test_battle_text.gd`).
* **A glyph** (`FUN_0011e120`): a quad of the cell size + 1 times the scale from the pen (shifted left by the offset byte at the
  proportional pitch), its texels the glyph's rectangle, the GS modulating the CLUT colour by RGBAQ; the pen moves by the cell
  width or by the width byte, times the scale; a space only moves it, a line feed takes it back to the line's start one cell
  lower.  The measure (`FUN_0011e700` / `FUN_0011e970`): the widest line's advance and the lines times the cell height.
* **The accents** [C code + data, 2026-11-27]: a font with the accent flag (the large one) draws a byte 0xc0 .. 0xff as its accent
  glyph and, on the same rectangle, the base letter of the table B03 0x4bcf20 (`PTR_PTR_003921c8`, 0 none: A for 0xc0 .. 0xc2 /
  0xc4, E, I, N, O, U, the lower case alike; 0xc7 gives 0xc6) (`FUN_0011e120`); the kerning reads an accented 0xc0 .. 0xdf as that
  letter when it is 'A' .. 'U' (`FUN_001f0770`, the widths keep the byte).  No arcade text holds a byte 0xc0 .. 0xff (the English bank's
  551 strings, the name entries' characters, the default Legend names); of the fighters' kerned names only the console story's
  class 45 (`DOPPELGÄNGER`) does.  Ported: `SysFont.accent_base` / `kern_letter` (`test_sys_font.gd`).
* **The shifted letters** [C code + data, C picture, 2026-12-25; corrected: "the descender shift never applies, its table is all zero and has
  no writer"]: the boot's `FUN_0011be38` fills the signed table DAT_003933e0 from two strings: +1 for each character of `PTR_003921c0`
  (the accented capitals 0xc0 .. 0xdc), -1 for each of `PTR_003921c4` (`,` `g` `p` `q` `y`, 0xc7, 0xe7), the latter only while the
  font has the accent flag, so in the large one.  `FUN_0011e120` draws a glyph of the table that many shifts (the state's `+0x60`) higher or lower;
  the shift is the font record's `+8` (2, 4, 10 px for the first three fonts, 0 for the others) x 16 on a font change, x the y scale after a `z`, a `v`
  leaves it, cut to 1/16 px.  The accent glyph moves, its base letter's second quad does not.  So the tails of the large font's `g` and `p`
  hang 10 px (at scale 1) below the line, as in the window pictures of the Legend screens.  Ported: `SysFont.set_shifts` / `shift_of`,
  `State.shift_scale` (`test_sys_font.gd`, `tools/test_sys_font.py`).
* **The remake's tables**: `tools/sys_font.py` puts the executable's accent bases (B03 0x4bcf20), kerning nibbles (0x4c7478) and shifted
  letters (0x3921c0 / 0x3921c4) into `sys_font.glb` (`extras.sc3_font.accents` / `kern` / `raised` / `lowered`, each font's `shift`); the sources hold neither.
* **NOW LOADING** [C code, 2026-11-27; B03 `FUN_00191e70(mode, text, x, y)`]: text 0x600014c (a non-zero `text` argument asks
  `FUN_001907f8(0, ..)` instead; the select's, the battle load's and the curtain's calls pass 0).  Its pulse counts the frames t from the first draw after a gap of 21
  frames or more, or after a frame counter below the last draw's (DAT_003dd110 the start, DAT_003dd114 the last draw, against
  DAT_00398f88), and p = (sin(0.02 t) + 1) / 2 with the angle in turns (`FUN_00100ae0`), a period of 50 frames.  The text's
  pass is `$m#z$P1#C$b1#A#Z` (B03 0x4c05b8) with the scale (0.7, 0.84375), the colour word g << 24 | g << 16 | g << 8 |
  int(0.875 g) for g = min(int(255 p), 255) (red is the low byte, so the text is slightly cyan), blend 1, the alpha sqrt(p) and
  the depth DAT_003dd118; then `$c12$I23#A` (0x4c05d0) with the alpha p^1.25 / 2 (`FUN_00100e58` / `FUN_00100d88`: log, exp;
  p 0 skips them: 0) draws the same text 2 px lower, black in the colour code 12, which the ordering table puts under the
  text; then `$b0`, and DAT_003dd118 = 0.08.  Mode 0 draws at the integer pen from the top left (`FUN_0011eda8`), 1 centred on
  (x, y) (`FUN_0011f6c8`; `FUN_00192260(text, x, y)`: the select's confirmed RANDOM box, `04` 2.2.2), 2 right-aligned on x from
  y down (`FUN_00191018`; `FUN_00192280`: the battle load's (608, 400), `03` 2.4.1, and the curtain's, 3.3); `FUN_00192240`
  is mode 0.  The text's pass keeps the colour code it finds: the select's box resets the state before (`FUN_00190990`), so
  code 0 there [C]; the battle load's and the curtain's callers are taken as code 0 too [L].  Ported: `engine/now_loading.gd`
  (`NowLoading`: `frames`, `pulse`, `colour_word`, `alphas`, `runs`; `tests/test_now_loading.gd`) for the three callers
  (`LoadScreen.draw_loading`, `CurtainView`, `SelectView2D`) [corrected 2026-11-27: earlier the port drew it in Godot's default
  font, a grey of p with the alpha 0.875 p, the angle in radians (a period of 314 frames)].
* **Not read**: the 16:9 flags and the codes `B` / `@`.

`tools/sys_font.py` exports the sheet (sixteen pages, one a colour code) and the six fonts as `select/sys_font.glb`
(`extras.sc3_font`; `convert.py` takes `SC3AC10.BIN` from `iso/` next to `root.olk`, `convert.py iso` extracts it); the remake
draws them with `engine/sys_font.gd` (`SysFont`: the glyph loop, the codes on a `SysFont.State`, `centred`, `advance`, `kern`;
`tests/test_sys_font.gd`, `tests/test_battle_text.gd`, `tools/test_sys_font.py`).  The second text engine (the stage name, the help
box's body) is 4.3; the battle's big texts are 4.5.

### 4.2 The window class (2026-11-22) [C code; B03 addresses]

The engine's menus and boxes are one window class, `FUN_002c74b0` (31 984 bytes), built from a parameter block that
`FUN_002c72e0` fills with defaults: `+0x00` / `+0x10` the colours A and B (RGBA floats; -1 takes the style's), `+0x20` the
ALPHA register (0x44), `+0x28 .. +0x34` x, y, w, h (w / h -0.25: sized from the text), `+0x38` the depth (0.17), `+0x3c` /
`+0x40` the text scale (1), `+0x48` the line gap (4), `+0x50` the top margin (12), `+0x54` the screen mode (1), `+0x64` the
text, `+0x68 ..` six more strings, `+0x84` 2, `+0x88` the fit flag, `+0x8c` the **style** (1), `+0x8d` the **anim kind** (2),
`+0x8e` the centring of x / y on the block's point (1 x, 2 both), `+0x8f` / `+0x90` the text centred across / down, `+0x91`
the layout, `+0x92` the pitch (1 proportional), `+0x93` the system font (0 small, 1 medium), `+0x94` the type, `+0x95` the
x rounding (`FUN_0012cde0`: x 0.8036 in the narrow mode).  The style / type / layout pick the tasks through jump tables
(B03 0x4d7e20 by style, 0x4d7f40 by type, 0x4d7f60 by layout; Ghidra's switch shows style 3 as an empty case).  **Style 3,
type 0, layout 0** (the character select's windows) builds:

* **the frame** (`FUN_002d7558` on the base `FUN_002d0550`, vtable 0x4b6f80): `+0x68` x, `+0x6c` y, `+0x70` depth, `+0x74` w
  (at least 104), `+0x78` h (at least 12), `+0x88` the screen mode, `+0x8c` the state, `+0x90` the anim kind, `+0x94` kill at
  the end of a close, `+0x98` the rounding, `+0x9c` visible, `+0xf0` / `+0xf4` its two children.  Its methods reach the
  children: open (vtable `+0x2c`, `FUN_00389220`: itself and the panel to state 0, the text closed), close (`+0x34`,
  `FUN_00389310`: all to state 5), close with kill (`+0x3c`, `FUN_00389380`), visible (`+0xdc`), the colours (`+0xbc` A,
  `+0x1e4` B), the text (`+0x214`), the state (`+0x144`, `+0x8c`) and the drawn width (`+0x184`, `+0xdc`).
* **the panel** WinFrP (`FUN_002d17f8`, vtable 0x4ba830): the colours `+0x50` (A) and `+0xc0` (B), `+0x60` the ALPHA, `+0xf0`
  a pulse clock from 600.  Style 3's colours default to (0, 0, 0, 0.6725) both (style 1's B: (0, 0, 0.5, 0.6725)).  Its open /
  close (`FUN_002d0e40` / `FUN_002d0e90`) play SE 0xe / 0xf when `+0xa8` bit 0 is set (the block's `+0x84` = 1 or 3; the default 2 leaves it off) and
  the animation kind is not 0.  An opening plays 0xe **twice in its first frame**: the frame's open reaches the panel, whose own state 0 opens it again.
  The windows that set it [C code, 2026-12-23; ported: `GameWindow.panel_sound`, `take_sounds`]: Legend's summary hint (FUN_002be280), its result message
  (FUN_002bf490), the change screen's question (FUN_002c3300) and help (FUN_002c3668); its info window (FUN_002c3710) is not reached, FUN_002b47b0 and
  FUN_002b49b8 have no caller.
* **the text** WinTex (`FUN_002d4f00`, vtable 0x4b9938): `+0xc4` the text, `+0xc0` its length, `+0xc2` its lines, `+0xc8` /
  `+0xcc` the scale, `+0xd4` the font, `+0xd5` the pitch, `+0xd6` / `+0xd7` the centring, `+0x80` the top margin (12), `+0x84`
  the line gap (4), `+0xa4` the fit flag, `+0xa0` the colour switch (0: 0xffe0e0e0, else 0xff1999ff).

**The states** (the base update `FUN_002d0698` calls the state's vtable handler; `DAT_00398f70` = 1 a frame): **0**
(`FUN_002d07a0`) calls the task's open, sets a 6-frame timer, state 1, visible, the fraction 0; **1** (`FUN_002d0828`) runs the
timer down, the fraction 1 - t / 6, at 0 state 2; **2** ends the opening (the frame `FUN_002d7598`: state 3 and the text
opened; the panel `FUN_002d08a8`: state 3, the fraction 1); **3** stands (the panel's `FUN_003873f0` also runs its pulse clock
down, back to 600 below 0); **4** stands with a close timer; **5** (`FUN_002d0920`) sets the timer and state 6 at the fraction 1;
**6** (`FUN_002d0968`) the fraction t / 6, at 0 state **7**, hidden, or the task's end when `+0x94` is set.  The text's own update
(`FUN_002d4f70`) passes from 0 .. 2 to 3 and from 5 / 6 to 7 at once and draws only in 3 / 4, so it shows one frame after the
frame has grown.  A task starts in state 0, so a window its caller leaves alone opens on its first frame; the select's windows are
closed right after their creation and so shrink away from full size over their first 6 frames.  **The fraction**
(`FUN_002d0a18`, by the anim kind): 0 the full rectangle, 1 grows from 104 x 12 to w x h about the centre, 2 the height only
from 12, 3 the width only from 104, 4 the alpha (`+0xd0`).

**The panel's drawing** (`FUN_002d1888` -> `FUN_002d7868(x, y, w, h, depth, +0x7c, alpha, +0xf0, rounding, mode, A, B,
ALPHA)`): 32 points round two outlines 10 and 6 px outside the rectangle, each corner a **concave** quarter circle of radius 6
about the outline's own corner, sampled at 0, 0.166, 0.083 and 0.25 turns (`FUN_00100ae0`: sin, cos).  The fill is a fan of 18
vertices (`FUN_00125128`): the centre in (A + B) / 2, the inner outline's 16 points in A (the top half) and B (the bottom), the
first again; the ring a strip of 34 (`FUN_00124d88`): the outer points black, the inner ones grey 0xe0 whose red and green (not
its blue: the code scales x and y only) take `0.875 + 0.125 sin(t / 600 turns)` of the pulse clock; all alphas times the
window's.  The colours go to the GS as bytes x 255 and the alpha x 128 (`FUN_0011a9c8`), so an alpha of 1 is opaque; every fan and strip of
float colours takes this road (`FUN_00124d88`, `FUN_00125128`, `FUN_00124bb8`): the list windows' cursor bar, the results' and Legend
screens' bands, bars and boxes, the Diagram's polygon [corrected 2026-12-25: "the alpha x 255 too", which made the bands of 0.6725 black
and the polygon opaque from halfway out; `ResultsScreen.gs`; C picture: the 3D scene shows through BATTLE RESULT's bands].  **The text** (`FUN_002d5068` ->
`FUN_002d5228` -> `FUN_002cf558`): the window's format `#W#F#Z#C#P#z#b` with the font, the pitch, the colour 0xffe0e0e0 and the
scale, so the system fonts in English (`FUN_002d0508` turns the second engine on only for a non-ASCII text, `FUN_00190628`);
the first line 12 px below the top, or for a text centred down `12 + (h - (text + 24)) / 2` with the text height of
`FUN_002d0328` (the lines' heights and 4 px between them), each next line its height + 4 lower; a line centred across at
x + w / 2 (`FUN_00191448`: centred on its own half height), else from x + 8.  The remake: `engine/game_window.gd` (`GameWindow`,
`tests/test_game_window.gd`); the character select's mode window, Legend prompt and RANDOM help box use it (`04` 2.2.2).  A window
sized from its text (the block's w / h below 0, centring 2, type 0; 2026-11-23) takes `FUN_002cf938`'s width, the widest line + 16
and at least 104, and `FUN_002d0328`'s height, the lines' heights with 4 px between them + 24 [C code]: the training select's prompt.
Each line's width (`FUN_002cf818`) resets the text state (`FUN_00190990`), sets the window's font, pitch and scale on both engines
(`#F#P#z`) and measures with `FUN_00191328`, whose `FUN_00190f50` takes the system font's `FUN_0011fa78` for an ASCII text outside
Japanese (`FUN_001906e8`) [C code, 2026-11-24; `GameWindow.line_size` = `SysFont.advance`; corrected: "the widths by the fonts' measure, L"].  A text with a character above 0x7f (a Japanese text) is measured and drawn by the
second engine (4.3) as a whole, as `FUN_002d0508` switches it.

**Styles 1 and 6** (2026-11-24) [C code + data; equal by eye to the game's windows of save states, 2026-12-25].  The style's case of `FUN_002c74b0` puts another
panel under the same frame and text (the text measured and drawn at the block's scale `+0x3c` / `+0x40`, `FUN_002d0218`); every
piece follows the panel's draw rectangle (`+0xd4 .. +0xe0`, the fraction above) and its alpha (`+0xd0`):

* **Style 1, the gold frame** (WinFrame `FUN_002d2a58`, vtable 0x4ba220; the mode select's description and Legend panel): the
  colours default to A (0, 0, 0, 0.6725) at the top and B (0, 0, 0.5, 0.6725) at the bottom; the fill (`FUN_002d0cf8`) is a strip
  of four vertices from 11 px left of the rectangle to 11 px right of it, A on the top edge, B on the bottom one.  Four child
  tasks of three sprites each (`FUN_002d3010`: the set 0x42ef80 = a2/0006, descriptor 2, 144 x 24; the UV cells of the table
  0x47fea0: 0 the top left corner 0 .. 36 x 0 .. 12, 1 the top ornament 76 .. 144 x 0 .. 12, 2 the top right corner 38 .. 74, 3 /
  5 the bottom corners one row lower, 4 the bottom ornament 76 .. 116 x 13 .. 23, 6 the bar 117 .. 143 x 13 .. 23, 7 the bar
  turned a quarter) laid out from the rectangle (x, y, w, h), each sprite a quad of its half size about its centre (the IMAGE
  record's anchor 0: centre - half .. centre + half + 1), a = (w - 104) / 4, b = (w - 76) / 4: the bars at the depth x 0.9921875
  (cell 6 at (x + w - w / 4, y + h) half (w / 4, 5), at (x + 18 + a, y) and (x + w - 18 - a, y) half (a + 6, 5), at (x + 18 + b,
  y + h) half (b + 8, 5); cell 7 at (x - 11, y + h / 2) and, turned half a turn, at (x + w + 11, y + h / 2), half (5, h / 2)),
  the corners and ornaments nearer, at x 0.984375 (cells 0 / 1 / 2 at (x, y), (x + w / 2, y - 2), (x + w, y), halves (18, 6),
  (34, 6), (18, 6); cells 3 / 4 / 5 at (x, y + h), (x + w / 2, y + h), (x + w, y + h), halves (18, 6), (20, 5), (18, 6)); colour
  (1, 1, 1, alpha).
* **Style 6, the title banner** (`FUN_002d3f48`, vtable 0x4b9f18; the mode select's title): A (0, 0, 0, 0.6725), B (0, 0, 0, 0);
  the fill (`FUN_002d4bb8`) a strip of six vertices, (x - 53, y + 2) and (x - 18, y + h - 2) in B, (x + w / 2, y + 2) and (x + w
  / 2, y + h - 2) in A, (x + w + 53, y + 2) and (x + w + 18, y + h - 2) in B: a trapezoid fading out to both ends.  Three tasks
  of three sprites (`FUN_002d3fc8`: descriptor 4 of the same set, the cells of 0x480220: 0 the top flourish 0 .. 144 x 0 .. 14,
  1 the bottom curl 0 .. 47 x 14 .. 24, 2 the bottom flourish 48 .. 135, 3 the bar 136 .. 144), laid out by `FUN_002d4818` from
  w' = max(w, 288), h' = max(h, 24), hw = w' / 2, cx = x + hw, f = (hw - 64) / 2, all at the depth x 0.9921875: the right task
  cells 0 / 1 / 2 at (cx + hw - 32, y + 1), (cx + 22, y + h'), (cx + hw - 44, y + h' - 2), halves (72, 7), (23, 5), (44, 5); the
  left one the same mirrored about cx with its U order swapped (`+0x4d` = 1); the bar task cell 3 at (cx, y + 4) half (hw - 79,
  5) and at (cx -/+ f, y + h' + 2) half (f, 5).
* **The narrow mode**: both fills and the sprites' flags take the frame's `+0x98` (the block's `+0x95`, the mode select's title
  0xc0), which scales x about 320 by 0.8036 (`FUN_0012cde0` / `FUN_0012ce10`) only while `*(DAT_00393bb0 + 0x50)` is set; the
  remake, like its other screens, leaves it off [L].  Equal depths draw in the scheduler's order (a later task first) [L].
* **Art for a 16:9 screen** [C code, FUN_00110128, B03; C state, 2026-12-24]: a sprite task whose byte `+0x6f` has bit 0x80 turns the
  test round: its sprites with the record flag `+0x4a` & 0x40 are scaled in the 4:3 mode and left alone in the wide one (0x80 there scales
  the place too, not the size alone; the record is embedded at the task's `+0x70`, its flag the task's `+0xba`).  On a 4:3 screen such
  a picture is drawn 1.2444 (0x391f9c) times as wide about x 320, its sides past the frame: a full-screen one shows its middle 514 of
  640 columns.  The places that set both [C code, 2026-12-25, every writer of either word in the decompilation; corrected: "only the
  select's frame"]:

  | Picture | Where [B03] |
  | --- | --- |
  | the character select's frame (`04` 2.2.2 "The 2D background") | `FUN_0025c858` |
  | the battle load's VS picture, the task SHTTERBG (`03` 2.4.1 "The battle load") | `FUN_001eae28` |
  | the namco and Project Soul logos, scene 2's and scene 0x10's pictures, the task SCRTEST | `FUN_001eab78` with its fourth argument, through `FUN_001eab38` |
  | the staff roll's pictures and logos (`03` 2.4.1 "The staff roll") | `FUN_002013a8`, `FUN_001ffef8` |
  | Legend's name entry's background (`03` 2.4.1) | `FUN_002b38b8` |

  Not widened: the CRI ADX logo (`FUN_001eab78` with a fourth argument of 0: the record's bits alone), the results' parchment
  (`FUN_002bc0e8`: `+0x6f` 0), X-Fade's copy, the mode select's sprites (`FUN_002920a8`, last argument 8: no bit).  Console only:
  `FUN_00193db0`, `FUN_001977e8`, `FUN_003061e8` and `FUN_00309c30` (ARENASEL, which nothing starts).  [C capture, 2026-12-25: the staff
  roll's sphere, the Project Soul logo and the VS picture's columns stand where the port draws them on the game's pictures,
  `work/captures/staff_shots1`, `work/captures/game_over`; the ADX logo is as narrow as its file.]  In the remake `BoutHud.widened` /
  `on_screen` / `draw_picture` (`WIDE_ART`), `GameFlow.WIDE_PICTURES`, `LoadScreen` and `BattleLoadView`'s backdrop.
* **A window's draw mode** [C code + state, 2026-12-25; B03]: the block's word `+0x54` goes to the frame's `+0x88`, by which `FUN_00120990`
  picks where its packets go: 0 straight into the frame's chain (`FUN_0010e090`), so before everything of the ordering table, 1 the
  ordering table (`FUN_0010d868`), 2 and 3 its last buckets.  Two windows of the arcade are of mode 0: Legend's summary hint
  (`FUN_002be280`) and the select's RANDOM box (`FUN_00268e38`; `FUN_002b47b0` has no caller).  The box's background is drawn into the
  chain before it, so it blends as expected.  The hint goes out before the parchment, which is in the table and then fails the depth test
  under the window: the hint lies on the cleared black, not on the parchment, and its band looks nearly black (the pixels under it are
  (0, 0, k) in a save state of the summary).  In the remake `GameWindow.over_black`, which draws the window's own black shape first.

The remake draws both in `GameWindow` (`style`, `framed_fill` / `title_fill`, `framed_pieces` / `title_pieces`, the sprites from
`WeaponGlare.sprites()` ids 3 / 5; `tests/test_game_window.gd`).

### 4.3 The second text engine (2026-11-22) [C code + data; B03 addresses]

The engine of the a2 font (`FUN_00136b10` .. `FUN_0013a3xx`): in Japanese and Korean every text with a wide character, in
English the texts drawn while `FUN_00190618(1)` is on (4 "Fonts"): on the character select the stage name (`STGNAME`) and the
help box's body (`04` 2.2.2).

* **The font** [C data + code]: a2/0017 is a chunk container (its first chunk at 0x10) of the console's host files
  `kanjifont.vgs` and `kanjiinfo.bin` (`FUN_00136b10` takes them; `FUN_00136aa8` binds the state 0x4e53d0 to them:
  `FUN_00138dc8`).  Chunk 0 is a GS texture pack (`root-a2.md` 4.4) of one 1024 x 512 PSMT4 image and three descriptors that
  differ in their CLUT only: the first reads the index's **high two bits** (levels 0 .. 3: alpha 0, 35, 89, 128 of 128, grey
  192 .. 240), the second the **low two bits**, the third is a grey ramp no draw uses.  So the image holds two pages of 2-bit
  glyphs, 51 x 25 cells of 20 x 20 texels each from texel (1, 1).  Chunk 1 (`0x466353a5`) is the glyph info: u16 width and height
  at +4 (`FUN_00136aa8` writes the texture's), u32 count (2601) at +8, u32 offsets of the metrics (+0xc) and of a second table
  (+0x10, only tested for null); a metrics byte per glyph index holds the blank columns left (high nibble) and right (low) of the
  21-column cell.
* **Glyph codes** (`FUN_0013a0d8`): a code is two bytes (`hi << 8 | lo`); 0x8007 and 0x8807 are the space; otherwise group g =
  min((code >> 11) & 15, 4) and **index = base[g] + ((code >> 3) & 0xfff) - 256 g** with the bases 0, 0, 153, 255, 425 (u16
  at 0x399988, a 4-byte stride).  An index above 1274 is on page 1 at index - 1275.  The glyph: u0 = 20 (index % 51) + 1 + left
  + 0.5, v0 = 20 (index / 51) + 1 + 0.5 over the image size, its width 21 - left - right texels (`$P1`; 20 at the fixed pitch
  `$P0`), 20 tall; its drawn size that times the scale (`+0x1c` / `+0x20`).  The space is int(6.8333325 x scale) wide
  proportional, int(20.5 x scale) at the fixed pitch.  In the Latin languages every byte takes the single-byte path of
  `FUN_00138ea8`: the u16 table at 0x3999a0 gives its code (0x20 .. 0x7e at 0x8007 + 8 (c - 0x20) but '$' 0x84a7, '\\' 0x849f,
  '|' 0x84af; Latin-1 from 0x82ff up; the control bytes 0x90af ..).
* **The line** (`FUN_00138ea8`): a byte 0x23 .. 0x25 (`#`, `$`, `%`) starts an escape (`FUN_00139220`; below); for any other
  the glyph's width becomes its pen advance, **int(width x 0.65 + scale / 2)** (x 4 / 3 for byte 2, x 1 for 0x0f / 0x19), so the
  Latin letters, the font's full-width shapes, are drawn **squeezed to 65 %**; the glyph stands at the pen (one pixel higher for
  the bytes 0xc0 .. 0xdc whose entry of 0x3933e0 is positive, the accented capitals, 4.1: no arcade text holds one), the pen moves by the advance and, proportional, by
  3 x scale more after an advance below 10, else 2 x scale.  The products and sums are single precision and round toward zero
  (mul.s / add.s: 10 x 0.65f + 0.5 truncates to 6).  At most 96 cells a call (a glyph, a space and each escape's cells count; it
  stops once the caller's capacity is reached after a glyph or the count passes 0x5f after anything).  **The pen is a float**
  (state `+0xc`): after a glyph it becomes pen + advance, proportional pen + advance + gap, with `add.s` and no conversion
  (B03 0x139134 .. 0x139170); only the single-byte advance is truncated (0x139084) [C code, 2026-11-27, and a window shot at
  x scale 0.836, "Checked against the game" below; corrected: 2026-11-23
  read the decompiler's int-typed store as `cvt.w.s` and made it int(pen + advance), 12 for 'A' at scale 0.5 where the game has
  12.5; the glyph sprites take the pen as it is (`FUN_00120df8`, sub-pixel)].  **In Japanese and Korean**
  (`DAT_00398f66` 0 or 7) a byte from 0x80 on and the next are one glyph code that `FUN_0013a0d8` takes as it is: the glyph's width
  x scale is the advance, not squeezed and not truncated; the ASCII bytes of such a text take the single-byte path above
  [C code].  The remake keeps a Japanese text's code c as the character U+F0000 + c (`TextBank`, `04` 4.1).
* **Escapes** (`FUN_00139220`: `#` takes its argument from the call's list, `$` reads it inline up to `/`, `%` is a printf
  conversion whose output goes through the line again): `X` / `Y` the pen (x truncated; `X` also the line's start), `x` / `y`
  an offset added to every glyph (`FUN_00138de8`), `C` the colour word, `A` its alpha (x 256, clamped), `B` its RGB scaled, `I` /
  `c` a palette colour (`FUN_0011b898`), `P` proportional, `z` the scale x and y (`Z` the depth, `v` scales the scale), `L` /
  `R` / `l` / `r` / `U` / `D` / `u` / `d` pen moves (in pixels / in cells), `b` the blend (+0x2c & 3: ALPHA 0x44 normal for 0
  and 1, 0x48 additive, 0x42 subtractive), `W` a mirror flag (x about 320), `Q<n>` an icon (`FUN_00127a60`), `@` an inline cell.
  The port interprets `P`, `I`, `C`, `A`, `Q` and the pen moves (`KanjiFont.pieces`) [C code, the other escapes' effects L where
  not used].
* **`%`, the printf conversions** (`FUN_00139220`, 2026-11-27) [C code]: the bytes after `%` are copied into a format up to a
  letter of the switch; every other byte (flags, width, precision, length letters, any unlisted letter) is copied and the scan
  goes on.  `#` / `$` / `%` print that byte (`%c`); `d` `o` `u` `x` `X` `c` take an integer argument, `e` `E` `f` a double, `s` a
  string; the format goes to the libc's `vsprintf` (`FUN_0036f7a8`) and its output through the line again with flag 1, where
  `#` / `$` / `%` are characters (`FUN_00138ea8`'s sixth argument).  `D` and `F` are `d` and `f` drawn in the font's **wide
  digits**: each of the output's first 64 characters becomes the two-byte code 0x80, b with b = 0x77 for '.', 0x6f for '-', 7
  (the space) for ' ', else c x 4 - 0x39 (a digit d is glyph 16 + d); `FUN_0013a0d8` draws it at the pen, unsqueezed, and the
  pen moves by its width, then by 3 more below 10, else 2, unscaled and at either pitch.  `i` includes its string argument with
  its codes (flag 0, the same argument list).  `C` makes the colour word of a pointer to four floats (`FUN_0011ac50`: each int(x
  x 256) clamped to 0 .. 255) and counts one cell, which it does not write: the line's cell array is `FUN_00138080`'s uncleared stack buffer (96 x 0x28 bytes) and the drawer `FUN_001389f0` walks every counted record, so the game draws there whatever record an earlier text left at that index (usually the same glyph of the previous draw, at its place) [C code; L for what shows]; the port counts the cell and draws nothing for it.  **In the arcade that cell never shows**: the one kanji text with `%C` is B03 0x4d9918 (`$P1$W3$m#Z%C`), drawn (and measured, `FUN_0011fbc0`) only by `FUN_00304c08`, whose one caller is `ARENASEL`'s step `FUN_00306cc8` (pointer 0x4bc5ac), dead code (`03`, the Legend run) [C code + data, 2026-11-27]; the `%C` of the battle texts (FIGHT!!, NEW CHALLENGER!!) is the first engine's (4.1).  `@` writes (pen + 1, y + scale.y) through its pointer argument and moves the
  pen by 20 x scale + 2, untruncated; it returns past the write-back of the text pointer (0x139380 branches to 0x13a0a0, over
  0x13a09c), so the line reads the same `%@` again and repeats it, each time on the next argument, until the count passes 0x5f.
  The text banks' `%d` / `%s` are formatted by the callers' `vsprintf` before (`FUN_00190a00`); these conversions are reached by
  a call with arguments (`FUN_001385e8` takes seven).  The port: `KanjiFont._printf` / `c_format`; a `%@` cell is a `{cell}`
  piece.  **What the arcade reaches** [C code + data, 2026-11-27: a scan of the B03 image's 194 calls of `FUN_001385e8` and 12 of
  `FUN_00138658` (the other draw entries have no caller), their format strings traced back, and of the texts]: in English only
  `%i`.  The helpers (`FUN_00190a00` / `FUN_00191448`: `#X#Y%i`, B03 0x4c05a0, with the line; `FUN_00190ce8` centred, the line itself as `FUN_00138658`'s format) run
  `vsprintf` (0x373320) on the text before `FUN_001906e8` picks the engine, which in English is this one only while
  `FUN_00190618(1)` holds: STGNAME (`FUN_0025ee50`), the RANDOM boxes (`FUN_00268e38` / `FUN_00269388`), the help box
  (`FUN_00252ed0`), the select's key guide (`FUN_0025f8b0`, `04` 2.2.2 "The key guide"), `FUN_001fe1c0`, `FUN_00283300`, `FUN_0028fce8` and `FUN_00307b28`, the ten sites that pass 1.
  Every '%' of the English texts is a `%d` or `%s` that this `vsprintf` takes (the system bank's 551 strings, `docs/data/
  ee_text_en.tsv`, and the language file a2/0009's 2913: 23 `%d`, 33 `%s`; no `%%`), and the `%s` arguments are names (the name
  entries' characters hold no `%`, `#` or `$`) or bank texts, so the line meets `%i` and no other conversion.  The direct calls
  pass codes alone (the state copies after `FUN_0011fbc0` on the same format: `#F#Z#z#W#P#p`, `$c15`, `#P`, `$z0.75/0.75/`, ..;
  text 146 as `FUN_00138658`'s format, without `%`) but for dead or unopened code: `#X#Y%i` / `#C#X#Y%i` in `FUN_00203170`
  (its task's maker `FUN_00202228` has no reference), `#X#Y#C%s` in `FUN_00255e68` (no reference) and in `FUN_002578e8` (the
  menu system's item draw, `FUN_00259588`, whose menus the arcade does not open, 4.6), `%C` in `FUN_00304c08` (ARENASEL, below)
  and `FUN_00192bc8`'s `sprintf` buffers (no reference).  So `%i` is checked against the game by the stage names (STGNAME draws
  through `FUN_00190a00`: their widths and window shots below; the RANDOM box's body, through `FUN_00190ce8`, meets no conversion);
  `%d` `%s` `%c` `%D` `%F` `%@` `%C` stay the Japanese board's (out of the
  port's scope) and the dead code's, ported from the code [corrected: earlier "checked only by code"].
* **Drawing** (`FUN_00138080` from the pen state, `FUN_00138268` centred, `FUN_00137b80` / `FUN_00137de8` at a position with
  the scale nibbles): the glyphs, then `FUN_001377e8` makes eight copies offset by +-1.07 x scale on x and y with the colour
  word reduced to its alpha (black); `FUN_00138080` / `FUN_00138268` draw copies 0 .. 3 (the diagonals), `FUN_00137b80` /
  `FUN_00137de8` all eight.  `FUN_001389f0` sends each page's glyphs as sprites (TEX1 0x61: bilinear) with RGBAQ = (colour + 1)
  / 2 a channel (`PADDUH` / `PSRLH`; the GS modulates the texel by it over 0x80) and the blend of 0x399958[+0x2c] (`$b`);
  `FUN_0010dcc0` puts every packet at the head of its bucket 0x1ff2, so the copies, sent after the glyphs, are drawn under
  them.  A sprite is the glyph's width + 1 by its height + 1 from the pen.  **Centred** (`FUN_00138268`): laid out from (0, 0),
  every glyph moved by (x - int((width + 1.25) / 2), y - int((height + 20 x scale + 1.25) / 2)) and truncated to whole pixels.
* **State** (`FUN_00136c48`, the reset of `FUN_00190990`): scale 1, colour 0xffffffff, proportional, blend 0, the saved pen
  (`DAT_004e5430` / `5434`) at 0; `FUN_00190990` then sets `#C` 0xffe0e0e0 on both engines, the second engine off and the line
  height 20 (`FUN_001908c0`; `FUN_00190920` returns it, or a measured line's height + `DAT_003dcebc` while it is negative).
  The text helpers split a text at `\n` (`FUN_00191840`) and draw each line: `FUN_00190a00` left-aligned (`#X#Y` and the line
  through `FUN_001385e8`), `FUN_00190ce8` centred (`FUN_00138658`), `FUN_00191448` centred across on its own width;
  `FUN_00191328` measures (the widest line's pen end, `FUN_001375c8`, and the lines' heights).
* **Checked against the game** (2026-11-27) [C capture]: the Japanese board registers only the Japanese bank, so
  `sc3_text_get` finds no English text; written through PINE, the English table's pointer in the bank table (B03 `0x3dd120` +
  4 (16 + 6) = `0x41e768`, `FUN_00191a20`'s slots, `04` 4.1) and the language bytes `DAT_00398f66` / `DAT_0041983c` /
  `DAT_00419840` = 1 make the select draw the English texts.  In training's stage select the widths `STGNAME` +0x8c (its
  measure, `FUN_00191328` at scale 1) of all 18 named stages equal the port's `KanjiFont.measure` to the pixel (128 .. 343 px;
  `tests/test_kanji_font.gd` `STAGE_NAME_WIDTHS`), so the single-byte path's advance, gaps and space are the game's at scale 1,
  where the pen stays whole (the advance truncated, the gaps 3 / 2); the window shots `work/captures/stage_name_shots*` show
  the names sliding in, then going to the corner (32, 200) once the stage has loaded (`04` 2.2.2 "The stage name").  **The
  float pen at a fractional scale**: the English body of the fighter RANDOM box (`0x600017c`, 299 px measured) is fitted to
  250 px, x scale 0.836, so its gaps are 2.51 / 1.67 px; in a window shot of training's select (the timer task, vtable
  0x4b4f88, held at 40 s through its `+0x60`; `random_fighter_2.png`) its first line's ink spans 761 of the box's 824 window
  pixels, 236.9 of the box's 256.5 units, and in the port's render 475 of 513, 237.5 units; an integer pen
  (`int(pen + step)` each glyph) ends that line about 10 units earlier, so the game keeps the pen fractional as the code reads.

`tools/kanji_font.py` exports the two pages, the metrics and the executable's tables as `select/kanji_font.glb`
(`extras.sc3_kanji_font`; `convert.py` with the executable next to `root.olk`); the remake draws it with `engine/kanji_font.gd`
(`KanjiFont`: the single-byte path, the centring, the four copies; `tests/test_kanji_font.gd`, `tools/test_kanji_font.py`).

### 4.4 The battle HUD (2026-11-22, layout and motion 2026-11-23) [C code + data; B03 addresses; the Legend mode's HUD laid over the game's
window pictures of runs on both sides, 2026-12-25: `work/captures`, eight battles each, the places and colours the same by eye]

**The sprite pack** [C code + data]: the HUD draws from a2/0005 chunk 3 (its chunk name is ライフバー, "life bar"), which the
boot code loads once into the resident pool `DAT_0041aa24` (`sc3_load_olk_slot(.., 3, 5, ..)` in `FUN_001d4168`); every HUD part
takes it with `sc3_container_chunk(DAT_0041aa24, 3, ..)`, and a sprite's frame byte `+0x68` is the texture index + 1.  The
19 textures: 0 (384 x 32) the bar frame with the round gems at its right end, 1 (56 x 64) the crescent end and the colour strips
of the life fill, 2 (64 x 64) a burst, 3 (128 x 128) a 4 x 4 smoke sheet, 4 (128 x 128) a glow, 5 .. 11 the chess pieces of the
trophy count (pawn .. king), 12 .. 14 three medals (orange, blue, green), 15 .. 18 (16 x 16) dots (grey, red, blue, white).

**The tree** [C code]: scene 8's init (`sc3_scene08_init_battle` 0x1a7178) creates the controller (class 0x4bb608, update
0x2df628), stores it in `DAT_00422d64`, calls `FUN_002df1e0(hud, mode == 0x12)` and hides it with `FUN_002df9c8(hud, 0)`.
`FUN_002df1e0` sets the two anchors, the top one (320 + `DAT_0043793c`, 36 + `DAT_00437940`) and the bottom one
(320 + `DAT_00437944`, 416 + `DAT_00437948`), and builds the children; `FUN_002df680` lays them out:

| task | init / draw | what it shows |
|---|---|---|
| `Tex` | class 0x4bb7b8 (0x2da6f8 / 0x2da760) | holds the pack |
| `Frame` | `FUN_002da7b0` / `FUN_002da9e0` | the frame of both bars: three mirrored passes (below) |
| `Life` x 2 | `FUN_002dabf0(side)` | the life fill and its chips (below) |
| `Point` x 2 | `FUN_002dd020(side, alt)` | the round marks |
| `Timer` | `FUN_002dcb10` / `FUN_002dcb30` (class 0x4bb6f8) | the round clock |
| `Name` x 2 | `FUN_002ddcf8` / `FUN_002ddd20` | the fighter's name |
| `Trophy` x 2 | `FUN_002de120` / `FUN_002de370` | a win count with its chess piece |
| `Karman` x 2 | `FUN_002de5e8` / `FUN_002de890`, `FUN_002dec28` | the Legend panel, with a `Trophy` child `PK` |

The Legend bout's bonus texts (`KARMANBO`, `06` 12.2) and its skill displays (`DispSkEx`, `DispSkil`, `06` 12.1) are tasks of their own.

`FUN_002df9c8(hud, on)` shows or hides the whole set (`+0x9c` and the children's flags 0x300 / 0x302 / 0x30b); the controller's
update `FUN_002df628` waits for the battle's state word `FUN_001997d0(0x419754)`.

**The HUD flag** `DAT_00419818` [C code, 2026-11-23; C capture for the attract bouts]: the life bars are fed and the HUD shown
while it is set.  Phase 1's frame 0 (`FUN_001aa910`) sets it when the battle kind `DAT_0041971c` and the result lock
`DAT_0041974c` are both 0; `FUN_001aa140` (before phase 0x1d) and `FUN_001ac068` (its frame 0, phase 2 at frame 50) set it on the
lock alone; the frames 0 of phases 5, 6, 7 and of `FUN_001ae378` and `FUN_001aa140` clear it.  The attract bouts (kinds 1 / 2)
never show it: it reads 0 throughout `motion_world2.json` and `motion_attract3.json`.

**The sprites** [C code, 2026-11-23]: every part draws through the generic sprite routine `FUN_00110128` (the draw table
0x392028 by the task's `+0xc & 0x1f`) on a 0x50-byte record: point `+0 / +4` plus offset `+0x10 / +0x14`, RGBA `+0x20 .. +0x2c`,
size `+0x30 / +0x34`, priority `-(+0x38)`, turn `+0x3c` [L: turns], scale `+0x40 / +0x44`, flags `+0x4a`, U flip `+0x4d`.  The
anchor is `flags >> 4 & 3`: 1 a rectangle from the point right and down, 2 from the point left and down (`x - w .. x`), 0 / 3
centred with the size as the half extent (`p - size .. p + size + 1`).  UVs are in units of the texture's GS size (its width
and height rounded up to a power of two: texture 0 is 512 wide).  Parts draw upward by priority (frame and marks 0.3, life
0.5, chips 0.7, glow and burst 0.9; the system font's text over them); one part's sprites go out in the order drawn
(`FUN_0010ee48` appends the packets, `TEST_2` = ZTST always), ALPHA 0x44 blends and 0x48 adds [L: the GS ALPHA words].
**The frame** (`FUN_002da7b0` / `FUN_002da9e0`): two sprites, the right one with anchor 1, the left one with anchor 2 and the U
flipped, in three passes from the top anchor: texture 1 u 1/64 .. 0.734, offset (0, -30), 46 x 64 (the crest); texture 0 u 0 ..
0.533, offset (+-38, -25), 273 x 32 (the bars' frames); texture 0 u 0.537 .. 0.637, offset (+-240, 5), 54 x 32 (their ends).

**The life bar** [C code]: `FUN_001ddc58` feeds both bars once a frame while `DAT_00419818` is set, `FUN_002dfca0(hud, side,
bar / 240, DAT_00523738[side])` with the fighter's displayed bar `+0x3a18` (`06` 8.0.9 `sc3_life_update`: it drops to the life at once or climbs back,
and the kind word `DAT_00523738 + 4 side` (a word a side: `sw` at 0x1e54b4) comes from the low bit of `+0x3a1c`).  The bits `+0x3a1c` live one frame: the battle
scene's update `0x1a73b8` [B03 `FUN_001a73f8`] starts with `FUN_001eadc8` [B03 `FUN_001ea8e0`] on both fighters' life blocks `+0x39e0`, which sets `+0x3a1c` to 0
(and colours the bar under the console's battle rule 0x53, `FUN_002db570`) [C code; C capture `ai_standard1.json`: a hit's bit 1 at the end of one frame, 0 at the
end of the next; port `HitReact.clear_hud_bits`, 2026-12-12: before, the port never cleared them].  A ring out sets bit 0 and empties the loser's bar on phase 3's
frame 0 (`07` 6.6, `FUN_001e5cd8`), so the feed breaks the rest off as a jolting chip (below).  The fill is a strip of
four vertices (texture 1, u 0.78125, v 0.625 .. 0.8125), `214 x rate` pixels long from 55.5 px off the centre and 8 px above the
anchor, slanted: top (12, 0) .. (214 r + 12, 0), bottom (0, 12) .. (214 r, 12); side 0 (P1) grows to the left (`FUN_002db028`, the
plain setter; `FUN_002db0a0` the per-frame one).  A drop (new rate below the old) leaves a chip of the lost length, by kind: **3**
spawns a falling piece of the lost length plus the stored length `+0x13c` (then 0); **2** adds the loss to `+0x13c` and starts a
combo chip of the stored length (below).  `FUN_002db0a0` overrides the word: 3 while the fighter is in one of the states `+0x2384`, `+0x23b1`,
`+0x25cc == 0x1a`, `+0x2594`; then by `FUN_001eaa40(+0x39e0)` (the lowest set bit of `+0x3a1c` among bits 0 .. 8, 8 with none) 3 for
bit 0 or 3, 0 (no chip) for 4 .. 8.
**The falling chip** (`FUN_002db2e8`, update `FUN_002dbb28`, draw `FUN_002dbd00`) [C code, 2026-11-23]: a strip of texture 1 (u 0.765625
.. 0.859375, v 0.625 .. 0.8125), colour (0.984, 0.203, 0.175), from the bar's new end (anchor x +- (55.5 + 214 r), anchor y + 4)
with the vertices (12, -12), (L + 12, -12), (0, 0), (L, 0) (mirrored for side 0).  Each frame t += 0.05, vy += 0.02 t, y += vy,
alpha `1 - 0.0256 t^4` (it ends below 0: 50 frames), a counter n + 1.  Its motion `+0xc8` is taken from the fighter at the spawn:
4 (a plain fall), 0xe unless the lowest hit bit is 1 or for a guard break (`+0x25cc` 0x1a), 7 for `+0x2383`, 6 for `+0x2390`, 0xe
for `+0x23b1` / `+0x2384`, 0xd for bit 0, 4 again while `+0x2594`.  6 starts with vy -2 and each frame turns by `t x 0.002 / (L x 0.05)`,
moves 1 px outward and adds 0.1 to vy; 0xd / 0xe and a fighter with `+0x3a68 >= 2` shake: on even counters y -+ 8 / (24 t^2 + 1)
(minus when n & 3 is 0); 7 slides (6 - 6 / (32 t^2 + 1)) inward and down.  The kinds other than 0, 0xd and 0xe add a burst (class
0x4bb5d8, texture 2, additive, priority 0.9): the vertices (-24 s, 33), (76 s, 18), (-24 s, -14), (26 s, -37), each coordinate
jittered by 6 r - 3, 5 frames at alpha counter x 0.2; and while 3 t < 1 two white lines from (x0 - 6 s, y0 + 6) to the point
3 t of the way from (x0 + 18 s, y0 - 18) to there, the second 1 px outward (`FUN_001227a0`, 0x44).
**The combo chip** (kind 2: `FUN_002dc108`, update `FUN_002dc718`, vertices `FUN_002dca90` / `FUN_002dca10`) [C code, 2026-11-24;
corrected: earlier "shrinks back after 90 frames"]: a strip with the fill's UVs (texture 1, u 0.78125, v 0.625 .. 0.8125) in the chip
colour (0.984, 0.203, 0.175), priority 0.5, from the bar's new end (as the falling chip's) with the vertices (12, -12), (L + 12, -12),
(0, 0), (L, 0) (mirrored for side 0), L the stored length `+0x13c`.  Each kind-2 drop starts a new one; a chip whose length is no
longer the stored length (a newer drop, or a kind-3 chip that took it) ends at once, so only the newest lives.  Each frame: once the
fighter's hit counter `+0x3a58` (`09` 1) is 0, or once 90 frames have been counted while its life `+0x3a0c` is below the KO line
`+0x3a14`, it starts to shrink (k = 0.5, the stored length 0, the vertices' alpha 0.6, the shake reset), then k += 0.15 a frame; the
drawn length is `(1 - 0.0256 k^3) L`, so it ends on the 20th frame after.  t += 0.05; while the fighter's `+0x3a68` is above 1 its
far end shakes as the falling chip (on even counters (L + 12, -12) and (L, 0) move by -+ 8 / (24 t^2 + 1), minus when n & 3 is 0,
back on odd ones).  Its start adds a smoke (class 0x4bb5a8, update `FUN_0038b0d0`): two additive sprites of texture 3 (the 4 x 4
sheet, the cell by the frame from the UV table 0x43a120), half size 20 x 20, priority 0.9, at the chip's point each jittered by
6 r - 3, the second 12 px outward and 12 up; each frame both move 5 px outward, the first 1 px down, the second 1 up; 7 frames.
**The colour**: `FUN_001ea6c0(fighter + 0x39e0)` [C code, 2026-11-23]: by the life per 240 `+0x3a00` between the thresholds 1.0, 1.2,
1.41, 1.62, 1.83, 2.04, 2.25, 2.5 (0x4c4738; strictly between two, 0 at exactly 1.0 or at a threshold, 7 above 2.5) it interpolates
the RGB table 0x429f90 (0, 230, 0), (48, 192, 144), (32, 32, 255), (32, 128, 240), (128, 160, 192), (176, 192, 224), (240, 240, 248),
(240, 240, 248) / 255 with alpha 1, extrapolating the first pair below 1.0 (and past a threshold value itself), and passes it to the
side's bar (`FUN_002dafb8`, sides below 2).  `FUN_002dfb50(hue, sat)` turns (hue mod 6, sat, value 0.9, alpha 1) into RGB
(`FUN_0011aed0`); a negative hue gives grey (saturation 0).  The bars start at (0, 0.86).  `FUN_001ea5b8` (a hue from the life-rate
block's `param[8]`, base 2.0, 0.7 in Legend; -1 when `param[9]` is 0) has no caller [C code; corrected 2026-11-23: earlier listed as a
driver]; `FUN_001ea8e0` is the battle rules' flash (`06` 8.0.9, applied through `FUN_002dafb8`).  In Legend (mode 0x1b) under 10 s
the timer re-applies both gradients and, in the red half of its blink, gives the trailing side's bar hue 0.375, saturation 1: the
human's side when the human's `+0x3a0c x +0x3a00` (`DAT_004197d0`) is below the computer's (`DAT_004197cc`), else the computer's
(the side byte `+0x22c0` of the fighter with the smaller product) [C code, disassembly; corrected 2026-11-24: earlier "the leading
side's", with the side bytes `DAT_00419715` / `DAT_00419716` swapped: 0x419715 is the computer's side, 0x419716 the human's
(`FUN_001af708`, A10 0x1af6c8)].

**The round marks** (`Point`) [C code]: `+0x104` the marks to show (the rounds to win; above 8 one mark in the modes 1, 3, 0xb,
0xd, 0x12, 0x19, 0x1a: `FUN_001b1060`), `+0x108` the rounds won; mark i is an 18 x 32 sprite at (anchor x +- (40 + 20 i), anchor
y + 5) (anchor 2 and the U flipped for P1, anchor 1 for P2), 16.072 apart instead under `FUN_0012cfb8` (the OSD screen type 16:9,
`FUN_00366c28` = 2), with the gem UVs of texture 0: u 0.6640625 .. 0.69921875 red for a round won, 0.69921875 .. 0.734375 grey.
`sc3_add_round_win` (0x1e5860) adds n to the rounds-won word `+0x39c8` and calls `FUN_002dfc40` once per round added; for a
negative n it calls `FUN_002dd940(point, the new word)` instead (won = the word, not capped at the marks, and t 0; the side's
point, the other side's when `+0x85` is set).  `FUN_002dfc40` with `+0x85` clear runs `FUN_002dd968` (won + 1, at most the
marks, and a glow whenever the marks are above 0: past the marks too, at the last mark, as training's wins go on) and
`FUN_002ddc60` (`+0x16c` t = 1); with `+0x85` set only `FUN_002ddc60` on the other side's point [C code, B03].  While t > 0 the
mark `won - 1` is drawn red at alpha `clamp(0.15 t)`, then grey over it at full alpha, and t goes on a frame (`FUN_002dd310`):
both gems are opaque discs, so the newest one shows grey until t returns to 0 (`FUN_002dd8f0`, when the HUD is shown or hidden
[L]) [C code; L on screen].  **The glow** (`FUN_002dd968`, update `FUN_0038b190`): two sprites of texture 4 (additive, anchor 0,
priority 0.9, the U flipped for P1) centred at (anchor x +- (49 + 20 (won - 1)), 57), colours (0.75, 0.75, 1) and (1, 0.25, 0.25),
turning t / 75 and -t / 110; with f = min(t / 5, 1), below frame 60 the alpha is `(0.6 - 0.25 cos(t / 60)) f` (cos in turns) and
the half size 120 x alpha; later the half size `min(60 a + 20, 120 a + 2 (t - 60))` with the alpha of the frame before and the
alpha `0.475 - 0.125 cos(t / 60)`; it ends after 300 frames.  Mode 0x12's alternative draws digits from a 512 x 256 atlas of 24 x 32 cells (`FUN_002dcf90`; codes from
`FUN_002dcf08`, tables 0x480320 / 0x480360 / 0x480358) [C code; mode 0x12 is never stored in the arcade, `03` 2.3].
**The timer**: the round clock `DAT_00419794` (set by the phases 1 / 2 and `sc3_timer_reset`) in the system font (4.1), formats
`$l#z#M%d` / `#X#Y#z#A#M%d`, scale (0.5, 0.65) (0.4 wide above 99, capped at 999) with the letter spacing `#M` -5, the infinity
glyphs 0x90 / 0x91 at (0.8, 0.55) for a negative clock, at (320 - w / 2, 33 - h / 2 + 2) with the HUD alpha (`$b1`), while
`+0x60` is set.  Colour code 0xe; at exactly 10 s the blink phase `+0x2c` returns to 0, and under 10 s the code is 2 (red)
while the sine (in turns) of the phase is not negative, the phase then advancing by (10 - t) / 60 a frame [C code, 2026-11-23].
**The name**: set at the round start (`FUN_001b1168` -> `FUN_002de0c0(task, id, costume)`, the profile's upper-case name
`sc3_profile_name_upper`, or the Legend character's), drawn with `$s$c14$P1$z0.7/1.1%s` squeezed to at most 105.7 px, at
x = 320 - 244 (P1) or 320 + 246 - width (P2), 9 px below the top anchor (colour code 14, proportional), over two bars
(`FUN_00123a60`): (x, 43 + 0.6 h) w x 0.2 h in 0xcccc3030 and (x, 43 + 0.5 h - 1) w x 0.1 h in 0x80cc3030, see-through: `FUN_001234e0`
makes the alpha byte a (a + 1) >> 1 of the GS's 0x80, so 0.8 and 0.5 [C code; C picture, `states_skills`: 0.75 .. 0.8 of the lower bar over two backgrounds;
corrected 2026-12-25: "both opaque" [L], and the port drew them so]; mode 0xf shows no name.
**The trophy count**: `+0x104` (at most 999) at (320 -/+ 280, 416) with the chess piece `FUN_002da6a0`: texture 5 below 3,
6 for 3 .. 4, 7 for 5 .. 9, 8 for 10 .. 24, 9 for 25 .. 49, 10 for 50 .. 99, 11 from 100; `FUN_001e5aa8` feeds it through
`FUN_002dfd38` / 68 / 70 / 98 [C code].  **It is the versus champion's win streak** [C code, 2026-11-22; corrected: earlier
"which mode shows it is open"]: the fighter's versus record `+0x51e8` (40 bytes: `+0` the wins, `+6` the streak, `+8` the ids of the
last 32 beaten opponents, newest first; `FUN_001e59c0` adds a win, `sc3_round_end_decide` calls it for the versus winner) is fed by
the round set-up `FUN_001b1168` for the incumbent `DAT_004197d4` (`FUN_001e5ba8` -> `FUN_001e5aa8(f, f + 0x51e8)`) in the modes 1, 3,
0xb, 0xd, 0x12, 0x19, 0x1a and 0x1b (after `FUN_00300200` in 0x1b) [C code, 2026-11-24; corrected: earlier "the modes 1 / 0xd / 0x1a /
0x1b"], so a champion keeps showing it in the game it resumes; nothing is fed without an incumbent.  `FUN_001e5aa8` sets both counts
to 0, then on the fighter's side (`+0x22c0`) loops over the first min(streak, 7) listed ids with `FUN_002dfd70`, which writes the same
count word `+0x104`, and then writes the streak `+0x51ee` over it (`FUN_002dfd98`): the list never shows [C code, 2026-11-24;
earlier open].  A count of 0 hides the piece and the number.  The number is drawn in the medium system font (`$m$b1#z#M%d`
measured at scale 0.8 x 1 with the letter spacing -1 from the reset state, colour code 8 `$m$b1#c`, `#X#Y#z#A#M%d` at alpha 1;
0.6428 wide under a 16:9 OSD) beside the piece on its inner side (P1's from x 320 - 263, P2's ending at 320 + 263), its bottom
on the piece's (y 416 + 20 + 1).  `FUN_002de2f8` shows the piece with the HUD (`+0x110`), never in
mode 0xf, and in the modes 3 / 0x19 also on the match code `DAT_0041970e` 0xe outside the replay state 3 (`DAT_00419748`).  The
credit overlay's `CHAMPION` line counts the wins `+0`.  The versus loser's record is cleared (`FUN_001e5980`), an interrupted
champion's only its streak and list (`FUN_001e59a0`); the continue (`FUN_0019ea20`) clears it too.
**The Legend panel** (`Karman`, mode 0x1b only) [C code]: `Lv. %d` (`FUN_003004d8`), eight battle dots (texture frame 0x10 grey
for a battle to come, 0x11 / 0x12 red / blue for a battle won / lost [C code; C picture 2026-12-25: the port had them swapped], by its record's `+0x10`, 0x13 white and blinking for the current
one), the medal 12 .. 14 by `DAT_0041a1f0` 1 .. 3 (the Legend boss of the run), and its `PK` trophy (`FUN_00300468(1)`).
Its layout [C code, 2026-11-24; `FUN_002de5e8` / `FUN_002de890` / `FUN_002dec28`]: the panel's point is the bottom anchor -/+ 280
and 335 up, (40 / 600, 81).  Both sides draw a band under the bar (`FUN_00124f60`, an untextured 6-vertex strip, ALPHA 0x44) from
the screen's edge over y 79 .. 88, black at alpha 0x90 up to 135 px from the edge and fading out by 175 px (the words
`DAT_004d8470`), on the computer's side (`DAT_00419715`) red / blue / green (`0xcc0000a5`, `0xcca56000`, `0xcc00a500`) for the ranks
1 / 2 / 3, and `Lv. %d` in the medium font as the trophy's number (format `$m$b1#z#MLv. %d`, colour code 8) 37 px inward of the
point and its bottom 9 below (P2's right-aligned): the run's level on the human's side, the record's on the computer's.  The
computer's side then draws the medal of the ranks 1 .. 3 (texture 11 + rank, half size 16 x 32, centred on the point) and, for the
ranks 1 .. 4, its `PK` trophy with the record's wins.  The other side draws the eight dots (16 x 16, centred): dot i at the point
+ ((12 i - 19) outward, -13), from i = 4 also 54 px back inward and at y -1 (the second row); the current battle `DAT_00419720 - 1`
first in white (0x13) at the alpha `0.55 - 0.25 cos(t x 0.0125)` (t `+0x28` counts the frames of the mode, 0 in phase 1; cos in
turns), then its grey dot over it (both opaque: the white shows through the dot's edge), until phase 3's frame 2, from which the
current battle counts as done; a done battle is red with the human's battle slot `+0x4800 + 0x8c i` 0 (won) and blue otherwise [C code: the
slot's word is the rounds lost, +0x80 of the battle's record: FUN_002fc410 [B03 0x2fbe50] adds one to the loser's at phase 3's frame 0
(phase and phase time 0 of the 64-bit pair DAT_00419d28 / DAT_00419d2c), to nobody's on a draw (DAT_00419d1a = -1: both draws words +0x84), so
the dot is red unless the human lost the round, a draw included].  At phase 3's frame 2 the human's panel starts a glow on the current dot (class 0x4bb548, update
`FUN_0038b368`): two additive sprites of texture 4 turning t / 75 and -t / 110, colours (0.75, 0.75, 1) / (1, 0.25, 0.25) for a
slot of 0 and (0.25, 0.25, 1) / (1, 0.65, 0.65) otherwise; below frame 60 the alpha `(0.5 - 0.25 cos(t / 60)) min(t / 5, 1)` and the
half size 60 a + 15, later the half size `0.7 x 60 a + 19.5` with the alpha before and the alpha `0.375 - 0.125 cos(t / 60)`; it ends
with phase 3 or after 300 frames.  The computer's name is the record's (`FUN_002de0c0` -> `FUN_002ffac8`, the ranks 1 .. 4).
**The credit overlay** `sc3_hud_credit_prompts` (0x19d998) is not a HUD task; it is drawn every frame by the scene and is in
`03` 2.4.

**In the remake** `remake/viewer/bout_hud.gd` (`BoutHud`, on `hud.glb` from `tools/convert.py`) draws the frame, the life bars with
their colour and the Legend flash, the falling chips with their burst and slash, the round marks and the glow, the timer and the
names in the 640 x 448 frame on a centred 4:3 picture, stepped once a game frame after the round; a bare bout starts round 1
in phase 2 and sets the flag there (`RoundFlow.skip_intro`), a game's bout runs the battle start's phases 6 / 7 / 1 (`03` 2.4.1).
Since 2026-11-24 also the combo chip of kind 2 with its smoke, the `Trophy` counts (`RoundFlow.trophy`, fed by `RoundFlow.trophy_feed`
in the round set-up and at a versus match's end, `RoundFlow._versus_end`, on the records `Bout.set_versus` writes from the flow's
`GameFlow.versus`, `VersusRecord.write` / `add_win_at` / `clear_at`) and the `Karman` panel with the record's name (`BoutHud.legend`
from `LegendFlow.hud_panel`); the Legend flash goes to the trailing side.  The dot of the current battle takes the bout's winner for
the slot `+0x4800` [L].  The slide in / out has no caller and the swapped sides `+0x85` are mode 0x12's (`FUN_002df1e0`'s argument,
`mode == 0x12`), never set in the arcade (`03` 2.3): not ported.  `tests/test_bout_hud.gd` checks the layout, the colours, the
timer, the chip kinds and lives, the combo chip, the marks, the glow, the flag, the Legend flash, the trophies, the versus records
and the panel.

The `Frame` has no animation of its own: its draw writes constants alone [C code, 2026-12-25].  The HUD's slide in / out (`FUN_002df860` / `FUN_002df8f8`, `FUN_002dfa78`) has no
caller [C code, 2026-11-24].

### 4.5 The battle's big texts (2026-11-24) [C code; B03 addresses (A10 = B03 + 0x4e8 in the 0x1f0000 module, data + 0x600)]

The round call, the K.O. texts and the results are tasks of the 0x1f0000 module, children of the battle task, drawn with the
system fonts (4.1) and additive sprites of the battle's effect set (a2/0000).

**The scheduler** `sc3_task_run` [B03 0x128500] [C code]: each frame it walks the task list in order (depth first, a parent before
its children).  A task asleep (+0x25 = 5) skips its method while its counter +0x26 is above 0; otherwise the state +0xe runs: 2
sets +0x24 and runs the init, then the step in the same visit unless the init set +0x25 = 1; 3 the step; 4 ends it.  The counter
then moves one nearer 0 (asleep too), and +0x25 ends the task: 1 / 3 now, 2 without children, 4 when the counter reaches 0; an
ended task draws nothing.  Then, once inited, the class's draw (vtable +0x24, when +0x32 is set) and the type's (DAT_00392028[flags
& 0x1f], type 6 the sprites).  `sc3_task_create(parent, flags, priority, ...)` puts the child one level below its parent right
after it, or, when the parent has children, after the following tasks deeper than the child or at its depth with a priority up to
its own; +0x33 keeps the parent's child count before it.  A task made during a visit after the current one is visited in the same
frame.  The memory starts at zero.

**The sprites** (type 6, `FUN_001f2650(x, y, half w, half h, task, count, texture, grid, colour)`, flags 0x306, GS ALPHA 0x48
additive) [C code]: `count` entries of 0x50 bytes at +0x70: the position, an offset (+0x10), the colour (+0x20, floats, 1 = 0x80,
each byte min(int(c x 128), 255)), the half size (+0x30), a size factor (+0x38, negative becomes 1), the turn (+0x3c), the scale
(+0x40), the UV cell (+0x48) and the UV order (+0x4d).  `FUN_001106c0` draws each visible one as a quad of half size x scale (the
height x 1.1, DAT_00391fa0) turned by its turn about position + offset, its UVs a cell of the 4 x 4 grid 0x43a120 (u = (n % 4) / 4,
v = (n / 4) / 4) or the whole texture 0x439f60, the corners [top left, top right, bottom left, bottom right] in the order 0 as is,
1 mirrored across, 2 up and down, 3 both.  They are linked in mode 2 (the object's +0x5a, `FUN_00110c58`): the depth is minus the
entry's +0x38, the creating task's view +0x5c (`FUN_001f2650`), 1.0 from `FUN_0012c988`, so the ordering-table entry 0x1ffe, over
every text run (0x1ff3 .. 0x1ff6), a later quad drawn first (the packets are prepended) [C code, 2026-11-24; corrected: "[H] behind
the texts" before; the view's +0x5c not read live].  NEW CHALLENGER's triangles (draw context 3, `FUN_00120990`) take 0x1fea ..
0x1ff6 and draw behind its text of priority 4, as they are linked after it [C code].
Their steps copy entry 0 to entry 1 (a trail) before moving entry 0.

**The round call** `FUN_001f61d8` [B03 0x1f5cf0], from phase 1's frame 0 (`sc3_phase1_round_intro` [B03 0x1aa910]) when the
attract's sub-mode DAT_00419d1c, the result lock and mode 7 are clear (mode 0x12 calls its own FUN_001f6050 [B03]) [C code]:

| Case (in order) | Text | System sound |
|---|---|---|
| the extra battle (DAT_00419d0f) | EXTRA BATTLE (0xc0) | 0x33 |
| the sudden death (DAT_0041a6f4) | SUDDEN DEATH (0xdb) | 0xd |
| the final round (FUN_001a1e18(0): never in the modes 6 / 8, Legend past its battle 7, else both sides one win short) | FINAL BATTLE (0xa5) | 0xc |
| else | `BATTLE %d` (0xc2; mode 8: BATTLE, 0xa4) with n the round's copy DAT_00419d22 (Legend: the battle DAT_00419d20), at most 99 | 0, then the number's entries (`FUN_0027c568(n, 0x24)`, 5.3) outside mode 8 |

DAT_00419d22 is the round DAT_0041a6c8's copy (the battle set-up FUN_001a8b50 and the next round's FUN_001aef60 [B03]).  The
round task (class 0x4b2cf0) sleeps 9 visits (x DAT_00398f74, the frame-time scale) and the system sound 0xe follows 80 frames
later.  Its init (FUN_001f5800) kerns the text and makes an invisible plate (prio 9) and the text task (0x4b2f60, prio 3, y
150); its step counts its time t and makes FIGHT!! (0xa6, class 0x4b2e40, prio 4, y 226) once t passes 60; past 122 it sets
its word +0x50 (the texts fade out over 18 frames) and ends when only the plate is left.  The text task comes in over 48 frames
(+0x84) with two sweeping lights (tex 3 on the grid, tex 6) crossing from x -95.55 to 735.55 by +0x84 / 0.35; at 0.16 the red
streak (640 x 183.75, opening from a line, through the grid's cells) and the glow (0x4b2e70), which is the drawn text: asleep 2
visits, it flashes from twice white to white, grows by 0.0003 a frame up to 608 / the width, draws its shadow (colour code 0xc,
black at 0.7 x its alpha) swinging below, and sends echoes (0x4b2ea0: drifting right and slowing, growing, their green and blue
fading, alpha x 0.55 a frame) while it flashes and pairs flying left and right as it fades out.  FIGHT!! comes in over 40 frames
with its glow (0x4b2d20, from 0.06: zooming in from 1 by 0.00097 a frame to at most 16, its height lagging) and, from 0.16, four
flares (tex 6 rings sized by their place among the children), a ring (tex 3) and a bar and burst (tex 3, tex 7) easing to the
centre.  The text formats are `$l$P1#c%C#z$b1` (the text, colour code 8), `$l$P1#c%C#z$b2` (the echoes) and `$l$P1#c%C#z$b2$p3`
(FIGHT!!'s last echoes, on layer 3).

**The K.O. text** `FUN_001f6fd0` [B03 0x1f6ae8], from phase 3's frame 0 when DAT_00419d1c is clear (and from the phases 0x22 /
0x23's frame 0, their handler [B03 0x1aa5d0], which the arcade does not enter [L]) [C code]: its text and sound by the round
result's copy DAT_0041a6e8 (0: none):

| Result | 1 K.O. | 2 PERFECT | 3 RING OUT | 4 TIME'S UP | 5 / 6 | 7 | 8 | 9 | 10 DOUBLE K.O. | 11 |
|---|---|---|---|---|---|---|---|---|---|---|
| text (0x60000xx) | 0xab K.O.!! | 0xac PERFECT!! | 0xb9 RING OUT!! | 0xaa TIME'S UP!! | none | 0xab | 0xb9 | 0xb9 | 0xae DOUBLE K.O.!! | 0xb9 |
| sound | system 0xf | system 0x15 | system 0x13 | system 0x12 | the narrator's line 5 / 6 (streamed: FUN_00276d60) | none | none | system 0x13 | system 0x11 | system 0x13 |

The task lives 300 visits (+0x26 with +0x25 = 4), or 2 more once the phase changed; after 12 frames it makes the banner at
(320, 308) (268 when the battle rule 0x23 is on for either side, 240 in mode 7) with colour code 0xe.

**The banner** (class 0x4b2fc0, `FUN_001f2120` [B03 0x1f1c38]; text `$P1/<text>$P0$b0`): it zooms down in 12 frames from
(e8 + 5) times its size (3 for K.O., 0 for the results), two ghosts (blend 2) behind it; then it fades in over 20 frames with a
flash, grows by its rate up to 2 % (a text wider than 564.7 is cut to it), its shadow under it; once its owner's word is set (none
of the arcade's sets it) it fades out redder.

**The results** `FUN_001f6d10(1)` [B03 0x1f6828], from phase 5's frame 0 (`06` 2): the task ends the last one (DAT_0042b7ac) and
ends itself with the result lock or out of phase 5.  A draw (the result 10 .. 12, unless the match code 0xe / 0x13 / 0x14 names a
winner) starts the letters of DRAW (0xad, colour code 10, system sound 0x1a); else the winner's task (0x4b2cc0, `06` 2: WINS with
the winner's own bank entry 0 and the silent 0x18 in its 53rd or 68th visit, YOU WIN!! 0xdc with 0x16, YOU LOSE!! 0xdd with 0x17),
whose banner comes after the result task's 24 frames at (320, 340) (276 in the modes 3 / 0x19 with the match code 0xe), not in
mode 0xc.  The letters (class 0x4b2c30) split the kerned text into its letters (each with the codes before it, at most 0x16),
lay them out centred by their widths and make a banner for each every 4 frames from frame 12.  GAME OVER (`FUN_001f7c88` [B03],
0x14b, y 200, colour code 0xf, the narrator's line 2) is drawn by scene 0x10's set-up (`FUN_001ae5c8` [B03]).

**In the remake** `remake/engine/battle_text.gd` (`BattleText`: the scheduler and the classes; `RoundFlow` calls it at those
frames and plays its sounds) and `remake/viewer/battle_text_view.gd` (`BattleTextView`: the runs batched by blend, additive and
subtractive draws above alpha 1 drawn in ceil(alpha) passes, mixed ones cut to 1); the viewer's `--phase=1` starts a bare bout at
the round's intro.  `tests/test_battle_text.gd` checks the scheduler, the timelines, the sounds and the draw order.  The winner's
name is the profile record's hand-kerned one (`FUN_001f0b20`: the record table `PTR_DAT_0042a200`, 16 bytes a record, +0xc the
kerned name, by the id table `DAT_0042ae90`, 0x3e none -> the Legend name `FUN_002ffac8`; `tools/sys_font.py` exports the 0x80
ids' names into `select/sys_font.glb`, `SysFont.profile_name`) [C code, 2026-11-24].  Unreachable in the arcade, so not ported
[C code]: the result task's class draw in the modes 0x15 / 0x16 (B03 sets the game mode only to 1, 9, 0xd, 0x1a, 0x1b and the
dead 10: the mode select's table 0x4686c0, versus, the attract and the restores of a saved mode), the round call's name banner
(+0x6c, never set) and the K.O. text of the phases 0x22 / 0x23 (their handler `FUN_001aa5d0` is in the phase table, but no
`sc3_battle_set_phase` call and no reload's next phase names them).  GAME OVER runs in scene 0x10 on the flow's own `BattleText` without a bout
(`GameFlow.text`, drawn by the arcade's `BattleTextView`, its sounds through the flow's gate, 2026-11-24), over the scene's picture (`03` 2.4.1
"Scene 0x10's picture").  The letters equal the game's picture 68 frames into the scene (`work/captures/game_over/game_over.png`, a save state
of `tools/credit_capture.py --game-over --state`, whose scene task's count +0x28 is 69, the picture being the frame before's): 4 levels in
the median and 5 in the mean over the letters after the emulator's scaling, more in the frames beside it [C capture, 2026-12-25].

**NEW CHALLENGER!!** (2026-11-24) [C code; B03 addresses; C capture, 2026-12-25: `BattleText.ChallengerBanner` equals the task's words on the ten captured visits of `challenger1.json`, `test_battle_text.gd` with `SC3_CHALLENGER_CAPTURE`]: `FUN_001f87d8` creates the task (class
0x4b2bd0, a child of the running task) at a challenger's join: scene 8's window `FUN_001a88d8` at its frame 0, the mode select's
`sc3_modeselect_versus_join` (B03 0x293c08) at its frame 0, and the select's join `FUN_00261418`.
* **Init** `FUN_001f7f30`: the side is the incumbent `DAT_00419718` ^ 1 (0: the left edge, x 0; else the right, x 640), y 250;
  the text is `sprintf` (`FUN_0036f7a8`) of B03 0x4c73b0 (`$l#z#b#c#A%%C$P1/` NE W CHALLENGER!! hand-kerned `$P0$b0`, so `%%C`
  becomes `%C`), its width measured (`FUN_0011fa78`); it lives 180 visits on the select (scene 0xb), else 1200 (+0x26 with +0x25
  = 4).
* **Step** `FUN_001f8038`: t (+0x90) rises by 1/48 a frame (as floats 48 steps stay at 0.99999994, so t reaches 1 at the 49th), s
  (+0x94) by 1/18; the ribbon reaches 960 t pixels from the edge with the half height 26 t there and 26 f at its end, f = (sin(t / 4
  + 3/4 turns) + 1)^0.765 (`FUN_00100e58` / `FUN_00100d88`); the text's centre is 320 -+ (w / 2 + 320) sin(s / 4 + 1/4 turns)
  (side 0: from the left, past the edge), a trail +0xcc follows it by a quarter a frame; the middle vertex's share +0xbc steps
  1/30 a frame mod 1.
* **Draw** `FUN_001f8240`, at the text priority 4 (`#Z#p`): the blink is bit 2 of the frame count. Lit: palette 0xe and the colour
  (1.15, 1.1, 1.0); unlit: palette 7, (1.15, 1.05, 0.6). The text is drawn centred at (x, 250) with blend 1, alpha s and the scale
  pulse: its target 1.0125 unlit, 1 lit, smoothed by 0.3 a frame, and past 0.7 s (+0xe4 += `DAT_00398f6c`, the frame's 1/59.94 s)
  the excess over 1 dies away over 1.5 s.  A ghost follows at the trail's 3/4 plus x's 1/4, off by 256 d toward the edge, with
  blend 3 (subtractive) and alpha 0.6 t_last d (d = sin(u / 4 + 3/4 turns) + 1, u the seconds mod 1).  Then, in draw context 3,
  four Gouraud triangles (`FUN_00124bb8`, indices 0 1 3, 4 3 1, 1 2 4, 5 4 2 at B03 0x4c73f0) of six vertices: the edge (y 250 -+
  26 t), the middle vertex at the share +0xbc of the reach (halfway in height), the end (250 -+ 26 f), all in the colour (0.893,
  0.537, 0.433) with the alphas 0.325 t, 0.897 f and 0.325 f, blend 0x42 (Cd - Cs As): a dark band behind the text.
  `FUN_00124bb8` packs the colour x 255 and the alpha x 128 (`FUN_0011a9c8`), so the alphas are the GS's As as they stand.

The remake runs it on the flow's `BattleText` (`BattleText.ChallengerBanner`, `GameFlow._challenge_window` /
`_mode_select_join`), the triangles as `tri` draws of `BattleTextView` before the texts (the entries 0x1fea .. 0x1ff6, linked after the text's: "The sprites" above [C code]);
`tests/test_battle_text.gd` (`_challenger`) and `tests/test_versus.gd`.  The select's join (`FUN_00261418`: the select restarted
as a versus pick, `04` 2.2.2 "The side states") shows it for 180 visits (`GameFlow._select_join`, 2026-11-24).

### 4.6 The Legend screens (2026-11-24) [C code; B03 addresses; their states and words C capture where marked, their drawing renders]

The Legend run's own screens (`04` 2.2.2 "The run's rules" holds the rules; `03` 2.4.1 "The Legend run" the flow) are tasks drawn
with the system fonts (4.1), the window class (4.2), the results pack (`results_ui.glb`: sprite 0 the diamond, 2 the crown, 3 the
timer's frame) and the effect set a2/0000.  Ported: `remake/engine/legend_load.gd`, `load_help.gd`, `legend_result.gd`,
`legend_change.gd`, `sec_timer.gd`, `legend_summary.gd`; drawn by `remake/viewer/viewer.gd` (the load) and `remake/game/legend_flow.gd`
/ `results_view.gd` (the result screens, the summary).

**The load's intro** (mode 0x1b) [C code]: at the load counter's frame 0 (`FUN_001a7e70` case 2 [A10 0x1a7e30], beside the VS
set-up, `03` 2.4.1) `FUN_001a6b20` starts the task of class 0x4d74a8 (`FUN_002bb7e8`; vtable 0x4b6c20: init `FUN_002bc790`, update
`FUN_002bc998`, exit `FUN_002bc7b0`, draw `FUN_002bca18`) with each side's level (`FUN_003004d8(side != DAT_00419716)`: the run's,
the opponent's record's) and four stats (`FUN_002ff1d0`).  Its first update makes two **Diagrams** under itself (`FUN_002bb5f8`
while it is the current task; class 0x4d74a0, vtable 0x4b6f20: init `FUN_002c28a0`, update `FUN_002c2d50` (each crown shown at
a stat of 100 and more), draw `FUN_002c2da0`) at (200, 280) and (520, 280) at the scale 0.75 (`FUN_002c2ab8`): the diamond
(`FUN_002c28d8`, half 96 x the scale), the crowns (`FUN_002c2970`, half 16 at the scaled spots), the labels and the polygon.  The
task ends once the memory profile `DAT_00419702` leaves 2 (the load's end) [L: its Diagrams with it].  Its draw: "Lv." (0x6000066)
at (50, 324) and (370, 324), the levels ("%d") at x 96 and 416, each through `FUN_00190bd8` (black 3 pixels lower right, then
grey) after the reset and "$P1#F#Z" (proportional, font 1, depth 0.081), the numbers at "$P0".  It draws no "LEGEND MODE /
BATTLE n": BATTLE n is the credit overlay's word (`03` 2.4 "The credit overlay") [L for the watched run's text].
The intro's state (0 before its first update, 1 from the init, 2 from the first update), its levels and stats and its death at
the profile's change equal the game frame by frame on three battles [C capture `work/captures/legend_screens1.json`,
`tools/legend_capture.py`, `remake/tests/test_legend_screens.gd`] and on eight (`legend_screens2.json`, 2026-11-24; the help
windows of battles 1, 5 and 8 too).  A run that player 2 started has the human's level and stats on side 1, the computer's on side 0:
four battles of one equal the port too, their help windows, and BATTLE RESULT of the first three and the start of the fourth's
(`legend_player2.json`, 2026-12-25, which ends in it; no change screen) [C capture].

**The load's help windows** [C code]: the same branch starts a `helpwnd` (class 0x4c1c08): in mode 0x1b with the vtable 0x4bc4d8
(init `FUN_002fc588`, update `FUN_002fc780`), in mode 0x1a with 0x4bc3e8 (init `FUN_002f99c0`, update `FUN_002f9ab8`).  Both are a
window of `FUN_002c74b0` sized from its text (centring 2), style 3, anim 1, the medium font, proportional, centred across; once
closed the task ends when the window is hidden (vtable +0x4c).  The block's +0x80 is the side's pad (the pad table 0x398490 by the
first fighter's side `+0x22c0`), handed to the window's +0xac: only the content classes' slot +0x2b4 reads it (the lists
`FUN_0037a2a8`, `FUN_003878f0`, the held bits `FUN_00388878` / `FUN_00388970` -> +0x1d4, the repeat bits `FUN_00388b58` -> +0x1b4),
and the help window's text class (WinTex, vtable 0x4b9938) has the empty `0x3877c0` there, so it changes nothing on these windows
[C code, 2026-11-24; corrected: "[H] the text's colours" before].
* Legend: the text by the run's battle `DAT_0041a0dc`: 1 0x6000069, 5 0x600021f (VS LEGEND!!), 8 by `FUN_00301c10` (the EXP of the
  table's record of the run's fighter, `FUN_00300708` -> `FUN_002ffc08`, less the run's): below 1 0x600009e, below 100000
  0x60000a2 with the number, else 0x60000a3; other battles none.  Centred on (320, 192) and closed right after its creation
  (vtable +0x34: its tasks shrink away from their first step); phase 6's frame 0 (`DAT_00419728` and `DAT_0041972c` read as one
  double word) opens it when it has a text and restarts its count; it closes past 300 frames of phase 6, on a challenger
  (`DAT_0041974c`), outside mode 0x1b or in phase 7.  So the hint stands over the stage intro.  A window without a text is hidden
  from its first frame and its task dies six frames later, once the closing count ran out [C capture
  `work/captures/legend_screens1.json`, battles 2 and 3].
* Training: 0x6000045 with the time left `DAT_0041a0c0` ("%d seconds remaining", the START + lever legend), centred on (320,
  240), open at once; it closes past 300 frames, on a challenger, outside mode 0x1a or in phase 1.
* The select's training prompt (0x6000044 at (320, 192), 0xf0 frames or both picks, `FUN_002f9730` / `FUN_002f9820`) is a third
  `helpwnd`, ported with the select (`select/select_view_2d.gd`).

**BATTLE RESULT** (`RankKaBa`, class 0x4d7568, vtable 0x4b6cb0; phase 5's result manager `FUN_002bb758` kind 2; init
`FUN_002bf2a8`, states `FUN_002bf880`, update `FUN_002bfbc8`, draw `FUN_002c0ff8`) [C code].  It lies over the live victory scene:
`sc3_phase5_handler` [B03 0x1ade70] makes it at its frame 0, before the scene, and waits for it with every later frame [C capture,
`legend_screens2.json`: its timer has run once at the phase's time 0 and goes with the phase's; the next load, or the summary's
scene 0x36 after battle 8, comes right after its end].  Ported so (2026-12-25): `RoundFlow.on_result_task`, `LegendFlow.over_bout`
in the viewer's HUD layer, the battle scored at the scene's start [corrected: the port played the whole victory scene, then opened the
result over its last picture].  18 states with a timer and a Start
lock each (`FUN_002bf880`; 0: the rows slide in 50 frames, 2: the count 300, 4: the guide 600, 6: the points 1800, the windows'
states 0xa / 0xc 300 with a lock of 90 after a 50-frame slide out).  The title window "BATTLE RESULT" (0x60000d2, style 6, `FUN_002bcb90`); the 17 bonus rows
(`FUN_002c1290`, names `FUN_002fe538`) from y 93, 22 apart, one column at x 170 or two at x 16 and 336 past 8 rows, each sliding
from max(0, P x 1280 - (16 - i) x 40), its value right-aligned at x 286 and scaled to fit 68, over a black bar at 0.75; "No
Bonus" (0x6000024) centred on (320, 200) when the sum is 0; the Total Bonus line and value; TOTAL SOUL POINTS (0x6000025) at (64,
356) over its band, drawn only while the EXP is above 0 (`FUN_002c1b28`).  The count (state 2) adds trunc(sqrt(sum) / 10) x 10 a
frame (at least 10) with the global bank's sub-bank 0 entry 0x2b every fifth frame (5.3), all of it on Start; each level reached
shows LEVEL UP (EffeLeve `FUN_002bbb28`) and starts the **music line** `FUN_001b2d28(0x102)`: one task at a time (`DAT_00422d48`), the
music down to 0 over 60 frames, the narrator's line streamed on its sixth update (FUN_00276e48 [B03], 5.1 "The streams' levels"), the music back to 0.343 over 180 frames once its count reaches
the line's length (`DAT_00422b50`: 0x100 200, 0x101 240, 0x102 200).  The guide window "Strengthen Your Character" (0x6000034,
centred on (320, 248)) comes in battle 1 only.  The **status panel** (`FUN_002c1cf0`, sliding left by P x 640): "Lv." at (48, 88)
with the level, the run's name, Life / Attack with the skill grades (DispSkil), STATUS POINTS (0x6000032) and the pool; its draw
reads the level through `FUN_003004d8(0)`, which refreshes the run record's Lv from its EXP (so the next battle's pool,
`FUN_00300698`, counts from it).  The stats' list window (`FUN_002bf380`: type 4 over (48, 220, 224, 148), style 3, the cursor
sound on) with each value right-aligned at (204, 225 + 40 i), "+%d" in the small font at 0.75, blinking arrows (the vsync count &
8), the crowns (sprite 2 at (204, 225 + 40 i)), the sparks EffeStUp (a stat raised), the timer SecTimer at (320, 104) (20 s;
`sec_timer.gd`: class 0x4d81f8, the two digits in font 2 at 0.75, one second every 61 frames) on its frame (sprite 3 at (320,
110)) and the help box (`FUN_00252ed0`: the stat's text 0x600002e .. 31, the list's legend and the confirm or Start legend, 1 .. 3
lines from y 408 / 388 / 368).  **The help box's legends** [C code, 2026-11-27; B03 `FUN_00252ed0` and A10 0x2533b8 alike]: a switch
on the box's kind (+0xc, 1 .. 0xe) right-aligns its lines on x 616 (`FUN_00191328`'s width; the two lines of the kinds 1 / 4 / 6
share the wider one's x), on the texts' y or one or two lines (22) below it: 1 / 4 / 6 `$Q18$Q20 %s` and, one line down,
`$Q19$Q21 %s` (B03 0x4d1d60 / 0x4d1d70), 2 the second alone, 3 the first alone, 5 `$Q18$Q20 %s $Q19$Q21 %s` (0x4d1d80), 7 text
0x6000036 and 8 text 0x6000090 one line down, 9 `%s %s` and 10 `%s %s %s` one line down, 0xb `%s %s %s` and two `%s` lines below
it (each its own x), 0xc `%s`, 0xd / 0xe `%s %s %s`.  Every text but 7's and 8's is `sc3_text_get(0, ..)` (`move a0,zero` in both
arcade builds, not a decompiler loss), which returns " " (`sc3_text_lookup_in_bank`'s out-of-range string or, without bank 0,
`DAT_004c0590`): those legends show only the console pad's button icons `$Q18` .. `$Q21` (below icon 0x18, not drawn in the
remake) and blanks.  The kinds other than 7 / 8 come only from the menu system's item records (`FUN_00259588` through
`FUN_00252e50` / `FUN_00253b78`; the menus of `FUN_00254b08`), which the arcade does not open: the pause controller
`FUN_00199818` (0x419754) opens its menus in its states 2 / 3 / 4 / 7 / 9 only, and its state word is only ever 0 or 4 (4 from
`FUN_001995d0`'s state 3 in mode 0x10; case 4 wants the modes 2 / 6; its menu tables stop at mode 0x19); phase 0x1e's
`FUN_0019d598` opens menus in the modes 0x14 / 3 / 0x19; the select's menu 0x24 needs its byte +0x84, which only an
unreferenced setter at B03 0x25fdc8 (`+0x84 = n + 1`; no `jal` / `j`, pointer or built address reaches it) makes non-zero, every
other store to it clearing it (`FUN_0025fdd8` 0x2607f4, `sc3_charselect_main` 0x261978 / 0x2619dc) [C code, 2026-11-27: a scan of
the B03 image's stores to +0x84 and of the references to 0x25fdc8; earlier L]; the direct callers `FUN_002c2510` / `FUN_002c5898` pass 7 / 8 only.  The remake ports the whole switch
(`LegendResult.help_legends`, `tests/test_legend_result.gd`).  Then by the run (`04` 2.2.2): the next battle, the registered window (0x600007a), the notice
(0x6000220) or the change screen; every window centred on (320, 248) and sized from its text.  The count waits for the BGM's
stream (`FUN_00277998(0)`): +0x78 latches 1 at the first update that finds stream 0 idle, which is phase 5's victory jingle
(0x14a, 7 frames of preparation and 4.463 s of sound: the latch at the screen's frame 276), and state 2 goes to the points only
with it set and the narrator's stream 1 idle [C code; C capture `work/captures/legend_screens1.json` for stream 0, L for stream 1:
idle at the end of all three captured counts; corrected: "+0x78 [L] always 1" before].  The points placed are the screen's own
pool +0x7c, a copy of `FUN_00300698`'s pool `DAT_00540a20` made at the count's end; the run's word keeps the levels' points
[C code; C capture: 26 in the run block after all of them went; corrected: the port placed the run's word before].  States,
timers, the sum left, the levels and the points equal the game frame by frame on three battles (states 0 .. 8) [C capture], and
on the eight battles of `work/captures/legend_screens2.json` (2026-11-24: states 0 .. 8, 0xd .. 0x11 with battle 5's strengthen and
battle 8's power-up; the change screen's states, timers, soul points, levels, floors and points placed too) [C capture]; a second
run of eight battles (the file of 2026-12-23) loses battle 5, whose states 0xb, 0xc and 0xf (text 544) equal the game too, and
registers the record after battle 8 (states 9 / 0xa) [C capture]; the run of `legend_karma2.json` (2026-12-23) wins battle 5 and
strengthens its record: the change screen's 2746 frames equal the game [C capture].  The end
state 0xf (timer 0, re-armed below 0) is the last the task updates: the dim of the next battle's reload or of the summary's scene
starts in that frame, so `FUN_001a60c8` skips the update until phase 5 kills the task (+0x2c / +0x50 stay as they were) [C capture
+ code].

**The change screen** (`KaSUpDo`, class 0x4d74b8, vtable 0x4b6e90; `FUN_002bb8f0`; init `FUN_002c32b8`, update `FUN_002c3c68`, draw
`FUN_002c4ea8`) [C code]: the question window (`FUN_002c3300`, type 3, style 1, centred on (320, 256)): "Adjust Legend Character
%s's power level?" (0x6000094; 0x6000097 in battle 8; 0x6000221 for the power-up after a lost battle 8) with Power-up %s
(0x6000098), the pad's icons (the cursor's start, no answer) and Power-down %s (0x6000099) or Do nothing (0x6000096), a 15-second
timer that takes the highlighted answer; then the record's SOUL POINTS counting to their new value, the old level, the arrow and
the new one, the record's points placed by hand or by Start on its list (380, 220, 224, 148) in 20 seconds with its help window
(style 1 at (48, 248)); the panel slides in over 50 frames (its parts max(0, P x 880 - 160 / 200 / 240) to the right, the soul
points and the help to the left); the music line 0x101 for a power-up, 0x100 otherwise.  The info windows of the states 7 / 0xb
(0x600007b / 7c) are set by no code [L: unreachable].

**The pad** [C code: FUN_002bfbc8, FUN_002c04b8, FUN_002c0660, FUN_002c3c68, FUN_002c41d8, FUN_002c4388, FUN_002c4540, FUN_002c4a20; C capture
`legend_player2_weaken.json`, `legend_player2_full.json`, `legend_names1.json`, `legend_names2.json`]: a side's pad block holds the bits down (+0),
newly down (+4), let go (+8) and the repeat (+0xc).  BATTLE RESULT and the change screen take Start (0x8000) and the buttons (0x3a0) from
**+4** and the directions, their lists' up and down too (FUN_0037a2a8, FUN_003878f0), from **+0xc**: the first repeat comes after 18
frames and then every 2.5 outside the menus.  A button held over from the screen before does nothing.  Ported so (2026-12-25:
`step(pressed, repeat)`, `LegendFlow`) [corrected: the port took Start and the buttons from the held bits, and a held direction did not
repeat].

**The summary** (`RankKarm`, scene 0x36) and its name entry (`NameEntr`) are `03` 2.4 "RankKarm" / "Legend's name entry"; the
Diagram there is the same class at the scale 1 at (496 + the slide, 212).

## 5. Audio

### 5.1 Architecture [C/L]

* IOP side: `libsd.irx` + `sdrdrv.irx` (SPU2 driver), **`nuSound.irx`** (Namco sound engine, EE client at `0x273xxx-0x27e3xx`), **`cri_adxi.irx`** (ADX streaming, `thpri=39_spucore=2`: streams use SPU2 core 1... `spucore=2` means core 1 is reserved for ADX), `accdvd/accdvde` for AFS reads. EE side uses CRI **ADXT/PS2EE 9.44** and **ADXPS2 2.60**, **CVFS 2.39**, **DVCI 2.71**, **SRD 2.22**, **DTX 1.10** (all 2005-02-28).
* **nuSound configuration text** embedded at `0x4d5860` (`Nus_Prog.xls version 1.73`, output 2005/08/17): 32 buses (`Bus0 = None,127,64,None` ... volume 127, pan 64, routing to a parent bus and FX), **32 voice groups** with polyphony limits (GROUP0 = 48 voices, 1-4 = 5/5/7/7, 29 = 4, 31 = 16 ...), six reverb/FX presets `FX1..FX6 = depth, 32767, 32767` and 3D-sound ranges (`3D_DISTANCE_RANGE`, `3D_ATTENUATION_RANGE`, `3D_DOPPLER_RANGE/LIMIT = 1.0`, `3D_PRIORITY_RATE = 8.0`).
* **Sound classes (task names)**: `volfade` (volume fader, `0x273a80`), `KeyOnIop` (`0x274898`: key-on of an SPU2 voice whose sample data is in IOP-RAM banks), `KeyOnEE` (`0x274c18`), `KeyOnSt` (`0x2751d8`, streamed), `KeyOn2` (`0x2754c0/0x275860`), `adxwait` / `adxsmls` (ADX stream wait/start), `loadbgm` (`0x276d70`: loads a BGM from `bgm.afs`) + `onmembgm` (`0x276f38`: BGM from memory), `reqlip` (`0x2778a8`: lip-sync requests from `lpb`), `voiceseq` (`0x2784f0` per-fighter voice sequencer, state blocks 0x130 bytes at `0x53c698`), `cbnkvoic` (character bank voice), `chkdone`, `voltable` / `setable`, `loadnarr` / `playnarr` (narration), `J_PlayChrVoice`, jingles (`JINGLE`, the ADX clip in a2 slot 5 chunk 11).
* **Tables**: `voltable` = a2 slot 5 chunk 13 (the 256-byte monotone volume curve, the loudest first; the effect volumes' alone, 5.1 "The reverb") and `setable` = a2 slot 5 chunk 14 (the ASCII CSV `bank,flag,index,SE_NAME`, 270 lines) are fetched with `FUN_001a5c20(DAT_0041b024, 0xd/0xe, ...)` from the system bundle that scene 2 loads into `DAT_0041b024`, and parsed by `FUN_00353830` / `FUN_0027e330`. [C] This confirms the guess in `formats/root-a2.md` 4.2: **SE names map to entries of the SPU2 `mmp` banks (a2 slot 1 global bank, per-fighter banks in a5 chunks 2/6/7, stage banks in a4 chunk 10)**.
* **Key-on request struct** (`FUN_00274898` [B03 0x274f08](engine, req, handle)): `req = {u32 bank, u32 sub-bank, u32 entry, u32 delay in frames, f32 volume, f32 pitch, s16 pan (+0x18), u16 voice group (+0x1a; 0xffff the entry's), ptr mouth (+0x1c)}`; entry lookup `FUN_00273fd0/00274120`, each entry record is 0x50 bytes (`formats/mmp.md` 2.1) [C code, 2026-12-24; corrected: "u32 kind ... priority", L]. "The voices" below.
* **The voices** [C code, 2026-12-24; B03 addresses]. The EE does the whole mix (the bus volumes, the pan, the pitch, which voice plays); `nuSound.irx` gets the final left / right levels.
  * *The request.* Its delay keeps it as a task asleep (list DAT_00528e28; FUN_00275668 drops them all: both stops below call it). The pitch becomes `int(log10(pitch) x 3986.314)` whole cents on top of the entry's. The mouth `+0x1c` starts with the key-on. A fighter's voice line breathes (FUN_0015c928(0.4, side)) only when the key-on went out.
  * *The frames of a delay* [C code; C capture `work/captures/voices_attract1.json`, `voices_standard1.json`: all 60 key-ons asleep whose voice shows equal the port's, 2026-12-24; corrected: "F + d" L]. The sleeping task (at most 16) is made as a sibling of the running one at the priority 1, so it stands before the battle's and the fighters' tasks and is first visited a frame later: a request of the frame F with the delay d sounds in **F + d + 1**. From a task of a priority not above 1 (the voice sequences') or from another sleeper it is visited in the same frame: F + d.
  * *A sample that must be copied first* (the global bank's sub-banks 4 .. 7, FUN_00274660, d = 4; a side's second voice bank, sc3_se_keyon_iop, d = 2): it sounds 5 / 3 frames after the copy starts (4 frames would do for the bank's, but the copy is still on the way in the fourth; a line of the voice sequences 2). The line stops its group as its copy starts. One copy runs at a time, five frames from one start to the next: a request that meets one sleeps until it is over, then starts its own. The delay d comes before the copy.
  * *The key-on* FUN_00359420 / FUN_00355390: an entry's `delay` waits in the ms queue FUN_0035c130, 16 ms a frame, the first step in the frame of the key-on itself (sc3_sound_frame follows the tasks) [C capture: 50 ms = 3 frames]; it sounds in `prob` percent of the cases (`rand % 100` below it) and inside its window of request volumes; `link` keys the partner on by `mode` (FUN_0035c4a0). The random parts come from the engine's own 15-bit shift register FUN_00358480, 1 at the start.
  * *The voice group* is the request's `+0x1a`, 0xffff the entry's `+3`; **the bus is always the entry's `+0x10`** [corrected: the field was read as a bus]. The fighters' groups are the table 0x464630 [side][bank][sub-bank] (`SoundSE.GROUPS`): weapon and voice sounds of their own a side, steps and falls 1 / 2, the gear 3 / 4. P2's banks are registered one group and, but for the weapon bank, one bus up (FUN_00279de8).
  * *Polyphony* (the nuSound text 0x4d5293): group 0 48 voices, 1 / 2 5, 3 / 4 7, 5 / 6 / 10 / 30 1, 29 4, 31 16, any other none (silent), 48 in all. A full group gives up its voice of the lowest priority, the oldest of equal ones, when that is not above the new one's, else the new one is silent (FUN_00354d08).
  * *The level* is (`level` + random) / 127 x the request's volume x the bus and its parents. *The pan* is a word: the entry's less 64, plus the request's, wrapped by FUN_00358b80 into the front half circle and the one behind, a sine table for both channels, behind with the left one inverted; a moving voice that crosses the side turns the inversion over (FUN_003581d8).
  * *The surround.* The output mode DAT_00556ef0 is 2 in every bout [C state]: a voice whose entry lacks bit 3 of `+2` (1,699 of 71,603 entries: the stages' loops, steps and falls among them) takes its wrapped pan word p through FUN_00358870 first, four straight pieces cut to integers: -14 .. 41 onto -41 .. 0, 42 .. 85 onto 0 .. 127, -113 .. -14 onto -86 .. -41, the rest (p + 254 below 0) 85 .. 141 onto 127 .. 168, less 254 above 127. The middle third of the front fills the whole front, everything else sounds from behind (`VoiceMix.surround_pan`) [C code + C state].
  * *The step.* A sounding voice's two channel words (0 .. 0x3fff, signed) go to a new level by 528 a frame at most (FUN_00355758, DAT_004e496c), the first ones at once: from the top to silence 32 frames (`Voice.follow`) [C code].
  * *Who pans.* The SE table's sounds of the fighters (weapons, hits) are **centred** [corrected: the port placed them in 3D]; its line 0 (SE 0x7a) has +-64. Voice lines, steps, falls and the gear take FUN_0027d3c8 (`SoundSE.fighter_pan`): the fighter's point (0.118, 0, 0.038) x its scale on matrix slot 5, by its place 0 .. 640 across the 4:3 picture. SE 0x23 plays twice (FUN_00274c20, DAT_00464879 set by sc3_sound_tables_init): at -64, and at +64 three frames later and 100 cents down, both in the entry's own group [C code; C capture] (`SoundSE.TWICE`).
  * *The stops.* FUN_0027c708(0) (SE class 0x2000): the groups 1 .. 6, 10 and 31, both sides' streams and voice sequences, the sleeping key-ons. FUN_0027c7e0(side) (SE class 0x1000, command 2024): the groups side + 1, + 3 and + 5, the side's stream, voice sequence and mouth, the sleeping key-ons. FUN_0027c860 [A10 FUN_0027ce18]: the group 0x1e and the narrator's stream, then the system sound 0x35, 56 silent samples; the narrator's lines FUN_00276d60 / FUN_00276e48 begin with it. By phase: 6's end, 7's frame 0, 3's and 4's end FUN_0027c860; 1's frame 0, 3's, 4's and 0x1c's end both sides' FUN_0027c7e0; 0x1d's frame 0 plays the system sound 0xe. A released voice fades by its entry's rate, 170 ms, at once in the voice banks and the global bank's sub-bank 3.
  * *Silent* while the result lock is set, the sound gate closed or a curtain up: FUN_0027aef8 and FUN_0027aa88 (the fighters' SE and floor sounds); the gear FUN_0027a178 asks the gate alone.
  * *The reverb* is the SPU2's Hall preset on bus 1, fed by the entries' `fx`: 127 (all but 221 entries) plays the voice itself through the effect's core, 0 does not, a value between (two loops of the stage bank a2/0372) keys on a second voice of the group there at `fx` / 127 of the level [C code]; its level is 0.1, or the loaded stage's (`+0x48` of its bank's first entry, FUN_002799a8 at the battle load's end), and 0.1 again (FUN_00279a80) at the scenes' sound resets, the load levels 2 .. 4, the select's set-up and the mode select. That level is **not** the gain: FUN_003561f8 -> FUN_00358788 write the core's effect volume as 0x7fff x the volume table's byte (a2/0005 chunk 13, read from its end: `level x 255` bytes from the last) / 255 x the centre's -3 dB, so 0.1 is 0x1c6 (-37 dB a channel) and 0.7 0x17c7 (-15 dB) [C code; C state: the registers of 145 save states]. The voices' own levels are linear: the table serves an entry only with `+7` = 1, which none has [C data].
  * *Streams.* A one-channel ADX stream at the centre gives each channel 180 / 255 = -3.0 dB (`cri_adxi.irx`'s pan table) [C code].
  * Ported: `engine/voice_mix.gd` (`VoiceMix`: requests, groups, allocation, links, stops), `engine/voice_room.gd` (`VoiceRoom`: the players, any pair of signed channel gains, the streams, the reverb) on the fields `tools/se_export.py` writes; `tests/test_voice_mix.gd`. The reverb is the SPU2's network with the preset's registers (`engine/hall_reverb.gd`: two one-pole filters a channel, one fed back by its own side and one by the other's after 170 ms at -0.5, four taps, two all-passes; its registers are the ones the PlayStation's sound hardware documentation lists for Hall, the same 32 words as the library module's [C code], x 4 frames), at 24 kHz between the chip's two 39-tap half-band filters, every stored value held to 16 bits. Checked in the game's own sound memory [C state, `tools/spu_state.py`]: in 145 save states the newest frames of all its lines follow from the older ones within 3.3 of 32768, its place moves 24,000 frames a second between two states of a bout, and one state's lines stand at the 16-bit top. `engine/hall_room.gd` runs it on a thread, takes the echoes 40 ms early from the lines and holds them back as long: on a real device the first echo sounds when the network with its filters gives it, 42.1 ms after the sound, as loud (`tests/play_hall.gd`, a movie's sound too); the answer of `tests/test_hall_reverb.gd`'s network at 24 kHz equals a separate run of it to 4e-9.
  * *Checked against the game* [C state, 2026-12-24]: `tools/test_spu_state.py` with `SC3_SPU_STATES=<.p2s files>` works the levels and pans of every sounding voice out by these rules: 1,428 of the 1,548 voices of the 145 states (`work/captures/states_*`, `glow`) equal the game's left / right words within 2 of 16,383, the other 120 are off by one share of up to 1.6% on both channels, in states whose bus moved in that frame.
* **Sources**: `bgm.afs` (622 MB, ADX stereo), `voice.afs` (212 MB), `se.afs` (4.8 MB) via CRI AFS; fighter/stage-local banks come from `root.olk`. The EE keeps a global volume table (`0x464a84`, 32 channel masters, slider faders `0x53c608`, `FUN_002738b0(vol, ch)`, `FUN_00273940(ch, 0x40)` = centre pan) refreshed each iteration in `sc3_sound_frame`.
* **The buses and sliders** [C code, 2026-11-23 / 24; checked live on `work/captures/sound_state1.json` (the attract, the join,
  the mode select, the select and a Standard bout, 8 465 frames; taken again 2026-12-23 with `tools/sound_capture.py` from the
  power-on, 6 118 frames): every slider bus bit for bit, every slider step, the loops' ramp (on the first three frames the engine
  runs, before its sliders are set up, every bus stands at the reset's 1.0, 1 and 2 at 0.47 [C capture]);
  A10 names, B03 in brackets]. **Buses**: 32, each a volume word DAT_00464a84 + 4 n [0x464484] (static: 1.0, 0.1, 0.1, 1.0, 0,
  1.0, 0.6, 0.4, 0.4, 0.65, 0.55, 0.9, 0.4, 0.7, 0.7, 0.78, 2.0, twelve 0, 0.85, 0.8, 0.8, the literals as stored, 0.6 =
  0x3f199999) and the volume the engine mixes, 0x550f0c + 0x20 n [0x55090c], written by FUN_002738b0 [0x2732f8] as value x the
  bus's slider (FUN_00278c20 [0x278668]: the buses 6 / 7 / 8 slider 2, 9 / 10 slider 3, 11 slider 4, 13 / 14 slider 1, the
  others 1.0). The nuSound text (B03 0x4d5293) routes them: 3, 4 and 17 .. 31 into bus 0, 5 into 31, 6 .. 12 and 16 into 30,
  13 .. 15 into 29; its GROUP lines give the voice groups' polyphony (0: 48, 1 / 2: 5, 3 / 4: 7, 5 / 6 / 10 / 30: 1, 29: 4,
  31: 16). A voice plays on the bus its PHDp entry names (byte +0x10; +3 is the voice group, +4 the priority; a request may
  name another **group**, never a bus [corrected: "a key-on request's bus byte 0xff takes the entry's"]; the voice records
  0x552578 [B03] stride 0x6c keep the group at +3 and the bus at +5): the stage's loop voices bus 11, the fighters' voices 13 + side, their sounds 6 / 7 / 8 / 12
  / 31, the stage's sounds 9 / 10, the system sounds 15 / 5. At the start (sc3_sound_tables_init FUN_00279660 [0x2790a8]) every
  bus is its word x 1.0, then FUN_0027dee8 [0x27d910] sets the buses 30 / 31 to word 30 x the operator's SE level / 12 and 29 to
  word 29 x the voice level / 12; a fighter's load sets its voice word 13 + side (FUN_00278230 [0x277c78]: the voice table's
  entry 16 / 100, 0.5 without a table, x 1.1 for the second voice set (DAT_00419e40 = 1 and sc3_has_alt_voice), x 1.3: every
  fighter's entry is 50, so 0.65). **Sliders**: five at 0x53c608 [0x53c008] (current, step, target). FUN_00278b90(level, k,
  frames) [0x2785d8] sets the target and step = (target - current) / frames (frames 0: the FPU's x / 0, +-FLT_MAX, so the next
  frame sets the target; the captured steps at rest are +FLT_MAX); FUN_00278b50 [0x278598] resets all five to 1.0;
  FUN_001a8eb0(a, b, c) [0x1a8ef0] sets the sliders 1 .. 3 in one frame; all three do nothing under the result lock DAT_00419d4c
  [0x41974c]. sc3_sound_frame (FUN_00279cf8 [0x279740]) moves each slider by its step while the target is farther than a step,
  else sets it, and writes its buses as word x slider (FUN_002738b0 multiplies by the bus's slider once more: word x slider x
  slider, bus 12 word x slider): slider 1 the buses 13 / 14, 2 the buses 6, 7, 8, 12, 3 the buses 9 / 10, 4 the bus 11; slider
  0 none (the BGM's output reads it, always 1.0). The products round toward zero, the sums as the EE's add.s (StageAnim.fpu_add:
  the steps of 1.0 toward 0.8 in 30 frames differ from an exact sum chopped), the quotients to the nearest. **Ramps**:
  FUN_00273a80(from, to, bus, frames, word) [0x2734c8] sets the bus to from x slider and creates one task a bus (FUN_00273980
  [0x2733c8]) that adds (to - from) / frames a frame for `frames` frames (writing the value to the bus's word too when asked),
  then sets the goal and ends. FUN_0027c690 [0x27c0d8] (the battle load's end, with FUN_0027de68 and FUN_00279f60 [0x2799a8],
  the bus 1's FX) ramps bus 11 from 0 to its word over 0x78 frames, word included, and keys on the stage's loop voices, whose
  mode 0 reads that word (stage-geometry.md 3.3): the loops rise over two seconds (0.0075 a frame, equal to the capture).
  **Who sets them** (frame 0 of each, level of slider 4 / frames, then sliders 1 .. 3): phase 6 1.0 / 1 and (0, 0, 0) (the
  battle's sounds silent through the stage intro, the loops full); phase 7 0.8 / 20 and (1, 0.8, 0.8); phase 1 in a player's
  bout without the lock 0.9 / 20 and (1, 1, 1); phase 2 0.9 / 30 and (1, 1, 1), then every frame after the round-end decision
  FUN_001a8f18 [0x1a8f58] from the fighters' distance d (DAT_0041a660): sliders 1 / 2 1.0 to 2 m, then (7 - (d - 2)) / 7 x 0.5
  + 0.5, 0.5 from 9 m (slider 1 1.5 while battle rule 79 is on either side), slider 3 0.9 to 2 m, then (d - 2) / 4 x 0.1 + 0.9,
  1.0 from 6 m, slider 4 1.0, all at once (near fighters loud, the stage's sounds a little lower); phase 3 4 to 0.8 then all four
  to 1.0 over 30 frames, at its frame 0x50 4 to 0.8 over 30; phases 4 and 5 without the lock 0.8 / 20 with (1, 1, 1) and (1,
  0.8, 0.8); phase 8 0.8 / 20 and (1, 1, 1); the battle load 4 to 0 in a frame (FUN_001a8b10); the select's set-up and the mode
  select 4 to 0 and (1, 1, 1) (ARENASEL after a battle too, dead code); the stage select's opening 4 to 1.0 and (1, 1, 1); the
  select's exit with the curtain (FUN_00264ac8) 4 to 0 over 20; a challenger's join in scene 8 (FUN_0019e7f8(1, 0)) (1, 1, 1)
  before the lock; sc3_match_state_reset's FUN_0019a860 (the inits of the scenes NAMCO, TITLE, RANKING and the attract bout's
  start, the boot's scenes 1 / 2) stops the stream, sets the level 1.0 and resets the sliders. FUN_002609f0 (back from the stage
  select, 4 to 1.27) has no way in the port; the event controller's 0.9 / 0.8 (sc3_eventctrl_task_update, FUN_0028df78) and MODE
  DATA's FUN_001d4660 are dead in the arcade [L]. Ported 2026-11-24 (`engine/sound_bus.gd` SoundBus on `Bgm.buses`, the phases'
  levels `RoundFlow.SLIDER_*`, `GameFlow.menu_sliders` / `_sound_reset`, `tests/test_sound_bus.gd` with `SC3_SOUND_CAPTURE`);
  the viewer and the arcade's sounds play x their bus's gain, the bus's volume times its parents' [C code: the EE's mix, "The voices"]. The ring levels' ramps of FUN_001be368 [0x1be3a8] on bus 24 (the table 0x425548
  [B03] over 0x46 frames) are not heard in the game either: a voice plays on its entry's bus, and no entry of any bank names
  bus 24 [C code, C data, 2026-12-24].
* **The streams' levels** [C code, 2026-12-11, read on B03; A10 names, B03 in brackets]. The voice.afs streams play on no bus:
  each start sets its ADX handle's output volume once (FUN_003381d0, CRI's 0.1 dB) through FUN_00276518 [0x275f60], the BGM's
  conversion (`200 log10 x` cut toward zero, -999 at -100 dB or below, 0 above 1). The narrator's line FUN_00277318 [0x276d60]
  (channel 1: phase 6's line, the K.O. replay's 0x10 / 0x11, NAMCO's and the title's 0x6c .. 0x6f, the K.O. texts' 5 / 6, the
  letters' GAME OVER 2) takes `((word 15 x word 29)
  x 0.9) x (DAT_00437f60 [0x437960] / 12)`, the voice level's word, mul.s by mul.s: 0.348, **-9.1 dB** at the level 7, -4.4 at
  12; a fighter's line FUN_002770b8 [0x276b00] (channel side + 1: the entrance, win and event lines 0x200e .. 0x2010) the same
  with its voice word FUN_00278150 [0x277b98] (the word 13 + side, 0.65 for every fighter's table: **-10.7 dB**, -9.9 with the
  second voice set) in place of word 15. The words are the static ones, no slider. Both repeat the system sounds' chain 15 -> 29
  and the voices' 13 -> 29 once more x 0.9, which supports the parents' product above: the narrator's line sits 0.9 dB under the
  round call's BATTLE n / FIGHT!! (system bank, bus 15: 0.387, -8.2 dB). Legend's music line FUN_00276e48 [B03] (`03` 2.4,
  LegendResult.MusicLine: 0x100 .. 0x102) starts the same stream on channel 1 (its second argument 2 in one case, not ported)
  with no gate at the fixed 0.81 (0x3f4f5c28): **-1.8 dB**, whatever the operator's levels. Ported 2026-12-11 (`SoundBus.adx_vol`
  / `narrator_vol` / `line_vol` / `music_vol`, `Bgm.out_vol` on the same conversion; the viewer's `BoutSound.play_narrator` and
  `voice_line`, the arcade's `BattleText.SOUND_NARRATOR` / `SOUND_MUSIC`; `tests/test_sound_bus.gd` `_streams`,
  `tests/test_viewer.gd` `_stream_level_checks`, `tests/test_arcade_sound.gd`). `convert.py --audio` exports all of voice.afs
  24800 .. 25066 (`NARRATOR_LINES` 0 .. 0x10a) [corrected 2026-12-11: it exported 0x10 .. 0x7f only, so the K.O. texts' 5 / 6,
  GAME OVER's 2 and the music lines 0x100 .. 0x102 were silent]. Corrected
  2026-12-11: the port played both at 0 dB, about 9 dB above the game, so BATTLE n / FIGHT!! sounded quieter than the lines
  around it. A one-channel stream at the centre is -3.0 dB a channel ("The voices"): the arcade's narrator, on a plain
  AudioStreamPlayer at 0 dB a channel, was 3 dB too loud until 2026-12-24 (`VoiceRoom.stream`).
* **The battle's BGM** [C code, 2026-11-23, read on B03; A10 names, B03 in brackets]. One stream plays the music: the sound
  engine's first ADX handle DAT_0045f9c0 [0x45f3c0] (channel 0; the voice and narrator streams use the handles after it). Its
  words: the level DAT_00464e40 (0 .. 2), the fade's goal e44, the level before the last fade e48, the step a frame e4c, the
  stop-at-goal flag e50 and the last track started e58 (FUN_0027d050 reads it). The starts, each gated by FUN_002780f0 [0x277b38]
  (true in a player's battle, DAT_00419d1c = 0, outside the **scenes** 6, 0xd, 10, 0x24 of DAT_0041ad08; else SOUND IN ATTRACT
  MODE's byte DAT_0055bd63): FUN_0027cec8 [0x27c910] the stage's track (`5.2`: the stage word's low byte n, above 0x1e a random
  1 .. 0x1d by the Mersenne twister FUN_00154758 % 0x1d + 1, 0 as 5, file 3 n, the word 0 the file 0x1b), FUN_0027cfe0
  [0x27ca28] a bgm.afs file (0x158 also calls FUN_0027c8c8(0, 0x1a)); both stop the stream, start the file (FUN_00276b40) and
  set the level to 1.0 with no fade (FUN_0027db58(1.0, 2)) and the track word. FUN_0027d798 [0x27d1e0] the jingle: id 0x149
  plays a2 slot 5 chunk 11 from memory (sc3_onmembgm(chunk, -2); an ADX clip of 4 s, 24 kHz stereo, no loop), any other id the
  file 0; it keeps the level and the track word. FUN_0027daa8 [0x27d4f0] sets the level (clamped to 0 .. 2) and clears the step and
  the stop flag. FUN_0027dba0(from, to, frames, stop) [0x27d5e8] first copies the level to e48, then does nothing more while the
  result lock DAT_00419d4c is set; else `from` >= 0 sets the level (at most 1), the goal is `to` (at most 1) or, for `to` < 0,
  the level, the step (goal - level) / frames; a step of at most 1e-6 sets the goal at once and applies it; the stop flag is
  `stop`. Every frame sc3_sound_frame's FUN_00276850 [0x276298] steps the fade only while the stream's status (FUN_00337a78,
  CRI's ADXT status) is 3, playing: the level += step x (DAT_0039955a + 1, the frame skip) clamped to 0 .. 2 (FUN_0027db18); at
  or past the goal the level is the goal, the step 0, and with the stop flag the stream stops; in every status the level is
  applied (FUN_002765f8: ADXT_SetOutVol). The output (FUN_002765a0 / FUN_00276518): g = level x (the operator's volume word
  DAT_00437f58, 7, / 12) x DAT_00464a80 (0.8, static) x slider 0 (FUN_00278be8(0), 1.0), sent as int(200 log10 g) in 0.1 dB,
  -999 when that is -1000 or less (log10 is -10000 below 1e-5) and 0 when it is positive: a level of 1.0 is -6.6 dB, 0.469
  -13.1 dB. FUN_00277f50(0) [0x277998], the stream busy, is the status 1 .. 4. FUN_002775f8 [0x277040], the K.O. replay end's
  stream stop, stops only the voice stream DAT_005294c0 when it is above 0, never this one.
  **The battle's schedule** (the levels are the float32 words 0x3f0f5c28 = 0.56, 0x3f2147ad = 0.63, 0x3eda9fbd = 0.427,
  0x3ec51eb6 = 0.385, 0x3ef020c3 = 0.469, 0x3e9a1cab = 0.301; fades over 30 frames unless named): the battle load's set-up
  FUN_001a8b10(2) the level 0; its counter's frame 0 (or the first frame the fighters are hidden) FUN_001a7cc8 in a player's
  battle: with DAT_0041a7f0 set in the modes 0x1b / 1 the level 0.56 and the stream 0x17c (whose start sets 1.0; the loading
  task's state 1 waits for it to end or the counter to pass 0x13e), else the level 0.63 and the jingle; the load's end in the
  battle kinds 0 / 5 the stage's track (FUN_0027cec8(DAT_00419c88)) before phase 6 (the attract's kinds go to phase 1 without
  it). Phase 6's frame 0 sets 0.56, phase 7's fades to 0.427, phase 1's (a player's bout without the lock) to 0.385, phase 2's to
  0.469, phase 3's to 0.301 and its frame 0x50 sets 0.385 (without the lock) and fades to it over 60 frames (no step), phase 4's
  to 0.385, phase 5's (without the lock) to 0.427. Phase 5's end (FUN_001ad970 [0x1ad9b0]) plays the **victory jingle**
  FUN_001ad2c0 [0x1ad300] when G_SPECIAL is 0, the result lock is clear and the match code DAT_00419d0e is one of 1, 2, 3, 4, 6,
  0xb, 0xd, 0xf, 0x10, 0x11, 0x12, 0x15, 0x17, with the winner's fighter (0 for a draw; G_COMPUTER in mode 0xf): code 4, 6, 0x12,
  0x17 the file 0x14d, 5 the file 0x14b, 0x15 / 0x16 by the Legend result FUN_00304108 (1: 0x155, 0: 0x156, 2: 0x154, else
  0x14d), the others 0x14a, or 0x14c when DAT_00419d12 is 0 (one human) and the fighter is not the human's DAT_00419dd0 (the
  computer won). FUN_001b2b20 [0x1b2b60] sets the level 0.56 and starts the file straight on the stream (FUN_00276b40, no gate,
  the track word kept) and creates a task (init 0x1b2ab8, step 0x1b2ac8, end 0x1b2b50) that waits while the stream plays and the
  phase is 5 or 0x13, then, with its flag, gives the track back (FUN_001a6a80: from 0 to 0.343 in 180 frames) and ends; the flag:
  mode 1 with one human whose fighter lost, the modes 3, 0xf, 0x14, 0x19, 0x1b always, mode 0x12 FUN_00197520's answer. After the
  match: the next battle FUN_001acca8 fades to 0 over 30 frames and stops (with FUN_0027ccc0(0), the sounds); phase 8's continue
  FUN_001ae338 [0x1ae378], at its frame 0, restarts the track (FUN_001a6a80) when the stream no longer plays, else fades to 0.343,
  and every frame restarts it again when the stream stopped (its count FUN_001ae220 [0x1ae260] calls each count below 10 with
  the system sound count + 1: 9 is the sound 10); phase 9's game over FUN_001ae640 [0x1ae680] fades to 0 and stops at its frame
  0 and past its frame 0x1d sets DAT_00522ad8 to 0 (FUN_0019bf28(0)) and goes to scene 0x10; sc3_start_battle fades to 0 over 20
  frames and stops unless the scene is 7 (the mode select's own call); phase 10 (FUN_001a93d0) plays the stage's track again only
  when a stage was set (the flag FUN_001e97e0 = DAT_0042a588 of the stage set FUN_001e9738, which FUN_001e97f0 clears): the battle load
  (B03 0x1a874c) clears it, and the only stage set inside a battle is phase 10's own FUN_001a9250 at its timer 9999 (the console modes
  8 / 0xe), so the arcade's next round never restarts the track [C code, B03 xrefs]. The challenger's stop FUN_001a8898 [0x1a88d8], at
  its frame 0, stops the stream (FUN_0027da88 [0x27d4d0]), the voices (FUN_0027ce18 [0x27c860]) and the sounds (FUN_0027ccc0(1)
  [0x27c708]), sets the level 0.56 and plays 0x158, whose start sets the level 1.0 again (FUN_0027cfe0 ends with FUN_0027db58(1.0,
  2)): the challenger's music plays at 1.0, and FUN_0027cfe0's FUN_0027c8c8(0, 0x1a) [0x27c310] keys on the global bank's
  sub-bank 0 entry 0x1a (5.3 "The global bank's sub-bank 0"; FUN_0027c8c8(0, n) gates n other than 0 / 0x1e by FUN_002780f0),
  not a system sound [corrected 2026-12-11: earlier "the narrator's line 0x1a (voice.afs 24800 + 0x1a)"]. Slider 0 is
  never written but by its reset to 1.0 (FUN_00278b50 [0x278598]), so the output's slider factor is always 1.0.
* **The music outside the battle** [C code, 2026-11-24, B03; A10 in brackets where the module differs]. The mode select's
  set-up FUN_00292be8 [0x292c28] reads the track 0x62 into memory (the task loadbgm FUN_0027d060 [0x27caa8]) and plays it from
  there (FUN_0027d080 [0x27cac8]: the gate, the level 1.0, sc3_onmembgm; the track word stays), then sets the level 0.56; the
  select's set-up sc3_scene0b_init_battle_load [0x265028] does the same unless the previous scene is 7 or 0x30 (the music goes
  on). The character select's state 5 (the stage select opens, sc3_charselect_main [0x261900]) fades to 0.35 over 180 frames and
  ramps slider 4 to 1; FUN_002609f0 (back from the stage select to the characters in versus) fades to 0.56 over 60. Scene 0x10
  (the password scene after a game's end): its init FUN_0019bf88 sets the match code DAT_00419d0e to 5 when DAT_00522ad8 is 1 .. 4
  (sc3_round_end_decide's FUN_0019bf28(1) after a cleared run), else 0; its frame 3 runs FUN_001ae588 [0x1ae5c8] (without a
  password, DAT_00469035 0): the scene's time DAT_005231d0 0x13b frames with the file 0x14e, or 600 with 0x14f (code 5), the level
  0.56, the file started straight (FUN_00276b40), the letters GAME OVER (FUN_001f7c88, `4.5`) and FUN_0026ba00. The results'
  ResuMana init FUN_002bc400 [0x2bbe48] (class 0x4b6c80) plays 0x65, as does RankKarm (class 0x4b6d10, step 0x2be5f0) in its state
  2. The staff roll (scene 0x2f, sc3_scene2f_update_staffroll [0x1ffd18]), once its files are in, sets the level 0.525 and plays
  0x67 (whose start sets 1.0 again: the roll plays at 1.0); Start (FUN_00200820 [0x200338]) fades the music to 0 over 60 frames
  with the stop and the picture to black, and the scene goes to 0x36 61 frames on; the roll's own end goes to 0x36 and stops the
  stream (FUN_0027da88). The Project Soul logo (scene 0x24) sets the level 1.0 and plays the jingle 0x149. ARENASEL (class
  0x4bc590, init 0x306738, step 0x306cc8: from the previous scene 0x0b a fade to 0.56 over 60 frames, else the track 0x62 from
  memory and a fade from 0 to 0.56 over 300; its pick fades to 0 over 10 frames with the stop and the curtain FUN_001f1b20) has
  no caller in B03 and plays nothing [C code, corrected 2026-11-24: earlier "the Legend course screen"]; between the Legend
  battles the music goes out with the next battle FUN_001acce8 (`GameFlow.legend_next`) and the battle load plays the jingle. A load's cancel (DAT_004551f8) calls FUN_0027dba0(-1, 30.0, 0, 1). Ported 2026-11-24: one Bgm a game
  (`GameFlow.bgm`; a bout of the game takes it, `RoundFlow.use_bgm`, and the viewer leaves its player to the arcade's), outside a
  bout stepped by the flow on its own scene, attract and lock words (`engine/game_flow.gd`, `game/arcade_sound.gd`,
  `select/select.gd`, `game/legend_flow.gd`); the victory jingle and its task (`RoundFlow.victory_jingle`),
  the challenger's music and line, the continue's music and numbers, scene 0x10's track, time and letters (`GameFlow.text`), the
  results' and the staff roll's music, the sliders (above). The stream's preparing frames: after a start CRI's ADXT status is 1
  (reading) then 2 (decoding the header), and the level ramps only in 3: live, a file of bgm.afs 4 frames in 1 and 3 in 2, a file
  in memory 1 and 3, or 1 and 1 where it cuts off a playing stream (both captured challenger's windows, `music_scenes1.json` and `music_scenes2.json`; why: H) [C capture; the read's time on the board's DVD L; corrected: "in memory 4 in 2"]; ported
  with those counts (`Bgm.prepare_step`, the player starts the file at 3). The frame-skip factor DAT_0039955a + 1 is 1: the word was 0 throughout the capture [C].
  Not ported, as the arcade never reaches them [C code]: FUN_00304108 (the Legend codes 0x15 / 0x16 play 0x14d) and
  FUN_00197520 (mode 0x12): B03 stores the match code DAT_0041970e only as 0 .. 5, 0xe and 0x10 (`remake/engine/round.gd`
  `victory_jingle`); the select has no cancel (`04` 2.2.2 "Buttons"), so no way back from the stage select; the load's cancel
  (unreachable in the port),
  the attract's music: none, the stream's status stays 0 through the attract bout [C live, sound_state1.json].
* **When a scene's music starts** [C code, B03; C capture, 2026-12-25, `music_scenes2.json` of `tools/sound_capture.py music`, 15,181
  frames of the attract, a training game to its results and the ranking screen and a Standard bout which a challenger stops].  The
  scene manager FUN_00192768 creates the next scene's task on the frame after its goto, so its init runs on the dim's first frame;
  only the update waits for the dim (FUN_001a60c8).  It does so only when its list holds no task any more (`+0x30` below 1) and no
  file read is under way (FUN_00150a98) [C code].  Two changes take longer: the title -> an attract bout and a training game -> its
  results start their scene 6 steps of the manager after the goto, every other change 1 (over 6 or 5 VBlanks, as one step may miss
  its own: `xfade_attract1.json` holds 6, 5 and 6); the display holds the picture at full brightness meanwhile and the music goes
  on [C capture `music_scenes2.json`: the manager's steps and list, the reads, the hold and the brightness on every frame].  The
  list holds one task for 5 of these frames, no read is under way.  It is the key-on task of the dummy system sound 0x35 [C capture,
  2026-12-25, `music_scenes3.json`: the sleeping key-ons' tasks (0x528e28) under the manager with their update, sleep and request;
  on all 15,587 frames the list is the scene's own task and these, and on the 5 frames of both changes one alone, the update
  0x2741a0 with the request (0, 4, 0x35), its sleep 3, 2, 1, 0, 0; the boot's scene 1, which the port does not have, waits 2 frames for
  a 0x35 still to be copied, the task 0x274df0; corrected: [L], by inference]:
  FUN_0027c860 keys that on in both frames (the title's match reset; phase 3's end), and a system sound (bank 0's sub-bank 4), whose
  sample is first copied to the sound chip, gets a task (FUN_00274660, update FUN_002741a0) that sleeps 4 frames and ends once the
  copy is done, 5 frames in all, made a sibling of the running task, so of the scene's when its own update asks [C code]; and the
  list holds a second task for the same 5 frames wherever else the scene's update keys 0x35 on: the title's reset and its line
  (897 .. 901, 988 .. 992), the ranking screen's reset (2868 .. 2872, 12783 .. 12787) [C capture].  The sound's gate and the result
  lock (FUN_0027c480) keep the task out too: with SOUND IN ATTRACT MODE off the title waits for nothing [C code].
  * A start in the credit overlay never waits: a join on the title, and a start on CONTINUE? with CHARACTER CHANGE AT CONTINUE on.  The
    scene manager calls the overlay itself, before its own check, so the start's goto finds the manager as the running task, and
    FUN_00199dc0 then ends every task under it there and then (FUN_00129118), the scene's and a sound's key-on alike: the next
    scene's task is created in the start's own frame [C code; C capture, 2026-12-25, `music_continue1.json` of
    `tools/sound_capture.py music --continues`: starts 1, 3 and 5 frames after a number of the count, whose key-on task still
    stood in the list, change the scene in their frame, as one 12 frames after a number does; corrected: "waits for what is
    left of it"].  A goto of the scene's own task only marks that task (`+0x25`), and the manager waits for the list.
  * No other goto of the arcade has such a sound close before it.  An attract bout's list never holds a second task up to its end,
    and the four captured Legend runs change from each battle to BATTLE RESULT in 1 frame [C capture].  The
    challenger's window runs under the result lock; the game over's goto stands 30 frames after its phase's start; the staff roll
    and the results key none on; a versus' end comes with the victory's, long after the round call, whose delayed sounds hold tasks
    for up to 87 frames; the letters', numbers' and fighters' sounds belong to tasks of the scene's own and end with them; the
    ending's scene asks for none, neither its task (sc3_eventctrl_task_update) nor any shipped script: the commands that do, 70 and
    2003, appear in no a5 or a3 script [C code].  FUN_0027c708 is no reason: it silences the waiting requests (FUN_00275668), but
    their tasks sleep on to their end.  FUN_0019fcc0's countdown (3, 2, 1) is `ARENAMAN`'s, which only a list of battle rules
    creates (FUN_00304520, from the setter FUN_003045f8); the arcade sets rules one at a time (FUN_00301b98) and has none [C code].
  * Ported: `GameFlow.key_on`.

  Hence, all under the old scene's held picture:
  * The inits of NAMCO (FUN_0019b618), the title (FUN_0019bad8) and the ranking screen (FUN_0019b9e8), and the start of an attract
    bout (FUN_0019d150, from the title's own update), stop the stream and the voices, set the level 1.0 and reset the sliders
    (FUN_0019a860).
  * The mode select's and the select's set-ups ask for the track 0x62: the level is 0.56 at once, a running fade is dropped, and
    the old stream plays on until loadbgm has read the file, 5 frames later ("The track's read" below).  After a challenger's window the
    20-frame fade of sc3_start_battle so lasts one frame (1.0, 0.95, then 0.56) and the window's track 0x158 sounds on under the
    select's first frames.  The two tasks are children of the scene's: a scene that ends earlier takes the read with it [C code].
  * *The track's read* [C capture, 2026-12-25]: fourteen reads of 0x62 in four captures (`music_scenes1.json` .. `music_scenes3.json`,
    `music_continue1.json`) take the emulated drive 5 VBlanks into the mode select, all seven, and 3 to 5 into the select: 5, 4 and
    4 after a challenger's window, 3, 3, 4 and 3 after CONTINUE?.  Nothing in the game fixes the time: loadbgm (update
    0x276708) asks for the read's status on every frame until it is done, 1,200 frames at most [C code].  The port takes 5 (`Bgm.LOAD_FRAMES`), so into the select its new track starts up to 2 frames late; counted in
    the manager's steps the four of CONTINUE? play in its frame or one before.  The board's own DVD drive cannot be measured here.
  * The results' ResuMana plays 0x65 at once.
  * Behind the dim, from the updates: Project Soul's jingle, scene 0x10's track, the staff roll's 0x67.
  * The select's exit FUN_00264ac8 stops the stream on its first frame (FUN_0027d4d0), 31 frames before scene 8.

  Ported: `GameFlow._scene_sounds`, `_select_out`, `Bgm.play_memory` / `load_step` / `drop_load`; every captured change played again
  on the port gives the same level, step, stop, track, status and read on every frame (`tests/test_music_scenes.gd`,
  `SC3_MUSIC_CAPTURE`), and the same frames from the request to the scene.  The level steps with the EE's add.s (`SoundBus.add`).
  `SC3_CONTINUE_CAPTURE` plays four CONTINUE?s again: the music from the jingle's end on (given back rising in 180 frames, at the
  phase's frame 0 in 30), the count and the starts on every frame, and the select's music behind them, but for the read's time.

### 5.2 BGM titles known to the code [C names]

EN text 344-369 (also in the ja bank): CALL OF THE ANCIENTS, TIME MARCHES ON, FEARLESS EYES, WINGS OF DESPAIR, PURE BREEZE, THE BLADE SEEKER, FACE YOUR FATE, THE EVIL MOON, NO REGRETS, COURAGE ABLAZE, EPHEMERAL DREAM, ENDLESS WARFARE,
WATER DANCE, FORSAKEN SANCTUARY, CATASTROPHE, CONFRONTATION, LABYRINTH OF MOONLIGHT, BRED FROM THE GAP, SAIL OVER THE STORM, BLIND LOYALTY, THE CURSED IMAGE, THE NEW LEGEND, BEYOND THE HORIZON, THROUGH MOLTEN CAVES, WORLD DISTORTION, NOTHING TO LOSE (these are shown on the BGM/jukebox screen and results).
**Stage -> BGM mapping [C]** (resolved from the battle start code `0x1a8xxx`/`0x198f58` -> `sc3_bgm_play_stage` `0x27cec8`; data `data/stage_bgm.csv`, tool `tools/bgm_map.py`):
the battle BGM request carries `DAT_00419c88 = stage_id | variant << 8`; `0x27cec8` uses `n = stage_id & 0xff` (stage layout variants never change the music):
`n > 0x1e -> n = random 1..29` (`rand % 0x1d + 1`), `stage 0 -> AFS index 0x1b (= track of stage 9)`, otherwise **`bgm.afs index = 3 * n`** (`bgm_stgNNN_v0.adx`, NNN = n in the file naming; slots 3n+1/3n+2 are empty).
The "now playing" title comes from the 27-entry table at `0x4c2cc0` (`u32` text ids `0x6000159`.. = tsv row id-1): stage 1 Egyptian Temple -> CALL OF THE ANCIENTS, 2 Clock Tower -> TIME MARCHES ON, 5 Water Mill Valley -> PURE BREEZE,
11 Indian Port -> SAIL OVER THE STORM, 17 Mt. Fuji lava bed -> THROUGH MOLTEN CAVES, 22 Lotus Garden -> WATER DANCE, 25 Chaos -> WORLD DISTORTION, 26 (final boss stage) -> NOTHING TO LOSE.
Stage ids 27..30 would map to the silent dummy slots 81..90; they are not selectable in the arcade ladder (Legend/story fights use the *story track table* `0x4c1008`, `u16[15]` = AFS indices 117, 117, 117, 120, 121, 122, 129, 130, 126, 123, 115, 131, 127, 124, 132 =
`bgm_sty*` tracks, chosen by byte `+0x1016` of the mode block; `0xff` = use the stage BGM). The 40-byte records at `*0x41b21c` indexed by fighter id (`0x1d4568` / `0x1d4688`) are the per-fighter records of the `MODE DATA` pool that the battle phase 0x14 reads (`03-engine-and-game-flow.md` 2.3) [C code, 2026-11-21; corrected: earlier "the per-character victory/ending jingle", with `+4` a track number]: `+8` the BGM (-2 the track of the record's stage `+4`, i.e. AFS `3n` through `0x27cec8`; -1 a fade-out over 30 frames; else a direct index, `0x27cfe0`; volume 0.42).  The pool stays zero in the arcade, so no fighter's music comes from it.

### 5.3 Sound-effect requests and the bank table (2026-10-19) [C code; the live table read through PINE]
The sound engine object 0x45f678 keeps its PHDp sub-banks in one list (`+4` the first, `+0x10` their sizes; FUN_00274120 walks
it) and per bank the first handle `+0x94 + 4 bank` (FUN_00273fb8: handle = first + sub). Live (B03, an attract bout):
* **bank 0** = handles 0..7: subs 0..2 banks 0..2 of the global container **a2/0001** (57 / 63 / 43 entries) and **sub 4 its bank 3**
  (54 entries, the system sounds below: FUN_00279258 registers the container's bank index 3 as sub-bank 4, its waves first copied
  to the resident buffer DAT_0053c604 [B03 0x53c004]) [C code, 2026-11-23; corrected: earlier "subs 0..3 the global container,
  4 another 54-entry bank"]; sub 3 the bank of FUN_0027a878 (a 1-bank mmp: mode 0x12's file, task method 0x198e78, and chunk 1
  of the container of the screen task FUN_00307288) [C code]; **in the attract sub 3 is empty** [C live, 2026-11-25, the object
  0x45f078 [B03] read through PINE: the handles 0 .. 7 of bank 0 have the sizes 0x1400, 0x1400, 0x1000, **0**, 0x1400, 0x400, 0x100,
  0x100 (the array at +0x10 = 0x4646f8), and the PHDp headers (entry count u16 at +8) at the running offsets count 57, 63, 43, then
  sub 4 = 54 at the offset sub 3 would have: FUN_00273b68 puts a zero-sized sub at the next one's address, so the earlier reading
  "54 entries in sub 3" was sub 4's data at sub 3's offset; the attract registers no sub 3, FUN_0027a2c0's callers do not run in the
  arcade's flow]; 6 / 7
  the fighters' own banks, CHAR chunk 2 (3 entries each, Cervantes' 2; **the SE table never names sub 6 / 7**: code asks for them
  directly, "The fighter's own bank" below);
* **banks 1 / 2** = side 1 / 2: sub 0 the **weapon bank** (WEAP chunk 5; a fighter's own weapon nested in CHAR chunk 9), subs 1 / 4
  the two sub-banks of the **voice mmp** (CHAR chunk 8, e.g. 40 / 35 entries), 2 / 3 the CHAR chunk 6 banks (6 entries);
* **bank 3** = the **stage bank** (a4 chunk 10, 216..221 entries).
An entry is its PHDp position (= the entry's index field in every bank of the archive). **The SE request FUN_0027b4b0**
(volume, fighter, id, ..., handle; commands 2000 `PLAY_SE`, 2022 `PLAY_SE_LOOP` with the handle 0x53c648 + side x 0x24, and the
game code) reads, for ids < 0x10e, the **SE table** a2/0005 chunk 14 (`setable`, 270 lines `bank,sub,index,SE_NAME`, line = id;
FUN_0027e5d8 over its parsed copy 0x53b480): bank 1 -> side + 1; a stage index below 0xbe moves by **19 x DAT_00425d20[side]** (the
surface under the fighter: the stage bank holds 19 step / landing / down sounds a surface class); bank 0 sub 1 index 0x2c is the
silent dummy; then the key-on FUN_002754c0 `{bank, sub, index, ..., f32 volume, ..., u16 group DAT_00464c30[side][bank][sub]}`. The
ids 0x62..0x64, 0x6c..0x6e, 0x71..0x73, 0x85..0x8e, 0x8f and 0xe7 are remapped first by the hit / round / opponent state (6020 of
the scripts' 126004 requests: 108 = 0x6c 5501 times; ported, `SoundSE.request`: 0x62..0x64 the stage's fall sounds 19 surface +
0x69 - id via FUN_0027b040, 0x6c the own attack's hit DAT_00464b60[class % 7][min(span, 3) - 1] (0x75 without a record),
0x6d / 0x6e / 0x71..0x73 by DAT_004648d4, 0x7a / 0x8f the opponent's attack DAT_00464b08 / DAT_00464bb0[class][sub-class] on its
banks (0x8f first the layer DAT_00464b90), 0x85..0x8e on the opponent's banks, 0xe7 first global entry 0x30; 0x7a with the
requester's hit-strength class +0x3a68 above 1 keys on three layers: the sound at 0.8 volume panned 0xffc0 and 0x40 (the second
with key-on mode 2) and line 0x20 (the opponent's class 5) or 0x1f at full volume) and the class nibbles start other paths
[C code]: 0x3000 a stage-bank entry, 0x2000 stops every sound (FUN_0027ccc0: groups 1..6, 10, 0x1f, the stage's loop voices'
flags, both sides' voices), 0x1000 the side's (FUN_0027cd98: groups side + 1 / 3 / 5, its voice), 0x4000 nothing (FUN_0027b2b0
is empty); all ported (`SoundSE.request`; the viewer stops its players, for 0x2000 the stage loops too [L]). Line 0x23 plays
through FUN_002751d8 while DAT_00464e79 is set and a handle (param 5) keys on the side's tracked voice 0x53c648 + 0x24 side
(not modelled). FUN_0027c3f0 plays
a stage-bank entry directly (the water splash 0xc6..0xc9 by weight, FUN_002ed958). **FUN_0027c338 [0x27bd80] (id, class)**, behind the same
gate, plays the stage bank's entry 19 class + id for the ids 0x10 .. 0x12 alone, centred at volume and pitch 1: 0x10 when a hit
breaks pieces of a breakable group (FUN_00170b48 [B03], the class = the group's code & 0x1f), 0x11 a wall's crack (FUN_001c0b08
[B03], and the K.O. replay's record 6 with its class byte), 0x12 a wall hit (the stage push); in many banks the entry is the
silent dummy [C code, C data; ported 2026-12-24: `SoundSE.surface_request`, `BoutViewer._surface_sound`; before, the port dropped
the stage push's two and never asked for the third]. **FUN_0027c460** plays a stage-bank entry at a point
(the stage effects and gimmick objects: thunder, meteor, flip-book strips, fire arrows, bats, cannon splashes, animals, wall clips;
`stage-geometry.md` 3.1 / 3.3) [C code; L for the camera roles]: with E = FUN_00135d60 of the camera (the blend of its views: the
eye) and T = the camera's +0x20 (the look-at point), a = (heading(T - E) - heading(P - E)) x 360 degrees (heading = atan2(x, z) in
turns), the key-on gets volume `3 / sqrt(|P - T|)`, pitch `1 + 0.1 cos a` (FUN_002754c0 takes `1200 log2` of it in cents: 1.1 ahead
of the camera, 0.9 behind) and pan `(short)(a x 128 / 180)`, less 256 above 64. Every stage sound is gated by FUN_002780f0 (silent in
the scenes 6, 0xd, 10, 0x24 (DAT_0041ad08) and with DAT_00419d1c set, unless DAT_0055bd63; corrected 2026-11-23: earlier "the game
modes"). The stage load task (A10 0x1e9d38, `STG_MDL`) loads the stage's bank from its chunk 10 `STAGE SOUND` (FUN_0027adb0) and
registers the model's node records, the gimmick objects among them (FUN_00117318, not in game mode 3), in every scene that loads
a stage, and keys on the loop voices (FUN_0027c690, with FUN_0027de68 and FUN_00279f60) only in the battle loader's scene 0xb;
so the picked stage's gimmick sounds pass the gate in the select (0xb is not gated) and the title's and the ranking's stage (6,
0xa) are silent unless SOUND IN ATTRACT MODE, without loop voices [C code, 2026-11-28]. Every stage bank's entries 0xbe .. 0xd0
(the loops', the gimmick objects' and the effects' sounds) name bus 11, the loops' bus [C data: the 41 banks with those
entries], which the select's and the mode select's set-up silence (slider 4 at 0, `GameFlow.menu_sliders`): in the select and
the mode select those sounds key on unheard, in the title and the ranking (sliders reset to 1.0) they sound with SOUND IN
ATTRACT MODE on [C code + data, 2026-11-28]. Ported in the views without fighters by `remake/engine/stage_run.gd` (`StageRun`:
the requests through `Bgm.allowed` at `SoundBus.gain`, the select's loop voices with the bus 11's ramp; corrected 2026-11-28:
earlier "the port drops those scenes' requests"). Ported: `SoundSE.positional` / `stage_mix`; the viewer plays it at the game's volume, pitch and pan word
through `VoiceRoom` (5.1 "The voices") [corrected 2026-12-24: on an AudioStreamPlayer3D, which panned by the direction]. The stage's loop voices (FUN_0027c690 / FUN_00279958, the table 0x45f9f0) and the type-68 sound
objects: `stage-geometry.md` 3.3 "Stage sounds". An entry's pitch word gives the rate
(`x 48000 / 4096`), its last ADPCM block's flags 3 a loop from the block flagged 4; its other fields: `formats/mmp.md` 2.1.
Ported: `tools/se_export.py` (banks -> PCM + index, the SE table; `make assets`: `sounds/`, named in the fighter / stage glb
`extras.sc3_sound`), `remake/engine/sound_se.gd` (`SoundSE`: the table path, the stage bank), the viewer's `BoutSound` on `VoiceRoom`
(`--sound=off`; the remapped ids are counted in `SoundSE.unported`).

**The fighter's gear** FUN_0027a178 [B03] (chunks 6 / 7 of the CHAR file, the engine's sub-banks 2 / 3 of bank side + 1; 171 / 42 of the
379 files have one): what clothes and armour sound like at steps, falls and heavy hits, in the voice groups 3 / 4, panned like the steps, behind the
sound gate alone (neither the result lock nor a curtain) [C code; ported 2026-12-24, `SoundSE`, `tools/se_export.gear_banks`].

**The scripts' other sound commands** [C code, 2026-12-24]: 2013 keys on SE 0x9c (the scabbard) at volume 1.5 (486 calls, 27 packs)
[corrected: "stop the fighter's sounds"]; 2022 keys on with the side's handle and 2023 stops that handle; 2024 is FUN_0027c7e0(side); 2002 FUN_0027c310(0, n),
2003 FUN_0027c480(n), 2014 nothing, 2016 the voice sequences' cursors to 0 (the last four in no pack); 2018 / 2019 the body's impact (`06` 8.0.2) and 2007 a landing's dust
(`06` 8.0.10).

**The system sounds** [C code, 2026-11-23; ported]: `FUN_0027ca38(id, delay)`, behind the stage sounds' gate FUN_002780f0 (with
DAT_00419d28 = 8 and stream 0 playing it first stops the streams 0 and 1), keys on entry `id` < 0x36 of bank 0's sub-bank 4 =
a2/0001's bank 3 (`FUN_00275860(0x45f678, 0, 4, id, delay, 0, 0)`: default volume, centred) while the result lock DAT_00419d4c is
clear; id 0x18 keys on bank 0 sub 1 entry 0x2c, the silent dummy, at delay + 4. The bank's 54 entries: 46 samples at 19,992 Hz
(e.g. 0x16 15,232 samples, 0x17 21,700, 0x1c 11,816) and 8 dummies of 56 samples at 7,992 Hz (0x35 among them). Callers: the
battle load's 0x1c at its counter 8 (`03` 2.4.1), the K.O. replay end's 0x35 (FUN_0027ce18, `06` 2), phase 5's result task's YOU
WIN 0x16 / YOU LOSE 0x17 and its step's 0x18 (`06` 2 "Phase 5's result task"), the DRAW letters' 0x1a, the round call's 0 / 0xc /
0xd / 0x33 and 0xe 80 frames later, the K.O. text's 0xf / 0x11 / 0x12 / 0x13 / 0x15 (4.5; 2026-11-24), FUN_001f6538's 0x1c (mode
0x12). **The numbers** `FUN_0027cb20(n, delay)` [B03 0x27c568] (the round call's BATTLE n, 0x24 frames on) key on sub-bank 4's
entries directly (`SoundSE.number_keys`): n + 1 up to 10, n + 0x12 up to 20, a round ten (n - 30) / 10 + 0x27, else the tens
(n - 20) / 10 + 0x26 and the unit n % 10 + 1 the tens word's length later (DAT_00464da8 [B03 0x4647a8]). Ported:
`SoundSE.system_request` (`se_global` bank 3), `RoundFlow.key_system` (the lock; the gate FUN_002780f0 is the host's `SoundSE.allowed`,
asked on every key-on like the other sounds', `test_viewer.gd`), the viewer's `_system_sound` (centred, after the replay end's stop) (`test_sound_se.gd`, `test_ko_replay.gd`,
`test_viewer.gd`).

**The global bank's table sounds** [C code, 2026-11-24; ported]: `FUN_0027d318(n)` keys on, for n < 5, the pair (sub-bank, entry)
n of the table 0x4d59e0 = (0, 17), (2, 10), (2, 5), (0, 2), (2, 11) through `FUN_002752a8(0x45f078, 0, sub-bank, entry, 0, 0, 0)`
(B03 addresses: 0x45f078 is the engine object A10 places at 0x45f678) on bank 0 (a2/0001's banks 0 .. 2 are its sub-banks 0 .. 2),
with no gate of its own [L: the key-on's volume and pan taken as the defaults].  Its one caller family is Legend's name entry
(`03` 2.4 "Legend's name entry"): 0 the cursor's move, 1 a character or a blank, 2 BS, 4 the rejection box (dead code); 3 has no
caller found.  Ported: `SoundSE.global_request`, the flow's `BattleText.SOUND_GLOBAL` requests played by `game/arcade_sound.gd`.

**The global bank's sub-bank 0** [C code, 2026-12-11, B03 0x27c310 / 0x274f08; ported]: `FUN_0027c8c8(pan, n)` [B03
0x27c310] takes n below 0x39 (sub-bank 0's 57 entries), passes the gate FUN_002780f0 unless n is 0 or 0x1e, and keys on
through `FUN_002754c0` [0x274f08] the request {bank 0, sub-bank 0, entry n, volume 1.0, pitch 1.0, pan (short)(pan x -256)
(+ 0x100 below -0x7f), voice group 0xffff (the entry's own) or, for n = 0x1e, group 0} (on the entry's bus 5 either way) [corrected
2026-12-24: read as the bus]. These are a2/0001's bank 0 entries: 57 samples of
0.06 .. 1.4 s at 14 .. 32 kHz, bus 5 (0x24: bus 12), voice group 29. All 94 call sites of B03 pass the pan 0.0 (`mtc1 zero`,
or at 0x1f10d0 / 0x2c3c68 a register the decompiler shows 0), so every one is centred [C code]. By their callers they are interface sounds:
entry 1 is the mode select's and the windows' cursor (`03` 2.4), 7 .. 0xc the name entries' keys, 0xd the curtain's close,
0x1a the challenger's, 0x29 .. 0x2b the result rows' slide, landing and count, 0x2c .. 0x2f Legend's points and grades. They
are not voice.afs lines. The port and the docs called them "the narrator's line n (voice.afs 24800 + n)" [corrected
2026-12-11]. Ported 2026-12-11: `SoundSE.sub0_request` (the group 0 of 0x1e, nothing from 0x39), `GameFlow._sub0_sound` (the
gate; the curtain's, the challenger's, the menus', the name entries' and the rankings' entries, and through it Legend's
screens), `BattleText.SOUND_SUB0`, played by `ArcadeSound` at the default volume x the bus's gain (`test_sound_se.gd` `_sub0`,
`test_arcade_sound.gd`, `test_game_flow.gd`). The K.O. texts' 0x8000 sounds and the letters' GAME OVER line are not among
them: the K.O. text's task FUN_001f6928 and the letters' init FUN_001f7460 [B03] call the narrator's stream FUN_00276d60(n, 1)
(5.1 "The streams' levels"), which `BattleText.SOUND_NARRATOR` names [corrected 2026-12-11: this paragraph's first version
listed them as FUN_0027c8c8's]. Never taken: the calls of FUN_0027b6d8 and FUN_0027ced0 (entry 0x1c) under DAT_00464878,
which only the sound tables' init FUN_002790a8 writes, with 0 [C code]. FUN_00259588's 13 sites (entries 1, 3, 0xe, 0xf,
0x11) are the menu system's item handler, whose menus the arcade does not open (4.6). The wrappers at 0x19f310 .. 0x19f580
[C code, 2026-12-12] key on, by the side they take (P1 / P2): `FUN_0019f310` 0, `FUN_0019f330` 8 / 0xb (a confirm),
`FUN_0019f368` 9 / 0xc, `FUN_0019f3a0` 7 / 0xa (a cursor; 1 in the mode select's scene 7, `DAT_0041a708`), `FUN_0019f4b0` 0x1d
(both sides), `FUN_0019f4e8` 0x10 (both sides), `FUN_0019f580` 5 (a refusal); `FUN_0019f400` (2) and `FUN_0019f478` (0x1f / 0x20)
have no caller. The character and stage selects' sites are `04` 2.2.2 "The sounds" (ported); the wrappers' other callers
(0x1945b8, 0x196318, 0x199f80, 0x19ea20, 0x1a2750, 0x293630, 0x2b4da8, 0x2b7a48, 0x2c0660, 0x2c3c68, 0x2c4540, 0x2c4a20, 0x2d7828,
0x2fa430, 0x304c08, 0x305418, 0x305798) are mapped below. 0x254108 / 0x2541f0 are the menu
system's opening (`FUN_00254108` from 0x1999d0 / 0x199bc0 and the select's unreached 0x2619c4, `FUN_002541f0` from 0x307f70 ..
0x307fe8): entry 0xe.

**Every call site of sub-bank 0** [C code, 2026-12-23; closes the open list]: heard in the arcade: entry 0, FUN_0019f310(0) from FUN_0019ea20 (a player's
Start: join, challenge, continue; the mode select's commit; the other side in EVENT MODE); 7 / 0xa, FUN_0019f3a0 (the mode select's cursor, the
training's CPU mode change, always 7); 0x1e, FUN_002719c8 from the I/O board's poll FUN_001542e0, once a coin while DAT_00457338 [B03] is set; the windows' 0xe /
0xf (4.2: 0x2d0e40 .. 0x2d0ee0); the name entries, Legend's screens and the results (0x293630, 0x1a2750, 0x2b7a48, 0x2c0660 .. 0x2c4a20, 0x2fa430, above).
Ported all (`GameFlow` START_SOUND and the coin, `Training.moves` -> `BoutSound.round_sounds`, `GameWindow.take_sounds`).  Never heard: 0x18cbe4 is the
motion command 2002 (FUN_0027c310(0, id)), which no script calls; 0x1fde50, 0x1f6b40 / 0x1f6e30, 0x2d7828, 0x302300, 0x255480 .. 0x255758, 0x199f80,
0x37c730, 0x2a4680, 0x304c08 / 0x305418 / 0x305798 and FUN_0019f5a0 / FUN_0019f5d8 are not reached; 0x1945b8 / 0x196318 belong to game mode 0x12.


**The fighter's own bank** [C code, 2026-11-23; ported]: `FUN_0027d1b0(delay, fighter, entry)` is `FUN_00275860(0x45f678, 0, 6 + (fighter
+0x22c0 & 1), entry, delay, 0, 0)`: a key-on of entry `entry` of bank 0's sub-bank 6 + the fighter's slot (CHAR chunk 2, the first
mmp bank of the file) at the default volume 1 and a centred pan, refused when the sub-bank has fewer entries (FUN_00275860 +8). The
bank is **one per fighter block, shared by its 12 files** (30 distinct banks in the 322 CHAR files, [C data]): entries 0 and 1 are
samples of 0.45 .. 1.2 s at 19,992 Hz (9.3 .. 23.1 k samples, a different length per fighter), entry 2 a 56-sample dummy at 7,992 Hz
(Cervantes' bank has no entry 2). What they sound like is not known (not listened to; per-fighter lengths hint at a call [H]).
Callers [C code]: entry **1** by the K.O. replay's narrator task FUN_001b29f0 once the narrator's line has ended (docs/06 2 "Phase
4's presentation"), and by the battle load's step FUN_001a7e30 at its counter DAT_00419d04 = 0x47 (for DAT_00419dcc's fighter, or
the one at +0x22cc of DAT_00419dd4's when DAT_00419d12 is set; only when `DAT_00419d1c == 0 && DAT_00419d4c == 0` and the mode is
none of 7, 10, 0xf, 0x10, 0x13, nor 0xd with FUN_001eb1f0() == 1, nor 0x1b with DAT_0041a7f0 set; docs/03 2.4.1 "The battle load";
ported 2026-11-23 with the load, `engine/battle_load.gd` [corrected 2026-11-23: earlier "not ported, its counter has no counterpart
in the port's phase 6 / 7 frames"]); entry
**0** by phase 5's result task FUN_001f67f8 (the init of the class 0x4b32c0 [B03 0x4b2cc0], from FUN_001f8260) at phase 5's
frame 0 for the winner `DAT_00419d1a`, with `DAT_00419d13` set outside the game mode 0x15, beside "<NAME> WINS" (docs/06 2
"Phase 5's result task"; ported 2026-11-23); FUN_001f6538 (mode 0x12 only, which the arcade never stores) asks entry **1** with
a delay, after the system sound 0x1c [corrected 2026-11-23: earlier "the same sound", read as entry 0]. Ported:
`se_export.char_bank` (`make assets`: `sounds/se_<sha1>`, named `extras.sc3_sound.char` in the fighter glb),
`SoundSE.char_bank` / `char_request(slot, entry)` (the viewer fills the side's bank from the glb), `RoundFlow.own_sound` (the
battle load's entry 1, the replay task's entry 1, with the host's `narrator_busy`, and the result task's entry 0; the viewer plays the narrator's lines on
a channel of their own, outside the SE pool, so a busy pool or an SE stop never ends the line early [L]) (`test_sound_se.gd`,
`test_ko_replay.gd`, `test_battle_load.gd`, `test_viewer.gd`).

### 5.4 Voices, voice sequences and the lip sync (2026-10-19) [C code]
* **Voice lines** FUN_0027bc90 (fighter, id, variant, ...; command 2001 `PLAY_VOICE_LINE`, the sequences, the game): ids with
  0x4000 drive the face: 0x4000 FUN_001d40b8(variant) as a command's expression, 0x4001 the eyelid mode alone, 0x4002 the brow factor
  +0x465c = variant / 65535 alone [corrected 2026-12-26: the port set the expression `variant` after the last two as well].  All of them come
  after the function's first tests, a variant above 399 and the sound gate (FUN_002780f0): of the packs' 0x4002 calls 524 pass a
  half such as 12902 and do nothing.  Forced in attract bouts with the sound on, `0x4001` 4 and `0x4002` 300 / 0 leave the eyelid mode 4 and
  the factors 300 / 65535 and 0 [C capture, `sprite_calls3.json`, `tools/sprite_capture.py capture --script --sound`].  While the result lock `DAT_0041974c` [B03; A10 0x419d4c] is set, any 0x4000 id sets expression 1 and no line plays [C code]; ids below 0x100d resolve through FUN_0027e138 over the voice package's **voice table** (CHAR chunk 8
  part 2: 64 s16, `sub << 12 | first entry`, -1 = line 13's entry with variant 0) to the side's bank, sub 1 (`sub` 0) or 4 (`sub`
  1), entry `first + variant`, which must exist; the key-on's pitch is `min(1 + fighter +0x2614 / 8, 1.05)`, its volume 1.0, its
  pan 0 (centred) and its bus the entry's own (0xffff) [C code, B03 0x27b6d8, 2026-12-12].  Before the table: a variant above 399
  returns at once; the line is refused when the side's registered voice character (`DAT_00464888[side]`) is not the fighter's
  `+0x2332` (0x18 never speaks); under the K.O. replay (`DAT_00419838` [B03]) the side's recorded line plays (sub, entry, pitch
  `0x464860 ..` [B03]) before any rule below.  In a running battle (`DAT_00419702` [B03; A10 0x419d02] = 1) in the phases 2 / 3
  a fighter with the round result `+0x39d8` 1 or 2 says line **0x100c** variant 0 whatever was asked, with 3 (ring out) the same
  but nothing while its root y `+0x4424` is below -2.0, with 4 or more the line asked.  Else the lines **2, 3 and 5** (not 4)
  ask `FUN_00283f10`: the side's first lip-sync channel in state 2 (speaking), else the second, is sampled by `FUN_00283a38`
  (the lip sync's sample below: 0 / 0 when the channel's character is not the fighter's `+0x2332`; the sample moves the
  channel's time on, a second step in that frame); with a level above 0.01 the function starts again with line 6 and the
  mouth's shape as its variant.  A keyed 0x100c sets `DAT_00426450` [B03] + 4 side, which nothing reads; a key-on that
  succeeds makes the side breathe 0.4 s (`FUN_0015c928`, the type-24 breath).  For line **0x1008** with the fighter's s16
  `+0x25b6` = 1 the variant below 6 moves on by 6 and one above 0xb by 2 (6 .. 0xb unchanged) [C code, B03 0x27b6d8 /
  0x283f10 / 0x283a38, 2026-12-12; corrected: earlier "what writes `+0x25b6` is not traced" and "`FUN_00283f10` and those
  rules not read"].  `+0x25b6` is status value 0x21 (`07` "status value array"), **Tira's mood** (fighter id 0x23: the face
  controller's 0x27 / 0x26, `FaceCtl.state_expression`): set by her scripts (the common motion 0's 50 / 50 roll, query 0x7f,
  for her resource id 35; her select confirm clip 109; the KH11 packs' motion 0x322e, a switch for her id only; her packs'
  motions), switched by `FUN_001e7b20` [B03 0x1e7638] in every frame of the 1ST task after the landing when she has just come
  to lie (flag 3's delta byte, last frame's) more than 30 frames after her last switch (count `+0x1e130`), cleared at the
  spawn (`sc3_fighter_spawn`) and, but for her, at every round start (`FUN_001d6918` [B03 0x1d6d44]); no a3 scene sets it (command 4022) [C code +
  data, 2026-12-12].  **In the remake**: `SoundSE.battle_line` (the result and the mouth rules), `MotionVM.tira_mood`,
  `FighterMotion.round_init`; the viewer plays the bout's table lines centred (`BoutSound.play_centred`, the key-on's pan 0; corrected
  2026-12-12: it played them in 3D at the fighter, fading with the distance), the select's previews too
  (`SelectView3D._voice_lines`, `SoundSE.fighter_line` / `voice_pitch` / `voice_variant`); `tests/test_sound_se.gd`
  `_battle_line`, `test_motion_vm.gd` `_tira_mood_unit`, `test_viewer.gd` `_voice_centre_checks`; the breath after a table
  line's key-on runs too (`BoutViewer._breathe` from `BoutSound.voice_line`, as command 49's; not after a streamed line or a face id
  0x4000; `test_viewer.gd` `_breath_checks`).  **Blend channel 6** (`+0x2614`, the pitch's word) is the voice's **tension**,
  written by `FUN_001e7b20`'s first part [B03 0x1e7638] in every frame of the 1ST task after the landing, for every fighter,
  before Tira's mood: 0 unless the battle kind `DAT_00419d1c` is 0 and the memory profile 1, else `min(match + life, 1)` at
  once (rate -1), each part times the phase's scale (1 in the phases 2, 3 and 10; 0.3 in 5, 7, 8 and 9; else 0).  The match's
  part (`FUN_001e7850` [B03 0x1e7368]): in the modes 1, 3, 0xd, 0x12 and 0x19 the round `DAT_00419d22` x 0.125 / the rounds to
  win of both `DAT_0041a6e4`; plus, with two humans (`DAT_00419d12`), the other side's versus wins over this side's (`+0x51e8`,
  at most 16) x 0.275 / 16; else in the modes 8 / 0xf nothing (the whole part 0); else the run's battle `DAT_00419d20` past 5
  (past 2 in the modes 4 / 6) x 0.275 over the run's battles past it (`DAT_0041a6e0`; mode 6: the share x 0.5).  The life
  part (`FUN_001e7a60` [B03 0x1e7578]): how far the fighter's life (`+0x3a0c` x `+0x3a00`) is behind the other's, at most and
  over the larger maximum life `+0x3a08`, x 0.25; with a round time limit `DAT_0041a6b4` the seconds below 20 (`DAT_00419d94`)
  x 0.1 / 20 too.  The products and sums round toward zero, the quotients to the nearest (x / 0: the largest float).  A
  Standard battle 7 of 9 in round 2 of 4, 120 of 240 behind with 15 s left, gives 0.35 in phase 2 (pitch 1.04375).  The run's
  battles are written by `FUN_0019f920` [B03] before the match set-up `FUN_001a0868`: 9999 with two humans, else 9 in mode 1,
  9999 in 3 / 0xd / 0x19, 12 in 0x12, 8 in 0x1b, other modes keep it (and its copy `DAT_0041a6f0`) [C code, B03 0x1e7638 /
  0x1e7368 / 0x1e7578 / 0x19f920 and the jump tables 0x4c3ee0 / 0x4c3f50 / 0x4c3fa0, 2026-12-12; C capture: channel 6 equals
  the game bit for bit on every step of `ai_standard1.json` (battle 1) and `ai_training1` / `2.json` (run 0), which holds the
  round, life and clock parts and the phase scale; the run's share (battle past 5, x 0.275 over `DAT_0041a6e0` past 5: 0 on
  every captured step) and the versus part stay C code, the writer `FUN_0019f920` too].
  The port: `MotionVM.voice_tension` / `match_tension` / `life_tension`, `Bout.run_length`; `test_motion_vm.gd`
  `_voice_tension_unit`, `_run_length_unit` and the capture check's channel 6.  The fighter's reset `FUN_001d6918` (every
  value and channel it writes) is ported too, `FighterMotion.round_init` (`06` 2.2 "The fighter's reset").  The streamed lines (0x200e .. 0x2010) are centred too: `FUN_002772f0` [B03] sets the ADX
  handle's output volume and no pan, and `FUN_00277090` hands it the fighter's read buffer `+0x431c` (adxf_ReadNw's 64-byte
  aligned 'buf'), not a place [C code, 2026-12-12; the CRI default pan of a mono line centred L]; the viewer plays them centred
  (corrected 2026-12-12: at the fighter, panned by its direction).  The mood is checked against the game: value 0x21 equals it
  on every compared step of the 13 motion captures with Tira that were run (`motion_world1..6`, `motion_attract2` / `3`, `ai_ability1` / `2`, `ai_attract3`, `ai_stats1`,
  `ai_training2`: 78 245 steps of both fighters, about 40 switches by `FUN_001e7b20`, a few of them in the same frame as a
  script's, which leaves the value as it was; `test_motion_vm.gd` carries the clock `+0x1e130`, which no capture holds,
  `_mood_clocks`) [C, 2026-12-12: the switch on the lying delta; the 30-frame hold stays C code, no capture held a second lying
  within it].
  The line picks and the centred key-on follow the code only (the captures hold no sound requests; not listened to). The **streamed
  lines** 0x200e (entrance), 0x200f (victory) and 0x2010 (event) go through FUN_002778a8: FUN_00277068 gives line `n` = variant,
  + 0x32 or + 100, FUN_00276200 the **voice.afs** index `((language x 31 + slot) x 200 + n) x 2` (the lpb; the ADX follows; slot =
  the position of the fighter's +0x2332 in DAT_004d6338 = [0 .. 9, 11 .. 15, 17 .. 23, 26, 30, 34 .. 39, 48], language =
  DAT_00419e40 with an alternative voice; `formats/afs.md` 5), streamed by CRI ADXT with its lip sync on the second channel
  (FUN_002842a0 / FUN_00284318). FUN_0027e1d0 only computes a subtitle index for the empty FUN_00283d78. Commands 62 and 2025 call
  FUN_00283d80, which looks up a text and calls the empty FUN_00283d78 (subtitles; nothing in the arcade build).
* **Voice sequences** (command 2015, FUN_00278588; the `voiceseq` task FUN_00277fa8): the voice package's **vtb** (part 1, `vtb\0`):
  u32 +0x18 the sequences' offset, +0x1c the group count, groups from +0x20 (s16 first, s16 cursor, s16 count, pad), sequences of
  0x84 bytes (from +4 up to 16 steps `s16 delay, u16 voice id, u16 variant, pad`, ended by delay -1). A request (group, variant: -1
  the cursor, which then advances mod count; -2 random; else the given) puts the sequence `first + variant`'s steps into free slots
  of the side's 24 (state 0x53c698 + 0x130 side: s16 countdown = delay / DAT_00399570, id, variant, fighter); every frame each
  running slot counts down and at -1 plays its line (FUN_0027bc90(..., 7)). Steps with id 0x4000 make expressions, 0x200e round lines.
* **Lip sync** (FUN_00283e60 load, FUN_00283f50 start, FUN_00283ff0 sample, read by FUN_002844c8 for the face controller): the
  voice package's **multi-line lpb** (part 0, version 0x102): +0x14 frames, +0x18 frame data, +0x1c groups (= the voice sub-banks),
  +0x20 + 4 g the lines a group, line records from +0x40 (0x54 bytes: s16 first frame, s16 frames, text), frames of 14 bytes as in
  `formats/lpb.md`. A voice key-on hands its request's tail {fighter, group, entry, pitch} to FUN_00273c78 -> FUN_00284318, which
  starts that line on the side's channel (DAT_00465d60 + 0x4c side; groups past the file's on the second channel 0x465e90): time
  4, rate = pitch x DAT_00399570; each sample reads frame `first + int(time)`: shape `% 5`, level / 65535, then time += rate,
  until time reaches the line's frames. The face controller puts layer 3 on pose `shape + 0x16` at weight = level (and the brows by
  level x its factor). Ported: `tools/se_export.voice_package` (voice bank, voice table, vtb, lines -> fighter glb
  `extras.sc3_sound`), `SoundSE.voice_request`, `remake/engine/voice_seq.gd` (`VoiceSeq`), `remake/engine/lip_sync.gd` (`LipSync`
  -> `FaceCtl.lip_sync`, the second channel `lips_b`), `SoundSE.stream_line` over `convert.py --audio`'s `audio/voice_NNNNN.wav`
  / `.json` (`SC3_AUDIO_DIR`); the viewer plays 2001 / 2015 and `--voice=I[,V]`
  (2026-11-02: the fighter glb of a fighter with two voice sets also holds the other CHAR half's package as `extras.sc3_sound.voice_alt`, the keys of the
  main package; the viewer's `--lang=ja|en` picks half A or B, `FighterRig.sound_extras`; `04-content-tables.md` 2.2)
  (`docs/samples/remake/viewer_0008_voice_lip_sync_off_on.png`: Mitsurugi's line 2, mouth shut without the voice, open with it).

## 6. Open questions

1. ~~BGM id -> `bgm.afs` index and stage -> BGM mapping~~ **closed** (section 5.2; the stage-select table columns `x`/`b` are unrelated to BGM).
2. Meaning of VU1 program sets A/B/C beyond the selection flag; need a VU disassembler pass (`vu1MicroMem.bin` from a savestate will also show which set is active).
3. Exact view-context roles (the five `0x3945d0 + n*0xe70` blocks) and the GS memory allocation (FBP/ZBP/TBP of render targets).
4. Kanji part of the glyph code; `$`/`#` markup semantics are inferred from usage and need a runtime check.
5. How the camera director picks between the pre-authored a4/a5 camera tracks and procedural cameras per mode.
