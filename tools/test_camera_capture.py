#!/usr/bin/env python3
"""Tests for camera_capture.py's shake starts (--start-shakes) and eye rows (eyes) without an emulator.

    python3 -I tools/test_camera_capture.py
"""
import os
import struct
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import camera_capture as C  # noqa: E402
import pad_script  # noqa: E402


class StartShakes(unittest.TestCase):
    def test_the_words_are_a_commands_start(self):
        mem = bytearray(b'\xff' * 0xd0)
        writes = C.shake_start(2, 0.08)
        for off, words in writes:
            struct.pack_into('<%dI' % len(words), mem, off, *words)
        for got, want in zip(struct.unpack_from('<3f', mem, 0x80), (0.0, 0.0, 0.06)):          # 3/4 of the amplitude, the other axes 0
            self.assertAlmostEqual(got, want, places=7)
        for got, want in zip(struct.unpack_from('<3f', mem, 0xb0), (0.5, 0.65, 0.5)):
            self.assertAlmostEqual(got, want, places=6)
        self.assertEqual(struct.unpack_from('<2I', mem, 0xc0), (1, 0))                         # fresh, no step yet
        self.assertEqual(writes[-1], (0x90, [1]))                                              # on last

    def test_the_hook_starts_one_every_so_many_frames_in_the_views_object(self):
        with mock.patch.object(pad_script, 'write_words') as w:
            hook = C.shake_hook('pine', 'B03', 1)
            for _ in range(2 * C.SHAKE_EVERY):
                hook({})
        self.assertEqual(w.call_count, 2 * len(C.shake_start(1, 0.1)))
        self.assertEqual(w.call_args[0][:3], ('pine', 0x445220 + 0x90, [1]))


class PokeHook(unittest.TestCase):
    def test_the_hook_pokes_once_at_the_scenarios_fight_frame(self):
        self.assertIsNone(C.poke_hook('pine', {'name': 'no poke'}))
        sc = {'name': 'x', 'poke': {'side': 0, 'offset': 0x272f, 'value': 0x40, 'frame': 5}}
        frame = lambda phase, timer: {'g419d': (bytes(C.PHASE_OFF) + struct.pack('<ii', phase, timer)).hex()}  # noqa: E731
        poked = []
        with mock.patch.object(pad_script, 'poke', side_effect=lambda pine, s, phase, timer: poked.append((phase, timer))):
            C.poke_hook('pine', sc)(frame(2, 7))
        self.assertEqual(poked, [(2, 7)])                                                      # the bout's phase and its timer


class ReplayHook(unittest.TestCase):
    @staticmethod
    def frame(phase, timer):
        return {'g419d': (bytes(C.PHASE_OFF) + struct.pack('<ii', phase, timer)).hex()}

    def test_the_replays_pads_and_its_end(self):
        pads = []
        hook = C.replay_hook(pads.append, 90)
        first, last, bits = C.REPLAY_PADS[0]
        for timer in (0, first - 1, first, last - 1):
            self.assertFalse(hook(self.frame(C.REPLAY_PHASE, timer)))
        self.assertEqual(pads, [0, 0, bits, bits])
        self.assertFalse(hook(self.frame(C.REPLAY_PHASE + 1, C.REPLAY_AFTER - 1)))
        self.assertTrue(hook(self.frame(C.REPLAY_PHASE + 1, C.REPLAY_AFTER)))
        self.assertEqual(len(pads), 4)                                                         # no pad after the replay

    def test_a_round_without_a_replay_ends_later(self):
        hook = C.replay_hook(lambda bits: None, 90)
        self.assertFalse(hook(self.frame(C.REPLAY_PHASE + 1, C.REPLAY_AFTER)))
        self.assertTrue(hook(self.frame(C.REPLAY_PHASE + 1, 90)))


class EyeRows(unittest.TestCase):
    @staticmethod
    def read(timer, ctx, eye=0.0, codes=(b'', b'')):
        v = lambda x: struct.pack('<3f', x, 0.0, 0.0)  # noqa: E731
        return {'phase': struct.pack('<ii', 2, timer), 'state': struct.pack('<ii', 0, 1), 'root_shake': bytes(0x14), 'eye': v(eye),
                'ctx': v(ctx), ('codes', 0): codes[0].ljust(19, b'\0'), ('codes', 1): codes[1].ljust(19, b'\0')}

    def test_a_row_per_drawn_eye_with_the_meshes_since_the_last(self):
        rows = C.eye_rows([self.read(1, 1.0), self.read(2, 1.0, 5.0, (b'', b'\0\3')), self.read(2, 2.0, 6.0), self.read(3, 2.0, 7.0),
                           self.read(3, 3.0, 8.0, (b'\4', b''))])
        self.assertEqual([(r['timer'], r['mesh'], struct.unpack('<3f', bytes.fromhex(r['eye']))[0]) for r in rows], [(2, [1], 6.0), (3, [], 8.0)])


if __name__ == '__main__':
    unittest.main()
