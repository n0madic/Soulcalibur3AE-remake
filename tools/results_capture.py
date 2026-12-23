#!/usr/bin/env python3
"""Ground-truth capture of Standard's results task RankStan (scene 0x36, docs/03-engine-and-game-flow.md 2.4 "RankStan") from a
running PCSX2x6 (B03) via PINE, for remake/tests/test_standard_run.gd (SC3_RESULTS_CAPTURE).

`capture` plays a Standard run to its clear on free play (tools/legend_capture.py's driver: Start in the attract -> the mode
select, its cursor moved to STANDARD (+0xf4 = 1), A until the battle; in each round's fight the computer's life set to 1.0 and the
human's pad hammering A + forward; idle pads elsewhere, through the ending and the staff roll), then every poll of scene 0x36: the
frame 0x398f88, the scene, the frame time DAT_00398f70, the stage records DAT_0041a6a0 + 4 n (n 0 .. 9) and the RankStan task
(vtable 0x4b6dd0: init FUN_002bcd28, update FUN_002bce88, draw FUN_002bd270, state set FUN_002bcdd0), found by a scan of the task
pool.  `reduce` keeps the last clean poll of each frame.

    python3 -I tools/results_capture.py capture --out work/captures/results_standard1.json
    python3 -I tools/results_capture.py summary work/captures/results_standard1.json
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

import legend_capture as L  # noqa: E402

log = logging.getLogger('results_capture')

SCENE_RESULTS = 0x36
VT_RANKSTAN = 0x4b6dd0
FRAME_TIME = 0x398f70
RECORDS, RECORDS_SIZE = 0x41a6a0, 40


def decode_rankstan(t: bytes) -> list:
    """RankStan: the state +0x58, the timer +0x2c, its copy +0x50, the Start lock +0x54, the tick +0x70 (floats), the shown
    value +0x74, the rest +0x78 and the total +0x7c."""
    return [L.s32(t, 0x58), L.f32(t, 0x2c), L.f32(t, 0x50), L.f32(t, 0x54), L.f32(t, 0x70), L.u32(t, 0x74), L.u32(t, 0x78),
            L.u32(t, 0x7c)]


def reduce(samples: list) -> list:
    """One record a frame (the last clean poll): {frame, scene, dt, records, rankstan (None without the task)}."""
    frames: dict[int, dict] = {}
    for s in samples:
        if not s['clean']:
            continue
        frames[s['frame']] = {'frame': s['frame'], 'scene': s['scene'], 'dt': s['dt'], 'records': s['records'],
                              'rankstan': decode_rankstan(bytes.fromhex(s['rankstan'])) if s.get('rankstan') else None}
    return [frames[k] for k in sorted(frames)]


def summary(frames: list) -> list:
    out = []
    last = None
    for f in frames:
        r = f['rankstan']
        key = (f['scene'], r[0] if r else None)
        if key != last:
            out.append('%6d scene 0x%x state %s %s' % (f['frame'], f['scene'], key[1], r[1:] if r else ''))
            last = key
    return out


class Driver(L.Driver):
    ENTRY, MODE, NAME = L.MENU_STANDARD, L.MODE_STANDARD, 'Standard'   # the mode select's entry `start` takes, and its game mode

    def __init__(self, pine):
        super().__init__(pine)
        self.samples: list = []
        self.rankstan = 0

    def to_standard(self):
        return self.to_entry(L.MENU_STANDARD)

    def sample(self, part: str, with_run: bool = False) -> dict[str, Any] | None:   # noqa: ARG002 (the base's signature)
        from swing_capture import Batch
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('scene', L.SCENE, 4)
        b.add('dt', FRAME_TIME, 4)
        b.add('records', RECORDS, RECORDS_SIZE)
        if self.rankstan:
            b.add('rs', self.rankstan, L.TASK_SIZE)
        b.add('fr2', L.FRAMES, 4)
        r = b.run(self.p)
        s = {'frame': L.u32(r['fr']), 'clean': L.u32(r['fr']) == L.u32(r['fr2']), 'part': part, 'scene': L.s32(r['scene']),
             'dt': L.f32(r['dt']), 'records': list(r['records'])}
        if self.rankstan:
            t = r['rs']
            if struct.unpack_from('<H', t, L.T_FLAGS)[0] != L.FREE and L.u32(t, L.T_VTABLE) == VT_RANKSTAN:
                s['rankstan'] = t.hex()
        if s['scene'] == SCENE_RESULTS:
            self.samples.append(s)
        return s

    def start(self):
        """Join from the attract, put the mode select's cursor on the class's entry and press A until its bout loads."""
        log.info('mode select %s', self.until_scene(L.SCENE_MODES, L.PAD_START, 300, 'join'))
        self.hold(0, 1.0, 'mode')
        if not self.to_entry(self.ENTRY):
            raise SystemExit('the mode select\'s cursor did not reach %s' % self.NAME)
        self.hold(0, 0.6, 'mode')
        log.info('select %s', self.until_scene(L.SCENE_SELECT, L.PAD_A, 30, 'mode'))
        self.hold(0, 2.0, 'select')
        log.info('battle %s', self.until_scene(L.SCENE_BATTLE, L.PAD_A, 90, 'select', 1.2))
        if L.decode_g(self.read(L.G, L.G_SIZE))[2] != self.MODE:
            raise SystemExit('the battle is not a %s bout' % self.NAME)

    def run(self, seconds):
        self.start()
        t0 = time.time()
        polls = 0
        last_battle = None
        left = None
        while time.time() - t0 < seconds:
            g = L.decode_g(self.read(L.G, L.G_SIZE))
            scene = self.scene()
            polls += 1
            if g[3] != last_battle:
                log.info('battle %d (scene 0x%x)', g[3], scene)
                last_battle = g[3]
            if scene == L.SCENE_BATTLE and g[4] in (2, 3) and g[0] == 1:   # the fight
                if L.f32(self.read(L.FIGHTERS[1] + L.F_LIFE, 4)) > 1.0:
                    self._write([(L.FIGHTERS[1] + L.F_LIFE, L.ONE)])
                self.pad(L.PAD_A | L.PAD_RIGHT if polls % 6 < 3 else 0)
            else:
                self.pad(0)
            self.free()
            if scene == SCENE_RESULTS:
                if polls % L.RESCAN_POLLS == 0 or not self.rankstan:
                    found = self.scan({VT_RANKSTAN: 'rankstan'})
                    self.rankstan = next(iter(found), 0)
                if left is None:
                    log.info('results')
                    left = time.time()
            elif left is not None and time.time() - left > 5.0:
                break                                    # the results are over (scene 0x10 or the name entry's end)
            self.sample('run')
        return reduce(self.samples)


class TrainingDriver(Driver):
    """Starts a training bout instead; nothing of the menus is kept."""
    ENTRY, MODE, NAME = L.MENU_TRAINING, L.MODE_TRAINING, 'Training'

    def sample(self, part: str, with_run: bool = False) -> None:   # noqa: ARG002 (the base's signature)
        return None


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=1500.0, help='the polling time from the first battle on')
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
    p = L.connect()
    d = Driver(p)
    try:
        frames = d.run(a.seconds)
    except (OSError, KeyError, struct.error):
        log.exception('the capture stopped; the frames so far are kept')
        frames = reduce(d.samples)
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(frames, fh)
    log.info('%d frames -> %s', len(frames), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
