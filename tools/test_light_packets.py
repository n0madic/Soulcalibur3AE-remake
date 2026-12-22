#!/usr/bin/env python3
"""Unit tests for tools/light_packets.py (synthetic EE memory and extract, no save state).

    python3 -I -W error tools/test_light_packets.py
"""
import base64
import os
import struct
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import light_packets as L  # noqa: E402

EE_SIZE = 0x40000
SLOTS = 0x18
WEAPON_SLOT = 0x17                       # a rigid weapon node: program 2's point is its own translation
PROGRAM1_SLOT = 7                        # a program-1 node: the fourth light is block +0x40 / +0x90
ZERO_SLOT = 9                            # a node whose fourth column is empty
BODY_SLOTS = (1, 3, 5)                   # program-2 nodes of the body: the point is slot 1's translation
UNLIT_SLOT = 4                           # a packet of the same layout lit by another block (another draw's)
PER_FRAME = 8                            # packets of a fighter in a frame
ARRAYS = (0x200000, 0x210000, 0x220000)  # each fighter's three matrix arrays; the current one is the second
TOL = 1e-4


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def unit(v) -> np.ndarray:
    v = np.asarray(v, np.float64)
    return v / np.linalg.norm(v)


def rot(axis, turns: float) -> np.ndarray:
    """A 3 x 3 rotation of rows (row vectors)."""
    x, y, z = unit(axis)
    c, s = np.cos(turns * 2 * np.pi), np.sin(turns * 2 * np.pi)
    return np.array([[c + x * x * (1 - c), x * y * (1 - c) + z * s, x * z * (1 - c) - y * s],
                     [y * x * (1 - c) - z * s, c + y * y * (1 - c), y * z * (1 - c) + x * s],
                     [z * x * (1 - c) + y * s, z * y * (1 - c) - x * s, c + z * z * (1 - c)]])


def affine(r: np.ndarray, t, scale=(1.0, 1.0, 1.0)) -> np.ndarray:
    m = np.eye(4)
    m[:3, :3] = r * np.asarray(scale)[:, None]
    m[3, :3] = t
    return m


def view_of(eye, r: np.ndarray) -> np.ndarray:
    """A view matrix (p_view = p x V) of the camera at `eye`."""
    return affine(r, -np.asarray(eye) @ r)


def block(seed: int) -> dict[str, np.ndarray]:
    g = np.random.default_rng(seed)
    dirs = np.array([unit(g.normal(size=3)) for _ in range(5)])   # the evaluator's five unit directions
    raw = np.zeros((12, 4))
    raw[:, 3] = g.uniform(size=12)                # the w words the recovery keeps
    raw[11, :3] = g.uniform(size=3)               # +0xb0, the constant
    return dict(dirs=dirs, cols=g.uniform(0.1, 1.5, (5, 3)), ambient=g.uniform(0.05, 0.4, 3), raw=raw)


def frames(seed: int) -> np.ndarray:
    """A fighter's matrix array: scaled, rotated nodes around (0, 1, 0)."""
    g = np.random.default_rng(seed)
    return np.array([affine(rot(g.normal(size=3), g.uniform()), g.uniform(-1, 1, 3) + (0, 1, 0), g.uniform(0.6, 1.4, 3))
                     for _ in range(SLOTS)])


def packet(node: np.ndarray, vp: np.ndarray, blk: dict, eye: np.ndarray, body: np.ndarray, slot: int,
           diffuse=(1.0, 1.0, 1.0), spec_colour=(0.5, 0.75, 1.0), ambient=(0.0, 0.0, 0.0)) -> bytes:
    """One lit packet as the game builds it (VIF UNPACK word, then the 19 qwords)."""
    a = node[:3, :3]
    r = a / np.linalg.norm(a, axis=1, keepdims=True)
    q = np.zeros((L.QWORDS, 4))
    q[0:4] = node @ vp
    world = list(blk['dirs'][1:4])
    cols = list(blk['cols'][1:4] * diffuse)
    if slot == PROGRAM1_SLOT:
        world.append(blk['dirs'][4])
        cols.append(blk['cols'][4])
    elif slot == ZERO_SLOT:
        world.append(np.zeros(3))
        cols.append(np.zeros(3))
    else:
        world.append(L.half_vector(blk['dirs'][0], eye, node[3, :3] if slot == WEAPON_SLOT else body))
        cols.append(blk['cols'][0] * spec_colour)
    q[4:7] = r @ np.array(world).T
    q[8:12, :3] = cols
    q[12, :3] = np.minimum(np.asarray(ambient) + blk['ambient'], 1.0)
    q[13, :2] = L.MARK_VALUE
    return struct.pack('<I', L.UNPACK) + q.astype('<f4').tobytes()


class Scene:
    """Two frames of two fighters' packets: the newest (the state's blocks, the current arrays, the other camera buffer) and the
    picture's (other blocks, the previous arrays, the render context's camera)."""

    def __init__(self):
        self.state = {1: block(1), 2: block(2)}
        self.picture = {1: block(11), 2: block(12)}
        self.mats = {ch: [frames(100 * ch + k) for k in range(len(ARRAYS))] for ch in L.CHANNELS}
        self.cams = dict(new=(view_of((0.5, 1.5, 4.0), rot((0, 1, 0), 0.02)), self.proj(1.1)),
                         pic=(view_of((0.4, 1.4, 4.2), rot((0, 1, 0), 0.03)), self.proj(1.0)))
        self.ee = bytearray(EE_SIZE)
        self.at = 0x1000
        for kind, age in (('new', 0), ('pic', 1)):
            self.put_fighters(kind, age)

    def put_fighters(self, kind: str, age: int) -> None:
        """Both fighters' packets of one frame at `at`."""
        view, proj = self.cams[kind]
        eye = L.eye_of(view)
        for ch in L.CHANNELS:
            nodes = self.mats[ch][1 - age]
            blk = (self.state if kind == 'new' else self.picture)[ch]
            body = nodes[L.BODY_SLOT][3, :3]
            for slot in (*BODY_SLOTS, WEAPON_SLOT, PROGRAM1_SLOT, ZERO_SLOT):
                self.put(packet(nodes[slot], view @ proj, blk, eye, body, slot))
            self.put(packet(nodes[2], view @ proj, blk, eye, body, 2, diffuse=(0.5, 0.6, 0.7), ambient=(0.2, 0.1, 0.0)))
            self.put(packet(nodes[UNLIT_SLOT], view @ proj, block(50 + 10 * ch + age), eye, body, UNLIT_SLOT))

    @staticmethod
    def proj(f: float) -> np.ndarray:
        return np.array([[f, 0, 0, 0], [0, f, 0, 0], [0, 0, 1.0, 1.0], [0, 0, -0.1, 0]])

    def put(self, b: bytes) -> None:
        self.ee[self.at:self.at + len(b)] = b
        self.at += (len(b) + 0xf) & ~0xf

    def data(self) -> dict:
        ev = bytearray(L.BLOCK + L.BLOCK_SIZE * 3)
        for ch, blk in self.state.items():
            at = L.BLOCK + L.BLOCK_SIZE * ch
            ev[at:at + L.BLOCK_SIZE] = L.pack(blk)

        def m(a: np.ndarray) -> str:
            return b64(a.astype('<f4').tobytes())
        cam = {k: dict(view=m(v), viewproj=m(v @ p)) for k, (v, p) in self.cams.items()}
        return dict(eval=b64(bytes(ev)), picture_view=cam['pic']['view'], viewproj=cam['pic']['viewproj'], fx_camera=cam['new'],
                    fighters=[dict(arrays=list(ARRAYS), cur=ARRAYS[1], matrices=[m(a) for a in self.mats[ch]])
                              for ch in L.CHANNELS])


def stage_packet(world: np.ndarray, vp: np.ndarray, lit: bool) -> bytes:
    """A stage block's constants: the UNPACK word of either layout, then the node's world x the frame's VP and the rest."""
    q = np.zeros((L.QWORDS if lit else 0xf, 4))
    q[0:4] = world @ vp
    return struct.pack('<I', L.STAGE_UNPACKS[0 if lit else 1]) + q.astype('<f4').tobytes()


class StageScene(Scene):
    """Scene's two frames in two packet buffers, each frame's stage blocks among its fighter packets: a node both frames drew
    at one world (100), a moving node (200, two blocks) and a node of its world (300: they move as one), a node the picture's
    frame did not draw (400), one that moved too far (500), and in the picture's frame a packet of another matrix near the
    moving node's (a farther candidate)."""
    NEW, PIC = 0x10000, 0x20000

    def __init__(self):
        super().__init__()
        self.ee = bytearray(EE_SIZE)
        moving = affine(rot((1, 0, 0), 0.01), (0.0, 0.07, 0.0))
        self.worlds = {'100': affine(rot((0, 1, 0), 0.1), (1.0, 0.0, 2.0)), '200': moving, '300': moving.copy(),
                       '400': affine(np.eye(3), (-3.0, 0.0, 1.0)), '500': affine(np.eye(3), (2.0, 1.0, -1.0))}
        self.before = affine(rot((1, 0, 0), 0.0099), (0.0, 0.0614, 0.001))       # 200 / 300 in the picture's frame
        decoy = affine(rot((1, 0, 0), 0.0105), (0.0, 0.05, 0.0))
        far = affine(np.eye(3), (2.0, 1.0 + 2.0 * L.FAR_POS, -1.0))
        for kind, age, at in (('new', 0, self.NEW), ('pic', 1, self.PIC)):
            self.at = at
            self.put_fighters(kind, age)
            vp = self.cams[kind][0] @ self.cams[kind][1]
            w = self.worlds if kind == 'new' else dict(self.worlds, **{'200': self.before, '300': self.before, '500': far})
            for k, lit in (('100', True), ('200', False), ('200', True), ('300', False), ('500', True)):
                self.put(stage_packet(w[k], vp, lit))
            if kind == 'new':
                self.put(stage_packet(w['400'], vp, True))
            else:
                self.put(stage_packet(decoy, vp, False))


class StageLightScene(StageScene):
    """StageScene with the stage's lit blocks drawn from channel 0's block at the stage's brightness, both other than the
    newest frame's in the picture's: per node a plain draw (its ambient the block's alone) and one of the full ambient, and a
    packet of a fighter's block at a stage node's world."""
    BRIGHT = dict(new=0.88, pic=0.92)

    def __init__(self):
        super().__init__()
        self.state[0], self.picture[0] = block(3), block(13)
        for kind, end in (('new', self.NEW), ('pic', self.PIC)):
            self.at = end + 0x8000
            view, proj = self.cams[kind]
            blk = (self.state if kind == 'new' else self.picture)[0]
            fighter = (self.state if kind == 'new' else self.picture)[1]
            w = self.worlds if kind == 'new' else dict(self.worlds, **{'200': self.before, '300': self.before})
            for k in ('100', '200'):
                for ambient in (0.0, 1.0):       # no material of factor 1 (regression: 0216's lamps kept the newest colours)
                    b = bytearray(packet(w[k], view @ proj, dict(blk, cols=blk['cols'] * (0.8, 0.5, 1.6)), L.eye_of(view), np.zeros(3),
                                         PROGRAM1_SLOT, ambient=(ambient,) * 3))
                    at = 4 + L.AMBIENT
                    lit = np.frombuffer(bytes(b[at:at + 12]), '<f4') * self.BRIGHT[kind]
                    b[at:at + 12] = lit.astype('<f4').tobytes()
                    self.put(bytes(b))
            self.put(packet(w['100'], view @ proj, fighter, L.eye_of(view), np.zeros(3), PROGRAM1_SLOT))

    def data(self) -> dict:
        d = super().data()
        ev = bytearray(base64.b64decode(d['eval']))
        for o, v in ((L.B_WAVE, 1.0), (L.B_DIM, self.BRIGHT['new']), (L.B_SHARE, 1.0)):
            struct.pack_into('<f', ev, o, v)
        return dict(d, eval=b64(bytes(ev)))


class PictureStageLightTest(unittest.TestCase):
    """light_packets.picture_stage_light.  Regression: the comparison drew the stage with the newest frame's block and
    brightness; a strong hit's dimming, one frame on, made `strong_000416_d6`'s stage 4.5 % darker than the picture's."""

    def setUp(self):
        self.scene = StageLightScene()
        self.data = self.scene.data()
        self.moved = {k: self.scene.before for k in ('200', '300')}

    def test_block_and_brightness(self):
        out = L.picture_stage_light(bytes(self.scene.ee), self.data, self.scene.worlds, self.moved)
        self.assertAlmostEqual(out['brightness'], StageLightScene.BRIGHT['pic'], places=5)
        got = L.block_of(bytes(L.BLOCK) + base64.b64decode(out['block']), 0)
        for name in ('dirs', 'cols'):
            np.testing.assert_allclose(got[name][1:], self.scene.picture[0][name][1:], atol=TOL, err_msg=name)
        np.testing.assert_allclose(got['ambient'], self.scene.picture[0]['ambient'], atol=TOL)
        self.assertLess(out['check'], TOL)
        self.assertNotIn('brightness', out['kept'])

    def test_flat_node(self):
        """A node shrunk to nothing gives no light directions."""
        flat = np.diag([0.0, 1.0, 1.0, 1.0])
        self.assertEqual(L._volume(flat), 0.0)
        self.assertAlmostEqual(L._volume(self.scene.worlds['100']), 1.0)

    def test_camera_lost(self):
        """Without the picture's camera its packets cannot be told: the state's light stays."""
        data = dict(self.data, viewproj=self.data['fx_camera']['viewproj'])
        self.assertIsNone(L.picture_stage_light(bytes(self.scene.ee), data, self.scene.worlds, self.moved))

    def test_without_stage_packets(self):
        self.assertIsNone(L.picture_stage_light(bytes(Scene().ee), self.data, {}, {}))


class PictureCameraTest(unittest.TestCase):
    """light_packets.picture_viewproj.  Regression: `s0750_900` and `s0578_900` hold the newest frame's camera in both of the
    context's buffers; the comparison stood there, up to 7 pixels off the picture, and `s0578_900` was not even reported."""

    def setUp(self):
        self.scene = StageScene()
        for kind, end in (('new', self.scene.NEW), ('pic', self.scene.PIC)):
            view, proj = self.scene.cams[kind]
            self.scene.at = end + 0x8000
            self.scene.put(stage_packet(np.eye(4), view @ proj, False))
            self.scene.put(stage_packet(affine(np.eye(3), (1.0, 0.0, 0.0)), view @ proj, True))      # rigid too: no bone fits it
        self.data = dict(self.scene.data(), proj=b64(self.scene.cams['pic'][1].astype('<f4').tobytes()))

    def find(self, **kw) -> bytes | None:
        return L.picture_viewproj(bytes(self.scene.ee), dict(self.data, **kw))

    def test_found(self):
        got = self.find(viewproj=self.data['fx_camera']['viewproj'])
        self.assertEqual(b64(got), self.data['viewproj'])          # bit for bit: the packet is the matrix

    def test_the_context_has_it(self):
        self.assertIsNone(self.find())

    def test_no_whole_camera(self):
        """No node of the identity's world, or another focal length: none is given."""
        lost = self.data['fx_camera']['viewproj']
        self.assertIsNone(L.picture_viewproj(bytes(StageScene().ee), dict(self.data, viewproj=lost)))
        self.assertIsNone(self.find(viewproj=lost, proj=b64(Scene.proj(2.0).astype('<f4').tobytes())))


class PointersTest(unittest.TestCase):
    """light_packets.pointers_late.  Regression: a state saved before the context's camera pointers turned (3 of the 42 of
    2026-12-22) gave the newest frame's camera as the picture's, and its light blocks found no packet."""

    def setUp(self):
        self.scene = Scene()
        self.data = self.scene.data()

    def late(self, **kw) -> bool:
        return L.pointers_late(bytes(self.scene.ee), dict(self.data, **kw))

    def test_the_pointers_have_turned(self):
        self.assertFalse(self.late())

    def test_the_pointers_name_the_newest_frame(self):
        new, pic = self.data['fx_camera'], dict(viewproj=self.data['viewproj'], view=self.data['picture_view'])
        self.assertTrue(self.late(viewproj=new['viewproj'], fx_camera=pic))

    def test_one_camera_in_both_buffers(self):
        self.assertFalse(self.late(viewproj=self.data['fx_camera']['viewproj']))


class HalfVectorTest(unittest.TestCase):
    def test_inverse(self):
        g = np.random.default_rng(5)
        for _ in range(50):
            s = unit(g.normal(size=3)) * g.uniform(1.0, 2.0)   # one root of t from length 1 up
            eye, p = g.normal(size=3) * 4, g.normal(size=3)
            h = L.half_vector(s, eye, p)
            self.assertAlmostEqual(float(np.linalg.norm(h)), 1.0, places=12)
            np.testing.assert_allclose(L.from_half(h, eye, p, float(np.linalg.norm(s))), s, atol=1e-9)

    def test_opposite(self):
        s = np.array([0.0, 0.0, -1.0])
        np.testing.assert_array_equal(L.half_vector(s, np.array([0.0, 0.0, 5.0]), np.zeros(3)), s)

    def test_eye(self):
        eye, r = np.array([1.0, 2.0, 3.0]), rot((1, 1, 0), 0.1)
        np.testing.assert_allclose(L.eye_of(view_of(eye, r)), eye, atol=1e-12)


class PacketTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.scene = Scene()
        cls.data = cls.scene.data()

    def test_packets(self):
        pks = L.packets(bytes(self.scene.ee))
        self.assertEqual(len(pks), 2 * 2 * PER_FRAME)
        self.assertEqual(pks, sorted(pks, key=lambda p: p.addr))

    def test_mark(self):
        ee = bytearray(self.scene.ee)
        at = 0x1000 + 4 + L.MARK
        ee[at:at + 4] = struct.pack('<f', 0.0)
        self.assertEqual(len(L.packets(bytes(ee))), 2 * 2 * PER_FRAME - 1)

    def test_owned(self):
        pks = L.packets(bytes(self.scene.ee))
        v, p = self.scene.cams['new']
        got = L.owned(pks, v @ p, L.node_frames(self.data, 0))
        self.assertEqual(len(got), 2 * PER_FRAME)
        self.assertEqual(sorted({(ch, k) for _, ch, k in got}),
                         sorted((ch, k) for ch in L.CHANNELS
                                for k in (*BODY_SLOTS, 2, WEAPON_SLOT, PROGRAM1_SLOT, ZERO_SLOT, UNLIT_SLOT)))
        frames = L.node_frames(self.data, 0)
        frames[2][3] = frames[1][3]                 # a node both fighters have: no owner
        self.assertEqual(len(L.owned(pks, v @ p, frames)), 2 * PER_FRAME - 2)

    def test_world_dirs(self):
        pks = L.packets(bytes(self.scene.ee))
        v, p = self.scene.cams['new']
        for pk, ch, k in L.owned(pks, v @ p, L.node_frames(self.data, 0)):
            if k in BODY_SLOTS:
                np.testing.assert_allclose(L.world_dirs(pk, self.scene.mats[ch][1][k])[:3], self.scene.state[ch]['dirs'][1:4],
                                           atol=TOL)

    def test_pairs(self):
        pks = L.packets(bytes(self.scene.ee))
        own = {kind: L.owned(pks, v @ p, L.node_frames(self.data, age))
               for (kind, (v, p)), age in zip(self.scene.cams.items(), (0, 1))}
        self.assertEqual(len(L._pairs(own['new'], own['pic'], 1)), PER_FRAME)
        # a slot with more packets in one frame is left out
        self.assertEqual(len(L._pairs(own['new'] + [own['new'][0]], own['pic'], 1)), PER_FRAME - 1)

    def test_picture_blocks(self):
        out = L.picture_blocks(bytes(self.scene.ee), self.data)
        self.assertEqual(out['packets'], 2 * 2 * PER_FRAME)
        self.assertEqual(out['owned'], dict(new=2 * PER_FRAME, pic=2 * PER_FRAME))
        for ch in L.CHANNELS:
            res = out[str(ch)]
            self.assertEqual((res['pairs'], res['unlit'], res['diffuse'], res['program1'], res['program2'], res['kept']),
                             (PER_FRAME, 1, 7, 1, 5, ['brightness']))
            self.assertLess(res['check'], TOL)
            ev = bytes(L.BLOCK + L.BLOCK_SIZE * ch) + base64.b64decode(res['block'])
            got, want = L.block_of(ev, ch), self.scene.picture[ch]
            for name in ('dirs', 'cols', 'ambient'):
                np.testing.assert_allclose(got[name], want[name], atol=TOL, err_msg=f'channel {ch} {name}')
            np.testing.assert_allclose(got['raw'][:, 3], self.scene.state[ch]['raw'][:, 3], atol=1e-6)   # the w words stay

    def test_unlit(self):
        """Pairs of another block's packets do not move the directions, even when they outnumber the lit ones."""
        pks = L.packets(bytes(self.scene.ee))
        own = {kind: L.owned(pks, v @ p, L.node_frames(self.data, age))
               for (kind, (v, p)), age in zip(self.scene.cams.items(), (0, 1))}
        by = {k: (k, a, b) for k, a, b in L._pairs(own['new'], own['pic'], 1)}
        frames = (L.node_frames(self.data, 0), L.node_frames(self.data, 1))
        eyes = (L.eye_of(self.scene.cams['new'][0]), L.eye_of(self.scene.cams['pic'][0]))
        blk, info = L.recover(self.scene.state[1], [by[3], by[UNLIT_SLOT], by[UNLIT_SLOT]], frames, eyes, 1)
        self.assertEqual(info['unlit'], 2)
        np.testing.assert_allclose(blk['dirs'][1:4], self.scene.picture[1]['dirs'][1:4], atol=TOL)

    def test_kept(self):
        """Without program-1 or program-2 pairs the fourth light and the highlight stay the state's."""
        state = self.scene.state[1]
        blk, info = L.recover(state, [], ({}, {}), (np.zeros(3), np.zeros(3)), 1)
        self.assertEqual(info['kept'], ['diffuse', 'directions', 'fourth', 'specular', 'specular colour', 'ambient'])
        for name in ('dirs', 'cols', 'ambient'):
            np.testing.assert_array_equal(blk[name], state[name])


class PictureNodesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.scene = StageScene()
        cls.data = cls.scene.data()

    def test_stage_packets(self):
        """Both layouts' packets, the fighters' lit ones among them (their layout is the lit stage one), in address order."""
        got = L.stage_packets(bytes(self.scene.ee))
        self.assertEqual(len(got), 2 * 6 + 2 * 2 * PER_FRAME)
        self.assertEqual([h for h, _ in got], sorted(h for h, _ in got))

    def test_picture_nodes(self):
        out = L.picture_nodes(bytes(self.scene.ee), self.data, self.scene.worlds)
        self.assertEqual((out['drawn'], out['kept'], out['moved'], out['lost']), (5, 1, 2, ['400', '500']))
        self.assertEqual(sorted(out['world']), ['200', '300'])     # regression: 300 shares 200's world and its packets
        for k in ('200', '300'):
            got = np.frombuffer(base64.b64decode(out['world'][k]), '<f4').reshape(4, 4)
            np.testing.assert_allclose(got, self.scene.before, atol=1e-5)

    def test_no_fighters(self):
        """Without fighter packets (the ranking screen's states) the stage packets equal to a node under one frame's VP alone
        tell the buffers apart: the same result."""
        data = dict(self.data, fighters=[dict(f, matrices=[b64(bytes(len(base64.b64decode(m)))) for m in f['matrices']])
                                         for f in self.data['fighters']])
        out = L.picture_nodes(bytes(self.scene.ee), data, self.scene.worlds)
        self.assertEqual((out['drawn'], out['kept'], out['moved'], out['lost']), (5, 1, 2, ['400', '500']))

    def test_no_anchors(self):
        """No fighter packets and one camera for both frames: no packet belongs to one frame alone, nothing is found."""
        data = dict(self.data, viewproj=self.data['fx_camera']['viewproj'],
                    fighters=[dict(f, matrices=[b64(bytes(len(base64.b64decode(m)))) for m in f['matrices']])
                              for f in self.data['fighters']])
        out = L.picture_nodes(bytes(self.scene.ee), data, self.scene.worlds)
        self.assertEqual((out['world'], out['drawn'], out['lost']), ({}, 0, []))
        self.assertFalse(out['camera_lost'])
        self.assertEqual(L.picture_nodes(bytes(self.scene.ee), self.data, {})['world'], {})

    def test_camera_lost(self):
        """Both camera buffers of the newest frame (0792 at counter 330): its fighters' packets are found, the picture's are not."""
        data = dict(self.data, viewproj=self.data['fx_camera']['viewproj'])
        out = L.picture_nodes(bytes(self.scene.ee), data, self.scene.worlds)
        self.assertEqual((out['world'], out['camera_lost']), ({}, True))
        self.assertFalse(L.picture_nodes(bytes(self.scene.ee), self.data, self.scene.worlds)['camera_lost'])

    def test_far(self):
        """A node past MOVED_ROT / MOVED_POS takes its packet when nothing else is near.  Regression: 0792's tumbling shards
        (65 nodes, 0.2 / 0.45 a frame) kept the newest frame's place, up to 4 pixels off the picture."""
        def world(x: float, turn: float = 0.0) -> np.ndarray:
            m = np.eye(4)
            m[0, :2], m[1, :2], m[3, 0] = (np.cos(turn), np.sin(turn)), (-np.sin(turn), np.cos(turn)), x
            return m
        nodes = np.array([world(0.0), world(20.0), world(40.0), world(41.0)])
        packs = np.array([world(20.4, 0.1), world(0.3, 0.15), world(40.5), world(60.0)])
        self.assertEqual(L._far(nodes, packs), [(0, 1), (1, 0)])         # 40 and 41 share their nearest packet: unclear
        self.assertEqual(L._far(nodes[:1], packs[3:]), [])                # farther than FAR_POS
        self.assertEqual(L._far(nodes[:0], packs), [])


if __name__ == '__main__':
    unittest.main()
