#!/usr/bin/env python3
"""console_assets.py: the console's files of the Lizardman without his tail found in a disc image (docs/formats/a3-scene-package.md 3.3).

    python3 -I -W error tools/test_console_assets.py

on synthetic images; SC3_CONSOLE_ISO=<an image of the console disc> also converts the real files.
"""
from __future__ import annotations

import io
import os
import struct
import sys
import tempfile
import types
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import a5_parse as a5  # noqa: E402
import console_assets as C  # noqa: E402
import edit_color  # noqa: E402
import gltf  # noqa: E402
from chunks import split  # noqa: E402
from iso_list import SEC  # noqa: E402

ISO = os.environ.get('SC3_CONSOLE_ISO')
TAIL_BONES = 10                           # LIZ1p_SHIPPO01 .. 10__SWING


def record(name: bytes, lba: int, size: int, folder: bool) -> bytes:
    """An ISO9660 directory record."""
    n = 33 + len(name) + (1 - len(name) % 2)
    r = bytearray(n)
    r[0] = n
    struct.pack_into('<I', r, 2, lba)
    struct.pack_into('<I', r, 10, size)
    r[25] = 2 if folder else 0
    r[32] = len(name)
    r[33:33 + len(name)] = name
    return bytes(r)


def image(files: list[tuple[bytes, bytes]]) -> io.BytesIO:
    """An image whose folder DATA holds `files` (name, content), one sector each."""
    pvd = bytearray(SEC)
    pvd[1:6] = b'CD001'
    root = record(b'\0', 18, SEC, True)
    pvd[156:156 + len(root)] = root
    top = record(b'\0', 18, SEC, True) + record(b'\1', 18, SEC, True) + record(b'DATA', 19, SEC, True)
    folder = b''.join(record(name, 20 + i, len(d), False) for i, (name, d) in enumerate(files))
    sectors = [bytes(16 * SEC), bytes(pvd), bytes(SEC), top, folder] + [d for _, d in files]
    return io.BytesIO(b''.join(s.ljust(SEC, b'\0') if len(s) <= SEC else s for s in sectors))


def archive(files: dict[int, bytes], count: int) -> bytes:
    """An olnk archive of `count` slots."""
    data, entries = b'', b''
    for i in range(count):
        d = files.get(i, b'')
        entries += struct.pack('<4I', len(data), len(d), 0, 0)
        data += d
    at = 0x20 + len(entries)
    return struct.pack('<I4sII', count, b'olnk', 16, 0) + struct.pack('<4I', at, len(data), 0, 0) + entries + data


class FindFile(unittest.TestCase):
    def test_in_a_folder(self):
        f = image([(b'OTHER.BIN;1', b'x'), (b'root.olk;1', b'olk')])
        at = C.find_file(f, C.ROOT_OLK)
        self.assertEqual(at, 21 * SEC)
        w = C.Window(f, at)
        w.seek(1)
        self.assertEqual(w.read(2), b'lk')

    def test_errors(self):
        with self.assertRaisesRegex(ValueError, 'no ROOT.OLK'):
            C.find_file(image([(b'OTHER.BIN;1', b'x')]), C.ROOT_OLK)
        with self.assertRaisesRegex(ValueError, 'ISO9660'):
            C.find_file(io.BytesIO(bytes(20 * SEC)), C.ROOT_OLK)


class TailFiles(unittest.TestCase):
    """The archive is picked by what its two slots hold."""

    def root(self, *archives: bytes) -> C.Window:
        return C.Window(io.BytesIO(archive(dict(enumerate((b'stub',) + archives)), len(archives) + 1)), 0)

    def files(self, bones: dict[bytes, list[str]], *archives: bytes) -> dict[int, bytes]:
        with mock.patch.object(C, 'model_bones', lambda data, count: bones.get(data, [])):
            return C.tail_files(self.root(*archives))

    def test_the_archive_with_the_tail(self):
        n = max(C.WEAPON_SLOTS) + 1
        bodies = {s: b'body' for s in C.BODY_SLOTS}
        small = archive(bodies, max(C.BODY_SLOTS) + 1)
        plain = archive(bodies | {C.WEAPON_SLOTS[0]: b'axe and tail', C.WEAPON_SLOTS[1]: b'axe'}, n)
        files = bodies | {s: b'axe and tail' for s in C.WEAPON_SLOTS}
        tail = archive(files, n)
        bones = {b'body': ['koshi'], b'axe': ['buki_1', 'buki_2'], b'axe and tail': ['buki_1', 'buki_3', 'LIZ1p_SHIPPO01__SWING']}
        self.assertEqual(self.files(bones, small, plain, tail), files)
        with self.assertRaisesRegex(ValueError, 'no archive'):
            self.files(bones, small, plain)

    def test_not_a_model(self):
        for data in (b'', b'\0' * 64, b'\xff' * 64):
            self.assertEqual(C.model_bones(data, C.WEAPON_CHUNKS), [])


class Silent(unittest.TestCase):
    def test_sounds_left_out(self):
        g = types.SimpleNamespace(j=dict(nodes=[dict(extras=dict(sc3_sound=[1], sc3_swing=[2])), dict(name='mesh'),
                                                dict(extras=dict(sc3_weapon=dict(sound=[3], group=4)))]))
        self.assertEqual(C.silent(g).j['nodes'], [dict(extras=dict(sc3_swing=[2])), dict(name='mesh'), dict(extras=dict(sc3_weapon=dict(group=4)))])


@unittest.skipUnless(ISO, 'SC3_CONSOLE_ISO not set')
class RealImage(unittest.TestCase):
    def test_recoloured(self):
        """Only the files of the edit colours change: the two bodies whole, in each weapon the tails of the weight words 3 and 4."""
        with open(str(ISO), 'rb') as f:
            files, elf = C.tail_files(C.Window(f, C.find_file(f, C.ROOT_OLK))), C.executable(f)
        mixed = []
        for slot, data in files.items():
            out = C.recoloured(data, slot, elf)
            self.assertEqual(len(out), len(data))
            with self.subTest(slot=slot):
                if slot in C.BODY_SLOTS:
                    self.assertEqual(out != data, slot >= C.BODY_SLOT + edit_color.FIRST_K)
                    continue
                a, b = split(data, strict=False)[0], split(out, strict=False)[0]
                model = a5.Model(a)
                places = {w: C.drawn_places(model, w) for w in range(1, 5)}
                changed = {w: {p for p in places[w] if a[p:p + 64] != b[p:p + 64]} for w in places}
                self.assertEqual([len(changed[w]) for w in (1, 2)], [0, 0])
                tails = []
                for w, k in C.COLOUR_TAILS.items():
                    table = edit_color.patches(a, edit_color.default_colours(elf, C.COLOUR_FIGHTER, k))
                    own = [p for p in table if p.at in places[w]]
                    self.assertFalse({p.at for p in own} & places[7 - w])          # the other tail reads none of them
                    tails += [p.at for p in own]
                    mixed.append([p.data for p in table])
                    for p in own:
                        self.assertEqual(b[p.at:p.at + len(p.data)], p.data)
                # the two tails take the whole table: none keeps a palette of the raw copies
                self.assertEqual((len(tails), sorted(tails)), (10, sorted(p.at for p in table)))
        self.assertEqual(mixed[:2], mixed[2:])                                     # 1267's colours are 1268's, which the capture read

    def test_converts(self):
        with tempfile.TemporaryDirectory() as out:
            paths = C.convert(str(ISO), out)
            self.assertEqual([os.path.basename(p) for p in paths], list(C.OUTPUTS.values()))
            docs = []
            for p in paths:
                with open(p, 'rb') as f:
                    docs.append(gltf.read_glb(f.read())[0])
        names = [{n.get('name') for n in j['nodes']} for j in docs]
        bodies = len(C.BODY_SLOTS)
        for own in names[:bodies]:
            self.assertIn('koshi', own)
        for j, own in zip(docs[bodies:], names[bodies:]):
            self.assertEqual(sum('_SHIPPO' in (n or '') and (n or '').endswith('__SWING') for n in own), TAIL_BONES)
            # one tail per weight word, each a node of its own (regression: all four in one mesh, the blue over the others)
            ex = next(n['extras']['sc3_weapon'] for n in j['nodes'] if 'sc3_weapon' in n.get('extras', {}))
            self.assertEqual(ex['weights'], dict(values=[None, 1.0, 1.0, 1.0, 1.0],
                                                 nodes={'weapon_skinned_w%d' % w: w for w in ex['weights']['nodes'].values()}))
            self.assertEqual(sorted(ex['weights']['nodes'].values()), [1, 2, 3, 4])
            self.assertNotIn('skinned', ex)
            tails = {n['name']: {j['materials'][p['material']]['name'][:15] for p in j['meshes'][n['mesh']]['primitives']}
                     for n in j['nodes'] if n.get('name') in ex['weights']['nodes']}
            self.assertEqual(len(set(map(frozenset, tails.values()))), 4)      # each its own textures


if __name__ == '__main__':
    unittest.main()
