#!/usr/bin/env python3
"""Tests of tools/afs.py on a synthetic archive.

    python3 -I -W error tools/test_afs.py

The TOC, the name table and the entries' reads, and that an archive holds no open file: nobody closes an Afs, and the
file it kept open was left to the garbage collector (a ResourceWarning in its finalizer, which -W error only prints).
"""
from __future__ import annotations

import gc
import os
import struct
import sys
import tempfile
import unittest
import warnings

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import afs  # noqa: E402

ALIGN = 0x800


def make_afs(entries, names=True):
    """An archive of (name, mtime, data) entries: TOC, name table pointer, entries on 0x800 boundaries, the name table."""
    count = len(entries)
    first = -(-(8 + 8 * count + 8) // ALIGN) * ALIGN
    body, toc = b'', b''
    for _, _, data in entries:
        toc += struct.pack('<II', first + len(body), len(data))
        body += data + b'\0' * (-len(data) % ALIGN)
    table = b''.join(name.encode().ljust(32, b'\0') + struct.pack('<6HI', *mtime, len(data)) for name, mtime, data in entries)
    pointer = struct.pack('<II', first + len(body), len(table)) if names else struct.pack('<II', 0, 0)
    head = b'AFS\0' + struct.pack('<I', count) + toc + pointer
    return head.ljust(first, b'\0') + body + (table if names else b'')


ENTRIES = [
    ('a_lpb.lpb', (2006, 2, 22, 1, 2, 3), b'lpb\0' + b'\x11' * 20),
    ('b_voice.adx', (2006, 2, 23, 4, 5, 6), b'\x80\x00' + b'\x22' * 30),
    ('dummy_c', (2006, 2, 24, 7, 8, 9), b''),
]


class AfsTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.tmp.name, 'test.afs')
        self.write(make_afs(ENTRIES))

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, data, path=None):
        with open(path or self.path, 'wb') as f:
            f.write(data)

    def test_toc_names_and_reads(self):
        z = afs.Afs(self.path)
        self.assertEqual((z.count, z.file_size), (3, os.path.getsize(self.path)))
        self.assertEqual([(e.index, e.name, e.mtime, e.size, e.name_size) for e in z.entries],
                         [(i, n, m, len(d), len(d)) for i, (n, m, d) in enumerate(ENTRIES)])
        self.assertEqual([e.offset % ALIGN for e in z.entries], [0, 0, 0])
        for e, (_, _, data) in zip(z.entries, ENTRIES):
            self.assertEqual(z.read(e), data)
            self.assertEqual(z.read_head(e, 4), data[:4])
        self.assertEqual(z.read_head(z.entries[0], 100), ENTRIES[0][2])        # the head stops at the entry's size
        self.assertEqual([z.is_dummy(e) for e in z.entries], [False, False, True])

    def test_reads_in_any_order(self):
        z = afs.Afs(self.path)
        a, b, _ = z.entries
        self.assertEqual((z.read(b), z.read(a), z.read_head(b, 2), z.read(a)), (ENTRIES[1][2], ENTRIES[0][2], b'\x80\x00', ENTRIES[0][2]))

    def test_no_name_table(self):
        self.write(make_afs(ENTRIES, names=False))
        z = afs.Afs(self.path)
        self.assertIsNone(z.names)
        self.assertEqual([(e.name, e.mtime) for e in z.entries], [('', None)] * 3)
        self.assertEqual(z.read(z.entries[1]), ENTRIES[1][2])

    def test_not_an_archive(self):
        for data in (b'', b'AFS', b'ZIP\0' + b'\0' * 64):
            with self.subTest(data=data):
                self.write(data)
                with self.assertRaises(afs.AfsError):
                    afs.Afs(self.path)

    def test_missing_file(self):
        with self.assertRaises(FileNotFoundError):
            afs.Afs(os.path.join(self.tmp.name, 'none.afs'))

    def test_holds_no_open_file(self):
        with warnings.catch_warnings(record=True) as seen:
            warnings.simplefilter('always', ResourceWarning)
            z = afs.Afs(self.path)
            z.read(z.entries[0])
            z.read_head(z.entries[1])
            del z
            for data in (b'AFS', b'ZIP\0' + b'\0' * 64):
                self.write(data)
                with self.assertRaises(afs.AfsError):
                    afs.Afs(self.path)
            gc.collect()
        self.assertEqual([str(w.message) for w in seen if w.category is ResourceWarning], [])

    def test_csv_rows(self):
        rows = list(afs.csv_rows(self.path))
        self.assertEqual([r[1:5] for r in rows], [[i, '0x%x' % e.offset, e.size, e.name]
                                                    for i, e in enumerate(afs.Afs(self.path).entries)])
        self.assertEqual([r[-1] for r in rows], ['lpb', 'adx', ''])           # the entries' kinds by their first bytes, none for an empty one


if __name__ == '__main__':
    unittest.main()
