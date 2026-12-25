#!/usr/bin/env python3
"""Tests for sound_capture.py on a fake PINE.

    python3 -I tools/test_sound_capture.py
"""
from __future__ import annotations

import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402
import sound_capture as S  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402


def pine(frame: int) -> FakePine:
    p = FakePine()
    p.put(L.FRAMES, struct.pack('<I', frame))
    p.put(L.SCENE, struct.pack('<i', 8))
    p.put(S.PHASE, struct.pack('<i', 2))
    p.put(S.SLIDERS_AT, struct.pack('<15f', *[k + 0.5 for k in range(15)]))
    p.put(S.WORDS_AT + 4 * S.FIRST_WORD, struct.pack('<9f', *range(9)))
    for k in range(S.BUSES):
        p.put(S.BUSES_AT + S.BUS_STEP * k, struct.pack('<f', 0.25 * k))
    return p


class SoundCaptureTests(unittest.TestCase):
    def test_a_poll_reads_the_sliders_the_words_and_every_bus(self):
        s = S.Driver(pine(7)).sample('attract')
        self.assertEqual((s['frame'], s['ok'], s['part'], s['scene'], s['phase']), (7, True, 'attract', 8, 2))
        self.assertEqual(s['sl'], [k + 0.5 for k in range(15)])
        self.assertEqual(s['words'], [float(k) for k in range(9)])
        self.assertEqual(s['bus'], [0.25 * k for k in range(S.BUSES)])

    def test_voices_keep_a_frame_s_sleepers_and_the_records_that_changed(self):
        p = pine(7)
        task, entry = 0x7a0000, 0x52a000
        p.put(S.ASLEEP + 4, struct.pack('<I', task))
        p.put(task + 0x26, struct.pack('<h', 3))
        p.put(S.VOICES_AT + S.VOICE * 2 + S.V_ENTRY, struct.pack('<I', entry))
        p.put(entry, b'\x05')
        v = S.VoicePoll(p)
        for frame in (7, 7, 8, 9):                          # the first poll finds the task, the next reads it
            p.put(L.FRAMES, struct.pack('<I', frame))
            if frame == 9:
                p.put(S.VOICES_AT + S.VOICE * 5, b'\x01')
            v.poll('attract')
        d = v.data()
        self.assertEqual([f['frame'] for f in d['frames']], [7, 8, 9])
        a, b = d['frames'][0]['tasks']['1']
        self.assertEqual((a, struct.unpack_from('<h', bytes.fromhex(b), 0x26)[0]), (task, 3))
        self.assertEqual([len(f['voices']) for f in d['frames']], [S.VOICES, 0, 1])
        self.assertEqual(bytes.fromhex(d['entries'][str(entry)])[0], 5)

    def test_music_keeps_the_last_settled_read_of_a_frame(self):
        p = pine(7)
        handle = 0x7b0000
        p.put(S.NEXT_SCENE, struct.pack('<i', 54))
        p.put(S.LEVEL_AT, struct.pack('<4f3i', 0.5, 0.25, 1.0, -0.125, 1, 0, 0x158))
        p.put(S.MEMORY_AT, struct.pack('<3i', 0x110c000, 0x62, 0))
        p.put(S.STREAM, struct.pack('<I', handle))
        p.put(handle, b'\x01\x03')
        p.put(S.STEPS, struct.pack('<i', 12))
        p.put(S.MANAGER, struct.pack('<I', 0x7c0000))
        p.put(0x7c0000 + S.CHILDREN, struct.pack('<h', 2))
        for k, (task, parent) in enumerate(((0x7c1000, 0x7c0000), (0x7c2000, 0x7c1000))):   # one under the manager, one deeper
            p.put(S.ASLEEP + 4 * k, struct.pack('<I', task))
            p.put(task, bytes(S.TASK_READ))
            p.put(task + S.T_PARENT, struct.pack('<I', parent))
            p.put(task + S.T_UPDATE, struct.pack('<I', 0x2741a0))
            p.put(task + S.T_SLEEP, struct.pack('<h', 3))
            p.put(task + S.T_REQUEST, struct.pack('<3i', 0, 4, 0x35 + k))
        p.put(S.READS, struct.pack('<I', 0x3a0000))
        p.put(S.HOLD, b'\x01')
        p.put(S.BRIGHT, struct.pack('<f', 0.75))
        p.put(S.TIMER, struct.pack('<i', 91))
        p.put(L.FIGHTERS[0] + S.F_OFFER, struct.pack('<i', 1))
        p.put(L.FIGHTERS[0] + S.F_COUNT, struct.pack('<2i', 8, 0x5a))
        m = S.MusicPoll(p)
        m.poll('training')                                  # the first poll finds the stream's handle and the key-ons
        self.assertEqual(m.frames, [])
        m.poll('training')
        p.put(L.FRAMES, struct.pack('<I', 8))
        p.put(S.MEMORY_AT + 8, struct.pack('<i', 1))
        m.poll('training')
        self.assertEqual([f['frame'] for f in m.frames], [7, 8])
        self.assertEqual(m.frames[0], {'frame': 7, 'part': 'training', 'scene': 8, 'next': 54, 'phase': 2, 'level': [0.5, 0.25, 1.0, -0.125],
                                       'stop': 1, 'track': 0x158, 'memory': [0x110c000, 0x62, 0], 'status': 3, 'steps': 12, 'reads': 1,
                                       'hold': 1, 'bright': 0.75, 'children': 2, 'timer': 91, 'offer': 1, 'count': [8, 0x5a],
                                       'keyed': [[0x2741a0, 3, 0, 4, 0x35]]})
        self.assertEqual(m.frames[1]['memory'][2], 1)

    def test_continue_driver_starts_after_each_phase_frame(self):
        d = S.ContinueDriver.__new__(S.ContinueDriver)
        rows = [{'scene': L.SCENE_BATTLE, 'next': -1, 'phase': S.CONTINUE, 'timer': t} for t in range(-1, 13)]
        rows.append({'scene': L.SCENE_SELECT, 'next': -1, 'phase': 0, 'timer': -1})
        d.music = S.MusicPoll(FakePine())
        starts, writes = [], []
        d.sample = lambda part: d.music.frames.append(rows[len(d.music.frames)])
        d.one_frame = lambda bits: starts.append((d.music.frames[-1]['timer'], bits))
        d._write = writes.extend
        d.pads = lambda a, b: self.assertEqual((a, b), (0, 0))
        self.assertTrue(d.start_at((2, 9, 11), 5.0))
        self.assertEqual(starts, [(t, L.PAD_START) for t in (2, 9, 11)])
        self.assertEqual(set(writes), {(S.CHARACTER_CHANGE, 1)})

    def test_music_summary_has_a_line_a_change(self):
        row = {'frame': 1, 'part': 'attract', 'scene': 8, 'next': 8, 'phase': 2, 'level': [1.0, 1.0, 1.0, 0.0], 'stop': 0, 'track': 3,
               'memory': [0, -1, 0], 'status': 3}
        frames = [row, {**row, 'frame': 2, 'level': [0.9, 0.0, 1.0, -0.1]}, {**row, 'frame': 3, 'scene': 10, 'status': 0}]
        lines = S.music_summary(frames)
        self.assertEqual([int(x.split()[0]) for x in lines], [1, 3])
        self.assertIn('scene 10', lines[1])

    def test_reduce_keeps_the_last_settled_poll_of_a_frame(self):
        polls = [{'frame': f, 'ok': ok, 'n': n} for n, (f, ok) in enumerate([(1, True), (1, True), (2, False), (3, True), (3, False)])]
        self.assertEqual([p['n'] for p in S.reduce(polls)], [1, 3])


if __name__ == '__main__':
    unittest.main()
