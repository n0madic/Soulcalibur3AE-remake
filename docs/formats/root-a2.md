# `root.olk` sub-archive #2 ("a2") - UI / texture / audio / system-data archive

Analysis by olk-a2. Container: `olnk` (see [olnk.md](olnk.md)); 222 non-empty slots, 56 907 144 bytes. Slot numbers
below are the olnk directory indices (`NNNN.bin` in the extraction directory); no file names exist in the archive.

Related documents: [gs-texture-pack.md](gs-texture-pack.md) (the `03 04 04 00` family, fully decoded),
[mmp.md](mmp.md) (SPU2 sound banks), [chunk-container.md](chunk-container.md) (generic chunk container),
[a3-scene-package.md](a3-scene-package.md) (model blob header, lighting parameter tables), [adx.md](adx.md).
Tool: `tools/a2_parse.py` (+ `a2_gstx.py`, `gsmem.py`).

Legend: **[C]** confirmed, **[L]** likely, **[H]** hypothesis.

## 1. Summary - what sub-archive 2 is

**Not models or motion.** a2 is the game's **2D / UI / audio resource archive**: 63 % of its bytes are GS-ready
texture packs (full-screen artwork, UI sprites, fonts, portraits, effect textures), 22 % are SPU2 sound banks, the
remainder are chunk containers holding UI packs, a few small 3D scenes, localisation text, and system tables.
The "probably model/motion" guess in the brief is wrong for 4 of the 5 big families: `03 04 04 00` = texture packs,
`mmp` = audio. The only 3D content in a2 are 11 small model blobs (the character select's 3D backgrounds and the weapon-forge/book
scene) inside the `09 0e 1c 0b` chunks of slots 0021 and 0038-0043. [C]

| family | files | bytes | what it is | decoded? |
|---|---|---|---|---|
| `03 04 04 00` / `02 04 04 00` (gstx) | 129 | 35.9 MB | GS texture packs (pre-baked DMA chain of GS uploads + TEX0 descriptors) | **fully**: 316 textures -> PNG |
| `mmp\0` | 64 | 12.3 MB | SPU2 sound banks (SFX + character voices), VAG/ADPCM | container + table + samples [C], some parameter words [H] |
| chunk container (first u32 = N small, N+1 offsets) | 19 | 8.7 MB | bundles: language text tables, font atlases, UI packs, model blobs, SE table, ADX clip | container [C]; leaf formats partly |
| `PS2D` | 2 | 1.9 KB | PS2 memory-card `icon.sys` (save-data title/lighting) | **fully** |
| ASCII word lists | 4 | 10 KB | name-entry filter lists (profanity / slurs, romanised JP) | trivially |
| credits script | 1 | 5.7 KB | staff-roll text + layout commands | strings [C], commands [C code + capture] |
| `0c 02 00 00` table | 1 | 5.7 KB | lighting / shader parameter table (a3 doc section 9) | structure [L] |
| quad list | 1 | 26.8 KB | u16 vertex/quad list (sprites?) | unresolved |
| `10 27 00 00` table | 1 | 1.6 KB | 40 records of 40 bytes | unresolved |

Classification covers 222/222 files; 55.3 MB of 56.9 MB (97.1 %) are accounted for by a recognised structure
(`a2_parse.py stats`). "Accounted" here means header/table/payload recognised, not that the payload semantics are
understood (e.g. model-blob vertex streams are *not* decoded).

## 2. Slot map

(`gstx` = `03 04 04 00` pack; sizes are file sizes; "T8 640x448" = full-screen picture.)

| slots | count | family | content |
|---|---|---|---|
| 0000 | 1 | gstx | 48 effect/particle textures (T4/T8, 32x32..512x256): fire, rings, shards, sparks, smoke - `docs/samples/a2/a2-0000-vfx-textures.png` [C]; the EFFECT pool's texture set of the battle (DAT_0041b0cc [L: the loader is not traced]): sprite id = descriptor + 1, the weapon trails draw ids 14..24 (14..16 with one of 14 CLUTs) (TEX0.CBP + palette) [C] (`motion-commands.md` 5; exported as `effects/fx_0000.glb`) |
| 0001 | 1 | mmp | **global SFX bank**, 4 banks, 217 samples [C]; the `SE_*` CSV in 0005 chunk 14 indexes it [L] |
| 0003 | 1 | table | `0c 02 00 00` 5760-byte lighting/shader parameter table (same record type as a3 chunks 21+, and as chunk 2 of 0038-0043) |
| 0005 | 1 | chunks (16) | system bundle: the battle HUD pack (19 textures, `05` 4.4), `WP10` table, ADX jingle, 256-byte curve table, SE-name CSV, small tables - see 4.2 |
| 0006 | 1 | gstx | 15 sprites (PSMT8H, no palette sprites): the texture set 0x42ef80 (FUN_001fd730, descriptors from 0); the weapon glare draws descriptor 0 (the star) for its flash and 1 (a soft oval) for its strips (`model.md` 5.10); the others are arena frame pieces, emblems, a crowd strip [C] |
| 0009-0015 | 7 | chunks (8) | **localisation text**, one file per language (id 1,4,6,3,5,7,0 = EN, FR, IT, DE, ES, KR, JP), 8 string tables each [C] - see 4.1 |
| 0017, 0018 | 2 | chunks (2) | **font atlas** 1024x512 PSMT4 (3 palettes: two 2-bit pages in the index's high / low bits) + glyph info; 0017 = Latin+kana+kanji (JP; in every language the second text engine's font, `../05-rendering-audio-ui.md` 4.3), 0018 = Latin+Hangul (KR) [C] |
| 0021 | 1 | chunks (8) | forge / "book" scene: 2 packs (UI sprites, 640x448 open-book picture), 5 model blobs (helmet, swords, hammer+anvil, gear - the weapon forge / shop?), 384-byte table [L] |
| 0022 | 1 | gstx | 10 textures: three rank badges (Legend / Standard / Trainee, lit and dark), mirror ring, side bars (128x448) [C] |
| 0023 | 1 | gstx | 74 textures: "?" / "!" tiles, P1/P2 frames, slot labels (P1, J1, S1, G1, CPU), 52x40..64x64 [C] (0037 chunk 0 is a later revision of the same pack: stamp 2006-03-03 vs 2006-02-06, 1256 bytes differ; its label sheet, texture 13, has LGD / LC / LG where 0023 has J1 / S1 / G1 [C data]) |
| 0024, 0028 | 2 | PS2D | `icon.sys` files: title "SOULCALIBUR3" (full-width ASCII) and the Japanese title; icon file name `normal.ico` x3 [C] |
| 0025 | 1 | quad list | 26 802 bytes, header `u32 0x10000, u32 4, u32 0x0f, f32 1.0` then 0x30-byte records with `ffffffff` colour words and symmetric s16 pairs (0x1b / 0xe5 around 0x100) [H: sprite/cube quad list] |
| 0030 | 1 | gstx | 6 textures: 640x448 stone wall background, 640x96 bar, sprites [C] |
| 0031 | 1 | gstx | 10 textures: character-select preview (208x144, 288x184), panels [C] |
| 0033, 0034 | 2 | gstx (stripped) | 304-byte render-target templates 256x192 / 128x96 PSMCT32 at TBP0 0x3d00; pixel data not present [C] |
| 0037 | 1 | chunks (7) | **character-select bundle** [C code + data, 2026-11-21; `../04-content-tables.md` 2.2.2 "The select's resources"]: chunk 0 `CHRFACE` (74 textures: "?" / blank tiles, P1 / P2 cursor frames, side labels, the fighters' 58x46 faces), 1 `STGTHUM` (35: a "?" tile, a blank one and 33 stage thumbnails), 2 `2D` (5: marble wall, frame, emblem, blade ornament, map), 3 `CHRPOS` (the 1792-byte table below), 4 `MOYA` (one 512x512 sheet of 8x8 smoke frames), 5 `MOTION` (nested: the common `KH11` + a 286 KB pack of 223 clips, the fighters' motion bank 2 while the select runs), 6 `WEPSELTEX` (32: 27 skill icons 64x64 and gauge pieces; no select code reads it [L]) [corrected: earlier "12 stage thumbnails, skill/item icons 48x48"] |
| 0038-0043 | 6 | chunks (11) | **the character select's 3D backgrounds** [C code for the load, 2026-11-21; corrected: earlier "stage environment objects"]: the battle load takes slot `0x26 + FUN_0026a650()` by the game mode, 0038 for Standard / versus, 0039 Legend, 0040 training (0041-0043 belong to modes the arcade never stores, `../04-content-tables.md` 2.2.2); chunk 0 `STGMDL` model blob (sky dome textures: sunset, blue sky, orange sky, lens flare, clouds), chunk 1 a `STAGE HIT` collision table (132 352 bytes, **byte-identical in all six files** and to the chunk 1 of the sky-only arenas a4/0750 and 0764, `stage-geometry.md` 6 [C]), chunk 2 `STGLGT` = 5760-byte lighting parameter table; chunks 3-10 empty [L]; drawn as an arena model at the origin: the scene task loads `STGMDL` with the arenas' model loader into a `STG_MDL` task (class 0xe) and `STGLGT` with the `STAGE LIGHT` loader [C code, 2026-11-21, `../04-content-tables.md` 2.2.2 "The 3D background"]; nothing reads chunk 1, the collision loader runs only on the a4 stage's `STAGE HIT` [C code, 2026-11-22; corrected: earlier "float table", "its reader is not known"] |
| 0046 | 1 | gstx | ADX logo (640x448, T4) [C] |
| 0047 | 1 | gstx v2 | language-selection screen (5 flags + names), v2 pack format dated 2003 [C] |
| 0048 | 1 | gstx | "namco" logo [C] |
| 0050-0072 | 23 | gstx | full-screen artwork (title/menu/attract: Soul Edge, character collages, "SOULCALIBUR III" logos, trophy, "VS" screens) [C] |
| 0088-0094 | 7 | gstx | "CONTROLS" screens, one per language (0090 FR, 0091 IT, 0092 DE, 0093 ES; 0088/0089/0094 identical English) [C] |
| 0096-0102 | 7 | gstx | Project Soul logo (identical x7) [C] |
| 0104-0110 | 7 | gstx | dark attract artwork (identical x7) [C] |
| 0111-0114 | 4 | gstx | full-screen art (character, tournament info, roster silhouettes) [C] |
| 0118 | 1 | chunks (1) | **character portraits**: one pack, 65 textures 128x64 (about 60 faces + logo + glow) `a2-0118-face-portraits.png` [C] |
| 0165-0169 | 5 | gstx | attack-height labels "HIGH MID LOW S-MID S-LOW !" in EN, FR, IT, DE, ES (6 x 128x64 each) [C] |
| 0172-0175 | 4 | mmp | small system sound banks (0172/0175 are bank headers with external data) [C] |
| 0187-0199 | 13 | mmp | one 2-entry bank each, 18-55 KB [C layout] |
| 0203-0259 (not all) | 46 | mmp | per-character voice banks (5 entries: 2 linked pairs + dummy), 2003 and 2005 builds [C layout, L role] |
| 0267-0270 | 4 | text | name-entry word filters: 0267 (36 B, short list: `69`, `666`, ...), 0268 (7.3 KB English profanity + some JP), 0269 (354 B, "X2X"/"X4X" patterns), 0270 (2.5 KB romanised JP slurs) [C] |
| 0303 | 1 | credits | staff roll script [C]: records of u16 kind, u16 size and a payload, decoded (`../03-engine-and-game-flow.md` 2.4.1 "The staff roll") |
| 0304 | 1 | gstx | startup logos: namco, THX, Shirogumi, digital egg, Dolby (Pro Logic II, Digital Surround EX), Project Soul triangle, mascot [C] |
| 0305-0316 | 12 | gstx | 640x448 chapter/orb select backgrounds (character portrait in an orb + scene) [C]; the staff roll's twelve slides, read in this order (`StaffRoll.first_slot`) [C capture] |
| 0317-0328 | 12 | gstx | 640x448 sword-pedestal screens with two scene thumbnails [C] |
| 0329-0340 | 12 | gstx | 640x448 sepia chapter backgrounds [C] |
| 0347 | 1 | gstx | 256x256 diamond tile [C] |
| 0348-0374 | 27 | gstx | 640x448 sepia parchment with a character illustration: one per roster character [C] |
| 0534 | 1 | table | **MODE DATA**: 1600 B = 40 x 40-byte records by fighter id `{i32 length (frames), i32 stage (-1 home), i32 BGM (-2 the stage's track, -1 a fade-out), i32 has a demonstration, f32 x, f32 z, f32 facing (mode 10), f32 x 3 (mode 0x10)}`; record 0 (length 10000) is the fallback; the demonstration's records (`../03-engine-and-game-flow.md` 2.3), byte for byte the console's a2/0531, which its pool holds while the demonstrations run [C code + console capture, 2026-12-10; corrected: earlier "[H: scripted effect/camera parameters]" and `u32 id, u32 kind`]; no arcade code loads it [C code]; `tools/viewer_assets.py --mode-data` copies it for the remake |

Counts: 129 gstx + 64 mmp + 19 chunk containers + 2 PS2D + 4 text + 1 credits + 3 tables/quad lists = 222. Byte-identical
duplicates: 17 files are duplicates (205 unique md5): {0088,0089,0094}, {0096..0102}, {0104..0110}, {0225,0257},
{0226,0258}, {0227,0259}. The three "3 x 12" full-screen sets (0305-0340) and the 27 character parchments (0348-0374)
look like the per-chapter and per-character resources of the story mode ("Chronicles of the Sword" arcade edition); the
27 matches the base roster size [L].

## 3. Family `03 04 04 00` - texture packs

Full specification in [gs-texture-pack.md](gs-texture-pack.md). Key facts [C]:

* Pre-baked PS2 DMA program: master `call` list at 0x20 -> sub programs (`cnt` with GS A+D upload header, `ref` to pixel data).
* No compression. 4/8-bit textures are stored **already swizzled in GS memory order** and uploaded as PSMCT32.
  Decoding requires emulating GS memory (`tools/gsmem.py`) including the CSM1 CLUT index swizzle (bits 3/4 swapped).
* Trailer tables A/B/C/D: DMA groups, descriptor offsets, palette locator, build stamp (D).
* 129 top-level packs: 316 textures decoded (+2 stripped render-target templates), 11 packs nested in chunk
  containers: 243 more textures; 11 model blobs: +100 textures (`a2_parse.py tex`), **659 PNGs total**.

Pairing: there are no "model + texture" pairs; each pack is self-contained. The relationship between packs is by role
(language variants, per-character, per-chapter) and by slot adjacency, listed in section 2. The 128 files are not
"2 x 64"; they are 114 full-screen images + 14 packs of sprites/effects/fonts.

## 4. Chunk containers in a2

Generic format (see chunk-container.md): `u32 N`, `u32 off[N+1]`, chunks. In a2, 18 of 19 files use the 0x80-aligned
form; **0017 has its first chunk at 0x10** (non-aligned form) and ends exactly at the file end.

### 4.1 Language tables (slots 0009-0015) [C]

Each file = 8 chunks, each chunk one string table:

```
u32 language_id      1=English 3=German 4=French 5=Spanish 6=Italian 7=Korean 0=Japanese  (file order EN FR IT DE ES KR JP)
u32 count
u32 offset[count]    relative to the start of the string area (= chunk + 8 + 4*count); offset[0] == 0
bytes strings        NUL terminated, '\n' line breaks, '@A' style button glyph markup
```
Counts per table (identical in all 7 languages): 72, 97, 494, 252, 116, 685, 1112, 85 strings (2913 strings per language).
Western languages are Latin-1; Japanese and Korean use a **custom 2-byte code** (glyphs of the font atlases of
0017/0018, not Shift-JIS/EUC; `../04-content-tables.md` 4.2, the code -> cell rule `../05-rendering-audio-ui.md` 4.3) [corrected 2026-11-22: earlier "not decoded"]. Table 0 starts with the button-assignment prompt, table 3 with
"Options / System Settings" (menus), others = system/mode/dialog text [L]. `a2_parse.py lang` dumps all tables to text.

### 4.2 Slot 0005 - system bundle (16 chunks, 0x31680 bytes)

| chunk | size | type |
|---|---|---|
| 3 | 72 960 | gstx pack ライフバー ("life bar"): the **battle HUD**'s 19 textures: the bar frame with the round gems, the life fill strips, a burst, a smoke sheet, a glow, the trophy count's chess pieces (5 .. 11), three medals, four dots; loaded resident at boot (`05` 4.4) [C code + data, 2026-11-22; corrected: earlier "chess-piece rank icons, particles, glows"] |
| 4 | 2 560 | `WP10` + build stamp (2005-09-12) + 85 x u16 offsets at `+0xe` (by fighter id): the **weapon effect data** (chunk name 武器効果データ): per fighter 8 records, one per weapon index, each a u32 field mask + s16 x 0.001 per set bit, padded to 4; applied to the ability block by FUN_001e04a8 (`09` 4) [C code + data, 2026-11-22; corrected: earlier "sprite/window part table [H]"] |
| 11 | 108 160 | **CRI ADX** stereo clip, 24 kHz (header `80 00 00 20 03 12 04 02 00 00 5d c0`, "(c)CRI" at +0x1c) |
| 12 | 2 432 | inner container N=28 (small tables) [H] |
| 13 | 256 | monotonic byte curve `ff fb f6 f2 ee ...` (volume/attenuation lookup) [H] |
| 14 | 5 632 | ASCII CSV `bank,flag,index,NAME` x 270: sound-effect name table, e.g. `0,1,62,SE_DUMMY`, `3,0,0,SE_DASH`; first column in {0,1,3} (the 0001 mmp has 4 banks), third column up to 221 [L: maps SE_ names to mmp entries] |
| 15 | 10 240 | small records `01 00 07 1e 02 1e ...` [H] |
| 0-2, 5-10 | 0 | empty |

### 4.3 Model blobs (`09 0e 1c 0b`) [C header; C geometry]

Chunks of 0021 (5) and 0038-0043 (6). Header, footer and embedded texture pack are described in
[a3-scene-package.md](a3-scene-package.md) section 6-7; in a2 they have the same layout: `w0 = 0x0b1c0e09`, `w9` = start of the
embedded GS pack, `w13` = footer = build stamp + tool tag. The pack uses the
"model" descriptor flavour (NLOOP=5, context 1: `TEX1_1 TEX0_1 CLAMP_1 ALPHA_1 TEST_1`), which `a2_gstx.parse` now also accepts:
100 textures decode over the 11 blobs (many are small masks/lightmaps that look black). `tools/a2_parse.py tex`
writes them as `<slot>_cNN_model/texNNN.png`.

| slot / chunk | blob size | header w1 (version?) | textures | stamp | content |
|---|---|---|---|---|---|
| 0021 c2 | 425 856 | 0x04020000 | 9 | 2005-07-28 | frame with ornate door/ring, bright-spot lightmaps |
| 0021 c3 | 43 776 | 0x04010000 | 3 | | helmet |
| 0021 c4 | 51 328 | 0x04010000 | 6 | | sword (2 variants) |
| 0021 c5 | 57 344 | 0x04010000 | 4 | | hammer + anvil |
| 0021 c6 | 31 744 | 0x04010000 | 4 | 2005-07-05 | gear |
| 0038..0043 c0 | 0.29-0.67 MB | 0x00020000 | 21/13/16/11/7/6 | 2005-08-25 15:18-15:22 | the select's background scenes (`STGMDL`): sky domes (sunset 0038, blue sky 0042, orange 0043), flare/cloud/smoke effect textures |

The vertex streams of all 11 blobs are those of the a4 arena models (`stage-geometry.md` 2): `a4_parse.scan_packets`
reads them, the packets covering 76 .. 95 % of the draw-data area on the 0021 blobs (52 packets, 1,718 vertices) [C,
2026-12-13]. `tools/convert.py` exports 0038 .. 0040 as `select/select_bg_NNNN.glb`; the 0021 blobs are not exported.
The chunk 1 of 0038-0043 is a collision table (section 11, item 6).

### 4.4 Other chunk leaves

* `a5 53 63 46` (slots 0017/0018 chunk 1, 4.1 KB): the font's glyph info (`kanjiinfo.bin`): u16 width / height at +4, u32 count 0xa29 = 2601 at +8,
  u32 offsets of the metrics (+0xc: a byte per glyph, the blank columns left / right of the 21-column cell in its high / low nibble) and of a
  second table (+0x10) [C code + data, 2026-11-22: `FUN_00136aa8`, `FUN_0013a0d8`; `tools/kanji_font.py`; corrected: earlier [H]].
* `01 00 00 00` 384-byte chunk (0021 c7): small table, unresolved.  The nested container of 0037 c5 (`MOTION`): chunk 0 a `KH11`,
  byte for byte the common set's (a5/0000 chunk 0), whose scripts the previews run, and chunk 1 a pack of 223 clips, the motion bank 2
  that `sc3_fighter_spawn` gives every fighter while the character select runs (`../04-content-tables.md` 2.2.2) [C code + data,
  2026-11-22; `convert.py` exports it as `select/select_motions.glb`].
* 0037 c3 `CHRPOS` (1792 B) [C code + data, 2026-11-21; corrected: earlier H]: a chunk container of 85 records of 16 bytes (`u32 0x55`,
  offsets 0x160, 0x170, ...), one per fighter id 0 .. 84, each 8 s16: the id, x / y / z of the P1 preview, x / y / z of the P2 preview
  in hundredths, 0 (`FUN_00265dc0` adds them to the preview's standing point; 41 records are non-zero, values up to 57).

## 5. `PS2D` (slots 0024, 0028) [C]

Standard PS2 memory-card `icon.sys` (964 bytes): `'PS2D'`, `u16 0`, `u16 title_line_break` (0x18 / 0x12 bytes), `u32 0`,
`u32 background alpha (0x40)`, 4 background colour words, bg gradient (blue `(0,0,255)` top, light blue `(95,139,197)` bottom), 3 light direction vec4 at 0x50 (`(0.75,0.25,0.5)`, `(-0.75,0.25,0.5)`, `(0,0,-0.5)`), 3 light colour vec4 at 0x80 (0.7, 0.7, 0.6), ambient vec4 at 0xb0 (0.3), 68-byte Shift-JIS title at 0xc0, then three 64-byte icon file names (`normal.ico`, `normal.ico`, `normal.ico`).
0024 title = full-width "SOULCALIBUR3" (Latin), 0028 = Japanese katakana title. These are the save-icon definitions the
game writes when saving to a memory card (arcade card / PS2 memory-card emulation). Use `a2_parse.parse_icon_sys`.

## 6. Credits script (slot 0303) [strings C, commands H]

A list of records {u16 kind, u16 size (the next record at size & 0xfffe), the payload}; a kind 0 ends it.  Kinds 1 name, 2 heading, 3
sub-heading, 5 skip, 6 gap, 7 role, 0xa length, 0xd start, 0xe tail and 0x10 logo are in the shipped script (199 text lines: the title,
"NAMCO PRODUCTION STAFF", role headings, names, the "RYOBI LIMITED font" notice, the copyright line "1995 1998 2002 2003 2005 NAMCO LTD.");
the other kinds (4, 8, 9, 0xb, 0xc, 0xf) are decoded from the code only.  `FUN_001ffef8` lays it out and `FUN_00200338` runs it a frame at a time:
`../03-engine-and-game-flow.md` 2.4.1 "The staff roll", `remake/engine/staff_roll.gd` (`StaffRoll.parse`), `tools/sc3_gltf.staff_gltf`.

## 7. Name filter lists (0267-0270) [C]

Plain text, CR LF separated, NUL padded, upper-case: 0267 begins with the counts "69", "666" and a handful of strings; 0268 is
a long list of English profanity plus Japanese terms; 0269 contains patterns (`X2X`, `X4X`) used to catch
abbreviated phrases; 0270 holds romanised Japanese discriminatory terms. They are the arcade's player-name-entry
blocklists (a standard Namco "bad word" check); contents are intentionally not reproduced here.

## 8. Relationships between files

* **Language variants** appear in slot order: 0009-0015 (text, order EN FR IT DE ES KR JP), 0088-0094 (controls images),
  0096-0102 and 0104-0110 (identical images for all 7 languages), 0165-0169 (5 European languages: EN FR IT DE ES).
* **Duplicated content**: 0023 ~ 0037 chunk 0 (same UI textures, newer revision), chunk 1 of 0038-0043 (identical), 0225/0257, 0226/0258, 0227/0259 (voice banks), 0088/0089/0094,
  0096-0102, 0104-0110 byte identical.
* **Stage resources are not in a2**: 0038-0043 are the character select's background scenes (model + lighting table, loaded with
  the select bundle 0037 by the game mode [C code]); the arenas' geometry and collision are the a4 stages (`root-a4.md`).
* mmp 0001 (SFX) <-> 0005 chunk 14 (SE names) [L]; fonts 0017/0018 <-> language tables 0014/0015 (Korean/Japanese custom codes) [L].

## 9. Coverage and verification

`python3 -I tools/a2_parse.py stats <a2_dir>`:

```
gstx   129 files  35.87 MB  316 textures decoded, 0 unexplained non-zero bytes
mmp     64 files  12.32 MB  482 entries; 480 end with an ADPCM end flag; 2 entries point to external data
chunks  19 files   8.66 MB  11 gstx (243 textures) + 11 model blobs (100 textures) + ADX + tables
text 4, ps2d 2, credits 1, param table 1, quad list 1, table2710 1  (all classified)
structurally accounted: 55.28 MB / 56.91 MB = 97.1 %
```
"Unexplained non-zero bytes = 0" for every gstx file means that every non-zero byte of every pack is inside a
recognised region (header, DMA tag, GIF packet, descriptor, palette/image data, trailer).
All 659 exported PNGs were checked via contact sheets; text/portrait/logo pictures decode cleanly. Sample images:
`docs/samples/a2/` (6 files, <= 123 KB each).

## 10. Remake notes

* Textures: re-encode decoded RGBA directly; keep the GS alpha scale (0x80 = 1.0). CLUT-based originals compress
  well (8-bit palettes). Full-screen images are 640x448.
* Fonts: 1024x512 4-bit atlases (two 2-bit pages) + glyph info (`a5 53 63 46`); `tools/kanji_font.py` exports 0017 with the
  executable's code tables, `remake/engine/kanji_font.gd` draws it (`../05-rendering-audio-ui.md` 4.3).
* Audio: use `mmp_vag.py`; pitch word = SPU2 pitch (0x1000 = 48 kHz).
* Localisation: 7 languages x 2913 strings, ready to extract with `a2_parse.py lang`.

## 11. Open questions

1. ~~Geometry of the 11 model blobs and the chunk-1 float tables of 0038-0043~~ answered (4.3, item 6); open: an export of the 0021 blobs.
2. `quad list` (0025) semantics (0534 is MODE DATA, above); KH11 tables (WP10: 4.2); the second table of `a5 53 63 46` (+0x10).
3. gstx trailer table C and the meaning of the A `count` field; why 0000 has a duplicated B[0].
4. mmp per-entry parameter words (see mmp.md section 2.1) and the missing sample data of 0172/0175.
5. ~~Ja/Ko string encoding (custom 2-byte code) - mapping to atlas cells~~ answered 2026-11-22: `FUN_0013a0d8`'s group bases,
   `../05-rendering-audio-ui.md` 4.3 (the Korean atlas 0018's page and group layout is not checked).
6. ~~How the select draws its 0038-0043 background~~ answered 2026-11-21: as an arena model (`STG_MDL` task, class 0xe) at the origin
   under its own `STGLGT` lights, `../04-content-tables.md` 2.2.2 "The 3D background"; chunk 1 is a `STAGE HIT` collision table (that of
   a4/0750 and 0764) which no code reads (answered 2026-11-22).
