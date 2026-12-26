# Archive 4 of `root.olk`: STAGES (arena environments)

Sub-archive #4 (olnk base 0x7737000, 838 slots, 181 non-empty, 237.5 MB; see [olnk.md](olnk.md)).

**Key finding: archive 4 contains the fighting STAGES (arenas): 65 stage containers (44 distinct stages after merging variants) and 116 camera
track files. It does not contain characters or character motions.** [C]

Status legend: **[C]** confirmed (script over all files and/or visual verification), **[L]** likely, **[H]** hypothesis.
Decoder: [`tools/a4_parse.py`](../../tools/a4_parse.py) (tests: `tools/test_a4_parse.py`); byte-level format of the model blob, draw list, textures and collision
table: **[stage-geometry.md](stage-geometry.md)**; per-file catalogue: [`docs/data/a4_catalog.csv`](../data/a4_catalog.csv);
samples: `docs/samples/a4/`.

## 1. Why "stages" [C]

* The GS texture packs inside the slot-0 blobs decode (a4_parse export, all 5,946 descriptors) to sky panoramas (sunsets, storm clouds, milky way,
  island lake), cliff/stone/marble/wood/brick tiles, lava, water, flame sprite sheets, lens flares, tapestries, paintings, a world map,
  and (a4/0778) the "SOULCALIBUR III" logo: `docs/samples/a4/a4_0000_textures.jpg`, `a4_stage_texture_overview_{1,2,3}.jpg`.
* The geometry (2.3 M vertices, 55,724 triangle-strip packets) is **world-space, 1 unit ~ 1 m**, e.g. a4/0000 = a circular grass/stone ring above the
  clouds in the middle of a mountain-top (previews `a4_0000_preview_a.png`, `_b.png`); a4/0284 = a square temple ring with water and doors
  (`a4_0284_preview.png`), a4/0508 = open meadow, a4/0626 = snow mountains. A wireframe of all 65 stages: `a4_all_stages_wire_top.jpg`.
* Chunk 1 is a **collision table** (floor polygons at a constant height inside a rectangle of ~32 x 34 units, outer wall boxes, grid index): it overlays the
  visual ring exactly (`a4_0284_collision_overlay.png`).
* Chunk 2 = lighting table with the *positions of point lights around the ring* (e.g. lights at (+-8, 0, +-8), (+-9.5, 0, 0), (0, 8, 0) in a4/0284), chunk 10 = a
  small SPU2 sound bank of ambient/stage effects, camera tracks orbit the arena (eye at the ring centre, target walking around the perimeter).
* Model-blob footers carry the modellers' tags and build dates 2005-07 .. 2006-01, i.e.
  these are the new/updated stage assets of the arcade build (the archive stamp is 2006-02-28).

## 2. File families [C]

| family | count | rule |
|---|---:|---|
| **stage container** | 65 | strict chunk container, N = 11 ([chunk-container.md](chunk-container.md)); slot K |
| **camera track file** | 116 | NOT a container (starts `01 00 00 00`); slots K+1 and K+3 after a container |

Containers sit at slots 0, 14, 21, 28, 40, 54, 61, 74, 88, 102, 116, 130, 137, 150, 157, 164, 176, 183, 190, 202, 216, 223, 236, 250, 257, 270, 284, 291, 298, 310,
324, 331, 344, 358, 372, 386, 400, 414, 428, 442, 449, 456, 463, 474, 488, 495, 508, 522, 536, 550, 564, 578, 592, 606, 613, 626, 640, 647, 660, 674, 688, 750, 764, 778, 792.
Slot spacing is 7 between variants of a stage and 12..14 between stages [H: one stage record = 7 slots: container, track, empty, track, 3 reserved]; slot numbers are not strictly `7*k`. The stage ids and their first slots are the executable's table 0x42a438 (`04-content-tables.md` 3) [C data].

### 2.1 Container chunks [C]

| chunk | size | content | detail |
|---:|---|---|---|
| 0 | 0.34 .. 4.2 MB | **stage model blob** `0x0b1c0e09`: draw lists, vertex packets, GS texture pack | [stage-geometry.md](stage-geometry.md) 1-5 |
| 1 | 1.8 .. 192 KB | **collision table** (grid + polygons + planes) | [stage-geometry.md](stage-geometry.md) 6 |
| 2 | 5760 B | **lighting table** | section 4 |
| 3..9 | empty | reserved (0/65 non-empty) | |
| 10 | 15.9 .. 210 KB | `mmp` SPU2 sound bank (62/65; empty in 750, 764, 778) | section 5 |

### 2.2 Stage variants (what is shared between files) [C]

Chunk 0 is **unique in every file** (no bit-identical blobs), but variants share the other chunks:

* chunk 1 (collision table) identical: {54,61} {130,137} {176,183,190} {216,223} {250,257} {324,331} {442,449,456,463} {488,495} {606,613} {640,647} {750,764} {778,792}
* chunk 10 (sound bank) identical: {14,21,28} {54,61} {130,137} {150,157,164} {176,183,190} {216,223} {250,257} {284,291,298} {324,331} {442,449,456,463} {488,495}
  {606,613} {640,647} {750,764,778}
* chunk 2 (lighting) identical only for {54,61}; **all** other pairs differ -> light sets are re-tuned per variant.
* Geometry overlap (same vertex packets bit-for-bit, `a4_parse` packet hash): {130,137} 959/959 identical, {250,257} 1066/1066, {216,223} 768/771, {324,331} 645/691,
  {14,21,28} 860/1018, {54,61} 876/1403, {150,157} 735/1205, {606,613} 167/436, {640,647} 281/821; variants of the others are re-modelled (<= 90 common packets):
  {176,183,190} (24 of 1267), {284,291,298} (37-83), {442,449,456,463} (7), {488,495} (16). Textures are largely shared in all of them.
  => A variant group is one arena built in 2..4 looks/layouts (probably time-of-day, weather or "arcade route" versions); same collision, same sound bank [L].

`variant_group` in the catalogue is the union-find closure of "same chunk 1 or same chunk 10": **44 stages (groups)**.

### 2.3 Stage catalogue [C data, H theme labels]

Groups (id = smallest slot), variants, packets per variant, collision cell size / sound entries, camera tracks `slot:frames`.
Themes are my reading of the dominant textures (`a4_stage_texture_overview_*.jpg`); they are not names from the game.

| group | slots | draw packets | cell / snd entries | tracks | theme (H) |
|---:|---|---|---|---|---|
| 0 | 0 | 353 | 1.0 / 217 | 1:601; 3:2400 | mountain-top ring over clouds, sunset sky, eagles |
| 14 | 14, 21, 28 | 1018, 1001, 964 | 3.2 / 215 | 15:376 17:1999 22:600 24:1999 29:602 31:1999 | timber/dune-coloured arena, sunset vs purple storm sky variants |
| 40 | 40 | 1384 | 2.0 / 216 | 41:690; 43:2400 | green-bronze mechanism hall with golden dial |
| 54 | 54, 61 | 1403, 1340 | 2.0 / 217 | 55:600 57:1800 62:600 64:1800 | marble temple above clouds and mountains |
| 74 | 74 | 1546 | 1.3 / 215 | 75:601; 77:1999 | rusty metal tiers, mountain backdrop |
| 88 | 88 | 1227 | 1.78 / 217 | 89:600; 91:2400 | cliffs and timber, lake with island sky |
| 102 | 102 | 1012 | 1.7 / 218 | 103:601; 105:2400 | wooden deck, purple cloud sky |
| 116 | 116 | 992 | 1.16 / 216 | 117:600; 119:2399 | gilded baroque hall with portraits |
| 130 | 130, 137 | 979, 979 | 1.07 / 226 | 131:601 133:2400 138:601 140:2400 | red cliffs, fiery dusk sky, stone wall |
| 150 | 150, 157, 164 | 1224, 1135, 1185 | 1.5 / 216 | 151:602 153:1999 158:602 160:1999 165:602 167:1999 | night castle courtyard, milky-way sky |
| 176 | 176, 183, 190 | 1275, 774, 775 | 1.42 / 215 | 177:601 179:2400 184:601 186:2400 191:601 193:2400 | mossy temple with serpent/dragon reliefs |
| 202 | 202 | 1255 | 1.0 / 216 | 203:601; 205:2400 | storm sea, junk ship, carved stone |
| 216 | 216, 223 | 775, 772 | 1.28 / 215 | 217:600 219:2400 224:600 226:2400 | steam-machinery hall, sunset sky |
| 236 | 236 | 1143 | 0.57 / 216 | 237:602; 239:1921 | rock, golden statues, purple tapestry |
| 250 | 250, 257 | 1067, 1067 | 1.9 / 215 | 251:602 253:1920 258:631 260:631 | rock cave with golden statues |
| 270 | 270 | 902 | 1.78 / 215 | 271:1200; 273:2400 | mossy ruins / cliff dwellings |
| 284 | 284, 291, 298 | 1025, 882, 993 | 1.0 / 216 | 285:631 287:2400 292:631 294:2400 299:690 301:2400 | square temple ring with water, doors |
| 310 | 310 | 1124 | 2.15 / 215 | 311:601; 313:2401 | bronze disc, lava rock, dragon relief |
| 324 | 324, 331 | 699, 699 | 1.63 / 216 | 325:600 327:2400 332:600 334:2400 | lava cavern / machinery (see also 660) |
| 344 | 344 | 1029 | 1.1 / 215 | 345:601; 347:2400 | wooden ship deck, storm clouds |
| 358 | 358 | 973 | 1.02 / 215 | 359:601; 361:2400 | painted-screen palace (phoenix, peacock) |
| 372 | 372 | 1077 | 0.91 / 215 | 373:600; 375:1999 | ruined castle fragments |
| 386 | 386 | 1234 | 2.0 / 215 | 387:600; 389:2400 | lotus tiles, karst-mountain lake panorama |
| 400 | 400 | 1042 | 1.0 / 215 | 401:600; 403:1920 | burning sky, flames, battle map |
| 414 | 414 | 901 | 0.91 / 215 | 415:601; 417:1799 | blue-tile court, sunset sea |
| 428 | 428 | 402 | 1.03 / 221 | 429:600; 431:2400 | nebula, red flesh, dead forest |
| 442 | 442, 449, 456, 463 | 1032, 311, 454, 105 | 0.9 / 219 | 443:690; 445:631 | stone walls, fire sprites, library / ship map rooms |
| 474 | 474 | 910 | 1.72 / 215 | 475:600; 477:2400 | foggy dusk forest |
| 488 | 488, 495 | 623, 583 | 2.1 / 215 | 489:600; 491:2400 | gothic arched castle, storm vs clear sky |
| 508 | 508 | 672 | 1.0 / 215 | 509:600; 511:2400 | meadow, blue sky |
| 522 | 522 | 508 | 1.68 / 215 | 523:600; 525:2400 | grass and mountains, blue sky |
| 536 | 536 | 838 | 1.25 / 215 | 537:600; 539:2400 | forest clearing |
| 550 | 550 | 962 | 0.61 / 215 | 551:600; 553:2400 | dark rock with gilded decoration |
| 564 | 564 | 1090 | 1.0 / 215 | 565:690; 567:2400 | sepia ink-painting hall (ship, elephant) |
| 578 | 578 | 787 | 1.94 / 215 | 579:690; 581:2400 | dark cosmic / desert sunset |
| 592 | 592 | 1124 | 0.66 / 215 | 593:690; 595:2400 | timber interior, ornate doors, grate |
| 606 | 606, 613 | 436, 558 | 0.6 / 215 | 607:690 609:2400 614:690 616:2400 | rugs, forest, panelled doors (interior) |
| 626 | 626 | 797 | 1.0 / 215 | 627:690; 629:2400 | snow mountains |
| 640 | 640, 647 | 821, 607 | 0.99 / 215 | 641:690 643:2400 648:690 650:2400 | plaster and stone town, torches |
| 660 | 660 | 635 | 0.4 / 215 | - | lava / machinery (shares textures with 324) |
| 674 | 674 | 949 | 1.0 / 215 | - | storm sky, carved ornaments (shares textures with 202) |
| 688 | 688 | 1103 | 0.84 / 196 | - | night courtyard (shares textures with 150) |
| 750 | 750, 764 | 34, 29 | 1.0 / - | 751:690 753:2400 765:690 767:2400 | **sky-only scene** (cloud sprites, gradient sky) |
| 778 | 778, 792 | 110, 19 | 16.0 / -, 196 | 779:600 781:2000 793:690 795:2000 | **logo / space scene** (SOULCALIBUR III logo, blue nebula; starfield in 792) |

Notes: 44 groups for 65 containers. Tracks of 442's group exist only at 443/445. Collision rectangles range from 12 x 9 to 78 x 66 units (35 distinct values).
The counts of sound entries (196..226) are table sizes; see section 5.

## 3. Camera track files [C structure, L semantics]

See [stage-geometry.md](stage-geometry.md) section 7. 116/116 parse (164,968 frames in all). The tracks store 6 floats per frame = **eye xyz, target xyz** (not
position + rotation as stated in `chunk-container.md` 4.2). Two groups by slot offset: K+1 (600..690 frames, a few 376/1200: 10-11.5 s @ 60 fps) and K+3
(1799..2401 frames: 30-40 s). Semantics [C code, 2026-10-19]: K+1 = the stage intro (the camera director's mode 1), K+3 = the long panorama (mode 0xd;
the camera stays at the arena centre and the target walks around the perimeter: a4/0003, a4/0017) behind a screen task [L]; both looped
(stage-geometry.md 7). Tracks are heavily shared (md5): 19 groups of identical files, up to 12 files each (the 690-frame, 16,664-byte intro track occurs in 12 stages, the 2,400-frame, 57,704-byte
panorama in 11 stages, a4/0043 and others).

## 4. Lighting table (chunk 2) [C size, C code for the fields of 4.1, L semantics]

5,760 bytes = `0x80 + 32 x 0xB0`, same record structure as a3 slots 21+ ([a3-scene-package.md](a3-scene-package.md) section 9, `a3_parse.parse_param_table`).
In a4 the number of used records is 9..25 (histogram: 9:2, 10:2, 11:7, 12:17, 13:7, 14:4, 15:2, 16:7, 17:4, 18:3, 19:4, 20:2, 21:1, 22:1, 24:1, 25:1) and flags
`(2,1,0)` (41 stages) or `(2,0,0)` (24). Record = `f32 x, y, z, w` (+0x00), floats at +0x10/+0x20 (intensity at +0x20), 8-byte name at +0x74, `u32 0x80000001/2/6` at +0xa0.
Decoded example a4/0284: 15 records with scrambled 7-letter names (`DLWRCIW`, `IKQEDLU`, ...) hold **point-light positions** `(x, y, z, 1)` -
`(0,0,0)`, `(0,8,0)`, `(-8,0,-8)`, `(8,0,-8)`, `(8,0,8)`, `(-8,0,8)`, `(0,0,-9.5)`, `(9.5,0,0)`, `(0,0,9.5)`, `(-9.5,0,0)`, `(-13.3,2.6,2.7)` ... with intensities 0.25 .. 1.75 at +0x20;
then `A-SPEC` (specular direction vector, e.g. (0.863, 0.505, 0.011)), `CONSTANT`, `AMBIENT` (two records each, flag words 1 and 6: the channel
masks of the background's and the fighters' lights, 4.1). The header's floats (e.g. 2.5, 0.3, 0.3, 1.0, 25.0, 150.0, 0.25, 0.95) are the stage's fog (4.2) [C code; corrected 2026-12-22:
"probably fog/ambient parameters" H].
The names, `A-SPEC` .. included, are the tools' leftovers: the loader takes a record by its kind +0x24, and the executable holds none of these strings
[C code + data, 2026-12-25; corrected: "most likely hashed references from the model nodes to lights [H]"].
The table's tail holds the **frame background** (`stage-geometry.md` 4.1 "Frame background") [C code + capture]: +0x1650 HSV (hue in
sixths, saturation, value) of the colour above the split line, +0x165c HSV of the colour below it, +0x1668 the line's height, +0x166c
the split's switch (0 / 1 / 0x80 over the stages: != 0 draws the two colours at the line, 0 one fill of +0x1650's colour over
the whole frame; FUN_00252560 -> render setup +0x74 -> +0x70, read by FUN_0012c718) [C code, 2026-11-28; corrected: "a flag,
its use not found"]. 0102: (4.4045, 0.41, 0.2), (5.63, 0.44, 0.27), 1000, 1; stages without
background words (0040, 0150, ...) clear to black.

### 4.1 Light records as the engine loads them [C code; L for the roles]

`STAGE LIGHT` (FUN_001e9c88: `sc3_container_chunk(stage, 2)` -> FUN_0022b8f8 -> FUN_0022b770 -> FUN_0022bbc0) builds light objects
(0xf0 bytes, FUN_00142248) for the light list 0x39bb70 (`stage-geometry.md` 3.1 type 7). Header: u8 +0 record count, u8 +1 version (2:
the loader runs), u16 +2, f32 +4..+0xc and +0x14..+0x20 copied to DAT_0041b424.. (+0x1c / +0x20 as `1 - x`): the stage's
**fog**, 4.2 (0284: 2.5, 0.3, 0.3, 1.0 / 25, 150, 0.25, 0.95). Records (0xb0 bytes from +0x50, loaded last to first):

```
+0x00 f32 a, +0x04 f32 b   direction angles in turns (fraction kept -> object +0x50 / +0x54)
+0x10 vec4                 colour (hue in sixths, saturation, value, 1) -> object +0xa0..+0xac (the HSV of FUN_0011b098; LgtLight
                           rewrites hue mod 6, saturation and value)
+0x20 u32                  channel mask: 0x80000001 = background lights (`bgLight`), 0x80000006 = the fighters' lights (`huLight`,
                           channels 1 and 2); a kind-1 record with the fighters' mask becomes two objects, one on 0x80000002, a
                           copy (+0x4a = 1) on 0x80000004 [C code + capture]
+0x24 u8 kind              -> object +0x35 (+0x37 = priority table 0x39bb90[kind])
+0x26 u8, +0x28 u8, +0x29 u8   -> object +0x48 bits 8..9, +0xc, +0xd
+0x30 vec3                 position (kinds 7 / 8; kind 1: a direction) -> object +0x90, w = 1
+0x50 f32                  kind 1 / 7 / 8: -> object +0x4c (range [L]); kind 6: two bytes +0x50 / +0x51 -> +0x4c / +0x4d
+0x5c u32                  kinds 2 / 6 / 7 / 8: flag -> object +0x58 (the slot group of FUN_00145378) / +0x36 = ~flag; kind 1:
                           non-zero = a fixed direction (object +0x48 = 1, +0x58 = 1, angles 0), zero = the record's angles
+0x60 f32                  kind 8 -> +0x5c; kind 9: parameter of FUN_00142e00
+0x64..+0x70               kind 7 -> object +0x60..+0x6c (cone [L])
+0x84, +0x88, +0x8c f32    -> object +0x38, +0x3c (weight: lights with +0x3c <= 0 are skipped by FUN_00145378), +0x80
```
Kinds: 1 (A-SPEC: a direction; split per fighter channel, see +0x20), 2 and 6 (directional; kind 6 sets object +0x48 bits 8..9 = 1
and takes the bytes +0x50 / +0x51 as its camera flags +0x4c / +0x4d), 4 (CONSTANT), 5 (AMBIENT), 7 (spot: +0x48 bits 8..10 = 4, cone
+0x60..), 8 (point: bits 8..10 = 6, +0x5c from record +0x60), 9 (FUN_00142e00: a kind-9 view light and a kind-10 partner linked
through +0x70, both on the record's mask; the view light is the record's pool object, cleared by FUN_00142248 as every record's,
the partner the next one, which FUN_00142d78 writes only +0x36, +0x44, +0x48 bits 8..9, +0x50 .. +0x58 and +0x70 of: its
other words keep what the object held before (0 at +0x38 / +0x3c on 0428's captures, where the port has FUN_00142248's 1.0; the
evaluation's blocks come out the same, kind 10 having no branch among its candidates); the partner is linked first [C code, B03
0x22b6d8 / 0x142e00 / 0x142d78; C capture `light_attract7.json` / `light_attract8.json` / `light_scene0428.json`: on 0428 the view
light is pool object 7, its partner 8]), 3 and others skipped. When the table has no kind 1 or kind 5 light for the background
(mask & 6 = 0) or the fighters, the loader adds defaults (kind 5: colour (1, 1, 1, 1); kind 1: colour (4, 1, 1, 1), +0x4c = 10, a fixed
direction) but links only the last one it made [C code]. The loader takes its objects from a pool of 31 (FUN_0022b690, A10
0x44a4d0..) and notes the background / fighters' ambient (kind 5) and directional (kinds 2 / 6 with flag 0) objects at 0x44c2d8 for
the light tasks (`LgtLight`). `StageLights.load_table` ports it; on slot 2 (a4/0040) and on 0428 its objects equal the captured ones in list order, in their
pool index (the port's light index) and in every word the loader writes [C capture, `remake/tests/test_stage_lights.gd` with
`SC3_LIGHT_STAGE`: `light_attract6.json` / `light_attract9.json` on 0040, `light_attract7.json` / `light_attract8.json` /
`light_scene0428.json` on 0428, the view lights' level factor +0x44 left out (each frame's update writes it from the view)]. 0284: 8 cyan point lights (kind 7, hue 3, saturation 0.9, value 0.8) at the ring corners and sides on the fighters'
channel, two directional lights per group, A-SPEC / CONSTANT / AMBIENT per group. Evaluation [C code for the structure, L for the
roles]: once a frame FUN_0012af90 -> FUN_00147e70 runs FUN_00145378 for each of the 16 channels of the light list (not per object),
at the channel's point (FUN_00147d68: vec4 at +0x600 of the list object, divided by w above 1; see "Port and capture check" below), into a 0xc0-byte block per channel: five unit directions (+0x00..+0x40), colours (+0x50..+0x90, w zeroed), +0xa0 the sum
of the kind-6 lights (HSV -> RGB by FUN_0011b260 when any channel >= 1/255, else (0.1, 0.1, 0.1)), +0xb0 the mean of the kind-5
(ambient) lights (else (1, 1, 1)). The lights of kinds 2 / 6 / 7 / 8 / 9 are weighted by FUN_00145250 at the channel point, sorted by
weight, and folded into four slots by their group (+0x58 of the object): per slot a weighted mean direction and colour, lights
behind the slot's main direction add to a back term; the dominant light is smoothed between frames (+0x1690.. of the list object,
step 1/9 .. 0.027) and the slot colours are finally scaled by curves of the overall level. Block layout [C code + capture]: +0x00 the
specular direction, +0x10..+0x40 four diffuse directions, +0x50 the specular colour, +0x60..+0x90 the four diffuse colours, +0xa0 the
ambient colour (w = 1), +0xb0 the constant colour (zero in the captures, `work/captures/light_attract*.json`).

**Into VU1** [C code]: a draw method queues render-context entry 7 with the channel's block (FUN_001078b8; e.g. the stage's
FUN_00115b08 with `channel = record byte 7`) and entry 8 with a brightness (FUN_001078f0: `sin(x/4) x` the evaluator's per-channel
+0x8c / +0xcc / +0x10c factors: `sin(+0x10c / 4 turn) x +0x8c x +0xcc` of the stage's channel 0; it scales every op 0x0b's ambient and is the
env passes' whole colour. The port held 1 for the stage until 2026-12-22, `StageLights.stage_brightness`; who writes the factors: below); the entry interpreter FUN_001050e8 keeps them in 0x70001bf8 / 0x70001be4 (clamped 0..1). FUN_00108dd0 /
FUN_00109100 build the colour constants per material (indices into the model's tables at 0x70001c14 (ambient / diffuse, 0x10) and
0x70001c18 (specular, 0x20)): ambient `0x70000260 = min(material ambient + block +0xa0, 1) x brightness` (w = 0x70001be0), diffuse
`0x70000220..0x70000250 = block +0x60..+0x90 x material diffuse`, specular `0x70000280 = block +0x50 x material specular` (+ its
exponent words); flag bit 1 doubles them (x 1.9921875, 0x3fff0000). The draw tuple `(8, p)` loads the 4 x 4 light matrix (0x700001e0..: the
diffuse directions in the node's frame, transform tuple (7 | 9 | 0xe) computes it, `stage-geometry.md` 3.2). The lit micro-program
(set A entry 27 = table word 0x109600d8, program 1) does per vertex `c = min(colour_v x (A + sum_i max(0, n . L_i) C_i), clamp)`
with L = vf24..vf26 (the matrix, one light per column), C_0..3 = vf20..vf23, A = vf19, then `ftoi0` (128 = 1). The run-time program
tables were captured (B03 0x391b80: `08960a48 109600d8 209618c0 09161d28 0a162140 0c161558 ...`; low half = instruction x 8 in set A).
The evaluator also derives the shadow direction (+0x710 + 0x10 ch), a camera-dependent specular direction (camera position context
+0x480, view matrix +0x44c) and colour smoothing (+0x810, +0x1510).

**The fighters' programs** [C code, VU1 disassembly]: a fighter's material entry (`model.md` 2.2) runs op 0x0b with flags 0x83
(ambient + diffuse) or 0x87 (+ specular), indices into its model's lighting tables (`model.md` 4), and selects with op 1 program 1
(lit: `0x01` / `0x21` set A 27 / 138 for the rigid packets, `0x41` / `0x61` set B 27 / 182 for the skinned ones), 2 (lit with a
highlight: `0x02` / `0x22` A 792, `0x42` / `0x62` B 542 / 701) or 3 (the env pass: A 933, B 840 / 990); flags 0x81 with program 0
(A 329 / 493, B 290 / 442) colour by the ambient alone. The op's arg bits 5..6 pick one of the four run-time tables (B03 0x391b80,
read from the save states: tables 0 / 1 set A, 2 / 3 set B; table 1's 0 / 1 / 6 / 7 and table 3's 0 .. 5 cull the back faces,
`model.md` 2.2 "Back-face culling") [C capture; corrected 2026-11-28: "`0x41` / `0x01`: instructions 138 / 27"]. Per vertex (packet colour `v`, 128 = 1, normal `n` in the
light matrix's frame):

```
program 0:  c = v x A
program 1:  c = min(v x (A + sum_i<4 C_i max(0, n . L_i)), clamp)
program 2:  c = min(v x (A + sum_i<3 C_i max(0, n . L_i)) + Cs x s, clamp),   d = n . Ls
            s = max(0, d + e3) x e6 + min(max(0, d + e4) x e7, e5)           (e3..e7 = the specular entry's words +0xc..+0x1c)
```
FUN_0010ae40 builds program 2's constants: the light matrix's fourth column becomes Ls (scratchpad 0x70000290) and the fourth
colour Cs = block +0x50 x the entry's colour (x 1.9921875 with mode bit 0); vf13.zw = 1, vf15.zw = e3 / e4, vf16.yzw = e5 / e6 / e7.
**Ls is a half vector** [C code + VU1 packets, 2026-11-27; corrected: earlier "block +0x00"]: FUN_001041f8, loaded by the draw
tuple (9, p), writes `normalize(s + normalize(eye - P))` there, s = block +0x00 (the evaluator's camera-dependent direction), eye the
camera position (context +0x480) and P the model's point: the body's slot 1 (the hips' instance matrix, modes 1 / 3) for every
body part, a weapon's rigid part its own node's translation. The save states' lit packets (below) hold exactly that column (2e-7).
**Programs 6 .. 11** [C VU1 disassembly, 2026-11-27]: the table's set A reads `329, 27, 792, 933, 1064, 683, 387, 86, 855, 992, 1128,
742` (programs 0 .. 11); program k + 6 is program k without the fog word: 387 / 86 / 855 do 329 / 27 / 792's sums and lack only
the clamp of vf15's fog value and its `mtir vi03`. Op 1's arg bit 0x80 adds the 6 (`a5_parse.light_op`) and comes with op 0x0b's
mode bit 2 in the files; the loader sets it on **every** draw of a fighter or weapon (4.2). On the DVD flags 0x81 with mode 6 select program 6 (24 draws, fighters 0087 .. 0096), 0x83 mode 4 program 7 (19), 0x87
mode 4 program 8 (21), and the env passes `w0 0x0489080b` program 9 (13 draws of weapons 0384, 0424, 0425, 0481, 0483, 0484, 0487,
0535, 0561; `model.md` 2.2). They light as 0 / 1 / 2 (`FighterLight.lighting`); shading program 8 as program 1 gave 891's P1
(the fighter 0096 costume) a green fourth light, fit 7.6 once fixed. 0008's entries give a sharp lobe from d = 0.84 (x 5.1) on a broad one from d = 0.62 (x 0.76, capped at 0.17). The
fighters' draw (FUN_00115d70) queues the brightness `(0.5 + 0.5 sin(+0x10c / 2 - 1/4)) x +0x8c x +0xcc` of its channel (1 with the
factors at 1). The clamp (vf16.x) is 255: FUN_0010a710 stores 255.0 at scratchpad 0x1c0 (vf16) and no other store writes its x (the other stores to that quadword, B03 0x108f60 / 0x1092c8, write y and z) [C code, 2026-11-27; corrected: earlier "taken as 255", L]. The render context's camera angles (FUN_00143160) are pitch +0x5d0 =
`asin(-forward.y)` and yaw +0x5d4 = `0.75 - atan2(forward.z, forward.x)` of the view's forward axis (turns) [C capture]; the vector
0x39bb80 is (0, 0, 0, 1) in the captures. The viewer runs all of it (`remake/engine/fighter_light.gd` with `StageLights`; the
channel point there is the mean of the body node (the hips' slot 1) and the weapon bone `buki_1` (slot 0x17), as in the game [C PCSX2x6 probe, 2026-11-27, below; corrected: earlier L]; `docs/samples/remake/viewer_0008_stage0040_light_on_off.png`).
**The channels' factors** [C code, B03, 2026-12-24]: the evaluator (0x399c50, by the pointers 0x39b570 and 0x39b574) holds three factors a
channel. `+0x8c` is the effects' dimming (FUN_00144570, `motion-commands.md` 5), `+0x10c` the level the sines take (FUN_00144630: the meteor's
flash above 1, and on a fighter's channel 1 / 2 the light zones of the ground and a fall below the arena, written each frame at the end of the wind
root's update FUN_001f0648 [B03 0x1f0160], `stage-geometry.md` 6 "Light zones" [corrected 2026-12-26: the meteor alone]), and **`+0xcc` a fade**,
set by FUN_001445d0(value, evaluator, mask: the low 16 bits a channel each with bit 31 set, else one channel's number). It multiplies the
colour of every light of the channel (FUN_001447e8 / FUN_00145378), the stage's brightness (FUN_00115b08), the fighters' (FUN_00115d70)
and, channel 0's, the fog colour (FUN_00147df0). Only the character select moves it: channel 1 / 2 for a preview coming in
(FUN_00267d68), channel 0 for the previewed stage (sc3_charselect_main; `04-content-tables.md` 2.2.2); FUN_001945b8 sets the fighters'
back to 1. The port: `StageLights.set_factor(value, mask, FACTOR_FADE)`, `SelectView3D._light_frame`.
**The brightness word** [C code, B03; C capture, 2026-12-24]: the frame's last task (FUN_0012af90) calls FUN_001447e8, which, while the
evaluator's `+0x14c` is set, writes the largest `+0xcc` of the channels of the mask `+0x150` (at most 1) into the render context's
`+0x410` (the context by the pointer 0x398408). The mask is 0x80000001 in the select (channel 0, the stage) and 0x80000006 in a bout
(channels 1 and 2, whose factors are 1 there). FUN_0012abc8 / FUN_0012a438 take the word over into `+0x384` = clamp(128 x word, 0, 128)
in the next frame, and every sprite and triangle routine multiplies its RGBA by it before the packing (vf27.y in FUN_00110128,
FUN_001106c0, FUN_00110d30, FUN_001116b8, FUN_00112028, FUN_00113388, FUN_00113a20, FUN_00113f40, FUN_00114a78, FUN_00114f40,
FUN_001163b8, FUN_001167e0, FUN_001faf48); lines (FUN_00122808) and discs (FUN_00123a98) do not take it. So the select's stage takes its
**effects** into the dark and out with it, a frame behind its light (PINE, B03; the port's pictures of the fade equal eight of the nine
states of `work/captures/states_stage_select` within one or two levels, the ninth, stage 0009, stands in its day layout there). The 2D screens draw in a context of their own (0x396720, FUN_0012ab18(3)) whose word
stays 1. Its other writers: FUN_00129cd0 (the set-up, 1) and command 1029's ramp (`motion-commands.md` 5); its other reader the effect
lights' FUN_00204c48. The port: one global shader uniform, `GsDepth.set_brightness`, set by `SelectView3D` and `BoutViewer`
(`tests/test_select_preview.gd` `_stage_fade`, `tests/render_fx_layers.gd` with a display).
**The viewer's `--light=off`** (port, 2026-12-22): the same shaders, blends, passes and `GammaFrame` without the stage's table: the
fighters under one white light over a high ambient (`FighterLight.PLAIN_BLOCK`), the stage on its vertex colours alone (every state
row at an ambient of 1 and program 0), no fog, no effect lights, no shadows [corrected 2026-12-22: Godot's own materials in linear
values, whose blends are not the GS's: Night Terror's flames and Abyss's aura were barely seen, 0102's sea ended in a pale edge at
the horizon, and an env pass over a blended draw took what lies behind that draw].

**Port and capture check** [C code + capture]. `remake/engine/stage_lights.gd` (`StageLights`) ports the light update and
FUN_00145378; `remake/tests/test_stage_lights.gd` checks it one step at a time against `tools/light_capture.py` captures
(`work/captures/light_attract6.json`, stage slot 2: 53 clean steps, the light objects and the blocks of channels 0 and 2 match;
`work/captures/light_scene0428.json`, a4/0428 forced (`--force 25`), with the scene matrices: 50 clean steps, the light objects, the
blocks of channels 0 and 2 and channel 1's block on its 38 steps with its own point match [C capture, 2026-11-27]; a channel the
frame did not evaluate (its stamp +0x18d4 + 4 ch unchanged: the attract's intro scene draws only one fighter) keeps its old block
and is not compared). `light_attract7.json` (0428, read before the capture took the scene matrices) cannot check 0428's
directions; its second attract bout (a stage without an instance motion, its torches flickering kind-8 lights) and
`light_attract8.json` (1980 frames of the attract from 0428 on, the next stage's light table from step 118) can: 52 and 66 steps, the light objects (the later
stages' lights, kind 6 included, updated from the frame before like the first stage's) and the blocks of channels 0 and 2 and
channel 1's on its 51 / 51 steps with its own point equal the game [C capture, 2026-11-27]. `light_attract9.json` (1924 frames
of the attract from its second stage on, taken with the `EVAL_OUT` re-read below) gives 78 steps, all equal; none of its 139
pairs of consecutive clean frames caught an evaluation half way (light_attract8 had 10), the frames it still skips are reads
the running game moved under (467 of 1924 clean) [C capture, 2026-11-27]. An effect light already listed when a capture begins
sits among the stage lights' addresses; the test tells it by kind 8 with +0x48 bit 0 (EffectLights; the stage's kind-8 torches
have 0x600, the kind-1 ambients bit 0 too) [C capture: light_attract9 step 0]. Under the strong hit's light (hue 0.015,
`HitSparks.LIGHT_STRONG`) the checked steps of `light_attract6/7/8/9` hold 1 / 4 / 2 / 1 of channel 2 and 0 / 4 / 2 / 1 of
channel 1, all equal. Findings of the port:

* Per frame the update runs before the evaluation: faders (light +0xc = 1) flicker from the game RNGs (`03` 4.1, FUN_00143760 kinds
  2 / 7, FUN_00143ac0 kind 6, FUN_00143e58 kind 8). Their amplitude is the light's +0x80 (the table's +0x8c), which each update
  reads into the task's +0xa8; the init's copy of the light's +0x4c .. +0x5c at the task's +0x80 is not read by them [C code, B03
  0x1435d0 / 0x143760 / 0x143ac0 / 0x143e58]. A directional light or a spot (kinds 2 / 7) swings its yaw +0x24 by
  `sin x A / 45` turns about its rest +0x50, its pitch +0x28 by up to `1.5 A / 27`, its value by `A / 20` and its saturation down to
  `0.85 - 0.15 A`; kind 6 by half that yaw and a pitch of up to `1.5 A / 24`; a torch (kind 8) moves its point by up to `0.2 A'` and
  `0.25 A'` up, `A' = A (1.5 + d / 2)` with `d` the cosine between its direction and the view. Every fader of kinds 2 / 7 in
  `light_attract7..9`, `light_scene0428` and `light_meteor0324` keeps its yaw within `A / 45` and reaches it (0428's spots: A 0.26 ..
  0.364, 0.0058 .. 0.0081 turns; 0324's two directional lights and four spots: 0.0059 .. 0.0153), and with kind 6
  (`light_lightning0592`, `light_attract7` / `9`) every one its value within `A / 20` and its saturation within `0.15 A` (kind 6:
  `0.1 A`) of the middle, both reached, and 0358's four torches (A 0.2, +0x4c 15.3 .. 16.0) move by up to 0.075 across and 0.093 up
  (bounds 0.08 / 0.1; the old reading allowed 6.4 / 8) [C capture, 2026-12-11; `tests/test_stage_lights.gd` `_fader_swing`]. The
  stages' A run from 0.1 to 1.4 (0270's stage light 0.24; the torches of 0116 / 0150 / 0157 / 0164 / 0688 0.15 with +0x4c = 4.5).
  The port read +0x4c until 2026-12-11: 0270's pagoda between its brightest and darkest frames of 4 s, before above, after below,
  `docs/samples/remake/viewer_0008_stage0270_fader_amplitude_before_after.png` (its mean 73 .. 82 levels, now 76 .. 79). A fader is a LigtCtrl task (vtable 0x4b1b00 [B03 0x4b1500], made with flags
  0x300, read live 0x380) under STG_MDL: FUN_00144228, for each light of the list +0x40, asks FUN_00144118 for one when the light has none (+0x18 0) and
  +0xc is set, which makes it only for +0xc = 1 and only while STG_MDL (DAT_00419cb4 [B03 0x4196b4]) lives, else leaves +0x18 0
  and the next update asks again; +0xc cleared, or changed from the last update's (+0xb), ends it (FUN_001441b8: the task's
  state 4, +0x18 0) and a changed one asks again; the list's reset FUN_00144a58 ends every list light's [C code, B03 0x144228 /
  0x144118 / 0x1441b8 / 0x144a58]. In a battle load the stage's table comes after STG_MDL in the stage load's case-3 frame and
  its faders in the same frame (0324: six, its spots and directional lights of type 1; 0344: one) [C capture 2026-12-23,
  `load_tasks0324.json` / `load_tasks0344.json`]. The port: `StageLights._fader_own` in the list's walk, `stage_model` held off
  by a flow bout's viewer until its stage load (`BoutViewer._stage_in`); the faders draw from the port's generators (the game's
  churn between frames leaves no value to match, `03` 4.1 "Between frames"); `tests/test_stage_lights.gd` `_fader_unit`. Kind 6 (FUN_00143160) adds the camera's pitch / yaw (render context +0x5d0 /
  +0x5d4, turns; bytes +0x4c / +0x4d of the light) or the evaluator's +0x5f0 / +0x5f4 to its rest angles. FUN_001447e8 updates
  the lights of the list object's +0x40 in its order, newest first: FUN_00144c98 puts a light at the head when it gets its first
  channel, FUN_00144eb0 takes it off with its last [C code].
* The scene matrices [C code, capture]: on a stage with an instance motion (`stage-geometry.md` 3.2) FUN_00162cc8 sets context
  +0x414 = the pair's `M^-1` and +0x418 = its `M` (0 without one). The directions of every kind turn by `M^-1` (FUN_00144720,
  `v x M^-1`, 3 x 3; slot 2's slow yaw is the evaluator's +0x5f4); FUN_00145378 hands +0x414 to the weights (FUN_00145250) as a
  flag: a spot (kind 7) with +0x48 bit 10 takes the channel point as `(x, 0, z, 1) x M` into its cone's frame (FUN_00142528:
  `FUN_00101098(S, S, M)` = `M x S`; the y is dropped before `M`), a point light (kind 8) with bit 10 its position through `M^-1`
  (FUN_00142330 gets the same pointer in `$t0`, +0xcc := 1), and the update of a kind-8 light with bit 10 and +0x50 != 0 moves its
  rest position +0x90 by `M` every frame (FUN_001422e8; the loader's kind-8 lights have +0x50 = 0). The viewer passed `M` where
  +0x414 is read and `M^-1` for +0x418 until 2026-11-27 (corrected: the directions on 0040 / 0102 / 0428 turned the wrong way).
* The view light (kind 9, FUN_00142f68) and its partner (kind 10, FUN_00142eb8, linked through +0x70) [C code, capture on
  0428]: kind 9 takes the direction `d` of its rest angles (+0x50 / +0x54, turned by `M^-1`), `q = d x V - 0x39b580 x V` (V the
  view +0x44c, both as points; 0x39b580 = (0, 0, 0, 1)) with y := 0, normalised, and `c = clamp(q . (0, 0, -1), -1, 1)`
  (DAT_004be090: the view's back axis); with `c < 0` (the light shines into the view) the lean `k = 0.1783611 c` -> +0x78, yaw
  +0x28 = frac(+0x54 + k), level factor +0x44 = `1 - 0.2 c`, else +0x78 = 0, +0x44 = 1 and the rest yaw; then FUN_00148010 adds
  `+0x74 x (1 - c) / 2` to the levels +0x1894 of its channels (0428: +0x74 = 0.2, the fighters' levels about 1.19 while the camera
  faces the light). Kind 10 mirrors it: +0x54 := the partner's, +0x28 = frac(partner +0x54 - partner +0x78), +0x24 = +0x50 :=
  the partner's elevation, and +0x44, +0x40, +0xa0, +0xe0 and +0xd copied. The loader links the kind 10 first, so the kind 9 is
  updated first (the kind 10's +0x44 equals the kind 9's of the same frame on all 130 steps of `light_attract7.json` where it
  changed). FUN_00144228 ends with `+0xe0 x= +0x44` (FUN_00102eb0, `vmulx.xyzw`: w too), which only these lights change.
* The channel point: every lit model draw (FUN_00115b08, FUN_00115d70, FUN_00116050, FUN_001fc200) adds the translation row of
  its world matrix (+0x30) with FUN_00147cc0 and queues the channel's block; the evaluation divides by the count and keeps the mean
  of the last channel with more than one model at +0x700. A fighter's channel point is the mean of two models: the body's draw adds matrix slot 1 (the hips' height, about 1 m; slot 0 is the placement on the floor) and the weapon's slot 0x17 (`buki_1`) of the fighter's current matrix array (+0xb94) [C PCSX2x6 probe, 2026-11-27: in attract bouts the sums +0x610 / +0x620 read with the count 2 were exactly twice the mean of those two slots for both fighters].  In the fight phase a third call, not a model's draw but the fighter's shadow task (`ChkLand`, FUN_001fc200 [B03 FUN_001fbd18]), adds slot 3 (0.13 from slot 1; every fighter of the probe, exactly) after the evaluation: the sums read with the count 2 equal +0x700 (channel 2's mean) on 675 / 376 / 84 reads of `light_attract8/7/6` (the others hold the next frame's first draws), those with the count 3 never (0 of 53 / 22 / 3) [C capture, 2026-11-27], so the third model never enters the point and the viewer's two-point mean is the game's.  `tests/test_stage_lights.gd` uses the count-2 reads as channel 1's point (`_own_point`) and checks its block too (light_attract6/7/8: 5 / 51 / 51 steps, equal); frame b's sums can already hold the next frame's draws, so the rig clears them before it adds the points.
* FUN_00115d70 (the fighters' draw) also marks its channel in +0x154 (FUN_00148080); FUN_001480b8 then enables the view correction
  of FUN_00145378: within 2 of the camera (context +0x480) the ambient is lifted and the first two diffuse colours dimmed.
* `sc3_frame` resets after the draws: +0x1890 = 0x80000000, the levels +0x1894.. = 1, the points (FUN_00145190), +0x154 = 0.
  The evaluation runs once per frame drawn; a tick can hold two (the stamps +0x18d4 + 4 ch step by 2).
* Effect lights (kind 8, heap objects) join and leave the lists; a slot whose main node left still points at it, and the switch to
  a new main reads the freed light's direction (the fade-out branch, step -0.05). An effect light that ends in a tick still has its
  node walked by that tick's evaluation: light_attract7 step 1424 (a 16-frame light at its last level) equals the game only with
  the gone node in the list, at any level of its light [C capture]; its state then is not captured, so the test skips such steps.
* PINE reads while the game runs: the evaluator clears the w words of the diffuse colours on its only way out, the camera moves at
  the end of a tick after the evaluation, and effect lights leave after it, so the capture re-reads the counter, the stamps and
  the camera angles and marks a frame `clean` only when they held. FUN_00145378 writes a channel's stamp +0x18d4 first, and the
  evaluator object is read from +0x000 up, so a read can catch an evaluation half way: the new stamp with the old slot states
  (+0x174) and blocks (+0x910) [C capture: light_attract7 frames 1431 / 1588 / 1875 hold the previous frame's block with
  +0xa0 at the ambient's first write; light_attract8 frame 1556's ramping slot step moved once for two stamps, then twice for
  one (every smoothed evaluation moves a step below 1/24 by (1/24 - step) / 100)]. `tools/light_capture.py` now re-reads the
  evaluation's outputs (the slot states, blocks and dominant states of channels 0..2, `EVAL_OUT`) at the end too; for the
  captures before it `tests/test_stage_lights.gd` skips the steps around a frame whose block stayed while its stamp moved or
  whose ramping steps disagree with its stamps, and the step of a light table switch (the next stage's lights in the pool,
  light_attract8 step 118).
* The loader only requests a light (object +8 bit 49, +0xe = 2); every update (FUN_00144228) copies bit 49 into bit 48 (+0xe bit
  0), which FUN_001451c8 and the evaluation test, so a light joins the evaluation from its first update (+0xe = 3 in the captures).
  Kind 6 keeps +0x34 = 0 (kind 2 takes 0x80).
* Colour space: the GS modulates texture and vertex colour in their 8-bit gamma-encoded values (`(Ct x Cf) >> 7`, clamped at
  255). The port's shaders sample the texture undecoded, multiply, clamp at 1 and write the product as the frame buffer's value,
  which `GammaFrame` decodes once after the frame's blends (`05` 3.5, 2026-11-28; corrected: "only then converts to linear",
  which made Godot blend linear values). (Corrected 2026-10-18: multiplying in linear space showed a
  factor k as about k^(1/2.2) and flattened the lighting: `docs/samples/remake/viewer_0008_gamma_before_after.png`.)
* A fresh evaluator starts with the channel levels +0x1894.. at 1 (every `sc3_frame` leaves them there before an evaluation);
  zeroed levels made the first evaluation's ambient almost black (0.02 instead of 0.27 on 0216).
* The clamp bounds -1..0 (dominant +8) and 0..1 (specular f30) are register leftovers in the decompile [L].

**The lights of tasks** [C code; C capture, 2026-12-24]. Besides the stage's table, the effects (`motion-commands.md` 5), the
lightning and the meteor (`stage-geometry.md` 3.3), three more owners put light objects of their own on the lists. All write +0x4a = 1
and link their objects again whenever a table's reset took them off; their updates run after the fighters' draws added the channel
points and before the evaluation (0236's distances below are to the same mean that the evaluation takes). Addresses A10 = B03.

* **0236's treasure light** (gimmick type 7, `stage-geometry.md` 3.1): the kind-8 point lights `bgLight` (channel 0, range 100,
  intensity 0.04) and `huLight` (channels 1 and 2, range 90, intensity 0.15), init FUN_00165938, update FUN_001652a8. With `lean` = z
  of the light's last evaluated direction (+0xb0) in this frame's view and `k = intensity x ((lean + 1) / 2 + 1)`: position = the
  player's element 9 + (`0.4 k sin c`, `0.25 k sin s`, `0.4 k cos c`); value = rest x clamp(`1 + g x (0.75 below 0, 0.125 above)`,
  0, 8) with `g = k sin f`; saturation = rest x (`1 - g x (0.5 below 0, 0.125 above) + 0.05 sin c`), clamped to 1. The phases s, f and
  c (turns) step by a random draw x 1/11, 1/5 and 1/13 a frame. `huLight` also makes a dark copy of the fighters' own ambient for each of their
  channels (FUN_00165780): while the light shines into the view (`lean < 0`) it takes value x `-sin(lean / 4)` away, fully within 15 m
  of the channel point, falling to nothing at 20 m. All of it waits while the stage is hidden (the task flag 0x800):
  in a battle load the tasks are there from the stage's step on, their lights on the lists only from the stage shown on
  [C capture `load_tasks0236.json`; `tools/test_intro_capture.py`], in the order the port's lists have too.
* **Abyss's dark lights** (FUN_00165e88 at the load of the model of fighter id 0x26; init FUN_00165b10, update FUN_00165cf0, end
  FUN_00165e58): five child tasks of his model with dark lights (+0xd = 1) on the **opponent's** channel: a kind-8 point light of
  range 1.5 in each of the four diffuse groups, at slot 3 of his current matrix array, and an ambient while the fighters stand within
  3 m (`d` = his `+0x3b30`): value `(2 - max(d - 1, 0)) / 4`, so 0.5 up to 1 m, 0.25 at 2 m and 0 at 3 m. Each level +0x44 is
  `0.75 + 0.25 sin p`, p stepping by a draw / 32 a frame. The opponent darkens beside him; he does not.
* **Inferno's flames** (`stage-geometry.md` 3.1 type 18; FUN_002f0618 for fighter id 0x13, through a task of his model that ends itself
  at once; tasks init FUN_002f0240, update FUN_002f0378, end FUN_002f05e8, the light object at +0x90): four kind-8 point lights of
  range 3, one a diffuse group, on **both** fighters' channels. Their places are the rows 0x4d8750 in matrices of his model:
  (0.4, 0, 0.2) in slot 5, (0, 0.4, 0) in slot 14, (0.2, 0.4, 0) in slot 3 and (0.5, 0, 0) in slot 14, each swaying by
  `0.1 x (sin a, (cos a + cos b) / 2, sin b)`; the colours (HSV) have the hues 0.1, 0.2, 0.15, 0.25 and the saturations 0.85, 0.8, 0.85, 0.8, both
  breathing by 0.05, and the value 3. The four phases step by a draw x 1/16, 1/32, 1/8 and 1/16 a frame, while he is not drawn too.

The port: `engine/clip_lights.gd`, `engine/abyss_lights.gd`, `engine/inferno_lights.gd` (`StageLights.tasks`). Checked on `light_abyss0236.json` (P1 Abyss on
0236) and `light_abyss0040.json` (P2 Abyss on 0040), `tools/light_capture.py --fighters ... --tasks 0x4b21f0,0x4b2250,0x4b2220,0x4b2280`: 2,885
steps of Abyss's lights, 596 of the two point lights and 424 of the dark copies equal the game's within 1e-4
(`tests/test_task_lights.gd`, `SC3_TASK_LIGHTS_CAPTURE`; the random draws are taken from the phases), and the blocks they lead to equal it too: channels 0
and 2 on all 544 steps, channel 1 on the 436 whose point was read (`tests/test_stage_lights.gd`, `SC3_LIGHT_CAPTURE`). Inferno's
four: 4,904 light steps of `flame_attract1.json`, and the blocks on `light_inferno0040.json` (P1 Inferno, `--fighters 0x13,1 --force 2`): channels 0 and 2 on all 257 steps,
channel 1 on the 173 with its point.

### 4.2 The fog [C code (B03) + C data + C state; 2026-12-22]

The light table's header holds one distance fog for the stage model:

| offset | meaning |
|---|---|
| u16 +2 | on (not 0) |
| f32 +4, +8, +0xc | the fog colour as HSV (hue in sixths) |
| f32 +0x14, +0x18 | the near and the far distance, m |
| f32 +0x1c, +0x20 | the share of the draw's **own** colour left at the far / the near distance |

FUN_00252158 writes them into the evaluator (+0x540 the HSV, +0x5c on, +0x60 near and +0x64 far, both clamped to 0.08 .. 10000,
+0x80 / +0x84 the shares, +0x68 / +0x6c the shares x 255) and leaves the fog off when both distances lie below 0.01.
FUN_00147df0 hands it to every frame's render context (entries 4 and 5, FUN_00107818): the colour is the HSV's RGB x channel 0's
factors +0x8c x +0xcc, so the fades that darken the stage darken its fog. FUN_0010a940 writes FOGCOL = int(c x 255). It is on in
41 of the 65 stages; 0792's (20 .. 700 m) covers its sky.

**The fog word**: op 0x0b (`stage-geometry.md` 4) with mode bit 2 clear loads vf17.w / vf18.w / vf15.xy (FUN_00109100), and the
micro-programs 0 .. 5 send with each vertex

```
F = clamp((w + b) k, F_min, F_max),  k = (F_far - F_near) / (far - near)      w = the view depth
```

F_near at the near distance, F_far at the far one. The GS interpolates F over the triangle on the screen, without perspective,
and mixes after the texture function: `C = (F Cs + (255 - F) FOGCOL) / 255`, As unchanged. With mode bit 2 the programs 6 .. 11
send no fog word. On the 65 stages mode bit 2 clear, op 1's arg without 0x80 and a packet PRIM with FGE (0x20) come together on
every draw: 35,315 fogged draws, 29,732 of them on the 41 stages (`tools/test_a4_parse.py`). A `Cd x As` layer has no Cs of its
own, so it is not fogged.

**Fighters and weapons take no fog** [C code + state]. Their files read like the stages' (op 0x0b's mode mostly 0, the packets'
PRIM 0x7c with FGE), but the model loader FUN_001173e0(blob, flags) passes `(flags & 0x300) == 0x100` down to the draw lists'
relocation FUN_0014abc8, which then sets 0x80 in every op 1's arg and clears FGE in every packet's tag. The fighters (FUN_001dffa8)
and the weapons (sc3_wpnmdl_task_update) load with 0x102, the stage (sc3_stage_load_task) with 0. The save states show it: the
section-2 triangles in the effects' ordering tables (`model.md` 2.2) have PRIM 0x5c where their files have 0x7c. The effects'
own packets (every GIF tag in the tables of 39 save states: PRIM 0x54, 0x56, 0x246, 0x25c ..) have FGE 0 as well.

**Ported** (2026-12-22): `StageLights.fog` (`_load_fog`), `remake/engine/gs_fog.gd` (`GsFog`: the vertex share and the mix, F x w
over w to undo Godot's perspective), `StageShade` and the stage's env passes in `StageTex`; not under `--light=off`. Against the
game's picture of save states: 0792's sky was 30 levels too dark without it.

## 5. Sound banks (chunk 10) [C]

62 of 65 containers have an `mmp` bank ([mmp.md](mmp.md); [a3-scene-package.md](a3-scene-package.md) section 8): 196..226 entries (`PHDp` table of 0x50-byte records), 15.9..210 KB, build time
2006-02-21 12:25 (a4 bank stamps seen). **Almost all entries are tiny 32-byte dummies** (171 of 217 entries in a4/0088 share one 32-byte sample); the real data are a handful of
sound effects per stage: 13,359 entries over the 62 banks reference only **199 distinct samples** (85 occur in one bank only, one sample is in all 62), mostly 20 kHz
(`0x6aa`) / 22 kHz one-shots of 0.2 .. 2 s (stage ambience, footsteps on the surface, objects). The banks are shared by the variants of a stage (section 2.2).
Entry table layout, pitch -> sample rate and the ADPCM decoder are documented in `mmp.md`; decode with `python3 -I tools/mmp_vag.py export <chunk10.bin> <outdir>`.
Sample: `docs/samples/a4/a4_0088_sfx206.wav` (entry 206 of stage 88, 2.2 s).

## 6. Relation to the other archives [L]

* **a2/0038..0043** (`root-a2.md`: "stage environment objects") are containers of the same layout: chunk 0 = stage model blob (version 2, 34..122 packets,
  sky textures), chunk 1 = the same collision table format (identical 132,352-byte table in all six: cell 1.0, 490 polygons, built 2004-12-14), chunk 2 lighting table.
  They are therefore *sky-only default stages*, the same kind as a4/0750 and a4/0764; `a4_parse.parse_stage` parses them without change. This answers a2's open
  question 6 ("which archive holds the stage geometry"): a4.
* **a3** (event scenes): the stage geometry is *not* in a3 (a3 holds only props); a scene's script header names its stage, loaded from a4 (`a3-scene-package.md` 3.1) [C code]. a3 camera coordinates (x about -27,000) are
  on a different scale from the a4 stages (|x| < 10,000, rings < 80 units), so they use their own frame.
* **a5** (6/10-chunk containers, character models with `0x0b1c0e09` blobs): characters. The a4 stage blobs use the same VIF/GIF/GS tooling but a different node layout (versions 2..6).
* a1 data tables (`root-a1-data-tables.md`) do not hold the stage list: the executable does (`04-content-tables.md` 3) [C data; corrected 2026-12-25: "presumably ... [H]"].

## 7. Corrections to teammates' documents

(not edited there, per brief)

* `chunk-container.md` 3.2 says a4 = "per-character data", chunk 0 "likely character model", chunk 1 "float/u16 table, hit/attack region or motion index table",
  4.2 "per-character trail/transform animation; pos+rot". **Correct:** stage model; chunk 1 = collision table ([stage-geometry.md](stage-geometry.md) 6); the track files are
  camera paths (eye, target) per stage; "pairs `K+1`, `K+3` belong to the same character" -> same *stage*.
* `a3-scene-package.md` s9 says the 5760-byte tables hold "ambient, constant, 3 parallel lights, specular" and that lighting is per actor; in a4 the records are positional point lights
  (see section 4) plus `A-SPEC`/`CONSTANT`/`AMBIENT` pairs.
* `root-a2.md` (0038-0043): the "float table, 132,352 bytes, shared constant" is the default collision table of the sky-only stages; those containers are stages (section 6).
* `a3-scene-package.md` s6.1/`parse_model_header`: header word w2 is the node count (low 16 bits) for stage blobs, and `w10 == w19`; `w1` high half = model version (2..6 in a4).
* `gs-texture-pack.md` s2.2: for stage packs the chain in the A table only reaches the first texture segment; the master list contains several `ret`-terminated segments (and the segments reuse the same VRAM), see
  [stage-geometry.md](stage-geometry.md) 5.

## 8. Coverage and open questions

`python3 -I tools/a4_parse.py summary <a4 dir>` (all 181 files, 0 errors, ~7 s): 65 containers parsed (headers, footers, packets, draw commands, textures, collision, light, mmp), 116 track
files parsed; 55,724 vertex packets / 82,617 draw commands / 2,298,108 vertices; the vertex packets cover 96.3 % (min 76.4 %) of the draw-data areas (the rest = animated packets, small float tables, padding);
5,946/5,946 texture descriptors decoded (60 as frame 0 of a run-time flip-book); 14,921 collision polygons; 62/62 banks parsed.

Open questions:

1. Node records / attribute tables (object hierarchy, matrices, UV animation channels, water/cloud scrolling) - only partially understood ([stage-geometry.md](stage-geometry.md) 3).
2. ~~The animated/skinned vertex packets (e.g. eagles, flags)~~ **closed** (`stage-geometry.md` 2.1: decoded, and exported where a system of the remake writes their matrix array); the VU1 micro-code that draws them is not stored in the blob.
3. Draw command ops 0x07 and 0x0a (animated-packet calls); ops 0x05 and 0x09 and the other ops, the flip-book rates and the per-draw
   GS blend state are decoded in [stage-geometry.md](stage-geometry.md) 3 and 4.
4. The collision attribute words beyond the surface class and the ring-edge level, and the cell record `lo/hi` floats ([stage-geometry.md](stage-geometry.md) 6).
5. ~~Mapping stage id -> slot and real stage names~~: `04-content-tables.md` 3 (the base slots 0x42a438, `s16[56]` by stage id; the names of the select's table), the stage of each mode in its 2.2.2.
6. ~~Which of K+1 / K+3 is used for what, the fov / roll~~: answered (stage-geometry.md 7: intro / panorama, the MotionCamera's fixed 54.77 degrees, no roll).
7. Light record fields (+0x10..+0x70), link from node records to light ids.
8. Nine texture descriptors without pixel data and the exact segment selection rule when two segments contain the same VRAM address.
