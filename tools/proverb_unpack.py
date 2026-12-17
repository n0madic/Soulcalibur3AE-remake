#!/usr/bin/env python3
"""Unpack the PCSX2x6 'proverb.elf' boot stub (observation tool; plain LZMA, no cryptography).

proverb.elf = ELF32 with a single RWX PT_LOAD (vaddr 0x01cfcaa0, entry 0x01d0001c).  The first bytes of the
segment (file offset 0x60) are a small header followed by an LZMA stream (props 0x5D, dict 0xC000,
terminated by an end marker); the remainder of the segment is the unpacking stub.

Usage: python3 -I tools/proverb_unpack.py proverb.elf OUT.bin
"""
import lzma, struct, sys
import pathlib


def main():
    d = pathlib.Path(sys.argv[1]).read_bytes()
    hdr = struct.unpack('<6I', d[0x60:0x78])
    print('segment header words:', [hex(x) for x in hdr])
    assert d[0x78] == 0x5D, 'unexpected LZMA props byte'
    # stream starts at 0x78; stream length is given by hdr[5]=0x3548 (compressed incl. 5-byte props)
    end = 0x78 + hdr[5]
    dec = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE)
    out = dec.decompress(d[0x78:0x7D] + struct.pack('<q', -1) + d[0x7D:end])
    print('compressed %d bytes -> %d bytes (eof=%s)' % (hdr[5], len(out), dec.eof))
    pathlib.Path(sys.argv[2]).write_bytes(out)


if __name__ == '__main__':
    main()
