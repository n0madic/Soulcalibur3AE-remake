#!/usr/bin/env python3
"""Tests for sys_font.py: the glyph layout (FUN_0011bb30) and the palette pages on synthetic data; with SC3_B03_IMAGE=<the flat
B03 image> the real fonts too.  Run: python3 -I tools/test_sys_font.py"""
import contextlib
import io
import os
import struct
import sys
import unittest

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sys_font as S  # noqa: E402


def rect(table, c):
    return table[c]


class LayoutTests(unittest.TestCase):
    # a record: list pointer, line, x 10, y 20, glyph 4 x 5, cell 4 x 5, 3 a row, gaps 1 / 2, cased, fallback '?', no accents
    REC = (0, 1.0, 10, 20, 4, 5, 4, 5, 3, 1, 2, 1, ord('?'), 0)

    def layout(self, rec, chars, accents=b'\0' * 64):
        t = [None] * 256
        S._layout(rec, chars, t, True, accents)
        return t

    def test_cells_run_in_rows(self):
        t = self.layout(self.REC, b'ABCD?')
        self.assertEqual(t[ord('A')], [11, 22, 16, 28])        # origin + gaps, glyph + 1 texel
        self.assertEqual(t[ord('B')], [16, 22, 21, 28])        # + glyph width + gap x
        self.assertEqual(t[ord('D')], [11, 29, 16, 35])        # the fourth wraps: + glyph height + gap y
        self.assertEqual(t[ord('?')], [16, 29, 21, 35])

    def test_unmapped_codes_take_the_fallback(self):
        t = self.layout(self.REC, b'AB?%')
        self.assertEqual(t[ord('Z')], t[ord('?')])
        self.assertEqual(t[0x7f], t[ord('%')])                 # the fixed copies: 0x7f <- '%', 0x9f <- the old 0x7f (here
        self.assertEqual(t[0x9f], t[ord('A')])                 # unmapped: the first cell, before the fallback runs)

    def test_uncased_fonts_share_the_capitals(self):
        rec = self.REC[:11] + (0,) + self.REC[12:]
        t = self.layout(rec, b'AB?')
        self.assertEqual(t[ord('a')], t[ord('A')])
        self.assertEqual(self.layout(self.REC, b'AB?')[ord('a')], self.layout(self.REC, b'AB?')[ord('?')])

    def test_accented_codes_take_the_accent_glyph(self):
        rec = self.REC[:13] + (1,)
        accents = bytes([0xa8]) + b'\0' * 63
        t = self.layout(rec, bytes([ord('A'), 0xa8, ord('?')]), accents)
        self.assertEqual(t[0xc0], t[0xa8])
        self.assertEqual(t[0xc1], t[ord('?')])

    def test_pages_carry_the_palette_and_alpha(self):
        idx = np.zeros((4, 4), np.uint8)
        idx[1, 2] = 3
        pal = np.zeros((1, 16, 4), np.uint8)
        pal[0, 3] = (10, 20, 30, S.GS_ONE)
        pal[0, 0] = (5, 5, 5, 0)
        png = S.pages(idx, pal)[0]
        im = Image.open(io.BytesIO(png)).convert('RGBA')
        self.assertEqual(im.getpixel((2, 1)), (10, 20, 30, 255))
        px = im.getpixel((0, 0))
        assert isinstance(px, tuple)
        self.assertEqual(px[3], 0)


class NameTests(unittest.TestCase):
    def test_names_take_the_records_kerned_name(self):
        img = bytearray(S.PROFILE_OF - S.BASE + 0x1000)               # the text at 0x42b000, past the id table
        img[S.PROFILE_OF - S.BASE + 1] = 2                      # id 1 -> record 2
        img[S.PROFILE_OF - S.BASE + 5] = S.PROFILE_NONE        # id 5: no record
        text = 0x42b000
        img[text - S.BASE:text - S.BASE + 8] = b'A$l2B\xc4\0\0'
        struct.pack_into('<I', img, S.PROFILES - S.BASE + S.PROFILE_SIZE * 2 + S.PROFILE_KERNED, text)
        struct.pack_into('<I', img, S.PROFILES - S.BASE + S.PROFILE_KERNED, text + 6)   # record 0: an empty name
        n = S.names(bytes(img))
        self.assertEqual(len(n), S.FIGHTER_IDS)
        self.assertEqual(n[1], 'A$l2B\xc4')                     # latin-1: the code 0xc4 stays one character
        self.assertEqual(n[5], '')
        self.assertEqual(n[0], '')


class TextTableTests(unittest.TestCase):
    def test_the_accent_bases_the_kerning_nibbles_and_the_shifts(self):
        img = bytearray(S.KERN_TABLE[0] - S.BASE + S.KERN_TABLE[1] + 4)
        for key, (a, n) in (('a', S.ACCENT_BASES), ('k', S.KERN_TABLE)):
            img[a - S.BASE:a - S.BASE + n] = bytes((i + ord(key)) & 0xff for i in range(n))
        text = 0x42b000                                         # the two shift strings, by their pointers
        img[text - S.BASE:text - S.BASE + 6] = b'\xc0\0gy\0\0'
        struct.pack_into('<I', img, S.SHIFTS['raised'] - S.BASE, text)
        struct.pack_into('<I', img, S.SHIFTS['lowered'] - S.BASE, text + 2)
        t = S.text_tables(bytes(img))
        self.assertEqual((bytes.fromhex(t['raised']), bytes.fromhex(t['lowered'])), (b'\xc0', b'gy'))
        self.assertEqual(bytes.fromhex(t['accents']), bytes((i + ord('a')) & 0xff for i in range(64)))
        self.assertEqual(bytes.fromhex(t['kern']), bytes((i + ord('k')) & 0xff for i in range(26 * 13)))


@unittest.skipUnless(os.environ.get('SC3_B03_IMAGE'), 'SC3_B03_IMAGE not set')
class RealFontTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            cls.img = f.read()
        cls.fonts = S.fonts(cls.img)

    def test_the_large_font(self):
        f = self.fonts[2]
        self.assertEqual((f['cell'], f['shift']), ([49, 45], 10.0))
        self.assertEqual(f['rects'][4 * ord('A'):4 * ord('A') + 4], [1, 1, 51, 47])
        self.assertEqual(f['rects'][4 * ord('S'):4 * ord('S') + 4], [401, 47, 451, 93])
        self.assertEqual(f['widths'][2 * ord('S'):2 * ord('S') + 2], [5, 41])
        self.assertEqual(f['widths'][2 * 0x20 + 1], 16)

    def test_the_shifted_letters(self):
        # regression: the table DAT_003933e0 was read as empty; FUN_0011be38 fills it at boot from these strings
        t = S.text_tables(self.img)
        self.assertEqual(bytes.fromhex(t['lowered']), b',gpqy\xc7\xe7')
        self.assertEqual(len(bytes.fromhex(t['raised'])), 21)

    def test_the_names(self):
        n = S.names(self.img)
        self.assertEqual(n[1], 'MI$l2T$l3S$l4U$l2R$l7U$l3G$l2I')     # Mitsurugi, profile 1
        self.assertEqual(n[0x13], 'INF$l2E$l4RN$l3O')                # Inferno, profile 200
        self.assertEqual(n[0x60], '')                               # the ids 0x60 .. 0x7f have no record
        self.assertEqual(sum(1 for v in n if '$l' in v), 71)

    def test_the_sheet(self):
        idx, pal = S.sheet(self.img)
        self.assertEqual(idx.shape, (S.SHEET[1], S.SHEET[0]))
        self.assertEqual(pal.shape, (16, 16, 4))
        self.assertEqual(int(pal[7, 15, 0]), 254)              # palette 7, the title's silver
        self.assertEqual([int(a) for a in pal[0, :6, 3]], [0, 88, 114, 30, 59, 128])
        self.assertGreater(int(np.count_nonzero(idx[:45, :50])), 500)   # the large 'A'


class CliTests(unittest.TestCase):
    def test_png_needs_its_directory(self):
        # regression: `--png` as the last argument raised IndexError (after the glb was written); now the usage, before any work
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(S.main(['sys_font.py', 'no_such.bin', 'out.glb', '--png']), 2)


if __name__ == '__main__':
    unittest.main()
