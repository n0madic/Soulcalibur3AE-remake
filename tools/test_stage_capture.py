#!/usr/bin/env python3
"""Unit tests for tools/stage_capture.py (synthetic blob of test_a4_parse; the comparison with the port lives in
remake/tests/test_stage_anim.gd).

    python3 -I tools/test_stage_capture.py
"""
import os
import struct
import sys
import unittest
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import stage_capture as C  # noqa: E402
import test_a4_parse  # noqa: E402
import a4_parse as A  # noqa: E402


class LayoutTests(unittest.TestCase):
    def test_layout_of_the_synthetic_blob(self):
        t = test_a4_parse.NodeStreamTests()
        m, h = t.blob()
        lay = C.layout(m, h)
        self.assertEqual(lay['anim'], t.ANIM)
        self.assertEqual(lay['records'], 0x10 + 0x50 + 1)
        self.assertEqual(lay['occ'], t.OCC)
        self.assertEqual(lay['n_occ'], 1)
        self.assertEqual(lay['arrays'], {str(t.PP): (t.ARRAY - 0x40, t.ARRAY + 0x100)})  # identity, C, B + the second buffer
        # only drawn nodes with a world matrix and a weight word are read
        self.assertEqual(lay['nodes'], [dict(index=0, name='node_0000', world=t.W[0], weight=t.WEIGHT)])


class MoverBatchTests(unittest.TestCase):
    def test_movers_are_read_twice(self):
        m, h = test_a4_parse.MoverTests.blob()
        offs = struct.unpack_from('<I', m, A.NODE_TABLE)
        self.assertEqual(C.layout_movers(m, h, offs), [dict(index=0, record=0x100, target=0x400, paths=[0x180, 0x1c0])])
        lay = dict(movers=[dict(index=0, record=0x100, target=0x400)], nodes=[], footer=0x800, anim=None, occ=None)
        B = C.BUILDS['B03']
        head = bytearray(C.CTX_HEAD)
        keys = {k: (a, n) for k, a, n in C.sample_batch(B, 0x4000, head, 0x100000, lay).ranges}
        self.assertEqual(keys['movers'], (B['movers'], C.MOVER_ENTRY))
        self.assertEqual(keys['mt0' + C.TWICE], (0x100000 + 0x400, C.MOVER_TARGET))
        self.assertIn('movers_n', keys)


class ForceStageTests(unittest.TestCase):
    def test_overwrites_the_stage_of_the_next_bout(self):
        seq = iter([9, C.ATTRACT_INTRO, C.ATTRACT_INTRO, 25])        # a bout, the intro scene, then the next bout's pick
        writes = []

        class FakePine:
            def write32(self, addr, value):
                writes.append((addr, value))
        read, C.read = C.read, lambda pine, addr, size: struct.pack('<i', next(seq))
        try:
            self.assertEqual(C.force_stage(FakePine(), 'B03', 1, 1.0, poll=0), 25)
        finally:
            C.read = read
        b = C.BUILDS['B03']
        self.assertEqual(writes, [(b['layout_var'], 0), (b['stage_key'], 1), (b['stage_var'], 1)])

    def test_layout_of_the_same_stage(self):
        """0021 = stage 1 layout 1: the layout and the key stage | layout << 8 are written even when the pick is that stage."""
        seq = iter([C.ATTRACT_INTRO, 1])
        writes = []

        class FakePine:
            def write32(self, addr, value):
                writes.append((addr, value))
        read, C.read = C.read, lambda pine, addr, size: struct.pack('<i', next(seq))
        try:
            self.assertEqual(C.force_stage(FakePine(), 'B03', 1, 1.0, layout=1, poll=0), 1)
        finally:
            C.read = read
        b = C.BUILDS['B03']
        self.assertEqual(writes, [(0x419690, 1), (0x419688, 0x101), (0x41968c, 1)])
        self.assertEqual(b['layout_var'] - b['stage_var'], C.BUILDS['A10']['layout_var'] - C.BUILDS['A10']['stage_var'])


class DiscoverTests(unittest.TestCase):
    BASE, CTX_PTR = 0x100000, 0x2000

    def setUp(self):
        m = bytearray(0x200)
        m[0], m[2:4] = 9, b'\x1c\x0b'                       # model blob magic
        m[0x100:0x120] = bytes(range(0x20))                  # footer (stamp + tag)
        h: dict[str, Any] = dict(words=[0] * 20, footer=0x100)
        h['words'][A.XF_STREAM] = 0x40
        stage = bytearray(m)
        struct.pack_into('<I', stage, 4 * A.XF_STREAM, self.BASE + 0x40)     # relocated transform-stream pointer
        ctx = bytearray(C.CTX_HEAD)
        struct.pack_into('<II', ctx, C.C_ENTRIES, 0x3000, 1)
        self.mem = {self.CTX_PTR: struct.pack('<I', 0x4000 - C.CTX_OFF), 0x4000: bytes(ctx),
                    0x3000: struct.pack('<I4B', self.BASE, C.MODEL_ENTRY, 0, 0, 0), self.BASE: bytes(stage)}
        self.files = {5: (bytes(m), h)}
        self.read, C.read = C.read, self.fake_read

    def tearDown(self):
        C.read = self.read

    def fake_read(self, pine, addr, size):
        for lo, b in self.mem.items():
            if lo <= addr and addr + size <= lo + len(b):
                return b[addr - lo:addr - lo + size]
        return bytes(size)

    def test_discover_waits_for_a_wanted_stage(self):
        B = dict(C.BUILDS['B03'], ctx_ptr=self.CTX_PTR)
        self.assertEqual(C.discover(None, B, self.files, 1.0, poll=0.01), (0x4000, self.BASE, 5))
        self.assertEqual(C.discover(None, B, self.files, 1.0, poll=0.01, slots={5}), (0x4000, self.BASE, 5))
        with self.assertRaises(TimeoutError):                 # stage 5 is loaded, stage 7 is wanted
            C.discover(None, B, self.files, 0.05, poll=0.01, slots={7})


class DecodeTests(unittest.TestCase):
    def test_decode_frame(self):
        base = 0x1000000
        ctx = bytearray(C.CTX_HEAD)
        struct.pack_into('<f3f', ctx, 0x2c, 1 / 60, 1.0, 2.0, 3.0)
        struct.pack_into('<3f', ctx, 0x40, 0.0, 0.0, 1.0)
        entries = struct.pack('<I4B', 0x2000, 2, 0, 0, 0) + struct.pack('<I4B', base, 0, 0, 0, 8)
        cap = dict(layout=dict(nodes=[dict(index=3, world=0x100, weight=0x200)]))
        fr = dict(counter=7, base=base, blocks=dict(ctx=bytes(ctx), entries=entries, target0=struct.pack('<4f', 1, 1, 0, 1),
                                         k3=struct.pack('<f', 0.25)))
        d = C.decode(cap, fr)
        self.assertAlmostEqual(d['dt'], 1 / 60, places=6)
        self.assertEqual((d['cam_pos'], d['cam_dir'], d['flags']), ((1.0, 2.0, 3.0), (0.0, 0.0, 1.0), 8))
        self.assertEqual(d['targets'], [(1.0, 1.0, 0.0)])
        self.assertEqual(d['weights'], {3: 0.25})

    def test_stable_needs_both_copies_equal(self):
        self.assertTrue(C.stable({'w1': b'ab', 'w1' + C.TWICE: b'ab', 'counter0': b'x'}))
        self.assertFalse(C.stable({'w1': b'ab', 'w1' + C.TWICE: b'ac'}))


if __name__ == '__main__':
    unittest.main()
