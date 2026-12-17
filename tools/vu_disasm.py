#!/usr/bin/env python3
"""VU micro-program disassembler (PS2 VU0 / VU1 micro mode) and the VIF MPG uploads that carry the programs.

    python3 -I tools/vu_disasm.py mpg <ee image> <addr hex> [base hex]   # list the MPG uploads of a VIF stream at addr
    python3 -I tools/vu_disasm.py dis <ee image> <addr hex> [from [to]]  # disassemble the micro memory the uploads build

The EE image is loaded at 0x100000 (`work/ghidra/a10/sc3game_A10.bin`).  The A10 stage / model pipeline is the stream at
0x38ca90 (set A, flag 0x40000) and 0x38ef90 (set B), docs/05-rendering-audio-ui.md 2; a draw's program is the flag word of
the VU1 program tables (FUN_00109b88), entry = (flags & 0xffff) >> 3 (FUN_0010a008).

An instruction is 64 bits, the lower instruction in the low word, the upper in the high word.  Upper: bits 31..27 = I E M D T,
24..21 dest xyzw, 20..16 ft, 15..11 fs, 10..6 fd, 5..0 opcode (0x3c..0x3f: bits 10..6 extend it).  With I the lower word is a
float loaded into the I register.  Lower: bits 31..25 opcode (0x40: bits 5..0, 0x3c..0x3f extended by bits 10..6), dest /
ft / fs / fd as above, imm11 = bits 10..0 (branch offsets in instructions, LQ / SQ / ILW / ISW in quadwords), imm15 of
IADDIU / ISUBIU = bits 24..21 << 11 | imm11, imm5 of IADDI = bits 10..6, fsf / ftf (DIV, SQRT, RSQRT, MR32 ...) = bits 22..21 /
24..23.
"""
import struct
import sys

VIF_MPG = 0x4A
VIF_NOP = 0x00
EE_BASE = 0x100000
BC = 'xyzw'

UPPER = {}
for i, n in enumerate(('add', 'sub', 'madd', 'msub', 'max', 'mini', 'mul')):
    for b in range(4):
        UPPER[4 * i + b] = (n + BC[b], 'bc')
UPPER.update({0x1c: ('mulq', 'q'), 0x1d: ('maxi', 'i'), 0x1e: ('muli', 'i'), 0x1f: ('minii', 'i'), 0x20: ('addq', 'q'),
              0x21: ('maddq', 'q'), 0x22: ('addi', 'i'), 0x23: ('maddi', 'i'), 0x24: ('subq', 'q'), 0x25: ('msubq', 'q'),
              0x26: ('subi', 'i'), 0x27: ('msubi', 'i'), 0x28: ('add', '3'), 0x29: ('madd', '3'), 0x2a: ('mul', '3'),
              0x2b: ('max', '3'), 0x2c: ('sub', '3'), 0x2d: ('msub', '3'), 0x2e: ('opmsub', '3'), 0x2f: ('mini', '3')})
UPPER_X = {}
for i, n in enumerate(('adda', 'suba', 'madda', 'msuba')):
    for b in range(4):
        UPPER_X[4 * i + b] = (n + BC[b], 'abc')
for b in range(4):
    UPPER_X[0x18 + b] = ('mula' + BC[b], 'abc')
UPPER_X.update({0x10: ('itof0', '2'), 0x11: ('itof4', '2'), 0x12: ('itof12', '2'), 0x13: ('itof15', '2'),
                0x14: ('ftoi0', '2'), 0x15: ('ftoi4', '2'), 0x16: ('ftoi12', '2'), 0x17: ('ftoi15', '2'),
                0x1c: ('mulaq', 'aq'), 0x1d: ('abs', '2'), 0x1e: ('mulai', 'ai'), 0x1f: ('clipw', 'clip'),
                0x20: ('addaq', 'aq'), 0x21: ('maddaq', 'aq'), 0x22: ('addai', 'ai'), 0x23: ('maddai', 'ai'),
                0x24: ('subaq', 'aq'), 0x25: ('msubaq', 'aq'), 0x26: ('subai', 'ai'), 0x27: ('msubai', 'ai'),
                0x28: ('adda', 'a'), 0x29: ('madda', 'a'), 0x2a: ('mula', 'a'), 0x2c: ('suba', 'a'), 0x2d: ('msuba', 'a'),
                0x2e: ('opmula', 'a'), 0x2f: ('nop', '')})

LOWER = {0x00: ('lq', 'lq'), 0x01: ('sq', 'sq'), 0x04: ('ilw', 'ilw'), 0x05: ('isw', 'ilw'), 0x08: ('iaddiu', 'i15'),
         0x09: ('isubiu', 'i15'), 0x10: ('fceq', 'i24'), 0x11: ('fcset', 'i24'), 0x12: ('fcand', 'i24'), 0x13: ('fcor', 'i24'),
         0x14: ('fseq', 'i12'), 0x15: ('fsset', 'i12'), 0x16: ('fsand', 'i12'), 0x17: ('fsor', 'i12'), 0x18: ('fmeq', 'fm'),
         0x1a: ('fmand', 'fm'), 0x1b: ('fmor', 'fm'), 0x1c: ('fcget', 'it'), 0x20: ('b', 'b'), 0x21: ('bal', 'bal'),
         0x24: ('jr', 'jr'), 0x25: ('jalr', 'jalr'), 0x28: ('ibeq', 'b2'), 0x29: ('ibne', 'b2'), 0x2c: ('ibltz', 'b1'),
         0x2d: ('ibgtz', 'b1'), 0x2e: ('iblez', 'b1'), 0x2f: ('ibgez', 'b1')}
LOWER_OP = {0x30: ('iadd', 'i3'), 0x31: ('isub', 'i3'), 0x32: ('iaddi', 'i5'), 0x34: ('iand', 'i3'), 0x35: ('ior', 'i3')}
LOWER_X = {0x30: ('move', 'f2'), 0x31: ('mr32', 'f2'), 0x34: ('lqi', 'lqi'), 0x35: ('sqi', 'sqi'), 0x36: ('lqd', 'lqd'),
           0x37: ('sqd', 'sqd'), 0x38: ('div', 'div'), 0x39: ('sqrt', 'sqrt'), 0x3a: ('rsqrt', 'div'), 0x3b: ('waitq', ''),
           0x3c: ('mtir', 'mtir'), 0x3d: ('mfir', 'mfir'), 0x3e: ('ilwr', 'ilwr'), 0x3f: ('iswr', 'ilwr'),
           0x40: ('rnext', 'rf'), 0x41: ('rget', 'rf'), 0x42: ('rinit', 'rfs'), 0x43: ('rxor', 'rfs'), 0x64: ('mfp', 'rf'),
           0x68: ('xtop', 'it'), 0x69: ('xitop', 'it'), 0x6c: ('xgkick', 'is'), 0x70: ('esadd', 'e'), 0x71: ('ersadd', 'e'),
           0x72: ('eleng', 'e'), 0x73: ('erleng', 'e'), 0x74: ('eatanxy', 'e'), 0x75: ('eatanxz', 'e'), 0x76: ('esum', 'e'),
           0x78: ('esqrt', 'ef'), 0x79: ('ersqrt', 'ef'), 0x7a: ('ercpr', 'ef'), 0x7b: ('waitp', ''), 0x7c: ('esin', 'ef'),
           0x7d: ('eatan', 'ef'), 0x7e: ('eexp', 'ef')}


def _dest(w):
    return ''.join(c for c, bit in zip('xyzw', (8, 4, 2, 1)) if (w >> 21) & bit)


def _s11(w):
    v = w & 0x7FF
    return v - 0x800 if v & 0x400 else v


def upper(w):
    """Upper instruction word -> text (flags I E M D T as a prefix)."""
    flags = ''.join(c for c, b in zip('iemdt', (31, 30, 29, 28, 27)) if w >> b & 1)
    op = w & 0x3F
    ft, fs, fd, d = (w >> 16) & 31, (w >> 11) & 31, (w >> 6) & 31, _dest(w)
    if op >= 0x3C:
        name, form = UPPER_X.get(((w >> 6) & 31) << 2 | (op & 3), ('?u%08x' % w, ''))
    else:
        name, form = UPPER.get(op, ('?u%08x' % w, ''))
    args = {'bc': 'vf%02d%s, vf%02d%s, vf%02d%s' % (fd, d, fs, d, ft, name[-1]),
            '3': 'vf%02d%s, vf%02d%s, vf%02d%s' % (fd, d, fs, d, ft, d),
            'q': 'vf%02d%s, vf%02d%s, q' % (fd, d, fs, d), 'i': 'vf%02d%s, vf%02d%s, i' % (fd, d, fs, d),
            'abc': 'acc%s, vf%02d%s, vf%02d%s' % (d, fs, d, ft, name[-1]), 'a': 'acc%s, vf%02d%s, vf%02d%s' % (d, fs, d, ft, d),
            'aq': 'acc%s, vf%02d%s, q' % (d, fs, d), 'ai': 'acc%s, vf%02d%s, i' % (d, fs, d),
            '2': 'vf%02d%s, vf%02d%s' % (ft, d, fs, d), 'clip': 'vf%02dxyz, vf%02dw' % (fs, ft), '': ''}[form]
    if name in ('opmsub',):
        args = 'vf%02dxyz, vf%02dxyz, vf%02dxyz' % (fd, fs, ft)
    if name == 'opmula':
        args = 'accxyz, vf%02dxyz, vf%02dxyz' % (fs, ft)
    return ('[%s] ' % flags if flags else '') + (name + '.' + d if d and form not in ('', 'clip') else name) + (' ' + args if args else '')


def lower(w, pc):
    """Lower instruction word at instruction index pc -> text (branch targets as absolute instruction indices)."""
    op = w >> 25
    it, is_, d = (w >> 16) & 31, (w >> 11) & 31, _dest(w)
    fsf, ftf = 'xyzw'[(w >> 21) & 3], 'xyzw'[(w >> 23) & 3]
    if op == 0x40:
        sub = w & 0x3F
        if sub >= 0x3C:
            name, form = LOWER_X.get(((w >> 6) & 31) << 2 | (sub & 3), ('?l%08x' % w, ''))
        else:
            name, form = LOWER_OP.get(sub, ('?l%08x' % w, ''))
    else:
        name, form = LOWER.get(op, ('?l%08x' % w, ''))
    id_ = (w >> 6) & 31
    tgt = pc + 1 + _s11(w)
    a = {'lq': 'vf%02d%s, %d(vi%02d)' % (it, d, _s11(w), is_), 'sq': 'vf%02d%s, %d(vi%02d)' % (is_, d, _s11(w), it),
         'ilw': 'vi%02d, %d(vi%02d)%s' % (it, _s11(w), is_, d), 'i15': 'vi%02d, vi%02d, 0x%x' % (it, is_, ((w >> 21) & 15) << 11 | (w & 0x7FF)),
         'i24': '0x%06x' % (w & 0xFFFFFF), 'i12': 'vi%02d, 0x%03x' % (it, ((w >> 21) & 1) << 11 | (w & 0x7FF)),
         'fm': 'vi%02d, vi%02d' % (it, is_), 'it': 'vi%02d' % it, 'is': 'vi%02d' % is_, 'b': '%d' % tgt,
         'bal': 'vi%02d, %d' % (it, tgt), 'jr': 'vi%02d' % is_, 'jalr': 'vi%02d, vi%02d' % (it, is_),
         'b2': 'vi%02d, vi%02d, %d' % (it, is_, tgt), 'b1': 'vi%02d, %d' % (is_, tgt),
         'i3': 'vi%02d, vi%02d, vi%02d' % (id_, is_, it), 'i5': 'vi%02d, vi%02d, %d' % (it, is_, id_ - 32 if id_ & 16 else id_),
         'f2': 'vf%02d%s, vf%02d%s' % (it, d, is_, d), 'lqi': 'vf%02d%s, (vi%02d++)' % (it, d, is_),
         'sqi': 'vf%02d%s, (vi%02d++)' % (is_, d, it), 'lqd': 'vf%02d%s, (--vi%02d)' % (it, d, is_),
         'sqd': 'vf%02d%s, (--vi%02d)' % (is_, d, it), 'div': 'q, vf%02d%s, vf%02d%s' % (is_, fsf, it, ftf),
         'sqrt': 'q, vf%02d%s' % (it, ftf), 'mtir': 'vi%02d, vf%02d%s' % (it, is_, fsf), 'mfir': 'vf%02d%s, vi%02d' % (it, d, is_),
         'ilwr': 'vi%02d, (vi%02d)%s' % (it, is_, d), 'rf': 'vf%02d%s, r' % (it, d), 'rfs': 'r, vf%02d%s' % (is_, fsf),
         'e': 'p, vf%02d' % is_, 'ef': 'p, vf%02d%s' % (is_, fsf), '': ''}[form]
    return name + ('.' + d if d and form in ('lq', 'sq', 'f2', 'lqi', 'sqi', 'lqd', 'sqd', 'rf') else '') + (' ' + a if a else '')


def mpg_uploads(img, addr, base=EE_BASE, limit=64):
    """VIF codes from `addr` of the EE image: -> [(vu address in instructions, [64-bit words])] of its MPG commands, up to the
    first code that is neither MPG nor NOP or an MPG that starts over at a lower address (the next program set follows set A
    after NOP padding)."""
    p = addr - base
    out = []
    for _ in range(limit):
        code = struct.unpack_from('<I', img, p)[0]
        cmd = code >> 24 & 0x7F
        if cmd == VIF_NOP:
            p += 4
            continue
        if cmd != VIF_MPG:
            break
        n = (code >> 16 & 0xFF) or 256
        if out and (code & 0xFFFF) <= out[-1][0]:
            break
        out.append((code & 0xFFFF, list(struct.unpack_from('<%dQ' % n, img, p + 4 + (4 if (p + 4) % 8 else 0)))))
        p += 4 + (4 if (p + 4) % 8 else 0) + 8 * n
    return out


def micro_memory(uploads, size=2048):
    """The micro memory the uploads build: list of 64-bit words (None where nothing was uploaded)."""
    mem = [None] * size
    for at, words in uploads:
        mem[at:at + len(words)] = words
    return mem


def disasm(mem, start=0, end=None):
    """-> lines 'index: upper ; lower' (the lower word printed as a float after the I bit)."""
    out = []
    for pc in range(start, len(mem) if end is None else end):
        w = mem[pc]
        if w is None:
            continue
        lo, up = w & 0xFFFFFFFF, w >> 32
        lt = 'loi %g' % struct.unpack('<f', struct.pack('<I', lo))[0] if up >> 31 else lower(lo, pc)
        out.append('%4d: %-44s ; %s' % (pc, upper(up), lt))
    return out


def main(argv):
    if len(argv) < 4 or argv[1] not in ('mpg', 'dis'):
        print(__doc__)
        return 2
    with open(argv[2], 'rb') as f:
        img = f.read()
    ups = mpg_uploads(img, int(argv[3], 16))
    if argv[1] == 'mpg':
        for at, words in ups:
            print('MPG at %d, %d instructions' % (at, len(words)))
        return 0
    lo = int(argv[4]) if len(argv) > 4 else 0
    hi = int(argv[5]) if len(argv) > 5 else None
    print('\n'.join(disasm(micro_memory(ups), lo, hi)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
