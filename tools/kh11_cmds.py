#!/usr/bin/env python3
"""kh11_cmds.py - statistics of engine-command / query / native calls used by KH11 motion scripts.

Walks the motion scripts of every KH11 package (root.olk a5 slots whose chunk 0 starts with 'KH11'), simulates the value stack with
constant propagation and records, for natives CMD (2,3), QUERY (0,1,37), SCHEDULE (4,25), the constant first argument (command / query id),
the argument count and the observed constant arguments.

The a3 event-scene scripts are the same VM's byte code (docs/formats/a3-scene-package.md 3.3): `--a3` scans them.

Usage (always python3 -I):
    python3 -I tools/kh11_cmds.py <a5_dir> <out_csv> [--kind cmd|query|all]
    python3 -I tools/kh11_cmds.py --a3 <a3_dir> <out_csv> [--kind cmd|query|all]   # the 90 event-scene scripts of archive a3
    python3 -I tools/kh11_cmds.py --flags <a5_dir> <out_csv>      # status flag / value usage (docs/data/mscript_flags.csv)

Output CSV columns: kind, id, argc_set, uses, packages, example_args (up to 3 distinct constant argument tuples; '?' = not constant).
"""
import collections
import csv
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a3_parse  # noqa: E402
import ee_motionvm as mv  # noqa: E402
from chunks import split  # noqa: E402

CMD_NATIVES = {2, 3}
QUERY_NATIVES = {0, 1, 37}
SCHED_NATIVES = {4, 25}


def basic_blocks(d, start):
    fl = mv.decode_flow(d, start)
    targets = set()
    for pc, (t, L, succ) in fl.items():
        for s in succ[1:]:
            targets.add(s)
    return fl, targets


def calls_with_args(d, start):
    """Yield (native, argc, [const|None...]) for every CALL in the script (linear walk, stack reset at jump targets)."""
    for _, n, argc, args in calls_at(d, start):
        yield n, argc, args


def calls_at(d, start):
    """`calls_with_args` with each call's address: (pc, native, argc, [const|None...])."""
    fl, targets = basic_blocks(d, start)
    stack = []
    for pc in sorted(fl):
        if pc in targets:
            stack = []
        t, L, succ = fl[pc]
        b = d[pc]
        op = b & 0x7f
        push = bool(b & 0x80)
        if op in (9, 0xb):
            stack.append(mv.s16(mv.be16(d, pc + 1)))
        elif op == 0xa or op in (0x12, 0x13):
            stack.append(None)
        elif op in mv.BIN:
            if len(stack) >= 2:
                a = stack.pop()
                bb = stack.pop()
                stack.append(None)
            else:
                stack = []
        elif op in (0x11, 0x16):
            if stack:
                stack[-1] = None
        elif op == 0x25:
            n, argc = d[pc + 1], d[pc + 2]
            args = stack[len(stack) - argc:] if argc <= len(stack) else [None] * argc
            if argc <= len(stack):
                del stack[len(stack) - argc:]
            else:
                stack = []
            yield pc, n, argc, args
            if push:
                stack.append(None)
        elif op == 0x26:
            stack.append(None)
        elif op == 0x27 or op in (0x28, 0x29, 7, 5):
            if stack:
                stack.pop()
        elif op in (0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e):
            if stack:
                stack.pop()
        else:
            if op in (1,):
                stack = []
        if push and op not in (9, 0xb, 0xa, 0x12, 0x13, 0x25, 0x26) and op in mv.BIN:
            pass


def decided_calls(d, start, decide):
    """The calls (pc, native, argc, args) on the script's paths when each QUERY with constant arguments that a JZ / JNZ tests at
    once is answered by `decide(args)`: True / False takes that branch alone, None both; every other branch goes both ways."""
    fl = mv.decode_flow(d, start)
    calls = {c[0]: c for c in calls_at(d, start)}
    seen, work, out = set(), [start], []
    while work:
        pc = work.pop()
        if pc in seen or pc not in fl:
            continue
        seen.add(pc)
        succ = fl[pc][2]
        c = calls.get(pc)
        if c:
            out.append(c)
            j = fl.get(pc + 3)
            if c[1] in QUERY_NATIVES and d[pc] & 0x80 and j and j[0].startswith(('JZ', 'JNZ')) and None not in c[3]:
                v = decide(c[3])
                if v is not None:
                    fall, jump = j[2]                   # JZ jumps on 0: a true answer falls through it
                    succ = [fall if bool(v) == j[0].startswith('JZ') else jump]
        work.extend(succ)
    return sorted(out)


def kh11_files(a5_dir):
    for fn in sorted(os.listdir(a5_dir)):
        if not fn.endswith('.bin'):
            continue
        p = os.path.join(a5_dir, fn)
        with open(p, 'rb') as f:
            head = f.read(0x1000)
        if len(head) < 12:
            continue
        n = struct.unpack_from('<I', head, 0)[0]
        if n == 0 or n > 64:
            continue
        o0 = struct.unpack_from('<I', head, 4)[0]
        try:
            with open(p, 'rb') as f:
                f.seek(o0)
                if f.read(4) != b'KH11':
                    continue
        except OSError:
            continue
        yield fn[:-4], p


def kh11_scripts(a5_dir):
    """(package, chunk 0, script offset, motion bank) of every motion script of the KH11 packages."""
    for pk, path in kh11_files(a5_dir):
        c0 = mv.load_c0(path)
        try:
            k = mv.Kh11(c0)
        except AssertionError:
            continue
        for mid in k.all_ids():
            o = k.script_off(mid)
            if 0 <= o < len(c0):
                yield pk, c0, o, mid >> 12


def a3_scripts(a3_dir):
    """(scene, chunk 0, code start, 0) of every a3 event-scene script: one script from the end of the header (jump targets count
    from there, as in a KH11 script from its start); files that are not scene packages are skipped."""
    for fn in sorted(os.listdir(a3_dir)):
        if not fn.endswith('.bin'):
            continue
        with open(os.path.join(a3_dir, fn), 'rb') as f:
            b = f.read()
        try:
            c0 = split(b)[0]
            yield fn[:-4], c0, a3_parse.parse_script(c0)['header_size'], 0
        except (ValueError, IndexError, struct.error):
            continue


FLAG_QUERIES = {11: ('test', 'self'), 12: ('test_clear', 'self'), 28: ('test', 'opp'), 29: ('test_clear', 'opp'),
                95: ('prev', 'self'), 97: ('prev', 'opp'), 98: ('prev_clear', 'opp'), 102: ('rising', 'self'), 103: ('falling', 'self')}
VALUE_QUERIES = {34: 'self', 35: 'opp'}


def flag_stats(a5_dir):
    """Usage of the status flags (fighter+0x2370+i, natives 9/10, queries 11/12/28/29/95-103) and values (+0x2574+2*i, native 20, queries 34/35)."""
    st = {}

    def rec(kind, idx, what, bank):
        d = st.setdefault((kind, idx), collections.Counter())
        d[what] += 1
        d['bank%d' % bank] += 1

    for pk, c0, o, bank in kh11_scripts(a5_dir):
        try:
            for n, argc, args in calls_with_args(c0, o):
                if n == 9 and args and args[0] is not None:
                    rec('flag', args[0], 'set', bank)
                elif n == 10 and args and args[0] is not None:
                    rec('flag', args[0], 'clear', bank)
                elif n == 20 and args and args[0] is not None:
                    rec('value', args[0], 'set', bank)
                elif n in (0, 1) and len(args) > 1 and args[0] is not None and args[1] is not None:
                    if args[0] in FLAG_QUERIES:
                        rec('flag', args[1], 'q_' + FLAG_QUERIES[args[0]][0] + '_' + FLAG_QUERIES[args[0]][1], bank)
                    elif args[0] in VALUE_QUERIES:
                        rec('value', args[1], 'q_' + VALUE_QUERIES[args[0]], bank)
        except (IndexError, struct.error):
            pass
    return st


def write_flag_csv(st, out):
    cols = ['set', 'clear', 'q_test_self', 'q_test_clear_self', 'q_test_opp', 'q_test_clear_opp', 'q_prev_self', 'q_prev_opp', 'q_prev_clear_opp',
            'q_rising_self', 'q_falling_self', 'q_self', 'q_opp']
    with open(out, 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['kind', 'index', 'fighter_offset'] + cols + ['bank0', 'bank1', 'bank2', 'bank3'])
        for (kind, idx), c in sorted(st.items()):
            if idx < 0:
                continue
            off = 0x2370 + idx if kind == 'flag' else 0x2574 + 2 * idx
            w.writerow([kind, idx, '0x%x' % off] + [c.get(x, 0) for x in cols] + [c.get('bank%d' % b, 0) for b in range(4)])


def call_stats(scripts, kind='all'):
    """{(kind, id): {uses, pk, argc, ex}} of the CMD / QUERY / SCHEDULE calls of `scripts` ((package, code, start, bank) tuples),
    and the number of packages."""
    stats = {}
    packages = set()
    for pk, c0, o, _bank in scripts:
        packages.add(pk)
        try:
            for n, argc, args in calls_with_args(c0, o):
                if n in CMD_NATIVES:
                    kd = 'cmd'
                elif n in QUERY_NATIVES:
                    kd = 'query'
                elif n in SCHED_NATIVES:
                    kd = 'sched'
                else:
                    continue
                if kind != 'all' and kd != kind:
                    continue
                if kd == 'query' and n == 37:
                    key = ('query', 8)
                    rest = args
                elif kd == 'sched':
                    # SCHEDULE(frame, cmd, args...)
                    if len(args) < 2 or args[1] is None:
                        continue
                    key = ('sched-cmd', args[1])
                    rest = args[2:]
                else:
                    if not args or args[0] is None:
                        continue
                    key = (kd, args[0])
                    rest = args[1:]
                s = stats.setdefault(key, {'uses': 0, 'pk': set(), 'argc': set(), 'ex': collections.Counter()})
                s['uses'] += 1
                s['pk'].add(pk)
                s['argc'].add(len(rest))
                s['ex'][tuple(rest)] += 1
        except (IndexError, struct.error):
            pass
    return stats, len(packages)


def write_call_csv(stats, out):
    with open(out, 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['kind', 'id', 'argc_set', 'uses', 'packages', 'example_args'])
        for (kd, i), s in sorted(stats.items(), key=lambda kv: (kv[0][0], kv[0][1])):
            ex = ' ; '.join(','.join('?' if v is None else str(v) for v in a) for a, _ in s['ex'].most_common(3))
            w.writerow([kd, i, '/'.join(map(str, sorted(s['argc']))), s['uses'], len(s['pk']), ex])


def main():
    if sys.argv[1] == '--flags':
        write_flag_csv(flag_stats(sys.argv[2]), sys.argv[3])
        return
    a3 = sys.argv[1] == '--a3'
    src, out = sys.argv[1 + a3], sys.argv[2 + a3]
    kind = 'all'
    if '--kind' in sys.argv:
        kind = sys.argv[sys.argv.index('--kind') + 1]
    stats, npk = call_stats(a3_scripts(src) if a3 else kh11_scripts(src), kind)
    write_call_csv(stats, out)
    print('packages' if not a3 else 'scenes', npk, 'distinct', len(stats))


if __name__ == '__main__':
    main()
