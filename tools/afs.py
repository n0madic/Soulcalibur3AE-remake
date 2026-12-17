#!/usr/bin/env python3
"""CRI AFS archive tool (Soul Calibur III Arcade Edition: bgm.afs, voice.afs, se.afs, movie.afs).

Usage (always run with -I):
  python3 -I tools/afs.py info    ARCHIVE.afs
  python3 -I tools/afs.py list    ARCHIVE.afs [--all]        # --all includes dummy/empty entries
  python3 -I tools/afs.py extract ARCHIVE.afs OUTDIR [--all] [--flat]
  python3 -I tools/afs.py csv     ARCHIVE.afs [ARCHIVE2.afs ...] -o out.csv

Format (see docs/formats/afs.md):
  0x00  'AFS\\0'
  0x04  u32 file_count
  0x08  file_count x { u32 offset, u32 size }
  ....  u32 name_table_offset, u32 name_table_size   (directly after the TOC)
  ....  zero padding up to the first data offset (0x800 aligned)
  data  entries, each starting on a 0x800 boundary
  name table (at name_table_offset): file_count x 48-byte records:
        char[32] name (NUL padded), u16 year, u16 month, u16 day,
        u16 hour, u16 minute, u16 second, u32 size
"""
import argparse
import contextlib
import csv
import os
import struct
import sys
from collections import namedtuple

Entry = namedtuple("Entry", "index offset size name mtime name_size")

ADX_MAGIC = b"\x80\x00"


class AfsError(Exception):
    pass


class Afs:
    """An archive's TOC and name table.  The file is opened for each read and not kept: nobody closes an Afs."""

    def __init__(self, path):
        self.path = path
        self.file_size = os.path.getsize(path)
        hdr = self._read_at(0, 8)
        if len(hdr) < 8 or hdr[:4] != b"AFS\0":
            raise AfsError("not an AFS archive: %s" % path)
        self.count = struct.unpack("<I", hdr[4:8])[0]
        toc = self._read_at(8, self.count * 8 + 8)
        self.toc = [struct.unpack_from("<II", toc, i * 8) for i in range(self.count)]
        self.name_off, self.name_size = struct.unpack_from("<II", toc, self.count * 8)
        self.names = self._read_names()
        self.entries = []
        for i, (off, size) in enumerate(self.toc):
            nm, mt, ns = self.names[i] if self.names else ("", None, None)
            self.entries.append(Entry(i, off, size, nm, mt, ns))

    def _read_at(self, offset, size):
        with open(self.path, "rb") as f:
            f.seek(offset)
            return f.read(size)

    def _read_names(self):
        """Return list of (name, (y,m,d,h,mi,s), size) or None when the table is absent/truncated."""
        if not self.name_off or not self.name_size:
            return None
        if self.name_off + self.name_size > self.file_size:
            return None  # movie.afs: table points beyond EOF
        t = self._read_at(self.name_off, self.name_size)
        out = []
        for i in range(self.count):
            r = t[i * 48:(i + 1) * 48]
            if len(r) < 48:
                out.append(("", None, None))
                continue
            name = r[:32].split(b"\0")[0].decode("latin-1")
            mt = struct.unpack_from("<6H", r, 32)
            ns = struct.unpack_from("<I", r, 44)[0]
            out.append((name, mt, ns))
        return out

    def read(self, e):
        return self._read_at(e.offset, e.size)

    def read_head(self, e, n=64):
        return self._read_at(e.offset, min(n, e.size))

    def is_dummy(self, e):
        return e.size == 0 or e.name.startswith("dummy") or "_dummy" in e.name


def cmd_info(a):
    z = Afs(a.archive)
    print("file:", a.archive, "(%d bytes)" % z.file_size)
    print("count:", z.count)
    print("name table: offset=0x%x size=%d (%s)" % (z.name_off, z.name_size,
          "present" if z.names else "ABSENT/beyond EOF"))
    nz = [e for e in z.entries if e.size]
    print("non-empty entries:", len(nz), " empty:", z.count - len(nz))
    print("dummy-named:", sum(1 for e in z.entries if z.is_dummy(e)))
    print("payload bytes:", sum(e.size for e in z.entries))
    if z.names:
        bad = [e for e in z.entries if e.name_size != e.size]
        print("name-record size != TOC size:", len(bad))


def cmd_list(a):
    z = Afs(a.archive)
    for e in z.entries:
        if not a.all and z.is_dummy(e):
            continue
        mt = "%04d-%02d-%02d %02d:%02d:%02d" % e.mtime if e.mtime else "-"
        print("%5d 0x%08x %10d %s  %s" % (e.index, e.offset, e.size, mt, e.name))


def _safe_name(e, magic):
    """Sanitised relative output path: no '..'/absolute components, extension fixed from the data magic
    (stored names are truncated to 32 chars, e.g. 'vjXX_enter_NNNN.a')."""
    parts = [p for p in (e.name or "").replace("\\", "/").split("/") if p not in ("", ".", "..")]
    if not parts:
        parts = ["%05d" % e.index]
    base, ext = os.path.splitext(parts[-1])
    want = {b"lpb\0": ".lpb", b"\x80\x00": ".adx"}.get(magic[:4]) or {b"\x80\x00": ".adx"}.get(magic[:2])
    if want and ext.lower() != want:
        # truncated extension (".a", ".ad") or none -> replace; a different real extension is kept after the base
        base = parts[-1] if ext.lower() not in (".a", ".ad", ".adx", ".lp", ".lpb", ".l", "") else base
        parts[-1] = base + want
    return parts


def cmd_extract(a):
    z = Afs(a.archive)
    os.makedirs(a.outdir, exist_ok=True)
    root = os.path.abspath(a.outdir)
    n = 0
    for e in z.entries:
        if not a.all and z.is_dummy(e):
            continue
        parts = _safe_name(e, z.read_head(e, 4))
        if a.flat:
            parts = ["_".join(parts)]
        if a.index_prefix:
            parts = parts[:-1] + ["%05d_%s" % (e.index, parts[-1])]
        dst = os.path.join(root, *parts)
        if os.path.exists(dst):  # duplicate (truncated) names -> disambiguate with the TOC index
            r, x = os.path.splitext(dst)
            dst = "%s__%d%s" % (r, e.index, x)
        if not os.path.abspath(dst).startswith(root + os.sep):
            raise AfsError("unsafe path " + e.name)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "wb") as o:
            o.write(z.read(e))
        n += 1
    print("extracted %d files to %s" % (n, a.outdir))


CSV_FIELDS = ["archive", "index", "offset", "size", "name", "dummy", "mtime", "magic"]


def csv_rows(path):
    z = Afs(path)
    arch = os.path.basename(path)
    for e in z.entries:
        h = z.read_head(e, 4)
        magic = "lpb" if h[:4] == b"lpb\0" else ("adx" if h[:2] == ADX_MAGIC else h.hex())
        mt = "%04d-%02d-%02dT%02d:%02d:%02d" % e.mtime if e.mtime else ""
        yield [arch, e.index, "0x%x" % e.offset, e.size, e.name, int(z.is_dummy(e)), mt,
               magic if e.size else ""]


def cmd_csv(a):
    with contextlib.ExitStack() as stack:
        out = stack.enter_context(open(a.output, "w", newline="")) if a.output else sys.stdout
        w = csv.writer(out)
        w.writerow(CSV_FIELDS)
        for p in a.archives:
            for r in csv_rows(p):
                w.writerow(r)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    x = s.add_parser("info"); x.add_argument("archive"); x.set_defaults(fn=cmd_info)
    x = s.add_parser("list"); x.add_argument("archive"); x.add_argument("--all", action="store_true"); x.set_defaults(fn=cmd_list)
    x = s.add_parser("extract"); x.add_argument("archive"); x.add_argument("outdir")
    x.add_argument("--all", action="store_true", help="include dummy/empty entries")
    x.add_argument("--flat", action="store_true", help="replace '/' in names with '_'")
    x.add_argument("--index-prefix", action="store_true", help="prefix files with the TOC index (avoids duplicate-name collisions)")
    x.set_defaults(fn=cmd_extract)
    x = s.add_parser("csv"); x.add_argument("archives", nargs="+"); x.add_argument("-o", "--output"); x.set_defaults(fn=cmd_csv)
    a = p.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
