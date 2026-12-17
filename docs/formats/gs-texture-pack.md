# GS texture pack (`03 04 04 00`, "gstx")

Status: **layout CONFIRMED, texture decoding CONFIRMED (559 PNGs visually verified)**. Written by the olk-a2 analysis
(sub-archive #2 of `root.olk`, see [root-a2.md](root-a2.md)). Reference implementation: `tools/a2_gstx.py`
(parser + decoder) and `tools/gsmem.py` (PS2 GS local-memory emulator). The same container is also embedded inside
character/stage "model blobs" (see a3 docs / `tools/a3_parse.py`, which imports `a2_gstx`).

Evidence legend used below: **[C]** confirmed (decoded output verified visually and/or exhaustively over all samples),
**[L]** likely, **[H]** hypothesis.

## 1. What it is

A pack is a **pre-baked PS2 DMA program**: the file is laid out so that the runtime can kick the DMAC GIF channel
directly at the file image (`DMAtag` chain of `call`/`ret`/`cnt`/`ref` tags) and have every texture (image + CLUT)
uploaded into GS local memory (host -> local transfers, `BITBLTBUF/TRXPOS/TRXREG/TRXDIR` via A+D packets +
`GIFtag FLG=IMAGE`). A separate descriptor table holds, per texture, a ready-made 4-quadword GIF packet that
binds it (`TEX1_2`, `TEX0_2`, `CLAMP_2`) plus the real pixel size. [C]

There is no compression. The pixel data are *already GS-memory-swizzled*: 8-bit and 4-bit textures are uploaded as
`PSMCT32` images 1/4 (resp. 1/8) of the pixel size, so a file image is *not* a raster bitmap. To get a bitmap one has
to emulate GS memory (write PSMCT32, read PSMT8/PSMT4) - done in `tools/gsmem.py`. [C]

Versions seen: `0x00040403` (v3, 128 top-level files in a2 + all nested copies) and `0x00040402` (v2, 1 file: a2/0047,
build date 2003-07-11; A records are 12 bytes instead of 20). [C]

## 2. File layout (little endian)

```
0x00 u32  magic        0x00040403  (bytes 03 04 04 00)   v2: 0x00040402
0x04 u8   nA           number of DMA groups (A records)
0x05 u8   nB           number of descriptor entries (B)
0x06 u8   nC           number of C records (0, or 1 in a few files)
0x07 u8   0
0x08 u32  offA         file offset of A table      \
0x0c u32  offB         file offset of B table       | all four point into the
0x10 u32  offC         file offset of C table       | trailer at the end of the file
0x14 u32  offD         file offset of D (8 bytes)  /   (D is the last 8 bytes: offD + 8 <= file length)
0x18 8 bytes zero
0x20 ...  DMA programs (chain tags), then GIF packet headers, then padding, then descriptors,
          then palette data, then image data, then the trailer
```
Validated over all 129 top level packs + 11 nested packs: `offD + 8 == len` for every top-level file; for packs
embedded in chunk containers the chunk is padded after D (12..96 bytes). The first chain starts at 0x20 in 140/140
packs. [C]

### 2.1 Trailer

| table | entry | meaning |
|---|---|---|
| A (nA x 20 B; v2: 12 B) | `u32 chain_off, u32 next_segment, u16 count, u16 base_dbp, u32 tracks, u32 ntracks` | one **upload group** = its segment 0. `chain_off` = file offset of the segment's call...ret master list (0x20 for the first). `base_dbp` equals the lowest GS block address written by the group (e.g. 0x2c40 = 11328 for most packs: textures are loaded at VRAM block 0x2c40, after the 640x448x32 frame buffers; the engine rewrites it when it relocates the group, `0x1194f8`); `count` = texture count of the group (0x31 in 0000.bin; a5 packs: distinct `idx` of the group in 2,003 / 2,010), not exact in a2/0006 (second group: 15 CLUT uploads, count 1) [L]. `next_segment` -> linked list of segment records with the same 5-word layout (segment s = node s-1, engine `0x119410`) [C]; `tracks` / `ntracks` -> the segment's flip-book tracks `{u32 frames, u32 nframes}` ([stage-geometry.md](stage-geometry.md) 5) [C]. All three are 0 in a2 packs; segments are used by the stage packs and WEAP a5/0498, 0506 ([model.md](model.md) 6) |
| B (nB x u32) | `desc_offset \| 3` | file offset of a 64-byte descriptor (low nibble = 3, the data qword count of its GIF packet). In a2/0000 and nested a2/0005 chunk 3 there is one extra leading entry `0x400f` pointing at the same offset as entry 1 with nibble 0xf. The engine indexes this array directly (FUN_00119240: `B[id]`, address `& ~0xf`, `(nibble + 1)` qwords copied into the draw packet, then the caller's palette added to TEX0.CBP: `+ p` for PSMT4, `+ 4 p` for PSMT8), so a sprite id is the descriptor index + 1 for these packs [C code; C for a2/0000: the weapon trails' 8-frame flip-book ids 17..24 are its 8 fire descriptors, `motion-commands.md` 5] |
| C (nC x 8 B) | `u32 off, u32 n` | e.g. `(0x9700, 0x17)` in 0000, `(0x1580, 0xf<<16)` in 0006: `off` is the file offset of the first palette (CLUT) data blob; second word = a count. Purpose uncertain [H] |
| D (8 B) | `u32 {day, month, year16}`, `u32 {sec, min, hour, 0}` | **build time stamp**, e.g. `1a 01 d6 07 | 03 18 10 00` = 2006-01-26 16:24:03. Same packing as in `mmp` and the model blobs [C] |

### 2.2 DMA program (the chain at 0x20)

Tags are standard 128-bit DMAC tags (only the low 64 bits are used; `ID` in bits 28..30):

* master list: `call` tags (`ID=5`, `QWC=0`, `ADDR=offset of sub program`), one per texture or per texture pair,
  terminated by a `ret` (`ID=6`). The 0x20..N region of every pack is such a list (for 1-texture packs: `call 0x40`, `ret`).
* each sub program: `cnt` (`ID=1`, `QWC=6`) carrying
  `GIFtag(NLOOP=4, EOP=0, FLG=PACKED, NREG=1, REGS=A+D)` + 4 A+D entries `BITBLTBUF(0x50) TRXPOS(0x51) TRXREG(0x52) TRXDIR(0x53)`
  + `GIFtag(NLOOP=n, FLG=IMAGE)`; then `ref` (`ID=3`, `QWC=n`, `ADDR=file offset`) pointing to the pixel data;
  possibly a second cnt/ref (CLUT) and a final `ret`.
* the `GIFtag` high-bit padding of the *descriptor* header (see 2.3) is used by the game for extra fields; the upload
  tags are plain.

Upload kinds seen (`BITBLTBUF.DPSM`): `PSMCT32` (the common case: carries swizzled T8/T4/T8H data and CLUTs),
native `PSMT4` (a2/0304: 8 textures, VRAM reused each time) and `PSMT8H` (a2/0006). DBW is in units of 64 pixels. [C]

### 2.3 Texture descriptor (B entries, 64 bytes)

```
+0x00 u32  3                  GIFtag NLOOP=3
+0x04 u32  0x10008000         EOP=1, NREG=1, FLG=PACKED
+0x08 u8   0x0e               REGS[0]=A+D (rest of the REGS dword carries game data:)
+0x09 u8   slot               upload group (A record index) holding the texture [C: engine 0x1194f8, model.md 6]
+0x0a u8   idx                texture index within the group (1-based in a2/0000, 0-based elsewhere) [L; C for a5: model.md 6]
+0x0b u8   seg << 4           segment of that group (high nibble) [C: engine 0x1194f8]
+0x0c u16  width              real pixel width  (not bounded by the GS TW field)
+0x0e u16  height
+0x10 u64  TEX1_2  (typically 0x61: LCM=1, MMAG=1 linear, MMIN=1 linear, no mip)
+0x18 u64  0x15 | (CBP << 48)  A+D address (0x15 = TEX1_2); high 16 bits = CBP copy
+0x20 u64  TEX0_2  (TBP0, TBW, PSM, TW, TH, TCC, TFX, CBP, CPSM, CSM, CSA, CLD)
+0x28 u64  0x07              A+D address = TEX0_2
+0x30 u64  CLAMP_2 (clamp both axes, MAXU = w-1, MAXV = h-1)
+0x38 u64  0x09              A+D address = CLAMP_2
```
Context 2 registers are used in a2 packs. The packs embedded in model blobs (a3) use context 1 and 5 registers
(`TEX1_1, TEX0_1, CLAMP_1, ALPHA_1, TEST_1`) - see the a3 documentation. [C for a2 packs]

Formats found in `TEX0.PSM` over all 559 decoded textures: `PSMT8` (0x13), `PSMT4` (0x14), `PSMT8H` (0x1b), `PSMCT32` (0).
`TEX0.CPSM` is always `PSMCT32`, `CSM1`, `CSA=0`, `CLD=1`. Alpha is the GS range (0x80 = opaque); the exporter
doubles it to 0..255.

### 2.4 Stripped packs (render-target templates)

`a2/0033` (256x192 CT32) and `a2/0034` (128x96 CT32) are 304-byte packs whose `ref` points *past the end of the file*
(data stripped), TBP0 = 0x3d00. They are descriptors for textures produced at run time (frame-buffer copies,
probably the "wavy"/blur effects or replay thumbnails). [L]

## 3. Decoding recipe (what `gsmem.py` implements)

1. Allocate 1 M words (4 MiB) of GS local memory.
2. Replay every upload group in order (A table): PSMCT32 writes with the standard page/block/column tables
   (`BLOCK32`, `COL32`, 8x8 px block, 64x32 px page, `page = (y/32)*DBW + x/64`); T4/T8/T8H uploads similarly.
   Groups and segments may write the same blocks: a model / stage descriptor is decoded after segment 0 of all groups **and then its own
   (group, segment) and frame 0 of that segment's flip-book tracks** (`a2_gstx.slot_vram`, [model.md](model.md) 6); replaying all groups into
   one memory turns the overwritten textures into noise. [C]
3. For each descriptor: read `TEX0`: PSMT8 -> 16x16 px block, 128x64 px page, `page = (y/64)*(TBW/2) + x/128`
   (note **TBW counts 64 px units, but a T8/T4 page is 128 px wide**), block table `BLOCK8` (= `BLOCK32`),
   in-block column swizzle (formula in `gsmem._col8`); PSMT4 -> 32x16 block, 128x128 page, `BLOCK4` table (`_col4`).
4. Palette (CSM1, CT32): the CLUT is a CT32 image of buffer width 1 at CBP: 16x16 px (256 entries) or 8x2 px (16).
   Entry *i* is the raster pixel `(i % W, i / W)` read through normal CT32 addressing, **and for 256-colour
   palettes the entry index has bits 3 and 4 swapped** (`i' = (i & 0xe7) | ((i & 8) << 1) | ((i & 0x10) >> 1)`).
   Evidence: total-variation smoothness of the decoded bitmaps - the "raster + swap34" model is 1.6-2.3x smoother than any
   other tested model on every texture (a2/0050 tv 2.55e7 vs 4.09e7 for "linear words"), and the portraits
   a2/0118 turn from colour noise into clean faces. [C]
5. For PSMT8H/T4HL/T4HH the index is the upper byte / nibble of the CT32 pixel at `TBP0` (raster layout of CT32, TBW in
   64 px units). [C] (a2/0006: 15 UI sprites)
6. Full-screen images (640x448, a2/0030, 0046-0114, 0305-0374, nested 0021 c1): PSMT8 uploaded as a **320x224 PSMCT32
   image** (DBW 5) - 286720 bytes - and sampled as PSMT8 with TBW=10, TW=10 (1024), TH=9 (512). [C]

The self-test in `gsmem.py` checks that all block/column tables are bijections and a few recalled PCSX2 reference rows.
The T8/T4 column tables were derived from the structural pattern (rotation by 4 px per odd column) and are proven
correct by the decoded images (not just by the self-test).

Open details: `CSA != 0` 16-colour CLUT sub-selection is implemented but never exercised; PSMCT16/PSMCT24 textures do
not occur in a2.

## 4. Tool usage

```
python3 -I tools/a2_gstx.py <pack.bin> <outdir>      # decode a single pack to tex000.png ...
python3 -I tools/a2_parse.py tex <a2_dir> <outdir>   # all packs incl. packs inside chunk containers (559 textures)
python3 -I tools/a2_parse.py tree <a2_dir> 0118      # print per-texture tbp0/tbw/cbp, dims, formats
```
Library: `a2_gstx.parse(bytes)`, `a2_gstx.iter_textures(bytes, info)`, `a2_gstx.tex0_fields`,
`a2_gstx.decode_texture(gsmem, tex0_fields, w, h)` -> RGBA numpy array, `a2_gstx.stamp(u32, u32)`.

Sample sheets (small PNGs): `docs/samples/a2/*.png`.
