#!/usr/bin/env python3
"""Sound-effect banks for the remake: an `mmp` container (docs/formats/mmp.md) -> one raw PCM file + a JSON index.

The game's SE request (FUN_0027b4b0, docs/05-rendering-audio-ui.md 5.3) names a bank and an entry: bank 0 = the global
container a2/0001 (4 sub-banks), banks 1 / 2 = the weapon bank of side 1 / 2 (chunk 5 of the WEAP model, nested in CHAR
chunk 9 for a fighter's own weapon), bank 3 = the stage bank (a4 chunk 10), and the fighter's own bank (CHAR chunk 2, the
engine's bank 0 sub-bank 6 + side, requested by code only: FUN_0027d1b0); the entry is the PHDp position (== its index
field in every bank of the archive).  The SE table a2/0005 chunk 14 (`bank,sub,index,SE_NAME`, line = SE id) maps the
script ids onto them.

Output `<name>.pcm`: the decoded SPU2 ADPCM samples (int16 little endian, mono) back to back; `<name>.json`:
{source, pcm_sha256, reverb, banks: [[{off, n, rate, loop, bus, group, ...}]]} with `off` / `n` in samples, `rate` = pitch word x
48000 / 4096 (Hz, 22050 for implausible words, mmp_vag.safe_rate), `loop` = the sample index of the block flagged loop start
(flag 4) when the last block has the loop end flag 3, else -1, `bus` / `group` the bus and the voice group, and the key-on's
fields of FIELDS (docs/formats/mmp.md 2.1), each left out at its default; `reverb` the s16 +0x48 of the file's first entry, the
stage's reverb level in percent (FUN_002799a8 [B03]).  Identical samples of a bank (the same data offset and size) are stored
once; every entry keeps its own fields.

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
VOL_TABLE = (5, 13)                       # chunk 13: 256 bytes, the effect volumes' curve from the top level down (FUN_00358270)
GLOBAL_BANK = 1                           # a2 slot 1: the global mmp (4 sub-banks)
# The key-on's fields of a 0x50-byte entry [C code: B03 FUN_00359420, FUN_00355390, FUN_003589a8, FUN_00358ad0, FUN_00358560,
# FUN_0035b7d8]: name -> (struct format, offset, default)
FIELDS = {
    'kind': ('B', 0x02, 12),              # bit 3: the pan as it is; without it the surround's bends (FUN_00358870)
    'prio': ('B', 0x04, 80),              # the voice's priority (the allocation steals the lowest of its group)
    'prob': ('B', 0x05, 100),             # percent of the key-ons that sound
    'flags': ('B', 0x06, 0),              # 1 the random cents, 2 the random level take either sign
    'link': ('h', 0x08, -1),              # the partner entry keyed on after this one (0xff: none)
    'mode': ('h', 0x0c, 0),               # ... 0 always, 2 only when this one sounded, 3 only when it did not
    'fx': ('B', 0x12, 127),               # the send into the reverb of the bus +0x11 (1)
    'delay': ('I', 0x14, 0),              # ms before the key-on (a partner waits its own less this entry's)
    'cents': ('h', 0x1a, 0),
    'rcents': ('H', 0x1c, 0),             # random cents: rand % n
    'level': ('B', 0x1e, 127),            # the volume / 127
    'rlevel': ('B', 0x1f, 0),
    'pan': ('b', 0x20, 64),               # 64 the centre, 0 / 127 the sides, below 0 behind (one channel inverted)
    'rpan': ('B', 0x22, 0),
    'vmin': ('f', 0x28, 0.0),             # the window of request volumes that sound
    'vmax': ('f', 0x2c, 1.0),
}
NO_LINK = 0xff
REVERB = 0x48                             # s16 of a stage bank's first entry: percent
ADSR = 0x30                               # u16 attack / decay / sustain level, u16 sustain / release of the SPU2 voice
ENV_MAX = 0x7fff
RELEASE = 170                             # ms: the release rate 0xc of most entries, `release` left out at it
SPU_RATE = 48000


def bank_name(mmp):
    """Content name of a bank file: `se_` + 10 hex digits of its SHA-1 (identical banks of many files share one)."""
    return 'se_' + hashlib.sha1(mmp).hexdigest()[:10]


def envelope(adsr, n, rate):
    """The SPU2 envelope of the first `n` samples of a voice played at `rate` Hz, or None when it stays at its top.  Every entry of
    the disc attacks at once and holds its sustain level (rate 0x7f); the sustain nibble 15 is the top (17,637 of 18,065 entries),
    428 stage entries fall to nibble 3 (level 0x2000) at the decay shift 15: every 16 output samples level += (-8 level) >> 15."""
    top = ((adsr & 15) + 1) << 11
    if top > ENV_MAX:
        return None
    every = 1 << max(0, (adsr >> 4 & 15) - 11)
    down = -8 << max(0, 11 - (adsr >> 4 & 15))
    steps = int(n * SPU_RATE / rate) // every + 1
    lev, levels = ENV_MAX, []
    for _ in range(steps):
        levels.append(lev)
        if lev > top:
            lev = max(top, lev + (down * lev >> 15))
    at = (np.arange(n) * (SPU_RATE / rate)).astype(np.int64) // every
    return np.asarray(levels, np.float64)[at] / ENV_MAX


def release_ms(adsr2):
    """How long a stopped (keyed off) voice fades, ms: the SPU2's linear release of the rate in the low 5 bits."""
    rate = adsr2 & 0x1f
    return int(ENV_MAX / (8 << max(0, 11 - rate)) * (1 << max(0, rate - 11)) * 1000 / SPU_RATE)


def fields(raw) -> dict[str, Any]:
    """The key-on's fields (FIELDS) of an entry's 0x50 bytes that are not at their default, `release` (`release_ms`) with them."""
    out = {}
    for name, (fmt, at, default) in FIELDS.items():
        v = struct.unpack_from('<' + fmt, raw, at)[0]
        if name == 'link' and v == NO_LINK:
            v = -1
        if v != default:
            out[name] = v
    release = release_ms(struct.unpack_from('<H', raw, ADSR + 2)[0])
    if release != RELEASE:
        out['release'] = release
    return out


def decode(mmp):
    """mmp bytes -> (pcm int16 array, banks: [[{off, n, rate, loop, bus, group} + `fields`]]).  `bus` is the entry's byte +0x10, the
    bus its voice plays on whatever the request (the stage's loop voices 11, the fighters' voices 13, their sounds 6 / 7 / 8 / 12 /
    31, the stage's sounds 9 / 10, the system sounds 15 / 5; docs/05 5.1 "The sliders"), `group` its byte +3, the voice group a
    request with the group 0xffff takes, whose polyphony the nuSound text limits.  An entry whose envelope falls (`envelope`) has
    a sample of its own with the fall in it."""
    m: dict[str, Any] = a2_parse.parse_mmp(mmp)
    parts, banks, pos = [], [], 0
    for bank in m['banks']:
        seen, out = {}, []
        for e in bank['entries']:
            raw = struct.pack('<20I', *e['w'])
            rate = int(mmp_vag.safe_rate(dict(rate_hz=round(e['w'][6] % 0x10000 * SPU_RATE / 4096))))
            own = fields(raw)
            adsr = struct.unpack_from('<H', raw, ADSR)[0]
            heard = rate * 2.0 ** (own.get('cents', 0) / 1200)
            a = bank['data_off'] + e['off']
            data = mmp[a:a + e['size']] if e['inside'] else b''
            falls = envelope(adsr, 1, heard) is not None
            key = (e['off'], e['size']) + ((adsr, heard) if falls else ())
            if key not in seen:
                pcm = np.asarray(mmp_vag.decode_vag(data), np.int16) if data else np.zeros(0, np.int16)
                flags = [data[o + 1] for o in range(0, len(data) - BLOCK + 1, BLOCK)]
                loop = -1
                if flags and flags[-1] & 3 == 3:
                    starts = [i for i, f in enumerate(flags) if f & 4]
                    loop = starts[0] * SAMPLES if starts else 0
                if falls and len(pcm):
                    pcm = np.trunc(pcm * envelope(adsr, len(pcm), heard)).astype(np.int16)
                seen[key] = dict(off=pos, n=int(len(pcm)), loop=int(loop))
                parts.append(pcm)
                pos += len(pcm)
            out.append(dict(seen[key], rate=rate, bus=raw[0x10], group=raw[3], **own))
        banks.append(out)
    pcm = np.concatenate(parts) if parts else np.zeros(0, np.int16)
    return pcm, banks


def reverb(mmp):
    """The s16 +0x48 of the first entry of the file's first bank (a stage's reverb level in percent, 0 .. 80), 0 without one."""
    banks = a2_parse.parse_mmp(mmp)['banks']
    if not banks or not banks[0]['entries']:
        return 0
    return struct.unpack_from('<h', struct.pack('<20I', *banks[0]['entries'][0]['w']), REVERB)[0]


def write(mmp, base, source='') -> dict[str, Any]:
    pcm, banks = decode(mmp)
    os.makedirs(os.path.dirname(os.path.abspath(base)), exist_ok=True)
    raw = pcm.astype('<i2').tobytes()
    with open(base + '.pcm', 'wb') as f:
        f.write(raw)
    with open(base + '.json', 'w') as f:            # the PCM's hash rides in the index (the manifest hashes the index)
        json.dump(dict(source=source, pcm_sha256=hashlib.sha256(raw).hexdigest(), reverb=reverb(mmp), banks=banks), f,
                  separators=(',', ':'))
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


def vol_table(a2_dir) -> list[int]:
    """The volume table by level, 0 .. 255 (FUN_003583b0 reads the file's bytes from their end)."""
    with open(os.path.join(a2_dir, '%04d.bin' % VOL_TABLE[0]), 'rb') as f:
        return list(split(f.read())[VOL_TABLE[1]][:256])[::-1]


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


GEAR = (6, 7)                             # CHAR chunks 6 / 7: engine sub-banks 2 / 3 of bank side + 1 (FUN_0027a0b8 [B03])


def gear_banks(char_chunks):
    """The mmps of CHAR chunks 6 and 7, None where a file has none (171 / 42 of the 379 chunks): what a fighter's clothes and
    armour sound like at its steps, falls and heavy hits (FUN_0027a178 [B03], docs/05 5.3 "The fighter's gear")."""
    return [char_chunks[k] if len(char_chunks) > k and char_chunks[k][:4] == b'mmp\0' else None for k in GEAR]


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
