#!/usr/bin/env python3
"""Ground-truth capture of the sound engine's buses and sliders (docs/05-rendering-audio-ui.md 5.1 "The buses and sliders") from a
running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for remake/tests/test_sound_bus.gd (SC3_SOUND_CAPTURE).

`capture` first polls the attract (`--attract` seconds), then joins on free play and plays a Standard bout with the driver of
tools/results_capture.py, so the capture holds the attract, the join, the mode select, the select, a battle load and a bout.
Every poll reads the frame 0x398f88 before and after, the scene 0x41a708, the battle phase 0x419728, the five sliders 0x53c008
(current, step, target each), the words of the buses 6 .. 14 (0x464484 + 4 bus) and the 32 bus volumes 0x55090c + 0x20 bus.
sc3_sound_frame writes them within a frame: a poll is kept only when two reads in one frame agree (`ok`), and `reduce` keeps the
last such poll of each frame.

`voices` polls the voices instead, of the attract or (--play) of a Standard run from the join on, for remake/tests/test_voice_mix.gd
(SC3_VOICE_CAPTURE): the key-ons asleep (the 16 task
pointers 0x528e28 and their tasks: function, frames left +0x26, the request +0x50), the bank engine 0x45f078 (its copy state +8), the
engine's shift register 0x4e49b0 and the 48 voice records 0x552578, with every bank entry a voice names.

    python3 -I tools/sound_capture.py capture --out work/captures/sound_state1.json
    python3 -I tools/sound_capture.py voices --seconds 330 --out work/captures/voices_attract1.json
    python3 -I tools/sound_capture.py voices --play --seconds 90 --out work/captures/voices_standard1.json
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
ASLEEP, SLEEPERS = 0x528e28, 16            # FUN_00275628's list of the key-ons that wait
TASK_READ = 0xb0
ENGINE, ENGINE_READ = 0x45f078, 0x20
REGISTER = 0x4e49b0
VOICES_AT, VOICE, VOICES = 0x552578, 0x6c, 48
V_ENTRY, ENTRY = 0x20, 0x50                # a voice's bank entry
RAM_TOP = 0x2000000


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


class VoicePoll:
    """The voices and the key-ons asleep: `poll` keeps the last read of each frame whose blocks two reads agree on."""

    def __init__(self, p: Any) -> None:
        self.p = p
        self.frames: list[dict[str, Any]] = []
        self.entries: dict[str, str] = {}
        self.tasks: list[int] = []
        self.known: set[int] = set()

    def poll(self, part: str = 'attract') -> None:
        from swing_capture import Batch
        b = Batch()
        for key, at, size in (('fr', L.FRAMES, 4), ('phase', PHASE, 4), ('scene', L.SCENE, 4), ('asleep', ASLEEP, 4 * SLEEPERS),
                              ('engine', ENGINE, ENGINE_READ), ('reg', REGISTER, 2), ('voices', VOICES_AT, VOICE * VOICES)):
            b.add(key, at, size)
        for a in self.tasks:
            b.add(a, a, TASK_READ)
        new = sorted(self.known - {int(k) for k in self.entries})
        for a in new:
            b.add(('entry', a), a, ENTRY)
        b.add('fr2', L.FRAMES, 4)
        r1, r2 = b.run(self.p), b.run(self.p)
        for a in new:
            self.entries[str(a)] = r1[('entry', a)].hex()
        now = [L.u32(r1['asleep'], 4 * k) for k in range(SLEEPERS)]
        want = [a for a in now if 0x100000 <= a < RAM_TOP]
        settled = r1 == r2 and r1['fr'] == r1['fr2'] and all(a in self.tasks for a in want)
        self.tasks = want
        if not settled:
            return
        self.known |= {a for a in (L.u32(r1['voices'], VOICE * k + V_ENTRY) for k in range(VOICES)) if 0x100000 <= a < RAM_TOP}
        row = {'frame': L.u32(r1['fr']), 'part': part, 'scene': L.s32(r1['scene']), 'phase': L.s32(r1['phase']),
               'tasks': {str(k): [a, r1[a].hex()] for k, a in enumerate(now) if a in want}, 'engine': r1['engine'].hex(),
               'reg': r1['reg'].hex(), 'voices': r1['voices']}
        if self.frames and self.frames[-1]['frame'] == row['frame']:
            self.frames[-1] = row
        else:
            self.frames.append(row)

    def data(self) -> dict[str, Any]:
        """{frames, entries}: a frame's `voices` hold the records that changed since the frame before (all of the first's)."""
        out, last = [], None
        for f in self.frames:
            v = f['voices']
            out.append({**f, 'voices': {str(k): v[VOICE * k:VOICE * (k + 1)].hex() for k in range(VOICES)
                                        if last is None or v[VOICE * k:VOICE * (k + 1)] != last[VOICE * k:VOICE * (k + 1)]}})
            last = v
        return {'frames': out, 'entries': self.entries}


class VoiceDriver(R.Driver):
    """The Standard run's driver polling the voices."""

    def __init__(self, pine: Any) -> None:
        super().__init__(pine)
        self.voices = VoicePoll(pine)

    def sample(self, part: str, with_run: bool = False) -> None:   # noqa: ARG002 (the base's signature)
        self.voices.poll(part)


def voices(p: Any, seconds: float, play: bool = False) -> dict[str, Any]:
    """`seconds` of the attract, or with `play` a Standard run from the join on, the pads idle in the bout."""
    d = VoiceDriver(p)
    if play:
        d.start()
    t0 = time.time()
    while time.time() - t0 < seconds:
        if play:
            d.pad(0)
        d.sample('battle' if play else 'attract')
    return d.voices.data()


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--attract', type=float, default=60.0, help='seconds of the attract before the join')
    c.add_argument('--seconds', type=float, default=60.0, help='seconds from the battle load on')
    c.add_argument('--out', required=True)
    v = sub.add_parser('voices')
    v.add_argument('--seconds', type=float, default=180.0)
    v.add_argument('--play', action='store_true', help='join and play a Standard run instead of the attract')
    v.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            log.info('\n'.join(summary(json.load(fh))))
        return 0
    p = L.connect()
    if a.cmd == 'voices':
        try:
            data = voices(p, a.seconds, a.play)
        finally:
            p.close()
        with open(a.out, 'w') as fh:
            json.dump(data, fh)
        log.info('%d frames, %d entries -> %s', len(data['frames']), len(data['entries']), a.out)
        return 0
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
