#!/usr/bin/env python3
"""Tests for tools/vu_disasm.py.  Synthetic always; with SC3_A10_IMAGE=<work/ghidra/a10/sc3game_A10.bin> the A10 micro-programs
are checked too (set A at 0x38ca90: the env-map program 3 at 933, stage-geometry.md 4.2).

    python3 -I tools/test_vu_disasm.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vu_disasm as V  # noqa: E402


def upper(op, ft=0, fs=0, fd=0, dest=0xF, flags=0):
    return flags << 27 | dest << 21 | ft << 16 | fs << 11 | fd << 6 | op


class DisasmTests(unittest.TestCase):
    def test_upper(self):
        self.assertEqual(V.upper(upper(0x28, 3, 2, 1)), 'add.xyzw vf01xyzw, vf02xyzw, vf03xyzw')
        self.assertEqual(V.upper(upper(0x19, 4, 5, 6, dest=0xC)), 'muly.xy vf06xy, vf05xy, vf04y')
        # extended table: bits 10..6 << 2 | bits 1..0 -> 0x2f = nop, 0x1f = clip
        self.assertEqual(V.upper(0x0B << 6 | 0x3F), 'nop')
        self.assertEqual(V.upper(upper(0x3F, 0, 14, 0x07, dest=0xE)), 'clipw vf14xyz, vf00w')
        self.assertEqual(V.upper(1 << 30 | 0x0B << 6 | 0x3F), '[e] nop')

    def test_lower(self):
        self.assertEqual(V.lower(0x00 << 25 | 0xF << 21 | 1 << 16 | 9 << 11 | 2, 0), 'lq.xyzw vf01xyzw, 2(vi09)')
        self.assertEqual(V.lower(0x08 << 25 | 2 << 16 | 2 << 11 | 0x1AD, 0), 'iaddiu vi02, vi02, 0x1ad')
        self.assertEqual(V.lower(0x29 << 25 | 9 << 16 | 8 << 11 | (0x800 - 18), 958), 'ibne vi09, vi08, 941')
        # DIV q, vf00w, vf11w: lower op 0x40, extended 0x38 = bits 10..6 0x0e, bits 1..0 0
        self.assertEqual(V.lower(0x40 << 25 | 3 << 23 | 3 << 21 | 11 << 16 | 0 << 11 | 0x0E << 6 | 0x3C, 0), 'div q, vf00w, vf11w')

    def test_mpg_uploads(self):
        img = bytearray(0x40)
        struct.pack_into('<II', img, 0x00, 0, 0x4A020000)          # NOP, MPG 2 instructions at 0
        struct.pack_into('<4I', img, 0x08, 1, 2, 3, 4)
        struct.pack_into('<II', img, 0x18, 0, 0x4A01000A)          # MPG 1 instruction at 10
        struct.pack_into('<2I', img, 0x20, 5, 6)
        struct.pack_into('<I', img, 0x28, 0x4A010000)              # starts over at 0: the next set
        ups = V.mpg_uploads(bytes(img), V.EE_BASE)
        self.assertEqual([(a, len(w)) for a, w in ups], [(0, 2), (10, 1)])
        self.assertEqual(ups[1][1][0], 6 << 32 | 5)


@unittest.skipUnless(os.environ.get('SC3_A10_IMAGE'), 'set SC3_A10_IMAGE to check the A10 micro-programs')
class A10Tests(unittest.TestCase):
    def test_set_a(self):
        with open(os.environ['SC3_A10_IMAGE'], 'rb') as f:
            img = f.read()
        ups = V.mpg_uploads(img, 0x38CA90)
        self.assertEqual(sum(len(w) for _, w in ups), 1177)
        lines = V.disasm(V.micro_memory(ups), 933, 960)
        text = '\n'.join(lines)
        self.assertNotIn('?', text)
        # env map: normal + position x vf20, then x the env rows vf25..vf27, uv = vf18 + e.xy x vf19
        self.assertIn('madd.xyzw vf02xyzw, vf01xyzw, vf20xyzw', text)
        self.assertIn('mulax.xyzw accxyzw, vf25xyzw, vf02x', text)
        self.assertIn('madd.xy vf09xy, vf03xy, vf19xy', text)


if __name__ == '__main__':
    unittest.main()
