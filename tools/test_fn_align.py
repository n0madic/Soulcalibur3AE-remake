#!/usr/bin/env python3
"""Tests for fn_align.py on synthetic MIPS images.  Run: python3 -I tools/test_fn_align.py"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fn_align as fa  # noqa: E402


def lui(rt, imm):
    return 0x3C000000 | (rt << 16) | (imm & 0xFFFF)


def addiu(rt, rs, imm):
    return 0x24000000 | (rs << 21) | (rt << 16) | (imm & 0xFFFF)


def lw(rt, rs, imm):
    return 0x8C000000 | (rt << 16) | (rs << 21) | (imm & 0xFFFF)


def jal(target):
    return 0x0C000000 | ((target >> 2) & 0x3FFFFFF)


def beq(rs, rt, off):
    return 0x10000000 | (rs << 21) | (rt << 16) | (off & 0xFFFF)


JR_RA = 0x03E00008
NOP = 0


def make_func(tag, data_addr, callee):
    """A tiny function whose shape depends on `tag` (number of extra ALU ops) but not on addresses."""
    body = [addiu(29, 29, -16), lui(4, (data_addr + 0x8000) >> 16), addiu(4, 4, data_addr & 0xFFFF), lw(5, 4, 8)]
    body += [addiu(6, 5, i + 1) for i in range(tag)]           # shape marker
    body += [jal(callee), NOP, beq(5, 0, 2), NOP, addiu(29, 29, 16), JR_RA, NOP]
    return body


def image(funcs, base=fa.BASE):
    ws, ents = [], []
    for f in funcs:
        ents.append((base + 4 * len(ws), 4 * len(f), "f"))
        ws += f
    return struct.pack("<%dI" % len(ws), *ws), ents


class AlignTest(unittest.TestCase):
    def build(self, a_shift, drop=None, patch=None):
        a_funcs = [make_func(t, 0x480000 + 16 * t, 0x100100 + 8 * t) for t in range(1, 9)]
        b_funcs = [make_func(t, 0x480000 + 16 * t - a_shift, 0x100100 + 8 * t + 0x40) for t in range(1, 9)]
        if drop is not None:
            del b_funcs[drop]
        if patch is not None:
            b_funcs[patch] = make_func(20, 0x1234 * 16, 0x100400)   # a changed, longer function
        return image(a_funcs), image(b_funcs)

    def run_align(self, **kw):
        (a_img, a_ents), (b_img, b_ents) = self.build(0x600, **kw)
        a = fa.func_words(a_img, a_ents)
        b = fa.func_words(b_img, b_ents)
        return a, b, fa.align(a, b)

    def test_norm_masks_immediates_only(self):
        self.assertEqual(fa.norm(addiu(4, 4, 0x10)), fa.norm(addiu(4, 4, 0x7000)))
        self.assertNotEqual(fa.norm(addiu(4, 4, 1)), fa.norm(addiu(5, 4, 1)))
        self.assertEqual(fa.norm(jal(0x100100)), fa.norm(jal(0x200000)))
        self.assertEqual(fa.norm(beq(1, 2, 3)), fa.norm(beq(1, 2, 0x20)))

    def test_all_exact(self):
        _, _, m = self.run_align()
        self.assertEqual([(i, j) for i, j, *_ in m], [(k, k) for k in range(8)])
        self.assertTrue(all(s == "exact" for _, _, s, _ in m))

    def test_removed_function_keeps_order(self):
        _, _, m = self.run_align(drop=3)
        self.assertEqual([(i, j) for i, j, *_ in m], [(0, 0), (1, 1), (2, 2), (4, 3), (5, 4), (6, 5), (7, 6)])

    def test_rewritten_function_is_weak_match(self):
        a, b, m = self.run_align(patch=4)
        self.assertEqual(len(m), 8)
        st = {i: s for i, _, s, _ in m}
        self.assertEqual(st[4], "weak")                  # 5 vs 20 ALU ops: below MIN_SIM, still paired with its neighbours

    def test_data_map_from_lui_pairs(self):
        a, b, m = self.run_align()
        dm = fa.data_map(a, b, m)
        self.assertEqual(dm[0x480000 + 16], (0x480000 + 16 - 0x600, 1))

    def test_port_symbols(self):
        rows = fa.port_symbols({0x100100: (0x100140, "exact")}, {0x480010: 0x47fa10},
                               [(0x100100, "fn", "C", "n"), (0x480010, "var", "L", ""), (0x200000, "gone", "H", "")])
        self.assertEqual([r[1] for r in rows], ["0x00100140", "0x0047fa10", ""])
        self.assertEqual([r[4] for r in rows], ["exact", "data-map", "unmapped"])

    def test_lis_drops_crossing_anchor(self):
        self.assertEqual(fa.lis([(0, 0), (1, 5), (2, 1), (3, 2)]), [(0, 0), (2, 1), (3, 2)])


if __name__ == "__main__":
    unittest.main()
