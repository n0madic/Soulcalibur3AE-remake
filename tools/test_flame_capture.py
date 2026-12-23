#!/usr/bin/env python3
"""Tests for flame_capture.py on synthetic memory; with SC3_FLAME_CAPTURE a capture's structure (tasks, arrays, the pool's buffers).  The
flames against the port: remake/tests/test_inferno_flames.gd.

    python3 -I tools/test_flame_capture.py
    SC3_FLAME_CAPTURE=work/captures/flame_attract1.json python3 -I tools/test_flame_capture.py

With SC3_FLAME_STATES=<paths of work/captures/states_inferno/strong_*.json, comma-separated> the port's pictures of save states with
Inferno (`tools/state_capture.py extract --a4-dir --a5-dir`, then remake/tests/render_state.gd) against the game's in his flames (SC3_A4_DIR=work/dvd/ex/a4 for the floor dust's textures).
"""
from __future__ import annotations

import base64
import json
import os
import struct
import sys
import unittest

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import draw_records as D  # noqa: E402
import flame_capture as F  # noqa: E402
import state_capture as S  # noqa: E402

CAPTURE = os.environ.get('SC3_FLAME_CAPTURE')
STATES = os.environ.get('SC3_FLAME_STATES')
BANDS = ((4, 32), (32, 96), (96, 256))   # levels the flames add to a pixel
TEXT_ROWS = 75                           # the attract's banner
MOST_OFF, FEW = 3.0, 200                 # levels of the medians; pixels of a band too few to compare
NEAR, SHARE = 16, 0.9                    # the share of a band's pixels within so many levels
A4_DIR = os.environ.get('SC3_A4_DIR')    # the stage file's effect textures (the floor dust)


class Synthetic(unittest.TestCase):
    def test_scan_finds_the_tasks_by_their_vtables(self):
        base, blk = 0x700000, bytearray(0x800)
        struct.pack_into('<I', blk, 0x100 + F.TASK_VTABLE, F.VTABLES['pool'])
        struct.pack_into('<I', blk, 0x400 + F.TASK_VTABLE, F.VTABLES['flame'])
        struct.pack_into('<I', blk, 0x602, F.VTABLES['flame'])                     # not on a word: no vtable
        self.assertEqual(F.scan(bytes(blk), base), {base + 0x100: 'pool', base + 0x400: 'flame'})

    def test_complete_asks_for_every_task_that_stays(self):
        tasks: dict[int, str] = {}
        for name, n in F.COUNTS.items():
            self.assertFalse(F.complete(tasks))
            tasks.update({len(tasks) + i: name for i in range(n)})
        self.assertTrue(F.complete(tasks))
        # regression: the lights' parent task ends in its first update; waiting for it too found nothing in 240 s
        self.assertEqual(set(F.COUNTS), set(F.VTABLES))
        self.assertNotIn(0x4bbe18, F.VTABLES.values())

    def test_of_memory(self):
        ee = bytearray(F.HEAP[1])
        at, pool = F.HEAP[0], 0x20000
        tasks: dict[str, list[int]] = {}
        for name, n in F.COUNTS.items():
            for _ in range(n):
                struct.pack_into('<I', ee, at + F.TASK_VTABLE, F.VTABLES[name])
                tasks.setdefault(name, []).append(at)
                at += F.TASK_SIZE
        struct.pack_into('<I', ee, tasks['pool'][0] + F.POOL_SPRITES, pool)
        struct.pack_into('<3f', ee, tasks['flame'][1] + F.FLAME_SPRITE, 1.0, 2.0, 3.0)
        struct.pack_into('<H', ee, tasks['flame'][1] + F.FLAME_SPRITE + F.S_CELL, 45)
        struct.pack_into('<3f', ee, tasks['glow'][0] + F.GLOW_AT, 4.0, 5.0, 6.0)
        struct.pack_into('<f', ee, tasks['glow'][0] + F.GLOW_SIZE, 0.5)
        k = pool + 7 * F.SPRITE_SIZE
        struct.pack_into('<ff', ee, k + F.S_ALPHA, 0.75, 0.125)
        ee[k + F.S_SHOWN] = ee[k + F.S_MIRROR] = 1
        got = F.of_memory(bytes(ee))
        assert got is not None
        self.assertEqual((len(got['flames']), got['flames'][1]), (23, [1.0, 2.0, 3.0, 0.0, 0.0, 45, 0]))
        self.assertEqual(got['sparks'], [[0.0, 0.0, 0.0, 0.125, 0.75, 0, 1]])
        self.assertEqual((len(got['glows']), got['glows'][0]), (23, [4.0, 5.0, 6.0, 0.5]))
        struct.pack_into('<H', ee, tasks['flame'][0] + F.T_FLAGS, 0xf03)          # he is not drawn
        self.assertIsNone(F.of_memory(bytes(ee)))
        self.assertIsNone(F.of_memory(bytes(F.HEAP[1])))

    def test_of_packets_puts_the_sprites_back(self):
        """Regression: the sprites are 1.1 x as wide as the focal alone gives (the context's x aspect), and the state's tasks are a cell on."""
        proj = np.array([[-679.448, 0, 0, 0], [0, -634.151, 0, 0], [2048, 2048, -132.601, 1], [0, 0, 1336010.25, 0]])
        view = np.eye(4)
        view[3, :3] = 0.5, -0.25, 6.0
        vp, across = view @ proj, 617.68 * 1.1

        def packet(at, half, rgba, cell, mirror, **more):
            c = np.append(at, 1.0) @ vp
            x, y, w = c[0] / c[3], c[1] / c[3], c[3]
            h = half * across / w
            us = [(cell % 8 + k) / 8 for k in ((1, 0) if mirror else (0, 1))]
            vs = [(i & 1, i >> 1) for i in range(4)]
            verts = b''.join(struct.pack('<4f4I4I', us[a], (cell // 8 + b) / 8, 1.0, 0.0, *rgba, int((x + (2 * a - 1) * h) * 16),
                                         int((y + (2 * b - 1) * h) * 16), int(c[2] / c[3]) << 4, 0) for a, b in vs)
            return dict(dict(prim=0x56, alpha=0x48, texture=None, sprite=True, verts=F.b64(verts)), **more)
        flame, spark = np.array([1.0, 1.5, -2.0]), np.array([-0.5, 0.25, 1.0])
        got = F.of_packets([packet(flame, 0.25, (*F.FLAME_RGB, 217), 42, True), packet(spark, 0.1, (*F.SPARK_RGB, 96), 9, False),
                            packet(flame, 0.25, (*F.FLAME_RGB, 217), 1, False, texture=['fx', 4, 0]),
                            packet(flame, 0.25, (128, 128, 128, 128), 1, False),
                            packet(flame, 0.25, (*F.FLAME_RGB, 217), 1, False, alpha=0x44)], vp, proj, across)
        self.assertEqual({k: len(v) for k, v in got.items()}, dict(flames=1, sparks=1))
        for have, at, half, alpha, cell, mirror in ((got['flames'][0], flame, 0.25, 217, 42, 1), (got['sparks'][0], spark, 0.1, 96, 9, 0)):
            np.testing.assert_allclose(have[:3], at, atol=2e-3)
            self.assertAlmostEqual(have[3], half, delta=1e-3)
            self.assertAlmostEqual(have[4], alpha / 128, delta=1 / 128)
            self.assertEqual(have[5:], [cell, mirror])

    def test_summary(self):
        frames = [dict(vsync=v, drawn=d, hits=h) for v, d, h in ((5, 0, 0), (6, 1, 2), (8, 1, 0))]
        text = F.summary(dict(tasks={'a': 'flame', 'b': 'pool'}, torn=3, frames=frames))
        self.assertIn('3 frames (3 torn, 1 gaps), 2 drawn, hits up to 2', text)
        self.assertIn('flame 1, pool 1', text)
        self.assertIn('0 frames', F.summary(dict(tasks={}, torn=0, frames=[])))


@unittest.skipUnless(CAPTURE, 'SC3_FLAME_CAPTURE not set')
class Capture(unittest.TestCase):
    def test_structure(self):
        with open(str(CAPTURE)) as f:
            cap = json.load(f)
        names = list(cap['tasks'].values())
        self.assertEqual({k: names.count(k) for k in F.COUNTS}, F.COUNTS)
        # flame_attract1.json goes on past the model's end, whose tasks have no buffers any more
        live = [fr for fr in cap['frames'] if fr['sprites']]
        self.assertEqual(live, cap['frames'][:len(live)])
        self.assertGreater(len(live), 1)
        for fr in live:
            self.assertEqual(fr['id'], F.INFERNO)
            self.assertEqual([len(base64.b64decode(a)) for a in fr['arrays']], [0x40 * F.SLOTS] * 3)
            self.assertEqual(len(base64.b64decode(fr['sprites'])), F.PARTICLES * F.SPRITE_SIZE)
            self.assertEqual(len(base64.b64decode(fr['speeds'])), F.PARTICLES * F.SPEED_SIZE)
            for t, n in cap['tasks'].items():
                self.assertEqual(F.u32(base64.b64decode(fr['tasks'][t]), F.TASK_VTABLE), F.VTABLES[n])


@unittest.skipUnless(STATES, 'SC3_FLAME_STATES not set')
class States(unittest.TestCase):
    def test_the_flames_pictures_equal_the_games(self):
        """The pixels the flames light, where no other effect of the frame (weapon trails, hits), overlay or text lies.  Regression:
        drawn from the state's tasks, a step past the picture, the flames had other cells, which the medians of the colours hid."""
        compared = 0
        for path in str(STATES).split(','):
            base = os.path.splitext(path)[0]
            with open(path) as f:
                data = json.load(f)
            draws = data['draws']
            packs = D.load_packs()
            if A4_DIR:
                packs['stage'] = D.load_stage_pack(A4_DIR, draws.get('stage_file'))
            others = dict(draws, picture=[p for p in draws['picture'] if p['texture'] is not None])      # but the flames' own
            change = S.effects(dict(data, draws=others), packs, '%s_depth_%d.png' % (base, S.DRAWN_AGE))[1]
            game = np.asarray(Image.open(base + '.png').convert('RGB'), np.float32)
            size = (game.shape[1], game.shape[0])
            with_flames, scene = (S.place(Image.open('%s_%s_%d.png' % (base, k, S.DRAWN_AGE)).convert('RGBA'), size, *S.FIT_START)[0]
                                  for k in ('flames', 'scene'))
            added = (with_flames - scene).max(2)
            seen = ~(S.panel_mask(data['panel'], size, *S.FIT_START) | S.fx_mask(change, size, *S.FIT_START) | S.overlays(game, [], None))
            seen[:TEXT_ROWS] = False
            for lo, hi in BANDS:
                m = seen & (added > lo) & (added <= hi)
                if m.sum() < FEW:
                    continue
                compared += 1
                off = np.median((with_flames - game)[m], 0)
                same, bare = (float((np.abs(p - game).max(2)[m] <= NEAR).mean()) for p in (with_flames, scene))
                print('%s, %d .. %d levels of flame: %d pixels, %.3f within %d levels of the game (without the flames %.3f), median %s' % (
                    os.path.basename(base), lo, hi, m.sum(), same, NEAR, bare, off))
                self.assertGreaterEqual(same, SHARE, (base, lo))
                self.assertLessEqual(np.abs(off).max(), MOST_OFF, (base, lo))
        self.assertGreater(compared, 0)


if __name__ == '__main__':
    unittest.main()
