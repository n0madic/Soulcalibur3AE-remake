#!/usr/bin/env python3
"""Tests for kanji_font.py: the code -> glyph index rule (FUN_0013a0d8), the glyph info chunk and the code tables on synthetic data;
with SC3_A2_DIR=<a2 slots> and SC3_B03_IMAGE=<the flat B03 image> the real atlas and tables too.
Run: python3 -I tools/test_kanji_font.py"""
import contextlib
import io
import json
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kanji_font as K  # noqa: E402

GROUPS = [0, 0, 153, 255, 425]          # B03 0x399988


class IndexTests(unittest.TestCase):
    def test_group_0_is_the_code_over_8(self):
        self.assertEqual(K.glyph_index(0x810f, GROUPS), 33)          # 'A': (0x810f >> 3) & 0xfff
        self.assertEqual(K.glyph_index(0x8077, GROUPS), 14)          # '.'

    def test_the_space_has_no_glyph(self):
        self.assertIsNone(K.glyph_index(0x8007, GROUPS))
        self.assertIsNone(K.glyph_index(0x8807, GROUPS))
        self.assertEqual(K.glyph_index(0x800f, GROUPS), 1)

    def test_higher_groups_start_at_their_base(self):
        self.assertEqual(K.glyph_index(0x90af, GROUPS), 153 + 0x215 - 0x200)
        self.assertEqual(K.glyph_index(0x9807, GROUPS), 255)
        self.assertEqual(K.glyph_index(0xa007, GROUPS), 425)
        self.assertEqual(K.glyph_index(0xf807, GROUPS), 425 + 0xf00 - 0x400)    # groups past 4 take group 4's base


class InfoTests(unittest.TestCase):
    @staticmethod
    def chunk(metrics):
        return struct.pack('<IHHIII', K.INFO_MAGIC, 1024, 512, len(metrics), 0x14, 0x14 + len(metrics)) + bytes(metrics) + b'\0' * 4

    def test_the_metrics_follow_the_header(self):
        gi = K.glyph_info(self.chunk([0x12, 0x34, 0x9f]))
        self.assertEqual(gi, dict(size=[1024, 512], metrics=[0x12, 0x34, 0x9f]))

    def test_a_wrong_magic_or_short_chunk_fails(self):
        c = self.chunk([1, 2])
        with self.assertRaises(ValueError):
            K.glyph_info(b'\0' * 4 + c[4:])
        with self.assertRaises(ValueError):
            K.glyph_info(c[:0x15])

    def test_the_code_tables_come_from_the_image(self):
        img = bytearray(0x300000)
        struct.pack_into('<256H', img, K.CODES - K.BASE, *range(0x8000, 0x8100))
        for i, b in enumerate(GROUPS):
            struct.pack_into('<HH', img, K.GROUPS[0] - K.BASE + 4 * i, b, 0xffff)
        codes, groups = K.code_tables(bytes(img))
        self.assertEqual((codes[0x41], codes[255], groups), (0x8041, 0x80ff, GROUPS))


@unittest.skipUnless(os.environ.get('SC3_A2_DIR') and os.environ.get('SC3_B03_IMAGE'), 'SC3_A2_DIR / SC3_B03_IMAGE not set')
class RealFontTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(os.path.join(os.environ['SC3_A2_DIR'], '0017.bin'), 'rb') as f:
            cls.data = f.read()
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            cls.img = f.read()
        cls.ch = K.split(cls.data, strict=False)

    def test_the_tables(self):
        codes, groups = K.code_tables(self.img)
        self.assertEqual(groups, GROUPS)
        self.assertEqual([codes[c] for c in b' A$\\'], [0x8007, 0x810f, 0x84a7, 0x849f])
        gi = K.glyph_info(self.ch[1])
        self.assertEqual((gi['size'], len(gi['metrics'])), ([1024, 512], 2601))
        i = K.glyph_index(codes[ord('A')], groups)
        assert i is not None
        m = gi['metrics'][i]
        self.assertEqual((m >> 4, m & 15), (1, 2))                       # 'A': 18 of the 21 columns

    def test_two_pages_in_the_index_bits(self):
        idx, pal = K.atlas(self.ch[0])
        self.assertEqual((idx.shape, pal.shape), ((512, 1024), (2, 16, 4)))
        self.assertEqual([int(a) for a in pal[0, ::4, 3]], [0, 35, 89, 128])     # page 0: the high two bits
        self.assertEqual([int(a) for a in pal[1, :4, 3]], [0, 35, 89, 128])      # page 1: the low two bits
        a = idx[1 + 20 * (33 // K.COLUMNS):21 + 20 * (33 // K.COLUMNS), 1 + 20 * (33 % K.COLUMNS):22 + 20 * (33 % K.COLUMNS)]
        self.assertGreater(int(((a >> 2) == 3).sum()), 60)               # 'A' on page 0

    def test_the_glb(self):
        g, info = K.font_gltf(self.data, self.img)
        self.assertEqual(info, dict(pages=2, glyphs=2601))
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'kanji_font.glb')
            g.write(p)
            with open(p, 'rb') as f:
                b = f.read()
        n = struct.unpack_from('<I', b, 12)[0]
        e = json.loads(b[20:20 + n])['nodes'][0]['extras']['sc3_kanji_font']
        self.assertEqual((e['size'], e['cell'], e['columns'], e['page'], len(e['pages']), len(e['codes'])),
                         ([1024, 512], 20, 51, 1275, 2, 256))


class CliTests(unittest.TestCase):
    def test_usage(self):
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(K.main(['kanji_font.py', 'a.bin', 'exe']), 2)
            self.assertEqual(K.main(['kanji_font.py', 'a.bin', 'exe', 'out.glb', '--png']), 2)


if __name__ == '__main__':
    unittest.main()
