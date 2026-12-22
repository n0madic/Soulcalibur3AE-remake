#!/usr/bin/env python3
"""Ground-truth capture of the camera of the title's dark frames (docs/03-engine-and-game-flow.md 2.4.1 "The logos and the title") from
a running PCSX2x6 (B03) via PINE, for remake/tests/test_bout_camera.gd (SC3_TITLE_CAPTURE).

Every scene's start leaves the GameCamera alone on the fighters' blocks, so the title's first 31 frames are seen by a camera that
frames what the last bout left.  `capture` follows the game through `--titles` titles: in every scene the words of both fighters'
blocks that the GameCamera reads (`SPANS`) and the render context's eye, and of each title its first frames: the scene's
counter 0x41a714 and the context's eye and direction.  `--play` first plays a Standard run that is lost at once (tools/results_capture.py's
driver: Start, the mode select, the character select, the human's life set to 1.0 in each fight; then idle through the continue, the
game over and the ranking).  `--blocks FILE` writes the n-th entry's blocks of a json ([{blocks} or null], as `reduce` gives them) into RAM in the logos before
the n-th title: what a bout the arcade never plays, a console demonstration, would leave.  `--ring 0,3,1` writes the fighters'
ring-edge level (0 .. 3, one entry a title) in the logos: what a bout that ends at the ring's edge leaves.  `reduce` keeps of each title the blocks at the
last bout's end (`bout`) and at its own start (`blocks`), the ranking before it (its stage code and page, the context's eye of its
last frame), both sides' ring-edge level and the clean dark frames with the collision's loaded flag (`floor`).

    python3 -I tools/title_capture.py capture --out work/captures/title_all1.json --titles 5 --play --blocks work/captures/title_demo_blocks.json
    python3 -I tools/title_capture.py capture --out work/captures/title_ring2.json --titles 5 --ring 3,1,2,0,1
    python3 -I tools/title_capture.py summary work/captures/title_all1.json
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

log = logging.getLogger('title_capture')

SCENE_TITLE, SCENE_RANKING, LOGOS = 6, 10, (13, 29, 36)
SCENE_COUNTER = 0x41a714
STAGE_CODE, PAGE = 0x419688, 0x41a08c                 # the last bout's stage | layout << 8; the ranking's page
CONTEXT_PTR, CONTEXT_EYE = 0x398408, 0xd90 + 0x30     # the render context: its eye, then its direction (4 floats each)
RING_LEVELS, FLOOR_LOADED = 0x425798, 0x425559         # s32 per side; u8: the stage's collision table is loaded
DARK = range(3, 31)                                   # the counters of the frames that the parked camera draws
# name: (offset, bytes) in a fighter's block (0x3dd380 / 0x3fb500)
SPANS = {'scale': (0x1540, 0x10), 'side': (0x22c0, 0x10), 'turn': (0x2390, 0x20), 'near': (0x3b30, 4), 'point': (0x3d60, 0x80),
         'body': (0x4370, 0x140)}


def block_writes(blocks: dict[str, str]) -> list[tuple[int, int]]:
    """The 32-bit writes (address, value) that put a capture's `blocks` into the fighters' memory."""
    out = []
    for k, f in enumerate(L.FIGHTERS):
        for n, (at, size) in SPANS.items():
            raw = base64.b64decode(blocks['%d%s' % (k, n)])
            out += [(f + at + i, struct.unpack_from('<I', raw, i)[0]) for i in range(0, size, 4)]
    return out


def reduce(trail: list[dict[str, Any]], titles: list[list[dict[str, Any]]]) -> list[dict[str, Any]]:
    """`trail`: the last sample of each scene in order ({scene, blocks, eye}), a title's in its place without samples of its own;
    `titles`: its frames ({v, v2 (the vsync count before and after), count, eye, blocks})."""
    out: list[dict[str, Any]] = []
    bout, ranking = None, None
    for s in trail:
        if s['scene'] == L.SCENE_BATTLE:
            bout, ranking = s['blocks'], None
        elif s['scene'] == SCENE_RANKING:
            ranking = {k: s.get(k) for k in ('eye', 'stage', 'page')}
        elif s['scene'] == SCENE_TITLE:
            frames = titles[len(out)]
            out.append(dict(bout=None if s.get('written') else bout, ranking=ranking, written=bool(s.get('written')),
                            blocks=frames[0]['blocks'] if frames else None, ring=frames[0]['ring'] if frames else None,
                            frames=[dict(count=f['count'], eye=f['eye'][:3], dir=f['eye'][4:7], floor=f['floor']) for f in frames
                                    if f['v'] == f['v2'] and f['count'] in DARK and f['eye']]))
    return out


class Capture:
    def __init__(self, driver, written: list[dict[str, Any]], ring: list[int] | None = None):
        self.d = driver
        self.ring = ring or []
        self.written = written                         # a title's entry; None: the title stays the game's own
        self.trail: list[dict[str, Any]] = []
        self.titles: list[list[dict[str, Any]]] = []

    def to_write(self) -> dict[str, Any] | None:
        """The entry of the next title."""
        n = len(self.titles)
        return self.written[n] if n < len(self.written) else None

    def blocks(self) -> dict[str, str]:
        from swing_capture import Batch
        b = Batch()
        for k, f in enumerate(L.FIGHTERS):
            for n, (at, size) in SPANS.items():
                b.add('%d%s' % (k, n), f + at, size)
        return {k: base64.b64encode(v).decode() for k, v in b.run(self.d.p).items()}

    def eye(self) -> list[float] | None:
        at = L.u32(self.d.read(CONTEXT_PTR, 4)) + CONTEXT_EYE
        return list(struct.unpack('<8f', self.d.read(at, 32))) if 0x100000 <= at < 0x2000000 else None

    def frame(self) -> None:
        v = L.u32(self.d.read(L.FRAMES, 4))
        now = self.titles[-1]
        if now and now[-1]['v'] == v:
            time.sleep(0.001)
            return
        count = L.u32(self.d.read(SCENE_COUNTER, 4))
        if count > DARK[-1] + 5:
            time.sleep(0.05)
            return
        f = dict(v=v, count=count, eye=self.eye(), floor=self.d.read(FLOOR_LOADED, 1)[0], blocks=self.blocks(),
                 ring=list(struct.unpack('<2i', self.d.read(RING_LEVELS, 8))))
        f['v2'] = L.u32(self.d.read(L.FRAMES, 4))
        now.append(f)

    def run(self, titles: int, seconds: float, play: bool) -> list[dict[str, Any]]:
        t0 = time.time()
        prev, kept = None, None
        while time.time() - t0 < seconds:
            scene = self.d.scene()
            n = len(self.titles)
            if scene != prev:
                log.info('scene 0x%x', scene)
                if kept:
                    self.trail.append(kept)
                    kept = None
                if prev == SCENE_TITLE and n >= titles:
                    break
                if scene == SCENE_TITLE:
                    self.trail.append(dict(scene=scene, written=self.to_write() is not None))
                    self.titles.append([])
                prev = scene
            if scene == SCENE_TITLE:
                self.frame()
                continue
            if scene in LOGOS and self.to_write():
                self.d._write(block_writes(self.to_write()['blocks']))
            if scene in LOGOS and n < len(self.ring):
                self.d._write([(RING_LEVELS + 4 * k, self.ring[n]) for k in range(2)])
            if play and n == 0 and scene == L.SCENE_BATTLE:
                g = L.decode_g(self.d.read(L.G, L.G_SIZE))
                if g[4] in (2, 3) and g[0] == 1 and L.f32(self.d.read(L.FIGHTERS[0] + L.F_LIFE, 4)) > 1.0:
                    self.d._write([(L.FIGHTERS[0] + L.F_LIFE, L.ONE)])
            stage, page = (L.u32(self.d.read(a, 4)) for a in (STAGE_CODE, PAGE))
            kept = dict(scene=scene, blocks=self.blocks(), eye=self.eye(), stage=stage, page=page)
            time.sleep(0.02)
        return reduce(self.trail, self.titles)


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(asctime)s %(message)s')
    ap = argparse.ArgumentParser(description='The title\'s dark frames\' camera, captured through PINE.')
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--out', required=True)
    c.add_argument('--titles', type=int, default=2)
    c.add_argument('--seconds', type=float, default=1300.0)
    c.add_argument('--play', action='store_true', help='a lost Standard run before the first title')
    c.add_argument('--blocks', help='json of blocks to write before the titles, one entry a title')
    c.add_argument('--ring', default='', help='comma-separated ring-edge levels to write before the titles, one a title')
    s = sub.add_parser('summary')
    s.add_argument('capture')
    a = ap.parse_args(argv)
    if a.cmd == 'summary':
        with open(a.capture) as f:
            for i, t in enumerate(json.load(f)):
                print(i, 'written' if t['written'] else 'after a bout' if t['bout'] else 'after the boot', len(t['frames']), 'frames, ring', t.get('ring'),
                      'floor from', next((f['count'] for f in t['frames'] if f.get('floor')), None),
                      [round(x, 4) for x in t['frames'][0]['eye'] + t['frames'][0]['dir']] if t['frames'] else '')
        return 0
    import glow_capture
    import results_capture
    written = []
    if a.blocks:
        with open(a.blocks) as f:
            written = json.load(f)
    d = results_capture.Driver(glow_capture.connect())
    if a.play:
        d.start()
    out = Capture(d, written, [int(x) for x in a.ring.split(',') if x]).run(a.titles, a.seconds, a.play)
    with open(a.out, 'w') as f:
        json.dump(out, f)
    log.info('%d titles', len(out))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
