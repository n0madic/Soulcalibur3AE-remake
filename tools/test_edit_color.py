#!/usr/bin/env python3
"""edit_color.py: the console's EDIT COLOR palettes and lighting constants (docs/formats/model.md 1.2).

    python3 -I -W error tools/test_edit_color.py

on a synthetic model and executable; SC3_CONSOLE_ISO=<an image of the console disc> with
SC3_COLOUR_CAPTURE=<absolute path of work/captures/console_colours1.json> (tools/console_capture.py colours) compares every byte
the console mixed for Lizardman's body and weapon at k = 8 and 9 with the port's.
"""
from __future__ import annotations

import json
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import console_assets as A  # noqa: E402
import edit_color as E  # noqa: E402
from chunks import split  # noqa: E402

ISO, CAPTURE = os.environ.get('SC3_CONSOLE_ISO'), os.environ.get('SC3_COLOUR_CAPTURE')
RED, GREEN, BLUE, WHITE, BLACK = (200, 20, 20), (20, 200, 20), (20, 20, 200), (220, 220, 220), (10, 10, 10)
COPIES = (RED, GREEN, BLUE, WHITE, BLACK)
BASE, FIRST = 0x100000, 0x100


def colour(hue: float, saturation: float = 1.0, brightness: float = 1.0) -> E.Colour:
    return E.Colour(hue, saturation, brightness)


def model(part: int = 0, flags: int = E.AMBIENT | E.SPECULAR) -> bytes:
    """A blob with one 16-colour palette (read at 0x80, its copies at 0x100) and one block of constants read at 0xc0 and 0xe0."""
    out = bytearray(0x400)
    struct.pack_into('<I', out, E.TABLE_AT, 0x300)
    for c, rgb in enumerate(COPIES):
        out[0x100 + 0x40 * c:0x140 + 0x40 * c] = bytes((*rgb, 0x80 - c)) * 16
    struct.pack_into('<4BII', out, 0x300, 1, 1, 0, 0, 0x340, 0x350)
    struct.pack_into('<4B2I', out, 0x340, part, E.PSM4, E.COPIES, 0, 0x80, 0x100)
    struct.pack_into('<4B2I', out, 0x350, part, flags, 2, E.COPIES, 0xc0, 0xe0)
    at = 0x360                                                # (0x350 + 4 x 2 + 0x13) & ~0xf
    for _ in range(bin(flags).count('1')):
        for c, rgb in enumerate(COPIES):
            struct.pack_into('<4f', out, at + 16 * c, *(x / 255 for x in rgb), 1.0 + c)
        at += 16 * E.COPIES
    return bytes(out) if at <= len(out) else bytes(out) + bytes(at - len(out))


def executable(rows: list[tuple[int, list[list[int]]]]) -> bytes:
    """An ELF whose default colours are `rows`: (fighter id, the words of each column)."""
    table = BASE + 0x1000
    data = bytearray(0x2000)
    words, heads = b'', b''
    for i, (ident, columns) in enumerate(rows):
        counts = sum(len(c) << 4 * n for n, c in enumerate(columns))
        heads += struct.pack('<2BHI', ident, len(columns), 4 * E.COLOURS_COLUMNS * i, counts)
        words += b''.join(struct.pack('<4I', *(c + [0] * (4 - len(c)))) for c in columns)
    body = bytes((0, 0, 1, len(rows))) + bytes(4) + heads + words
    data[0x1000:0x1000 + len(body)] = body
    struct.pack_into('<I', data, E.COLOURS_PTR - 0x53f000, table)
    head = bytearray(FIRST)
    struct.pack_into('<I', head, 0x1c, 0x34)
    struct.pack_into('<HH', head, 0x2a, 0x20, 2)
    struct.pack_into('<5I', head, 0x34, 1, FIRST, BASE, BASE, len(data))
    struct.pack_into('<5I', head, 0x54, 1, FIRST, 0x53f000, 0x53f000, len(data))
    return bytes(head) + bytes(data)


class Colours(unittest.TestCase):
    def test_word(self):
        c = E.word_colour(2730 << 18 | 511 << 9 | 0)
        self.assertAlmostEqual(c.hue, 1.0, 5)
        self.assertAlmostEqual(c.saturation, 1.0, 5)
        self.assertEqual(c.brightness, 0.0)
        self.assertEqual((E.HUE_SCALE, E.UNIT_SCALE), (0.0003663003444671631, 0.001956947147846222))      # the executable's words

    def test_hsv(self):
        for rgb, hsv in (((1.0, 0.0, 0.0), (0, 1, 1)), ((0.0, 0.5, 0.0), (2, 1, 0.5)), ((0.0, 0.0, 1.0), (4, 1, 1)),
                         ((0.5, 0.5, 0.0), (1, 1, 0.5)), ((1.0, 0.0, 0.5), (5.5, 1, 1)), ((0.0, 0.0, 0.0), (0, 0, 0)),
                         ((0.25, 0.25, 0.25), (0, 0, 0.25))):
            for a, b in zip(E.to_hsv(rgb), hsv):
                self.assertAlmostEqual(a, b, 5)
            for a, b in zip(E.to_rgb(E.to_hsv(rgb)), rgb):
                self.assertAlmostEqual(a, b, 5)

    def test_copies(self):
        """The copy before the hue, the one after it and its share: 0 red, 1 green, 2 blue."""
        for hue, want in ((0.0, (0, 1, 0.0)), (1.5, (0, 1, 0.75)), (2.5, (1, 2, 0.25)), (3.0, (1, 2, 0.5)), (5.5, (2, 0, 0.75)),
                          (6.0, (0, 1, 0.0))):
            self.assertEqual(E.copies_of(colour(hue)), want)

    def test_the_short_way_round(self):
        h, s, v = E.mix((5.5, 1.0, 1.0), (0.5, 0.0, 0.5), 0.5)
        self.assertAlmostEqual(h % 6.0, 0.0, 5)
        self.assertEqual((s, v), (0.5, 0.75))

    def test_default_colours(self):
        w = [1 << 18, 2 << 18, 3 << 18]
        elf = executable([(1, [[7 << 18], [], [], []]), (14, [w[:2], w[2:], [], []])])
        self.assertEqual(E.default_colours(elf, 14, 8), [E.word_colour(x) for x in w[:2]])
        self.assertEqual(E.default_colours(elf, 14, 9), [E.word_colour(w[2])])
        for fighter, k in ((14, 0), (14, 1), (14, 12), (14, 16), (56, 8)):
            self.assertEqual(E.default_colours(elf, fighter, k), [])
        with self.assertRaisesRegex(ValueError, 'SLUS-21216'):
            E.default_colours(executable([(1, [[1]])]), 1, 8)


class Model(unittest.TestCase):
    def palette(self, c: E.Colour, **kw: int) -> tuple[int, ...]:
        p = E.patches(model(**kw), [c])[0]
        self.assertEqual((p.at, len(p.data)), (0x80, 64))
        self.assertEqual(p.data, p.data[:4] * 16)
        return tuple(p.data[:4])

    def near(self, got: tuple[int, ...], want: tuple[int, ...]) -> None:
        self.assertTrue(all(abs(a - b) <= 1 for a, b in zip(got, want)), (got, want))

    def test_palette(self):
        """The hue's own copy, white without a saturation, black without a brightness; the alpha is the first copy's."""
        self.near(self.palette(colour(0.0)), (*RED, 0x80))
        self.near(self.palette(colour(2.0)), (*GREEN, 0x7f))
        self.near(self.palette(colour(4.0)), (*BLUE, 0x7e))
        self.near(self.palette(colour(0.0, 0.0)), (*WHITE, 0x80))
        self.near(self.palette(colour(3.0, 1.0, 0.0)), (*BLACK, 0x7f))
        self.near(self.palette(colour(1.0)), (200, 200, 20, 0x80))              # half way in HSV: yellow, not (110, 110, 20)

    def test_part(self):
        """A row takes its part's colour, the first one's where the fighter has no such part."""
        pair = [colour(0.0), colour(2.0)]
        self.near(tuple(E.patches(model(1), pair)[0].data[:4]), (*GREEN, 0x7f))
        self.near(tuple(E.patches(model(2), pair)[0].data[:4]), (*RED, 0x80))

    def test_constants(self):
        """Both places the block names get the ambient (with the first copy's w) and the specular's three words."""
        out = E.patches(model(), [colour(2.0)])[1:]
        self.assertEqual([(p.at, len(p.data)) for p in out], [(0xc0, 28), (0xe0, 28)])
        v = struct.unpack('<7f', out[0].data)
        for a, b in zip(v, (*(x / 255 for x in GREEN), 2.0, *(x / 255 for x in GREEN))):
            self.assertAlmostEqual(a, b, 5)

    def test_the_missing_call(self):
        """Between two copies the constants are mixed with the last palette colour's r, g, b taken for a hue, a saturation and a
        brightness: the game's own slip (FUN_002d8d28), so not the palette's yellow."""
        c = colour(1.0)
        pal = E.patches(model(), [c])
        last = [x / 255 for x in pal[0].data[:3]]
        got = E.to_hsv(struct.unpack('<3f', pal[1].data[:12]))
        self.assertAlmostEqual(got[0], last[0] / 2, 1)                          # half way from hue 0 to r
        self.assertNotAlmostEqual(got[0], 1.0, 1)

    def test_no_table(self):
        self.assertEqual(E.patches(bytes(0x40), [colour(0.0)]), [])
        self.assertEqual(E.patches(model(), []), [])
        bad = bytearray(model())
        bad[0x342] = 8
        with self.assertRaisesRegex(ValueError, '8 copies'):
            E.patches(bytes(bad), [colour(0.0)])

    def test_apply(self):
        blob = model()
        out = E.apply(blob, [E.Patch(0x80, b'abc')])
        self.assertEqual((len(out), out[0x80:0x84]), (len(blob), b'abc\x00'))


@unittest.skipUnless(ISO and CAPTURE, 'SC3_CONSOLE_ISO and SC3_COLOUR_CAPTURE not set')
class Console(unittest.TestCase):
    def test_every_byte(self):
        with open(str(CAPTURE)) as f:
            rows = json.load(f)
        with open(str(ISO), 'rb') as f:
            files, elf = A.tail_files(A.Window(f, A.find_file(f, A.ROOT_OLK))), A.executable(f)
        self.assertEqual(sorted(rows), ['8', '9'])
        for k, row in rows.items():
            colours = E.default_colours(elf, A.COLOUR_FIGHTER, int(k))
            for name, slot in (('body', A.BODY_SLOT + int(k)), ('weapon', A.WEAPON_SLOT + row['weapon_index'])):
                got = [(p.at, p.data.hex()) for p in E.patches(split(files[slot], strict=False)[0], colours)]
                with self.subTest(k=k, model=name):
                    self.assertGreater(len(got), 5)
                    self.assertEqual(got, [tuple(x) for x in row[name]])


if __name__ == '__main__':
    unittest.main()
