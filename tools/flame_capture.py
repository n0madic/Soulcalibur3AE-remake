#!/usr/bin/env python3
"""Ground-truth capture of Inferno's flames (docs/formats/stage-geometry.md 3.1 type 18) from a running PCSX2x6 (B03) via PINE, for
remake/tests/test_inferno_flames.gd (SC3_FLAME_CAPTURE).

It puts Inferno (fighter id 0x13) into the next attract bout (tools/pad_script.py `force_fighters_early`: start it right after the
emulator) and from that bout's load on waits for the tasks his model brings (FUN_002f0880), then reads after every tick's end
(tools/motion_capture.py `tick_end`):
* `clock`: the words 0x398f70 .. 0x398fab (B03): the frame time, the VSync count +0x20, the three-phase counters +0x38 / +0x39;
* `fighter`: P1's +0x2334 (drawn), +0x3a58 (the hits taken), the root, the matrix arrays' index +0xb90 and the slots 0 .. 24 of all
  three arrays (`arrays`), whose array +0xb94 the flames read;
* `tasks`: every task by address (TASK_SIZE bytes): the 23 flames KN_FLAME, their floor glows FLR, the particle pool `child`, FLAME and
  the four lights (the light object at +0x90);
* `sprites` / `speeds`: the pool's buffers *(+0x5c) (184 sprite records of 0x50 bytes) and *(+0xdc) (184 velocities and lives).
Blocks are raw (base64).  A frame whose reads did not end before the next tick is left out (`torn`).

    python3 -I tools/flame_capture.py capture --frames 900 --out work/captures/flame_attract1.json [--force STAGE]
    python3 -I tools/flame_capture.py summary work/captures/flame_attract1.json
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
import numpy as np  # noqa: E402

import draw_records  # noqa: E402
from motion_capture import tick_done, tick_end, tick_words  # noqa: E402
from pine_dump import Pine  # noqa: E402
from swing_capture import BUILDS as FIGHTERS, F_COUNTER, Batch, read  # noqa: E402

log = logging.getLogger('flame_capture')

SHIFT = -0x600                           # B03's data against A10's
INFERNO = 0x13
FOE = 1
## The tasks' vtables (B03): name -> address.  The lights' parent (0x4bbe18) ends in its first update.
VTABLES = dict(light=0x4bbde8, flame=0x4bbe48, pool=0x4bbe78, glow=0x4bbea8, root=0x4bbed8)
COUNTS = dict(light=4, flame=23, pool=1, glow=23, root=1)
TASK_VTABLE = 0x4c
TASK_SIZE = 0x180
HEAP = (0x500000, 0x1000000)
SCAN_STEP = 0x40000
CLOCK, CLOCK_SIZE = 0x398f70, 0x40
F_ID, F_DRAWN, F_HITS, F_ROOT = 0x2320, 0x2334, 0x3a58, 0x4420
F_ARRAY, F_ARRAYS, ARRAY_SIZE = 0xb90, 0x54d0, 0x4000
SLOTS = 25
POOL_SPRITES, POOL_SPEEDS = 0x5c, 0xdc
PARTICLES, SPRITE_SIZE, SPEED_SIZE = 184, 0x50, 0x10
S_ALPHA, S_HALF, S_CELL, S_SHOWN, S_MIRROR = 0x2c, 0x30, 0x48, 0x4c, 0x4d
FLAME_SPRITE, GLOW_AT, GLOW_SIZE = 0x70, 0xb0, 0x80
T_FLAGS, T_HIDDEN = 0xc, 0xc00           # the flags FLAME's update gives its tasks while he is not drawn
## The packets' colour bytes (of 128): the flames', the particles'; the flip-book's cells a side
FLAME_RGB, SPARK_RGB = (128, 60, 38), (128, 85, 64)
GRID = 8


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def u32(b: bytes, o: int) -> int:
    return struct.unpack_from('<I', b, o)[0]


def scan(blk: bytes, base: int, vtables: dict[str, int] | None = None) -> dict[int, str]:
    """{task address: name} of the tasks whose vtable word lies in `blk`, read at `base`."""
    out = {}
    for name, v in (vtables or VTABLES).items():
        word, o = struct.pack('<I', v), -1
        while (o := blk.find(word, o + 1)) >= 0:
            if o % 4 == 0:
                out[base + o - TASK_VTABLE] = name
    return out


def complete(tasks: dict[int, str]) -> bool:
    """Whether every task Inferno's model brings is there."""
    names = list(tasks.values())
    return all(names.count(k) >= n for k, n in COUNTS.items())


def of_memory(ee: bytes) -> dict[str, Any] | None:
    """The flames of a save state's EE memory (tools/state_capture.py extract, remake/tests/render_state.gd), None without any or while
    he is not drawn: `flames` and `sparks` (the particles shown) = [x, y, z, half size, alpha, cell, mirror], `glows` = [x, y, z, side]."""
    tasks = scan(ee[HEAP[0]:HEAP[1]], HEAP[0])
    if not complete(tasks):
        return None
    of = {n: sorted(a for a, k in tasks.items() if k == n) for n in COUNTS}
    if any(struct.unpack_from('<H', ee, a + T_FLAGS)[0] & T_HIDDEN for a in of['flame']):
        return None

    def sprite(at: int) -> list[Any]:
        return [*struct.unpack_from('<3f', ee, at), *struct.unpack_from('<f', ee, at + S_HALF), *struct.unpack_from('<f', ee, at + S_ALPHA),
                struct.unpack_from('<H', ee, at + S_CELL)[0], ee[at + S_MIRROR]]
    pool = u32(ee, of['pool'][0] + POOL_SPRITES)
    return dict(flames=[sprite(a + FLAME_SPRITE) for a in of['flame']],
                sparks=[sprite(pool + SPRITE_SIZE * i) for i in range(PARTICLES) if ee[pool + SPRITE_SIZE * i + S_SHOWN]],
                glows=[[*struct.unpack_from('<3f', ee, a + GLOW_AT), *struct.unpack_from('<f', ee, a + GLOW_SIZE)] for a in of['glow']])


def is_flame(p: dict[str, Any]) -> bool:
    """Whether a packet of draw_records.picture_strips is one of the flames' or the particles' sprites."""
    if not p.get('sprite') or p['texture'] is not None or p['alpha'] != draw_records.ADD_ALPHA:
        return False
    return _rgb(p) in (FLAME_RGB, SPARK_RGB)


def _rgb(p: dict[str, Any]) -> tuple[int, ...]:
    return tuple(int(round(float(c) * draw_records.COLOUR_ONE)) for c in draw_records.strip_vertices(p)[0][2][:3])


def of_packets(packets: list[dict[str, Any]], viewproj: np.ndarray, proj: np.ndarray, across: float) -> dict[str, Any]:
    """The flames and particles the picture's frame drew, as of_memory gives the state's, whose tasks have stepped on since (another
    cell, another place): from its sprite packets (draw_records.picture_strips), their middle put back into the world through `viewproj`
    (row vectors) at the w the GS Z holds; `across`: the pixels a unit is wide at w = 1 (the context's focal x its x aspect).  The floor glows follow from the flames (InfernoFlames._glow): their clipped packets are
    not read."""
    back = np.linalg.inv(viewproj.astype(np.float64))
    out: dict[str, Any] = dict(flames=[], sparks=[])
    for p in packets:
        if not is_flame(p):
            continue
        vs = draw_records.strip_vertices(p)
        (x0, y0, z), (x1, y1, _) = vs[0][0], vs[3][0]
        z += 0.5                                         # the field is cut to a whole number
        w = float(proj[3][2] / (z - proj[2][2]))
        x, y = (x0 + x1) / 2 + draw_records.XY_OFFSET[0], (y0 + y1) / 2 + draw_records.XY_OFFSET[1]
        at = (np.array([x * w, y * w, z * w, w]) @ back)[:3]
        (u0, v0), (u1, v1) = vs[0][1], vs[3][1]
        cell = int((u0 + u1) / 2 * GRID) + GRID * int((v0 + v1) / 2 * GRID)
        out['flames' if _rgb(p) == FLAME_RGB else 'sparks'].append(
            [*map(float, at), (x1 - x0) / 2 * w / across, float(vs[0][2][3]) + 0.5 / draw_records.COLOUR_ONE, cell, int(u0 > u1)])
    return out


def find_tasks(pine, timeout: float) -> dict[int, str]:
    t0 = time.time()
    while time.time() - t0 < timeout:
        tasks: dict[int, str] = {}
        for a in range(HEAP[0], HEAP[1], SCAN_STEP):
            tasks.update(scan(read(pine, a, SCAN_STEP), a))
        if complete(tasks):
            return tasks
    raise TimeoutError('no flames in %.0f s' % timeout)


def capture(pine, frames: int, timeout: float) -> dict[str, Any]:
    p1 = FIGHTERS['B03']['fighters'][0]
    tasks = find_tasks(pine, timeout)
    log.info('%d tasks', len(tasks))
    pool = next(a for a, n in tasks.items() if n == 'pool')
    out: list[dict[str, Any]] = []
    torn, last, t0 = 0, -1, time.time()
    while len(out) < frames and time.time() - t0 < timeout:
        tick_end(pine, SHIFT)
        b = Batch()
        b.add('c0', p1 + F_COUNTER, 4)
        b.add('clock', CLOCK, CLOCK_SIZE)
        b.add('id', p1 + F_ID, 4)
        b.add('drawn', p1 + F_DRAWN, 4)
        b.add('hits', p1 + F_HITS, 4)
        b.add('root', p1 + F_ROOT, 0x10)
        b.add('index', p1 + F_ARRAY, 8)
        for i in range(3):
            b.add(('array', i), p1 + F_ARRAYS + ARRAY_SIZE * i, 0x40 * SLOTS)
        for t in tasks:
            b.add(('t', t), t, TASK_SIZE)
        b.add('heads', pool + POOL_SPRITES, POOL_SPEEDS + 4 - POOL_SPRITES)
        blk = b.run(pine)
        sprites, speeds = u32(blk['heads'], 0), u32(blk['heads'], POOL_SPEEDS - POOL_SPRITES)
        b = Batch()
        if sprites and speeds:                          # the model's end frees them, the tasks' vtables still there
            b.add('sprites', sprites, PARTICLES * SPRITE_SIZE)
            b.add('speeds', speeds, PARTICLES * SPEED_SIZE)
        b.add('c1', p1 + F_COUNTER, 4)
        b.add('vsync', CLOCK + 0x20, 4)
        tick_words(b, SHIFT)
        end = b.run(pine)
        vsync = u32(blk['clock'], 0x20)
        if vsync == last:
            continue
        if blk['c0'] != end['c1'] or u32(end['vsync'], 0) != vsync or not tick_done(end):
            torn += 1
            continue
        if not (sprites and speeds) or any(u32(blk[('t', t)], TASK_VTABLE) != VTABLES[n] for t, n in tasks.items()):
            log.info('the model went after %d frames', len(out))
            break
        last = vsync
        out.append(dict(vsync=vsync, counter=u32(blk['c0'], 0), clock=b64(blk['clock']), id=struct.unpack_from('<h', blk['id'])[0],
                        drawn=u32(blk['drawn'], 0), hits=struct.unpack('<i', blk['hits'])[0],
                        root=list(struct.unpack('<4f', blk['root'])), index=u32(blk['index'], 0), array=u32(blk['index'], 4),
                        arrays=[b64(blk[('array', i)]) for i in range(3)],
                        tasks={'%x' % t: b64(blk[('t', t)]) for t in tasks},
                        sprites=b64(end.get('sprites', b'')), speeds=b64(end.get('speeds', b''))))
    return dict(build='B03', fighter=p1, tasks={'%x' % t: n for t, n in tasks.items()}, torn=torn, frames=out)


def summary(cap: dict[str, Any]) -> str:
    names = list(cap['tasks'].values())
    fr = cap['frames']
    gaps = sum(1 for a, b in zip(fr, fr[1:]) if b['vsync'] != a['vsync'] + 1)
    return '%d frames (%d torn, %d gaps), %d drawn, hits up to %d; tasks %s' % (
        len(fr), cap['torn'], gaps, sum(1 for f in fr if f['drawn']), max((f['hits'] for f in fr), default=0),
        ', '.join('%s %d' % (k, names.count(k)) for k in COUNTS))


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--frames', type=int, default=900)
    c.add_argument('--timeout', type=float, default=180.0)
    c.add_argument('--force', type=int, help='the stage id of that bout (tools/stage_capture.py)')
    c.add_argument('--foe', type=lambda v: int(v, 0), default=FOE, help="the other fighter's id")
    c.add_argument('--out', required=True)
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.path) as f:
            log.info(summary(json.load(f)))
        return 0
    from pad_script import force_fighters_early
    pine = Pine()
    try:
        if not force_fighters_early(pine, dict(fighters=[INFERNO, a.foe]), a.timeout):
            raise RuntimeError('no attract bout picked in %.0f s' % a.timeout)
        if a.force is not None:
            from stage_capture import force_stage
            log.info('forced stage %d over %d', a.force, force_stage(pine, 'B03', a.force, a.timeout))
        cap = capture(pine, a.frames, a.timeout)
    finally:
        pine.close()
    cap['stage'] = a.force
    with open(a.out, 'w') as f:
        json.dump(cap, f)
    log.info(summary(cap))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
