#!/usr/bin/env python3
"""Ground-truth capture of the light evaluation (root-a4.md 4.1) from a running PCSX2x6 via PINE (tools/pine_dump.py).

Once per capture: the VU1 program flag tables of FUN_00109b88 (A10 0x392180 / 0x3921b0 / 0x3921e0 / 0x392210 and the pointer
table 0x392390; filled at run time) and, per channel of the light list object (*0x39bb70), its nodes (+0x00..+0x3f) and their
light objects (0xf0 bytes, FUN_00142248).  Per frame: the P1 frame counter (before and after), both fighters' root positions
(fighter +0x4420), the render context head (+0x000..+0x600, `ctx`) with its view matrix (*+0x44c), the view globals 0x398a20..0x398a4f,
the vector 0x39bb80, the scene's instance-motion matrices *(ctx+0x414) = M^-1 and *(ctx+0x418) = M (FUN_00162cc8; `scene`, 0x80
bytes, only on stages with an instance motion: the light directions turn by M^-1), the light objects and list nodes of channels 0..2 (`lights` / `nodes`, by address), the lists of those
channels walked again (`lists`: effect lights come and go), `clean` when the counter, the evaluator's stamps, the camera angles and
the evaluation's outputs (`EVAL_OUT`) read again after everything are unchanged (PINE reads while the game runs, so a frame can mix a
tick's halves; FUN_00145378 writes a channel's stamp first, so a read that caught it half way holds the new stamp with old blocks:
light_attract7 frames 1431 / 1588 / 1875, which only the re-read of the outputs tells) and the light evaluator object (*0x39bb74, +0x000..+0x1a00: +0x5f0 camera angles, +0x600 channel points,
+0x910 + 0xc0 ch the blocks FUN_00145378 writes, +0x1690 + 0x20 ch the smoothing state, +0x1890 the dirty mask, +0x18d0 the
frame stamps).  Blocks are stored raw (base64).  B03 = A10 data - 0x600 (docs/10-b03-differences.md).

    python3 -I tools/light_capture.py capture --frames 300 --out work/captures/light_attract.json [--build B03]
        [--force STAGE [--layout N]]   (an attract bout on that stage; 35 = a4/0592 with lightning, LgtLight read every frame)
        [--tasks 0x4b2490,...]          (tasks found by their A10 vtable and read every frame; 18 = a4/0324 has the meteor,
                                         13 = 0236 the two point lights 0x4b2250 of its clip player 0x4b2280 and their dark
                                         copies 0x4b2220; Abyss his five dark lights 0x4b21f0)
        [--fighters 0x26,0x1]           (that attract bout between these fighter ids: 0x26 = Abyss)
    python3 -I tools/light_capture.py summary work/captures/light_attract.json
"""
import argparse
import base64
import json
import os
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from motion_capture import tick_end  # noqa: E402
from pine_dump import Pine  # noqa: E402
from swing_capture import BUILDS as FIGHTERS, F_COUNTER, Batch, read  # noqa: E402

A10 = dict(lists=0x39bb70, evaluator=0x39bb74, prog_tables=0x392180, prog_size=0x2a0, stage_var=0x419c8c, layout_var=0x419c90,
           ctx_ptr=0x398a08, view_globals=0x398a20, sun=0x39bb80, lgt_light=0x3dcc08)
LGT_SIZE = 0xb0                          # the lightning's LgtLight task (FUN_00159780 / FUN_00159990): +0x50 .. +0xac
TASK_VTABLE = 0x4c                       # a task's vtable pointer (sc3_task_create)
TASK_SIZE = 0x180                        # bytes read of every watched task (the meteor's points end at +0x170)
HEAP = (0x500000, 0x1000000)             # where the tasks are searched for
CTX_SIZE = 0x600                         # render context +0x410 (flags), +0x414 / +0x418 (matrices), +0x44c (view), +0x480 (camera position), +0x5d0 / +0x5d4 (camera pitch / yaw)
SCENE = (0x414, 0x418)                   # render context: pointers to the instance motion's M^-1 and M (FUN_00162cc8), 0 without
VIEW_GLOBALS = 0x30                      # 0x398a20 .. 0x398a4f (0x398a40: the view direction FUN_00145378 dots with)
LIGHT_CHANNELS = 3                       # channels whose light objects are read every frame (background, P1, P2)
DATA_SHIFT = {'A10': 0, 'B03': -0x600}
CHANNELS = 16
NODE_NEXT, NODE_LIGHT, NODE_SIZE = 0x18, 0x30, 0x40
LIGHT_SIZE = 0xf0
EVAL_SIZE = 0x1a00
F_ROOT = 0x4420
F_DISTANCE = 0x3b30                      # the fighters' distance
F_ARRAY, F_ARRAYS, ARRAY_SIZE = 0xb90, 0x54d0, 0x4000  # the newest matrix array's index, the three arrays
BODY_ROW = 3 * 0x40 + 0x30               # slot 3's translation: the matrix 1 of the body's model task, whose array starts at slot 2
MAX_NODES = 64
POOL_MARGIN = 32                         # nodes read past the ones on the lists at the start
STAMPS = 0x18d4                          # evaluator +0x18d4 + 4 ch: the frame each channel was last evaluated on
CAM_ANGLES = 0x5d0                       # render context +0x5d0 / +0x5d4: the camera's pitch and yaw (turns)
# the evaluation's outputs for channels 0..2, read again to close a frame: slot states (+0x174 + 0x30 ch), blocks (+0x910 + 0xc0 ch),
# the dominant light's state (+0x1690 + 0x20 ch)
EVAL_OUT = ((0x174, 0x30 * LIGHT_CHANNELS), (0x910, 0xc0 * LIGHT_CHANNELS), (0x1690, 0x20 * LIGHT_CHANNELS))


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def frame_clean(blk, end) -> bool:
    """Neither the tick nor an evaluation ran while the frame was read: the counter, the stamps, the camera angles, the
    evaluation's outputs and the watched tasks read again at the end (`end`) equal the frame's reads (`blk`)."""
    ev = blk['eval']
    return (blk['c1'] == end['c2'] and end['stamps'] == ev[STAMPS:STAMPS + 0x40]
            and end['cam'] == blk['ctx'][CAM_ANGLES:CAM_ANGLES + 8]
            and all(end[('out', o)] == ev[o:o + size] for o, size in EVAL_OUT)
            and all(v == blk[k] for k, v in end.items() if k[0] == 't'))


def addrs(build):
    s = DATA_SHIFT[build]
    return {k: (v + s if k not in ('prog_size',) else v) for k, v in A10.items()}


def lights(pine, lists, channels=CHANNELS, rd=read):
    """{channel: [(node bytes, light bytes)]} walking every channel's list; `rd(pine, address, size)` reads (a save state's
    EE memory instead of PINE: tools/state_capture.py)."""
    obj = u32(rd(pine, lists, 4), 0)
    heads = rd(pine, obj, 4 * CHANNELS)
    out = {}
    for ch in range(channels):
        node, items = u32(heads, 4 * ch), []
        while node and len(items) < MAX_NODES:
            nb = rd(pine, node, NODE_SIZE)
            light = u32(nb, NODE_LIGHT)
            lb = rd(pine, light, LIGHT_SIZE) if light else b''
            items.append(dict(node=node, light=light, node_bytes=base64.b64encode(nb).decode(),
                              light_bytes=base64.b64encode(lb).decode()))
            node = u32(nb, NODE_NEXT)
        if items:
            out[ch] = items
    return obj, out


def walk_pool(heads: bytes, pool: bytes, base: int, channels: int = CHANNELS) -> dict[int, list[tuple[int, int, bytes]]] | None:
    """{channel: [(node, light, node bytes)]} of the lists whose head pointers are `heads`, from the bytes `pool` read at `base`;
    None when a node lies outside them."""
    out = {}
    for ch in range(channels):
        node, items = u32(heads, 4 * ch), []
        while node and len(items) < MAX_NODES:
            o = node - base
            if not 0 <= o <= len(pool) - NODE_SIZE:
                return None
            nb = pool[o:o + NODE_SIZE]
            items.append((node, u32(nb, NODE_LIGHT), nb))
            node = u32(nb, NODE_NEXT)
        out[ch] = items
    return out


def find_tasks(pine, vtables, lo=HEAP[0], hi=HEAP[1], step=0x40000):
    """Tasks whose vtable (+0x4c) is one of `vtables` (data addresses of the build), by a scan of EE RAM."""
    want = set(vtables)
    out = {}
    for a in range(lo, hi, step):
        blk = read(pine, a, step)
        for o in range(0, step, 4):
            v = u32(blk, o)
            if v in want and a + o >= TASK_VTABLE:
                out[a + o - TASK_VTABLE] = v
    return out


def capture(pine, build, frames, timeout, vtables=()) -> dict[str, Any]:
    A = addrs(build)
    p1, p2 = FIGHTERS[build]['fighters']
    tables = read(pine, A['prog_tables'], A['prog_size'])
    stage = struct.unpack('<2I', read(pine, A['stage_var'], 8))
    lists_obj, chans = lights(pine, A['lists'])
    ev = u32(read(pine, A['evaluator'], 4), 0)
    ctx = u32(read(pine, A['ctx_ptr'], 4), 0)
    objs = sorted({i['light'] for ch in range(LIGHT_CHANNELS) for i in chans.get(ch, []) if i['light']})
    nodes = sorted({i['node'] for ch in range(LIGHT_CHANNELS) for i in chans.get(ch, [])})
    pool = (min(nodes) - POOL_MARGIN * NODE_SIZE, max(nodes) + POOL_MARGIN * NODE_SIZE)   # the nodes' pool: one block of NODE_SIZE steps
    view_ptr = u32(read(pine, ctx + 0x44c, 4), 0)
    head = read(pine, ctx + SCENE[0], 8)
    scene = [u32(head, 0), u32(head, 4)]
    lgt = u32(read(pine, A['lgt_light'], 4), 0)            # 0 on stages without lightning
    shift = DATA_SHIFT[build]
    tasks = find_tasks(pine, [v + shift for v in vtables]) if vtables else {}
    seen, out, torn, t0 = set(), [], 0, time.time()
    while len(out) < frames and time.time() - t0 < timeout:
        tick_end(pine, shift)
        b = Batch()
        b.add('c0', p1 + F_COUNTER, 4)
        b.add('roots', p1 + F_ROOT, 0x10)
        b.add('roots2', p2 + F_ROOT, 0x10)
        for s, f in enumerate((p1, p2)):
            b.add(('dist', s), f + F_DISTANCE, 4)
            b.add(('array', s), f + F_ARRAY, 4)
            for i in range(3):
                b.add(('body', s, i), f + F_ARRAYS + ARRAY_SIZE * i + BODY_ROW, 0x10)
        b.add('eval', ev, EVAL_SIZE)
        b.add('ctx', ctx, CTX_SIZE)
        b.add('globals', A['view_globals'], VIEW_GLOBALS)
        b.add('sun', A['sun'], 0x10)
        if view_ptr:
            b.add('view', view_ptr, 0x40)
        for i, sp in enumerate(scene):
            if sp:
                b.add(('s', i), sp, 0x40)
        if lgt:
            b.add('lgt', lgt, LGT_SIZE)
        for t in tasks:
            b.add(('t', t), t, TASK_SIZE)
        b.add('heads', lists_obj, 4 * LIGHT_CHANNELS)
        b.add('pool', pool[0], pool[1] - pool[0])
        blk = b.run(pine)
        now = walk_pool(blk['heads'], blk['pool'], pool[0], LIGHT_CHANNELS)
        if now is None:                                       # a node past the pool's known part: read more of it
            pool = (pool[0] - POOL_MARGIN * NODE_SIZE, pool[1] + POOL_MARGIN * NODE_SIZE)
            torn += 1
            continue
        b = Batch()                                           # the lists change (effect lights come and go)
        for o in sorted({i[1] for items in now.values() for i in items} | set(objs)):
            b.add(o, o, LIGHT_SIZE)
        b.add('c1', p1 + F_COUNTER, 4)
        blk.update(b.run(pine))
        if u32(blk['ctx'], 0x44c) != view_ptr:                 # the view matrix moved: read it again, the frame is not clean
            view_ptr = u32(blk['ctx'], 0x44c)
            blk['view'] = read(pine, view_ptr, 0x40) if view_ptr else b''
            blk['c1'] = b''
        now_scene = [u32(blk['ctx'], o) for o in SCENE]
        if now_scene != scene:                                # the scene's matrices moved (a new stage): read them again
            scene = now_scene
            for i, sp in enumerate(scene):
                blk[('s', i)] = read(pine, sp, 0x40) if sp else b''
            blk['c1'] = b''
        e = Batch()                                           # clean: neither the tick nor an evaluation ran during the reads
        e.add('c2', p1 + F_COUNTER, 4)
        e.add('stamps', ev + STAMPS, 0x40)
        e.add('cam', ctx + CAM_ANGLES, 8)                   # the camera moves at the end of a tick, after the evaluation
        for o, size in EVAL_OUT:
            e.add(('out', o), ev + o, size)
        for t in tasks:
            e.add(('t', t), t, TASK_SIZE)
        end = e.run(pine)
        clean = frame_clean(blk, end)
        frame_lists = {str(c): [dict(node=n, light=l, node_bytes=base64.b64encode(nb).decode(),
                                     light_bytes=base64.b64encode(blk[l]).decode()) for n, l, nb in now[c]] for c in range(LIGHT_CHANNELS)}
        n = u32(blk['c0'], 0)
        if blk['c1'] == b'' or n != u32(blk['c1'], 0):
            torn += 1
            continue
        if n in seen:
            continue
        seen.add(n)
        out.append(dict(counter=n, p1=list(struct.unpack('<4f', blk['roots'])), p2=list(struct.unpack('<4f', blk['roots2'])),
                        eval=base64.b64encode(blk['eval']).decode(), ctx=base64.b64encode(blk['ctx']).decode(),
                        globals=base64.b64encode(blk['globals']).decode(), sun=base64.b64encode(blk['sun']).decode(),
                        view=base64.b64encode(blk['view']).decode(),
                        lights={'%x' % o: base64.b64encode(blk[o]).decode() for o in objs},
                        nodes={'%x' % o: base64.b64encode(blk['pool'][o - pool[0]:o - pool[0] + NODE_SIZE]).decode() for o in nodes},
                        lists=frame_lists, clean=clean))
        out[-1]['distance'] = [struct.unpack('<f', blk[('dist', s)])[0] for s in range(2)]
        out[-1]['body'] = [dict(index=u32(blk[('array', s)], 0), rows=[list(struct.unpack('<4f', blk[('body', s, i)])) for i in range(3)])
                           for s in range(2)]
        if lgt:
            out[-1]['lgt'] = base64.b64encode(blk['lgt']).decode()
        if all(scene):
            out[-1]['scene'] = base64.b64encode(blk[('s', 0)] + blk[('s', 1)]).decode()
        if tasks:
            out[-1]['tasks'] = {'%x' % t: base64.b64encode(blk[('t', t)]).decode() for t in tasks}
    return dict(build=build, addrs=A, stage=stage[0], layout=stage[1], evaluator=ev, ctx=ctx, lists=lists_obj, lgt_light=lgt,
                tasks={'%x' % t: '%x' % (v - shift) for t, v in tasks.items()}, tables=base64.b64encode(tables).decode(),
                channels={str(k): v for k, v in chans.items()}, torn=torn, frames=out)


def summary(cap):
    print('build %s, stage %s layout %s, %d frames (%d torn, %d clean), evaluator %#x, list object %#x' % (
        cap['build'], cap.get('stage'), cap.get('layout'), len(cap['frames']), cap['torn'],
        sum(1 for f in cap['frames'] if f.get('clean')), cap['evaluator'], cap['lists']))
    t = base64.b64decode(cap['tables'])
    print('program tables', ' '.join('%08x' % u32(t, 4 * i) for i in range(0, 0x40)))
    for ch, items in sorted(cap['channels'].items(), key=lambda e: int(e[0])):
        kinds = [base64.b64decode(i['light_bytes'])[0x35] if i['light_bytes'] else None for i in items]
        print('channel %s: %d lights, kinds %s' % (ch, len(items), kinds))
    if cap['frames']:
        ev = base64.b64decode(cap['frames'][0]['eval'])
        for ch in range(3):
            o = 0x910 + 0xc0 * ch
            print('block %d:' % ch, [round(x, 3) for x in struct.unpack_from('<48f', ev, o)])


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--frames', type=int, default=300)
    c.add_argument('--timeout', type=float, default=120.0)
    c.add_argument('--build', default='B03', choices=sorted(DATA_SHIFT))
    c.add_argument('--out', required=True)
    c.add_argument('--force', type=int, help='STAGE: put the next attract bout on this stage id (tools/stage_capture.py)')
    c.add_argument('--layout', type=int, default=0)
    c.add_argument('--fighters', type=lambda v: [int(x, 0) for x in v.split(',')],
                   help='ID,ID: both fighters of that attract bout (tools/pad_script.py force_fighters_early; run it right after '
                   'the emulator)')
    c.add_argument('--settle', type=float, default=8.0, help='seconds to wait after forcing before the capture starts')
    c.add_argument('--tasks', default='', help='A10 vtables of tasks to read every frame (e.g. 0x4b2490,0x4b2430,0x4b2460: the '
                   'meteor, MeteoSun and its AMBIENT copies)')
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    if a.cmd == 'summary':
        with open(a.path) as f:
            summary(json.load(f))
        return 0
    pine = Pine()
    try:
        if a.fighters:
            from pad_script import force_fighters_early
            if not force_fighters_early(pine, dict(fighters=a.fighters), a.timeout):
                raise RuntimeError('no attract bout picked in %.0f s' % a.timeout)
        if a.force is not None:
            from stage_capture import force_stage
            print('forced stage %d over %d' % (a.force, force_stage(pine, a.build, a.force, a.timeout, a.layout)))
            time.sleep(a.settle)
        cap = capture(pine, a.build, a.frames, a.timeout, [int(v, 16) for v in a.tasks.split(',') if v])
    finally:
        pine.close()
    with open(a.out, 'w') as f:
        json.dump(cap, f)
    summary(cap)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
