#!/usr/bin/env python3
"""Tests for eye_capture.py on a synthetic EE memory.

    python3 -I tools/test_eye_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eye_capture as E  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402


class EyeCaptureTests(unittest.TestCase):
    def test_frame_reads_the_current_array_and_blocks(self):
        p = FakePine()
        for k, f in enumerate(E.BUILDS['B03']):
            p.put(f + E.F_COUNTER, struct.pack('<I', 12))
            p.put(f + 0xb90, struct.pack('<i', 1))          # the second array
            p.put(f + E.ARRAYS + E.ARRAY_STRIDE + 0x40 * 64 + 0x30, struct.pack('<3f', 1.0, 2.0, 3.0 + k))
            p.put(f + 0xee0, struct.pack('<3f', 0.5, 1.5, -2.0))
            p.put(f + 0x2388, b'\x01')
        out = E.capture(p, 'B03', 1, 5.0)
        self.assertEqual(len(out), 1)
        fr = out[0]
        self.assertEqual(fr['c'], 12)
        self.assertTrue(fr['ok'])
        for k in range(2):
            arr = bytes.fromhex(fr['f'][k]['arr'])
            self.assertEqual(len(arr), 0x40 * E.SLOTS)
            self.assertEqual(struct.unpack_from('<3f', arr, 0x40 * 64 + 0x30), (1.0, 2.0, 3.0 + k))
            ctx = bytes.fromhex(fr['f'][k]['ctx'])
            self.assertEqual(struct.unpack_from('<3f', ctx, 0xee0 - 0xc50), (0.5, 1.5, -2.0))
            self.assertEqual(bytes.fromhex(fr['f'][k]['fl'])[0x88], 1)


if __name__ == '__main__':
    unittest.main()
