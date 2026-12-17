#!/usr/bin/env python3
"""Tests for gltf.py: GLB framing, accessor bounds, skin and animation structure.  Run: python3 -I tools/test_gltf.py"""
import os
import struct
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gltf as G  # noqa: E402

PNG_1x1 = bytes.fromhex('89504e470d0a1a0a0000000d4948445200000001000000010806000000'
                        '1f15c4890000000d49444154789c6360f8cf00000301010018dd8db00000000049454e44ae426082')


def build():
    g = G.Gltf()
    tex = g.texture(PNG_1x1, 'px')
    mat = g.material('m', tex)
    pos = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0]], float)
    joints = np.array([[0, 1, 0, 0]] * 3)
    weights = np.array([[0.5, 0.5, 0, 0]] * 3)
    mesh = g.mesh('tri', [dict(attributes={'POSITION': pos, 'NORMAL': np.tile([0, 0, 1.0], (3, 1)), 'TEXCOORD_0': pos[:, :2],
                                           'JOINTS_0': joints, 'WEIGHTS_0': weights}, indices=[[0, 1, 2]], material=mat)])
    root = g.node('root')
    j0 = g.node('j0', parent=root)
    j1 = g.node('j1', parent=j0, translation=[0, 1, 0])
    skin = g.skin([j0, j1], [np.eye(4), np.eye(4)], skeleton=j0)
    g.node('body', parent=root, mesh=mesh, skin=skin)
    g.animation('spin', [(j1, 'rotation', [0.0, 1.0], [[0, 0, 0, 1], [0, 0, 0.7071068, 0.7071068]])])
    g.scene([root])
    return g


class GlbTests(unittest.TestCase):
    def test_framing(self):
        data = build().glb()
        magic, ver, total = struct.unpack_from('<III', data, 0)
        self.assertEqual((magic, ver, total), (0x46546C67, 2, len(data)))
        jl = struct.unpack_from('<I', data, 12)[0]
        self.assertEqual(jl % 4, 0)
        self.assertEqual(len(data) % 4, 0)

    def test_roundtrip_accessors_in_bounds(self):
        j, binc = G.read_glb(build().glb())
        for i, a in enumerate(j['accessors']):
            arr = G.accessor_array(j, binc, i)
            self.assertEqual(len(arr), a['count'])
        for v in j['bufferViews']:
            self.assertEqual(v['byteOffset'] % 4, 0)
            self.assertLessEqual(v['byteOffset'] + v['byteLength'], len(binc))
        pos = j['meshes'][0]['primitives'][0]['attributes']['POSITION']
        self.assertEqual(j['accessors'][pos]['max'], [1.0, 1.0, 0.0])

    def test_skin_and_animation_references(self):
        j, binc = G.read_glb(build().glb())
        s = j['skins'][0]
        self.assertEqual(len(G.accessor_array(j, binc, s['inverseBindMatrices'])), len(s['joints']))
        prim = j['meshes'][0]['primitives'][0]
        jn = G.accessor_array(j, binc, prim['attributes']['JOINTS_0'])
        self.assertLess(jn.max(), len(s['joints']))
        w = G.accessor_array(j, binc, prim['attributes']['WEIGHTS_0'])
        np.testing.assert_allclose(w.sum(1), 1.0)
        an = j['animations'][0]
        t = j['accessors'][an['samplers'][0]['input']]
        self.assertEqual((t['min'], t['max']), ([0.0], [1.0]))

    def test_deterministic(self):
        self.assertEqual(build().glb(), build().glb())

    def test_limit_influences(self):
        js, ws = G.limit_influences(list(range(9)), [0.02] + [0.1225] * 8)
        self.assertEqual(len(js), 8)
        self.assertNotIn(0, js[:8])               # the smallest weight is dropped
        self.assertAlmostEqual(sum(ws), 1.0)

    def test_texture_sampler_says_the_mip_levels(self):
        # model.md 2.2 "Texture filter": a descriptor without mip levels (TEX1 MXL 0) gets minFilter LINEAR, which Godot's importer
        # turns into the material's texture_filter LINEAR (StageShade.has_mips); the default keeps LINEAR_MIPMAP_LINEAR
        g = G.Gltf()
        a = g.texture(b'png0')
        b = g.texture(b'png1', mips=False)
        c = g.texture(b'png2', mips=False)
        s = g.j['samplers']
        self.assertEqual(s[g.j['textures'][a]['sampler']]['minFilter'], G.MIN_MIPMAP)
        self.assertEqual(s[g.j['textures'][b]['sampler']]['minFilter'], G.MIN_LINEAR)
        self.assertEqual(g.j['textures'][b]['sampler'], g.j['textures'][c]['sampler'])

    def test_texture_samplers_are_shared_in_any_order(self):
        # regression: only the last sampler was reused, so textures alternating in wrap or filter added a sampler each
        g = G.Gltf()
        kinds = [dict(), dict(wrap=33071), dict(mips=False), dict()] * 3                    # 33071 CLAMP_TO_EDGE
        idx = [g.texture(b'png%d' % i, **k) for i, k in enumerate(kinds)]
        self.assertEqual(len(g.j['samplers']), 3)
        got = [g.j['textures'][t]['sampler'] for t in idx]
        self.assertEqual(got, [0, 1, 2, 0] * 3)
        self.assertEqual(g.j['samplers'][1], dict(magFilter=G.MIN_LINEAR, minFilter=G.MIN_MIPMAP, wrapS=33071, wrapT=33071))

    def test_matrix_is_column_major(self):
        g = G.Gltf()
        M = np.eye(4)
        M[:3, 3] = [1, 2, 3]
        n = g.node('n', matrix=M)
        self.assertEqual(g.j['nodes'][n]['matrix'][12:15], [1.0, 2.0, 3.0])


if __name__ == '__main__':
    unittest.main()
