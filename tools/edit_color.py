#!/usr/bin/env python3
"""The console's EDIT COLOR (docs/formats/model.md 1.2): how a model file with a colour table (header word 14) is recoloured when
its fighter wears the colour number k = 8 or 9, FUN_002dac30 -> FUN_002da828 of the console's SLUS-21216.

The file holds each palette, and each block of lighting constants, in five more copies: red, green, blue, white and black.  A
colour is a hue, a saturation and a brightness; the two copies next to the hue are mixed in HSV, the result is drawn to the white copy
by 1 - saturation and to the black one by 1 - brightness, and goes where the model reads it.  Everything runs in the EE's
arithmetic (glow_capture.chop / fpu_add), so the bytes are the console's.  The colours are the executable's; they are read from the
player's own image (`default_colours`) and never kept here.
"""
from __future__ import annotations

import os
import struct
import sys
from typing import NamedTuple

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from console_capture import file_offset  # noqa: E402
from glow_capture import chop, fpu_add  # noqa: E402

Rgb = tuple[float, float, float]

TABLE_AT = 0x38                           # the model header's word 14
COPIES = 5                                # red, green, blue, white, black
WHITE, BLACK = 3, 4
FIRST_K = 8                               # the first colour number with a colour of its own: k = 8 + the table's column
COLOURS_PTR = 0x53f800                    # the executable's default colours, one table per (k >> 3) - 1
COLOURS_COLUMNS = 4
PSM8, PSM4 = 8, 4                         # a palette row's bits: 256 or 16 colours
# DAT_00467760: 1 / 2730 cut to a float32 (the nearest one is a bit higher) and 1 / 511
HUE_SCALE, UNIT_SCALE = chop(1 / 2730), float(np.float32(1 / 511))
BYTE_SCALE = float(np.float32(1 / 255))
HUES = 6.0
AMBIENT, DIFFUSE, SPECULAR = 1, 2, 4      # a block's flags, in the order its constants lie in


class Colour(NamedTuple):
    hue: float                            # 0 .. 6
    saturation: float
    brightness: float


class Patch(NamedTuple):
    at: int                               # the blob offset the model reads from
    data: bytes


def _div(a: float, b: float) -> float:
    """div.s to the nearest float32."""
    return float(np.float32(a / b))


def word_colour(word: int) -> Colour:
    """FUN_0011b638: a colour word's 14 bits of hue, 9 of saturation and 9 of brightness."""
    return Colour(chop((word >> 18) * HUE_SCALE), min(1.0, chop((word >> 9 & 0x1ff) * UNIT_SCALE)),
                  min(1.0, chop((word & 0x1ff) * UNIT_SCALE)))


def default_colours(elf: bytes, fighter: int, k: int) -> list[Colour]:
    """FUN_002d8188: the colours the executable `elf` gives the fighter id at the colour number k, one per part of the model; []
    without any (k < 8 among them)."""
    column = k & 7
    if k // 8 != 1 or column >= COLOURS_COLUMNS:
        return []
    base = struct.unpack_from('<I', elf, file_offset(elf, COLOURS_PTR))[0]
    at = file_offset(elf, base)
    rows = elf[at + 3]
    found = [struct.unpack_from('<2BHI', elf, at + 8 + 8 * i) for i in range(rows)]
    if not rows or any(r[1] != COLOURS_COLUMNS for r in found):
        raise ValueError('no table of the default colours at %#x: not the executable SLUS-21216' % base)
    for ident, _, first, counts in found:
        if ident == fighter:
            words = struct.unpack_from('<%dI' % (counts >> 4 * column & 15), elf, at + 8 + 8 * rows + 4 * (first + 4 * column))
            return [word_colour(w) for w in words]
    return []


def wrap(x: float, top: float) -> float:
    """FUN_0012f628: x brought into 0 .. top."""
    y = abs(x)
    if y >= top:
        y = fpu_add(y, -chop(top * int(_div(y, top))))
    return y if x >= 0.0 else fpu_add(top, -y)


def to_hsv(rgb: Rgb) -> Rgb:
    """FUN_0011b328."""
    r, g, b = rgb
    axis, top = (1, g) if r < g else (0, r)
    if top < b:
        axis, top = 2, b
    if top == 0.0:
        return 0.0, 0.0, 0.0
    low = min(rgb)
    saturation = fpu_add(1.0, -chop(low * _div(1.0, top)))
    span = fpu_add(top, -low)
    inv = _div(1.0, span) if span else 1.0
    if axis == 0:
        hue = chop(fpu_add(g, -b) * inv)
        return (fpu_add(hue, HUES) if hue < 0.0 else hue), saturation, top
    d = fpu_add(b, -r) if axis == 1 else fpu_add(r, -g)
    return fpu_add(chop(d * inv), 2.0 * axis), saturation, top


def _towards(a: Rgb, b: Rgb, t: float) -> Rgb:
    """FUN_00102fd0: a - a t + b t on VU0, each product and sum cut."""
    x, y, z = (chop(chop(p - chop(p * t)) + chop(q * t)) for p, q in zip(a, b))
    return x, y, z


def to_rgb(hsv: Rgb) -> Rgb:
    """FUN_0011af98."""
    h, s, v = hsv
    if int(h) >= HUES:
        h = wrap(h, HUES)
    i = int(h)
    f = fpu_add(h, -float(i))
    n = fpu_add(1.0, -f)
    base = ((1.0, f, 0.0), (n, 1.0, 0.0), (0.0, 1.0, f), (0.0, n, 1.0), (f, 0.0, 1.0), (1.0, 0.0, n))[i]
    full = _towards(base, (1.0, 1.0, 1.0), fpu_add(1.0, -min(max(s, 0.0), 1.0)))
    r, g, b = (min(max(chop(c * max(v, 0.0)), 0.0), 1.0) for c in full)
    return r, g, b


def copies_of(colour: Colour) -> tuple[int, int, float]:
    """The two copies next to the colour's hue and the second one's share: red to green, green to blue, blue to red."""
    i = int(colour.hue)
    if i >= HUES:
        return 0, 1, 0.0
    first = i // 2
    half = chop(fpu_add(colour.hue, -float(i)) * 0.5)
    return first, (first + 1) % 3, fpu_add(half, 0.5) if i & 1 else half


def mix(a: Rgb, b: Rgb, t: float) -> Rgb:
    """Two HSV colours, the hue the shorter way round."""
    d = fpu_add(b[0], -a[0])
    if d < -HUES / 2:
        d = fpu_add(d, HUES)
    elif d > HUES / 2:
        d = fpu_add(d, -HUES)
    u = fpu_add(1.0, -t)
    return (wrap(fpu_add(a[0], chop(d * t)), HUES), fpu_add(chop(a[1] * u), chop(b[1] * t)),
            fpu_add(chop(a[2] * u), chop(b[2] * t)))


def _shade(rgb: Rgb, white: Rgb, black: Rgb, colour: Colour) -> Rgb:
    out = _towards(rgb, white, fpu_add(1.0, -colour.saturation))
    return _towards(out, black, fpu_add(1.0, -colour.brightness))


def _palette(blob: bytes, copies: int, bits: int, colour: Colour) -> tuple[bytes, Rgb]:
    """FUN_002d83b0: a palette of 1 << bits colours mixed from its copies at `copies`, and its last colour before the packing."""
    first, second, t = copies_of(colour)
    n = 1 << bits
    size = 4 * n
    out, last = bytearray(), (0.0, 0.0, 0.0)
    for i in range(n):
        texel = [blob[copies + size * c + 4 * i:copies + size * c + 4 * i + 4] for c in (first, second, WHITE, BLACK)]
        a, b, white, black = ((chop(p[0] * BYTE_SCALE), chop(p[1] * BYTE_SCALE), chop(p[2] * BYTE_SCALE)) for p in texel)
        last = _shade(to_rgb(mix(to_hsv(a), to_hsv(b), t)), white, black, colour)
        out += bytes(min(int(chop(x * 255.0)), 255) for x in last) + texel[0][3:]
    return bytes(out), last


def _constants(blob: bytes, block: int, colour: Colour, stale: Rgb) -> Patch:
    """FUN_002d8d28: a block's lighting constants.  The function never turns its second copy into HSV: the call is missing, and the
    three words it mixes with are the ones the palettes left on the stack, the last colour made (`stale`)."""
    flags, pointers = blob[block + 1], blob[block + 2]
    at = block + 4 * pointers + 0x13 & ~0xf
    first, _, t = copies_of(colour)
    out = b''
    for flag in (AMBIENT, DIFFUSE, SPECULAR):
        if not flags & flag:
            continue
        rows = [struct.unpack_from('<4f', blob, at + 16 * c) for c in range(COPIES)]
        at += 16 * COPIES
        h, s, v = mix(to_hsv(rows[first][:3]), stale, t)
        mixed = to_rgb((h, min(max(s, 0.0), 1.0), min(max(v, 0.0), 1.0)))
        rgb = _shade(mixed, rows[WHITE][:3], rows[BLACK][:3], colour)
        out += struct.pack('<3f', *rgb) + (b'' if flag == SPECULAR else struct.pack('<f', rows[first][3]))
    return Patch(struct.unpack_from('<I', blob, block + 4)[0], out)


def patches(blob: bytes, colours: list[Colour]) -> list[Patch]:
    """FUN_002da828: what the console writes into the model `blob` for `colours`, one of them per part; [] without a colour table."""
    table = struct.unpack_from('<I', blob, TABLE_AT)[0]
    if not table or not colours:
        return []
    rows, blocks = blob[table], blob[table + 1]
    first = struct.unpack_from('<I', blob, table + 4)[0]
    out, stale = [], (0.0, 0.0, 0.0)
    for i in range(rows):
        part, bits, copies, _, at, data = struct.unpack_from('<4B2I', blob, first + 12 * i)
        if copies != COPIES or bits not in (PSM8, PSM4):
            raise ValueError('palette %d of the colour table has %d copies of %d bits' % (i, copies, bits))
        made, stale = _palette(blob, data, bits, colours[part if part < len(colours) else 0])
        out.append(Patch(at, made))
    for i in range(blocks):
        block = struct.unpack_from('<I', blob, table + 8 + 4 * i)[0]
        part, _, pointers, copies = blob[block:block + 4]
        if copies != COPIES or not pointers:
            raise ValueError('block %d of the colour table has %d copies, %d pointers' % (i, copies, pointers))
        made = _constants(blob, block, colours[part if part < len(colours) else 0], stale)
        out += [Patch(p, made.data) for p in struct.unpack_from('<%dI' % pointers, blob, block + 4)]
    return out


def apply(blob: bytes, changes: list[Patch]) -> bytes:
    """`blob` with `changes` written into it."""
    out = bytearray(blob)
    for at, data in changes:
        out[at:at + len(data)] = data
    return bytes(out)
