#!/usr/bin/env python3
"""Ground-truth capture of the eyes' look and the face pose (model.md 5.7) from a running PCSX2x6 via PINE (tools/pine_dump.py).

Per frame and fighter: the current matrix array's slots 0 .. 88 (fighter +0xb90 picks one of the three arrays at +0x54d0 +
0x4000 i; the eyes are slots 64 / 72 under the head slot 5), the spring / face context +0xc50 .. +0x1180 (the smoothing weights
+0xe58, the eye target +0xee0, the expression layers +0xef0 + 0x80 k), the flags +0x2300 .. +0x23c0 (resource id +0x2322, the
eyes' look flag +0x2388), +0x3d90 .. +0x3dc0 (the mirror word +0x3dbc) and the eased eye target +0x44c0.  A frame is marked
`ok` when both fighters' counters and array indices did not change during the reads.  Blocks are stored as hex.

    python3 -I tools/eye_capture.py capture --frames 900 --out work/captures/eyes_attract1.json [--build B03]

Checked by remake/tests/test_face_pose.gd (SC3_EYES_CAPTURE, SC3_EYES_GLB = the captured costumes' fighter glb files).
"""
import argparse
import json
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import Pine  # noqa: E402
from swing_capture import Batch, F_COUNTER  # noqa: E402

BUILDS = {'A10': (0x3dd980, 0x3fbb00), 'B03': (0x3dd380, 0x3fb500)}
ARRAYS, ARRAY_STRIDE, SLOTS = 0x54d0, 0x4000, 89
BLOCKS = {'ctx': (0xc50, 0x1180), 'fl': (0x2300, 0x23c0), 'mir': (0x3d90, 0x3dc0), 'look': (0x44c0, 0x44d0)}
STEP_DELAY = 0.003                        # s after the counters moved: the tick's tasks have finished (PINE reads race the EE)


def capture(pine, build, frames, timeout):
    fighters = BUILDS[build]
    out, last, t0 = [], None, time.time()
    while len(out) < frames and time.time() - t0 < timeout:
        b = Batch()
        for k, f in enumerate(fighters):
            b.add(k, f + F_COUNTER, 4)
            b.add((k, 'b90'), f + 0xb90, 4)
        r = b.run(pine)
        c = tuple(struct.unpack('<I', r[k])[0] for k in range(2))
        if c == last or c[0] != c[1]:
            continue
        last = c
        time.sleep(STEP_DELAY)
        b = Batch()
        for k, f in enumerate(fighters):
            idx = struct.unpack('<i', r[(k, 'b90')])[0]
            b.add((k, 'arr'), f + ARRAYS + ARRAY_STRIDE * idx, 0x40 * SLOTS)
            for key, (lo, hi) in BLOCKS.items():
                b.add((k, key), f + lo, hi - lo)
            b.add((k, 'c2'), f + F_COUNTER, 4)
            b.add((k, 'b90'), f + 0xb90, 4)
        r2 = b.run(pine)
        ok = all(r2[(k, 'c2')] == r[k] and r2[(k, 'b90')] == r[(k, 'b90')] for k in range(2))
        out.append({'c': c[0], 'ok': ok, 'f': [{key: r2[(k, key)].hex() for key in ('arr', *BLOCKS)} for k in range(2)]})
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--frames', type=int, default=900)
    c.add_argument('--timeout', type=float, default=600.0)
    c.add_argument('--build', default='B03', choices=sorted(BUILDS))
    c.add_argument('--out', required=True)
    a = ap.parse_args(argv[1:])
    frames = capture(Pine(), a.build, a.frames, a.timeout)
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'w') as f:
        json.dump(frames, f)
    print('%d frames, %d ok -> %s' % (len(frames), sum(o['ok'] for o in frames), a.out), file=sys.stderr)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
