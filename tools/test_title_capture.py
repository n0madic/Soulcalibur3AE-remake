#!/usr/bin/env python3
"""Tests for title_capture.py on a synthetic EE memory.

    python3 -I tools/test_title_capture.py
"""
import base64
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402
import title_capture as T  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

CONTEXT = 0x600000


class Memory:
    """A driver on a fake memory: `pads` aside, what Capture asks of results_capture.Driver."""

    def __init__(self):
        self.p = FakePine()
        self.p.put(T.CONTEXT_PTR, struct.pack('<I', CONTEXT))
        self.p.put(CONTEXT + T.CONTEXT_EYE, struct.pack('<8f', 1, 2, 3, 0, 0, 0, -1, 0))
        for k, f in enumerate(L.FIGHTERS):
            for at, size in T.SPANS.values():
                self.p.put(f + at, bytes([k + 1]) * size)

    def read(self, addr, size):
        from swing_capture import read
        return read(self.p, addr, size)


def frame(v, count, v2=None):
    return dict(v=v, v2=v if v2 is None else v2, count=count, floor=int(count > 15), ring=[count, 0], eye=[1.0, 2.0, 3.0, 0.0, 0.0, 0.0, -1.0, 0.0], blocks={'at': count})


class TitleCaptureTests(unittest.TestCase):
    def test_blocks_come_back_as_the_writes_that_restore_them(self):
        d = Memory()
        c = T.Capture(d, [])
        b = c.blocks()
        self.assertEqual(len(b), 2 * len(T.SPANS))
        self.assertEqual(base64.b64decode(b['1near']), b'\2\2\2\2')
        w = T.block_writes(b)
        self.assertEqual(len(w), sum(size for _, size in T.SPANS.values()) // 4 * 2)
        self.assertEqual(w[0], (L.FIGHTERS[0] + T.SPANS['scale'][0], 0x01010101))
        self.assertEqual(c.eye(), [1, 2, 3, 0, 0, 0, -1, 0])

    def test_a_title_keeps_one_sample_a_frame_up_to_the_dim(self):
        d = Memory()
        c = T.Capture(d, [])
        c.titles.append([])
        for v, count in ((10, 0), (10, 0), (11, 1), (99, 60)):
            d.p.put(L.FRAMES, struct.pack('<I', v))
            d.p.put(T.SCENE_COUNTER, struct.pack('<I', count))
            c.frame()
        self.assertEqual([(f['v'], f['count']) for f in c.titles[0]], [(10, 0), (11, 1)])

    def test_reduce_gives_each_title_the_last_bout_the_ranking_and_its_dark_frames(self):
        scene = lambda s, n: dict(scene=s, blocks={'n': n}, eye=[float(n)] * 8, stage=n + 0x100, page=n % 6)  # noqa: E731
        trail = [scene(29, 0), dict(scene=6, written=False), scene(8, 1), scene(16, 2), scene(10, 3), scene(13, 4),
                 dict(scene=6, written=False), scene(8, 5), dict(scene=6, written=True)]
        titles = [[frame(1, 0), frame(2, 3), frame(3, 4, 5), frame(4, 31)], [frame(9, 30)], []]
        out = T.reduce(trail, titles)
        self.assertEqual([t['bout'] for t in out], [None, {'n': 1}, None])
        self.assertEqual([t['ranking'] for t in out], [None, dict(eye=[3.0] * 8, stage=0x103, page=3), None])
        self.assertEqual([[f['count'] for f in t['frames']] for t in out], [[3], [30], []])
        self.assertEqual(out[0]['frames'][0], dict(count=3, eye=[1.0, 2.0, 3.0], dir=[0.0, 0.0, -1.0], floor=0))
        self.assertEqual([t['ring'] for t in out], [[0, 0], [30, 0], None])
        self.assertEqual([t['blocks'] for t in out], [{'at': 0}, {'at': 30}, None])

    def test_the_entry_of_the_next_title(self):
        c = T.Capture(Memory(), [None, {'blocks': {}}])
        self.assertIsNone(c.to_write())
        c.titles.append([])
        self.assertEqual(c.to_write(), {'blocks': {}})
        c.titles.append([])
        self.assertIsNone(c.to_write())


if __name__ == '__main__':
    unittest.main()
