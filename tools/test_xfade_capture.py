#!/usr/bin/env python3
"""Tests for xfade_capture.py on synthetic polls.

    python3 -I tools/test_xfade_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import xfade_capture as X  # noqa: E402


def poll(frame, busy=0, copy=0, clean=True, tasks=(), phase=6, time_=10):
    s = {'frame': frame, 'clean': clean, 'kind': 0, 'phase': phase, 'time': time_, 'busy': busy, 'copy': copy}
    if tasks:
        s['tasks'] = [{'stage': st, 'elapsed': el, 'alpha': al} for st, el, al in tasks]
    return s


class XFadeCaptureTests(unittest.TestCase):
    def test_decode_reads_the_words(self):
        g = bytearray(0x30)
        struct.pack_into('<3i', g, 0x1c, 1, 0, 0)
        struct.pack_into('<2i', g, 0x28, 7, 42)
        r = bytearray(X.R_SIZE)
        r[0] = 3
        r[0xef - X.R_WORDS] = 5
        r[0xf0 - X.R_WORDS] = 2
        struct.pack_into('<2I', r, 0xf8 - X.R_WORDS, 0x1a0000, 0x1b0000)
        d = X.decode(bytes(g), bytes(r), 1, 2, 1, 4)
        self.assertEqual(d, {'kind': 1, 'phase': 7, 'time': 42, 'director': 4, 'busy': 1, 'hold': 2, 'pace': 1, 'save': 3,
                             'copy': 5, 'copy_mode': 2, 'buffer': 0x1a0000, 'copied': 0x1b0000})

    def test_decode_task_names_the_stage(self):
        t = bytearray(X.TASK_READ)
        struct.pack_into('<I', t, X.T_UPDATE, 0x14df88)
        t[0x25] = 1
        struct.pack_into('<f', t, X.T_ALPHA, 0.5)
        struct.pack_into('<f', t, X.T_ELAPSED, 3.0)
        struct.pack_into('<f', t, X.T_FRAMES, 6.0)
        self.assertEqual(X.decode_task(bytes(t)), {'stage': 3, 'state': 0, 'dead': 1, 'alpha': 0.5, 'elapsed': 3.0, 'frames': 6.0})
        struct.pack_into('<I', t, X.T_UPDATE, 0x123456)
        self.assertEqual(X.decode_task(bytes(t))['stage'], 0, 'an unknown update is stage 0')

    def test_reduce_keeps_the_last_clean_poll_of_a_vsync(self):
        frames = X.reduce([poll(2, copy=1), poll(1), poll(2, copy=2), poll(2, copy=9, clean=False)])
        self.assertEqual([(f['frame'], f['copy']) for f in frames], [(1, 0), (2, 2)])
        self.assertNotIn('clean', frames[0])

    def test_fades_follow_the_busy_flag_and_the_copy(self):
        frames = [poll(1), poll(2, busy=1, copy=5, phase=0x16, time_=3), poll(3, busy=1, copy=0xff, tasks=[(3, 1.0, 0.75)]),
                  poll(4, busy=1, tasks=[(3, 2.0, 0.5)]), poll(5), poll(6, busy=1, copy=0xff)]
        out = X.fades(frames)
        self.assertEqual(len(out), 2)
        first, second = out
        self.assertEqual((first['start'], first['phase'], first['time'], first['request'], first['copied'], first['end']),
                         (2, 0x16, 3, 2, 3, 5))
        self.assertEqual(first['tasks'], [(3, 3, 1.0, 0.75), (4, 3, 2.0, 0.5)])
        self.assertEqual((second['start'], second['request'], second['copied'], second['end']), (6, None, None, None),
                         'a copy without a request is not counted; an open fade is kept')

    def test_summary(self):
        self.assertEqual(X.summary({'frames': []}), ['no frames'])
        lines = X.summary({'frames': [poll(1), poll(2, busy=1, copy=5), poll(3)],
                           'pictures': [{'file': 'a.png', 'frame': 2}]})
        self.assertEqual(lines[0], '3 frames, vsync 1 .. 3')
        self.assertTrue(lines[1].startswith('fade from vsync 2 (kind 0, phase 0x6 frame 10): request 2, copied None, end 3'))
        self.assertEqual(lines[-1], 'picture a.png (vsync 2)')

    def test_dimmed_runs(self):
        frames = [dict(poll(1), bright=1.0), dict(poll(2, phase=5, time_=40), bright=0.6, xfades=0),
                  dict(poll(3, phase=5, time_=41), bright=0.5, xfades=2), dict(poll(4), bright=1.0), poll(5),
                  dict(poll(6, phase=5, time_=90), bright=0.9, xfades=0)]
        self.assertEqual(X.dimmed(frames), [(2, 3, 5, 40, 0.5, 2), (6, 6, 5, 90, 0.9, 0)])
        lines = X.summary({'frames': frames})
        self.assertEqual(lines[1], 'brightness below 1 from vsync 2 to 3 (phase 0x5 frame 40): lowest 0.5000, X-Fade tasks 2')


if __name__ == '__main__':
    unittest.main()
