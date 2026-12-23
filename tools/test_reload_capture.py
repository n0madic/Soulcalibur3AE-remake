#!/usr/bin/env python3
"""Tests for reload_capture.py on synthetic frames.

    python3 -I tools/test_reload_capture.py
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import reload_capture as R  # noqa: E402


def fighter(**kw):
    f = {n: 0 for n in R.FIELDS}
    f.update(kw)
    return f


def frame(n, **kw):
    s = {'frame': n, 'scene': 8, 'profile': 1, 'phase': 0xa, 'time': n, 'next': 1, 'step': 0, 'word': 0, 'world': 1, 'curtain': None,
         'fighters': [fighter(id=R.OLCADAN, res=1, w=7, w2=7, index=7), fighter(id=2, res=2)], 'counters': [[], []]}
    s.update(kw)
    return s


class ReloadCaptureTests(unittest.TestCase):
    def test_counters_by_side(self):
        raw = bytearray(2 * R.COUNTER_SIZE)
        raw[3], raw[R.COUNTER_SIZE - 1], raw[R.COUNTER_SIZE + 0x22] = 9, 1, 10
        self.assertEqual(R.counters(bytes(raw)), [[[3, 9], [R.COUNTER_SIZE - 1, 1]], [[0x22, 10]]])

    def test_the_clocks_make_no_line(self):
        a = frame(1, curtain=[5, 0, 0])
        self.assertEqual(R.key(a), R.key(frame(2, curtain=[6, 0, 0])))
        self.assertNotEqual(R.key(a), R.key(frame(2, curtain=[0, 1, 0])))
        self.assertNotEqual(R.key(a), R.key(frame(2, curtain=None)))
        self.assertNotEqual(R.key(a), R.key(frame(2, curtain=[5, 0, 0], word=-1)))

    def test_summary_has_a_line_per_change(self):
        new = [fighter(id=R.OLCADAN, res=3, w=7, w2=7, index=-1, weapon=1, pack=7), fighter(id=2, res=2)]
        lines = R.summary([frame(1), frame(2), frame(3, world=0), frame(4, world=0, fighters=new), frame(5, world=0, fighters=new)])
        self.assertEqual([ln.split()[0] for ln in lines], ['1', '3', '4'])
        self.assertIn('id 25 res 3 w 7/7 index -1 files 0 1 7', lines[-1])


if __name__ == '__main__':
    unittest.main()
