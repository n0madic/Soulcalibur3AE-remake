#!/usr/bin/env python3
"""Tests for sc3_gltf.py.  Synthetic tests always; SC3_A5_DIR / SC3_A4_DIR / SC3_A2_DIR (dirs with NNNN.bin) add real-data
checks (Mitsurugi 0008 + clips 0608, stage 0102, the effect texture set a2/0000).

    python3 -I tools/test_sc3_gltf.py
"""
import base64
import collections
import io
import os
import pathlib
import re
import struct
import sys
import types
import unittest
from typing import cast

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a4_parse as A  # noqa: E402
import a5_parse as a5  # noqa: E402
import gltf as G  # noqa: E402
import sc3_gltf as S  # noqa: E402
from chunks import split  # noqa: E402
from test_chunks import build as container  # noqa: E402


def fake_clip(flags, frames):
    """frames: list of {slot: (type, shorts)}."""
    return types.SimpleNamespace(flags=flags, nstored=len(frames), slots=sorted(frames[0]),
                                 channels=lambda f: {s: (t, np.asarray(v, float)) for s, (t, v) in frames[f].items()})


class ClipTrackTests(unittest.TestCase):
    def test_times_units_and_yaw(self):
        # half rate (flag 4) -> one stored frame per 2 fields; fine units (0x4000) -> 6.25e-5 m; yaw 0x4000 = quarter turn
        fr = [{1: (0x13, [0, 16000, 0, 16384]), 2: (2, [0, 0, 0])}] * 3
        times, tr = S.clip_tracks(fake_clip(0x4004, fr))
        np.testing.assert_allclose(times, [0, 2 / 59.94, 4 / 59.94])
        np.testing.assert_allclose(tr['root_t'][0], [0, 1.0, 0])
        np.testing.assert_allclose(tr['root_r'][0], [0, np.sin(np.pi / 4), 0, np.cos(np.pi / 4)])
        np.testing.assert_allclose(tr[0][0], [0, 0, 0, 1])           # slot 2 = bone 0, zero rotation
        self.assertEqual(len(tr[20]), 3)                              # absent body slots are identity tracks

    def test_quaternion_sign_continuity(self):
        # angle +0.49 turn then -0.49 turn about the same axis: q and -q are the same rotation, the track must not flip sign
        fr = [{1: (0x13, [0, 1000, 0, 0]), 2: (2, [32112, 0, 0])}, {1: (0x13, [0, 1000, 0, 0]), 2: (2, [-32112, 0, 0])}]
        _, tr = S.clip_tracks(fake_clip(0, fr))
        self.assertGreater(np.dot(tr[0][0], tr[0][1]), 0)


def weapon_clip(parents, frames, flags=0) -> a5.Clip:
    """Fake clip with extra-bone parent bytes (header +0x12) and channels per stored frame."""
    c = fake_clip(flags, frames)
    c.parents = list(parents) + [-2] * (9 - len(parents))
    c.unit = 6.25e-5 if flags & 0x4000 else 1e-3
    return cast(a5.Clip, c)


class WeaponTrackTests(unittest.TestCase):
    """Weapon joints (extra bones 21..29): parent from the clip header, local transform from slots 25+2k / 26+2k."""

    @staticmethod
    def bones():
        # body bones 0..20 as roots at x = 0.1 * i (identity rotations), te_r = 7 and koshi = 12 among them
        return [dict(i=i, name='b%d' % i, valid=True, parent=0xff, t=(0.1 * i, 0.0, 0.0), kind=0) for i in range(21)]

    def test_defaults_are_the_most_common_placement(self):
        quarter = [16384, 0, 0]                                  # 90 deg about x
        on_belt = {25: (3, [0, 0, 0]), 26: (0x16, [0, 0, 0]), 27: (3, [100, 0, 0]), 28: (0x16, quarter)}
        in_hand = {25: (3, [0, 0, 0]), 26: (0x16, [0, 0, 0]), 27: (3, [0, 50, 0]), 28: (0x16, [0, 0, 0])}
        clips = [weapon_clip([9, 14], [on_belt]), weapon_clip([9, 13], [in_hand]), weapon_clip([9, 14], [on_belt]),
                 weapon_clip([9, -2], [in_hand])]
        d = S.weapon_defaults(clips, {21: 'buki_1', 22: 'buki_2', 23: 'buki_3'})
        self.assertEqual(d[22][0], 14)
        np.testing.assert_allclose(d[22][1], [0.1, 0, 0])
        np.testing.assert_allclose(d[22][2], [np.sqrt(0.5), 0, 0, np.sqrt(0.5)], atol=1e-6)
        self.assertEqual(d[23][0], S.WEAPON_REST_HANDS[1] + 2)   # never placed: te_l, no offset

    def test_weapon_layer_places_the_layer_bones(self):
        # the weapon layer (a5/0000 chunk 9) gives parent and transform of the bones it places; the others keep the pack default
        in_hand = {25: (3, [0, 0, 0]), 26: (0x16, [0, 0, 0]), 27: (3, [0, 50, 0]), 28: (0x16, [0, 0, 0])}
        on_belt = {25: (3, [0, 0, 0]), 26: (0x16, [0, 0, 0]), 27: (3, [100, 0, 0]), 28: (0x16, [0, 0, 0])}
        clips = [weapon_clip([9, 13], [in_hand])] * 2
        layer = weapon_clip([9, 14, -3], [on_belt], flags=0x10080)
        d = S.weapon_defaults(clips, {21: 'buki_1', 22: 'buki_2', 23: 'buki_3'}, layer)
        self.assertEqual((d[21][0], d[22][0], d[22][3]), (9, 14, True))
        np.testing.assert_allclose(d[22][1], [0.1, 0, 0])
        self.assertEqual(d[23][0], S.WEAPON_REST_HANDS[1] + 2)                  # the layer does not place it: pack default
        self.assertFalse(S.weapon_defaults(clips, {21: 'buki_1'}, weapon_clip([9], [on_belt], flags=0x110000))[21][3])

    def test_grip_tilt(self):
        # a clip with flag 0x1000 tilts the weapons the layer puts in a hand by 24 degrees about z (te_r +, te_l -)
        bones = self.bones()
        tr = {b: np.tile([0.0, 0.0, 0.0, 1.0], (1, 1)) for b in range(21)}
        ident = np.array([0.0, 0.0, 0.0, 1.0])
        for flags, parent, want in ((0x1000, 9, S.GRIP_TILT_Q[9]), (0x1000, 13, S.GRIP_TILT_Q[13]), (0, 9, ident)):
            cl = weapon_clip([-3], [{}], flags=flags)
            der = S.derived_tracks(cl, bones, tr, None, {21: 'buki_1'}, {21: (parent, np.zeros(3), ident, True)})
            np.testing.assert_allclose(der[('r', 21)][0], want, atol=1e-9)
        cl = weapon_clip([-3], [{}], flags=0x1000)
        der = S.derived_tracks(cl, bones, tr, None, {21: 'buki_1'}, {21: (9, np.zeros(3), ident, False)})
        np.testing.assert_allclose(der[('r', 21)][0], ident, atol=1e-9)                  # the layer turns it off
        self.assertAlmostEqual(np.degrees(2 * np.arcsin(S.GRIP_TILT_Q[9][2])), 24.0, places=5)
        q = S.qmul([0, 0, np.sqrt(0.5), np.sqrt(0.5)], [np.sqrt(0.5), 0, 0, np.sqrt(0.5)])
        np.testing.assert_allclose(a5._quat_mats(q), a5._quat_mats([0, 0, np.sqrt(0.5), np.sqrt(0.5)]) @ a5._quat_mats(
            [np.sqrt(0.5), 0, 0, np.sqrt(0.5)]), atol=1e-12)                              # Hamilton: R(a b) = R(a) R(b)

    def test_derived_tracks_place_the_weapon_in_its_parent_bone(self):
        bones = self.bones()
        frames = [{25: (3, [0, 1600, 0]), 26: (0x16, [0, 0, 0])}, {25: (3, [0, 3200, 0]), 26: (0x16, [16384, 0, 0])}]
        cl = weapon_clip([9, -3], frames, flags=0x4000)
        tr = {b: np.tile([0.0, 0.0, 0.0, 1.0], (2, 1)) for b in range(21)}
        defaults = {22: (14, np.array([0.0, 0.0, 0.2]), np.array([0.0, 0.0, 0.0, 1.0]))}
        der = S.derived_tracks(cl, bones, tr, None, {21: 'buki_1', 22: 'buki_2'}, defaults)
        np.testing.assert_allclose(der[('t', 21)], [[0.7, 0.1, 0], [0.7, 0.2, 0]], atol=1e-12)     # te_r at x = 0.7
        np.testing.assert_allclose(der[('r', 21)][1], [np.sqrt(0.5), 0, 0, np.sqrt(0.5)], atol=1e-12)
        np.testing.assert_allclose(der[('t', 22)], [[1.2, 0, 0.2]] * 2, atol=1e-12)               # default: koshi + 0.2 z

    def test_weapon_parents_name_the_body_bone(self):
        # the joints a clip places on a body bone (parent byte >= 2) carry that bone, so the runtime can put them on its final
        # pose (after the hand IK); byte 1 carries CLIP_ROOT, byte -1 CLIP_KEEP, the placement (0) none
        cl = weapon_clip([9, -1, 1, 0], [{}])
        par = S.weapon_parents(cl, {21: 'buki_1', 22: 'buki_2', 23: 'buki_3', 24: 'buki_4'})
        self.assertEqual({k: par[k] for k in ('buki_1', 'buki_2', 'buki_3')},
                         {'buki_1': 7, 'buki_2': S.CLIP_KEEP, 'buki_3': S.CLIP_ROOT})
        self.assertNotIn('buki_4', par)

    def test_root_locals_before_the_size(self):
        # regression (Tira's katana-ring on the root under common clip 851 4 cm off: the body-relative track carried the
        # exporting model's size 1.0, the game the wearer's 0.9408): a clip's local on the root slot is exported unscaled
        bones = self.bones()
        tr = {b: np.tile([0.0, 0.0, 0.0, 1.0], (1, 1)) for b in range(21)}
        der = S.derived_tracks(weapon_clip([1], [{25: (3, [100, -500, -400]), 26: (0x16, [0, 0, 0])}]), bones, tr, None,
                               {21: 'buki_1'}, {}, 1.5)
        np.testing.assert_allclose(der[('lt', 21)][0], [0.1, -0.5, -0.4], atol=1e-12)

    def test_weapon_parents_mark_the_layer_bytes(self):
        # regression (Mitsurugi's scabbard in te_l under the common clips, 0.3 m off the game's koshi): bytes -2 / -3 are
        # left to the playing fighter's weapon layer at run time, not baked from the exporting pack's default, so they carry
        # CLIP_LAYER (CLIP_LAYER_TILT in a GRIP_TILT clip) for all nine extra bones, those the model lacks by buki_<k + 1>
        par = S.weapon_parents(weapon_clip([9, -3, -2], [{}]), {21: 'buki_1', 22: 'buki_2'})
        self.assertEqual(par, dict({'buki_1': 7}, **{'buki_%d' % k: S.CLIP_LAYER for k in range(2, 10)}))
        tilt = S.weapon_parents(weapon_clip([-2], [{}], flags=S.GRIP_TILT), {21: 'buki_1'})
        self.assertEqual(tilt['buki_1'], S.CLIP_LAYER_TILT)
        bones = self.bones()
        tr = {b: np.tile([0.0, 0.0, 0.0, 1.0], (1, 1)) for b in range(21)}
        q = np.array([0.0, 0.0, 0.0, 1.0])
        der = S.derived_tracks(weapon_clip([-3], [{}]), bones, tr, None, {21: 'buki_1'}, {21: (9, np.zeros(3), q, True)})
        self.assertNotIn(('lt', 21), der)                                   # no local of the pack's default to blend

    def test_weapon_parents_name_the_parent_joint(self):
        # regression (Night Terror's wing links torn while the look turned mune2): a joint chained to another extra bone
        # (byte 23 = buki_1, byte 30 = buki_8, which another wearer of the pack may have) carries that bone, so the runtime
        # places it after its parent; the joint itself (byte 27 = buki_5 for buki_5) carries none
        cl = weapon_clip([9, 23, -2, 30, 27], [{}])
        par = S.weapon_parents(cl, {21: 'buki_1', 22: 'buki_2', 23: 'buki_3', 24: 'buki_4', 25: 'buki_5'})
        self.assertEqual({k: par[k] for k in ('buki_1', 'buki_2', 'buki_3', 'buki_4')},
                         {'buki_1': 7, 'buki_2': 21, 'buki_3': S.CLIP_LAYER, 'buki_4': 28})
        self.assertNotIn('buki_5', par)

    def test_clip_locals_of_joints_the_model_lacks(self):
        # regression (Li Long's third and fourth nunchaku joints off by 0.36 m under the common clips): the common pack is
        # exported on a model with two joints, but its clips place all nine; every extra bone the clip places gets its own
        # local ('lt' / 'lr', before the size), so a wearer with more joints takes them
        bones = self.bones()
        tr = {b: np.tile([0.0, 0.0, 0.0, 1.0], (1, 1)) for b in range(21)}
        frames = [{29: (3, [80, -40, 220]), 30: (0x16, [0, 0, 0])}]
        der = S.derived_tracks(weapon_clip([9, 9, 13], frames), bones, tr, None, {21: 'buki_1'}, {}, 1.2)
        np.testing.assert_allclose(der[('lt', 23)][0], [0.08, -0.04, 0.22], atol=1e-12)
        np.testing.assert_allclose(der[('lr', 23)][0], [0, 0, 0, 1], atol=1e-12)
        par = S.weapon_parents(weapon_clip([9, 9, 13], frames), {21: 'buki_1'})
        self.assertEqual({k: par[k] for k in ('buki_1', 'buki_2', 'buki_3')}, {'buki_1': 7, 'buki_2': 7, 'buki_3': 11})

    def test_weapon_translation_takes_the_fighter_size(self):
        # regression: the weapons stood at the clip's unscaled local translation; the game's weapon slots are the clip's
        # translation in the parent's frame times the fighter size +0x3c0 (Tira 0654: 0.9408, not the weapon scale 0.96)
        bones = self.bones()
        frames = [{25: (3, [0, 1600, 0]), 26: (0x16, [0, 0, 0])}]
        cl = weapon_clip([9, -3], frames, flags=0x4000)
        tr = {b: np.tile([0.0, 0.0, 0.0, 1.0], (1, 1)) for b in range(21)}
        defaults = {22: (14, np.array([0.0, 0.0, 0.2]), np.array([0.0, 0.0, 0.0, 1.0]))}
        der = S.derived_tracks(cl, bones, tr, None, {21: 'buki_1', 22: 'buki_2'}, defaults, 0.9408)
        np.testing.assert_allclose(der[('t', 21)][0], [0.7, 0.1 * 0.9408, 0], atol=1e-12)          # te_r + scaled local
        np.testing.assert_allclose(der[('t', 22)][0], [1.2, 0, 0.2 * 0.9408], atol=1e-12)          # the default too


class GeometryTests(unittest.TestCase):
    def test_orient_triangles_follows_vertex_normals(self):
        # regression: strips of the opposite sense came out inside out (dark facets under double-sided lighting)
        pos = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0]], float)
        nrm = np.tile([0, 0, 1.0], (3, 1))
        np.testing.assert_array_equal(S.orient_triangles(pos, nrm, np.array([[0, 2, 1]])), [[0, 1, 2]])
        np.testing.assert_array_equal(S.orient_triangles(pos, nrm, np.array([[0, 1, 2]])), [[0, 1, 2]])
        big = np.vstack([nrm[:2], [[0, 0, -a5.VU_BIG]]])                # one of no number (a5_parse.vu_numbers) does not turn it
        np.testing.assert_array_equal(S.orient_triangles(pos, big, np.array([[0, 1, 2]])), [[0, 1, 2]])

    def test_culled_draws_keep_their_micro_programs_order(self):
        # model.md 2.2 "Back-face culling": a culled draw's triangles keep the program's order (its drawn side front), the
        # others are oriented by their normals
        pk = dict(adc=np.array([1, 1, 0, 0]), flip=1)
        self.assertEqual(S.packet_triangles(dict(w8=0x00210401), pk), ([(0, 1, 2), (2, 1, 3)], True))
        self.assertEqual(S.packet_triangles(dict(w8=0x00410401), pk), ([(0, 1, 2), (2, 1, 3)], False))
        pos = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0]], float)
        bt = S._Batches(False)
        bt.add('k', pos, np.tile([0, 0, 1.0], (3, 1)), np.zeros((3, 2)), [(0, 2, 1)], wound=True)
        bt.add('k', pos, np.tile([0, 0, 1.0], (3, 1)), np.zeros((3, 2)), [(0, 2, 1)])
        np.testing.assert_array_equal(np.concatenate(bt.data['k']['tris']), [[0, 2, 1], [3, 4, 5]])

    def test_layer_keys_keep_the_draw_order_of_the_layers(self):
        # regression (save state 750, Rock's fur): the primitives were sorted by key, so a blended material's two runs drew as one
        # and its layers stacked in name order; now every interrupted run of a layered material is a primitive of its own
        g = S.Gltf()
        g.j['materials'] = [dict(name='op'), dict(name='bl', alphaMode='BLEND'), dict(name='add__add', alphaMode='BLEND'),
                            dict(name='env', alphaMode='MASK')]
        env = ('env', 9, 'op', (1.0, 1.0), False)
        mats = {'op': 0, 'bl': 1, 'add': 2, env: 3}
        keys = {0: 'op', 1: 'bl', 2: 'bl', 3: 'add', 4: 'op', 5: 'bl', 6: env, 7: 'bl', 8: 'missing'}
        model = types.SimpleNamespace(draws=[{}] * len(keys))
        out = S.layer_keys(g, model, keys, mats)
        self.assertEqual([out[i] for i in range(len(keys))],
                         ['op', 'bl', 'bl', 'add', 'op', ('bl', 'run', 1), env, ('bl', 'run', 2), 'missing'])
        self.assertEqual(mats[('bl', 'run', 1)], 1)
        self.assertEqual(mats[('bl', 'run', 2)], 1)
        b = S._Batches(False, in_order=True)
        tri = np.zeros((3, 3))
        for i in range(8):
            b.add(out[i], tri, np.tile([0, 0, 1.0], (3, 1)), np.zeros((3, 2)), [[0, 1, 2]])
        self.assertEqual([p['material'] for p in b.primitives(mats)], [0, 1, 2, 1, 3, 1])

    def test_skin_channels_pack_the_influences(self):
        J = np.array([[3, 7, 0, 0, 0, 0, 0, 0], [180, 0, 0, 0, 0, 0, 0, 0]])
        W = np.array([[0.75, 0.25, 0, 0, 0, 0, 0, 0], [1.0, 0, 0, 0, 0, 0, 0, 0]])
        ch = S.skin_channels(np.array([[0.0, 2.0, 0.0], [1.0, 0.0, 0.0]]), J, W)
        self.assertEqual(sorted(ch), ['TEXCOORD_2', 'TEXCOORD_3', 'TEXCOORD_4', 'TEXCOORD_5'])     # at most 4 influences
        np.testing.assert_array_equal(np.hstack([ch['TEXCOORD_2'], ch['TEXCOORD_3']]), [[0, 2, 0, 1], [1, 0, 0, 1]])
        np.testing.assert_array_equal(np.hstack([ch['TEXCOORD_4'], ch['TEXCOORD_5']]), [[6.75, 14.25, 0, 0], [361, 0, 0, 0]])
        W[1, 5] = 0.5
        self.assertIn('TEXCOORD_7', S.skin_channels(np.zeros((2, 3)), J, W))

    def test_billboard_packets_carry_their_own_positions(self):
        # regression (Abyss's aura, model.md 3.2 "Modifier programs"): a node with op 0xc0 was baked onto its bone's frame, so the
        # dish drawn behind him under the camera-facing basis stood beside him; its vertices now sit at the bone's origin with
        # their positions in the node's frame in the custom channel (TEXCOORD_2 / TEXCOORD_3 = Godot's CUSTOM0)
        local = np.array([[0, 0, -1.0], [1, 0, -1.0], [0, 1, -1.0]])
        nrm = np.tile([0, 0, -1.0], (3, 1))
        pos, tris, wound, custom = S.billboard_packet(local, nrm, [(0, 1, 2)], False, [0.5, 1.5, 0.0])
        np.testing.assert_array_equal(pos, np.tile([0.5, 1.5, 0.0], (3, 1)))
        np.testing.assert_array_equal(tris, [[0, 2, 1]])                    # wound on the packet's own positions
        self.assertTrue(wound)
        np.testing.assert_array_equal(custom, np.c_[local, np.zeros(3)])
        _, tris, _, _ = S.billboard_packet(local, nrm, [(0, 1, 2)], True, np.zeros(3))
        np.testing.assert_array_equal(tris, [[0, 1, 2]])                    # a culled draw keeps its program's order
        b = S._Batches(False, in_order=True)
        b.add('bb', pos, nrm, np.zeros((3, 2)), tris, wound=wound, custom=custom)
        (prim,) = b.primitives({'bb': 0})
        np.testing.assert_array_equal(prim['attributes']['TEXCOORD_2'], local[:, :2])
        np.testing.assert_array_equal(prim['attributes']['TEXCOORD_3'], np.c_[local[:, 2], np.zeros(3)])
        b.add('bb', local, nrm, np.zeros((3, 2)), [(0, 1, 2)])
        with self.assertRaises(ValueError):                               # one key: all billboards or none
            b.primitives({'bb': 0})

    def test_runs_split_a_layer_drawn_again_after_another(self):
        # the rule `layer_keys` and a stage node share (`_Runs`): a layered key keeps its run while it repeats, an opaque draw
        # between leaves the run whole (the caller does not ask for it), another layered key ends it
        r = S._Runs()
        self.assertEqual([r.key(k) for k in ('a', 'a', 'b', 'a', 'a', 'b', 'c', 'a')],
                         ['a', 'a', 'b', ('a', 'run', 1), ('a', 'run', 1), ('b', 'run', 1), 'c', ('a', 'run', 2)])
        g = S.Gltf()
        g.j['materials'] = [dict(name='op'), dict(name='bl', alphaMode='BLEND'), dict(name='test', alphaMode='MASK')]
        self.assertEqual([S.layered_material(g, mi) for mi in (0, 1, 2, None)], [False, True, True, False])

    def test_skeleton_nodes_carry_rest_rotations(self):
        # regression: _fighter_tree accepted `rest` but did not pass it on, so every bone node had identity rotation
        bones = [dict(i=0, name='a', valid=True, parent=0xff, t=(0, 0, 0)), dict(i=1, name='b', valid=True, parent=0, t=(1, 0, 0))]
        g = G.Gltf()
        R = np.array([[0, -1, 0], [1, 0, 0], [0, 0, 1.0]])
        _, _, nodes = S._fighter_tree(g, bones, 'f', {1: R})
        np.testing.assert_allclose(g.j['nodes'][nodes[1]]['rotation'], [0, 0, np.sin(np.pi / 4), np.cos(np.pi / 4)], atol=1e-9)
        self.assertNotIn('rotation', g.j['nodes'][nodes[0]])


def fake_weapon():
    """buki_1 (kind 1, fighter slot 21) > S1 (spring, rest a quarter turn about z) > S2 (spring)."""
    b = lambda i, name, kind, index, parent, t, ext=(0.0, 0.0, 0.0): dict(                  # noqa: E731
        i=i, name=name, kind=kind, index=index, parent=parent, t=t, ext=ext, q=(0.0, 0.0, 0.0, 1.0), valid=True)
    return types.SimpleNamespace(bones=[b(0, 'buki_1', 1, 21, 0xff, (0.0, 0.0, 0.0)),
                                        b(1, 'S1__SWING', 11, 1, 0, (0.5, 0.0, 0.0), (0.0, 0.0, 0.25)),
                                        b(2, 'S2__SWING', 11, 2, 1, (0.2, 0.0, 0.0))])


class WeaponBoneTests(unittest.TestCase):
    """Weapon bones: where the engine numbers them from, how a chain of kind-1 bones rests."""

    def test_engine_base_follows_the_fighter_bones(self):
        # regression: the springs were numbered after the CHAR table length, the engine numbers them after the highest
        # CHAR index (Raphael's KEN1__SWING = 158 in RAM, with 168 table entries and indices up to 156)
        chars = [dict(index=i, valid=True) for i in range(28)] + [dict(index=40, valid=False)] * 2
        self.assertEqual(S.engine_base(chars), 28)

    def test_bone_index_names_the_matrix_slots(self):
        # extras.sc3_bone_index: names by the index byte (the matrix arrays' slot - 2), None where no valid bone has it; the trail
        # slot 9 sampler reads a spring's index byte as a slot (remake/engine/weapon_trail.gd)
        m = types.SimpleNamespace(bones=[dict(name='b', index=3, valid=True), dict(name='a', index=1, valid=True),
                                         dict(name=None, index=5, valid=False)])
        self.assertEqual(S.bone_index(m), [None, 'a', None, 'b'])
        self.assertEqual(S.bone_index(types.SimpleNamespace(bones=[])), [])

    def test_whip_segments_rest_along_their_chain(self):
        # regression: buki_2..9 of a whip (each the WEAP child of the previous one) rested in the left hand, which stretched
        # the newly exported skinned whip between the hands; the bone table chains them below buki_1
        bones = WeaponTrackTests.bones()
        w = fake_weapon()
        w.bones[1].update(name='buki_2', kind=1, index=22, ext=(0.0, 0.0, 0.0))
        w.bones[2].update(name='buki_3', kind=1, index=23)
        rest = S._weapon_rest(bones, None, {21: 'buki_1', 22: 'buki_2', 23: 'buki_3'}, w)
        np.testing.assert_allclose(rest[21][1][:3, 3], [0.7, 0, 0])               # te_r
        np.testing.assert_allclose(rest[22][1][:3, 3], [1.2, 0, 0], atol=1e-12)   # buki_1 + 0.5
        np.testing.assert_allclose(rest[23][1][:3, 3], [1.4, 0, 0], atol=1e-12)
        self.assertEqual(S._weapon_rest(bones, None, {22: 'buki_2'})[22][1][0, 3], 1.1)   # no WEAP model: te_l

    def test_helper_rules_name_a_weapons_driver_by_its_record(self):
        # regression: the ribs of Setsuka's parasol stayed at rest, their rules left out.  A weapon's record names its driver by the
        # fighter slot 21 .. 29 (slot - 21 = the record of the weapon's own table); a fighter's names its bone directly
        def bone(i, name, parent, **kw):
            return dict(i=i, name=name, parent=parent, valid=True, kind=kw.pop('kind', 1), ref_a=0xff, wt=[1.0, 0, 0, 0],
                        q=[0.0] * 4, t=[0.0] * 4, ext=(0.0, 0.0, 0.0), **kw)
        bones = [bone(0, 'buki_1', 0xff), bone(1, 'buki_2', 0), bone(2, 'buki_3', 1),
                 bone(3, 'JOINT0__ROT_buki_3__Z100', 1, kind=4, driver=23, ref_b=2)]
        bones[3]['t'] = [0.0, 0.5, 0.0, 1.0]
        h = S.helper_rules(types.SimpleNamespace(bones=bones), weapon=True)
        self.assertEqual(h['rules'], [dict(bone='JOINT0__ROT_buki_3__Z100', parent='buki_2', kind=4, driver='buki_3', ref_a=None,
                                           ref_b=2, wt=[1.0, 0.0, 0.0, 0.0], q=[0.0, 0.0, 0.0], t=[0.0, 0.5, 0.0])])
        self.assertEqual({k: v['parent'] for k, v in h['rest'].items()}, {'JOINT0__ROT_buki_3__Z100': 'buki_2', 'buki_3': 'buki_2'})
        fighter = types.SimpleNamespace(bones=bones)
        self.assertIsNone(S.helper_rules(fighter)['rules'][0]['driver'])                  # 23 is the bone 23, not in this table
        bones[3]['driver'] = 2
        self.assertEqual(S.helper_rules(fighter)['rules'][0]['driver'], 'buki_3')


class StageMaterialTests(unittest.TestCase):
    def test_gs_blend_to_material(self):
        img = np.zeros((2, 2, 4), np.uint8)
        img[..., 3] = [[0, 64], [128, 255]]
        g = G.Gltf()
        for mode, ref in (('opaque', None), ('opaque', 3 / 128), ('blend', None), ('add', None), ('mul', None), ('over', None)):
            S.stage_material(g, 15, dict(blend=(mode, ref), rgba=img))
        m = g.j['materials']
        self.assertEqual([x['name'] for x in m], ['stage_tex_15'] * 3 + ['stage_tex_15__add', 'stage_tex_15__mul', 'stage_tex_15__over'])
        self.assertEqual([x['alphaMode'] for x in m], ['OPAQUE', 'MASK', 'BLEND', 'BLEND', 'BLEND', 'BLEND'])
        self.assertAlmostEqual(m[1]['alphaCutoff'], 3 / 128)

    def test_blend_alpha_tests_reach_the_runtime(self):
        # stage-geometry.md 4.1: a blended descriptor with the alpha test 0x5002d (As > 2) names its materials, the UV-animated
        # blocks' too, with the threshold in extras.sc3_stage_tex.tests; an opaque one has its alphaCutoff (MASK), 0x53001
        # (ATST NEVER, RGB_ONLY: every pixel's colour is drawn) is no test.  Regression: a blend's test was lost, glTF holds a
        # cutoff for MASK alone
        img = np.full((2, 2, 4), 200, np.uint8)
        states = [(0x44, 0x5002d), (0x44, 0x50000), (0xa, 0x5002d), (0x48, 0x5002d), (0x48, 0x53001), (0x44, None)]
        descs = [dict(blend=A.blend_state(a, t), alpha=a, test=t, rgba=img, anim=0, w=2, h=2) for a, t in states]
        g = G.Gltf()
        mats = {k: S.stage_material(g, k, d) for k, d in enumerate(descs)}
        uv = {(3, 0x100): (S.stage_material(g, 3, descs[3], None, '_uv0'),
                           dict(mode=0, cols=0, values=[0.0] * 4, node='node_0000', sphere=None, table=False), (1.0, 1.0))}
        ex = S.stage_tex_extras(g, {}, descs, mats, uv)
        tests = ex['tests']
        self.assertEqual(tests, [dict(materials=['stage_tex_00'], above=2),
                                 dict(materials=['stage_tex_03__add', 'stage_tex_03_uv0__add'], above=2)])
        # the blended ones whose test writes no z (0x53001): the runtime takes the depth write of section 0 from them
        self.assertEqual(ex['no_z'], ['stage_tex_04__add'])
        self.assertAlmostEqual(g.j['materials'][mats[2]]['alphaCutoff'], 3 / 128)

    def test_stage_texel_alphas_above_1(self):
        # regression (stage-geometry.md 4.1 "As above 1"): the stages' textures were scaled 0x80 -> 255 and clipped there, so the
        # title's highlights (At 224) and the brightening Cd x As layers (0298's 24, At 203) drew at an As of 1
        raw = np.array([[0x40, 0x80, 0xe0]], np.uint8)
        img = np.full((1, 3, 4), 90, np.uint8)
        img[..., 3] = [[128, 255, 255]]
        d = dict(pos=0x20, rgba=img, raw_alpha=raw, alpha=0x48, test=None, blend=('add', None))
        self.assertTrue(S.wide_alpha(d))
        np.testing.assert_array_equal(S.stage_rgba(d)[..., 3], raw)
        np.testing.assert_array_equal(S.stage_rgba(d)[..., :3], img[..., :3])
        mul = dict(d, alpha=0x89, blend=('mul', None))                         # Cd x As holds its alpha in the RGB
        self.assertEqual(A.blend_state(0x89, None)[0], 'mul')
        np.testing.assert_array_equal(S.stage_rgba(mul)[..., 0], raw)
        for same in (dict(d, raw_alpha=np.minimum(raw, 0x80)), dict(d, alpha=0x58), dict(d, alpha=0x0a, blend=('opaque', None))):
            self.assertFalse(S.wide_alpha(same), 'full alphas at most, C = Ad, opaque')
            np.testing.assert_array_equal(S.stage_rgba(same)[..., 3], img[..., 3])
        dim = dict(d, raw_alpha=np.minimum(raw, 0x80), raw_frames=[np.minimum(raw, 0x80), raw])
        self.assertTrue(S.wide_alpha(dim), "a flip-book is one material: any frame's alphas count")
        with self.assertRaises(ValueError):                                     # a frame or level without its GS alphas
            S.stage_rgba(d, img)

    def test_env_vectors(self):
        # n + p x k in the node's frame; then x Rn: the rows of the node matrix normalised (scale 2 drops out, the mirror stays)
        mesh = dict(nrm=[[0.0, 1.0, 0.0]], pos=[[2.0, 0.0, 0.0]])
        M = np.diag([2.0, 2.0, -2.0, 1.0])
        v = S.env_vectors(mesh, (0.5, 0.5, 0.5))
        np.testing.assert_allclose(v, [[1.0, 1.0, 0.0]], atol=1e-12)
        d, ln = S.unit_vectors(v @ A.normal_rows(M))
        np.testing.assert_allclose(d * ln[:, None], [[1.0, 1.0, 0.0]], atol=1e-12)
        d, ln = S.unit_vectors(S.env_vectors(dict(nrm=[[0.0, 0.0, 1.0]], pos=[[0.0, 0.0, 0.0]]), (0.0, 0.0, 0.0)) @ A.normal_rows(M))
        np.testing.assert_allclose(d, [[0.0, 0.0, -1.0]], atol=1e-12)
        self.assertAlmostEqual(float(ln[0]), 1.0)

    def test_rest_channels(self):
        # the baked vertex p x M and the runtime's instance matrix rest^-1 x W: the channels' rows x it give W's, whatever M shears
        M = np.array([[1.0, 0.5, 0.0, 0.0], [0.0, 2.0, 0.0, 0.0], [0.0, 0.3, 1.0, 0.0], [5.0, 6.0, 7.0, 1.0]])
        W = np.array([[0.0, 0.0, 3.0, 0.0], [1.0, 1.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [1.0, 2.0, 3.0, 1.0]])
        c = S.rest_channels(M, 2)
        self.assertEqual(c.shape, (2, 12))
        rest = c[1].reshape(3, 4)
        X = np.linalg.inv(M) @ W
        np.testing.assert_allclose(A.normal_rows(rest[:, :3] @ X[:3, :3]), A.normal_rows(W), atol=1e-12)
        np.testing.assert_allclose(np.append(rest[:, 3], 1.0) @ X, W[3], atol=1e-12)

    def test_light_states(self):
        # one index per distinct op 0xb state, 1-based in the order of the draws; the env passes and unknown blocks have none
        lit = dict(program=1, mode=4, ambient=[0.0, 0.0, 0.0, 1.0], diffuse=[1.0, 1.0, 1.0, 1.0])
        sea = dict(program=0, mode=6, ambient=[1.0, 1.0, 1.0, 1.0], diffuse=None)
        draws = [dict(off=0x10, light=lit), dict(off=0x20, light=sea), dict(off=0x30, light=dict(lit)), dict(off=0x40, light=None)]
        index, states = S.light_states(draws)
        self.assertEqual(index, {0x10: 1, 0x20: 2, 0x30: 1})
        self.assertEqual(states, [lit, sea])

    def test_mul_texture_carries_alpha_in_rgb(self):
        # Cd * As: the GS ignores the texture colour; Godot's MUL blend multiplies by src.rgb
        import io
        from PIL import Image
        img = np.zeros((1, 2, 4), np.uint8)
        img[0, :, :3] = 200
        img[0, :, 3] = [10, 255]
        g = G.Gltf()
        S.stage_material(g, 0, dict(blend=('mul', None), rgba=img))
        g.scene([g.node('n')])
        j, b = G.read_glb(g.glb())
        v = j['bufferViews'][j['images'][0]['bufferView']]
        png = Image.open(io.BytesIO(b[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]))
        np.testing.assert_array_equal(np.asarray(png.convert('RGBA'))[0], [[10, 10, 10, 255], [255, 255, 255, 255]])


def stage_draw(name, z, d, half=1.0, at=(0.0, 0.0), **kw):
    """A draw of `stage_under` / `stage_late`'s order: a 2 x `half` m square facing z at (`at`, z) of the descriptor `d`."""
    x, y = at
    pos = np.array([(x - half, y - half, z), (x + half, y - half, z), (x + half, y + half, z), (x - half, y + half, z)], float)
    return dict(dict(node=name, material='m_' + name, d=d, env=False, section=0, av=1.0, tri=pos[[[0, 1, 2], [0, 2, 3]]],
                     sight=S.sight(pos), takes=0.0), **kw)


def descriptor(alpha=0xa, test=0x50000, raw=0x80, rgb=255):
    ra = np.full((4, 4), raw, np.uint8) if np.isscalar(raw) else np.asarray(raw, np.uint8)
    rgba = np.dstack([np.full(ra.shape + (3,), rgb, np.uint8), np.minimum(ra.astype(int) * 2, 255).astype(np.uint8)])
    return dict(alpha=alpha, test=test, blend=A.blend_state(alpha, test), raw_alpha=ra, rgba=rgba)


class StageUnderTests(unittest.TestCase):
    """The stage layers that read the frame under them (stage-geometry.md 4.1 "Layers that read the frame"): the C = Ad ones
    (0291's floor, 0310's lava) and the strong Cd - Cs As ones (0792's node 230)."""
    ONE_EYE = np.array([[0.0, 0.0, -10.0]])

    def setUp(self):
        self.eyes, S.UNDER_EYES = S.UNDER_EYES, self.ONE_EYE

    def tearDown(self):
        S.UNDER_EYES = self.eyes

    def test_frame_fill(self):
        table = bytearray(S.STAGE_FILL + 12)
        struct.pack_into('<3f', table, S.STAGE_FILL, 2.0, 1.0, 0.5)                 # a third of the turn: green
        self.assertEqual(S.stage_fill([b'', b'', bytes(table)]), (0.0, 0.5, 0.0))
        self.assertEqual(S.stage_fill([b'', b'', bytes(table)[:-4]]), (0.0, 0.0, 0.0))
        self.assertEqual(S.stage_fill([b'']), (0.0, 0.0, 0.0))

    def test_written_alpha(self):
        self.assertEqual(S.writes_alpha(None), 0x80)
        self.assertEqual(S.writes_alpha(descriptor(raw=[[0x80, 0x20]])), 0x20)
        self.assertIsNone(S.writes_alpha(descriptor(test=0x53001)))                 # RGB_ONLY
        self.assertEqual([S.reads_alpha(descriptor(a)) for a in (0x44, 0x54, 0x58, 0xa)], [False, True, True, False])
        self.assertFalse(S.reads_alpha(None))

    def test_what_stands_behind_a_draw(self):
        near, far = S.sight(stage_draw('a', 0.0, None)['tri'].reshape(-1, 3)), S.sight(stage_draw('b', 5.0, None)['tri'].reshape(-1, 3))
        aside = S.sight(stage_draw('c', 5.0, None, at=(20.0, 0.0))['tri'].reshape(-1, 3))
        self.assertEqual([bool(S.behind(x, y)[0]) for x, y in ((near, far), (far, near), (near, aside))], [True, False, False])
        x = stage_draw('x', 0.0, None)
        self.assertAlmostEqual(S.wall_behind(x, [stage_draw('w', 5.0, None, 50.0), stage_draw('v', 9.0, None, 50.0)])[0],
                               15.0 * np.sqrt(1 + 0.05 ** 2 * (2 / 9)) + S.UNDER_REACH, delta=0.05)
        self.assertEqual(S.wall_behind(x, [stage_draw('w', 5.0, None, 0.1)])[0], np.inf)    # a ray misses it
        self.assertEqual(S.wall_behind(x, [])[0], np.inf)

    def test_alpha_layers(self):
        low, full, add = descriptor(raw=0x20), descriptor(), descriptor(0x58, 0x53001)
        order = [stage_draw('wall', 9.0, full, 20.0), stage_draw('base', 5.0, low), stage_draw('top', 4.0, full),
                 stage_draw('late', 3.0, descriptor(0x44, 0x53001), section=1), stage_draw('lava', 0.0, add, section=1)]
        # from the first draw below the full alpha on, the opaque full ones out (the scene hides the draw there), those that
        # write no alpha out
        self.assertEqual(S.stage_under(order), [dict(node='lava', material='m_lava', reads='alpha', under=[['base', 'm_base']])])
        self.assertEqual(S.stage_under([order[0], order[2], order[4]]), [], 'every draw under it writes the full alpha')
        mirror = descriptor(0x54)
        got = S.stage_under([order[1], stage_draw('floor', 0.0, mirror)])
        self.assertEqual(got, [dict(node='floor', material='m_floor', reads='alpha', solid=True, under=[['base', 'm_base']])])
        with self.assertRaises(ValueError):
            S.stage_under([order[1], stage_draw('floor', 0.0, mirror)], (0.1, 0.0, 0.0))     # over a colour: not Cs x Ad
        with self.assertRaises(ValueError):
            S.stage_under([order[1], stage_draw('floor', 0.0, mirror, section=1)])
        with self.assertRaises(ValueError):
            S.stage_under([stage_draw('shine', 5.0, low, env=True), order[4]])
        # the layers over opaque draws alone share one list (one picture for all of 0310's lava sheets)
        got = S.stage_under([order[1], stage_draw('deep', 6.0, low), order[4], stage_draw('lava2', 5.5, add, section=1)])
        self.assertEqual([e['under'] for e in got], [[['base', 'm_base'], ['deep', 'm_deep']]] * 2)

    def test_subtracting_layers(self):
        sub, glow, wall = descriptor(0x42, 0x53001), descriptor(0x48, 0x53001), descriptor()
        self.assertAlmostEqual(S.sub_strength(descriptor(0x42, raw=0x40, rgb=128), np.array([[1.0, 0.5, 0.0, 1.0]])), 128 / 255 * 128 / 255)
        order = [stage_draw('hidden', 9.0, glow), stage_draw('wall', 7.0, wall, 30.0), stage_draw('cover', 6.0, wall),
                 stage_draw('glow', 5.0, glow), stage_draw('smoke', 0.0, sub, takes=1.0)]
        # no farther than the opaque scene behind it; the opaque draw that can stand before the glow goes with it
        self.assertEqual(S.stage_under(order), [dict(node='smoke', material='m_smoke', reads='colour',
                                                     under=[['wall', 'm_wall'], ['cover', 'm_cover'], ['glow', 'm_glow']][-1:])])
        self.assertEqual(S.stage_under(order[1:3] + order[4:]), [dict(node='smoke', material='m_smoke', reads='colour', under=[])])
        self.assertEqual(S.stage_under(order[:4] + [stage_draw('smoke', 0.0, sub, takes=S.UNDER_LEAST / 2)]), [], 'too weak to clamp')
        near = stage_draw('post', 2.0, wall, 0.2)
        self.assertEqual(S.stage_under([near] + order)[0]['under'], [['post', 'm_post'], ['glow', 'm_glow']])

    def test_opaque_draws_behind_a_blend_that_writes_z(self):
        # regression: Godot draws every opaque surface before the blends, so 0344's forest showed through the half-transparent
        # edges of the trees drawn before it, which the game's z of section 0 hides
        edge = descriptor(0x44, 0x5002d, [[0x80, 0x20]])
        self.assertTrue(S.shows_through(stage_draw('a', 0.0, edge)))
        for x in (stage_draw('a', 0.0, descriptor(0x44, 0x5002d)), stage_draw('a', 0.0, edge, section=1), stage_draw('a', 0.0, None),
                  stage_draw('a', 0.0, edge, env=True), stage_draw('a', 0.0, descriptor(0x44, 0x53001, [[0x80, 0x20]])),
                  stage_draw('a', 0.0, descriptor(0x48, 0x5002d, [[0x80, 0x20]]))):
            self.assertFalse(S.shows_through(x))
        self.assertTrue(S.shows_through(stage_draw('a', 0.0, descriptor(0x44, 0x5002d), av=0.5)), 'a low vertex alpha')
        wood, tree = stage_draw('wood', 5.0, descriptor(), 5.0), stage_draw('tree', 0.0, edge)
        self.assertEqual(S.stage_late([tree, wood]), {'wood': ['m_wood']})
        self.assertEqual(S.stage_late([wood, tree]), {}, 'drawn before the tree: the tree blends with it')
        self.assertEqual(S.stage_late([tree, stage_draw('near', 2.0, descriptor(), 5.0), wood]), {'near': ['m_near']}, 'the nearest one')
        shine = dict(stage_draw('wood', 5.0, descriptor(), 5.0), material='m_shine')
        self.assertEqual(S.stage_late([tree, wood, shine]), {'wood': ['m_wood', 'm_shine']}, 'with the draws over it')
        self.assertEqual(S.stage_late([wood]), {})

    def test_spread(self):
        self.assertEqual(S.spread(3, 24).tolist(), [0, 1, 2])
        self.assertEqual(S.spread(100, 3).tolist(), [0, 49, 99])


class GlowMaskTests(unittest.TestCase):
    """extras.sc3_glow_mask: a glow copies only pixels whose last draw wrote As >= AREF, so the descriptors that write the
    frame's alpha go out with their materials, their alpha test and that alpha: above the full alpha the ones reaching AREF
    (regression: 0428's glow copied nothing) and the blended ones below it, whose write replaces a written alpha under them
    (regression: the title's later layers left the shards' marks); at or below it every one."""

    def test_alpha_writers(self):
        from PIL import Image
        hi = np.array([[0x80, 0xfa], [0xff, 0]], np.uint8)
        low = np.full((2, 2), 0x40, np.uint8)
        d = lambda ra, mode, test, **kw: dict(raw_alpha=ra, blend=(mode, None), test=test, **kw)
        descs = [d(np.full((2, 2), 0xf9, np.uint8), 'opaque', 0x50000),            # opaque below AREF: in front of what it covers
                 d(hi, 'add', 0x50000, raw_levels=[np.array([[0xfb]], np.uint8)]),
                 d(None, 'blend', 0x50000), d(hi, 'blend', 0x50000),                 # no texture; no material
                 d(low, 'blend', 0x50000), d(low, 'blend', 0x53001),               # writes As < AREF; RGB_ONLY writes nothing
                 d(low, 'blend', 0x5002d), d(hi, 'opaque', 0x50000)]                # where As > 2; opaque reaching AREF
        names = {0: ['stage_tex_00'], 1: ['stage_tex_01__add', 'stage_tex_01_uv3__add'], 2: ['stage_tex_02'], 4: ['stage_tex_04'],
                 5: ['stage_tex_05'], 6: ['stage_tex_06'], 7: ['stage_tex_07']}
        m = S.glow_masks(dict(filters=[dict(type=2, cfg=[38, 68, 11, 29]), dict(type=1, cfg=[128, 250, 72, 2])]), descs, names)
        assert m is not None
        self.assertEqual(m['aref'], 250)
        self.assertEqual([(t['materials'], t['above'], t['max']) for t in m['textures']],
                         [(names[1], -1, 0xff), (names[4], -1, 0x40), (names[6], 2, 0x40), (names[7], -1, 0xff)])
        grey = lambda b: np.asarray(Image.open(io.BytesIO(base64.b64decode(b))).convert('RGBA'))
        np.testing.assert_array_equal(grey(m['textures'][0]['alpha'])[..., 0], hi)
        np.testing.assert_array_equal(grey(m['textures'][0]['alpha'])[..., 3], 255)
        self.assertEqual([grey(b)[..., 0].tolist() for b in m['textures'][0]['levels']], [[[0xfb]]])
        self.assertIsNone(S.glow_masks(dict(filters=[dict(type=1, cfg=[128, 250, 72, 2])]), descs[4:7], {0: ['a'], 1: ['b'], 2: ['c']}),
                          'no writer reaches AREF: nothing passes')

    def test_low_aref_marks_every_writer(self):
        """An AREF at or below the full alpha (0764's 40) fails the pixels whose last write is below it: every alpha-writing
        descriptor goes out, the opaque ones too (0764's floor base, descriptor 0, alphas 0 .. 64), RGB_ONLY ones not
        (regression: 0764 glowed over the whole frame, the game not on the fighters' low alphas)."""
        low, full = np.full((1, 1), 0x20, np.uint8), np.full((1, 1), 0x80, np.uint8)
        descs = [dict(raw_alpha=low, blend=('opaque', None), test=0x50000), dict(raw_alpha=full, blend=('add', None), test=0x50000),
                 dict(raw_alpha=low, blend=('blend', None), test=0x53001)]
        names = {0: ['a'], 1: ['b'], 2: ['c']}
        for cfg in ([30, 40, 72, 2], [60, 0x80, 72, 2]):
            m = S.glow_masks(dict(filters=[dict(type=1, cfg=cfg)]), descs, names)
            assert m is not None
            self.assertEqual((m['aref'], [(t['materials'], t['max']) for t in m['textures']]), (cfg[1], [(['a'], 0x20), (['b'], 0x80)]))
        self.assertIsNone(S.glow_masks(dict(filters=[dict(type=1, cfg=[30, 40, 72, 2])]), descs[2:], {0: ['c']}), 'no writer')

    def test_no_mask_without_aref(self):
        descs = [dict(raw_alpha=np.full((1, 1), 0xff, np.uint8), blend=('blend', None), test=0x50000)]
        self.assertIsNone(S.glow_masks(dict(filters=[dict(type=1, cfg=[60, 0, 72, 2])]), descs, {0: ['m']}))
        self.assertIsNone(S.glow_masks(dict(filters=[dict(type=2, cfg=[38, 250, 11, 29])]), descs, {0: ['m']}))
        self.assertIsNone(S.glow_masks(dict(filters=None), descs, {0: ['m']}))
        self.assertEqual(S.glow_aref(dict(filters=[dict(type=1, cfg=[136, 222, 72, 2])])), 222)
        self.assertEqual(S.glow_aref(dict(filters=[dict(type=1, cfg=[30, 40, 72, 2])])), 40)
        self.assertIsNone(S.glow_aref(dict(filters=[dict(type=1, cfg=[60, 0, 72, 2])])))


class EnvGlowTests(unittest.TestCase):
    """The env passes write As = At x Av >> 7 of their sphere map (Talim's chest pass in 0606's scene buffer, the title's shards
    of 0778), so an env texture above the full alpha goes out with the pass as its glow mask (regression: neither the fighters'
    passes nor the title's shards glowed in the port)."""

    @staticmethod
    def grey(b):
        from PIL import Image
        return np.asarray(Image.open(io.BytesIO(base64.b64decode(b))).convert('RGBA'))[..., 0]

    def test_env_glow(self):
        hi = np.array([[93, 250], [0x80, 0]], np.uint8)
        self.assertIsNone(S.env_glow(None))
        self.assertIsNone(S.env_glow(dict(raw_alpha=None)))
        self.assertIsNone(S.env_glow(dict(raw_alpha=np.full((2, 2), 0x80, np.uint8))))
        g = S.env_glow(dict(raw_alpha=hi, raw_levels=[np.array([[0xc0]], np.uint8)]))
        assert g is not None
        self.assertEqual(g['max'], 250)
        np.testing.assert_array_equal(self.grey(g['alpha']), hi)
        self.assertEqual([self.grey(b).tolist() for b in g['levels']], [[[0xc0]]])

    def test_fighter_env_pass_carries_its_mask(self):
        img = np.zeros((2, 2, 4), np.uint8)
        tex = [dict(pos=0x10, rgba=img, raw_alpha=np.full((2, 2), 0x80, np.uint8), alpha=0xa, test=None),
               dict(pos=0x20, rgba=img, raw_alpha=np.full((2, 2), 250, np.uint8), alpha=0x58, test=None),
               dict(pos=0x30, rgba=img, raw_alpha=np.full((2, 2), 0x80, np.uint8), alpha=0x58, test=None)]
        g = G.Gltf()
        mats = S._materials(g, tex, 'body')
        keys = {0: 0x10, 1: ('env', 0x20, 0x10, (1.0, 1.0), False, 0), 2: ('env', 0x30, 0x10, (1.0, 1.0), True, 1)}
        out = []
        S.env_materials(g, mats, keys, 'fighter', out, tex)
        self.assertEqual([e['material'] for e in out], ['fighter_env_20_10', 'fighter_env_30_10_c_s1'])
        self.assertNotIn('fog', out[0])                     # regression: the port fogged the fighters' passes
        self.assertEqual(out[0]['glow']['max'], 250)
        self.assertNotIn('glow', out[1])                    # 0x80: never above a mask stage's AREF

    def test_stage_env_pass_reaching_aref(self):
        g = G.Gltf()
        i0, i1 = g.material('stage_tex_25_env0__add', None), g.material('stage_tex_26_env1__add', None)
        descs = [dict(anim=None, raw_alpha=np.full((2, 2), 224, np.uint8)), dict(anim=None, raw_alpha=np.full((2, 2), 200, np.uint8))]
        env = {('env', 0): (i0, dict(scale=[1.0, 1.0])), ('env', 1): (i1, dict(scale=[1.0, 1.0]))}
        title = dict(filters=[dict(type=1, cfg=[136, 222, 72, 2])])
        x = S.stage_tex_extras(g, title, descs, {}, {}, env)['env']
        self.assertEqual([e['material'] for e in x], ['stage_tex_25_env0__add', 'stage_tex_26_env1__add'])
        self.assertEqual(x[0]['glow']['max'], 224)          # 0778's shards: 224 against AREF 222
        self.assertNotIn('glow', x[1])                      # 200 < 222
        flat = S.stage_tex_extras(g, dict(filters=[dict(type=1, cfg=[30, 40, 72, 2])]), descs, {}, {}, env)['env']
        self.assertFalse(any('glow' in e for e in flat))    # an AREF up to 0x80: the runtime reads the pass's own texture


class EnvBlendTests(unittest.TestCase):
    """model.md 2.2 "The env pass's blend": an env pass blends by its own descriptor's ALPHA_1.  Regression: every fighter env
    pass was exported as Cs x Ad + Cd (`add`, `dest_alpha`) with the descriptor's material texture, so Night Terror's 0x89
    passes (Cd x As: a black sphere map whose alpha 0x6d .. 0xfd scales the frame by 0.85 .. 1.98) added the `__mul` texture's
    RGB (its alpha, clipped at 0x80: near white) at Ad 1 and drew his armour white."""

    @staticmethod
    def texture(pos, alpha, raw):
        rgba = np.zeros((2, 2, 4), np.uint8)
        rgba[..., :3] = [10, 20, 30]
        rgba[..., 3] = np.minimum(np.asarray(raw, int) * 255 // 0x80, 255)
        return dict(pos=pos, rgba=rgba, raw_alpha=np.asarray(raw, np.uint8), alpha=alpha, test=0x50000)

    def test_env_blend_modes(self):
        def blend(alpha):
            return S.env_blend(dict(pos=0, alpha=alpha, test=0x50000))
        self.assertEqual(blend(0x58), dict(add=True, dest_alpha=True, mul=False, plus_cs=False, own_alpha=False))
        self.assertEqual(blend(0x48), dict(add=True, dest_alpha=False, mul=False, plus_cs=False, own_alpha=True))
        self.assertEqual(blend(0x0a), dict(add=False, dest_alpha=False, mul=False, plus_cs=False, own_alpha=False))
        self.assertEqual(blend(0x89), dict(add=False, dest_alpha=False, mul=True, plus_cs=False, own_alpha=True))
        self.assertEqual(blend(0x09), dict(add=False, dest_alpha=False, mul=True, plus_cs=True, own_alpha=True))
        with self.assertRaises(ValueError):          # (Cs - Cd) x As + Cd: no env pass of the DVD blends so
            blend(0x44)

    def test_mul_pass_takes_the_gs_alpha_byte(self):
        from PIL import Image
        hi = [[0x6d, 0x80], [0xc0, 0xfd]]
        tex = [self.texture(0x10, 0x44, [[0x80] * 2] * 2), self.texture(0x20, 0x89, hi), self.texture(0x30, 0x58, hi),
               self.texture(0x40, 0x09, hi)]
        g = G.Gltf()
        mats = S._materials(g, tex, 'body')
        keys = {0: 0x10, 1: ('env', 0x20, 0x10, (1.0, 1.0), False, 0, True),
                2: ('env', 0x30, 0x10, (1.0, 1.0), False, 0, True), 3: ('env', 0x40, 0x10, (1.0, 1.0), False, 0, True)}
        out = []
        S.env_materials(g, mats, keys, 'fighter', out, tex)
        mul, add, mul_cs = out
        self.assertEqual((mul['add'], mul['mul'], mul['plus_cs'], mul['dest_alpha'], mul['base']), (False, True, False, False, None))
        self.assertEqual(mul['alpha_scale'], 255 / 128)
        self.assertEqual((mul_cs['mul'], mul_cs['plus_cs']), (True, True))
        self.assertEqual((add['add'], add['dest_alpha'], add['base']), (True, True, 'body_tex_10'))
        self.assertNotIn('mul', add)
        self.assertNotIn('alpha_scale', add)
        j, b = G.read_glb(g.glb())

        def png(material):
            m = next(x for x in j['materials'] if x['name'] == material)
            img = j['images'][j['textures'][m['pbrMetallicRoughness']['baseColorTexture']['index']]['source']]
            v = j['bufferViews'][img['bufferView']]
            return img['name'], np.asarray(Image.open(io.BytesIO(b[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]))
                                           .convert('RGBA'))
        name, px = png(mul['material'])
        self.assertEqual(name, 'body_tex_20_env')           # the descriptor's RGB with the GS's alpha byte, not the `__mul` one
        np.testing.assert_array_equal(px[..., 3], hi)
        np.testing.assert_array_equal(px[0, 0, :3], [10, 20, 30])
        self.assertEqual(png(add['material'])[0], 'body_tex_30')


class FighterMaterialTests(unittest.TestCase):
    """Regression: the fighters' and weapons' materials took every texture OPAQUE, so the alpha-blended eyebrows, lashes and hair
    edges (texels 0 outside the shape) were solid wedges of RGB around the eyes; the descriptor's ALPHA_1 / TEST_1 decide now."""

    def textures(self):
        img = np.zeros((2, 2, 4), np.uint8)
        img[..., 3] = [[0, 64], [128, 255]]
        # (descriptor pos, ALPHA_1, TEST_1): Cs; Cs with the alpha test; (Cs-Cd)*As+Cd; Cs*Ad+Cd (the env pass); Cs*As+Cd; Cd*As
        states = [(0x10, 0xa, 0x50000), (0x20, 0xa, 0x5002d), (0x30, 0x44, 0x5002d), (0x40, 0x58, 0x50000), (0x50, 0x48, 0x50000),
                  (0x60, 0x89, 0x50000), (0x70, None, None)]
        return [dict(pos=p, rgba=img, alpha=a, test=t) for p, a, t in states] + [dict(pos=0x80, rgba=None, alpha=0x44, test=None)]

    def test_descriptor_state_to_material(self):
        g = G.Gltf()
        mats = S._materials(g, self.textures(), 'body')
        m = g.j['materials']
        self.assertEqual(sorted(mats), [0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70])          # an undecoded texture has no material
        self.assertEqual([m[mats[k]]['name'] for k in sorted(mats)],
                         ['body_tex_10', 'body_tex_20', 'body_tex_30', 'body_tex_40__add', 'body_tex_50__add', 'body_tex_60__mul',
                          'body_tex_70'])
        self.assertEqual([m[mats[k]]['alphaMode'] for k in sorted(mats)],
                         ['OPAQUE', 'MASK', 'BLEND', 'BLEND', 'BLEND', 'BLEND', 'OPAQUE'])
        self.assertAlmostEqual(m[mats[0x20]]['alphaCutoff'], 3 / 128)

    def test_untextured_state_gets_a_bare_material(self):
        # regression: a draw whose texture pointer holds only ALPHA_1 / TEST_1 (model.md 2.2 "Untextured draws") had no material,
        # and Godot drew its default one, a pale opaque sheet over Siegfried's shins
        g = G.Gltf()
        mats = S._materials(g, self.textures(), 'body', [dict(pos=0x2890, alpha=0x44, test=0x50000), dict(pos=0x28a0, alpha=0xa,
                                                                                                    test=0x50000)])
        m = g.j['materials']
        self.assertEqual([m[mats[k]]['name'] for k in (0x2890, 0x28a0)], ['body_state_2890', 'body_state_28a0'])
        self.assertEqual([m[mats[k]]['alphaMode'] for k in (0x2890, 0x28a0)], ['BLEND', 'OPAQUE'])
        self.assertTrue(all('baseColorTexture' not in m[mats[k]]['pbrMetallicRoughness'] for k in (0x2890, 0x28a0)))

    def test_mip_mapped_descriptor_is_parsed(self):
        # regression: a5/0086 / 0266 +0x2b10 add MIPTBP1_1 (NLOOP 6) and a2_gstx.parse skipped them, so their draw had no material
        import a2_gstx
        head = struct.pack('<IIBBBBHH', 6 | 0x8000, 0x10000000, 0xe, 0, 1, 0, 8, 8)
        regs = [(0x124, 0x14), (0xb05a, 0x34), (0xa, 0x42), (0x50000, 0x47), (0x5678, 0x06), (0, 0x08)]
        d = bytearray(0x200)
        struct.pack_into('<4I', d, 8, 0x40, 0x30, 0x30, 0x30)
        pos = 0x100
        d[pos:pos + 16] = head
        for k, (v, r) in enumerate(regs):
            struct.pack_into('<QQ', d, pos + 16 + 16 * k, v, r)
        struct.pack_into('<I', d, 0x30, pos | 6)
        struct.pack_into('<II', d, 0, 0x00040403, 1 << 8)
        self.assertEqual([(x['pos'], x['nloop'], x['tex0'], x['alpha']) for x in a2_gstx.parse(bytes(d))['descs']],
                         [(pos, 6, 0x5678, 0xa)])

    def test_mip_levels_reach_the_light_ops(self):
        # regression: a5/0086 / 0266 +0x2b10 (TEX1 0xfe700000124: MXL 1, MMIN 4, K -1.5625) sampled their base level at every
        # depth; their level 1 now rides in the material's sc3_light op as `mip` (model.md 2.2 "Texture filter")
        from PIL import Image
        base = np.full((4, 4, 4), 200, np.uint8)
        lv = np.zeros((2, 2, 4), np.uint8)
        lv[..., 1] = 255
        lv[..., 3] = [[0, 64], [128, 255]]
        g, mips = G.Gltf(), {}
        mats = S._materials(g, [dict(pos=0x2b10, rgba=base, alpha=0x89, test=0x50000, tex1=0xfe700000124, levels=[lv]),
                                dict(pos=0x2b20, rgba=base, alpha=0xa, test=0x50000, tex1=0x61)], 'body', mips=mips)
        self.assertEqual(sorted(mats), [0x2b10, 0x2b20])
        self.assertEqual(sorted(mips), [0x2b10])
        e = mips[0x2b10]
        self.assertEqual((e['k'], e['lcm'], e['mmin'], e['l'], len(e['levels'])), (-1.5625, 0, 4, 0, 1))
        png = np.asarray(Image.open(io.BytesIO(base64.b64decode(e['levels'][0]))).convert('RGBA'))
        np.testing.assert_array_equal(png, S.gs_rgba(lv, 'mul'))       # the level as the material samples it (Cd x As)
        entry = dict(uv_anim=None)        # a parse_drawlist entry without an op 8
        model = types.SimpleNamespace(blob=b'', draws=[dict(entry=entry, section=0), dict(entry=entry, section=0),
                                                       dict(entry=entry, section=1)])
        light_op, tables = a5.light_op, a5.shading_tables
        try:
            a5.light_op = lambda blob, entry, t: dict(program=1)
            a5.shading_tables = lambda blob: None
            _keys, ops = S.light_keys(g, model, {0: 0x2b10, 1: 0x2b20, 2: 0x2b10}, mats, mips)
        finally:
            a5.light_op, a5.shading_tables = light_op, tables
        self.assertEqual(ops['body_tex_2b10__mul'], dict(program=1, section=0, mip=e))
        self.assertEqual(ops['body_tex_2b20'], dict(program=1, section=0))
        # regression: the descriptor's other materials (here its section-1 copy) repeated the levels; they name the owner
        self.assertEqual(ops['body_tex_2b10__mul_l1'], dict(program=1, section=1, mip='body_tex_2b10__mul'))

    def test_alpha_tests_reach_the_light_ops(self):
        # TEST_1 0x5002d (ATST GREATER, AREF 2, AFAIL KEEP) draws a pixel where As > 2: the op's `above`, whatever the blend and
        # the draw section, an untextured draw's too; a draw without a test has none.  Regression: the runtime took the test from
        # the glTF material alone, whose alphaCutoff (then 2 / 128, drawn from it on) let the texels at 2 through and which a
        # BLEND material does not hold (Rock's draw 25, a section-0 blend, wrote the z of its transparent texels)
        img = np.full((2, 2, 4), 200, np.uint8)
        tex = [dict(pos=0x10, rgba=img, alpha=0xa, test=0x50000), dict(pos=0x20, rgba=img, alpha=0xa, test=0x5002d),
               dict(pos=0x30, rgba=img, alpha=0x44, test=0x5002d), dict(pos=0x40, rgba=img, alpha=0x44, test=0x50000),
               dict(pos=0x50, rgba=img, alpha=0x44, test=None), dict(pos=0x60, rgba=None, alpha=0x44, test=0x5002d)]
        states = [dict(pos=0x70, alpha=0x44, test=0x5002d), dict(pos=0x80, alpha=0x44, test=0x50000)]
        g, above = G.Gltf(), {}
        mats = S._materials(g, tex, 'body', states, above=above)
        self.assertEqual(above, {0x20: 2, 0x30: 2, 0x70: 2})
        self.assertAlmostEqual(g.j['materials'][mats[0x20]]['alphaCutoff'], 3 / 128)      # the same test for Godot's own material
        entry = dict(uv_anim=None)
        drawn = [(0x10, 0), (0x20, 0), (0x30, 0), (0x30, 1), (0x30, 2), (0x40, 0), (0x50, 0), (0x70, 0), (0x80, 0)]
        model = types.SimpleNamespace(blob=b'', draws=[dict(entry=entry, section=s) for _, s in drawn])
        light_op, tables = a5.light_op, a5.shading_tables
        try:
            a5.light_op = lambda blob, entry, t: dict(program=1)
            a5.shading_tables = lambda blob: None
            _keys, ops = S.light_keys(g, model, {i: k for i, (k, _) in enumerate(drawn)}, mats, above=above)
        finally:
            a5.light_op, a5.shading_tables = light_op, tables
        self.assertEqual({n: op.get('above') for n, op in ops.items()},
                         {'body_tex_10': None, 'body_tex_20': 2, 'body_tex_30': 2, 'body_tex_30_l1': 2, 'body_tex_30_l2': 2,
                          'body_tex_40': None, 'body_tex_50': None, 'body_state_70': 2, 'body_state_80': None})

    def test_samplers_follow_tex1(self):
        # model.md 2.2 "Texture filter": the GS reads the base level of a TEX1 0x61 descriptor, so its sampler is LINEAR (Godot's
        # importer: `texture_filter` LINEAR); the mip-mapped ones and their env pass's own texture keep LINEAR_MIPMAP_LINEAR.
        # Regression: every fighter and weapon sampler was mip-mapped
        img = np.full((2, 2, 4), 200, np.uint8)
        raw = np.full((2, 2), 0x80, np.uint8)
        tex = [dict(pos=0x2b10, rgba=img, raw_alpha=raw, alpha=0x48, test=None, tex1=0xfe700000124, levels=[img[:1, :1]]),
               dict(pos=0x2b20, rgba=img, raw_alpha=raw, alpha=0x48, test=None, tex1=0x61),
               dict(pos=0x2b30, rgba=img, raw_alpha=raw, alpha=0xa, test=None, tex1=0x61),
               dict(pos=0x2b40, rgba=img, raw_alpha=raw, alpha=0xa, test=None)]
        g = G.Gltf()

        def min_filter(t):
            return g.j['samplers'][g.j['textures'][t]['sampler']]['minFilter']

        def mat_filter(m):
            return min_filter(g.j['materials'][m]['pbrMetallicRoughness']['baseColorTexture']['index'])
        mats = S._materials(g, tex, 'body', mips={})
        self.assertEqual([mat_filter(mats[p]) for p in (0x2b10, 0x2b20, 0x2b30, 0x2b40)],
                         [G.MIN_MIPMAP, G.MIN_LINEAR, G.MIN_LINEAR, G.MIN_LINEAR])
        keys = {0: 0x2b30, 1: ('env', 0x2b10, 0x2b30, (1.0, 1.0), False, 0, True), 2: ('env', 0x2b20, 0x2b30, (1.0, 1.0), False, 0, True)}
        S.env_materials(g, mats, keys, 'fighter', [], tex)
        own = {g.j['images'][t['source']]['name']: min_filter(i) for i, t in enumerate(g.j['textures'])
               if g.j['images'][t['source']]['name'].endswith('_env')}
        self.assertEqual(own, {'body_tex_2b10_env': G.MIN_MIPMAP, 'body_tex_2b20_env': G.MIN_LINEAR})

    def test_mul_texture_carries_alpha_in_rgb(self):
        g = G.Gltf()
        img = np.full((1, 2, 4), 200, np.uint8)
        img[0, :, 3] = [10, 255]
        S._materials(g, [dict(pos=0x10, rgba=img, alpha=0x89, test=0x50000)], 'weapon')
        np.testing.assert_array_equal(S.gs_rgba(img, 'mul')[0], [[10, 10, 10, 255], [255, 255, 255, 255]])
        np.testing.assert_array_equal(S.gs_rgba(img, 'blend'), img)
        np.testing.assert_array_equal(S.gs_rgba(img, 'over'), img)             # Cs + Cd x As takes both
        self.assertEqual(g.j['materials'][0]['name'], 'weapon_tex_10__mul')

    def test_wide_alpha_levels_keep_the_gs_byte(self):
        # regression: a `wide_alpha` texture (ALPHA_1 0x48: additive, C = As; texels above 0x80) gave its base level the GS's
        # byte but its mip levels the 0x80 -> 255 scaled alpha, which `alpha_scale` (255 / 128) then doubled again
        from PIL import Image
        import a2_gstx
        raw, raw_lv = np.array([[0, 0x40], [0x80, 0xff]], np.uint8), np.array([[0xc0]], np.uint8)
        base, lv = np.full((2, 2, 4), 200, np.uint8), np.full((1, 1, 4), 100, np.uint8)
        base[..., 3], lv[..., 3] = a2_gstx.scale_alpha(raw), a2_gstx.scale_alpha(raw_lv)
        g, mips, wide = G.Gltf(), {}, set()
        S._materials(g, [dict(pos=0x690, rgba=base, raw_alpha=raw, alpha=0x48, test=0x50000, tex1=0xfe700000124, levels=[lv],
                              raw_levels=[raw_lv])], 'weapon', mips=mips, wide=wide)
        self.assertEqual(wide, {0x690})
        png = np.asarray(Image.open(io.BytesIO(base64.b64decode(mips[0x690]['levels'][0]))).convert('RGBA'))
        np.testing.assert_array_equal(png[..., 3], raw_lv)

    def test_draw_uv_scale_without_a_texture_bind(self):
        # an entry without op 3 (`tex` None) draws at scale 1, as one whose op 3 has no floats; regression: the texture was
        # indexed before the guard (None - the pack's offset)
        model = cast(a5.Model, types.SimpleNamespace(texture_index=lambda e: e['tex'] - 0x100))
        np.testing.assert_array_equal(a5.draw_uv_scale(model, dict(w0=0x0083080b, w8=0, tex=None, u=None)), [1.0, 1.0])

    def test_descriptor_registers_reach_the_textures(self):
        # a2_gstx.parse keeps ALPHA_1 / TEST_1 (NLOOP 5) and None for the a2 packs' three-register descriptors
        import a2_gstx
        head = struct.pack('<IIBBBBHH', 5 | 0x8000, 0x10000000 | 0x10000000, 0xe, 0, 1, 0, 8, 8)
        regs = [(0x1234, 0x14), (0x5678, 0x06), (0, 0x08), (0x44, 0x42), (0x5002d, 0x47)]
        d = bytearray(0x200)
        struct.pack_into('<4I', d, 8, 0x40, 0x30, 0x30, 0x30)
        pos = 0x100
        d[pos:pos + 16] = head
        for k, (v, r) in enumerate(regs):
            struct.pack_into('<QQ', d, pos + 16 + 16 * k, v, r)
        struct.pack_into('<I', d, 0x30, pos | 5)
        struct.pack_into('<II', d, 0, 0x00040403, 1 << 8)
        info = a2_gstx.parse(bytes(d))
        self.assertEqual([(x['alpha'], x['test']) for x in info['descs']], [(0x44, 0x5002d)])


class HitShapeTests(unittest.TestCase):
    def test_hit_shapes_end_with_a_terminator(self):
        # regression: a table that stops on an unknown kind (or at the chunk's end) was cut 4 bytes into that record and
        # exported without kind -1; now whole records plus a -1 terminator (FUN_001b8600 stops there)
        sphere = struct.pack('<hHI5fI', 0, 3, 0, 0.1, 0.2, 0.3, 0.5, 1.0, 5)
        unknown = sphere + struct.pack('<hH', 7, 9) + bytes(0x80 - 0x24)
        for body, n in ((unknown, 1), (sphere * 4, 4)):          # an unknown kind; records up to the chunk's end
            weap = struct.pack('<4I', 2, 0x80, 0x100, 0x180) + bytes(0x70) + bytes(0x80) + body
            out = S.weapon_hit_shapes(split(weap))
            self.assertEqual(out, sphere * n + struct.pack('<hH', -1, 0))
            self.assertEqual(len(a5.hitbones(out)), n)


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class FighterTests(unittest.TestCase):
    def test_rock_bright_alpha(self):
        # the fur's vertex alphas above 1 (153.6 = 1.2) go out divided by the op's `vertex_alpha_scale`, a whole number of steps of
        # Godot's 8 bits for 1 itself; regression: its import clipped them at 1
        for slot in ('0051', '0053', '0055'):
            with open(os.path.join(os.environ['SC3_A5_DIR'], slot + '.bin'), 'rb') as f:
                j, b = G.read_glb(S.fighter_gltf(f.read())[0].glb())
            ops = next(n['extras']['sc3_light'] for n in j['nodes'] if 'sc3_light' in n.get('extras', {}))['materials']
            above, top = 0, 0.0
            for m in j['meshes']:
                for p in m['primitives']:
                    op = ops.get(j['materials'][p['material']]['name'], {})
                    a = G.accessor_array(j, b, p['attributes']['COLOR_0'])[:, 3].astype(np.float64)
                    self.assertLessEqual(a.max(), 1.0)
                    if 'vertex_alpha_scale' in op:
                        np.testing.assert_allclose(a * 255, np.round(a * 255), atol=1e-4)
                        v = a * op['vertex_alpha_scale']
                        above += int((v > 1.01).sum())
                        top = max(top, v.max())
                        self.assertTrue((np.abs(v - 1.0) < 1e-6).any())
            self.assertEqual(above, 90, slot)
            self.assertLess(abs(top - 1.2), 0.0024)

    def test_fighter_0051_bright_colours(self):
        # packet colours above 1 (128) go out divided by their material's `colour_scale` (extras.sc3_light), in whole steps of
        # Godot's 8 bits; regression: its import clipped them at 1
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0051.bin'), 'rb') as f:
            j, b = G.read_glb(S.fighter_gltf(f.read())[0].glb())
        ops = next(n['extras']['sc3_light'] for n in j['nodes'] if 'sc3_light' in n.get('extras', {}))['materials']
        scales = {k: v['colour_scale'] for k, v in ops.items() if 'colour_scale' in v}
        self.assertAlmostEqual(scales['body_tex_2590'], 1.8, 5)
        self.assertTrue(all(1.0 < v <= 2.0 for v in scales.values()))
        for m in j['meshes']:
            for p in m['primitives']:
                name = j['materials'][p['material']]['name']
                c = G.accessor_array(j, b, p['attributes']['COLOR_0'])[:, :3].astype(np.float64) * 255
                if name in ops:
                    self.assertLessEqual(c.max(), 255.0)
                if name in scales:
                    np.testing.assert_array_equal(np.floor(c), np.round(c))

    @classmethod
    def setUpClass(cls):
        d = os.environ['SC3_A5_DIR']
        with open(os.path.join(d, '0008.bin'), 'rb') as f:
            cls.char = f.read()
        with open(os.path.join(d, '0608.bin'), 'rb') as f:
            cls.kh11 = f.read()

    def test_alpha_blended_textures_are_not_opaque(self):
        # every descriptor with a blend state of its own is a BLEND / MASK material (Mitsurugi's eyebrows and lashes among them)
        m = a5.Model(split(self.char)[0])
        want = sum(1 for t in m.textures() if t['rgba'] is not None and A.blend_state(t['alpha'], t['test']) != ('opaque', None))
        j, _ = G.read_glb(S.fighter_gltf(self.char)[0].glb())
        got = len({re.sub(r'_l\d+$', '', x['name']) for x in j['materials']       # a lighting variant `_l<n>` is its descriptor's copy
                   if x['alphaMode'] != 'OPAQUE' and not x['name'].startswith('fighter_env_')})
        self.assertGreater(want, 0)
        self.assertEqual(got, want)

    def test_alpha_tested_draws(self):
        # the lit ops of a fighter with its TEST_1 0x5002d draws: Rock's (0051) draw 25 alone is a section-0 blend with a test
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0051.bin'), 'rb') as f:
            j = S.fighter_gltf(f.read())[0].j
        lit = next(x['extras']['sc3_light'] for x in j['nodes'] if 'sc3_light' in x.get('extras', {}))['materials']
        mode = {m['name']: m['alphaMode'] for m in j['materials']}
        self.assertEqual({op['above'] for op in lit.values() if 'above' in op}, {2})
        self.assertEqual([k for k, op in lit.items() if 'above' in op and mode[k] == 'BLEND' and op['section'] == 0],
                         ['body_tex_2410'])
        self.assertTrue(all('above' in op for k, op in lit.items() if mode[k] == 'MASK'))

    def test_mip_mapped_fighters(self):
        # a5/0086 and its voice twin 0266 alone have a mip-mapped descriptor (+0x2b10, TEX1 0xfe700000124); 0008 has none
        for n, want in (('0086', ['body_tex_2b10']), ('0266', ['body_tex_2b10']), ('0008', [])):
            with open(os.path.join(os.environ['SC3_A5_DIR'], n + '.bin'), 'rb') as f:
                g, _ = S.fighter_gltf(f.read())
            lit = next(x['extras']['sc3_light'] for x in g.j['nodes'] if 'sc3_light' in x.get('extras', {}))['materials']
            got = sorted(k for k, op in lit.items() if isinstance(op.get('mip'), dict))
            self.assertEqual(got, want, n)
            self.assertTrue(all(lit[op['mip']]['mip'] is lit[got[0]]['mip'] for op in lit.values() if isinstance(op.get('mip'), str)), n)
            for k in got:
                e = lit[k]['mip']
                self.assertEqual((e['k'], e['lcm'], e['mmin'], e['l'], len(e['levels'])), (-1.5625, 0, 4, 0, 1))

    def test_voice_alt_keeps_the_other_language(self):
        # the CHAR file 188 is the same model as 8 with the other language's voice package (chunk 8, docs/04 2.2)
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0188.bin'), 'rb') as f:
            alt = f.read()

        def sound(g):
            j, _ = G.read_glb(g.glb())
            return next(n['extras']['sc3_sound'] for n in j['nodes'] if 'sc3_sound' in n.get('extras', {}))
        snd = sound(S.fighter_gltf(self.char, voice_alt=alt)[0])
        self.assertIn('voice_alt', snd)
        self.assertNotEqual(snd['voice_alt']['voice'], snd['voice'])
        self.assertEqual(len(snd['voice_alt']['voice_index']), len(snd['voice_index']))
        self.assertTrue(snd['voice_alt']['voice_seqs'] and snd['voice_alt']['voice_groups'])
        self.assertNotIn('voice_alt', sound(S.fighter_gltf(self.char)[0]))
        self.assertNotIn('voice_alt', sound(S.fighter_gltf(self.char, voice_alt=self.char)[0]))   # the same voices: nothing to keep

    def test_sound_names_the_fighters_own_bank(self):
        # CHAR chunk 2, the engine's bank 0 sub-bank 6 + side (FUN_0027d1b0: the K.O. replay's second sound): named as extras.sc3_sound.char,
        # the same for both voice halves of the fighter (the bank is identical in all 12 files)
        import se_export
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0188.bin'), 'rb') as f:
            alt = f.read()

        def sound(data):
            j, _ = G.read_glb(S.fighter_gltf(data)[0].glb())
            return next(n['extras']['sc3_sound'] for n in j['nodes'] if 'sc3_sound' in n.get('extras', {}))
        want = se_export.bank_name(split(self.char)[2])
        self.assertEqual(sound(self.char)['char'], want)
        self.assertEqual(sound(alt)['char'], want)

    def test_draws_carry_their_uv_scale(self):
        # op 3's floats scale the packet UVs (set B `mul.xy vf03, vf03, vf15`, model.md 2.2 "UV scale"); Rock's (a5/0050) fur and
        # cloth tile 2 / 4 / 8 times, which the export had left at one tile
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0050.bin'), 'rb') as f:
            data = f.read()
        m = a5.Model(split(data)[0])
        raw, scales = [], set()
        for d in m.draws:
            if m.texture_index(d['entry']) == 0x2390 and not a5.is_extra_pass(d['entry']):
                scales.add(tuple(a5.draw_uv_scale(m, d['entry'])))
                raw += [v['uv'] for pk in d['skinned'] for v in pk['verts']] + [uv for pk in d['rigid'] for uv in pk['uv'][:, :2]]
        self.assertEqual(scales, {(4.0, 4.0)})
        j, b = G.read_glb(S.fighter_gltf(data)[0].glb())
        got = np.vstack([G.accessor_array(j, b, p['attributes']['TEXCOORD_0']) for mesh in j['meshes'] for p in mesh['primitives']
                         if re.fullmatch(r'body_tex_2390(_l\d+)?', j['materials'][p['material']]['name'])])
        raw = np.asarray(raw, float)
        np.testing.assert_allclose([got.min(0), got.max(0)], [4 * raw.min(0), 4 * raw.max(0)], atol=1e-5)
        env = next(d['entry'] for d in m.draws if a5.is_extra_pass(d['entry']))
        self.assertEqual(tuple(a5.draw_uv_scale(m, env)), (1.0, 1.0))      # an env pass's UVs come from its normals

    def test_uv_animations_ride_on_their_materials(self):
        # op 8 (model.md 2.2 "UV animation"): Night Terror's wings (a5/0592) scroll their texture 0x610 and run three 8 x 8 flame
        # sheets; each such draw keeps its own material with the animation and its UV scale (program 5: FighterLight.step_uv)
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0592.bin'), 'rb') as f:
            g, _ = S.weapon_gltf(f.read())
        lit = next(x['extras']['sc3_weapon'] for x in g.j['nodes'] if 'sc3_weapon' in x.get('extras', {}))['light']
        got = {k: (op['program'], op['uv']['mode'], op['uv']['cols'], op['uv']['values'], op['uv']['scale'])
               for k, op in lit.items() if 'uv' in op}
        self.assertEqual(got, {'weapon_tex_610': (5, 0, 0, [0.0, 0.0, -0.5, np.float32(-0.3).item()], [1.0, 1.0]),
                               'weapon_tex_790__add': (5, 1, 8, [0.0, 64.0, 16.0], [0.125, 0.125]),
                               'weapon_tex_810__add': (5, 1, 8, [0.0, 64.0, 24.0], [0.125, 0.125]),
                               'weapon_tex_890__add': (5, 1, 8, [0.0, 64.0, 32.0], [0.125, 0.125])})

    def test_abyss_aura_faces_the_camera(self):
        # regression (model.md 3.2 "Modifier programs"): Abyss's aura (a5/0170, texture 0x1a90, Cd - Cs As) is drawn by two
        # nodes with op 0xc0 on mune2: its material is marked `billboard`, every vertex of its primitive sits at mune2's bind
        # origin, and the custom channel holds the dish behind the node (z from about -1.8 to -0.7)
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0170.bin'), 'rb') as f:
            g, _ = S.fighter_gltf(f.read())
        j, bins = G.read_glb(g.glb())
        lit = next(x['extras']['sc3_light'] for x in j['nodes'] if 'sc3_light' in x.get('extras', {}))
        marked = sorted(k for k, op in lit['materials'].items() if op.get('billboard'))
        self.assertEqual(marked, ['body_tex_1a90__sub'])
        mi = next(i for i, x in enumerate(j['materials']) if x['name'] == marked[0])
        (prim,) = [p for m in j['meshes'] for p in m['primitives'] if p['material'] == mi]
        pos = G.accessor_array(j, bins, prim['attributes']['POSITION'])
        own = np.c_[G.accessor_array(j, bins, prim['attributes']['TEXCOORD_2']),
                    G.accessor_array(j, bins, prim['attributes']['TEXCOORD_3'])]
        self.assertTrue(np.allclose(pos, pos[0]))
        self.assertTrue(np.all(own[:, 3] == 0))
        self.assertLess(own[:, 2].max(), -0.5)
        self.assertGreater(own[:, 2].min(), -2.0)
        others = [p for m in j['meshes'] for p in m['primitives'] if p['material'] != mi]
        channels = [{'TEXCOORD_2', 'TEXCOORD_4'} & set(p['attributes']) for p in others]     # the lit draws' `skin_channels`
        self.assertTrue(all(c in (set(), {'TEXCOORD_2', 'TEXCOORD_4'}) for c in channels))
        self.assertNotIn('TEXCOORD_4', prim['attributes'])

    def test_yoshimitsu_gears_turn_on_their_own_joints(self):
        # regression (model.md 3.2 "Modifier programs"): the gears of a5/0086 are drawn by nodes with op 0x41 on the matrix
        # channels 0 .. 3 of the model's own animation records (a rotation about y each); they were rigid on their bone
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0086.bin'), 'rb') as f:
            j, b = G.read_glb(S.fighter_gltf(f.read())[0].glb())
        ex = next(n['extras'] for n in j['nodes'] if 'sc3_swing' in n.get('extras', {}))
        self.assertEqual([(e['bone'], round(e['speed'], 6), e['angle']) for e in ex['sc3_spin']],
                         [('HAGURUMA2__ROT_te_r__X0_spin0', 0.35, 0.0), ('HAGURUMA1__PROT_X100_spin1', 0.3, 0.0),
                          ('HAGURUMA1__PROT_X100_spin2', -0.3, 0.0), ('mune2_spin3', -0.4, 0.0)])
        skin = j['skins'][0]
        names = [j['nodes'][n]['name'] for n in skin['joints']]
        ibm = G.accessor_array(j, b, skin['inverseBindMatrices']).reshape(-1, 4, 4)
        used = collections.Counter()
        for p in next(m for m in j['meshes'])['primitives']:
            J, W = (np.hstack([G.accessor_array(j, b, p['attributes'][k + s]) for s in ('_0', '_1')]) for k in ('JOINTS', 'WEIGHTS'))
            used.update(names[q] for q in J[W[:, 0] == 1.0, 0])
        for e in ex['sc3_spin']:
            bone = e['bone'].rsplit('_spin', 1)[0]
            node = next(n for n in j['nodes'] if n['name'] == e['bone'])
            self.assertFalse(set(node) & {'translation', 'rotation', 'matrix'}, 'the joint rests on its bone')
            parent = next(n for n in j['nodes'] if j['nodes'].index(node) in n.get('children', []))
            self.assertEqual(parent['name'], bone)
            np.testing.assert_array_equal(ibm[names.index(e['bone'])], ibm[names.index(bone)])
            self.assertGreater(used[e['bone']], 90)

    def test_flickering_weights(self):
        # regression (model.md 3.2): the nodes of a5/0098 and of the weapon 0584 whose weight min= a flicker channel; the weight
        # scales their vertex alphas, and they were drawn at 1
        def lit(slot, build, key):
            with open(os.path.join(os.environ['SC3_A5_DIR'], slot + '.bin'), 'rb') as f:
                j = build(f.read())[0].j
            return next(n['extras'][key] for n in j['nodes'] if key in n.get('extras', {}))
        ops = lit('0584', S.weapon_gltf, 'sc3_weapon')['light']
        self.assertEqual({k: [round(x, 6) for x in op['flicker'].values()] for k, op in ops.items() if 'flicker' in op},
                         {'weapon_tex_490__add': [0.2, 0.0, 0.0]})
        ops = lit('0098', S.fighter_gltf, 'sc3_light')['materials']
        self.assertEqual({k.split('__')[0][:13]: op['flicker']['a'] for k, op in ops.items() if 'flicker' in op}.keys(),
                         {'body_tex_2d90', 'body_tex_2e10', 'body_tex_2710', 'body_tex_2790'})

    def test_wide_alpha_keeps_the_gs_byte(self):
        # regression (model.md 2.2 "As above 1"): Night Terror's additive wing flames (a5/0592 0x690) have texels up to 255, an
        # As of 1.99, which the 0x80 -> 255 scaling clipped at 1; their glb alpha is now the GS's byte, scaled by `alpha_scale`
        from PIL import Image
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0592.bin'), 'rb') as f:
            data = f.read()
        t = next(t for t in a5.Model(split(data)[0]).textures() if t['pos'] == 0x690)
        self.assertTrue(S.wide_alpha(t))
        g, _ = S.weapon_gltf(data)
        lit = next(x['extras']['sc3_weapon'] for x in g.j['nodes'] if 'sc3_weapon' in x.get('extras', {}))['light']
        self.assertEqual({k for k, op in lit.items() if 'alpha_scale' in op}, {'weapon_tex_690__add'})
        self.assertEqual(lit['weapon_tex_690__add']['alpha_scale'], 255 / 128)
        j, b = G.read_glb(g.glb())
        img = next(i for i in j['images'] if i.get('name') == 'weapon_tex_690')
        v = j['bufferViews'][img['bufferView']]
        png = np.asarray(Image.open(io.BytesIO(b[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']])).convert('RGBA'))
        np.testing.assert_array_equal(png[..., 3], t['raw_alpha'])

    def test_skinning_reproduces_the_game_formula(self):
        g, info = S.fighter_gltf(self.char)
        j, b = G.read_glb(g.glb())
        m = a5.Model(split(self.char)[0])
        pack = split(self.kh11)[1]
        pk = a5.parse_motion_pack(pack)
        W = a5.pose_world(m.bones, a5.Clip(pack[pk['offsets'][0]:pk['ends'][0]]).channels(0))
        ref = np.vstack([m.posed_mesh(W)['pos'], m.rigid_mesh(W)['pos']])
        skin = j['skins'][0]
        ibm = G.accessor_array(j, b, skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        idx = {bn['name']: bn['i'] for bn in m.bones if bn['valid']}
        # weapon joints (buki_*) carry no skinned vertex
        Mj = np.array([W[idx[j['nodes'][n]['name']]] @ ibm[k] if j['nodes'][n]['name'] in idx else np.eye(4)
                       for k, n in enumerate(skin['joints'])])
        node = next(n for n in j['nodes'] if 'skin' in n)
        out = []
        for p in j['meshes'][node['mesh']]['primitives']:
            A = p['attributes']
            P = np.hstack([G.accessor_array(j, b, A['POSITION']), np.ones((G.accessor_array(j, b, A['POSITION']).shape[0], 1))])
            J = np.hstack([G.accessor_array(j, b, A['JOINTS_0']), G.accessor_array(j, b, A['JOINTS_1'])])
            Wt = np.hstack([G.accessor_array(j, b, A['WEIGHTS_0']), G.accessor_array(j, b, A['WEIGHTS_1'])])
            np.testing.assert_allclose(Wt.sum(1), 1.0, atol=1e-5)
            v = sum(Wt[:, k:k + 1] * np.einsum('nij,nj->ni', Mj[J[:, k]], P)[:, :3] for k in range(8))
            out.append(v)
        out = np.vstack(out)
        worst = 0.0
        for i in range(0, len(out), 1000):
            worst = max(worst, np.linalg.norm(out[i:i + 1000, None] - ref[None], axis=2).min(1).max())
        self.assertLess(worst, 5e-3)                 # bind residual of 0008 is 4 mm (model.md 5.4)

    def test_skinned_normals_keep_the_length_of_the_game_formula(self):
        # the micro-programs light with sum(R_b n_b) as it is (model.md 5.4): the lit primitives carry their own normals and
        # influences (`skin_channels`), from which the runtime sums it.  Regression: the glb's skinning normalises the sum, so
        # the bent joints and the scaled bones (Night Terror's wings) lost its length
        g, _ = S.fighter_gltf(self.char)
        j, b = G.read_glb(g.glb())
        m = a5.Model(split(self.char)[0])
        pack = split(self.kh11)[1]
        pk = a5.parse_motion_pack(pack)
        W = a5.pose_world(m.bones, a5.Clip(pack[pk['offsets'][0]:pk['ends'][0]]).channels(0))
        sums = np.array([sum(W[d['palette'][s]][:3, :3] @ n for _, _, n, s in v['parts'])
                         for d in m.draws for pk in d['skinned'] for v in pk['verts']])
        self.assertLess(np.linalg.norm(sums, axis=1).min(), 0.9)                      # the clip's bent joints
        rigid = m.rigid_mesh(W)
        ref = np.hstack([np.vstack([m.posed_mesh(W)['pos'], rigid['pos']]), np.vstack([sums, rigid['nrm']])])
        skin = j['skins'][0]
        ibm = G.accessor_array(j, b, skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        idx = {bn['name']: bn['i'] for bn in m.bones if bn['valid']}
        Mj = np.array([W[idx[j['nodes'][n]['name']]] @ ibm[k] if j['nodes'][n]['name'] in idx else np.eye(4)
                       for k, n in enumerate(skin['joints'])])
        lit = next(n for n in j['nodes'] if n['name'] == 'fighter')['extras']['sc3_light']['materials']
        node = next(n for n in j['nodes'] if 'skin' in n)
        seen = 0
        for p in j['meshes'][node['mesh']]['primitives']:
            A = {k: G.accessor_array(j, b, v) for k, v in p['attributes'].items()}
            op = lit.get(j['materials'][p['material']]['name'])
            self.assertEqual('TEXCOORD_2' in A, op is None or op['program'] % 6 in (1, 2))      # None: an env pass
            if 'TEXCOORD_2' not in A:
                continue
            own = np.hstack([A['TEXCOORD_2'], A['TEXCOORD_3']])
            np.testing.assert_array_equal(own[:, 3], 1.0)
            packed = np.hstack([A[k] for k in ('TEXCOORD_4', 'TEXCOORD_5', 'TEXCOORD_6', 'TEXCOORD_7') if k in A])
            J, Wt = np.floor(packed / 2).astype(int), packed - 2 * np.floor(packed / 2)
            JG = np.hstack([A['JOINTS_0'], A['JOINTS_1']])[:, :packed.shape[1]]
            np.testing.assert_array_equal(J[Wt > 0], JG[Wt > 0])
            np.testing.assert_allclose(Wt, np.hstack([A['WEIGHTS_0'], A['WEIGHTS_1']])[:, :packed.shape[1]], atol=5e-5)
            P = np.hstack([A['POSITION'], np.ones((len(own), 1))])
            v = sum(Wt[:, k:k + 1] * np.einsum('nij,nj->ni', Mj[J[:, k]], P)[:, :3] for k in range(packed.shape[1]))
            n = sum(Wt[:, k:k + 1] * np.einsum('nij,nj->ni', Mj[J[:, k], :3, :3], own[:, :3]) for k in range(packed.shape[1]))
            out = np.hstack([v, n])[Wt.sum(1) > 0]
            worst = max(np.linalg.norm(out[i:i + 1000, None] - ref[None], axis=2).min(1).max() for i in range(0, len(out), 1000))
            self.assertLess(worst, 2e-2)
            seen += len(out)
        self.assertGreater(seen, 5000)

    def test_face_poses_ride_on_the_root_node(self):
        # the expression poses (CHAR chunk 4, a5_parse.face_poses) next to the face records, for remake/engine/face_ctl.gd
        g, _ = S.fighter_gltf(self.char)
        j, _ = G.read_glb(g.glb())
        ex = next(n for n in j['nodes'] if n['name'] == 'fighter')['extras']
        fp = ex['sc3_face_poses']
        self.assertEqual((len(fp['poses']), len(fp['poses'][0]), len(fp['selector'])), (22, 26, 128))
        self.assertEqual(len(ex['sc3_face']), 26)
        self.assertEqual((ex['sc3_fingers'][0], ex['sc3_fingers'][14], ex['sc3_fingers'][15]), ('oya3_r', 'ko1_r', 'oya3_l'))

    def test_spring_records_ride_on_the_root_node(self):
        # the runtime physics (remake/engine/swing.gd) reads them from the root node's metadata
        g, info = S.fighter_gltf(self.char)
        j, _ = G.read_glb(g.glb())
        root = next(n for n in j['nodes'] if n['name'] == 'fighter')
        sw = root['extras']['sc3_swing']
        self.assertEqual((len(sw['springs']), len(sw['colliders'])), (65, 5))
        self.assertEqual((info['springs'], info['colliders']), (65, 5))
        names = {n['name'] for n in j['nodes']}
        for s in sw['springs']:
            self.assertIn(s['name'], names)
            self.assertIn(s['parent'], names)
            self.assertTrue(set(s['colliders'] + s['links']) <= names)
            self.assertAlmostEqual(np.linalg.norm(s['rest']), 1.0, places=9)
            self.assertEqual(j['nodes'][next(i for i, n in enumerate(j['nodes']) if n['name'] == s['parent'])]['name'], s['parent'])
        self.assertEqual(sw['springs'][0]['parent_bone'], 0)              # SLEEVE_r01 hangs from mune1
        idx = root['extras']['sc3_bone_index']
        self.assertEqual(idx[s['bone']] if (s := sw['springs'][0]) else None, s['name'])   # a spring's index byte is its bone
        self.assertTrue(set(n for n in idx if n) <= names)
        bones = [s['bone'] for s in sw['springs']]
        self.assertEqual(bones, sorted(bones))                   # bone order = the engine's chain order
        self.assertEqual(g.glb(), S.fighter_gltf(self.char)[0].glb())

    def test_motions_target_the_fighter_tree(self):
        g, st = S.motions_gltf(self.kh11, self.char)
        self.assertEqual(st['clips'], 424)
        j, _ = G.read_glb(g.glb())
        names = {n['name'] for n in j['nodes']}
        self.assertIn('clip_006', {a['name'] for a in j['animations']})
        for a in j['animations'][:20]:
            for c in a['channels']:
                self.assertIn(j['nodes'][c['target']['node']]['name'], names)
        self.assertEqual(len(j['skins']), 1)        # makes importers build the same Skeleton3D as the fighter file
        self.assertEqual(st['helpers'], 28)
        tracks = {j['nodes'][c['target']['node']]['name'] for c in j['animations'][0]['channels']}
        self.assertTrue({'buki_1', 'buki_2', 'waki_l__SLERP_kata_l__I40_X0', 'hiji_r__ROT_ude_r__Z50'} <= tracks)

    def test_weapon_layers_of_the_common_set(self):
        # a5/0000 chunk 9: per fighter id a 2-frame clip that places the weapons (Mitsurugi: katana in te_r, scabbard on koshi)
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0000.bin'), 'rb') as f:
            common = f.read()
        cl = a5.Clip(a5.weapon_layer_clip(common, 1))
        self.assertEqual((cl.frames, cl.parents[:3], cl.flags & S.LAYER_NO_TILT), (2, [9, 14, -3], 0))
        self.assertIsNone(a5.weapon_layer_clip(common, 0))                 # no fighter 0
        self.assertEqual(sum(1 for fid in range(85) if a5.weapon_layer_clip(common, fid)), 60)
        self.assertEqual([f for f in a5.KH11_IDS if not a5.weapon_layer_clip(common, f)], [19])   # the others' packs have one
        g, st = S.motions_gltf(self.kh11, self.char, layer=a5.weapon_layer_clip(common, 1))
        self.assertTrue(st['weapon_layer'])
        self.assertEqual(st['clips'], 424)
        # extras.sc3_weapon_layers of motions_0000.glb: every entry by the fighter's own id, the translation before the size
        wl = S.weapon_layers_extras(common)
        self.assertEqual(len(wl), 60)
        self.assertNotIn('19', wl)
        self.assertEqual((wl['1']['buki_1'][0], wl['1']['buki_2'][0], wl['1']['buki_1'][8]), (9, 14, 1))
        self.assertEqual(sorted(wl['21']), ['buki_1'])           # 0x15: buki_1 in te_l, buki_2 left unplaced (layer byte -3)
        self.assertEqual(wl['21']['buki_1'][0], 13)
        nt = wl[str(0x27)]                                       # Night Terror: the wing roots on mune2, mirrored in z
        self.assertEqual((nt['buki_2'][0], nt['buki_5'][0], nt['buki_3'][0], nt['buki_1'][8]), (3, 3, 24, 0))
        self.assertAlmostEqual(nt['buki_2'][3], -nt['buki_5'][3], places=6)
        np.testing.assert_allclose(nt['buki_2'][1:4], [0.35, -0.18, -0.19], atol=0.01)

    def test_weapon_layers_only_of_the_common_set(self):
        # regression: the export took every pack with a chunk 9 for the common set a5/0000, so the ending's a3 scenes (chunk 9:
        # a camera track) failed to convert ("offsets not monotonic"); the caller names the common set
        ch = list(split(self.kh11))
        ch += [b''] * max(0, a5.WEAPON_LAYER_CHUNK + 1 - len(ch))
        ch[a5.WEAPON_LAYER_CHUNK] = b'\xff' * 0x80
        self.assertEqual(split(container(ch))[a5.WEAPON_LAYER_CHUNK], ch[a5.WEAPON_LAYER_CHUNK])
        g, st = S.motions_gltf(container(ch), self.char)
        self.assertNotIn('weapon_layers', st)
        j, _ = G.read_glb(g.glb())
        self.assertFalse(any('sc3_weapon_layers' in x.get('extras', {}) for x in j['nodes']))

    def test_motions_carry_the_motion_table(self):
        # extras.sc3_kh11 for the motion-script VM: chunk 0, the common input command table, the packs' clip frame counts
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0000.bin'), 'rb') as f:
            common = f.read()
        g, st = S.motions_gltf(self.kh11, self.char, layer=a5.weapon_layer_clip(common, 1), common=common, fighter_id=1)
        j, _ = G.read_glb(g.glb())
        root = next(n for n in j['nodes'] if n['name'] == 'fighter')
        k = root['extras']['sc3_kh11']
        self.assertEqual(base64.b64decode(k['table']), split(self.kh11)[0])
        self.assertEqual(base64.b64decode(k['commands']), split(common)[6])
        self.assertEqual(base64.b64decode(k['reactions'])[:4], (903).to_bytes(4, 'little'))   # 09 section 7: the reaction table
        self.assertEqual((k['fighter_id'], len(k['frames']), len(k['common_frames'])), (1, 636, 1073))
        clip = a5.Clip(split(self.kh11)[1][a5.parse_motion_pack(split(self.kh11)[1])['offsets'][6]:])
        self.assertEqual(k['frames'][6], clip.frames)
        self.assertEqual(sum(1 for x in k['frames'] if x), 424)
        self.assertEqual((len(k['bones']), k['bones'][0]), (30, 'mune1'))
        self.assertEqual(base64.b64decode(k['cameras']), split(self.kh11)[2])   # the camera sets (chunk 2)
        # the body's base turn of the throw clips (header +0x10 high nibble, animation.md 2): only nonzero ones, in turns
        yaw = root['extras'].get('sc3_clip_yaw', {})
        pack = split(self.kh11)[1]
        pk = a5.parse_motion_pack(pack)
        want = {'clip_%03d' % i: a5.clip_base_yaw(pack[pk['offsets'][i]:pk['ends'][i]]) for i in range(pk['count'])
                if pk['ends'][i] - pk['offsets'][i] >= 0x1c and a5.clip_base_yaw(pack[pk['offsets'][i]:pk['ends'][i]])}
        self.assertTrue(want)
        self.assertTrue(set(yaw) <= set(want) and all(v in (0.25, 0.5, 0.75) for v in yaw.values()))

    def test_scabbard_on_the_belt_katana_in_the_hand(self):
        # regression: buki_2 (Mitsurugi's scabbard) was put in the left hand; clip 0 (stance) takes it from the pack default
        # (koshi), clip 6 names koshi itself; the katana stays at the right hand's grip
        ch = split(self.char)
        m = a5.Model(ch[0])
        R0 = a5.rest_rotations(m.bones, a5.bind_pose(m)[0])
        joints = S.weapon_joints(S.weapon_model(ch))
        self.assertEqual(joints, {21: 'buki_1', 22: 'buki_2'})
        pack = split(self.kh11)[1]
        pk = a5.parse_motion_pack(pack)
        clips = {i: a5.Clip(pack[pk['offsets'][i]:pk['ends'][i]]) for i in range(pk['count']) if pk['offsets'][i] != pk['ends'][i]}
        defaults = S.weapon_defaults(list(clips.values()), joints)
        self.assertEqual(defaults[22][0], 14)                    # koshi
        for i in (0, 6):
            _, tr = S.clip_tracks(clips[i], {b: a5.mat_to_quat(R) for b, R in R0.items() if b < 21})
            der = S.derived_tracks(clips[i], m.bones, tr, R0, joints, defaults)
            W = a5.pose_frames(m.bones, {b: tr[b] for b in range(21) if m.bones[b]['valid']}, R0, need=[7, 11, 12])
            self.assertLess(np.linalg.norm(der[('t', 22)][0] - W[12][0][:3, 3]), 0.3)
            self.assertGreater(np.linalg.norm(der[('t', 22)][0] - W[11][0][:3, 3]), 0.3)
            self.assertLess(np.linalg.norm(der[('t', 21)][0] - W[7][0][:3, 3]), 0.1)

    def test_fighter_is_the_body_with_a_mount(self):
        # the weapon is a file of its own (weapon_gltf): the body has no buki_N, no weapon extras, but the mount to put one on
        g, info = S.fighter_gltf(self.char)
        j, _ = G.read_glb(g.glb())
        names = {n['name'] for n in j['nodes']}
        self.assertFalse({'buki_1', 'buki_2', 'weapon_buki_1', 'fighter_weapon_mesh'} & names)
        ex = next(n for n in j['nodes'] if n['name'] == 'fighter')['extras']
        self.assertFalse({'sc3_mech', 'sc3_hit_shapes'} & set(ex))
        self.assertEqual(sorted(ex['sc3_ik']), ['size'])
        self.assertNotIn('weapon', ex.get('sc3_sound', {}))
        mount = ex['sc3_mount']
        self.assertEqual(mount['base'], S.engine_base(a5.Model(split(self.char)[0]).bones))
        self.assertEqual(sorted(mount['hands']), ['l', 'r'])
        for h in mount['hands'].values():
            self.assertAlmostEqual(np.linalg.norm(h['q']), 1.0, places=9)
        self.assertEqual(ex['sc3_swing']['joints'], [])
        self.assertFalse(any(s.get('weapon') for s in ex['sc3_swing']['springs']))
        self.assertNotIn('weapon', info)

    def test_mount_hands_are_the_rest_of_te_r_and_te_l(self):
        # buki_1 sits in te_r, the others in te_l [H]: the mount is what _weapon_rest gave the old fighter file's weapon joints
        m = a5.Model(split(self.char)[0])
        B, _ = a5.bind_pose(m)
        rest = a5.rest_rotations(m.bones, B)
        want = S._weapon_rest(m.bones, rest, {21: 'buki_1', 22: 'buki_2'})
        mount = S.weapon_mount(m.bones, rest, 0, 1.0)
        for key, slot in (('r', 21), ('l', 22)):
            np.testing.assert_allclose(mount['hands'][key]['t'], want[slot][1][:3, 3], atol=1e-12)
            np.testing.assert_allclose(a5.quat_to_mat(mount['hands'][key]['q']), want[slot][1][:3, :3], atol=1e-9)


def node_worlds(j, local=None):
    """World 4x4 of every glTF node (translation + rotation only); local: {node name: 4x4} replaces a node's local transform."""
    parent = {c: k for k, n in enumerate(j['nodes']) for c in n.get('children', [])}
    W = {}

    def get(k):
        if k not in W:
            n = j['nodes'][k]
            L = np.eye(4)
            L[:3, :3] = a5.quat_to_mat(n.get('rotation', [0, 0, 0, 1]))
            L[:3, 3] = n.get('translation', [0, 0, 0])
            L = (local or {}).get(n['name'], L)
            W[k] = (get(parent[k]) if k in parent else np.eye(4)) @ L
        return W[k]
    return {j['nodes'][k]['name']: get(k) for k in range(len(j['nodes']))}


def skinned_vertices(j, b, node, worlds):
    """Linear-blend skinning of a skinned mesh node under node world matrices {name: 4x4}."""
    skin = j['skins'][node['skin']]
    ibm = G.accessor_array(j, b, skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
    Mj = np.array([worlds[j['nodes'][n]['name']] @ ibm[k] for k, n in enumerate(skin['joints'])])
    out = []
    for p in j['meshes'][node['mesh']]['primitives']:
        A = p['attributes']
        P = G.accessor_array(j, b, A['POSITION'])
        P = np.hstack([P, np.ones((len(P), 1))])
        J = np.hstack([G.accessor_array(j, b, A['JOINTS_0']), G.accessor_array(j, b, A['JOINTS_1'])])
        Wt = np.hstack([G.accessor_array(j, b, A['WEIGHTS_0']), G.accessor_array(j, b, A['WEIGHTS_1'])])
        out.append(sum(Wt[:, k:k + 1] * np.einsum('nij,nj->ni', Mj[J[:, k]], P)[:, :3] for k in range(8)))
    return np.vstack(out)


def png_rgba(b64):
    from PIL import Image
    return np.asarray(Image.open(io.BytesIO(base64.b64decode(b64))))


class FlameExtrasTests(unittest.TestCase):
    """flame_extras: the textures of an effect object of type 18 in a fighter's model (Inferno's)."""

    @staticmethod
    def model(typ: int) -> bytes:
        m = bytearray(0x200)
        struct.pack_into('<I', m, A.NODE_TABLE, 0x100)
        struct.pack_into('<BBBBIff', m, 0x100, A.NODE_OBJECT, 2, 0, typ, 0x140, 0.0, 0.0)
        struct.pack_into('<IIII', m, 0x110, 6, 0x1230, 6, 0x1300)
        return bytes(m)

    def test_the_two_textures_in_the_record_s_order(self):
        texs = [dict(pos=0x300, rgba=np.full((2, 2, 4), 7, np.uint8)), dict(pos=0x230, rgba=np.full((4, 8, 4), 9, np.uint8))]
        real, A.parse_header = A.parse_header, lambda m: dict(node_count=1, pack_start=0x1000)
        try:
            got = S.flame_extras(self.model(S.FX_FLAMES), texs)
            other = S.flame_extras(self.model(4), texs)
        finally:
            A.parse_header = real
        self.assertEqual(got['textures'], [base64.b64encode(S.png_bytes(t['rgba'])).decode('ascii') for t in (texs[1], texs[0])])
        self.assertEqual(other, {})


class FxPackTests(unittest.TestCase):
    """fx_pack_gltf: sprite id = descriptor + 1, the trail sprites once per palette (TEX0.CBP + p, 4 p for PSMT8)."""

    def test_ids_and_palettes(self):
        def tex0(psm, cbp):
            return psm << 20 | cbp << 37
        descs = [dict(tex0=tex0(0x14, 100 + k), w=2, h=1) for k in range(16)]
        descs[14]['tex0'] = tex0(0x13, 500)                            # sprite 15: PSMT8, palette p at CBP + 4 p
        fake = types.SimpleNamespace(
            parse=lambda d: dict(groups=[], descs=descs), GSMem=lambda: None, apply_upload=None,
            tex0_fields=S.a2_gstx.tex0_fields,
            decode_texture=lambda g, tx, w, h: np.full((h, w, 4), tx['cbp'] & 0xff, np.uint8))
        real, S.a2_gstx = S.a2_gstx, fake
        try:
            g, info = S.fx_pack_gltf(b'')
        finally:
            S.a2_gstx = real
        ex = g.j['nodes'][0]['extras']['sc3_fx_pack']
        self.assertEqual(sorted(map(int, ex['sprites'])), list(range(1, 17)))
        self.assertEqual(sorted(ex['palettes']), ['14', '15', '16'])
        self.assertEqual(info, dict(sprites=16, palettes=3))
        j, binc = G.read_glb(g.glb())                                  # no binary data: no buffer, no BIN chunk (Godot rejects
        self.assertEqual((binc, 'buffers' in j), (b'', False))         # an empty buffer)
        px = lambda b: int(png_rgba(b)[0, 0, 0])  # noqa: E731
        self.assertEqual(px(ex['sprites']['14']), 113)                 # descriptor 13
        self.assertEqual([px(b) for b in ex['palettes']['14']], [113 + p for p in range(S.FX_PALETTES)])
        self.assertEqual([px(b) for b in ex['palettes']['15']][:3], [500 & 0xff, 504 & 0xff, 508 & 0xff])

    def test_no_palettes(self):
        descs = [dict(tex0=0x14 << 20 | (100 + k) << 37, w=2, h=1) for k in range(15)]
        fake = types.SimpleNamespace(
            parse=lambda d: dict(groups=[], descs=descs), GSMem=lambda: None, apply_upload=None,
            tex0_fields=S.a2_gstx.tex0_fields, decode_texture=lambda g, tx, w, h: np.zeros((h, w, 4), np.uint8))
        real, S.a2_gstx = S.a2_gstx, fake
        try:
            g, info = S.fx_pack_gltf(b'', palette_sprites=())
        finally:
            S.a2_gstx = real
        self.assertEqual(info, dict(sprites=15, palettes=0))

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to validate the real files')
    def test_real_glare_sprites(self):
        # a2/0006 (the set 0x42ef80): the flash star is the set's sprite 0 (id 1), the glare strip's oval sprite 1 (id 2)
        with open(os.path.join(os.environ['SC3_A2_DIR'], '0006.bin'), 'rb') as f:
            g, info = S.fx_pack_gltf(f.read(), palette_sprites=())
        self.assertEqual(info, dict(sprites=15, palettes=0))
        ex = g.j['nodes'][0]['extras']['sc3_fx_pack']
        star, oval = png_rgba(ex['sprites']['1']), png_rgba(ex['sprites']['2'])
        self.assertEqual((star.shape, oval.shape), ((64, 64, 4), (64, 64, 4)))
        self.assertGreater(int(oval[32, 32, 3]), 200)                  # bright in the middle, clear at the corners
        self.assertEqual((int(oval[0, 0, 3]), int(star[2, 2, 3])), (0, 0))
        self.assertGreater(int(star[32, 32, 0]), 240)                  # the star: white in the middle, its rays grey to the rim
        self.assertGreater(int(star[32, 2, 0]), int(star[10, 10, 0]))

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to validate the real files')
    def test_real_trail_sprites(self):
        with open(os.path.join(os.environ['SC3_A2_DIR'], '0000.bin'), 'rb') as f:
            g, info = S.fx_pack_gltf(f.read())
        self.assertEqual(info, dict(sprites=48, palettes=4))
        ex = g.j['nodes'][0]['extras']['sc3_fx_pack']
        im = png_rgba
        disc = im(ex['palettes']['14'][0])
        self.assertEqual(disc.shape, (128, 128, 4))
        self.assertTrue((disc[64, 64, :3] < 40).all())                # the centre dot and the notch at the top are dark
        self.assertTrue((disc[4, 64, :3] < 60).all())
        self.assertGreater(int(disc[64, 20, 0]), 200)                  # palette 0 (Mitsurugi): a pale red disc
        self.assertGreater(int(im(ex['palettes']['14'][8])[64, 20, 2]), int(im(ex['palettes']['14'][8])[64, 20, 0]))  # 8: blue


class SelectTests(unittest.TestCase):
    """select_ui_gltf / select_motions_gltf on the real a2/0037 (docs/04 2.2.2 "The select's resources")."""

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to validate the real files')
    def test_real_select_bundle(self):
        with open(os.path.join(os.environ['SC3_A2_DIR'], '0037.bin'), 'rb') as f:
            bundle = f.read()
        g, info = S.select_ui_gltf(bundle)
        self.assertEqual(info, dict(chrface=74, stgthum=35, two_d=5, moya=1, chrpos=85))
        sel = g.j['nodes'][0]['extras']['sc3_select']
        self.assertEqual(sel['chrpos'][36], [36, -6, 0, 4, 0, 0, 4])          # Zasalamel: the captured preview (-0.31, 0, 1.31)
        self.assertEqual([r[0] for r in sel['chrpos']], list(range(85)))
        self.assertEqual(png_rgba(sel['moya'][0]).shape, (512, 512, 4))      # the 8 x 8 smoke sheet
        self.assertEqual(png_rgba(sel['chrface'][14]).shape[:2], (46, 58))   # the first face
        self.assertEqual(png_rgba(sel['chrface'][4]).shape[:2], (50, 58))    # the P1 cursor frame (drawn 29 x 25)

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR') and os.environ.get('SC3_A5_DIR'), 'set SC3_A2_DIR and SC3_A5_DIR')
    def test_real_select_motions(self):
        with open(os.path.join(os.environ['SC3_A2_DIR'], '0037.bin'), 'rb') as f:
            bundle = f.read()
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            char = f.read()
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0000.bin'), 'rb') as f:
            common = f.read()
        g, st = S.select_motions_gltf(bundle, char, common)
        kh11 = g.j['nodes'][g.j['scenes'][0]['nodes'][0]]['extras']['sc3_kh11']
        self.assertEqual(base64.b64decode(kh11['table']), split(common)[0])   # the common set's KH11, the previews' table
        frames = kh11['frames']
        self.assertEqual(len(frames), 223)                                   # the pack's clip count
        self.assertEqual(st['clips'], sum(1 for n in frames if n))
        self.assertEqual(len(g.j['animations']), st['clips'])


class EndingTests(unittest.TestCase):
    """ending_gltf on the real a3 scenes 0x4b / 0x4c (docs/03 2.4.1 "The ending")."""

    @unittest.skipUnless(os.environ.get('SC3_A3_DIR') and os.environ.get('SC3_A5_DIR'), 'set SC3_A3_DIR and SC3_A5_DIR')
    def test_real_ending_scenes(self):
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            char = f.read()
        for scene, clips in ((0x4b, (2, 3)), (0x4c, (3, 4))):          # the pack's two clips: the slots the fighters' motions 0x1162 / 0x1163 play
            with open(os.path.join(os.environ['SC3_A3_DIR'], '%04d.bin' % scene), 'rb') as f:
                a3 = f.read()
            g, st = S.ending_gltf(a3, char)
            ev = g.j['nodes'][g.j['scenes'][0]['nodes'][0]]['extras']['sc3_event']
            ch = split(a3)
            self.assertEqual(base64.b64decode(ev['script']), ch[0])
            self.assertEqual(base64.b64decode(ev['script'])[:4], bytes([0x87, 0x45, 0x56, 0x74]))
            self.assertEqual(len(ev['cameras']), 16)
            self.assertEqual(base64.b64decode(ev['cameras'][0]), ch[2])
            self.assertEqual(sorted(g.j['animations'][k]['name'] for k in range(len(g.j['animations']))),
                             ['clip_%03d' % c for c in clips])
            self.assertEqual([i for i, n in enumerate(ev['frames']) if n], list(clips))
            self.assertEqual(st['clips'], 2)

    @unittest.skipUnless(os.environ.get('SC3_A3_DIR') and os.environ.get('SC3_A5_DIR'), 'set SC3_A3_DIR and SC3_A5_DIR')
    def test_real_exhibition_scenes(self):
        # the martial-arts demos (formats/a3-scene-package.md 3.3): 0xa1's eight clips, Kilik's 3 / 4 / 5 / 9 and Xianghua's 7 / 8 / 6 / 10
        # in pairs of equal length, 0xa0's four (Lizardman's); one camera track each
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            char = f.read()
        for scene, frames in ((0xa0, {0: 1230, 1: 500, 2: 610, 3: 120}),
                              (0xa1, {3: 423, 4: 388, 5: 260, 6: 260, 7: 423, 8: 388, 9: 280, 10: 280})):
            with open(os.path.join(os.environ['SC3_A3_DIR'], '%04d.bin' % scene), 'rb') as f:
                a3 = f.read()
            g, st = S.ending_gltf(a3, char)
            ev = g.j['nodes'][g.j['scenes'][0]['nodes'][0]]['extras']['sc3_event']
            self.assertEqual(base64.b64decode(ev['script'])[:4], bytes([0x87, 0x45, 0x56, 0x74]))
            self.assertEqual({i: n for i, n in enumerate(ev['frames']) if n}, frames)
            self.assertEqual((st['clips'], st['cameras']), (len(frames), 1))


class StaffRollTests(unittest.TestCase):
    """staff_gltf (docs/03 2.4 "The staff roll")."""

    def test_the_script_is_carried_whole(self):
        script = bytes([0x0d, 0, 6, 0, 1, 0, 0, 0, 4, 0])
        g, info = S.staff_gltf(script)
        self.assertEqual(info, dict(script=10, logos=0, pictures=0))
        st = g.j['nodes'][0]['extras']['sc3_staff']
        self.assertEqual((base64.b64decode(st['script']), st['logos'], st['pictures']), (script, [], {}))

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to validate the real files')
    def test_real_staff_roll(self):
        a2 = os.environ['SC3_A2_DIR']

        def rd(n):
            with open(os.path.join(a2, '%04d.bin' % n), 'rb') as f:
                return f.read()

        g, info = S.staff_gltf(rd(303), rd(304), {s: rd(s) for s in range(305, 317)})
        self.assertEqual(info, dict(script=5752, logos=8, pictures=12))
        st = g.j['nodes'][0]['extras']['sc3_staff']
        self.assertEqual(sorted(st['pictures'], key=int), [str(s) for s in range(305, 317)])
        self.assertEqual(png_rgba(st['pictures']['305']).shape[:2], (448, 640))
        self.assertEqual(png_rgba(st['logos'][0]).shape[:2], (48, 352))           # the namco logo, the script's kind 0x10 value 0
        self.assertEqual(base64.b64decode(st['script'])[:6], bytes([0x0d, 0, 6, 0, 1, 0]))


class HudTests(unittest.TestCase):
    """hud_gltf / screens_gltf (docs/05 4.4, docs/03 2.2)."""

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to validate the real files')
    def test_real_hud_and_screens(self):
        a2 = os.environ['SC3_A2_DIR']
        with open(os.path.join(a2, '0005.bin'), 'rb') as f:
            g, info = S.hud_gltf(f.read())
        self.assertEqual(info, dict(textures=19))
        tex = g.j['nodes'][0]['extras']['sc3_hud']['textures']
        self.assertEqual(png_rgba(tex[0]).shape[:2], (32, 384))             # the bar frame
        self.assertEqual(png_rgba(tex[1]).shape[:2], (64, 56))              # the crescent end and the life fill's strips
        self.assertEqual(png_rgba(tex[18]).shape[:2], (16, 16))             # the white dot
        wp = base64.b64decode(g.j['nodes'][0]['extras']['sc3_weapon_effects'])   # chunk 4: the weapon effect data (docs/09 4)
        self.assertEqual((wp[:4], len(wp), int.from_bytes(wp[0xe + 2 * 0x30:0x10 + 2 * 0x30], 'little')), (b'WP10', 2560, 1476))
        images = {}
        for s in (0x2e, 0x30, 0x60, 0x35, 0x47, 0x48):
            with open(os.path.join(a2, '%04d.bin' % s), 'rb') as f:
                images[s] = f.read()
        g, info = S.screens_gltf(images)
        self.assertEqual(info, dict(screens=6))
        scr = g.j['nodes'][0]['extras']['sc3_screens']
        self.assertEqual(sorted(scr), ['46', '48', '53', '71', '72', '96'])
        self.assertEqual(png_rgba(scr['48']).shape[:2], (448, 640))
        self.assertEqual(png_rgba(scr['53']).shape[:2], (448, 640))          # the battle load's VS picture
        with open(os.path.join(a2, '0022.bin'), 'rb') as f:                # the mode select's sheet: 10 sprites (FUN_00292fa8)
            g, info = S.screens_gltf({}, sheets={0x16: f.read()})
        sheet = g.j['nodes'][0]['extras']['sc3_sheets']['22']
        self.assertEqual((info['sheets'], png_rgba(sheet[0]).shape[:2], png_rgba(sheet[2]).shape[:2]), ({'22': 10}, (448, 128), (256, 256)))
        with open(os.path.join(a2, '0118.bin'), 'rb') as f:                # the ranking screen's: chunk 0 of a container (FUN_00285ac8)
            g, info = S.screens_gltf({}, sheets={0x76: f.read()})
        sheet = g.j['nodes'][0]['extras']['sc3_sheets']['118']
        self.assertEqual((info['sheets'], png_rgba(sheet[0]).shape[:2], png_rgba(sheet[0x3d]).shape[:2]), ({'118': 65}, (64, 128), (128, 640)))
        with open(os.path.join(a2, '0030.bin'), 'rb') as f:                # Legend's name entry: 6 sprites (FUN_002b3748)
            g, info = S.screens_gltf({}, sheets={0x1e: f.read()})
        sheet = g.j['nodes'][0]['extras']['sc3_sheets']['30']
        self.assertEqual((info['sheets'], [png_rgba(t).shape[:2] for t in sheet]),
                         ({'30': 6}, [(448, 640), (96, 640), (16, 16), (42, 42), (32, 176), (69, 176)]))
        with open(os.path.join(a2, '0003.bin'), 'rb') as f:                # the VS set-up's light table: 12 lights
            g, info = S.screens_gltf({}, f.read())
        self.assertEqual(info, dict(screens=0, lights=12))

    def test_screens_carry_the_vs_light_table(self):
        # FUN_001ea6a8(1): the VS set-up's light table a2/0003, a bare table (u8 count, u8 2, 0x1680 bytes) as a stage's chunk 2
        table = bytes([3, 2]) + bytes(0x1680 - 2)
        g, info = S.screens_gltf({}, table)
        self.assertEqual(info, dict(screens=0, lights=3))
        self.assertEqual(base64.b64decode(g.j['nodes'][0]['extras']['sc3_lights']['table']), table)
        g, info = S.screens_gltf({})
        self.assertNotIn('sc3_lights', g.j['nodes'][0]['extras'])
        with self.assertRaises(ValueError):
            S.screens_gltf({}, bytes([3, 1]) + bytes(0x100))


class WeaponScaleTests(unittest.TestCase):
    def test_scale_from_the_hip_bone(self):
        # the engine scales buki_1..9 by x of the slot-13 translation / 0.16 (FUN_001c4a48; Setsuka 1.0476 in RAM)
        bone = dict(valid=True, index=13, kind=0, t=(0.16761600971221924, 0.0, -0.10476))
        self.assertAlmostEqual(a5.weapon_scale(types.SimpleNamespace(bones=[bone])), 1.0476, places=6)
        self.assertEqual(a5.weapon_scale(types.SimpleNamespace(bones=[dict(bone, index=12)])), 1.0)


class ResultsUiTests(unittest.TestCase):
    """exe_pack / results_ui_gltf: the executable's results sprite pack (B03 0x469560, docs/03 2.4 "RankKarm")."""

    def test_exe_pack_takes_the_trailer_length(self):
        img = bytearray(0x200)
        o = 0x40
        struct.pack_into('<II', img, o, 0x00040403, 1)
        struct.pack_into('<4I', img, o + 8, 0x60, 0x80, 0x90, 0xa0)       # offD 0xa0: the pack is 0xa8 bytes
        pack = S.exe_pack(bytes(img), S.EXE_BASE + o)
        self.assertEqual(len(pack), 0xa8)
        with self.assertRaises(ValueError):                                # no pack's magic there
            S.exe_pack(bytes(img), S.EXE_BASE)
        struct.pack_into('<I', img, o + 0x14, 0x1000)                      # the trailer past the image
        with self.assertRaises(ValueError):
            S.exe_pack(bytes(img), S.EXE_BASE + o)

    @unittest.skipUnless(os.environ.get('SC3_B03_IMAGE'), 'SC3_B03_IMAGE not set')
    def test_real_results_pack(self):
        # eight sprites: 0 the diagram's diamond, 1 the arrow, 2 the crown, 3 the name entry's frame, 4 .. 7 the medals
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            g, info = S.results_ui_gltf(f.read())
        self.assertEqual(info, dict(sprites=8))
        sp = g.j['nodes'][0]['extras']['sc3_results']
        self.assertEqual([png_rgba(s).shape[:2] for s in sp], [(256, 256), (32, 32), (32, 32), (128, 128)] + [(64, 32)] * 4)


class ExtraPassTests(unittest.TestCase):
    """Regression: the env passes were the draws of w0 0x0089080b only, so the 13 fog-less ones (0x0489080b: op 0x0b mode bit 2,
    op 1 arg bit 0x80, program 9) of 9 weapons were exported as lit materials and drawn by FighterLight as program 1."""

    def test_program_3_with_or_without_the_fog(self):
        def entry(w0, arg):
            return dict(w0=w0, w8=0x0401 | arg << 16)
        self.assertTrue(a5.is_extra_pass(entry(0x0089080b, 0x03)))
        self.assertTrue(a5.is_extra_pass(entry(0x0489080b, 0x83)))       # program 9
        self.assertTrue(a5.is_extra_pass(entry(0x0089080b, 0x43)))       # the skinned set B
        self.assertTrue(a5.is_extra_pass(entry(0x0089080b, 0x63)))       # set B, back faces culled
        for w0, arg in ((0x0087080b, 0x02), (0x0487080b, 0x82), (0x0083080b, 0x01), (0x0081080b, 0x00)):
            self.assertFalse(a5.is_extra_pass(entry(w0, arg)), hex(arg))
        self.assertFalse(a5.is_extra_pass(dict(w0=0x0089080b, w8=0x00030405)))   # no op 1 (program_arg 0)


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class EnvPassTests(unittest.TestCase):
    def test_fighter_export_is_deterministic(self):
        # regression: the env materials were created in set order, so two exports of one fighter differed (golden hashes broke)
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            data = f.read()
        self.assertEqual(S.fighter_gltf(data)[0].glb(), S.fighter_gltf(data)[0].glb())

    def test_extra_pass_is_an_env_map_over_the_pass_before(self):
        # model.md 2.2: the 0x0089080b draws are exported with their own geometry, an additive env material and C = Ad over the
        # texture of the draw before them (0008: armour plates, ring); TEXCOORD_1 = (1, 0) carries the env vector's length
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            g, info = S.fighter_gltf(f.read())
        env = g.j['nodes'][0]['extras']['sc3_env']
        self.assertEqual(info['env_passes'], len(env))
        self.assertTrue(env and all(e['add'] and e['dest_alpha'] and e['scale'] == [1.0, 1.0] for e in env))
        names = {m['name'] for m in g.j['materials']}
        self.assertTrue(all(e['material'] in names and e['base'] in names for e in env))
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            m = a5.Model(split(f.read())[0])
        keys = S.env_keys(m)
        for i, d in enumerate(m.draws):
            if a5.is_extra_pass(d['entry']):
                prev = max(j for j in range(i) if not a5.is_extra_pass(m.draws[j]['entry']))
                self.assertEqual(keys[i][2], m.texture_index(m.draws[prev]['entry']))
                # the pass's own micro-program: culled by the run-time table's bit 31 (model.md 2.2 "Back-face culling")
                self.assertEqual(keys[i][4], a5.culled_program(a5.program_arg(d['entry'])))
        by_name = {e['material']: e for e in env}
        for key in set(k for k in keys.values() if isinstance(k, tuple)):
            name = 'fighter_env_%x_%s%s%s' % (key[1], 'none' if key[2] is None else '%x' % key[2], '_c' if key[4] else '',
                                              '_s%d' % key[5] if key[5] else '')
            self.assertEqual((by_name[name]['culled'], by_name[name]['section']), (key[4], key[5]))

    def test_draw_sections_reach_the_materials(self):
        # model.md 2.2 "Draw sections" (save state 750): Rock's face textures are blended in section 0, his fur's in section 1;
        # extras.sc3_light carries each material's section for remake/engine/fighter_light.gd
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0050.bin'), 'rb') as f:
            g, _info = S.fighter_gltf(f.read())
        lit = g.j['nodes'][0]['extras']['sc3_light']['materials']
        self.assertEqual({lit[n]['section'] for n in ('body_tex_2010', 'body_tex_2110')}, {0})
        self.assertEqual({lit[n]['section'] for n in ('body_tex_2490', 'body_tex_2410', 'body_tex_2290')}, {1})
        self.assertTrue(all(op['section'] in (0, 1) for op in lit.values()))
        self.assertTrue(all(e['section'] == 0 for e in g.j['nodes'][0]['extras']['sc3_env']))

    def test_night_terror_env_is_a_multiply(self):
        # model.md 2.2 "The env pass's blend": Night Terror's 14 env passes (descriptor 0x1c90, ALPHA_1 0x89) scale the frame by
        # their texture's alpha (0x6d .. 0xfd: As 0.85 .. 1.98).  Regression: exported as Cs x Ad + Cd, they drew his armour white.
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0176.bin'), 'rb') as f:
            g, _info = S.fighter_gltf(f.read())
        env = g.j['nodes'][0]['extras']['sc3_env']
        self.assertEqual(len(env), 14)
        self.assertTrue(all(e['mul'] and not e['add'] and not e['plus_cs'] and not e['dest_alpha'] and e['base'] is None
                            and e['alpha_scale'] == S.WIDE_ALPHA_SCALE for e in env))
        mats = {m['name']: m for m in g.j['materials']}
        imgs = {j['pbrMetallicRoughness']['baseColorTexture']['index'] for j in (mats[e['material']] for e in env)}
        self.assertEqual({g.j['images'][g.j['textures'][i]['source']]['name'] for i in imgs}, {'body_tex_1c90_env'})


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class HandIKTests(unittest.TestCase):
    def test_hand_ik_inputs(self):
        # animation.md 4: the fighter size and the weapon's kind-1 count (Mitsurugi 2: no IK; Xianghua 1), the clip targets in metres
        rd = lambda n: pathlib.Path(os.path.join(os.environ['SC3_A5_DIR'], '%04d.bin' % n)).read_bytes()  # noqa: E731
        for slot, mode, size in ((8, 2, 1.0), (74, 1, 0.9215)):
            ch = split(rd(slot))
            self.assertEqual(a5.ik_mode(S.weapon_model(ch)), mode)
            self.assertAlmostEqual(a5.body_scale(a5.Model(ch[0])), size, places=4)
        pack = split(rd(608))[1]
        pk = a5.parse_motion_pack(pack)
        cl = a5.Clip(pack[pk['offsets'][0]:pk['ends'][0]])
        ik = S.clip_ik_targets(cl)
        assert ik is not None
        r = np.frombuffer(base64.b64decode(ik['r']), '<f4').reshape(-1, 3)
        np.testing.assert_allclose(r[0], (0.093, 0.267, 0.426), atol=1e-6)
        self.assertEqual((ik['step'], len(r)), (2 if cl.flags & 4 else 4 if cl.flags & 8 else 1, cl.nstored))


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class WeaponScaleFighterTests(unittest.TestCase):
    def test_mount_carries_the_scale_of_the_captures(self):
        # regression: the remake drew weapons at scale 1 (Raphael's rapier is 1.03 in RAM, Setsuka's weapon 1.0476)
        for slot, want in (('0119', 1.03), ('0147', 1.0476), ('0008', 1.0)):
            with open(os.path.join(os.environ['SC3_A5_DIR'], slot + '.bin'), 'rb') as f:
                g, info = S.fighter_gltf(f.read())
            j, _ = G.read_glb(g.glb())
            self.assertAlmostEqual(info['weapon_scale'], want, places=5)
            mount = next(n for n in j['nodes'] if n['name'] == 'fighter')['extras']['sc3_mount']
            self.assertAlmostEqual(mount['scale'], want, places=5)


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class WeaponFileTests(unittest.TestCase):
    """The weapon files (weapon_gltf, WEAP slot 368 + 8 r + j): Mitsurugi's two kind-1 bones, Raphael's skinned blade on
    KEN1__SWING, Xianghua's springs (KEN_YURE1 + the BONBON chain), a rigid part on a spring, Ivy's chain, Voldo's mechanisms."""

    @staticmethod
    def weapon(slot):
        with open(os.path.join(os.environ['SC3_A5_DIR'], '%04d.bin' % slot), 'rb') as f:
            g, info = S.weapon_gltf(f.read())
        j, b = G.read_glb(g.glb())
        return g, j, b, next(n for n in j['nodes'] if 'extras' in n)['extras']['sc3_weapon'], info

    def test_fog_less_env_passes(self):
        # the env passes of program 9 (w0 0x0489080b) are env passes, not lit materials (ExtraPassTests)
        _, j, _, wx, _ = self.weapon(384)
        self.assertTrue(wx['env'])
        self.assertTrue(all(op['program'] % 6 != 3 for op in wx['light'].values()), wx['light'])
        self.assertNotIn('weapon_tex_c90__add', wx['light'])

    def test_kind_1_bones_are_the_roots(self):
        _, j, _, wx, info = self.weapon(368)                       # Mitsurugi's katana and scabbard
        self.assertEqual([(b['name'], b['slot'], b['parent']) for b in wx['bones']], [('buki_1', 21, -1), ('buki_2', 22, -1)])
        self.assertEqual((wx['ik_mode'], info['bones']), (2, 2))
        self.assertEqual(wx['rigid'], {'weapon_buki_1': 'buki_1', 'weapon_buki_2': 'buki_2'})
        nodes = j['nodes']
        for nm in ('buki_1', 'buki_2'):                             # the rigid part hangs below the bone that draws it
            k = next(i for i, n in enumerate(nodes) if n['name'] == nm)
            self.assertIn('weapon_' + nm, {nodes[c]['name'] for c in nodes[k].get('children', [])})
            self.assertIn(k, j['skins'][0]['joints'])
        self.assertNotIn('skinned', wx)
        self.assertTrue(wx['sound'].startswith('se_') and wx['hit_shapes'])

    def test_night_terrors_wings_are_skinned_in_their_own_pose(self):
        # regression: the wings (0592) are skinned in a bent pose the bone table does not hold; exported in the table's they
        # hung as crumpled sheets.  The nodes keep the table's rest, the skin binds hold the recovered pose
        g, j, b, wx, info = self.weapon(592)
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0592.bin'), 'rb') as f:
            w = a5.Model(split(f.read())[0])
        rests = node_worlds(j)
        table = a5.bind_world(w.bones)
        for bn in w.bones:
            np.testing.assert_allclose(rests[bn['name']], table[bn['i']], atol=1e-6)
        local = {}
        for k, nm in enumerate(('buki_3', 'buki_4', 'buki_6', 'buki_7')):
            M = np.eye(4)
            M[:3, :3] = a5.euler_turns([0.03 * k, -0.05, 0.1])
            M[:3, 3] = next(n for n in j['nodes'] if n['name'] == nm)['translation']
            local[nm] = M
        worlds = node_worlds(j, local)
        ref = w.posed_mesh([worlds[bn['name']] if bn['valid'] else None for bn in w.bones])['pos']
        node = next(n for n in j['nodes'] if n['name'] == wx['skinned'])
        out = skinned_vertices(j, b, node, worlds)
        # the strips' weightless stitching vertices (p = 0, w a denormal) are in no triangle
        used, base = [], 0
        for p in j['meshes'][node['mesh']]['primitives']:
            used += list(base + np.unique(G.accessor_array(j, b, p['indices'])))
            base += j['accessors'][p['attributes']['POSITION']]['count']
        weightless = sum(sum(x[1] for x in v['parts']) < 1e-6 for d in w.draws for pk in d['skinned'] for v in pk['verts'])
        self.assertEqual((len(out), len(out) - len(used)), (len(ref), weightless))
        self.assertLess(np.linalg.norm(out[used][:, None] - ref[None], axis=2).min(1).max(), 1e-5)

    def test_skinned_weapon_reproduces_the_game_formula(self):
        # regression: skinned weapon packets were dropped, so 42 fighters (Raphael among them) had no weapon at all.  The file's
        # bones are in the weapon's own bind pose; the runtime moves the kind-1 roots to the hand, the skin follows the bones
        g, j, b, wx, info = self.weapon(513)                       # Raphael costume B (0119): skinned blade + KEN1__SWING
        node = next(n for n in j['nodes'] if n['name'] == wx['skinned'])
        bend = np.eye(4)                                                 # the spring swung away from its rest
        bend[:3, :3] = a5.euler_turns([0.05, 0.1, -0.15])
        bend[:3, 3] = next(n for n in j['nodes'] if n['name'] == 'KEN1__SWING')['translation']
        worlds = node_worlds(j, {'KEN1__SWING': bend})
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0513.bin'), 'rb') as f:
            w = a5.Model(split(f.read())[0])
        ref = w.posed_mesh([worlds[bn['name']] if bn['valid'] else None for bn in w.bones])['pos']
        out = skinned_vertices(j, b, node, worlds)
        self.assertEqual(len(out), sum(len(pk['verts']) for d in w.draws for pk in d['skinned']))   # the env passes included
        worst = np.linalg.norm(out[:, None] - ref[None], axis=2).min(1).max()
        self.assertLess(worst, 1e-5)
        self.assertEqual(info['springs'], 1)
        self.assertEqual(wx['ik_mode'], 1)

    def test_weapon_springs_resolve_by_name(self):
        _, j, _, wx, info = self.weapon(456)                       # Xianghua's (0074)
        ws = wx['swing']['springs']
        self.assertTrue(all(s['weapon'] for s in ws))
        self.assertEqual([s['name'] for s in ws], ['KEN_YURE1__SWING', 'BONBON1__SWING', 'BONBON2__SWING', 'BONBON3__SWING',
                                                   'BONBON4__SWING'])
        self.assertEqual([s['parent'] for s in ws], ['buki_1', 'buki_1', 'BONBON1__SWING', 'BONBON2__SWING', 'BONBON3__SWING'])
        by_name = {b['name']: b for b in wx['bones']}
        self.assertEqual([s['bone'] for s in ws], [by_name[s['name']]['i'] for s in ws])          # WEAP bone indices
        self.assertEqual([s['parent_bone'] for s in ws[:2]], [by_name['buki_1']['i']] * 2)
        self.assertEqual([s['parent_bone'] for s in ws[2:]], [s['bone'] for s in ws[1:4]])
        order = [b['i'] for b in wx['bones']]
        self.assertTrue(all(b['parent'] < 0 or order.index(b['parent']) < k for k, b in enumerate(wx['bones'])))   # parents first
        nodes = j['nodes']
        idx = {n['name']: k for k, n in enumerate(nodes)}
        for s in ws:
            self.assertIn(idx[s['name']], nodes[idx[s['parent']]]['children'])
            self.assertIn(idx[s['name']], j['skins'][0]['joints'])
        self.assertEqual(info['springs'], 5)

    def test_spring_geometry_rides_on_the_spring_node(self):
        _, j, _, wx, _ = self.weapon(425)                          # 0051
        nodes = j['nodes']
        spring = next(n for n in nodes if n['name'] == 'KEN_YURE1__SWING')
        self.assertIn('weapon_KEN_YURE1__SWING', {nodes[c]['name'] for c in spring.get('children', [])})
        self.assertEqual(wx['rigid']['weapon_KEN_YURE1__SWING'], 'KEN_YURE1__SWING')

    def test_hit_shapes_are_the_weapons_chunk_1(self):
        # FUN_001b8600 builds the hit detection's list +0x210 from WEAP chunk 1 (model.md 7.1): Mina's weapon 0376 has the 31 shapes
        # of the motion_world2.json list, through the terminator
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0376.bin'), 'rb') as f:
            w1 = bytes(split(f.read())[1])
        _, _, _, wx, _ = self.weapon(376)
        raw = base64.b64decode(wx['hit_shapes'])
        self.assertEqual(raw, w1[:len(raw)])
        self.assertEqual(struct.unpack_from('<h', raw, len(raw) - 4)[0], -1)
        self.assertEqual(len(a5.hitbones(raw)), 31)

    def test_chained_weapon_joints(self):
        # Ivy's sword-whip (0440): the nine kind-1 joints for the chain springs of remake/engine/swing.gd (model.md 5.6)
        _, _, _, wx, _ = self.weapon(440)
        joints = wx['swing']['joints']
        self.assertEqual([b['slot'] for b in wx['bones'] if 'slot' in b], list(range(21, 30)))
        self.assertEqual([x['bone'] for x in joints], [b['i'] for b in wx['bones'] if 'slot' in b])
        self.assertEqual((joints[0]['parent_bone'], joints[1]['parent'], joints[1]['parent_bone']), (0xff, 'buki_1', joints[0]['bone']))
        self.assertAlmostEqual(joints[1]['t'][0], 0.19, places=2)
        self.assertEqual(wx['ik_mode'], 9)

    def test_weapon_mechanisms_ride_on_the_root_node(self):
        # Voldo's katars (weapon 0400): two spins and four scissors for remake/engine/weapon_mech.gd (model.md 5.8)
        _, _, _, wx, _ = self.weapon(400)
        mech = wx['mech']
        self.assertEqual(sorted((m['bone'], m['kind'], m['side']) for m in mech)[:3],
                         [('HA1__SPIN_', 19, 0), ('HA1l__SCISSOR_Y20', 20, 0), ('HA1r__SCISSOR_Y20', 20, 0)])
        self.assertEqual(sum(m['kind'] == 20 for m in mech), 4)
        self.assertEqual(next(m for m in mech if m['bone'] == 'HA2__SPIN_')['parent'], 'buki_2')
        g = wx['glare']                                            # two sets on joints 21 / 22 through scissor, spin, spin, scissor
        self.assertEqual([(r['type'], r['bone'], [p['bone'] for p in r['parts']]) for r in g],
                         [(3, 'buki_1', ['HA1r__SCISSOR_Y20', 'HA1__SPIN_', 'HA1__SPIN_', 'HA1l__SCISSOR_Y20']),
                          (3, 'buki_2', ['HA2r__SCISSOR_Y20', 'HA2__SPIN_', 'HA2__SPIN_', 'HA2l__SCISSOR_Y20'])])

    def test_glare_records(self):
        # WEAP chunk 2 (model.md 5.10): Mitsurugi's katana (0368) one strip of 11 points along buki_1's x; Cervantes' 0496 a
        # type-1 pair on buki_1 and a strip on buki_2; 0370 none
        _, _, _, wx, _ = self.weapon(368)
        (r,) = wx['glare']
        p = r['part']
        self.assertEqual((r['type'], p['bone'], p['segments'], p['speed'], len(p['points'])), (0, 'buki_1', 7, 3.0, 11))
        self.assertTrue(all(0.1 < q[0] < 1.0 and 0.0 < q[3] < 0.1 for q in p['points']))
        _, _, _, wx, _ = self.weapon(496)
        self.assertEqual([(r['type'], [q['bone'] for q in r['parts']] if r['type'] == 1 else r['part']['bone']) for r in wx['glare']],
                         [(1, ['buki_1', 'buki_1']), (0, 'buki_2')])
        _, _, _, wx, _ = self.weapon(370)                          # a record count of 0
        self.assertNotIn('glare', wx)

    def test_every_weapon_exports_deterministically(self):
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0512.bin'), 'rb') as f:
            data = f.read()
        self.assertEqual(S.weapon_gltf(data)[0].glb(), S.weapon_gltf(data)[0].glb())


def top_over(j, b, x, z):
    """Highest vertex y of every visible triangle whose xz projection covers (x, z); skinned nodes are left out (their file pose is
    replaced by the runtime's skinning: 0102's splash columns stand at the origin with weight 0)."""
    out = []
    root = j['nodes'][j['scenes'][0]['nodes'][0]]
    skinned = {n['name'] for n in root.get('extras', {}).get('sc3_stage_anim', {}).get('nodes', []) if 'skin' in n}
    skip = {n['mesh'] for n in j['nodes'] if n.get('name') in skinned and 'mesh' in n}
    for mi, mesh in enumerate(j['meshes']):
        if mesh['name'] == 'collision' or mi in skip:
            continue
        for pr in mesh['primitives']:
            P = G.accessor_array(j, b, pr['attributes']['POSITION'])
            T = P[G.accessor_array(j, b, pr['indices']).reshape(-1, 3)]
            e = [(T[:, (k + 1) % 3, 0] - T[:, k, 0]) * (z - T[:, k, 2]) - (T[:, (k + 1) % 3, 2] - T[:, k, 2]) * (x - T[:, k, 0])
                 for k in range(3)]
            inside = ((e[0] >= 0) & (e[1] >= 0) & (e[2] >= 0)) | ((e[0] <= 0) & (e[1] <= 0) & (e[2] <= 0))
            out += list(T[inside & (np.abs(e[0] + e[1] + e[2]) > 1e-9), :, 1].max(axis=1))
    return out


@unittest.skipUnless(os.environ.get('SC3_A4_DIR'), 'set SC3_A4_DIR to validate the real files')
class TestTexelAlphas(unittest.TestCase):
    def test_the_real_layers(self):
        # At x 0x80 above 1 under a blend that reads As: the title's env passes (0778), a Cd x As floor layer (0298), a flip-book
        # (0054), an additive one with an env pass (0428)
        want = {'0778': {2, 25, 26}, '0298': {24}, '0054': {20}, '0428': {32, 34, 38}}
        for slot, ks in want.items():
            with open(os.path.join(os.environ['SC3_A4_DIR'], slot + '.bin'), 'rb') as f:
                g, _ = S.stage_gltf(f.read())
            tex = next(n['extras']['sc3_stage_tex'] for n in g.j['nodes'] if 'sc3_stage_tex' in n.get('extras', {}))
            got = {int(m.split('_')[2]): t['scale'] for t in tex['texel_scales'] for m in t['materials']}
            self.assertEqual(got, {k: S.WIDE_ALPHA_SCALE for k in ks}, slot)
            wide = {m for t in tex['texel_scales'] for m in t['materials']}
            # the runtime reads a base's texel as the destination alpha without the scale (StageTex dest_alpha)
            self.assertFalse(wide & {e['base'] for e in tex['env'] if e['dest_alpha']}, slot)


@unittest.skipUnless(os.environ.get('SC3_A4_DIR'), 'set SC3_A4_DIR to validate the real files')
class StageTests(unittest.TestCase):
    def test_stage_0102(self):
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0102.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        self.assertIn('collision-colonly', {n['name'] for n in j['nodes']})
        for i in range(len(j['accessors'])):
            G.accessor_array(j, b, i)
        self.assertEqual(info['draws'], 1124)
        names = {m['name'] for m in j['materials']}
        self.assertIn('stage_tex_15__add', names)                   # spray layer (was an opaque black box)
        self.assertIn('stage_tex_08__add', names)                   # sea glints (animated, frame 0)
        root = j['nodes'][j['scenes'][0]['nodes'][0]]
        wind = root['extras']['sc3_wind']                           # node record type 5 (model.md 5.6)
        self.assertEqual((wind['strength'], wind['period']), (5.0, 5.0))
        np.testing.assert_allclose(wind['dir'], (-0.48508736, -0.17168991, -0.85744554), atol=1e-7)
        # packets are placed by their node matrices (stage-geometry.md 3.2): nothing stands above the deck at the start
        # points (+-1.7, 0) and the centre; unplaced, a gate panel (y up to 2.0) and its studs covered them
        for x in (-1.7, 0.0, 1.7):
            self.assertLess(max(top_over(j, b, x, 0.0)), 0.01, x)
        # one glTF node per drawn draw node, named in the stage-animation extras with its rest matrix
        an = root['extras']['sc3_stage_anim']
        names = {j['nodes'][c]['name'] for c in root['children']}
        self.assertEqual(len(an['nodes']), 159)                # 134 rigid + 12 fire arrows (type 6) + 3 splash pieces (type 5) + 10 sails (springs)
        self.assertTrue({n['name'] for n in an['nodes']} <= names)
        gate = next(n for n in an['nodes'] if abs(n['rest'][13] - 2.032) < 1e-3 and abs(n['rest'][14] + 7.990) < 1e-3)
        self.assertIsNotNone(gate['weight'])
        self.assertEqual(len(base64.b64decode(an['anims'][0]['records'])), 2433)
        self.assertEqual(len(an['programs']), 100)                    # 99 node programs + the instance motion's
        self.assertEqual(an['motions'][0]['pair'], 0x13e0)
        # texture animation (stage-geometry.md 4 / 5): each UV-animated block draws with its own material; the sea glints
        # carry their 32 frames and the counter of their draw tuple (0x14)
        tex = root['extras']['sc3_stage_tex']
        self.assertEqual(len(tex['uv']), 72)                  # 66 blocks and six skinned packets
        self.assertTrue({u['material'] for u in tex['uv']} <= {m['name'] for m in j['materials']})
        fire = next(u for u in tex['uv'] if u['material'].startswith('stage_tex_29_uv'))
        self.assertEqual((fire['mode'], fire['cols'], fire['values'], fire['scale']), (1, 8, [0.0, 32.0, 30.0], [0.125, 0.25]))
        glint = next(fb for fb in tex['flipbooks'] if 'stage_tex_08__add' in fb['materials'])
        self.assertEqual((glint['count'], glint['rate'], glint['frame'], glint['width'], glint['height']), (32, 30.0, 0.0, 32, 32))
        self.assertIn('stage_tex_08_uv1__add', glint['materials'])   # the glint's UV-animated blocks swap frames too
        from PIL import Image
        import io
        self.assertEqual(Image.open(io.BytesIO(base64.b64decode(glint['atlas']))).size, (32, 32 * 32))
        # VU1 lighting (stage-geometry.md 4.2): every stage primitive names its light state in TEXCOORD_1.x; the deck (op 0xb 0x83
        # mode 4: colour 0 + the ambient, colour 1 x the diffuse lights) and the sea (0x81 mode 6: colour 1, no ambient) are there,
        # neither culled (table 0, a5_parse.CULLED_PROGRAMS)
        states = root['extras']['sc3_light']['states']
        self.assertEqual(len(states), 11)                     # three of them the skinned packets' alone (the sails', two more)
        self.assertIn(dict(ambient=[0.0, 0.0, 0.0, 1.0], culled=False, diffuse=[1.0, 1.0, 1.0, 1.0], flags=0x83, mode=4, program=1,
                           spec=None, table=0), states)
        self.assertIn(dict(ambient=[1.0, 1.0, 1.0, 1.0], culled=False, diffuse=None, flags=0x81, mode=6, program=0, spec=None,
                           table=0), states)
        x = set()
        env = {e['material'] for e in tex['env']}                      # the env passes keep their vector length there
        for m in j['meshes']:
            if m['name'] != 'collision':
                for p in m['primitives']:
                    if j['materials'][p['material']]['name'] not in env:
                        x |= set(G.accessor_array(j, b, p['attributes']['TEXCOORD_1'])[:, 0].tolist())
        self.assertTrue(x <= set(range(len(states) + 1)) and len(x) > 1)

    def test_stage_intro_track(self):
        # the stage intro's camera track (a4 slot K + 1) and the panorama's (K + 3) ride on the stage root as they are; without
        # them no keys
        d = os.environ['SC3_A4_DIR']
        with open(os.path.join(d, '0102.bin'), 'rb') as f, open(os.path.join(d, '0103.bin'), 'rb') as t, \
                open(os.path.join(d, '0105.bin'), 'rb') as p:
            stage, track, pan = f.read(), t.read(), p.read()
        for intro, panorama in ((track, pan), (None, None)):
            j, _ = G.read_glb(S.stage_gltf(stage, intro=intro, panorama=panorama)[0].glb())
            ex = j['nodes'][j['scenes'][0]['nodes'][0]]['extras']
            self.assertEqual((ex.get('sc3_intro_track'), ex.get('sc3_panorama_track')),
                             tuple(base64.b64encode(t).decode() if t else None for t in (intro, panorama)))

    def test_stage_0640_env_passes(self):
        # the env passes of VU1 program 3 (stage-geometry.md 4.2): own materials, NORMAL x TEXCOORD_1.x = the env vector, and
        # for C = Ad the material of the pass under them (the sword blades' gloss masks under the glint of descriptor 119)
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0640.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        root = j['nodes'][j['scenes'][0]['nodes'][0]]
        env = root['extras']['sc3_stage_tex']['env']
        names = [m['name'] for m in j['materials']]
        self.assertTrue(env and all(e['material'] in names for e in env))
        self.assertTrue(all(e['dest_alpha'] for e in env))                  # 0640: every env pass is Cs*Ad+Cd
        self.assertIn('stage_tex_32', {e['base'] for e in env if e['material'].startswith('stage_tex_119_env')})
        prims = [p for m in j['meshes'] for p in m['primitives'] if 'material' in p and names[p['material']] == env[0]['material']]
        self.assertTrue(prims and all('TEXCOORD_1' in p['attributes'] for p in prims))
        ln = G.accessor_array(j, b, prims[0]['attributes']['TEXCOORD_1'])[:, 0]
        self.assertTrue((ln > 0).all())

    def test_stage_0216_alpha_tests(self):
        # every alpha-tested descriptor of a stage: an opaque one's material is MASK from 3 / 128 on, a blended one's materials
        # are named in sc3_stage_tex.tests with the threshold 2 (0216: blends and additive layers with texels at 2)
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0216.bin'), 'rb') as f:
            data = f.read()
        st = A.parse_stage(data)
        j, _ = G.read_glb(S.stage_gltf(data)[0].glb())
        root = j['nodes'][j['scenes'][0]['nodes'][0]]
        listed = {n: t['above'] for t in root['extras']['sc3_stage_tex']['tests'] for n in t['materials']}
        want = {}
        for m in j['materials']:
            if m['name'].startswith('stage_tex_'):
                d = st['descs'][int(m['name'][len('stage_tex_'):].split('_')[0])]
                n = A.alpha_write(d['test'])
                if n is not None and n >= 0 and d['blend'][0] != 'opaque':
                    want[m['name']] = n
                self.assertEqual(m.get('alphaCutoff'), 3 / 128 if n == 2 and d['blend'][0] == 'opaque' else None, m['name'])
        self.assertTrue(want)
        self.assertEqual(listed, want)

    def test_stage_node_layers_keep_their_runs(self):
        # regression (2026-12-11): a stage node's batches keyed its draws by material alone, so a layered material drawn again
        # after another one merged into its first run (stage-geometry.md 3.2); 0626's node 94 draws its gloss env passes 18, 19,
        # 18 again, 0054's node 115 two env passes in turn three and two times; each run is a primitive of its own, in order
        d = os.environ['SC3_A4_DIR']
        for stage, node, want in (('0626', 'node_0094', [('stage_tex_56_env18__add', 64), ('stage_tex_55_env19__add', 358),
                                                         ('stage_tex_56_env18__add', 160)]),
                                  ('0054', 'node_0115', [('stage_tex_101_env7__add', 650), ('stage_tex_102_env1__add', 39),
                                                         ('stage_tex_101_env7__add', 430), ('stage_tex_102_env1__add', 26),
                                                         ('stage_tex_101_env7__add', 18)])):
            with open(os.path.join(d, stage + '.bin'), 'rb') as f:
                j, _ = G.read_glb(S.stage_gltf(f.read())[0].glb())
            mesh = j['meshes'][next(n['mesh'] for n in j['nodes'] if n['name'] == node)]
            self.assertEqual([(j['materials'][p['material']]['name'], j['accessors'][p['indices']]['count'] // 3)
                              for p in mesh['primitives']], want, '%s %s' % (stage, node))



    def test_stage_0428_culled_draws(self):
        # model.md 2.2 "Back-face culling": a draw whose micro-program culls (op 1 arg 0x20 / 0x21 / 0xa0 / 0xa1) marks its vertices
        # with TEXCOORD_1.y = 1 for StageShade and keeps the program's triangle order; the other draws carry 0
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0428.bin'), 'rb') as f:
            data = f.read()
        st = A.parse_stage(data, deep=False)
        culled = [dr for dr in st['draws'] if dr['program'] is not None and a5.culled_program(dr['program'])]
        self.assertEqual(len(culled), 175)
        g, info = S.stage_gltf(data)
        j, b = G.read_glb(g.glb())
        flags = collections.Counter()
        for m in j['meshes']:
            for p in m['primitives']:
                if 'TEXCOORD_1' in p['attributes']:
                    flags.update(G.accessor_array(j, b, p['attributes']['TEXCOORD_1'])[:, 1].tolist())
        self.assertEqual(set(flags), {0.0, 1.0})
        meshes = [A.draw_mesh(dr, {q['start']: q for q in st['packets']}) for dr in culled]
        self.assertNotIn(None, meshes)
        n = sum(len(mesh['pos']) for mesh in meshes if mesh is not None)
        self.assertEqual(flags[1.0], n)

    def test_stage_0216_bright_colours(self):
        # vertex colours above 1 (128) survive an importer that clips at 1: a material's are divided by its colour_scales entry
        # (extras.sc3_stage_tex; StageTex.bind); regression: Godot stored 0216's node 11 (1.3, 1.2, 1.1) as (1, 1, 1)
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0216.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        ex = next(n['extras']['sc3_stage_tex'] for n in j['nodes'] if 'sc3_stage_tex' in n.get('extras', {}))
        scales = {e['material']: e['scale'] for e in ex['colour_scales']}
        self.assertTrue(scales and all(1.0 < v <= 2.0 for v in scales.values()))
        top: dict[str, float] = collections.defaultdict(float)
        for m in j['meshes']:
            for p in m['primitives']:
                if 'COLOR_0' in p['attributes']:
                    name = j['materials'][p['material']]['name']
                    top[name] = max(top[name], float(G.accessor_array(j, b, p['attributes']['COLOR_0'])[:, :3].max()))
        self.assertLessEqual(max(v for k, v in top.items() if '_env' not in k), 1.0)
        self.assertTrue(all(abs(top[k] - 1.0) < 1e-6 for k in scales))      # the whole 8-bit range is used
        for m in j['meshes']:                       # whole steps of the import's 8 bits, which drop a fraction (darker by up to a step)
            for p in m['primitives']:
                if 'COLOR_0' in p['attributes'] and j['materials'][p['material']]['name'] in scales:
                    steps = G.accessor_array(j, b, p['attributes']['COLOR_0'])[:, :3].astype(np.float64) * 255
                    np.testing.assert_array_equal(np.floor(steps), np.round(steps))
        node = next(n for n in j['nodes'] if n.get('name') == 'node_0011')
        bright = np.concatenate([G.accessor_array(j, b, p['attributes']['COLOR_0'])[:, :3] * scales.get(
            j['materials'][p['material']]['name'], 1.0) for p in j['meshes'][node['mesh']]['primitives']])
        np.testing.assert_allclose(bright[bright[:, 0].argmax()], (1.3, 1.2, 1.1), atol=0.01)

    def test_stage_0428_bright_alphas(self):
        # vertex alphas above 1 go out divided by their material's `alpha_scales` entry (extras.sc3_stage_tex), 1 itself on a
        # whole step of the import's 8 bits; regression: the export clipped them, 0428's additive light shafts (192 = 1.5) among them
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0428.bin'), 'rb') as f:
            data = f.read()
        j, b = G.read_glb(S.stage_gltf(data)[0].glb())
        ex = next(n['extras']['sc3_stage_tex'] for n in j['nodes'] if 'sc3_stage_tex' in n.get('extras', {}))
        scales = {e['material']: e['scale'] for e in ex['alpha_scales']}
        shafts = {k for k in scales if k.startswith('stage_tex_32_uv')}          # its UV-animated blocks, a material each
        self.assertEqual((set(scales), len(shafts)), (shafts, 12))
        self.assertTrue(all(abs(scales[k] - 1.5) < 1e-6 for k in shafts))
        above = 0
        for m in j['meshes']:
            for p in m['primitives']:
                if 'COLOR_0' in p['attributes']:
                    a = G.accessor_array(j, b, p['attributes']['COLOR_0'])[:, 3].astype(np.float64)
                    self.assertLessEqual(a.max(), 1.0)
                    name = j['materials'][p['material']]['name']
                    if name in scales:
                        np.testing.assert_allclose(a * 255, np.round(a * 255), atol=1e-4)
                    if name in shafts:
                        above += int((a * scales[name] > 1.4).sum())
        self.assertEqual(above, 9936)

    def test_stage_0291_untextured_draws(self):
        # draws without a texture bind take their PRIM (0x4c: untextured, blended): 0291's floor-sized mask (node 0, alpha 0) and the
        # rings of gimmick type 9 get a BLEND material with vertex colours instead of the glTF default (opaque white)
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0291.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        names = [m['name'] for m in j['materials']]
        k = names.index(S.UNTEXTURED_BLEND)
        self.assertEqual(j['materials'][k]['alphaMode'], 'BLEND')
        node0 = next(n for n in j['nodes'] if n.get('name') == 'node_0000')
        prims = j['meshes'][node0['mesh']]['primitives']
        self.assertTrue(prims and all(p.get('material') == k and 'COLOR_0' in p['attributes'] for p in prims))
        self.assertTrue(all('material' in p for m in j['meshes'] if m['name'] != 'collision' for p in m['primitives']))

    def test_stage_0344_lightning(self):
        # the lightning records (types 2 / 23) go out with their three textures and the model tables they index
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0344.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        fx = next(n['extras']['sc3_stage_fx'] for n in j['nodes'] if 'sc3_stage_fx' in n.get('extras', {}))
        bolts = [o for o in fx['objects'] if o['type'] in (2, 23)]
        self.assertEqual(sorted(o['type'] for o in bolts), [2, 23, 23])
        self.assertTrue(all(len(o['textures']) == 3 and min(o['textures']) >= 0 for o in bolts))
        self.assertEqual(fx['model_tables'], dict(words=[0x1434, 0x1448, 0x144c, 0x1450], mats=[0x8f80, 0x8060]))

    def test_stage_0344_smoke_textures_and_surfaces(self):
        # the fighters' smoke (fighter_fx.gd): the wood / metal records (types 34 / 39) with their textures, and one surface
        # class per collision triangle (FUN_001bf720: byte +0xc >> 3), wood and metal floors among them
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0344.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        root = j['nodes'][j['scenes'][0]['nodes'][0]]
        fx = root['extras']['sc3_stage_fx']
        smoke = {o['type']: o['textures'] for o in fx['objects'] if o['type'] in S.FOOTSTEP_TYPES}
        self.assertEqual(sorted(smoke), [34, 39])
        self.assertTrue(all(t and min(t) >= 0 and str(t[0]) in fx['textures'] for t in smoke.values()))
        surf = root['extras']['sc3_surfaces']
        self.assertEqual(len(surf), info['collision_tris'])
        self.assertTrue({0, 2, 7} <= set(surf))
        codes = root['extras']['sc3_break_codes']
        self.assertEqual(len(codes), len(surf))
        self.assertTrue(all(c == -1 or c % 32 == s for c, s in zip(codes, surf)))

    def test_stage_0344_collision_table(self):
        # the raw collision table (chunk 1 up to its payload) for the stage push: the polygons of the table are the
        # collision triangles in order (stage-geometry.md 6)
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0344.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        root = j['nodes'][j['scenes'][0]['nodes'][0]]
        raw = base64.b64decode(root['extras']['sc3_collision_table'])
        c = A.parse_collision(raw)
        self.assertEqual(c['payload'], len(raw))
        self.assertEqual(c['ntri'], info['collision_tris'])

    def test_break_code(self):
        # the hit event's group: surface class, + 32 x the polygon's group word; word 0 = no event (stage-geometry.md 6)
        self.assertEqual(S.break_code(0x3f0ff003, 0xffff0005), 0)
        self.assertEqual(S.break_code(0x3f0ff013, 0x00030007), 2 + 96)
        self.assertEqual(S.break_code(0x3f0ff013, 0x00000007), -1)

    def test_stage_0324_meteor(self):
        # the meteor (type 22) goes out with its points and the model tables (its world matrix is mats[0])
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0324.bin'), 'rb') as f:
            g, info = S.stage_gltf(f.read())
        j, b = G.read_glb(g.glb())
        fx = next(n['extras']['sc3_stage_fx'] for n in j['nodes'] if 'sc3_stage_fx' in n.get('extras', {}))
        meteors = [o for o in fx['objects'] if o['type'] == 22]
        self.assertTrue(meteors)
        self.assertTrue(fx['model_tables']['mats'])

    def check_influences_meet(self, m, skin, part, pose):
        """The stored positions carry their weight: over it, every influence of a vertex is one point of the reference pose, the
        vertex `skin_pose` gives.  Regression: the port and the export weighed them twice (0102's sails, 0000's eagles)."""
        pos, _ = A.skin_pose(m, skin, part, pose)
        first = struct.unpack_from('<I', m, skin['array'])[0]
        M = np.array([A._matrix(m, first + 0x40 * s) if pose is None else pose[s] for s in skin['palette']])[part['slots']]
        seen = part['weights'] > 1e-3
        p = np.einsum('ni,nij->nj', part['pos'][seen] / part['weights'][seen, None], M[seen, :3, :3]) + M[seen, 3, :3]
        np.testing.assert_allclose(p, pos[np.repeat(np.arange(len(part['counts'])), part['counts'])[seen]], atol=2e-3)

    def test_skinned_packets(self):
        """stage-geometry.md 2.1: every skinned packet of the 65 stages parses to its GIFtag's vertex count, the weights of the drawn
        vertices sum to 1 (the null vertices before a strip restart are dropped), and the export carries per primitive the
        influences of its vertices (0606: the two curtains of its clip players)."""
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        nodes = parts = verts = springs = 0
        for slot, raw in files.items():
            if not A.parse_container(raw):
                continue
            m = split(raw)[A.CHUNK_MODEL]
            h = A.parse_header(m)
            sprung = {s['array'] for s in A.spring_sets(m, h)}
            placed = {g['array'] for g in A.gimmicks(m, h)} | sprung
            poses = {s['array']: A.spring_rest(m, s) for s in A.spring_sets(m, h)}
            for n in A.node_streams(m, h)[2]:
                if 'skin' not in n:
                    continue
                nodes += 1
                springs += n['skin']['array'] in sprung
                self.assertIn(n['skin']['array'], placed, '%04d' % slot)       # a gimmick (3.1) or the springs (3.2) write it
                for p in A.skin_parts(m, n['skin']):
                    parts += 1
                    verts += len(p['counts'])
                    tris = np.asarray(A.strip_to_tris(np.where(p['adc'], 0x8000, 0)), int).reshape(-1, 3)
                    p, tris = S.used_vertices(p, tris)
                    w = np.zeros(len(p['counts']))
                    np.add.at(w, np.repeat(np.arange(len(p['counts'])), p['counts']), p['weights'])
                    np.testing.assert_allclose(w, 1.0, atol=1e-5, err_msg='%04d 0x%x' % (slot, p['packet']))
                    self.assertTrue((p['slots'] < len(n['skin']['palette'])).all())
                    if slot in (0, 102, 606):
                        self.check_influences_meet(m, n['skin'], p, poses.get(n['skin']['array']))
        self.assertEqual((nodes, parts, verts, springs), (361, 2332, 92488, 75))
        g, _ = S.stage_gltf(files[606])
        j, b = G.read_glb(g.glb())
        root = j['nodes'][j['scenes'][0]['nodes'][0]]
        skins = [n for n in root['extras']['sc3_stage_anim']['nodes'] if 'skin' in n]
        self.assertEqual(len(skins), 2)
        for sk in skins:
            mesh = j['meshes'][next(n['mesh'] for n in j['nodes'] if n['name'] == sk['name'])]
            for pr, sf in zip(mesh['primitives'], sk['skin']['surfaces']):
                counts = np.frombuffer(base64.b64decode(sf['counts']), 'u1')
                self.assertEqual(len(counts), len(G.accessor_array(j, b, pr['attributes']['POSITION'])))
                self.assertEqual(len(base64.b64decode(sf['infl'])), 16 * counts.sum())
                # the light state and the culling flag of its draws, and the normals per influence where one reads them
                uv2 = np.frombuffer(base64.b64decode(sf['uv2']), '<f4').reshape(-1, 2)
                self.assertEqual(len(uv2), len(counts))
                np.testing.assert_array_equal(uv2, G.accessor_array(j, b, pr['attributes']['TEXCOORD_1']))
                self.assertGreater(uv2[:, 0].min(), 0)                             # every one has an op 0xb
                if 'nrm' in sf:
                    self.assertEqual(len(base64.b64decode(sf['nrm'])), 12 * counts.sum())

    def test_stage_springs(self):
        """stage-geometry.md 3.2 "Springs": the nine stages whose transform stream runs the fighters' solver over a matrix array; the
        export carries the set, the stream's (0xf) and (0xb) tuples, every buffer's file matrices and the nodes at the springs' rest
        (0102: the four sails, ten chains of four springs under the ships' stored matrices)."""
        files = A.load_dir(os.environ['SC3_A4_DIR'])
        found = {}
        for slot, raw in files.items():
            if A.parse_container(raw):
                m = split(raw)[A.CHUNK_MODEL]
                for s in A.spring_sets(m, A.parse_header(m)):
                    found[slot] = (len(s['model'].bones), len(a5.swing_records(s['model'])[0]), len(s['buffers']))
        self.assertEqual(found, {102: (50, 40, 3), 130: (8, 6, 3), 137: (8, 6, 3), 202: (53, 39, 3), 250: (20, 16, 3),
                                 257: (20, 16, 3), 564: (15, 12, 3), 578: (5, 4, 3), 674: (53, 39, 3)})
        g, _ = S.stage_gltf(files[102])
        j, b = G.read_glb(g.glb())
        anim = j['nodes'][j['scenes'][0]['nodes'][0]]['extras']['sc3_stage_anim']
        sp, = anim['springs']
        self.assertEqual((sp['array'], sp['buffers'], sp['count']), (0x4880, [18576, 21776, 24976], 50))
        self.assertEqual([t for t in anim['stream'] if t[0] in (11, 15)], [[15, 0], [11, 0]])
        self.assertEqual(anim['stream'][-1], [11, 0])                       # after the stores of the springs' parents
        self.assertEqual({t[2] for t in anim['stream'] if t[0] == 17}, set(range(40, 50)))
        self.assertEqual([s['parent_bone'] for s in sp['springs'][:5]], [40, 0, 1, 2, 41])
        for buf in sp['buffers']:
            self.assertEqual(anim['mats'][str(buf)], [0.0] * 16)
            self.assertEqual(anim['mats'][str(buf + 0x40 * 49)], anim['mats'][str(sp['buffers'][0] + 0x40 * 49)])
        nodes = [n for n in anim['nodes'] if n.get('skin', {}).get('array') == sp['array']]
        self.assertEqual(len(nodes), 10)
        mesh = j['meshes'][next(n['mesh'] for n in j['nodes'] if n['name'] == nodes[0]['name'])]
        pos = np.concatenate([G.accessor_array(j, b, pr['attributes']['POSITION']) for pr in mesh['primitives']])
        self.assertGreater(np.ptp(pos[:, 1]), 5.0)                          # a sail stands: not a point at the origin

    def test_layers_that_read_the_frame(self):
        # extras.sc3_stage_under (stage-geometry.md 4.1) on the real stages: 0291's mirror floor over its reflected rings, 0310's
        # lava sheets with one list, 0792's node 230 whose two strong Cd - Cs As draws are layers of their own; the late opaque
        # draws of 0344 (behind the tree edges drawn before them), 0372's sea on the UV table
        def extras(slot):
            with open(os.path.join(os.environ['SC3_A4_DIR'], '%04d.bin' % slot), 'rb') as f:
                g, _ = S.stage_gltf(f.read())
            return next(n['extras'] for n in g.j['nodes'] if 'sc3_stage_anim' in n.get('extras', {}))
        under = extras(291)['sc3_stage_under']
        self.assertEqual([(e['node'], e['material'], e['reads'], e['solid']) for e in under],
                         [('node_0023', 'stage_tex_%02d' % k, 'alpha', True) for k in range(4)])
        under = extras(310)['sc3_stage_under']
        self.assertEqual((len(under), {str(e['under']) for e in under}), (12, {str(under[0]['under'])}))
        under = extras(792)['sc3_stage_under']
        self.assertEqual([(e['node'], e['material'], e['reads']) for e in under],
                         [('node_0230', 'stage_tex_02_uv%d__sub' % k, 'colour') for k in (4, 5)])
        self.assertIn(['node_0230', 'stage_tex_02_uv4__sub'], under[1]['under'])
        ex = extras(344)
        late = {n['name']: n['late'] for n in ex['sc3_stage_anim']['nodes'] if 'late' in n}
        self.assertEqual(sorted(late), ['node_0083', 'node_0084', 'node_0085', 'node_0087'])
        ex = extras(372)
        self.assertNotIn('sc3_stage_under', ex)
        self.assertEqual({a['table'] for a in ex['sc3_stage_tex']['uv']}, {True})


@unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to validate the real files')
class MotionAttackTests(unittest.TestCase):
    def test_motions_carry_the_attacks_of_their_clips(self):
        d = os.environ['SC3_A5_DIR']
        with open(os.path.join(d, '0608.bin'), 'rb') as f, open(os.path.join(d, '0008.bin'), 'rb') as c:
            g, info = S.motions_gltf(f.read(), c.read())
        j, _ = G.read_glb(g.glb())
        at = j['nodes'][j['scenes'][0]['nodes'][0]]['extras']['sc3_attacks']
        names = {a['name'] for a in j['animations']}
        self.assertEqual(info['attack_clips'], 118)
        self.assertTrue(set(at) <= names)                         # keyed by the exported animation names
        self.assertEqual((at['clip_122'][0]['start'], at['clip_122'][0]['speeds']), (23, [90, 40, 100]))

    def test_a_pack_without_its_kh11_carries_its_frame_counts(self):
        # a5/0003, IVY COMMON MOTION: bank 4 of every fighter (sc3_fighter_spawn), whose 71 clips Ivy's moves play
        d = os.environ['SC3_A5_DIR']
        with open(os.path.join(d, '0003.bin'), 'rb') as f, open(os.path.join(d, '0008.bin'), 'rb') as c:
            g, info = S.motions_gltf(f.read(), c.read())
        j, _ = G.read_glb(g.glb())
        frames = j['nodes'][j['scenes'][0]['nodes'][0]]['extras']['sc3_pack_frames']
        self.assertEqual((len(frames), frames[:3], info['clips']), (71, [190, 190, 62], 71))

if __name__ == '__main__':
    unittest.main()
