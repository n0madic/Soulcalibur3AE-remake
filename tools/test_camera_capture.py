#!/usr/bin/env python3
"""Tests for camera_capture.py's shake starts (--start-shakes) without an emulator.

    python3 -I tools/test_camera_capture.py
"""
import os
import struct
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import camera_capture as C  # noqa: E402
import pad_script  # noqa: E402


class StartShakes(unittest.TestCase):
    def test_the_words_are_a_commands_start(self):
        mem = bytearray(b'\xff' * 0xd0)
        writes = C.shake_start(2, 0.08)
        for off, words in writes:
            struct.pack_into('<%dI' % len(words), mem, off, *words)
        for got, want in zip(struct.unpack_from('<3f', mem, 0x80), (0.0, 0.0, 0.06)):          # 3/4 of the amplitude, the other axes 0
            self.assertAlmostEqual(got, want, places=7)
        for got, want in zip(struct.unpack_from('<3f', mem, 0xb0), (0.5, 0.65, 0.5)):
            self.assertAlmostEqual(got, want, places=6)
        self.assertEqual(struct.unpack_from('<2I', mem, 0xc0), (1, 0))                         # fresh, no step yet
        self.assertEqual(writes[-1], (0x90, [1]))                                              # on last

    def test_the_hook_starts_one_every_so_many_frames_in_the_views_object(self):
        with mock.patch.object(pad_script, 'write_words') as w:
            hook = C.shake_hook('pine', 'B03', 1)
            for _ in range(2 * C.SHAKE_EVERY):
                hook({})
        self.assertEqual(w.call_count, 2 * len(C.shake_start(1, 0.1)))
        self.assertEqual(w.call_args[0][:3], ('pine', 0x445220 + 0x90, [1]))


if __name__ == '__main__':
    unittest.main()
