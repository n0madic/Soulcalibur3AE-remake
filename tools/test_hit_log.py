#!/usr/bin/env python3
"""Tests for hit_log.py on a synthetic capture (two sets, two rounds, a dropped frame).

    python3 -I tools/test_hit_log.py
"""
import os
import re
import struct
import sys
import unittest
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hit_log as H  # noqa: E402
from motion_capture import pack  # noqa: E402

RANGES = [(0x0000, 0x0ba0), (0x22c0, 0x3c30)]


def fighter(**kw):
    f = bytearray(0x3c30)
    struct.pack_into('<f', f, 0x3a0c, 240.0)
    for n, o, t in H.FIELDS:
        if n in kw:
            struct.pack_into('<' + t, f, o, kw[n])
    return pack(b''.join(bytes(f[lo:hi]) for lo, hi in RANGES))


def frame(s, counter, p1=None, p2=None) -> dict[str, Any]:
    return dict(set=s, counter=counter, p1=fighter(**(p1 or {})), p2=fighter(**(p2 or {})))


def capture() -> dict[str, Any]:
    return dict(fighter_ranges=RANGES, frames=[
        frame(0, 1), frame(0, 2, p2=dict(type=4, contact=4, stun=36.0, motion1=0x20e6)), frame(0, 3, p2=dict(stun=35.0)),
        frame(0, 4, p2=dict(life=226.0)),                     # the reaction script released the pool: a life event
        frame(0, 6, p2=dict(life=200.0)),                     # frame 5 dropped: no life event without the frame before
        frame(0, 1, p1=dict(type=1, life=240.0)),             # the next round of set 0
        frame(1, 1), frame(1, 2, p1=dict(type=0xb)),
    ])


class HitLogTest(unittest.TestCase):
    def test_rounds(self):
        r = H.rounds(capture())
        self.assertEqual([(s, k, len(f)) for s, k, f in r], [(0, 0, 5), (0, 1, 1), (1, 0, 2)])

    def test_events(self):
        ev = H.events(capture())
        self.assertEqual([(e['set'], e['round'], e['frame'], e['side'], e['type']) for e in ev],
                         [(0, 0, 2, 1, 4), (0, 0, 4, 1, 0), (0, 1, 1, 0, 1), (1, 0, 2, 0, 0xb)])
        self.assertEqual(ev[0]['motion1'], 0x20e6)
        self.assertAlmostEqual(ev[0]['stun'], 36.0)
        self.assertAlmostEqual(ev[1]['life'], 226.0)

    def test_entry_fields(self):
        f = bytearray(0x3c30)
        struct.pack_into('<H', f, 0x2586, 0xe)
        struct.pack_into('<f', f, 0x3ab0, -0.25)
        e = H.entry(bytes(f))
        self.assertEqual(e['value9'], 0xe)
        self.assertEqual(e['kb_x'], -0.25)
        self.assertEqual(len(e), len(H.FIELDS))

    def test_missing_fields(self):
        self.assertEqual(H.missing(RANGES), [])
        self.assertEqual(H.missing([(0x0000, 0x0ba0), (0x22c0, 0x3a10)]), [n for n, o, _ in H.FIELDS if o >= 0x3a10])
        with self.assertRaises(ValueError):
            H.events(dict(fighter_ranges=[(0x0000, 0x0ba0)], frames=[]))

    def test_godot_table(self):
        """remake/engine/hit_log.gd holds the same FIELDS (its kinds i / u / h / f are the struct formats i / I / H / f)."""
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'remake', 'engine', 'hit_log.gd')
        with open(path) as f:
            src = f.read()
        rows = re.findall(r'\["(\w+)", (0x[0-9a-f]+), "([iuhf])"\]', src[src.index('const FIELDS'):src.index('const F_COUNTER')])
        kinds = {'i': 'i', 'u': 'I', 'h': 'H', 'f': 'f'}
        self.assertEqual([(n, int(o, 16), kinds[t]) for n, o, t in rows], H.FIELDS)
        self.assertIn('const F_COUNTER := 0x%x' % H.F_COUNTER, src)

    def test_names(self):
        self.assertEqual(H.type_name(0xb), 'just impact')
        self.assertEqual(H.type_name(0x11), 'type 0x11')
        self.assertIn('just impact', H.show(H.events(capture())[-1]))


if __name__ == '__main__':
    unittest.main()
