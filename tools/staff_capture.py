#!/usr/bin/env python3
"""Ground-truth capture of the staff roll (scene 0x2f, sc3_scene2f_update_staffroll [B03 0x1ffd18], docs/03 2.4 "The staff roll")
from a running PCSX2x6 (B03) via PINE (tools/pine_dump.py).

The attract loop never plays the roll, so the capture sends the game there the way a scene's code does (`sc3_scene_goto`
[0x199e40] = `DAT_0041a70c` <- the scene, then the calling scene task's dead byte +0x25; the manager FUN_00192768 starts the scene
once its counter +0x30 is below 1 and no load is pending): it waits for the title (scene 6), writes
the next scene 0x2f and kills the title's scene task.  Only data is written.  The scene's own task keeps the roll's state (the
object, B03 +0x50 .. +0x98: the state, the clock +0x74, the script's start / length / tail +0x78 / +0x7c / +0x80, the gap +0x6c /
+0x70, the picture schedule +0x88 .. +0x90, Start +0x94 / +0x98), its two slide tasks (vtable 0x4b3110, update 0x2013a8: +0x68 state,
+0x70 the slot to load, +0x74 their sprite) and the sprites (class 0x4b1190, update 0x1fe628: position +0x70.., alpha +0x93, mode
+0xc0, fade counter +0xe4 / +0xe6, depth +0xd8) and the logo sprite of the script's kind 0x10 (+0xbc of the object).  Every poll
is one record {frame, clean, scene, the decoded fields}; consecutive identical records are dropped.  Window shots of the PCSX2
window are taken as the clock passes the `--shots` values; `--state SLOT` takes the pictures from save states instead (the slot is
written over), which works while the Mac's screen is locked.

    python3 -I tools/staff_capture.py capture --out work/captures/staff_roll1.json [--shots 20,700,5380] [--shot-dir work/captures/staff_shots1] [--state SLOT]
    python3 -I tools/staff_capture.py summary work/captures/staff_roll1.json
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

log = logging.getLogger('staff_capture')

FRAMES = 0x398f88
SCENE = 0x41a708
NEXT_SCENE = 0x41a70c                    # DAT_0041a70c (FUN_00199db0)
SCENE_TASK = 0x41a724                    # DAT_0041a724: the scene's task (DAT_0041a720 is the scene manager FUN_00192768, whose own
                                         # death stops every scene change)
MODE = 0x41971e                          # DAT_0041971e: the game mode
SCENE_TITLE, SCENE_STAFF = 6, 0x2f
MANAGER_PTR = 0x39840c
TASKS, TASK_SIZE, POOL_ALIGN = 0x200, 0x190, 0x1af
T_FLAGS, T_UPDATE, T_VTABLE, T_DEAD = 0xc, 0x14, 0x4c, 0x25
FREE = 0xffff
STAFF_UPDATE = 0x1ffd18
LOGO_SLOT = 0xbc                         # the object's sprite pointers (8, +0xbc + 4 i)
SLIDES = (0x60, 0x64)                    # the object's slide task pointers
OBJ_FIELDS = (('state', 0x50, 'i'), ('t54', 0x54, 'i'), ('gap', 0x6c, 'f'), ('rest', 0x70, 'f'), ('t', 0x74, 'f'),
              ('start', 0x78, 'f'), ('length', 0x7c, 'f'), ('tail', 0x80, 'f'), ('style', 0x84, 'i'), ('slot0', 0x88, 'H'),
              ('next', 0x8a, 'H'), ('gone', 0x8c, 'H'), ('due', 0x90, 'f'), ('start_flag', 0x94, 'i'), ('start_t', 0x98, 'i'))
SLIDE_FIELDS = (('state', 0x68, 'i'), ('slot', 0x70, 'i'), ('sprite', 0x74, 'I'), ('wait', 0x78, 'i'))
SPRITE_FIELDS = (('x', 0x70, 'f'), ('y', 0x74, 'f'), ('z', 0x78, 'f'), ('w', 0x7c, 'f'), ('alpha', 0x93, 'B'), ('vis', 0xbc, 'B'),
                 ('mode', 0xc0, 'i'), ('tx', 0xd0, 'f'), ('ty', 0xd4, 'f'), ('tz', 0xd8, 'f'), ('count', 0xe4, 'h'),
                 ('limit', 0xe6, 'h'), ('dead', 0x25, 'B'), ('kill', 0xe, 'B'), ('flags', 0x6f, 'B'), ('flags2', 0xba, 'B'))


def u32(b, o=0):
    return struct.unpack_from('<I', b, o)[0]


def s32(b, o=0):
    return struct.unpack_from('<i', b, o)[0]


def decode(raw: bytes, fields) -> dict:
    return {n: struct.unpack_from('<' + c, raw, o)[0] for n, o, c in fields}


class Capture:
    def __init__(self, pine, shots, shot_dir, state_slot=0):
        from pine_dump import WRITE8, WRITE32
        from swing_capture import Batch, read
        self.p, self.Batch, self.read_ = pine, Batch, read
        self.write8, self.write32 = WRITE8, WRITE32
        self.shots = sorted(shots)
        self.shot_dir = shot_dir
        self.state_slot = state_slot
        self.window = 0
        self.shot_log = []
        self.records: list[dict] = []
        self.last = None

    def read(self, addr, size):
        return self.read_(self.p, addr, size)

    def scene(self):
        return s32(self.read(SCENE, 4))

    def pool_base(self):
        return (u32(self.read(MANAGER_PTR, 4)) + POOL_ALIGN) & ~0xf

    def find_staff(self):
        base = self.pool_base()
        pool = self.read(base, TASKS * TASK_SIZE)
        for i in range(TASKS):
            o = i * TASK_SIZE
            if u32(pool, o + T_UPDATE) == STAFF_UPDATE:
                return base + o
        return 0

    def jump(self):
        """sc3_scene_goto(0x2f, 0) from outside: the next scene, then the calling scene task's dead byte."""
        task = u32(self.read(SCENE_TASK, 4))
        log.info('scene task %#x, mode %#x', task, u32(self.read(MODE, 4)))
        self.p.call(bytes([self.write32]) + struct.pack('<II', NEXT_SCENE, SCENE_STAFF))
        self.p.call(bytes([self.write8]) + struct.pack('<IB', task + T_DEAD, 1))

    def shoot(self, t):
        if not self.shot_dir or not (self.window or self.state_slot):
            return
        os.makedirs(self.shot_dir, exist_ok=True)
        path = os.path.join(self.shot_dir, 'staff_%05d.png' % t)
        t0 = time.time()
        if self.state_slot:
            from state_capture import keep_state, members
            state = os.path.splitext(path)[0] + '.p2s'
            if keep_state(self.p, self.state_slot, state):
                with open(path, 'wb') as fh:
                    fh.write(members(state)['Screenshot.png'])
        else:
            subprocess.run(['screencapture', '-x', '-o', '-l', str(self.window), path], check=False)
        self.shot_log.append({'file': path, 'clock': t, 'seconds': round(time.time() - t0, 3)})

    def poll(self, staff):
        """One poll: the object, its slide tasks, their sprites and the logo, read between two frame counter reads."""
        b = self.Batch()
        b.add('fr', FRAMES, 4)
        b.add('scene', SCENE, 4)
        b.add('obj', staff, TASK_SIZE)
        r = b.run(self.p)
        obj = r['obj']
        fr0 = u32(r['fr'])
        b2 = self.Batch()
        slides = [u32(obj, o) for o in SLIDES]
        for i, a in enumerate(slides):
            if 0x100000 <= a < 0x2000000:
                b2.add('s%d' % i, a, TASK_SIZE)
        logos = [u32(obj, LOGO_SLOT + 4 * i) for i in range(8)]
        if 0x100000 <= logos[0] < 0x2000000:
            b2.add('logo', logos[0], TASK_SIZE)
        r2 = b2.run(self.p) if b2.ranges else {}
        sprites = {}
        b3 = self.Batch()
        for i in range(2):
            t = r2.get('s%d' % i)
            if t is not None:
                a = u32(t, 0x74)
                if 0x100000 <= a < 0x2000000:
                    b3.add('p%d' % i, a, TASK_SIZE)
        b3.add('fr', FRAMES, 4)
        r3 = b3.run(self.p)
        fr1 = u32(r3['fr'])
        rec = {'frame': fr0, 'clean': fr0 == fr1, 'scene': s32(r['scene']), 'obj': decode(obj, OBJ_FIELDS)}
        rec['obj']['sprites'] = logos
        rec['slides'] = [dict(decode(r2['s%d' % i], SLIDE_FIELDS)) if 's%d' % i in r2 else None for i in range(2)]
        for i in range(2):
            if 'p%d' % i in r3:
                sprites[i] = decode(r3['p%d' % i], SPRITE_FIELDS)
        rec['sprites'] = [sprites.get(0), sprites.get(1)]
        rec['logo'] = decode(r2['logo'], SPRITE_FIELDS) if 'logo' in r2 else None
        return rec

    def run(self, seconds):
        import credit_capture as C
        self.window = int(subprocess.run(['osascript', '-l', 'JavaScript', '-e', C.WINID_JS, C.WINDOW_OWNER], capture_output=True,
                                         text=True, check=False).stdout.strip() or 0)
        t0 = time.time()
        while self.scene() != SCENE_TITLE:
            if time.time() - t0 > 600:
                raise SystemExit('the title did not come')
            time.sleep(0.2)
        time.sleep(1.0)
        self.jump()
        t0 = time.time()
        staff = 0
        while time.time() - t0 < seconds:
            if not staff:
                staff = self.find_staff()
                if not staff:
                    if time.time() - t0 > 30:
                        raise SystemExit('the staff roll did not start')
                    continue
                log.info('staff roll task %#x at %.1f s', staff, time.time() - t0)
            rec = self.poll(staff)
            if rec['scene'] != SCENE_STAFF:
                log.info('scene %#x: the roll is over (clock %s)', rec['scene'], self.last['obj']['t'] if self.last else None)
                rec['over'] = True
                self.records.append(rec)
                break
            key = json.dumps({k: v for k, v in rec.items() if k != 'frame'}, sort_keys=True)
            if key != self.last_key() or rec['frame'] != (self.last or {}).get('frame'):
                self.records.append(rec)
            self.last = rec
            while self.shots and rec['obj']['t'] >= self.shots[0]:
                self.shoot(self.shots.pop(0))
        return {'meta': {'seconds': round(time.time() - t0, 1), 'shots': self.shot_log}, 'records': self.records}

    def last_key(self):
        if not self.records:
            return None
        r = self.records[-1]
        return json.dumps({k: v for k, v in r.items() if k != 'frame'}, sort_keys=True)


def connect(tries=120):
    from pine_dump import Pine
    for _ in range(tries):
        try:
            p = Pine(None)
            s32(Capture(p, [], '').read(SCENE, 4))
            return p
        except OSError:
            time.sleep(2)
    raise SystemExit('no PINE connection')


def summary(cap: dict) -> list:
    """The capture's size, its clock range and each change of a slide task's state or slot."""
    recs = cap['records']
    lines = ['%d records, %s s, %d shots' % (len(recs), cap['meta']['seconds'], len(cap['meta']['shots']))]
    if not recs:
        return lines + ['no records']
    lines.append('clock %s .. %s' % (recs[0]['obj']['t'], recs[-1]['obj']['t']))
    last: dict = {}
    for r in recs:
        for i, s in enumerate(r['slides']):
            key = (s['state'], s['slot']) if s else None
            if s and key != last.get(i):
                lines.append('t %8.1f frame %d slide %d state %s slot %s' % (r['obj']['t'], r['frame'], i, s['state'], s['slot']))
                last[i] = key
    return lines


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--out', required=True)
    c.add_argument('--seconds', type=float, default=150)
    c.add_argument('--shots', default='20,300,700,1500,3000,4500,5330,5380,5420,5600')
    c.add_argument('--shot-dir', default='')
    c.add_argument('--state', type=int, default=0, help='a save-state slot: the pictures from save states, not from the window')
    s = sub.add_parser('summary')
    s.add_argument('file')
    a = ap.parse_args(argv[1:])
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.file) as fh:
            for line in summary(json.load(fh)):
                print(line)
        return 0
    p = connect()
    try:
        out = Capture(p, [int(x) for x in a.shots.split(',') if x], a.shot_dir, a.state).run(a.seconds)
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(out, fh)
    log.info('%d records -> %s', len(out['records']), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
