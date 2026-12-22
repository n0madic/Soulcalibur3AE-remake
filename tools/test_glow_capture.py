"""The stage glow's packet model (tools/glow_capture.py, FUN_00171aa8; docs/formats/stage-geometry.md 3.1 "Screen filters").

    python3 -I -W error tools/test_glow_capture.py
Opt-in: SC3_GLOW_RENDER=<dir of remake/tests/render_glow.gd's frames> compares StageGlow's GPU passes with the model;
SC3_GLOW_PAIRS=<dir of `glow_capture.py pair` states> (pair_NNNN_glow.p2s / pair_NNNN_flat.p2s, NNNN the a4 slot) the model with
the game's pictures (SC3_A4_DIR, default work/dvd/ex/a4); a glow with an AREF through the port's mask of the state,
pair_NNNN_glow_glowmask_1.png (`state_capture.py extract --a4-dir` of the glow state, then remake/tests/render_state.gd on it:
the picture's matrix arrays, age 1); SC3_HAZE_GRID=<glow_capture.py grid captures, comma-separated> the haze's grid step by step
on the game's one libc rand state (`check_grid`).
"""
import itertools
import json
import os
import struct
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glow_capture as G  # noqa: E402

RENDER_CASES = {                        # remake/tests/render_glow.gd CASES
    'add': ([60, 0, 72, 2], (0.6, 0.6, 1.0)),
    'mix': ([50, 0, 68, 0], (0.0, 0.0, 1.0)),
    'wide': ([128, 0, 72, 5], (0.9, 0.3, 1.0)),
    'masked': ([128, 250, 72, 2], (0.0, 0.0, 1.0)),
}

HAZE_RENDER_CASES = {                   # remake/tests/render_glow.gd HAZE_CASES
    'tall': [38, 0x44, 11, 29],
    'wide': [100, 0x44, 21, 15],
}


def haze_offsets(cols: int, rows: int) -> np.ndarray:
    """render_glow.gd `haze_offset`: (rows, cols, 2) float32 offsets of the haze cases' fixed grid."""
    j, i = np.mgrid[0:rows, 0:cols]
    return np.stack([0.004 * ((i * 7 + j * 3) % 5 - 2), 0.003 * ((i * 5 + j * 11) % 7 - 3)], axis=-1).astype(np.float32)


class Model(unittest.TestCase):
    def test_tint(self):
        self.assertEqual(G.hsv_tint(0.6, 0.6, 1.0), (128, 97, 51, 128))          # 0014: trunc(c x 128)
        self.assertEqual(G.hsv_tint(5.0, 0.54, 1.93), (247, 113, 247, 128))      # 0216
        self.assertEqual(G.hsv_tint(0.0, 0.0, 3.0), (255, 255, 255, 128))        # clamped at 255

    def test_coords(self):
        self.assertEqual(list(G.coords(3, 1, False)), [16, 48, 80])             # (x16 + 8) << 1: texel 2x + 1
        self.assertEqual(list(G.coords(3, 1, True)), [4, 12, 20])               # (x16 + 8) >> 1: texel x / 2 + 1/4
        self.assertEqual(list(G.coords(2, 0, False, -8)), [0, 16])              # FUN_00171420 offset -8

    def test_picture_rule(self):
        self.assertEqual(G.DIMX[0].tolist(), [2, 1, 2, 0])                     # DIMX 0x...0212: row 0, 3-bit signed nibbles
        self.assertEqual(G.DIMX[1].tolist(), [-4, -2, -4, -1])                 # 0x7464
        scene = np.full((4, 4, 3), 100, dtype=np.int64)
        pic = G.to_picture(scene)
        self.assertEqual(pic[0, 0, 0], (100 + 2 + 6) >> 3 << 3)                # 104
        self.assertEqual(pic[1, 0, 0], (100 - 4 + 6) >> 3 << 3)                # 96: the dither moves the step
        self.assertEqual(int(G.to_picture(np.full((4, 4, 3), 255, dtype=np.int64)).max()), 248)   # 5 bits at most
        self.assertEqual(int(G.to_picture(np.zeros((4, 4, 3), dtype=np.int64)).min()), 0)
        # the copy's other matrix: the first moved by 2 rows and 2 columns; a picture copied with it steps elsewhere
        # Regression: one constant DIMX for every state, though the game's copy takes the two in turn frame by frame
        odd = G.dimx_matrix(G.DIMX_WORDS[1])
        self.assertEqual(odd.tolist(), np.roll(G.DIMX, (2, 2), axis=(0, 1)).tolist())
        self.assertEqual(int(G.to_picture(scene, odd)[0, 0, 0]), (100 + 0 + 6) >> 3 << 3)
        self.assertEqual(int(G.to_picture(scene, odd)[1, 0, 0]), (100 - 2 + 6) >> 3 << 3)
        x = np.arange(256, dtype=np.int64)
        for y in range(4):                                                   # every value lies in its pixel's estimate's step
            for col in range(4):
                xs = np.zeros((4, 4, 3), dtype=np.int64)
                for v in x:
                    xs[y, col] = v
                    b = G.to_picture(xs)
                    e = int(G.scene_estimate(b)[y, col, 0])
                    if b[y, col, 0] < 248:
                        self.assertLessEqual(abs(e - int(v)), 4, (y, col, int(v)))
                        self.assertEqual(int(G.to_picture(G.scene_estimate(b))[y, col, 0]), int(b[y, col, 0]))
                        bo = G.to_picture(xs, odd)
                        self.assertEqual(int(G.to_picture(G.scene_estimate(bo, odd), odd)[y, col, 0]), int(bo[y, col, 0]))
                    else:
                        self.assertEqual(e, 255)                             # the clamped highlights

    def test_sample(self):
        src = np.array([[[0], [100]], [[50], [200]]], dtype=np.int64)          # 2 x 2, one channel
        s = G.sample(src, np.array([16]), np.array([16]), (2, 2))               # centre: the four taps at 1/2
        self.assertEqual(int(s[0, 0, 0]), 87)                                  # rows 50 and 125, then 50 + (75 x 8 >> 4)
        edge = G.sample(src, np.array([40]), np.array([8]), (2, 2))             # u past the region: taps clamped
        self.assertEqual(int(edge[0, 0, 0]), 100)
        neg = G.sample(np.array([[[10], [3]]], dtype=np.int64), np.array([16]), np.array([8]), (2, 1))
        self.assertEqual(int(neg[0, 0, 0]), 6)                                  # 10 + (-7 x 8 >> 4) = 10 - 4: floor

    def test_uniform(self):
        scene = np.zeros((448, 640, 4), dtype=np.int64)
        scene[...] = (100, 60, 20, 0x80)
        out = G.run(scene, [60, 0, 0x48, 2], (128, 97, 51, 128))
        self.assertTrue((out['quarter'][..., :3] == (100, 60, 20)).all() and (out['half'][..., :3] == (100, 60, 20)).all())
        cs = np.minimum(np.array([100, 60, 20]) * np.array([128, 97, 51]) >> 7, 255)
        self.assertTrue((out['scene'][..., :3] == np.minimum((cs * 60 >> 7) + (100, 60, 20), 255)).all())
        self.assertTrue((out['scene'][..., 3] == 0x80).all())                  # RGB alone

    def test_alpha_test(self):
        scene = G.pattern()
        out = G.run(scene, [128, 250, 0x48, 2], (128, 128, 128, 128))          # nothing passes: the clear's black
        self.assertTrue((out['copy'] == G.CLEAR).all() and (out['scene'] == scene).all())

    def test_blend_modes(self):
        cs, cd = np.array([200]), np.array([100])
        self.assertEqual(int(G.blend(cs, cd, G.MODE_MIX, 64)[0]), 150)
        self.assertEqual(int(G.blend(cs, cd, G.MODE_ADD, 64)[0]), 200)
        self.assertEqual(int(G.blend(cs, cd, G.MODE_SUB, 64)[0]), 0)
        self.assertEqual(int(G.blend(cs, np.array([250]), G.MODE_ADD, 128)[0]), 255)

    def test_packet_key(self):
        glow = dict(type=G.GLOW, cfg=[60, 0, 0x48, 2], params=[0.6, 0.6, 1.0])
        self.assertEqual(G.mix_params(glow), (60, 0x48, (128, 97, 51, 128)))
        key = G.packet_key(*G.mix_params(glow))                                  # 0014: the A+D qwords of a10/0x17a1050
        self.assertEqual(key.hex(), '680000003c000000' '4300000000000000' '8061338000000000' '0100000000000000')
        ee = bytes(48) + key + bytes(8) + key                                    # only 16-byte aligned hits
        self.assertEqual(G.find_packets(ee, *G.mix_params(glow)), [48])
        haze = dict(type=G.HAZE, cfg=[38, 0x44, 11, 29], params=[0.15, 0.85, 0.038, 0, 0, 0, 0, 1])   # 0310
        self.assertEqual(G.mix_params(haze), (38, 0x44, (128, 128, 128, 128)))   # FUN_00173418: FIX, mode, the white of params[5:8]

    def test_find_copy_test(self):
        # 0764's packet: the clear / copy's TEST_2 0x3028b (AREF 40) 0x610 before pass 5's ALPHA_2, the halving's 0x33001 after it
        ee = bytearray(0x800)
        struct.pack_into('<QQ', ee, 0x100, 0x3028b, G.REG_TEST_2)
        struct.pack_into('<QQ', ee, 0x2c0, 0x33001, G.REG_TEST_2)
        struct.pack_into('<QQ', ee, 0x110, 0x3028b, 0x47)                       # TEST_1: another context
        self.assertEqual(G.find_copy_test(bytes(ee), 0x710, 40), 0x100)
        self.assertIsNone(G.find_copy_test(bytes(ee), 0x710, 129), 'no TEST_2 with that AREF')
        self.assertEqual(0x3028b & ~G.TEST_AREF, 0x3000b)                       # the patch: AREF 0, GEQUAL passes all

    def test_blocks(self):
        a = np.arange(16 * 16, dtype=np.float64).reshape(16, 16, 1)
        b = G.blocks(a)
        self.assertEqual(b.shape, (2, 2, 1))
        self.assertEqual(float(b[0, 0, 0]), float(a[:8, :8].mean()))


def warp_packet(off: np.ndarray) -> bytes:
    """FUN_00173750's draw packet for the node offsets `off` (rows, cols, 2: S / T), strip by strip as the code builds it."""
    rows, cols = off.shape[:2]
    cw, ch, du, dv = 640 // (cols - 1), 448 // (rows - 1), 0.625 / (cols - 1), 0.875 / (rows - 1)
    out = bytearray(G.WARP_STRIPS)
    out[G.WARP_KEY_AT:G.WARP_KEY_AT + len(G.WARP_KEY)] = G.WARP_KEY

    def vertex(i: int, j: int) -> bytes:
        st = struct.pack('<2f', i * du + 1 / 2048 + off[j, i, 0], j * dv + 1 / 1024 + off[j, i, 1])
        return st + struct.pack('<2HI', G.XYOFFSET[0] + 16 * i * cw, G.XYOFFSET[1] + 16 * j * ch, 0)
    for i in range(cols - 1):
        out += struct.pack('<QQ', 1 | 0x4400000000000000, 0xd2d2) + vertex(i, 0) + vertex(i + 1, 0)
        out += struct.pack('<QQ', (rows - 1) | 0x4400000000000000, 0x5252)
        for j in range(1, rows):
            out += vertex(i, j) + vertex(i + 1, j)
    return bytes(out)


class Haze(unittest.TestCase):
    def test_parse(self):
        off = np.zeros((29, 11, 2))
        off[3, 4] = (0.01, -0.02)
        ee = bytes(0x40) + warp_packet(off) + bytes(16)
        (m,) = G.warp_meshes(ee, 11, 29)
        self.assertEqual(m['addr'], 0x40)
        self.assertEqual(list(m['x']), list(range(0, 641, 64)))
        self.assertEqual(list(m['y']), list(range(0, 449, 16)))
        self.assertAlmostEqual(m['st'][3, 4, 0, 0] - 4 * 0.0625 - 1 / 2048, 0.01, places=6)   # node (4, 3): strip 4's left
        self.assertAlmostEqual(m['st'][3, 3, 1, 1] - 3 * 0.875 / 28 - 1 / 1024, -0.02, places=6)  # strip 3's right
        self.assertEqual(G.warp_meshes(ee, 11, 15), [])                         # another grid: the loop counts differ

    def test_identity(self):
        (m,) = G.warp_meshes(warp_packet(np.zeros((15, 21, 2))), 21, 15)
        u16, v16 = G.warp_coords(m)
        self.assertTrue((u16 == np.arange(640)[None, :] * 16 + 8).all())       # each pixel on its texel's centre
        self.assertTrue((v16 == np.arange(448)[:, None] * 16 + 8).all())
        scene = G.pattern()
        self.assertTrue(np.array_equal(G.haze(scene, m, 128, G.MODE_MIX, (128, 128, 128, 128)), scene))

    def test_triangles(self):
        off = np.zeros((29, 11, 2))
        off[1, 1, 0] = 64 / 1024                                                # node (1, 1) shifted by 64 texels
        (m,) = G.warp_meshes(warp_packet(off), 11, 29)
        u16, _ = G.warp_coords(m)
        bu16, _ = G.warp_coords(m, split=False)
        base = np.arange(640) * 16 + 8
        self.assertEqual(u16[4, 32] - base[32], 0)                              # cell (0, 0)'s upper-left triangle
        self.assertEqual(bu16[4, 32] - base[32], 128)                           # bilinear: 1/8 of 64 texels
        self.assertEqual(u16[15, 63] - base[63], int(64 * 16 * (63 / 64 + 15 / 16 - 1)))   # lower-right: fx + fy - 1
        self.assertEqual(u16[16, 64] - base[64], 1024)                          # on the node

    def test_current(self):
        ee = bytearray(0x400)
        struct.pack_into('<I', ee, 0x100 + G.HAZE_TASK_CURRENT, 0x2000)
        struct.pack_into('<3I', ee, 0x100 + G.HAZE_TASK_PACKETS, 0x1000, 0x2000, 0x3000)
        self.assertEqual(G.haze_current(bytes(ee), [0x3000, 0x1000, 0x2000]), 0x2000)
        self.assertIsNone(G.haze_current(bytes(ee), [0x1000, 0x2000]))


class Grid(unittest.TestCase):
    """FUN_00173750's grid on the EE's FPU and the game's one libc rand state (glow_capture.py `haze_step`, `check_grid`)."""

    def test_fpu(self):
        f = lambda x: float(np.float32(x))                                      # noqa: E731
        self.assertEqual(G.chop(f(0.1) * f(3.0)), float(np.nextafter(np.float32(0.3), np.float32(0))))   # toward zero
        self.assertEqual(G.chop(-f(0.1) * f(3.0)), -G.chop(f(0.1) * f(3.0)))
        # the select preview's smoke (remake/engine/stage_anim.gd fpu_add): the smaller operand loses its low bits first
        self.assertEqual(G.fpu_add(f(2.0833323), -f(0.0952381)), f(1.98809421))

    def test_libc(self):
        s = 7
        for _ in range(3):
            s = G.libc_next(s)
        self.assertEqual(G.libc_draws(7, 3)[-1], s >> 32 & 0x7fffffff)
        self.assertEqual(G.libc_draws(7, 1), [((7 * G.LIBC_MUL + 1) & (1 << 64) - 1) >> 32 & 0x7fffffff])

    def test_source_row(self):
        # a frame of 0310's grid capture: its haze drew from the rand state 0xab97e8445f7a0f93; the game's u of columns 0 / 1
        # (rounding to nearest gives others)
        p = [0.15, 0.85, float(np.float32(0.038)), 0.0, 0.0]
        row = G._source_row(G.libc_draws(0xab97e8445f7a0f93, 22), p, 11)
        bits = [struct.unpack('<I', struct.pack('<f', x))[0] for x in row]
        self.assertEqual((bits[0], bits[2]), (1005352057, 3143868087))

    def test_draws(self):
        grid = [0.0] * (30 * 11 * 2)
        for p3, n in ((0.0, 22), (0.5, 29 * 11 + 22)):
            it = iter(range(10 ** 6))
            G.haze_step(grid, [0.15, 0.85, 0.04, p3, 1.0], 11, 29, it)
            self.assertEqual(next(it), n, 'p3 %s: the draws of one update' % p3)

    @unittest.skipUnless(os.environ.get('SC3_HAZE_GRID'), 'SC3_HAZE_GRID not set (tools/glow_capture.py grid)')
    def test_captures(self):
        for path in os.environ['SC3_HAZE_GRID'].split(','):
            with self.subTest(path), open(path) as fh:
                r = G.check_grid(json.load(fh))
                print(os.path.basename(path), {k: v for k, v in r.items() if k != 'rows'})
                self.assertGreater(r['stepped'], 0)
                self.assertEqual(r['equal'], r['stepped'], 'every update bit for bit on the game\'s one rand state')
                self.assertEqual(r['idle_equal'], r['idle'], 'no update: the grid stays')


class PairCli(unittest.TestCase):
    def test_clock(self):
        self.assertEqual(G.clock(True), 0x398f88)       # the vsync count: the title has no fighter ticks
        self.assertNotEqual(G.clock(False), G.clock(True))

    def test_exclude_boxes(self):
        self.assertEqual(G.exclude_boxes([]), G.ATTRACT_2D)
        self.assertEqual(G.exclude_boxes([], title=True), [])
        self.assertEqual(G.exclude_boxes(['1,2,3,4'], title=True), [[1, 2, 3, 4]])


class Display(unittest.TestCase):
    def test_read16(self):
        from gsmem import GSMem
        g = GSMem()
        h16 = g.w.view(np.uint16)
        h16[0x8c * 32 * 128 + 2] = 0x7c1f                                       # FBP 0x8c, block 0, halfword 2: pixel (1, 0)
        h16[0x8c * 32 * 128 + 4096 * 10 + 1] = 0x03e0                           # page 10 (the second row of pages, FBW 10), halfword 1: (8, 64)
        v = g.read16(0x8c * 32, 10, 640, 448)
        self.assertEqual(int(v[0, 1]), 0x7c1f)
        self.assertEqual(int(v[64, 8]), 0x03e0)
        self.assertEqual(int(np.count_nonzero(v)), 2)


class Mask(unittest.TestCase):
    def test_mask_alpha(self):
        # the port's glow mask (remake/tests/render_state.gd glowmask): the GS alpha of each pixel's last write, as it is
        import tempfile
        from PIL import Image
        self.assertTrue((G.mask_alpha(None, (2, 3)) == G.FULL_ALPHA).all())
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'm.png')
            Image.fromarray(np.array([[0x80, 255, 0x40], [0, 0x80, 250]], np.uint8), 'L').save(p)
            np.testing.assert_array_equal(G.mask_alpha(p, (2, 3)), [[0x80, 0xff, 0x40], [0, 0x80, 250]])
            scene = np.concatenate([np.full((448, 640, 3), 200), G.mask_alpha(None, (448, 640))[..., None]], axis=-1)
            self.assertEqual(int(G.run(scene, [128, 250, 72, 2], (128, 128, 128, 128))['scene'][..., :3].max()), 200,
                             'AREF 250 over the full alpha: nothing copied, nothing added')


@unittest.skipUnless(os.environ.get('SC3_GLOW_RENDER'), 'SC3_GLOW_RENDER not set (remake/tests/render_glow.gd)')
class Render(unittest.TestCase):
    def test_gpu(self):
        from PIL import Image
        d = os.environ['SC3_GLOW_RENDER']
        for name, (cfg, prm) in RENDER_CASES.items():
            with self.subTest(name):
                gpu = np.asarray(Image.open(os.path.join(d, 'glow_%s.png' % name)).convert('RGB')).astype(np.int64)
                want = G.run(G.pattern(), cfg, G.hsv_tint(*prm))['scene'][..., :3]
                diff = np.abs(gpu - want).max(axis=-1)
                print(name, 'equal %.5f, max %d' % ((diff == 0).mean(), diff.max()))
                self.assertLessEqual(int(diff.max()), 1, name)               # the decoding and Godot's encoding round
        for name, cfg in HAZE_RENDER_CASES.items():
            with self.subTest(name):
                gpu = np.asarray(Image.open(os.path.join(d, 'haze_%s.png' % name)).convert('RGB')).astype(np.int64)
                (mesh,) = G.warp_meshes(warp_packet(haze_offsets(cfg[2], cfg[3])), cfg[2], cfg[3])
                scene = G.pattern()
                st = G.warp_st(mesh)
                want = G.haze(scene, mesh, cfg[0], cfg[1], (128, 128, 128, 128))[..., :3]
                diff = np.abs(gpu - want).max(axis=-1)
                ok = diff == 0
                for eu, ev in itertools.product((-HAZE_TIE, 0.0, HAZE_TIE), repeat=2):
                    u16 = np.floor(st[..., 0] * G.WARP_TEX[0] * G.FRAC + eu).astype(np.int64)
                    v16 = np.floor(st[..., 1] * G.WARP_TEX[1] * G.FRAC + ev).astype(np.int64)
                    tie = G.blend(G.sample(scene, u16, v16, (640, 448))[..., :3], scene[..., :3], cfg[1], cfg[0])
                    ok |= (gpu == tie).all(axis=-1)
                print(name, 'equal %.5f, max %d, off the ties %d' % ((diff == 0).mean(), diff.max(), (~ok).sum()))
                self.assertGreaterEqual(float((diff == 0).mean()), HAZE_GPU_FLOORS, name)
                self.assertTrue(ok.all(), name)       # every other pixel: S or T on a 1/16 texel's edge, rounded the other way


HAZE_GPU_FLOORS = 0.99                  # StageHaze against `haze`: the share of equal pixels (the test grid's offsets put many on ties)
HAZE_TIE = 2e-3                         # 1/16 texel: S x 16384 and T x 8192 within this of an integer are ties (float32 in the shader)
PAIR_FLOORS = {                         # a4 slot -> (largest |game - model| of the mean added colour, of the 8 x 8 block p95)
    14: (0.3, 1.3),                     # the model on the scene behind the flat picture (`scene_estimate`)
    54: (0.2, 1.3),
    291: (0.8, 1.8),
    428: (0.1, 1.2),                    # through the port's mask (render_state.gd glowmask)
    488: (0.05, 0.5),                   # the mask's descriptors out of view: nothing added
    606: (0.05, 1.0),                   # Talim's chest env pass (a5/0018 0x4110) through the port's mask
    764: (0.12, 1.4),                   # AREF 40: every alpha write cuts (stage layers, the fighters' own alpha, the
                                        # shadows' End A 79) through the port's mask
    778: (0.15, 0.5),                   # the title: its shards' env passes; the port marks those a later layer covers too
    792: (0.05, 1.0),                   # the shards' env passes (224).  Regression: (2.5, 17.5), the additive layers over the
                                        # clouds' As 128 added 1 to it in Godot, past AREF 129
}
HAZE_FLOORS = {                         # a4 slot -> (share of pixels within one 5-bit step, the change's correlation per channel)
    310: (0.995, 0.88),                 # the model warps the dithered 16-bit picture: its steps and dither move with the offsets
    324: (0.99, 0.87),
    331: (0.99, 0.79),
    400: (0.96, 0.94),                  # FIX 128: the whole picture is the warped one
}
HAZE_PICTURE_FLOORS = {                 # a4 slot -> (within one 5-bit step, equal pixels, mean |difference|): the packet on the
    310: (0.999, 0.58, 1.35),           # scene behind the flat picture through the picture's rule (compare_haze `picture`)
    324: (0.999, 0.63, 1.25),           # 324 / 331: their states' DIMX 0x6474120256462030 (`state_dimx`)
    331: (0.999, 0.65, 1.2),
    400: (0.997, 0.55, 1.5),
}
SPOT_FLOORS = {                         # a4 slot -> {frame point: largest |game - model| channel of its 8 x 8 block}
    764: {(0, 312): 1.3,                # Hwang's (a5/0056) section-2 layers' alpha (7.5 without their geometry, model.md 2.2
                                        # "Draw sections")
          (64, 208): 0.8},              # his blends' alpha test (2.0 when their texels of As <= 2 write too)
}
TITLE_ALPHA_FLOORS = (0.05, 0.99)       # the title's model on the game's own scene alpha: |mean| and the channels' correlation
TITLE_MASK_FLOORS = (8, 5)              # the port's mask against the alpha the title's game wrote: pixels the port marks more, less
                                        # (single edge pixels: render_state.gd's port pixels are 2.8 game pixels wide in x)


@unittest.skipUnless(os.environ.get('SC3_GLOW_PAIRS'), 'SC3_GLOW_PAIRS not set (tools/glow_capture.py pair)')
class Pairs(unittest.TestCase):
    def test_pairs(self):
        d = os.environ['SC3_GLOW_PAIRS']
        a4 = os.environ.get('SC3_A4_DIR', 'work/dvd/ex/a4')
        names = sorted(n for n in os.listdir(d) if n.startswith('pair_') and n.endswith('_glow.p2s'))
        self.assertTrue(names, 'no pair_NNNN_glow.p2s in ' + d)
        for n in names:
            slot = int(n.split('_')[1])
            with self.subTest(slot):
                glow, flat = os.path.join(d, n), os.path.join(d, n.replace('_glow.', '_flat.'))
                prev = os.path.join(d, n.replace('_glow.', '_prev.'))
                title = os.path.exists(prev)            # glow_capture.py pair --title: the picture shows prev's frame
                if title:                               # the title's states keep the scene they copied: each picture is
                    for st in (prev, glow):             # its own state's DIMX (prev's frame the one before glow's)
                        own, other = G.state_dimx(st), G.dimx_matrix(sum(G.DIMX_WORDS) - G.dimx_word(st))
                        sc, pic = G.buffer(G.gs_local(st), G.SCENE)[..., :3], G.picture(st)
                        hit = [float((G.to_picture(sc, m) == pic).all(axis=-1).mean()) for m in (own, other)]
                        self.assertGreater(hit[0], 0.75, st)
                        self.assertLess(hit[1], 0.5, st)
                    self.assertNotEqual(G.dimx_word(prev), G.dimx_word(glow), 'the copy takes the matrices in turn')
                boxes = [] if title else G.ATTRACT_2D
                mask, aref = None, G.filter_record(a4, slot)['cfg'][1]
                if aref > 0:                            # every alpha write of the frame decides (StageGlow marks)
                    mask = (prev if title else glow).replace('.p2s', '_glowmask_1.png')
                    self.assertTrue(os.path.exists(mask), 'no port mask %s (render_state.gd on the extract)' % mask)
                spots = SPOT_FLOORS.get(slot, {})
                r = G.compare(glow, flat, slot, a4, None, boxes, mask, title, spots=tuple(spots))
                print(slot, {k: r[k] for k in ('counters', 'game_mean', 'model_mean', 'block_err_p50', 'block_err_p95', 'spots')})
                for (at, floor), err in zip(spots.items(), r['spots']):
                    self.assertLessEqual(err, floor, 'the block at %s' % (at,))
                self.assertEqual(r['counters'][0], r['counters'][1], 'the same frame')
                mean, p95 = PAIR_FLOORS.get(slot, (1.5, 2.5))
                self.assertLessEqual(max(abs(g - m) for g, m in zip(r['game_mean'], r['model_mean'])), mean)
                self.assertLessEqual(r['block_err_p95'], p95)
                if 0 < aref <= G.FULL_ALPHA:            # a low AREF cuts pixel by pixel: the port's mask fits the game
                    # better than the whole frame.  Regression: the frame copied whole (no mask below 0x80), then the
                    # fighters' passes culled by their bind-pose box and the variants' material swap (mask all 0x80)
                    full = G.compare(glow, flat, slot, a4, None, boxes, None, title)
                    print(slot, 'whole frame', {k: full[k] for k in ('block_err_p95', 'corr')})
                    self.assertLess(r['block_err_p95'], full['block_err_p95'])
                    self.assertGreater(min(r['corr']), min(full['corr']))
                if title:                               # the port's mask (the GS's pixel grid, set_gs_fov; the second
                    # passes' equal Z, GsDepth.COPLANAR_BIAS; At by the GS's bilinear) against the alpha the game wrote
                    # Regression: 85 extra / 100 missed (the frame half a pixel off, lines of the env passes lost behind
                    # their opaque bases)
                    g, p = G.state_alpha(prev) >= G.filter_record(a4, slot)['cfg'][1], G.mask_alpha(mask, (448, 640)) >= \
                        G.filter_record(a4, slot)['cfg'][1]
                    print(slot, 'mask', int(g.sum()), 'extra', int((p & ~g).sum()), 'missed', int((g & ~p).sum()))
                    self.assertLessEqual(int((p & ~g).sum()), TITLE_MASK_FLOORS[0])
                    self.assertLessEqual(int((g & ~p).sum()), TITLE_MASK_FLOORS[1])
                if title:                               # the packet on the alpha the game wrote: the model alone
                    a = G.compare(glow, flat, slot, a4, None, boxes, None, title, prev)
                    print(slot, 'game alpha', {k: a[k] for k in ('game_mean', 'model_mean', 'corr')})
                    self.assertLessEqual(max(abs(g - m) for g, m in zip(a['game_mean'], a['model_mean'])), TITLE_ALPHA_FLOORS[0])
                    self.assertGreaterEqual(min(a['corr']), TITLE_ALPHA_FLOORS[1])

    def test_haze_pairs(self):
        d = os.environ['SC3_GLOW_PAIRS']
        a4 = os.environ.get('SC3_A4_DIR', 'work/dvd/ex/a4')
        names = sorted(n for n in os.listdir(d) if n.startswith('haze_') and n.endswith('_glow.p2s'))
        self.assertTrue(names, 'no haze_NNNN_glow.p2s in ' + d)
        for n in names:
            slot = int(n.split('_')[1])
            with self.subTest(slot):
                r = G.compare(os.path.join(d, n), os.path.join(d, n.replace('_glow.', '_flat.')), slot, a4, None,
                              G.ATTRACT_2D)
                fits = r['fits']
                print(slot, 'packet', fits[1], 'bilinear', r['bilinear'], 'picture rule', r['picture'])
                self.assertEqual(r['counters'][0], r['counters'][1], 'the same frame')
                self.assertTrue(r['same_grid'], 'one random sequence in both runs')
                self.assertEqual(min(fits, key=lambda age: fits[age]['err']), 1, 'the picture: the packet before the current')
                self.assertLess(fits[1]['err'], r['bilinear']['err'], 'the strips\' triangles, not bilinear cells')
                share, corr = HAZE_FLOORS[slot]
                self.assertGreaterEqual(fits[1]['within_step'], share)
                self.assertGreaterEqual(min(fits[1]['corr']), corr)
                within, exact, err = HAZE_PICTURE_FLOORS[slot]
                self.assertGreaterEqual(r['picture']['within_step'], within)
                self.assertGreaterEqual(r['picture']['exact'], exact)
                self.assertLessEqual(r['picture']['err'], err)
                self.assertLess(r['picture']['err'], fits[1]['err'], 'the picture\'s rule explains the steps and dither')


if __name__ == '__main__':
    unittest.main()
