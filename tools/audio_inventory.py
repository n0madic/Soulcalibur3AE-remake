#!/usr/bin/env python3
"""Build docs/data/audio_inventory.csv: one row per TOC entry of bgm/voice/se/movie AFS archives.

Usage:
  python3 -I tools/audio_inventory.py --bgm bgm.afs --voice voice.afs --se se.afs --movie movie.afs -o docs/data/audio_inventory.csv

Columns: see COLUMNS below and docs/audio-inventory.md. Classification heuristics are documented in
docs/formats/afs.md (naming convention analysis).
"""
import argparse
import csv
import hashlib
import os
import re
import struct
import sys
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import afs  # noqa: E402
import adx2wav  # noqa: E402

COLUMNS = ["archive", "index", "offset_hex", "size", "type", "dummy", "name_stored", "group", "subgroup",
           "voice_slot", "voice_bank", "char_id", "lang", "category", "line_no", "stem_id",
           "sample_rate", "channels", "samples", "duration_s", "loop", "loop_start", "loop_end",
           "header_size", "lpb_frames", "md5"]

BGM_GROUPS = {
    "stg": "stage", "sys": "system/menu", "sty": "story-mode (Chronicle)", "lst": "list (mission/ending/staff, per-index)",
    "cha": "character-select", "cpt": "chapter/campaign", "evt": "event/cutscene", "mus": "music-player/extra",
    "jgl": "jingle/short stinger", "leg": "legend/jingle (leg)", "sc2": "SC2 legacy BGM",
}


def classify_bgm(i, name) -> dict[str, Any]:
    b = name.split("/")[-1]
    m = re.match(r"(?:bgm|jgl)_(stg|sys|sty|lst|cha|cpt|evt|mus|leg)(\w+?)(?:_(\w+))?\.adx$", b)
    d = {"group": "", "subgroup": "", "category": ""}
    if "dummy" in name:
        d["group"] = "dummy"
        return d
    if name.startswith("bgm/sc2/"):
        d.update(group="bgm", subgroup="sc2", category=b)
        return d
    if m:
        d["group"] = "jingle" if b.startswith("jgl_") else "bgm"
        d["subgroup"] = m.group(1)
        d["category"] = m.group(2) + ("_" + m.group(3) if m.group(3) else "")
    return d


def _first(pattern, s):
    """Group 1 of re.match(pattern, s), or '' without a match."""
    m = re.match(pattern, s)
    return m.group(1) if m else ""


def classify_voice(i, name, typ) -> dict[str, Any]:
    d: dict[str, Any] = dict(
        group="", subgroup="", voice_slot="", voice_bank="", char_id="", lang="", category="", line_no="", stem_id="")
    if i < 24800:
        d["voice_slot"] = i // 400
        d["voice_bank"] = (i % 400) // 100
    if name.startswith("dummy") or name == "":
        d["group"] = "dummy"
        return d
    m = re.match(r"\.\./\.\./lipsync/cv_(jp|us)([0-9a-f]{2})/(.*)", name)
    if m:
        d.update(group="character", subgroup="lipsync", lang={"jp": "ja", "us": "en"}[m.group(1)], char_id=m.group(2))
        sm = re.match(r"v[je]([0-9a-f]{2})_([a-z]+)_(\d+)", m.group(3))
        if sm:
            d.update(stem_id=sm.group(1), category=sm.group(2), line_no=sm.group(3))
        return d
    m = re.match(r"voice/(\w+)/adx/(.*)", name)
    if not m:
        return d
    dr, b = m.groups()
    if dr == "narrator":
        d.update(group="narrator", lang="")
        sm = re.match(r"v([je])([0-9a-f]{2})_title_(na|so)", b)
        if sm:
            d.update(subgroup="title-call", lang={"j": "ja", "e": "en"}[sm.group(1)], char_id=sm.group(2), category="title_" + sm.group(3))
        elif b.startswith("ve_nar_"):
            d.update(subgroup="announcer", lang="en", category="nar", line_no=_first(r"ve_nar_(\d+)", b))
        elif b.startswith("jgl_lst"):
            d.update(subgroup="jingle-voice", category="jgl_lst", line_no=_first(r"jgl_lst(\w+?)_m", b))
        return d
    dm = re.match(r"v([je])([0-9a-f]{2})$", dr)
    if not dm:                                       # not a character's voice folder
        return d
    d.update(group="character", subgroup="voice", lang={"j": "ja", "e": "en"}[dm.group(1)], char_id=dm.group(2))
    sm = re.match(r"v[je]([0-9a-f]{2})_([a-z]+)_(\d+)", b)
    if sm:
        d.update(stem_id=sm.group(1), category=sm.group(2), line_no=sm.group(3))
    else:
        sm = re.match(r"(at|wr|ya)(\d+)", b)
        if sm:
            d.update(category=sm.group(1), line_no=sm.group(2))
        else:
            sm = re.match(r"(\d+)\.adx", b)
            if sm:
                d.update(category="numbered", line_no=sm.group(1))
    return d


def rows(path, kind):
    z = afs.Afs(path)
    arch = os.path.basename(path)
    for e in z.entries:
        head = z.read_head(e, 0x800) if e.size else b""
        typ = "empty"
        r: dict[str, Any] = {c: "" for c in COLUMNS}
        md5 = ""
        if e.size:
            md5 = hashlib.md5(z.read(e)).hexdigest()
        if head[:4] == b"lpb\0":
            typ = "lpb"
            r["lpb_frames"] = struct.unpack("<I", head[0x14:0x18])[0]
        elif head[:2] == b"\x80\x00":
            typ = "adx"
            try:
                h = adx2wav.parse_header(head)
                r.update(sample_rate=h["sample_rate"], channels=h["channels"], samples=h["total_samples"],
                         duration_s="%.3f" % (h["total_samples"] / h["sample_rate"]), header_size=h["header_size"])
                if h["loop"]:
                    r.update(loop=1, loop_start=h["loop"]["start_sample"], loop_end=h["loop"]["end_sample"])
                else:
                    r.update(loop=0)
            except adx2wav.AdxError:
                typ = "adx?"
        elif e.size:
            typ = "unknown"
        if kind == "bgm":
            c = classify_bgm(e.index, e.name)
        elif kind == "voice":
            c = classify_voice(e.index, e.name, typ)
        elif kind == "se":
            c = {"group": "dummy" if "dummy" in e.name else "se",
                 "subgroup": e.name.split("/")[1] if e.name.count("/") > 1 else "", "category": ""}
        else:
            c = {"group": "dummy"}
        r.update(archive=arch, index=e.index, offset_hex="0x%x" % e.offset, size=e.size, type=typ,
                 dummy=int(z.is_dummy(e)), name_stored=e.name, md5=md5)
        r.update(c)
        yield r


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bgm"); p.add_argument("--voice"); p.add_argument("--se"); p.add_argument("--movie")
    p.add_argument("-o", "--output", required=True)
    a = p.parse_args()
    with open(a.output, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS, lineterminator="\n")
        w.writeheader()
        n = 0
        for kind in ("bgm", "voice", "se", "movie"):
            path = getattr(a, kind)
            if path:
                for r in rows(path, kind):
                    w.writerow(r)
                    n += 1
    print("wrote %d rows to %s" % (n, a.output))


if __name__ == "__main__":
    main()
