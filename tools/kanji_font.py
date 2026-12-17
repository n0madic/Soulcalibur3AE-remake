#!/usr/bin/env python3
"""The second text engine's font (docs/05-rendering-audio-ui.md 4.3): the atlas and glyph info of a2/0017 and the engine's code
tables in the executable, as a glb whose root carries `extras.sc3_kanji_font`.

a2/0017 is a chunk container of two chunks (the console build's host files `kanji/gt2/kanjifont.vgs` and `kanjiinfo.bin`,
FUN_00136b10).  Chunk 0 is a GS texture pack (tools/a2_gstx.py): one 1024 x 512 PSMT4 image and three descriptors that differ in
their CLUT only; the CLUTs of the first two read the 4-bit index's high and low two bits, so the image holds two pages of 2-bit
glyphs (FUN_001389f0 draws page p through descriptor p, FUN_00117708), the third is a grey ramp nothing draws with.  Each page is
a grid of 51 x 25 cells of 20 x 20 texels from texel (1, 1): glyph i < 1275 lies on page 0 at cell i, glyph i >= 1275 on page 1
at cell i - 1275 (FUN_0013a0d8).  Chunk 1 (magic 0x466353a5) is the glyph info: u16 width, height at +4 (FUN_00136aa8 writes the
texture's there), u32 count at +8, u32 offsets of the metrics (+0xc) and of a second table (+0x10, only tested for null); a
metrics byte per glyph index holds the blank columns left (high nibble) and right (low nibble) of the 21-wide cell.

The executable maps a byte to a glyph code (u16 at 0x3999a0: the single-byte path of FUN_00138ea8, every byte in the Latin
languages) and a code to a glyph index (FUN_0013a0d8): group g = min((code >> 11) & 15, 4), index = base[g] + ((code >> 3) &
0xfff) - 256 g with the five bases at 0x399988 (u16, a 4-byte stride); 0x8007 and 0x8807 are the space.

    python3 -I tools/kanji_font.py <a2/0017.bin> <SC3AC10.BIN> <out.glb> [--png <dir>]   # --png also writes the two pages
"""
import base64
import os
import struct
import sys
from typing import Any

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import a2_gstx  # noqa: E402
import sys_font  # noqa: E402
from chunks import split  # noqa: E402
from gltf import Gltf  # noqa: E402

BASE = sys_font.BASE
CODES = 0x3999a0                      # 256 u16: a byte's glyph code (FUN_00138ea8)
GROUPS = (0x399988, 4, 5)             # the glyph index bases of the code groups (FUN_0013a0d8): address, stride, count
INFO_MAGIC = 0x466353a5
CELL = 20                             # the grid's pitch and the glyph's height
COLUMNS = 51                          # cells a row
PAGE = 1275                           # glyphs a page (51 x 25)
PAGES = 2                             # the descriptors FUN_001389f0 draws with: page 0 high bits, page 1 low bits


def atlas(pack):
    """Chunk 0 -> (indices uint8 [h, w] of the PSMT4 image, palettes uint8 [PAGES, 16, 4] with the GS alpha 0 .. 0x80)."""
    info = a2_gstx.parse(pack)
    descs = info['descs']
    if len(descs) < PAGES:
        raise ValueError('a2/0017: %d texture descriptors, %d expected' % (len(descs), PAGES))
    g = None
    for _, g in a2_gstx.iter_textures(pack, info):
        pass
    if g is None:
        raise ValueError('a2/0017: the texture pack uploads nothing')
    first = descs[0]
    tx = a2_gstx.tex0_fields(first['tex0'])
    if tx['psm'] != 0x14:
        raise ValueError('a2/0017: PSM %#x, PSMT4 expected' % tx['psm'])
    indices = g.read4(tx['tbp0'], tx['tbw'], first['w'], first['h'])
    pals = []
    for d in descs[:PAGES]:
        t = a2_gstx.tex0_fields(d['tex0'])
        pals.append(g.clut(t['cbp'], 16, t['csa']))
    return indices, np.stack(pals)


def glyph_info(chunk) -> dict[str, Any]:
    """Chunk 1 -> {size: [w, h], metrics: [count bytes]}."""
    magic, w, h, count, moff, _ = struct.unpack_from('<IHHIII', chunk, 0)
    if magic != INFO_MAGIC:
        raise ValueError('a2/0017 chunk 1: magic %#x' % magic)
    if moff + count > len(chunk):
        raise ValueError('a2/0017 chunk 1: %d metrics at %#x past its end' % (count, moff))
    return dict(size=[w, h], metrics=list(chunk[moff:moff + count]))


def code_tables(img):
    """The executable's tables: (256 byte codes, the group bases)."""
    codes = list(struct.unpack_from('<256H', img, CODES - BASE))
    a, stride, n = GROUPS
    return codes, [struct.unpack_from('<H', img, a - BASE + i * stride)[0] for i in range(n)]


def glyph_index(code, groups):
    """FUN_0013a0d8: a glyph code -> its index (page = index >= PAGE), or None for the space."""
    if code in (0x8007, 0x8807):
        return None
    g = min((code >> 11) & 15, len(groups) - 1)
    return (groups[g] + ((code >> 3) & 0xfff) - 256 * g) & 0xffff


def font_gltf(data, img, name='kanji_font'):
    """a2/0017 + the EE image -> (an empty glb whose root carries `extras.sc3_kanji_font`, info)."""
    ch = split(data, strict=False)     # 0017's first chunk is at 0x10, not 0x80 (formats/root-a2.md 4)
    if len(ch) < 2:
        raise ValueError('a2/0017: %d chunks, 2 expected' % len(ch))
    indices, palettes = atlas(ch[0])
    gi = glyph_info(ch[1])
    codes, groups = code_tables(img)
    pngs = sys_font.pages(indices, palettes)
    font = dict(size=[int(indices.shape[1]), int(indices.shape[0])], cell=CELL, columns=COLUMNS, page=PAGE,
                pages=[base64.b64encode(p).decode('ascii') for p in pngs], metrics=gi['metrics'], codes=codes, groups=groups)
    g = Gltf()
    g.scene([g.node(name, extras=dict(sc3_kanji_font=font))])
    return g, dict(pages=len(pngs), glyphs=len(gi['metrics']))


def main(argv):
    png = argv.index('--png') + 1 if '--png' in argv else None
    if len(argv) < 4 or (png is not None and png >= len(argv)):      # --png needs its directory
        print(__doc__)
        return 2
    with open(argv[1], 'rb') as f:
        data = f.read()
    img = sys_font.exe_image(argv[2])
    g, info = font_gltf(data, img)
    g.write(argv[3])
    if png is not None:
        d = argv[png]
        os.makedirs(d, exist_ok=True)
        for i, p in enumerate(sys_font.pages(*atlas(split(data, strict=False)[0]))):
            with open(os.path.join(d, 'kanji_font_%d.png' % i), 'wb') as f:
                f.write(p)
    print(info)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
