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

    def test_reduce_keeps_the_last_settled_poll_of_a_frame(self):
        polls = [{'frame': f, 'ok': ok, 'n': n} for n, (f, ok) in enumerate([(1, True), (1, True), (2, False), (3, True), (3, False)])]
        self.assertEqual([p['n'] for p in S.reduce(polls)], [1, 3])


if __name__ == '__main__':
    unittest.main()
