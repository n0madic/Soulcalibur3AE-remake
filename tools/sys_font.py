#!/usr/bin/env python3
"""The game's system fonts (docs/05-rendering-audio-ui.md 4.1): the texture package the executable carries at B03 0x3a1010, its
six font records, character lists and width tables, as a glb whose root carries `extras.sc3_font`.

FUN_0011be38 relocates the package (FUN_00118d40) and uploads it: its DMA chain sends a 256 x 224 PSMCT32 block (package +0xd80,
0x38000 bytes) to DBP 0x3c00, DBW 4, and sixteen 8 x 2 PSMCT32 CLUTs (+0x980 + 0x40 i) to DBP 0x3bf0 + i.  The text engine
samples the block as PSMT4 at TBP 0x3c00, TBW 8 (FUN_0011bb30 divides u by 512 and v by 1024; 896 rows are uploaded) through
CLUT 0x3bf0 + the colour code (`$c<n>`; FUN_0011be38's TEX2 table at 0x4e4ee8, 16 a font).  FUN_00120540 writes the six font
records (28 bytes at 0x4e4e40): 0 small (`$s`), 1 medium (`$m`), 2 large (`$l`), 3 kana, 4 / 5 the namco logo; FUN_0011bb30
lays each record's character list out on the sheet (the glyph rectangles, one per byte code), PTR_DAT_00392e28 points to each
font's 256 (left offset, width) byte pairs for the proportional pitch (`$P1`).

    python3 -I tools/sys_font.py <SC3AC10.BIN> <out.glb> [--png <dir>]      # --png also writes the 16 palette pages
"""
import base64
import io
import os
import struct
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from gltf import Gltf  # noqa: E402
from gsmem import GSMem  # noqa: E402

BASE = 0x100000                       # the EE image's load address
PACKAGE = 0x3a1010                    # the texture package (type 3, relocated by FUN_00118d40)
IMAGE = (0xd80, 256, 224)             # package offset, PSMCT32 width and height of the glyph block
CLUT = (0x980, 0x40, 16)              # package offset, stride, count: 8 x 2 PSMCT32 each
DBP, DBW = 0x3c00, 4
TBP, TBW, CBP = 0x3c00, 8, 0x3bf0
SHEET = (512, 896)                    # the PSMT4 view: 512 wide (UV / 512, / 1024), 896 rows uploaded
GS_ONE = 0x80                         # the GS's alpha 1.0
WIDTHS = 0x392228                     # PTR_DAT_00392e28: 6 x 256 x (left offset, width) bytes
WIDTHS_STRIDE = 0x200
ACCENTS = 0x3921d0                    # 0xc0 .. 0xff: the accent glyph FUN_0011bb30 copies for a record with +0x19 set
ACCENT_FIRST = 0xc0
ACCENT_BASES = (0x4bcf20, 0x100 - ACCENT_FIRST)   # PTR_PTR_003921c8: the base letter of each byte 0xc0 .. 0xff, 0 none
KERN_TABLE = (0x4c7478, 26 * 13)      # DAT_004c7478: FUN_001f07b0's kerning nibbles, 'A' .. 'Z' by 'A' .. 'Z'
# FUN_0011be38 fills the shift table DAT_003933e0 from two strings (pointers): +1 the accented capitals, drawn higher, -1 the
# letters with a descender, drawn lower in a font with the accent flag (FUN_0011e120)
SHIFTS = {'raised': 0x3921c0, 'lowered': 0x3921c4}
# FUN_00120540 (B03 0x120540): per font the pointer to its character list, then the record's fields: the shift in pixels (+8,
# FUN_0011cb58: the state's +0x60), the sheet origin x, y (+0xc / +0xe), the glyph's width and height on the sheet (+0x10 / +0x11), the cell width and height
# (+0x12 / +0x13: the fixed pitch and the line height), glyphs a row (+0x14), the gaps x, y (+0x15 / +0x16), cased (+0x17:
# 0 maps a .. z to A .. Z's glyphs), the fallback code for unmapped bytes (+0x18) and the accent flag (+0x19).
RECORDS = [
    (0x392214, 2.0, 0, 694, 14, 18, 14, 18, 31, 2, 2, 2, 0x24, 0),
    (0x392210, 4.0, 0, 460, 20, 24, 20, 24, 23, 2, 2, 2, 0x24, 0),
    (0x392218, 10.0, 0, 0, 49, 45, 49, 45, 10, 1, 1, 1, 0x2d, 1),
    (0x39221c, 0.0, 0, 813, 20, 24, 20, 24, 23, 2, 2, 1, 0, 0),
    (0x392220, 0.0, 241, 415, 42, 24, 76, 43, 6, 2, 0, 0, 0, 0),
    (0x392224, 0.0, 241, 415, 42, 24, 42, 24, 6, 2, 0, 0, 0, 0),
]
PROFILES = 0x42a200                   # PTR_DAT_0042a200: the profile records, four string pointers each
PROFILE_SIZE = 16
PROFILE_UPPER = 4                     # the record's name in capitals (sc3_profile_name_upper)
PROFILE_KERNED = 0xc                  # the record's hand-kerned name (FUN_001f0b20)
PROFILE_OF = 0x42ae90                 # DAT_0042ae90: a fighter id below 0x80 -> its record (sc3_profile_id_for_fighter)
PROFILE_NONE = 0x3e                   # sc3_profile_record: no record (FUN_001f0b20 kerns the Legend record's name, FUN_002ffac8)
FIGHTER_IDS = 0x80
SHARED = {5: 4}                       # FUN_0011be38: font 5 writes into font 4's table, without its reset and fallback


def exe_image(path):
    """SC3AC10.BIN -> the flat EE image (base 0x100000; tools/sc3ac_crypt.py)."""
    import nlz
    import sc3ac_crypt
    with open(path, 'rb') as f:
        plain = sc3ac_crypt.decrypt(f.read())
    return nlz.nlz_decode(plain, 4)[0]


def _u32(img, a):
    return struct.unpack_from('<I', img, a - BASE)[0]


def _cstr(img, a):
    o = a - BASE
    return img[o:img.index(b'\0', o)]


def sheet(img):
    """-> (indices uint8 [896, 512], palettes uint8 [16, 16, 4] with the GS alpha 0 .. 0x80)."""
    p = PACKAGE - BASE
    off, w, h = IMAGE
    g = GSMem()
    g.write32(DBP, DBW, 0, 0, w, h, img[p + off:p + off + w * h * 4])
    coff, stride, n = CLUT
    for i in range(n):
        g.write32(CBP + i, 1, 0, 0, 8, 2, img[p + coff + i * stride:p + coff + (i + 1) * stride])
    return g.read4(TBP, TBW, *SHEET), np.stack([g.clut(CBP + i, 16) for i in range(n)])


def _layout(rec, chars, table, fresh, accents):
    """FUN_0011bb30: lay `chars` out on the sheet into `table` (256 x [u0, v0, u1, v1] texels)."""
    _, _, x, y, gw, gh, _, _, per_row, gap_x, gap_y, cased, fallback, accent = rec
    u0, v0 = x + gap_x, y + gap_y
    first = [u0, v0, u0 + gw + 1, v0 + gh + 1]
    mapped = [False] * 256
    if fresh:
        for c in range(256):
            table[c] = list(first)
    u, v, left = u0, v0, per_row
    for c in chars:
        r = [u, v, u + gw + 1, v + gh + 1]
        table[c] = r
        mapped[c] = True
        if cased == 0 and 0x40 < c < 0x5b:
            table[c + 0x20] = list(r)
            mapped[c + 0x20] = True
        left -= 1
        if left == 0:
            left, u, v = per_row, u0, v + gh + gap_y
        else:
            u += gw + gap_x
    if accent:
        for i, b in enumerate(accents):
            if (b + 0x58) & 0xff < 5:
                table[ACCENT_FIRST + i] = list(table[b])
                mapped[ACCENT_FIRST + i] = True
    table[0x9f] = list(table[0x7f])
    mapped[0x7f] = True
    table[0x7f] = list(table[0x25])
    mapped[0x9f] = True
    if fresh and fallback:
        for c in range(256):
            if not mapped[c]:
                table[c] = list(table[fallback])


def fonts(img):
    """The six fonts: per font {cell: [w, h], glyph: [w, h], shift, rects: 256 x 4 ints, widths: 256 x 2 ints}."""
    accents = img[ACCENTS - BASE:ACCENTS - BASE + 0x100 - ACCENT_FIRST]
    tables = {}
    out = []
    for f, rec in enumerate(RECORDS):
        own = SHARED.get(f, f)
        if own not in tables:
            tables[own] = [None] * 256
        _layout(rec, _cstr(img, _u32(img, rec[0])), tables[own], own == f, accents)
    for f, rec in enumerate(RECORDS):
        w = img[WIDTHS - BASE + f * WIDTHS_STRIDE:WIDTHS - BASE + (f + 1) * WIDTHS_STRIDE]
        out.append(dict(cell=[rec[6], rec[7]], glyph=[rec[4], rec[5]], shift=rec[1],
                        rects=[int(v) for r in tables[SHARED.get(f, f)] for v in r], widths=list(w)))
    return out


def profile_strings(img, field):
    """The string at `field` of the profile record of each fighter id below 0x80 (sc3_profile_id_for_fighter, latin-1 codes),
    '' for the ids without a record (PROFILE_NONE)."""
    out = []
    for i in range(FIGHTER_IDS):
        p = img[PROFILE_OF - BASE + i]
        at = PROFILES + PROFILE_SIZE * p + field
        out.append('' if p == PROFILE_NONE else _cstr(img, _u32(img, at)).decode('latin-1'))
    return out


def names(img):
    """FUN_001f0b20's names of the fighter ids below 0x80: the profile record's hand-kerned name (+0xc)."""
    return profile_strings(img, PROFILE_KERNED)


def text_tables(img):
    """The text engine's byte tables as hex: the accented bytes' base letters, the kerning nibbles and the bytes drawn higher
    (`raised`) and lower (`lowered`) by the font's shift."""
    out = {key: img[a - BASE:a - BASE + n].hex() for key, (a, n) in (('accents', ACCENT_BASES), ('kern', KERN_TABLE))}
    out.update({key: _cstr(img, _u32(img, p)).hex() for key, p in SHIFTS.items()})
    return out


def pages(indices, palettes):
    """One indexed PNG a palette (the alpha in tRNS, 0x80 -> 255): Godot expands it to RGBA on load."""
    out = []
    for pal in palettes:
        im = Image.fromarray(indices, 'P')
        im.putpalette([int(c) for c in pal[:, :3].reshape(-1)])
        alpha = bytes(int(round(min(int(a), GS_ONE) * 255 / GS_ONE)) for a in pal[:, 3])
        b = io.BytesIO()
        im.save(b, 'PNG', transparency=alpha, optimize=True)
        out.append(b.getvalue())
    return out


def font_gltf(img, name='sys_font'):
    """The fonts as an empty glb whose root carries `extras.sc3_font` = {size, pages: [16 PNG base64], fonts: [6], names: [128]
    (the fighter ids' hand-kerned names), accents, kern, raised, lowered (`text_tables`)}."""
    indices, palettes = sheet(img)
    pngs = pages(indices, palettes)
    font = dict(size=list(SHEET), pages=[base64.b64encode(p).decode('ascii') for p in pngs], fonts=fonts(img), names=names(img), **text_tables(img))
    g = Gltf()
    g.scene([g.node(name, extras=dict(sc3_font=font))])
    return g, dict(pages=len(pngs), fonts=len(font['fonts']), glyphs=int(np.count_nonzero(indices)))


def main(argv):
    png = argv.index('--png') + 1 if '--png' in argv else None
    if len(argv) < 3 or (png is not None and png >= len(argv)):      # --png needs its directory
        print(__doc__)
        return 2
    img = exe_image(argv[1])
    g, info = font_gltf(img)
    g.write(argv[2])
    if png is not None:
        d = argv[png]
        os.makedirs(d, exist_ok=True)
        for i, p in enumerate(pages(*sheet(img))):
            with open(os.path.join(d, 'sys_font_%02d.png' % i), 'wb') as f:
                f.write(p)
    print(info)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
