#!/usr/bin/env python3
"""KH11 motion table + motion-script bytecode disassembler (semantics from static analysis of the A10 EE executable).

Format/semantics: docs/07-fighter-state-and-move-system.md sections 5-6.  Engine functions: motion record lookup 0x1b5798, script VM 0x1b71e8
(`sc3_mscript_run`), native table 0x4239a8, query native 0x18d130, command executor 0x174e18.

Usage:
    python3 -I tools/ee_motionvm.py FILE [--rec ID | --bank B] [--stats]
        FILE = KH11 chunk-0 blob (a5 chunk 0) or a whole a5 container file (chunk 0 is taken)
    --rec ID   : decode motion id ID = (bank<<12)|index  (e.g. 0x3059)
    --stats    : histogram of natives / first arguments over all scripts
"""
import argparse
import collections
import pathlib
import struct
import sys
from typing import Dict, List, Tuple

BIN = {0xc: '+', 0xd: '-', 0xe: '*', 0xf: '/', 0x10: '%', 0x14: '&', 0x15: '|', 0x17: '<<', 0x18: '>>',
       0x1f: '==', 0x20: '!=', 0x21: '<', 0x22: '<=', 0x23: '>', 0x24: '>='}
# native table at 0x4239a8 (index -> (function, meaning))
NATIVES = {
    0: ('0x18d130', 'QUERY'), 1: ('0x18d130', 'QUERY'),
    2: ('0x174e18', 'CMD'), 3: ('0x174e18', 'CMD'),
    4: ('0x1b3730', 'SCHEDULE'), 25: ('0x1b3730', 'SCHEDULE'),
    5: ('0x1b3000', 'NEXT_MOTION(this ch)'), 6: ('0x1b3020', 'NEXT_MOTION(ch0)'), 7: ('0x1b3040', 'NEXT_MOTION(ch1)'), 8: ('0x1b3060', 'NEXT_MOTION(other ch)'),
    9: ('0x1b3b08', 'SET_FLAG'), 10: ('0x1b3b38', 'CLR_FLAG'),
    11: ('0x1b6d80', 'NOP'), 18: ('0x1b6d80', 'NOP'), 19: ('0x1b6d80', 'NOP'), 36: ('0x1b6d80', 'NOP'),
    12: ('0x1b3df8', 'SET_BLEND'),
    13: ('0x1b3080', 'CALL_SCRIPT'), 21: ('0x1b30d8', 'CALL_SCRIPT_TIMED'),
    14: ('0x1b34e8', 'END_MOTION(this ch)'), 15: ('0x1b3510', 'END_MOTION(ch0)'), 16: ('0x1b3538', 'END_MOTION(ch1)'), 17: ('0x1b3560', 'END_MOTION(other ch)'),
    20: ('0x1b3d38', 'SET_VALUE'),
    22: ('0x1b31c0', 'COMMIT_TRANSITION'), 23: ('0x1b3350', 'LATCH_PENDING'), 24: ('0x1b3390', 'RESTORE_PENDING'), 26: ('0x1b31a0', 'CLEAR_PENDING'),
    27: ('0x1b35a8', 'SET_REG(this)'), 28: ('0x1b35d0', 'SET_REG(ch0)'), 29: ('0x1b35f8', 'SET_REG(ch1)'), 30: ('0x1b3620', 'SET_REG(other)'),
    31: ('0x1b35a8', 'SET_REG(this)'), 32: ('0x1b35d0', 'SET_REG(ch0)'), 33: ('0x1b35f8', 'SET_REG(ch1)'), 34: ('0x1b3620', 'SET_REG(other)'),
    35: ('0x1b6df0', 'RANDOM'), 37: ('0x1b6dd8', 'QUERY8'),
}


def be16(b, i):
    return (b[i] << 8) | b[i + 1]


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def decode_flow(d: bytes, start: int) -> Dict[int, Tuple[str, int, list]]:
    """Follow control flow from `start`; jump targets are relative to `start`."""
    out: Dict[int, Tuple[str, int, list]] = {}
    work = [start]
    while work:
        pc = work.pop()
        while pc not in out:
            b = d[pc]
            op = b & 0x7f
            push = ' ;push' if b & 0x80 else ''
            succ: List[int] = [pc + 1]
            L = 1
            if op == 0 or 0x2b <= op <= 0x3c:
                t = 'NOP'
            elif op == 1:
                t, L = 'ENTER %d' % be16(d, pc + 1), 3; succ = [pc + 3]
            elif op in (2, 6):
                t, succ = 'RET', []
            elif op in (3, 4, 0x2a):
                tg = be16(d, pc + 1); t, L = 'JMP L%04x' % tg, 3; succ = [start + tg]
            elif op == 5:
                t, succ = 'RET_POP', []
            elif op == 7:
                t, succ = 'ABORT_POP', []
            elif op == 8:
                t, succ = 'ABORT', []
            elif op in (9, 0xb):
                t, L = 'PUSH %d' % s16(be16(d, pc + 1)), 3; succ = [pc + 3]
            elif op == 0xa:
                t, L = 'LOAD %s' % var(be16(d, pc + 1)), 3; succ = [pc + 3]
            elif op in BIN:
                t = 'BIN %s' % BIN[op]
            elif op == 0x11:
                t = 'NEG'
            elif op == 0x16:
                t = 'NOT'
            elif op in (0x12, 0x13):
                t, L = '%s %s' % ('POSTINC' if op == 0x12 else 'POSTDEC', var(be16(d, pc + 1))), 3; succ = [pc + 3]
            elif op == 0x19:
                t, L = 'STORE %s' % var(be16(d, pc + 1)), 3; succ = [pc + 3]
            elif 0x1a <= op <= 0x1e:
                t, L = 'STORE%s %s' % ('+-*/%'[op - 0x1a] + '=', var(be16(d, pc + 1))), 3; succ = [pc + 3]
            elif op == 0x25:
                n, argc = d[pc + 1], d[pc + 2]
                nm = NATIVES.get(n, ('?', '?'))[1]
                t, L = 'CALL native%d(%s) argc=%d' % (n, nm, argc), 3; succ = [pc + 3]
            elif op == 0x26:
                t = 'DUP'
            elif op == 0x27:
                t = 'POP'
            elif op in (0x28, 0x29):
                tg = be16(d, pc + 1)
                t, L = '%s L%04x' % ('JZ' if op == 0x28 else 'JNZ', tg), 3; succ = [pc + 3, start + tg]
            else:
                t, succ = '??? %02x' % b, []
            out[pc] = (t + push, L, succ)
            if not succ:
                break
            work.extend(succ[1:])
            pc = succ[0]
    return out


def var(i: int) -> str:
    return 'reg[%d]' % i if i < 0x100 else 'local[%d]' % (i - 0x100)


def disasm(d: bytes, start: int) -> str:
    fl = decode_flow(d, start)
    labels = set()
    for pc, (t, L, succ) in fl.items():
        if t.startswith(('JMP', 'JZ', 'JNZ')):
            labels.add(int(t.split('L')[1].split()[0], 16))
    lines = []
    for pc in sorted(fl):
        rel = pc - start
        lines.append('%04x%s  %s' % (rel, ':' if rel in labels else ' ', fl[pc][0]))
    return '\n'.join(lines)


class Kh11:
    def __init__(self, c0: bytes):
        assert c0[:4] == b'KH11'
        self.d = c0
        self.attack_off, self.defence_off = struct.unpack_from('<II', c0, 0x10)
        self.banks = [struct.unpack_from('<HH', c0, 0x18 + 4 * i) for i in range(4)]   # (base, count)
        # NOTE: header words at +0x18..+0x27 = 4 x (u16 base, u16 count)  [verified on a5/0608 only]

    def record_off(self, mid: int) -> int:
        bank = (mid & 0xf000) >> 12
        base = self.banks[bank][0]
        return 0x28 + (base + (mid & 0x7ff)) * 0x40

    def script_off(self, mid: int) -> int:
        o = struct.unpack_from('<I', self.d, self.record_off(mid) + 0x38)[0]
        return -1 if o == 0xffffffff else o

    def all_ids(self):
        for b, (base, cnt) in enumerate(self.banks):
            for i in range(cnt):
                yield (b << 12) | i


def load_c0(path: str) -> bytes:
    with open(path, 'rb') as f:
        d = f.read()
    if d[:4] == b'KH11':
        return d
    n = struct.unpack_from('<I', d, 0)[0]
    off = struct.unpack_from('<%dI' % (n + 1), d, 4)
    return d[off[0]:off[1]]


def pat_str(p: int) -> str:
    """Input-history pattern word (steps of the common command table; matcher 0x1d8578)."""
    if p == 0:
        return '-'
    t = p & 0xf000
    if t == 0x1000:
        return 'dir_hold(3D numpad %d)' % (p & 0xfff)      # history entry +4 (facing-relative, 8 = toward opponent)
    if t == 0x2000:
        return 'dir_raw(%d)' % (p & 0xfff)                  # history entry +8 (screen-relative)
    if t == 0x3000:
        return 'dir16&%#x' % (p & 0xfff)                    # history entry +6 (16-bit direction code, bit AND)
    if t == 0x4000:
        return 'raw_nibble&%#x' % (p & 0xfff)               # history entry +10
    if p >= 0x8000:
        return 'buttons(%#x: any/none)' % p                  # 0x8000 none, 0x8001 any, 0x8002 always
    return 'buttons(all=%x, any=%x)' % ((p & 0xf00) >> 8, p & 0xf)   # history entry +0 (A=1 B=2 K=4 G=8)


def dump_commands(path: str):
    """Common input-command table = chunk 6 (definitions) + chunk 7 (names) of the KH11 common package (a5/0000)."""
    d = pathlib.Path(path).read_bytes()
    n = struct.unpack_from('<I', d, 0)[0]
    off = struct.unpack_from('<%dI' % (n + 1), d, 4)
    ch = [d[off[i]:off[i + 1]] for i in range(n)]
    c6, c7 = ch[6], ch[7]
    cnt, o1, o2 = struct.unpack_from('<III', c6, 0)
    names = c7.split(b'\0')
    for i in range(cnt):
        first, ns, c, dd = struct.unpack_from('<4H', c6, o1 + 8 * i)
        steps = [struct.unpack_from('<hhHH', c6, o2 + 8 * (first + k)) for k in range(ns)]
        print('%3d %-14s (newest step first) %s' % (i, names[i].decode('latin1'), ' | '.join('<=%df:%s%s' % (w, pat_str(a), '+' + pat_str(b) if b else '') for w, x, a, b in steps)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--commands', metavar='A5_0000_FILE')
    ap.add_argument('file', nargs='?')
    ap.add_argument('--rec', type=lambda x: int(x, 0))
    ap.add_argument('--stats', action='store_true')
    a = ap.parse_args()
    if a.commands:
        dump_commands(a.commands)
        return
    k = Kh11(load_c0(a.file))
    if a.rec is not None:
        o = k.script_off(a.rec)
        r = k.record_off(a.rec)
        print('; motion %#x record @%#x script @%#x' % (a.rec, r, o))
        print('; record: ' + k.d[r:r + 0x40].hex())
        if o >= 0:
            print(disasm(k.d, o))
        return
    nat = collections.Counter()
    bad = 0
    n = 0
    for mid in k.all_ids():
        o = k.script_off(mid)
        if o < 0:
            continue
        n += 1
        for pc, (t, L, s) in decode_flow(k.d, o).items():
            if t.startswith('???'):
                bad += 1
            if t.startswith('CALL'):
                nat[t.split()[1]] += 1
    print('scripts', n, 'bad', bad)
    for x, c in nat.most_common():
        print(c, x)


if __name__ == '__main__':
    main()
