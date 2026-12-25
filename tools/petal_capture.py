#!/usr/bin/env python3
"""Ground-truth capture of the cherry blossoms (stage effect type 0: Kuroko, its petals Sakura and their shadows Kuro,
docs/formats/stage-geometry.md 3.1 "Cherry blossoms") from a running PCSX2x6 (B03) via PINE, for remake/tests/test_petals.gd
(SC3_PETAL_CAPTURE).

It forces the stage of the next attract bout (tools/stage_capture.py `force_stage`: 20 = a4/0358, 29 = a4/0508), waits for Kuroko
and then reads after every tick's end (tools/motion_capture.py `tick_end`):
* `tasks`: the blocks of every live task of the three classes by address (TASK_SIZE bytes; the pool's slots are looked through
  each frame, so new ones are there from their first frame on);
* `counter`: the first fighter's frame counter (+0x4388): a vsync can hold no logic frame or two;
* `phase`, `shown`: the battle phase, the stage model's shown flag and both fighters' (what the shadows' light is taken from);
* `dirs`, `colours`: the evaluator's shadow directions (+0x710) and colours (+0x1510) of its channels 0 .. 2;
* `view`: the root's world-to-view matrix (*(context +0x44c)), which the spawner reads;
* `root` / `emitters`: the wind root and its emitters (tools/wind_capture.py).
Blocks are raw (base64).  A frame whose reads did not end before the next tick is left out (`torn`).

    python3 -I tools/petal_capture.py capture --stage 20 --frames 900 --out work/captures/petals_0358.json
    python3 -I tools/petal_capture.py summary work/captures/petals_0358.json
    python3 -I tools/petal_capture.py state --stage 29 --seen 12 --slot 10 --out work/captures/states_petals/p0508.p2s
        (a save state of the first frame with that many petals on the picture, through the emulator's `slot`, for
        tools/state_capture.py `extract` and tools/test_petal_capture.py's SC3_PETAL_STATES)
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
import legend_capture as L  # noqa: E402
import wind_capture as W  # noqa: E402
from motion_capture import TICK_WORDS, tick_done, tick_end, tick_words  # noqa: E402
from pine_dump import Pine  # noqa: E402
from state_capture import keep_state  # noqa: E402
from swing_capture import Batch, F_COUNTER, read  # noqa: E402

log = logging.getLogger('petal_capture')

HALF_TAN = 224.0 / 617.68                # the bouts' GameCamera (its projection distance +4): the half height of a picture 1 m away
ASPECT = 4.0 / 3.0
SHIFT = -0x600                           # B03's data against A10's
VTABLES = {0x4b1bc0: 'kuroko', 0x4b1b90: 'petal', 0x4b1b60: 'shadow'}
TASK_SIZE = 0x150
P_PLACE, P_ALPHA = 0xc0, 0xfc
T_FLAGS, T_VTABLE, T_ID, T_CHILDREN = 0xc, 0x4c, 0x34, 0x30
VSYNC = 0x398f90
PHASE, STAGE_MODEL, FIGHTERS, F_MODEL, M_SHOWN = 0x419728, 0x4196b4, 0x41ad10, 0x22d0, 0x69
EVALUATOR, E_DIRS, E_COLOURS, CHANNELS = 0x39b574, 0x710, 0x1510, 3
CONTEXT, C_VIEW = 0x398408, 0x44c
WIND = W.BUILDS['B03']


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def live(heads: bytes) -> dict[int, str]:
    """{pool slot: class} of the pool's heads (8 bytes at +8 and 8 at +0x48 of each slot in turn)."""
    out = {}
    for i in range(len(heads) // 16):
        flags = struct.unpack_from('<H', heads, 16 * i + T_FLAGS - 8)[0]
        name = VTABLES.get(struct.unpack_from('<I', heads, 16 * i + 8 + T_VTABLE - 0x48)[0])
        if name and flags != L.FREE:
            out[i] = name
    return out


def pointers(pine: Pine) -> dict[str, int]:
    """The addresses that stand still in a bout."""
    b = Batch()
    b.add('pool', L.MANAGER_PTR, 4)
    b.add('fighters', FIGHTERS, 8)
    b.add('evaluator', EVALUATOR, 4)
    b.add('context', CONTEXT, 4)
    r = b.run(pine)
    f = struct.unpack('<2I', r['fighters'])
    return dict(pool=(W.u32(r['pool'], 0) + L.POOL_ALIGN) & ~0xf, f0=f[0], f1=f[1], evaluator=W.u32(r['evaluator'], 0),
                context=W.u32(r['context'], 0))


def sample(pine: Pine, at: dict[str, int], known: list[int], ran: bytes) -> dict[str, Any] | None:
    """One frame, None when the next tick began before its reads ended.  `known`: the last frame's wind emitters; `ran`: the count
    `tick_end` gave, which the next tick's first step moves on.  Regression: without it a frame held the next tick's wind (`tick_done`
    is true in the wait for the VSync, in which that tick begins)."""
    b = Batch()
    b.add('vsync', VSYNC, 4)
    b.add('counter', at['f0'] + F_COUNTER, 4)
    for i in range(L.TASKS):
        b.add(('f', i), at['pool'] + L.TASK_SIZE * i + 8, 8)
        b.add(('v', i), at['pool'] + L.TASK_SIZE * i + 0x48, 8)
    b.add('phase', PHASE, 4)
    b.add('stage', STAGE_MODEL, 4)
    b.add('m0', at['f0'] + F_MODEL, 4)
    b.add('m1', at['f1'] + F_MODEL, 4)
    b.add('dirs', at['evaluator'] + E_DIRS, 0x10 * CHANNELS)
    b.add('colours', at['evaluator'] + E_COLOURS, 0x10 * CHANNELS)
    b.add('view', at['context'] + C_VIEW, 4)
    b.add('wind', WIND['root'], 4)
    a = b.run(pine)
    slots = live(b''.join(a[('f', i)] + a[('v', i)] for i in range(L.TASKS)))
    b = Batch()
    for i in slots:
        b.add(('t', i), at['pool'] + L.TASK_SIZE * i, TASK_SIZE)
    models = [W.u32(a[k], 0) for k in ('stage', 'm0', 'm1')]
    for k, m in enumerate(models):
        if m:
            b.add(('shown', k), m + M_SHOWN, 1)
    b.add('view', W.u32(a['view'], 0), 0x40)
    root = W.u32(a['wind'], 0)
    if root:
        b.add('root', root, W.ROOT_SIZE)
    for e in known:
        b.add(('e', e), e, W.EMITTER_SIZE)
    r = b.run(pine)
    emitters, e = [], W.u32(r['root'], W.R_LIST) if root else 0
    while e and len(emitters) < W.MAX_EMITTERS:
        raw = r[('e', e)] if ('e', e) in r else read(pine, e, W.EMITTER_SIZE)
        emitters.append((e, raw))
        e = W.u32(raw, W.E_NEXT)
    known[:] = [x for x, _ in emitters]
    b = Batch()
    b.add('vsync', VSYNC, 4)
    b.add('counter', at['f0'] + F_COUNTER, 4)            # two logic frames can run in one vsync
    tick_words(b, SHIFT)
    end = b.run(pine)
    if end['vsync'] != a['vsync'] or end['counter'] != a['counter'] or end[('tick', TICK_WORDS[1])] != ran or not tick_done(end):
        return None
    return dict(vsync=W.u32(a['vsync'], 0), counter=W.u32(a['counter'], 0), phase=struct.unpack('<i', a['phase'])[0],
                shown=[r[('shown', k)][0] if m else 0 for k, m in enumerate(models)], dirs=b64(a['dirs']), colours=b64(a['colours']),
                view=b64(r['view']), root=b64(r.get('root', b'')), emitters=b64(b''.join(struct.pack('<I', x) + raw for x, raw in emitters)),
                tasks=[[at['pool'] + L.TASK_SIZE * i, n, b64(r[('t', i)])] for i, n in slots.items()])


def capture(pine: Pine, frames: int, timeout: float) -> dict[str, Any]:
    t0 = time.time()
    at = pointers(pine)
    known: list[int] = []
    out: list[dict[str, Any]] = []
    torn = 0
    while len(out) < frames and time.time() - t0 < timeout:
        s = sample(pine, at, known, tick_end(pine, SHIFT))
        if s is None:
            torn += 1
        elif not any(n == 'kuroko' for _, n, _ in s['tasks']):
            if out:
                log.info('Kuroko went after %d frames', len(out))
                break
            at = pointers(pine)
        elif not out or s['vsync'] != out[-1]['vsync']:
            out.append(s)
    return dict(build='B03', torn=torn, frames=out)


def seen(frame: dict[str, Any], half_tan: float = HALF_TAN) -> list[float]:
    """The view depths in metres of the frame's petals on the picture that are more than half opaque, the nearest first."""
    m = struct.unpack('<16f', base64.b64decode(frame['view']))
    out = []
    for _, name, raw in frame['tasks']:
        if name != 'petal':
            continue
        b = base64.b64decode(raw)
        p, alpha = struct.unpack_from('<3f', b, P_PLACE), struct.unpack_from('<f', b, P_ALPHA)[0]
        x, y, z = (sum(p[i] * m[4 * i + j] for i in range(3)) + m[12 + j] for j in range(3))
        if z > 0 and abs(x) < z * half_tan * ASPECT and abs(y) < z * half_tan and alpha > 0.5:
            out.append(z)
    return sorted(out)


def state(pine: Pine, want: int, slot: int, path: str, timeout: float) -> bool:
    """Saves the first frame with `want` petals on the picture; False without one."""
    t0 = time.time()
    at = pointers(pine)
    known: list[int] = []
    while time.time() - t0 < timeout:
        s = sample(pine, at, known, tick_end(pine, SHIFT))
        if s is None:
            continue
        if not any(n == 'kuroko' for _, n, _ in s['tasks']):
            at = pointers(pine)
            continue
        depths = seen(s)
        if len(depths) >= want:
            log.info('phase %d, %d petals on the picture, the nearest %.1f m away', s['phase'], len(depths), depths[0])
            return keep_state(pine, slot, path)
    return False


def summary(cap: dict[str, Any]) -> str:
    fr = cap['frames']
    if not fr:
        return 'no frames'
    count = lambda f, name: sum(1 for t in f['tasks'] if t[1] == name)  # noqa: E731
    gaps = sum(1 for a, b in zip(fr, fr[1:]) if b['vsync'] != a['vsync'] + 1)
    lines = ['%d frames (%d torn, %d gaps)' % (len(fr), cap['torn'], gaps)]
    for f in fr[::max(1, len(fr) // 20)]:
        lines.append('vsync %d phase %d shown %s: %d petals, %d shadows' % (f['vsync'], f['phase'], f['shown'], count(f, 'petal'), count(f, 'shadow')))
    return '\n'.join(lines)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--stage', type=int, default=20, help='the stage id of the bout')
    c.add_argument('--frames', type=int, default=900)
    c.add_argument('--timeout', type=float, default=240.0)
    c.add_argument('--out', required=True)
    t = sub.add_parser('state')
    t.add_argument('--stage', type=int, default=20)
    t.add_argument('--seen', type=int, default=1, help='the petals on the picture')
    t.add_argument('--slot', type=int, default=10)
    t.add_argument('--timeout', type=float, default=240.0)
    t.add_argument('--out', required=True)
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.path) as f:
            log.info(summary(json.load(f)))
        return 0
    from stage_capture import force_stage
    pine = Pine()
    try:
        log.info('forced stage %d over %d', a.stage, force_stage(pine, 'B03', a.stage, a.timeout))
        if a.cmd == 'state':
            os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
            return 0 if state(pine, a.seen, a.slot, a.out, a.timeout) else 1
        cap = capture(pine, a.frames, a.timeout)
    finally:
        pine.close()
    cap['stage'] = a.stage
    with open(a.out, 'w') as f:
        json.dump(cap, f)
    log.info(summary(cap))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
