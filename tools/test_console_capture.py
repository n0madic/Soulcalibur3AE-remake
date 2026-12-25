#!/usr/bin/env python3
"""Tests for console_capture.py on a synthetic ELF inside a synthetic disc image and on synthetic frames.

    python3 -I tools/test_console_capture.py
"""
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import console_capture as C  # noqa: E402

TEXT_OFF, TEXT_SIZE = 0x1000, 0x400000                     # up to the demonstrations' table 0x4eeaf8


def elf_image() -> bytes:
    """An ELF with one PT_LOAD of TEXT_SIZE bytes at 0x100000 from file offset 0x1000, the shipped words in place."""
    elf = bytearray(TEXT_OFF + TEXT_SIZE)
    elf[:4] = b'\x7fELF'
    struct.pack_into('<I', elf, 0x1c, 0x34)                     # e_phoff
    struct.pack_into('<HH', elf, 0x2a, 0x20, 1)                 # e_phentsize, e_phnum
    struct.pack_into('<5I', elf, 0x34, 1, TEXT_OFF, C.ELF_BASE, C.ELF_BASE, TEXT_SIZE)
    for addr, shipped, _ in C.patch_words(0xa1, 12, 13) + [(C.DEMO_TABLE, C.DEMO_TABLE_SHIPPED, 0)] + C.DEMO_COLOURS:
        struct.pack_into('<I', elf, TEXT_OFF + addr - C.ELF_BASE, shipped)
    elf[0x40:0x48] = b'SLUS-ID!'                                # unique bytes in the first sector
    return bytes(elf)


def frame_row(frame, rec0, rf0, clip0, cf0, body0=1, weapon0=1, stage=15, human=1):
    g = bytearray(0x80)
    struct.pack_into('<b', g, 0x16, human)
    struct.pack_into('<ii', g, 0x28, C.PHASE_SCENE, frame)
    st = bytearray(0x10)
    struct.pack_into('<i', st, 8, stage)
    row = {'g': g.hex(), 'st': st.hex(), 'slot': struct.pack('<h', 0xa0).hex(), 'ev': bytes(0x80).hex()}
    for k in (0, 1):
        c, p, d = bytearray(0x60), bytearray(0x160), bytearray(0x100)
        struct.pack_into('<H', c, 2, rec0 + 3 * k)
        struct.pack_into('<f', c, 8, rf0)
        struct.pack_into('<H', p, 2, clip0)
        struct.pack_into('<ff', p, 0x20, cf0, 500.0)
        struct.pack_into('<hh', d, 0x20, (14, 56)[k], 14)
        struct.pack_into('<ii', d, 0x34, body0 if k == 0 else 1 - body0, weapon0)
        row.update({'c%d' % k: c.hex(), 'p%d' % k: p.hex(), 'd%d' % k: d.hex()})
    return row


class PatchTest(unittest.TestCase):
    def test_words(self):
        w = dict((a, n) for a, _, n in C.patch_words(0xa0, 14, 56))
        self.assertEqual(w[C.SCENE_AT], 0x240400a0)               # li a0, 0xa0
        self.assertEqual(w[C.FIGHTER0_AT], 0x2413000e)            # li s3, 14
        self.assertEqual(w[C.FIGHTER1_AT], 0x24120038)            # li s2, 56
        self.assertEqual(w[0x19a5a0], 0x03e00008)                 # jr ra
        self.assertEqual(w[0x19a680], 0)                          # the DAT_004ed9a0 test gone
        with self.assertRaises(ValueError):
            C.patch_words(0x8000, 14, 56)

    def test_patch_image_twice(self):
        elf = elf_image()
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'disc.iso')
            with open(img, 'wb') as f:
                f.write(b'\0' * 5 * C.SECTOR + elf + b'\0' * C.SECTOR)
            self.assertEqual(C.patch_image(img, elf, C.patch_words(0xa0, 14, 56)), 5 * C.SECTOR)
            self.assertEqual(C.patch_image(img, elf, C.patch_words(0xa1, 12, 13)), 5 * C.SECTOR)   # the shipped scene again
            with open(img, 'rb') as f:
                out = f.read()[5 * C.SECTOR:5 * C.SECTOR + len(elf)]
            for addr, shipped, new in C.patch_words(0xa1, 12, 13):
                self.assertEqual(struct.unpack_from('<I', out, TEXT_OFF + addr - C.ELF_BASE)[0], new)
                self.assertEqual(new == shipped, addr in C.SHIPPED)   # the chooser stays patched

    def test_patch_refuses_other_code(self):
        elf = bytearray(elf_image())
        struct.pack_into('<I', elf, TEXT_OFF + 0x19a680 - C.ELF_BASE, 0x12345678)
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'disc.iso')
            with open(img, 'wb') as f:
                f.write(bytes(elf))
            with self.assertRaises(ValueError):
                C.patch_image(img, bytes(elf), C.patch_words(0xa0, 14, 56))

    def test_file_offset(self):
        self.assertEqual(C.file_offset(elf_image(), 0x19c39c), TEXT_OFF + 0x9c39c)
        with self.assertRaises(ValueError):
            C.file_offset(elf_image(), 0x50)


class DecodeTest(unittest.TestCase):
    def test_decode(self):
        fr = C.decode(frame_row(501, 0x11d2, 1.0, 0x3002, 1.0, body0=0))
        self.assertEqual((fr['phase'], fr['frame'], fr['human'], fr['stage'], fr['slot']), (C.PHASE_SCENE, 501, 1, 15, 0xa0))
        self.assertEqual(fr['side0']['record'], 0x11d2)
        self.assertEqual(fr['side1']['record'], 0x11d5)
        self.assertEqual((fr['side0']['clip'], fr['side0']['clip_frames']), (0x3002, 500.0))
        self.assertEqual((fr['side1']['id'], fr['side1']['resource']), (56, 14))
        self.assertEqual((fr['side0']['body'], fr['side1']['body'], fr['side0']['weapon']), (0, 1, 1))

    def test_summary(self):
        rows = [frame_row(1, 0x11d1, 1.0, 0x3001, 1.0), frame_row(2, 0x11d1, 2.0, 0x3001, 2.0),
                frame_row(501, 0x11d2, 1.0, 0x3002, 1.0, body0=0), frame_row(502, 0x11d2, 2.0, 0x3002, 3.0, body0=0)]
        lines = C.summary(rows)
        self.assertTrue(lines[0].startswith('frame 1 side 0: record 0x11d1 clip 0x3001'))
        self.assertIn('frame 501 side 0: record 0x11d2 clip 0x3002 (500 frames) id 14 resource 14 body 0 weapon 1', lines)
        self.assertTrue(lines[-1].endswith('record frame != clip frame on 2 side-frames [502, 502]'), lines[-1])
        self.assertIn('stage [15], human side [1], last phase frame 502', lines[-1])


def demo_row(mode, phase, frame, fid, x, z, facing=0.0, eye=(1.0, 2.0, 3.0), length=1660, stage=2, record=1, ctx=True):
    """A `demo` capture row: the battle block's mode / phase / frame / length, side 0's id, channel and placement, the eye."""
    g = bytearray(0x80)
    struct.pack_into('<h', g, 0x1e, mode)
    struct.pack_into('<iii', g, 0x28, phase, frame, length)
    st = bytearray(0x10)
    struct.pack_into('<i', st, 8, stage)
    d, c, pl = bytearray(0x100), bytearray(0x60), bytearray(0x60)
    struct.pack_into('<h', d, 0x20, fid)
    struct.pack_into('<h', d, 0x56, 1)          # +0x2156 (+0x215a next to it holds something else: 14 in the theatre)
    struct.pack_into('<H', c, 2, record)
    struct.pack_into('<f', c, 8, float(frame))
    struct.pack_into('<f', pl, 4, facing)
    struct.pack_into('<3f', pl, 0x50, x, 0.0, z)
    row = {'g': g.hex(), 'st': st.hex(), 'd0': d.hex(), 'c0': c.hex(), 'pl0': pl.hex()}
    if ctx:
        cam = bytearray(0x200)
        struct.pack_into('<3f', cam, C.EYE, *eye)
        row['ctx'] = cam.hex()
    return row


class FakeBatch:
    """The reads of a swing_capture.Batch as a list, for a fake memory."""

    def __init__(self):
        self.reads = []

    def add(self, key, addr, size):
        self.reads.append((key, addr, size))

    def items(self):
        return self.reads


class Step2Test(unittest.TestCase):
    def test_words(self):
        w = {a: (old, new) for a, old, new in C.step2_words()}
        self.assertEqual(w[0x19a5a0][1], 0x03e00008)              # the chooser: jr ra
        self.assertEqual(w[0x19a5a4][1], 0x24020002)              # v0 = 2
        self.assertEqual(w[0x19a680], (0, 0x14600005))            # the index test as shipped (an exhibition patch's undone)
        for a in (C.SCENE_AT, C.FIGHTER0_AT, C.FIGHTER1_AT):
            self.assertEqual(w[a], (C.SHIPPED[a], C.SHIPPED[a]))  # the exhibition's immediates as shipped

    def test_demos(self):
        """`--demos 56`: the exhibition stays the table's first entry, the three demonstrations are the given fighter's."""
        w = {a: (old, new) for a, old, new in C.step2_words(56)}
        self.assertEqual(w[C.DEMO_TABLE], (0x2223240c, 0x3838380c))
        self.assertEqual({a: (old, new) for a, old, new in C.step2_words()}[C.DEMO_TABLE], (0x2223240c, 0x2223240c))

    def test_edit_colours(self):
        """`--edit-colours`: k = 8 + (the loops' count & 1) in s0, which the call takes; without it the shipped division again."""
        w = {a: new for a, _, new in C.step2_words(56, True)}
        self.assertEqual((w[0x19c544], w[0x19c548]), (0x30700001, 0x26100008))       # andi s0, v1, 1 / addiu s0, s0, 8
        w = {a: new for a, _, new in C.step2_words(56)}
        self.assertEqual((w[0x19c544], w[0x19c548]), (0x0062001a, 0x00008010))       # div v1, v0 / mfhi s0

    def test_mixed_colours(self):
        """The places a loaded model's colour table names: one palette of 16 colours, a block of all three constants at two."""
        mem = bytearray(0x400)
        struct.pack_into('<I', mem, 0x38, 0x1300)
        struct.pack_into('<4B2I', mem, 0x300, 1, 1, 0, 0, 0x1340, 0x1350)
        struct.pack_into('<4B2I', mem, 0x340, 0, 4, 5, 0, 0x1080, 0)
        struct.pack_into('<4B2I', mem, 0x350, 0, 7, 2, 5, 0x10c0, 0x1100)
        mem[0x80] = mem[0xc0] = mem[0x100] = 0xab

        def read(addr, size):
            return bytes(mem[addr - 0x1000:addr - 0x1000 + size])
        got = C.mixed_colours(read, 0x1000)
        self.assertEqual([(a, len(d) // 2, d[:2]) for a, d in got], [(0x80, 64, 'ab'), (0xc0, 44, 'ab'), (0x100, 44, 'ab')])
        struct.pack_into('<I', mem, 0x38, 0)
        self.assertEqual(C.mixed_colours(read, 0x1000), [])

    def test_weight_words(self):
        """The weapon file's table +0x44 behind the fighter's weapon object: {count, word pointers}, the first null."""
        mem = {C.FIGHTERS[0] + 0x20d4: 0x200000, 0x200050: 0x300000, 0x300044: 0x300154, 0x300154: 5, 0x300158: 0,
               0x30015c: 0x300170, 0x300160: 0x30016c, 0x300164: 0x300174, 0x300168: 0x300178}

        def run(b):
            return {k: struct.pack('<I', mem.get(a, 0)) for k, a, _ in b.items()}
        import swing_capture
        real, swing_capture.Batch = swing_capture.Batch, FakeBatch
        try:
            self.assertEqual(C.weight_words(run, C.FIGHTERS[0]), [0, 0x300170, 0x30016c, 0x300174, 0x300178])
            self.assertEqual(C.weight_words(run, C.FIGHTERS[1]), [])       # no weapon object
        finally:
            swing_capture.Batch = real

    def test_patch_after_exhibition(self):
        elf = elf_image()
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'disc.iso')
            with open(img, 'wb') as f:
                f.write(elf)
            C.patch_image(img, elf, C.patch_words(0xa0, 14, 56))
            C.patch_image(img, elf, C.step2_words(56))
            C.patch_image(img, elf, C.step2_words())                  # and the three demonstrations again
            with open(img, 'rb') as f:
                out = f.read()
            word = lambda a: struct.unpack_from('<I', out, TEXT_OFF + a - C.ELF_BASE)[0]   # noqa: E731
            self.assertEqual(word(0x19a680), 0x14600005)
            self.assertEqual(word(C.SCENE_AT), 0x240400a1)
            self.assertEqual(word(0x19a5a4), 0x24020002)
            self.assertEqual(word(C.DEMO_TABLE), C.DEMO_TABLE_SHIPPED)


class PadTest(unittest.TestCase):
    def test_script(self):
        self.assertEqual(C.pad_script('CROSS w1.5\n@5fc6c8=640064 UP+CROSS'), [
            (C.PAD_AT, 0x40, C.PRESS_SECONDS), (C.PAD_AT, 0, C.RELEASE_SECONDS), (C.PAD_AT, 0, 1.5), (0x5fc6c8, 0x640064, 0.0),
            (C.PAD_AT, 0x2040, C.PRESS_SECONDS), (C.PAD_AT, 0, C.RELEASE_SECONDS)])
        self.assertEqual(C.pad_script(''), [])
        with self.assertRaises(KeyError):
            C.pad_script('JUMP')

    def test_words(self):
        """lui v0, HI / jr ra / lw v0, LO(v0): the word PAD_AT."""
        lui, ret, load = (new for _, _, new in C.PAD_WORDS)
        self.assertEqual((lui >> 16, ret, load >> 16), (0x3c02, 0x03e00008, 0x8c42))
        low = load & 0xffff
        self.assertEqual(((lui & 0xffff) << 16) + (low - 0x10000 if low & 0x8000 else low), C.PAD_AT)
        self.assertEqual([a for a, _, _ in C.PAD_WORDS], [0x1305f8, 0x1305fc, 0x130600])

    def test_owned(self):
        self.assertEqual(C.owned(bytes([0x11, 0x55, 0x00]), (1, 2)), bytes([0x61, 0x56, 0x00]))   # the other half kept
        self.assertEqual(C.owned(b'\x05\x05', ()), b'\x05\x05')


class DemoTest(unittest.TestCase):
    def test_record(self):
        raw = struct.pack('<4i3f3f', 1720, 4, -2, 1, -5.4, -3.9, -0.11, 0, 0, 0)
        r = C.demo_record(raw)
        self.assertEqual((r['length'], r['stage'], r['bgm'], r['has']), (1720, 4, -2, 1))
        self.assertAlmostEqual(r['place'][0], -5.4, places=5)
        self.assertAlmostEqual(r['facing'], -0.11, places=5)

    def test_reference(self):
        rows = [demo_row(0x13, 0x16, 5, 12, 0, 0),                              # the exhibition: not a run
                demo_row(10, 0x14, 0, 0x23, -5.4, -3.9, length=1660, stage=2),  # a stale first read
                demo_row(10, 0x14, 1, 0x23, -5.4, -3.9, length=1720, stage=4),
                demo_row(10, 0x14, 2, 0x23, -5.3, -3.9, length=1720, stage=4, ctx=False),
                demo_row(10, 0x14, 1720, 0x23, 0.0, 0.0, length=1720, stage=4),
                demo_row(10, 0x14, 0, 0x22, 0.7, -5.8, length=1820, stage=20),  # the next fighter: a new run
                demo_row(10, 0x14, 1820, 0x22, 0.7, -5.8, length=1820, stage=20),
                demo_row(10, 0x14, 1820, 0x24, 0.0, -3.7),                       # the next id in the last frame: no run
                demo_row(10, 0x14, 900, 0x24, 0.0, -3.7),                        # the frame goes back: a run joined in its middle
                demo_row(10, 0x14, 899, 0x24, 0.0, -3.7),                        # a torn read, the same run
                demo_row(10, 0x14, 0, 0x24, 0.0, -3.7)]                          # the same fighter again
        rec = struct.pack('<4i3f3f', 1660, 2, -2, 1, 0.0, -3.7, 0.0, 0, 0, 0)
        ref = C.demo_reference({'rows': rows, 'records': [{'raw': {'r24': rec.hex(), 'head': '00' * 8}}]})
        runs = ref['runs']
        self.assertEqual([(r['id'], r['stage'], r['length'], len(r['frames'])) for r in runs],
                         [(0x23, 4, 1720, 4), (0x22, 20, 1820, 2), (0x24, 2, 1660, 2), (0x24, 2, 1660, 1)])
        self.assertEqual([(r['k'], r['w'], r['words']) for r in runs], [(0, 1, [])] * 4)          # no weapon with weight words read
        rows[0]['w1'], rows[1]['w1'], rows[2]['w1'] = (struct.pack('<f', x).hex() for x in (1.0, 0.0, 0.0))
        rows[0]['w3'], rows[1]['w3'], rows[2]['w3'] = (struct.pack('<f', 1.0).hex(),) * 3
        self.assertEqual(C.demo_reference({'rows': rows})['runs'][0]['words'], [0.0, 0.0, 0.0, 1.0])   # after the kata's script
        f = runs[0]['frames'][2]
        self.assertEqual(f[0], 2)
        self.assertAlmostEqual(f[1], -5.3, places=5)
        self.assertEqual(f[5:8], [0.0, 0.0, 0.0])                  # no render context read: no eye
        self.assertEqual(runs[0]['frames'][1][5:10], [1.0, 2.0, 3.0, 1, 1.0])
        self.assertEqual(sorted(ref['records']), [0x24])
        self.assertEqual(ref['records'][0x24]['length'], 1660)


if __name__ == '__main__':
    unittest.main()
