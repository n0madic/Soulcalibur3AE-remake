#!/usr/bin/env python3
"""Tests for track_capture.py on a synthetic EE memory and the synthetic stage of test_a4_parse (the comparison with the port lives
in remake/tests/test_throw_camera.gd).

    python3 -I tools/test_track_capture.py
"""
import os
import struct
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a4_parse as A  # noqa: E402
import legend_capture as L  # noqa: E402
import track_capture as T  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

OBJECT, ROOT, CAMERA, CONTEXT, PAIR = 0x700000, 0x710000, 0x720000, 0x730000, 0x740000


def sample(v, at, type_=13, stage=2, scene=10, v2=None):
    return dict(v=v, v2=v if v2 is None else v2, type=type_, scene=scene, stage=stage, count=v, phase=[0, -1], at=at, keys=[0.0] * 6,
                eye=[0.0] * 3, target=[0.0] * 3, inv=None, spin={})


class ReduceTests(unittest.TestCase):
    def test_runs_by_scene_stage_and_track_without_torn_or_idle_samples(self):
        off = dict(type=-1, v=0, v2=1)
        runs = T.reduce([off, sample(1, 0.0), sample(2, 1.0, v2=3), sample(3, 2.0), sample(4, 3.0, stage=14), off,
                         sample(9, 0.0, stage=14), sample(10, 1.0, type_=3, scene=8, stage=14), sample(11, 1.0, type_=7)])
        self.assertEqual([(r['kind'], r['scene'], r['stage'], [f['at'] for f in r['frames']]) for r in runs],
                         [('panorama', 10, 2, [0.0, 2.0]), ('panorama', 10, 14, [3.0]), ('panorama', 10, 14, [0.0]), ('intro', 8, 14, [1.0])])
        self.assertNotIn('type', runs[0]['frames'][0])

    def test_the_summary_asks_the_last_frame_for_the_motion(self):
        a, b = sample(1, 0.0), sample(2, 1.0)
        b['inv'] = [1.0] * 16
        self.assertIn('with the scene moving', T.summary(T.reduce([a, b]))[0])
        self.assertIn('without the scene moving', T.summary(T.reduce([a]))[0])


class SpinTests(unittest.TestCase):
    @staticmethod
    def record(op, n=0):
        size = A.ANIM_ZONE_BASE + 0x40 * n if op == A.ANIM_ZONE else A.ANIM_RECORD[op]
        return bytes([op, 0, 0, 0, n]) + bytes(size - 5)

    def test_the_first_rotation_of_the_motion_and_of_the_model(self):
        task = self.record(A.ANIM_ZONE, 2) + self.record(T.SPIN) + b'\0'
        model = self.record(3) + b'\0'
        m = bytes(0x100) + task + bytes(A.ANIM_HEADER) + model
        lay = dict(motions=[dict(records=0x100, size=len(task))], anim=0x100 + len(task), records=len(model))
        with mock.patch.object(T.stage_capture, 'layout', return_value=lay):
            self.assertEqual(T.spin_words(m, {}), {'task': 0x100 + A.ANIM_ZONE_BASE + 0x80 + 8})
        with mock.patch.object(T.stage_capture, 'layout', return_value=dict(motions=[], anim=None, records=0)):
            self.assertEqual(T.spin_words(m, {}), {})


class SampleTests(unittest.TestCase):
    def setUp(self):
        self.p = FakePine()
        put = lambda a, f, *x: self.p.put(a, struct.pack('<' + f, *x))  # noqa: E731
        put(L.SCENE, 'I', 10)
        put(T.B['stage_key'], 'I', 2)
        put(T.SLOTS + 4 * T.TRACK_SLOT, 'I', 13)
        put(T.SLOTS + 0x1d70 + 4 * T.TRACK_SLOT, 'I', OBJECT)
        put(T.VIEWS_ROOT, 'I', ROOT)
        put(T.B['ctx_ptr'], 'I', CONTEXT)
        put(OBJECT + 4, 'f', 7.0)
        put(OBJECT + 0x10, 'I', 1)
        put(ROOT + 0xf8 + 4 * T.TRACK_SLOT, 'I', CAMERA)
        put(ROOT + 0x10, '8f', 1, 2, 3, 0, 4, 5, 6, 0)
        put(CAMERA + 0x1e0, '8f', 9, 8, 7, 0, 6, 5, 4, 0)
        self.put = put

    def test_a_frame_of_the_track(self):
        r = T.Sampler(self.p).sample()
        self.assertEqual((r['type'], r['stage'], r['at'], r['keys'], r['eye'], r['target'], r['inv']),
                         (13, 2, 7.0, [9, 8, 7, 6, 5, 4], [1, 2, 3], [4, 5, 6], None))
        self.put(CONTEXT + T.CONTEXT_INVERSE, 'I', PAIR)
        self.put(PAIR, '16f', *range(16))
        self.assertEqual(T.Sampler(self.p).sample()['inv'], list(range(16)))

    def test_no_track_no_frame(self):
        self.put(OBJECT + 0x10, 'I', 0)
        self.assertEqual(T.Sampler(self.p).sample()['type'], -1)
        self.put(T.SLOTS + 4 * T.TRACK_SLOT, 'I', 2)
        self.assertEqual(T.Sampler(self.p).sample()['type'], -1)


if __name__ == '__main__':
    unittest.main()
