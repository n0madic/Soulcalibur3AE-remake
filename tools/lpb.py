#!/usr/bin/env python3
"""LPB lip-sync parser (voice.afs, even TOC indices). Format: docs/formats/lpb.md

Usage (always -I):
  python3 -I tools/lpb.py info voice.afs INDEX         # header + text + first frames of the lpb at TOC INDEX
  python3 -I tools/lpb.py csv  voice.afs INDEX         # frame table: frame,time_s,shape,flag,level
  python3 -I tools/lpb.py check voice.afs              # validates every lpb in the archive (structure invariants)
"""
import argparse
import os
import struct
import sys
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import afs  # noqa: E402

HEADER_SIZE = 0x94
REC_SIZE = 14
FPS = 60.0


def parse(d) -> dict[str, Any]:
    if d[:4] != b"lpb\0":
        raise ValueError("not an lpb")
    size, = struct.unpack_from("<I", d, 4)
    day, month, year, sec, minute, hour = d[8], d[9], struct.unpack_from("<H", d, 10)[0], d[12], d[13], d[14]
    version, frames, data_off, n1, n2 = struct.unpack_from("<IIIII", d, 0x10)
    count2, = struct.unpack_from("<H", d, 0x42)
    raw = d[0x44:0x94].split(b"\0")[0]
    text = raw.decode("cp932", "replace")
    recs = []
    for i in range(frames):
        r = d[data_off + i * REC_SIZE: data_off + (i + 1) * REC_SIZE]
        recs.append((r[0], r[1], r[2] | (r[3] << 8)))     # shape 0..5, flag 0xff/0x13, level u16
    return dict(size=size, stamp="%04d-%02d-%02d %02d:%02d:%02d" % (year, month, day, hour, minute, sec),
                version=version, frames=frames, data_offset=data_off, text=text, frames_list=recs,
                count2=count2, n1=n1, n2=n2)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("cmd", choices=["info", "csv", "check"])
    p.add_argument("archive")
    p.add_argument("index", nargs="?", type=int)
    a = p.parse_args()
    z = afs.Afs(a.archive)
    if a.cmd == "check":
        n = bad = 0
        for e in z.entries:
            if e.size < 4 or z.read_head(e, 4) != b"lpb\0":
                continue
            n += 1
            d = z.read(e)
            h = parse(d)
            ok = (h["size"] == e.size and h["data_offset"] == HEADER_SIZE and e.size == HEADER_SIZE + REC_SIZE * h["frames"]
                  and h["count2"] == h["frames"] and h["version"] == 0x102 and h["n1"] == 1 and h["n2"] == 1
                  and all(r[0] <= 5 and r[1] in (0xFF, 0x13) for r in h["frames_list"]))
            if not ok:
                bad += 1
                print("BAD", e.index)
        print("checked %d lpb, %d bad" % (n, bad))
        return
    e = z.entries[a.index]
    h = parse(z.read(e))
    if a.cmd == "info":
        print({k: v for k, v in h.items() if k != "frames_list"})
        print("first frames (shape, flag, level):", h["frames_list"][:12])
    else:
        print("frame,time_s,shape,flag,level")
        for i, (s, f, l) in enumerate(h["frames_list"]):
            print("%d,%.4f,%d,0x%02x,%d" % (i, i / FPS, s, f, l))


if __name__ == "__main__":
    main()
