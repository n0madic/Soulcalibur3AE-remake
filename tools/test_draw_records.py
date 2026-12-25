#!/usr/bin/env python3
"""Unit tests for tools/draw_records.py (synthetic EE memory, no save state).

    python3 -I tools/test_draw_records.py
"""
import base64
import collections
import collections.abc
import itertools
import json
import math
import os
import struct
import sys
import unittest
import warnings
from typing import Any, TypeVar
from unittest import mock

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import draw_records as D  # noqa: E402
import state_capture as S  # noqa: E402
import sprite_capture as SC  # noqa: E402
from sprite_capture import addrs  # noqa: E402

EE_SIZE = 0x800000
MANAGER = 0x600000
SET, TABLE, BLOCK = 0x100000, 0x100100, 0x101000   # a texture set, its table, its descriptors
FOCAL = 600.0
Z_TERMS = (-132.60104, 1336010.25)     # the game's projection: z' = -132.6 w + 1336010 (proj[2][2], proj[3][2]) [all states]


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


T = TypeVar('T')


def some(x: T | None) -> T:
    """`x` of a call the test expects a value of (the test fails on None)."""
    if x is None:
        raise AssertionError('the call gave None')
    return x


TEX1, CLAMP = 0x61, 0x1fc001fc005    # a descriptor's TEX1_2 and CLAMP_2 (the effect set's sprites)


def descriptor(psm: int, cbp: int, tbp: int) -> bytes:
    """A texture descriptor: a GIF A+D tag of 3 and TEX1_2, TEX0_2, CLAMP_2."""
    d = bytearray(D.DESC)
    struct.pack_into('<IIII', d, 0, 0x8003, 0x10000000, D.AD_TAG[2], 0)
    tex0 = tbp | psm << D.PSM_SHIFT | cbp << D.CBP_SHIFT
    struct.pack_into('<QQQQQQ', d, 0x10, TEX1, D.R_TEX1_2, tex0, D.R_TEX0_2, CLAMP, D.R_CLAMP_2)
    return bytes(d)


def memory() -> bytearray:
    """EE memory with the effect set: sprite 1 an 8-bit texture, sprite 2 a 4-bit one."""
    ee = bytearray(EE_SIZE)
    struct.pack_into('<I', ee, D.FX_SET, SET)
    struct.pack_into('<I', ee, SET + D.SET_TABLE, TABLE)
    struct.pack_into('<I', ee, TABLE, BLOCK | 0xf)
    for k, psm in ((1, 0x13), (2, 0x14)):
        blk = BLOCK + D.DESC * (k - 1)
        struct.pack_into('<I', ee, TABLE + 4 * k, blk | 3)
        ee[blk:blk + D.DESC] = descriptor(psm, 0x100, 0x40 * k)
    return ee


def header(clut: int, tex: int, sprite: int, count: int = 0, records: int = 0) -> bytearray:
    h = bytearray(D.HEADER_SIZE)
    struct.pack_into('<QH', h, D.H_ALPHA, D.ADD_ALPHA, count)
    struct.pack_into('<I', h, D.H_RECORDS, records)
    struct.pack_into('<I', h, D.H_TEX, tex)
    struct.pack_into('<f', h, D.H_BIAS, 1.0)                      # the triangles' Z scale
    h[D.H_SPRITE], h[D.H_CLUT], h[D.H_SHOWN] = sprite, clut, 1
    return h


STAMP = bytes(range(D.STAMP))         # a stage file's footer bytes


def stage_model(ee: bytearray, base: int, pack: int, footer: int) -> None:
    """A stage file's model blob at `base` (D.STAGE_FILE points at it): the magic, the texture pack's and the footer's
    absolute words, STAMP at the footer."""
    struct.pack_into('<I', ee, D.STAGE_FILE, base)
    ee[base:base + 4] = b'\x09\x0e\x1c\x0b'
    struct.pack_into('<I', ee, base + 4 * D.W_PACK, base + pack)
    struct.pack_into('<I', ee, base + 4 * D.W_FOOTER, base + footer)
    ee[base + footer:base + footer + D.STAMP] = STAMP


def proj_rows() -> np.ndarray:
    """The render context's +0x454 shape: x' = -f x + 2048 z, y' = -f y + 2048 z, z' = A z + B, w = z."""
    p = np.zeros((4, 4))
    p[0, 0], p[1, 1], p[2, 0], p[2, 1], p[2, 3] = -FOCAL, -FOCAL, 2048, 2048, 1
    p[2, 2], p[3, 2] = Z_TERMS
    return p


def state(tasks: list[dict], aspect: tuple[float, float] = (1.0, 1.0)) -> dict:
    ctx = bytearray(S.CTX_SIZE)
    struct.pack_into('<f', ctx, D.CTX_FOCAL, FOCAL)
    struct.pack_into('<2f', ctx, D.CTX_ASPECT, *aspect)
    return dict(view=b64(np.eye(4, dtype='<f4').tobytes()), proj=b64(proj_rows().astype('<f4').tobytes()), ctx=b64(bytes(ctx)),
                draws=dict(tasks=tasks))


def vertex(x: float, y: float, z: float, adc: int = 0, s: float = 0.5, t: float = 0.5) -> bytes:
    v = bytearray(D.VERTEX)
    struct.pack_into('<ffII', v, 0, s, t, 0, adc)
    struct.pack_into('<4f', v, D.V_POS, x, y, z, 1)
    struct.pack_into('<4f', v, D.V_COLOUR, 1, 1, 1, 1)
    return bytes(v)


def triangles(verts: list[bytes], prim: int, scale: float = 1.0) -> dict:
    h = header(1, 0x200000, 7, len(verts))
    h[D.H_PRIM] = prim
    struct.pack_into('<f', h, D.H_BIAS, scale)
    return dict(task=0, type=9, header=b64(bytes(h)), records=b64(b''.join(verts)), texture=None)


def sprite(w: float, scale: float = 1.0, sort: int = 0) -> dict:
    """One shown sprite of 0.1 x 0.05 at depth w, its Z scale +0x38 `scale`, the header's packet function +0xa `sort`."""
    rec = bytearray(D.SPRITE)
    struct.pack_into('<4f', rec, 0, 0, 0, w, 1)
    struct.pack_into('<2f', rec, D.S_HALF, 0.1, 0.05)
    struct.pack_into('<2f', rec, D.S_SCALE, 1, 1)
    struct.pack_into('<f', rec, D.S_BIAS, scale)
    rec[D.S_COLOUR:D.S_COLOUR + 4] = bytes((255, 255, 255, 127))   # u8 RGBA, 255 = 1
    rec[D.S_SHOWN] = 1
    table = b''.join(struct.pack('<4f', u, v, 1, 0) for u, v in ((0, 0), (1, 0), (0, 1), (1, 1)))
    h = header(D.SET_TEXTURE, SET, 1)
    h[D.H_SORT] = sort
    return dict(task=0, type=5, header=b64(bytes(h)), records=b64(bytes(rec)), table=b64(table), texture=None)


class Textures(unittest.TestCase):
    def test_set_sprite_descriptor_palette_and_glare(self):
        ee = memory()
        h = 0x200000
        ee[h:h + D.HEADER_SIZE] = header(D.SET_TEXTURE, SET, 2)
        self.assertEqual(D.texture(bytes(ee), h, SET), ['fx', 2, 0])
        ee[h:h + D.HEADER_SIZE] = header(D.SET_TEXTURE, 0x300000, 2)
        self.assertIsNone(D.texture(bytes(ee), h, SET))              # another set (the stage's)
        # FUN_00119240's palette copy at the header's +0x30: the 8-bit sprite's CBP moves by 4 blocks a palette, the 4-bit's by 1
        for k, step in ((1, 4), (2, 1)):
            ee[h:h + D.HEADER_SIZE] = header(2, h + D.H_COPY, 4)
            ee[h + D.H_COPY:h + D.H_COPY + D.DESC] = descriptor(0x13 if k == 1 else 0x14, 0x100 + 5 * step, 0x40 * k)
            self.assertEqual(D.texture(bytes(ee), h, SET), ['fx', k, 5])
        ee[h:h + D.HEADER_SIZE] = header(2, D.GLARE_DESC + D.DESC, 4)
        self.assertEqual(D.texture(bytes(ee), h, SET), ['glare', 2, 0])   # WeaponGlare.SPRITE_STRIP
        ee[h:h + D.HEADER_SIZE] = header(1, 0x300000, 7)
        ee[0x300000:0x300000 + D.DESC] = descriptor(0x13, 0x200, 0x999)
        self.assertIsNone(D.texture(bytes(ee), h, SET))              # the stage's context-1 descriptor


class Extract(unittest.TestCase):
    def test_a_gs_sprites_two_ends_are_four_corners(self):
        # FUN_00112028's packet (the hit's sparks): ST and XYZF2 of the top left and the bottom right corner
        one = struct.unpack('<I', struct.pack('<f', 1.0))[0]
        ends = np.array([[0, 0, one, 0], [100, 200, 77 << 4, 0], [one, one, one, 0], [116, 232, 77 << 4, 0]], '<u4')
        raw = D._rect_corners(np.array([128, 89, 83, 64], '<u4'), ends)
        self.assertEqual(len(raw), 4 * D.PK_VERTEX)
        got = [(struct.unpack_from('<2f', raw, o + D.PK_ST), struct.unpack_from('<2I', raw, o + D.PK_XYZ)) for o in range(0, len(raw), D.PK_VERTEX)]
        self.assertEqual(got, [((0, 0), (100, 200)), ((1, 0), (116, 200)), ((0, 1), (100, 232)), ((1, 1), (116, 232))])
        self.assertEqual({struct.unpack_from('<4I', raw, o + D.PK_RGBA) for o in range(0, len(raw), D.PK_VERTEX)}, {(128, 89, 83, 64)})

    def test_the_near_fade_is_draw_type_5s_alone(self):
        rec = sprite(0.5)
        raw = bytearray(base64.b64decode(rec['records']))
        raw[D.S_FLAGS] = 4                                        # a float colour
        struct.pack_into('<4f', raw, D.S_COLOUR, 1, 1, 1, 1)
        rec['records'] = b64(bytes(raw))
        header_, one = base64.b64decode(rec['header']), np.eye(4)
        proj = np.array([[1, 0, 0, 0], [0, 1, 0, 0], [2048, 2048, 1, 1], [0, 0, 0, 0]], float)
        for typ, alpha in ((5, 0.5), (3, 1.0)):
            (_, _, _, col, _), = D.sprite_quads(dict(rec, type=typ), header_, one @ proj, proj, (100.0, 1.0, 1.0))
            self.assertAlmostEqual(float(col[3]), alpha)
        # a float colour is clamped to 0 .. 255: 0324's embers of alpha -0.05 went out with 0 (state s0324_300)
        struct.pack_into('<4f', raw, D.S_COLOUR, 3, 1, 1, -0.05)
        (_, _, _, col, _), = D.sprite_quads(dict(rec, records=b64(bytes(raw)), type=3), header_, one @ proj, proj, (100.0, 1.0, 1.0))
        np.testing.assert_allclose(col, [255 / 128, 1, 1, 0])

    def test_a_records_colour_bytes_go_out_halved(self):
        # the packets of the body impact's bursts (states_impact); regression: read as 128 = 1, twice the colour and the alpha
        self.assertEqual([int(v) for v in D.byte_colour(bytes((0xf0, 0x88, 0x22, 199))) * D.COLOUR_ONE], [120, 68, 17, 100])
        self.assertEqual([int(v) for v in D.byte_colour(bytes((255, 0, 1, 196))) * D.COLOUR_ONE], [128, 0, 1, 98])

    def test_a_sprite_off_the_gs_coordinates_is_not_drawn(self):
        # 0291's and 0298's fireflies beside the eye: a corner past 4095 (or below 0) and the game sends no packet
        rec, header_ = sprite(0.5), base64.b64decode(sprite(0.5)['header'])
        proj = np.array([[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 1], [0, 0, 0, 0]], float)
        n = lambda x: len(D.sprite_quads(rec, header_, np.eye(4) @ (proj + np.array([[0] * 4] * 2 + [[x, 2048, 0, 0], [0] * 4])),   # noqa: E731
                                         proj, (100.0, 1.0, 1.0)))
        self.assertEqual([n(x) for x in (2048, D.GUARD - 1, 1)], [1, 0, 0])

    def test_a_quad_of_a_ribbons_size_is_no_ribbon(self):
        # state s0660_900: a quad emitter's 34 vertices were rebuilt as a ribbon of k 0
        from sprite_capture import CODE_SHIFT, KINDS
        code = {k: a for a, k in KINDS.items()}
        for kind in ('quad', 'streak', 'burst'):
            ee = bytearray(0x1000)
            struct.pack_into('<I', ee, 0x100 + D.T_UPDATE, code[kind] + CODE_SHIFT['B03'])
            self.assertIsNone(D.ribbon_of(bytes(ee), 0x100, 34, {0x100: {}}))     # an array it does not even read

    def test_keeps_the_pools_shown_draws_of_types_3_5_and_9(self):
        ee = memory()
        struct.pack_into('<I', ee, addrs('B03')['manager'], MANAGER)
        base = (MANAGER + 0x1af) & ~0xf
        for i in range(D.TASKS if hasattr(D, 'TASKS') else 0x200):
            struct.pack_into('<H', ee, base + i * 0x190 + D.T_FLAGS, D.FREE)
        recs = 0x400000
        ee[recs:recs + 3 * D.VERTEX] = b''.join(vertex(0, 0, 5) for _ in range(3))
        sprite = bytearray(D.SPRITE)
        struct.pack_into('<H', sprite, D.S_UV, 1)
        sprite[D.S_SHOWN] = 1
        ee[recs + 0x1000:recs + 0x1000 + D.SPRITE] = sprite
        for i, (flags, count, r, shown) in enumerate(((0x309, 3, recs, 1), (0x305, 1, recs + 0x1000, 1), (0x302, 3, recs, 1),
                                                      (0x309, 3, recs, 0), (0x309, 0, recs, 1), (0x303, 1, recs + 0x1000, 1))):
            t = base + i * 0x190
            struct.pack_into('<H', ee, t + D.T_FLAGS, flags)
            h = header(D.SET_TEXTURE, SET, 1, count, r)
            h[D.H_SHOWN] = shown
            struct.pack_into('<I', h, D.H_TABLE, 0x500000)
            ee[t + D.HEADER:t + D.HEADER + D.HEADER_SIZE] = h
        wave_up = {k: a for a, k in SC.effect_kinds('B03')[0].items()}['wave_up']
        struct.pack_into('<I', ee, base + SC.T_VTABLE, wave_up)              # task 0: a shock wave piece
        struct.pack_into('<7f', ee, base + D.W_LEFT, 6.0, 0, 0, 0, 0, 0, 0)
        struct.pack_into('<f', ee, base + D.W_RADIUS, 1.95)
        struct.pack_into('<f', ee, base + D.W_TOTAL, 10.0)
        out = D.extract(bytes(ee))
        self.assertEqual(out['fx_set'], SET)
        self.assertEqual([(r['type'], r['texture']) for r in out['tasks']], [(9, ['fx', 1, 0]), (5, ['fx', 1, 0]), (3, ['fx', 1, 0])])
        self.assertEqual((out['tasks'][0]['piece']['left'], round(out['tasks'][0]['piece']['radius'], 4),
                          out['tasks'][0]['piece']['total']), (6.0, 1.95, 10.0))
        self.assertNotIn('piece', out['tasks'][1])
        self.assertEqual(len(base64.b64decode(out['tasks'][0]['records'])), 3 * D.VERTEX)
        self.assertEqual((out['clipped'], out['lines'], out['packets'], out['sprites']), ([], [], [], []))
        self.assertEqual([(e['addr'], e['kind']) for e in out['commands']], [(base, 'flame_up')])    # 6001's pieces have the wave's class
        self.assertEqual(len(base64.b64decode(out['tasks'][1]['table'])), 2 * D.UV_ENTRY)   # entries 0 .. the last used


def channel_step(v: float, r: float, b0: float, b1: float, wrap: bool, bounce: bool, dt: float) -> tuple[float, float]:
    """FighterSprites.channel_step (FUN_0020b388), the forward step channel_back undoes."""
    d = r * dt
    if d == 0.0:
        return v, r
    lo, hi, x = min(b0, b1), max(b0, b1), v + d
    if bounce:
        if x <= lo:
            x, r = lo + (lo - x), -r
        if x >= hi:
            x, r = hi - (x - hi), -r
    elif wrap:
        if x <= lo:
            x = hi - (lo - x)
        if x >= hi:
            x = lo + (x - hi)
    else:
        if x <= lo:
            x, r = lo, 0.0
        if x >= hi:
            x, r = hi, 0.0
    return x, r


class RewindPiece(unittest.TestCase):
    def piece(self, left: float) -> dict:
        # FUN_002ae2c8's fan for radius 1.95 (EffectObjects.shape, thickness 1/2: k = 0) at matrix x row (0, 0, 1), origin (1, 2, 3)
        r, rim = 1.95, -0.025
        pos = [(0, 0.05, 0), (-0.1 * r, rim, 0), (-0.05 * r, rim, r), (0, rim, r), (r, rim, r), (r, rim, 0), (r, rim, -r),
               (0, rim, -r), (-0.05 * r, rim, -r), (-0.1 * r, rim, 0)]
        rs = bytearray(10 * D.VERTEX)
        for i, p in enumerate(pos):
            struct.pack_into('<4f', rs, i * D.VERTEX + D.V_POS, *p, 1.0)
            struct.pack_into('<4f', rs, i * D.VERTEX + D.V_COLOUR, 1, 1, 1, 0.1)
        m = struct.pack('<16f', 0, 0, 1, 0, 0, 1, 0, 0, -1, 0, 0, 0, 1, 2, 3, 1)
        return dict(type=9, records=base64.b64encode(bytes(rs)).decode(), table=base64.b64encode(m).decode(),
                    piece=dict(left=left, alpha=0.5, radius=r, growth=0.2, speed=0.01, total=10.0))

    def test_a_wave_piece_a_frame_back(self):
        then = some(D.rewind_piece(self.piece(6.0), 1.0))
        rs = base64.b64decode(then['records'])
        k = 1.75 / 1.95
        self.assertAlmostEqual(D.f32(rs, 4 * D.VERTEX + D.V_POS), 1.95 * k, places=5)          # (r, rim, r) -> r - growth
        self.assertAlmostEqual(D.f32(rs, 4 * D.VERTEX + D.V_POS + 8), 1.95 * k, places=5)
        self.assertAlmostEqual(D.f32(rs, 4 * D.VERTEX + D.V_POS + 4), -0.025, places=6)        # the rim's y stays
        self.assertAlmostEqual(D.f32(rs, D.V_POS + 4), 0.05, places=6)                         # the tip's too
        fade = 0.5 * (1.0 - math.sin(2 * math.pi * (7.0 / 10.0 * 0.25 + 0.25)))
        self.assertAlmostEqual(D.f32(rs, 3 * D.VERTEX + D.V_COLOUR + 12), fade, places=6)      # left 7 of 10
        self.assertAlmostEqual(D.f32(rs, 1 * D.VERTEX + D.V_COLOUR + 12), 0.1, places=6)       # a back vertex keeps its 0-alpha
        m = base64.b64decode(then['table'])
        self.assertEqual([round(D.f32(m, 0x30 + 4 * a), 6) for a in range(3)], [1.0, 2.0, 2.99])   # back along the x row

    def test_a_piece_born_this_frame_is_not_in_the_picture(self):
        self.assertIsNone(D.rewind_piece(self.piece(9.0), 1.0))


def bspline_weights(k: int) -> list[float]:
    """FUN_00215c00's table for k: k + 2 points from t = 0 to 1, the uniform cubic B-spline's 4 weights each."""
    out = []
    for q in range(k + 2):
        t = q / (k + 1)
        out += [(1 - t) ** 3 / 6, t ** 3 / 2 - t * t + 2 / 3, (t * t - t ** 3) / 2 + t / 2 + 1 / 6, t ** 3 / 6]
    return out


def strip_records(hi, lo, colour=(0.9, 0.7, 0.7, 0.9)) -> bytes:
    rs = bytearray()
    n = len(hi)
    for i in range(n):
        for side, p in ((0, hi[i]), (1, lo[i])):
            v = bytearray(D.VERTEX)
            struct.pack_into('<2f', v, 0, 0.5, 0.5 if side == 0 else 0.0)
            struct.pack_into('<I', v, D.V_ADC, 1 if i == 0 else 0)
            struct.pack_into('<4f', v, D.V_POS, *(float(x) for x in p), 1.0)
            struct.pack_into('<4f', v, D.V_COLOUR, *colour[:3], colour[3] * (1 - i / n))
            rs += v
    return bytes(rs)


class RewindRibbon(unittest.TestCase):
    """The sprite system's ribbons (FUN_00208c50): a frame back from the state's ring (draw_records.rewind_ribbon)."""
    K = 2
    HEAD, LIFE, RATE = 14, 100.0, -3.0

    def particle(self, age: int, ring) -> bytes:
        b = bytearray(SC.PARTICLE)
        ch = [0.0] * 16
        ch[0], ch[1] = self.LIFE + self.RATE * age, self.RATE
        ch[2 * D.CH_ALPHA], ch[2 * D.CH_ALPHA + 1] = 1.0 - 0.03 * age, -0.03
        struct.pack_into('<16f', b, SC.P_CH, *ch)
        for i, r in enumerate(ring):
            struct.pack_into('<3f', b, SC.P_RING + 16 * i, *r)
        struct.pack_into('<2f', b, SC.P_HALF, 0.2, 0.2)
        return bytes(b)

    def record(self, parts: list[bytes], flags: int = 0x1400005) -> dict[str, Any]:
        blk = bytearray(SC.CHANNEL_BLOCK)
        struct.pack_into('<3f', blk, 0, self.LIFE, -1.0, 0.0)
        struct.pack_into('<3f', blk, D.CH_STRIDE * D.CH_ALPHA, 1.0, -0.01, 0.0)
        w = bspline_weights(self.K)
        rs = b''
        for b in parts:
            ring = [list(struct.unpack_from('<3f', b, SC.P_RING + 16 * i)) for i in range(16)]
            rs += strip_records(*D.ribbon_strip(ring, self.HEAD, w, np.eye(4), 0.2))
        return dict(type=9, records=base64.b64encode(rs).decode(),
                    ribbon=dict(head=self.HEAD, flags=flags, block=base64.b64encode(bytes(blk)).decode(), k=self.K, weights=w,
                                records=[base64.b64encode(b).decode() for b in parts]))

    def ring(self, spawn, newer) -> list[list[float]]:
        r: list[list[float]] = [list(spawn)] * 16
        for i, p in enumerate(newer):                  # newest at the head
            r[(self.HEAD + i) & 15] = list(p)
        return r

    def test_the_head_a_slot_up_and_the_spawn_point_back(self):
        spawn, newer = (0.0, 1.0, 5.0), [(0.4, 0.8, 5.0), (0.2, 0.9, 5.0)]
        rec = self.record([self.particle(2, self.ring(spawn, newer))])
        then = some(D.rewind_ribbon(rec, np.eye(4), 1.0))
        before = self.ring(spawn, newer)
        before[self.HEAD] = list(spawn)
        hi, lo = D.ribbon_strip(before, self.HEAD + 1, bspline_weights(self.K), np.eye(4), 0.2)
        rs = base64.b64decode(then['records'])
        self.assertEqual(len(rs) // D.VERTEX, 2 * len(hi))
        self.assertTrue(np.allclose(D.f32(rs, D.V_POS), hi[0][0]) and np.allclose(D.f32(rs, D.VERTEX + D.V_POS + 4), lo[0][1]))
        # the first pair's alpha: channel 6 a frame earlier over now (0.97 / 0.94 of the record's)
        self.assertAlmostEqual(D.f32(rs, D.V_COLOUR + 12), 0.9 * 0.97 / 0.94, places=5)

    def test_a_particle_born_last_frame_drew_nothing(self):
        rec = self.record([self.particle(1, self.ring((0, 1, 5), [(0.3, 0.9, 5)])),
                           self.particle(2, self.ring((1, 1, 5), [(1.4, 0.8, 5), (1.2, 0.9, 5)]))])
        then = some(D.rewind_ribbon(rec, np.eye(4), 1.0))
        pairs = 15 * (self.K + 1) + 2
        self.assertEqual(len(base64.b64decode(then['records'])) // D.VERTEX, 2 * pairs)

    def test_what_the_state_cannot_give_back(self):
        part = self.particle(2, self.ring((0, 1, 5), [(0.4, 0.8, 5), (0.2, 0.9, 5)]))
        self.assertIsNone(D.rewind_ribbon(self.record([part], 0x1400005 | D.F_JITTER), np.eye(4), 1.0))
        self.assertIsNone(D.rewind_ribbon(self.record([part], 0x1400005 | D.F_FOLLOW | D.F_JITTER_FINE), np.eye(4), 1.0))
        old = self.particle(16, self.ring((0, 1, 5), [(0.4, 0.8, 5)]))
        self.assertIsNone(D.rewind_ribbon(self.record([old]), np.eye(4), 1.0))

    def test_a_held_head_keeps_its_ring_but_the_forces_point(self):
        """Regression: a ribbon whose head the 0x400000 hold stopped at slot 1 (0x2000 set) had no frame before.  The head
        stood there the frame before too and the step only rewrote ring[0] = ring[1] + its draw of the force, so the ring is
        the frame before's, even 16 frames on, but for ring[0], whose force the picture's strip tells (held_fit; 0102 / 759:
        two ribbons whose strips from slot 1 equal the picture's but for their tails)."""
        self.HEAD = 1
        held = D.F_HOLD | D.F_STILL | 0x5
        ring = self.ring((0, 1, 5), [(0.4, 0.8, 5), (0.2, 0.9, 5), (0.1, 1.0, 5.1)])
        ring[0] = [ring[1][0], ring[1][1] - 0.08, ring[1][2]]
        rec = self.record([self.particle(2, ring), self.particle(20, ring)], held)
        self.assertIsNone(D.rewind_ribbon(rec, np.eye(4), 1.0))
        self.assertIsNone(D.ribbon_candidates(rec, np.eye(4), 1.0))
        same = some(D.rewind_ribbon(rec, np.eye(4), 1.0, tail=1.0))
        self.assertEqual(same['drawn'], [0, 1])
        hi, lo = D.ribbon_strip(ring, 1, bspline_weights(self.K), np.eye(4), 0.2)
        rs = base64.b64decode(same['records'])
        self.assertTrue(np.allclose(D.f32(rs, D.V_POS), hi[0][0]) and np.allclose(D.f32(rs, D.VERTEX + D.V_POS + 4), lo[0][1]))
        self.assertAlmostEqual(D.f32(rs, D.V_COLOUR + 12), 0.9 * 0.97 / 0.94, places=5)
        # each particle's force ratio fitted on the picture's strip, within HELD_RATIO
        hdr = bytes(header(1, 0, 0))
        vp, proj = np.eye(4) @ proj_rows(), proj_rows()
        want = [0.7, 1.4]
        picture = D.projected(some(D.rewind_ribbon(rec, np.eye(4), 1.0, tail=want)), hdr, vp, proj)
        self.assertGreater(np.abs(D._drawn_xyz(D.projected(same, hdr, vp, proj), picture)).max(), 1.0)
        got = some(D.held_fit(rec, np.eye(4), 1.0, hdr, vp, proj, picture))
        for g, w in zip(got['tails'], want):
            self.assertAlmostEqual(g, w, places=3)
        far = D.projected(some(D.rewind_ribbon(rec, np.eye(4), 1.0, tail=[3.0, 1.0])), hdr, vp, proj)
        self.assertIsNone(D.held_fit(rec, np.eye(4), 1.0, hdr, vp, proj, far))
        # a held-looking array whose 0x2000 came with the spawn (its head reached slot 1 this frame): its candidate is the
        # plain step, as the hold's without 0x2000 (ribbon_candidates; rec's particle of 20 frames has none then)
        young = self.record([self.particle(2, ring)], held)
        plain = some(D.rewind_ribbon(self.record([self.particle(2, ring)], D.F_HOLD | 0x5), np.eye(4), 1.0))
        self.assertEqual(some(D.ribbon_candidates(young, np.eye(4), 1.0))[0]['records'], plain['records'])
        self.assertIsNone(D.rewind_ribbon(rec, np.eye(4), 1.0, moved=True))
        # the hold alone, its head still moving, is the plain rewind; a jittered held head is not fitted
        self.assertIsNotNone(D.ribbon_candidates(self.record([self.particle(2, ring)], D.F_HOLD | 0x5), np.eye(4), 1.0))
        self.assertIsNone(D.held_fit(self.record([self.particle(2, ring)], held | D.F_JITTER), np.eye(4), 1.0, hdr, vp, proj,
                                     picture))

    def test_a_following_head_writes_the_new_slot_alone(self):
        # regression: a ribbon whose head follows a point (0x8000) was left at the newest frame; its step writes ring[new]
        # = lerp(ring[old], the point) and nothing else, so the frame before is the plain ribbon's
        part = self.particle(2, self.ring((0, 1, 5), [(0.4, 0.8, 5), (0.2, 0.9, 5)]))
        plain = some(D.rewind_ribbon(self.record([part]), np.eye(4), 1.0))
        follow = some(D.rewind_ribbon(self.record([part], 0x1400005 | D.F_FOLLOW), np.eye(4), 1.0))
        self.assertEqual(follow['records'], plain['records'])

    def test_each_particles_jittered_head_is_fitted_on_the_picture(self):
        """A jittered head (0x4000; 0x10000 under 0x8000): each particle's ring[old] moved by its own draw of the generator,
        anywhere in the cube, so the state alone has no frame before (ribbon_candidates None); the picture's strip tells
        each shift (ribbon_fit, one per particle on its own vertices).  Regression: the eight corners with one shift for
        every particle matched no picture strip (0102 / 198: three particles, shifts (0.17, 0.70, -0.61) .. of the half
        range, 3.2 px off at the best corner)."""
        spawn = (0.0, 1.0, 5.0)
        parts = [self.particle(2, self.ring(spawn, [(0.4, 0.8, 5.0), (0.2, 0.9, 5.0)])),
                 self.particle(3, self.ring((0.3, 1.1, 5.2), [(0.7, 0.7, 5.1), (0.5, 0.8, 5.0), (0.4, 0.95, 5.2)]))]
        rec = self.record(parts, 0x1400005 | D.F_FOLLOW | D.F_JITTER)
        j = D.jitter_half(rec['ribbon']['flags'])
        self.assertIsNone(D.ribbon_candidates(rec, np.eye(4), 1.0))
        self.assertIsNotNone(D.ribbon_candidates(self.record(parts), np.eye(4), 1.0))
        hdr = bytes(header(1, 0, 0))
        vp, proj = np.eye(4) @ proj_rows(), proj_rows()
        want = [(0.5 * j, -0.3 * j, 0.8 * j), (-0.9 * j, 0.2 * j, -0.1 * j)]
        then = some(D.rewind_ribbon(rec, np.eye(4), 1.0, want))
        self.assertEqual(then['drawn'], [0, 1])
        picture = D.projected(then, hdr, vp, proj)         # the picture's strip, in strip_vertices' shape
        got = some(D.ribbon_fit(rec, np.eye(4), 1.0, hdr, vp, proj, picture))
        for g, w in zip(got['shifts'], want):
            self.assertLess(max(abs(a - b) for a, b in zip(g, w)), j * 1e-3)
        # one shared shift is not it (the second particle's strip moves too)
        same = D.projected(some(D.rewind_ribbon(rec, np.eye(4), 1.0, want[0])), hdr, vp, proj)
        self.assertGreater(np.abs(D._drawn_xyz(same, picture)).max(), 0.1)
        # a picture no shift within the cube draws: none
        far = D.projected(some(D.rewind_ribbon(rec, np.eye(4), 1.0, [(3 * j, 0.0, 0.0), want[1]])), hdr, vp, proj)
        self.assertIsNone(D.ribbon_fit(rec, np.eye(4), 1.0, hdr, vp, proj, far))
        fine = self.record(parts, 0x1400005 | D.F_FOLLOW | D.F_JITTER_FINE)
        self.assertEqual(D.jitter_half(fine['ribbon']['flags']), D.JITTER_FINE_HALF)
        self.assertIsNone(D.ribbon_fit(self.record(parts), np.eye(4), 1.0, hdr, vp, proj, picture))   # no jitter: no fit


    def test_a_lost_oldest_point_is_fitted_with_the_jitter(self):
        """Regression (0102 / 750): a jittered ribbon's particles 15 frames old and more had no frame before.  At 16 the
        spawn's last copy is gone and at 15 under a jitter the copy left is the one the first step moved (lost_oldest),
        so the frame before's oldest point is the picture's to tell, with the jitter (ribbon_fit `oldest`), every vertex
        in the cell ftoi4 truncated it to (the plain least squares left a tail 1.26 steps off)."""
        flags = 0x1400005 | D.F_FOLLOW | D.F_JITTER
        newer = [(0.4 + 0.1 * i, 0.8 + 0.02 * i * i, 5.0 + 0.05 * i) for i in range(16)]
        young = self.particle(4, self.ring((0, 1, 5), newer[:5]))
        old = self.particle(17, self.ring((0, 1, 5), newer))
        rec = self.record([young, old], flags)
        self.assertEqual(D.ribbon_ages(rec, 1.0), [4, 17])
        self.assertEqual([D.lost_oldest(rec, a) for a in (14, 15, 16)], [False, True, True])
        self.assertEqual([D.lost_oldest(self.record([young]), a) for a in (15, 16)], [False, True])
        self.assertIsNone(D.rewind_ribbon(rec, np.eye(4), 1.0, (0.0, 0.0, 0.0)))
        j = D.jitter_half(flags)
        want = [(0.3 * j, -0.5 * j, 0.2 * j), (-0.4 * j, 0.1 * j, 0.6 * j)]
        lost = [None, (2.2, 1.9, 5.9)]
        hdr = bytes(header(1, 0, 0))
        vp, proj = np.eye(4) @ proj_rows(), proj_rows()
        exact = D.projected(some(D.rewind_ribbon(rec, np.eye(4), 1.0, want, oldest=lost)), hdr, vp, proj)
        cut = [(None if q is None else (math.floor(q[0] * D.XY_FRACTION) / D.XY_FRACTION,
                                        math.floor(q[1] * D.XY_FRACTION) / D.XY_FRACTION, q[2]), uv, col, adc)
               for q, uv, col, adc in exact]
        got = some(D.ribbon_fit(rec, np.eye(4), 1.0, hdr, vp, proj, cut))
        self.assertEqual(got['oldest'][0], None)
        self.assertLess(max(abs(a - b) for a, b in zip(got['oldest'][1], lost[1])), 0.05)
        self.assertEqual(np.abs(D._drawn_xyz(D.projected(got, hdr, vp, proj), cut, 'cell')).max(), 0.0)


class SpriteMoved(unittest.TestCase):
    def test_a_record_placed_anew_after_its_draw(self):
        # the draw writes each record's w into the offset's w; state s0202_300's record 2 held 6.361 at a place of w 7.93
        def rec(place: float, saved: float) -> dict:
            b = bytearray(2 * D.SPRITE)
            struct.pack_into('<4f', b, D.SPRITE, 0.0, 0.0, place, 1.0)
            struct.pack_into('<4f', b, D.SPRITE + D.S_OFFSET, 0.0, 0.0, 1.0, saved)
            return dict(records=base64.b64encode(bytes(b)).decode())
        vp = np.eye(4)
        vp[2, 3], vp[3, 3] = 1.0, 0.0                   # w = z
        self.assertFalse(D.sprite_moved(rec(4.0, 5.0), 1, vp))
        self.assertTrue(D.sprite_moved(rec(4.0, 4.0), 1, vp))


class RewindTrail(unittest.TestCase):
    """The weapon trails: a frame back from the master and its sampler's rings (draw_records.rewind_trail)."""

    def trail(self, n: int, time: float, points: int = 10, alpha: float = 0.5, fade: float = -1 / 14) -> dict:
        tips = [[0.1 * k, 1.0 + 0.05 * k * k, 2.0] for k in range(16)]
        bases = [[0.1 * k, 0.5, 2.0 - 0.02 * k] for k in range(16)]
        tr = dict(time=time, alpha=alpha, fade=fade, head=3, points=points, n=n, flags=0, sampler_head=3, tips=tips, bases=bases,
                  weights=bspline_weights(D.TRAIL_K))
        b, a = D.trail_band(tr, 3, n)
        shown = alpha - fade if time <= 0 else alpha
        return dict(type=9, trail=tr, records=base64.b64encode(strip_records(b, a, (0.8, 0.2, 0.4, shown))).decode())

    def test_fading_two_more_points_a_slot_up(self):
        rec = self.trail(4, -3.0)
        then = base64.b64decode(some(D.rewind_trail(rec, 1.0))['records'])
        b, a = D.trail_band(rec['trail'], 4, 6)
        self.assertEqual(len(then) // D.VERTEX, 2 * len(a))
        self.assertTrue(np.allclose(struct.unpack_from('<3f', then, D.VERTEX + D.V_POS), a[0]))
        self.assertTrue(np.allclose(struct.unpack_from('<3f', then, D.V_POS), b[0]))
        # it drew with the alpha before this frame's fade: (0.5 - 2 fade) / (0.5 - fade)
        self.assertAlmostEqual(D.f32(then, D.V_COLOUR + 12), 0.5 + 2 / 14, places=5)

    def test_growing_one_point_less(self):
        rec = self.trail(5, 3.0)
        then = base64.b64decode(some(D.rewind_trail(rec, 1.0))['records'])
        self.assertEqual(len(then) // D.VERTEX, 2 * len(D.trail_band(rec['trail'], 4, 4)[1]))

    def test_under_three_points_nothing_was_drawn(self):
        self.assertEqual(some(D.rewind_trail(self.trail(3, 5.0), 1.0))['records'], '')

    def test_a_full_trail_while_the_time_runs_is_ambiguous(self):
        self.assertIsNone(D.rewind_trail(self.trail(10, 5.0), 1.0))

    def test_a_full_trail_is_drawn_as_each_count_it_had(self):
        # n moves one toward the points a frame and carries over a restart, and the master counts no updates: the frame
        # before held one point less, as many or one more (at most TRAIL_POINTS_MAX)
        rec = self.trail(10, 5.0)
        cands = some(D.trail_candidates(rec, 1.0))
        self.assertEqual([len(base64.b64decode(c['records'])) // D.VERTEX for c in cands],
                         [2 * len(D.trail_band(rec['trail'], 4, k)[1]) for k in (9, 10, 11)])
        self.assertEqual(len(some(D.trail_candidates(self.trail(14, 5.0, points=14), 1.0))), 2)
        self.assertEqual(len(some(D.trail_candidates(self.trail(5, 3.0), 1.0))), 1)

    def test_a_held_time_runs_on(self):
        # the eye ribbons (flags 0x10, time 5): no time is taken off, so even a time of 0.5 was as much the frame before
        rec = self.trail(5, 0.5)
        rec['trail']['flags'] = D.TRAIL_HOLD
        self.assertEqual([D.trail_start(dict(rec['trail'], flags=f), 1.0) for f in (0, D.TRAIL_HOLD)], [1.5, 0.5])
        then = base64.b64decode(some(D.rewind_trail(rec, 1.0))['records'])
        self.assertEqual(len(then) // D.VERTEX, 2 * len(D.trail_band(rec['trail'], 4, 4)[1]))
        rec['trail'].update(n=10)
        self.assertEqual(len(some(D.trail_candidates(rec, 1.0))), 3)

    def test_frozen_after_its_time_keeps_its_band_and_head(self):
        # states 798 / 891: flags 8, time -3, the master's head 3 slots behind its sampler's (the band is not rebuilt)
        rec = self.trail(10, -3.0)
        rec['trail'].update(flags=D.TRAIL_FROZEN, sampler_head=0)
        then = some(D.rewind_trail(rec, 1.0))
        vs, back = base64.b64decode(rec['records']), base64.b64decode(then['records'])
        self.assertEqual(len(back), len(vs))
        for v in range(len(vs) // D.VERTEX):
            o = v * D.VERTEX
            self.assertEqual(back[o + D.V_POS:o + D.V_POS + 12], vs[o + D.V_POS:o + D.V_POS + 12])
            # each vertex's alpha times (0.5 - 2 fade) / (0.5 - fade)
            self.assertAlmostEqual(D.f32(back, o + D.V_COLOUR + 12), D.f32(vs, o + D.V_COLOUR + 12) * (0.5 + 2 / 14) / (0.5 + 1 / 14),
                                   places=5)

    def test_a_natural_trail_runs_through_its_points(self):
        """Command 1024 (flags 1).  Regression: rebuilt as a B-spline, 166 vertices for the 128 of state s0250_300."""
        rec = self.trail(10, 0.0)
        tr = dict(rec['trail'], flags=D.TRAIL_NATURAL)
        b, a = D.trail_band(tr, 3, 10)
        self.assertEqual(len(a), 7 * 9 + 1)                             # 7 points a segment and the last
        for k in range(10):
            tip, base = (np.array(tr[w][3 + k]) for w in ('tips', 'bases'))
            self.assertTrue(np.allclose(a[7 * k if k < 9 else 63], tip, atol=1e-6))
            self.assertTrue(np.allclose(b[7 * k if k < 9 else 63], tip + (base - tip) * (1 - (k / 9) ** 3), atol=1e-6))
        # half way between: the natural cubic's value on y = 1, 0, 0 (second derivative M1 = 1.5: y = 0.5 - 1.5 / 16)
        mid = D.natural_spline([[0.0, 1.0, 0.0], [1.0, 0.0, 0.0], [2.0, 0.0, 0.0]], 1)
        self.assertTrue(np.allclose([p[1] for p in mid], [1.0, 0.5 - 1.5 / 16, 0.0, -1.5 / 16, 0.0]))
        rec = dict(rec, trail=dict(tr, time=-3.0, n=4), records=base64.b64encode(strip_records(*D.trail_band(tr, 3, 4), (1, 1, 1, 0.5))).decode())
        then = base64.b64decode(some(D.rewind_trail(rec, 1.0))['records'])
        self.assertEqual(len(then) // D.VERTEX, 2 * len(D.trail_band(tr, 4, 6)[1]))

    def test_a_ribbon_widens_over_its_lead_and_narrows_to_its_tail(self):
        # FUN_00217548 on a straight curve along x (camera frame = world): half widths 0, w / k .. w over the k points below
        # an arc length of 0.1, then down to 0 at the last point; B on +y
        tr = dict(tips=[[0.1 * k, 0.0, 2.0] for k in range(16)], weights=bspline_weights(D.TRAIL_K), width=0.08)
        b, a, p = D.trail_ribbon(tr, 0, 4, np.eye(4))
        s = D.arc_length(p)
        lead = int(np.count_nonzero(s < D.RIBBON_LEAD))
        hw = (b - a)[:, 1] / 2
        self.assertTrue(np.allclose((b + a) / 2, p, atol=1e-7))
        self.assertAlmostEqual(hw[0], 0.0)
        self.assertAlmostEqual(hw[lead], 0.08, places=6)
        self.assertAlmostEqual(hw[-1], 0.0, places=6)
        self.assertTrue(np.all(np.diff(hw[:lead + 1]) > 0) and np.all(np.diff(hw[lead:]) < 0))

    def test_a_ribbon_trail_rewinds_in_the_pictures_camera(self):
        rec = self.trail(6, 3.0)
        tr = rec['trail']
        tr.update(ribbon=True, width=0.04)
        view = np.eye(4)
        view[3, :3] = (0.5, -0.25, 1.0)
        then = base64.b64decode(some(D.rewind_trail(rec, 1.0, view))['records'])
        b, a, _ = D.trail_ribbon(tr, 4, 5, view)
        self.assertEqual(len(then) // D.VERTEX, 2 * len(a))
        self.assertTrue(np.allclose(struct.unpack_from('<3f', then, D.V_POS), b[0], atol=1e-6))
        self.assertTrue(np.allclose(struct.unpack_from('<3f', then, 3 * D.VERTEX + D.V_POS), a[1], atol=1e-6))
        # regression: without the picture's camera a ribbon's rewind failed in trail_ribbon (a TypeError on None); it has
        # no frame before, as trail_candidates then says
        self.assertIsNone(D.rewind_trail(rec, 1.0))
        self.assertIsNone(D.trail_candidates(rec, 1.0))

    def test_a_frozen_ribbon_past_its_ring_keeps_its_own_curve(self):
        # regression: the states c_beam_1 / c_tear_stain_0, ribbons 42 and 24 frames after their freeze, were rebuilt from the
        # 16 points the sampler had written since
        rec = self.trail(6, 3.0)
        tr = rec['trail']
        tr.update(ribbon=True, width=0.04, flags=D.TRAIL_FROZEN)
        now, then = np.eye(4), np.eye(4)
        now[3, :3], then[3, :3] = (0.5, -0.25, 1.0), (0.25, 0.0, 1.5)
        b, a, _ = D.trail_ribbon(tr, 3, 6, now)
        rec['records'] = base64.b64encode(strip_records(b, a, (1, 1, 1, 0.5))).decode()
        want, _, _ = D.trail_ribbon(tr, 3, 6, then)
        tr.update(time=-11.0, tips=[[9.0, 9.0, 9.0]] * 16)
        self.assertEqual([D.trail_overwritten(dict(tr, time=t), 1.0) for t in (3.0, -10.0, -11.0)], [False, False, True])
        self.assertIsNone(D.rewind_trail(rec, 1.0, then))
        got = base64.b64decode(some(D.rewind_trail(rec, 1.0, then, now=now))['records'])
        self.assertEqual(len(got) // D.VERTEX, 2 * len(want))
        for k in range(len(want)):
            self.assertTrue(np.allclose(struct.unpack_from('<3f', got, 2 * k * D.VERTEX + D.V_POS), want[k], atol=1e-5))

    def test_a_running_trail_off_its_sampler_cannot_be_had(self):
        rec = self.trail(6, 3.0)
        rec['trail']['sampler_head'] = 0
        self.assertIsNone(D.rewind_trail(rec, 1.0))


class Section2(unittest.TestCase):
    """A section-2 triangle lies in the slot of the mean of its vertices' 1 / w, the last linked first."""

    def test_the_slots_and_the_order_in_them(self):
        lo, hi, top = 0x1000, 0x1000 + 16 * D.OT_SLOTS, 0x40000
        ee = bytearray(top)
        for s in range(D.OT_SLOTS):
            struct.pack_into('<4I', ee, lo + 16 * s, D.DMA_NEXT << 28, lo + 16 * (s + 1), 0, 0)
        linked = []
        for ws in ((2.0, 2.0, 2.0), (4.0, 4.0, 4.0), (2.0, 2.0, 2.0), (0.05, 0.05, 0.05)):
            top -= 16 * 12
            key = sum(1 / w for w in ws) / 3
            slot = int(min(0.12 * key, 1.0) * 8168)
            head = lo + 16 * slot + 4
            struct.pack_into('<4I', ee, top, D.DMA_REF << 28 | 3, 0x100, 0, 0)                          # the descriptor's state
            struct.pack_into('<4I', ee, top + 16, D.DMA_NEXT << 28 | 10, D.u32(ee, head), 0, 0)
            struct.pack_into('<4I', ee, top + 32, 0x8001, 0x30000000 | 1 << 14 | D.SECTION2_PRIM << 15, 0x412, 0)
            for k, w in enumerate(ws):
                struct.pack_into('<4f', ee, top + 48 + 48 * k, 0.0, 0.0, 1 / w, 1.0)
            struct.pack_into('<I', ee, head, top)
            linked.append((slot, top + 16))
        got = D.section2_triangles(bytes(ee), (lo, hi))
        self.assertEqual([(s, a) for s, _, a in got], [linked[1], linked[2], linked[0], linked[3]])
        self.assertEqual([w for _, w, _ in got], [245, 490, 490, 8168])


class StateStrips(unittest.TestCase):
    """SC3_DRAW_STATES=<extract json>[,...] (tools/state_capture.py extract): every ribbon and trail draw of the states
    rebuilt from their particles / master and sampler (ribbon_strip, trail_band) equals the game's records."""

    @unittest.skipUnless(os.environ.get('SC3_DRAW_STATES'), 'set SC3_DRAW_STATES')
    def test_rebuilt_strips_equal_the_records(self):
        n = 0
        for path in os.environ['SC3_DRAW_STATES'].split(','):
            with open(path) as f:
                data = json.load(f)
            view = D._rows(data['fx_camera']['view'])
            for rec in data['draws']['tasks']:
                vs = base64.b64decode(rec['records'])
                got = np.array([struct.unpack_from('<3f', vs, k * D.VERTEX + D.V_POS) for k in range(len(vs) // D.VERTEX)])
                if 'ribbon' in rec:
                    rb = rec['ribbon']
                    want = []
                    for r in rb['records']:
                        b = base64.b64decode(r)
                        if struct.unpack_from('<H', b, SC.P_BORN)[0]:
                            continue
                        ring = [list(struct.unpack_from('<3f', b, SC.P_RING + 16 * i)) for i in range(16)]
                        hi, lo = D.ribbon_strip(ring, rb['head'], rb['weights'], view, D.f32(b, SC.P_HALF))
                        want += [p for pair in zip(hi, lo) for p in pair]
                elif 'trail' in rec:
                    tr = rec['trail']
                    if not tr['ribbon'] and D.trail_kept(tr, data.get('dt', 1.0)):
                        continue                    # its band the frame it froze in (0102 / 759: the sampler 5 slots on)
                    curve = D.trail_curve(rec, view) if D.trail_overwritten(tr, data.get('dt', 1.0)) else None
                    b, a = (D.trail_ribbon(tr, tr['head'], tr['n'], view, curve)[:2] if tr['ribbon'] else
                            D.trail_band(tr, tr['head'], tr['n']))
                    want = [p for pair in zip(b, a) for p in pair]
                else:
                    continue
                self.assertEqual(len(want), len(got), '%s task 0x%x' % (path, rec['task']))
                if not len(got):
                    continue
                # two units of the last place at the strip's farthest coordinate: 0564's fighter 40 m under the ship is 7.6e-6 off
                tol = max(2e-6, 2.0 * float(np.spacing(np.float32(np.abs(got).max()))))
                self.assertLessEqual(float(np.abs(np.array(want, np.float64) - got).max()), tol, '%s task 0x%x' % (path, rec['task']))
                n += 1
        print('strips rebuilt: %d' % n)
        self.assertGreater(n, 0)

    @unittest.skipUnless(os.environ.get('SC3_DRAW_STATES') and os.environ.get('SC3_A4_DIR'), 'set SC3_DRAW_STATES and SC3_A4_DIR')
    def test_every_draw_has_its_texture(self):
        """With the stage's textures (load_stage_pack on SC3_A4_DIR) every record and every packet of the picture's frame
        draws textured: the effect sets', the glare's or the stage file's (the floor dust)."""
        packs = D.load_packs()
        n = 0
        for path in os.environ['SC3_DRAW_STATES'].split(','):
            with open(path) as f:
                data = json.load(f)
            self.assertIn('stage_file', data['draws'], path)
            packs['stage'] = D.load_stage_pack(os.environ['SC3_A4_DIR'], data['draws']['stage_file'])
            self.assertTrue(packs['stage'], '%s: no a4 file holds the stage file' % path)
            for back in (False, True):
                counts = D.picture(data, packs, back=back)[2]
                # but the packets whose texture prologue the next frame's packets wrote over (draw_records._torn)
                self.assertEqual(counts['untextured'], counts['torn'], '%s back=%s: %s' % (path, back, counts))
            n += 1
        self.assertGreater(n, 0)


    @unittest.skipUnless(os.environ.get('SC3_DRAW_STATES'), 'set SC3_DRAW_STATES')
    def test_the_rewinds_are_the_pictures_packets(self):
        """Every ribbon, trail and wave piece a frame back (rewind_ribbon / rewind_trail / rewind_piece, one of the
        candidates when the state leaves it open) through the picture's camera (picture_camera) is the picture frame's own
        chunks (picture_strips): per vertex its ADC, frame x / y within the ftoi4 step, GS Z within 1 and colour bytes
        within 1.  A strip built in the camera frame (ribbons, trails) needs the picture's view bit for bit: its sides
        normalise steps of a few ulps; where the state holds only the view its view-projection implies
        (`picture_view_exact` false), one that misses is counted, not failed."""
        checked, left, counts = collections.Counter(), collections.Counter(), collections.Counter()
        for path in os.environ['SC3_DRAW_STATES'].split(','):
            with open(path) as f:
                data = json.load(f)
            if ((data.get('stage_nodes') or {}).get('picture') or {}).get('camera_lost'):
                left['state (its picture\'s camera lost)'] += 1        # neither the buffers nor the packets hold it (no state of the 58)
                continue
            (view, own), proj, dt = D.picture_camera(data), D._rows(data['proj']), data.get('dt', 1.0)
            strips = [D.strip_vertices(st) for st in data['draws']['picture']]
            used: set[int] = set()
            for rec in data['draws']['tasks']:
                header = base64.b64decode(rec['header'])
                if 'ribbon' in rec and D.jitter_half(rec['ribbon']['flags']):
                    kind, cands = 'ribbon (jitter fitted)', _fitted(rec, view, dt, header, own, proj, strips, used,
                                                                     data['draws']['picture'])
                elif 'ribbon' in rec and D.held_head(rec['ribbon']['flags'], rec['ribbon']['head']):
                    kind, cands = 'ribbon (held fitted)', _fitted(rec, view, dt, header, own, proj, strips, used,
                                                                   data['draws']['picture'], held=True)
                    if cands is None:                  # its 0x2000 from the spawn: the head reached slot 1 this frame
                        kind, cands = 'ribbon (held looking)', D.ribbon_candidates(rec, view, dt)
                elif 'ribbon' in rec:
                    kind, cands = 'ribbon', D.ribbon_candidates(rec, view, dt)
                elif 'trail' in rec:
                    kind, cands = 'trail', D.trail_candidates(rec, dt, view, D._rows(data['fx_camera']['view']))
                elif 'piece' in rec:
                    then = D.rewind_piece(rec, dt)
                    kind, cands = 'piece', None if then is None else [then]
                else:
                    continue
                if cands is None:
                    left[kind] += 1
                    continue
                hit = None
                for i, c in enumerate(cands):
                    if not c['records']:
                        if len(cands) == 1:
                            hit = (i, [])
                        continue
                    pts = D.projected(c, header, own, proj)
                    found = [_strip_of(pts[a:b], strips, used) for a, b in D.chunks(len(pts))]
                    matched = [k for k in found if k is not None]
                    if len(matched) == len(found):
                        hit = (i, matched)
                        break
                    if 'ribbon' in rec:
                        # the picture's strip holds the particles that died in this frame's step past the state's (the
                        # oldest last; 0102 / 198: one; 0102 / 759: one, its draw split in two chunks), whose records are
                        # gone
                        ks, gone = _strip_with_dead(pts, rec, strips, used, data['draws']['picture'])
                        if ks:
                            hit = (i, ks)
                            counts['ribbon strips with %d particle(s) died' % gone] += 1
                            break
                if hit is None and kind != 'piece' and not data['picture_view_exact']:
                    left[kind + ' (view implied)'] += 1
                    continue
                if hit is None:
                    self.fail('%s task 0x%x (%s, %d candidates)' % (path, rec['task'], kind, len(cands)))
                used.update(hit[1])
                checked[kind] += 1
                if len(cands) > 1:
                    counts['%s %d of %d' % (kind, hit[0], len(cands))] += 1
        print('rewinds = the picture\'s packets:', dict(checked), 'left:', dict(left), 'candidates taken:', dict(counts))
        self.assertGreater(sum(checked.values()), 0)

    @unittest.skipUnless(os.environ.get('SC3_DRAW_STATES'), 'set SC3_DRAW_STATES')
    def test_every_section_2_triangle_is_in_its_slot(self):
        n = 0
        for path in os.environ['SC3_DRAW_STATES'].split(','):
            state = os.path.splitext(path)[0] + '.p2s'
            state = state if os.path.exists(state) else os.path.join(os.path.dirname(path), 'st', os.path.basename(state))
            if not os.path.exists(state):
                continue
            ee = S.members(state)['eeMemory.bin']
            q = np.frombuffer(ee[:len(ee) // 16 * 16], '<u4').reshape(-1, 4)
            for table in D._ordering_tables(q):
                tris = D.section2_triangles(ee, table)
                n += len(tris)
                self.assertEqual([t for t in tris if t[0] != t[1]], [], path)
        print(f'section-2 triangles in their slots: {n}')

    @unittest.skipUnless(os.environ.get('SC3_DRAW_STATES'), 'set SC3_DRAW_STATES')
    def test_the_newest_sprite_packets_are_the_records(self):
        """Every shown sprite record (sprite_quads through the effects' camera) is one of the newest frame's sprite packets
        (picture_strips(newest)) and every such packet a record's: corners within the ftoi4 step, GS Z within 1, the colour
        bytes and UV equal, the alpha the header's (context 2).  The colours are x one of the frame's brightness words
        (brightness_words: 1 in every state but states_flash, where 1029's ramps run)."""
        checked = moved = 0
        for path in os.environ['SC3_DRAW_STATES'].split(','):
            with open(path) as f:
                data = json.load(f)
            ee = S.members(path[:-len('.json')] + '.p2s')['eeMemory.bin']
            packets = [st for st in some(D.picture_strips(ee, data['draws']['fx_set'], newest=True)) if st.get('sprite')]
            cam = data['fx_camera']
            vp, proj = D._rows(cam['view']) @ D._rows(cam['proj']), D._rows(cam['proj'])
            ctx = base64.b64decode(data['ctx'])
            focal = (D.f32(ctx, D.CTX_FOCAL), D.f32(ctx, D.CTX_ASPECT), D.f32(ctx, D.CTX_ASPECT + 4))
            ones = [D.COLOUR_ONE * w for w in D.brightness_words(ee)]
            pk = [D.strip_vertices(st) for st in packets]
            used: set[int] = set()
            for rec in data['draws']['tasks']:
                if rec['type'] not in D.WORLD_SPRITES:
                    continue
                header = base64.b64decode(rec['header'])
                for k, corners, uvs, col, depth in D.sprite_quads(rec, header, vp, proj, focal):
                    hit = next((i for i, st in enumerate(pk) if i not in used and all(
                        max(abs(c[0] - p[0][0]), abs(c[1] - p[0][1])) <= XY_STEP and abs(depth - p[0][2]) <= 1
                        and min(np.abs(np.floor(col * one) / D.COLOUR_ONE - p[2]).max() for one in ones) < 1.5 / D.COLOUR_ONE
                        for c, p in zip(corners, st))), None)
                    if hit is None and D.sprite_moved(rec, k, vp):
                        moved += 1                      # started anew after the frame's draws (a spark, 0202's drops)
                        continue
                    if hit is None:
                        self.fail('%s task 0x%x record %d' % (path, rec['task'], k))
                    used.add(hit)
                    checked += 1
            if not data['draws']['others']:             # a lens flare's sprites go out in the same packets
                self.assertEqual(len(used), len(pk), '%s: sprite packets without a record' % path)
        print('newest sprite packets = the records:', checked, 'started anew since:', moved)
        self.assertGreater(checked, 0)


    @unittest.skipUnless(os.environ.get('SC3_DRAW_STATES'), 'set SC3_DRAW_STATES')
    def test_the_mirrored_sprites_packets_are_their_records(self):
        """Every type-22 sprite (1018's flash: work/captures/states_flash) is one packet of the newest table: its 12 vertices where the
        record's corners, their middles and the centre lie (sprite_quads), the UV corners MIRROR_UV, one GS Z, the colour x the
        frame's brightness word (1029's ramp), the alpha too."""
        checked = 0
        for path in os.environ['SC3_DRAW_STATES'].split(','):
            with open(path) as f:
                data = json.load(f)
            ee = S.members(path[:-len('.json')] + '.p2s')['eeMemory.bin']
            draws, packets = D.mirrored_draws(ee), D.newest_mirrored(ee)
            ones = [D.COLOUR_ONE * w for w in D.brightness_words(ee)]
            cam = data['fx_camera']
            vp, proj = D._rows(cam['view']) @ D._rows(cam['proj']), D._rows(cam['proj'])
            ctx = base64.b64decode(data['ctx'])
            focal = (D.f32(ctx, D.CTX_FOCAL), D.f32(ctx, D.CTX_ASPECT), D.f32(ctx, D.CTX_ASPECT + 4))
            quads = [q for rec in draws for q in D.sprite_quads(rec, base64.b64decode(rec['header']), vp, proj, focal)]
            self.assertEqual(len(quads), len(packets), path)
            for _, corners, uvs, col, depth in quads:
                tl, tr, bl, br = (np.array(c) for c in corners)
                centre, ex, ey = (tl + br) / 2, (tr - tl) / 2, (bl - tl) / 2
                want = [(*(centre + x * ex + y * ey), *uvs[k]) for (x, y), k in zip(D.MIRROR_PLACES, D.MIRROR_UV)]
                hit = next((p for p in packets if all(max(abs(a - b) for a, b in zip(w[:2], v[:2])) <= MIRROR_STEP
                                                      for w, v in zip(want, p['verts']))), None)
                self.assertIsNotNone(hit, '%s: no packet at %s' % (path, centre))
                packets.remove(hit)
                self.assertTrue(np.allclose([w[2:] for w in want], [v[3:5] for v in hit['verts']], atol=1e-6))
                self.assertTrue(all(abs(v[2] - depth) <= 1 for v in hit['verts']), (depth, hit['verts'][0]))
                self.assertEqual([v[5] for v in hit['verts']], [k in (6, 7) for k in range(12)])
                r, g, b, a = hit['colour']
                self.assertTrue(r == g == b and np.array_equal(col[:3], [1, 1, 1]), hit['colour'])        # 1018's white
                self.assertTrue(any(abs(r - one) <= 1 and abs(a - col[3] * one) <= 1 for one in ones), (col, hit['colour'], ones))
                self.assertEqual(hit['alpha'], D.ADD_ALPHA)
                checked += 1
        print('mirrored sprites = their records:', checked)


def _ribbon_block(rec: dict) -> int:
    """The vertices of one particle's strip in a ribbon draw."""
    return 2 * (D.RIBBON_SEGS * (rec['ribbon']['k'] + 1) + 2)


def _draws(strips: list[list[tuple]], used: set[int], picture: list[dict]) -> list[tuple[list[int], list[tuple]]]:
    """The picture's unused chunks as the draws they were cut from (D.chunks): (the chunk indices, the draw's vertices); a
    chunk of CHUNK vertices also with each unused chunk of its texture that starts with its last two vertices, on to the
    draw's last."""
    out = []

    def grow(ks: list[int], vs: list[tuple]) -> None:
        out.append((ks, vs))
        if len(strips[ks[-1]]) != D.CHUNK:
            return
        for j, st in enumerate(strips):
            if (j not in used and j not in ks and picture[j]['texture'] == picture[ks[0]]['texture'] and len(st) > 2
                    and all(np.array_equal(a[0], b[0]) and np.array_equal(a[2], b[2]) for a, b in zip(st[:2], vs[-2:]))):
                grow(ks + [j], vs + st[2:])

    for k, st in enumerate(strips):
        if k not in used:
            grow([k], st)
    return out


PLACEMENTS_MAX = 4096                      # placements _fitted tries on one draw before it gives up loudly (the states' draws have
                                           # at most one particle that died: C(m, 1))


def _placements(st: list[tuple], n: int, block: int) -> collections.abc.Iterator[list[tuple]]:
    """The particle strips (`block` vertices each) of a picture draw `st` that `n` vertices of the state's particles can
    be, in their order, the others the particles that died in this frame's step (anywhere in the array's list: each
    draws its own life), joined, one at a time; none when the draw is no whole number of strips or has fewer.  More than
    PLACEMENTS_MAX of them fail (AssertionError) instead of running on."""
    if len(st) % block or n % block or len(st) < n:
        return
    m, k = len(st) // block, n // block
    if math.comb(m, k) > PLACEMENTS_MAX:
        raise AssertionError('%d placements of %d particle strips among %d' % (math.comb(m, k), k, m))
    for combo in itertools.combinations(range(m), k):
        yield [v for c in combo for v in st[c * block:(c + 1) * block]]


def _strip_with_dead(pts: list[tuple], rec: dict, strips: list[list[tuple]], used: set[int],
                     picture: list[dict]) -> tuple[list[int], int]:
    """(the unused picture chunks of the draw (_draws) whose particle strips hold `pts`'s (_strip_of, strip by strip) in
    their order and whole others, the particles that died this frame, how many others), ([], 0) without one.  Each strip
    is compared on its own, so the first strip of the draw that matches each of `pts`'s in turn finds a placement when
    there is one (a subsequence), in one pass."""
    block = _ribbon_block(rec)
    if len(pts) % block:
        return [], 0
    mine = [pts[i:i + block] for i in range(0, len(pts), block)]
    for ks, st in _draws(strips, used, picture):
        if len(st) <= len(pts) or len(st) % block:
            continue
        theirs = [st[j:j + block] for j in range(0, len(st), block)]
        j = 0
        for p in mine:
            while j < len(theirs) and _strip_of(p, [theirs[j]], set()) != 0:
                j += 1
            if j == len(theirs):
                break
            j += 1
        else:
            return ks, len(theirs) - len(mine)
    return [], 0


def _fitted(rec: dict, view: np.ndarray, dt: float, header: bytes, vp: np.ndarray, proj: np.ndarray, strips: list[list[tuple]],
            used: set[int], picture: list[dict], held: bool = False) -> list[dict] | None:
    """A jittered ribbon's frame before fitted on each unused picture draw of its texture (_draws) on every placement of
    its particles among the draw's strips (_placements) (D.ribbon_fit; the first that fits within the cube and is that
    placement, _strip_of), or with `held` a held one's (D.held_fit; within HELD_RATIO), as a list of one; None when the
    rewind cannot be had or none fits."""
    base = (D.rewind_ribbon(rec, view, dt, tail=1.0) if held else
            D.rewind_ribbon(rec, view, dt, (0.0, 0.0, 0.0), oldest=D.oldest_guess(rec, dt)))
    if base is None:
        return None
    fit_on = D.held_fit if held else D.ribbon_fit
    n = len(base64.b64decode(base['records'])) // D.VERTEX
    for ks, st in _draws(strips, used, picture):
        if picture[ks[0]]['texture'] != rec['texture']:
            continue
        for sub in _placements(st, n, _ribbon_block(rec)):
            fit = fit_on(rec, view, dt, header, vp, proj, sub)
            if fit is not None and _strip_of(D.projected(fit, header, vp, proj), [sub], set()) == 0:
                return [fit]
    return None


def _strip_of(pts: list[tuple], strips: list[list[tuple]], used: set[int]) -> int | None:
    """The index of the unused picture chunk `pts` (projected's vertices) is: the same ADC per vertex and, where drawn, frame
    x / y within the ftoi4 step, GS Z within 1 and the colour bytes within 1."""
    for k, st in enumerate(strips):
        if k in used or len(st) != len(pts):
            continue
        ok = True
        for (q, _, col, adc), (xyz, _, rgba, padc) in zip(pts, st):
            if adc != padc:
                ok = False
            elif not adc and (q is None or max(abs(q[0] - xyz[0]), abs(q[1] - xyz[1])) > XY_STEP or abs(q[2] - xyz[2]) > 1
                              or np.abs(np.clip(np.floor(col * D.COLOUR_ONE), 0, 255) / D.COLOUR_ONE - rgba).max() > 1.5 / D.COLOUR_ONE):
                ok = False
            if not ok:
                break
        if ok:
            return k
    return None


XY_STEP = 1 / D.XY_FRACTION + 1e-3      # ftoi4 truncates to 1/16 pixel
MIRROR_STEP = 0.1                       # and the EE's sine polynomial (FUN_00100ae0) at half sizes up to 275 pixels


class Rewind(unittest.TestCase):
    def test_channel_back_undoes_the_step(self):
        for v, r, b0, b1, wrap, bounce in ((0.3, 0.14, 0.0, 0.9999, False, False), (0.95, 0.1, 0.0, 1.0, True, False),
                                           (0.05, -0.1, 0.0, 1.0, True, False), (0.95, 0.1, 0.0, 1.0, False, True),
                                           (0.05, -0.1, 0.0, 1.0, False, True), (1.0, 0.02, 1.3, 1.0, False, False)):
            x, rn = channel_step(v, r, b0, b1, wrap, bounce, 1.0)
            self.assertAlmostEqual(D.channel_back(x, rn, b0, b1, wrap, bounce, 1.0), v, places=6, msg=(v, r, wrap, bounce))

OT_NEW, OT_PICTURE = 0x700000, 0x730000          # the two ordering tables (OT_SLOTS slots of 16 bytes each, apart)


def ordering_table(ee: bytearray, base: int) -> None:
    """A reset ordering table: every slot a DMA next of no data to the one after it."""
    for k in range(D.OT_SLOTS):
        struct.pack_into('<IIII', ee, base + 16 * k, D.DMA_NEXT << 28, base + 16 * (k + 1), 0, 0)


def pk_vertex(x: float, y: float, z: int, adc: bool = False, st: tuple = (0.5, 0.5), w: float = 2.0,
              rgba: tuple = (128, 128, 128, 128)) -> bytes:
    """One PACKED vertex as FUN_00113388 writes it: (s / w, t / w, 1 / w), the colour bytes, ftoi4 x / y, Z << 4, ADC."""
    v = bytearray(D.PK_VERTEX)
    struct.pack_into('<3f', v, D.PK_ST, st[0] / w, st[1] / w, 1 / w)
    struct.pack_into('<4I', v, D.PK_RGBA, *rgba)
    struct.pack_into('<4I', v, D.PK_XYZ, int((x + D.XY_OFFSET[0]) * 16), int((y + D.XY_OFFSET[1]) * 16), z << 4,
                     D.ADC_BIT if adc else 0)
    return bytes(v)


def chunk(ee: bytearray, at: int, link: int, verts: list[bytes], prim: int = 0x25c, ref: int | None = None,
          inline: bytes | None = None, alpha: int = D.ADD_ALPHA) -> int:
    """FUN_00113388's packet of one chunk at `at`, its DMA next to `link`: the texture's registers (a DMA ref to the
    descriptor `ref`, or the descriptor `inline` in a DMA cnt), DMA cnt 3 [A+D ALPHA_2, UV], DMA next [PACKED]; returns the
    PACKED tag's address."""
    p = at
    if ref is not None:
        struct.pack_into('<IIII', ee, p, D.DMA_REF << 28 | 4, ref, 0, 0)
        p += 16
    elif inline is None:
        raise ValueError('a chunk takes its descriptor by `ref` or `inline`')
    else:
        struct.pack_into('<IIII', ee, p, D.DMA_CNT << 28 | len(inline) // 16, 0, 0, 0)
        ee[p + 16:p + 16 + len(inline)] = inline
        p += 16 + len(inline)
    struct.pack_into('<IIII', ee, p, D.CNT3, 0, 0, 0)
    struct.pack_into('<IIII', ee, p + 16, *D.AD_TAG, 0)
    struct.pack_into('<QQQQ', ee, p + 32, alpha, D.R_ALPHA_2, 0, D.R_UV)
    n = len(verts)
    struct.pack_into('<IIII', ee, p + 64, D.DMA_NEXT << 28 | (1 + 3 * n), link, 0, 0)
    struct.pack_into('<IIII', ee, p + 80, n | 0x8000, 0x30004000 | prim << 15, D.PACKED_REGS, 0)
    ee[p + 96:p + 96 + n * D.PK_VERTEX] = b''.join(verts)
    return p + 80


def sprite_packet(ee: bytearray, at: int, link: int, corners: collections.abc.Sequence[tuple[int, int, float, float]], ref: int,
                  prim: int = 0x254, alpha: int = D.ADD_ALPHA, rgba: tuple[int, int, int, int] = (128, 64, 32, 128)) -> int:
    """FUN_00110d30's packet of one sprite at `at`, its DMA next to `link`: a DMA ref to the descriptor `ref`, DMA next
    [PACKED NREG 12: NOP, NOP, A+D ALPHA_2, RGBAQ, (ST, XYZF2) x 4], `corners` (ftoi4 x, y, s, t); returns the tag's address."""
    struct.pack_into('<IIII', ee, at, D.DMA_REF << 28 | 4, ref, 0, 0)
    struct.pack_into('<IIII', ee, at + 16, D.DMA_NEXT << 28 | D.SPRITE_QWC, link, 0, 0)
    tag = at + 32
    struct.pack_into('<IIII', ee, tag, 1 | 0x8000, D.SPRITE_NREG << 28 | 0x4000 | prim << 15, *D.SPRITE_REGS)
    struct.pack_into('<QQ', ee, tag + 16 * D.SP_ALPHA, alpha, D.R_ALPHA_2)
    struct.pack_into('<4I', ee, tag + 16 * D.SP_RGBA, *rgba)
    for c, (x, y, u, v) in enumerate(corners):
        struct.pack_into('<3f', ee, tag + 16 * (D.SP_FIRST + 2 * c), u, v, 1.0)
        struct.pack_into('<4I', ee, tag + 16 * (D.SP_FIRST + 2 * c + 1), x, y, 0x123450, 0)
    return tag


class DeadParticles(unittest.TestCase):
    """The strips of a ribbon draw that held particles which died this frame (_strip_with_dead, _placements).  Regression:
    every placement was listed before the first was tried (C(m, k) lists), so a draw of many particles with a few dead would
    not end."""

    REC = {'ribbon': {'k': 0}, 'texture': 1}

    def strip(self, x: float) -> tuple[list[tuple], list[tuple]]:
        """One particle's strip: drawn vertices at frame x .. x + n - 1, colour 0.5."""
        col = np.full(4, 0.5)
        rgba = np.clip(np.floor(col * D.COLOUR_ONE), 0, 255) / D.COLOUR_ONE
        return [((x + i, 10.0, 100.0), None, col, False) for i in range(_ribbon_block(self.REC))], \
            [(np.array([x + i, 10.0, 100.0]), None, rgba, False) for i in range(_ribbon_block(self.REC))]

    def test_the_living_particles_keep_their_order_around_the_dead(self):
        mine = [self.strip(100.0 * i) for i in range(30)]
        pts = [v for p, _ in mine for v in p]
        dead = [self.strip(5000.0 + 100.0 * i)[1] for i in range(12)]
        drawn = [v for _, q in mine[:7] for v in q] + [v for d in dead[:5] for v in d] + \
            [v for _, q in mine[7:20] for v in q] + [v for d in dead[5:] for v in d] + [v for _, q in mine[20:] for v in q]
        self.assertEqual(_strip_with_dead(pts, self.REC, [drawn], set(), [{'texture': 1}]), ([0], 12))
        # the same particles in another order are no placement
        swapped = [v for _, q in mine[1:] for v in q] + [v for _, q in mine[:1] for v in q] + [v for d in dead for v in d]
        self.assertEqual(_strip_with_dead(pts, self.REC, [swapped], set(), [{'texture': 1}]), ([], 0))

    def test_too_many_placements_fail_instead_of_running_on(self):
        st = [v for i in range(20) for v in self.strip(100.0 * i)[1]]
        block = _ribbon_block(self.REC)
        self.assertEqual(len(list(_placements(st, 19 * block, block))), 20)
        with self.assertRaises(AssertionError):
            next(_placements(st, 10 * block, block))


class PictureCamera(unittest.TestCase):
    """The picture's view (draw_records.picture_view).  Regression: the picture's strips went through the context's view
    word, which in five of the eighteen states already holds the next frame's view (every strip 0.5 .. 2.3 px off)."""

    PROJ = np.array([[-679.448, 0, 0, 0], [0, -634.15137, 0, 0], [2048, 2048, -132.60104, 1], [0, 0, 1336010.25, 0]], '<f4')

    def view(self, turn: float, eye: tuple[float, float, float]) -> np.ndarray:
        c, s = math.cos(turn), math.sin(turn)
        v = np.array([[c, 0, -s, 0], [0, 1, 0, 0], [s, 0, c, 0], [0, 0, 0, 1]], np.float64)
        v[3, :3] = -np.asarray(eye) @ v[:3, :3]
        return v.astype('<f4')

    def test_vu_product_truncates_each_step(self):
        m, p = np.eye(4, dtype='<f4'), np.eye(4, dtype='<f4')
        m[0, 0], p[0, 0] = np.float32(0.1), 3.0
        # 0.1f x 3 = 0.3000000045: the nearest float32 above it, toward zero the one below
        want = np.nextafter(np.float32(0.3), np.float32(0))
        self.assertEqual(D.vu_product(m, p)[0, 0], want)
        self.assertEqual(np.float32(float(np.float32(0.1)) * 3.0), np.float32(0.3))

    def test_the_picture_view_is_the_one_its_viewproj_was_made_of(self):
        pic, nxt = self.view(0.3, (1.0, 1.2, -6.0)), self.view(0.31, (1.05, 1.2, -6.1))
        vp = D.vu_product(pic, self.PROJ)
        got, exact = D.picture_view(pic.tobytes(), self.PROJ.tobytes(), vp.tobytes())
        self.assertTrue(exact)
        self.assertEqual(got, pic.tobytes())
        # the view word already the next frame's: the view the view-projection implies, close but not bit for bit
        got, exact = D.picture_view(nxt.tobytes(), self.PROJ.tobytes(), vp.tobytes())
        self.assertFalse(exact)
        self.assertLess(np.abs(np.frombuffer(got, '<f4').reshape(4, 4) - pic).max(), 1e-4)

    def test_a_buffers_second_view_gives_the_pictures_rotation(self):
        """Regression: the five states whose view word is the next frame's took the float64 inverse (not bit for bit, their
        15 ribbons counted unchecked); a buffer's +0x80 view keeps the picture's rotation rows, and the translation row is
        the view-projection's own up to float32 steps that change nothing."""
        pic, nxt = self.view(0.3, (1.0, 1.2, -6.0)), self.view(0.31, (1.05, 1.2, -6.1))
        vp = D.vu_product(pic, self.PROJ)
        second = pic.copy()
        second[3] = (0.5, -2.0, 7.0, 1.0)                  # +0x80: the rotation rows only
        got, exact = D.picture_view(nxt.tobytes(), self.PROJ.tobytes(), vp.tobytes(), [nxt.tobytes(), second.tobytes()])
        self.assertTrue(exact)
        v = np.frombuffer(got, '<f4').reshape(4, 4)
        self.assertEqual(v[:3].tobytes(), pic[:3].tobytes())
        self.assertEqual(D.vu_product(v, self.PROJ).tobytes(), vp.tobytes())
        self.assertLess(np.abs(v[3] - pic[3]).max(), 1e-5)
        # a rotation that is not the picture's (the next frame's) is passed over: the implied view, not exact
        got, exact = D.picture_view(nxt.tobytes(), self.PROJ.tobytes(), vp.tobytes(), [nxt.tobytes()])
        self.assertFalse(exact)


class PictureStrips(unittest.TestCase):
    """FUN_00113388's packets of the picture's frame: the chunks built for the reset ordering table (draw_records.picture_strips)."""

    def test_the_reset_tables_chunks_are_the_pictures(self):
        ee = memory()
        ordering_table(ee, OT_NEW)
        ordering_table(ee, OT_PICTURE)
        tri = [pk_vertex(0, 0, 100), pk_vertex(10, 0, 100), pk_vertex(0, 10, 100)]
        # the newest frame: slot 5 holds its packet, which ends in slot 6
        chunk(ee, 0x680000, OT_NEW + 16 * 6, tri, ref=BLOCK)
        struct.pack_into('<I', ee, OT_NEW + 16 * 5 + 4, 0x680000)
        # the picture's frame (its table reset since): one chunk ends in slot 9, one behind it in the same slot, a third in
        # context 1 (no effect texture), and another builder's strip without the ALPHA_2 / UV prologue
        chunk(ee, 0x690000, OT_PICTURE + 16 * 9, tri, ref=BLOCK + D.DESC)
        copy = bytearray(descriptor(0x13, 0x100 + 3 * D.CLUT8_STEP, 0x40))      # sprite 1's, palette 3
        chunk(ee, 0x691000, 0x690000, tri + [pk_vertex(10, 10, 100)], inline=bytes(copy), alpha=0x44)
        chunk(ee, 0x692000, OT_PICTURE + 16 * 3, tri, prim=0x5c, ref=BLOCK)
        other = chunk(ee, 0x693000, OT_PICTURE + 16 * 3, tri, ref=BLOCK)
        struct.pack_into('<I', ee, other - 0x20 - 16, 0x67)                    # its A+D not ALPHA_2 / UV
        struct.pack_into('<I', ee, other - 0x20 - 8, 0x42)
        got = some(D.picture_strips(bytes(ee), SET))
        self.assertEqual([(s['texture'], s['alpha'], s['prim'], len(base64.b64decode(s['verts'])) // D.PK_VERTEX) for s in got],
                         [(['fx', 2, 0], D.ADD_ALPHA, 0x25c, 3), (['fx', 1, 3], 0x44, 0x25c, 4), (None, D.ADD_ALPHA, 0x5c, 3)])
        # the glare's descriptors are matched by their registers
        g = D.GLARE_DESC + D.DESC
        ee[g:g + D.DESC] = descriptor(0x14, 0x300, 0x2000)
        self.assertEqual(D.packet_texture(bytes(ee), SET, {D.R_TEX1_2: TEX1, D.R_TEX0_2: 0x2000 | 0x14 << D.PSM_SHIFT
                                                            | 0x300 << D.CBP_SHIFT, D.R_CLAMP_2: CLAMP}), ['glare', 2, 0])
        # without one linked and one reset table there is no picture frame to tell
        struct.pack_into('<I', ee, OT_NEW + 16 * 5 + 4, OT_NEW + 16 * 6)
        self.assertIsNone(D.picture_strips(bytes(ee), SET))
        self.assertIsNone(D.picture_strips(bytes(memory()), SET))

    def test_the_newest_tables_clipped_strips_lines_and_discs(self):
        ee = memory()
        ordering_table(ee, OT_NEW)
        at = 0x680000                               # FUN_00113f40's: a ref to the texture, the ALPHA_2 alone, four vertices, two killed
        struct.pack_into('<IIQ', ee, at, D.DMA_REF << 28 | 4, BLOCK, 0)
        struct.pack_into('<IIQ', ee, at + 0x10, D.CNT2, 0, 0)
        struct.pack_into('<IIQ', ee, at + 0x20, 1, 0x10000000, 0xe)
        struct.pack_into('<QQ', ee, at + 0x30, 0x42, D.R_ALPHA_2)
        struct.pack_into('<IIQ', ee, at + 0x40, D.DMA_NEXT << 28 | 13, OT_NEW + 16 * 6, 0)
        struct.pack_into('<IIQ', ee, at + 0x50, 4, 3 << 28 | 0x25d << 15, D.PACKED_REGS)
        for k, killed in enumerate((0, 0, 0, 1)):
            struct.pack_into('<I', ee, at + 0x60 + 0x30 * k + 0x2c, D.ADC_BIT * killed)
        struct.pack_into('<I', ee, OT_NEW + 16 * 5 + 4, at)
        line = 0x690000                             # FUN_00121d50's
        struct.pack_into('<IIQ', ee, line, D.DMA_NEXT << 28 | 6, OT_NEW + 16 * 9, 0)
        struct.pack_into('<QQ', ee, line + 0x10, *D.LINE_TAG)
        struct.pack_into('<QQ', ee, line + 0x20, 0x44, D.R_ALPHA_2)
        struct.pack_into('<4I', ee, line + 0x30, 255, 255, 255, 98)
        struct.pack_into('<4I', ee, line + 0x40, 0x7000, 0x7800, 1, 0)
        struct.pack_into('<4I', ee, line + 0x50, 0, 127, 255, 0)
        struct.pack_into('<4I', ee, line + 0x60, 0x7010, 0x7820, 1, 0)
        struct.pack_into('<I', ee, OT_NEW + 16 * 8 + 4, line)
        ee[0x6a0000:0x6a0070] = ee[line:line + 0x70]                                     # an older frame's, linked no more
        disc = 0x6b0000                             # FUN_00123a98's: the centre, a tag, thirteen vertices of the rim
        struct.pack_into('<IIQ', ee, disc, D.DMA_NEXT << 28 | 0x1f, OT_NEW + 16 * 11, 0)
        struct.pack_into('<QQ', ee, disc + 0x10, *D.DISC_TAG)
        struct.pack_into('<QQ', ee, disc + 0x20, 0x49, D.R_ALPHA_2)
        struct.pack_into('<8I', ee, disc + 0x30, 255, 255, 255, 0, 0x7000, 0x7800, 1, 0)
        struct.pack_into('<QQ', ee, disc + 0x50, 0x200000000000800d, 0x41)
        for k in range(D.DISC_RIM):
            struct.pack_into('<8I', ee, disc + 0x60 + 0x20 * k, 255, 255, 255, 48, 0x7000 + 16 * k, 0x7800, 1, 0)
        struct.pack_into('<I', ee, OT_NEW + 16 * 10 + 4, disc)
        self.assertEqual(D.newest_clipped(bytes(ee), SET), [dict(slot=5, prim=0x25d, alpha=0x42, texture=['fx', 1, 0], triangles=1)])
        x, y = D.XY_OFFSET
        self.assertEqual(D.newest_lines(bytes(ee)), [dict(slot=8, alpha=0x44, ends=[
            [0x700 - x, 0x780 - y, [255, 255, 255, 98]], [0x701 - x, 0x782 - y, [0, 127, 255, 0]]])])
        self.assertEqual(D.newest_discs(bytes(ee)), [dict(slot=10, alpha=0x49, points=[
            [0x700 - x, 0x780 - y, [255, 255, 255, 0]], *([0x700 + k - x, 0x780 - y, [255, 255, 255, 48]] for k in range(13))])])
        self.assertEqual((D.newest_clipped(bytes(memory()), SET), D.newest_lines(bytes(memory())), D.newest_discs(bytes(memory()))),
                         ([], [], []))

    def test_a_ring_point_never_written_is_not_a_nan(self):
        ee = struct.pack('<8f', 1.0, 2.0, 3.0, 0.0, math.nan, 5.0, math.inf, 0.0)
        self.assertEqual([D.ring_point(ee, 0), D.ring_point(ee, 16)], [[1.0, 2.0, 3.0], [0.0, 0.0, 0.0]])

    def test_the_brightness_words_are_the_running_ramps(self):
        """1029's ramps: one that waits writes nothing, one under way the value before its last step, one at its end 0.2 on."""
        ee = bytearray(0x800000)
        manager, base = D.sprite_addrs('B03')['manager'], 0x600000
        struct.pack_into('<I', ee, manager, 0x500000)
        with mock.patch.object(D, 'pool_base', lambda m: base):
            self.assertEqual(D.brightness_words(bytes(ee)), [1.0])
            for slot, (x, delay) in enumerate(((0.0, 12.0), (0.5, 0.0), (0.0, 0.0))):
                t = base + slot * D.TASK_SIZE
                struct.pack_into('<I5f', ee, t + D.RAMP_VTAB, D.RAMP_METHODS, 1.0, 0.2, x, 0.125, delay)
            self.assertEqual([round(w, 6) for w in D.brightness_words(bytes(ee))], [0.7, 1.0])
            struct.pack_into('<f', ee, base + D.RAMP_AT, 1.0)
            struct.pack_into('<f', ee, base + D.RAMP_DELAY, 0.0)
            self.assertEqual([round(w, 6) for w in D.brightness_words(bytes(ee))], [0.2, 0.3, 0.7, 1.0])

    def test_the_newest_mirrored_sprites_are_read_with_their_twelve_vertices(self):
        """FUN_001167e0's packet: its slot, blend, colour and vertices; one whose tag no slot of the linked table leads to is left out."""
        ee = memory()
        ordering_table(ee, OT_NEW)
        x, y = D.XY_OFFSET
        for at, linked in ((0x680000, True), (0x681000, False)):
            tag = at + 0x60
            struct.pack_into('<2I', ee, at, D.DMA_NEXT << 28, OT_NEW + 16 * 6)
            struct.pack_into('<2Q', ee, tag + 16 * D.MR_ALPHA, D.ADD_ALPHA, D.R_ALPHA_2)
            struct.pack_into('<4I', ee, tag + 16 * D.MR_RGBA, 128, 128, 128, 64)
            struct.pack_into('<2Q', ee, tag, *D.MIRROR_TAG)
            for k, (px, py) in enumerate(D.MIRROR_PLACES):
                struct.pack_into('<4f', ee, tag + 16 + 32 * k, 0.25 * D.MIRROR_UV[k], 0.5, 0.5, 0)
                struct.pack_into('<4I', ee, tag + 32 + 32 * k, 16 * (0x780 + 4 * px), 16 * (0x790 + 2 * py), 0x1234 << 4,
                                 D.ADC_BIT if k in (6, 7) else 0)
            if linked:
                struct.pack_into('<I', ee, OT_NEW + 16 * 5 + 4, at)
        self.assertEqual(D.newest_mirrored(bytes(ee)), [dict(slot=5, alpha=D.ADD_ALPHA, colour=[128, 128, 128, 64], verts=[
            [0x780 + 4 * px - x, 0x790 + 2 * py - y, 0x1234, 0.5 * uv, 1.0, k in (6, 7)]
            for k, ((px, py), uv) in enumerate(zip(D.MIRROR_PLACES, D.MIRROR_UV))])])
        self.assertEqual(D.newest_mirrored(bytes(memory())), [])

    def test_the_reset_tables_sprites_are_the_pictures(self):
        ee = memory()
        ordering_table(ee, OT_NEW)
        ordering_table(ee, OT_PICTURE)
        quad = [(0x7c00, 0x7d00, 0, 0), (0x7d00, 0x7d00, 1, 0), (0x7c00, 0x7e00, 0, 1), (0x7d00, 0x7e00, 1, 1)]
        tag = sprite_packet(ee, 0x680000, OT_NEW + 16 * 6, quad, BLOCK)          # the newest frame's
        struct.pack_into('<I', ee, OT_NEW + 16 * 5 + 4, tag - 16)
        sprite_packet(ee, 0x690000, OT_PICTURE + 16 * 9, quad, BLOCK + D.DESC)
        # context 1: the stage's descriptor sets ALPHA_1 (the packet's ALPHA_2 is not its blend)
        stage = 0x6a0000
        struct.pack_into('<IIII', ee, stage, 0x8004, 0x10000000, D.AD_TAG[2], 0)
        struct.pack_into('<QQQQQQQQ', ee, stage + 16, TEX1, D.R_TEX1_1, 0x44, D.R_ALPHA_1, 0x2000, D.R_TEX0_1, CLAMP, D.R_CLAMP_1)
        sprite_packet(ee, 0x691000, 0x690000, quad, stage, prim=0x54, rgba=(10, 20, 30, 40))
        got = some(D.picture_strips(bytes(ee), SET))
        self.assertEqual([(s['texture'], s['alpha'], s['prim'], s.get('sprite')) for s in got],
                         [(['fx', 2, 0], D.ADD_ALPHA, 0x254, True), (None, 0x44, 0x54, True)])
        pts = D.strip_vertices(got[1])
        self.assertEqual([p[0][:2] for p in pts], [(x / 16 - D.XY_OFFSET[0], y / 16 - D.XY_OFFSET[1]) for x, y, _, _ in quad])
        self.assertEqual([p[1] for p in pts], [(u, v) for _, _, u, v in quad])
        for p in pts:                                                           # the one colour on every corner
            self.assertEqual(list(p[2] * D.COLOUR_ONE), [10, 20, 30, 40])
            self.assertEqual((p[0][2], p[3]), (0x12345, False))

    def test_the_stage_files_descriptors_are_the_dusts_textures(self):
        """Context 1 refers to a descriptor of the stage file's texture pack (stage_file, B03 0x4196b8 = A10 DAT_00419cb8:
        the model blob, its header words absolute) and so does a record's header: ['stage', offset in the blob, 0].
        Regression: those draws (the floor dust's smoke and triangles, 52 of 67 records in a state) were untextured."""
        ee = memory()
        base = 0x780000                                                     # past the ordering tables
        stage_model(ee, base, pack=0x100, footer=0x800)
        sf = D.stage_file(bytes(ee))
        self.assertEqual(sf, dict(base=base, pack=0x100, footer=0x800, stamp=b64(STAMP)))
        self.assertEqual(D.stage_texture(sf, base + 0x140), ['stage', 0x140, 0])
        for tex in (base + 0xf0, base + 0x800, None):                     # before the pack, the footer, no reference
            self.assertIsNone(D.stage_texture(sf, tex))
        self.assertIsNone(D.stage_texture(None, base + 0x140))
        # a context-1 sprite packet referring to it, and a draw header whose descriptor it is (+0x1c 1: a descriptor)
        ordering_table(ee, OT_NEW)
        ordering_table(ee, OT_PICTURE)
        quad = [(0x7c00, 0x7d00, 0, 0), (0x7d00, 0x7d00, 1, 0), (0x7c00, 0x7e00, 0, 1), (0x7d00, 0x7e00, 1, 1)]
        tag = sprite_packet(ee, 0x680000, OT_NEW + 16 * 6, quad, BLOCK)
        struct.pack_into('<I', ee, OT_NEW + 16 * 5 + 4, tag - 16)
        desc = base + 0x140
        struct.pack_into('<IIII', ee, desc, 0x8004, 0x10000000, D.AD_TAG[2], 0)
        struct.pack_into('<QQQQQQQQ', ee, desc + 16, TEX1, D.R_TEX1_1, 0x44, D.R_ALPHA_1, 0x2000, D.R_TEX0_1, CLAMP, D.R_CLAMP_1)
        sprite_packet(ee, 0x690000, OT_PICTURE + 16 * 9, quad, desc, prim=0x54)
        got = some(D.picture_strips(bytes(ee), SET))
        self.assertEqual([(s['texture'], s['alpha']) for s in got], [(['stage', 0x140, 0], 0x44)])
        # a sprite the next frame's packets wrote into (its A+D slot not ALPHA_2's) is not one; a chunk whose prologue they
        # overwrote (vertices where its DMA tag was) is `torn`: its texture unknown
        struct.pack_into('<Q', ee, 0x690000 + 32 + 16 * D.SP_ALPHA + 8, 0x0e)
        self.assertEqual(D.picture_strips(bytes(ee), SET), [])
        tri = [pk_vertex(0, 0, 100), pk_vertex(10, 0, 100), pk_vertex(0, 10, 100)]
        tag = chunk(ee, 0x6c0000, OT_PICTURE + 16 * 9, tri, prim=0x5c, ref=desc)
        self.assertEqual([(s['texture'], s.get('torn')) for s in some(D.picture_strips(bytes(ee), SET))], [(['stage', 0x140, 0], None)])
        ee[tag - 0x60:tag - 0x50] = pk_vertex(1, 2, 3)[:16]
        self.assertEqual([(s['texture'], s.get('torn')) for s in some(D.picture_strips(bytes(ee), SET))], [(None, True)])
        h = 0x6b0000
        ee[h:h + D.HEADER_SIZE] = header(1, desc, 0)
        self.assertEqual(D.texture(bytes(ee), h, SET, sf), ['stage', 0x140, 0])
        self.assertIsNone(D.texture(bytes(ee), h, SET))
        # no model blob behind the pointer: no stage file
        ee[base:base + 4] = b'\0\0\0\0'
        self.assertIsNone(D.stage_file(bytes(ee)))
        self.assertEqual(D.load_stage_pack('/nonexistent', None), {})

    def test_chunks_repeat_the_last_two(self):
        self.assertEqual(D.chunks(100), [(0, 100)])
        self.assertEqual(D.chunks(238), [(0, 156), (154, 238)])               # state 750's trail: 156 + 84
        self.assertEqual(D.chunks(312), [(0, 156), (154, 312)])
        self.assertEqual(D.chunks(313), [(0, 156), (154, 312), (310, 313)])


class Raster(unittest.TestCase):
    def test_strip_and_fan_kick_their_triangles(self):
        quad = [vertex(-0.5, 0.5, 5), vertex(0.5, 0.5, 5), vertex(-0.5, -0.5, 5), vertex(0.5, -0.5, 5)]
        _, change, counts = D.picture(state([triangles(quad, 0)]), {})
        self.assertEqual(counts['triangles'], 2)
        # the strip covers the square of +-0.5 at depth 5: +-60 pixels about the centre (320, 224)
        self.assertGreater(change[224, 320], 200)
        self.assertGreater(change[224 - 55, 320 - 55], 200)
        self.assertEqual(change[224 - 65, 320], 0)
        fan = [vertex(0, 0, 5), vertex(0.5, 0, 5), vertex(0, 0.5, 5), vertex(-0.5, 0, 5)]
        _, change, counts = D.picture(state([triangles(fan, 0x0d)]), {})   # +0xb 0x0d: PRIM 5, about vertex 0
        self.assertEqual(counts['triangles'], 2)
        self.assertGreater(change[224 - 20, 320], 200)
        self.assertEqual(change[224 + 20, 320], 0)

    def test_packets_draw_as_the_gs_got_them(self):
        quad = [pk_vertex(310, 214, 100), pk_vertex(330, 214, 100), pk_vertex(310, 234, 100), pk_vertex(330, 234, 100)]
        strip = dict(prim=0x25c, alpha=D.ADD_ALPHA, texture=None, verts=b64(b''.join(quad)))
        tg = D.Target(np.zeros((D.FRAME[1], D.FRAME[0], 3)), np.zeros((D.FRAME[1], D.FRAME[0])), None)
        self.assertEqual(D._packet_strip(strip, None, tg), (2, 0))
        self.assertEqual(int(np.count_nonzero(tg.change)), 400)                # 20 x 20 frame pixels about the centre
        self.assertEqual(tg.change[224, 320], 255.0)
        quad[3] = pk_vertex(330, 234, 100, adc=True)                             # ADC: no triangle ends at vertex 3
        strip['verts'] = b64(b''.join(quad))
        tg.change[:] = 0
        self.assertEqual(D._packet_strip(strip, None, tg), (1, 0))
        # back: the picture's packets in place of the type-9 records, which need them
        st = state([triangles([vertex(-0.5, -0.5, 5), vertex(0.5, -0.5, 5), vertex(-0.5, 0.5, 5)], 0)])
        with self.assertRaises(ValueError):
            D.picture(st, {}, back=True)
        st['draws']['picture'] = [strip]
        _, change, counts = D.picture(st, {}, back=True)
        self.assertEqual((counts['packets'], counts['triangles']), (1, 1))
        self.assertEqual(change[224 - 30, 320 - 30], 0)                        # the record's triangle is not drawn
        self.assertGreater(change[224 - 5, 320 - 5], 0)

    def test_vertices_the_next_frame_wrote_over_draw_nothing(self):
        """A chunk's vertex that is not what FUN_00113388 writes for a drawn one (drawn_vertex: ST's fourth word 0, Q = 1 / w
        of a w at least NEAR, colour words 0 .. 255, x / y below 0x10000, XYZF2's fourth word 0 or ADC) was written over by
        the next frame's packets; a triangle that holds one is lost, not drawn.  Regression: states_nt1's glare strips and
        fx 14 chunks drew triangles to such vertices (a DMA tag in XYZF2 at frame (-1728, -624), a GIF tag in ST: t / q =
        1.3e15), and _raster's integer cast of the UVs overflowed (RuntimeWarning, an error under -W error)."""
        pos = [(300, 100), (320, 100), (300, 120), (320, 120), (310, 130), (439.125, 157.0), (434.8125, 156.4375)]
        verts = bytearray(b''.join(pk_vertex(x, y, 100) for x, y in pos))
        self.assertTrue(all(D.drawn_vertex(bytes(verts), k) for k in range(len(pos))))
        # 607's words over vertex 57's XYZF2 and 58's ST and RGBAQ: DMA next QWC 2, GIF A+D NLOOP 1, A+D XYOFFSET_2
        struct.pack_into('<4I', verts, 4 * D.PK_VERTEX + D.PK_XYZ, D.DMA_NEXT << 28 | 2, 0x724b00, 0, 0)
        struct.pack_into('<4I', verts, 5 * D.PK_VERTEX + D.PK_ST, 0x8001, 0x10000000, D.AD_TAG[2], 0)
        struct.pack_into('<4I', verts, 5 * D.PK_VERTEX + D.PK_RGBA, 0x01006c00, 0x7200, 0x19, 0)
        self.assertEqual([D.drawn_vertex(bytes(verts), k) for k in range(len(pos))], [True] * 4 + [False] * 2 + [True])
        strip = dict(prim=0x25c, alpha=D.ADD_ALPHA, texture=['fx', 7, 0], verts=b64(bytes(verts)))
        tex = np.ones((64, 64, 4))
        tg = D.Target(np.zeros((D.FRAME[1], D.FRAME[0], 3)), np.zeros((D.FRAME[1], D.FRAME[0])), None)
        with warnings.catch_warnings():
            warnings.simplefilter('error')
            self.assertEqual(D._packet_strip(strip, tex, tg), (2, 3))          # (0, 1, 2), (1, 2, 3) of 5
        ys, xs = np.nonzero(tg.change)
        self.assertEqual((xs.min(), xs.max(), ys.min(), ys.max()), (300, 319, 100, 119))   # the intact square alone
        st = state([])
        st['draws']['picture'] = [strip]
        counts = D.picture(st, {'fx': {7: [tex]}}, back=True)[2]
        self.assertEqual((counts['triangles'], counts['lost']), (2, 3))
        # each word that tells: ST's fourth word, a Q of a w below NEAR or not a normal float, a colour word, x or y outside
        # the guard band, XYZF2's fourth word not 0 or ADC; Q = 1 / NEAR (w = NEAR) is drawn
        for o, fmt, value, ok in ((D.PK_ST + 12, '<I', 1, False), (D.PK_ST + 8, '<f', 1 / 0.079, False),
                                  (D.PK_ST + 8, '<f', 1 / D.NEAR, True), (D.PK_ST + 8, '<I', 0x3b, False),
                                  (D.PK_ST + 8, '<f', 0.0, False), (D.PK_ST, '<f', math.inf, False),
                                  (D.PK_RGBA + 12, '<I', 0x100, False), (D.PK_RGBA + 12, '<I', 0xff, True),
                                  (D.PK_XYZ, '<I', 0x10000, False), (D.PK_XYZ + 4, '<I', 0xffff, True),
                                  (D.PK_XYZ + 8, '<I', 0xfffffff0, True), (D.PK_XYZ + 12, '<I', D.ADC_BIT, True),
                                  (D.PK_XYZ + 12, '<I', 0x51000004, False)):
            v = bytearray(pk_vertex(0, 0, 100))
            struct.pack_into(fmt, v, o, value)
            self.assertEqual(D.drawn_vertex(bytes(v), 0), ok, (hex(o), value))
        # a vertex FUN_00113388 kills (behind NEAR: the colour as floats) sets ADC on itself and the next two: it is in no
        # triangle the GS draws, nothing is lost
        killed = bytearray(pk_vertex(10, 0, 100, adc=True))
        struct.pack_into('<4f', killed, D.PK_RGBA, 42.24, 60.96, 128.0, 225.88)
        self.assertFalse(D.drawn_vertex(bytes(killed), 0))
        quad = [pk_vertex(310, 214, 100), bytes(killed), pk_vertex(310, 234, 100, adc=True), pk_vertex(330, 234, 100, adc=True),
                pk_vertex(310, 244, 100), pk_vertex(330, 244, 100)]
        strip['verts'] = b64(b''.join(quad))
        self.assertEqual(D._packet_strip(strip, tex, tg), (2, 0))

    def test_adc_and_the_guard_band_kill_triangles(self):
        far = vertex(40.0, 0.5, 5)                  # x' / w = 2048 - 600 * 8 < 0: outside the guard band
        strip = [vertex(-0.5, 0.5, 5), vertex(0.5, 0.5, 5), far, vertex(0.5, -0.5, 5), vertex(-0.5, -0.5, 5), vertex(0.5, -1, 5),
                 vertex(-0.5, -1, 5)]
        _, _, counts = D.picture(state([triangles(strip, 0)]), {})
        self.assertEqual(counts['triangles'], 2)   # the far vertex kills triangles 2, 3, 4 (every one it is part of)
        strip = [vertex(-0.5, 0.5, 5), vertex(0.5, 0.5, 5), vertex(-0.5, -0.5, 5, adc=1), vertex(0.5, -0.5, 5)]
        _, _, counts = D.picture(state([triangles(strip, 0)]), {})
        self.assertEqual(counts['triangles'], 1)   # its own ADC kills only that kick
        # a fan about a vertex outside it goes on from its third triangle, about the vertex wrapped in 16 bits: 4096 pixels off
        fan = triangles([vertex(18.0, 0, 5), vertex(0.5, 0, 5), vertex(0, 0.5, 5), vertex(-0.5, 0, 5)], 0x0d)
        _, change, counts = D.picture(state([fan]), {})
        self.assertEqual(counts['triangles'], 1)
        self.assertGreater(change[224 - 20, 320 + 100], 200)
        self.assertEqual(change[224 - 20, 320 - 100], 0)
        fan = triangles([vertex(0, 0, -5), vertex(0.5, 0, 5), vertex(0, 0.5, 5), vertex(-0.5, 0, 5)], 0x0d)
        self.assertEqual(D.picture(state([fan]), {})[2]['triangles'], 0)       # behind the eye the game computes no point

    def test_sprite_size_turn_and_colour(self):
        task = sprite(10)
        rec = bytearray(base64.b64decode(task['records']))
        add, change, counts = D.picture(state([task]), {})
        self.assertEqual(counts['sprites'], 1)
        # half sizes 0.1 x 0.05 at w = 10: 6 x 3 pixels about the centre, alpha 1/2 added white: 127.5
        self.assertAlmostEqual(add[224, 320, 0], 127.5, places=3)
        self.assertGreater(change[224, 325], 0)
        self.assertEqual(change[224, 327], 0)
        self.assertEqual(change[228, 320], 0)
        struct.pack_into('<f', rec, D.S_TURN, 0.25)                    # a quarter turn: 3 x 6
        task['records'] = b64(bytes(rec))
        _, change, _ = D.picture(state([task]), {})
        self.assertEqual(change[224, 325], 0)
        self.assertGreater(change[228, 320], 0)
        # the context's factors scale the turned offsets' screen x / y (0x111104; the game's 1.1 / 1.02667): x 2 on x
        # widens the quarter-turned 3 x 6 sprite to 6 x 6, not the unturned 6 x 3 to 12 x 3 turned
        _, change, _ = D.picture(state([task], (2.0, 1.0)), {})
        self.assertGreater(change[224, 325], 0)
        self.assertEqual(change[224, 327], 0)
        self.assertGreater(change[228, 320], 0)
        self.assertEqual(change[231, 320], 0)


class Depth(unittest.TestCase):
    def test_depth_picture_decodes_and_hides_the_effects_behind(self):
        import tempfile
        from PIL import Image
        im = np.zeros((D.FRAME[1], D.FRAME[0], 4), np.uint8)
        v = round(4.0 / D.DEPTH_RANGE * 0xffff)            # render_state.gd DEPTH_SHADER: w = 4 in 16 bits, R high, G low
        im[200:250, 300:340] = (v >> 8, v & 0xff, 255, 255)
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 'x_depth_1.png')
            Image.fromarray(im, 'RGBA').save(path)
            depth = D.load_depth(path)
        self.assertAlmostEqual(depth[220, 320], 4.0, places=3)
        self.assertTrue(np.isinf(depth[100, 100]))
        quad = lambda z: [vertex(-0.5, 0.5, z), vertex(0.5, 0.5, z), vertex(-0.5, -0.5, z), vertex(0.5, -0.5, z)]
        _, change, _ = D.picture(state([triangles(quad(5), 0)]), {}, depth)
        self.assertEqual(change[220, 320], 0)              # behind the fighter's w 4
        self.assertGreater(change[180, 320], 0)            # beside it
        _, change, _ = D.picture(state([triangles(quad(3), 0)]), {}, depth)
        self.assertGreater(change[220, 320], 0)            # in front of it
        h = header(1, 0x200000, 7, 4)
        h[D.H_BIASED] = 8
        struct.pack_into('<f', h, D.H_BIAS, 1.5)            # +0x1f: depth w - 1.5 = 3.5, in front
        task = dict(task=0, type=9, header=b64(bytes(h)), records=b64(b''.join(quad(5))), texture=None)
        _, change, _ = D.picture(state([task]), {}, depth)
        self.assertGreater(change[220, 320], 0)
        # without +0x1f the Z is scaled: 1.1 x z' / w at w 4.2 is in front of w 4, 0.9 at w 3.8 behind it
        _, change, _ = D.picture(state([triangles(quad(4.2), 0)]), {}, depth)
        self.assertEqual(change[220, 320], 0)
        _, change, _ = D.picture(state([triangles(quad(4.2), 0, 1.1)]), {}, depth)
        self.assertGreater(change[220, 320], 0)
        _, change, _ = D.picture(state([triangles(quad(3.8), 0, 0.9)]), {}, depth)
        self.assertEqual(change[220, 320], 0)
        # the hit glow's sprites (+0x38 = 1.2) show in front of a fighter they are behind
        _, change, _ = D.picture(state([sprite(4.5)]), {}, depth)
        self.assertEqual(change[224, 320], 0)
        _, change, _ = D.picture(state([sprite(4.5, 1.2)]), {}, depth)
        self.assertGreater(change[224, 320], 0)

    def test_sorted_sprite_past_the_key_limit(self):
        # FUN_0010d868: a sorted sprite (+0xa = 1) whose key +0x38 / w passes 12.5 is not drawn; unsorted it is
        self.assertEqual(D.picture(state([sprite(0.09, 1.2, D.SORTED)]), {})[2]['sprites'], 0)
        self.assertEqual(D.picture(state([sprite(0.1, 1.2, D.SORTED)]), {})[2]['sprites'], 1)
        self.assertEqual(D.picture(state([sprite(0.09, 1.2)]), {})[2]['sprites'], 1)

    def test_gs_z_is_the_packed_field(self):
        self.assertEqual(D.gs_z(1000.75), 1000.0)                  # truncated
        self.assertEqual(D.gs_z(-1.0), float(0xffffff))            # a negative Z wraps to the nearest
        self.assertEqual(D.gs_z(0x1000000 + 5.0), 5.0)             # 24 bits
        self.assertEqual(D.gs_z(1e12), float(0xffffff))            # vftoi4 saturates at 2^31 - 1
        self.assertEqual(D.gs_z(-1e12), 0.0)
        p = np.zeros((4, 4))
        p[2, 2], p[3, 2] = Z_TERMS
        self.assertEqual(D.shifted_z(4.0, p), float(int(Z_TERMS[0] + Z_TERMS[1] / 4.0)))


class TriangleUv(unittest.TestCase):
    def test_header_offsets_shift_the_texture(self):
        tex = np.zeros((1, 2, 4))
        tex[0, 1] = 1.0                                            # the right texel white, the left one empty
        quad = [vertex(-0.5, 0.5, 5, s=0.25), vertex(0.5, 0.5, 5, s=0.25), vertex(-0.5, -0.5, 5, s=0.25),
                vertex(0.5, -0.5, 5, s=0.25)]
        task = triangles(quad, 0)
        task['texture'] = ['fx', 7, 0]
        _, change, _ = D.picture(state([task]), {'fx': {7: [tex]}})
        self.assertEqual(change[224, 320], 0)
        h = bytearray(base64.b64decode(task['header']))
        struct.pack_into('<2f', h, D.H_UV, 0.5, 0.0)               # FUN_00113388: s + header +0x20
        task['header'] = b64(bytes(h))
        _, change, _ = D.picture(state([task]), {'fx': {7: [tex]}})
        self.assertGreater(change[224, 320], 200)


class FxMask(unittest.TestCase):
    def test_maps_the_frame_onto_the_picture_and_grows(self):
        change = np.zeros((D.FRAME[1], D.FRAME[0]))
        change[224, 320] = S.FX_LEVEL
        change[100, 100] = S.FX_LEVEL - 1                # moves the pixel too little
        m = S.fx_mask(change, (640, 480), (1.0, 1.0), (320.0, 240.0))
        half = S.FX_GROW // 2
        self.assertTrue(m[240, 320] and m[240 + half, 320 + half] and not m[240 + half + 1, 320])
        self.assertFalse(m[116, 100])
        game = np.zeros((480, 640, 3), np.float32)
        over = S.overlays(game, [(100.0, 100.0)], m)       # with the draws' mask no flash disc
        self.assertFalse(over[100, 100])
        self.assertTrue(over[240, 320])


if __name__ == '__main__':
    unittest.main()
