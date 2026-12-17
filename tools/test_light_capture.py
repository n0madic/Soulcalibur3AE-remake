#!/usr/bin/env python3
"""Unit tests for tools/light_capture.py: when a frame counts as `clean` (synthetic reads, no emulator).

    python3 -I tools/test_light_capture.py

Regression: FUN_00145378 writes a channel's stamp first, so a read that caught an evaluation half way held the new stamps with
the old blocks and slot states and still passed (light_attract7 frames 1431 / 1588 / 1875, light_attract8 frame 1556); the
closing re-read of the evaluation's outputs (`EVAL_OUT`) now marks such a frame not clean.
"""
import os
import sys
import unittest
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import light_capture as L  # noqa: E402


def reads(ev: bytes) -> tuple[dict[Any, bytes], dict[Any, bytes]]:
    blk: dict[Any, bytes] = {'c1': b'\x05\x00\x00\x00', 'eval': ev, 'ctx': bytes(L.CAM_ANGLES + 8)}
    end: dict[Any, bytes] = {'c2': blk['c1'], 'stamps': ev[L.STAMPS:L.STAMPS + 0x40], 'cam': bytes(8)}
    for o, size in L.EVAL_OUT:
        end[('out', o)] = ev[o:o + size]
    return blk, end


class FrameClean(unittest.TestCase):
    def setUp(self):
        self.ev = bytes(range(256)) * (L.EVAL_SIZE // 256)

    def test_unchanged_reads_are_clean(self):
        blk, end = reads(self.ev)
        self.assertTrue(L.frame_clean(blk, end))

    def test_block_written_after_its_read(self):
        blk, end = reads(self.ev)
        o = L.EVAL_OUT[1][0] + 0xc0 * 2 + 0x60              # channel 2's first diffuse colour
        end[('out', L.EVAL_OUT[1][0])] = (self.ev[L.EVAL_OUT[1][0]:o] + b'\xff' * 4
                                          + self.ev[o + 4:L.EVAL_OUT[1][0] + L.EVAL_OUT[1][1]])
        self.assertFalse(L.frame_clean(blk, end))

    def test_slot_state_written_after_its_read(self):
        blk, end = reads(self.ev)
        o, size = L.EVAL_OUT[0]
        end[('out', o)] = b'\x00' * size
        self.assertFalse(L.frame_clean(blk, end))

    def test_outputs_cover_the_fighters_channels(self):
        spans = dict(L.EVAL_OUT)
        self.assertEqual(spans[0x174], 0x30 * L.LIGHT_CHANNELS)
        self.assertEqual(spans[0x910], 0xc0 * L.LIGHT_CHANNELS)
        self.assertEqual(spans[0x1690], 0x20 * L.LIGHT_CHANNELS)

    def test_tick_or_stamps_moved(self):
        blk, end = reads(self.ev)
        end['c2'] = b'\x06\x00\x00\x00'
        self.assertFalse(L.frame_clean(blk, end))
        blk, end = reads(self.ev)
        end['stamps'] = b'\x01' + end['stamps'][1:]
        self.assertFalse(L.frame_clean(blk, end))


if __name__ == '__main__':
    unittest.main()
