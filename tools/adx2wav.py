#!/usr/bin/env python3
"""CRI ADX -> WAV converter (pure Python + numpy, bit-exact with ffmpeg's adpcm_adx).

Usage (always run with -I):
  python3 -I tools/adx2wav.py info   FILE.adx [FILE2.adx ...]
  python3 -I tools/adx2wav.py decode FILE.adx [-o OUT.wav] [--loops N] [--no-smpl]
  python3 -I tools/adx2wav.py afs    ARCHIVE.afs INDEX [-o OUT.wav] [--loops N]

  --loops N   render the intro followed by N passes of the loop region (looping streams only);
              default 0 = decode the whole file once (intro+loop+tail as stored).
  By default a RIFF 'smpl' chunk with the loop points is written for looping streams, so
  engines/samplers that understand it can loop natively.

The same module is importable: parse_header(bytes) -> dict, decode(bytes) -> (int16 ndarray [n, ch], header).
Format notes: docs/formats/adx.md.
"""
import argparse
import math
import os
import pathlib
import struct
import sys
from typing import Any

import numpy as np

COEFF_BITS = 12


class AdxError(Exception):
    pass


def parse_header(d) -> dict[str, Any]:
    """Parse an ADX header (big-endian). Returns a dict; raises AdxError if not a supported ADX."""
    if len(d) < 0x14 or d[0] != 0x80 or d[1] != 0x00:
        raise AdxError("not an ADX (bad magic)")
    cooff, enc, bsize, bdepth, ch, sr, total, hp, ver, flags = struct.unpack(">HBBBBIIHBB", d[2:0x14])
    h: dict[str, Any] = dict(copyright_offset=cooff, header_size=cooff + 4, encoding=enc, block_size=bsize,
                             bit_depth=bdepth, channels=ch, sample_rate=sr, total_samples=total, cutoff=hp,
                             version=ver, flags=flags, loop=None)
    if d[cooff - 2:cooff + 4] != b"(c)CRI":
        raise AdxError("missing (c)CRI signature at 0x%x" % (cooff - 2))
    # loop info lives at 0x18 (v3) / 0x24 (v4); only present when the header is large enough
    lf = ss = so = es = eo = 0
    if ver == 4 and cooff >= 0x38:
        lf, ss, so, es, eo = struct.unpack(">5I", d[0x24:0x38])
        h["loop_align"], h["loop_count"] = struct.unpack(">HH", d[0x20:0x24])
    elif ver == 3 and cooff >= 0x2c:
        lf, ss, so, es, eo = struct.unpack(">5I", d[0x18:0x2c])
    if lf:
        h["loop"] = dict(start_sample=ss, start_offset=so, end_sample=es, end_offset=eo)
    return h


def coefficients(cutoff, sample_rate):
    """Fixed 2-tap predictor coefficients derived from the high-pass cutoff (encoding type 3)."""
    a = math.sqrt(2.0) - math.cos(2.0 * math.pi * cutoff / sample_rate)
    b = math.sqrt(2.0) - 1.0
    c = (a - math.sqrt((a + b) * (a - b))) / b
    # NB: round to nearest (lrint), NOT floor/trunc. Verified bit-exact against ffmpeg 9.0.
    return int(round(c * 8192.0)), int(round(-(c * c) * 4096.0))


def decode(d):
    """Decode a whole ADX byte string -> (samples int16 [n, ch], header dict)."""
    h = parse_header(d)
    if h["encoding"] not in (3,):
        raise AdxError("unsupported encoding type %d (only 3 = standard ADPCM in this game)" % h["encoding"])
    if h["bit_depth"] != 4 or h["block_size"] != 18:
        raise AdxError("unsupported bit depth / block size")
    if h["flags"] & 0x08:
        raise AdxError("encrypted ADX (flags=0x%02x) not supported" % h["flags"])
    ch = h["channels"]
    total = h["total_samples"]
    c0, c1 = coefficients(h["cutoff"], h["sample_rate"])
    nblocks = (total + 31) // 32
    body = np.frombuffer(d, dtype=np.uint8, count=min(len(d) - h["header_size"], nblocks * ch * 18),
                         offset=h["header_size"])
    if body.size < nblocks * ch * 18:
        nblocks = body.size // (ch * 18)  # truncated file: decode what exists
        body = body[:nblocks * ch * 18]
    frames = body.reshape(nblocks, ch, 18)
    scales = (frames[:, :, 0].astype(np.int32) << 8) | frames[:, :, 1]          # u16 BE per block/channel
    byts = frames[:, :, 2:]                                                     # 16 data bytes
    nib = np.empty((nblocks, ch, 32), dtype=np.int32)
    nib[:, :, 0::2] = byts >> 4
    nib[:, :, 1::2] = byts & 15
    nib = np.where(nib >= 8, nib - 16, nib)                                     # sign-extend 4 bit
    resid = nib * (scales[:, :, None] << COEFF_BITS)                            # d * scale << 12
    out = np.zeros((nblocks * 32, ch), dtype=np.int16)
    for c in range(ch):
        r = resid[:, c, :].reshape(-1).tolist()
        s1 = s2 = 0
        res = [0] * len(r)
        for i, v in enumerate(r):
            s0 = (v + c0 * s1 + c1 * s2) >> COEFF_BITS
            s0 = 32767 if s0 > 32767 else (-32768 if s0 < -32768 else s0)
            s2 = s1
            s1 = s0
            res[i] = s0
        out[:, c] = res
    return out[:total], h


def _wav_bytes(pcm, rate, loop=None):
    ch = pcm.shape[1]
    data = pcm.astype("<i2").tobytes()
    fmt = struct.pack("<HHIIHH", 1, ch, rate, rate * ch * 2, ch * 2, 16)
    chunks = [b"fmt ", struct.pack("<I", len(fmt)), fmt]
    if loop:
        smpl = struct.pack("<9I", 0, 0, int(1e9 / rate), 60, 0, 0, 0, 1, 0) + \
            struct.pack("<6I", 0, 0, loop[0], loop[1], 0, 0)
        chunks += [b"smpl", struct.pack("<I", len(smpl)), smpl]
    chunks += [b"data", struct.pack("<I", len(data)), data]
    body = b"WAVE" + b"".join(chunks)
    return b"RIFF" + struct.pack("<I", len(body)) + body


def to_wav(d, loops=0, smpl=True):
    pcm, h = decode(d)
    lp = h["loop"]
    loop_pts = None
    if lp and loops > 0:
        s, e = lp["start_sample"], min(lp["end_sample"], len(pcm))
        pcm = np.concatenate([pcm[:e]] + [pcm[s:e]] * (loops - 1)) if loops > 1 else pcm[:e]
    elif lp and smpl:
        loop_pts = (lp["start_sample"], max(lp["end_sample"] - 1, 0))
    return _wav_bytes(pcm, h["sample_rate"], loop_pts), h


def _info(path, d):
    try:
        h = parse_header(d)
    except AdxError as e:
        print("%s: %s" % (path, e))
        return
    dur = h["total_samples"] / h["sample_rate"]
    c0, c1 = coefficients(h["cutoff"], h["sample_rate"])
    print("%s: v%d enc=%d %dch %d Hz, %d samples (%.2fs), cutoff=%d coef=(%d,%d) hdr=0x%x flags=0x%02x loop=%s" % (
        path, h["version"], h["encoding"], h["channels"], h["sample_rate"], h["total_samples"], dur,
        h["cutoff"], c0, c1, h["header_size"], h["flags"], h["loop"]))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    x = s.add_parser("info"); x.add_argument("files", nargs="+")
    x = s.add_parser("decode"); x.add_argument("file"); x.add_argument("-o", "--output")
    x.add_argument("--loops", type=int, default=0); x.add_argument("--no-smpl", action="store_true")
    x = s.add_parser("afs"); x.add_argument("archive"); x.add_argument("index", type=int)
    x.add_argument("-o", "--output"); x.add_argument("--loops", type=int, default=0)
    x.add_argument("--no-smpl", action="store_true")
    a = p.parse_args()
    if a.cmd == "info":
        for f in a.files:
            with open(f, "rb") as fh:
                _info(f, fh.read(0x800))
        return
    if a.cmd == "decode":
        d = pathlib.Path(a.file).read_bytes()
        out = a.output or os.path.splitext(a.file)[0] + ".wav"
    else:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import afs
        z = afs.Afs(a.archive)
        e = z.entries[a.index]
        d = z.read(e)
        out = a.output or "%05d.wav" % a.index
    wav, h = to_wav(d, a.loops, not a.no_smpl)
    with open(out, "wb") as f:
        f.write(wav)
    print("wrote", out, "(%d Hz, %d ch, loop=%s)" % (h["sample_rate"], h["channels"], h["loop"]))


if __name__ == "__main__":
    main()
