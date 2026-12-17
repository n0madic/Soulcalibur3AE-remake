#!/usr/bin/env python3
"""shadow_volumes.py - the fighters' shadow-volume records of the executable for the remake (docs/05 3 "Shadows").

FUN_001fc448 [B03] picks each side's records from three static tables of the executable (the image equals the running RAM there,
checked on a save state): the pointer table 0x42d358 (4 strings per fighter id below 0x50, FUN_001fc1a8), the table 0x42d858
(9 strings per weapon / resource id below 0x28, FUN_001fc240) and the list 0x42ddf8 of 0x20-byte rows {u32 id, 7 string
pointers} for the ids above 0x2f, ended by an id >= 0xff.  A string is byte 0 the scale letter, byte 3 the record count
(signed), then 8-byte records from byte 4: three unsigned sizes, the kind (s8), three signed offsets and the bone (s8); the
remake converts them as FUN_001fc2f8 does (remake/engine/shadow_volumes.gd).

The output is an empty glb whose root node carries extras.sc3_shadow_volumes = {
    "strings": [{"c": the scale letter's code, "r": [[sx, sy, sz, kind, ox, oy, oz, bone], ...]}, ...] (each string once),
    "fighters": [string index for id * 4 + k, 0x50 * 4], "weapons": [string index for id * 9 + row, 0x28 * 9],
    "weapon_list": [[id, 7 string indices], ...]}.

Usage: python3 -I tools/shadow_volumes.py <SC3AC10.BIN> <out.glb>
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gltf import Gltf  # noqa: E402

BASE = 0x100000
FIGHTER_TABLE = 0x42D358          # B03: FUN_001fc1a8's PTR_PTR_0042d358
FIGHTER_IDS = 0x50
FIGHTER_ROWS = 4
WEAPON_TABLE = 0x42D858           # B03: FUN_001fc240's PTR_DAT_0042d858
WEAPON_IDS = 0x28
WEAPON_ROWS = 9
WEAPON_LIST = 0x42DDF8            # B03: FUN_001fc240's list for the ids above 0x2f
LIST_ROW = 0x20
LIST_COLS = 7
LIST_END = 0xFF                   # a row whose id is this or more ends the list
RECORD = 8
HEAD = 4                          # the letter, two unused bytes, the count


def _u32(img, a):
    return struct.unpack_from('<I', img, a - BASE)[0]


def string(img, a):
    """The string at `a`: its scale letter's code and its records as raw integers (sizes unsigned, the rest signed)."""
    o = a - BASE
    n = struct.unpack_from('b', img, o + 3)[0]
    recs = [list(struct.unpack_from('BBBbbbbb', img, o + HEAD + RECORD * i)) for i in range(max(n, 0))]
    return dict(c=img[o], r=recs)


def tables(img):
    """The three tables with every string they point at, each string once."""
    index = {}
    strings = []

    def ref(a):
        if a not in index:
            index[a] = len(strings)
            strings.append(string(img, a))
        return index[a]

    fighters = [ref(_u32(img, FIGHTER_TABLE + 4 * i)) for i in range(FIGHTER_IDS * FIGHTER_ROWS)]
    weapons = [ref(_u32(img, WEAPON_TABLE + 4 * i)) for i in range(WEAPON_IDS * WEAPON_ROWS)]
    rows = []
    o = WEAPON_LIST
    while _u32(img, o) < LIST_END:
        rows.append([_u32(img, o)] + [ref(_u32(img, o + 4 * (j + 1))) for j in range(LIST_COLS)])
        o += LIST_ROW
    return dict(strings=strings, fighters=fighters, weapons=weapons, weapon_list=rows)


def volumes_gltf(img):
    """The tables as an empty glb (extras.sc3_shadow_volumes) and the manifest's info."""
    t = tables(img)
    g = Gltf()
    g.scene([g.node('shadow_volumes', extras=dict(sc3_shadow_volumes=t))])
    return g, dict(strings=len(t['strings']), records=sum(len(s['r']) for s in t['strings']), list_rows=len(t['weapon_list']))


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    import sys_font
    g, info = volumes_gltf(sys_font.exe_image(argv[1]))
    g.write(argv[2])
    print(info)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
