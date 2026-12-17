#!/usr/bin/env python3
"""Offline decryption of the DVD game executable `SC3AC10.BIN` (build B03) - the loader's own byte-stream obfuscation.

The format is implemented by `SC3LOAD` function `0x01001d10` (a plain, unencrypted ELF on the dongle); the three
constants of the DVD context live at `0x01021a70` (`d7eb 1fa2 0d00 "VersionA"`), those of the key files (`SC3GAME.KEY`,
`SC3AC11.BIN`) at `0x01021a60` (`7deb f1a2 0700 "VersionA"`).  Nothing here involves MagicGate or per-dongle secrets:
the cipher is a 16-bit state machine whose seed is carried by the file itself.

    file    := payload[n]  trailer[11]            n = len(file) - 11
    trailer := T0:u16le  tag[9]                   tag[i] = "VersionA"[i] ^ (u_i & 0xff), u_0 = T0,
                                                  u_{i+1} = (ror16(u_i,5)) * 5 + 1  (mod 2^16); the 9th byte is not checked
    seed    := k0 ^ ror16(T0, 3)
    payload[i] = file[i] ^ (s_i & 0xff),          s_0 = seed, s_{i+1} = (ror16(s_i,1)) * 5 + 1  (mod 2^16)
    check   := (k1 + sum(payload[i] * k2)) mod 2^16 == seed     (the loader refuses the file otherwise)

The decrypted payload of SC3AC10.BIN is `u32le load address (0x100000)` + an NLZ stream (tools/nlz.py).

Usage:
  python3 -I tools/sc3ac_crypt.py decrypt SC3AC10.BIN OUT.bin [--key]     # --key = context of SC3GAME.KEY / SC3AC11.BIN
  python3 -I tools/sc3ac_crypt.py image   SC3AC10.BIN OUT.img             # decrypt + NLZ -> flat EE image (base 0x100000)
"""
import struct
import sys

HERE = __file__.rsplit('/', 1)[0] if '/' in __file__ else '.'
sys.path.insert(0, HERE)

TAG = b"VersionA"
CTX_DVD = (0xEBD7, 0xA21F, 0x000D)      # SC3LOAD 0x01021a70, used for SC3AC10.BIN
CTX_KEY = (0xEB7D, 0xA2F1, 0x0007)      # SC3LOAD 0x01021a60, used for SC3GAME.KEY / SC3AC11.BIN
TRAILER = 11


def ror16(x, n):
    x &= 0xFFFF
    return ((x >> n) | (x << (16 - n))) & 0xFFFF


def step_stream(s):
    return (ror16(s, 1) * 5 + 1) & 0xFFFF


def step_tag(u):
    return (ror16(u, 5) * 5 + 1) & 0xFFFF


def decrypt(data, ctx=CTX_DVD, verify=True):
    """Return the payload (file without trailer, decrypted).  Raises ValueError if the checks fail."""
    k0, k1, k2 = ctx
    if len(data) <= TRAILER:
        raise ValueError("file too short")
    n = len(data) - TRAILER
    t0 = data[n] | (data[n + 1] << 8)
    seed = k0 ^ ror16(t0, 3)
    out = bytearray(n)
    s = seed
    total = k1
    for i in range(n):
        p = data[i] ^ (s & 0xFF)
        out[i] = p
        total = (total + p * k2) & 0xFFFF
        s = step_stream(s)
    if verify:
        if total != seed:
            raise ValueError("checksum mismatch: %#06x != seed %#06x" % (total, seed))
        u = t0
        for i, ch in enumerate(TAG):
            if (data[n + 2 + i] ^ (u & 0xFF)) != ch:
                raise ValueError("tag mismatch at trailer byte %d" % i)
            u = step_tag(u)
    return bytes(out)


def encrypt(payload, t0, ctx=CTX_DVD):
    """Inverse of decrypt() for a chosen trailer seed word `t0` (used by the tests)."""
    k0, k1, k2 = ctx
    seed = k0 ^ ror16(t0, 3)
    s = seed
    out = bytearray()
    for p in payload:
        out.append(p ^ (s & 0xFF))
        s = step_stream(s)
    # the checksum must equal the seed; the caller picks a payload that satisfies it (see make_valid_payload)
    tr = bytearray([t0 & 0xFF, t0 >> 8])
    u = t0
    for ch in TAG:
        tr.append(ch ^ (u & 0xFF))
        u = step_tag(u)
    tr.append(0)
    return bytes(out) + bytes(tr)


def checksum(payload, ctx=CTX_DVD):
    k0, k1, k2 = ctx
    return (k1 + sum(b * k2 for b in payload)) & 0xFFFF


def make_valid_payload(payload, t0, ctx=CTX_DVD):
    """Append filler bytes so that checksum(payload) == seed (k2 is odd, hence invertible mod 2^16).  Test helper."""
    seed = ctx[0] ^ ror16(t0, 3)
    delta = (seed - checksum(payload, ctx)) & 0xFFFF
    need = (delta * pow(ctx[2], -1, 1 << 16)) & 0xFFFF       # required sum of the filler bytes (mod 2^16)
    filler = bytearray()
    while need > 0:
        b = min(255, need)
        filler.append(b)
        need -= b
    out = bytes(payload) + bytes(filler)
    assert checksum(out, ctx) == seed
    return out


def main(argv):
    if len(argv) < 4 or argv[1] not in ("decrypt", "image"):
        print(__doc__)
        return 2
    with open(argv[2], "rb") as f:
        data = f.read()
    ctx = CTX_KEY if "--key" in argv else CTX_DVD
    plain = decrypt(data, ctx)
    if argv[1] == "decrypt":
        with open(argv[3], "wb") as f:
            f.write(plain)
        print("decrypted %d bytes (checksum and tag verified)" % len(plain))
    else:
        import nlz
        dest = struct.unpack("<I", plain[:4])[0]
        img, used = nlz.nlz_decode(plain, 4)
        with open(argv[3], "wb") as f:
            f.write(img)
        print("load address %#x, NLZ consumed %d of %d, image %d bytes" % (dest, used, len(plain), len(img)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
