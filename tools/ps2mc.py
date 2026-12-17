#!/usr/bin/env python3
"""PS2 memory card image tool (info / ls / extract / dump-fs / dump-spare).  Pure stdlib, read-only on inputs.

Supports three on-disk layouts (auto-detected):
  * 8,388,608 bytes  - 16384 pages x 512 B data only (MAME soulclb3 'sc31001-na-a.ic002');
                       the 16 B/page spare can be supplied separately with --spare (MAME '*_spr.ic002')
  * 8,650,752 bytes  - 8 MiB data followed by the 256 KiB spare area (original PCSX2x6 'NM00031.ps2')
  * 8,650,752 bytes  - interleaved 528-byte pages (512 data + 16 spare) (MAME 'sc31002-na-a.ic002',
                       and 'NM00031.ps2' after PCSX2x6 has re-saved it)

Usage:
  python3 -I tools/ps2mc.py info    IMAGE [--spare SPR]
  python3 -I tools/ps2mc.py ls      IMAGE [--spare SPR] [-r]
  python3 -I tools/ps2mc.py extract IMAGE OUTDIR [--spare SPR]
  python3 -I tools/ps2mc.py dump-spare IMAGE OUTFILE [--spare SPR]   # write the 256 KiB spare/ECC area
  python3 -I tools/ps2mc.py dump-fs IMAGE OUTFILE             # write de-interleaved 8 MiB data image

Format reference: Sony "PS2 Memory Card Format 1.2.0.0" (superblock page 0, indirect FAT cluster
list (IFC) -> FAT -> clusters; 512-byte directory entries).  See docs/01-boot-chain-and-security.md.
"""
import pathlib
import struct, sys, os, datetime

PAGE = 512
SPARE = 16

# --- directory entry mode bits ---
M_READ, M_WRITE, M_EXEC, M_PROT, M_FILE, M_DIR = 0x1, 0x2, 0x4, 0x8, 0x10, 0x20
M_COPY, M_HIDDEN, M_POCKET, M_PSX, M_USED = 0x40, 0x2000, 0x800, 0x1000, 0x8000


def mode_str(m):
    names = [(M_READ, 'r'), (M_WRITE, 'w'), (M_EXEC, 'x'), (M_PROT, 'P'), (M_FILE, 'F'), (M_DIR, 'D'),
             (M_COPY, 'c'), (0x400, '4'), (0x800, 'K'), (0x1000, 'S'), (0x2000, 'H'), (0x8000, 'E')]
    return ''.join(c if m & b else '-' for b, c in names)


class MC:
    def __init__(self, path, spare_path=None):
        raw = pathlib.Path(path).read_bytes()
        npages = 16384
        if len(raw) == npages * (PAGE + SPARE):
            # Two layouts exist for 8,650,752-byte images; auto-detect from the IFC cluster.
            ifc0 = struct.unpack('<I', raw[0x50:0x54])[0]

            def plausible(buf):
                v = struct.unpack('<I', buf[:4])[0]
                return v < 0x2000
            # (a) data (8 MiB) followed by all spare bytes   [PCSX2 / NM00031.ps2 style]
            if plausible(raw[ifc0 * 1024:ifc0 * 1024 + 4]):
                self.data = raw[:npages * PAGE]
                self.spare = raw[npages * PAGE:]
                self.layout = '8 MiB data + 256 KiB spare appended'
            else:
                # (b) interleaved 512 data + 16 spare per page   [MAME soulclb3a/sc31002 style]
                self.data = b''.join(raw[i*528:i*528+PAGE] for i in range(npages))
                self.spare = b''.join(raw[i*528+PAGE:(i+1)*528] for i in range(npages))
                self.layout = 'interleaved 512+16 per page'
        elif len(raw) % 512 == 0:
            self.data = raw
            self.spare = pathlib.Path(spare_path).read_bytes() if spare_path else None
            self.layout = 'raw 512' + (' + separate spare file' if spare_path else '')
        else:
            raise ValueError('unrecognised image size %d' % len(raw))
        d = self.data
        if d[:28] != b'Sony PS2 Memory Card Format ':
            raise ValueError('bad magic')
        self.version = d[28:40].rstrip(b'\0').decode()
        (self.page_len, self.ppc, self.ppb, _ff00, self.cpc, self.alloc_off, self.alloc_end,
         self.root_cluster, self.bb1, self.bb2) = struct.unpack('<HHHHIIIIII', d[0x28:0x48])
        self.ifc_list = [v for v in struct.unpack('<32I', d[0x50:0xd0]) if v not in (0, 0xFFFFFFFF)]
        self.bad_blocks = [v for v in struct.unpack('<32I', d[0xd0:0x150]) if v != 0xFFFFFFFF]
        self.card_type, self.card_flags = d[0x150], d[0x151]
        self.cluster_size = self.page_len * self.ppc
        self._load_fat()

    # ---- low level ----
    def cluster_abs(self, c):
        o = c * self.cluster_size
        return self.data[o:o + self.cluster_size]

    def _load_fat(self):
        per = self.cluster_size // 4
        fat_clusters = []
        for ifc in self.ifc_list:
            ent = struct.unpack('<%dI' % per, self.cluster_abs(ifc))
            for e in ent:
                if e != 0xFFFFFFFF:
                    fat_clusters.append(e)
        self.fat_clusters = fat_clusters
        fat = []
        for fc in fat_clusters:
            fat.extend(struct.unpack('<%dI' % per, self.cluster_abs(fc)))
        self.fat = fat

    def chain(self, first):
        out = []; c = first; seen = set()
        while True:
            if c in seen:
                raise ValueError('FAT loop')
            seen.add(c); out.append(c)
            e = self.fat[c]
            if not (e & 0x80000000):
                raise ValueError('FAT entry %d not marked valid: %#x' % (c, e))
            nxt = e & 0x7FFFFFFF
            if nxt == 0x7FFFFFFF:
                break
            c = nxt
        return out

    def read_chain(self, first, length=None):
        b = b''.join(self.cluster_abs(self.alloc_off + c) for c in self.chain(first))
        return b if length is None else b[:length]

    # ---- directories ----
    @staticmethod
    def _ts(b):
        _, s, mi, h, d, mo, y = struct.unpack('<BBBBBBH', b)
        try:
            return datetime.datetime(y, mo, d, h, mi, s).isoformat(' ')
        except ValueError:
            return 'invalid(%s)' % b.hex()

    def read_dir(self, first, nentries):
        raw = self.read_chain(first, nentries * 512)
        out = []
        for i in range(nentries):
            e = raw[i*512:(i+1)*512]
            mode, _pad, length, created, cluster, dirent, modified, attr = struct.unpack('<HHI8sII8sI', e[:36])
            name = e[0x40:0x60].split(b'\0')[0].decode('latin-1')
            out.append(dict(index=i, mode=mode, length=length, cluster=cluster, dirent=dirent,
                            created=self._ts(created), modified=self._ts(modified), attr=attr, name=name, raw=e))
        return out

    def walk(self, first=None, nentries=None, path=''):
        """Yield (path, entry) for the entire tree (excluding '.' and '..')."""
        if first is None:
            root = self.read_dir(self.root_cluster, 1)[0]
            first, nentries = root['cluster'], root['length']
        for e in self.read_dir(first, nentries):
            if not (e['mode'] & M_USED) or e['name'] in ('.', '..'):
                continue
            p = path + '/' + e['name']
            yield p, e
            if e['mode'] & M_DIR:
                yield from self.walk(e['cluster'], e['length'], p)

    def read_file(self, e):
        return self.read_chain(e['cluster'], e['length']) if e['length'] else b''


def cmd_info(mc, path):
    print('image            :', path)
    print('layout           :', mc.layout)
    print('version          :', mc.version)
    print('page_len         :', mc.page_len, ' pages/cluster:', mc.ppc, ' pages/block:', mc.ppb)
    print('clusters/card    :', mc.cpc, ' (%d bytes)' % (mc.cpc * mc.cluster_size))
    print('alloc_offset     : %d  alloc_end: %d  (%d allocatable clusters)' % (mc.alloc_off, mc.alloc_end, mc.alloc_end + 1 - 0))
    print('rootdir_cluster  :', mc.root_cluster)
    print('backup blocks    : %#x %#x' % (mc.bb1, mc.bb2))
    print('ifc_list         :', mc.ifc_list, ' fat clusters:', len(mc.fat_clusters))
    print('bad blocks       :', mc.bad_blocks)
    print('card_type/flags  : %#x %#x' % (mc.card_type, mc.card_flags))
    used = sum(1 for e in mc.fat[:mc.alloc_end] if e & 0x80000000)
    print('used FAT entries :', used, 'of', mc.alloc_end, '(%d bytes)' % (used * mc.cluster_size))


def cmd_ls(mc, rec=True):
    print('%-6s %-10s %-7s %-19s %-19s %s' % ('mode', 'size', 'clust', 'created', 'modified', 'path'))
    for p, e in mc.walk():
        print('%04x %s %-10d %-7d %-19s %-19s %s%s' % (e['mode'], mode_str(e['mode']), e['length'], e['cluster'],
              e['created'], e['modified'], p, '/' if e['mode'] & M_DIR else ''))


def cmd_extract(mc, out):
    for p, e in mc.walk():
        dst = os.path.join(out, p.lstrip('/'))
        if e['mode'] & M_DIR:
            os.makedirs(dst, exist_ok=True)
        else:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            pathlib.Path(dst).write_bytes(mc.read_file(e))
            print('extracted', p, e['length'])


def main():
    a = sys.argv[1:]
    if len(a) < 2:
        print(__doc__); sys.exit(1)
    cmd, img = a[0], a[1]
    spare = a[a.index('--spare')+1] if '--spare' in a else None
    mc = MC(img, spare)
    if cmd == 'info': cmd_info(mc, img)
    elif cmd == 'ls': cmd_ls(mc)
    elif cmd == 'extract': cmd_extract(mc, a[2])
    elif cmd == 'dump-fs': pathlib.Path(a[2]).write_bytes(mc.data)
    elif cmd == 'dump-spare':
        if mc.spare is None:
            sys.exit('no spare data in this image (pass --spare FILE)')
        pathlib.Path(a[2]).write_bytes(mc.spare)
    else:
        print(__doc__)


if __name__ == '__main__':
    main()
