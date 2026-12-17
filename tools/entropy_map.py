#!/usr/bin/env python3
"""Shannon-entropy map of a file (used to tell plaintext / compressed / encrypted regions apart).

Usage: python3 -I tools/entropy_map.py FILE [BLOCK=4096] [--bar]
Reference values for 4 KiB blocks: random/encrypted ~7.95-7.96, LZ-compressed ~7.0-7.9,
MIPS code ~5-6, text ~4.5, zero/padding 0.
"""
import collections, math, sys
import pathlib


def ent(b):
    c = collections.Counter(b); n = len(b)
    return -sum(v / n * math.log2(v / n) for v in c.values()) if n else 0.0


def main():
    p = sys.argv[1]
    blk = int(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2].isdigit() else 4096
    bar = '--bar' in sys.argv
    d = pathlib.Path(p).read_bytes()
    print('%s: %d bytes, overall entropy %.3f' % (p, len(d), ent(d)))
    for o in range(0, len(d), blk):
        e = ent(d[o:o + blk])
        print('%#010x %5.2f %s' % (o, e, '#' * int(e * 4) if bar else ''))


if __name__ == '__main__':
    main()
