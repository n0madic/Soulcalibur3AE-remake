#!/usr/bin/env python3
"""Disassembler / reference interpreter helpers for the SC3 AE *CPU command script* bytecode.

The "command records" of root.olk sub-archive 1 (slot = char_id*8, 7-section command file) and of the 30 chunks of the dongle file
CPUDATA.BIN are executed by the AI-brain VM of the EE executable (A10: sc3_ai_vm_step @ 0x00236068, stepper @ 0x00235d60).
This file implements the *semantics established by static analysis* (docs/07-fighter-state-and-move-system.md, section 1).

Usage:
    python3 -I tools/ee_movevm.py FILE [--rec N | --name SUBSTR] [--raw]     # FILE = extracted command file (e.g. a1/0008.bin)
    python3 -I tools/ee_movevm.py --olk root.olk --slot 8 [--rec N | --name SUBSTR]
    python3 -I tools/ee_movevm.py --selftest DIR                              # DIR with extracted a1 NNNN.bin: decode every record, report problems

Record dword = class<<16 | value (class 0xFFFF = negative 32-bit data):
    class 8  ID            class 1 INPUT(mask) + frames          class 5 OP (1 START 2 IF 3 GOTO 4 CALC 5 END 6 RAND 7 REVERSE)
    class 4  1 ATB  2 ATK  4 RESERVE_NOWAIT  5 RESERVE_WAIT      class 6 condition code / operand type    class 7 ATTR    class 2 header data
"""
import argparse
import os
import pathlib
import struct
import sys
from dataclasses import dataclass, field
from typing import List, Optional, Tuple

C_DATA, C_INPUT, C_HDR, C_INFO, C_OP, C_REF, C_ATTR, C_ID = 0, 1, 2, 4, 5, 6, 7, 8

OP_START, OP_IF, OP_GOTO, OP_CALC, OP_END, OP_RAND, OP_REVERSE = 1, 2, 3, 4, 5, 6, 7
INFO_ATB, INFO_ATK, INFO_RESERVE_NOWAIT, INFO_RESERVE_WAIT = 1, 2, 4, 5

# input mask bits (strings at 0x4d06e8..0x4d0758)
MASK_NAMES = {0: 'W', 1: '1', 2: '2', 3: '3', 4: '4', 5: '5', 6: '6', 7: '7', 8: '8', 9: '9',
              10: 'A', 11: 'B', 12: 'K', 13: 'G', 14: '_NOGUARD'}
# mask -> internal pad word bits (code at 0x236100..0x2361f8)
PAD_DIR = {1: 0x1800, 2: 0x1000, 3: 0x1400, 4: 0x0800, 5: 0, 6: 0x0400, 7: 0x2800, 8: 0x2000, 9: 0x2400}
PAD_BTN = {10: 0x0200, 11: 0x0100, 12: 0x0020, 13: 0x0040}
# ATTR flag bit names (strings at 0x4d07c8..0x4d0830)
ATTR_NAMES = {0: '0', 1: '1', 2: '2', 3: '3', 4: '4', 5: '5', 6: '6', 7: '7', 8: 'S', 9: 'U', 10: 'M', 11: 'L', 12: 'D', 13: 'G'}
# condition codes of OP_IF (class-6 operand): meaning, uses (var,value)?
COND = {1: ('var > value', True), 2: ('var >= value', True), 3: ('var < value', True), 4: ('var <= value', True),
        5: ('var == value / bit set', True), 6: ('var != value / bit clear', True),
        7: ('brain.flag868', False), 8: ('brain.flag86c', False), 9: ('brain.flag870', False),
        0xb: ('brain.flag874 (opponent query 0x13)', False), 0xf: ('global DAT_00399562', False),
        0x10: ('brain.flag878 (opponent byte 0x2384)', False), 0x11: ('brain.u890 == 4', False), 0x12: ('brain.u890 == 5', False)}
VARTYPE = {0xc: 'int(brain+0x884)', 0xd: 'float(brain+0x894)*1000', 0xe: 'bitmask(1<<brain+0x88c)'}


def s32(w: int) -> int:
    return w - (1 << 32) if w & 0x80000000 else w


def cls(w: int) -> int:
    return w >> 16


@dataclass
class Instr:
    pc: int                      # dword index of the opcode dword
    kind: str                    # ID START ATB ATK RESERVE IF GOTO CALC END RAND REVERSE INPUT RAW
    args: List[int] = field(default_factory=list)
    n: int = 1                   # dwords consumed (incl. opcode)
    target: Optional[int] = None  # absolute dword index for jumps

    def text(self) -> str:
        k, a = self.kind, self.args
        if k == 'ID':
            return f'ID {a[0] & 0xffff}'
        if k == 'START':
            return 'START'
        if k == 'ATB':
            return 'ATB combo=%#x yarare=%s' % (a[0], '%#x' % a[1] if len(a) > 1 else '-') + (' extra=%s' % [hex(x) for x in a[2:]] if len(a) > 2 else '')
        if k == 'ATK':
            attr = a[3] & 0x3fff
            fl = ','.join(ATTR_NAMES[b] for b in range(14) if attr >> b & 1)
            return 'ATK power=%d range=%.3fm speed=%d dir=%s' % (a[0], a[1] / 1000.0, a[2], fl)
        if k == 'RESERVE':
            return 'RESERVE_%s' % ('NOWAIT' if a[0] == INFO_RESERVE_NOWAIT else 'WAIT')
        if k == 'INPUT':
            return 'INPUT %-10s frames=%d' % (mask_str(a[0]), a[1])
        if k == 'IF':
            cond, vt, val, off = a
            name, uses = COND.get(cond & 0xffff, ('cond %#x' % cond, False))
            ex = (' [%s %s %d]' % (VARTYPE.get(vt & 0xffff, 'type=%#x' % vt), name.split()[1] if uses else '', s32(val))) if uses else ''
            return 'IF %s%s -> %+d (pc %d)' % (name if not uses else 'cond%#x' % (cond & 0xffff), ex, s32(off), self.target)
        if k == 'GOTO':
            return 'GOTO %+d (pc %d)' % (s32(a[0]), self.target)
        if k == 'CALC':
            return 'CALC %s (no effect in A10 except log)' % [hex(x) for x in a]
        if k == 'END':
            return 'END'
        if k == 'RAND':
            return 'RAND if rand%%100 < %d -> %+d (pc %d)' % (s32(a[0]), s32(a[1]), self.target)
        if k == 'REVERSE':
            return 'REVERSE'
        return 'RAW %#010x' % a[0]


def mask_str(mask: int) -> str:
    dirs = [str(i) for i in range(1, 10) if mask >> i & 1]
    btns = [MASK_NAMES[b] for b in (10, 11, 12, 13) if mask >> b & 1]
    s = ''.join(dirs) + ('+' if dirs and btns else '') + ''.join(btns)
    if mask & 1 and not s:
        s = 'W'
    if mask >> 14 & 1:
        s += '_NOGUARD'
    return s or '.'


def mask_to_pad(mask: int) -> int:
    """Internal pad word produced by an INPUT mask (code at 0x236100.. in A10). 5 = neutral gives 0."""
    pad = 0
    for d, bits in PAD_DIR.items():
        if mask >> d & 1:
            pad |= bits
    for b, bits in PAD_BTN.items():
        if mask >> b & 1:
            pad |= bits
    return pad


def decode(words: List[int]) -> List[Instr]:
    """Tokenise one record exactly as the VM walks it (sequential decode from dword 0)."""
    out: List[Instr] = []
    pc, n = 0, len(words)
    while pc < n:
        w = words[pc]
        c, v = cls(w), w & 0xffff
        if c == C_ID:
            out.append(Instr(pc, 'ID', [w], 1)); pc += 1
        elif c == C_INPUT:
            out.append(Instr(pc, 'INPUT', [v, words[pc + 1] if pc + 1 < n else 0], 2)); pc += 2
        elif c == C_INFO and v == INFO_ATB:
            args = [words[pc + 1]]
            q = pc + 1
            while q + 1 < n and not (words[q + 1] & 0x40000):     # FUN_00234328: peek(next) & 0x40000
                q += 1
                args.append(words[q])
            out.append(Instr(pc, 'ATB', args, q - pc + 1)); pc = q + 1
        elif c == C_INFO and v == INFO_ATK:
            out.append(Instr(pc, 'ATK', words[pc + 1:pc + 5], 5)); pc += 5     # 5th fetch is a look-ahead: next token starts at pc+5
        elif c == C_INFO and v in (INFO_RESERVE_NOWAIT, INFO_RESERVE_WAIT):
            out.append(Instr(pc, 'RESERVE', [v], 1)); pc += 1
        elif c == C_OP and v == OP_START:
            out.append(Instr(pc, 'START', [], 1)); pc += 1
        elif c == C_OP and v == OP_IF:
            a = words[pc + 1:pc + 5]
            out.append(Instr(pc, 'IF', a, 5, pc + 4 + s32(a[3]) if len(a) == 4 else None)); pc += 5
        elif c == C_OP and v == OP_GOTO:
            a = words[pc + 1:pc + 2]
            out.append(Instr(pc, 'GOTO', a, 2, pc + 1 + s32(a[0]) if a else None)); pc += 2
        elif c == C_OP and v == OP_CALC:
            out.append(Instr(pc, 'CALC', words[pc + 1:pc + 5], 5)); pc += 5
        elif c == C_OP and v == OP_END:
            out.append(Instr(pc, 'END', [], 1)); pc += 1
        elif c == C_OP and v == OP_RAND:
            a = words[pc + 1:pc + 3]
            out.append(Instr(pc, 'RAND', a, 3, pc + 2 + s32(a[1]) if len(a) == 2 else None)); pc += 3
        elif c == C_OP and v == OP_REVERSE:
            out.append(Instr(pc, 'REVERSE', [], 1)); pc += 1
        else:
            out.append(Instr(pc, 'RAW', [w], 1)); pc += 1
    return out


def disasm(words: List[int], name: str = '', base: int = 0, ents: Optional[list] = None) -> str:
    ins = decode(words)
    targets = {i.target for i in ins if i.target is not None}
    lines = ['; record %s (%d dwords)' % (name, len(words))] if name else []
    for i in ins:
        lab = 'L%d:' % i.pc if i.pc in targets else ''
        t = i.text()
        if i.target is not None and i.target == i.pc + i.n - 1:
            t += '   ; offset 0 = falls through (operand dword is skipped as an unknown token)'
        if i.target is not None and not (0 <= i.target < len(words)) and ents is not None:
            t += '   ; leaves record: -> %s' % locate(ents, base + i.target)
        lines.append('%4d %-6s %s' % (i.pc, lab, t))
    return '\n'.join(lines)


# ----------------------------------------------------------------------------------------------------------------
# command file container (7 sections; section 1 name table, section 0 records) - see docs/formats/root-a1-data-tables.md

@dataclass
class CmdEntry:
    index: int
    name: str
    attr_type: int
    attr_sub: int
    value: int
    stance_id: int
    A: int
    C: int
    words: List[int]
    base: int = 0                # dword offset of the record inside section 0 (jumps may leave the record: the VM sees section 0 as one flat array)


def parse_cmdfile(d: bytes) -> Tuple[List[CmdEntry], List[bytes]]:
    n = struct.unpack_from('<I', d, 0)[0]
    off = struct.unpack_from('<%dI' % (n + 1), d, 4)
    secs = [d[off[i]:off[i + 1]] for i in range(n)]
    s0, s1 = secs[0], secs[1]
    cnt = struct.unpack_from('<I', s1, 0)[0]
    ents, prev = [], 0
    for i in range(cnt):
        e = s1[8 + 48 * i:8 + 48 * (i + 1)]
        name = e[:0x20].split(b'\0')[0].decode('latin1')
        nxt = struct.unpack_from('<H', e, 0x2e)[0] * 4
        end = nxt if i < cnt - 1 else len(s0)
        words = list(struct.unpack_from('<%dI' % ((end - prev) // 4), s0, prev))
        ents.append(CmdEntry(i, name, e[0x20], e[0x21], struct.unpack_from('<I', e, 0x24)[0], struct.unpack_from('<H', e, 0x28)[0], e[0x2a], e[0x2b], words, prev // 4))
        prev = end
    return ents, secs


def locate(ents: List[CmdEntry], absdw: int) -> str:
    """Describe an absolute section-0 dword index as 'name+pc'."""
    for e in ents:
        if e.base <= absdw < e.base + len(e.words):
            return '%s+%d' % (e.name, absdw - e.base)
    return 'out-of-section'


def selftest(dirpath: str) -> int:
    bad = 0
    total = 0
    raw_tokens = 0
    for fn in sorted(os.listdir(dirpath)):
        if not fn.endswith('.bin'):
            continue
        slot = int(fn[:4])
        if slot % 8 != 0:
            continue
        d = pathlib.Path(os.path.join(dirpath, fn)).read_bytes()
        try:
            ents, _ = parse_cmdfile(d)
        except Exception as ex:  # noqa
            print(fn, 'parse error', ex)
            bad += 1
            continue
        gstarts = set()
        for e in ents:
            for i in decode(e.words):
                gstarts.add(e.base + i.pc)
        gstarts.add(sum(len(e.words) for e in ents))
        for e in ents:
            total += 1
            ins = decode(e.words)
            # structural checks: first token ID, START second, every jump target (flat section-0 address) lands on an instruction boundary
            problems = []
            if ins[0].kind != 'ID' or ins[1].kind != 'START':
                problems.append('prefix')
            for i in ins:
                if i.kind == 'RAW' and i.args[0] != 0:   # zero dwords = alignment pad / offset-0 filler (VM logs ERROR COMMAND and skips them)
                    problems.append('raw@%d' % i.pc)
                    raw_tokens += 1
                zero_off = (i.kind in ('RAND', 'IF', 'GOTO') and i.target == i.pc + i.n - 1)   # offset 0: target is the operand itself -> executed as unknown token, then skipped = fall-through
                if i.target is not None and not zero_off and (e.base + i.target) not in gstarts:
                    problems.append('badjump@%d->%d' % (i.pc, i.target))
            if problems:
                bad += 1
                if bad <= 20:
                    print(fn, e.index, e.name, problems[:5])
    print('records %d, with problems %d, raw tokens %d' % (total, bad, raw_tokens))
    return 0 if not bad else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('file', nargs='?')
    ap.add_argument('--olk')
    ap.add_argument('--slot', type=int)
    ap.add_argument('--rec', type=int)
    ap.add_argument('--name')
    ap.add_argument('--raw', action='store_true')
    ap.add_argument('--selftest')
    a = ap.parse_args()
    if a.selftest:
        sys.exit(selftest(a.selftest))
    if a.olk:
        here = os.path.dirname(os.path.abspath(__file__))
        sys.path.insert(0, here)
        import olk
        with open(a.olk, 'rb') as f:
            archs = dict(olk.top_archives(f))
            c, doff, dsize, st, ents = olk.read_dir(f, archs[1])
            i, off, size, _ = ents[a.slot]
            f.seek(archs[1] + doff + off)
            d = f.read(size)
    else:
        d = pathlib.Path(a.file).read_bytes()
    ents, _ = parse_cmdfile(d)
    for e in ents:
        if a.rec is not None and e.index != a.rec:
            continue
        if a.name and a.name not in e.name:
            continue
        print('; #%d %s type=%#x sub=%#x value=%#x stance=%d A=%d C=%d' % (e.index, e.name, e.attr_type, e.attr_sub, e.value, e.stance_id, e.A, e.C))
        if a.raw:
            print(' '.join('%08x' % w for w in e.words))
        print(disasm(e.words, base=e.base, ents=ents))
        print()


if __name__ == '__main__':
    main()
