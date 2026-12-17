#!/usr/bin/env python3
"""List an ISO9660 image (PVD, directory tree, LBA/size of every file, tail after volume end).

Usage: python3 -I tools/iso_list.py IMAGE.iso [--csv out.csv]
Read-only. Pure stdlib.
"""
import struct, sys, os, csv
from typing import Any

SEC = 2048

def parse_dirrec(b, o) -> dict[str, Any]:
    ln = b[o]
    if ln == 0:                        # the callers skip the sector padding: a zero length here is a broken record
        raise ValueError('empty directory record at %#x' % o)
    ext_attr = b[o+1]
    lba = struct.unpack('<I', b[o+2:o+6])[0]
    size = struct.unpack('<I', b[o+10:o+14])[0]
    y, mo, d, h, mi, s, tz = b[o+18:o+25]
    flags = b[o+25]
    nlen = b[o+32]
    name = b[o+33:o+33+nlen]
    if name == b'\x00': name = '.'
    elif name == b'\x01': name = '..'
    else: name = name.decode('latin-1')
    return dict(len=ln, lba=lba, size=size, flags=flags, name=name,
                date='%04d-%02d-%02d %02d:%02d:%02d' % (1900+y, mo, d, h, mi, s), tz=tz)

def read_dir(f, lba, size):
    f.seek(lba*SEC)
    data = f.read(size)
    out = []; o = 0
    while o < len(data):
        if data[o] == 0:
            o = (o // SEC + 1) * SEC
            continue
        r = parse_dirrec(data, o)
        out.append(r); o += r['len']
    return out

def walk(f, lba, size, path, res):
    for r in read_dir(f, lba, size):
        if r['name'] in ('.', '..'):
            continue
        p = path + '/' + r['name']
        isdir = bool(r['flags'] & 2)
        res.append(dict(path=p, lba=r['lba'], size=r['size'], isdir=isdir, date=r['date'], flags=r['flags']))
        if isdir:
            walk(f, r['lba'], r['size'], p, res)

def main():
    img = sys.argv[1]
    with open(img, 'rb') as f:
        fsize = os.path.getsize(img)
        f.seek(16*SEC); pvd = f.read(SEC)
        assert pvd[1:6] == b'CD001'
        vol_id = pvd[40:72].decode().strip()
        nsec = struct.unpack('<I', pvd[80:84])[0]
        root = parse_dirrec(pvd, 156)
        print('volume id      :', vol_id)
        print('system id      :', repr(pvd[8:40].decode().strip()))
        print('volume sectors :', nsec, '(%d bytes)' % (nsec*SEC))
        print('image size     :', fsize, '(%d sectors)' % (fsize/SEC))
        print('tail after ISO : %d bytes (%d sectors) starting at LBA %d' % (fsize-nsec*SEC, (fsize-nsec*SEC)//SEC, nsec))
        print('publisher/preparer/app:', pvd[318:446].decode().strip(), '|', pvd[446:574].decode().strip(), '|', pvd[574:702].decode().strip())
        print('created        :', pvd[813:830])
        res = []
        walk(f, root['lba'], root['size'], '', res)
    res.sort(key=lambda r: r['lba'])
    for r in res:
        print('%8d %12d %s %s%s' % (r['lba'], r['size'], r['date'], r['path'], '/' if r['isdir'] else ''))
    if '--csv' in sys.argv:
        out = sys.argv[sys.argv.index('--csv')+1]
        with open(out, 'w', newline='') as c:
            w = csv.writer(c)
            w.writerow(['path', 'type', 'lba', 'byte_offset', 'size_bytes', 'sectors', 'end_lba', 'mtime'])
            for r in res:
                w.writerow([r['path'], 'dir' if r['isdir'] else 'file', r['lba'], r['lba']*SEC, r['size'],
                            (r['size']+SEC-1)//SEC, r['lba']+max(1, (r['size']+SEC-1)//SEC)-1, r['date']])
if __name__ == '__main__':
    main()
