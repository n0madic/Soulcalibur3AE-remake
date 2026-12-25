#!/usr/bin/env python3
"""Ground truth from the console game for the a3 exhibitions (docs/formats/a3-scene-package.md 3.3 "Checked on the console").

The console's executable (SLUS_212.16, the US disc; the only image at hand is the modified "Deluxe" one) plays the a3 scene 0xa1
in its attract: `FUN_0019a5b8` picks the attract's step by `FUN_0019a5a0` (`DAT_004ee01c % 3`), and step 2 with `DAT_004ed9a0`
0 calls `FUN_0019c2f0(1)`, which sets game mode 0x13, the scene slot `DAT_004ed888` = 0xa1 and the fighters 12 / 13 as
immediates.  A PINE write into the EE's compiled code kills PCSX2 (2.8.2 as PCSX2x6), so `patch` rewrites those words in the ELF
inside a copy of the disc image (an APFS clone costs no space): the step chooser returns 2, the `DAT_004ed9a0` test is gone,
and the scene and both fighters are the given ones; every attract step is then that exhibition.

`capture` (stock PCSX2 with PINE on, the patched image running) waits for battle phase 0x16 to start and records every frame
of it: the battle block (phase +0x28, its frame +0x2c, the human side +0x16), the stage words, the scene slot, the event block
and of both fighters their motion channel 0 (+0x08: +0x02 the record, +0x08 the frame), clip players 0 / 1 (+0x620; the
arcade's +0x820) and the words +0x2100 .. (the arcade's +0x2300 ..: +0x20 the fighter id, +0x22 the resource id, +0x34 / +0x38
the body / weapon draw words).  Console addresses: the fighter objects 0x4b2740 / 0x4cfec0 (B03 0x3dd380 / 0x3fb500), the
battle block 0x4ed6c0 (B03 0x419700), from `tools/fn_align.py` between B03 and the console's image, the fields read live.
With `--shots DIR --at REC:FRAME,...` the emulator's window is shot as side 0's record REC reaches FRAME.  Only data is written.

The attract's whole step 2 (docs/03 2.3 "The console's attract", remake EnbuDemo): `patch --step2` makes only the chooser return 2
(the exhibition and the demonstrations of game mode 10 in their order: index DAT_004ed9a0 0 .. 3), the rest as shipped; `demo`
records every frame of game modes 10 / 0x13 in the phases 0x14 / 0x16: the battle block, both fighters' channels, players and
words, their placement block (+0x4190: facing +0x4194, position +0x41e0; the arcade's +0x43d4 / +0x4420), the render context's
camera block (`*0x46da88` + 0xd00: the eye +0xc0, a frame behind the director), once per demonstration the MODE DATA pool's
records (`*0x4ee43c`: the console's a2/0531, the arcade's a2/0534) and the window every 60 phase frames; it saves every 30 s.
`patch --step2 --demos 56` puts another fighter's demonstration in place of the three (the table 0x4eeaf8): 56 is the Lizardman the
theatre's demonstrations show, whose kata cuts his tail off (docs/formats/a3-scene-package.md 3.3 "The tail comes off"); each frame
holds the weight words of P1's weapon file (`w`, the table command 4050 writes) and his costume and colour number k (+0x212e).
`demo-ref` reduces such a capture to what remake/tests/test_enbu_demo.gd compares (SC3_ENBU_CAPTURE): per demonstration run the
fighter, stage and length, per phase frame P1's place and facing, the eye, the record and its frame.

    python3 -I tools/console_capture.py patch IMAGE.iso --elf work/console_deluxe/ex/SLUS_212.16 --scene 0xa0 --fighters 14,56
    python3 -I tools/console_capture.py capture --out work/captures/console_a0_1.json [--shots DIR --at 0x11d2:204,...]
    python3 -I tools/console_capture.py summary work/captures/console_a0_1.json
    python3 -I tools/console_capture.py patch IMAGE.iso --elf work/console_deluxe/ex/SLUS_212.16 --step2
    python3 -I tools/console_capture.py patch IMAGE.iso --elf work/console_deluxe/ex/SLUS_212.16 --step2 --demos 56
    python3 -I tools/console_capture.py demo --out work/captures/console_enbu_2.json [--shots DIR] [--seconds 1500]
    python3 -I tools/console_capture.py demo-ref work/captures/console_enbu_2.json work/captures/console_enbu_2_ref.json
"""
from __future__ import annotations

import argparse
import collections
import json
import mmap
import os
import struct
import subprocess
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ELF_BASE = 0x100000
SECTOR = 0x800
# (address, the shipped word, the patched word or None for one built from the arguments)
CHOOSER = [(0x19a5a0, 0x3c02004f, 0x03e00008),   # FUN_0019a5a0: jr ra
           (0x19a5a4, 0x24040003, 0x24020002),   # its delay slot: v0 = 2 (the exhibition's step)
           (0x19a680, 0x14600005, 0x00000000)]   # FUN_0019a5b8: the DAT_004ed9a0 test (bne v1, zero) gone
SCENE_AT, FIGHTER0_AT, FIGHTER1_AT = 0x19c39c, 0x19c3ac, 0x19c3b4   # li a0, 0xa1 / li s3, 12 / li s2, 13 in FUN_0019c2f0
DEMO_TABLE, DEMO_TABLE_SHIPPED = 0x4eeaf8, 0x2223240c   # the attract's step 2 by its index: Kilik (the exhibition), 0x24, 0x23, 0x22 (bytes)
WEAPON_OBJECT, MODEL_FILE, MODEL_TABLE = 0x20d4, 0x50, 0x44    # fighter -> its weapon object -> the model file -> {count, word pointers}
SHIPPED = {SCENE_AT: 0x240400a1, FIGHTER0_AT: 0x2413000c, FIGHTER1_AT: 0x2412000d}

FIGHTERS = (0x4b2740, 0x4cfec0)
G, STAGE, SLOT, EVENT = 0x4ed6c0, 0x4ed640, 0x4ed888, 0x4eda40
PHASE_SCENE = 0x16
CHANNEL, PLAYERS, WORDS = 0x8, 0x620, 0x2100
READS = {'g': (G, 0x80), 'st': (STAGE, 0x10), 'slot': (SLOT, 2), 'ev': (EVENT, 0x80)}
FIGHTER_READS = {'c': (CHANNEL, 0x60), 'p': (PLAYERS, 0x160), 'd': (WORDS, 0x100)}
DEMO_MODE, EXHIBITION_MODE = 10, 0x13
DEMO_PHASE = 0x14
POOL_PTR, CTX_PTR, ATTRACT, PLACE = 0x4ee43c, 0x46da88, 0x4ed990, 0x4190
CTX_CAMERA, EYE, LENGTH = 0xd00, 0xc0, 0x30
RECORD, RECORD_IDS = 40, (0, 0xc, 0xd, 0x22, 0x23, 0x24)
DEMO_READS = {'g': (G, 0x80), 'st': (STAGE, 0x10), 'scene': (0x4ee000, 0x20), 'att': (ATTRACT, 0x20), 'att2': (0x4ee01c, 4),
              'pool': (POOL_PTR, 4), 'ctxp': (CTX_PTR, 4), 'views': (0x516a10, 0x80)}
DEMO_FIGHTER_READS = {'c': (CHANNEL, 0x60), 'p': (PLAYERS, 0x160), 'd': (WORDS, 0x100), 'pl': (PLACE, 0x60)}
SHOT_EVERY, SAVE_EVERY = 60, 30.0
VARIANT = 0x2e                            # in WORDS: +0x212e, the costume and colour number k (the arcade's +0x232e)


def patch_words(scene: int, fighter0: int, fighter1: int) -> list[tuple[int, int, int]]:
    """The words `patch` writes: (address, shipped word, new word)."""
    for v in (scene, fighter0, fighter1):
        if not 0 <= v < 0x8000:
            raise ValueError('immediate out of range: %#x' % v)
    return CHOOSER + [(SCENE_AT, SHIPPED[SCENE_AT], 0x24040000 | scene),
                      (FIGHTER0_AT, SHIPPED[FIGHTER0_AT], 0x24130000 | fighter0),
                      (FIGHTER1_AT, SHIPPED[FIGHTER1_AT], 0x24120000 | fighter1)]


def step2_words(demo: int = 0) -> list[tuple[int, int, int]]:
    """The words `patch --step2` writes: the chooser returns 2 and the rest is put back as shipped (the exhibition's index test
    and immediates an earlier `patch` changed); `demo`: that fighter's demonstration in place of all three."""
    test = CHOOSER[2]
    table = DEMO_TABLE_SHIPPED & 0xff | demo * 0x01010100 if demo else DEMO_TABLE_SHIPPED
    return CHOOSER[:2] + [(test[0], test[2], test[1]), (DEMO_TABLE, DEMO_TABLE_SHIPPED, table)] + [
        (a, SHIPPED[a], SHIPPED[a]) for a in (SCENE_AT, FIGHTER0_AT, FIGHTER1_AT)]


def weight_words(run: Any, fighter: int) -> list[int]:
    """The addresses of the weight words of `fighter`'s weapon file, a null entry 0, [] without a table; `run` runs a Batch."""
    from swing_capture import Batch

    def word(addr: int) -> int:
        b = Batch()
        b.add('w', addr, 4)
        r = run(b) if 0x100000 <= addr < 0x2000000 else None
        return struct.unpack('<I', r['w'])[0] if r else 0
    table = word(word(word(fighter + WEAPON_OBJECT) + MODEL_FILE) + MODEL_TABLE)
    count = word(table)
    return [word(table + 4 + 4 * i) for i in range(count)] if 0 < count <= 16 else []


def file_offset(elf: bytes, addr: int) -> int:
    """The ELF file offset of the loaded address `addr` (its PT_LOAD segments)."""
    phoff = struct.unpack_from('<I', elf, 0x1c)[0]
    phentsize, phnum = struct.unpack_from('<HH', elf, 0x2a)
    for i in range(phnum):
        typ, off, vaddr, _, filesz = struct.unpack_from('<5I', elf, phoff + i * phentsize)
        if typ == 1 and vaddr <= addr < vaddr + filesz:
            return off + addr - vaddr
    raise ValueError('address %#x is in no loaded segment' % addr)


def patch_image(image: str, elf: bytes, words: list[tuple[int, int, int]]) -> int:
    """Write `words` into the ELF inside the disc image; returns the ELF's offset in the image.  The image's words must be the
    shipped ones or an earlier patch's (the scene and fighter immediates keep their opcode, the demonstrations' table its first byte)."""
    with open(image, 'r+b') as f, mmap.mmap(f.fileno(), 0) as m:
        at = m.find(elf[:SECTOR])
        while at >= 0 and at % SECTOR:
            at = m.find(elf[:SECTOR], at + 1)
        if at < 0:
            raise ValueError('the ELF is not in the image')
        for addr, shipped, new in words:
            o = at + file_offset(elf, addr)
            cur = struct.unpack_from('<I', m, o)[0]
            if cur not in (shipped, new) and not (addr in SHIPPED and cur >> 16 == shipped >> 16) and not (
                    addr == DEMO_TABLE and cur & 0xff == shipped & 0xff):
                raise ValueError('unexpected word %#010x at %#x' % (cur, addr))
            struct.pack_into('<I', m, o, new)
        m.flush()
    return at


def decode(row: dict) -> dict:
    """One captured frame: the phase and its frame, the human side, the stage, and per side its record, record frame, clip,
    clip frame and length, fighter / resource id and the body / weapon draw words."""
    g = bytes.fromhex(row['g'])
    out: dict[str, Any] = {'phase': struct.unpack_from('<i', g, 0x28)[0], 'frame': struct.unpack_from('<i', g, 0x2c)[0],
           'human': struct.unpack_from('<b', g, 0x16)[0], 'stage': struct.unpack_from('<i', bytes.fromhex(row['st']), 8)[0],
           'slot': struct.unpack_from('<h', bytes.fromhex(row['slot']), 0)[0]}
    for k in (0, 1):
        c, p, d = (bytes.fromhex(row['%s%d' % (n, k)]) for n in 'cpd')
        out['side%d' % k] = {'record': struct.unpack_from('<H', c, 2)[0], 'record_frame': struct.unpack_from('<f', c, 8)[0],
                             'clip': struct.unpack_from('<H', p, 2)[0], 'clip_frame': struct.unpack_from('<f', p, 0x20)[0],
                             'clip_frames': struct.unpack_from('<f', p, 0x24)[0], 'id': struct.unpack_from('<h', d, 0x20)[0],
                             'resource': struct.unpack_from('<h', d, 0x22)[0], 'body': struct.unpack_from('<i', d, 0x34)[0],
                             'weapon': struct.unpack_from('<i', d, 0x38)[0]}
    return out


def summary(rows: list[dict]) -> list[str]:
    """The record / clip changes and draw-word changes per side, and the frames whose record frame is not the clip frame."""
    lines, last = [], {}
    frames = [decode(r) for r in rows]
    for fr in frames:
        for k in (0, 1):
            s = fr['side%d' % k]
            key = (s['record'], s['clip'], s['body'], s['weapon'])
            if last.get(k) != key:
                last[k] = key
                lines.append('frame %d side %d: record %#x clip %#x (%d frames) id %d resource %d body %d weapon %d' % (
                    fr['frame'], k, s['record'], s['clip'], s['clip_frames'], s['id'], s['resource'], s['body'], s['weapon']))
    off = [fr['frame'] for fr in frames if fr['frame'] > 0 for k in (0, 1)
           if abs(fr['side%d' % k]['record_frame'] - fr['side%d' % k]['clip_frame']) > 0.5]
    lines.append('stage %s, human side %s, last phase frame %d, record frame != clip frame on %d side-frames %s' % (
        sorted({fr['stage'] for fr in frames}), sorted({fr['human'] for fr in frames}), frames[-1]['frame'] if frames else -1,
        len(off), off[:5]))
    return lines


def capture(out: str, shots: str | None, at: set, seconds: float) -> int:
    from pine_dump import Pine
    from swing_capture import Batch
    from credit_capture import WINID_JS

    pine = None
    while pine is None:
        try:
            pine = Pine()
        except OSError:
            time.sleep(0.5)

    def read():
        b = Batch()
        for key, (addr, size) in READS.items():
            b.add(key, addr, size)
        for k, f in enumerate(FIGHTERS):
            for key, (off, size) in FIGHTER_READS.items():
                b.add('%s%d' % (key, k), f + off, size)
        try:
            return b.run(pine)
        except RuntimeError:            # the emulator not running a game yet
            return None

    def phase(r):
        return struct.unpack_from('<i', r['g'], 0x28)[0] if r else -1

    window = 0
    if shots:
        os.makedirs(shots, exist_ok=True)
        window = int(subprocess.run(['osascript', '-l', 'JavaScript', '-e', WINID_JS, 'PCSX2'], capture_output=True, text=True,
                                    check=False).stdout.strip() or 0)
    while phase(read()) in (PHASE_SCENE, -1):     # start with a scene from its first frame
        time.sleep(0.05)
    rows, last, started, t0 = [], None, False, time.time()
    while time.time() - t0 < seconds:
        r = read()
        if r is None:
            continue
        if phase(r) == PHASE_SCENE:
            started = True
        elif started:
            break
        tick = (r['c0'][4:8], r['c1'][4:8], r['g'][0x2c:0x30])
        if started and tick != last:
            last = tick
            rows.append({k: v.hex() for k, v in r.items()} | {'t': round(time.time() - t0, 4)})
            rec, fr = struct.unpack_from('<H', r['c0'], 2)[0], int(struct.unpack_from('<f', r['c0'], 8)[0])
            if shots and window and (rec, fr) in at:
                subprocess.Popen(['screencapture', '-x', '-o', '-l', str(window), os.path.join(shots, 's_%x_%03d.png' % (rec, fr))])
        time.sleep(0.002)
    with open(out, 'w') as f:
        json.dump(rows, f)
    return len(rows)


def demo_record(raw: bytes) -> dict:
    """A MODE DATA record (remake EnbuDemo.record): length, stage, BGM, the demonstration flag, mode 10's place and facing."""
    length, stage, bgm, has = struct.unpack_from('<4i', raw, 0)
    x, z, facing = struct.unpack_from('<3f', raw, 0x10)
    return {'length': length, 'stage': stage, 'bgm': bgm, 'has': has, 'place': [x, z], 'facing': facing}


def demo_reference(cap: dict) -> dict:
    """The demonstration runs of a `demo` capture: {'runs': [{id, k, words, stage, length, frames: [[phase frame, x, y, z, facing, eye x,
    eye y, eye z, record, record frame]]}], 'records': {id: demo_record}} (the pool's records, every capture's the same).  A run
    ends where the phase, the mode or the fighter changes or the phase frame goes back; its stage and length, the costume and
    colour number k and the weight words of the weapon file (`words`, 0 for a null entry, [] without a table) are its rows' most
    common."""
    runs, cur = [], None
    for r in cap['rows']:
        g = bytes.fromhex(r['g'])
        mode = struct.unpack_from('<h', g, 0x1e)[0]
        ph, pf = struct.unpack_from('<ii', g, 0x28)
        if mode != DEMO_MODE or ph != DEMO_PHASE:
            cur = None
            continue
        d, pl, c = (bytes.fromhex(r[k]) for k in ('d0', 'pl0', 'c0'))
        fid = struct.unpack_from('<h', d, 0x20)[0]
        if cur is None or fid != cur['id'] or pf < cur['frames'][-1][0]:     # a new run: the id changes or the frame goes back
            cur = {'id': fid, 'k': collections.Counter(), 'words': collections.Counter(), 'stage': collections.Counter(),
                   'length': collections.Counter(), 'frames': []}
            runs.append(cur)
        cur['stage'][struct.unpack_from('<i', bytes.fromhex(r['st']), 8)[0]] += 1
        cur['length'][struct.unpack_from('<i', g, LENGTH)[0]] += 1
        cur['k'][struct.unpack_from('<h', d, VARIANT)[0]] += 1
        own = {int(k[1:]): struct.unpack('<f', bytes.fromhex(v))[0] for k, v in r.items() if k[0] == 'w' and k[1:].isdigit()}
        cur['words'][tuple(own.get(i, 0.0) for i in range(max(own, default=-1) + 1))] += 1
        eye = struct.unpack_from('<3f', bytes.fromhex(r['ctx']), EYE) if 'ctx' in r else (0.0, 0.0, 0.0)
        cur['frames'].append([pf, *struct.unpack_from('<3f', pl, 0x50), struct.unpack_from('<f', pl, 4)[0], *eye,
                              struct.unpack_from('<H', c, 2)[0], struct.unpack_from('<f', c, 8)[0]])
    for run in runs:                    # a run's first read may hold the frame before's words: each run's most common
        for key in ('k', 'words', 'stage', 'length'):
            run[key] = run[key].most_common(1)[0][0]
        run['words'] = list(run['words'])
    records = {}
    for rec in cap.get('records', []):
        for k, v in rec.get('raw', {}).items():
            if k.startswith('r') and len(v) == 2 * RECORD:
                records[int(k[1:], 16)] = demo_record(bytes.fromhex(v))
    return {'runs': runs, 'records': records}


def demo_capture(out: str, shots: str | None, seconds: float) -> int:
    """`demo`: the step 2's frames of modes 10 / 0x13 (see the module's text); returns the rows written."""
    from pine_dump import Pine
    from swing_capture import Batch
    from credit_capture import WINID_JS

    pine = None
    while pine is None:
        try:
            pine = Pine()
        except OSError:
            time.sleep(0.5)
    window = 0
    if shots:
        os.makedirs(shots, exist_ok=True)
        window = int(subprocess.run(['osascript', '-l', 'JavaScript', '-e', WINID_JS, 'PCSX2'], capture_output=True, text=True,
                                    check=False).stdout.strip() or 0)

    def run(b):
        try:
            return b.run(pine)
        except RuntimeError:            # the emulator not running a game yet
            return None

    def read(ctx):
        b = Batch()
        for key, (addr, size) in DEMO_READS.items():
            b.add(key, addr, size)
        for i, addr in enumerate(weights):
            if addr:
                b.add('w%d' % i, addr, 4)
        for k, f in enumerate(FIGHTERS):
            for key, (off, size) in DEMO_FIGHTER_READS.items():
                b.add('%s%d' % (key, k), f + off, size)
        if ctx:
            b.add('ctx', ctx + CTX_CAMERA, 0x200)
        return run(b)

    def save():
        with open(out + '.tmp', 'w') as f:
            json.dump({'rows': rows, 'records': records}, f)
        os.replace(out + '.tmp', out)

    rows, records, shot_at, t0, saved, last, ctx, key = [], [], set(), time.time(), time.time(), None, 0, None
    weights: list[int] = []
    while time.time() - t0 < seconds:
        r = read(ctx)
        if r is None:
            time.sleep(0.2)
            continue
        ctx = struct.unpack_from('<I', r['ctxp'], 0)[0] & 0x1ffffff
        g = r['g']
        mode = struct.unpack_from('<h', g, 0x1e)[0]
        ph, pf = struct.unpack_from('<ii', g, 0x28)
        fid, k = struct.unpack_from('<h', r['d0'], 0x20)[0], struct.unpack_from('<h', r['d0'], VARIANT)[0]
        if mode in (DEMO_MODE, EXHIBITION_MODE):
            step = (mode, fid, struct.unpack_from('<I', r['att'], 0x10)[0])
            if ph in (DEMO_PHASE, PHASE_SCENE) and step != key and pf >= 2:
                key = step                              # the pool's records once per step, filled by then
                weights = weight_words(run, FIGHTERS[0])
                ptr = struct.unpack_from('<I', r['pool'], 0)[0]
                b = Batch()
                for i in sorted(set(RECORD_IDS) | {fid}) if ptr else []:
                    b.add('r%02x' % i, ptr + i * RECORD, RECORD)
                pr = run(b) if ptr else None
                records.append({'t': round(time.time() - t0, 3), 'mode': mode, 'id': fid, 'frame': pf, 'ptr': ptr,
                                'raw': {k: v.hex() for k, v in (pr or {}).items()}})
            tick = (r['c0'][4:12], g[0x28:0x30])
            if tick != last:
                last = tick
                rows.append({k: v.hex() for k, v in r.items()} | {'t': round(time.time() - t0, 4)})
                if shots and window and ph in (DEMO_PHASE, PHASE_SCENE) and pf % SHOT_EVERY == 0 and (mode, fid, k, pf) not in shot_at:
                    shot_at.add((mode, fid, k, pf))
                    subprocess.Popen(['screencapture', '-x', '-o', '-l', str(window),
                                      os.path.join(shots, 'm%x_id%d_k%d_%d_ph%x_%04d.png' % (mode, fid, k, len(records), ph, pf))])
        if time.time() - saved > SAVE_EVERY:
            save()
            saved = time.time()
        time.sleep(0.002)
    save()
    return len(rows)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('patch')
    p.add_argument('image')
    p.add_argument('--elf', required=True)
    p.add_argument('--scene', type=lambda x: int(x, 0))
    p.add_argument('--fighters')
    p.add_argument('--step2', action='store_true')
    p.add_argument('--demos', type=lambda x: int(x, 0), default=0, help="with --step2: this fighter's demonstration, thrice")
    c = sub.add_parser('capture')
    c.add_argument('--out', required=True)
    c.add_argument('--shots')
    c.add_argument('--at', default='')
    c.add_argument('--seconds', type=float, default=240.0)
    s = sub.add_parser('summary')
    s.add_argument('capture')
    d = sub.add_parser('demo')
    d.add_argument('--out', required=True)
    d.add_argument('--shots')
    d.add_argument('--seconds', type=float, default=1500.0)
    r = sub.add_parser('demo-ref')
    r.add_argument('capture')
    r.add_argument('out')
    a = ap.parse_args(argv)
    if a.cmd == 'patch':
        if a.step2:
            words = step2_words(a.demos)
        elif a.scene is None or not a.fighters:
            ap.error('patch needs --scene and --fighters, or --step2')
        else:
            words = patch_words(a.scene, *(int(x, 0) for x in a.fighters.split(',')))
        with open(a.elf, 'rb') as f:
            elf = f.read()
        print('ELF at %#x in the image, %d words written' % (patch_image(a.image, elf, words), len(words)))
    elif a.cmd == 'demo':
        print('frames', demo_capture(a.out, a.shots, a.seconds))
    elif a.cmd == 'demo-ref':
        with open(a.capture) as f:
            ref = demo_reference(json.load(f))
        with open(a.out, 'w') as f:
            json.dump(ref, f)
        print('runs', [(hex(x['id']), len(x['frames'])) for x in ref['runs']], 'records', sorted(ref['records']))
    elif a.cmd == 'capture':
        at = {(int(r, 0), int(fr)) for r, fr in (x.split(':') for x in a.at.split(',') if x)}
        print('frames', capture(a.out, a.shots, at, a.seconds))
    else:
        with open(a.capture) as f:
            print('\n'.join(summary(json.load(f))))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
