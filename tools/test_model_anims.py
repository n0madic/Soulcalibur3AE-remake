#!/usr/bin/env python3
"""Tests of tools/model_anims.py (the models' animated floats in a save state) on synthetic blobs."""
from __future__ import annotations

import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import model_anims as M  # noqa: E402

FOOTER = 0x80
UV_AT, SPIN_AT, FLICKER_AT = 0x60, 0x40, 0x48


def blob(uv: tuple[float, ...], spin: tuple[float, ...], flicker: tuple[float, ...], stamp: bytes) -> bytearray:
    """A model blob: the magic word, its footer pointer (relative, a loaded one's is absolute) and the floats of its records."""
    b = bytearray(0x100)
    b[:4] = b'\x09\x00\x1c\x0b'
    struct.pack_into('<I', b, 4 * M.draw_records.W_FOOTER, FOOTER)
    struct.pack_into('<2f', b, SPIN_AT, *spin)
    struct.pack_into('<3f', b, FLICKER_AT, *flicker)
    struct.pack_into('<4f', b, UV_AT, *uv)
    b[FOOTER:FOOTER + M.draw_records.STAMP] = stamp.ljust(M.draw_records.STAMP, b'.')
    return b


class FakeModel:
    """a5_parse.Model as model_entries reads it: three draws, two of them on one op 8."""
    def __init__(self, data: bytes) -> None:
        self.h = dict(blob=data)
        anim = dict(mode=0, cols=0, values=list(struct.unpack_from('<4f', data, UV_AT)))
        self.draws = [dict(entry=dict(uv_anim=anim, uv_at=UV_AT)), dict(entry=dict(uv_anim=anim, uv_at=UV_AT)), dict(entry={})]


class ModelAnims(unittest.TestCase):
    def setUp(self) -> None:
        self.saved = M.a5_parse.Model, M.a5_parse.anim_records, M.a5_models
        M.a5_parse.Model = FakeModel
        M.a5_parse.anim_records = lambda data, h: iter([(M.a5_parse.ANIM_ROTATION, 0, SPIN_AT), (99, 1, 0),
                                                        (M.a5_parse.ANIM_FLICKER, 2, FLICKER_AT)])

    def tearDown(self) -> None:
        M.a5_parse.Model, M.a5_parse.anim_records, M.a5_models = self.saved

    def test_entries_of_a_model(self) -> None:
        got = M.model_entries(bytes(blob((0, 0, 0.5, 0.25), (1, 2), (0.5, 0, 3), b'a')))
        self.assertEqual(got['uv'], [dict(mode=0, cols=0, at=UV_AT, init=[0, 0, 0.5, 0.25])])     # one per op 8, not per draw
        self.assertEqual(got['spins'], [dict(at=SPIN_AT, init=[1, 2])])
        self.assertEqual(got['flickers'], [dict(at=FLICKER_AT, init=[0.5, 0, 3])])

    def test_finds_the_loaded_models(self) -> None:
        file = blob((0, 0, 0.5, 0.25), (1, 2), (0.5, 0, 3), b'model')
        other = blob((0, 0, 0, 0), (0, 0), (0, 0, 0), b'unknown')
        M.a5_models = lambda d: {(FOOTER, bytes(file[FOOTER:FOOTER + M.draw_records.STAMP])): (55, bytes(file))}
        ee = bytearray(0x3000)
        for at, b, live in ((0x1000, file, 0.75), (0x2000, other, 0.0), (0x2808, file, 0.0)):    # the last one unaligned
            ee[at:at + len(b)] = b
            struct.pack_into('<I', ee, at + 4 * M.draw_records.W_FOOTER, at + FOOTER)               # the loader made it absolute
            struct.pack_into('<f', ee, at + UV_AT, live)
        got = M.fighter_models(bytes(ee), 'a5')
        self.assertEqual([(g['slot'], g['base']) for g in got], [(55, 0x1000)])
        self.assertEqual(got[0]['uv'], [dict(mode=0, cols=0, init=[0, 0, 0.5, 0.25], live=[0.75, 0, 0.5, 0.25])])
        self.assertEqual(got[0]['spins'], [dict(init=[1, 2], live=[1, 2])])

    def test_stage_blocks_and_flip_books(self) -> None:
        saved = M.a4_parse.flipbook_counters
        m, base = bytearray(0x100), 0x400
        struct.pack_into('<2f', m, 0x10, 8.0, 1.0)
        ee = bytearray(0x600)
        struct.pack_into('<2f', ee, base + 0x10, 8.0, 5.0)
        struct.pack_into('<3f', ee, base + 0x20, 9.0, 64.0, 16.0)
        a = dict(at=0x20, mode=1, cols=8, values=[0.0, 64.0, 16.0])
        try:
            M.a4_parse.flipbook_counters = lambda mm, h: [(6, 0x10, 0x14)]
            got = M.stage_anims(bytes(ee), base, bytes(m), {}, [dict(node=3, uv_anim=a), dict(node=4, uv_anim=None), dict(node=3, uv_anim=a)])
        finally:
            M.a4_parse.flipbook_counters = saved
        self.assertEqual(got['uv'], [dict(node=3, mode=1, cols=8, init=[0.0, 64.0, 16.0], live=[9.0, 64.0, 16.0])])
        self.assertEqual(got['books'], [dict(count=6, init=[8.0, 1.0], live=[8.0, 5.0])])


if __name__ == '__main__':
    unittest.main()
