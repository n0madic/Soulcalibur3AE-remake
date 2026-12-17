#!/usr/bin/env python3
"""Namco 'NLZ' decompressor for the plain (unencrypted) LZ-compressed files on the SC3 AE dongle.

This is DECOMPRESSION ONLY.  The DVD executable SC3AC10.BIN is NLZ as well, but wrapped in the loader's stream
obfuscation - remove that first with tools/sc3ac_crypt.py (which can also call this decoder: `sc3ac_crypt.py image`).
It does not touch MagicGate/dongle cryptography (boot.bin).

Format (recovered from the disassembly of the loader SC3LOAD, function at 0x010013a0, and verified by
decoding SC3GAME / IRXPK246.301 / CPUDATA.BIN with *exact* consumption of the input):

    stream := ( flag  token* )*  0x00
    flag   := 1 byte, 0 terminates the stream; otherwise 7 tokens are described by bits 0..6
              (bit set -> literal, bit clear -> back-reference); bit 7 is a sentinel (loop ends when the
              remaining flag value is < 2).
    literal := 1 byte, copied to output
    ref     := 2 bytes big-endian v:  offset = (v & 0x7FF) or 0x800   (distance back from output end)
                                       length = ((v >> 11) & 0x1F) or 0x20
              bytes are copied one at a time (overlap allowed, RLE-style)

Containers on the dongle (all verified):
  SC3GAME        u32le load/entry address (0x00100000) + NLZ stream     -> flat EE memory image
  CPUDATA.BIN    u32le n(=30), u32le offsets[n+1] (0x80-aligned), n NLZ streams
  IRXPK246.301   one NLZ stream -> pack of IOP modules: {char name[0x10]; u32 size; pad to 0x40; ELF[size]}
                 entries aligned to 0x40

Usage:
  python3 -I tools/nlz.py sc3game  SC3GAME      OUT.bin
  python3 -I tools/nlz.py cpudata  CPUDATA.BIN  OUTDIR
  python3 -I tools/nlz.py irxpk    IRXPK246.301 OUTDIR
  python3 -I tools/nlz.py raw      IN OUT [offset]
"""
import os, struct, sys
import pathlib


def nlz_decode(src, pos=0):
    out = bytearray()
    n = len(src)
    while pos < n:
        t = src[pos]; pos += 1
        if t == 0:
            break
        while t >= 2:
            if t & 1:
                out.append(src[pos]); pos += 1
            else:
                v = (src[pos] << 8) | src[pos + 1]; pos += 2
                off = (v & 0x7FF) or 0x800
                ln = ((v >> 11) & 0x1F) or 0x20
                if off > len(out):
                    raise ValueError('back-reference before start of output at input offset %#x' % (pos - 2))
                for _ in range(ln):
                    out.append(out[-off])
            t >>= 1
    return bytes(out), pos


def cmd_sc3game(inp, outp):
    d = pathlib.Path(inp).read_bytes()
    dest = struct.unpack('<I', d[:4])[0]
    out, pos = nlz_decode(d, 4)
    pathlib.Path(outp).write_bytes(out)
    print('load/entry address : %#010x' % dest)
    print('input consumed     : %d of %d bytes' % (pos, len(d)))
    print('decoded size       : %d (%#x) -> memory %#x..%#x' % (len(out), len(out), dest, dest + len(out)))


def cmd_cpudata(inp, outdir):
    d = pathlib.Path(inp).read_bytes()
    n = struct.unpack('<I', d[:4])[0]
    offs = struct.unpack('<%dI' % (n + 1), d[4:4 + 4 * (n + 1)])
    os.makedirs(outdir, exist_ok=True)
    for i in range(n):
        out, pos = nlz_decode(d[offs[i]:offs[i + 1]], 0)
        pathlib.Path(os.path.join(outdir, 'cpudata_%02d.bin' % i)).write_bytes(out)
        print('%02d  src %#08x  packed %6d  consumed %6d  unpacked %7d' % (i, offs[i], offs[i + 1] - offs[i], pos, len(out)))


def cmd_irxpk(inp, outdir):
    d = pathlib.Path(inp).read_bytes()
    out, pos = nlz_decode(d, 0)
    os.makedirs(outdir, exist_ok=True)
    pathlib.Path(os.path.join(outdir, '_pack.bin')).write_bytes(out)
    p = 0
    while p + 0x40 <= len(out):
        name = out[p:p + 0x10].split(b'\0')[0].decode('latin-1')
        size = struct.unpack('<I', out[p + 0x10:p + 0x14])[0]
        if not name:
            break
        blob = out[p + 0x40:p + 0x40 + size]
        assert blob[:4] == b'\x7fELF', 'entry %s at %#x is not an ELF' % (name, p)
        pathlib.Path(os.path.join(outdir, name)).write_bytes(blob)
        print('%#08x  %-16s %7d bytes' % (p, name, size))
        p = (p + 0x40 + size + 0x3F) & ~0x3F


def main():
    a = sys.argv[1:]
    if len(a) < 3:
        print(__doc__); sys.exit(1)
    if a[0] == 'sc3game': cmd_sc3game(a[1], a[2])
    elif a[0] == 'cpudata': cmd_cpudata(a[1], a[2])
    elif a[0] == 'irxpk': cmd_irxpk(a[1], a[2])
    elif a[0] == 'raw':
        d = pathlib.Path(a[1]).read_bytes()
        out, pos = nlz_decode(d, int(a[3], 0) if len(a) > 3 else 0)
        pathlib.Path(a[2]).write_bytes(out); print('consumed', pos, 'decoded', len(out))
    else:
        print(__doc__)


if __name__ == '__main__':
    main()
