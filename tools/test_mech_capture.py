#!/usr/bin/env python3
"""Tests for mech_capture.py on a synthetic memory; with SC3_MECH_CAPTURE a capture's structure (every object of a known kind on a
bone of the weapon, ticks next to each other).  The mechanisms against the port: remake/tests/test_weapon_mech.gd.

    python3 -I tools/test_mech_capture.py
    SC3_MECH_CAPTURE=work/captures/mech_attract3.json python3 -I tools/test_mech_capture.py
"""
import base64
import json
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mech_capture as M  # noqa: E402
from pine_dump import READ64, WRITE16, WRITE32  # noqa: E402
from trail_capture import TITLE_SCENE  # noqa: E402

P1, P2 = M.FIGHTERS
ITEM = 0x700000                              # the synthetic helper list


class Memory:
    """Batched READ64, WRITE16 and WRITE32 on a sparse byte memory; `writes` keeps (address, value) of the writes."""

    def __init__(self):
        self.mem = bytearray(0x2000000)      # the EE's 32 MiB
        self.writes: list[tuple[int, int]] = []

    def put(self, addr: int, fmt: str, *values) -> None:
        struct.pack_into('<' + fmt, self.mem, addr, *values)

    def call(self, payload: bytes) -> bytes:
        out, i = bytearray(), 0
        while i < len(payload):
            op, a = struct.unpack_from('<BI', payload, i)
            if op == READ64:
                out += self.mem[a:a + 8]
                i += 5
                continue
            fmt = {WRITE16: 'H', WRITE32: 'I'}[op]
            v = struct.unpack_from('<' + fmt, payload, i + 5)[0]
            self.put(a, fmt, v)
            self.writes.append((a, v))
            i += 5 + struct.calcsize(fmt)
        return bytes(out)


def helpers(pine: Memory, fighter: int, classes: list[int]) -> list[int]:
    """A weapon helper list of these classes; -> its objects' addresses."""
    at = [ITEM + M.OBJECT * k for k in range(len(classes))]
    pine.put(fighter + M.F_CTX + M.CTX_COUNT, 'h', len(classes))
    pine.put(fighter + M.F_CTX + M.CTX_HELPERS, 'I', at[0] if at else 0)
    for k, a in enumerate(at):
        pine.put(a + M.O_BONE, 'hhI', 180 + k, 179, at[k + 1] if k + 1 < len(at) else 0)
        pine.put(a + M.O_CLASS, 'I', classes[k])
    return at


class Synthetic(unittest.TestCase):
    def test_walk_keeps_the_mechanisms_alone(self):
        pine = Memory()
        spin, other, lid = 0x4b2848, 0x4b0000, 0x4b2888
        at = helpers(pine, P1, [spin, other, lid])
        self.assertEqual(M.walk(pine, P1), [at[0], at[2]])
        self.assertEqual(M.walk(pine, P2), [])
        pine.put(at[2] + M.O_NEXT, 'I', at[0])                 # a list that runs in a circle ends at its count
        self.assertEqual(M.walk(pine, P1), [at[0], at[2]])

    def test_record_and_summary(self):
        pine = Memory()
        at = helpers(pine, P1, [0x4b2828])
        arrays = [0x500000, 0x510000]
        for s, f in enumerate(M.FIGHTERS):
            pine.put(f + M.F_COUNTER, 'I', 77)
            pine.put(f + M.F_ARRAY, 'I', arrays[s])
        pine.put(P1 + M.F_VALUES + 2 * 35, '4H', 1, 2, 3, 4)
        pine.put(P1 + M.F_CTX + M.CTX_BLOCK, 'I', 178)
        pine.put(P1 + M.F_CTX + M.CTX_SPINS, '2I', 0x11, 0x22)
        pine.put(P1 + M.F_CTX + M.CTX_SCISSORS, 'I', 0x33)
        pine.put(arrays[0] + M.BONES + M.MATRIX * 180, 'f', 5.0)
        pine.put(arrays[0] + M.BONES + M.MATRIX * 179, 'f', 6.0)
        pine.put(M.G_PHASE, 'I', 2)
        pine.put(M.G_MODE, 'h', 1)
        objects = [M.walk(pine, f) for f in M.FIGHTERS]
        self.assertEqual(objects, [at, []])
        got = M.sample(pine, objects, arrays, 0x600000)
        fr = M.record(got, M.bones(pine, got, objects, arrays), objects, 3)
        f = fr['fighters'][0]
        self.assertEqual((fr['counter'], fr['bout'], fr['mode'], fr['phase']), (77, 3, 1, 2))
        self.assertEqual((f['values'], f['block'], f['spins'], f['scissors'][0]), ([1, 2, 3, 4], 176, [0x11, 0x22], 0x33))
        self.assertEqual([struct.unpack_from('<f', base64.b64decode(m))[0] for m in f['slots'][0]], [5.0, 6.0])
        self.assertEqual(fr['fighters'][1]['objects'], [])
        rep = M.summary(dict(frames=[fr, dict(fr, counter=78), dict(fr, counter=80)], torn=1, bouts=3))
        self.assertEqual((rep['ticks'], rep['pairs'], rep['kinds'], rep['values']), (3, 1, {'P1 kind 20': 3}, {'P1 [1, 2, 3, 4]': 3}))

    def test_a_weapon_is_asked_for_once_when_the_sides_files_are_in(self):
        # regression: the mode block's weapon words never loaded a package; the setter FUN_001e1f90's words do
        pine = Memory()
        forcer = M.WeaponForcer([5, 0x11], [2, -1])
        forcer.step(pine, TITLE_SCENE, M.BATTLE_SCENE)
        self.assertEqual((forcer.bouts, forcer.due), (1, {0}))
        pine.writes.clear()
        pine.put(P1 + M.F_LOAD, 'ii', M.LOADED, 3)             # the weapon's file is still on its way
        forcer.step(pine, M.BATTLE_SCENE, 0)
        self.assertEqual(pine.writes, [])
        pine.put(P1 + M.F_LOAD, 'ii', M.LOADED, M.LOADED)
        forcer.step(pine, M.BATTLE_SCENE, 0)
        self.assertEqual(pine.writes, [(P1 + M.F_WEAPON, 2), (P1 + M.F_WEAPON_ASKED, 2), (P1 + M.F_WEAPON_LOADED, 0xffff),
                                       (P1 + M.F_LOAD_MOTIONS, 1), (P1 + M.F_LOAD + 4, 1)])
        pine.put(P1 + M.F_LOAD, 'ii', M.LOADED, M.LOADED)      # loaded: not asked again in this bout
        forcer.step(pine, M.BATTLE_SCENE, 0)
        self.assertEqual((len(pine.writes), forcer.due), (5, set()))

    def test_poke_writes_what_differs(self):
        pine = Memory()
        M.poke(pine, 1, [0, 1, 2, 3], [0, 5, -1, 7])
        self.assertEqual(pine.writes, [(P2 + M.F_VALUES + 2 * 36, 5), (P2 + M.F_VALUES + 2 * 38, 7)])


@unittest.skipUnless(os.environ.get('SC3_MECH_CAPTURE'), 'SC3_MECH_CAPTURE not set')
class Captured(unittest.TestCase):
    def test_structure(self):
        for path in os.environ['SC3_MECH_CAPTURE'].split(','):
            with open(path) as f:
                cap = json.load(f)
            rep = M.summary(cap)
            self.assertGreater(rep['pairs'], rep['ticks'] / 4, path)      # the steps the port is checked on
            for fr in cap['frames']:
                for fi in fr['fighters']:
                    self.assertEqual(len(fi['objects']), len(fi['slots']))
                    for o in fi['objects']:
                        b = base64.b64decode(o)
                        self.assertIn(M.u32(b, M.O_CLASS), M.CLASSES)
                        self.assertGreaterEqual(M.s16(b, M.O_BONE), fi.get('block', 0))             # (the first capture lacks it)


if __name__ == '__main__':
    unittest.main()
