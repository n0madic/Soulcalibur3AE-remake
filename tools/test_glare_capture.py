#!/usr/bin/env python3
"""Tests for glare_capture.py on synthetic task pools, polls and a synthetic select grid; with SC3_B03_IMAGE the select grid of
the real image, with SC3_GLARE_CAPTURE a capture's structure (tasks, vertex blocks, consecutive pairs).

    python3 -I tools/test_glare_capture.py
    SC3_B03_IMAGE=work/ghidra/b03/sc3game_B03.bin SC3_GLARE_CAPTURE=work/captures/glare_select2.json python3 -I tools/test_glare_capture.py
"""
import base64
import json
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glare_capture as G  # noqa: E402
from pine_dump import WRITE32  # noqa: E402
from smoke_capture import FREE, T_FLAGS, T_VTABLE, TASK_SIZE, TASKS  # noqa: E402

PAD = 0x398490


def task(vtable: int, counter: int = 0, segs: int = 3, free: bool = False) -> bytearray:
    b = bytearray(TASK_SIZE)
    struct.pack_into('<H', b, T_FLAGS, FREE if free else 1)
    struct.pack_into('<I', b, T_VTABLE, vtable)
    struct.pack_into('<I', b, G.G_COUNTER, counter)
    struct.pack_into('<b', b, G.G_SEGS, segs)
    return b


def poll(time: float, counters: list[int], clean: bool = True, shadow: str = 'AAAA') -> dict:
    return dict(time=time, shadow=shadow, fighters=[{'id': 17}, None],
                tasks=[dict(addr=0x1000 + 0x190 * i, kind='strip', clean=clean, bytes=G.b64(bytes(task(G.VT_STRIP, c))))
                       for i, c in enumerate(counters)])


def ring_grid() -> tuple[bytes, list[int]]:
    """An image whose select grid is a ring of 30 cells (left c - 1, right c + 1, up and down c), cell codes 100 + c."""
    img = bytearray(max(G.NEIGHBOURS_AT + 4 * G.CELLS, G.GRID_AT + G.GRID_RECORD * G.CELLS) - G.IMAGE_BASE)
    codes = [100 + c for c in range(G.CELLS)]
    for c in range(G.CELLS):
        struct.pack_into('<H', img, G.GRID_AT - G.IMAGE_BASE + G.GRID_RECORD * c + 2, codes[c])
        o = G.NEIGHBOURS_AT - G.IMAGE_BASE + 4 * c
        img[o:o + 4] = bytes([(c - 1) % G.CELLS, c, (c + 1) % G.CELLS, c])
    return bytes(img), codes


class RecordPine:
    """Records the WRITE32 requests (opcode, u32 address, u32 value) as {address: value}."""

    def __init__(self):
        self.writes: list[dict[int, int]] = []

    def call(self, payload: bytes) -> bytes:
        w = {}
        for i in range(0, len(payload), 9):
            assert payload[i] == WRITE32
            a, v = struct.unpack_from('<II', payload, i + 1)
            w[a] = v
        self.writes.append(w)
        return b''


class Synthetic(unittest.TestCase):
    def test_glare_tasks(self):
        pool = bytearray(TASKS * TASK_SIZE)
        kinds = {0: G.VT_MAN, 1: G.VT_STRIP, 2: G.VT_SET, 3: 0x4b0000, 5: G.VT_FLASH}
        for i, vt in kinds.items():
            pool[i * TASK_SIZE:(i + 1) * TASK_SIZE] = task(vt)
        pool[4 * TASK_SIZE:5 * TASK_SIZE] = task(G.VT_FOLLOW, free=True)
        base = 0x500000
        self.assertEqual(G.glare_tasks(bytes(pool), base), {base: 'man', base + TASK_SIZE: 'strip', base + 2 * TASK_SIZE: 'set',
                                                            base + 5 * TASK_SIZE: 'flash'},
                         'the glare vtables, neither a free record nor another task')
        self.assertTrue(G.live(bytes(task(G.VT_SET_PART)), 'set_part'))
        self.assertFalse(G.live(bytes(task(G.VT_SET_PART, free=True)), 'set_part'))
        self.assertFalse(G.live(bytes(task(G.VT_STRIP)), 'follow'))

    def test_vertex_bytes(self):
        self.assertEqual(G.vertex_bytes(bytes(task(G.VT_STRIP, segs=3))), 5 * 2 * 3 * 0x40, 'five rings of 2 x segs records')
        self.assertEqual(G.vertex_bytes(bytes(task(G.VT_STRIP, segs=-1))), 0, 'a negative count reads nothing')

    def test_fighter_words(self):
        b = bytearray(G.F_WORDS)
        struct.pack_into('<H', b, 0, 0x11)
        struct.pack_into('<h', b, G.F_RES - G.F_ID, 0x54)
        struct.pack_into('<h', b, G.F_VARIANT - G.F_ID, 3)
        struct.pack_into('<H', b, G.F_WEAPON - G.F_ID, 7)
        struct.pack_into('<I', b, G.F_MODEL - G.F_ID, 1)
        struct.pack_into('<I', b, G.F_COUNTER - G.F_ID, 1234)
        self.assertEqual(G.fighter_words(bytes(b)), dict(id=0x11, res=0x54, variant=3, weapon=7, model=1, counter=1234))

    def test_grid_and_paths(self):
        img, codes = ring_grid()
        got_codes, near = G.select_grid(img)
        self.assertEqual(got_codes, codes)
        self.assertEqual(near[0], (29, 0, 1, 0))
        self.assertEqual(G.first_move(near, 0, 3), 2, 'right along the ring')
        self.assertEqual(G.first_move(near, 0, 27), 0, 'left, the shorter way round')
        self.assertEqual(G.first_move(near, 5, 5), -1, 'no move on the goal')
        self.assertEqual(G.first_move([(0, 0, 0, 0), (1, 1, 1, 1)], 0, 1), -1, 'an unreachable cell')

    def test_parse_goto(self):
        self.assertEqual(G.parse_goto('0x11:20,5:13.5,'), [(0x11, 20.0), (5, 13.5)])

    def test_walker(self):
        img, codes = ring_grid()
        _, near = G.select_grid(img)
        w = G.Walker([(103, 1.0)], codes, near)
        pine = RecordPine()
        w.step(pine, 0.0, 100)
        self.assertEqual(pine.writes, [], 'the first step only chooses the direction')
        w.step(pine, 0.01, 100)
        self.assertEqual(pine.writes, [{PAD: 0x0400, PAD + 4: 0x0400, PAD + 0xc: 0x0400}], 'right held, pressed and repeated')
        w.step(pine, 0.1, 100)
        self.assertEqual(len(pine.writes), 1, 'no tap before the cursor settles')
        w.step(pine, 0.5, 103)
        w.step(pine, 1.2, 103)
        self.assertEqual(w.goto, [(103, 1.0)], 'stays on the goal for its seconds')
        w.step(pine, 1.6, 103)
        self.assertEqual(w.goto, [], 'then the next goal')
        w.step(pine, 1.7, 100)
        self.assertEqual(len(pine.writes), 1, 'no goal left: no taps')

    def test_walker_skips_ids_without_a_cell(self):
        # regression: a --goto id with no grid cell (Abyss, Night Terror, Inferno) raised ValueError at the first move
        img, codes = ring_grid()
        _, near = G.select_grid(img)
        with self.assertLogs('glare_capture', level='WARNING'):
            w = G.Walker([(0x7777, 1.0), (103, 1.0)], codes, near)
        self.assertEqual(w.goto, [(103, 1.0)], 'the id without a cell is dropped')
        pine = RecordPine()
        w.step(pine, 0.0, 100)
        w.step(pine, 0.01, 100)
        self.assertEqual(len(pine.writes), 1, 'and the walk goes on to the next goal')

    def test_compact_and_summary(self):
        frames = [poll(0.0, [5, 9]), poll(0.001, [5, 9]), poll(0.016, [6, 9]), poll(0.033, [8, 10]), poll(0.05, [9, 11]),
                  poll(0.066, [10, 12], clean=False), poll(0.083, [11, 13]), poll(0.1, [12, 14])]
        cap = dict(torn=1, frames=frames)
        small = G.compact(cap)
        self.assertEqual([f['time'] for f in small['frames']], [0.0, 0.016, 0.033, 0.05, 0.066, 0.083, 0.1],
                         'a poll equal to the last kept one but its time is dropped')
        s = G.summary(small)
        self.assertEqual(s['polls'], 7)
        self.assertEqual(s['tasks'], {'strip': 14})
        self.assertEqual(s['consecutive'], 3, 'steps {1, 0} and {1, 1} count, a step of 2 and the pairs around a torn read do not')


@unittest.skipUnless(os.environ.get('SC3_B03_IMAGE'), 'SC3_B03_IMAGE not set')
class RealGrid(unittest.TestCase):
    def test_grid(self):
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            img = f.read()
        codes, near = G.select_grid(img)
        self.assertEqual(len(codes), G.CELLS)
        self.assertIn(0x11, codes, "Nightmare's cell")
        self.assertIn(5, codes, "Voldo's cell")
        self.assertTrue(all(n < G.CELLS for cell in near for n in cell), 'neighbours are cells')
        dead = [c for c in range(G.CELLS) if near[c] == (0, 0, 0, 0)]
        self.assertEqual(dead, [4, 5], 'the two empty cells (code 0xf8) have no neighbours')
        self.assertTrue(all(G.first_move(near, 0, g) >= 0 for g in range(1, G.CELLS) if g not in dead),
                        'every other cell reachable from the first')


@unittest.skipUnless(os.environ.get('SC3_GLARE_CAPTURE'), 'SC3_GLARE_CAPTURE not set')
class RealCapture(unittest.TestCase):
    def test_capture(self):
        with open(os.environ['SC3_GLARE_CAPTURE']) as f:
            cap = json.load(f)
        kinds = set(G.KIND.values())
        for fr in cap['frames'][:2000]:
            for t in fr['tasks']:
                self.assertIn(t['kind'], kinds)
                if t['kind'] in G.STRIPS and 'verts' in t:
                    self.assertEqual(len(base64.b64decode(t['verts'])), G.vertex_bytes(base64.b64decode(t['bytes'])),
                                     'a part read with its whole vertex blocks')
        self.assertGreater(G.summary(cap)['consecutive'], 0, 'pairs of polls one frame apart')


if __name__ == '__main__':
    unittest.main()
