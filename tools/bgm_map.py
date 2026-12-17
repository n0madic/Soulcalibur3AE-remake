#!/usr/bin/env python3
"""bgm_map.py - stage id -> BGM (bgm.afs index) mapping of build A10, and its CSV export.

Rule (all [C], docs/05-rendering-audio-ui.md section 5.2): the battle BGM request is `0x27cec8(stage_id | variant << 8)`:
    n = stage_id & 0xff
    n > 0x1e  -> n = random in 1..29            (`rand % 0x1d + 1`)
    n == 0    -> n = 5 for the table lookup, but the AFS index is forced to 0x1b (= 3 * 9)
    afs_index = 3 * n                            (slots 3n+1, 3n+2 are empty dummies; stage variants do not change the BGM)
The title shown in the "now playing" popup is the system-text id stored at 0x4c2cc0 + 4 * stage_id (27 entries).

Usage (always python3 -I):
    python3 -I tools/bgm_map.py <sc3game_dec.bin> <docs/data dir> [out.csv]
Reads docs/data/audio_inventory.csv (tools/audio_inventory.py writes it; not in the repository) and writes docs/data/stage_bgm.csv: ids, the entry's length and loop flag and the title's text id, no file names or titles
(game data and text, docs/08 section 2; the title is that text of ee_text_en.tsv, which ee_tables.py writes outside git).
"""
import csv
import os
import struct
import sys

BASE = 0x00100000
ADDR_TITLE_TABLE = 0x4C2CC0      # u32[27], text id (class 6) of the BGM title shown for stage id i
N_TITLES = 27
STORY_TRACK_TABLE = 0x4C1008     # u16[15]: bgm.afs index of Legend-mode ("story") tracks selected by byte +0x1016 of the mode block


def stage_bgm_index(stage_id, rand29=None):
    """bgm.afs index played for a battle on `stage_id` (variant ignored). rand29 = value of `rand % 29` (only used for ids > 0x1e)."""
    n = stage_id & 0xFF
    if stage_id == 0:
        return 0x1B
    if n > 0x1E:
        if rand29 is None:
            raise ValueError('stage id > 0x1e picks a random track; pass rand29')
        n = rand29 + 1
    return 3 * n


def title_ids(img):
    """stage id -> the title's text id (class 6 index: 0x159 is row 0x158 of ee_text_en.tsv, index = id - 1)."""
    return {i: struct.unpack_from('<I', img, ADDR_TITLE_TABLE + 4 * i - BASE)[0] & 0xFFFF for i in range(N_TITLES)}


def main():
    dec, data_dir = sys.argv[1], sys.argv[2]
    out = sys.argv[3] if len(sys.argv) > 3 else os.path.join(data_dir, 'stage_bgm.csv')
    with open(dec, 'rb') as f:
        img = f.read()
    afs = {}
    with open(os.path.join(data_dir, 'audio_inventory.csv'), newline='') as f:
        for r in csv.DictReader(f):
            if r['archive'] == 'bgm.afs':
                afs[int(r['index'])] = r
    titles = title_ids(img)
    with open(out, 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['stage_id', 'bgm_afs_index', 'duration_s', 'loops', 'title_text_id'])
        for sid in range(0, 31):
            idx = stage_bgm_index(sid)
            a = afs.get(idx, {})
            w.writerow([sid, idx, a.get('duration_s', ''), a.get('loop', ''), titles.get(sid, '')])
    print('wrote', out)


if __name__ == '__main__':
    main()
