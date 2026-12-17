#!/usr/bin/env python3
"""Ground-truth capture of the stage wind (model.md 5.6) from a running PCSX2x6 via PINE (tools/pine_dump.py).

Per sample: the frame counter of P1 (before and after), the game mode, stage, wind switch, EnbuWind fighter, the per-side
ring-edge levels (block `music`: DAT_00425d98[2], set from the collision polygon under each fighter), the collision table's loaded
flags (`music_on`: DAT_00425559, which FUN_001bca48 returns, the levels' gate; `floor_on`: DAT_0042555a, the floor query's gate),
both fighters' wind (context + 0x80), position (+0x4450), root position (+0x4420), facing (+0x43d4) and side, the battle
phase and round number (the start placements, 06-combat-logic.md 2.3), the wind root (`WindRoot`, 0x130 bytes) and every emitter
of its list (+0x50, walked per sample, 0x190 bytes each).  A sample is kept only if the counter did not change during the
reads.  Blocks are stored raw (base64).

    python3 -I tools/wind_capture.py capture --frames 600 --out work/captures/wind.json [--build B03]
    python3 -I tools/wind_capture.py capture --select training --stage-select --frames 900 --out work/captures/wind_select3.json

`--select legend|standard|training` first drives free play into that mode's character select (`legend_capture.py`'s driver:
Start, the mode select's entry, A until scene 0xb) and waits for its set-up; `--stage-select` (training, whose select always
ends in the stage select, docs/04 2.2.2) then presses A, a press every PICK_GAP seconds, until the stage word changes: the
player's fighter, the computer's, and 121 frames later the stage select previews the RANDOM cell's stage.
    python3 -I tools/wind_capture.py summary work/captures/wind.json
"""
import argparse
import base64
import collections
import json
import os
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import Pine  # noqa: E402
from swing_capture import Batch, F_COUNTER, F_CTX, CTX_WIND, read  # noqa: E402

# A10 addresses from the Ghidra project; B03 = data - 0x600 (checked against the B03 decompilation of the same functions)
BUILDS = {
    'A10': dict(fighters=(0x3dd980, 0x3fbb00), root=0x42a7f0, mode=0x419d1e, stage=0x419c8c, switch=0x419e10, enbu=0x41a638,
                music=0x425d98, music_on=0x425b59, floor_on=0x425b5a, phase=0x419d28, round=0x41a6c8,
                vtables={0x4b3128: 'Para', 0x4b30b8: 'Spot', 0x4b3080: 'Shok', 0x4b30f0: 'Ring', 0x4b3048: 'LBom'}),
    'B03': dict(fighters=(0x3dd380, 0x3fb500), root=0x42a1f0, mode=0x41971e, stage=0x41968c, switch=0x419810, enbu=0x41a038,
                music=0x425798, music_on=0x425559, floor_on=0x42555a, phase=0x419728, round=0x41a0c8,
                vtables={0x4b2b28: 'Para', 0x4b2ab8: 'Spot', 0x4b2a80: 'Shok', 0x4b2af0: 'Ring', 0x4b2a48: 'LBom'}),
}
F_POS, F_SIDE, F_ID, F_ROOT, F_FACING = 0x4450, 0x22c0, 0x2320, 0x4420, 0x43d4
ROOT_SIZE, EMITTER_SIZE, MAX_EMITTERS = 0x130, 0x190, 64   # root: list +0x50 .. per-target wind +0x100..+0x12f
R_LIST, R_SCALE, E_NEXT, E_VTABLE, E_KIND = 0x50, 0x54, 0x50, 0x4c, 0x58


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def f32(b, o, n=1):
    v = struct.unpack_from('<%df' % n, b, o)
    return v if n > 1 else v[0]


def globals_batch(B):
    b = Batch()
    b.add('counter0', B['fighters'][0] + F_COUNTER, 4)
    for k in ('root', 'switch', 'enbu'):
        b.add(k, B[k], 4)
    b.add('mode', B['mode'], 2)
    b.add('stage', B['stage'], 4)
    b.add('music', B['music'], 8)
    b.add('music_on', B['music_on'], 1)
    b.add('floor_on', B['floor_on'], 1)
    b.add('phase', B['phase'], 4)
    b.add('round', B['round'], 4)
    for p, f in enumerate(B['fighters']):
        b.add('wind%d' % p, f + F_CTX + CTX_WIND, 16)
        b.add('pos%d' % p, f + F_POS, 16)
        b.add('side%d' % p, f + F_SIDE, 1)
        b.add('id%d' % p, f + F_ID, 4)
        b.add('root%d' % p, f + F_ROOT, 12)
        b.add('facing%d' % p, f + F_FACING, 4)
    return b


def sample(pine, B):
    """One sample: globals, root and the emitter list, then the counter again; None if the frame changed meanwhile."""
    g = globals_batch(B).run(pine)
    root = u32(g['root'], 0)
    blocks = dict(g)
    emitters = []
    if root:
        blocks['root_obj'] = read(pine, root, ROOT_SIZE)
        e, seen = u32(blocks['root_obj'], R_LIST), set()
        while e and e not in seen and len(emitters) < MAX_EMITTERS:
            seen.add(e)
            raw = read(pine, e, EMITTER_SIZE)
            emitters.append((e, raw))
            e = u32(raw, E_NEXT)
    after = read(pine, B['fighters'][0] + F_COUNTER, 4)
    if after != g['counter0']:
        return None
    blocks['emitters'] = b''.join(struct.pack('<I', a) + raw for a, raw in emitters)
    return blocks


def split_emitters(raw):
    """[(address, bytes)] from the packed `emitters` block."""
    out, step = [], 4 + EMITTER_SIZE
    for o in range(0, len(raw), step):
        out.append((u32(raw, o), raw[o + 4:o + step]))
    return out


def decode_emitter(raw, vtables) -> dict[str, Any]:
    """Fields of model.md 5.6: output +0x70; Para/Ring angles +0x130..; Shok position +0x110, life +0x84 / +0x100, reach +0xf8;
    LBom centre +0x90, radius +0x144, amplitude +0x154."""
    kind = vtables.get(u32(raw, E_VTABLE), 'vt_%x' % u32(raw, E_VTABLE))
    d = dict(kind=kind, out=f32(raw, 0x70, 3), next=u32(raw, E_NEXT))
    if kind in ('Para', 'Ring'):
        d.update(el=f32(raw, 0x130), az=f32(raw, 0x134), mag=f32(raw, 0x138), base=f32(raw, 0xf0, 4))
    elif kind == 'Shok':
        d.update(pos=f32(raw, 0x110, 3), left=f32(raw, 0x84), life=f32(raw, 0x100), reach=f32(raw, 0xf8),
                 strength=f32(raw, 0xe8), base=(f32(raw, 0xe0), f32(raw, 0xe4)), f0=f32(raw, 0xf0), f4=f32(raw, 0xf4),
                 fc=f32(raw, 0xfc), count=u32(raw, 0x28))
    elif kind == 'LBom':
        d.update(pos=f32(raw, 0x90, 3), radius=f32(raw, 0x144), amp=f32(raw, 0x154), left=f32(raw, 0x140))
    return d


def decode(cap, fr) -> dict[str, Any]:
    B = BUILDS[cap['build']]
    b = fr['blocks']
    out: dict[str, Any] = dict(counter=fr['counter'], mode=struct.unpack('<h', b['mode'])[0], stage=u32(b['stage'], 0),
                               switch=u32(b['switch'], 0), enbu=u32(b['enbu'], 0), music=struct.unpack('<2i', b['music']),
                               music_on=b['music_on'][0], floor_on=b['floor_on'][0] if 'floor_on' in b else None, phase=u32(b['phase'], 0) if 'phase' in b else None,
                               round=u32(b['round'], 0) if 'round' in b else None, fighters=[], emitters=[])
    for p, f in enumerate(B['fighters']):
        out['fighters'].append(dict(addr=f, wind=f32(b['wind%d' % p], 0, 3), pos=f32(b['pos%d' % p], 0, 3), side=b['side%d' % p][0],
                                    id=struct.unpack('<hh', b['id%d' % p]),
                                    root=f32(b['root%d' % p], 0, 3) if 'root%d' % p in b else None,
                                    facing=f32(b['facing%d' % p], 0) if 'facing%d' % p in b else None))
    if 'root_obj' in b:
        r = b['root_obj']
        out['scale'] = f32(r, R_SCALE)
        out['targets'] = [f32(r, 0x100 + 0x10 * k, 3) for k in range(3)]
        out['emitters'] = [dict(addr=a, **decode_emitter(raw, B['vtables'])) for a, raw in split_emitters(b['emitters'])]
    return out


def capture(pine, build, frames, timeout):
    B = BUILDS[build]
    seen, out, t0, torn = set(), [], time.time(), 0
    while len(out) < frames and time.time() - t0 < timeout:
        blocks = sample(pine, B)
        if blocks is None:
            torn += 1
            continue
        n = u32(blocks['counter0'], 0)
        if n in seen:
            continue
        seen.add(n)
        out.append(dict(counter=n, blocks={k: base64.b64encode(v).decode() for k, v in blocks.items()}))
    return out, torn


SELECT_ENTRIES = ('legend', 'standard', 'training')   # the mode select's entries in cursor order (legend_capture.MENU_*)
SELECT_SETTLE = 3.0                  # seconds for the select's set-up: previews and background
PICK_GAP = 2.5                       # seconds after each press: past state 4's 121 frames, inside the stage select's 30 deaf ones
MAX_PICKS = 8


def to_select(pine, B, mode: str, stage_select: bool) -> None:
    """Free play into `mode`'s character select; with `stage_select` on to the stage select."""
    import legend_capture as L

    class Nav(L.Driver):
        def sample(self, part, with_run=False):              # noqa: ARG002 (nothing of the menus is kept)
            return None

    d = Nav(pine)
    if not d.until_scene(L.SCENE_MODES, L.PAD_START, 300, 'join'):
        raise SystemExit('no mode select')
    d.hold(0, 1.0, 'mode')
    if not d.to_entry(SELECT_ENTRIES.index(mode)):
        raise SystemExit('the mode select\'s cursor did not reach %s' % mode)
    d.hold(0, 0.6, 'mode')
    if not d.until_scene(L.SCENE_SELECT, L.PAD_A, 30, 'mode'):
        raise SystemExit('no character select')
    d.hold(0, SELECT_SETTLE, 'select')
    if not stage_select:
        return
    stage = read(pine, B['stage'], 4)
    for _ in range(MAX_PICKS):
        d.hold(L.PAD_A, 0.12, 'select')
        d.hold(0, PICK_GAP, 'select')
        if read(pine, B['stage'], 4) != stage:
            return
    raise SystemExit('no stage select after %d presses' % MAX_PICKS)


def load(path):
    with open(path) as f:
        cap = json.load(f)
    for fr in cap['frames']:
        fr['blocks'] = {k: base64.b64decode(v) for k, v in fr['blocks'].items()}
    return cap


def summary(cap):
    frames = [decode(cap, fr) for fr in cap['frames']]
    kinds = collections.Counter()
    per = collections.Counter()
    for d in frames:
        c = collections.Counter(e['kind'] for e in d['emitters'])
        kinds.update(c)
        per[tuple(sorted(c.items()))] += 1
    f0 = frames[0] if frames else {}
    print('%d frames (%d torn); mode %s, stage %s, wind switch %s, EnbuWind fighter %#x, scale %s' % (
        len(frames), cap.get('torn', 0), f0.get('mode'), f0.get('stage'), f0.get('switch'), f0.get('enbu', 0), f0.get('scale')))
    print('emitter sets (frames):', ', '.join('%s x %d' % (dict(k), v) for k, v in per.most_common(8)))
    print('ring-edge levels:', collections.Counter(d['music'] for d in frames).most_common(4), 'table / floor loaded:',
          collections.Counter((d['music_on'], d['floor_on']) for d in frames).most_common(4))
    print('stages:', ', '.join('%d x %d' % kv for kv in sorted(collections.Counter(d['stage'] for d in frames).items())),
          '| P1 root y:', sorted({round(d['fighters'][0]['root'][1], 4) for d in frames if d['fighters'][0]['root']})[:6])


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--frames', type=int, default=600)
    c.add_argument('--timeout', type=float, default=120.0)
    c.add_argument('--build', default='B03', choices=sorted(BUILDS))
    c.add_argument('--out', required=True)
    c.add_argument('--select', choices=SELECT_ENTRIES, help='drive free play into this mode\'s character select first')
    c.add_argument('--stage-select', action='store_true', help='press A until the stage select previews a stage')
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    if a.cmd == 'capture':
        pine = Pine()
        if a.select:
            to_select(pine, BUILDS[a.build], a.select, a.stage_select)
        frames, torn = capture(pine, a.build, a.frames, a.timeout)
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        with open(a.out, 'w') as f:
            json.dump(dict(build=a.build, torn=torn, frames=frames), f)
        print('%d frames, %d torn -> %s' % (len(frames), torn, a.out), file=sys.stderr)
    else:
        summary(load(a.path))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
