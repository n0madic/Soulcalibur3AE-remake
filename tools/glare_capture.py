#!/usr/bin/env python3
"""Ground-truth capture of the weapons' glare (GlareMan, docs/formats/model.md 5.10) from a running PCSX2x6 (B03) via PINE
(tools/pine_dump.py), for `remake/tests/test_weapon_glare.gd` (`SC3_GLARE_CAPTURE`).

Per poll: every glare task found by a scan of the task pool (*0x39840c, 0x200 records of 0x190 bytes from (manager + 0x1af) &
~0xf, as tools/smoke_capture.py; the vtable is the task's +0x4c): GlareMan (0x4b5078), its STRIP (0x4b5190), FOLLOW (0x4b51e0),
SET (0x4b5280) and SET_PART (0x4b5230) parts and the flashes (0x4b52d0), each read twice (a task whose two copies differ was read
while the game wrote it: `clean` false); of every part the vertex blocks (*(+0x94): 5 x 2 segs records of 0x40 bytes, the
position at +0x10, the alpha at +0x2c) and the bone matrix its last step used (*(+0x104) = fighter + 0x54d0 + 0x4000 x (+0xb90)
+ 0x40 x (+0x84), FUN_00295fb8: the array is rewritten three frames later, so the poll reads the step's matrix); light channel
0's shadow direction (*(0x39b574) + 0x710, FUN_002962c0); the select fighters' words (id +0x2320, resource +0x2322, weapon
+0x235a, variant +0x232e, model on +0x2338, frame counter +0x4388; the select's previews draw their CHAR file's own weapon,
the costume's k & 1, while +0x235a takes back +0x236e, the side's last WEAP-file index, 7 after the attract: docs/04 2.2.2) and GlareMan's WPNMDL bytes +0x23 / +0x69.  A part's own frame counter
(+0x28, FUN_00296be8) tells consecutive polls apart.  `--press` drives a player's pad as tools/smoke_capture.py does.

    python3 -I tools/glare_capture.py capture --free-play --seconds 40 --press 0:0x8000:0.15,3:0x8000:0.15 --out work/captures/glare_select1.json
    python3 -I tools/glare_capture.py summary work/captures/glare_select1.json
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

from smoke_capture import (MANAGER_PTR, SELECT_FIGHTERS, TASK_SIZE, TASKS, T_FLAGS, T_VTABLE, FREE, parse_presses, pool_base,
                           press, s16, u16, u32)

log = logging.getLogger('glare_capture')

VT_MAN, VT_STRIP, VT_FOLLOW, VT_SET, VT_SET_PART, VT_FLASH = 0x4b5078, 0x4b5190, 0x4b51e0, 0x4b5280, 0x4b5230, 0x4b52d0
KIND = {VT_MAN: 'man', VT_STRIP: 'strip', VT_FOLLOW: 'follow', VT_SET: 'set', VT_SET_PART: 'set_part', VT_FLASH: 'flash'}
STRIPS = ('strip', 'follow', 'set_part')     # the parts with vertex blocks
# part (FUN_00295888, FUN_00296be8)
G_COUNTER, G_SIDE, G_BONE, G_SEGS, G_VERTS, G_MATRIX = 0x28, 0x80, 0x84, 0x8e, 0x94, 0x104
# GlareMan (FUN_002945c8)
M_SIDE, M_WPNMDL = 0x50, 0xa0
W_VIEW, W_SWITCH = 0x23, 0x69
RINGS, VERTEX = 5, 0x40
SHADOW_PTR, SHADOW_AT = 0x39b574, 0x710      # PTR_DAT_0039b574 + 0x10 x FUN_001444f8(0x80000001) (= 0) + 0x710
# fighter words
F_ID, F_RES, F_VARIANT, F_WEAPON, F_MODEL, F_COUNTER = 0x2320, 0x2322, 0x232e, 0x235a, 0x2338, 0x4388
F_WORDS = 0x4388 + 4 - F_ID
SCAN_EVERY, POLL_SLEEP, IDLE_SLEEP = 30, 0.0, 0.05
# the character select's grid (B03 0x4d2c40: 30 records of 12 bytes, the cell code the u16 at +2) and neighbour table (0x4d2bc8:
# per cell the cells of left, up, right, down); docs/04 2.2.2, remake/engine/roster.gd GRID / GRID_NEIGHBOURS
IMAGE_BASE, GRID_AT, GRID_RECORD, NEIGHBOURS_AT, CELLS = 0x100000, 0x4d2c40, 12, 0x4d2bc8, 30
DIR_BITS = (0x0800, 0x2000, 0x0400, 0x1000)  # left, up, right, down (the pad's repeat word +0xc moves the cursor)
TAP, SETTLE = 0.02, 0.4                      # a move's write window (about one frame) and the wait for the cursor


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def glare_tasks(pool: bytes, base: int) -> dict[int, str]:
    """{address: kind} of the live glare tasks in the pool bytes read from `base`."""
    out = {}
    for i in range(TASKS):
        o = i * TASK_SIZE
        if o + TASK_SIZE > len(pool) or u16(pool, o + T_FLAGS) == FREE:
            continue
        k = KIND.get(u32(pool, o + T_VTABLE))
        if k:
            out[base + o] = k
    return out


def live(task: bytes, kind: str) -> bool:
    return u16(task, T_FLAGS) != FREE and KIND.get(u32(task, T_VTABLE)) == kind


def vertex_bytes(task: bytes) -> int:
    """The size of a part's vertex blocks: 5 rings of 2 x segs records."""
    segs = struct.unpack_from('<b', task, G_SEGS)[0]
    return RINGS * 2 * max(segs, 0) * VERTEX


def fighter_words(b: bytes) -> dict:
    return dict(id=u16(b, 0), res=s16(b, F_RES - F_ID), variant=s16(b, F_VARIANT - F_ID), weapon=u16(b, F_WEAPON - F_ID),
                model=u32(b, F_MODEL - F_ID),
                counter=u32(b, F_COUNTER - F_ID))


def select_grid(img: bytes) -> tuple[list[int], list[tuple[int, ...]]]:
    """The select's cell codes and neighbours from the B03 image."""
    codes = [u16(img, GRID_AT - IMAGE_BASE + GRID_RECORD * c + 2) for c in range(CELLS)]
    near = [tuple(img[NEIGHBOURS_AT - IMAGE_BASE + 4 * c + d] for d in range(4)) for c in range(CELLS)]
    return codes, near


def first_move(near: list[tuple[int, ...]], start: int, goal: int) -> int:
    """The direction (0 left, 1 up, 2 right, 3 down) of the first step of a shortest path between two cells, -1 if none."""
    seen: dict[int, tuple[int, int] | None] = {start: None}     # cell -> (the cell it was reached from, the direction)
    todo = [start]
    while todo:
        c = todo.pop(0)
        if c == goal:
            step = seen[c]
            while step is not None and step[0] != start:
                step = seen[step[0]]
            return step[1] if step is not None else -1
        for d, n in enumerate(near[c]):
            if n not in seen:
                seen[n] = (c, d)
                todo.append(n)
    return -1


def parse_goto(text: str) -> list[tuple[int, float]]:
    """'id:seconds,...' -> [(fighter id, seconds to stay)]."""
    out = []
    for item in filter(None, text.split(',')):
        fid, secs = item.split(':')
        out.append((int(fid, 0), float(secs)))
    return out


class Walker:
    """Moves P1's select cursor to each fighter of `goto` in turn and keeps it there for its seconds, by the fighter id the
    select's player object holds (the cell's code)."""

    def __init__(self, goto: list[tuple[int, float]], codes: list[int], near: list[tuple[int, ...]]):
        self.goto, self.codes, self.near = [g for g in goto if g[0] in codes], codes, near
        for fid, _ in goto:
            if fid not in codes:
                log.warning('--goto: fighter 0x%x has no cell on the select grid, skipped', fid)
        self.since: float | None = None
        self.tap_end = self.next_tap = 0.0
        self.bits = 0

    def step(self, pine: Any, t: float, fighter_id: int | None) -> None:
        from pine_dump import WRITE32
        if t < self.tap_end and self.bits:
            pine.call(b''.join(bytes([WRITE32]) + struct.pack('<II', 0x398490 + o, self.bits) for o in (0x0, 0x4, 0xc)))
            return
        if not self.goto or fighter_id is None or fighter_id not in self.codes:
            return
        goal, secs = self.goto[0]
        if fighter_id == goal:
            if self.since is None:
                self.since = t
                log.info('%.1f s: on fighter 0x%x', t, goal)
            if t - self.since >= secs:
                self.goto.pop(0)
                self.since = None
            return
        if t < self.next_tap:
            return
        d = first_move(self.near, self.codes.index(fighter_id), self.codes.index(goal))
        if d >= 0:
            self.bits = DIR_BITS[d]
            self.tap_end, self.next_tap = t + TAP, t + SETTLE


def capture(pine: Any, seconds: float, presses: list | None = None, free_play: bool = False,
            walker: Walker | None = None) -> dict:
    from swing_capture import Batch, read
    if free_play:
        from pine_dump import WRITE32
        pine.call(bytes([WRITE32]) + struct.pack('<II', 0x528d98, 1))
    manager = u32(read(pine, MANAGER_PTR, 4), 0)
    base = pool_base(manager)
    shadow_base = u32(read(pine, SHADOW_PTR, 4), 0)
    tasks: dict[int, str] = {}
    frames: list[dict] = []
    torn = polls = 0
    t_glare = None
    t0 = time.time()
    while time.time() - t0 < seconds:
        press(pine, presses or [], time.time() - t0, t_glare)
        if polls % SCAN_EVERY == 0 or not tasks:
            tasks = glare_tasks(read(pine, base, TASKS * TASK_SIZE), base)
            if tasks and t_glare is None:
                t_glare = time.time() - t0
        polls += 1
        if not tasks:
            time.sleep(IDLE_SLEEP)
            continue
        a = Batch()
        for addr in tasks:
            a.add(('t', addr), addr, TASK_SIZE)
        a.add('fighters', SELECT_FIGHTERS, 8)
        first = a.run(pine)
        b = Batch()
        for addr, kind in tasks.items():
            t = first[('t', addr)]
            if not live(t, kind):
                continue
            if kind in STRIPS and u32(t, G_VERTS) and vertex_bytes(t):
                b.add(('v', addr), u32(t, G_VERTS), vertex_bytes(t))
            if kind in STRIPS + ('set',) and u32(t, G_MATRIX):
                b.add(('m', addr), u32(t, G_MATRIX), 0x40)
            if kind == 'man' and u32(t, M_WPNMDL):
                b.add(('w', addr), u32(t, M_WPNMDL), 0x70)
        for side in range(2):
            fp = u32(first['fighters'], 4 * side)
            if fp:
                b.add(('f', side), fp + F_ID, F_WORDS)
        b.add('shadow', shadow_base + SHADOW_AT, 16)
        for addr in tasks:
            b.add(('t', addr), addr, TASK_SIZE)
        second = b.run(pine)
        rec = []
        for addr, kind in tasks.items():
            before, after = first[('t', addr)], second[('t', addr)]
            if not live(after, kind):
                continue
            clean = before == after
            torn += not clean
            e = dict(addr=addr, kind=kind, clean=clean, bytes=b64(after))
            for tag, name in (('v', 'verts'), ('m', 'matrix'), ('w', 'wpnmdl')):
                if (tag, addr) in second:
                    e[name] = b64(second[(tag, addr)])
            rec.append(e)
        fr: dict[str, Any] = dict(time=time.time() - t0, shadow=b64(second['shadow']),
                  fighters=[fighter_words(second[('f', s)]) if ('f', s) in second else None for s in range(2)], tasks=rec)
        if not frames or state_key(fr) != state_key(frames[-1]):
            frames.append(fr)
        if walker:
            walker.step(pine, time.time() - t0, fr['fighters'][0]['id'] if fr['fighters'][0] else None)
        if any(not live(second[('t', p)], k) for p, k in tasks.items()):
            polls = 0
        if POLL_SLEEP:
            time.sleep(POLL_SLEEP)
    return dict(build='B03', manager=manager, pool=base, torn=torn, glare_from=t_glare, frames=frames)


def state_key(fr: dict) -> tuple:
    """What a poll holds but its time: the polls run many times a frame, and a poll equal to the last kept one is dropped."""
    return (fr['shadow'], json.dumps(fr['fighters']),
            tuple((t['addr'], t['clean'], t['bytes'], t.get('verts'), t.get('matrix'), t.get('wpnmdl')) for t in fr['tasks']))


def compact(cap: dict) -> dict:
    """A capture with the repeated polls dropped (`state_key`)."""
    out = []
    for fr in cap['frames']:
        if not out or state_key(fr) != state_key(out[-1]):
            out.append(fr)
    return dict(cap, frames=out)


def summary(cap: dict) -> dict:
    """Counts: polls, tasks by kind, and consecutive pairs (one frame apart, all reads clean)."""
    kinds: dict[str, int] = {}
    pairs = 0
    last: dict[int, int] = {}
    for fr in cap['frames']:
        now = {}
        ok = True
        for t in fr['tasks']:
            kinds[t['kind']] = kinds.get(t['kind'], 0) + 1
            if t['kind'] in STRIPS:
                tb = base64.b64decode(t['bytes'])
                now[t['addr']] = u32(tb, G_COUNTER)
                ok = ok and t['clean']
        steps = {now[a] - last[a] for a in now} if now and last and now.keys() == last.keys() else set()
        if ok and 1 in steps and steps <= {0, 1}:      # a part that runs counts one, an off part (a set's) stands still
            pairs += 1
        last = now if ok else {}
    return dict(polls=len(cap['frames']), torn=cap['torn'], tasks=kinds, consecutive=pairs)


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=30.0)
    c.add_argument('--slot', type=int)
    c.add_argument('--press', default='', help="pad presses 'start:bits:seconds[:player],...' (0x8000 Start; '@start' counts from the first glare task)")
    c.add_argument('--free-play', action='store_true', help='set FREE PLAY first (u32 1 at 0x528d98), so Start needs no credit')
    c.add_argument('--goto', default='', help="'id:seconds,...': walk P1's select cursor to each fighter id and stay (needs --image)")
    c.add_argument('--image', help='the B03 image (work/ghidra/b03/sc3game_B03.bin): the select grid for --goto')
    c.add_argument('--out', required=True)
    s = sub.add_parser('summary')
    s.add_argument('capture')
    k = sub.add_parser('compact', help='drop the repeated polls of an older capture in place')
    k.add_argument('capture')
    a = ap.parse_args(argv)
    if a.cmd == 'capture':
        from pine_dump import Pine
        walker = None
        if a.goto:
            if not a.image:
                ap.error('--goto needs --image')
            with open(a.image, 'rb') as f:
                walker = Walker(parse_goto(a.goto), *select_grid(f.read()))
        pine = Pine(a.slot)
        try:
            cap = capture(pine, a.seconds, parse_presses(a.press), a.free_play, walker)
        finally:
            pine.close()
        with open(a.out, 'w') as f:
            json.dump(cap, f)
        log.info('%s -> %s', json.dumps(summary(cap)), a.out)
        return 0 if cap['frames'] else 1
    with open(a.capture) as f:
        cap = json.load(f)
    if a.cmd == 'compact':
        cap = compact(cap)
        with open(a.capture, 'w') as f:
            json.dump(cap, f)
    rep = summary(cap)
    log.info(json.dumps(rep, indent=1))
    return 0 if rep['consecutive'] else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
