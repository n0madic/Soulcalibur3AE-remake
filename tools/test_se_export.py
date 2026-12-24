#!/usr/bin/env python3
"""Tests for se_export.py: a synthetic two-bank mmp (decode, dedupe, loop, rate, the PCM hash in the index), the bank name,
the multi-line lpb; with SC3_A5_DIR / SC3_A2_DIR the real voice package of 0008 and the SE table, with SC3_A4_DIR the loop
entries' bus of stage 0216.

    python3 -I tools/test_se_export.py
"""
import gc
import json
import os
import struct
import sys
import tempfile
import unittest
import warnings

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import se_export as E  # noqa: E402
from chunks import split  # noqa: E402


def block(flags, nib=0x11):
    return bytes([0x10, flags]) + bytes([nib] * 14)


def entry(off, size, pitch=0x400, bus=0x0b, group=31, adsr=0xff, **own):
    """An entry at the defaults of E.FIELDS but for `own` (its missing link the disc's 0xff)."""
    b = bytearray(0x50)
    b[3], b[0x10], b[0x11] = group, bus, 1
    struct.pack_into('<H', b, 0x18, pitch)
    struct.pack_into('<HH', b, E.ADSR, adsr, 0x5fcc)
    struct.pack_into('<II', b, 0x38, size, off)
    for name, (fmt, at, default) in E.FIELDS.items():
        struct.pack_into('<' + fmt, b, at, own.get(name, E.NO_LINK if name == 'link' else default))
    return bytes(b)


def mmp(banks, own=None, reverb=0):
    """banks: [[(data, pitch)]] -> an mmp with one PHDp + data block per bank; `own` = {(bank, entry): entry()'s fields}, `reverb`
    the first entry's +0x48."""
    head = 0x18 + 16 * len(banks)
    body, table = b'', []
    pos = (head + 0x3f) & ~0x3f
    for k, samples in enumerate(banks):
        data, ents, o = b'', b'', 0
        for i, (d, pitch) in enumerate(samples):
            ents += entry(o if (d, pitch) != samples[0] or not ents else 0, len(d), pitch, **(own or {}).get((k, i), {}))
            data += d
            o += len(d)
        if not k:
            ents = ents[:E.REVERB] + struct.pack('<h', reverb) + ents[E.REVERB + 2:]
        phd = b'PHDp' + struct.pack('<HHHHI', 0x0a01, 0, len(samples), 0, len(data)) + ents
        phd += b'\0' * ((-len(phd)) % 0x40)
        table.append((pos, len(phd), pos + len(phd), len(data)))
        body += phd + data
        pos += len(phd) + len(data)
    out = b'mmp\0' + struct.pack('<IIIII', 0, 0, 0, 0x100, len(banks)) + b''.join(struct.pack('<4I', *t) for t in table)
    out += b'\0' * (((head + 0x3f) & ~0x3f) - len(out))
    out += body
    return out[:4] + struct.pack('<I', len(out)) + out[8:]


class SeExportTests(unittest.TestCase):
    def test_decode_banks(self):
        one = block(0) + block(1)
        loop = block(4) + block(2) + block(3)
        m = mmp([[(one, 0x400), (loop, 0x1000)], [(one, 0x800)]])
        pcm, banks = E.decode(m)
        self.assertEqual([len(b) for b in banks], [2, 1])
        a, b = banks[0]
        self.assertEqual((a['n'], a['rate'], a['loop'], a['off']), (56, 12000, -1, 0))
        self.assertEqual((b['rate'], b['loop'], b['off']), (48000, 0, 56))
        self.assertEqual((a['bus'], a['group']), (0x0b, 31), 'the bus (+0x10) and the voice group (+3) of each entry')
        self.assertEqual(len(pcm), 56 + 84 + 56)
        self.assertEqual(set(a), {'off', 'n', 'loop', 'rate', 'bus', 'group'}, 'an entry at the defaults carries no other field')

    def test_own_fields(self):
        # two entries of one sample keep their own fields (regression: the second took the first's rate, and a rate beside cents
        # read the whole word +0x18 and fell back to 22050 Hz)
        one = block(0) + block(1)
        own = dict(cents=-250, rcents=100, level=45, rlevel=5, pan=-64, link=1, mode=3, delay=200, prio=20, prob=30, flags=3,
                   fx=0, vmin=0.5, vmax=0.75, rpan=2)
        _, banks = E.decode(mmp([[(one, 0x400), (one, 0x400)]], {(0, 1): own}))
        a, b = banks[0]
        self.assertEqual((a['off'], a['rate'], b['off'], b['rate']), (0, 12000, 0, 12000), 'one sample, both at 0x400')
        self.assertEqual({k: b.get(k) for k in own}, own)
        self.assertEqual(E.fields(entry(0, 16)), {}, "the disc's 0xff names no partner")

    def test_reverb(self):
        self.assertEqual(E.reverb(mmp([[(block(1), 0x400)]], reverb=70)), 70)
        self.assertEqual(E.reverb(mmp([[(block(1), 0x400)]])), 0)

    def test_envelope(self):
        # the sustain nibble 15 holds the top; 3 falls to 0x2000 with 16 output samples a step (SPU2 decay shift 15)
        self.assertIsNone(E.envelope(0xff, 1000, 48000))
        env = E.envelope(0xf3, 48000 * 3, 48000)
        assert env is not None
        self.assertEqual((env[0], env[15], env[16]), (1.0, 1.0, 0x7ff7 / 0x7fff))
        self.assertAlmostEqual(env[48000], 0.45, delta=0.005)     # the shift rounds down: under e^(-1 / 1.365)
        self.assertEqual(env[-1], 0x2000 / 0x7fff)
        self.assertTrue(np.array_equal(E.envelope(0xf3, 100, 24000), env[:200:2]), 'by the time, not by the sample')
        loud = block(0, 0x77) + block(1, 0x77)
        pcm, banks = E.decode(mmp([[(loud, 0x400), (loud, 0x400)]], {(0, 1): dict(adsr=0xf3)}))
        a, b = banks[0]
        self.assertEqual((a['off'], b['off'], b['n']), (0, 56, 56), 'the falling one has a sample of its own')
        self.assertTrue(np.all(np.abs(pcm[56:]) <= np.abs(pcm[:56])) and np.any(pcm[56:] != pcm[:56]))

    def test_release(self):
        # the disc's two: 0x5fcc falls 0x7fff by 8 every other sample (8,192 samples), 0x5fc0 stops at once
        self.assertEqual((E.release_ms(0x5fcc), E.release_ms(0x5fc0)), (E.RELEASE, 0))
        raw = bytearray(entry(0, 16))
        self.assertNotIn('release', E.fields(bytes(raw)))
        struct.pack_into('<H', raw, E.ADSR + 2, 0x5fc0)
        self.assertEqual(E.fields(bytes(raw)), {'release': 0})

    def test_gear_banks(self):
        m = mmp([[(block(1), 0x400)]])
        self.assertEqual(E.gear_banks([b''] * 6 + [m, b'']), [m, None])
        self.assertEqual(E.gear_banks([b''] * 6 + [m, m]), [m, m])
        self.assertEqual(E.gear_banks([b''] * 6), [None, None])

    def test_write_and_name(self):
        m = mmp([[(block(0) + block(1), 0x400)]])
        with warnings.catch_warnings(record=True) as caught:
            warnings.simplefilter('always', ResourceWarning)
            with tempfile.TemporaryDirectory() as d:
                info = E.write(m, os.path.join(d, 'x'), 'src')
                with open(os.path.join(d, 'x.json')) as f:
                    idx = json.load(f)
                self.assertEqual((info['entries'], idx['source'], len(idx['pcm_sha256'])), (1, 'src', 64))
                self.assertEqual(os.path.getsize(os.path.join(d, 'x.pcm')), 2 * 56)
            gc.collect()
        leaks = [str(w.message) for w in caught if issubclass(w.category, ResourceWarning)]
        self.assertEqual(leaks, [], 'files left open by write or the index read')
        self.assertTrue(E.bank_name(m).startswith('se_') and len(E.bank_name(m)) == 13)

    def test_lip_lines(self):
        frames = 5
        lpb = bytearray(0x40 + 2 * 0x54)
        lpb[:4] = b'lpb\0'
        struct.pack_into('<IIII', lpb, 0x10, 0x102, frames, len(lpb), 2)
        struct.pack_into('<II', lpb, 0x20, 1, 1)
        struct.pack_into('<hh', lpb, 0x40, 0, 3)
        struct.pack_into('<hh', lpb, 0x40 + 0x54, 3, 2)
        for k in range(frames):
            lpb += bytes([k, 0xff]) + struct.pack('<H', 1000 * k) + b'\0' * 6 + b'\xff\xff\0\0'
        L = E.lip_lines(bytes(lpb))
        assert L is not None
        self.assertEqual(L['lines'], [[[0, 3]], [[3, 2]]])
        import base64
        self.assertEqual(list(base64.b64decode(L['shapes'])), [0, 1, 2, 3, 4])
        self.assertEqual(struct.unpack('<5H', base64.b64decode(L['levels'])), (0, 1000, 2000, 3000, 4000))

    def test_char_bank(self):
        # CHAR chunk 2 is the fighter's own bank (engine bank 0, sub-bank 6 + side): returned as is when it is an mmp
        m = mmp([[(block(0) + block(1), 0x400), (block(1), 0x400)]])
        self.assertEqual(E.char_bank([b'', b'', m]), m)
        self.assertIsNone(E.char_bank([b'', b'']))                      # a file with fewer chunks
        self.assertIsNone(E.char_bank([b'', b'', b'']))                 # empty chunk
        self.assertIsNone(E.char_bank([b'', b'', b'RIFF....']))        # not an mmp
        self.assertEqual([len(b) for b in E.decode(m)[1]], [2])

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to check the real CHAR chunk 2')
    def test_real_char_bank(self):
        # 0008's chunk 2: one bank of three entries (docs/05 5.3: sub-bank 6 has 3 entries); entry 1 is the one the K.O. replay
        # and the battle start key on, so it must hold samples
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            bank = E.char_bank(split(f.read()))
        assert bank is not None
        pcm, banks = E.decode(bank)
        self.assertEqual([len(b) for b in banks], [3])
        self.assertGreater(banks[0][1]['n'], 10000)

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR to check the real voice package')
    def test_real_voice_package(self):
        with open(os.path.join(os.environ['SC3_A5_DIR'], '0008.bin'), 'rb') as f:
            vp = E.voice_package(split(f.read()))
        assert vp is not None
        self.assertEqual((vp['index'][2], vp['index'][8], len(vp['groups']), len(vp['seqs'])), (16, 0x1000, 46, 112))
        self.assertEqual(vp['seqs'][1], [[0, 2, 1]])
        self.assertEqual([len(g) for g in vp['lips']['lines']], [40, 35])

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to check the SE table')
    def test_real_se_table(self):
        rows = E.se_table(os.environ['SC3_A2_DIR'])
        self.assertEqual((len(rows), rows[1]), (270, (0, 1, 6, 'SE_SWING_KICK_L')))

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR'), 'set SC3_A2_DIR to check the volume table')
    def test_real_vol_table(self):
        t = E.vol_table(os.environ['SC3_A2_DIR'])
        self.assertEqual((len(t), t[0], t[255]), (256, 0, 255))
        self.assertEqual(sorted(t), t, 'louder with the level')

    @unittest.skipUnless(os.environ.get('SC3_A4_DIR'), 'set SC3_A4_DIR to check a real stage bank')
    def test_real_stage_bank_buses(self):
        # a4/0216 chunk 10: the stage's loop entries (group 31) play on bus 11, the bus slider 4 scales (captured live: the
        # loop voices' records hold group 31, bus 11; docs/05 5.1 "The sliders")
        with open(os.path.join(os.environ['SC3_A4_DIR'], '0216.bin'), 'rb') as f:
            raw = split(f.read())[10]
        _, banks = E.decode(raw)
        self.assertEqual(E.reverb(raw), 70, "the stage's reverb level")
        loops = [e for b in banks for e in b if e['group'] == 31 and e['n'] > 0x40]
        self.assertTrue(loops and all(e['bus'] == 0x0b for e in loops), [(e['group'], e['bus']) for e in loops][:8])


if __name__ == '__main__':
    unittest.main()
