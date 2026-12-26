#!/usr/bin/env python3
"""Ground-truth capture of the fighters' sprite system FUN_0020c588 (docs/formats/motion-commands.md 5) from a running PCSX2x6
via PINE (tools/pine_dump.py).

Once per capture: the class table (A10 0x43e270, 62 x 0x50 bytes) and the task manager (*0x398a0c, FUN_00129438: 0x200 task
records of 0x190 bytes from (manager + 0x1af) & ~0xf).  Per frame: the P1 frame counter (before and after), every live task of
the pool whose update function (+0x14) belongs to the sprite system (`KINDS`: the particle array `PtclCr` FUN_0020d8d8 /
FUN_0020dd90, the group `PtclGn` FUN_0020e7d8, the emitters `PtclSp` / `PtclTrc` / `Ptcl2D` / `PtSpoke` / the streaks, and the
1010 point `EfPos` FUN_0020ff10) as its raw 0x190 bytes, the particle pool of every array (data +0xc, count x 0x1a0) read in
one PINE call as task, pool, task, pool, kept only when both copies of each are equal (PINE reads while the game runs: the
update writes the head first and then walks the particles, so a read inside it mixes two states; the fighter counter is not in step with the sprite tasks either, so the replay
clocks a pair of frames by the array's head moving by one; `torn_arrays` counts the dropped ones), the view
matrix (*(render context +0x44c)), the follow point DAT_0043f7f4 and both fighters' matrix arrays (*(fighter +0xb94), 32
slots of 0x40), both fighters' id / resource id (+0x2320 / +0x2324: attract bouts change fighters within a capture), the
frame's dt DAT_00399570 (vsyncs of the frame x 1.0, 1.1988 in PAL; the sprite root's +0x3c copies it:
the channels and the motion step by dt, the ring's head by one an update); once per address, the channel blocks (0x88 bytes) and force blocks (0x20) the arrays point at (`blocks`).  `clean` when the counter read after everything equals the one read first.  Blocks are stored raw (base64).
B03 = A10 data - 0x600 and A10 code - 0x4e8 in this region (docs/data/b03_function_map.csv).

The hit effects' own state rides along (`effects`, docs/formats/motion-commands.md 5 "Hit effects"): every live task whose
vtable (+0x4c) is one of `EFFECTS` (the shock wave FUN_002ab300 and its six pieces, the spark mesh FUN_002a5740 and its
pieces) or, on the tasks' shared base vtable, whose update (+0x14) is one of `EFFECT_UPDATES` (the effect lights of
FUN_00204860), as its raw 0x190 bytes read again with a wave piece's ten vertices (*(+0x5c), 0x280 bytes) or a mesh piece's
sprite record (*(+0x5c), 0x40) between two reads of the task (`torn` when the two differ: an update ran in between); per frame the light dimming's two entries (0x4380c0, 2 x 0x2c), the light list's
channel factors (*0x39bb70 + 0x8c, three floats), the hold FUN_001997d8(0x419d54) reads (+0x20, the bytes 0x3dfc45 /
0x3fddc5), the render context's +0x410 and both fighters' hit-stop byte +0x22c5 and model draw byte (*(+0x22d0) + 0x69);
and the stun aura's words 0x528b00 + 0x18 side (`aura`, FUN_00210a50's level, handles, count and light).

With `--shots DIR` the capture also shoots the emulator's window (`screencapture -l`, as tools/credit_capture.py) when a new
shock wave or effect light appears (`--shot-kinds`, default both; at most `--max-shots`, `SHOT_GAP` frames apart), keeping the P1 counters read before and
after each shot (`shots`): the game's look of the hit effects beside the port's renders.

    python3 -I tools/sprite_capture.py capture --frames 600 --out work/captures/sprite_attract1.json [--build B03]
        [--shots work/captures/effect_shots --max-shots 12]
    python3 -I tools/sprite_capture.py capture --force work/dvd/ex/a5 --calls "1010,23;1010,9;1018;1029,64" --frames 1500 \
        --out work/captures/sprite_forced1.json    (the calls no bout makes: 1018's flash and ribbons, 1029's bursts)
    python3 -I tools/sprite_capture.py commands --frames 1200 --out work/captures/commands_attract1.json
        (the tasks of the motion commands 5000 .. 6027, COMMAND_EFFECTS, with the matrices and the rand state: capture_commands)
    python3 -I tools/sprite_capture.py commands --force work/dvd/ex/a5 --stage 30 --every 200 \
        --calls "5007,0,0x3c00,0;5009,0,0;5009,0,1" --out work/captures/commands_twister1.json
        (calls no motion pack holds, on the stage with the grass they pull)
    python3 -I tools/sprite_capture.py commands --pads tools/pad_scenarios.json:lava_fall --kinds lava,lava_flame,lava_smoke \
        --out work/captures/lava_fall1.json    (the splash of a fighter falling into stage 0x11's lava)
    python3 -I tools/sprite_capture.py summary work/captures/sprite_attract1.json
"""
import argparse
import base64
import json
import os
import struct
import subprocess
import sys
import time
from typing import Any, Callable

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import WRITE8, WRITE16, Pine  # noqa: E402
from swing_capture import BUILDS as FIGHTERS, F_COUNTER, F_MATRICES, Batch, read  # noqa: E402

A10 = dict(manager=0x398a0c, ctx_ptr=0x398a08, follow=0x43f7f4, classes=0x43e270, dims=0x4380c0, light_list=0x39bb70,
           hold=0x419d54, hold_a=0x3dfc45, hold_b=0x3fddc5, aura=0x528b00)
# A10 vtables (task +0x4c) of the hit effects' tasks (B03 = - 0x600)
EFFECTS = {0x4b6828: 'wave', 0x4b6738: 'wave_up', 0x4b6648: 'wave_down', 0x4b63f8: 'mesh', 0x4b63c8: 'mesh_piece'}
# A10 vtables of the motion commands' own effect tasks (5000 .. 6015, docs/formats/motion-commands.md 5 "The effect commands
# 5000 .. 6015"; 6015's mesh and pieces have the hits' classes; the dust of 6016 .. 6026 with the smokes it makes, a class a
# surface (`smoke_wood_wet` / `smoke_metal_wet`: the rain's), and 6027's tear and stain)
COMMAND_EFFECTS = {0x4bbde8: 'star', 0x4bbff8: 'dome', 0x4bbe48: 'dome_rings', 0x4bc508: 'aura', 0x4bc538: 'aura_glow', 0x4bc7a8: 'blast_puff',
                   0x4bc748: 'blast_point', 0x4bc778: 'blast_chip', 0x4bc718: 'blast_burst', 0x4bc6e8: 'blast_light',
                   0x4bc6b8: 'blast_flame', 0x4bc838: 'mist_puff', 0x4bc808: 'mist', 0x4bc0e8: 'warp_count', 0x4bc0b8: 'warp_lens',
                   0x4bc088: 'warp_ring', 0x4bc8c8: 'beam', 0x4bc8f8: 'inhale', 0x4bc928: 'inhale_specks', 0x4b67b0: 'cone_up',
                   0x4b66c0: 'cone_down', 0x4b6738: 'flame_up', 0x4b6648: 'flame_down', 0x4b6618: 'sweat', 0x4b64e8: 'pillar',
                   0x4b6520: 'pillar_polar', 0x4b6428: 'rock_dust', 0x4b6888: 'rock', 0x4b63f8: 'mesh', 0x4b63c8: 'mesh_piece',
                   0x4bc598: 'twister', 0x4bc568: 'whirl', 0x4bbe18: 'whirl_arc', 0x4bc868: 'grass',   # 5007 / 5009; the blades they pull
                   0x4b59b8: 'dust', 0x4b27f8: 'dust_air', 0x4b5968: 'dust_line', 0x4b5930: 'dust_ring', 0x4b27c0: 'dust_ring_air',
                   0x4b5fb8: 'smoke_stone', 0x4b5f48: 'smoke_pebble', 0x4b5ed8: 'smoke_wood', 0x4b5e68: 'smoke_wood_wet',
                   0x4b5df8: 'smoke_soil', 0x4b5d88: 'smoke_water', 0x4b5d18: 'smoke_grass', 0x4b5ca8: 'smoke_wire',
                   0x4b5c38: 'smoke_metal', 0x4b5bc8: 'smoke_metal_wet', 0x4b5b58: 'smoke_carpet', 0x4b5ae8: 'smoke_ice',
                   0x4b5a78: 'smoke_lava', 0x4b5a08: 'smoke_sand', 0x4b65b8: 'tear', 0x4b6a38: 'stain',
                   0x4bc628: 'lava', 0x4bc658: 'lava_flame', 0x4bc688: 'lava_smoke',   # no command: a fighter sinks into stage 0x11's lava
                   0x4b2700: 'debris_air', 0x4b26d0: 'debris_floor', 0x4b26a0: 'debris_mark'}   # the pieces of a broken stage object by
                                         # their level 0 / 1 / 2 (docs/formats/stage-geometry.md 3.1 type 8); command 6022 breaks them
# A10 update functions (task +0x14) of the effect tasks whose vtable is the tasks' shared base (A10 0x4b1790, B03 0x4b1190):
# the effect light FUN_00205130 (B03 FUN_00204c48)
EFFECT_UPDATES = {0x205130: 'light'}
# B03 update functions of the commands' tasks on that shared base: the bursts of a body's or a wall's hit (commands 2018 / 2019,
# FUN_0027fbf8; docs/06-combat-logic.md 8.0.2)
COMMAND_UPDATES = {0x27f588: 'impact'}
MT_STATE, MT_INDEX = (0x522018, 624 * 4), (0x3db070, 4)    # MT19937, which they draw (B03): the words, the next one's index
T_VTABLE = 0x4c
PIECE_DATA, VERTS, SPRITE_RECORD = 0x5c, 0x280, 0x40
DIMS = 2 * 0x2c
AURA = 2 * 0x18                          # the stun aura's words a side: level, three array handles, frame count, light
CTX_BRIGHTNESS = 0x410
F_HOLD, F_MODEL, MODEL_DRAWN = 0x22c4, 0x22d0, 0x69
SHOT_GAP = 90                            # frames between two window shots
SHOT_KINDS = ('wave', 'light')
DATA_SHIFT = {'A10': 0, 'B03': -0x600}
CODE_SHIFT = {'A10': 0, 'B03': -0x4e8}
# A10 update functions (task +0x14) -> kind (the debug names of sc3_task_create's 4th argument)
KINDS = {0x20d8d8: 'array', 0x20dd90: 'array', 0x20e7d8: 'group', 0x20f010: 'sprite', 0x207ef0: 'streak', 0x208d70: 'ribbon',
         0x20f760: 'quad', 0x208780: 'burst', 0x20ff10: 'point'}
TASKS, TASK_SIZE, POOL_ALIGN = 0x200, 0x190, 0x1af
T_NEXT, T_PARENT, T_FLAGS, T_STATE, T_UPDATE, T_SERIAL, T_INDEX = 0x0, 0x8, 0xc, 0xe, 0x14, 0x34, 0x42
DATA = 0x50                              # a function task's data (DAT_70000030)
# particle array data (FUN_0020d7a0 / FUN_0020d8d8)
A_FIRST, A_POOL, A_COUNT, A_HEAD, A_CHANNELS, A_FORCE, A_FLAGS, A_TARGET, A_GROUP, A_EMITTER, A_FIGHTER = (
    0x4, 0xc, 0x10, 0x14, 0x18, 0x1c, 0x20, 0x24, 0x28, 0x2c, 0x38)
PARTICLE = 0x1a0
P_NEXT, P_SLOT, P_BORN, P_BONE, P_CH, P_RING, P_VEL, P_HALF, P_VARIANT = 0x4, 0xc, 0x10, 0x12, 0x14, 0x60, 0x160, 0x180, 0x198
RING = 16
E_DESC = 0x84                            # emitter data +0x84 (ribbons, quads, bursts, streaks; the default emitter: +0x74)
E_DESC_SPRITE = 0x74
POINT = 0x50                             # EfPos data +0x50: the point, +0x64: followed every frame
CLASSES, CLASS_SIZE = 62, 0x50
SLOTS, SLOT_SIZE = 32, 0x40
CTX_VIEW = 0x44c
CHANNEL_BLOCK, FORCE_BLOCK = 0x88, 0x20
MAX_PARTICLES = 0x200
F_ID, F_RESOURCE = 0x2320, 0x2324        # fighter id and resource id (s16)
F_MOTION = 0xa                           # channel 0's motion id
F_CHANNELS = (0x8, 0x410)                # `--script`: both motion channels' heads (CHANNEL_HEAD: +2 the id, +8 the frame, +0x10 the length)
CHANNEL_HEAD = 0x14
F_FACE, FACE_SIZE = 0x4630, 0x50         # the face controller (docs/formats/animation.md 7)
F_SHAPES = 0x3df0 + 0x210                # the head of the fighter's hit shapes (next +0x10; docs/06-combat-logic.md 8.0.5)
SHAPE_SIZE, SHAPE_NEXT, SHAPE_CAP = 0x90, 0x10, 0x100
SHAPE_TOGGLE = 0x424484                  # B03: which end-point pair of a capsule or triangle is this frame's
ATTRACT_SOUND = 0x55b763                 # B03: the operator's SOUND IN ATTRACT MODE byte: off, an attract bout's voice commands do nothing
SERIAL_NONE = 0x7fffffff                 # a task that ends
LIBC_SEED = 0x4b0590                     # B03: newlib's rand state (tools/glow_capture.py)
STAGE_VARS = 0x41968c                    # B03: the bout's stage id and layout
FRAME_CLOCK, WHIRL_TURN = 0x398f90, 0x4803b4   # B03: the frame counter; the turns of the Twister's two spirals (FUN_002f1a10)
BOOT_POLL = 0.5                          # seconds between the looks at a booting game's task manager
F_STUN = 0x259a                          # value 19, the stun aura's level
AURA_HOLD = 1.5                          # seconds a held level stands
FORCE_EVERY = 1.0                        # seconds between the forcer's looks at the packs
BONES = 0x58                             # the matrix array's slots
# kind -> [(a record's pointer, the bytes read there)]: the vertices of a cone, pillar or beam, the sprite records (0x50 each; a
# mesh piece's 0x40) and the steps' state (0x20 a sprite; a glitter's sparks 0x40) of the kinds that keep them outside the task
DATA_KINDS = {k: [(PIECE_DATA, VERTS)] for k in ('cone_up', 'cone_down', 'flame_up', 'flame_down')} | {
    'mesh_piece': [(PIECE_DATA, SPRITE_RECORD)], 'star': [(0x100, 30 * 0x40)], 'beam': [(PIECE_DATA, 0x200)],
    'pillar': [(PIECE_DATA, 0x680)], 'pillar_polar': [(PIECE_DATA, 0x680)],
    'blast_burst': [(PIECE_DATA, 12 * 0x50), (0x11c, 12 * 0x20)], 'mist_puff': [(PIECE_DATA, 12 * 0x50), (0x114, 12 * 0x20)],
    'inhale_specks': [(PIECE_DATA, 20 * 0x50), (0x148, 20 * 0x20)],
    'impact': [(PIECE_DATA, 8 * 0x50), (0xf0, 8 * 0x10)],
    'lava_flame': [(PIECE_DATA, 5 * 0x50)], 'lava_smoke': [(PIECE_DATA, 5 * 0x50)],
    'debris_air': [(0x58, 0x70), (0x78, 28 * 0x60)], 'debris_floor': [(0x58, 0x70), (0x78, 28 * 0x60)],   # the piece's record, its bones
    'debris_mark': [(0x70, 0x70)],
    'whirl_arc': [(PIECE_DATA, 14 * 0x40)], 'grass': [(PIECE_DATA, 400 * 0x40)], 'stain': [(PIECE_DATA, 4 * 0x40)]}
IDS = (0, 4, 8, 12)                      # [P1 id, P1 resource, P2 id, P2 resource] in the 16 bytes read from +0x2320 of each


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def s32(b, o):
    return struct.unpack_from('<i', b, o)[0]


def addrs(build):
    s = DATA_SHIFT[build]
    return {k: v + s for k, v in A10.items()}


def kinds(build):
    s = CODE_SHIFT[build]
    return {a + s: k for a, k in KINDS.items()}


def effect_kinds(build):
    """({vtable: kind}, {update function: kind}) of the hit effects' tasks in `build`."""
    s, c = DATA_SHIFT[build], CODE_SHIFT[build]
    return {a + s: k for a, k in EFFECTS.items()}, {a + c: k for a, k in EFFECT_UPDATES.items()}


def effect_kind(rec, kinds):
    """The hit effect kind of the task record `rec` (by its vtable, else by its update function) or None."""
    by_vtable, by_update = kinds
    return by_vtable.get(u32(rec, T_VTABLE)) or by_update.get(u32(rec, T_UPDATE))


def live_effects(pool, base, kinds):
    """[(address, kind, bytes)] of the hit effects' live tasks (`effect_kind`) in the task pool bytes `pool`."""
    out = []
    for i in range(TASKS):
        o = i * TASK_SIZE
        rec = pool[o:o + TASK_SIZE]
        if len(rec) < TASK_SIZE or struct.unpack_from('<H', rec, T_FLAGS)[0] == 0xffff:
            continue
        k = effect_kind(rec, kinds)
        if k:
            out.append((base + o, k, bytes(rec)))
    return out


def pool_base(manager):
    return (manager + POOL_ALIGN) & ~0xf


def wait_manager(pine: Any, address: int, timeout: float) -> int:
    """The task manager's pointer, once the booting game has set it (a capture started with the emulator)."""
    t0 = time.time()
    while True:
        manager = u32(read(pine, address, 4), 0)
        if manager:
            return manager
        if time.time() - t0 > timeout:
            raise TimeoutError('the game has no task pool yet (0x%x is 0)' % address)
        time.sleep(BOOT_POLL)


def live_tasks(pool, base, kind_of):
    """[(address, kind, bytes)] of the sprite system's live tasks in the task pool bytes `pool` read from `base`."""
    out = []
    for i in range(TASKS):
        o = i * TASK_SIZE
        rec = pool[o:o + TASK_SIZE]
        if len(rec) < TASK_SIZE or struct.unpack_from('<H', rec, T_FLAGS)[0] == 0xffff:
            continue
        k = kind_of.get(u32(rec, T_UPDATE))
        if k:
            out.append((base + o, k, bytes(rec)))
    return out


def particles(pool_bytes, first):
    """Walk an array's chain (byte offsets into its pool, -1 ends): [(offset, record bytes)]."""
    out, off, seen = [], first, set()
    while off != -1 and 0 <= off <= len(pool_bytes) - PARTICLE and off not in seen and len(out) < MAX_PARTICLES:
        seen.add(off)
        rec = pool_bytes[off:off + PARTICLE]
        out.append((off, rec))
        off = s32(rec, P_NEXT)
    return out


def parse_array(task) -> dict[str, Any]:
    d = task[DATA:]
    return dict(first=s32(d, A_FIRST), pool=u32(d, A_POOL), count=u32(d, A_COUNT), head=u32(d, A_HEAD),
                channels=u32(d, A_CHANNELS), force=u32(d, A_FORCE), flags=u32(d, A_FLAGS), target=u32(d, A_TARGET),
                group=u32(d, A_GROUP), emitter=u32(d, A_EMITTER), fighter=u32(d, A_FIGHTER))


def parse_particle(b) -> dict[str, Any]:
    f = lambda o, n: list(struct.unpack_from('<%df' % n, b, o))  # noqa: E731
    return dict(slot=u32(b, P_SLOT), born=struct.unpack_from('<H', b, P_BORN)[0], bone=struct.unpack_from('<h', b, P_BONE)[0],
                ch=f(P_CH, 16), ring=[f(P_RING + 16 * i, 3) for i in range(RING)], vel=f(P_VEL, 3), half=f(P_HALF, 2),
                variant=struct.unpack_from('<H', b, P_VARIANT)[0])


G_RATE, G_LIFE = 0x50, 0x90             # group data: the class's rate (+0x08) and life scale (+0x30 / +0x34), FUN_0020c588


def class_of(table, channels, force, flags, group=None):
    """Class indices whose channel block / force block match (+0x38 / +0x3c), whose flags are within the array's (the call or-s
    its own in) and, with the group's data, whose rate and life scale match its copies."""
    out = []
    for i in range(CLASSES):
        c = table[i * CLASS_SIZE:(i + 1) * CLASS_SIZE]
        if u32(c, 0x38) != channels or u32(c, 0x3c) != force or u32(c, 0x48) & ~flags:
            continue
        if group is not None and (group[G_RATE:G_RATE + 4] != c[0x08:0x0c] or group[G_LIFE:G_LIFE + 8] != c[0x30:0x38]):
            continue
        out.append(i)
    return out


def shoot(pine, p1, shots_dir, window, name):
    """One screenshot of the emulator's window into shots_dir/name.png: {name, file, before, after} or None."""
    path = os.path.join(shots_dir, name + '.png')
    before = u32(read(pine, p1 + F_COUNTER, 4), 0)
    subprocess.run(['screencapture', '-x', '-o', '-l', str(window), path], check=False)
    after = u32(read(pine, p1 + F_COUNTER, 4), 0)
    return dict(name=name, file=path, before=before, after=after) if os.path.exists(path) else None


def window_id():
    from credit_capture import WINDOW_OWNER, WINID_JS
    out = subprocess.run(['osascript', '-l', 'JavaScript', '-e', WINID_JS, WINDOW_OWNER], capture_output=True, text=True,
                         check=False).stdout.strip()
    return int(out or 0)


def capture(pine, build, frames, timeout, shots_dir=None, max_shots=0, shot_kinds=SHOT_KINDS, forcer=None,
            script=False) -> dict[str, Any]:
    """The capture above; with `forcer` (force_commands.Forcer, B03) the fighters' scripts call its commands all the time.
    With `script` (B03) each frame also holds what a script's call is told by: `motions` (a side: [id, frame, length] of both motion
    channels), `face` (a side: the face controller's FACE_SIZE bytes), `arrays` (a side: the current and the previous matrix
    array, BONES slots each), `shapes` (a side: its hit shapes, SHAPE_SIZE bytes each) and `toggle` (their end-point pair)."""
    A = addrs(build)
    kind_of = kinds(build)
    effect_of = effect_kinds(build)
    p1, p2 = FIGHTERS[build]['fighters']
    manager = wait_manager(pine, A['manager'], timeout)       # before it a booting game has no executable in memory either
    table = read(pine, A['classes'], CLASSES * CLASS_SIZE)
    base = pool_base(manager)
    ctx = u32(read(pine, A['ctx_ptr'], 4), 0)
    ids = read(pine, p1 + F_ID, 8) + read(pine, p2 + F_ID, 8)
    out, torn, torn_arrays, seen, blocks, t0 = [], 0, 0, set(), {}, time.time()
    shots, known, last_shot = [], set(), -SHOT_GAP
    window = window_id() if shots_dir and max_shots > 0 else 0
    if shots_dir:
        os.makedirs(shots_dir, exist_ok=True)
    forced = 0.0
    chains: list[tuple[int, list[int]]] = [(0, []), (0, [])]    # a side's hit shapes: (the list's head, their addresses)
    while len(out) < frames and time.time() - t0 < timeout:
        if forcer and time.time() - forced > FORCE_EVERY:
            forcer.step(pine)
            forced = time.time()
        b = Batch()
        b.add('c0', p1 + F_COUNTER, 4)
        b.add('pool', base, TASKS * TASK_SIZE)
        b.add('view_ptr', ctx + CTX_VIEW, 4)
        b.add('follow', A['follow'], 4)
        b.add('m1', p1 + F_MATRICES, 8)
        b.add('m2', p2 + F_MATRICES, 8)
        if script:
            for s, f in enumerate((p1, p2)):
                for c, o in enumerate(F_CHANNELS):
                    b.add(('channel', s, c), f + o, CHANNEL_HEAD)
                b.add(('face', s), f + F_FACE, FACE_SIZE)
                b.add(('shapes', s), f + F_SHAPES, 4)
        b.add('ids1', p1 + F_ID, 8)
        b.add('ids2', p2 + F_ID, 8)
        b.add('list_ptr', A['light_list'], 4)
        b.add('f1', p1 + F_HOLD, 0x10)
        b.add('f2', p2 + F_HOLD, 0x10)
        blk = b.run(pine)
        tasks = live_tasks(blk['pool'], base, kind_of)
        effects = live_effects(blk['pool'], base, effect_of)
        e = Batch()
        arrays = {}
        for addr, k, rec in tasks:
            if k == 'array':
                a = parse_array(rec)
                if a['pool'] and 0 < a['count'] <= MAX_PARTICLES:
                    arrays[addr] = a
                    e.add(('task', addr), addr, TASK_SIZE)
                    e.add(('pool', addr), a['pool'], a['count'] * PARTICLE)
                    e.add(('task2', addr), addr, TASK_SIZE)
                    e.add(('pool2', addr), a['pool'], a['count'] * PARTICLE)
        e.add('view', u32(blk['view_ptr'], 0), 0x40)
        e.add('mats1', u32(blk['m1'], 0), SLOTS * SLOT_SIZE)
        e.add('mats2', u32(blk['m2'], 0), SLOTS * SLOT_SIZE)
        if script:
            for s, k in enumerate(('m1', 'm2')):
                for i in (0, 1):
                    e.add(('array', s, i), u32(blk[k], 4 * i), BONES * SLOT_SIZE)
                head = u32(blk[('shapes', s)], 0)
                if head != chains[s][0]:                       # a bout loads its own
                    chains[s] = (head, shape_chain(pine, head))
                for a in chains[s][1]:
                    e.add(('shape', s, a), a, SHAPE_SIZE)
            e.add('toggle', SHAPE_TOGGLE, 4)
        e.add('dt', FIGHTERS[build]['c1'], 4)
        if u32(blk['follow'], 0):
            e.add('point', u32(blk['follow'], 0) + POINT, 12)       # with the effects: the pool's copy can be a frame older
        for addr, k, rec in effects:            # the task again around its data: both copies equal -> one state
            ptr = u32(rec, PIECE_DATA)
            e.add(('etask', addr), addr, TASK_SIZE)
            if k in ('wave_up', 'wave_down') and ptr:
                e.add(('verts', addr), ptr, VERTS)
            elif k == 'mesh_piece' and ptr:
                e.add(('sprite', addr), ptr, SPRITE_RECORD)
            e.add(('etask2', addr), addr, TASK_SIZE)
        e.add('dims', A['dims'], DIMS)
        e.add('factors', u32(blk['list_ptr'], 0) + 0x8c, 12)
        e.add('hold', A['hold'] + 0x20, 4)
        e.add('hold_a', A['hold_a'], 1)
        e.add('hold_b', A['hold_b'], 1)
        e.add('aura', A['aura'], AURA)
        e.add('bright', ctx + CTX_BRIGHTNESS, 4)
        for side, key in ((0, 'f1'), (1, 'f2')):
            model = u32(blk[key], F_MODEL - F_HOLD)
            if model:
                e.add(('model', side), model + MODEL_DRAWN, 1)
        e.add('c1', p1 + F_COUNTER, 4)
        end = e.run(pine)
        for addr in list(arrays):
            if end[('task', addr)] != end[('task2', addr)] or end[('pool', addr)] != end[('pool2', addr)]:
                del arrays[addr]
                torn_arrays += 1
        for a in arrays.values():
            for ptr, size in ((a['channels'], CHANNEL_BLOCK), (a['force'], FORCE_BLOCK)):
                if ptr and '%x' % ptr not in blocks:
                    blocks['%x' % ptr] = base64.b64encode(read(pine, ptr, size)).decode()
        n = u32(blk['c0'], 0)
        clean = n == u32(end['c1'], 0)
        if not clean:
            torn += 1
        if n in seen:
            continue
        seen.add(n)
        fresh = [(a, k) for a, k, r in effects if k in shot_kinds and (a, u32(r, T_SERIAL)) not in known]
        known.update((a, u32(r, T_SERIAL)) for a, k, r in effects)
        if fresh and window and len(shots) < max_shots and n - last_shot >= SHOT_GAP:
            sh = shoot(pine, p1, shots_dir, window, 'effect_%06d_%s' % (n, fresh[0][1]))
            if sh:
                shots.append(sh)
                last_shot = n
        fid = blk['ids1'] + blk['ids2']
        out.append(dict(counter=n, clean=clean, follow=u32(blk['follow'], 0), dt=struct.unpack('<f', end['dt'])[0],
                        ids=[struct.unpack_from('<h', fid, o)[0] for o in IDS],
                        tasks=[dict(addr=a, kind=k, bytes=base64.b64encode(end.get(('task', a), r)).decode())
                               for a, k, r in tasks],
                        pools={'%x' % a: base64.b64encode(end[('pool', a)]).decode() for a in arrays},
                        view=base64.b64encode(end['view']).decode(), mats1=base64.b64encode(end['mats1']).decode(),
                        mats2=base64.b64encode(end['mats2']).decode(),
                        effects=[dict(addr=a, kind=k, bytes=base64.b64encode(end[('etask', a)]).decode(),
                                      torn=end[('etask', a)] != end[('etask2', a)],
                                      data=base64.b64encode(end.get(('verts', a), end.get(('sprite', a), b''))).decode())
                                 for a, k, r in effects],
                        dims=base64.b64encode(end['dims']).decode(), factors=list(struct.unpack('<3f', end['factors'])),
                        hold=[s32(end['hold'], 0), end['hold_a'][0], end['hold_b'][0]],
                        brightness=struct.unpack('<f', end['bright'])[0], aura=base64.b64encode(end['aura']).decode(),
                        hitstop=[blk['f1'][1], blk['f2'][1]], point=end.get('point', b'').hex(),
                        drawn=[end[('model', s)][0] if ('model', s) in end else -1 for s in (0, 1)]))
        if script:
            out[-1].update(motions=[[channel_head(blk[('channel', s, c)]) for c in (0, 1)] for s in (0, 1)],
                           face=[base64.b64encode(blk[('face', s)]).decode() for s in (0, 1)],
                           arrays=[[base64.b64encode(end[('array', s, i)]).decode() for i in (0, 1)] for s in (0, 1)],
                           shapes=[base64.b64encode(b''.join(end[('shape', s, a)] for a in chains[s][1])).decode() for s in (0, 1)],
                           toggle=u32(end['toggle'], 0) & 1)
    return dict(build=build, addrs=A, manager=manager, pool=base, ctx=ctx, fighters=[p1, p2],
                ids=[struct.unpack_from('<h', ids, o)[0] for o in IDS], classes=base64.b64encode(table).decode(),
                blocks=blocks, torn=torn, torn_arrays=torn_arrays, frames=out, shots=shots)


def shape_chain(pine: Any, head: int) -> list[int]:
    """The addresses of the hit shapes from `head` on."""
    out: list[int] = []
    while head and len(out) < SHAPE_CAP:
        out.append(head)
        head = u32(read(pine, head + SHAPE_NEXT, 4), 0)
    return out


def channel_head(b: bytes) -> list[float]:
    """[motion id (0xffff none), frame, length] of a motion channel's CHANNEL_HEAD bytes."""
    return [struct.unpack_from('<H', b, 2)[0], *(struct.unpack_from('<f', b, o)[0] for o in (8, 0x10))]


def one_state(first, record, again, data) -> bool:
    """Whether a command effect's record and its data are one state: the slot the pool read found still holds that task with the same
    data, and the record read again after the data is equal."""
    return record == again and all(u32(first, o) == u32(record, o) for o in (T_SERIAL, T_VTABLE, *data))


def parse_calls(text: str) -> list[tuple[int, ...]]:
    """'5007,0,15360,0;5009,1,16384' -> the calls (id and arguments, s16: a half float as its bits)."""
    return [tuple(int(x, 0) for x in c.split(',')) for c in text.split(';') if c]


def command_kinds(names: str) -> tuple[dict[int, str], dict[int, str]]:
    """({B03 vtable: kind} of COMMAND_EFFECTS, {B03 update: kind} of COMMAND_UPDATES), of the comma-separated kinds `names` alone when it
    is not empty."""
    want = {n.strip() for n in names.split(',') if n.strip()}
    known = {*COMMAND_EFFECTS.values(), *COMMAND_UPDATES.values()}
    if want - known:
        raise ValueError('no such kinds: %s' % ', '.join(sorted(want - known)))
    return ({a + DATA_SHIFT['B03']: k for a, k in COMMAND_EFFECTS.items() if not want or k in want},
            {a: k for a, k in COMMAND_UPDATES.items() if not want or k in want})


def capture_commands(pine, frames, timeout, forcer=None, kind_names='') -> dict[str, Any]:
    """B03: every live task of COMMAND_EFFECTS, frame by frame while there is one (and the frame before the first): its record
    around its data (DATA_KINDS), the libc rand state before and after, both fighters' ids, motions and their current and previous
    matrix arrays (+0xb94, +0xb98), the stage's id and layout, MT19937's state (`mt`: its words, the next one's index; read before the tasks) when the kinds hold one
    that draws it; `kind_names`: those kinds alone (`command_kinds`; every step of a bout makes dust and smokes).
    With `forcer` (force_commands.Forcer) the fighters' scripts call the commands all the time."""
    A = addrs('B03')
    kinds = command_kinds(kind_names)
    fighters = FIGHTERS['B03']['fighters']
    base = pool_base(wait_manager(pine, A['manager'], timeout))
    out, last, live, seen, t0, forced = [], None, False, set(), time.time(), 0.0
    while len(out) < frames and time.time() - t0 < timeout:
        b = Batch()
        b.add('c0', fighters[0] + F_COUNTER, 4)
        b.add('seed0', LIBC_SEED, 8)
        b.add('clock', FRAME_CLOCK, 4)
        b.add('turn', WHIRL_TURN, 8)
        b.add('stage', STAGE_VARS, 8)
        b.add('pool', base, TASKS * TASK_SIZE)
        if kinds[1]:
            b.add('mt', *MT_STATE)
            b.add('mti', *MT_INDEX)
        for s, f in enumerate(fighters):
            b.add(('id', s), f + F_ID, 8)
            b.add(('motion', s), f + F_MOTION, 2)
            b.add(('arrays', s), f + F_MATRICES, 8)
        blk = b.run(pine)
        n = u32(blk['c0'], 0)
        if n in seen:
            continue
        seen.add(n)
        if forcer and time.time() - forced > FORCE_EVERY:
            forcer.step(pine)
            forced = time.time()
        tasks = [t for t in live_effects(blk['pool'], base, kinds) if u32(t[2], T_SERIAL) != SERIAL_NONE]
        e = Batch()
        for addr, k, rec in tasks:
            e.add(('task', addr), addr, TASK_SIZE)
            for ptr, size in DATA_KINDS.get(k, ()):
                if u32(rec, ptr):
                    e.add(('data', addr, ptr), u32(rec, ptr), size)
            e.add(('task2', addr), addr, TASK_SIZE)
        for s in (0, 1):
            for i, key in enumerate(('now', 'before')):
                e.add((key, s), u32(blk[('arrays', s)], 4 * i), BONES * SLOT_SIZE)
        e.add('seed1', LIBC_SEED, 8)
        e.add('clock1', FRAME_CLOCK, 4)
        e.add('c1', fighters[0] + F_COUNTER, 4)
        end = e.run(pine)
        fr = dict(counter=n, clean=n == u32(end['c1'], 0), seeds=[blk['seed0'].hex(), end['seed1'].hex()],
                  clocks=[u32(blk['clock'], 0), u32(end['clock1'], 0)], whirl_turn=list(struct.unpack('<2f', blk['turn'])),
                  stage=list(struct.unpack('<2i', blk['stage'])),
                  ids=[list(struct.unpack('<2h', blk[('id', s)][0:2] + blk[('id', s)][4:6])) for s in (0, 1)],
                  motions=[u32(blk[('motion', s)] + bytes(2), 0) for s in (0, 1)],
                  mats={key: [base64.b64encode(end[(key, s)]).decode() for s in (0, 1)] for key in ('now', 'before')},
                  effects=[dict(addr=a, kind=k, bytes=base64.b64encode(end[('task', a)]).decode(),
                                torn=not one_state(rec, end[('task', a)], end[('task2', a)], [p for p, _ in DATA_KINDS.get(k, ())]),
                                data=[base64.b64encode(end.get(('data', a, ptr), b'')).decode() for ptr, _ in DATA_KINDS.get(k, ())])
                           for a, k, rec in tasks])
        if 'mt' in blk:
            fr['mt'] = [base64.b64encode(blk['mt']).decode(), u32(blk['mti'], 0)]
        if tasks:
            if not live and last:
                out.append(last)
            out.append(fr)
        live, last = bool(tasks), fr
    return dict(build='B03', pool=base, frames=out)


def command_tasks(cap) -> dict[tuple[int, int], list[tuple[int, str, bytes]]]:
    """{(task address, serial): [(frame index, kind, record)]} of a `capture_commands` capture, the torn reads left out."""
    out: dict[tuple[int, int], list[tuple[int, str, bytes]]] = {}
    for i, fr in enumerate(cap['frames']):
        for e in fr['effects']:
            if not e['torn']:
                rec = base64.b64decode(e['bytes'])
                out.setdefault((e['addr'], u32(rec, T_SERIAL)), []).append((i, e['kind'], rec))
    return out


def frame_arrays(cap, fr):
    """{array task address: (array dict, [particle dict], [class indices])} of a captured frame."""
    table = base64.b64decode(cap['classes'])
    groups = {t['addr'] + DATA: base64.b64decode(t['bytes'])[DATA:] for t in fr['tasks'] if t['kind'] == 'group'}
    out = {}
    for t in fr['tasks']:
        if t['kind'] != 'array':
            continue
        a = parse_array(base64.b64decode(t['bytes']))
        pool = base64.b64decode(fr['pools'].get('%x' % t['addr'], ''))
        ps = [dict(parse_particle(r), offset=o) for o, r in particles(pool, a['first'])] if pool else []
        out[t['addr']] = (a, ps, class_of(table, a['channels'], a['force'], a['flags'], groups.get(a['group'])))
    return out


def summary(cap):
    fr = cap['frames']
    print('build %s, %d frames (%d torn, %d clean, %d torn array reads dropped), task pool %#x, fighter ids %s' % (
        cap['build'], len(fr), cap['torn'], sum(1 for f in fr if f['clean']), cap.get('torn_arrays', 0), cap['pool'], cap['ids']))
    count, cls, parts = {}, {}, 0
    for f in fr:
        for t in f['tasks']:
            count[t['kind']] = count.get(t['kind'], 0) + 1
        for a, ps, cs in frame_arrays(cap, f).values():
            key = '/'.join('%#x' % c for c in cs) or '?'
            cls[key] = cls.get(key, 0) + 1
            parts += len(ps)
    print('task-frames by kind', count)
    print('array-frames by class', cls, 'particles', parts)
    eff, serials, kinds = {}, {}, effect_kinds(cap['build'])
    for f in fr:
        for t in f.get('effects', []):
            b = base64.b64decode(t['bytes'])
            k = effect_kind(b, kinds)                  # captures before 2026-11-26 kept every task of the shared vtable as a light
            if not k:
                continue
            eff[k] = eff.get(k, 0) + 1
            serials.setdefault(k, set()).add((t['addr'], u32(b, T_SERIAL)))
    dimmed = sum(1 for f in fr if 'dims' in f and any(s32(base64.b64decode(f['dims']), 0x2c * k) for k in (0, 1)))
    print('effect task-frames by kind', eff, 'tasks', {k: len(v) for k, v in serials.items()}, 'dimming frames', dimmed)


class HeldPad:
    """A PINE connection that writes P1's pad word before every batch, so the pad stays held through a capture."""

    def __init__(self, pine, driver, bits: int):
        self.pine, self.driver, self.bits = pine, driver, bits

    def call(self, payload: bytes) -> bytes:
        self.driver.pad(self.bits)
        return self.pine.call(payload)


class HeldAura:
    """A PINE connection that writes P1's stun value (value 19) before every batch, `AURA_HOLD` seconds a level of `levels` in turn:
    the stun aura's levels no pad reaches (5, 6: a charge's hold ends before them)."""

    def __init__(self, pine, fighter: int, levels: list[int]):
        self.pine, self.at, self.levels, self.t0 = pine, fighter + F_STUN, levels, time.time()

    def call(self, payload: bytes) -> bytes:
        level = self.levels[int((time.time() - self.t0) / AURA_HOLD) % len(self.levels)]
        self.pine.call(struct.pack('<BIH', WRITE16, self.at, level))
        return self.pine.call(payload)


class Loud:
    """A PINE connection that keeps the attract's sound on (ATTRACT_SOUND) before every batch: the game unpacks the operator's
    settings anew between its scenes (sc3_settings_unpack), over a byte written once."""

    def __init__(self, pine: Any):
        self.pine = pine

    def call(self, payload: bytes) -> bytes:
        self.pine.call(struct.pack('<BIB', WRITE8, ATTRACT_SOUND, 1))
        return self.pine.call(payload)


def charge_pine(pine) -> HeldPad:
    """A training bout whose player 1 holds A + B + K, the Soul Charge (the stun aura's levels, SC3_AURA_CAPTURE)."""
    import legend_capture as L
    from results_capture import TrainingDriver
    d = TrainingDriver(pine)
    d.start()
    while L.decode_g(d.read(L.G, L.G_SIZE))[4] != 2:       # until the fight phase
        d.free()
    return HeldPad(pine, d, L.PAD_A | L.PAD_B | L.PAD_K)


def capture_scripted(pine, a, take: Callable[[Any], dict[str, Any]]) -> dict[str, Any]:
    """What `take` captures through the connection it is given, on a scenario's scripted bout, its poke written at its fight frame."""
    import motion_capture as M
    import pad_script as P
    scenario, = P.load_scenarios(a.pads)

    class Poked:
        def call(self, payload: bytes) -> bytes:
            P.poke(pine, scenario, *struct.unpack('<ii', read(pine, P.B03['phase'], 8)))
            return pine.call(payload)
    try:                                             # a load cut short by PINE must not leave its script armed
        M.start_scripted(pine, 'B03', scenario, a.timeout)
        return take(Poked())
    finally:
        P.clear(pine)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--frames', type=int, default=600)
    c.add_argument('--timeout', type=float, default=180.0)
    c.add_argument('--build', default='B03', choices=sorted(DATA_SHIFT))
    c.add_argument('--out', required=True)
    c.add_argument('--shots', help='a folder for window shots of new hit effects')
    c.add_argument('--max-shots', type=int, default=12)
    c.add_argument('--shot-kinds', default=','.join(SHOT_KINDS), help='the effect kinds a shot waits for (wave, light)')
    c.add_argument('--charge', action='store_true', help='start a training bout and hold player 1\'s Soul Charge (B03)')
    c.add_argument('--aura', default='', help="hold P1's stun value at these levels in turn (the stun aura's 5 and 6, which no pad reaches)")
    c.add_argument('--pads', metavar='FILE:NAME', help="capture that scenario's scripted bout (tools/pad_script.py, B03; start it "
                   "before the emulator's first bout), to its end")
    c.add_argument('--force', metavar='A5_DIR', help="rewrite the fighters' motion scripts in RAM to make the calls of --calls all the "
                   'time (B03, tools/force_commands.py, as `commands`)')
    c.add_argument('--calls', default='', help="with --force: the calls, as in `commands` ('1010,23;1018;1029,64')")
    c.add_argument('--script', action='store_true', help="hold each frame's motions, faces and whole matrix arrays too (the calls of the motion scripts)")
    c.add_argument('--sound', action='store_true', help='keep the attract\'s sound on (RAM only): the voice commands run in its bouts too')
    c.add_argument('--every', type=int, default=0, help='with --force: rewrite one run of calls in so many (force_commands.EVERY)')
    k = sub.add_parser('commands', help="the motion commands' effect tasks (B03), the frames with one alone")
    k.add_argument('--frames', type=int, default=1200)
    k.add_argument('--timeout', type=float, default=600.0)
    k.add_argument('--out', required=True)
    k.add_argument('--force', metavar='A5_DIR', help="rewrite the fighters' motion scripts in RAM to call the commands of the "
                   'packs in A5_DIR (work/dvd/ex/a5) all the time (tools/force_commands.py)')
    k.add_argument('--ids', default='', help='with --force: only these commands, comma-separated')
    k.add_argument('--kinds', default='', help='only the tasks of these kinds (COMMAND_EFFECTS), comma-separated')
    k.add_argument('--calls', default='', help="with --force: these calls instead of the packs' (5007 and 5009, which none calls), "
                   "'5007,0,0x3c00,0;5009,1,0x4000', the arguments as s16 (half floats by their bits)")
    k.add_argument('--every', type=int, default=0, help='with --force: rewrite one run of calls in so many (force_commands.EVERY)')
    k.add_argument('--stage', type=int, help='put the next attract bout on this stage first (stage_capture.force_stage)')
    k.add_argument('--layout', type=int, default=0)
    k.add_argument('--pads', metavar='FILE:NAME', help="capture that scenario's scripted bout, as `capture`")
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    if a.cmd == 'summary':
        with open(a.path) as f:
            summary(json.load(f))
        return 0
    forcer = None
    if a.force:
        if a.cmd == 'capture' and not a.calls:
            ap.error('capture --force needs --calls')
        if a.pads:
            ap.error('--force goes without --pads')
        from force_commands import EVERY, Forcer  # numpy: only here
        ids = [int(x) for x in a.ids.split(',') if x] if a.cmd == 'commands' else []
        forcer = Forcer(a.force, ids, parse_calls(a.calls), a.every or EVERY)
    pine = Pine()
    try:
        if a.cmd == 'commands':
            if a.stage is not None:
                from stage_capture import force_stage
                force_stage(pine, 'B03', a.stage, a.timeout, a.layout)
            if a.pads:
                cap = capture_scripted(pine, a, lambda p: capture_commands(p, a.frames, a.timeout, None, a.kinds))
            else:
                cap = capture_commands(pine, a.frames, a.timeout, forcer, a.kinds)
            if forcer:
                cap['calls'] = forcer.calls
        elif a.pads:
            cap = capture_scripted(pine, a, lambda p: capture(p, a.build, a.frames, a.timeout, a.shots, a.max_shots, tuple(a.shot_kinds.split(',')), None, a.script))
        else:
            held = charge_pine(pine) if a.charge else Loud(pine) if a.sound else pine
            if a.aura:
                held = HeldAura(pine, FIGHTERS[a.build]['fighters'][0], [int(x) for x in a.aura.split(',')])
            cap = capture(held, a.build, a.frames, a.timeout, a.shots, a.max_shots, tuple(a.shot_kinds.split(',')), forcer, a.script)
            cap['sound'] = a.sound
            if forcer:
                cap['calls'] = forcer.calls
    finally:
        pine.close()
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'w') as f:
        json.dump(cap, f)
    if a.cmd == 'commands':
        kinds_seen: dict[str, int] = {}
        for runs in command_tasks(cap).values():
            kinds_seen[runs[0][1]] = kinds_seen.get(runs[0][1], 0) + 1
        print('%d frames, tasks by kind %s' % (len(cap['frames']), kinds_seen))
        return 0
    summary(cap)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
