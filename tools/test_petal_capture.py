#!/usr/bin/env python3
"""Tests for petal_capture.py on a synthetic EE memory (the captures' check is remake/tests/test_petals.gd).

    python3 -I tools/test_petal_capture.py
    SC3_PETAL_STATES=work/captures/states_petals/p0358b.json python3 -I tools/test_petal_capture.py
        (comma-separated: the petals of a save state's picture against the port's, `petal_capture.py state` + `state_capture.py extract`
        + remake/tests/render_state.gd; a stage without a glow)
"""
import base64
import json
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

import petal_capture as P  # noqa: E402
import state_capture as S  # noqa: E402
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

    def test_the_petals_on_the_picture(self):
        """`seen`: in front of the eye, inside the picture's cone and more than half opaque, the nearest first."""
        view = struct.pack('<16f', 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 2, 1)       # row vectors, the eye 2 m behind the origin
        side = 10 * P.HALF_TAN * P.ASPECT

        def petal(x, y, z, alpha):
            b = bytearray(0x100)
            struct.pack_into('<3f', b, P.P_PLACE, x, y, z)
            struct.pack_into('<f', b, P.P_ALPHA, alpha)
            return [0, 'petal', base64.b64encode(b).decode()]
        frame = {'view': base64.b64encode(view).decode(), 'tasks': [
            petal(0, 0, 8, 1), petal(side - 0.01, 0, 8, 1), petal(side + 0.01, 0, 8, 1), petal(0, -1, 3, 1), petal(0, 0, -5, 1),
            petal(0, 0, 4, 0.4), [0, 'kuroko', '']]}
        self.assertEqual([round(z, 3) for z in P.seen(frame)], [5.0, 10.0, 10.0])


PETAL_PRIM = 84                 # a petal's packet: one flat, textured triangle that blends (render_state.gd PETAL_PRIM)
PETAL_NEAR = 2.0                # metres: a prim-84 packet nearer than this is another effect's
WHOLE_AREA = 3.0                # pixels: a triangle at least this large covers a pixel's centre wherever it lies
PETAL_ROUND = 4                 # the picture's pixels looked at around a petal's centre, each way


@unittest.skipUnless(os.environ.get('SC3_PETAL_STATES'), 'SC3_PETAL_STATES not set')
class Picture(unittest.TestCase):
    """The petals of a state's picture: the light each adds around its place, against the port's petals drawn from the same packets on
    its own stage (`<state>_petals_<age>.png` less `<state>_scene_<age>.png` of render_state.gd)."""

    def test_states(self):
        for path in os.environ['SC3_PETAL_STATES'].split(','):
            with self.subTest(path):
                self.compare(os.path.splitext(path)[0])

    def compare(self, base):
        with open(base + '.json') as f:
            packets = json.load(f)['draws']['picture']
        game = np.asarray(Image.open(base + '.png').convert('RGB'), np.float32)
        size = (game.shape[1], game.shape[0])
        drawn, scene = (S.place(Image.open(f'{base}_{kind}_{S.DRAWN_AGE}.png').convert('RGBA'), size, *S.FIT_START)[0]
                        for kind in ('petals', 'scene'))
        whole = 0
        for p in packets:
            if p['prim'] != PETAL_PRIM:
                continue
            v = [struct.unpack_from('<4f4I4I', base64.b64decode(p['verts']), 48 * k) for k in range(3)]
            if 1.0 / v[0][2] < PETAL_NEAR:
                continue
            at = np.array([(q[8] / 16.0 - 1728.0, q[9] / 16.0 - 1824.0) for q in v])
            x, y = at.mean(axis=0)
            if not (PETAL_ROUND < x < 640 - PETAL_ROUND and PETAL_ROUND < y < 448 - PETAL_ROUND):
                continue
            (a, b), (c, d) = at[1] - at[0], at[2] - at[0]
            cx, cy = int(x), int(S.FIT_START[1][1] + (y - 224.0) * S.FIT_START[0][1])
            box = np.s_[max(cy - PETAL_ROUND, 0):cy + PETAL_ROUND + 1, max(cx - PETAL_ROUND, 0):cx + PETAL_ROUND + 1]
            port = (drawn - scene)[box].sum()
            shown = (game - scene)[box]
            shown = (shown - np.median(shown, axis=(0, 1))).sum()                     # less the pictures' shift around the petal
            print(f'{os.path.basename(base)}: petal at {x:.1f}, {y:.1f}, {abs(a * d - b * c) / 2:.1f} px: '
                  f'the game adds {shown:.0f}, the port {port:.0f}')
            if abs(a * d - b * c) / 2 >= WHOLE_AREA:
                whole += 1
                self.assertGreater(port, 0.8 * shown)
                self.assertLess(port, 1.25 * shown)
            else:
                self.assertLess(abs(port - shown), 300)
        self.assertGreater(whole, 0, 'no petal of the picture is large enough')


if __name__ == '__main__':
    unittest.main()
