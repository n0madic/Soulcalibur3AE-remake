#!/usr/bin/env python3
"""Tests for results_capture.py on synthetic polls.

    python3 -I tools/test_results_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402
import results_capture as R  # noqa: E402


def rankstan(state, timer, shown=0, rest=0, total=0):
    t = bytearray(L.TASK_SIZE)
    struct.pack_into('<i', t, 0x58, state)
    struct.pack_into('<f', t, 0x2c, timer)
    struct.pack_into('<f', t, 0x50, timer + 1)
    struct.pack_into('<f', t, 0x54, 30.0)
    struct.pack_into('<f', t, 0x70, 4.0)
    struct.pack_into('<3I', t, 0x74, shown, rest, total)
    return t.hex()


def poll(frame, rs=None, clean=True, scene=R.SCENE_RESULTS):
    s = {'frame': frame, 'clean': clean, 'scene': scene, 'dt': 1.0, 'records': [0] * R.RECORDS_SIZE}
    if rs:
        s['rankstan'] = rs
    return s


class ResultsCaptureTests(unittest.TestCase):
    def test_decoder_reads_the_fields(self):
        self.assertEqual(R.decode_rankstan(bytes.fromhex(rankstan(1, 49.0, 7, 8, 15))), [1, 49.0, 50.0, 30.0, 4.0, 7, 8, 15])

    def test_reduce_keeps_the_last_clean_poll_of_a_frame(self):
        frames = R.reduce([poll(5), poll(6, rankstan(0, 50.0)), poll(6, rankstan(0, 49.0)), poll(7, rankstan(9, 1.0), clean=False),
                           poll(7, rankstan(1, 48.0))])
        self.assertEqual([f['frame'] for f in frames], [5, 6, 7])
        self.assertIsNone(frames[0]['rankstan'])
        self.assertEqual(frames[1]['rankstan'][1], 49.0)
        self.assertEqual(frames[2]['rankstan'][0], 1, 'a torn poll is dropped')

    def test_summary_lists_the_state_changes(self):
        lines = R.summary(R.reduce([poll(1), poll(2, rankstan(0, 50.0)), poll(3, rankstan(0, 49.0)), poll(4, rankstan(1, 49.0))]))
        self.assertEqual(len(lines), 3)
        self.assertIn('state None', lines[0])
        self.assertIn('state 1', lines[2])


if __name__ == '__main__':
    unittest.main()
