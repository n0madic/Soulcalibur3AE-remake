#!/usr/bin/env python3
"""Tests for select_capture.py on synthetic reads.

    python3 -I tools/test_select_capture.py
"""
from __future__ import annotations

import os
import struct
import sys
import unittest
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import select_capture as S  # noqa: E402

HOLE = 4


def cell(code: int, state: int = 1) -> tuple[bytes, bytes]:
    raw = bytearray(S.CELL_TO - S.CELL_FROM)
    struct.pack_into('<H', raw, S.CELL['code'][0] - S.CELL_FROM, code)
    raw[S.CELL['state'][0] - S.CELL_FROM] = state
    raw[S.CELL['k'][0] - S.CELL_FROM + 1] = 3
    return struct.pack('<f', 12.0), bytes(raw)


def reads(at: tuple[int, int] = (0, 9), code: int = 0x24) -> dict[str, Any]:
    main = bytearray(S.TASK)
    main[S.MAIN['states'][0]:S.MAIN['states'][0] + 2] = bytes((7, 2))
    cursors = []
    for c in at:
        t = bytearray(S.TASK)
        t[S.CURSOR['cell'][0]] = c
        cursors.append(bytes(t))
    timer = bytearray(0x70)
    struct.pack_into('<3i', timer, S.TIMER[0], 39, 5, 1)
    return {'main': bytes(main), 'timer': bytes(timer), 'cursors': cursors,
            'cells': [None if i == HOLE else cell(code + i) for i in range(S.CELLS)],
            'fighters': [{'variant': 0}, {'variant': 1}], 'words': {'mode': 0xd}}


def row_table() -> bytes:
    """Neighbours of one row of 30 cells, left and right alone."""
    return bytes(b for i in range(S.CELLS) for b in (max(i - 1, 0), i, min(i + 1, S.CELLS - 1), i))


class SelectCaptureTests(unittest.TestCase):
    def test_decode(self):
        f = S.decode(reads())
        self.assertEqual((f['states'], f['timer'], f['mode']), ([7, 2], [39, 5, 1], 0xd))
        self.assertIsNone(f['cells'][HOLE])
        got = dict(zip(S.CELL, f['cells'][1]))
        self.assertEqual((got['code'], got['k'], got['state'], got['clock']), (0x25, [0, 3], 1, 12.0))
        self.assertEqual([c['cell'] for c in f['cursors']], [0, 9])

    def test_summary_has_a_line_per_change(self):
        frames = [dict(S.decode(reads(at)), frame=n) for n, at in enumerate(((0, 9), (0, 9), (1, 9), (1, 9)))]
        lines = S.summary(frames, [])
        self.assertEqual([ln.split()[0] for ln in lines], ['0', '2', '4'])
        self.assertIn('3 pairs in a row', lines[-1])

    def test_route_follows_the_table_round_the_holes(self):
        d = S.Driver.__new__(S.Driver)
        d.frames, d.table = [S.decode(reads())], row_table()
        right, left = S.DIRS[2], S.DIRS[0]
        self.assertEqual(d.route(1, 3), [right, right])
        self.assertEqual(d.route(3, 2), [left])
        self.assertEqual(d.route(3, 5), [])              # the hole between them

    def test_the_player_presses_its_own_pad(self):
        d = S.Driver.__new__(S.Driver)
        d.pads_of = lambda one, two: seen.append((one, two))
        seen: list = []
        for d.player in (0, 1):
            d.pad(S.L.PAD_A)
        self.assertEqual(seen, [(S.L.PAD_A, 0), (0, S.L.PAD_A)])

    def test_confirm_presses_until_the_side_has_chosen(self):
        d = S.Driver.__new__(S.Driver)
        d.frames, pressed = [S.decode(reads())], []

        def press(one, two, part, gap):                  # noqa: ARG001
            pressed.append((one, two))
            d.frames.append(dict(d.frames[-1], states=[0, 0 if len(pressed) < 3 else 7]))
        d.frames[0]['states'] = [7, 0]
        d.press = press
        d.confirm(1, (1, 0), 'second')
        self.assertEqual(pressed, [(S.L.PAD_A, 0)] * 3)


if __name__ == '__main__':
    unittest.main()
