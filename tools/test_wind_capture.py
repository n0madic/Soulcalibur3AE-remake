#!/usr/bin/env python3
"""Tests for wind_capture.py on a synthetic EE memory (wind root -> Para, Ring, Shok emitters).

    python3 -I tools/test_wind_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wind_capture as W  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

B = W.BUILDS['B03']
ROOT, E1, E2, E3 = 0x820000, 0x820200, 0x820400, 0x820600
VT = {v: k for k, v in B['vtables'].items()}


def emitter(kind, nxt, out):
    b = bytearray(W.EMITTER_SIZE)
    struct.pack_into('<I', b, W.E_VTABLE, VT[kind])
    struct.pack_into('<I', b, W.E_NEXT, nxt)
    struct.pack_into('<3f', b, 0x70, *out)
    if kind == 'Shok':
        struct.pack_into('<3f', b, 0x110, 1.0, 2.0, 3.0)
        struct.pack_into('<f', b, 0x84, 4.0)
        struct.pack_into('<f', b, 0x100, 5.0)
    return bytes(b)


def memory():
    p = FakePine()
    f1 = B['fighters'][0]
    p.put(f1 + W.F_COUNTER, struct.pack('<I', 77))
    p.put(B['root'], struct.pack('<I', ROOT))
    p.put(B['mode'], struct.pack('<h', 10))
    p.put(B['stage'], struct.pack('<I', 0x13))
    p.put(B['music'], struct.pack('<2i', 2, 0))
    p.put(f1 + W.F_CTX + W.CTX_WIND, struct.pack('<4f', 0.01, 0.02, 0.03, 1.0))
    p.put(f1 + W.F_POS, struct.pack('<4f', 0.5, 0.0, -0.5, 1.0))
    p.put(f1 + W.F_ROOT, struct.pack('<3f', -1.7, 0.25, 0.0))
    p.put(f1 + W.F_FACING, struct.pack('<f', 0.25))
    p.put(B['phase'], struct.pack('<I', 2))
    p.put(B['round'], struct.pack('<I', 1))
    root = bytearray(W.ROOT_SIZE)
    struct.pack_into('<If', root, W.R_LIST, E1, 1.0)
    p.put(ROOT, bytes(root))
    p.put(E1, emitter('Shok', E2, (0.1, 0.0, 0.0)))
    p.put(E2, emitter('Ring', E3, (0.0, 0.2, 0.0)))
    p.put(E3, emitter('Para', 0, (0.0, 0.0, 0.3)))
    return p


class WindCaptureTests(unittest.TestCase):
    def test_sample_walks_the_emitter_list(self):
        blocks = W.sample(memory(), B)
        cap = dict(build='B03', frames=[dict(counter=77, blocks=blocks)])
        d = W.decode(cap, cap['frames'][0])
        self.assertEqual((d['mode'], d['stage'], d['music']), (10, 0x13, (2, 0)))
        self.assertEqual([e['kind'] for e in d['emitters']], ['Shok', 'Ring', 'Para'])
        self.assertAlmostEqual(d['emitters'][0]['pos'][2], 3.0)
        self.assertEqual((d['emitters'][0]['left'], d['emitters'][0]['life']), (4.0, 5.0))
        self.assertAlmostEqual(d['fighters'][0]['wind'][1], 0.02)
        self.assertAlmostEqual(d['scale'], 1.0)
        self.assertEqual((d['phase'], d['round']), (2, 1))
        self.assertEqual([round(v, 4) for v in d['fighters'][0]['root']], [-1.7, 0.25, 0.0])
        self.assertAlmostEqual(d['fighters'][0]['facing'], 0.25)

    def test_list_cycle_and_empty_root(self):
        p = memory()
        p.put(E3, emitter('Para', E1, (0, 0, 0)))                # a corrupt list loops back: read every emitter once
        d = W.sample(p, B)
        assert d is not None
        self.assertEqual(len(W.split_emitters(d['emitters'])), 3)
        p.put(B['root'], struct.pack('<I', 0))
        d = W.sample(p, B)
        assert d is not None
        self.assertEqual(d['emitters'], b'')

    def test_torn_sample_is_dropped(self):
        p = memory()
        reads = {'n': 0}
        call = p.call

        def ticking(payload):                                  # the frame counter advances during the sample
            reads['n'] += 1
            if reads['n'] == 3:
                p.put(B['fighters'][0] + W.F_COUNTER, struct.pack('<I', 78))
            return call(payload)
        p.call = ticking
        self.assertIsNone(W.sample(p, B))


if __name__ == '__main__':
    unittest.main()
