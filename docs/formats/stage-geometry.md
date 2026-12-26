# Stage model blob (`0x0b1c0e09`) - geometry, draw lists, textures, collision table

Format of chunk 0 and chunk 1 of the **stage containers** of `root.olk` sub-archive 4 (see [root-a4.md](root-a4.md)); also used
by the six "environment" containers a2/0038..0043 (same container layout, same model flavour). Decoder, exporter and validator:
[`tools/a4_parse.py`](../../tools/a4_parse.py) (reuses `a2_gstx.py`, `gsmem.py`, `a3_parse.py`, `mmp_vag.py`, `chunks.py`).

Evidence legend: **[C]** confirmed (exhaustive script check and/or visual verification), **[L]** likely, **[H]** hypothesis.
All integers little-endian. Offsets are from the start of the blob (chunk 0 of the container) unless said otherwise.

Coverage with `python3 -I tools/a4_parse.py summary <a4 dir>` (all 181 files, 0 errors): 65/65 headers, 55,724 vertex packets
(2,298,108 vertices, 96.3 % mean coverage of the draw-data area), 82,617 draw commands (82,564 with a texture bound), 5,946 texture
descriptors (5,946 decoded to RGBA, 68 of them a run-time flip-book of 16 / 32 frames, see 5), 65/65 collision tables (14,921 polygons), 65/65 lighting tables, 62/62 sound banks, 116/116 camera tracks.

## 1. Overall layout [C]

A stage blob is a **pre-baked PS2 display list**: vertex packets that were meant to be DMA'ed straight to VIF1/VU1, each in the
local frame of its node (3.2; world space only under nodes with an identity matrix), a command stream that selects texture + packet,
and a GS texture pack that is DMA'ed to the GS before drawing.

```
0x0000  header (0x50 bytes) + node offset table (u32[N-1] at 0x50) + zero padding up to `w19`
w19     node records            (variable-size records, see 3)
...     attribute tables        ((type, offset) pairs per node, see 3.2)
...     tail of the table area: draw command stream (see 4) ending exactly at w18
w18     draw-data area          [w18, w9): vertex packets (VIF1 UNPACK data) + animated-vertex packets + small float tables
w9      GS texture pack         '03 04 04 00' (gs-texture-pack.md), [w9, w13)
w13     footer                  u8[8] build time, ASCII author tag, NUL, uninitialised memory; blob ends 48..1072 bytes after w13
```

Sizes seen: 0.34 .. 4.2 MB per blob; the texture pack is typically 60-75 % of it.

### 1.1 Header (`u32 w[20]`) [C for the fields that the tool relies on]

| word | offset | meaning |
|---:|---|---|
| w0 | 0x00 | magic `0x0b1c0e09` (bytes `09 0e 1c 0b`) |
| w1 | 0x04 | `version << 16`: 0x20000 (8 files), 0x30000 (17), 0x40000 (19), 0x50000 (18), 0x60000 (3) [C]. Higher versions = later tool revisions (older versions are the a2 environment blobs and the "small" stages). Not needed for decoding. |
| w2 | 0x08 | low 16 bits = **node count N** (92, 97, 85, ..., 598); the node offset table at 0x50 has N-1 entries (first node = `w19`). High 16 bits non-zero in 8 files (50, 8, 53, 20, 15, 5, 4, 53) together with a non-zero `w8` [L: number of extra dynamic objects; `w8` = offset of their data] |
| w3 | 0x0c | size of the table area `[w10, w10 + w3)` (0x113f0 in a4/0000); `w18 == w10 + w3` [C, 65/65] |
| w4..w7 | | 0 |
| w8 | 0x20 | 0, or (8 files) an offset into the data area [L] |
| w9 | 0x24 | start of the GS texture pack (`03 04 04 00`) [C] |
| w10 | 0x28 | start of the table area = offset of the first node record (0x80 .. 0xa10); `w10 == w19` in 65/65 [C] |
| w11 | 0x2c | table-area size without the draw command stream (0xec8 .. 0x8f6c) [L] |
| w12 | 0x30 | offset of the first attribute table (0x170 .. 0x2790) [L] |
| w13 | 0x34 | footer offset (`blob_len - w13` = 48 .. 1072 bytes) [C] |
| w15 | 0x3c | 0x4c in all files |
| w16, w17 | 0x40, 0x44 | offsets inside the attribute-table area (`w17 - w16` = 4..0x3c) [H] |
| w18 | 0x48 | start of the draw-data area = `w10 + w3` [C] |
| w19 | 0x4c | equal to w10 (65/65) [C]; the u32 table at 0x50 lists the offsets of node records 1..N-1 (record 0 starts at w19) |

Footer [C]: `u8 day, month; u16 year; u8 sec, min, hour, 0` (same packing as `mmp` and the texture pack, build times 2005-07 .. 2006-01), then a
NUL-terminated ASCII tag naming the modeller/tool user (20+ different artists across 65 stages; the names are not repeated here)
followed by uninitialised memory.

## 2. Vertex packets (static world geometry) [C]

All coordinates are **float, world space, Y up**; stage models are baked with no per-object transform (checked visually: terrain, ring,
walls and sky dome of a4/0000 line up in one frame, and the collision table of chunk 1 overlays the visual ring 1:1, see
`docs/samples/a4/a4_0284_collision_overlay.png`).

A packet is a VIF1 stream (each VIF code = `u32`, `cmd<<24 | num<<16 | imm`) that is 16-byte aligned except for the leading codes
(the UNPACK data are 4-byte aligned after a code, so packets start at `offset % 16 == 8`):

```
u32 0x01000101                    STCYCL  cl=1 wl=1
u32 0x6c01_8000                   UNPACK  V4-32, num=1, addr=0, FLG=1 (add TOPS)
16 B GIFtag                       NLOOP = vertex count n (bits 0-14), EOP, PRE=1, PRIM (bits 47-57, e.g. 0x5c = tri-strip, Gouraud, textured, alpha),
                                  FLG=PACKED, NREG=3, REGS = 0x412 (ST, RGBAQ, XYZF2)   [or 0x0d/0x0e.. tag variants for position-only packets]
u32 0x01000104                    STCYCL  cl=4 wl=1                       (every array lands in a 4-qword vertex stride of VU1 memory)
UNPACK  V4-32  num=n addr=3       position x, y, z (float) + u32 flags   (bit 15 = ADC, strip restart; low bits 0xff0 = fog)
UNPACK  V3-32  num=n addr=4       normal            (181 of 353 packets in a4/0000; absent when the mesh is pre-lit)
UNPACK  V4-32  num=n addr=2       vertex colour r,g,b,a as float 0..255 (e.g. 128.0 = neutral, 166.4 = over-bright), or `S-32` (grey scalar)
UNPACK  V2-32  num=n addr=1       s, t texture coordinate (float, 0..1; wraps)
NOP padding up to the next 16-byte boundary
```
Arrays may come in any order (the `addr` field tells which); there are 7 shape variants in a4/0000 (with/without normals, `S-32` colour,
position-only packets used for untextured flat meshes, e.g. the sea plane, and packets with 2..3 sub-packets back to back). The packets of a
file are found by scanning for the 8-byte signature `01 00 00 01 00 80 01 6c` at 4-byte alignment inside `[w18, w9)`
(`a4_parse.scan_packets`); every packet found is referenced by at least one draw command (55,724/55,724).

**Triangles**: the primitive is a triangle strip. A vertex with ADC set (flag bit 15) does not kick a triangle; a restart is encoded
as two consecutive ADC vertices followed by a normal vertex. `a4_parse.strip_to_tris` implements it; the winding alternates inside a run and
restarts after an ADC vertex. Verified visually on several stages (terrain/ring/walls closed, no stray triangles).

Typical packet size is 3 KB (n = 20..125 vertices); 55.7 k packets, 2.3 M vertices in the 65 stages (up to ~64 k vertices for one stage).

### 2.1 Skinned packets [C code, C format on the data]

37 of the 65 stages carry **skinned packets**: the geometry of the gimmick objects (3.1) whose bones live in a matrix array. A draw
node with a `(0x10, n, palette[0x20], pp)` tuple (361 nodes, one tuple each, none with op-4 blocks) draws lists (its `(0xb)` tuples) of
the form `0xb` (VU1 constants), `3` (texture), `1` (VU1 program, arg 0xc1), `5` (one to twenty times), but for 0564's nodes 73 .. 75, the
ropes, whose seven packets (204 vertices) are drawn by op 2 in section 2 (3.2 "The draw modes"); op 5 (FUN_0010a378) calls a DMA
chain of `ref` packets (`cnt` 0 between them, `ret` at the end). FUN_00104960 points the skinning at the array's `current` buffer and
FUN_0010a378 / FUN_0010b1c8 upload palette entry `k` = element `palette[k]` of the array to VU1 address `4 k`; the matrices stay
for all chains of the list. A packet is `NOP NOP STCYCL(1,1) UNPACK V4-32` (TOPS-relative) of a GIFtag (NLOOP vertices, `PRIM 0x5c`,
`ST RGBAQ XYZ2`) and per vertex:

```
per influence (1..10)  qw {f32 x, y, z (bone space, x weight), f32 weight}
                       qw {f32 nx, ny, nz (bone space, x weight), u32 4 x palette entry | 0x8000 on the last influence}
then                   qw {f32 s, t, q (1), u32 1 = no kick (ADC)}   qw {f32 r, g, b, a (128 = 1)}
```

so a vertex is `sum (p_i, w_i) x A[palette[k_i]]` in world space (the node's `(6)` matrix is not applied): the packet's positions
already hold their weight and `w_i` scales the matrix's translation alone, as in the fighters' packets [C code; C picture,
2026-12-22: 0102's gate and sails on the states `s0102_300` / `s0102_900`, the stage's mean difference 4.90 -> 3.03 on the second].
Divided by its weight, every influence of a vertex is one point in the file pose, within 2e-3 m on 0000, 0102 and 0606
(`check_influences_meet`): the arrays' file pose is the bind pose. (Corrected 2026-12-22: "`sum w_i (p_i x A[palette[k_i]])`" with
"no common bind pose, the influences 0.2 m apart" weighted the positions twice: the vertices of several influences, the eagles'
wings, the sails, the curtains, the bats and the mice, were drawn up to 9.9 m off their place.) Strips restart with two no-kick vertices; a **null vertex** (all zero, weight word 0x8000) stands before every
restart (1,329) and is never part of a triangle. Counts over the 65 stages: 2,332 packets, 92,488 vertices (91,159 drawn: 76,524 with
one influence, 13,884 with two, 343 with three, 306 with four, 102 with ten - the wing tips of the eagles of 0000), the weights of
every drawn vertex sum to 1 within 3e-6 (`a4_parse.skin_parts`, `skin_pose`). (Corrected 2026-10: the earlier reading "4..10
quadwords per vertex, a VU1 micro-program not in the blob, not decoded".)

Twelve vertices of 0414's node 162 have a normal of three words 0xffc00000: ordinary huge numbers to the VU, as on 33 of the
models (`model.md` 5.4 "Normals of no number", `a5_parse.vu_numbers`) [C data, 2026-12-22; corrected, port: they reached the engine
as NaN]. The skinned packets' normals are the plain sums over their influences too, not normalised (`model.md` 5.4 "The lit normal").

**Placement**: the array is written by its gimmick object on 286 of the 361 nodes: the clip players
(type 0; the eagles of 0000 / 0014 / 0021 ride kind-3 movers, 3.1), the types 5 (splash pieces), 6 (fire arrows), 10 (mice) and 12
(bats), and the types 1 / 2 / 3 / 4 / 8 whose arrays keep their reset pose (types 2 / 4 / 8 are hidden at a round start). The other
75 (9 stages: 0102, 0130, 0137, 0202, 0250, 0257, 0564, 0578, 0674) are cloth and chains on the **stage's springs** (3.2 "Springs"),
0102's sails among them. All 361 are exported and run. (Corrected 2026-12-22: "arrays without a gimmick ...
stand at an authoring pose or hold zeros (0102: a 16 m water column) and are not exported".)

## 3. Node area [partial]

### 3.1 Node records [L]

`N-1` offsets at 0x50 give variable-size node records (12, 20, 28, 108, 140 bytes ...). Observed record types (first dword, a4/0000):
`0x00870403`-style records (5 dwords: id/flags, float, 3 pointers into a pre-baked table at 0xd3150 that points into the texture
descriptors), `0x00000100, 0, ptr` (12 bytes; `ptr` -> 8-byte `{u32 flags, u32 offset}` entries at 0x11650, offsets are relative to `w18`
and lead to float tables such as UV-animation keys), `0x0a010004 + 4x4 identity matrix + floats` (108 bytes: object matrix, bounding
data, pointers to arrays), `0x0a010101 ...` (52 bytes: index list `00 01 02 .. 09`). Their semantics (object hierarchy, matrices, animation
channels) are not decoded, but the node streams of 3.2 place every draw list (the packets are local to their node, not world space).

**Every scene** [C code, 2026-11-28]: FUN_00117318 (A10 = B03) registers a model's node records through five walkers in this
order: FUN_001621f8 (byte 0 = 2, the effect objects below), FUN_00162608 (the kind-3 movers), FUN_0016bbd8 (the kind-4 gimmick
objects), FUN_00162b90 (the kind-5 instance motion) and FUN_00174608 (byte 0 = 6, the screen filters `0x3dd418[byte 1]`). The
stage load task (A10 0x1e9d38, `STG_MDL`) calls it in every scene that loads a stage but in game mode 3 (DAT_00419d02), and the
select's background loader (`04` 2.2.2 "The 3D background") for its model: so the title's stage, the mode select's, the
ranking's, the select's background and its previewed stage run their effect objects, filters, movers, gimmick objects and
instance motion as an arena does. The remake runs the walkers' systems there with `remake/engine/stage_run.gd` (`StageRun`, beside
StageAnim: StageFx with the wind root (the arcade's one root, `model.md` 5.6 "One root for the whole game"), StageGlow / StageHaze, the stage sounds behind the gate and the buses, the gimmick
objects' smokes; `05` 5.3); the select's background (0038 / 0040: a lens flare, 0039: lightning) included.

**The stage's clocks in a battle load** [C code, A10 FUN_001e9d38 / FUN_001e9b28 / FUN_00115b08 / FUN_00128500 (B03 0x1e9850 /
0x1e9640 / = / =; addresses here A10, B03 in brackets where they differ); C live 2026-12-11, six attract loads read through PINE
every vsync on B03 (stage ids 25, 24, 20), and two loads forced to stage id 4 (a4 0074); its mover and wind again frame by
frame between the ticks, C capture 2026-12-23, `work/captures/load_tasks0074.json` of `tools/intro_capture.py --tasks`; corrected 2026-12-11: the port ran them
from the load's first frame]: the stage load task's case 3 (`03` 2.4.1 "The battle load") runs in
the frame the loading task's word goes 2 (its step 165; the loader's state 3 -> 5 in that frame: `load_attract1.json`,
`load_standard1.json` and the live loads) and makes STG_MDL (`sc3_task_create(.., flags 0xe, prio 0, "STG_MDL", update
FUN_001e9b28 [B03 0x1e9640], exit FUN_001e9c10 [B03 0x1e9728])`, `+0x50` the model chunk, `+0x69` 0) and, through FUN_00117318, the node records' tasks as its
children and grandchildren (11 and 26 tasks on two of the loads: the light owners FUN_00144118 (vtable 0x4b1500, flags 0x300),
StgSnd's FUN_0015f238, the wind root, a task updating with FUN_001f0648 [B03 0x1f0160], which also darkens a falling fighter (6 "Light zones"), the gimmick and filter tasks).  They all run from that frame: STG_MDL's update
counter `+0x28` is 1 in it, and five of the children changed their data on every frame from 166 on.  STG_MDL's update sets
`+0x69` = FUN_001ea5d0 [B03 0x1ea0e8] (the loader's state 5 and DAT_00419cbc [B03 0x4196bc]), 0 unless the loading word is 0
or 3 (and in profile 3, and profile 2 of game mode 0xf), and its flags `(+0xc & 0xf3ff) | 0x800 (when +0x69 is 0) | 0x400
(DAT_00419d00 [B03 0x419700])`; the loader writes
its flags `0xe` (draw type 14, FUN_00115b08, the stage) at state 5, else 0.  sc3_task_run copies the parent's 0x400 / 0x800 into
every child each frame, skips a task's update when its 0x100 and its parent's 0x400 are set, and its draw when it has both 0x200
and 0x800: the children (flags 0x300 / 0xb00 / 0xb80 ...) update but draw nothing while the stage is hidden; STG_MDL itself (no
0x200) is drawn, and FUN_00115b08 draws the model only with `+0x69` set: from the frame the word is 3 (step 171) the render
context lists the model (its entry appeared in that frame) and its draw FUN_00103cd8 runs the transform stream
(FUN_00104300: weights, node matrices, the animation records, the node programs, the flip-books' counters (tuple 0x14) and, in
the draw list, the op-8 UV animations; on 0074 the animation records and the node weights first changed in that frame, the
instance motion's records on every frame from 165).  So in a battle load the node records' tasks run 7 frames before the fight's
first frame (phase 1 / 6 at 172), the model's stream 1.  0074's mover, read on its load every vsync [C live]: FUN_00162608 registers it
at case 3 (DAT_003dcfa8 [B03 0x3dc9a8] 1; its task, flags 0x300, a child of STG_MDL) and FUN_00162358 starts it (t one frame's step,
1/240 on 0074, the target at the path's first point); the mover task's update FUN_00162ae0 steps it in that frame already and on
every frame after, t = (k + 2) / 240 after the load's frame 165 + k (9 / 240 at the fight's first), the target on the path with
it.  FUN_00162ae0 steps every registered mover by the frame's dt DAT_00399570 [B03 0x398f70] (the main loop's, read by most
systems; 1.0 all through the load), x its parent's `+0x58` when that one's `+0x6a` has 0x20 (STG_MDL's `+0x6a` 0), and
FUN_00162718 by the global factor DAT_003dcfb0 [B03 0x3dc9b0] (1.0 from FUN_001622a8, still 1.0 in the load); two cases of
sc3_cmd_exec write `+0x58` (setting 0x20) and the global factor, a command's argument / 100 (B03 0x189240 .. 0x1892b0).
A probe that matches the stage file by its footer bytes alone can take another stage for 0074: 0074's footer lies 0x3f8b30
bytes into its model, past the end of smaller ones (0428's is 0x194380 bytes), where an earlier load's bytes may still sit [L];
a first probe took the loads of stage ids 25 (0428) and 20 for 0074 so and saw a "mover" stand still.  `tools/stage_capture.py`
compares the XF stream word too.
**The port**: a flow bout's viewer holds the stage until its BattleLoad says (`BoutViewer._stage_clock` per VM tick, `_stage_frame`):
the tasks (StageFx with the lightning, StageAnim's movers / instance motion / gimmicks, StageHaze's grid, the type-68 sounds
`StageSound.step`, the grass, cascade, water and breath objects) from `BattleLoad.stage_in` (`_stage_in`, which also makes the
MeteoSun and LgtLight there), the model's draw (`StageAnim.step(.., drawn)`'s stream `_run_stream`, `apply`, StageTex, the
StageShade / StageGlow copies) from `BattleLoad.stage_shown`, each in the tick after the load reaches it, with the fighters' step of that
frame (`stage_due` / `stream_due`, `../05-rendering-audio-ui.md` 3.2 "A phase's camera and the fighters"); the fighters' parts in `_stage_frame` (their UV, the step dust and
grass blades, the wall-hit dust) and the buses run on; `tests/test_stage_clock.gd`, whose 0074 mover equals the game's t and place
bit for bit on the 170 frames of `load_tasks0074.json` (`SC3_LOAD_CAPTURE`).

*The wind*: the game has one root (`model.md` 5.6), made by the battle load's VS set-up when there is none (scale 0.2, no
emitter) and rebuilt from the stage's type-5 record.  The record's task only queues the root's kill and rebuild commands in the
case-3 frame (FUN_001f09e0 [B03 0x1f04f8] -> FUN_001f00d8 -> B03 0x1ef700, the queue `+0x58` / `+0xd8` / `+0xdc`); the root's next update
(B03 0x1ef750) carries them out (FUN_001eff10: WindPara, then the Ring), so the scene before's emitters blow through step 165 and
the stage's come at 166; scale 1.0 at the load's end [C code; C capture 2026-12-23, three attract loads frame by frame between the
ticks: `load_tasks0074.json`, no root before the VS set-up; `load_tasks0324.json` / `load_tasks0344.json`, the emitters of the
bout before; Para (vtable 0x4b2b28) and Ring (0x4b2af0) a frame after the stage's tasks on all three; the scale equal to the
port's on every frame, `test_battle_load.gd` with `SC3_LOAD_CAPTURE`; corrected 2026-12-24: "in the case-3 frame"].  The port: a
flow bout blows the arcade's root (`GameFlow.wind_root`) as the scene before left it until the record's queued commands run
(`BoutViewer._wind_in`, `StageWind.queue` / `flush`), the load writing its scale from the VS set-up on (`BattleLoad.wind`,
UNWRITTEN before); `test_stage_clock.gd` `_wind_root`.

*What waits for the stage shown* (step 171): besides the draws, the updates that test their task's own 0x800 and return at once
[C code, B03; 2026-12-24]: the meteor's (0x16b710: it stands), MeteoSun's AMBIENT copies' (0x16a978: their lights are on no
channel; `load_tasks0324.json`: the two copy tasks there from step 166 with the flags 0x800, their lights (kind 5) on the lists of
channel 0 and of 1 / 2 from step 171 with the flags 0 [C capture]), the two point lights of 0236's clip player (0x1652a8, with the dark
copies 0x165780 they make; `load_tasks0236.json`: tasks from step 114, their lights on the lists from step 120 [C capture]) and the instance motion's hand-over of the lights' scene matrices (0x162cc8: the context's `+0x41c`,
`+0x414`, `+0x418`; the motion itself runs).  MeteoSun's own update (0x16ac80) has no such test.  The port: `StageFx.hidden`,
`StageLights.meteo_step(.., hidden)`, `BoutViewer._light_frame`; `tests/test_meteor_load.gd`.  The port makes the copies in the
stage load's frame, one before the game's; on no channel yet, they change nothing there [L: why the game's first MeteoSun update makes
none is not read].

Left at the viewer's set-up: the stage objects' constructors draw their random numbers from their own generators there, not from the shared
ones at case 3 (`BoutViewer.share_rng`); the game's churn between frames (`03` 4.1 "Between frames") leaves no value at case 3 to
match, "Random numbers" below.

**Stage objects** [C]: records with byte 0 = 2 are the stage's effect objects. The stage object loader FUN_001621f8 walks all N records
(after relocation `+0x3c` points to the offset array at `0x4c`) and calls `table[byte 3](record, parent)` for byte 3 < 0x50 from the
constructor table 0x3dce68 (A10 = B03). Every constructor creates a scheduler task (`sc3_task_create`, 4th argument = a task
descriptor that starts with the task's **name**, ASCII or half-width katakana in Shift-JIS) and stores the record pointer in it.

Record layout, the same for every type (checked on all 274 records of the 65 stages: size = 16 + 8 nt + 4 np, the next record starts less than 16 bytes later) [C]:

```
+0x00 u8 2          object record
+0x01 u8 nt         number of texture references
+0x02 u8 np         number of points
+0x03 u8 type       constructor index (table 0x3dce68)
+0x04 u32           offset of the object's 4x4 matrix (row vectors; FUN_00102488 reads the lengths of its rows 0..2 (scale), the wind its row 2)
+0x08 f32 a, +0x0c f32 b     two type-specific parameters (0 = the constructor's default)
+0x10 nt x {u32 kind (6, 7 for types 0 / 7 / 19), u32 offset}   texture references: all 445 offsets are texture descriptors of the
                              blob's texture pack (section 5)
+0x10 + 8 nt   np x u32       offsets of 32-byte points {vec4 position, vec4 second vector} (the code multiplies the second vector by
                              360.0: rotation in turns -> degrees for most types)
```

Types (constructor and task name from the A10 code, B03 identical; the purpose is taken from the name and the constructor / update
code; counts = records in the 65 stage containers, a4 slots in brackets):

| type | constructor | task name | count (a4 slots) | purpose |
|---:|---|---|---|---|
| 0 | 0x164ba0 | `Kuroko` | 2 (0358, 0508) | cherry blossoms: keeps up to `a` `Sakura` petals falling from point pairs ahead of the camera, `b` more behind the round's start [C code; C capture] (3.3; ported) |
| 2, 23 | 0x159f40, 0x159f60 (FUN_00159dc8 flag 0 / 1) | `LgtSE`, `LgtSuper`, `LgtCtrl`, `LgtLight` (+ `Lghtning`, `LgtCloud`, `Spark`, `bit`) | 4 (0344, 0592), 2 (0344) | **lightning** [C code]: one controller picks the record that strikes; a strike grows a bolt from near point 0 to a target point, lights clouds and flashes; `a` = bolt step, `b` = branch budget, row lengths 0 / 2 / 1 = bolt width / cloud width / cloud height, translation x = 1 marks the near records (glow + sparks); type 23 takes point 1 as the control point (target frame, weight words) (3.3 "Lightning"; ported) |
| 4 | 0x15afb8 | `LFCtrl` | 23 | **lens flare** [C code]: point 0 = the sun, sun sprite size = length of matrix row 0 x 448 lines, `b` = smoothing, `a` = screen tint; one ghost sprite per further point (3.3; ported) |
| 5 | 0x1f09e0 | `ﾒﾝｶｾﾞｾｯﾄ` ("wind set") | 62 | **stage wind** `{a = strength, b = period}`, direction = matrix row 2 (`a4_parse.stage_wind`, `model.md` 5.6) [C] |
| 7 | 0x28ac68 | (unnamed) | 3 (0284, 0291, 0298) | **fireflies** of Grand Labyrinth (texture 0: a green glow, additive): the object's task (FUN_0028a7b8, update FUN_0028a900) keeps the eye, its view direction and a box around the two fighters (`fighter + 0x4420`: midpoint, along their axis half their distance + 1.5 m, 3.5 m high, 1.5 m deep), its child (FUN_0028a838 -> FUN_00288f90, init FUN_002891a0, update FUN_00289670, post FUN_002897d8, draw type 3, half size `a` = 0.135) flies 60 sprites [C code; below, "Fireflies"]; ported |
| 13 | 0x2e7ca0 | `Hitodama` | 2 (0130, 0592) | will-o'-wisp flames floating about the points with tails (created only when np > 0) [C code] (3.3; ported) |
| 14 | 0x291080 | `SplashMng` | 3 (0088, 0202, 0536) | **falling-water streaks** from point pairs with splash sprites where they land; `a` / `b` = the manager's / a faucet's cap (below; ported) |
| 15 | 0x168c50 | `ｻﾞﾌﾞﾝﾎﾞｽ` ("splash boss") | 1 (0102) | the cannon shot / splash controller of 0102: its points are the shot triples (start, mid, target) [C code; 3.1 "Cannon splashes"] |
| 16 | 0x15b018 | `raftctrl` | 0 | raft movement (singleton) [L]: tasks 0x4b1860 / 0x4b1830 (updates FUN_0015b2e0 / FUN_0015ba50, on the instance motion's frame); no stage has a record |
| 18 | 0x2f0e38 | `FLAME`, `KN_FLAME` | 0 (1 in a fighter's model: a5/0104) | **Inferno's flames** [C code; C capture]: 23 flames on his bones, their particles, floor glows and four lights (below; ported) |
| 19 | 0x2e6ed0 | `SnowM`, `Snow` | 10 (0054, 0061, 0310, 0324, 0331, 0400, 0474) | falling particles (snow / ash / embers), `a` = count, `b` = fall speed x 60 [C code] (3.3; ported) |
| 21 | 0x15be08 | `FallCtrl` | 9 (0400, 0414) | rocks falling from a box when it comes into view [C code] (3.3; ported) |
| 22 | 0x16bb78 | `ﾒﾃｵｽﾄﾗｲｸ` ("meteor strike"), `MeteoSun` | 2 (0324, 0331) | **meteor strike** [C code; L for the roles]: no drawing of its own. Init FUN_0016b4c8 (vtable 0x4b2490) copies up to 6 points over defaults ((285, 250, 215), (0.106, 0.858, 2.279), (4, 0.5, 1), (0.267, 0.95, 4.852), (18, 1, 1), (4, 0.05, 0)), `a` = the flash's fade seconds, `b` = the light's rise seconds (2.5 / 0.3 when 0, rates 1 / 60a, 1 / 60b; FUN_0016b448), point 0 / 360 = three heading thresholds (turns). Update FUN_0016b710 follows the translation of the world matrix of the model matrix table +0x40 entry 0 (a node the stage animation flies), heading = atan2(z, x) of its direction: below threshold y it arms, below z it plays sound 0xce (FUN_0027c460) and starts a flash that fades at 1 / 60a a frame; it places stage sound slot 3 at the meteor x 0.018 and moves slot 2 between random points. `MeteoSun` (FUN_0016ab30 / FUN_0016ac80 / FUN_0016af88, vtable 0x4b2430) recolours and re-aims the first lights of kind 9 in the light list 0x39bb70 (channels 0x80000001 / 0x80000002) by the heading and the flash. Ported (`StageFx.meteor_update`, `StageLights.meteo_*`, matches a capture; 3.3 "Meteor strike"), its strike sound too; the sound slots it moves are not |
| 24 | 0x15c8b0 | `Breath` | 2 (0054, 0061) | the fighters' **breath vapour** (singleton `0x3dcd20`; below; ported) |
| 25 | 0x15d6f0 | `VrtxCtrl` | 3 (0270, 0386) | leaf vortex wandering ahead of the camera (`VrtxPtcl` leaves) [C code] (3.3; ported) |
| 26 | 0x288c00 | (unnamed) | 8 (0116) | **flip-book strips** [C code]: textured triangle strips over the paintings / shelves of 0116 that play their `columns x rows` cells together per group `a`, every `b` seconds (with thunder 0xce); 3.3 "Flip-book strips"; ported |
| 27 | 0x2ec440 | `Rain` | 6 (0344, 0592) | rain streaks and floor splashes, `a` = drops, `b` = speed x 60 [C code] (3.3; ported) |
| 28 | 0x287ec0 | (unnamed) | 4 (0344) | wave sheets: a growing, falling, fading half disc of 7 vertices every b seconds [C code] (3.3; ported) |
| 29 | 0x2ed8d8 | `SplashM` | 21 | the fighters' **water splashes** (singleton `0x540f6c`, first record only; below; ported) |
| 32-43 | 0x29e078 + 0x68 k | `BGEFSStH`, `BGEFSPeH`, `BGEFSWoH`, `BGEFSSoH`, `BGEFSWaH`, `BGEFSGrH`, `BGEFSWiH`, `BGEFSMeH`, `BGEFSCaH`, `BGEFSIcH`, `BGEFSLaH`, `BGEFSSaH` | 32: 39, 33: 1, 34: 20, 35: 5, 38: 5, 39: 9, 40: 5 | per-surface **smoke texture** of the fighters' floor dust (stone, pebble, wood, soil, water, grass, wire, metal, carpet, ice, lava, sand) [C]: the record's task publishes the record as DAT_0046963c + 4 k (FUN_0037eb90, cleared by FUN_0037eba0); command 6016's smokes of surface class k take a random texture of it and none without it (`motion-commands.md` 5; exported in `extras.sc3_stage_fx`, run by `remake/engine/fighter_fx.gd`) |
| 64 | 0x2f2288 | `FeatherM`, `Feather` | 0 | feathers [L]; no stage has a record, not ported [C data] |
| 65 | 0x2f6f30 | `GrassM`, `Grass` | 1 (0522) | **drifting grass blades** in the view of a bout's first frames (below; around the camera all the time after the `Twister` of command 5007) |
| 68 | 0x15eca8 | `StgSnd` | 22 (0000, 0040, 0074, 0088, 0236, 0270, 0310, 0372, 0428) | **stage sound** [C code]: `a` = mode 0..4 (0 timed one-shots at points or model matrices, 1 one-shots on a matrix's swing reversal, 2 the music level by distance, 3 / 4 move a sound slot: to the point nearest the eye / from point 0 to point 1), `b` = the sound 0xca + 2 b (modes 0..2) or the slot (`FUN_0027c898(stage id, slot)`, modes 3 / 4); at most 8 entries a stage. Ported (3.3 "Stage sounds", `StageSound`) |

**Inferno's flames (type 18)** [C code (B03); C capture `flame_attract1.json`, 2026-12-24]. The loader runs over a fighter's model too
(0x1e0f34: `FUN_00117318` when the fighter's `+0x535c` is 0, which every normal load makes it), and one record of the DVD's fighters is an
effect object: Inferno's a5/0104, chunk 0, node 22, with no points and two textures, an 8 x 8 flip-book of 256 x 256 (UV table 0x43a520)
and a floor glow of 32 x 32. The constructor FUN_002f0880 makes, under his model's task:

* **23 flames** `KN_FLAME` (FUN_002ef810, update FUN_002efbe8), one on each matrix slot 2 .. 0x16 and two halfway between the slots
  15 / 16 and 19 / 20: a sprite (draw type 3, ALPHA `Cs x As + Cd`, colour (1, 0.47, 0.3) at alpha 1.6995) of half size `0.25 + 0.05 r`, 0.05 more on 15, 16, 19 and 20.
  Its base is the bone (his current matrix array) + half its half size in y: at once for the slots 2, 0x10 and 0x14, 0.3 of the way
  a frame for the others, which come from the origin on the first frame he is drawn. It sways about the base by `0.1 x (sin p,
  (sin q + 1) / 2, sin s)`, the phases stepping 0.001, 0.01 and 0.0033 turns a frame. While he takes hits (`+0x3a58` > 0) each new
  hit draws a push `0.03 + 0.02 r` that adds to the sway and falls by 0.0025 a frame (at most 0.8), and the bases follow by 0.1 only (0.4 for the three; the two
  between go to the slots 0x17 / 0x18 themselves); after the hits and a wait of up to 20 frames the sway falls back to 0.1 along a cosine in 30.
  The cell moves on every third frame (the VSync count 0x398f90 + 1 a multiple of 3); after a row of 8 a new row and mirror are drawn;
* a **pool of 184 particles** `child` (init FUN_002ef180, update FUN_002ef638): every flame starts one at its place when the count is a
  multiple of 3 (FUN_002ef530: the first spent one). Its velocity, drawn once at the load, is up to 0.005 m sideways and 0.01 m up a frame; half
  size = alpha x 0.15, the alpha falls from 1.133 by 0.04167 a frame, 8 steps of three frames long, colour (1, 0.67, 0.5). All start spent for their first 8 steps;
* a **glow** `FLR` on the floor under each flame (FUN_002eed50, update FUN_002eefe0): a flat quad (draw type 20) of side
  `3 x 0.84975 x 0.33 / (height / 2 + 0.5)`, colour (0.55, 0.275, 0.125) at half of 0.84975; 10 m below the floor when the flame is under it;
* **four lights** on both fighters (`root-a4.md` 4.1 "The lights of tasks").

While he is not drawn (`+0x2334` = 0) the flames, the pool and the glows stand still undrawn, but for the pool's init and first
update at the load; the lights go on. The constructor's other colour sets (fighter ids 0x2b, 0x2c, any other) belong to no model of the arcade.
The port: `extras.sc3_flames` of `fighter_0104.glb` (`sc3_gltf.flame_extras`), `engine/inferno_flames.gd`. On the capture (1,193 one-step
frames, 92 pushes) every flame, glow, particle and light equals the game's within 2e-4 (`tests/test_inferno_flames.gd`, `SC3_FLAME_CAPTURE`; the random
draws are taken from the frames), and on three save states of attract bouts on 0040 the port's flames, drawn where the picture's
own sprite packets put them (`flame_capture.of_packets`; the state's tasks are a cell further), equal the game's picture: 92 .. 100% of the pixels
they light are within 16 levels of it (92.5 .. 98.9% within 8 where they add more than 32), every median within a level; without the flames none of those above 32 is
(`states_inferno/strong_*.json`, `tests/render_state.gd`'s `_flames_` pictures, `SC3_FLAME_STATES` of `tools/test_flame_capture.py`) [C picture].

None of these objects except the wind changes the fight. `a4_parse.stage_objects` decodes the records; the remake runs the wind and the lens flare (3.3).

**Record kinds** [C relocation, FUN_00149108 by byte 0; counts over the 65 stages]: 0 (6,917; `+8` list of `byte 1` pointers), 1 (248;
list at `+0x28`), 2 (253, the effect objects above), 3 (33 on 10 stages, FUN_0014b5d0: **kind-3 movers**, below), 4 (601, **gimmick
objects**, below), 5 (13, the instance motion of 3.2), 6 (29, one per stage on 29 stages, FUN_001746c0: **screen filters**, below).
Kinds 0 and 1 are an index of the draw nodes [C data, L role]: their lists lead to `{u32, u32 pointer}` pairs whose pointers are
draw-stream blocks and skinned draw lists of 3.2; a kind-1 record carries the bone palette of a skinned node (byte 3 = its size,
bytes `+4..` = the slots: 0102's first record `3 2 0 1` and list 0x29e20 -> 0x1c370 are exactly the palette and draw list of the
`(0xb)` tuple of its sail). No run-time reader was found; the port draws from the node streams. (Corrected 2026-10: kind 3 was
counted as 23 records with an unknown role; kinds 0, 1, 6 were "not decoded".)

**Screen filters (kind 6)** [C code]: FUN_00174608 calls the constructor `0x3dd418[byte 1]` of each record: type 1 (25 stages)
FUN_00174938 -> task FUN_001747f0 / init FUN_00174808 / draw FUN_00174900, type 2 (0310, 0324, 0331, 0400) FUN_00174ba0 -> task
FUN_00174998 / init FUN_001749b0 / update FUN_00174b08 / draw FUN_00174b68; both queue a GS packet on the list `DAT_00398a08 +
0xd90` every frame (FUN_001041c0). Record: `+0xc` -> 4 words cfg, `+0x10` -> 8 floats params, `+6` count of the `+0x14` pointers.
* Type 1, **soft glow** (packet FUN_00171aa8): RGBAQ black, the frame (320 x 224 field) is copied through TEST_2 = `0x3000b | cfg[1]
  << 4` (alpha test GEQUAL with AREF = cfg[1] on the frame alpha) and halved to 160 x 112, softened by cfg[3] passes of two copies
  shifted by +-1/2 texel (FUN_00171420 offsets 8 / -8 in 1/16 pixel), then drawn over the whole 640 x 448 frame with the vertex
  colour `min(128 hsv, 255)` modulating it and ALPHA from cfg[2]: 0x44 -> 100 = `(Cs - Cd) FIX + Cd`, 0x48 -> 0x68 = `Cs FIX + Cd`,
  0x42 -> 0x62 = `Cd - Cs FIX`, FIX = cfg[0]. `hsv` = FUN_0011b098(params[0..2], 1): hue in sixths (sector 0..5 of the RGB hexagon),
  saturation lerps toward white, value scales (0014: (0.6, 0.6, 1) -> (1, 0.76, 0.4); 0216: (5, 0.54, 1.93) -> (1.93, 0.89, 1.93)).
  Values: FIX 17..150, modes 0x48 (18 stages) / 0x44 (7), passes 0..5, AREF 0 on 19 stages, 40 / 129..255 on 6 (0428, 0488, 0606,
  0764, 0778, 0792: the AREF above 0x80 passes only pixels last drawn with more than full alpha, "The masks" below).  The passes in full
  [C code, 2026-11-28]: the clear (black, alpha 0xff) and the copy go into FBP 0x162 (320 x 224), the copy's texture coordinates
  `(16 x + 8) << 1` (FUN_001712b0: the destination pixel's centre in the source, so each pixel is one bilinear sample between its
  2 x 2 texels), TEX0 TCC 1 DECAL with CLAMP's region 0 .. 639 x 0 .. 447; the halving into FBP 0x185 (160 x 112, FBW 3) and
  everything after it RGB only (TEST_2 0x33001: ATST NEVER, AFAIL RGB_ONLY); each blur pass copies FBP 0x185 into FBP 0x191 at
  `16 x + 8 + 8` and back at `16 x + 8 - 8` (FUN_00171420); the doubling into FBP 0x162 at `(16 x + 8) >> 1` (FUN_00171368); pass 5
  samples FBP 0x162 the same way over the 640 x 448 scene buffer FBP 0 (TCC 0, MODULATE: `Ct Cv >> 7`, at most 255), with ALPHA_2 as
  above, then TEST_2 goes back to 0x5002d.  The GS's bilinear sample: the taps at `(u - 8) >> 4` and the next (u in 1/16 texel),
  each clamped to the region, the weight `(u - 8) & 15`, the rows mixed first, every mix `a + ((b - a) f >> 4)` truncated.  The
  vertex colour: FUN_0011aa20 packs `128 hsv` truncated (VMULi, VFTOI0), at most 255, alpha 128 (0014: (128, 97, 51, 128); 0216:
  (247, 113, 247, 128)).  Ported pass for pass [C code + picture; corrected: "ported [L] as Godot's environment glow (bloom 1, one
  level at a quarter width, the colour as glow map)"]: `engine/stage_glow.gd` (`StageGlow`, a CompositorEffect on the frame buffer's
  values before GammaFrame's decoding, `GammaFrame.add_before`): compute passes in the game's buffer sizes, the 640 x 448 grid
  sampled from the port's frame at each game pixel's centre, the final pass at the port's pixels; `--filter=off`.  Its GPU passes
  equal the packet's model `tools/glow_capture.py` `run` value for value on a synthetic frame for four records (0014, 0054, 0291,
  0428: `tests/render_glow.gd`, `tools/test_glow_capture.py` with `SC3_GLOW_RENDER`).  **Checked against the game** [C picture,
  B03 PINE + save states, 2026-11-28]: a save state cannot show the glow's buffers (it is taken while the next frame draws: the
  scene buffer half drawn, texture uploads over the glow's pages), so `glow_capture.py pair` saves two states of the same attract
  frame from one start state, the second with pass 5's FIX patched to 0 in the packet (FUN_00172000 builds it once at the
  filter's init, FUN_00174900 queues it every frame; patched two fighter ticks after the load, since the load restores EE RAM
  while PINE reads it), and the model run on the picture without the glow gives the picture with it: the displayed buffer FBP
  0x8c (PSMCT16, `gsmem.read16`), compared on 8 x 8 block means of the added colour away from the attract's 2D layers, which the
  game draws after the glow (`SC3_GLOW_PAIRS`).  **The picture** [C picture, 2026-11-28; corrected: "the model's excess on the
  additive stages (about 2 levels of its input) [H: a layer drawn after the glow, or the 16-bit picture's dither]"]: the frame's
  end copy of the 32-bit scene into the 16-bit buffer dithers by the GS's DIMX (0x4656302074640212: row y & 3, column x & 3)
  and keeps `(X + DIMX + 6) >> 3` in each channel's 5 bits (COLCLAMP, `glow_capture.to_picture`), so the model runs on the scene
  behind the flat picture (`scene_estimate`: the middle of the 8 values the rule maps to each pixel's, 255 under 248) and not
  on the picture's own values, which sit 1.75 levels above the scene on average (DIMX's mean -0.75 plus 6, less the 3.5 the
  truncation drops): the excess an additive glow added on them.  0014 (additive, FIX 60, 2 passes): the
  game adds (26.63, 16.00, 8.02) on average, the model (26.41, 15.82, 7.91), block error median 0.58, 95 % within 1.16
  levels, the block means' correlation 0.989 .. 0.999; 0054 (mix, FIX 50, no pass): (-1.38, -1.30, -1.32) against (-1.44,
  -1.43, -1.44), 0.52 / 1.23, 0.91 .. 0.95; 0291 (additive, FIX 128, 5 passes): (20.13, 17.76, 11.70) against (20.86, 17.82,
  11.72), 1.00 / 1.65, 0.9992 .. 0.9995.  **The masks** [C picture + code, 2026-11-28]: the GS writes each draw's As to the frame's alpha, so the
  copy passes the pixels whose last draw wrote an alpha of AREF or more.  On 0428 (AREF 250, additive, FIX 128) the game's glow
  lies on four bright spots of the floor (8 % of the frame, up to 152 levels added).  Every stage texture of the five stages
  with AREF above 0x80 is TFX 0 (MODULATE: As = At x Av >> 7), and the textures whose GS alpha (before the export's 0x80 -> 255
  scaling) reaches AREF are the masks: 0428 descriptors 32, 34, 37, 38 (AREF 250), 0488 1 .. 4 (255), 0606 23 (129), 0778 2, 25,
  26 (222), 0792 5 .. 9 (129) [C data]; on 0428's pair the marks are descriptor 37's, the opaque floor texture (Av 0x80, so
  As = At; 18 % of its texels at 250 or more; two GS mip levels with their own alphas).  The shadows' End sprite
  (`FUN_001f9200`, docs/05 3 "Shadows") draws after every stage and fighter layer with ALPHA_2 0x44, whose alpha write puts the
  shadow colour's A (`min(trunc(w x 128), 255)`, below 0x80) into every shadowed pixel: no shadowed pixel passes [C code +
  picture: 0428's spots end at P2's shadow].  A draw writes As where its alpha test passes (TEST_1: 0x50000 every pixel,
  0x5002d where As > 2, 0x53001 none: ATST NEVER, AFAIL RGB_ONLY; `a4_parse.alpha_write`), whatever As is, so a later
  layer over a passing pixel takes the pass away again [C code].  A stage's blended section draws with ZMSK 1 (no z write):
  each triangle of a draw over a pixel writes its As in turn and the draw's last triangle there wins [C packet; 0428's node
  131 lies over itself].  Ported: the export gives the alpha-writing textured descriptors (those that blend, or that reach
  AREF) with their raw alphas and levels (`extras.sc3_glow_mask`, `tools/sc3_gltf.py` `glow_masks`, `a4_parse.decode_textures`
  `raw_alpha` / `raw_levels`), and `StageGlow.mark` gives each of their drawn surfaces two alpha passes, child instances sorted
  right after the mesh node (Godot orders an instance's next passes by its depth alone, so they stacked in any order): the
  clear multiplies Godot's colour alpha by 1/16384 (blend_mul, the RGB x 1), the write adds 4096 + 16 As (blend_add adds ALPHA
  squared, the RGB nothing; corrected 2026-12-22: 1/1024 and 256 + As, to which the additive layers over 0792's clouds, As 128,
  added 1 and passed its AREF 129), both where the draw's own alpha test passes, the write outside the shadows' mask (a ShadowPass
  client); both draw the surface's triangles in reverse order under the stencil (the clear sets 0, the write passes where it
  is not 2 and sets it), so the first passing triangle in Godot's order is the GS's last.  The copy reads a game pixel's alpha
  as `(a - 4096) / 16`, rounded, where the nearest port pixel was written, the full alpha elsewhere, and pass 5 puts the alpha
  back.  Checked
  on 0428's pair (`remake/tests/render_state.gd` renders the port's mask on the state's camera, node matrices and shadow
  volumes, the `glowmask` picture; `glow_capture.py compare --mask` runs the model on the scene behind the game's picture
  without the glow through that mask): the game adds (2.13, 2.41, 3.10) on average, the model (2.12, 2.39, 3.10), 95 % of the
  blocks within 0.92 levels (2026-12-22, a new pair; on the first one, before the encoding above and `scene_estimate`, (3.57, 3.88,
  4.48) against (3.38, 3.69, 4.30)); without the shadows' rule the model added too much and the bottom spot ran into P2's shadow, with
  the passes as next passes node 131's two writes on one pixel summed, which read as passing over the sky.  **The fighters' blended
  layers take the marks away** [C picture, state `s0428_300`, 2026-12-22]: they write their own As (sections 0 and 1 before End, whose A
  replaces it under the volumes, section 2 after it: `model.md` 2.2 "The frame's three lists") [corrected 2026-12-22: "sections 1 /
  2 after End", in the port's passes too], so 0428's floor does not glow behind Abyss's dark aura, a billboard twice his width whose As is far below 250;
  `StageGlow.mark_model` gives them the passes with every AREF (their opaque surfaces only with a low one: their depth hides the
  marks behind them).  Before, the port added a bright spot there; the whole picture's mean difference goes 6.23 -> 5.50.  [port: a
  draw without alpha passes (the effects', the ALPHA_1 RGB_ONLY layers) scales a written alpha as Godot's blend does (x (1 - a) for a
  mix, + a squared for an add), where the GS keeps it (RGB_ONLY) or writes its own As].  **A low AREF** [C picture, 2026-11-28;
  corrected: "0764's AREF 40 passes the whole frame (no mask)"]: up to 0x80 every alpha writer can fail the test, so 0764 (AREF
  40, `StageGlow.marks_all`) marks them all: the stage's alpha-writing layers (`glow_masks` takes every alpha-writing draw of
  a stage whose AREF is at most 0x80, not only those whose texture reaches it), the fighters' and weapons' own surfaces
  (`StageGlow.mark_model`: their texels' alpha x Av >> 7, no env pass needed) and the shadows, which write End's A (`min(w x
  128, 255)` of the shadow's channel weight w, `ShadowPass` `sdw_alpha`: 0764 79, 0428 57) where the volumes' mask is set.
  Two port bugs this found: the passes followed the fighters' bind-pose box (`_follow`: the AABB culled them in most poses)
  and a variant's material swap dropped them (the mask read 0x80 on the fighters).  The save state's scene buffer holds the
  next frame mid-draw (the fighters' set 0 alone, alpha 128 on 13593 pixels, 127 on about 150), so the game's own alpha of the
  pictured frame cannot be read there.  **The env
  passes are masks too** [C picture + data, 2026-11-28]: the fighters' and weapons' env pass (`sc3_env`, the sphere map drawn
  again over the surface) is TFX 0 with Av 0x80, so it writes its texel's own alpha: the 0606 base state's scene buffer holds
  95 .. 250 under Talim's (a5/0018) chest pass (texture 0x4110 over 0x3510, whose alphas run 93 .. 250) and 128 over the rest
  of both fighters; of the a5 models' 53 textures above 0x80 47 are env passes' 32 x 32 sphere maps and the other 6 are Night
  Terror's wing flames (a5/0592 .. 0597 texture 0x690, an additive draw of section 1) [C data; corrected 2026-11-28: "no draw
  uses the other 6", their entries lost with the draw lists read as fixed entries, `model.md` 2.2].  The stage's env passes (`sc3_stage_tex.env`) write At x weight >> 7:
  0778's shards (230 nodes, descriptor 4 under the env passes of descriptors 25 / 26, whose alpha is 224 everywhere, every
  weight 1) pass its AREF 222.  Ported: an env pass whose texture goes above 0x80 carries its raw alpha (`glow` = {max, alpha,
  levels}, `tools/sc3_gltf.py` `env_glow`; a stage's only where `max` reaches its AREF), and `StageGlow.mark_env` chains a mask
  pass after the env material on the same sphere-map coordinates (`StageTex.ENV_UV_GLSL`, shared with the env shader), Av 1,
  a ShadowPass client but in section 2 (drawn after End).  The other pairs: 0606 (AREF 129, only
  a fighter's chest pass passes; the port's mask on the fighters' previous matrix arrays, `_glowmask_1`, 29 pixels): the
  game's and the model's means equal within 0.01, the block means' correlation 0.95, block error at most 3.8 (2026-12-22, a new
  pair without Talim: nothing added by either); 0488: no glow in the game nor in the model; 0792 (2026-12-22, its shards in view;
  corrected: "no glow"): the shards' env passes (224) pass AREF 129, the game adds (1.15, 2.14, 2.62), the model (1.15, 2.13,
  2.63), 95 % of the blocks within 0.76 levels; 0764 (AREF 40, the port's mask on the state's previous matrix arrays): the game adds
  (6.49, 9.32, 12.27), the model (6.45, 9.31, 12.29), correlation 0.9959 / 0.9974 / 0.9969, 95 % of the blocks within 1.44
  levels, against 1.53 and 0.9953 for the whole frame (the regression in `tools/test_glow_capture.py`: the mask must fit
  better; with Hwang's section-2 layers below: 1.42, 0.996 / 0.9977 / 0.9971).  **The spot at (432, 168)** [C picture + state
  + code, 2026-11-28; corrected: "Open [H]: ... under Kilik's trail ... an alpha write below 40 the port lacks: a stage layer
  hidden behind the trail, or a late section's blend" (the pair's fighters are P1 Olcadan and P2 Hwang)]: the game adds 12.96
  there, the model on the port's mask 18.3.  Pairs with the copy's alpha test patched (`glow_capture.py pair --aref K`:
  `find_copy_test` finds the copy's TEST_2 (ATE, AREF 40) within 0x800 bytes before the packet, 0x179abc0 on 0764's base
  state, and each run writes AREF K there; `--from-base` repeats an earlier pair's base state): with AREF 0 the game's glow at
  the spot equals the unmasked model ((11.62, 24.75, 18.12) against (11.44, 24.62, 18.84)), so the difference is the alpha
  alone; the sweep K = 1 / 8 / 20 / 32 / 40 and a bounded deconvolution of the glow's change (each cut copy pixel spreads
  through the blur passes) put the cut half-resolution pixels on Hwang's hair.  Their alpha is written by single-triangle GIF
  packets in the picture frame's ordering table (the effects'): Hwang's section-2 layers, descriptors 0x1e80 / 0x1f00 / 0x2700
  (ALPHA_1 0x44, TEST_1 0x5002d / 0x50000; `model.md` 2.2 "Section 2"), which the export had no geometry of.  Their As = At x
  Av >> 7 rasterized from the packets over the port's mask gives the game's glow at every block of the spot (the port's own
  mask wrote every pixel of a blended layer, those its alpha test drops too, until 2026-12-22: the passes now test As > 2 as the
  draw does, which AFAIL KEEP leaves alone); with the export
  fixed, the port's own mask (`render_state.gd`) gives (8.91, 17.48, 13.73) at (432, 168) against the game's (8.75, 16.88,
  13.25) (`tools/test_glow_capture.py` `SPOT_FLOORS`: 7.74 without them), 0428's p95 1.79 -> 1.68 too.  The fighters'
  blocks and the right edge (x 616 .. 632, y 272 .. 328), 2 .. 2.5 levels low, were the picture's own ceiling: the 16-bit picture
  ends at 248 and its steps hide up to 7 levels, so the model now runs on the scene estimated behind the picture without the glow
  (`glow_capture.scene_estimate`) and is compared as a picture (2026-12-22, a new pair: the game (7.93, 11.88, 14.65), the model
  (7.84, 11.77, 14.63), 95 % within 1.3 levels) [C picture].  What the spot is not [C picture + data, 2026-11-28]:
  it lies off the fighters (4 % of its block on their depth picture, which then held their blended layers of sections 1 / 2
  and the alpha-tested ones' holes too and no back faces), on the brightest part of the trail (the picture frame's
  own strip of fx 14 / 5, `draw_records.picture` `back`: up to 132 levels of green there) over the stage; the trail as a whole
  is in the glow's source (the blocks within 3 of it: mean error 1.09 with the trail, 2.07 with half of it, 2.63 without; each
  other effect strip taken off the source fits worse, fx 35 much worse: correlation 0.79 against 0.93); the trail's own alpha
  writes pass (vertex alpha 0.88 .. 1.0 x its texels' 0x80: 113 .. 128, the strips' alpha writes in the mask change nothing);
  no other draw record reaches the spot; the 16-bit picture's ceiling (the model compared after `to_picture`) takes 1.6 of the
  7.7 green levels.  Half the trail at the spot alone gives the game's (9.11, 14.77, 13.44 against 8.75, 16.88, 13.25) [C, above:
  the pixels Hwang's section-2 alpha cuts].  The stage's textures: two of 0764's six have texels below 40 (offsets 27152, 32 x 32, 79 % of them; 27280, 64 x
  64, 25 %), both marked by `glow_masks` (every alpha-writing descriptor at an AREF of at most 0x80); nor the frame background
  where no stage draw lies: its fill's colour has the alpha 1.0 (A10 FUN_00252560 writes +0x8c = 1.0 after FUN_0011aed0, whose
  fourth component would be its argument clamped to 0 .. 2), x 255 into RGBAQ, so it passes [C code].  **The title** [C picture, 2026-11-28]: 0778 is the title's stage (stage 50,
  docs/03 2.4 "The logos and the title"), which no attract bout loads, so `glow_capture.py pair --title` waits for the title
  scene (the scene word = 6), counts vsyncs (the title runs no fighter ticks) and also saves `_prev`, one vsync before the
  glow state, in a run of its own from the base state (the emulator runs on while a save is written): its scene buffer holds
  the alpha that the frame the pictures show wrote (`state_alpha`, `compare --alpha`).  On that alpha the model gives the
  game's glow: the game adds (0.12, 0.18, 0.29) on average, the model (0.11, 0.18, 0.29), correlation 0.998 .. 0.9997.  The
  port's mask (`render_state.gd` on `_prev`, no fighters outside a bout: the extract's `flow_scene`, the scene word) marks
  1119 of the game's 1124 passing pixels and 8 more (corrected 2026-11-28: 1024 and 85 more, before the later layers' clears
  1031 and 324): the frame lay half a game pixel up and left of the GS's (`BoutCamera.set_gs_fov`, docs/05 3.1), the env
  passes' lines were lost behind their opaque bases (equal Z: `GsDepth.COPLANAR_BIAS`) and At came from Godot's filter, not
  the GS's bilinear in 1/16.  The 13 left are single edge pixels of the shards (4 or 5 of the 9 around each pass in both
  marks) [L: the GS's 12.4 fixed-point vertices from the VU1's products against the port's float raster; not the mask passes'
  own vertices: truncated to the GS's 1/16 pixel in their shader (with their depth a pixel's slope nearer) they gave 7 extra /
  15 missed, rounded 9 / 8, x floored and y raised 7 / 7 (2026-11-28); not the port's sampling either: the grid reads the port
  pixel nearest each game pixel's point, up to 0.18 game pixels off across the 2.8 port pixels a game pixel spans in x
  (`render_state.gd` SS 3, exact in y), and the 13 pixels' offsets (mean 0.09) are those of every column (mean 0.093)]; the model through
  the mask adds (0.11, 0.18, 0.29), correlation 0.9975 .. 0.9996, every block within 0.01 levels (`TITLE_MASK_FLOORS`).
* Type 2, **distortion grid** (FUN_001749b0 / FUN_00173418; every frame FUN_00174b08 -> FUN_00173750 into the next of three
  packet buffers) [C code]: cfg = (FIX, ALPHA mode, columns, rows) (0310: 38, 0x44, 11 x 29; 0324 / 0331: 100, 0x44, 21 x 15;
  0400: 128, 0x44, 11 x 29), params = (p0, p1, p2, p3, p4, hsv) (the hsv (0, 0, 1) on all four: white; p3 0). A row of offsets
  under the last one gets `(r - 0.5) p2 x (0.625, 0.875)` every frame (texture units of the 1024 x 512 frame copy); every node
  takes `v p0 + (node below) p1` (top to bottom, so the offsets rise), plus `below x p4` when FUN_00154740 is below `p3 x 2^31`;
  the update runs `DAT_00398f60` times a frame (the video mode: 1 in every arcade state read); at load row `rows - 1 - j` =
  source x `p1^(2^j)`.  **The draw** [C code, 2026-11-28; corrected: "the frame is drawn over itself as strips through the
  shifted UVs, colour 0x80"]: FUN_00173750's packet (context 2) reads the scene buffer FBP 0 as a 1024 x 512 PSMCT32 texture
  (TCC 0, MODULATE by the colour 0x80, TEX1 0x60 bilinear, region clamp 0 .. 639 x 0 .. 447) and draws it into FBP 0x162 (640
  wide, RGB only: TEST_2 0x33001, ALPHA_2 10 = Cs) as `columns - 1` triangle strips: strip i runs (i, 0), (i + 1, 0), (i, 1),
  (i + 1, 1), ... on the regular grid (`640 / (columns - 1)` x `448 / (rows - 1)` pixels, XYOFFSET_2 (0x6c00, 0x7200)), S =
  `i 0.625 / (columns - 1) + 1/2048 +` the node's u offset, T = `j 0.875 / (rows - 1) + 1/1024 +` its v offset, Q 1 (RGBAQ):
  each cell is split from its top right to its bottom left corner, S and T linear in each triangle, and an unshifted pixel lands
  on its texel's centre (the GS evaluates a pixel at its integer position).  FUN_00173418's packet (built once after the grid)
  then copies FBP 0x162 over FBP 0 with FUN_00171208's 64-pixel sprites at the texel centres (TEX1 0: nearest), MODULATE by
  the colour `min(128 hsv(params[5..7]), 255)` (FUN_0011aa20), ALPHA from cfg[1] (0x44 -> 100: `(Cs - Cd) FIX + Cd`, FIX =
  cfg[0]), TEST_2 0x33000: a shimmer.  **Checked against the game** [C picture, B03 PINE + save states, 2026-11-28]: the
  glow's pair (`glow_capture.py pair --force` on stages 17 / 18 / 18 layout 1 / 23, the mix's FIX patched to 0 in FUN_00173418's
  packet) and `compare_haze`: the packet's model `haze` on the picture without the haze, through each of the haze state's three
  draw packets (their vertices are that frame's texture coordinates), pixel by pixel away from the attract's 2D layers: the
  packet before the task's current one (`+0x50`; the picture is the frame before the state's) gives the game's picture,
  within one 5-bit step on 99.84 % (0310), 99.31 % (0324), 99.62 % (0331) and 96.95 % (0400, FIX 128: the whole picture
  warped) of the pixels, the changes' correlation 0.88 .. 0.95, 0.88 .. 0.95, 0.85 .. 0.91 and 0.94 .. 0.98 (the residue is
  the 16-bit pictures' steps and dither, which the model moves with the offsets: no structure); the current and the oldest
  packet fit worse (0310: 83 % within a step, correlation 0.70 .. 0.74), and so do bilinear cells (0310: 97.8 %, 0.87 .. 0.93; on
  0324 / 0331, whose offsets stay near a texel, slightly); both runs hold the same packets (one random sequence from the start
  state).  Ported as a CompositorEffect after the transparent pass (`engine/stage_haze.gd`) in the GS's integers [corrected
  2026-11-28: bilinear cells, no colour; then "Godot's float bilinear sample, the port's own random numbers"]: the grid steps on
  the CPU on the game's generator, libc `rand` (FUN_00154d30 for the source row, FUN_00154740 for the spark test while p3 > 0),
  **one state for the whole game** [C capture, B03 PINE + save states, 2026-11-28; corrected: "a stream of its own"]: newlib's
  `rand` (state B03 0x4b0590, A10 0x4b0b90; `s = s x 0x5851f42d4c957f2d + 1`, the draw `(s >> 32) & 0x7fffffff`;
  FUN_00154d30 = `(rand & 0x7fff) x 2^-15`) serves 487 call sites; the save states of 0310 / 0324 / 0331 / 0400 hold the
  grid's newest source row 592 .. 1476 draws after the state's seed, and `tools/glow_capture.py grid` (the task found by its
  vtable B03 0x4b2160 in the task pool: +0x54 the grid, +0x68 p0 .. p4, +0x7c / +0x7e columns / rows, +0x80 the packet index
  0 .. 2) reads the grid, the seed and the index on every frame: of 0310's 219 and 0324's 236 stepped frames every update
  (one, or two where the index moved by 2) equals `check-grid`'s step from the captured grid on the captured seed, the
  source row found 2 .. 5 draws into the frame (other callers draw before it and hundreds after), and the 20 / 3 frames
  without an update keep their grid.  The EE's FPU arithmetic counts: products round toward zero (chop), the sums are
  PCSX2's `fpu_add` (`StageAnim.fpu_add`), the source row `chop(chop((r - 0.5) p2) x 0.625 / 0.875)`, the spark test
  `rand < chop(p3 x 2147483520.0)` (0x4effffff), at load `k = chop(k x k)`.  The port draws from the bout's generator
  (`BoutViewer`: `StageHaze.share(bout.vm.rng)`) or the flow's (`StageRun`), the generator every ported libc caller uses, so
  each update equals the game's for the same state (`test_stage_filter.gd` with `SC3_HAZE_GRID`: 196 / 232 single updates
  equal); the offsets equal the game's frame by frame only where every caller between two updates is ported with the
  game's draws (the stage objects, the wind, the fighters' effects, the step dust, the voice sequences and the HUD all draw the
  game's generators, 3.1 "Random numbers" and `03` 4.1 "Who draws what"; the smokes' inits run after the frame's creators [L]):
  between two captured frames the game drew a median of 909 (0310) / 907 (0324) libc numbers, up to 2376, none in 18 / 2
  frames (the seeds' distance on the LCG, the grid's own 22 of them), so a port frame must match every one of those callers
  for the next frame's grid to start on the game's seed; that is checked only per captured state [C capture, 2026-11-28]);
  a compute pass puts the port's frame on the 640 x 448 grid (the glow's `grid_value`), a second takes at each port
  pixel's place the GS pixel's S and T (the offsets interpolated in the strips' triangles, plus the texel's centre) in 1/16
  texel, the GS's bilinear sample of the grid (`gs_sample`: the taps' weights in 1/16, truncated), MODULATE (`Ct Cv >> 7`) and
  ALPHA_2 over its own value: equal to `glow_capture.haze` on 99 % of the pixels of a synthetic frame and within the ties'
  rounding on the rest (S x 16384 or T x 8192 within 2e-3 of an integer: float32 in the shader; `tests/render_glow.gd`,
  `tools/test_glow_capture.py` with `SC3_GLOW_RENDER`, `HAZE_GPU_FLOORS`); `--filter=off`;
  `viewer_0008_stage0310_distortion_off_on.png`; on the frame buffer's values before GammaFrame's decoding
  (`GammaFrame.add_before`; corrected 2026-11-28: the viewer had replaced the camera's compositor, so the haze stages' frame was
  not decoded).  Through the picture's rule (`compare_haze` `picture`: the packet on the scene behind the flat picture) the
  game's haze pictures are 99.82 .. 100 % within one 5-bit step and 56 .. 61 % equal, the mean difference 1.26 .. 1.55 levels
  (`HAZE_PICTURE_FLOORS`).  On new pairs of the four (2026-12-22) the packet's
  model puts 99.84 / 99.21 / 99.68 / 96.31 % of the pixels within a step, the changes' correlation 0.89 .. 0.95, 0.88 .. 0.95, 0.80 ..
  0.93 (0331's are small, 2.45 levels on average) and 0.96 .. 0.99, and through the picture's rule 99.77 .. 100 % within a step.

**Gimmick objects (kind 4)** [C code, L for the roles]: the objects that own the **matrix arrays** of 3.2 and write their `current`
element pointer and their **weight word** (array header `+0xc`). FUN_0016bbd8 walks the records at stage load and calls
`table[byte 1]` of the constructor table **0x3dd388** (A10, byte 1 < 0x20). Layout (FUN_0016bc90 relocates `+0x58`, `+0x60`, `+0x64`,
`+0x5c` when byte 4 != 0, and `byte 3` pointers from `+0x68`):

```
+0x00 u8 4, u8 type, u8 bones, u8 clips      +0x04 u8 flag, u8 group, u16 level     +0x08 f32 weight A, +0x0c f32 weight B
+0x10 4x4 matrix                              +0x50 f32 speed / duration, +0x54 f32 radius
+0x58 u32 matrix-array header {current, base, end, weight word, 1.0}
+0x5c u32 (byte 4 != 0)   +0x60 u32 bone table (0x40-byte entries: translation +0x10, parent +0x3d (-1 root), array slot +0x3e,
                                                 used while +0x3f < 2)
+0x64 u32 runtime buffer of the clip player (in the blob's free tail)    +0x68 u32 clips[byte 3]
```

| type | constructor | records (stages) | what it does |
|---:|---|---|---|
| 0 | 0x16cce8 | 82 (15) | **clip player** (below) |
| 1, 2, 3, 4 | 0x16f240, 0x16f2b0, 0x16f320, 0x16f380 | 210, 110, 41, 4 (20 stages) | **breakable walls** of a second manager (DAT_003dd40c): type 1 a wall's intact (or broken) look, type 2 its pieces, type 3 a clip played when the group breaks, type 4 a mark at the break point; at load the weight word := `+8` (type 1), 0 (types 2, 4), unchanged (3) (below; ported) |
| 5 | 0x168ba0 | 4 (0102) | **cannon splash pieces**: registered with the controller of effect type 15 (`ｻﾞﾌﾞﾝﾎﾞｽ`, DAT_003dd310) by byte 5 (slots 0..3), weight 0 at load (below; ported) |
| 6 | 0x15fc18 | 12 (0102) | **projectile launchers** (`factrl` / `traj`, the fire arrows; below; ported) |
| 7 | 0x165ab0 | 1 (0236) | **clip player with two point lights** (FUN_00164fb0 = FUN_0016c160, task vtable 0x4b2280; update FUN_001651a8 = the player FUN_0016c2a0, then keeps element 9's position): FUN_00164ff0 starts two light tasks (FUN_00165938, vtable 0x4b2250: ids 0x80000001 / 0x80000006 of the light list at 0x39bb70 (FUN_00142248 / FUN_00144c98), colours in HSV (hue in sixths) (0.346, 0.58, 1.11, 1) / (0.433, 0.58, 1.11, 1), radii 100 / 90, intensities 0.04 / 0.15) that follow it [C code]: their task names are `bgLight` (0x4c01a0, background) and `huLight` (0x4c01a8, the fighters), ids are channel bit masks of the list object 0x39bb70 (FUN_001444f8 turns a mask into its lowest channel; FUN_00144c98 links a light into each channel of its mask, sorted by +0x34; FUN_00147d68 returns the channel's vec4 at +0x600 divided by w above 1) [C code]; ported: the player (140-frame clip) and the lights with their dark copies (`engine/clip_lights.gd`, `extras.sc3_stage_anim` `lighted`; the rules: `root-a4.md` 4.1 "The lights of tasks"; equal to the game step by step [C capture `light_abyss0236.json`, 2026-12-24]) |
| 9 | 0x171120 | 1 (0291) | **rings under the fighters** (FUN_00170eb8, task vtable 0x4b2730; init FUN_00170ed0, update FUN_00170fd0): each frame element 2k := diagonal s1, translation (P1 root x, the record matrix's y, P1 root z) and element 2k + 1 the same for P2 (`fighter + 0x4420`), s = 1 while the fighter takes part (`+0x2340` and `+0x2334`), else 0; the model table +0x44 entries 2 / 3 (version above 9004) get s as well. 0291 draws 11 per fighter through `(0xc, 0x1800, k)` nodes: untextured blended rings of radius 1 (PRIM 0x4c, white, vertex alpha 0.1 -> 0) [C code]; ported (`StageAnim._run_marks`). They and the clear sheet under them write the frame's alpha the floor reads, 4.1 "Layers that read the frame" |
| 16 | 0x28aec8 | 7 (0522, 0592, 0688) | **switched clip players** (FUN_0028acc8 = the type 0 player FUN_0016c160 with task vtable 0x4b52f0; init FUN_0028acf8 links it into DAT_00468370 with id = byte 5; update FUN_0028ada8 runs the player FUN_0016c2a0 only while `+0x28 == 1`). The motion-script VM (FUN_00174e18) switches them in context 2 only: command 0x1395 -> FUN_0028add8(id) on, 0x1396 -> FUN_0028ae20(id) off; FUN_0028ae68(frame, id) seeks (no caller found). No fighter package uses the commands, so in a bout they keep their file pose; byte 5 doubles as the player variant once on. Drawn by `(0xc, array, k)` nodes (0522: 5 x 3 elements, clips of 901 frames; 0592: 3001; 0688: 301) [C code]; ported (`StageAnim.switch_players` / `seek_players`); not called in a bout: no KH11 script of the 54 fighter packages issues 0x1395 / 0x1396 (`data/mscript_usage.csv`), so only the event scenes' scripts could switch them |
| 10 | 0x16a838 | 9 (0040, 0236) | **mice** (wandering animals; below; ported) |
| 11 | 0x160b50 | 0 | swinging chains on a moving stage (task vtable 0x4b1a40, update FUN_00160d98: the root on the instance motion's frame, each bone turned by the damped swing) [C code]; no stage has a record, not ported |
| 12 | 0x1610e0 | 30 (0176, 0183, 0190) | **bats** (fly-bys in front of the camera; below; ported) |
| 8 | 0x170e18 | 90 (27) | **breakable** (FUN_00170570, manager task DAT_003dd410, FUN_00170628): pieces of `level` 0..2 join group `byte 5` of the manager and get weight 0; on a hit near them (FUN_00170e38 events from the combat code, FUN_00170b48 / FUN_00170760) they become **debris** tasks (FUN_0016f648 / 0016fd48 / 001700e8: weight 1, the bones fly and turn by Euler angles, `+0x50` / `+0x54` time and speed) that write the array's buffers. Pieces of level >= 3 get weight `+8` at load and `+0xc` when a hit lands within radius `+0x54` of their position `+0x40`. FUN_00170bd0 resets every group (round start) Debris [C code]: a hit event (FUN_00170e38: from the motion-script command executor FUN_00174e18 and from FUN_002806c0 with power 1) of power p at point P on group g breaks the next piece (round robin) of each level 0..2 of the group and replaces its running task: level 0 (FUN_0016f648 / FUN_0016fb48) and 1 (FUN_0016fd48 / FUN_0016fda0) bones start at their bone offset (turned toward the eye when point 1 y >= 1) + P with speed `normalize(offset - pos + (point 0 - pos, or up)) x +0x54 p (0.8 + 0.4 r)`, a random spin axis at `+0x54 p 0.002 (0.9 + 0.2 r)` turns a frame, `y -= b t^2 / 2`, alpha falls by `dt / (+0x50 p)` after a delay `point 1 x p` (weight alpha^2 at level 0, alpha at level 1); level 1 bounces up to twice on the floor `a p` (speed halved, the spin's angle x 0.8) and is scaled by p; the turn after a bounce takes the old turn's own xyz x sin(half the old angle) for its axis, where the unit axis would be xyz / sin: a piece all but stops turning at its first bounce, and its quaternion, no longer of length 1, shrinks from then on into the rows FUN_00101dd0 does not normalise [C code; C capture, below; corrected 2026-12-26: "spin x 0.8"]; level 2 (FUN_001700e8 / FUN_00170208) puts its element -1 at P, turned at random about y and scaled by p, keeps it while within 15 m and in view (120 frames otherwise) and fades it over a second. Ported: `StageAnim.break_group` / `reset_breakables` (no combat calls them yet; the viewer's `--break=G` hits group G in front of the fighter; `viewer_0008_stage0428_debris_0_3s_1s.png`) The life `+0x50` and the delay `point 1 x` of the levels 0 and 1 also take the stage's factor FUN_0016f5c0: 0.6 on stage id 9, 0.8 / 0.75 on 0xa (layout 0 / another), 0.75 on 0x11, 0x12 and 0x19, else 1 [C code, 2026-12-26; ported: `StageAnim.debris_life`].  Against the game [C capture, 2026-12-26: `test_stage_anim.gd` with `SC3_DEBRIS_CAPTURE`, `tools/sprite_capture.py commands --kinds debris_air,debris_floor,debris_mark --stage N` with command 6022 forced]: on stage id 9 (`debris_s09.json`) one flight of level-0 and one of level-1 pieces equal the port's: the rate and the first delays with the factor 0.6, 84 steps, and the 10 bounces of the level-1 pieces.  The factors of 0xa, 0x11, 0x12 and 0x19 were not captured and stay [C code] |

**Breakable walls** (types 1..4; manager task FUN_0016eb98 / FUN_0016ec08, vtable 0x4b25b0, update FUN_0016f0d8) [C code, 2026-10-18]:
the constructors register the records in load order: types 1 / 2 with u16 +6 == 0 join a list (+0x58, at most 64; FUN_0016eea0
copies the array's base buffer as the rest pose into the record's buffer +0x64), with u16 +6 != 0 group table 1 (+0x64), type 4
group table 0 (+0x60) (FUN_0016ef48: 16 entries {id = byte 5, members <= 4 {record, task}, round-robin index}), type 3 the clip list
(+0x70, at most 64; u16 +6 bit 0 also the near list +0x78). Every frame the manager reads the stage-event queue (0x523090,
FUN_0016c120): first kind 1, **crack** {group, power} (FUN_0016f3f0: the stage push's wall hit on a polygon of break state 1, the
event-script command 0xfc2, the link message FUN_00284a68), then kind 2, **break** {point, power, group} (FUN_0016f460: break state 2,
FUN_00284b50), then kind 0, **near** {point, value} (FUN_0016f4a0: no caller in A10 or B03); the power is unused.
* Crack (FUN_0016e288): every list record of the group: type 1 takes weight `+0xc` (B: 0 hides the intact wall, 1 shows the broken
  look), an idle type 2 flies apart (FUN_0016cea0 without a point); a record of another group flies apart when `(int) point(3i + 1).x`
  is the group, moved first (FUN_0016d280, below).
* Break (FUN_0016e668 + FUN_0016e8e0): in each table the entry whose id is the group replaces the task of its next member (round
  robin): table 0 puts a mark (FUN_0016dba8: weight 1, the current buffer's element -1 translation := (point x, record +0x44, point
  z); no update, it stays until replaced), table 1 flies apart from the point (FUN_0016cea0); every idle clip record of the group
  starts its clip (FUN_0016d830).
* Near (FUN_0016ea00): idle near-list records whose position (+0x40, or point 0) is within `+8` of the point in x / z start their clip.
* Flying apart (FUN_0016cea0, update FUN_0016d620, end FUN_0016d7d8): weight 1; the rest pose is copied into the array's other
  buffer, which becomes current; O = the record position +0x40, U = point 0 - O (or (0, 0, 1) without points), with a point P the
  pieces start shifted by P - O. Per piece (`random` = the float generator FUN_00154d68): a spin axis `normalize(r - 0.5, r - 0.5,
  r - 0.5)`, a spin `0.1 / A (1 + 0.1 r)` turns a frame (A = `+8`, 1 when |A| < 1e-5; negated when the next MT word is above
  0x80000000) and a speed `normalize(start - O + U) x +0x54 (0.8 + 0.4 r)`. Each frame flips the buffers and writes piece j :=
  previous matrix x spin, at `v t + start - (0, B t^2 / 2, 0)` (B = `+0xc`), then weight := alpha, alpha -= 1 / (60 x +0x50),
  t += dt; at alpha 0 the end hides the record and frees its slot. FUN_0016d280 (k = 3i + 3) first moves every rest piece by
  `piece x M` (M = Euler point(3i + 2).second vector, translation point(3i + 2).first - O) and takes O = point(3i + 2).first, U =
  point(k) - O. (0202's pieces carry 3 such groups.)
* Clip (FUN_0016d830 / 0016d8d8, update FUN_0016d938, end FUN_0016db60): the record's first clip (+0x68 list, bones +0x60 through
  FUN_001c2b68) from frame `+0x50` at `+0x50` frames a frame; each frame flips the buffers, at the last frame loops (u16 +6 bit 2) or
  ends without sampling, else samples into the current buffer (FUN_001c2c58); the end frees the slot when bit 1 is set (it can play
  again), else the record stays used until the reset. A record without clips ends at once and stays used. On stage 7 (DAT_00419c8c)
  the start FUN_0016d8d8 arms +0x74 with +0x70 = 48 x DAT_0039956c; after each sample the task adds DAT_0039956c to +0x2c and, once
  +0x70 <= +0x2c (the 49th frame: the float32 sum of 48 steps stays below the product), plays 0xca (FUN_0027c460) at point 0 (byte
  4 != 0) or at element 0 of the current buffer, once [C code + disassembly]. Ported (`StageWalls._run_clip`).
* Reset (FUN_0016de88; group -1 at the round start from FUN_001be8f0 -> FUN_0016f538, after ending every task of the manager,
  FUN_00129118): list records of the group (or whose point 3i + 1 names it) go back: type 1 to weight A, the others to their rest
  pose (FUN_0016dca8: base := rest, current := base) and weight 0; clip records rebuild their pose from the bone table (FUN_0016dcf0:
  element -1 := the record matrix +0x10, bone k := Euler b x Euler a with its translation under its parent, 0xff = element -1;
  current := base); the tables' members (group -1: every entry; else the entry whose **index** is the group) hide and their round
  robin restarts. In replay recording (DAT_00419d48 == 1) the manager stamps each group with its frame counter, and FUN_001b2378
  resets the groups broken after the replay's start (FUN_0016e1a8).
Ported: `remake/engine/stage_walls.gd` (`StageWalls`, run by StageAnim after the debris; the round start's reset from the stage
set-up, `RoundFlow.on_stage_setup` in the viewer; the export `extras.sc3_stage_anim.walls`,
`a4_parse.gimmick_walls`), fed by the stage push (`06` 8.0.2) in the viewer, `--wall=G` / `--wall-break=G`
(`docs/samples/remake/viewer_0008_stage0130_wall_crack_0_0.1_0.25_0.6s.png`: 0130's fence group 1 cracked); the random draws use
StageAnim's generator; the clip task's sound 0xca on stage 7 plays (`StageWalls` queues it in `anim.sounds`); not ported: the replay
stamps (FUN_0016e1a8).

**Projectile launchers** (type 6; FUN_0015fc38 -> one `factrl` task per byte 5 group (DAT_003dcdf8) with a `traj` timer task;
FUN_0015fde0, FUN_001600c0, FUN_00160200, FUN_0015fff0, projectiles FUN_001603b8 / update FUN_00160498, path FUN_00155a38 / FUN_001561b0)
[C code]: a record of 1 bone is one slot that uses its array elements -1 (projectile) and 0 (flame) and its weight word (0 at load);
a record of 2n bones gives n slots, pairs (projectile, flame) of elements 2k / 2k + 1, weight word 1 (at most 25 slots a group);
FUN_0015fde0 zeroes both matrices of every pair in both buffers (FUN_0012f820), so an idle slot's skinned arrow collapses to a point
until it is launched: the file holds the arrows' authoring pose there (0102: a row of arrows with their flames by the fighters'
start), the game shows zeros (`stage_0102.json`, every frame before a launch) and no arrow on the deck near the fighters
(PCSX2x6 frames of a forced 0102 bout, 2026-10-30) [C code + capture].
Records with points (`+0x5c`, byte 4 of them) give launch points every 3 points `{start, mid, target}` (at most 20 a group), each with
a timer: every `(s_k.y + s_k+1.y (r - 0.5)) x 360` s (first after a random part of it) the first free slot of the group starts a
projectile. Its path (FUN_00155a38): start = point k (`x M^-1` of the instance motion unless the slot record's s16 +6 is set),
mid = k + 1, target = k + 2, plus a random offset `(jx, jy, 0)` (and `f x` that at mid, f = the mid's share of start->target) in
the frame Euler(target's second vector, turns), j = `(r - 0.5) x 360 s_k+1.z`; a natural spline through the three (curves 0,
(c1 - c0) / 4, 0; FUN_001033d8) evaluated like the movers' (FUN_001036a8), two segments of `|target - start| / 2 / speed` s each
(speed `360 (s_k.x + s_k+1.x (r - 0.5))`, 20 m/s on 0102). The matrix faces the motion with y up (FUN_00155988) times the slot's
bone orientation `Euler(+0x20..) then Euler(+0x00..)` (FUN_00101638 twice), `x M^-1` when s16 +6 != 0; the flame is the next bone's
matrix (with its translation) on top. At the target it sticks: for s16 +6 != 2 it stays until, out of view (view z of its direction < 0.5), a timer of `360 s_k.z + 0.3 r` s runs out; then 4 frames gone. A slot out of
view writes zero matrices; a single record fades its weight word in between 2.5 and 3 m of view depth instead. Sounds 0xca (passing
within 6 m) and 0xcc (impact) through FUN_0027c460: single records only, at the arrow's position; 0xca once a flight while
it flies within 6 m of the eye (+0x64 bit 0, cleared at the launch), 0xcc on the frame a record with s16 +6 != 2 sticks (bit 1)
[C code]; ported (`StageAnim._run_projectile`). The stuck matrix is the flight
matrix saved at landing (`+0x70`, taken after the bone orientation was applied: `FUN_00101098(m, m, +0xb0)` at 0x1606cc) times the
bone orientation once more (the same call at 0x1608a8) [C code + disassembly]: on 0102 (arrow mesh along +x, fletching at -0.73..-0.4,
head at +0.28; orientation -1/4 turn about y) the arrow turns half a turn about its y and lies horizontal across its flight line at
the target (y 0.24 on the deck for group 14), not along it. The flame (mesh along -z, 0.95 m) is then `Rx(1/4) x 0.6` (FUN_00101178:
`y -> (0, c, s)`, `z -> (0, -s, c)`) at the arrow's origin: it stands upright, 0.57 m [C code + capture]. The capture
`work/captures/stage_0102.json` (forced bout, 1732 frames) shows it in the game: group 14's arrow (array 0x11c60, skinned node 60:
shaft along bone +x from -0.73 to 0.28) flies with its x row along the flight line (0.65, -0.39, -0.65) and, once stuck, keeps it
horizontal across that line (0.65, 0.01, 0.65) at y 0.25, while the flame stands upright at 0.6 scale; the matrices are non-zero
there, so the game draws the arrows lying flat on the deck [C capture]. The single records (group 0, identity orientation) stick
along their flight line in the hull at z -7.93 [C capture]. So the flat arrows of the viewer are the game's own look (its code
applies the orientation twice), not a port error. The node-stream replay of that capture (`SC3_STAGE_CAPTURE` +
`SC3_STAGE_GLB=res://assets/stage_0102.glb`, 3.2) matches: 5 of 175406 node results off (node 117's occluder-switch weight in
pairs of two updates, whose middle camera is not captured), positions within 2e-5 m.
Port: `StageAnim._run_launchers` (`viewer_0008_stage0102_fire_arrows_3s_5s_7s_9s.png`, arrows in the sky and lying on the deck).

**Cannon splashes** (gimmick type 5 + effect type 15 on 0102; controller task (vtable 0x4b23d0) FUN_00168220 init / FUN_00168350
update / FUN_001682a8 post, shot 0x4b22b0 FUN_00167dd8 / FUN_00167ff0, pieces 0x4b23a0 FUN_00166010, 0x4b2370 FUN_00166970 /
FUN_00166af8 / FUN_00166b18, 0x4b2310 FUN_00167070 / FUN_00167200 / FUN_001674c8 with the curves FUN_001672b0) [C code]: the first
type 5 record or effect 15 object creates the controller; the records join it by byte 5 (slot 0..3, weight word 0 at load), the
effect object hands its points (`npts / 3` shot triples). Idle, a frame counter runs down from `60 (a + (b - a) r)` (slot 0's
record +8 / +0xc: 6..12 frames on 0102, 0 at load); then, among the triples whose target (point 3 i + 2) lies farther than 20 m
from the eye, the two nearest the view direction are kept and one is picked at random. The shot flies the launchers' path
(FUN_00155de0 = FUN_00155a38 without the instance motion: speed 50 m/s on 0102, about 12 s from the far ships; an effect sprite
of type 4 with trail tasks 0x4b22e0). At the target the controller puts an identity frame there (`x M^-1` every frame, FUN_001682a8),
draws a size `0.75 + 0.3 r`, a progress p that runs `1 / (156 + 1.6 (size - 1))` a frame (x 0.875 past 0.5), sound 0xce there (FUN_0027c460, played by the port), and starts
the pieces; at p = 1 it kills them and waits again (every weight has fallen to 0 by then). Pieces (the matrices go to `current`,
which then flips to the other buffer, so the draw shows the previous frame's):
* slot 0 (0x4b23a0, no bones; drawn by the `(0xc, 0x10e10, -1)` node): element -1 = `Ry(int(7p) x 0.33 + spin) x frame`, rows 0 and
  2 scaled by `7p x 0.33 x size`, spin += 0.00204 turn a frame; weight `2 sqrt(e(frac(2p)) cos(frac(7p) / 4 turn))`, e rising in the
  first 1/20 and falling after: seven expanding ripples.
* slots 1 and 2 (0x4b2370, water columns of 3 elements; delay 0.141 / 0.5, height size x 1 / 0.765, radius size x 1 / 0.7, end
  radius 1.33 / 1.5, weight x 1 / 0.654, opposite spins of 0.00204 turn a frame): t = the delayed progress, q = 2t to 0.5 then
  slower, a = sin(q / 2 turn); elements 2, 1, 0 = bone 0's orientation at heights `16 size sqrt(a)` / `10 size a^3` / 0 (second half:
  a, a^0.75), scaled (a, s r, s r) and so on along the column and across; weight `sqrt(a)` then `(1 + cos(q / 2 turn))^1.5`.
* slot 3 (0x4b2310, five rings; delay 0.0765): a root that turns 0.0016 turn a frame and tilts 2 degrees on two slow sines; rings 4..0
  rise to 24 / 11.5 / 5 / 0 / 2.4 m by t = 0.123 and sink (exponents 3, 1.5, 1), widening from 2.46 / 1.35 / 1.04 / 0.92 / 0 to
  6 / 4.5 / 2.97 / 1.96 / 0; the weight follows ring 4 (`f^0.765` rising, `f^4.32` falling).
Effect tasks [C code]: the shot (FUN_00167dd8 / FUN_00167ff0, task flags 0x303 = draw type 3, the effect object's texture 1 (16 x 16),
colour DAT_00393b50 = (1, 1, 1, 1) set at boot, half size 0.25, ALPHA 0x44 in flight) follows the path, each frame's place x `M^-1`
(FUN_00167d58); at the impact it turns additive (0x48), stays there and drifts by `v = end - last drawn place` damped x (0.33, 0.5, 0.33) a frame and halves its alpha every frame. Its trail is a chain of
4 tasks (0x4b22e0, FUN_00167a30 / post FUN_00167c50; each starts the next while its depth - the shot's < 4): a link is drawn, on the drawn places, at
`lerp(where its parent was last frame, where it is, 0.75)` with the parent's colour x 0.6 and blend; after the impact the links die from
the tail, then the shot. The spray (0x4b2340, FUN_00166228 / FUN_00166640 / FUN_001668a8; flags 0x305 = draw type 5, texture 0
(32 x 32), additive) starts with a column (the first frame its delayed progress is above 0): `u16 +6` of the column record particles (32
when 0; 0102: 45 and 15) on a ring of radius 2 x radius around the splash point, each with speed `(dir x 2r (k r' + 0.875), |24 h g|) x dt`
(g = 0.25 + 0.2975 (1 + sin), k = 0.845 - g), turn, flips, spin +-1/512, grey `0.8 + k r`, half size `1.05 + 1.35 k r`; every frame the
speed's x / z x 0.98 and y - 0.2333 dt, the scale grows to 1 in 6 frames, alpha = scale x `((1 + cos(p / 2 turn)) / 2)^0.7` (p = the
column's delayed progress), below 0.75 of it green x 0.97 and blue x 0.93, and once below its start height the alpha fades by 0.05 a
frame. Port: `StageAnim._run_waves` (events) and `StageFx.splash_step` (`viewer_0008_stage0102_cannon_splash_12_4s_12_8s.png`,
`viewer_0008_stage0102_cannon_splash_spray_13_2s.png`).

**Mice** (type 10; FUN_0016a838 -> FUN_00168ce0 (the clip player's FUN_0016c160, task vtable 0x4b2400), init FUN_00168d60, update
FUN_00169918 with FUN_001692a8 (target), FUN_001690f0 (fighter to follow), FUN_001695d0 (pose), FUN_00101938 (matrix blend))
[C code + disassembly]: 4 on 0040 (circle of radius 7 m around the origin: the record has no points), 5 on 0236 (each its own circle:
point 0 = centre, point 1 x = radius 3.5). The animals form a list (newest first, +0x13c = load index); speed and turn speed come
from the record (+8 / +0xc) or, when 0, from the tables 0x3dd350 / 0x3dd368 by index mod 5 (0.04 / 0.031 / 0.055 / 0.027 /
0.036 m and 0.025 / 0.036 / 0.017 / 0.047 / 0.008 turn a frame); start at a random point within 0.95 of the radius with a random
heading. Every other frame (frame counter parity = index parity) an animal decides: wander target (state 0: follow a chosen
fighter until `1 - sum speed / 64` runs out; at 1 % a frame pick one (FUN_001690f0: fighter id 5, Voldo, first at even odds);
at `0.00278 / turn` a frame a point 4..20 m ahead of the camera within +-1/18 turn, kept when inside the circle (5 tries), else a
point in the circle; otherwise a +-0.25 m jitter every 8 frames); another animal ahead (cos > 0.78) within `40 x speed`: look at it
(state 3, trot script at 67 %); nearer than 0.24 m ahead: both are pushed apart (`(0.48 - d) x (-2 - r) x 0.05` along the heading,
-1.125 x that on the other; speed x 0.33 / 0.5) with a dust puff; a fighter (body point +0x4450) within 3 m (4 m at 1/8) sets the
speed to 0.06 and, ahead (cos > 0.75), is looked at; within 2 m the feet (slots 15, 19: bone origin, 0.33 m) and weapons (slots 21,
22: point (0.5, 0, 0) of the bone, 0.5 m) scare it: pushed, a target 4 m beyond, state 4 (run script, heading + 1/3 turn off the
target, turn `3 turn + 1/36`), a puff and sound. Outside its circle it heads back to a random point within half the radius
(state 1, then 2 when it faces it). Each frame it turns toward the target (clamped per state), moves `speed (0.4 + 0.6 sin(g))`
along the heading (g a gait phase advanced by `speed x 25/17 (0.5 + r)`), and poses: a script of (pose, frames) byte pairs
(0x3dd318 idle `4 4 5 5 ff`, 0x3dd320 walk `4 13 5 5 4 4 5 5 fd`, 0x3dd330 trot `1 11 2 20 1 16 2 10 1 10 ff`, 0x3dd340 run
`1 11 2 6 1 6 2 6 fd`; a byte >= 0x80 restarts at byte 1 with pose `byte 0 + (b - 255) x 2`, out of range -> 0) samples clip
frame `pose` under `Ry(heading + twist)` into one of two buffers at each key (the old pose again into the other while moving);
between keys the bones are FUN_00101938(t, new, old) (rows 0, 1 and the translation blended, row 2 = row 0 x row 1, row 1 rebuilt,
normalised: the segment runs from the new pose to the old one) plus the position, written into the array's buffers in turn. No
view test runs (+0x32 is not set): the weight word stays 1. Port: `StageAnim._run_animal`, the viewer passes its fighter (id
unknown, so never Voldo) as `StageAnim.fighters` (`viewer_0008_stage0040_mice_3s_3_1s_3_2s.png`). With the dust of a bump and the
puff of a scare the animal sounds +0x154 at its position (FUN_0027c460; 0xd0 on stage 0xd, else 0xca, set by the init
FUN_00169e70) [C code]. The smokes are the fighters' floor smoke (FUN_0029f158 [B03 FUN_0029eba0], the class of the surface under the
animal, FUN_001bf720 [B03 FUN_001bf6f8]) at the animal's position with its last step (+0xa0 = heading x the frame's move) as the
velocity, at most one a frame (the first wins, the sound comes with it): the bump's dust FUN_0029ee28 [B03 FUN_0029e870] (size 0.1,
life 60, white), a scare's puff (size 0.07 for the feet, 0.09 for the weapons, life 90, colour (1, 0.75, 0.75, 0.6) in DAT_00522a70)
and, when neither came, turning back at the circle's edge (size 0.08, life 60, colour (1, 1, 1, 0.6) in DAT_00522a80, no sound);
the third argument 1.0 is the sprite's +0x38 [C code; L: unused by the billboard]. The scare's puff is no feather effect (`FeatherM`,
type 64, is a stage effect object of its own). Port: `StageAnim.smokes`, the viewer's `_stage_smokes`.

**Breath** (effect type 24, 0054 / 0061; constructor FUN_0015c8b0, task vtable 0x4b1ef0: init FUN_0015c9b8 / FUN_0015caf8, update
FUN_0015d288, draw alpha FUN_0015d500, end FUN_0015d658) [C code, 2026-10-18; L for the depth fade and the sprite size]: the record's
matrix holds the parameters: translation = (speed, damping a frame, rise), the rotation's Euler angles (FUN_00101e48) x 360 = (wind
gain, wind damping, growth a second), the axis lengths (FUN_00102488) = (fade in, fade out, life, seconds); a = the spin, b = the
alpha (0054: 1.7, 0.9, 0.08 / 0.70, 0.80, 0.17 / 0.03, 0.5, 0.8 / 0.25, 0.3). FUN_0015c928(time, side) sets fighter `side`'s breath
time (`+0xc8 + 0xc side`) unless it is out (+0x2334 = 0) or in state +0x2320 0xf / 0x14 / 0x11 / 0x26 / 0x27 (5 with sub-state 1);
its callers: the motion-script **command 49** (sc3_cmd_exec: 0.4 s in a fighter script, its argument x dt in an event script - not
a pad rumble) and the voice player FUN_0027bc90 when a voice starts (0.4 s). While the time runs (FUN_0015d168) a puff leaves every
(0.8 .. 1.2) x 0.03 s (FUN_0015cd40; at most 20 a fighter, 40 in a ring): its life is (0.9 .. 1.1) x the life, its spin `r x a`
either way, its sprite flipped at random (`+0x4d = r & 3`), its size 0.02; from the mouth (the mean of matrix slots 75 / 67 / 81
(hoho_l, hoho_r, ago), the puff 0.03 m out from slot 78 (kuchi_up) away from it, velocity `dir x speed x dt`) or, for the
fighter states of DAT_003dcd00 (0xe: two points on slot 82; 8 with sub-state 1: three on slots 108 / 116), from those points.
Each frame (FUN_0015d288) a puff turns, its wind velocity := `wind velocity x wind damping + the fighter's wind (WindRoot k = 1 / 2)
x wind gain x dt`, its velocity := `velocity x damping + wind velocity`, `+ rise x dt` upward, it moves, ages, grows by `growth x dt`
and its alpha ramps over the fade in / out up to b; FUN_0015d500 multiplies it by 0.5 (states 5 / 0x12 / 8 / 0x25 with sub-state 0)
or 0.3 (state 0xe) and by `FUN_00155948(sprite +0x1c, 0.5, 1)` (a 0..1 ramp; +0x1c is taken as the view depth [L]). The sprites
are draw type 4 with ALPHA 0x44 (mix). Ported: `remake/engine/stage_breath.gd` (`StageBreath`, from StageFx; the viewer feeds
command 49 and the fighter's face slots, `--breath=T`; `docs/samples/remake/viewer_0008_stage0054_breath_on_off.png`) and the
voice path (a table line's key-on, `BoutViewer._breathe`, `05` 5.4; corrected 2026-12-12: earlier "not ported, the viewer plays
no voices").

**Grass** (effect type 65, 0522; FUN_002f6f30: the manager `GrassM` DAT_00540f78 (FUN_002f7090, vtable 0x4bc898: count +0x52 = 50,
texture +0x51 = 0, on +0x50) and one `Grass` task per record (FUN_002f70d8, init FUN_002f7138, update FUN_002f7698, vtable 0x4bc868))
[C code, 2026-10-18]: 50 blades, each a curled leaf of 8 vertices drawn as a strip (the shape at task +0xe0: corners +-1/16 m, the
middle row 0.01 / 0.03 up; one of the 2 x 2 cells of the UV table 0x43a620 at random), ALPHA 0x44 (mix). At start a blade lies in
x, z +-2, y 0..10 m, its velocity `(r, -r, r) / 60` a frame, its Euler angles r turns, its spin `0.02 r - 0.01` turns a frame per axis
(per-blade state in the spare vertex slots +0x30 / +0x70 / +0xb0 / +0xf0). Each frame it moves and turns; every 4th frame (frame
counter + 2 x the blade) a blade whose camera depth is over 30 m (+0xf4), that is outside the view cone (`320 / focal` x 1, x 0.75
vertically, x 1.244 in wide screen) by 0.1 m, or whose vertex 1 is under 0.5 m and at or below the floor (FUN_001c28d8) is **gone** (its eight
kick flags +0x0c set to 1: not drawn, not moved) unless its number is under the task's count +0xf0.  The init sets that count to 0 at its end
(FUN_002f8060 would give it the manager's 50, but only in the frame DAT_00399590 the manager's +0x54 names, which nothing writes), so **a bout
without a Twister shows only the leaves that lie in the first frames' view, each until it leaves it** [C code + capture, corrected
2026-12-22: "drift around the camera all the time"; `commands_twister1.json`: 45 of the 50 gone after four frames, all after 160].  An
active Twister sets the count to 50 for good: every gone blade comes back at once, and one that leaves is put back.  A new place is
`(DAT_00399598 + 2 x blade) % 5`: the top, right, bottom or left edge at depth `r1 x 30` (offsets (r2 - 0.5) x 30 / r2 x -15;
r1, r2 two phases that start at random each frame and step by 1/50 a blade), else the far plane; its alpha ramps over the nearest
and farthest 3 m, and is 0 in the frame that puts it back [corrected 2026-12-22: the port took the new place's]. The `Twister` (DAT_00540f70, FUN_002f1da0) is the object of the motion commands 5007 and 5009 (only in event scripts:
5007 puts it at a half-float point (FUN_002f1db0; a new one has the active byte +0x60 = 1 and the radius factor +0x64 = 1), 5009 sets
+0x60 (first argument 0) or +0x64 (1, half) by FUN_002f1e90 [corrected 2026-12-22: 5007 was read for both]). While it is active the count is 50 and the strength +0xf8 at 90 (else it falls
by one a frame; the command draws a whirl of arcs too, `motion-commands.md` 5 "The effect commands 5000 .. 6015"); whenever it exists each blade, after its move, goes toward the centre +0x50 on a spiral: the horizontal offset d
plus `cross(d, +Y)` normalised x 2 r (r = the blade's height x +0x64), normalised, times `r x 0.25 x strength / 90 / (|d| + 1)`, and
within r it rises by `0.05 x strength / 90 / (|d| + 1)` a frame (FUN_002f7698) [C code]. Ported:
`remake/engine/stage_grass.gd` (`StageGrass`, from StageFx; `--grass=off`, `--twister` puts one at the fighter, `CommandFx.twister` holds what the commands 5007 / 5009 set; `docs/samples/remake/viewer_0008_stage0522_grass_on_off.png`, from before the count was read: such grass needs a Twister).

**Falling water** (effect type 14 `SplashMng`: 0088, 0202, 0536; FUN_00291080 -> FUN_002910e0, vtable 0x4b54e0) [C code,
2026-10-18; the colour scale C 2026-10-19: the streaks' task is draw type 9 (flags 0x309), whose float vertex colours x 128 are
the GS's 1.0 ("Water splash" below); the splash sprite (type 3, flags 0x303) has the float colour DAT_00393b50 = (1, 1, 1, 1),
read live, through the same scale L]: every point pair (A, B) (`byte 2 / 2` pairs, consecutive point pointers) is a
`SplashFc` faucet (FUN_00291438, update FUN_00291500, vtable 0x4b5438); the points' second vectors x 360 hold A2 = (interval s,
speed m/s, length) and B2 = (spread x, ring size x 100, spread z) (0088: 0.1, 17, 1 / 2, 10, 2); record a (+8) = the manager's cap
(+0x7c), b (+0xc) = a faucet's (+0xb0). A faucet's timer falls by 1/60 a frame; at 0 (repeating while it stays <= 0, + interval
each time) a faucet below its cap counts one more and draws (FUN_00154f98) the offsets dx = +-spread x, dz = +-spread z: B + (dx, 0,
dz), A + (dx + r/2 - 1/4, 0, dz + r/2 - 1/4); the manager below its cap (FUN_00291368) counts one more and starts a streak in the
`RainEffect` task (FUN_00291688 / FUN_002917e0, update FUN_00291ae8, vtable 0x4b5470; a pool of a quads, texture 1): position A,
target B, streak `normalize(A - B) x 1.5 x length`, velocity `normalize(A - B) x speed / 60` subtracted each frame. Each frame its
tail (clamped to B when below B's height) and head (tail + streak) make a quad (FUN_00291e60, in the camera frame: the ends pushed
apart by 0.016, a segment shorter than 0.08 on screen stood up to 0.08 about its middle, the corners +-0.04 across it in the view
plane; tail colour (0.25, 0.25, 0.25, 0), head (0.5, 0.5, 0.5, 0.5), ALPHA 0x48), hidden while its middle is within 2 m of the camera;
when its position is at B's height a splash sprite starts at B (FUN_002913c0 -> FUN_00292510 in the `SplashEffect` task FUN_00292088 /
FUN_00292250, update FUN_002923d8, vtable 0x4b54a8; texture 0, a 4 x 2 sheet of 8 frames: frame index `int(f)`, f += 8 / 16 a frame,
16 frames; half size = the ring size, raised by half of it); the streak ends when its head is below B; when the sprite ends the
manager's and the faucet's counts drop (FUN_00291408). Ported: `remake/engine/stage_cascade.gd` (`StageCascade`, from StageFx;
`--cascade=off`; `docs/samples/remake/viewer_0008_stage0088_falling_water_on_off.png`: the streaks over 0088's waterfall).

**Water splash** (effect type 29 `SplashM`, 21 stages; constructor FUN_002ed8d8, vtable 0x4bc3b8) [C code, 2026-10-18; the
vertex colour scale C 2026-10-19]: sc3_stage_ground_query calls FUN_002ed958(fighter) when the root sinks below a water floor (once a side until
it leaves, `06` 8.0.2): a sound by the fighter's weight +0x234c +4 (< 50: 0xc6, < 75: 0xc7, < 100: 0xc8, else 0xc9), then
FUN_002edaf0 at the fighter's slot 2 (without a manager on stage 0x11 "Lava splash" below instead, on any other stage neither sound nor splash). The splash: 36 `wave`
tasks (FUN_002eebe8 (a, b, delay), init FUN_002eec20, update FUN_002eef60, vtable 0x4bc358) with (a, b) = (2 + 3i/9, 17 - 10i/9) for
i < 9, (0.25 + 5r, 7 + 5r) x 9, and (0.25 + 2i/18 (+0.25 when i % 4 = 3), 21 - 14i/18) for i < 18 after 17 frames; each a strip of
10 vertices (texture 0; outer odd vertices t = 0, alpha 1, inner even ones t = 1, alpha 0.25, s 0 / 1 and 0.3 / 0.7) under a random
turn about y: the outer ring starts a/8 out (x+, z+, x-, z-, x+) and every frame rises by vy (b/60, then -0.0109 a frame) and spreads
by a/60, the inner vertices sit at half of it plus a/16; while falling the outer alpha drops 0.02 a frame, once below the water
every vertex lies at y 0 and loses 0.025 a frame; it ends when the outer alpha is below 0. Two `drop` tasks (FUN_002ee270 (spread,
rise, delay, count) = (1.5, 1, 0, 70) and (0.5, 1.3, 17, 100); init FUN_002ee2a8, update FUN_002ee500, vtable 0x4bc388; texture 1)
each with a `Ripple` pool of half the count (FUN_002ed3e0, texture 2): after `delay` a ripple (size spread/2, 0.035 a frame, 90
frames, alpha 0.5) at the splash; each droplet waits `delay + 5r` frames, starts within +-0.1 m in x / z with size w = 0.005 + 0.035r,
velocity ((2r-1)/60 (0.5 + 0.5r) spread, (7 + 6.5r)/60 rise, ...), gravity (-9.8 - 3w)/1200 a frame^2 down to the speed g 60 w 8.5;
it is drawn `w + cos(camera pitch) |vy/2| 60 w` high and `1.125 w - height / 8` wide (FUN_00136030 / 0x100aa8), turned by the camera
roll, with a random alpha each frame; below the splash height while falling it ripples (2 x width, width a frame, 20 frames, alpha 1)
and ends; a group ends 90 frames on once no droplet is left (a landing holds its timer at 70). Ripples (FUN_002ed638 / FUN_002ed728)
are flat squares growing by their speed at each corner while their alpha falls to 0 over their life. All draws are ALPHA 0x48
(additive). **Colour scale [C]**: the sheets and ripples are task draw type 9 (flags 0x309 / 0x389, FUN_00113388), the droplets
type 5 (0x305, FUN_00110d30); both multiply the float vertex RGBA by `y` of the render context's vector +0x380 (DAT_00398a08,
read live through PINE: (617.68, 128.0, 1.1, 1.0267)) and clamp to 0 .. 255 (DAT_00392580), so 1.0 = 0x80 = the GS's 1.0
(texture x 1, alpha 1): the port's white vertices with the tasks' alphas are the game's. The event-script command that splashes at a bone set with a strength (sc3_cmd_exec -> FUN_002eda88 -> FUN_002ede28,
the same splash scaled) is not ported. Ported: `remake/engine/stage_splash.gd` (`StageSplash`, from StageFx; the viewer hands it the
stage push's "splash" event, `--splash`; `docs/samples/remake/viewer_0008_stage0074_water_splash_on_off_0.4s.png`).

**Lava splash** (stage 0x11 = 0310 alone) [C code, 2026-12-26; A10, B03 in brackets]: FUN_002ed958 [0x2ed3a0] without a water manager plays the
sound of the weight and makes the task FUN_002f3eb8 [0x2f3900] (vtable 0x4bc628 [0x4bc028], update FUN_002f3f18 [0x2f3960]) in the shared
effect group on that stage and does nothing on the others (0674, 0778 and 0792 have a water floor and no manager either). The task keeps the
height the fighter's slot 2 has then (+0x54) and gives each of the slots 2, 5, 8, 11, 14, 17, 20, in the update that finds it at or below that
height (done bytes +0x74 ..), two flames, (1, 0.5, 0.1, 1) ALPHA 0x48 and (0.5, 1, 1, 0.5) ALPHA 0x42 (subtracting: a dark copy), and one
smoke up to 0.75 m over the slot with a life of 100 .. 120 frames; it ends in the update after the last. Both are tasks of 5 sprites, one
more every 4 frames of their clock, in the effects' ordering table without a turn or a near fade (draw type 3).
* Flame FUN_002f3a00 [0x2f3448] (vtable 0x4bc658 [0x4bc058], init FUN_002f3a38, update FUN_002f3cc8): sheet 0x1a, 8 x 8 cells (UV table 0x43a520
  [B03]), a random row and its 8 cells of 2 frames each; half size 1 less 1/16 a frame, up 0.2 m a frame.
* Smoke FUN_002f3220 [0x2f2c68] (vtable 0x4bc688 [0x4bc088], init FUN_002f3268, update FUN_002f35c8): sheet 0x28, 4 x 2 cells (0x43b620 [B03]),
  ALPHA 0x44, a random cell and mirroring, the clock from -5 .. 0. A sprite starts within 0.5 m in x and z, sprite i 0.3 i lower, rises
  0.08 (1 - age / life)^3 + 0.01 and drifts 0.005 of its way out a frame, grows from 0.2 x 0.5 to 0.7 x 0.65 (half sizes), and goes from (1, 0.9, 0.8,
  0.5) to (0.3, 0.2, 0.1, 0.5) by k = 1.2 (1 - 0.05 i) age / life, its alpha x 1 - 5 (k - 1) once k is over 1; k is x 0.8 where (serial + i) % 3
  = 0, and its Z scale is 1 + 0.002 (serial % 10) + 0.01 i. The serial is the task manager's (+0x34); the port numbers the tasks of `CommandFx` alone,
  from 0 [port].
Ported: `remake/engine/fx_lava.gd` (`FxLava`; the viewer's `_splash`, `--splash`; `tests/test_fx_lava.gd`).  Against the game [C capture,
2026-12-26]: P2 fell into the lava in both attract bouts taken with the scenario `lava_fall` (`work/captures/lava_fall1.json`, `lava_fall2.json`;
`tools/sprite_capture.py commands --pads tools/pad_scenarios.json:lava_fall --kinds lava,lava_flame,lava_smoke`), not by its script, whose kick
leaves P1 in the ring (below), but in the play the AI goes on with after it: another take needs such a fall too. One splash, 14 flames and 7 smokes each. The height is slot 2's in the
frame that sinks, so its flames come in that same frame, the first; in the first capture 5 and 11 followed three frames later. Every step of every sprite (place, age,
start, end, colour, Z scale, cell, corners as drawn) equals the port's from the read before it, the smokes' starts, which libc `rand` draws, apart
(`tests/test_command_capture.gd`, `SC3_COMMAND_CAPTURE`). The records keep a stale turn (+0x3c), which draw type 3 does not read. The sound is
[C code] alone.
The kick of `lava_fall` [C capture, 2026-12-26; `lava_kick1.sc3cap` .. `lava_kick4.sc3cap`, `tools/motion_capture.py --world`]: P1, put on x 6.3, stands at 6.08 in the first
frame read (the floor ends at x 6.77; the port moves it from the same words to 6.07 in one step). P2's 6, 6K is motion 0xe7, takes 26.4 off P1 by fight frame 22 and gives it the
reaction 0x20e7, which moves it no further than x 6.13 .. 6.30 in three takes; in the fourth P1 was stepping (0x77) as the script began, and the kick gave 0x20e2 and 24.0, to x 6.38.
Free runs of the port on the captured pads (`SC3_FREE=0`, `FREE_FLOORS`) equal the game through the script in all four, `lava_kick1` to the round's end, P2's fall in the AI's play
included. The machine was busy and those takes lost 481, 830, 937 and 709 frames. Behind the script three of them part from the game, at frames 491, 545 and 833: **the lost frames were
the cause, not the port** [C capture, 2026-12-26; corrected: "open"]. A free run takes the pads and the falls' draws (0x2464 .. 0x2469) from the captured frames, and at 491 a press of P2
is in the gap, at 545 and 833 a fall drawn in it. Two takes on an idle machine with the generators' states (`--world --ai --exact`) hold no such gap in the fight and equal the
game to their ends, hits, places, motions and faces: `lava_kick5.sc3cap` on all 409 frames compared, `lava_kick6.sc3cap` on 1103 frames with all 15 hits. P2 fell into the lava in four of
the scenario's first six takes.

**Fireflies** (effect type 7, 0284 / 0291 / 0298) [C code]: 16 spawn points on a ring 14.4 m out (elevation 0..1/10 turn), classed
every frame by the eye's horizontal view direction (cos > 0.866: 0, > 0.766: 1, else 2 = no spawn), 4 attractors (radius 5.4..11.7 m,
height 1.5..8.7 m). A firefly reappears 2 m around a random allowed spawn point with a life of 6..12 s (+1 at class 1), a random
attractor and a counter; while the counter runs it eases its velocity toward the target velocity (x 0.03 a frame, speed 0.02 m a
frame), and when it runs out it picks a new one: group A (21 sprites) flies away from the fighters' midpoint (slightly turned) at 1.5 /
2 / 3 x the speed when a fighter's chest (root + 1.2 m) is within sqrt 6 / sqrt 3 / 1 m, else group A and group B (39) turn back from
the octagonal arena's walls (`-0.025 pos + the zone's push direction` within 0.5 m of a wall: corners through (+-19, +-12.5) /
(+-10, +-17.5), walls at |z| = 17.5 and |x| = 19), group B flies outward inside 8.5 m, the others wander (+-0.1 jitter) and group A
leans 8 % toward its attractor and, inside the fighters' box, 20 % into 3 x the wind. Brightness eases toward 0.25..1, alpha toward
the life envelope `min(left, max - left)` (zero below 1.05 m (group B: -1 m) or above 16.2 m), within 3.5 m of the eye it flees at 2 x
the speed and dims x 0.95; spent and faded out, it waits 0..6 s. Port: `StageFx.firefly_step` with the viewer's fighter and the other
side's start position for the absent P2 (`viewer_0008_stage0284_fireflies_20s.png`).

**Bats** (type 12; FUN_00161328 init, FUN_00161480 parameters, update FUN_00161688, range check FUN_001620b0) [C code]: at load the
first clip is baked into the record's runtime buffer (`+0x64`) at `K = (64 n + 240) / (16 n)` poses (n bones; 9 for the 3-bone bats
of 0176), pose k sampled at `k x frames / K` with an identity parent, bone j of pose k at element `1 + n k + j`. Parameters: speed
`+8 + +0xc r`, radius `p0.x`, heights `p0.y + p0.z r` and `p1.y + p1.z r`, wobble period `p2.x`, amplitude `p2.y`, roll speed
`p2.z` (defaults (8, 3.5, 1), (3, 0.5), (0.5, 0.25, 0.7) when the record has fewer points), roll smoothing 0.03. Idle (weight
word 0): from the camera's flat forward frame (x = up x f, y = f x x) two directions 1/12 turn either side are tried; along each,
distances [5, 15] m shrink (far end -1 m until inside the radius around the origin, then near end +1 m until inside, at least 2 m
left, else no flight this frame) and one is picked at random. The two points get the higher of the two random heights and a random
order (start, end); the flight frame is rows `d = (end - start) / 2`, `n = |side x d|` (side = `|d x (0, (hi - lo) / hi, 0)|`),
side, origin = the midpoint at the lower height, and the bat flies `P = (u, u^2, 0) x frame`, u = t / dur from -1 to 1,
`dur = |end - start| / 2 / speed`. Flying (weight word 1): heading = `P - P_prev` with y x 0.6, normalised, basis x = up x h,
y = h x x; offset `w (cos roll, sin roll, 0)` in that basis, w = amplitude x sin(phase / period); the roll speed eases toward
+-`p2.z` (sign flips every `1.5 + r` s). Each frame the array pointer swaps between its two buffers and bone j := baked pose
`int(anim / (frames / K))` x the bat matrix; anim += `+0x50` per frame, 0 at the clip's end. Past its end the bat flies on while
the camera looks at it (`forward . |bat - eye| > 0.8`, checked every 8 frames through the task's +0x26 counter), then goes idle.
Sounds [C code]: at the launch a bat takes the first free slot of each of the manager's two pools of 4 (FUN_00161270: +0x174 from
pool 1, +0x170 from pool 0, -1 when full) and gives them back when it goes idle (FUN_001612d8); with a pool-0 slot it cries 0xce
(FUN_0027c460) at its drawn position when `t - t_last > 0.75` s, 9 times in 10 (`r > 0.1`; t_last := t either way, t_last = the
start time at the launch); with a pool-1 slot it moves stage sound slot 3 (FUN_0027c898) to that position (the manager's update
FUN_00161208 parks slot 3 at (100, 100, 100) while no bat flies). Port: `StageAnim._run_bat` with the cry and the pools (the sound
slots belong to the stage's looped sounds) (`viewer_0008_stage0176_bats_4s_6s_8s.png`).

**Clip player** (type 0; FUN_0016c160, update FUN_0016c2a0 and its variants, sampler FUN_001c37b8 / FUN_001c39c8 through
FUN_001c2c58) [C code, C conventions on the data]: `+0x68` points at a clip list in the motion-pack framing of `animation.md` 1
(`u32 count, u32 stamp, u32 off[count]`, offsets from the list; FUN_001c3340) whose clips use the coding of `animation.md` 3 with the
channel table **0x4c2fb0** = `(3, 0x16)` pairs: slot `2k` **replaces** the translation (1e-3 m, 6.25e-5 m with flag 0x4000) and slot
`2k + 1` sets the rotation (axis-angle quaternion) of channel record `k` = bone slot `k`; absent channels stay 0 (cleared buffer;
a zero quaternion gives the identity). The bone table (`byte 2` entries of 0x40 bytes, FUN_001c2b68) gives the slot `+0x3e` and
the parent `+0x3d` of each bone with `+0x3f < 2`. Every frame the player flips `current` to the other buffer (`end` first),
wraps its frame at `frames - 1` (subtracting it, then stepping to the next clip), samples it (two stored frames blended: lerp,
shortest-path slerp; flags 4 / 8 / 0x10 scale time as for the fighters) and writes bone slot `k` := `(q_k | t_k) x parent`, parent
-1 = the buffer's element -1, and advances the frame by `+0x50 x 60 x dt` from `+0x54`. Byte 5 picks the update: 0 as above; 1
(FUN_0016c670, 0344) first sets element -1 := record matrix `+0x10 x M^-1` when the scene has an instance motion; 2 / 3
(FUN_0016c870 / 0016ca20: the eagles of 0000, 0014, 0021) set element -1 := `T x V` / `T x V x M^-1` (T = the record matrix
`+0x10`, copied to the task at load by FUN_0016c7f0; V = the target matrix of the first registered **kind-3 mover** whose id is
`u16 +6`, FUN_00162490; FUN_00101098(out, a, b) = `b x a`), variant 3 only while the scene has an instance motion; 4 (FUN_0016cbf0,
0778) plays once and ends its task. A weight A > 0 (0014 / 0021) sets the task flag `+0x32`, so the scheduler (sc3_task_run) calls the view test
FUN_0016c3f8 every frame: the weight word := 1 while the camera is within radius A of the translation of the buffer's element -1
or the sphere of that radius reaches into the camera's view cone (cos 0.82), else 0. The 82 records hold one clip each (22..1,361
frames, flags 0x30000), 1..10 bones; the file arrays hold the pose of one frame of their clip (frame 0 for most: 0270, 0522, 0564
within 1e-3 m; 0014 record 44 frame 63), which checks the decoder and the conventions (`tests` of `a4_parse.gimmick_players`).

**Kind-3 movers** [C code, C spline conventions on the data, C on captures of 0074, 0270, 0014, 0000 (3.2), L for what the 0074 / 0310 words weigh]: FUN_00117318 (stage load) calls
FUN_00162608 before the gimmick constructors: it registers every record of kind 3 in the table 0x55bad0 (0x30-byte entries, count
DAT_003dcfa8) and creates one task (priority -0x7d01: it runs before the instance motion, -0x7d00, and the gimmick tasks, 0) whose
update FUN_00162ae0 calls FUN_00162718 on every entry with `dt` = DAT_00399570 (1 per frame at 59.94 Hz, 1.1988 at 50 Hz). Record:

```
+0x00 u8 3, u8 id, u16 flags     +0x04 f32 speed     +0x08 u32 paths {u8 n, u32 path[n]}
+0x0c u32 target (4x4 matrix, then the spline position at +0x40)     +0x10 u32 start path
path: +0x00 u8 first segment, u8 segments, u8 entries, u8     +0x04 f32 speed     +0x08 u8, u8 script id
      +0x10 u32 points, +0x14 chords, +0x18 curves (vec4 arrays; w of a point = the rate of its segment, 1/60)
      +0x1c u32 words {u8 n, u32 float[n]}     +0x20 u32 next[entries] {s8 kind, u8 n, u32 path[n]}
```

FUN_00162358 starts an entry on a path (segment `first`, t = 0, loop count 0), zeroes the weight words of every path of the record
and runs one step with dt = 1. A step: the position of segment i at t is FUN_001036a8, `p_i + t (c_(i+1) - 2 b_i - b_(i+1) +
t (3 b_i + t (b_(i+1) - b_i)))`; it goes to row 3 of the target (all of it with w = 1 when `flags & 0xf` = 7, else axis by axis
for bits 0..2); with `flags & 0xf0` = 0x80 and a move of more than 1e-4 the rows 0..2 become `(up x d, d x (up x d), d)`
normalized, `d` = previous position - new one, up = +y (the object faces along its motion). Then `t += speed x path speed x
rate_i x dt x DAT_003dcfb0`; at t >= 1 the segment steps (t -= 1) and past the last one the first entry of kind 0 (pick by the loop count), 1 (random,
FUN_0036f8c0) or -1 (the first path) of `next` gives the next path; the old path's words become 0, the next path starts at its
first segment (the loop count steps when it is the start path), and every step sets the current path's words to 1. On all 327
segment joints of the 65 stages the chords are the point differences (within 8e-6) and the curves solve the natural-spline system
`b_i + 4 b_(i+1) + b_(i+2) = c_(i+2) - c_(i+1)` (within 2e-5): the paths are C1 cubic splines through the points.

Arithmetic [C]: every operation of a step is one VU0 macro or FPU instruction, and the EE rounds each toward zero. FUN_001036a8 is
a chain of `vsub` / `vmulx` / `vadd` helpers in the order `r = (b_(i+1) - b_i) t; r = (r + 3 b_i) t; r = r + c_(i+1) - 2 b_i -
b_(i+1); r = r t + p_i`; `d` is a `vsub`, the cross products FUN_00102e90 are `vopmula` / `vopmsub`, the length FUN_001030b0 is
`mula.s` / `madda.s` / `madd.s` + `sqrt.s`, the normalization FUN_00103000 multiplies by `rsqrt.s(1, x^2 + y^2 + z^2)`, and t
takes `mul.s` / `add.s`. Rounded to nearest instead, the positions differ from the game's by up to 4.6e-5 and the rows by up to
2e-4 (the cancellation in `d` on short steps); rounded toward zero, the t, positions and rows of all 11,893 steps of the four
captures below (and 4,104 more on 0021) are the game's bit for bit (`stage_anim.gd` `chop`). DAT_003dcfb0 stays 1.0 in the arcade: its only other writer, command 0xfba
(4026 `MOVER_SPEED`, percent), and 0xfb9 (4025 `RESTART_MOVER`, FUN_00162598: restart mover 0 on the path whose `+9` matches) are
issued by no KH11 package of a5 nor the one nested in a2/0037 (every command id there is a constant) [C]; only the a3 event scenes
call them (4025 4 times in 2 scenes, 4026 twice with 65 %, `motion-commands.md` 3 "scene") [C data; corrected 2026-11-21: earlier "by no
motion script"], and the arcade never plays a scene (`a3-scene-package.md` 3.3).

| stages | movers | read by |
|---|---:|---|
| 0000, 0014, 0021 | 3, 4, 4 | the clip players of variants 2 / 3 (eagles; mover 0 of 0014 / 0021 has no player) and node programs |
| 0028, 0270, 0508, 0522, 0564 | 1, 4, 3, 4, 8 | node programs (matrix operands of ops 0x41 / 0x42): objects on looping paths [L] |
| 0074, 0310 | 1 (16 paths), 1 (20 paths, a random fork) | node programs: the river banks pass the raft of 0074, the cave walls the stone disc on the lava of 0310 (in the remake), and the paths' weight words (119 of 130 / 70 of 72 are program operands) switch the stretches of scenery on and off [L] |

The targets are identity matrices in the files; nothing resets the movers at a round start.

So the state of a bout start is deterministic: breakable debris and the type 2 / 4 objects are hidden, and the weight words of
types 1 and 8 (level >= 3) hold `+8`. A capture confirms it on 0400: the array header 0x3900 (record 11, type 8, level 1) points its
weight at 0xbc8, which hides nodes 137..145 in the bout [C]; on 0428 the four arrays that flipped their buffers in the capture belong
to type 8 records (175, 177, 179, 208): debris of hits in the attract bout, not effect objects. 977 of the 7,198 transform-stream
nodes of the 65 stages load elements of kind-4 arrays; the draw-stream tuples `(0x10)` of 3.2 skin packets over them.

**Random numbers** [C code: the call sites of the six generators (`03` 4.1) over every A10 function, the remainders'
`divu`; 2026-11-28]: the stage objects draw from the game's shared generators, each function from its own mix and in its own
order, so a stage replays the game's only on the game's states and with every draw in place. By object (A10):

| Object | Functions | Draws |
|---|---|---|
| lightning (types 2 / 23) | FUN_00156330 .. FUN_001594c0 | TT800 throughout; the record's init FUN_00157740 two (the rest +0x90 = `int(20 s x (r 0.8 + 0.4))`, the counter +0x8c = `int(rest x r)`), the strike's end in FUN_00158328 a new rest; the target FUN_00157b58 and the spark counts FUN_001580a0 take the word's unsigned remainder |
| falling rocks, breath, leaf vortex, launchers / arrows, fireflies | FUN_0015be68 / 15c008 / 15c408; FUN_0015cd40 / 15d168; FUN_0015d988 / 15e248; FUN_001600c0 / 1602e0 / 160498 / 155a38 / 155de0; FUN_002891a0 .. 28a5d8 | TT800; a breath puff draws five (life, spin, the spin's sign, a sign at +4 that nothing reads, the flip), the next interval one more; the vortex centre FUN_0015dca8 calls FUN_0015d988 on its retarget (every 5 s) and once more every frame into a local it drops |
| bats | FUN_00161688 | TT800; the cry's test a libc float |
| cherry blossoms | FUN_00163260 (petal), FUN_00163fd0 (spawn), FUN_00163478 / FUN_001647f8 | a petal: angles MT, Park-Miller, TT800; rates TT800, Park-Miller, MT; the fall MRG; k TT800. The load's places Park-Miller, two each; the spawn TT800, one a try and two for the place; the spawner's arming and a lying petal's clock MT |
| cannon splashes | FUN_00168350, FUN_00166970, FUN_00167070, FUN_00166228 | taus88 for the target and its jitter (two draws the shot FUN_00167ff0 overwrites where it lands), MRG for the timer, the flip, the size and the pieces' angles, libc for the rings' sign; the spray FUN_00166228 ten a particle (MT, Park-Miller, an MT word, Park-Miller, libc, MT, Park-Miller twice: the velocity's w, unread, libc, MT) |
| mice / animals | FUN_00168d60, FUN_001690f0, FUN_001692a8, FUN_00169918 | Park-Miller and taus88, the pick of a fighter MRG, two libc |
| breakable walls | FUN_0016cea0 / FUN_0016d280, debris FUN_0016f648 / FUN_001700e8 | MT; a flying bone: axis x, y, z, spin, the spin's sign (an MT word above 0x80000000), speed |
| meteor's sound path | FUN_0016b710 | seven libc floats a segment |
| kind-3 movers' branches | FUN_00162718 | libc `rand` |
| stage animation, its relocation | FUN_00105ae0, FUN_00149fc0 | libc |
| falling water | FUN_00291500 | Park-Miller, four a streak |
| wave sheets, flip-books, wisps, tails, snow, rain, water splash, grass | FUN_002879c0; FUN_002880a0 / 288320; FUN_002e7d28 / 2e8208; FUN_002e8a68 / 2e8cb0; FUN_002e73c8; FUN_002ec638 / 2ec960; FUN_002edaf0 .. 2ee500; FUN_002f7138 / 2f7698 | libc; the snow and the rain draw their two numbers every frame (then step them by 1 / n a flake), not once |

The port draws each through `GameRng` in that order: `StageAnim`, `StageFx` (and its grass, cascades, water splash and
breath), `StageWalls` (through its stage's), `StageSound`; the viewer hands them the bout's generator once the bout exists
(`BoutViewer.share_rng`), `StageRun` the flow's (`GameFlow.rng`); until then, and for their loads in the viewer, each draws from its
own (the boot chain FUN_00155838 on a fixed seed). The game's values at the load cannot be had either way: between frames
sc3_frame churns every generator by 10^3 draws a vsync (`03` 4.1 "Between frames"), so no state at the stage load's case 3
follows from the draws of the frames before [C code + C live 2026-12-11]; the port leaves the objects' loads on their own
generators, not moved to the stage load. `tests/test_stage_fx.gd` `_generators` and `test_stage_anim.gd` (`_waves`, `_walls`)
check each object's draws against a copy of the generator.

### 3.2 Node streams: placement, visibility, animation [C code, C placement on 0102; L for the roles of some animation fields]

The "attribute tables" are two **tuple streams**, the same vocabulary as the CHAR / WEAP models (`model.md` 2), interpreted every
frame. Tuples are `{u8 type, u8 a, u16 b; u32 value}` (8 bytes) unless noted; values are blob offsets, relocated at load.

**Transform stream** at header `+0x2c` (w11; relocated by FUN_00149320, run by **FUN_00104300**) keeps a *current matrix* and a
*weight* per node:

| tuple | effect |
|---|---|
| `(1, next)` | next node; weight := 1.0 (the current matrix is kept) |
| `(3, p)` | current := the 4x4 at `p` (row vectors, translation in row 3); **the file holds the rest pose** |
| `(slot << 8 \| 4)` (4 bytes) | current := slot `slot` of the instance's matrix array (`+0x14`); a stage has none -> identity |
| `(0xc, b = k, pp)` | current := element `k` (s16, `-1` allowed) of the matrix array `*pp`; array header `{+0 current, +4 base, +8 end, +0xc weight pointer, +0x10 1.0}` with an identity at index -1 (0102: 0x10e10 -> deck, index -1). `current` is live: the gimmick object that owns the array (node record kind 4, 3.1) fills it and flips `current` between `base` and `end` (a second buffer follows the first) every frame, and writes the weight word `+0xc` (0428: breakable debris; 0400: the weight at 0xbc8) [C capture, C code] |
| `(0x10, a = k, p)` / `(0x11, a = k, pp)` | current := `p + 0x40 k` / store current into element `k` of `*pp` |
| `(0x13, prog)` | **modifier program** (below): weight and current matrix from the stage animation, camera fades |
| `(0xa, x)` | store the weight into `x` (the draw stream's visibility word) |
| `(6, p)` | store current = the node's **world matrix** |
| `(7, p)`, `(9, p)` / `(0xe, p)` | lighting matrix (inverse rotation x light), current under the instance's world |
| `(0x12, anim)` | run the **stage animation** (below, FUN_00105ae0) into fresh float / vec4 / matrix channel arrays (one per stage; `0102` at 0x1b9d0) |
| `(2, p)` | evaluate the **occluder quads** at `p` (FUN_00107120, below) into the float table read by animation record 1 (instance `+0x64`) |
| `(0xd, m)` | matrix pair {M, M^-1} for the following `(0x12)` and `(2)` tuples (FUN_00104300 passes it to FUN_00105ae0 / FUN_00107120; none before it): record 2's point x M^-1, record 3's direction x M^-1 (rotation), record 8's camera position x M, and the occluder quads with byte `+0x41` set: `M x Q` for the camera / target test, `corner x Q x M^-1 x VP` for the screen test; on the 13 stages that have it, the instance-motion pair (below) [C code; C on 0074] |
| `(0xb, pp, state)` (12 bytes) | 10 tuples: the **springs** of the matrix array `*pp` (FUN_001d0958 -> FUN_001d0980, below), not with dt 0 (Corrected 2026-12-22: "collision hook") |
| `(0xf, n, i; pp, table)` (12 bytes) | 10 tuples (0102, 0130, 0137, 0202, 0250, 0257, 0564, 0578, 0592, 0674): while dt != 0, `i := (i + 1) mod n` (kept in byte 2 of the tuple) and `*pp := table[i]`; `pp` is the `current` word of a matrix array header whose `{base, end, ..}` words are the table itself, so the array cycles through `n` = 3 buffers (triple buffering of the arrays the `(0x11)` stores fill, the springs swing and the skinned packets read; 0102: 0x4880) [C code]. The port steps through the buffers too: the springs read the two frames before (below) |
| `(0x14, c)` | 56 tuples: **flip-book counter** `c` = `{u8, u8 count, u16; f32 rate, f32, f32 frame}`: `frame += rate x dt`, minus `count` once it reaches `count` (rates 30 / s for 45 counters, 10..24 for the others; 16 or 32 frames; the file `frame` is the start phase, 15 on 4 counters) [C code, C data]; read by the draw tuple `(0x14)` |

**Draw stream** at header `+0x30` (w12; relocated by FUN_00149858, run by **FUN_00104960** from FUN_001050e8); sizes 12 for types
2 / 0x14, 4 for 5 / 0xc / 0xd / 0xe / 0x13, 0x24 for 7, 0x28 for 0x10:

| tuple | effect |
|---|---|
| `(1, next)` | node start (the jump target when the node is skipped) |
| `(4, w)` | `*w` (the weight stored by `(0xa, w)`) = 0 -> skip the node; negative -> drawn as `|w|` in section 0 and skipped in the other sections (below); otherwise `w` scales the alpha of the node's VU1 colour constant (`x 128`, op 0xb of section 4), so it fades blended materials [C for the store and the sections, L for the visible effect] |
| `(6, p)` | load the world matrix `p` into VU1 (FUN_00109980) |
| `(8, p)`, `(9, p)`, `(0xa, p)` / `(0x12, p)` | lighting matrix, vec4, 3x4 matrices to VU memory |
| `(0xb, list)` | walk the draw list (section 4 op-4 block chain, FUN_001088e0) |
| `(2, a, a)` (12 bytes) | pointers into the texture pack (251, mostly before the first node): GS state / uploads [L] |
| `(0x10, n, slots[0x20], pp)` (0x28 bytes) | 361 tuples: the skinning state of FUN_00104960, like the fighters' `(7)` but over the matrix array `*pp` of a gimmick object (3.1): `n` matrices picked by the slot palette from the array's `current` buffer for the skinned packets (2.1) of the next `(0xb, list)` [C]; exported when a ported system places the array (all 361 nodes) |
| `(0x14, a, table, pf)` (12 bytes) | 56 tuples: **texture flip-book upload**: sends the DMA call program `table[(int) *pf]` (FUN_0010f6d8; FUN_0010d868 when `a` != 0, never in the data); `table` is the frame list of a flip-book track of the texture pack (5) and `pf` the frame word +0xc of a `(0x14)` counter of the transform stream, so every frame uploads the current frame (texture + CLUT) into the track's VRAM hole [C code, C data: all 56 tables are the 56 tracks]; exported (`a4_parse.texture_flipbooks`, 7.1) |
| `(0xd, a, b)` | starts **section** `a` (the variable FUN_00104960 tests for negative weights): every stage has `(0xd, 0, 0)` first (5,622 draw nodes), `(0xd, 1, 1)` (4,261 nodes: the blended layers) and `(0xd, 2, 0)` at the end (6 nodes); `a` < 2 with `b` = 0 selects GS buffer set `a` (FUN_0010e908 / FUN_0010ea18) [C code, C counts] |
| `(5, mode << 8)` | FUN_00108800(mode): the **draw mode** of the lists that follow ("The draw modes" below) [C code; corrected 2026-12-22: "GS state pass"] |
| `(0xc)`, `(0xe)`, `(0x13)` | GS state passes (alpha, z, FBMSK) |

**The draw modes** [C code (A10 = B03) + C data + C state, 2026-12-22]: bit 0 of the mode sends op 2 to VU1 (FUN_00109640, sphere cull),
else to the EE's draw objects (FUN_00109820); bits 1 and 2 pick op 1's program: both clear VU1's by op 1's arg (FUN_00109528), bit 2 alone
FUN_001095b0, bits 1 and 2 the EE's (FUN_001094a0, `model.md` 2.2 "Section 2"), **bit 1 alone the null program** 0xc290019, under which
op 2 draws nothing; bit 1 also sends the skinning tuples to VU0 (FUN_0010b1c8). The stages' (section, mode) pairs: (0, 1) 197, (0, 4) 64,
(1, 1) 115, (1, 4) 34, (2, 3) 2 and (2, 6) 1; the models of a5 use (0, 0), (0, 4), (1, 0), (1, 4) and (2, 6), those of a2 and a3 the mode 0 alone.
So the null program occurs in two places: 0564's node 76 (2 draws) and 0442's nodes 371 / 372 (8 draws) are in the files and **never
drawn**; the export leaves their draws out and keeps the nodes (`a4_parse.node_streams`). The only (2, 6) of a stage is 0564's nodes
73 .. 75: the swinging **ropes**, seven skinned packets the EE draws triangle by triangle into the effects' ordering table; the states
`s0564_300` / `s0564_900` hold 403 / 256 of their packets (PRIM 0x7c: Gouraud, textured, fogged, blended). [port: `StageAnim`
skins them and sorts their triangles in the table's order (`TableSort.order_points`); they are drawn with the effects and
take no shadow]

**The frame's limits** [C code (B03 = A10 addresses) + C VU1 disassembly + C state, 2026-12-24]: no VU1 program clips a triangle. Each tests its
vertices (`clipw`, `fcand 0x3ffff` over the last three: the ADC bit) against 2047 pixels about the frame's centre and w = 0.08 .. 10,000 (the words
FUN_001050e8's case 6 writes at 0x70000180 / 190), and a triangle with one vertex beyond is not drawn there at all. The EE draws those
triangles of a stage's rigid packets a second time, cut:

* FUN_00109640 (op 2 under a mode with bit 0) culls a packet by its bounding sphere and notes one whose sphere crosses the limits in the list
  DAT_0055a2a0 (at most 256), unless the program's word (the four tables of 12 at 0x391b80) has bit 31: the programs that cull the back faces
  (`model.md` 2.2 "Back-face culling").
* FUN_00108720, at each change of material and at the list's end, copies the noted packets to the scratchpad (FUN_0010cec0), and FUN_0010b808 cuts
  every triangle VU1 dropped (FUN_00108390) by the five planes of 0x391b50: w = 0.0808 (1.01 x the near distance) and x, y at 2040
  pixels (FUN_001079d8's projection). The attributes run linearly in clip space (FUN_00108048), and the piece goes out as a triangle fan
  (PRIM 5) through the same VU1 program (FUN_0010b678). There is no plane at the far end: a triangle with a vertex beyond w = 10,000 stays lost.
* Lost without a cut: the draws of the culled programs, the skinned packets (op 5's DMA chains, FUN_0010a378; mode 4) and every model of
  a5, a2 and a3 (modes 0, 4 and 6).

`states_stages/s0372_900` shows it: a floor triangle with a corner at w 0.39, 4,452 pixels down, is in the picture. [port: `GsDepth.CORNER_GLSL`,
`gs_corner(.., dropped)`: a lost vertex gets no number for its position and the GPU leaves its triangles out, a cut one is the GPU's own clipping;
UV2.y of the stage meshes tells which (1 culled, `GsDepth.DROPPED` skinned). The **colours** of a cut triangle: the GS runs them over each
piece on the screen without perspective (`05` 3.5 "The vertex colours"), from the corners the EE made, which a vertex shader does not know;
`gs_w` stands in for them, off by 2 % of the vertices' difference in the median and 10 % at the ninth decile over 400 random floors and walls (L).
`tests/render_frame_edge.gd` with a display]

**Draw sections** [C data + C picture + C state, 2026-12-22]: every opaque stage draw is a section-0 draw; the blended ones lie in
section 0 or 1, and the section decides whether they write z. The frame's list draws section 0 with ZBUF_1 ZMSK 0 and section 1
with ZMSK 1 (`model.md` 2.2 "Draw sections"), and ZTE is on in every TEST_1, so

* a **section-0** draw writes the z of every pixel its alpha test passes, whatever its blend and its As: TEST_1 0x50000 every
  pixel, 0x5002d those of As > 2, 0x53001 none (ATST NEVER with AFAIL RGB_ONLY writes neither z nor alpha; blended draws of it
  lie in section 0 on 0014, 0021 and 0028 alone). A later draw behind such a blend is rejected by the z test, even where the blend
  is almost clear: 0028's sky sheets do not shine through the holes' edges in its floor, 0344's trunks not through the leaves'.
  The shadows' End sprite darkens such a pixel, and what section 1 draws over it, by the volumes at the blend's **own** point, the
  one in the z buffer (`05` 3 "Shadows").
* a **section-1** draw writes no z.

Ported: `StageTex._depths` (the depth mode per section, `DrawLayers.SECTION_META`), `StageUnder._add_depths` (their distance for the
shadows' mask), and for the opaque
draws the stream has after such a blend `sc3_gltf.stage_late` -> `extras.sc3_stage_late`: Godot draws every opaque surface before the first
blend, so the runtime draws these in the transparent pass, in their place (`DrawLayers.late_copy`). Pixels of a view more than
8 levels off a render that draws each layer alone in the game's order, before -> after: 0344 2,146 -> 5, 0074 630 -> 0, 0028 477 -> 0,
0688 73 -> 55 [C render]; against the game's picture 0028's two save states come from 5.97 / 8.29 to 5.52 / 7.31 levels of mean difference,
0074's from 3.62 to 2.67 [C picture]. [Corrected, port: glTF's BLEND comes in as ALPHA_DEPTH_PRE_PASS, which wrote the z of the
opaque texels alone, in both sections.] The **env passes** of section 0 write z too, over a base that has already written the same: all
their 184,141 triangles in the stages lie on an opaque 0x50000 draw of the same geometry [C data], so nothing changes for them.

So **every packet is drawn as `p x world`**, `world` = the `(6, p)` matrix of its node. A block's commands run from its op 4 up to the
next op 4 (FUN_001088e0). On all 65 stages every one of the 82,617 draws is reached from a node; 52,838 of them have a non-identity
rest matrix (0102: 313 of 396 blocks, 159 with translations of 10 m and more); 643 node matrices scale non-uniformly and 521 mirror
(10,339 draws).

**A rigid node's normals** [C code, 2026-12-22; corrected: "so normals need the inverse transpose [C]"]: the game turns a packet's
normal `n` by `Rn`, the rows of the node's current matrix each normalised (FUN_00104300's tuple 6 -> FUN_001023a8 -> FUN_00100fa8; the
tuple 7 puts the lights into that frame, 9 / 0xe the env matrix `Rn x V`), and nothing normalises it again. On a node that only
turns, scales or mirrors along its axes `n x Rn` is the plain rotation; on a sheared one (the title's shards, whose rest matrices
are far from orthogonal) the normals lean, and their length changes. The tuple 8 (FUN_001041f8) takes program 2's eye vector from
the node's own world translation. The port bakes a node at its rest matrix and moves it by `rest^-1 x world`, which holds
the node's rows no more, so the nodes that turn carry their rest matrix as custom channels (`sc3_gltf.rest_channels`: CUSTOM0 ..
CUSTOM2, one row each with a component of the translation) and `engine/node_normals.gd` rebuilds `Rn` from them in the lit
shader, the env passes and the glow's marks; the others are baked with the rows at rest. `tests/test_node_normals.gd`,
`tests/render_node_normals.gd` (with a display). On the title the shards show the highlights of the game's facets [C picture, the
states `r0291_title1 / 2`].

**Modifier program** of `(0x13, prog)` (FUN_00106af8; layout by FUN_0014a248): entries `{u8 op, u8 form, u8 k, u8 flags[, u32 ptr]}`,
`form` 0 = channel index `k` into the animation arrays (4 bytes), else a pointer (8 bytes); terminated by op 0. The weight ops come
first; then, unless the weight is 0 and the tuple's byte `a` is 0, the matrix ops run on the current matrix. Matrix products are
row-vector products (`FUN_00101098(out, a, b)` = `b x a`, `p x M` applies `M`). Counts over the 65 stages:

| op | count | effect |
|---|---:|---|
| 1 / 2 / 3 | 6,774 (op 3) | weight := / += / min= a float channel; a program that starts with a weight op starts from 2.0; a negative channel value counts as its absolute value and makes the final weight negative (drawn only in section 0, see `(4, w)`) |
| 0x80 / 0x81 | 638 | translation (row 3) := / += a vec4 channel (w := 1) |
| 0x41 | 886 | current := M x current (M applied in the node's local frame first), M a matrix channel |
| 0x42 | 1,137 | current := current x M (M applied after the current matrix) |
| 0xc0 | 199 | billboard [C capture 0400]: rows 0..2 := (x, y, z) with z = normalize(camera - node position), x = normalize(camera up x z), y = z x x; camera up = column 1 of the view matrix; the fighters' and weapons' rigid nodes use it too (72 draws: Abyss's aura, Inferno's and Night Terror's flames, `model.md` 3.2 "Modifier programs of the rigid nodes") |
| 0xc1 (12 bytes: `{op, invert, flags; f32 hi, f32 lo}`) | 270 | weight x= ramp(dot(normalize(node - camera), camera forward)) between `lo` and `hi` (`flags` 1: absolute dot, 2: both vectors flattened to y = 0); 1 when the instance flag 8 is set |
| 0xc2 (28 bytes: `{op, swap; f32 a, b, d0, d1, d2, d3}`) | 97 | weight := min(weight, v): v = `a` below `d0` and above `d3`, `b` between `d1` and `d2`, linear ramps between (`swap` exchanges `a` / `b`); `d` = camera distance |

The most common programs are `(3)` (2,059), `(3, 3)`, `(3, 0x42)`, `(3, 0x41, 0x80)`. Pointer operands (2,437, of ops 3 and
0x42) read live memory: the instance-motion pair `M^-1` (160 programs of 0428) and the weight words of the gimmick objects (3.1;
0400: the weight at 0xbc8, header of the array 0x3900, hides the debris nodes 137..145 in the bout) [C capture, C code]; `(0xa, x)` writes the weight into its own value word, and the
draw stream's `(4, w)` points there [C].

**Instance motion** (node record kind 5, one on 13 stages incl. 0040, 0102, 0428; FUN_00162cc8): `{u8 5, u8, u8, u8, u8, u8 floats,
u8 vec4s, u8 matrices; u32 animation records; u32 modifier program; u32 matrix pair}`. Every frame it runs its own records (the
format below; 0102 / 0428: one rocking record) and its program (weight 1, forced) on an identity matrix `M`, writes `M` and its rigid
inverse to the pair (+0, +0x40) and hands them to the scene (`DAT_00398a08 + 0x414 = M^-1`, `+0x418 = M`, flag +0x41c) [C]; FUN_0012a118
then sets the camera's matrices +0x458 := `M^-1 x` view-projection (+0x448) and +0x45c := `M^-1 x` view (+0x44c) (both
`FUN_00101098(out, a, M^-1)`, the third argument in `$a2` from the load before the branch), else copies +0x448 / +0x45c; the slots
point into the camera's double-buffered block (+0x140 / +0x180, FUN_0012a090). No code of A10 or B03 reads them (no load of +0x458 /
+0x45c, no use of the block offsets +0x140 / +0x180, and the stage render entries carry only the view +0x44c and projection +0x454,
FUN_0012a310) [C static, both builds]: the camera stays in the world frame for every object, and only the node programs apply
`M^-1`; the camera tracks of four stages take their keys through it (section 7 "The tracks that move with the stage"). The nodes that apply `M^-1` (op 0x42 with the pointer operand) are the surroundings, not the arena: on 0102 the deck under
the start points (node 36) has no program and stays put while 48 nodes (the other ships, the sea) move, as seen from a camera on
the rocking ship; the fighters stay in the world frame on the deck [C: the viewer's earlier guess hung the fighter under `M^-1`
and it sank through the deck by up to 0.33 m]. The light list reads the same pair: its directions turn by `M^-1` (context +0x414), the bit-10 spots and
points follow `M` / `M^-1` (`root-a4.md` 4.1 "The scene matrices"; equal to a capture on 0428) [C].  A second function of the task,
FUN_00162e80, would sway the bout's camera with the ship (0.1 of two terms of `M` turned by the cameras' heading, FUN_00136050, into the
GameCamera's view offsets, FUN_00133988 / FUN_00133998); it is dead code: it runs only with the task's
byte +0x32 set, and FUN_00162b90 makes the task with the flags 0x8080, which leave it 0, as every other code does [C code]. The pair's other readers are
the camera tracks (section 7), the clip player's variants 1 and 3, the launchers, the cannon's shot, spray and splash (0102), the lens flare's sun, the wave sheets, the
stage sounds and the voices' pan, all ported; the lights' debug drawing (FUN_001427b8, no caller) and two objects without records (gimmick type 11, effect type 16) are not
[C code, B03: every load of +0x414 / +0x418].

**Stage animation** of `(0x12, anim)` (FUN_00105ae0, relocated by FUN_00149fc0): header `{u32 ?, u32 floats, u32 vec4s, u32
matrices}`, then records `{u8 op, u8 out, u8 b2, u8 b3, ...}` until op 0. Every frame the channel arrays are new (scratchpad), each record
writes its channel `out` and keeps its own state (timers, phases) in place in the record. `dt` = frames elapsed x frame time
(FUN_00103cd8, 0 while paused) [C]. On the 65 stages 4,066 records (0040: 131, 0102: 60, 0428: 183, 0778: 479) parse without a rest:

| op | size | count | record (offsets in bytes) and effect |
|---:|---:|---:|---|
| 1 | 0x10 | 1,166 | **occluder switch**: float `out` from the occluder values `v[i]` (below) of the `b3` indices at +5..; `b2` = 1 (hide what stands in the way): 0 if any `v >= 0`, else 1; `b2` = 0 (show the cut-away replacement): target `t` = min(1, the values >= 0), 0 when none, smoothed `w += (t - w) x 0.05` per frame (a byte at +4), below 2/255 -> -1/2550 (negative: a node of the blended section 1 disappears, one of section 0 is drawn) |
| 2 | 0x20 | 3 | float := 1 inside / 0 outside the camera distance window `[+4, +8]` from the point +0x10 (`b2` inverts) |
| 3 | 0x20 | 757 | float := ramp of `dot(direction +0x10, camera forward)` between `+0xc` and `+8` (`b3`: absolute; `b2` inverts); 1 under instance flag 8 |
| 4 | 0x10 | 569 | matrix := rotation about y by `a`, `a += speed(+4) x dt` (wrapped, +8); `b3`: random translation `rand x (+0xc)` per axis each frame (gears, fans, windmills) |
| 5, 0xe..0x10 | 0x10 | 0 | disable the record and stop |
| 6 | 0x20 | 137 | **flicker**: float := max(0, `A sin(10 t) + 1 + B sin(t)`), `A` +4, `B` +8, `t` +0xc (+= dt) (fires, lamps) |
| 7 | 0x50 | 636 | **drifting point**: vec4 `b2` := position +0x30; float `out` := fade in / out over `+8` seconds of the life `+4` (age +0xc); position += velocity +0x20 x dt; at the end of the life age := 0, position := start +0x10 (birds, clouds, embers) |
| 8 | 0x10 + 0x40 n | 278 | **camera zone**: `n` = +4 planes (4x4 matrices +0x10..), `y` = the camera position in a plane's frame; `b3` = 0: float := `b2 ? 1 : 0` while `y >= 0` for every plane, the opposite otherwise; `b3` != 0: the opposite while `y <= 0` for every plane; under flag 8 always `b2 ? 1 : 0` |
| 9 | 0x50 | 232 | **rocking**: while `dt` != 0 the phases `p0..p3` (+0x1c..+0x28, wrapped to [0, 1)) advance per frame by `r_i x k_i x speed(+4) x 60 dt + c_i`, `k` = (0.01, 0.001, 0.001, 0.002), `c` = (0.003, 0.005, 0.001, 0.001), rates `r` = +0xc..+0x18 (random [0, 1) at load when `b2` = 0); translation y +0x30 := `sin(p0) x 0.15 x amp(+8)`, Euler angles +0x38..+0x40 := `sin(p_i) x amp_i` (+0x44..+0x4c, turns); matrix := Euler rotation (FUN_00101638, axis order [L]) with translation (+0x2c, +0x30, +0x34) (0102 ships: speed 0.8, amp 1, 0.008 / 0.004 / 0.006 turns) |
| 10 | 0x40 | 1 | **pulse**: matrix := scale `1 + s x (+0xc, +0x10, +0x14)`, `s = sin(phase)`; phase steps through one period after every interval; `b2` > 0 plays sound `b2 - 1` (FUN_0027b2b8: SE 0x55 panned by a fighter's screen x, for a fighter with +0x232c = 0x18 and +0x232e = (b2 - 1) & 1) [C code]; the only pulse record of the DVD (0428) has b2 = 0 |
| 0xb | 0x30 | 3 | **spin about an axis**: angle +0x14 += speed +0x10 x dt (wrapped); matrix := `E^-1 x Euler(angle, +0x18, +0x1c)`, both with translation +0x20, `E` = Euler(0, +0x18, +0x1c) |
| 0xc | 0x20 | 0 | **bounce**: vec4 `out`.y := height under gravity 9.8 x +4, restitution 0.5, at most 6 bounces; kicked off by instance flag 0x40000000, the third update of a camera shake (`05-rendering-audio-ui.md` 3.2 "The shake") |
| 0xd | 0x10 | 0 | **fade**: float := value +0xc that rises by `dt / +8` or falls by `dt / +4` under instance flags 0x16 |
| 0x11 | 0x20 | 9 | [L] **ticking hand**: matrix := rotY(1 - (phase + f)) (`b2` 2: `1 + ..`), the phase jumps by `+8` every `+0xc` seconds with an eased motion `f` inside the window (+0x10, +0x14) (`b2` bit 0 selects the easing) (0040: second / minute / hour hands, periods 60 / 3600 s) |
| 0x12 | 0x30 | 275 | **timed float**: value `+0x10` before `+0x20`, cosine ramp to `+0x14` until `+0x24`, held until `+0x28`, ramp back until `+0x2c`; time +8 += dt, wraps at `+0xc` (`b2`: restarts at 0) |

`sin` is FUN_001009b8 (`sin 2 pi x`, angles in turns), the random numbers FUN_00154d30 (`[0, 1)`). The instance motion (kind 5,
FUN_00162cc8) runs its program with the stage task's word `+0x6a` as the instance flags (the ninth, stack-passed argument): the battle
phase 6 handler (B03 0x1a9788) sets that word to 8, the phases 7 and 1 clear it, and the event scene's readiness reset (A10 FUN_0028fb48,
after 4021) ORs 0x28 in (0x20 alone from stage code 0x1a); bit 8 sets op 0xc1's factor to 1 (the only test of the flags in FUN_00106af8),
which changes only the weight, and the instance motion runs its matrix ops at the forced weight and drops it, so the bit changes
nothing in B03; bit 0x20 is the time-scale flag the stage objects test (4015) [C code, 2026-11-22]. The other instance flags come from the
render entry (FUN_00103cd8: byte 7; `| 0x80000000` unless the entry type is 5, `| 0x40000000` when the camera matrix +0xc is negative: FUN_00135808 sets
that sign while the camera root's `+0x314` is on, the third update of a camera shake, `05-rendering-audio-ui.md` 3.2 [C code]);
bit 8 forces full weights, bits 0x16 drive the fade record 0xd. Byte 7 is set by the stage's draw method (FUN_00115b08, table 0x392640
index 8) as `(not visible to this camera) | (draw-object flags +0x1a & 0x1f)` [C]; the writer of those draw-object flags was not found
statically (no constant store to +0x1a of that object), and they were 0 in every capture (attract bouts) [L: set by stage-event or
intro scripts].

**Occluder quads** `(2, p)` (FUN_00107120): `{u8, u8, u16 n; u32 quads; f32 v[n]}`, quads of 0x40 bytes (0x50 with flags `+0x40`, `+0x41` = rides the `(0xd)` pair, a fade
band `+0x44 / +0x48`, for model version > 0x2328). For each quad: v = -1, unless the camera is behind its plane (`y <= 0` in the quad's frame)
and the line from the camera to one of the instance's target points (up to 4, render entries of type 9: in a bout both fighters' body points, below) crosses the
unit square (|x|, |z| <= 0.5); then v = 1, falling to 0 as the camera's `y` passes the band `+0x44 .. +0x48` (-1 .. -0.5 in old files).
Flag 2 also caps v by the mean height `m` of the targets above the plane: 1 below 2, `3 - m` up to 3, 0 above. A flag-1 quad is a
screen test instead: corner `p` = corner x Q x view with `w` := 0, `s = p.x vf22 + p.y vf23 + p.z vf24` (VU0 rows loaded by FUN_001086c8
from 0x55b960.. A10 / 0x55b360.. B03, vf21 from 0x55ba20 / 0x55b420); a corner is outside by the bits `s.x, s.y, s.z, s.w < 0`,
`p.z - vf21.z < 0` (FUN_00108628, mask 0xaa8 of two VCLIPs against `|w|` = 0); v = 0 when the four corners share a bit, else -1
[C capture]. So geometry between the camera and the fighters is hidden (record 1, `b2` = 1) and its cut-away version shown.
[C code].
**The target points** [C code; C capture, 2026-12-23]: the bout's feet task (FUN_001ddc58 [B03], priority 350) appends both fighters' `+0x4460`, copies of
their body points `+0x4450` that flag 0x32 (on from a ring-out's fall, `09` 9.3) leaves at the edge; none in the phases 6 / 7 (stage intro, entrances), the demonstration's fighter's `+0x4450` alone in 0x14 / 0x15.
No other task appends one, so the views without fighters have none.  The render context of all 62 save states of 2026-12-22 holds exactly these two pointers, and
`+0x4460` = `+0x4450` on 6,304 of 6,308 fighter frames of `shake_slams1.json` (4 read torn).  Port: `Bout.seen` [corrected: one point, a metre over the
first fighter, [H], so walls and railings before the second stayed: 381 of 2,601 frames of an AI bout on 0236 drew other nodes, 518 on 0660, 206 on 0428]

**Export** (`a4_parse.stage_anim`, `sc3_gltf.stage_gltf`): every draw node of the draw stream (a `(1)`; 9,911 on the 65 stages,
9,527 with draws) is a glTF node `node_NNNN` under the stage root with its geometry baked at the node's rest matrix; the root's
`extras.sc3_stage_anim` holds `stream` (the transform tuples the runtime needs: loads / stores by matrix address, world and weight
words, animation, programs, occluders), `mats` (file matrices by address), `programs`, `anims` (channel counts + record bytes,
base64), `occluders` (quad bytes) and `nodes` (name, world address, weight address, rest matrix). The runtime moves a node by
`rest^-1 x world` and fades it by its weight. Later additions: `consts` (float / vec4 pointer operands by address), `arrays`
(matrix arrays: current-element pointer, elements in `mats`; stream tuples `[12, pp, k]` / `[17, pp, k]`), `motions` (instance motion),
`round_weights` (the gimmick objects' weight words at a round start, `a4_parse.round_weights`: 414 words on the 65 stages, 238 differ
from the file; the runtime starts the pointer operands from them, so the debris of 0400 no longer lies in the ring,
`docs/samples/remake/viewer_0008_stage0400_debris_rest_vs_round_start.png`) and per node `section` (the draw-stream section of its
`(4, w)`: a negative weight hides a node of section 1 / 2) and `players` (the clip players, `a4_parse.gimmick_players`: array,
buffers, variant, rate, start frame, view radius, record matrix, bones, and per clip the decoded poses as float32 `[stored frame]
[bone slot] (t xyz, q xyzw)`; the second buffer of their arrays is in `mats`). `StageAnim` runs them before the node stream: on
0564 they move 22..26 of 71 nodes (waves passing the ship, up to 10 m), on 0372 66 of 228 (distant objects on paths of hundreds of
metres) (`docs/samples/remake/viewer_0008_stage0564_clip_players_rest_2s_3_5s.png`). `movers` (`a4_parse.movers`: id, flags, speed,
target, start path and per path its points / chords / curves as flat vec4 lists, words and next entries) are run first, on 0000 the
eagles fly their paths (`docs/samples/remake/viewer_0008_stage0000_eagle_kind3_mover_1_9s_2s_2_1s.png`) and on 0074 the banks pass
the raft (`docs/samples/remake/viewer_0008_stage0074_raft_mover_banks_0_1s_10s_30s.png`); checked against the game on 0074. Skinned draw nodes (2.1) are baked at the file pose of their array and carry `skin`: the array, its palette and per primitive the
arrays the runtime builds the mesh from (`uv`, `col`, `tris` as in the glTF primitive: Godot's importer reorders vertices) and the
influences (`counts`, `slots`, `infl` = weight + bone-space position); `StageAnim` sums them every frame over the array's current
buffer (0606: the curtains of the library window sway, `docs/samples/remake/viewer_0008_stage0606_skinned_curtains_0_5s_2s_4s.png`). The game draws the nodes in draw-stream order; the viewer keeps that order for the
transparent layers with a growing `sorting_offset` (Godot would sort them by distance: the sky planes of 0428 covered its
asteroids). A node's own blended draws stack in the stream order too: the exporter keeps the node's primitives in the order of
their materials' first draws (`sc3_gltf._Batches(in_order=True)`), and `BoutViewer.order_stage_nodes` moves each blended primitive
to a child instance of its own (`DrawLayers.split` with the node's unit, 64 float32 steps of its offset; StageAnim fades the
node's layers with it, StageGlow's alpha passes sit between them). Before, Godot sorted one instance's transparent surfaces by
the instance's depth alone, so they tied and their order changed with whatever else was in the transparent list: on 0270 the
sky planes of node 52 (textures 01, 02, 00, then the mountains' backdrop 07, 08, 03, 09) took turns in front of the backdrop as
the camera moved, which showed the backdrop as a flickering hard-edged panel (`tests/test_draw_layers.gd`;
`docs/samples/remake/viewer_0008_stage0270_sky_layers_before_after.png`: the exhibition's frames 380 / 345, before above) [C render].
A skinned node splits the same way: `StageAnim` skins one mesh per instance, the node's own over the surfaces the split left it
and each layer's over the one it took (`DrawLayers.SURFACE_META`); until 2026-12-11 it stayed whole, its blended draws in one
instance (0550's node 62: three blends, 0640's node 240: a blend and an add; 0157's nodes 76 .. 79 / 89 .. 92 carry three adds,
which commute) (`tests/test_draw_layers.gd` `_skinned_layers`, `_stage_skinned`; `_stage_skinned_all`: the 286 skinned nodes of
32 stages bind, the 114 split ones over their layers) [C render]. On 0640's node 240 (a window) the add now
lies over the blend as the stream draws them, where Godot's tie had drawn the blend over it
(`docs/samples/remake/viewer_0008_stage0640_skinned_layers_before_after.png`, before left); both 0550's 62 and 0640's 240
show only with their weight word raised, which a minute of the stages' own animation leaves at 0 (its writer not identified,
the pictures at weight 1) [C render; L for the writer]. A node that draws a
layered material again after another one keeps each run as a primitive of its own (`sc3_gltf._Runs`, the rule of the fighters'
`layer_keys`): 14 of the DVD's nodes, on 0054 (6), 0061 (6) and 0626 (2), all of them env passes that add (`__add`), merged a
material's later runs into its first one until 2026-12-11 (`tools/test_sc3_gltf.py` `test_stage_node_layers_keep_their_runs`)
[C data]. Adds commute, so a node drawn alone is the same with its runs merged or kept (0 .. 7 pixels of a 640 x 448
close-up, at triangle edges) [C render]. An env pass over another base is a material of its own (its key holds the base, `env_mats`), so the env passes of 0014,
0021, 0028 and 0640 that return to a descriptor never merged. Godot's importer gives every mesh automatic LOD levels, which a
viewport draws by the mesh's size on screen (`mesh_lod_threshold`, 1 pixel by default), and `DrawLayers` copies a layer
without them, so a node's own surfaces could draw simplified at a distance while its layers did not; the game draws each
packet as it is. Since 2026-12-11 every view that draws the game has them off (`rendering/mesh_lod/lod_change/threshold_pixels`
= 0 for the root viewport, `mesh_lod_threshold` = 0 on the SubViewports of `TitleView`, `SelectView3D`, StageFx's probe and the
state renders; `tests/test_draw_layers.gd` `_no_lod`, `tests/test_select_preview.gd`). On 0270's exhibition (700 frames) the
pictures with and without the LODs are equal pixel for pixel, so they were not the temple's changes, and so are the 426
pictures of the 25 strong-hit and 7 glow states (11 of them differ in 1 or 2 pixels between two runs of the same code: 0606's
glow pair from run to run, 0428's against the run before); the comparisons with the game's pictures (`SC3_STATE_RENDER`,
`SC3_GLOW_PAIRS`) pass as before [C render]. The effects, the fighters' (weapon trails, sprite system, inhale, floor dust, weapon glare) and the stage's own, go out on material priority 5 (`StageFx.EFFECT_PRIORITY`), after all of them (on priority 0 those layers were drawn over the effects). `remake/engine/stage_anim.gd` (`StageAnim`) runs the stream every frame: with the programs removed it reproduces the baked rest
matrix of every node of 0102 and 0000 (`tests/test_stage_anim.gd`); with them the 0102 ships rock, the Clock Tower's bells,
chains and gears move, and the gate roof of 0102 hides from a high camera (`docs/samples/remake/
viewer_0008_stage0040_0102_stage_anim_0s_3s_diff.png`, `viewer_0008_stage0102_wide_stage_anim_off_on.png`).

**Checked against the game** (B03 in PCSX2x6 via PINE, `tools/stage_capture.py`, `SC3_STAGE_CAPTURE` of `tests/test_stage_anim.gd`)
[C]: the port starts from the game's state of a frame (animation records, instance-motion records, occluder values, matrix arrays),
takes the next frame's camera, clip rows, targets and the words other systems write as inputs, and steps until its records equal
the game's: the stage ticks out of phase with the P1 counter (0102 / 0216 / 0428: 1 update between two counters in 73 %, 2 in
27 %, sometimes 0). Stage 0216: 471 frame pairs, all 87,135 node results (world matrix within 1e-3 m + 1e-5 of the distance,
rotation 1e-4, weight 1e-4) equal; 0428: 311 pairs, 7 of 70,275 results off (screen-test quads at the clip boundary, the camera of
the other phase), the instance motion within 1e-6. The capture fixed: the instance motion, live pointer operands and matrix
arrays, the screen test (`w` = 0), the timers kept in float32. Two updates between counters: when the first of them takes the
camera, clip rows and targets of frame k and the second those of frame k + 1, the results after two updates match too (0216: all;
0428: 10 of about 19,800 off, the same boundary cases as above), so the stage updates with the camera of the moment [L: the camera
of the first update is not captured, frame k is the better fit than k + 1 (11 off)]. Stage 0400 (attract bout from the stage
load, `stage_0400.json`): 1,167 pairs, 6 of 197,223 results off (three weights on a ramp after two updates, one frame); its 20
**billboard** nodes (op 0xc0) turned by 80..138 deg with the camera and match within 2e-6, so the billboard rows of the table
above are [C]; the weight words of its three breakables (0xbc8 / 0xbcc / 0xbd0) hold 0 from the first frame to the last (no hit
near them), as `a4_parse.round_weights` predicts; the stage entry flags (byte 7) are 0 in every frame that lists the entry,
the first one 6 counters after the stage appeared (1,035 samples caught the entry list while it was rebuilt). Not covered: the
gimmick objects' motion (their arrays and weight words are inputs), and nonzero draw-object flags (not met: attract bouts only). Stage 0000
(the mist over the cliff that the viewer's default camera shows) did not come up in 45 minutes of the attract rotation after
0400 (checked later with a forced stage, below). Stage 0074 (raft on a river, attract bout,
`stage_0074.json`, captured with the kind-3 mover registry and targets of 3.1): 941 pairs; the mover reaches the game's entry
(path, segment, t) in every pair over two path changes (path 0 -> 1 -> 2) and its matrix bit for bit [C for the mover]. Its nodes first failed (15,520 of 313,353 results off: the bank weights of its 59 records
3): the game turns record 3's direction by M^-1 of the `(0xd)` pair (all 1,200 frames agree with `dot(d, camera x M)`, 708 with
the world direction), as FUN_00105ae0 does with its sixth argument; with the pair ported (records 2 / 3 / 8 and the occluders) 1
of 313,353 results is off (a weight on a ramp after two updates), the occluders all match, and 0428 drops from 17 to 4 off.
(Corrected 2026-10: the pair was read as "unused by the stage records".) Stage 0270 (`stage_0270.json`, four movers whose matrices
node programs read): the movers match over 4,232 steps bit for bit, and with the game's mover matrices as inputs all 90,988 node results of 1,058 pairs match; its
records carry no timer, so a pair counts as updated when a node output changes. The eagles: the attract bouts never came to
0000 / 0014 in an hour, and they do not take their stage from the random table of FUN_0026b040 (filling it in EE RAM changed
nothing: the first bout after boot is stage 2, then stage 25 alternates with others), so `stage_capture.py --force` overwrites
the stage id `_DAT_00419c8c` (B03 0x41968c) when it leaves the intro scene (id 50, slot 0778) for a bout, before the stage loads.
0014 (`stage_0014.json`): 993 pairs, 0 of 117,174 node results off; the four movers match over 3,972 steps bit for bit,
and the eagles' element -1 (variant 3, `T x V x M^-1`) in 2,979 samples bit for bit. 0000 (`stage_0000.json`): the
three movers over 2,748 steps bit for bit, the eagles' element -1 (variant 2, `T x V`) equal in all 2,748
samples, and 0 of 10,701 node results off under the game camera (123 pairs: its outputs change rarely), so the visibility of
0000 the viewer shows (the mist by the cliff, 26 of 87 nodes hidden in a bout) is the game's [C]. (Corrected 2026-10: the mover
rows were within 2.2e-4 of the game's, put down to its reciprocal square root; the gap was the port's rounding to nearest, see the
arithmetic of 3.1.) Layouts other than 0 (0021 = stage 1 layout 1) need the layout too: the loader takes the slot from
`sc3_stage_slot(_DAT_00419c8c, _DAT_00419c90)` (base slot + 7 x layout, FUN_001e9d38 state 1; FUN_001e9738 sets both and
`_DAT_00419c88 = stage | layout << 8`); `--force 1 --layout 1` writes all three when the id leaves the intro scene (the attract
had picked stage 2) and the bout loads 0021 [C]. 0021 (`stage_0021.json`): 1,026 pairs, 0 of 121,068 node results off, the
occluders all match; the four movers match over 4,104 steps bit for bit and the eagles' element -1 (variant 3) in 3,078 samples
bit for bit. The eagles' products are FUN_00101098 (`vmulax` / `vmadday` / `vmaddaz` / `vmaddw`, each step rounded toward
zero, `stage_anim.gd` `chop_mul`): rounded to nearest they were within 8e-7, because T of the 0014 / 0021 eagles is the identity
with 1.355e-20 at row 3 z, a term that pulls the translation one ulp toward zero under truncation; with it all 8,805 samples of
element -1 on 0000 / 0014 / 0021 are the game's.

0102 (2026-10-29, forced bout `--force 6`, `stage_0102.json`: 1,732 frames, the rocking ships on the instance motion, the fire
arrows of 3.1): 1,309 pairs, 5 of 175,406 node results off (node 117's occluder-switch weight after two updates), positions within
2e-5 m, the instance motion within 1e-6 [C]. The replay first failed (4,038 off), for two reasons of the test, not the port:
the replay ran the fire arrows and cannon splashes of its StageAnim, which overwrote the captured arrays they write (nodes 58 /
125 / 126 = elements -1 / 0 of array 0x113c0, off by up to 100 m in every pair; the test now clears every gimmick system, their
arrays and weight words being inputs), and 4 samples were read between the instance motion's task (priority -0x7d00) and the node
streams' update (counters 480 / 481: the motion moved two steps, then none, while the streams moved one each; at 504 / 649 one
step against the streams' two), so 30 rocking nodes were off by 6e-4 there; such pairs now count apart (`motion_torn`, at most
1 %). `SC3_STAGE_VERBOSE=1` lists the results off per node and per counter. The 5 left are the missing camera of the first of
two updates (an experiment on the replay, 2026-10-29): with frame k's camera for it 5 are off, with frame k + 1's 2, with the
camera halfway between the two 1 (counter 626: the game's 0.1443 between 0.1368 and 0.1517, their mean 0.14425); node 117's
occluder quad sits near its switch, so only it shows the camera of the moment [C that the camera is the cause; the replay keeps
frame k, the halfway camera being a guess].

The other stages with movers or gimmicks (2026-10-19, forced bouts): 0310 (`stage_0310.json`: 487 pairs, 0 of 118,828 node results
off, the movers over 487 steps bit for bit), 0028 (stage 1 layout 2: 508 pairs, 6 of 62,484 off, all after two updates: occluder
switch weights near 2/255 whose intermediate occluder values the capture lacks), 0508 (598 pairs, 0 of 42,458 off, 1,794 mover
steps), 0522 (443 pairs, 0 of 60,248 off, 1,772 mover steps), 0564 (581 pairs, 0 of 41,251 off, 4,648 mover steps) and 0344
(428 pairs, 0 of 79,180 off, its variant-1 clip players included) [C]. 0522 found a port bug: its switched clip players (type 16)
carry their id in byte 5, and the port ran the ids 2 / 3 as the mover variants, writing element -1 from a mover the game leaves
alone (FUN_0028ada8 runs the plain player FUN_0016c2a0); fixed. 0564 shows the skinned arrays no gimmick owns (2.1 / 3.2): array
0x2740 holds three chains of 4 slots (the palettes of its three kind-1 records `0 1 2 3`, `4 5 6 7`, `8 9 10 11`): slots 0 / 1
of each stay fixed (anchors at y 13.5 / 18.7 / 9.8), slots 2 / 3 swing by a few cm (z 0.24 -> 0.35 -> 0.45 over 300 frames), in
both buffers alike; the (0x11) stores of slots 12..14 write zeros. Their writer is the springs' tuple `(0xb)` (below; corrected
2026-12-22: "still unknown [H: a hanging-chain swing]"). A save state taken the moment 0564
loaded (`stage_capture.py --savestate 7`, PCSX2x6 `sstates/*.p2s`: zstd members, `eeMemory.bin` 128 MB) holds pointers to the
array's buffers only in the stage blob's own stream tuples, in two VIF packets (DMA REF tags `0x30000004` of 4 qwords: the
skinned draws reading slots 0..3, 4..7, 8..11) and in the render state object at A10 0x394f60 + 0x18 (vtable 0x4b1248, FUN_0012f350:
the stream walker's current matrix): readers only, as the tuple takes the array from the stage blob each frame. The
kind-1 records are only relocated by the loader FUN_00149108 (no system registers them) [C code].

**Springs** [C code, 2026-12-22; C state on nine stages]: ten stages (0102, 0130, 0137, 0202, 0250, 0257, 0564, 0578, 0592, 0674) end
their transform stream with a tuple `(0xb; pp, state)`, which runs the fighters' spring solver (FUN_001d0958 -> FUN_001d0980,
`model.md` 5.6) over the matrix array `*pp`.  The model's bone table (header word 8, 0x40-byte records as a fighter's, the count in
word 2's high half) gives the springs: bone i = element i of the array, the kind-11 bones swing, the others are the anchors the
`(0x11, k, pp)` stores fill from the node matrices.  Against a fighter's pass: the floor is y -1000 (none), no centrifugal term, no
scaled weapon slots and no branch of the fighters' `+0x4b`.  The wind is `DAT_0055b720`, the output of the stage's wind root at its
default point (0, 64, 0), level 0 (FUN_001f0160, `model.md` 5.6 "Stage wind").  The array has three buffers (`(0xf)`): each step
reads the one before and the one before that for the velocity.  An instance dt (`+0x2c`) of 0 skips both tuples, so the cloth
stands in a pause; the loader FUN_00149320 runs one pass, from the springs' rest, and FUN_0014a338 (from FUN_0028e648 alone)
rebuilds the array [C code; not ported: no bout reaches it].  0592's four bones are stored nowhere and read by no draw.  The export
gives them as `extras.sc3_stage_anim.springs` (`a4_parse.spring_sets`, `spring_rest`), `StageAnim` runs them on `SwingSystem` with
`stage` set and `StageWind.far`.  Checked one step on two save states each of 0102, 0130, 0137, 0202, 0250, 0257, 0564, 0578 and
0674 (`SC3_SPRING_STATES`, `tests/test_stage_anim.gd`): the worst tip lies 0.17 mm (0102), 0.01, 0.008, 0.10, 0.10, 0.10, 0.006, 0.01 and
0.07 mm from the game's [corrected 2026-12-22: checked on 0102 alone].

**0102** [C]: the "pavilion over the start points" of the earlier export was not stage geometry the game hides in a bout but local
objects drawn at the origin: e.g. block 0x22c50 (a dark lacquered panel 8.3 x 4 m, local bbox +-4.1 x +-2.0 x +-0.2) has the rest
matrix `(3, 0x18080)` = translation (0, 2.03, -7.99), its gold studs 0x23030 (0, 2.08, -8.06): a gate standing on the deck at z = -8.
With the rest matrices the start points (+-1.7, 0, 0) carry only the deck (y 0 and the -0.03 layer) and the stage shows the open deck,
the fleet, the burning ship and the dragon figurehead (`docs/samples/remake/viewer_0008_stage0102_node_matrices_before_after.png`: old
export, rest matrices close up and from above).

### 3.3 Effect object runtime: tasks, sprites, lens flare, particles, rain, wisps, falling rocks, leaf vortex, wave sheets, cherry blossoms, lightning [C code; L where marked]

Every effect object is a scheduler task. Its draw record at task `+0x50` is `{u64 ALPHA_1 (0x48 = Cs*As+Cd), u16 count +0x58, flags,
+0x5c sprite array (0x50-byte entries), +0x60 UV table (0x40-byte entries of 4 corner {u, v, q}; 0x3db9c0 = the whole texture),
+0x64 texture descriptor, +0x68 its kind}` (FUN_0010fc18 takes descriptor `i` of the record), and sc3_task_run draws it with
`table 0x392628[task flags +0xc & 0x1f]` (B03 0x392028; type 2 FUN_00110128 axis-aligned sprites, 3 0x112028, 5 FUN_00110d30, 6 FUN_001106c0 turned screen sprites (always the screen matrix
+0x460: x / y in pixels, z the depth, the corners `centre +- turned half sizes x (1, 1.1)`, no 1 / w), 9 FUN_00113388 triangle
lists, 22 FUN_001167e0 mirrored world billboards (9 vertices: corners UV corner 0, edge midpoints corners 1 / 2, centre corner 3,
so a quarter sheet shows whole; the sprite system's descriptor flags 0x4000, `motion-commands.md` 5) [C code]; also 7 0x1123a0,
8 0x1116b8, 10 0x113a20, 11 0x114a78, 12 0x114f40, 13 0x115528, 14 FUN_00115b08 (the stage), 15 FUN_00115d70 (the fighters), 16
0x116050, 17 0x1fb430 (B03 0x1faf48), 18 0x1fb0a8 (B03 0x1fabc0), 20 0x113f40, 21 0x1163b8 [C table];
FUN_0010fc48 picks the view-projection +0x448 or, for screen sprites, +0x460). A sprite entry: `+0x00 vec4 position (world, or
640 x 448 pixels), +0x10 vec4 offset, +0x20 u8 RGBA (255 = 1: the packet gets (c + 1) x 128 >> 8) or, with flag bits 6 (0x4a & 6), float RGBA (+0x2c = alpha),
+0x30 / +0x34 half width / height, +0x38 depth scale (the Z scale below), +0x3c turn, +0x40 / +0x44 scale, +0x48 u16 UV entry, +0x4a flags (bits 4..5
anchor: 0 centred), +0x4b blend, +0x4c visible`.

sc3_task_run (B03 0x128500) runs that draw only when the task does not have both 0x200 and 0x800 in its flags, and every task
takes its parent's 0x400 / 0x800 each frame [C code]: the stage's effect objects are children of STG_MDL, which carries 0x800
until its model is shown, so in a battle load they update from the stage load's case 3 (step 165) [C code, C live 2026-12-11],
and those with 0x200 draw from the frame the loading word is 3 (step 171), 3.1 "The stage's clocks in a battle load".  The
draw-type table's entries 0, 1 and 4 are empty (B03 0x392028), so a task whose flags' low 5 bits are 0 draws nothing there;
the constructors make their tasks with 0x300 (types 4, 14, 21, 22, 25, 68), 0x309 (26, 28), 0x380 (15), 0x385 (24) or 0 (0, 5, 7,
13, 18, 19, 27, 29, 32..43, 64, 65; types 2, 16 and 23 are thunks) [C code, the table B03 0x3dc868], and on two loads every task
under STG_MDL with a draw type carried 0x200: on 0324 the lens flare's sprites (0x302 x 13, 0x306) and the snow's draw child
(0x305 under the 0x380 task SnowM makes), on 0344 the rain and the wave sheets (0xb09, their children 0xb89: 0x800 STG_MDL's
then) [C capture 2026-12-23, `load_tasks0324.json` / `load_tasks0344.json`, every task under STG_MDL on every frame of two loads,
`tools/test_intro_capture.py` with `SC3_LOAD_TASKS`].  One exception, not seen: the rain (vtable 0x4bbcf8, its splashes 0x4bbd28)
and the snow's draw child (0x4bbb18) write their flags afresh in their init (FUN_002ec080: 0x309), after the scheduler copied the
parent's 0x800, so in the case-3 frame alone their draw runs under the VS picture [C code, C capture].  Nothing of it shows: with the
rain's 0x200 cleared in RAM, so that it drew on for the next frames too, a save state's picture held none of the drops that stood
in the VS camera's view (0344) [C state, 2026-12-23; the snow L, the same path].  How
the tasks without a draw type (the managers with flags 0, the lightning behind the thunks of types 2 / 23) put out what they
draw is not read [L: from the stage shown as well].  The port: StageFx's meshes hang under one node and its flares' sprites on a CanvasLayer, both
hidden from a flow bout's load start to the stage shown (`BoutViewer._fx_drawn`; the VS draw mode's cull mask hides the meshes
anyway, not the CanvasLayer), `tests/test_stage_clock.gd`.  On ten flare stages (0000 .. 0750) the load's VS camera never saw
the sun, so no flare showed during a load before either.

**The effects' depth** [C code: A10 FUN_00110d30 0x110e50 `vmulx.z vf3,vf3,vf5`, FUN_00113388 0x113724 `vmulz.z vf3,vf3,vf24`,
0x11372c `vadd.xy vf2,vf2,vf24` and 0x113828 .. 0x1138c8; C state: the twelve save states of `motion-commands.md` 5 "The strong
hit's light"]: the effects test their Z against the depth the stage and the fighters wrote (ZTST GEQUAL: the larger is nearer) and
write none.  The packed XYZF2's Z is the 24-bit field (bits 68 .. 91) of `vftoi4` of z' / w (x 16, truncated, saturated), z' = A w
+ B the projection's (`+0x454` [2][2] / [3][2]: A = -132.60104, B = 1336010.25 in all twelve states), with one of two changes:
* a draw record whose byte `+0x1f` is 0 scales it: Z = k z' / w, k = a sprite's `+0x38` (FUN_00110d30) or a triangle record's
  header `+0x28` (FUN_00113388, which also leaves the inverse of the draw's ordering table key in the header's `+0x2c`; the cherry petals read it).  In the states the hit glow's sprites (the sprite system's Sprite kind, `motion-commands.md` 5)
  carry 1.2 and show in front of what they are a little behind; the cherry petals 0.9 / 1.0 / 1.02 (below); the character select's
  smoke 1.25 / 1.15 / 1.1 by its blend 0x48 / 0x44 / 0x42 (`04-content-tables.md` 2.2.2) [C state, 2026-12-24]; the others 1.0;
* with `+0x1f` set the Z is the plain one at w less a bias (the same words): Z = A + B / (w - bias); FUN_00110d30 holds that w in
  0.08 .. 10000, FUN_00113388 does not.  The glare's strips carry 0.05, its flash 0.15 (`model.md` 5.10), the sprite system's
  streaks 0.5 (-0.5 with the emitter's flags bit 0, FUN_00207f80).
The Z is the field of `vftoi4`: past 2^24 it wraps (a 1.2 sprite at w below 0.0796 x 1.2 m, a glare strip vertex at w below
0.13 m fall behind everything), from 2^27 it saturates at the nearest, and a negative z wraps from the top (beyond the far end at
10075 m, or a streak corner nearer than its bias: at w = bias - 0.2 the Z of w 0.132).  A vertex nearer than w 0.08 or 2048 pixels from the
frame's centre has no coordinates: its sprite or its strip's triangles are not drawn (`motion-commands.md` 5 "The frame's edge").  A triangle record's header `+0x20` /
`+0x24` is added to every vertex's s / t (0x11372c).  **A sprite's corners** [C code: FUN_00110d30 0x1110b0 .. 0x111138; C
state]: the half sizes x scales x `+0x380 / w` (617.68), turned, then the screen x offsets x the context's `+0x388` (1.1) and
the y offsets x `+0x38c` (1.02667) (vf27, loaded by FUN_0010fc48), so that 617.68 x them is the projection's 679.45 / 634.15 and
a sprite keeps its world size on both axes.  **The packet** goes through 0x392490[record +0xa & 3] (`motion-commands.md` 5:
1 = the ordering table FUN_0010d868 with the key +0x38 / w, which drops a key above 12.5).  `tools/draw_records.py` rasterizes the
states' records so; the port draws them at the view depth whose plain Z is the game's field (`remake/engine/gs_depth.gd`,
`GsDepth.depth` of `k (A + B / w)` or `A + B / (w - bias)`, at least 0.08, in the vertex shader's z, Z being affine in 1 / w on
both sides), the petals, the rain, the billboards, the select's smoke and the sprite system's sprites and streaks, and the glare's strips (its
flash held as FUN_00110d30 holds it, `engine/weapon_glare.gd`); the billboards take their size in view space, which the camera
projects as the game's factors do.  The sorted sprites are ordered within each group (`FighterSprites.sort_order`), not across
groups.  **The effects' order** [C code: no constructor of a stage effect writes the task's `+0x5a`; C state: the header `+0xa` is 1 on
every stage draw of types 3, 5 and 9 in the save states, on 20 stages]: the stage's own effects go through that table as the
fighters' do, so after the stage's and the fighters' blended layers, and only the depth hides them: the port draws both at
`StageFx.EFFECT_PRIORITY` [corrected 2026-12-25: the stage's own were taken for a part of it, on priority 0, and its blended
layers covered them; `tests/test_stage_fx.gd` `_draw_order`].

**Lens flare** (type 4, FUN_0015a7b8, update FUN_0015ac70): the sun is point 0 of the record (default (0, 100, 0)), carried by the
scene's instance motion `M^-1` when there is one. The frame loop (sc3_frame) projects it (FUN_00120cc0) and, after drawing, reads
the 8 x 8 block of the z buffer around it (FUN_00164db0 -> FUN_0013bf28); FUN_00164d08 counts the texels with `z_buf - z_sun <
z_sun x 1.01` (DAT_003dd294: not nearer than the sun) / 64 = the raw visibility, 0 when the point is behind the camera (w <= 0.08)
or the block leaves (-8, 648) x (-8, 456). The controller smooths it: `v += (raw - v) / max(1, b x 60)` (b = 0: 0.05), v := 0 below
0.005 while raw = 0. Sprites (screen space, additive):
* sun (FUN_0015a340 / update FUN_0015a4e0, texture 0, draw type 6): half size `1.1 s x 448` by `s x 448`, `s` = length of row 0 of
  the record matrix (0.2 in the data; 50 / 448 when 0); hidden at v = 0; v > 0.5: alpha v, scale 1, else alpha `0.5 + 0.5 sin(v/2 +
  3/4)`, scale `0.25 + 0.75 sin(v/2)` (turns); turned by `turn + spin`: `turn -= clamp(0.3 a, -dt/4, dt/4)` with `a` the signed angle
  (turns, negative when the 2-D cross product of last / this frame's sun - centre (320, 224) is positive) and `spin += 1/5400` a frame.
* ghosts, one per point i >= 1 `{texture, k, size, 1; f1', f2'}` (FUN_00159f80 / update FUN_0015a128, draw type 2): at
  `sun + k (centre - sun)`, half size `1.1 x 224 size` by `224 size`; with d = |centre - sun|: alpha v below 50 px, 0 beyond 400,
  else `v (1 - f2 (d - 50) / 350)`; scale `s = 1` below 50, 0.3 beyond 300, else `0.3 + 0.7 (1 - (d - 50) / 250)`, then `1 - (1 - s) f1`;
  `f1, f2 = 1 - 360 f1', 1 - 360 f2'`.
* `a` > 0 (0088, 0164: 0.8) adds a smoothed screen tint `(0.133, 0.1, 0.067, 0.065) x raw x a` to DAT_003941b0 + 0xd0..0xdc; its
  consumer is the colour of command 5015's rings, which takes it back out of the picture they read (`motion-commands.md` 5 "The
  lens and the rings of 5015") [C code, 2026-12-22; corrected: "not found"]; ported (`StageFx.tint`).

**Particles** (type 19 `SnowM` / `Snow`, FUN_002e6ed0, init FUN_002e7028, update FUN_002e73c8; draw type 5 = world billboards
turned by `+0x3c`): `a` particles (texture 0, half size 1/32, colour 1, additive) kept in the world and tested in the camera frame
(engine axes x left, y up, z forward; tx / ty = the view's half extents per unit depth, 320 / focal and x 0.75). A new particle, one
under the floor (FUN_001c28d8 = the collision floor at x, z; only below y = 0.5) or one outside the box `z <= 15, |x| <= z tx + 0.1,
|y| <= z ty + 0.1` (tested when `(frame + i) & 3 == 0`) respawns on face `(counter + i) mod 5`: 0 top `((r2 - 0.5) 15, z ty + 0.05, z)`,
1 `(z tx + 0.05, -7.5 r2, z)`, 2 bottom, 3 left, 4 the far plane `(30 (r1 - 0.5) tx, 30 (r2 - 0.5) ty, 15)` with `z = 15 r1`; r1 / r2
step by 1 / a from random starts (FUN_00154d30), the velocity `(+-b/60, -b/60 +- b/120, +-b/60)` a frame. Every 4th frame a particle
with r1 < 0.5 adds `wind(p) x 0.2 r1` (FUN_001efee0, the stage wind's emitters at p) to its velocity. Alpha = min(1, the floor fade
`(y - 0.1 - floor) x 2.5`, (15 - z) / 3 beyond z = 12, z below 1); stage 23 multiplies `0.5 + 0.25 sin(frac y) + 0.25 sin(frac 2.7x)`,
stage 3 turns the sprites 0.01 a frame. a / b: 0054 / 0061 snow 15 / 0.8 and 10 / 1.2, 0310 3 / 3, 0324 50 / 3, 0400 embers 15 / 3
and 10 / -1.5 (rising), 0474 60 / 0.8.

**Rain** (type 27 `Rain`, FUN_002ec4a0 / FUN_002ec638, update FUN_002ec960; draw type 9 = 4-vertex quads): `a` drops (UV (0,0) at
`p`, (0,1) at `p + D len`, (1,*) moved by `side`), D = row 3 of the record matrix normalised, len / w = lengths of rows 1 / 0 (2.5 /
0.2..0.4), `side = (camera forward x D) w` (the constant (0, 0, 1) through the transposed view), speed `b / 60` a frame; culled
and respawned as the particles; a drop whose lower end is below 0.5 and under the floor respawns and starts a splash
(FUN_002ed638, one of 2a quads `x, z +- h` on the floor, texture 1, h = 0.1 x point 0's x (0.01 without points), h += the same a
frame, alpha 1 - 0.2 a frame (FUN_002ed728)); alpha `(15 - z) / 3` beyond 12, `z / 3` below 3. The streak texture is mostly
transparent (0344 idx 170: alpha 0.015 on average), so the rain reads as thin lines.

**Will-o'-wisps** (type 13 `Hitodama`, FUN_002e7ca0, init FUN_002e7d28, update FUN_002e8208; draw type 3; 0130: 14 points, 0592
none = no task): texture 0 is an 8 x 4 cell sheet (UV table 0x43be20). One wisp per point, half size 0.18 x 0.25, at the point plus
`x = (0.75 S_x + 0.25 S_w) A.x`, `y = (0.5 S_y + 0.5 S_w) A.y`, `z = (0.75 S_z + 0.25 S_w) A.z`, `S_k = sin(phase_k / period_k)` (turns),
`A` = 180 x the point's second vector (x, y, x); periods `(600 + 50 r) A.x`, `(420 + 30 r) A.y`, `(750 + 50 r) A.z`, `123.2 (A.x + A.y +
A.z)` (re-drawn as `(370 + 600 r) x 0.333 (sum)` when it wraps), random phases, +1 a frame. The wisp fades out (0.025 a frame) while
`dot(p - mid, camera - mid) > 0` (mid = DAT_0041a640, the midpoint of the fighters' +0x4450) and back in otherwise; alpha = fade /
1.05; row 0's cells cycle every 2 frames. Every 11 frames each lit wisp leaves a tail sprite (FUN_002e8cb0, 6 per wisp; update
FUN_002e8a68): half size 0.25 x scale 0.8, a random row 1..3, one cell per 4 frames, after 8 cells another random row at half size
and alpha with random flips (+0x4d), dead after 64 frames (`viewer_0008_stage0130_wisps.png`).

**Falling rocks** (type 21 `FallCtrl`, FUN_0015be68 / update FUN_0015c008; children `rocks` FUN_0015c118 / update FUN_0015c408, draw
type 5, ALPHA 0x44 = `(Cs - Cd) As + Cd`; 0400: 5 records x 3 points, 0414: 4 x 2): the box is the record matrix's translation and row
lengths. The controller waits a random a..b seconds, then, while every child is idle, checks the box centre in view space with y
dropped: once `cos(10..30 deg, random) <= its forward component` each point (a child, texture i) starts `n (0.8 + 0.2 r)` pieces (n =
point x, at most 20) at random places in the box, falling `point y (0.9 + 0.2 r)` m/s, half size `180 x (s.x, s.y) (0.9 + 0.2 r)`,
mirrored at random where the flags `~(int)(point z + 0.5)` allow (bit 0 / 1, random bits 0x800 / 0x200), spinning `s.z (0.8 + 0.2 r)`
turns/s either way (bit 0x100) when s.z > 0, else turned s.z. A piece fades in at 4 / s while below the box bottom and above y = 0,
out at the floor and while inside the box; when all pieces are gone the child is idle again and a new wait (and cone) is drawn.

**Leaf vortex** (type 25 `VrtxCtrl` / `VrtxPtcl`, FUN_0015d750 / update FUN_0015dca8; particles FUN_0015de90 / update FUN_0015e248,
draw type 9 triangles, ALPHA 0x44; 0270: 1 record, 3 leaves; 0386: 2 records, 6 / 3 leaves per point): the centre starts at the record
translation; every 5 s FUN_0015d988 picks a target among the 7 fan points `camera + forward (y dropped) rotated by k / 12 turn x d`
((k, d) = (+-0.75, 10), (+-0.5, 6), (+-0.25, 10), (0, 6), table 0x4c0040) that lie within 8 m of the origin; `v += -|v| 0.006 v^ +
0.4 a 0.006 (target - p)^`, `p += v dt`. The axis is the record rotation's y (FUN_00101e48 / FUN_00101638: Euler angles in turns),
sx / sy / sz the row lengths. Leaves (point i: `x` of them (200 if 0), texture i): spawned at height `sy (0.75 + 0.25 r)` and radius
`sz + (3.5 sz / 0.75 - sz) r / 2` at a random angle; each frame they turn about the axis by `speed dt / (2 pi r)` (speed = point z (0.9
+ 0.2 r)), are pulled in (`0.1 dt` outside `rout = 7.5 sx + h (4.67 sz - 7.5 sx)`, up to `0.3 dt` towards `rin = sx + h (sz - sx)`, h =
height / sy) and sink `point y (0.9 + 0.2 r) dt` down to b / 2; they tumble by Euler angles of `360 x` the second vector `x (0.5..1)`
turns/s (random signs), fade in at 0.5 / s, land (state 3) below `centre y + b / 2`, and fade out at 1 / s once within rin, slower
than 0.05 dt or 3 s after landing, then respawn. The triangle (-0.3, 0, -0.3) / (0.63, 0, -0.3) / (-0.3, 0, 0.63) x `b (0.7 + 0.5 r)`
faces the velocity smoothed by 0.2 a frame, turned by the tumble; it fades from 2.5 to 1 m before the camera, hidden nearer.

**Wave sheets** (type 28, FUN_00287ec0, init FUN_002873a0, update FUN_002879c0, draw test FUN_00287db8; draw type 9, ALPHA 0x44;
0344: 4 records about the ship): a half disc of 7 vertices in the x-z plane of the record frame (rows normalised, FUN_001023a8): rim
`(0, 0, -h)`, `(0.707 w, 0, -0.707 h)`, `(w, 0, 0)`, `(0.707 w, 0, 0.707 h)`, `(0, 0, h)` about the centre (drawn twice in the strip), alpha
only at the centre. Every b seconds (first after `a`) it restarts: growth rates = (row 0 / row 2 length) / point0.x x (0.75 + 0.75 r),
alpha point0.z; until t = point0.x w and h grow, then h at half rate while the frame's translation drops `4.9 (t - point0.x)^2` and the
alpha falls by 1 / point0.y a second; UVs repeat point2 (x, y) times (in TEX0 units x 2^tw / w) and scroll by point1 x that a second
(`modff`), the scroll damped by 5 % a frame after the rise. The frame follows the instance motion (`M^-1 x`); drawn only while
`dot(camera forward, normalize(position)) >= 0.1` (`viewer_0008_stage0344_rain_wave_sheets.png`, with the rain).

**Cherry blossoms** (type 0 `Kuroko` spawning `Sakura` petals, FUN_00164ba0 / init FUN_00164220 / update FUN_001647f8; petals
FUN_00162fa0, init FUN_00163260, update FUN_00163478, draw 0x163ba0; shadows `Kuro` FUN_00163be8 / FUN_00163d18 / FUN_00163e58; draw
type 9 triangles, ALPHA 0x44; 0358: a = 32, b = 150, 3 point pairs before the last two points; 0508: 48 / 64, its two points alone)
[C code, B03; C capture, 2026-12-25: `petals_0358.json` / `petals_0508.json` of `tools/petal_capture.py`, every petal and shadow a
step at a time, "Checked" below].  The points are (centre, extents) pairs; the last two also give the keep-out box, so 0508's one
pair serves both.

*The spawner.*  In the load every pair gets its share of `b / points` warm petals, then of `a / points` lasting ones (points: those
before the last two; integers; 0358: 75 + 40; 0508: none), at `centre + (sin t, cos t, sin u) x extents` (Park-Miller).  The warm
ones cast no shadow and end after their fifth airborne update once the battle phase is no longer 0, 6 or 7: they fall behind the
round's start alone.  Then, a frame after an update that armed it, one petal starts at `centre + (sin t, cos t, |sin u|) x extents`
(TT800) of a random pair whose centre lies ahead of the drawn view (its direction's view z above 0.8; the last of 4 tries
otherwise; FUN_00163fd0); an update arms it with p = 0.33 (MT) while petals + shadows + half the shadows of the frame before
stay under `a`.

*A petal*: the triangle (-0.03, 0, -0.03) / (0.063, 0, -0.03) / (-0.03, 0, 0.063); it starts with the wind as velocity, Euler
angles (the matrix Rz Ry Rx) and rates `(r + 0.5) x (0.436, 0.064, 0.332)` turns, fall `-(r - 0.1) / 30`, drag `k = 0.5 r`.  Each
frame: wind `w` (FUN_001efee0) x 1.5 (y x 2.25 when rising) in the air, on the floor `(x / 4, e_y |w| + |w|, z / 4)` (y 0 below
0.02) with `k := (k + 1) / 2`; `v = lerp(v, w (2 |n . w^| + 0.1), k / 4 where z < 0.75 else k)` (n = row 1 of its last matrix);
`fall = clamp(fall - g (0.765 - |n.y|), -0.0317, 0)`, g = 0.0523 rising / 0.1275 falling; `p += (v.x, v.y + fall, v.z)`, then the
keep-out box.  Floor 0.0225 inside the ring box (+-11.7 x +-8.6), -8 outside.  Down to 0.05 m below the floor it lands: velocities
0, the angles x / z / 4, y on by its rate / 100, 4 frames of ground state (after a lift the angles run at 1/100 and the clock
stands until it is over); deeper it backs out of its step, the fall / 4.  In the air the angles advance by `rate (64 |v| + 0.125)
(0.5 + 0.5 |n.y|)` and the alpha rises by 1/60 to 1 (falls below y = -1).
*The keep-out box* (FUN_00163058): outside the ring box four posts of 0.5 m, at the larger or smaller |x| of the last two points (by |x|
above 8 or not) and their larger |z|, push a petal out x 1.125; inside, above the smaller y, it comes out of the nearest wall (+-8.7 in
z; +-11.8 in x only above the larger y).

*The fades go by the depth its last draw left*: FUN_00113388 writes the inverse of a draw's ordering table key into the header's
`+0x2c` (the task's `+0x7c`): `(sum of w - 1) / (n - 1) + Z scale` over the n vertices with GS coordinates, both sums starting at
-1, so about 1.5 w + 0.5 for a whole triangle; the largest float for one vertex, -1 for none; 0 before the first draw.  A lying
petal fades by 1/60 a frame while that depth is below 4.5 (nearer than 2.7 m to the drawn view, or off its frame), while its
alpha is above 0.95 or while it lies more than 7 m from the cameras' weighted eye (FUN_00135ea0).  Else the alpha goes to 0.95 and
its clock runs by 1 + MT a frame: from 120 on it fades by 1/360.  The EE's sums leave the alpha a hair off 0.95, so it steps up and
down by 1/60 and the clock runs every other frame: about 160 frames.  A lasting petal in the air fades above a depth of 100.  The
draw's alpha is `alpha x clamp(depth, 0, 1)`: 0 in the first frame on the picture.

*A shadow* starts within 1 m of the floor and ends above 2 m or with its petal: the triangle (-0.042, 0, -0.042) / (0.075, 0,
-0.042) / (-0.042, 0, 0.075) through the petal's matrix, thrown onto its floor along the light, alpha = petal alpha x light share x
min(depth, 1).  The light (Kuroko's +0x80, +0xc8): the shadow direction `+0x710` and share `+0x151c` of the evaluator's channel 1 or
2 of the fighter whose model is drawn, halfway and the shares' sum with both, channel 0 with none, the share x 0.7 in 0 .. 1; without lights
(0, -1, 0) and 0.35.  It is the evaluator of the frame before (its update comes after the stage's tasks).

*The colours*: PRIM has no IIP, so a triangle is flat in its last vertex' colour: the petals 1.2, the shadows (0.05, 0.02, 0.05), dark
[corrected 2026-12-25: the port drew the shadows as light as the petals].  **The petals' Z scale** (header `+0x28`, "The effects' depth"
above): 0.98 at the start, then every airborne frame 1.02 within 1 m of the floor, 0.9 above y = 5, else 1.0; a landed petal keeps its
last; the shadows 1.02.

Port: `remake/engine/petals.gd` (`Petals`), stepped by `StageFx`.  *Checked* (`remake/tests/test_petals.gd` with `SC3_PETAL_CAPTURE`):
two attract bouts from their load to their fight, `petals_0358.json` and `petals_0508.json`: all 45,005 steps of a petal between
two frames (wind, speed, fall, floor, alpha, Z scale, angles, landing, depth), the 1,929 of a shadow, the light and the spawner of
1,232 frames and the places of the 95 petals that started in them equal the game [C capture, 2026-12-25].
*On the picture* [C state, 2026-12-25]: a petal is small, 13 .. 32 m away and a few pixels.  In the save state `p0358b` (a fight on
0358, `petal_capture.py state`) three packets of the picture's frame fall inside it; the port's petals, drawn from those packets on its own
stage (`tests/render_state.gd`, the variant `petals`), add 1,200 and 1,762 levels around the two in front of the painted wall,
the game 1,316 and 1,750, and both show nothing of the third, behind it (`tools/test_petal_capture.py` with `SC3_PETAL_STATES`).
The first of the two was missing in the port until its stage effects drew after the stage's blended layers ("The effects' order"
above); on 0508 (`p0508`) one petal stands on the same pixel in both, under the stage's glow.
The modes 10 / 0x10, in which the game never sets the box and the pair, are left out (the arcade does not run them).

Port (`remake/engine/stage_fx.gd`, `extras.sc3_stage_fx`, `viewer_0008_stage0216_lens_flare.png`; particles, rain, wisps, rocks and
leaves on the bout's generators; the effects' depth `GsDepth`): the controllers and sprites as
above on a CanvasLayer scaled from 640 x 448; the visibility comes from an 8 x 8 SubViewport aimed at the same block of the view with
its far plane at the sun's view depth / 2.01 (the z test for z proportional to 1 / depth [L]), last frame's image like the game.

**Flip-book strips** (type 26, 0116: 8 records in 4 groups) [C code; L for the draw details]: the constructor FUN_00288c00 creates
the manager once (FUN_00287f20 -> FUN_00288008, DAT_0046836c, vtable 0x4b5230) and a strip task below it (draw type 9, priority 10,
vtable 0x4b5260). Init FUN_00288588: n = (np - 1) / 2 vertices (at least 2, the record needs np > 3 and a texture), point 0 = (columns,
rows, frames a second), then per vertex a position point and a point (u, v, alpha) with u / v in cell units (stored as u / columns,
v / rows; the first two vertices carry the strip-start flag); with np > 2n + 1 the last point is a sound point. `a` = group id
(below 16), `b` = interval in seconds. Joining (FUN_002880a0, at most 64 strips): the first strip of a group sets its timer to
`b (0.25 + 0.15 r)` and arms it, a later one with a larger `b` raises the group's interval and redraws the timer; every strip adds
its vertex centroid to the mean whose direction is +0xb0. Manager update FUN_00288320 per group: count the timer down by dt; at 0,
if armed, start every strip of the group (+0x6e = 1; FUN_0027c460 sound 0xce at the sound point of every strip that has one,
+0xa4 / +0xb0, played by the port) and disarm; once none of them
plays, re-arm and wait `b (0.75 + 0.5 r)`. Strip update FUN_00288a68 while playing: `t += dt`; when `t >= frame x (1 / fps)` the
frame count and the column step (wrapping into the next row); after the last row the strip stops, rewinds and sets frame = 0
(the first play starts with frame 1). The cell offset `(column / columns, row / rows)` is the draw record's UV offset. Alpha
(FUN_002884a8 / FUN_00288b48): every vertex's alpha x the factor from `d` = (camera forward x, 0, z) . the mean direction:
1 for d >= 0, `2 d + 1` down to -0.5, then 0. ALPHA 0x44. On 0116 the 4-vertex strips cover the paintings and the 6-vertex strips
the shelves beside them (`docs/samples/remake/viewer_0008_stage0116_flipbooks.png`); the groups wait 6 / 7 / 9 / 8 s.

**Lightning** (types 2 / 23, FUN_00159dc8 with flag 0 / 1; 0344: one type 2 and two type 23 records, 0592: three type 2) [C code;
L where marked]. The constructor creates, once per stage, the sound task `LgtSE` (FUN_00159480, update FUN_001594c0), the controller
`LgtSuper` (FUN_00157188, update FUN_001571e0) and the light task `LgtLight` (FUN_00159780, priority 1000), and per record an `LgtCtrl`
(FUN_00157740 / init FUN_001579c8, update FUN_00158328) below the controller (at most 8; each holds a 0x500-byte buffer of five
4-vertex cloud quads copied from the template 0x3db7c0). Frame counts below use 60 frames a second (DAT_0039955f) and dt = DAT_0039956c.
* Record: point 0 = the cloud point (the bolt's start height; without points (0, 30, 80) and the target (0, 0, 80)); its second
  vector x / y = the elevation / yaw (turns) `LgtLight` gives its lights, z = 0 enables it (FUN_00157740; without points
  1/24 / 1/9 and off; on 0592 the near records hold (1/24, 1/9, 0), the far ones z = 1/360) [C code + capture]. Type 2 strikes points 1..np-1, type 23 points
  2..np-1 and keeps point 1 as the control point. `a` = bolt step (0.5 when 0), `b` = branch budget (100), row lengths: 0 = bolt
  width (1), 2 / 1 = cloud width / height (70 / 40); `(int)` translation x = 1 marks a near record. The target pick (FUN_00157b58):
  `r = rand % (3 cnt) + 3`, retried up to 10 times while equal to the last r, index `np - r / 3`.
* Controller: state 0 counts 2 a frame until past 360, so the first strike comes on frame 182, at the first near record (index 0
  if none). Then a roll (state 2, `rand % 140`): below 80 a strike (state 3: every record's delay := 0xffff, the round byte + 1
  (on 255: round 1, records at 255 -> 1, others 0), from a random start the first record whose round byte is below the round
  gets round + 1 and the delay `(int)(240 r)`; state 4 counts frames and strikes the records whose delay has come), below 120
  distant thunder only (state 6 / 7: after `(int)(240 r)` frames `LgtSE` flag 4, the next roll 180 frames later), else a pause
  of 180 frames. After a strike it waits for every striking record to finish, then until 240 frames (at least 60 more) have
  passed since the strike. It also sets the build budget: 5 bolt build steps a frame for all bolts (FUN_001576c0).
* Strike (record state 1): target T (type 23: `(T - P1) x M` with M the world matrix (node stream op 6) the model table +0x40
  names at index `(int)(P1.second.x x 360 + 0.5)`, below its count, model version above 9003; 0344: two bobbing ships), start
  `S = T + (P0 - T)(0.4 + 0.3 r)` with S.y = P0.y; a bolt `Lghtning` (FUN_00156c18, init FUN_00156cc8, update FUN_00156e90, draw
  hook FUN_001570f0) from S to T and the clouds. Each bolt has `n = (uint)(2 |T - S| / a)` point slots (none below 3) and is built
  in three steps of one budget token each: the points (FUN_00156330: from both ends in turn, the next point `a` from the front
  along the direction to the other front turned by `-1/8..1/8` turn about `((mid - camera) x d) x d`, until the fronts are within
  2a or the slots are used; the end side is then moved down after the start side), the triangle strip (FUN_00156618: per point
  the pair `p +- (n_i + n_(i-1)) w/4` with `n_i` = unit `(p_i - camera) x (p_(i+1) - p_i)`, UV u = 0 / 1 across, v alternating
  0 / 1 along; the main bolt ends wide, a branch narrows by 0.8 a point after its first third (to w / 4) and ends in its tip), and
  the branches (FUN_00156968: at the points of the first two thirds where the bend between the segments exceeds 1/9 turn and
  `cos x (7 + 3 r)` is below the remaining budget B, a branch bolt of the same step and width from the point along the incoming
  direction, `|p - T| (0.3 + 0.3 r)` long, with budget `B x bend` and brightness `x B / B0`; every bend spends `B *= 1 - bend`).
  The bolts are shown once every bolt of the record is built (record counters +0x74 / +0x78); alpha = flash x brightness
  (draw type 9 triangle strips, texture 0, ALPHA 0x48).
* Clouds `LgtCloud` (FUN_00157bf0 / FUN_00158c20, init FUN_00158d20, update FUN_00158e40, draw hook FUN_00158e80): `(rand & 3) + 3`
  quads in the plane facing the camera at P0 (rows `up x v`, `v x row 0`, v = unit P0 - camera), apparent height
  `h = |(W cos e, H sin e)|` with `e = 1/4 - acos(v.x^2 + v.z^2) / 2 pi` turns; the first at `((r - 0.5) W/2, (r - 0.5) h/2)`, size
  `(W, h)(0.9 + 0.2 r) 1.4`, brightness 1, the others offset further by `(0.6 W, 0.4 h)` x an unused direction of the table 0x4bfee0,
  size `(W, h)(0.9 + 0.2 r)`, brightness `0.7 + 0.2 r`; random flips of both axes; texture 1, alpha = flash x brightness. The
  sixth quad of a 6-cloud strike writes past the 5-slot buffer (a game bug; the port draws it).
* Flash (record states 2..4): once the bolts are built, a near record adds the glow `Spark` (FUN_00159248, draw type 3, texture
  2, half size (4, 3.2), at T - (0, 1.152, 0), alpha flash / 2, at most 180 frames) and `2 + rand % 3` sparks `bit` to each side
  (FUN_00158f00 / update FUN_001591b8, draw type 5, texture 2): direction (T.x, 0, T.z)^ turned about y by `1/2 -+ (1/3 + 2r/3)/4`
  turn, speed `(0.8 + 0.4 r) 6 dt` a frame, gravity `(0.7 + 3 r) 0.1 dt`, spin `dt / 2` turn a frame (against the x sign), alpha
  x 0.95 a frame (gone below 0.01), half size `(0.9 + 0.2 r) 0.15`; they belong to the controller and outlive the strike. Then 9
  frames of flash `(k + 1) / 2` (k = rand & 3), flash 2, and every frame `flash *= 0.85` (0 below 0.01), doubled with chance
  `(1 - t / 60) 0.05` (at most 2); `LgtSE` gets flag 1 (near) or 2 every frame of the decay. At flash 0 the record ends its
  children (bolts, clouds, glow), the controller's count drops and the record idles.
* Weight words (type 23, every frame): the indices `round(P1.second.y x 360)` and `round(P1.second.z x 360)` (half away from zero)
  of the model table +0x44 (version above 9004) get the flash, or `max(0, 1 - flash / 2)` for a negative value; 0344 writes
  0x1448 / 0x1450 (record 1) and 0x144c (record 2), operands of its node programs.  The event command 4040 (`SET_STAGE_WEIGHT`,
  index and half value) writes an entry of the same list, and 4050 one of the running fighter's weapon file (`motion-commands.md` 3)
  [C code; only the a3 scenes and one KH11 pack call them].
* `LgtLight` (FUN_00159780 init, update FUN_001598f0 + FUN_00159990, end FUN_00159c48) [C code; C capture
  `work/captures/light_lightning0592.json`, `tools/light_capture.py --force 35`: 1,449 steps, 0 mismatches]. It holds the
  background's directional lights of groups 0 (A) and 1 (B) (kind 2 on channel 0, FUN_001597b8: the first of the kind and group,
  saving its HSV and angles) and the fighters' view light C (kind 9 on channel 1). Every frame it takes A off channel 0 and,
  unless the task flashes, C and its kind-10 partner off channels 1 / 2; B shows its own colour with value x the level. An
  enabled LgtCtrl writes in its flash states the record's angles (task +0xa0 / +0xa4), task +0x50 = 0 and +0xa8 = flash / 2
  (0 when the flash ends); then B takes A's colour (value x level) and the record's angles, and C joins channels 1 / 2 with
  those angles and its value x level. The level (+0xac; FUN_001598f0) is +0xa8 / 2 while +0xa8 is set; after it the task
  counts 4 frames before +0x50 returns to 1, and the level rises by dt (1/60 a drawn frame) up to 1, also from 0 when the stage
  starts. On 0592 A is (2.75, 0.45, 3.0) and B (0.08, 0.18, 0.1): the background's second light is almost off between strikes
  and a bright blue-white from the strike's direction during them. Ported: `StageLights.lgt_*`, fed by `StageFx` (`lights`).
* `LgtSE` (FUN_00159480 / FUN_001594c0) [C code]: requests (FUN_001594a0) set bits of +0x54 only while the state +0x50 is 0;
  LgtCtrl asks every frame of its state 4 (bit 1 for a near record +0x68 != 0, else 2), LgtSuper's state 7 once (bit 4). Idle,
  it takes them (bit 1: state 1; bit 2: state 2 with the wait `2 fps (0.4 r + 0.6)`; bit 4: state 4 with wait 0) and clears
  +0x54; then the counter +0x58 counts up: state 1 plays 0xca and waits `2 fps (0.2 r + 0.1)` in state 4, state 2 waits and then
  (state 3) plays 0xcc and rests `3 fps (0.2 r + 0.2)` in state 5, state 4 plays 0xce after its wait and rests `2 fps (0.4 r +
  0.8)` (fps = DAT_0039955f = 60; 12..36, 72..120, 36..72, 96..144 frames). Every sound sounds at (0, 10, 100) through FUN_0027c460.
  The whole update is skipped with DAT_00419d1c set or in the scenes 6, 0xd, 10, 0x24 (DAT_0041ad08) unless DAT_0055bd63 is set
  (FUN_002780f0, the gate of every stage sound; corrected 2026-11-23: earlier "the game modes", `05` 5.1). Its task is created before LgtSuper's, so it takes a request the frame after
  [C code, 2026-12-25: `sc3_task_create` puts a child behind its parent's last one]. Ported (`StageFx.lgt_se_step`; the gate closed,
  `StageFx.muted`, keeps the requests and the counter; corrected 2026-12-25: "the gate not modelled"); 0592's bank holds silent 56-sample entries at 0xca / 0xcc / 0xce, 0344's only 0xca is a real sound.
  The engine's
  random generator (FUN_001549d8 / FUN_00155078) is the port's shared one (`GameRng`, `StageFx.share`).  A task made during
  a frame runs its first update in that frame when it stands behind its maker in the list (`sc3_task_run`), so the bolts and their
  branches are there in the strike's own frame [C code, 2026-12-25; corrected: the port started them the frame after].

**Meteor strike** (type 22, FUN_0016b4c8 / update FUN_0016b710; 0324, 0331) [C code; C capture
`work/captures/light_meteor0324.json` (`tools/light_capture.py --force 18 --tasks 0x4b2490,0x4b2430,0x4b2460`): 270 clean steps,
24 of them in a flash, 0 mismatches within 1e-3 (the game's sin / exp / ln approximations); ported: `StageFx.meteor_update`,
`StageLights.meteo_*`]. Six points at +0x110
(defaults ((285, 250, 215), (0.106, 0.858, 2.279), (4, 0.5, 1), (0.267, 0.95, 4.852), (18, 1, 1), (4, 0.05, 0)), replaced by the
record's), `a` / `b` (+0x100 / +0x104; 2.5 / 0.3 when not positive) seconds; FUN_0016b448: thresholds +0x6c / +0x70 / +0x74 =
point 0 x / y / z / 360, rates +0x7c = 1 / 60a and +0x84 = 1 / 60b a frame. Every frame (models above version 9003) the meteor is
the translation of the model table +0x40 entry 0 (a world matrix the stage animation flies); the heading +0x90 = atan2(z, x) and
+0x8c = the elevation of its previous position (turns, the heading in 0..1). State +0x88: 0 until the heading falls below +0x70,
1 (the position smoothed 3/4 towards the previous one) until it falls below +0x74, then 2: flash +0x64 = 1 and sound 0xce (stage
sound slot 3 follows the meteor x 0.018, slot 2 random points; the strike's sound sounds at DAT_004c02a0 = (-12, -0.5, -14), played by
the port, the slots are not). The flash falls by 1 / 60a a frame times DAT_00399570, the frames the game counted since its last update (1, 2 when it lags;
B03 0x398f70) [C capture]; at 0 the meteor resets
(state 0, heading 0.999) with its light level +0x5c = 0, which then rises by 1 / 60b a frame to +0x68 = 1 (+0x5c = 1 while the
flash runs). On 0324 the meteor passes every 30 s (the stage animation's loop): it arms at heading 235 / 360, strikes at
215 / 360 and resets to 0.912. `MeteoSun` runs after the meteor in the frame and sees its new state (task vtable 0x4b2430: init FUN_0016ab30, update FUN_0016ac80, per light FUN_0016af88) holds the first
kind-9 light of channel 0 and of channel 1 (FUN_0016ab78, saving HSV and angles; the yaw kept above 0) with two parameter blocks
(FUN_0016a9e8: target HSV = points 1 / 3, max blend = point 2 / 4 z, swing = point 2 / 4 x / 360 and y, wobble rate = (1 / point
5 x) x DAT_00399570 and depth point 5 y; the random phases from the MRG, taus88, TT800 and Park-Miller generators); while it
holds both lights and has no child task (+0x30 = 0) it adds for each an AMBIENT copy as a child (task vtable 0x4b2460, FUN_0016a978:
the channel's kind-5 light copied as a dark light (+0xd = 1, +0x34 = 0x40, +0x4a = 1) into the task's own light object (+0x70),
value x the block's blend, so the ambient falls as the meteor comes; every update links that light again when it is off its
channels, `(+0x78 & mask) == 0` -> FUN_00144c98) [C capture: 1,306 checks; C code]. Per
frame and light: while the heading is past point 0 x / 360 or after a strike, the saved colour with value x the meteor's level,
the saved elevation, a small random yaw wobble; while the meteor approaches, t = (+0x6c - heading) / (+0x6c - +0x74) (clamped to
the max) blends the HSV towards the target (FUN_0011b8e0) and the elevation towards the meteor's, and during the flash random
swings raise the saturation and scale the value by `sin(flash / 4)^0.765`; the yaw follows the meteor within 1/36 turn. With
point 5 z != 0 the background's level factor +0x10c takes `1 + point 5 z` (FUN_00144630; 0 on 0324).

*MeteoSun's slots and children* [C code, FUN_0016ac80 / FUN_0016ab78 / FUN_0016ac50 / FUN_00129118 / FUN_00128ed8 / FUN_0016a948,
the stage load FUN_001e9d38 [B03 0x1e9850], the light loader FUN_0022bbc0 / FUN_0022b690 / FUN_0022b6e0 [B03 0x22b6d8 / 0x22b1a8 /
0x22b1f8]; C capture
`light_meteor0324.json` frame 0 for the pool; 2026-12-10; corrected: earlier "the copies once", and the port ended MeteoSun on a lost
light and ran it from the bout's start]. A slot (+0x54 for the mask 0x80000001, +0x58 for 0x80000002) that is 0 searches
(FUN_0016ab78); one that holds a light is only checked (FUN_0016ac50: kept while the light object is on a list, +0x1c != 0, and of
kind 9, else 0), so a light lost in a frame is searched for in the next. Without both lights the task ends its children, not
itself (FUN_00129118(task, 0): FUN_00128ed8 on each child, which runs its exit at once, FUN_0016a948 = FUN_00144f48 taking the
copy's light off the list, and lowers +0x30), and still runs FUN_0016af88 on the light it holds and the level factor; with both
lights and +0x30 = 0 it makes the copies anew. The held lights are objects of the light pool: every table load
(FUN_0022bbc0) resets the list (FUN_00144a58: each listed light loses its channel bits +0x8, its byte +0xc and
its ring +0x1c), rebuilds the pool's free list in order (FUN_0022b690: 31 objects of 0xf0 bytes at B03 0x449ed0) and allocates the
records last first (FUN_0022b6e0), so the same table loaded again puts the same lights at the same addresses: the slots stay, with
their saved colours and angles. On 0324 the pool holds (with the channel bits +0x8) 0 / 1 kind 5 (1 / 6), 2 / 3 kind 4 (1 / 6), 4 .. 6 kind 1
(1, 2, 4), 7 / 8 kind 2 (1), 9 .. 12 kind 7 (6), 13 / 14 kind 9 / 10 (6), 15 / 16 kind 9 / 10 (1); MeteoSun holds 15 (+0x54) and 13
(+0x58), its copies' lights carry the bits 1 and 6, +0x30 = 2. MeteoSun is the meteor's child task (FUN_0016b4c8: `sc3_task_create(current,
0x300, ...)` with vtable 0x4b2430; flash +0x64 = 0, level +0x5c = 0, target +0x68 = 1), and the meteor is made with the stage's
other node-record tasks by FUN_00117318 in the stage load's case 3, right before FUN_001e9c88 [B03 0x1e97a0] loads the stage's light table: in a
bout's battle load at the loading task's word 2 (its step 165 of the load's 172 [C capture, `03` 2.4.1]), after the VS set-up's table (`03` 2.4.1), so it
never sees the VS table; the load's end loads the stage's table again (the slots stay, the copies link again). The lightning's
LgtLight is born there too. The port's `load_table` places a kind-9 record's kind-10 partner before it in its light array, where
the game's pool holds the kind-9 light first (0324: the port's slots 16 / 14 for the game's 15 / 13); one table always gives the
same indices, so the slots stay the same way [port: `StageLights.meteo_step` (the copies `StageLights.Copy`), `StageLights.reset`,
`StageFx.stage_in`, `BattleLoad.stage_in`, `BoutViewer._stage_in`; `tests/test_meteor_load.gd`].

**Stage sounds** (the loop voices, the sound slots and type 68 `StgSnd`; 2026-10-19) [C code; L where marked]:
* Loop voices: the static table at 0x45f9f0 (B03 0x45f3f0) holds per stage id (`DAT_00419c8c & 0x1f`, 0x170 bytes) 8 slot
  positions (+0x00), 8 directions (+0x80, zero in every row), up to 8 u16 stage-bank entries (+0x100, ended by 0xd6), s16 modes
  (+0x112), floats A (+0x124) and B (+0x144); rows 0..25 are filled (`StageSound.LOOPS`). At the stage start FUN_0027c690 keys on
  every entry of the list on its voice (bank 3, volume 1, pitch 1, pan 0; looping entries loop) and ramps the bus 11 and its
  word from 0 to 0.9 over 120 frames (FUN_00273a80; the entries' PHDp bus byte +0x10 is 11: the loops' bus, [C], `05` 5.1 "The
  buses and sliders", 2026-11-24; corrected: earlier "the mixer group 0xb [L]"), the battle load's end calling it. Every frame
  (not in game mode 0x2d) FUN_00279958 sets voice i's pan from slot i (x the instance motion +0x414) as FUN_0027c460 does (05
  5.3) and its volume by its mode: 0 `A x` the bus 11's word DAT_00464ab0 (0.9, from 0 during the ramp), 1 `(B + A x DAT_00464ae4) x 0.01 when a direction component and the camera's look-at point disagree in
  sign, else 1` (DAT_00464ae4 = 0 and no writer found: B), 2 `B + A / |slot - look-at point|`, 4 A with pan 0x7f, others 0;
  clamped to 1. Typical rows: mode-0 0xbe (an ambience at 0.9) and mode-1 0xc0 (silent unless B, 0.3 on stages 4 / 6), mode-2
  point sources (stage 18 = 0324: 0xca / 0xcc at 10 / 15 over the distance, at the slots the meteor moves).
* Sound slots: FUN_0027c898(stage, slot) = the row's slot `slot` (0x10 bytes). The meteor (FUN_0016b710) puts slot 3 at its
  flight x 0.018 and moves slot 2 along random segments from (25 + 10r, 5 + 10r, 5r - 15) to (-20 - 10r, 10r - 15, 5r - 17)
  at `1 / (6 + 4r)` a second (FUN_00154d30, a new one when the progress +0xd0 is back at 0, which happens past 1); the bats put
  slot 3 at a bat that holds a pool-1 slot (3.1 "Bats"); the type-68 objects below.
* `StgSnd` (type 68: FUN_0015eca8 creates the single task DAT_003dcdf0, FUN_0015ed60 adds a record's entries, at most 8; update
  FUN_0015f238): `a` = mode, `b` = the sound 0xca + 2 b (DAT_004c0088, modes 0..2) or the slot (modes 3 / 4). Modes 0..2 make one
  entry per point, its second vector x 360 (when x or y < -0.001: x + 180, 180 - y, z - 180):
  - 0 (0000, 0040, 0088, 0270, 0372): the timer starts at y and plays the sound every x seconds at model matrix z (the model
    table +0x40, as the lightning reads it) or, for z = 0, at the point (x the instance motion); it restarts at 0 when the record's
    position x != 0, else keeps the excess.
  - 1 (0236): model matrix x's Euler angles (FUN_00101e48) and its translation y are compared with the last frame's; bits
    2c / 2c + 1 = component c rose / fell; the entry plays when a flag bit (second y) is set, its partner (bit ^ 1) was set last
    frame and it is set now (a reversal), at model matrix z or the point.
  - 2 (0074): the entry's point (or model matrix z) in view space (DAT_00398a08 + 0x44c) at distance d from the eye gives
    v = 1 within x, `1 - (d - x) / (y - x)` up to y, 0 beyond; the largest v of the frame sets the music level `0.4 v + 0.3`
    (FUN_0027a0b8 -> FUN_00273840; 0 at the task's end); not modelled: `StageSound` does not set the port's music level.
  - 3 (0310): the slot takes the point nearest the eye (FUN_00135d60 x the motion inverse +0x418) every frame.
  - 4 (0428): with point 2 = (x, y, z), the slot moves from point 0 to point 1 by `s(t)` (FUN_00103080), t from z, +dt a frame,
    back by x (to 0 when the position x != 0): `t / (x - y/2)` for t < (x - y) / 2, `1 - (x - t) / (x - y/2)` in the last
    (x - y) / 2, else the two parabolas meeting at s = 0.5 in the middle (k = 1 / (x - y/2) / (y/2): `t k' - k/2 (t - r)^2` and
    `k/2 (t - x/2)^2 + 0.5`).
Ported: `engine/stage_sound.gd` (`StageSound`: the table, `start`, `mix`, `step` for modes 0 / 1 / 3 / 4, `meteor_slots`), the
viewer keys the voices on where FUN_0027c690 runs: a flow's bout at the battle load's end and the demonstration's phase 0x14 frame 0
(`RoundFlow.loops_start`, `on_loops`), a bout without a flow at the stage's load, a continue (no load) at its start without the ramp
(AudioStreamPlayer3D without distance attenuation at the slot, Godot panning [L]; corrected 2026-12-10: the flow's bouts keyed them
at the stage's load, a frame of them heard over the VS screen at the bus's last level) and drains the
objects' one-shots through `SoundSE.positional`; the Euler order of mode 1 is Godot's XYZ [L] (a reversal is found in any).

## 4. Draw command stream [C for ops 1, 2, 3, 4, 6, 8, 9, 0xb, 0xc; L for the rest]

The end of the table area `[.., w18)` is a stream of small commands: `u8 op, u8 size (bytes, incl. header), u16 arg, payload`.
The game walks it every frame in `FUN_001088e0` (A10; handlers in 4.1); at load time `FUN_00148e48` -> `FUN_00149858` (attribute type 0x0b) ->
`FUN_0014abc8` relocates its pointers (and `FUN_0014b008` undoes it).

| op | size | payload | meaning |
|---:|---:|---|---|
| 0x04 | 8 | `u32 ptr` | start of an object block; `ptr` = start of the next block (linked list) [C] |
| 0x06 | 0x14 | `f32 x, y, z, r` | bounding sphere of the block: if it is outside the view (VU0 clip test) the walker jumps to the `ptr` of the last op 4 [C] |
| 0x0b | 8.. | arg bytes `flags, mode` + u16 indices (arg 0x8106) | loads VU1 constants for the following draws (`FUN_00109100`): light colours / directions, ambient, fog, from per-object tables selected by the flag bits (`root-a4.md` 4.1, the fog 4.2) [C] |
| **0x03** | 0x14 | `u32 desc, u32 desc, f32 f0, f32 f1` (arg 0x0601) | **bind texture**: `desc` = absolute offset of a 80-byte texture descriptor inside the pack (`w9 + (B[i] & ~0xf)`; the two pointers are equal); arg byte 3 = its quad-word count (6 = GIFtag + 5 registers, 7 with MIPTBP1), sent with the next draws; when arg byte 2 != 0 the floats go to the VU1 UV scale (`0x700002a0/a4`) [C]. `f0, f1` = **UV scale in units of the TEX0 size** (`tw = th = 10`, the 1024 placeholder, for most textures), see 4.1 [C] |
| 0x09 | 8 | `u32 ptr` | **UV offset** := the float pair at `ptr` (`FUN_00108db0`; 759 commands): the offset an op 8 of the stage's **UV table** stored, see "UV offset" below [C code + data; corrected 2026-12-22: "every pair (0, 0) in the files, no writer found"] |
| 0x01 | 4 | - (arg 0x0085 / 0x00a0) | **selects the VU1 micro-program** for the following draws: arg byte 2 bits 0-3 index, 0x80 +6 entries, 0x20 / 0x40 choose one of the tables at `0x392180 / 0x3921b0 / 0x3921e0 / 0x392210` (`FUN_00109528` / `FUN_001095b0`) [C] |
| **0x02** | 0x18 | `f32 x,y,z,r` (bounding sphere of the packet), `u32 packet_ptr` | **draw one vertex packet** (`FUN_00109640` / `FUN_00109820`: sphere cull, then a DMA `ref` of the bound descriptor + the packet); `arg` = quad-word count related to the packet (the value of the packet's NLOOP times 1.9..2.6) [C for the pointer]; in the fighters' section 2 (mode 6 of the tuple `(5)`) the packet is drawn on the EE, one triangle at a time into the effects' ordering table (`model.md` 2.2 "Section 2") [C code] |
| 0x08 | 0x14..0x1c | arg byte 2 = mode, byte 3 = columns, byte 7 = store the offset behind the op's own floats instead (set in the UV tables, below) [corrected 2026-12-22: "0 in all data"]; floats from `+8` | **UV animation** (`FUN_00108bc8`, 1,976 commands in the blocks, 759 in the UV tables): hands the **UV offset** of this frame to the block's draws, then steps its floats by dt. Mode 0 (1,332, size 0x18) scroll `{u, v, du, dv}`: offset `(u, v)`, `u += du dt`, `v += dv dt`; mode 1 (496, size 0x14) sprite sheet `{t, n, speed}`: offset = cell `((int) t mod cols, (int) t div cols)`, `t += speed dt`, once `t >= n`: `t -= n` and `t := 0` below `0.01 dt` (8 columns, 32 frames, 30 / s on the fire sheets of 0102); mode 2 (148, size 0x1c) wave `{phase, v, amp, dphase, dv}`: offset `(sin(phase) x amp, v)` (FUN_001009b8, phase in turns), `phase += dphase dt`, `v += dv dt`; modes 0 / 2 keep the fractional part (FUN_0035cf70 = `modff`) [C code]. 34 commands are all zero |
| 0x0c | 4 | arg byte 2 | FRAME_1 write mask: 0 -> `FBMSK = 0xff000000` (keep the destination alpha), else the default (`FUN_0010aad0`) [C] |
| 0x05 | 8 | `u32 chain` | **call a DMA chain** of skinned packets (`FUN_0010a378`, 2.1) [C] |
| 0x07, 0x0a | size byte | arg byte 2 flags, byte 3 mode; 0x0a: `u32 ptr` | op 0x0b's lighting constants themselves in place of table rows (`DAT_70001c0c` handler, B03 FUN_00108dd0): 0x0a by pointer, 0x07 inline from the next 16-byte boundary (`model.md` 2.2); in no stage file read [C code; corrected 2026-12-25: "animated-packet calls, not decoded"] |
| 0x00 | 4 | - | end of list |

**Draws without a texture bind** [C data]: 53 draws of two stages (0291: 50, 0164: 3) have no op 3 in their block; their packets'
GIFtag PRIM is 0x4c (triangle strip, Gouraud, TME 0, ABE 1), so they draw vertex colours only, blended. On 0291 node 0 is a 16 x 16 m
floor-shaped sheet with vertex alpha 0 everywhere and the 22 type-9 nodes are rings of alpha 0.1 -> 0: invisible in colour, they
write the frame's alpha that the floor, a `C = Ad` layer, reads (4.1 "Layers that read the frame") [C picture, 2026-12-22; was H]. The ALPHA register they inherit is not known; the export takes
`(Cs - Cd) As + Cd` [L] (`stage_untextured_blend`, vertex colours forced on in the viewer).

**UV offset** [C code, C data]: ops 8 / 9 write the offset to the scratchpad (`0x700002b0`); op 1 latches it into the VU1 constants of
the draws (FUN_0010abb0 -> FUN_0010b190) as `offset x UV scale` (the floats of op 3), unless the selected program's flag word has
bit 0x800000 (then 0). The flag words (FUN_00109b88: tables `0x392180 / 0x3921b0 / 0x3921e0 / 0x392210`) clear it for the programs
0..2 and take another path for 3; every one of the 2,735 blocks with op 8 / 9 selects program 5 (arg 0x05 / 0x25 / 0x85 / 0xa5) after
it, the 19,501 others programs 0..3, so the offset reaches exactly the blocks that set it. A draw samples `(uv + offset) x scale`.
Each block runs ops `6, 0xb, 3, 8|9, 1, 2...`; op 6 jumps past a block outside the view, so an op 8 steps only while its block is
drawn [C code; C data: every one of the 1,942 blocks whose op 8 moves has its op 6 before it]. Op 6 is `{u8 6, u8, u16, f32 x, y, z,
r}`, the block's bounding sphere in its node's frame (`a4_parse.uv_anims` `sphere`); FUN_001088e0 case 6 (A10 0x1089c8) takes p = the
centre x the node's world x the view (vf28 .. vf31) and r' = r x DAT_004e50d4, the four distances `p.x vf22 + p.y vf23 + p.z vf24` to
FUN_001079d8's side planes through the eye (`normalize(+-pr, 0, (640 / 1.1) / 2)`, `normalize(0, +-pr, (448 / 1.0267) / 2)`, `05` 3.1
"The projection") and `p.z - vf21.z` (the near 0.08), and jumps to the next block when one is below -r' (mask 0xaa8 of two VCLIPs).
**Ported** (2026-11-28): `StageTex.step` with a camera moves a block only while its node is walked (`StageAnim.node_drawn`) and
`StageTex.sphere_in_view` passes, on the port's window (4:3 is the game's view; a wider window also steps the blocks it shows);
`tests/test_stage_tex.gd` (`SC3_TEX_STATES`: 0102's ranking states give the game's seven sea layers, on the picture's frame's
node worlds, `motion-commands.md` 5 "It is the frame before"). [Corrected: the port stepped
every block every frame [L].]
**The UV tables** [C code + data + picture, 2026-12-22]: on 22 stages (0000 75, 0054 30, 0061 27, 0074 48, 0088 26, 0130 9, 0137 9,
0150 / 0157 / 0164 / 0688 1 each, 0176 61, 0183 / 0190 62 each, 0202 10, 0310 32, 0344 80, 0372 131, 0386 44, 0428 9, 0522 2, 0592 38) the
draw stream's first tuple is a `(0xb, list)` before any node: a list of op-8 commands alone, 759 in all (modes 0 / 1 / 2: 534 / 123 /
102), each with byte 7 set. FUN_00108bc8 then writes the frame's offset behind the command's floats, at +8 + 4 x their count (4 / 3 /
5), instead of handing it to a block; the op 9 of a block points there (FUN_00108db0 loads it). So several blocks share one
animation, and it steps **every frame**, whether a block that reads it is in view or not. The pairs are (0, 0) in the files because
the game fills them. Ported: `a4_parse.uv_table` / `uv_anims` (`table`), `StageTex.step`; before that these 759 blocks stood still.

The **texture state is persistent**: a draw command uses the last texture-bind command before it (the max distance observed is ~1.6 KB; in all
65 stages every draw has a preceding bind: 82,564/82,617 draws are textured, the others are untextured planes). A packet can be drawn several times
(82.6 k draws for 55.7 k packets) with different bounding spheres, i.e. the same strip is used by several objects/passes [L].
`a4_parse.scan_commands` finds the commands by scanning (the area also contains non-command data, so a strict linear walk from one start offset
fails for some stages).

### 4.1 GS state of a draw [C]

The descriptor bound by op 3 is DMA'ed unchanged with every draw (`ref` tag, `qwc` = arg byte 3, through VIF1 to VU1, which XGKICKs it): its
`ALPHA_1` and `TEST_1` **are the blend equation and alpha test of the draw**; no other stage command writes them (op 0xb only loads VU
constants, op 0xc only FBMSK), and the packets' GIFtags (`PRIM = 0x5c`, ABE = 1, FGE = 0) only enable blending. `a4_parse.blend_state`:

| ALPHA_1 `(A,B,C,D)`, `Cv = (A-B)*C + D` | descriptors (a4 + a2 stages) | mode | glTF / Godot |
|---|---:|---|---|
| `Cs` (`A = B = 0`, `D = Cs`; `0x0a`) | 3,416 | opaque | OPAQUE (MASK when TEST_1 has an alpha test, below) |
| `(Cs-Cd)*As + Cd` (`0x44`) | 1,595 | blend | BLEND |
| `Cs*As + Cd` (`0x48`) | 806 | add | BLEND + name suffix `__add` -> `BLEND_MODE_ADD` |
| `Cs*Ad + Cd` (`0x58`) | 119 | add by the frame's alpha: the env passes take the pass's under them (4.2), the others what the draws before them left ("Layers that read the frame" below) [C] | same; env passes: `stage_tex.gd` env shader; the others `stage_under.gd` |
| `Cd*As` (`0x89`) | 72 | mul | `__mul` -> `BLEND_MODE_MUL`, texture RGB := alpha |
| `Cd - Cs*As` (`0x42`) | 7 | sub | `__sub` -> `BLEND_MODE_SUB` |
| `(Cs-Cd)*Ad + Cd` (`0x54`) | 4 | blend by the frame's alpha (0291's floor, the same passage) [C] | BLEND, `stage_under.gd` |
| `Cs + Cd*As` (`0x09`) | 1 (0102's shadow under the ship's gate, texels up to 31) | its colour over the frame x As [C pictures: `s0102`, corrected 2026-12-22, port: drawn as `Cd*As`, up to 25 levels too dark] | `__over` -> `BLEND_MODE_PREMULT_ALPHA`, `ALPHA = 1 - As` |

TEST_1 values: `0x50000` (z test GEQUAL, no alpha test) 5,708; `0x5002d` (alpha test GREATER 2/128) 274; `0x53001` (ATST NEVER + AFAIL
RGB_ONLY = no Z write) 38.

**The alpha test** [C data; port, 2026-12-21]: `0x5002d` draws the pixels of As > 2, a whole number (`model.md` 2.2 "The alpha
test"), so those of a = As / 128 >= 3 / 128. Of the 269 such descriptors of the 65 stage files 96 are opaque: their material is
MASK with the alphaCutoff 3 / 128 (`a4_parse.blend_state`). The other 173 (147 `0x44`, 26 `0x48`; none multiplies) and the 5 of
the select's three backgrounds blend, which glTF cannot give a cutoff:
`extras.sc3_stage_tex.tests` names their materials (their own and their UV-animated blocks'; no env pass has a test) with the
threshold `above` 2, `StageTex.bind` puts the cutoff on them (the meta `sc3_cutoff`) and `StageShade`'s shader drops the
fragments below it, on the alpha a node's weight has faded (3.2: the weight scales the vertex alpha, before the GS) [L]. [corrected 2026-12-21: the test was a >= 2 / 128, so the texels at 2 (4,162
of the opaque descriptors, 20,171 of the blended ones on the 65 stages) were drawn, and a blend had none, port]. On 96 lit views
of sixteen stages the blends' test changes 207,115 pixels by at most 12 levels, all but 58 (one level each) where a tested draw
has a fragment below 3 / 128, and the opaque ones' 492 pixels, by up to 195 [C render: rest pose of the nodes' first frame, no effects;
the stage's pixels of the game's save states are compared since, median differences of 3 levels at most on 26 stages, `tools/test_state_capture.py` `scene`]. **Vertex alphas above 0x80** [C data; port, 2026-12-22]: 109 materials of 15 stages (0000, 0074, 0202, 0216, 0223, 0270, 0310,
0324, 0331, 0358, 0372, 0428, 0660, 0674, 0778) have some, up to 255. Godot's import clips COLOR_0 at 1, so the export divides a
material's alphas by a factor named in `extras.sc3_stage_tex.alpha_scales` (`sc3_gltf.scale_bright_alphas`: 255 over a whole number
of steps, an alpha of 1 comes back exactly) and the shaders multiply it back [corrected: "Open: the export clips a vertex alpha
above 0x80", which left out the 81 texels at 2 of 0372's descriptor 25 (As 3 under alphas up to 204)]. Against the game's
picture of save states the changed pixels of 0074 come from 5.25 to 4.04 levels of it.

**As above 1** [C data; C picture on the title; port, 2026-12-22]: As = At x Av >> 7 goes up to 1.99 where a texel's GS alpha is above
0x80, and 17 stages blend such textures: 0040 (descriptor 21), 0054 / 0061 (20, a flip-book), 0088 (115), 0236 (13, 15), 0250 / 0257
(38, 59), 0270 (56), 0284 (16), 0298 (24), 0414 (32, 51), 0428 (32, 38 and the env pass 34), 0488 (1 .. 4), 0550 (11, 14), 0606 (23),
0778 (2 and the env passes 25, 26), 0792 (5 .. 7 and the env pass 9). A `Cd x As` layer brightens the frame there, an over-blend
takes `Cs x As + Cd x (1 - As)` with a negative factor. The export keeps the GS's byte as such a texture's alpha
(`sc3_gltf.wide_alpha`, every mip and flip-book frame) and names its materials in `extras.sc3_stage_tex.texel_scales`; the
shaders multiply by 255 / 128 (`StageShade` `texel_scale`, the env passes' `alpha_scale`, StageGlow's marks) [corrected: "GS alpha
above 0x80 is clipped to 1"]. The title's shards had lacked half of their gloss. A multiplying layer writes the picture's alpha as 1:
Godot's blend_mul multiplies the frame's alpha too, where the glow's marks are. No other stage texture that is blended goes
above 0x80, nor any of the effect objects' 445.

**Coplanar opaque draws** (2026-12-11) [C code for the rule; C render for the port; the stages' pixels of the game's save states are compared since, median differences of 3 levels at most on 26 stages, `tools/test_state_capture.py` `scene`, 0202 and 0674 among them]:
with ZTST GEQUAL a later draw at the same Z replaces an earlier one, so where two opaque packets lie on one plane the later one
in the stream shows, and if the stage's packets take the effects' 24-bit Z (`3.3` "The effects' depth": one unit is
w² / 2.1e7 m, 0.5 mm at 100 m, 5 cm at 1000 m; the VU1 model programs' Z is not read) it ties the nearly coplanar ones as
well [L]. The stages hold such pairs: of their opaque and alpha-tested draws, 1,413 pairs
of different materials (and 656 of one material, 187 of them the same triangles) overlap on one plane while StageAnim draws
both after two seconds from four views at the start (a survey of the glb files, 61 of the 65 stages; 0674's and 0202's sky
planes the largest). Godot draws its opaque pass in its own order (by render priority, then 16 depth bins of the instance,
then shader and material: a pair at exactly the same depth swaps with the camera's distance, a probe of two quads), but its
float depth sorts the pairs' pixels on its own: on 0674, 0202, 0270, 0606, 0054, 0358, 0102 and 0014, eight views each,
every opaque stage surface on a material of its own with its render priority by its stream rank, up or down, changes 0 .. 1
pixels of a view, with and without StageAnim's weights; each surface's clip z moved nearer by its rank (the later or the
earlier draw nearer) changes 0 .. 26, the lines where surfaces meet. 0660's arena floor is another matter
(2026-12-21): node 46's tiles and node 30's rubble lie at exactly the same depth, and Godot's shader and material ids decided, which
depend on what was loaded before: after the 58 stages before it in the file order the rubble lay
on top (up to 57,189 pixels of a view). The game shows the tiles [C picture: two save states of 0660]. So an opaque surface's render
priority is above that of every one of another material before it in the stream whose box touches its own
(`StageShade.opaque_ranks`, 2026-12-22): at most 79 ranks of the 128 below 0 on the 65 stages, so every pair that can share a pixel
is in the stream's order; the glow's mask passes keep the blended layers' priority 0, and the fighters' marks and redraws draw with
the transparent ones, after all of these [corrected 2026-12-21: "the port keeps its order", port; 2026-12-22: one rank per material,
by its last use, left 249 pixels of 390 views in the wrong order (115,532 before any), 0298's, 0449's and 0778's, port]. A glb loaded at run time
through `GLTFDocument` draws the collision-only mesh (`collision-colonly`, untextured on the floor), which the import drops:
pictures for comparisons go through the import (`ResourceLoader`).

The alpha channel of opaque textures is not transparency (gloss / destination-alpha masks, e.g. 0102 idx 36, 63, 66):
the earlier texture-alpha heuristic made such surfaces semi-transparent. Untextured / additive water: **the stages have no opaque sea plane** -
water is additive layers over the cleared frame, its body colour baked into those textures (0102: idx 74/75 glints, idx 73 moon reflection,
idx 80 spray), laid over the frame's **background** below. (Before 2026-10-30 this said "the frame must be cleared to black [L]".)

**Layers that read the frame** [C data + C picture + C state, 2026-12-22]: two kinds of stage layers depend on what the frame holds
in a way Godot's blends cannot see.

* **`C = Ad`** (ALPHA_1 0x58 and 0x54) outside the env passes: 393 draws of six stages, 0014, 0021, 0028 (descriptor 15), 0291
  (node 23, the floor, 0x54), 0310 (nodes 11 .. 21) and 0750 (node 4). They scale by the **frame's** alpha, the As of the last draw that
  wrote the pixel (the frame's fill leaves the full 0x80), not by their own texture's. 0310's glowing sheets follow the alpha of the
  lava's texture under them. 0291's floor shows only in soft round spots under the two fighters: node 0's sheet clears the alpha
  around them, and the type-9 rings (3.1) write it back, 0.1 at the centre .. 0 at the rim; the rest of the floor is black (its fill,
  light table +0x1650, has the value 0).
* **`Cd - Cs x As`** (0x42) on 0074, 0102, 0216, 0223, 0428 and 0792: the GS clamps the result of every draw to 0 .. 255 (COLCLAMP 1), so what the
  next layer adds starts from 0. The port's float frame clamped once at its end, and the next layer first filled the overshoot.

Ported: `sc3_gltf.stage_under` lists for each such layer the draws that can lie under it (`extras.sc3_stage_under`), and `StageUnder`
(`remake/engine/stage_under.gd`) draws those again, before the frame, into a picture of the view's size that the layer's shader reads: the
last As for a `C = Ad` layer (with its view distance, against which the layer tests whether the opaque scene hides that draw: a half
float keeps a distance to 1 / 1024, but not the depth buffer's value of a sky 3 000 m off), the blends' sum over the opaque scene for a
subtracting one, which it clamps. A third picture of its holds the view distance of the stage's draws that write their z among the
blended ones, the point at which the shadows' End finds the layers over them (`05` 3 "Shadows"). Mean difference from the
game's picture of save states without the port's effects: 0291 116 -> 2.5 and 103.7 -> 2.3 levels, 0310 10.8 -> 8.3 and 5.6 -> 5.4 (its haze and
flames apart), 0792 5.8 -> 3.6.  0750's clouds in view (state `s0750_192`, an attract bout forced to it) [C state, 2026-12-22]: the
stage's pixels within 1 level at the median; the hard edges around its near clouds are the game's: nodes 1 .. 3, additive sheets of
section 0 at 69 m, write their z where As > 2 (3.2 "Draw sections"), and the haze layers of section 1 behind them stay out there. Against a render of every layer alone with the GS's clamp after each, the subtracting stages' pixels off
fall from 33,908 to 666 (0792, the worst view), 6,590 to 3,871 (0428), 3,343 to 2,039 (0216). Left [L]: the clamp at 255 of every other blend
(`05` 3.5), and the alpha one such layer writes for another over it (none overlap in the rest pose). [Corrected: these layers
"keep the C = As mapping" L: 0310's lava glowed two to four times too strongly, 0291's whole floor was lit.]

**Frame background** [C code, C capture 2026-10-30; C code + state 2026-11-28]: it is **the frame's first draw**. sc3_frame
(A10 0x12db20 = B03) sends the context registers (FUN_0013b528) and then FUN_0012c718's fill in its first packet, before any model
list (buffer set 0, the fighters, comes next, the stage after it: `model.md` 2.2 "Draw sections"). The fill's sprites lie at z 0
under TEST_1 0x30000 (z test ALWAYS) with ZMSK 0, so they write the colour **and reset the z buffer**; its mode (the setup's +0xe8
bits 24 / 32) is 3 in every saved state. FUN_0012c718 (skipped while A10 DAT_0039955b = B03 0x398f5b is set) picks the fill by
the setup's +0x70: when it is set, FUN_0012b858's two-colour split (queued through the placeholder DAT_00394190 = B03 0x393b90,
which FUN_0012c868 fills; drawn at once while A10 DAT_00399551 = B03 0x398f51 is set); when it is 0, **one fill of +0x90 over the
whole viewport** (FUN_0013b9f8). +0x70 is copied from +0x74 every frame (FUN_0012ad00), and FUN_00252560 sets +0x74 at the stage
load to light table +0x166c != 0 (`root-a4.md` 4). The B03 render setup lies at 0x393a00 (its pointer at 0x393bb4).
FUN_0012b858 splits the 640 x 448 frame at a line and fills the part above it with the render setup's colour +0x90 and the part
below with +0x80 (both x the setup's +0x7c = 1.0, x 255 into RGBAQ; one fill when the line is off screen). The line is the image of the horizontal line
at the height +0x78, 10000 units ahead of the camera: the camera position with y := the height, plus 10000 x the flat view direction
(the line's slope from the camera's roll, a lateral 4000). FUN_00252560 / FUN_0022b770 fill them at the stage load from the light
table (`root-a4.md` 4): +0x80 = FUN_0011aed0 (hue in sixths mod 6, saturation, value) of +0x165c, +0x90 the same of +0x1650, the
height +0x1668 (+0x166c -> +0x74, the split's switch above). 0102: (5.63, 0.44, 0.27) -> (0.27, 0.151, 0.195) below, (4.4045, 0.41, 0.2) ->
(0.151, 0.118, 0.2) above, height 1000; the B03 render setup at 0x393a00 holds these values (PINE), and with the sky planes and the
sea's vertex colours zeroed in EE RAM the frame under the horizon is a flat (69, 40, 50) of 255 (the displayed 16-bit buffer).
**The colours are truncated** [C code + state, 2026-11-28]: FUN_0011aa20 packs RGBAQ with VMULi by 255 and VFTOI0 (toward zero;
the alpha x 128 by cvt.w.s), and state 198's 32-bit scene buffer FBP 0 is filled with (68, 38, 49) for 0102's (68.85, 38.5, 49.8)
below. The port wrote the floats until 2026-11-28 (`StageBackground.gs` truncates; regression `test_stage_background.gd` `_rgbaq`). The sky planes hide the upper colour
almost everywhere; the lower one is the body colour of the additive seas (0102's light lilac). Ported: `remake/engine/stage_background.gd`
(a sky shader, `tests/test_stage_background.gd`; since 2026-11-28 with the switch: 0102 sets +0x166c, 0014 does not and showed
its below colour (black) under its horizon where the game fills +0x90 [regression, C code]). With it the 0102 sea at the game's camera of a ranking frame measures (109, 78, 67)
against the game's (116, 75, 84) (before: (84, 66, 51); `docs/samples/remake/stage0102_background_game_port_before_after.png`: the game, the remake before and after). The remake added the sea layers in Godot's linear space, the GS in its 8-bit values (the blue deficit); since 2026-11-28 the port's frame buffer holds the GS's values (`05` 3.5). **Measured again** [C picture, 2026-11-28]: a PCSX2x6 save
state of the attract's ranking page 60 frames in, over an attract bout forced to 0102 (`work/captures/states_0102/rank_009867_60.p2s`,
`state_capture.py extract`: the picture's camera `picture_view` / `proj`), against the viewer on that camera (a one-row camera track
of its eye and target, so the stage animation's occluders and zones run on it, and the state's field of view): on the 20,628 pixels
of the sea between the rail and the island that are sea in both pictures the game shows (96.7, 69.6, 79.7) (median (95, 66, 79)),
the port (105.3, 75.0, 86.4) ((102, 72, 85)); over the background's (69, 40, 50) the sea's layers (node 74: textures 07 / 08 / 12,
additive, UV-scrolled) add (28, 30, 30) in the game and (36, 35, 36) in the port. [Corrected: the background was decoded twice
since `GammaFrame` (`StageBackground` passed `Color` uniforms, `05` 3.5): the port showed that sea (17, 8, 11).] **The 1.2 x was the screen fade** [C state, 2026-11-28]: that
picture is the displayed buffer while the ranking page fades in from black (`FUN_001a5d38(0, 0, 0, 2, 0x1e)` once its loads
end, `03` 2.4 "The ranking screen", `05` 3.3): 60 frames after scene 0x0a began the render setup's +0xe0 (the share the renderer
draws) holds 0.1 (DAT_0041a74c 0.0667, its rate -1/30), and display / scene is 0.896 .. 0.905 in every part of the picture
(the sea, the deck, the cliff, the sails); 240 frames in (share 0) it is 0.99 .. 1.02 where no ranking row lies. The
state's **scene buffer** FBP 0 (`GS.bin`'s local memory, PSMCT32) shows the sea at (107.2, 77.0, 88.0) (median (104, 74, 86)),
the port with the truncated background (106.4, 75.2, 86.3) ((103, 73, 85)): over the fill's (68, 38, 49) the layers add
(39, 39, 39) in the game and (38, 37, 37) in the port, within the spread of the UV scroll's phase between runs (about 1.5).
[Corrected: "the port's layers are about 1.2 x the game's; the cause is open", "a GS dump needed": the port's scene was
compared with the game's faded display.] **The frame buffer is 32-bit during the scene** [C code + state, 2026-11-28]:
the scene is drawn with FRAME_1 0xa0000 (FBP 0, 640 wide, **PSMCT32**) and DTHE 0, so the additive layers sum in 8 bits per
channel as the port's frame does; only the end of the frame copies it once into the displayed buffer, FBP 0x8c **PSMCT16**,
with DTHE 1 and DIMX 0x4656302074640212 (state 198: the frame packet at 0x5c6600, the copy at 0x5d1ab0). [Corrected: this
said the scene was drawn into the 16-bit buffer with DTHE 0 (the `GS.bin` header's DIMX 0x6474120256462030 / DTHE 0 /
COLCLAMP 1 and FRAME_1 0x20a008c are the saved moment's, the copy's, not the scene's), so that each additive write kept its top
5 bits [H]: refuted.] The copy's dither and 5-bit rounding are the same for every pixel and do not scale the layers' sum.
Of the sea's four nodes (72 .. 75) the game draws seven layers a frame (node 72: 07, 08; node 74: 12, 07, 08; node 75: 08, 07 without its
block of texture 12; node 73's weight is 0); the port's node 75 block 12 adds nothing on the measured pixels. **That block lies outside
the view** [C code + state, 2026-11-28; corrected: "cause not traced"]: its op-6 sphere (74.5, -2.62, 140, r 74.65 in the node's frame)
fails the walker's test (A10 FUN_00109640, the same for op 2: the centre x vf28..vf31 (the node's world x view), the four plane distances
`s = p.x vf22 + p.y vf23 + p.z vf24` and `p.z - vf21.z`, outside when one is below -r x DAT_004e50d4; mask 0xaa8 of two VCLIPs) on both
ranking states (`states_0102/rank_009867_60`: the x plane at -156.9; `rank_010047_240`: -126.1), every other sea block passes, so the
seven layers are the blocks in view. DAT_004e50d4 is the radius scale, the largest axis scale of the node's world matrix (FUN_00109980
through FUN_00102488, the largest of the three |scales|) for a node whose matrix flag (0x70001bd8 bit 0, draw tuple 5 ->
FUN_00108800) says it scales; every stage node with an op-6 block is walked with that bit, so a stage block's radius scale is its own
node's [C code + data, 2026-11-28; corrected: "else the last such node's value (1.0 on the ranking states, 0.6 after a bout frame's
walk)", which holds only for draw lists walked without the bit]. The port draws the block (Godot culls whole nodes by their boxes),
which changes no pixel while it is out of view; its op 8 no longer steps while it is out (see "UV offset" above: `StageTex`, the
test on these two states).
(A viewer camera that is not the game's also switches node 74 off through the
stage animation: the sea is drawn only on cameras its zone allows.)
The vertex lighting of the stage blocks (4.2 "Vertex colours and lighting") is ported since 2026-10-31 (`stage_shade.gd`): 0102's
deck went from the remake's warm brown to x (0.72, 0.65, 0.87) [C code + capture]. (The ranking frame used for the comparison is
faded in under its menu: compare its scene buffer, see above.)

**UV scale** [C code; statistics]: the op 3 floats scale the packet UVs in units of the TEX0 size (`2^tw x 2^th`): FUN_001088e0 case 3 writes
them to `0x700002a0/a4` when arg byte 2 != 0, FUN_0010a710 resets them to 1.0 at the frame start, FUN_0010ac90 copies them into the
constant block's qw 18 and set B's set-up loads them into vf15 (`lq.xy vf15, 18(vi02)`), program 182 multiplies the packet UVs by it
(`mul.xy vf03, vf03, vf15`) and program 442 offsets by it (`vf24.xy = vf25.xy + st x vf15.xy`); the fighters' entries carry the same
floats (`formats/model.md` 2.2 "UV scale"). So in image coordinates
`uv * (f0 * 2^tw / w, f1 * 2^th / h)` (`a4_parse.texcoord_scale`). Over the 82,564 textured draws the factor is exactly 1 for 52,259, an integer
(tiling: sea 3x / 6x, walls) for 29,401 and a fraction for 904 - mostly `1/8 x 1/4`, one cell of an 8 x 4 sprite sheet, animated by op 8.

### 4.2 VU1 programs and the env-mapped passes [C code, C data; L for the destination alpha]

The micro-programs are disassembled with `tools/vu_disasm.py` (set A at `0x38ca90`: 1,177 instructions uploaded by MPG to VU1
addresses 0..1176; set B at `0x38ef90`, 1,352). The program tables of op 1 (FUN_00109b88, section 4) hold flag words: `(flags & 0xffff) >> 3`
is the entry of the micro-program (FUN_0010a008, MSCAL), bit 0x40000 picks set A, 0x20000 the stage path FUN_0010a008 (else an
object's draw method), 0x1000000 / 0x2000000 the constant blocks of FUN_0010ae80 / FUN_0010aff8 (with the setup programs at 0x1c80 /
0x2098 >> 3 in set A), 0x800000 clears the UV offset (4). Stage blocks use the program indices 0..3 and 5:

* **Program 3** (`0x09161d28` / `0x09261f00`: set A entries 933 / 992; 7,187 draws, every one after an op 0xb with flag 8) is a
  **sphere environment map**. Per vertex (4 quadwords: st, colour, position `p`, normal `n`) it computes
  `e = (n + p x k) x E` and `uv = (-(0.5 + 0.5 e.x) - o.x) x s.x, (-(0.5 + 0.5 e.y) - o.y) x s.y` (vf02 := vf02 + vf01 x vf20,
  vf03 := vf02 x vf25..vf27, vf09.xy := vf18 + vf03.xy x vf19; `s` = the UV scale of op 3, `o` = `0x70000300` = 0), and colours
  every vertex with the constant vf21 instead of the packet colours. `k` (vf20) is the entry of op 0xb's env index in the model's
  third lighting table (header w18, versions > 9005: `{u16 counts[4]; u32 ptrs[4] at +0x10}`, 16-byte entries `{f32, kx, ky, kz}`;
  (0.5, 0.5, 0.5) and 0 are common, so a floor's highlight moves with the position). `E` (vf25..vf27) is the 3x4 matrix that the
  draw tuple `(0xa, p)` loads (FUN_00104960 -> `0x700002c0`) and the transform tuple `(9 | 0xe, p)` computed (FUN_00101110:
  `Rn x V` with `Rn` = the node's current matrix with its rows normalised (FUN_001023a8) and `V` = the camera's view matrix, the
  render context's +8), i.e. the normal in view space. The engine's view axes are x = left, y = up, z = forward (Godot's
  view: x right, z back). The colour vf21 = `ftoi0((b, b, b, w) x 128)`: `b` = the brightness of the context entry type 8
  (FUN_001050e8, clamped to 0..1; 1.0000001 -> 1 on 0216 in a bout [C capture]) and `w` = the node weight of `(4, w)`.
* The textures of these passes are small light-spot sphere maps (e.g. 0640 idx 114..124: 32..128 px, REGION_REPEAT, no mipmaps),
  blended `Cs x Ad + Cd` (4,829 draws), `Cs x As + Cd` (2,246) or opaque (112). Every `Cs x Ad + Cd` pass follows another draw of
  the **same packet** (3,925 opaque, 848 additive, 56 blended), so the destination alpha it scales by is the alpha that pass wrote:
  the gloss masks in the alpha of the opaque textures (0640: sword blades under glint idx 119, varnished beams under idx 115)
  [L: other draws between the two passes and FBMSK are not modelled]; no such base has a texel above 0x80 [C data].
* The other 393 `C = Ad` draws (programs 0 / 5) have no earlier draw of their packet: they read the alpha other draws left, 4.1
  "Layers that read the frame" [C picture; corrected 2026-12-22: "keep the C = As mapping of 4.1" L].
* **Vertex colours and lighting of programs 0 / 1 / 5** [C code, C capture 2026-10-30]. The run-time program tables (read with
  PINE; zero in the image) give set A entries 329 / 86 / 683 for indices 0 / 1 / 5 with the variant 0x80 entries 387 / 86 / 742 (0102:
  917 of its 1,124 draws use index 1, 75 index 5, 35 index 0, 97 index 3). The default constant block (FUN_0010ac90: the matrix
  0x70000140 / 0x100, then scratchpad 0x260, 0x180, 0x190, 0x1b0, 0x1c0, ...) is loaded by the setup program (entry 2) as vf28..31,
  vf19 = 0x260, vf17 = 0x180, vf18 = 0x190, vf15 = 0x1b0, vf16 = 0x1c0, and with flag 0x800000 and not 0x8000000 (FUN_0010adc0)
  0x1e0..0x210 -> vf24..26 and 0x220..0x250 -> vf20..23. Programs 0 / 5 (and 387 / 742) colour a vertex `vc x vf19`; program 1
  (entry 86) `min(vc x (vf19 + sum_i vf(20+i) x max(n . d_i, 0)), vf16.x)` with `d_i` the rows of the lighting matrix and `n`
  the packet normal (vf16.x = 255, FUN_0010a710). Op 0xb (FUN_00109100) writes them: flag 1 -> 0x260 = `min(colour[i] + (mode & 2 ?
  0 : ambient), 1) (x 1.996 when mode & 1) x b`, w = the node weight (`b` = context entry type 8, 1.0 in a bout); flag 2 ->
  0x220..0x250 = `colour[j] (x 1.996 when mode & 1) x diffuse_k` (k = 0..3), w 0; `colour` = the model's first lighting table (header
  w18, 16-byte RGBA; 0102: (0,0,0), (1,1,1), (0.8,0.8,0.8), (0.075,0.05,0.1), (0.7,0.7,0.7), (0.5,0.5,0.5)). `ambient` / `diffuse_k` are
  +0xa0 / +0x60..+0x90 of the light block that the render context entry type 7 points to (FUN_001050e8 -> 0x70001bf8): for the stage
  model the block of channel 0 (the background's lights; PINE on 0102: ambient (0.18, 0.18, 0.3), diffuse (0.932, 0.85, 1),
  (0.428, 0.508, 0.659), (0.33, 0.24, 0.35), (0.349, 0.262, 0.349), equal to `StageLights.evaluate(0)`). The lighting matrix is the
  draw tuple `(8, p)` of the transform tuple `(7, p)`: the block's four directions +0x10..+0x40 times the node's inverse rotation,
  transposed, so `n . d_i` is the world normal against the world direction `i`. 0102's deck (op 0xb 0x83, mode 4: colour 0 + the
  ambient, colour 1 x the diffuse) facing up: `L = (0.72, 0.65, 0.87)`; with its op-0xb words patched in EE RAM to mode 6 / colour 1
  (white, no ambient: L = 1.54 / 1.47 / 1.57) the deck's median changes by (0.5, 0.46, 0.6) against the predicted (0.47, 0.44, 0.55)
  [C capture]. The sea (0x81, mode 6: colour 1, no ambient) keeps `vc x 1`.
  Statistics [C data]: every drawn block of the 65 stages holds one op 1 and one op 0xb before its draws (nothing carries over from
  block to block), all with flag 1; program bytes 0x00 / 0x01 / 0x02 / 0x05, + 0x80 or 0x20 / 0xa0 (the variant tables). Index 2
  (0x02 / 0x82: 0270, 0442 .., 0640; 2,302 draws) comes with op 0xb flags 0x87: a specular entry (the model's second lighting
  table); its colour path is the fighters' program 2 (entry 792: three lights and the highlight; the run-time tables, read from the
  save states, `formats/model.md` 2.2 "Back-face culling", give 792 for index 2 in tables 0 and 1) [C; corrected: "the stage table's
  index 2 / 8 entries were not read", L]. The 0x20 variant (table 1) holds set A 493 / 138 / 589 / 237 for the indices 0 / 1 / 6 / 7,
  the paths of 329 / 27 / 387 / 86 with the back-face cull, and table 0's entries for the others [C; corrected: "not read", L]: 1,747
  stage draws of 24 stages use a culled one (0x20 280, 0x21 360, 0xa0 669, 0xa1 438; 1,622 of them blended, 111 opaque, 14 additive;
  0564 629, 0536 331, 0428 175, 0074 169 ..), which the port drew on both sides; now their vertices carry TEXCOORD_1.y = 1 and the
  program's triangle order (`a5_parse.vu_strip_triangles` with the packet's tag word 3 bit 0, `a4_parse.packet_mesh`'s `flip`), and
  StageShade discards their back faces. The order agrees with the normals on 20,645 of 20,709 lit triangles of unmirrored nodes and
  on none of the 224 of mirrored ones (the VU tests the screen, through the node's mirror: those show their inside [C code,
  2026-11-28; was L: "whether the game compensates elsewhere is not traced"]: the cull's flag mask is a constant, `iaddiu vi07,
  vi00, 0x20` (set B) / `vi13` (set A), the MAC flag's z sign, loaded in both sets' init (instruction 26, `tools/vu_disasm.py`
  on A10 0x38ca90 / 0x38ef90), the strip's parity is the packet's own first qword (`mtir vi08, vf14w`), and the program tables'
  words are FUN_00109b88's constants, chosen by op 1's arg alone, so nothing turns with the node's determinant); StageShade
  tests the screen too (Godot's FRONT_FACING on a mirrored instance is
  the screen's winding, a probe on a node of scale (-1, 1, 1) [C]), so the port shows the side the VU keeps either way. Vertex colours go up to 255
  (= 2.0, 12 % of 0216's lit vertices above 128). Up to 47 distinct (program, op 0xb) states per stage (0102: 8).
  **Ported** (2026-10-31): `a4_parse.block_states` reads each block's constants with `a5_parse.light_op` (the stage model's tables are
  the fighters' layout, header +0x48); `sc3_gltf.light_states` numbers the distinct states, writes them to `extras.sc3_light.states`
  and the state of every vertex to TEXCOORD_1.x (the skinned packets' too: their lists hold ops 1, 0xb and 8 as the rigid blocks do, and
  the set-B programs light, fog and move their UVs alike; an env pass, program 840, takes the skinned normal alone, k = 0 [C code +
  data, 2026-12-22; corrected: "0 = none: the skinned packets, whose skinning programs are not traced" L]); the
  packets' vertex colours are floats up to 2 (the alphas too, 4.1 "Vertex alphas above 0x80"), and Godot's import stores them in 8 bits, clips them at 1 and drops
  the fraction of a step, so the export divides the colours of a material that has one above 1 by their maximum, rounds them to whole
  steps (`sc3_gltf.scale_bright_colours`; the skinned nodes' `col` with them) and names the factor in
  `extras.sc3_stage_tex.colour_scales`; `StageTex.bind` puts it on the material (the meta `sc3_colour_scale`) and the shader multiplies
  it back [corrected 2026-12-21, port: 0216's node 11,
  (1.3, 1.2, 1.1), drew as (1, 1, 1); 192,601 vertices of 1,615 materials on 49 of the 65 stages, the env passes, which read no
  colour, apart; the imported colours are within 0.5 of the GS's units (128 = 1) of the packets' now, C data; lit pixels up to 128
  levels brighter, darker ones where the layer subtracts, 0792's, C render; the stages' pixels of the game's save states are compared since, median differences of 3 levels at most on 26 stages, `tools/test_state_capture.py` `scene`, 0216 and 0792 among them]. Another glTF
  viewer shows these materials darker by their factor. `remake/engine/stage_shade.gd` (`StageShade`) gives every stage material
  but the env passes and `Cd x As` a shader that reads its state from a float texture, evaluates `A + sum C_i max(n . d_i, 0)` per
  vertex in world space (FighterLight.constants on the block of channel 0, which the viewer now evaluates every frame with the
  stage's point at the origin [L]; the brightness `StageLights.stage_brightness` since 2026-12-22, 1 before) and modulates the texel in its gamma values with the GS clamp; it copies the
  source materials' texture and UV offset every frame (StageTex). `tests/test_stage_shade.gd`: 0102's deck facing up
  (0.718, 0.649, 0.868). The shader of a `Cd x As` layer takes the vertex alpha from the
  colours' RGB, where the stage export writes it, with alpha 1 (`sc3_gltf.stage_gltf` `colour_uv`; the fighters' keep it in COLOR.a)
  [corrected 2026-12-21, port: it read COLOR.a, so ten surfaces of 0054, 0061, 0324, 0331, 0372 and 0660, with alphas down to 0.49,
  drew without it; 0372's floor lacked a shadow, up to 76,200 pixels of a view and 91 levels, C data; C render]. Samples: `viewer_0008_stage0102_vertex_light_off_on.png` (deck, gate and rails cooler and darker),
  `stage0102_vertex_light_game_off_on.png` (the game's ranking frame, the remake without and with it; the remake's camera is close
  but not equal), `viewer_0008_stages0640_0216_0000_vertex_light_off_on.png`. The fog (mode bit 2 clear) follows the texture
  function (`root-a4.md` 4.2; 2026-12-22).

The export (`sc3_gltf`, 7.1) gives every env pass its own material, NORMAL = the direction of `(n + p x k) x Rn(rest)`,
TEXCOORD_1.x = its length and TEXCOORD_0 = the UVs of the pass before it; `remake/engine/stage_tex.gd` replaces the material by a
shader that maps the vector through the view and multiplies by the base texture's alpha x vertex alpha.

## 5. GS texture pack [C]

Container layout and decoding recipe: [gs-texture-pack.md](gs-texture-pack.md). Stage packs differ from a2 packs in these ways:

* DMA programs: the master list at pack offset 0x20 is **a sequence of `call` tags separated by `ret` tags**; each `ret`-terminated run is one
  *texture segment* (a4/0000: 8 segments with 8, 1, 1, 3, 10, 0, 0, 10 calls; a4/0640: 6 segments with 68, 86, 52, 10, 1, 24 uploads). The
  chain tags in the A table of the trailer only cover the first segment. Each call is `cnt(6 qw: GIFtag A+D BITBLTBUF/TRXPOS/TRXREG/TRXDIR + IMAGE tag)`
  + `ref` to the pixel data. The uploaded pixels are PSMCT32 images (T8/T4 textures are stored swizzled in CT32 images 1/4 resp. 1/8 of the pixel size).
* **The segments reuse the same VRAM range** (block 0x2c40 = 11328 onwards; the engine streams them, double-buffered at 0x2c40 / 0x3800 by
  `0x14a7e0`) [C]. Each descriptor names its segment: header byte `+0x09` = group (A record), high nibble of `+0x0b` = segment of that group, the
  fields the engine's relocation `0x1194f8` selects by ([model.md](model.md) 6). `a4_parse.decode_textures` decodes every descriptor against
  `a2_gstx.slot_vram`: segment 0 of all groups, then its own (group, segment) plus frame 0 of that segment's flip-books. The texture and CLUT of
  all 5,946 descriptors of the 65 stages start exactly at an upload of their own segment or its frame 0 (the 6 a2 stages decode too).
  (Corrected 2026-10-17: the decoder used to pick the first segment with uploads at both `TBP0` and `CBP`, which took another segment's image
  for 25 descriptors - e.g. a4/0000 idx 10, the 512x512 grass of segment 3, became a copy of idx 8, the cliff of segment 1, so the ring tiles
  showed rock; a4/0014 idx 60 read the sky panorama of segment 0 - and noise for 8 more, see the next item.)
* **Animated textures (flip-books)** [C structure, L for the run-time use]: words 3/4 of every segment record (the A record for segment 0, the
  list nodes for segments >= 1: `{u32 segment_start, next, base_dbp << 16 | count, tracks, ntracks}`) give `tracks` -> `ntracks x {u32 frames,
  nframes}`, `frames` -> `nframes x u32` offsets of `call` programs that upload one frame (texture + CLUT) into a **hole of that segment's VRAM
  range** that no upload of the segment writes. 56 tracks (16 or 32 frames) in 30 a4 stages - 50 on segments >= 1, 6 on segment 0 (a4/0216,
  0223, 0344, 0592: water caustics, read from the A record since 2026-10-17; before they were noise) - used by 68 descriptors (a4/0102: idx 74
  and idx 75, the 64x64 / 32x32 PSMT4 sea glints, 32 frames each). Without them these descriptors fell back to an earlier segment's larger upload
  covering the block (the "noise" sea of 0102) or had no data at all (the 9 descriptors of a4/0372, 0474, 0764, 0778). `decode_textures` decodes
  every frame (`desc['anim']` = track index, numbered over groups, segments and tracks in pack order; `desc['frames']`).
  **Run time** [C code, C data]: each track is uploaded by a draw tuple `(0x14, a, frames, pf)` of the draw stream (3.2) every frame,
  frame `(int) *pf`, and `pf` is the frame word of a counter that the transform tuple `(0x14, c)` steps at `rate` frames per second
  (`a4_parse.texture_flipbooks`: 56 tuples for the 56 tracks, 30 / s on 43 of them; a4/0216 water caustics 32 frames at 30 / s).
  (Corrected 2026-10-18: the draw tuple was read as a packet flip-book.)
* Descriptors: `GIFtag(NLOOP=5 or 6, A+D)` + `TEX1_1, TEX0_1, CLAMP_1, ALPHA_1, TEST_1 (+ MIPTBP1_1)` [corrected: "MIPTBP1 for the 512x512 ones"; the 561 mip-mapped
  descriptors of the 65 stages carry it, 32 x 32 .. 512 x 512, `formats/model.md` 2.2 "The mip levels" (2026-11-28)], header word with
  `slot` = group (0: the streamed segments, 2: the resident sprites of group 2), `idx`, the segment nibble and the real `w`, `h`. `NLOOP=2` descriptors with
  `w = h = 0` exist (placeholders).
* Content: sky panoramas (T8 256x256 tiles, one per sky quadrant), terrain/wall tiles (T8/T4 64..256), lens-flare sprites, fire/flame sprite sheets
  (512x256 CT32, 8x4 frames), alpha-only masks (shadows, foliage) and a few UI/logo textures (a4/0778: "SOULCALIBUR III" logo screen).
  Samples: `docs/samples/a4/a4_0000_textures.jpg`, `a4_stage_texture_overview_*.jpg`.

## 6. Collision / ring-boundary table (chunk 1) [C structure, L semantics]

Shared bit-for-bit by the variants of a stage. Parsed by `a4_parse.parse_collision`; validated on 65/65 a4 files and a2/0038..43
(`tri_off + 64*ntri == payload_size` for all).

```
+0x00 f32 cell                 grid cell size (1.0, 2.0, 3.2, 1.2999999 ... 16.0; ncol = ceil(sizeX / cell))
+0x04 f32 minX, minZ, maxX, maxZ   collision-grid rectangle of the stage: 35 different rectangles, (-16,-17,16,17) in 14 files, (-20,-20,20,20) in 4, (-21.33,..) in 3, ... (-46..+40 for the largest)
+0x14 f32 sizeX, sizeZ             (maxX-minX, maxZ-minZ; `ncol == ceil(sizeX / cell)` in 65/65 [C])
+0x1c u16 ncol, ntri, ncell, 0x0301
+0x24 u32 payload_size         == chunk length - padding (0x80)
+0x28 u8[8] build time         day, month, u16 year, sec, min, hour, 0   (2004-12-14 .. 2005-12-27)
+0x30 ncol x 16 B  row records  { u16 a, b, c, d, e, 0;  u32 0xCDCDCDCD }       c = a + b, e = c + d, a(next) = e: two ranges of cell ids per column
then ncell x 64 B  cell records { f32 lo, hi;  u16 polygon_id[...] terminated by 0xFFFF;  0xCD padding }   (grid cell -> list of polygons)
then ntri  x 64 B  polygons     { 3 x { f32 x, y, z; u32 attr },  f32 nx, ny, nz, d }                    (triangle + plane equation n.p + d = 0)
```
* **Run-time use** [C code, 2026-10-18]: the game reads the table as it is (FUN_001bbb48: header, rows, cells, polygons). A column's
  first cell range (`a`, `b`) holds the floors the floor queries scan (FUN_001bb0f0 / sc3_stage_ground_query: the first triangle under
  (x, z) whose kind, word +0xc & 7, is not 3, in mode 0 also not surface class 12 or 4, in mode 1 not 12, in mode 2 not 4; height from the plane (in steps of 7.6 um, `06-combat-logic.md` 8.0 "The floor's height"), or
  vertex 0's y when +0x1c & 0xf; the first in the cell's list, not the highest: the start placement too, `06-combat-logic.md` 2.3), the second (`c`, `d`) the walls
  the stage push casts against (FUN_001bb780, `06-combat-logic.md` 8.0.2). Floors are kind 0 (kind 3 = the ring-edge bands, read only
  by the level and the modes 3..5); walls kind 1 with surface class 12 (ring-out walls: stop a fighter unless knocked away), 13 (edge
  walls, cast only while held) or 14 (solid walls of the arena box). The stage glb carries the table as
  `extras.sc3_collision_table` (base64, up to the payload).
* **Floor queries by caller** [C code, 2026-11-21: the mode argument at every B03 call site of FUN_001c28b0 = A10 FUN_001c28d8
  (`a1`), FUN_001bf6f8 = FUN_001bf720 (mode 0 inside) and FUN_001c2aa8 = FUN_001c2ad0 (`a0`); A10 names below]. Of the 79 calls of
  FUN_001c28d8, 71 pass mode 0: the springs' floor (sc3_collision_pass FUN_001cb1e8, once a pass at matrix slot 1's x / z), the leg
  IK and foot plant (FUN_001c76a8 / FUN_001c89a0 / FUN_001c8f68), the steps (FUN_001bcce0 / FUN_001bcef0), the hit detection
  FUN_001b8d80, query 0x1e (FUN_001b6858), the GameCamera's eye FUN_00133090, the snow and rain (FUN_002e73c8 / FUN_002ec960), the
  drifting grass FUN_002f7698, the fighters' dust (FUN_0037ef20 .. FUN_003800b0: a height below 0 is no floor; in scene 0x2d,
  which has no row in the arcade's scene table (`03`), they skip the query), the sprite system (FUN_0020e978, FUN_00215988) and
  all five calls of FUN_002aa010, the update of a falling quad that leaves a mark where it lands (command 6004, which no KH11
  script uses, and the bursts of FUN_002a8d00, whose creator FUN_00381e38 has no reference; its two calls after a task
  allocation clear `a1` 0x1f instructions before the `jal`, B03 0x2a9d84 / 0x2aa048); the start probe FUN_001c2980 passes its own argument
  (mode 0 from FUN_001aef88, `06-combat-logic.md` 2.3). Mode 1 (ring-out skipped, water taken): the camera base FUN_00132b20 (its
  eye floor when `+100` is neither 1 nor 2: 0, or the K.O. replay's 3, `05` 2) and the throw camera's keys FUN_0022acb0 (the floor under the eye, at least 0, plus the height).
  Mode 2 (ring-out taken): the point query FUN_00283540, the hit burst FUN_001c0b30 and FUN_002a5388, the bouncing pickup a hit
  spills under a battle rule, which vanishes on a ring-out floor (next item).
  FUN_001bf720 (the smoke's surface class, 14 calls) and FUN_001c2ad0 (the breakable code, the handlers of 6022 / 6025) always ask mode 0.
  No caller asks for the highest polygon over the point: a ray from above meets a kind-3 ring-edge polygon (below) wherever one
  lies over the point. The remake asks the same queries on the table (`StagePush.floor_at` / `ground_at` / `break_code_at` /
  `ring_level_at`, `test_start.gd`, `test_viewer.gd`).
* **Battle-rule pickups: the coins of rule 72** [C code, 2026-11-21; data addresses B03]: battle rules are up to ten slots of
  `(id < 99, sides, f32 value)`, three arrays of ten 4-byte words: s32 ids, s32 sides, f32 values (0x467cf0 / 0x467d18 / 0x467d40,
  FUN_00287030) [corrected 2026-11-22: not s16]. FUN_002865c8 (A10 FUN_00286b80) turns them into DAT_004659d0 (the occupied slots,
  side 0 in the low half, side 1 in the high) and the word table 0x4659d4 `[side x 99 + id]` = the bit of the rule's slot, with the
  slot's value at the f32 table 0x465cec `[side x 0x400 + bit]`, so DAT_00465af4 / DAT_00465c80 are rule 72 for sides 0 / 1. A
  slot's side bit 1 names the side of the player object DAT_004197d0 (in the Legend mode the human's fighter), bit 2 that of
  DAT_004197cc (the computer's), 0x40 both [C code, 2026-11-22; corrected: not P1 / P2 with 0x40 swapping them]. The pass over the
  side that does not hold a slot writes the slot's bit into rule 0 of the holding side's row (that side's copy of the id is 0),
  so rule 0 reads as on for every side that holds some rule [C]. A rule is on when `mask >> 16 side & word[side x 99 + id]`
  (FUN_001d50a0); the fighters' code reads it only while DAT_0041a1f4 is set: the motion queries 119 / 120 (`BATTLE_RULE`,
  `OPP_BATTLE_RULE`, `motion-commands.md` 4), the hit and contact code (`09` 1), the stun gauge (0x4b, `09` 3.1), the ground pass
  (5, 0xf), the world step's walls (6), the stage push (2), the GameCamera (71 / 79, `05` 3.1) and the life update: FUN_001d5128
  (A10 FUN_001d5150) gives the life a frame from the rules 0x1d (minus its value), 0x1e (plus), 0x3e (minus, while status flag 1),
  0x2d / 0x2e (plus value x `+0x4198`) and 0x53 (`06` 3.1, 8.0.9), and 0x1d / 0x3e every third frame and 0x1e every seventh start a puff
  of the sprite system FUN_002139e8 (scale 0.1, 7 frames) on a bone set drawn by libc rand: 0x1d kind 10 colour 0x90 and 0x3e
  kind 10 colour 0x40 on a set of 0x4c4408 (2, 3, 4, 5, 6, 7, 10, 11, 14, 15, 19; rand % 11), 0x1e kind 3 on a set of 0x4c4420
  (the first eight, rand & 7) with a colour of 0x4c4430 (96, 32, 64; rand % 3) [C code, 2026-11-22; the remake:
  `engine/battle_rules.gd`, the puffs `FighterFx.puff`; the look equals two save states of a bout with the rules poked, by eye, 2026-12-25]. The setters are
  FUN_00302158 (one slot, which the Legend mode's skills FUN_003004a0 use: skills 0xf / 0x13 add only rules 0x1e / 0x1d) and
  FUN_00304bb8 (a whole list: the lists of table 0x4c8868 through FUN_00201bf0, and the arena records through FUN_00304c98);
  DAT_0041a1f4 says some rule is set (cleared by `sc3_set_game_mode` and the Legend mode's init FUN_002fe588). A list sets up the
  arena manager task `ARENAMAN` (FUN_00308458, init FUN_00308e78, update FUN_00308fb0), which runs the rules 50, 71, 72, 75 and 94
  (their meaning beyond 72 is not decoded); for rule 72 it creates the task `COINﾐｼｮﾝ` ("coin mission", vtable 0x4b5d68, kept at
  `ARENAMAN + 0x154`), whose HUD is the `Medal2D` counters (FUN_002a48a0). So the pickups are the coins (medals) of a coin
  mission [C for the names, L that the game calls them so on screen: no arcade text names the rule].
  **What the arcade sets** [C code, 2026-11-22; B03 callers]: the one-slot setter FUN_00302158 [FUN_00301b98] has one caller, the
  Legend mode's skill fields FUN_003004a0 [FUN_002ffee0]; the list setter FUN_00304bb8 [FUN_003045f8] runs from the list loader
  FUN_00201bf0 [FUN_00201708] (called by mode 0x12's FUN_001945b8 / FUN_00197608 and by FUN_001a7e30 [FUN_001a7e70] in mode 0x19
  only, lists 0 .. 4) and from the arena records FUN_00304c98 [FUN_003046d8].  Training sets no rule.  So in the arcade the only
  rules ever on are the Legend mode's 0x1d / 0x1e and, by the pass above, rule 0 of the side that holds one; every other rule the
  fighters' code reads is console-only.  The remake (`engine/battle_rules.gd`) ports the life rate and its puffs (checked against
  the game, `04` 2.2.2), and of the console-only rules those whose code is local: 6 (the knockback's pitch halved, its yaw jittered
  by +-10 %, no K.O. speed cap), 0x11 (a heavy hit's horizontal push x the value), 0x4e (a hit clears the opponent's flags 0x1b /
  0x21), 0x59 (the damage pool deals 2400) and 0x2d / 0x2e / 0x3e / 0x53 in the life rate; it logs (`MotionVM.unknown`) the stun
  script of 0x4b, the contact pass's 0x32 / 0x19 / 9 (FUN_001d58f0) and the flashes of 0x15 / 0x53 (FUN_001d5550: every fourth
  frame FUN_00212320's effect 9 while `+0x22c7` is set, else 0xd) (not ported: console-only rules, outside the arcade's scope).
  **Dead in the arcade** [C]: rule 72 is in 17 of the 1051 lists of table 0x4c8868 (lists 8, 849 .. 856, 1039 .. 1046, each the
  single rule `72, P1`), and lists are loaded only by the event battle set-up FUN_001945b8 (battle step 3, which only mode 0x12
  sets; it reads the list number from a byte of the event record, so only list 8 of those), by mode 0x12's FUN_00197608 (list
  6) and mode 0x19 (lists 0 .. 4), and from the arena data DAT_0041a1f8, which only a method of the `ARENASEL` task writes,
  and no code creates `ARENASEL` (FUN_003082c8 has no caller). The arcade code never stores the modes 0x12, 0x14 or 0x19
  (`03-engine-and-game-flow.md` 2.3; B03's 15 stores of DAT_0041971e read the same), so no rule 72 is ever set and no coin is ever spilled; the code serves the console
  build's event battles and arena. With the rule on, a hit spills coins from the fighter it lands on: the hit sparks FUN_00212978 (from FUN_001dc898 / FUN_00219570)
  `n = FUN_002a42a8(pool)` of them, command 1017 (FUN_00212560) `n / 2`, with pool = the fighter's damage pool total `+0x3a24` and
  `n = 1 + 0.018 pool^2` below 40, else `0.7 pool` (FUN_002a3ee8). The counter DAT_00429df0 (s32 per side) is the coins a side
  holds: a spilled coin takes one from the hit fighter's side, a collected one gives one to the collector's side, and
  `ARENAMAN`'s init clears it only in round 1 (0x98 bytes from 0x429d90 when the round DAT_0041a0c8 is 1, else 0x58 bytes,
  which stop short of it), so a side keeps its coins over the rounds of a bout. No coin is spilled
  when that side's `+0x22c6` is 0 and differs from the other's and its counter is empty [L: a human side facing the CPU]; at most
  100 live (DAT_0046906c). The pickup (task vtable 0x4b5d20, update FUN_002a5388) lives 180 frames: it flies off at a random
  speed (gravity 0.003 a frame), bounces on the floor of mode 2 (the vertical speed x -0.875, at least 0.03125 up), fades over its
  last 45 frames and vanishes when it lands on a ring-out floor (surface class 12, which mode 2 answers and mode 0 skips). After
  its first 30 frames a fighter whose body (its x / z, the pickup's height clamped between those of matrix slots 17 and 5,
  at least 0.375 m apart, of its `+0xb94` array) comes within
  the pickup's radius + 0.6 m collects it (in mode 0x14 not the side DAT_0041971a once its `+0x39c8` reaches `+0x39cc`):
  sprite effect 0xe, its side's counter + 1 and one more pending sound in the `COINﾐｼｮﾝ` task (`+0x70` per side). Its HUD
  (FUN_002a48a0 sets up, FUN_002a4c38 updates) starts each side's number at 0 in round 1 and at the held coins later, rolls it
  toward DAT_00429df0 one coin a step (every frame, every 3 time units when within 10) and plays sound 0x24 for the pending
  coins. Command 6021, which no KH11 script uses, spawns a variant (FUN_002a4318 -> FUN_002a45b8, vtable 0x4b5cd8, update
  FUN_002a5a88: mode 0, no pickup). The remake ports neither: the arcade never turns rule 72 on.
* `0xCDCDCDCD` is the Microsoft debug-heap fill pattern for uninitialised memory: the table was written by a Windows (MSVC debug build) tool without clearing the padding [L].
* Polygon `attr` words: word 0 = surface class (`0x?f0ff003` for floor material ids `0x1f,0x2f,0x3f,0xf1..0xf3`, `0x30000000 | n` for walls
  with n = 0x00, 0x01, 0x05, 0x28, 0x39, 0x61, 0x69, 0x71, ...), word 1 = 1 for floors/0 for walls (0x10/0x11 seen), word 2 = `0xffff0000 | polygon index`
  [L for the meaning]. Normals are unit length; floors have `n = (0, 1, 0)`, ring-out/outer walls are axis-aligned boxes at the `minX..maxX` boundary.
* **Breakable group code** [C code; C on the data]: the high word of a polygon's third attribute (`+0x2e`) is 0xffff, 0 or a group
  word 1..13. A hit on the polygon (FUN_001c2ad0 -> FUN_00170e38: the commands 6022 / 6025, and FUN_002806c0 with power 1 for the SE id 0x62 of the motion commands 2018 / 2019 [C code; corrected 2026-12-24: read as unused]) posts code `surface`
  (word 0xffff) or `surface + 32 x word` (none for word 0), which FUN_00170760 matches against the byte 5 group of the breakable
  pieces (type 8): every one of the 27 stages with breakables carries their groups among its codes (0130: stone floor 0, soil 3;
  0102: the wooden deck 2). So the pieces are the debris of a floor material. The stage glb carries the codes as
  `extras.sc3_break_codes` (-1 = none); the remake reads them from the table (`StagePush.break_code_at`). Without a floor polygon
  under the point (over water or a ring-out floor, which mode 0 skips, or without a table) FUN_001c2ad0 returns class 15 and leaves
  the word unwritten, and the 6022 handler (B03 0x188428) posts with its stack word `sp + 0x1ac` as it is: the executor's scratch
  for its half-float decodes (low half `(m & 7) << 13`) or an earlier call's word, never cleared on the way to the call. Nothing
  comes of that post [C code, C data, 2026-11-21]: FUN_00170b48 -> FUN_00170760, the only reader of event type 3 (FUN_0016f0d8
  reads types 0 .. 2), breaks a group only on `(signed char) group == code`, a code `15 + 32 x word` (as s16) always has its low
  five bits 15, and the groups of the 27 stages are 0, 1, 2, 3, 8 and 32; it only takes 0x30 bytes of the queue's 0x800. So the
  port, which posts nothing then, does what the game does.
* **Surface class** [C code; L for the names]: bits 3..7 of the first attribute word (`byte +0x0c >> 3`, FUN_001bf720 after the polygon
  search FUN_001bb0f0; -1 without a polygon) select the class of the fighters' smoke: 0 stone, 1 pebble, 2 wood, 3 soil, 4 water,
  5 grass, 6 wire, 7 metal, 8 carpet, 9 ice, 10 lava, 11 sand (the class objects `SmokSto` .. `SmokSand`); the floors of every stage
  carry the classes of its smoke records (0344: wood and metal decks, records 34 / 39; 0216: stone, record 32). The stage glb carries
  them per collision triangle as `extras.sc3_surfaces`; the remake reads them from the table (`StagePush.ground_at`; without a table
  FUN_001bf720 answers class 0).
* **Ring-edge level** [C]: nibble 24..27 of a polygon's first attribute word (its `+0x0c`) is the level FUN_001bcbf0 gives a fighter
  whose root is under or over it (`DAT_00425d98[side]` in the music manager 0x425be0; 15 = keep the previous level): 0 inside the
  ring, 1 / 2 / 3 on concentric bands at its edge (a4/0014: radius 5.4..5.5 / 6.1..6.3 / 6.9..7.05 m; a4/0428: 6.1..6.74 / 6.74..7.38
  / 7.38..8.02 m). sc3_stage_ground_query hands FUN_001bcbf0 every polygon of the cell's list under the root up to and including the
  first floor one; the first level that is not 15 wins the frame [C code]. The bands are kind-3 polygons above the ring, which no
  floor mode 0 .. 2 answers [C data, 2026-11-21]: 46 of the 65 stage files have them (0.1 .. 23 m up, 14 m in 31 files, 12 / 14 m
  on 0102); on stages 14 and 26 (0250 / 0257, 0442 .. 0463) six of level 0 also cover the ring's middle 14 m up.
  It drives the danger music and the `WindRing` updraft of the spring physics (`model.md` 5.6); an emulator capture on a4/0428
  matches it (`model.md` 5.6, "Emitter capture").  Nibble 12..15 is the light zone (below), 24..27 this level; the rest of the
  word but the surface class is not decoded.  The stage glb carries
  the levels per collision triangle as `extras.sc3_ring_levels` (triangle i = polygon i); the remake reads them from the table
  (`StagePush.ring_level_at`).
* **Light zones** [C code; C data; C capture, 2026-12-26; ported: `remake/engine/light_zones.gd`]: nibble 12..15 of the same attribute
  word is the zone of the ground, taken with the ring-edge level by FUN_001bcbf0 (`+0x1c8 + 4 side` of 0x425be0; 15 keeps the last): 1 dark, 2
  bright, else common.  FUN_001bddf0 (from FUN_001be3d0 of the world step after the ground pass, for a fighter with a model) moves the
  side's light level `+0x1a0`, 1 at the stage set-up.  Entering a zone it runs to the zone's extreme (dark 0.5, bright 1.75) by a tenth of the way
  a frame, and once within 0.01 of it back to the zone's rest (0.9, 1.25) by a hundredth; leaving one it first overshoots the other way (1.2
  out of the dark, 0.8 out of the bright), then goes to 1: the eye getting used to the light.  The numbers are a row of 0x24 bytes per stage id at A10 0x425390; the stages 19
  and 24 have a milder dark (0.85; 0.9 with the rest 0.91).  The end of the wind root's update (FUN_001f0648) writes the level into the light evaluator's factor
  `+0x10c` of the fighter's channel (FUN_00144630, `root-a4.md` 4.1).  There a **fall** takes its place: with the body point `+0x4454` below a depth the level is 1 less the share of the
  way down, by the stage id: from 2 m to 10 m, at most 0.5; on 2, 8, 13 .. 15, 18 .. 21, 23 and 25 at most 1 (black); on 3, 4, 9 .. 12, 16 and 22 from 1 m to 7.65 m, at
  most 0.95; on stage 0x10's layout 1 from 0.2 m to 1 m, black.  Against the game: every step of both sides' words on 0414 (stage id 24, scenario `dark_zone`,
  `work/captures/dark_zone1.sc3cap`, `SC3_ZONE_CAPTURE`: 1386 steps, 1226 of them in the dark) bit for bit; the fall's levels on save states.
* Verified: the polygons overlay the visual ring/walls exactly (`docs/samples/a4/a4_0284_collision_overlay.png`; red = floor-like (|ny| > 0.7), blue = walls).
  Polygon counts: 105 .. 490 per stage (14,921 in total), cells 111 .. 1,569.
* Floors are at a constant `y` per ring (e.g. 15 in a4/0284), vertical walls/boundary boxes continue below and above (y -31 .. 25 seen) -> ring-out is
  the ground query's: a fighter below a triangle of the surface class 0xc, or below y = -3.0 in phase 3 (`06` 5 [C code]).
* a2/0038..0043 carry an identical 132,352-byte table (cell 1.0, 490 polygons): a default arena for the sky-only stages.

## 7. Camera track files (116 non-container files) [C]

```
u32 1; u32 n_blocks (1, 2 or 4); n_blocks x { s16 moving; s16 end; u32 size };  zero fill up to 0x48
block (size bytes each, back to back from 0x48): u16 1, u16 2, u32 frames, f32 0.9, u32 1, u32 0, u32 128, u32 frames*24, u32 0   (0x20 byte header)
  then frames x { f32 eye.x, eye.y, eye.z, target.x, target.y, target.z }
```
`block.size == 0x20 + frames*24`, file length = `0x48 + sum(size)`; 116/116 verified. One frame a tick, 59.94 a second [C capture: `track_intro1.json`, `track_ranking1.json`, "The tracks that move with the stage"]: slot K+1 tracks have 600-690
frames (10-11.5 s; one 376, one 1200), slot K+3 tracks 1799-2401 frames (30-40 s). 7 of the K+1 tracks have a static target (look-at point), 5 of the K+3
tracks have a static eye (rotating "turret" shots, e.g. a4/0017: eye fixed at (0, 0.87, 0), target orbiting at radius 10; a4/0003: eye (0, 6.5, 0), target walking
the perimeter of a 30x30 square). The 2-block files (13) and 4-block files (a4/0781, 0795: 4 x 500 frames) hold several shots concatenated. Interpretation as eye/target (and not
position/rotation as `chunk-container.md` 4.2 states) is supported by the orbit paths and the unit-ish distances; no field of view or roll is stored.
Export: `python3 -I tools/a4_parse.py track <file> [csv]`. Every stage slot K has two: K+1 (376..690 frames, 10 s) and K+3 (1,799..2,401
frames) [C data]. **Who plays them** (2026-10-19) [C code]: the camera director's track slots. FUN_00224300 loads slot K + 1
(`sc3_stage_slot_ex(stage, variant) + 1`) for the **stage intro** (director mode 1 -> FUN_00224188: sub-camera 3 a MotionCamera
"StageIntro" alone, slot 3 of type 3), FUN_00224628 loads K + 3 for the **panorama** (director mode 0xd, slot type 13; started by
the screen task FUN_002861a0 [L: a menu / ranking backdrop]); both play the file as the director's track format 0 (the block
table `n_blocks x {moving, end, size}` = the segments, keys from +0x48, each block's frame count at its +4, 24-byte frames eye /
target in metres), one frame per game frame (DAT_00399570), looped, keys more than 1.8 m apart snapping instead of
blending; the MotionCamera keeps its fixed 54.77-degree horizontal fov (0x425b1893) and no roll, which is why none is stored
(`05-rendering-audio-ui.md` 3.2). Ported: `ThrowCamera.setup_track` / `track_slot` (`engine/throw_camera.gd`), equal to the
file frame by frame on 0103 (601 frames) and 0781 (four blocks, 2,000 frames) with the loop, and on **all 116 track files** (2026-11-03: 111 equal to the file, with the loop; 0177 / 0184 / 0191 have 39 frames whose eye lies below the floor, which `motion_step` lifts to y = 0 (FUN_0022abd8 keeps the eye above the floor and the stage's ground, here an empty world); 0131 / 0138 have 24 frames whose keys are more than 1.8 m apart, so the camera shows the next key (the cut rule above)) (`tests/test_throw_camera.gd`,
`SC3_A4_DIR`); the viewer's `--camera=intro=<a4 file>` / `--camera=panorama=<a4 file>`
(`docs/samples/remake/viewer_0008_stage0102_intro_camera_0103_frames_60_300.png`). The viewer also follows one with
`--track=res://assets/track_NNNN.csv`, one frame per tick from the stage's first frame, as the game (the block's 0.9 is unused); on 0102
with 0103 / 0105 some views show the frame background (4.1 "Frame background"; black in the viewer before 2026-10-30) where the
sky planes end or a camera zone hides them [L].

**The tracks that move with the stage** (2026-12-22).  A segment whose `moving` is not 0 stands in the frame of the scene's instance
motion (3.2): the player takes both keys, eyes and targets, through `M^-1` (the render context's +0x414) before the 1.8 m cut and the
blend (B03 FUN_00225388; format 1 asks the table's first row for all its keys, FUN_00224de8; format 2 has no such rule), without an
instance motion through nothing; `end` 2 is the cross-fade of the segment's end (`05-rendering-audio-ui.md` 3.2) [C code].  Set in the
files [C data]: the intro and the panorama of 0040, 0250, 0564 and 0592, which have an instance motion, and the intros of 0578, 0606,
0613, 0626, 0640, 0647, 0750, 0764 and 0792, which have none; 0102's, 0257's and 0428's are 0: their camera stays in the world.  So on
those four stages the camera goes round with the surroundings.  Checked [C capture, `tools/track_capture.py`, `test_throw_camera.gd` with
`SC3_TRACK_CAPTURE`]: nine stage intros of a Standard run (`track_intro1.json`, the four among them, 3,226 frames, keys within 0.000008 m)
and four rankings (`track_ranking1.json`, 0040 three times and 0250, 6,006 frames, within 0.000004 m but for the 1 .. 3 % that were
read while the game wrote them).  In a bout the cameras step before the stage's tasks, so the keys take the `M^-1` of the frame before; in
the ranking the stage steps first and they take the same frame's [C live: the order in which the words change within 55,000 reads].
[corrected: the port played every track in the world: up to 3.3 m off in 0040's intro, 1.1 m in 0250's]

## 7.1 glTF export and what is still missing for a faithful look (`tools/sc3_gltf.py stage_gltf`, 2026-10)

* Every draw command (op 0x02) becomes geometry with the texture state in force; 1,124 draws / 1,012 packets in 0102, none unresolved; the
  collision polygons become the `collision-colonly` node. Vertex colours (128 = 1.0, up to 2.0, divided by their material's `colour_scales` factor above 1, 4.2, the alphas by `alpha_scales`, 4.1) carry the
  baked shading; the VU1 lighting of op 0xb is applied at run time (4.2, `stage_shade.gd`), so the glTF materials are unlit.
* **GS blend state**: materials follow ALPHA_1 / TEST_1 of the descriptor (4.1, `sc3_gltf.stage_material`); modes glTF cannot express carry a
  material-name suffix (`__add`, `__sub`, `__mul`) that `remake/viewer/viewer.gd` maps to `BaseMaterial3D.blend_mode` (and plain alpha
  transparency: Godot's glTF importer uses ALPHA_DEPTH_PRE_PASS for BLEND, which draws full-alpha texels of an additive texture opaque).
  UVs are scaled per draw by `texcoord_scale` (tiling, sprite-sheet cell 0). Additive spray (0102 idx 80 = texture 15) and fire sheets now blend;
  the sea glints (descriptors 7, 8, 12) play their flip-books.
* **Texture animation** (`extras.sc3_stage_tex`, `remake/engine/stage_tex.gd`): every UV-animated (descriptor, block) gets its own
  material (`stage_tex_NN_uvK[__mode]`) and the runtime sets its `uv1_offset` to the op-8 offset x the bind's UV scale; every
  animated descriptor carries its frames (one PNG, frames top to bottom) and counter, and the runtime swaps the albedo texture of its
  materials (0102: 66 UV animations, 3 flip-books; 0216: 71 / 3). An op 8 steps only while its block is drawn, as in the game (each
  entry carries its node and op-6 sphere; 4 "UV offset"), a UV table's every frame [corrected 2026-11-28: the port stepped every op 8 every frame [L]].
* **Env-mapped passes** (VU1 program 3, 4.2): exported with the env vector and the base pass's UVs, drawn by the env shader of
  `stage_tex.gd` (C = Ad from the base pass's texture alpha x vertex alpha).
* **Draw order inside a node**: the primitives of a node follow its draw commands (before 2026-10-18 they were sorted by material
  key, which put an additive dust beam of 0640 above or below its shadow decals by chance). Godot does not keep the order of one
  node's blended surfaces (they share the node's depth) [L].
* Not reproduced: FBMSK (op 0xc) and the clamp at 255 of every single blend (`05` 3.5) [corrected 2026-12-22: "the destination alpha
  of the 393 non-env `C = Ad` draws ... the fog of op 0xb (mode bit 2 clear) and the lighting of the skinned packets", all ported].
* **The skinned nodes' materials** (`StageAnim._skin_mesh`, 2026-12-21): a skinned node's mesh is rebuilt on its instance every
  frame, and Godot's MeshInstance3D cuts its surface overrides to the surfaces the mesh has as each one comes back, so
  `StageAnim` puts them back after the rebuild [corrected: only the first surface's was kept, and from the second frame on 98
  surfaces on 11 stages (0157, 0164, 0202, 0236, 0284, 0298, 0344, 0442, 0474, 0488, 0660) drew the glb's own material in place
  of `StageShade`'s, port]. 18 of them are in nodes drawn at the start: a weapon on 0442's table, the poles, trims and crests of
  0488's banners and 0660's sword were too dark, by up to 74 levels; the other 80 are in nodes hidden there [C render: 20 close
  views of the three stages equal, pixel for pixel, those with the overrides put back by hand;
  the stages' pixels of the game's save states are compared since, median differences of 3 levels at most on 26 stages, `tools/test_state_capture.py` `scene`, 0442 and 0660 among them]. 35 of the 98 have the game's mip levels. `tests/test_stage_anim.gd` `_skinned_overrides`, `tests/test_draw_layers.gd`
  `_stage_skinned_all`.
* **Node matrices: rest pose only** (3.2): `a4_parse.node_streams` walks both node streams and `draw_mesh` places every packet by its
  node's rest matrix (positions `p x M`, normals by its normalised rows or left as they are, 3.2 "A rigid node's normals"). Before that the exporter treated packets as world space and
  52,838 of 82,617 draws stood at the wrong place (0102 drew a "pavilion" over the start points, `docs/samples/remake/
  viewer_0008_stage0102_start_p1_deck_layers.png`; the Clock Tower 0040 piled its gears at the centre, 0428 showed a fragment of its
  arena, `viewer_0008_stage0040_0428_node_matrices_before_after.png`). The stage animation `(0x12)`, the occluders `(2)` and the modifier
  programs `(0x13)` run in `remake/engine/stage_anim.gd` (3.2; checked frame by frame against the game on 0216 and 0428). Collision of 0102: the walkable floor at y = 0 (x -8..8, z -10..16) coincides with the
  visible deck (`stage_tex_95`); flat collision at y = 12 / 14 has no visible geometry (ceilings / limits [L]); planes at -0.5, -5.46,
  -11 span the whole area; the visible sea surface outside the hull is the additive layer at y = -6. (The viewer used to stand the
  fighter beside the hull on the sea surface, (15, -6, 3); it now uses the game's start, `--pos=15,-6,3` shows the old view.)

## 8. Reproduction

```
python3 -I tools/olk.py extract root.olk <dir>                  # -> <dir>/a4/NNNN.bin
python3 -I tools/a4_parse.py summary <dir>/a4                    # coverage statistics (all 181 files)
python3 -I tools/a4_parse.py export  <dir>/a4/0000.bin out/      # stage.obj/.mtl, tex_*.png, collision.obj, wire_top.png, wire_side.png, camera csv
python3 -I tools/a4_parse.py catalog <dir>/a4 docs/data/a4_catalog.csv
python3 -I tools/a4_parse.py sheet   <dir>/a4 sheet.png          # all stage wireframes
python3 -I tools/test_a4_parse.py                                # unit tests (SC3_A4_DIR=<dir>/a4 also validates real files)
```
Remake notes: stage = static world mesh (triangle strips, UV, vertex colour, optional normals) + texture list (segments) + draw order (command stream) +
collision polygons (+ grid) + lighting table + sound bank, each packet placed by its node's world matrix (3.2). The export bakes the rest matrices (7.1); the stage animation and modifier programs that move, hide and fade nodes (3.2: ships rocking, gears, clock hands, birds, occluders, camera fades) run in `remake/engine/stage_anim.gd`; the stage effect objects (3.1) run in `remake/engine/stage_fx.gd` (3.3), in the bout viewer and, with the
screen filters, the gimmick objects' sounds and smokes, in the scenes without fighters (`remake/engine/stage_run.gd`, 3.1 "Every scene").
Texture binding is exposed through `stage.mtl` (one material per descriptor), so a simple OBJ+PNG import gives a textured scene.
