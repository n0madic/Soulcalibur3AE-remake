#!/usr/bin/env python3
"""Ground-truth capture of the weapon trails' samplers (docs/formats/motion-commands.md 5, `remake/engine/weapon_trail.gd`) from a
running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for `remake/tests/test_trail_capture.gd` (`SC3_TRAIL_CAPTURE`).

Per poll, of both fighters (the pointers at 0x41ad10): the words id +0x2320, resource +0x2322, trail resource +0x2324 (the row
FUN_00218768 reads), variant +0x232e, the matrix-array index +0xb90 and pointers +0xb94 / +0xb98, and the sampler table
+0x3c24 (27 slots of 12 bytes: +0 the sampler task, +4 the master); of every live sampler task (FUN_00218768: 0x380 bytes in
the effect task list) its head 0xa0 bytes (+0x50 fighter, +0x60 the sampler object: matrix slots +0x60 / +0x64, vector pointers
+0x68 / +0x6c, the record function +0x80; +0x90 the trail slot, +0x92 the ring's head, +0x94 the rings: 16 tips, 16 bases, 16
middles of 0x10 bytes), the rings, the vectors and the two slots' matrices of all three matrix arrays (fighter + 0x54d0 +
0x4000 i + 0x40 slot), so the test can tell which array the newest record read; in a bout each fighter's `springs`, what FUN_001cc0e8 gives slot 9 (the
first flagged spring's bone index for the flags 2 and 1, -1 for none; read again at each new fighter and every 120 polls).
Only polls with a live sampler are kept, a poll equal to the last kept one but its time dropped.

The driver: each time the title picks the next attract bout (scene 6 asking for scene 8) the `--fighters` pair is written
into both fighter objects and the mode block (tools/pad_script.py `force_fighters`), so the computer plays them (Ivy 0xb and
Lizardman 0xe: the two-matrix samplers of resource 0xb and the spring sampler of slot 9, which Lizardman's wake-up attacks
start from the ground).  Nothing writes a pad.

    python3 -I tools/trail_capture.py capture --fighters 0xb,0xe --seconds 600 --out work/captures/trail_attract1.json
    python3 -I tools/trail_capture.py summary work/captures/trail_attract1.json
"""
from __future__ import annotations

import argparse
import base64
import json
import logging
import os
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from glare_capture import b64
from smoke_capture import SELECT_FIGHTERS, s16, u16, u32

log = logging.getLogger('trail_capture')

# fighter words
F_ID, F_RES, F_TRAIL_RES, F_VARIANT = 0x2320, 0x2322, 0x2324, 0x232e
F_ARRAY_INDEX = 0xb90                       # +0xb90 index, +0xb94 / +0xb98 the current / last array pointers
F_ARRAYS, ARRAY_SIZE, MATRIX = 0x54d0, 0x4000, 0x40
F_TABLE, SLOTS, ENTRY = 0x3c24, 27, 12      # +0 sampler task, +4 master task
# the sampler task (FUN_00218768)
S_HEAD = 0xa0
S_FIGHTER, S_SLOT_A, S_SLOT_B, S_VEC_A, S_VEC_B, S_RECORD = 0x50, 0x60, 0x64, 0x68, 0x6c, 0x80
S_TRAIL_SLOT, S_RING_HEAD, S_RINGS = 0x90, 0x92, 0x94
RING, RINGS_SIZE = 16, 0x300                # tips +0, bases +0x100, middles +0x200
T_STATE, T_NEW = 0xe, 2                     # the task's run state byte: 2 created, not run yet (its rings an older task's)
# slot 9's springs (FUN_001cc0e8 on fighter +0xbc0): the chain list +0xc, a chain's springs +0x44 (when its count +0x4a > 0)
# and next chain +0x40, a spring's flags +0x3e, bone index +0x10 and next spring +0x14
F_CHAINS = 0xbc0 + 0xc
C_NEXT, C_SPRINGS, C_COUNT = 0x40, 0x44, 0x4a
P_INDEX, P_NEXT, P_FLAGS = 0x10, 0x14, 0x3e
SPRING_TIP, SPRING_BASE = 2, 1
WALK_LIMIT = 64
SPRING_POLLS = 120                          # the springs are read again every this many polls of a bout
# the scene (tools/pad_script.py B03)
SCENE, TITLE_SCENE, BATTLE_SCENE = 0x41a708, 6, 8
IDLE_SLEEP = 0.01


def fighter_words(b: bytes) -> dict:
    return dict(id=u16(b, 0), res=s16(b, F_RES - F_ID), trail_res=s16(b, F_TRAIL_RES - F_ID), variant=s16(b, F_VARIANT - F_ID))


def live_samplers(table: bytes) -> dict[int, int]:
    """{trail slot: sampler task address} of a fighter's table +0x3c24."""
    return {k: u32(table, ENTRY * k) for k in range(SLOTS) if u32(table, ENTRY * k)}


def array_slot(fighter: int, index: int, slot: int) -> int:
    return fighter + F_ARRAYS + ARRAY_SIZE * index + MATRIX * slot


def first_springs(chains: list[tuple[int, list[tuple[int, int]]]]) -> list[int]:
    """FUN_001cc0e8 for the flags 2 (tip) and 1 (base) on a walked chain list [(count, [(flags, index)])]: the index of the first
    spring, in chain order, of a chain with a positive count whose flags hold the bits; -1 for none."""
    out = []
    for want in (SPRING_TIP, SPRING_BASE):
        out.append(next((i for n, sp in chains if n > 0 for f, i in sp if f & want == want), -1))
    return out


def walk_springs(pine: Any, fighter: int) -> list[tuple[int, list[tuple[int, int]]]]:
    from swing_capture import read
    chains = []
    c = u32(read(pine, fighter + F_CHAINS, 4), 0)
    while c and len(chains) < WALK_LIMIT:
        cb = read(pine, c, C_COUNT + 2)
        n = struct.unpack_from('<b', cb, C_COUNT)[0]
        sp = []
        a = u32(cb, C_SPRINGS) if n > 0 else 0
        while a and len(sp) < WALK_LIMIT:
            b = read(pine, a, P_FLAGS + 2)
            sp.append((b[P_FLAGS], u16(b, P_INDEX)))
            a = u32(b, P_NEXT)
        chains.append((n, sp))
        c = u32(cb, C_NEXT)
    return chains


class Forcer:
    """Writes the pair into the next attract bout once per pick of the title (pad_script.force_fighters)."""

    def __init__(self, ids: list[int]):
        self.sc = dict(fighters=ids)
        self.armed = True
        self.bouts = 0

    def step(self, pine: Any, scene: int, nxt: int) -> None:
        from pad_script import force_fighters
        if scene == TITLE_SCENE and nxt == BATTLE_SCENE:
            if self.armed:
                force_fighters(pine, self.sc)
                self.armed = False
                self.bouts += 1
                log.info('forced bout %d: %s', self.bouts, [hex(i) for i in self.sc['fighters']])
        else:
            self.armed = True


def capture(pine: Any, seconds: float, forcer: Forcer | None = None) -> dict:
    from swing_capture import Batch
    frames: list[dict] = []
    torn = polls = 0
    t0 = time.time()
    last_key = None
    springs: dict[int, tuple[tuple, list[int]]] = {}       # side -> ((fighter, id, variant), FUN_001cc0e8's tip / base)
    while time.time() - t0 < seconds:
        t = time.time() - t0
        a = Batch()
        a.add('fighters', SELECT_FIGHTERS, 8)
        a.add('scene', SCENE, 8)
        head = a.run(pine)
        fps = [u32(head['fighters'], 4 * s) for s in range(2)]
        scene, nxt = struct.unpack('<ii', head['scene'])
        if forcer:
            forcer.step(pine, scene, nxt)
        b = Batch()
        for s, fp in enumerate(fps):
            if fp:
                b.add(('w', s), fp + F_ID, F_VARIANT + 2 - F_ID)
                b.add(('a', s), fp + F_ARRAY_INDEX, 12)
                b.add(('t', s), fp + F_TABLE, SLOTS * ENTRY)
        first = b.run(pine)
        words = [fighter_words(first[('w', s)]) if ('w', s) in first else None for s in range(2)]
        polls += 1
        for s, w in enumerate(words):
            if w is None or scene != BATTLE_SCENE:
                continue
            ident = (fps[s], w['id'], w['variant'])
            if s not in springs or springs[s][0] != ident or polls % SPRING_POLLS == 0:
                springs[s] = (ident, first_springs(walk_springs(pine, fps[s])))
            w['springs'] = springs[s][1]
        live = {(s, k): addr for s in range(2) if ('t', s) in first for k, addr in live_samplers(first[('t', s)]).items()}
        if not live:
            time.sleep(IDLE_SLEEP)
            continue
        c = Batch()
        for key, addr in live.items():
            c.add(('h',) + key, addr, S_HEAD)
        heads = c.run(pine)
        d = Batch()
        for key, addr in live.items():
            h = heads[('h',) + key]
            fp = fps[key[0]]
            if u32(h, S_FIGHTER) != fp:
                continue
            if u32(h, S_RINGS):
                d.add(('r',) + key, u32(h, S_RINGS), RINGS_SIZE)
            for tag, at in (('va', S_VEC_A), ('vb', S_VEC_B)):
                if u32(h, at):
                    d.add((tag,) + key, u32(h, at), 0x10)
            slots = (u32(h, S_SLOT_A), u32(h, S_SLOT_B))
            for i in range(3):
                for j, sl in enumerate(slots):
                    if sl < 0x100:
                        d.add(('m', i, j) + key, array_slot(fp, i, sl), MATRIX)
            d.add(('h',) + key, addr, S_HEAD)
        for s in range(2):
            if ('a', s) in first:
                d.add(('a', s), fps[s] + F_ARRAY_INDEX, 12)
        second = d.run(pine)
        rec = []
        for key, addr in live.items():
            if ('h',) + key not in second:
                continue
            clean = heads[('h',) + key] == second[('h',) + key]
            torn += not clean
            e: dict[str, Any] = dict(side=key[0], slot=key[1], addr=addr, clean=clean, head=b64(second[('h',) + key]))
            for tag in ('r', 'va', 'vb'):
                if (tag,) + key in second:
                    e[{'r': 'rings', 'va': 'vec_a', 'vb': 'vec_b'}[tag]] = b64(second[(tag,) + key])
            e['matrices'] = [[b64(second[('m', i, j) + key]) if ('m', i, j) + key in second else None for j in range(2)]
                             for i in range(3)]
            rec.append(e)
        arrays = [b64(second[('a', s)]) if ('a', s) in second else None for s in range(2)]
        arrays_before = [b64(first[('a', s)]) if ('a', s) in first else None for s in range(2)]
        key = (json.dumps(words), tuple(arrays), tuple((e['side'], e['slot'], e['head'], e.get('rings')) for e in rec))
        if key != last_key:
            frames.append(dict(time=t, scene=scene, fighters=words, arrays=arrays, arrays_before=arrays_before, samplers=rec))
            last_key = key
    return dict(build='B03', torn=torn, polls=polls, bouts=forcer.bouts if forcer else 0, frames=frames)


def summary(cap: dict) -> dict:
    """Counts: kept polls, samplers by (resource, trail slot), records (a poll whose ring head moved by one from the last poll of
    the same task: a task absent from the last kept poll or not run yet is a new one at that address, its head and rings still
    the older task's)."""
    by: dict[str, int] = {}
    records = 0
    last: dict[tuple, int] = {}
    present: set[tuple] = set()
    for fr in cap['frames']:
        here = set()
        for e in fr['samplers']:
            res = fr['fighters'][e['side']]['trail_res']
            k = '%d/%d' % (res, e['slot'])
            by[k] = by.get(k, 0) + 1
            h = base64.b64decode(e['head'])
            ident = (e['side'], e['slot'], e['addr'])
            here.add(ident)
            if ident not in present or h[T_STATE] == T_NEW:
                last.pop(ident, None)
            if not e['clean'] or h[T_STATE] == T_NEW:   # a torn read's head may be wrong: it neither counts nor sets the last
                continue
            head = u16(h, S_RING_HEAD)
            if ident in last and (last[ident] - head) & (RING - 1) == 1:
                records += 1
            last[ident] = head
        present = here
    return dict(polls=len(cap['frames']), torn=cap['torn'], samplers=by, records=records)


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=120.0)
    c.add_argument('--slot', type=int)
    c.add_argument('--fighters', default='0xb,0xe', help="the attract bouts' pair of fighter ids (0xb Ivy, 0xe Lizardman)")
    c.add_argument('--out', required=True)
    s = sub.add_parser('summary')
    s.add_argument('capture')
    a = ap.parse_args(argv)
    if a.cmd == 'capture':
        from pine_dump import Pine
        pine = Pine(a.slot)
        try:
            cap = capture(pine, a.seconds, Forcer([int(v, 0) for v in a.fighters.split(',')]))
        finally:
            pine.close()
        with open(a.out, 'w') as f:
            json.dump(cap, f)
        log.info('%s -> %s', json.dumps(summary(cap)), a.out)
        return 0 if cap['frames'] else 1
    with open(a.capture) as f:
        cap = json.load(f)
    rep = summary(cap)
    log.info(json.dumps(rep, indent=1))
    return 0 if rep['records'] else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
