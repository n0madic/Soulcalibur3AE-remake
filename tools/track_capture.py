#!/usr/bin/env python3
"""Ground-truth capture of the stages' camera tracks (docs/formats/stage-geometry.md 7: a4 slot K + 1 the stage intro, K + 3 the
ranking screen's panorama) from a running PCSX2x6 (B03) via PINE, for remake/tests/test_throw_camera.gd (SC3_TRACK_CAPTURE).

`capture` follows the attract and keeps every frame on which the director's track slot (slot 3, type 3 or 13) plays: the track's
frame, the keys it handed to the MotionCamera, the views' root's eye and target, and the scene's instance-motion pair
(the render context's +0x414 = M^-1, `inv`; None on a stage without one), all of one vsync; with `--a4-dir` two
angles of the stage too that count its frames (`spin_words`).  `--rankings 4,33` writes the stage codes
(stage | layout << 8) that the next ranking screens show into DAT_00419688 during the bout; `--bouts 4,33` forces the attract
bouts to those stages (as tools/stage_capture.py's force_stage), `--play --bouts` the battles of a Standard run: the stage
intros play there, not in the attract.

    python3 -I tools/track_capture.py capture --out work/captures/track_ranking1.json --rankings 2,14,2 --a4-dir work/dvd/ex/a4
    python3 -I tools/track_capture.py capture --out work/captures/track_intro1.json --play --bouts 2,14,33,35
    python3 -I tools/track_capture.py summary work/captures/track_ranking1.json
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import a4_parse as A  # noqa: E402
import legend_capture as L  # noqa: E402
import stage_capture  # noqa: E402
from stage_capture import ATTRACT_INTRO, BUILDS  # noqa: E402
from swing_capture import Batch  # noqa: E402

log = logging.getLogger('track_capture')

B = BUILDS['B03']
SCENE_RANKING = 10
SCENE_COUNTER = 0x41a714
PHASE = 0x419728                                      # and the phase's time behind it
SLOTS = 0x443a70 - 0x600                              # the director's slot table: the types, the object pointers at +0x1d70
TRACK_SLOT = 3
TRACK_TYPES = {3: 'intro', 13: 'panorama'}
VIEWS_ROOT = 0x445820 - 0x600 + 0x10
CONTEXT_INVERSE = 0x414
EE = range(0x100000, 0x2000000)
SPIN = 4                                              # the anim records' rotation op


def reduce(samples: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The clean samples in runs: one a scene and stage on which the track slot plays without a break."""
    out: list[dict[str, Any]] = []
    prev = None
    for s in samples:
        if s['v'] != s['v2'] or s['type'] not in TRACK_TYPES:
            prev = None if s['type'] not in TRACK_TYPES else prev
            continue
        if prev is None or (s['scene'], s['stage'], s['type']) != prev:
            prev = (s['scene'], s['stage'], s['type'])
            out.append(dict(kind=TRACK_TYPES[s['type']], scene=s['scene'], stage=s['stage'], frames=[]))
        out[-1]['frames'].append({k: s[k] for k in ('v', 'count', 'phase', 'at', 'keys', 'eye', 'target', 'inv', 'spin')})
    return out


def spin_words(m: bytes, h: dict[str, Any]) -> dict[str, int]:
    """The file offsets of two angles that count the stage's frames: the first rotation record (op 4, its angle +8) of the instance
    motion, which its task steps, and of the node streams, which the drawn model steps; without one, the key is missing."""
    lay = stage_capture.layout(m, h)
    out = {}
    for name, at, size in [('task', mo['records'], mo['size']) for mo in lay['motions'][:1]] + (
            [('model', lay['anim'] + A.ANIM_HEADER, lay['records'])] if lay['anim'] is not None else []):
        o = 0
        while o < size and m[at + o]:
            op = m[at + o]
            if op == SPIN:
                out[name] = at + o + 8
                break
            o += A.ANIM_ZONE_BASE + 0x40 * m[at + o + 4] if op == A.ANIM_ZONE else A.ANIM_RECORD[op]
    return out


class Sampler:
    def __init__(self, pine: Any, files: dict[int, Any] | None = None) -> None:
        self.p = pine
        self.files = files or {}
        self.words: dict[str, int] = {}               # the spin angles' addresses while a stage of `files` is in

    def find(self) -> None:
        """The render context's stage model among `files`: where its spin words are."""
        self.words = {}
        if self.files:
            try:
                _, base, slot = stage_capture.discover(self.p, B, self.files, 0.001, poll=0.0)
            except TimeoutError:
                return
            self.words = {k: base + a for k, a in spin_words(*self.files[slot]).items()}

    def sample(self) -> dict[str, Any]:
        """One frame's words (the vsync count read first and last)."""
        u32 = lambda raw, at=0: struct.unpack_from('<I', raw, at)[0]
        b = Batch()
        for n, a, size in (('scene', L.SCENE, 4), ('count', SCENE_COUNTER, 4), ('phase', PHASE, 8), ('type', SLOTS + 4 * TRACK_SLOT, 4),
                           ('o', SLOTS + 0x1d70 + 4 * TRACK_SLOT, 4), ('root', VIEWS_ROOT, 4), ('ctx', B['ctx_ptr'], 4),
                           ('stage', B['stage_key'], 4)):
            b.add(n, a, size)
        r = b.run(self.p)
        o, root, ctx = (u32(r[k]) for k in ('o', 'root', 'ctx'))
        out: dict[str, Any] = dict(scene=u32(r['scene']), count=u32(r['count']), phase=list(struct.unpack('<2i', r['phase'])),
                                   stage=u32(r['stage']), type=-1, v=0, v2=1)
        if not (o in EE and root in EE and ctx in EE) or u32(r['type']) not in TRACK_TYPES:
            return out
        b = Batch()
        b.add('sub', root + 0xf8 + 4 * TRACK_SLOT, 4)
        b.add('inv', ctx + CONTEXT_INVERSE, 4)
        q = b.run(self.p)
        cam, inv = u32(q['sub']), u32(q['inv'])
        if cam not in EE:
            return out
        b = Batch()
        b.add('v', L.FRAMES, 4)
        b.add('at', o + 4, 4)
        b.add('on', o + 0x10, 4)
        b.add('keys', cam + 0x1e0, 0x20)
        b.add('eye', root + 0x10, 0x20)
        if inv in EE:
            b.add('inv', inv, 0x40)
        for k, a in self.words.items():
            b.add('w' + k, a, 4)
        b.add('v2', L.FRAMES, 4)
        q = b.run(self.p)
        f = lambda raw, n, at=0: list(struct.unpack_from('<%df' % n, raw, at))
        if u32(q['on']) == 0:
            return out
        out.update(type=u32(r['type']), v=u32(q['v']), v2=u32(q['v2']), at=f(q['at'], 1)[0], keys=f(q['keys'], 3) + f(q['keys'], 3, 16),
                   eye=f(q['eye'], 3), target=f(q['eye'], 3, 16), inv=f(q['inv'], 16) if 'inv' in q else None,
                   spin={k: f(q['w' + k], 1)[0] for k in self.words})
        return out


def capture(driver: Any, seconds: float, rankings: list[int], bouts: list[int], play: bool, files: dict[int, Any]) -> list[dict[str, Any]]:
    """`play`: a Standard run whose battles are won at once (results_capture.Driver.run's way) in place of the attract."""
    p, s = driver.p, Sampler(driver.p, files)
    samples: list[dict[str, Any]] = []
    rankings, bouts = list(rankings), list(bouts)
    t0, last, stage, scene, armed, polls = time.time(), None, None, None, False, 0
    word = lambda a: struct.unpack('<I', driver.read(a, 4))[0]
    while time.time() - t0 < seconds:
        v = word(L.FRAMES)
        if v == last:
            time.sleep(0.0008)
            continue
        last = v
        now = word(B['stage_var'])
        if stage is not None and now != stage and bouts and (play or stage == ATTRACT_INTRO):
            code = bouts.pop(0)
            for a, x in ((B['layout_var'], code >> 8), (B['stage_key'], code), (B['stage_var'], code & 0xff)):
                p.write32(a, x)
            log.info('%6.1f s bout: stage %d -> code %d', time.time() - t0, now, code)
            now = code & 0xff
        stage = now
        r = s.sample()
        if r['scene'] != scene:
            scene = r['scene']
            log.info('%6.1f s scene %d', time.time() - t0, scene)
            armed = scene == L.SCENE_BATTLE and bool(rankings) and not play
        if armed and r['phase'][0] == 5 and r['phase'][1] > 30:
            code = rankings.pop(0)
            p.write32(B['stage_key'], code)
            log.info('%6.1f s ranking: code %d', time.time() - t0, code)
            armed = False
        if play:
            polls += 1
            g = L.decode_g(driver.read(L.G, L.G_SIZE))
            fight = scene == L.SCENE_BATTLE and g[4] in (2, 3) and g[0] == 1
            if fight and L.f32(driver.read(L.FIGHTERS[1] + L.F_LIFE, 4)) > 1.0:
                driver._write([(L.FIGHTERS[1] + L.F_LIFE, L.ONE)])
            driver.pad(L.PAD_A | L.PAD_RIGHT if fight and polls % 6 < 3 else 0)
            driver.free()
        if r['type'] == -1:
            s.words = {}
        elif not s.words:
            s.find()
        if r['type'] != -1 or not samples or samples[-1]['type'] != -1:
            samples.append(r)
        if not rankings and not bouts and not armed and r['type'] == -1 and samples and samples[-1] is not r and scene != L.SCENE_BATTLE:
            break
    return reduce(samples)


def summary(runs: list[dict[str, Any]]) -> list[str]:
    return ['%s on code %d (scene %d): %d frames, track %.1f .. %.1f, %s the scene moving' % (
        r['kind'], r['stage'], r['scene'], len(r['frames']), r['frames'][0]['at'], r['frames'][-1]['at'],
        'with' if r['frames'][-1]['inv'] else 'without') for r in runs]


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--out', required=True)
    c.add_argument('--seconds', type=float, default=900.0)
    codes = lambda s: [int(x, 0) for x in s.split(',') if x]
    c.add_argument('--rankings', type=codes, default=[], help='stage codes of the next ranking screens, comma-separated')
    c.add_argument('--bouts', type=codes, default=[], help='stage codes of the next attract bouts, comma-separated')
    c.add_argument('--a4-dir', help='the a4 slots (work/dvd/ex/a4): the frames carry the stage\'s spin angles too')
    c.add_argument('--play', action='store_true', help='a won Standard run: --bouts are its battles from the second on')
    s = sub.add_parser('summary')
    s.add_argument('capture')
    a = ap.parse_args(argv)
    if a.cmd == 'summary':
        with open(a.capture, encoding='utf-8') as f:
            print('\n'.join(summary(json.load(f))))
        return 0
    import glow_capture
    import results_capture
    driver = results_capture.Driver(glow_capture.connect())
    if a.play:
        driver.start()
    runs = capture(driver, a.seconds, a.rankings, a.bouts, a.play, stage_capture.stage_files(a.a4_dir) if a.a4_dir else {})
    with open(a.out, 'w', encoding='utf-8') as f:
        json.dump(runs, f)
    print('\n'.join(summary(runs)))
    return 0 if runs else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
