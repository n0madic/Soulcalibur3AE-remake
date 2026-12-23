#!/usr/bin/env python3
"""Ground-truth capture of the sound engine's buses and sliders (docs/05-rendering-audio-ui.md 5.1 "The buses and sliders") from a
running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for remake/tests/test_sound_bus.gd (SC3_SOUND_CAPTURE).

`capture` first polls the attract (`--attract` seconds), then joins on free play and plays a Standard bout with the driver of
tools/results_capture.py, so the capture holds the attract, the join, the mode select, the select, a battle load and a bout.
Every poll reads the frame 0x398f88 before and after, the scene 0x41a708, the battle phase 0x419728, the five sliders 0x53c008
(current, step, target each), the words of the buses 6 .. 14 (0x464484 + 4 bus) and the 32 bus volumes 0x55090c + 0x20 bus.
sc3_sound_frame writes them within a frame: a poll is kept only when two reads in one frame agree (`ok`), and `reduce` keeps the
last such poll of each frame.

    python3 -I tools/sound_capture.py capture --out work/captures/sound_state1.json
    python3 -I tools/sound_capture.py summary work/captures/sound_state1.json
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
import results_capture as R  # noqa: E402

log = logging.getLogger('sound_capture')

SLIDERS_AT, SLIDERS = 0x53c008, 5          # (current, step, target) f32 each
WORDS_AT, FIRST_WORD, WORDS = 0x464484, 6, 9   # the words of the buses 6 .. 14
BUSES_AT, BUS_STEP, BUSES = 0x55090c, 0x20, 32
PHASE = 0x419728


def decode(r: dict[Any, bytes]) -> dict[str, Any]:
    """One read of the blocks: {sl, words, bus}."""
    return {'sl': list(struct.unpack('<%df' % (3 * SLIDERS), r['sl'])), 'words': list(struct.unpack('<%df' % WORDS, r['words'])),
            'bus': [L.f32(r['bus'], BUS_STEP * k) for k in range(BUSES)]}


def reduce(samples: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The last settled poll of each frame, in order."""
    out: list[dict[str, Any]] = []
    for s in samples:
        if not s['ok']:
            continue
        if out and out[-1]['frame'] == s['frame']:
            out[-1] = s
        else:
            out.append(s)
    return out


def summary(frames: list[dict[str, Any]]) -> list[str]:
    parts: dict[str, int] = {}
    moving = 0
    for f in frames:
        parts[f['part']] = parts.get(f['part'], 0) + 1
        moving += any(f['sl'][3 * k] != f['sl'][3 * k + 2] for k in range(SLIDERS))
    return ['%d frames: %s; a slider on its way on %d' % (len(frames), parts, moving)]


class Driver(R.Driver):
    """The Standard run's driver, every poll reading the sound blocks twice."""

    def sample(self, part: str, with_run: bool = False) -> dict[str, Any] | None:   # noqa: ARG002 (the base's signature)
        from swing_capture import Batch
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('scene', L.SCENE, 4)
        b.add('phase', PHASE, 4)
        b.add('sl', SLIDERS_AT, 12 * SLIDERS)
        b.add('words', WORDS_AT + 4 * FIRST_WORD, 4 * WORDS)
        b.add('bus', BUSES_AT, BUS_STEP * (BUSES - 1) + 4)
        b.add('fr2', L.FRAMES, 4)
        r1, r2 = b.run(self.p), b.run(self.p)
        s = {'frame': L.u32(r1['fr']), 'ok': r1 == r2 and r1['fr'] == r1['fr2'], 'part': part, 'scene': L.s32(r1['scene']),
             'phase': L.s32(r1['phase']), **decode(r1)}
        self.samples.append(s)
        return s

    def run(self, seconds: float, attract: float = 0.0) -> list[dict[str, Any]]:
        t0 = time.time()
        while time.time() - t0 < attract:                  # no pads: the attract as it is
            self.sample('attract')
        self.start()
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.pad(0)
            self.sample('battle')
        return reduce(self.samples)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--attract', type=float, default=60.0, help='seconds of the attract before the join')
    c.add_argument('--seconds', type=float, default=60.0, help='seconds from the battle load on')
    c.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            log.info('\n'.join(summary(json.load(fh))))
        return 0
    p = L.connect()
    try:
        frames = Driver(p).run(a.seconds, a.attract)
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(frames, fh)
    log.info('%s -> %s', summary(frames)[0], a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main())
