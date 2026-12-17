#!/usr/bin/env python3
"""olnk container reader (Namco SC3 AE root.olk). See docs/formats/olnk.md."""
import struct, sys

ALIGN = 0x800

def read_dir(f, base):
    """Parse one olnk directory at absolute offset `base`.
    Returns (count, data_off, data_size, stamp, entries[(idx, off, size, stamp)])  (off relative to data_off)."""
    f.seek(base)
    hdr = f.read(0x20)
    count, magic, align, _ = struct.unpack('<I4sII', hdr[:16])
    if magic != b'olnk':
        raise ValueError(f'no olnk magic at {base:#x}')
    doff, dsize, stamp, _ = struct.unpack('<IIII', hdr[16:32])
    raw = f.read(16 * count)
    ents = []
    for i in range(count):
        off, size, st, _ = struct.unpack('<IIII', raw[i*16:(i+1)*16])
        ents.append((i, off, size, st))
    return count, doff, dsize, stamp, ents

def top_archives(f):
    """Return [(archive_index, abs_base)] for the 5 sub-archives of root.olk (entry 0 is a stub header)."""
    c, doff, dsize, stamp, ents = read_dir(f, 0)
    return [(i, doff + off) for (i, off, size, st) in ents if i >= 1 and size]

def extract(path, outdir):
    import os
    with open(path, 'rb') as f:
        for ai, base in top_archives(f):
            c, d, s, st, ents = read_dir(f, base)
            od = os.path.join(outdir, f'a{ai}')
            os.makedirs(od, exist_ok=True)
            for (i, off, size, stamp) in ents:
                if not size:
                    continue
                f.seek(base + d + off)
                with open(os.path.join(od, f'{i:04d}.bin'), 'wb') as o:
                    o.write(f.read(size))
            print(f'archive {ai}: {sum(1 for e in ents if e[2])} files -> {od}')

if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'list':
        p = sys.argv[2]; base = int(sys.argv[3], 0)
        with open(p, 'rb') as f:
            c, doff, dsize, stamp, ents = read_dir(f, base)
            print('count', c, 'data_off', hex(doff), 'data_size', hex(dsize), 'stamp', hex(stamp))
            for i, off, size, st in ents:
                if size:
                    print(i, hex(off), size, hex(st))
    elif cmd == 'extract':
        extract(sys.argv[2], sys.argv[3])
    else:
        sys.exit('usage: olk.py list <root.olk> <base> | extract <root.olk> <outdir>')
