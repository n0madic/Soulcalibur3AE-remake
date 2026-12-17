#!/usr/bin/env python3
"""List / extract a PS2 IOP 'ROMDIR' image (BIOS rom0, ACLOAD, IOPRP*.img/IOPRP301.246).

Format (public, see PS2 ROM file system docs): the image starts with a table of 16-byte entries
{char name[10]; u16 extinfo_size; u32 file_size}; the first entry is RESET, the second ROMDIR (the table
itself), the third EXTINFO (concatenated per-file ext-info blobs).  File data follows, every file padded to
16 bytes, in table order, starting at offset 0 (RESET occupies the image start).
EXTINFO records: {u16 value; u8 len; u8 type}+payload; type 1 = date (BCD u32 YYYYMMDD), 2 = version
(value = major<<8|minor), 3 = comment string.

Usage:
  python3 -I tools/romdir.py list    IMAGE
  python3 -I tools/romdir.py extract IMAGE OUTDIR
"""
import os, struct, sys
import pathlib


def parse(path):
    d = pathlib.Path(path).read_bytes()
    i = d.find(b'RESET\0\0\0\0\0')
    if i < 0:
        raise ValueError('no RESET entry')
    ents = []
    off = i
    while True:
        e = d[off:off + 16]
        name = e[:10].rstrip(b'\0').decode('latin-1')
        ext, size = struct.unpack('<HI', e[10:16])
        if not name and not size:
            break
        ents.append([name or '-', ext, size, 0])
        off += 16
    fo = 0
    for e in ents:
        e[3] = fo
        fo += (e[2] + 15) & ~15
    return d, ents


def extinfo(d, ents):
    ei = [e for e in ents if e[0] == 'EXTINFO'][0]
    blob = d[ei[3]:ei[3] + ei[2]]
    pos = 0
    out = {}
    for name, ext, size, fo in ents:
        if not ext:
            continue
        seg = blob[pos:pos + ext]; pos += ext
        q = 0; info = {}
        while q + 4 <= len(seg):
            val = struct.unpack('<H', seg[q:q + 2])[0]; ln = seg[q + 2]; ty = seg[q + 3]; q += 4
            pl = seg[q:q + ln]; q += ln
            if ty == 1 and ln == 4: info['date'] = '%08x' % struct.unpack('<I', pl)[0]
            elif ty == 2: info['ver'] = '%d.%02d' % (val >> 8, val & 0xFF)
            elif ty == 3: info['comment'] = pl.rstrip(b'\0').decode('latin-1')
        out[name] = info
    return out


def main():
    a = sys.argv[1:]
    if len(a) < 2:
        print(__doc__); sys.exit(1)
    d, ents = parse(a[1])
    ei = extinfo(d, ents)
    if a[0] == 'list':
        print('%-10s %-9s %-9s %s' % ('name', 'offset', 'size', 'date / version / comment'))
        for n, ext, sz, fo in ents:
            i = ei.get(n, {})
            print('%-10s %#-9x %#-9x %s %s %s' % (n, fo, sz, i.get('date', ''), i.get('ver', ''), i.get('comment', '')))
    elif a[0] == 'extract':
        os.makedirs(a[2], exist_ok=True)
        for n, ext, sz, fo in ents:
            if n in ('RESET', '-'): continue
            pathlib.Path(os.path.join(a[2], n + ('.irx' if d[fo:fo+4] == b'\x7fELF' else '.bin'))).write_bytes(d[fo:fo + sz])
    else:
        print(__doc__)


if __name__ == '__main__':
    main()
