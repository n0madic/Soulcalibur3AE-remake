#!/usr/bin/env python3
"""Sound-effect banks for the remake: an `mmp` container (docs/formats/mmp.md) -> one raw PCM file + a JSON index.

The game's SE request (FUN_0027b4b0, docs/05-rendering-audio-ui.md 5.3) names a bank and an entry: bank 0 = the global
container a2/0001 (4 sub-banks), banks 1 / 2 = the weapon bank of side 1 / 2 (chunk 5 of the WEAP model, nested in CHAR
chunk 9 for a fighter's own weapon), bank 3 = the stage bank (a4 chunk 10), and the fighter's own bank (CHAR chunk 2, the
engine's bank 0 sub-bank 6 + side, requested by code only: FUN_0027d1b0); the entry is the PHDp position (== its index
field in every bank of the archive).  The SE table a2/0005 chunk 14 (`bank,sub,index,SE_NAME`, line = SE id) maps the
script ids onto them.

Output `<name>.pcm`: the decoded SPU2 ADPCM samples (int16 little endian, mono) back to back; `<name>.json`:
{source, pcm_sha256, banks: [[{off, n, rate, loop, vol}]]} with `off` / `n` in samples, `vol` the entry's byte +0x04 [H], `rate` = pitch word x 48000 / 4096 (Hz, 22050 for
implausible words, mmp_vag.safe_rate), `loop` = the sample index of the block flagged loop start (flag 4) when the last block
has the loop end flag 3, else -1.  Identical samples of a bank (the same data offset and size) are stored once.

    python3 -I tools/se_export.py <mmp-chunk.bin> <out-base>          # writes <out-base>.pcm / .json
    python3 -I tools/se_export.py table <a2 dir> <out.csv>            # the SE table (a2/0005 chunk 14) as CSV
"""
import base64
import hashlib
import json
import os
import struct
import sys
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a2_parse  # noqa: E402
import mmp_vag  # noqa: E402
from chunks import split  # noqa: E402

BLOCK = 16
SAMPLES = 28                              # samples per ADPCM block
SE_TABLE = (5, 14)                        # a2 slot 5 chunk 14: the ASCII SE table (FUN_00353830 / FUN_0027e330)
GLOBAL_BANK = 1                           # a2 slot 1: the global mmp (4 sub-banks)


def bank_name(mmp):
    """Content name of a bank file: `se_` + 10 hex digits of its SHA-1 (identical banks of many files share one)."""
    return 'se_' + hashlib.sha1(mmp).hexdigest()[:10]


def decode(mmp):
    """mmp bytes -> (pcm int16 array, banks: [[{off, n, rate, loop, vol, bus, group}]]).  `bus` is the entry's byte +0x10, the
    bus its voice plays on (a key-on request's bus byte 0xff takes it, FUN_00355950 [B03 0x355390]: the stage's loop voices 11, the
    fighters' voices 13, their sounds 6 / 7 / 8 / 12 / 31, the stage's sounds 9 / 10, the system sounds 15 / 5; docs/05 5.1 "The
    sliders"), `group` its byte +3, the voice group whose polyphony the nuSound text limits."""
    m: dict[str, Any] = a2_parse.parse_mmp(mmp)
    parts, banks, pos = [], [], 0
    for bank in m['banks']:
        seen, out = {}, []
        for e in bank['entries']:
            a = bank['data_off'] + e['off']
            data = mmp[a:a + e['size']] if e['inside'] else b''
            key = (e['off'], e['size'])
            if key not in seen:
                pcm = np.asarray(mmp_vag.decode_vag(data), np.int16) if data else np.zeros(0, np.int16)
                flags = [data[o + 1] for o in range(0, len(data) - BLOCK + 1, BLOCK)]
                loop = -1
                if flags and flags[-1] & 3 == 3:
                    starts = [i for i, f in enumerate(flags) if f & 4]
                    loop = starts[0] * SAMPLES if starts else 0
                rate = mmp_vag.safe_rate(dict(rate_hz=round(e['w'][6] * 48000 / 4096) if e['w'][6] else 0))
                seen[key] = dict(off=pos, n=int(len(pcm)), rate=int(rate), loop=int(loop), vol=int(e['w'][1] & 0xff))
                parts.append(pcm)
                pos += len(pcm)
            out.append(dict(seen[key], bus=int(e['w'][4] & 0xff), group=int(e['b3'])))
        banks.append(out)
    pcm = np.concatenate(parts) if parts else np.zeros(0, np.int16)
    return pcm, banks


def write(mmp, base, source='') -> dict[str, Any]:
    pcm, banks = decode(mmp)
    os.makedirs(os.path.dirname(os.path.abspath(base)), exist_ok=True)
    raw = pcm.astype('<i2').tobytes()
    with open(base + '.pcm', 'wb') as f:
        f.write(raw)
    with open(base + '.json', 'w') as f:            # the PCM's hash rides in the index (the manifest hashes the index)
        json.dump(dict(source=source, pcm_sha256=hashlib.sha256(raw).hexdigest(), banks=banks), f, separators=(',', ':'))
    return dict(samples=int(len(pcm)), entries=sum(len(b) for b in banks))


def se_table(a2_dir):
    """The SE table: [(bank, sub, index, name)] in SE id order."""
    with open(os.path.join(a2_dir, '%04d.bin' % SE_TABLE[0]), 'rb') as f:
        text = split(f.read())[SE_TABLE[1]].split(b'\0')[0].decode('ascii')
    rows = []
    for line in text.splitlines():
        b, s, i, name = line.split(',')
        rows.append((int(b), int(s), int(i), name))
    return rows


def weapon_bank(char_chunks):
    """The mmp of the weapon nested in CHAR chunk 9 (its chunk 5), or None."""
    if len(char_chunks) > 9 and char_chunks[9]:
        try:
            w = split(char_chunks[9])
        except ValueError:
            return None
        if len(w) > 5 and w[5][:4] == b'mmp\0':
            return w[5]
    return None


CHAR_SFX = 2                              # CHAR chunk 2: the fighter's own bank, engine sub-bank 6 + side of bank 0 (3 entries; docs/05 5.3)


def char_bank(char_chunks):
    """The mmp of CHAR chunk 2 (a fighter's own sounds: the engine's bank 0, sub-bank 6 + side; the code plays its entry 1 under
    the K.O. replay and at the battle start, entry 0 from the task FUN_001f67f8, docs/05 5.3), or None."""
    if len(char_chunks) > CHAR_SFX and char_chunks[CHAR_SFX][:4] == b'mmp\0':
        return char_chunks[CHAR_SFX]
    return None


VOICE_PACKAGE = 8                         # CHAR chunk 8: [lpb, vtb, voice index (64 s16), lip table, id list, voice mmp]
VOICE_BANK, VOICE_INDEX, VOICE_VTB, VOICE_LPB = 5, 2, 1, 0
LPB_VERSION, LPB_GROUPS, LPB_LINES, LPB_LINE, LPB_FRAME = 0x102, 8, 0x40, 0x54, 14
VTB_GROUPS = 0x20                         # vtb: groups (s16 first, s16 cursor, s16 count, pad) from +0x20, count at +0x1c
VTB_SEQ = 0x84                            # sequences from u32 +0x18: 0x84 bytes, from +4 up to 16 steps (s16 delay, u16 id,
VTB_STEPS = 16                            # u16 variant, pad) ended by delay -1 (FUN_00278588)


def voice_package(char_chunks) -> dict[str, Any] | None:
    """The voice package of a CHAR file: dict(bank (the voice mmp), index ([64] s16: voice id -> sub-bank << 12 | first entry,
    -1 = entry 13's line), groups ([[first, count]]), seqs ([[[delay, id, variant]]])), or None."""
    if len(char_chunks) <= VOICE_PACKAGE or not char_chunks[VOICE_PACKAGE]:
        return None
    try:
        v = split(char_chunks[VOICE_PACKAGE])
    except ValueError:
        return None
    if len(v) <= VOICE_BANK or v[VOICE_BANK][:4] != b'mmp\0' or v[VOICE_VTB][:4] != b'vtb\0':
        return None
    idx = list(struct.unpack_from('<%dh' % (len(v[VOICE_INDEX]) // 2), v[VOICE_INDEX], 0))
    vtb = v[VOICE_VTB]
    seq_at, n = struct.unpack_from('<II', vtb, 0x18)
    groups = [list(struct.unpack_from('<hhh', vtb, VTB_GROUPS + 8 * k))[0::2] for k in range(n)]
    seqs = []
    count = (len(vtb) - seq_at) // VTB_SEQ
    for k in range(count):
        o, steps = seq_at + VTB_SEQ * k + 4, []
        for s in range(VTB_STEPS):
            d, a, b = struct.unpack_from('<hHH', vtb, o + 8 * s)
            if d == -1:
                break
            steps.append([d, a, b])
        seqs.append(steps)
    return dict(bank=v[VOICE_BANK], index=idx, groups=groups, seqs=seqs, lips=lip_lines(v[VOICE_LPB]))


def lip_lines(lpb) -> dict[str, Any] | None:
    """The multi-line lip-sync file of a voice package (FUN_00283e60): +0x14 frames, +0x18 frame data, +0x1c groups (the voice
    bank's sub-banks), +0x20 + 4 g lines per group, lines from +0x40 (0x54 bytes: s16 first frame, s16 frames, text); frames of
    14 bytes (s8 mouth shape, flag, u16 level, ...).  dict(lines: [[[first, frames]]] per group, shapes / levels: base64 of the
    s8 shapes and the u16 levels), or None."""
    if lpb[:4] != b'lpb\0' or struct.unpack_from('<I', lpb, 0x10)[0] != LPB_VERSION:
        return None
    nf, data, ng = struct.unpack_from('<III', lpb, 0x14)
    counts = struct.unpack_from('<%dI' % LPB_GROUPS, lpb, 0x20)
    lines, k = [], 0
    for g in range(ng):
        lines.append([list(struct.unpack_from('<hh', lpb, LPB_LINES + LPB_LINE * (k + i))) for i in range(counts[g])])
        k += counts[g]
    fr = np.frombuffer(lpb[data:data + LPB_FRAME * nf], np.uint8).reshape(nf, LPB_FRAME)
    shapes = fr[:, 0].astype(np.int8).tobytes()
    levels = fr[:, 2:4].copy().view('<u2').reshape(-1).tobytes()
    b64 = lambda b: base64.b64encode(b).decode('ascii')  # noqa: E731
    return dict(lines=lines, shapes=b64(shapes), levels=b64(levels))


def main(argv):
    if len(argv) == 4 and argv[1] == 'table':
        rows = se_table(argv[2])
        with open(argv[3], 'w') as f:
            f.write('se_id,bank,sub,index,name\n')
            for k, r in enumerate(rows):
                f.write('%d,%d,%d,%d,%s\n' % ((k,) + r))
        print('%d SE ids -> %s' % (len(rows), argv[3]))
        return 0
    if len(argv) != 3:
        print(__doc__)
        return 2
    with open(argv[1], 'rb') as f:
        info = write(f.read(), argv[2], os.path.basename(argv[1]))
    print('%s: %s' % (argv[2], info))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
