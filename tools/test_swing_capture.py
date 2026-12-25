#!/usr/bin/env python3
"""Tests for swing_capture.py on a synthetic EE memory (fighter -> context -> chain -> springs -> collider).

    python3 -I tools/test_swing_capture.py
"""
import os
import struct
import sys
import unittest
from unittest import mock

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import swing_capture as C  # noqa: E402
from pine_dump import READ64, WRITE16  # noqa: E402

B = C.BUILDS['B03']
FIGHTER, MATS, CHAIN, SP1, SP2, COL = B['fighters'][0], 0x800000, 0x810000, 0x810100, 0x810400, 0x810800
WCHAIN, J1, J2 = 0x820000, 0x820100, 0x820400                # the weapon chain list: Maxi's two joint springs


class FakePine:
    """Answers batched READ64 requests from a sparse byte memory."""

    def __init__(self):
        self.mem = bytearray(0x2000000)      # the EE's 32 MiB
        self.calls = 0

    def put(self, addr, data):
        self.mem[addr:addr + len(data)] = data

    def call(self, payload):
        self.calls += 1
        out = bytearray()
        for i in range(0, len(payload), 5):
            assert payload[i] == READ64
            a = struct.unpack_from('<I', payload, i + 1)[0]
            out += self.mem[a:a + 8]
        return bytes(out)


def spring(bone, nxt, P, N, colliders=()):
    b = bytearray(C.SPRING_SIZE)
    struct.pack_into('<hhI', b, 0x10, bone, 0, nxt)
    struct.pack_into('<f', b, 0x34, 0.0131)
    struct.pack_into('<f', b, 0x44, 0.9)
    b[0x3c], b[0x52], b[0x53] = 4, 1, 1
    struct.pack_into('<3f', b, 0x60, *P)
    struct.pack_into('<3f', b, 0x70, *N)
    struct.pack_into('<f', b, 0x90, 0.15)
    struct.pack_into('<hh', b, 0x94, 0, len(colliders))
    for i, c in enumerate(colliders):
        struct.pack_into('<I', b, 0x110 + 0x60 * i, c)
    struct.pack_into('<2f', b, 0x240, -0.08, 0.08)
    struct.pack_into('<I', b, 0x250, B['spring_vt'])
    return b


def joint(bone, nxt, P, N, parent_spring=0):
    """A chained weapon's joint spring (FUN_001cfe40): the spring layout, vtable 0x4b27b8, the context's mode / weight pointers."""
    b = bytearray(C.JOINT_SIZE)
    b[:C.SPRING_SIZE] = spring(bone, nxt, P, N)
    b[0x52] = b[0x53] = 0                               # never measured
    struct.pack_into('<I', b, 0x30, parent_spring)
    struct.pack_into('<f', b, 0x90, 0.2 if bone == 21 else 0.5)
    struct.pack_into('<I', b, 0x250, B['joint_vt'])
    struct.pack_into('<II', b, 0x260, FIGHTER + C.F_CTX + C.CTX_JOINT_MODE, FIGHTER + C.F_CTX + C.CTX_JOINT_WEIGHT)
    return b


def maxi(pine):
    """`pine` with Maxi's id and a weapon chain of two joint springs, mode 1 and weight 0.4."""
    pine.put(FIGHTER + C.F_LAYER_ID, struct.pack('<h', 4))
    pine.put(FIGHTER + C.F_CTX + C.CTX_WEAPON_CHAINS, struct.pack('<I', WCHAIN))
    pine.put(FIGHTER + C.F_CTX + C.CTX_JOINT_MODE, struct.pack('<I', 1))
    pine.put(FIGHTER + C.F_CTX + C.CTX_JOINT_WEIGHT, struct.pack('<f', 0.4))
    ch = bytearray(C.CHAIN_SIZE)
    struct.pack_into('<IIB', ch, 0x40, 0, J1, 2)
    pine.put(WCHAIN, ch)
    pine.put(J1, joint(21, J2, (0.5, 1.0, 0.0), (0.5, 1.0, 0.0)))   # the root's particle off its X axis: not committed like a spring
    pine.put(J2, joint(22, 0, (0.6, 0.6, 0.0), (0.6, 0.6, 0.0), parent_spring=J1))
    for bone, o in ((21, (0.0, 1.0, 0.0)), (22, (0.1, 0.6, 0.0))):   # committed: J2 at its tip origin + 0.5 X
        pine.put(MATS + C.MATRIX_BASE + bone * 0x40, joint_matrix(o))
    return pine


def plain_committed(pine):
    """The plain springs' bones where their commit leaves them: P = origin + 0.15 X."""
    for bone, o in ((86, (0.1, 0.85, 0.2)), (101, (0.2, 0.75, 0.2))):
        m = np.zeros((4, 4), '<f4')
        m[0, 1], m[1, 0], m[2, 2], m[3, :3], m[3, 3] = 1, 1, 1, o, 1
        pine.put(MATS + C.MATRIX_BASE + bone * 0x40, m.tobytes())


def joint_matrix(origin, x=(1.0, 0.0, 0.0)):
    m = np.eye(4, dtype='<f4')
    m[0, :3], m[3, :3] = x, origin
    return m.tobytes()


class Rounds(FakePine):
    """Each sample (one batched call) sees the next counter of `seq`; reads with `seq` empty leave the counter alone."""

    def __init__(self):
        super().__init__()
        self.seq = []

    def call(self, payload):
        if self.seq:
            self.put(FIGHTER + C.F_COUNTER, struct.pack('<I', self.seq.pop(0)))
        return super().call(payload)


def world(pine=None):
    pine = pine or FakePine()
    pine.put(FIGHTER + C.F_MATRICES, struct.pack('<I', MATS))
    pine.put(FIGHTER + C.F_CTX + C.CTX_CHAR_CHAINS, struct.pack('<I', CHAIN))
    pine.put(FIGHTER + C.F_COUNTER, struct.pack('<I', 41))
    pine.put(FIGHTER + C.F_PAUSE, b'\0')
    ch = bytearray(C.CHAIN_SIZE)
    struct.pack_into('<IIB', ch, 0x40, 0, SP1, 2)
    pine.put(CHAIN, ch)
    pine.put(SP1, spring(86, SP2, (0.1, 1.0, 0.2), (0.1, 1.0, 0.2), colliders=(COL,)))
    pine.put(SP2, spring(101, 0, (0.2, 0.9, 0.2), (0.2, 0.9, 0.2), colliders=(COL,)))
    col = bytearray(C.COLLIDER_SIZE)
    struct.pack_into('<hh', col, 0x10, 96, 12)
    struct.pack_into('<I', col, 0x18, B['collider_vt'])
    struct.pack_into('<h', col, 0xc2, 12)
    pine.put(COL, col)
    plain_committed(pine)
    return pine


class ConsoleTests(unittest.TestCase):
    """The console's build: the fighter's fields 0x200 lower, the frame named by the battle phase's time."""

    PHASE = 0x00700000

    def test_scene_through_the_shifted_fields(self):
        class Scene(FakePine):
            """Every request that holds the phase sees the next (phase, time): the end of a scene under way, the start of the
            next one, two samples of it and its end."""
            steps = [(0x16, 9), (1, 0), (0x16, 1), (0x16, 2), (0x16, 3), (0x16, 4), (2, 0)]

            def call(self, payload):
                if struct.pack('<I', ConsoleTests.PHASE) in {payload[i + 1:i + 5] for i in range(0, len(payload), 5)}:
                    self.put(ConsoleTests.PHASE, struct.pack('<ii', *self.steps.pop(0)))
                return super().call(payload)
        pine = Scene()
        build = dict(B, fighters=(FIGHTER + 0x200, FIGHTER), fields=-0x200, phase=self.PHASE, clock=self.PHASE + 4)
        with mock.patch.dict(C.BUILDS, {'SLUS': build}):
            cap = C.scene(world(pine), 'SLUS', 1, 5.0)
        self.assertEqual((cap['layout']['fighter'], cap['layout']['ctx']), (FIGHTER + 0x200, FIGHTER + C.F_CTX))
        self.assertEqual(cap['layout']['springs'], [SP1, SP2])
        self.assertEqual([f['counter'] for f in cap['frames']], [3, 4])

    def test_arcade_builds_unshifted(self):
        self.assertEqual([C.fields_of(b, 1) for b in ('A10', 'B03')], [C.BUILDS[b]['fighters'][0] for b in ('A10', 'B03')])


class CaptureTests(unittest.TestCase):
    def test_discover_walks_chains_springs_and_colliders(self):
        lay = C.discover(world(), 'B03', 1, poll=0.01)
        self.assertEqual(lay['matrix_buffers'], [MATS])
        self.assertEqual((lay['matrices'], lay['chains'], lay['springs'], lay['colliders']), (MATS, [CHAIN], [SP1, SP2], [COL]))
        self.assertEqual(lay['fighter_id'], 0)

    def test_sample_is_one_batch_and_decodes(self):
        pine = world()
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        pine.calls = 0
        blocks = C.sample_batch(lay).run(pine)
        self.assertEqual(pine.calls, 1)
        self.assertIsNone(C.reject(blocks, lay))
        s = C.parse_spring(blocks['spring_%x' % SP1])
        self.assertEqual((s['bone'], s['mode_a'], s['colliders'], s['state_commit']), (86, 4, [COL], 1))
        self.assertAlmostEqual(s['length'], 0.15, places=6)
        np.testing.assert_allclose(s['el_limits'], (-0.08, 0.08), rtol=1e-6)
        self.assertEqual(C.parse_collider(blocks['collider_%x' % COL])['kind'], 12)
        d = C.decode(dict(layout=lay), dict(counter=41, blocks=blocks))
        self.assertEqual((d['reset'], d['fighter_pause']), (0, 0))
        M = np.frombuffer(blocks['matrices_%x' % MATS], '<f4').reshape(-1, 4, 4)
        np.testing.assert_allclose(M[86][3, :3], (0.1, 0.85, 0.2), rtol=1e-6)

    def test_decode_follows_the_rotating_matrix_buffer(self):
        # regression: *(fighter + 0xb94) rotates over three arrays; reading only the one seen at discovery mixed frames
        pine = world()
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        lay['matrix_buffers'] = [MATS, MATS + 0x4000, MATS + 0x8000]
        m = np.eye(4, dtype='<f4')
        m[3, :3] = (9, 9, 9)
        pine.put(MATS + 0x4000 + C.MATRIX_BASE + 86 * 0x40, m.tobytes())
        pine.put(FIGHTER + C.F_MATRICES, struct.pack('<I', MATS + 0x4000))
        blocks = C.sample_batch(lay).run(pine)
        d = C.decode(dict(layout=lay), dict(counter=41, blocks=blocks))
        np.testing.assert_allclose(d['matrices'][86][3, :3], (9, 9, 9))
        np.testing.assert_allclose(d['buffers'][2][86][3, :3], (0.1, 0.85, 0.2), rtol=1e-6)   # current - 1

    def test_torn_samples_are_rejected(self):
        pine = world()
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        pine.put(SP2 + 0x70, struct.pack('<3f', 0.3, 0.9, 0.2))           # integrated but not yet committed: N != P
        self.assertEqual(C.reject(C.sample_batch(lay).run(pine), lay), 'springs')

    def test_the_joint_springs_on_the_weapon_list_are_read_whole(self):
        # regression: discover raised on the chained weapons' joint springs (vtable 0x4b27b8), so Maxi / Ivy could not be captured
        pine = maxi(world())
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        self.assertEqual((lay['chains'], lay['springs'], lay['joints']), ([CHAIN, WCHAIN], [SP1, SP2, J1, J2], [J1, J2]))
        self.assertEqual(lay['fighter_id'], 4, 'the id the port builds the joint springs by (+0x2324)')
        self.assertEqual((C.spring_size(lay, J2), C.spring_size(lay, SP2)), (C.JOINT_SIZE, C.SPRING_SIZE))
        blocks = C.sample_batch(lay).run(pine)
        self.assertEqual(len(blocks['spring_%x' % J2]), C.JOINT_SIZE)
        self.assertIsNone(C.reject(blocks, lay))
        d = C.decode(dict(layout=lay), dict(counter=41, blocks=blocks))
        j = d['springs'][J2]
        self.assertEqual((j['bone'], j['parent_spring'], j['mode_ptr'], j['weight_ptr']),
                         (22, J1, FIGHTER + 0xbdc, FIGHTER + 0xbe4))
        self.assertAlmostEqual(j['length'], 0.5, places=6)
        self.assertEqual((d['joint_mode'], d['joints']), (1, [J1, J2]))
        self.assertAlmostEqual(d['joint_weight'], 0.4, places=6)
        self.assertNotIn('mode_ptr', d['springs'][SP1])
        for a in (J1, J2):                               # even marked committed, the joints are no "origin + L X" outliers
            pine.put(a + 0x52, b'\1')
        d = C.decode(dict(layout=lay), dict(counter=41, blocks=C.sample_batch(lay).run(pine)))
        self.assertTrue(C.in_sync(d))
        self.assertEqual(sorted(C.plain(d)), [SP1, SP2])

    def test_a_joint_spring_between_force_and_commit_is_torn(self):
        # its state words stay 0, so the plain springs' test (state_commit 1) would let it through
        pine = maxi(world())
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        pine.put(J2 + 0x70, struct.pack('<3f', 0.6, 0.59, 0.0))
        self.assertEqual(C.reject(C.sample_batch(lay).run(pine), lay), 'joints')

    def test_joints_read_before_their_commit_are_out_of_sync(self):
        # regression: swing_joints_ivy3.json frame 251 holds the matrix array of before the joints' commit (frame 543: during
        # it) with the objects of after; in_sync saw only the plain springs, so test_swing.gd stepped it and was off 1.18 m
        pine = maxi(world())
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        sample = lambda: C.decode(dict(layout=lay), dict(counter=41, blocks=C.sample_batch(lay).run(pine)))  # noqa: E731
        d = sample()
        self.assertLess(C.joints_off(d['matrices'], d['springs'], d['joints'], 1, 0.4), 1e-6)
        self.assertTrue(C.in_sync(d), 'the root (its clip pose, its particle off the X axis) is not held to its tip')
        pine.put(MATS + C.MATRIX_BASE + 22 * 0x40, joint_matrix((0.1, 0.6, 0.0), (0.0, -1.0, 0.0)))   # buki_2's clip pose
        d = sample()
        self.assertAlmostEqual(C.joints_off(d['matrices'], d['springs'], d['joints'], 1, 0.4), np.hypot(0.5, 0.5), places=5)
        self.assertFalse(C.in_sync(d))
        # regression: the capture kept it (P == N) and only the readers dropped it
        self.assertEqual(C.reject(C.sample_batch(lay).run(pine), lay), 'matrices')
        for mode, weight in ((0, 0.4), (1, 0.0)):         # the clip branch: the commit leaves the clip pose
            self.assertEqual(C.joints_off(d['matrices'], d['springs'], d['joints'], mode, weight), 0.0)
        pine.put(MATS + C.MATRIX_BASE + 22 * 0x40, bytes(0x40))                                         # no matrix
        d = sample()
        self.assertEqual(C.joints_off(d['matrices'], d['springs'], d['joints'], 1, 0.4), float('inf'))

    def test_a_new_round_starts_a_run(self):
        # regression: the counter +0x4388 restarts every round; swing_joints_ivy3.json read 8..1579, then 0..7 of the next
        # round, and paired by counter the next round's 7 went with the first round's 8; nor did the next round's values
        # seen before get kept
        pine = Rounds()
        world(pine)
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        pine.seq = [5, 6, 6, 7, 1, 2, 5, 6]
        out, torn = C.capture(pine, lay, 7, 2.0)
        cs = [f['counter'] for f in out]
        self.assertEqual((cs, torn), ([5, 6, 7, 1, 2, 5, 6], 0))
        self.assertEqual(C.runs(cs), [0, 0, 0, 1, 1, 1, 1])
        self.assertEqual(C.runs([8, 9, 0, 1, 0]), [0, 0, 1, 1, 2])

    def test_the_replay_counts_the_phases_time_and_ends_with_the_phase(self):
        # the fighters' counters stand still under the K.O. replay: the layout's `clock` names the frames, and `phases` ends the run
        class Phase(FakePine):
            """Every sample sees the next (phase, time) of `seq`."""
            seq: list = []

            def call(self, payload):
                if self.seq:
                    self.put(B['phase'], struct.pack('<II', *self.seq.pop(0)))
                return super().call(payload)

        pine = world(Phase())
        lay = dict(C.discover(pine, 'B03', 1, poll=0.01), clock=B['phase'] + 4)
        pine.seq = [(4, 7), (4, 7), (4, 8), (4, 9), (5, 0), (4, 1)]
        frames, torn = C.capture(pine, lay, 100, 5.0, phases=(C.REPLAY_PHASE,))
        self.assertEqual(([f['counter'] for f in frames], torn), ([7, 8, 9], 0))
        self.assertEqual(pine.seq, [(4, 1)])                 # nothing is read after the phase

    def test_a_sample_read_before_the_commit_is_read_again(self):
        # regression: 5-12 % of every capture's kept samples held a matrix array of another pass; the capture took the
        # counter's first read with P == N and never looked at the array
        class Late(FakePine):
            """The array holds the pass's result from the second sample on."""
            reads = 0

            def call(self, payload):
                self.reads += 1
                plain_committed(self)
                if self.reads == 1:
                    self.put(MATS + C.MATRIX_BASE + 86 * 0x40, joint_matrix((0.1, 0.85, 0.2)))
                    self.put(MATS + C.MATRIX_BASE + 101 * 0x40, joint_matrix((0.2, 0.75, 0.2)))
                return super().call(payload)

        pine = Late()
        world(pine)
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        pine.reads = 0
        pine.put(B['phase'], struct.pack('<I', 2))
        dropped = {}
        out, torn = C.capture(pine, lay, 1, 2.0, dropped=dropped)
        self.assertEqual(([f['counter'] for f in out], torn), ([41], 1))
        self.assertEqual(dropped, {'matrices': dict(reads=1, counters=1, first=[41, 2], last=[41, 2])})
        self.assertTrue(C.in_sync(C.decode(dict(layout=lay), dict(counter=41, blocks={
            k: __import__('base64').b64decode(v) for k, v in out[0]['blocks'].items()}))))

    def test_the_reasons_a_sample_is_rejected_for(self):
        pine = maxi(world())
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        blocks = C.sample_batch(lay).run(pine)
        self.assertEqual(C.reject(dict(blocks, counter1=struct.pack('<I', 42)), lay), 'counter')
        self.assertEqual(C.reject(dict(blocks, matptr=struct.pack('<I', MATS + 0x40000)), lay), 'array',
                         'decode would take buffer 0 for an array it does not know')
        pine.put(J2 + 0x250, struct.pack('<I', B['spring_vt']))      # another object where a joint spring was
        self.assertEqual(C.reject(C.sample_batch(lay).run(pine), lay), 'gone')

    def test_one_uncommitted_spring_among_committed_ones_is_not_in_sync(self):
        # regression: plain_off took the median, so a sample read in the middle of the pass passed with some springs off
        # (swing_joints_ivy5.json: 26 of 1,996 kept samples, up to 0.23 m)
        pine = world()
        sp3 = 0x810c00
        pine.put(CHAIN + 0x48, b'\3')
        pine.put(SP2 + 0x14, struct.pack('<I', sp3))
        pine.put(sp3, spring(102, 0, (0.25, 0.9, 0.2), (0.25, 0.9, 0.2)))
        # a weapon spring's matrix holds the weapon's scale on its axes: no outlier
        pine.put(MATS + C.MATRIX_BASE + 102 * 0x40, joint_matrix((0.1, 0.9, 0.2), (1.03, 0.0, 0.0)))
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        self.assertEqual(lay['springs'], [SP1, SP2, sp3])
        self.assertIsNone(C.reject(C.sample_batch(lay).run(pine), lay))
        pine.put(MATS + C.MATRIX_BASE + 102 * 0x40, joint_matrix((0.1, 0.9, 0.2), (0.0, 1.0, 0.0)))   # not yet committed
        self.assertEqual(C.reject(C.sample_batch(lay).run(pine), lay), 'matrices')

    def test_a_layout_that_is_gone_ends_the_capture(self):
        # swing_joints_ivy4.json ran to its timeout after the bout and counted 21,829 rejected reads of no state at all
        pine = world()
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        pine.put(SP1 + 0x250, bytes(4))
        dropped = {}
        out, torn = C.capture(pine, lay, 5, 60.0, dropped=dropped)
        self.assertEqual((out, torn, dropped['gone']['reads']), ([], C.LOST_LIMIT, C.LOST_LIMIT))

    def test_the_capture_and_the_replay_take_the_same_arrays(self):
        # regression: the capture rejected at 1e-5 m what test_swing.gd accepts up to its SYNC_TOL 2e-5, losing those frames
        pine = world()
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        for off, why in ((1.5e-5, None), (3e-5, 'matrices')):
            pine.put(MATS + C.MATRIX_BASE + 86 * 0x40 + 0x30, struct.pack('<f', 0.1 + off))
            self.assertEqual(C.reject(C.sample_batch(lay).run(pine), lay), why, off)
        gd = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'remake', 'tests', 'test_swing.gd')
        with open(gd) as f:
            self.assertIn('const SYNC_TOL := 2e-5 ', f.read())
        self.assertEqual(C.SYNC_TOL, 2e-5)

    def test_pokes_are_written_before_every_read(self):
        class Writable(FakePine):
            writes = 0

            def call(self, payload):
                if payload[0] == WRITE16:
                    self.writes += 1
                    self.put(struct.unpack_from('<I', payload, 1)[0], payload[5:])
                    return b''
                return super().call(payload)

        pine = Writable()
        world(pine)
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        out, _ = C.capture(pine, lay, 1, 2.0, fighter_struct=True, pokes=[C.parse_poke('0x257c:2:8')])
        fighter = __import__('base64').b64decode(out[0]['blocks']['fighter'])
        self.assertEqual((struct.unpack_from('<H', fighter, 0x257c)[0], pine.writes), (8, 1))
        for bad in ('0x257c:2', '0x257c:3:8', '0x257c:1:256', '-1:1:0', 'a:b:c'):
            with self.assertRaises(ValueError, msg=bad):
                C.parse_poke(bad)

    def test_a_layout_without_joints_reads_as_before(self):
        pine = world()
        lay = C.discover(pine, 'B03', 1, poll=0.01)
        del lay['joints']                                # a capture of 2026-10
        keys = [k for k, _, _ in C.sample_batch(lay).ranges]
        self.assertNotIn('joint_ctl', keys)
        d = C.decode(dict(layout=lay), dict(counter=41, blocks=C.sample_batch(lay).run(pine)))
        self.assertEqual((d['joints'], d['joint_mode'], d['joint_weight']), ([], None, None))

    def test_wrong_vtable_is_an_error(self):
        pine = world()
        pine.put(SP2 + 0x250, struct.pack('<I', 0x1234))
        with self.assertRaises(RuntimeError):
            C.discover(pine, 'B03', 1, poll=0.01)


if __name__ == '__main__':
    unittest.main()
