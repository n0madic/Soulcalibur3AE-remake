# Character / weapon model blob (`0x0b1c0e09`) - skeleton, skinned and rigid VIF packets, textures

Used by: `root.olk` sub-archive 5 chunk 0 of the **CHAR** (322 files) and **WEAP** (233 files + 4 old-magic) packages
(`root-a5.md`), nested inside CHAR chunk 9 (weapon of the fighter; also a file of its own, `weapons/weapon_NNNN.glb`, 5.9). The same container family is used for stages
(`stage-geometry.md`, a4) and event props (`a3-scene-package.md` section 6); the header words, the GS texture pack, the footer and the VIF
packet shape are shared. This document adds what the character blobs contain on top of that: a **bone table**, **skinned packets**
and a **node / palette / material table**.

Parser: `tools/a5_parse.py` (`Model`, `parse_bones`, `scan_nodes`, `parse_drawlist`, `parse_pkt_skinned`, `parse_pkt_rigid`).
Statistics of the parser over the whole archive: **555/555** model blobs parse; **105,815** DMA packets reachable from the draw lists =
76,516 skinned + 29,299 rigid + **0 unparsed**; **12,350/12,350** textures decode; 51,491 named bones.
Legend: **[C]** confirmed (script over the stated population, or exact match with the decompiled engine code), **[L]** likely, **[H]** hypothesis.
Visual verification: textured software renders (`docs/samples/a5/a5_0008_pose_clip006.png`, `a5_weapons_*.png`) show correct geometry,
UVs and palettes (a katana with its tsuba and wrapped grip, a halberd, a staff, a sword; Mitsurugi's face, hair, hakama).

## 1. Layout [C]

```
0x000      header, 20 x u32 (0x50 bytes) + zero padding up to w10
w10        node table  [w10, w18)      w10 = 0x100 (301 CHAR) / 0x80 (21 CHAR, all WEAP); w18 = w10 + w3
w18        draw-data area [w18, w8)    DMA/VIF packets, 16-byte aligned chains (section 4)
w8         bone table   [w8, w9)       0x40 bytes per bone slot (section 5)
w9         GS texture pack [w9, w13)   '03 04 04 00' (gs-texture-pack.md, section 6)
w13        footer: u8[8] build time, NUL-terminated ASCII author tag, bone-name strings (CHAR), junk; blob ends in the chunk padding
```

### 1.1 Header words [C unless noted]

| word | off | value (CHAR 0008 / WEAP 0368) | meaning |
|---:|---|---|---|
| w0 | 0 | `0x0b1c0e09` (byte 1 = 0x0e in 320 CHAR / 233 WEAP, 0x08 in 2 CHAR) | magic |
| w1 | 4 | CHAR `0x01020000` (309) `0x01010000` (13); WEAP `0x02010000` (199) `0x0202/0203/0206_0000` | flavour: byte 3 = 1 CHAR / 2 WEAP (model class) [L] |
| w2 | 8 | `0x00b80019` / `0x00010001` | **high 16 bits = number of bone slots = index of the last named bone + 1** (184 in 0008; 1 for a one-bone weapon) [C 555/555]; the bone table area `[w8, w9)` is slightly longer than `slots*0x40` (0x20..0x1c0 extra bytes = the 0x20-byte extended spring records, 5.6). Low 16 bits (0x19 = 25 in 0008, 0x13 in 0009) unknown [H] |
| w3 | 0xc | `0x3198` / `0x20c` | size of the node table: `w18 == w10 + w3` [C] |
| w8 | 0x20 | `0xd9d60` | start of the bone table = end of the draw-data area [C] |
| w9 | 0x24 | `0xdcb80` | start of the GS texture pack [C] |
| w10 | 0x28 | `0x100` / `0x80` | start of the node table [C] |
| w11, w12 | 0x2c,0x30 | `0xbc0`, `0x390` | the **transform stream** (w11) and the **draw stream** (w12, up to w11) of the node table, the two tuple streams of the stages (`stage-geometry.md` 3.2); the draw stream's section tuples (0xd, a, b) split a model's draws into sections (2.2 "Draw sections") [C data: all 555 models walk from w12 to w11 in the stages' tuple sizes; corrected: "start of attribute / draw-list area" H] |
| w13 | 0x34 | `0x138bf0` | footer offset [C] |
| w14 | 0x38 | 0 (all 555) | offset of the **colour table** of the select's EDIT COLOR (1.2); set in 49 of the 789 files of the console's archive that start with a model, in the modified "Deluxe" image [C data], in none of the arcade's |
| w15 | 0x3c | `0x4c` (all 555) | constant [C] |
| w16, w17 | 0x40,0x44 | `0x380`, `0x38c` | offsets inside the node table (first node records) [H] |
| w18 | 0x48 | `0x3298` | draw-data start (= w10 + w3) [C] |
| w19 | 0x4c | `0x100` | = w10 [C] |
| 0x50.. | | | table of node-record offsets (e.g. `0x100, 0x12c, 0x158, ...` = the palette lists, see 3.1) |

The footer (`parse_footer` in `a3_parse.py` is the same): build time `day, month, u16 year, sec, min, hour` (2005-05 .. 2005-12 for the models) and
an artist tag (12 different tags in a5; the names are not repeated here).
The tag is the modeller, **not** the character.

### 1.2 The colour table (w14): EDIT COLOR [C code + capture, console]

The console's select offers each fighter two more colours, EDIT COLOR 1 / 2: the colour numbers k = 8 and 9 (`FUN_001d3dc0` takes the
CHAR slot s0 + 8 + (k & 1) for them).  Their files hold palettes to mix, not colours: shown as they are, Lizardman's bodies 680 / 681 are
red, green and blue in patches.  The body's loader (its call at 0x1df288) and, for the id 0x38 alone, the weapon's (0x1de1a0) hand
the loaded model to `FUN_002dac30(model, id, k)`, which mixes them once [C code].  No arcade file has the table, so all of this is the
console's; the port does it when it converts the files of `make console-assets` (`tools/edit_color.py`).

The table lies at w14: `u8 rows, u8 blocks, u16 size / 16, u32 offset of the rows, u32 offset[blocks]`, every offset in the blob.
* **A row** (12 bytes) is a palette: `u8 part, u8 bits (8 = 256 colours, 4 = 16), u8 copies (5), u8 0, u32 the palette the texture pack
  uploads, u32 the copies`.  The five copies follow one another: **red, green, blue, white, black**.
* **A block** is a set of lighting constants: `u8 part, u8 flags (1 ambient, 2 diffuse, 4 specular), u8 n, u8 copies (5), u32 place[n]`,
  then from the next 16 bytes five vec4 per flag.  The places are the own constants of the material entries of op 0x0a (2.2): 16 bytes of
  ambient, 16 of diffuse, the specular's first 12.

`part` picks one of the fighter's colours (1 or more, the first one past their number).  The default colours are the executable's
(SLUS-21216, the pointers at 0x53f800, the first table for k = 8 .. 11): 25 fighters x 4 columns; `FUN_002d8188` finds the row by the id, the
id 0x38 asking for 14's.  A colour word is 14 bits of hue (/ 2730, so 0 .. 6), 9 of saturation and 9 of brightness (/ 511) (`FUN_0011b638`).
The remake holds none of them: `tools/edit_color.py` reads them from the player's image.

The mixing (`FUN_002da828`; palettes `FUN_002d83b0`, constants `FUN_002d8d28`):
1. the hue lies between two copies: 0 .. 2 red to green, 2 .. 4 green to blue, 4 .. 6 blue to red, at `t` = its place between them;
2. both copies' colours go to HSV (`FUN_0011b328`), the hue is mixed the shorter way round, saturation and value straight, and the result
   goes back to RGB (`FUN_0011af98`);
3. it moves to the white copy by 1 - saturation, then to the black one by 1 - brightness;
4. a palette's bytes are cut, not rounded; the alpha (a constant's w) is the first copy's.

**The constants carry a slip of the game** [C code + capture]: `FUN_002d8d28` turns only the first copy into HSV; the second call is missing, and
the three words it mixes with are whatever the stack holds, the red, green and blue of the last palette colour made.  They are
mixed as a hue, a saturation and a value, so the constants depend on the palettes' order.  The port does the same.

**Checked on the console** [C capture 2026-12-25, `console_colours1.json`, `tools/console_capture.py patch --step2 --demos 56 --edit-colours`
and `colours`]: every palette and constant the console held for k = 8 and 9, 98 places in the bodies 680 / 681 and 20 in the weapon
1268, equals the port's to the byte (`tools/test_edit_color.py`, `SC3_COLOUR_CAPTURE` with `SC3_CONSOLE_ISO`).  It takes the EE's
arithmetic: products and sums cut, `add.s` with the smaller operand's low bits dropped, and the hue's scale 1 / 2730 cut as the executable
has it (the nearest float32 left 167 bytes of k = 8 off by one).

## 2. Node table [C for what the parser uses, L for the rest]

The table `[w10, w18)` is a **stream of `(type u32, value u32)` tuples and inline blocks**, forming one *node* per drawn part (a hair
lock, an armour plate, the torso ...). The runtime fills the matrix slots; the file only holds the pointers. Observed tuple types
(the same vocabulary as the a4 attribute tables): `1` = offset of the next node record, `3/6/7/8/9/0xa` = pointers to 4x4 matrix
slots (zero-filled or identity in the file: they are *runtime* matrices, e.g. at 0x1150 identity, 0x1190 zeros), `4` = pointer to a
sub-record, `5` = flag, `0xb` = **pointer to the draw list of the node**, `0xd` = pointer into the texture pack. A node
record starts with the flag word `0x405` (or `5`) and continues with `(1, next) (4, sub)` and a **bone palette**:

### 2.1 Bone palettes [C]

`u16 (count << 8) | 7` followed by `count` bytes, padded to 4 bytes: the list of **bone indices** that this node's vertices may reference
(`0xff` = unused slot 0). Example (Mitsurugi hands): `07 12  ff 22 24 1e 2b 25 9a 1f 23 07 21 2c 27 28 2a 26 29 20` = 18 entries = fingers + wrist.
Lists exist both inline and in the table that starts at 0x100 (`01 01 03 12 | 18 bytes`). In 0008: 15 palettes (sizes 8..28) for 30 draw lists.
`scan_nodes` finds a palette by the `(count<<8)|7` pattern and associates it with the **nearest preceding** draw list pointer [C: all
vertex palette-slot numbers (`flags >> 2`, up to 27 = 108/4) are smaller than the associated palette length in the files that were checked;
the association rule itself is a heuristic, nodes without a palette have only rigid packets]. Bone indices in a palette go up to the slot count
(`w2 >> 16`, 196 max): an earlier parser limit of 0xb8 (184) dropped the palettes of larger skeletons (e.g. 0148) and paired their draws with the wrong
palette; fixed, every skinned draw of the 168 unique CHAR models now has a palette. Node record order: `0x405`, `(1, next)`, `(4, sub)`, palette, matrix
slots `6/8/9/a`, `(0xb, draw list)` - the palette belongs to the draw list that follows it.

### 2.2 Draw lists and material entries [C]

`(0xb, ptr)` -> a **draw list**: the command list FUN_001088e0 walks (`{u8 op, u8 size, u16 arg, payload}`, the sizes of ops 1 / 2 /
4 / 5 / 6 / 9 fixed, `a5_parse.LIST_SIZES`; `stage-geometry.md` 4.1's table) up to its op 0 (normally the word `0x400`); every op
0x0b (or 0x0a, "An entry's own lighting constants" below) starts a material **entry** [C code, C data; 2026-11-28, corrected: "consecutive material entries terminated by a word that
is not `xx xx xx 0b`", read as the fixed layout below]. Over the 555 models the lists hold 23,414 entries: op 0x0b, 3 and 1 once
each, then either op 5 (22,814: the DMA chain of the entry's packets) or one op 2 per packet (600 entries, 1,875 packets: the
section-2 layers, "Section 2: the EE's triangles" below), and 117 op 8 (UV animation, `stage-geometry.md` 4.1) between op 3 and
op 1 in 24 files (a5/0098 .. 0104, 0170 .. 0176, 0278 .. 0282, 0350 .. 0353, 0400, 0480, 0592 .. 0597). The fixed layout read op
2 as op 5 with a chain 0 and an entry with an op 8 with the animation's words as its program and chain, so those 600 + 84 entries
had no geometry and the 210 + 64 entries after them in their lists were lost (`a5_parse.parse_drawlist` walks the commands now;
Hwang's hair strands, Night Terror's wing flames, a5/0592's texture 0x690 among them). The usual entry
(variable length, flags in `w0`):

```
w0   0x0087_0c0b | 0x0083_080b | 0x0089_080b | 0x0183_080b ...   draw-list op 0x0b (size byte 1): the lighting constants
       byte2 = flags: 1 ambient, 2 diffuse, 4 specular, 8 env, 0x10 another table (0x80 set throughout); one u16 index each,
               in this order, from w1 on (0x87: three -> the third in the following word)
       byte3 = mode: bit 0 doubles the colours (x 1.9921875), bit 1 leaves out the evaluator's ambient [C code: FUN_00109100]
w1   u16 ambient index, u16 diffuse index (0x00010000: entries 0 and 1)
[idx u32]                       u16 specular index (0..7) when flag 4 is set
w3   0x06011403 (0x03000c03 without uv scale)
tex  u32, tex u32               blob offset of a GS **texture descriptor**; both equal. descriptor index = (tex - w9)  [C: 82/82 in 0008]
[u f32, v f32]                  UV scale in units of the TEX0 size (0.0625 = 1/16, 0.125, 0.25, ..), "UV scale" below [C code]
[op 8]                          a UV animation (117 entries), "UV animation" below
w8   0x00420401 | 0x00410401 | 0x00010401 | 0x00030401 | 0x00020401   op 1, the VU1 micro-program (stage-geometry.md 4): arg byte 2
                                bits 0..3 = program (0 unlit, 1 lit, 2 lit + highlight, 3 the env pass), bits 5..6 the table
                                (0 / 1: set A, the rigid packets; 2 / 3: set B, the skinned ones; tables 1 and 3 hold the
                                back-face culled programs, "Back-face culling" below) [C code + the captured tables]; bit 0x80 adds 6, the
                                same program without the fog word, in the files always with op 0x0b's mode bit 2 (`root-a4.md` 4.1); the loader sets
                                it on every draw of a fighter or weapon and clears the packets' FGE: they take no fog (`root-a4.md` 4.2) [C]
w9   0x00000805                 op 5: the entry's DMA chain follows
chain u32                       offset of the DMA chain of the entry
```
(or in section 2, in place of op 5: one op 2 `{0x02, 0x18, u16 qwc; f32 x, y, z, r (all 0); u32 packet}` per skinned packet).

**An entry's own lighting constants** [C code, C data; 2026-12-25, corrected: ops 7 and 0x0a "not decoded"]: op 0x0a `{u8 0x0a, u8 size,
u8 flags, u8 mode; u32 ptr}` starts an entry as op 0x0b does, with a blob offset where 0x0b has its indices: at `ptr` the constants
themselves lie one after another in the flags' order, ambient 0x10 bytes, diffuse 0x10, specular 0x20, env 0x10 (B03 FUN_001088e0 case
10 -> DAT_70001c0c = FUN_001098a8 / FUN_001098f0 -> FUN_00108dd0; the mode bits as FUN_00109100's).  Op 7 is the same with the constants
inline from the next 16-byte boundary, `(p + 0x13) & ~0xf`; no file read so far has one.  No model of the arcade has either; the
console's weapon 1267 (`a3-scene-package.md` 3.3) has 5 entries with op 0x0a of 21, whose textures and chains the parser had given to the
entry before them (`a5_parse.parse_drawlist` `own`, `light_op`; `test_a5_parse.py`).

**UV scale** [C code, C data; 2026-11-29, corrected: "applied by the VU program [L]", and the port left it out]: op 3 with arg byte
2 != 0 writes its floats to the scratchpad's 0x700002a0 / a4 (FUN_001088e0 case 3; FUN_0010a710 sets them to 1.0 at the frame's
start, an op 3 without them keeps the last ones), op 1 latches them into quadword 18 of the VU1 constant block (FUN_0010ac90),
set B's setup program loads it into vf15.xy (`lq.xy vf15, 18(vi02)`) and its programs scale the packet's ST by it before the
perspective divide (182: `mul.xy vf03, vf03, vf15`; 442: `vf24.xy = vf25.xy + st x vf15.xy`), as set A's do for the stages
(`stage-geometry.md` 4.1). In image units the factor is `uv x 2^tw / w` (`a4_parse.texcoord_scale`, `a5_parse.desc_scale`): of
the a5 models' textured draws other than env passes 17,683 have 1 and 569 not, 504 of them on REGION_REPEAT descriptors (the
tile = the image): 2 x 2 219 (Rock 0050 .. 0055 / 0230 .. 0235, 0086 .. 0090, 0266 .. 0270, 0424 / 0425 ...), 4 x 1 66, 1 x 2
66 (0116 .. 0157, 0296 .. 0337), 4 x 4 60, 2 x 1 36, 8 x 8 18, 1 x 4 12, 3 x 2 6, 10 x 1 1, and the sprite sheets' cells 1/8 x
1/8 58, 1/8 x 1/6 15, 1/4 x 1/4 12; the 240 entries whose op 3 has no floats are all untextured (TEX0 0), so the scale they
inherit samples nothing. **Port**: `a5_parse.draw_uv_scale` multiplies every non-env draw's UVs by it (the glb's TEXCOORD_0,
`a5_parse.Model.posed_mesh` / `rigid_mesh` too; the textures repeat); save state 404's Rock (P2) fits the game's picture at 6.26
against 6.61 (`SC3_STATE_RENDER`), his fur and cloth tiled as the game's.

**UV animation** [C code, C state, C data; 2026-11-29]: an op 8 between op 3 and op 1 (`stage-geometry.md` 4.1, FUN_00108bc8:
arg byte 2 = mode, byte 3 = columns, its floats stepped by dt each walk of the list) hands its offset to the entry's draws.
The 117 fighter entries with one select program 5 (tables 0 / 2 / 3: args 0x05, 0x85, 0x45, 0x65), whose run-time table words
(B03 0x391b80, read from the save states) run program 0's micro-code (set A 683, set B 290 / 442) with flag 0x800000 clear, so
FUN_0010b190 puts `offset x UV scale` into quadword 4 (vf25 in set B) and the vertex colour is program 0's `vc x A`. Modes: 73
sheets of 8 columns and 12 of 4 (mode 1: Night Terror's wing flames 0592 .. 0597 8 x 8 at 16 / 24 / 32 frames a second, 0104,
0170 .. 0176, 0350 .. 0353, 0480) and 32 scrolls (mode 0: Night Terror's wing texture 0x610 at (-0.5, -0.3) a second, 0098 /
0278 at 0.2, 0104). **Port**: `a5_parse.parse_drawlist`'s `uv_anim`, `sc3_gltf.light_keys` gives such a draw its own material
whose constants carry `uv` (mode, columns, floats, the image-unit scale), `FighterLight.step_uv` runs `StageTex.uv_step` on each
drawn frame (the viewer's bout and the character select) into the shader's `uv_offset`, and `FighterLight.lighting` lights
program 5 as 0 (regression: the port lit those draws as program 1); StageGlow's marks follow the offset (`uv_offset_of`).

In 0008 there are 30 draw lists with 82 entries (79 with a chain, 34 distinct chain starts for the textured skinned parts).
Entries with `w0 = 0x0089080b` always reference the same descriptor (0xe0f10 in 0008) and rigid packets: a shared extra pass (shadow / outline
/ envmap) [H]. **Resolved (2026-10)** [C data, L for the env vector]: the pass is a **sphere env map** (gloss): its 32 x 32 texture is a
highlight (0074: a radial spot; 0008: metal streaks on black), its UV scale 1/32 in TEX0 units = 1, and its descriptor's ALPHA_1 mostly 0x58
= `Cs Ad + Cd` ("The env pass's blend" below), so it is added in proportion to the frame alpha the draw before it wrote (that texture's alpha = the gloss mask). It has
its own DMA chain (the same mesh again): 3,238 rigid and 1,337 skinned pass draws in the CHAR models, 552 / 114 in the weapons of the first
400 files. Exported as primitives of their own with an env material per (pass texture, previous texture) (`sc3_gltf.env_keys`,
`extras.sc3_env`) and drawn by the stage env shader (`engine/stage_tex.gd`: `uv = -(0.5 + 0.5 e.xy)` of the view-space normal, additive,
x the previous texture's alpha) [L: the fighters' VU1 program is assumed to map the normal like the stage's program 3 with k = 0];

**The env pass's blend** [C data, 2026-12-06; corrected: "its descriptor's ALPHA_1 = 0x58" for every pass, port]: the pass blends
by its own descriptor's ALPHA_1 like any draw (its packets' PRIM 0x7c: TME, FGE, ABE = 1, tag word 0x303e4000; no fighter draw list
has an FBMSK, op 0xc). Of the 4,922 pass draws of the DVD's models 4,687 are 0x58 (`Cs Ad + Cd`), 84 0x89 (`Cd As`: Seong Mi-na's
0014 / 0016 / 0018, Yoshimitsu's 0086 .. 0091, Setsuka's 0146 / 0148 / 0150, with their halves +180, and Night Terror's 0176), 84 0x09
(`Cd As + Cs`: Yoshimitsu's 0086 .. 0090 and Nightmare's 0092 .. 0096, even slots, and their halves), 43 0x0a (`Cs`, opaque: Rock's
0050 .. 0055 and their halves, weapon 0425) and 24 0x48 (`Cs As + Cd`: Maxi's 0027 / 0029 / 0031, Rock's 0050 / 0052 / 0054 and their
halves). A Cd x As pass never reads Ad: its sphere map is the gloss as a factor on the frame. 0176's (descriptor 0x1c90, 14 passes)
is black, RGB 0, with alphas 0x6d .. 0xfd, so the armour under it is scaled by 0.85 .. 1.98 (As = At Av / 128 [L: Av = 0x80, program
3's constant vertex colour vf21 = (b, b, b, w) x 128]); every texture of an env pass with alphas above 0x80 (156 draws: all the 0x89
ones, 72 of the 0x09 ones; up to 250, 0176's to 0xfd) belongs to a Cd x As pass. The port drew every fighter pass as 0x58 with the
descriptor's material texture: on 0176 the `__mul` one (RGB := its alpha, clipped), added at Ad 1 over the base pass, so Night
Terror's armour drew nearly white (the reported bug; the suspects k (op 0xb flag 8: row 0, scale 1), the UV scale and the section-0
blends' Ad play no part); Rock's 0x0a chain and boot claws were added over their base (whose alpha is 0 at the claws: invisible)
where the game draws them opaque. **Port** (2026-12-06): `sc3_gltf.env_blend` reads the descriptor's ALPHA_1 (an equation without an
env shader raises), `env_materials` gives a 0x58 pass `add`, `dest_alpha` and `base`, a 0x48 one `add` alone, a 0x89 / 0x09 one
`mul` (and `plus_cs`), a 0x0a one none (opaque); a pass blended by As gets a texture of its own (`<image>_env`: the descriptor's RGB
with the GS's alpha byte) and `alpha_scale` 255 / 128. `StageTex` draws the Cd x As passes as Godot's premultiplied blend
`ALBEDO + Cd (1 - ALPHA)` with ALBEDO = Cs or 0 and ALPHA = 1 - As (`MUL_ALPHA`; ALPHA below 0 for As above 1 stays on the float
frame buffer [C probe]; the GS clamps the product at 255 (COLCLAMP), the port keeps the excess through End's shade and the later
blends [L: a difference where Cd x As goes above 1, 0176's armour by up to 2]), before End like the additive passes (their Cs alone takes the shadow's shade: the frame is shaded already)
and at their section's render priority (`FighterRig.env_passes`) (`tools/test_sc3_gltf.py` `EnvBlendTests`,
`test_night_terror_env_is_a_multiply`; `tests/test_stage_tex.gd`, `tests/test_fighter_light.gd`). **Checked against the game**
[C state, 2026-12-06]: four save states of attract bouts forced to Night Terror (P1, 0176) vs Yoshimitsu (P2, costume 1 = 0087,
0x89 passes) on stage 20 = a4/0358 (`state_capture.py capture --force 20 --fighters 39,15`, `work/captures/states_nt1/`;
`render_state.gd`, `compare`): on the array the picture shows (age 1) Night Terror's pixels outside the overlays (6,138 .. 57,978)
differ from the game's by a median of [2, 21, 9] / [3, 28, 12] / [3, 4, 4] / [5, 5, 4] (abs 32.5 / 38.1 / 21.7 / 24.8, means e.g. 607:
game (210, 122, 56), port (203, 97, 49)), where the old export drew him nearly white (means (238, 209, 177), medians up to
[0, 115, 172], abs 57.7 .. 107.0); the port's green stays a little low on the glossiest plates (mean -6 .. -25) [L: COLCLAMP or the
gloss factor's Av]. The fits stay above `FIT_CLEAN` (his flaming wings and the pose: 22.9 .. 41.6), so `test_state_capture.py`
GameStates passes on them without gating him. Yoshimitsu's few pixels fit at 2.5 / 7.3 (medians [0, 2, 2]). No captured picture shows a 0x09 pass (the added Cs: Yoshimitsu's
even costumes, Nightmare's) [L]. Rock's 0x0a / 0x48
passes in states 404 / 750 lie under the hit flash (the measure moves by a pixel level at most) [L].

**GS state of a fighter's / weapon's draw** [C data; 2026-11-25]: the CHAR pack's descriptors (`a2_gstx.parse`: `alpha` = ALPHA_1 0x42, `test` = TEST_1 0x47,
`a5_parse.Model.textures`) carry the same blend equation and alpha test as the stage's (`stage-geometry.md` 4.1, `a4_parse.blend_state`), and one image
can have several descriptors with different states, so `sc3_gltf._materials` makes one material per descriptor: in the 555 models of the DVD (body / weapon
descriptors) opaque `0xa` 8,701 / 1,494 (MASK from 3/128 on, As > 2, when TEST_1 is `0x5002d`: 241 / 12), blend `0x44` 1,461 / 46, add `0x58` (the env passes) 1,730 / 464 and `0x48`
145 / 12, mul `0x89` / `0x09` 57 / 0 (`__mul`: texture RGB := alpha), sub `0x42` 15 / 6.  Before, the converter took the image's alpha channel for
transparency and drew every other texture opaque, so the faces' eyebrows, lashes, eye shadow and hair edges (blend / add / mul / sub layers) were opaque
sheets: the brown wedges around the eyes of the select's previews, black or bright blobs and decals fighting the surface under them.
`engine/fighter_light.gd` (VU1 programs 0 / 1 / 2 replace the lit materials) therefore picks its shader by the material's kind (`FighterLight.kind_of`:
opaque, MASK, blend, add, sub, mul) and outputs the alpha itself.  **The alpha test** (TEST_1 `0x5002d`: ATST GREATER, AREF 2, AFAIL
KEEP) draws the pixels of As > 2, As = At x Av >> 7 a whole number, and writes neither the colour nor the z of the others [C data]: a
draw that has it, a blend of any section too, carries the threshold as `above` in its `extras.sc3_light` entry (`a4_parse.alpha_write`,
`sc3_gltf.light_keys`; 502 materials of 141 files, 155 opaque ones and 3 / 219 / 125 blends of sections 0 / 1 / 2, `above` 2 in
all), and the shader draws a = As / 128 >= (above + 1) / 128 (`FighterLight.alpha_cutoff`), the GS's pixels at every texel and vertex
alpha 0 .. 0x80 [C arithmetic; C render: the lit shader over all 16,641 pairs differs on 53, As = 3 at vertex alphas up to 0x40,
which Godot's 8-bit vertex colours truncate: the vertex alphas of the tested section-0 draws are 0x80, 285 vertices 0, some of
the late blends' lie there and lose a fragment of 3 / 128 of its colour] [corrected 2026-12-21:
"MASK with the `cutoff`", the glb's alphaCutoff, then 2 / 128, which draws the texels at 2 themselves and which a glTF BLEND does
not hold].  On 75 views of fifteen fighters 942 pixels are left out, none is added and none comes nearer; an alpha-tested texel at 2
was drawn whole (Lizardman's frill, 0080), a late blend's at 2 / 128 of its colour [C render: rest pose].  The glTF material of an alpha-tested
draw holds the same cutoff, (above + 1) / 128 = 3 / 128 [corrected 2026-12-21: 2 / 128].  The stages' is in
`stage-geometry.md` 4.1.

**Untextured draws** [C data, 2026-11-27]: 244 draws of the DVD's models (235 body, 9 weapon) point their texture pointer at a GIF tag
that writes only ALPHA_1 and TEST_1 (NLOOP 2, A+D, no TEX0: `a5_parse.state_descriptor`, `Model.states`; 189 such tags, ALPHA `0x44`
= (Cs - Cd) As + Cd 162 and `0x0a` = Cs 27, TEST `0x50000` always), and every packet they draw has TME off (PRIM `0x6c`): the lit
vertex colour with the vertex alpha alone, e.g. the faint dark layer (grey and alpha 0.1 .. 0.3) over Siegfried's shins (a5/0044
+0x2890); 87 CHAR files of 16 fighters (Seong Mi-na, Taki, Voldo, Sophitia, Siegfried, Xianghua, Yoshimitsu, Li Long, Ivy, Hwang,
Talim, Cassandra, Raphael, Amy, Tira, Setsuka) and 9 WEAP files have them. The converter gave them no material, so Godot drew its
default one, a pale opaque sheet; `sc3_gltf._materials` now makes a `<prefix>_state_<pos>` material without a texture for each (lit by `FighterLight`, which
samples one white texel for it, `FighterLight.white`). Two more draws (a5/0086 and 0266 +0x2b10) are textured through a
mip-mapped descriptor of NLOOP 6 (TEX1, MIPTBP1_1 `0x34`, ALPHA, TEST, TEX0, CLAMP) that `a2_gstx.parse` skipped (it took NLOOP 3 /
5 only; the stages' `a4_parse.parse_descriptors` takes 3 .. 8); it takes them now. After both every draw of the 555 models has a
material. The stages have no such tags (82,564 draws with a decoded descriptor, the 53 without a bind of `stage-geometry.md` 4).

**Texture filter** [C data, 2026-11-28]: every texture descriptor of the 555 fighter and weapon models (12,350) sets TEX1_1
`0x61`: LCM 1, MXL 0, MMAG and MMIN linear, so the GS samples the base level bilinearly at every distance; only the two
mip-mapped descriptors above set `0xfe700000124` (MXL 1, MMIN linear-mipmap-nearest, K -1.5625). `FighterLight` samples
with `textureLod` at the level the GS picks (`StageMips` `gs_lod`), level 0 for `0x61` [corrected: its sampler let Godot pick
the level of its generated mipmaps from the screen derivatives, which blurred a distant fighter's texture detail, 1003 P1's fur in
`formats/motion-commands.md` 5]. The stages' descriptors are mostly the same `0x61` (5,385 of the 5,946 in the 65
stage files); 561 in 55 stages set MXL 1 .. 3, all with MIPTBP1_1 (`0x34`) and none a flip-book's: MMIN 4 (linear-mipmap-nearest)
with L 0 538, with L 1 5, MMIN 5 (linear-mipmap-linear) 4, and 14 MMIN 1 (linear: the base level alone, MXL 2 unused); K -6.625
.. -1.0, -1.5625 the commonest.

**The mip levels** [C data; C state for w; port, 2026-11-28]: the levels 1 .. MXL lie in VRAM at MIPTBP1's base pointers and
widths (TBP1 14 bits, TBW1 6, then levels 2 and 3 at 20-bit steps), each half the size of the one before, in the base level's
PSM and CLUT: the game's own pictures (`a2_gstx.mip_images` decodes them like the base level: `a4_parse.decode_textures`,
`a5_parse.Model.textures` `levels`). The GS picks the level per pixel from the vertex's Q = 1 / w: LOD = log2(1 / Q) x 2^L + K
(LCM 0; LCM 1: LOD = K), rounded to the nearest level for MMIN 2 / 4, blended between two for 3 / 5, clamped to 0 .. MXL, the base
level magnified (MMAG) below 0. w is the view depth in world units: the projection's row 2 column 3 is 1 (w = view z) and the view
matrix is rigid in every saved state. The export writes the levels of every descriptor that samples them (`a2_gstx.samples_mips`:
MXL > 0 and MMIN 2 .. 5) with TEX1's K, LCM, MMIN and L (`sc3_gltf.mip_extras`): a stage's in `extras.sc3_stage_tex.mips` (with
the names of its materials: its own, its UV-animated blocks', the env passes'), a fighter's in its `extras.sc3_light` op as `mip`
(in the op of the descriptor's first material; its other materials, the lighting and section copies `_l<n>`, carry that
material's name, `StageMips.entry`, and share its texture).
`engine/stage_mips.gd` (`StageMips`) splices them into the material's texture as Godot's levels 1 .. MXL (the levels past MXL
are never sampled) and gives the material the fields as the meta `sc3_mip`; `StageShade`, `StageTex`'s env passes and
`FighterLight` sample `textureLod` at `gs_lod(-VERTEX.z, mip)` (a material without levels at 0, the base level) [corrected:
the mip-mapped stage textures took Godot's generated levels at Godot's screen-derivative LOD without K, and 0086 / 0266 +0x2b10
their base level, port]. The glTF sampler of a stage texture is LINEAR_MIPMAP_LINEAR when it samples levels, LINEAR otherwise
(the 14 MMIN 1 descriptors included), and so is a fighter's and a weapon's (`sc3_gltf._materials`, their env passes' own textures
too) [corrected 2026-12-20: every fighter and weapon sampler was LINEAR_MIPMAP_LINEAR whatever TEX1 said, which the shaders above
do not read, port]. Checked: the exported level 1 of stage 0000's descriptors equals the texture Godot samples there
(`tests/test_stage_mips.gd`), and 0086's (`tests/test_fighter_light.gd`) [0266 is 0086's other voice language (slot + 180, the
same model), no glb of its own]; the
picked level itself is compared with the
game only through the save states' whole pictures (26 stages, medians of 3 levels at most, `tools/test_state_capture.py`) [L: the sampling at the level is Godot's bilinear filter, the GS's rounding of the LOD to its fixed point is
not modelled].

**The vertex alpha** [C code; C state for the weight, 2026-11-27]: the lit programs multiply the whole packet colour, alpha
included, and store it as the vertex's RGBAQ: program 0 `mul.xyzw vf10, vf04, vf19` (set A 350), program 1 the sum times the
colour and `minix.xyzw` with vf16.x = 255 (171 / 176), program 2 likewise (829 .. 838). vf19 is 0x70000260, whose w FUN_00109100
sets to 0x70001be0 (`vmulx.w vf1, vf0, vf3`), the weight the draw tuple (4, p) loads (FUN_00104960: 0 skips the draw, a negative
one is negated); the lights' columns 0x220 .. 0x250 have w 0. In the twelve saved states all 1,420 lit packets of the fighters
(`tools/light_packets.py`, paired with their nodes) carry the weight 1.0. The GS then modulates the texel's alpha by the vertex's
(TFX MODULATE: As = At Av / 128) or, with TME off, takes it alone. A rigid packet's colour is an S-32 UNPACK, one value VIF writes
into x, y, z and w, so its alpha is its grey level, or a V4-32 one with alpha 128 (3.2). The port took the texel's alpha alone: of the
first 200 files' packets with a decoded texture 595 of 1,210 blended ones, 672 of 1,155 blended with the alpha test, 816 of 10,039
additive ones (the env passes included) and 99 of 552 alpha-tested opaque ones carry vertex alphas other than 128 [corrected: 682 /
660 / 55 / 111 counted with the V4-32 colours read as S-32, their grey taken for their alpha]. `FighterLight`'s shader now takes `t.a` x the vertex alpha for the
blends and the alpha test; the env passes already scaled the base texture's alpha by it (`StageTex`, `AD_BASE`). Cd x As
(`__mul`) has no Cs in its equation, so its colour is that product unlit (the port had multiplied the texture's alpha by the lit
colour). **As above 1** [C data + C probe, 2026-11-28; corrected: "Godot clamps the alpha at 1, where the GS's As reaches
255 / 128", port]: of the 23,414 draws only 6 blends reach it by their vertex alphas, Rock's costumes 0051 / 0053 / 0055 / 0231 /
0233 / 0235 draw 47 (section 1, 90 of its 395 vertex alphas 153.6 = 1.2, the texels' at most 0x80), and one texture of an
additive draw by its texels: Night Terror's wings (a5/0592 .. 0597, texture 0x690, 256 x 128, ALPHA_1 0x48, section 1, texels up
to 255 = As 1.99) [C data, 2026-11-28; corrected: "no texture of a blended, additive or subtracting draw has a texel alpha above
0x80", counted before the draw lists were walked command by command]; `tools/a2_gstx.decode_texture` takes 2 a, clipped at 255,
so the port added those flames with As at most 1; now (2026-11-29) a texture whose descriptor blends by As (ALPHA_1's C = 0)
and whose texels go above 0x80 (`sc3_gltf.wide_alpha`: these six alone) keeps the GS's byte as its glb alpha and its draws carry
`alpha_scale` 255 / 128 (`extras.sc3_light`), which `FighterLight` multiplies At by (As up to 1.99) and StageGlow's marks read
as the byte itself (`own_shift` 0); the env passes whose
own textures go above 0x80 are the Cd x As ones, which take the GS's byte too ("The env pass's blend" above) [corrected
2026-12-06: "146 env passes' own textures hold 250, an alpha no port path reads (a fighter's env pass takes Ad from its base pass)":
only the 0x58 passes do].  Godot's blend_mix does not clamp ALPHA above 1 on its float frame buffer (a probe: 0.5 at ALPHA 1.25
over 0.25 gives 0.5647, unclamped 0.5625), so the port over-blends the flames as the GS
does, and Rock's 90 vertices too:
Godot's import clips COLOR_0's alpha at 1, so the export divides such a material's alphas by 255 / 212 = 1.2028 (a whole number of
steps, so 1 comes back exactly and 1.2 as 1.198) and names it as `vertex_alpha_scale` in its `extras.sc3_light` entry
(`sc3_gltf.scale_bright_alphas`), which `FighterLight` and StageGlow's marks multiply back [corrected
2026-12-22: "the vertex colours are float"; the fur of 0051 / 0053 / 0055 blended at 1, up to 10 levels off, C render; no other
fighter, weapon or stage has a vertex alpha above 1, C data]; the GS clamps each channel of the result at 0 .. 255 (COLCLAMP), Godot only at the output [L: the 90 vertices' texels
over a darker frame stay within it].

**Packet colours above 1** (port, 2026-12-21): the packets' colours reach 2.0 (128 = 1), and Godot's import stores COLOR_0 in 8 bits,
clipped at 1. The export divides the colours of a material that has one above 1 by their maximum, in whole steps of 1 / 255, and
names it as `colour_scale` in the material's `extras.sc3_light` entry (`sc3_gltf.scale_lit_colours`, the stages' way,
`stage-geometry.md` 4.2); `FighterLight` multiplies it back in the lit shader and its extra passes [corrected 2026-12-21: 10,874 vertices of 81
materials of the 21 fighter files a5/0050 .. 0061, 0099, 0101, 0103 and 0140 .. 0145 drew too dark, C data; Rock's 0051 up to 42
levels, C render; the game's pictures of 0050, 0051, 0055 and 0059 in save states are compared since, medians of 4 levels at most,
`tools/test_state_capture.py`]. The env passes read no colour, so the one weapon with such a colour,
a5/0425, on its env pass alone, stays as it was.

**Back-face culling** [C code + the captured tables, 2026-11-28; corrected: "op 1's arg bit 0x40 takes the micro-program from
the back-face culled table"]: op 1's arg bits 5..6 pick one of four run-time tables (B03 0x391b80, 4 x 12 words, zero in the
image, read from the save states' EE memory; `root-a4.md` 4.1): tables 0 / 1 hold set A (the rigid packets' programs), 2 / 3 set
B (the skinned packets', with the matrix blend), and bit 31 of a word marks a program that drops the triangles facing away from the
camera: table 1's programs 0 / 1 / 6 / 7 (A 493 / 138 / 589 / 237) and table 3's 0 .. 5 (B 442 / 182 / 701 / 990 / 1256 / 442)
(`a5_parse.culled_program`). Those programs take the screen-space cross product of the strip's last two edges (`opmula` /
`opmsub`) and put its z sign into the vertex's ADC bit (set B `fmand vi13, vi07` with vi07 = 0x20, set A `fmand vi14, vi13`
with the init program's 0x20, then `iaddiu 0x7fe0`: 0x8000 when negative), so the GS draws no triangle there: the winding on
the screen decides, through any mirror of the node. The winding alternates vertex by vertex over the whole packet (the ADC
restarts do not reset it) from the GIF tag's word 3 bit 0 (the rigid packets' 0xe / 0xf, the skinned 0 / 1, the stages' 0xc ..
0xf): the drawn side is (i-2, i-1, i) when i + flip is odd, else (i-1, i-2, i) (`a5_parse.vu_strip_triangles`). Over the 555 a5
models 1,980 draws in 283 files use a culled program (1,907 of table 3, the 73 rigid draws of table 1); the program's order
agrees with the vertex normals on 99.2 % of the skinned culled triangles and on every rigid culled draw but Rock's fur draw 54
(111 of its 432 triangles, the same in his six costume files) [C data]. The first port of the cull (2026-11-27) took bit 0x40:
it culled the 8,769 draws of table 2, which the game draws on both sides, and left the 73 of table 1 on both sides (save state
563's P1, fit 25.91: the back of a skirt showed). Now `light_op`'s `culled` gives the lit material `cull_back`
(`FighterLight.culled`) with the triangles in the program's order (`sc3_gltf.packet_triangles`; the other draws keep the
normals' side, `orient_triangles`), the env passes carry their own bit (`sc3_gltf.env_keys`: the key's fifth item,
`extras.sc3_env[].culled`, a `_c` name) for `StageTex._env_shader`, and the stages' culled draws carry TEXCOORD_1.y = 1, whose back
faces StageShade discards on the screen's winding (`stage-geometry.md` 4.2; Godot's FRONT_FACING follows the screen on a mirrored
instance as the VU does [C probe]). On the twelve saved states (`motion-commands.md` 5 "The strong hit's light") 563 P1 fits
7.37, and every side is compared, 750 P2 too, whose cape fringe (draw 55, op 1 arg 0x41: table 2, both sides) the 0x40 rule had
hidden (below there; its two blended layers match since the frame buffer holds the GS's values, `05` 3.5). `viewer_0008_fighter_env_pass_off_on.png`.

**Draw order** [C data for the lists; C state for the effect, 2026-11-27]: the draw lists are drawn entry by entry, so a model's
blended packets (blend, the GS blends, the env passes) stack in list order, and one material can come back after others: Rock
(a5 0050) draws his fur's blended entries as `2490, 2410, 2410, 2290, 2410_l1, 2410, 2410`. The exporter grouped the draws by
material in key order (one primitive per material), which lost both, and Godot sorts the transparent surfaces of one instance by
the instance's depth alone, so their order changed with everything else on screen: save state 750 rendered on its own and after
another state stacked Rock's fringe two ways (about 10,000 pixels apart, the fit 11.91 against 12.31). Now
`sc3_gltf.layer_keys` gives every run of a layered material that another layered draw interrupts a primitive of its own on the
same material and the fighter's and weapon's batches keep the draw order (`_Batches(in_order=True)`; Rock 42 primitives where
there were 38), and the runtime's `engine/draw_layers.gd` (`DrawLayers.split`, from `FighterRig`, the viewer's P1 and
`tests/render_state.gd`) moves each surface that is not opaque to a child instance of its own, in surface order, sorted by the
mesh node's origin with a sorting offset growing by 1 mm: the layers stack as the list draws them, the same on every load
(`tests/test_draw_layers.gd`; the stage nodes' blended draws the same way, with a step of 64 float32 steps of the node's
sorting offset, `formats/stage-geometry.md` 3.2). The mesh keeps a copy of its other surfaces built from their arrays: `ArrayMesh.duplicate()`
keeps the importer's shadow mesh (`create_shadow_meshes`, made for a rigid part), which Godot's depth pre-pass draws by
surface index, so after `surface_remove` it drew another surface's depth without its colour (Rock's mace cut the stage out of
state 750's side picture) [C render]. `tests/render_state.gd` places each fighter's node at its matrix slot 0, so the two
fighters' layers sort by their points as in the viewer. With both, 750 P2 fits 11.88 (red share 0.987) alone and after other
states, and two renders of it in one process give the same measured pictures pixel for pixel. A body layer against a weapon layer, and either against the stage's
blended layers, is ordered by the draw sections below [corrected: "the game's order of the two models' lists was not traced"].

**Draw sections** [C code, C data, C state; 2026-11-27]: the draw stream (header w12 up to w11, the stages' vocabulary,
`stage-geometry.md` 3.2) starts each section with a tuple `(0xd, a, b)`; with b = 0 and a < 2 it selects **buffer set a**
(FUN_0010e908 / FUN_0010ea18, A10: two linear packet buffers, the switch storing the current set's write pointer and taking the
other's, `DAT_004e5304` / `DAT_004e5348[2]`), so set 0 collects every model's section 0 and set 1 every model's sections 1 and 2 in
the order the models are drawn. Every one of the 555 models has `(0xd, 0, 0)` first and `(0xd, 1, 0)` after it, 250 also
`(0xd, 2, 0)` (no switch: still set 1); the 23,414 draws: section 0 21,192 (opaque 16,272, 62 of them untextured; blend 48,
Rock's twelve costume files' draws 5 / 8 / 9 / 12 / 25 / 34 / 37 / 39 / 40 and 0176's draw 12; the env passes 4,872: ALPHA 0x58
4,637, 0x09 84, 0x89 84, 0x0a 43, 0x48 24), section 1 1,622 (blend 1,350, 174 of them untextured: their ALPHA_1 0x44 in a
state tag without TEX0, "Untextured draws"; add 225, 4 of them untextured; env 26, sub 21), section 2 600 (blend 576, env 24);
every draw carries its ALPHA_1 [C data, 2026-11-28; corrected: "mul 158, add 24" (env passes), "no ALPHA 174"; corrected
2026-11-28: "23,140 draws ... section 1 1,579 (add 182), section 2 390 (blend 378, env 12)", the draw lists read as fixed
entries]; of the weapons 33 have blended
draws, all in sections 1 / 2 (`tools/a5_parse.draw_sections`). The stage's
blended section is `(0xd, 1, 1)` (b = 1: no switch), so it stays in set 0. **The frame's model list** (`tools/model_list.py` on the
twelve save states of the attract): set 0 is a run of `end`-terminated pieces (each `end` followed by a GS SIGNAL whose interrupt
starts the DMA again after it) that begins with ZBUF_1 = 0x010000d2 (the z buffer, **ZMSK 0**) and draws P1's weapon, P2's weapon,
P1's body and P2's body (sections 0), then the stage, which turns ZMSK on for its blended section; a `next` leads to set 1, which
begins with ZBUF_1 **ZMSK 1** and draws the bodies' sections 1 (P1's, then P2's; section 2 is not drawn by VU1: "Section 2"
below) [corrected 2026-11-28: "sections 1 / 2"], and a `next` back to set 0's buffer reaches
the `end` whose address word is 0x12345678. **The frame's three lists** [C code (the same in A10 and B03) + C state, 2026-12-22]: beside
this list on the VIF1 channel a list of as many pieces goes out on the GIF channel (texture uploads, state, the shadow volumes and
the shadows' End sprite), its two buffer sets turned with the model list's. A VIF1 piece ends with SIGNAL 2, a GIF piece with 1; the
handler FUN_0010e528 starts the next piece of both (FUN_0010cb58 / FUN_0010cd50) only when both have come, and after the last pair
(signals 6 and 5, the bit 4) it sends the effects' ordering table (`DAT_004e4d5c`) as the last list of the frame. In the states
`s0564_300` and `s0428_300` both lists have 15 pieces in both buffers: set 1's bodies lie in the pairs 10 .. 13, the volumes and End in the
GIF piece of the pair 14, whose VIF1 piece draws nothing. So End comes after every model draw of the sections 0 and 1 and before
the table: the shadows darken neither section 2 nor the effects. Every blended material of a section 1 (ALPHA 0x44 / 0x48: 40 node draws over the
twelve states) is drawn with ZMSK 1, every section-0 draw with ZMSK 0 (Rock's face, ALPHA 0x44, and his two 0x48 passes in states
404 / 750 included); the materials' ALPHA_1 / TEST_1 travel in the UNPACK payloads the VU kicks [C state]. No state's weapon has a
section-1 draw (the attract's weapons w = 7 have none), so a weapon's place in set 1 follows from the buffers: before the bodies,
P1's before P2's, as in set 0 [C code]. So a fighter's blended layers (sections 1 / 2) are drawn after the whole stage and its
blended layers, write no z (the volumes of the shadow pass and the effects see the opaque scene's) and stack in the models' draw
order whatever their depths, and a section-0 blend is drawn with the opaque scene and writes z (the stage drawn after it is hidden
behind it). **Port**: `a5_parse.draw_sections` gives each draw its `section`; `sc3_gltf.light_keys` puts it into the material's
`extras.sc3_light.materials` entry (a texture drawn in two sections gets two materials) and `env_keys` / `env_materials` into the
env passes (`section`, `_s<n>` names); `FighterLight` draws a section-0 blend writing the depth of every fragment it draws (`depth_draw_always`: the game's draw writes
z everywhere, TEST_1 0x50000 with no alpha test; Rock's draw 25 (0051, 0053, 0055 and their other voice language 0231, 0233, 0235)
alone tests alpha > 2 / 128, 0x5002d, its op's `above`, so its transparent texels write none; the layer covers about 50 pixels
of a view, the test moves at most one of them [C data + C render; corrected 2026-12-21: "0x5002d, the material's cutoff", which
a glTF `BLEND` material does not hold: the port left the test out]), its
shadow mask taken at its own point (it wrote its z; a late blend takes the z buffer's behind it: the opaque scene's, with the fighters' section-0 blends in it, or a stage's section-0 blend's, `05` 3 "Shadows") [C code; corrected:
"with the depth pre-pass (its opaque texels write depth)", the fragments below alpha 1 wrote none], and a late one without
depth, and gives the layers the render priority `FighterLight.priority`: -7 .. -1 for
section 0 (the models in set 0's order, before the stage's blended layers, 0; "SET0 redraw" below), 1 .. 4 for section 1 (P1's weapon, P2's weapon, P1's body, P2's body),
`FighterRig.env_passes` the same for the blended env passes (additive and Cd x As); the effects follow at `StageFx.EFFECT_PRIORITY` = 5
(`FighterLight.TABLE_PRIORITY`), and section 2 with them [corrected 2026-11-28: "1 .. 4 for sections 1 / 2"]
(`tests/test_fighter_light.gd`). The depth pictures of `tests/render_state.gd` (the z the effects of a save state are tested
against, `tools/draw_records.py`) hold the draws that write z alone: a draw of section 1 / 2, an env pass of them too, is left
out (`render_state.gd` `draws_of` / `_depth`) [C render: Abyss, Inferno, Night Terror and 0008 in their rest pose, every pixel
left at its old depth or a farther one; corrected 2026-12-20: they held every surface of the fighter and its weapon, the
blended layers of sections 1 / 2 included (Night Terror's wing sheet `weapon_tex_610`, 0592, the most of them); not measured again
on the save states, `work/captures` was not at hand].  Each surface writes the depth of the faces its own draw shows
(`render_state.gd` `_draw_culled`, the side pictures' rule of 3.2: both sides of a draw that is not `culled`), as the lit frame
does, and a layer with an alpha test (Rock's blend too) the depth of the texels its test passes (`_depth_layer`: a copy of its lit
shader that writes its depth in place of its colour), as the game does (the alpha test above: a texel that fails writes neither
the colour nor the z [C data]): against that frame's own depth buffer, read after the transparent pass, 75 views of fifteen
fighters in front of 0008 agree on every pixel within 0.004 of w but on 25 of 0158's (below), and so do the 219 alpha-tested
surfaces of the 168 fighter and 233 weapon files (155 materials, all of section 0) and Rock's three, each drawn alone (228
views, some weapons' twice, one without a pixel of it; under the test at 2 / 128 85 views of seventeen fighters and 900 alone
agreed within 0.0005). An env pass writes its whole sheet's depth (every one of the DVD's 4,922: TEST_1 0x50000, no alpha test),
over an alpha-tested surface too: the passes over 0158's 0x2c10 and 0160's and 0162's 0x2810 cover the 426 texels at alpha 2
that their base's test drops [C data; corrected 2026-12-21: "whose sheet there shows no hole"], so the game's z there is the
pass's [L: from its TEST_1], and the depth pictures hold it; the port's lit frame too since 2026-12-22 (`StageTex._env_shader`,
`writes_z`: the 140 triangles of those three; it held the depth behind it, 4 .. 11 pixels of a view of 0158 [C render]). Every other
section-0 env pass with an add or multiply blend lies on a section-0 base with the same triangles, which has written the same z [C data]. Before, every back face was dropped: 826 pixels of the
first 45 views had no depth (Ivy's blade segments, Abyss's cape) and 1,005 that of what lies behind (inside Maxi's collar); and
an alpha-tested layer wrote its whole sheet's, the holes of its texture too: 11 pixels of those views and 645 of the other 40
(0051, 0083, 0085, 0156, 0158, 0160, 0162, 0182) nearer than the lit frame's or over nothing [C render: rest pose, the port's lit
frame, not the game's z buffer nor a save state; corrected 2026-12-21: "hold the draws that write z alone", their back faces
missing; corrected 2026-12-21: "but on 11 pixels, nearer by a section-0 alpha-tested layer's whole sheet (149 such draws ...)",
which counted materials, the fighters' default weapons' alone among the weapons'].

**Section 2: the EE's triangles** [C code (B03 = A10 for every function named here) + C state + C data, 2026-11-28]: the
section-2 lists are not drawn by VU1. The tuple `(5, 0x605)` before them calls FUN_00108800(6): bit 1 sends the draw stream's
skinning tuple (7) to VU0 (FUN_0010b1c8: the palette's matrices `(array + 0x40 k)` as VIF0 UNPACKs) and bit 2 makes op 1 take
FUN_001094a0 (the EE programs' table, B03 0x391c28: program 2 -> 0x2099000d, 1 -> 0x1099000c, 3 -> 0x0919000e; op 1's arg bit
0x20 sets DAT_00391d8c, the back-face test) and op 2 FUN_00109820 (the modes of the tuple: `stage-geometry.md` 3.2), which calls the program's draw object (B03 0x391d90[word &
0xffff], object 0xd for program 2, method FUN_0010b288): the packet (op 2's arg = its quad words) is copied to the scratchpad and
skinned and lit on VU0, and FUN_0010b370 sends each strip triangle (the ADC kick, the strip's parity) as a GIF packet of its own
(a DMA ref of the bound descriptor's state, then GIF tag PRIM 0x5c: triangle, Gouraud, textured, blended, context 1; ST / RGBAQ
/ XYZF2) into the **effects' ordering table** by FUN_0010db58: slot int(min(0.12 k, 1) x 8168), k the mean of the
three vertices' **1 / w** (their packed Q; the word after it where the first one's Q is 1), 8168 = DAT_004e4d34 = 0x1fea - 2,
linked at the slot's head: the far triangles draw first, of one slot the last linked (3 m away a slot is about 1 cm of depth)
[C code; C state: all 3,313 section-2 triangles in the tables of 19 save states lie in that slot, those of one slot at rising
addresses, the packets being allocated downwards: `draw_records.section2_triangles`; corrected 2026-12-22: "min(0.12 z, 1) ... of
the triangle's mean depth"]; with DAT_00391d8c a triangle whose screen cross product is positive
is dropped. Counts: 1,875 op-2 packets in 600 entries of 250 models, all skinned packets, all in section 2; op 1 args 0x42 465,
0x62 50, 0x41 49, 0x63 / 0x61 / 0x43 12 each (the 74 with bit 0x20 are `culled_program`'s too). In 0764's pair state (P1
Olcadan, P2 Hwang) the picture frame's ordering table holds Hwang's triangles of descriptors 0x1e80 / 0x1f00 / 0x2700 (his hair
strands and headband tails; ALPHA_1 0x44, TEST_1 0x5002d / 0x50000), whose alpha writes are 0764's spot (`stage-geometry.md`
3.1). **Port**: the export makes primitives of the op-2 packets (`a5_parse.Model`, 8 / 1 / 1 packets of Hwang's three textures,
`tools/test_a5_parse.py`) and `FighterLight` draws section 2 at the ordering table's priority (`TABLE_PRIORITY`, with the
effects), blended without depth writes; `TableSort` (`remake/engine/table_sort.gd`) puts each surface's triangles into the
table's order before every frame, its key 1 / the w of the triangle's centroid, and stacks the model's surfaces by the mean slot
of their triangles; section 2 takes no shadow (`FighterLight.shader`'s `table`: the table goes out after End, "The frame's three
lists" above) [corrected 2026-12-22: it was darkened under the shadow mask as section 1; C picture: on the states `s0014_300` / `s0014_900`
all 57 fighter pixels in view that this changes come nearer the game's, 41.7 -> 19.0 levels off on average, a flash lying over them]. The stages' three section-2 nodes that draw (0564's
ropes) run the same way (`stage-geometry.md` 2.1). The triangles of two surfaces do not interleave, nor do they with the effects' sprites. Against a render that
draws every triangle on its own in the table's order (126 fighters at rest, six views each, 640 x 448) 35,858 pixels differed
by more than 2 levels in the strips' order, 1,466 with the triangles sorted, and stacking the surfaces takes the worst model
(0045) from 455 to 172 [C render, the port's own reference].  Their As falls below 1 on draws 25 (texel alphas 0 .. 0x80), 34 / 37 / 39 (vertex alphas
0 .. 128) and 0176's draw 12 [C data, 2026-11-28; corrected: "Rock's face textures are all alpha 0x80"].  **What lies under
such a fragment** where no fighter was drawn before it: set 0 is drawn before the stage, and the battle's render context
clears nothing at the frame's start: its begin `FUN_0012a488` fills the viewport through `FUN_0013cf28` only with its flags
+0x40d (colour, TEST_1 0x1001) / +0x40e (z, 0x32001; both 0x30000), and both bytes are 0 in all 18 save states (the clear
colour +0x430 = (16, 32, 64) / 255 unused) [C code + state, 2026-11-28]; what writes the frame before set 0 is sc3_frame's
first draw, the **frame background** (`stage-geometry.md` 4.1: the viewport filled with the setup's colour, one or two, and
the z buffer reset to 0 by the same sprites) [C code + state, 2026-11-28; corrected: "not traced", "the port blends it over the
stage" L].  A state saved while the next frame was being drawn shows that order: state 198's 32-bit scene buffer FBP 0
holds the background's (68, 38, 49) on 265,701 of its 286,720 pixels and the two fighters' set-0 surfaces over it, no stage
yet [C state, 2026-11-28].  So such a fragment blends over the background's colour, every one of its pixels writes z (its alpha-0 texels too:
no alpha test), and the stage drawn after it is hidden there: the background shows through its transparent texels.  Only
where such a fragment lies outside the fighters' own surfaces drawn before it does the picture differ: Rock's draw 39 (texture
+0x2010) shows 36 / 13 / 0 pixels in save state 750's three arrays, 0 in 404, none of them outside his other surfaces [C state].
**Port** (2026-11-28): Godot draws every opaque surface, the stage's included, before any blend, so `FighterLight` draws set 0
once more where a section-0 blend draws ("SET0 redraw"), in the game's order there: each section-0 blend's mark pass (`next_pass`,
`FighterLight.MARK_PRIORITY` = -10, after the shadow pass) writes the stencil's mark where its fragments pass its alpha test and
the opaque scene's depth (every fragment but the alpha test's, as the game's draw writes the z of its alpha-0 texels) and the
frame background's colour there (`StageBackground.uniforms`, its ray through the fragment; shaded by the mask at the blend's point
like the blend; without a background, as on the select, the mark alone); under shadows the blend is drawn a third time, opaque, in
the opaque scene (`EARLY_Z`, last in the chain, 1e-5 of its distance farther so that the mark passes), whose depth texture then
holds the z the game's z buffer has there; its colour goes under the mark's and its z in the reset; one quad over the screen (`FighterLight.reset_pass`,
`RESET_PRIORITY` = -9, a child of the bout viewer) puts the z of every marked pixel back to nothing (the depth test inverted: a
pass that tests no depth writes none); then each model in set 0's order draws its opaque and alpha-tested section-0 surfaces again
on the marked pixels (their REDRAW pass: the same lighting, its colour whole and its z, shaded at the pixel's nearest z writer, the
blend, as End darkens the finished pixel [corrected 2026-12-25: at its own point];
`FighterLight.redraw_priority`) and its section-0 blends (`FighterLight.priority`: P1's weapon -8 / -7, P2's weapon -6 / -5,
P1's body -4 / -3, P2's body -2 / -1, the redraw before the blends), every one writing z.  So a section-0 blend lies over the
earlier models' surfaces and its own model's, a later model's surface behind it and the stage behind it stay hidden under its z,
and a stage surface between it and a fighter surface drawn before it is hidden too, the fighter's surface under the blend, as in
the game [C code; corrected 2026-11-28: the stencil held each opaque section-0 surface's model place and a fill pass wrote the
background where it held less than the blend's, so where a stage surface stood between the blend and an earlier model's surface
(which then never reached the stencil) the blend lay over the background colour, "left [L]"; before that, one priority for the
four models' blends, the depth sort's order, so a later model's blend behind an earlier one showed through it].  Regressions:
`tests/render_section0.gd` (run with a display: the blend over an earlier model's surface with the stage between, over the
background, a later model hidden, the stage behind the blend hidden, a blend behind the stage covered by it: 11 pixels equal to the
game's order; and 33 under shadow volumes at, behind and before the blend), `tests/test_fighter_light.gd` `_set0_redraw` / `_sections`.  The 43 section-0 blends of the 555 models are Rock's
and 0176's draw 12 (above); every opaque section-0 surface carries a redraw pass, since a blend's mark may lie over any model's.

### 2.3 DMA chains [C]

A chain is a list of 16-byte DMA tags: `u32 qwc|id<<28, u32 addr, 2 x u32 VIFcode (0)`. Seen ids: `3` = `ref` (qwc quadwords at `addr`),
`1` = `cnt` with qwc 0, `6` = `ret`. A chain is `ref, cnt0, ref, cnt0 ... ret`. Every `ref` points at one VIF packet of <= 233 quadwords
(one VU1 buffer): e.g. 0008 chain 0x3500 = `ref 234 @0x6310, ref 232 @0x7210, ref 232 @0x8110 ...`.
Coverage: packet bytes are 94-98 % of `[first packet, w8)` (the rest is the chain tables and padding).

## 3. Vertex packets [C]

Every packet begins with `00000000 00000000` (two VIF NOPs, so that the first data quadword is aligned) or directly with `STCYCL`.
There are **two kinds**, distinguished by the first VIF codes:

### 3.1 Skinned packets (`parse_pkt_skinned`) - 76,516

```
VIF   STCYCL cl=1 wl=1 | UNPACK V4-32 num=N addr=0x8000 (FLG=1: add TOPS)
qw    GIFtag: NLOOP = output vertices, EOP, PRE=1, PRIM=0x303e4000 -> prim 0x7c (tri-strip, Gouraud, textured, fog, alpha; the loader clears the fog bit, `root-a4.md` 4.2), NREG=3, REGS=0x412 (ST, RGBAQ, XYZ2)
then, per output vertex, a variable number of quadwords (the N-1 data quadwords are consumed exactly: 218/218 packets of 0008, all 76,516 in the archive):
  1..k x { qw: x, y, z, WEIGHT (f32)         w * (vertex position in the local space of ONE influencing bone), w = its weight
           qw: nx, ny, nz, u32 FLAGS }        normal also pre-multiplied by w;        FLAGS bit 15 = last influence of this vertex; (FLAGS & 0x7fff) >> 2 = slot in the node's palette (0..27)
  qw: u, v, 1.0, u32 ADC (0|1)               texture coordinate; ADC = 1: this vertex does not kick a triangle (strip start)
  qw: r, g, b, a as float (128.0 = 1.0)      vertex colour
```
* **World position** = `sum_i ( R[bone_i] * p_i + w_i * t[bone_i] )` and normal = `sum_i R[bone_i] * n_i`, as it is (5.4 "The lit normal"), with `bone_i = palette[slot_i]`, `M = (R | t)` the (animated)
  bone world matrix: **the weight is baked into the stored position and normal** [C: after dividing by `w_i` all influences of a vertex are one rigid
  point set per bone pair, Kabsch error < 3e-7 m over 207 bone pairs of 0008; without the division the median error is 13 mm; |n| grows with w].
  (Corrected 2026-10: the parser used `sum w_i * (M p_i)`, i.e. the weight twice.) 1 influence
  (w = 1.0, flag 0x8024-like) for rigid vertices, 2 influences (e.g. 0.6 / 0.4) for joint blends; **up to 9 influences** occur in the archive (histogram of
  vertices over all first packets: 1 -> 225,445, 2 -> 152,013, 3 -> 39,457, 4 -> 7,065, 5 -> 2,096, 6 -> 210, 7 -> 36, 8 -> 18, 9 -> 6). The position of each influence is **already in that bone's local frame** (the "inverse bind matrix" is baked in): that is why the bind
  skeleton alone does not reproduce a posed mesh, see 5.3.
* Vertices per packet: 20..60 typically; sizes of the model 0008: 7,880 vertices, 5,168 triangles in 218 packets.
* **Triangles**: GS triangle strip; ADC = 1 vertices only restart the strip; the winding alternates inside a run (`strip_triangles`; same rule as `a4_parse.strip_to_tris`).
  A vertex record is (2 x influences + 2) quadwords, so a packet of `n` quadwords holds fewer than `(n-1)/4` vertices when blends occur.

### 3.2 Rigid packets (`parse_pkt_rigid`) - 29,299

```
VIF   STCYCL 1,1 | UNPACK V4-32 num=1 addr=0x8000     -> GIFtag (NLOOP = vertex count, REGS 0x412)
VIF   STCYCL cl=4 wl=1                                 (arrays are interleaved into a 4-quadword vertex stride)
VIF   UNPACK V4-32  addr=3   n x (x, y, z, u32 flags: bit 15 = ADC, 0x0ff0 constant)    positions, local frame of the node's bone
VIF   UNPACK V3-32  addr=4   n x normal
VIF   UNPACK S-32   addr=2   n x f32: the vertex colour (an S-32 unpack fills x, y, z, w; 128.0 = 1.0; 64 / 89.6 / 128 in 0008)
      or V4-32      addr=2   n x (r, g, b, a): 5,421 of the 29,299 packets, a grey RGB (849 not grey) with alpha 128
VIF   UNPACK V2-32  addr=1   n x (u, v)
```
The V4-32 colours [C data, 2026-11-27; corrected: "S-32 ... the colour"]: `a5_parse` repeated the first float of either form, so a V4-32
packet's alpha 128 became its grey (0.2 .. 1.16) and the 849 coloured ones came out grey; the alpha is the vertex alpha of 2.2 "The
vertex alpha" (Rock's blended fur, 0050 +0x2410, lost 0.06 of its red share in state 750 with the wrong one).
This is the same shape as the a4 stage packets (`stage-geometry.md` section 2). **Weapon models are mostly rigid, but not only** [C]:
the WEAP archive holds 4,450 rigid and 325 skinned packets (skinned in 48 of 233 files), the weapons nested in CHAR chunk 9 3,941 rigid and
696 skinned (90 of 322; in 42 the whole weapon is skinned, e.g. Raphael 0119, the whip 0062); skinned weapon packets use the weapon's own
bone palette (5.5). The CHAR models contain 109 rigid packets in 0008 (props / pre-baked pieces). **Bone attachment of the rigid packets [C]**: the node record of a rigid draw list holds `(4, sub)`; the sub-record list is
`(1, next) (u32 bone << 8 | 4) [(0x13, ptr)] (0xa, 0) <- sub (6, m) (7, m) (9, m)`, and the packets are in the local frame of that bone
(`a5_parse.node_record`: 7,100 / 7,100 rigid draws of all CHAR and WEAP models resolve to a named bone; 0008: arm guards on `ude_r/l`,
shin guards on `hiza_r/l`, shoulder plates on `ARMOR_SHOULDER_l0x__SWING`, eyes on `eye_r/l`). Weapons: `buki_1` = blade + grip (origin at the
grip), `buki_2` = scabbard or the second weapon of a pair (renders in `docs/samples/a5/a5_weapons_0368_0400_0454_0506.png`).

**Modifier programs of the rigid nodes [C code, C data; 2026-12-20]**: the optional `(0x13, ptr)` of the sub-record is the modifier
program of the stage nodes (`stage-geometry.md` 3.2 "Modifier program": FUN_00106af8, at the same address in B03, runs it on the node's
current matrix before its draw list). 170 draws of the a5 models lie under one (`a5_parse.node_record`, `node_programs`; 43 of them
skinned [corrected 2026-12-22: "none on a skinned draw"]), in four shapes. A channel `k` is one of the model's **own animation
records**: its transform stream's `(0x12, anim)` tuple, which FUN_00104300 runs through FUN_00105ae0 into the frame's channel arrays
before the nodes, as a stage's (`stage-geometry.md` 3.2; `a5_parse.model_anim`) [C code + data + state, 2026-12-22]:

| program | draws | files | in the remake |
|---|---:|---|---|
| `(0xc0)` | 48 | Inferno 0104 (10, on bones 3 / 6 / 10 / 14 / 18), Abyss 0170 / 0171 / 0173 (2 each) and 0172 (1), their other-language copies 0350..0353, Night Terror's wings 0593 / 0595 / 0597 (8 each) | ported |
| `(3, ptr)`, 24 of them with `(0xc0)` | 36 | Night Terror's wings 0592 .. 0597 | the billboard ported; the weight `min= *ptr` is 1: the word (file +0x100, 1.0) is entry 1 of the file's table +0x44, which only command 4050 writes, and no script but Lizardman's calls it (`motion-commands.md` 4050; his four tails on the console, `a3-scene-package.md` 3.3) [C code + data] |
| `(0x41, k)` | 48 | Yoshimitsu's gears: 0086, 0088, 0090 and their other-language copies 0266, 0268, 0270 | ported: record type 4 on the channels 0 .. 3, a turn about the node's y by 0.35 / 0.3 / -0.3 / -0.4 a second; the export draws such a part on a joint of its own under the bone (`sc3_gltf.spin_joints`, `extras.sc3_spin`) and `FighterRig` turns it every drawn frame |
| `(3, k)` | 38 | 0098, 0100, 0102 and 0278, 0280, 0282 (4 each), the weapons 0573 and 0584 .. 0589 (1 each); Ivy's weapons 0440 .. 0442, 0445, 0447 (7) | ported: record type 6, the flicker max(0, a sin(10 t) + 1 + b sin(t)) (a, b = 0.1, 0.1 for the fighters, 0.2, 0 for the weapons), scales the draws' vertex alphas (`extras.sc3_light` `flicker`, `FighterLight.step_flicker`); Ivy's is type 0xd, the fade under the instance flags 0x16, 1 while they are clear, left out |

[Corrected 2026-12-22: the channels' "source is not known"; the gears stood still and the layers were drawn at the weight 1. The angles
and times of the save states' loaded models move so.]

Op 0xc0 is the stages' **billboard**: rows 0..2 of the node's matrix := (x, y, z) with z = normalize(camera - node position), x =
normalize(camera up x z), y = z x x (camera up = column 1 of the view matrix); the translation, the bone's position, stays and the bone's
rotation is dropped. Every one of the 72 billboard draws is unlit (program 5), of section 1, with a UV-animated flame or cloud sheet.
Abyss's aura (texture 0x1a90, Cd - Cs x As, two draws on `mune2`) is a dish about 2.2 m across (x, y within 1.1 m) whose packets lie
at z = -1.78 .. -0.73 of the node frame: the game draws it behind his chest as the camera sees it, whichever way he turns. The
remake (corrected 2026-12-20; the exporter had read the node like any other and baked the dish on `mune2`'s frame, so it stood beside
him along his arm and turned with his chest): `tools/sc3_gltf.py` `billboard_packet` puts every vertex of such a draw at its bone's origin with its own position in the
glTF TEXCOORD_2 / TEXCOORD_3 (Godot's CUSTOM0), the material's `billboard` (`extras.sc3_light`) has the vertex shader place it under
the basis of the camera that draws it (`FighterLight.BILLBOARD_GLSL`, StageGlow's alpha passes too; the CPU form of the basis is
`StageAnim.billboard_basis`), and the instance's cull margin reaches its farthest vertex. `tests/render_state.gd` leaves them out of its side pictures: every one adds or
subtracts its colour on the pixel behind it (Cd + Cs x As, Cd - Cs x As), which shows the surface behind, so that surface's
fighter owns the pixel (`_flat`; their whole sheets in the side's colour took fighter 0008's pixels behind Abyss's aura, 811 ..
2,823 of them in three views, and gave Inferno and Night Terror the flames over the empty frame [C render: rest pose, Abyss in
front of 0008; not on a save state]); out of the alpha of its port and nored pictures, which a pass without the add / sub
draws gives (`_cover`, `add_sub_of`: the billboards, every other surface of a GS add or sub blend and the env passes bound to
add, Cd + Cs x C): Godot's `blend_add` and `blend_sub` add the source's alpha x alpha to the frame's alpha or take it away, so
the flames over the empty frame read 255 (Inferno's 1,873 .. 4,020 pixels, Night Terror's 4,098 .. 5,398) and the pixels
behind Abyss's aura below 255, which `tools/state_capture.py` does not compare (fighter 0008's side pixels in three views, 940,
1,175 and 3,201, of them 940, 811 and 2,823 behind the aura: 57, 480 and 892 at alpha 255, now 835, 1,130 and 3,051; the rest
read below 255 in the pass without the add / sub draws too, 0008's own blended layers and edges [L]). The other add / sub
draws took the alpha the same way; left out with the billboards they take more pixels from 255, Night Terror's add-blended wing
over the empty frame 581, 6,187 and 11,357 of three rest-pose views (more than his flames) and Inferno's other add layers
323 .. 579, give 55 .. 618 pixels of fighter 0009's surface under its sub layer back their 255, and keep the add env passes from
raising pixels to 255 (fighter 0086's 0, 62 and 88, fighter 0027's 0 .. 2; the half-covered pixels of their base [L]) [C render:
rest pose, ten fighters with their default weapons in three views, the colours unchanged, on six of them (Abyss, Inferno and Night
Terror among them) the alpha changed only where an add / sub draw draws; every fighter with its default weapon and every weapon on
its own holds its add / sub surfaces in instances of their own; not on a save state]. The env passes that multiply (`ENV_MUL`; no
surface of a fighter or weapon is of the MUL kind) stay in the pass: left out of those renders, they moved no pixel across 255
[C render]. The side pictures leave the same add / sub draws out (`_flat` on `add_sub_of`): drawn as whole sheets in the side's
colour they gave the fighter in front the pixels of fighter 0008 behind them, which `tools/state_capture.py` measured as the
front fighter's (behind Night Terror 0 .. 112 pixels of three views, behind Inferno 0 .. 83, behind Abyss's add layers but the
aura 1 .. 19, behind fighter 0009's sub layer 2 .. 9; fighter 0086's add env passes lie on their own surfaces and change none),
and their pixels over the empty frame (Night Terror's 460 .. 564, Inferno's 149 .. 310), which the port pictures' alpha already
kept out of the comparison [C render: rest pose, five fighters in front of 0008 in three views, no fighter pixel added; not
on a save state]. The alpha-tested and alpha-blended layers (every one of the fighters' and weapons' bound to its lit shader in
an instance of its own) take the pixels their draw covers (`_side_layer`: a copy of the lit shader in the side's colour, blended
with the draw's own As, the texel's alpha x the op's `alpha_scale` x the vertex alpha, or its texel's alpha test, in the lit draw's
pass, order and depth; `_owners` then gives each drawn pixel whole to the side, or the stage, that makes 64 / 128 of it or more,
`BLEND_CUT`): drawn as whole sheets they took the
pixels of fighter 0008 behind their transparent texels (the hair cards' and the cloth's edges: up to 122 pixels of a view
behind fighters 0008, 0009, 0044 and 0086; behind 0008's own cards Abyss's parts that reach behind it, 13 .. 29) and gave the
fighters their sheets over the empty frame (Night Terror's wing edge, 969 pixels of a three-quarter view; 0008's own, 0 .. 106
of a view). Drawn alone, each layer takes the pixels where its lit draw
leaves an alpha of 64 / 128 or more: the alpha-tested `body_tex_4210` of 0008 exactly, Night Terror's section-0 blends within
17 pixels (their faint fragments write z and hide what lies behind them, the copy's too; a copy that discarded them took 342
more pixels of `body_tex_1510`), and faint fragments of one late layer over each other add up as in the lit frame (corrected
2026-12-22: each was cut on its own, so 126 pixels of 0009's `body_tex_2480` and 296 of 0008's `body_tex_3380` in a front view
had no side). The copies draw both faces as
the lit shader does: 0 .. 13 back-face pixels of a view, which the culled side material left out, are a fighter's now, and 5 ..
21 of them lay in front of the other fighter's (none of either with the copies culled). The side colour's own material
drops the faces each surface's own material drops (`_cull_of` of what it draws: the lit shader draws both sides of a surface
whose op is not `culled`, most of them; an env pass's shader; a glb material's mode), one side material per surface where an
instance's surfaces differ (117 of the fighters' 3,987 meshes; their lit materials kept in `LIT_META` and given back): the
culled side material left out the back faces seen past a fighter's edges and through its layers' transparent texels, pixels
at port alpha 255 that no side held (0 .. 67 of a view, 534 in all: Ivy's blade segments, Abyss's cape; none now), and
gave the fighter behind them the pixels they cover (0 .. 29 of a view, 142 in all); the fighters' lit pictures alone
agree with the new side on every changed pixel they tell apart (651 of 676, the rest unclear) [C render: rest pose, nine
fighters in front of 0008 in five views, behind and below among them; no side pixel left an alpha below 255 or was lost;
drawn alone, the per-surface meshes of four fighters (their bodies) cover the lit draw's pixels exactly in five views, where
the culled material missed 6,690 of 2.4 million, and their lit pictures come back byte for byte; on all 401 glb files the 117
meshes are the fighters' and take back their own materials; not on a save state]. Night Terror's wing sheet (`weapon_tex_610`,
As about 0.97) stays his; its pixels lie below the port pictures' alpha 255 [C render: rest pose, eight fighters in front of
0008 in three views at the render's supersampling, and every such layer of four fighters alone; not on a save state]. The
multiplying env passes are left out like the adding ones (corrected 2026-12-22: they drew whole sheets, up to 4 of Night Terror's
pixels of a view), and the stage in front of the fighters shows the faces the game draws, both sides but the back faces of a
culled program's draws (corrected 2026-12-22: its side material culled every back face, and the fighter behind 0442's pillar
counted as seen); the floors of `SC3_STATE_RENDER` are measured again on them (`motion-commands.md` 5). Its depth pictures drop the same faces and test the same texels' alpha (2.2
"Draw sections"). It leaves
the billboards out of its depth pictures with every other draw of sections 1 / 2: they write no z (2.2 "Draw sections")
[corrected 2026-12-20: "Not drawn: the flat and depth pictures of `tests/render_state.gd`"; corrected 2026-12-20: "The side
pictures of `tests/render_state.gd` draw them turned the same way, in the side's colour"; corrected 2026-12-20: "57 .. 606 of
them", "the port's flames over the empty frame, which its port pictures mark with alpha 255"; corrected 2026-12-20: "The
side pictures still draw the add / sub draws that are no billboards as whole sheets in the side's colour"; corrected
2026-12-21: "which `_flat` still draws as whole sheets, as the alpha-tested ones"; corrected 2026-12-21: "The side colour's
own material still culls the back faces that the lit shader of an opaque surface draws"; corrected 2026-12-21: "and still write
a section-0 alpha-tested layer's depth over its whole sheet"].
Draw entries with `w0 = 0x0089080b` repeat the geometry of the previous entry with one shared descriptor: the sphere env map pass of 2.2.
The pass is told by its program, not by w0 [C data, 2026-11-27; corrected: the exporter matched `0x0089080b` only]: 13 passes of
weapons 0384, 0424, 0425, 0481, 0483, 0484, 0487, 0535 and 0561 have `w0 = 0x0489080b` (op 0x0b's mode bit 2) and program 9, the env
pass without the fog word; they were exported as lit `__add` materials of their own before (`a5_parse.is_extra_pass`).

Correction for `stage-geometry.md` 2.1 (a4, "animated / skinned packets, not decoded"): the layout 4..10 quadwords per vertex with the
`0x8004/0x8000` flag word is almost certainly the skinned format above (`pos+weight / normal+flags / uv+adc / rgba`, repeated influences).

## 4. Shading blocks [C code + data]

The header word at +0x48 (w18) points at the model's **lighting tables** when the version (`byte0 x 1000 + byte1`) is above 9005
(553 of 555 models are 9014; FUN_001050e8 points 0x70001c14 / 0x70001c18 / 0x70001c1c at them): `{u16 counts[4]; u32 ptrs[4] at
+0x10}`; table 0 = ambient / diffuse colours (rgba, 0x10 each), table 1 = specular entries (0x20 each: colour rgb, then the five
highlight words +0xc..+0x1c), table 2 = the env pass's vectors (stage-geometry.md 3.3). 0008 at 0x3298: 4 colours ((0, 0, 0, 1),
(1, 1, 1, 1), (0.8, 0.8, 0.8, 1), (0.1, 0.084, 0.061, 1)), 8 specular entries (e.g. (0.3, 0.19, 0.14; -0.836, -0.616, 0.167, 5.087,
0.758)), 1 env vector. The op 0x0b of each material entry (2.2) indexes them; `a5_parse.shading_tables` / `light_op` read them, and the
fighter glb carries the result per material as `extras.sc3_light` (remake/engine/fighter_light.gd, root-a4.md 4.1). (Corrected
2026-10-18: the block was "between the node records, not decoded".)

## 5. Skeleton [C for the table layout, L for semantics]

### 5.1 Bone record (0x40 bytes, `parse_bones`)

```
+0x00 f32[4]  'q' param vector, NOT a quaternion: kinds 2/3 (fingers, face) = rest Euler angles (x, y, z) in turns + 1.0 (face (0.25,0,0.25,1),
              thumbs (-0.11,-0.11,0.03,1)); kind 7 = aim point in the driver's frame; SWING (kind 11): f32 spring length, u8[4] colliders,
              u8[4] links, u32 extended record (5.6); SHIT (kind 12) = collider orientation (Euler) [C]
+0x10 f32[3]  translation of the bone relative to its parent, in the parent's frame, METRES (e.g. mune2 (0.13,0,0), kubi (0.24,0,0))  [C]  (+0x1c = 1.0)
+0x20 f32[3]  'ext' REST ROTATION: Euler angles in turns, R = Rz(z) Ry(y) Rx(x) (EE FUN_00101638; FUN_001003b8 = Euler -> quaternion)  [C]
              e.g. tsumasaki (0,0,-0.25) = the engine's default toe rotation, te (0.25,0,0), SWING bones their spring rest   +0x2c u32 name pointer (0 = unused slot) [C]
+0x30 f32[3]  'wt' rule weights: [0] = share / slerp fraction (Z50 -> 0.5, I40 -> 0.4, X100 -> 1.0), [1] = twist share of kind 9 (X0 -> 0); body bones 1, 1, 0
              (kind 11: packed spring parameters +0x30..+0x3c, 5.6; kind 12: collider radii)
+0x38 u8[2]   0
+0x3a u8      'ref_a': kind 9 = bone whose twist feeds the X angle (the driver itself in the archive)
+0x3b u8      'ref_b': kind 4 = Euler axis (0 X, 1 Y, 2 Z); kinds 8/9 = frame the driver rotation is measured in (the driver's parent); kind 7 = roll bone
+0x3c u8 driver (bone index driving a constraint bone, else 0)  u8 parent (0xff = root)  u8 index (== slot; 21..29 in WEAP blobs, 5.5)  u8 kind
```
Rest rotation per kind (`a5_parse.rest_matrix`): Euler angles of +0x20, for kinds 2/3 of +0x00 [C: equals the rotation recovered from the skin data
(5.4) for every bone of 0008 that shares vertices with its parent, except bones whose authoring pose was off rest (the kind-7 aim bones, tongue)].
A CHAR blob has 77..190 named bones out of `w2>>16` = 78..196 slots (0008: 175 named of 184; **slots 21..29 are empty in all 322 files**: they receive
the weapon bones, 5.5), a WEAP blob 1..15 (`buki_1`, `buki_2`, `HA1__SPIN_`, ...).
The index byte is unique among a CHAR model's named bones and equals the record's position from 30 on (22733 bones of the 168 fighter
files, 2026-11-27) [C data]; the matrix arrays (fighter `+0xb94` / `+0xb98`) hold the bone of index k at slot k + 2 (0 the placement,
1 the root).  `sc3_gltf.bone_index` exports the names by index byte as the fighter root's `extras.sc3_bone_index` (None for an
unused byte); the remake resolves the matrix slots past the weapon's through it (`FighterRig.face_slot`, the viewer's
`_face_slot`).
Bones always extend along **local +X** (leg `(0.44,0,0)`, forearm `(0.3,0,0)`); the rest rotations of 5.1 turn the chains into the modelling pose,
the real pose comes from the animation (`animation.md`).

Body hierarchy (slot numbers = bone indices): 0 `mune1`(root) > 1 `mune2` > 2 `kubi` > 3 `atama`; 1 > 4 `sakotsu_r` > 5 `kata_r` > 6 `ude_r` > 7 `te_r`;
1 > 8..11 left arm; **12 `koshi` (second root)** > 13 `momo_r` > 14 `hiza_r` > 15 `ashi_r` > 16 `tsumasaki_r`; 12 > 17..20 left leg;
30..59 fingers (`oya/hito/naka/kusu/ko` 1..3, `_r`/`_l`), 60..85 face (`miken`, `mayu`, `eye`, `mabuta_*`, `hoho`, `bikon`, `chobo`, `kuchi_*`, `ago`, `bero1/2`),
86.. character specific bones: cloth/hair/belt/tail physics bones `NAME__SWING` (`HAIR101__SWING`, `BELT01__SWING`, `SLEEVE_r01__SWING`, `HAKAMA_l__SWING`) and
twist/helper bones.

### 5.2 Name coding and helper-bone grammar [C for the charmap]

Names are NUL-terminated strings in the footer area (pointer = absolute blob offset) in a custom byte map: `a..z` = `0x81..0x9a`, `A..Z` = `0xa1..0xba`,
`0..9` = `0x70..0x79`, `_` = `0x9f`, NUL = `0x40` (`decode_name`). Romaji bone names (`mune` chest, `kubi` neck, `atama` head, `sakotsu` collarbone, `kata` shoulder,
`ude` arm, `te` hand, `koshi` hip, `momo` thigh, `hiza` knee, `ashi` foot, `tsumasaki` toe, `oya/hito/naka/kusu/ko` thumb..little finger, `bero` tongue, `ago` jaw,
`buki` weapon).

Helper bones encode their rule in the name, the `kind` byte selects the run-time object (FUN_001ca468) [C]:

| kind | name pattern (example) | engine object (init / update) | meaning |
|---:|---|---|---|
| 0 | `mune1`, `te_r` | - | body bone (animated, slots 2..22) |
| 1 | `buki_1`..`buki_9` (WEAP) | FUN_001cfe40 / vtable 0x4b2db8 | weapon bone, placed by the clips (5.5) |
| 2, 3 | fingers, face | - | posed by the CHAR pose packs (`animation.md` 7); rest Euler at +0x00 |
| 4 | `hizakozo_l__ROT_hiza_l__Z50` | FUN_001d10a0 / FUN_001d11a0 | share of one Euler angle of the driver (5.3) |
| 5 | `momo_md_l__PROT_X50` | FUN_001d1430 / FUN_001d14e0 | keeps a share of the parent's twist |
| 7 | `sakotsu_rt_l__CONST_kata_l__ROT_sakotsu_l__X0` | FUN_001d0d90 / FUN_001d0e88 | aims +X at a point of the driver |
| 8 | `amr_l__SLERP_ashi_l__I30` | FUN_001d1720 / FUN_001d17e8 | fraction of the driver rotation |
| 9 | `shiri_r__SLERP_momo_r__I50_X0` | FUN_001d1918 / FUN_001d1a28 | fraction of the driver rotation, twist replaced |
| 11 | `HAIR101__SWING` | FUN_001cf9d0 (+ FUN_001cf040 springs) | spring physics |
| 12, 13 | `WAIST__SHIT`, `TIE__PHIT` | FUN_001cc960 | spring colliders: kind 12 = ellipsoid (orientation Euler(+0x20) * Euler(+0x00), inverse radii of +0x30) [L] |

`driver` (+0x3c) = the driving bone (e.g. 13 `momo_r` for `shiri_r`); the name's numbers are stored again as floats at +0x30 (5.1).
Kinds seen: CHAR 0,2,3,4,5,7,8,9,11,12,13 (4,903 rule bones in the 168 unique CHAR models: kind 4 1,688, 5 1,360, 7 680, 8 33, 9 1,142);
WEAP 1,4,11,15..20 (15..20 = `__SPIN_`, `__SCISSOR_` ... weapon mechanics, not decoded).

### 5.3 Posing and helper-bone rules [C] (`a5_parse.pose_frames`, `pose_world`)

The animation slots 2..22 are the rotations of bones 0..20 (`slot = bone + 2`); `M[bone] = M[parent] * (R_anim | t_bind)`. With that and the skinned packets
the mesh is posed (`Model.posed_mesh(world)`): `docs/samples/a5/a5_0008_pose_clip006.png` (clip 6 is a knock-down pose lying on the floor,
see `animation.md` 5 for the axes). Bones that the clip does not animate and that have no rule (fingers, face, hair/cloth, absent body slots) keep
the **rest rotation of the authoring pose** (5.4, `rest_rotations`), which equals the record's rest Euler rotation `E` (5.1) wherever the skin data
constrain it. Weapon bones: 5.5.

After the body pose the engine runs one update per helper bone (FUN_001d0980, bone-table order). Notation (column vectors; the EE stores the transposes):
`W` world matrices, `E_x` rest rotation of bone x (5.1), `rel(x, f) = E_x^T * W[f]^T * W[x]` (rotation part) = the local rotation of x against its rest,
measured in frame f; `Eul(a)` / `dec(R)` = Euler angles in turns <-> `Rz Ry Rx` (FUN_00101638 / FUN_00101e48), `t` = the bone-table translation, `wt` = +0x30:

* **kind 4 `__ROT_<d>__<axis><nn>`**: `a = dec(rel(d, parent(d)))`, keep only `a[axis] * wt[0]` (axis = +0x3b): `W = W[parent] * (E * Eul(a') | t)`.
  Elbow/knee/wrist helpers: `hiji__ROT_ude__Z50` turns half of the elbow hinge, `tekubi__ROT_te__X100` the full wrist twist, `ude_md__ROT_te__X50` half of it.
* **kind 5 `__PROT_X<nn>`**: `C = rel(parent, parent(parent))`, `v = C * X`; the engine removes the swing with the (not normalised) quaternion
  `(0, v.z s, -v.y s, sqrt(f + 1/2))`, `f = v.x / 2`, `s = sqrt(1/2 - f)` (FUN_001d14e0, reproduced bit for bit), reads the twist `tw` about X of the rest,
  and sets `W = W[parent] * E * (Rx(-(1 - wt[0]) tw) | t)`: `PROT_X0` cancels the parent's twist (keeps its swing), `PROT_X50` keeps half.
* **kind 7 `__CONST_<d>__ROT_<r>__X<nn>`**: origin `P0 = W[parent] * t`; target `P1 = W[d] * q.xyz` (+0x00, the driver's origin in the archive);
  the +X axis aims at P1: in the frame `A = W[parent] * E`, `dir = A^T (P1 - P0)`, `z = atan2(dir.y, dir.x)`, `y = atan2(-dir.z, |dir.xy|)`,
  roll `x = wt[0] * xangle(rel(r, parent(r))^T)` (r = +0x3b); `W = (A * Eul(x, y, z) | P0)`. Shoulder blades (`sakotsu_rt`) and chest sides (`mune_l/r`) follow the upper arm this way.
* **kind 8 `__SLERP_<d>__I<nn>`**: `W = W[parent] * (E * slerp(I, rel(d, ref_b), wt[0]) | t)` (ref_b = +0x3b, the driver's parent).
* **kind 9 `__SLERP_<d>__I<nn>_X<mm>`**: as kind 8, then `a = dec(...)`, `a.x = -wt[1] * xangle(rel(ref_a, parent(ref_a))^T)` (`X0`: no twist):
  buttocks `shiri__SLERP_momo__I50_X0`, groin `comaneci__I70`, armpits `waki__SLERP_kata__I40_X0`.

`xangle` = FUN_001d0aa8 (the x Euler angle, with the gimbal branch). Children of helper bones (e.g. `HAKAMA_l__SWING` below `hizakozo_l`, the
shoulder armour below `waki_l`) follow them. Verification: (1) evaluated on the recovered authoring pose (5.4), the rules land on the fitted helper
frames within 0.1 deg for **4,736 of 4,903** rule bones of the 168 unique CHAR models (kinds 4, 5, 8: all; kind 7 570/680, kind 9 1,085/1,142 - the misses are
the shoulder helpers of 27 models whose clavicle bones carry no vertex, so their authoring frame is not observable); all 28 of 0008. (2) Skin consistency on
the 424 clips of 0608 (every 6th clip, 3 frames each; vertices bound across an animated joint, spring cloth excluded): the largest distance between the
influences of one vertex drops from mean 7.3 / p90 16.3 / p99 29.8 cm (helpers rigid on their parents) to **6.5 / 14.0 / 27.9 cm**; around the shoulders
(all vertices with a shoulder bone) p99 24.0 -> 19.2 cm. Vertices bound to a helper and its own parent now differ by design (the twist / bend is
distributed), so the unfiltered per-vertex spread rises (mean 2.3 -> 3.3 cm) - that measure cannot tell a smooth twist from a tear.
**At run time** [C state, 2026-11-28]: the export writes every fighter's rules into `extras.sc3_helpers` (`sc3_gltf.helper_rules`:
bone, parent, kind, driver, the two reference bones (kind 4: the axis), wt, q, t, and the rest rotation `E` of every bone a rule
reads) and `engine/helper_bones.gd` (`HelperBones`) evaluates them after each pose (the VM's pose and smoothing, the world slots,
a clip played without the VM), in bone-table order, from the pose's world matrices, and sets each helper's local pose: the helper keys
the motion glb files baked on Mitsurugi's skeleton (motions_0000 / 0003, the common packs every fighter plays) are overridden by each
fighter's own rules. On the 21 save states (`SC3_HELPER_STATES`, `tests/test_helper_bones.gd`: every helper whose driver and parents
have slots, evaluated on the state's matrix array, against the state's own helper matrices) 3,624 helpers of kinds 4, 5, 7, 8, 9
equal the game's within 5.7e-6 (kind 4 1,260, 5 1,014, 9 819, 7 504, 8 27) [corrected: the baked keys were Mitsurugi's for the
common packs and Ivy's for bank 4, L].
**A weapon's helper bones** [C data, C code; C state, 2026-12-26]: eight weapon files hold rules of their own, all of kind 4: Setsuka's
parasols 0552 .. 0559, whose six ribs `JOINT0 .. 5__ROT_buki_3__Z100` hang below the shaft `buki_2` and take the whole z turn of the hinge
`buki_3`.  The record names its driver by the **fighter slot** 21 .. 29, the kind-1 record `slot - 21` of the weapon's own table
(FUN_001d10a0 [B03 0x1d1078], update FUN_001d11a0 [0x1d1178]).  39 clips of her pack a5/0652 turn `buki_3`, 22 of them clearly (67 .. 102 degrees): the
parasol opens.  sc3_collision_pass runs these rules from the weapon's list (context + 0x10) between "scale taken out" and "scale put back"
(5.6 "Weapon scale"): a rib stands at its unscaled offset from the shaft, and only its axes get the scale afterwards (1.0476 on her; none in
the K.O. replay's pass).  Exported as `extras.sc3_weapon.helpers`, appended to the fighter's rules by `WeaponAttach.merged_extras`
(`weapon`, `late`) and run by the same `HelperBones` [corrected: the export wrote the ribs at rest and nothing turned them, so the parasol
never opened].  On the save states (`SC3_HELPER_STATES`, the bodies' and the weapons' helpers together: 18,489 matrices of `states_impact`,
`states_flash`, `states_strong`, `states_stages`, `states_commands` and `states_petals`, 26 fighters of them Setsuka) the worst difference is
1.94e-5; the parasol stands open in two of them, the hinge 73 and 80 degrees from closed (`states_impact/i_01`,
`states_flash/g_2`), and shut in the rest.  The clips her second channel plays there give the same turn: 1209 at frame 26 73.6 degrees, 1167 at frame 27
80.0.  `tests/test_helper_bones.gd` turns the hinge
without a capture.
The spring physics of the `__SWING` bones runs after these rules (5.6); the exported files keep the springs at their engine rest `E`.
Not reproduced: the hand/face pose packs (`animation.md` 7). The hand IK of slots 23/24 runs in the viewer (`animation.md` 4).
(Corrected 2026-10: spring bones without skinned vertices were hung down the body by a heuristic [H]; the engine starts them at `E` and the
physics moves them.)
Renders: `docs/samples/remake/viewer_0008_clip187_helpers_rigid_vs_rules.png`, `viewer_0008_clip000_shoulders.png`.

### 5.4 Authoring bind pose (for glTF skinning) [C for the method, measured residuals]

The file stores no bind pose, but one can be recovered: under the authoring pose `B` every influence of a vertex lands on the same point,
`B[a] (p_a / w_a) == B[b] (p_b / w_b)`. `a5_parse.bind_pose` merges bones into rigid components by Kabsch fits on the shared points (most points first,
fit error <= 0.1 mm, >= 2 mm spread across the main axis), places each component (hierarchy root: `bind_world` = the bone-table rest pose of 5.1;
others: their rest rotation `E` under the placed parent, turned minimally to match the axis of 1-2 shared points, then translation), and refines all components by
block coordinate descent. With `IBM = B^-1` and the bind vertex `v = sum(B_i-rotated p_i + w_i t_i)` (= `posed_mesh(B)`), standard linear-blend skinning
reproduces the game formula exactly. Residual (largest distance between two influences of one vertex) over the 168 unique CHAR models:
median 5e-8 m, **all 168 < 1 mm (max 0.4 mm, 0054)**; 0008 (Mitsurugi): 6e-8 m.
(Corrected 2026-10: `bind_world` read the +0x00 vector as a rest quaternion - identity for most bones, 180 deg about X for every spring bone - so components
the skin does not constrain (twist of thin hair/belt chains, bones without vertices) took that arbitrary frame: residual up to 4.1 cm (0165/0167/0169)
and the bind skeleton disagreed with the engine rest by 90/180 deg on 20 bones of 0008, which broke the helper rules.)

**The lit normal** [C code + picture, 2026-12-22; corrected: "`normalize(sum_i R[bone_i] * n_i)`"]: the skinned micro-programs (set B
of 2.2: the diffuse and specular dot products of 182 / 442 .., the sphere map of 840) take `n = sum_i R[bone_i] * n_i` as it is; the
whole set holds no reciprocal square root. So a bent joint is lit by a shorter normal (two bones 90 degrees apart, half each:
0.71), and a scaled bone by a longer one: Night Terror's wings, whose weapon is drawn at the scale 1.15, are 15 % brighter than a
unit normal makes them, which was what the state `s0298_900` had left open (`motion-commands.md` 5 "Results": 8 / 5 / 3 levels -> 3 / 3 / 3).
A rigid part's normal is turned by its node's rows, each normalised (FUN_001023a8), so its length stays 1.
The port: Godot skins in a compute pass that normalises, so the skinned glb meshes carry the bind normal and the influences as
custom channels (`sc3_gltf.skin_channels`: TEXCOORD_2 .. 7 = CUSTOM0 .. CUSTOM2) and `engine/skin_normals.gd` hands the
skeleton's bone matrices to the shaders (`FighterLight`, the env passes); `tests/test_skin_normals.gd`, `tests/render_skin_normals.gd`
(with a display).

**Normals of no number** [C data; C picture, `s0428_300`, 2026-12-22]: 27 CHAR files (0050 .. 0055, 0069 / 71 / 73, 0110 / 112 / 114,
0117 / 119 / 121, 0140 / 142 / 144, 0147 / 149 / 151, 0182 .. 0187) and 6 WEAP files (0440 .. 0444, 0447) hold vertices whose normal is
0xffc00000 three times. A word of exponent 255 is an ordinary number to the VU, a huge one of its sign, so the lit colour saturates or
goes to 0 with the sign of the dot product; the export writes +-1e15 (`a5_parse.vu_numbers`) and keeps such a normal out of the sums
that would lose it [corrected, port: they reached Godot as NaN].

### 5.5 Weapon bones [C]

A WEAP blob's kind-1 bones `buki_1`..`buki_9` carry their fighter slot in the index byte (+0x3e = 21..29); FUN_0014c730 copies them into the
character's empty slots 21..29 when the weapon is loaded (other weapon bones are appended after the fighter's bones, name-matched first).
`buki_1` = the main weapon (blade + grip, origin at the grip), `buki_2` = scabbard / second weapon (Mitsurugi: the saya), longer chains for
whips and sectioned weapons (0062: `buki_1`..`buki_9`, each the parent of the next in the WEAP table). Their parent is the fighter's
per-style table (pose object +0xbe4, written every frame by FUN_001df440, `animation.md` 2.2); every clip names the slot whose frame its
stored local is in (header bytes +0x12..+0x1a) and stores that local (slots 25+2k / 26+2k, `animation.md` 4), and the pose evaluator
(FUN_001c5f00 / FUN_001c5ed8) re-expresses each layer's local in the table slot's frame [C code + capture, 2026-12-06; corrected: earlier
"re-parents them when the parent changes between clips (FUN_001c5d80 keeps the world transform during the blend)"].
0608 (Mitsurugi's moves, 424 clips): `buki_1` in `te_r` in 319 clips (grip offset (0.06..0.08, 0.04, 0) m), `buki_2` on `koshi` (the belt) in
51 clips and in `te_l` in 2; the remaining clips (-2/-3) take the weapon placement from the weapon layer (pose layer 5, a5/0000 chunk 9 per
fighter id; `animation.md` 2.4).
The exporter (`sc3_gltf.derived_tracks`) bakes the body-relative transform of every weapon joint per clip; clips with -2/-3 use the weapon layer
(with the grip tilt of flag 0x1000), for -1 (the game's sampler skips the slot, which keeps what it had [C code]) and the bones the layer does not place the pack's most common placement, the export's own choice (0608: scabbard on `koshi`);
the runtime places them by the table and each clip's locals instead (`FighterPose`, `animation.md` 2.2), the baked tracks serving a pose without
the motion VM (the viewer's `--vm=off`). Render: `docs/samples/remake/viewer_0008_clip000_weapons.png` (katana in the right hand,
scabbard on the left hip).

**The other weapon bones** (springs kind 11, helper kind 4 (5.3 "A weapon's helper bones"), mechanics 17/19/20; 372 bones in the 322 nested weapons, every one below a kind-1
bone, no name shared with its fighter) [C]: the engine builds their objects from the weapon model (FUN_001ca468 with a weapon id >= 0, list
context + 0x10, spring chains context + 0x14) and numbers them `ctx+0x18 - 2 + WEAP index` with `ctx+0x18` = the highest CHAR bone
index + 3 [C: Raphael 0119, highest index 156: `KEN1__SWING` (WEAP 1) = bone 158 in the emulator capture; Setsuka 0147, highest
index 198: `ctx+0x18` = 201 in RAM], i.e. right after the highest CHAR index (not after the CHAR table length); the parent byte is remapped through the same table, so a weapon spring
hangs from `buki_N` (fighter slot 21..29) or from another weapon spring. FUN_0014c730 then copies the records into the fighter's bone
table (kind < 4 into their slots, the others after the character bones `0x56 + n`, name-matched first) and remaps parents, links and
colliders. **The weapon's bind pose is its bone-table rest** `parent * (E | t)` (`a5.bind_world`): skin residual <= 8e-8 m on the
skinned weapons but Night Terror's wings (0592 .. 0597) and the seven of group 22 (0544 .. 0549, 0551), and every skinned vertex lies in the subtree of one kind-1 bone. The wings'
skin was authored in another pose, bent at buki_3 / 4 / 6 / 7: `a5.weapon_bind` recovers it from the influences as the fighters' (5.4)
where the table's rest leaves them apart (2.33 m -> 2.7e-7 m). Group 22's four-part weapons join their bars with a small skinned
prism of 20 vertices whose pose has buki_4 (0545 and 0551: buki_2 too) elsewhere than the table (0.72 m -> 0) [C data; C picture for
the wings, 2026-12-22: the stage behind them on state `s0028_300` 5.51 -> 2.83 levels off; corrected: "in all 9 distinct skinned
weapons", which drew the wings and the prisms torn at those joints].
Export (`sc3_gltf.weapon_gltf`, 5.9): every weapon bone is a joint node below its WEAP parent (by name) at its rest `(E | t)`; rigid
parts hang below the node of the bone they are drawn with, the skinned part is `<name>_skinned` on a skin of the weapon's own bones (bind = the
weapon's bone-table rest).  The engine's indices (highest CHAR index + 1 + WEAP index) are added when a fighter takes the weapon
(`sc3_gltf.engine_base` in the fighter's `extras.sc3_mount`, `WeaponAttach.engine_ids`; the export used the CHAR table length before).
**Weapon scale** [C]: the engine scales the matrices of the weapon slots 21..29 uniformly by the fighter's hip half width: the bone
table is loaded into a pose object (FUN_001c4a48 / FUN_001c4be0; fighter + 0x1180) that keeps every slot's translation and sets
`+0x3c4 = x(slot 13, momo_r) / 0.16` (and `+0x3c0 = x(slot 1) / 0.13`, which scales the weapon slots' clip translations,
`animation.md` 2.3 [C capture]); the pose evaluator FUN_001c73a8 multiplies the matrices of
bones 21..29 by `+0x3c4` times a per-slot vector (+0x4e0, (1, 1, 1) in every capture).  Setsuka 0147: x = 0.167616 -> 1.04760,
Raphael 0119: 0.1648 -> 1.03000 (both as in RAM), Mitsurugi 0008: 1.0 (`a5_parse.weapon_scale`; the mount of the fighter file (5.9) gives `buki_N`
that scale, the motions have no scale tracks). A `buki_N` whose WEAP parent is another kind-1
bone (49 CHAR files, e.g. Ivy's sword-whip 0062: `buki_1` > ... > `buki_9`, 0.19 m apart) rests below it when the weapon is attached (5.9), as in the engine's bone table;
the clips still place every kind-1 bone themselves. Render (Godot import, weapon bones only; left: rest, right: every weapon spring
turned 35 deg about z): `docs/samples/remake/weapons_0119_0074_0086_0062_rest_vs_bent.png` (Raphael's skinned rapier, the 0074 sword
with its tassel chain, the 0086 flag, Ivy's sword-whip). In the viewer (springs off / on, 0074 clip 20 at 0.5 s: the tassel
bends down from its rest along the grip; Raphael 0119 with his rapier): `docs/samples/remake/viewer_0074_clip020_tassel_springs_off_on_0119_rapier.png`.

### 5.6 Spring physics (`__SWING`, kind 11) [C: decoded from A10; L where marked]

Notation as in 5.3, but the EE stores row-vector matrices (rows = axes, row 3 = origin; `world = local * parent`); below, `M.x` is the
X axis of M. Angles are in turns. `Ck` = [0x39957c], `C1` = [0x399570], frame-rate constants set by FUN_0013cbc0 (60 Hz: `C1 = 1.0`,
`Ck = 0x3e276bb5` = 0.16350) or FUN_0013cab8 (50 Hz: 1.1988 / 0x3e48b438). Decoder: `a5_parse.swing_records`; the exporter writes the
decoded records into the `extras.sc3_swing` of the fighter's root node (`sc3_gltf.swing_extras`: the body's, `joints` empty); the springs,
colliders and kind-1 joints of a weapon are in its own file (`extras.sc3_weapon.swing`, `sc3_gltf.weapon_swing`, `weapon: true`, WEAP bone
indices, parent and links by name within the weapon, 5.5) and `WeaponAttach.merged_extras` appends them with engine numbers at load time (5.9).

**Record of a spring bone** (FUN_001cf9d0; `u16`/`s8` little endian):

```
+0x00 f32  L = spring length (the particle sits at bone origin + L * X)      +0x04 u8[4] colliders (bone indices, count +0x39)
+0x08 u8[4] links to other springs (count +0x3a)                             +0x0c u32 blob offset of the extended record (flag 4)
+0x10 t, +0x20 rest Euler E (5.1)
+0x30 u16 k: stiffness = k / 100000 * Ck        +0x32 u16: damping = v / 10000 (with the extended record: weight of mode A)
+0x34 s8, +0x35 s8: elevation limits * 0.25 / 127 (sorted)   +0x36 s8, +0x37 s8: azimuth limits * 0.5 / 127 (sorted)
+0x38 u8 force mode A   +0x39 u8 collider count   +0x3a u8 link count   +0x3b u8: 0 = wind-angle term on
+0x3c u8 flags (4 = extended record)   +0x3d parent   +0x3e index   +0x3f kind 11
extended record (0x20 bytes, in the bone-table tail [slots*0x40, w9)):
+0 u8 force mode B   +1 u8: != 0 -> collision mode 2, else 1 (`ext_mode`)   +2 u16 v: damping = (v / 10000)^0.3 (0 if v = 0)
+4 u16 weight of mode B / 10000   +6 u16 wind weight / 4096   +0x10 f32 collision radius (else L)
```
Without the extended record: mode B none, `ext_mode` 0, weights 1 / 0, wind weight 1, radius L. Archive (339 models with springs):
14,755 springs, 6,923 with an extended record; 1,795 ellipsoid and 144 plane colliders. Mitsurugi 0008: 65 springs, 5 colliders, no
extended records (e.g. `SLEEVE_r01`: k = 0.01308, damping 0.9, collider `WAIST__SHIT`, link `SLEEVE_c01`; the shoulder plates
`ARMOR_SHOULDER_l01..04`: mode 0, damping 1.0, elevation +-5 deg, azimuth -50..0 deg).

**Colliders** (FUN_001cc960, object vtable 0x4b2e08): frame = `(rot | t)` under the parent with `rot = Euler(+0x20) * Euler(+0x00)`;
kind 12 = ellipsoid with inverse radii `|1 / +0x30..+0x38|`, kind 13 = half space with normal `normalize(+0x00)`, kind 18 = capsule
(`+0x30` radius, `+0x34`). Each physics pass first recomputes their world matrix and its inverse (FUN_001ccb98).

**Chains** (FUN_001ca468 / FUN_001cfd48): connected components of "parent is a spring" and the link lists, members in bone order
(`+0x51` = index in the chain); a link pair is kept once, at the member that comes first. A spring whose parent is a spring keeps a pointer
to it (`+0x30`) and is anchored at that spring's particle; otherwise the anchor is `parent * t`.

**Driver** `sc3_collision_pass` (0x1cb1e8, context = fighter + 0xbc0, bone matrices `*(fighter + 0xb94) + 0x80`), once per frame from
`sc3_fighter_task_2nd_hitreact`; after a reset (`fighter + 0x22a0`: FUN_001cfe08 zeroes the states of the springs of the fighter's own
chains, context + 0xc, the word is cleared) 10 passes in a row [C code].  **The weapon's chains (context + 0x14) are not reset**: they get
the ten passes and swing on, initialised once, on the first pass after their load [C code, B03 0x1daca0; C capture 2026-12-25,
`console_tail_swing1.json`: the severed tail's springs keep their states through the camera's cuts; corrected: "every spring", the port's
`SwingSystem.reset` too]. The request (FUN_001e8f60) comes from the fighter's reset FUN_001d6918 (every round start, the
K.O. replay's start, an a3 scene's start motion) and from the event scene's camera cuts (FUN_0028efb8 [B03], `03` 2.4.1); the
remake takes it in the viewer's spring frame (`FighterMotion.take_spring_reset`, during the K.O. replay's copy mode only the
states are zeroed) [corrected 2026-11-26: the port never set it].
Per pass: (1) wind `W` = context + 0x80 (written every frame by the stage wind root, "Stage wind" below [C]), (2) helper bones and
colliders in bone order (5.3), (3) face pose, (4) every CHAR chain, (5) weapon chains. Per chain: the chain's parent bone rotation since
the previous frame `q = quat(prev^T * W_parent)` (the engine's FUN_001004a0, no orthonormalisation: the parent matrices have a scale error of ~1e-5) gives the centrifugal term (origin `O_c`, axis `A = q.xyz`, angle `a = |2 atan2(.)|`),
then every spring is integrated, then the chain is solved (FUN_001cd468) and committed. Spring states: `+0x53` 0 = init, 1 = integrate,
2 = follow (k = 0), 3 = rest; `+0x52` 0 = measure, 1 = commit, 2 = follow + commit, 3 = keep.

* **init** (FUN_001cf7c8): `M = parent * (E | t)`, particle `P = N = M * (L, 0, 0)`, velocity `V = 0`; then integrate (k > 0) or follow.
  **measure** (FUN_001cf8c8): link rest lengths `|P - P_link|`; the solve waits until every member is measured.
* **integrate** (FUN_001cf040): `D = damping * V`; centrifugal (parent a body bone, index < 0x15): `c = P - O_c`, `b = normalize((A x c) x A)`,
  `D += b * dot(b, c) * a`; wind (`+0x3b` = 0): `D += (1 - |dot(normalize(W), normalize(P - anchor))|) * wind_weight * W`; then mode A
  (and mode B if `ext_mode` != 0; the stiffness is then multiplied by the mode's weight), `s = stiffness * C1`:
  0 = `(0, -s, 0)` (gravity), 1 = `(0, +s, 0)`, 2 = `s * W_parent.x`, 4 = `s * (E * W_parent).x` (towards the rest direction),
  5 = towards the rest tip `parent * (E | t) * (L, 0, 0)`, at most `s` per frame, 3 = none. `N = P + D`; a spring parent receives
  `N_parent += (P - P_parent) * |D| / |P - P_parent|`.
* **A spring without a parent** (record byte `+0x3d` = 0xff): init, follow, rest and commit test for it and use the local `(E | t)`
  [C code]. The integrator does not (B03 0x1cf018): its wind and modes 2 / 4 / 5 read matrix 255, i.e. `*(fighter + 0xb94) + 0x4040`,
  past the 256-slot array: slot 1 (a root block) of the next array in memory, the pose of two frames earlier, for the first two arrays,
  and `fighter + 0x11510` (not decoded) for the third [C code]. The viewer's glb files have one such spring: `NUNOa2__SWING` (bone 184)
  of a5/0016 and a5/0018, with the wind on and modes 0 / 3; bone 184 is in no palette, has no rigid draw, no child bone and no helper
  rule referring to it, so its position is not seen [C data]. The port reads the identity there (`SwingSystem._integrate`; before
  2026-11-26 it indexed past its array and stopped the script, `test_swing.gd`).
* **follow** (FUN_001cf538, k = 0): `N = anchor + normalize(N_link0 - anchor_link0) * L`.
* **solve** (FUN_001cd468, on copies): project every particle to length L from its anchor; links (2 passes): if `|x_i - x_j| > r`, both move
  half of the excess towards each other, then both are projected again; collisions: per collider, `ext_mode` 1 tests the point at
  `anchor + radius * dir` (FUN_001cd2a8: ellipsoid push-out, plane, capsule FUN_001cc7c0), otherwise the half-step segment from the previous
  collider-local midpoint is swept (FUN_001cd068 -> FUN_001ccc18 segment vs. unit sphere in inverse-radius space; contacts may add the collider
  to the parent particle's list, at most 4); followers (k = 0) keep their offset to link 0; finally the link edges (midpoints) are swept
  against the colliders and both ends pushed.
* **commit** (FUN_001ced30): `M = parent * (E | t)`, `O` = its origin; `N = O + normalize(N - O) * L`; floor: `N.y >= floor height under the
  fighter` (0x4e4afc: sc3_collision_pass asks FUN_001c28d8 in mode 0 at matrix slot 1's x / z once a pass [C code B03 0x1cb2ac]; the
  first floor polygon of the cell, not a ring-edge polygon above it, `stage-geometry.md` 6); in the rest frame `l = M^-1 N`: elevation `atan2(-l.z, |l.xy|)` and azimuth `atan2(l.y, l.x)` clamped to the
  limits (FUN_001031c0 rebuilds the direction); the bone matrix = `M` turned by the shortest arc from `M.x` to `N - O` (FUN_00100618),
  origin `O`; `N = O + L * W_bone.x`, `V = N - P`, `P = N`.

**Build B03** (the DVD build the emulator runs, `02-executable-analysis.md` 6.6): every function above is identical to A10 after
normalising addresses (`fn_align.py`: same shape, same struct offsets, same float constants); B03 addresses: driver 0x1cb1c0, spring vtable
0x4b27e0, collider vtable 0x4b2808, `C1`/`Ck` 0x398f70/0x398f7c, floor 0x4e4afc, pause 0x4e4b00, fighters P1 0x3dd380 / P2 0x3fb500.

**Emulator capture** (2026-10-16, `tools/swing_capture.py`, PCSX2 attract mode, B03; files in `work/captures/`, not part of the sources):
runs of 300..900 consecutive frames of Zasalamel (0158), the block-29 fighter (0182), Setsuka (0147: 74 springs, 7 colliders, 26 chains)
and Raphael (0119: 41 springs + 1 weapon spring), one batched PINE request per frame. Results [C]:
* the RAM objects hold exactly the decoded record fields (k, damping, L, radius, weights, modes, limits): 0 mismatches over 114 springs;
  `C1` = 1.0, `Ck` = 0.16349681 (60 Hz);
* **the bone matrices are triple buffered**: `*(fighter + 0xb94)` rotates over three arrays (P2: 0x4009d0 / 0x4049d0 / 0x4089d0), one per
  frame, and **the pose evaluator does not write the spring bones**: before a pass their slots still hold what was committed three
  frames earlier, so a child spring integrates against its parent's matrix of frame n-2 (the one-step test below separates this from
  "rest pose" and "previous frame" by three orders of magnitude);
* the physics pause is per fighter: `sc3_collision_pass` gets `*(u8 *)(fighter + 0x22c4)` as its pause flag (global 0x4e4b00 only keeps
  the last fighter's value). Its only writer is the pause controller 0x419d54 (FUN_00199818 every frame -> FUN_001999a8: `+0x22c4 =
  paused | +0x22c5`, 0 in controller mode 2; +0x22c5 has only zero stores): in the controller modes 2 / 3 / 7 / 9 FUN_001999d0 toggles
  a side's pause on its pad bit 0x8000 [L: START] and opens the pause screen (FUN_002545f0), modes 1 / 3 take the request word +4;
  the flag is mirrored in DAT_00419d00, which the wind emitters, the battle phases and the stage effects read [C code]. No hit path
  writes it: the game has no fighter hit-stop through this flag (the camera director's mode 8 is a camera move, `05` 3). The viewer's
  Space pause freezes the whole step, which looks the same (2026-10-19);
* a sample is a clean "between two passes" state only if every spring sits at `origin + L * X` of its bone in the array the pointer
  selects: samples read in the middle of a pass (some chains committed, the rest still at the previous frame; P == N holds for both) and
  samples read after the pointer rotation / counter increment but before the pass fit no array or only the previous one (5..10 %);
* the floor height (0x4e4afc) is -0.0085..0.028 on the demo stages, and **the stage wind is not zero** (|W| ~ 0.003..0.07, changing every
  frame); the wind read after a pass is the one that pass used; Raphael's run (P2) is on stage 0358 (its wind object is the only one
  whose Para envelope holds all 325 non-calm targets, "Stage wind" below);
* weapon springs (separate chains, context + 0x14) sit 2.7 cm off their bone matrix: Raphael's `buki_1` has the scale 1.03 in RAM, the
  pass runs on `buki_N` divided by that scale and afterwards scales the axes of the weapon block again (below), so the stored spring
  matrix has |X| = 1.03 (0.9 m * 0.03 = 2.7 cm) while its origin and particle are the unscaled ones [C]; the scale is the fighter's
  weapon scale (5.5).
The capture also holds the whole fighter object per frame (`--fighter-struct`). Three EE RAM dumps and a save state of the same session
were taken (`pine_dump.py dump` / `savestate`) and deleted once the port was verified; they are reproducible from a running emulator.

**Runtime port** (`remake/engine/swing.gd`, Godot; tests `remake/tests/test_swing.gd`, `make test-godot`): the functions above one to one,
the weapon's springs as a second chain list run after the fighter's (FUN_001ca468 with a weapon id: every weapon spring takes the
"parent may be a spring" grouping branch, the pass loop has no `+0x4b` branch),
plus the triple-buffered spring slots (`SwingSystem.frame`) and the reset (`settle`: 10 passes). The chain builder reproduces the chains
in RAM (membership and order) of both captured fighters. **One-step test**: from the spring objects of frame n and the matrices of
frame n+1, one pass reproduces frame n+1 (particles, velocities, spring bone matrices): Setsuka 252 of 252 pairs (worst 2.7e-5 m) and
739 of 742 pairs (median 1.8e-6 m), Raphael 374 of 375 (median 1.8e-6 m; with his weapon spring `KEN1__SWING`, alone: worst 1.6e-6 m,
on the captured, scaled `buki_N` matrices that `step` divides like the engine, with the export's weapon bone indices as they are). The 4 remaining pairs are branch decisions at a threshold:
the anchor sits on an ellipsoid surface (|a|^2 = 0.999997 / 1.000002, t0 = +-3e-5 / 2.9e-6 against the 1e-6 limit), where the
VU0's own float rounding takes the other branch (0.2..2 cm for that frame).

Open: the branch for chains with flags `& 3`
(`chain + 0x4b`, ported, not met in the captures), the VU0 microprograms of atan2 / sincos (vcallms 0xf0 / 0x38; the same functions in
turns).

**Stage wind** (A10 addresses, identical in B03: WindRoot 0x1ef750, Para set-up 0x1ecb28, update 0x1ed300; port
`remake/engine/wind.gd`, tests `remake/tests/test_wind.gd`):
* **Source** [C]: a stage model node record `{u8 2, u8, u8, u8 type 5; u32 matrix offset; f32 strength; f32 period}` (stage object
  loader FUN_001621f8: records with byte 0 = 2 dispatch on byte 3 through the table 0x3dce68; type 5 = FUN_001f09e0).  62 of the 65 stages
  have one (not 0550, 0764, 0778): strength 0..10, period 0..12 s, direction = row 2 (+0x20) of the matrix (`a4_parse.stage_wind`,
  exported as `extras.sc3_wind` of the stage glb).  FUN_001f09e0 sets the base angles `az = atan2(x, z)`, `el = atan2(-y, |(x^2, 0, z^2)|)`
  (sic: not the horizontal length; the captured wind is centred on it) and queues the rebuild of the wind root's emitters (FUN_001f05c0).
  If a fighter has training option 4 on (`DAT_00465fd0` side bits & `DAT_00465fd4[99 side + 4]`, the training / dummy option
  table of QUERY 0x77) the record is replaced by el 0.0556, strength 20, period 0, and Para never calms [C]; in game modes
  (`DAT_00419d1e`) 0x10 / 10 strengths above 3 / 6 are compressed by 0.25 and the `EnbuWind` task is created [C]: mode 10 is a
  **demonstration** of one fighter (FUN_0019f238: fighter from the attract rotation `0x422098[DAT_0041a7c4]`,
  `FUN_001b16c0(5, 1, 10, ...)`, scene 8; `FUN_001d4620` also sets 10 briefly around the demonstration record's stage lookup) that
  **no arcade path starts** (FUN_0019f238 has no caller and the attract runs the modes 1 and 9 only, `../03-engine-and-game-flow.md`
  2.3) [C code + capture, 2026-11-21; corrected: earlier "the attract demonstration", and the brief store in `FUN_001d4600`], mode 9
  the attract demo bout (FUN_0019f0a0, random opponent); mode 0x10 is never set by the A10 code (all 15 stores of `DAT_00419d1e`
  read: constants 1, 9, 10, 0xd, the mode-select items 0x1b / 1 / 0x1a and copies of the previous mode), so both branches, and
  with them EnbuWind, are dead in the arcade.  The console's attract plays mode 10 (its step 2, `../03-engine-and-game-flow.md` 2.3
  "The demonstration on the console") [C code + capture, 2026-12-10]. The compression is ported (`StageWind.compressed`, the viewer
  passing its game mode; 2026-11-27).
* **WindRoot** (FUN_001efc38, task `WindRoot`, global 0x42a7f0; created by the bout set-up FUN_00199238 and the demo set-up
  FUN_0015d288): runs its queued commands, then for a default point and for both fighters sums the emitter list (+0x50, vtable +0x2c =
  force), multiplies by the scale +0x54 (0.2 during the intro, 1 in the bout) unless the switch `DAT_00419e10` is off, clamps |W| to 12 and
  writes `fighter + 0xc40` (context + 0x80) and +0x100 + 0x10 k (k = 0 feeds stage effects, FUN_001efbb0 / FUN_001efee0).  The
  sample point of a fighter is `fighter + 0x4450`, the default one (0, 64, 0); the root runs before the fighters move, so it samples
  the position of the previous frame [C, emitter capture below].  B03 globals (data = A10 - 0x600): root pointer 0x42a1f0, wind
  switch 0x419810, game mode 0x41971e, stage 0x41968c, EnbuWind fighter 0x41a038, ring-edge levels 0x425798 (s32 per side) with
  the collision table's loaded flag 0x425559 (A10 0x425b59, set by the table's loader FUN_001be820, returned by FUN_001bca48;
  corrected 2026-11-28: earlier "the music manager's on flag"); emitter vtables Para 0x4b2b28, Spot 0x4b2ab8, Shok 0x4b2a80, Ring 0x4b2af0, LBom 0x4b2a48.
  **One root for the whole game** [C code, 2026-11-28]: `sc3_wind_root_create` (0x1efb10) makes a top-level task
  (`sc3_task_create(0, ...)`; +0x50 = 0, no emitter, the scale +0x54 = 0) and nothing clears its pointer, so the root outlives the
  scenes.  It is made by the first of the battle set-ups (FUN_00199238, the battle load FUN_001a7e30, the event battle FUN_00193db0),
  of the select's init (`sc3_scene0b_init_battle_load` 0x265620) or of the stage wind records (FUN_001f09e0 when the pointer is 0);
  the battle set-ups (0.2 at the load's start, 1 at its end, `BattleLoad.wind`), the select's init (`FUN_0012f658(1, 0, 128)`, a
  clamp: 1) and event 4055 write the scale, so the logos, the title and the mode select before the first select have no wind and
  every select blows at 1 [corrected: "only the battle set-ups and event 4055 write the scale, so a scene before any battle has no
  wind"].  **Live** [C live, B03 PINE, 2026-11-28, `sel_wind` probe from the boot on free play]: the root pointer 0x42a1f0 is 0
  through the scenes 0x1d, 0x24, 6 and 7 (the title's stage 0778 has no wind record) and set at the select's first frame with the
  scale 1 and no emitter; then its list holds the background 0038's WindPara (el 0, az 0.41592 turns, strength 4, calm 0.666, as
  `StageWind.angles` gives for its direction) and a WindRing (el -0.2, az 0.0029, strength 4, calm 0.777); the joined side's
  preview counts `+0x4388` at 60 a second with `+0x22a0` = 0, the profile is 0 and the world stopped; the other side (no preview,
  `+0x2340` = 0) counts nothing; both fighters' `+0xc40` and the root's three outputs hold one vector (|W| 0.0001 .. 0.012 per
  frame: the Para's and the Ring's forces do not depend on the point).  A capture of a Standard select (`tools/wind_capture.py`, `work/captures/wind_select1.json`, 300 frames) holds the same two emitters on every frame: `tests/test_wind.gd` rebuilds both fighters' wind from them on 598 of 598 fighter-frames (`SC3_WIND_ROOT_CAPTURE`) and finds the Para equal to the one StageWind builds from `select_bg_0038.glb`'s record (base angles, strength, calm, the oscillators' frequencies, jitters and amplitudes; with `SC3_WIND_STAGE`; 0039's record fails every frame) [C live, 2026-11-28].  The Legend select's (`wind_select2.json`) equals 0039's on 300 of 300 frames, the training stage select's on its RANDOM cell (`wind_select3.json`, 900 frames: the cell's help box holds the stage's load, `../04-content-tables.md` 2.2.2 "The stage select's stage") 0040's on every frame, rebuilt on 598 of 598 and 1796 of 1798 fighter-frames (the two others the capture's first pair, the frame its stage word changed) [C live, 2026-11-28].  Every wind record, the bouts' stages and the views' (the select's background and previewed stage, the title's,
  the mode select's, the ranking's) queues FUN_001f0148 (+0x50 = 0, every child task killed: the Para, the Ring, the gusts, the
  blasts) and FUN_001f03f8 (once the list is empty: the record's Para and a Ring); a stage without a record leaves them.  The
  fighter loop's pointer starts at `DAT_0041b30c` and steps before its first fighter, so the fighters are `DAT_0041b310[0, 1]`:
  the select's previews too (`../04-content-tables.md` 2.2.2 "The previews' 2ND task").  The remake keeps the arcade's root in
  `GameFlow.wind_root` (`StageWind.new_root`, `rebuild`; the views' `StageRun` share it, `SelectView3D` sets
  `StageWind.SCALE_SELECT`; a flow bout blows it as the scene before left it until the commands its stage load's case 3 queues
  rebuild it from the stage's record a frame later, `BoutViewer._wind_in`, `StageWind.queue`, and writes its scale from the VS set-up on, `stage-geometry.md` 3.1 "The stage's clocks
  in a battle load" [C live 2026-12-11]).
  The emitters are child tasks of the root and
  `sc3_task_create` links a child after its parent, so the root sums the outputs of the previous frame before the emitters
  update [C]; the root runs before the fighters' physics pass (the captured wind read after a pass is the one it used).  Its rebuild
  command (FUN_001f03f8) creates a `WindPara` emitter from the stage record (only when +0xe0 < 1: the stage record sets -1, FUN_001f0548
  of the bout set-up sets the stage id) and a `WindRing` emitter (strength 4, el -0.2, az `0.05 * az_para * (r - 0.5)`).
* **Emitter** (a task below WindRoot, types 0..4 = Para, Spot, Shok, Ring, LBom from the jump table 0x4c4fd0): six oscillators at +0x90
  `{phase, frequency, jitter, amplitude}`: elevation pair (frequency 1/60, 5/60 per frame; jitter `(4 s + 43) %` then x sqrt 2, at most 1;
  amplitude `(s / 2 + 10) %`, Ring `+15`), azimuth pair (1/30, 5/30; `(4 s + 31) %`; `(s / 2 + 10) %`, Ring `+33`), strength pair
  (1/P, 5/P with P = 60 period, default 22.59; jitter 0.71, Ring 0.77; amplitude 0.79, Ring 0.87); calm probability +0xfc 0.666 (Ring
  0.777, 1 with the flag above).  Update (FUN_001ed7e8, Para and Ring): `phase += f (1 + jitter (2 r - 1))`;
  `el = el0 + 2/3 (sin e0 a0 + sin e1 a1 / 2)`, `az` likewise, `s = 2/3 (|sin| sin s0 a + |sin| sin s1 a / 2)` (sin in turns); `s + 1`
  unless `s < 0` and `r < calm` (then 0); `m = strength * s`, shaped `pow(m - 1, 1.2247) + 1` from 2, `m (1 + sin(m / 8 + 3/4))` below;
  output `+0x70 = lerp(+0x70, Ry(az) Rx(el) (0, 0, m / 600), 0.765)`.  The root keeps the sum at its default point (0, 64, 0) as `DAT_0055b720` (FUN_001f0160), the wind of the stage's own springs
  (`stage-geometry.md` 3.2 "Springs"; `StageWind.far`) [C code].  Force: Para = output; Ring = output * 0.25 * the fighter's
  **ring-edge level** (`DAT_00425d98[side]`, 0..3; 0 for the default point and while no collision table is loaded: FUN_001bca48
  returns the table's loaded flag DAT_00425b59, so 0 in the views without a stage table, the select's included): FUN_001bcbf0 sets it every frame from the collision polygon under the fighter, nibble 24..27 of its first
  vertex's attribute word (15 = keep the level; `stage-geometry.md` 6), which marks concentric bands 1 / 2 / 3 at the ring edge;
  the music manager uses the same levels for the danger music.  So the Ring emitter is an updraft that grows towards the edge.  `r` comes from four global
  generators (TT800 0x155078, Tausworthe 0x1551c0, Park-Miller 0x154f98, combined MRG 0x155298) shared with other systems:
  the set-up (FUN_001ed010 / FUN_001ed460, the gusts' FUN_001ee500) draws a random elevation and azimuth from TT800, a negative
  strength from taus88 and the phases from the MRG (elevation pair), taus88 (azimuth) and Park-Miller (strength); every phase step
  (FUN_001ecee0) draws TT800, the calm test the MRG (a young gust, under 4 frames, skips it); the rebuild's ring azimuth
  (FUN_001f03f8) is the Para's base azimuth, or a Park-Miller draw without one, x (taus88 - 0.5) x 0.05; a WindLBom blast draws
  MT19937 (two at its start, two a frame, azimuth first: FUN_001ef218 / FUN_001ef368) [C code, 2026-11-28].
* **Capture check** [C]: inverting the smoothing on Raphael's run (`T_n = (W_n - 0.235 W_n-1) / 0.765`) gives exact zeros on 189 of 514
  frames (the calms; any other factor leaves residues) and puts every other target inside the Para envelope of stage 0358 (angles
  +-0.13 turn, shaped magnitude 0.57..17.25); a 20,000-frame run of the port has 33 % calms (capture 37 %) and the median magnitude
  10.09 (capture 10.08).  The P1 runs (Setsuka, swing_p1 / fighter_p1) fit only 55-59 %: 30 % of their targets lie about 0.2 turn off
  the base azimuth with magnitudes up to 35: attack gusts and the Ring updraft at the ring edge (emitter capture below) [C].
* **WindShok** gust (type 2; set-up FUN_001ee500, presets FUN_001eefb8 / FUN_001ef0a0, start FUN_001ee8d0, update FUN_001ee9b0,
  force FUN_001eee18) [C]: the same noise wind (elevation pair `(0.2 s + 3) %`, one azimuth oscillator 1/30 `(0.1 s + 2) %` without
  the 2/3, strength pair 1/22.59, 5/22.59 amplitude 0.29; calm only after 4 frames; output faded by `1 + sin(3/4 + life_left / 4
  life)`), started at a point and moving `0.02 strength` per frame along (el_move, az_move); its reach (1 m) grows by the distance
  travelled times `life_left / life`; it dies after `life` frames.  Before its start (first frame) +0x120 / +0x124 hold the move
  angles; the start replaces them by the velocity.  Force at p: `l = r.x a + r.y b + r.z n` with `r = p - pos`,
  `n` = direction of motion (y clamped to 0.9999), `a = n x Y`, `b = a x n` (rows, not their transpose); full output if `l.z < 0`
  (the wake), `|l| < reach`, `|l^.x| < 1 - f0`, `|l^.y| < 1 - f4`, else `(1 - |l| / fc)^0.765` within `fc`.  Presets: vertical
  (`fc` 1.7, `f0` 0.35, `f4` 0.02), horizontal (1.5, 0.05, 0.4).  Sources: **attacks** FUN_001e8190 (unless the wind is off), called
  by the attack-window update FUN_001b5ed0 once per attack, on the frame its status flag 0x21 (`fighter + 0x2391`, inside the
  active window `rec+0x36..0x38`) turns on: strength `min(max(rec+0x08, rec+0x0e, rec+0x26) + 100, 300) / 15` (the knock-back
  speeds of groups 0, 1 and 5 of the attack record, `09-hit-resolution-and-stun.md` 2), life 6 frames per unit, noise direction
  from the table 0x42a280 by the hit kind `rec+0x34 & 0xf` (1: azimuth -40 deg, 2: +40, 4: elevation +20, 8: -30, 5/6/9/10 mixed,
  0: elevation -10) plus the facing `fighter + 0x43d4` (turns), start at the origin of a matrix slot k chosen by the attack flags
  (FUN_001b6770: k = 1, 9, 13, 17, 21, 23, 24 of the array at `fighter + 0x54d0`, whose bone i is slot i + 2: the block before bone 0,
  `te_r` 7, `te_l` 11, `ashi_r` 15, `ashi_l` 19, `buki_1` 21, `buki_2` 22, the points EnbuWind samples too), vertical preset when `fighter + 0x3b68` = 2; it moves horizontally along the
  facing (move elevation 0; the move azimuth comes from a register the code does not set at the call, which holds the facing:
  `az_move - az0` = -(table azimuth) in 29 of 29 captured gusts [C]); **EnbuWind** FUN_001ef5c8 (modes 10 / 0x10, which the arcade never reaches; the fighter of FUN_001d4780):
  each frame the sample points (tip `(1, 0, 0)` of `buki_1` weight 0.5, or both weapons 0.33 for resource ids 4, 5, 0xf, 0x14,
  0x16, 0x17, 0x1b, 0x1c, both weapon origins 0.5 for 0xb, both ends of `buki_1` for 0xc; plus the origins of `te_r`, `te_l`,
  `ashi_r`, `ashi_l` 0.33) that moved faster than 5 m/s against the previous frame's matrix array (+0xb98) start a 5-frame gust
  of strength `speed weight 0.75` along the motion (sic: `az = atan2(z, x)`, `el = atan2(+y, h)`), vertical when |el| > 0.15;
  the third source, FUN_001d4c98 (from the movement pass FUN_001e4090), runs only with training option 0x47 on
  (`DAT_00465fd4[99 side + 0x47]`): a moving floor that carries the fighter (rotation about the centre by `-speed dt 0.2`, speed
  `DAT_0042a3b8` = 1.0, random-walked by the training code FUN_00308fb0) and starts a gust at the fighter every 0.7 s of the bout
  phases 1..3 (strength `clamp(5 |d| (0.25 + r speed), 4, speed + 4)`, life 60); training only, not ported.
  **Attack class** (`fighter + 0x3b68`, sc3_motion_start 0x1b4710; the motion command `SET_ATTACK_CLASS` 20 can override it):
  3 when the hit-zone mask has no weapon zone (`mask & 0xf00000` = 0), else 2 when `rec+0x4e & 0xbfff` (signed) >= 0x10, else 1;
  4 for kind 0x10 with group-0 yaw 0 and |pitch| < 20 (resource 0x1c with weapon 0xb: 1).  The facing `fighter + 0x43d4` =
  `atan2(Z.x, Z.z)` of the root slot matrix (5 of 5 sampled frames of the P1 capture).
* **WindLBom** blast (type 4; FUN_001ef180 / 0x1ef218 / 0x1ef368 / 0x1ef4b0) [C], created by the effect spawner FUN_002806c0
  at the fighter's root slot when the effect's kind (`(arg2 >> 12) & 0xf`) is 1, 5, 7, 8 or 0xf, at most once per 60 frames per
  side; its callers are the motion commands 2018 / 2019 (every pack's falls, slams and throws, `06-combat-logic.md` 8.0.2 "The body's
  impact" [corrected 2026-12-24: read as unused]) and the stage event FUN_001c0b30 (effect 0x110a, kind 0xf: a fighter with status flag 0x27 facing one of the stage's event
  points (table 0x425e00) within 60 deg, 0.5..3 m above the floor):
  strength 8, life 30 ticks, radius speed 10 m/s by default; muted if another blast within 0.5 m has more than half its life
  left; the radius grows by `speed / 60` per frame (x 0.94 each frame); a bias direction `(cos az cos el, sin el, sin az cos el)`
  with `el = 0.1 u`, `az = v` (u, v wander by `r / 4` modulo 1); force inside the radius `n strength life_left / life / 60
  (n . dir + 1.1) / 2` with y x 0.75.  `WindSpot` (type 1) has no creator in the code.
* **Emitter capture** (2026-10-17, `tools/wind_capture.py`, PCSX2x6, B03 attract demo: game mode 9 then 1, stage id 25 = a4 0428; 1500 frames,
  `work/captures/wind_attract1.json`) [C]: the root's list held Para + Ring in every frame and 1..4 `WindShok` gusts in 1255 of them;
  all 29 gusts have `life = 6 strength` (strength 7.3..18.7), i.e. attack gusts; EnbuWind was off (`0x41a038` = 0); the ring-edge
  levels were 1 / 2 / 3 in 139 / 997 / 630 of the 3000 fighter-samples (radius 6.0..6.7 / 6.7..7.4 / 7.2..8.0 m), and in a check
  of every 7th frame (430 fighter-samples) the level equals the nibble of an a4 0428 collision polygon under the fighter in all
  but 2 (band borders).  Rebuilding every fighter's wind of frame n from the emitter states of frame n-1
  (Para, Ring x the side's ring-edge level **of frame n-1** (the music manager updates after the root), the gust / blast forces at
  the fighter position of frame n-1, x the root scale, clamp 12) matches the RAM value within 1e-5 m in 2982 of 2992
  fighter-frames (median 5e-10).  The other 10 are explained: 4 are frames where the root ran its queued rebuild (clear, then
  new Para / Ring with zero output: wind 0, the emitters re-created in the list), 4 are scene transitions where P1's counter
  stood while the wind ran on (the Para phase advanced 0.27 / 2.38, about 11 / 140 updates, within one counter step), 2 are a
  torn sample (the gust state of samples 625 and 626 is identical, i.e. read after the next update).  This explains the extra
  wind of the P1 runs of 2026-10-16 (Setsuka): attack gusts and the ring-edge updraft, not EnbuWind.
* Port (`remake/engine/wind.gd`): Para, Ring, Shok (attack source `attack_gust_record` with `attack_slot` / `attack_class`, EnbuWind
  source `enbu`), LBom.  The viewer drives the stage wind for each fighter at its own point `+0x4450` and ring-edge level DAT_00425d98[side] of the
  frame before (the root's task runs before the fighters', `StageWind.fighters_step`; until 2026-12-23 both took the command line's fighter's), and
  the gust of either fighter's attack on the frame its active window opens (FUN_001e8190 from FUN_001b5ed0, `BoutViewer._attack_opens`).  Without a
  bout: the Ring updraft with the level of the polygons under its fighter
  (FUN_001bcbf0 on the stage's collision table, `StagePush.ring_level_at`, `stage-geometry.md` 6), the gust of each clip's attack when its
  active window opens (`extras.sc3_attacks` of the motions glb: per clip the attack records of the motions that play it; a motion
  record's clip A id is the chunk-1 clip index, 206 of 207 attack windows of a5/0608 fit their clip), and EnbuWind in the demonstration (`--demo`, the arcade's `--console-attract`: on the demonstrated fighter's resource id) or with
  `--enbu` in any bout (dead code in the arcade; the console's demonstration runs it);
  not driven: the stage-event blasts, the training options, the motion script's `SET_ATTACK_CLASS`.  `test_wind.gd` rebuilds the
  captured wind with the port's force functions (`SC3_WIND_ROOT_CAPTURE`, 2982 of 2992).  Every random number
  comes from the game's generators as above (`GameRng`; `StageWind.share` hands the root the bout's or the flow's one state,
  `test_wind.gd` `_generator_tests`), so a run equals the game's only where every other caller between two draws is ported too.

**Engine reference for the port** (A10 addresses; field offsets as in FUN_001cf9d0 / FUN_001ca468):

* Matrix helpers (row-vector convention, `p' = x r0 + y r1 + z r2 + r3`): 0x102dd0 add, 0x102e18 sub, 0x102e60 dot, 0x102e90 cross,
  0x102eb0 scale, 0x102f28 transform point, 0x102f60 rotate vector, 0x103000 normalize (keeps w), 0x1030b0 length, 0x103118 distance,
  0x101dd0 quaternion -> matrix, 0x101110 `(dst, parent, R)` = rotation `R` under the parent, 0x101098 `(dst, P, C)` = full local `C`
  under `P`, 0x101638 Euler (turns) -> matrix `Rz Ry Rx`, 0x1004a0 matrix -> quaternion, 0x100ff0 rigid inverse, 0x100fa8 transpose,
  0x100618 shortest-arc quaternion, 0x100ae0 sincos (turns), 0x100c28 atan2 (turns, VU0), 0x1031c0 `(el, az)` -> `(cos az cos el,
  sin az cos el, -sin el)`, 0x100e58 ln, 0x100d88 exp.
* Spring object (0x260 bytes, float index `fN` = byte `N * 4`): `P` +0x60, `N` +0x70, `V` +0x80; `f0xd` stiffness, `f0xe` weight A,
  `f0x10` weight B, `f0x11` damping, `f0x12` radius, `f0x13` wind weight, `f0x24` L; limits `f0x90..0x93` (elevation, azimuth);
  colliders from `f0x44` (stride 0x18), links `f0x26 + 2k` (rest distance in the next float); bytes `+0x3c` mode A, `+0x3d` mode B,
  `+0x3e` flags, `+0x3f` `ext_mode`, `+0x50` wind term, `+0x51` index in the chain, `+0x52` / `+0x53` states, `+0x14` next in the chain,
  `+0x30` parent spring, collider-local midpoints from `+0xc0`.
* State vtable: `+0x14` (0x37b520) state `+0x53`: 0 init (0x1cf7c8), 1 integrate (0x1cf040), 2 follow (0x1cf538), 3 rest (0x1cf6c8 = init
  without a state change); `+0x1c` (0x37b598) state `+0x52`: 0 measure (0x1cf8c8; becomes 1 when k >= 1e-6, else 2), 1 commit (0x1ced30),
  2 follow + commit + `P = N` (0x1cf678), 3 `P = N` (0x1cf7b0). The init sets `+0x53` to 1 when k >= 1e-6, else 2.
* Chain object: `+0x00..0x3f` the parent bone matrix of the previous pass, `+0x40` next chain, `+0x44` first spring, `+0x48` spring count,
  `+0x49` collider scratch base, `+0x4a` count of flagged springs, `+0x4b` any flags `& 3` (the centrifugal setup below runs for `+0x4b`
  == 0; the other branch is ported but not met in the captures).
* Centrifugal setup per chain: `Q = quat(transpose(prev parent matrix) * parent matrix)`, `O_c` = parent origin, `A = Q.xyz`,
  `a = |2 atan2(sqrt|1 - w^2|, .)|` (0x100c28 with one visible argument); then the previous matrix is overwritten.
* Chain solve: all springs of the chain must be measured (`+0x52` != 0), otherwise the solve is skipped and the springs are committed
  as they are. Collision mode 1 (`ext_mode` 1) tests the point `anchor + normalize(x - anchor) * radius` and re-projects to L; the other
  mode sweeps from the stored collider-local previous midpoint; rigid springs (k = 0) copy `x_link0 - anchor(link0) + anchor_i`. After the
  commit the collider-local midpoints are stored again (`collider.inverse * P`).
* Colliders update through vtable 0x4b2e08 `+0xc` at the start of every pass (frame `+0x20` = parent * (rot | t), inverse `+0x60`);
  helpers: 0x1ccc18 segment vs. unit sphere, 0x1cc7c0 sphere vs. point, 0x1cc6e8 ray-sphere advance.
* Driver order: wind -> helper / collider list (context + 8) -> weapon list (context + 0x10) -> face pose (0x1cbb98) -> CHAR chains
  (context + 0xc) -> weapon chains (context + 0x14) -> weapon scale restored. Also called from `task_1st` with mode 1.
* Weapon scale (0x1cb1e8 start / end): before the pass the matrices of bones 21.. (count context + 0x20 = the weapon's kind-1 bones)
  are divided by their scale (0x102488 reads it into 0x55bc50 + 0x10 k, 0x102440 applies `1 / s`) and copied to the matrix block of the
  weapon (index `ctx+0x18 - 2 + k`, 5.5); after the pass the scale is applied again and the copy refreshed (mode 0) or written back
  (mode 1); the port (`SwingSystem.step`) divides the axis lengths of slots 21..29 out of the matrices it is given and puts them back.
  So **within the pass everything on the weapon stands at unscaled offsets on unit axes**: the mechanisms (5.8), the helper bones (5.3) and the nested springs' bones
  (a bone below `buki_N`).  After it, in mode 0, FUN_001cb178's list of nine applies the scale to the axes of the **first nine matrices of the weapon's
  block** besides the kind-1 slots: a nested bone with a WEAP index of 9 or more stays at 1 (weapon 0402's ten mechanisms, Yoshimitsu's 0472..0479).
  In mode 1, the K.O. replay's pass, only the kind-1 slots get it back and every nested bone stays at 1.  The scales (+0x1660, FUN_001e8d70 sets them
  **after** the pass, so the next tick's pose takes them): 1.05 on Voldo's arms, 0.931 on group 11, 1 elsewhere [C code + C capture, 2026-12-25;
  corrected: the port stretched the nested offsets and axes by the scale and took it one frame early].  The scaled axes stay in the matrix
  array, and the pass three frames later reads them there as the stale matrices of the follow and rest springs (modes 2, 4, 5) [C capture,
  2026-12-25: `console_tail_swing1.json`, 4,900 one-step samples of the tail's springs, median 0.7 um, 13 over 0.1 mm (`console_tail_swing2.json`:
  5 of 524 steps over, one at a camera cut and four on arrays read before the weapon slots got the scale back); with unit axes in the
  port's ring, as before, a free run left the console from its fourth frame on].  Port: `FighterRig._scale_weapon`,
  `Spring.late` / `WeaponMech` `late`, `recorded`; `test_weapon_mech.gd` `_scaled`, `test_swing.gd` `_nested_scale`.
  The weapon chain loop is the CHAR loop without the `+0x4b` (flags `& 3`) branch (no weapon spring of the archive has flags);
  a weapon spring's parent is `buki_N` (index 21..29, not < 0x15), so it never gets the centrifugal term.
* Pause (`+0x22c4` flag, the pass's `DAT_004e4b00`): integrate and follow return at once, and so does the chain solve
  FUN_001cd468 (B03 FUN_001cd440: its whole body under `DAT_004e4b00 == 0`), which is what runs the commits: no spring commits
  under the pause, its bone keeps what the array held (the commit's own pause test, no floor clamp and no `V = N - P`,
  `P = N` update, is not reached through it) [C code, 2026-12-07; corrected: "commit skips the floor clamp and the update"].
  With P1's `+0x22c5` poked to 1 in an Ivy fight, her joints at full weight, over 37 reads her frame counter `+0x4388`, matrix
  pointer, every spring's P / N / V and matrices stay, the joints in the last committed pose, at their particles [C capture,
  2026-12-08, `swing_joints_ivy_pause.json`, read by a one-off script]. So the pause stops the fighter's step before any pass
  [L: that byte feeds both `+0x22c4` and FUN_001997d8, which reads either fighter's, and the capture does not tell which of
  them stops it; P2 was not read]. The controller rewrites `+0x22c4` every frame, so a poke of that byte does not hold. The
  arcade never sets either (the pause controller's states, below; its state word read 0 in the fight).
* **Chained weapons** (2026-10-19) [C code; C capture 2026-12-07 for Maxi and Ivy, `motion_joints6.json`, `swing_joints_*.json`]: for the fighters 4 / 0xb / 0x4b / 0x51 (Maxi, Ivy,
  Aurelia, Li Long; Li Long only `buki_1` / `buki_2`) the weapon's kind-1 joints get spring objects too (FUN_001ca468 case 1 ->
  FUN_001cfe40, vtable 0x4b2db8 (B03 FUN_001cfe18, 0x4b27b8), 0x270 bytes, type 0xb, chained like weapon springs: `buki_1` -> `buki_2` -> ...,
  on the context's weapon chain list `+0x14` with the weapon springs [C capture; earlier L]): the spring init FUN_001cf9d0 on the
  joint's record, then L (+0x90) 0.175 m, k (+0x34) 0.02, weight A / damping (+0x38 / +0x44) 0.75 (Ivy / Aurelia) or L 0.2 m
  (`buki_1`) / 0.5 m, k 0.01, 0.95 (Maxi / Li Long), limits elevation -0.25 .. 0.25, azimuth -0.5 .. 0.5 turns, no wind (+0x50 = 0);
  `+0x260` / `+0x264` point to the spring context's mode `+0x1c` and weight `+0x24` (FUN_001e6838, `06-combat-logic.md` 8.0.9).
  Their `+0x14` (FUN_001cffe0): `N = P + V x damping`, plus `(0, -k, 0) x DAT_00399570` in mode 1 (no centrifugal term, no push of
  the parent spring); their `+0x1c` (FUN_001d01b0; never measured, so the solve leaves N alone): in mode 0 or at weight <= 1e-6 the
  joint keeps its clip pose (the evaluator writes it), its particle goes to the tip (L along x) and the parent spring's particle
  to its origin; else the root's particle is put back at L from the joint, a child's anchor `t := parent^-1 x N_parent` (it hangs
  from its parent's particle), it is committed like a spring (FUN_001ced30) and blended with the clip pose by the weight
  (FUN_00101938: clip at 0, physics at 1), the particle at the blended tip; then `V = N - P`, `P = N`. The children commit after
  their parent, so in the clip branch a parent's particle ends on its child's origin, not on its own tip (Ivy's `buki_1` ..
  `buki_8`). The joint's rest `+0x20` is never rewritten: the FUN_00101dd0 after the commit fills its first argument, a stack
  matrix nothing reads, from the quaternion in its second [C code; the captured rest equals the record on every frame]. The
  mode and weight are the frame's own, written by the VM before the pass (with the frame before's the root lands up to 0.34 m
  off). **Checked against the game** [C capture, 2026-12-07]: `tools/motion_capture.py --joints` walks both weapon chain lists
  and reads every joint object each frame (`tools/swing_capture.py` reads them too); on `motion_joints6.json`
  (`tools/pad_scenarios.json` `maxi_ivy` / `ivy_maxi`, 2,680 frames, mode 1 throughout) the port's force and commit, started
  from the captured objects and the game's clip slots, give the game's particles, roots, anchors and tips within 1e-6 m, its
  full-weight matrices within 2e-6 m and a basis row 1.6e-5 off, and its blends at a partial weight within 7e-6 m / 2.5e-5, on
  2,939 frames in the clip branch, 693 at the full weight and 486 at a partial one (Maxi 284, Ivy 202)
  (`remake/tests/test_fighter_pose.gd` `_joint_step`, `SC3_POSE_WEAPONS=1`, floor 1e-4). The blends cover every child [2026-12-08;
  until then only `buki_2` was compared]: 486 of `buki_2` and 202 each of Ivy's `buki_3` .. `buki_9`. A child's clip pose hangs
  from its parent's clip pose, not from the parent's blended slot (`_clip_chain`; hung from the blended slot Ivy's blends are up
  to 0.05 m off), the leg pass's lift on every local. `tools/swing_capture.py` reads them
  live as well: its layout keeps the fighter id `+0x2324` the weapon's spring setup is given (B03 0x1e037c `lh a3,0x2324(s2)` ->
  FUN_001ca440), and `remake/tests/test_swing.gd` steps the joints of a swing capture where its after-pass matrices give their
  clip pose back: the root's always (its matrix stays the clip's), every joint's in the clip branch, and at the full weight a
  child does not depend on its own clip pose; at a partial weight only the root is stepped. On the live captures the
  port steps them as the game [C capture, 2026-12-07]: `swing_joints_maxi1.json` (Maxi, 400 frames) within 1.9e-7 m in the clip
  branch (554 joint steps), 6.8e-7 m at the full weight (34) and 1.7e-7 m at a partial one (9 roots); `swing_joints_ivy1.json` /
  `swing_joints_ivy2.json` / `swing_joints_ivy3.json` / `swing_joints_ivy4.json` (Ivy's 9 joints, 400 / 1,200 / 1,580 / 1,995
  frames, her weight 0 throughout all but ivy3) within 7.2e-7 m in the clip branch (31,770), 8.1e-6 m at the full weight
  (1,890) and 9.6e-7 m at a partial one (233 roots). Later [C capture, 2026-12-08] `swing_joints_ivy5.json` (1,996 frames,
  weight 0) within 5.0e-7 m (17,469), `swing_joints_ivy7.json` (1,619 frames) within 5.3e-7 m in the clip branch (8,154),
  2.1e-5 m at the full weight (3,285) and 1.1e-6 m at a partial one (306 roots), and `swing_joints_maxi2.json` (2,104 frames)
  within 5.5e-7 m (3,390), 3.6e-6 m (442) and 1.0e-6 m (185). Two kinds of sample are no pass to step from: a matrix array read before
  or during the joints' commit with their objects read after it (the other springs committed; ivy3's frame 251: none of the
  children committed, 543: the first four), which the commit's own result gives away, every joint but the root at its blended tip in the physics branch
  (`swing_capture.joints_off` at 1e-5 m: 7 of ivy3's 528 physics-branch frames, 1 of maxi1's 33; the test's `_committed` at
  its 2e-5 m; with the filter off the children's particles of frame 251 still step within 4.3e-7 m); and a pair across two
  rounds, the counter `+0x4388` restarting every round (0 with the round's reset request `+0x22a0` set, before its first pass,
  which counts 1: `docs/09`; ivy3 read 8 .. 1579, then 0 .. 7), so a capture is split in runs where its counter falls
  (`swing_capture.runs`, the test's `_run_keys`) and the capture takes every counter of each run anew (ivy4: 5 .. 1554, then
  0 .. 443 of the second round, whose 5 .. 443 one `seen` set for the whole capture dropped).
  Since 2026-12-08 the capture rejects a matrix array of another pass itself and reads the counter again
  (`swing_capture.reject`; its reasons are kept in the file's `dropped`): every committed spring has to sit at its tip, as
  in the test (the median let a half-committed array through: 26 of ivy5's 1,996 frames, up to 0.23 m);
  `swing_joints_maxi2.json`, taken so, holds none. After a bout the spring objects are gone, and the capture ends there
  (`LOST_LIMIT`; `swing_joints_ivy4.json` ran to its timeout and counted 21,829 rejected reads [L: the same forced bout taken
  again, ivy5, kept 1,996 frames to ivy4's 1,995 and then read freed objects]).
  **What the arcade never runs** [C code + data, 2026-12-07; the reachability L]: *mode 2* needs Ivy's status value 4 = 8, which
  no KH11 script (native 20 sets value 4 to 0 .. 7 only), no a3 scene (command 4022 sets it to 3) and no engine call (B03
  FUN_001b1d70: 0 / 2; FUN_001d68f0, FUN_001e6298: 0) writes, and the captures hold 0 / 1 / 2 / 4 / 5 only (289,000 fighter
  frames); its force is mode 1's without the gravity term (FUN_001cffb8 adds `(0, -k x c1, 0)` in mode 1 only). Forced (value
  4 = 8 poked in an Ivy fight, `swing_joints_ivy7.json`; `swing_capture.py --poke 0x257c:2:8` does it), the port steps it as the game: 2,889 joint steps within 2.1e-5 m,
  where mode 1's gravity would be 2 cm off in the median; a capture taken with that option, `swing_joints_ivy8.json` (600
  frames), steps 4,725 mode-2 joints within 6.7e-5 m [C capture, 2026-12-08]. *The pause*
  (`+0x22c4` / DAT_004e4b00) is the pause controller's, whose pause states the arcade never enters (`03` 2.4.1, `05` 4.6); `+0x22c4` is 0 on
  every frame of the 29 motion / AI captures, the training ones included. Under it the fighter's step does not run and the
  joints keep their last pose (the Pause item above, [L]) [corrected 2026-12-08: "the joints show the evaluator's clip pose"].
  *Aurelia (0x4b) and Li Long (0x51)* are no fighters of the arcade: the id -> roster table B03 0x4c417e holds the ids 0 .. 48
  and `sc3_roster_row` (B03 FUN_001d5d40) indexes it with no bound test, so these ids have no model, weapon or motion slot, and
  every writer of a fighter id gives roster ids (the select's grid, the random pick's pool, the attract's rotation table
  0x4c2680, the Standard courses, the Legend courses, groups and fallback 0x4d8e90, the default Legend table 0x4d8eb0). Their
  branches are Ivy's (0x4b) and Maxi's (0x51, but for `buki_1` / `buki_2` only), so the captured code is theirs. Ported: `SwingSystem`
  chain springs (`extras.sc3_swing.joints`, built by fighter id; `chain_mode` / `chain_weight` from the VM each frame; the viewer
  writes the joints relative to their skeleton parent `body`; `--value=4,1` holds Ivy's whip mode:
  `docs/samples/remake/viewer_0062_chain_weapon_clip_vs_physics.png`).

### 5.7 Face bones and the eyes' look [C code, 2026-10-18; C against the game 2026-10-19]
The spring context's setup (FUN_001ca468) gives every face bone (kind 3, index 60..85) an object in the helper list (context + 8):
the eyes (bones 62 `eye_r` / 70 `eye_l`, FUN_001d1bc8, vtable 0x4b2ec8) keep the rest pose `Euler +0x20 x Euler +0x00` (as a
quaternion, `+0x20`), the translation `+0x10`, the parent `+0x3d + 2` and the scale `+0x30..+0x38`; context +0x308 / +0x30c point to
the two objects and +0x300 / +0x304 to their look-vector slots (object +0x30); the other face bones get FUN_001d1fd8 objects (vtable
0x4b2ee8, update FUN_001d20b0: slot := `(q | t)` with the rows scaled by `+0x30..+0x38`, every frame) and their rest translations go to
context +0x90 + 0x10 k, their parents `+0x3d + 2` to context +0x230 + 4 k. In 322 models with face bones, 134 of them have a bone-table
rest rotation other than the authoring pose the glb bakes (`a5_parse.rest_rotations`), and 24 a scale other than 1.
* **Face pose** (FUN_001cbb98, after the helper lists): the 26 face slots (+0xf80 = slots 62..87, locals by then) are split into
  quaternion / translation / scale, the expression layers context +0x2a0 + 0x80 k (k < 5: a clip, a 26-bit mask +0x10, per-bone weights
  +0x18; sampled by FUN_001c37b8 with the channel table 0x4c3500) and a second model's face (context +0x520 with weights +0x208 and
  bone indices +0x1a0) blend into them (slerp / lerp), and each slot := `parent x local` (parent index context +0x1a0 + 4 k).
  [corrected 2026-10-19] The context is the spring context + 0x90 (fighter +0xc50): the layers are fighter +0xef0 + 0x80 k, written
  by the face controller FUN_001d3338 (fighter +0x4630, `animation.md` 7), and "the second model" +0x520 = fighter +0x1170 is the
  fighter's own previous matrix array (+0xb98): every face slot eases toward last frame's local pose (`inverse(previous parent) x
  previous slot`, scale divided out) by the weights +0x208 = fighter +0xe58 (0.7, 0.5 in the DAT_00419d02 = 2 mode (the battle's loading profile, `03`), 0 while the
  controller is inactive), after the layers. A layer's sample keeps the slot's own value for the components its pose does not store.
  Ported: `remake/engine/face_pose.gd` (layers and smoothing), `remake/engine/face_ctl.gd` (the controller).
* **Look vector** (sc3_collision_pass, before the helper list runs): `context +0x310 = context +0x320 - mean(eye world positions)`
  (the target +0x320 = fighter +0xee0, written by FUN_001e50b8 from the eased eye target +0x44c0, `06-combat-logic.md` 8.0.7); the
  objects' slots get its address (0 without eyes).
* **Eye update** (FUN_001d1cb0, from the helper list with the matrix array + 0x80): slot := `(q | t)`; while on (object +0x34 =
  flag 0x18 of FUN_001e50b8) and |v|^2 > 1e-12: heading `atan2(v.z, v.x) - atan2(X.z, X.x)` and elevation
  `atan2(v.y, |v.xz|) - atan2(X.y, |X.xz|)` (turns; X = the parent's world x axis), each wrapped to half a turn and clamped to
  +-0.07 / -0.04 .. 0.02 turns; slot := `parent^-1 x (parent x slot x Euler(elevation, heading, 0))` (FUN_00101638, so the eye turns
  in its own frame); object +0x36 (command 61, fighter +0x3dbc) negates rows 0 and 2; last the rows are scaled by `+0x30..+0x38`.
Ported: `remake/engine/face_pose.gd` (`FacePose`, fed by the fighter glb's `extras.sc3_face` = `a5_parse.face_records`, with the other face bones' rest pose; the viewer runs
it after the pose, `--eyes=off`; `docs/samples/remake/viewer_0008_eyes_look_on_off.png`: Mitsurugi's eyes turned up 0.02 turns
against his lowered head, toward the stand-in's head).
**Verified (2026-10-19) [C]** on `work/captures/eyes_attract1.json` (`tools/eye_capture.py`, attract mode, costumes 0021 / 0044
found by their eye offsets): `test_face_pose.gd` poses both eyes from the game's head slot, eye target +0xee0, look flag, layers,
smoothing and last frame's eyes; on 3584 eye samples the rotation error is 0 in the median and p90 (max 0.004 / 8 mm: the first
frames, another costume), including the clamped frames (the camera target of the intro, smoothing 0.5) and the look vector from
this frame's eye positions.

### 5.8 Weapon mechanics (bone kinds 15..20) [C code 2026-10-19; C capture 2026-12-25]
The spring context's setup FUN_001ca468 gives the weapon's mechanism bones objects of their own (helper-list vtables; the update
runs in sc3_collision_pass after the pose, `slot := parent x local`, local = the bone-table rest `Euler +0x20 x Euler +0x00 | +0x10`
times the object's turn, A10 = B03). Only five WEAP files have them (`a5_parse.mechanisms`): Voldo's katars 0400..0407 (`HA1__SPIN_`
/ `HA2__SPIN_` under `buki_1` / `buki_2`, two `__SCISSOR_Y20` blades under each), Nightmare's 0480 (two `__STAREEYE_Y30_Z30`) and
0485 (two `__RANDLID_Y19` lids, one `__RANDEYE_Y12_Z15`).
* **15** (FUN_001d2118 / update FUN_001d21e8): the rest, static (despite the name `RANDEYE`); its rows and translation are scaled by
  the parent's weapon-slot vector FUN_001cb178 (slots 23..31 or the WEAP range ctx+0x18 .. +9, else 1).
* **16** (FUN_001d2310 / FUN_001d23e0): `rest x Ry(angle)`, a frame counter `+0x34` (+1 a frame, -1 after 299): angle = `+0x30`
  (= `wt[0]`, turns) except frames k <= 16: `(cos(k & 15 / 16 turn) + 1) / 2 x +0x30` - the lid blinks shut at k = 8; scaled like 15.
* **17** (FUN_001d2598 / FUN_001d2698): `+0x30` = 0.8 x min(wt[0], wt[1]) turns, `+0x34` = its cosine. After the rest, in mode
  DAT_00419d02 = 1: the target v = the opponent's slot 2 (battle phase 1..3 or DAT_00419e38), the camera +0x480 (game mode 0x10), else
  the own head's (slot 5) x axis; d = max(x . v, +0x34) for the slot's world x axis, and the world rotation turns by
  `atan2(sqrt(1 - d^2), d)` about `x cross v` (FUN_00100298 = the Hamilton product `axis x slot`).
* **19 `__SPIN_`** (FUN_001d2938 / FUN_001d2a08, jump table 0x4c3600): `rest x Rx(a)`, the angle a (+0x30, turns, wrapped to
  [0, 1) by FUN_0012f688) += the speed v (+0x34) of mode +0x38: **1** eases v toward 1.25 dt by 0.125 dt a frame, **2** accelerates
  by 0.3846 dt up to 3.846 dt, **0** coasts and, once `a + 6.395 v < 1 <= a + 10.64 v`, brakes (mode 4, v x 0.95), **4** v x 0.95 a frame
  until `a + v` reaches the full turn: a = v = 0, mode 0; **3** and others reset (dt = DAT_0039956c = 1 / 59.94, read through PINE).
* **20 `__SCISSOR_`** (FUN_001d2d08 / FUN_001d2df0, jump table 0x4c3620): `rest x Ry(sin(p) x +0x34 x open)` (+0x34 = wt[0],
  0.0556 turns = 20 degrees; the rest alone while p = 0), the phase p (+0x30, step 10/19 dt) and the opening (+0x38, 0.6 at first)
  of mode +0x3e: **1** snips (p runs, the opening eases to 0.6 by 0.03), **2** / **3** open to 1 (by 0.03) and run p to 0 / 0.5
  (reached only from below: from above it keeps cycling), a scissor directly under joint 21 (`+0x3c` = 1) instead moves p back to 0
  / up to 0.25 with the opening at 1; **4** runs p to 0.25 or 0.75 and sets mode 0; **0** holds; others zero p.
The setup keeps the spin whose parent's index byte is 21 / 22 at context `+0x28` / `+0x2c` (fighter `+0xbe8` / `+0xbec`) and up to
8 scissors per joint in the groups `+0x30` / `+0x50` (grandparent 21 / 22, or parent 21 with `+0x3c` = 1). **The switch**
FUN_001e69d8 (2ND task's tail, before the pass): the status values 35 / 36 (DAT_004c4268) set the scissors' mode of joint 21 / 22
when 1..4, values 37 / 38 (0x4c4270) the spin's mode when 0..2; the scripts set them 218 / 167 / 178 / 148 times.
**Checked** [C capture, 2026-12-25]: `mech_attract1.json` .. `mech_attract3.json` (`tools/mech_capture.py`: attract bouts forced to Voldo and
Nightmare, `--poke` running every mode of the switch, `--weapons` their packages 0402 and 0485) hold every kind; from each tick the next one's states equal
the port's to the bit and the matrices are within 5e-6 (1.7e-5 on the stares) (`test_weapon_mech.gd`, `SC3_MECH_CAPTURE`; the third alone: kind 15 449 steps, 16 898,
17 1320, 19 2254, 20 6340).  What it took [corrected: the port's floats, one pass at a reset, scaled offsets]: the EE's arithmetic (sums and
products cut toward zero); **ten passes** in the frame of a spring reset (`+0x22a0`, 5.6), which run a mechanism ten steps ahead; and the
unscaled weapon of the pass (5.6 "Weapon scale").
Ported: `remake/engine/weapon_mech.gd` (`WeaponMech`), fed by the fighter glb's `extras.sc3_mech` (bone, kind, parent, rest, t,
`a` = wt[0], `b` = wt[1], side, direct), switched in `HitReact.tail`, run by the viewer after the world step, under the K.O. replay's freeze too (`06` 2 "What the replay leaves live") (`--mech=off`,
`--mech=S,P` forces the values 35 / 36 = S, 37 / 38 = P; `docs/samples/remake/viewer_0032_weapon_mech_off_on.png`: Voldo's katars at
rest and snipping / spinning, `--mech=1,2`).

### 5.9 Weapon files and the attach (the remake) [C code; checked against the earlier single-file export 2026-11-02]
The weapon index `w` can name any of a group's eight WEAP packages (`368 + 8 r + j`; the game draws it for computer-chosen fighters from the
weapon table, `04-content-tables.md` 2.2.1, and the remake's select offers those) on any costume of its fighter, so the remake keeps the weapon
apart from the body.  What the data allows [C]: the chunk 9 nested in every CHAR file (322
of 322, and the half-B twins) is byte-identical to the WEAP file `368 + 8 r + (k & 1)`; the kind-1 joint set (`buki_1`.. up to `buki_9`, names
follow the slot) is the same in all weapons of a group (only Inferno's j = 2 has one joint of two); a skinned vertex never blends bones of
different kind-1 roots (12,423 vertices in the 233 files), so a weapon's skin does not depend on where its roots stand.
* `fighters/fighter_NNNN.glb` is the body: no `buki_N`, no weapon parts, no `sc3_mech` / `sc3_hit_shapes`, `sc3_sound` holds the voices only, `sc3_ik`
  the size only, `sc3_swing` the body's springs (`joints` empty).  `extras.sc3_mount` says where a weapon goes: `hands.r` / `hands.l` = the
  body-relative rest of `te_r` / `te_l` (translation `t`, quaternion `q`), `scale` = the weapon scale above, `base` = the number the engine
  gives the weapon's first non-kind-1 bone (highest CHAR index + 1, `sc3_gltf.engine_base`).
* `weapons/weapon_NNNN.glb` (one per WEAP slot, 233 files; the four old-magic packages 590 / 591 / 598 / 599 have none): the bones as nodes in the
  weapon's bind pose (`a5.weapon_bind`, 5.5), the rigid parts `weapon_<bone>` below their bones, `<name>_skinned` (vertices in that bind pose, inverse
  binds = that pose's inverses) and `extras.sc3_weapon`: `bones` (parents first: `name`, WEAP index `i`, `parent`, local rest `t` / `q`, `slot` 21..29 for
  a kind-1 bone), `rigid` ({node: bone}), `skinned`, `weights` (a file with two weight words or more, the console's 1267 .. alone: `values`,
  the words of the table +0x44 by entry, null for a null pointer, and `nodes`, {skinned node: the entry whose word weighs its draws};
  `FighterMotion.words_off` / `FighterRig.show_drawn` leave a part out while its word is 0, `a3-scene-package.md` 3.3 "The tail comes off"), `swing` (springs, colliders and kind-1 `joints` as in `extras.sc3_swing`, `bone` /
  `parent_bone` = WEAP indices, `weapon: true` on the records), `helpers` (the helper bones' rules, as `extras.sc3_helpers`, 5.3), `mech`, `hit_shapes` (base64), `sound` (the SE bank), `ik_mode` (the kind-1 count,
  the hand IK runs for 1), `env`, `light` (the materials' env passes and light constants, as `sc3_env` / `sc3_light` of the body), `glare`
  (chunk 2's records, 5.10).
* `remake/engine/weapon_attach.gd` (`WeaponAttach.attach(scene, weapon glb)`, `attach_default(scene, fighter glb)` = the costume's weapon) runs before
  anything reads the skeleton: it adds the weapon's bones to the fighter's `Skeleton3D` (a kind-1 root top level at the hand's rest times
  the scale, `buki_1` in `te_r` and the others in `te_l`; a kind-1 bone below another kind-1 bone at the parent's rest times its local `(t, q)`; the other
  bones below their WEAP parent at `(t, q)`), moves the rigid parts to `BoneAttachment3D` nodes and the skinned part onto the skeleton (its skin binds
  by bone name) and writes the merged extras onto the fighter root (`merged_extras`: the weapon's springs, colliders and joints with the engine numbers
  `slot` for a kind-1 bone, `base + WEAP index` for the others, `sc3_ik.mode`, `sc3_helpers`' rules, `sc3_mech`, `sc3_hit_shapes`, `sc3_sound.weapon`, the env passes after the body's, the light
  constants, `sc3_glare`), so every consumer (FighterRig, SwingSystem, WeaponMech, HitShapes, the viewer) sees one fighter with its weapon.  A weapon whose bone names the
  fighter already has is refused (`first_taken`).
* Checked against the single-file export it replaces (58 fighters, the first two costumes of each roster entry, with their default weapon): the merged
  extras equal the old ones (springs, colliders, joints, IK mode, mechanisms, hit shapes, sound, env, light), every weapon bone has the old parent and
  rest (< 2e-6), rigid geometry is identical, skinned vertices at the rest pose agree within 5e-5 m (Python) and, loaded in Godot, 3e-7 m (Raphael 116 /
  weapon 512, Ivy 62 / 440, Yoshimitsu 86 / 472, Setsuka 146 / 552), apart from zero-position padding vertices no triangle uses.  The motion files keep the joint set of the
  costume's weapon (`motions_gltf`): the same joints in every weapon of a group but Inferno's j = 2, which lacks `buki_2`.

### 5.10 The weapon glare (GlareMan) [C code 2026-11-22; types 0, 1 and 3 checked against captures 2026-11-27]
WEAP chunk 2 is not a hit-capsule table but the weapon's **glare**: strips of light that slide along the blade and a star flash, drawn
by the task GlareMan (vtable 0x4b5078: init FUN_002945f8 -> parse FUN_002952c8, update FUN_00295748). `a5_parse.glare` reads it,
`extras.sc3_weapon.glare` of the weapon glb carries it (`root-a5.md` 3).
* **File** (ints big-endian, floats little-endian): `+0` 0x3fd, `+4` version (f32; below 1.3 nothing is read), `+8` record count, the
  records from `+0xc`, each starting with (type, bone code). A **part** is (type, code), a 0x78-byte header, n, n points `(x, y, z, w)`
  in the bone's space (w = the half width there) and 4 bytes. The header: flag (0 -> 0, 1 -> 1, else -1: the spline mode, 1 =
  linear), 4 bytes, speed (f32; `+0xd4` = speed x 60 / fps), rate (`+0xd0`), the segment count (the low byte of the next word,
  `+0x8e`), loop (> 0, `+0xe6`), alpha (`+0xd8`), the colour R, G, B (the vertex colour, A = 1), 0x50 bytes nothing reads.
  **Type 0** is one part; **type 1** a header nothing keeps, 4 bytes, n and n parts, parts 2..n created on the first part's bone
  and spline flag and following it (`+0x150` = the first); **type 3** (the set, vtable 0x4b5280) a header of which only the speed
  is kept, 4 bytes, n and n parts each on its own bone: the set moves one glint over the chained parts. An unknown type ends the parse.
  The bone code (FUN_00294880): 9 / 0x12 the spin of joint 21 / 22, 10 / 0xb / 0x13 / 0x14 the first / second scissor of joint 21 / 22
  (5.8), else the kind-1 bone with index 0x17 + code (`buki_1` = code 0); a missing bone gives slot -1. In the 233 WEAP files: 115
  have glare, 137 records (90 type 0, 38 type 1, 9 type 3), 196 parts, all with flag 1, loop 0, 3..9 segments and 2..16 points;
  only weapon 498's code 1 names no bone (it has `buki_1` only).
* **The part** (init FUN_00295888): `+0x94` five blocks ("rings", `+0x8f` the current one, +1 mod 5 a frame) of 2 x segments vertices
  (0x40 bytes: `+0` u = 0 / 1 for the pair's two vertices, `+4` v = j / (segments - 1), `+0xc` ADC: 1 for each block's first two, the
  others 0 while on (FUN_00295db8), 1 when off (FUN_00295e38), `+0x10` position, `+0x20` colour RGBA). `+0x98` the spline object:
  FUN_001033d8 the natural cubic through the points with uniform knots (`A[i+1] = P[i+1] - P[i]`; B solves `B[i-1] + 4 B[i] + B[i+1] =
  A[i+1] - A[i]`, B at both ends 0; with two points the game reads `A[2]` past the array), `P(t) = P[s] + t (A[s+1] - 2 B[s] -
  B[s+1]) + 3 B[s] t^2 + (B[s+1] - B[s]) t^3` (FUN_001036a8), its derivative the tangent (FUN_001037d8); in mode 1 the point is the
  linear blend of P[s], P[s+1] (FUN_00294180) and the tangent `P[s+1] - P[s]`. The segment lengths `+0xb4` integrate the cubic tangent's
  length (trapezoids over 16 steps, FUN_00103970 mode 1) in either mode; `+0xbc` their sum, `+0xc8` the widths (the points' w),
  `+0xcc` the largest. FUN_002942d8 maps the arc s to (segment, s / its length), past the end (n - 2, 1).
* **Each frame** (FUN_00296be8, every part): drawn (`+0x6e`) while on (`+0x8c`, the WPNMDL view byte `+0x23` and the fighter's
  `+0x2338`, FUN_00295f20); the camera eye (FUN_00135d60: the camera director's weighted eye over its 8 sub-cameras); the bone
  matrix M; the tip = M x the last point; the counter `+0x28` + 1, the recompute flag `+0xe7` = ((`+0x28` + byte `+0x33`) mod 6 = 0);
  the ring + 1.
* **Type 0** (FUN_00297ea0 -> FUN_00296d98), while the fade `+0x100` > 0: on `+0xe7` FUN_002962c0: d = norm(eye - tip), c = minus the
  shadow direction of light channel 0 (FUN_001444f8(0x80000001), stage-lights 0x710), h = norm(c + d), n = norm(M's rotation x the
  axis `+0x130`, (0, 1, 0), or (0, 0, 1) for resource id 0x54); if h . n < 0 the flip `+0xe8` = 1 and n turns round; the target `+0xf0` =
  vtable+0x44(min(|h . n|, 1) x speed); f = (clamp(c . n, 0, 1) + 1) / 2, the brightness `+0xf4` = 0.6 + 0.4 f; the flash
  (FUN_00296068) starts when the cooldown `+0xe4` is 0 and f > 0.995 (then `+0xe4` = 300, else -1 a call). Every frame the glint
  `+0xec` += (`+0xf0` - `+0xec`) x 0.25; the fade (FUN_002968b0) moves by 2.7 / fps in mode 1 (in) / 2 (out) and stops at 1 / 0.
  The type 0 +0x44 (FUN_00297dd8): L = length + 0.4, f = x mod 2L, mirrored past L, then FUN_00297ca0(f - 0.2): it slows the
  target near the middle (from the half length minus 0.2 length on, by up to 2.6667 / fps x 1.3) and limits its step to
  2.6667 / fps a frame, and FUN_00297980 sets the length rate `+0x140` from that slowing (r in 0.35 .. 1: ((1 - (r - 0.35) / 0.65) -
  `+0xfc`) / 6, else (1 - `+0xfc`) / 6, both limited to (3 / fps) / 6); the result is clamped to 0.05 .. 0.95 of the length.
* **The strip** (FUN_00297b50, vtable +0x20): `+0xfc` = clamp(FUN_00297aa0(`+0xfc` + `+0x140`), 0.001, 1) (the strip shortens near
  the ends: within m = min(rate x `+0xf4` x 0.5, length) of an end the factor is the distance / m); then on `+0xe7` the full build
  FUN_00297340 and the untwist FUN_002969a8, else FUN_00297690 moves the previous block's pairs by their centres' shift. The build: the
  glint s = `+0xec` -> (segment, t); the centre pair (vertices segments - 1, segments) at P(s) with the half width lerp(w[seg],
  w[seg+1], t), capped (FUN_00296220) to (max - 0.015)(1 - (0.8 - x) / 0.8) + 0.015 for x = |a . n| <= 0.8, a = norm(eye - tip); each
  pair is the point plus / minus the cross product of (point - eye) and the tangent scaled to the width (FUN_00296510, the sign
  turned by the flip, the loop byte inverting it); half the pairs up to min(s + Lh, length), half down to max(s - Lh, 0), evenly,
  Lh = rate x `+0xfc` x `+0xf4` x 0.5. The alpha (FUN_00296738): `+0xf8` (FUN_00296688: 0 for x < 0.04, else (`+0xf4` - 0.6) x 0.99 /
  0.4 + 0.01, times (x - 0.04) / 0.26 below 0.3) x (`+0xfc` < 0.3 ? 1 - (0.3 - `+0xfc`) / 0.3 : 1) x `+0x100` x the file's alpha; the
  current block takes min(a, 1) x 0.55, and when the ring moved every other block's alpha is multiplied by 0.65 (a trail of 4 fading
  copies). The untwist swaps a pair whose (v0 - v1) points against the previous pair's.
* **Type 1** parts after the first (FUN_00297ee8) put their glint at the same fraction of their own length (`+0xec` = first.ec /
  first.length x length), copy `+0xf4`, `+0xfc`, `+0x100`, and keep the flip 0. Their speed `+0xd4` stays 0, as a set part's: the
  file's speed is converted only by the STRIP part's parse FUN_00294c88 (type 0, type 1's first part) and for the set itself
  (FUN_00295018); the loops of FUN_00294e28 / FUN_00295018 leave it in the other parts [C code + capture, 2026-11-27].
* **Order**: the tasks run in their creation order (a set before its parts, a type 1's first part before the others), and each
  part's update is followed by its strip preparation (vtable +0x24, FUN_00297b50) before the next part runs, so a FOLLOW part copies
  `+0xfc` of this frame's preparation of its first part [C capture glare_select1, 2026-11-27: with all updates before all
  preparations the copies lag one length rate behind].
* **Type 3** (FUN_00298550): its spline runs through (the parts' cumulative lengths, 0, 0), linear; once every part has a length it
  starts (FUN_00295970: ec = target = length / 2, then its frame step FUN_00296be8; FUN_00298550 runs FUN_00296be8 again the same frame, so a set's counter and ring advance twice on its first frame [C code, 2026-11-22]); on `+0xe7` FUN_002962c0 with +0x44 = x mod length, the glint eases 0.25 along the
  loop (with wrap, FUN_002983c8); FUN_00298260 makes the part under the glint active (on, `+0x158` = the local s clamped into
  0.0001 .. length - 0.0001) and turns the others off with alpha 0 (FUN_00296968 / FUN_00295e38, only those still on); the flash
  goes to the active part. An inactive part stands still: its update's FUN_00296be8 sees `+0x8c` = 0, so its counter, ring,
  matrix pointer `+0x104` and vertices keep their last values until the glint comes back [C code + capture glare_select2]. A set's part (FUN_002987a8)
  takes ec = min(`+0x158`, length), the set's `+0xf4`, the length rate from r = clamp((|s - length / 2| - 0.1 length) / (0.4 length))
  (FUN_00298738), and the fade from the set's mode, or 1 near the middle, falling as (1 - (d - 0.7) / 0.3)^2 for d = |s - length / 2| /
  (length / 2) > 0.7 (FUN_002986e8). The set draws nothing.
* **The flash** (task 0x4b52d0, FUN_00298820 / update FUN_00298a80): one sprite at the glint, colour (1, 1, 1, 1), size 0.2 x 0.2
  (`+0x38` 0.15 its depth bias, `+0x3c` = the part's `+0xec`, its angle in turns: the draw turns the corners by its sine and
  cosine, `FUN_00100ae0` [C code, 2026-11-27; earlier H]), life 60: each frame the size shrinks by 0.2 / fps and the alpha is
  life x 0.3 / fps; at 0 (or at a zero position) it dies and clears the part's `+0xe0`. A new flash runs in its own frame
  already: 59 left, size 0.19667 and alpha 0.3 at that frame's end [C capture glare_select3, 2026-12-22; corrected: the port ran it
  first on the next frame].
* **Drawing**: the strips are draw type 9 (task `+0xc`, FUN_00113388: triangle lists, each block's quads as triangle strips, Gouraud,
  textured), the flash type 5 (FUN_00110d30, one sprite), both ALPHA 0x48 (Cs x As + Cd, additive) with the texture set of a2/0006
  (0x42ef80, `formats/root-a2.md`): descriptor 1 (the soft oval) for the strips, descriptor 0 (the star) for the flash. Both set
  the draw record's `+0x1f` (task `+0x6f` = 8), which takes the path that computes the depth from w less a bias, toward the eye:
  the strips' draw record `+0x28` = 0.05 (task `+0x78`, `FUN_00295a10`; `FUN_00113388`: `vsubz` of it from w), the flash's
  sprite element `+0x38` = 0.15 (`FUN_00110d30`); the flash's is held in 0.08 .. 10000 by B03 0x4bcd30 / 0x4bcd60 = (0, 0,
  0.08, 10000) (its `vmax` / `vmini` before the divide), the strips' is not: `FUN_00113388` loads the same block into vf18, but
  its loop's `vmax.z vf19, vf19, vf18` (0x11383c) acts on the previous vertex's depth after its `vftoi4` / store, and vf19.z is
  rewritten (0x11388c `vmulz.z`) before any read; its 10000 goes to f19, which nothing reads, and its 0.08 (f18) rejects a
  vertex whose w is below it: the loop sets the ADC bit on that vertex and on the next two (`s3` = 2 at 0x1138dc, counted down
  at 0x1138bc), so **no strip triangle that holds it is drawn**; a vertex the VU clip test flags (0x1138a4, the GS guard band)
  takes the same path, and a source vertex whose word `+0xc` is set gets the bit alone (a strip restart) [C disassembly B03
  0x113844 .. 0x1138e8, 2026-11-27; corrected: earlier "the strip triangle it closes", one triangle; earlier L: "the strips'
  clamp sits in a software-pipelined loop"]; x / y keep the plain projection.  Without the bias the strips, on the blade's centre line, would be hidden by the blade [C code, 2026-11-27;
  corrected: earlier "a depth bias of 0.08", which is the floor].
* **Who turns it on**: GlareMan copies WPNMDL `+0x23` into the parts each frame; WPNMDL `+0x69` = 0 forces them off and its return to 1
  on again (FUN_00295748's state `+0xa4`): dead, since the only store of 0 to `+0x69` (B03 0x1e0228) sits where the weapon loader
  kills the old WPNMDL and with it its GlareMan (0x1e0234 .. 0x1e024c), so no running GlareMan reads it [C disassembly + PCSX2x6
  probe, 2026-11-27: `+0x69` read 1 on every poll; corrected: earlier "not ported"]; while DAT_00398f69 and DAT_00419728 = 2 every part fades out (mode 2), 120 frames after
  that in (mode 1): dead in B03, where the only stores to DAT_00398f69 are `sc3_frame`'s zeroes (B03 0x12e64c / 0x12e820) and the
  image holds 0 [C disassembly + data, 2026-11-27; the attract probe read 0]. The weapon model's own update FUN_001e1878 (a WPNMDL other than the fighter's `+0x22d0`) switches every part of
  the fighter's GlareMan (`+0x3d68`) each frame: all on (FUN_002954c0) while its show word is set, else all off (FUN_00295528) [C
  disassembly B03 0x1e1a18 .. 0x1e1a4c]. It runs after the glare's tasks: between frames a set's inactive parts read `+0x8c` = 1,
  and the set turns them off again before they run [C capture glare_select2: 1820 reads].  The show word [C disassembly B03
  0x1e18d0 .. 0x1e1a4c, 2026-11-27]: the task runs the switch only while `sc3_fighter_ready(f, 1)` holds (else it clears its draw
  byte `+0x19` and leaves the parts as they are); it is `+0x2338` != 0 and `+0x5354` = 5, then 0 for the fighter id 0x25 (Olcadan)
  while the memory profile DAT_00419702 [B03] is 2 (the battle load; not in the select scene 0xb), and 0 while the profile is 1
  (the bout runs) and battle rule 0x1a or 0xc is on for the fighter's side (`06` 8, the rule table: console-only rules).
  `+0x5354` is the weapon file's state: the weapon loader FUN_001dffb0 [A10; B03 0x1dffa8] creates GlareMan (when the WEAP
  package has a chunk 2, at once all off) and sets `+0x5354` = 5 in the same call (B03 0x1e011c / 0x1e01e8), but not for the ids
  of FUN_001e7320 (Olcadan 0x25, 0x2b, 0x2c, 0x2e); the fighter's per-frame load step FUN_001e0598 [A10; B03 0x1e0590] kills
  GlareMan (its bytes `+0x25` = 1, `+0xe` = 4) and clears `+0x3d68` where it writes `+0x5354` anew (B03 0x1e0fc4 .. 0x1e1010,
  0x1e1480 .. 0x1e14d4); so the test only keeps those ids' glare off.  The task's draw byte is the show word and `+0x239b` = 0, and its `+0x23` (which GlareMan copies to
  the parts' view test FUN_00295f20 [B03]: `+0x8c`, `+0x23` and the fighter's `+0x2338` all non-zero) is 0xf in the scenes 8 / 9
  and 1 in the select 0xb.
  The other word, `+0x233c`, is the model task's (FUN_001e1878 [B03], 550 .. 601, every frame): 1 in the scenes 8 / 9 while the profile is 0, 1 or
  at least 5, else 0, whatever hid the fighter; the body's draw byte also needs `+0x239b` = 0.  So a fighter the showcase hides
  (`05-rendering-audio-ui.md` 3.2) has it 0 only between the camera's task and its model's [C code; C capture, 2026-12-23; port: `RoundFlow.model_word`].
  FUN_001e1c20(f, on, a, b) writes `+0x2334` / `+0x2338` / `+0x233c` in every scene (`+0x2338` 0 for the ids of FUN_001e7320 in
  the select scene) and, when the fighter has a GlareMan (`+0x3d68`), switches the glare at once: on with `+0x2338` while the
  profile is not 2 / 3, else off (B03 0x1e1c88 .. 0x1e1cc0); its callers (the round's phases in the battle task, priority 10; the
  fighters' tasks, 100 / 200; the K.O. replay; the select's previews in the select task) all run before GlareMan (500) in the task
  list, so that frame's glare step sees it, and WPNMDL (550 / 551) decides again after the step [C disassembly + PCSX2x6 task
  lists, 2026-11-27] [C disassembly B03 0x1e1c20 .. 0x1e1cc0; corrected 2026-11-27: earlier "sets the fighter's
  `+0x2338` only while the scene word is not 2 / 3 (the bouts), so the glare shows on the select's previews and screens outside
  the fight [L]"].  **So the glare runs in the bouts too** [C code + PCSX2x6 probe, 2026-11-27: an attract bout's GlareMan parts
  (two weapons: three SET_PARTs and a SET, a STRIP) read `+0x8c` = 1 from the battle load's end through the phases 1 and 2,
  flashes included].
* **In the remake** `engine/weapon_glare.gd` (`WeaponGlare`, from `extras.sc3_glare`, which `WeaponAttach.merged_extras` copies from
  the weapon's `glare`) ports the parse, the spline, the three part types, the strip build, carry, alpha and untwist, the flash and the
  draw (one additive mesh for the strips, one for the flashes, the depth bias in the vertex shader), with the EE's single-precision
  constants; `tests/test_weapon_glare.gd`. The character select runs it on each preview (`SelectView3D._glare_frame`: on while
  the fighter's `+0x2338` is set and its model shows, the eye = the select camera's, the shadow direction = the stage lights' channel 0),
  and since 2026-11-27 the bout viewer on both fighters (`BoutViewer._glare_frame`, one step a game tick after the camera, the
  switch `WeaponGlare.switch_on`: `+0x2338`, Olcadan off in the battle load, the rules 0x1a / 0xc; `--glare=off` leaves it out;
  `tests/test_weapon_glare.gd` `_switch`). The camera comes first in the game too [C PCSX2x6 task lists, 2026-11-27; corrected:
  earlier L]: in a bout FUN_0022aa40 (priority -10000) and FUN_0012ab60 (-9999, a blend of the frame before's
  state) head the list, before the battle task (10) whose children are
  the fighters (100 / 101, 200 / 201), 360, the camera task FUN_0012abc8 (400: it steps and blends the sub-cameras, `05` 3.2 "The frame's order"
  [corrected 2026-12-24: at -9999]), the effect manager (500), the two GlareMan tasks (500), WPNMDL (550 / 551) and the
  body models (600 / 601); so the glare reads the eye (FUN_00135d60: the sub-cameras' eyes x their weights) of the same frame.
  FUN_001e1c20's own switch (`WeaponGlare.immediate_on` / `immediate`) is ported since 2026-11-27: `Round.show` and the K.O.
  replay's draw flags leave the request in `MotionVM.glare_switch`, `BoutViewer._glare_collect` files it under its tick, and
  `_glare_frame` turns the parts before that tick's step; on the select `SelectPreview.called` (states 0 / 1 / 4, and the stage
  select's show) does the same (`test_weapon_glare.gd` `_immediate`, `test_viewer.gd`, `test_select_preview.gd`).
  With two points the spline's B is taken as 0 [L: the game reads past the array]; the flash sprite is drawn as a camera-facing quad
  of half size `+0x30` / `+0x34` turned by `+0x3c`: `FUN_00110d30` writes its vertices 0 .. 3 as the top left, top right, bottom
  left and bottom right corners at the angle 0 (centre -/+ (A + D), +/- (B - C) and +/- (A - D), -/+ (B + C) on the screen with
  A, D = cos / sin x the half width / height x the x scale, B, C = sin / cos x them x the y scale), each with the frame's UV record
  0 .. 3 ((0, 0), (1, 0), (0, 1), (1, 1) in the default table B03 0x391ec0; the element's `+0x4d` 1 / 2 / 3 mirrors them in u,
  v or both), so a positive angle turns the star counter-clockwise [C disassembly, B03 0x1110b0 .. 0x111158, 2026-11-27; earlier
  L: the corners' order]; the flash's element has its depth bias (`+0x1f` set), and that loop's x / y scales are the
  projection's alone, without the render context's aspect factors `+0x388` / `+0x38c` (1.1, 1.0267) of the unbiased loop
  (B03 0x111508 .. 0x111510 against 0x111104 / 0x111108), so the flash is a world quad of half / (1.1, 1.0267)
  (`GsDepth.CONTEXT_ASPECT`; 476's flash packet, `formats/motion-commands.md` 5) [C disassembly + packet, 2026-11-28;
  corrected: the half size alone]; the strips are drawn without the depth clamp and without the triangles that hold a vertex with w < 0.08 (`WeaponGlare.strips`, `W_REJECT`; the guard-band reject is left to the GPU's clipping) [port]; the preview's layer alpha (`+0x78`) is not applied to the glare [L].
  The strip prep FUN_00297b50 [B03] skips the brightness and the vertex build while FUN_001997d0(0x419754) (the pause controller's
  `+0x20`, DAT_00419774) is set: FUN_00199818 clears that word every frame and sets it only from its request word `+4` in the
  controller states 1 / 3 and from the sides' pause toggles (FUN_001999d0, a pad's bit 0x8000) in the states 2 / 3 / 7 / 9; the
  arcade's state word is only ever 0 or 4 (`05` 4.6), so the word stays 0 and the test is left out [C code, 2026-11-27; a PCSX2x6
  probe read 0 on every poll; corrected: earlier "not ported"].  A part whose bone is missing (weapon 498's code 1, where the
  game would read slot -1's matrix) is dropped: weapon 498 is Inferno's w = 2 (368 + 8 x 16 + 2), which no arcade path selects
  (Inferno is not on the grid and has no weapon-table record, so the computer gives him w = 0 and the select w = k & 1, `04`
  2.2.1), so only the remake's added weapon step reaches it [C data + code, 2026-11-27]; dead and left out: WPNMDL `+0x69` and
  the fade of DAT_00398f69 (above).  The weapon test `+0x5354` = 5 holds
  wherever the port has a glare: it is built from the loaded weapon file's extras, and Olcadan's block has no weapon file [C code,
  2026-11-27; corrected: earlier "L: `+0x5354` = 5 is not read"].
  **Checked against the game** (2026-11-27): `tools/glare_capture.py` records the glare tasks (STRIP / FOLLOW / SET / SET_PART, the
  flashes, GlareMan with its WPNMDL), their vertex buffers and bone matrices and the fighters' words on the character select
  (`--goto` walks the cursor); `SC3_GLARE_CAPTURE` runs `tests/test_weapon_glare.gd` on every pair of clean polls one frame apart:
  the port's parts loaded from the first poll, stepped once on the second poll's matrices, eye and shadow direction, compared word
  by word (counter, ring, recompute, cooldown, fade mode, flash, `+0x8c`, `+0x6e`, flip, the set's active part, glint, target,
  brightness, factors, fade, local arc, length rate), tip, vertex positions and alphas within 2e-5 / 1e-4: glare_select1 (380 pairs:
  Zasalamel's type 1, Yun-seong's type 0 and three of Nightmare's set) and glare_select2 (506 pairs: Nightmare's type 3, Voldo's) all
  equal. The previews draw the CHAR file's costume weapon (568 / 536 / 480 for the captured costumes), not the weapon word `+0x235a`,
  which read 7 after an attract bout; the test builds the glare from `Roster.costume_of`. glare_select3 (2026-12-22, two previews at
  once, one of them turning; 6472 pairs: fighter 5's two sets, the types 0, 1 and 3 again, 114 pairs of flashes with their life,
  alpha, size, turn and place, one in the frame that made it) equal too, after the polls taken inside a frame's update and 66 vertex blocks are left out: while the
  select loads the next preview the heap closes its gaps, the blocks' `+0x94` step down and the move writes the old contents over
  what the parts wrote in that frame.

## 6. Textures [C]

`[w9, w13)` is the standard `03 04 04 00` GS pack (`gs-texture-pack.md`, `a3-scene-package.md` section 7, decoded by `a2_gstx.parse` + `GSMem`).
CHAR 0008: 3 DMA programs, 43 descriptors, 82 uploads, 42 textures (PSMT8 and PSMT4 with CLUT, 16..192 px wide: skin, hair, armour, cloth, eyes).
**The material entry's `tex` pointer is the blob offset of the descriptor: `descriptor position = tex - w9`** (all 42 pointers in 0008 hit a descriptor).
`Model.textures()` returns `[dict(pos, idx, w, h, psm, rgba)]`; `cmd_model` writes `textures/tex_<pos>.png` and an OBJ/MTL that uses the
same names (UVs in image units, `draw_uv_scale`). Archive totals: 555 packs, 12,350 textures, 12,350 decoded. The three colour variants of a costume differ only in the CLUT/texture data of this pack.

**Groups and segments share VRAM; a descriptor names its own group and segment** [C]. The pack has 2 or 3 A records (upload groups,
`gs-texture-pack.md` 2.1); a group can have several *segments* (segment 0 = the A record, segment s >= 1 = node s-1 of the list at A word 1, same
5-word layout; only WEAP a5/0498 and 0506 use them among the CHAR/WEAP packs: three and six 512x256 PSMCT32 blade / grip textures, one per segment).
Every program uploads from block `base_dbp` (0x2c40 = 11328 for groups 0 and 1) upwards, so later groups and segments overwrite earlier ones. In
0008: group 0 = 38 textures (idx 0..37, blocks 11328..13178), group 1 = the 2 hair textures `0x3410` (idx 0, blocks 11328..11360) and `0x3710`
(idx 1, 11364..11556), group 2 = `0x3380` (idx 0, block 15360). Descriptor header bytes: `+0x09` = group (A-record index), `+0x0a` = texture index
inside the group, high nibble of `+0x0b` = segment of the group.

Evidence: (1) the engine's VRAM relocation `0x1194f8 (pack, group, segment, new_base, old_base)` (A10 = B03) rewrites `TBP0`/`CBP` of exactly the
descriptors with `byte +0x09 == group` and `byte +0x0b >> 4 == segment`, and stores the new base in the group's A record (`+0x0a`); `0x119410`
returns the master list of (group, segment) (segment 0 = A word 0, segment s = node s-1 word 0); (2) per player the CHAR model is relocated by
`0x14a8e8`: groups 0 and 1 both to 0x2c40 (P1) or 0x3800 (P2), group 2 to 0x3d00 - 0x100 * player, so groups 0 and 1 overlap at run time too;
the stage mode `0x14a7e0` double-buffers the segments of group 0 (0x2c40 / 0x3800 alternating), so they are streamed; (3) the draw-time idiom
"upload one group, then bind its descriptor" is in the code: `0x117848 (dma, pack, first_group, count)` emits one DMA `call` per group
(`0x117aa8` the same for a bit mask of groups) and `0x117708 (dma, pack, desc)` the `ref` + `DIRECTHL` of the descriptor, used back to back in
`0x1123a0`; (4) data: the A record's `count` equals the number of distinct `idx` of that group in 2,003 of 2,010 A records of the CHAR/WEAP packs
(the rest only miss unreferenced indices), and the texture and CLUT of **all 6,896** descriptors start exactly at an upload of their own
(group, segment) (all 5,946 stage descriptors too, `stage-geometry.md` 5). The call site that uploads the groups inside the fighter draw (the
VU1 model renderer) was not located [L]; the decode rule does not depend on it.

`Model.textures()`, `a3_parse.decode_model_textures` and `a4_parse.decode_textures` decode each descriptor against `a2_gstx.slot_vram`: segment 0
of every group in order, then the descriptor's own (group, segment) and frame 0 of its flip-book tracks. Before this, all groups were replayed
into one memory (segments >= 1 not at all) and the textures under a later group came out as colour noise - in 0008 the torso skin `0x3090`, the
skin/obi strip `0x3110` (the rainbow patch at the waist), the belt `0x2f10`, the red cord `0x2f90`, `0x2e90` and `0x3010`; 0498 segment 1 was
black and segment 2 showed segment 0's image. The fix changed 636 + 7 descriptors in 184 distinct a5 packs (`make assets`: 663 + 7 images in
186 + 2 glb files, 162 fighters + 26 weapons; geometry, skins and animation unchanged) and 6 in 2 a3 model packs. Before / after:
`docs/samples/remake/viewer_0008_texture_slots.png`; the other `viewer_0008_*` / `viewer_0000_*` / `viewer_0102_*` samples were re-rendered
with the fixed textures (2026-10-17).

## 7. Sibling tables of the model (CHAR chunk 1, WEAP chunks 1 / 2)

### 7.1 Collision shape tables: CHAR chunk 1, WEAP chunk 1, the executable's body table [C layout and use]

The engine's memory map (`FUN_001a4ec8`, strings `HITBONE`, `MODEL`, `MOTION`) loads one `HITBONE` buffer per player. Three
tables share one record format, and FUN_001b8600 (A10) builds shape objects from any of them into a list of the fighter's
collision owner (fighter `+0x3df0`). Its three calls (2026-10-30, `jal` scan of the A10 image, argument registers read at each
call; the last two lie in code the Ghidra export did not split into functions) [C code]:

| call (A10) | records | list (owner +) | count | built set |
|---|---|---|---|---|
| 0x1e0360 in FUN_001dffb0 (the weapon package loader: chunk 0 to the model loader FUN_001173e0) | **WEAP chunk 1** of the fighter's weapon | `+0x210` | `+0x20c` | the hit detection's set (`06-combat-logic.md` 8.0.5) |
| 0x1e0e04, 0x1e1368 | the static table at **0x4c47e0 in the executable** (17 spheres, 544 bytes) | `+0x200` | `+0x208` | the body push's set (`06` 8.0), the same for every fighter |

The capture `motion_world2.json` holds both lists for 16 bouts [C]: `+0x200` is the executable's table every time, and each of
the seven `+0x210` sets equals the WEAP chunk 1 of the fighter's weapon (Mina 0376, Taki 0384, Kilik 0448, Cervantes 0504,
Yun-seong 0536, Tira 0560, Zasalamel 0568; centres, radii, slots and layers of every shape). CHAR chunk 1 equals the executable's table in 42 of the 380 CHAR
packages (Mitsurugi's 0008 among them); no call of FUN_001b8600 reads CHAR chunk 1, so it looks unused [L].

Records until a negative kind:

```
kind 0 sphere   (0x20 bytes, FUN_001b98e8, vtable 0x4b2d18): u16 kind, u16 id, u32 0, f32 x, y, z (centre in the slot's frame),
                f32 radius, f32 weight, u32 slot
kind 1 two points (0x28, FUN_001b9ab8, vtable 0x4b2ce0): u16 kind, u16 id, u32 0, f32 A[3], u32 slot A, f32 B[3], u32 slot B
kind 2 triangle (0x30, FUN_001b9dc0, vtable 0x4b2ca8): u16 kind, u16 id, u32 0, f32 P[3] x 3, u32 slot
```
The id gives the shape's mask bit (`1 << id`) and, in its low byte, its layer (FUN_001b93f0 / FUN_001b9448 switch shapes by layer).
**The slot is a matrix-array slot** (fighter `+0xb94`, slot = engine bone + 2). The executable's body table (= Mitsurugi's CHAR
chunk 1, 0008) has 17 spheres - head (`atama`, r 0.135), chest (`mune2`, 0.183), hips (`koshi`, 0.18), hands, feet, upper arms,
forearms, thighs, two per shin (`docs/samples/a5/a5_0008_hitbones.csv`; an earlier reading took the slot for the bone index and
named every sphere two bones off). Over the DVD: CHAR chunk 1 has records in 322 of 380 packages (5,486 spheres, 17 or 18 per
table, 83 distinct tables, layers 0 .. 15); WEAP chunk 1 in all 237 N = 6 files (4,869 spheres and 2,694 two-point shapes, up to
43 shapes, 29 distinct tables, radii up to 6.0; besides the body layers 0 .. 15 the weapon's layers 16 .. 28, 41, 42, 45 .. 47 and
52). The shape update (vtable +0x14) moves a sphere's centre to `centre x M[slot]` (FUN_001b9980, last centre kept at +0x40); the body
push of the world step (FUN_001b8950, `06-combat-logic.md` 8) takes the deepest sphere-sphere overlap `(r1 + r2 - |c1 - c2|) x
min(w1, w2)` (FUN_001b9a38 / FUN_001b7b98). The fighter glb carries its weapon's chunk 1 as `extras.sc3_hit_shapes` (the
records through the terminator, base64); `remake/engine/hit_shapes.gd` ports FUN_001b8600 with the three constructors and the
executable's table, and builds every list of `motion_world2.json` byte for byte (64 lists; `test_motion_vm.gd`). Until
2026-10-30 the fighter glb carried CHAR chunk 1 (`extras.sc3_hitbones`) and the remake's body push took its spheres from it:
the game's set only for the 42 packages equal to the executable's table, none for the 58 without records.

### 7.2 WEAP chunk 2 [L]

`00 00 03 fd | f32 1.31 ...` header (flags, scale 1.2 / 1.31 / 1.4), then a block `00 00 00 0b` (count 11) followed by 16-byte records `(x_along_blade, 0, y, radius 0.0597)`:
**weapon hit-capsule sample points along the blade** [H]. WEAP chunk 1 is the weapon's hit shape table (7.1), not zeros.

## 8. Reproduction

```
python3 -I tools/a5_parse.py model <a5>/0008.bin out/                      # bones.csv, textures/*.png, model.obj/.mtl (bind pose)
python3 -I tools/a5_parse.py model <a5>/0008.bin out/ <motion-pack-chunk>:6:0   # posed with clip 6 frame 0 of a KH11 chunk-1 file
python3 -I tools/a5_parse.py summary <a5>                                   # statistics quoted above
```

## 9. Open questions

1. Meaning of `w2` low half and `w11/w12/w16/w17`; the `0x3290` shading blocks are **closed** (4: the lighting tables).
2. ~~How the engine attaches the rigid packets~~ **closed** (3.2, `node_record`); the `0x0089080b` pass is the env map of 2.2 (its own chain, ALPHA mostly 0x58: "The env pass's blend").
3. ~~Initial values of un-animated bones~~ **closed** (5.1: rest Euler angles at +0x20, +0x00 for kinds 2/3); ~~run-time rules of the helper bones~~
   **closed** (5.3, kinds 4/5/7/8/9); spring physics **closed** (5.6: decoded, ported, verified against the emulator); stage wind **closed**
   (5.6: every emitter decoded and ported, the root and its emitters verified against an emulator capture); the weapon mechanics kinds 15..20 **closed** (5.8: decoded and ported).
4. The meaning of the 9-influence vertices (probably cloth/skirt vertices tied to several swing bones).
5. ~~Weapon attachment~~ **closed** (5.5: per-clip parent + local transform of the extra bones 21..29); the second motion layer for parent
   bytes -2/-3 is the weapon layer (`animation.md` 2.4, exported; the hand IK of slots 23/24 is ported, `animation.md` 4).
