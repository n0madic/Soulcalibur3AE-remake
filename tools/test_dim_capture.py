#!/usr/bin/env python3
"""Tests of tools/dim_capture.py; with SC3_DIM_CAPTURE=<work/captures/dim_attract1.json> the captured dims themselves (docs/05 3.3)."""
import json
import os
import struct
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dim_capture as D  # noqa: E402

CAPTURE = os.environ.get('SC3_DIM_CAPTURE')
FRAMES = 30


class FakePine:
    """Answers the 64-bit reads of swing_capture.read from a table of words."""

    def __init__(self, words):
        self.words = words

    def call(self, req):
        out = b''
        for k in range(0, len(req), 5):
            a = struct.unpack_from('<I', req, k + 1)[0]
            out += struct.pack('<II', self.words.get(a, 0), self.words.get(a + 4, 0))
        return out


class Unit(unittest.TestCase):
    def test_poll(self):
        w = {D.SCENE: 10, D.DIMMING: 1, D.BRIGHTNESS: struct.unpack('<I', struct.pack('<f', 0.5))[0], D.HOLD: 0x101, D.COUNTER: 77,
             D.PHASE: 3}
        self.assertEqual(D.poll(FakePine(w)), dict(scene=10, dimming=1, bright=0.5, hold=1, counter=77, phase=3))

    def test_steps(self):
        def p(b, h, d):
            return dict(bright=b, hold=h, dimming=d)
        polls = [p(1.0, 1, 1), p(1.0, 1, 1), p(0.5, 1, 1), p(0.0, 1, 1), p(0.0, 0, 0), p(1.0, 0, 0)]
        self.assertEqual(D.steps(dict(polls=polls)), [polls[0], polls[2], polls[3], polls[4]])

    def test_factor(self):
        a = np.arange(12.0).reshape(3, 4)
        k, corr = D.factor(a, 0.25 * a)
        self.assertAlmostEqual(k, 0.25)
        self.assertAlmostEqual(corr, 1.0)


@unittest.skipUnless(CAPTURE, 'SC3_DIM_CAPTURE not set')
class Captured(unittest.TestCase):
    def test_dims(self):
        with open(CAPTURE) as f:
            dims = json.load(f)
        self.assertGreater(len(dims), 0)
        for d in dims:
            s = D.steps(d)
            self.assertGreater(len(s), FRAMES)
            self.assertTrue(all(p['hold'] == 1 for p in s if p['dimming'] and p['bright'] > 0.0), 'the display is held to the black')
            self.assertEqual((s[-1]['bright'], s[-1]['hold'], s[-1]['dimming']), (0.0, 0, 0))
            self.assertEqual(len({p['counter'] for p in s}), 1, 'the fighters stand')

    def test_pictures(self):
        with open(CAPTURE) as f:
            dims = json.load(f)
        for d in dims:
            for got, want, corr in D.pictures(d):
                self.assertAlmostEqual(got, want, delta=0.01)
                self.assertGreater(corr, 0.985, 'one picture, the brightness apart')


if __name__ == '__main__':
    unittest.main()
