#!/usr/bin/env python3
"""Tests for ranking_capture.py on synthetic polls.

    python3 -I tools/test_ranking_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ranking_capture as R  # noqa: E402

TASK = 0x7a0000


def sprite(parent, frames=3, tex=0x3d, centre=(1.5, 2.5), alpha=0x80, flags=0x80001, row=4):
    t = bytearray(R.SPRITE_SIZE)
    struct.pack_into('<I', t, R.T_PARENT, parent)
    struct.pack_into('<i', t, R.T_FRAMES, frames)
    t[0x68] = tex
    struct.pack_into('<2f', t, 0x70, *centre)
    t[0x93] = alpha
    struct.pack_into('<2f', t, 0xa0, 64.0, 32.0)
    struct.pack_into('<f', t, 0xa8, 0.09)
    struct.pack_into('<2f', t, 0xb0, 1.0, 1.0)
    t[0xbd] = 2
    struct.pack_into('<iI', t, 0xc0, row, flags)
    return t.hex()


def poll(frame, c, sprites=None, clean=True, scene=R.SCENE_RANKING, store=False):
    s = {'frame': frame, 'clean': clean, 'scene': scene, 'page': 3, 'words': [9, 0, 9, 900], 'task': TASK, 'c': c,
         'sprites': sprites or {}}
    if store:
        s['store'] = '00' * R.STORE_SIZE
        s['usage'] = '00' * R.USAGE_SIZE
    return s


class RankingCaptureTests(unittest.TestCase):
    def test_decode_sprite_reads_the_fields(self):
        d = R.decode_sprite(bytes.fromhex(sprite(TASK, 5, 0x12, (2200.0, 131.0), 0xff, 0x80002, 7)))
        self.assertEqual(d[0], TASK)
        self.assertEqual(d[1], 5)
        self.assertEqual(d[5], 0x12)
        self.assertEqual(d[6:9], [2200.0, 131.0, 0xff])
        self.assertEqual(d[9:11], [64.0, 32.0])
        self.assertAlmostEqual(d[11], 0.09, places=6)
        self.assertEqual(d[14:17], [2, 7, 0x80002])

    def test_reduce_drops_a_poll_among_the_page_tasks_being_freed(self):
        both = {'7a0190': sprite(TASK), '7a0320': sprite(TASK)}
        frames = R.reduce([poll(100, None, store=True), poll(101, 1, {}), poll(102, 2, both), poll(103, 3, both),
                           poll(103, 4, {'7a0190': sprite(TASK)})])[0]['frames']
        self.assertEqual([f['c'] for f in frames], [1, 2, 3])
        frames = R.reduce([poll(100, None, store=True), poll(101, 1, both), poll(102, 2, both)])[0]['frames']
        self.assertEqual([f['c'] for f in frames], [1, 2])

    def test_reduce_keeps_the_last_clean_poll_of_each_page_frame(self):
        frames = R.reduce([
            poll(100, None, store=True),
            poll(101, 1, {'7a0190': sprite(TASK, alpha=1)}),
            poll(101, 1, {'7a0190': sprite(TASK, alpha=2)}),
            poll(102, 2, {'7a0190': sprite(TASK, alpha=9)}, clean=False),
            poll(102, 2, {'7a0190': sprite(TASK, alpha=3)}),
            poll(103, 2, {}, scene=0xd),
        ])
        self.assertEqual(len(frames), 1)
        self.assertEqual(frames[0]['page'], 3)
        self.assertEqual([f['c'] for f in frames[0]['frames']], [1, 2])
        self.assertEqual(frames[0]['frames'][0]['sprites']['7a0190'][8], 2, 'the frame\'s last clean poll')
        self.assertEqual(frames[0]['frames'][1]['sprites']['7a0190'][8], 3, 'a torn poll is dropped')

    def test_each_store_poll_starts_a_scene(self):
        scenes = R.reduce([poll(1, None, store=True), poll(2, 1), poll(900, None, store=True), poll(901, 1)])
        self.assertEqual(len(scenes), 2)
        self.assertEqual([len(s['frames']) for s in scenes], [1, 1])
        self.assertEqual(R.summary(scenes)[0], 'page 3: 1 frames, c 1 .. 1, 0 page children')


class FakeBatch:
    """swing_capture.Batch over a dict of addresses: what `Driver.sample` reads."""
    mem: dict = {}

    def __init__(self):
        self.ranges = []

    def add(self, key, addr, size):
        self.ranges.append((key, addr, size))

    def run(self, _pine):
        return {k: FakeBatch.mem.get(a, bytes(n))[:n].ljust(n, b'\0') for k, a, n in self.ranges}


class SampleTests(unittest.TestCase):
    def test_a_null_page_task_without_a_last_one_reads_no_frame(self):
        import swing_capture
        saved = swing_capture.Batch
        swing_capture.Batch = FakeBatch
        try:
            FakeBatch.mem = {R.SCENE: struct.pack('<i', R.SCENE_RANKING), R.PAGE_TASK: bytes(4)}
            d = R.Driver(None)
            s = d.sample()
            self.assertIsNone(s['c'])
            self.assertEqual(d.task, 0)
        finally:
            swing_capture.Batch = saved


if __name__ == '__main__':
    unittest.main()
