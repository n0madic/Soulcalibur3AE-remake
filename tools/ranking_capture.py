#!/usr/bin/env python3
"""Ground-truth capture of the ranking screen (scene 0x0a, docs/03-engine-and-game-flow.md 2.4 "The ranking screen") from a
running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for remake/tests/test_rankings.gd (SC3_RANKING_CAPTURE).

`capture` touches no pad: the attract loop shows one ranking page a pass (the page index DAT_0041a08c, 0 .. 5).  For each
ranking scene it reads once the rankings block 0x469070 + 8 (the four lists, `Rankings.from_bytes`'s layout) and the usage
counts 0x455980 + 0x34, then every poll: the frame 0x398f88, the scene 0x41a708, the page, the page words DAT_0053e828 (the
next row), DAT_0053e82c (a row made this frame), DAT_0053e830 (the top), DAT_0053e834 (the length), the page task DAT_004659cc
(its +0x28 is the page's frame count c) and the sprite tasks under it (a scan of the task pool: *0x39840c, 0x200 records of 0x190
bytes from (manager + 0x1af) & ~0xf, +0xc 0xffff free, the parent at +8: the page task's children, the title frame, the logo and
the rows' faces, and the faces' children).  A poll whose frame counter moved while it read is not clean and dropped by `reduce`,
which keeps the last clean poll of each page frame c.

    python3 -I tools/ranking_capture.py capture --pages 6 --out work/captures/ranking_attract1.json
    python3 -I tools/ranking_capture.py summary work/captures/ranking_attract1.json
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

log = logging.getLogger('ranking_capture')

FRAMES = 0x398f88
SCENE = 0x41a708
SCENE_RANKING = 0x0a
PAGE = 0x41a08c
PAGE_TASK = 0x4659cc
PAGE_WORDS = 0x53e828                    # next row, spawned, top, length
STORE, STORE_SIZE = 0x469070 + 8, 2 * 10 * 16 + 10 * 20 + 27 * 24
USAGE, USAGE_SIZE = 0x455980 + 0x34, 28 * 6 * 2
MANAGER_PTR = 0x39840c
TASKS, TASK_SIZE, POOL_ALIGN = 0x200, 0x190, 0x1af
T_FLAGS, T_PARENT, T_FRAMES, T_DEAD = 0xc, 0x8, 0x28, 0x25
SPRITE_SIZE = 0xd0
FREE = 0xffff
RESCAN_POLLS = 3


def u32(b, o=0):
    return struct.unpack_from('<I', b, o)[0]


def s32(b, o=0):
    return struct.unpack_from('<i', b, o)[0]


def f32(b, o=0):
    return struct.unpack_from('<f', b, o)[0]


def decode_sprite(t: bytes) -> list:
    """A sprite task: [parent, frames +0x28, dead +0x25, blend word +0x50, chunk +0x64, sprite +0x68, centre +0x70 / +0x74, alpha
    +0x93, half +0xa0 / +0xa4, depth +0xa8, scale +0xb0 / +0xb4, piece +0xbd, row +0xc0, flags +0xc4, id +0xc8, rate +0xcc]."""
    return [u32(t, T_PARENT), s32(t, T_FRAMES), t[T_DEAD], u32(t, 0x50), u32(t, 0x64), t[0x68], f32(t, 0x70), f32(t, 0x74),
            t[0x93], f32(t, 0xa0), f32(t, 0xa4), f32(t, 0xa8), f32(t, 0xb0), f32(t, 0xb4), t[0xbd], s32(t, 0xc0), u32(t, 0xc4),
            s32(t, 0xc8), f32(t, 0xcc)]


def reduce(samples: list) -> list:
    """The polls folded into the ranking scenes: [{page, store, usage, frames: [{c, frame, words, sprites {addr: decoded}}]}],
    one record per page frame c (the last clean poll of it), in order."""
    out = []
    cur = None
    for s in samples:
        if s.get('store') is not None:
            cur = {'page': s['page'], 'store': s['store'], 'usage': s['usage'], 'frames': []}
            out.append(cur)
        if cur is None or not s['clean'] or s['scene'] != SCENE_RANKING or s.get('task') is None or s.get('c') is None:
            continue
        rec = {'c': s['c'], 'frame': s['frame'], 'words': s['words'], 'task': s['task'],
               'sprites': {a: decode_sprite(bytes.fromhex(t)) for a, t in s['sprites'].items()}}
        if cur['frames'] and cur['frames'][-1]['c'] == rec['c']:
            cur['frames'][-1] = rec
        else:
            cur['frames'].append(rec)
    for sc in out:
        drop_teardown(sc['frames'])
    return out


def drop_teardown(frames: list) -> None:
    """Drop a scene's last record when it lost sprites against the one before: the scene's end frees the page's tasks one by one
    within a frame, the page task among the last, and a poll can fall among them (the frame counter does not show it)."""
    if len(frames) > 1 and len(frames[-1]['sprites']) < len(frames[-2]['sprites']):
        frames.pop()


def summary(scenes: list) -> list:
    out = []
    for sc in scenes:
        fr = sc['frames']
        rows = {a for f in fr for a, sp in f['sprites'].items() if sp[0] == f['task']}
        out.append('page %d: %d frames, c %s .. %s, %d page children' % (sc['page'], len(fr), fr[0]['c'] if fr else '-',
                                                                         fr[-1]['c'] if fr else '-', len(rows)))
    return out


class Driver:
    def __init__(self, pine):
        self.p = pine
        self.tracked: list[int] = []
        self.samples: list = []
        self.task = 0

    def read(self, addr, size):
        from swing_capture import read
        return read(self.p, addr, size)

    def scene(self):
        return s32(self.read(SCENE, 4))

    def scan(self, task):
        """The tasks whose parent is the page task or one of its children."""
        base = (u32(self.read(MANAGER_PTR, 4)) + POOL_ALIGN) & ~0xf
        pool = self.read(base, TASKS * TASK_SIZE)
        live = {}
        for i in range(TASKS):
            o = i * TASK_SIZE
            if struct.unpack_from('<H', pool, o + T_FLAGS)[0] != FREE:
                live[base + o] = u32(pool, o + T_PARENT)
        kids = {a for a, p in live.items() if p == task}
        kids |= {a for a, p in live.items() if p in kids}
        self.tracked = sorted(kids)

    def sample(self, store=False):
        from swing_capture import Batch
        b = Batch()
        b.add('fr', FRAMES, 4)
        b.add('scene', SCENE, 4)
        b.add('page', PAGE, 4)
        b.add('words', PAGE_WORDS, 16)
        b.add('task', PAGE_TASK, 4)
        if self.task:
            b.add('head', self.task, T_FRAMES + 4)                # the page task of the last poll, inside the clean window
        for a in self.tracked:
            b.add(a, a, SPRITE_SIZE)
        if store:
            b.add('store', STORE, STORE_SIZE)
            b.add('usage', USAGE, USAGE_SIZE)
        b.add('fr2', FRAMES, 4)
        r = b.run(self.p)
        task = u32(r['task'])
        c = None
        if self.task and task == self.task and struct.unpack_from('<H', r['head'], T_FLAGS)[0] != FREE:
            c = s32(r['head'], T_FRAMES)                          # (a freed page task, the last scene's pointer, has none)
        self.task = task if 0x100000 <= task < 0x2000000 else 0
        s = {'frame': u32(r['fr']), 'clean': u32(r['fr']) == u32(r['fr2']), 'scene': s32(r['scene']), 'page': s32(r['page']),
             'words': list(struct.unpack('<4i', r['words'])), 'task': task if c is not None else None, 'c': c,
             'sprites': {'%x' % a: r[a].hex() for a in self.tracked
                         if struct.unpack_from('<H', r[a], T_FLAGS)[0] != FREE and u32(r[a], T_PARENT) != 0}}
        if store:
            s['store'] = r['store'].hex()
            s['usage'] = r['usage'].hex()
        self.samples.append(s)
        return s

    def run(self, pages, limit):
        t0 = time.time()
        seen = 0
        while seen < pages and time.time() - t0 < limit:
            if self.scene() != SCENE_RANKING:
                time.sleep(0.05)
                continue
            seen += 1
            log.info('ranking scene %d (page %d)', seen, s32(self.read(PAGE, 4)))
            self.tracked = []
            self.sample(store=True)
            polls = 0
            while self.scene() == SCENE_RANKING:
                task = u32(self.read(PAGE_TASK, 4))
                if polls % RESCAN_POLLS == 0 and 0x100000 <= task < 0x2000000:
                    self.scan(task)
                self.sample()
                polls += 1
            log.info('  %d polls', polls)
        return reduce(self.samples)


def connect(tries=60):
    from pine_dump import Pine
    for _ in range(tries):
        try:
            p = Pine(None)
            s32(Driver(p).read(SCENE, 4))
            return p
        except OSError:
            time.sleep(2)
    raise SystemExit('no PINE connection')


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--pages', type=int, default=6, help='the ranking scenes to capture')
    c.add_argument('--limit', type=float, default=1200.0, help='seconds before giving up')
    c.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            for line in summary(json.load(fh)):
                print(line)
        return 0
    p = connect()
    d = Driver(p)
    try:
        scenes = d.run(a.pages, a.limit)
    except (OSError, KeyError, struct.error):
        log.exception('the capture stopped; the scenes so far are kept')
        scenes = reduce(d.samples)
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(scenes, fh)
    log.info('%d ranking scenes -> %s', len(scenes), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
