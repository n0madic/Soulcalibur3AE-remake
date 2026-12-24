# `mmp` - SPU2 sound-bank container

Status: container + table layout **CONFIRMED**; sample payload = Sony **VAG / SPU-ADPCM** (**CONFIRMED**, see the
cross-check below); the per-entry playback fields read by the sound engine are **decoded** from its code (2.1).

`mmp` is *not* a model/motion/texture format: it holds PS2 SPU2 audio samples (sound effects and character voices) together with
the per-sample playback parameter table (`PHDp`). It appears as 64 top-level files in `root.olk` sub-archive #2
(`docs/formats/root-a2.md`) and as chunks inside the chunk containers of sub-archives 3/4/5 (documented by the a3-a5
authors; this document owns the container definition). Parser: `tools/a2_parse.py` (`parse_mmp`, `a2_parse.py mmp`);
WAV export of the samples: `tools/mmp_vag.py` (olk-a3, strict validator `mmp_vag.check`).

Legend: **[C]** confirmed (verified on all samples), **[L]** likely, **[H]** hypothesis.
Credits: the a3 findings on `pitch` (+0x18), loop flags and the "0x1000 = 48 kHz" unit come from olk-a3's analysis of
508 entries; this document independently reproduces the container layout on the 64 a2 files (482 entries).

## 1. File layout (little endian)

```
0x00 'mmp\0'
0x04 u32 total_size          a2 files: == file length (0001.bin 0x100640). In chunk containers: length minus trailing pad [C]
0x08 u32 build_date          bytes {day, month, year(u16 LE)}   e.g. 16 02 d6 07 = 2006-02-22
0x0c u32 build_time          bytes {sec, min, hour, 0}          e.g. 30 2d 0e 00 = 14:45:48   (same packing as gs-texture-pack D) [C]
0x10 u32 version?            0x100 in all 67 banks seen [L]
0x14 u32 nbanks              1 for all but a2/0001 (4)
0x18 nbanks x 16 bytes:  { u32 phdp_off, u32 phdp_len, u32 data_off, u32 data_len }
     ... zero pad ... 'PHDp' blocks and ADPCM data blocks follow, each 0x20/0x40-aligned
```
For the 4-bank file a2/0001 the header is 0x18 + 4x16 = 0x58 bytes, the first `PHDp` is at 0x60;
bank k occupies `[phdp_off, phdp_off+phdp_len)` and `[data_off, data_off+data_len)`; the blocks tile the file
exactly: `last.data_off + last.data_len == total_size` on 58 of 64 files; the other 6 (a2/0188, 0190, 0191, 0195, 0196, 0198) carry 16 extra trailing zero bytes [C]. Banks are in order
PHDp0, DATA0, PHDp1, DATA1, ...

Example (a2/0001, 1 050 176 bytes, 4 banks of 57 / 63 / 43 / 54 samples):

| bank | PHDp @ len | data @ len |
|---|---|---|
| 0 | 0x60 / 0x11e0 | 0x1240 / 0x1c4a0 |
| 1 | 0x1d6e0 / 0x13c0 | 0x1eaa0 / 0x45c40 |
| 2 | 0x646e0 / 0xd80 | 0x65460 / 0x344f0 |
| 3 | 0x99960 / 0x10f0 | 0x9aa60 / 0x65be0 |

## 2. `PHDp` table

```
+0x00 'PHDp'
+0x04 u16 version     0x0a01  (all 67 banks) [C]
+0x06 u16 0
+0x08 u16 count       number of entries
+0x0a u16 table_len   == phdp_len from the file header == 0x10 + 0x50*count [C]
+0x0c u32 wave_bytes  == data_len of the bank (total ADPCM bytes) [C]
+0x10 count x 0x50-byte entries
```

### 2.1 Entry (0x50 bytes)

Read by the engine's key-on on the EE (B03 FUN_00274f08, FUN_00359420, FUN_00355390, FUN_003589a8, FUN_00358ad0, FUN_00358560,
FUN_0035b7d8, FUN_0035c4a0; what they do with the fields: `../05-rendering-audio-ui.md` 5.1 "The voices") [C code, 2026-12-24;
corrected: most were H].

| off | field | notes |
|---|---|---|
| +0x00 | u16 `index` | consecutive 0..count-1 [C] |
| +0x02 | u8 `kind` | bit 3: the pan word as it is, without it through the surround's bends (FUN_00358870, `../05-rendering-audio-ui.md` 5.1 "The surround"); 0x0c in 69,735 entries, 8 in the 2003-dated voice banks, 13 in 44; 4 (1,545) and 5 (154) in the stages' loops and in a2/0001 [corrected: "not read by the key-on"] |
| +0x03 | u8 `group` | the voice group, whose polyphony the nuSound text gives; a request may name another |
| +0x04 | u8 `prio` | the voice's priority in its group (80 by default) [corrected: "volume pair", H] |
| +0x05 | u8 `prob` | percent of the key-ons that sound (100) |
| +0x06 | u8 `flags` | 1: the random cents take either sign, 2: the random level does |
| +0x07 | u8 | 1: the level goes through the volume table (FUN_00358650); 0 in all 71,603 entries [C data] |
| +0x08 | s16 `link` | the partner entry keyed on after this one, 0xff none; the high half is 1 when linked |
| +0x0c | s16 `mode` | the partner sounds 0 always, 2 only when this one sounded, 3 only when it did not |
| +0x10 | u8 `bus` | the bus the voice plays on, whatever the request |
| +0x11, +0x12 | u8, u8 `fx` | the bus of the effect (1: the reverb) and the send into it / 127 |
| +0x14 | u32 `delay` | ms before the key-on (0; 50 .. 300 in a few entries) |
| +0x18 | u16 `pitch` | SPU2 pitch units, **0x1000 = 48 kHz** (rate = pitch x 48000 / 4096): 0x6aa = 20 kHz, 0x2aa = 8 kHz, 0x800 = 24 kHz, 0xeb3 = 44.1 kHz (olk-a3, numerically exact on 508 entries) [C] |
| +0x1a | s16 `cents` | the pitch offset in cents (the "extra bits in the upper half-word" of a few entries) |
| +0x1c | u16 `rcents` | random cents: rand % n |
| +0x1e, +0x1f | u8 `level`, u8 `rlevel` | the volume / 127 and its random part |
| +0x20 | s8 `pan` | 64 the centre, 0 / 127 the sides, below 0 behind the listener (one channel inverted) |
| +0x22 | u8 `rpan` | the pan's random part |
| +0x28, +0x2c | f32 `vmin`, `vmax` | the window of request volumes in which the entry sounds (0, 1) |
| +0x30 | u16, u16 | the SPU2 voice's ADSR words: every entry attacks at once; 17,637 of 18,065 hold the top, 428 stage entries fall to the sustain nibble 3; the release rate is 0xc (170 ms) but for some |
| +0x38 | u32 `size` | ADPCM byte length, multiple of 16 [C] |
| +0x3c | u32 `offset` | offset of the sample *inside the bank's data block* (`data_off + offset`); entries of a bank are laid out back to back, so offsets are the cumulative sum of sizes (confirmed on a2/0001); two entries may share a sample [C] |
| +0x40, +0x44 | f32 | 1.0, 1.0 [C] |
| +0x48 | s16 | in the first entry of a **stage's** bank: the reverb's level in percent, 0 .. 80 (FUN_002799a8 [B03]) |
| others | | 0 |

### 2.2 Sample data

Plain SPU-ADPCM (PSX VAG blocks, 16 bytes): `[shift:4 | predictor:4][flags][14 bytes = 28 nibbles]`.
Flags: bit 0 = end of sample (1 = one-shot end, 3 = loop end), bit 1 = loop body/repeat, bit 2 = loop start.
The first block of the data area of a bank is zero (silence) [C]. Validation over the 64 a2 files:

* 482 entries total; **480** of them lie fully inside their bank's data block, are 16-byte multiples and end with
  a block whose end flag (bit 0) is set; 2 entries do not (see 3).
* test decode (`bank 0` of a2/0203, entry 0): 22912 bytes -> 40096 samples (28 per 16-byte block), plausible audio.

No compression/encryption: the blocks are consumed directly by the SPU2 (DMA to SPU RAM).

## 3. Special cases

* **Dummy sample**: voice banks end with a 32-byte entry (`size = 0x20`) = the shared silent sample (first 0x20 bytes
  of data in the single-sample files a2/0172, a2/0175). [C]
* **External samples**: a2/0172 and a2/0175 (288 bytes each, build 2005-07-22) are bank headers whose entry 0 has
  `size = 0x1ae0` while the bank's data block is only 0x20 bytes: the real sample bytes are not in this file
  (not found elsewhere in a2). [L]
* **Single-bank "streams"**: a2/0173 (3 entries, 20 kHz, 64544 B), a2/0174, a2/0187..0199: 2-3 entries of 18-55 KB. [C layout]

## 4. Families of `mmp` files in a2 (by slot)

| slots | files | banks x entries | build stamp | likely role |
|---|---|---|---|---|
| 0001 | 1 | 4 banks (57+63+43+54 = 217) | 2006-02-22 | **sound-effect bank** of the game: `SE_*` names in a2/0005 chunk 14 (`bank,flag,index,NAME` CSV, first column in {0,1,3}) index into it [L] |
| 0172-0175 | 4 | 1x2..3 | 2005-04-01 / 2005-07-22 | small system sounds (0172/0175 headers only) |
| 0187-0199 | 13 | 1 bank x 2 entries (18-55 KB each) | 2005-04-01 | short announcer / system voice clips (one per slot) [H] |
| 0203-0223 | 20 | 1 bank x 5 (4 voice samples as 2 linked pairs + dummy), 125-300 KB | 2005-07-22 (0235: 2005-04-01) | per-character voice banks, ~20 characters [L] |
| 0225-0227, 0236-0259 | 25 | same 5-entry shape, 200-300 KB | 2003-05-30 | older voice banks (identical byte-for-byte pairs 0225=0257, 0226=0258, 0227=0259) [L] |

The 5-entry shape = 2 linked pairs (`link` words 0x10001, 0x10003) + the dummy; the first pair has equal sizes
(e.g. 39728 + 39728 bytes) and pitch 0x6aa (20 kHz) in a2/0203.

## 5. Open questions

* where the external data of a2/0172 and a2/0175 live;
* mapping of the 20 voice banks to characters (needs the character roster tables of another archive).
