#!/usr/bin/env python3
"""Unit tests for tools/a5_parse.py (skinning, bind pose, node scan).  Synthetic data always; with SC3_A5_DIR=<dir with NNNN.bin>
the real Mitsurugi model (0008) and its clips (0608) are validated too.

    python3 -I tools/test_a5_parse.py
"""
import os
import pathlib
import struct
import sys
import types
import unittest
from typing import Any, cast

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a5_parse as A  # noqa: E402
from chunks import split  # noqa: E402


def rot(axis, ang):
    axis = np.asarray(axis, float) / np.linalg.norm(axis)
    K = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + np.sin(ang) * K + (1 - np.cos(ang)) * K @ K


def mat(R, t):
    M = np.eye(4)
    M[:3, :3] = R
    M[:3, 3] = t
    return M


def synthetic_model(seed=1, nverts=60):
    """Chain root(0) -> 1 -> 2 with an authoring bind pose B; vertices stored like the game: p_i = w_i * B_i^-1 v, n_i = w_i * R_i^T n."""
    rng = np.random.default_rng(seed)
    bones = [dict(i=i, name='bone%d' % i, kind=0, valid=True, parent=0xff if i == 0 else i - 1,
                  t=(0.0, 0.0, 0.0) if i == 0 else (0.3, 0.0, 0.0), q=(0.0, 0.0, 0.0, 1.0)) for i in range(3)]
    B = [mat(np.eye(3), [0, 0, 0]), mat(rot([0, 0, 1], 0.7), [0.3, 0.1, 0]), mat(rot([1, 1, 0], -0.4), [0.5, 0.3, 0.2])]
    pal = [0, 1, 2]
    verts, truth = [], []
    for k in range(nverts):
        v = rng.normal(size=3) * 0.2
        nrm = rng.normal(size=3)
        nrm /= np.linalg.norm(nrm)
        a, b = sorted(rng.choice(3, 2, replace=False))
        w = 1.0 if k % 5 == 0 else float(rng.uniform(0.2, 0.8))
        parts = []
        for bone, wt in ((a, w), (b, 1.0 - w)):
            if wt <= 0:
                continue
            Bi = np.linalg.inv(B[bone])
            parts.append((wt * (Bi[:3, :3] @ v + Bi[:3, 3]), wt, wt * (B[bone][:3, :3].T @ nrm), pal.index(bone)))
        verts.append(dict(parts=parts, uv=np.zeros(2), adc=1 if k % 3 == 0 else 0, col=np.ones(4)))
        truth.append((v, nrm))
    model: Any = types.SimpleNamespace(bones=bones, draws=[dict(palette=pal, skinned=[dict(verts=verts)], rigid=[], entry={})],
                                  texture_index=lambda entry: 0)
    return model, B, truth


class SkinningTests(unittest.TestCase):
    def test_toe_translation_is_the_evaluator_default(self):
        # animation.md 9: FUN_001c5f00 fills the toe records with (0.096, -0.132, 0) x +0x3c4 (0x4c3220), not the bone table
        toe = dict(index=16, kind=0, t=(0.1, -0.13, 0.0))
        np.testing.assert_allclose(A.bone_translation(toe, 1.0476), np.array([0.096, -0.132, 0.0]) * 1.0476, rtol=1e-6)
        self.assertEqual(A.bone_translation(dict(toe, index=15), 1.0476), (0.1, -0.13, 0.0))

    def test_posed_mesh_weight_is_baked_into_position(self):
        # regression: positions/normals are stored pre-multiplied by the weight; the old code multiplied by it again
        model, B, truth = synthetic_model()
        mesh = A.Model.posed_mesh(model, B)
        np.testing.assert_allclose(mesh['pos'], [v for v, _ in truth], atol=1e-9)
        np.testing.assert_allclose(mesh['nrm'], [n for _, n in truth], atol=1e-9)

    def test_bind_pose_recovers_consistent_frames(self):
        model, B, truth = synthetic_model()
        got, residual = A.bind_pose(model)
        self.assertLess(residual, 1e-9)
        # the recovered pose may differ from B by one global rigid motion; vertices must still be reproduced exactly
        mesh = A.Model.posed_mesh(model, got)
        assert got[0] is not None
        G = np.linalg.inv(got[0]) @ B[0]
        np.testing.assert_allclose(mesh['pos'] @ G[:3, :3].T + G[:3, 3], [v for v, _ in truth], atol=1e-7)

    def test_bind_pose_with_too_few_shared_points(self):
        # bone 2 shares only two vertices with the rest: placement must still put both on the same point
        model, B, truth = synthetic_model(seed=3, nverts=4)
        _, residual = A.bind_pose(model)
        self.assertLess(residual, 1e-6)

    def test_weapon_bind_keeps_the_table_unless_the_skin_denies_it(self):
        # regression: Night Terror's wings (0592 .. 0597) are skinned in a bent pose; under the bone table's straight one the
        # influences of a vertex lay up to 1.9 m apart
        model, B, _ = synthetic_model()
        self.assertGreater(A.skin_residual(model, A.bind_world(model.bones)), 0.01)
        self.assertLess(A.skin_residual(model, A.weapon_bind(model)), 1e-9)
        # a skin that agrees with the table keeps the table bit for bit, also where it leaves a bone's frame open
        for d in model.draws:
            for pk in d['skinned']:
                for v in pk['verts']:
                    v['parts'] = v['parts'][:1]
        for got, want in zip(A.weapon_bind(model), A.bind_world(model.bones)):
            np.testing.assert_array_equal(got, want)

    def test_rest_rotations_keep_the_authoring_pose(self):
        # regression: bones a clip does not animate (fingers, face, cloth) were posed with identity rotations
        model, B, _ = synthetic_model()
        rest = A.rest_rotations(model.bones, B)
        W = A.pose_world(model.bones, {}, rest)
        for i in (1, 2):
            p = model.bones[i]['parent']
            np.testing.assert_allclose((np.linalg.inv(W[p]) @ W[i])[:3, :3], (np.linalg.inv(B[p]) @ B[i])[:3, :3], atol=1e-9)

    def test_mat_to_quat_roundtrip(self):
        for axis, ang in (([1, 0, 0], 0.3), ([0.2, -1, 0.5], 2.9), ([0, 0, 1], np.pi)):
            q = A.mat_to_quat(rot(axis, ang))
            np.testing.assert_allclose(A.quat_to_mat(q), rot(axis, ang), atol=1e-9)
            self.assertGreaterEqual(q[3], 0)

    def test_unskinned_bone_takes_the_engine_rest(self):
        # regression: spring bones without skinned vertices (armour plates) were hung down the body by a heuristic [H];
        # the engine places them at their rest E (+0x20) under the parent until the spring physics moves them
        model, _, _ = synthetic_model()
        plate = dict(i=3, name='PLATE__SWING', kind=A.SWING_KIND, valid=True, parent=1, t=(0.1, 0.2, 0.0),
                     q=(0.06, 0.0, 0.0, 0.0), ext=(0.25, 0.0, 0.1))
        model.bones = model.bones + [plate]
        B, _ = A.bind_pose(model)
        assert B[1] is not None and B[3] is not None
        np.testing.assert_allclose(B[3], B[1] @ mat(A.euler_turns(plate['ext']), plate['t']), atol=1e-9)


def swing_blob(ext):
    """Bone table with one spring record (bone 1, parent 0) and one ellipsoid collider (bone 2); `ext` adds the 0x20-byte
    extended record (flag +0x3c & 4, pointer at +0x0c) after the table."""
    rec = bytearray(0x40)
    struct.pack_into('<f', rec, 0, 0.15)                              # spring length
    rec[4], rec[8], rec[9] = 2, 0, 3                                  # collider bone 2; links bones 0, 3
    struct.pack_into('<3f', rec, 0x10, 0.1, 0.0, 0.0)
    struct.pack_into('<3f', rec, 0x20, 0.25, 0.0, 0.0)
    struct.pack_into('<HHbbbbBBBB', rec, 0x30, 8000, 9000, 42, -42, 21, -3, 4, 1, 2, 0)
    rec[0x3c:0x40] = bytes([4 if ext else 0, 0, 1, A.SWING_KIND])
    col = bytearray(0x40)
    struct.pack_into('<3f', col, 0x30, 0.2, 0.1, -0.25)
    col[0x3c:0x40] = bytes([0, 0, 2, 12])
    blob = bytearray(0x40) + rec + col
    if ext:
        struct.pack_into('<I', blob, 0x40 + 0xc, len(blob))
        e = bytearray(0x20)
        struct.pack_into('<BBHHH', e, 0, 2, 1, 6000, 3000, 2047)
        struct.pack_into('<f', e, 0x10, 0.12)
        blob += e
    bones = [dict(i=0, name='root', kind=0, valid=True, parent=0xff, t=(0, 0, 0), ext=(0, 0, 0)),
             dict(i=1, name='CLOTH__SWING', kind=A.SWING_KIND, valid=True, parent=0, t=(0.1, 0, 0), ext=(0.25, 0, 0)),
             dict(i=2, name='HIP__SHIT', kind=12, valid=True, parent=0, t=(0, 0, 0), ext=(0, 0, 0))]
    return types.SimpleNamespace(blob=bytes(blob), h=dict(vtx_end=0), bones=bones)


def uv_model(u, v, w8=0x00010001) -> A.Model:
    """A one-draw model whose pack holds one descriptor at offset 0 (NLOOP 1: TEX0 2^7 x 2^3, the image 64 x 16) and whose draw
    (op 1's program `w8 >> 16`, op 3's floats `u`, `v`) has a skinned and a rigid packet of one triangle each, UVs `UV_IN`."""
    pack = bytearray(32)
    struct.pack_into('<I', pack, 0, 1)
    struct.pack_into('<HH', pack, 12, 64, 16)
    struct.pack_into('<QQ', pack, 16, (7 << 26) | (3 << 30), 0x06)
    verts = [dict(parts=[(np.eye(3)[k], 1.0, np.zeros(3), 0)], uv=UV_IN[k], adc=1 if k < 2 else 0) for k in range(3)]
    draw = dict(entry=dict(w0=0x0083080b, w8=w8, tex=0, u=u, v=v), palette=[0], bone=0, skinned=[dict(verts=verts)],
                rigid=[dict(pos=np.eye(3), uv=UV_IN, adc=[1, 1, 0])])
    return cast(A.Model, types.SimpleNamespace(blob=bytes(pack), h=dict(pack=0, footer=len(pack)), draws=[draw],
                                               texture_index=lambda e: e['tex']))


UV_IN = np.array([[0.25, 0.5], [0.5, 0.25], [1.0, 1.0]])


class UvScaleTests(unittest.TestCase):
    def test_meshes_carry_the_draw_uv_scale(self):
        # op 3's floats scale the packet UVs (model.md 2.2 "UV scale"): u x 2^tw / w = 1.5 x 128 / 64, v x 2^th / h = 4 x 8 / 16;
        # regression: posed_mesh / rigid_mesh (cmd_model's OBJ) kept the packet UVs, so a tiled texture (Rock's fur, 2 x 2)
        # showed one tile and a sprite sheet's cell the whole sheet
        model = uv_model(1.5, 4.0)
        np.testing.assert_allclose(A.draw_uv_scale(model, model.draws[0]['entry']), [3.0, 2.0])
        np.testing.assert_allclose(A.Model.rigid_mesh(model)['uv'], UV_IN * [3.0, 2.0])
        np.testing.assert_allclose(A.Model.posed_mesh(model, [np.eye(4)])['uv'], UV_IN * [3.0, 2.0])

    def test_env_pass_keeps_its_uvs(self):
        # program 3, the sphere env pass: its UVs come from the normals, op 3's floats do not scale them
        model = uv_model(1.5, 4.0, w8=0x00030001)
        self.assertTrue(A.is_extra_pass(model.draws[0]['entry']))
        np.testing.assert_allclose(A.Model.rigid_mesh(model)['uv'], UV_IN)
        np.testing.assert_allclose(A.Model.posed_mesh(model, [np.eye(4)])['uv'], UV_IN)


class ProgramArgTests(unittest.TestCase):
    def test_op1_arg_and_the_culled_table(self):
        # model.md 2.2: w8 = op 1 with arg byte 2 = program | 0x20 / 0x40 table | 0x80; light_op's `table` = bits 5..6
        for w8, arg in ((0x00420401, 0x42), (0x00010401, 0x01), (0x00630401, 0x63), (0x00420402, 0)):
            self.assertEqual(A.program_arg({'w8': w8}), arg)
        op = A.light_op(b'\0' * 8, {'w0': 0x0b, 'pos': 0, 'w8': 0x00620401}, None)
        self.assertEqual((op['program'], op['table'], op['culled']), (2, 3, True))

    def test_culled_programs_follow_the_run_time_table(self):
        # regression: the port culled every draw with op 1's arg bit 0x40 (tables 2 and 3, set B; table 2's programs do not
        # cull) and drew table 1's culled programs on both sides; the culled ones are the table words with bit 31 (B03
        # 0x391b80, model.md 2.2)
        words = ((0x08960a48, 0x109600d8, 0x209618c0, 0x09161d28, 0x0a162140, 0x0c161558,
                  0x08a60c18, 0x10a602b0, 0x20a61ab8, 0x09261f00, 0x0a262340, 0x0c261730),
                 (0x88960f68, 0x90960450, 0x209618c0, 0x09161d28, 0x0a162140, 0x0c161558,
                  0x88a61268, 0x90960768, 0x20a61ab8, 0x09261f00, 0x0a262340, 0x0c261730),
                 (0x089a0910, 0x109a00d8, 0x209a10f0, 0x091a1a40, 0x0a1a2290, 0x0c1a0910,
                  0x08aa0b78, 0x10aa0350, 0x20aa1388, 0x092a1ca8, 0x0a2a24f8, 0x0c2a0b78),
                 (0x88aa0dd0, 0x90aa05b0, 0xa0aa15e8, 0x892a1ef0, 0x8a2a2740, 0x8c2a0dd0))   # table 3 holds 6 programs
        for table, row in enumerate(words):
            for program, w in enumerate(row):
                arg = table << 5 | program % 6 | (0x80 if program >= 6 else 0)
                self.assertEqual(A.culled_program(arg), bool(w >> 31), hex(arg))
        self.assertFalse(A.culled_program(0x22) or A.culled_program(0x23) or A.culled_program(0x41) or A.culled_program(0x43))
        self.assertFalse(A.light_op(b'\0' * 8, {'w0': 0x0b, 'pos': 0, 'w8': 0x00410401}, None)['culled'])


class OwnLightTests(unittest.TestCase):
    """model.md 2.2: the draw-list op 0x0a carries a pointer to its lighting constants, op 0x0b row numbers of the model's tables."""

    ROWS = (0.1, 0.2, 0.3, 1.0), (0.4, 0.5, 0.6, 1.0), (0.7, 0.8, 0.9, 1.0, 8.0, 0.0, 0.0, 0.0)

    def test_constants_by_pointer(self):
        ambient, diffuse, spec = self.ROWS
        c = bytes(32) + struct.pack('<4f', *ambient) + struct.pack('<4f', *diffuse) + struct.pack('<8f', *spec)
        op = A.light_op(c, dict(w0=0x0107080a, w1=32, pos=0, w8=0x00420401, own=True), None)
        self.assertEqual((op['flags'], op['mode'], op['program']), (7, 1, 2))
        for name, want in (('ambient', ambient), ('diffuse', diffuse), ('spec', spec)):
            np.testing.assert_allclose(op[name], want, rtol=1e-6, err_msg=name)
        # only the flagged ones are there, one after another
        op = A.light_op(c, dict(w0=0x0002080a, w1=48, pos=0, w8=0x00420401, own=True), None)
        np.testing.assert_allclose(op['diffuse'], diffuse, rtol=1e-6)
        self.assertEqual((op['ambient'], op['spec']), (None, None))

    def test_constants_by_row(self):
        ambient, diffuse, spec = self.ROWS
        c = struct.pack('<I4H', 0x00070c0b, 1, 0, 0, 0)
        tables = dict(colours=[diffuse, ambient], spec=[spec], env=[])
        for entry in (dict(w0=0x00070c0b, pos=0, w8=0x00420401), dict(w0=0x00070c0b, pos=0, w8=0x00420401, own=False)):
            op = A.light_op(c, entry, tables)
            self.assertEqual((op['ambient'], op['diffuse'], op['spec']), (ambient, diffuse, spec))


class VuStripTests(unittest.TestCase):
    """model.md 2.2 "Back-face culling": the culled micro-programs alternate their cross product's order with the vertex index
    across the ADC restarts from the packet's flag; the port had oriented every triangle by its vertex normals, so where those
    disagree with the program's order (Rock's fur, 0050 draw 54) it drew the side the game drops."""

    def test_order_follows_the_vertex_index_and_the_flag(self):
        adc = [1, 1, 0, 0, 0, 1, 1, 0, 0]
        self.assertEqual(A.vu_strip_triangles(adc, 0), [(1, 0, 2), (1, 2, 3), (3, 2, 4), (5, 6, 7), (7, 6, 8)])
        self.assertEqual(A.vu_strip_triangles(adc, 1, 10), [(10, 11, 12), (12, 11, 13), (12, 13, 14), (16, 15, 17), (16, 17, 18)])
        self.assertEqual(A.strip_triangles(adc)[3], (5, 6, 7))         # the strip order restarts its count at the ADC vertices

    def test_rigid_packets_carry_the_tags_flag(self):
        b, q = RigidColourTests.packet(0x60, [(1.0,)] * 3)
        self.assertEqual(A.parse_pkt_rigid(b, 0, q)['flip'], 0)
        b = b[:20] + struct.pack('<I', 0xf) + b[24:]                    # the tag's word 3 (REGS high)
        self.assertEqual(A.parse_pkt_rigid(b, 0, q)['flip'], 1)


class DrawSectionTests(unittest.TestCase):
    def test_sections_of_the_draw_stream(self):
        # model.md 2.2 "Draw sections": the stream from w12 to w11 in its tuple sizes; a 0x0d byte inside a longer tuple (the
        # palette's bones, a list pointer) is no section
        st = [struct.pack('<I', 0x0d)] + [struct.pack('<III', 2, 0x900, 0x900)] + [struct.pack('<I', 0x405)] \
            + [struct.pack('<II', 1, 0x0d)] + [struct.pack('<I', 0x1c07) + bytes([0x0d] * 0x20)] + [struct.pack('<II', 0xb, 0x200)] \
            + [struct.pack('<I', 0x10d)] + [struct.pack('<II', 0xb, 0x240)] + [struct.pack('<I', 0x20d)] + [struct.pack('<I', 0x10e)]
        start = 0x100
        blob = bytearray(0x400)
        pos, p = [], start
        for t in st:
            blob[p:p + len(t)] = t
            pos.append(p)
            p += len(t)
        w = [0] * 20
        w[12], w[11] = start, p
        h = dict(words=w, node_start=start, node_end=0x300)
        secs = A.draw_sections(bytes(blob), h)
        self.assertEqual(secs, [(pos[0], 0, 0), (pos[6], 1, 0), (pos[8], 2, 0)])
        self.assertIsNone(A.section_at(secs, start - 4))
        self.assertEqual([A.section_at(secs, pos[k]) for k in (5, 7, 9)], [0, 1, 2])


class NodeRecordTests(unittest.TestCase):
    """The transform-stream record a draw node's `(4, sub)` points into (model.md 3.2): the bone, and the modifier program."""

    @staticmethod
    def blob(program):
        # node stream from 0x100: record `(1, next) (bone << 8 | 4) [(0x13, prog)] (0xa, 0) <- sub (6, m)`, then the draw node
        # `(1, next) (4, sub) (6, m) (0xb, list)`; the program at 0x200, the list at 0x240
        rec = struct.pack('<III', 1, 0x180, (5 << 8) | 4) + (struct.pack('<II', 0x13, 0x200) if program else b'') \
            + struct.pack('<II', 0xa, 0)
        sub = 0x100 + len(rec) - 4
        node = struct.pack('<IIIIIIII', 1, 0x1c0, 4, sub, 6, 0x280, 0xb, 0x240)
        c = bytearray(0x300)
        c[0x100:0x100 + len(rec)] = rec
        c[0x140:0x140 + len(node)] = node
        prog = struct.pack('<IIIII', 0x0103, 0x2c0, 0xc0, 0, 0)          # weight min= *0x2c0, billboard, end
        c[0x200:0x200 + len(prog)] = prog
        return bytes(c), dict(node_start=0x100, node_end=0x2a0), 0x140 + 0x18

    def test_record_with_a_billboard_program(self):
        # regression: the `(0x13, prog)` of the record was skipped, so Abyss's aura (op 0xc0) hung on his chest bone's rotation
        c, h, tuple_pos = self.blob(True)
        self.assertEqual(A.node_record(c, h, tuple_pos), (5, 0x200))
        refs = {}
        prog = A.modifier_program(c, 0x200, refs)
        self.assertEqual(prog, [[3, 1, 0, 0, 0x2c0], [A.PROG_BILLBOARD, 0, 0, 0]])
        self.assertEqual(refs, {0x2c0: 1})
        self.assertTrue(A.is_billboard(dict(modifier=prog)))
        self.assertFalse(A.is_billboard(dict(modifier=[[3, 0, 0, 0]])))
        self.assertFalse(A.is_billboard(dict(modifier=None)))

    def test_record_without_a_program(self):
        c, h, tuple_pos = self.blob(False)
        self.assertEqual(A.node_record(c, h, tuple_pos), (5, None))


class ModelAnimTests(unittest.TestCase):
    """The animation records of a model's own `(0x12, anim)` tuple and the draws whose node program reads them (model.md 3.2):
    Yoshimitsu's gears turn, 0098's / 0100's / 0102's layers and eight weapons flicker.  Regression: neither ran."""

    @staticmethod
    def blob(*records):
        c = bytearray(0x400)
        struct.pack_into('<II', c, 0x100, A.XF_ANIM, 0x200)
        struct.pack_into('<II', c, 0x108, A.XF_NODE, 0)
        struct.pack_into('<II', c, 0x110, A.XF_PROGRAM, 0x380)
        struct.pack_into('<II', c, 0x118, A.XF_WEIGHT, 0)
        struct.pack_into('<II', c, 0x120, A.XF_NODE, 0)                      # a node without a program
        struct.pack_into('<II', c, 0x128, A.XF_WEIGHT, 0)
        p = 0x200 + A.ANIM_HEADER
        for op, ch, jitter, floats in records:
            struct.pack_into('<BBBB%df' % len(floats), c, p, op, ch, 0, jitter, *floats)
            p += A.ANIM_RECORD[op]
        struct.pack_into('<IIII', c, 0x180, 4, 0x11c, 0xb, 0x300)           # (4, the first node's weight word) (0xb, list)
        struct.pack_into('<IIII', c, 0x190, 4, 0x12c, 0xb, 0x320)
        w = [0] * 20
        w[A.XF_STREAM], w[A.DRAW_STREAM] = 0x100, 0x180
        return bytes(c), dict(words=w, node_start=0x100, node_end=0x400)

    def test_records_and_the_nodes_that_read_them(self):
        c, h = self.blob((A.ANIM_ROTATION, 2, 0, (0.5, 0.25)), (A.ANIM_FLICKER, 1, 0, (0.2, 0.1, 3.0)), (A.ANIM_FADE, 3, 0, ()))
        anim = A.model_anim(c, h)
        self.assertEqual({k: {ch: [round(x, 5) for x in r.values()] for ch, r in v.items()} for k, v in anim.items()},
                         dict(matrices={2: [0.5, 0.25]}, floats={1: [0.2, 0.1, 3.0]}))
        with self.assertRaises(A.ModelError):
            A.model_anim(*self.blob((A.ANIM_ROTATION, 2, 1, (0.5, 0.25))))      # a jittering one: none in the a5 models
        with self.assertRaises(A.ModelError):
            A.model_anim(*self.blob((1, 0, 0, (0.0,))))
        model = cast(Any, types.SimpleNamespace(anim=anim))
        gear = dict(modifier=[[A.PROG_LOCAL_MATRIX, 0, 2, 0]])
        flame = dict(modifier=[[A.PROG_MIN, 0, 1, 0]])
        self.assertEqual(A.draw_spin(model, gear), (2, anim['matrices'][2]))
        self.assertIsNone(A.draw_spin(model, flame))
        self.assertEqual(A.draw_flicker(model, flame), anim['floats'][1])
        self.assertIsNone(A.draw_flicker(model, gear))
        self.assertIsNone(A.draw_flicker(model, dict(modifier=[[A.PROG_MIN, 1, 0, 0, 0x2c0]])))     # reads an address
        self.assertIsNone(A.draw_flicker(model, dict(modifier=None)))

    def test_programs_by_the_weight_words(self):
        c, h = self.blob()
        h['words'][A.XF_STREAM], h['words'][A.DRAW_STREAM] = 0x100, 0x80      # the draw stream first, as in the files
        c = bytearray(c)
        c[0x80:0xa0] = c[0x180:0x1a0]
        h['node_start'] = 0x80
        self.assertEqual(A.node_programs(bytes(c), h), {0x88: 0x380})


class FogTests(unittest.TestCase):
    def test_mode_bit_2_leaves_out_the_fog(self):
        self.assertTrue(A.fogged(0x0b | 2 << 16 | 3 << 24))
        self.assertFalse(A.fogged(0x0b | 2 << 16 | A.LIGHT_NO_FOG << 24))


class SwingRecordTests(unittest.TestCase):
    def test_plain_record(self):
        (s,), (c,) = A.swing_records(swing_blob(False))
        self.assertEqual((s['bone'], s['parent'], s['colliders'], s['links']), (1, 0, [2], [0, 3]))
        self.assertAlmostEqual(s['k'], 0.08 * A.SWING_CK_60HZ, places=7)
        self.assertAlmostEqual(s['damp'], 0.9, places=6)
        np.testing.assert_allclose(s['el_limits'], [-42 / 127 * 0.25, 42 / 127 * 0.25], rtol=1e-6)
        np.testing.assert_allclose(s['az_limits'], [-3 / 127 * 0.5, 21 / 127 * 0.5], rtol=1e-6)
        self.assertEqual((s['mode_a'], s['mode_b'], s['ext_mode'], s['wind']), (4, 3, 0, True))
        self.assertAlmostEqual(s['radius'], s['length'])
        np.testing.assert_allclose(s['rest'], A.euler_turns((0.25, 0, 0)))
        np.testing.assert_allclose(c['inv_radii'], [5.0, 10.0, 4.0], rtol=1e-6)

    def test_extended_record(self):
        (s,), _ = A.swing_records(swing_blob(True))
        self.assertEqual((s['ext_mode'], s['mode_b']), (2, 2))
        self.assertAlmostEqual(s['damp'], 0.6 ** 0.3, places=5)          # exp(0.3 ln v)
        self.assertAlmostEqual(s['weight_a'], 0.9, places=6)
        self.assertAlmostEqual(s['weight_b'], 0.3, places=6)
        self.assertAlmostEqual(s['wind_weight'], 2047 / 4096, places=6)
        self.assertAlmostEqual(s['radius'], 0.12, places=6)

    def test_rest_matrix_reads_euler_turns_not_a_quaternion(self):
        # regression: +0x00 was read as a rest quaternion, so spring bones (len, 0, 0, 0) came out flipped 180 deg about X and
        # the bind fit of bones without shared vertices took that arbitrary orientation (4 cm skin residual on cloth)
        swing = dict(kind=A.SWING_KIND, q=(0.146, 0.0, 0.0, 0.0), ext=(0.25, 0.0, 0.0))
        np.testing.assert_allclose(A.rest_matrix(swing), rot([1, 0, 0], np.pi / 2), atol=1e-12)
        finger = dict(kind=2, q=(0.0, 0.0, 0.125, 1.0), ext=(0.0, 0.0, 0.0))     # kinds 2/3 keep the angles at +0x00
        np.testing.assert_allclose(A.rest_matrix(finger), rot([0, 0, 1], np.pi / 4), atol=1e-12)
        bones = [dict(i=0, valid=True, parent=0xff, t=(0, 0, 0), **swing), dict(i=1, valid=True, parent=0, t=(1, 0, 0), **finger)]
        W = A.bind_world(bones)
        assert W[1] is not None
        np.testing.assert_allclose(W[1][:3, :3], rot([1, 0, 0], np.pi / 2) @ rot([0, 0, 1], np.pi / 4), atol=1e-12)

    def test_scan_nodes_accepts_bone_indices_above_183(self):
        # regression: palettes were dropped when a bone index was >= 0xb8 (models with more than 184 bone slots)
        pal = bytes([0xb9, 0x01, 0xc3, 0xff])
        body = struct.pack('<I', (len(pal) << 8) | 7) + pal + struct.pack('<II', 0x0b, 0x10)
        c = bytes(16) + body + bytes(16)
        h = dict(node_start=16, node_end=16 + len(body), words=(0, 0, 0xc8 << 16))
        pals, draws = A.scan_nodes(c, h)
        self.assertEqual(pals, [(16, list(pal))])
        self.assertEqual(draws, [(16 + 4 + len(pal), 0x10)])

    def test_parse_drawlist_walks_the_commands(self):
        # regression (model.md 2.2 "Draw lists"): the list was read as fixed entries `0x0b, 3, 1, 5`, so a UV animation (op 8)
        # between the texture and the program shifted the entry (no chain: no geometry) and lost the next ones, and the section-2
        # entries' packet draws (op 2, one packet each, drawn on the EE) read as a chain 0, the entries after them lost
        e1 = (struct.pack('<III', 0x00870c0b, 0x10000, 2) + struct.pack('<IIIff', 0x06011403, 0x500, 0x500, 0.25, 0.125)
              + struct.pack('<II4f', 0x00001808, 0, 0.0, 0.0, 0.5, 0.0) + struct.pack('<I', 0x00420401)
              + struct.pack('<II', 0x805, 0x900))
        e2 = (struct.pack('<II', 0x0083080b, 0) + struct.pack('<III', 0x03000c03, 0x580, 0x580)
              + struct.pack('<II3f', 0x08011408, 0, 0.0, 64.0, 16.0) + struct.pack('<I', 0x00620401)
              + struct.pack('<I4fI', 0x00b41802, 0, 0, 0, 0, 0xa00) + struct.pack('<I4fI', 0x00e21802, 0, 0, 0, 0, 0xc00))
        c = bytes(16) + e1 + e2 + struct.pack('<I', 0x400) + bytes(16)
        ents, end = A.parse_drawlist(c, 16, len(c))
        self.assertEqual(end, 16 + len(e1) + len(e2))
        self.assertEqual([(e['pos'], e['idx'], e['tex'], e['u'], e['v'], e['w8'], e['chain'], e['packets']) for e in ents],
                         [(16, 2, 0x500, 0.25, 0.125, 0x00420401, 0x900, []),
                          (16 + len(e1), None, 0x580, None, None, 0x00620401, 0, [(0xa00, 0xb4), (0xc00, 0xe2)])])
        self.assertEqual(ents[1]['w9'], 0x00b41802)
        # op 8's animation (FUN_00108bc8): mode and columns from its arg, the mode's floats
        self.assertEqual([e['uv_anim'] for e in ents], [dict(mode=0, cols=0, values=[0.0, 0.0, 0.5, 0.0]),
                                                        dict(mode=1, cols=8, values=[0.0, 64.0, 16.0])])
        self.assertEqual([e['own'] for e in ents], [False, False])

    def test_parse_drawlist_starts_an_entry_on_op_0a(self):
        # regression: only op 0x0b started one, so the texture and chain after an op 0x0a overwrote the entry before it (the
        # severed tail of the console's weapon file: grey, 16 draws of 21)
        entry = lambda w0, w1, tex, chain: (struct.pack('<II', w0, w1) + struct.pack('<III', 0x03000c03, tex, tex)   # noqa: E731
                                            + struct.pack('<III', 0x00420401, 0x805, chain))
        c = bytes(16) + entry(0x0001080b, 0, 0x500, 0x900) + entry(0x0007080a, 0x740, 0x580, 0xa00) + bytes(16)
        ents, end = A.parse_drawlist(c, 16, len(c))
        self.assertEqual(end, len(c) - 16)
        self.assertEqual([(e['own'], e['w1'], e['idx'], e['tex'], e['chain']) for e in ents],
                         [(False, 0, None, 0x500, 0x900), (True, 0x740, None, 0x580, 0xa00)])


def helper_skeleton(kind, wt=(0.0, 0.0, 0.0), ref_a=0, ref_b=0, q=(0.0, 0.0, 0.0, 1.0)):
    """root(0) > driver(1, animated) ; root > helper(2) driven by bone 1."""
    base = dict(valid=True, q=(0.0, 0.0, 0.0, 1.0), ext=(0.0, 0.0, 0.0), wt=(0.0, 0.0, 0.0), ref_a=0, ref_b=0, driver=0, kind=0)
    return [dict(base, i=0, name='root', parent=0xff, t=(0.0, 0.0, 0.0)),
            dict(base, i=1, name='driver', parent=0, t=(0.3, 0.0, 0.0)),
            dict(base, i=2, name='helper', parent=1 if kind == 5 else 0, t=(0.1, 0.0, 0.0), kind=kind, driver=1, wt=wt,
                 ref_a=ref_a, ref_b=ref_b, q=q)]


class HelperRuleTests(unittest.TestCase):
    """Run-time rules of the helper bones (model.md 5.3), engine FUN_001d11a0 / 14e0 / 0e88 / 1a28."""

    def local(self, bones, rot_driver, i=2):
        W = A.pose_frames(bones, {1: A.mat_to_quat(rot_driver)[None]})
        p = bones[i]['parent']
        return (np.linalg.inv(W[p][0]) @ W[i][0])[:3, :3], W

    def test_euler_turns_order_and_inverse(self):
        v = np.array([0.1, 0.05, -0.2])
        R = A.euler_turns(v)
        np.testing.assert_allclose(R, rot([0, 0, 1], 2 * np.pi * v[2]) @ rot([0, 1, 0], 2 * np.pi * v[1]) @ rot([1, 0, 0], 2 * np.pi * v[0]),
                                   atol=1e-12)
        rng = np.random.default_rng(5)
        V = rng.uniform(-0.24, 0.24, (50, 3))
        np.testing.assert_allclose(A.euler_decompose(A.euler_turns(V)), V, atol=1e-9)
        g = A.euler_decompose(A.euler_turns([0.1, 0.25, 0.0]))          # gimbal: y = 90 deg, z folded into x
        np.testing.assert_allclose(A.euler_turns(g), A.euler_turns([0.1, 0.25, 0.0]), atol=1e-9)

    def test_mats_to_quats_matches_scalar(self):
        rng = np.random.default_rng(2)
        q = rng.normal(size=(200, 4))
        R = A._quat_mats(q)
        Q = A.mats_to_quats(R)
        np.testing.assert_allclose(Q, [A.mat_to_quat(M) for M in R], atol=1e-12)

    def test_rot_rule_takes_a_share_of_one_driver_angle(self):
        # hiji__ROT_ude__Z50: the helper turns by 50 % of the driver's rotation about Z, nothing about the other axes
        L, _ = self.local(helper_skeleton(4, wt=(0.5, 0, 0), ref_b=2), rot([0, 0, 1], 1.0) @ rot([1, 0, 0], 0.4))
        np.testing.assert_allclose(L, rot([0, 0, 1], 0.5), atol=1e-12)

    def test_prot_rule_removes_the_parent_twist(self):
        # momo_rt__PROT_X0 keeps none of the parent's twist about +X, momo_md__PROT_X50 half of it; swing is kept
        for share in (0.0, 0.5):
            bones = helper_skeleton(5, wt=(share, 0, 0))
            _, W = self.local(bones, rot([1, 0, 0], 0.8))
            np.testing.assert_allclose(W[2][0][:3, :3], rot([1, 0, 0], 0.8 * share), atol=1e-12)
            np.testing.assert_allclose(W[2][0][:3, 3], W[1][0][:3, :3] @ [0.1, 0, 0] + W[1][0][:3, 3], atol=1e-12)
        _, W = self.local(helper_skeleton(5), rot([0, 0, 1], 0.5))       # pure swing: the helper follows the parent
        np.testing.assert_allclose(W[2][0][:3, :3], W[1][0][:3, :3], atol=1e-12)

    def test_slerp_rule_takes_a_fraction_of_the_driver(self):
        # shiri__SLERP_momo__I50_X0: half of the driver rotation (measured against ref_b = the driver's parent)
        L, _ = self.local(helper_skeleton(9, wt=(0.5, 0.0, 0.0), ref_a=1, ref_b=0), rot([0, 1, 0], 1.2))
        np.testing.assert_allclose(L, rot([0, 1, 0], 0.6), atol=1e-12)

    def test_slerp_rule_without_twist_control(self):
        # amr_l__SLERP_ashi_l__I30 (kind 8): 30 % of the full driver rotation, twist included
        R = rot([1, 0, 0], 0.9) @ rot([0, 0, 1], 0.6)
        L, _ = self.local(helper_skeleton(8, wt=(0.3, 0.0, 0.0), ref_b=0), R)
        q = A.mat_to_quat(R)
        ang = 2 * np.arccos(q[3])
        np.testing.assert_allclose(L, rot(q[:3], 0.3 * ang), atol=1e-12)

    def test_const_rule_aims_x_at_the_target(self):
        # sakotsu_rt__CONST_kata__ROT_sakotsu__X0: +X of the helper points at a point of the driver (+0x00 = its origin here)
        bones = helper_skeleton(7, ref_b=1, q=(0.0, 0.0, 0.0, 1.0))
        bones[1]['t'] = (0.3, 0.2, -0.1)
        _, W = self.local(bones, rot([1, 1, 0], 0.7))
        d = W[1][0][:3, 3] - W[2][0][:3, 3]
        np.testing.assert_allclose(W[2][0][:3, 0], d / np.linalg.norm(d), atol=1e-12)
        np.testing.assert_allclose(W[2][0][:3, 3], [0.1, 0, 0], atol=1e-12)

    def test_helpers_off_keep_the_rest_rotation(self):
        bones = helper_skeleton(4, wt=(1.0, 0, 0), ref_b=2)
        W = A.pose_frames(bones, {1: A.mat_to_quat(rot([0, 0, 1], 1.0))[None]}, rest={2: rot([1, 0, 0], 0.3)}, helpers=False)
        np.testing.assert_allclose(W[2][0][:3, :3], rot([1, 0, 0], 0.3), atol=1e-12)


class ClipHeaderTests(unittest.TestCase):
    def test_extra_bone_parents_and_local_transform(self):
        # +0x12..+0x1a: parent of bones 21..29 as an index into the engine's matrix list (bone + 2); slots 25+2k / 26+2k
        hdr = struct.pack('<HHIII', 10, 0, 0x4000, 0, 0) + bytes([1, 0, 9, 14, 0xfe, 0xfd, 0xff, 23, 1, 0, 0, 0])
        h = A.clip_header(hdr)
        self.assertEqual(h['parents'], [9, 14, -2, -3, -1, 23, 1, 0, 0])
        self.assertEqual([A.extra_parent_bone(v) for v in (9, 14, -2, 23, 1, 0)],
                         [('bone', 7), ('bone', 12), None, ('bone', 21), ('root', None), ('placement', None)])
        ch = {27: (3, np.array([1600.0, 0.0, -800.0])), 28: (0x16, np.array([16384.0, 0.0, 0.0]))}
        tq = A.extra_local(ch, 1, 6.25e-5)
        assert tq is not None
        t, q = tq
        np.testing.assert_allclose(t, [0.1, 0.0, -0.05])
        np.testing.assert_allclose(A.quat_to_mat(q), rot([1, 0, 0], np.pi / 2), atol=1e-12)
        self.assertIsNone(A.extra_local(ch, 0, 1e-3))


class RigidColourTests(unittest.TestCase):
    """model.md 3.2: a rigid packet's colour array is an S-32 UNPACK (one value into x, y, z and w) or a V4-32 one (RGBA); the
    parser repeated the first float of either, so a V4-32 packet's alpha 128 became its grey and its non-grey RGB grey."""

    @staticmethod
    def packet(col_cmd, cols):
        n = len(cols)
        b = struct.pack('<4I', 0x01000101, 0x6c018000, n | 0x8000, 0x303e4000) + struct.pack('<2I', 0x412, 0) \
            + struct.pack('<I', 0x01000104)
        b += struct.pack('<HBB', 3, n, 0x6c) + struct.pack('<%dI' % (4 * n), *[0, 0, 0, 0x8000] * n)
        b += struct.pack('<HBB', 2, n, col_cmd) + b''.join(struct.pack('<%df' % len(c), *c) for c in cols)
        b += b'\0' * (-len(b) % 16)
        return b, len(b) // 16

    def test_s32_fills_all_four(self):
        c, qwc = self.packet(0x60, [(64.0,), (89.6,)])
        out = A.parse_pkt_rigid(c, 0, qwc)
        np.testing.assert_allclose(out['col'], [[64.0] * 4, [89.6] * 4], rtol=1e-6)

    def test_v4_keeps_its_components(self):
        c, qwc = self.packet(0x6c, [(128.0, 64.0, 32.0, 128.0), (51.2, 51.2, 51.2, 128.0)])
        out = A.parse_pkt_rigid(c, 0, qwc)
        np.testing.assert_allclose(out['col'], [[128.0, 64.0, 32.0, 128.0], [51.2, 51.2, 51.2, 128.0]], rtol=1e-6)

    def test_other_colour_widths_are_refused(self):
        c, qwc = self.packet(0x64, [(1.0, 2.0)])
        with self.assertRaises(A.ModelError):
            A.parse_pkt_rigid(c, 0, qwc)


class StateDescriptorTests(unittest.TestCase):
    """model.md 2.2 "Untextured draws": a texture pointer whose GIF tag writes ALPHA_1 / TEST_1 and no TEX0."""

    @staticmethod
    def tag(regs, nloop=None, flg=0, regs_nibble=0xe):
        n = len(regs) if nloop is None else nloop
        b = struct.pack('<QQ', n | 1 << 15 | flg << 58 | 1 << 60, regs_nibble)
        return b + b''.join(struct.pack('<QQ', v, r) for r, v in regs)

    def test_alpha_and_test_without_tex0(self):
        pk = bytes(0x20) + self.tag([(0x42, 0x44), (0x47, 0x50000)])
        self.assertEqual(A.state_descriptor(pk, 0x20), dict(alpha=0x44, test=0x50000))
        self.assertIsNone(A.state_descriptor(pk, 0x10), 'zeros are no tag')

    def test_a_texture_or_another_tag_is_not_a_state(self):
        self.assertIsNone(A.state_descriptor(self.tag([(0x14, 1), (0x06, 2), (0x42, 0x44)]), 0), 'TEX0_1')
        self.assertIsNone(A.state_descriptor(self.tag([(0x42, 0x44)], flg=2), 0), 'IMAGE mode')
        self.assertIsNone(A.state_descriptor(self.tag([(0x42, 0x44)], regs_nibble=0x5), 0), 'not A+D')
        self.assertIsNone(A.state_descriptor(self.tag([(0x00, 0x7c)]), 0), 'no ALPHA_1 / TEST_1')
        self.assertIsNone(A.state_descriptor(self.tag([(0x42, 0x44)], nloop=4), 0), 'NLOOP past the pack')
        self.assertIsNone(A.state_descriptor(self.tag([(0x42, 0x44)]), -16), 'outside the pack')


class TextureSlotTests(unittest.TestCase):
    def test_descriptor_sees_its_own_group_and_segment(self):
        # regression: all upload groups were replayed into one GS memory and only segment 0 of each group was read, so a
        # later group / segment that re-uses the VRAM blocks of an earlier one (0008: hair group 1 over blocks 11328..;
        # WEAP 0498: segment 2 over segment 0) turned the other textures into colour noise
        import a2_gstx
        px = [np.full((8, 8), c, np.uint32) for c in (0x80112233, 0x80445566, 0x80778899, 0x80aabbcc)]
        d = b''.join(p.tobytes() for p in px)
        up = lambda k: [dict(psm=0, dbp=100, dbw=1, dsax=0, dsay=0, rrw=8, rrh=8, off=256 * k, qw=16, stripped=False)]
        seg = lambda k, frame=None: dict(uploads=up(k), frame0=[] if frame is None else [up(frame)])
        info: dict[str, Any] = dict(groups=[up(0), up(1)], segments=[[seg(0), seg(2)], [seg(1)]])
        vram = a2_gstx.slot_vram(d, info)
        tx = a2_gstx.tex0_fields(100 | 1 << 14)                         # TBP0 100, TBW 1, PSMCT32
        cases = (((0, 0), 0), ((1, 0), 1), ((0, 1), 2), ((7, 0), 1), ((0, 5), 1))   # no such group / segment: all groups
        for (slot, sg), want in cases:
            rgba = a2_gstx.decode_texture(vram(slot, sg), tx, 8, 8)
            assert rgba is not None
            np.testing.assert_array_equal(rgba[..., :3], px[want].view(np.uint8).reshape(8, 8, 4)[..., :3], err_msg=(slot, sg))
        info['segments'][0][1] = seg(2, frame=3)                        # frame 0 of a flip-book track goes over its segment
        rgba = a2_gstx.decode_texture(a2_gstx.slot_vram(d, info)(0, 1), tx, 8, 8)
        assert rgba is not None
        np.testing.assert_array_equal(rgba[..., :3], px[3].view(np.uint8).reshape(8, 8, 4)[..., :3])


class Kh11AttackTests(unittest.TestCase):
    @staticmethod
    def kh11(records, attacks):
        """KH11 chunk 0 with one bank of motion records {clip, attack index} and 0x58-byte attack records."""
        c0 = bytearray(A.KH11_RECORDS + A.KH11_RECORD_SIZE * len(records))
        c0[:4] = b'KH11'
        struct.pack_into('<I', c0, 0x10, len(c0))              # attack array right after the records
        struct.pack_into('<HH', c0, 0x18, 0, len(records))      # bank 0: base 0
        for i, (clip, atk) in enumerate(records):
            struct.pack_into('<h', c0, A.KH11_RECORDS + A.KH11_RECORD_SIZE * i, clip)
            struct.pack_into('<I', c0, A.KH11_RECORDS + A.KH11_RECORD_SIZE * i + 0x3c, atk)
        for mask, start, speeds in attacks:
            a = bytearray(A.KH11_ATTACK_SIZE)
            struct.pack_into('<Q', a, 0, mask)
            struct.pack_into('<3h', a, 0x08, speeds[0], 7, -3)
            struct.pack_into('<h', a, 0x0e, speeds[1])
            struct.pack_into('<h', a, 0x26, speeds[2])
            struct.pack_into('<HH2h', a, 0x32, 75, 2, start, start + 2)
            struct.pack_into('<h', a, 0x4e, 9)
            c0 += a
        return bytes(c0)

    def test_attacks_by_clip(self):
        c0 = self.kh11([(5, 0), (5, 0), (5, 1), (7, 0x1000 | 1), (8, A.NO_ATTACK), (9, 2)],
                       [(0x100c30, 23, (90, 40, 100)), (0x80, 10, (50, 60, 70)), (0x10, A.NEVER, (1, 2, 3))])
        at = A.kh11_clip_attacks(c0)
        self.assertEqual(sorted(at), [5])                      # defence index, no attack and a never-active window skipped
        self.assertEqual([d['attack'] for d in at[5]], [0, 1])  # distinct attacks in motion-record order
        d = at[5][0]
        self.assertEqual((d['motion'], d['start'], d['end'], d['mask'], d['speeds']), (0, 23, 25, 0x100c30, [90, 40, 100]))
        self.assertEqual((d['kind'], d['flags'], d['level'], d['yaw0'], d['pitch0']), (2, 75, 9, 7, -3))


class HitboneTests(unittest.TestCase):
    """CHAR chunk 1 collision shapes (model.md 7.1): kinds 0 / 1 / 2 by FUN_001b8600's record sizes, ended by a negative kind."""

    def test_records(self):
        sphere = struct.pack('<hHI5fI', 0, 0x0203, 0, 0.04, 0.0, 0.12, 0.135, 1.0, 5)
        pair = struct.pack('<hHI3fI3fI', 1, 7, 0, 0.1, 0.0, 0.0, 9, 0.2, 0.0, 0.0, 13)
        tri = struct.pack('<hHI9fI', 2, 8, 0, *range(9), 14)
        recs = A.hitbones(sphere + pair + tri + struct.pack('<h', -1) + b'\0' * 30)
        self.assertEqual([r['kind'] for r in recs], [0, 1, 2])
        self.assertEqual((recs[0]['id'], recs[0]['layer'], recs[0]['slot']), (0x203, 3, 5))
        self.assertAlmostEqual(recs[0]['radius'], 0.135, places=6)
        self.assertEqual((recs[1]['slot_a'], recs[1]['slot_b']), (9, 13))
        self.assertEqual((recs[2]['slot'], recs[2]['points'][2]), (14, [6.0, 7.0, 8.0]))

    def test_truncated(self):
        self.assertEqual(A.hitbones(struct.pack('<hH', 0, 1)), [])


class MechanismTests(unittest.TestCase):
    """The weapon mechanisms (model.md 5.8): kinds 15..20 with their rest, parameters and the joint 21 / 22 that groups them."""

    @staticmethod
    def bone(i, name, parent, index, kind, ext=(0.0, 0.0, 0.0), wt=(0.0, 0.0, 0.0)) -> dict[str, Any]:
        return dict(i=i, name=name, parent=parent, index=index, kind=kind, valid=True, q=(0.0, 0.0, 0.0, 0.0), t=(0.185, 0.0, 0.0),
                    ext=ext, wt=wt)

    def test_groups(self):
        class W:
            bones = [self.bone(0, 'buki_1', 255, 21, 1), self.bone(1, 'buki_2', 255, 22, 1),
                     self.bone(2, 'HA1__SPIN_', 0, 2, 19), self.bone(3, 'HA1l__SCISSOR_Y20', 2, 3, 20, ext=(0.5, 0.0, 0.0), wt=(0.0556, 0, 0)),
                     self.bone(4, 'HA2__SPIN_', 1, 4, 19), self.bone(5, 'CUT', 0, 5, 20), self.bone(6, 'EYE', 0, 6, 17, wt=(0.08, 0.06, 0)),
                     self.bone(7, 'plain', 0, 7, 1)]
        ms = {m['name']: m for m in A.mechanisms(W)}
        self.assertEqual(sorted(ms), ['CUT', 'EYE', 'HA1__SPIN_', 'HA1l__SCISSOR_Y20', 'HA2__SPIN_'])
        self.assertEqual((ms['HA1__SPIN_']['side'], ms['HA2__SPIN_']['side'], ms['HA1l__SCISSOR_Y20']['side']), (0, 1, 0))
        self.assertEqual((ms['CUT']['side'], ms['CUT']['direct'], ms['EYE']['side']), (0, True, -1))
        self.assertTrue(np.allclose(ms['HA1l__SCISSOR_Y20']['rot'], np.diag([1.0, -1.0, -1.0]), atol=1e-6))   # half a turn about x
        self.assertAlmostEqual(ms['EYE']['b'], 0.06, places=6)
        self.assertEqual(A.mechanisms(None), [])


class GlareTests(unittest.TestCase):
    """WEAP chunk 2, the glare records (model.md 5.10): the version gate, the 0x78-byte header, the points and the bone codes
    (FUN_00294880: the spins and scissors of joint 21 / 22, else the kind-1 bone 21 + code)."""

    @staticmethod
    def part(kind, code, n=2, speed=3.0, segs=7):
        hdr = struct.pack('>ii', 1, 0) + struct.pack('<ff', speed, 1.4) + struct.pack('>ii', segs, 0) + struct.pack('<4f', 1.0, 0.5, 0.65, 0.8)
        hdr += bytes(GLARE_PAD)
        pts = b''.join(struct.pack('<4f', 0.1 * k, 0.0, 0.0, 0.05) for k in range(n))
        return struct.pack('>ii', kind, code) + hdr + struct.pack('>i', n) + pts + bytes(4)

    @staticmethod
    def weapon():
        b = MechanismTests.bone
        return types.SimpleNamespace(bones=[b(0, 'buki_1', 255, 21, 1), b(1, 'buki_2', 255, 22, 1), b(2, 'HA1__SPIN_', 0, 2, 19),
                                            b(3, 'L', 2, 3, 20), b(4, 'R', 2, 4, 20), b(5, 'HA2__SPIN_', 1, 5, 19), b(6, 'L2', 5, 6, 20)])

    def chunk(self, records, version=1.31):
        return struct.pack('>i', 0x3fd) + struct.pack('<f', version) + struct.pack('>i', len(records)) + b''.join(records)

    def test_header_and_points(self):
        self.assertEqual(len(self.part(0, 0)) - 8 - 4 - 2 * 16 - 4, A.GLARE_HEADER)
        g = A.glare(self.chunk([self.part(0, 0, n=3)]) + bytes(0x40), self.weapon())
        p = g[0]['part']
        self.assertEqual((g[0]['type'], p['bone'], p['code'], p['flag'], p['segments'], p['loop']), (0, 'buki_1', 0, 1, 7, 0))
        self.assertEqual((p['speed'], round(p['rate'], 6), p['alpha'], p['colour']), (3.0, 1.4, 1.0, [0.5, 0.6499999761581421, 0.800000011920929]))
        self.assertEqual(len(p['points']), 3)
        self.assertAlmostEqual(p['points'][2][0], 0.2, places=6)

    def test_types_1_and_3(self):
        one = struct.pack('>ii', 1, 0) + bytes(A.GLARE_HEADER + 4) + struct.pack('>i', 2) + self.part(0, 1) + self.part(2, 0, n=4)
        three = (struct.pack('>ii', 3, 1) + self.part(0, 0, speed=0.45)[8:8 + A.GLARE_HEADER] + bytes(4) + struct.pack('>i', 2)
                 + self.part(4, 9) + self.part(4, 0x14))
        g = A.glare(self.chunk([one, three]), self.weapon())
        self.assertEqual([r['type'] for r in g], [1, 3])
        self.assertEqual([(p['bone'], len(p['points'])) for p in g[0]['parts']], [('buki_2', 2), ('buki_1', 4)])
        self.assertEqual((g[1]['bone'], round(g[1]['speed'], 6)), ('buki_2', 0.45))
        self.assertEqual([p['bone'] for p in g[1]['parts']], ['HA1__SPIN_', None])      # 0x14: joint 22 has one scissor only

    def test_bone_codes(self):
        w = self.weapon()
        self.assertEqual([A._glare_bone(w, c) for c in (0, 1, 2, 9, 0x12, 10, 0xb, 0x13, 0x14)],
                         ['buki_1', 'buki_2', None, 'HA1__SPIN_', 'HA2__SPIN_', 'L', 'R', 'L2', None])

    def test_the_game_skips_old_versions_and_unknown_types(self):
        self.assertEqual(A.glare(self.chunk([self.part(0, 0)], version=1.2), self.weapon()), [])
        self.assertEqual(len(A.glare(self.chunk([self.part(0, 0)], version=1.3), self.weapon())), 1)     # 1.3f itself is read
        self.assertEqual(A.glare(self.chunk([]), self.weapon()), [])
        self.assertEqual(A.glare(b'\0' * 8, self.weapon()), [])
        g = A.glare(self.chunk([self.part(0, 0), struct.pack('>ii', 2, 0), self.part(0, 1)]), self.weapon())
        self.assertEqual(len(g), 1)


GLARE_PAD = 0x50


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class RealDataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        d = os.environ['SC3_A5_DIR']
        with open(os.path.join(d, '0008.bin'), 'rb') as f:
            cls.model = A.Model(split(f.read())[0])
        with open(os.path.join(d, '0608.bin'), 'rb') as f:
            cls.pack = split(f.read())[1]

    def test_untextured_and_mip_mapped_draws_0044_0086(self):
        # model.md 2.2 "Untextured draws": every draw's texture pointer is a decoded texture or a state; 0044's shin layer
        # +0x2890 blends by its vertex alphas, 0086's +0x2b10 is a mip-mapped texture (NLOOP 6)
        for slot in ('0044', '0086'):
            with open(os.path.join(os.environ['SC3_A5_DIR'], slot + '.bin'), 'rb') as f:
                m = A.Model(split(f.read())[0])
            tex = {t['pos']: t for t in m.textures() if t['rgba'] is not None}
            st = {s['pos']: s for s in m.states()}
            self.assertEqual([d for d in m.draws if m.texture_index(d['entry']) not in tex | st], [], slot)
            if slot == '0044':
                self.assertEqual(st[0x2890], dict(pos=0x2890, alpha=0x44, test=0x50000))
                tme = {(pk['prim'] >> 15 >> 4) & 1 for d in m.draws if m.texture_index(d['entry']) in st for pk in d['skinned'] + d['rigid']}
                self.assertEqual(tme, {0}, 'their packets draw with TME off')
            else:
                self.assertIn(0x2b10, tex)

    def test_culled_draws_wind_as_their_micro_program(self):
        # model.md 2.2 "Back-face culling": in Rock's fur (0050 draw 54, op 1 arg 0x21) the program's order and the vertex
        # normals disagree on 111 of the 432 triangles; over the DVD the order of every other culled draw agrees with them
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0050.bin'), 'rb') as f:
            m = A.Model(split(f.read())[0])
        culled = [i for i, d in enumerate(m.draws) if A.culled_program(A.program_arg(d['entry']))]
        self.assertEqual(culled, [53, 54, 56, 57, 58])
        off = n = 0
        for pk in m.draws[54]['rigid']:
            P, N = pk['pos'].astype(float), pk['nrm'].astype(float)
            for t in A.vu_strip_triangles(pk['adc'], pk['flip']):
                s = np.dot(np.cross(P[t[1]] - P[t[0]], P[t[2]] - P[t[0]]), N[list(t)].sum(0))
                n += 1
                off += s < 0
        self.assertEqual((off, n), (111, 432))

    def test_kh11_clip_attacks_0608(self):
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0608.bin'), 'rb') as f:
            at = A.kh11_clip_attacks(split(f.read())[0])
        self.assertEqual((len(at), sum(len(v) for v in at.values())), (118, 207))
        d = at[122][0]                                           # the viewer test's clip: one gust of strength 200 / 15
        self.assertEqual((d['motion'], d['attack'], d['start'], d['end'], d['speeds']), (427, 157, 23, 25, [90, 40, 100]))

    def test_rock_draw_sections(self):
        # model.md 2.2 "Draw sections" (save states 750 / 404): Rock's face lists its two blended textures in section 0 (drawn with
        # the opaque scene, z written), his fur's blended lists come after (0xd, 1, 0): buffer set 1, after the stage's blended layers
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0050.bin'), 'rb') as f:
            m = A.Model(split(f.read())[0])
        self.assertEqual([(a, b) for _p, a, b in A.draw_sections(m.blob, m.h)], [(0, 0), (1, 0)])
        by_tex: dict[int, set] = {}
        for d in m.draws:
            by_tex.setdefault(m.texture_index(d['entry']), set()).add(d['section'])
        self.assertEqual((by_tex[0x2010], by_tex[0x2110]), ({0}, {0}))
        self.assertEqual((by_tex[0x2490], by_tex[0x2410], by_tex[0x2290]), ({1}, {1}, {1}))
        self.assertEqual(sum(d['section'] == 1 for d in m.draws), 7)
        self.assertEqual(sum(d['section'] is None for d in m.draws), 0)

    def test_hwang_section2_packets(self):
        # regression (model.md 2.2 "Draw sections", stage-geometry.md 3.1 0764's spot): Hwang's (0056) section-2 layers are op-2
        # packet draws, one skinned packet each, which the game draws as single triangles in the effects' ordering table; the
        # export had none of their geometry and lost the entry of 0x1f00, so the port drew no section 2 at all
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0056.bin'), 'rb') as f:
            m = A.Model(split(f.read())[0])
        late = {m.texture_index(d['entry']): len(d['skinned']) for d in m.draws if d['section'] == 2}
        self.assertEqual(late, {0x1e80: 8, 0x1f00: 1, 0x2700: 1})
        self.assertEqual(sum(len(d['entry']['packets']) for d in m.draws), 10)
        self.assertEqual(m.stats['unparsed'], 0)

    def test_uv_animated_entries_keep_their_chains(self):
        # regression: 0104's entries with a UV animation (op 8 after the texture) read the animation's words as the program and
        # the chain (0: no geometry), and the entries after them in the same list were lost
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0104.bin'), 'rb') as f:
            m = A.Model(split(f.read())[0])
        self.assertEqual([d for d in m.draws if not d['entry']['chain'] and not d['entry']['packets']], [])
        self.assertEqual([d for d in m.draws if not d['skinned'] and not d['rigid']], [])

    def test_billboard_nodes(self):
        # model.md 3.2 "Modifier programs": the op 0xc0 nodes of the a5 models, all of them rigid, unlit (program 5) and of section
        # 1: Abyss's aura (two nodes on mune2, texture 0x1a90, Cd - Cs As), Inferno's flames (five bones, two draws each), Night
        # Terror's wing flames (with the weight op before them in 0592 / 0594 / 0596)
        def billboards(slot):
            with open(os.path.join(os.environ['SC3_A5_DIR'], slot + '.bin'), 'rb') as f:
                m = A.Model(split(f.read())[0])
            ds = [d for d in m.draws if A.is_billboard(d)]
            for d in ds:
                self.assertTrue(d['rigid'] and not d['skinned'], slot)
                self.assertEqual((A.program_arg(d['entry']) & 0xf, d['section']), (5, 1), slot)
            return m, ds
        m, ds = billboards('0170')
        self.assertEqual([(d['bone'], m.texture_index(d['entry'])) for d in ds], [(1, 0x1a90), (1, 0x1a90)])
        self.assertEqual([op[0] for op in ds[0]['modifier']], [A.PROG_BILLBOARD])
        self.assertTrue(any(d['bone'] == 1 and not A.is_billboard(d) for d in m.draws))       # the lightning on the chest stays
        _, ds = billboards('0104')
        self.assertEqual(sorted({d['bone'] for d in ds}), [3, 6, 10, 14, 18])
        self.assertEqual(len(ds), 10)
        _, ds = billboards('0592')
        self.assertEqual(len(ds), 8)
        self.assertEqual([op[0] for op in ds[0]['modifier']], [3, A.PROG_BILLBOARD])

    def test_mitsurugi_bind_pose(self):
        # regression: with the +0x00 vector read as a rest quaternion, bones without shared vertices took an arbitrary
        # orientation and the cloth residual was 4 mm (model.md 5.4); the Euler rest of +0x20 closes it
        _, residual = A.bind_pose(self.model)
        self.assertLess(residual, 1e-4)

    def test_helper_rules_reproduce_the_authoring_pose(self):
        # the 28 helper bones of 0008, evaluated on the recovered authoring pose, land on their fitted frames
        B, _ = A.bind_pose(self.model)
        R0 = A.rest_rotations(self.model.bones, B)
        W = A.pose_frames(self.model.bones, {i: A.mat_to_quat(R0[i])[None] for i in range(21) if i in R0}, R0)
        helpers = [b['i'] for b in self.model.bones if b['valid'] and b['kind'] in A.HELPER_KINDS]
        self.assertEqual(len(helpers), 28)
        for i in helpers:
            np.testing.assert_allclose(W[i][0], B[i], atol=1e-5, err_msg=self.model.bones[i]['name'])

    def test_helper_rules_close_the_joint_gaps(self):
        # regression for the helper rules: vertices bound across an animated joint (spring cloth excluded) spread less
        # between their influences than with the helpers rigid on their parents (rules: mean 6.5 cm vs 7.3 cm, 0608 sample)
        m = self.model
        B, _ = A.bind_pose(m)
        R0 = A.rest_rotations(m.bones, B)

        def group(b):
            while b > 20 and m.bones[b]['parent'] != 0xff:
                b = m.bones[b]['parent']
            return b
        V = []
        for d in m.draws:
            for pk in d['skinned']:
                for v in pk['verts']:
                    ps = [(d['palette'][s], pp / w) for pp, w, nn, s in v['parts'] if w > 1e-3]
                    if len({group(b) for b, _ in ps}) > 1 and all(m.bones[b]['kind'] != A.SWING_KIND for b, _ in ps):
                        V.append(ps)
        pk = A.parse_motion_pack(self.pack)
        gaps = {False: [], True: []}
        for ci in range(0, pk['count'], 24):
            if pk['offsets'][ci] == pk['ends'][ci]:
                continue
            cl = self.clip(ci)
            ch = cl.channels(cl.nstored // 2)
            for hp in gaps:
                W = A.pose_world(m.bones, ch, R0, helpers=hp)
                for ps in V:
                    pts = [W[b][:3, :3] @ q + W[b][:3, 3] for b, q in ps]
                    gaps[hp].append(max(np.linalg.norm(x - y) for x in pts for y in pts))
        self.assertLess(np.mean(gaps[True]), 0.95 * np.mean(gaps[False]))
        self.assertLess(np.percentile(gaps[True], 90), np.percentile(gaps[False], 90))

    def test_mitsurugi_textures_use_their_own_upload_group(self):
        # regression for the chest / obi noise: descriptors 0x2e90..0x3110 (slot 0) share VRAM with the hair group 1
        # (0x3410, 0x3710); each texture must equal its decode against a memory holding only its own group
        import a2_gstx
        from gsmem import GSMem
        m = self.model
        d = m.blob[m.h['pack']:m.h['footer']]
        info = a2_gstx.parse(d)
        self.assertEqual([a[2] & 0xffff for a in info['A']], [38, 2, 1])
        own = []
        for grp in info['groups']:
            g = GSMem()
            for u in grp:
                a2_gstx.apply_upload(g, d, u)
            own.append(g)
        tex = {t['pos']: t for t in m.textures()}
        self.assertEqual({p: tex[p]['idx'] for p in (0x3410, 0x3710, 0x3380)}, {0x3410: 0, 0x3710: 1, 0x3380: 0})
        for dsc in info['descs']:
            want = a2_gstx.decode_texture(own[dsc['slot']], a2_gstx.tex0_fields(dsc['tex0']), dsc['w'], dsc['h'])
            np.testing.assert_array_equal(tex[dsc['pos']]['rgba'], want, err_msg=hex(dsc['pos']))

    def test_weapon_segments(self):
        # WEAP 0498: three 512x256 PSMCT32 textures in segments 0..2 of group 0 (segment 1 at block 13376, segment 2 over
        # segment 0); each descriptor (byte +0x0b >> 4 = segment) must show its own segment's image
        import a2_gstx
        from gsmem import GSMem
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0498.bin'), 'rb') as f:
            m = A.Model(split(f.read())[0])
        d = m.blob[m.h['pack']:m.h['footer']]
        info = a2_gstx.parse(d)
        self.assertEqual([len(g) for g in info['segments']], [3, 1])
        tex = {t['pos']: t['rgba'] for t in m.textures()}
        for dsc in info['descs']:
            g = GSMem()
            for u in info['segments'][dsc['slot']][dsc['seg']]['uploads']:
                a2_gstx.apply_upload(g, d, u)
            want = a2_gstx.decode_texture(g, a2_gstx.tex0_fields(dsc['tex0']), dsc['w'], dsc['h'])
            np.testing.assert_array_equal(tex[dsc['pos']], want, err_msg=hex(dsc['pos']))
        self.assertEqual(sorted(dsc['seg'] for dsc in info['descs']), [0, 1, 2])

    def test_mitsurugi_spring_records(self):
        springs, colliders = A.swing_records(self.model)
        self.assertEqual((len(springs), len(colliders)), (65, 5))
        by = {s['name']: s for s in springs}
        s = by['SLEEVE_r01__SWING']
        self.assertEqual((s['colliders'], s['links'], s['mode_a']), ([96], [87], 4))
        self.assertEqual(self.model.bones[96]['name'], 'WAIST__SHIT')
        self.assertAlmostEqual(s['k'], 0.08 * A.SWING_CK_60HZ, places=7)
        self.assertAlmostEqual(s['damp'], 0.9, places=6)
        a = by['ARMOR_SHOULDER_l01__SWING']                     # armour plate: constant pull down (mode 0), no damping
        self.assertEqual((a['mode_a'], a['wind'], a['colliders']), (0, False, [130]))
        self.assertAlmostEqual(a['damp'], 1.0)

    def test_extended_spring_record(self):
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0014.bin'), 'rb') as f:
            springs, _ = A.swing_records(A.Model(split(f.read())[0]))
        s = next(x for x in springs if x['name'] == 'TAREbr1__SWING')
        self.assertEqual((s['flags'] & 4, s['ext_mode'], s['mode_b']), (4, 2, 2))
        self.assertAlmostEqual(s['damp'], 0.6 ** 0.3, places=5)
        self.assertAlmostEqual(s['radius'], 0.15090590715408325, places=7)

    def test_weapon_parents_of_the_clips(self):
        # clip 6: katana (bone 21) in te_r, scabbard (bone 22) on koshi; clip 0 leaves the scabbard to the weapon layer
        self.assertEqual(self.clip(6).parents[:2], [9, 14])
        self.assertEqual(A.extra_parent_bone(self.clip(6).parents[1]), ('bone', 12))
        self.assertEqual(self.clip(0).parents[:2], [9, -3])

    def clip(self, i):
        pk = A.parse_motion_pack(self.pack)
        return A.Clip(self.pack[pk['offsets'][i]:pk['ends'][i]])

    def test_mitsurugi_idle_stands_on_the_floor(self):
        # body frame is Y up: root height (slot 1) + foot joint y ~ 0, and the posed mesh is a standing figure
        cl = self.clip(0)
        ch = cl.channels(0)
        W = A.pose_world(self.model.bones, ch)
        root_y = ch[1][1][1] * 1e-3
        assert W[16] is not None and W[20] is not None
        feet = min(W[16][1, 3], W[20][1, 3])              # tsumasaki_r / tsumasaki_l
        self.assertLess(abs(root_y + feet), 0.1)
        mesh = self.model.posed_mesh(W)
        height = mesh['pos'][:, 1].max() + root_y
        self.assertTrue(1.6 < height < 2.0, height)

    def test_clip6_is_a_lying_pose(self):
        # clip 6 (fine units, root 0.139 m): the body lies along the floor, nothing reaches higher than 0.6 m
        cl = self.clip(6)
        self.assertTrue(cl.flags & 0x4000)
        ch = cl.channels(0)
        mesh = self.model.posed_mesh(A.pose_world(self.model.bones, ch))
        self.assertLess(mesh['pos'][:, 1].max() + ch[1][1][1] * 6.25e-5, 0.6)

    def test_hitbones_on_matrix_slots(self):
        ch = split(pathlib.Path(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin')).read_bytes())
        names = [b['name'] for b in A.Model(ch[0]).bones]
        recs = A.hitbones(ch[1])
        self.assertEqual(len(recs), 17)
        # the slot is a matrix-array slot (engine bone + 2): the big chest sphere sits on mune2, the head's on atama
        self.assertEqual(names[recs[1]['slot'] - 2], 'mune2')
        self.assertEqual(names[recs[0]['slot'] - 2], 'atama')

    def test_face_records(self):
        # the face objects (FUN_001ca468 kind 3): 26 bones 60..85, the eyes 62 / 70 under atama with the rest the glb bakes
        ch = split(pathlib.Path(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin')).read_bytes())
        m = A.Model(ch[0])
        face = A.face_records(m)
        self.assertEqual([e['i'] for e in face], list(range(60, 86)))
        eyes = [e for e in face if e['eye']]
        self.assertEqual([(e['name'], m.bones[e['parent']]['name']) for e in eyes], [('eye_r', 'atama'), ('eye_l', 'atama')])
        B, _ = A.bind_pose(m)
        R = A.rest_rotations(m.bones, B)
        for e in eyes:
            np.testing.assert_allclose(e['rot'], R[e['i']], atol=1e-4)
        self.assertEqual(eyes[0]['scale'], [1.0, 1.0, 1.0])

    def test_face_poses(self):
        # CHAR chunk 4: 22 expression clips over the 26 face bones (FUN_001cbb98's table 0x4c3500) and the 128-byte selector;
        # the records are absolute local transforms: pose 0's bikon_r (bone 66, record 6) sits at its bone-table rest
        ch = split(pathlib.Path(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin')).read_bytes())
        fp = A.face_poses(ch[4])
        assert fp is not None
        self.assertEqual((len(fp['poses']), len(fp['selector'])), (22, 128))
        self.assertEqual([sorted(r) for r in fp['poses'][0][:8]], [['t'], ['t'], ['r'], ['r'], ['t'], ['t'], ['r', 't'], ['t']])
        self.assertEqual(sorted(fp['poses'][0][24]), ['r', 's'])
        face = {e['i']: e for e in A.face_records(A.Model(ch[0]))}
        np.testing.assert_allclose(fp['poses'][0][6]['t'], face[66]['t'], atol=2e-4)
        np.testing.assert_allclose(np.abs(fp['poses'][0][6]['r']), np.abs(A.mat_to_quat(face[66]['rot'])), atol=2e-3)
        self.assertEqual(fp['selector'][:4], [0, 1, 2, 0x80])
        self.assertTrue(all(b & 0x7f < 22 for b in fp['selector']))

    def test_hand_clips(self):
        # a5/0002: 164 hand clips of 25 shorts (5 fingers x (axis-angle, two hinges), table 0x4c33c8), Mitsurugi's shape 0
        # right hand (clip 38 of docs/data/hand_shapes.csv) one stored frame at half rate
        clips = A.hand_clips(pathlib.Path(os.path.join(os.environ['SC3_A5_DIR'], '0002.bin')).read_bytes())
        self.assertEqual(len(clips), 164)
        self.assertTrue(all(c['shorts'].shape[1] == 25 for c in clips))
        self.assertEqual((clips[38]['frames'], clips[38]['flags'] & 0xc, clips[38]['shorts'].shape[0]), (2, 4, 1))
        self.assertEqual(sum(3 if t == 2 else 1 for t in A.HAND_TYPES), 25)

    def test_face_types_cover_26_records(self):
        # every data channel steps to the next record, 0x18 steps back: 50 mask bits, 114 shorts, 26 records
        p = n = top = 0
        for t in A.FACE_TYPES:
            if t == 0x18:
                p -= 1
                continue
            n += 3
            p += 1
            top = max(top, p)
        self.assertEqual((len(A.FACE_TYPES), n, top), (50, 114, A.FACE_SLOTS))


if __name__ == '__main__':
    unittest.main()
