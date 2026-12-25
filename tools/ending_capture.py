#!/usr/bin/env python3
"""Ground-truth capture of the Standard ending (the a3 scene 0x4b / 0x4c in battle phase 0x19, docs/03 2.4.1 "The ending") from a
running PCSX2x6 (B03) via PINE.

`capture` plays a Standard run to its last battle on free play (tools/results_capture.py's driver: the computer's life set to 1.0 in
each fight, the human's pad hammering A + forward, idle pads elsewhere) and, once battle phase 0x19 starts, records every frame of the
scene with tools/camera_capture.py's director capture (the views object, every sub-camera whole, the director's slot table and
records, the render context's camera, both fighters' camera blocks and current matrix arrays) plus what the ending needs: the event
block (B03 0x41a290: its clock, the event camera's state, the bytes +0xc / +0xf, the per-side words), the scene id, the screen fade's
state (0x41a738 ..), the BGM / bus volumes, and of each fighter the motion channels and clip players +0 .. +0xba0, the pose layers
+0x1940 .., the motion table and bank packs +0x4274 .., the first bytes of each bank pack (`packs`, to match the a3 file's chunks).
Window shots of the PCSX2 window are taken as the event clock passes `--shots` (frames).  Only data is written.

    python3 -I tools/ending_capture.py capture --out work/captures/ending_standard1.json [--shots 5,200,390,500,600,735] [--shot-dir work/captures/ending_shots1]
    python3 -I tools/ending_capture.py summary work/captures/ending_standard1.json
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import struct
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import camera_capture as K  # noqa: E402
import legend_capture as L  # noqa: E402
import results_capture as R  # noqa: E402

log = logging.getLogger('ending_capture')

PHASE_ENDING = 0x19
SH = K.A10_SHIFT['B03']
PHASE_AT = 0x28                          # G + 0x28 / 0x2c: the battle phase and its frame (A10 0x419d28 in the block 'g419d')
EVENT_CLOCK_AT = 0x10                    # the event block (A10 0x41a890) in the block 'ev' (A10 0x41a880 ..): the clock, an s32 in 1/300 s
EVENT_TICK = 5                           # clock units per frame
BANKS = 4
PACKS_AT = 0x427c                        # fighter + 0x427c + 4 bank: the bank's pack (MotionVM.F_PACKS; +0x4274 the motion table)
PACK_BYTES = 0x400
# the blocks the director capture does not read (A10 addresses, K.G_BLOCKS: shifted by -0x600 for B03)
EXTRA_G = {'ev': (0x41a880, 0x41a9a0), 'evid': (0x41a690, 0x41a6b0), 'fade': (0x41ad30, 0x41ad90), 'bgmv': (0x464e30, 0x464e60),
           'buses': (0x53c600, 0x53c650)}
EXTRA_F = {'fmot': (0x0, 0xba0), 'flay': (0x1940, 0x1d60), 'fpack': (0x4274, 0x4290), 'f4250': (0x4250, 0x4540)}
F_ID, F_COSTUME, F_WEAPON = 0x2320, 0x232e, 0x235a
F_SCORE = 0x4e84                         # the run's score, an f32: at FIGHT COUNT x 320 or more a fast run meets Night Terror (docs/04 2.2.3)
NIGHT_TERROR_SCORE = 1e6
LAST_BATTLE = 9
ARRAY_SLOTS = 40                         # the current matrix array's slots read (K.ARRAY_BYTES)


class Done(Exception):
    """The ending's phase is over."""


class Driver(R.Driver):
    def run_to_ending(self, seconds, rights=0, night_terror=False):
        """The Standard run up to the ending: returns once battle phase 0x19 runs.  `rights`: the cells right of the select's start
        cell of the human's fighter; `night_terror`: the score written before the last battle's pick makes it Night Terror's."""
        log.info('mode select %s', self.until_scene(L.SCENE_MODES, L.PAD_START, 300, 'join'))
        self.hold(0, 1.0, 'mode')
        if not self.to_standard():
            raise SystemExit('the mode select\'s cursor did not reach STANDARD')
        self.hold(0, 0.6, 'mode')
        log.info('select %s', self.until_scene(L.SCENE_SELECT, L.PAD_A, 30, 'mode'))
        self.hold(0, 2.0, 'select')
        for _ in range(rights):
            self.one_frame(L.PAD_RIGHT)
            self.hold(0, 0.5, 'select')
        log.info('battle %s', self.until_scene(L.SCENE_BATTLE, L.PAD_A, 90, 'select', 1.2))
        if L.decode_g(self.read(L.G, L.G_SIZE))[2] != L.MODE_STANDARD:
            raise SystemExit('the battle is not a Standard bout')
        t0 = time.time()
        polls = 0
        last_battle = None
        while time.time() - t0 < seconds:
            g = L.decode_g(self.read(L.G, L.G_SIZE))
            scene = self.scene()
            polls += 1
            if g[3] != last_battle:
                log.info('battle %d (scene 0x%x phase 0x%x)', g[3], scene, g[4])
                last_battle = g[3]
            if scene == L.SCENE_BATTLE and g[4] == PHASE_ENDING:
                return g
            if scene == L.SCENE_BATTLE and g[4] in (2, 3) and g[0] == 1:   # the fight
                if L.f32(self.read(L.FIGHTERS[1] + L.F_LIFE, 4)) > 1.0:
                    self._write([(L.FIGHTERS[1] + L.F_LIFE, L.ONE)])
                self.pad(L.PAD_A | L.PAD_RIGHT if polls % 6 < 3 else 0)
            else:
                self.pad(0)
            if night_terror and g[3] == LAST_BATTLE - 1:
                self._write([(L.FIGHTERS[0] + F_SCORE, struct.unpack('<I', struct.pack('<f', NIGHT_TERROR_SCORE))[0])])
            self.free()
        raise SystemExit('the ending did not start')

    def fighters(self) -> list:
        """Per fighter: the id, the costume and the weapon word."""
        return [[struct.unpack('<h', self.read(f + o, 2))[0] for o in (F_ID, F_COSTUME, F_WEAPON)] for f in L.FIGHTERS]

    def packs(self):
        """Per fighter: the motion table and the bank packs' addresses and first bytes (matched against the a3 file offline)."""
        out = []
        for f in L.FIGHTERS:
            head = self.read(f + 0x4274, PACKS_AT - 0x4274 + 4 * BANKS)
            ptrs = [L.u32(head, PACKS_AT - 0x4274 + 4 * b) for b in range(BANKS)]
            out.append({'fighter': f, 'kh11': L.u32(head, 0), 'packs': [
                {'at': p, 'head': self.read(p, PACK_BYTES).hex() if 0x100000 <= p < 0x2000000 else ''} for p in ptrs]})
        a3 = L.u32(self.read(0x41ab3c, 4))                    # DAT_0041ab3c: the a3 file's container (the scene's package)
        return out, a3

    def shoot(self, path):
        if self.window:
            subprocess.Popen(['screencapture', '-x', '-o', '-l', str(self.window), path])

    def capture(self, frames, timeout, shots, shot_dir):
        import credit_capture as C
        self.window = int(subprocess.run(['osascript', '-l', 'JavaScript', '-e', C.WINID_JS, C.WINDOW_OWNER], capture_output=True,
                                         text=True, check=False).stdout.strip() or 0)
        if shot_dir:
            os.makedirs(shot_dir, exist_ok=True)
        packs, a3 = self.packs()
        who = self.fighters()
        log.info('fighters (id, costume, weapon) %s', who)
        K.G_BLOCKS.update(EXTRA_G)
        K.F_BLOCKS.update(EXTRA_F)
        K.ARRAY_BYTES = 0x40 * ARRAY_SLOTS
        records: list = []
        todo = sorted(shots)
        shot_log: list = []
        t0 = time.time()

        def hook(rec):
            rec['wall'] = round(time.time() - t0, 4)
            records.append(rec)
            ev = bytes.fromhex(rec['ev'])
            clock = struct.unpack_from('<i', ev, EVENT_CLOCK_AT)[0]
            while todo and clock / EVENT_TICK >= todo[0]:
                t = todo.pop(0)
                path = os.path.join(shot_dir, 'ending_%05d.png' % t) if shot_dir else ''
                if path:
                    self.shoot(path)
                    shot_log.append({'file': path, 'frame': t, 'seconds': rec['wall']})
            phase = struct.unpack_from('<i', bytes.fromhex(rec['g419d']), PHASE_AT)[0]
            if phase != PHASE_ENDING and clock > 0:
                raise Done

        try:
            K.capture(self.p, 'B03', frames, timeout, director=True, hook=hook, keep_all=True)
        except Done:
            log.info('the ending is over')
        return {'meta': {'seconds': round(time.time() - t0, 1), 'a3_at': a3, 'fighters': who, 'shots': shot_log, 'blocks': {
            'G': {k: list(v) for k, v in K.G_BLOCKS.items()}, 'F': {k: list(v) for k, v in K.F_BLOCKS.items()}}},
            'packs': packs, 'records': records}


def summary(cap: dict) -> list:
    """The runs of (phase, event phase byte +0xc, running flag +0xf of the block) with the event clock in frames."""
    out = []
    last = None
    for r in cap['records']:
        g = bytes.fromhex(r['g419d'])
        ev = bytes.fromhex(r['ev'])
        key = (struct.unpack_from('<i', g, PHASE_AT)[0], ev[EVENT_CLOCK_AT + 0xc], ev[EVENT_CLOCK_AT + 0xf])
        if key != last:
            out.append('c %d phase 0x%x event byte +0xc %d +0xf %d, clock %d frames, wall %.2f' % (
                r['c'], key[0], key[1], key[2], struct.unpack_from('<i', ev, EVENT_CLOCK_AT)[0] // EVENT_TICK, r['wall']))
            last = key
    out.append('%d records, %d ok, %.1f s' % (len(cap['records']), sum(1 for r in cap['records'] if r['ok']), cap['meta']['seconds']))
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=2400.0, help='the run up to the ending')
    c.add_argument('--rights', type=int, default=0, help='the select\'s cells right of the start cell to the human\'s fighter')
    c.add_argument('--night-terror', action='store_true', help='the last battle against Night Terror (scene 0x4c), by the score')
    c.add_argument('--frames', type=int, default=900)
    c.add_argument('--timeout', type=float, default=120.0)
    c.add_argument('--shots', default='5,200,390,500,600,735')
    c.add_argument('--shot-dir', default='')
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
        d.run_to_ending(a.seconds, a.rights, a.night_terror)
        cap = d.capture(a.frames, a.timeout, [int(x) for x in a.shots.split(',') if x], a.shot_dir)
    finally:
        p.close()
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'w') as fh:
        json.dump(cap, fh)
    log.info('%d records -> %s', len(cap['records']), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
