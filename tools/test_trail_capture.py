#!/usr/bin/env python3
"""Tests for trail_capture.py on synthetic fighter words, sampler tables and polls; with SC3_TRAIL_CAPTURE a capture's structure
(samplers, rings, matrices, records one frame apart).  The samplers against the port: remake/tests/test_trail_capture.gd.

    python3 -I tools/test_trail_capture.py
    SC3_TRAIL_CAPTURE=work/captures/trail_attract1.json python3 -I tools/test_trail_capture.py
"""
import base64
import json
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import trail_capture as T  # noqa: E402
from pine_dump import WRITE16  # noqa: E402


class RecordPine:
    """Records the WRITE16 requests (opcode, u32 address, u16 value) as (address, value) pairs."""

    def __init__(self):
        self.writes: list[tuple[int, int]] = []

    def call(self, payload: bytes) -> bytes:
        for i in range(0, len(payload), 7):
            assert payload[i] == WRITE16
            self.writes.append(struct.unpack_from('<IH', payload, i + 1))
        return b''


def head(slot: int, ring_head: int, state: int = 3) -> str:
    h = bytearray(T.S_HEAD)
    struct.pack_into('<HH', h, T.S_TRAIL_SLOT, slot, ring_head)
    h[T.T_STATE] = state
    return base64.b64encode(bytes(h)).decode()


def poll(heads: list[int], clean: bool = True, state: int = 3) -> dict:
    return dict(fighters=[dict(id=0xb, res=0xb, trail_res=0xb, variant=0), None],
                samplers=[dict(side=0, slot=0, addr=0x1000, clean=clean, head=head(0, h, state)) for h in heads])


class Synthetic(unittest.TestCase):
    def test_fighter_words(self):
        b = bytearray(T.F_VARIANT + 2 - T.F_ID)
        struct.pack_into('<Hhhh', b, 0, 0xe, 0xe, 0xe, 1)
        struct.pack_into('<h', b, T.F_VARIANT - T.F_ID, 3)
        self.assertEqual(T.fighter_words(bytes(b)), dict(id=0xe, res=0xe, trail_res=0xe, variant=3))

    def test_live_samplers(self):
        t = bytearray(T.SLOTS * T.ENTRY)
        struct.pack_into('<II', t, 0, 0x500000, 0x510000)
        struct.pack_into('<II', t, T.ENTRY * 9, 0, 0x520000)            # a master without its sampler
        struct.pack_into('<I', t, T.ENTRY * 23, 0x530000)
        self.assertEqual(T.live_samplers(bytes(t)), {0: 0x500000, 23: 0x530000})

    def test_array_slot(self):
        self.assertEqual(T.array_slot(0x3dd380, 0, 0), 0x3dd380 + 0x54d0)
        self.assertEqual(T.array_slot(0x3dd380, 2, 0x1f), 0x3dd380 + 0x54d0 + 0x8000 + 0x7c0)

    def test_first_springs(self):
        chains = [(0, [(3, 7)]), (2, [(0, 5), (1, 90), (2, 137)]), (1, [(3, 11)])]
        self.assertEqual(T.first_springs(chains), [137, 90], 'a chain with no count is passed over; the first spring holding '
                         'the bits, chain by chain')
        self.assertEqual(T.first_springs([(1, [(3, 4)])]), [4, 4], 'flags 3 hold both')
        self.assertEqual(T.first_springs([(1, [(0, 4)])]), [-1, -1])

    def test_summary(self):
        frames = [poll([5]), poll([4]), poll([2]), poll([1], clean=False), poll([1]), poll([0]), poll([15]), poll([13])]
        s = T.summary(dict(torn=1, frames=frames))
        self.assertEqual(s['samplers'], {'11/0': 8})
        self.assertEqual(s['records'], 4, 'a head one below the last clean one (5 -> 4, 2 -> 1, 1 -> 0, 0 -> 15) is a record; '
                         'a skip (4 -> 2, 15 -> 13) is not, a torn read is passed over')

    def test_summary_new_task(self):
        gone = dict(fighters=[dict(id=0xb, res=0xb, trail_res=0xb, variant=0), None], samplers=[])
        frames = [poll([2]), poll([1]), poll([0], state=T.T_NEW), poll([15]), poll([14])]
        self.assertEqual(T.summary(dict(torn=0, frames=frames))['records'], 2,
                         'a task not run yet at the same address (head 0, the old task left 1) is a new one: 1 -> 0 is no record')
        frames = [poll([2]), poll([1]), gone, poll([0]), poll([15])]
        self.assertEqual(T.summary(dict(torn=0, frames=frames))['records'], 2,
                         'a task absent from a kept poll is a new one when it comes back: 1 -> 0 is no record, 0 -> 15 is')

    def test_forcer(self):
        pine = RecordPine()
        f = T.Forcer([0xb, 0xe])
        f.step(pine, T.TITLE_SCENE, T.BATTLE_SCENE)
        n = len(pine.writes)
        self.assertIn((0x3dd380 + 0x2320, 0xb), pine.writes)
        self.assertIn((0x3fb500 + 0x2320, 0xe), pine.writes)
        f.step(pine, T.TITLE_SCENE, T.BATTLE_SCENE)
        self.assertEqual(len(pine.writes), n, 'once per pick')
        f.step(pine, T.BATTLE_SCENE, T.BATTLE_SCENE)
        f.step(pine, T.TITLE_SCENE, T.BATTLE_SCENE)
        self.assertEqual(f.bouts, 2, 'again at the next pick')


@unittest.skipUnless(os.environ.get('SC3_TRAIL_CAPTURE'), 'SC3_TRAIL_CAPTURE not set')
class RealCapture(unittest.TestCase):
    def test_capture(self):
        with open(os.environ['SC3_TRAIL_CAPTURE']) as f:
            cap = json.load(f)
        for fr in cap['frames'][:3000]:
            for e in fr['samplers']:
                h = base64.b64decode(e['head'])
                self.assertEqual(struct.unpack_from('<H', h, T.S_TRAIL_SLOT)[0], e['slot'])
                if 'rings' in e:
                    self.assertEqual(len(base64.b64decode(e['rings'])), T.RINGS_SIZE)
                self.assertEqual(len(e['matrices']), 3)
        self.assertGreater(T.summary(cap)['records'], 0)


if __name__ == '__main__':
    unittest.main()
