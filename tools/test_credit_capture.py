#!/usr/bin/env python3
"""Tests for credit_capture.py on synthetic polls.

    python3 -I tools/test_credit_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import credit_capture as C  # noqa: E402


def g_block(phase=2, kind=0, mode=1, result=0, human=0, window=0):
    g = bytearray(0x60)
    struct.pack_into('<b', g, 0xe, result)
    struct.pack_into('<b', g, 0x16, human)
    struct.pack_into('<i', g, 0x1c, kind)
    struct.pack_into('<H', g, 0x1e, mode)
    struct.pack_into('<i', g, 0x28, phase)
    struct.pack_into('<i', g, 0x4c, window)
    return bytes(g)


def poll(frame, scene=8, clean=True, **kw):
    s = {'frame': frame, 'clean': clean, 'part': 'run', 'scene': scene}
    s.update(C.decode(g_block(**kw), struct.pack('<h', 1), struct.pack('<i', 4), [0, 1]))
    return s


class CreditCaptureTests(unittest.TestCase):
    def test_decode_reads_the_words(self):
        d = C.decode(g_block(phase=0x19, kind=0, mode=1, result=5, human=1, window=1), struct.pack('<h', 1),
                     struct.pack('<i', 3), [0, 1])
        self.assertEqual((d['phase'], d['kind'], d['mode'], d['result'], d['human'], d['window']), (0x19, 0, 1, 5, 1, 1))
        self.assertEqual((d['hud'], d['layout'], d['sides']), (1, 3, [0, 1]))

    def test_blink_part(self):
        self.assertEqual(C.blink_part(0x2f), (True, 0, 0))
        self.assertEqual(C.blink_part(0x30), (False, 0, 0))
        self.assertEqual(C.blink_part(0x40 * 2 + 1), (True, 2, 0))
        self.assertEqual(C.blink_part(0x40 * 3 + 0x3f), (False, 3, 1))

    def test_wanted_names_the_states(self):
        self.assertEqual(C.wanted(poll(0x40, phase=2)), [('fight_step1', True)])
        self.assertEqual(C.wanted(poll(0x40, kind=1)), [('demo_1', True)])
        self.assertEqual(C.wanted(poll(0x40, kind=1, phase=0)), [], 'a demonstration bout before its intro shows its load')
        self.assertEqual(C.wanted(poll(0x40, kind=1, phase=1), C.INTRO_AGE), [('demo_intro', True)])
        self.assertEqual(C.wanted(poll(0x40, kind=1, phase=1), C.INTRO_AGE - 1), [], 'the intro\'s first frames fade in')
        self.assertEqual(C.wanted(poll(0, phase=4, result=5)), [('wait', True)])
        self.assertEqual(C.wanted(poll(0, phase=4, result=4)), [], 'a loss outside versus waits too, but is not the shot')
        self.assertEqual(C.wanted(poll(0x80, phase=0x19)), [('ending_step2', True)])
        self.assertEqual(C.wanted(poll(0, scene=C.SCENE_TITLE)), [('title', True), ('title_off', False)])
        self.assertEqual(C.wanted(poll(0, scene=C.SCENE_RANKING), C.SETTLE - 1), [], 'a new scene shows the last one\'s frame')
        self.assertEqual(C.wanted(poll(0x40, phase=2), 0), [('fight_step1', True)], 'the fight needs no settling')

    def test_reduce_keeps_clean_frames_and_whole_shots(self):
        cap = C.reduce([poll(10), poll(10, clean=False, phase=9), poll(11, phase=3)],
                       [{'name': 'a', 'file': 'a.png', 'before': 0x05, 'after': 0x10},
                        {'name': 'b', 'file': 'b.png', 'before': 0x2a, 'after': 0x31}])
        self.assertEqual([f['frame'] for f in cap['frames']], [10, 11])
        self.assertEqual(cap['frames'][0]['phase'], 2, 'a torn poll is dropped')
        self.assertNotIn('clean', cap['frames'][0])
        self.assertEqual([sh['name'] for sh in cap['shots']], ['a'], 'a shot across the blink\'s edge is dropped')
        self.assertTrue(any(line.startswith('shot a') for line in C.summary(cap)))

    def test_the_full_screen_pictures(self):
        # from save states: each of PICTURES once, PICTURE_AGE vsyncs into its scene, whatever the blink; after the results
        # scene 0x10 is a cleared run's
        d = C.Driver.__new__(C.Driver)
        d.state_slot, d.taken, d.state_at, d.cleared, shot = 10, set(), (None, 0), False, []

        def take(name, _s, blinks=True):
            shot.append((name, blinks))
            d.taken.add(name)

        d._shoot = take                                        # type: ignore[method-assign]
        d._maybe_shoot(poll(1000, scene=C.SCENE_OVER))
        d._maybe_shoot(poll(1000 + C.PICTURE_AGE - 1, scene=C.SCENE_OVER))
        self.assertEqual(shot, [])
        d._maybe_shoot(poll(1000 + C.PICTURE_AGE, scene=C.SCENE_OVER))
        d._maybe_shoot(poll(1001 + C.PICTURE_AGE, scene=C.SCENE_OVER))
        self.assertEqual(shot, [('game_over', False)])
        d._maybe_shoot(poll(2000, scene=C.SCENE_RESULTS))
        d._maybe_shoot(poll(3000, scene=C.SCENE_OVER))
        d._maybe_shoot(poll(3000 + C.PICTURE_AGE, scene=C.SCENE_OVER))
        self.assertEqual(shot[1:], [('cleared', False)])
        kept = C.reduce([], [{'name': 'cleared', 'file': 'c.png', 'before': 0x2a, 'after': 0x35}])
        self.assertEqual(len(kept['shots']), 1, 'a still picture may span the blink')

    def test_the_human_does_not_lose_on_the_way(self):
        # regression: a capture for the cleared run's picture lost its first battle and never came to scene 0x10 after the results
        d = C.Driver.__new__(C.Driver)
        d.full, wrote, life = bytes(4), [], [240.0]
        d.read = lambda _a, _n: struct.pack('<f', life[0])      # type: ignore[method-assign]
        d._write = wrote.extend                                 # type: ignore[method-assign]
        d._keep_life(0x1000)
        self.assertEqual(wrote, [])
        life[0] = 13.5
        d._keep_life(0x1000)
        self.assertEqual(wrote, [(0x1000 + C.L.F_LIFE, struct.unpack('<I', struct.pack('<f', 240.0))[0])])

    def test_the_run_of_a_state(self):
        """`ladder` reads battle n's opponent and costume from the caches' entries n (0x54097f + n, 0x540988 + n)."""
        ee = bytearray(0x600000)
        human = 0x3dd380
        struct.pack_into('<I', ee, 0x4197d0, human)
        struct.pack_into('<2h', ee, human + 0x2368, 0x24, 5)
        struct.pack_into('<7i', ee, human + 0x517c, 60, 0, 1, 2, 33, 0, 0)
        struct.pack_into('<f', ee, human + 0x4e84, 499.5)
        ee[0x41a1ee], ee[0x41a1ef], ee[0x41a1f0], ee[0x55b758] = 12, 0x26, 0, 2
        struct.pack_into('<i', ee, 0x41a0dc, 2)
        ee[0x54097f + 1:0x54097f + 3], ee[0x540988 + 1:0x540988 + 3] = b'\x1e\x0f', b'\x03\x04'
        self.assertEqual(C.ladder(ee), {
            'course': 12, 'final': 0x26, 'boss': 0, 'battle': 2, 'opponents': [0x1e, 0xf] + [0] * 7, 'costumes': [3, 4] + [0] * 7,
            'fight_count': 2, 'human': 0x24, 'human_k': 5, 'clock': [60, 0, 1, 2, 33, 0, 0], 'score': 499.5})


if __name__ == '__main__':
    unittest.main()
