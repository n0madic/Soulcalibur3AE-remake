#!/usr/bin/env python3
"""Ground-truth capture of the stage node streams (stage-geometry.md 3.2) from a running PCSX2x6 via PINE (tools/pine_dump.py).

The render context `*ctx_ptr + 0xd90` (FUN_0012af90 -> FUN_00103cd8) lists the models drawn this frame; its type-0 entry whose
blob carries the footer (stamp + tag) of an a4 stage container is the stage (the vertex packets and the texture pack are moved
out of the blob at load: header word 9 reads 0, word 10 points elsewhere).  Pointers in the blob are relocated to
`base + file offset` (checked on the transform-stream pointer), so every address of `a4_parse.stage_anim` is at `base + offset`.

Per sample: the P1 frame counter (before and after), the context head (+0x00..+0x7f: entry list, camera pointer, dt +0x2c,
camera position +0x30 / view direction +0x40, target pointers +0x50.., their count +0x60, occluder table +0x64), the entry
list, the camera matrix, the screen-test clip rows (vf21..vf24 of FUN_001086c8), the target points, the animation records (their state lives in place), the world matrix and weight
word of every draw node, the matrix arrays of (0xc) / (0x11) (current-element pointer and elements), the occluder values and the instance motion (its records
and matrix pair, `a4_parse.instance_motions`) and the live value of every matrix / constant the node streams read from the
file (`ext_*`: other engine systems rewrite some of them, e.g. the stage's swing joints), and the kind-3 movers (stage-geometry.md 3.1:
the registry entries {record, path, previous path, u16 segment, u16 loops, f32 t, ?, f32 step, ?, previous position} and the
target matrices with the position after them, `a4_parse.movers`) with the frame step DAT_00399570 they ran with.  PINE reads while the EE runs,
so the node-stream state and outputs are read twice (`_2` copies at the end of the batch) and a sample is kept only if both
copies and the counter agree (no node-stream update in between); the inputs other systems write are read once.  The stage is checked every sample (footer + transform-stream pointer at
`base`) and searched again when a bout reloads it elsewhere; frames carry their `base`.  Blocks are stored raw (base64).

    python3 -I tools/stage_capture.py capture <a4dir> --frames 600 --out work/captures/stage.json [--build B03]
    python3 -I tools/stage_capture.py capture <a4dir> --slot 400 --slot 0 --timeout 3600 --out 'work/captures/stage_{slot:04d}.json'
        (waits for the given stages, e.g. in the attract rotation, and writes one capture per stage)
    python3 -I tools/stage_capture.py capture <a4dir> --force 1 --slot 14 --out 'work/captures/stage_{slot:04d}.json'
        (--savestate N saves an emulator state the moment a wanted stage is captured; --force STAGE [--layout N]: when the attract cycle leaves its intro scene (stage id 50, slot 0778) for a bout, the
        stage id _DAT_00419c8c, the layout _DAT_00419c90 and their key _DAT_00419c88 are overwritten before the stage loads, so
        the bout runs on that layout of the stage; --force 1 --layout 1 --slot 21 for 0021)
    python3 -I tools/stage_capture.py summary work/captures/stage.json

The attract bouts do not draw their stage from the random table of FUN_0026b040 (filling it changed nothing in 12 minutes: the
first bout after boot is stage 2, then 25 alternates with others); the a4 slot is `STAGE_BASE[id] + 7 x layout`
(remake/engine/start.gd).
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
import a4_parse as A  # noqa: E402
from chunks import split  # noqa: E402
from pine_dump import Pine  # noqa: E402
from swing_capture import Batch, F_COUNTER, read  # noqa: E402

# A10 addresses from the Ghidra project; B03 = data - 0x600 (FUN_0012af90, FUN_00162420 / 00162ae0 of both builds)
BUILDS = {
    'A10': dict(ctx_ptr=0x398a08, p1=0x3dd980, clip=0x55b960, clip_c=0x55ba20, movers=0x55bad0, movers_n=0x3dcfa8, frame_dt=0x399570,
                stage_var=0x419c8c, layout_var=0x419c90, stage_key=0x419c88),
    'B03': dict(ctx_ptr=0x398408, p1=0x3dd380, clip=0x55b360, clip_c=0x55b420, movers=0x55b4d0, movers_n=0x3dc9a8, frame_dt=0x398f70,
                stage_var=0x41968c, layout_var=0x419690, stage_key=0x419688),
}
STAGE_KEY_SHIFT = 8                     # _DAT_00419c88 = stage id | layout << 8
ATTRACT_INTRO = 50                      # stage id of the attract intro scene (slot 0778) before every attract bout
MOVER_ENTRY, MOVER_TARGET = 0x30, 0x50  # registry entry; target matrix + the spline position
CTX_OFF, CTX_HEAD = 0xd90, 0x80
C_ENTRIES, C_COUNT, C_CAMERA, C_TARGETS, C_NTARGETS, C_OCC = 0x00, 0x04, 0x08, 0x50, 0x60, 0x64
ENTRY, MODEL_ENTRY, MAX_ENTRIES, MAX_TARGETS = 8, 0, 64, 4
MATCH = 32                              # bytes of the footer compared to find the stage file
TWICE = '_2'                            # key suffix of the second read of a stage block
RELOAD_WAIT = 30.0                      # s to wait for the stage at a new address before the capture ends
MIN_FRAMES = 60                         # a shorter capture of a wanted stage (a preview, a reload) does not count


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def stage_files(a4dir):
    """{slot: (model blob, header)} of the 65 stage containers."""
    out = {}
    for name in sorted(os.listdir(a4dir)):
        if not name.endswith('.bin'):
            continue
        with open(os.path.join(a4dir, name), 'rb') as f:
            b = f.read()
        r = A.parse_container(b)
        if r and r[0] == 11:
            m = split(b)[A.CHUNK_MODEL]
            out[int(name[:4])] = (m, A.parse_header(m))
    return out


def layout(m, h) -> dict[str, Any]:
    """File offsets the capture reads: animation, draw nodes (world, weight), (0x11) stores, occluder table."""
    an = A.stage_anim(m, h)
    anim = occ = None
    for _, t, v in A._xf_tuples(m, h):
        if t == 0x12:
            anim = v
        elif t == 2:
            occ = v
    _, _, nodes = A.node_streams(m, h)
    drawn = [i for i, n in enumerate(nodes) if n['blocks'] and n['world'] is not None and n['weight'] is not None]
    motions = [dict(records=mo_rec, size=len(mo['records']), pair=mo['pair'])
               for mo, mo_rec in ((mo, struct.unpack_from('<I', m, o + 8)[0]) for mo, o in zip(
                   A.instance_motions(m, h), [o for o in struct.unpack_from('<%dI' % h.get('node_count', 0), m, A.NODE_TABLE)
                                             if o + 0x14 <= len(m) and m[o] == A.NODE_MOTION]))]
    arrays = {}
    for pp in an['arrays']:
        first, base, end = struct.unpack_from('<3I', m, pp)
        arrays[pp] = (min(first, base) - 0x40, end + (end - base))     # double-buffered: `current` alternates base / end
    in_arrays = {a for lo, hi in arrays.values() for a in range(lo, hi, 0x40)}
    movers = layout_movers(m, h, struct.unpack_from('<%dI' % h.get('node_count', 0), m, A.NODE_TABLE))
    return dict(movers=movers, arrays={str(pp): r for pp, r in arrays.items()},footer=h.get('footer'), xf=h['words'][A.XF_STREAM], motions=motions,
                ext_mats=sorted(a for a in an['mats'] if a not in in_arrays), ext_consts={a: len(v) for a, v in an['consts'].items()},
                anim=anim, records=len(an['anims'][0]['records']) if an['anims'] else 0,
                nodes=[dict(index=i, name='node_%04d' % i, world=nodes[i]['world'], weight=nodes[i]['weight']) for i in drawn],
                occ=occ, n_occ=an['occluders'][0]['n'] if an['occluders'] else 0)


def layout_movers(m, h, offs):
    """The kind-3 movers of a stage: record, target and path offsets (the registry holds path pointers, `base + offset`)."""
    return [dict(index=mv['index'], record=offs[mv['index']], target=mv['target'],
                 paths=list(struct.unpack_from('<%dI' % len(mv['paths']), m, struct.unpack_from('<I', m, offs[mv['index']] + 8)[0] + 4)))
            for mv in A.movers(m, h)]


def discover(pine, B, files, timeout, poll=0.5, slots=None):
    """Wait for a stage model in the render context (one of `slots` when given): -> (ctx, base, slot)."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        ctx = u32(read(pine, B['ctx_ptr'], 4), 0) + CTX_OFF
        head = read(pine, ctx, CTX_HEAD)
        n = u32(head, C_COUNT)
        if 0 < n <= MAX_ENTRIES:
            ents = read(pine, u32(head, C_ENTRIES), ENTRY * n)
            for i in range(n):
                ptr, typ = u32(ents, ENTRY * i), ents[ENTRY * i + 4]
                if typ != MODEL_ENTRY or not 0 < ptr < 0x2000000:
                    continue
                hdr = read(pine, ptr, 0x50)
                if hdr[0] != 9 or hdr[2:4] != b'\x1c\x0b':
                    continue
                xf = u32(hdr, 4 * A.XF_STREAM) - ptr
                for slot, (m, h) in files.items():
                    if slots and slot not in slots:
                        continue
                    if xf == h['words'][A.XF_STREAM] and read(pine, ptr + h['footer'], MATCH) == m[h['footer']:h['footer'] + MATCH]:
                        return ctx, ptr, slot
        time.sleep(poll)
    raise TimeoutError('no stage model in the render context')


def sample_batch(B, ctx, head, base, lay):
    b = Batch()
    b.add('counter0', B['p1'] + F_COUNTER, 4)
    b.add('ctx', ctx, CTX_HEAD)
    b.add('entries', u32(head, C_ENTRIES), ENTRY * min(MAX_ENTRIES, u32(head, C_COUNT)))
    b.add('camera', u32(head, C_CAMERA), 0x40)
    b.add('clip', B['clip'], 0x30)          # VU0 vf22..vf24 of the screen test (FUN_001086c8 / FUN_00108628)
    b.add('clip_c', B['clip_c'], 0x10)      # vf21
    for i in range(min(MAX_TARGETS, u32(head, C_NTARGETS))):
        b.add('target%d' % i, u32(head, C_TARGETS + 4 * i), 0x10)
    for a in lay.get('ext_mats', []):          # inputs other systems write: read once, not checked for stability
        b.add('xm%d' % a, base + a, 0x40)
    for a, n in lay.get('ext_consts', {}).items():
        b.add('xc%s' % a, base + int(a), 4 * n)
    for pp, (lo, hi) in lay.get('arrays', {}).items():
        b.add('ap%s' % pp, base + int(pp), 4)
        b.add('ar%s' % pp, base + lo, hi - lo)
    for copy in ('', TWICE):                     # the node-stream state and outputs, read twice
        if lay['anim'] is not None:
            b.add('records' + copy, base + lay['anim'] + A.ANIM_HEADER, lay['records'])
        for n in lay['nodes']:
            b.add('w%d%s' % (n['index'], copy), base + n['world'], 0x40)
            b.add('k%d%s' % (n['index'], copy), base + n['weight'], 4)
        if lay['occ'] is not None and lay['n_occ']:
            b.add('occ' + copy, base + lay['occ'] + 8, 4 * lay['n_occ'])
        for i, mo in enumerate(lay.get('motions', [])):
            b.add('mrec%d%s' % (i, copy), base + mo['records'], mo['size'])
            b.add('pair%d%s' % (i, copy), base + mo['pair'], 0x80)
        if lay.get('movers'):
            b.add('movers' + copy, B['movers'], MOVER_ENTRY * len(lay['movers']))
            for i, mv in enumerate(lay['movers']):
                b.add('mt%d%s' % (i, copy), base + mv['target'], MOVER_TARGET)
    if lay.get('movers'):
        b.add('movers_n', B['movers_n'], 4)
        b.add('frame_dt', B['frame_dt'], 4)
    b.add('stamp', base + lay['footer'], MATCH)
    b.add('xf', base + 4 * A.XF_STREAM, 4)
    b.add('counter1', B['p1'] + F_COUNTER, 4)
    return b


def stable(blocks):
    """The stage blocks read at the start and the end of the batch agree: no node-stream update in between."""
    return all(blocks[k] == blocks[k + TWICE] for k in blocks if k + TWICE in blocks)


def capture(pine, build, a4dir, frames, timeout, slots=None) -> dict[str, Any]:
    B = BUILDS[build]
    files = stage_files(a4dir)
    ctx, base, slot = discover(pine, B, files, timeout, slots=slots)
    lay = layout(*files[slot])
    m = files[slot][0]
    seen, out, t0, torn, moved = set(), [], time.time(), 0, 0
    while len(out) < frames and time.time() - t0 < timeout:
        head = read(pine, ctx, CTX_HEAD)
        blocks = sample_batch(B, ctx, head, base, lay).run(pine)
        if blocks['stamp'] != m[lay['footer']:lay['footer'] + MATCH] or u32(blocks['xf'], 0) != base + lay['xf']:
            try:
                ctx, new_base, new_slot = discover(pine, B, files, min(RELOAD_WAIT, timeout - (time.time() - t0)))
            except TimeoutError:
                break                   # the bout ended: another stage or none
            if new_slot != slot:
                break
            base = new_base
            moved += 1
            continue
        n = u32(blocks['counter0'], 0)
        if n != u32(blocks['counter1'], 0) or blocks['ctx'][:C_CAMERA + 4] != head[:C_CAMERA + 4] or not stable(blocks):
            torn += 1
            continue
        if n in seen:
            continue
        seen.add(n)
        keep = {k: base64.b64encode(v).decode() for k, v in blocks.items() if not k.endswith(TWICE)}
        out.append(dict(counter=n, base=base, blocks=keep))
    return dict(build=build, slot=slot, ctx=ctx, layout=lay, torn=torn, moved=moved, frames=out)


def force_stage(pine, build, stage, timeout, layout=0, poll=0.02):
    """Wait for the attract cycle to pick the stage of its next bout (the stage id leaves ATTRACT_INTRO) and overwrite the pick
    with `stage` / `layout` before the bout loads it (EE RAM only; the loader takes the slot from sc3_stage_slot(stage id, layout),
    FUN_001e9738 keeps the key stage | layout << 8 beside them).  -> the id the game had picked."""
    b = BUILDS[build]
    addr, t0, last = b['stage_var'], time.time(), None
    while time.time() - t0 < timeout:
        var = struct.unpack('<i', read(pine, addr, 4))[0]
        if last == ATTRACT_INTRO and var != ATTRACT_INTRO:
            pine.write32(b['layout_var'], layout)
            pine.write32(b['stage_key'], stage | layout << STAGE_KEY_SHIFT)
            pine.write32(addr, stage)
            return var
        last = var
        time.sleep(poll)
    raise TimeoutError('no attract bout started')


def load(path):
    with open(path) as f:
        cap = json.load(f)
    for fr in cap['frames']:
        fr['blocks'] = {k: base64.b64decode(v) for k, v in fr['blocks'].items()}
    return cap


def decode(cap, fr) -> dict[str, Any]:
    """Frame -> dict(counter, dt, cam_pos, cam_dir, flags of the stage entry, targets, weights {node index: w})."""
    b = fr['blocks']
    c = b['ctx']
    ents = b['entries']
    flags = None
    for i in range(len(ents) // ENTRY):
        if u32(ents, ENTRY * i) == fr['base']:
            flags = ents[ENTRY * i + 7]
    return dict(counter=fr['counter'], dt=struct.unpack_from('<f', c, 0x2c)[0], cam_pos=struct.unpack_from('<3f', c, 0x30),
                cam_dir=struct.unpack_from('<3f', c, 0x40), flags=flags,
                targets=[struct.unpack_from('<3f', b[k]) for k in sorted(b) if k.startswith('target')],
                weights={n['index']: struct.unpack('<f', b['k%d' % n['index']])[0] for n in cap['layout']['nodes']})


def summary(cap):
    frames = [decode(cap, fr) for fr in cap['frames']]
    print('%d frames (%d torn, %d reloads), stage slot %04d, %d nodes, counters %s..%s' % (
        len(frames), cap.get('torn', 0), cap.get('moved', 0), cap['slot'], len(cap['layout']['nodes']),
        frames[0]['counter'] if frames else '-', frames[-1]['counter'] if frames else '-'))
    if frames:
        f0 = frames[0]
        hidden = sum(1 for w in f0['weights'].values() if w == 0.0)
        print('dt %.6f, flags %s, %d targets, camera %s, %d of %d nodes hidden in the first frame' % (
            f0['dt'], f0['flags'], len(f0['targets']), tuple(round(x, 2) for x in f0['cam_pos']), hidden, len(f0['weights'])))
        flags = collections.Counter(f['flags'] for f in frames)
        print('stage entry flags (byte 7) over the frames: %s' % dict(sorted(flags.items(), key=lambda x: (x[0] is None, x[0]))))


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('a4dir')
    c.add_argument('--frames', type=int, default=600)
    c.add_argument('--timeout', type=float, default=300.0)
    c.add_argument('--build', default='B03', choices=sorted(BUILDS))
    c.add_argument('--slot', type=int, action='append', help='capture only these stages (repeatable); --out may hold {slot}')
    c.add_argument('--out', required=True)
    c.add_argument('--force', type=int, help='STAGE: make the next attract bout load this stage id')
    c.add_argument('--layout', type=int, default=0, help='the layout of the --force stage (0021 = stage 1 layout 1)')
    c.add_argument('--savestate', type=int, help='SLOT: save an emulator state right after the first capture of a wanted stage')
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    if a.cmd == 'capture':
        todo, t0 = set(a.slot or []), time.time()
        if a.force is not None:
            picked = force_stage(Pine(), a.build, a.force, a.timeout, a.layout)
            print('attract bout: stage %d -> %d layout %d' % (picked, a.force, a.layout), file=sys.stderr)
        while True:
            try:
                cap = capture(Pine(), a.build, a.a4dir, a.frames, a.timeout - (time.time() - t0), todo)
            except TimeoutError:
                print('timed out waiting for stages %s' % sorted(todo), file=sys.stderr)
                return 1
            if a.savestate is not None:
                Pine().save_state(a.savestate)       # the stage is still loaded: its whole EE / VU / GS state for later study
                print('state saved in slot %d' % a.savestate, file=sys.stderr)
                todo.discard(cap['slot'])
            out = a.out.format(slot=cap['slot'])
            os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
            with open(out, 'w') as f:
                json.dump(cap, f)
            print('%d frames, %d torn, stage %04d -> %s' % (len(cap['frames']), cap['torn'], cap['slot'], out), file=sys.stderr)
            if len(cap['frames']) >= MIN_FRAMES:
                todo.discard(cap['slot'])
            if not todo:
                break
    else:
        summary(load(a.path))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
