#!/usr/bin/env python3
"""Ground-truth capture of the dim between two scenes (FUN_001a6028 / FUN_001a60c8 [B03]; docs/05-rendering-audio-ui.md 3.3 "The screen
fades") from a running PCSX2x6 (B03) via PINE, for remake/tests/test_screen_fade.gd and tools/test_dim_capture.py (SC3_DIM_CAPTURE).

It watches the attract without a pad.  When a dim starts in scene `--scene` (8, a bout) every poll reads the scene, the dim's flag
DAT_00421d88, the brightness DAT_0041a75c, the display hold DAT_00398f5c, P1's frame counter and the battle phase; at each brightness of
`--at` it saves a state into a slot, whose picture (Screenshot.png) shows what the display holds.  The slots' own states are
overwritten: name free ones.

    python3 -I tools/dim_capture.py capture --out work/captures/dim_attract1.json --states work/captures/states_dim --slots 5,6
    python3 -I tools/dim_capture.py pictures work/captures/dim_attract1.json
        (each dim's saved pictures against its first: the factor between them, the brightness words' own and the correlation)

One PINE client at a time: a second one takes the emulator's connection from the first.
"""
from __future__ import annotations

import argparse
import io
import json
import logging
import os
import shutil
import struct
import sys
import time
from typing import Any

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import state_capture  # noqa: E402
from pine_dump import Pine  # noqa: E402
from swing_capture import BUILDS, F_COUNTER, read  # noqa: E402

log = logging.getLogger('dim_capture')

SCENE, DIMMING, BRIGHTNESS, HOLD = 0x41a708, 0x421d88, 0x41a75c, 0x398f5c
PHASE = 0x419728
COUNTER = BUILDS['B03']['fighters'][0] + F_COUNTER
AFTER = 4.0                              # seconds polled from a dim's start


def poll(pine: Any) -> dict[str, Any]:
    word = {k: read(pine, a, 4) for k, a in (('scene', SCENE), ('dimming', DIMMING), ('bright', BRIGHTNESS), ('hold', HOLD),
                                            ('counter', COUNTER), ('phase', PHASE))}
    out: dict[str, Any] = {k: struct.unpack('<i', v)[0] for k, v in word.items()}
    out['bright'] = struct.unpack('<f', word['bright'])[0]
    out['hold'] = word['hold'][0]
    return out


def booted(pine: Any, timeout: float = 90.0) -> dict[str, Any]:
    """The first poll the emulator answers (its socket is there before its machine)."""
    t0 = time.time()
    while True:
        try:
            return poll(pine)
        except RuntimeError:
            if time.time() - t0 > timeout:
                raise
            time.sleep(1.0)


def capture(pine: Any, dims: int, scene: int, at: list[float], slots: list[int], states: str | None, timeout: float) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    prev, t0 = booted(pine), time.time()
    last = prev['scene']                 # the scene of the last poll without a dim
    while len(out) < dims and time.time() - t0 < timeout:
        p = poll(pine)
        if p['dimming'] and not prev['dimming'] and last == scene:
            polls, saved, since = [p], [], time.time()
            while time.time() - since < AFTER:
                p = poll(pine)
                if p != polls[-1]:
                    polls.append(p)
                if states and len(saved) < min(len(at), len(slots)) and p['dimming'] and p['bright'] <= at[len(saved)]:
                    pine.save_state(slots[len(saved)])
                    saved.append(dict(bright=p['bright'], slot=slots[len(saved)]))
            for k, s in enumerate(saved):
                src = state_capture.slot_path(s.pop('slot'))
                if state_capture.wait_saved(src, since - 1.0):
                    s['state'] = os.path.join(states, 'dim%d_%d.p2s' % (len(out), k))
                    shutil.copyfile(src, s['state'])
            out.append(dict(scene=scene, polls=polls, pictures=[s for s in saved if 'state' in s]))
            log.info('dim %d: %d polls, %d states', len(out), len(polls), len(saved))
            p = poll(pine)
        if not p['dimming']:
            last = p['scene']
        prev = p
    return out


def steps(dim: dict[str, Any]) -> list[dict[str, Any]]:
    """The dim's polls up to its end, one for each new brightness or hold."""
    out: list[dict[str, Any]] = []
    for p in dim['polls']:
        if not out or (p['bright'], p['hold'], p['dimming']) != (out[-1]['bright'], out[-1]['hold'], out[-1]['dimming']):
            out.append(p)
        if not p['dimming']:
            break
    return out


def picture(path: str) -> np.ndarray:
    return np.asarray(Image.open(io.BytesIO(state_capture.members(path)['Screenshot.png'])).convert('RGB')).astype(float)


def factor(a: np.ndarray, b: np.ndarray) -> tuple[float, float]:
    """The k of b = k a over both pictures (least squares), and their correlation."""
    return float((a * b).sum() / (a * a).sum()), float(np.corrcoef(a.ravel(), b.ravel())[0, 1])


def pictures(dim: dict[str, Any]) -> list[tuple[float, float, float]]:
    """(the pictures' factor, the brightness words' own, the correlation) of each saved picture against the first."""
    shots = [(p['bright'], picture(p['state'])) for p in dim['pictures']]
    return [(*factor(shots[0][1], s)[:1], b / shots[0][0], factor(shots[0][1], s)[1]) for b, s in shots[1:]]


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--out', required=True)
    c.add_argument('--states', help='the folder of the saved states (none: no states)')
    c.add_argument('--slots', default='', help='the save slots to use, comma-separated')
    c.add_argument('--at', default='0.8,0.35', help='the brightness of each state')
    c.add_argument('--dims', type=int, default=2)
    c.add_argument('--scene', type=int, default=8)
    c.add_argument('--timeout', type=float, default=900.0)
    p = sub.add_parser('pictures')
    p.add_argument('capture')
    a = ap.parse_args(argv)
    if a.cmd == 'pictures':
        with open(a.capture) as f:
            for k, d in enumerate(json.load(f)):
                for got, want, corr in pictures(d):
                    print('dim %d: the picture x %.3f, the brightness x %.3f, correlation %.4f' % (k, got, want, corr))
        return 0
    if a.states:
        os.makedirs(a.states, exist_ok=True)
    out = capture(Pine(), a.dims, a.scene, [float(x) for x in a.at.split(',')], [int(x) for x in a.slots.split(',') if x], a.states, a.timeout)
    with open(a.out, 'w') as f:
        json.dump(out, f, indent=1)
    return 0 if len(out) == a.dims else 1


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    sys.exit(main(sys.argv[1:]))
