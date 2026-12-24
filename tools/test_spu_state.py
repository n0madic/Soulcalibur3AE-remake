#!/usr/bin/env python3
"""Unit tests for tools/spu_state.py (synthetic data, no emulator), and with SC3_SPU_STATES the sound chip of saved game states
against the port's rules (docs/05-rendering-audio-ui.md 5.1 "The voices").

    python3 -I tools/test_spu_state.py
    SC3_SPU_STATES=<abs paths of .p2s files, comma-separated> python3 -I tools/test_spu_state.py
"""
import os
import struct
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import spu_state as S  # noqa: E402

EE_SIZE = 0x560000
NETWORK_TOL = 4.0                        # words of 32768: every stored value is cut to 16 bits (3.3 at most in 145 states)


def reverberate(frames: int, seed: int = 1) -> tuple[np.ndarray, int]:
    """The work area after `frames` frames of noise through the network, and the place of the newest one, computed frame by
    frame on one ring as the chip does."""
    rng = np.random.default_rng(seed)
    n = S.SIZE
    m = np.zeros(n)
    at = 0
    for _ in range(frames):
        at = (at + 1) % n

        def r(where: int) -> float:
            return m[(at + where) % n]
        new = {}
        for side in (0, 1):
            x = rng.uniform(-4000, 4000)
            for to, source in ((S.SAME, S.SAME_FROM), (S.DIFF, S.DIFF_FROM)):
                new[to[side]] = (x + r(source[side]) * S.V_WALL) * S.V_IIR + (1 - S.V_IIR) * r(to[side] - 1)
        for k, v in new.items():
            m[(at + k) % n] = round(v)
        for side in (0, 1):
            comb = sum(v * r(c) for v, c in zip(S.V_COMBS, S.COMBS[side]))
            one, two = S.APF_AT[side]
            old1, old2 = r(one - S.APF[0]), r(two - S.APF[1])
            m[(at + one) % n] = round(comb - S.V_APF[0] * old1)
            m[(at + two) % n] = round(r(one) * S.V_APF[0] + old1 - S.V_APF[1] * old2)
    return m, at


def put_voice(ee: bytearray, v: int, group: int, pan: int, direct: int, words: tuple[int, int], volume: float = 1.0) -> None:
    a = S.VOICES + v * S.VOICE_SIZE
    ee[a + 1], ee[a + 3], ee[a + 5], ee[a + 0xa] = 1, group, 0, direct
    struct.pack_into('<f', ee, a + 0xc, 1.0)
    struct.pack_into('<f', ee, a + 0x18, volume)
    struct.pack_into('<f', ee, a + 0x58, 1.0)
    struct.pack_into('<h', ee, a + 0x24, -1)
    struct.pack_into('<h', ee, a + 0x2c, pan)
    struct.pack_into('<2h', ee, a + 0x40, *words)
    live = struct.unpack_from('<Q', ee, S.LIVE)[0]
    struct.pack_into('<Q', ee, S.LIVE, live | 1 << v)


def memory() -> bytearray:
    """An EE memory with the root bus 0 at 1, the bus 1 at 0.5 and the surround output."""
    ee = bytearray(EE_SIZE)
    desc = 0x1000
    struct.pack_into('<h', ee, desc + 4, -1)
    for b, level in ((0, 1.0), (1, 0.5)):
        struct.pack_into('<If', ee, S.BUSES + b * S.BUS_SIZE, desc, level)
    struct.pack_into('<h', ee, S.OUTPUT_MODE, S.SURROUND)
    return ee


class Network(unittest.TestCase):
    def test_finds_the_newest_frame(self):
        m, at = reverberate(24000)
        place, off = S.network(m)
        self.assertIn(place, (at - 1, at))            # one frame older fits as well: some lines keep a frame more
        self.assertLess(off, NETWORK_TOL)

    def test_other_lines_do_not_fit(self):
        m, _ = reverberate(24000)
        self.assertGreater(S.network(np.roll(m[::-1], 5))[1], 100)


class Volumes(unittest.TestCase):
    def test_effect_volume_reads_the_table_from_its_end(self):
        ee = memory()
        ee[S.CURVE:S.CURVE + 256] = bytes(255 - i for i in range(256))
        spu = bytearray(S.EFFECT_VOLUME + 4)
        struct.pack_into('<i', spu, S.EFFECT_VOLUME, 1234)
        got, want = S.effect_volume(bytes(spu), bytes(ee))
        self.assertEqual(got, 1234)
        self.assertEqual(want, int(S.sine(64) * 0x7fff * (127 / 255) / S.PAN_TOP))

    def test_pans(self):
        self.assertEqual([S.wrap(p) for p in (0, 127, 128, 191, -127, -128, -191)], [0, 127, -126, -63, -127, 126, 63])
        self.assertEqual([S.surround(S.wrap(p)) for p in (-158, -31, 11, -18, 109, 64, 42, 85, 0)],
                         [-119, -48, -22, -42, -110, 64, 0, 127, -30])

    def test_verdicts(self):
        ee = memory()
        side = S.sine(127 - 22), S.sine(22)
        put_voice(ee, 0, 1, 11, 0, (-side[0], side[1]))                        # through the surround's bends
        put_voice(ee, 1, 1, 11, 1, (S.sine(116), S.sine(11)))                  # its pan as it is
        put_voice(ee, 2, 1, 11, 1, (int(S.sine(116) * 0.99), int(S.sine(11) * 0.99)))
        put_voice(ee, 3, 1, 11, 1, (S.sine(11), S.sine(116)))
        self.assertEqual([S.verdict(v) for v in S.voices(bytes(ee))], ['equal', 'equal', 'moved', 'off'])


@unittest.skipUnless(os.environ.get('SC3_SPU_STATES'), 'SC3_SPU_STATES not set')
class States(unittest.TestCase):
    def test_states(self):
        for p in os.environ['SC3_SPU_STATES'].split(','):
            with self.subTest(os.path.basename(p)):
                spu, ee = S.read(p)
                self.assertLess(S.network(S.area(spu))[1], NETWORK_TOL)
                got, want = S.effect_volume(spu, ee)
                self.assertEqual(got, want)
                self.assertNotIn('off', [S.verdict(v) for v in S.voices(ee)])


if __name__ == '__main__':
    unittest.main()
