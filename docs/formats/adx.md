# CRI ADX streams (as used in bgm/voice/se.afs)

Every audio payload in `bgm.afs`, `voice.afs` and `se.afs` is a CRI ADX stream (12 514 + 386 + 264 = **13 164** files incl.
dummies; zero exceptions - every non-empty, non-`lpb` entry starts with `80 00`). See [afs.md](afs.md) for the container
and [lpb.md](lpb.md) for the companion lip-sync files. Converter: `tools/adx2wav.py` (verified bit-exact against ffmpeg 9.0,
see section 6). Confidence tags: **[confirmed]** / **[likely]** / **[hypothesis]**.

## 1. Header (big-endian) [confirmed]

All 13 164 files share exactly the same codec parameters; only sample rate, channel count, length and loop data vary.

| Offset | Size | Field | Values seen in this game |
|---|---|---|---|
| 0x00 | u16 | magic `0x8000` | `80 00` |
| 0x02 | u16 | copyright offset `C` | 0x24 (no loop) ... 0x7fc; **header size = C + 4**; the ASCII `(c)CRI` sits at `C - 2` |
| 0x04 | u8 | encoding type | **3** (standard fixed-coefficient ADPCM) - 100 % |
| 0x05 | u8 | block size | **18** bytes per channel per block (2-byte scale + 16 bytes = 32 nibbles) - 100 % |
| 0x06 | u8 | bit depth | **4** - 100 % |
| 0x07 | u8 | channels | 1 or 2 (see table) |
| 0x08 | u32 | sample rate | 24000, 44100 or 48000 |
| 0x0C | u32 | total samples (per channel) | 240 (dummy) ... 18 625 228 |
| 0x10 | u16 | high-pass cutoff | **500** Hz - 100 % (used to derive the predictor coefficients) |
| 0x12 | u8 | version | **4** - 100 % |
| 0x13 | u8 | flags (**encryption** type in v4 headers) | **0** - 100 % => **no encryption, no key needed** |
| 0x14 | 12 | v4 history area: 3 x (s16, s16) initial predictor history | normally zero; a few mono voice files carry equal pairs at 0x18 (e.g. `ffff ffff`, `0003 0003`) - see 3 |
| 0x20 | u16 | "align" (loop headers only) | 0, 4, 8, 12, 16, 18, 20, 24, 28 on the 73 real looping BGM (0 on all dummies); meaning unknown - **not** `end_sample % 32`, not derivable from header size; not needed for playback [hypothesis: CRI loop-alignment hint] |
| 0x22 | u16 | loop count | 1 |
| 0x24 | u32 | loop flag (1 = looped) | 1 |
| 0x28 | u32 | loop start **sample** | |
| 0x2C | u32 | loop start **byte offset** (from file start) | |
| 0x30 | u32 | loop end **sample** | |
| 0x34 | u32 | loop end **byte offset** | |
| C-2 | 6 | `(c)CRI` | |

Layouts: files without a loop use the minimal header, `C = 0x24` (header 0x28 bytes, `(c)CRI` at 0x22). Loop files
have `C` up to 0x7fc (header up to 0x800), see 2.

### Hexdumps

Mono 24 kHz voice dummy (`se.afs` entry 0, 202 bytes: 240 samples, 8 blocks of silence + terminator):

```
00000000: 8000 0024 0312 0401 0000 5dc0 0000 00f0   magic C=0x24 enc=3 bs=18 bd=4 ch=1 sr=24000 samples=240
00000010: 01f4 0400 0000 0000 0000 0000 0000 0000   cutoff=500 ver=4 flags=0 | history zero
00000020: 0000 2863 2943 5249 0000 0000 ....        "(c)CRI"
...
000000b8: .... 8001 000e 0000 0000 0000 0000 0000 0000   end marker block (see 4)
```

Looped stereo 48 kHz music (`bgm.afs` entry 3, the first stage track; header 0x678 bytes):

```
00000000: 8000 0674 0312 0402 0000 bb80 0051 893d   C=0x674 ch=2 sr=48000 samples=0x51893d (5 343 549 = 111.32 s)
00000010: 01f4 0400 0000 0000 0000 0000 0000 0000   cutoff=500 ver=4 flags=0
00000020: 0010 0001 0000 0001 0008 fa40 000a 2000   align=0x10 loops=1 | loopflag=1 | start_smp=588352 | start_off=0xa2000
00000030: 0050 cd10 005a ed3c 0000 0000 0000 0000   end_smp=5295376 | end_off=0x5aed3c
00000670: 0000 2863 2943 5249 ....                  "(c)CRI" at 0x672 = C-2
```

Mono voice with non-zero history field (`voice.afs` entry 2021, area 0x14-0x1f = `00000000 ffffffff 00000000`).

## 2. Loop information [confirmed]

* 73 of the 209 real BGM files loop (26/26 stages, 22/29 `lst`, 15/16 `sty`, 5/8 `sys`, both `cha`, both `cpt`,
  the `mus` track); **no voice or SE file loops**; 226 of 386 BGM slots (73 real + 153 placeholders) carry loop headers.
  Event music (`evt*`, 91 files) and jingles do not loop (they are one-shot cues).
* All loop start offsets satisfy `start_offset == header_size + (start_sample/32) * 18 * ch` (the offset fields are redundant)
  and **`start_offset % 0x800 == 0` for all 73 files** (loop start is placed on a DVD-sector boundary so the streamer can seek
  to it). To achieve that, the **header is padded**: looping files have header sizes from 0x40 to 0x800 (`C` = 0x3c ... 0x7fc), and
  `start_sample` is a multiple of 32 (73/73), so `header_size = start_offset - (start_sample/32)*18*ch`.
* Loop end sample is not block aligned (end_sample % 32 takes values 0, 4, 8, 12 ... 31).
  `end_sample == total_samples` for 7 files (entries 100, 127, 135, 150, 153, 156,
  313); in the other 66 files the loop ends 0.0-15.5 s (median 1.0 s) before the file end (tail = outro).
* Statistics (48 kHz files): intro (loop start) 0.0 - 39.2 s (median 5.2 s); loop length 19.6 s - 388.0 s (median 89.1 s).
  Loop start 0 samples = the whole file loops.
* Playback rule (standard CRI): play 0..end_sample, at end_sample jump to start_sample (byte offset = start_offset)
  repeatedly while the stream is "looping"; to finish the song, let it play through the end instead of jumping.
  The tail after the loop end is the natural ending. `adx2wav.py` writes the intro+loop as a `smpl` chunk by default (loop
  from start_sample to end_sample-1, the RIFF end being the loop's last sample) and `--loops N` renders N repetitions.
  Godot's `AudioStreamWAV.load_from_file` takes the smpl end as its `loop_end`, which is the first sample after the loop
  (checked with `mix_audio`: loop 0..4 repeats 4 samples), so the remake's `AudioFile.read_wav` adds the one sample back
  (`tests/test_bgm.gd` `_smpl`).
* The 153 placeholder BGM entries of 8192 B have loop (0 -> 4800), the 24 5458-byte ones no loop.

## 3. Prediction coefficients [confirmed]

Fixed (encoding 3); derived only from `cutoff` (500) and the sample rate:

```
a = sqrt(2) - cos(2*pi*cutoff / sample_rate)
b = sqrt(2) - 1
c = (a - sqrt((a+b)*(a-b))) / b
coef0 = round(c * 8192)          coef1 = round(-(c*c) * 4096)
```

| sample rate | coef0 | coef1 |
|---|---:|---:|
| 24000 | 6688 | -2730 |
| 44100 | 7334 | -3283 |
| 48000 | 7400 | -3343 |

Rounding must be *round to nearest*: floor and truncation each cause 1-LSB errors that accumulate (checked: only
`(6688,-2730)` matches ffmpeg sample-exactly for 24 kHz).

History field (0x14-0x1f): 137 files (127 voice, 10 SE) have non-zero bytes here (always one pair of two identical s16
values at 0x18, e.g. `ffff ffff`, `0003 0003`; one stereo SE has `000a000a 00340034`). Both ffmpeg and
tools/adx2wav.py ignore the field and start with `s1 = s2 = 0`; the two decoders agree sample-for-sample on all 80 tested
files with a non-zero history (0 mismatches). A hardware decoder may use it as the initial predictor state, so there can be
a sub-LSB-scale startup difference on those files; irrelevant for the remake [likely].

## 4. Stream layout and decoding [confirmed]

```
header (C+4 bytes)
blocks: for each 32-sample block: for ch in 0..channels-1:  18-byte frame   (channels interleaved BLOCK-wise: L-frame, R-frame, L-frame ...)
        frame = u16be scale | 16 bytes = 32 x 4-bit signed nibbles (high nibble first)
end marker: one frame  80 01 | u16be N | zeros   (N = number of bytes following; 14 = just the rest of the 18-byte frame)
padding: file size == header + nblocks*ch*18 + 4 + N   (verified for all 13 164 files)
```

* `nblocks = ceil(total_samples / 32)`; the decoded output is trimmed to `total_samples`.
* Non-loop files have `N = 14` (all 12 514 voice, 264 SE, 160 BGM): file ends right after the marker, **no sector padding**.
* Loop files (226 BGM) put the padding inside the marker: `N` is chosen so the *file size is a multiple of 0x800*
  (e.g. `80 01 14 xx ...`).

Per-sample decode (per channel, state `s1`,`s2` = previous two output samples, both start at 0 and are carried across blocks):

```
for each frame:  scale = u16be            # NOT scale+1 for this encoding; ffmpeg uses the raw value
  for each nibble d (sign-extended 4 bit):
      s0 = ((d << 12) * scale + coef0 * s1 + coef1 * s2) >> 12      # arithmetic shift, floor
      s0 = clip(s0, -32768, 32767)
      output s0;  s2 = s1;  s1 = s0
```

Equivalent: `s0 = d*scale + ((coef0*s1 + coef1*s2) >> 12)` (identical because `d*scale<<12` is a multiple of 4096).

## 5. Parameter statistics (all archives) [confirmed]

| Archive | files | rate / channels | version / enc / cutoff / flags | loop |
|---|---:|---|---|---|
| se.afs | 264 | 24 kHz: 259 mono + 5 stereo | v4 / 3 / 500 / 0 | none |
| bgm.afs | 386 | 48 kHz stereo 382; 24 kHz stereo 2 (entries 98, 149); 24 kHz mono 2 (377, 378) | v4 / 3 / 500 / 0 | 226 (73 real) |
| voice.afs | 12 514 | 24 kHz mono 12 356; 48 kHz mono 148 (narrator title calls, the announcer's 24 908-24 911 etc.); 44.1 kHz mono 10 (`event` lines of ID 0x64 in ID 09's English bank) | v4 / 3 / 500 / 0 | none |

(The exact per-file values are in the CSV columns `sample_rate`, `channels`, `samples`, `duration_s`, `loop`, `loop_start`,
`loop_end`, `header_size`.) Voice dummies are 240 samples @ 24 kHz; SE dummies likewise.

Durations: BGM total 3.21 h real (stage BGM 50.7 min over 26 tracks), voice speech 3.49 h real, SE 4.27 MB.

## 6. Converting for the remake

### 6.1 ffmpeg works [confirmed]

`ffmpeg -i x.adx x.wav` (native `adpcm_adx` decoder) decodes these files. Verified: output is identical sample-for-sample
to `tools/adx2wav.py` (full comparison on se168, bgm3 and the validation run below). Caveats of ffmpeg:
* it outputs **whole 32-sample blocks** (up to 31 extra samples at the end; `total_samples` is ignored), so you may want
  `-t` / sample trimming for seamless loops;
* **loop points are ignored** (no `loopstart` tags) - read them from the header (section 1) or from the CSV and carry
  them as metadata in the engine (e.g. `LOOPSTART`/`LOOPEND` Vorbis comments, or `smpl` chunk).

```
ffmpeg -i x.adx -c:a pcm_s16le out.wav            # lossless
ffmpeg -i x.adx -c:a libvorbis -q:a 6 out.ogg     # OGG (add loop tags separately)
```

### 6.2 tools/adx2wav.py

Pure Python + numpy, no dependencies else. Decode speed ~2-3 s per 2-minute stereo 48 kHz track (CPython 3.10, M-series).

```
python3 -I tools/adx2wav.py info   FILE.adx...
python3 -I tools/adx2wav.py decode FILE.adx -o OUT.wav [--loops N] [--no-smpl]
python3 -I tools/adx2wav.py afs    bgm.afs 3 -o bgm_003.wav    # straight from an archive index
```

Unsupported (not present in this game): encryption flags, encoding types 2/4, AHX (0x10/0x11), v3/v5 loop layouts untested (parser exists for v3).
Output of `afs` mode for looping files contains a RIFF `smpl` chunk: loop [start_sample, end_sample-1].

### 6.3 Validation [confirmed]

A scratch script decoded each file with `tools/adx2wav.py` and with ffmpeg 9.0 (`-f s16le`) and required identical PCM over
`total_samples` (ffmpeg may append up to 31 extra samples to fill the last block). Result: **1 250 files, 1 250 identical, 0 mismatches**
(all 264 SE slots, all 386 BGM slots including the 73 looping streams and the 24 kHz/mono ones, and 600 random voice
files incl. the 44.1 kHz and 48 kHz ones) [confirmed]. Not tested: the other ~11 900 voice files (identical encoder
parameters, so no differences are expected).

### 6.4 Recommendations for the remake

* Convert all real BGM to OGG at 48 kHz stereo (3.2 h) and store `loop_start/loop_end` (in samples) in a sidecar
  (the CSV has them). Lossy encoders add priming/padding: cut the loop on decoded-sample positions, or ship PCM/FLAC for
  looping stages if the engine cannot do sample-exact OGG loops.
* Voice: 24 kHz mono -> keep native rate (do not resample to 48 kHz unless the engine requires), 6 241 files, 3.5 h.
* Keep the original **index** as the sound ID (see afs.md); skip dummies (`dummy` column).

## 7. Open points

* Meaning of the 0x20 "align" word and of the history field (harmless for decoding).
* ADX has no per-file cue/marker chunks here; sound-event cues (e.g. which BGM plays on which screen) are game-code driven and are
  documented elsewhere if at all.
