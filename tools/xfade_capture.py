#!/usr/bin/env python3
"""Ground-truth capture of the picture cross-fade X-Fade (FUN_0014e368, B03 = A10; docs/05-rendering-audio-ui.md 3.3 "The picture
cross-fade") from a running PCSX2x6 (B03) via PINE, for remake/tests/test_cross_fade.gd (SC3_XFADE_CAPTURE).

It watches the attract without a pad.  Every poll reads the vsync count 0x398f88, the scene, the battle globals 0x419700 (the kind
+0x1c, the phase +0x28 and its frame +0x2c), the director's mode, the X-Fade's busy flag DAT_0039b8d0, the display hold
DAT_00398f5c, the frame pacing flag DAT_00398f57 and the renderer's (DAT_00393bb4) copy words +0xe8 .. +0xff (+0xef the copy
state: 5 asked for, 0xff done, set and served within one frame; +0xf8 the CROSSFADE buffer, +0xfc the frame buffer object the
copy came from, +8 of the renderer for the X-Fade's mode 5).  While the busy flag is set it finds the X-Fade
tasks by their update function (+0x14: FUN_0014e1c0 the first update, FUN_0014e030 the wait for the copy, FUN_0014df88 the fade)
and reads their words: +0x9c the sprite's alpha, +0xc0 the elapsed frames, +0xc8 the frames, +0x25 the end flag.  `reduce`
keeps the last clean poll of each vsync.

Every poll also reads the render context's (pointer DAT_00398408) brightness +0x410 and its sprite scale +0x380 .. +0x38c (+0x384 = the
brightness x 128, the factor FUN_00110128 packs a sprite's RGBA with); on a poll whose brightness is not 1 it counts the live X-Fade tasks
(`xfades`, busy flag or not: the 60-frame task runs on after the busy flag clears), to see whether the effect dimming (FUN_001447e8) or
1029's FUN_00213b90 ever change a fade's sprite (docs/05 3.3 "The sprite's alpha").

Once a new cross-fade's copy is made it saves the copied picture (the buffer +0xf8: 640 x 448, 3 bytes a pixel, the frame buffer's PSMCT24
as FUN_0013bf28 stores it) as a PNG into `--pictures`.

    python3 -I tools/xfade_capture.py capture --out work/captures/xfade_attract1.json --pictures work/captures/xfade_pictures1
    python3 -I tools/xfade_capture.py summary work/captures/xfade_attract1.json
    python3 -I tools/xfade_capture.py probe --out work/captures/xfade_probe1.json --pictures work/captures/xfade_probe1

`probe` asks for the renderer's copy itself (one data byte: +0xef = 5, the state the X-Fade's first update writes) at chosen frames of an
attract bout's phases and keeps each copy as a picture, to see what the copy holds apart from the X-Fade's own timing (docs/05 3.3
"Status of the open parts").  The game's own X-Fades are left alone: a request waits for the copy state to be idle.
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

import legend_capture as L  # noqa: E402

log = logging.getLogger('xfade_capture')

RENDERER_PTR = 0x393bb4
CONTEXT_PTR = 0x398408                   # the render context (FUN_0010fc48's +0x380, FUN_00129f00's +0x410)
C_SCALE, C_BRIGHT = 0x380, 0x410
R_WORDS, R_SIZE = 0xe8, 0x18             # +0xe8 .. +0xff of the renderer
BUSY, HOLD, PACE = 0x39b8d0, 0x398f5c, 0x398f57
DIRECTOR = 0x445808 - 0x600
UPDATES = {0x14e1c0: 1, 0x14e030: 2, 0x14df88: 3}
T_UPDATE, T_ALPHA, T_ELAPSED, T_FRAMES = 0x14, 0x9c, 0xc0, 0xc8
TASK_READ = 0xd0
WIDTH, HEIGHT = 640, 448
EE_LOW, EE_HIGH = 0x100000, 0x2000000


def u8(b, o=0):
    return b[o]


def decode(g: bytes, r: bytes, busy: int, hold: int, pace: int, director: int) -> dict:
    return {'kind': L.s32(g, 0x1c), 'phase': L.s32(g, 0x28), 'time': L.s32(g, 0x2c), 'director': director,
            'busy': busy, 'hold': hold, 'pace': pace, 'save': u8(r, 0), 'copy': u8(r, 0xef - R_WORDS),
            'copy_mode': u8(r, 0xf0 - R_WORDS), 'buffer': L.u32(r, 0xf8 - R_WORDS), 'copied': L.u32(r, 0xfc - R_WORDS)}


def decode_task(t: bytes) -> dict:
    return {'stage': UPDATES.get(L.u32(t, T_UPDATE), 0), 'state': t[0xe], 'dead': t[0x25],
            'alpha': L.f32(t, T_ALPHA), 'elapsed': L.f32(t, T_ELAPSED), 'frames': L.f32(t, T_FRAMES)}


def reduce(samples: list) -> list:
    """The last clean poll of each vsync, in order."""
    out: dict = {}
    for s in samples:
        if s['clean']:
            out[s['frame']] = {k: v for k, v in s.items() if k != 'clean'}
    return [out[k] for k in sorted(out)]


def fades(frames: list) -> list:
    """The cross-fades seen: [(the first vsync with the busy flag, the vsync it clears, the phase and its frame at the start,
    the vsyncs of the copy request and of its end, the (vsync, stage, elapsed, alpha) of each task poll)]."""
    out, cur = [], None
    for f in frames:
        if f['busy'] and cur is None:
            cur = {'start': f['frame'], 'phase': f['phase'], 'time': f['time'], 'kind': f['kind'], 'request': None,
                   'copied': None, 'end': None, 'tasks': []}
        if cur is None:
            continue
        if f['copy'] == 5 and cur['request'] is None:
            cur['request'] = f['frame']
        if f['copy'] == 0xff and cur['request'] is not None and cur['copied'] is None:
            cur['copied'] = f['frame']
        for t in f.get('tasks', []):
            cur['tasks'].append((f['frame'], t['stage'], t['elapsed'], t['alpha']))
        if not f['busy']:
            cur['end'] = f['frame']
            out.append(cur)
            cur = None
    if cur is not None:
        out.append(cur)
    return out


def dimmed(frames: list) -> list:
    """The runs of vsyncs whose context brightness is not 1: [(first, last, phase, its frame, lowest brightness, most X-Fade
    tasks alive)]."""
    out, cur = [], None
    for f in frames:
        if 'bright' not in f:
            continue
        if f['bright'] != 1.0:
            if cur is None:
                cur = [f['frame'], f['frame'], f['phase'], f['time'], f['bright'], 0]
            cur[1] = f['frame']
            cur[4] = min(cur[4], f['bright'])
            cur[5] = max(cur[5], f.get('xfades', 0))
        elif cur is not None:
            out.append(tuple(cur))
            cur = None
    if cur is not None:
        out.append(tuple(cur))
    return out


def summary(cap: dict) -> list:
    frames = cap['frames']
    if not frames:
        return ['no frames']
    lines = ['%d frames, vsync %d .. %d' % (len(frames), frames[0]['frame'], frames[-1]['frame'])]
    for a, z, ph, t, lo, xf in dimmed(frames):
        lines.append('brightness below 1 from vsync %d to %d (phase %#x frame %d): lowest %.4f, X-Fade tasks %d' % (a, z, ph, t, lo, xf))
    for x in fades(frames):
        lines.append('fade from vsync %d (kind %d, phase %#x frame %d): request %s, copied %s, end %s' % (
            x['start'], x['kind'], x['phase'], x['time'], x['request'], x['copied'], x['end']))
        for fr, stage, el, al in x['tasks'][:4] + x['tasks'][-2:]:
            lines.append('  vsync %d stage %d elapsed %.1f alpha %.4f' % (fr, stage, el, al))
    for p in cap.get('pictures', []):
        lines.append('picture %s (vsync %d)' % (p['file'], p['frame']))
    return lines


def picture(raw: bytes, path: str) -> None:
    from PIL import Image
    Image.frombytes('RGB', (WIDTH, HEIGHT), raw[:WIDTH * HEIGHT * 3]).save(path)


class Driver(L.Driver):
    def __init__(self, pine, pictures: str | None):
        super().__init__(pine)
        self.renderer = 0                                     # DAT_00393bb4, read once the game has set it up
        self.context = 0                                      # DAT_00398408, likewise
        self.samples: list = []
        self.tasks: list = []
        self.pictures_dir = pictures
        self.pictures: list = []
        self.was_busy = False
        self.ended = 0
        self.pending = False

    def find(self) -> list:
        """The X-Fade tasks: the pool's update words (+0x14) and flags (+0xc) only."""
        from swing_capture import Batch
        base = (L.u32(self.read(L.MANAGER_PTR, 4)) + L.POOL_ALIGN) & ~0xf
        b = Batch()
        for i in range(L.TASKS):
            b.add(i, base + i * L.TASK_SIZE + 8, 0x10)
        r = b.run(self.p)
        return [base + i * L.TASK_SIZE for i in range(L.TASKS)
                if struct.unpack_from('<H', r[i], 4)[0] != L.FREE and L.u32(r[i], 0xc) in UPDATES]

    def sample(self, part, with_run=False):                   # noqa: ARG002 (the base driver's signature)
        from swing_capture import Batch
        if not EE_LOW <= self.renderer < EE_HIGH:
            self.renderer = L.u32(self.read(RENDERER_PTR, 4))
        if not EE_LOW <= self.context < EE_HIGH:
            self.context = L.u32(self.read(CONTEXT_PTR, 4))
        ctx = self.context if EE_LOW <= self.context < EE_HIGH else EE_LOW
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('scene', L.SCENE, 4)
        b.add('g', L.G, L.G_SIZE)
        b.add('r', (self.renderer if EE_LOW <= self.renderer < EE_HIGH else EE_LOW) + R_WORDS, R_SIZE)
        b.add('busy', BUSY, 1)
        b.add('hold', HOLD, 1)
        b.add('pace', PACE, 1)
        b.add('dir', DIRECTOR, 4)
        b.add('scale', ctx + C_SCALE, 0x10)
        b.add('bright', ctx + C_BRIGHT, 4)
        for k, t in enumerate(self.tasks):
            b.add('t%d' % k, t, TASK_READ)
        b.add('fr2', L.FRAMES, 4)
        r = b.run(self.p)
        s = {'frame': L.u32(r['fr']), 'clean': L.u32(r['fr']) == L.u32(r['fr2']), 'part': part, 'scene': L.s32(r['scene'])}
        s.update(decode(r['g'], r['r'], r['busy'][0], r['hold'][0], r['pace'][0], L.s32(r['dir'])))
        s['kind'] &= 0xffff                                   # +0x1c is a half word (+0x1e the mode)
        s['bright'] = L.f32(r['bright'])
        s['scale'] = [L.f32(r['scale'], 4 * k) for k in range(4)]
        if s['bright'] != 1.0:
            s['xfades'] = len(self.find())
        tasks = [decode_task(r['t%d' % k]) for k in range(len(self.tasks))]
        s['tasks'] = [t for t in tasks if t['stage']]
        self.samples.append(s)
        if s['busy'] and (not self.tasks or not s['tasks']):
            self.tasks = self.find()
        if not s['busy']:
            self.tasks = []
        if s['busy'] and not self.was_busy:
            self.pending = True
        if self.pending and s['copy'] == 0xff and s['tasks'] and self.pictures_dir and EE_LOW <= s['buffer'] < EE_HIGH:
            self.pending = False                              # the copy stays in the buffer until the next one
            self._picture(s)
        if self.was_busy and not s['busy']:
            self.ended += 1
        self.was_busy = bool(s['busy'])
        return s

    def _picture(self, s):
        path = os.path.join(str(self.pictures_dir), 'copy_%d.png' % s['frame'])
        picture(self.read(s['buffer'], WIDTH * HEIGHT * 3), path)
        self.pictures.append({'frame': s['frame'], 'file': path})
        log.info('picture %s', path)

    def attract(self, seconds, count):
        t0 = time.time()
        while time.time() - t0 < seconds and self.ended < count:
            self.sample('attract')
            if len(self.samples) % 2000 == 0:
                self.pad(0)


PROBE_PHASES = {1: (20, 8), 5: (30, 6), 4: (5, 3)}      # phase -> (the first frame of it to ask in, how many copies)
PROBE_WINDOWS = {1: (136, 9999), 2: (0, 8)}              # --window: phase -> (the first, the last frame of it to ask in)
OVERLAY_OFF = (0x3df6c4, 0x3fd844)                       # the words FUN_001a2708 tests: the credit overlay draws nothing while one is positive
PROBE_GAP = 6                                            # vsyncs to wait between two requests of one phase


class Probe(Driver):
    """Asks for the copy itself in the phases of an attract bout (no X-Fade task: the copy word +0xef is 5 for one frame)."""

    def __init__(self, pine, pictures: str):
        super().__init__(pine, pictures)
        self.requests: list = []
        self.done: dict = {}
        self.last_ask = 0

    def _state(self) -> int:
        return self.read(self.renderer + 0xef, 1)[0]

    def ask(self, s: dict) -> None:
        """Writes the request and, once the game serves it (+0xef 0xff), keeps the buffer as a picture."""
        from pine_dump import WRITE8
        quiet = [L.s32(self.read(a, 4)) for a in OVERLAY_OFF]            # FUN_001a2708 (the credit overlay's early return)
        self.p.call(bytes([WRITE8]) + struct.pack('<IB', self.renderer + 0xef, 5))
        seen = 5
        deadline = time.time() + 0.15                         # the copy is made at the end of the frame (a vsync is 17 ms)
        while time.time() < deadline:
            seen = self._state()
            if seen == 0xff:
                break
        after = self.sample('probe')
        assert self.pictures_dir is not None                  # a probe always takes a folder (its constructor)
        path = os.path.join(self.pictures_dir, 'probe_%d_p%d_t%d.png' % (s['frame'], s['phase'], s['time']))
        if seen == 0xff and EE_LOW <= after['buffer'] < EE_HIGH:
            picture(self.read(after['buffer'], WIDTH * HEIGHT * 3), path)
        else:
            path = ''
        self.requests.append({'frame': s['frame'], 'phase': s['phase'], 'time': s['time'], 'kind': s['kind'], 'file': path,
                              'served_at': after['frame'], 'state': seen, 'source': after['copied'], 'overlay_off_words': quiet,
                              'blink': s['frame'] & 0x3f})
        self.done[s['phase']] = self.done.get(s['phase'], 0) + 1
        self.last_ask = after['frame']
        log.info('copy asked at vsync %d (phase %d frame %d, overlay words %s), served at %d: %s', s['frame'], s['phase'], s['time'],
                 quiet, after['frame'], path or 'not served (%d)' % seen)

    def run_window(self, seconds: float, bouts: int) -> None:
        """A copy at every frame of PROBE_WINDOWS (the end of an intro and the first frames of the fight's phase 2, the game's own
        X-Fade included: its copy is made by then), for `bouts` attract bouts."""
        t0 = time.time()
        seen = 0
        last_phase = 0
        while time.time() - t0 < seconds and seen < bouts:
            s = self.sample('probe')
            if s['scene'] != 8 or s['kind'] not in (1, 2):
                last_phase = 0
                continue
            if s['phase'] == 2 and last_phase == 1:
                seen += 1
            last_phase = s['phase']
            lo, hi = PROBE_WINDOWS.get(s['phase'], (1, 0))
            if lo <= s['time'] <= hi and s['frame'] != self.last_ask and self._state() in (0, 0xff):
                self.ask(s)
                self.samples.clear()

    def run(self, seconds: float) -> None:
        t0 = time.time()
        while time.time() - t0 < seconds and any(self.done.get(p, 0) < n for p, (_, n) in PROBE_PHASES.items()):
            s = self.sample('probe')
            if len(self.samples) % 2000 == 0:
                self.pad(0)
            if not (s['clean'] if 'clean' in s else True) or s['scene'] != 8 or s['kind'] not in (1, 2) or s['busy']:
                continue
            first, count = PROBE_PHASES.get(s['phase'], (0, 0))
            if (s['phase'] in PROBE_PHASES and s['time'] >= first and self.done.get(s['phase'], 0) < count
                    and s['frame'] - self.last_ask >= PROBE_GAP and self._state() in (0, 0xff)):
                self.ask(s)
                self.samples.clear()


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=600.0, help='the polling time')
    c.add_argument('--count', type=int, default=6, help='stop after this many cross-fades have ended')
    c.add_argument('--pictures', default='', help='the folder for the copied pictures (none without it)')
    c.add_argument('--out', required=True)
    q = sub.add_parser('probe')
    q.add_argument('--seconds', type=float, default=900.0)
    q.add_argument('--window', type=int, default=0, help='instead: a copy at every frame of the end of the intro and the start of phase 2, '
                   'for this many attract bouts')
    q.add_argument('--pictures', required=True)
    q.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            for line in summary(json.load(fh)):
                print(line)
        return 0
    if a.pictures:
        os.makedirs(a.pictures, exist_ok=True)
    if a.cmd == 'probe':
        p = L.connect()
        d = Probe(p, a.pictures)
        try:
            d.run_window(a.seconds, a.window) if a.window else d.run(a.seconds)
        except (OSError, KeyError, struct.error):
            log.exception('the probe stopped; the requests so far are kept')
        finally:
            p.close()
        with open(a.out, 'w') as fh:
            json.dump({'requests': d.requests}, fh, indent=1)
        log.info('%d copies -> %s', len(d.requests), a.out)
        return 0
    p = L.connect()
    d = Driver(p, a.pictures or None)
    try:
        d.attract(a.seconds, a.count)
    except (OSError, KeyError, struct.error):
        log.exception('the capture stopped; the frames so far are kept')
    finally:
        p.close()
    cap = {'frames': reduce(d.samples), 'pictures': d.pictures}
    with open(a.out, 'w') as fh:
        json.dump(cap, fh)
    log.info('%d frames, %d pictures -> %s', len(cap['frames']), len(cap['pictures']), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
