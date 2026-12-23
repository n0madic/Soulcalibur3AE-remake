#!/usr/bin/env python3
"""The random fighter's reload between two rounds on PCSX2x6 (B03) via PINE (tools/pine_dump.py): a Standard run played as
Olcadan, the opponent at one point of life in every fight, and per game frame the battle's words, the curtain and both
fighters' file words from the select to the end of `--rounds` rounds.
docs/05 3.3 "Phase 0xa", docs/04 2.2.1 "Olcadan's reload".

    python3 -I tools/reload_capture.py capture --out work/captures/reload_standard1.json [--rounds 5] [--lose 2]
    python3 -I tools/reload_capture.py summary work/captures/reload_standard1.json   (each phase 0xa and each load, step by step)

Start it right after the emulator (joins from the attract).  `--lose N`: the player's life goes to one point instead in the
Nth fight.  Checked by remake/tests/test_round_reload.gd (SC3_RELOAD_CAPTURE = the capture's absolute path).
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

log = logging.getLogger('reload_capture')

FIGHT = 2
OLCADAN = 0x25
SELECT_STEPS = 40
ROW = (0x1e, 0xf, 8, 6, 0x30, 0x14, 0xe, 9)     # the fighters of his row, Li Long .. Hwang (docs/04 2.2.2)
# the globals of a frame: name -> (B03 address, struct format)
WORDS = {
    'profile': (0x419702, 'h'), 'world': (0x419710, 'h'), 'mode': (0x41971e, 'h'), 'phase': (0x419728, 'i'),
    'time': (0x41972c, 'i'), 'next': (0x41a0d0, 'i'), 'step': (0x422d6c, 'i'), 'word': (0x41a760, 'i'),
    'share': (0x41a74c, 'f'), 'copy': (0x41a774, 'i'), 'curtain': (0x42b108, 'I'),
}
FIGHTERS = (0x3dd380, 0x3fb500)
# a fighter's words: name -> (offset, struct format); the marks of the loaded files, the loaders' states, the round words
FIELDS = {
    'id': (0x2320, 'h'), 'res': (0x2322, 'h'), 'res2': (0x2324, 'h'), 'res3': (0x2326, 'h'), 'char': (0x232c, 'h'),
    'k': (0x232e, 'h'), 'w': (0x235a, 'h'), 'w2': (0x235c, 'h'), 'loaded_w': (0x236c, 'h'), 'index': (0x236e, 'h'),
    'model': (0x5350, 'i'), 'weapon': (0x5354, 'i'), 'pack': (0x5360, 'i'), 'wins': (0x39c8, 'h'), 'result': (0x39d8, 'i'),
    'ai_set': (0x26d8, 'i'), 'ai_file': (0x3de0, 'I'), 'ai_ready': (0x3de4, 'i'), 'kind': (0x22c6, 'B'),
    'camera_ready': (0x3d90, 'i'), 'motion': (0x26e4, 'h'), 'life': (0x3a0c, 'f'),
}
COUNTERS, COUNTER_SIZE = 0x522d20, 0xf0        # the random pick's counters, a side after the other
C_FRAMES, C_OPENING, C_STAGE = 0x28, 0x108, 0x128   # the curtain task's words
BRAINS, BRAIN_SIZE = 0x44bd28, 0x1ad8          # each side's brain; its command file's size +0x858 and set-up flag +0x860
B_FILE_SIZE, B_SET = 0x858, 0x860


def counters(raw: bytes) -> list:
    """Each side's counters that are not 0, as [[id, count], ..]."""
    return [[[i, c] for i, c in enumerate(raw[s * COUNTER_SIZE:(s + 1) * COUNTER_SIZE]) if c] for s in range(2)]


def key(s: dict[str, Any]) -> tuple:
    """What a summary line tells: the frame's words but the clocks."""
    return (s['scene'], s['profile'], s['phase'], s['step'], s['word'], s['world'], tuple(s['curtain'][1:]) if s['curtain'] else None,
            tuple((f['id'], f['res'], f['w'], f['w2'], f['index'], f['model'], f['weapon'], f['pack'], f['ai_set'], f['ai_ready'])
                  for f in s['fighters']), str(s['counters']))


def summary(frames: list) -> list:
    out, prev = [], None
    for s in frames:
        k = key(s)
        if k == prev:
            continue
        prev = k
        fs = ' | '.join('id %x res %x w %d/%d index %d files %d %d %d ai %d %d wins %d' % (f['id'], f['res'], f['w'], f['w2'], f['index'],
                        f['model'], f['weapon'], f['pack'], f['ai_set'], f['ai_ready'], f['wins']) for f in s['fighters'])
        out.append('%d scene %x profile %d phase %x t %d next %x step %d word %d world %d curtain %s | %s | %s' % (
            s['frame'], s['scene'], s['profile'], s['phase'], s['time'], s['next'], s['step'], s['word'], s['world'], s['curtain'], fs, s['counters']))
    return out


class Driver(R.Driver):
    def __init__(self, pine):
        super().__init__(pine)
        self.last = -1

    def sample(self, part: str, with_run: bool = False) -> dict[str, Any] | None:   # noqa: ARG002 (the base's signature)
        from swing_capture import Batch
        frame = L.u32(self.read(L.FRAMES, 4))
        if frame == self.last:
            return None
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('scene', L.SCENE, 4)
        for n, (a, f) in WORDS.items():
            b.add(n, a, struct.calcsize(f))
        for i, f in enumerate(FIGHTERS):
            for n, (o, fmt) in FIELDS.items():
                b.add('%s%d' % (n, i), f + o, struct.calcsize(fmt))
        b.add('counters', COUNTERS, 2 * COUNTER_SIZE)
        for i in range(2):
            b.add('ai%d' % i, BRAINS + i * BRAIN_SIZE + B_FILE_SIZE, B_SET + 4 - B_FILE_SIZE)
        b.add('fr2', L.FRAMES, 4)
        r = b.run(self.p)
        s: dict[str, Any] = {'part': part, 'frame': L.u32(r['fr']), 'clean': L.u32(r['fr']) == L.u32(r['fr2']), 'scene': L.s32(r['scene'])}
        for n, (_, f) in WORDS.items():
            s[n] = struct.unpack('<' + f, r[n])[0]
        s['fighters'] = [{n: struct.unpack('<' + fmt, r['%s%d' % (n, i)])[0] for n, (_, fmt) in FIELDS.items()} for i in range(2)]
        s['counters'] = counters(r['counters'])
        s['ai'] = [[struct.unpack_from('<H', r['ai%d' % i])[0], struct.unpack_from('<i', r['ai%d' % i], B_SET - B_FILE_SIZE)[0]] for i in range(2)]
        at, s['curtain'] = s['curtain'], None
        if 0x100000 <= at < 0x2000000:
            c = Batch()
            for n, o in (('frames', C_FRAMES), ('opening', C_OPENING), ('stage', C_STAGE)):
                c.add(n, at + o, 4)
            c.add('fr', L.FRAMES, 4)
            q = c.run(self.p)
            if L.u32(q['fr']) == s['frame']:                 # else read in a later frame: left out
                s['curtain'] = [L.s32(q[n]) for n in ('frames', 'opening', 'stage')]
            else:
                s['clean'] = False
        self.last = s['frame']
        self.samples.append(s)
        return s

    def player_id(self) -> int:
        return struct.unpack('<h', self.read(FIGHTERS[0] + FIELDS['id'][0], 2))[0]

    def step(self, bits):
        """One write of the pad (held longer, the repeat word moves the cursor every frame), then the cell's fighter let load."""
        self.pad(bits)
        time.sleep(0.02)
        self.hold(0, 0.5, 'select')

    def to_olcadan(self):
        """The cursor on Olcadan's cell (docs/04 2.2.2: the row of Li Long and Hwang): down a row while the row is another, then
        right, until the side's id stays his."""
        for _ in range(SELECT_STEPS):
            at = self.player_id()
            if at == OLCADAN:
                self.hold(0, 1.0, 'select')
                if self.player_id() == OLCADAN:
                    return
                continue
            self.step(L.PAD_RIGHT if at in ROW else L.PAD_DOWN)
        raise SystemExit('the select\'s cursor did not reach Olcadan')

    def start(self):
        log.info('mode select %s', self.until_scene(L.SCENE_MODES, L.PAD_START, 300, 'join'))
        self.hold(0, 1.0, 'mode')
        if not self.to_entry(self.ENTRY):
            raise SystemExit('the mode select\'s cursor did not reach %s' % self.NAME)
        self.hold(0, 0.6, 'mode')
        log.info('select %s', self.until_scene(L.SCENE_SELECT, L.PAD_A, 30, 'mode'))
        self.hold(0, 2.0, 'select')
        self.to_olcadan()
        log.info('battle %s', self.until_scene(L.SCENE_BATTLE, L.PAD_A, 90, 'select', 1.2))
        if self.player_id() != OLCADAN:
            raise SystemExit('the battle is not Olcadan\'s')

    def run(self, seconds, rounds=5, lose=0):
        self.samples = []
        self.start()
        t0, polls, fights, was = time.time(), 0, 0, -1
        while time.time() - t0 < seconds:
            s = self.sample('run')
            if s is None:
                continue
            polls += 1
            if s['phase'] == FIGHT and was != FIGHT and s['profile'] == 1:
                fights += 1
                log.info('fight %d at frame %d: %s', fights, s['frame'], [(hex(f['id']), hex(f['res']), f['w']) for f in s['fighters']])
            was = s['phase']
            if fights > rounds:
                break
            if s['phase'] == FIGHT and s['profile'] == 1 and s['scene'] == L.SCENE_BATTLE:
                down = 0 if fights == lose else 1        # the side one hit from its end
                if s['fighters'][down]['life'] > 1.0:
                    self._write([(FIGHTERS[down] + L.F_LIFE, L.ONE)])
                self.pad((L.PAD_A | L.PAD_RIGHT if polls % 6 < 3 else 0) if down else 0)
            else:
                self.pad(0)
            self.free()
        return self.samples


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=900.0, help='the polling time from the first battle on')
    c.add_argument('--rounds', type=int, default=5, help='the fights to see')
    c.add_argument('--lose', type=int, default=0, help='the fight the player is made to lose (0: none)')
    c.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('file')
    a = ap.parse_args(argv[1:])
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.file, encoding='utf-8') as f:
            print('\n'.join(summary(json.load(f)['frames'])))
        return 0
    from intro_capture import connect
    p = connect()
    if p is None:
        log.error('no PINE')
        return 1
    d = Driver(p)
    try:
        frames = d.run(a.seconds, a.rounds, a.lose)
    finally:
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        with open(a.out, 'w', encoding='utf-8') as f:
            json.dump({'about': 'reload_capture', 'frames': d.samples}, f)
        p.close()
    log.info('%d frames -> %s', len(frames), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
