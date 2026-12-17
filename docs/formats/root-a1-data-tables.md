# root.olk sub-archive #1 — per-character command / AI / move-list tables

> **CORRECTION (read first).** Later analysis of the game executable (`../07-fighter-state-and-move-system.md` section 0, `../06-combat-logic.md`)
> shows that the "command records" described below are **CPU/AI script bytecode**, not a player input grammar: `INPUT(mask, frames)` means
> "the virtual pad holds this state for N frames", field `B` is an attack **range in millimetres** (not damage x100) and `A`/`C` are power/speed
> values. The container structure, slot mapping (`slot = char_id*8 + k`), localized move-list texts and the AI tables remain valid; interpretations of
> "start-up", "damage" and "recognition windows" in sections 5-7 below are superseded. Real move data lives in the `KH11` files (`root-a5.md`).
> The 30 command files of the roster are byte for byte the 30 chunks of the dongle's `CPUDATA.BIN`; the arcade loads them from here when it
> has no dongle data (`../02-executable-analysis.md` 5.1, [C]), and the character identities are known (§1.3).


Scope: the 264 non-empty slots of sub-archive 1 of `root.olk` (6 125 093 bytes, build stamp
2006-03-29, container format: `docs/formats/olnk.md`).
Parser: `tools/a1_parse.py` (100 % of all bytes accounted for, see §9). Exports: `docs/data/a1_*`.

Legend: **[C]** confirmed (verified on all/most files and by an independent cross-check),
**[L]** likely (consistent statistical evidence, no independent proof), **[H]** hypothesis.

## 1. What this archive is

**It is NOT frame/hit/collision data.** Sub-archive 1 holds, for each of **33 playable character slots**,

1. one **command file** ("cmd_XX_*"): the table of every input command of the character
   (name, required button/direction sequence with frame windows, a few per-command attributes) plus the
   CPU/AI parameter tables that are keyed by the same command indices; and
2. seven **localized move-list text files** (the in-game command list: input string, move name, hit levels, icons),
   one per language.

Animations, hitboxes, real frame data and damage resolution therefore live elsewhere (other archives / the EE
executable). What *is* here is still very valuable for a remake: complete input grammar per character, move names in
7 languages, per-command damage-like value, start-up frame, hit height, stance requirements, and the AI tuning.

### 1.1 Slot → character mapping [C]

```
slot = char_id * 8 + k          (char_id = slot // 8, decimal; the "cmd_XX_" names use the same id in hex)
k == 0       command file   (7-section container, §3)
k == 1..7    text file      language id = {1:0, 2:1, 3:4, 4:6, 5:3, 6:5, 7:7}[k]   (header u32 confirms it in all 231 files)
```

33 characters are present: char_id = 1-9, 11-15, 17-23, 26, 30, 34-42, 48 (slots 8, 16, …, 384). Missing ids
(10, 16, 24, 25, 27-29, 31-33, 43-47) are simply empty slots.
`cmd_XX` in the names is the id of the *template* the data was copied from (e.g. char 35 contains a few `cmd_01_…`
names, char 1's last name is `cmd_05_END_PROCESS`) — the id inside a name is not reliable, the slot is.

Language ids [C for 0,1,3,4,5,6 by content; L for 7]:

| id | slot k | language | encoding |
|----|--------|----------|----------|
| 0 | 1 | Japanese | 16-bit glyph codes (§5.2) + ASCII for icons |
| 1 | 2 | English  | ISO-8859-1 |
| 4 | 3 | French   | ISO-8859-1 (é à è ô …) |
| 6 | 4 | Italian  | ISO-8859-1 |
| 3 | 5 | German   | ISO-8859-1 (ß ä ö ü) |
| 5 | 6 | Spanish  | ISO-8859-1 |
| 7 | 7 | probably Chinese (Traditional), possibly Korean [L] | 16-bit glyph codes (same scheme as ja). 301 of its 670 distinct glyph codes also occur in the ja files and names are shorter (avg 5.95 glyphs vs 7.3 for ja katakana) → favours Chinese; no hangul-like code block was identified |

(Order of the languages in the slot sequence is 0,1,4,6,3,5,7 = ja, en, fr, it, de, es, x7.)

### 1.2 File families and sizes [C]

| family | files | sizes | notes |
|--------|-------|-------|-------|
| command file, standard (v2) | 29 | 84 KB-166 KB | 7 sections, §3 |
| command file, "legacy" layout | 4 (slots 296, 320, 328, 336 = char 37, 40, 41, 42) | 51 KB-88 KB | same sections 0/1/6 but different 2-5, §4 |
| text file, full | 206 (= 7 x 33 - 25) | 3.2 KB-18 KB | §5 |
| text file, empty placeholder | 25 (chars 37, 39, 40, 41, 42: languages 4, 6, 3, 5, 7) | 4133 B each (cmd 825 strings, all empty) | the char only has ja+en text |

Per-file stamps in the olnk directory are monotonically increasing in char order (0x442ab3a2 … a4, 1 s ticks):
the archive was written in one batch run by a build tool on 2006-03-29.

### 1.3 The 33 characters

Names of the characters are *not stored* in this archive. "Cue" = distinctive stance/move names from the English text
(`docs/data/a1_characters.csv`). **Identities [C]**: the a1 command files are byte-identical to the 30 chunks of the dongle's
`CPUDATA.BIN`, whose chunk -> char id table (B03 `0x4c2680`, `02-executable-analysis.md` 5.1) lists exactly the 30 fighter ids
of the roster; the names are the roster's (`04-content-tables.md` 2.2.1, `remake/engine/roster.gd`). The column "CPUDATA" is the
dongle chunk. Chars 40-42 (0x28-0x2a) have no roster row and no chunk: `FUN_001d5fa8` [B03] knows them only as resource
remaps (0x28 -> 0x54, 0x29 -> 0x46, 0x2a -> 0x17), so the arcade never loads their files [L]. Earlier guesses in the
identity column (e.g. "char 8 Astaroth-like", "char 36 Nergal-class") are superseded (`../README.md` register).

| char_id (hex) | cmd slot | #cmd | #move-list rows (en) | cue | identity [C] | CPUDATA |
|---|---|---|---|---|---|---|
| 1 (01) | 8 | 287 | 167 | stances Mist / Relic / Half Moon Death / Full Moon Death, "Samurai Tackle" | Mitsurugi | 6 |
| 2 (02) | 16 | 218 | 114 | "Twin Fang Thrust" | Seong Mi-na | 19 |
| 3 (03) | 24 | 489 | 226 | Possession / Reverse Mill / Stalker | Taki | 7 |
| 4 (04) | 32 | 335 | 185 | Right Outer / Left Inner / "Mark of the Dragon" | Maxi | 18 |
| 5 (05) | 40 | 435 | 240 | Blind Stance, Mantis Crawl, Freak Roll, Caliostro Rush | Voldo | 11 |
| 6 (06) | 48 | 317 | 147 | Guardian / Temperance Strike | Sophitia | 21 |
| 7 (07) | 56 | 319 | 171 | Chief Hold / Side Hold / Base Hold | Siegfried | 13 |
| 8 (08) | 64 | 225 | 109 | "Typhoon Hammer" | Rock | 24 |
| 9 (09) | 72 | 146 | 79 | text empty (placeholder strings) | Hwang | 3 |
| 11 (0b) | 88 | 380 | 231 | Whip, Serpent's Embrace | Ivy | 8 |
| 12 (0c) | 96 | 323 | 146 | "Bo Rush", Heaven Monument | Kilik | 15 |
| 13 (0d) | 104 | 253 | 152 | "Beautiful Rhythm", Hou Lee | Xianghua | 17 |
| 14 (0e) | 112 | 205 | 112 | "Refrain Axe" | Lizardman | 26 |
| 15 (0f) | 120 | 474 | 247 | Sword Pogo, Deathcopter, Dragonfly | Yoshimitsu | 25 |
| 17 (11) | 136 | 227 | 127 | Night Side Stance | Nightmare | 14 |
| 18 (12) | 144 | 313 | 152 | "Annihilation" | Astaroth | 10 |
| 19, 20 (13, 14) | 152, 160 | 221, 230 | 140 / 140 | identical text ("Soul Swing", Dread Charge) | Inferno (19) / Cervantes (20) | 27 / 22 |
| 21 (15) | 168 | 259 | 140 | "Attack au Fer", Vurkolak Envelopment | Raphael | 12 |
| 22 (16) | 176 | 316 | 161 | "Swift Espada", Wind Sault | Talim | 16 |
| 23 (17) | 184 | 301 | 138 | "Slide Flow" (same name as char 6's first move) | Cassandra | 9 |
| 26 (1a) | 208 | 227 | 141 | Crane, Crane Swoop | Yun-seong | 20 |
| 30 (1e) | 240 | 160 | 79 | text empty | Li Long | 4 |
| 34 (22) | 272 | 192 | 107 | "Petal Slash", "Sakura Air Combo" | Setsuka | 2 |
| 35 (23) | 280 | 220 | 119 | Rumbling Robin, Hovering Lark | Tira | 1 |
| 36 (24) | 288 | 183 | 109 | "Twin Blades of Shamash", stance text contains "Nergal" | Zasalamel | 0 |
| 37 (25) | 296 | 245 | 165 | **char-1 text/names**, legacy layout (§4) | Olcadan | 23 |
| 38 (26) | 304 | 211 | 113 | "Grim Ripper of Shamash" | Abyss | 28 |
| 39-42 (27-2a) | 312, 320, 328, 336 | 132, 161, 128, **22** | 165 each | **char-1 text/names**; cmd count shrinks 132→22; 40-42 legacy layout | Night Terror (39); 40-42 not in the roster, unused [L] | 29 / - / - / - |
| 48 (30) | 384 | 232 | 106 | text empty | Amy | 5 |

## 2. Conventions

All little-endian. `dword` = u32; a *section* is a byte range of a file. "Pad" = verified-zero alignment bytes.
Time unit for all frame counts: 1 tick = 1/60 s (cross-check §8).

## 3. Command file ("cmd") — standard layout

### 3.1 Container

```
0x00 u32 n = 7
0x04 u32 off[0..7]    off[7] = file size ; off[0] = 0x30 ; sections = [off[i], off[i+1])
..   zero pad up to off[0]
```
Sections (sizes for char 1 / generally):

| # | content | size | § | game's name [C] | brain field (B03 setup) [C code] |
|---|---------|------|---|---|---|
| 0 | command records (variable length) | 13 KB-46 KB | 3.3 | `CPUメインデータ` (CPU main data) | `+0x828` = base, `+0x1438` = size / 4 (`FUN_00235280`), `+0x840` = 1 |
| 1 | command name/index table | 8 + 48 x ncmd (+8 zero pad) | 3.2 | `コマンド名` (command names) | `+0x40` = entries (chunk + 4), `+0x10a8` = the first dword (`FUN_00235320`) |
| 2 | situation -> tactic table | 2320 | 3.5 | `局面データ` (situation data) | `+0x28` (`FUN_00235380`) |
| 3 | per-command class u16[ncmd] (+pad to 16) | 2*ncmd | 3.4 | - | never read |
| 4 | AI weight/condition tables | 55552 (7 x or 14 x 496 rows) | 3.6 | `コマンド頻度` (command frequency) | `+0x3c` (`FUN_00235460`) |
| 5 | 15 generic AI tables (identical in 29 of 33 files) | 34880 | 3.7 | `SP局面データ2` (SP situation data 2) | `+0x2c` (`FUN_002353c0`) |
| 6 | 8 command pools | 496 | 3.8 | - | never read |

ncmd = number of commands = 22..489 (`a1_characters.csv`).
The names are the debug labels the game passes to `sc3_container_chunk` / `FUN_001a5ca8` (Shift-JIS strings at B03 0x4cfc30 .. 0x4cfc98,
`CPUメインデータ(SIZE)` / `(ADDR)` for section 0); the brain is `0x44bd28 + side x 0x1ad8` [B03] (`../07-fighter-state-and-move-system.md` 1.6).
B03 reads the file pointer (`fighter+0x3de0`) in these section readers only, so **the game never reads sections 3 and 6**
[C code, 2026-11-26] (`../07-fighter-state-and-move-system.md` 1.6).

### 3.2 Section 1 — command table [C]

```
+0 u32 count (= ncmd)      +4 u32 0
+8 entry[count], 0x30 bytes each:
   +0x00 char[0x20]  name, NUL padded            "cmd_01_A", "cmd_01_44B_HLD_6B", "cmd_01_RUN4B_B_D" ...
   +0x20 u8   type          attack flags, see 3.3.4  (copy of record ATTR low byte)
   +0x21 u8   sub           hit-level bits (copy of ATTR high byte)
   +0x22 u8   7             constant 7 (class tag of the ATTR dword; 0 only for 3 entries)
   +0x23 u8   0
   +0x24 u32  value         low 16 bits = record.B (the range in mm, 3.3.3); high 16 bits = required-state bit field
   +0x28 u16  stance_id     id of the stance the command belongs to (0 = none; 8 = Iai, 9 = Mist (KASUMI) for char 1; 37 distinct values)
   +0x2a u8   A             = record.A; the picker's rank (tactic 0x10 keeps the highest)
   +0x2b u8   C             = record.C; the frames the command needs (the picker's frame limit)
   +0x2c u16  next_idx      = entry index + 1;  0 for the last entry
   +0x2e u16  next_off4     byte offset of the END of this command's record in section 0, divided by 4;  0 for last entry
```
Record *j* of section 0 spans `[next_off4[j-1]*4, next_off4[j]*4)` (record 0 starts at 0, the last record ends at the
section end). Verified: all 8386 records tile section 0 exactly and each starts with the id dword `0x0008_jjjj`.
The entry fields type/sub/value/A/C duplicate the record (verified for all 8386; differences only in `value` high bits,
which exist only here).

`value >> 16` bit field [C, from names]: bit0 crouching (`crh*`, `crst*`: 351+190 cmds), bit1 running (`RUN*`: 1861 cmds),
bit2 standing turn (`sttr*`), bit3 crouch turn (`crtr*`), bits 6-9 only for four char-13 commands
(`MAE/BACK + AOMUKE/UTSUBUSE_AB` = knocked-down front/back, face-up/face-down).
**How the CPU picker reads the entry** [C code, B03, 2026-11-25; `../07-fighter-state-and-move-system.md` 1.10]: `value`'s low
half is compared with the distance (mm), the high half with the fighter's state mask from its sensors (crouch -> bit 0, run ->
bit 1, turned -> bits 2 / 3, lying -> bits 0 + 6 / 8 and 0 + 7 / 9; a command with 0 only in a standing state), `stance_id` with
the fighter's stance (value 3); `A` ranks the commands for tactic 0x10 and `C` must not exceed the frames at hand where the
tactic limits them (`A` / `C` are the AI's power / speed values, see the correction above; their medians still look like
start-up frames, 3.3.3).
The name grammar (all tokens confirmed by 1001/1007 matching input masks, §3.3.2):
`[state prefix]` (RUN, crh, crst, sttr, crtr, GJ = G + 7/8/9, i.e. guard-jump inputs) + digits (numpad direction; `44`, `66` = double tap)
+ buttons `A B K G` + suffixes `_HLD` (hold), `_D` (delay), `_B`/`_A` (follow-up button), `_COMBO`, `_RENKEI`,
`_RAND`, `_CHECK`, `_WAZAHYOU` (技表 = move-list-display variant), `_SEMUKE`, `_SENKOU` ("first strike"), stance words
(KASUMI = Mist, IAI, YOKOENGETU = half moon, TATEENGETU …).

### 3.3 Section 0 — command records [C layout / L semantics]

A record is a stream of dwords. A dword is `class<<16 | value` ("tagged dword"); classes seen:

| class | meaning |
|---|---|
| 0 (or 0xFFFF for negative i32) | DATA — plain 32-bit value |
| 1 | INPUT — value = input mask (3.3.2); **next dword is DATA = window in frames** |
| 2, 4 | header flags (observed only in the header and a few sub-blocks) |
| 5 | OP — value = opcode; `5` = END |
| 6 | REF — command reference (index into the same command table) |
| 7 | ATTR — `type | sub<<8` |
| 8 | ID — record index |

#### 3.3.1 Fixed prefix

```
dword  0x0008_jjjj          ID: record index j (== command index)                          [C]
dword  0x0005_0001          header flag (OP-class 1)
dword  0x0004_0001
(dword 0x0002_0001)         only present for commands with a follow-up press (A_A, B_B_HLD, 44B_B ...)  [C]
dword  0x0002_0003
dword  0x0004_0002          terminates the header (parser: read until this dword)
u32    A                    "start-up frames" (0 for non-attacks)
u32    B                    "damage-like value" (units of 0.01)
u32    C                    second frame-like value (see 3.3.3)
dword  ATTR = 0x0007_(sub<<8|type)      (0 in *_RAND records)
```
Header variants observed (as u16 pairs (value, class) in file order): 6679 x `(1,5)(1,4)(3,2)(2,4)`, 1696 x with an extra `(1,2)` before
`(3,2)`, 8 records with only `(1,5)(2,4)` (chars 37-42), 3 with `(0,0)` instead of the 2nd pair. (Words printed as value,class for the
dwords above are therefore `0x0005_0001` = pair (1,5) etc.) Meaning of the header dwords [H]:
probably default input-buffer/tolerance windows (5, 4, 2, 4 frames); the extra dword appears exactly when the record
contains more than one button press.

#### 3.3.2 INPUT tokens [C]

`mask` (u16): **bit i (1..9) = numpad direction i held** (bit1 = 1 down-back … bit5 = neutral stick, bit9 = 9),
**bit 10 = A, bit 11 = B, bit 12 = K, bit 13 = G**, bit 0 = "no input / release" marker (mask 0x0001, used as sentinel steps).
Examples (all verified against the names):

| name | steps (mask:frames) |
|---|---|
| `cmd_01_A` | `.:1  A:1  .:1`  (release, press A, release) |
| `1A` | `.:1  1A(0x0402):1  .:1` |
| `6A` | `.:1  6A(0x0440):1  .:1` |
| `44A` | `.:1  4(0x0010):1  .:1  4A(0x0410):1  .:1` |
| `A_A` | `.:1  A:1  .:5  A:1  .:1`  (second press must come within 5 frames) |
| `44A_HLD` | `... 4A(0x0410):30 ...` (hold 30 frames) |
| `RUN4A` | `4(0x0010):1  4A(0x0410):1 ...` (first step = state direction) |
| `AG` | `.:1  A+G(0x2400):1 .:1` |

Verified: for 1001 of 1007 single-step names `[1-9]?[ABKG]+` the (last) INPUT mask equals
`(1<<digit) | buttons<<10`. Window values: 1 (23 265 uses), 3, 10, 2, 30, 20, 5 … ; `_HLD` hold windows cluster at 30
(0.5 s) [C]; `_D` (delay) at 30 too.

#### 3.3.3 A, B, C and ATTR [L]

* **A** (u8 range 0-75): median per move class — A 14, 2A 14, B 16, K 14, 2K 14, 3A 22, 1A 28, 66A 32, throw `AG`/`BG` 55-60.
  Matches typical SC start-up frames at 60 fps → **start-up (first active frame)**. [L]
* **B** (value, 0..~8000): A 1800, B 1890, K 1700, 66A 3000, throws `AG`/`BG` exactly 1300 in every character
  (median over 29 chars). Plausible "damage ×100" / AI power rating [L]. `2000` is a default for non-attack commands.
* **C**: close to A (A 12 → C 10; median C: A 12, B 15, K 12, 66A 20), meaning unknown (active/cancel frames?) [H].
* **ATTR.sub** (hit-height bit mask): `0x02` high, `0x04` mid, `0x08` low, `0x10` = extra "heavy/special" bit
  (0x14 = mid+, 0x18 = low+ are the two most common values), `0x20` throw (`AG`/`BG` = 0x22), `0x01` special.
  **Cross-check against the text files** (hit code of the same move, joined via the input string; 714 plain rows):
  sub 0x02 → text 0x01 (high) 206/212; 0x04 → 0x11 (mid) 230/236; 0x14 → mid 108/111; 0x18 → 0x29 (low) 95/97;
  0x08 → low 19/21; 0x01 → 0x21 (special mid) 18/19; (earlier run) 0x22 → 0x34 (throw) 56/56. [C]
* **ATTR.type** (u8): 0x01 (5400 cmds), 0x83 (1453), 0xC7 (756), 0x81, 0x87, 0xC3, 0xC1 …: bit7 is set for 163/191 plain
  `A` commands (`A`,`1A`…`6A`), 3/194 `B`, 51/194 `K` → "horizontal-type attack" flag [L]; other bits [H].
* `ATTR` may also occur inside bodies (sub-attributes of chained hits).

#### 3.3.4 Body: INPUT steps and mini-script ops [C layout / L semantics]

After ATTR comes the body: a token stream, tokenised unambiguously by class:

* `IN(mask, frames)` — 2 dwords.
* `END` = `0x0005_0005` — closes one alternative / one chain (a record usually has several `... END` groups).
* `OP2(REF cmd, 0, 0, x)` — 5 dwords ("after command *cmd*, within …": combo / link condition) [H]
* `OP3(value)` — 2 dwords (signed i32, e.g. -482 jump offset or a frame/angle constant) [H]
* `OP6(weight, cmd)` — 3 dwords. In `*_RAND` records this is a **weighted random choice: weight in %, target command index**
  [L] (e.g. char 35 `STAND_MAWASHI_RAND`: `OP6(40,9) OP6(30,33) OP6(80,102) …` → 9 = `RUN4_CHECK`, 33 = `3B_A`, …).
* stray `DATA`/`FLAG` dwords (class 0, 2, 4, 7, 8 dwords between ops, e.g. `0x0004_0004`, sub-ATTRs) — kept as tokens.
* An odd number of dwords after the last END is padded with one zero dword (records are 8-byte multiples).

`*_COMBO` / `*_RENKEI` records add the link conditions after the plain step list; `*_RAND` records have ATTR = 0
and consist of OP6 lists followed by INPUT groups (probably the CPU-only input macros).
Total: 8386 records, 0 unexplained dwords; re-serialising the token list reproduces every record bit-exactly
(checked in the parser).

### 3.4 Section 3 — per-command class [L]

`u16 class[ncmd]`, padded to 16 B. Distribution (29 files): 0 (6565), 1 (594), 13 (311), 6 (106), 7 (61), 14 (55), 2/3/4 (33 each), …
`1` = the A+G / B+G **throws** (`AG`, `BG`, `214BG` …, 28 of 29 chars), `13` = turn-around moves (`sttr*`, `crtr*`, `Back_BK`),
`2`, `3`, `4` = right-side, left-side, back throw (`BG_R`, `AG_L`, `BTHROW_WAZAHYOU` …), `7` = `SLIDING`,
`5`/`9` = `2AG`/`2BG`. Missing (size 0) in legacy files. B03 never reads this section (3.1).

### 3.5 Section 2 — situation -> tactic table [C layout / C code semantics of key and action]

**Key and action** [C code, B03, 2026-11-25]: `key` is a *situation key* 1..0x83 of `sc3_ai_event_query` (B03 0x242428) and
`action` a *tactic number* 1..0x45 started by `FUN_00243a90` (`../07-fighter-state-and-move-system.md` 1.6, `../06-combat-logic.md`
9.3 / 9.4). The keys 5..131 seen below are therefore situations, not command indices, and action 69 is tactic 0x45. The older
readings in this section ("key = command index [L]", "actions look like direction digits [H]") are superseded.

```
+0x00 u16[8]: 0,0,0,0, n_used, 7, 0,0         n_used = number of used records (108 in all standard files)
+0x10 record[128], 18 bytes each:
      u16 key                       = command index (all keys in 5..131 = the base A/B/K/direction commands)  [L]
      { u8 action, u8 weight } x 8  zero terminated; weights are percentages (10, 20, 30, 40, 50, 90, 100)
```
Per-record weight sums vary (100-150, not normalised). `action` takes values 1-60 and 69 (a small action vocabulary; for
many records the actions 2,3,7,8,9 … look like direction digits) [H]. Section 2 falls into 7 distinct variants
(by md5; char ids): {1,5,17,21,36,38}, {2}, {3,13,22}, {4,6,9,12,14,15,19,20,23,26,30,34,35,48}, {7,8,11,18,39}, {40,41}, {42} — an AI archetype per character (rushdown / zoning / …) [H]. It is *not* equal to any of the 15 generic tables.
Section 2 is empty (size 0) in char 37.

### 3.6 Section 4 — per-command AI weights [C layout / H semantics]

Standard (`rows8`): 55552 B = **14 blocks x 496 rows x {u16 weight, u16 0, u32 tactic mask}** [C code, B03, 2026-11-25;
`../07-fighter-state-and-move-system.md` 1.10]. The CPU picker draws the command by the weights of block `brain+0x884` (the second
level's copy, 0 .. 12) after keeping the commands whose tactic mask in block `brain+0x1604` (the second level, 0 .. 6) has the
running action's bit (bit a - 1 for action a = 1 .. 0x1c, bit 0 for 0x1d).
Legacy (`cells4`, char 37): 13888 B = 7 blocks x 496 x {u16, u16}.
Row index = **command index** (496 > the maximum ncmd 489; for each char the last non-zero row is 4-32 rows below
ncmd; rows 5..131 non-zero for 90 % vs 23 % elsewhere; checked on 6 characters). Evidence for the layout: char 1 block 0,
row 5 (`cmd_01_A`) = (10, 0x148), row 6 (`1A`) = (0, 0x100022), row 36/37 (`AG`/`BG`) = (5, 0x2); `weight` ramps up with
the block number (A: 10 → 10 → 50 in blocks 0 / 3 / 6; `AG` 5/10/50) → blocks = **AI levels** (the second level 0 .. 6 and
`+0x884` 0 .. 12; most chars populate blocks 0-6 only; chars 1, 5, 18, 20, 22, 23 also fill blocks 7+) [L]. The earlier reading
of the second word as a direction / distance mask is superseded: it is the tactic mask (`../README.md` corrections).

### 3.7 Section 5 — generic AI tables (standard layout)

`u32 n=15; u32 off[16]` (nested, 16-byte aligned, off[0] = 0x50) → **15 sub-tables of 2320 bytes in the exact format of
section 2** (108 used records each, header `0,0,0,0,108,7,0,0`). The whole section is **byte-identical in 29 of 33 files**
(md5 0fcaf7…; the other 4 files are legacy: chars 40-42 share one 9936-byte variant, char 37 another); it is global data stored per character: 15 AI "personality" tables [L]. Exported: `a1_ai_level_tables.json`.

### 3.8 Section 6 — command pools [C layout / L semantics]

`u32 n=8; u32 off[9]`, each list: `u32 count; { u16 flag, u16 cmd } x count`, padded to 16 B. Lists have counts
25, 30, 11, 5, 13, 3, 4, 2 in every standard file. Content for char 1: list 0 = A-button commands (`3A 2A 1A 4A 44A A_A …` and
`RUN2A RUN3A`), list 1 = B commands, list 2 = K commands, list 3 = throws/guards/COMBO, list 4 = stance/crouch specials,
lists 5-7 = small special sets. `flag` is 0 for plain entries; non-zero flags (0xe3-0xe8, 0xec, 0xed) only occur on `RUN*`,
stance and `*_SENKOU` entries [L]. They look like move pools per button class, but B03 never reads this section (3.1): the
computer players draw their commands from section 4 alone (`../07-fighter-state-and-move-system.md` 1.10 - 1.13). Exported:
`a1_move_pools.json`.

## 4. Command file — legacy layout (chars 37, 40, 41, 42; slots 296, 320, 328, 336) [C layout]

Char 37 is Olcadan (the dongle's small chunk 23, 51,936 B); chars 40-42 are not loaded by the arcade [L] (§1.3).

Sections 0, 1, 6 are identical in format; sections 2-5 differ:

| slot | sec2 | sec3 | sec4 | sec5 |
|---|---|---|---|---|
| 296 (char 37) | empty | empty | `cells4` 13888 B | nested n=25: [0] header (u32 0xf5 = ncmd), [1] 672 B pool (NUL-separated hit-level / button letter codes: `M`, `U`, `L`, `S`, `T`, `UG` … then `K P B D G I`), [2..6] u16 offset tables (per command), [22] 3040 B ASCII/glyph move notation pool (`[1A]`, `[44A]`, `[2(8)B+K];$r120or [63214A]` …), [23],[24] u16 offsets (per command) |
| 320/328/336 (chars 40-42) | 2320 (standard) | empty | `rows8` | nested n=12: [0] 16 B (`03 01 …`), [1] 4032 B **Shift-JIS (cp932) move-name pool** (611 strings: e.g. `ジーナラックキック`), [2..9] 8 x 528 B u16 offset tables, [10] 1392 B Shift-JIS descriptor pool (110 strings: `相手に近づいて`, `居合中` (during Iai), `霞中` (during Mist), `弧月中` …), [11] u16 offsets into pool [10] |

These files embed the *authoring-time* (Japanese, pre-localisation) move-list data directly; in the standard layout the same
information lives in the per-language text files (§5). Decoded pools: `docs/data/a1_char25|28|29|2a_sec5_legacy_pools.json`.
Interpretation of tables 2-9 [H]: lookup tables from command index to pool offsets (name, description, notation).

## 5. Text file (move list) [C]

### 5.1 Container

```
+0     u32 language id
+4     u32 n_strings
+8     u32 offset[n_strings]     byte offsets relative to base = 8 + 4*n ; offset[0] = 0 ; strictly non-decreasing
base   strings, each NUL terminated, back to back, file ends right after the last NUL
```
No padding anywhere. Empty placeholder files have n = 825 strings each of length 1 (NUL only).

### 5.2 Records

Strings come in groups of **5 fields per move-list row** (n_strings % 5 == 0 in all files except char 11 where the final row has
4 fields, n = 1154):

| # | field | content |
|---|---|---|
| 0 | input / condition text | `$Q24/$Q33/` etc. (icon tokens), may contain prose ("While Crouching $Q33/", "During Relic $Q46/+$Q47/ (Long)") and `\n` |
| 1 | move name | localized |
| 2 | hit levels | one byte per hit (binary, NUL terminated): `0x01` high (1402), `0x11` mid (3687), `0x21` special-mid (61), `0x29` low (839), `0x19` (93), `0x2b` (25), `0x49` (10), `0x34` throw (214); empty for taunt/stance changes. Language independent except the first row of some chars |
| 3 | icons | property icon codes `8k+1`: 0x39, 0x41, 0x49, 0x51 (feint?), 0x59, 0x61 (stance transition `~Mist`), `0x0a` separates several; empty = none |
| 4 | reading | ja only: kana reading of the name; empty in all other languages |

Row counts: 79 (placeholder chars) … 247; last three rows of nearly every char are named "Combo" (combo chains written as text).
Text rows are **not** index-linked to the commands of the cmd file (counts differ, e.g. char 1: 167 rows vs 287 commands);
join through the input string (`$Q` → name grammar) if needed.

Icon tokens in field 0 [C]: `$Q24/..$Q32/` = direction 1..9 (digit 5 unused), `$Q33/ A`, `$Q34/ B`, `$Q35/ K`, `$Q36/ G`,
`$Q37/..$Q45/` = held direction 1..9 (e.g. `$Q29/$Q42/` = 6 then hold-6 = dash), `$Q46/ $Q47/ $Q48/` = held A / B / K, `$Q49/` (5x, unknown),
`+` simultaneous, space = next step, `<s…s>` small text, `or`. Examples: Wind Hole Upper = `$Q29/$Q34/$Q31/` = 6B+8 (matches
direction numbering); Forced Prayer Divide ~Mist = `$Q34/ $Q47/` = B, hold B.

### 5.3 Glyph-coded text (languages 0 and 7) [C]

Strings are a mix of single ASCII bytes (< 0x80: icon tokens, digits, punctuation, spaces) and **16-bit big-endian codes
with lead byte 0x88-0xE1; the low 3 bits of the second byte are always 111** (0 violations in 93 406 two-byte codes).
`code >> 3` names a glyph of the a2 font atlas (slot 17 ja, 18 Korean; its cell by `FUN_0013a0d8`'s rule,
`05-rendering-audio-ui.md` 4.3) [C], so the text can be drawn from the atlas; the kana are also mapped to Unicode, the kanji not yet
(`04-content-tables.md` 4.2). ja: 1070 distinct codes in names, lead bytes 0x88/0x8A/0x90/0x91 (names), 0x98-0x9D (also used by the reading field → probably kana),
x7: 670. The same table is used for the in-file Japanese in the legacy command files (`\x96g\x8c?…` in section 5 pool [22]).
Western languages use ISO-8859-1 bytes (0xDF, 0xE0-0xFC seen).

## 6. How the pieces refer to each other

```
name table (sec1)  --next_off4-->  record (sec0)         one record per command, same index
command index  -> sec3 (class), sec4 row (14 blocks), sec2 key (AI follow-ups), sec6 lists (pools), OP2/OP6 REF operands
text file rows  -- (by input string only) -->  commands
```

## 7. What a remake needs from this archive

* Input grammar: per character, per command a list of `IN(mask, window)` steps (directions, buttons, hold/delay windows).
* Move list UI: 7 languages x 33 characters, input strings with icon tokens, hit levels, icon flags.
* Per-command hit height (`sub`), the AI's power `A`, range `B` and speed `C`, required body state (`value>>16`).
* CPU AI: tables of §3.5-§3.8, read by the engine's own code (`../07-fighter-state-and-move-system.md` 1.6 - 1.10).

## 8. Cross-checks against Soul Calibur facts

| check | result |
|---|---|
| number of characters | 33 slots: ≈ 24 distinct localised movesets + 3 empty-text slots (9, 30, 48) + 5 clones of char 1's text (37, 39-42) + 1 duplicate (19 = 20); no public roster count to compare against |
| build date vs release | archive stamp 2006-03-29; Arcade Edition release 2006-04-03 (web: arcade-history/fansites) ✓ |
| language support (arcade: JP/EN + localizations) | 7 text slots = ja, en, fr, it, de, es + one CJK language ✓ |
| start-up frames at 60 fps | A-moves median 14, horizontal-kick 2K 14, vertical B 16, dash attacks 32, throws 55-60: within the normal SC range (i12-i16 mids/highs, slow throws) ✓ |
| damage numbers | `B` for horizontal 1800, vertical 1890, kick 1700, throw A+G/B+G 1300 for *all* characters (= standard throw damage), dash attacks 2300-3000 ✓ plausible (units 0.01) |
| hit height | `sub` bits vs text hit codes: 69/69 low, 153/~160 mid, 56/56 throw ✓ |
| input buffer | hold-commands use 30 frames, double-tap windows 5-10 frames ✓ (0.5 s) |
| "Combo" rows | the last 2-4 rows of most localised move lists are literally named `Combo` (combo chains as text) ✓ |

## 9. Parser and coverage

`tools/a1_parse.py` (`python3 -I tools/a1_parse.py --olk root.olk [--archive 1] [--dump-json f] [--export-dir docs/data]`, or `--dir <extracted NNNN.bin>`).
Result on the real archive: **264 files, 33 characters, 6 125 093 bytes: 6 122 105 decoded + 2 988 verified-zero padding + 0 unexplained
(100.000 %)**; 8386 command records tokenised with 0 unknown dwords and bit-exact round trip; 0 files with problems.
(Only *structurally* decoded; the legacy section-5 sub-tables and section-4 are typed arrays whose field semantics are
hypotheses.)

Exports in `docs/data/`: `a1_characters.csv`, `a1_commands.csv` (8386 rows: name, type, sub, value, stance, A, C, class, token string),
`a1_movelist_en.csv` (4923 rows incl. ascii input), `a1_movelist_names_all_langs.csv`, `a1_ai_level_tables.json`, `a1_move_pools.json`,
`a1_charNN_sec5_legacy_pools.json`.

## 10. Open questions

1. Semantics of the `OP2`/`OP3` opcodes and the header dwords (combo link conditions vs. frame offsets); `ATTR.type` low bits; `C`.
2. ~~`action` vocabulary of the AI tables~~ **answered**: tactic numbers 1..0x45, keys = situation keys 1..0x83 (§3.5). ~~the 32-bit
   `flags` of section 4~~ **answered**: the tactic mask (§3.6). Open: which of the 14 blocks the second level's copy `+0x884`
   reaches past 6, and how the legacy `cells4` rows of char 37 are read.
3. ~~Glyph code → atlas cell~~ answered (`05` 4.3); open: the kanji part of the glyph code → Unicode (`04` 4.2) and language 7's identity.
4. Why chars 3 / 5 / 15 / 11 have 380-489 commands (stance sub-moves). The char-1 clones: 37 Olcadan, 39 Night Terror, 40-42 unused (§1.3).
5. ~~Character identities~~ **answered** by the CPUDATA chunk table (§1.3, [C]).

## 11. Requests for docs/formats/olnk.md

None. (`olnk.md` records the per-file `stamp` as the source file's build time and the empty slots as reserved indices; in
this archive slot = char_id*8 + k.)
