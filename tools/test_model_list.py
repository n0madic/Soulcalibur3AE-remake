#!/usr/bin/env python3
"""Unit tests for tools/model_list.py (a synthetic frame list in made-up EE memory, no save state).

    python3 -I -W error tools/test_model_list.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import light_packets as L  # noqa: E402
import model_list as M  # noqa: E402

EE_SIZE = 0x10000
SET0, SET1, SET0_END = 0x1000, 0x3000, 0x2000
STATIC = 0x6000                          # a model's static chain (a call target)
ARRAY = (0x8000, 0x9000)                 # side 2's matrix arrays
NOP = 0
SIGNAL = 0x60


def tag_bytes(qwc: int, tid: int, addr: int = 0, vif0: int = NOP, vif1: int = NOP) -> bytes:
    return struct.pack('<QII', qwc | tid << 28 | addr << 32, vif0, vif1)


def ad(reg: int, value: int) -> bytes:
    return struct.pack('<QQ', value, reg)


def gif_ad(n: int) -> bytes:
    """A GIF tag of n A+D writes (EOP, NREG 1, REGS 0xe)."""
    return struct.pack('<QQ', n | 1 << 15 | 1 << 60, 0xe)


class Frame:
    """EE memory written tag by tag."""

    def __init__(self):
        self.ee = bytearray(EE_SIZE)
        self.at = 0

    def put(self, a: int, b: bytes) -> None:
        self.ee[a:a + len(b)] = b

    def go(self, a: int) -> 'Frame':
        self.at = a
        return self

    def emit(self, b: bytes) -> int:
        a = self.at
        self.put(a, b)
        self.at += len(b)
        return a

    def direct(self, *writes: tuple[int, int]) -> None:
        self.emit(tag_bytes(1 + len(writes), M.CNT, vif1=M.DIRECT << 24 | 1 + len(writes)))
        self.emit(gif_ad(len(writes)) + b''.join(ad(r, v) for r, v in writes))

    def node(self) -> int:
        """A lit node: the UNPACK in the tag's second VIF word, its 19 qwords after the tag; returns the UNPACK's address."""
        a = self.emit(tag_bytes(L.QWORDS, M.CNT, vif1=L.UNPACK))
        self.emit(bytes(16 * L.QWORDS))
        return a + 12

    def material(self, alpha: int, test: int) -> None:
        """A kicked GS packet with the material's ALPHA_1 / TEST_1 in a V4-32 UNPACK payload, floats around it."""
        self.emit(tag_bytes(4, M.CNT, vif1=M.V4_32 << 24 | 4 << 16))
        self.emit(struct.pack('<4f', 1.0, 0.5, 0.25, 2.0) + ad(M.ALPHA_1, alpha) + ad(M.TEST_1, test)
                  + struct.pack('<4f', 3.0, 4.0, 5.0, 6.0))

    def end(self) -> None:
        """A piece's end: `end` with a GS SIGNAL after it (the interrupt starts the next piece)."""
        self.emit(tag_bytes(2, M.END, vif1=M.DIRECT << 24 | 2))
        self.emit(gif_ad(1) + ad(SIGNAL, 0x200000002))


def frame() -> tuple[bytes, dict]:
    """Set 0: ZMSK 0, P1's opaque node, a piece end, P2's skinned node with a call; a `next` to set 1: ZMSK 1, P2's blended node
    and an unowned one; a `next` back to set 0's buffer and the frame's last `end`."""
    f = Frame()
    f.go(SET0).direct((M.ZBUF_1, M.ZBUF_SCENE))
    n1 = f.node()
    f.material(0x0a, 0x50000)
    f.end()
    n2 = f.node()
    f.emit(tag_bytes(4, M.REF, ARRAY[0] + 0x40))             # one matrix of the node's palette
    f.emit(tag_bytes(0, M.CALL, STATIC))
    f.material(0x58, 0x50000)
    f.emit(tag_bytes(0, M.NEXT, SET1))
    f.put(STATIC, tag_bytes(0, M.RET))
    f.go(SET1).direct((M.ZBUF_1, M.ZBUF_SCENE | M.ZMSK))
    n3 = f.node()
    f.material(0x44, 0x5002d)
    f.node()                                                  # nobody's
    f.material(0x48, 0x50000)
    f.emit(tag_bytes(0, M.NEXT, SET0_END))
    f.go(SET0_END).emit(tag_bytes(0, M.END, M.FRAME_END + 8))
    return bytes(f.ee), {'n1': n1, 'n2': n2, 'n3': n3}


class Pieces(unittest.TestCase):
    def test_pieces_follow_ends_and_nexts(self):
        ee = frame()[0]
        heads = [p[0] for p in M.pieces(ee, SET0)]
        self.assertEqual(len(heads), 2, 'the end splits set 0; the nexts join set 1 and the frame end to the second piece')
        self.assertEqual(heads[0], SET0)
        tags = M.pieces(ee, SET0)[1][1]
        self.assertIn(M.CALL, [t[2] for t in tags])
        self.assertEqual(tags[-1][2], M.END)
        self.assertEqual(M.piece(ee, SET0_END)[0], -1, 'the end with 0x12345678 closes the list')

    def test_list_start_is_the_last_zbuf_write_before(self):
        ee, n = frame()
        self.assertEqual(M.list_start(ee, n['n1']), SET0)
        with self.assertRaises(ValueError):
            M.list_start(ee, SET0)

    def test_a_tag_outside_memory_stops_the_walk(self):
        f = Frame()
        f.go(SET0).emit(tag_bytes(0, M.NEXT, M.EE_END))
        self.assertIsNone(M.piece(bytes(f.ee), SET0)[0])
        with self.assertRaises(ValueError):
            M.pieces(bytes(f.ee), SET0)


class Events(unittest.TestCase):
    def test_registers_and_nodes_in_stream_order(self):
        ee, n = frame()
        ev = M.events(M.vif_words(ee, M.piece(ee, SET0)[1]))
        self.assertEqual(ev, [('zbuf', M.ZBUF_SCENE), ('node', n['n1']), ('alpha', 0x0a), ('test', 0x50000)])

    def test_floats_are_no_writes(self):
        f = Frame()
        f.go(SET0).emit(tag_bytes(2, M.CNT, vif1=M.V4_32 << 24 | 2 << 16))
        f.emit(struct.pack('<IIII', 0, 0x3f800000, M.ALPHA_1, 0) + struct.pack('<4f', 1.0, 2.0, 3.0, 4.0))
        f.emit(tag_bytes(0, M.END))
        self.assertEqual(M.events(M.vif_words(bytes(f.ee), M.piece(bytes(f.ee), SET0)[1])), [])


class Draws(unittest.TestCase):
    def test_sides_models_and_zmsk(self):
        ee, n = frame()
        ds = M.draws(ee, SET0, {n['n1']: (1, 23), n['n3']: (2, 5)}, [(2, *ARRAY)])
        self.assertEqual([(d.node, d.side, d.slot, d.zmsk) for d in ds],
                         [(n['n1'], 1, 23, 0), (n['n2'], 2, None, 0), (n['n3'], 2, 5, 1)])
        self.assertEqual(ds[1].model, STATIC >> 16)
        self.assertEqual([d.alphas for d in ds], [[0x0a], [0x58], [0x44]])
        self.assertEqual(ds[2].tests, [0x5002d])
        self.assertEqual(M.runs(ds), [((1, None, 0), ['o']), ((2, 0, 0), ['e']), ((2, None, 1), ['B'])])


if __name__ == '__main__':
    unittest.main()
