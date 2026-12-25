#!/usr/bin/env python3
"""Tests for petal_capture.py on a synthetic EE memory (the captures' check is remake/tests/test_petals.gd).

    python3 -I tools/test_petal_capture.py
"""
import base64
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import petal_capture as P  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

POOL, F0, F1, EVALUATOR, CONTEXT, VIEW, STAGE, WIND, EMITTER = (0x800000 + 0x40000 * i for i in range(9))
HEADS = (POOL + P.L.POOL_ALIGN) & ~0xf
COUNT, FRAME = 8, 77


def word(p, at, *v):
    p.put(at, struct.pack('<%dI' % len(v), *v))


def bout(state=0, count=COUNT, idle=COUNT):
    """A bout on 0358 with its Kuroko, one petal and a freed one, one wind emitter; the frame state's s8, the VSync count and the idle
    wait's copy of it."""
    p = FakePine()
    word(p, P.L.MANAGER_PTR, POOL)
    word(p, P.FIGHTERS, F0, F1)
    word(p, P.EVALUATOR, EVALUATOR)
    word(p, P.CONTEXT, CONTEXT)
    word(p, CONTEXT + P.C_VIEW, VIEW)
    word(p, P.STAGE_MODEL, STAGE)
    p.put(STAGE + P.M_SHOWN, b'\1')
    word(p, F0 + P.F_COUNTER, FRAME)
    word(p, P.PHASE, 2)
    for i in range(P.L.TASKS):
        p.put(HEADS + P.L.TASK_SIZE * i + P.T_FLAGS, struct.pack('<H', P.L.FREE))
    for i, flags, vtable in ((3, 0, 0x4b1bc0), (5, 0, 0x4b1b90), (6, P.L.FREE, 0x4b1b90)):
        p.put(HEADS + P.L.TASK_SIZE * i + P.T_FLAGS, struct.pack('<H', flags))
        word(p, HEADS + P.L.TASK_SIZE * i + P.T_VTABLE, vtable)
    word(p, P.WIND['root'], WIND)
    word(p, WIND + P.W.R_LIST, EMITTER)
    word(p, EMITTER + P.W.E_VTABLE, 0x4b2b28)
    for a, v in zip(P.TICK_WORDS, (struct.pack('<bbh', 0, state, 0), struct.pack('<I', count), struct.pack('<I', idle))):
        p.put(a + P.SHIFT, v)
    return p


class Sample(unittest.TestCase):
    def test_a_frame(self):
        p = bout()
        at = P.pointers(p)
        known = []
        s = P.sample(p, at, known, struct.pack('<I', COUNT))
        self.assertEqual([(a, n) for a, n, _ in s['tasks']],
                         [(HEADS + P.L.TASK_SIZE * 3, 'kuroko'), (HEADS + P.L.TASK_SIZE * 5, 'petal')])
        self.assertEqual((s['counter'], s['phase'], s['shown']), (FRAME, 2, [1, 0, 0]))
        self.assertEqual(known, [EMITTER])
        self.assertEqual(struct.unpack_from('<I', base64.b64decode(s['emitters']))[0], EMITTER)

    def test_a_frame_the_next_tick_has_begun_in(self):
        """Regression: the frame state below 0 passed for the end while the next tick had moved the wind root (petals_0508.json)."""
        ran = struct.pack('<I', COUNT)
        for state, count, idle in ((-2, COUNT + 1, COUNT), (0, COUNT, COUNT - 1)):
            p = bout(state, count, idle)
            self.assertIsNone(P.sample(p, P.pointers(p), [], ran))
        p = bout(-2, COUNT, COUNT - 1)                  # a tick with no idle wait, over
        self.assertIsNotNone(P.sample(p, P.pointers(p), [], ran))


if __name__ == '__main__':
    unittest.main()
