#!/usr/bin/env python3
"""Tests for legend_rules_capture.py on a fake PINE.

    python3 -I tools/test_legend_rules_capture.py
"""
from __future__ import annotations

import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402
import legend_rules_capture as R  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

BLOCKS = (0xb00000, 0xb00100)


def pine() -> FakePine:
    p = FakePine()
    for k, f in enumerate(L.FIGHTERS):
        p.put(R.RECORDS[k] + R.R_STATS, bytes([20 + k, 1, 2, 3]))
        p.put(R.MASKS[k], struct.pack('<I', 0x100 << k))
        p.put(f + R.F_CTL, bytes([k]))
        p.put(f + R.F_ABILITY, struct.pack('<I', BLOCKS[k]))
        p.put(BLOCKS[k], bytes([k + 1]) * R.ABILITY_SIZE)
        p.put(f + R.F_WORDS['maxl'], struct.pack('<f', 300.0 + k))
        p.put(f + L.F_LIFE, struct.pack('<f', 100.0 + k))
    p.put(R.RULE_BITS + 4 * (R.RULES + 0x1d), struct.pack('<I', 4))          # side 1, Poison, slot bit 4
    p.put(R.VALUES + 4 * (R.VALUES_SIDE + 4), struct.pack('<f', 0.5))
    p.put(R.SLOT_IDS, struct.pack('<2i', 0x1d, -1))
    p.put(R.SLOT_VALUES, struct.pack('<f', 0.5))
    p.put(R.ON, struct.pack('<i', 1))
    p.put(L.FRAMES, struct.pack('<I', 77))
    p.put(R.PHASE, struct.pack('<i', 2))
    return p


class LegendRulesCaptureTests(unittest.TestCase):
    def test_static_reads_the_set_up(self):
        d = R.Driver(pine(), [bytes(4), bytes(4)])
        s = R.static(d.read)
        self.assertEqual(s['stats'], [[20, 1, 2, 3], [21, 1, 2, 3]])
        self.assertEqual(s['masks'], [0x100, 0x200])
        self.assertEqual((s['rules'], s['values']), ({'1:0x1d': 4}, {'1:0x1d': 0.5}))
        self.assertEqual((s['slot_ids'][:2], s['slot_values'][0], s['on']), ([0x1d, -1], 0.5, 1))
        self.assertEqual([(c['ctl'], c['maxl'], c['ability'][:4]) for c in s['fighters']], [(0, 300.0, '0101'), (1, 301.0, '0202')])

    def test_a_frame_holds_the_phase_and_both_lives(self):
        self.assertEqual(R.Driver(pine(), [bytes(4), bytes(4)]).frame(), [77, 2, 100.0, 101.0])


if __name__ == '__main__':
    unittest.main()
