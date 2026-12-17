#!/usr/bin/env python3
"""Align the functions of two builds of the SC3 EE executable (A10 <-> B03) and port symbols.

Both images are raw memory images based at 0x100000 (A10: the decoded SC3GAME, B03: the PINE/RAM dump).
Function lists come from `ee_ghidra.sh import` (<workdir>/out/functions.csv: entry,size,name; hex).

Instructions are normalised so that address constants do not matter: every immediate / branch offset / jump target is
masked, only opcode and register fields stay.  Functions are then matched by
  1. unique identical shape hash                         -> status "exact"
  2. order-preserving gap filling: between two anchors, candidates are paired by sequence similarity  -> "similar"
and, for the matched pairs, `lui/addiu|ori|lw|sw` address pairs yield a **data address map** (A10 address -> B03 address).

Usage:
  python3 -I tools/fn_align.py align <a10.bin> <a10_functions.csv> <b03.bin> <b03_functions.csv> <out_functions.csv> [<out_data.csv>]
  python3 -I tools/fn_align.py port  <out_functions.csv> <out_data.csv> <out_symbols.csv> <symbols.csv> [<symbols.csv> ...]
"""
import csv
import difflib
import pathlib
import struct
import sys
from collections import Counter, defaultdict

BASE = 0x100000
MIN_SIM = 0.80          # minimum sequence similarity for a "similar" match
MIN_LEN = 4             # shorter functions are matched only as exact+unique
WEAK_SIM = 0.35         # second pass over what is left between matched neighbours (rewritten functions)


def words(img, addr, size):
    off = addr - BASE
    n = size // 4
    return struct.unpack_from("<%dI" % n, img, off)


def norm(w):
    """Mask immediates, branch offsets and jump targets; keep opcode and register fields."""
    op = w >> 26
    if op in (2, 3):                    # j, jal
        return op << 26
    if op == 0 or op == 0x1c or op == 0x12 or op == 0x11 or op == 0x10:
        # SPECIAL / MMI / COP2 / COP1 / COP0: register-form, keep as is except COP branches (bc*)
        if op in (0x10, 0x11, 0x12) and ((w >> 21) & 31) == 8:
            return w & 0xFFFF0000       # bc0/bc1/bc2: drop offset
        return w
    return w & 0xFFFF0000               # I-type: drop imm16 (incl. branch offsets, load/store offsets)


def shape(ws):
    return hash(tuple(norm(w) for w in ws))


def read_functions(path):
    out = []
    with open(path) as f:
        for row in csv.reader(f):
            if len(row) >= 2:
                out.append((int(row[0], 16), int(row[1], 16), row[2] if len(row) > 2 else ""))
    out.sort()
    return out


def func_words(img, funcs):
    """funcs -> list of (addr, size_bytes, normalised tuple)."""
    res = []
    for i, (a, sz, name) in enumerate(funcs):
        # Ghidra's body count can include data; bound by the next function entry
        nxt = funcs[i + 1][0] if i + 1 < len(funcs) else a + sz
        size = min(max(sz, 4), nxt - a) & ~3
        if a - BASE < 0 or a - BASE + size > len(img) or size <= 0:
            continue
        ws = words(img, a, size)
        res.append((a, size, tuple(norm(w) for w in ws), ws))
    return res


def align(a_funcs, b_funcs):
    """Return list of (a_idx, b_idx, status, similarity). Indices refer to the input lists."""
    ha = defaultdict(list)
    hb = defaultdict(list)
    for i, f in enumerate(a_funcs):
        ha[f[2]].append(i)
    for j, f in enumerate(b_funcs):
        hb[f[2]].append(j)
    anchors = []
    for h, ia in ha.items():
        ib = hb.get(h)
        if ib and len(ia) == 1 and len(ib) == 1 and len(h) >= MIN_LEN:
            anchors.append((ia[0], ib[0]))
    anchors.sort()
    # keep the longest order-consistent subsequence of anchors (B index must increase with A index)
    anchors = lis(anchors)
    pairs = {i: (j, "exact", 1.0) for i, j in anchors}
    # gap filling between consecutive anchors
    bounds = [(-1, -1)] + anchors + [(len(a_funcs), len(b_funcs))]
    for (i0, j0), (i1, j1) in zip(bounds, bounds[1:]):
        ga = list(range(i0 + 1, i1))
        gb = list(range(j0 + 1, j1))
        if not ga or not gb:
            continue
        fill_gap(a_funcs, b_funcs, ga, gb, pairs)
    # weak pass: what is still unmatched between two matched neighbours is probably a rewritten function
    done = sorted((i, pairs[i][0]) for i in pairs)
    bounds = [(-1, -1)] + done + [(len(a_funcs), len(b_funcs))]
    for (i0, j0), (i1, j1) in zip(bounds, bounds[1:]):
        ga = list(range(i0 + 1, i1))
        gb = list(range(j0 + 1, j1))
        if ga and gb:
            fill_gap(a_funcs, b_funcs, ga, gb, pairs, WEAK_SIM, "weak")
    return sorted((i, j, s, r) for i, (j, s, r) in pairs.items())


def lis(anchors):
    """Longest increasing subsequence on the B index (anchors sorted by A index)."""
    import bisect
    tails, idx, prev = [], [], [-1] * len(anchors)
    for k, (_, j) in enumerate(anchors):
        p = bisect.bisect_left(tails, j)
        if p == len(tails):
            tails.append(j)
            idx.append(k)
        else:
            tails[p] = j
            idx[p] = k
        prev[k] = idx[p - 1] if p else -1
    out = []
    k = idx[-1] if idx else -1
    while k != -1:
        out.append(anchors[k])
        k = prev[k]
    return out[::-1]


def sim(x, y):
    if abs(len(x) - len(y)) > max(len(x), len(y)) * 0.5:
        return 0.0
    return difflib.SequenceMatcher(None, x, y, autojunk=False).ratio()


def fill_gap(a_funcs, b_funcs, ga, gb, pairs, floor=MIN_SIM, label="similar"):
    """Order-preserving matching inside a gap: dynamic programming over similarity (small gaps only)."""
    if len(ga) * len(gb) > 4000:
        # too big for the quadratic DP: pair by cheap length-signature walk
        j = 0
        for i in ga:
            while j < len(gb) and len(b_funcs[gb[j]][2]) < len(a_funcs[i][2]) * 0.5 and j < len(gb) - 1:
                j += 1
            if j < len(gb):
                s = sim(a_funcs[i][2], b_funcs[gb[j]][2])
                if s >= floor:
                    pairs[i] = (gb[j], label, s)
                    j += 1
        return
    n, m = len(ga), len(gb)
    score = [[0.0] * (m + 1) for _ in range(n + 1)]
    take: list[list[float | None]] = [[None] * (m + 1) for _ in range(n + 1)]
    for x in range(n - 1, -1, -1):
        for y in range(m - 1, -1, -1):
            best = max(score[x + 1][y], score[x][y + 1])
            s = sim(a_funcs[ga[x]][2], b_funcs[gb[y]][2])
            cand = score[x + 1][y + 1] + s if s >= floor else -1
            if cand > best:
                score[x][y] = cand
                take[x][y] = s
            else:
                score[x][y] = best
    x = y = 0
    while x < n and y < m:
        if take[x][y] is not None:
            pairs[ga[x]] = (gb[y], label, take[x][y])
            x += 1
            y += 1
        elif score[x + 1][y] >= score[x][y + 1]:
            x += 1
        else:
            y += 1


def mem_ref(ws, k):
    """If word k is `lui rt,hi` and one of the next words uses rt as base/source, return (addr, index_of_user)."""
    w = ws[k]
    if (w >> 26) != 0xF:
        return None
    rt = (w >> 16) & 31
    hi = (w & 0xFFFF) << 16
    for q in range(k + 1, min(k + 8, len(ws))):
        v = ws[q]
        op = v >> 26
        rs = (v >> 21) & 31
        if rs == rt and op in (9, 0xD, 0x20, 0x21, 0x23, 0x24, 0x25, 0x28, 0x29, 0x2B, 0x37, 0x3F, 0x27, 0x31, 0x39, 0x1E, 0x1F):
            lo = v & 0xFFFF
            if op == 0xD:
                return hi | lo, q
            return (hi + (lo - 0x10000 if lo & 0x8000 else lo)) & 0xFFFFFFFF, q
        if (v >> 26) == 0xF and ((v >> 16) & 31) == rt:
            return None
    return None


def data_map(a_funcs, b_funcs, matches):
    """Vote A10 data address -> B03 data address from lui/addiu pairs at identical positions of matched functions."""
    votes = defaultdict(Counter)
    for i, j, status, _ in matches:
        if status != "exact":
            continue
        wa, wb = a_funcs[i][3], b_funcs[j][3]
        for k in range(len(wa)):
            ra = mem_ref(wa, k)
            rb = mem_ref(wb, k)
            if ra and rb and ra[1] == rb[1] and ra[0] != rb[0]:
                votes[ra[0]][rb[0]] += 1
    return {a: c.most_common(1)[0] for a, c in votes.items()}


def cmd_align(argv):
    a_img = pathlib.Path(argv[0]).read_bytes()
    a_funcs = func_words(a_img, read_functions(argv[1]))
    b_img = pathlib.Path(argv[2]).read_bytes()
    b_funcs = func_words(b_img, read_functions(argv[3]))
    matches = align(a_funcs, b_funcs)
    with open(argv[4], "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["a10_addr", "b03_addr", "a10_size", "b03_size", "status", "similarity"])
        for i, j, status, s in matches:
            w.writerow(["0x%08x" % a_funcs[i][0], "0x%08x" % b_funcs[j][0], a_funcs[i][1], b_funcs[j][1], status, "%.3f" % s])
    cnt = Counter(m[2] for m in matches)
    print("A10 functions %d, B03 functions %d, matched %d (exact %d, similar %d, weak %d)" %
          (len(a_funcs), len(b_funcs), len(matches), cnt["exact"], cnt["similar"], cnt["weak"]))
    if len(argv) > 5:
        dm = data_map(a_funcs, b_funcs, matches)
        with open(argv[5], "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["a10_addr", "b03_addr", "votes"])
            for a in sorted(dm):
                w.writerow(["0x%08x" % a, "0x%08x" % dm[a][0], dm[a][1]])
        print("data address map: %d entries" % len(dm))


def port_symbols(fmap, dmap, sym_rows):
    """sym_rows: iterable of (address:int, name, confidence, notes). Returns rows for ee_symbols_b03.csv."""
    out = []
    for a, name, conf, notes in sym_rows:
        if a in fmap:
            b, status = fmap[a]
        elif a in dmap:
            b, status = dmap[a], "data-map"
        else:
            b, status = None, "unmapped"
        out.append(["0x%08x" % a, "0x%08x" % b if b is not None else "", name, conf, status, notes])
    return out


def cmd_port(argv):
    """port <fn_map.csv> <data_map.csv> <out.csv> <symbols.csv>..."""
    fmap, dmap = {}, {}
    with open(argv[0]) as f:
        for r in csv.DictReader(f):
            fmap[int(r["a10_addr"], 16)] = (int(r["b03_addr"], 16), r["status"])
    with open(argv[1]) as f:
        for r in csv.DictReader(f):
            dmap[int(r["a10_addr"], 16)] = int(r["b03_addr"], 16)
    rows = []
    for path in argv[3:]:
        with open(path) as f:
            for r in csv.DictReader(f):
                rows.append((int(r["address"], 16), r["name"], r["confidence"], r.get("notes", "")))
    rows.sort()
    out = port_symbols(fmap, dmap, rows)
    with open(argv[2], "w", newline="") as g:
        w = csv.writer(g)
        w.writerow(["a10_address", "b03_address", "name", "confidence", "port_status", "notes"])
        w.writerows(out)
    ok = sum(1 for r in out if r[1])
    print("ported %d of %d symbols" % (ok, len(out)))


def main(argv):
    if len(argv) < 2 or argv[1] not in ("align", "port"):
        print(__doc__)
        return 2
    (cmd_align if argv[1] == "align" else cmd_port)(argv[2:])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
