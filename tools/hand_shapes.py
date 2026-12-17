#!/usr/bin/env python3
"""The hand-shape table of the executable (docs/formats/animation.md 2.5): PTR_DAT_00429be8 (A10; B03 0x4295e8, the same
values less 0x600) holds per resource id (fighter +0x2328 = +0x2322) a pointer to 72 s16 = 36 shapes x (left, right) hand clip
indices into the hand pack a5/0002 (FUN_001e7e78: `table[id][shape * 2 + hand]`, hand 0 = left, 1 = right); a null pointer =
no table.  Writes docs/data/hand_shapes.csv: resource id, the 72 clip indices.

    python3 -I tools/hand_shapes.py <work/ghidra/b03/sc3game_B03.bin> docs/data/hand_shapes.csv [--build B03|A10]
"""
import argparse
import csv
import struct
import sys

BASE = 0x100000                          # the flat EE images start at 0x100000 (sc3ac_crypt.py image, A10 .bin)
TABLE = {'A10': 0x429be8, 'B03': 0x4295e8}
IDS = 0x30                               # resource ids 0 .. 0x2f
SHAPES = 72


def read_table(image, build='B03'):
    """{resource id: [72 clip indices]} of the ids with a table."""
    def u32(a):
        return struct.unpack_from('<I', image, a - BASE)[0]
    out = {}
    for i in range(IDS):
        p = u32(TABLE[build] + 4 * i)
        if p:
            out[i] = list(struct.unpack_from('<%dh' % SHAPES, image, p - BASE))
    return out


def write_csv(table, path):
    with open(path, 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['resource_id', 'clips'])
        for i, v in sorted(table.items()):
            w.writerow([i, ' '.join(str(x) for x in v)])


def read_csv(path):
    """{resource id: [72 clip indices]} from docs/data/hand_shapes.csv."""
    with open(path, newline='') as f:
        return {int(r['resource_id']): [int(x) for x in r['clips'].split()] for r in csv.DictReader(f)}


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('image')
    ap.add_argument('out')
    ap.add_argument('--build', default='B03', choices=sorted(TABLE))
    a = ap.parse_args(argv)
    with open(a.image, 'rb') as f:
        t = read_table(f.read(), a.build)
    write_csv(t, a.out)
    print('%d resource ids with a hand table -> %s' % (len(t), a.out))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
