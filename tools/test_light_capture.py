#!/usr/bin/env python3
"""Unit tests for tools/light_capture.py: when a frame counts as `clean` (synthetic reads, no emulator).

    python3 -I tools/test_light_capture.py

Regression: FUN_00145378 writes a channel's stamp first, so a read that caught an evaluation half way held the new stamps with
the old blocks and slot states and still passed (light_attract7 frames 1431 / 1588 / 1875, light_attract8 frame 1556); the
closing re-read of the evaluation's outputs (`EVAL_OUT`) now marks such a frame not clean.
"""
import os
import struct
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


class Tasks(unittest.TestCase):
    def test_a_task_moved(self):
        blk, end = reads(bytes(L.EVAL_SIZE))
        blk[('t', 0x1000)] = end[('t', 0x1000)] = b'\x01' * 8
        self.assertTrue(L.frame_clean(blk, end))
        end[('t', 0x1000)] = b'\x02' * 8
        self.assertFalse(L.frame_clean(blk, end))


class WalkPool(unittest.TestCase):
    BASE = 0x7d0000

    def pool(self, links: dict[int, int]) -> bytes:
        out = bytearray(L.NODE_SIZE * 4)
        for i, nxt in links.items():
            struct.pack_into('<I', out, L.NODE_SIZE * i + L.NODE_NEXT, nxt)
            struct.pack_into('<I', out, L.NODE_SIZE * i + L.NODE_LIGHT, 0x1000 * (i + 1))
        return bytes(out)

    def test_the_lists_from_one_block_of_nodes(self):
        a = [self.BASE + L.NODE_SIZE * i for i in range(4)]
        out = L.walk_pool(struct.pack('<3I', a[2], 0, a[1]), self.pool({2: a[0], 0: 0, 1: a[3], 3: 0}), self.BASE, 3)
        assert out is not None
        self.assertEqual({c: [(n, l) for n, l, _ in items] for c, items in out.items()},
                         {0: [(a[2], 0x3000), (a[0], 0x1000)], 1: [], 2: [(a[1], 0x2000), (a[3], 0x4000)]})

    def test_a_node_outside_the_block(self):
        self.assertIsNone(L.walk_pool(struct.pack('<I', self.BASE + L.NODE_SIZE * 4), self.pool({}), self.BASE, 1))
        self.assertIsNone(L.walk_pool(struct.pack('<I', self.BASE - L.NODE_SIZE), self.pool({}), self.BASE, 1))


if __name__ == '__main__':
    unittest.main()
