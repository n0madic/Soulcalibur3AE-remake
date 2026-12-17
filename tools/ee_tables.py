#!/usr/bin/env python3
"""ee_tables.py - dump content tables from the decoded EE image of SC3 Arcade Edition (build A10).

Input : sc3game_dec.bin  (flat image, load address 0x00100000; produced by tools/nlz.py sc3game ...)
Output: docs/data/characters.csv, docs/data/stages.csv (ids, slots and table fields: no names, docs/08 section 2),
        docs/data/ee_names.csv (each profile record's names) and docs/data/ee_text_en.tsv (the English text table); the last
        two are game text and stay out of git (.gitignore).

Usage (always python3 -I):
    python3 -I tools/ee_tables.py <sc3game_dec.bin> <outdir> [root.olk]

If root.olk is given, slot occupancy (non-empty slots) of the sub-archives is added to the CSVs.
Addresses used here are documented in docs/04-content-tables.md (section "Tables in the EE image").
"""
import csv
import os
import struct
import sys
from typing import Any

BASE = 0x00100000

# ---- table addresses in the A10 image (all [C], see docs/04-content-tables.md) ----------------------------
ADDR_FIGHTER_PTRS = 0x428BC8   # u32[239]  pointer table, index = fighter id (1..0xee); structs are 0x28 bytes
ADDR_PROFILE_TBL = 0x42A800    # 16-byte records {ja(SJIS), UPPER, Full, kerned}; index = profile id (0..63)
ADDR_ID_TO_PROFILE = 0x42B490  # u8[0x80] fighter id -> profile id (0x3e = none)
ADDR_ID_TO_ROSTER = 0x4C477E   # u16[0x31] fighter id -> roster row (0..29) or 0xffff
ADDR_ROSTER_ROWS = 0x4C4650    # 10-byte rows (5 x s16) per roster index 0..29
ADDR_STAGE_BASE = 0x42A436     # s16[56]  stage id -> first a4 slot (index = id; entry 0 is at 0x42a438-2? see below)
ADDR_STAGE_BASE0 = 0x42A438    # s16[56]  stage id -> first a4 slot
ADDR_STAGE_VARIANTS = 0x42A4A8  # s16[56] number of variants (layouts) per stage id
ADDR_STAGESEL_T1 = 0x4D3240    # 30 x 12-byte records {u32 (stage<<16|cell), u32 (x<<8|6), u32 0}
ADDR_STAGESEL_T2 = 0x4D33A8    # 30 x 12-byte records {u32 (stage<<16|cell), u32 (bgm?<<8), u32 text id 0x06000000+idx}
ADDR_TEXT_EN = 0x41ED68        # embedded English system text table (551 strings)
ADDR_TEXT_JA = 0x41B728        # embedded Japanese system text table (551 strings, 16-bit glyph codes)



class Image:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.d = f.read()

    def u8(self, a):
        return self.d[a - BASE]

    def u16(self, a):
        return struct.unpack_from("<H", self.d, a - BASE)[0]

    def s16(self, a):
        return struct.unpack_from("<h", self.d, a - BASE)[0]

    def u32(self, a):
        return struct.unpack_from("<I", self.d, a - BASE)[0]

    def cstr(self, a, enc="latin1"):
        o = a - BASE
        e = self.d.index(b"\0", o)
        return self.d[o:e].decode(enc, errors="replace")

    def text_table(self, a):
        """language text table: u32 lang, u32 count, u32 offsets[count], strings"""
        o = a - BASE
        lang, cnt = struct.unpack_from("<II", self.d, o)
        offs = struct.unpack_from("<%dI" % cnt, self.d, o + 8)
        base = o + 8 + 4 * cnt
        out = []
        for x in offs:
            e = self.d.index(b"\0", base + x)
            out.append(self.d[base + x:e])
        return lang, out


def olk_nonempty(path, root_slot):
    """return set of non-empty slot indices of sub-archive `root_slot` (1..5) of root.olk"""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import olk
    with open(path, "rb") as f:
        arcs = dict(olk.top_archives(f))
        c, doff, dsize, stamp, ents = olk.read_dir(f, arcs[root_slot])
    return {i for (i, off, size, st) in ents if size}


def build_characters(img, root=None):
    a1 = olk_nonempty(root, 1) if root else None
    a5 = olk_nonempty(root, 5) if root else None
    rows = []
    # roster rows
    roster_rows = []
    for r in range(30):
        a = ADDR_ROSTER_ROWS + 10 * r
        roster_rows.append([img.s16(a + 2 * k) for k in range(5)])
    id2roster = {}
    for i in range(0x31):   # the map holds 49 entries (ids 0..48); the bytes after it are other data
        v = img.u16(ADDR_ID_TO_ROSTER + 2 * i)
        if v != 0xFFFF and i != 0:
            id2roster[i] = v
    for fid in range(1, 0xEF):
        p = img.u32(ADDR_FIGHTER_PTRS + 4 * fid)
        if not p:
            continue
        age, h, w, female, cls, m1, m2, m3, m4, x10, prof_order, _ = struct.unpack_from(
            "<HHHBBHHHHHHh", img.d, p - BASE)
        pid = profile_of(img, fid)
        roster = id2roster.get(fid, -1)
        row: dict[str, Any] = {
            "fighter_id": fid,
            "hex": "0x%02x" % fid,
            "roster_idx": roster,
            "profile_id": "" if pid is None else pid,
            "class": cls,
            "age": age,
            "height_cm": h,
            "weight_kg": w,
            "female": female,
            "alias_ids": "/".join(str(x) for x in (m1, m2, m3, m4)),
            "home_stage_id": prof_order & 0xFF,
        }
        if roster >= 0:
            r0, r1, r2, r3, r4 = roster_rows[roster]
            nxt = roster_rows[roster + 1][4] if roster + 1 < 30 else 663
            row.update({
                "a1_cmd_slot": fid * 8,
                "a1_text_slots": "%d-%d" % (fid * 8 + 1, fid * 8 + 7),
                "a5_char_voiceA": "%d-%d" % (r0, r0 + 5),
                "a5_char_voiceB": "%d-%d" % (r1, r1 + 5),
                "has_alt_voice": r2,
                "a5_weapon": "%d-%d" % (r3, r3 + 7),
                "a5_motion": "%d-%d" % (r4, nxt - 1),
            })
            if a1 is not None and a5 is not None:
                row["a1_cmd_present"] = int(fid * 8 in a1)
                row["a1_text_slots_present"] = sum(1 for k in range(1, 8) if fid * 8 + k in a1)
                row["a5_nonempty_slots"] = sum(1 for s in list(range(r0, r0 + 6)) + list(range(r1, r1 + 6)) +
                                               list(range(r3, r3 + 8)) + list(range(r4, nxt)) if s in a5)
        rows.append(row)
    return rows


def profile_of(img, fid):
    """The profile record index of fighter `fid`, None without one (0x3e (62) = 'no profile', FUN_001f0e90; values >= 0x40 are
    special / invalid)."""
    pid = img.u8(ADDR_ID_TO_PROFILE + fid) if fid < 0x80 else 0x3E
    return pid if pid < 62 else None


def build_names(img):
    """The profile records' names of the fighter ids with one: Japanese (Shift-JIS), capitals and full (ee_names.csv, game text
    kept out of git)."""
    rows = []
    for fid in range(1, 0x80):
        pid = profile_of(img, fid)
        if pid is None or not img.u32(ADDR_FIGHTER_PTRS + 4 * fid):
            continue
        rec = ADDR_PROFILE_TBL + 16 * pid
        rows.append({"fighter_id": fid, "profile_id": pid, "name": img.cstr(img.u32(rec + 4)),
                     "full_name": img.cstr(img.u32(rec + 8)), "name_ja_sjis": img.cstr(img.u32(rec), "cp932")})
    return rows


def build_stages(img, root=None):
    """Stage tables. Text ids are 1-based (`FUN_002943b8`: index = (id & 0xffff) - 1)."""
    a4 = olk_nonempty(root, 4) if root else None
    sel = {}   # stage id -> {variant: (cell, text id)}
    t1 = {}
    for i in range(30):
        w0, w1, w2 = (img.u32(ADDR_STAGESEL_T1 + 12 * i + 4 * k) for k in range(3))
        t1.setdefault((w0 >> 16) & 0x1FF, []).append((w0 & 0xFFFF, w1 >> 8))
        w0, w1, w2 = (img.u32(ADDR_STAGESEL_T2 + 12 * i + 4 * k) for k in range(3))
        if w2:
            sel.setdefault((w0 >> 16) & 0x1FF, {})[(w0 >> 16) >> 9] = (w0 & 0xFFFF, w2, w1 >> 8)
    rows = []
    for sid in range(56):
        base = img.s16(ADDR_STAGE_BASE0 + 2 * sid)
        nvar = img.s16(ADDR_STAGE_VARIANTS + 2 * sid)
        row = {"stage_id": sid, "hex": "0x%02x" % sid, "a4_base_slot": base, "variants": nvar,
               "a4_slots": ";".join(str(base + 7 * v) for v in range(nvar))}
        if a4 is not None:
            row["a4_present"] = ";".join(str(base + 7 * v) for v in range(nvar) if base + 7 * v in a4)
        sv = sel.get(sid, {})
        row["select_entries"] = ";".join("v%d:cell%d:0x%08x" % (v, c, t) for v, (c, t, x) in sorted(sv.items()))
        row["select_t2_b"] = "0x%02x" % sv[min(sv)][2] if sv else ""
        row["select_t1_x"] = ";".join("cell%d:0x%02x" % (c, x) for c, x in t1.get(sid, []))
        rows.append(row)
    return rows


def write_csv(path, rows):
    keys = []
    for r in rows:
        for k in r:
            if k not in keys:
                keys.append(k)
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, keys)
        w.writeheader()
        for r in rows:
            w.writerow(r)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    img = Image(sys.argv[1])
    out = sys.argv[2]
    root = sys.argv[3] if len(sys.argv) > 3 else None
    os.makedirs(out, exist_ok=True)
    write_csv(os.path.join(out, "characters.csv"), build_characters(img, root))
    write_csv(os.path.join(out, "stages.csv"), build_stages(img, root))
    write_csv(os.path.join(out, "ee_names.csv"), build_names(img))
    lang, en = img.text_table(ADDR_TEXT_EN)
    with open(os.path.join(out, "ee_text_en.tsv"), "w", encoding="utf-8") as f:
        for i, s in enumerate(en):
            f.write("%d\t%s\n" % (i, s.decode("latin1").replace("\n", "\\n")))
    print("ok")


if __name__ == "__main__":
    main()
