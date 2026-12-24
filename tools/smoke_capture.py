#!/usr/bin/env python3
"""Ground-truth capture of the character select's smoke (docs/04-content-tables.md 2.2.2 "The smoke") from a running
PCSX2x6 (B03) via PINE (tools/pine_dump.py), and its check against the decoded rules.

Per poll: every smoke task (the preview task, vtable 0x4b48a8; the bone emitters, 0x4b4758; the layers `SmokeL` / `SmokeS` /
`SmokeD`, 0x4b4728; the vtable is the task's +0x4c) found by a scan of the task pool (*0x39840c, 0x200 records of 0x190 bytes from
(manager + 0x1af) & ~0xf, as tools/sprite_capture.py; rescanned every few polls and whenever a preview's reload or emitter count
moves), read twice (a task whose two copies differ was read while the game wrote it: `clean` false), the two sides' record buffers
(0x526c70 + 0x400 side), the select fighters' weapon words (*(0x41ad10 + 4 side) + 0x235a) and frame counters (+0x4388, read
before and after: -1 when a frame passed in between) and, from each preview's matrix array (its +0x54 = *(fighter + 0xb94)), the
slot of the bone each emitter uses.  `--press` drives a player's pad in the same PINE connection (the device blocks 0x398490 +
0xd0 player: +0 held, +4 pressed, +0xc repeat; 0x8000 Start, 0x0400 right): attract -> mode select -> character select, or a P2
join in a bout -> the versus select, needs no keyboard.

`check` compares a capture with the rules (B03 image: the string tables 0x42d358 / 0x42d858 / 0x42ddf8, the layer sizes 0x4d2730):
* records: each side's buffer against its preview's body string (FUN_001fc1a8, id +0x5a / variant +0x5c) and weapon string
  (FUN_001fc240, the fighter's weapon), decoded by FUN_001fc2f8;
* emitters: box +0xa0 = 0.625 x the record's size x / y / z (FUN_00102ed0 is vmulx.xyz: the w, the record's s8, stays), offset +0x90, +0x6c = 0.4 box x, +0x80 = offset + (0.4 box x, 0, 0),
  bone +0x68, the three extra emitters after the list (FUN_002677e8 cases 2 .. 4), the layers' counts +0x58 and particle sizes +0xc8
  (FUN_00266a38's grid);
* scaled: the rows +0xb0 = the rows +0xf0 x the box (FUN_00266fd0);
* trail: an attached emitter of a preview in state 1 whose frame counter +0x78 moved by one since the last poll: its position +0x120
  against `new + (1 - k)(old - new)`, new = +0x80 through the bone's matrix, k = +0x7c (FUN_00103050);
* free: an emitter on the unblended path (detached, or its preview in state 2 .. 4) one frame of its fighter's counter after the
  last poll: with the preview's +0x52 clear the position stays, else it is `new + 0.96 (old - new)` when the point rose in z,
  `new + a (old - new)` with a = the emitter's +0x74 otherwise.  A poll with a torn counter is skipped on both ends: the emitters
  update before the fighters' counters advance, so a poll that straddles a frame can hold the next frame's tasks under the old
  counters.

    python3 -I tools/smoke_capture.py capture --free-play --seconds 60 --press 0:0x8000:0.15,@10:0x0400:0.25 --out work/captures/smoke_select1.json
    python3 -I tools/smoke_capture.py check work/captures/smoke_select1.json --image work/ghidra/b03/sc3game_B03.bin
"""
from __future__ import annotations

import argparse
import base64
import json
import logging
import os
import struct
import sys
import time
from dataclasses import asdict, dataclass, field
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

log = logging.getLogger('smoke_capture')

IMAGE_BASE = 0x100000
MANAGER_PTR = 0x39840c                   # B03 (A10 0x398a0c)
TASKS, TASK_SIZE, POOL_ALIGN = 0x200, 0x190, 0x1af
T_FLAGS, T_INDEX, T_VTABLE = 0xc, 0x20, 0x4c
FREE = 0xffff
VT_PREVIEW, VT_EMITTER, VT_LAYER = 0x4b48a8, 0x4b4758, 0x4b4728
KIND = {VT_PREVIEW: 'preview', VT_EMITTER: 'emitter', VT_LAYER: 'layer'}
RECORDS, RECORDS_SIDE, RECORD_SIZE = 0x526c70, 0x400, 0x20
SELECT_FIGHTERS, F_WEAPON, F_COUNTER = 0x41ad10, 0x235a, 0x4388
PAD_P1, PAD_STRIDE = 0x398490, 0xd0       # the players' device pad blocks (+0 held, +4 pressed, +0xc repeat; FUN_001a66a8)
PAD_WORDS = (0x0, 0x4, 0xc)              # the select confirms on +4 and moves its cursor on +0xc (sc3_charselect_main)
PLAYERS: tuple[int, ...] = (1, 2)
FREE_PLAY = 0x528d98                      # u32 1: sc3_credit_mode reads 'F' (the credit word 0x457350 is rewritten every frame)
BODY_TABLE, WEAPON_TABLE, WEAPON_ROWS, LAYER_SIZES = 0x42d358, 0x42d858, 0x42ddf8, 0x4d2730
BODY_IDS, BODY_VARIANTS, WEAPON_IDS, WEAPONS, ROW_WORDS, ROW_END = 0x50, 4, 0x28, 9, 8, 0xff
ROW_FIRST_ID, ROW_WEAPONS = 0x30, 7
NO_WEAPON_ID = 0x25                      # Olcadan: no weapon list
SLOT_SIZE = 0x40
# preview task (FUN_00267d68 / FUN_002677e8 / FUN_00267728)
P_STATE, P_UPDATE, P_MATS, P_SIDE, P_ID, P_VARIANT, P_RELOADS, P_STEP, P_CREATED, P_BODY_N, P_WEAPON_N = (
    0x50, 0x52, 0x54, 0x58, 0x5a, 0x5c, 0x80, 0x84, 0x88, 0x98, 0x9c)
STATE_STAND, STEP_DONE = 1, -1
# bone emitter (FUN_00266a38 / FUN_00266fd0)
E_DETACHED, E_PREVIEW, E_BONE, E_CENTRE, E_FACTOR, E_FRAMES, E_K = 0x54, 0x64, 0x68, 0x6c, 0x74, 0x78, 0x7c
E_POINT, E_OFFSET, E_BOX, E_SCALED, E_RAW, E_POS, E_STARTED = 0x80, 0x90, 0xa0, 0xb0, 0xf0, 0x120, 0x160
BOX_SCALE, CENTRE = np.float32(0.625), np.float32(0.39999998)
FREE_RISE = np.float32(struct.unpack('<f', struct.pack('<I', 0x3f75c28f))[0])     # 0.96
# FUN_002677e8 cases 2 .. 4: (bone, size xyzw, offset xyz) of the emitters after the list
EXTRA = ((6, (0.1, 0.1, 0.1, 0.0), (0.0, 0.1, 0.0)),
         (10, (0.1, 0.1, 0.1, 0.0), (0.0, -0.1, 0.0)),
         (5, (0.05, 0.15, 0.15, 0.0), (-0.05, 0.0, 0.15)))
# layer (FUN_00265fc0); FUN_00266a38 starts layer 2 with table[0], 0 with table[1], 1 with table[2]
L_COUNT, L_EMITTER, L_SIZE, L_LAYER = 0x58, 0xc4, 0xc8, 0xe0
LAYER_TABLE = {2: 0, 0: 1, 1: 2}
DENSE_LAYER = 1
CELL, GROW, ROUND_UP, GRID_MIN, GRID_MAX = np.float32(1.05), np.float32(1.125), np.float32(0.9999), 4, 50
DENSE_BONES, DENSE = (3, 4, 14), np.float32(1.25)
REL_TOL, TRAIL_TOL = 2e-6, 1e-4
SCAN_EVERY, POLL_SLEEP, IDLE_SLEEP = 15, 0.002, 0.05


def u16(b: bytes, o: int) -> int:
    return struct.unpack_from('<H', b, o)[0]


def s16(b: bytes, o: int) -> int:
    return struct.unpack_from('<h', b, o)[0]


def u32(b: bytes, o: int) -> int:
    return struct.unpack_from('<I', b, o)[0]


def s32(b: bytes, o: int) -> int:
    return struct.unpack_from('<i', b, o)[0]


def f32s(b: bytes, o: int, n: int) -> np.ndarray:
    return np.frombuffer(b, '<f4', n, o).astype(np.float32)


def f32(v) -> np.float32:
    return np.float32(v)


def pool_base(manager: int) -> int:
    return (manager + POOL_ALIGN) & ~0xf


def pool_use(ee: bytes) -> tuple[int, int]:
    """(tasks alive, nodes ever used) of the task pool in an EE memory: a node is given out last freed first, so one whose task
    table is 0 was never needed since the start."""
    base = pool_base(u32(ee, MANAGER_PTR))
    at = [base + i * TASK_SIZE for i in range(TASKS)]
    return sum(u16(ee, a + T_FLAGS) != FREE for a in at), sum(u32(ee, a + T_VTABLE) != 0 for a in at)


def smoke_tasks(pool: bytes, base: int) -> dict[int, str]:
    """{address: kind} of the live smoke tasks in the pool bytes read from `base`."""
    out = {}
    for i in range(TASKS):
        o = i * TASK_SIZE
        if o + TASK_SIZE > len(pool) or u16(pool, o + T_FLAGS) == FREE:
            continue
        k = KIND.get(u32(pool, o + T_VTABLE))
        if k:
            out[base + o] = k
    return out


def live(task: bytes, kind: str) -> bool:
    return u16(task, T_FLAGS) != FREE and KIND.get(u32(task, T_VTABLE)) == kind


# ---------------------------------------------------------------------------------------------------------- the strings

def image_word(img: bytes, addr: int) -> int:
    return u32(img, addr - IMAGE_BASE)


def string_at(img: bytes, addr: int) -> bytes:
    o = addr - IMAGE_BASE
    return bytes(img[o:o + 4 + 8 * img[o + 3]])


def lettered(img: bytes, addr: int) -> bool:
    return 0x41 <= img[addr - IMAGE_BASE] <= 0x5a


def body_string(img: bytes, fid: int, variant: int) -> bytes | None:
    """FUN_001fc1a8 for an id below 0x50 (the ids above take sc3_fighter_info, not in the image)."""
    if fid >= BODY_IDS:
        return None
    if variant > 7:
        variant -= 8
    if not 0 <= variant < BODY_VARIANTS:
        variant = 0
    p = image_word(img, BODY_TABLE + 4 * (fid * BODY_VARIANTS + variant))
    return string_at(img, p if lettered(img, p) else image_word(img, BODY_TABLE))


def weapon_string(img: bytes, fid: int, w: int) -> bytes:
    """FUN_001fc240."""
    p = None
    if fid >= WEAPON_IDS:
        if fid >= ROW_FIRST_ID:
            row = WEAPON_ROWS
            while image_word(img, row) < ROW_END:
                if image_word(img, row) == fid:
                    p = image_word(img, row + 4 * ((w if 0 <= w < ROW_WEAPONS else 0) + 1))
                    break
                row += 4 * ROW_WORDS
        if p is None:
            fid, w = 0, 0
    if p is None:
        p = image_word(img, WEAPON_TABLE + 4 * (fid * WEAPONS + (w if 0 <= w < WEAPONS else 0)))
    return string_at(img, p if lettered(img, p) else image_word(img, WEAPON_TABLE))


def decode(s: bytes) -> np.ndarray:
    """FUN_001fc2f8: the 8-float records of an emitter string."""
    scale = f32(f32(s[0] - 0x41) * f32(0.25) + f32(1.0))
    hundredth = f32(0.01)
    out = []
    for i in range(s[3]):
        r = s[4 + 8 * i:12 + 8 * i]
        w, ox, oy, oz, bone = struct.unpack('5b', r[3:8])
        if abs(bone) >= 0x40:
            bone = bone + 0xc0 if bone >= 0 else -(abs(bone) + 0xc0)
        size = [f32(f32(v) * hundredth) * scale for v in r[0:3]]
        offset = [f32(f32(v) * hundredth) * scale for v in (ox, oy, oz)]
        out.append(size + [f32(w)] + offset + [f32(bone)])
    return np.array(out, np.float32).reshape(-1, 8)


def emitter_bone(record_bone: float) -> int:
    """FUN_002677e8 / FUN_00266a38: the record's bone float -> the emitter's bone index."""
    b = abs(int(record_bone))
    return b - 0x100 if b > 0xff else b


# --------------------------------------------------------------------------------------------------------- the emitter

def grid(box: np.ndarray, bone: int, sizes: np.ndarray) -> tuple[int, int, list[np.float32]]:
    """FUN_00266a38: (particles of layers 2 / 0, of layer 1, particle sizes indexed by layer)."""
    x, y, z = f32(box[0]), f32(box[1]), f32(box[2])
    longest, small = (y, z) if z < y else (z, y)
    cell = f32(small * CELL)
    n = int(f32(f32(longest / cell + ROUND_UP) * GROW)) * int(f32(f32(x / cell + ROUND_UP) * GROW))
    n = max(n, GRID_MIN)
    grown = n > GRID_MAX
    while n > GRID_MAX:
        cell = f32(cell * GROW)
        n = int(f32(longest / cell + ROUND_UP)) * int(f32(x / cell + ROUND_UP))
    table = sizes[4:8] if grown else sizes[0:4]
    dense = int(f32(f32(n) * (DENSE if bone in DENSE_BONES else f32(1.0))))
    return n, dense, [f32(cell * table[LAYER_TABLE[k]]) for k in range(3)]


def close(a, b, tol: float = REL_TOL) -> bool:
    a, b = np.asarray(a, np.float64), np.asarray(b, np.float64)
    return bool(a.shape == b.shape and np.all(np.abs(a - b) <= tol * np.maximum(1.0, np.abs(b))))


def check_emitter(task: bytes, bone: int, size, offset, sizes: np.ndarray, layers: list[bytes]) -> list[str]:
    """Problems of one emitter task against its source (record or extra): [text]."""
    bad = []
    box = box_of(size)
    centre = f32(box[0] * CENTRE)
    offset = np.asarray(offset, np.float32)
    point = np.array([offset[0] + centre, offset[1], offset[2]], np.float32)
    for name, got, want in (('box', f32s(task, E_BOX, 4), box), ('offset', f32s(task, E_OFFSET, 3), offset),
                            ('centre', f32s(task, E_CENTRE, 1), [centre]), ('point', f32s(task, E_POINT, 3), point)):
        if not close(got, want):
            bad.append('%s %s != %s' % (name, got, np.asarray(want)))
    if u32(task, E_BONE) != bone:
        bad.append('bone %d != %d' % (u32(task, E_BONE), bone))
    n, dense, psize = grid(box, bone, sizes)
    kinds = sorted(u32(la, L_LAYER) for la in layers)
    if kinds != [0, 1, 2]:
        bad.append('layers %s' % kinds)
    for layer in layers:
        k = u32(layer, L_LAYER)
        want = dense if k == DENSE_LAYER else n
        if u16(layer, L_COUNT) != want:
            bad.append('layer %d count %d != %d' % (k, u16(layer, L_COUNT), want))
        if k in LAYER_TABLE and not close(f32s(layer, L_SIZE, 1), [psize[k]]):
            bad.append('layer %d size %s != %s' % (k, f32s(layer, L_SIZE, 1), psize[k]))
    return bad


def box_of(size) -> np.ndarray:
    """FUN_00266a38's FUN_00102ed0 (vmulx.xyz): the record's size x 0.625, its w (the s8) unscaled."""
    box = np.asarray(size, np.float32).copy()
    box[:3] *= BOX_SCALE
    return box


def scaled_ok(task: bytes) -> bool:
    raw = f32s(task, E_RAW, 16).reshape(4, 4)
    box = f32s(task, E_BOX, 4)
    want = raw.copy()
    for r in range(3):
        want[r] = raw[r] * box[r]
    return close(f32s(task, E_SCALED, 16).reshape(4, 4), want, 1e-6)


def transform(point: np.ndarray, m: np.ndarray) -> np.ndarray:
    """FUN_00102ef0: the row vector (x, y, z, 1) through the 4 x 4 matrix (rows)."""
    return f32(point[0]) * m[0] + f32(point[1]) * m[1] + f32(point[2]) * m[2] + m[3]


def trail_error(old: np.ndarray, task: bytes, m: np.ndarray) -> float:
    """|position - (new + (1 - k)(old - new))| of an attached emitter in preview state 1 (FUN_00103050)."""
    new = transform(f32s(task, E_POINT, 3), m)[:3]
    k = f32s(task, E_K, 1)[0]
    want = new + f32(f32(1.0) - k) * (old - new)
    return float(np.max(np.abs(f32s(task, E_POS, 3) - want)))


def free_error(old: np.ndarray, task: bytes, m: np.ndarray) -> float:
    """The unblended path (preview state 2 .. 4 or detached, preview +0x52 set): |position - want|, want = new + 0.96 (old - new)
    when the bone's point rose in z, else new + a (old - new) with a = the emitter's +0x74 after its decrement (FUN_00266fd0)."""
    new = transform(f32s(task, E_POINT, 3), m)[:3]
    a = FREE_RISE if old[2] < new[2] else f32s(task, E_FACTOR, 1)[0]
    want = new + a * (old - new)
    return float(np.max(np.abs(f32s(task, E_POS, 3) - want)))


# --------------------------------------------------------------------------------------------------------- capture

def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


Press = tuple[float, int, float, bool, int]


def parse_presses(text: str) -> list[Press]:
    """'start:bits:seconds[:player],...' -> [(start, bits, seconds, anchored, player)]: times from the capture's start (menu
    presses, dropped once smoke tasks appear, so a Start meant for a menu cannot pick the fighter), or with a leading '@' from
    the first poll that found smoke tasks (the select's first preview); player 1 (default) or 2."""
    out = []
    for item in filter(None, text.split(',')):
        start, bits, dur, *player = item.split(':')
        who = int(player[0]) if player else 1
        if who not in PLAYERS:
            raise ValueError('press %r: player %d, not 1 or 2' % (item, who))
        out.append((float(start.lstrip('@')), int(bits, 0), float(dur), start.startswith('@'), who))
    return out


def press(pine: Any, presses: list[Press], t: float, t_smoke: float | None = None) -> None:
    """Write a player's device pad (held, pressed and repeat words) while a press is on; the game rewrites it every frame, so a
    press is a stream of writes (one PINE client only: a second one blocks, and killing it mid-reply ends PCSX2x6 with SIGPIPE)."""
    from pine_dump import WRITE32
    bits: dict[int, int] = dict.fromkeys(PLAYERS, 0)
    for start, b, dur, anchored, player in presses:
        at = (t - t_smoke if t_smoke is not None else None) if anchored else (t if t_smoke is None else None)
        if at is not None and start <= at < start + dur:
            bits[player] |= b
    for player, b in bits.items():
        if b:
            pad = PAD_P1 + PAD_STRIDE * (player - 1)
            pine.call(b''.join(bytes([WRITE32]) + struct.pack('<II', pad + o, b) for o in PAD_WORDS))


def capture(pine: Any, seconds: float, presses: list[Press] | None = None, free_play: bool = False) -> dict:
    from swing_capture import Batch, read
    if free_play:
        from pine_dump import WRITE32
        pine.call(bytes([WRITE32]) + struct.pack('<II', FREE_PLAY, 1))
    manager = u32(read(pine, MANAGER_PTR, 4), 0)
    base = pool_base(manager)
    tasks: dict[int, str] = {}
    frames: list[dict] = []
    torn = polls = 0
    key: tuple = ()
    fighters = [0, 0]
    t_smoke = None
    t0 = time.time()
    while time.time() - t0 < seconds:
        press(pine, presses or [], time.time() - t0, t_smoke)
        if polls % SCAN_EVERY == 0 or not tasks:
            tasks = smoke_tasks(read(pine, base, TASKS * TASK_SIZE), base)
            if tasks and t_smoke is None:
                t_smoke = time.time() - t0
        polls += 1
        if not tasks:
            time.sleep(IDLE_SLEEP)
            continue
        a = Batch()
        for side, fp in enumerate(fighters):
            if fp:
                a.add(('c', side), fp + F_COUNTER, 4)
        for addr in tasks:
            a.add(('t', addr), addr, TASK_SIZE)
        a.add('records', RECORDS, 2 * RECORDS_SIDE)
        a.add('fighters', SELECT_FIGHTERS, 8)
        first = a.run(pine)
        b = Batch()
        for side in range(2):
            fp = u32(first['fighters'], 4 * side)
            if fp:
                b.add(('w', side), fp + F_WEAPON, 2)
                if fp == fighters[side]:
                    b.add(('c', side), fp + F_COUNTER, 4)
        for addr, kind in tasks.items():
            t = first[('t', addr)]
            if kind == 'emitter' and live(t, kind):
                pt = first.get(('t', u32(t, E_PREVIEW)))
                if pt is not None and live(pt, 'preview') and u32(pt, P_MATS):
                    b.add(('m', addr), u32(pt, P_MATS) + (u32(t, E_BONE) & 0xff) * SLOT_SIZE, SLOT_SIZE)
        for addr in tasks:
            b.add(('t', addr), addr, TASK_SIZE)
        second = b.run(pine)
        rec = []
        for addr, kind in tasks.items():
            before, after = first[('t', addr)], second[('t', addr)]
            if not live(after, kind):
                continue
            clean = before == after
            torn += not clean
            e = dict(addr=addr, kind=kind, clean=clean, bytes=b64(after))
            if ('m', addr) in second:
                e['matrix'] = b64(second[('m', addr)])
            rec.append(e)
        counters = [u32(second[('c', s)], 0) if ('c', s) in second and ('c', s) in first
                    and first[('c', s)] == second[('c', s)] else -1 for s in range(2)]
        frames.append(dict(time=time.time() - t0, records=b64(first['records']), counters=counters,
                           weapons=[u16(second[('w', s)], 0) if ('w', s) in second else -1 for s in range(2)], tasks=rec))
        fighters = [u32(first['fighters'], 4 * s) for s in range(2)]
        now = tuple(sorted((p, u32(first[('t', p)], P_RELOADS), u32(first[('t', p)], P_CREATED))
                           for p, k in tasks.items() if k == 'preview'))
        if now != key or any(not live(second[('t', p)], k) for p, k in tasks.items()):
            key = now
            polls = 0
        time.sleep(POLL_SLEEP)
    return dict(build='B03', manager=manager, pool=base, torn=torn, smoke_from=t_smoke, frames=frames)


# --------------------------------------------------------------------------------------------------------- check

@dataclass
class Report:
    frames: int = 0
    records: dict[str, str] = field(default_factory=dict)
    emitters: int = 0
    checked: int = 0
    extras: int = 0
    emitter_bad: list[str] = field(default_factory=list)
    layers: int = 0
    scaled_ok: int = 0
    scaled_bad: int = 0
    trail_ok: int = 0
    trail_bad: int = 0
    trail_max: float = 0.0
    trail_k_max: float = 0.0
    free_ok: int = 0
    free_bad: int = 0
    free_max: float = 0.0
    still_ok: int = 0
    still_bad: int = 0
    detached: int = 0
    states: dict[str, int] = field(default_factory=dict)

    def failed(self) -> bool:
        return bool(self.emitter_bad or self.scaled_bad or self.trail_bad or self.free_bad or self.still_bad
                    or any(not v.startswith(('ok', 'skip')) for v in self.records.values()))


def side_records(fr: dict, side: int, n: int) -> np.ndarray:
    raw = base64.b64decode(fr['records'])[side * RECORDS_SIDE:side * RECORDS_SIDE + n * RECORD_SIZE]
    return np.frombuffer(raw, '<f4').astype(np.float32).reshape(-1, 8)


def record_count(pb: bytes) -> int:
    return max(0, min(s32(pb, P_BODY_N) + s32(pb, P_WEAPON_N), RECORDS_SIDE // RECORD_SIZE))


def check_records(rep: Report, fr: dict, pb: bytes, img: bytes) -> None:
    side, fid, variant = pb[P_SIDE] & 1, u16(pb, P_ID), s16(pb, P_VARIANT)
    w = fr['weapons'][side]
    key = 'side %d id %#x variant %d weapon %d' % (side, fid, variant, w)
    n = record_count(pb)
    if key in rep.records or n == 0 or s32(pb, P_STEP) == 0:
        return
    body = body_string(img, fid, variant)
    if body is None:
        rep.records[key] = 'skip: id above 0x4f'
        return
    want = decode(body)
    if fid != NO_WEAPON_ID:
        want = np.concatenate([want, decode(weapon_string(img, fid, w))])
    got = side_records(fr, side, n)
    if len(want) != n:
        rep.records[key] = 'count %d != %d' % (n, len(want))
    elif not close(got, want):
        rows = sorted({int(i) for i in np.argwhere(np.abs(got - want) > 1e-6)[:, 0]})
        rep.records[key] = 'records differ at %s' % rows
    else:
        rep.records[key] = 'ok (%d)' % n


def emitter_source(fr: dict, pb: bytes, idx: int) -> tuple[int, np.ndarray, np.ndarray, bool] | None:
    """(bone, size, offset, extra) of the emitter at priority `idx` of a preview, None past the extras."""
    n = record_count(pb)
    if 0 <= idx < n:
        rec = side_records(fr, pb[P_SIDE] & 1, n)[idx]
        return emitter_bone(rec[7]), rec[0:4], rec[4:7], False
    if 0 <= idx - n < len(EXTRA):
        bone, size, off = EXTRA[idx - n]
        return bone, np.array(size, np.float32), np.array(off, np.float32), True
    return None


def check(cap: dict, img: bytes) -> Report:
    sizes = f32s(img, LAYER_SIZES - IMAGE_BASE, 8)
    rep = Report(frames=len(cap['frames']))
    seen: set[tuple[int, int, int]] = set()
    prev: dict[int, tuple] = {}
    for fr in cap['frames']:
        tasks = {t['addr']: (t['kind'], t['clean'], base64.b64decode(t['bytes']), t.get('matrix')) for t in fr['tasks']}
        previews = {a: b for a, (k, c, b, _) in tasks.items() if k == 'preview' and c}
        layers_of: dict[int, list[bytes]] = {}
        for a, (k, c, b, _) in tasks.items():
            if k == 'layer' and c:
                layers_of.setdefault(u32(b, L_EMITTER), []).append(b)
        # A poll with a torn counter straddled a frame: the emitters update before the fighters' counters advance, so its
        # tasks may already hold the next frame under the old counters; the counter-timed paths skip it on both ends.  A side
        # without a select fighter (weapon word -1) has no counter to tear.
        counters = fr.get('counters', [-1, -1])
        settled = all(c >= 0 or w < 0 for c, w in zip(counters, fr.get('weapons', [0, 0])))
        for pb in previews.values():
            check_records(rep, fr, pb, img)
            st = 'state %d' % s16(pb, P_STATE)
            rep.states[st] = rep.states.get(st, 0) + 1
        nxt: dict[int, tuple] = {}
        for a, (k, c, b, mat) in tasks.items():
            if k != 'emitter' or not c or u32(b, E_PREVIEW) not in previews:
                continue
            pb = previews[u32(b, E_PREVIEW)]
            rep.emitters += 1
            detached = u32(b, E_DETACHED) != 0
            rep.detached += detached
            if u32(b, E_STARTED):
                if scaled_ok(b):
                    rep.scaled_ok += 1
                else:
                    rep.scaled_bad += 1
            idx = s16(b, T_INDEX)
            ident = (a, idx, u32(pb, P_RELOADS))
            src = emitter_source(fr, pb, idx)
            if (src is not None and not detached and ident not in seen and len(layers_of.get(a, [])) == 3
                    and s32(pb, P_STEP) == STEP_DONE):
                seen.add(ident)
                rep.checked += 1
                rep.extras += src[3]
                rep.layers += 3
                bad = check_emitter(b, src[0], src[1], src[2], sizes, layers_of[a])
                if bad and len(rep.emitter_bad) < 20:
                    rep.emitter_bad.append('%x index %d: %s' % (a, idx, '; '.join(bad)))
            frames, state, update = s32(b, E_FRAMES), s16(pb, P_STATE), s16(pb, P_UPDATE)
            counter = counters[pb[P_SIDE] & 1] if settled else -1
            m = None if mat is None else f32s(base64.b64decode(mat), 0, 16).reshape(4, 4)
            if a in prev and m is not None and not detached and state == STATE_STAND and prev[a][0] + 1 == frames:
                err = trail_error(prev[a][1], b, m)
                rep.trail_max = max(rep.trail_max, err)
                rep.trail_k_max = max(rep.trail_k_max, float(f32s(b, E_K, 1)[0]))
                if err <= TRAIL_TOL:
                    rep.trail_ok += 1
                else:
                    rep.trail_bad += 1
            elif (a in prev and m is not None and (detached or state > STATE_STAND) and counter >= 0
                  and prev[a][2] >= 0 and prev[a][2] + 1 == counter and prev[a][3:] == (state, update, detached)):
                if update == 0:
                    if np.array_equal(f32s(b, E_POS, 3), prev[a][1]):
                        rep.still_ok += 1
                    else:
                        rep.still_bad += 1
                else:
                    err = free_error(prev[a][1], b, m)
                    rep.free_max = max(rep.free_max, err)
                    if err <= TRAIL_TOL:
                        rep.free_ok += 1
                    else:
                        rep.free_bad += 1
            nxt[a] = (frames, f32s(b, E_POS, 3), counter, state, update, detached)
        prev = nxt
    return rep


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=30.0)
    c.add_argument('--slot', type=int)
    c.add_argument('--press', default='', help="P1 pad presses 'start:bits:seconds,...' (0x8000 Start, 0x0400 right; '@start' counts from the first smoke)")
    c.add_argument('--free-play', action='store_true', help='set FREE PLAY first (u32 1 at 0x528d98), so Start needs no credit')
    c.add_argument('--out', required=True)
    k = sub.add_parser('check')
    k.add_argument('capture')
    k.add_argument('--image', required=True)
    a = ap.parse_args(argv)
    if a.cmd == 'capture':
        from pine_dump import Pine
        pine = Pine(a.slot)
        try:
            cap = capture(pine, a.seconds, parse_presses(a.press), a.free_play)
        finally:
            pine.close()
        with open(a.out, 'w') as f:
            json.dump(cap, f)
        log.info('%d polls (%d torn task reads) -> %s', len(cap['frames']), cap['torn'], a.out)
        return 0 if cap['frames'] else 1
    with open(a.capture) as f:
        cap = json.load(f)
    with open(a.image, 'rb') as f:
        img = f.read()
    rep = check(cap, img)
    log.info(json.dumps(asdict(rep), indent=1))
    if rep.checked == 0:
        log.error('no emitter init was compared: the capture holds no complete smoke of the select')
    return 1 if rep.failed() or rep.checked == 0 else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
