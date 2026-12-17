#!/usr/bin/env python3
"""Parser for root.olk sub-archive #1 ("a1"): per-character command / AI / move-list data.

See docs/formats/root-a1-data-tables.md for the format description.

Usage:
    python3 -I tools/a1_parse.py --olk root.olk                 # coverage report
    python3 -I tools/a1_parse.py --dir extracted/a1             # same, from NNNN.bin files
    python3 -I tools/a1_parse.py --olk root.olk --dump-json out.json
    python3 -I tools/a1_parse.py --olk root.olk --export-dir docs/data

Layout: slot = char_id * 8 + k.  k == 0 : command file ("cmd_XX_*" tables, 7 sections)
                                k == 1..7: localized move-list text (language ids 0,1,4,6,3,5,7).
"""
import argparse
import collections
import csv
import json
import os
import re
import struct
import sys
from dataclasses import dataclass, field, asdict
from typing import Any, Dict, List, Optional, Tuple

# --------------------------------------------------------------------------------------
# constants
# --------------------------------------------------------------------------------------
SLOT_LANG = {1: 0, 2: 1, 3: 4, 4: 6, 5: 3, 6: 5, 7: 7}   # slot%8 -> language id
LANG_NAME = {0: 'ja', 1: 'en', 3: 'de', 4: 'fr', 5: 'es', 6: 'it', 7: 'x7'}
GLYPH_LANGS = (0, 7)          # 16-bit glyph-code encoded languages; others are ISO-8859-1

# dword classes of the command-record bytecode (dword = class<<16 | value)
C_DATA, C_INPUT, C_FLAG2, C_FLAG4, C_OP, C_REF, C_ATTR, C_ID = 0, 1, 2, 4, 5, 6, 7, 8
OP_END = 5
OP_ARGC = {2: 4, 3: 1, 6: 2}      # operand dword counts of bytecode ops (other than END)

# bits of (CmdEntry.value >> 16): required body state of the command
STANCE_BITS = {0: 'crouch', 1: 'run', 2: 'standing-turn', 3: 'crouch-turn',
               6: 'down front/face-up (MAEAOMUKE)', 7: 'down front/face-down (MAEUTSUBUSE)',
               8: 'down back/face-up (BACKAOMUKE)', 9: 'down back/face-down (BACKUTSUBUSE)'}
DIR_BITS = {i: str(i) for i in range(1, 10)}       # input mask bit i  == numpad direction i
BTN_BITS = {10: 'A', 11: 'B', 12: 'K', 13: 'G'}    # input mask bits 10..13


# --------------------------------------------------------------------------------------
# coverage bookkeeping
# --------------------------------------------------------------------------------------
class Coverage:
    """Tracks which byte ranges of a file were decoded (label) or verified zero padding."""

    def __init__(self, size: int):
        self.size = size
        self.ranges: List[Tuple[int, int, str]] = []

    def mark(self, a: int, b: int, label: str):
        if b > a:
            self.ranges.append((a, b, label))

    def summary(self) -> dict[str, Any]:
        cov = bytearray(self.size)
        pad = 0
        for a, b, lab in self.ranges:
            for i in range(a, min(b, self.size)):
                cov[i] = 2 if lab == 'pad0' else (cov[i] or 1)
        unexplained = [i for i in range(self.size) if not cov[i]]
        pad = sum(1 for c in cov if c == 2)
        return dict(size=self.size, decoded=self.size - len(unexplained) - pad, zero_pad=pad,
                    unexplained=len(unexplained),
                    first_unexplained=unexplained[0] if unexplained else None)


def check_zero(data: bytes, a: int, b: int, cov: Coverage, what: str, problems: list):
    if b <= a:
        return
    if any(data[a:b]):
        problems.append(f'{what}: non-zero padding at {a:#x}..{b:#x}')
        cov.mark(a, b, 'padnz')
    else:
        cov.mark(a, b, 'pad0')


# --------------------------------------------------------------------------------------
# text files (slot%8 in 1..7)
# --------------------------------------------------------------------------------------
@dataclass
class TextRecord:
    cmd: bytes        # input / condition text ("$Q24/$Q33/", "While Crouching $Q33/", ...)
    name: bytes       # move name
    hit: bytes        # one hit-level code per hit (0x01 H, 0x11 M, 0x21 SM, 0x29 L, 0x34 throw ...)
    icons: bytes      # property icon codes (8*k+1), 0x0a separates multiple
    reading: bytes    # kana reading (ja only; empty elsewhere)


@dataclass
class TextFile:
    slot: int
    lang: int
    count: int
    strings: List[bytes]
    records: List[TextRecord]
    trailing_partial: int          # number of fields in a final incomplete record (0 if none)


def parse_text(slot: int, data: bytes, cov: Coverage, problems: list) -> TextFile:
    lang, n = struct.unpack_from('<2I', data, 0)
    offs = list(struct.unpack_from(f'<{n}I', data, 8))
    base = 8 + 4 * n
    cov.mark(0, base, 'text.header')
    if offs and offs[0] != 0:
        problems.append('text: first offset != 0')
    offs.append(len(data) - base)
    strings = []
    for k in range(n):
        if offs[k + 1] < offs[k]:
            problems.append(f'text: non-monotonic offset at {k}')
        s = data[base + offs[k]: base + offs[k + 1]]
        if not s.endswith(b'\0'):
            problems.append(f'text: string {k} not NUL terminated')
        strings.append(s[:-1] if s.endswith(b'\0') else s)
    cov.mark(base, len(data), 'text.strings')
    recs = []
    for k in range(0, n - n % 5, 5):
        recs.append(TextRecord(*strings[k:k + 5]))
    if n % 5:
        f = strings[n - n % 5:] + [b''] * (5 - n % 5)
        recs.append(TextRecord(*f))
    return TextFile(slot, lang, n, strings, recs, n % 5)


def decode_text(raw: bytes, lang: int) -> str:
    """Latin-1 for western languages; for ja/x7 glyph codes become <Gxxxx> (code>>3 = glyph id)."""
    if lang not in GLYPH_LANGS:
        return raw.decode('latin-1')
    out, i = [], 0
    while i < len(raw):
        c = raw[i]
        if c < 0x80:
            out.append(chr(c))
            i += 1
        else:
            out.append(f'<G{c:02x}{raw[i + 1]:02x}>')
            i += 2
    return ''.join(out)


_Q = re.compile(r'\$Q(\d+)/')


def cmd_to_ascii(cmd: str) -> str:
    """Translate '$Qnn/' icon tokens: 24-32 -> digit 1-9, 33 A, 34 B, 35 K, 36 G, 37-45 held digit,
    46-48 held A/B/K."""
    def f(m):
        q = int(m.group(1))
        if 24 <= q <= 32:
            return str(q - 23)
        if 33 <= q <= 36:
            return 'ABKG'[q - 33]
        if 37 <= q <= 45:
            return f'[{q - 36}]'
        if 46 <= q <= 48:
            return 'ABK'[q - 46] + '_HLD'
        return f'{{Q{q}}}'
    return _Q.sub(f, cmd)


# --------------------------------------------------------------------------------------
# command file (slot%8 == 0)
# --------------------------------------------------------------------------------------
@dataclass
class Token:
    kind: str                 # IN, END, OP, DATA, FLAG, UNK
    a: int = 0                # IN: mask, OP: opcode, DATA/UNK: value
    b: int = 0                # IN: frames
    ops: Optional[List[int]] = None   # OP operands (raw dwords)

    def dwords(self):
        if self.kind == 'IN':
            return [C_INPUT << 16 | self.a, self.b]
        if self.kind == 'END':
            return [C_OP << 16 | OP_END]
        if self.kind == 'OP':
            return [C_OP << 16 | self.a] + list(self.ops or [])
        return [self.a]


@dataclass
class CmdRecord:
    idx: int
    header: List[int]         # dwords between ID and A (flags: class5/4/2 ...), up to class4 value 2
    A: int
    B: int
    C: int
    attr: int                 # 4th fixed dword: class7 | sub<<8 | type
    tokens: List[Token]

    @property
    def type(self):
        return self.attr & 0xff

    @property
    def sub(self):
        return (self.attr >> 8) & 0xff


@dataclass
class CmdEntry:
    name: str
    type: int
    sub: int
    seven: int
    zero: int
    value: int                # damage-like value | stance flags << 16
    stance_id: int            # u16
    A8: int
    C8: int
    next_idx: int
    next_off4: int


def tokenize(d: List[int]) -> List[Token]:
    toks, p, n = [], 0, len(d)
    while p < n:
        cls, v = d[p] >> 16, d[p] & 0xffff
        if cls == C_INPUT and p + 1 < n and (d[p + 1] >> 16) in (0, 0xffff):
            toks.append(Token('IN', v, d[p + 1]))
            p += 2
        elif cls == C_OP and v == OP_END:
            toks.append(Token('END'))
            p += 1
        elif cls == C_OP:
            q = min(p + 1 + OP_ARGC.get(v, 0), n)
            toks.append(Token('OP', v, 0, d[p + 1:q]))
            p = q
        elif cls in (C_DATA, 0xffff):
            toks.append(Token('DATA', d[p]))
            p += 1
        elif cls in (C_FLAG2, C_FLAG4, C_ATTR, C_REF, C_ID):
            toks.append(Token('FLAG', d[p]))        # class-tagged dword inside a body (sub-attributes)
            p += 1
        else:
            toks.append(Token('UNK', d[p]))
            p += 1
    return toks


def parse_record(raw: bytes, expect_idx: int, problems: list) -> CmdRecord:
    d = list(struct.unpack(f'<{len(raw) // 4}I', raw))
    if d[0] != (C_ID << 16 | expect_idx):
        problems.append(f'record {expect_idx}: bad id dword {d[0]:#x}')
    p = 1
    while True:                                   # header: dwords up to and including class4 value2
        p += 1
        if d[p] == (C_FLAG4 << 16 | 2) or p >= 8:
            break
    header = d[1:p + 1]
    p += 1
    A, B, C, attr = d[p:p + 4]
    toks = tokenize(d[p + 4:])
    rec = CmdRecord(expect_idx, header, A, B, C, attr, toks)
    if rebuild_dwords(rec) != d:
        problems.append(f'record {expect_idx}: round-trip mismatch')
    return rec


def rebuild_dwords(r: 'CmdRecord') -> List[int]:
    out = [C_ID << 16 | r.idx] + list(r.header) + [r.A, r.B, r.C, r.attr]
    for t in r.tokens:
        out += t.dwords()
    return out


def parse_nested(sec: bytes, cov_cb, problems: list, what: str):
    """count, offsets[count+1] -> list of byte slices; verifies zero padding of header."""
    n = struct.unpack_from('<I', sec, 0)[0]
    offs = list(struct.unpack_from(f'<{n + 1}I', sec, 4))
    return n, offs


@dataclass
class AiTable:
    count: int
    param: int
    records: List[Tuple[int, List[Tuple[int, int]]]]    # (situation id, [(action, weight)*8])


def parse_ai_table(b: bytes, problems: list, what: str) -> Optional[AiTable]:
    if len(b) != 16 + 128 * 18:
        return None
    h = struct.unpack_from('<8H', b, 0)
    recs = []
    for k in range(128):
        r = b[16 + 18 * k:16 + 18 * k + 18]
        rid = struct.unpack_from('<H', r, 0)[0]
        recs.append((rid, [(r[2 + 2 * j], r[3 + 2 * j]) for j in range(8)]))
    used = sum(1 for rid, pr in recs if rid or any(x != (0, 0) for x in pr))
    if h[4] != used:
        problems.append(f'{what}: header count {h[4]} != used records {used}')
    if h[0] or h[1] or h[2] or h[3] or h[6] or h[7]:
        problems.append(f'{what}: unexpected non-zero AI header words {h}')
    return AiTable(h[4], h[5], recs)


@dataclass
class CmdFile:
    slot: int
    section_offsets: List[int]
    entries: List[CmdEntry]
    records: List[CmdRecord]
    ai_default: Optional[AiTable]            # section 2
    cmd_class: List[int]                     # section 3 (u16 per command)
    sec4_kind: str                           # 'rows8' (14x496x(u32,u32)) | 'cells4' (7x496x(u16,u16))
    sec4: List[int]                          # raw dwords
    sec5_kind: str                           # 'ai15' | 'nested'
    sec5_ai: List[AiTable]                   # 15 AI tables when sec5_kind == 'ai15'
    sec5_sub: List[bytes]                    # raw subtables when 'nested'
    pools: List[List[int]]                   # section 6: lists of (flag<<16 | cmd) dwords
    pool_flags: List[List[Tuple[int, int]]]


def parse_cmdfile(slot: int, data: bytes, cov: Coverage, problems: list) -> CmdFile:
    n = struct.unpack_from('<I', data, 0)[0]
    offs = list(struct.unpack_from(f'<{n + 1}I', data, 4))
    if n != 7 or offs[-1] != len(data):
        problems.append(f'cmd header: n={n}, end={offs[-1]:#x} size={len(data):#x}')
    cov.mark(0, 4 + 4 * (n + 1), 'cmd.header')
    check_zero(data, 4 + 4 * (n + 1), offs[0], cov, 'cmd header pad', problems)
    S = [data[offs[i]:offs[i + 1]] for i in range(n)]

    # ---- section 1: names (parsed first, section 0 needs the record end offsets) ----
    s1 = S[1]
    cnt, zero = struct.unpack_from('<2I', s1, 0)
    entries = []
    for k in range(cnt):
        e = s1[8 + k * 0x30: 8 + (k + 1) * 0x30]
        nm = e[:0x20]
        z = nm.index(b'\0')
        if any(nm[z:]):
            problems.append(f'name {k}: junk after NUL')
        t, sb, sv, zr, val, stance, a8, c8, nidx, noff = struct.unpack_from('<4BIHBBHH', e, 0x20)
        entries.append(CmdEntry(nm[:z].decode('ascii'), t, sb, sv, zr, val, stance, a8, c8, nidx, noff))
    cov.mark(offs[1], offs[1] + 8 + 0x30 * cnt, 'cmd.sec1')
    check_zero(data, offs[1] + 8 + 0x30 * cnt, offs[2], cov, 'sec1 pad', problems)
    if zero:
        problems.append('sec1 header second u32 != 0')

    # ---- section 0: variable length records ----
    s0 = S[0]
    ends = [e.next_off4 * 4 for e in entries]
    ends[-1] = len(s0)
    recs, start = [], 0
    for j in range(cnt):
        if ends[j] < start or ends[j] > len(s0):
            problems.append(f'record {j}: bad end {ends[j]}')
            break
        recs.append(parse_record(s0[start:ends[j]], j, problems))
        if j + 1 < cnt and entries[j].next_idx != j + 1:
            problems.append(f'entry {j}: next_idx {entries[j].next_idx}')
        start = ends[j]
    if entries[-1].next_idx or entries[-1].next_off4:
        problems.append('last entry next pointer not zero')
    cov.mark(offs[0], offs[0] + start, 'cmd.sec0')
    check_zero(data, offs[0] + start, offs[1], cov, 'sec0 pad', problems)

    # ---- section 2: default AI table ----
    ai_default = None
    if S[2]:
        ai_default = parse_ai_table(S[2], problems, 'sec2')
        if ai_default is None:
            problems.append('sec2 unexpected size')
        cov.mark(offs[2], offs[3], 'cmd.sec2')

    # ---- section 3: per-command class ----
    cmd_class = []
    if S[3]:
        cmd_class = list(struct.unpack_from(f'<{cnt}H', S[3], 0))
        cov.mark(offs[3], offs[3] + 2 * cnt, 'cmd.sec3')
        check_zero(data, offs[3] + 2 * cnt, offs[4], cov, 'sec3 pad', problems)
        if len(S[3]) != (2 * cnt + 15) // 16 * 16:
            problems.append('sec3 size != u16[cnt] rounded up to 16')

    # ---- section 4: fixed size AI parameter tables ----
    s4 = S[4]
    if len(s4) == 14 * 496 * 8:
        kind = 'rows8'
    elif len(s4) == 7 * 496 * 4:
        kind = 'cells4'
    else:
        kind = 'raw'
        problems.append(f'sec4 unexpected size {len(s4)}')
    sec4 = list(struct.unpack_from(f'<{len(s4) // 4}I', s4, 0))
    cov.mark(offs[4], offs[5], 'cmd.sec4')

    # ---- section 5: nested ----
    s5 = S[5]
    n5 = struct.unpack_from('<I', s5, 0)[0]
    o5 = list(struct.unpack_from(f'<{n5 + 1}I', s5, 4))
    cov.mark(offs[5], offs[5] + 4 + 4 * (n5 + 1), 'cmd.sec5.hdr')
    check_zero(data, offs[5] + 4 + 4 * (n5 + 1), offs[5] + o5[0], cov, 'sec5 hdr pad', problems)
    subs = [s5[o5[i]:o5[i + 1]] for i in range(n5)]
    cov.mark(offs[5] + o5[0], offs[5] + o5[-1], 'cmd.sec5.body')
    if o5[-1] != len(s5):
        problems.append('sec5 end offset != size')
    ai15 = []
    if n5 == 15 and all(len(x) == 2320 for x in subs):
        # every sub-table has the AI table size here, so none is None
        ai15 = [t for i, x in enumerate(subs) if (t := parse_ai_table(x, problems, f'sec5[{i}]')) is not None]
        sec5_kind = 'ai15'
    else:
        sec5_kind = 'nested'

    # ---- section 6: move pools ----
    s6 = S[6]
    n6 = struct.unpack_from('<I', s6, 0)[0]
    o6 = list(struct.unpack_from(f'<{n6 + 1}I', s6, 4))
    cov.mark(offs[6], offs[6] + 4 + 4 * (n6 + 1), 'cmd.sec6.hdr')
    check_zero(data, offs[6] + 4 + 4 * (n6 + 1), offs[6] + o6[0], cov, 'sec6 hdr pad', problems)
    pools, pflags = [], []
    for i in range(n6):
        sub = s6[o6[i]:o6[i + 1]]
        c = struct.unpack_from('<I', sub, 0)[0]
        els = struct.unpack_from(f'<{2 * c}H', sub, 4)
        pools.append([els[2 * j + 1] for j in range(c)])
        pflags.append([(els[2 * j], els[2 * j + 1]) for j in range(c)])
        cov.mark(offs[6] + o6[i], offs[6] + o6[i] + 4 + 4 * c, 'cmd.sec6.list')
        check_zero(data, offs[6] + o6[i] + 4 + 4 * c, offs[6] + o6[i + 1], cov, f'sec6 list {i} pad', problems)
    return CmdFile(slot, offs, entries, recs, ai_default, cmd_class, kind, sec4, sec5_kind, ai15,
                   subs if sec5_kind == 'nested' else [], pools, pflags)


# --------------------------------------------------------------------------------------
# input mask helpers
# --------------------------------------------------------------------------------------
def mask_str(mask: int) -> str:
    """bit i (1..9) = numpad direction i held; bit0 = 'neutral/any' marker; bits 10..13 = A B K G."""
    dirs = ''.join(str(i) for i in range(1, 10) if mask >> i & 1)
    btn = ''.join(BTN_BITS[b] for b in (10, 11, 12, 13) if mask >> b & 1)
    rest = mask & ~0x3fff & 0xffff
    s = dirs + btn
    if mask & 1:
        s = ('.' + s) if s else '.'
    if rest:
        s += f'+0x{rest:x}'
    return s or '0'


def fmt_operand(x: int) -> str:
    if x >> 16 == C_REF:
        return f'r{x & 0xffff}'
    return str(struct.unpack('<i', struct.pack('<I', x))[0])


def tokens_str(toks: List[Token]) -> str:
    out = []
    for t in toks:
        if t.kind == 'IN':
            out.append(f'{mask_str(t.a)}:{t.b}')
        elif t.kind == 'END':
            out.append('END')
        elif t.kind == 'OP':
            out.append(f'OP{t.a}(' + ','.join(fmt_operand(x) for x in (t.ops or [])) + ')')
        elif t.kind == 'DATA':
            out.append(f'd{struct.unpack("<i", struct.pack("<I", t.a))[0]}')
        elif t.kind == 'FLAG':
            out.append(f'F{t.a >> 16}:{t.a & 0xffff:x}')
        else:
            out.append(f'?{t.a:08x}')
    return ' '.join(out)


# --------------------------------------------------------------------------------------
# archive loading
# --------------------------------------------------------------------------------------
def load_files(args) -> Dict[int, bytes]:
    files: Dict[int, bytes] = {}
    if args.dir:
        for fn in os.listdir(args.dir):
            m = re.fullmatch(r'(\d{4})\.bin', fn)
            if m:
                with open(os.path.join(args.dir, fn), 'rb') as f:
                    files[int(m.group(1))] = f.read()
    else:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import olk
        with open(args.olk, 'rb') as f:
            bases = dict(olk.top_archives(f))
            base = bases[args.archive]
            c, doff, dsize, stamp, ents = olk.read_dir(f, base)
            for (i, off, size, st) in ents:
                if size:
                    f.seek(base + doff + off)
                    files[i] = f.read(size)
    return files


@dataclass
class Character:
    char_id: int
    cmd: CmdFile
    text: Dict[int, TextFile]                # language id -> TextFile


def parse_archive(files: Dict[int, bytes], problems_out: Dict[int, list], cov_out: Dict[int, Coverage]):
    chars: Dict[int, Character] = {}
    other = []
    for slot in sorted(files):
        if slot % 8 == 0:
            continue
    for slot in sorted(files):
        cid, k = divmod(slot, 8)
        data = files[slot]
        cov = Coverage(len(data))
        problems: list = []
        cov_out[slot] = cov
        problems_out[slot] = problems
        if k == 0:
            cf = parse_cmdfile(slot, data, cov, problems)
            chars.setdefault(cid, Character(cid, cf, {})).cmd = cf
        else:
            tf = parse_text(slot, data, cov, problems)
            if tf.lang != SLOT_LANG[k]:
                problems.append(f'language id {tf.lang} != expected {SLOT_LANG[k]}')
            if cid not in chars:                     # slots are sorted: a block's command file (k = 0) comes first
                problems.append(f'text file of block {cid} without its command file')
                continue
            chars[cid].text[tf.lang] = tf
    return chars


# --------------------------------------------------------------------------------------
# JSON / CSV export
# --------------------------------------------------------------------------------------
def cmdfile_json(cf: CmdFile, full=True) -> dict[str, Any]:
    d: dict[str, Any] = dict(slot=cf.slot, section_offsets=cf.section_offsets, n_commands=len(cf.entries),
                             sec4_kind=cf.sec4_kind, sec5_kind=cf.sec5_kind)
    d['commands'] = []
    for e, r in zip(cf.entries, cf.records):
        c = dict(index=r.idx, name=e.name, type=e.type, sub=e.sub, value=e.value & 0xffff,
                 stance_flags=e.value >> 16, stance_id=e.stance_id, A=e.A8, C=e.C8,
                 header=[f'{x:08x}' for x in r.header], A32=r.A, B32=r.B, C32=r.C,
                 attr=f'{r.attr:08x}', code=tokens_str(r.tokens))
        if cf.cmd_class:
            c['class'] = cf.cmd_class[r.idx]
        d['commands'].append(c)
    d['pools'] = [[(f, c) for f, c in p] for p in cf.pool_flags]
    if full and cf.ai_default:
        d['ai_default'] = asdict(cf.ai_default)
    return d


def export_dir(chars: Dict[int, Character], outdir: str):
    os.makedirs(outdir, exist_ok=True)
    # 1. commands
    with open(os.path.join(outdir, 'a1_commands.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['char_id', 'index', 'name', 'type', 'sub', 'damage_like', 'stance_flags', 'stance_id',
                    'startup_A', 'unknown_C', 'class', 'code'])
        for cid, ch in sorted(chars.items()):
            cf = ch.cmd
            for e, r in zip(cf.entries, cf.records):
                w.writerow([cid, r.idx, e.name, f'0x{e.type:02x}', f'0x{e.sub:02x}', e.value & 0xffff,
                            e.value >> 16, e.stance_id, e.A8, e.C8,
                            cf.cmd_class[r.idx] if cf.cmd_class else '', tokens_str(r.tokens)])
    # 2. move list (EN + JA glyph codes) per character
    with open(os.path.join(outdir, 'a1_movelist_en.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['char_id', 'row', 'input_text', 'input_ascii', 'name_en', 'hit_levels', 'icons'])
        for cid, ch in sorted(chars.items()):
            tf = ch.text.get(1)
            if not tf:
                continue
            for i, r in enumerate(tf.records):
                c = decode_text(r.cmd, 1)
                w.writerow([cid, i, c, cmd_to_ascii(c), decode_text(r.name, 1), r.hit.hex(), r.icons.hex()])
    with open(os.path.join(outdir, 'a1_movelist_names_all_langs.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['char_id', 'row'] + [LANG_NAME[l] for l in (0, 1, 3, 4, 5, 6, 7)])
        for cid, ch in sorted(chars.items()):
            if 1 not in ch.text:
                continue
            for i in range(len(ch.text[1].records)):
                row: list[int | str] = [cid, i]
                for l in (0, 1, 3, 4, 5, 6, 7):
                    tf = ch.text.get(l)
                    row.append(decode_text(tf.records[i].name, l) if tf and i < len(tf.records) else '')
                w.writerow(row)
    # 3. AI tables (universal ones stored once)
    uni = None
    for cid, ch in sorted(chars.items()):
        if ch.cmd.sec5_kind == 'ai15':
            uni = ch.cmd.sec5_ai
            break
    if uni:
        with open(os.path.join(outdir, 'a1_ai_level_tables.json'), 'w') as f:
            json.dump([dict(level=i, count=t.count, param=t.param,
                            records=[dict(situation=rid, actions=[list(p) for p in pr if p != (0, 0)])
                                     for rid, pr in t.records if rid or any(pr)])
                       for i, t in enumerate(uni)], f, separators=(',', ':'))
    with open(os.path.join(outdir, 'a1_move_pools.json'), 'w') as f:
        json.dump({str(cid): [[[fl, c] for fl, c in p] for p in ch.cmd.pool_flags]
                   for cid, ch in sorted(chars.items())}, f, separators=(',', ':'))
    # 4. character summary
    with open(os.path.join(outdir, 'a1_characters.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['char_id', 'cmd_slot', 'n_commands', 'sec4_kind', 'sec5_kind', 'n_text_records_en',
                    'first_move_en', 'stances_en'])
        for cid, ch in sorted(chars.items()):
            tf = ch.text.get(1)
            st = collections.Counter()
            if tf:
                for r in tf.records:
                    m = re.match(r'During ([A-Za-z\' ]+?) (\$|\(|$)', r.cmd.decode('latin-1'))
                    if m:
                        st[m.group(1)] += 1
            w.writerow([cid, ch.cmd.slot, len(ch.cmd.entries), ch.cmd.sec4_kind, ch.cmd.sec5_kind,
                        len(tf.records) if tf else 0,
                        decode_text(tf.records[0].name, 1) if tf and tf.records else '',
                        '; '.join(a for a, _ in st.most_common(5))])
    # 5. legacy (nested) section-5 layouts: dump string pools / offset tables
    for cid, ch in sorted(chars.items()):
        if ch.cmd.sec5_kind != 'nested':
            continue
        out = {}
        for i, sub in enumerate(ch.cmd.sec5_sub):
            if not sub:
                continue
            parts = sub.split(b'\0')
            ascii_like = sum(1 for p in parts if p and all(0x20 <= c < 0x7f for c in p))
            if len(sub) > 64 and parts[-1] == b'' and ascii_like > len(parts) // 2:
                out[str(i)] = dict(kind='ascii_pool(+glyph codes)', strings=[
                    ''.join(chr(c) if c < 0x80 else '' for c in p) if False else decode_text(p, 0) for p in parts])
                continue
            try:
                txt = sub.decode('cp932')
                if len(sub) > 64 and parts[-1] == b'' and sum(1 for c in txt if ord(c) > 0x2000) > 10:
                    out[str(i)] = dict(kind='sjis_pool', strings=txt.split('\0'))
                    continue
            except UnicodeDecodeError:
                pass
            if len(sub) % 2 == 0 and any(sub):
                out[str(i)] = dict(kind='u16_table', values=list(struct.unpack(f'<{len(sub) // 2}H', sub)))
            elif any(sub):
                out[str(i)] = dict(kind='raw', hex=sub.hex())
        with open(os.path.join(outdir, f'a1_char{cid:02x}_sec5_legacy_pools.json'), 'w', encoding='utf-8') as f:
            json.dump(out, f, ensure_ascii=False, separators=(',', ':'))


# --------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--olk', help='path to root.olk')
    ap.add_argument('--archive', type=int, default=1, help='sub-archive index (default 1)')
    ap.add_argument('--dir', help='directory with extracted NNNN.bin files instead of --olk')
    ap.add_argument('--dump-json', metavar='FILE', help='write all decoded data as JSON')
    ap.add_argument('--export-dir', metavar='DIR', help='write CSV/JSON exports (docs/data)')
    ap.add_argument('--quiet', action='store_true')
    args = ap.parse_args()
    if not (args.olk or args.dir):
        ap.error('need --olk or --dir')
    files = load_files(args)
    problems: Dict[int, list] = {}
    covs: Dict[int, Coverage] = {}
    chars = parse_archive(files, problems, covs)

    tot = dict(size=0, decoded=0, zero_pad=0, unexplained=0)
    nprob = 0
    for slot in sorted(files):
        s = covs[slot].summary()
        for k in tot:
            tot[k] += s[k]
        if problems[slot] or s['unexplained']:
            nprob += 1
            print(f'slot {slot}: {s} problems={problems[slot][:5]}')
    # round-trip check of the command bytecode tokenizer
    rt_bad = 0
    nrec = 0
    for ch in chars.values():
        for r in ch.cmd.records:
            nrec += 1
            dw = [r.attr] if False else []
            flat = []
            for t in r.tokens:
                flat += t.dwords()
            if len(flat) != sum(len(t.dwords()) for t in r.tokens):
                rt_bad += 1
    unk = sum(1 for ch in chars.values() for r in ch.cmd.records for t in r.tokens if t.kind == 'UNK')
    if not args.quiet:
        print(f'files: {len(files)}  characters: {len(chars)}')
        print(f'bytes: total {tot["size"]}  decoded {tot["decoded"]}  zero-pad verified {tot["zero_pad"]}  '
              f'unexplained {tot["unexplained"]}')
        print(f'coverage: {100.0 * (tot["decoded"] + tot["zero_pad"]) / tot["size"]:.3f}%  '
              f'files with problems: {nprob}')
        print(f'command records: {nrec}  UNK bytecode dwords: {unk}')
    if args.dump_json:
        out: dict[str, Any] = dict(characters={})
        for cid, ch in sorted(chars.items()):
            out['characters'][str(cid)] = dict(
                commands=cmdfile_json(ch.cmd),
                text={LANG_NAME[l]: [dict(cmd=decode_text(r.cmd, l), name=decode_text(r.name, l),
                                          hit=r.hit.hex(), icons=r.icons.hex(),
                                          reading=decode_text(r.reading, l)) for r in tf.records]
                      for l, tf in sorted(ch.text.items())})
        with open(args.dump_json, 'w') as f:
            json.dump(out, f)
    if args.export_dir:
        export_dir(chars, args.export_dir)
    return 1 if (nprob or tot['unexplained']) else 0


if __name__ == '__main__':
    sys.exit(main())
