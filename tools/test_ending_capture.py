#!/usr/bin/env python3
"""Tests for ending_capture.py's summary on synthetic records.

    python3 -I tools/test_ending_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ending_capture as E  # noqa: E402


def record(c, phase, clock, byte_c=0, byte_f=0, ok=True, wall=0.0):
    g = bytearray(0x30)
    struct.pack_into('<i', g, E.PHASE_AT, phase)
    ev = bytearray(0x20)
    struct.pack_into('<i', ev, E.EVENT_CLOCK_AT, clock)
    ev[E.EVENT_CLOCK_AT + 0xc] = byte_c
    ev[E.EVENT_CLOCK_AT + 0xf] = byte_f
    return {'c': c, 'g419d': g.hex(), 'ev': ev.hex(), 'ok': ok, 'wall': wall}


class EndingCaptureTests(unittest.TestCase):
    def test_summary_of_a_capture_without_records(self):
        self.assertEqual(E.summary({'meta': {'seconds': 2.0}, 'records': []}), ['0 records, 0 ok, 2.0 s'])

    def test_summary_lists_the_runs_of_phase_and_event_bytes(self):
        recs = [record(1, 0x18, 0), record(2, E.PHASE_ENDING, 5 * E.EVENT_TICK, 1, 1, wall=0.25),
                record(3, E.PHASE_ENDING, 6 * E.EVENT_TICK, 1, 1, ok=False), record(4, E.PHASE_ENDING, 7 * E.EVENT_TICK + 3, 2, 0)]
        lines = E.summary({'meta': {'seconds': 1.5}, 'records': recs})
        self.assertEqual(lines, ['c 1 phase 0x18 event byte +0xc 0 +0xf 0, clock 0 frames, wall 0.00',
                                 'c 2 phase 0x19 event byte +0xc 1 +0xf 1, clock 5 frames, wall 0.25',
                                 'c 4 phase 0x19 event byte +0xc 2 +0xf 0, clock 7 frames, wall 0.00',
                                 '4 records, 3 ok, 1.5 s'])


if __name__ == '__main__':
    unittest.main()
