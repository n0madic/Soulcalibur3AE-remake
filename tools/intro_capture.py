#!/usr/bin/env python3
"""Round-intro camera capture on PCSX2x6 (B03) via PINE (tools/pine_dump.py): free play, Start -> STANDARD -> the select (A, A),
then per game frame from the battle load on the battle profile, mode, phase and phase time, the director's mode and each of the
views object's 8 sub-cameras (pointer, vtable, weight +0x8c; sub-camera 3's angles, target and distance +0x40 .. +0x63 as `cam3`),
the director's slot 3 object (`slot3`: its count +0, variant +0x48) and both fighters' body and camera points (`points`), until the
fight phase 2 has run `--fight` frames.  docs/05 3
"Structure": mode 1's stage intro (sub-camera 3 weight 1, the others 0), mode 4's MotionCamera starting unweighted; mode 3's
"great" camera from every round's phase 1 in a player's bout.

    python3 -I tools/intro_capture.py capture --out work/captures/intro_standard1.json [--boot 30] [--fight 90]
        [--attract]   (the attract's next bout instead of a Standard run's first)
    python3 -I tools/intro_capture.py summary work/captures/intro_standard1.json   (runs of profile, phase, mode and weights)

Start it right after the emulator (the boot wait keeps free play on).  Checked by remake/tests/test_throw_camera.gd
(SC3_INTRO_CAPTURE = the capture's absolute path).
"""
import argparse
import json
import logging
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import WRITE32, Pine  # noqa: E402
from swing_capture import Batch, read  # noqa: E402

log = logging.getLogger('intro_capture')

SH = -0x600                    # B03 data = A10 - 0x600
FREE_PLAY = 0x528d98
PAD1 = 0x398490
PAD_WORDS = (0x0, 0x4, 0xc)
G = 0x419700                   # +2 profile, +0x1e mode, +0x28 phase, +0x2c phase time
FRAMES = 0x398f88
VIEWS = 0x445820 + SH
DIRECTOR = 0x445808 + SH
SUBCAMS = 8
LOAD_TASK = 0x429ff4           # the battle load's task: its state word, its kind (docs/03 2.4.1 "The battle load")
STAGE_READY = 0x41969c         # the stage's ready count
VIEWS_ROOT = 0x10              # the views object's root (its sub-camera table at +0xf8)
SUBCAM_TABLE = 0xf8
WEIGHT = 0x8c
PAD_START, PAD_A = 0x8000, 0x200
EE_LOW, EE_HIGH = 0x100000, 0x2000000
FIGHTERS = (0x3dd380, 0x3fb500)  # B03 fighter objects: the body point +0x4450, the camera point +0x3d70
F_BODY, F_CAM_POINT = 0x4450, 0x3d70
CAM3 = 3                         # the great camera's sub-camera (ThrowCamera.ORBIT_VIEW)
CAM_FIELDS, CAM_SIZE = 0x40, 0x24  # pitch, yaw, roll, -, target x / y / z, -, distance
SLOT3 = 0x443a70 + SH + 0x1d70 + 4 * 3   # the director's slot pointers (ThrowCamera.slot_object(3))
SLOT_SIZE = 0x50
VTABLES = {0x4b3dc8 + SH: 'Game', 0x4b3a08 + SH: 'Motion', 0x4b35e8: 'Stare'}   # B03 sub-camera classes


def u32(b, o=0):
    return struct.unpack_from('<I', b, o)[0]


def s32(b, o=0):
    return struct.unpack_from('<i', b, o)[0]


def _ptr(v):
    return EE_LOW <= v < EE_HIGH


def sample(pine, last):
    """One game frame's record, or None while the frame counter still reads `last`."""
    b = Batch()
    b.add('f', FRAMES, 4)
    b.add('g', G, 0x30)
    b.add('dir', DIRECTOR, 4)
    b.add('views', VIEWS, 0x20)
    b.add('load', LOAD_TASK, 8)
    b.add('stage', STAGE_READY, 4)
    r = b.run(pine)
    fr = u32(r['f'])
    if fr == last:
        return None
    g = r['g']
    rec = {'frame': fr, 'profile': struct.unpack_from('<h', g, 2)[0], 'mode': struct.unpack_from('<h', g, 0x1e)[0],
           'phase': s32(g, 0x28), 'time': s32(g, 0x2c), 'director': s32(r['dir']), 'subs': [],
           'load': [s32(g, 4), s32(r['load']), s32(r['load'], 4), s32(r['stage'])]}
    root = u32(r['views'], VIEWS_ROOT)
    if not _ptr(root):
        return rec
    raw = read(pine, root + SUBCAM_TABLE, 4 * SUBCAMS)
    subs = [u32(raw, 4 * k) for k in range(SUBCAMS)]
    b = Batch()
    for k, s in enumerate(subs):
        if _ptr(s):
            b.add(k, s, WEIGHT + 4)
    r2 = b.run(pine)
    for k, s in enumerate(subs):
        if k in r2:
            rec['subs'].append([k, s, u32(r2[k]), struct.unpack_from('<f', r2[k], WEIGHT)[0]])
    b = Batch()
    if _ptr(subs[CAM3]):
        b.add('cam3', subs[CAM3] + CAM_FIELDS, CAM_SIZE)
    b.add('slotp', SLOT3, 4)
    for k, f in enumerate(FIGHTERS):
        b.add('b%d' % k, f + F_BODY, 12)
        b.add('c%d' % k, f + F_CAM_POINT, 12)
    r3 = b.run(pine)
    if 'cam3' in r3:
        rec['cam3'] = list(struct.unpack('<9f', r3['cam3']))
    slot = u32(r3['slotp'])
    if _ptr(slot):
        raw = read(pine, slot, SLOT_SIZE)
        rec['slot3'] = [s32(raw, 0), s32(raw, 0x10), s32(raw, 0x48)] + list(struct.unpack_from('<5f', raw, 0x20))
    rec['points'] = [list(struct.unpack('<3f', r3[k])) for k in ('b0', 'c0', 'b1', 'c1')]
    rec['frame2'] = u32(read(pine, FRAMES, 4))     # a record whose frame moved during the reads is not clean
    return rec


def record(pine, fight, timeout):
    """Every frame from the battle load (profile 2) until the fight phase 2's time passes `fight`.  `load` of a frame: the load's
    counter, its task's state word and kind, the stage's ready count (docs/03 2.4.1 "The battle load")."""
    out, last, seen_load, t0 = [], None, False, time.time()
    while time.time() - t0 < timeout:
        s = sample(pine, last)
        if s is None:
            continue
        last = s['frame']
        seen_load = seen_load or s['profile'] == 2
        if seen_load:
            out.append(s)
        if seen_load and s['phase'] == 2 and s['time'] > fight:
            break
    return out


def runs(frames):
    """The capture as runs of equal (profile, phase, director mode, weighted sub-cameras): [(first record, last frame)], the
    frame gaps and the torn records (the frame moved during the reads)."""
    out, prev = [], None
    for x in frames:
        w = tuple((k, VTABLES.get(vt, hex(vt)), round(wt, 4)) for k, _, vt, wt in x['subs'] if wt != 0.0)
        key = (x['profile'], x['phase'], x['director'], w)
        if key != prev:
            out.append([x, w, x['frame']])
            prev = key
        out[-1][2] = x['frame']
    gaps = sorted({b['frame'] - a['frame'] for a, b in zip(frames, frames[1:])} - {1})
    torn = sum(1 for x in frames if x.get('frame2', x['frame']) != x['frame'])
    return out, gaps, torn


def summary(frames):
    lines = ['%d frames %d .. %d' % (len(frames), frames[0]['frame'], frames[-1]['frame'])] if frames else ['no frames']
    rs, gaps, torn = runs(frames)
    for x, w, last in rs:
        lines.append('profile %d phase %d t %d mode %d weights %s' % (x['profile'], x['phase'], x['time'], x['director'], list(w)))
        lines.append('  frames %d .. %d (%d)' % (x['frame'], last, last - x['frame'] + 1))
    lines.append('gaps %s, torn %d' % (gaps[:10], torn))
    return '\n'.join(lines)


class Driver:
    """The pads and free play of a Standard run's start."""

    def __init__(self, pine):
        self.pine = pine

    def pad(self, bits):
        self.pine.call(b''.join(bytes([WRITE32]) + struct.pack('<II', PAD1 + o, bits) for o in PAD_WORDS))

    def free(self):
        self.pine.call(bytes([WRITE32]) + struct.pack('<II', FREE_PLAY, 1))

    def hold(self, bits, seconds):
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.pad(bits)
            self.free()

    def wait(self, seconds):
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.free()
            time.sleep(0.05)

    def standard(self, boot):
        """Free play, Start, STANDARD, then the select's cell and its variant with A."""
        if boot > 0:
            self.wait(boot)
        self.hold(PAD_START, 0.3)
        self.wait(5.0)
        self.hold(PAD_START, 0.12)
        self.wait(4.0)
        self.hold(PAD_A, 0.12)
        self.wait(2.0)
        self.hold(PAD_A, 0.12)


def connect(tries=120):
    """A PINE connection once the emulator answers (its reads fail while the VM boots)."""
    for _ in range(tries):
        try:
            p = Pine(None)
            read(p, G, 4)
            return p
        except Exception:  # noqa: BLE001 - PINE raises several errors while the emulator starts
            time.sleep(1.0)
    return None


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--out', required=True)
    c.add_argument('--boot', type=float, default=30.0, help='seconds to wait for the boot (0: already at the title)')
    c.add_argument('--fight', type=int, default=90, help='fight-phase frames to keep')
    c.add_argument('--timeout', type=float, default=240.0)
    c.add_argument('--attract', action='store_true', help='the next attract bout, no pad')
    m = sub.add_parser('summary')
    m.add_argument('file')
    a = ap.parse_args(argv[1:])
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.file) as f:
            print(summary(json.load(f)))
        return 0
    p = connect()
    if p is None:
        log.error('no PINE')
        return 1
    if not a.attract:
        Driver(p).standard(a.boot)
    out = record(p, a.fight, a.timeout)
    p.close()
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'w') as f:
        json.dump(out, f, indent=0)
    log.info('%d frames -> %s', len(out), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
