#!/usr/bin/env python3
"""Unit tests for tools/bgm_map.py (synthetic image; with SC3_DEC=<sc3game_dec.bin> the real title table is checked too).

    python3 -I tools/test_bgm_map.py
"""
import contextlib
import csv
import io
import os
import struct
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bgm_map as B  # noqa: E402


class MappingTests(unittest.TestCase):
    def test_regular_stages(self):
        self.assertEqual(B.stage_bgm_index(1), 3)
        self.assertEqual(B.stage_bgm_index(10), 30)
        self.assertEqual(B.stage_bgm_index(26), 78)

    def test_stage_zero_plays_stage_nine_track(self):
        self.assertEqual(B.stage_bgm_index(0), 27)
        self.assertEqual(B.stage_bgm_index(0), B.stage_bgm_index(9))

    def test_variant_bits_ignored(self):
        self.assertEqual(B.stage_bgm_index(0x0205), B.stage_bgm_index(5))

    def test_high_ids_are_random(self):
        with self.assertRaises(ValueError):
            B.stage_bgm_index(0x1F)
        self.assertEqual(B.stage_bgm_index(0x1F, rand29=0), 3)
        self.assertEqual(B.stage_bgm_index(0x30, rand29=28), 87)

    def test_ids_up_to_1e_are_direct(self):
        self.assertEqual(B.stage_bgm_index(0x1E), 90)

    def test_title_lookup(self):
        img = bytearray(0x4C2E00 - B.BASE)
        for i in range(B.N_TITLES):
            struct.pack_into('<I', img, B.ADDR_TITLE_TABLE + 4 * i - B.BASE, 0x6000000 | (0x159 + i))
        t = B.title_ids(bytes(img))
        self.assertEqual(t[0], 0x159)
        self.assertEqual(t[1], 0x15A)

    def test_the_csv_holds_no_file_names(self):
        with tempfile.TemporaryDirectory() as d:
            image = os.path.join(d, 'image.bin')
            with open(image, 'wb') as f:
                f.write(bytes(0x4C2E00 - B.BASE))
            with open(os.path.join(d, 'audio_inventory.csv'), 'w', newline='') as f:
                w = csv.writer(f)
                w.writerow(['archive', 'index', 'name_stored', 'duration_s', 'loop'])
                w.writerow(['bgm.afs', 3, 'synthetic/track_name.bin', '12.5', 1])
            out = os.path.join(d, 'stage_bgm.csv')
            argv = ['bgm_map.py', image, d, out]
            with mock.patch.object(sys, 'argv', argv), contextlib.redirect_stdout(io.StringIO()):
                B.main()
            with open(out, newline='') as f:
                rows = list(csv.reader(f))
        self.assertEqual(rows[0], ['stage_id', 'bgm_afs_index', 'duration_s', 'loops', 'title_text_id'])
        self.assertEqual(rows[2][:4], ['1', '3', '12.5', '1'])
        self.assertNotIn('track_name', ''.join(cell for row in rows for cell in row))

    @unittest.skipUnless(os.environ.get('SC3_DEC'), 'SC3_DEC not set')
    def test_real_title_table(self):
        with open(os.environ['SC3_DEC'], 'rb') as f:
            img = f.read()
        t = B.title_ids(img)
        self.assertEqual(t[1], 0x159)
        self.assertEqual(t[0], t[9])


if __name__ == '__main__':
    unittest.main()
