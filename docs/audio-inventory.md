# Audio inventory (bgm / voice / se / movie)

Catalogue of every sound in the arcade disc's AFS archives, summarised by group. The complete per-entry list
(25 739 rows, one per TOC entry) is the machine-readable file `docs/data/audio_inventory.csv`, which
`tools/audio_inventory.py` writes from your own copy of the archives (section 7; it holds the disc's file names, so it is
not in the repository); the names are not listed here either, entries are given by TOC index.
Formats: [afs.md](formats/afs.md), [adx.md](formats/adx.md), [lpb.md](formats/lpb.md).
Confidence tags: **[confirmed]** / **[likely]** / **[hypothesis]**. Group *meanings* (e.g. what `lst` stands for) are inferred from
filenames only (no code reading yet) and are **[hypothesis]** unless marked.

## 1. Totals

| Archive | TOC slots | real entries | placeholders | real payload | content |
|---|---:|---:|---:|---:|---|
| `bgm.afs` | 386 | 209 | 177 | 620.5 MB | 209 ADX, 3.21 h; 73 loop |
| `voice.afs` | 25 067 | 6 241 ADX + 5 453 LPB | 13 373 | 186.1 MB | 3.49 h of speech |
| `se.afs` | 264 | 12 | 252 | 4.3 MB | 12 ADX |
| `movie.afs` | 22 | 0 | 22 | 0 | empty |

Disc copies `*2.afs` are byte-identical duplicates (ignore). Entries are identified by **TOC index** (names are truncated/ambiguous).

## 2. CSV columns (`docs/data/audio_inventory.csv`)

`archive, index, offset_hex, size, type (adx|lpb|empty), dummy (1 = placeholder), name_stored (as stored, max 32 chars),
group, subgroup, voice_slot (index//400), voice_bank ((index%400)//100), char_id (hex ID from directory name), lang (ja|en),
category (enter|win|event|atks|... ), line_no, stem_id (ID in the file stem if it differs from char_id), sample_rate, channels,
samples, duration_s, loop (0/1), loop_start, loop_end (samples), header_size, lpb_frames, md5`.

`group`: `bgm`, `jingle`, `character` (voice or lipsync), `narrator`, `se`, `dummy`. `subgroup`: for bgm the filename kind
(`stg`, `sys`, `sty`, `lst`, `cha`, `cpt`, `evt`, `mus`, `leg`, `sc2`); for voice `voice`, `lipsync`, `title-call`, `announcer`, `jingle-voice`.

## 3. bgm.afs

### 3.1 Stage BGM (`bgm_stgNNN_v0`, index = 3 x stage id) [confirmed: `05-rendering-audio-ui.md` section 5.2, `data/stage_bgm.csv`]

All 26 loop; 48 kHz stereo; loop points from the ADX header (seconds). Total 164 MB / 50.7 min.

| idx | stage | duration | rate/ch | loop start (s) | loop end (s) | size |
|---:|---|---:|---|---:|---:|---:|
| 3 | 1 | 1:51 | 48000/2 | 12.26 | 110.32 | 6.0 MB |
| 6 | 2 | 1:53 | 48000/2 | 11.70 | 106.41 | 6.1 MB |
| 9 | 3 | 2:14 | 48000/2 | 8.20 | 133.00 | 7.2 MB |
| 12 | 4 | 1:06 | 48000/2 | 4.22 | 62.72 | 3.6 MB |
| 15 | 5 | 1:42 | 48000/2 | 3.15 | 95.46 | 5.5 MB |
| 18 | 6 | 2:55 | 48000/2 | 0.00 | 175.11 | 9.5 MB |
| 21 | 7 | 1:38 | 48000/2 | 16.24 | 96.77 | 5.3 MB |
| 24 | 8 | 2:08 | 48000/2 | 14.55 | 127.28 | 6.9 MB |
| 27 | 9 | 1:41 | 48000/2 | 10.92 | 100.06 | 5.5 MB |
| 30 | 10 | 1:22 | 48000/2 | 7.32 | 79.61 | 4.4 MB |
| 33 | 11 | 1:59 | 48000/2 | 1.77 | 118.37 | 6.4 MB |
| 36 | 12 | 2:23 | 48000/2 | 7.95 | 142.43 | 7.7 MB |
| 39 | 13 | 2:04 | 48000/2 | 17.57 | 123.02 | 6.7 MB |
| 42 | 14 | 1:31 | 48000/2 | 11.97 | 89.05 | 4.9 MB |
| 45 | 15 | 1:38 | 48000/2 | 5.22 | 97.34 | 5.3 MB |
| 48 | 16 | 3:34 | 48000/2 | 0.00 | 213.73 | 11.5 MB |
| 51 | 17 | 2:19 | 48000/2 | 7.76 | 123.88 | 7.5 MB |
| 54 | 18 | 1:27 | 48000/2 | 18.33 | 86.30 | 4.7 MB |
| 57 | 19 | 2:26 | 48000/2 | 5.32 | 145.30 | 7.9 MB |
| 60 | 20 | 1:51 | 48000/2 | 14.24 | 99.57 | 6.0 MB |
| 63 | 21 | 1:58 | 48000/2 | 3.80 | 116.77 | 6.4 MB |
| 66 | 22 | 1:50 | 48000/2 | 20.77 | 108.64 | 5.9 MB |
| 69 | 23 | 2:06 | 48000/2 | 14.25 | 113.80 | 6.8 MB |
| 72 | 24 | 2:09 | 48000/2 | 39.20 | 128.04 | 7.0 MB |
| 75 | 25 | 1:37 | 48000/2 | 24.44 | 95.44 | 5.2 MB |
| 78 | 26 | 1:17 | 48000/2 | 5.90 | 75.58 | 4.1 MB |

Slots 3k+1/3k+2 (variants v1, v2) are empty placeholders for all stages. The stage id -> BGM rule (id 0 plays stage 9's track, ids > 30 pick randomly) and the BGM title's text id per stage are in `data/stage_bgm.csv`.

### 3.2 System, story, list, character, chapter, extra

| idx | kind | duration | rate/ch | loop | size |
|---:|---|---:|---|---|---:|
| 97 | sys | 0:24 | 48000/2 | 1.0-23.9 s | 1.3 MB |
| 98 | sys | 0:42 | 24000/2 | 2.3-42.3 s | 1.1 MB |
| 100 | sys | 6:28 | 48000/2 | 0.0-388.0 s | 21.0 MB |
| 101 | sys | 0:32 | 48000/2 | 3.1-32.0 s | 1.7 MB |
| 102 | sys | 0:31 | 48000/2 | 1.6-30.5 s | 1.7 MB |
| 103 | sys | 1:37 | 48000/2 | - | 5.2 MB |
| 106 | sys | 0:04 | 48000/2 | - | 0.2 MB |
| 109 | sys | 0:05 | 48000/2 | - | 0.3 MB |
| 115 | sty | 1:23 | 48000/2 | - | 4.5 MB |
| 117 | sty | 1:15 | 48000/2 | 2.2-74.2 s | 4.1 MB |
| 118 | sty | 1:16 | 48000/2 | 2.6-74.6 s | 4.1 MB |
| 119 | sty | 1:16 | 48000/2 | 2.6-74.6 s | 4.1 MB |
| 120 | sty | 1:18 | 48000/2 | 4.0-76.9 s | 4.2 MB |
| 121 | sty | 1:18 | 48000/2 | 4.1-77.0 s | 4.2 MB |
| 122 | sty | 1:18 | 48000/2 | 3.9-76.8 s | 4.2 MB |
| 123 | sty | 0:37 | 48000/2 | 4.7-36.2 s | 2.0 MB |
| 124 | sty | 0:35 | 48000/2 | 2.3-33.7 s | 1.9 MB |
| 126 | sty | 0:46 | 48000/2 | 6.2-45.0 s | 2.5 MB |
| 127 | sty | 0:45 | 48000/2 | 0.0-44.6 s | 2.4 MB |
| 129 | sty | 2:10 | 48000/2 | 3.1-129.0 s | 7.0 MB |
| 130 | sty | 2:16 | 48000/2 | 8.8-134.7 s | 7.3 MB |
| 131 | sty | 2:10 | 48000/2 | 2.9-128.8 s | 7.0 MB |
| 132 | sty | 1:17 | 48000/2 | 5.9-75.6 s | 4.1 MB |
| 135 | sty | 2:03 | 48000/2 | 0.0-122.8 s | 6.6 MB |
| 145 | lst | 1:04 | 48000/2 | - | 3.5 MB |
| 146 | lst | 0:11 | 48000/2 | - | 0.6 MB |
| 147 | lst | 1:35 | 48000/2 | - | 5.1 MB |
| 148 | lst | 2:12 | 48000/2 | 31.4-131.4 s | 7.2 MB |
| 149 | lst | 0:59 | 24000/2 | 4.8-58.2 s | 1.6 MB |
| 150 | lst | 2:46 | 48000/2 | 0.0-166.0 s | 9.0 MB |
| 151 | lst | 2:51 | 48000/2 | 6.3-169.5 s | 9.2 MB |
| 152 | lst | 2:51 | 48000/2 | 6.4-169.6 s | 9.2 MB |
| 153 | lst | 4:51 | 48000/2 | 0.0-290.8 s | 15.7 MB |
| 154 | lst | 4:51 | 48000/2 | 4.0-289.8 s | 15.7 MB |
| 155 | lst | 4:51 | 48000/2 | 4.6-290.5 s | 15.7 MB |
| 156 | lst | 3:07 | 48000/2 | 0.0-187.2 s | 10.1 MB |
| 157 | lst | 3:10 | 48000/2 | 5.2-189.4 s | 10.3 MB |
| 158 | lst | 3:10 | 48000/2 | 5.1-189.3 s | 10.3 MB |
| 159 | lst | 4:33 | 48000/2 | 9.7-272.5 s | 14.8 MB |
| 160 | lst | 4:27 | 48000/2 | 2.8-265.6 s | 14.4 MB |
| 161 | lst | 4:35 | 48000/2 | 11.5-274.3 s | 14.9 MB |
| 162 | lst | 2:34 | 48000/2 | 14.3-152.9 s | 8.3 MB |
| 163 | lst | 0:27 | 48000/2 | - | 1.4 MB |
| 164 | lst | 0:25 | 48000/2 | - | 1.4 MB |
| 165 | lst | 0:11 | 48000/2 | - | 0.6 MB |
| 166 | lst | 0:40 | 48000/2 | 5.7-35.1 s | 2.2 MB |
| 167 | lst | 0:26 | 48000/2 | 4.3-24.0 s | 1.4 MB |
| 168 | lst | 0:27 | 48000/2 | 2.6-25.9 s | 1.4 MB |
| 169 | lst | 0:26 | 48000/2 | 2.5-24.5 s | 1.4 MB |
| 170 | lst | 0:25 | 48000/2 | 0.3-23.2 s | 1.4 MB |
| 171 | lst | 0:43 | 48000/2 | 9.6-43.0 s | 2.3 MB |
| 172 | lst | 0:40 | 48000/2 | 9.1-38.6 s | 2.2 MB |
| 173 | lst | 0:35 | 48000/2 | - | 1.9 MB |
| 177 | cha | 0:33 | 48000/2 | 6.7-33.4 s | 1.8 MB |
| 178 | cha | 1:15 | 48000/2 | 7.2-75.3 s | 4.1 MB |
| 196 | cpt | 1:16 | 48000/2 | 5.9-72.2 s | 4.1 MB |
| 297 | cpt | 1:09 | 48000/2 | 15.9-61.1 s | 3.7 MB |
| 313 | mus | 3:23 | 48000/2 | 0.0-203.1 s | 11.0 MB |
| 343 | sc2 | 0:06 | 48000/2 | - | 0.3 MB |

`sys` = system/menu, `sty` = story-mode style tracks, `lst` = long "list" tracks (large; three variants each at 150-152,
153-155, 156-158 and 159-161, sub-tracks at 146/165 and 163/164/173), `cha` / `cpt` = character-select(?) / chapter(?),
`mus` = music-player(?) track, `sc2` = leftover SC2 track. All **[hypothesis]**.

### 3.3 Event music (`bgm_evtNNN_V`; 91 files, 39 min, none loop) [likely]

| event | idx range | cues | total |
|---|---|---:|---:|
| 001 | 209-211 | 3 (0,1,2) | 1:20 |
| 002 | 212-214 | 3 (0,1,2) | 1:42 |
| 003 | 215-217 | 3 (0,1,2) | 1:53 |
| 004 | 218-220 | 3 (0,1,2) | 1:40 |
| 005 | 221-223 | 3 (0,1,2) | 1:15 |
| 006 | 224-281 | 4 (0,1,2,3) | 1:21 |
| 007 | 227-229 | 3 (0,1,2) | 1:36 |
| 008 | 230-283 | 5 (0,1,2,3,4) | 1:43 |
| 00b | 233-235 | 3 (0,1,2) | 1:10 |
| 00c | 236-238 | 3 (0,1,2) | 1:58 |
| 00d | 239-241 | 3 (0,1,2) | 3:04 |
| 00e | 242-301 | 6 (0,1,2,3,4,5) | 1:09 |
| 00f | 245-247 | 3 (0,1,2) | 0:54 |
| 011 | 248-250 | 3 (0,1,2) | 1:10 |
| 012 | 251-253 | 3 (0,1,2) | 1:23 |
| 014 | 254-256 | 3 (0,1,2) | 1:00 |
| 015 | 257-288 | 6 (0,1,2,3,4,5) | 1:38 |
| 016 | 260-262 | 3 (0,1,2) | 1:53 |
| 017 | 263-290 | 5 (0,1,2,3,4) | 2:11 |
| 01a | 266-292 | 5 (0,1,2,3,4) | 2:08 |
| 022 | 269-293 | 4 (0,1,2,3) | 1:57 |
| 023 | 272-294 | 4 (0,1,2,3) | 1:42 |
| 024 | 275-295 | 4 (0,1,2,3) | 1:32 |
| 025 | 278-300 | 6 (0,1,2,3,4,5) | 1:39 |

Event numbers are hex (001-025); cues 0-5 are variants of the same event.

### 3.4 Jingles (`jgl_*`; 33 files) [likely]

| idx | kind | duration | rate/ch |
|---:|---|---:|---|
| 329 | sys | 6.0 s | 48000/2 |
| 330 | sys | 4.5 s | 48000/2 |
| 331 | sys | 9.0 s | 48000/2 |
| 332 | sys | 5.8 s | 48000/2 |
| 333 | sys | 5.8 s | 48000/2 |
| 334 | sys | 4.8 s | 48000/2 |
| 335 | sys | 10.3 s | 48000/2 |
| 336 | sys | 6.0 s | 48000/2 |
| 337 | sys | 6.0 s | 48000/2 |
| 338 | sys | 4.0 s | 48000/2 |
| 339 | sys | 5.0 s | 48000/2 |
| 340 | sys | 5.7 s | 48000/2 |
| 341 | sys | 4.3 s | 48000/2 |
| 342 | sys | 3.1 s | 48000/2 |
| 344 | sys | 6.0 s | 48000/2 |
| 345 | lst | 4.6 s | 48000/2 |
| 346 | lst | 5.6 s | 48000/2 |
| 347 | lst | 4.4 s | 48000/2 |
| 348 | lst | 4.5 s | 48000/2 |
| 349 | lst | 4.7 s | 48000/2 |
| 350 | lst | 4.7 s | 48000/2 |
| 351 | lst | 5.6 s | 48000/2 |
| 352 | lst | 6.0 s | 48000/2 |
| 353 | lst | 5.9 s | 48000/2 |
| 354 | lst | 2.7 s | 48000/2 |
| 355 | lst | 2.7 s | 48000/2 |
| 361 | cpt | 7.7 s | 48000/2 |
| 362 | cpt | 9.8 s | 48000/2 |
| 376 | leg | 4.3 s | 48000/2 |
| 377 | leg | 3.0 s | 24000/1 |
| 378 | leg | 3.0 s | 24000/1 |
| 379 | leg | 4.3 s | 48000/2 |
| 380 | leg | 5.6 s | 48000/2 |

## 4. voice.afs

Layout (see afs.md 5): `index = 400*slot + 100*bank + 2*line` (+1 = ADX), JP slots 1-30, EN slots 32-61 (= JP + 31), announcer area 24800-25066.

### 4.1 Voice per character

`ID` = hex id in `vjXX`/`veXX` (JP/EN) directories. **Names are not known from audio**; ID order follows the
(unconfirmed) console roster. Minutes are total speech length. IDs 05, 13, 27 (and 0e, JP only) are non-speech/grunt banks (no or few lpb).

| slot JP/EN | ID | JP adx | JP lpb | JP min | EN adx | EN lpb | EN min | categories (JP) |
|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 / 32 | 01 | 97 | 97 | 2.5 | 79 | 79 | 3.3 | event 48, win 26, enter 23 |
| 2 / 33 | 02 | 120 | 120 | 3.0 | 115 | 115 | 3.7 | event 59, win 37, enter 24 |
| 3 / 34 | 03 | 105 | 105 | 2.2 | 104 | 104 | 3.3 | event 50, win 30, enter 25 |
| 4 / 35 | 04 | 109 | 109 | 2.4 | 110 | 110 | 3.5 | event 48, enter 32, win 29 |
| 5 / 36 | 05 | 126 | 126 | 1.5 | 126 | - | 1.5 | event 126 |
| 6 / 37 | 06 | 117 | 117 | 2.5 | 117 | 117 | 3.7 | event 60, win 35, enter 22 |
| 7 / 38 | 07 | 109 | 106 | 2.4 | 103 | 103 | 3.2 | event 69, win 20, enter 17, dmgs 1, others 1, atkl 1 |
| 8 / 39 | 08 | 61 | 61 | 2.4 | 76 | 76 | 2.9 | win 25, event 21, enter 15 |
| 9 / 40 | 09 | 76 | 76 | 2.0 | 74 | 74 | 2.9 | win 34, event 30, enter 12 |
| 10 / 41 | 0b | 106 | 105 | 2.8 | 98 | 97 | 4.0 | event 52, win 28, enter 25, others 1 |
| 11 / 42 | 0c | 98 | 98 | 3.4 | 137 | 137 | 3.4 | event 53, win 29, enter 16 |
| 12 / 43 | 0d | 134 | 124 | 3.6 | 132 | 122 | 3.9 | event 71, win 31, enter 22, others 8, words 2 |
| 13 / 44 | 0e | 170 | 170 | 1.8 | - | - | - | event 93, atks 27, enter 24, atkm 10, dmgs 6, dmgm 6, dmgt 2, dmgl 1, laugh 1 |
| 14 / 45 | 0f | 87 | 87 | 3.1 | 89 | 86 | 3.9 | event 37, enter 26, win 24 |
| 15 / 46 | 11 | 79 | 79 | 3.5 | 98 | 98 | 4.2 | event 34, win 25, enter 20 |
| 16 / 47 | 12 | 116 | 116 | 3.5 | 107 | 107 | 4.7 | event 64, win 29, enter 23 |
| 17 / 48 | 13 | 126 | 0 | 2.0 | 126 | - | 2.0 | at 116, wr 9, ya 1 |
| 18 / 49 | 14 | 111 | 111 | 3.8 | 105 | 105 | 5.2 | event 59, win 29, enter 23 |
| 19 / 50 | 15 | 127 | 127 | 3.6 | 112 | 112 | 5.0 | event 68, win 34, enter 25 |
| 20 / 51 | 16 | 99 | 99 | 3.9 | 122 | 122 | 4.0 | win 39, enter 32, event 28 |
| 21 / 52 | 17 | 119 | 116 | 3.0 | 120 | 120 | 4.0 | event 59, win 34, enter 26 |
| 22 / 53 | 1a | 138 | 138 | 3.7 | 116 | 116 | 4.3 | event 77, win 35, enter 26 |
| 23 / 54 | 1e | 89 | 68 | 3.0 | 90 | 90 | 3.7 | event 41, win 36, enter 12 |
| 24 / 55 | 22 | 77 | 72 | 2.9 | 77 | 77 | 3.5 | event 26, win 25, enter 21, placeholder name 5 |
| 25 / 56 | 23 | 102 | 102 | 5.0 | 138 | 138 | 5.9 | event 60, win 26, enter 16 |
| 26 / 57 | 24 | 109 | 109 | 6.0 | 109 | 109 | 7.4 | event 57, win 30, enter 22 |
| 27 / 58 | 25 | 103 | 103 | 3.1 | 89 | 89 | 3.8 | event 62, win 26, enter 15 |
| 28 / 59 | 26 | 19 | 18 | 1.0 | 19 | 18 | 1.3 | win 10, enter 8, event 1 |
| 29 / 60 | 27 | 109 | 109 | 4.5 | 109 | - | 4.5 | atks 39, event 28, words 21, atkl 12, dmgs 6, dmgl 3 |
| 30 / 61 | 30 | 33 | 33 | 0.5 | 31 | 31 | 0.6 | event 33 |

Language banks: JP 3 071 adx / 2 901 lpb, EN 2 928 adx / 2 552 lpb. EN bank of ID `0e` does not exist.
Line categories: `enter` entrance (intro) lines, `win` victory quotes, `event` situational/versus lines (`event_NNNN_V`), `atks/atkm/atkl`
attack shouts (small/medium/large), `dmgs/dmgm/dmgl/dmgt` damage, `words`, `others`, `laugh`, `lose`; ID 13 uses `atNN/wrNN/yaNN`;
ID 05 uses plain numbers (`NNN.adx`, the same content as its Japanese `event` lines). [likely]

### 4.2 Narrator / announcer area (index 24 800-25 066; no lpb) [confirmed layout]

| group | idx | files | format | content |
|---|---|---:|---|---|
| `ve_nar_NNNN` | 24 800-24 907 (+ 4 at 24 908-24 911) | 87 | 24 kHz mono, 0.8-14 s (the 4 entries at 24 908-24 911 are 48 kHz, 2.0 s / 3.5 s, stored twice) | English announcer lines, numbered 0253-0401 and 0001-0002; transcript unknown [hypothesis: announcer/system callouts] |
| `vjXX/veXX_title_na` | 24 912-25 055 | 72 (+72 `title_so`) | 48 kHz mono, 2.0 s (`na`) / 3.5 s (`so`; some 3.0-5.0 s) | per-character title/select calls: *name* call (na) and *title/epithet* call (so), JP and EN, 35 IDs incl. 60,64,68,6c,70,74,78,7c |
| `jgl_lstNNN_m` | 25 056-25 066 | 11 | 24 kHz mono, 2.7-6 s | voice stingers matching the 11 `lst` jingles (345-355) |

`title_na`/`title_so` meanings are [hypothesis] ("na" = name, "so" = ?; lengths 2.0 s vs 3.5 s).

## 5. se.afs [confirmed]

12 real sounds, 252 placeholders (see afs.md 6): event-scene ambience in four groups (entry 168, 74.5 s stereo; 174-176;
246; 252), five stage waterfall loops (258-262) and a floor-break sound (263). All 24 kHz ADX (259 mono slots incl.
dummies, 5 stereo), no loop flag (ambience is probably looped by game code).

## 6. movie.afs [confirmed]

Empty stub (22 zero-size slots, name table beyond EOF); the arcade video data is not in this archive.

## 7. Regenerating

```
python3 -I tools/audio_inventory.py --bgm bgm.afs --voice voice.afs --se se.afs --movie movie.afs -o docs/data/audio_inventory.csv
python3 -I tools/afs.py extract voice.afs OUT --index-prefix        # raw ADX/LPB files
python3 -I tools/adx2wav.py afs bgm.afs 3 -o bgm_003.wav               # decode one entry
```
