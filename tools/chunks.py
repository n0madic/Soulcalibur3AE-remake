#!/usr/bin/env python3
"""Generic 'chunk container' splitter for Soul Calibur III AE (root.olk sub-archives 3, 4, 5).

Format (see docs/formats/chunk-container.md):
    u32 N
    u32 off[0..N]          # N+1 little-endian offsets, 0x80-aligned, non-decreasing
    zero padding up to off[0] (== round_up(4 * (N + 2), 0x80), normally 0x80)
    chunk i = file[off[i]:off[i+1]]   (empty chunks repeat the previous offset)
    off[N] == len(file)

Usage:
    python3 -I tools/chunks.py list    <file> [...]          # chunk table of each file
    python3 -I tools/chunks.py extract <file> <outdir>       # NN.bin per non-empty chunk
    python3 -I tools/chunks.py survey  <dir> [<N>]           # validity + N histogram + per-slot signatures
    python3 -I tools/chunks.py check   <dir> [<dir> ...]     # strict validation summary only

As a library:  from chunks import parse_container, split, looks_like_container
"""
import os
import struct
import sys
import collections

ALIGN = 0x80
MAX_N = 4096


def round_up(x, a=ALIGN):
    return (x + a - 1) // a * a


def parse_container(b, strict=True):
    """Return (N, offsets[N+1]) or None if `b` is not a chunk container.

    strict=True  : every offset is 0x80-aligned, offsets non-decreasing,
                   off[0] == round_up(4*(N+2), 0x80), off[N] == len(b).
    strict=False : only requires monotonic offsets inside the buffer (used for nested blobs
                   whose trailing padding may be missing)."""
    if len(b) < 12:
        return None
    n = struct.unpack_from('<I', b, 0)[0]
    if n == 0 or n > MAX_N or 4 * (n + 2) > len(b):
        return None
    offs = struct.unpack_from('<%dI' % (n + 1), b, 4)
    if any(offs[i] > offs[i + 1] for i in range(n)):
        return None
    if offs[-1] > len(b):
        return None
    if strict:
        if offs[0] != round_up(4 * (n + 2)):
            return None
        if any(o % ALIGN for o in offs):
            return None
        if offs[-1] != len(b):
            return None
        if any(b[4 * (n + 2):offs[0]]):
            return None
    return n, offs


def looks_like_container(b, strict=True):
    return parse_container(b, strict) is not None


def split(b, strict=True):
    """Return list of chunk byte strings (empty chunks are b'')."""
    r = parse_container(b, strict)
    if r is None:
        raise ValueError('not a chunk container')
    n, offs = r
    return [b[offs[i]:offs[i + 1]] for i in range(n)]


def signature(c, k=8):
    """Short signature used in the histograms: 'EMPTY', 'mmp' or first k bytes in hex."""
    if not c:
        return 'EMPTY'
    if c[:4] == b'mmp\0':
        return 'mmp'
    return c[:k].hex()


def cmd_list(paths):
    for p in paths:
        with open(p, 'rb') as f:
            b = f.read()
        r = parse_container(b)
        if r is None:
            print(f'{p}: NOT a chunk container ({len(b)} bytes)')
            continue
        n, offs = r
        print(f'{p}: N={n} size={len(b)}')
        for i in range(n):
            c = b[offs[i]:offs[i + 1]]
            print(f'  [{i:2d}] off={offs[i]:#09x} len={len(c):8d} {signature(c, 16)}')


def cmd_extract(path, outdir):
    with open(path, 'rb') as f:
        b = f.read()
    ch = split(b)
    os.makedirs(outdir, exist_ok=True)
    k = 0
    for i, c in enumerate(ch):
        if c:
            with open(os.path.join(outdir, f'{i:02d}.bin'), 'wb') as f:
                f.write(c)
            k += 1
    print(f'{path}: {k} non-empty chunks of {len(ch)} -> {outdir}')


def survey(d, only_n=None, top=5, quiet=False):
    files = sorted(os.listdir(d))
    ns = collections.Counter()
    bad = []
    slots = collections.defaultdict(collections.Counter)
    sizes = collections.defaultdict(list)
    ok = 0
    for fn in files:
        with open(os.path.join(d, fn), 'rb') as f:
            b = f.read()
        r = parse_container(b)
        if r is None:
            bad.append(fn)
            continue
        n, offs = r
        ok += 1
        ns[n] += 1
        if only_n and n != only_n:
            continue
        for i in range(n):
            c = b[offs[i]:offs[i + 1]]
            slots[i][signature(c)] += 1
            sizes[i].append(len(c))
    if not quiet:
        print(f'{d}: {len(files)} files, {ok} valid containers, {len(bad)} not containers')
        print('N histogram:', dict(sorted(ns.items())))
        for i in sorted(slots):
            s = sizes[i]
            print(f'  slot {i:2d}: len min/max {min(s)}/{max(s)}  empty {sum(1 for x in s if x == 0)}/{len(s)}  '
                  f'top sigs {slots[i].most_common(top)}')
    return ok, bad, ns


def cmd_check(dirs):
    rc = 0
    for d in dirs:
        ok, bad, ns = survey(d, quiet=True)
        print(f'{d}: valid={ok} invalid={len(bad)} N={dict(sorted(ns.items()))}')
        if bad:
            rc = 1
    return rc


if __name__ == '__main__':
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    c = sys.argv[1]
    if c == 'list':
        cmd_list(sys.argv[2:])
    elif c == 'extract':
        cmd_extract(sys.argv[2], sys.argv[3])
    elif c == 'survey':
        survey(sys.argv[2], int(sys.argv[3], 0) if len(sys.argv) > 3 else None)
    elif c == 'check':
        sys.exit(cmd_check(sys.argv[2:]))
    else:
        sys.exit(__doc__)
