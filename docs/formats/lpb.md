# LPB - lip-sync files (`*.lpb`, magic `lpb\0`)

Found only in `voice.afs`: 5 453 files (2 901 Japanese `cv_jpXX`, 2 552 English `cv_usXX`), total ~6.1 MB. Each lpb sits at
the **even TOC index directly before its voice ADX** (`lpb = adx_index - 1`, see [afs.md](afs.md) section 5). Parser/validator:
`tools/lpb.py`. Confidence tags: **[confirmed]** (verified on all 5 453 files or statistically on the audio),
**[likely]**, **[hypothesis]**.

**Summary:** an LPB is a *60 Hz timeline of mouth shapes* for the character's face: one 14-byte record per video frame
(1/60 s) holding a mouth-shape index (0-5, 5 = closed/silent), a flag byte and a 16-bit loudness/opening amount, preceded by a
0x94-byte header that carries the build date and the **subtitle text** (Shift-JIS) of the line.

## 1. Layout (little-endian) [confirmed]

```
0x00  'l' 'p' 'b' 0x00
0x04  u32  total file size                      == TOC size   (5 453/5 453)
0x08  u8   day         (1..31)
0x09  u8   month
0x0A  u16  year        (2005 / 2006)
0x0C  u8   second
0x0D  u8   minute
0x0E  u8   hour        (13..21)  -> build timestamp of the lip-sync analysis (dates 2005-04 .. 2005-09, 2006-01)
0x0F  u8   0
0x10  u32  0x00000102   version (constant, 258)      5 453/5 453
0x14  u32  frame_count N
0x18  u32  data offset = 0x94                          5 453/5 453
0x1C  u32  1                                           (always 1; probably number of text/track blocks)
0x20  u32  1                                           (always 1)
0x24..0x3F  zeros (28 bytes)
0x40  u16  0
0x42  u16  frame_count again                            5 453/5 453
0x44  char[0x50]  text, Shift-JIS (CP932), NUL terminated, zero padded to 0x94   (max seen length 78 < 80)
0x94  N x 14-byte frame records
```

`file_size == 0x94 + 14*N` for all 5 453 files. No trailer.

Hexdump (voice.afs index 424: an `enter` line of ID 01, 28 frames, text 参る！ "I'm coming!", built 2006-01-27 14:05:38):

```
00000000: 6c70 6200 1c02 0000 1b01 d607 2605 0e00  lpb.....  size=0x21c(540) day=27 month=1 year=2006 sec=38 min=5 hour=14
00000010: 0201 0000 1c00 0000 9400 0000 0100 0000  ver=0x102 | N=28 | data@0x94 | 1
00000020: 0100 0000 0000 0000 0000 0000 0000 0000  1 | zeros ...
00000040: 0000 1c00 8e51 82e9 8149 0000 0000 0000  u16=0 | u16=28 | "参る！" (8e51 82e9 8149)
00000090: 0000 0000 0413 31a5 0000 0000 0000 ffff  frame0 starts at 0x94: 04 13 | 31 a5 | 00 x6 | ff ff | (00 00 on next row)
000000a0: 0000 04ff 19cc 0000 0000 0000 ffff 0000  frame0 ends at 0xa1; frame1 = 04 ff | 19 cc | 00 x6 | ff ff | 00 00
```

Record = `shape=04 flag=13 level=0xa531 (LE bytes 31 a5) 00 00 00 00 00 00 ff ff 00 00`.

## 2. Frame record (14 bytes) [layout confirmed, semantics partly]

| Byte | Field | Values | Meaning |
|---|---|---|---|
| 0 | `shape` | 0, 1, 2, 3, 4, 5 | mouth/viseme class. **5 = closed/silence** [confirmed]; 0-4 = five open-mouth shapes [likely] |
| 1 | `flag` | 0xFF (74 %) or 0x13 (26 %) | unknown binary flag; occurs in runs of 1..>10 frames, mostly on shapes 0-3, almost never on 5 [hypothesis: lip-closure/consonant or "teeth" blend flag] |
| 2-3 | `level` | u16 LE, 0..65535 | **loudness / mouth-opening amount**; 0 means silence [confirmed] |
| 4-9 | zero | | always 0 (6 bytes) |
| 10-11 | `ff ff` | | constant |
| 12-13 | zero | | always 0 |

Column statistics over 658 096 records (all files): bytes 4-9, 12, 13 always 0; bytes 10, 11 always 0xFF; byte 0 distribution:
5: 157 992, 2: 121 748, 3: 112 770, 0: 111 763, 1: 91 696, 4: 62 127. The very last records of 92 % of files
(5 042 of 5 453) have `shape = 5`; 1 742 files also *start* with shape 5.

## 3. Relation to the ADX [confirmed]

* **Timing:** record *k* covers audio time `[k/60, (k+1)/60)` seconds of the partner ADX (frame rate 60 Hz, independent of
  the ADX sample rate). Evidence: frame count vs. ADX duration (`samples/rate*60`): in 5 398 of 5 453 files
  `frame_count` is within +-1 of it (typically `floor`, sometimes `ceil`; mean absolute difference 0.85 frame over a 120-file
  random sample), and the correlation below peaks sharply at lag 0.
* **Level = amplitude envelope:** for 150 random lines (decoded with `tools/adx2wav.py`, per-frame RMS of 1/60 s):
  Pearson correlation between `level` and the linear RMS is **r = 0.865 at lag 0**, falling off symmetrically
  (r = 0.81 at lag -1, 0.77 at +1, 0.70 at -2, 0.66 at +2, 0.57 at -3 ... 0.45 at -4). Versus dB: r = 0.81 at lag 0. So the field is
  a per-frame loudness measure of the same audio (not smoothed across more than ~2 frames). In the 150 sampled files, `level == 0` coincides with `shape == 5` in 4 011 frames (exceptions: `level == 0 & shape != 5` 137, `shape == 5 & level != 0` 39).
  Median level by RMS bin: -10 dB -> 44 000; -20 dB -> 20 700; -30 dB -> 17 600; -40 dB -> 6 400 (monotone but compressed; below ~-45 dB
  the field is mostly 0).
* **Shape 5 = silence/closed:** correlation of `shape == 5` with frame dB is **-0.82** (mean over 120 files); 24 % of all
  frames are shape 5.
* **Vowel classes (shapes 0-4) [hypothesis, low confidence]:** for 163 Japanese lines consisting only of kana, the
  mapping `0=a 1=i 2=u 3=e 4=o` (natural order) gives the lowest edit distance between the kana-vowel sequence and the run-length
  collapsed shape sequence among all 120 permutations (1355 vs worst 1600; 1378 moras in total) - the signal is weak
  because mouth shape changes are not 1:1 with moras. Formant (LPC) analysis was inconclusive. Treat 0-4 as "five open
  shapes, probably a-i-u-e-o".
* **Missing/extra frames:** 62 files (1.1 %) differ by more than 1 frame from the audio duration; 52 of them by more than 2
  frames: ID 1e (its stems carry ID 0x68): 36, ID 09 (ID 0x64): 10, ID 30: 3, ID 11: 3. For these the lip-sync covers only part of the audio.
  Three JP files (ID 23, idx 10032, 10152, 10320) are one-frame 162-byte placeholders whose partner ADX is
  empty.
* Characters without lip-sync data (non-verbal banks: IDs 13, 05(en), 27(en), 0e shouts and the narrator) have a
  zero-size placeholder at the even index.

## 4. The text field [confirmed]

CP932 string on one line: the subtitle shown on screen / the original script line.
* Japanese banks: the spoken Japanese line, e.g. idx 400 `能書きはいい、いくぞっ！`, 424 `参る！`, 1838 `なんだ？`, 3312
  `まだ、倒れる訳にはいかんのだ！`.
* English banks: the English text, sometimes followed by the Japanese in the same field (`You shall be dead soon enough_ 今すぐ消えるが良い、脆弱な者よ！`;
  the `_` replaces punctuation/space).
* Placeholders/partial lines: `登場セリフ2` ("entrance line 2"), `EVENT_V04_02`, `dummy\r`.
* Text has no timing; subtitles are per line. Useful as transcript for a remake (can be dumped with `tools/lpb.py csv`/the
  `parse()` function; a full transcript is in `docs/data` only if another agent exports it - **not generated here**).

## 5. How a remake should use it

Drive a 6-state viseme blendshape at 60 Hz from `shape` (5 = closed) and scale jaw opening by `level/65535` (the engine can
ignore `flag` or treat it as an extra lip-shape modifier). Alternatively compute an own envelope from the audio, since LPB
level correlates with RMS at r = 0.87. The 60 Hz grid equals the arcade's video frame rate.

## 6. Open questions

* Meaning of `flag` (0x13 vs 0xFF), the constants at 0x1C/0x20 (1, 1), the constant bytes 10-11 `ff ff`, and the second
  frame-count field at 0x42.
* Which vowel each of the shapes 0-4 is meant for. The game itself takes the face pose selector[0x16 + shape] of the fighter's
  pose pack (`animation.md` 7; ported, `remake/engine/face_ctl.gd`).
* Why some lines have frame counts shorter than the audio (probably original lipsync clipped to the spoken part).


## 6. Multi-line variant in the fighters' voice packages (2026-10-19) [C code]

CHAR chunk 8 part 0 is one lpb for all the fighter's battle voices (`05-rendering-audio-ui.md` 5.4; FUN_00283e60 / FUN_00283ff0):
same magic, size, build stamp and version 0x102, then `+0x14` u32 the total frames, `+0x18` u32 the frame data offset, `+0x1c`
u32 the groups (= the voice mmp's sub-banks, 2), `+0x20` u32[8] the lines of each group, from `+0x40` one 0x54-byte record a
line (= a voice bank entry: s16 first frame, s16 frames, 0x50 bytes text) and at `+0x18` the 14-byte frame records of section 2.
0008: 2387 frames, groups of 40 and 35 lines = the 40 / 35 entries of its voice banks. The game starts a line at frame
`first + 4` and steps it by the voice's pitch a frame (`tools/se_export.lip_lines`, `remake/engine/lip_sync.gd`).
