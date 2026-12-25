#!/usr/bin/env python3
"""Ground-truth capture of the character select's rules (docs/04-content-tables.md 2.2.2) from a running PCSX2x6 (B03) via PINE
(tools/pine_dump.py), for remake/tests/test_select_capture.gd: the select's main task (vtable 0x4b48d8, update
sc3_charselect_main 0x261900), its 30 cells (each its variant bytes +0x110 / +0x111, face +0x10a, state +0x169 and pulse clock
+0x2c), both cursors, the RANDOM cell's rolls, the timer and both fighters' select words, once per game frame.

`capture` joins from the attract on free play, takes the mode select's `--entry` and runs its script on the select:

* `standard`: player 1 alone first (the computer's side has no pick), then player 2 joins (FUN_00261418: a versus select) and
  both walk the grid: onto one cell, the variants stepped there from both sides, off and back, a seeded random walk of
  `--walk` seconds, the RANDOM cell with the other side brought onto the rolled fighter's cell, then the confirms in `--end`:
  `shared` (player 1 confirms first, player 2 comes onto its cell and steps there) or `random` (player 1 confirms a roll);
* `training` / `legend`: the player picks, then the second pick from the same pad.  With `--join first|second|stage` the other
  player joins meanwhile (FUN_00261418: a versus select): in the first pick, once the second has begun, or in the training's stage
  select; then both walk a little and confirm.

`--player 2` joins and plays on the second pad (the training's and the Legend mode's human is then side 1).  `windows` of a
frame holds the mode window's, the prompt window's and the Legend panel's x and y (None without the window).

The timer is set back to 40 seconds below 12 while the walk lasts.  Every frame is read after its update has settled (two equal
reads); a frame whose counter moved between the reads is left out.  Pads: one write of the device block's words, so a press can
fall between two reads of the game and get lost; `pads` keeps what was written when, the test takes the transitions.

    python3 -I tools/select_capture.py capture --entry standard --out work/captures/select_versus1.json [--walk 60] [--end shared|random] [--player 2] [--join first|second|stage] [--shot FILE.png]
    python3 -I tools/select_capture.py summary work/captures/select_versus1.json
"""
from __future__ import annotations

import argparse
import collections
import json
import logging
import os
import random
import struct
import subprocess
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402
import results_capture as R  # noqa: E402

log = logging.getLogger('select_capture')

VT_SELECT = 0x4b48d8
PAD_VARIANT, PAD_BACK = 0x40, 0x4
DIRS = (L.PAD_LEFT, L.PAD_UP, L.PAD_RIGHT, L.PAD_DOWN)      # the neighbour table's order (B03 0x4d2bc8: Roster.GRID_NEIGHBOURS)
NEIGHBOURS = 0x4d2bc8                  # 30 rows of 4 cells; FUN_0026a5f0 / 5f8.. read it through DAT_00455490
CELLS, TASK = 30, 0x190
RANDOM_CODE = 0xf0
# the main task: name -> (offset, struct format)
MAIN = {
    'ready': (0x50, 'B'), 'states': (0x52, '2B'), 'weapons': (0x5a, '2b'), 'state': (0x56, 'B'), 'control': (0x5e, '2B'), 'frames': (0xc4, 'i'),
    'roulette': (0x110, '2H'), 'roll': (0x114, '2B'), 'roll_k': (0x116, '2B'), 'roll_state': (0x118, '2B'),
}
M_SELECT, M_CURSORS, M_PANEL = 0x90, 0xa4, 0xbc   # (the Legend panel's task)
S_CELLS, S_TIMER = 0x1af108, 0x1af27c
S_WINDOWS = 0x1af270                   # the mode window, the prompt window
W_PLACE, PANEL_PLACE = 0x68, 0x5c      # x, y (floats) in a window's frame task and in the Legend panel's (FUN_002698f8)
CELL = {'code': (0x164, 'H'), 'count': (0x166, 'h'), 'k': (0x110, '2B'), 'high': (0x10c, '2B'), 'face': (0x10a, 'B'), 'state': (0x169, 'B'), 'clock': (0x2c, 'f'),
        'shown': (0x16c, 'B')}
CELL_FROM, CELL_TO = 0x100, 0x170
C_COPY = 0x104                         # a shared cell's SUBFACE copy (its own task): its clock +0x2c and face +0x10a
SHARED = (3, 4)                        # the cell states that have one
CURSOR = {'cell': (0x132, 'B'), 'was': (0x133, 'B'), 'shown': (0x11b, 'B'), 'clock': (0x2c, 'f')}
TIMER = (0x60, '3i')                   # seconds, frames, running
FIGHTER_PTRS = 0x41ad10
FIGHTER = {'side': (0x22c0, 'b'), 'cpu': (0x22c6, 'B'), 'id': (0x2320, 'h'), 'res': (0x2322, 'h'), 'k': (0x232e, 'h'), 'on': (0x2340, 'i'), 'w': (0x235a, 'h'), 'pick_w': (0x235c, 'h'), 'set_w': (0x236c, 'h'), 'slot_w': (0x236e, 'h'),
           'code': (0x235e, 'H'), 'variant': (0x2360, 'h'), 'model': (0x5350, 'i')}
WORDS = {'mode': (0x41971e, 'h'), 'human': (0x419716, 'b'), 'holder': (0x419718, 'b'), 'pause': (0x419754, 'i')}
PHASE, FIGHT = 0x419728, 2             # the battle's phase
SETTLE = 0.0015                        # s after a frame's counter moved, before its first read
TIMER_LOW, TIMER_FULL = 12, 40
CHOOSING, CONFIRM_TRIES = (0, 2), 6    # the side states before a confirm
MODE_VERSUS = 0xd
LATE, ARRIVED = 0.5, 0.3               # s: the longest wait for a press to act; a cursor that stays put this long has arrived


def field(raw: bytes, spec: tuple, base: int = 0) -> Any:
    v: tuple = struct.unpack_from('<' + spec[1], raw, spec[0] - base)
    return list(v) if len(v) > 1 else v[0]


def decode(raw: dict) -> dict[str, Any]:
    """A frame's reads -> its record; cells as [code, count, k, high, face, state, clock, shown] (None in a hole)."""
    out: dict[str, Any] = {n: field(raw['main'], s) for n, s in MAIN.items()}
    out['cells'] = [None if c is None else [field(c[1], CELL[n], CELL_FROM) if n != 'clock' else L.f32(c[0]) for n in CELL] for c in raw['cells']]
    out['cursors'] = [None if c is None else {n: field(c, s) for n, s in CURSOR.items()} for c in raw['cursors']]
    out['timer'] = field(raw['timer'], TIMER)
    out['fighters'] = raw['fighters']
    out.update(raw['words'])
    return out


def summary(frames: list, pads: list) -> list:
    """A line where the sides' states, cells or variants change."""
    out, last = [], None
    for f in frames:
        c = f['cursors']
        key = (f['mode'], f['state'], tuple(f['states']), tuple(f['control']), tuple(x['cell'] if x else None for x in c), tuple(x['variant'] for x in f['fighters']),
               tuple(f['roll']), tuple(f['roll_k']))
        if key != last:
            at = [x['cell'] if x else 0 for x in c]
            shared = [f['cells'][a][4:7] if f['cells'][a] else None for a in at]
            out.append('%d mode %x state %d sides %s control %s cells %s variants %s rolls %s %s shown %s timer %s' % (
                f['frame'], key[0], key[1], key[2], key[3], key[4], key[5], [hex(x) for x in f['roll']], f['roll_k'], shared, f['timer']))
            last = key
    n = [b['frame'] - a['frame'] for a, b in zip(frames, frames[1:])]
    out.append('%d frames, %d pairs in a row, %d pad writes' % (len(frames), sum(x == 1 for x in n), len(pads)))
    return out


class Driver(R.Driver):
    ENTRIES = {'legend': L.MENU_LEGEND, 'standard': L.MENU_STANDARD, 'training': L.MENU_TRAINING}

    def __init__(self, pine):
        super().__init__(pine)
        self.frames: list = []
        self.pads: list = []
        self.bout: list = []
        self.main = 0
        self.last = -1
        self.keep_time = False
        self.shot = ''
        self.join_at = ''                                # where the other player joins (`second`)
        self.table = b''                                 # read once the game is loaded (`join`)

    # ---- the reads

    def _read(self) -> tuple[int, dict] | None:
        from swing_capture import Batch
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('main', self.main, TASK)
        b.add('ptrs', FIGHTER_PTRS, 8)
        for n, (a, f) in WORDS.items():
            b.add(n, a, struct.calcsize(f))
        r = b.run(self.p)
        if L.u32(r['main'], L.T_VTABLE) != VT_SELECT or struct.unpack_from('<H', r['main'], L.T_FLAGS)[0] == L.FREE:
            return None
        sel = L.u32(r['main'], M_SELECT)
        if not 0x100000 <= sel < 0x2000000:
            return None
        cursors = struct.unpack_from('<2I', r['main'], M_CURSORS)
        fighters = struct.unpack('<2I', r['ptrs'])
        b = Batch()
        b.add('cells', sel + S_CELLS, CELLS * 4)
        b.add('timer', sel + S_TIMER, 4)
        b.add('windows', sel + S_WINDOWS, 8)
        p = b.run(self.p)
        cells = struct.unpack('<%dI' % CELLS, p['cells'])
        timer = L.u32(p['timer'])
        b = Batch()
        for i, c in enumerate(cells):
            if c:
                b.add('t%d' % i, c + CELL['clock'][0], 4)
                b.add('c%d' % i, c + CELL_FROM, CELL_TO - CELL_FROM)
        for i, c in enumerate(cursors):
            if c:
                b.add('u%d' % i, c, TASK)
        if timer:
            b.add('timer', timer, 0x70)
        panel = L.u32(r['main'], M_PANEL)
        windows = [w + W_PLACE if w else 0 for w in struct.unpack('<2I', p['windows'])] + [panel + PANEL_PLACE if panel else 0]
        for i, w in enumerate(windows):
            if w:
                b.add('w%d' % i, w, 8)
        for i, f in enumerate(fighters):
            for n, (o, s) in FIGHTER.items():
                b.add('f%d%s' % (i, n), f + o, struct.calcsize(s))
        b.add('fr2', L.FRAMES, 4)
        q = b.run(self.p)
        if L.u32(q['fr2']) != L.u32(r['fr']):
            return None
        copy = None
        shared = next((i for i, c in enumerate(cells) if c and field(q['c%d' % i], CELL['state'], CELL_FROM) in SHARED), -1)
        if shared >= 0 and L.u32(q['c%d' % shared], C_COPY - CELL_FROM):
            t = L.u32(q['c%d' % shared], C_COPY - CELL_FROM)
            b = Batch()
            b.add('t', t + CELL['clock'][0], 4)
            b.add('f', t + CELL['face'][0], 1)
            b.add('fr3', L.FRAMES, 4)
            c = b.run(self.p)
            if L.u32(c['fr3']) == L.u32(r['fr']):
                copy = [shared, L.f32(c['t']), c['f'][0]]
        raw = {'main': r['main'], 'timer': q.get('timer', bytes(0x70)),
               'cells': [(q['t%d' % i], q['c%d' % i]) if c else None for i, c in enumerate(cells)],
               'cursors': [q['u%d' % i] if c else None for i, c in enumerate(cursors)],
               'fighters': [{n: struct.unpack('<' + s, q['f%d%s' % (i, n)])[0] for n, (_, s) in FIGHTER.items()} for i in range(2)],
               'words': {n: struct.unpack('<' + f, r[n])[0] for n, (_, f) in WORDS.items()}}
        places = [list(struct.unpack('<2f', q['w%d' % i])) if w else None for i, w in enumerate(windows)]
        return L.u32(r['fr']), dict(decode(raw), timer_at=timer, copy=copy, windows=places)

    def sample(self, part: str, with_run: bool = False) -> dict[str, Any] | None:   # noqa: ARG002 (the base's signature)
        """The next frame's record once two reads of it agree (None outside the select, in a frame that moved on)."""
        fr = L.u32(self.read(L.FRAMES, 4))
        if fr == self.last:
            return None
        if self.main == 0:
            self.main = next(iter(self.scan({VT_SELECT: 'main'})), 0)
            if self.main == 0:
                return None
        time.sleep(SETTLE)
        a = self._read()
        for _ in range(4):
            b = self._read()
            if a is None or b is None or a[0] != b[0]:
                a = None
                break
            if a[1] == b[1]:
                break
            a = b
        else:
            a = None
        self.last = fr
        if a is None:
            if L.u32(self.read(self.main + L.T_VTABLE, 4)) != VT_SELECT:
                self.main = 0
            return None
        s: dict[str, Any] = dict(a[1], frame=a[0], part=part)
        self.last = a[0]
        if self.keep_time and s['timer'][2] and s['timer'][0] < TIMER_LOW and s['timer_at']:
            self._write([(s['timer_at'] + 0x60, TIMER_FULL)])
            s['timer_set'] = True
        self.frames.append(s)
        return s

    def battle(self, seconds: float) -> None:
        """The fighters' words from the select's end into the bout (`bout`: a record at each change), Start-free: a versus select
        goes on to its stage select, which the picking side's A takes."""
        from swing_capture import Batch
        t0, last, press = time.time(), None, 0.0
        while time.time() - t0 < seconds:
            b = Batch()
            b.add('fr', L.FRAMES, 4)
            b.add('scene', L.SCENE, 4)
            b.add('phase', PHASE, 4)
            b.add('ptrs', FIGHTER_PTRS, 8)
            r = b.run(self.p)
            ptrs = struct.unpack('<2I', r['ptrs'])
            b = Batch()
            for i, f in enumerate(ptrs):
                for n, (o, s) in FIGHTER.items():
                    b.add('f%d%s' % (i, n), f + o, struct.calcsize(s))
            q = b.run(self.p)
            s = {'scene': L.u32(r['scene']), 'phase': struct.unpack('<i', r['phase'])[0],
                 'fighters': [{n: struct.unpack('<' + t, q['f%d%s' % (i, n)])[0] for n, (_, t) in FIGHTER.items()} for i in range(2)]}
            if s != last:
                self.bout.append(dict(s, frame=L.u32(r['fr'])))
                last = s
            if s['scene'] == L.SCENE_BATTLE and s['phase'] == FIGHT:
                return
            if time.time() - press > 1.5:
                press = time.time()
                self.pads_of(L.PAD_A, L.PAD_A)
                time.sleep(0.017)
                self.pads_of(0, 0)
            time.sleep(0.004)

    # ---- the pads

    def pads_of(self, one: int, two: int) -> None:
        self._write([(L.PAD1 + L.PAD_STRIDE * i + o, bits) for i, bits in enumerate((one, two)) for o in L.PAD_WORDS])
        if one or two:
            self.pads.append([L.u32(self.read(L.FRAMES, 4)), one, two])

    def pad(self, bits):
        self.pads_of(*self.one(bits))

    def one(self, bits: int) -> tuple[int, int]:
        """`bits` on the player's pad."""
        return (0, bits) if self.player else (bits, 0)

    def confirm(self, side: int, who: tuple, part: str) -> None:
        """A on the pads of `who` until side `side` has chosen: a press between two of the game's reads is lost."""
        for _ in range(CONFIRM_TRIES):
            self.press(L.PAD_A * who[0], L.PAD_A * who[1], part, LATE)
            if self.now()['states'][side] not in CHOOSING:
                return
        log.warning('side %d did not confirm', side)

    def watch(self, seconds: float, part: str) -> None:
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.sample(part)
            self.free()

    def press(self, one: int, two: int, part: str, gap: float = 0.12) -> None:
        """One write, a frame long, and the frames after it."""
        self.pads_of(one, two)
        self.watch(0.017, part)
        self.pads_of(0, 0)
        self.watch(gap, part)

    def now(self) -> dict[str, Any]:
        return self.frames[-1]

    def route(self, a: int, b: int) -> list:
        """The pads from cell `a` to `b` along the game's neighbour table."""
        prev: dict[int, tuple] = {a: (a, 0)}
        q = collections.deque([a])
        while q and b not in prev:
            c = q.popleft()
            for d, bits in enumerate(DIRS):
                n = self.table[c * 4 + d]
                if n < CELLS and n not in prev and self.now()['cells'][n] is not None:
                    prev[n] = (c, bits)
                    q.append(n)
        if b not in prev:
            return []
        out = []
        while b != a:
            b, bits = prev[b]
            out.append(bits)
        return out[::-1]

    def go(self, side: int, cell: int, part: str) -> bool:
        """Side `side`'s cursor onto `cell`, a step at a time as the captured cursor moves (a press can act some frames late)."""
        return self.steps(side, cell, part, (1, 0) if side == 0 else (0, 1))

    def steps(self, side: int, cell: int, part: str, who: tuple) -> bool:
        """`go` on the pads of `who` (1 for each pad that presses)."""
        for _ in range(60):
            at = self.now()['cursors'][side]['cell']
            if at == cell:
                self.watch(ARRIVED, part)
                if self.now()['cursors'][side]['cell'] == cell:
                    return True
                continue
            way = self.route(at, cell)
            if not way:
                return False
            self.press(way[0] * who[0], way[0] * who[1], part, 0.05)
            t0 = time.time()
            while time.time() - t0 < LATE and self.now()['cursors'][side]['cell'] == at:
                self.watch(0.02, part)
        return False

    def cell_of(self, code: int) -> int:
        return next(i for i, c in enumerate(self.now()['cells']) if c is not None and c[0] == code)

    # ---- the scripts

    def shoot(self, path: str) -> None:
        """The emulator window's picture."""
        from credit_capture import WINDOW_OWNER, WINID_JS
        found = subprocess.run(['osascript', '-l', 'JavaScript', '-e', WINID_JS, WINDOW_OWNER], capture_output=True, text=True, check=False)
        subprocess.run(['screencapture', '-x', '-o', '-l', found.stdout.strip() or '0', path], check=False)

    def join(self, entry: str) -> None:
        log.info('mode select %s', self.until_scene(L.SCENE_MODES, L.PAD_START, 300, 'join'))
        self.hold(0, 1.0, 'mode')
        if not self.to_entry(self.ENTRIES[entry]):
            raise SystemExit('the mode select\'s cursor did not reach %s' % entry)
        self.hold(0, 0.6, 'mode')
        log.info('select %s', self.until_scene(L.SCENE_SELECT, L.PAD_A, 30, 'mode'))
        self.table = self.read(NEIGHBOURS, CELLS * 4)
        t0 = time.time()
        self.frames, self.pads = [], []
        while time.time() - t0 < 30 and not (self.frames and self.now()['state'] == 3 and self.now()['frames'] > 40):
            self.sample('start')
            self.free()

    def walk(self, seconds: float, part: str, rng: random.Random) -> None:
        """Random presses of both sides, most of them near each other: moves, variant steps, both pads in one write too."""
        t0 = time.time()
        while time.time() - t0 < seconds:
            c = [x['cell'] for x in self.now()['cursors']]
            r = rng.random()
            if r < 0.12 and c[0] != c[1]:
                s = rng.randrange(2)
                self.go(s, c[1 - s], part)
                continue
            bits = [0, 0]
            for s in range(2):
                q = rng.random()
                if q < 0.35:
                    bits[s] = rng.choice(DIRS)
                elif q < 0.6:
                    bits[s] = PAD_VARIANT
                elif q < 0.75:
                    bits[s] = PAD_BACK
            if any(bits):
                self.press(bits[0], bits[1], part, rng.choice((0.05, 0.09, 0.15)))

    def versus(self, walk: float, end: str, seed: int) -> None:
        for bits in (L.PAD_RIGHT, PAD_VARIANT, PAD_VARIANT, L.PAD_RIGHT, L.PAD_LEFT, PAD_BACK):
            self.press(bits, 0, 'solo')
        t0 = time.time()
        while time.time() - t0 < 20 and self.now()['mode'] != MODE_VERSUS:
            self.press(0, L.PAD_START, 'join2', 0.5)
        log.info('versus select: mode %x', self.now()['mode'])
        self.keep_time = True
        self.watch(1.5, 'join2')
        for side in (1, 0):                                  # onto the other's cell, the variants stepped from both sides, off and back
            self.go(side, self.now()['cursors'][1 - side]['cell'], 'meet')
            for bits in (PAD_VARIANT, PAD_VARIANT, PAD_BACK, PAD_BACK, PAD_BACK):
                self.press(bits, 0, 'meet')
                self.press(0, bits, 'meet')
                self.press(bits, bits, 'meet')
            self.watch(2.5, 'pulse')
            for bits in (L.PAD_RIGHT, L.PAD_LEFT):
                self.press(bits if side == 0 else 0, bits if side == 1 else 0, 'leave', 0.3)
        self.walk(walk, 'walk', random.Random(seed))
        for side in (0, 1):                                  # the RANDOM cell's roll, the other side brought onto its fighter
            self.go(1 - side, self.cell_of(0x24), 'random')
            self.go(side, self.cell_of(RANDOM_CODE), 'random')
            self.watch(0.5, 'random')
            f = self.now()
            log.info('roll of side %d: 0x%x variant %d', side, f['roll'][side], f['roll_k'][side])
            self.go(1 - side, self.cell_of(f['roll'][side]), 'random')
            for _ in range(8):
                self.press(PAD_VARIANT if side == 1 else 0, PAD_VARIANT if side == 0 else 0, 'random')
            for bits in (L.PAD_UP, L.PAD_DOWN):              # off the cell and back: another roll
                self.press(bits if side == 0 else 0, bits if side == 1 else 0, 'random', 0.3)
        self.go(0, self.cell_of(RANDOM_CODE if end == 'random' else 1), 'end')
        self.watch(0.5, 'end')
        self.confirm(0, (1, 0), 'end')
        self.watch(0.5, 'end')
        f = self.now()
        target = self.cell_of(f['roll'][0]) if end == 'random' else f['cursors'][0]['cell']
        self.go(1, target, 'end')
        for bits in (PAD_VARIANT,) * 7 + (PAD_BACK,) * 7:
            self.press(0, bits, 'end')
        for bits in (L.PAD_RIGHT, L.PAD_LEFT):
            self.press(0, bits, 'end', 0.3)
        self.confirm(1, (0, 1), 'end')
        self.keep_time = False
        self.watch(4.0, 'end')

    def second(self) -> None:
        """Training's and the Legend mode's two picks from one pad."""
        own, other, who = self.player, 1 - self.player, self.one(1)
        self.keep_time = True
        for bits in (L.PAD_RIGHT, PAD_VARIANT, PAD_VARIANT, L.PAD_RIGHT, L.PAD_LEFT):
            self.press(*self.one(bits), 'first')
        if self.shot:
            self.watch(1.0, 'first')
            self.shoot(self.shot)
        if self.join_at == 'first':
            self.joined(own)
            return
        self.confirm(own, who, 'first')
        self.watch(1.5, 'first')
        for bits in (PAD_VARIANT, PAD_VARIANT, L.PAD_RIGHT, PAD_VARIANT, L.PAD_LEFT, L.PAD_LEFT, PAD_BACK, L.PAD_RIGHT):
            self.press(*self.one(bits), 'second', 0.2)
        if self.join_at == 'second':
            self.joined(own)
            return
        first = self.now()['cursors'][own]['cell']
        self.steps(other, first, 'second', who)          # the computer's side on the player's pad
        for bits in (PAD_VARIANT,) * 7:
            self.press(*self.one(bits), 'second')
        self.confirm(other, who, 'second')
        self.keep_time = False
        self.watch(4.0, 'second')
        if self.join_at == 'stage':
            log.info('stage select: state %d', self.now()['state'])
            self.joined(own)

    def joined(self, own: int) -> None:
        """The other player's Start until the select is a versus one, then moves, variants and the confirms of both."""
        other = 1 - own
        start = (0, L.PAD_START) if other else (L.PAD_START, 0)
        t0 = time.time()
        while time.time() - t0 < 20 and self.now()['mode'] != MODE_VERSUS:
            self.press(*start, 'join2', 0.5)
        log.info('versus select: mode %x', self.now()['mode'])
        self.watch(2.0, 'join2')
        for bits in (PAD_VARIANT, L.PAD_RIGHT, PAD_VARIANT, PAD_VARIANT, L.PAD_LEFT, PAD_BACK, L.PAD_DOWN):
            self.press(bits, 0, 'versus', 0.2)
            self.press(0, bits, 'versus', 0.2)
        self.go(other, self.now()['cursors'][own]['cell'], 'versus')
        for bits in (PAD_VARIANT, PAD_VARIANT, PAD_BACK):
            self.press(bits, 0, 'versus')
            self.press(0, bits, 'versus')
        for side in (other, own):
            self.confirm(side, (1 - side, side), 'versus')
            self.watch(0.5, 'versus')
        self.keep_time = False
        self.watch(4.0, 'versus')


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--entry', choices=sorted(Driver.ENTRIES), default='standard')
    c.add_argument('--walk', type=float, default=60.0, help='seconds of the random walk (versus)')
    c.add_argument('--end', choices=('shared', 'random'), default='shared', help='the confirms at the end (versus)')
    c.add_argument('--seed', type=int, default=1)
    c.add_argument('--player', type=int, choices=(1, 2), default=1, help='the player that joins (training, legend)')
    c.add_argument('--join', choices=('first', 'second', 'stage'), default='', help='where the other player joins (training, legend)')
    c.add_argument('--shot', default='', help='a window shot of the first pick (training, legend)')
    c.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('file')
    a = ap.parse_args(argv[1:])
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.file, encoding='utf-8') as f:
            d = json.load(f)
        print('\n'.join(summary(d['frames'], d['pads'])))
        return 0
    from intro_capture import connect
    p = connect()
    if p is None:
        log.error('no PINE')
        return 1
    d = Driver(p)
    d.player, d.shot, d.join_at = a.player - 1, a.shot, a.join
    try:
        d.join(a.entry)
        if a.entry == 'standard':
            d.versus(a.walk, a.end, a.seed)
        else:
            d.second()
        d.battle(60.0)
    finally:
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        with open(a.out, 'w', encoding='utf-8') as f:
            json.dump({'about': 'select_capture', 'entry': a.entry, 'player': a.player, 'join': a.join, 'cell_fields': list(CELL), 'neighbours': list(d.table), 'pads': d.pads, 'bout': d.bout, 'frames': d.frames}, f)
        p.close()
    log.info('%d frames -> %s', len(d.frames), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
