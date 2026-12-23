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
        [--attract --force STAGE]   (that bout on another stage id, tools/stage_capture.py: 18 = a4/0324, 19 = 0344,
                       4 = 0074)
        [--tasks]     (each record also holds `tasks`: the stage model's task STG_MDL and every task under it, [address, parent,
                       flags, state, vtable]; `lights`: the kinds of the light objects of the channels 0 .. 2 with their fader words
                       +0xc / +0x18; `wind`: the wind root's scale and its emitters [address, vtable];
                       `movers`: the registered kind-3 movers' [t, segment, the target's x, y, z]; `whole`: the frame's tick
                       was over when the first of these words was read and the next one not begun at the last; `wind_whole`: the
                       same for `wind` alone, which is read first)
    python3 -I tools/intro_capture.py summary work/captures/intro_standard1.json   (runs of profile, phase, mode and weights)

Start it right after the emulator (the boot wait keeps free play on).  Checked by remake/tests/test_throw_camera.gd
(SC3_INTRO_CAPTURE = the capture's absolute path), test_battle_load.gd and test_stage_clock.gd (SC3_LOAD_CAPTURE), the captures of
--tasks by tools/test_intro_capture.py too (SC3_LOAD_TASKS).
"""
import argparse
import json
import logging
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from light_capture import LIGHT_SIZE, NODE_LIGHT, NODE_NEXT, NODE_SIZE, TASK_VTABLE  # noqa: E402
from motion_capture import TICK_WORDS, tick_done, tick_words  # noqa: E402
from pine_dump import WRITE32, Pine  # noqa: E402
from stage_capture import BUILDS as STAGE, MOVER_ENTRY, force_stage  # noqa: E402
from swing_capture import Batch, read  # noqa: E402
from wind_capture import BUILDS as WIND, E_NEXT, E_VTABLE, MAX_EMITTERS, R_LIST, R_SCALE  # noqa: E402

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
TASK_MANAGER = 0x39840c          # sc3_task_run's argument: its list's first node, its pool (B03 0x129438)
M_HEAD, M_POOL = 0x10, 0x1c
POOL_NODES, POOL_STEP = 0x200, 400
T_NEXT, T_PARENT, T_FLAGS, T_STATE = 0x0, 0x8, 0xc, 0xe    # a task's node (docs/03 2.1); its vtable at TASK_VTABLE
STAGE_MODEL = 0x4196b4           # the stage model's task STG_MDL
LIGHT_LISTS = 0x39bb70 + SH      # the light list object: its channels' first nodes
LIGHT_CHANNELS = 3               # the background, P1, P2
MAX_LIGHTS, MAX_MOVERS = 64, 32
L_KIND, L_OWNER, L_FADER = 0x35, 0xc, 0x18   # a light object's kind, its fader's type and task (FUN_00144228)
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


def stage_tasks(pine):
    """STG_MDL and the tasks under it, in the scheduler's order: [[address, parent, flags, state, vtable]]; [] without a stage."""
    b = Batch()
    b.add('mgr', TASK_MANAGER, 4)
    b.add('stage', STAGE_MODEL, 4)
    r = b.run(pine)
    mgr, stage = u32(r['mgr']), u32(r['stage'])
    if not _ptr(mgr) or not _ptr(stage):
        return []
    head = read(pine, mgr, M_POOL + 4)
    pool = u32(head, M_POOL)
    b = Batch()
    for i in range(POOL_NODES):
        b.add(('n', i), pool + POOL_STEP * i, 0x10)
        b.add(('v', i), pool + POOL_STEP * i + TASK_VTABLE, 4)
    r = b.run(pine)
    out, under, node = [], {stage}, u32(head, M_HEAD)
    for _ in range(POOL_NODES):
        i, off = divmod(node - pool, POOL_STEP)
        if off or not 0 <= i < POOL_NODES:
            break
        n = r[('n', i)]
        parent = u32(n, T_PARENT)
        if node == stage or parent in under:
            under.add(node)
            out.append([node, parent, struct.unpack_from('<H', n, T_FLAGS)[0], n[T_STATE], u32(r[('v', i)])])
        node = u32(n, T_NEXT)
    return out


def channel_lights(pine):
    """The light objects of the channels 0 .. 2 in their lists' order: [[[address, kind, fader type, fader task]] per channel]."""
    lists = u32(read(pine, LIGHT_LISTS, 4))
    if not _ptr(lists):
        return []
    heads = read(pine, lists, 4 * LIGHT_CHANNELS)
    out = []
    for ch in range(LIGHT_CHANNELS):
        node, items = u32(heads, 4 * ch), []
        while _ptr(node) and len(items) < MAX_LIGHTS:
            nb = read(pine, node, NODE_SIZE)
            light = u32(nb, NODE_LIGHT)
            if _ptr(light):
                lb = read(pine, light, LIGHT_SIZE)
                items.append([light, lb[L_KIND], lb[L_OWNER], u32(lb, L_FADER)])
            node = u32(nb, NODE_NEXT)
        out.append(items)
    return out


def wind_root(pine):
    """[the wind root's scale, [[address, vtable] of its emitters]], or None without a root."""
    root = u32(read(pine, WIND['B03']['root'], 4))
    if not _ptr(root):
        return None
    raw = read(pine, root, R_SCALE + 4)
    node, items = u32(raw, R_LIST), []
    while _ptr(node) and len(items) < MAX_EMITTERS:
        e = read(pine, node, max(E_NEXT, E_VTABLE) + 4)
        items.append([node, u32(e, E_VTABLE)])
        node = u32(e, E_NEXT)
    return [struct.unpack_from('<f', raw, R_SCALE)[0], items]


def tick_over(pine):
    """Whether the game waits for its next frame: nothing of the scene moves."""
    b = Batch()
    tick_words(b, SH)
    return tick_done(b.run(pine))


def tick_end(pine):
    """Waits for the end of the tick that runs; its VSync count, which the next tick's first step counts on (FUN_0012fd70) before the
    VSync itself comes.  The end: the idle wait has stored the count, or (a tick with no time left) the frame state goes below 0
    while the count is still the one it ran at.  Regression: the state alone took the next tick's start for the wait, and the
    wind root was read between its two new emitters (load_tasks0074.json)."""
    ran = None
    while True:
        b = Batch()
        tick_words(b, SH)
        r = b.run(pine)
        state, vsync, idle = (r[('tick', a)] for a in TICK_WORDS)
        if struct.unpack_from('<b', state, 1)[0] >= 0:
            ran = vsync
        if idle == vsync or ran == vsync and struct.unpack_from('<b', state, 1)[0] < 0:
            return vsync


def scene_sample(pine):
    """One record between two ticks with the stage's tasks, the lights and the wind root, which the next tick moves first."""
    count = tick_end(pine)
    wind = wind_root(pine)
    calm = read(pine, TICK_WORDS[1] + SH, 4) == count
    s = sample(pine, None)
    s.update(tasks=stage_tasks(pine), lights=channel_lights(pine), wind=wind, wind_whole=calm, movers=stage_movers(pine))
    s['whole'] = tick_over(pine)
    s['frame2'] = u32(read(pine, FRAMES, 4))
    s['whole'] = s['whole'] and s['frame2'] == s['frame']
    return s


def stage_movers(pine):
    """[[t, segment, the target's place x, y, z]] of the registered kind-3 movers (FUN_00162608's table: docs/formats/stage-geometry.md
    3.1 "Kind-3 movers"): entry {record, path, previous path, u16 segment, u16 loops, f32 t, ..}, record +0xc the target matrix."""
    count = u32(read(pine, STAGE['B03']['movers_n'], 4))
    if not 0 < count <= MAX_MOVERS:
        return []
    table = read(pine, STAGE['B03']['movers'], MOVER_ENTRY * count)
    out = []
    for i in range(count):
        e = MOVER_ENTRY * i
        rec = u32(table, e)
        if not _ptr(rec):
            continue
        target = u32(read(pine, rec + 0xc, 4))
        place = struct.unpack('<3f', read(pine, target + 0x30, 12)) if _ptr(target) else (0.0, 0.0, 0.0)
        out.append([struct.unpack_from('<f', table, e + 0x10)[0], struct.unpack_from('<H', table, e + 0xc)[0], *place])
    return out


def record(pine, fight, timeout, tasks=False):
    """Every frame from the battle load (profile 2) until the fight phase 2's time passes `fight`.  `load` of a frame: the load's
    counter, its task's state word and kind, the stage's ready count (docs/03 2.4.1 "The battle load").  With `tasks` the stage's
    tasks, the lights and the wind root too."""
    out, last, seen_load, t0 = [], None, False, time.time()
    while time.time() - t0 < timeout:
        s = sample(pine, last)
        if s is None:
            continue
        seen_load = seen_load or s['profile'] == 2
        if seen_load and tasks:
            s = scene_sample(pine)
        last = s['frame']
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
    c.add_argument('--force', type=int, help='with --attract: the next attract bout on this stage id')
    c.add_argument('--tasks', action='store_true', help='also the stage\'s tasks, the lights and the wind root of each frame')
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
    elif a.force is not None:
        log.info('attract bout: stage %d -> %d', force_stage(p, 'B03', a.force, a.timeout), a.force)
    out = record(p, a.fight, a.timeout, a.tasks)
    p.close()
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'w') as f:
        json.dump(out, f, indent=0)
    log.info('%d frames -> %s', len(out), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
