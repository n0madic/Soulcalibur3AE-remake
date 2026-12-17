#!/usr/bin/env python3
"""'mmp' sound bank reader / WAV exporter (PS2 SPU2 ADPCM = "VAG" blocks).

An mmp block (found in root.olk: a3 slot 20, a4 slot 10, a5 slots 2/5/6/7, a2 ...) is:

    +0x00  'mmp\\0'
    +0x04  u32 payload size
    +0x08  u32 build time packed as bytes: day, month, u16 year, sec, min, hour, 0   (e.g. 1d 08 d5 07 20 1a 10 00)
    +0x10  u32 0x100 (version?)      +0x14 u32 1
    +0x18  u32 0x40  (offset of 'PHDp' table)
    +0x1c  u32 end of entry table    +0x20 u32 data start (= 0x50 + 0x50*count)   +0x24 u32 data size
    +0x40  'PHDp' u16 0x0a01, u16 0, u16 count, u16 ...
    +0x50  entries[count]  each 0x50 bytes:
              +0x00 u16 index, +0x02 u8 0x0c, +0x03 u8 0x03
              +0x18 u32 pitch word  (SPU2 pitch: 0x1000 == 48000 Hz)           [hypothesis, numerically exact]
              +0x20 u16 0x4040 in a3 (two bytes 0x40,0x40: left/right volume?)   [hypothesis]
              +0x38 u32 size of the VAG data in bytes
              +0x3c u32 offset of the VAG data relative to `data start`
    data: concatenated VAG blocks (16 bytes: [pred<<4|shift][flags][14 data bytes]), first block all zero,
          flag bit0 only on the last block of a sample (1 = one-shot end; 3 = loop end, loop body blocks carry 2, loop start 6/4).

See docs/formats/character-package.md (section "Sound bank") and docs/formats/mmp.md (olk-a2).

Usage:
    python3 -I tools/mmp_vag.py list   <mmp-chunk.bin>
    python3 -I tools/mmp_vag.py export <mmp-chunk.bin> <outdir>      # one WAV per distinct sample
"""
import os
import struct
import sys
import wave
from typing import Any

VAG_F = [(0, 0), (60, 0), (115, -52), (98, -55), (122, -60)]


def decode_vag(d):
    """Decode PSX/SPU ADPCM bytes -> list of int16 samples (standard 5-filter decoder)."""
    out = []
    s1 = s2 = 0
    for o in range(0, len(d) - 15, 16):
        pb = d[o]
        shift = pb & 0xF
        pred = min(pb >> 4, 4)
        f0, f1 = VAG_F[pred]
        for i in range(28):
            byte = d[o + 2 + i // 2]
            nib = (byte >> 4) if i & 1 else (byte & 0xF)
            v = nib << 12
            if v & 0x8000:
                v -= 0x10000
            v >>= shift
            s = v + ((s1 * f0 + s2 * f1 + 32) >> 6)
            s = max(-32768, min(32767, s))
            out.append(s)
            s2, s1 = s1, s
    return out


def decode_time(b8):
    day, mon, year, sec, mn, hr = b8[0], b8[1], struct.unpack_from('<H', b8, 2)[0], b8[4], b8[5], b8[6]
    return f'{year:04d}-{mon:02d}-{day:02d} {hr:02d}:{mn:02d}:{sec:02d}'


def parse_mmp(c) -> dict[str, Any]:
    """Return dict(header=..., entries=[dict(idx, pitch, size, off, rate_hz)]) or raise ValueError."""
    if c[:4] != b'mmp\0':
        raise ValueError('no mmp magic')
    size, = struct.unpack_from('<I', c, 4)
    stamp = decode_time(c[8:16])
    ver, one, phd_off, tab_end, data_off, data_size = struct.unpack_from('<6I', c, 0x10)
    if c[phd_off:phd_off + 4] != b'PHDp':
        raise ValueError('no PHDp at %#x' % phd_off)
    count = struct.unpack_from('<H', c, phd_off + 8)[0]
    ents = []
    for i in range(count):
        e = c[phd_off + 0x10 + 0x50 * i: phd_off + 0x10 + 0x50 * (i + 1)]
        idx = struct.unpack_from('<H', e, 0)[0]
        w = struct.unpack_from('<20I', e, 0)
        pitch = w[6]
        ents.append(dict(idx=idx, pitch=pitch, size=w[14], off=w[15],
                         rate_hz=round(pitch * 48000 / 4096) if pitch else 0))
    return dict(size=size, stamp=stamp, version=ver, phd_off=phd_off, table_end=tab_end,
                data_off=data_off, data_size=data_size, count=count, entries=ents)


def safe_rate(e):
    """Sample rate of an entry in Hz; implausible pitch words (seen once: dummy entries) fall back to 22050."""
    r = e['rate_hz']
    return r if 1000 <= r <= 96000 else 22050


def write_wav(path, pcm, rate):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(struct.pack('<%dh' % len(pcm), *pcm))


def check(c):
    """Strict consistency check used by the a3 coverage run. Returns list of problems (empty == OK)."""
    p = []
    m = parse_mmp(c)
    end = 0
    for e in m['entries']:
        a = m['data_off'] + e['off']
        if e['size'] % 16:
            p.append(f"entry {e['idx']}: size not multiple of 16")
        if a + e['size'] > len(c):
            p.append(f"entry {e['idx']}: runs past chunk")
        else:
            blk = c[a:a + e['size']]
            flags = [blk[o + 1] for o in range(0, len(blk), 16)]
            # SPU2 block flags: bit0 = end/jump, bit1 = loop body, bit2 = loop start (loop samples end with flag 3)
            if not flags or not (flags[-1] & 1) or any(f & 1 for f in flags[:-1]):
                p.append(f"entry {e['idx']}: end-flag layout unexpected")
        end = max(end, e['off'] + e['size'])
    if end > m['data_size']:
        p.append('entries exceed data_size')
    return p


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    with open(argv[2], 'rb') as f:
        c = f.read()
    m = parse_mmp(c)
    if argv[1] == 'list':
        print({k: v for k, v in m.items() if k != 'entries'})
        for e in m['entries']:
            print(e)
    elif argv[1] == 'export':
        od = argv[3]
        os.makedirs(od, exist_ok=True)
        seen = {}
        for e in m['entries']:
            key = (e['off'], e['size'])
            if key in seen:
                continue
            seen[key] = e['idx']
            a = m['data_off'] + e['off']
            pcm = decode_vag(c[a:a + e['size']])
            write_wav(os.path.join(od, f"{e['idx']:02d}.wav"), pcm, safe_rate(e))
        print(f'{len(seen)} distinct samples -> {od}')
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main(sys.argv)
