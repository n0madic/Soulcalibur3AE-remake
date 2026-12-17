#!/usr/bin/env python3
"""Unit tests for tools/a2_gstx.py's GS texture registers: TEX1's mip and LOD fields, MIPTBP1's level pointers and the levels'
decoding (formats/model.md 2.2 "Texture filter").  Synthetic data.

    python3 -I tools/test_a2_gstx.py
"""
import os
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a2_gstx as G  # noqa: E402


class Tex1Tests(unittest.TestCase):
    def test_mip_levels_from_tex1(self):
        # TEX1_1 0x61 (LCM 1, MXL 0, MMAG / MMIN linear): no mip levels; 0x...128 / 0x...124 / 0x...12c: MXL 2 / 1 / 3
        self.assertEqual([G.mip_levels(t) for t in (0x61, 0xfe700000128, 0xfdb00000124, 0xfe70000012c, 0)], [0, 2, 1, 3, 0])

    def test_lod_fields_from_tex1(self):
        # 0xfe700000124: K = 0xfe7 = -25 / 16, LCM 0, MMIN 4 (LINEAR_MIPMAP_NEAREST), L 0; 0x...0080168: MMIN 5, L 1
        self.assertEqual(G.lod_bias(0xfe700000124), -1.5625)
        self.assertEqual(G.lod_bias(0x02b00000064), 2.6875)
        self.assertEqual(G.lod_mode(0xfe700000124), (0, 4, 0))
        self.assertEqual(G.lod_mode(0xfa600080168), (0, 5, 1))
        # MXL 1 / MMIN 4, MXL 2 / MMIN 1 (14 stage descriptors: the base level alone), MXL 0, MXL 1 / MMIN 5
        self.assertEqual([G.samples_mips(t) for t in (0xfe700000124, 0x02b00000068, 0x61, 0xfe700000164)], [True, False, False, True])


class MipTests(unittest.TestCase):
    def test_mip_level_base_from_miptbp1(self):
        # MIPTBP1: TBP1 14 bits, TBW1 6, then level 2 and 3 likewise, 20 bits apart
        t = 0x3840 | 4 << 14 | (0x3940 | 2 << 14) << 20 | (0x3980 | 1 << 14) << 40
        self.assertEqual([G.mip_level_base(t, n) for n in (1, 2, 3)], [(0x3840, 4), (0x3940, 2), (0x3980, 1)])

    def test_mip_images_read_each_level_at_its_pointer(self):
        # a PSMCT32 8 x 8 base at block 0 and its level 1 (4 x 4) at block 64: each read at its own pointer and half the size
        g = G.GSMem()
        g.write32(0, 1, 0, 0, 8, 8, np.full(64, 0x400000ff, '<u4').tobytes())
        g.write32(64, 1, 0, 0, 4, 4, np.full(16, 0x4000ff00, '<u4').tobytes())
        lv = G.mip_images(g, G.tex0_fields(0), 0xfe700000124, 64 | 1 << 14, 8, 8)
        assert lv is not None
        self.assertEqual([x.shape for x in lv], [(4, 4, 4)])
        self.assertEqual(tuple(lv[0][0, 0]), (0, 255, 0, 128))

    def test_raw_alpha_keeps_the_gs_alpha(self):
        # the glow masks (sc3_gltf.glow_masks) test the GS's alpha (0x80 = 1.0) against AREF: the levels too
        g = G.GSMem()
        g.write32(0, 1, 0, 0, 8, 8, np.full(64, 0xfa0000ff, '<u4').tobytes())
        g.write32(64, 1, 0, 0, 4, 4, np.full(16, 0x4000ff00, '<u4').tobytes())
        scaled, raw = (G.decode_texture(g, G.tex0_fields(0), 8, 8, raw_alpha=r) for r in (False, True))
        assert scaled is not None and raw is not None
        self.assertEqual(int(scaled[0, 0, 3]), 255)
        self.assertEqual(int(raw[0, 0, 3]), 0xfa)
        lv = G.mip_images(g, G.tex0_fields(0), 0xfe700000124, 64 | 1 << 14, 8, 8, raw_alpha=True)
        assert lv is not None
        self.assertEqual(int(lv[0][0, 0, 3]), 0x40)
        np.testing.assert_array_equal(G.scale_alpha(np.array([0, 0x40, 0x80, 0xfa])), [0, 0x80, 255, 255])

    def test_mip_images_none_when_a_level_does_not_decode(self):
        self.assertIsNone(G.mip_images(G.GSMem(), dict(G.tex0_fields(0), psm=0x30), 0xfe700000124, 64 | 1 << 14, 8, 8))


if __name__ == '__main__':
    unittest.main()
