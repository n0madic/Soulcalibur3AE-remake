#!/usr/bin/env python3
"""Tests for intro_capture.py on a synthetic EE memory.

    python3 -I tools/test_intro_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import intro_capture as I  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

ROOT = 0xe00000                        # (FakePine holds 16 MB)
SUBS = (0xe10000, 0, 0xe20000)       # sub-cameras 0 and 2 stand, 1 is empty


def battle(p, frame, phase, time_, profile=2):
    p.put(I.FRAMES, struct.pack('<I', frame))
    g = bytearray(0x30)
    struct.pack_into('<h', g, 2, profile)
    struct.pack_into('<h', g, 0x1e, 1)
    struct.pack_into('<i', g, 0x28, phase)
    struct.pack_into('<i', g, 0x2c, time_)
    p.put(I.G, bytes(g))


def views(p):
    p.put(I.DIRECTOR, struct.pack('<i', 4))
    p.put(I.VIEWS + I.VIEWS_ROOT, struct.pack('<I', ROOT))
    p.put(ROOT + I.SUBCAM_TABLE, struct.pack('<8I', *SUBS, 0, 0, 0, 0, 0))
    for k, s in enumerate(SUBS):
        if s:
            p.put(s, struct.pack('<I', 0x3a0000 + k))
            p.put(s + I.WEIGHT, struct.pack('<f', 0.25 * (k + 1)))


class IntroCaptureTests(unittest.TestCase):
    def test_sample_reads_the_battle_and_the_weighted_sub_cameras(self):
        p = FakePine()
        battle(p, 100, 1, 7)
        views(p)
        r = I.sample(p, None)
        assert r is not None
        self.assertEqual((r['frame'], r['profile'], r['mode'], r['phase'], r['time'], r['director']), (100, 2, 1, 1, 7, 4))
        self.assertEqual(r['subs'], [[0, SUBS[0], 0x3a0000, 0.25], [2, SUBS[2], 0x3a0002, 0.75]])
        self.assertEqual(r['frame2'], 100)

    def test_sample_reads_the_battle_load(self):
        p = FakePine()
        battle(p, 100, 0, -1)
        p.put(I.G + 4, struct.pack('<i', 0x47))
        p.put(I.LOAD_TASK, struct.pack('<ii', 2, 1))
        p.put(I.STAGE_READY, struct.pack('<i', 5))
        r = I.sample(p, None)
        assert r is not None
        self.assertEqual(r['load'], [0x47, 2, 1, 5])

    def test_sample_skips_a_frame_already_read_and_a_missing_root(self):
        p = FakePine()
        battle(p, 100, 1, 7)
        self.assertIsNone(I.sample(p, 100))
        r = I.sample(p, 99)
        assert r is not None
        self.assertEqual(r['subs'], [])
        self.assertNotIn('frame2', r)

    def test_record_runs_from_the_load_to_the_fight_frames(self):
        p = FakePine()
        views(p)
        frames = iter([(1, 0, 0, 1), (2, 0, 0, 2), (3, 1, 5, 2), (4, 2, 3, 2), (5, 2, 4, 2)])
        orig = I.sample

        def step(pine, last):
            f, ph, t, prof = next(frames)
            battle(pine, f, ph, t, prof)
            return orig(pine, last)

        I.sample = step
        try:
            out = I.record(p, 3, 5.0)
        finally:
            I.sample = orig
        self.assertEqual([r['frame'] for r in out], [2, 3, 4, 5])       # from the load (profile 2) to time 4 > 3

    def test_runs_group_equal_frames(self):
        game = 0x4b3dc8 + I.SH
        fr = [{'frame': f, 'profile': 2, 'phase': ph, 'time': f, 'director': d, 'subs': [[3, 1, game, wt]]}
              for f, ph, d, wt in [(1, 6, 1, 1.0), (2, 6, 1, 1.0), (3, 1, 3, 0.5), (5, 1, 3, 0.5)]]
        fr[2]['frame2'] = 4
        rs, gaps, torn = I.runs(fr)
        self.assertEqual([(x['frame'], w, last) for x, w, last in rs], [(1, ((3, 'Game', 1.0),), 2), (3, ((3, 'Game', 0.5),), 5)])
        self.assertEqual((gaps, torn), ([2], 1))
        self.assertIn('frames 3 .. 5 (3)', I.summary(fr))


if __name__ == '__main__':
    unittest.main()
