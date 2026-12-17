# AFS archives (bgm.afs, voice.afs, se.afs, movie.afs)

Audio side of Soul Calibur III Arcade Edition (Namco System 246). Companion docs:
[adx.md](adx.md) (codec), [lpb.md](lpb.md) (lip-sync data), [../audio-inventory.md](../audio-inventory.md) (catalogue),
`docs/data/audio_inventory.csv` (all 25 739 entries; generated, not in the repository), tools: `tools/afs.py`, `tools/audio_inventory.py`, `tools/adx2wav.py`.

Confidence tags used everywhere: **[confirmed]** = verified against all data / bit-exact test, **[likely]** = strong
evidence, not provable from data alone, **[hypothesis]** = plausible guess.

## 1. Where the archives live

`flistd.txt` (113 bytes, ISO file list read by the arcade loader) lists the disc files in order:

```
\root.olk \movie.afs \bgm.afs \voice.afs \se.afs \root2.olk \movie2.afs \bgm2.afs \voice2.afs \se2.afs   (CRLF separated)
```

The ISO contains every file twice (second disc layer: `*2.afs`, `*2.olk`). `bgm2/voice2/se2/movie2` are byte-identical
to the first copies **[confirmed]** (`cmp`). Only the *1* copies need to be processed.

| File | ISO size (bytes) | TOC entries | Real (non-dummy) entries | Content |
|---|---:|---:|---:|---|
| `bgm.afs`   | 622 075 904 | 386    | 209  | stereo 48 kHz music (CRI ADX), some looping |
| `voice.afs` | 212 305 920 | 25 067 | 6 241 ADX + 5 453 LPB | character/announcer voice (ADX, mono 24 kHz) + lip-sync (LPB) |
| `se.afs`    |   4 814 848 | 264    | 12   | sound effects (almost all slots are placeholders) |
| `movie.afs` |       2 048 | 22     | 0    | empty stub (movies are not stored here) |

Total real audio payload: bgm 620.5 MB (3.21 h), voice 186.1 MB (3.49 h of speech + 5 453 lpb), se 4.27 MB.

## 2. Container layout [confirmed for all 4 files]

All integers little-endian. Layout produced by the standard CRI "AFS" packer:

```
0x0000  'A' 'F' 'S' 0x00            magic
0x0004  u32 file_count              N
0x0008  N x { u32 offset, u32 size }  table of contents (TOC)
0x0008+8N  u32 name_table_offset, u32 name_table_size   (pointer to the filename table, see 2.2)
....    zero padding up to the first data offset
data    entry k at offset[k]
...     filename table at name_table_offset   (N x 48 bytes, so name_table_size == 48*N)
        zero padding up to a 0x800 boundary (= end of file)
```

Real hexdumps:

```
bgm.afs   00000000: 4146 5300 8201 0000 0010 0000 0020 0000   AFS. N=0x182(386) | e0: off=0x1000 size=0x2000
          00000010: 0030 0000 0020 0000 0050 0000 0020 0000   e1: 0x3000/0x2000 | e2: 0x5000/0x2000
          00000c10: 00b8 1325 5215 0000 00d0 1325 6048 0000   last entry: off 0x2513b800 size 0x1552 ... | name table: off=0x2513d000 size=0x4860 (=386*48)
voice.afs 00000000: 4146 5300 eb61 0000 0010 0300 0000 0000   N=0x61eb(25067) | e0: off=0x31000 size=0   (lpb dummy)
          00000010: 0010 0300 ca00 0000 0018 0300 0000 0000   e1: off=0x31000 size=0xca(202)  (adx dummy) | e2: off=0x31800 size=0
se.afs    00000000: 4146 5300 0801 0000 0010 0000 ca00 0000   N=0x108(264) | e0: off=0x1000 size=0xca (dummy)
movie.afs 00000000: 4146 5300 1600 0000 0008 0000 0000 0000   N=0x16(22)   | e0: off=0x800 size=0
```

### 2.1 Alignment and ordering [confirmed]

* Every `offset` is a multiple of **0x800** (CD/DVD sector size) in all 25 739 entries (0 exceptions).
* Entries are stored in TOC order with **no gaps**: `offset[k+1] == align_up(offset[k] + size[k], 0x800)` for every k
  (verified 100 % for bgm/se/voice; zero-size entries simply do not advance the offset, so a size-0 entry shares its
  offset with the next one).
* First data offset = `align_up(8 + 8N + 8, 0x800)`: se 0x1000, bgm 0x1000, voice 0x31000, movie 0x800.
* Gap between end of TOC and first data is all zero.
* `name_table_offset` = end of the last entry's aligned data; file size = `align_up(name_table_offset + 48N, 0x800)`.
* AFS `size` is the exact byte length of the ADX/LPB blob (ends at `offset+size`); the rest of the last sector is padding.

### 2.2 Filename table [confirmed]

48-byte records, one per TOC entry, in TOC order:

| Offset | Size | Field | Observed |
|---|---|---|---|
| 0x00 | 32 | name, NUL padded | **truncated to 32 bytes without NUL** when longer (11 311 voice names are exactly 32 chars) |
| 0x20 | 12 | 6 x u16: year, month, day, hour, minute, second | **all zero** in bgm/voice/se (build timestamps not stored) |
| 0x2C | 4 | u32 "size" | **NOT the file size.** See below. |

The last u32 is garbage produced by the packer: record *i* holds word *i* of the stream
`[file_count, offset0, size0, offset1, size1, offset2, size2, ...]` - this matches 264/264 (se), 386/386 (bgm),
25 067/25 067 (voice) records **[confirmed]**. Example (bgm record 0 = count 0x182, record 1 = offset0 0x1000, record 2 =
size0 0x2000, record 3 = offset1 0x3000 ...):

```
2513d000: [32-byte name of a placeholder entry, NUL padded]
2513d020: 0000 0000 0000 0000 0000 0000 8201 0000  ............ count
2513d030: [32-byte name of a placeholder entry, NUL padded]
2513d050: 0000 0000 0000 0000 0000 0000 0010 0000  ............ offset0
```

Consequences for tooling: read names from the table, but take offset/size from the TOC only. Names are
**not unique** (voice.afs: 25 067 entries but only 4 874 distinct names; bgm 211/386) and the truncated 32-byte
names lose the tail (extension and variant digits), so **the TOC index is the real identifier**. `tools/afs.py extract
--index-prefix` writes `NNNNN_<name>` to avoid collisions.

### 2.3 Dummy / placeholder entries [confirmed]

Namco's tool reserves a fixed number of index slots per logical bank and fills unused ones with a tiny silent ADX
(202 bytes: 240 samples @ 24 kHz mono for se/voice; in bgm 8192 bytes (153x) or 5458 bytes (24x), 4800 samples @ 48 kHz
stereo looped) or, in voice.afs, with a **zero-length** lip-sync entry.

| Archive | dummy ADX | zero-size entries | notes |
|---|---:|---:|---|
| bgm.afs   | 177 | 0 | 177 of 386 slots are placeholders |
| voice.afs | 6 273 | 7 100 (all under the placeholder names) | 13 373 of 25 067 slots are placeholders |
| se.afs    | 252 | 0 | **only 12 of 264 are real** |
| movie.afs | 0 | 22 | the whole table is zero-size |

Five real files in voice.afs (ID 22) carry the placeholder's name but are 13 576 bytes of real audio
(indices 9643, 9751, 9839, 9853, 9857) - do not filter by name alone; the CSV's `dummy` flag uses name **and** size
(a placeholder's name, or size 0).

Hexdump of a dummy ADX (se.afs entry 0, whole 202-byte file, see adx.md):

```
800000240312040100005dc0000000f001f40400 ... (c)CRI ... 8001000e 00...
```

## 3. The four archives and how they relate [likely]

The game does not look files up by name (names are truncated, duplicated, and contain stale build paths such as
`../../lipsync/...`). Evidence that the **TOC index is a fixed ID** used by game code: (a) dummy slots keep indices
stable; (b) strict arithmetic layout (below); (c) packer-internal path names. So a remake should key sounds by
`(archive, index)` and use the names only as human labels.

* `bgm.afs`: music ID = index. Stage BGM lives at index `3*k` (variants v0/v1/v2 at 3k, 3k+1, 3k+2; only v0 filled).
* `voice.afs`: `index = slot*400 + bank*100 + 2*line (+1)`; even = lpb, odd = adx (section 5).
* `se.afs`: only twelve cut-scene/stage ambience loops; all common SEs must live elsewhere (root.olk SPU2 banks - see
  the `mmp` notes of the olk agent) **[hypothesis]**.
* `movie.afs`: placeholder; no AFS payload (movies are not in this archive).

All ADX streams are standard CRI ADX; nothing in the AFS carries per-file metadata beyond the name.

## 4. bgm.afs inventory [confirmed counts, names; category meanings are hypotheses]

386 slots, 209 real (3.21 h). Name pattern: `bgm/bgm_<kind><id>[_<variant>].adx` or `bgm/jgl_<kind><id>.adx`
(`jgl_` = jingle). `<id>` is a 3-digit hex-ish counter.

| Kind prefix | Real files | Total | Looping | Meaning | Confidence |
|---|---:|---:|---:|---|---|
| `stg` | 26 | 164 MB / 50.7 min | 26/26 | **stage BGM**; v0 only (`_v0`), 26 stages; index = 3 x stage number (3 ... 78) | likely |
| `sys` | 8 | 32.6 MB | 5 | system/menu BGM (entry 97 title?, entry 100 = 6 min 28 s / 20.9 MB, the largest file, entry 103 = 97 s one-shot) | hypothesis |
| `sty` (+_v0/_v1/_v2) | 16 | 70 MB | 15 | story/"Chronicle" mode BGM; 3 variants (v0-v2) at 117-119, 120-122 and 129-131 | hypothesis |
| `lst` (+`_a/_b/_c`, `_v0-_v2`) | 29 | 193 MB / 60 min | 22 | list/long tracks (large 8-15 MB files, 3 variants each at 150-161) - likely mission/ending list or per-battle themes | hypothesis |
| `cha` | 2 | 5.9 MB | 2 | character-select related | hypothesis |
| `cpt` | 2 | 7.8 MB | 2 | "chapter/campaign" | hypothesis |
| `evt` `_0.._5` | 91 | 126 MB / 39 min | 0 | event/cut-scene music, events 001-025 (hex), per-event cue variants (`_0,_1,_2[,_3,_4,_5]`); none loop | likely |
| `mus` | 1 | 11 MB | 1 | extra/music-player track | hypothesis |
| `sc2` | 1 | 339 KB | 0 | legacy SC2 BGM, in a subfolder | confirmed name |
| `jgl` (`sys`, `lst`, `cpt`, `leg`) | 33 | 9.2 MB | 0 | 3-10 s jingles/stingers (fanfares), no loop | likely |

Notes:
* Two files are 24 kHz stereo (entries 98, 42 s, and 149, 59 s) and two jingles (377, 378) are 24 kHz mono;
  all others are 48 kHz stereo (see adx.md).
* Stage index rule: slots (3k, 3k+1, 3k+2) = (v0, v1, v2). A stage track's `<id>` is k in hex for k=1..25; k=26 is
  stored as `020`, where hex would give `01a` **[confirmed observation, meaning unknown]**.
* Byte-identical duplicates: only 3 pairs (`[78,132]`, 4 136 960 B of the same data, `[332,333]` and
  `[346,351]`).
* The bgm sizes are multiples of 0x800 only for looping streams (loop start is sector aligned, see adx.md).

Stage music table (index -> file -> duration) is in the CSV; the stage-id -> stage-name mapping must come from the game
data (not audio).

## 5. voice.afs layout [confirmed arithmetic, semantic labels likely]

25 067 entries = **pairs** `(lpb, adx)` at `(2n, 2n+1)`: even index = lip-sync `*.lpb`, odd = voice `*.adx`.
Real entries by parity: even idx = 5 453 lpb + 121 adx; odd idx = 6 120 adx (5 450 lpb have an adx at idx+1; the other 3 are
162-byte one-frame placeholder lip-sync of ID 23 at idx 10032, 10152, 10320 whose partner is a zero-size ADX). The even-index ADX (121) are the 48 kHz narrator title calls
(title_na/so pairs of JP+EN) and the second of the duplicated pairs. 670 real adx have no lpb at all
(non-speech banks: ID 13, 05(en), 27(en), 0e etc., and the announcer): their even slot is a zero-size placeholder.

### 5.1 Character slots (index // 400)

Index space is divided in **400-entry slots** (= 200 voice lines). Slot *s* (1..30) is the Japanese bank of one
character, slot *s+31* is the English bank of the same character:

```
index 0..399          unused (all dummy)
400*s ... 400*s+399   slot s     (s = 1..30  Japanese  dir voice/vjXX, lipsync cv_jpXX)
12400..12799          slot 31     unused
400*s ... (s = 32..61) English    (dir voice/veXX, lipsync cv_usXX)  = Japanese slot + 31
24800..25066          narrator/announcer + title calls + jingle voices (no lpb pairs; 48/24 kHz)
```

Slot -> character voice-ID (the hex number in `vjXX/veXX`; IDs are not contiguous, e.g. 0a, 10, 18-19, 1b-1d, 1f-21 and 28-2f never occur):

| slot | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| ID | 01 | 02 | 03 | 04 | 05 | 06 | 07 | 08 | 09 | 0b | 0c | 0d | 0e | 0f | 11 |

| slot | 16 | 17 | 18 | 19 | 20 | 21 | 22 | 23 | 24 | 25 | 26 | 27 | 28 | 29 | 30 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| ID | 12 | 13 | 14 | 15 | 16 | 17 | 1a | 1e | 22 | 23 | 24 | 25 | 26 | 27 | 30 |

English bank exists for every ID except **0e** (Japanese only, slot 44 empty). The IDs are the game's *character
IDs*; mapping IDs to names (Mitsurugi, Taki, ...) cannot be derived from audio and is **not established**
(**[hypothesis]**: they follow the console SC3 roster order, 01 .. ; to be confirmed against the character table found
by other agents). Characters whose Japanese and English audio is identical/shared (md5 match): ID 05 (39 of 126 shared),
13 (14/126) and 27 (37/109) - these are the non-speaking/grunt-only characters: 05 has only numbered `NNN.adx` lines,
13 has only `atNN`/`wrNN` attack shouts, 27 has `atks/atkl/dmg/words/event`, 0e has `atks/atkm/dmg*/laugh`.

The directories of two IDs contain files carrying a *different* ID in the file stem (alias/shared banks):
those of ID 09 carry ID 0x64 and those of ID 1e carry ID 0x68.
Narrator `title_na/title_so` calls exist for 35 IDs: 27 of the slot IDs above (no title call for 09, 13, 1e) plus
**60, 64, 68, 6c, 70, 74, 78, 7c** (step 4) - eight more voice IDs which have a name call but no own bank
(**[hypothesis]**: extra/unlockable/guest characters or weapon-variants/"alternate costume" IDs).

**The game's address** [C, 2026-10-19]: FUN_00276200 computes `((language x 31 + slot) x 200 + n) x 2` for the lpb (the ADX at
+1), slot = the position of the fighter's `+0x2332` in the table DAT_004d6338 (`[0..9, 11..15, 17..23, 26, 30, 34..39, 48]`: the
slot IDs above in decimal, slot 0 unused), language 1 = the English half (+31 slots); `n` = the line within the slot, 0x200e
entrance lines from 0, 0x200f victory from 0x32, 0x2010 event lines from 100 (FUN_00277068; `05-rendering-audio-ui.md` 5.4).

### 5.2 Banks inside a slot (index % 400 // 100) [likely]

| bank | offset | usual content (stem) |
|---|---|---|
| 0 | +0..+99 | `enter` (entrance lines), 50 lines; overflow also holds other kinds in grunt characters |
| 1 | +100..+199 | `win` (victory quotes), up to 50 lines |
| 2 | +200..+299 | `event` (situational/versus lines; `event_NNNN_V` = event number + variant, numbers reach 0126 for the most talkative characters) |
| 3 | +300..+399 | misc: `dmgs/dmgm/dmgl/dmgt` (damage), `atks/atkm/atkl` (attack shouts), `others`, `words`, `laugh`, `lose` |

Line `n` of a bank: lpb at `slot*400 + bank*100 + 2n`, adx at `+1`; `n` starts at 0 but the first line is usually
1-based in the name (`0001` at index 401, i.e. pair n=0 -> index 400/401). `event_NNNN_V`: many events have two
adx per `NNNN` (variants `_0x`/`_1x`; truncated names hide the last digits).

### 5.3 Naming convention (full regex set)

```
voice/vjXX/adx/vjXX_<cat>_NNNN[_V|_alt].adx    Japanese voice, XX = character ID hex
voice/veXX/adx/veXX_<cat>_NNNN[_V].adx         English voice
../../lipsync/cv_jpXX/vjXX_<cat>_NNNN...       lip-sync, Japanese   (stale build-tree path stored in the name)
../../lipsync/cv_usXX/veXX_<cat>_NNNN...       lip-sync, English
voice/vjXX/adx/atNN[_2].adx, wrNN, yaNN        shout banks (ID 13)
voice/veXX/adx/NNN.adx                          numbered (ID 05; same lines as its Japanese event lines)
voice/narrator/adx/ve_nar_NNNN.adx              English announcer lines (87, 24 kHz)
voice/narrator/adx/vjXX_title_na|so.adx         character name call (na, 2.0 s) / title call (so, 3.5 s), 48 kHz
voice/narrator/adx/jgl_lstNNN_m.adx             voice stingers for jgl_lst jingles (11)
```

Category counts (real adx, 6 241 total): event 2 851, win 1 455, enter 1 062, `at` 232 (`atNN`, ID 13), numbered 126,
`atks` 106, `nar` 87, `title_na` 72, `title_so` 72, `words` 48, `atkl` 26, `dmgs` 20, `others` 19, `wr` 18, `jgl_lst` 11,
`atkm` 10, `dmgl` 7, `dmgm` 6, `laugh` 3, `dmgt` 2, `ya` 2, `lose` 1, 5 under the placeholder name (real audio, ID 22).

Lip-sync names (`../../lipsync/cv_jpXX/vjXX_<cat>`) are truncated to 32 chars, so only the directory and the
first words survive; match lpb to adx **by index (lpb = adx-1)**, not by name (see lpb.md: matching confirmed by frame
count).

### 5.4 Totals

| | JP | EN | Narrator group |
|---|---:|---:|---:|
| real adx (6 241) | 3 071 | 2 928 | 242 = 87 English announcer + 78 JP title calls + 66 EN title calls + 11 jingle voices |
| lpb (5 453) | 2 901 | 2 552 | 0 |

Per-character counts: [audio-inventory.md](../audio-inventory.md#41-voice-per-character).

## 6. se.afs inventory [confirmed]

264 slots, 12 real:

| idx | size | note |
|---|---:|---|
| 168 | 2 012 782 | event group 40: stereo 24 kHz, 74.5 s - cutscene ambience |
| 174 | 1 108 462 | event group 41 (3 files) |
| 175 | 158 206 | event group 41 |
| 176 | 99 292 | event group 41; the name is cut at 32 chars |
| 246 | 394 366 | event group 70 |
| 252 | 342 418 | event group 71 |
| 258-262 | 18-34 KB | stage waterfall loops, five sizes |
| 263 | 25 888 | floor-break SFX |

The event groups are cut-scene numbers (the same numbering as the `evt` music events; 40, 41, 70 and 71 are the story
events that have dedicated SE streams); 258-263 are battle-stage SE
(`bs_` prefix). The remaining 252 slots (index 0..167, 169-173, ...) are dummies.

## 7. movie.afs [confirmed]

2048-byte stub: `file_count = 22`, 22 TOC entries all `(0 or 0x800, 0)`, `name_table_offset = 0x800, size = 0x420`
(= 22 x 48), but the file ends at 0x800, so the name table is beyond EOF. The only name record present in the file lies at
file offset 0x3f0 (it is record #21 if the table had been written at file offset 0 and then overwritten by the header):

```
000003f0: [32-byte name of a placeholder entry, NUL padded]
00000410: d607 0200 0900 0f00 0a00 0e00 1600 0000  .... 2006-02-09 15:10:14, last u32 = 0x16
```

**[hypothesis]** all 22 slots are placeholders; the arcade build ships videos elsewhere (not in AFS).
`tools/afs.py` reports this table as "name table beyond EOF" and lists 22 empty entries.

## 8. Tool: `tools/afs.py`

```
python3 -I tools/afs.py info    bgm.afs            # counts, dummies, payload bytes
python3 -I tools/afs.py list    voice.afs [--all]  # idx offset size date name (dummies hidden unless --all)
python3 -I tools/afs.py extract bgm.afs OUT/ [--all] [--flat] [--index-prefix]
python3 -I tools/afs.py csv     bgm.afs voice.afs se.afs movie.afs -o raw.csv
python3 -I tools/audio_inventory.py --bgm .. --voice .. --se .. --movie .. -o docs/data/audio_inventory.csv
```

Validation run over all four archives: header magic OK, TOC end < first data offset, all offsets 0x800-aligned, no
overlap/gaps, name table inside file (movie excepted), name-record tail == TOC-word stream, ADX/LPB magic detected for
every non-empty entry (CSV `type` column: voice = 12 514 adx incl. dummies + 5 453 lpb + 7 100 empty; bgm 386 adx; se 264 adx;
movie 22 empty). No entry has an unrecognised magic.
