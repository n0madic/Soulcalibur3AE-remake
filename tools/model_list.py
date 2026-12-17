#!/usr/bin/env python3
"""The model lists of a saved frame: the VIF1 DMA chains the frame's models are drawn with and the GS state each fighter node
is drawn under (docs/formats/model.md 2.2 "Draw sections", docs/05-rendering-audio-ui.md 3 "Shadows").

A model's draw stream starts its sections with the tuple (0xd, a, b); with b = 0 and a < 2 it selects buffer set a
(FUN_0010e908 / FUN_0010ea18, A10): two linear packet buffers, the switch keeping each one's write pointer, so set 0 holds every
model's section 0 and set 1 every model's section 1 (and 2) in the order the models are drawn.  Each buffer is a run of
`end`-terminated pieces: a piece ends with `end` and a GS SIGNAL whose interrupt starts the DMA again right after it.  A `next`
leads from set 0's last piece to set 1's first and from set 1's last back to set 0's buffer, where an `end` whose address word
is 0x12345678 closes the frame's list.  Set 0 starts by writing ZBUF_1 with ZMSK 0 (the z buffer written), set 1 with ZMSK 1
(not written); the stage's own blended section (its (0xd, 1, 1): no switch) sets ZMSK 1 inside set 0.

A fighter node is a lit packet (`light_packets.UNPACK`); its materials' ALPHA_1 / TEST_1 travel inside the UNPACK payloads the
VU kicks to the GS (A+D qwords).  A node is a fighter's when its MVP is one of the fighter's matrix slots (`light_packets.owned`)
or when its packet refers to 4-qword blocks of the fighter's matrix arrays (a skinned node's palette).

    python3 -I tools/model_list.py <state> [<state> ...]   # <state>: work/captures/states*/strong_*_dN (.p2s + .json)
"""
from __future__ import annotations

import os
import struct
import sys
import zipfile
from dataclasses import dataclass, field
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import light_packets as L  # noqa: E402

REFE, CNT, NEXT, REF, REFS, CALL, RET, END = range(8)
FRAME_END = 0x12345670                   # the address word of the frame list's last `end` (0x12345678, qword aligned)
ADDR_MASK = 0x7ffffff0
MAX_QWC = 0x2000                         # a tag beyond this or outside EE memory is not one of the list's
EE_END = 0x2000000
MAX_TAGS = 20000
ZBUF_1, ALPHA_1, TEST_1 = 0x4e, 0x42, 0x47
REGS = {ZBUF_1: 'zbuf', ALPHA_1: 'alpha', TEST_1: 'test'}
ZMSK = 1 << 32
ZBUF_SCENE = 0x010000d2                  # ZBUF_1 ZBP 0xd2, PSMZ24: the frame's z buffer (with or without ZMSK)
DIRECT, DIRECTHL, UNPACK_FIRST, STMASK, STROW, STCOL, MPG = 0x50, 0x51, 0x60, 0x20, 0x30, 0x31, 0x4a
V4_32 = 0x6c                             # UNPACK V4-32 (the kicked GS packets and the lit nodes)
PALETTE_QWC = 4                          # a skinned node's ref of one matrix of its palette


def tag(ee: bytes, a: int) -> tuple[int, int, int, int]:
    """(qwc, id, address word, VIF high half) of the DMA tag at `a`."""
    lo, hi = struct.unpack_from('<QQ', ee, a)
    return lo & 0xffff, (lo >> 28) & 7, (lo >> 32) & ADDR_MASK, hi


def piece(ee: bytes, a: int) -> tuple[int | None, list[tuple[int, int, int, int]]]:
    """The piece of the list at `a`: (the next piece's address, -1 after the frame's last `end`, None when the walk leaves the
    list; its tags (address, qwc, id, address word) in DMA order)."""
    stack: list[int] = []
    tags = []
    for _ in range(MAX_TAGS):
        if not 0 <= a < min(len(ee) - 16, EE_END):
            return None, tags
        qwc, tid, ad = tag(ee, a)[:3]
        if qwc > MAX_QWC or (tid in (REFE, NEXT, REF, REFS, CALL) and ad >= EE_END):
            return None, tags
        tags.append((a, qwc, tid, ad))
        if tid == CNT:
            a += 16 + 16 * qwc
        elif tid == NEXT:
            a = ad
        elif tid in (REF, REFS):
            a += 16
        elif tid == CALL:
            stack.append(a + 16 + 16 * qwc)
            a = ad
        elif tid == RET and stack:
            a = stack.pop()
        elif tid in (RET, END):
            return (-1 if tid == END and ad == FRAME_END else a + 16 + 16 * qwc), tags
        else:                            # refe: its data, then the end of the piece
            return a + 16, tags
    return None, tags


def vif_words(ee: bytes, tags: list[tuple[int, int, int, int]]) -> list[tuple[int, int]]:
    """[(address, word)] of the VIF stream a piece's tags send: each tag's two VIF codes, then its data (after the tag for cnt,
    next, call, ret and end; at the address word for ref, refs and refe)."""
    out = []
    for a, qwc, tid, ad in tags:
        hi = tag(ee, a)[3]
        out += [(a, 0), (a + 4, 0), (a + 8, hi & 0xffffffff), (a + 12, hi >> 32)]
        src = ad if tid in (REFE, REF, REFS) else a + 16
        out += [(src + 4 * i, w) for i, w in enumerate(struct.unpack_from('<%dI' % (4 * qwc), ee, src))]
    return out


def _ad(words: list[tuple[int, int]], q: int, small: bool) -> tuple[str, int] | None:
    """The A+D register write of the qword at word index `q` (data, then the register in the third word, the fourth 0), or None;
    `small`: the data's high word must be below 0x100 (in an UNPACK payload, where floats fill the other qwords)."""
    if q + 3 >= len(words) or words[q + 3][1] != 0 or words[q + 2][1] not in REGS or (small and words[q + 1][1] >= 0x100):
        return None
    return REGS[words[q + 2][1]], words[q][1] | words[q + 1][1] << 32


def events(words: list[tuple[int, int]]) -> list[tuple]:
    """The stream's events in order: ('node', address of its UNPACK) for a lit node, (register name, value) for the A+D writes of
    ZBUF_1 / ALPHA_1 / TEST_1 in DIRECT data and in V4-32 UNPACK payloads."""
    out: list[tuple] = []
    i = 0
    while i < len(words):
        addr, v = words[i]
        cmd = (v >> 24) & 0x7f
        i += 1
        if cmd in (DIRECT, DIRECTHL):
            n = v & 0xffff or 0x10000
            i += -i % 4                  # the data is qword aligned
            out += [e for e in (_ad(words, q, False) for q in range(i, i + 4 * n, 4)) if e]
            i += 4 * n
        elif cmd >= UNPACK_FIRST:
            vn, vl = (cmd >> 2) & 3, cmd & 3
            num = (v >> 16) & 0xff or 256
            nw = (num * (vn + 1) * (32 >> vl) + 31) // 32 if vl < 3 else num // 2
            if v == L.UNPACK:
                out.append(('node', addr))
            if cmd == V4_32:
                out += [e for e in (_ad(words, q, True) for q in range(i, i + nw, 4)) if e]
            i += nw
        elif cmd == STMASK:
            i += 1
        elif cmd in (STROW, STCOL):
            i += 4
        elif cmd == MPG:
            i += 2 * ((v >> 16) & 0xff or 256)
    return out


def list_start(ee: bytes, first: int) -> int:
    """The list's first piece: the DIRECT tag of the last ZBUF_1 write (ZMSK 0, the scene's z buffer) before address `first`."""
    q = np.frombuffer(ee[:len(ee) // 16 * 16], '<u8').reshape(-1, 2)
    z = np.nonzero((q[:, 1] == ZBUF_1) & (q[:, 0] == ZBUF_SCENE))[0] * 16
    z = z[z < first]
    if not len(z):
        raise ValueError('no ZBUF_1 write before %x' % first)
    return int(z.max()) - 0x20           # cnt tag, GIF tag, the A+D qword


def pieces(ee: bytes, start: int) -> list[tuple[int, list]]:
    """[(piece address, its tags)] of the list from `start` to the frame's last `end`."""
    out, seen, a = [], set(), start
    while a not in seen:
        seen.add(a)
        nxt, tags = piece(ee, a)
        if nxt is None:
            raise ValueError('the list leaves its chains at piece %x' % a)
        out.append((a, tags))
        if nxt < 0:
            return out
        a = nxt
    raise ValueError('the list loops at piece %x' % a)


@dataclass
class Draw:
    piece: int
    node: int
    side: int                            # 1 / 2
    slot: int | None                     # its matrix slot, None for a skinned node
    model: int | None                    # the 64 KB region of the static chains it calls (one per loaded model)
    zmsk: int
    alphas: list[int] = field(default_factory=list)
    tests: list[int] = field(default_factory=list)


def draws(ee: bytes, start: int, slots: dict[int, tuple[int, int]], arrays: list[tuple[int, int, int]]) -> list[Draw]:
    """The fighters' nodes of the list from `start` in draw order.  slots: {node address: (side, slot)}; arrays: [(side, first,
    end address of its matrix arrays)] for the skinned nodes."""
    out, z = [], 0
    for a, tags in pieces(ee, start):
        info: dict[int, dict[str, Any]] = {}
        cur = None
        for t, qwc, tid, ad in tags:
            if tag(ee, t)[3] >> 32 == L.UNPACK:
                cur = info.setdefault(t + 12, {'side': None, 'calls': []})
            elif cur is not None and tid in (REF, REFS, REFE) and qwc == PALETTE_QWC:
                cur['side'] = next((s for s, lo, hi in arrays if lo <= ad < hi), cur['side'])
            elif cur is not None and tid == CALL:
                cur['calls'].append(ad)
        d = None
        for e in events(vif_words(ee, tags)):
            if e[0] == 'node':
                own, inf = slots.get(e[1]), info.get(e[1], {})
                side = own[0] if own else inf.get('side')
                d = Draw(a, e[1], side, own[1] if own else None, min(inf['calls']) >> 16 if inf.get('calls') else None,
                         z) if side else None
                if d:
                    out.append(d)
            elif e[0] == 'zbuf':
                z = int(e[1] & ZMSK != 0)
            elif d and e[0] == 'alpha':
                d.alphas.append(e[1])
            elif d and e[0] == 'test':
                d.tests.append(e[1])
    return out


def load(base: str) -> tuple[bytes, dict[str, Any]]:
    """A save state's EE memory and its extract (tools/state_capture.py)."""
    import json
    with zipfile.ZipFile(base + '.p2s') as z:
        ee = z.read('eeMemory.bin')
    with open(base + '.json') as f:
        return ee, json.load(f)


def state_draws(ee: bytes, data: dict[str, Any]) -> list[Draw]:
    """The newest frame's fighter draws of a save state (its packets on the current arrays and the other camera buffer)."""
    own = L.owned(L.packets(ee), L.rows(data['fx_camera']['viewproj']), L.node_frames(data, 0))
    slots = {p.addr: (ch, slot) for p, ch, slot in own}
    arrays = [(ch, f['base'] + min(f['arrays']), f['base'] + max(f['arrays']) + (f['arrays'][1] - f['arrays'][0]))
              for ch, f in zip(L.CHANNELS, data['fighters'])]
    return draws(ee, list_start(ee, min(slots)), slots, arrays)


BLEND_LETTER = {0x0a: 'o', 0x58: 'e', 0x44: 'B', 0x48: 'A', 0x42: 'S', 0x89: 'M', 0x09: 'M'}


def runs(ds: list[Draw]) -> list[tuple[tuple[int, int | None, int], list[str]]]:
    """Consecutive draws of one (side, model, ZMSK), each as the letters of its materials' blends (o opaque, e env 0x58,
    B blend 0x44, A add 0x48, S sub, M mul)."""
    out: list[tuple[tuple[int, int | None, int], list[str]]] = []
    for d in ds:
        key = (d.side, d.model, d.zmsk)
        s = ''.join(BLEND_LETTER.get(a, '?') for a in d.alphas)
        if out and out[-1][0] == key:
            out[-1][1].append(s)
        else:
            out.append((key, [s]))
    return out


def main(argv: list[str]) -> int:
    for base in argv:
        ee, data = load(base)
        print(os.path.basename(base))
        for (side, model, z), letters in runs(state_draws(ee, data)):
            print('   P%d model %s ZMSK %d: %s' % (side, '%x' % model if model is not None else '-', z, ' '.join(letters)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
