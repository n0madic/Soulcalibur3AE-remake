#!/usr/bin/env python3
"""Unit tests for tools/force_commands.py on a synthetic motion pack.

    python3 -I tools/test_force_commands.py
"""
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import force_commands as F  # noqa: E402

CMD, CMD_PUSH, QUERY = 2, 3, 0
SCRIPT = 0x68                                    # behind the header (0x28) and one motion's record (0x40)
END = bytes([2])                                 # RET


def push(v):
    return bytes([9]) + struct.pack('>h', v)


def call(native, *args):
    return b''.join(push(a) for a in args) + bytes([F.OP_CALL, native, len(args)])


def pack(script):
    head = bytearray(SCRIPT)
    head[:4] = b'KH11'
    struct.pack_into('<HH', head, 0x18, 0, 1)
    struct.pack_into('<I', head, 0x28 + 0x38, SCRIPT)
    return bytes(head) + script


def calls(c0):
    return [(n, tuple(a)) for _, n, _, a in F.kh.calls_at(c0, SCRIPT)]


class Memory:
    """A Pine whose calls write words into `ram` and whose reads (`read` of swing_capture) come from it."""

    def __init__(self, ram):
        self.ram = ram

    def call(self, msg):
        for i in range(0, len(msg), 9):
            assert msg[i] == F.WRITE32
            at = struct.unpack_from('<I', msg, i + 1)[0]
            self.ram[at:at + 4] = msg[i + 5:i + 9]


class PatchTests(unittest.TestCase):
    def test_a_call_of_the_same_size_takes_its_place(self):
        c0 = pack(call(CMD, 1000, 1, 2) + END)
        new, used = F.patched(c0, [(6000, 23, 192)], every=1)
        self.assertEqual((len(new), used), (len(c0), [1]))
        self.assertEqual(calls(new), [(CMD, (6000, 23, 192))])

    def test_calls_merge_into_a_longer_one(self):
        c0 = pack(call(CMD, 1000, 1) + call(CMD_PUSH, 1000, 2) + END)          # 2 + 1 + 2 words: five
        new, used = F.patched(c0, [(5000, 24, 20, 17408, 136)], every=1)
        self.assertEqual((used, calls(new)), ([1], [(CMD_PUSH, (5000, 24, 20, 17408, 136))]))

    def test_the_least_used_call_first(self):
        c0 = pack(call(CMD, 1000, 1) + call(QUERY, 7) + call(CMD, 1000, 2) + END)
        new, used = F.patched(c0, [(5010, 5), (5015, 5)], every=1)
        self.assertEqual(used, [1, 1])
        self.assertIn((QUERY, (7,)), calls(new))                             # what is no command stays

    def test_one_run_in_every(self):
        code = b''.join(call(CMD, 1000, i) + call(QUERY, 7) for i in range(4))
        _, used = F.patched(pack(code + END), [(5010, 5)], every=2)
        self.assertEqual(used, [2])

    def test_calls_of_the_packs(self):
        code = call(CMD, 5010, 5) + call(CMD, 5010, 5) + call(CMD, 5023, 1) + call(CMD, 1000, 5) + call(QUERY, 5010) + END
        with tempfile.TemporaryDirectory() as d:
            c0 = pack(code)
            with open(os.path.join(d, '0001.bin'), 'wb') as f:                # a chunk container with one chunk
                f.write(struct.pack('<3I', 1, 12, 12 + len(c0)) + c0)
            self.assertEqual(F.command_calls(d), [(5010, 5)])                  # not 5023, not another command


class ForcerTests(unittest.TestCase):
    def test_calls_of_no_pack(self):
        with tempfile.TemporaryDirectory() as d:                              # 5007 / 5009 are in no script: given by hand
            forcer = F.Forcer(d, calls=[(5007, 0, 0x3c00, 0)], every=24)
            self.assertEqual((forcer.calls, forcer.every), ([(5007, 0, 0x3c00, 0)], 24))
            self.assertEqual((F.Forcer(d).calls, F.Forcer(d).every), ([], F.EVERY))

    def test_writes_each_pack_once(self):
        c0 = pack(b''.join(call(CMD, 1000, 5) + call(QUERY, 7) for _ in range(F.EVERY)) + END) + bytes(F.HEAD)
        at, fighters = 0x100, [0x8000, 0x8000 + F.F_PACK + 4]
        ram = bytearray(0x20000)
        ram[at:at + len(c0)] = c0
        struct.pack_into('<I', ram, fighters[0] + F.F_PACK, at)
        forcer = F.Forcer.__new__(F.Forcer)
        forcer.calls, forcer.every, forcer.packs, forcer.code = [(5010, 5)], F.EVERY, {c0[:F.HEAD]: ('0001', c0)}, {}
        was, builds = F.read, F.BUILDS
        F.read = lambda pine, a, n: bytes(pine.ram[a:a + n])
        F.BUILDS = {'B03': {'fighters': fighters}}
        try:
            pine = Memory(ram)
            self.assertEqual(forcer.step(pine), ['0001'])                     # the second fighter has no pack
            self.assertEqual(calls(bytes(ram[at:at + len(c0)])).count((CMD, (5010, 5))), 1)
            self.assertEqual(forcer.step(pine), [])
        finally:
            F.read, F.BUILDS = was, builds


if __name__ == '__main__':
    unittest.main()
