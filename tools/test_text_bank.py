#!/usr/bin/env python3
"""Tests for text_bank.py: the two text tables of the executable on a synthetic image; with SC3_B03_IMAGE=<the flat B03 image>
the real banks too.  Run: python3 -I tools/test_text_bank.py"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import text_bank as T  # noqa: E402


import sys_font as S  # noqa: E402

PROFILE_TEXT = T.RANK_DEFAULTS + 0x80   # the synthetic profile name, past the rank literals


def image(ja, en, rank=(b'AB',) * T.RANK_DEFAULT_COUNT, mina=b'MI NA', fighter=(1, b'ONE')):
    """A flat image (base 0x100000) with the two tables at their B03 addresses, the name literals after their tags and one
    profile record (id fighter[0] -> record 0, its name in capitals fighter[1]; every other id without a record)."""
    img = bytearray(max(T.ADDR_EN - T.BASE + 0x10000, PROFILE_TEXT - T.BASE + 0x80))
    for addr, tag in (T.RANK_TAG, T.MINA_TAG):
        img[addr - T.BASE:addr - T.BASE + len(tag)] = tag
    at = T.RANK_DEFAULTS
    for n in rank:
        img[at - T.BASE:at - T.BASE + len(n)] = n
        at += (len(n) + T.LITERAL_ALIGN) // T.LITERAL_ALIGN * T.LITERAL_ALIGN
    img[T.MINA - T.BASE:T.MINA - T.BASE + len(mina)] = mina
    img[S.PROFILE_OF - S.BASE:S.PROFILE_OF - S.BASE + S.FIGHTER_IDS] = bytes([S.PROFILE_NONE]) * S.FIGHTER_IDS
    img[S.PROFILE_OF - S.BASE + fighter[0]] = 0
    text = PROFILE_TEXT
    img[text - T.BASE:text - T.BASE + len(fighter[1])] = fighter[1]
    struct.pack_into('<I', img, S.PROFILES - S.BASE + S.PROFILE_UPPER, text)
    for addr, lang, strings in ((T.ADDR_JA, 0, ja), (T.ADDR_EN, 1, en)):
        o = addr - T.BASE
        body = b''
        offs = []
        for s in strings:
            offs.append(len(body))
            body += s + b'\0'
        blob = struct.pack('<II', lang, len(strings)) + struct.pack('<%dI' % len(offs), *offs) + body
        img[o:o + len(blob)] = blob
    return bytes(img)


def fill(first):
    return [first] + [b'x%d' % i for i in range(1, T.COUNT)]


class BankTests(unittest.TestCase):
    def test_tables_and_codes(self):
        # 'A', the code 0x9a07 (hiragana a: 0x1340 << 3 | 7 ... any wide pair), '%d' and a line feed stay single bytes
        ja = fill(b'A\x9a\x07%d\n\x80\x07')
        en = fill(b'Caf\xe9')
        b = T.banks(image(ja, en))
        self.assertEqual(len(b['ja']), T.COUNT)
        self.assertEqual(b['ja'][0], 'A' + chr(T.CODE_BASE + 0x9a07) + '%d\n' + chr(T.CODE_BASE + 0x8007))
        self.assertEqual(b['en'][0], 'Café')                   # Latin-1
        self.assertEqual(b['en'][7], 'x7')

    def test_a_lone_high_byte_at_the_end_stays_a_byte(self):
        self.assertEqual(T.ja_text(b'a\x9a'), 'a\x9a')

    def test_a_table_of_another_size_is_refused(self):
        img = bytearray(image(fill(b'a'), fill(b'b')))
        struct.pack_into('<I', img, T.ADDR_JA - T.BASE + 4, 550)
        with self.assertRaises(ValueError):
            T.banks(bytes(img))

    def test_the_glb(self):
        g, info = T.bank_gltf(image(fill(b'\x9a\x07'), fill(b'b')))
        self.assertEqual(info, dict(strings=T.COUNT, wide_ja=1, fighters=1))
        extras = g.j['nodes'][0]['extras']['sc3_text_bank']
        self.assertEqual(extras['en'][0], 'b')
        self.assertEqual(extras['names']['mina'], 'MI NA')

    def test_names(self):
        # the profile record's capitals by fighter id, the ten rank literals each padded to 8 bytes, the Mina literal
        rank = (b'ABCDEFGHI', b'J', b'KLMNOPQ', b'R', b'ST', b'U', b'V', b'W', b'X', b'YZ')
        n = T.names(image(fill(b'a'), fill(b'b'), rank=rank, fighter=(3, b'TH\xc4REE')))
        self.assertEqual(n['rank_defaults'], [r.decode() for r in rank])
        self.assertEqual(n['mina'], 'MI NA')
        self.assertEqual(len(n['fighters']), S.FIGHTER_IDS)
        self.assertEqual(n['fighters'][3], 'TH\xc4REE')                 # latin-1
        self.assertEqual(n['fighters'][0], '')

    def test_names_refuse_another_build(self):
        img = bytearray(image(fill(b'a'), fill(b'b')))
        img[T.RANK_TAG[0] - T.BASE] = 0
        with self.assertRaises(ValueError):
            T.names(bytes(img))

    def test_word_lists(self):
        # CR LF separated, the NUL padding and empty lines dropped, one list per file in the order of WORD_LISTS
        g, info = T.word_lists_gltf([b'AB\r\nCD\r\n\0\0', b'E F\r\n\r\nG', b'', b'\xe9\r\n'])
        self.assertEqual(info, dict(words=[2, 2, 0, 1]))
        self.assertEqual(g.j['nodes'][0]['extras']['sc3_word_lists'], [['AB', 'CD'], ['E F', 'G'], [], ['\xe9']])

    @unittest.skipUnless(os.environ.get('SC3_A2_DIR') and os.environ.get('SC3_B03_IMAGE'), 'SC3_A2_DIR / SC3_B03_IMAGE not set')
    def test_real_word_lists_are_the_executables(self):
        # a2 0267 .. 0270 = the pointer tables FUN_00205378 passes to FUN_002053b8, entry for entry (not printed)
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            img = f.read()
        for slot, table in zip(T.WORD_LISTS, (0x437c20, 0x438088, 0x437ba0, 0x437c40)):
            with open(os.path.join(os.environ['SC3_A2_DIR'], '%04d.bin' % slot), 'rb') as f:
                words = T.word_list(f.read())
            ptrs = []
            while (p := struct.unpack_from('<I', img, table - T.BASE + 4 * len(ptrs))[0]) != 0:
                ptrs.append(p)
            exe = [img[p - T.BASE:img.index(b'\0', p - T.BASE)].decode('latin1') for p in ptrs]
            self.assertTrue(words == exe, 'a2/%04d differs from the table 0x%x' % (slot, table))

    @unittest.skipUnless(os.environ.get('SC3_B03_IMAGE'), 'SC3_B03_IMAGE not set')
    def test_real_banks(self):
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            b = T.banks(f.read())
        self.assertEqual(b['en'][1], 'TRAINING MODE')            # text 0x6000002
        self.assertEqual(b['en'][67], 'Please select your opponent.')
        self.assertEqual(b['ja'][1], 'TRAINING MODE')            # the mode names are ASCII in both
        self.assertTrue(any(ord(c) >= T.CODE_BASE for c in b['ja'][67]))

    @unittest.skipUnless(os.environ.get('SC3_B03_IMAGE'), 'SC3_B03_IMAGE not set')
    def test_real_names(self):
        # names only by structure: the sources hold none (docs/08 section 2)
        with open(os.environ['SC3_B03_IMAGE'], 'rb') as f:
            n = T.names(f.read())
        rank_ids = (0x24, 0x23, 0x22, 9, 0x1e, 0x30, 1, 3, 0xb, 0x17)   # remake/engine/rankings.gd DEFAULT_IDS
        self.assertEqual(n['rank_defaults'], [n['fighters'][i] for i in rank_ids])   # the reset's literals = their capitals
        self.assertEqual(n['fighters'][2].replace('-', ''), n['mina'])                # fighter 2's without its hyphen
        roster = (1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 22, 23, 26, 30, 34, 35, 36, 37, 38, 39, 48)
        self.assertTrue(all(n['fighters'][i].strip() and n['fighters'][i] == n['fighters'][i].upper() for i in roster))


if __name__ == '__main__':
    unittest.main()
