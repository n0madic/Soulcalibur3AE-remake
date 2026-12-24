#!/usr/bin/env python3
"""Tests for smoke_capture.py on a synthetic image and EE memory; with SC3_B03_IMAGE the string tables of the real image,
with SC3_SMOKE_CAPTURE (+ SC3_B03_IMAGE) a capture checked against the rules.

    python3 -I tools/test_smoke_capture.py
    SC3_B03_IMAGE=work/ghidra/b03/sc3game_B03.bin SC3_SMOKE_CAPTURE=work/captures/smoke_select1.json python3 -I tools/test_smoke_capture.py
"""
import base64
import json
import os
import struct
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smoke_capture as S  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

STRINGS = 0x300000


class WritePine(FakePine):
    """FakePine that also applies WRITE32 requests (opcode, u32 address, u32 value)."""

    def call(self, payload):
        from pine_dump import WRITE32
        if payload and payload[0] == WRITE32:
            self.calls += 1
            for i in range(0, len(payload), 9):
                assert payload[i] == WRITE32
                a, v = struct.unpack_from('<II', payload, i + 1)
                self.mem[a:a + 4] = struct.pack('<I', v)
            return b''
        return super().call(payload)
SIZES = (2.1, 1.9, 0.95, 0.0, 2.125, 2.0, 1.5, 0.0)


def string(letter, records):
    """An emitter string: letter, count at byte 3, records (sx, sy, sz, w, ox, oy, oz, bone) as bytes."""
    out = bytes([ord(letter), 0, 0, len(records)])
    for r in records:
        out += struct.pack('3B5b', *r)
    return out


class FakeImage:
    def __init__(self):
        self.img = bytearray(0x3e0000)
        self.next = STRINGS
        struct.pack_into('8f', self.img, S.LAYER_SIZES - S.IMAGE_BASE, *SIZES)

    def word(self, addr, value):
        struct.pack_into('<I', self.img, addr - S.IMAGE_BASE, value)

    def add(self, data):
        addr = self.next
        self.img[addr - S.IMAGE_BASE:addr - S.IMAGE_BASE + len(data)] = data
        self.next += (len(data) + 15) & ~15
        return addr


BODY_A = string('A', [(10, 20, 30, 0, 0, 5, 0, 3), (8, 8, 8, -2, 1, 2, 3, 0x50)])
BODY_B = string('C', [(40, 10, 10, 1, -4, 0, 4, 14)])
WEAPON_A = string('A', [(5, 5, 50, 0, 0, 0, 10, 23)])
WEAPON_B = string('B', [(6, 6, 6, 0, 0, 0, 0, 24), (7, 7, 7, 0, 0, 0, 0, -24)])


def fake_image():
    f = FakeImage()
    a, b, bad = f.add(BODY_A), f.add(BODY_B), f.add(b'\x00\x00\x00\x00')
    wa, wb = f.add(WEAPON_A), f.add(WEAPON_B)
    for fid in range(S.BODY_IDS):
        for v in range(S.BODY_VARIANTS):
            f.word(S.BODY_TABLE + 4 * (fid * 4 + v), bad)
    f.word(S.BODY_TABLE, a)
    f.word(S.BODY_TABLE + 4 * (3 * 4 + 1), b)          # id 3 variant 1
    for fid in range(S.WEAPON_IDS):
        for w in range(S.WEAPONS):
            f.word(S.WEAPON_TABLE + 4 * (fid * 9 + w), bad)
    f.word(S.WEAPON_TABLE, wa)
    f.word(S.WEAPON_TABLE + 4 * (3 * 9 + 2), wb)        # id 3 weapon 2
    row = S.WEAPON_ROWS
    f.word(row, 0x31)
    for w in range(7):
        f.word(row + 4 * (w + 1), wb if w == 1 else bad)
    f.word(row + 32, 0xff)
    return bytes(f.img)


def emitter(bone, size, offset, idx=0, preview=0x1000):
    """An emitter task as FUN_002677e8 + FUN_00266a38 leave it."""
    t = bytearray(S.TASK_SIZE)
    struct.pack_into('<H', t, S.T_FLAGS, 0)
    struct.pack_into('<h', t, S.T_INDEX, idx)
    struct.pack_into('<I', t, S.T_VTABLE, S.VT_EMITTER)
    struct.pack_into('<I', t, S.E_PREVIEW, preview)
    struct.pack_into('<I', t, S.E_BONE, bone)
    box = S.box_of(size)
    centre = np.float32(box[0] * S.CENTRE)
    struct.pack_into('<4f', t, S.E_BOX, *box)
    struct.pack_into('<3f', t, S.E_OFFSET, *offset)
    struct.pack_into('<f', t, S.E_CENTRE, centre)
    struct.pack_into('<3f', t, S.E_POINT, np.float32(offset[0]) + centre, offset[1], offset[2])
    return t


def layers(task, bone, sizes=np.array(SIZES, np.float32), addr=0x2000):
    box = S.f32s(bytes(task), S.E_BOX, 4)
    n, dense, psize = S.grid(box, bone, sizes)
    out = []
    for k in (2, 0, 1):
        la = bytearray(S.TASK_SIZE)
        struct.pack_into('<I', la, S.T_VTABLE, S.VT_LAYER)
        struct.pack_into('<H', la, S.L_COUNT, dense if k == 1 else n)
        struct.pack_into('<I', la, S.L_EMITTER, addr)
        struct.pack_into('<f', la, S.L_SIZE, psize[k])
        struct.pack_into('<I', la, S.L_LAYER, k)
        out.append(la)
    return out


def preview(side=0, fid=0, variant=0, body=2, weapon=1, state=1, step=-1, mats=0x80000):
    p = bytearray(S.TASK_SIZE)
    struct.pack_into('<I', p, S.T_VTABLE, S.VT_PREVIEW)
    struct.pack_into('<h', p, S.P_STATE, state)
    struct.pack_into('<I', p, S.P_MATS, mats)
    p[S.P_SIDE] = side
    struct.pack_into('<Hh', p, S.P_ID, fid, variant)
    struct.pack_into('<i', p, S.P_STEP, step)
    struct.pack_into('<ii', p, S.P_BODY_N, body, weapon)
    return p


class StringTests(unittest.TestCase):
    def test_decode_scales_and_folds_the_bone(self):
        r = S.decode(string('C', [(10, 20, 30, -3, 5, -6, 7, 12), (0, 0, 0, 0, 0, 0, 0, 0x50), (0, 0, 0, 0, 0, 0, 0, -0x45)]))
        self.assertEqual(r.shape, (3, 8))
        np.testing.assert_allclose(r[0], [0.15, 0.3, 0.45, -3, 0.075, -0.09, 0.105, 12], rtol=1e-6)
        self.assertEqual((r[1][7], r[2][7]), (0x110, -0x105))
        self.assertEqual([S.emitter_bone(v) for v in (12.0, 0x110, -0x105, 0x100)], [12, 0x10, 5, 0])

    def test_tables_fall_back_and_fold_the_variant(self):
        img = fake_image()
        self.assertEqual(S.body_string(img, 0, 0), BODY_A)
        self.assertEqual(S.body_string(img, 3, 1), BODY_B)
        self.assertEqual(S.body_string(img, 3, 9), BODY_B)          # 9 - 8
        self.assertEqual(S.body_string(img, 3, 5), BODY_A)          # above 3 -> 0, not lettered -> the first
        self.assertIsNone(S.body_string(img, 0x50, 0))
        self.assertEqual(S.weapon_string(img, 3, 2), WEAPON_B)
        self.assertEqual(S.weapon_string(img, 3, 9), WEAPON_A)      # above 8 -> 0
        self.assertEqual(S.weapon_string(img, 0x31, 1), WEAPON_B)   # the rows
        self.assertEqual(S.weapon_string(img, 0x31, 7), WEAPON_A)   # above 6 -> 0, not lettered
        self.assertEqual(S.weapon_string(img, 0x2a, 1), WEAPON_A)   # 0x28 .. 0x2f -> id 0, weapon 0


class EmitterTests(unittest.TestCase):
    sizes = np.array(SIZES, np.float32)

    def test_grid(self):
        n, dense, size = S.grid(np.array([0.21, 0.1, 0.1, 0], np.float32), 3, self.sizes)
        self.assertEqual((n, dense), (6, 7))
        np.testing.assert_allclose(size, [0.105 * 1.9, 0.105 * 0.95, 0.105 * 2.1], rtol=1e-6)
        n, dense, size = S.grid(np.array([3.0, 0.1, 0.1, 0], np.float32), 2, self.sizes)
        self.assertEqual((n, dense), (26, 26))
        np.testing.assert_allclose(size, [0.118125 * 2.0, 0.118125 * 1.5, 0.118125 * 2.125], rtol=1e-6)
        self.assertEqual(S.grid(np.array([0.01, 0.1, 0.1, 0], np.float32), 2, self.sizes)[0], 4)

    def test_check_emitter(self):
        size, off = np.array([0.3, 0.1, 0.2, -2], np.float32), np.array([0.01, 0.02, 0.03], np.float32)
        t = emitter(14, size, off)
        la = [bytes(x) for x in layers(t, 14)]
        self.assertEqual(S.check_emitter(bytes(t), 14, size, off, self.sizes, la), [])
        struct.pack_into('<f', t, S.E_BOX + 4, 1.0)
        bad = S.check_emitter(bytes(t), 14, size, off, self.sizes, la)
        self.assertTrue(any(b.startswith('box') for b in bad))
        self.assertTrue(any('layers' in b for b in S.check_emitter(bytes(emitter(14, size, off)), 14, size, off,
                                                                   self.sizes, la[:2])))

    def test_scaled_and_trail(self):
        t = emitter(5, [0.2, 0.3, 0.4, 0], [0, 0, 0])
        raw = np.arange(16, dtype=np.float32).reshape(4, 4)
        struct.pack_into('<16f', t, S.E_RAW, *raw.ravel())
        scaled = raw.copy()
        scaled[:3] *= np.array([[0.2], [0.3], [0.4]], np.float32) * S.BOX_SCALE
        struct.pack_into('<16f', t, S.E_SCALED, *scaled.ravel())
        self.assertTrue(S.scaled_ok(bytes(t)))
        struct.pack_into('<f', t, S.E_SCALED, 99.0)
        self.assertFalse(S.scaled_ok(bytes(t)))
        m = np.eye(4, dtype=np.float32)
        m[3, :3] = (1.0, 2.0, 3.0)
        old = np.array([0.0, 0.0, 0.0], np.float32)
        new = S.transform(S.f32s(bytes(t), S.E_POINT, 3), m)[:3]
        k = np.float32(0.05)
        struct.pack_into('<f', t, S.E_K, k)
        struct.pack_into('<3f', t, S.E_POS, *(new + (np.float32(1) - k) * (old - new)))
        self.assertLess(S.trail_error(old, bytes(t), m), 1e-6)
        self.assertGreater(S.trail_error(old + 1, bytes(t), m), 0.5)

    def test_free_path_rise_and_factor(self):
        t = emitter(5, [0.2, 0.3, 0.4, 0], [0, 0, 0])
        m = np.eye(4, dtype=np.float32)
        m[3, :3] = (0.0, 1.0, 2.0)
        new = S.transform(S.f32s(bytes(t), S.E_POINT, 3), m)[:3]
        low = new - np.array([0.1, 0.0, 0.5], np.float32)                 # old z below new z: 0.96 of the way back
        struct.pack_into('<3f', t, S.E_POS, *(new + S.FREE_RISE * (low - new)))
        self.assertLess(S.free_error(low, bytes(t), m), 1e-6)
        high = new + np.array([0.1, 0.0, 0.5], np.float32)                # z fell: the factor +0x74
        struct.pack_into('<f', t, S.E_FACTOR, 0.25)
        struct.pack_into('<3f', t, S.E_POS, *(new + np.float32(0.25) * (high - new)))
        self.assertLess(S.free_error(high, bytes(t), m), 1e-6)
        self.assertGreater(S.free_error(low, bytes(t), m), 0.01)

    def test_parse_presses(self):
        self.assertEqual(S.parse_presses('1.5:0x8000:0.2,@4:0x0400:0.3:2'),
                         [(1.5, 0x8000, 0.2, False, 1), (4.0, 0x400, 0.3, True, 2)])
        with self.assertRaises(ValueError):                 # press() knows players 1 and 2 only
            S.parse_presses('0:0x8000:0.3:3')

    def test_weapon_rows_take_the_first_match(self):
        img = bytearray(fake_image())
        row = S.WEAPON_ROWS + 4 * S.ROW_WORDS                # a second row for id 0x31 after the first one
        struct.pack_into('<I', img, row - S.IMAGE_BASE, 0x31)
        for w in range(7):
            struct.pack_into('<I', img, row + 4 * (w + 1) - S.IMAGE_BASE, S.image_word(bytes(img), S.WEAPON_TABLE))
        struct.pack_into('<I', img, row + 4 * S.ROW_WORDS - S.IMAGE_BASE, 0xff)
        self.assertEqual(S.weapon_string(bytes(img), 0x31, 1), WEAPON_B)

    def test_press_writes_only_while_on(self):
        p = WritePine()
        pr = S.parse_presses('1:0x8000:0.5,@2:0x0400:0.5')
        S.press(p, pr, 0.5)
        self.assertEqual(p.calls, 0)
        S.press(p, pr, 1.2)
        self.assertEqual(struct.unpack_from('<III', p.mem, S.PAD_P1), (0x8000, 0x8000, 0))
        self.assertEqual(struct.unpack_from('<I', p.mem, S.PAD_P1 + 0xc)[0], 0x8000)
        S.press(p, pr, 3.0)                                 # no smoke yet: the anchored press waits
        self.assertEqual(p.calls, 1)
        S.press(p, pr, 3.0, 0.8)
        self.assertEqual(struct.unpack_from('<I', p.mem, S.PAD_P1)[0], 0x0400)
        S.press(p, pr, 1.2, 0.8)                            # the menu press stops once smoke was seen
        self.assertEqual(p.calls, 2)
        S.press(p, S.parse_presses('0:0x8000:1:2'), 0.5)    # player 2's block
        self.assertEqual(struct.unpack_from('<I', p.mem, S.PAD_P1 + S.PAD_STRIDE)[0], 0x8000)
        self.assertEqual(S.parse_presses(''), [])

    def test_box_keeps_w(self):
        np.testing.assert_allclose(S.box_of([0.4, 0.8, 1.6, 3.0]), [0.25, 0.5, 1.0, 3.0])


def synthetic_capture() -> dict:
    """Two polls of one preview (P1, id 0, variant 0: BODY_A + WEAPON_A) with its first emitter attached."""
    recs = np.concatenate([S.decode(BODY_A), S.decode(WEAPON_A)])
    records = bytearray(2 * S.RECORDS_SIDE)
    records[:recs.nbytes] = recs.tobytes()
    pv = preview(body=2, weapon=1)
    rec = recs[0]
    t = emitter(S.emitter_bone(rec[7]), rec[0:4], rec[4:7], idx=0)
    la = layers(t, S.emitter_bone(rec[7]), addr=0x2000)
    m = np.eye(4, dtype=np.float32)
    frames = []
    old = np.array([0.5, 0.5, 0.5], np.float32)
    for f, (c, kk) in enumerate(((5, 0.0025), (6, 0.00375))):
        m[3, :3] = (0.1 * f, 1.0, 0.0)
        struct.pack_into('<i', t, S.E_FRAMES, c)
        struct.pack_into('<f', t, S.E_K, kk)
        new = S.transform(S.f32s(bytes(t), S.E_POINT, 3), m)[:3]
        pos = old if f == 0 else new + (np.float32(1) - np.float32(kk)) * (old - new)
        struct.pack_into('<3f', t, S.E_POS, *pos)
        old = S.f32s(bytes(t), S.E_POS, 3)
        tasks = [dict(addr=0x1000, kind='preview', clean=True, bytes=S.b64(bytes(pv))),
                 dict(addr=0x2000, kind='emitter', clean=True, bytes=S.b64(bytes(t)), matrix=S.b64(m.tobytes()))]
        tasks += [dict(addr=0x3000 + 0x190 * i, kind='layer', clean=True, bytes=S.b64(bytes(x))) for i, x in enumerate(la)]
        frames.append(dict(time=f / 60, records=S.b64(bytes(records)), weapons=[0, 0], tasks=tasks))
    return dict(build='B03', torn=0, frames=frames)


TORN_POLLS = (([-1, 5], [0, 0], 1.0, False), ([3, 6], [0, 0], 1.0, False), ([4, 7], [0, 0], 1.5, True))


def free_capture(polls=TORN_POLLS) -> dict:
    """Polls (counters, weapons, bone z, stepped) of a preview on side 1 in state 4 with +0x52 set (the free path); a stepped
    poll moves the box 0.96 of the way back toward the bone's point (it rises), the others keep it.  The default: poll 0
    straddled a frame (side 0's counter torn) and its emitter already holds the next frame under side 1's old counter, so poll
    1 shows the same position one count later (capture 5's polls 216 / 217); poll 1 -> 2 is a clean step."""
    recs = np.concatenate([S.decode(BODY_A), S.decode(WEAPON_A)])
    records = bytearray(2 * S.RECORDS_SIDE)
    records[:recs.nbytes] = recs.tobytes()
    pv = preview(side=1, state=4)
    struct.pack_into('<h', pv, S.P_UPDATE, 1)
    records = bytes(records[S.RECORDS_SIDE:]) + bytes(records[:S.RECORDS_SIDE])     # side 1's buffer
    t = emitter(5, [0.2, 0.3, 0.4, 0], [0, 0, 0])
    frames = []
    pos = np.array([0.5, 0.5, 0.5], np.float32)
    for f, (counters, weapons, z, stepped) in enumerate(polls):
        m = np.eye(4, dtype=np.float32)
        m[3, :3] = (0.0, 1.0, z)
        if stepped:
            new = S.transform(S.f32s(bytes(t), S.E_POINT, 3), m)[:3]
            pos = new + S.FREE_RISE * (pos - new)
        struct.pack_into('<3f', t, S.E_POS, *pos)
        tasks = [dict(addr=0x1000, kind='preview', clean=True, bytes=S.b64(bytes(pv))),
                 dict(addr=0x2000, kind='emitter', clean=True, bytes=S.b64(bytes(t)), matrix=S.b64(m.tobytes()))]
        frames.append(dict(time=f / 60, records=S.b64(records), weapons=weapons, counters=counters, tasks=tasks))
    return dict(build='B03', torn=1, frames=frames)


class PoolTests(unittest.TestCase):
    def test_pool_use_counts_the_live_and_the_used_nodes(self):
        ee = bytearray(0x700000)
        struct.pack_into('<I', ee, S.MANAGER_PTR, 0x600000)
        base = S.pool_base(0x600000)
        for i in range(S.TASKS):
            struct.pack_into('<H', ee, base + S.TASK_SIZE * i + S.T_FLAGS, S.FREE)
        for i, flags in ((1, 3), (2, 3), (511, S.FREE)):          # two alive, one freed again
            struct.pack_into('<H', ee, base + S.TASK_SIZE * i + S.T_FLAGS, flags)
            struct.pack_into('<I', ee, base + S.TASK_SIZE * i + S.T_VTABLE, 0x4b4728)
        self.assertEqual(S.pool_use(bytes(ee)), (2, 3))


class CheckTests(unittest.TestCase):
    def test_torn_poll_is_not_a_free_step(self):
        rep = S.check(free_capture(), fake_image())
        self.assertFalse(rep.failed(), rep)
        self.assertEqual((rep.free_ok, rep.free_bad, rep.still_ok), (1, 0, 0))

    def test_torn_poll_before_a_zero_counter(self):
        # side 1's fighter still loading (counter 0): the torn poll's -1 must not pair with it as one frame
        rep = S.check(free_capture((([-1, 0], [0, 0], 1.0, False), ([3, 0], [0, 0], 1.0, False))), fake_image())
        self.assertFalse(rep.failed(), rep)
        self.assertEqual((rep.free_ok, rep.free_bad), (0, 0))

    def test_side_without_fighter_keeps_the_polls_settled(self):
        # side 0 has no select fighter (weapon word -1, counter never read): side 1's steps still count
        polls = (([-1, 5], [-1, 0], 1.0, False), ([-1, 6], [-1, 0], 1.5, True), ([-1, 7], [-1, 0], 2.0, True))
        rep = S.check(free_capture(polls), fake_image())
        self.assertFalse(rep.failed(), rep)
        self.assertEqual((rep.free_ok, rep.free_bad), (2, 0))

    def test_synthetic_capture_passes(self):
        img = fake_image()
        rep = S.check(synthetic_capture(), img)
        self.assertFalse(rep.failed(), rep)
        self.assertEqual((rep.checked, rep.trail_ok, rep.layers), (1, 1, 3))
        self.assertEqual(rep.records, {'side 0 id 0x0 variant 0 weapon 0': 'ok (3)'})

    def test_wrong_records_fail(self):
        img = fake_image()
        cap = synthetic_capture()
        for fr in cap['frames']:
            records = bytearray(base64.b64decode(fr['records']))
            struct.pack_into('<f', records, 2 * S.RECORD_SIZE, 0.5)     # the weapon record's size x
            fr['records'] = S.b64(bytes(records))
        rep = S.check(cap, img)
        self.assertTrue(rep.failed())
        self.assertEqual(list(rep.records.values()), ['records differ at [2]'])

    def test_capture_reads_tasks_records_and_bone_slots(self):
        p = FakePine()
        manager = 0x500000
        base = S.pool_base(manager)
        p.put(S.MANAGER_PTR, struct.pack('<I', manager))
        p.mem[base:base + S.TASKS * S.TASK_SIZE] = b'\xff' * (S.TASKS * S.TASK_SIZE)
        pv_addr, em_addr = base, base + S.TASK_SIZE
        p.put(pv_addr, bytes(preview(mats=0x600000)))
        p.put(em_addr, bytes(emitter(7, [0.1, 0.1, 0.1, 0], [0, 0, 0], preview=pv_addr)))
        p.put(0x600000 + 7 * S.SLOT_SIZE, struct.pack('<16f', *range(16)))
        p.put(S.SELECT_FIGHTERS, struct.pack('<II', 0x700000, 0))
        p.put(0x700000 + S.F_WEAPON, struct.pack('<H', 4))
        p.put(S.RECORDS, b'\x01' * 8)
        cap = S.capture(p, 0.05)
        self.assertGreater(len(cap['frames']), 0)
        fr = cap['frames'][0]
        self.assertEqual(fr['weapons'], [4, -1])
        kinds = {t['addr']: t for t in fr['tasks']}
        self.assertEqual({t['kind'] for t in kinds.values()}, {'preview', 'emitter'})
        self.assertTrue(all(t['clean'] for t in kinds.values()))
        m = np.frombuffer(base64.b64decode(kinds[em_addr]['matrix']), '<f4')
        self.assertEqual(list(m), list(range(16)))
        self.assertEqual(base64.b64decode(fr['records'])[:8], b'\x01' * 8)

    def test_capture_sets_free_play_only_when_asked(self):
        for free_play, want in ((False, 0), (True, 1)):
            p = WritePine()
            manager = 0x600000                      # the pool (0x6001a0 ..) inside the fake memory, clear of the FREE PLAY word
            p.put(S.MANAGER_PTR, struct.pack('<I', manager))
            base = S.pool_base(manager)
            p.mem[base:base + S.TASKS * S.TASK_SIZE] = b'\xff' * (S.TASKS * S.TASK_SIZE)
            S.capture(p, 0.01, free_play=free_play)
            self.assertEqual(struct.unpack_from('<I', p.mem, S.FREE_PLAY)[0], want)


IMAGE = os.environ.get('SC3_B03_IMAGE')
CAPTURE = os.environ.get('SC3_SMOKE_CAPTURE')


@unittest.skipUnless(IMAGE, 'SC3_B03_IMAGE not set')
class RealImageTests(unittest.TestCase):
    def test_tables_decode(self):
        with open(IMAGE or '', 'rb') as f:
            img = f.read()
        np.testing.assert_allclose(S.f32s(img, S.LAYER_SIZES - S.IMAGE_BASE, 8), SIZES, rtol=1e-6)
        self.assertEqual(len(S.decode(S.body_string(img, 0, 0) or b'')), 16)
        for fid in range(S.BODY_IDS):
            for v in range(S.BODY_VARIANTS):
                s = S.body_string(img, fid, v) or b''
                self.assertTrue(0x41 <= s[0] <= 0x5a)
                bones = [S.emitter_bone(b) for b in S.decode(s)[:, 7] if b > 0]
                self.assertTrue(all(1 <= b <= 31 for b in bones), (fid, v, bones))

    @unittest.skipUnless(CAPTURE, 'SC3_SMOKE_CAPTURE not set')
    def test_capture_matches(self):
        with open(IMAGE or '', 'rb') as f:
            img = f.read()
        with open(CAPTURE or '') as f:
            cap = json.load(f)
        rep = S.check(cap, img)
        self.assertFalse(rep.failed(), json.dumps(S.asdict(rep), indent=1))
        self.assertGreater(rep.checked, 0)
        # state 1 lasts a frame or two on a fast load (capture 4 has none): any timed step of the box counts
        self.assertGreater(rep.trail_ok + rep.free_ok + rep.still_ok, 0)


if __name__ == '__main__':
    unittest.main()
