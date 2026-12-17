#!/usr/bin/env python3
"""Tests for shadow_volumes.py: the shadow-volume tables of the executable on a synthetic image; with SC3_B03_IMAGE=<the flat
B03 image> the real tables too.  Run: python3 -I tools/test_shadow_volumes.py"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import shadow_volumes as T  # noqa: E402

STR_A = 0x42C000                  # free space below the tables for the synthetic strings
STR_B = 0x42C100


def image():
    """A flat image (base 0x100000): every fighter and weapon row on string A but fighter 1 row 1 and weapon 2 row 8 on B, and
    a list of one row (id 0x30) before its end row."""
    img = bytearray(T.WEAPON_LIST - T.BASE + 0x100)
    a = bytes([ord('A'), 0, 0, 1]) + bytes([10, 20, 30]) + struct.pack('bbbbb', 2, -5, 0, 7, 23)
    b = bytes([ord('C'), 0, 0, 2]) + bytes([1, 2, 3]) + struct.pack('bbbbb', 0, 0, 0, 0, 2) + \
        bytes([4, 5, 6]) + struct.pack('bbbbb', -1, 1, 1, 1, -87)
    img[STR_A - T.BASE:STR_A - T.BASE + len(a)] = a
    img[STR_B - T.BASE:STR_B - T.BASE + len(b)] = b
    for i in range(T.FIGHTER_IDS * T.FIGHTER_ROWS):
        struct.pack_into('<I', img, T.FIGHTER_TABLE - T.BASE + 4 * i, STR_B if i == 1 * T.FIGHTER_ROWS + 1 else STR_A)
    for i in range(T.WEAPON_IDS * T.WEAPON_ROWS):
        struct.pack_into('<I', img, T.WEAPON_TABLE - T.BASE + 4 * i, STR_B if i == 2 * T.WEAPON_ROWS + 8 else STR_A)
    struct.pack_into('<8I', img, T.WEAPON_LIST - T.BASE, 0x30, *([STR_B] * T.LIST_COLS))
    struct.pack_into('<8I', img, T.WEAPON_LIST - T.BASE + T.LIST_ROW, T.LIST_END, *([STR_A] * T.LIST_COLS))
    return bytes(img)


class TableTests(unittest.TestCase):
    def test_strings_are_shared_and_signed(self):
        t = T.tables(image())
        self.assertEqual(len(t['strings']), 2)                    # each string once
        a, b = t['strings']
        self.assertEqual(a, dict(c=ord('A'), r=[[10, 20, 30, 2, -5, 0, 7, 23]]))
        self.assertEqual(b['c'], ord('C'))
        self.assertEqual(b['r'][1], [4, 5, 6, -1, 1, 1, 1, -87])  # kind and bone signed
        self.assertEqual(len(t['fighters']), T.FIGHTER_IDS * T.FIGHTER_ROWS)
        self.assertEqual(t['fighters'][5], 1)
        self.assertEqual(t['fighters'][4], 0)
        self.assertEqual(t['weapons'][2 * T.WEAPON_ROWS + 8], 1)
        self.assertEqual(t['weapon_list'], [[0x30] + [1] * T.LIST_COLS])   # the end row is not exported

    def test_a_negative_count_has_no_records(self):
        img = bytearray(image())
        img[STR_A - T.BASE + 3] = 0xff
        self.assertEqual(T.tables(bytes(img))['strings'][0]['r'], [])

    def test_the_glb(self):
        g, info = T.volumes_gltf(image())
        self.assertEqual(info, dict(strings=2, records=3, list_rows=1))
        self.assertEqual(g.j['nodes'][0]['extras']['sc3_shadow_volumes']['fighters'][5], 1)

    @unittest.skipUnless(os.environ.get('SC3_B03_IMAGE'), 'SC3_B03_IMAGE not set')
    def test_real_tables(self):
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            t = T.tables(f.read())
        # Astaroth (id 18) row 0: scale letter A, 16 records, the first a box on slot 2 (docs/05 3 "Shadows")
        s = t['strings'][t['fighters'][18 * T.FIGHTER_ROWS]]
        self.assertEqual((s['c'], len(s['r']), s['r'][0]), (ord('A'), 16, [31, 34, 44, 0, 0, 1, 0, 2]))
        # Tira's ring (resource 0x23): a stadium on slot 23 and a smaller one subtracted (the negative bone)
        s = t['strings'][t['weapons'][0x23 * T.WEAPON_ROWS]]
        self.assertEqual([r[7] for r in s['r']], [87, -87])
        self.assertEqual(len(t['weapon_list']), 19)
        self.assertTrue(all(chr(s['c']).isupper() for s in t['strings']))


if __name__ == '__main__':
    unittest.main()
