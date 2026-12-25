#!/usr/bin/env python3
"""Ground-truth capture of the spring physics (model.md 5.6) from a running PCSX2 via PINE (tools/pine_dump.py).

Per sample one batched PINE request reads, for one fighter: the frame counter (before and after), the floor height, the pause
flag, the wind vector, the bone matrices and every spring chain / spring / collider object.  A sample is kept only if the
counter did not change during the read, every spring is committed (P == N, i.e. not read in the middle of the physics
pass) and the current matrix array is the one that pass committed (in_sync); else the counter is read again (`reject`: the
reasons, counted in the capture's `dropped`).  The capture ends early once the layout's objects are gone (LOST_LIMIT).
Blocks are stored raw (base64) so that nothing depends on this script's view of the layout.

The chained weapons' joint springs (Maxi, Ivy, Aurelia, Li Long: FUN_001ca468 case 1 -> FUN_001cfe40, model.md 5.6 "Chained
weapons") are springs of their own class (vtable A10 0x4b2db8 = B03 0x4b27b8, 0x270 bytes: +0x260 / +0x264 point to the spring
context's mode +0x1c and weight +0x24) on the context's weapon chain list; the setup marks them like the weapon springs, so the
list walk meets them among the other springs.  They are read with their extra words, the context's mode and weight with every
sample (`joint_ctl`), and kept out of the "particle = origin + L x X" tests: the root joint keeps its clip matrix while its
particle swings, and the children are blended with the clip.

    python3 -I tools/swing_capture.py capture --player 1 --frames 600 --out work/captures/swing_p1.json [--build B03] [--fighter-struct]
        [--poke 0x257c:2:8]    (written into the fighter object before every read: Ivy's value 4 = 8, joint mode 2)
    python3 -I tools/swing_capture.py replay --player 1 --out work/captures/swing_replay1.json      (right after the emulator)
        the springs under a K.O. replay (battle phase 4) of a Standard bout, by the phase's time: the fighters' own counters stand still
    python3 -I tools/swing_capture.py scene --out work/captures/console_tail_swing1.json
        the springs of the console's a3 scene 0xa0 (stock PCSX2 on the image of `console_capture.py patch --scene 0xa0 --fighters 14,56`)
    python3 -I tools/swing_capture.py summary work/captures/swing_p1.json [--char <a5>/0008.bin]
"""
import argparse
import base64
import json
import os
import struct
import sys
import time
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import Pine, READ64, WRITE8, WRITE16, WRITE32, MAX_REQ, MAX_REPLY  # noqa: E402

# build-specific addresses (A10 from the Ghidra project, B03 via tools/fn_align.py data map; the code is identical, model.md 5.6)
BUILDS = {
    'A10': dict(fighters=(0x3dd980, 0x3fbb00), spring_vt=0x4b2de0, joint_vt=0x4b2db8, collider_vt=0x4b2e08, floor=0x4e50fc,
                pause=0x4e5100, c1=0x399570, ck=0x39957c),
    'B03': dict(fighters=(0x3dd380, 0x3fb500), spring_vt=0x4b27e0, joint_vt=0x4b27b8, collider_vt=0x4b2808, floor=0x4e4afc,
                pause=0x4e4b00, c1=0x398f70, ck=0x398f7c, phase=0x419728),   # the battle phase (docs/09), B03 only
    # the console's executable (tools/console_capture.py): the fighter's fields lie 0x200 lower, a scene's frame is the phase's time
    # (the chained weapons' joint class was not looked up there: `discover` raises on one)
    'SLUS': dict(fighters=(0x4b2740, 0x4cfec0), spring_vt=0x57c470, joint_vt=None, collider_vt=0x57c498, floor=0x5be4fc,
                 pause=0x5be500, c1=0x46e5f0, ck=0x46e5fc, phase=0x4ed6e8, clock=0x4ed6ec, fields=-0x200),
}
SCENE_PHASE, SCENE_SETTLE = 0x16, 2                     # the battle phase of the console's a3 scenes; its first frames build the chains
# fighter fields (identical in the arcade's builds; `fields` moves them)
F_MATRICES, F_CTX, F_COUNTER = 0xb94, 0xbc0, 0x4388
F_RESET, F_PAUSE = 0x22a0, 0x22c4                      # reset request (u32), physics pause of this fighter (u8, = param 3 of the pass)
F_LAYER_ID = 0x2324                                     # the second resource id (FUN_001d5fa8): the joint springs' fighter (s16)
CTX_WIND, CTX_CHAR_CHAINS, CTX_WEAPON_CHAINS = 0x80, 0xc, 0x14
CTX_JOINT_MODE, CTX_JOINT_WEIGHT = 0x1c, 0x24          # the joint springs' mode (u32) and weight (f32), FUN_001e6838
MATRIX_BASE, MATRIX_BONES = 0x80, 256                   # bone i at *(fighter + 0xb94) + 0x80 + 0x40 i
MATRIX_BUFFERS = 3                                      # *(fighter + 0xb94) rotates over 3 arrays, one per frame
SPRING_SIZE, CHAIN_SIZE, COLLIDER_SIZE = 0x260, 0x50, 0xd0
JOINT_SIZE = 0x270                                      # FUN_001cfe40's object: the spring and the two pointers +0x260 / +0x264
JOINT_EPS = 1e-6                                        # FUN_001d01b0: at a weight <= this the joints keep their clip pose
SYNC_TOL = 2e-5                                         # a committed spring vs its matrix, metres (test_swing.gd's SYNC_TOL)
WRITE_OPS = {1: WRITE8, 2: WRITE16, 4: WRITE32}         # --poke's sizes
LOST = ('gone', 'array')                                # reject's reasons that say the layout is no longer the fighter's
REPLAY_PHASE = 4                                        # the battle phase of the K.O. replay
LOST_LIMIT = 300                                        # that many in a row end the capture (the bout is over)


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def parse_chain(b) -> dict[str, Any]:
    return dict(prev=matrix(b, 0), next=u32(b, 0x40), first=u32(b, 0x44), count=b[0x48], collider_base=b[0x49],
                flagged=b[0x4a], reset_flags=b[0x4b])


def parse_spring(b) -> dict[str, Any]:
    """Spring object (FUN_001cf9d0 layout, model.md 5.6); a joint spring's block (JOINT_SIZE) adds its mode / weight pointers."""
    f = lambda o, n=1: struct.unpack_from('<%df' % n, b, o) if n > 1 else struct.unpack_from('<f', b, o)[0]  # noqa: E731
    nl, nc = struct.unpack_from('<hh', b, 0x94)
    return dict(t=f(0, 3), bone=struct.unpack_from('<h', b, 0x10)[0], parent=struct.unpack_from('<h', b, 0x12)[0],
                next=u32(b, 0x14), rest=f(0x20, 4), parent_spring=u32(b, 0x30), k=f(0x34), weight_a=f(0x38),
                mode_a=b[0x3c], mode_b=b[0x3d], flags=b[0x3e], ext_mode=b[0x3f], weight_b=f(0x40), damp=f(0x44),
                radius=f(0x48), wind_weight=f(0x4c), wind=b[0x50], index=b[0x51], state_commit=b[0x52], state_step=b[0x53],
                P=f(0x60, 3), N=f(0x70, 3), V=f(0x80, 3), length=f(0x90),
                links=[(u32(b, 0x98 + 8 * i), f(0x9c + 8 * i)) for i in range(max(0, min(nl, 4)))],
                colliders=[u32(b, 0x110 + 0x60 * i) for i in range(max(0, min(nc, 4)))],
                el_limits=f(0x240, 2), az_limits=f(0x248, 2), vtable=u32(b, 0x250),
                **(dict(mode_ptr=u32(b, 0x260), weight_ptr=u32(b, 0x264)) if len(b) >= JOINT_SIZE else {}))


def parse_collider(b) -> dict[str, Any]:
    return dict(t=struct.unpack_from('<3f', b, 0), bone=struct.unpack_from('<h', b, 0x10)[0],
                parent=struct.unpack_from('<h', b, 0x12)[0], vtable=u32(b, 0x18), world=matrix(b, 0x20), inverse=matrix(b, 0x60),
                rot=struct.unpack_from('<4f', b, 0xa0), shape=struct.unpack_from('<4f', b, 0xb0),
                kind=struct.unpack_from('<h', b, 0xc2)[0], ordinal=u32(b, 0xc4))


def matrix(b, o=0):
    """EE 4x4 (row vectors: rows 0..2 = axes, row 3 = origin) as stored."""
    return np.frombuffer(bytes(b[o:o + 64]), '<f4').reshape(4, 4).astype(float)


class Batch:
    """Collects byte ranges and reads them with as few PINE calls as possible (READ64 per 8 bytes)."""

    def __init__(self):
        self.ranges = []

    def add(self, key, addr, size):
        self.ranges.append((key, addr, size))

    def run(self, pine):
        words = []
        for _, addr, size in self.ranges:
            a0, a1 = addr & ~7, (addr + size + 7) & ~7
            words.extend(range(a0, a1, 8))
        per = min(MAX_REPLY // 8 - 8, MAX_REQ // 5 - 8)
        data = bytearray()
        for i in range(0, len(words), per):
            chunk = words[i:i + per]
            data += pine.call(b''.join(bytes([READ64]) + struct.pack('<I', w) for w in chunk))
        out, pos = {}, 0
        for key, addr, size in self.ranges:
            a0, a1 = addr & ~7, (addr + size + 7) & ~7
            blk = bytes(data[pos:pos + a1 - a0])
            out[key] = blk[addr - a0:addr - a0 + size]
            pos += a1 - a0
        return out


def read(pine, addr, size):
    b = Batch()
    b.add(0, addr, size)
    return b.run(pine)[0]


def fields_of(build, player) -> int:
    """What the F_ offsets of a player's fighter count from."""
    B = BUILDS[build]
    return B['fighters'][player - 1] + B.get('fields', 0)


def discover(pine, build, player, poll=1.0) -> dict[str, Any]:
    """Addresses of the matrices and of every chain / spring / collider object of one fighter; `joints`: the springs of the
    joint class (read JOINT_SIZE bytes); `fighter_id`: the id FUN_001ca468 and FUN_001e6838 give the joint springs and their
    mode by (+0x2324, 4 / 0xb / 0x4b / 0x51 for the chained weapons).  Any other object class raises."""
    B = BUILDS[build]
    fighter = B['fighters'][player - 1]
    at = fields_of(build, player)
    head = read(pine, at + F_MATRICES, 4) + read(pine, at + F_CTX, 0x18)
    mats = u32(head, 0)
    ctx = head[4:]
    chains, springs, joints, colliders = [], [], [], []
    for list_off in (CTX_CHAR_CHAINS, CTX_WEAPON_CHAINS):
        c = u32(ctx, list_off)
        while c and len(chains) < 64:
            ch = parse_chain(read(pine, c, CHAIN_SIZE))
            chains.append(c)
            s = ch['first']
            for _ in range(ch['count']):
                if not s:
                    break
                sp = parse_spring(read(pine, s, SPRING_SIZE))
                if sp['vtable'] == B['joint_vt']:
                    joints.append(s)
                elif sp['vtable'] != B['spring_vt']:
                    raise RuntimeError('object at %#x is not a spring (vtable %#x)' % (s, sp['vtable']))
                springs.append(s)
                colliders.extend(x for x in sp['colliders'] if x and x not in colliders)
                s = sp['next']
            c = ch['next']
    for x in colliders:
        if parse_collider(read(pine, x, COLLIDER_SIZE))['vtable'] != B['collider_vt']:
            raise RuntimeError('object at %#x is not a collider' % x)
    buffers, t0 = {mats}, time.time()                    # the matrix array is triple buffered: collect every target
    while len(buffers) < MATRIX_BUFFERS and time.time() - t0 < poll:
        buffers.add(u32(read(pine, at + F_MATRICES, 4), 0))
    fid = struct.unpack('<h', read(pine, at + F_LAYER_ID, 2))[0]
    return dict(build=build, player=player, fighter=fighter, fighter_id=fid, matrices=mats, matrix_buffers=sorted(buffers),
                ctx=at + F_CTX, chains=chains, springs=springs, joints=joints, colliders=sorted(colliders),
                **({'clock': B['clock']} if 'clock' in B else {}))


def spring_size(layout, a) -> int:
    """The bytes of spring object `a`: a joint spring's are JOINT_SIZE (layouts before the joints had none)."""
    return JOINT_SIZE if a in layout.get('joints', ()) else SPRING_SIZE


FIGHTER_SIZE = 0x1e180                                   # stride P1 -> P2 (docs/07 section 3)


def sample_batch(layout, fighter_struct=False):
    B = BUILDS[layout['build']]
    f = layout['fighter']
    at = fields_of(layout['build'], layout['player'])
    clock = layout.get('clock', at + F_COUNTER)           # the word that names the frame
    b = Batch()
    b.add('counter0', clock, 4)
    if fighter_struct:                                   # whole fighter object (pose, motion state, positions)
        b.add('fighter', f, FIGHTER_SIZE)
    b.add('fstate', at + F_RESET, F_PAUSE + 4 - F_RESET)
    if 'phase' in B:
        b.add('phase', B['phase'], 4)
    b.add('floor', B['floor'], 4)
    b.add('pause', B['pause'], 4)
    b.add('consts', B['c1'], 16)
    b.add('wind', layout['ctx'] + CTX_WIND, 16)
    b.add('matptr', at + F_MATRICES, 4)
    for a in layout['matrix_buffers']:
        b.add('matrices_%x' % a, a + MATRIX_BASE, MATRIX_BONES * 0x40)
    for a in layout['chains']:
        b.add('chain_%x' % a, a, CHAIN_SIZE)
    for a in layout['springs']:
        b.add('spring_%x' % a, a, spring_size(layout, a))
    for a in layout['colliders']:
        b.add('collider_%x' % a, a, COLLIDER_SIZE)
    if layout.get('joints'):
        b.add('joint_ctl', layout['ctx'] + CTX_JOINT_MODE, CTX_JOINT_WEIGHT + 4 - CTX_JOINT_MODE)
    b.add('counter1', clock, 4)
    return b


def in_sync(d, tol=SYNC_TOL):
    """The matrices of the sample belong to the same frame as the springs (the buffer did not rotate during the read, and it
    was read after the pass): every committed spring sits at origin + L * X of its bone (plain_off), and so do the joint
    springs where their commit moves them (joints_off).  A paused fighter's step does not run, so its array stays the last
    committed one and passes."""
    return plain_off(d) < tol and joints_off(d['matrices'], d['springs'], d['joints'], d['joint_mode'], d['joint_weight']) < tol


def tip_off(m, s) -> float:
    """The distance of spring `s`'s particle from origin + L * X of matrix `m`, X normalized (a weapon's matrices hold the
    weapon's scale after the pass, its particles do not); inf for a matrix without an X axis."""
    n = float(np.linalg.norm(m[0, :3]))
    if not n > 0.0:
        return float('inf')
    return float(np.linalg.norm(m[3, :3] + s['length'] * m[0, :3] / n - np.asarray(s['P'])))


def plain_off(d) -> float:
    """The largest distance of a committed plain spring from the tip of its bone in the current array (0 without one).  Every
    spring counts: a sample read in the middle of the pass has only some of them off."""
    return max((tip_off(d['matrices'][s['bone']], s) for s in plain(d).values() if s['state_commit'] == 1), default=0.0)


def joints_off(matrices, springs, joints, mode, weight) -> float:
    """How far the joint springs sit from where their commit (FUN_001d01b0) leaves them in its physics branch (mode != 0,
    weight > JOINT_EPS): every joint but the root at the blended tip, P = origin + L * X of its bone (X normalized; the
    root's matrix stays the clip's).  A sample whose matrix array was read before or during the joints' commit and their
    objects after it breaks this, the plain springs having committed before them; 0 in the clip branch."""
    if not joints or not mode or weight is None or weight <= JOINT_EPS:
        return 0.0
    return max((tip_off(matrices[springs[a]['bone']], springs[a]) for a in joints if springs[a]['parent_spring'] in joints),
               default=0.0)


def plain(d) -> dict[int, dict[str, Any]]:
    """The springs of a decoded sample but the joint springs."""
    return {a: s for a, s in d['springs'].items() if a not in d.get('joints', ())}


def reject(blocks, layout, tol=1e-6) -> str | None:
    """Why a sample is no state between two physics passes, None when it is one:
    'gone' an object of the layout is no spring any more (freed or built anew), 'counter' the frame counter changed during the
    read, 'springs' / 'joints' a spring or a joint spring between force and commit (P != N; a joint spring never measures, its
    state words stay 0, and every commit of it ends with P = N, FUN_001d01b0, so it is held to P == N whatever its state),
    'array' the current matrix array is none of the layout's, 'matrices' it is not the one the pass committed (in_sync: read
    before or during the commits)."""
    B = BUILDS[layout['build']]
    joints = layout.get('joints', ())
    springs = {a: parse_spring(blocks['spring_%x' % a]) for a in layout['springs']}
    if any(s['vtable'] != (B['joint_vt'] if a in joints else B['spring_vt']) for a, s in springs.items()):
        return 'gone'
    if blocks['counter0'] != blocks['counter1']:
        return 'counter'
    torn = [a for a, s in springs.items()
            if (s['state_commit'] == 1 or a in joints) and np.abs(np.subtract(s['P'], s['N'])).max() > tol]
    if torn:
        return 'springs' if any(a not in joints for a in torn) else 'joints'
    if u32(blocks['matptr'], 0) not in layout['matrix_buffers']:
        return 'array'
    if not in_sync(decode(dict(layout=layout), dict(counter=u32(blocks['counter0'], 0), blocks=blocks))):
        return 'matrices'
    return None


def parse_poke(text) -> tuple[int, int, int]:
    """'OFFSET:SIZE:VALUE' -> a write of SIZE (1 / 2 / 4) bytes at fighter + OFFSET (numbers in any base)."""
    try:
        off, size, value = (int(x, 0) for x in text.split(':'))
    except ValueError:
        raise ValueError('%r is no OFFSET:SIZE:VALUE' % text) from None
    if size not in WRITE_OPS or not 0 <= off < FIGHTER_SIZE or not 0 <= value < 1 << 8 * size:
        raise ValueError('%r: the size is 1, 2 or 4, the offset inside the fighter object and the value fits the size' % text)
    return off, size, value


def capture(pine, layout, frames, timeout, fighter_struct=False, dropped=None, pokes=(), phases=()):
    """Up to `frames` samples `reject` passes, one per counter value of a run, in the order read; the counter `+0x4388`
    restarts every round (docs/09), and a counter below the last kept one starts a new run (`runs`) whose values count afresh.
    Returns them and the number of rejected reads (reads, not frames: a counter that never gives a clean sample counts on
    every read).  `dropped` (a dict) takes per reason the reads, the distinct counter values and the first and last rejected
    read's counter and battle phase; LOST_LIMIT reads of LOST in a row end the capture.  `pokes` (parse_poke) are written
    into the fighter object before every read (data pages only: PCSX2x6 dies on a PINE write into compiled code).  With `phases`
    the capture ends when the battle's phase is none of them."""
    batch = sample_batch(layout, fighter_struct)
    seen, out, t0, torn, lost = set(), [], time.time(), 0, 0
    stats = {}
    while len(out) < frames and time.time() - t0 < timeout and lost < LOST_LIMIT:
        for off, size, value in pokes:
            pine.call(bytes([WRITE_OPS[size]]) + struct.pack('<I', layout['fighter'] + off) + value.to_bytes(size, 'little'))
        blocks = batch.run(pine)
        if phases and u32(blocks['phase'], 0) not in phases:
            break
        n = u32(blocks['counter0'], 0)
        if out and n < out[-1]['counter']:
            seen.clear()
        if n in seen:
            continue
        why = reject(blocks, layout)
        lost = lost + 1 if why in LOST else 0
        if why is not None:
            torn += 1
            at = [n, u32(blocks['phase'], 0) if 'phase' in blocks else None]
            st = stats.setdefault(why, dict(reads=0, counters=set(), first=at, last=at))
            st['reads'] += 1
            st['counters'].add(n)
            st['last'] = at
            continue
        seen.add(n)
        out.append(dict(counter=n, blocks={k: base64.b64encode(v).decode() for k, v in blocks.items()}))
    if dropped is not None:
        dropped.update({k: dict(v, counters=len(v['counters'])) for k, v in stats.items()})
    return out, torn


def replay(pine, build, player, timeout) -> dict[str, Any]:
    """The springs of a fighter under a K.O. replay: the capture's dict, its frames those of battle phase 4."""
    from camera_capture import won_round
    won_round(pine, build, timeout)
    phase, t0 = BUILDS[build]['phase'], time.time()
    while u32(read(pine, phase, 4), 0) != REPLAY_PHASE and time.time() - t0 < timeout:
        time.sleep(0.002)
    layout = dict(discover(pine, build, player, poll=0.1), clock=phase + 4)
    dropped = {}
    frames, torn = capture(pine, layout, 1 << 30, timeout, dropped=dropped, phases=(REPLAY_PHASE,))
    return dict(layout=layout, torn=torn, dropped=dropped, pokes=[], frames=frames)


def scene(pine, build, player, timeout) -> dict[str, Any]:
    """The springs of a fighter through the console's a3 scene (battle phase 0x16) that starts next: the capture's dict.  Its
    clock, the phase's time, ticks apart from the physics pass: a tick may have none or two (tests/test_swing.gd)."""
    B, t0 = BUILDS[build], time.time()
    now = lambda: struct.unpack('<ii', read(pine, B['phase'], 8))                 # noqa: E731
    while now()[0] == SCENE_PHASE and time.time() - t0 < timeout:                  # the one that already runs
        time.sleep(0.01)
    while time.time() - t0 < timeout:
        phase, t = now()
        if phase == SCENE_PHASE and t >= SCENE_SETTLE:
            break
        time.sleep(0.002)
    layout = discover(pine, build, player, poll=0.15)
    dropped = {}
    frames, torn = capture(pine, layout, 1 << 30, timeout, dropped=dropped, phases=(SCENE_PHASE,))
    return dict(layout=layout, torn=torn, dropped=dropped, pokes=[], frames=frames)


def runs(counters) -> list[int]:
    """The run of each frame of a capture in the order read: a counter below the one before starts the next (a new round)."""
    out, run = [], 0
    for i, n in enumerate(counters):
        run += 1 if i and n < counters[i - 1] else 0
        out.append(run)
    return out


def load(path):
    with open(path) as f:
        cap = json.load(f)
    for fr in cap['frames']:
        fr['blocks'] = {k: base64.b64decode(v) for k, v in fr['blocks'].items()}
    return cap


def decode(cap, fr) -> dict[str, Any]:
    """Structured view of one captured frame."""
    b = fr['blocks']
    lay = cap['layout']
    mats = lambda a: np.frombuffer(b['matrices_%x' % a], '<f4').reshape(-1, 4, 4).astype(float)  # noqa: E731
    bufs = lay['matrix_buffers']
    ptr = u32(b['matptr'], 0)
    cur = bufs.index(ptr) if ptr in bufs else 0
    fs = b.get('fstate')
    if fs is None and 'fighter' in b:
        fs = b['fighter'][F_RESET:F_PAUSE + 4]
    ctl = b.get('joint_ctl')
    span = CTX_JOINT_WEIGHT - CTX_JOINT_MODE
    return dict(reset=u32(fs, 0) if fs else None, fighter_pause=fs[F_PAUSE - F_RESET] if fs else None, matptr=ptr, buffers={k: mats(bufs[(cur + k) % len(bufs)]) for k in range(len(bufs))},
                matrices=mats(bufs[cur]), counter=fr['counter'], floor=struct.unpack('<f', b['floor'])[0], pause=u32(b['pause'], 0),
                c1=struct.unpack_from('<f', b['consts'], 0)[0], ck=struct.unpack_from('<f', b['consts'], 12)[0],
                wind=struct.unpack('<4f', b['wind']),
                chains={a: parse_chain(b['chain_%x' % a]) for a in lay['chains']},
                springs={a: parse_spring(b['spring_%x' % a]) for a in lay['springs']}, joints=list(lay.get('joints', ())),
                joint_mode=u32(ctl, 0) if ctl else None, joint_weight=struct.unpack_from('<f', ctl, span)[0] if ctl else None,
                colliders={a: parse_collider(b['collider_%x' % a]) for a in lay['colliders']})


def summary(cap, char=None):
    frames = cap['frames']                              # in the order read: the runs' counters increase
    cs = [f['counter'] for f in frames]
    pairs = sum(1 for a, b in zip(cs, cs[1:]) if b == a + 1)
    spans = {}
    for r, n in zip(runs(cs), cs):
        spans.setdefault(r, []).append(n)
    print('build %s player %d (fighter id %s): %d frames (%s), %d consecutive pairs, %d torn samples dropped' % (
        cap['layout']['build'], cap['layout']['player'], cap['layout'].get('fighter_id'), len(frames),
        ', '.join('%d..%d' % (v[0], v[-1]) for v in spans.values()), pairs, cap.get('torn', 0)))
    for why, st in sorted(cap.get('dropped', {}).items(), key=lambda kv: -kv[1]['reads']):
        print('  dropped, %s: %d reads of %d counter values, counter / phase %s .. %s' % (
            why, st['reads'], st['counters'], st['first'], st['last']))
    for off, size, value in cap.get('pokes', ()):
        print('  poked before every read: fighter + %#x, %d byte(s) = %d' % (off, size, value))
    d = decode(cap, frames[-1])
    print('springs %d (%d joint springs), colliders %d, chains %d, floor %.4f, wind %s, C1 %.6f, Ck %.8f' % (
        len(d['springs']), len(d['joints']), len(d['colliders']), len(d['chains']), d['floor'], d['wind'][:3], d['c1'], d['ck']))
    if d['joints']:
        ctl = [decode(cap, fr) for fr in frames]
        ws = [x['joint_weight'] for x in ctl]
        print('joint springs: bones %s, mode %s, weight %.3f .. %.3f (%d frames above 0)' % (
            [d['springs'][a]['bone'] for a in d['joints']], sorted({x['joint_mode'] for x in ctl}), min(ws), max(ws),
            sum(1 for w in ws if w > JOINT_EPS)))
        phys = [x for x in ctl if x['joint_mode'] and x['joint_weight'] > JOINT_EPS and plain_off(x) < SYNC_TOL]
        torn = [x['counter'] for x in phys if not in_sync(x)]
        print('joint springs in the physics branch: %d frames in sync but for %d, the array read before or during their '
              'commit %s' % (len(phys), len(torn), torn[:8]))
    if not plain(d):
        print('no springs but the joint springs in this capture')
        return d
    for k in range(len(cap['layout']['matrix_buffers'])):   # committed bone: particle = origin + L * X axis
        med = []
        for fr in frames:
            dk = decode(cap, fr)
            med.append(float(np.median([np.linalg.norm(W[3, :3] + s['length'] * W[0, :3] - np.asarray(s['P']))
                                        for s in plain(dk).values() for W in (dk['buffers'][k][s['bone']],)])))
        med = np.array(med)
        print('matrix buffer current%+d: frames in sync (median |P - (O + L X)| < 1e-5 m): %d of %d' % (
            k, (med < 1e-5).sum(), len(med)))
    if char:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import a5_parse as a5
        from chunks import split
        with open(char, 'rb') as f:
            recs = {s['bone']: s for s in a5.swing_records(a5.Model(split(f.read())[0]))[0]}
        bad = []
        for s in plain(d).values():                     # the joint springs have no swing record (5.6 "Chained weapons")
            r = recs.get(s['bone'])
            if r is None:
                bad.append((s['bone'], 'no record'))
                continue
            for k in ('k', 'damp', 'length', 'radius', 'weight_a', 'weight_b', 'wind_weight'):
                if abs(r[k] - s[k]) > 1e-6 * max(1.0, abs(r[k])):
                    bad.append((r['name'], k, r[k], s[k]))
            for k in ('mode_a', 'mode_b', 'ext_mode'):
                if r[k] != s[k]:
                    bad.append((r['name'], k, r[k], s[k]))
            if np.abs(np.subtract(r['el_limits'], s['el_limits'])).max() > 1e-7 or \
                    np.abs(np.subtract(r['az_limits'], s['az_limits'])).max() > 1e-7:
                bad.append((r['name'], 'limits'))
        print('record fields vs RAM objects: %d springs, %d mismatches %s' % (len(plain(d)), len(bad), bad[:5]))
    return d


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--player', type=int, default=1, choices=(1, 2))
    c.add_argument('--frames', type=int, default=600)
    c.add_argument('--timeout', type=float, default=120.0)
    c.add_argument('--build', default='B03', choices=sorted(BUILDS))
    c.add_argument('--fighter-struct', action='store_true', help='also store the whole fighter object per frame')
    c.add_argument('--poke', action='append', type=parse_poke, default=[], metavar='OFFSET:SIZE:VALUE',
                   help='written into the fighter object before every read (repeatable)')
    c.add_argument('--out', required=True)
    r = sub.add_parser('replay')
    r.add_argument('--player', type=int, default=1, choices=(1, 2))
    r.add_argument('--timeout', type=float, default=420.0)
    r.add_argument('--build', default='B03', choices=[k for k in BUILDS if 'phase' in BUILDS[k]])
    r.add_argument('--out', required=True)
    e = sub.add_parser('scene')
    e.add_argument('--player', type=int, default=2, choices=(1, 2))
    e.add_argument('--timeout', type=float, default=300.0)
    e.add_argument('--build', default='SLUS', choices=[k for k in BUILDS if 'clock' in BUILDS[k]])
    e.add_argument('--out', required=True)
    s = sub.add_parser('summary')
    s.add_argument('path')
    s.add_argument('--char')
    a = ap.parse_args(argv[1:])
    if a.cmd == 'capture':
        pine = Pine()
        layout = discover(pine, a.build, a.player)
        print('layout: %d chains, %d springs (%d joint springs), %d colliders' % (
            len(layout['chains']), len(layout['springs']), len(layout['joints']), len(layout['colliders'])), file=sys.stderr)
        dropped = {}
        frames, torn = capture(pine, layout, a.frames, a.timeout, a.fighter_struct, dropped, a.poke)
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        with open(a.out, 'w') as f:
            json.dump(dict(layout=layout, torn=torn, dropped=dropped, pokes=a.poke, frames=frames), f)
        print('%d frames, %d torn %s -> %s' % (len(frames), torn, {k: v['reads'] for k, v in dropped.items()}, a.out),
              file=sys.stderr)
    elif a.cmd in ('replay', 'scene'):
        cap = (replay if a.cmd == 'replay' else scene)(Pine(), a.build, a.player, a.timeout)
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        with open(a.out, 'w') as f:
            json.dump(cap, f)
        print('%d frames, %d torn -> %s' % (len(cap['frames']), cap['torn'], a.out), file=sys.stderr)
    else:
        summary(load(a.path), a.char)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
