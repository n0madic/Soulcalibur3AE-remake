#!/usr/bin/env python3
"""Unit tests for tools/a4_parse.py.  Synthetic data always; with SC3_A4_DIR=<dir with NNNN.bin> the real files are validated too.

    python3 -I tools/test_a4_parse.py
"""
import collections
import contextlib
import csv
import io
import os
import struct
import sys
import tempfile
import unittest
import warnings
from typing import Any
from unittest import mock

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a4_parse as A  # noqa: E402
import a5_parse as a5  # noqa: E402
from chunks import split  # noqa: E402


def make_packet(pos, flags, st=None, nrm=None, col=None):
    n = len(pos)
    out = struct.pack('<II', 0x01000101, 0x6C018000)
    tag = (n & 0x7FFF) | (1 << 15) | (1 << 46) | (0x5C << 47) | (3 << 60)
    out += struct.pack('<QQ', tag, 0x412)
    out += struct.pack('<I', 0x01000104)
    q = b''.join(struct.pack('<3fI', x, y, z, f) for (x, y, z), f in zip(pos, flags))
    out += struct.pack('<I', 0x6C000000 | (n << 16) | 0x8003) + q
    if nrm:
        out += struct.pack('<I', 0x68000000 | (n << 16) | 0x8004) + b''.join(struct.pack('<3f', *v) for v in nrm)
    if col:
        out += struct.pack('<I', 0x6C000000 | (n << 16) | 0x8002) + b''.join(struct.pack('<4f', *v) for v in col)
    if st:
        out += struct.pack('<I', 0x64000000 | (n << 16) | 0x8001) + b''.join(struct.pack('<2f', *v) for v in st)
    while len(out) % 16:
        out += b'\0\0\0\0'
    return out


def make_track(frames=2):
    """A camera track file of one block."""
    blk = struct.pack('<HHIfIIIII', 1, 2, frames, 1.0, 1, 0, 128, frames * 24, 0) + np.arange(frames * 6, dtype='<f4').tobytes()
    head = struct.pack('<II', 1, 1) + struct.pack('<II', 0, len(blk))
    return head + b'\0' * (0x48 - len(head)) + blk


class DescriptorTests(unittest.TestCase):
    def test_descriptor_keeps_tex1(self):
        tag = struct.pack('<IIBBBBHH', 5 | 0x8000, 1 << 28, 0xe, 0, 0, 0, 8, 8)
        regs = b''.join(struct.pack('<QQ', v, a) for v, a in ((0x61, 0x14), (0x2a4000, 0x06), (0, 0x08), (0x44, 0x42), (0, 0x47)))
        d = A.parse_descriptors(tag + regs, [0 | 5])
        self.assertEqual(len(d), 1)
        self.assertEqual(d[0]['tex1'], 0x61)


class PacketTests(unittest.TestCase):
    def test_strip_restart(self):
        # two ADC vertices start a new strip: 5 vertices -> triangles only for kicking vertices
        fl = [0x8FF0, 0x8FF0, 0x0FF0, 0x0FF0, 0x8FF0, 0x8FF0, 0x0FF0]
        self.assertEqual(A.strip_to_tris(fl), [(0, 1, 2), (2, 1, 3), (4, 5, 6)])

    def test_packet_parse(self):
        pos = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0)]
        st = [(0, 0), (1, 0), (0, 1), (1, 1)]
        nrm = [(0, 0, 1)] * 4
        col = [(128.0, 128.0, 128.0, 128.0)] * 4
        blob = b'\0' * 8 + make_packet(pos, [0x8FF0, 0x0FF0, 0x0FF0, 0x0FF0], st, nrm, col)
        pk = A.scan_packets(blob, 0, len(blob))
        self.assertEqual(len(pk), 1)
        self.assertEqual(pk[0]['nloop'], 4)
        self.assertEqual(sorted(pk[0]['arr']), [1, 2, 3, 4])
        m = A.packet_mesh(pk[0])
        assert m is not None
        np.testing.assert_allclose(m['pos'], np.array(pos, float))
        np.testing.assert_allclose(m['st'], np.array(st, float))
        self.assertEqual(m['tris'], A.strip_to_tris([0x8FF0, 0x0FF0, 0x0FF0, 0x0FF0]))
        self.assertEqual(m['tris'], [(0, 1, 2), (2, 1, 3)])


class NodeStreamTests(unittest.TestCase):
    """stage-geometry.md 3.2: the transform stream computes the node world matrices, the draw stream hands them to the
    op-4 blocks of its draw lists; every packet is drawn as p x world."""
    A_M = np.array([[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [1, 2, 3, 1]], float)          # translation (1, 2, 3)
    B_M = np.array([[2, 0, 0, 0], [0, 1, 0, 0], [0, 0, -1, 0], [0, 0, -8, 1]], float)        # scale, mirror, z -8
    C_M = np.diag([3.0, 3.0, 3.0, 1.0])
    ARRAY, PP = 0x400, 0x4f0            # matrix array: identity at element -1 (0x3c0), C at 0, B at 1; *PP = first
    W = [0x480, 0x484, 0x488, 0x48c]    # world matrix slots of the nodes
    WEIGHT = 0x54                       # the (0xa) tuple at 0x50 stores node 0's weight into its own value word
    PROG, ANIM, OCC = 0x500, 0x540, 0x5e0

    def blob(self):
        m = bytearray(0x600)
        m[0:2] = bytes((9, 14))         # model version 9014: 0x50-byte occluder quads
        for a, M in ((0x380, self.A_M), (0x3c0, np.eye(4)), (self.ARRAY, self.C_M), (self.ARRAY + 0x40, self.B_M)):
            m[a:a + 0x40] = M.astype('<f4').tobytes()
        struct.pack_into('<3I', m, self.PP, self.ARRAY, self.ARRAY, self.ARRAY + 0x80)    # {current, base, end}
        # modifier program: weight min= float channel 2, current x constant A, angle fade; animation: rotation + camera zone
        m[self.PROG:self.PROG + 4] = bytes((3, 0, 2, 0))
        struct.pack_into('<4BI', m, self.PROG + 4, 0x42, 1, 0, 0, 0x380)
        struct.pack_into('<4B2f', m, self.PROG + 12, 0xc1, 1, 2, 0, 0.5, -0.5)
        struct.pack_into('<4I', m, self.ANIM, 0, 3, 1, 2)
        struct.pack_into('<4B3f', m, self.ANIM + 0x10, 4, 1, 0, 0, 0.25, 0.0, 0.0)
        struct.pack_into('<5B', m, self.ANIM + 0x20, 8, 0, 1, 0, 1)                 # one plane: 0x10 + 0x40 bytes
        struct.pack_into('<BBHI', m, self.OCC, 0, 0, 1, 0x380)
        xf = [(3, 0, 0x380), (6, 0, self.W[0]), (0xa, 0, 0), (0x13, 1, self.PROG), (0x12, 0, self.ANIM), (2, 0, self.OCC),
              (0xb, 0, 0, 0), (1, 0, 0),
              (4,), (6, 0, self.W[1]), (1, 0, 0),
              (0xc, 1, self.PP), (6, 0, self.W[2]), (1, 0, 0),
              (0x11, 0, self.PP), (3, 0, 0x380), (0x10, 0, self.ARRAY), (6, 0, self.W[3]), (1, 0, 0)]
        p = 0x40
        for t in xf:
            if len(t) == 1:
                struct.pack_into('<4B', m, p, 4, 0, 0, 0)
                p += 4
            elif t[0] == 0xb:
                p += 12                 # 12-byte tuple, skipped
                m[p - 12] = 0xb
            else:                       # u8 type, u8 a, s16 b, u32 value (0xc carries k in b, the others in a)
                struct.pack_into('<BBhI', m, p, t[0], 0 if t[0] == 0xc else t[1], t[1] if t[0] == 0xc else 0, t[2])
                p += 8
        draw = [(5, 0), (1, 0), (4, self.WEIGHT), (6, self.W[0]), (0x14, 0), (0xb, 0x200), (A.DRAW_SECTION, 1), (1, 0),
                (6, self.W[2]), (0xb, 0x280), (1, 0), (6, self.W[3]), (0xb, 0x2c0)]
        p = 0x100
        for t, v in draw:
            struct.pack_into('<BBH', m, p, t, v if t == A.DRAW_SECTION else 0, 0)
            if A.DRAW_TUPLE.get(t, 8) > 4:
                struct.pack_into('<I', m, p + 4, v)
            p += A.DRAW_TUPLE.get(t, 8)
        # blocks: 0x200 -> 0x220 (chain) -> 0x260 (not a block); 0x280; 0x2c0
        for blk, nxt in ((0x200, 0x220), (0x220, 0x260), (0x280, 0x2a0), (0x2c0, 0x2e0)):
            struct.pack_into('<BBHI', m, blk, 4, 8, 0, nxt)
        for o, op, size in ((0x208, 2, 0x18), (0x228, 3, 0x14), (0x23c, 2, 0x18), (0x288, 2, 0x18), (0x2c8, 2, 0x18)):
            struct.pack_into('<BB', m, o, op, size)
        h: dict[str, Any] = dict(words=[0] * 20, draw_start=0x300)
        h['words'][A.XF_STREAM], h['words'][A.DRAW_STREAM] = 0x40, 0x100
        return bytes(m), h

    def test_blocks_take_their_node_matrix(self):
        blocks, draw_block, nodes = A.node_streams(*self.blob())
        self.assertEqual(sorted(blocks), [0x200, 0x220, 0x280, 0x2c0])
        np.testing.assert_allclose(blocks[0x200], self.A_M)          # (3, p): rest matrix of the file
        np.testing.assert_allclose(blocks[0x220], self.A_M)          # the chained block shares the list's node
        np.testing.assert_allclose(blocks[0x280], self.B_M)          # (0xc, k = 1, pp): element 1 of the array
        np.testing.assert_allclose(blocks[0x2c0], self.B_M)          # (0x10, 0, p) reads the matrix (0x11) stored there, not C
        self.assertEqual(draw_block, {0x208: 0x200, 0x228: 0x220, 0x23c: 0x220, 0x288: 0x280, 0x2c8: 0x2c0})
        # the GS-state tuple before the first (1) opens no node; (0xd, 1) puts the nodes after it in section 1
        self.assertEqual(nodes, [dict(world=self.W[0], weight=self.WEIGHT, blocks=[0x200, 0x220], section=0),
                                 dict(world=self.W[2], weight=None, blocks=[0x280], section=1),
                                 dict(world=self.W[3], weight=None, blocks=[0x2c0], section=1)])

    def test_nodes_of_the_null_program_draw_nothing(self):
        # (5, mode) with bit 1 and without bit 2 selects the null VU1 program (0xc290019): the lists under it draw nothing (0442's
        # nodes 371 / 372, 0564's 76).  Regression: they went out as any other node's
        m, h = self.blob()
        gs, state = 0x100, 0x100 + 4 + 8 + 8 + 8                    # the first (5) and the (0x14) before the first list
        self.assertEqual((m[gs], m[state]), (5, 0x14))
        for mode in range(8):
            b = bytearray(m)
            b[state:state + 12] = bytes((5, mode, 0, 0)) * 3
            for first in (1, 3):                                       # the mode in force at the list counts
                b[gs + 1] = first
                blocks, draw_block, nodes = A.node_streams(bytes(b), h)
                null = mode in (2, 3)
                self.assertEqual(sorted(blocks), [] if null else [0x200, 0x220, 0x280, 0x2c0], (first, mode))
                self.assertEqual(sorted(draw_block), [] if null else [0x208, 0x228, 0x23c, 0x288, 0x2c8], (first, mode))
                self.assertEqual([n['world'] for n in nodes], [self.W[0], self.W[2], self.W[3]], 'the nodes keep their numbers')

    def test_stage_anim_carries_the_streams(self):
        m, h = self.blob()
        an = A.stage_anim(m, h)
        self.assertEqual(an['stream'][:7], [[3, 0x380], [6, self.W[0]], [10, self.WEIGHT], [19, 1, 0], [18, 0], [2, 0], [1]])
        self.assertIn([12, self.PP, 1], an['stream'])                               # (0xc, k = 1, pp): live array pointer
        self.assertIn([17, self.PP, 0], an['stream'])                                # (0x11, 0, pp)
        self.assertEqual(an['arrays'], {self.PP: self.ARRAY})
        np.testing.assert_allclose(an['mats'][self.ARRAY + 0x40], self.B_M.reshape(-1))   # the elements travel with it
        np.testing.assert_allclose(an['mats'][0x380], self.A_M.reshape(-1))
        prog = an['programs'][0]
        self.assertEqual(prog[0], [3, 0, 2, 0])                                      # channel operand
        self.assertEqual(prog[1], [0x42, 1, 0, 0, 0x380])                          # pointer operand: live address
        np.testing.assert_allclose(an['mats'][0x380], self.A_M.reshape(-1))         # with the file matrix there
        self.assertEqual(prog[2][:4], [0xc1, 1, 2, 0])
        np.testing.assert_allclose(prog[2][4:], [0.5, -0.5])
        self.assertEqual(an['anims'][0]['channels'], [3, 1, 2])
        self.assertEqual(len(an['anims'][0]['records']), 0x10 + 0x50 + 1)          # rotation, zone with one plane, terminator
        self.assertEqual(an['occluders'][0]['n'], 1)
        self.assertEqual(an['occluders'][0]['quads'], m[0x380:0x380 + A.OCC_QUAD])
        self.assertEqual(an['nodes'][0], dict(world=self.W[0], weight=self.WEIGHT, section=0))
        self.assertEqual(an['round_weights'], {})                                    # no gimmick objects

    def test_unknown_anim_record_is_an_error(self):
        m = bytearray(0x40)
        m[0x10] = 0x20
        with self.assertRaises(ValueError):
            A.anim_records(bytes(m), 0)

    def test_draw_mesh_places_the_packet(self):
        pos = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]
        blob = make_packet(pos, [0x8FF0, 0x0FF0, 0x0FF0], nrm=[(0, 0, 1)] * 3)
        pk = A.scan_packets(blob, 0, len(blob))
        packets = {pk[0]['start']: pk[0]}
        m = A.draw_mesh(dict(packet=pk[0]['start'], matrix=self.B_M), packets)
        assert m is not None
        np.testing.assert_allclose(m['pos'], [(0, 0, -8), (2, 0, -8), (0, 1, -8)])
        np.testing.assert_allclose(m['nrm'], [(0, 0, -1)] * 3)       # mirrored z: the normal follows the inverse transpose
        m = A.draw_mesh(dict(packet=pk[0]['start'], matrix=np.eye(4)), packets)
        assert m is not None
        self.assertIs(m['pos'].dtype, np.dtype('<f4'))

    def test_normal_rows(self):
        # FUN_001023a8: each row of the node's matrix on its own, so a sheared matrix leaves a normal leaning and longer than 1
        M = np.array([[0.0, 3.0, 0.0, 0.0], [0.0, 2.0, 2.0, 0.0], [0.0, 0.0, 0.0, 0.0], [1.0, 1.0, 1.0, 1.0]])
        h = 0.5 ** 0.5
        np.testing.assert_allclose(A.normal_rows(M), [[0, 1, 0], [0, h, h], [0, 0, 0]])
        n = np.array([0.6, 0.8, 0.0]) @ A.normal_rows(M)
        np.testing.assert_allclose(n, [0.0, 0.6 + 0.8 * h, 0.8 * h])
        self.assertGreater(np.linalg.norm(n), 1.29)

    def test_turned_worlds(self):
        # a file matrix alone keeps its rows; a mover's target, an array's element and a program's product do not, a fade does
        anim = dict(movers=[dict(target=0x100)], motions=[dict(pair=0x200)], programs=[[[1, 0, 0, 0]], [[1, 0, 0, 0], [0x42, 0, 0, 0]]],
                    stream=[[1], [3, 0x80], [6, 1], [3, 0x100], [6, 2], [3, 0x240], [6, 3], [12, 0x300, 0], [6, 4], [4], [6, 5],
                            [3, 0x80], [19, 0, 0], [6, 6], [19, 0, 1], [6, 7], [3, 0x80], [6, 8]])
        self.assertEqual(A.turned_worlds(anim), {2, 3, 4, 7})


def upload_prog(dbp, w, h, data_off):
    """DMA program of one GS upload (PSMCT32): cnt(GIFtag A+D BITBLTBUF/TRXPOS/TRXREG/TRXDIR + IMAGE tag), ref(pixels), ret."""
    qw = w * h * 4 // 16
    ad = struct.pack('<QQ', 4 | (1 << 60), 0xE)
    ad += struct.pack('<QQ', (dbp << 32) | (1 << 48), 0x50) + struct.pack('<QQ', 0, 0x51)
    ad += struct.pack('<QQ', w | (h << 32), 0x52) + struct.pack('<QQ', 0, 0x53)
    ad += struct.pack('<QQ', qw | (2 << 58), 0)
    return (struct.pack('<IIII', 6 | (1 << 28), 0, 0, 0) + ad + struct.pack('<IIII', qw | (3 << 28), data_off, 0, 0)
            + struct.pack('<IIII', 6 << 28, 0, 0, 0))


def make_pack(desc_tbp0, alpha=0x44, test=0x50000):
    """'03 04 04 00' stage texture pack with 2 segments and one 2-frame animated texture in a VRAM hole of segment 1:
    segment 0 uploads 16x16 CT32 at block 100 (blue, covers blocks 100..103), segment 1 uploads 8x8 at block 100 (grey) and
    leaves block 101 to the flip-book (frame 0 red, frame 1 green).  One 8x8 CT32 descriptor with TBP0 = desc_tbp0."""
    px = {c: bytes(c) * n for c, n in (((0, 0, 255, 128), 256), ((90, 90, 90, 128), 64), ((255, 0, 0, 128), 64),
                                       ((0, 255, 0, 128), 64))}
    body = bytearray(0x200)                                     # 0x00 header, 0x20 master list, programs from 0x100
    data = bytearray()
    progs = []
    for (dbp, w, h), key in (((100, 16, 16), (0, 0, 255, 128)), ((100, 8, 8), (90, 90, 90, 128)),
                             ((101, 8, 8), (255, 0, 0, 128)), ((101, 8, 8), (0, 255, 0, 128))):
        progs.append((dbp, w, h, len(data)))
        data += px[key]
    data_base = 0x800
    code = bytearray()
    prog_off = []
    for dbp, w, h, off in progs:
        prog_off.append(0x100 + len(code))
        code += upload_prog(dbp, w, h, data_base + off)
    body[0x100:0x100 + len(code)] = code
    master = struct.pack('<IIII', 5 << 28, prog_off[0], 0, 0) + struct.pack('<IIII', 6 << 28, 0, 0, 0)      # segment 0
    master += struct.pack('<IIII', 5 << 28, prog_off[1], 0, 0) + struct.pack('<IIII', 6 << 28, 0, 0, 0)     # segment 1 @ 0x40
    master += struct.pack('<IIII', 7 << 28, 0, 0, 0)
    body[0x20:0x20 + len(master)] = master
    pk = bytearray(body) + bytearray(0x800 - len(body)) + data
    desc = len(pk)
    tex0 = desc_tbp0 | (1 << 14) | (3 << 26) | (3 << 30) | (1 << 34)
    pk += struct.pack('<IIBBBBHH', 5 | (1 << 15), 1 << 28, 0xE, 0, 7, 1 << 4, 8, 8)  # GIFtag NLOOP 5, EOP, A+D; group 0 segment 1
    for reg, val in ((0x14, 0), (0x06, tex0), (0x08, 0), (0x42, alpha), (0x47, test)):
        pk += struct.pack('<QQ', val, reg)
    rec = len(pk)                                               # record list: segment 1 has one track of 2 frames
    pk += struct.pack('<5I', 0x40, 0, 0x2C400001, rec + 20, 1) + struct.pack('<2I', rec + 28, 2)
    pk += struct.pack('<2I', prog_off[2], prog_off[3])
    offA = len(pk)
    pk += struct.pack('<5I', 0x20, rec, 0x2C400004, 0, 0)
    offB = len(pk)
    pk += struct.pack('<I', desc | 6)
    offD = len(pk)
    pk += struct.pack('<2I', 0x07D50101, 0)
    struct.pack_into('<IIIIII', pk, 0, 0x00040403, 1 | (1 << 8), offA, offB, offD, offD)
    return bytes(pk)


class TextureTests(unittest.TestCase):
    def test_animated_texture_in_segment_hole(self):
        # regression: a4/0102 sea (idx 75, PSMT4 32x32) lives in a VRAM hole of its segment that only the run-time
        # flip-book fills; the descriptor fell back to an earlier segment's larger upload covering the block -> noise
        pk = make_pack(101)
        descs, info = A.decode_textures(pk, dict(pack_start=0, footer=len(pk)))
        d = descs[0]
        self.assertEqual((d['set'], d['anim']), ((0, 1), 0))
        np.testing.assert_array_equal(d['rgba'][0, 0], [255, 0, 0, 255])        # frame 0
        self.assertEqual(info['sets'], [[1, 2]])

    def test_flipbook_frames(self):
        # every frame program of the track is decoded in turn over the segment's VRAM: frame 0 red, frame 1 green
        pk = make_pack(101)
        d = A.decode_textures(pk, dict(pack_start=0, footer=len(pk)))[0][0]
        self.assertEqual([tuple(f[0, 0]) for f in d['frames']], [(255, 0, 0, 255), (0, 255, 0, 255)])
        np.testing.assert_array_equal(d['frames'][0], d['rgba'])
        np.testing.assert_array_equal(d['raw_frames'][0], d['raw_alpha'])      # each frame's GS alphas (sc3_gltf.stage_rgba)
        self.assertEqual(len(d['raw_frames']), 2)

    def test_raw_alpha_beside_the_scaled(self):
        # the GS's own alpha (0x80) beside the material's 255 (the glow masks, sc3_gltf.glow_masks)
        pk = make_pack(101)
        d = A.decode_textures(pk, dict(pack_start=0, footer=len(pk)))[0][0]
        self.assertEqual((int(d['raw_alpha'][0, 0]), int(d['rgba'][0, 0, 3])), (0x80, 255))

    def test_texture_flipbooks(self):
        # draw tuple (0x14, 0, table, pf) with pf = counter + 0xc; transform tuple (0x14, counter); the table is track 1's list
        m = bytearray(0x200)
        h = dict(words=[0] * 20)
        h['words'][A.XF_STREAM], h['words'][A.DRAW_STREAM] = 0x40, 0x80
        struct.pack_into('<BBHI', m, 0x40, A.XF_FLIPBOOK, 0, 0, 0x100)
        struct.pack_into('<BBHII', m, 0x80, A.DRAW_FLIPBOOK, 0, 0, 0x180, 0x10c)
        struct.pack_into('<BBH3f', m, 0x100, 0, 2, 0, 13.0, 0.0, 1.5)        # {u8, u8 count, u16; rate, f32, frame}
        struct.pack_into('<2I', m, 0x180, 0x700, 0x710)
        self.assertEqual(A.texture_flipbooks(bytes(m), h, [[0x600, 0x610], [0x700, 0x710]]),
                         {1: dict(count=2, rate=13.0, frame=1.5)})
        with self.assertRaises(ValueError):                                     # a table that is no track
            A.texture_flipbooks(bytes(m), h, [[0x600, 0x610]])

    def test_uv_anims(self):
        # op 8 after the block's op 6 (its bounding sphere) and bind: mode 1 (8 columns; t, n, speed); a block whose op 8 is all
        # zero has none; a block without op 6 has no sphere.  A block with an op 9 moves by the command of the UV table (the draw
        # stream's first tuple 0xb) that stores the pair it loads.  Regression: op 9's pair was taken for a constant (0, 0), so
        # the blocks of 22 stages (0372's sea) stood still
        m = bytearray(0x300)
        h = dict(draw_start=0x180, words=[0] * 20)
        h['words'][A.DRAW_STREAM] = 0x240
        struct.pack_into('<BBHI', m, 0x240, A.DRAW_LIST, 0, 0, 0x1a0)
        struct.pack_into('<BBBB4x3f2f', m, 0x1a0, 8, 0x1c, 1, 4, 2.0, 16.0, 8.0, 0.0, 0.0)          # stores at 0x1a0 + 8 + 12
        struct.pack_into('<BBBB4x4f2f', m, 0x1bc, 8, 0x20, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)     # never moves: at 0x1d4
        struct.pack_into('<BBBB4x4f', m, 0x1dc, 8, 0x18, 0, 0, 1.0, 0.0, 0.0, 0.0)                  # stores nothing
        m[0x1a7] = m[0x1c3] = 1
        for blk, pair in ((0x140, 0x1b4), (0x160, 0x1d4)):
            struct.pack_into('<BBHI', m, blk, 4, 8, 0, blk + 0x10)
            struct.pack_into('<BBHI', m, blk + 8, A.OP_UV_LOAD, 8, 0, pair)
        for blk, mode, cols, vals, sph in ((0x10, 1, 8, (15.0, 32.0, 30.0), (1.0, -2.0, 3.0, 4.5)),
                                           (0x60, 0, 0, (0.0, 0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0)),
                                           (0x100, 0, 0, (0.5, 0.0, 0.25, 0.0), None)):
            struct.pack_into('<BBHI', m, blk, 4, 8, 0, blk + 0x50)
            o = blk + 8
            if sph:
                struct.pack_into('<BBH4f', m, o, A.OP_SPHERE, 0, 0, *sph)
                o += 0x14
            struct.pack_into('<BBHIIff', m, o, 3, 0x14, 0x0601, 0, 0, 1.0, 1.0)
            struct.pack_into('<BBBB4x%df' % len(vals), m, o + 0x14, 8, 8 + 4 * len(vals), mode, cols, *vals)
        self.assertEqual(A.uv_table(bytes(m), h), {0x1b4: 0x1a0, 0x1d4: 0x1bc})
        self.assertEqual(A.uv_anims(bytes(m), h, [0x10, 0x60, 0x100, 0x140, 0x160]),
                         {0x10: dict(mode=1, cols=8, values=[15.0, 32.0, 30.0], at=0x48, sphere=(1.0, -2.0, 3.0, 4.5), table=False),
                          0x100: dict(mode=0, cols=0, values=[0.5, 0.0, 0.25, 0.0], at=0x124, sphere=None, table=False),
                          0x140: dict(mode=1, cols=4, values=[2.0, 16.0, 8.0], at=0x1a8, sphere=None, table=True)})

    def test_block_states(self):
        # op 1 arg byte 2 = program; op 0xb flags 1 | 8: one index for flag 1, then the env index into the third table of the
        # lighting header at +0x48 (model version 9014: {u16 counts[4]; u32 ptrs[4] at +0x10}, entries {f32, kx, ky, kz})
        m = bytearray(0x200)
        m[0:2] = bytes((9, 14))
        h: dict[str, Any] = dict(draw_start=0x100, words=[0] * 20)
        h['words'][A.DRAW_START_WORD] = 0x100
        struct.pack_into('<I', m, 0x48, 0x100)
        struct.pack_into('<4H', m, 0x100, 2, 0, 2, 0)
        struct.pack_into('<4I', m, 0x110, 0x160, 0, 0x140, 0)
        struct.pack_into('<4f', m, 0x150, 0.0, 0.5, 0.25, 1.0)                 # env entry 1
        struct.pack_into('<8f', m, 0x160, 0.0, 0.0, 0.0, 1.0, 1.0, 0.5, 0.25, 1.0)  # colours 0, 1
        struct.pack_into('<BBHI', m, 0x10, 4, 8, 0, 0x60)
        struct.pack_into('<BBBBHH', m, 0x18, A.OP_LIGHTS, 8, 1 | A.LIGHT_ENV, 0, 7, 1)
        struct.pack_into('<BBBB', m, 0x20, A.OP_PROGRAM, 4, 0x83, 0)
        self.assertEqual(A.env_table(bytes(m), h), [(0.0, 0.0, 0.0), (0.5, 0.25, 1.0)])
        self.assertEqual(A.block_states(bytes(m), h, [0x10]), {0x10: dict(program=0x83, env=(0.5, 0.25, 1.0), light=None, fog=True)})
        # a lit block (0102's deck: op 1 0x81, op 0xb 0x83 mode 4 = colour 0 + the ambient, colour 1 x the diffuse colours)
        struct.pack_into('<BBBBHH', m, 0x18, A.OP_LIGHTS, 8, 3, 4, 0, 1)
        m[0x22] = 0x81
        light = A.block_states(bytes(m), h, [0x10])[0x10]['light']
        self.assertEqual((light['program'], light['flags'], light['mode']), (1, 3, 4))
        self.assertFalse(A.block_states(bytes(m), h, [0x10])[0x10]['fog'], 'mode bit 2: no fog')
        self.assertEqual((light['ambient'], light['diffuse'], light['spec']), ([0.0, 0.0, 0.0, 1.0], [1.0, 0.5, 0.25, 1.0], None))
        m[0x22] = 0x85                                                          # index 5 (UV offset): vc x vf19
        self.assertEqual(A.block_states(bytes(m), h, [0x10])[0x10]['light']['program'], 0)
        m[1] = 5                                                                # version 9005: no tables
        self.assertEqual(A.env_table(bytes(m), h), [])

    def test_skinned_draws_carry_their_state(self):
        # a skinned node's list holds op 1 / 0xb / 8 before the chain (op 5) as a rigid block does, each list its own.
        # Regression: they were left out, and the skinned draws (0102's sails) went out unlit, without fog and without UV moves
        m = bytearray(0x400)
        m[0:2] = bytes((9, 14))
        struct.pack_into('<I', m, 0x48, 0x60)
        struct.pack_into('<4H', m, 0x60, 1, 0, 0, 0)
        struct.pack_into('<4I', m, 0x70, 0x80, 0, 0, 0)
        struct.pack_into('<4f', m, 0x80, 1.0, 0.5, 0.25, 1.0)
        struct.pack_into('<BBHIIff', m, 0x100, 3, 0x14, 0, 0x900, 0, 0.5, 2.0)
        struct.pack_into('<BBBB', m, 0x114, A.OP_PROGRAM, 4, 0xc1, 0)
        struct.pack_into('<BBBBHH', m, 0x118, A.OP_LIGHTS, 8, 2, 0, 0, 0)       # diffuse colour 0, mode 0: fogged
        struct.pack_into('<BBBB4x4f', m, 0x120, 8, 0x18, 0, 0, 0.0, 0.0, 0.5, 0.0)
        struct.pack_into('<BBHI', m, 0x138, 5, 8, 0, 0x200)
        struct.pack_into('<BBHIIff', m, 0x180, 3, 0x14, 0, 0x940, 0, 1.0, 1.0)  # a second list without a state of its own
        struct.pack_into('<BBHI', m, 0x194, 5, 8, 0, 0x200)
        struct.pack_into('<II8x', m, 0x200, A.DMA_REF << 28 | 7, 0x240)
        struct.pack_into('<II8x', m, 0x210, A.DMA_RET << 28, 0)
        struct.pack_into('<I', m, 0x240, A.VIF_UNPACK_V4_32 << 24)
        struct.pack_into('<4I', m, 0x244, 1, 0, 0, 1)                          # one vertex; vf14.w: the flip word
        struct.pack_into('<4f3fI', m, 0x254, 1.0, 2.0, 3.0, 1.0, 0.0, 1.0, 0.0, A.SKIN_LAST | 4)
        struct.pack_into('<3fI4f', m, 0x274, 0.5, 0.25, 1.0, A.SKIN_NO_KICK, 128.0, 64.0, 32.0, 128.0)
        # section 2's lists call their packets by op 2 {2, 0x18, u16 qwc; f32 x 4; u32 packet}, 0564's swinging ropes.
        # Regression: only the chains of op 5 were read
        struct.pack_into('<BBHIIff', m, 0x1a0, 3, 0x14, 0, 0x980, 0, 1.0, 1.0)
        struct.pack_into('<BBBB', m, 0x1b4, A.OP_PROGRAM, 4, 0x41, 0)
        struct.pack_into('<BBH4fI', m, 0x1b8, 2, 0x18, 7, 0.0, 0.0, 0.0, 0.0, 0x240)
        a, b, c = A.skin_parts(bytes(m), dict(lists=[0x100, 0x180, 0x1a0]))
        self.assertEqual((c['program'], c['off'], c['desc'], c['packet'], c['flip']), (0x41, 0x1b8, 0x980, 0x240, 1))
        self.assertEqual((c['pos'].tolist(), c['slots'].tolist()), (a['pos'].tolist(), a['slots'].tolist()))
        self.assertEqual((a['program'], a['fog'], a['off'], a['flip'], a['desc'], a['uvscale']), (0xc1, True, 0x138, 1, 0x900, (0.5, 2.0)))
        self.assertEqual((a['light']['program'], a['light']['diffuse']), (1, [1.0, 0.5, 0.25, 1.0]))
        self.assertEqual(a['uv_anim'], dict(mode=0, cols=0, values=[0.0, 0.0, 0.5, 0.0], at=0x128, sphere=None, table=False))
        self.assertEqual((a['slots'].tolist(), a['adc'].tolist(), a['col'].tolist()), ([1], [True], [[128.0, 64.0, 32.0, 128.0]]))
        self.assertEqual((b['program'], b['light'], b['fog'], b['uv_anim'], b['desc']), (None, None, False, None, 0x940))

    def test_a_normal_of_exponent_255_is_a_number(self):
        # the VU knows no NaN: 0414's node 162 holds twelve normals of 0xffc00000 x 3.  Regression: they went out as NaN, and
        # Godot drew their triangles without a normal
        got = A.vu_numbers(np.array([0xffc00000, 0x7fc00000, 0x7f800000, 0x3f800000], '<u4').view('<f4'))
        self.assertEqual(got.tolist(), [-A.VU_BIG, A.VU_BIG, A.VU_BIG, 1.0])
        self.assertTrue(np.isfinite(np.float32(A.VU_BIG) ** 2 * 3))

    def test_stage_object_record(self):
        # {u8 2, u8 nt, u8 np, u8 type; u32 matrix; f32 a, b; nt x {kind, descriptor}; np x u32 point}
        m = bytearray(0x200)
        h = dict(node_count=1)
        struct.pack_into('<I', m, A.NODE_TABLE, 0x100)
        struct.pack_into('<BBBBIff', m, 0x100, A.NODE_OBJECT, 1, 1, 4, 0x140, 0.5, 0.25)
        struct.pack_into('<III', m, 0x110, 6, 0x1230, 0x180)
        m[0x140:0x180] = np.eye(4, dtype='<f4').tobytes()
        struct.pack_into('<8f', m, 0x180, 1, 2, 3, 1, 0.5, 0, 0, 0)
        o = A.stage_objects(bytes(m), h)
        self.assertEqual(len(o), 1)
        self.assertEqual((o[0]['type'], o[0]['a'], o[0]['b'], o[0]['textures']), (4, 0.5, 0.25, [(6, 0x1230)]))
        self.assertEqual(o[0]['points'], [[1.0, 2.0, 3.0, 1.0, 0.5, 0.0, 0.0, 0.0]])
        self.assertEqual(o[0]['matrix'][0], 1.0)

    def test_segment_records(self):
        # segment 0 = the A record, segment 1 = node 0 of its list; both {master list, next, base|count, tracks, ntracks}
        pk = make_pack(101)
        segs = A.a2_gstx.parse(pk)['segments']
        self.assertEqual([[r['start'] for r in g] for g in segs], [[0x20, 0x40]])
        self.assertEqual([len(r['tracks']) for r in segs[0]], [0, 1])
        self.assertEqual(len(segs[0][1]['tracks'][0]), 2)

    def test_texcoord_scale(self):
        # bind floats are in units of the TEX0 size (tw = th = 10 placeholder): a 64/1024 window of a 512x256 sheet is one
        # 8x4 sprite cell; 96/1024 on a 32x32 texture tiles it 3 times (a4/0102 sea); real TEX0 size 32x16 -> f itself
        tex = lambda tw, th: dict(tw=tw, th=th)                                   # noqa: E731
        self.assertEqual(A.texcoord_scale((0.0625, 0.0625), dict(tex0=tex(10, 10), w=512, h=256)), (0.125, 0.25))
        self.assertEqual(A.texcoord_scale((0.09375, 0.09375), dict(tex0=tex(10, 10), w=32, h=32)), (3.0, 3.0))
        self.assertEqual(A.texcoord_scale((0.125, 0.125), dict(tex0=tex(10, 10), w=128, h=128)), (1.0, 1.0))
        self.assertEqual(A.texcoord_scale((1.0, 3.0), dict(tex0=tex(5, 4), w=32, h=16)), (1.0, 3.0))

    def test_alpha_write(self):
        self.assertEqual(A.alpha_write(0x50000), -1)          # z test GEQUAL, no alpha test: every pixel writes As
        self.assertEqual(A.alpha_write(0x5002d), 2)           # GREATER 2/128 (AFAIL KEEP): where As > 2
        self.assertIsNone(A.alpha_write(0x53001))             # ATST NEVER, AFAIL RGB_ONLY: no alpha written
        self.assertEqual(A.alpha_write(0x5000b | 0x80 << 4), 0x7f)    # GEQUAL 0x80: where As > 0x7f
        self.assertEqual(A.alpha_write(0x5100b | 0x80 << 4), -1)      # AFAIL FB_ONLY: the failing pixels write all the same
        self.assertEqual(A.alpha_write(0x51001), -1)          # NEVER with FB_ONLY: the frame written all the same
        self.assertEqual(A.alpha_write(None), -1)

    def test_blend_state(self):
        # ALPHA_1 = A | B<<2 | C<<4 | D<<6;  TEST_1 0x5002d = ATE, GREATER, AREF 2;  0x53001 = ATST NEVER, AFAIL RGB only
        # the second value: the lowest As / 128 the alpha test draws, None without one.  Regression: it was AREF / 128 for GREATER
        # too, so the glb's alphaCutoff (drawn from it on) let the texels at 2 through
        self.assertEqual(A.blend_state(0x44, 0x5002D), ('blend', 3 / 128))     # (Cs-Cd)*As+Cd, As > 2
        self.assertEqual(A.blend_state(0x0A, 0x5000b | 0x80 << 4), ('opaque', 1.0))    # GEQUAL 0x80
        self.assertEqual(A.blend_state(0x0A, 0x5102D), ('opaque', None))       # AFAIL FB_ONLY: the failing pixels are drawn too
        self.assertEqual(A.blend_state(0x0A, 0x50000), ('opaque', None))       # Cs
        self.assertEqual(A.blend_state(0x48, 0x53001), ('add', None))          # Cs*As+Cd
        self.assertEqual(A.blend_state(0x58, 0x50000), ('add', None))          # Cs*Ad+Cd
        self.assertEqual(A.blend_state(0x42, 0x50000), ('sub', None))          # Cd-Cs*As
        self.assertEqual(A.blend_state(0x89, 0x50000), ('mul', None))          # Cd*As
        self.assertEqual(A.blend_state(0x09, 0x50000), ('over', None))         # Cs+Cd*As (0102's gate shadow; regression: 'mul')
        self.assertEqual(A.blend_state(None, None), ('opaque', None))
        pk = make_pack(101, 0x48)
        self.assertEqual(A.decode_textures(pk, dict(pack_start=0, footer=len(pk)))[0][0]['blend'], ('add', None))


class CollisionTests(unittest.TestCase):
    def test_roundtrip(self):
        ncol, ntri, ncell = 2, 1, 1
        hdr = struct.pack('<7f', 16.0, -16.0, -17.0, 16.0, 17.0, 32.0, 34.0) + struct.pack('<4H', ncol, ntri, ncell, 0x0301)
        payload = 0x30 + 16 * ncol + 64 * ncell + 64 * ntri
        hdr += struct.pack('<I', payload) + bytes([14, 12, 0xD4, 7, 6, 5, 4, 0])
        rows = b''.join(struct.pack('<6HI', a, b, a + b, d, a + b + d, 0, 0xCDCDCDCD) for a, b, d in ((0, 1, 0), (1, 0, 0)))
        cell = struct.pack('<2f', -16.0, 0.0) + struct.pack('<2H', 0, 0xFFFF) + b'\xcd' * 52
        tri = b''.join(struct.pack('<3fI', x, 15.0, z, 0) for x, z in ((0, 0), (1, 0), (0, 1))) + struct.pack('<4f', 0, 1, 0, -15)
        b = hdr + rows + cell + tri
        c = A.parse_collision(b + b'\0' * (-len(b) % 0x80))
        self.assertEqual((c['ncol'], c['ntri'], c['ncell']), (2, 1, 1))
        self.assertAlmostEqual(c['verts'][0][1][0], 1.0)
        self.assertAlmostEqual(c['plane'][0][3], -15.0)
        self.assertEqual(c['stamp'], '2004-12-14 04:05:06')

    def test_bad_layout(self):
        with self.assertRaises(Exception):
            A.parse_collision(b'\0' * 0x80)


class TrackTests(unittest.TestCase):
    def test_track(self):
        frames = 3
        data = np.arange(frames * 6, dtype='<f4').tobytes()
        blk = struct.pack('<HHIfIIIII', 1, 2, frames, 0.9, 1, 0, 128, frames * 24, 0) + data
        head = struct.pack('<II', 1, 1) + struct.pack('<II', 0, len(blk)) + b'\0' * (0x48 - 16)
        t = A.parse_track(head + blk)
        self.assertEqual(t['frames'], 3)
        np.testing.assert_allclose(t['blocks'][0]['target'][1], [9, 10, 11])
        with self.assertRaises(ValueError):
            A.parse_track(head + blk[:-4])


class CatalogTests(unittest.TestCase):
    def test_a_camera_track_row_has_the_headers_columns(self):
        # regression: with the author tag's column gone from the header, the camera track rows kept its empty cell
        track = make_track()
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, '0001.bin'), 'wb') as f:
                f.write(track)
            out = os.path.join(d, 'cat.csv')
            with contextlib.redirect_stdout(io.StringIO()):
                A.cmd_catalog(d, out)
            with open(out, newline='') as f:
                rows = list(csv.reader(f))
        header, row = rows
        self.assertEqual(row[:3], ['1', str(len(track)), 'camera_track'])
        # the track's columns under their own names (the role's text, last, has unquoted commas)
        self.assertEqual(row[header.index('track_frames'):header.index('track_md5')], ['2', '1'])
        self.assertTrue(row[header.index('role')].startswith('camera path'), row)


class ClosedFileTests(unittest.TestCase):
    """The commands close every file they open.  Under -W error an unclosed one raises its ResourceWarning in a finalizer,
    which only prints it and the run passes: the warnings are recorded instead."""

    def assert_closes(self, run):
        with warnings.catch_warnings(record=True) as seen, contextlib.redirect_stdout(io.StringIO()):
            warnings.simplefilter('always', ResourceWarning)
            run()
        self.assertEqual([str(w.message) for w in seen if w.category is ResourceWarning], [])

    def test_catalog_and_track(self):
        with tempfile.TemporaryDirectory() as d:
            src = os.path.join(d, '0001.bin')
            with open(src, 'wb') as f:
                f.write(make_track())
            for argv in (['catalog', d, os.path.join(d, 'cat.csv')], ['track', src, os.path.join(d, 'track.csv')],
                         ['track', src]):
                with self.subTest(argv=argv):
                    self.assert_closes(lambda: A.main(['a4_parse.py', *argv]))

    def test_export(self):
        stage = dict(header=dict(pack_start=0), descs=[], packets=[], draws=[], collision=dict(verts=[np.eye(3)]))
        with tempfile.TemporaryDirectory() as d:
            for name, data in (('0000.bin', b''), ('0001.bin', make_track())):
                with open(os.path.join(d, name), 'wb') as f:
                    f.write(data)
            out = os.path.join(d, 'out')
            with mock.patch.object(A, 'parse_stage', return_value=stage), mock.patch.object(A, 'wire_png'):
                self.assert_closes(lambda: A.export_stage(os.path.join(d, '0000.bin'), out))
            self.assertEqual(sorted(os.listdir(out)), ['camera_track_slot+1.csv', 'collision.obj', 'stage.mtl', 'stage.obj'])


class WindTests(unittest.TestCase):
    @staticmethod
    def blob(records):
        """Model blob with node records at 0x80 + 0x20 i and their matrices at 0x200 + 0x40 i."""
        m = bytearray(0x200 + 0x40 * len(records))
        struct.pack_into('<%dI' % len(records), m, A.NODE_TABLE, *[0x80 + 0x20 * i for i in range(len(records))])
        for i, (kind, typ, strength, period, z_row) in enumerate(records):
            p = 0x200 + 0x40 * i
            struct.pack_into('<4BIff', m, 0x80 + 0x20 * i, kind, 0, 0, typ, p, strength, period)
            struct.pack_into('<3f', m, p + 0x20, *z_row)
        return bytes(m), dict(node_count=len(records))

    def test_wind_record(self):
        m, h = self.blob([(4, 5, 9.0, 9.0, (1, 0, 0)), (2, 4, 9.0, 9.0, (1, 0, 0)), (2, 5, 3.5, 4.0, (0.6, 0.0, -0.8))])
        w = A.stage_wind(m, h)
        assert w is not None
        self.assertEqual((w['strength'], w['period']), (3.5, 4.0))       # kind 4 / object type 4 are not wind
        np.testing.assert_allclose(w['dir'], (0.6, 0.0, -0.8), atol=1e-7)

    def test_last_wind_record_wins(self):
        m, h = self.blob([(2, 5, 1.0, 2.0, (0, 0, 1)), (2, 5, 8.0, 1.0, (0, 0, -1))])
        w = A.stage_wind(m, h)
        assert w is not None
        self.assertEqual(w['strength'], 8.0)            # every constructor call overwrites WindRoot +0xf0

    def test_no_wind(self):
        m, h = self.blob([(4, 5, 1.0, 1.0, (0, 0, 1))])
        self.assertIsNone(A.stage_wind(m, h))


class GimmickTests(unittest.TestCase):
    """Node record kind 4 (stage-geometry.md 3.1): the weight words at a round start."""
    REC, HDR, WORD = 0x100, 0x1000, 0x1400

    @classmethod
    def blob(cls, records):
        """records: (type, group, level, weight A); record i at REC + 0x60 i, its array header at HDR + 0x20 i, whose weight
        word WORD + 4 i holds 0.5 in the file."""
        m = bytearray(0x1800)
        struct.pack_into('<%dI' % len(records), m, A.NODE_TABLE, *[cls.REC + 0x60 * i for i in range(len(records))])
        for i, (typ, group, level, wa) in enumerate(records):
            o, hdr = cls.REC + 0x60 * i, cls.HDR + 0x20 * i
            struct.pack_into('<4B2BHff', m, o, A.NODE_GIMMICK, typ, 1, 0, 0, group, level, wa, 2.0)
            struct.pack_into('<I', m, o + 0x58, hdr)
            struct.pack_into('<4If', m, hdr, 0, 0, 0, cls.WORD + 4 * i, 1.0)
            struct.pack_into('<f', m, cls.WORD + 4 * i, 0.5)
        return bytes(m), dict(node_count=len(records))

    def weights(self, records):
        m, h = self.blob(records)
        return {(a - self.WORD) // 4: v for a, v in A.round_weights(m, h).items()}

    def test_types_1_to_4(self):
        w = self.weights([(1, 0, 0, 0.75), (1, 3, 1, 0.75), (2, 0, 0, 0.75), (3, 0, 0, 0.75), (4, 1, 0, 0.75), (0, 0, 0, 0.75)])
        # type 1: weight A in the list, 0 in a group (the reset hides group members); 2 / 4: 0; 3 and 0 keep the file value
        self.assertEqual(w, {0: 0.75, 1: 0.0, 2: 0.0, 4: 0.0})

    def test_group_tables_are_full(self):
        # 16 groups of at most 4 members: a rejected type 1 keeps weight A (written by its constructor)
        recs = [(1, g, 1, 0.75) for g in range(16)] + [(1, 16, 1, 0.75)] + [(1, 0, 1, 0.75)] * 3 + [(1, 0, 2, 0.75)]
        w = self.weights(recs)
        self.assertEqual(w[16], 0.75)
        self.assertEqual([w[17], w[18], w[19], w[20]], [0.0, 0.0, 0.0, 0.75])

    def test_breakables(self):
        recs = [(8, 0, 0, 0.75)] * 4 + [(8, 0, 1, 0.75), (8, 0, 3, 0.75), (8, 0, 7, 0.25)]
        recs += [(8, g, 2, 0.75) for g in (1, 2, 3, 4)]
        w = self.weights(recs)
        # level 0..2: 0 (debris, at most 3 per group and level, 4 groups); level >= 3: weight A; a rejected piece keeps the file
        self.assertEqual([w.get(i) for i in range(7)], [0.0, 0.0, 0.0, None, 0.0, 0.75, 0.25])
        self.assertEqual([w.get(i) for i in range(7, 11)], [0.0, 0.0, 0.0, None])


class ModelTableTests(unittest.TestCase):
    """The model's weight-word / matrix tables (header +0x44 / +0x40) the lightning indexes (FUN_00158328)."""

    @staticmethod
    def blob(version):
        m = bytearray(0x200)
        m[0], m[1] = divmod(version, 1000)
        struct.pack_into('<II', m, A.MODEL_MATS, 0x100, 0x80)
        struct.pack_into('<4I', m, 0x80, 3, 0x1434, 0x1448, 0x144c)              # count, word addresses
        struct.pack_into('<5I', m, 0x100, 2, 0x3a2c, 0x8f80, 0x3724, 0x8060)    # count, {stream entry, world matrix}
        return bytes(m)

    def test_tables_by_version(self):
        self.assertEqual(A.model_tables(self.blob(9014)), dict(words=[0x1434, 0x1448, 0x144c], mats=[0x8f80, 0x8060]))
        self.assertEqual(A.model_tables(self.blob(9004)), dict(words=[], mats=[0x8f80, 0x8060]))   # words above 9004 only
        self.assertEqual(A.model_tables(self.blob(9003)), dict(words=[], mats=[]))


class MoverTests(unittest.TestCase):
    """Node record kind 3 (stage-geometry.md 3.1): the kind-3 movers and their spline paths."""

    @staticmethod
    def blob(kind=-1):
        """One mover (id 2, flags 0x87, speed 0.5, target 0x400) with two paths of one segment each: path 0 -> path 1 (an entry
        of `kind`), path 1 -> path 0 (fixed); path 0 lists the weight word 0x500."""
        m = bytearray(0x800)
        struct.pack_into('<I', m, A.NODE_TABLE, 0x100)
        struct.pack_into('<BBHf3I', m, 0x100, A.NODE_MOVER, 2, 0x87, 0.5, 0x140, 0x400, 0x180)
        struct.pack_into('<B3xII', m, 0x140, 2, 0x180, 0x1c0)
        for k, (path, nxt, words) in enumerate(((0x180, 0x1c0, 0x260), (0x1c0, 0x180, 0x268))):
            pts = 0x300 + 0x80 * k
            struct.pack_into('<4Bf8x5I', m, path, 0, 1, 1, 2, 1.25, pts, pts + 0x20, pts + 0x40, words, 0x200 + 8 * k)
            struct.pack_into('<8f', m, pts, 0, 0, 0, 1.0 / 60, 3 + k, 0, 0, 1.0 / 60)
            struct.pack_into('<bBxxI', m, 0x200 + 8 * k, kind if k == 0 else -1, 1, nxt)
        struct.pack_into('<B3xI', m, 0x260, 1, 0x500)
        return bytes(m), dict(node_count=1)

    def test_record(self):
        mv, = A.movers(*self.blob())
        self.assertEqual((mv['index'], mv['id'], mv['flags'], mv['speed'], mv['target'], mv['start']), (0, 2, 0x87, 0.5, 0x400, 0))
        p0, p1 = mv['paths']
        self.assertEqual((p0['first'], p0['segments'], p0['speed'], p0['words']), (0, 1, 1.25, [0x500]))
        self.assertEqual(len(p0['points']), 8)          # segments + 1 points of 4 floats; w = the point's rate
        self.assertEqual(p1['points'][4], 4.0)
        self.assertEqual((p0['branches'], p1['branches'], p1['words']), ([dict(kind=-1, paths=[1])], [dict(kind=-1, paths=[0])], []))

    def test_unknown_entry_kind(self):
        with self.assertRaises(ValueError):
            A.movers(*self.blob(kind=2))


@unittest.skipUnless(os.environ.get('SC3_A4_DIR'), 'set SC3_A4_DIR to validate real files')
class RealFiles(unittest.TestCase):
    def test_all(self):
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        n_stage = n_track = nd = miss = anim = 0
        for slot, b in files.items():
            if A.parse_container(b):
                st = A.parse_stage(b)
                self.assertEqual(st['errors'], [], slot)
                self.assertTrue(st['packets'], slot)
                nd += len(st['descs'])
                miss += sum(1 for d in st['descs'] if d['rgba'] is None)
                anim += sum(1 for d in st['descs'] if d['anim'] is not None)
                n_stage += 1
            else:
                A.parse_track(b)
                n_track += 1
        self.assertEqual((n_stage, n_track), (65, 116))
        self.assertEqual((nd, miss, anim), (5946, 0, 68))     # 68 descriptors show frame 0 of a flip-book (56 tracks)

    def test_texture_animation(self):
        # every flip-book track has its draw tuple (0x14) and counter; 1,942 blocks animate their UVs with an op 8 of their own,
        # each with its op 6 (the bounding sphere the walker tests first) before it, 759 of 22 stages by the UV table (op 9)
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        books = uv = table = tables = 0
        for slot, b in files.items():
            if A.parse_container(b):
                st = A.parse_stage(b)
                books += len(st['flipbooks'])
                for d in st['descs']:
                    if d['anim'] is not None:
                        self.assertIn(d['anim'], st['flipbooks'], slot)
                        self.assertEqual(len(d['frames']), st['flipbooks'][d['anim']]['count'], slot)
                anims = {d['block']: d['uv_anim'] for d in st['draws'] if d['uv_anim']}
                uv += sum(not a['table'] for a in anims.values())
                table += sum(a['table'] for a in anims.values())
                tables += any(a['table'] for a in anims.values())
                self.assertTrue(all((a['sphere'] is None) == a['table'] for a in anims.values()), slot)
        self.assertEqual((books, uv, table, tables), (56, 1942, 759, 22))

    def test_fog_follows_the_micro_program(self):
        # op 0xb's mode bit 2 clear (the draw takes the GS fog) <=> op 1's index 0 .. 5 (no 0x80) <=> the packet's PRIM has FGE
        fge = 0x20
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        n = collections.Counter()
        for slot, b in files.items():
            if A.parse_container(b):
                st = A.parse_stage(b, deep=False)
                table = A.split(b)[A.CHUNK_LIGHT]
                on = struct.unpack_from('<H', table, 2)[0] != 0 and max(struct.unpack_from('<2f', table, 0x14)) >= 0.01
                prim = {p['start']: p['prim'] for p in st['packets']}
                for d in st['draws']:
                    if d['program'] is None:
                        continue
                    self.assertEqual(d['fog'], d['program'] & 0x80 == 0, (slot, d['off']))
                    self.assertEqual(d['fog'], bool(prim[d['packet']] & fge), (slot, d['off']))
                    n['fogged'] += d['fog']
                    n['on'] += d['fog'] and on
                n['stages'] += on
        self.assertEqual((n['fogged'], n['on'], n['stages']), (35305, 29730, 41))

    def test_stage_objects(self):
        # 274 effect records (stage-geometry.md 3.1); every lens flare (type 4) has its sun as point 0 and textures
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        objs = [o for b in files.values() if A.parse_container(b) for o in A.parse_stage(b, deep=False)['objects']]
        self.assertEqual(len(objs), 274)
        flares = [o for o in objs if o['type'] == 4]
        self.assertEqual(len(flares), 23)
        self.assertTrue(all(o['points'] and len(o['textures']) >= 8 for o in flares))

    def test_env_passes(self):
        # every draw of VU1 program 3 (the sphere env map) has an env factor from its op 0xb (stage-geometry.md 4.2)
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        env = missing = 0
        for b in files.values():
            if A.parse_container(b):
                for d in A.parse_stage(b, deep=False)['draws']:
                    if d['program'] is not None and d['program'] & a5.PROGRAM_INDEX == a5.PROGRAM_ENV:
                        env += 1
                        missing += d['env'] is None
        self.assertEqual((env, missing), (7187, 0))

    def test_stage_wind(self):
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        winds = {s: A.parse_stage(b, deep=False)['wind'] for s, b in files.items() if A.parse_container(b)}
        self.assertEqual(sorted(s for s, w in winds.items() if w is None), [550, 764, 778])
        for s, w in winds.items():
            if w:
                self.assertAlmostEqual(float(np.linalg.norm(w['dir'])), 1.0, places=5, msg=s)
                self.assertTrue(0.0 <= w['strength'] <= 10.0 and 0.0 <= w['period'] <= 12.0, s)
        np.testing.assert_allclose(winds[102]['dir'], (-0.48508736, -0.17168991, -0.85744554), atol=1e-7)
        self.assertEqual((winds[102]['strength'], winds[102]['period']), (5.0, 5.0))

    def test_0102_sea_and_spray(self):
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0102.bin'), 'rb') as f:
            st = A.parse_stage(f.read())
        d = st['descs']
        self.assertEqual([d[k]['anim'] for k in (7, 8, 12)], [0, 1, 1])       # idx 74 / 75: 32-frame flip-books
        self.assertEqual(d[8]['blend'][0], 'add')
        self.assertEqual(d[15]['blend'][0], 'add')                           # spray: black + white streaks, Cs*As+Cd
        sea = d[8]['rgba'][..., :3].astype(int)
        self.assertGreater(sea[..., 2].mean(), sea[..., 1].mean())          # dark blue water (was green/tan noise)

    def test_walls(self):
        """Gimmick types 1..4 (the breakable walls, stage-geometry.md 3.1): 0130's fence (3 intact looks, 6 piece sets of 7..16
        bones, 2 marks of group 4), 0202's pieces with three secondary groups (10 points: (10 - 1) // 3)."""
        def walls(name):
            with open(os.path.join(os.environ['SC3_A4_DIR'], name), 'rb') as f:
                st = A.parse_stage(f.read(), deep=False)
            return st['anim']['walls']
        w = walls('0130.bin')
        self.assertEqual([x['type'] for x in w].count(2), 6)
        self.assertEqual([x['group'] for x in w if x['type'] == 4], [4, 4])
        self.assertEqual(sorted(x['nbones'] for x in w if x['type'] == 2), [7, 7, 9, 11, 12, 16])
        fence = [x for x in w if x['type'] == 1 and x['group'] == 1]
        self.assertEqual(sorted((x['a'], x['b']) for x in fence), [(0.0, 1.0), (1.0, 0.0), (1.0, 0.0)])   # intact x2, broken
        self.assertTrue(all(len(x['bones']) == x['nbones'] for x in w))
        pieces = [x for x in walls('0202.bin') if x['type'] == 2 and len(x['points']) == 10]
        self.assertTrue(pieces)
        self.assertEqual(len(pieces[0]['points'][0]), 8)

    def test_0344_lightning_tables(self):
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0344.bin'), 'rb') as f:
            st = A.parse_stage(f.read(), deep=False)
        self.assertEqual(st['model_tables'], dict(words=[0x1434, 0x1448, 0x144c, 0x1450], mats=[0x8f80, 0x8060]))
        progs = repr(st['anim']['programs'])
        for w in (0x1448, 0x144c, 0x1450):                                     # the words type 23 writes are program operands
            self.assertIn(str(w), progs)
        self.assertIn([6, 0x8060], st['anim']['stream'])                       # the matrices are node world matrices
        self.assertEqual(sorted(o['type'] for o in st['objects'] if o['type'] in (2, 23)), [2, 23, 23])

    def test_every_draw_has_a_node(self):
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        n, undrawn = 0, collections.Counter()
        for slot, b in files.items():
            if A.parse_container(b):
                st, m = A.parse_stage(b, deep=False), split(b)[A.CHUNK_MODEL]
                commands = A.scan_commands(m, st['header'], st['packets'])
                n += len(commands)
                undrawn[slot] = len({d['off'] for d in commands} - {d['off'] for d in st['draws']})
        self.assertEqual((n, +undrawn), (82617, {442: 8, 564: 2}))       # the null program's nodes alone (test_section_2)

    def test_stage_anim_of_every_stage(self):
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        for slot, b in files.items():
            if not A.parse_container(b):
                continue
            st = A.parse_stage(b, deep=False)
            an = st['anim']
            self.assertEqual(len(an['anims']), 1, slot)
            self.assertEqual(an['anims'][0]['records'][-1], 0, slot)                # parsed up to the terminator
            weights = {e[1] for e in an['stream'] if e[0] == 10}
            for d in st['draws']:                                                     # every drawn node has its weight word
                self.assertIn(an['nodes'][d['node']]['weight'], weights, slot)
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0102.bin'), 'rb') as f:
            an = A.parse_stage(f.read(), deep=False)['anim']
        self.assertEqual(an['anims'][0]['channels'], [51, 0, 9])
        self.assertEqual((len(an['nodes']), len(an['programs']), an['occluders'][0]['n']), (159, 100, 7))   # 99 + the motion's
        # the instance motion (node record kind 5): one rocking record turns the matrix pair the (0xd) tuple names
        mo = an['motions'][0]
        self.assertEqual((mo['channels'], mo['pair'], mo['records'][0]), ([0, 0, 1], 0x13e0, 9))
        self.assertEqual(an['programs'][mo['program']], [[0x41, 0, 0, 0]])
        self.assertIn(0x13e0 + 0x40, an['mats'])
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0428.bin'), 'rb') as f:
            an = A.parse_stage(f.read(), deep=False)['anim']
        reads_pair = [e for p in an['programs'] for e in p if e[1] == 1 and e[4] == an['motions'][0]['pair'] + 0x40]
        self.assertEqual(len(reads_pair), 160)                                  # the floating platform of 0428

    def test_section_2(self):
        # 0564's ropes: three nodes of seven op-2 packets swing with the sails' springs; the static set of the node after them
        # and 0442's two nodes stand under the null program
        got = {}
        for slot, null in (('0564', [76]), ('0442', [371, 372])):
            with open(os.path.join(os.environ['SC3_A4_DIR'], slot + '.bin'), 'rb') as f:
                b = f.read()
            st, m = A.parse_stage(b, deep=False), split(b)[A.CHUNK_MODEL]
            self.assertEqual(st['errors'], [])
            nodes = A.node_streams(m, st['header'])[2]
            self.assertEqual({i: nodes[i]['blocks'] for i in null}, {i: [] for i in null})
            self.assertFalse(set(null) & {dr['node'] for dr in st['draws']})
            self.assertNotIn(None, {dr['node'] for dr in st['draws']})
            got[slot] = {i: [len(p['counts']) for p in A.skin_parts(m, n['skin'])] for i, n in enumerate(nodes)
                         if n['section'] == 2 and 'skin' in n}
        self.assertEqual({k: sum(v.values(), []) for k, v in got.items()}, {'0564': [32, 30, 32, 32, 14, 33, 31], '0442': []})
        self.assertEqual(sorted(got['0564']), [73, 74, 75])

    def test_gimmick_round_weights(self):
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        sections, words, changed = collections.Counter(), 0, 0
        for slot, b in files.items():
            if not A.parse_container(b):
                continue
            an = A.parse_stage(b, deep=False)['anim']
            sections.update(n['section'] for n in an['nodes'])
            words += len(an['round_weights'])
            self.assertLessEqual(set(an['round_weights']), set(an['consts']), slot)     # every weight word is read by a program
            changed += sum(an['consts'][a][0] != v for a, v in an['round_weights'].items())
        self.assertEqual(sections, {0: 5644, 1: 4261, 2: 6})         # incl. 22 GS-state preambles
        self.assertEqual((words, changed), (414, 238))
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0400.bin'), 'rb') as f:
            b = f.read()
        m = split(b)[A.CHUNK_MODEL]
        g = [x for x in A.gimmicks(m, A.parse_header(m)) if x['type'] == 8]
        self.assertEqual([(x['index'], x['level'], x['array'], x['weight_word']) for x in g],
                         [(11, 1, 0x3900, 0xbc8), (12, 2, 0x4190, 0xbcc), (13, 2, 0x4220, 0xbd0)])
        # the capture of a bout on 0400 holds 0 at 0xbc8 (nodes 137..145 hidden): debris waits for a hit
        self.assertEqual(A.parse_stage(b, deep=False)['anim']['round_weights'], {0xbc8: 0.0, 0xbcc: 0.0, 0xbd0: 0.0})

    def test_movers(self):
        """The kind-3 movers: 33 records on 10 stages.  Their paths are C1 cubic splines through the points (chord i + 1 =
        point i + 1 - point i, the curve terms of a natural spline: b_i + 4 b_(i+1) + b_(i+2) = chord_(i+2) - chord_(i+1)),
        every clip player of variant 2 / 3 finds its mover, and the weight words of the paths (0074, 0310) are operands of the
        node programs."""
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        counts, worst, words = {}, [0.0, 0.0], {}
        for slot, b in files.items():
            if not A.parse_container(b):
                continue
            m = split(b)[A.CHUNK_MODEL]
            h = A.parse_header(m)
            mvs = A.movers(m, h)
            if not mvs:
                continue
            counts[slot] = len(mvs)
            for mv in mvs:
                for p in mv['paths']:
                    P, C, B = (np.array(p[k], float).reshape(-1, 4)[:, :3] for k in ('points', 'chords', 'curves'))
                    for i in range(p['first'], p['segments']):
                        worst[0] = max(worst[0], np.abs(C[i + 1] - (P[i + 1] - P[i])).max())
                        if i + 2 <= p['segments']:
                            worst[1] = max(worst[1], np.abs(B[i] + 4 * B[i + 1] + B[i + 2] - (C[i + 2] - C[i + 1])).max())
            ids = {mv['id'] for mv in mvs}
            for pl in A.gimmick_players(m, h):
                if pl['variant'] in (2, 3):
                    self.assertIn(pl['mover'], ids, '%04d record %d' % (slot, pl['index']))
            sa = A.stage_anim(m, h)
            words[slot] = sum(w in sa['consts'] for w in {w for mv in mvs for p in mv['paths'] for w in p['words']})
            self.assertTrue(all(mv['target'] in sa['mats'] for mv in mvs))
        self.assertEqual(counts, {0: 3, 14: 4, 21: 4, 28: 1, 74: 1, 270: 4, 310: 1, 508: 3, 522: 4, 564: 8})
        self.assertLess(worst[0], 1e-5)
        self.assertLess(worst[1], 5e-5)
        self.assertEqual({s: n for s, n in words.items() if n}, {74: 119, 310: 70})     # of 130 / 72 words

    def test_gimmick_players(self):
        """The clip players (gimmick type 0): every clip decodes, and the file's array holds the pose of one clip frame, so the
        export's translations / quaternions and the bone order reproduce it (bone slot k = (q_k | t_k) x parent, row vectors)."""
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        players = {}
        for slot, b in files.items():
            if A.parse_container(b):
                m = split(b)[A.CHUNK_MODEL]
                players[slot] = (m, A.gimmick_players(m, A.parse_header(m)))
        self.assertEqual(sum(len(p) for _, p in players.values()), 90)        # 82 of type 0, 7 of type 16 (switched), 1 of type 7
        self.assertEqual(sorted((s, len([p for p in pls if p['switched']])) for s, (_, pls) in players.items()
                                if any(p['switched'] for p in pls)), [(522, 5), (592, 1), (688, 1)])
        self.assertEqual([(s, p['index']) for s, (_, pls) in sorted(players.items()) for p in pls if p.get('lighted')],
                         [(236, 14)])                               # type 7: engine/clip_lights.gd's two lights
        for slot, index, frame in ((270, 39, 0), (564, 33, 0), (522, 11, 0), (14, 44, 63), (40, 109, 0)):
            m, pls = players[slot]
            pl = next(p for p in pls if p['index'] == index)
            c = pl['clips'][0]
            mat = lambda a: np.array(struct.unpack_from('<16f', m, a), float).reshape(4, 4)  # noqa: E731
            out = {-1: mat(pl['base'] - 0x40)}
            for k, parent in pl['bones']:
                x, y, z, w = c['q'][frame, k]
                L = np.eye(4)
                L[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)],      # rows = R^T
                                      [2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)],
                                      [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)]])
                L[3, :3] = c['t'][frame, k]
                out[k] = L @ out[parent]
                np.testing.assert_allclose(out[k], mat(pl['base'] + 0x40 * k), atol=2.1e-3, err_msg='%04d %d' % (slot, index))
        pl = next(p for p in players[778][1] if p['index'] == 9)
        self.assertEqual((pl['variant'], pl['clips'][0]['frames'], pl['bones'][:2]), (4, 1201, [(0, -1), (1, 0)]))

    def test_screen_filters(self):
        # node record kind 6 (stage-geometry.md 3.1): 25 soft glows (type 1) and 4 distortion grids (type 2), one per stage
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        kinds = {}
        for slot, b in files.items():
            if A.parse_container(b):
                m = split(b)[A.CHUNK_MODEL]
                for f in A.screen_filters(m, A.parse_header(m)):
                    kinds[slot] = f
        self.assertEqual(sorted(s for s, f in kinds.items() if f['type'] == A.FILTER_HAZE), [310, 324, 331, 400])
        self.assertEqual(sum(f['type'] == A.FILTER_GLOW for f in kinds.values()), 25)
        self.assertEqual(kinds[14]['cfg'], [60, 0, 72, 2])
        np.testing.assert_allclose(kinds[14]['params'][:3], (0.6, 0.6, 1.0), atol=1e-6)

    def test_0102_gate_stands_at_the_stern(self):
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0102.bin'), 'rb') as f:
            st = A.parse_stage(f.read(), deep=False)
        blocks = {d['block']: d['matrix'] for d in st['draws']}
        np.testing.assert_allclose(blocks[0x22c50][3], (0, 2.032, -7.990, 1), atol=1e-3)   # the panel was drawn at the origin
        np.testing.assert_allclose(blocks[0x23030][3], (0, 2.084, -8.063, 1), atol=1e-3)   # its studs


if __name__ == '__main__':
    unittest.main()
