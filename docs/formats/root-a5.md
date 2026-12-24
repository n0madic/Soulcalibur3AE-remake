# Archive 5 of `root.olk`: fighters (models + hit tables + SFX/voice), weapons and move/motion data

**Key finding: sub-archive 5 is the complete per-fighter data set of the game**: for every fighter the 3D models (two costumes x three
colour variants, each with skeleton, skinned mesh, textures, hit spheres, SFX bank, voice package and the fighter's weapon), the weapon models
(rigid meshes with hit-capsule tables), and the **move scripts, hit/attack tables, camera sets and the animation (motion clip) pack** of each
fighter ("KH11" files). Not stages (a4), not event scenes (a3).

Status legend: **[C]** confirmed (script over the stated population / exact match with decompiled engine code), **[L]** likely, **[H]** hypothesis.
Companion docs: `model.md` (mesh, skeleton, textures), `animation.md` (motion-clip codec, fully decoded), `chunk-container.md` (container framing),
`a3-scene-package.md`, `stage-geometry.md` (same model-blob family), `mmp.md` (SPU2 banks), `lpb.md`. Data: `docs/data/a5_catalog.csv` (one row per file).
Tool: `tools/a5_parse.py` (`classify`, `catalog`, `model`, `clip`, `summary`). Samples: `docs/samples/a5/`.

## 1. Families [C]

All 617 files are chunk containers (`chunk-container.md`). Classification (`classify_file`): `N`, chunk-0 signature:

| family | olnk slots | files | N | chunk 0 | role |
|---|---|---:|---:|---|---|
| **CHAR** | 0008..0367 (322 present of 360) | 322 | 10 | model blob `09 0e 1c 0b` (0.9 - 1.5 MB) | one *costume / colour / voice-language* variant of one fighter |
| **WEAP** | 0368..0607 (233 present of 240) | 233 | 6 | model blob (27 KB - 2.8 MB) | one weapon (rigid mesh + hit capsule table + SFX bank) |
| **KH11** | 0000, 0001, 0608..0639, 0641..0659, 0662 | 54 | 10 | `KH11` header (55 KB .. 1.3 MB) | move scripts, hit tables, **motion pack**, camera sets (27 "main" + 27 "small" files incl. 0000 / 0001, not paired by slot: a main file has 0..3 small files after it, section 1) [corrected 2026-10-19, `README.md` register] |
| other | 0002, 0003 | 2 | 10 | empty | a bare motion pack in chunk 1 (177 KB, 515 KB): 0002 = the 164 hand clips of the fingers (`animation.md` 2.5) [corrected: not body motion parts]; 0003 = **IVY COMMON MOTION** (71 clips): bank 4 of every fighter's clip pack table (`sc3_fighter_spawn` B03 0x1d6258: `FUN_001e33c0(f, 4, chunk 1 of DAT_00429d88)`; the loader B03 0x1e2fa8 loads it as the common set's file + 3 under the label "IVY COMMON MOTION", B03 0x4c3a88), whose clips 0x4000 .. 0x4046 Ivy's own moves play (113 clip references of a5/0625, indices 0 .. 70; no other KH11 table names bank 4) [C: code; the pack at 0x9f0080 read live equals this chunk 1 byte for byte, 2026-11-28; corrected: "common motion" parts] |
| other | 0660, 0661 | 2 | 10 | `KH10` (older header, build 2004-07-16) | older KH data (same structure, not decoded further) |
| other | 0590, 0591, 0598, 0599 | 4 | 6 | model blob with magic `09 00 1c 08` (older version) | weapon packages in an older format (not decoded; no bone table check) |

Totals: 799,152,768 bytes in the files, **375,012,352 unique bytes (47 %)** by chunk hash (CHAR 250 MB unique of 647 MB: the 12-fold repetition below).
Per-fighter composition, all verified by chunk hashes:

* **12 CHAR files per fighter = 2 (voice/language halves) x 2 (costumes) x 3 (colour variants)** [C]. The 360 olnk slots 0008..0367 are 30 blocks of 6 in the
  first half `0008..0187` (block k = slots `8+6k .. 13+6k`) and the same 30 blocks again at `+180` (`0188..0367`). **154/154 pairs `s` / `s+180` are byte-identical
  except for chunk 8** (the voice package); the 6 files of a block are even/odd = costume A / B; within a costume the 3 colour variants (slots `s`, `s+2`, `s+4`)
  differ **only in chunk 0** (palettes/textures of the model; 108/108). Costume A vs B differ in chunks 0, 3, 4, 9 (+6, 7): different model, weapon and sound lists.
  Half A (`0008..`) is the Japanese voice and half B (`0188..`) the English one [C code + data, `04-content-tables.md` 2.2]. Some blocks are incomplete
  (0104 single file, 0170..0173 four files, 0176 single, 0032..0037 and 0080..0085 only 6 files).
* **30 fighter blocks**; the first 27 follow the order of the a1 character ids `1..9, 11..15, 17..23, 26, 30, 34, 35, 36, 37` (`FIGHTER_IDS`) [L]: e.g. block 0 = 1 Mitsurugi
  (bone names `HAKAMA`, `SLEEVE`, `BELT`), block 4 = 5 Voldo (only 106 bones, no hair), block 12 = 14 Lizardman (`SHIPPO` tail), block 13 = 15 Yoshimitsu (`HAORI`), block 14 = 17 Nightmare
  (`AMR` armour, `USIRO_HIRE` cape), block 17 = 20 Cervantes (`HIGE` beard), block 19 = 22 Talim (`MOMORIBBON`), block 23 = 34 Setsuka (`MIGORO` kimono). Blocks 27..29 = Abyss, Night Terror, Amy (`04-content-tables.md` 2.2).
* **WEAP files: 30 groups of 8** (`368 + 8g + j`): j = 0 / 1 = the default weapon of costume A / B, j = 2..7 = alternative weapons [L]. **The nested chunk 9 of every CHAR file is
  byte-identical to a complete WEAP file** (322/322 CHAR files; 58 distinct WEAP files are embedded; the other 175 WEAP files exist only as stand-alone packages).
* **KH11: 27 "main" files (ids 1..9, 11..15, 17..23, 26, 30, 34, 35, 36, 48 in slot order; main = header `T2_off` set) and 25 "small" files (plus the common set 0000 / 0001), each small file belonging to the main file before it** [C: `a5_catalog.csv` `fighter_id` column]. Not every main file has exactly one small file, so the slots are **not** `608 + 2 k`: Hwang (0624), Li Long (0651) and Amy (0662) have none, Zasalamel's 0656 is followed by three (0657..0659; Olcadan, id 37, has no KH11 main file of its own), 0640 is empty; the older KH10 files 0660 / 0661 (15 / 14 clips) are the rows' `s4` of Abyss and Night Terror but the game's slot function remaps their ids to Zasalamel's (656) and Nightmare's (635) files before the lookup, so they are never loaded [C code, 2026-11-02, `04-content-tables.md` 2.2]; Olcadan's row `s4` is the small file 658 (the random-fighter id picks another fighter's resources instead, 2.2.1). CHAR block k (slots 8 + 6 k) pairs with the k-th entry of `a5.ROSTER_IDS`, so Xianghua (fighter 0074, block 11) = 0629 + 0630, Lizardman = 0631 + 0632, Raphael (0119) = 0643 + 0644 [`tools/convert.py` `pack_owners`; its old `608 + 2 k` pairing is superseded]. [C for the id sequence: the camera
  names inside (`TCAM<hex id>_`) equal the sequence in 22 of 27 main files, 3 files contain no id and 2 contain another number (0x44, 0x51)]. Hex ids = a1 `char_id` (0x11 = 17 Nightmare, 0x22 = 34 Setsuka, 0x30 = 48).

## 2. CHAR layout (N = 10) [C]

| chunk | size | content |
|---:|---|---|
| 0 | 0.9 - 1.5 MB | **model blob** `0x0b1c0e09` (`model.md`): node table, skinned + rigid VIF packets, 175..190-bone skeleton, GS texture pack (42 textures in 0008), footer |
| 1 | 640 B (17..20 records) | **HITBONE table** (spheres on bones; `model.md` 7.1), shared by up to 42 files; no reader found: the game builds the body list from its executable's copy and the hit shapes from WEAP chunk 1 [L] |
| 2 | 13..250 KB | `mmp` **bank of the fighter's own sounds** [C code + data, 2026-11-23; corrected: earlier "hit/attack sounds", which the SE table never reaches]: one bank of 3 entries (Cervantes' 2): entries 0 / 1 are 0.45 .. 1.2 s samples at 19,992 Hz, entry 2 a 56-sample dummy; the engine's bank 0 sub-bank 6 + side, asked by code only (FUN_0027d1b0: entry 1 under the K.O. replay and at the battle start, entry 0 from the task FUN_001f67f8, `../05-rendering-audio-ui.md` 5.3); identical in all 12 files of the fighter (30 distinct banks; `se_export.char_bank`) |
| 3 | 128 B .. 46 KB | ASCII list `001\r\n` (+ numbered lines): sound-name / bank index list [H] |
| 4 | 6..12 KB | nested container N=2: sub 0 = **pose pack** (22 single-frame clips, `animation.md` 7), sub 1 = 128 B (`00 01 02 80 80 80 ..`: byte table, 23 entries) |
| 5 | 128 B .. 21 KB | ASCII `001\n` + line list |
| 6 | 2..10 KB | `mmp` (171 of the 379 chunk lists) - the sounds of the fighter's clothes and armour at steps, falls and heavy hits (`05-rendering-audio-ui.md` 5.3 "The fighter's gear") [C code] |
| 7 | 1.4..5.5 KB | `mmp` (42 files) - the same, the engine's next sub-bank |
| 8 | 0.4..0.7 MB | nested N=6 **voice package** (decoded 2026-10-19 except parts 3 / 4: `05-rendering-audio-ui.md` 5.4): `lpb` lip-sync file (39 KB: `lpb\0`, build 2006-01-27, version 0x102, multi-line variant of `lpb.md`), `vtb` file (15 KB, `vtb\0`, build 2005-12-27: voice table), 128 B index table, 21 KB table (`u32 n, u32 off[n+1]`: 7 blocks of ~3 KB; per-line lip/face data [H]), ASCII id list (`001\n0\n2\n4\n6\n...-1\n`: voice sample numbers), **`mmp` voice bank (0.09 .. 0.5 MB)** |
| 9 | 83 KB .. 2.8 MB | nested N=6 = a **complete WEAP package** (section 3) |

## 3. WEAP layout (N = 6) [C]

| chunk | content |
|---:|---|
| 0 | model blob: rigid packets only, 1..15 bones (`buki_1`, `buki_2`, `HA1__SPIN_`, `HA1l__SCISSOR_Y20` ...); 0 skinned / 29,299 rigid packets in the family; blade along +X |
| 1 | 1..1.5 KB: the weapon's **hit shape table** (`model.md` 7.1: spheres and two-point shapes on matrix-array slots, up to 43), the fighter's hit detection set (owner `+0x210`) [C] |
| 2 | 128 B .. 1.8 KB: the weapon's **glare** (GlareMan, `model.md` 5.10): `00 00 03 fd`, version float (1.2 / 1.31 / 1.4; below 1.3 the game reads nothing), BE record count, records of type 0 (one strip), 1 (strips following the first) and 3 (a set the glint runs over), each part a 0x78-byte header and its points `(x, y, z, half width)` in its bone's space (`a5_parse.glare`) [C] |
| 3 | 128 B ASCII tag (`0\n` .. `9\n`) = weapon number inside the group [L] |
| 4 | empty |
| 5 | `mmp` bank (35..122 KB): the weapon's swing / clash sounds |

## 4. KH11 files [C for the framing and tables, L for semantics]

```
chunk 0   KH11 header + tables (the big one: 1.2..1.4 MB in "main" files, 5..12 KB in "small" files)
chunk 1   motion pack (animation.md): 424..679 clips in main files (9..30 in small files)
chunk 2   `u32 n; u32 off[n+1]` container of camera track sets (names `00cn001`, `TCAM00_CN`, `Lcam01`, `AGcam01`, `nBGcam01`, `ENVCAM101`; 17..39 items)
chunks 3..9  empty (0000 has text/mmp chunks: 0000 = the *common* set: chunk 3/4/5.. like a CHAR file)
```

### 4.1 Chunk 0 header [C]

```
0x00 'KH11'   0x04 build date (day, month, u16 year = 2006-04-06 / 2006-05-12 ...)   0x08 build time (sec, min, hour, 0)
0x0c u16 n1       number of T1 records            0x0e u16 n2 flags (0x0800 | count of something, 2052..2074) [H]
0x10 u32 T2_off   offset of table T2 (0xffffffff in "small" files)     0x14 u32 data_off  start of the script data area (= T2_off + 0x58 * n_T2)
0x18 u16 x 6:  0, A, A, B, A+B, 0x52f  (e.g. 0, 0x1f1, 0x1f1, 0x238, 0x429, 0x52f)   class counts of the T1 records [H]
0x28 T1: n1 records of 0x40 bytes              (T2_off == 0x28 + 0x40 * n1: 27/27 main files)
T2: n_T2 records of 0x58 bytes                 (n_T2 = 133..311; n_T2 == max(T1.index) + 1 and every T2 record is used: 27/27)
data: variable-length blobs (the T1 pointers address them; monotonic, 27/27)
```
**T1 record (0x40 bytes)**: 16 words `[count/flags (0xb4, 0xdf, 0xdb, 0xee, ...), 0, 100.0, 100.0, 0xdb|0xffff, 0x000c0000|0, 0, 100.0, 0,0,0,0, 100.0, 0xfffe|9999|.., ptr, index]`; the last two
words are the useful ones: **`+0x38` = absolute offset of the record's script blob in chunk 0** (strictly increasing, all inside the data area) and **`+0x3c` = index**:
`0..n_T2-1` = row of T2, `4096 + j` = row j of a second small table (7..30 rows), `0xffffffff` = none (2760 of 2989 records in 0608 have no T2 row). The 100.0 values look like percentage defaults
(speed / damage scale 100 %) [H]. Typical counts: 2.8..3.1 k records, 133..311 T2 rows per fighter.
**T2 record (0x58 bytes)**: 22 words; e.g. `0xf30 0 0xa 0 0 0xa 0 .. 0x810000 0x0e0010 0xf 0 0 0 0x2f402f4 0x300000 0x8f1 0x76c`: the attack-data records (damage, hit levels,
frames), decoded in `../09-hit-resolution-and-stun.md` section 2 [C]. The T1 records are the motion records of `../07-fighter-state-and-move-system.md` 5.2.
**Script blobs**: byte code of the same style as the a3 event scripts (`a3-scene-package.md` section 3: `8b 00 25 03 02 8b 00 1b ...`, 0x89/0x8a with 2-byte operands, `8b 0f a1 ... 28 HH LL` conditional jumps),
e.g. 0608 blob 0 at 0x332bc (1356 bytes) starts `01 00 00 8b 00 10 a5 01 01 28 00 f7 8b 30 48 25 0d 01 ...`: per-move event timelines (hit windows, sound, effect triggers) [L]. The engine's motion-script VM
that runs them is decoded in `motion-commands.md` and `../07-fighter-state-and-move-system.md` 6 and ported (`remake/engine/motion_vm.gd`, `tools/kh11_cmds.py`).

### 4.2 Chunk 2 (camera sets) [C container, L semantics]
`u32 17; u32 off[18]` (offsets are not 0x80-aligned, so it is not a chunk container) then items of 0.3 .. 81 KB; the first items hold records with names such as `00cn001`/`TCAM00_CN`
(`cn` = common?), `00ab001`/`TCAM00_AB`, `Lcam01`/`TCAM01_LG`, `Rcam01`/`TCAM02_RG`, `AGcam`, `Bcam`, `nBGcam01`/`TCAM01_BG`: **in-game camera animations** (move-specific cameras, left/right
variants as 2 identical-size items). "Small" files carry `sc3envcam101`/`ENVCAM101` (an environment camera) and an 81 KB item.
**Layout** (2026-10-19, from the throw camera's reader FUN_0021d530 / FUN_00225c08, which get the chunk through the fighter's
+0x3ddc = FUN_001a5c20(package, 2) in the loader FUN_001e28e8) [C code; the values checked on 0608]: item 0 = records of 0x7c
bytes, one per track (+0x00 name `00cn001`, +0x20 set name `TCAM00_CN`, +0x34 / +0x36 the sides it may play on (s16: 0 / 1),
+0x38 / +0x3a the fade-in / fade-out frames (15 / 30), +0x3c the cut count and +0x3e its frames (u16)); item 1 = the throws'
choices: +2 the last throw number, rows of 0x28 bytes (row 0 shares the header) with +0x18 the count and +0x20 the track numbers
(0608: rows 0..7 = (0, 1), (2), (3, 4), ... (13, 14), mirrored pairs); items 2 + n = the tracks: +4 the frame count (u16), then
from +0x20 one 0x28-byte key a frame: target (+0x00), eye (+0x0c) in millimetres around the opponent, the fov +0x18 (degrees,
or radians under 15: 54.8 / 0.96) (0608 track 0: 218 frames, eye (4811, 1400, 779), target (-538, 1200, 629)). Exported as
`extras.sc3_kh11.cameras` of the motions glb; played by `remake/engine/throw_camera.gd` (`05-rendering-audio-ui.md` 3.2).

## 5. Relations summary (catalog)

`docs/data/a5_catalog.csv`: slot, size, family, role, fighter id (L), variant (`block k voiceA|B costume c colour n` / `block k weapon j`), model facts (bones, draws, skinned/rigid packets, textures, build time),
motion packs / clip counts, chunk sizes and 8-hex md5 of every chunk. Clusters: 30 CHAR blocks (12 files, rarely fewer), 30 WEAP groups (8 files), 27 KH11 pairs.
Dedup over the 380 N=10 files: chunk 1 has 83 distinct values, chunk 2 83, chunk 8 57, chunk 0 222.

## 6. Coverage of `tools/a5_parse.py` (`summary`)

| item | result |
|---|---|
| containers | 617/617 (strict) |
| model blobs | 555/555 decoded (322 CHAR + 233 WEAP): header, bones (51,491 named), nodes, 23,140 material entries, **105,815 packets (76,516 skinned, 29,299 rigid, 0 unparsed)** |
| textures | 555/555 packs, **12,350/12,350** textures decoded to RGBA |
| motion packs | 54 KH11 + 2 bare packs: **11,901 KH11 clips / 755,219 playback frames** decode exactly (`S` matches, every group stream ends in its 16-bit pad); a3 scene packs 1,448/1,448; CHAR pose packs 7,539 clips frame-framed only |
| not decoded by `a5_parse.py` | 4 old-magic weapon models, the KH11 chunk-0 scripts (`kh11_cmds.py`; the attack records `09` 2), the voice package's part 3 (`u32 n, u32 off[n+1]`) and part 4 (the ASCII id list) |

## 7. Corrections to `chunk-container.md` section 3.3 (written before this analysis)

* slot 1 of CHAR (the "table, zeros header" hypothesis) is the **HITBONE sphere table** (640 B, floats); the N=6 slot 1 is the weapon's hit shape table (an earlier line here called it "zeros, unused"; `model.md` 7.1).
* The N=6 files are **weapons**, not "sub-packages of unknown role"; N=6 slot 2 (`00 00 03 fd`) is the weapon capsule table.
* Chunk 4 sub 0 is a **motion pack** (pose clips), chunk 8 is the **voice package**, chunk 9 a whole **WEAP file**.
* 51 "KH11" files are the **move/motion data** (55 KB `KH11` headers are the small files; the big ones start `KH11` too: chunk 0 is 1.2 MB there); the signature histogram of slot 0 in the older document counts the `KH11` header word only.
* Counts: CHAR 322 (not 360), WEAP 233 (+4 old magic), KH11 54, KH10 2, bare packs 2.

## 8. Open questions

1. ~~KH11 chunk 0: T1/T2 field semantics and the script VM~~ **closed** (`07` 5.2, `09` 2, `motion-commands.md`); open: the camera sets' key fields +0x1c..+0x24 and the small files' `ENVCAM` item.
2. ~~Pairing of CHAR blocks 27..29 and of the voice halves with languages~~ **closed** (`04-content-tables.md` 2.2: Abyss, Night Terror, Amy; half A Japanese, half B English); `lpb` / `vtb` are in `05` 5.4; open: the voice package's parts 3 / 4.
3. ~~Default pose of absent animation slots, root motion, extra bone slots; attachment of rigid packets to bones~~ **closed** (`animation.md` 9, `model.md` 9).
4. The old-magic (`09 00 1c 08`) weapon models and `KH10` files.
5. ~~How the engine selects a costume/colour variant and what the alternative weapons are for~~ **closed** (2026-11-02, `04-content-tables.md` 2.2.1): the CHAR slot is `s0 / s1 + k` with costume = k & 1 and colour = k >> 1, the WEAP slot `s3 + w` with w = 0 / 1 the costume's default weapon and 2..7 the alternative weapons the computer draws from (the arcade's human select stores w = k & 1 only, 2.2.1; the select's cell grid and buttons: 2.2.2). The remake plays all of them: each WEAP package is a glb of its own put on the body at load time (`model.md` 5.9).
