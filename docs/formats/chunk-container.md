# Chunk container (`root.olk` sub-archives 3, 4 and 5; also nested inside payloads)

A tiny, header-only "array of blobs" format used all over the game data. It has **no magic, no names, no
per-chunk size/type fields** - only a count and a table of offsets. The meaning of chunk *i* is fixed per
archive and per `N` (see section 3). It is the same container that `tools/chunks.py` splits.

Status legend used in this document: **[confirmed]** = verified on every file of the stated population by a
script, **[likely]** = strong evidence but not proven, **[hypothesis]** = guess.

## 1. Layout [confirmed]

All integers little-endian.

```
struct ChunkContainer {
    u32 N;                      // number of chunks (a3: 20..28, a4: 11, a5: 6 or 10)
    u32 off[N + 1];             // absolute offsets from the start of the container, 0x80-aligned, non-decreasing
    u8  pad[...];               // zeros up to off[0]
    // chunk i = bytes [off[i], off[i+1])  ; off[N] == total size of the container
}
```

Invariants checked by `chunks.parse_container(strict=True)` on **every** member (a3: 90/90, a4: 65/65 containers,
a5: 617/617):

| # | Invariant | Notes |
|---|-----------|-------|
| 1 | `off[0] == round_up(4*(N+2), 0x80)` | `0x80` for every file seen (largest `N` is 28: 4+4*29 = 120 <= 0x80). For `N >= 31` the table would no longer fit and the first chunk would start at `0x100`. |
| 2 | every `off[i]` is a multiple of `0x80` | so every chunk length is a multiple of `0x80` too (content is zero-padded). |
| 3 | `off[i] <= off[i+1]` | **empty chunks are stored by repeating the offset** (no gap, no size field). |
| 4 | `off[N] == len(file)` | the file ends exactly with the last chunk (a *file* is the olnk slot payload, see `olnk.md`). |
| 5 | header padding (`4*(N+2) .. off[0]`) is all zero | |

Because chunk lengths are rounded up to 0x80, **the true payload length of a chunk is only known to the chunk's own
format** (e.g. the `mmp` header contains a size, the camera track contains a frame count). Do not use `rstrip(b'\0')`
as a length (a legitimate payload can end in zero bytes).

Reference reader (also `tools/chunks.py`):

```python
def split(b):
    n = struct.unpack_from('<I', b, 0)[0]
    offs = struct.unpack_from('<%dI' % (n + 1), b, 4)
    return [b[offs[i]:offs[i+1]] for i in range(n)]
```

Writer (round trip is unit-tested in `tools/test_chunks.py`): header = `N`, the `N+1` offsets,
zero padding to `round_up(4*(N+2), 0x80)`; then each chunk zero-padded to a multiple of `0x80`.

### 1.1 Detecting a container / false positives

`N` and `off[0]` alone are weak evidence for small `N`. For `N == 1` a file starting `01 00 00 00 ..` is
**not** necessarily a container: **116 of the 181 files of a4 start with `01 00 00 00` and are not containers**
(they are "track files", section 4.2). `parse_container(strict=True)` additionally requires invariants 1-5,
which classifies a4 correctly (65 containers + 116 track files, no overlap).

### 1.2 Nested containers [confirmed]

A chunk can itself be a container (same layout, offsets relative to the start of the chunk):

* **a3 slot 18** - the "model container" (87/87 non-empty chunks are strict containers; entry count 1..4, see
  `a3-scene-package.md`),
* **a5 (N=10) slots 4, 8, 9** - 309/310, 322/323 and 322/323 non-empty chunks are strict containers (the
  exceptions begin with the ASCII strings `W_DEFAULT`, a Shift-JIS string and a raw header respectively - other
  formats stored in the same slot),
* a nested container may have `N == 1` with the single entry empty (a 128-byte chunk `01 00 00 00 80 00 00 00
  80 00 00 00 ...` = "no models").

Do **not** try to recurse blindly into arbitrary chunks: `strict=False` (offsets merely monotonic) produces
false positives in a3 slots 2 and 6 and a5 slot 2 (camera tracks, `mmp`).

## 2. Statistics

| archive | files in olnk (non-empty) | strict containers | `N` histogram | non-container files |
|---|---:|---:|---|---|
| a3 | 90 | 90 | 20:3, 21:62, 22:3, 23:4, 24:5, 25:6, 26:1, 27:5, 28:1 | none |
| a4 | 181 | 65 | 11:65 | 116 (all start `01 00 00 00`, "track files", section 4.2) |
| a5 | 617 | 617 | 6:237, 10:380 | none |

Reproduce: `python3 -I tools/chunks.py check <dir_a3> <dir_a4> <dir_a5>` (prints the same numbers) and
`python3 -I tools/chunks.py survey <dir> [N]` (per-slot histograms, appendix A).

## 3. Chunk index meaning per archive

`-` = always empty in the surveyed files; "sig" = first bytes of the chunk. Sources: histograms in appendix A.

### 3.1 a3 (event scenes: endings, cut-scenes, rival intros) - fully decoded, see `a3-scene-package.md`

`N = 20 + (number of parameter tables)` , i.e. the slot count varies only because of the trailing slots.

| slot | meaning | sig | confidence |
|---:|---|---|---|
| 0 | scene **script**: header `87 45 56 74`, Shift-JIS scene name, byte code | `87455674 48000000` | confirmed (header), hypothesis (VM semantics) |
| 1 | **motion pack**: `u32 count, u32 stamp, u32 off[count]`, then compressed motion clips | `<count> <0xff21xxxx>` | confirmed (framing), clip payload not decoded |
| 2..17 | 16 **camera/transform track** slots (eye, target, fov per frame); most are 256-byte stubs | `02000000 01000000` | confirmed (487 tracks, 306 stubs) |
| 18 | **model container** (nested container, 1..4 models; each model embeds its own GS texture upload pack) | `<n> 80000000` | confirmed |
| 19 | always empty | - | confirmed (0/90 non-empty) |
| 20 | `mmp` **SPU2 sound bank** (absent when `N == 20`) | `6d6d7000` | confirmed |
| 21..N-1 | **lighting / shader parameter tables**, 5760 bytes each | `0c/0d/0e 02 0x 00` | confirmed (size), likely (semantics) |

### 3.2 a4 (`N = 11`, 65 files = per-character data) - header-level only

| slot | meaning | sig | confidence |
|---:|---|---|---|
| 0 | **model blob** (magic `0x0b1c0e09`, 0.3 - 4.2 MB, the big one) | `090e1c0b 000004xx` | confirmed (magic), likely (character model) |
| 1 | float/u16 table 1.7 - 190 KB; starts with the floats `1.0, -16, -17, 16, 17, 32, 34` then a u16 table | `0000803f 000080c1` | hypothesis (hit/attack region or motion index table) |
| 2 | **lighting / shader parameter table**, 5760 bytes (same format as a3 slot 21+) | `0c02..`, `0b02..` | confirmed (same size, same record structure) |
| 3..9 | reserved - empty in all 65 files | - | confirmed |
| 10 | `mmp` sound bank (62/65 present, 3 files have it empty) | `6d6d7000` | confirmed |

The 116 non-container a4 files are interleaved with the containers (`[container, track, track]` triples such as
slots 14, 15, 17 / 21, 22, 24 / ...): see 4.2.

### 3.3 a5 - header-level only

`N = 10` (380 files):

| slot | meaning | sig / evidence | confidence |
|---:|---|---|---|
| 0 | model blob (`0x0b1c0e09`) 307+13+2 files, **or** a `KH11` header file (51 files, 55168 bytes, `4b483131 0604d607` = "KH11", u16 0x0604, u16 0x07d6) | histogram | confirmed (magic) |
| 1 | table (starts with zeros in 322 files, 640 B .. 1.8 MB) | `00000000 00000000` | hypothesis |
| 2 | `mmp` bank (322) **or** nested/other (`03000000 20000000`, `0b000000 40000000`, `10000000 50000000`: 31 files) | | confirmed (mmp) |
| 3 | ASCII numbered text `"001\r\n"`, `"100\r\n"` ... (128 B .. 46 KB) | `3030310d0a` | confirmed (ASCII) |
| 4 | nested container, `N=2` (309/310) | `02000000 80000000` | confirmed |
| 5 | ASCII numbered text `"001\n"` | `3030310a` | confirmed (ASCII) |
| 6 | `mmp` (171/172) | | confirmed |
| 7 | `mmp` (42/43) | | confirmed |
| 8 | nested container `N=6` (322/323) | `06000000 80000000` | confirmed |
| 9 | nested container `N=6` (322/323) | `06000000 80000000` | confirmed |

`N = 6` (237 files):

| slot | meaning | sig | confidence |
|---:|---|---|---|
| 0 | model blob (`0x0b1c0e09`, 27 KB .. 2.8 MB; 237/237, 4 of them with byte1 = 0x00: `09 00 1c 08`) | `090e1c0b 0000(01\|02\|03)02` | confirmed (magic) |
| 1 | 1 - 1.5 KB, all-zero header (all 237) | zeros | hypothesis |
| 2 | 128 B .. 1.8 KB table starting `00 00 03 fd` + a float (1.31 / 1.40 / 1.2 = `14aea73f`, `3333b33f`, `9a99993f`) | `000003fd 14aea73f` | hypothesis |
| 3 | exactly 128 B ASCII tag (`"0\n"`, `"1\n"`, ... : 30 files each of the digits) | `300a`, `310a`.. | confirmed (ASCII) |
| 4 | always empty | - | confirmed |
| 5 | `mmp` sound bank (237) | | confirmed |

### 3.4 Shared sub-structures (so the a4/a5 analyst does not redo them)

| sub-structure | where | document |
|---|---|---|
| `mmp` PS2 SPU2 ADPCM sound bank (`PHDp` entry table + VAG blocks) | a3 s20, a4 s10, a5 s2/s5(N=6)/s6/s7, a2 | `a3-scene-package.md` section 9, `tools/mmp_vag.py`, `mmp.md` (olk-a2) |
| model blob `0x0b1c0e09` with the embedded `03 04 04 00` GS texture pack | a3 s18 (children), a4 s0, a5 s0, a2 | `a3-scene-package.md` section 8, `tools/a3_parse.py` (`parse_model_header`, `decode_model_textures`), `tools/a2_gstx.py` |
| 5760-byte lighting/shader record table | a3 s21+, a4 s2 | `a3-scene-package.md` section 10 |
| frame-track block (camera / transform) | a3 s2..17, a4 track files | section 4 below |

## 4. Related non-container formats found in the same archives

### 4.1 Frame-track block [confirmed structure, a3 camera semantics likely]

A "track" is a fixed-stride array of per-frame float records preceded by a small table. It is used as the payload
of a3 slots 2..17 and as the whole file of 116 a4 files.

```
u32 type            // 2 in a3 slots, 1 in a4 files
u32 n_blocks        // a3: 1 (always) | a4: 1 (101 files), 2 (13 files), 4 (2 files)
{u32 flags; u32 size} pair[]   // a3: 8 identical pairs (0, capacity) at +0x08 (capacity = allocation hint, see below)
                               // a4: n_blocks pairs at +0x08; the blocks follow back to back from +0x48 and
                               //     sum(size) == file_len - 0x48 on all 116 files [confirmed]
a3 only: u16 cut[32] at +0x48 (cut table, see a3-scene-package.md); a3 block header is at +0x88
block header, 0x20 bytes (a3: +0x88, a4: +0x48 of the first block):
  u16 version = 1
  u16 k              // 4 (a3 camera: 7 floats = 28 bytes, stored in 32-byte records), 2 (a4: 6 floats = 24-byte records)
  u32 frames
  f32 0.9            // constant in all 487 a3 tracks and all 116 a4 files ("speed"?)  [hypothesis]
  u32 1, u32 0
  u32 128 | 256      // 128 in a4, 256 in a3  [hypothesis: record size in bits / flags]
  u32 bytes          // a3: frames*28, a4: frames*24 (confirmed on all)
  u32 0
frame data follows (a3: frames x 32 bytes: eye.xyz, target.xyz, fov, extra;  a4: frames x 24 bytes: pos.xyz, rot.xyz)
```

The total length is `round_up(0x88 + 0x20 + frames*32, 0x80)` for a3 (487/487 tracks) and `0x68 + frames*24` for the
single-block a4 files (101/101 exact). In a3 the pair size `capacity` is `>= 0x20 + 32*frames` in 485/487 tracks and
the same constant 13472 (= 0x20 + 32*420) appears in 122 tracks: it looks like a pre-sized runtime buffer. A frame count of 0 = the 256-byte stub `02000000 01000000 00 ...`.

### 4.2 The 116 non-container files in a4 [confirmed classification, likely semantics]

They are frame-track files with the layout above (type 1, k = 2). Population: 101 single-block files (e.g.
`a4/0003.bin`: 2400 frames, 57704 bytes), 13 two-block files (`[0x20000,size0][0,size1]`, e.g. `a4/0001.bin`)
and 2 four-block files (`a4/0781.bin`, `a4/0795.bin`: 4x500 frames). Values look like position (x, y, z in
roughly metre units, e.g. 11.8, 12.5, -8.3) + three angles; pairs of consecutive slots (`K+1`, `K+3` after the
container at `K`) belong to the same character. This is probably per-character trail/transform animation
(hypothesis). A4 owner: decode with the structure above; the sample reader is `a3_parse.parse_camera`, adapt the
stride.

## Appendix A - per-slot signature histograms (generated by `tools/chunks.py survey`)

Column "non-empty" is `non-empty chunks / files`. Signatures are the first 8 bytes of the chunk in hex.

#### a3, N = 20..28 aggregated, slots >= 21 folded (87 files)

| slot | non-empty | size min..max | top first-8-byte signatures (count) |
|---:|---:|---|---|
| 0 | 87/87 | 512..13184 | `8745567448000000` (86), `8745567440000000` (1) |
| 1 | 87/87 | 15616..1336832 | `4e0000009a8021ff` (8), `0c000000978021ff` (4), `270000008e8021ff` (3), `40000000908021ff` (2) |
| 2 | 87/87 | 8576..96256 | `0200000001000000` (87) |
| 3 | 53/87 | 256..57856 | `0200000001000000` (53) |
| 4 | 51/87 | 3200..57856 | `0200000001000000` (51) |
| 5 | 51/87 | 256..54016 | `0200000001000000` (51) |
| 6 | 48/87 | 256..68352 | `0200000001000000` (48) |
| 7 | 45/87 | 256..61056 | `0200000001000000` (45) |
| 8 | 41/87 | 256..50432 | `0200000001000000` (41) |
| 9 | 45/87 | 256..28032 | `0200000001000000` (45) |
| 10 | 40/87 | 256..6656 | `0200000001000000` (40) |
| 11 | 40/87 | 256..256 | `0200000001000000` (40) |
| 12 | 43/87 | 256..77056 | `0200000001000000` (43) |
| 13 | 41/87 | 256..77056 | `0200000001000000` (41) |
| 14 | 40/87 | 256..68096 | `0200000001000000` (40) |
| 15 | 40/87 | 256..56576 | `0200000001000000` (40) |
| 16 | 40/87 | 256..256 | `0200000001000000` (40) |
| 17 | 40/87 | 256..32256 | `0200000001000000` (40) |
| 18 | 87/87 | 128..419456 | `0100000080000000` (69), `0300000080000000` (9), `0200000080000000` (6), `0400000080000000` (2) |
| 19 | 0/87 | - | (always empty) |
| 20 | 25/87 | 29824..421504 | `mmp` (25) |
| 21+ | 92/92 | 5760..5760 | `0c02010032a0df3e` (18), `0e020100add98340` (12), `0c020100c2cc2c40` (9), `0d02000000000000` (9) |

a3 N=20 files (3): slots 0..19 as above; slot 20 absent.

#### a4, N = 11 (65 files)

| slot | non-empty | size min..max | top first-8-byte signatures (count) |
|---:|---:|---|---|
| 0 | 65/65 | 340096..4203520 | `090e1c0b00000400` (19), `090e1c0b00000500` (18), `090e1c0b00000300` (17), `090e1c0b00000200` (7) |
| 1 | 65/65 | 1792..191872 | `0000803f000080c1` (5), `0000803f0000a0c1` (4), `6666663f000090c1` (4), `cdcc4c40000080c1` (3) |
| 2 | 65/65 | 5760..5760 | `0c02000000000000` (6), `0c0201000e7baf40` (4), `0b02000000000000` (3), `130200009199193f` (2) |
| 3 | 0/65 | - | (always empty) |
| 4 | 0/65 | - | (always empty) |
| 5 | 0/65 | - | (always empty) |
| 6 | 0/65 | - | (always empty) |
| 7 | 0/65 | - | (always empty) |
| 8 | 0/65 | - | (always empty) |
| 9 | 0/65 | - | (always empty) |
| 10 | 62/65 | 15872..210304 | `mmp` (62) |

#### a5, N = 10 (380 files)

| slot | non-empty | size min..max | top first-8-byte signatures (count) |
|---:|---:|---|---|
| 0 | 378/380 | 256..1460352 | `090e1c0b00000201` (307), `4b4831310604d607` (51), `090e1c0b00000101` (13), `09081c0b00000201` (2) |
| 1 | 380/380 | 640..1850752 | `0000000000000000` (322), `31040000da95fdff` (1), `df000000c495fdff` (1), `a4000000fc7f21ff` (1) |
| 2 | 376/380 | 13056..250624 | `mmp` (322), `0300000020000000` (24), `0b00000040000000` (4), `1000000050000000` (3) |
| 3 | 311/380 | 128..46976 | `3030310d0a000000` (6), `3130310d0a000000` (6), `3030320d0a000000` (6), `3130320d0a000000` (6) |
| 4 | 310/380 | 6016..12672 | `0200000080000000` (309), `575f44454641554c` (1) |
| 5 | 323/380 | 128..21120 | `3030310a00000000` (12), `3030320a00000000` (12), `3030330a00000000` (12), `3030340a00000000` (12) |
| 6 | 172/380 | 2432..10240 | `mmp` (171), `7600000014000000` (1) |
| 7 | 43/380 | 1408..5504 | `mmp` (42), `436d644644617368` (1) |
| 8 | 323/380 | 3072..680064 | `0600000080000000` (322), `838c836f815b914f` (1) |
| 9 | 323/380 | 6400..347904 | `0600000080000000` (322), `5500000060010000` (1) |

#### a5, N = 6 (237 files)

| slot | non-empty | size min..max | top first-8-byte signatures (count) |
|---:|---:|---|---|
| 0 | 237/237 | 27008..2811648 | `090e1c0b00000102` (199), `090e1c0b00000202` (32), `09001c0800000102` (4), `090e1c0b00000302` (1) |
| 1 | 237/237 | 1024..1536 | `0000000000000000` (237) |
| 2 | 237/237 | 128..1792 | `000003fd14aea73f` (184), `000003fd3333b33f` (31), `000003e89a99993f` (22) |
| 3 | 237/237 | 128..128 | `300a000000000000` (30), `310a000000000000` (30), `320a000000000000` (30), `330a000000000000` (30) |
| 4 | 0/237 | - | (always empty) |
| 5 | 237/237 | 35328..121856 | `mmp` (237) |



## Appendix B - tools

```
python3 -I tools/chunks.py list    <file>...          # chunk table with offsets, lengths, signature
python3 -I tools/chunks.py extract <file> <outdir>    # NN.bin for every non-empty chunk
python3 -I tools/chunks.py survey  <dir> [N]          # histograms like appendix A
python3 -I tools/chunks.py check   <dir>...           # strict validation summary (exit status 1 if any file is not a container: expected for a4)
python3 -I tools/test_chunks.py                       # unit tests (SC3_A3_DIR=... also validates real a3 files)
```
