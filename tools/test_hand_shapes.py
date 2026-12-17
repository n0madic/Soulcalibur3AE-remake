#!/usr/bin/env python3
"""Unit tests for tools/hand_shapes.py: a synthetic image with two tables, the CSV round trip."""
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hand_shapes as H  # noqa: E402


class HandShapeTests(unittest.TestCase):
    def test_table_and_csv(self):
        img = bytearray(0x330000)
        t = H.TABLE['B03'] - H.BASE
        a, b = 0x300000, 0x300100
        struct.pack_into('<I', img, t + 4 * 8, a + H.BASE)          # Mitsurugi (8)
        struct.pack_into('<I', img, t + 4 * 3, b + H.BASE)
        struct.pack_into('<72h', img, a, *range(72))
        struct.pack_into('<72h', img, b, *([163, 38] + [0] * 70))
        got = H.read_table(bytes(img))
        self.assertEqual(sorted(got), [3, 8])
        self.assertEqual(got[3][:2], [163, 38])
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'h.csv')
            H.write_csv(got, p)
            self.assertEqual(H.read_csv(p), got)


if __name__ == '__main__':
    unittest.main()
