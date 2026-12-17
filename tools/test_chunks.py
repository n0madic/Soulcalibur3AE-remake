#!/usr/bin/env python3
"""Unit tests for tools/chunks.py, tools/mmp_vag.py and (optionally, if SC3_A3_DIR is set) tools/a3_parse.py.

    python3 -I tools/test_chunks.py
    SC3_A3_DIR=/path/to/ex/a3 python3 -I tools/test_chunks.py     # also validates every real a3 file
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chunks  # noqa: E402
import mmp_vag  # noqa: E402


def build(chs):
    """Reference writer for the chunk container."""
    n = len(chs)
    head = chunks.round_up(4 * (n + 2))
    offs = [head]
    for c in chs:
        offs.append(offs[-1] + chunks.round_up(len(c)))
    b = struct.pack('<I', n) + struct.pack('<%dI' % (n + 1), *offs)
    b = b.ljust(head, b'\0')
    for c in chs:
        b += c.ljust(chunks.round_up(len(c)), b'\0')
    return b


class ContainerTests(unittest.TestCase):
    def test_roundtrip_with_empty_chunks(self):
        chs = [b'abc', b'', b'', b'x' * 200, b'']
        b = build(chs)
        r = chunks.parse_container(b)
        assert r is not None
        n, offs = r
        self.assertEqual(n, 5)
        self.assertEqual(offs[1], offs[2])            # empty chunks repeat the offset
        self.assertEqual(offs[-1], len(b))
        out = chunks.split(b)
        self.assertEqual([c.rstrip(b'\0') for c in out], chs)
        self.assertEqual(len(out[0]), 0x80)           # chunk lengths are padded to 0x80

    def test_rejects_non_containers(self):
        self.assertIsNone(chunks.parse_container(b'\x01\0\0\0' + b'\0' * 100))      # N=1 but offsets are zero
        b = bytearray(build([b'abc']))
        b[4] = 0x81                                                                    # misaligned first offset
        self.assertIsNone(chunks.parse_container(bytes(b)))
        self.assertIsNone(chunks.parse_container(build([b'abc']) + b'\0' * 0x80))      # last offset != length

    def test_large_n_header_grows(self):
        b = build([b'q'] * 40)
        r = chunks.parse_container(b)
        assert r is not None
        n, offs = r
        self.assertEqual(offs[0], 0x100)              # 4*(40+2)=168 -> 0x100

    def test_nested(self):
        inner = build([b'1' * 10, b'', b'2' * 300])
        outer = build([b'head', inner])
        sub = chunks.split(chunks.split(outer)[1])
        self.assertEqual(len(sub), 3)
        self.assertEqual(sub[2][:300], b'2' * 300)


class VagTests(unittest.TestCase):
    def test_silence_and_shift(self):
        pcm = mmp_vag.decode_vag(bytes(16) + bytes([0x0C, 0]) + bytes(14))
        self.assertEqual(len(pcm), 56)
        self.assertTrue(all(v == 0 for v in pcm))

    def test_filter0_value(self):
        # predictor 0, shift 12: nibble 4 -> (4<<12)>>12 = 4
        blk = bytes([0x0C, 0, 0x04]) + bytes(13)
        self.assertEqual(mmp_vag.decode_vag(blk)[0], 4)

    def test_time(self):
        self.assertEqual(mmp_vag.decode_time(bytes.fromhex('1d08d507201a1000')), '2005-08-29 16:26:32')


@unittest.skipUnless(os.environ.get('SC3_A3_DIR'), 'set SC3_A3_DIR to the extracted a3 directory')
class RealDataTests(unittest.TestCase):
    def test_all_a3_files(self):
        import a3_parse
        d = os.environ['SC3_A3_DIR']
        for fn in sorted(os.listdir(d)):
            r = a3_parse.parse_file(os.path.join(d, fn))
            self.assertEqual(r['errors'], [], fn)


if __name__ == '__main__':
    unittest.main()
