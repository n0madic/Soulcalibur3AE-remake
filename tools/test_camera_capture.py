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
import force_commands  # noqa: E402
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


class PlayersBout(unittest.TestCase):
    """--player / --orbits: the throw camera's captures."""

    @staticmethod
    def frame(phase, kind):
        block = bytearray(C.PHASE_OFF + 8)
        struct.pack_into('<H', block, C.BATTLE_KIND - C.G_BLOCKS['g419d'][0], kind)
        struct.pack_into('<ii', block, C.PHASE_OFF, phase, 7)
        return {'g419d': bytes(block).hex()}

    def test_the_battle_kind_goes_0_and_the_intro_runs_again(self):
        then = mock.Mock(return_value=True)
        with mock.patch.object(pad_script, 'write_words') as w:
            hook = C.player_hook('pine', 'B03', then)
            for phase, kind in ((0, 1), (1, 0), (2, 1)):
                self.assertTrue(hook(self.frame(phase, kind)))                                 # `then`'s answer
            w.assert_not_called()
            C.player_hook('pine', 'B03')(self.frame(1, 1))
        self.assertEqual(w.mock_calls, [mock.call('pine', 0x41971c, [0], pad_script.WRITE16, 2), mock.call('pine', 0x41972c, [0xffffffff])])
        self.assertEqual(then.call_count, 3)

    def test_both_camera_sets_once(self):
        sets = {0x900000: struct.pack('<3I', 1, 12, 20) + b'track..1', 0xa00000: struct.pack('<2I', 0, 8)}
        p1, p2 = (f + C.A10_SHIFT['B03'] + C.F_SETS for f in C.FIGHTERS)
        for at2, want in ((0xa00000, [0x900000, 0xa00000]), (0x900000, [0x900000]), (0, [0x900000])):
            mem = {p1: struct.pack('<I', 0x900000), p2: struct.pack('<I', at2)}

            def read(_pine, at, size):
                for base, data in [*mem.items(), *sets.items()]:
                    if base <= at < base + len(data):
                        return data[at - base:at - base + size]
                raise AssertionError(hex(at))
            with mock.patch.object(C, 'read', side_effect=read):
                got = C.camera_sets('pine', 'B03')
            self.assertEqual([(g['at'], bytes.fromhex(g['hex'])) for g in got], [(at, sets[at]) for at in want])

    def test_the_flags_of_a_throws_track_alone(self):
        rows = ((47, 5, -32767), (47, 5, 97), (46, 5, -32765))                             # a track, an orbit, another command
        code = b''.join(b''.join(b'\x89' + struct.pack('>h', v) for v in row) + bytes(3) for row in rows)
        at = [[k + 12 * n for k in (0, 3, 6, 9)] for n in range(len(rows))]                # each push's address, the call's
        with mock.patch.object(force_commands, 'runs', return_value=iter([at])):
            self.assertEqual(C.throw_flags(code, 0), [7])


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


class SceneHook(unittest.TestCase):
    """The hook of `scenes`: a drawn round, a lost match, its continue and a challenger."""

    class Driver:
        def __init__(self):
            self.words, self.freed = [], 0

        def _write(self, pairs):
            self.words += pairs

        def free(self):
            self.freed += 1

    @staticmethod
    def frame(phase, timer, winner=0, window=0):
        block = bytearray(max(C.WINDOW_OFF, C.WINNER_OFF, C.PHASE_OFF + 4) + 4)
        struct.pack_into('<ii', block, C.PHASE_OFF, phase, timer)
        struct.pack_into('<i', block, C.WINDOW_OFF, window)
        block[C.WINNER_OFF] = winner & 0xff
        return {'g419d': bytes(block).hex()}

    def run_frames(self, rows):
        d = self.Driver()
        hook = C.Scenes(d)
        frames, wrote, ends = [], [], []
        for row in rows:
            frames.append(self.frame(*row))
            d.words = []
            ends.append(hook(frames[-1]))
            wrote.append(d.words)
        self.assertEqual(d.freed, len(rows))
        return frames, wrote, ends

    def test_the_wanted_frames_and_the_one_before_each(self):
        for row, want in (((C.ENTRANCES, 9, 0, 0), True), ((C.CONTINUE, 500, 0, 0), True), ((C.DRAW_PHASE, 3, -1, 0), True),
                          ((C.DRAW_PHASE, 3, 1, 0), False), ((C.FIGHT, 80, 0, 1), True), ((C.FIGHT, 80, 0, 0), False)):
            self.assertEqual(C.Scenes.wanted(*row), want, row)
        frames, _, _ = self.run_frames([(C.FIGHT, 5), (C.FIGHT, 6), (C.DRAW_PHASE, 0, -1), (C.FIGHT, 7), (C.FIGHT, 8)])
        self.assertEqual([bool(f) for f in frames], [False, True, True, False, True])          # the last one may be the next scene's

    def test_the_challenge_alone_keeps_the_last_fight_frame_and_the_whole_window_frames(self):
        def frame(timer, window, count, mode, ok=True):
            slots = bytearray(C.WATCH_COUNT + 4)
            struct.pack_into('<i', slots, C.WATCH_COUNT, count)
            return {**self.frame(C.FIGHT, timer, 0, window), 'ok': ok, 'slots': bytes(slots).hex(), 'dir': struct.pack('<i', mode).hex(),
                    'g41a6d': struct.pack('<3i', 0, 0, window).hex()}

        hook = C.Join(self.Driver())
        rows = [(70, 0, 9, 4), (71, 0, 9, 4), (71, 0, 9, 4, False), (71, 0, 0, C.WATCH_MODE), (72, 1, 0, C.WATCH_MODE),
                (72, 1, 1, C.WATCH_MODE, False), (72, 1, 1, C.WATCH_MODE), (73, 2, 2, C.WATCH_MODE), (90, C.JOIN_FRAMES, C.JOIN_FRAMES, C.WATCH_MODE)]
        frames = [frame(*row) for row in rows]
        self.assertEqual([hook(f) for f in frames], [False] * 8 + [True])
        self.assertEqual([bool(f) for f in frames], [False, True, False, False, False, False, True, True, True])

    def test_the_run_is_driven_from_the_draw_to_the_challenger(self):
        start, late = C.FIGHT_START, C.CONTINUE_FRAMES
        rows = [(C.FIGHT, start), (C.DRAW_PHASE, 0, -1), (C.DRAW_PHASE + 1, 0, -1), (C.FIGHT, start), (C.CONTINUE, 0, 1), (C.CONTINUE, late - late % 8, 1),
                (C.CONTINUE, late + 8 - late % 8, 1), (C.ENTRANCES, 0), (C.FIGHT, start - start % 8 + 8), (C.FIGHT, start + 9, 0, 1)]
        _, wrote, ends = self.run_frames(rows)
        shift = C.A10_SHIFT['B03']
        life = [f + shift + C.F_LIFE for f in C.FIGHTERS]
        value = lambda words, at: [struct.unpack('<f', struct.pack('<I', v))[0] for a, v in words if a == at]  # noqa: E731
        self.assertEqual([value(wrote[0], at) for at in life], [[C.FULL_LIFE]] * 2)            # round 1: full lives, the clock out
        self.assertIn((C.SECONDS + shift, 1), wrote[0])
        self.assertEqual([value(wrote[3], at) for at in life], [[1.0], [C.FULL_LIFE]])         # then P1 loses
        pads = [sorted({v for a, v in w if a not in life and a != C.SECONDS + shift}) for w in wrote]
        self.assertEqual(pads[4], [0])                                                         # CONTINUE? stands a while
        self.assertEqual(pads[6], [0, C.START])                                                # P1's Start
        self.assertEqual(pads[8], [0, C.START])                                                # the other side's
        self.assertEqual([v for a, v in wrote[6] if v == C.START], [C.START] * (len(wrote[6]) // 2))
        self.assertGreater(min(a for a, v in wrote[8] if v == C.START), max(a for a, v in wrote[6] if v == C.START))
        self.assertEqual(value(wrote[8], life[0]), [])                                         # no life written after the continue
        self.assertFalse(any(ends))

    def test_it_ends_after_the_window_or_at_the_game_over(self):
        _, _, ends = self.run_frames([(C.FIGHT, 70, 0, 1 + n) for n in range(C.WINDOW_FRAMES)])
        self.assertEqual(ends, [False] * (C.WINDOW_FRAMES - 1) + [True])
        self.assertEqual(self.run_frames([(C.GAME_OVER, 0, 1)])[2], [True])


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
