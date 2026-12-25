#!/usr/bin/env python3
"""Ground-truth capture of the weapon mechanisms (bone kinds 15..20: Voldo's spins and scissors, Nightmare's eyes and lids;
docs/formats/model.md 5.8, `remake/engine/weapon_mech.gd`) from a running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for
`remake/tests/test_weapon_mech.gd` (`SC3_MECH_CAPTURE`).

The driver: each time the title picks the next attract bout the `--fighters` pair is written into both fighter objects and the mode
block (tools/trail_capture.py `Forcer`); `--weapons` sends the battle load for these weapons' packages (`WeaponForcer`).
`--poke` writes script values 35 .. 38 between two ticks, one set after another for POKE_TICKS each, so every mode of the scissors
and spins runs: the switch of the next tick reads them unless a script writes its own.  Nothing writes a pad.

Per tick of a bout with such a weapon loaded (two equal reads SETTLE seconds after its counter, before an array pointer moves
on, which it does ahead of the next counter; a tick without them is dropped, `torn`), of each fighter: `objects`, the mechanism
objects of its helper list (0x40 bytes each: +0 the offset, +0x10 bone, +0x12 parent bone, +0x18 the class, +0x20 the rest
quaternion, +0x30 .. the state), `block` the weapon's first bone, `spins` / `scissors` the addresses the switch FUN_001e64f0
writes through (+0xbe8, +0xbf0 .. +0xc2c), `values` the script values 35 .. 38, `slots` the matrices of each object's bone and
parent in the current array, `head` slot 5 and `target` slot 2 of the array; and the globals the stare reads (mode, game mode,
phase, the override word, the eye) with the frame time.

    python3 -I tools/mech_capture.py capture --fighters 5,0x11 --weapons 0,5 --ticks 2400 --out work/captures/mech_attract1.json
    python3 -I tools/mech_capture.py summary work/captures/mech_attract1.json
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import struct
import sys
import time
from collections import Counter
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from glare_capture import b64
from smoke_capture import s16, u32
from trail_capture import BATTLE_SCENE, SCENE, Forcer

log = logging.getLogger('mech_capture')

FIGHTERS = (0x3dd380, 0x3fb500)
F_ARRAY, F_COUNTER, F_VALUES = 0xb94, 0x4388, 0x2574      # the current matrix array, the tick, the script values
F_CTX = 0xbc0                               # the spring context: +4 / +0x10 the weapon helpers' count and list, +0x28 the spins, +0x30 the scissors,
CTX_HELPERS, CTX_COUNT, CTX_SPINS, CTX_SCISSORS, CTX_BLOCK = 0x10, 4, 0x28, 0x30, 0x18     # +0x18 the weapon's first bone + 2
VALUES = (35, 4)                            # the first script value and how many
CLASSES = {0x4b28a8: 15, 0x4b2888: 16, 0x4b2868: 17, 0x4b2848: 19, 0x4b2828: 20}    # an object's +0x18 -> the bone kind
OBJECT, O_BONE, O_PARENT, O_NEXT, O_CLASS = 0x40, 0x10, 0x12, 0x14, 0x18
BONES, MATRIX = 0x80, 0x40                  # bone i's matrix in an array
TARGET_SLOT, HEAD_SLOT = 2, 5
WALK_LIMIT = 64
F_WEAPON, F_WEAPON_ASKED, F_WEAPON_LOADED = 0x235a, 0x236c, 0x236e      # FUN_001e1f90's words: w, the asked and the loaded one
F_LOAD, F_LOAD_MOTIONS, LOADED = 0x5350, 0x5360, 5      # the loaders' states: +0 the fighter's files, +4 the weapon's; the motions'
G_DT, G_MODE, G_GAME_MODE, G_PHASE, G_STARE, G_CONTEXT, CTX_EYE = 0x398f6c, 0x419702, 0x41971e, 0x419728, 0x419838, 0x398408, 0x480
IDLE_SLEEP = 0.004
SETTLE = 0.006                              # s after the counter: the tick's remaining tasks (the springs' pass) ran
POKE_TICKS = 150                            # --poke: the ticks each set of values is held


def walk(pine: Any, fighter: int) -> list[int]:
    """The addresses of the mechanism objects on the fighter's weapon helper list."""
    from swing_capture import read
    ctx = read(pine, fighter + F_CTX, CTX_HELPERS + 4)
    a, out = u32(ctx, CTX_HELPERS), []
    for _ in range(min(max(s16(ctx, CTX_COUNT), 0), WALK_LIMIT)):
        if not a:
            break
        b = read(pine, a, OBJECT)
        if u32(b, O_CLASS) in CLASSES:
            out.append(a)
        a = u32(b, O_NEXT)
    return out


def sample(pine: Any, objects: list[list[int]], arrays: list[int], eye: int) -> dict:
    """One batched read: {key: bytes}; `arrays` the current matrix arrays the matrices are read from (checked by the caller)."""
    from swing_capture import Batch
    b = Batch()
    for s, f in enumerate(FIGHTERS):
        b.add(('n', s), f + F_COUNTER, 4)
        b.add(('a', s), f + F_ARRAY, 4)
        b.add(('v', s), f + F_VALUES + 2 * VALUES[0], 2 * VALUES[1])
        b.add(('k', s), f + F_CTX + CTX_BLOCK, 4)
        b.add(('c', s), f + F_CTX + CTX_SPINS, CTX_SCISSORS + 0x40 - CTX_SPINS)
        for k, a in enumerate(objects[s]):
            b.add(('o', s, k), a, OBJECT)
        for slot in (TARGET_SLOT, HEAD_SLOT):
            b.add(('s', s, slot), arrays[s] + MATRIX * slot, MATRIX)
    b.add('g', G_MODE & ~3, G_PHASE + 4 - (G_MODE & ~3))
    b.add('stare', G_STARE, 4)
    b.add('dt', G_DT, 4)
    b.add('eye', eye + CTX_EYE, 12)
    return b.run(pine)


def bones(pine: Any, got: dict, objects: list[list[int]], arrays: list[int]) -> dict:
    """The matrices of every object's bone and parent."""
    from swing_capture import Batch
    b = Batch()
    for s in range(2):
        for k in range(len(objects[s])):
            o = got[('o', s, k)]
            for j, at in enumerate((O_BONE, O_PARENT)):
                b.add(('m', s, k, j), arrays[s] + BONES + MATRIX * s16(o, at), MATRIX)
    return b.run(pine) if b.ranges else {}


def record(got: dict, mats: dict, objects: list[list[int]], bout: int) -> dict:
    g = got['g']
    at = G_MODE & ~3
    fighters = []
    for s in range(2):
        ctx = got[('c', s)]
        words = struct.unpack('<%dI' % (len(ctx) // 4), ctx)
        fighters.append(dict(
            objects=[b64(got[('o', s, k)]) for k in range(len(objects[s]))], addrs=objects[s],
            spins=list(words[:2]), scissors=list(words[2:]), values=list(struct.unpack('<%dH' % VALUES[1], got[('v', s)])),
            block=u32(got[('k', s)], 0) - 2,
            slots=[[b64(mats[('m', s, k, j)]) for j in range(2)] for k in range(len(objects[s]))],
            target=b64(got[('s', s, TARGET_SLOT)]), head=b64(got[('s', s, HEAD_SLOT)])))
    return dict(counter=u32(got[('n', 0)], 0), bout=bout, mode=s16(g, G_MODE - at), game_mode=s16(g, G_GAME_MODE - at),
                phase=u32(g, G_PHASE - at), stare=u32(got['stare'], 0), dt=u32(got['dt'], 0), eye=b64(got['eye']), fighters=fighters)


class WeaponForcer(Forcer):
    """Forcer that also has the battle load read a weapon's own package: the fighter's file brings its default weapon along (CHAR
    chunk 9), and only the setter FUN_001e1f90 [B03] sends the loader FUN_0037b208 for another one.  Its words are written once per
    bout and side, when that side's own files are in."""

    def __init__(self, ids: list[int], weapons: list[int]):
        super().__init__(ids)
        self.weapons = weapons
        self.due: set[int] = set()

    def step(self, pine: Any, scene: int, nxt: int) -> None:
        from pine_dump import WRITE16, WRITE32
        from swing_capture import read
        before = self.bouts
        super().step(pine, scene, nxt)
        if self.bouts != before:
            self.due = {s for s, w in enumerate(self.weapons) if w >= 0}
        for s in sorted(self.due) if scene == BATTLE_SCENE else ():
            f, w = FIGHTERS[s], self.weapons[s]
            if struct.unpack('<ii', read(pine, f + F_LOAD, 8)) != (LOADED, LOADED):
                continue
            for off, value in ((F_WEAPON, w), (F_WEAPON_ASKED, w), (F_WEAPON_LOADED, 0xffff)):
                pine.call(bytes([WRITE16]) + struct.pack('<IH', f + off, value))
            for off in (F_LOAD_MOTIONS, F_LOAD + 4):
                pine.call(bytes([WRITE32]) + struct.pack('<II', f + off, 1))
            self.due.remove(s)
            log.info('P%d loads its weapon %d', s + 1, w)


def poke(pine: Any, side: int, now: list[int], want: list[int]) -> None:
    """Write the script values 35 .. 38 of a fighter that differ from `want` (-1 leaves one)."""
    from pine_dump import WRITE16
    for k, (a, b) in enumerate(zip(now, want)):
        if b >= 0 and a != b:
            pine.call(bytes([WRITE16]) + struct.pack('<IH', FIGHTERS[side] + F_VALUES + 2 * (VALUES[0] + k), b))


def capture(pine: Any, ticks: int, timeout: float, forcer: WeaponForcer, pokes: list[list[int]] | None = None) -> dict:
    from swing_capture import read
    frames: list[dict] = []
    torn, t0 = 0, time.time()
    objects: list[list[int]] = [[], []]
    last, kept, pending = None, None, None                 # the last read, its tick (counter, arrays), its frame when two reads agreed
    since = 0.0                                            # ... and when that tick was first seen
    checked = 0.0
    while len(frames) < ticks and time.time() - t0 < timeout:
        scene, nxt = struct.unpack('<ii', read(pine, SCENE, 8))
        forcer.step(pine, scene, nxt)
        if scene != BATTLE_SCENE or not forcer.bouts:
            objects, last, pending = [[], []], None, None
            time.sleep(IDLE_SLEEP)
            continue
        if time.time() - checked > 1.0:                    # the lists change with every load
            checked = time.time()
            now = [walk(pine, f) for f in FIGHTERS]
            if now != objects:
                objects, last, pending = now, None, None
                log.info('bout %d: mechanism objects %s', forcer.bouts, [len(o) for o in objects])
        if not any(objects):
            time.sleep(IDLE_SLEEP)
            continue
        arrays = [u32(read(pine, f + F_ARRAY, 4), 0) for f in FIGHTERS]
        got = sample(pine, objects, arrays, u32(read(pine, G_CONTEXT, 4), 0))
        if [u32(got[('a', s)], 0) for s in range(2)] != arrays:
            continue
        mats = bones(pine, got, objects, arrays)
        tick = (u32(got[('n', 0)], 0), arrays)
        if last is not None and tick != kept:              # a tick has passed: its last settled read is the frame
            if pending and tick[0] != kept[0]:
                frames.append(pending)
            torn += pending is None and tick[0] != kept[0]
            pending = pending if tick[0] == kept[0] else None
        if kept is None or tick[0] != kept[0]:
            since = time.time()
        if kept and tick[0] == kept[0] and tick != kept:   # the arrays have moved on: what is read from now on is the next tick's
            time.sleep(IDLE_SLEEP / 8)
            continue
        if last == (got, mats) and pending is None and time.time() - since > SETTLE:
            pending = record(got, mats, objects, forcer.bouts)
            for s in range(2):                             # the tick has run: the next one's switch reads what is written now
                if pokes and objects[s]:
                    poke(pine, s, pending['fighters'][s]['values'], pokes[len(frames) // POKE_TICKS % len(pokes)])
        last, kept = (got, mats), tick
    return dict(build='B03', bouts=forcer.bouts, torn=torn, seconds=time.time() - t0, frames=frames)


def summary(cap: dict) -> dict:
    """Counts: the kept ticks, those next to each other, each fighter's objects by kind and the script values seen."""
    import base64
    kinds: Counter = Counter()
    values: Counter = Counter()
    pairs = 0
    for i, fr in enumerate(cap['frames']):
        pairs += i > 0 and fr['counter'] == cap['frames'][i - 1]['counter'] + 1 and fr['bout'] == cap['frames'][i - 1]['bout']
        for s, f in enumerate(fr['fighters']):
            for o in f['objects']:
                kinds['P%d kind %d' % (s + 1, CLASSES[u32(base64.b64decode(o), O_CLASS)])] += 1
            if f['objects']:
                values['P%d %s' % (s + 1, f['values'])] += 1
    return dict(ticks=len(cap['frames']), pairs=pairs, torn=cap['torn'], bouts=cap['bouts'], kinds=dict(kinds), values=dict(values.most_common(16)))


def ids(text: str) -> list[int]:
    return [int(v, 0) for v in text.split(',')]


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--fighters', type=ids, default=[5, 0x11], help="the attract bouts' pair of fighter ids (5 Voldo, 0x11 Nightmare)")
    c.add_argument('--weapons', type=ids, default=[0, 0], help='their weapon indices 0..7, -1 as the game picks it')
    c.add_argument('--poke', type=lambda v: [ids(x) for x in v.split(';')], default=[],
                   help='A,B,C,D;...: sets of the script values 35 .. 38 (-1 leaves one)')
    c.add_argument('--ticks', type=int, default=2400)
    c.add_argument('--timeout', type=float, default=900.0)
    c.add_argument('--slot', type=int)
    c.add_argument('--out', required=True)
    s = sub.add_parser('summary')
    s.add_argument('capture')
    a = ap.parse_args(argv)
    if a.cmd == 'capture':
        from pine_dump import Pine
        pine = Pine(a.slot)
        try:
            cap = capture(pine, a.ticks, a.timeout, WeaponForcer(a.fighters, a.weapons), a.poke)
        finally:
            pine.close()
        with open(a.out, 'w') as f:
            json.dump(cap, f)
        log.info('%s -> %s', json.dumps(summary(cap)), a.out)
        return 0 if cap['frames'] else 1
    with open(a.capture) as f:
        rep = summary(json.load(f))
    log.info(json.dumps(rep, indent=1))
    return 0 if rep['pairs'] else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
