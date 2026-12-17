#!/usr/bin/env python3
"""Compare a dumped EE RAM image (PCSX2 savestate 'eeMemory.bin', 32 MiB) with the statically decoded A10 image.

Purpose: find out which build the emulator actually executes.  If the code range matches byte for byte, the
running program is the dongle's SC3GAME (build A10); large differences mean another build (probably the DVD's
SC3AC10.BIN, B03) is running, and the RAM dump is then the only readable copy of that code.

Usage:
  python3 -I tools/ee_ram_compare.py eeMemory.bin sc3game_A10.bin [--base 0x100000] [--code-end 0x38ca18]

The code range 0x100000-0x38ca18 is the .text of A10 (found by function-prologue density, see doc 02); the
data range after it legitimately differs at run time (initialised variables change).
"""
import pathlib
import sys


def main():
    a = sys.argv[1:]
    if len(a) < 2:
        print(__doc__); sys.exit(1)
    ram = pathlib.Path(a[0]).read_bytes()
    img = pathlib.Path(a[1]).read_bytes()
    base = int(a[a.index('--base') + 1], 0) if '--base' in a else 0x100000
    code_end = int(a[a.index('--code-end') + 1], 0) if '--code-end' in a else 0x38CA18
    print('RAM image: %d bytes; reference image: %d bytes; base %#x' % (len(ram), len(img), base))
    n = min(code_end, base + len(img)) - base
    same = sum(1 for i in range(n) if ram[base + i] == img[i]) if n < 1 << 22 else None
    blk = 0x1000
    bad = []
    for o in range(0, n, blk):
        if ram[base + o: base + min(o + blk, n)] != img[o: min(o + blk, n)]:
            bad.append(base + o)
    print('code range %#x-%#x: %d bytes, identical bytes %s, differing 4 KiB blocks %d / %d' %
          (base, base + n, n, same, len(bad), (n + blk - 1) // blk))
    if bad:
        print('first differing blocks:', ', '.join('%#x' % x for x in bad[:12]))
        print('=> the code in RAM is NOT the A10 SC3GAME image (or has been patched).')
    else:
        print('=> RAM code is byte-identical to A10 (the dongle SC3GAME).')


if __name__ == '__main__':
    main()
